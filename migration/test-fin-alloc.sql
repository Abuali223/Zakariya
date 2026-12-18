-- =====================================================================
-- test-fin-alloc.sql — moliya ish rejasi 3-bosqichi, F3.7 (fin-alloc.sql) sinovi: barcha kanallar uchun payment_allocations.
--   Qabul mezoni: «Webhook testlari». Har chaqiruv to'lov serveri (payments/index.cjs) qiladigandek — service_role da'vosi bilan,
--   o'sha kalitlar bilan: Click aniq faktura (apply_to_invoice, kalit — click_trans_id), Click erkin (apply_payment), Uzum confirm
--   ('uzum_'+transId), faktura terminal bo'lsa balansga ('_cr'), takroriy callback, Uzum qaytarish.
--   (A) webhook yo'llari: taqsimot qatorlari (faktura, puldan / avansdan, 4010 / 6310, kanal, usul, hujjatsiz);
--   (B) yozilmaydigan holatlar va qo'lda kiritilgan naqdsiz to'lov (bank); nazorat mos kelmasa — bitta qator (fallback);
--   (C) himoya: jadval faqat qo'shiladi, ichki funksiyalar yopiq; kassa tekshiruvi buzilmaydi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-alloc.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Nomlar, tranzaksiya raqamlari, summalar to'qima (raqamlar 0 bilan boshlanadi —
--   haqiqiy emas). Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.payment_allocations)
     or exists (select 1 from public.payments) then
    raise exception 'test-fin-alloc.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' when p_uid = 'SYSTEM' then '{"role":"service_role"}'
                                                else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  -- SYSTEM (to'lov serveri): faqat JWT da'vosi — lokal sinov bazasida service_role RLS ni chetlab o'tmaydi (jonli bazada o'tadi)
  if p_uid is null then execute 'set local role anon'; elsif p_uid <> 'SYSTEM' then execute 'set local role authenticated'; end if;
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
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return r; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- webhook chaqiruvlari (payments/index.cjs: applyToInvoice / applyPaymentToStudent)
create or replace function zz.inv(p_inv text, p_amt numeric, p_prov text, p_key text) returns text language plpgsql as $$
begin return zz.as('SYSTEM', format('select public.apply_to_invoice(%L, %s, %L, %L)::text', p_inv, p_amt, p_prov, p_key)); end $$;
create or replace function zz.bal(p_sid text, p_amt numeric, p_prov text, p_key text) returns text language plpgsql as $$
begin return zz.as('SYSTEM', format('select public.apply_payment(%L, %s, %L, %L)::text', p_sid, p_amt, p_prov, p_key)); end $$;
-- taqsimot qisqa ko'rinishda: faktura:puldan/avansdan@hisob#kanal/usul (hujjatli bo'lsa +doc); fakturasiz — «-»
create or replace function zz.al(p_pay text) returns text language plpgsql volatile as $$
declare r text;
begin
  select coalesce(string_agg(coalesce(a."invoiceId", '-') || ':' || trim_scale(a."fromCash") || '/' || trim_scale(a."fromCredit") || '@' || a.account
                             || '#' || coalesce(a.channel, '?') || '/' || coalesce(a.mode, '?') || case when a."docId" is not null then '+doc' else '' end,
                             ',' order by a."invoiceId" nulls last), '<yo''q>')
    into r from public.payment_allocations a where a."paymentId" = p_pay;
  return r;
end $$;
create or replace function zz.inv_st(p_id text) returns text language plpgsql volatile as $$
declare r text; begin select trim_scale("paidAmount") || ':' || status into r from public.invoices where id = p_id; return coalesce(r, '<yo''q>'); end $$;
create or replace function zz.cr(p_sid text) returns text language plpgsql volatile as $$
declare r text; begin select trim_scale(credit) into r from public.student_credit where id = p_sid; return coalesce(r, '0'); end $$;
create or replace function zz.n() returns text language plpgsql volatile as $$
declare r text; begin select count(*)::text into r from public.payment_allocations; return r; end $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "activeFrom", "stopFrom", "exitAt", pauses, "order") values
  ('T-1','T-1','Sinov Bir',5,'A','uz','',null,null,null,'[]',1),
  ('T-2','T-2','Sinov Ikki',5,'A','uz','',null,null,null,'[]',2),
  ('T-3','T-3','Sinov Uch',6,'A','uz','',null,null,null,'[]',3),
  ('doc_T4','T-4','Sinov Tort',6,'A','uz','',null,null,null,'[]',4),
  ('T-5','T-5','Sinov Besh',7,'A','uz','',null,null,null,'[]',5);
insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, provider) values
  ('T-1__2027-01','T-1','Sinov Bir','2027-01',1000000,1000000,0,'pending',''),
  ('T-1__2027-02','T-1','Sinov Bir','2027-02',1000000,1000000,0,'pending',''),
  ('T-2__2027-01','T-2','Sinov Ikki','2027-01',1000000,1000000,0,'pending',''),
  ('T-3__2026-12','T-3','Sinov Uch','2026-12',1000000,1000000,0,'canceled',''),
  ('T-3__2027-01','T-3','Sinov Uch','2027-01',1000000,1000000,400000,'partial','cash'),
  ('T-4__2027-01','T-4','Sinov Tort','2027-01',1000000,1000000,0,'pending',''),
  ('T-5__2027-01','T-5','Sinov Besh','2027-01',1000000,1000000,0,'pending','');
insert into public.student_credit (id, "studentId", credit, "updatedAt") values ('T-2', 'T-2', 300000, now());
insert into public.payments (id, "studentId", provider, amount, status, matched, raw, click_trans_id, "transId", "invoiceId") values
  ('click_0201', 'T-1', 'click', 600000, 'pending', true, '{"mode":"precise"}', '0201', null, 'T-1__2027-01'),
  ('click_0202', 'T-1', 'click', 700000, 'pending', true, '{"mode":"precise"}', '0202', null, 'T-1__2027-01'),
  ('uzum_0U5',   'T-1', 'uzum',  200000, 'created', true, '{}', null, '0U5', 'T-1__2027-02'),
  ('click_0203', 'T-2', 'click', 900000, 'pending', true, '{"mode":"free"}', '0203', null, null),
  ('click_0204', 'T-3', 'click', 500000, 'pending', true, '{"mode":"precise"}', '0204', null, 'T-3__2026-12'),
  ('click_0205', 'T-4', 'click', 250000, 'pending', true, '{"mode":"free"}', '0205', null, null);
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');

-- ---------- (A) webhook yo'llari ----------
select zz.chk('A1 Click aniq faktura (kalit — click_trans_id): to''lov qatoriga bog''lanadi, faktura puldan, 4010, hujjatsiz',
  (zz.inv('T-1__2027-01', 600000, 'click', '0201')::jsonb ->> 'status') || ' | ' || zz.al('click_0201') || ' | ' || zz.inv_st('T-1__2027-01'),
  '^partial \| T-1__2027-01:600000/0@4010#click/exact \| 600000:partial$');

-- audit 2026-12-17 (R4-1): ortiqcha avansga o'tgach, lekin keyingi oy fakturasiga qo'llanishidan (credit_sweep) OLDIN yoziladi — taqsimotda
--   fakturasiz 6310 qatori; uning fakturaga o'tishi bosh kitobda faqat PR-08 (avval «keyingi oy fakturasiga puldan» deb ham yozilib, o'sha
--   so'm ikki marta — tushumda va PR-08 da — o'tardi)
select zz.chk('A2 Click aniq faktura ortig''i bilan: qolgan qism shu fakturaga, ortig''i — fakturasiz 6310 (keyingi oy fakturasiga avansdan, PR-08), avans 0',
  (zz.inv('T-1__2027-01', 700000, 'click', '0202')::jsonb ->> 'status') || ' | ' || zz.al('click_0202') || ' | '
  || zz.inv_st('T-1__2027-01') || ' ' || zz.inv_st('T-1__2027-02') || ' ' || zz.cr('T-1'),
  '^paid \| T-1__2027-01:400000/0@4010#click/exact,-:300000/0@6310#click/exact \| 1000000:paid 300000:partial 0$');

select zz.chk('A3 takroriy callback (o''sha kalit): dup, yangi taqsimot qatori yo''q',
  zz.inv('T-1__2027-01', 600000, 'click', '0201') || ' | ' || zz.n() || ' | ' || zz.al('click_0201'),
  '^\{"dup": true\} \| 3 \| T-1__2027-01:600000/0@4010#click/exact$');

select zz.chk('A4 Uzum confirm (kalit uzum_ + transId): kanal uzum, kelgusi oy fakturasi — 6310',
  (zz.inv('T-1__2027-02', 200000, 'uzum', 'uzum_0U5')::jsonb ->> 'status') || ' | ' || zz.al('uzum_0U5'),
  '^partial \| T-1__2027-02:200000/0@6310#uzum/exact$');

select zz.chk('A5 Click erkin (balans): eski avans avval, keyin pul; ortiqchasi avansga — fakturasiz 6310 qatori',
  (zz.bal('T-2', 900000, 'click', '0203')::jsonb ->> 'credit') || ' | ' || zz.al('click_0203') || ' | ' || zz.inv_st('T-2__2027-01'),
  '^200000 \| T-2__2027-01:700000/300000@4010#click/exact,-:200000/0@6310#click/exact \| 1000000:paid$');

select zz.chk('A6 faktura terminal: aniq qo''llash rad (taqsimot yo''q), balansga «_cr» kaliti bilan — to''lov qatori click_ + kalit',
  zz.inv('T-3__2026-12', 500000, 'click', '0204') || ' | ' || zz.al('click_0204') || ' >> '
  || (zz.bal('T-3', 500000, 'click', '0204_cr')::jsonb ->> 'credit') || ' | ' || zz.al('click_0204') || ' | ' || zz.inv_st('T-3__2027-01'),
  '^\{"ok": false, "error": "terminal"\} \| <yo''q> >> 0 \| T-3__2027-01:500000/0@4010#click/exact \| 900000:partial$');

select zz.chk('A7 o''quvchi hujjat id si bilan (import qilingan): kanonik studentId bo''yicha taqsimot',
  (zz.bal('doc_T4', 250000, 'click', '0205')::jsonb ->> 'sid') || ' | ' || zz.al('click_0205')
  || ' | ' || zz.q($q$select string_agg(distinct "studentId", ',') from public.payment_allocations where "paymentId" = 'click_0205'$q$),
  '^T-4 \| T-4__2027-01:250000/0@4010#click/exact \| T-4$');

select zz.chk('A8 Uzum qaytarish (reverse_payment): faktura kamayadi, taqsimot qatorlari o''zgarmaydi (jadval faqat qo''shiladi)',
  (zz.as('SYSTEM', $q$select public.reverse_payment('T-1__2027-02', 200000, 'uzum', 'uzum_0U5')::text$q$)::jsonb ->> 'ok') || ' | '
  || zz.inv_st('T-1__2027-02') || ' | ' || zz.al('uzum_0U5'),
  '^true \| 300000:partial \| T-1__2027-02:200000/0@6310#uzum/exact$');

-- ---------- (B) yozilmaydigan holatlar, qo'lda naqdsiz to'lov, fallback ----------
select zz.chk('B1 yozilmaydi: summa 0 (avansni qayta taqsimlash), kalitsiz, avans ko''chirish, o''zaro hisob, kassa yo''lidagi naqd',
  zz.n() || ' >> ' || coalesce(zz.bal('T-2', 0, 'credit', null)::jsonb ->> 'ok', '?') || ' ' || zz.n() || ' | '
  || zz.own($q$select app.fin_alloc_snap('T-5', 100000, 'click', null)::text$q$) || ' '
  || zz.own($q$select app.fin_alloc_snap('T-5', 100000, 'reattr', 'r1')::text$q$) || ' '
  || zz.own($q$select app.fin_alloc_snap('T-5', 100000, 'offset', 'o1')::text$q$) || ' '
  || zz.own($q$select app.fin_alloc_snap('T-5', 100000, ' Cash ', 'c1')::text$q$) || ' | '
  || (zz.own($q$select app.fin_alloc_snap('T-5', 100000, 'payme', 'p1')::text$q$)::jsonb -> 'invoices' -> 0 ->> 'id'),
  '^8 >> true 8 \| <null> <null> <null> <null> \| T-5__2027-01$');

select zz.chk('B2 qo''lda kiritilgan bank to''lovi (Moliya menejeri): kanal bank, taqsimot to''lov qatori id si bilan',
  zz.as('U_FM', $q$select (r ->> 'ok') || '/' || (r ->> 'dup') from (select public.record_manual_payment('man_0300_bank', 'T-5', 400000, 'bank', '2027-01-20', '', '', 'Sinov Besh', null) r) z$q$)
  || ' | ' || zz.al('man_0300_bank'),
  '^true/false \| T-5__2027-01:400000/0@4010#bank/exact$');

select zz.chk('B3 nazorat mos kelmasa (bir paytda avans tuzatilgan): bitta qator — butun summa, 4010, fallback',
  zz.own($q$select app.fin_alloc_write('0399', 100000, 'click', jsonb_build_object('sid', 'T-5', 'credit', 50000, 'invoices', '[]'::jsonb), null)::text$q$)
  || ' | ' || zz.al('0399'),
  '^ \| -:100000/0@4010#click/fallback$');

select zz.chk('B4 shu to''lovga taqsimot allaqachon bor — ikkinchi marta yozilmaydi',
  zz.own($q$select app.fin_alloc_write('0201', 600000, 'click', jsonb_build_object('sid', 'T-1', 'credit', 0, 'invoices', '[]'::jsonb), null)::text$q$)
  || ' | ' || zz.al('click_0201'),
  '^ \| T-1__2027-01:600000/0@4010#click/exact$');

-- Audit 2026-12-15 (L1): kichik manfiy avans (−0,5…0 — audit-8 ruxsat beradi, reattribute_avans yaxlitlashidan qolishi mumkin) — taqsimot
--   «avansdan» qismni manfiy hisoblab, payment_allocations ("fromCredit" >= 0) cheklovini buzardi: shu o'quvchining HAR naqdsiz to'lovi
--   (Click erkin / bank — apply_payment yo'li) xato bilan qaytardi. Endi eski avans 0 dan kam hisoblanmaydi; nazorat mos kelmasa — bitta qator (fallback).
set local session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "activeFrom", "stopFrom", "exitAt", pauses, "order") values
  ('T-6','T-6','Sinov Olti',7,'A','uz','',null,null,null,'[]',6);
insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, provider) values
  ('T-6__2027-01','T-6','Sinov Olti','2027-01',1000000,1000000,0,'pending','');
insert into public.student_credit (id, "studentId", credit, "updatedAt") values ('T-6', 'T-6', -0.3, now());
insert into public.payments (id, "studentId", provider, amount, status, matched, raw, click_trans_id, "transId", "invoiceId") values
  ('click_0206', 'T-6', 'click', 1000000, 'pending', true, '{"mode":"free"}', '0206', null, null);
set local session_replication_role = origin;
select zz.chk('B5 (L1) avans −0,3: Click erkin to''lov o''tadi (taqsimot — bitta qator, fallback), faktura yopiladi, avans 0',
  (select case when r like '{%' then coalesce(r::jsonb ->> 'ok', '?') else r end from (select zz.bal('T-6', 1000000, 'click', '0206') r) z) || ' | ' || zz.al('click_0206') || ' | ' || zz.inv_st('T-6__2027-01') || ' ' || zz.cr('T-6'),
  '^true \| -:1000000/0@4010#click/fallback \| 999999.7:paid 0$');

-- ---------- (C) himoya va kassa tekshiruvi ----------
select zz.chk('C1 jadval faqat qo''shiladi va to''g''ridan-to''g''ri yozilmaydi; ichki funksiyalar yopiq; Direktor ham',
  zz.as('U_DIR', $q$insert into public.payment_allocations (id, "paymentId", "studentId", "fromCash", account) values ('x1', 'click_0201', 'T-1', 1, '4010') returning id$q$) || ' | '
  || zz.own($q$update public.payment_allocations set "fromCash" = 1 where "paymentId" = 'click_0201' returning id$q$) || ' | '
  || zz.as('U_DIR', $q$select app.fin_alloc_snap('T-5', 1, 'click', 'k')::text$q$) || ' | '
  || zz.as('U_DIR', $q$select app.fin_alloc_write('k', 1, 'click', '{}'::jsonb, null)::text$q$),
  '^ERR 42501 .* \| ERR 42501 .*faqat qo''shiladi.* \| ERR 42501 .* \| ERR 42501 .*$');

select zz.chk('C2 o''qish: Moliya menejeri ko''radi, kassir va anonim — RLS bo''yicha (kassa o''quvchilari)',
  zz.as('U_FM', $q$select count(*)::text from public.payment_allocations where channel is not null$q$) || ' | '
  || zz.as(null, $q$select count(*)::text from public.payment_allocations$q$),
  '^[1-9][0-9]* \| (0|ERR 42501 .*)$');

select zz.chk('C3 to''lov summasi = taqsimot (puldan) yig''indisi har webhook to''lovi uchun',
  (select string_agg(p.id || '=' || (abs(p.amount - coalesce((select sum(a."fromCash") from public.payment_allocations a where a."paymentId" = p.id), 0)) < 0.01)::text, ',' order by p.id)
     from public.payments p where p.id in ('click_0201', 'click_0202', 'uzum_0U5', 'click_0203', 'click_0204', 'click_0205', 'man_0300_bank')),
  '^click_0201=true,click_0202=true,click_0203=true,click_0204=true,click_0205=true,man_0300_bank=true,uzum_0U5=true$');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
