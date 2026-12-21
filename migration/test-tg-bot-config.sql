-- =====================================================================
-- test-tg-bot-config.sql — tg-bot-config.sql (Telegram bot kaliti jadvali) ruxsatlari sinovi:
--   bot kaliti brauzerga HECH QACHON chiqmasligi kerak: anon va authenticated (Direktor ham) jadvalni o'qiy / yoza olmaydi;
--   faqat server (service_role) o'qiydi va yozadi. Bitta qator (id = 'main').
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-tg-bot-config.sql
--   yoki: bash migration/test-chain-nosuper.sh --suite migration/test-tg-bot-config.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Kalit to'qima (haqiqiy emas).
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.tg_bot_config) or exists (select 1 from public.users where id = 'TGB_DIR') then
    raise exception 'test-tg-bot-config.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
set local iqror.migrating = '1';
insert into public.users (id, email, role, status) values ('TGB_DIR', 'tgb-dir@example.org', 'director', 'active');
set local iqror.migrating = '';

create schema if not exists zz;
create or replace function zz.as(p_who text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  if p_who = 'service' then
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true); execute 'set local role service_role';
  elsif p_who = 'anon' then
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); execute 'set local role anon';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', p_who, 'role', 'authenticated')::text, true); execute 'set local role authenticated';
  end if;
  begin
    execute p_q into r;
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

-- ===== (S) server (service_role) =====
select zz.chk('S01 server kalitni yoza oladi',
  zz.as('service', $q$with x as (insert into public.tg_bot_config (id, "botToken", "webhookSecret", "botUsername") values ('main', '111111111:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', 'sir', 'sinov_bot') returning id) select id from x$q$), '^main$');
select zz.chk('S02 server kalitni o''qiy oladi',
  zz.as('service', $q$select "botUsername" || '|' || length("botToken")::text from public.tg_bot_config where id = 'main'$q$), '^sinov_bot\|45$');
select zz.chk('S03 server yangilay oladi',
  zz.as('service', $q$with x as (update public.tg_bot_config set "botToken" = null where id = 'main' returning 'ok') select * from x$q$), '^ok$');
select zz.chk('S04 ikkinchi qator mumkin emas (id = ''main'' faqat)',
  zz.as('service', $q$insert into public.tg_bot_config (id) values ('boshqa') returning id$q$), '^ERR 23514');
update public.tg_bot_config set "botToken" = '111111111:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' where id = 'main';

-- ===== (D) Direktor (authenticated) — kalitni ko'ra olmaydi =====
select zz.chk('D01 Direktor app.is_admin() = true (sinov to''g''ri sozlangan)',
  zz.as('TGB_DIR', $q$select app.is_admin()::text$q$), '^true$');
select zz.chk('D02 Direktor jadvalni O''QIY OLMAYDI', zz.as('TGB_DIR', $q$select "botToken" from public.tg_bot_config$q$), '^ERR 42501');
select zz.chk('D03 Direktor YOZA OLMAYDI', zz.as('TGB_DIR', $q$insert into public.tg_bot_config (id) values ('main') returning id$q$), '^ERR 42501');
select zz.chk('D04 Direktor YANGILAY OLMAYDI', zz.as('TGB_DIR', $q$update public.tg_bot_config set "botToken" = 'x' returning id$q$), '^ERR 42501');
select zz.chk('D05 Direktor O''CHIRA OLMAYDI', zz.as('TGB_DIR', $q$delete from public.tg_bot_config returning id$q$), '^ERR 42501');

-- ===== (A) anon =====
select zz.chk('A01 anon O''QIY OLMAYDI', zz.as('anon', $q$select "botToken" from public.tg_bot_config$q$), '^ERR 42501');
select zz.chk('A02 anon YOZA OLMAYDI', zz.as('anon', $q$insert into public.tg_bot_config (id) values ('main') returning id$q$), '^ERR 42501');

-- ===== (R) RLS yoqilgan, jadval PUBLIC'ga ochiq emas =====
select zz.chk('R01 RLS yoqilgan', (select relrowsecurity::text from pg_class where oid = 'public.tg_bot_config'::regclass), '^true$');
select zz.chk('R02 anon / authenticated / PUBLIC uchun hech qanday huquq yo''q',
  (select count(*)::text from information_schema.role_table_grants where table_schema = 'public' and table_name = 'tg_bot_config'
     and grantee in ('anon', 'authenticated', 'PUBLIC')), '^0$');
select zz.chk('R03 kalit hamon joyida (yuqoridagi urinishlar o''zgartirmadi)',
  (select length("botToken")::text from public.tg_bot_config where id = 'main'), '^45$');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
