-- =====================================================================
-- test-fin-bank.sql — moliya ish rejasi 3-bosqichi, F3.2 va F3.3 (fin-bank.sql) sinovi: bank ko'chirmasini yuklash, moslashtirish va tasniflash.
--   (A) huquqlar: kim hisob raqamini kiritadi, kim ko'chirmani yuklaydi va ko'radi; jadvalga to'g'ridan-to'g'ri yozish va ichki
--       funksiyalar yopiq;
--   (B) hisob raqami: 20 raqam, faqat so'm, MFO, 2027-01-01 dan oldin emas, takror, versiya, qatorlari bor hisob qulflanadi;
--   (C) oldindan ko'rish (dryRun): hech narsa yozilmaydi; yangi / takror / 2027-01-01 dan oldingi qatorlar; qoldiq va zanjir
--       tekshiruvi; kontragent (hisob raqami / STIR, faqat bitta mos karta); qo'lda yozuvlar bilan solishtirish (xarajat hujjati,
--       KO-1, KO-2, bank orqali to'lov; sinov kassasi va band qilingan yozuv — yo'q);
--   (D) yuklash va QABUL MEZONI «Qayta import hech narsa qo'shmaydi»; ustma-ust davr; bir kunda ikki bir xil komissiya;
--   (E) qoldiq mos emas (rad; sabab bilan — yoziladi), zanjirda uzilish (ogohlantirish);
--   (F) kiritish tekshiruvlari (kelajak sanasi, noto'g'ri qator, hajm, boshqa hisob raqami, bo'sh fayl);
--   (G) o'qish (holat, qatorlar), o'zgarishlar jurnali va jadval cheklovlari;
--   (H) F3.3 moslashtirish va tasniflash: yuklashdan keyingi avtomatik tasnif, oldindan ko'rishdagi tavsiya, huquqlar, qo'lda
--       belgilash tekshiruvlari, tasdiqlash, oldingi qaror bo'yicha tavsiya, qoidalar (buxgalter; tizim qoidalari), qo'lda bog'lash,
--       bekor qilish, holat statistikasi va jadval cheklovlari;
--   (I) audit 2026-12-15 (A6): o'sha fayl / o'sha ko'chirma boshqa ustunlar yoki formatda — rad, «ehtimol takror» tasdig'i, yuklashni
--       bekor qilish (huquq, sabab, tasdiqlangan qator, davr qulfi), zid «statiya + yozuv», so'z boshidan tasnif va soliq navbati,
--       versiyali tasdiq.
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
-- fayl: hisob, davr, qoldiqlar, qatorlar (+ qo'shimcha maydonlar). Fayl xeshi — mazmundan (haqiqiy SHA-256 kabi: boshqa fayl —
--   boshqa xesh; audit 2026-12-15 F1 dan beri o'sha xesh qayta yuklashni to'xtatadi, shuning uchun hamma faylga bitta xesh berilmaydi)
create or replace function zz.f(p_lines jsonb, p_from text, p_to text, p_open numeric, p_close numeric, o jsonb default '{}'::jsonb) returns jsonb language sql as $$
  select jsonb_build_object('accountId', zz.get('ACC'), 'fileName', 'sinov.csv',
                            'fileHash', encode(sha256(convert_to(concat_ws('|', p_lines::text, p_from, p_to, p_open::text, p_close::text), 'UTF8')), 'hex'),
                            'fileAccount', '00208000000000000001',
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

-- ---------- (H) F3.3: moslashtirish va tasniflash ----------
-- (bitta so'rov ichida ham oldingi chaqiruvlar natijasini ko'rish uchun — plpgsql: har so'rov yangi snapshot bilan)
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return r; end $$;
create or replace function zz.lid(p_day text, p_amount numeric, p_n int default 1) returns text language plpgsql as $$
begin return (select id from public.fin_bank_lines where day = p_day::date and amount = p_amount order by "createdAt", id offset p_n - 1 limit 1); end $$;
create or replace function zz.st(p_id text) returns text language plpgsql as $$
begin return (select state || ':' || coalesce("articleId", '-') || ':' || coalesce("classSrc", '-') || ':' || coalesce("linkSrc" || '=' || "linkId", '-')
                from public.fin_bank_lines where id = p_id); end $$;
create or replace function zz.rev(p_id text) returns int language plpgsql as $$ begin return (select rev from public.fin_bank_lines where id = p_id); end $$;
create or replace function zz.set(p_uid text, p jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_line_set(%L::jsonb)::text', p::text)) $$;
create or replace function zz.conf(p_uid text, p jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_confirm(%L::jsonb)::text', p::text)) $$;
create or replace function zz.auto(p_uid text) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_auto(%L::jsonb)::text', jsonb_build_object('accountId', zz.get('ACC'))::text)) $$;
create or replace function zz.cand(p_uid text, p_line text) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_candidates(%L)::text', p_line)) $$;
create or replace function zz.rules(p_uid text) returns text language sql as $$
  select zz.as(p_uid, 'select public.fin_bank_rules()::text') $$;
create or replace function zz.rsave(p_uid text, p jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_rule_save(%L::jsonb)::text', p::text)) $$;
create or replace function zz.cnts() returns text language plpgsql as $$
begin return (select count(*) filter (where state = 'open') || '/' || count(*) filter (where state = 'auto') || '/' || count(*) filter (where state = 'done')
                from public.fin_bank_lines); end $$;
select zz.put('L_EXP', zz.lid('2027-01-08', 1500000)), zz.put('L_KO2', zz.lid('2027-01-08', 2000000)), zz.put('L_KO1', zz.lid('2027-01-10', 500000)),
       zz.put('L_PAY', zz.lid('2027-01-12', 300000)), zz.put('L_XAR', zz.lid('2027-01-15', 250000)), zz.put('L_HOM', zz.lid('2027-01-20', 70000)),
       zz.put('L_FEV', zz.lid('2027-02-03', 120000)), zz.put('L_TOL', zz.lid('2027-02-06', 50000)), zz.put('L_XIZ', zz.lid('2027-02-08', 30000)),
       zz.put('L_SMS', zz.lid('2027-02-09', 1000)), zz.put('L_FEE1', zz.lid('2027-01-10', 5000, 1)), zz.put('L_FEE2', zz.lid('2027-01-10', 5000, 2));

select zz.chk('H1 yuklashdan keyin avtomatik tasnif: qo''lda yozuvlarga moslash (xarajat hujjati — hujjatdagi statiya va kontragent, KO-2, KO-1, bank to''lovi), komissiyalar — tizim qoidasi; qolgani ochiq',
  zz.cnts() || ' | ' || zz.st(zz.get('L_EXP')) || ' | ' || zz.st(zz.get('L_KO2')) || ' | ' || zz.st(zz.get('L_KO1')) || ' | ' || zz.st(zz.get('L_PAY')) || ' | '
  || zz.st(zz.get('L_FEE1')) || ':' || (select "ruleId" from public.fin_bank_lines where id = zz.get('L_FEE1')) || ' | ' || zz.st(zz.get('L_XAR'))
  || ' | ' || (select "counterpartyId" from public.fin_bank_lines where id = zz.get('L_EXP')),
  '^6/7/0 \| auto:EX-11:match:exp=x1 \| auto:OP-02:match:ko2=k2 \| auto:OP-01:match:ko1=k1 \| auto:IN-01:match:pay=p1 \| auto:EX-40:rule:-:sys_out_fee \| open:-:-:- \| cp1$');

-- G4 da nofaol qilingan hisob qayta faol
select zz.own(format('update public.fin_bank_accounts set active = true where id = %L returning id', zz.get('ACC')));
select zz.put('H2', zz.f(jsonb_build_array(
  zz.l('2027-02-09', 'out', 2500, '', 'Sinov Bank', '', '', 'Hisob raqamiga xizmat ko''rsatganlik uchun komissiya'),
  zz.l('2027-02-09', 'in', 40000, '', 'Sinov Kimdir', '', '', 'Noma''lum tushum')), '2027-02-09', '2027-02-09', null, null)::text);
select zz.chk('H2 oldindan ko''rishda tavsiya (komissiya — EX-40, qoida; noma''lum — yo''q); yuklashda tavsiyalar soni qaytadi va qator «auto»',
  (select string_agg(coalesce((r #>> '{suggest,articleId}') || ':' || (r #>> '{suggest,src}'), '-'), ',' order by o)
     from jsonb_array_elements(zz.js(zz.imp('U_FM', zz.get('H2')::jsonb || '{"dryRun": true}')) -> 'lines') with ordinality t(r, o)) || ' | '
  || (zz.js(zz.imp('U_FM', zz.get('H2')::jsonb)) #>> '{counts,auto}') || ' | ' || zz.st(zz.lid('2027-02-09', 2500)) || ' | ' || zz.st(zz.lid('2027-02-09', 40000)),
  '^EX-40:rule,- \| 1 \| auto:EX-40:rule:- \| open:-:-:-$');

-- qayta audit 2026-12-17 (R5-3): tizim qoidalari 32 ta (+ sys_out_inps — INPS alohida, OP-25)
select zz.chk('H3 huquqlar: anon — yopiq; kassir va o''qituvchi — rad (belgilash, tasdiqlash, qayta tasniflash, nomzodlar, qoidalar); Moliya menejeri qoida o''zgartira olmaydi; qoidalar jadvaliga to''g''ridan-to''g''ri yozish va ichki funksiyalar yopiq',
  zz.set(null, jsonb_build_object('id', zz.get('L_XAR'), 'articleId', 'EX-32')) || ' | '
  || zz.set('U_KAS', jsonb_build_object('id', zz.get('L_XAR'), 'articleId', 'EX-32')) || ' | '
  || zz.conf('U_TCH', jsonb_build_object('ids', jsonb_build_array(zz.get('L_EXP')))) || ' | ' || zz.auto('U_KAS') || ' | '
  || zz.cand('U_KAS', zz.get('L_EXP')) || ' | ' || zz.rules('U_TCH') || ' | '
  || zz.rsave('U_FM', '{"name": "Sinov", "dir": "out", "words": "sinov", "articleId": "EX-40"}') || ' | '
  || (zz.js(zz.rules('U_FM')) ->> 'canEdit') || ':' || jsonb_array_length(zz.js(zz.rules('U_FM')) -> 'rules') || ' | '
  || zz.as('U_DIR', $q$insert into public.fin_bank_rules (id, name, words, "articleId") values ('q', 'Sinov', 'zz', 'EX-40') returning id$q$) || ' | '
  || zz.as('U_DIR', format('select app.fin_bank_autorun(%L)::text', zz.get('ACC'))) || ' | ' || zz.st(zz.get('L_XAR')),
  '^ERR 42501 \[\] permission denied.* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rights\].* \| ERR 42501 \[fin:bank_rule_rights\].* \| false:32 \| ERR 42501 .* \| ERR 42501 .* \| open:-:-:-$');

select zz.chk('H4 belgilash tekshiruvlari: qator yo''q, eski versiya, bo''sh tanlov, noma''lum statiya, chiqimga IN statiya, izohsiz OP-16 va EX-49, summasi boshqa yozuv, bank orqali bo''lmagan hujjat, chala bog''lanish, nofaol kontragent; qator o''zgarmadi',
  zz.set('U_FM', '{"id": "yoq", "articleId": "EX-32"}') || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'rev', 99, 'articleId', 'EX-32')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'))) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'articleId', 'ZZ-01')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'articleId', 'IN-01')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'articleId', 'OP-16')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'articleId', 'EX-49', 'note', 'abc')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'linkSrc', 'exp', 'linkId', 'x1')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'linkSrc', 'exp', 'linkId', 'x2')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'linkSrc', 'exp')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'articleId', 'EX-32', 'counterpartyId', 'cp5')) || ' | '
  || zz.st(zz.get('L_XAR')) || ':' || zz.rev(zz.get('L_XAR')),
  '^ERR P0002 \[fin:bank_line_missing\].* \| ERR 40001 \[fin:bank_line_changed\].* \| ERR 22023 \[fin:bank_class_empty\].* \| ERR 22023 \[fin:bank_article\].* \| ERR 22023 \[fin:bank_article_dir\].* \| ERR 22023 \[fin:bank_note_req\].* \| ERR 22023 \[fin:bank_note_req\].* \| ERR 22023 \[fin:bank_link_amount\].* \| ERR 22023 \[fin:bank_link_missing\].* \| ERR 22023 \[fin:bank_link\].* \| ERR 22023 \[fin:bank_cp\].* \| open:-:-:-:0$');

select zz.put('ALL', (select jsonb_agg(id)::text from public.fin_bank_lines));
select zz.chk('H5 tavsiyalarni tasdiqlash: faqat «auto» qatorlar (8 tasdiq, ochiqlari o''tkazib yuboriladi); manba saqlanadi, kim tasdiqlagani yoziladi; takror — 0',
  (zz.js(zz.conf('U_FM', jsonb_build_object('ids', zz.get('ALL')::jsonb))) ->> 'confirmed') || ':'
  || (zz.js(zz.conf('U_FM', jsonb_build_object('ids', zz.get('ALL')::jsonb))) ->> 'confirmed') || ' | ' || zz.cnts() || ' | '
  || zz.q($q$select string_agg(distinct "decidedByName", ',') from public.fin_bank_lines where state = 'done'$q$) || ' | '
  || zz.q($q$select count(*) filter (where "classSrc" = 'match') || '/' || count(*) filter (where "classSrc" = 'rule') from public.fin_bank_lines where state = 'done'$q$) || ' | '
  || zz.conf('U_FM', '{"ids": []}'),
  '^8:0 \| 7/0/8 \| Sinov Moliyachi \| 4/4 \| ERR 22023 \[fin:bank_ids\]');

select zz.chk('H6 qo''lda belgilash (statiya EX-32) — tasdiqlangan, manba «manual»; qayta tasniflashda shu kontragentning boshqa qatori oldingi qaror bo''yicha tavsiya oladi',
  coalesce(zz.js(zz.set('U_FM', jsonb_build_object('id', zz.get('L_XAR'), 'rev', zz.rev(zz.get('L_XAR')), 'articleId', 'EX-32'))) #>> '{line,articleName}', 'xato') || ' | '
  || zz.st(zz.get('L_XAR')) || ':' || zz.q(format('select "decidedByName" from public.fin_bank_lines where id = %L', zz.get('L_XAR'))) || ' | '
  || (zz.js(zz.auto('U_FM')) #>> '{counts,auto}') || ' | ' || zz.st(zz.get('L_FEV')),
  '^Kanselyariya va chop etish \| done:EX-32:manual:-:Sinov Moliyachi \| 1 \| auto:EX-32:history:-$');

select zz.chk('H7 OP-16 «aniqlanmagan» izoh bilan — saqlanadi (needsNote belgisi); izoh probellari bittaga',
  (select (j #>> '{line,articleId}') || ':' || (j #>> '{line,needsNote}') || ':' || (j #>> '{line,note}')
     from zz.js(zz.set('U_FM', jsonb_build_object('id', zz.get('L_TOL'), 'articleId', 'OP-16', 'note', '  Kim   to''lagani aniqlanmoqda '))) j) || ' | ' || zz.st(zz.get('L_TOL')),
  '^OP-16:true:Kim to''lagani aniqlanmoqda \| done:OP-16:manual:-$');

select zz.chk('H8 qoida tekshiruvlari: nom, shartsiz, qisqa ibora, yo''nalishga mos bo''lmagan statiya (kirimga EX, ikkalasiga IN), STIR, hisob raqami, nofaol statiya',
  zz.rsave('U_ACC', '{"name": "X", "dir": "out", "words": "sinov", "articleId": "EX-40"}') || ' | '
  || zz.rsave('U_ACC', '{"name": "Shartsiz", "dir": "out", "articleId": "EX-40"}') || ' | '
  || zz.rsave('U_ACC', '{"name": "Qisqa", "dir": "out", "words": "sinov;ab", "articleId": "EX-40"}') || ' | '
  || zz.rsave('U_ACC', '{"name": "Kirim", "dir": "in", "words": "sinov", "articleId": "EX-40"}') || ' | '
  || zz.rsave('U_ACC', '{"name": "Ikkalasi", "dir": "any", "words": "sinov", "articleId": "IN-06"}') || ' | '
  || zz.rsave('U_ACC', '{"name": "STIR", "dir": "out", "partyStir": "123", "articleId": "EX-40"}') || ' | '
  || zz.rsave('U_ACC', '{"name": "Hisob", "dir": "out", "partyAccount": "0001", "articleId": "EX-40"}') || ' | '
  || zz.rsave('U_ACC', '{"name": "Statiya", "dir": "out", "words": "sinov", "articleId": "ZZ-01"}'),
  '^ERR 22023 \[fin:bank_rule_name\].* \| ERR 22023 \[fin:bank_rule_cond\].* \| ERR 22023 \[fin:bank_rule_words\].* \| ERR 22023 \[fin:bank_article_dir\].* \| ERR 22023 \[fin:bank_article_dir\].* \| ERR 22023 \[fin:bank_rule_stir\].* \| ERR 22023 \[fin:bank_rule_account\].* \| ERR 22023 \[fin:bank_article\]');

select zz.put('R1', zz.js(zz.rsave('U_ACC', '{"name": "Homiylik", "dir": "in", "words": "Homiylik;  HOMIYLIK ;\n;yordam puli", "articleId": "IN-06"}')) ->> 'id');
select zz.put('R2', zz.js(zz.rsave('U_ACC', '{"name": "SMS xizmati", "dir": "out", "words": "sms xizmat", "articleId": "EX-49", "priority": 10}')) ->> 'id');
select zz.chk('H9 buxgalter qoida qo''shadi (iboralar kichik harfga, takrorsiz); qayta tasniflashda qo''llanadi; izoh majburiy statiyadagi tavsiya izohsiz tasdiqlanmaydi; qoidalar ro''yxatida qo''llanish soni',
  zz.q(format('select words from public.fin_bank_rules where id = %L', zz.get('R1'))) || ' | ' || (zz.js(zz.auto('U_ACC')) #>> '{counts,auto}') || ' | '
  || zz.st(zz.get('L_HOM')) || ' | ' || zz.st(zz.get('L_SMS')) || ' | '
  || (select j ->> 'confirmed' || ':' || (j ->> 'skipped') from zz.js(zz.conf('U_ACC', jsonb_build_object('ids', jsonb_build_array(zz.get('L_SMS'), zz.get('L_HOM'))))) j) || ' | '
  || zz.st(zz.get('L_SMS')) || ' | '
  || (select (r ->> 'hits') || ':' || (r ->> 'articleName') from jsonb_array_elements(zz.js(zz.rules('U_ACC')) -> 'rules') r where r ->> 'id' = zz.get('R1')) || ':'
  || (zz.js(zz.rules('U_ACC')) ->> 'canEdit'),
  '^homiylik;yordam puli \| 3 \| auto:IN-06:rule:- \| auto:EX-49:rule:- \| 1:1 \| auto:EX-49:rule:- \| 1:Boshqa operatsion daromad.*:true$');

select zz.chk('H10 tizim qoidasi: faqat navbat va yoqish / o''chirish o''zgaradi (nom, iboralar — yo''q); qoidada eski versiya — rad; tahrirlash yoziladi',
  coalesce(zz.js(zz.rsave('U_ACC', jsonb_build_object('id', 'sys_out_fee', 'name', 'Boshqa nom', 'words', 'xyz', 'priority', 50, 'active', false))) ->> 'ok', 'xato') || ' | '
  || zz.q($q$select name || ':' || (words like 'komissiya;%') || ':' || priority || ':' || active || ':' || rev from public.fin_bank_rules where id = 'sys_out_fee'$q$) || ' | '
  || zz.rsave('U_ACC', jsonb_build_object('id', zz.get('R1'), 'rev', 7, 'name', 'Homiylik', 'dir', 'in', 'words', 'homiylik', 'articleId', 'IN-06')) || ' | '
  || coalesce(zz.js(zz.rsave('U_ACC', jsonb_build_object('id', 'sys_out_fee', 'rev', 1, 'priority', 501, 'active', true))) ->> 'ok', 'xato'),
  '^true \| Bank komissiyasi va hisob xizmati:true:50:false:1 \| ERR 40001 \[fin:bank_rule_changed\].* \| true$');

select zz.chk('H11 qatordan qoida: Moliya menejeri — rad (qator o''zgarmaydi); tomonsiz qator — rad; kontragentli qator — qoida (kontragent → statiya), tavsiya manbai saqlanadi',
  zz.set('U_FM', jsonb_build_object('id', zz.get('L_FEV'), 'articleId', 'EX-32', 'makeRule', true)) || ' | ' || zz.st(zz.get('L_FEV')) || ' | '
  || zz.set('U_ACC', jsonb_build_object('id', zz.get('L_XIZ'), 'articleId', 'EX-40', 'makeRule', true)) || ' | '
  || coalesce(zz.js(zz.set('U_ACC', jsonb_build_object('id', zz.get('L_FEV'), 'articleId', 'EX-32', 'makeRule', true))) #>> '{line,state}', 'xato') || ' | '
  || zz.st(zz.get('L_FEV')) || ' | '
  || zz.q($q$select name || ':' || dir || ':' || coalesce("counterpartyId", '-') || ':' || "articleId" || ':' || "partyAccount" || ':' || system
               from public.fin_bank_rules where not system and "counterpartyId" = 'cp1'$q$),
  '^ERR 42501 \[fin:bank_rule_rights\].* \| auto:EX-32:history:- \| ERR 22023 \[fin:bank_rule_cond\].* \| done \| done:EX-32:history:- \| Sinov Ta''minotchi:out:cp1:EX-32::false$');

set local session_replication_role = replica;
insert into public.fin_exp_docs (id, origin, method, date, "counterpartyId", "partyName", "docNo", note, amount, lines, status, "clientRef", "createdAt") values
  ('x3', 'form', 'bank', '2027-01-10', 'cp2', 'Sinov Bank', '', 'Komissiya', 5000,
   '[{"lineNo":1,"articleId":"EX-40","amount":5000,"note":""}]', 'posted', 'ref-x3-00000001', '2027-01-10 18:00+05');
set local session_replication_role = origin;
select zz.chk('H12 qo''lda bog''lash: nomzodlar (summa va yo''nalish teng, ±30 kun); yozuv bitta qatorga — ikkinchisiga rad, nomzodlarda «band»; joriy bog''lanish belgilanadi',
  (select string_agg((c ->> 'src') || '=' || (c ->> 'id') || ':' || (c ->> 'articleId') || ':' || coalesce(c #>> '{usedBy,id}', '-'), ',')
     from jsonb_array_elements(zz.js(zz.cand('U_FM', zz.get('L_FEE1')))) c) || ' | '
  || coalesce(zz.js(zz.set('U_FM', jsonb_build_object('id', zz.get('L_FEE1'), 'linkSrc', 'exp', 'linkId', 'x3'))) #>> '{line,linkLabel}', 'xato') || ' | '
  || zz.st(zz.get('L_FEE1')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_FEE2'), 'linkSrc', 'exp', 'linkId', 'x3')) || ' | '
  || (select (c #>> '{usedBy,id}' = zz.get('L_FEE1'))::text from jsonb_array_elements(zz.js(zz.cand('U_FM', zz.get('L_FEE2')))) c) || ' | '
  || (select (c ->> 'current') from jsonb_array_elements(zz.js(zz.cand('U_FM', zz.get('L_EXP')))) c where c ->> 'id' = 'x1'),
  '^exp=x3:EX-40:- \| Xarajat hujjati — Sinov Bank \| done:EX-40:manual:exp=x3 \| ERR 23505 \[fin:bank_link_used\].* \| true \| true$');

select zz.chk('H13 qarorni bekor qilish: qator qayta tasniflanadi (o''sha KO-2 yozuviga moslashadi), tasdiq olib tashlanadi',
  coalesce(zz.js(zz.set('U_FM', jsonb_build_object('id', zz.get('L_KO2'), 'reset', true))) #>> '{line,state}', 'xato') || ' | ' || zz.st(zz.get('L_KO2')) || ':'
  || coalesce(zz.q(format('select "decidedAt"::text from public.fin_bank_lines where id = %L', zz.get('L_KO2'))), '-'),
  '^auto \| auto:OP-02:match:ko2=k2:-$');

select zz.chk('H14 holat: ochiq / tavsiya / tasdiqlangan soni va avtomatik ulush (tasdiqlanganlardan qo''lda bo''lmaganlari); Moliya menejeri qoidani tahrirlay olmaydi',
  (select (a ->> 'open') || '/' || (a ->> 'auto') || '/' || (a ->> 'done') || ':' || (a ->> 'autoRate') from jsonb_array_elements(zz.js(zz.state('U_FM')) -> 'accounts') a where a ->> 'id' = zz.get('ACC'))
  || ':' || (zz.js(zz.state('U_FM')) ->> 'canEditRules'),
  '^' || (select count(*) filter (where state = 'open') || '/' || count(*) filter (where state = 'auto') || '/' || count(*) filter (where state = 'done') || ':'
                 || round(100.0 * count(*) filter (where state = 'done' and "classSrc" <> 'manual') / count(*) filter (where state = 'done'))
            from public.fin_bank_lines) || ':false$');

select zz.chk('H15 qatorlar ro''yxati: statiya nomi, qoida nomi, bog''langan yozuv nomi',
  (select (r ->> 'articleName') || ':' || (r ->> 'linkLabel') from jsonb_array_elements(zz.js(zz.lines('U_FM', zz.get('ACC'), '2027-01-01', '2027-01-31'))) r where r ->> 'id' = zz.get('L_EXP')) || ' | '
  || (select (r ->> 'ruleName') from jsonb_array_elements(zz.js(zz.lines('U_FM', zz.get('ACC'), '2027-01-01', '2027-02-28'))) r where r ->> 'id' = zz.get('L_HOM')),
  '^Elektr energiyasi:Xarajat hujjati №145 — Sinov Ta''minotchi \| Homiylik$');

select zz.chk('H16 jadval cheklovlari (egasi yozsa ham): statiyasiz tasdiq, yarim bog''lanish, bitta yozuv ikki qatorda, shartsiz qoida; qoidalar jurnali',
  zz.own(format($q$update public.fin_bank_lines set state = 'done' where id = %L returning id$q$, zz.get('L_XIZ'))) || ' | '
  || zz.own(format($q$update public.fin_bank_lines set "linkId" = null where id = %L returning id$q$, zz.get('L_EXP'))) || ' | '
  || zz.own(format($q$update public.fin_bank_lines set "linkSrc" = 'exp', "linkId" = 'x1' where id = %L returning id$q$, zz.get('L_XAR'))) || ' | '
  || zz.own($q$insert into public.fin_bank_rules (id, name, "articleId") values ('q4', 'Shartsiz', 'EX-40') returning id$q$) || ' | '
  || (select count(*) from public.change_log l where l.tbl = 'fin_bank_rules' and l.row_id = zz.get('R1') and l.op = 'INSERT' and l.actor_uid = 'U_ACC'),
  '^ERR 23514 .*fin_bank_lines_class_chk.* \| ERR 23514 .*fin_bank_lines_class_chk.* \| ERR 23505 .*fin_bank_lines_link_uq.* \| ERR 23514 .*fin_bank_rules_cond.* \| 1$');

-- ---------- (I) audit 2026-12-15 (A6): takror yuklash, bekor qilish, tasnif iboralari, zid bog'lanish, versiyali tasdiq ----------
-- I1: o'sha fayl (D1 xeshi) boshqa ustunlar bilan — hujjat № ustuni tanlanmagan (oldin 5 qator ikki marta yozilardi)
select zz.put('I1L', (select jsonb_agg(e || '{"docNo": ""}'::jsonb order by o) from jsonb_array_elements(zz.get('JAN')::jsonb) with ordinality t(e, o))::text);
select zz.put('I1F', (zz.f(zz.get('I1L')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000)
                      || jsonb_build_object('fileHash', zz.f(zz.get('JAN')::jsonb, '2027-01-01', '2027-01-31', 10000000, 10040000) ->> 'fileHash'))::text);
select zz.put('I1C', zz.cnt());
select zz.chk('I1 F1: o''sha fayl boshqa ustunlar bilan (hujjat № tanlanmagan) — oldindan ko''rishda «bu fayl yuklangan» va «ehtimol takror» (qaysi qatorga o''xshashi); yuklash rad (belgisiz ham, faqat sameFile bilan ham), hech narsa qo''shilmadi',
  (select (j #>> '{counts,new}') || '/' || (j #>> '{counts,dup}') || ' | ' || coalesce(j #>> '{counts,maybeDup}', '-') || ' | '
          || coalesce((j #>> '{sameFile,importId}') = (zz.js(zz.get('D1')) ->> 'importId'), false)::text || ' | '
          || coalesce((select string_agg((r ->> 'n') || '=' || coalesce(r #>> '{maybeDup,docNo}', '-'), ',' order by (r ->> 'n')::int)
                         from jsonb_array_elements(j -> 'lines') r where r ->> 'status' = 'new'), '-')
     from zz.js(zz.imp('U_FM', zz.get('I1F')::jsonb || '{"dryRun": true}')) j) || ' | '
  || zz.imp('U_FM', zz.get('I1F')::jsonb) || ' | '
  || zz.imp('U_FM', zz.get('I1F')::jsonb || '{"sameFile": true}') || ' | ' || (zz.cnt() = zz.get('I1C'))::text,
  '^5/2 \| 5 \| true \| 1=n1,2=145,3=7,6=88,7=9 \| ERR 23505 \[fin:bank_file_dup\].* \| ERR 23505 \[fin:bank_maybe_dup\].* \| true$');

-- I2: o'sha ko'chirma boshqa formatda (maqsad boshqacha yozilgan — boshqa xesh, boshqa kalit)
select zz.put('I2F', zz.f((select jsonb_agg(e || jsonb_build_object('purpose', (e ->> 'purpose') || ' (eksport 2)') order by o)
                             from jsonb_array_elements(zz.get('JAN')::jsonb) with ordinality t(e, o)), '2027-01-01', '2027-01-31', null, null)::text);
select zz.chk('I2 F1: o''sha ko''chirma boshqa formatda (boshqa xesh) — 7 qator ham «ehtimol takror»; tasdiqsiz yuklash rad, hech narsa qo''shilmadi',
  (select (j #>> '{counts,new}') || '/' || (j #>> '{counts,dup}') || ':' || coalesce(j #>> '{counts,maybeDup}', '-') || ':' || coalesce(j ->> 'sameFile', 'null')
     from zz.js(zz.imp('U_FM', zz.get('I2F')::jsonb || '{"dryRun": true}')) j) || ' | '
  || zz.imp('U_FM', zz.get('I2F')::jsonb) || ' | ' || (zz.cnt() = zz.get('I1C'))::text,
  '^7/0:7:null \| ERR 23505 \[fin:bank_maybe_dup\].* \| true$');

-- I3: haqiqiy yangi qator (o'sha kun va summa — boshqa to'lov): tasdiqsiz rad, «takror emas» bilan yoziladi
select zz.put('I3F', zz.f(jsonb_build_array(zz.l('2027-02-09', 'out', 1000, '', 'Sinov Bank', '', '', 'SMS xabarnoma (ikkinchi)')), '2027-02-09', '2027-02-09', null, null)::text);
select zz.put('I3a', zz.imp('U_FM', zz.get('I3F')::jsonb));
select zz.put('I3', zz.imp('U_FM', zz.get('I3F')::jsonb || '{"confirmDup": true}'));
select zz.put('I3ID', zz.js(zz.get('I3')) ->> 'importId');
select zz.chk('I3 F1: hisobdagi qator bilan sana / yo''nalish / summa bir xil yangi qator — tasdiqsiz rad, confirmDup bilan yoziladi (o''xshagan qator ko''rsatiladi)',
  zz.get('I3a') || ' | ' || coalesce(zz.sum(zz.get('I3')), '-') || ':' || coalesce(zz.js(zz.get('I3')) #>> '{counts,maybeDup}', '-') || ':'
  || coalesce((zz.js(zz.get('I3')) #>> '{lines,0,maybeDup,lineId}') = zz.get('L_SMS'), false)::text || ' | ' || (zz.cnt() <> zz.get('I1C'))::text,
  '^ERR 23505 \[fin:bank_maybe_dup\].* \| 1/0/0 \| none:- \| none:-:1:true \| true$');

select zz.chk('I4 F1: yuklashni bekor qilish — Moliya menejeri rad; qisqa sabab rad; tasdiqlangan qatori bor yuklash (yanvar) rad; buxgalter — qatorlar o''chdi, yuklash «bekor qilingan» (kim, sabab); takror — already; holatda canUndo',
  zz.as('U_FM', format('select public.fin_bank_import_undo(%L::jsonb)::text', jsonb_build_object('importId', zz.get('I3ID'), 'reason', 'Xato yuklangan'))) || ' | '
  || zz.as('U_ACC', format('select public.fin_bank_import_undo(%L::jsonb)::text', jsonb_build_object('importId', zz.get('I3ID'), 'reason', 'xato'))) || ' | '
  || zz.as('U_ACC', format('select public.fin_bank_import_undo(%L::jsonb)::text', jsonb_build_object('importId', zz.js(zz.get('D1')) ->> 'importId', 'reason', 'Xato yuklangan'))) || ' | '
  || coalesce((select (s ->> 'canUndo') from jsonb_array_elements(zz.js(zz.state('U_ACC')) -> 'imports') s where s ->> 'id' = zz.get('I3ID')), '-') || ':'
  || coalesce((select (s ->> 'canUndo') from jsonb_array_elements(zz.js(zz.state('U_ACC')) -> 'imports') s where s ->> 'id' = zz.js(zz.get('D1')) ->> 'importId'), '-') || ' | '
  || coalesce(zz.js(zz.as('U_ACC', format('select public.fin_bank_import_undo(%L::jsonb)::text', jsonb_build_object('importId', zz.get('I3ID'), 'reason', 'Ikkinchi SMS qatori xato yuklangan')))) ->> 'deleted', 'x') || ' | '
  || zz.own(format($q$select count(*) || ':' || (select "undoneByName" || ':' || "undoReason" from public.fin_bank_imports where id = %L) from public.fin_bank_lines where "importId" = %L$q$, zz.get('I3ID'), zz.get('I3ID'))) || ' | '
  || coalesce(zz.js(zz.as('U_ACC', format('select public.fin_bank_import_undo(%L::jsonb)::text', jsonb_build_object('importId', zz.get('I3ID'), 'reason', 'yana bir bor')))) ->> 'already', 'x') || ' | '
  || coalesce((select (s ->> 'canUndo') || ':' || (s ->> 'undoneAt' is not null)::text from jsonb_array_elements(zz.js(zz.state('U_ACC')) -> 'imports') s where s ->> 'id' = zz.get('I3ID')), '-')
  || ' | ' || (zz.cnt() = zz.get('I1C'))::text,
  '^ERR 42501 \[fin:bank_undo_rights\].* \| ERR 22023 \[fin:bank_undo_reason\].* \| ERR 22023 \[fin:bank_undo_done\].* \| true:false \| 1 \| 0:Sinov Buxgalter:Ikkinchi SMS qatori xato yuklangan \| true \| false:true \| false$');

select zz.put('I5', zz.imp('U_FM', zz.get('I3F')::jsonb || '{"confirmDup": true}'));
select zz.chk('I5 F1: bekor qilingan yuklashning fayli qayta yuklanadi (uning xeshi to''siq emas); yopilgan davrda bekor qilish — rad (fin:locked)',
  coalesce(zz.sum(zz.get('I5')), '-') || ':' || coalesce(zz.js(zz.get('I5')) ->> 'sameFile', 'null') || ' | '
  || zz.q($q$select 'q' from (select zz.own($o$update public.fin_org set "lockedThrough" = '2027-02-09' where id = 'main' returning id$o$)) z$q$) || ':'
  || zz.as('U_ACC', format('select public.fin_bank_import_undo(%L::jsonb)::text', jsonb_build_object('importId', zz.js(zz.get('I5')) ->> 'importId', 'reason', 'Yopilgan davrda sinov'))) || ':'
  || zz.q($q$select 'r' from (select zz.own($o$update public.fin_org set "lockedThrough" = null where id = 'main' returning id$o$)) z$q$),
  '^1/0/0 \| none:- \| none:-:null \| q:ERR 42501 \[fin:locked\].*:r$');

select zz.chk('I6 F5: bog''langan yozuvga zid statiya — rad (KO-2 + IN-06, xarajat hujjati EX-11 + EX-32), qator o''zgarmaydi; yozuv statiyasi bilan — saqlanadi',
  zz.set('U_FM', jsonb_build_object('id', zz.get('L_KO2'), 'articleId', 'IN-06', 'linkSrc', 'ko2', 'linkId', 'k2', 'note', 'Homiylik tushumi')) || ' | '
  || zz.set('U_FM', jsonb_build_object('id', zz.get('L_EXP'), 'articleId', 'EX-32', 'linkSrc', 'exp', 'linkId', 'x1')) || ' | '
  || zz.st(zz.get('L_KO2')) || ' ' || zz.st(zz.get('L_EXP')) || ' | '
  || coalesce(zz.js(zz.set('U_FM', jsonb_build_object('id', zz.get('L_KO2'), 'articleId', 'OP-02', 'linkSrc', 'ko2', 'linkId', 'k2'))) #>> '{line,state}', 'x') || ':' || zz.st(zz.get('L_KO2')),
  '^ERR 22023 \[fin:bank_link_article\].* \| ERR 22023 \[fin:bank_link_article\].* \| auto:OP-02:match:ko2=k2 done:EX-11:match:exp=x1 \| done:done:OP-02:match:ko2=k2$');

-- reliz 71: «Bankka topshirish» summasi bank qatoridan 500 so'mdan kam farq qilsa (qo'lda bo'lmaydigan 3 so'm) — qo'lda bog'lanadi, nomzodlarda
--   ko'rinadi; 500 so'm va undan katta farq, qadam o'chiq (0) yoki boshqa turdagi yozuv — rad
savepoint i6b;
set local session_replication_role = replica;
update public.cash_docs set amount = 2000003 where id = 'k2';
set local session_replication_role = origin;
select (select string_agg((x ->> 'id') || '=' || (x ->> 'amount'), ',') from jsonb_array_elements(zz.js(zz.cand('U_FM', zz.get('L_KO2')))) x) || ' | '
  || coalesce(zz.js(zz.set('U_FM', jsonb_build_object('id', zz.get('L_KO2'), 'articleId', 'OP-02', 'linkSrc', 'ko2', 'linkId', 'k2'))) #>> '{line,state}', 'x') as i6b \gset
set local session_replication_role = replica;
update public.cash_docs set amount = 2000500 where id = 'k2';
set local session_replication_role = origin;
select zz.set('U_FM', jsonb_build_object('id', zz.get('L_KO2'), 'articleId', 'OP-02', 'linkSrc', 'ko2', 'linkId', 'k2')) || ' | ' || coalesce(zz.cand('U_FM', zz.get('L_KO2')), 'x') as i6c \gset
rollback to savepoint i6b;
select zz.chk('I6b reliz 71: KO-2 2 000 003 ↔ bank 2 000 000 — nomzod va bog''lanadi; 500 so''m farq — rad va nomzod emas', :'i6b' || ' | ' || :'i6c',
  '^k2=2000003 \| done \| ERR 22023 \[fin:bank_link_amount\].* \| \[\]$');

-- I7: tizim qoidalari — so'z boshidan, «$» — so'z oxiri, umumiy soliq aniq xarajatlardan keyin (to'lov maqsadi bo'yicha tavsiya)
create or replace function zz.sug(p_dir text, p_purpose text) returns text language plpgsql as $$
begin return coalesce((select "articleId" from app.fin_bank_suggest(p_dir, p_purpose, '', '', '', null)), '-'); end $$;
select zz.chk('I7 F3: ijara / elektr «в т.ч. НДС», «QQS bilan» bilan ham — xarajat; «безналичн», «naqd pulsiz» — naqd emas; «парковка», «горкоммун» — «рко» emas; «qarzdorlik» — qarz emas; katta harfli kirill; aniq soliq, komissiya, naqd, qarz — o''z joyida; soliq qoidasi navbati 690',
  zz.sug('out', 'Оплата за аренду помещения за январь 2027, в т.ч. ндс 12%') || ',' || zz.sug('out', 'Elektr energiyasi uchun to''lov, QQS bilan')
  || ',' || zz.sug('out', 'Перевод по безналичному расчету') || ',' || zz.sug('in', 'Оплата за обучение (безналичный перевод)')
  || ',' || zz.sug('out', 'Naqd pulsiz o''tkazma: kanselyariya tovarlari') || ',' || zz.sug('out', 'Оплата за парковку')
  || ',' || zz.sug('out', 'Горкоммунхоз: вывоз мусора') || ',' || zz.sug('out', 'Elektr energiyasi uchun qarzdorlikni to''lash')
  || ',' || zz.sug('out', 'ОПЛАТА ЗА АРЕНДУ ОФИСА') || ' | '
  || zz.sug('out', 'Комиссия за РКО') || ',' || zz.sug('out', 'Qarz qaytarish') || ',' || zz.sug('out', 'Налог на имущество за 1 квартал')
  || ',' || zz.sug('out', 'Naqd pul olish uchun') || ',' || zz.sug('in', 'Взнос наличных') || ',' || zz.sug('out', 'Qarzni qaytarish') || ' | '
  || zz.q($q$select priority::text from public.fin_bank_rules where id = 'sys_out_tax'$q$),
  '^EX-10,EX-11,-,IN-01,EX-32,-,EX-13,EX-11,EX-10 \| EX-40,OP-19,OP-14,OP-01,OP-02,OP-19 \| 690$');

-- I8: versiyali tasdiq — «🔄» tavsiyani o'zgartirmasa versiya joyida; o'zgartirsa eski versiya bilan tasdiqlanmaydi
select zz.put('I8', zz.imp('U_FM', zz.f(jsonb_build_array(zz.l('2027-02-08', 'out', 4321, '', 'Sinov Bank', '', '', 'Hisob raqamiga xizmat uchun komissiya')), '2027-02-08', '2027-02-08', null, null)));
select zz.put('L_I8', zz.lid('2027-02-08', 4321));
select zz.put('I8r0', zz.rev(zz.get('L_I8'))::text), zz.put('I8st0', zz.st(zz.get('L_I8')));
select zz.put('I8a1', zz.auto('U_FM'));
select zz.put('I8r1', zz.rev(zz.get('L_I8'))::text);
select zz.put('R3', zz.js(zz.rsave('U_ACC', '{"name": "Xizmat komissiyasi (sinov)", "dir": "out", "words": "xizmat uchun komissiya", "articleId": "EX-41", "priority": 5}')) ->> 'id');
select zz.put('I8a2', zz.auto('U_FM'));
select zz.put('I8st2', zz.st(zz.get('L_I8')));
select zz.put('I8c1', zz.conf('U_FM', jsonb_build_object('items', jsonb_build_array(jsonb_build_object('id', zz.get('L_I8'), 'rev', zz.get('I8r0')::int)))));
select zz.put('I8c2', zz.conf('U_FM', jsonb_build_object('items', jsonb_build_array(jsonb_build_object('id', zz.get('L_I8'), 'rev', zz.rev(zz.get('L_I8')))))));
select zz.chk('I8 F11: «🔄» tavsiyani o''zgartirmasa versiya o''zgarmaydi; o''zgartirsa (yangi qoida) — eski versiya bilan tasdiqlash o''tkazib yuboriladi (changed), joriy versiya bilan — tasdiqlanadi',
  zz.get('I8st0') || ' | ' || (zz.get('I8r1') = zz.get('I8r0'))::text || ' | ' || zz.get('I8st2') || ' | '
  || coalesce((select (j ->> 'confirmed') || '/' || (j ->> 'skipped') || '/' || coalesce(j ->> 'changed', '-') from zz.js(zz.get('I8c1')) j), zz.get('I8c1')) || ' | '
  || coalesce((select (j ->> 'confirmed') || '/' || coalesce(j ->> 'changed', '-') from zz.js(zz.get('I8c2')) j), zz.get('I8c2')) || ' | ' || zz.st(zz.get('L_I8')),
  '^auto:EX-40:rule:- \| true \| auto:EX-41:rule:- \| 0/1/1 \| 1/0 \| done:EX-41:rule:-$');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
