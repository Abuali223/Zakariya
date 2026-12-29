-- =====================================================================
-- test-otp-reserve.sql — SMS kod chegaralari bazada bitta qadamda (public.otp_reserve, auth-hardening.sql). Bo'sh sinov bazasida.
--   Parallel (poyga) qismi — test-otp-reserve-race.sh.  Ishlatish: psql -d <baza> -f migration/test-otp-reserve.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset pager off
create or replace function pg_temp.chk(n text, c boolean) returns text language sql as $$ select case when c then 'PASS ' else 'FAIL ' end || n $$;
create or replace function pg_temp.r(ph text, pr text, ipx text, lim jsonb default '{}') returns jsonb language sql as $$
  select public.otp_reserve(ph, pr, 'x', now() + interval '3 min', null, ipx,
    '{"phoneHour":5,"ipHour":20,"hour":400,"day":2000,"regHour":240,"regDay":1200,"resend":60}'::jsonb || lim) $$;
begin;
delete from public.otp_codes;
select pg_temp.chk('birinchi so‘rov — ok va id', (r->>'ok')::boolean and (r->>'id') is not null) from pg_temp.r('998900001001', 'register', '198.51.100.1') r;
select pg_temp.chk('qator «yuborilmoqda» holida: tekshirib bo‘lmaydi', consumed and attempts = 0 and ip = '198.51.100.1') from public.otp_codes where phone = '998900001001';
select pg_temp.chk('60 soniya ichida qayta — rad, kutish bilan', r->>'reason' = 'resend' and (r->>'wait')::int between 1 and 60) from pg_temp.r('998900001001', 'register', '198.51.100.1') r;
select pg_temp.chk('boshqa maqsad (parol tiklash) — kutishsiz', (r->>'ok')::boolean) from pg_temp.r('998900001001', 'reset', '198.51.100.1') r;
insert into public.otp_codes(phone, "codeHash", purpose, "expiresAt", ip, "createdAt") select '998900001002', 'x', 'reset', now(), '198.51.100.9', now() - interval '10 min' from generate_series(1, 5);
select pg_temp.chk('raqam: soatiga 5 tadan keyin rad', r->>'reason' = 'phone') from pg_temp.r('998900001002', 'reset', '198.51.100.2') r;
select pg_temp.chk('IP chegarasi', r->>'reason' = 'ip') from pg_temp.r('998900001003', 'reset', '198.51.100.9', '{"ipHour":5}') r;
select pg_temp.chk('ishonchli IP (kattaroq chegara) — o‘tadi', (r->>'ok')::boolean) from pg_temp.r('998900001003', 'reset', '198.51.100.9', '{"ipHour":300}') r;
select pg_temp.chk('umumiy soatlik chegara', r->>'reason' = 'hour' and (r->>'n')::int = 8) from pg_temp.r('998900001004', 'reset', '198.51.100.3', '{"hour":8}') r;
select pg_temp.chk('umumiy kunlik chegara', r->>'reason' = 'day') from pg_temp.r('998900001004', 'reset', '198.51.100.3', '{"day":8}') r;
select pg_temp.chk('ro‘yxat ulushi to‘lsa — ro‘yxat rad', r->>'reason' = 'regHour') from pg_temp.r('998900001004', 'register', '198.51.100.3', '{"regHour":1}') r;
select pg_temp.chk('… parol tiklash esa o‘tadi', (r->>'ok')::boolean) from pg_temp.r('998900001004', 'reset', '198.51.100.3', '{"regHour":1}') r;
select pg_temp.chk('rad etilgan so‘rov qator qoldirmaydi', count(*) = 9) from public.otp_codes;
update public.otp_codes set "createdAt" = now() - interval '2 hours';
select pg_temp.chk('eski (1 soatdan oshgan) kodlar soatlikka kirmaydi', (r->>'ok')::boolean) from pg_temp.r('998900001005', 'reset', '198.51.100.3', '{"hour":1}') r;
select pg_temp.chk('mijoz (anon / kirgan foydalanuvchi) chaqira olmaydi', not has_function_privilege('anon', p, 'execute') and not has_function_privilege('authenticated', p, 'execute') and has_function_privilege('service_role', p, 'execute'))
  from (values ('public.otp_reserve(text,text,text,timestamptz,text,text,jsonb)')) v(p);
rollback;
