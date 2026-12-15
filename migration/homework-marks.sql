\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: homework-marks.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- UY VAZIFASI BAJARILISHI (egasi qarori, 2026-11-30): maktabda kundalik / choraklik baho qo'yilmaydi — faqat o'quvchi uy vazifasini
--   bajargan yoki bajarmaganligi nazorat qilinadi; ball faqat «Monitoring»da. Sahifadagi «Baholar» bo'limi olib tashlandi (grades
--   jadvali va undagi eski yozuvlar bazada qoladi — o'chirilmaydi, faqat ko'rsatilmaydi).
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
--
-- homework_marks — har uy vazifasi × o'quvchi: 'done' (bajardi) / 'not_done' (bajarmadi); qator yo'q — tekshirilmagan.
--   id = "homeworkId" || '__' || "studentId" (bitta vazifa — bitta o'quvchi — bitta belgi; trigger o'zi qo'yadi).
--   "classKey" — DOIM uy vazifasining sinfi (trigger; mijoz yuborgani e'tiborsiz): boshqa sinf vazifasiga belgi yozib bo'lmaydi.
--   O'quvchi shu sinf o'quvchisi bo'lishi shart (app.sid_in_class — davomat bilan bir xil moslash).
--   Uy vazifasi o'chirilsa — belgilari ham (on delete cascade).
--   Yozadi: Direktor, O'IBDO' (butun maktab), shu sinfga biriktirilgan o'qituvchi — vazifa SHU FAN o'qituvchisiniki bo'lsa yoki vazifani
--   o'zi qo'shgan bo'lsa (A9-F5). Ko'radi: ular, shu sinfning boshqa o'qituvchilari, sinf kuratori / sinf rahbari va
--   ota-ona / o'quvchi (faqat o'z farzandi — app.owns_child).
-- homework — endi shu sinf o'qituvchisi va O'IBDO' ham qo'shadi (avval faqat Direktor); "createdBy" — kim qo'shgani (trigger).
--   O'qituvchi — faqat O'Z FANIGA (A9-F5; fanini ham o'ziga biriktirilmagan fanga o'zgartira olmaydi).
--   Tahrirlash / o'chirish: Direktor va O'IBDO' — istalganini; o'qituvchi — faqat O'ZI qo'shganini (boshqa fan o'qituvchisining
--   vazifasi va uning belgilari jim o'chib ketmasin; muallifsiz eski vazifalar — Direktor / O'IBDO').
-- A9-F5 (audit 2026-12-15): avval fan qoidasini faqat sahifadagi fan tanlovi (fanPicker) ushlab turardi — bazada belgilar faqat
--   is_teacher_for_class("classKey") bilan tekshirilardi: shu sinfning istalgan o'qituvchisi (PostgREST orqali, sahifada esa «Belgilash»
--   har kartada) boshqa fan o'qituvchisi vazifasining belgilarini qayta yozar yoki o'chirardi. Endi baholar / monitoring / fan izohidagi
--   A3-02 qoidasi (audit-11-talim.sql) bilan bir xil: app.teacher_has_subject. Sinf rahbari / kurator belgi qo'ymaydi (avvalgidek — faqat ko'radi).
-- Idempotent.
-- =====================================================================
alter table public.homework add column if not exists "createdBy" text;

create table if not exists public.homework_marks (
  id           text primary key,
  "homeworkId" text not null references public.homework(id) on delete cascade,
  "studentId"  text not null,
  "classKey"   text,
  status       text not null check (status in ('done', 'not_done')),
  "markedBy"   text,
  "markedAt"   timestamptz not null default now()
);
create index if not exists homework_marks_hw_idx  on public.homework_marks ("homeworkId");
create index if not exists homework_marks_sid_idx on public.homework_marks ("studentId");
create index if not exists homework_marks_ck_idx  on public.homework_marks ("classKey");

-- Qo'riqchi: kalit, sinf va kim / qachon — server qo'yadi.
create or replace function app.homework_marks_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_ck text;
begin
  if tg_op = 'UPDATE' and (new."homeworkId" is distinct from old."homeworkId" or new."studentId" is distinct from old."studentId") then
    raise exception 'Uy vazifasi yoki o''quvchini o''zgartirib bo''lmaydi — belgini o''chirib, qaytadan qo''ying' using errcode = '22023';
  end if;
  select h."classKey" into v_ck from public.homework h where h.id = new."homeworkId";
  if not found then raise exception 'Uy vazifasi topilmadi (o''chirilgan bo''lishi mumkin)' using errcode = '23503'; end if;
  if not app.sid_in_class(new."studentId", v_ck) then
    raise exception 'O''quvchi bu uy vazifasi sinfida emas' using errcode = '22023';
  end if;
  new.id := new."homeworkId" || '__' || new."studentId";
  new."classKey" := v_ck;
  new."markedBy" := coalesce(app.uid(), new."markedBy");
  new."markedAt" := now();
  return new;
end $$;
revoke all on function app.homework_marks_guard() from public, anon, authenticated;
drop trigger if exists trg_homework_marks_guard on public.homework_marks;
create trigger trg_homework_marks_guard before insert or update on public.homework_marks
  for each row execute function app.homework_marks_guard();

-- Uy vazifasini kim qo'shgani.
create or replace function app.homework_stamp() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if tg_op = 'INSERT' then new."createdBy" := coalesce(app.uid(), new."createdBy");
  else new."createdBy" := old."createdBy"; end if;
  return new;
end $$;
revoke all on function app.homework_stamp() from public, anon, authenticated;
drop trigger if exists trg_homework_stamp on public.homework;
create trigger trg_homework_stamp before insert or update on public.homework
  for each row execute function app.homework_stamp();

-- A9-F5 (audit 2026-12-15): o'qituvchi shu uy vazifasiga belgi qo'ya oladimi — vazifa O'Z FANIDA (users."assignedSubjects" —
--   app.teacher_has_subject, baholar / monitoring bilan bir xil) yoki vazifani o'zi qo'shgan (muallif — o'z vazifasini tahrirlaydi /
--   o'chiradi ham; fan qoidasidan oldin qo'shilgan vazifasi ham). Sinf huquqi (is_teacher_for_class) — policy'da alohida.
--   plpgsql (reja keshlanadi — rls-plpgsql.sql izohi; policy'dagi SECURITY DEFINER SQL funksiyasi test-rls-timing G01 da xato sanaladi).
create or replace function app.homework_mark_ok(p_hw text) returns boolean
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  return exists (select 1 from public.homework h
                  where h.id = p_hw and ((app.uid() is not null and h."createdBy" = app.uid()) or app.teacher_has_subject(h.subject)));
end $$;
revoke all on function app.homework_mark_ok(text) from public, anon;
grant execute on function app.homework_mark_ok(text) to authenticated, service_role;

alter table public.homework_marks enable row level security;
grant select, insert, update, delete on public.homework_marks to authenticated;
grant select, insert, update, delete on public.homework_marks to service_role;
revoke all on public.homework_marks from anon;

drop policy if exists homework_marks_sel on public.homework_marks;
create policy homework_marks_sel on public.homework_marks for select
  using (app.is_admin() or app.is_zavuch() or app.is_teacher_for_class("classKey") or app.is_kurator_for("classKey")
         or app.is_homeroom_for("classKey") or app.owns_child("studentId"));
drop policy if exists homework_marks_ins on public.homework_marks;
create policy homework_marks_ins on public.homework_marks for insert
  with check (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and app.homework_mark_ok("homeworkId")));
drop policy if exists homework_marks_upd on public.homework_marks;
create policy homework_marks_upd on public.homework_marks for update
  using (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and app.homework_mark_ok("homeworkId")))
  with check (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and app.homework_mark_ok("homeworkId")));
drop policy if exists homework_marks_del on public.homework_marks;
create policy homework_marks_del on public.homework_marks for delete
  using (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and app.homework_mark_ok("homeworkId")));

-- homework: o'qituvchi (o'z sinfi, O'Z FANI — A9-F5) va O'IBDO' ham yozadi (rls.sql da faqat Direktor edi; o'qish — audit-6.sql: tizimga kirganlar).
drop policy if exists homework_ins on public.homework;
create policy homework_ins on public.homework for insert
  with check (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and app.teacher_has_subject(subject)));
drop policy if exists homework_upd on public.homework;
create policy homework_upd on public.homework for update
  using (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and "createdBy" = app.uid()))
  with check (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and "createdBy" = app.uid() and app.teacher_has_subject(subject)));
drop policy if exists homework_del on public.homework;
create policy homework_del on public.homework for delete
  using (app.is_admin() or app.is_zavuch() or (app.is_teacher_for_class("classKey") and "createdBy" = app.uid()));
