\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: grades-module.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- BAHOLAR JURNALI — IXTIYORIY MODUL (2026-12-18). Iqror Academy'da baho qo'yilmaydi (egasi qarori 2026-11-30, homework-marks.sql),
--   lekin tizimni boshqa maktablarga sotishda choraklik baholar jurnali (5 ballik, fan × chorak) talab qilinadi. Jadval (grades), uning
--   RLS'i (rls.sql, audit-4.sql) va qo'riqchisi (audit-11-talim.sql: app.grades_guard — kalit, sinf, o'quv yili, fan o'qituvchisi faqat
--   o'z faniga) bazada saqlangan. Bu fayl ikki narsa qo'shadi:
--   config/academic."gradesEnabled" — true bo'lsa admin panelda «Baholar» bo'limi (Direktor, O'IBDO', o'qituvchi) va ota-ona
--   kabinetida choraklik baholar ko'rinadi. Standart — yo'q (o'chiq): maktabda hech narsa o'zgarmaydi.
--   Yozadi — Direktor (config_ins / config_upd: app.is_admin()); o'qiydi — hamma (config_sel: 'academic' cheklangan ro'yxatda emas).
--   Bayroq faqat ko'rinishni boshqaradi: baho yozish huquqi avvalgidek RLS + app.grades_guard bilan (o'chiq modulda ham sinf
--   almashtirishdagi grades."classKey" ko'chirish — attendance-sync.sql — ishlashi shart, shuning uchun bazada bayroq tekshirilmaydi).
--   app.grades_values_guard — O'ZGARGAN fanlarda baho qiymati: chorak kaliti q1..q4, baho 2, 3, 4, 5 (butun) yoki bo'sh (null). Avval
--   qiymat tekshirilmasdi (PostgREST orqali {"Fizika": {"q1": 47}} ham yozilardi). O'zgarmagan (eski) fanlar tekshirilmaydi — eski
--   yozuvlardagi '1'..'4' kalitlari saqlashni to'xtatmaydi. Tizim (service_role / migratsiya) — tekshiruvsiz.
-- Idempotent.
-- =====================================================================
alter table public.config add column if not exists "gradesEnabled" boolean;
comment on column public.config."gradesEnabled" is 'config/academic: choraklik baholar jurnali yoqilgan (admin «Baholar» + ota-ona kabineti); standart o''chiq';

create or replace function app.grades_values_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_old jsonb; v_new jsonb; r record; c record;
begin
  if app.is_system() then return new; end if;
  v_new := case when jsonb_typeof(new.subjects) = 'object' then new.subjects else '{}'::jsonb end;
  if tg_op = 'UPDATE' then v_old := old.subjects;
  else select g.subjects into v_old from public.grades g where g.id = new.id; end if;
  v_old := case when jsonb_typeof(v_old) = 'object' then v_old else '{}'::jsonb end;
  for r in select k, v from jsonb_each(v_new) as e(k, v) where (v_old -> e.k) is distinct from e.v loop
    if jsonb_typeof(r.v) <> 'object' then
      raise exception 'Baholar: «%» fani {"q1": baho, …} ko''rinishida bo''lsin', r.k using errcode = '22023';
    end if;
    for c in select k, v from jsonb_each(r.v) as e(k, v) where (v_old -> r.k -> e.k) is distinct from e.v loop
      if c.k !~ '^q[1-4]$' then
        raise exception 'Baholar: «%» fanida chorak kaliti «%» — faqat q1, q2, q3, q4', r.k, c.k using errcode = '22023';
      end if;
      if jsonb_typeof(c.v) <> 'null' and not (jsonb_typeof(c.v) = 'number' and (c.v #>> '{}')::numeric in (2, 3, 4, 5)) then
        raise exception 'Baholar: «%» fani, % — baho 2, 3, 4 yoki 5 bo''lsin (bo''sh — o''chirish)', r.k, c.k using errcode = '22023';
      end if;
    end loop;
  end loop;
  return new;
end $$;
revoke all on function app.grades_values_guard() from public, anon, authenticated;
drop trigger if exists trg_grades_values on public.grades;
create trigger trg_grades_values before insert or update on public.grades
  for each row execute function app.grades_values_guard();
