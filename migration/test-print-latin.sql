-- =====================================================================
-- test-print-latin.sql — egasi, 2026-12-18: «Xujjatlar chop etilishda kirillcha yozilyabdi, barchasi lotin harflarida chop etilishi kerak».
--   (D) reliz 62 (egasi, 2026-12-21): zaxira blankalar belgisi «Q» — moliya funksiyalari xabarlarida kirillcha belgi yo'q; hisobvaraqlar
--       rejasi 006 izohi deployda (fin-seed.sql) «Q» ga o'tadi, foydalanuvchi izohi saqlanadi.
--   (A) chop etish tili: fin_org."printLang" standarti 'uz-latn'; fin_org_set har qanday printLang ('uz-cyrl', 'ru', noto'g'ri, null)
--       ni 'uz-latn' qilib saqlaydi va boshqa sozlamalarni saqlashga xalaqit bermaydi (eski keshlangan sahifa); deploy (fin-core.sql
--       qayta ishlaganda) — mavjud 'uz-cyrl' / 'ru' qatorlar va ustun standarti 'uz-latn' ga o'tadi, o'zgarishlar tarixiga yozilmaydi.
--   (B) ma'lumotnoma raqamlari: deploy (fin-cert.sql qayta ishlaganda) eski «ОМ-…» / «ИД-…» raqamlarni «OM-…» / «ID-…» ga o'giradi —
--       raqam qismi, holat, almashtirish bog'lanishi, QR kaliti va iz o'zgarmaydi; idempotent; lotin nusxasi allaqachon bor bo'lsa
--       (to'qnashuv) — tegilmaydi, deploy to'xtamaydi; qo'riqchi zanjirdan tashqarida va boshqa o'zgarishda rad etadi; yangi raqamlar
--       «OM-YYYY/NNNN» / «ID-YYYY/NNNN», hisoblagich eski raqamlardan keyin davom etadi; QR tekshiruvi va jurnal — lotin raqam.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin, migration/ papkasidan (\ir — fin-core.sql, fin-cert.sql):
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && (cd migration && psql -d sinov -X -f test-print-latin.sql)
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.payments) or exists (select 1 from public.fin_certs) then
    raise exception 'test-print-latin.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.is(p jsonb, p_uid text default 'U_ACC') returns jsonb language sql as $$ select zz.js(zz.f('fin_cert_issue', p, p_uid)) $$;
create or replace function zz.vf(p_tok text) returns jsonb language sql as $$ select zz.js(zz.as(null, format('select public.verify_cert(%L)::text', p_tok))) $$;
-- ustun standarti (ifoda matni) va ma'lumotnomalar ro'yxati (tur:seq=raqam/holat)
create or replace function zz.lang_def() returns text language sql as $$
  select pg_get_expr(d.adbin, d.adrelid) from pg_attrdef d join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
   where d.adrelid = 'public.fin_org'::regclass and a.attname = 'printLang' $$;
create or replace function zz.certs() returns text language sql as $$
  select string_agg(kind || ':' || year || '/' || seq || '=' || no || '/' || status, ',' order by kind, year, seq) from public.fin_certs $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active','[]'), ('U_ACC','a@example.org','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@example.org','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
update public.fin_org set "nameUz" = 'Sinov maktabi', stir = '000000999' where id = 'main';
insert into public.students (id, "studentId", name, grade, "classLetter") values ('d1', 'st1', 'Sinov Aziza', 5, 'A');
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt") values ('cpo', 'org', 'Sinov Zavod MChJ', '000000201', true, '2026-12-01 09:00+05');
insert into public.invoices (id, "studentId", "studentName", month, amount, status, "createdAt") values
  ('i1', 'st1', 'Sinov Aziza', '2027-02', 500000, 'partial', '2027-02-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "createdAt") values
  ('p1', 'st1', null, 'click', 600000, 'applied', 'Sinov Ota', '2027-01-03 10:00+05', '2027-01-03 10:00+05'),
  ('p4', 'st1', 'i1', 'bank', 400000, 'applied', '', '2027-02-12 09:00+05', '2027-02-12 09:00+05');
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", active, kind) values
  ('ba1', '20208000000000000001', '00001', 'Sinov bank', 'Asosiy hisob', '2027-01-01', true, 'bank');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "counterpartyId", hash, state,
                                   "articleId", "linkSrc", "linkId", "decidedAt") values
  ('bl1', 'ba1', 'imp1', '2027-02-12', 'in', 400000, '01', 'Sinov Zavod MChJ', 'cpo', md5('bl1') || md5('bl1x'), 'done', 'IN-01', 'pay', 'p4', '2027-02-13 09:00+05');
-- avvalgi relizda berilgan (kirill prefiksli) ma'lumotnomalar: ota-ona 2027 — 1-si almashtirilgan (→ 2-si), 2-si amalda; ish beruvchi
--   2027 — 1-si bekor qilingan; 2026 — to'qnashuv: «ОМ-2026/0005» va qo'lda kiritilgan (sun'iy) lotin «OM-2026/0005» (boshqa seq)
insert into public.fin_certs (id, kind, year, seq, no, subject, "dateFrom", "dateTo", total, data, fp, token, status, "replacedBy",
                              "revokedAt", "revokeReason", "issuedBy", "issuedByName", "issuedAt", "lastPrintAt", prints) values
  ('ct_old00001', 'parent',   2027, 1, 'ОМ-2027/0001', 'd9',  '2026-01-01', '2026-12-31', 100000, '{"kind":"parent"}',   md5('fp1'), md5('tk1'), 'replaced', 'ct_old00002', null, '', 'U_ACC', 'Sinov Buxgalter', '2027-01-10 10:00+05', '2027-01-10 10:00+05', 2),
  ('ct_old00002', 'parent',   2027, 2, 'ОМ-2027/0002', 'd9',  '2026-01-01', '2026-12-31', 120000, '{"kind":"parent"}',   md5('fp2'), md5('tk2'), 'active',   null, null, '', 'U_ACC', 'Sinov Buxgalter', '2027-01-11 10:00+05', '2027-01-11 10:00+05', 1),
  ('ct_old00003', 'employer', 2027, 1, 'ИД-2027/0001', 'cpz', '2026-01-01', '2026-12-31', 300000, '{"kind":"employer"}', md5('fp3'), md5('tk3'), 'revoked',  null, '2027-01-12 10:00+05', 'Sinov: bekor qilindi', 'U_ACC', 'Sinov Buxgalter', '2027-01-12 09:00+05', '2027-01-12 09:00+05', 1),
  ('ct_old00005', 'parent',   2026, 5, 'ОМ-2026/0005', 'd8',  '2025-01-01', '2025-12-31', 50000,  '{"kind":"parent"}',   md5('fp5'), md5('tk5'), 'active',   null, null, '', 'U_ACC', 'Sinov Buxgalter', '2026-02-01 10:00+05', '2026-02-01 10:00+05', 1),
  ('ct_old00006', 'parent',   2026, 6, 'OM-2026/0005', 'd7',  '2025-01-01', '2025-12-31', 60000,  '{"kind":"parent"}',   md5('fp6'), md5('tk6'), 'active',   null, null, '', 'U_ACC', 'Sinov Buxgalter', '2026-02-02 10:00+05', '2026-02-02 10:00+05', 1);
set local session_replication_role = origin;
create temp table t_keep as select id, token, fp, data, total, status, "replacedBy", prints, "issuedAt" from public.fin_certs;
select zz.clock('2027-03-20 10:00+05');

-- ---------- A) chop etish tili: standart va fin_org_set ----------
select zz.chk('A1 ustun standarti va toza bazadagi qator — uz-latn', zz.lang_def() || ' ' || (select "printLang" from public.fin_org where id = 'main'), '^''uz-latn''::text uz-latn$');
-- (bir so'rovda yozilgan qator shu so'rovning o'zida ko'rinmaydi — javob avval vaqtinchalik jadvalga, holat — keyingi so'rovda)
create temp table t_a2 as select zz.f('fin_org_set', '{"printLang":"uz-cyrl","nameUz":"Sinov maktabi MChJ","place":"Toshkent sh."}', 'U_DIR') r;
select zz.chk('A2 Direktor eski sahifadan «uz-cyrl» yuborsa — xato yo''q, «uz-latn» saqlanadi, boshqa maydonlar saqlanadi',
  (select coalesce((zz.js(r) ->> 'printLang') || ' ' || (zz.js(r) ->> 'nameUz') || ' ' || (zz.js(r) ->> 'place'), r) from t_a2)
  || ' | ' || (select "printLang" || ' ' || "nameUz" from public.fin_org where id = 'main'),
  '^uz-latn Sinov maktabi MChJ Toshkent sh\. \| uz-latn Sinov maktabi MChJ$');
create temp table t_a3 as select n, zz.f('fin_org_set', p::jsonb, 'U_DIR') r
  from (values (1, '{"printLang":"ru","stir":"000000998"}'), (2, '{"printLang":"xx"}'), (3, '{"printLang":null}'), (4, '{"printLang":7}'), (5, '{"t1":1000000}')) x(n, p);
select zz.chk('A3 «ru», noto''g''ri qiymat, null, son — xato yo''q, doim «uz-latn»; kalitsiz saqlash ham «uz-latn»; boshqa maydonlar saqlanadi',
  (select string_agg(coalesce(zz.js(r) ->> 'printLang', r), ' ' order by n) from t_a3) || ' | '
  || (select "printLang" || ' ' || stir || ' ' || trim_scale(t1) from public.fin_org where id = 'main'),
  '^uz-latn uz-latn uz-latn uz-latn uz-latn \| uz-latn 000000998 1000000$');
select zz.chk('A4 Direktordan boshqasi — rad (avvalgidek)', zz.f('fin_org_set', '{"printLang":"uz-latn"}', 'U_ACC'), '^ERR 42501');

-- ---------- B) ma'lumotnoma raqamlari ----------
select zz.chk('B1 deploydan oldin: qo''riqchi qo''lda o''girishni rad etadi (zanjirdan tashqarida)',
  zz.q($q$update public.fin_certs set no = 'OM-2027/0002' where id = 'ct_old00002' returning no$q$), '^ERR 42501 \[fin:cert_rpc_only\]');
-- deploy: zanjir bilan bir xil — iqror.migrating = '1', fin-cert.sql qayta ishlaydi (ikki marta: idempotent)
create temp table t_log0 as select count(*) n from public.change_log where tbl = 'fin_certs';
set local iqror.migrating = '1';
\set iqror_chain 1
\ir fin-cert.sql
-- (faqat sinovda: urug' qatorlari SHU tranzaksiyada yozilgani uchun o'girilgan qatorning «replacedBy» FK tekshiruvi kechiktirilgan navbatda
--   qoladi — jonli bazada qatorlar oldingi tranzaksiyalarniki, navbat bo'sh; fin-cert.sql dagi CREATE INDEX navbat bo'sh bo'lishini talab
--   qiladi — tekshiruv shu yerda bajarilib, cheklov yana kechiktirilgan holatiga qaytariladi)
set constraints public."fin_certs_replacedBy_fkey" immediate;
set constraints public."fin_certs_replacedBy_fkey" deferred;
\ir fin-cert.sql
set local iqror.migrating = '';
select zz.chk('B2 deploy: kirill prefikslar lotinga o''girildi (raqam qismi o''zgarmadi); to''qnashuvdagi qator tegilmadi; deploy to''xtamadi; tarixga yozilmadi',
  zz.certs() || ' | ' || ((select count(*) from public.change_log where tbl = 'fin_certs') - (select n from t_log0)),
  '^employer:2027/1=ID-2027/0001/revoked,parent:2026/5=ОМ-2026/0005/active,parent:2026/6=OM-2026/0005/active,parent:2027/1=OM-2027/0001/replaced,parent:2027/2=OM-2027/0002/active \| 0$');
select zz.chk('B3 QR kaliti, iz, ma''lumot, summa, holat, almashtirish bog''lanishi, nusxa soni va berilgan vaqt — o''zgarmadi',
  (select count(*) from public.fin_certs c join t_keep k using (id)
    where (c.token, c.fp, c.data, c.total, c.status, c."replacedBy", c.prints, c."issuedAt") is not distinct from (k.token, k.fp, k.data, k.total, k.status, k."replacedBy", k.prints, k."issuedAt"))::text,
  '^5$');
select zz.chk('B4 QR tekshiruvi — lotin raqam va «almashtirilgan → lotin raqam»',
  (select (v ->> 'no') || ' ' || (v ->> 'status') || '>' || (v ->> 'replacedByNo') from (select zz.vf(md5('tk1')) v) s) || ' | '
  || (select (v ->> 'no') || ' ' || (v ->> 'status') from (select zz.vf(md5('tk2')) v) s) || ' | '
  || (select (v ->> 'no') || ' ' || (v ->> 'status') from (select zz.vf(md5('tk3')) v) s),
  '^OM-2027/0001 replaced>OM-2027/0002 \| OM-2027/0002 active \| ID-2027/0001 revoked$');
select set_config('iqror.migrating', '1', true);
select zz.chk('B5 qo''riqchi: deployda ham faqat aniq prefiks almashinuvi — boshqa raqam, boshqa ustun bilan birga, teskari (lotin → kirill) — rad',
  zz.q($q$update public.fin_certs set no = 'OM-2026/0009' where id = 'ct_old00005' returning no$q$) || ' | '
  || zz.q($q$update public.fin_certs set no = 'OM-2026/0005', total = 1 where id = 'ct_old00005' returning no$q$) || ' | '
  || zz.q($q$update public.fin_certs set no = 'ОМ-2027/0002' where id = 'ct_old00002' returning no$q$) || ' | '
  || zz.q($q$delete from public.fin_certs where id = 'ct_old00005' returning no$q$),
  '^ERR 42501 \[fin:cert_rpc_only\].* \| ERR 42501 \[fin:cert_rpc_only\].* \| ERR 42501 \[fin:cert_rpc_only\].* \| ERR 42501 \[fin:cert_immutable\]');
select set_config('iqror.migrating', '', true);
-- yangi raqamlar: hisoblagich eski raqamlardan keyin davom etadi
create temp table t_np as select zz.is('{"kind":"parent","sid":"st1","year":"2027","payer":"Sinov Ota"}') v;
create temp table t_ne as select zz.is('{"kind":"employer","counterpartyId":"cpo","month":"2027-02"}') v;
select zz.chk('B6 yangi raqamlar — «OM-YYYY/NNNN» va «ID-YYYY/NNNN», hisoblagich davom etadi (ota-ona 3, ish beruvchi 2); QR — shu raqam',
  (select (v ->> 'no') || ' ' || (v ->> 'reprint') from t_np) || ' ' || (select (v ->> 'no') from t_ne) || ' | '
  || (select (zz.vf(v ->> 'token') ->> 'no') from t_np) || ' ' || (select (zz.vf(v ->> 'token') ->> 'no') from t_ne),
  '^OM-2027/0003 false ID-2027/0002 \| OM-2027/0003 ID-2027/0002$');
select zz.chk('B7 jurnal: lotin raqamlar, qidiruv lotin prefiks bo''yicha', (select string_agg(x ->> 'no', ',') from jsonb_array_elements(zz.js(zz.f('fin_cert_list', '{"year":"2027"}')) -> 'rows') x)
  || ' | ' || jsonb_array_length(zz.js(zz.f('fin_cert_list', '{"year":"2027","q":"om-2027/000"}')) -> 'rows')
  || jsonb_array_length(zz.js(zz.f('fin_cert_list', '{"year":"2027","q":"id-2027"}')) -> 'rows'),
  '^ID-2027/0002,ID-2027/0001,OM-2027/0003,OM-2027/0002,OM-2027/0001 \| 32$');
select zz.chk('B8 qayta chop etish — o''sha lotin raqam', (select (v ->> 'no') || ' ' || (v ->> 'reprint') || ' ' || (v ->> 'prints')
     from (select zz.is('{"kind":"parent","sid":"st1","year":"2027","payer":"Sinov Ota"}') v) s), '^OM-2027/0003 true 2$');

-- ---------- C) deploy: mavjud 'uz-cyrl' / 'ru' qatorlar (fin-core.sql qayta ishlaganda) ----------
--   Eski baza holati: ustun standarti 'uz-cyrl', qatorda 'uz-cyrl' (avvalgi standart) va boshqa qatorda 'ru' (sozlamada tanlangan).
set local session_replication_role = replica;
alter table public.fin_org alter column "printLang" set default 'uz-cyrl';
update public.fin_org set "printLang" = 'uz-cyrl' where id = 'main';
insert into public.fin_org (id, "printLang") values ('zz_eski', 'ru');
set local session_replication_role = origin;
create temp table t_log1 as select count(*) n from public.change_log where tbl = 'fin_org';
select zz.chk('C1 tayyorgarlik: eski holat', zz.lang_def() || ' ' || (select string_agg(id || '=' || "printLang", ',' order by id) from public.fin_org), '^''uz-cyrl''::text main=uz-cyrl,zz_eski=ru$');
set local iqror.migrating = '1';
\ir fin-core.sql
\ir fin-core.sql
set local iqror.migrating = '';
select zz.chk('C2 deploy: barcha qatorlar va ustun standarti — uz-latn (ikki marta — idempotent); boshqa maydonlar o''zgarmadi; tarixga yozilmadi',
  zz.lang_def() || ' ' || (select string_agg(id || '=' || "printLang", ',' order by id) from public.fin_org) || ' '
  || (select "nameUz" || '/' || stir from public.fin_org where id = 'main') || ' | '
  || ((select count(*) from public.change_log where tbl = 'fin_org') - (select n from t_log1)),
  '^''uz-latn''::text main=uz-latn,zz_eski=uz-latn Sinov maktabi MChJ/000000998 \| 0$');
select zz.chk('C3 yangi qator — standart uz-latn', zz.q($q$insert into public.fin_org (id) values ('zz_yangi') returning "printLang"$q$), '^uz-latn$');

-- ---------- D) reliz 62 (egasi, 2026-12-21): ekranda ham kirill qolmasin — zaxira blankalar belgisi «Q» (avval «Қ») ----------
select zz.chk('D1 moliya funksiyalari matnida (xabarlar, izohlar) kirillcha «Қ» blanka belgisi yo''q',
  (select count(*)::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('app', 'public') and (p.prosrc like '%«Қ»%' or p.prosrc ~ 'Қ-[0-9]')), '^0$');
select zz.chk('D2 xabarlar — «Q» blankalari: kunni yopish, kunni tekshirish, kassani to''xtatish, davrni qulflash',
  (select string_agg(n.nspname || '.' || p.proname, ',' order by n.nspname, p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname, p.proname) in (('public', 'kassa_day_close'), ('public', 'kassa_day_verify'), ('app', 'kassa_golive_guard'), ('app', 'fin_lock_ready'))
      and p.prosrc like '%«Q» blankalari%'), '^app.fin_lock_ready,app.kassa_golive_guard,public.kassa_day_close,public.kassa_day_verify$');
select zz.chk('D3 hisobvaraqlar rejasi 006 — toza zanjirda «Q»', (select note from public.gl_accounts where code = '006'), '^«Q» va kvitansiya daftarlari$');
--   Eski baza: seed izohi «Қ» bilan (61-reliz va undan oldingi). fin-seed.sql qayta ishlaganda (deploy) — «Q»; foydalanuvchi o'zgartirgan
--   izohi — tegilmaydi; ikki marta — idempotent.
update public.gl_accounts set note = '«Қ» va kvitansiya daftarlari' where code = '006';
set local iqror.migrating = '1';
\ir fin-seed.sql
\ir fin-seed.sql
set local iqror.migrating = '';
select zz.chk('D4 deploy: eski seed izohi «Q» ga o''tdi (ikki marta — idempotent); hisobvaraqlar soni o''zgarmadi',
  (select note from public.gl_accounts where code = '006') || ' | ' || (select count(*) from public.gl_accounts), '^«Q» va kvitansiya daftarlari \| 92$');
update public.gl_accounts set note = 'Sinov izohi (foydalanuvchi)' where code = '006';
set local iqror.migrating = '1';
\ir fin-seed.sql
set local iqror.migrating = '';
select zz.chk('D5 deploy: foydalanuvchi yozgan izoh saqlanadi', (select note from public.gl_accounts where code = '006'), '^Sinov izohi \(foydalanuvchi\)$');

-- ---------- natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' (fails=' || count(*) filter (where not ok) || ')' from zz.res;
rollback;
