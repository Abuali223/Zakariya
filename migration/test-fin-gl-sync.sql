-- =====================================================================
-- test-fin-gl-sync.sql — moliya ish rejasi 4-bosqichi, F4.3 (fin-gl-sync.sql) sinovi: sverka-provodkachi sintetik modelda.
--   (A) birinchi ishga tushirish: faktura hisoblash (yalpi, chegirma tarkibi, bemor kuni, oldindan to'langan 6310), boshlanishdan
--       oldingi faktura bekor qilinishi, Click / Uzum / terminal tushumi (taqsimot, avansdan qo'llangan qism, bo'lingan to'lov,
--       aniqlanmagan — 6390), provayder qaytarishi, pulsiz avans qo'llash, bank qatorlari (to'lovga / xarajat hujjatiga / karta chekiga
--       bog'langan, kanal hisob-kitobi, o'z hisoblari orasida, odatiy, bog'lanmagan o'quv to'lovi, KO-1 ga bog'langan), karta cheki va
--       orderisiz naqd xarajat; muammolar ro'yxati;
--   (B) qabul mezoni: ikkinchi ishga tushirish — 0 o'zgarish; sinov ishga tushirishi hech narsa yozmaydi;
--   (C) versiyalash: ochiq davrda o'zgarish — storno + v2; qulflangan oyda — bugungi teskari yozuv + joriy davrda v2 (keyin 0 o'zgarish);
--       bekor qilingan faktura — storno; hal bo'lgan muammo yopiladi;
--   (D) huquqlar, holat, tungi ishga tushirish, balans.
--   (E) audit 2026-12-15: qaytarib berilgan aniqlanmagan to'lov tushumi qoladi (GL-2); bo'lingan to'lov bolalarining kelgusi oy
--       fakturasiga taqsimoti hisoblashda 6310 dan yopiladi (GL-3).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-sync.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-sync.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
-- yozuv qisqachasi: tur kun | qator;qator … (qator: hisob D/K summa statiya {tahlil})
create or replace function zz.ent(p_id text) returns text language sql as $$
  select coalesce((select e.kind || ' ' || e.day || ' | ' || string_agg(
            l.account || case when l.debit <> 0 then 'D' || trim_scale(l.debit) else 'K' || trim_scale(l.credit) end
            || coalesce(':' || l."articleId", '')
            || coalesce('{' || (select string_agg(k || '=' || (l.analytics ->> k), ',' order by k) from jsonb_object_keys(l.analytics) k) || '}', ''),
            ';' order by l."lineNo")
     from public.gl_entries e join public.gl_lines l on l."entryId" = e.id where e.id = p_id group by e.id), '-') $$;
create or replace function zz.src(p_type text, p_id text, p_kind text default 'post', p_ver int default 1) returns text language sql as $$
  select e.id from public.gl_entries e where e."sourceType" = p_type and e."sourceId" = p_id and e."sourceKind" = p_kind and e."sourceVer" = p_ver $$;
-- sverka natijasi qisqachasi: yozildi/storno/o'zgarmagan/kechikkan/xato
create or replace function zz.run(p_dry boolean default false) returns text language plpgsql as $$
declare v jsonb;
begin
  v := app.fin_gl_sync('test', 'U_ACC', p_dry);
  return (v ->> 'posted') || '/' || (v ->> 'reversed') || '/' || (v ->> 'unchanged') || '/' || (v ->> 'late') || '/' || (v ->> 'failed');
end $$;
create or replace function zz.probs() returns text language sql as $$
  select coalesce(string_agg(kind || ':' || coalesce("sourceId", ''), ',' order by kind, "sourceId"), '-')
    from public.gl_sync_problems where "resolvedAt" is null $$;
-- ma'lumotni to'g'ridan-to'g'ri o'zgartirish (triggerlarsiz — manba jadvalidagi holatni taqlid qiladi)
create or replace function zz.raw(p_q text) returns text language plpgsql as $$
declare r text;
begin
  set local session_replication_role = replica;
  execute p_q into r;
  set local session_replication_role = origin;
  return coalesce(r, '<null>');
end $$;
create or replace function zz.h(p text) returns text language sql as $$ select md5(p) || md5(p || 'x') $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;


-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt") values
  ('cp1', 'supplier', 'Sinov Ta''minotchi', '000000101', true, '2026-12-01 09:00+05');
-- fakturalar
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('i1', 'st1', 'Sinov Bir', '2027-01', 850000, 650000, 'partial', '2027-01-01', 1000000, '{"siblings":100000,"sick":50000}', 150000, '2027-01-01 08:00+05'),
  ('i2', 'st2', 'Sinov Ikki', '2027-02', 500000, 200000, 'partial', '2027-02-05', 500000, '{}', 0, '2027-01-20 08:00+05'),
  ('i3', 'st3', 'Sinov Uch', '2027-03', 400000, 0, 'pending', '2027-03-01', 400000, '{}', 0, '2027-02-01 08:00+05'),
  ('i4', 'st1', 'Sinov Bir', '2026-12', 300000, 0, 'canceled', '2026-12-01', 300000, '{}', 0, '2026-12-01 08:00+05'),
  ('i5', 'st2', 'Sinov Ikki', '2027-01', 500000, 0, 'canceled', '2027-01-01', 500000, '{}', 0, '2027-01-01 08:00+05'),
  ('i6', 'st3', 'Sinov Uch', '2027-01', 450000, 450000, 'paid', '2027-01-10', null, null, 50000, '2027-01-10 08:00+05');
insert into public.change_log (at, tbl, row_id, op, changes) values
  ('2027-01-10 15:00+05', 'invoices', 'i4', 'UPDATE', '{"status":["pending","canceled"]}');
-- to'lovlar
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p1', 'st1', 'i1', 'click', 600000, 'applied', 'Sinov To''lovchi', '2027-01-03 10:00+05', null, '2027-01-03 10:00+05'),
  ('p2', 'st2', 'i2', 'uzum', 200000, 'confirmed', '', '2027-01-20 11:00+05', null, '2027-01-20 11:00+05'),
  ('p3', null, null, 'terminal', 300000, 'split', '', '2027-01-15 12:00+05', null, '2027-01-15 12:00+05'),
  ('p3:s:st1', 'st1', null, 'terminal', 150000, 'applied', '', '2027-01-15 12:00+05', null, '2027-01-16 09:00+05'),
  ('p3:s:st3', 'st3', null, 'terminal', 150000, 'applied', '', '2027-01-15 12:00+05', null, '2027-01-16 09:00+05'),
  ('p4', null, null, 'click', 100000, 'unmatched', '', '2027-01-05 13:00+05', null, '2027-01-05 13:00+05'),
  ('p5', 'st3', 'i6', 'payme', 80000, 'reversed', '', '2027-01-07 14:00+05', '2027-02-01 10:00+05', '2027-01-07 14:00+05'),
  ('p6', 'st3', 'i3', 'click', 400000, 'pending', '', null, null, '2027-02-09 10:00+05'),
  ('p7', 'st3', 'i6', 'bank', 400000, 'applied', '', '2027-01-12 09:00+05', null, '2027-01-12 09:00+05'),
  ('p8', 'st2', null, 'bank', 30000, 'applied', '', '2027-01-13 09:00+05', null, '2027-01-13 09:00+05'),
  ('p9', 'st1', null, 'reattr', 50000, 'applied', '', '2027-01-14 09:00+05', null, '2027-01-14 09:00+05'),
  ('p10', 'st1', null, 'click', 70000, 'applied', '', '2026-12-30 09:00+05', null, '2026-12-30 09:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('a1', 'p1', null, 'st1', 'i1', '2027-01', 600000, 50000, '4010', 'click', 'exact'),
  ('a2', 'p2', null, 'st2', 'i2', '2027-02', 200000, 0, '6310', 'uzum', 'exact'),
  ('a3', 'p3:s:st1', null, 'st1', 'i1', '2027-01', 150000, 0, '4010', 'pos', 'exact'),
  ('a4', 'p3:s:st3', null, 'st3', null, null, 150000, 0, '6310', 'pos', 'exact'),
  ('a5', 'p5', null, 'st3', 'i6', '2027-01', 80000, 0, '4010', 'payme', 'exact'),
  ('a7', 'p7', null, 'st3', 'i6', '2027-01', 400000, 0, '4010', null, 'exact'),
  ('a10', 'p10', null, 'st1', null, null, 70000, 0, '6310', 'click', 'exact');
insert into public.credit_ledger (id, "studentId", "studentName", delta, "balanceAfter", reason, provider, at) values
  ('c1', 'st1', 'Sinov Bir', -70000, 0, 'applied', 'credit', '2027-01-18 09:00+05'),
  ('c2', 'st1', 'Sinov Bir', -50000, 0, 'applied', 'click', '2027-01-03 10:00+05'),
  ('c3', 'st3', 'Sinov Uch', 150000, 150000, 'overpay', 'terminal', '2027-01-16 09:00+05');
-- bank: hisob raqam, karta, ikkinchi hisob
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", active, kind, holder) values
  ('ba1', '20208000000000000001', '00001', 'Sinov bank', 'Asosiy hisob', '2027-01-01', true, 'bank', null),
  ('ba2', '22618000000000000002', '00001', 'Sinov bank', 'Korporativ karta', '2027-01-01', true, 'card', 'staff:s1'),
  ('ba3', '20208000000000000003', '00002', 'Sinov bank 2', 'Ikkinchi hisob', '2027-01-01', true, 'bank', null);
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "partyAccount", "counterpartyId", hash, state,
                                   "articleId", "linkSrc", "linkId", "decidedAt") values
  ('bl1', 'ba1', 'imp1', '2027-01-12', 'in', 400000, '01', 'Sinov Ota', '', null, zz.h('bl1'), 'done', 'IN-01', 'pay', 'p7', '2027-01-13 09:00+05'),
  ('bl2', 'ba1', 'imp1', '2027-01-14', 'out', 250000, '02', 'Sinov Ta''minotchi', '', 'cp1', zz.h('bl2'), 'done', 'EX-32', 'exp', 'e1', '2027-01-15 09:00+05'),
  ('bl3', 'ba1', 'imp1', '2027-01-16', 'in', 980000, '03', 'Sinov Click', '', null, zz.h('bl3'), 'done', 'OP-03', null, null, '2027-01-17 09:00+05'),
  ('bl4', 'ba1', 'imp1', '2027-01-17', 'out', 500000, '04', 'Karta to''ldirish', '22618000000000000002', null, zz.h('bl4'), 'done', 'OP-04', null, null, '2027-01-18 09:00+05'),
  ('bl5', 'ba2', 'imp2', '2027-01-17', 'in', 500000, '05', 'Karta to''ldirish', '20208000000000000001', null, zz.h('bl5'), 'done', 'OP-04', null, null, '2027-01-18 09:00+05'),
  ('bl6', 'ba1', 'imp1', '2027-01-19', 'in', 120000, '06', 'Noma''lum ota', '', null, zz.h('bl6'), 'done', 'IN-01', null, null, '2027-01-20 09:00+05'),
  ('bl7', 'ba1', 'imp1', '2027-01-20', 'out', 90000, '07', 'Sinov Ta''minotchi', '', 'cp1', zz.h('bl7'), 'done', 'EX-32', null, null, '2027-01-21 09:00+05'),
  ('bl8', 'ba2', 'imp2', '2027-01-21', 'out', 60000, '08', 'Do''kon', '', null, zz.h('bl8'), 'done', 'OP-06', 'exp', 'e2', '2027-01-22 09:00+05'),
  ('bl9', 'ba1', 'imp1', '2027-01-22', 'out', 30000, '09', 'Kassaga', '', null, zz.h('bl9'), 'done', 'OP-01', 'ko1', 'kx', '2027-01-23 09:00+05'),
  ('bl10', 'ba1', 'imp1', '2027-01-23', 'out', 70000, '10', 'Tasniflanmagan', '', null, zz.h('bl10'), 'open', null, null, null, null),
  ('bl11', 'ba1', 'imp1', '2027-01-24', 'in', 50000, '11', 'Sinov Uzum', '', null, zz.h('bl11'), 'done', 'OP-03', null, null, '2027-01-25 09:00+05'),
  ('bl12', 'ba1', 'imp1', '2027-01-25', 'out', 40000, '12', 'Hisobsiz statiya', '', null, zz.h('bl12'), 'done', 'EX-06', null, null, '2027-01-26 09:00+05'),
  ('bl13', 'ba1', 'imp1', '2027-01-26', 'out', 200000, '13', 'O''z hisobimga', '20208000000000000003', null, zz.h('bl13'), 'done', 'OP-04', null, null, '2027-01-27 09:00+05'),
  ('bl14', 'ba3', 'imp3', '2027-01-26', 'in', 200000, '14', 'O''z hisobimdan', '20208000000000000001', null, zz.h('bl14'), 'done', 'OP-04', null, null, '2027-01-27 09:00+05');
insert into public.fin_ch_settlements (id, "lineId", channel, net, gross, fee, "feeMode", src, note) values
  ('s1', 'bl3', 'click', 980000, 1000000, 20000, 'net', 'auto', '');
-- xarajat hujjatlari: bank (bog'langan / bog'lanmagan), karta cheki, orderisiz naqd, bekor
insert into public.fin_exp_docs (id, origin, method, date, "counterpartyId", "partyName", "docNo", amount, lines, status, "clientRef", "createdAt", "voidReason", "voidedAt") values
  ('e1', 'form', 'bank', '2027-01-14', 'cp1', 'Sinov Ta''minotchi', '0-21', 250000, '[{"lineNo":1,"articleId":"EX-32","amount":250000}]', 'posted', 'r-e1', '2027-01-14 09:00+05', null, null),
  ('e2', 'form', 'card', '2027-01-21', 'cp1', 'Do''kon', '0-22', 60000, '[{"lineNo":1,"articleId":"EX-32","amount":60000}]', 'posted', 'r-e2', '2027-01-21 09:00+05', null, null),
  ('e3', 'form', 'cash', '2027-01-24', 'cp1', 'Sinov Ta''minotchi', '0-23', 15000, '[{"lineNo":1,"articleId":"EX-32","amount":15000}]', 'posted', 'r-e3', '2027-01-24 09:00+05', null, null),
  ('e4', 'form', 'bank', '2027-01-27', 'cp1', 'Sinov Ta''minotchi', '0-24', 33000, '[{"lineNo":1,"articleId":"EX-32","amount":33000}]', 'posted', 'r-e4', '2027-01-27 09:00+05', null, null),
  ('e5', 'form', 'cash', '2027-01-28', 'cp1', 'Sinov Ta''minotchi', '0-25', 11000, '[{"lineNo":1,"articleId":"EX-32","amount":11000}]', 'void', 'r-e5', '2027-01-28 09:00+05', 'Xato', '2027-01-28 10:00+05');
insert into public.expenses (id, date, month, category, amount, note, kind) values
  ('x1', '2027-01-26', '2027-01', 'Boshqa', 12000, 'Eski yo''l', ''),
  ('payroll__2027-01', '2027-01-31', '2027-01', 'Maosh', 5000000, '', 'accrual');
set local session_replication_role = origin;
-- F4.5: oy qulfi endi oy yopilganini talab qiladi (app.fin_gl_close_ready — test-fin-gl-close.sql da tekshiriladi). Bu sinov F4.1 qulf
--   qoidalarini tekshiradi, shuning uchun tayyorlik shu tranzaksiya ichida «tayyor» deb almashtiriladi (oxirida ROLLBACK).
create or replace function app.fin_gl_close_ready(p_m text) returns jsonb language sql as $$ select '{"ready": true, "reasons": []}'::jsonb $$;
select zz.clock('2027-02-10 12:00+05');

-- ===================== (A) birinchi ishga tushirish =====================
select zz.chk('A1 birinchi sverka: 21 yozuv, xatosiz', zz.run(), '^21/0/0/0/0$');
select zz.chk('A2 faktura: yalpi 4010/9030, aka-uka chegirmasi 9050 (T), bemor kuni — 9030 storno; birinchi hisoblangan kun',
  zz.ent(zz.src('invoice', 'i1', 'accr')),
  '^auto 2027-01-01 \| 4010D1000000\{INV=i1,M=2027-01,S=st1\};4010K150000\{INV=i1,M=2027-01,S=st1\};9030D50000:IN-01\{INV=i1,M=2027-01,S=st1,T=sick\};9030K1000000:IN-01\{INV=i1,M=2027-01,S=st1\};9050D100000:IN-05\{INV=i1,M=2027-01,S=st1,T=siblings\}$');
select zz.chk('A3 kelgusi oy fakturasi: oldindan to''langan pul (taqsimotda 6310) — Dt 6310 Kt 4010, billedFrom kuni',
  zz.ent(zz.src('invoice', 'i2', 'accr')),
  '^auto 2027-02-05 \| 4010D500000\{INV=i2,M=2027-02,S=st2\};4010K200000\{INV=i2,M=2027-02,S=st2\};6310D200000\{INV=i2,M=2027-02,S=st2,T=prepaid\};9030K500000:IN-01\{INV=i2,M=2027-02,S=st2\}$');
select zz.chk('A4 kelgusi oy fakturasi (mart) va boshlanishdan keyin bekor qilingan yanvar fakturasi — yozuvsiz',
  coalesce(zz.src('invoice', 'i3', 'accr'), '-') || '/' || coalesce(zz.src('invoice', 'i5', 'accr'), '-'), '^-/-$');
select zz.chk('A5 boshlanishdan oldingi faktura 10.01 da bekor qilindi — teskari yozuv',
  zz.ent(zz.src('invoice', 'i4', 'cancel')), '^auto 2027-01-10 \| 4010K300000\{INV=i4,M=2026-12,S=st1\};9030D300000:IN-01\{INV=i4,M=2026-12,S=st1\}$');
select zz.chk('A6 chegirma tarkibisiz eski faktura — summa bo''yicha + muammo',
  zz.ent(zz.src('invoice', 'i6', 'accr')), '^auto 2027-01-10 \| 4010D450000\{INV=i6,M=2027-01,S=st3\};9030K450000:IN-01\{INV=i6,M=2027-01,S=st3\}$');
select zz.chk('A7 Click tushumi: 5710 [CH], taqsimot bo''yicha 4010; avansdan qo''llangan qism Dt 6310 Kt 4010',
  zz.ent(zz.src('payment', 'p1', 'recv')),
  '^auto 2027-01-03 \| 4010K600000\{INV=i1,M=2027-01,PAY=p1,S=st1\};4010K50000\{INV=i1,M=2027-01,S=st1\};5710D600000:IN-01\{CH=click,PAY=p1\};6310D50000\{INV=i1,S=st1,T=credit_applied\}$');
select zz.chk('A8 Uzum: kelgusi oy fakturasiga — Kt 6310',
  zz.ent(zz.src('payment', 'p2', 'recv')), '^auto 2027-01-20 \| 5710D200000:IN-01\{CH=uzum,PAY=p2\};6310K200000\{INV=i2,M=2027-02,PAY=p2,S=st2\}$');
select zz.chk('A9 bo''lingan terminal to''lovi — bolalarining taqsimoti (o''quvchi bo''yicha), bolalar alohida yozilmaydi',
  zz.ent(zz.src('payment', 'p3', 'recv')) || ' / ' || coalesce(zz.src('payment', 'p3:s:st1', 'recv'), '-'),
  '^auto 2027-01-15 \| 4010K150000\{INV=i1,M=2027-01,PAY=p3,S=st1\};5710D300000:IN-01\{CH=pos,PAY=p3\};6310K150000\{PAY=p3,S=st3\} / -$');
select zz.chk('A10 aniqlanmagan Click — Kt 6390 (OP-16)',
  zz.ent(zz.src('payment', 'p4', 'recv')), '^auto 2027-01-05 \| 5710D100000:OP-16\{CH=click,PAY=p4\};6390K100000\{PAY=p4\}$');
select zz.chk('A11 provayder qaytargan Payme: tushgan kuni tushum, qaytarilgan kuni teskari',
  zz.ent(zz.src('payment', 'p5', 'recv')) || ' / ' || zz.ent(zz.src('payment', 'p5', 'rev')),
  '^auto 2027-01-07 \| 4010K80000\{INV=i6,M=2027-01,PAY=p5,S=st3\};5710D80000:IN-01\{CH=payme,PAY=p5\} / auto 2027-02-01 \| 4010D80000\{INV=i6,M=2027-01,PAY=p5,S=st3\};5710K80000:IN-01\{CH=payme,PAY=p5\}$');
select zz.chk('A12 yozilmaydi: kutilayotgan, bank provayderi (bank qatoridan), reattr, boshlanishdan oldingi',
  (select count(*)::text from public.gl_entries where "sourceType" = 'payment' and "sourceId" in ('p6', 'p7', 'p8', 'p9', 'p10')), '^0$');
select zz.chk('A13 pulsiz avans qo''llash — Dt 6310 Kt 4010; kanal bilan birga qo''llangan avans — alohida emas',
  zz.ent(zz.src('credit', 'c1', 'apply')) || ' / ' || coalesce(zz.src('credit', 'c2', 'apply'), '-'),
  '^auto 2027-01-18 \| 4010K70000\{S=st1\};6310D70000\{S=st1,T=credit_applied\} / -$');
select zz.chk('A14 bank orqali to''lov (bog''langan) — Dt 5110 [B] Kt taqsimot',
  zz.ent(zz.src('bank_line', 'bl1')), '^auto 2027-01-12 \| 4010K400000\{INV=i6,M=2027-01,PAY=p7,S=st3\};5110D400000:IN-01\{B=ba1,PAY=p7\}$');
select zz.chk('A15 xarajat hujjatiga bog''langan bank o''tkazmasi — hujjat qatorlari (C)',
  zz.ent(zz.src('bank_line', 'bl2')), '^auto 2027-01-14 \| 5110K250000:EX-32\{B=ba1\};9420D250000:EX-32\{C=cp1\}$');
select zz.chk('A16 kanal hisob-kitobi: Dt 5110 sof + Dt 9430 komissiya Kt 5710 yalpi',
  zz.ent(zz.src('bank_line', 'bl3')), '^auto 2027-01-16 \| 5110D980000:OP-03\{B=ba1\};5710K1000000:OP-03\{CH=click\};9430D20000:EX-41\{CH=click\}$');
select zz.chk('A17 hisobdan kartaga o''tkazma — bank tomonidan bir marta (karta qatori yozilmaydi)',
  zz.ent(zz.src('bank_line', 'bl4')) || ' / ' || coalesce(zz.src('bank_line', 'bl5'), '-'),
  '^auto 2027-01-17 \| 5110K500000:OP-04\{B=ba1\};5530D500000:OP-04\{B=ba2\} / -$');
select zz.chk('A18 ikki bank hisobi orasida — chiqim tomonidan bir marta',
  zz.ent(zz.src('bank_line', 'bl13')) || ' / ' || coalesce(zz.src('bank_line', 'bl14'), '-'),
  '^auto 2027-01-26 \| 5110D200000:OP-04\{B=ba3\};5110K200000:OP-04\{B=ba1\} / -$');
select zz.chk('A19 bog''lanmagan bank o''quv to''lovi — 6390 (OP-16) + muammo',
  zz.ent(zz.src('bank_line', 'bl6')), '^auto 2027-01-19 \| 5110D120000:OP-16\{B=ba1\};6390K120000:OP-16$');
select zz.chk('A20 odatiy bank chiqimi — statiya hisobvarag''i (C)',
  zz.ent(zz.src('bank_line', 'bl7')), '^auto 2027-01-20 \| 5110K90000:EX-32\{B=ba1\};9420D90000:EX-32\{C=cp1\}$');
select zz.chk('A21 karta sarfi chekka bog''langan — Dt 4230 [E] Kt 5530; chek — Dt xarajat Kt 4230 [E]',
  zz.ent(zz.src('bank_line', 'bl8')) || ' / ' || zz.ent(zz.src('exp_doc', 'e2')),
  '^auto 2027-01-21 \| 4230D60000:OP-06\{E=staff:s1\};5530K60000:OP-06\{B=ba2\} / auto 2027-01-21 \| 4230K60000\{E=staff:s1\};9420D60000:EX-32\{C=cp1\}$');
select zz.chk('A22 orderisiz naqd xarajat — Kt 5010',
  zz.ent(zz.src('exp_doc', 'e3')), '^auto 2027-01-24 \| 5010K15000:EX-32;9420D15000:EX-32\{C=cp1\}$');
select zz.chk('A23 yozilmaydi: KO-1 ga bog''langan, tasdiqlanmagan, hisob-kitobsiz OP-03, hisobsiz statiya; bank hujjati; bekor hujjat',
  (select count(*)::text from public.gl_entries where ("sourceType" = 'bank_line' and "sourceId" in ('bl9', 'bl10', 'bl11', 'bl12'))
                                                    or ("sourceType" = 'exp_doc' and "sourceId" in ('e1', 'e4', 'e5'))), '^0$');
select zz.chk('A24 muammolar ro''yxati',
  zz.probs(),
  '^art_no_account:bl12,bank_exp_unlinked:e4,bank_pay_unlinked:p8,bank_settle_missing:bl11,bank_tuition_unlinked:bl6,bank_unconfirmed:bl10,exp_legacy:x1,inv_no_parts:i6,pay_unmatched_30:p4$');
select zz.chk('A25 maosh hisoblanishi (payroll__) — F4.7 gacha yozilmaydi va muammo emas',
  (select count(*)::text from public.gl_entries where basis ilike '%maosh%') || '/' || (select count(*)::text from public.gl_sync_problems where "sourceId" like 'payroll%'), '^0/0$');

-- ===================== (B) qabul mezoni =====================
select zz.chk('B1 ikkinchi ishga tushirish — 0 o''zgarish', zz.run(), '^0/0/21/0/0$');
select zz.chk('B2 muammolar o''zgarmadi (birinchi ko''rilgan vaqt saqlanadi)',
  (select count(*)::text from public.gl_sync_problems where "resolvedAt" is null) || '/' || (select count(distinct "firstSeen")::text from public.gl_sync_problems), '^9/1$');
-- aniqlanmagan to'lov biriktirildi (ochiq yanvar): taqsimot st3 → i6 emas, avans
set local session_replication_role = replica;
update public.payments set status = 'applied', "studentId" = 'st3' where id = 'p4';
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('a4b', 'p4', null, 'st3', null, null, 100000, 0, '6310', 'click', 'exact');
set local session_replication_role = origin;
select zz.chk('B3 sinov ishga tushirishi: o''zgarishni ko''rsatadi, lekin hech narsa yozmaydi',
  zz.run(true) || ' ' || zz.q('select count(*) from public.gl_entries') || ' ' || zz.q('select count(*) from public.gl_sync_runs where dry'), '^1/1/20/0/0 21 1$');

-- ===================== (C) versiyalash =====================
select zz.chk('C1 ochiq davrda o''zgarish: o''sha kunga storno + v2; muammo hal bo''ldi',
  zz.run() || ' ' || zz.ent(zz.src('payment', 'p4', 'recv_x', 1)) || ' / ' || zz.ent(zz.src('payment', 'p4', 'recv', 2))
  || ' ' || zz.q($x$select ("resolvedAt" is not null)::text from public.gl_sync_problems where kind = 'pay_unmatched_30'$x$),
  '^1/1/20/0/0 storno 2027-01-05 \| 5710D-100000:OP-16\{CH=click,PAY=p4\};6390K-100000\{PAY=p4\} / auto 2027-01-05 \| 5710D100000:IN-01\{CH=click,PAY=p4\};6310K100000\{PAY=p4,S=st3\} true$');
select zz.chk('C2 yanvar qulflandi (Direktor)',
  zz.as('U_DIR', $x$select (public.fin_gl_period_lock('2027-01', true, 'Sinov'))->>'ok'$x$), '^true$');
-- yanvar fakturasi qayta narxlandi (tavsiya chegirmasi qo'shildi) va bank chiqimi statiyasi o'zgardi — yanvar qulflangan
set local session_replication_role = replica;
update public.invoices set amount = 830000, "discountParts" = '{"siblings":100000,"sick":50000,"referral":20000}' where id = 'i1';
update public.fin_bank_lines set "articleId" = 'EX-49' where id = 'bl7';
set local session_replication_role = origin;
select zz.chk('C3 qulflangan oyda o''zgarish: bugungi teskari yozuv + joriy davrda v2 (kechikkan)',
  zz.run() || ' ' || zz.ent(zz.src('invoice', 'i1', 'accr_x', 1)) || ' / ' || zz.ent(zz.src('invoice', 'i1', 'accr', 2)),
  '^2/2/19/2/0 reverse 2027-02-10 \| 4010K1000000\{INV=i1,M=2027-01,S=st1\};4010D150000\{INV=i1,M=2027-01,S=st1\};9030K50000:IN-01\{INV=i1,M=2027-01,S=st1,T=sick\};9030D1000000:IN-01\{INV=i1,M=2027-01,S=st1\};9050K100000:IN-05\{INV=i1,M=2027-01,S=st1,T=siblings\} / auto 2027-02-10 \| 4010D1000000\{INV=i1,M=2027-01,S=st1\};4010K170000\{INV=i1,M=2027-01,S=st1\};9030D50000:IN-01\{INV=i1,M=2027-01,S=st1,T=sick\};9030K1000000:IN-01\{INV=i1,M=2027-01,S=st1\};9050D20000:IN-05\{INV=i1,M=2027-01,S=st1,T=referral\};9050D100000:IN-05\{INV=i1,M=2027-01,S=st1,T=siblings\}$');
select zz.chk('C4 kechikkan yozuv asosida asl sana; bank qatori ham v2',
  (select basis from public.gl_entries where id = zz.src('invoice', 'i1', 'accr', 2)) || ' | ' || zz.ent(zz.src('bank_line', 'bl7', 'post', 2)),
  'asl sana 01\.01\.2027 — yopilgan davr, joriy davrda\] \(v2\) \| auto 2027-02-10 \| 5110K90000:EX-49\{B=ba1\};9430D90000:EX-49\{C=cp1\}$');
select zz.chk('C5 qulflangan sanadagi kechikkan yozuvlar keyingi ishga tushirishda o''zgarish emas', zz.run(), '^0/0/21/0/0$');
-- fevral fakturasi bekor qilindi (ochiq oy)
do $x$ begin perform zz.raw($q$update public.invoices set status = 'canceled' where id = 'i2' returning id$q$); end $x$;
select zz.chk('C6 bekor qilingan faktura — o''sha kunga storno, yangi versiya yo''q',
  zz.run() || ' ' || zz.ent(zz.src('invoice', 'i2', 'accr_x', 1)) || ' ' || coalesce(zz.src('invoice', 'i2', 'accr', 2), '-'),
  '^0/1/20/0/0 storno 2027-02-05 \| 4010D-500000.*9030K-500000:IN-01\{INV=i2,M=2027-02,S=st2\} -$');
select zz.chk('C7 qayta tiklangan faktura — v2 (o''sha kun)',
  (select zz.raw($x$update public.invoices set status = 'partial' where id = 'i2' returning id$x$)) || ' ' || zz.run()
  || ' ' || (zz.ent(zz.src('invoice', 'i2', 'accr', 2)) ~ '^auto 2027-02-05')::text, '^i2 1/0/20/0/0 true$');
select zz.chk('C8 muammo qayta hal bo''lsa — yopiladi (bank qatori tasdiqlandi)',
  zz.raw($x$update public.fin_bank_lines set state = 'done', "articleId" = 'EX-32', "decidedAt" = now() where id = 'bl10' returning id$x$)
  || ' ' || zz.run() || ' ' || zz.q($x$select ("resolvedAt" is not null)::text from public.gl_sync_problems where kind = 'bank_unconfirmed'$x$),
  '^bl10 1/0/21/1/0 true$');

-- ===================== (D) huquqlar, holat, tungi, balans =====================
select zz.chk('D1 qo''lda sverka: buxgalter — bor, kassir — yo''q, anon — yo''q',
  (zz.js(zz.as('U_ACC', $x$select public.fin_gl_sync_run('{"dryRun":true}')::text$x$)) ->> 'dry') || ' | ' || zz.as('U_KAS', 'select public.fin_gl_sync_run()::text')
  || ' | ' || zz.as(null, 'select public.fin_gl_sync_run()::text'),
  '^true \| ERR 42501 \[fin:gl_rights\].* \| ERR 42501 .*permission denied');
select zz.chk('D2 holat: buxgalter ko''radi (ishga tushirishlar, ochiq muammolar, manba bo''yicha soni); kassir — yo''q',
  (select (j -> 'runs' -> 0 ->> 'trigger') || '/' || jsonb_array_length(j -> 'problems') || '/' || (j -> 'entries' ->> 'invoice')
     from (select zz.js(zz.as('U_ACC', 'select public.fin_gl_sync_state()::text')) j) x)
  || ' | ' || zz.as('U_KAS', 'select public.fin_gl_sync_state()::text'), '^manual/7/8 \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('D3 ichki funksiyalar yopiq',
  zz.as('U_DIR', $x$select app.fin_gl_sync('manual', null, false)::text$x$) || ' | ' || zz.as('U_DIR', 'select app.fin_gl_sync_night()'),
  '^ERR 42501 .*permission denied.* \| ERR 42501 .*permission denied');
select zz.chk('D4 sverka jadvallari: kassir ko''rmaydi, buxgalter ko''radi',
  zz.as('U_KAS', 'select count(*)::text from public.gl_sync_problems') || '/' || zz.as('U_ACC', 'select (count(*) > 0)::text from public.gl_sync_problems'), '^0/true$');
select zz.chk('D5 tungi sverka — bir qator natija, o''zgarishsiz',
  app.fin_gl_sync_night(), '^yozildi 0, storno 0, o''zgarmagan 22, kechikkan 0, xato 0; muammolar: xato 0, ogohlantirish [0-9]+$');
select zz.chk('D6 hamma yozuv balansli',
  (select count(*) filter (where s <> 0)::text from (select sum(l.debit - l.credit) s from public.gl_lines l join public.gl_accounts a on a.code = l.account
                                                     where a.kind <> 'BT' group by l."entryId") x), '^0$');
select zz.chk('D7 storno qilingan versiyalar qoldig''i nol (p4 v1, i1 v1, i2 v1)',
  (select count(*)::text from (select l.account, sum(l.debit - l.credit) s from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
                                where e.id in (zz.src('payment', 'p4', 'recv', 1), zz.src('payment', 'p4', 'recv_x', 1), zz.src('invoice', 'i1', 'accr', 1),
                                               zz.src('invoice', 'i1', 'accr_x', 1), zz.src('invoice', 'i2', 'accr', 1), zz.src('invoice', 'i2', 'accr_x', 1))
                                group by 1 having sum(l.debit - l.credit) <> 0) x), '^0$');
-- audit 2026-12-17 (R6-1): i1 ning v1 i yanvar qulflanganda fevralda teskari yozilgan — keyingi versiya o'sha fevral kuniga (ochiq), «kechikkan» emas
select zz.chk('D8 xato manba: ro''yxatda, qolganlari yoziladi (texnik hisobvaraqqa statiya — bosh kitob rad etadi)',
  zz.raw($x$update public.fin_exp_docs set lines = '[{"lineNo":1,"articleId":"OP-23","amount":15000}]' where id = 'e3' returning id$x$)
  || ' ' || zz.raw($x$update public.invoices set "discountParts" = '{"siblings":100000,"sick":50000,"referral":30000}', amount = 820000 where id = 'i1' returning id$x$)
  || ' ' || zz.run() || ' ' || zz.q($x$select string_agg("sourceId", ',') from public.gl_sync_problems where kind = 'sync_error' and "resolvedAt" is null$x$)
  || ' ' || zz.q($x$select count(*) from public.gl_entries where "sourceType" = 'exp_doc' and "sourceId" = 'e3'$x$),
  '^e3 i1 1/1/20/0/1 e3/post 1$');
-- ===================== (E) audit 2026-12-15 =====================
-- GL-2: aniqlanmagan Click to'lovi (fevral) naqd qaytarib berildi (refund_invoice → 'refunded'; KO-2 «Qaytarish» Dt 6390 Kt 5010).
set local session_replication_role = replica;
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p20', null, null, 'click', 100000, 'unmatched', 'Sinov Begona', '2027-02-02 10:00+05', null, '2027-02-02 10:00+05');
set local session_replication_role = origin;
select null from zz.run();
select null from zz.raw($x$update public.payments set status = 'refunded' where id = 'p20' returning id$x$);
select zz.chk('E1 GL-2: qaytarib berilgan aniqlanmagan to''lov — keyingi sverka tushumni storno qilmaydi: 5710 [click] debet va 6390 kredit qoladi (qaytarish hujjati 6390 ni yopadi, provayder hisob-kitobi 5710 ni)',
  zz.ent(zz.src('payment', 'p20', 'recv')) || ' | ' || zz.run() || ' ' || coalesce(zz.src('payment', 'p20', 'recv_x'), '-') || ' '
  || zz.q($x$select string_agg(a || '=' || s, ',' order by a) from (select l.account as a, trim_scale(sum(l.debit - l.credit))::text as s
          from public.gl_lines l where l.analytics ->> 'PAY' = 'p20' group by 1) x$x$),
  '^auto 2027-02-02 \| 5710D100000:OP-16\{CH=click,PAY=p20\};6390K100000\{PAY=p20\} \| 0/0/[0-9]+/[0-9]+/[0-9]+ - 5710=100000,6390=-100000$');
-- GL-3: bo'lingan terminal to'lovi (fevral) — ikki bolasi mart fakturasiga (taqsimot 6310, bola kaliti ':s:' bilan)
set local session_replication_role = replica;
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('i21', 'st2', 'Sinov Ikki', '2027-03', 1000000, 1000000, 'paid', '2027-03-01', 1000000, '{}', 0, '2027-02-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p21', null, null, 'terminal', 1000000, 'split', '', '2027-02-15 10:00+05', null, '2027-02-15 10:00+05'),
  ('p21:s:1', 'st2', 'i21', 'terminal', 500000, 'applied', '', '2027-02-15 10:00+05', null, '2027-02-15 10:05+05'),
  ('p21:s:2', 'st2', 'i21', 'terminal', 500000, 'applied', '', '2027-02-15 10:00+05', null, '2027-02-15 10:06+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('a21', 'p21:s:1', null, 'st2', 'i21', '2027-03', 500000, 0, '6310', 'pos', 'exact'),
  ('a22', 'p21:s:2', null, 'st2', 'i21', '2027-03', 500000, 0, '6310', 'pos', 'exact');
set local session_replication_role = origin;
select zz.clock('2027-03-05 12:00+05');
select zz.chk('E2 GL-3: bo''lingan to''lov bolalari mart fakturasiga — tushum Kt 6310 (ota kaliti bilan); mart hisoblanishida Dt 6310 Kt 4010 1 000 000 (4010 va 6310 ikkalasi ortiqcha qolmaydi)',
  zz.run() || ' ' || zz.ent(zz.src('payment', 'p21', 'recv')) || ' / ' || zz.ent(zz.src('invoice', 'i21', 'accr')),
  '^[0-9]+/[0-9]+/[0-9]+/[0-9]+/[0-9]+ auto 2027-02-15 \| 5710D1000000:IN-01\{CH=pos,PAY=p21\};6310K1000000\{INV=i21,M=2027-03,PAY=p21,S=st2\} / auto 2027-03-01 \| 4010D1000000\{INV=i21,M=2027-03,S=st2\};4010K1000000\{INV=i21,M=2027-03,S=st2\};6310D1000000\{INV=i21,M=2027-03,S=st2,T=prepaid\};9030K1000000:IN-01\{INV=i21,M=2027-03,S=st2\}$');

-- Yaxlitlangan yangi faktura (farq +214 so'm yalpida): 1 571 643 − 157 143 = 1 414 500
set local session_replication_role = replica;
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "discountInfo", "createdAt") values
  ('i31', 'st31', 'Sinov O''ttiz bir', '2027-03', 1414500, 0, 'pending', '2027-03-01', 1571643, '{"siblings":157143}', 1585500, 'Aka-uka · 10% · 11/21 ish kuni (prorata) · Yaxlitlash +214', '2027-02-01 08:00+05');
set local session_replication_role = origin;
select zz.chk('E3 yaxlitlangan faktura: yozuv teng — yalpi daromad, chegirma, 4010 qoldig''i faktura summasiga teng; ogohlantirish yo''q',
  coalesce(nullif(zz.run(), ''), '-') || ' ' || zz.ent(zz.src('invoice', 'i31', 'accr')) || ' '
  || zz.q($x$select trim_scale(sum(l.debit - l.credit))::text from public.gl_lines l where l.account = '4010' and l.analytics ->> 'INV' = 'i31'$x$),
  '^[0-9]+/0/[0-9]+/0/[0-9]+ auto 2027-03-01 \| 4010D1571643\{INV=i31,M=2027-03,S=st31\};4010K157143\{INV=i31,M=2027-03,S=st31\};9030K1571643:IN-01\{INV=i31,M=2027-03,S=st31\};9050D157143:IN-05\{INV=i31,M=2027-03,S=st31,T=siblings\} 1414500$');

select zz.chk('D9 bosh kitob boshlanmagan — sverka hech narsa qilmaydi',
  zz.raw($x$update public.fin_org set extra = coalesce(extra, '{}'::jsonb) || '{"glStart":"2028-01-01"}' where id = 'main' returning id$x$)
  || ' ' || app.fin_gl_sync_night(), '^main bosh kitob hali boshlanmagan \(2028-01-01\)$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
