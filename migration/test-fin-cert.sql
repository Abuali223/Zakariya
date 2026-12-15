-- =====================================================================
-- test-fin-cert.sql — moliya ish rejasi 5-bosqichi, F5.4 (fin-cert.sql) sinovi: ota-ona ma'lumotnomasi (QR) va ish beruvchi dalolatnomasi.
--   (A) huquq va kiritma; (B) ota-ona ma'lumotnomasi: to'lovlar, provayder qaytargani, kassadan qaytarilgan pul, tashkilot to'lagani alohida;
--   raqam o'zgarmaydi (qayta chop etish), ma'lumot o'zgarsa — yangi raqam va eskisi almashtirilgan; QR tekshiruvi (ismsiz); (C) ish beruvchi
--   dalolatnomasi: hisoblangan / to'langan, farq; (D) jurnal, bekor qilish; (E) jadval faqat RPC orqali, o'chirilmaydi; raqamlar uzluksiz;
--   (F) audit 2026-12-15: KO-2 siz qaytarishlar (faktura, avans — bank), bo'lingan to'lov bolalari, avans ko'chirmasi (reattr), davom etayotgan
--   davr raqami (ertasi kuni o'sha raqam / yangi to'lov — almashtirish), dalolatnoma qoldig'i (davr oylari fakturalari bo'yicha).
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

-- ---------- F) audit 2026-12-15: KO-2 siz qaytarishlar, bo'lingan to'lov, avans ko'chirmasi, davom etayotgan davr raqami, dalolatnoma qoldig'i ----------
--   (yuqoridagi jurnal / raqam tekshiruvlariga ta'sir qilmasin — urug' va berishlar shu bo'limda)
set local session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter") values
  ('d3', 'st3', 'Sinov Uch', 4, 'A'), ('d4', 'st4', 'Sinov To''rt', 2, 'A'), ('d5', 'st5', 'Sinov Besh', 6, 'B'),
  ('d7', 'st7', 'Sinov Yetti', 3, 'V'), ('d8', 'st8', 'Sinov Sakkiz', 1, 'V'),
  ('d9', 'st9', 'Sinov To''qqiz', 8, 'A'), ('d10', 'st10', 'Sinov O''n', 9, 'A'), ('d11', 'st11', 'Sinov O''n bir', 10, 'A');
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt", "contractNo", "contractDate") values
  ('cpo2', 'org', 'Sinov Fabrika MChJ', '000000202', true, '2026-12-01 09:00+05', '3/27', '2027-01-04');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "createdAt") values
  ('if5', 'st5', 'Sinov Besh', '2026-10', 3000000, 1400000, 'partial', '2026-10-01 08:00+05'),
  ('if9a', 'st9', 'Sinov To''qqiz', '2027-01', 3000000, 3000000, 'paid', '2027-01-01 08:00+05'),
  ('if9b', 'st9', 'Sinov To''qqiz', '2027-02', 3000000, 3000000, 'paid', '2027-02-01 08:00+05'),
  ('if10', 'st10', 'Sinov O''n', '2027-02', 2000000, 2000000, 'paid', '2027-02-01 08:00+05'),
  ('if11', 'st11', 'Sinov O''n bir', '2027-02', 1000000, 600000, 'partial', '2027-02-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  -- F1: Click 3 000 000 (2026-10-02), keyin qaytarishlar (pastda)
  ('pf1', 'st5', null, 'click', 3000000, 'applied', '', '2026-10-02 10:00+05', null, '2026-10-02 10:00+05'),
  -- F2: bitta Click to'lovi 6 000 000 (2026-12-28, biriktirilmagan) aka-ukaga 3M / 3M bo'lingan — bo'lish keyingi yili (2027-01-05)
  ('click_sp1', '', null, 'click', 6000000, 'split', 'Sinov Ota', '2026-12-28 10:00+05', null, '2026-12-28 10:00+05'),
  ('click_sp1:s:st3', 'st3', null, 'click', 3000000, 'applied', 'Sinov Ota', null, null, '2027-01-05 09:00+05'),
  ('click_sp1:s:st4', 'st4', null, 'click', 3000000, 'applied', 'Sinov Ota', null, null, '2027-01-05 09:00+05'),
  --     ota qatori o'quvchi kodi bilan (1 000 000 → 600 000 / 400 000) — ota qator ikkinchi marta sanalmaydi
  ('click_sp2', 'st3', null, 'click', 1000000, 'split', 'Sinov Ota', '2026-11-20 10:00+05', null, '2026-11-20 10:00+05'),
  ('click_sp2:s:st3', 'st3', null, 'click', 600000, 'applied', 'Sinov Ota', null, null, '2026-11-21 09:00+05'),
  ('click_sp2:s:st4', 'st4', null, 'click', 400000, 'applied', 'Sinov Ota', null, null, '2026-11-21 09:00+05'),
  --     bo'lingandan keyin provayder qaytargan (2026-12-20) — bola qismi ham qaytarilgan kuni manfiy
  ('click_sp3', '', null, 'click', 500000, 'reversed', 'Sinov Ota', '2026-12-05 10:00+05', '2026-12-20 10:00+05', '2026-12-05 10:00+05'),
  ('click_sp3:s:st3', 'st3', null, 'click', 500000, 'applied', 'Sinov Ota', null, null, '2026-12-06 09:00+05'),
  -- F3: st7 ga tushgan 1 000 000 dan 400 000 avans st8 ga ko'chirildi (reattribute_avans, 2026-06-01)
  ('pf7', 'st7', null, 'click', 1000000, 'applied', '', '2026-05-10 10:00+05', null, '2026-05-10 10:00+05'),
  ('reattr:mv1:out', 'st7', null, 'reattr', -400000, 'applied', 'Sinov Yetti', null, null, '2026-06-01 11:00+05'),
  ('reattr:mv1:in', 'st8', null, 'reattr', 400000, 'applied', 'Sinov Yetti', null, null, '2026-06-01 11:00+05'),
  -- F5: tashkilot cpo2 — yanvar va (2027-01-28 da oldindan) fevral; birgalikda to'lov (tashkilot + ota-ona); qisman to'langan faktura
  ('pb1', 'st9', 'if9a', 'bank', 3000000, 'applied', '', '2027-01-05 09:00+05', null, '2027-01-05 09:00+05'),
  ('pb2', 'st9', 'if9b', 'bank', 3000000, 'applied', '', '2027-01-28 09:00+05', null, '2027-01-28 09:00+05'),
  ('pb3', 'st10', 'if10', 'bank', 1000000, 'applied', '', '2027-02-10 09:00+05', null, '2027-02-10 09:00+05'),
  ('pc10', 'st10', 'if10', 'click', 1000000, 'applied', 'Sinov Ona', '2027-02-12 09:00+05', null, '2027-02-12 09:00+05'),
  ('pb4', 'st11', 'if11', 'bank', 600000, 'applied', '', '2027-02-15 09:00+05', null, '2027-02-15 09:00+05');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "counterpartyId", hash, state,
                                   "articleId", "linkSrc", "linkId", "decidedAt") values
  ('bl3', 'ba1', 'imp2', '2027-01-05', 'in', 3000000, '03', 'Sinov Fabrika MChJ', 'cpo2', md5('bl3') || md5('bl3x'), 'done', 'IN-01', 'pay', 'pb1', '2027-01-06 09:00+05'),
  ('bl4', 'ba1', 'imp2', '2027-01-28', 'in', 3000000, '04', 'Sinov Fabrika MChJ', 'cpo2', md5('bl4') || md5('bl4x'), 'done', 'IN-01', 'pay', 'pb2', '2027-01-29 09:00+05'),
  ('bl5', 'ba1', 'imp2', '2027-02-10', 'in', 1000000, '05', 'Sinov Fabrika MChJ', 'cpo2', md5('bl5') || md5('bl5x'), 'done', 'IN-01', 'pay', 'pb3', '2027-02-11 09:00+05'),
  ('bl6', 'ba1', 'imp2', '2027-02-15', 'in', 600000, '06', 'Sinov Fabrika MChJ', 'cpo2', md5('bl6') || md5('bl6x'), 'done', 'IN-01', 'pay', 'pb4', '2027-02-16 09:00+05');
-- F1: qaytarishlar jurnali — faktura (Direktor «↩ Qaytarish», kassa ishga tushmagan — KO-2 yo'q), avansni bank orqali qaytarish
--   (fin_refund_credit), KO-2 bilan berilgan (kd3 — bir marta ayiriladi), biriktirilmagan to'lov (o'quvchisiz), keyingi yil qaytarishi
insert into public.refunds (id, target, "targetId", "studentId", "studentName", amount, reason, "byEmail", month, "createdAt", method, "cashDocId", payee) values
  ('rf1', 'invoice', 'if5', 'st5', 'Sinov Besh', 1500000, 'Sinov: o''quvchi ketdi', '', '2026-10', '2026-11-15 12:00+05', null, null, null),
  ('rf2', 'credit', 'st5', 'st5', 'Sinov Besh', 200000, 'Sinov: avans', '', '2026-12', '2026-12-01 12:00+05', 'bank', null, 'Sinov Ota Otaxonovich'),
  ('rf3', 'invoice', 'if5', 'st5', 'Sinov Besh', 100000, 'Sinov: naqd', '', '', '2026-12-10 12:00+05', 'cash', 'kd3', null),
  ('rf4', 'payment', 'px1', '', 'Sinov', 50000, 'Sinov: biriktirilmagan', '', '', '2026-12-11 12:00+05', null, null, null),
  ('rf5', 'invoice', 'if5', 'st5', 'Sinov Besh', 70000, 'Sinov: keyingi yil', '', '', '2027-01-03 12:00+05', null, null, null);
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", "postedAt", amount, "clientRef", "sourceSnapshot") values
  ('kd3', 'sinov', 'KO2', 'out_refund', 'posted', 2026, 1, '2026-12-10', 'day0', '2026-12-10 12:00+05', 100000, 'cr3', '{"studentId":"st5","target":"invoice"}');
set local session_replication_role = origin;

create temp table t_f1 as select zz.f('fin_cert_issue', '{"kind":"parent","sid":"st5"}') r;
select zz.chk('F1 KO-2 siz qaytarishlar ham ayiriladi (faktura 1 500 000, avans bank orqali 200 000; KO-2 bilangisi bir marta): 2026 — 1 200 000; QR ham',
  (select (v #>> '{data,total}') || ' ' || (v #>> '{data,months}') || ' '
          || (select string_agg((x ->> 'kind') || ':' || (x ->> 'channel') || ':' || (x ->> 'amount'), ',') from jsonb_array_elements(v #> '{data,rows}') x)
     from (select zz.pv('{"kind":"parent","sid":"st5"}') v) s) || ' | '
  || (select coalesce((zz.js(r) ->> 'no') || ' ' || (zz.js(r) ->> 'total') || ' ' || (zz.vf(zz.js(r) ->> 'token') ->> 'total'), r) from t_f1),
  '^1200000 \{"2026-10": 3000000, "2026-11": -1500000, "2026-12": -300000\} pay:click:3000000,refund:boshqa:-1500000,refund:bank:-200000,refund:cash:-100000 \| ОМ-2027/0004 1200000 1200000$');
create temp table t_f2 as select zz.f('fin_cert_issue', '{"kind":"parent","sid":"st4"}') r;
select zz.chk('F2 bo''lingan to''lov: har farzandga o''z qismi, ota qator tushgan kuni (bo''lish keyingi yili bo''lsa ham), ota qator sanalmaydi, provayder qaytargani — minus; yagona to''lov — ma''lumotnoma beriladi',
  (select (v #>> '{data,total}') || ' ' || (v #>> '{data,months}') || ' ' || (v #>> '{data,byChannel}') || ' '
          || (select string_agg((x ->> 'kind') || ':' || (x ->> 'day') || ':' || (x ->> 'amount'), ',') from jsonb_array_elements(v #> '{data,rows}') x)
     from (select zz.pv('{"kind":"parent","sid":"st3","year":"2026"}') v) s) || ' | '
  || (zz.pv('{"kind":"parent","sid":"st3","year":"2027"}') #>> '{data,total}') || ' | '
  || (select coalesce((zz.js(r) ->> 'no') || ' ' || (zz.js(r) ->> 'total'), r) from t_f2),
  '^3600000 \{"2026-11": 600000, "2026-12": 3000000\} \{"click": 3600000\} pay:2026-11-20:600000,pay:2026-12-05:500000,reversal:2026-12-20:-500000,pay:2026-12-28:3000000 \| 0 \| ОМ-2027/0005 3400000$');
select zz.chk('F3 avans ko''chirmasi (reattr): manbada −400 000, qabul qiluvchida +400 000 (ko''chirilgan kuni)',
  (select (v #>> '{data,total}') || ' ' || (v #>> '{data,months}') || ' '
          || (select string_agg((x ->> 'kind') || ':' || (x ->> 'amount'), ',') from jsonb_array_elements(v #> '{data,rows}') x)
     from (select zz.pv('{"kind":"parent","sid":"st7","year":"2026"}') v) s) || ' | '
  || (zz.pv('{"kind":"parent","sid":"st8","year":"2026"}') #>> '{data,total}'),
  '^600000 \{"2026-05": 1000000, "2026-06": -400000\} pay:1000000,reattr:-400000 \| 400000$');
-- F4: davom etayotgan davr (2027 yil) — ertasi kuni ma'lumot o'zgarmagan bo'lsa o'sha raqam, o'zgarsa yangi raqam va eskisi almashtirilgan
select zz.clock('2027-03-21 10:00+05');
create temp table t_f4 as select zz.is('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') v;
select zz.chk('F4a davom etayotgan yil: ertasi kuni ma''lumot o''zgarmagan — o''sha raqam (sana — birinchi berilgani), bitta amaldagi hujjat',
  (select (v ->> 'no') || ' ' || (v ->> 'reprint') || ' ' || (v ->> 'to') from t_f4) || ' | '
  || (select count(*) from public.fin_certs where kind = 'parent' and subject = 'd1' and status = 'active')
  || ' ' || (zz.pv('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') #>> '{current,same}'),
  '^ОМ-2027/0003 true 2027-03-20 \| 1 true$');
set local session_replication_role = replica;
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p8', 'st1', null, 'click', 30000, 'applied', '', '2027-03-21 09:00+05', null, '2027-03-21 09:00+05');
set local session_replication_role = origin;
create temp table t_f4b as select zz.is('{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') v;
select zz.chk('F4b yangi to''lov — yangi raqam (sana — bugun), eskisi almashtirilgan; amaldagisi bitta',
  (select (v ->> 'no') || ' ' || (v ->> 'reprint') || ' ' || (v ->> 'to') || ' ' || (v ->> 'replacedNo') from t_f4b) || ' | '
  || (select status from public.fin_certs where no = 'ОМ-2027/0003') || ' '
  || (select count(*) from public.fin_certs where kind = 'parent' and subject = 'd1' and status = 'active'),
  '^ОМ-2027/0006 false 2027-03-21 ОМ-2027/0003 \| replaced 1$');
-- F4c: ertasi kuni — ixtiyoriy kunlar (bugun tugaydi) alohida hujjat; keyin yangi to'lov bilan «2027 yil» — o'sha yilning hujjati ham, bugun
--   tugaydigan (kaliti bir xil) hujjat ham almashtiriladi, xato yo'q; amaldagisi bitta
select zz.clock('2027-03-22 10:00+05');
create temp table t_f4c as select zz.is('{"kind":"parent","sid":"st1","from":"2027-01-01","to":"2027-03-22","payer":"Karimov Anvar"}') v;
set local session_replication_role = replica;
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p9', 'st1', null, 'click', 20000, 'applied', '', '2027-03-22 09:00+05', null, '2027-03-22 09:00+05');
set local session_replication_role = origin;
create temp table t_f4d as select zz.f('fin_cert_issue', '{"kind":"parent","sid":"st1","year":"2027","payer":"Karimov Anvar"}') r;
select zz.chk('F4c bugun tugaydigan alohida hujjat va davom etayotgan yil — bir xil kalit: ikkalasi almashtiriladi, amaldagisi bitta',
  (select (v ->> 'no') || ' ' || (v ->> 'reprint') from t_f4c) || ' | '
  || (select coalesce((zz.js(r) ->> 'no') || ' ' || (zz.js(r) ->> 'replacedNo') || ' ' || (zz.js(r) ->> 'total'), r) from t_f4d) || ' | '
  || (select string_agg(no || '=' || status || coalesce('>' || (select r.no from public.fin_certs r where r.id = c."replacedBy"), ''), ',' order by seq)
        from public.fin_certs c where kind = 'parent' and subject = 'd1' and seq >= 6) || ' '
  || (select count(*) from public.fin_certs where kind = 'parent' and subject = 'd1' and status = 'active'),
  '^ОМ-2027/0007 false \| ОМ-2027/0008 ОМ-2027/0006 670000 \| ОМ-2027/0006=replaced>ОМ-2027/0008,ОМ-2027/0007=replaced>ОМ-2027/0008,ОМ-2027/0008=active 1$');
select zz.chk('F5 dalolatnoma qoldig''i — davr oylari fakturalari bo''yicha (oldindan to''lov va ota-ona to''lovi hisobga olinadi): fevral 400 000, yanvar 0',
  (select (v #>> '{data,charged}') || '/' || (v #>> '{data,paid}') || ' debt=' || (v #>> '{data,debt}') || ' '
          || (select string_agg((x ->> 'sid') || ':' || (x ->> 'charged') || '/' || (x ->> 'paid') || '/' || (x ->> 'debt'), ',' order by x ->> 'sid') from jsonb_array_elements(v #> '{data,students}') x)
     from (select zz.pv('{"kind":"employer","counterpartyId":"cpo2","month":"2027-02"}') v) s) || ' | '
  || (select (v #>> '{data,charged}') || '/' || (v #>> '{data,paid}') || ' debt=' || (v #>> '{data,debt}') from (select zz.pv('{"kind":"employer","counterpartyId":"cpo2","month":"2027-01"}') v) s),
  '^6000000/1600000 debt=400000 st10:2000000/1000000/0,st11:1000000/600000/400000,st9:3000000/0/0 \| 3000000/6000000 debt=0$');

-- ---------- natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' (fails=' || count(*) filter (where not ok) || ')' from zz.res;
rollback;
