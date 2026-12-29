-- =====================================================================
-- test-hisob-holati.sql — Direktor huquqi va hisob holati (auth-hardening.sql 2e); o'chirilgan hisob seanslari (user-block.sql 5).
--   FAQAT bo'sh sinov bazasida (to'liq zanjirdan keyin). Hammasi bitta tranzaksiyada, oxirida ROLLBACK.
--     psql -d <baza> -X -f migration/test-hisob-holati.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
create or replace function pg_temp.chk(n text, c boolean) returns text language sql as $$ select case when coalesce(c, false) then 'PASS ' else 'FAIL ' end || n $$;
create or replace function pg_temp.dir(p_uid text) returns boolean language plpgsql as $$
declare r boolean;
begin perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true); r := app.is_admin(); perform set_config('request.jwt.claims', '', true); return r; end $$;
create or replace function pg_temp.rows_as(p_uid text, p_q text) returns bigint language plpgsql as $$
declare r bigint;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true); execute 'set local role authenticated';
  begin execute p_q; get diagnostics r = row_count; exception when insufficient_privilege then r := -1; end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true); return r;
end $$;
insert into public.users (id, email, role, status) values
  ('HH_FAOL', 'a@example.org', 'director', 'active'), ('HH_BOSH', 'b@example.org', 'director', ''), ('HH_NULL', 'c@example.org', 'director', null),
  ('HH_ESKI', 'd@example.org', 'director', 'approved'), ('HH_KUT', 'e@example.org', 'director', 'pending'), ('HH_KAS', 'f@example.org', 'kassir', 'active'),
  ('HH_OTA', 'g@example.org', 'parent', 'active');
insert into public.student_private (id, "parentPhone") values ('HH_S1', '998900000002');
-- Haqiqiy Direktor hech qaysi eski holatda qulflanmaydi
select pg_temp.chk('Direktor: holat «' || coalesce(u.status, 'NULL') || '» — huquqi bor', pg_temp.dir(u.id)) from public.users u where u.id in ('HH_FAOL', 'HH_BOSH', 'HH_NULL', 'HH_ESKI') order by u.id;
select pg_temp.chk('Direktor (holati bo''sh) — maxfiy qatorni o''qiydi', pg_temp.rows_as('HH_BOSH', 'select 1 from public.student_private where id = ''HH_S1''') = 1);
-- «Kutilmoqda» holatiga o'tkazilgan ikkinchi direktor
select pg_temp.chk('«Kutilmoqda» direktor — huquqsiz', not pg_temp.dir('HH_KUT'));
select pg_temp.chk('… maxfiy qatorni o''qimaydi', pg_temp.rows_as('HH_KUT', 'select 1 from public.student_private') = 0);
select pg_temp.chk('… boshqaga rol bera olmaydi', pg_temp.rows_as('HH_KUT', 'update public.users set role = ''director'' where id = ''HH_OTA''') <= 0);
select pg_temp.chk('faol Direktor — rol bera oladi', pg_temp.rows_as('HH_BOSH', 'update public.users set verified = true where id = ''HH_OTA''') = 1);
select pg_temp.chk('Direktor uni qayta faollashtira oladi', pg_temp.rows_as('HH_FAOL', 'update public.users set status = ''active'' where id = ''HH_KUT''') = 1 and pg_temp.dir('HH_KUT'));
select pg_temp.chk('boshqa rol — Direktor emas', not pg_temp.dir('HH_KAS') and not pg_temp.dir('HH_OTA') and not pg_temp.dir('YOQ'));
-- O'chirilgan hisobning ochiq seanslari yopiladi, boshqalarniki qoladi
create table if not exists auth.sessions (id uuid default gen_random_uuid(), user_id text);
create table if not exists auth.refresh_tokens (id bigserial, user_id text);
insert into auth.sessions (user_id) values ('HH_KAS'), ('HH_OTA');
insert into auth.refresh_tokens (user_id) values ('HH_KAS'), ('HH_OTA');
select pg_temp.chk('Direktor hisobni o''chiradi', pg_temp.rows_as('HH_FAOL', 'delete from public.users where id = ''HH_KAS''') = 1);
select pg_temp.chk('o''chirilgan hisob seansi va tokeni yo''q, boshqaniki joyida',
  (select string_agg(user_id, ',') from auth.sessions where user_id like 'HH%') = 'HH_OTA' and (select string_agg(user_id, ',') from auth.refresh_tokens where user_id like 'HH%') = 'HH_OTA');
rollback;
