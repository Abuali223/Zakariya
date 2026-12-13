-- =====================================================================
-- test-fin-bank.sql — moliya ish rejasi 3-bosqichi, F3.2 (fin-bank.sql) sinovi: bank ko'chirmasini yuklash.
--   (A) huquqlar: kim hisob raqamini kiritadi, kim ko'chirmani yuklaydi va ko'radi; jadvalga to'g'ridan-to'g'ri yozish va ichki
--       funksiyalar yopiq;
--   (B) hisob raqami: 20 raqam, faqat so'm, MFO, 2027-01-01 dan oldin emas, takror, versiya, qatorlari bor hisob qulflanadi;
--   (C) oldindan ko'rish (dryRun): hech narsa yozilmaydi; yangi / takror / 2027-01-01 dan oldingi qatorlar; qoldiq va zanjir
--       tekshiruvi; kontragent (hisob raqami / STIR, faqat bitta mos karta); qo'lda yozuvlar bilan solishtirish (xarajat hujjati,
--       KO-1, KO-2, bank orqali to'lov; sinov kassasi va band qilingan yozuv — yo'q);
--   (D) yuklash va QABUL MEZONI «Qayta import hech narsa qo'shmaydi»; ustma-ust davr; bir kunda ikki bir xil komissiya;
--   (E) qoldiq mos emas (rad; sabab bilan — yoziladi), zanjirda uzilish (ogohlantirish);
--   (F) kiritish tekshiruvlari (kelajak sanasi, noto'g'ri qator, hajm, boshqa hisob raqami, bo'sh fayl);
--   (G) o'qish (holat, qatorlar), o'zgarishlar jurnali va jadval cheklovlari.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-bank.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Nomlar, STIR, hisob raqamlari, summalar to'qima (raqamlar 0 bilan
--   boshlanadi — haqiqiy emas). Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.fin_counterparties) or exists (select 1 from public.cash_docs) or exists (select 1 from public.fin_bank_accounts) then
    raise exception 'test-fin-bank.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
-- p_uid: null — anon; boshqa — authenticated (RLS bilan)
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
-- Jadval egasi sifatida (RLS va huquqlar chetlab o'tiladi) — jadval cheklovlarini sinash uchun
create or replace function zz.own(p_q text) returns text language plpgsql as $$
declare r text;
begin
  begin
    execute p_q into r;
  exception when others then
    r := 'ERR ' || sqlstate || ' ' || sqlerrm;
  end;
  return coalesce(r, '<null>');
end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create table if not exists zz.v (k text primary key, v text);
truncate zz.res; truncate zz.v;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.put(p_k text, p_v text) returns void language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- hisob raqamini saqlash / ko'chirma yuklash / holat / qatorlar
create or replace function zz.acc(p_uid text, p jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_account_save(%L::jsonb)::text', p::text)) $$;
create or replace function zz.imp(p_uid text, p jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_import(%L::jsonb)::text', p::text)) $$;
create or replace function zz.state(p_uid text) returns text language sql as $$
  select zz.as(p_uid, 'select public.fin_bank_state()::text') $$;
create or replace function zz.lines(p_uid text, p_acc text, p_from text, p_to text) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_lines(%L, %L::date, %L::date)::text', p_acc, p_from, p_to)) $$;
-- ko'chirma qatori
create or replace function zz.l(p_day text, p_dir text, p_amount numeric, p_doc text default '', p_name text default '', p_stir text default '',
                                p_acc text default '', p_purpose text default '') returns jsonb language sql as $$
  select jsonb_build_object('day', p_day, 'dir', p_dir, 'amount', p_amount, 'docNo', p_doc, 'partyName', p_name, 'partyStir', p_stir,
                            'partyAccount', p_acc, 'partyMfo', case when p_acc <> '' then '00101' else '' end, 'purpose', p_purpose) $$;
-- fayl: hisob, davr, qoldiqlar, qatorlar (+ qo'shimcha maydonlar)
create or replace function zz.f(p_lines jsonb, p_from text, p_to text, p_open numeric, p_close numeric, o jsonb default '{}'::jsonb) returns jsonb language sql as $$
  select jsonb_build_object('accountId', zz.get('ACC'), 'fileName', 'sinov.csv', 'fileHash', repeat('0', 64), 'fileAccount', '00208000000000000001',
                            'periodFrom', p_from, 'periodTo', p_to, 'opening', p_open, 'closing', p_close, 'lines', p_lines) || o $$;
-- javob qisqasi: yangi/takror/oldingi | qoldiq | zanjir
create or replace function zz.sum(p text) returns text language sql as $$
  select coalesce((zz.js(p) #>> '{counts,new}') || '/' || (zz.js(p) #>> '{counts,dup}') || '/' || (zz.js(p) #>> '{counts,early}') || ' | '
      || (zz.js(p) #>> '{balance,check}') || ':' || coalesce(trim_scale((zz.js(p) #>> '{balance,diff}')::numeric)::text, '-') || ' | '
      || (zz.js(p) #>> '{chain,check}') || ':' || coalesce(trim_scale((zz.js(p) #>> '{chain,diff}')::numeric)::text, '-'), p) $$;
-- qatorlar: n:holat:kontragent:qo'lda manba (tartibda)
create or replace function zz.ln(p text) returns text language sql as $$
  select coalesce(string_agg((r ->> 'n') || ':' || (r ->> 'status') || ':' || coalesce(r ->> 'counterpartyId', '-') || ':'
                             || coalesce((r #>> '{manual,src}') || '=' || (r #>> '{manual,id}'), '-'), ',' order by o), p)
    from jsonb_array_elements(zz.js(p) -> 'lines') with ordinality as t(r, o) $$;
create or replace function zz.cnt() returns text language sql as $$
  select (select count(*) from public.fin_bank_lines) || '/' || (select count(*) from public.fin_bank_imports) $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.fin_counterparties (id, kind, name, stir, account, mfo, active, "createdAt") values
  ('cp1', 'supplier', 'Sinov Ta''minotchi', '000000101', '00000000000000000101', '00101', true, '2027-01-01 09:00+05'),
  ('cp2', 'bank', 'Sinov Bank', '000000102', '', '', true, '2027-01-01 09:01+05'),
  ('cp3', 'org', 'Sinov Tashkilot A', '000000303', '', '', true, '2027-01-01 09:02+05'),
  ('cp4', 'org', 'Sinov Tashkilot B', '000000303', '', '', true, '2027-01-01 09:03+05'),
  ('cp5', 'supplier', 'Nofaol Sinov', '000000505', '', '', false, '2027-01-01 09:04+05');
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyId", "partyName", basis,
                              "clientRef", "postedAt", "createdAt") values
  ('k1', 'main', 'KO1', 'in_bank', 'posted', 2027, 5, '2027-01-10', 'cd_main_2027-01-10', 500000, 'bank', 'cp2', 'Sinov Bank', 'Chek', 'r-k1-00001', '2027-01-10 10:00+05', '2027-01-10 09:00+05'),
  ('k2', 'main', 'KO2', 'out_bank', 'posted', 2027, 6, '2027-01-07', 'cd_main_2027-01-07', 2000000, 'bank', 'cp2', 'Sinov Bank', 'Tushum bankka', 'r-k2-00001', '2027-01-07 17:00+05', '2027-01-07 16:00+05'),
  ('k3', 'sinov', 'KO1', 'in_bank', 'posted', 2027, 1, '2027-01-10', 'cd_sinov_2027-01-10', 500000, 'bank', 'cp2', 'Sinov Bank', 'sinov kassasi', 'r-k3-00001', '2027-01-10 11:00+05', '2027-01-10 09:00+05'),
  ('k4', 'main', 'KO1', 'in_bank', 'void', 2027, 7, '2027-01-11', 'cd_main_2027-01-11', 700000, 'bank', 'cp2', 'Sinov Bank', 'bekor', 'r-k4-00001', '2027-01-11 10:00+05', '2027-01-11 09:00+05');
update public.cash_docs set "voidedAt" = '2027-01-11 15:00+05', "voidReason" = 'sinov' where id = 'k4';
insert into public.fin_exp_docs (id, origin, method, date, "counterpartyId", "partyName", "docNo", note, amount, lines, status, "clientRef", "createdAt") values
  ('x1', 'form', 'bank', '2027-01-08', 'cp1', 'Sinov Ta''minotchi', '145', 'Yanvar kommunal', 1500000,
   '[{"lineNo":1,"articleId":"EX-11","amount":1500000,"note":""}]', 'posted', 'ref-x1-00000001', '2027-01-08 10:00+05'),
  ('x2', 'form', 'card', '2027-01-15', 'cp1', 'Sinov Ta''minotchi', '', 'karta', 250000,
   '[{"lineNo":1,"articleId":"EX-32","amount":250000,"note":""}]', 'posted', 'ref-x2-00000001', '2027-01-15 10:00+05');
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw, "createdAt") values
  ('p1', 'S1', 'bank', 300000, 'applied', '', true, '{}', '2027-01-12 12:00+05'),
  ('p2', 'S1', 'click', 120000, 'applied', '', true, '{}', '2027-02-03 12:00+05');
set local session_replication_role = origin;
select zz.clock('2027-02-10 10:00+05');

-- yanvar ko'chirmasi (kirish 10 000 000; kirim 2 300 000; chiqim 2 260 000; chiqish 10 040 000)
select zz.put('JAN', jsonb_build_array(
  zz.l('2027-01-08', 'in', 2000000, 'n1', 'Sinov Bank', '000000102', '', 'Naqd tushum topshirildi'),
  zz.l('2027-01-08', 'out', 1500000, '№ 145', 'Sinov Ta''minotchi', '000000101', '00000000000000000101', 'Kommunal to''lov  yanvar'),
  zz.l('2027-01-10', 'out', 500000, '7', 'Sinov Bank', '000000102', '', 'Naqd pul berish'),
  zz.l('2027-01-10', 'out', 5000, '', 'Sinov Bank', '', '', 'Komissiya'),
  zz.l('2027-01-10', 'out', 5000, '', 'Sinov Bank', '', '', 'Komissiya'),
  zz.l('2027-01-12', 'in', 300000, '88', 'Sinov To''lovchi', '000000303', '', 'O''qish to''lovi'),
  zz.l('2027-01-15', 'out', 250000, '9', 'Sinov Ta''minotchi', '000000101', '', 'Xarid'))::text);

-- ---------- (A) huquqlar ----------
select zz.chk('A1 hisob raqami: anon — yopiq; o''qituvchi, kassir, Moliya menejeri — rad; buxgalter kiritadi',
  zz.acc(null, '{}') || ' | ' || zz.acc('U_TCH', '{}') || ' | ' || zz.acc('U_KAS', '{}') || ' | ' || zz.acc('U_FM', '{}') || ' | '
  || coalesce(zz.js(zz.acc('U_ACC', '{"account":"00208 000 0 00000000 001","mfo":"00014","name":"Asosiy hisob (sinov)","bankName":"Sinov bank","openingBalance":10000000}')) ->> 'createdBy', 'X'),
  '^ERR 42501 .*permission denied.* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| U_ACC$');
select zz.put('ACC', (select id from public.fin_bank_accounts where account = '00208000000000000001'));
select zz.chk('A2 yuklash: anon — yopiq; o''qituvchi va kassir — rad; Moliya menejeri, buxgalter, Direktor — ko''radi',
  zz.imp(null, '{}') || ' | ' || zz.imp('U_TCH', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000, '{"dryRun":true}')) || ' | '
  || zz.imp('U_KAS', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000, '{"dryRun":true}')) || ' | '
  || (zz.js(zz.imp('U_FM', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000, '{"dryRun":true}'))) ->> 'ok') || '/'
  || (zz.js(zz.imp('U_ACC', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000, '{"dryRun":true}'))) ->> 'ok') || '/'
  || (zz.js(zz.imp('U_DIR', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000, '{"dryRun":true}'))) ->> 'ok'),
  '^ERR 42501 .*permission denied.* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| true/true/true$');
select zz.chk('A3 holat va qatorlar: kassir, o''qituvchi — rad; Moliya menejeri — ko''radi, hisobni tahrirlay olmaydi',
  zz.state('U_KAS') || ' | ' || zz.lines('U_TCH', zz.get('ACC'), '2027-01-01', '2027-01-31') || ' | '
  || (zz.js(zz.state('U_FM')) ->> 'canEditAccounts') || '/' || (zz.js(zz.state('U_ACC')) ->> 'canEditAccounts') || '/' || (zz.js(zz.state('U_DIR')) ->> 'canEditAccounts'),
  '^ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| false/true/true$');
select zz.chk('A4 jadvallarga to''g''ridan-to''g''ri yozish yopiq (Direktor ham); kassir jadvalni o''qisa — bo''sh (RLS); ichki funksiyalar yopiq',
  zz.as('U_DIR', $q$insert into public.fin_bank_accounts (id, account, mfo, name) values ('z', '00208000000000000009', '00014', 'zz') returning id$q$) || ' | '
  || zz.as('U_ACC', format($q$update public.fin_bank_accounts set name = 'buzildi' where id = %L returning id$q$, zz.get('ACC'))) || ' | '
  || zz.as('U_KAS', 'select count(*)::text from public.fin_bank_accounts') || '/' || zz.as('U_FM', 'select count(*)::text from public.fin_bank_accounts') || ' | '
  || zz.as('U_DIR', $q$select app.fin_bank_manual('2027-01-01', '2027-01-31')::text$q$),
  '^ERR 42501 .*permission denied.* \| ERR 42501 .*permission denied.* \| 0/1 \| ERR 42501 .*permission denied');

-- ---------- (B) hisob raqami ----------
select zz.chk('B1 tekshiruvlar: 19 raqam, dollar hisob, MFO, nom, 2027-01-01 dan oldin, noto''g''ri sana, qoldiq matn',
  zz.acc('U_ACC', '{"account":"0020800000000000001","mfo":"00014","name":"Sinov"}') || ' | '
  || zz.acc('U_ACC', '{"account":"00208840000000000002","mfo":"00014","name":"Sinov"}') || ' | '
  || zz.acc('U_ACC', '{"account":"00208000000000000002","mfo":"0014","name":"Sinov"}') || ' | '
  || zz.acc('U_ACC', '{"account":"00208000000000000002","mfo":"00014","name":"S"}') || ' | '
  || zz.acc('U_ACC', '{"account":"00208000000000000002","mfo":"00014","name":"Sinov","startDate":"2026-12-01"}') || ' | '
  || zz.acc('U_ACC', '{"account":"00208000000000000002","mfo":"00014","name":"Sinov","startDate":"2027-02-30"}') || ' | '
  || zz.acc('U_ACC', '{"account":"00208000000000000002","mfo":"00014","name":"Sinov","openingBalance":"100"}'),
  '^ERR 22023 \[fin:bank_account\].* \| ERR 22023 \[fin:bank_account\].*so''mdagi.* \| ERR 22023 \[fin:bank_mfo\].* \| ERR 22023 \[fin:bank_name\].* \| ERR 22023 \[fin:bank_start\].*2027-01-01.* \| ERR 22023 \[fin:bank_start\].* \| ERR 22023 \[fin:bank_opening\]');
select zz.chk('B2 takror: xuddi o''sha ma''lumot — o''sha hisob (dup); boshqa nom bilan — rad',
  (zz.js(zz.acc('U_ACC', '{"account":"00208000000000000001","mfo":"00014","name":"Asosiy hisob (sinov)","bankName":"Sinov bank","openingBalance":10000000}')) ->> 'id' = zz.get('ACC'))::text || ':'
  || (zz.js(zz.acc('U_ACC', '{"account":"00208000000000000001","mfo":"00014","name":"Asosiy hisob (sinov)","bankName":"Sinov bank","openingBalance":10000000}')) ->> 'dup') || ' | '
  || zz.acc('U_DIR', '{"account":"00208000000000000001","mfo":"00014","name":"Boshqa nom"}') || ' | ' || (select count(*) from public.fin_bank_accounts),
  '^true:true \| ERR 23505 \[fin:bank_acc_dup\].* \| 1$');
select zz.chk('B3 tahrirlash: versiya bilan — saqlanadi (rev 1); eski versiya — rad; javob yo''qolib qayta yuborilsa — o''sha',
  (zz.js(zz.acc('U_DIR', jsonb_build_object('id', zz.get('ACC'), 'rev', 0, 'account', '00208000000000000001', 'mfo', '00014', 'name', 'Asosiy hisob', 'bankName', 'Sinov bank', 'openingBalance', 10000000))) ->> 'rev') || ' | '
  || zz.acc('U_ACC', jsonb_build_object('id', zz.get('ACC'), 'rev', 0, 'account', '00208000000000000001', 'mfo', '00014', 'name', 'Boshqacha', 'bankName', 'Sinov bank', 'openingBalance', 10000000)) || ' | '
  || (zz.js(zz.acc('U_ACC', jsonb_build_object('id', zz.get('ACC'), 'rev', 0, 'account', '00208000000000000001', 'mfo', '00014', 'name', 'Asosiy hisob', 'bankName', 'Sinov bank', 'openingBalance', 10000000))) ->> 'dup'),
  '^1 \| ERR 40001 \[fin:bank_acc_changed\].* \| true$');

-- ---------- (C) oldindan ko'rish ----------
select zz.put('C1', zz.imp('U_FM', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000, '{"dryRun":true}')));
select zz.chk('C1 oldindan ko''rish: 7 yangi, qoldiq va zanjir mos; hech narsa yozilmadi',
  zz.sum(zz.get('C1')) || ' | ' || (zz.js(zz.get('C1')) ->> 'dryRun') || ':' || coalesce(zz.js(zz.get('C1')) ->> 'importId', '-') || ' | ' || zz.cnt(),
  '^7/0/0 \| ok:0 \| ok:0 \| true:- \| 0/0$');
select zz.chk('C2 qo''lda yozuvlar: KO-2 (1 kun farq), xarajat hujjati (№ bilan), KO-1 (sinov kassasi emas), bank orqali to''lov; komissiyalar va karta xaridi — yo''q',
  zz.ln(zz.get('C1')),
  '^1:new:cp2:ko2=k2,2:new:cp1:exp=x1,3:new:cp2:ko1=k1,4:new:-:-,5:new:-:-,6:new:-:pay=p1,7:new:cp1:-$');
select zz.chk('C3 kontragent: hisob raqami bo''yicha (cp1), STIR bo''yicha (bank — cp2; 7-qator — cp1); STIR ikki faol kartada (6-qator) — yo''q',
  (zz.js(zz.get('C1')) #>> '{counts,counterparty}') || ':' || (zz.js(zz.get('C1')) #>> '{counts,manual}') || ':' || (zz.js(zz.get('C1')) #>> '{lines,1,counterpartyName}'),
  '^4:4:Sinov Ta''minotchi$');
select zz.chk('C4 jamlar: kirim 2 300 000, chiqim 2 260 000; davr fayldan',
  trim_scale((zz.js(zz.get('C1')) ->> 'inSum')::numeric) || '/' || trim_scale((zz.js(zz.get('C1')) ->> 'outSum')::numeric) || ' | '
  || (zz.js(zz.get('C1')) ->> 'periodFrom') || '…' || (zz.js(zz.get('C1')) ->> 'periodTo'),
  '^2300000/2260000 \| 2027-01-01…2027-01-31$');

-- ---------- (D) yuklash va qayta yuklash ----------
select zz.put('D1', zz.imp('U_ACC', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000)));
select zz.chk('D1 yuklash: 7 qator, 1 yuklash; hujjat № «№» belgisisiz, maqsad bo''shliqlari bitta; qo''lda yozuv va kontragent saqlandi',
  zz.sum(zz.get('D1')) || ' | ' || zz.cnt() || ' | '
  || (select l."docNo" || ':' || l.purpose || ':' || l."counterpartyId" || ':' || (l."manualRef" ->> 'src') from public.fin_bank_lines l where l.amount = 1500000) || ' | '
  || (select i."linesTotal" || '/' || i."linesNew" || '/' || i."balanceCheck" || '/' || i."chainCheck" || '/' || i."createdByName" from public.fin_bank_imports i),
  '^7/0/0 \| ok:0 \| ok:0 \| 7/1 \| 145:Kommunal to''lov yanvar:cp1:exp \| 7/7/ok/ok/Sinov Buxgalter$');
select zz.put('D2', zz.imp('U_FM', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000)));
select zz.chk('D2 QABUL MEZONI: o''sha faylni qayta yuklash hech narsa qo''shmaydi (7 takror, yuklash yozuvi ham yo''q)',
  zz.sum(zz.get('D2')) || ' | ' || coalesce(zz.js(zz.get('D2')) ->> 'importId', '-') || ' | ' || zz.cnt(),
  '^0/7/0 \| ok:0 \| ok:0 \| - \| 7/1$');
select zz.chk('D3 qayta yuklash: qatorlar tartibi boshqacha bo''lsa ham, hujjat № «№»siz yozilgan bo''lsa ham — takror; ikki komissiya ikkalasi takror',
  zz.sum(zz.imp('U_FM', zz.f((select jsonb_agg(e order by o desc) from jsonb_array_elements(zz.get('JAN')::jsonb) with ordinality t(e, o)), '2027-01-01', '2027-01-31', 10000000, 10040000))) || ' | ' || zz.cnt()
  || ' | ' || (select count(*) from public.fin_bank_lines where amount = 5000),
  '^0/7/0 \| ok:0 \| ok:0 \| 7/1 \| 2$');
select zz.put('D4', zz.imp('U_FM', zz.f(jsonb_build_array(
  zz.l('2027-01-10', 'out', 500000, '7', 'Sinov Bank', '000000102', '', 'Naqd pul berish'),
  zz.l('2027-01-10', 'out', 5000, '', 'Sinov Bank', '', '', 'Komissiya'),
  zz.l('2027-01-10', 'out', 5000, '', 'Sinov Bank', '', '', 'Komissiya'),
  zz.l('2027-01-10', 'out', 5000, '', 'Sinov Bank', '', '', 'Komissiya'),
  zz.l('2027-01-12', 'in', 300000, '88', 'Sinov To''lovchi', '000000303', '', 'O''qish to''lovi'),
  zz.l('2027-01-15', 'out', 250000, '9', 'Sinov Ta''minotchi', '000000101', '', 'Xarid'),
  zz.l('2027-02-03', 'out', 120000, '15', 'Sinov Ta''minotchi', '000000101', '00000000000000000101', 'Xarid fevral')),
  '2027-01-10', '2027-02-05', 10500000, 9915000)));
select zz.chk('D4 ustma-ust davr: eski 5 qator takror, uchinchi bir xil komissiya va fevral qatori — yangi; zanjir 10-yanvar boshidan mos',
  zz.sum(zz.get('D4')) || ' | ' || zz.ln(zz.get('D4')) || ' | ' || zz.cnt(),
  '^2/5/0 \| ok:0 \| ok:0 \| 1:dup:-:-,2:dup:-:-,3:dup:-:-,4:new:-:-,5:dup:-:-,6:dup:-:-,7:new:cp1:- \| 9/2$');

-- ---------- (E) qoldiq va zanjir ----------
select zz.put('E0', zz.f(jsonb_build_array(zz.l('2027-02-06', 'in', 50000, '21', 'Sinov To''lovchi', '', '', 'To''lov')), '2027-02-06', '2027-02-06', 9915000, 9960000)::text);
select zz.chk('E1 qoldiq mos emas: oldindan ko''rishda farq (−5000); yuklash rad; qisqa sabab bilan ham rad',
  zz.sum(zz.imp('U_FM', zz.get('E0')::jsonb || '{"dryRun":true}')) || ' | ' || zz.imp('U_FM', zz.get('E0')::jsonb) || ' | '
  || zz.imp('U_FM', zz.get('E0')::jsonb || '{"ignoreBalance":true,"note":"xato"}') || ' | ' || zz.cnt(),
  '^1/0/0 \| mismatch:-5000 \| ok:0 \| ERR 22023 \[fin:bank_balance\].*9965000.* \| ERR 22023 \[fin:bank_balance\].* \| 9/2$');
select zz.put('E2', zz.imp('U_FM', zz.get('E0')::jsonb || '{"ignoreBalance":true,"note":"Bank chiqish qoldig''ini xato chiqargan"}'));
select zz.chk('E2 sabab bilan (ignoreBalance + izoh) — yoziladi, yuklashda «mismatch» va farq saqlanadi',
  zz.sum(zz.get('E2')) || ' | ' || zz.cnt() || ' | '
  || (select i."balanceCheck" || ':' || trim_scale(i."balanceDiff") || ':' || i.note from public.fin_bank_imports i where i."periodFrom" = '2027-02-06'),
  '^1/0/0 \| mismatch:-5000 \| ok:0 \| 10/3 \| mismatch:-5000:Bank chiqish qoldig''ini xato chiqargan$');
select zz.chk('E3 zanjirda uzilish: kirish qoldig''i kutilganidan 100 000 ko''p — ogohlantirish, yuklash yoziladi; qoldiqsiz fayl — tekshiruv yo''q',
  zz.sum(zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-08', 'out', 30000, '22', 'Sinov Bank', '', '', 'Xizmat haqi')), '2027-02-08', '2027-02-08', 10065000, 10035000))) || ' | '
  || zz.sum(zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-09', 'out', 1000, '', 'Sinov Bank', '', '', 'SMS xizmati')), '2027-02-09', '2027-02-09', null, null))) || ' | ' || zz.cnt(),
  '^1/0/0 \| ok:0 \| gap:100000 \| 1/0/0 \| none:- \| none:- \| 12/5$');
select zz.chk('E4 band qilingan qo''lda yozuv qayta ishlatilmaydi: KO-2 va KO-1 allaqachon qatorga bog''langan, sinov kassasidagi KO-1 — hisobga olinmaydi',
  zz.ln(zz.imp('U_FM', zz.f(jsonb_build_array(
    zz.l('2027-01-09', 'in', 2000000, 'n9', 'Sinov Bank', '', '', 'Naqd tushum'),
    zz.l('2027-01-10', 'out', 500000, 'z2', 'Sinov Bank', '', '', 'Naqd pul berish')), '2027-01-09', '2027-01-10', null, null, '{"dryRun":true}'))),
  '^1:new:-:-,2:new:-:-$');

-- ---------- (F) kiritish tekshiruvlari ----------
select zz.chk('F1 kelajak sanasi, noto''g''ri yo''nalish, summa (3 xona, manfiy), sana, STIR, davr qatorlarga mos emas',
  zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-11', 'in', 100, '1')), '2027-02-11', '2027-02-11', null, null)) || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', 100, '1'), zz.l('2027-02-01', 'x', 100, '2')), '2027-02-01', '2027-02-01', null, null)) || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', 100.555, '1')), '2027-02-01', '2027-02-01', null, null)) || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', -5, '1')), '2027-02-01', '2027-02-01', null, null)) || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-30', 'in', 5, '1')), '2027-02-01', '2027-02-28', null, null)) || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', 5, '1', 'X', '1234')), '2027-02-01', '2027-02-01', null, null)) || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', 5, '1')), '2027-02-02', '2027-02-03', null, null)),
  '^ERR 22023 \[fin:bank_future\] 1-qator.* \| ERR 22023 \[fin:bank_line\] 2-qator: kirim yoki chiqim.* \| ERR 22023 \[fin:bank_line\] 1-qator: summa.* \| ERR 22023 \[fin:bank_line\] 1-qator: summa.* \| ERR 22023 \[fin:bank_line\] 1-qator: sana.* \| ERR 22023 \[fin:bank_line\] 1-qator: tomon STIR.* \| ERR 22023 \[fin:bank_period\]');
select zz.chk('F2 boshqa hisob raqamining fayli, bo''sh fayl, 5000 dan ko''p qator, noma''lum hisob',
  zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', 5, '1')), '2027-02-01', '2027-02-01', null, null, '{"fileAccount":"00208000000000000777"}')) || ' | '
  || zz.imp('U_FM', zz.f('[]', '2027-02-01', '2027-02-01', null, null)) || ' | '
  || zz.imp('U_FM', zz.f((select jsonb_agg(zz.l('2027-02-01', 'in', g, g::text)) from generate_series(1, 5001) g), '2027-02-01', '2027-02-01', null, null)) || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', 5, '1')), '2027-02-01', '2027-02-01', null, null, '{"accountId":"ba_yoq"}')) || ' | ' || zz.cnt(),
  '^ERR 22023 \[fin:bank_acc_mismatch\].* \| ERR 22023 \[fin:bank_empty\].* \| ERR 22023 \[fin:bank_size\].*5001.* \| ERR P0002 \[fin:bank_acc_missing\].* \| 12/5$');
select zz.chk('F3 2027-01-01 dan oldingi qatorlar o''tkazib yuboriladi (yozilmaydi), qolganlari yuklanadi; hammasi oldingi bo''lsa — yuklash yo''q',
  zz.sum(zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2026-12-30', 'in', 100000, '501'), zz.l('2027-01-20', 'in', 70000, '502', '', '', '', 'Homiylik')), '2026-12-30', '2027-01-20', null, null))) || ' | '
  || zz.sum(zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2026-12-29', 'in', 100000, '503')), '2026-12-29', '2026-12-29', null, null))) || ' | ' || zz.cnt(),
  '^1/0/1 \| none:- \| none:- \| 0/0/1 \| none:- \| none:- \| 13/6$');

-- ---------- (G) o'qish, qulf, jurnal, cheklovlar ----------
select zz.chk('G1 holat: hisoblangan qoldiq (boshlang''ich + qatorlar), qatorlar soni, oxirgi sana; yuklashlar ro''yxati',
  (select trim_scale((a ->> 'balance')::numeric) || ':' || (a ->> 'lineCount') || ':' || (a ->> 'lastDay') from jsonb_array_elements(zz.js(zz.state('U_FM')) -> 'accounts') a) || ' | '
  || jsonb_array_length(zz.js(zz.state('U_ACC')) -> 'imports'),
  '^10004000:13:2027-02-09 \| 6$');
select zz.chk('G2 qatorlar ro''yxati: davr bo''yicha, kontragent nomi bilan; 3 yildan uzun davr — rad',
  jsonb_array_length(zz.js(zz.lines('U_FM', zz.get('ACC'), '2027-01-01', '2027-01-31'))) || ':'
  || (select r ->> 'counterpartyName' from jsonb_array_elements(zz.js(zz.lines('U_FM', zz.get('ACC'), '2027-01-01', '2027-01-31'))) r where (r ->> 'amount')::numeric = 1500000) || ' | '
  || zz.lines('U_FM', zz.get('ACC'), '2027-01-01', '2031-01-01'),
  '^9:Sinov Ta''minotchi \| ERR 22023 \[fin:period\]');
select zz.chk('G3 ko''chirma yuklangan hisob: raqami va boshlanish sanasi o''zgarmaydi; nomi va boshlang''ich qoldig''i — o''zgaradi',
  zz.acc('U_ACC', jsonb_build_object('id', zz.get('ACC'), 'rev', 1, 'account', '00208000000000000001', 'mfo', '00014', 'name', 'Asosiy hisob', 'startDate', '2027-01-05', 'openingBalance', 10000000)) || ' | '
  || zz.acc('U_ACC', jsonb_build_object('id', zz.get('ACC'), 'rev', 1, 'account', '00208000000000000003', 'mfo', '00014', 'name', 'Asosiy hisob', 'openingBalance', 10000000)) || ' | '
  || (zz.js(zz.acc('U_ACC', jsonb_build_object('id', zz.get('ACC'), 'rev', 1, 'account', '00208000000000000001', 'mfo', '00014', 'name', 'Asosiy hisob (yangi)', 'bankName', 'Sinov bank', 'openingBalance', 9000000))) ->> 'rev'),
  '^ERR 22023 \[fin:bank_acc_locked\].* \| ERR 22023 \[fin:bank_acc_locked\].* \| 2$');
select zz.chk('G4 nofaol hisobga yuklab bo''lmaydi',
  coalesce(zz.js(zz.acc('U_DIR', jsonb_build_object('id', zz.get('ACC'), 'rev', 2, 'account', '00208000000000000001', 'mfo', '00014', 'name', 'Asosiy hisob (yangi)', 'bankName', 'Sinov bank', 'openingBalance', 9000000, 'active', false))) ->> 'active', 'X') || ' | '
  || zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-01', 'in', 5, '1')), '2027-02-01', '2027-02-01', null, null)),
  '^false \| ERR 22023 \[fin:bank_acc_inactive\]');
select zz.chk('G5 o''zgarishlar jurnali: hisob yaratilgani va nomi / qoldig''i o''zgargani (kim)',
  (select count(*) from public.change_log l where l.tbl = 'fin_bank_accounts' and l.row_id = zz.get('ACC') and l.op = 'INSERT') || ':'
  || (select count(*) from public.change_log l where l.tbl = 'fin_bank_accounts' and l.row_id = zz.get('ACC') and l.op = 'UPDATE' and l.changes ? 'openingBalance' and l.actor_uid = 'U_ACC'),
  '^1:1$');
select zz.chk('G6 jadval cheklovlari (egasi yozsa ham): 2027 dan oldingi qator, takror xesh, so''m bo''lmagan hisob, sababsiz «mismatch»',
  zz.own(format($q$insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, hash) select 'q1', "accountId", "importId", '2026-12-31', 'in', 1, repeat('a', 64) from public.fin_bank_lines limit 1 returning id$q$)) || ' | '
  || zz.own(format($q$insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, hash) select 'q2', "accountId", "importId", day, dir, amount, hash from public.fin_bank_lines limit 1 returning id$q$)) || ' | '
  || zz.own($q$insert into public.fin_bank_accounts (id, account, mfo, name) values ('q3', '00208840000000000003', '00014', 'Dollar') returning id$q$) || ' | '
  || zz.own($q$update public.fin_bank_imports set note = '' where "balanceCheck" = 'mismatch' returning id$q$),
  '^ERR 23514 .*fin_bank_lines_day_check.* \| ERR 23505 .*fin_bank_lines_hash_uq.* \| ERR 23514 .*fin_bank_accounts_account_check.* \| ERR 23514 .*fin_bank_imports_mismatch_note');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
