-- =====================================================================
-- test-kassa-z-off.sql — moliya reliz 63: onlayn kassa Z-hisoboti tekshiruvini vaqtincha o'chirish (egasi, 2026-12-24) sinovi:
--   (A) o'chirishdan oldin — hammasi avvalgidek: mos kelmagan Z izohsiz tekshirilmaydi, nazorat ro'yxatida;
--   (B) kim o'chiradi: faqat Direktor, faqat true / false; o'zgarish audit jurnalida (kim, qachon); takror bosish ro'yxatni o'zgartirmaydi;
--   (C) o'chirilgan paytda: kun Z siz yopiladi va izohsiz tekshiriladi, nazorat va oy oxiri ro'yxati to'smaydi, hech qayerda «mos» yo'q;
--       kiritilgan Z yozuvi va avval tekshirilgan kun o'zgarmaydi; fiskal chek raqami baribir majburiy;
--   (D) qayta yoqish: shu kundan (yopilgan bo'lsa — ertadan); o'chirilgan kunlar «tekshirilmagan» bo'lib qoladi; o'sha kunning o'zida — bekor.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-kassa-z-off.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov ismlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.cash_docs) then
    raise exception 'test-kassa-z-off.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
-- p_uid: foydalanuvchi (authenticated); null — mehmon (anon); '#service' — server (service_role, cron kabi: foydalanuvchisiz)
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' when p_uid = '#service' then '{"role":"service_role"}'
                                                else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; elsif p_uid = '#service' then execute 'set local role service_role'; else execute 'set local role authenticated'; end if;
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
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create table if not exists zz.v (k text primary key, v text);
truncate zz.res; truncate zz.v;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.put(p_k text, p_v text) returns text language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; return p_v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.id(p_k text) returns text language sql as $$ select zz.js(v) ->> 'id' from zz.v where k = p_k $$;
-- JSON javobdan maydon; javob xato matni bo'lsa — matnning o'zi (tekshiruv ERR bilan to'xtamaydi, FAIL bo'lib ko'rinadi)
create or replace function zz.f(p text, variadic p_path text[]) returns text language sql as $$
  select case when p ~ '^\s*\{' and zz.js(p) is not null then (zz.js(p) #>> p_path) else left(coalesce(p, '<null>'), 300) end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
create or replace function zz.rpc(p_uid text, p_fn text, p_json text) returns text language sql as $$
  select zz.as(p_uid, format('select public.%I(%L::jsonb)::text', p_fn, p_json)) $$;
create or replace function zz.appr(p_uid text, p_id text) returns text language sql as $$
  select zz.as(p_uid, format('select public.kassa_doc_approve(%L)::text', p_id)) $$;
create or replace function zz.pay(p_uid text, p_id text) returns text language sql as $$
  select zz.as(p_uid, format('select public.kassa_doc_pay(%L)::text', p_id)) $$;
create or replace function zz.void(p_uid text, p_id text, p_reason text) returns text language sql as $$
  select zz.as(p_uid, format('select public.kassa_doc_void(%L, %L)::text', p_id, p_reason)) $$;
-- Qo'lda naqd o'quv to'lovi: (uid, payId, o'quvchi, summa, to'lovchi, fiskal chek №)
create or replace function zz.tui(p_uid text, p_id text, p_sid text, p_amount numeric, p_payer text, p_fiscal text) returns text language sql as $$
  select zz.as(p_uid, format('select public.record_manual_payment(%L, %L, %s, %L, null, %L, %L, %L, null, %L::jsonb)::text',
                             p_id, p_sid, p_amount, 'cash', '', '', p_payer, jsonb_build_object('fiscalNo', p_fiscal)::text)) $$;
-- Kunning Z holati (kun varag'idan), kunni yopish, tekshirish, sozlama
create or replace function zz.z(p_day text) returns jsonb language sql as $$
  select zz.js(zz.as('U_FM', format('select public.kassa_day_book(%L, %L)::text', 'main', p_day))) -> 'day' -> 'z' $$;
create or replace function zz.cl(p_day text, p_z text default null) returns text language sql as $$
  select zz.rpc('U_KAS', 'kassa_day_close', (jsonb_build_object('desk', 'main', 'day', p_day, 'counted', app.kassa_day_balance('cd_main_' || p_day))
                                             || case when p_z is null then '{}'::jsonb else jsonb_build_object('z', p_z::jsonb) end)::text) $$;
create or replace function zz.vf(p_day text) returns text language sql as $$
  select zz.f(zz.as('U_FM', format('select public.kassa_day_verify(%L, %L, true)::text', 'main', p_day)), 'day', 'status') $$;
create or replace function zz.set(p_uid text, p_json text) returns text language sql as $$
  select coalesce(zz.f(zz.rpc(p_uid, 'fin_org_set', p_json), 'extra', 'zOff'), '-') $$;
create or replace function zz.mc() returns text language sql as $$   -- oy oxiri ro'yxatidagi «z» bandi: daraja, kunlar soni, o'chirilganlari
  select (x ->> 'level') || ':' || (x ->> 'n') || ':' || (x ->> 'off')
    from jsonb_array_elements(zz.js(zz.as('U_DIR', $q$select public.kassa_month_check('main', '2027-01')::text$q$)) -> 'items') x where x ->> 'code' = 'z' $$;
create or replace function zz.ck() returns jsonb language sql as $$ select zz.js(zz.as('U_FM', $q$select public.kassa_checks('main')::text$q$)) $$;
create or replace function zz.st() returns text language sql as $$
  select (x ->> 'on') || '/' || coalesce(x ->> 'from', '-') from (select zz.js(zz.as('U_KAS', $q$select public.kassa_state('main')::text$q$)) -> 'zCheck' as x) q $$;

-- ---------- Urug' (triggerlarsiz; to'qima ma'lumot) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_KAS2','k2@x','Sinov Kassir Ikki','kassir','active','[]'),
  ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'), ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1','T-1','Sinov A',5,'A','uz','',1,'[]'), ('s2','T-2','Sinov B',5,'A','uz','',2,'[]');
insert into public.staff (id, "staffId", name, position) values ('st1','IQX-T1','Sinov Zavxoz','Zavxoz');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status) values
  ('ia','T-1','Sinov A','2027-01',1000000,0,'pending'), ('ib','T-2','Sinov B','2027-01',1000000,0,'pending');
insert into public.fin_counterparties (id, kind, name, stir, active) values
  ('cp_bank','bank','Sinov Bank','',true), ('cp_sup','supplier','Sinov Ta''minot MChJ','',true);
set local session_replication_role = origin;
select zz.clock('2027-01-04 10:00+05');

-- ---------- (A) tekshiruv yoqilgan (standart holat) ----------
select left(zz.as('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":"2027-01-04","t1":1000000,"l1":200000,"cashLimit":3000000}')::text$q$), 0)
    || left(zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":2000000,"startDay":"2027-01-04"}')::text$q$), 0);
select zz.put('P1', zz.tui('U_KAS', 'man_zo_0001', 'T-1', 600000, 'Sinov Ota', '111'));
select zz.put('CL1', zz.cl('2027-01-04', '{"no":"Z-1","cash":600000,"card":0}'));
select zz.chk('A1 standart holat: tekshiruv yoqilgan; 1-kun Z mos va tekshirildi', zz.st() || ' ' || zz.f(zz.get('CL1'), 'day', 'z', 'ok') || ' ' || zz.vf('2027-01-04'), '^true/- true verified$');
select zz.clock('2027-01-05 10:00+05');
select zz.put('P2', zz.tui('U_KAS', 'man_zo_0002', 'T-2', 400000, 'Sinov Ona', '112'));
select zz.put('CL2', zz.cl('2027-01-05', '{"no":"Z-2","cash":390000,"card":0}'));
select zz.chk('A2 2-kun: Z 10 000 ga mos emas — izohsiz tekshirilmaydi, nazorat ro''yxatida, oy oxirida ogohlantirish',
  (zz.z('2027-01-05') ->> 'ok') || ' | ' || zz.vf('2027-01-05') || ' | ' || jsonb_array_length(zz.ck() -> 'zreport') || ' | ' || zz.mc(),
  '^false \| ERR 22023 \[kassa:z_note\].* \| 1 \| warn:1:0$');
select zz.put('EV', (select md5(string_agg(e::text, '|' order by e.id)) from public.cash_day_events e where e.kind = 'zreport'));

-- ---------- (B) kim o'chiradi ----------
select zz.chk('B1 kassir, Moliya menejeri, buxgalter — rad; mehmon — rad; qiymat faqat true / false',
  left(zz.set('U_KAS', '{"zCheck":false}'), 9) || ' ' || left(zz.set('U_FM', '{"zCheck":false}'), 9) || ' ' || left(zz.set('U_ACC', '{"zCheck":false}'), 9) || ' '
  || left(zz.set(null, '{"zCheck":false}'), 9) || ' ' || left(zz.set('U_DIR', '{"zCheck":"yoq"}'), 9) || ' ' || left(zz.set('U_DIR', '{"zCheck":null}'), 9) || ' ' || zz.st(),
  '^ERR 42501 ERR 42501 ERR 42501 ERR 42501 ERR 22023 ERR 22023 true/-$');
select zz.put('AU', (select count(*)::text from public.change_log));
select zz.chk('B2 Direktor o''chiradi: hali tekshirilmagan eng eski kundan (05.01); holat sahifada', zz.js(zz.set('U_DIR', '{"zCheck":false}')) -> 0 ->> 'from' || ' ' || zz.st(), '^2027-01-05 false/2027-01-05$');
select zz.chk('B3 o''zgarish audit jurnalida (bitta yangi yozuv, Direktor nomidan)',
  (select count(*) from public.change_log)::int - zz.get('AU')::int || ' ' || (select a::text ~ 'U_DIR' and a::text ~ 'zOff' from public.change_log a where a.tbl = 'fin_org' order by a.id desc limit 1)::text, '^1 true$');
select zz.chk('B4 yana o''chirish va boshqa sozlamani saqlash — davr o''zgarmaydi',
  jsonb_array_length(zz.js(zz.set('U_DIR', '{"zCheck":false}'))) || ' ' || jsonb_array_length(zz.js(zz.set('U_DIR', '{"cashLimit":4000000}'))) || ' ' || zz.st(), '^1 1 false/2027-01-05$');

-- ---------- (C) o'chirilgan paytda ----------
select zz.chk('C1 2-kun: kiritilgan Z ko''rinadi, lekin farq / mos / kutilgan summa yo''q; izohsiz tekshirildi',
  (select (z ->> 'off') || ' ' || (z ->> 'applies') || ' ' || (z ->> 'no') || ' ' || (z ->> 'cash') || ' ' || (z ?| array['ok','diffCash','diffCard','expCash','expCard']) from (select zz.z('2027-01-05') z) q)
  || ' ' || zz.vf('2027-01-05'), '^true false Z-2 390000 false verified$');
select zz.chk('C2 1-kun (o''chirishdan oldin tekshirilgan) natijasi o''zgarmadi', zz.z('2027-01-04') ->> 'ok', '^true$');
select zz.chk('C3 davr ichida, lekin o''chirishdan OLDIN tekshirilgan kun — eski natijasi bilan qoladi',
  app.kassa_z_off('2027-01-06', now() - interval '1 day') || ' ' || app.kassa_z_off('2027-01-06') || ' ' || app.kassa_z_off('2027-01-04'), '^false true false$');
select zz.clock('2027-01-06 10:00+05');
select zz.chk('C4 fiskal chek raqami baribir majburiy (naqd o''quv to''lovi)', zz.tui('U_KAS', 'man_zo_0003', 'T-1', 100000, 'Sinov Ota', ''), '^ERR ');
select zz.put('P4', zz.tui('U_KAS', 'man_zo_0004', 'T-1', 100000, 'Sinov Ota', '113'));
select zz.chk('C5 ochiq kun: Z kerak emas', (zz.z('2027-01-06') ->> 'needed') || ' ' || (zz.z('2027-01-06') ->> 'off'), '^false true$');
select zz.chk('C6 3-kun Z siz yopildi, izohsiz tekshirildi', zz.f(zz.cl('2027-01-06'), 'day', 'status') || ' ' || zz.vf('2027-01-06'), '^closed verified$');
select zz.chk('C7 nazorat: Z bandi bo''sh, lekin o''chirilgani ko''rinadi; oy oxiri — «ma''lumot», «joyida» emas',
  jsonb_array_length(zz.ck() -> 'zreport') || ' ' || (zz.ck() -> 'zCheck' ->> 'on') || ' ' || zz.mc(), '^0 false info:0:2$');
select zz.chk('C8 oylik hisobot va oylik paket: off belgisi, «ok» yo''q; ogohlantirish yo''q; kunlik Telegram ma''lumoti — ok yo''q',
  (select string_agg(coalesce(d -> 'z' ->> 'ok', '-') || coalesce(d -> 'z' ->> 'off', '-'), ',' order by d ->> 'day')
     from jsonb_array_elements(zz.js(zz.as('U_DIR', $q$select public.kassa_month_report('main', '2027-01')::text$q$)) -> 'days') d)
  || ' | ' || (select string_agg(coalesce(d -> 'z' ->> 'ok', '-') || coalesce(d -> 'z' ->> 'off', '-') || coalesce(d -> 'z' ->> 'no', '-'), ',' order by d ->> 'day')
     from jsonb_array_elements(zz.js(zz.as('U_DIR', $q$select public.kassa_month_pack('main', '2027-01')::text$q$)) -> 'days') d)
  || ' | ' || (select count(*) from jsonb_array_elements(zz.js(zz.as('U_DIR', $q$select public.kassa_month_report('main', '2027-01')::text$q$)) -> 'warnings') w where w ->> 'code' = 'z')
  || ' | ' || coalesce(app.kassa_daily('2027-01-06') #>> '{control,z,ok}', '-'),
  '^true-,-true,-true \| true-Z-1,-trueZ-2,-true- \| 0 \| -$');
select zz.chk('C9 Z yozuvlari (kun jurnali) o''zgarmadi', case when zz.get('EV') = (select md5(string_agg(e::text, '|' order by e.id)) from public.cash_day_events e where e.kind = 'zreport') then 'bir xil' else 'farq' end, '^bir xil$');

-- ---------- (D) qayta yoqish ----------
select zz.clock('2027-01-07 10:00+05');
select zz.put('P5', zz.tui('U_KAS', 'man_zo_0005', 'T-2', 50000, 'Sinov Ona', '114'));
select zz.chk('D1 kun ochiq paytda yoqildi — shu kundan tekshiriladi', zz.js(zz.set('U_DIR', '{"zCheck":true}')) -> 0 ->> 'to' || ' ' || zz.st() || ' ' || (zz.z('2027-01-07') ->> 'needed'), '^2027-01-07 true/- true$');
select zz.chk('D2 yoqilgach: Z siz yopilgan kun izohsiz tekshirilmaydi; nazoratda faqat shu kun; o''chirilgan 2 kun «tekshirilmagan» qoladi',
  zz.f(zz.cl('2027-01-07'), 'day', 'z', 'ok') || ' ' || left(zz.vf('2027-01-07'), 23) || ' ' || (select string_agg(x ->> 'day', ',') from jsonb_array_elements(zz.ck() -> 'zreport') x) || ' ' || zz.mc()
  || ' ' || (zz.z('2027-01-05') ->> 'off') || (zz.z('2027-01-06') ->> 'off'), '^false ERR 22023 \[kassa:z_note 2027-01-07 warn:1:2 truetrue$');
select zz.chk('D3 bir kunda o''chirib yoqish — bekor bo''ladi: 07.01 yana Z talab qiladi',
  jsonb_array_length(zz.js(zz.set('U_DIR', '{"zCheck":false}'))) || (zz.z('2027-01-07') ->> 'off') || ' ' || jsonb_array_length(zz.js(zz.set('U_DIR', '{"zCheck":true}'))) || (zz.z('2027-01-07') ->> 'ok'), '^2true 1false$');
select zz.set('U_DIR', '{"zCheck":false}');
select zz.clock('2027-01-08 10:00+05');
select zz.put('P6', zz.tui('U_KAS', 'man_zo_0006', 'T-2', 70000, 'Sinov Ona', '115'));
select zz.put('CL8', zz.cl('2027-01-08'));
select zz.put('ON8', zz.set('U_DIR', '{"zCheck":true}'));
select zz.chk('D4 bugungi kun yopilgandan keyin yoqilsa — ertadan; yopilgan kunga orqaga qarab talab yo''q',
  zz.js(zz.get('ON8')) -> 1 ->> 'to' || ' ' || (zz.z('2027-01-08') ->> 'off') || ' ' || app.kassa_z_off('2027-01-09') || ' ' || zz.st(), '^2027-01-09 true false true/-$');
select zz.chk('D5 yana yoqish — o''zgarmaydi', jsonb_array_length(zz.js(zz.set('U_DIR', '{"zCheck":true}')))::text, '^2$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  (olindi: ' || coalesce(left(got, 700), '<null>') || ' ; kutilgan: ' || pat || ')' end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
