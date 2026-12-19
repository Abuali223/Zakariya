-- =====================================================================
-- test-hr-recruit.sql — hr-recruit.sql (ishga qabul: anketa + lavozim testi) sinovi.
--   Har chaqiruv haqiqiy rol bilan (anon yoki authenticated + JWT sub) — RLS va GRANT haqiqiy.
--   Migratsiya EMAS (run-all.sql'da yo'q). Kanonik zanjirdan keyin:
--     bash migration/test-chain-nosuper.sh --suite migration/test-hr-recruit.sql
--   BITTA tranzaksiya, oxirida ROLLBACK. Sinov ismlari to'qima. Natija: PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.hr_applications) then raise exception 'test-hr-recruit.sql: hr_applications bo''sh emas — faqat sinov bazasida'; end if;
end $g$;
set local iqror.migrating = '1';
insert into public.users (id, email, role, status) values
  ('U_DIR','d@x','director','active'), ('U_HR','h@x','hr','active'), ('U_TEA','t@x','teacher','active'), ('U_PA','pa@x','parent','active')
on conflict (id) do update set role = excluded.role, status = excluded.status;
insert into public.hr_departments (id, name_uz, name_ru, sort) values ('FIN','Moliya','Финансы',1), ('OFF','Yopiq bo''lim','Закрытый',2);
insert into public.hr_positions (id, dept_id, name_uz, name_ru, active, time_limit_min, pass_percent, questions) values
 ('FIN_CASHIER','FIN','Kassir','Кассир', true, 30, 60, '[
   {"id":"Q1","type":"single","text_uz":"1C bilasizmi?","text_ru":"1C?","points":2,"note":"HR_IZOH_MAXFIY","options":[{"id":"a","uz":"Ha","ru":"Да","correct":true},{"id":"b","uz":"Yo''q","ru":"Нет"}]},
   {"id":"Q2","type":"multi","text_uz":"Sertifikatlar","text_ru":"Сертификаты","points":4,"options":[{"id":"x","uz":"ACCA","correct":true},{"id":"y","uz":"CIMA","correct":true},{"id":"z","uz":"Boshqa"},{"id":"NO","uz":"Sertifikatim yo''q","exclusive":true}]},
   {"id":"Q3","type":"text","text_uz":"Qaysi sertifikat, qachon?","points":3,"show_if":{"q":"Q2","op":"not_has","opt":"NO"}},
   {"id":"Q4","type":"number","text_uz":"Necha yil tajriba?","points":1,"ok_min":2},
   {"id":"Q5","type":"text","text_uz":"Izoh","required":false}
 ]'::jsonb),
 ('OFF_X','OFF','Yopiq','Закрыт', false, null, 70, '[]'::jsonb);
set local iqror.migrating = '';

create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; else execute 'set local role authenticated'; end if;
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create table if not exists zz.tok (k text primary key, v text);
truncate zz.tok;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, p_got ~ p_pat); end $$;
create or replace function zz.pl(p_extra jsonb) returns jsonb language sql as $$
  select '{"personal":{"full_name":"Aliyev Vali","dob":"1995-04-10","phone":"+998 90 123 45 67","address":"Andijon sh."},
           "education":[{"institution":"TDIU","grad_year":"2017"}],"experience":[],"references":[],"languages":[{"lang":"uz","level":"Ona tili"}],
           "expect":{"salary":"5000000"},"consent":true}'::jsonb || p_extra
$$;
grant usage on schema zz to anon, authenticated;
grant execute on function zz.pl(jsonb) to anon, authenticated;

-- ===== anon: jadvallarga yo'l yo'q =====
select zz.chk('T01 anon hr_positions (to''g''ri javoblar) o''qiy olmaydi', zz.as(null, 'select count(*)::text from public.hr_positions'), '^ERR 42501');
select zz.chk('T02 anon hr_applications o''qiy olmaydi', zz.as(null, 'select count(*)::text from public.hr_applications'), '^ERR 42501');
select zz.chk('T03 anon hr_sessions o''qiy olmaydi', zz.as(null, 'select count(*)::text from public.hr_sessions'), '^ERR 42501');
select zz.chk('T04 anon ariza qo''sha olmaydi (to''g''ridan-to''g''ri)', zz.as(null, $q$insert into public.hr_applications (full_name) values ('x') returning 'ok'$q$), '^ERR 42501');
select zz.chk('T05 anon hr_invites o''qiy olmaydi', zz.as(null, 'select count(*)::text from public.hr_invites'), '^ERR 42501');
select zz.chk('T06 o''qituvchi hr_positions — 0 qator', zz.as('U_TEA', 'select count(*)::text from public.hr_positions'), '^0$');
select zz.chk('T07 ota-ona hr_applications — 0 qator', zz.as('U_PA', 'select count(*)::text from public.hr_applications'), '^0$');
select zz.chk('T08 HR lavozimlarni ko''radi', zz.as('U_HR', 'select count(*)::text from public.hr_positions'), '^2$');
select zz.chk('T09 o''qituvchi lavozim yoza olmaydi', zz.as('U_TEA', $q$insert into public.hr_positions (id) values ('ZZ') returning id$q$), '^ERR 42501');
select zz.chk('T10 HR lavozim yoza oladi', zz.as('U_HR', $q$insert into public.hr_positions (id, dept_id, name_uz, active) values ('ZZ','FIN','Sinov',false) returning id$q$), '^ZZ$');

-- ===== katalog / savollar =====
select zz.chk('C01 katalog: faqat faol bo''lim va lavozim', zz.as(null, $q$select string_agg(d->>'id' || ':' || (select string_agg(p->>'id', ',') from jsonb_array_elements(d->'positions') p), ';') from jsonb_array_elements(public.hr_catalog()->'departments') d$q$), '^FIN:FIN_CASHIER$');
select zz.chk('C02 katalogda savol / javob yo''q', zz.as(null, $q$select (public.hr_catalog()::text ~ 'correct|Q1')::text$q$), '^false$');
select zz.chk('C03 yopiq lavozimga boshlab bo''lmaydi', zz.as(null, $q$select public.hr_start('OFF_X','uz')->>'msg'$q$), '^position$');
insert into zz.tok select 'k1', zz.as(null, $q$select public.hr_start('FIN_CASHIER','uz')->>'key'$q$);
select zz.chk('C04 seans kaliti 64 hex', (select v from zz.tok where k='k1'), '^[0-9a-f]{64}$');
select zz.chk('C05 savollarda correct / ok_min / points yo''q', zz.as(null, format($q$select (public.hr_questions(%L)::text ~ '"correct"|ok_min|"points"|HR_IZOH_MAXFIY|"note"')::text$q$, (select v from zz.tok where k='k1'))), '^false$');
select zz.chk('C05b savollarda exclusive va show_if saqlanadi', zz.as(null, format($q$select (r->'questions'->1->'options'->3->>'exclusive') || '/' || (r->'questions'->2->'show_if'->>'op') from (select public.hr_questions(%L) r) s$q$, (select v from zz.tok where k='k1'))), '^true/not_has$');
select zz.chk('C06 savollar soni 5, qolgan vaqt 30 daqiqa atrofida', zz.as(null, format($q$select jsonb_array_length(r->'questions') || '/' || ((r->>'remaining_sec')::int between 1700 and 1800) from (select public.hr_questions(%L) r) s$q$, (select v from zz.tok where k='k1'))), '^5/true$');
select zz.chk('C07 noto''g''ri kalit', zz.as(null, $q$select public.hr_questions('abc')->>'msg'$q$), '^session$');

-- ===== yuborish: tekshiruvlar =====
select zz.chk('S01 rozilik yo''q -> rad', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"consent":false}'))->>'msg'$q$, (select v from zz.tok where k='k1'))), '^consent$');
select zz.chk('S02 telefon noto''g''ri', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"personal":{"full_name":"Aliyev Vali","dob":"1995-04-10","phone":"12345","address":"Andijon"}}'))->>'msg'$q$, (select v from zz.tok where k='k1'))), '^phone$');
select zz.chk('S03 yosh 16 dan kichik', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"personal":{"full_name":"Aliyev Vali","dob":"2015-01-01","phone":"998901234567","address":"Andijon"}}'))->>'msg'$q$, (select v from zz.tok where k='k1'))), '^dob$');
select zz.chk('S04 majburiy savol javobsiz', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"answers":{"Q1":"a"}}'))->>'msg'$q$, (select v from zz.tok where k='k1'))), '^answer_required$');
select zz.chk('S05 «Sertifikatim yo''q» boshqasi bilan birga -> rad', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"answers":{"Q1":"a","Q2":["x","NO"],"Q4":3}}'))->>'msg'$q$, (select v from zz.tok where k='k1'))), '^answer_exclusive$');
select zz.chk('S06 mavjud bo''lmagan variant -> rad', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"answers":{"Q1":"q","Q2":["NO"],"Q4":3}}'))->>'msg'$q$, (select v from zz.tok where k='k1'))), '^answer_bad$');
select zz.chk('S07 tavsiyanoma rozilisiz -> rad', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"references":[{"name":"X","phone":"998901112233"}],"answers":{"Q1":"a","Q2":["NO"],"Q4":3}}'))->>'msg'$q$, (select v from zz.tok where k='k1'))), '^references$');
-- To'g'ri: Q1 to'g'ri (2), Q2 x+z (1 to'g'ri - 1 noto'g'ri = 0), Q3 yozma (ko'rinadi, 3 ball qo'lda), Q4 3 >= 2 (1). Jami avto 3 / 10.
select zz.chk('S08 to''g''ri yuborish -> ariza raqami', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"answers":{"Q1":"a","Q2":["x","z"],"Q3":"ACCA, 2020","Q4":3}}'))->>'app_no'$q$, (select v from zz.tok where k='k1'))), '^HR-20[0-9]{2}-[0-9]{5}$');
select zz.chk('S09 qayta yuborish -> o''sha raqam, yangi ariza yo''q', zz.as(null, format($q$select (r->>'again') || '/' || (r->>'app_no') from (select public.hr_submit(%L, zz.pl('{"answers":{"Q1":"b","Q2":["NO"],"Q4":0}}')) r) s$q$, (select v from zz.tok where k='k1'))) || '/' || (select count(*) from public.hr_applications), '^true/HR-.*/1$');
select zz.chk('S10 ball: avto 3, max 10, 30%, yozma kutilmoqda', (select score_auto::int || '/' || score_max::int || '/' || score_pct || '/' || needs_review from public.hr_applications), '^3/10/30\.0/true$');
select zz.chk('S11 yuborilgan seansga savol berilmaydi', zz.as(null, format($q$select public.hr_questions(%L)->>'msg'$q$, (select v from zz.tok where k='k1'))), '^submitted$');
select zz.chk('S12 telefon normallashtirilgan, yosh hisoblangan', (select phone || '/' || (data->'personal'->>'age')::int from public.hr_applications), '^998901234567/[0-9]{2}$');
-- Q2 = NO -> Q3 ko'rinmaydi (shartli savol), max 7
insert into zz.tok select 'k2', zz.as(null, $q$select public.hr_start('FIN_CASHIER','ru')->>'key'$q$);
select zz.chk('S13 shartli savol yashirin: majburiy emas, maxdan chiqadi', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"answers":{"Q1":"a","Q2":["NO"],"Q4":1}}'))->>'ok'$q$, (select v from zz.tok where k='k2')))
  || '/' || (select score_auto::int || '/' || score_max::int || '/' || needs_review from public.hr_applications where lang='ru'), '^true/2/7/false$');

-- ===== baholash =====
select zz.chk('G01 anon baholay olmaydi', zz.as(null, format($q$select public.hr_grade(%L,'{}','{"status":"hired"}')::text$q$, (select id from public.hr_applications where lang='uz'))), '^ERR 42501');
select zz.chk('G02 o''qituvchi baholay olmaydi', zz.as('U_TEA', format($q$select public.hr_grade(%L,'{}','{"status":"hired"}')::text$q$, (select id from public.hr_applications where lang='uz'))), '^ERR 42501');
select zz.chk('G03 HR yozma javobga 5 ball (3 gacha qisqaradi)', zz.as('U_HR', format($q$select public.hr_grade(%L,'{"Q3":5}','{"status":"demo","note":"Yaxshi","demo_at":"2026-12-25T10:00:00+05:00","demo_topic":"Kassa hisoboti"}')->>'ok'$q$, (select id from public.hr_applications where lang='uz'))), '^true$');
select zz.chk('G04 ball qayta hisoblandi: 6/10 = 60%, holat demo, sana va mavzu', (select score_manual::int || '/' || score_pct || '/' || needs_review || '/' || status || '/' || to_char(demo_at at time zone 'Asia/Tashkent','DD.MM HH24:MI') || '/' || demo_topic || '/' || hr_note from public.hr_applications where lang='uz'), '^3/60\.0/false/demo/25\.12 10:00/Kassa hisoboti/Yaxshi$');
select zz.chk('G07a HR faqat holatni o''zgartiradi', zz.as('U_HR', format($q$select public.hr_grade(%L, null, '{"status":"principal"}')->>'ok'$q$, (select id from public.hr_applications where lang='uz'))), '^true$');
select zz.chk('G07b izoh va ball saqlandi', (select status || '/' || hr_note || '/' || score_manual::int from public.hr_applications where lang='uz'), '^principal/Yaxshi/3$');
select zz.chk('G09 anon baholash funksiyasiga huquq yo''q', (has_function_privilege('anon', 'public.hr_grade(text,jsonb,jsonb)', 'execute') or has_function_privilege('anon', 'public.hr_invite_create(text,text,text,text,int)', 'execute'))::text, '^false$');
select zz.chk('G08 noto''g''ri holat va sana rad etiladi', zz.as('U_HR', format($q$select (public.hr_grade(%L, null, '{"status":"accepted"}')->>'msg') || ',' || (public.hr_grade(%L, null, '{"demo_at":"ertaga"}')->>'msg')$q$, (select id from public.hr_applications where lang='uz'), (select id from public.hr_applications where lang='uz'))), '^status,date$');
select zz.chk('G05 HR ariza qatorini to''g''ridan-to''g''ri o''zgartira olmaydi', zz.as('U_HR', $q$update public.hr_applications set score_auto = 100 returning 'x'$q$), '^(ERR 42501|<null>)');
select zz.chk('G06 HR arizalarni ko''radi', zz.as('U_HR', 'select count(*)::text from public.hr_applications'), '^2$');

-- ===== shaxsiy havola =====
select zz.chk('I01 o''qituvchi havola yarata olmaydi', zz.as('U_TEA', $q$select public.hr_invite_create('FIN_CASHIER','Karimov Jasur','998901110000','',7)::text$q$), '^ERR 42501');
insert into zz.tok select 'inv', zz.as('U_HR', $q$select public.hr_invite_create('FIN_CASHIER','Karimov Jasur','+998 90 111 00 00','',7)->>'id'$q$);
select zz.chk('I02 HR havola yaratadi (40 hex)', (select v from zz.tok where k='inv'), '^[0-9a-f]{40}$');
select zz.chk('I03 havola bilan boshlash: ism va telefon oldindan', zz.as(null, format($q$select r->'prefill'->>'full_name' || '/' || (r->'position'->>'id') from (select public.hr_start('XXX','uz',%L) r) s$q$, (select v from zz.tok where k='inv'))), '^Karimov Jasur/FIN_CASHIER$');
insert into zz.tok select 'k3', zz.as(null, format($q$select public.hr_start(null,'uz',%L)->>'key'$q$, (select v from zz.tok where k='inv')));
select zz.chk('I04 havola orqali ariza', zz.as(null, format($q$select public.hr_submit(%L, zz.pl('{"answers":{"Q1":"b","Q2":["NO"],"Q4":0}}'))->>'ok'$q$, (select v from zz.tok where k='k3'))), '^true$');
select zz.chk('I05 ishlatilgan havola qayta ishlamaydi', zz.as(null, format($q$select public.hr_start(null,'uz',%L)->>'msg'$q$, (select v from zz.tok where k='inv'))), '^invite_used$');
select zz.chk('I06 soxta havola', zz.as(null, $q$select public.hr_start(null,'uz','deadbeef')->>'msg'$q$), '^invite_bad$');
update public.hr_invites set used_at = null, expires_at = now() - interval '1 day' where id = (select v from zz.tok where k='inv');
select zz.chk('I07 muddati o''tgan havola', zz.as(null, format($q$select public.hr_start(null,'uz',%L)->>'msg'$q$, (select v from zz.tok where k='inv'))), '^invite_expired$');
select zz.chk('I08 anon funksiya yordamchilarini chaqira olmaydi', zz.as(null, $q$select app.hr_public_questions('[]')::text$q$), '^ERR 42501');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
