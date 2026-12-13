-- =====================================================================
-- test-fin-cert.sql — moliya ish rejasi 5-bosqichi, F5.4 (fin-cert.sql) sinovi: ota-ona ma'lumotnomasi (QR) va ish beruvchi dalolatnomasi.
--   (A) huquq va kiritma; (B) ota-ona ma'lumotnomasi: to'lovlar, provayder qaytargani, kassadan qaytarilgan pul, tashkilot to'lagani alohida;
--   raqam o'zgarmaydi (qayta chop etish), ma'lumot o'zgarsa — yangi raqam va eskisi almashtirilgan; QR tekshiruvi (ismsiz); (C) ish beruvchi
--   dalolatnomasi: hisoblangan / to'langan, farq; (D) jurnal, bekor qilish; (E) jadval faqat RPC orqali, o'chirilmaydi; raqamlar uzluksiz.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-cert.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.payments) or exists (select 1 from public.fin_certs) then
    raise exception 'test-fin-cert.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  begin execute p_q into r;
  exception when others then get stacked diagnostics v_hint = pg_exception_hint; r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm; end;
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
create or replace function zz.f(p_fn text, p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.%I(%L)::text', p_fn, p)) $$;
create or replace function zz.pv(p jsonb, p_uid text default 'U_ACC') returns jsonb language sql as $$ select zz.js(zz.f('fin_cert_preview', p, p_uid)) $$;
create or replace function zz.is(p jsonb, p_uid text default 'U_ACC') returns jsonb language sql as $$ select zz.js(zz.f('fin_cert_issue', p, p_uid)) $$;
create or replace function zz.vf(p_tok text) returns jsonb language sql as $$ select zz.js(zz.as(null, format('select public.verify_cert(%L)::text', p_tok))) $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
update public.fin_org set "nameUz" = 'Sinov maktabi', stir = '000000999' where id = 'main';
insert into public.students (id, "studentId", name, grade, "classLetter") values
  ('d1', 'st1', 'Karimova Aziza', 5, 'A'), ('d2', 'st2', 'Sinov Ikki', 7, 'B');
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt", "contractNo", "contractDate") values
  ('cpo', 'org', 'Sinov Zavod MChJ', '000000201', true, '2026-12-01 09:00+05', '12/27', '2027-01-05'),
  ('cps', 'supplier', 'Sinov Ta''minotchi', '000000101', true, '2026-12-01 09:00+05', '', null);
insert into public.invoices (id, "studentId", "studentName", month, amount, status, "createdAt") values
  ('i1', 'st1', 'Karimova Aziza', '2027-02', 500000, 'partial', '2027-02-01 08:00+05'),
  ('i2', 'st2', 'Sinov Ikki', '2027-02', 300000, 'paid', '2027-02-01 08:00+05'),
  ('i3', 'st2', 'Sinov Ikki', '2027-02', 100000, 'canceled', '2027-02-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p1', 'st1', null, 'click', 600000, 'applied', 'Sinov Ota', '2027-01-03 10:00+05', null, '2027-01-03 10:00+05'),
  ('p3', 'st1', null, 'payme', 80000, 'reversed', '', '2027-01-07 14:00+05', '2027-02-01 10:00+05', '2027-01-07 14:00+05'),
  ('p4', 'st1', 'i1', 'bank', 400000, 'applied', '', '2027-02-12 09:00+05', null, '2027-02-12 09:00+05'),
  ('p5', 'st2', 'i2', 'bank', 300000, 'applied', '', '2027-02-15 09:00+05', null, '2027-02-15 09:00+05'),
  ('p6', 'st1', null, 'click', 100000, 'applied', '', '2026-12-30 09:00+05', null, '2026-12-30 09:00+05'),
  ('p7', 'st1', null, 'uzum', 70000, 'pending', '', null, null, '2027-02-20 09:00+05');
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", active, kind) values
  ('ba1', '20208000000000000001', '00001', 'Sinov bank', 'Asosiy hisob', '2027-01-01', true, 'bank');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "counterpartyId", hash, state,
                                   "articleId", "linkSrc", "linkId", "decidedAt") values
  ('bl1', 'ba1', 'imp1', '2027-02-12', 'in', 400000, '01', 'Sinov Zavod MChJ', 'cpo', md5('bl1') || md5('bl1x'), 'done', 'IN-01', 'pay', 'p4', '2027-02-13 09:00+05'),
  ('bl2', 'ba1', 'imp1', '2027-02-15', 'in', 300000, '02', 'Sinov Zavod MChJ', 'cpo', md5('bl2') || md5('bl2x'), 'done', 'IN-01', 'pay', 'p5', '2027-02-16 09:00+05');
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", "postedAt", amount, "clientRef", "sourceSnapshot") values
  ('kd1', 'sinov', 'KO2', 'out_refund', 'posted', 2027, 1, '2027-03-05', 'day1', '2027-03-05 12:00+05', 50000, 'cr1', '{"studentId":"st1","target":"invoice"}'),
  ('kd2', 'sinov', 'KO2', 'out_refund', 'draft', 2027, null, '2027-03-06', null, null, 30000, 'cr2', '{"studentId":"st1","target":"invoice"}');
set local session_replication_role = origin;
select zz.clock('2027-03-20 10:00+05');

-- ---------- A) huquq va kiritma ----------
select zz.chk('A1 kassir — rad', zz.f('fin_cert_preview', '{"kind":"parent","sid":"st1","year":"2027"}', 'U_KAS'), '^ERR 42501 \[fin:cert_rights\]');
select zz.chk('A2 mehmon — RPC yopiq', zz.f('fin_cert_issue', '{"kind":"parent","sid":"st1","year":"2027"}', null), '^ERR 42501');
select zz.chk('A3 noma''lum tur, noto''g''ri davr, kelajak yil, noma''lum o''quvchi',
  zz.f('fin_cert_preview', '{"kind":"x"}') || ' | ' || zz.f('fin_cert_preview', '{"kind":"parent","sid":"st1","from":"2027-01-01"}') || ' | '
  || zz.f('fin_cert_preview', '{"kind":"parent","sid":"st1","year":"2028"}') || ' | ' || zz.f('fin_cert_preview', '{"kind":"parent","sid":"zz9","year":"2027"}'),
  '^ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:cert_future\].* \| ERR P0002 \[fin:cert_student\]');

-- ---------- B) ota-ona ma'lumotnomasi ----------
select zz.chk('B1 oldindan ko''rish: jami 550 000 (600 000 + 80 000 − 80 000 qaytarilgan − 50 000 kassadan), oylar, tashkilot to''lagani alohida',
  (select (v #>> '{data,total}') || ' ' || (v #>> '{data,months}') || ' org=' || (v #>> '{data,orgPaid,count}') || '/' || (v #>> '{data,orgPaid,amount}')
          || ' rows=' || jsonb_array_length(v #> '{data,rows}') || ' ' || (v #>> '{data,to}') || ' cur=' || coalesce(v ->> 'current', 'null')
          || ' ' || (v #>> '{data,student,short}') || ' ' || (v #>> '{org,nameUz}')
     from (select zz.pv('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') v) s),
  '^550000 \{"2027-01": 680000, "2027-02": -80000, "2027-03": -50000\} org=1/400000 rows=4 2027-03-20 cur=null Aziza K\. Sinov maktabi$');
select zz.chk('B2 berish: ОМ-2027/0001, QR kaliti, nusxa 1', (select (v ->> 'no') || ' ' || (v ->> 'reprint') || ' ' || (v ->> 'prints') || ' ' || ((v ->> 'token') ~ '^[0-9a-f]{32}$')
     from (select zz.is('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') v) s), '^ОМ-2027/0001 false 1 true$');
select zz.chk('B3 qayta chop etish — raqam va QR o''zgarmaydi, nusxa 2 (ID orqali ham)',
  (select (v ->> 'no') || ' ' || (v ->> 'reprint') || ' ' || (v ->> 'prints') || ' ' || ((v ->> 'token') = (select token from public.fin_certs where no = 'ОМ-2027/0001'))
     from (select zz.is('{"kind":"parent","sid":"d1","year":"2027","payer":"Karimov Anvar"}', 'U_DIR') v) s)
  || ' | ' || (zz.pv('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') #>> '{current,same}'),
  '^ОМ-2027/0001 true 2 true \| true$');
-- yangi to'lov — ma'lumot o'zgardi
set local session_replication_role = replica;
update public.payments set status = 'applied', "receivedAt" = '2027-03-10 09:00+05' where id = 'p7';
set local session_replication_role = origin;
-- (bir so'rovda yozilgan qator shu so'rovning o'zida ko'rinmaydi — natija avval vaqtinchalik jadvalga)
create temp table t_b4 as select zz.is('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') v;
select zz.chk('B4 ma''lumot o''zgardi — yangi raqam ОМ-2027/0002, eskisi almashtirilgan', (select (v ->> 'no') || ' ' || (v ->> 'total') || ' ' || (v ->> 'replacedNo')
     from t_b4)
  || ' | ' || (select status || '>' || (select r.no from public.fin_certs r where r.id = c."replacedBy") from public.fin_certs c where no = 'ОМ-2027/0001'),
  '^ОМ-2027/0002 620000 ОМ-2027/0001 \| replaced>ОМ-2027/0002$');
select zz.chk('B5 QR: eskisi «almashtirilgan → yangi raqam»; yangisi amalda, qisqa ism, to''lovchi va ro''yxat yo''q',
  (select (v ->> 'status') || '>' || (v ->> 'replacedByNo') from (select zz.vf((select token from public.fin_certs where no = 'ОМ-2027/0001')) v) s) || ' | '
  || (select (v ->> 'valid') || ' ' || (v ->> 'status') || ' ' || (v ->> 'student') || ' ' || (v ->> 'grade') || ' ' || (v ->> 'total') || ' ' || (v ->> 'org') || ' '
             || (v ? 'payer') || (v ? 'rows') || (v ? 'data') || ' ' || (v::text ~ 'Karimova|Anvar|st1')
        from (select zz.vf((select token from public.fin_certs where no = 'ОМ-2027/0002')) v) s),
  '^replaced>ОМ-2027/0002 \| true active Aziza K\. 5 620000 Sinov maktabi falsefalsefalse false$');
select zz.chk('B6 faqat tashkilot to''lagan o''quvchiga ota-ona ma''lumotnomasi berilmaydi',
  zz.f('fin_cert_issue', '{"kind":"parent","sid":"st2","year":"2027"}'), '^ERR 22023 \[fin:cert_empty\]');

-- ---------- C) ish beruvchi dalolatnomasi ----------
select zz.chk('C1 tashkilot, fevral: 2 o''quvchi, hisoblangan 800 000 (bekor faktura yo''q), to''langan 700 000, farq 100 000',
  (select (v #>> '{data,party,name}') || ' ' || jsonb_array_length(v #> '{data,students}') || ' ' || (v #>> '{data,charged}') || '/' || (v #>> '{data,paid}')
          || ' ' || (v #>> '{data,diff}') || ' ' || (select string_agg((x ->> 'sid') || ':' || (x ->> 'charged') || '/' || (x ->> 'paid'), ',') from jsonb_array_elements(v #> '{data,students}') x)
     from (select zz.pv('{"kind":"employer","counterpartyId":"cpo","month":"2027-02"}', 'U_FM') v) s),
  '^Sinov Zavod MChJ 2 800000/700000 100000 st1:500000/400000,st2:300000/300000$');
create temp table t_c2 as select zz.is('{"kind":"employer","counterpartyId":"cpo","month":"2027-02"}') v;
select zz.chk('C2 berish: ИД-2027/0001 (o''z hisoblagichi); QR — tashkilot nomi, o''quvchilar soni',
  (select (v ->> 'no') from t_c2) || ' | '
  || (select (v ->> 'kind') || ' ' || (v ->> 'party') || ' ' || (v ->> 'students') || ' ' || (v ->> 'total') || ' ' || coalesce(v ->> 'student', '-')
        from (select zz.vf((select token from public.fin_certs where no = 'ИД-2027/0001')) v) s),
  '^ИД-2027/0001 \| employer Sinov Zavod MChJ 2 700000 -$');
select zz.chk('C3 ta''minotchi uchun dalolatnoma yo''q; to''lovsiz oy — berilmaydi',
  zz.f('fin_cert_preview', '{"kind":"employer","counterpartyId":"cps","month":"2027-02"}') || ' | '
  || zz.f('fin_cert_issue', '{"kind":"employer","counterpartyId":"cpo","month":"2026-11"}'),
  '^ERR P0002 \[fin:cert_party\].* \| ERR 22023 \[fin:cert_empty\]');

-- ---------- D) jurnal, bekor qilish ----------
select zz.chk('D1 jurnal: 2 ota-ona + 1 dalolatnoma; qidiruv ism va ID bo''yicha',
  (select (v #>> '{counts,parent}') || '/' || (v #>> '{counts,employer}') || ' ' || jsonb_array_length(v -> 'rows') || ' '
          || (select string_agg((x ->> 'no') || '=' || (x ->> 'status') || ':' || (x ->> 'prints'), ',') from jsonb_array_elements(v -> 'rows') x)
     from (select zz.js(zz.f('fin_cert_list', '{"year":"2027"}')) v) s) || ' | '
  || jsonb_array_length(zz.js(zz.f('fin_cert_list', '{"year":"2027","q":"aziza"}')) -> 'rows') || jsonb_array_length(zz.js(zz.f('fin_cert_list', '{"q":"st1"}')) -> 'rows')
  || jsonb_array_length(zz.js(zz.f('fin_cert_list', '{"kind":"employer"}')) -> 'rows'),
  '^2/1 3 ИД-2027/0001=active:1,ОМ-2027/0002=active:1,ОМ-2027/0001=replaced:2 \| 221$');
select zz.chk('D2 bekor qilish: sababsiz rad; sabab bilan — bekor, QR «bekor qilingan» va sanasi; chop etilmaydi; qayta bekor qilinmaydi',
  zz.f('fin_cert_revoke', jsonb_build_object('id', (select id from public.fin_certs where no = 'ОМ-2027/0002'), 'reason', 'x')) || ' | '
  || (zz.js(zz.f('fin_cert_revoke', jsonb_build_object('id', (select id from public.fin_certs where no = 'ОМ-2027/0002'), 'reason', 'Sinov: noto''g''ri to''lovchi'))) ->> 'status') || ' | '
  || (select (v ->> 'status') || ' ' || (v ->> 'revokedDay') from (select zz.vf((select token from public.fin_certs where no = 'ОМ-2027/0002')) v) s) || ' | '
  || zz.f('fin_cert_get', jsonb_build_object('id', (select id from public.fin_certs where no = 'ОМ-2027/0002'), 'print', true)) || ' | '
  || zz.f('fin_cert_revoke', jsonb_build_object('id', (select id from public.fin_certs where no = 'ОМ-2027/0002'), 'reason', 'Sinov: yana bir bor')),
  '^ERR 22023 \[fin:bad_input\].* \| revoked \| revoked 2027-03-20 \| ERR 22023 \[fin:cert_inactive\].* \| ERR 22023 \[fin:cert_inactive\]');
create temp table t_d3 as select zz.is('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') v;
select zz.chk('D3 bekor qilingandan keyin — keyingi raqam ОМ-2027/0003; get print — nusxa oshadi',
  ((select v from t_d3) ->> 'no') || ' '
  || (zz.js(zz.f('fin_cert_get', jsonb_build_object('id', (select id from public.fin_certs where no = 'ОМ-2027/0003'), 'print', true))) ->> 'prints'),
  '^ОМ-2027/0003 2$');

-- ---------- E) jadval himoyasi ----------
select zz.chk('E1 mijoz to''g''ridan-to''g''ri yoza olmaydi; buxgalter o''qiydi, kassir ko''rmaydi',
  zz.as('U_ACC', $q$insert into public.fin_certs (id, kind, year, seq, no, subject, "dateFrom", "dateTo", total, data, fp, token)
                   values ('ct_zzzzzzzzzz', 'parent', 2027, 99, 'X', 'd1', '2027-01-01', '2027-01-31', 1, '{}', md5('a'), md5('b')) returning id$q$) || ' | '
  || zz.as('U_ACC', 'select count(*)::text from public.fin_certs') || ' ' || zz.as('U_KAS', 'select count(*)::text from public.fin_certs'),
  '^ERR 42501 .* \| 4 0$');
select zz.chk('E2 egasi ham: o''zgartirish — faqat RPC orqali; o''chirish — rad',
  zz.q($q$update public.fin_certs set total = 1 where no = 'ОМ-2027/0003' returning no$q$) || ' | '
  || zz.q($q$delete from public.fin_certs where no = 'ОМ-2027/0003' returning no$q$),
  '^ERR 42501 \[fin:cert_rpc_only\].* \| ERR 42501 \[fin:cert_immutable\]');
select zz.chk('E3 raqamlar tur va yil bo''yicha uzluksiz; bitta amaldagi hujjat',
  (select string_agg(kind || ':' || seq, ',' order by kind, seq) from public.fin_certs) || ' '
  || (select count(*) from public.fin_certs where status = 'active' and kind = 'parent'),
  '^employer:1,parent:1,parent:2,parent:3 1$');
select zz.chk('E4 QR: noto''g''ri va noma''lum kalit — haqiqiy emas', (zz.vf('abc') ->> 'valid') || ' ' || (zz.vf(md5('yoq')) ->> 'valid'), '^false false$');

-- ---------- natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' (fails=' || count(*) filter (where not ok) || ')' from zz.res;
rollback;
