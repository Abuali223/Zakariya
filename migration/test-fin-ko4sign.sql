-- =====================================================================
-- test-fin-ko4sign.sql — moliya ish rejasi 6-bosqichi, F6.2 (fin-ko4sign.sql) sinovi: KO-4 imzolari (qog'oz va ERI).
--   (A) huquq; (B) qog'oz imzosi (asl nusxa sharti), takror, iz va ochiq kun; (C) ERI: PKCS#7, matn bog'lanishi, sertifikat; sinov davri
--   va ERI usuliga o'tish; qayta ochilgan kun; imzoni olib tashlash; (D) jadval himoyasi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-ko4sign.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-ko4sign.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; else execute 'set local role authenticated'; end if;
  begin
    execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
-- jadval egasi sifatida (kassa bayrog'i ixtiyoriy), xato — matn
create or replace function zz.sys(p_q text, p_flag boolean default false) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('iqror.kassa_rpc', case when p_flag then '1' else '' end, true);
  begin
    execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  perform set_config('iqror.kassa_rpc', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
create or replace function zz.raw(p_q text) returns text language plpgsql as $$
declare r text;
begin
  set local session_replication_role = replica;
  execute p_q into r;
  set local session_replication_role = origin;
  return coalesce(r, '<null>');
end $$;

create or replace function zz.st(p_month text default '2027-02', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_ko4_state(%L)::text', jsonb_build_object('month', p_month)))) $$;
create or replace function zz.sg(p jsonb, p_uid text) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_ko4_sign(%L)::text', p)) $$;
create or replace function zz.cfg(p jsonb, p_uid text default 'U_DIR') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_ko4_cfg_save(%L)::text', p)) $$;
create or replace function zz.h(p_day text) returns text language sql as $$ select hash from public.cash_days where id = p_day $$;
-- to'qima PKCS#7: imzolanadigan matnni o'z ichiga oladi (server kriptografiyani tekshirmaydi — faqat matn bog'lanishini)
create or replace function zz.pk(p_text text) returns text language sql as $$
  select encode('\x3080 0609 2a864886f70d010702 a080'::bytea || convert_to(p_text, 'UTF8') || decode(repeat('00', 80), 'hex'), 'base64') $$;
create or replace function zz.eri(p_day text, p_role text, p_uid text, p_to text default '2028-01-01') returns text language sql as $$
  select zz.sg(jsonb_build_object('dayId', p_day, 'role', p_role, 'method', 'eri', 'hash', zz.h(p_day),
                                  'pkcs7', zz.pk(app.fin_ko4_payload(p_day)),
                                  'cert', jsonb_build_object('serial', '7a1b2c', 'name', 'SINOV SHAXS', 'tin', '123456789', 'validTo', p_to)), p_uid) $$;
create or replace function zz.sigs(p_day text) returns text language sql volatile as $$
  select string_agg(s."certSerial" || ' ' || coalesce(s.verified::text, 'null') || ' ' || s."certTin", ',' order by s.role) from public.fin_ko4_signs s where s."dayId" = p_day $$;
create or replace function zz.dst(p jsonb, p_day text) returns text language sql as $$
  select (select e ->> 'state' from jsonb_array_elements(p -> 'days') e where e ->> 'dayId' = p_day) $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'),
  ('U_TCH','t@x','Sinov O''qituvchi','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.cash_desks (id, name, "isTest") values ('sinov', 'Sinov kassa', true) on conflict (id) do update set "isTest" = true;
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, "closedBy", "closedAt", counted, hash)
select 'cd_main_' || d::date, 'main', d::date, 'closed', 0, 0, 0, 0, 'U_KAS', d + interval '18 hours', 0, 'zz'
  from generate_series('2027-02-08'::date, '2027-02-12'::date, interval '1 day') d;
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, "closedBy", "closedAt", counted, hash) values
  ('cd_sinov_2027-02-10', 'sinov', '2027-02-10', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-02-10 18:00+05', 0, 'zz');
insert into public.cash_days (id, desk, day, status, opening) values ('cd_main_2027-02-15', 'main', '2027-02-15', 'open', 0);
insert into public.cash_docs (id, desk, form, op, status, amount, "clientRef", "businessDay", no, year, "postedAt", "dayId") values
  ('zd_1', 'main', 'KO1', 'in_tuition', 'posted', 500000, 'zz1', '2027-02-08', 1, 2027, '2027-02-08 10:00+05', 'cd_main_2027-02-08');
update public.cash_days set hash = app.kassa_day_hash(id) where status <> 'open';
set local session_replication_role = origin;
select zz.clock('2027-03-10 10:00+05');

-- ---------- (A) huquq ----------
select zz.chk('A1 o''qituvchi va mehmon ko''rmaydi; kassir, buxgalter, Direktor ko''radi; ichki funksiya yopiq',
  zz.as('U_TCH', 'select public.fin_ko4_state()::text') || ' | ' || zz.as(null, 'select public.fin_ko4_state()::text') || ' | '
  || (zz.st('2027-02', 'U_KAS') ->> 'month') || (zz.st() ->> 'month') || (zz.st('2027-02', 'U_DIR') ->> 'month') || ' | '
  || zz.as('U_DIR', $x$select app.fin_ko4_day('cd_main_2027-02-08')::text$x$),
  '^ERR 42501 \[fin:ko4_rights\].* \| ERR 42501 .* \| 2027-022027-022027-02 \| ERR 42501 ');
select zz.chk('A2 rollar: buxgalter kassir o''rniga, kassir buxgalter o''rniga, Direktor ikkalasiga ham imzo qo''ymaydi; huquq bayroqlari',
  zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-08', 'role', 'cashier', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-08')), 'U_ACC') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-08', 'role', 'accountant', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-08')), 'U_KAS') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-08', 'role', 'cashier', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-08')), 'U_DIR') || ' | '
  || (zz.st('2027-02', 'U_KAS') ->> 'canCashier') || (zz.st('2027-02', 'U_KAS') ->> 'canAcct') || ' ' || (zz.st() ->> 'canAcct') || (zz.st() ->> 'canCfg')
  || ' ' || (zz.st('2027-02', 'U_DIR') ->> 'canClear'),
  '^ERR 42501 \[fin:ko4_rights\].* \| ERR 42501 \[fin:ko4_rights\].* \| ERR 42501 \[fin:ko4_rights\].* \| truefalse truefalse true$');

-- ---------- (B) qog'oz ----------
select zz.chk('B1 boshlang''ich holat: 5 yopilgan kun (sinov kassasi va ochiq kun kirmaydi), hammasi imzosiz; usul qog''oz',
  (select (s ->> 'mode') || ' ' || (s #>> '{summary,days}') || ' ' || (s #>> '{summary,none}') || ' ' || (s ->> 'eriDays') || ' '
          || (s -> 'days' -> 0 ->> 'payload') from (select zz.st() s) x),
  '^paper 5 5 0 IQROR KO-4\|main\|2027-02-08\|v0\|[0-9a-f]{64}$');
-- (varaq rejimi: 2027-02 da yopilgan kun 2027-03-10 da chop etiladi — 3 kundan keyin, «NUSXA»; qog'oz imzosi kassir chop etganiga qaraydi)
select zz.chk('B2 asl nusxa chop etilmagan — rad; chop etilgach kassir imzosi (qisman), keyin buxgalter (to''liq)',
  zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-08', 'role', 'cashier', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-08')), 'U_KAS') || ' | '
  || (zz.js(zz.as('U_KAS', $x$select public.kassa_print_mark('book', 'cd_main_2027-02-08')::text$x$)) ->> 'mode') || ' '
  || (zz.js(zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-08', 'role', 'cashier', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-08')), 'U_KAS')) #>> '{day,state}') || ' '
  || (zz.js(zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-08', 'role', 'accountant', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-08')), 'U_ACC')) #>> '{day,state}')
  || ' | ' || (select (e #>> '{signs,cashier,byName}') || ' / ' || (e #>> '{signs,accountant,method}') from jsonb_array_elements(zz.st() -> 'days') e where e ->> 'dayId' = 'cd_main_2027-02-08'),
  '^ERR 22023 \[fin:ko4_unprinted\].* \| copy partial done \| Sinov Kassir / paper$');
select zz.chk('B3 takror imzo, eskirgan iz, ochiq va noma''lum kun, buzilgan iz rad',
  zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-08', 'role', 'cashier', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-08')), 'U_KAS') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-09', 'role', 'cashier', 'method', 'paper', 'hash', repeat('a', 64)), 'U_KAS') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-15', 'role', 'cashier', 'method', 'paper', 'hash', ''), 'U_KAS') || ' | '
  || zz.sg('{"dayId":"yoq","role":"cashier","method":"paper"}', 'U_KAS') || ' | '
  || zz.raw($x$update public.cash_days set hash = repeat('b', 64) where id = 'cd_main_2027-02-12' returning 1$x$) || ' '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-12', 'role', 'cashier', 'method', 'paper', 'hash', repeat('b', 64)), 'U_KAS') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-09', 'role', 'boss', 'method', 'paper'), 'U_KAS'),
  '^ERR 23505 \[fin:ko4_dup\].* \| ERR 40001 \[fin:ko4_hash\].* \| ERR 22023 \[fin:ko4_day\].* \| ERR 22023 \[fin:ko4_day\].* \| 1 ERR 22023 \[fin:ko4_integrity\].* \| ERR 22023 \[fin:bad_input\]');

-- ---------- (C) ERI ----------
select zz.chk('C1 ERI: PKCS#7 yo''q / buzuq, boshqa matn, muddati o''tgan va noto''g''ri sertifikat rad',
  zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-09', 'role', 'cashier', 'method', 'eri', 'hash', zz.h('cd_main_2027-02-09')), 'U_KAS') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-09', 'role', 'cashier', 'method', 'eri', 'hash', zz.h('cd_main_2027-02-09'), 'pkcs7', repeat('%', 120)), 'U_KAS') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-09', 'role', 'cashier', 'method', 'eri', 'hash', zz.h('cd_main_2027-02-09'),
            'pkcs7', zz.pk(app.fin_ko4_payload('cd_main_2027-02-10')), 'cert', '{"serial":"1a","validTo":"2028-01-01"}'), 'U_KAS') || ' | '
  || zz.eri('cd_main_2027-02-09', 'cashier', 'U_KAS', '2027-03-01') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-09', 'role', 'cashier', 'method', 'eri', 'hash', zz.h('cd_main_2027-02-09'),
            'pkcs7', zz.pk(app.fin_ko4_payload('cd_main_2027-02-09')), 'cert', '{"serial":"XYZ","validTo":"2028-01-01"}'), 'U_KAS') || ' | '
  || zz.sg(jsonb_build_object('dayId', 'cd_main_2027-02-09', 'role', 'cashier', 'method', 'paper', 'hash', zz.h('cd_main_2027-02-09'),
            'pkcs7', zz.pk('x')), 'U_KAS'),
  '^ERR 22023 \[fin:ko4_pkcs7\].* \| ERR 22023 \[fin:ko4_pkcs7\].* \| ERR 22023 \[fin:ko4_payload\].* \| ERR 22023 \[fin:ko4_cert_expired\].* \| ERR 22023 \[fin:ko4_cert\].* \| ERR 22023 \[fin:bad_input\]');
-- audit 2026-12-15 (A8-F9): server kriptografik tekshirmagan ERI (verified = null) haqiqiy ERI emas — PKCS#7 ichida matn bo'lishi
--   va mijoz bergan sertifikat ma'lumoti yetarli emas (to'qima blob ham o'tadi): varaq to'liq emas, sinov davriga sanalmaydi
select zz.chk('C2 ERI imzosi saqlanadi (chop etish sharti yo''q): seriya katta harfda, server tekshirmagan — varaq to''liq emas, sinov davriga sanalmaydi',
  (zz.js(zz.eri('cd_main_2027-02-09', 'cashier', 'U_KAS')) #>> '{day,state}') || ' '
  || (zz.js(zz.eri('cd_main_2027-02-09', 'accountant', 'U_ACC')) #>> '{day,state}') || ' | '
  || zz.sigs('cd_main_2027-02-09')
  || ' | ' || (zz.st() ->> 'eriDays'),
  '^partial partial \| 7A1B2C null 123456789,7A1B2C null 123456789 \| 0$');
select zz.chk('C2b qog''oz usulida tekshirilmagan ERI — asl nusxa chop etilgach to''liq (qog''oz belgisi kabi); sinov davriga baribir sanalmaydi',
  (zz.js(zz.as('U_KAS', $x$select public.kassa_print_mark('book', 'cd_main_2027-02-09')::text$x$)) ->> 'mode') || ' '
  || zz.dst(zz.st(), 'cd_main_2027-02-09') || ' ' || (zz.st() ->> 'eriDays'),
  '^copy done 0$');
select zz.chk('C3 ERI ga o''tish: MM emas; izohsiz rad; 3 kun bo''lmasa rad; tekshirilmagan ERI kunlari sinovga sanalmaydi — yana rad',
  zz.cfg('{"mode":"eri","note":"Sinov davri tugadi"}', 'U_FM') || ' | ' || zz.cfg('{"mode":"eri"}') || ' | ' || zz.cfg('{"mode":"eri","note":"Sinov davri tugadi"}') || ' | '
  || (zz.js(zz.eri('cd_main_2027-02-10', 'cashier', 'U_KAS')) #>> '{day,state}') || (zz.js(zz.eri('cd_main_2027-02-10', 'accountant', 'U_FM')) #>> '{day,state}')
  || (zz.js(zz.eri('cd_main_2027-02-11', 'cashier', 'U_KAS')) #>> '{day,state}') || (zz.js(zz.eri('cd_main_2027-02-11', 'accountant', 'U_ACC')) #>> '{day,state}')
  || ' ' || (zz.st() ->> 'eriDays') || ' | ' || zz.cfg('{"mode":"eri","note":"Sinov davri tugadi"}'),
  '^ERR 42501 \[fin:ko4_rights\].* \| ERR 22023 \[fin:ko4_note\].* \| ERR 22023 \[fin:ko4_pilot\].* \| partialpartialpartialpartial 0 \| ERR 22023 \[fin:ko4_pilot\].*$');
-- E-IMZO serveri tekshiruvi (hali ulanmagan) imzolarni tasdiqlaganini taqlid qilamiz
select null from zz.raw($x$update public.fin_ko4_signs set verified = true where method = 'eri' returning 1$x$);
select zz.chk('C3b server tekshirgan ERI imzolari (verified) — kunlar to''liq, sinov davri 3 kun; Direktor ERI ga o''tkazadi',
  (select zz.dst(s, 'cd_main_2027-02-10') || zz.dst(s, 'cd_main_2027-02-11') || ' ' || (s ->> 'eriDays') from (select zz.st() s) x)
  || ' | ' || (zz.js(zz.cfg('{"mode":"eri","note":"Sinov davri tugadi"}')) ->> 'mode'),
  '^donedone 3 \| eri$');
select zz.chk('C4 ERI usulida qog''oz imzoli kun to''liq emas; ERI kunlar to''liq; usul kim o''zgartirgani',
  (select zz.dst(s, 'cd_main_2027-02-08') || ' ' || zz.dst(s, 'cd_main_2027-02-09') || ' ' || (s ->> 'mode') || ' ' || (s #>> '{cfg,byName}')
          || ' ' || (s #>> '{summary,done}') || (s #>> '{summary,partial}') || (s #>> '{summary,none}') from (select zz.st() s) x),
  '^partial done eri Sinov Direktor 311$');
select null from zz.raw($x$update public.cash_days set "reopenCount" = 1 where id = 'cd_main_2027-02-09' returning 1$x$);
select zz.chk('C5 qayta ochilgan kun: eski imzolar almashtirilgan, varaq yana imzosiz; yangi imzo yangi nusxaga',
  (select zz.dst(s, 'cd_main_2027-02-09') || ' ' || (select e ->> 'replaced' from jsonb_array_elements(s -> 'days') e where e ->> 'dayId' = 'cd_main_2027-02-09')
             || ' ' || (s ->> 'eriDays') from (select zz.st() s) x)
  || ' | ' || (zz.js(zz.eri('cd_main_2027-02-09', 'cashier', 'U_KAS')) #>> '{day,version}'),
  '^none 2 2 \| 1$');
select zz.chk('C6 olib tashlash: buxgalter emas, sababsiz emas; Direktor sabab bilan — varaq qisman; MM qog''ozga qaytaradi',
  zz.sg('{"dayId":"cd_main_2027-02-10","role":"accountant","clear":true,"reason":"Xato imzo"}', 'U_ACC') || ' | '
  || zz.sg('{"dayId":"cd_main_2027-02-10","role":"accountant","clear":true}', 'U_DIR') || ' | '
  || (zz.js(zz.sg('{"dayId":"cd_main_2027-02-10","role":"accountant","clear":true,"reason":"Xato imzo"}', 'U_DIR')) #>> '{day,state}') || ' | '
  || (zz.js(zz.cfg('{"mode":"paper"}', 'U_FM')) ->> 'mode') || ' ' || zz.dst(zz.st(), 'cd_main_2027-02-08'),
  '^ERR 42501 \[fin:ko4_rights\].* \| ERR 22023 \[fin:ko4_reason\].* \| partial \| paper done$');

-- ---------- (E) audit 2026-12-15 (A8-F9): rad etilgan / tekshirilmagan ERI (qog'oz va ERI usulida) ----------
select null from zz.raw($x$update public.fin_ko4_signs set verified = false where "dayId" = 'cd_main_2027-02-11' and role = 'accountant' returning 1$x$);
select zz.chk('E1 qog''oz usuli: server rad etgan ERI (verified = false) chop etilgan varaqda ham hisoblanmaydi; tekshirilmagani — chop etilgach hisoblanadi',
  zz.dst(zz.st(), 'cd_main_2027-02-11') || ' '
  || (zz.js(zz.as('U_KAS', $x$select public.kassa_print_mark('book', 'cd_main_2027-02-11')::text$x$)) ->> 'mode') || ' '
  || zz.dst(zz.st(), 'cd_main_2027-02-11') || ' | '
  || zz.raw($x$update public.fin_ko4_signs set verified = null where "dayId" = 'cd_main_2027-02-11' and role = 'accountant' returning 1$x$) || ' '
  || zz.dst(zz.st(), 'cd_main_2027-02-11'),
  '^partial copy partial \| 1 done$');
select null from zz.raw($x$update public.fin_ko4_cfg set mode = 'eri' where id = 'main' returning 1$x$);
select zz.chk('E2 ERI usuli: tekshirilmagan ERI imzosi chop etilgan varaqda ham to''liq emas; tekshirilgach — to''liq',
  zz.dst(zz.st(), 'cd_main_2027-02-11') || ' | '
  || zz.raw($x$update public.fin_ko4_signs set verified = true where "dayId" = 'cd_main_2027-02-11' returning 1$x$) || ' '
  || zz.dst(zz.st(), 'cd_main_2027-02-11'),
  '^partial \| 1 done$');
select null from zz.raw($x$update public.fin_ko4_cfg set mode = 'paper' where id = 'main' returning 1$x$);

-- ---------- (D) jadval himoyasi ----------
select zz.chk('D1 to''g''ridan-to''g''ri yozish rad (foydalanuvchi va jadval egasi)',
  zz.as('U_DIR', $x$insert into public.fin_ko4_cfg (id, mode) values ('main', 'eri') returning 1$x$) || ' | '
  || zz.sys($x$update public.fin_ko4_signs set method = 'paper' returning 1$x$) || ' | ' || zz.sys($x$delete from public.fin_ko4_signs returning 1$x$),
  '^ERR 42501 .* \| ERR 42501 \[fin:ko4_rpc_only\].* \| ERR 42501 \[fin:ko4_rpc_only\]');
select zz.chk('D2 jadvalni o''qish: buxgalter ko''radi, kassir — yo''q (kassir faqat holat funksiyasi orqali)',
  zz.as('U_ACC', 'select count(*)::text from public.fin_ko4_signs') || ' ' || zz.as('U_KAS', 'select count(*)::text from public.fin_ko4_signs'),
  '^[1-9][0-9]* 0$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
