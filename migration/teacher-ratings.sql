\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: teacher-ratings.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- USTOZGA REYTING (teacher_ratings) — ota-ona (har doim) + o'quvchi (5-sinfdan).
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
--
-- Bir foydalanuvchi bir ustozga BITTA ovoz (id = uid__teacherId, upsert).
-- O'rtacha reyting TRIGGER orqali teachers.rating/votes'ga avtomatik yoziladi
-- (ommaviy sayt teachers_public'dan shu qiymatni ko'rsatadi).
-- 5-sinf cheklovi — klient tomonда (UX). Ovoz berish (tr_ins / tr_upd) — faqat farzandi bog'langan hisob, o'z farzandi nomidan
-- (AMALDAGI ta'rif — audit-3.sql; audit 2026-12-17, R7-4). Kim baholagani — faqat o'zi va Direktor (tr_sel, pastda).
-- Idempotent.
-- =====================================================================
create table if not exists public.teacher_ratings (
  id          text primary key,            -- uid__teacherId
  "teacherId" text not null,
  uid         text not null,
  "raterRole" text,                          -- parent | student
  "studentId" text,
  stars       int  not null check (stars between 1 and 5),
  comment     text,
  "updatedAt" timestamptz default now()
);
create index if not exists tr_teacher_idx on public.teacher_ratings("teacherId");
create index if not exists tr_uid_idx     on public.teacher_ratings(uid);

alter table public.teacher_ratings enable row level security;
grant select, insert, update, delete on public.teacher_ratings to authenticated;
grant select, insert, update, delete on public.teacher_ratings to service_role;

-- INSERT/UPDATE: faqat O'ZI nomidan (uid = app.uid()) — upsert ikkalasini talab qiladi.
drop policy if exists tr_ins on public.teacher_ratings;
create policy tr_ins on public.teacher_ratings for insert with check (uid = app.uid());
drop policy if exists tr_upd on public.teacher_ratings;
create policy tr_upd on public.teacher_ratings for update using (uid = app.uid()) with check (uid = app.uid());
-- SELECT: yuboruvchi O'ZINIKINI va Direktor. Avval barcha xodim (is_staff — o'qituvchi, qabulxona, kurator …) kim (uid, farzandi —
--   "studentId") qaysi o'qituvchiga qancha baho qo'yganini ko'rardi (audit 2026-12-17, R7-4): ota-ona baholayotgani anonim emasdi
--   (o'qituvchi past baho qo'ygan oilani bilardi). Panelda xom jadval o'qilmaydi; qolganlar — faqat yig'ma reyting (teachers_public).
drop policy if exists tr_sel on public.teacher_ratings;
create policy tr_sel on public.teacher_ratings for select using (uid = app.uid() or app.is_admin());
-- DELETE: o'zi yoki Direktor.
drop policy if exists tr_del on public.teacher_ratings;
create policy tr_del on public.teacher_ratings for delete using (uid = app.uid() or app.is_admin());

-- O'rtacha reyting -> teachers.rating/votes (definer huquqi bilan; RLS'ni chetlab o'tadi).
create or replace function app.recompute_teacher_rating() returns trigger language plpgsql security definer as $$
declare tid text;
begin
  tid := coalesce(NEW."teacherId", OLD."teacherId");
  update public.teachers t set
    rating = coalesce((select round(avg(r.stars)::numeric, 1) from public.teacher_ratings r where r."teacherId" = tid), t.rating),
    votes  = (select count(*) from public.teacher_ratings r where r."teacherId" = tid)
  where t.id = tid;
  return null;
end $$;
drop trigger if exists trg_teacher_rating on public.teacher_ratings;
create trigger trg_teacher_rating after insert or update or delete on public.teacher_ratings
  for each row execute function app.recompute_teacher_rating();

notify pgrst, 'reload schema';
