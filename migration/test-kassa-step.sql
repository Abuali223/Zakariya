-- =====================================================================
-- test-kassa-step.sql — naqd pul qadami, 500 so'm (egasi, 2026-12-26; reliz 71; SESSIYA §154) sinovi:
--   (A) sozlama: standart 500, faqat Direktor, faqat 0 / 100 / 500 / 1000; (B) kirim va chiqim so'rovi — jami tekshiriladi, qatorlar emas;
--   qayta yuborish va tasdiqlangan so'rov to'xtab qolmaydi; (C) naqd o'quv to'lovi — navbatdan kechikib kelgani o'tadi, naqdsiz erkin;
--   (D) maosh; (E) qaytarish — qisman qadam bilan, to'liq aniq; (F) xodim hisobini to'liq yopish — aniq qoldiq; (G) sanash: smena, kunni
--   yopish, nominallar, boshlang'ich qoldiq; (H) mayda farq: hujjati yoziladi, ogohlantirish emas, yig'ilsa — qaytadi; haqiqiy kamomad
--   doim ko'rinadi. Har chaqiruv haqiqiy rol bilan. Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-kassa-step.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov ismlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.cash_docs) then
    raise exception 'test-kassa-step.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
-- Sinov natijasini JSON sifatida o'qish: xato matni (ERR …) yoki JSON bo'lmagan javobda — NULL (mutatsiyada tekshiruv FAIL bo'ladi,
--   to'plam «invalid json» ERROR bilan to'xtamaydi)
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
-- JSON maydoni (yo'q bo'lsa — standart qiymat), faqat javob JSON bo'lsa; JSON bo'lmagan javob (ERR …) o'zicha qaytadi — mutatsiyada
--   standart qiymatga aylanib PASS bermaydi, FAIL bo'ladi (g10 tekshiruvchisi)
create or replace function zz.jd(p text, p_key text, p_dflt text) returns text language sql as $$
  select case when zz.js(p) is null then '<json emas> ' || left(coalesce(p, '<null>'), 200) else coalesce(zz.js(p) ->> p_key, p_dflt) end $$;
create or replace function zz.jdp(p text, p_path text[], p_dflt text) returns text language sql as $$
  select case when zz.js(p) is null then '<json emas> ' || left(coalesce(p, '<null>'), 200) else coalesce(zz.js(p) #>> p_path, p_dflt) end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create table if not exists zz.v (k text primary key, v text);
truncate zz.res; truncate zz.v;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.put(p_k text, p_v text) returns text language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; return p_v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.id(p_k text) returns text language sql as $$ select zz.js(v) ->> 'id' from zz.v where k = p_k $$;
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
create or replace function zz.bal() returns text language sql as $$
  select trim_scale(app.kassa_day_balance((select id from public.cash_days where desk = 'main' and status = 'open')))::text $$;
create or replace function zz.lines(p_doc text) returns text language sql as $$
  select string_agg(l.debit || '>' || l.credit || '=' || trim_scale(l.amount) || coalesce('@' || l."articleId", ''), ', ' order by l."lineNo")
    from public.cash_doc_lines l where l."docId" = p_doc $$;
-- maosh to'lovi JSON'i
create or replace function zz.sal(p_id text, p_method text, p_tid text, p_ref text, p_month text, p_paid numeric) returns text language sql as $$
  select jsonb_build_object('id', p_id, 'method', p_method, 'teacherId', p_tid, 'payeeRef', p_ref, 'teacherName', 'Sinov', 'month', p_month,
                            'paid', p_paid, 'gross', 3000000, 'advance', 0, 'deduction', 0, 'subBonus', 0, 'net', 3000000, 'carryIn', 0, 'carryOut', 0)::text $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles") values
  ('U_DIR','d@x','director','active','[]'), ('U_FM','f@x','finance_mgr','active','[]'), ('U_KAS','k@x','kassir','active','[]'),
  ('U_KAS2','k2@x','kassir','active','[]'), ('U_ACC','a@x','accountant','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1','T-1','Sinov A',5,'A','uz','',1,'[]'), ('s2','T-2','Sinov B',5,'A','uz','',2,'[]'), ('s3','T-3','Sinov C',5,'A','uz','',3,'[]');
insert into public.teachers (id, "teacherId", name, pauses) values ('tch1','IQT-T1','Sinov O''qituvchi','[]');
insert into public.staff (id, "staffId", name, position) values ('st1','IQX-T1','Sinov Xodim','Farrosh');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status) values
  ('ia','T-1','Sinov A','2026-12',1000000,1000000,'paid'), ('ib','T-1','Sinov A','2027-02',1000000,400000,'partial'),
  ('oa','T-2','Sinov B','2027-01',1000000,0,'pending'), ('ob','T-2','Sinov B','2027-03',1000000,0,'pending');
insert into public.student_credit (id, "studentId", credit) values ('T-1','T-1',150000);
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw) values
  ('pu1', '', 'bank', 250000, 'unmatched', 'Noma''lum To''lovchi', false, '{}');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-12')
  on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('2026-12', 'approved', 'U_HR', now());
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable) values
  ('2026-12__teacher__IQT-T1', '2026-12', 'teacher', 'IQT-T1', 'tch1', 'Sinov O''qituvchi', 3000000, 3000000),
  ('2026-12__staff__IQX-T1', '2026-12', 'staff', 'IQX-T1', 'st1', 'Sinov Xodim', 2000000, 2000000);
set local session_replication_role = origin;

create or replace function zz.close(p_uid text, p_json text) returns text language sql as $$ select zz.rpc(p_uid, 'kassa_day_close', p_json) $$;
create or replace function zz.tui(p_id text, p_sid text, p_amount numeric, p_method text, p_cap text, p_fiscal text) returns text language sql as $$
  select zz.as('U_KAS', format('select public.record_manual_payment(%L, %L, %s, %L, null, '''', '''', ''Sinov Ota'', %s, %s)::text', p_id, p_sid, p_amount, p_method,
                               case when p_cap is null then 'null' else quote_literal(p_cap) || '::timestamptz' end,
                               case when p_fiscal is null then 'null' else quote_literal(jsonb_build_object('fiscalNo', p_fiscal)) || '::jsonb' end)) $$;
create or replace function zz.step(p_n int) returns text language sql as $$ select zz.as('U_DIR', format('select public.fin_org_set(''{"cashStep":%s}'')::text', p_n)) $$;
create or replace function zz.st(p_key text) returns text language sql as $$ select zz.js(zz.as('U_KAS', $q$select public.kassa_state('main')::text$q$)) ->> p_key $$;
create or replace function zz.wcode(p_month text, p_code text) returns text language sql as $$
  select coalesce((select (w ->> 'level') || ':' || (w ->> 'n') || ':' || (w ->> 'sum') from jsonb_array_elements(zz.js(zz.as('U_DIR',
    format('select public.kassa_month_report(''main'', %L)::text', p_month))) -> 'warnings') w where w ->> 'code' = p_code), '-') $$;

-- ---------- (A) sozlama ----------
select zz.clock('2027-01-04 10:00+05');
select zz.chk('A1 standart qadam — 500 so''m; noma''lum qiymat ham 500 (buzilgan sozlama tekshiruvni o''chirib qo''ymaydi)', app.kassa_step()::text, '^500$');
select zz.chk('A2 sozlama: kassir — rad; ro''yxatda yo''q qiymat, matn — rad',
  zz.as('U_KAS', $q$select public.fin_org_set('{"cashStep":0}')::text$q$) || ' | ' || zz.step(300) || ' | ' || zz.as('U_DIR', $q$select public.fin_org_set('{"cashStep":"500"}')::text$q$),
  '^ERR 42501.* \| ERR 22023.*cashStep.* \| ERR 22023.*cashStep');
select zz.put('A3', zz.step(1000));
select zz.chk('A3 Direktor 1000 ga qo''ydi, keyin 500 ga qaytardi', app.kassa_step()::text || ':' || length(zz.step(500))::text || ':', '^1000:[1-9]\d*:$');
select zz.chk('A4 boshlang''ich qoldiq (sanalgan pul) karrali emas — rad, eng yaqin ikki summa aytiladi',
  left(zz.as('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":"2027-01-04","t1":1000000,"l1":200000,"orgCashMax":1000000000}')::text$q$), 0)
  || zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":5000003,"startDay":"2027-01-04"}')::text$q$),
  '^ERR 22023 \[kassa:step\] Sanalgan qoldiq: naqd summa 500 so''mga karrali bo''lishi kerak\. 5 000 003 so''m emas, 5 000 000 yoki 5 000 500 so''m yozing$');
select zz.chk('A5 karrali summa — o''tadi', zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":5000000,"startDay":"2027-01-04"}')::text$q$), '"ok": true');
select zz.put('cp_bank', zz.as('U_FM', $q$select public.fin_counterparty_save(null, 'bank', 'Sinov Bank', '')::text$q$));
select zz.chk('A6 kassa holatida qadam bor (sahifa shu bilan ishlaydi)', zz.st('cashStep') || ':' || zz.st('version'), '^500:71$');

-- ---------- (B) kirim va chiqim so'rovi ----------
select zz.chk('B1 egasining holati: «Bankka topshirish» 3 so''m ortiq bilan — rad (kassir), hujjat yozilmaydi; pastki summa 0 bo''lsa faqat yuqorisi taklif qilinadi',
  zz.rpc('U_KAS', 'kassa_payout_request', format('{"op":"out_bank","amount":2430003,"partyType":"bank","partyId":"%s","basis":"Tushum","clientRef":"b1-000001"}', zz.id('cp_bank'))) || ' | '
  || zz.rpc('U_KAS', 'kassa_payout_request', format('{"op":"out_bank","amount":3,"partyType":"bank","partyId":"%s","basis":"Tushum","clientRef":"b1-000002"}', zz.id('cp_bank'))) || ' | '
  || (select count(*) from public.cash_docs where op = 'out_bank'),
  '^ERR 22023 \[kassa:step\] .*2 430 003 so''m emas, 2 430 000 yoki 2 430 500 so''m yozing \| ERR 22023 \[kassa:step\] .* 3 so''m emas, 500 so''m yozing \| 0$');
select zz.chk('B2 kirim ham shunday; tiyinli summa ham rad', 
  zz.rpc('U_KAS', 'kassa_receipt', format('{"op":"in_bank","amount":1000250,"partyType":"bank","partyId":"%s","basis":"Chek 1","clientRef":"b2-000001"}', zz.id('cp_bank'))) || ' | '
  || zz.rpc('U_KAS', 'kassa_receipt', format('{"op":"in_bank","amount":1000500.5,"partyType":"bank","partyId":"%s","basis":"Chek 1","clientRef":"b2-000002"}', zz.id('cp_bank'))),
  '^ERR 22023 \[kassa:step\] .*1 000 000 yoki 1 000 500 so''m yozing \| ERR 22023 \[kassa:step\] .*1 000 500\.5 so''m emas, 1 000 500 yoki 1 001 000 so''m yozing$');
select zz.put('B3', zz.rpc('U_KAS', 'kassa_payout_request', '{"op":"out_expense","amount":1500,"partyType":"other","partyName":"Bozor sotuvchisi","basis":"Chek 77","clientRef":"b3-000001","lines":[{"articleId":"EX-16","amount":1230},{"articleId":"EX-20","amount":270}]}'));
select zz.chk('B3 xarajat: qatorlari karrali emas, jami karrali — o''tadi (faqat qo''ldan qo''lga o''tadigan jami tekshiriladi)', zz.get('B3'), '"status": "draft"');
select zz.chk('B3b jami karrali emas — rad', zz.rpc('U_KAS', 'kassa_payout_request', '{"op":"out_expense","amount":1501,"partyType":"other","partyName":"Bozor sotuvchisi","basis":"Chek 78","clientRef":"b3-000002","lines":[{"articleId":"EX-16","amount":1231},{"articleId":"EX-20","amount":270}]}'), '^ERR 22023 \[kassa:step\]');
-- relizdan oldin yozilgan (qadam o'chiq) so'rov: qayta yuborish — o'sha hujjat; tasdiqlash va pul berish to'xtab qolmaydi
select left(zz.step(0), 0);
select zz.put('B4', zz.rpc('U_KAS', 'kassa_payout_request', format('{"op":"out_bank","amount":1000003,"partyType":"bank","partyId":"%s","basis":"Tushum","clientRef":"b4-000001"}', zz.id('cp_bank'))));
select left(zz.step(500), 0);
select zz.chk('B4 relizdan oldingi so''rovni qayta yuborish — o''sha hujjat (dup), rad emas',
  zz.rpc('U_KAS', 'kassa_payout_request', format('{"op":"out_bank","amount":1000003,"partyType":"bank","partyId":"%s","basis":"Tushum","clientRef":"b4-000001"}', zz.id('cp_bank'))), '"dup": true');
select zz.put('B4a', zz.appr('U_FM', zz.id('B4')));
select zz.put('B4b', zz.as('U_DIR', format('select public.kassa_doc_approve(%L)::text', zz.id('B4'))));
select left(zz.pay('U_KAS', zz.id('B4')), 0);
select zz.chk('B4b tasdiqlandi va puli berildi — kassada 3 so''m «kam» qoldi', (select status from public.cash_docs where id = zz.id('B4')) || ':' || zz.bal(), '^posted:3999997$');

-- ---------- (C) naqd o'quv to'lovi ----------
select zz.chk('C1 naqd to''lov karrali emas — rad, iz qolmaydi (to''lov, faktura, avans)',
  zz.tui('man_c1_00001', 'T-2', 500001, 'cash', null, 'F-1') || ' | ' || (select count(*) from public.payments where id = 'man_c1_00001') || ':' || (select trim_scale("paidAmount") from public.invoices where id = 'oa'),
  '^ERR 22023 \[kassa:step\] O''quv to''lovi: .*500 001 so''m emas, 500 000 yoki 500 500 so''m yozing\. Ortiqchasi o''quvchi avansiga o''tadi, kami qarz bo''lib qoladi \| 0:0$');
select zz.chk('C2 hozirgina olingan (navbatsiz) to''lovda olingan payt ko''rsatilsa ham — rad', zz.tui('man_c2_00001', 'T-2', 500001, 'cash', '2027-01-04 09:55+05', 'F-2'), '^ERR 22023 \[kassa:step\]');
select zz.put('C3', zz.tui('man_c3_00001', 'T-2', 200001, 'cash', '2027-01-04 09:10+05', 'F-3'));
select zz.chk('C3 qurilma navbatida turib kelgan (50 daqiqa oldin olingan) to''lov — o''tadi: pul allaqachon kassada, navbat to''xtamaydi', zz.get('C3'), '"ok": true.*"kassa": \{|"kassa": \{.*"ok": true');
select zz.chk('C3b uni qayta yuborish — takror', zz.tui('man_c3_00001', 'T-2', 200001, 'cash', '2027-01-04 09:10+05', 'F-3'), '"dup": true');
select zz.chk('C4 bank o''tkazmasi va terminal — istalgan summa', zz.tui('man_c4_00001', 'T-3', 123457, 'bank', null, null) || zz.tui('man_c4_00002', 'T-3', 123458, 'terminal', null, 'F-4'), '"ok": true.*"ok": true');
select zz.chk('C5 karrali naqd — o''tadi', zz.tui('man_c5_00001', 'T-2', 300500, 'cash', null, 'F-5'), '"ok": true');

-- ---------- (D) maosh ----------
select zz.chk('D1 naqd maosh karrali emas — rad, yozuv yo''q; xabar qoldiq keyingi oyga o''tishini aytadi',
  zz.rpc('U_KAS', 'kassa_salary_pay', zz.sal('sp_d1_00001', 'cash', 'IQT-T1', 'teachers:tch1', '2026-12', 1000321)) || ' | ' || (select count(*) from public.salary_payments where id = 'sp_d1_00001'),
  '^ERR 22023 \[kassa:step\] Naqd maosh: .*1 000 321 so''m emas, 1 000 000 yoki 1 000 500 so''m yozing\. Kamroq berilsa, qolgani keyingi oyga qoldiq bo''lib o''tadi \| 0$');
select zz.chk('D2 karta orqali — aniq summa o''tadi; naqd karrali — o''tadi',
  coalesce(zz.js(zz.rpc('U_KAS', 'kassa_salary_pay', zz.sal('sp_d2_00001', 'card', 'IQX-T1', 'staff:st1', '2026-12', 1000321))) ->> 'ok', 'x') || ':'
  || coalesce(zz.js(zz.rpc('U_KAS', 'kassa_salary_pay', zz.sal('sp_d2_00002', 'cash', 'IQT-T1', 'teachers:tch1', '2026-12', 1000000))) ->> 'ok', 'x'), '^true:true$');

-- ---------- (E) qaytarish ----------
set local session_replication_role = replica;
update public.invoices set amount = 333333, "paidAmount" = 333333 where id = 'ia';
set local session_replication_role = origin;
create or replace function zz.rf(p_target text, p_id text, p_amount numeric, p_claw boolean, p_ref text) returns text language sql as $$
  select zz.rpc('U_DIR', 'kassa_refund_request', jsonb_build_object('target', p_target, 'id', p_id, 'amount', p_amount, 'reason', 'O''quvchi ketdi', 'payee', 'Sinov Ota Onaevich', 'clawback', p_claw, 'clientRef', p_ref)::text) $$;
savepoint e1;
select zz.rf('invoice', 'ia', 100001, false, 'rf_e1_000001') || ' | ' || coalesce(zz.js(zz.rf('invoice', 'ia', 333333, false, 'rf_e1_000002')) ->> 'amount', 'x') as e1 \gset
rollback to savepoint e1;
select zz.chk('E1 qisman qaytarish karrali emas — rad; fakturani TO''LIQ qaytarish aniq summa bilan — o''tadi (hisob to''liq yopiladi)', :'e1',
  '^ERR 22023 \[kassa:step\] Naqd qaytarish: .* \| 333333');
savepoint e2;
select zz.rf('credit', 'T-1', 100001, false, 'rf_e2_000001') as e2a \gset
set local session_replication_role = replica;
update public.student_credit set credit = 150001 where id = 'T-1';
set local session_replication_role = origin;
select zz.rf('invoice', 'ia', 100000, true, 'rf_e2_000002') as e2b \gset
select coalesce(zz.js(zz.rf('invoice', 'ia', 99999, true, 'rf_e2_000003')) ->> 'amount', 'x') as e2c \gset
rollback to savepoint e2;
savepoint e3;
set local session_replication_role = replica;
update public.student_credit set credit = 150001 where id = 'T-1';
set local session_replication_role = origin;
select coalesce(zz.js(zz.rf('credit', 'T-1', 150001, false, 'rf_e3_000001')) ->> 'amount', 'x') as e3 \gset
rollback to savepoint e3;
select zz.chk('E2 avansdan qisman — rad; faktura + avans jami karrali emas — rad (jami aytiladi), jami karrali — o''tadi; avansni to''liq — aniq summa o''tadi',
  :'e2a' || ' | ' || :'e2b' || ' | ' || :'e2c' || ' | ' || :'e3',
  '^ERR 22023 \[kassa:step\].* \| ERR 22023 \[kassa:step\] Naqd qaytarish \(avans bilan jami\): .*250 001 so''m emas, 250 000 yoki 250 500 so''m yozing \| 250000.* \| 150001');

-- ---------- (F) xodim hisobini to'liq yopish ----------
select zz.put('F1', zz.rpc('U_KAS', 'kassa_payout_request', '{"op":"out_accountable","amount":100000,"partyType":"employee","partyId":"staff:st1","basis":"Buyruq 1","clientRef":"f1-000001"}'));
select left(zz.appr('U_FM', zz.id('F1')) || zz.as('U_DIR', format('select public.kassa_doc_approve(%L)::text', zz.id('F1'))) || zz.pay('U_KAS', zz.id('F1')), 0);
select zz.put('F1r', zz.rpc('U_FM', 'kassa_adv_report', '{"clientRef":"avr-f1-000001","partyId":"staff:st1","reportDate":"2027-01-04","lines":[{"articleId":"EX-16","amount":87655,"note":"Chek 1, 04.01"}]}'));
select left(zz.appr('U_ACC', zz.id('F1r')), 0);
select zz.chk('F1 hisobdorda 12 345 qoldi: 12 340 — rad, aynan qoldiq 12 345 — o''tadi va hisob yopiladi',
  trim_scale(app.kassa_acc_open('staff:st1')) || ' | ' || zz.rpc('U_KAS', 'kassa_receipt', '{"op":"in_acc_return","amount":12340,"partyType":"employee","partyId":"staff:st1","basis":"Qaytim","clientRef":"f1-000002"}') || ' | '
  || coalesce(zz.js(zz.rpc('U_KAS', 'kassa_receipt', '{"op":"in_acc_return","amount":12345,"partyType":"employee","partyId":"staff:st1","basis":"Qaytim","clientRef":"f1-000003"}')) ->> 'status', 'x'),
  '^12345 \| ERR 22023 \[kassa:step\].*12 000 yoki 12 500 so''m yozing \| posted$');
set local session_replication_role = replica;
insert into public.staff_advances (id, "teacherId", "teacherName", month, date, amount, method) values ('sa_f2', 'IQX-T1', 'Sinov Xodim', '2027-01', '2027-01-04', 45678, 'cash');
set local session_replication_role = origin;
select zz.chk('F2 xodim qaytargan avans: 45 670 — rad; to''liq qoldiq 45 678 — o''tadi',
  zz.rpc('U_KAS', 'kassa_receipt', '{"op":"in_staff_return","amount":45670,"month":"2027-01","articleId":"OP-08","partyType":"employee","partyId":"staff:st1","basis":"Ariza","clientRef":"f2-000001"}') || ' | '
  || coalesce(zz.js(zz.rpc('U_KAS', 'kassa_receipt', '{"op":"in_staff_return","amount":45678,"month":"2027-01","articleId":"OP-08","partyType":"employee","partyId":"staff:st1","basis":"Ariza","clientRef":"f2-000002"}')) ->> 'status', 'x'),
  '^ERR 22023 \[kassa:step\].* \| posted$');

-- ---------- (G) sanash ----------
select zz.put('bal1', zz.bal());
select zz.chk('G1 hisobdagi qoldiq karrali emas', zz.get('bal1'), '^\d+$');
select zz.chk('G2 smena topshirish: hisobdagi (karrali emas) qoldiqni «sanalgan» deb yozish — rad',
  zz.rpc('U_KAS', 'kassa_handover', format('{"counted":%s,"toUid":"U_KAS2"}', zz.bal())), '^ERR 22023 \[kassa:step\] Sanalgan pul: .*qo''lda sanalgan pulni yozing');
select zz.chk('G3 kunni yopish: hisobdagi qoldiqni «sanalgan» deb yozish — rad, kun ochiq qoladi',
  zz.close('U_KAS', format('{"day":"2027-01-04","counted":%s}', zz.bal())) || ' | ' || (select status from public.cash_days where day = '2027-01-04'),
  '^ERR 22023 \[kassa:step\] Sanalgan pul: .*mayda tanga bo''lsa — nominallar bo''yicha\) \| open$');
savepoint g4;
select zz.close('U_KAS', '{"day":"2027-01-04","counted":4000700,"denoms":{"100000":40,"200":3,"100":1}}') as g4 \gset
rollback to savepoint g4;
select zz.chk('G4 mayda tanga haqiqatan bor (200 va 100 so''mlik nominallar bilan) — o''tadi', :'g4', '"ok": true');

-- ---------- (H) mayda farq ----------
create or replace function zz.sh() returns text language sql as $$ select zz.st('undecidedShortages') || '/' || zz.st('smallShortages') $$;
select zz.put('low', (floor(zz.bal()::numeric / 500) * 500)::bigint::text);
select zz.chk('H0 bankka topshirish tavsiyasi — karrali (toq qoldiqdan pastga yaxlitlangan)',
  ((zz.st('deposit')::jsonb ->> 'amount')::numeric = zz.get('low')::numeric)::text || ':' || (zz.bal()::numeric > zz.get('low')::numeric)::text, '^true:true$');
select zz.put('H1', zz.close('U_KAS', format('{"day":"2027-01-04","counted":%s}', zz.get('low'))));
select zz.chk('H1 qo''lda sanalgan pul bilan yopildi: farq 500 so''mdan kam, hujjati YOZILDI va qoldiq endi karrali',
  (select (diff < 0 and diff > -500)::text || ':' || (closing % 500 = 0)::text || ':' || (closing = zz.get('low')::numeric)::text from public.cash_days where day = '2027-01-04') || ':'
  || (select count(*) || '=' || (max(amount) = zz.get('bal1')::numeric - zz.get('low')::numeric)::text from public.cash_docs where op = 'out_shortage' and status = 'posted'), '^true:true:true:1=true$');
select zz.chk('H2 mayda kamomad ogohlantirish emas (holat: 0 ta, mayda 1 ta), lekin ro''yxatda bor va Direktor qaror qila oladi',
  zz.sh() || ' | ' || jsonb_array_length(zz.js(zz.as('U_DIR', $q$select public.kassa_overview('main')::text$q$)) -> 'shortages') || ' | '
  || jsonb_array_length(zz.js(zz.as('U_FM', $q$select public.kassa_checks('main')::text$q$)) -> 'undecidedShortages'), '^0/1 \| 1 \| 1$');
select zz.chk('H3 oylik hisobot: mayda farq — ma''lumot («small»); «kamomad» va «qarorsiz kamomad» ogohlantirishi yo''q',
  zz.wcode('2027-01', 'small') || ' | ' || zz.wcode('2027-01', 'shortage') || ' | ' || zz.wcode('2027-01', 'undecided'), '^info:1:-\d+ \| - \| -$');
select zz.chk('H4 kunlik Telegram ma''lumoti: farq aniq summada, qarorsiz kamomad 0, qadam bor',
  (select (d -> 'control' ->> 'undecidedShortages') || ':' || (d -> 'control' ->> 'cashStep') || ':' || ((d -> 'control' ->> 'diff')::numeric <> 0)::text from (select app.kassa_daily('2027-01-04') as d) x), '^0:500:true$');
-- haqiqiy kamomad: aynan 500 so'm ham ko'rinadi
select zz.clock('2027-01-05 10:00+05');
select left(zz.rpc('U_KAS', 'kassa_receipt', format('{"op":"in_bank","amount":1000000,"partyType":"bank","partyId":"%s","basis":"Chek 2","clientRef":"h5-000001"}', zz.id('cp_bank'))), 0);
select zz.put('H5', zz.close('U_KAS', format('{"day":"2027-01-05","counted":%s}', zz.bal()::numeric - 500)));
select zz.chk('H5 haqiqiy kamomad (500 so''m) yashirinmaydi: holat 1 ta (mayda 1 ta alohida); oylik hisobotda «bad» kamomad 500',
  zz.sh() || ' | ' || zz.wcode('2027-01', 'shortage') || ' | ' || zz.wcode('2027-01', 'undecided'), '^1/1 \| bad:1:500(\.0+)? \| warn:1:500');
-- mayda kamomadlar yig'ilib qadamga yetsa — hammasi ogohlantirishga qaytadi (eski ma'lumot kabi, qadam o'chiq paytda yozilgan)
savepoint h6;
select left(zz.step(0), 0);
select zz.clock('2027-01-06 10:00+05');
select left(zz.rpc('U_KAS', 'kassa_receipt', format('{"op":"in_bank","amount":1000000,"partyType":"bank","partyId":"%s","basis":"Chek 3","clientRef":"h6-000001"}', zz.id('cp_bank'))), 0);
select left(zz.close('U_KAS', format('{"day":"2027-01-06","counted":%s}', zz.bal()::numeric - 499)), 0);
select left(zz.step(500), 0);
select zz.sh() || ' | ' || zz.wcode('2027-01', 'small') || ' | ' || split_part(zz.wcode('2027-01', 'shortage'), ':', 2) as h6 \gset
rollback to savepoint h6;
select zz.chk('H6 mayda kamomadlar yig''indisi 500 so''mga yetdi — ular ham ogohlantirish va kamomad ro''yxatida (mayda bo''laklarda yashirinmaydi)', :'h6', '^3/0 \| - \| 3$');
select zz.chk('H7 qadam o''chirilsa (0) — hammasi avvalgidek: mayda kamomad ham oddiy kamomad', left(zz.step(0), 0) || zz.sh() || ' | ' || zz.wcode('2027-01', 'small'), '^2/0 \| -$');
select left(zz.step(500), 0);
select zz.chk('H8 Direktor mayda kamomad bo''yicha qaror qildi — ro''yxatdan chiqdi',
  left(zz.as('U_DIR', format('select public.kassa_shortage_decide(%L, ''writeoff'', ''Yaxlitlash farqi'')::text', (select id from public.cash_docs where op = 'out_shortage' and "businessDay" = '2027-01-04'))), 1) || zz.sh(), '^\{1/0$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  (olindi: ' || coalesce(left(got, 500), '<null>') || ' ; kutilgan: ' || pat || ')' end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
