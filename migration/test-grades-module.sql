-- =====================================================================
-- test-grades-module.sql — grades-module.sql sinovi: «Baholar» ixtiyoriy moduli (2026-12-18).
--   config/academic."gradesEnabled" — faqat Direktor yozadi, hamma xodim o'qiydi; baho qiymati faqat 2–5 (yoki null — o'chirish),
--   chorak kaliti faqat q1..q4; o'zgarmagan eski kataklar tekshirilmaydi; mavjud qo'riqchi (o'z sinfi / o'z fani) avvalgidek.
--   Har chaqiruv haqiqiy rol bilan (authenticated + JWT sub) — RLS va GRANT haqiqiy.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-grades-module.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-grades-module.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
select set_config('zz.ay', case when extract(month from app.tashkent_now()) >= 9
                               then extract(year from app.tashkent_now())::int || '-' || (extract(year from app.tashkent_now())::int + 1)
                               else (extract(year from app.tashkent_now())::int - 1) || '-' || extract(year from app.tashkent_now())::int end, true);
set local iqror.migrating = '1';
insert into public.users (id, email, role, status) values
  ('U_DIR','d@example.org','director','active'), ('U_ZAV','z@example.org','zavuch','active'),
  ('U_T5M','t5m@example.org','teacher','active'), ('U_KAS','k@example.org','kassir','active')
on conflict (id) do update set role = excluded.role, status = excluded.status;
update public.users set "assignedClasses" = '["uz-5-A"]', "assignedSubjects" = '["Matematika"]' where id = 'U_T5M';
insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('IQ-0501','IQ-0501','Sinov Besh A',5,'A','uz') on conflict (id) do nothing;
-- eski (modul o'chirilgan paytdan qolgan) noodatiy qiymatli hujjat — o'zgarmaguncha tekshirilmasligi kerak
insert into public.grades (id, "studentId", "classKey", year, subjects)
  values ('IQ-0501__' || current_setting('zz.ay'), 'IQ-0501', 'uz-5-A', current_setting('zz.ay'), '{"Tarix":{"q1":"5","1":4}}');
set local iqror.migrating = '';

create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin execute p_q into r;
  exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;
-- admin.html renderGrades bilan bir xil: butun subjects obyekti upsert
create or replace function zz.gr(p_subj text) returns text language sql as $$
  select format($f$with x as (insert into public.grades (id, "studentId", "classKey", year, subjects) values (%L, 'IQ-0501', 'uz-5-A', %L, %L::jsonb)
     on conflict (id) do update set "studentId" = excluded."studentId", "classKey" = excluded."classKey", year = excluded.year, subjects = excluded.subjects
     returning 1) select count(*)::text from x$f$, 'IQ-0501__' || current_setting('zz.ay'), current_setting('zz.ay'), p_subj)
$$;
create or replace function zz.cfg(p_on boolean) returns text language sql as $$
  select format($f$with x as (insert into public.config (id, "gradesEnabled") values ('academic', %L::boolean)
     on conflict (id) do update set "gradesEnabled" = excluded."gradesEnabled" returning 1) select count(*)::text from x$f$, p_on)
$$;

-- ===== bayroq =====
select zz.chk('F01 standart: config/academic yo''q — modul o''chiq', zz.q($q$select count(*)::text from public.config where id = 'academic' and "gradesEnabled"$q$), '^0$');
select zz.chk('F02 Direktor yoqadi (setDoc merge — upsert)', zz.as('U_DIR', zz.cfg(true)), '^1$');
select zz.chk('F03 o''qituvchi, O''IBDO'', kassir bayroqni o''qiydi (menyu shu bilan quriladi)',
  zz.as('U_T5M', $q$select "gradesEnabled"::text from public.config where id = 'academic'$q$) || '|' ||
  zz.as('U_ZAV', $q$select "gradesEnabled"::text from public.config where id = 'academic'$q$) || '|' ||
  zz.as('U_KAS', $q$select "gradesEnabled"::text from public.config where id = 'academic'$q$), '^true\|true\|true$');
select zz.chk('F04 o''qituvchi bayroqni o''zgartira olmaydi (RLS)', zz.as('U_T5M', $q$with x as (update public.config set "gradesEnabled" = false where id = 'academic' returning 1) select count(*)::text from x$q$)
  || '|' || zz.q($q$select "gradesEnabled"::text from public.config where id = 'academic'$q$), '^(0|ERR .*)\|true$');
select zz.chk('F05 Direktor o''chiradi', zz.as('U_DIR', zz.cfg(false)) || '|' || zz.q($q$select "gradesEnabled"::text from public.config where id = 'academic'$q$), '^1\|false$');

-- ===== baho qiymatlari =====
select zz.chk('V01 o''qituvchi o''z faniga 2..5 qo''yadi; eski Tarix katagi (o''zgarmagan) to''sqinlik qilmaydi',
  zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":5,"q2":2}}')), '^1$');
select zz.chk('V02 6 — rad (22023)', zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":6,"q2":2}}')), '^ERR 22023 .*2, 3, 4 yoki 5');
select zz.chk('V03 1 va 4.5 — rad', zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":1,"q2":2}}')) || ' / ' ||
  zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":4.5,"q2":2}}')), '^ERR 22023 .* / ERR 22023 ');
select zz.chk('V04 matn «5» — rad (jurnal son yozadi)', zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":"5","q2":2}}')), '^ERR 22023 ');
select zz.chk('V05 chorak kaliti q5 — rad', zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":5,"q2":2,"q5":3}}')), '^ERR 22023 .*q1, q2, q3, q4');
select zz.chk('V06 fan qiymati obyekt emas — rad', zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":[5,4]}')), '^ERR 22023 ');
select zz.chk('V07 null — katakni bo''shatish ruxsat', zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":null,"q2":2}}'))
  || '|' || zz.q($q$select subjects->'Matematika'->>'q2' from public.grades where "studentId" = 'IQ-0501'$q$), '^1\|2$');
select zz.chk('V08 O''IBDO'' ham faqat 2..5 (rol farq qilmaydi)', zz.as('U_ZAV', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":0,"q2":2}}')), '^ERR 22023 ');
select zz.chk('V09 mavjud qo''riqchi joyida: o''qituvchi boshqa fanga — rad',
  zz.as('U_T5M', zz.gr('{"Tarix":{"q1":"5","1":4},"Matematika":{"q1":null,"q2":2},"Fizika":{"q1":5}}')), '^ERR ');
select zz.chk('V10 tizim (migratsiya) — tekshirilmaydi (attendance-sync sinf kalitini o''zgartiradi)',
  zz.q($q$select set_config('iqror.migrating', '1', true)$q$) || zz.q($q$with x as (update public.grades set "classKey" = 'uz-5-B' where "studentId" = 'IQ-0501' returning 1) select count(*)::text from x$q$)
  || zz.q($q$select set_config('iqror.migrating', '', true)$q$), '^11$');

select string_agg(format('%s | %s%s', case when ok then 'PASS' else 'FAIL' end, name, case when ok then '' else format(' — kutilgan /%s/, olindi: %s', pat, got) end), E'\n' order by n) from zz.res;
select format('JAMI: %s PASS / %s FAIL', count(*) filter (where ok), count(*) filter (where not ok)) from zz.res;
rollback;
