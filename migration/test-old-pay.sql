-- =====================================================================
-- test-old-pay.sql — ESKI SANALI TUSHUM (old-pay.sql: fin_old_pay_add / fin_old_pay_void, Google Sheets importi) sinovi:
--   Google Sheets'da qolgan o'quv to'lovi haqiqiy sanasi (2026-07-01 … 2026-12-29) bilan kiritiladi, KASSA esa o'zgarmaydi —
--   qoldiq, hujjatlar, raqamlar, kunlar, kassa kitobi, Z holati, moslik, tekshiruvlar oldin / keyin AYNAN bir xil.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-old-pay.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov ismlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.cash_docs) then
    raise exception 'test-old-pay.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create table if not exists zz.v (k text primary key, v text);
truncate zz.res; truncate zz.v;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.put(p_k text, p_v text) returns text language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; return p_v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- Qo'lda to'lov: (uid, payId, o'quvchi, summa, usul, to'lovchi, olingan payt, qo'shimcha JSON)
create or replace function zz.pay(p_uid text, p_id text, p_sid text, p_amount numeric, p_method text, p_payer text, p_cap text, p_extra text) returns text language sql as $$
  select zz.as(p_uid, format('select public.record_manual_payment(%L, %L, %s, %L, null, %L, %L, %L, %s, %s)::text',
                             p_id, p_sid, p_amount, p_method, '', '', p_payer,
                             case when p_cap is null then 'null' else quote_literal(p_cap) || '::timestamptz' end,
                             case when p_extra is null then 'null' else quote_literal(p_extra) || '::jsonb' end)) $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$   -- xato matni (ERR …) bo'lsa — NULL: mutatsiyada FAIL, to'plam to'xtamaydi
begin return p::jsonb; exception when others then return null; end $$;
create or replace function zz.old(p_uid text, p_id text, p_sid text, p_amount numeric, p_method text, p_date text, p_extra jsonb default '{}') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_old_pay_add(%L::jsonb)::text',
    (jsonb_build_object('payId', p_id, 'sid', p_sid, 'amount', p_amount, 'method', p_method, 'date', p_date, 'note', 'Sheets') || p_extra)::text)) $$;
create or replace function zz.void(p_uid text, p_id text, p_reason text) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_old_pay_void(%L, %L)::text', p_id, p_reason)) $$;
-- Kassaning to'liq holati, bo'lim-bo'lim (oldin / keyin solishtirish uchun)
create or replace function zz.kassa() returns table (k text, v text) language plpgsql as $$
declare d date;
begin
  return query select 'qoldiq', trim_scale(app.kassa_desk_balance('main'))::text;
  return query select 'hujjatlar', coalesce((select jsonb_agg(to_jsonb(c) order by c.id)::text from public.cash_docs c), '-');
  return query select 'qatorlar', coalesce((select jsonb_agg(to_jsonb(l) order by l."docId", l."lineNo")::text from public.cash_doc_lines l), '-');
  return query select 'kunlar', coalesce((select jsonb_agg(to_jsonb(x) order by x.id)::text from public.cash_days x), '-');
  return query select 'voqealar', coalesce((select jsonb_agg(to_jsonb(x) order by x.id)::text from public.cash_day_events x), '-');
  return query select 'raqamlar', coalesce((select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text)::text from public.doc_counters x), '-');
  return query select 'stol', coalesce((select jsonb_agg(to_jsonb(x) order by x.id)::text from public.cash_desks x), '-');
  return query select 'moslik', app.kassa_reconcile(null, null)::text;
  return query select 'hujjatsiz naqd', app.kassa_cash_rows('2026-07-01', '2026-12-31', null)::text;
  return query select 'tekshiruvlar', zz.as('U_DIR', $q$select (public.kassa_checks('main') - 'at' - 'serverTime')::text$q$);
  return query select 'jurnal', zz.as('U_DIR', $q$select public.kassa_journal('main', '2026-12-01', '2026-12-24')::text$q$);
  return query select 'matritsa', zz.as('U_DIR', $q$select public.kassa_matrix('main', '2026-12')::text$q$);
  return query select 'oy hisoboti', zz.as('U_DIR', $q$select public.kassa_month_report('main', '2026-12')::text$q$);
  return query select 'oy to''plami', zz.as('U_DIR', $q$select public.kassa_month_pack('main', '2026-12')::text$q$);
  return query select 'ko''rsatkichlar', zz.as('U_DIR', $q$select public.kassa_kpi('main', 8)::text$q$);
  return query select 'holat', zz.as('U_DIR', $q$select public.kassa_state('main')::text$q$);
  for d in select x.day from public.cash_days x where x.desk = 'main' order by 1 loop
    return query select 'kitob ' || d, zz.as('U_DIR', format('select public.kassa_day_book(''main'', %L)::text', d));
    return query select 'Z ' || d, app.kassa_z_state('cd_main_' || d)::text;
  end loop;
end $$;
create table zz.k0 (k text primary key, v text);
create or replace function zz.kdiff() returns text language sql as $$
  select (select count(*) from zz.k0) || ' ta bo''lim, farq: ' || coalesce((select string_agg(coalesce(a.k, b.k), ', ' order by coalesce(a.k, b.k))
     from zz.k0 a full join zz.kassa() b on b.k = a.k where a.v is distinct from b.v), 'yo''q') $$;
create or replace function zz.inv(p_sid text) returns text language sql as $$
  select string_agg(i.month || '=' || trim_scale(coalesce(i."paidAmount", 0)) || '/' || i.status, ' ' order by i.month) from public.invoices i where i."studentId" = p_sid $$;
create or replace function zz.cr(p_sid text) returns text language sql as $$ select coalesce((select trim_scale(credit)::text from public.student_credit where id = p_sid), '0') $$;
create or replace function zz.rcp(p_from date, p_to date) returns text language sql as $$
  select coalesce(string_agg(r.day || ':' || r.id || ':' || r.provider || '=' || trim_scale(r.amount), ' ' order by r.day, r.id), '-')
    from app.fin_receipts(p_from, p_to) r where r.id like 'man_old_%' $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles") values
  ('U_DIR','d@x','director','active','[]'), ('U_FM','f@x','finance_mgr','active','[]'), ('U_KAS','k@x','kassir','active','[]'),
  ('U_ACC','a@x','accountant','active','[]'), ('U_TCH','t@x','teacher','active','[]'), ('U_TRE','g@x','treasurer','active','[]'),
  ('U_HR','h@x','hr','active','[]'), ('U_FMX','fx@x','finance_mgr','blocked','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1','T-1','Sinov A',5,'A','uz','',1,'[]'), ('s2','T-2','Sinov B',5,'A','uz','',2,'[]'), ('s3','T-3','Sinov C',5,'A','uz','',3,'[]');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status)
  select 'i' || s || m, 'T-' || s, 'Sinov', '2026-' || m, 1000000, 0, 'pending' from generate_series(1, 3) s, unnest(array['09','10','11','12']) m;
set local session_replication_role = origin;

-- ---------- Kassa jonli: 17.12 dan; 17 va 18.12 yopilgan, 24.12 ochiq ----------
select zz.clock('2026-12-17 09:00+05');
select zz.chk('A1 kassa ishga tushdi', zz.as('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":"2026-12-17"}')::text$q$)
  || zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":5000000,"startDay":"2026-12-17"}')::text$q$), '"kassaGoLive": "2026-12-17".*"ok": true');
select zz.put('N1', zz.pay('U_KAS', 'man_n1_0001', 'T-3', 700000, 'cash', '', null, '{"fiscalNo":"F-1"}'));
select zz.put('N2', zz.pay('U_KAS', 'man_n2_0001', 'T-3', 300000, 'terminal', '', null, null));
select zz.put('Z17', zz.as('U_KAS', $q$select public.kassa_day_close('{"desk":"main","day":"2026-12-17","counted":5700000,"z":{"no":"Z-17","cash":700000,"card":300000}}')::text$q$));
select zz.clock('2026-12-18 09:00+05');
select zz.put('N3', zz.pay('U_KAS', 'man_n3_0001', 'T-3', 200000, 'cash', '', null, '{"fiscalNo":"F-2"}'));
select zz.put('Z18', zz.as('U_KAS', $q$select public.kassa_day_close('{"desk":"main","day":"2026-12-18","counted":5900000}')::text$q$));
select zz.clock('2026-12-24 09:00+05');
select zz.put('N4', zz.pay('U_KAS', 'man_n4_0001', 'T-3', 100000, 'cash', '', null, '{"fiscalNo":"F-3"}'));
select zz.chk('A2 oddiy to''lovlar o''tdi, kunlar yopildi, bugungi kun ochiq; kassada 6 000 000',
  (select count(*) from zz.v where k in ('N1','N2','N3','N4','Z17','Z18') and v ~ '"ok": true') || ':'
  || (select string_agg(day || '=' || status, ' ' order by day) from public.cash_days where desk = 'main') || ':' || trim_scale(app.kassa_desk_balance('main')),
  '^6:2026-12-17=closed 2026-12-18=closed 2026-12-24=open:6000000$');
select zz.clock('2026-12-24 12:00+05');
insert into zz.k0 select * from zz.kassa();
select zz.chk('A3 kassa suratida xato yo''q', (select count(*)::text || ':' || count(*) filter (where v like 'ERR%') from zz.k0), '^22:0$');
select zz.put('days0', (select string_agg(id || '=' || app.pay_rday("createdAt", "receivedAt", raw), ' ' order by id) from public.payments));

-- ---------- (B) Kim va qaysi sana ----------
select zz.chk('B1 kassir rad', zz.old('U_KAS', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-10-05'), '^ERR 42501 \[fin:old_pay_role\]');
select zz.chk('B2 Moliya menejeri: huquqi bor (chegara sana unga ham amal qiladi); g''aznachi, HR, bloklangan menejer — rad',
  zz.old('U_FM', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-06-30') || zz.old('U_TRE', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-10-05')
  || zz.old('U_HR', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-10-05') || zz.old('U_FMX', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-10-05'),
  '^ERR 22023 \[fin:old_pay_date\].*ERR 42501 \[fin:old_pay_role\].*ERR 42501 \[fin:old_pay_role\].*ERR 42501 \[fin:old_pay_role\]');
select zz.chk('B3 buxgalter va o''qituvchi rad', zz.old('U_ACC', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-10-05') || zz.old('U_TCH', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-10-05'),
  '^ERR 42501 \[fin:old_pay_role\].*ERR 42501 \[fin:old_pay_role\]');
select zz.chk('B4 anon funksiyani chaqira olmaydi', zz.old(null, 'man_old_tb1', 'T-1', 100000, 'cash', '2026-10-05') || zz.void(null, 'man_old_tb1', 'sinov'),
  '^ERR 42501 \[\] permission denied.*ERR 42501 \[\] permission denied');
select zz.chk('B5 30.06 rad', zz.old('U_DIR', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-06-30'), '^ERR 22023 \[fin:old_pay_date\]');
select zz.chk('B6 bugun (24.12) rad — oddiy yo''l', zz.old('U_DIR', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-12-24'), '^ERR 22023 \[fin:old_pay_date\]');
select zz.chk('B7 kelgusi kun va yo''q sana rad', zz.old('U_DIR', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-12-28') || zz.old('U_DIR', 'man_old_tb1', 'T-1', 100000, 'cash', '2026-09-31')
  || zz.old('U_DIR', 'man_old_tb1', 'T-1', 100000, 'cash', ''), '^ERR 22023 \[fin:old_pay_date\].*ERR 22023 \[fin:old_pay_date\].*ERR 22023 \[fin:old_pay_date\]');
select zz.chk('B8 noto''g''ri summa, usul, kalit, o''quvchi rad',
  (select count(*)::text from unnest(array[
     zz.old('U_DIR', 'man_old_tb1', 'T-1', 0, 'cash', '2026-10-05'), zz.old('U_DIR', 'man_old_tb1', 'T-1', -5, 'cash', '2026-10-05'),
     zz.old('U_DIR', 'man_old_tb1', 'T-1', 'NaN', 'cash', '2026-10-05'), zz.old('U_DIR', 'man_old_tb1', 'T-1', 5, 'click', '2026-10-05'),
     zz.old('U_DIR', 'man_b1', 'T-1', 5, 'cash', '2026-10-05'), zz.old('U_DIR', 'man_old_tb1', 'T-99', 5, 'cash', '2026-10-05')]) x where x ~ '^ERR 22023 \[fin:old_pay_bad\]'), '^6$');
select zz.chk('B9 rad etilganlardan iz yo''q', (select count(*)::text from public.payments where id like 'man_old%') || ':' || zz.inv('T-1'),
  '^0:2026-09=0/pending 2026-10=0/pending 2026-11=0/pending 2026-12=0/pending$');
select zz.chk('B10 oddiy yo''l o''zgarmagan: sentyabr sanali naqd rad (31 kun)', zz.as('U_KAS',
  $q$select public.record_manual_payment('man_b10_0001', 'T-1', 1000, 'cash', '2026-09-10', '', '', '', null, '{"fiscalNo":"F-X"}')::text$q$), '^ERR ');

-- ---------- (C) Kiritish: chekka sanalar, kassa ishlagan kunlar, to'rt usul ----------
select zz.put('C1', zz.old('U_DIR', 'man_old_tc1', 'T-1', 1000000, 'cash', '2026-09-01'));
select zz.chk('C1 01.09 naqd 1 000 000 — sentyabr yopildi', zz.get('C1') || ' ' || zz.inv('T-1'),
  '"day": "2026-09-01".*2026-09=1000000/paid 2026-10=0/pending');
select zz.put('C2', zz.old('U_DIR', 'man_old_tc2', 's1', 1500000, 'bank', '2026-10-31'));
select zz.put('C3', zz.old('U_DIR', 'man_old_tc3', 'T-1', 600000, 'terminal', '2026-12-17'));
select zz.put('C4', zz.old('U_FM', 'man_old_tc4', 'T-2', 4300000, 'cash', '2026-12-18'));
select zz.put('C5', zz.old('U_DIR', 'man_old_tc5', 'T-1', 100000, 'uzum', '2026-12-20'));
select zz.put('C6', zz.old('U_DIR', 'man_old_tc6', 'T-1', 250000, 'cash', '2026-12-23'));
select zz.chk('C2 hammasi qabul qilindi (kassa ishlagan 17, 18.12 kunlari ham)',
  (select count(*)::text from zz.v where k in ('C1','C2','C3','C4','C5','C6') and zz.js(v) ->> 'ok' = 'true' and zz.js(v) ->> 'dup' = 'false'), '^6$');
select zz.chk('C3 qarz: eng eski oydan boshlab yopiladi; ortiqcha — avans', zz.inv('T-1') || ' | ' || zz.inv('T-2') || ' | ' || zz.cr('T-1') || '/' || zz.cr('T-2'),
  '^2026-09=1000000/paid 2026-10=1000000/paid 2026-11=1000000/paid 2026-12=450000/partial \| 2026-09=1000000/paid 2026-10=1000000/paid 2026-11=1000000/paid 2026-12=1000000/paid \| 0/300000$');
select zz.chk('C4 tushum hisobotida har biri o''z kunida', zz.rcp('2026-09-01', '2026-12-31'),
  '^2026-09-01:man_old_tc1:cash=1000000 2026-10-31:man_old_tc2:bank=1500000 2026-12-17:man_old_tc3:terminal=600000 2026-12-18:man_old_tc4:cash=4300000 2026-12-20:man_old_tc5:uzum=100000 2026-12-23:man_old_tc6:cash=250000$');
select zz.chk('C5 bugungi tushumga qo''shilmaydi; sentyabr oynasida faqat bittasi', zz.rcp('2026-12-24', '2026-12-24') || ' | ' || zz.rcp('2026-09-01', '2026-09-30'),
  '^- \| 2026-09-01:man_old_tc1:cash=1000000$');
select zz.chk('C6 har to''lovning taqsimoti bor va yig''indisi teng; kassa hujjati, KO-1 yo''q',
  (select count(*) || ':' || bool_and(s = p.amount) || ':' || count("cashDocId") from public.payments p
     cross join lateral (select sum("fromCash") s from public.payment_allocations a where a."paymentId" = p.id) q where p.id like 'man_old%'), '^6:true:0$');
select zz.chk('C7 kim va qachon kiritgani qoladi', (select raw ->> 'byUid' || ':' || (raw ->> 'backfill') || ':' || ("createdAt" > "receivedAt") from public.payments where id = 'man_old_tc1'), '^U_DIR:true:true$');
select zz.chk('C7b Moliya menejeri kiritgani o''z nomi bilan (yozuvda va o''zgarishlar jurnalida); oddiy yo''l unga ham yopiqligicha',
  (select raw ->> 'byUid' from public.payments where id = 'man_old_tc4') || ':'
  || (select bool_or(a::text ~ 'U_FM')::text from public.change_log a where a.tbl = 'payments' and a::text ~ 'man_old_tc4') || ' '
  || zz.pay('U_FM', 'man_c7b_0001', 'T-1', 1000, 'cash', '', '2026-12-10', null), '^U_FM:true ERR ');
select zz.chk('C8 ota-onaga «to''lov qabul qilindi» xabari ketmaydi', (select count(*)::text from public.notify_queue where id like 'pay__man_old%' and status = 'pending'), '^0$');
select zz.chk('C9 oddiy to''lovlarning kunlari o''zgarmadi',
  ((select string_agg(id || '=' || app.pay_rday("createdAt", "receivedAt", raw), ' ' order by id) from public.payments where id not like 'man_old%') = zz.get('days0'))::text, '^true$');

-- ---------- (D) KASSA O'ZGARMADI ----------
select zz.chk('D1 kassa qoldig''i avvalgidek 6 000 000', trim_scale(app.kassa_desk_balance('main'))::text, '^6000000$');
select zz.chk('D2 kassaning 22 bo''limi (qoldiq, hujjat, raqam, kun, kitob, Z, moslik, jurnal, oy hisoboti …) aynan avvalgidek', zz.kdiff(), '^22 ta bo''lim, farq: yo''q$');
select zz.chk('D3 to''xtatish / qayta ishga tushirishda «hujjatsiz naqd» bo''lib chiqmaydi',
  app.kassa_cash_rows('2026-07-01', '2026-12-31', null)::text, '^{"n": 0, "in": 0, "out": 0, "items": \[\]}$');

-- ---------- (E) Takror ----------
select zz.chk('E1 shu so''rov qayta yuborilsa — ikkinchi yozuv yo''q', zz.old('U_DIR', 'man_old_tc1', 'T-1', 1000000, 'cash', '2026-09-01') || (select count(*) from public.payments where id like 'man_old%'), '"dup": true.*6$');
select zz.chk('E2 shu kalit boshqa summa bilan — rad', zz.old('U_DIR', 'man_old_tc1', 'T-1', 900000, 'cash', '2026-09-01'), '"reason": "exists"');
select zz.chk('E3 shu oyda shu summa bor — ogohlantiradi, yozmaydi (oddiy to''lov ham hisobda)',
  zz.old('U_DIR', 'man_old_te3', 'T-3', 700000, 'cash', '2026-12-05') || (select count(*) from public.payments where id = 'man_old_te3'), '"reason": "dup".*0$');
select zz.chk('E3b mos kelgan yozuv ko''rsatiladi', zz.old('U_DIR', 'man_old_te3', 'T-3', 700000, 'bank', '2026-12-05'), '"id": "man_n1_0001"');
select zz.chk('E4 oy chegarasida ±3 kun ham takror', zz.old('U_DIR', 'man_old_te4', 'T-1', 1500000, 'cash', '2026-11-02'), '"reason": "dup"');
select zz.chk('E5 boshqa oyda — takror emas', zz.old('U_DIR', 'man_old_te5', 'T-1', 1500000, 'cash', '2026-11-15'), '"ok": true');
select zz.chk('E6 Direktor tasdiqlasa yoziladi', zz.old('U_DIR', 'man_old_te3', 'T-3', 700000, 'cash', '2026-12-05', '{"confirmDup":true}'), '"ok": true');

-- ---------- (F) Bekor qilish ----------
select zz.put('f0', zz.inv('T-3') || '#' || zz.cr('T-3'));
select zz.put('F1', zz.old('U_DIR', 'man_old_tf1', 'T-3', 2650000, 'cash', '2026-10-10'));
select zz.chk('F1 kassir va Moliya menejeri bekor qila olmaydi', zz.void('U_KAS', 'man_old_tf1', 'xato') || zz.void('U_FM', 'man_old_tf1', 'xato'), '^ERR 42501 .*ERR 42501 ');
select zz.chk('F2 sababsiz rad', zz.void('U_DIR', 'man_old_tf1', ' '), '^ERR 22023');
select zz.chk('F3 oddiy to''lov bu yo''l bilan bekor qilinmaydi', zz.void('U_DIR', 'man_n1_0001', 'xato'), '^ERR P0001 \[fin:old_pay_not_old\]');
select zz.chk('F4 bekor qilindi, faktura va avans aynan qaytdi', zz.void('U_DIR', 'man_old_tf1', 'Adashib kiritildi') || (zz.inv('T-3') || '#' || zz.cr('T-3') = zz.get('f0')), '"ok": true.*true$');
select zz.chk('F5 tushumdan chiqdi; qayta bekor qilish — takror', zz.rcp('2026-10-10', '2026-10-10') || zz.void('U_DIR', 'man_old_tf1', 'yana'), '^-.*"dup": true');
select zz.put('F6', zz.old('U_DIR', 'man_old_tf6', 'T-2', 50000, 'cash', '2026-10-11'));
set local session_replication_role = replica;
update public.student_credit set credit = 0 where id = 'T-2';
set local session_replication_role = origin;
select zz.chk('F6 avans ishlatib bo''lingan — rad, holat o''zgarmaydi', zz.void('U_DIR', 'man_old_tf6', 'xato') || (select status from public.payments where id = 'man_old_tf6'), '^ERR P0001 \[fin:old_pay_moved\].*applied$');
select zz.chk('F7 kassa hamon o''zgarmagan', zz.kdiff(), '^22 ta bo''lim, farq: yo''q$');

-- ---------- (H) Z-hisobot tekshiruvi o'chirilgan kunlar (kassa_z_off, reliz 63) va to'xtatilgan kassa: bir-biriga ta'sir qilmaydi ----------
select zz.put('H1', zz.as('U_DIR', $q$select public.fin_org_set('{"zCheck":false}')::text$q$));
select zz.chk('H1 tekshiruv o''chirildi: yopilgan 17, 18.12 ham «off»', zz.get('H1') || (app.kassa_z_state('cd_main_2026-12-17') ->> 'off') || (app.kassa_z_state('cd_main_2026-12-18') ->> 'off'),
  '"zOff": \[\{.*"from": "2026-12-17".*truetrue$');
select zz.put('zoff', (select (extra -> 'zOff')::text from public.fin_org where id = 'main'));
truncate zz.k0; insert into zz.k0 select * from zz.kassa();
select zz.chk('H2 Moliya menejeri o''sha kunlarga naqd va terminal kiritadi', zz.old('U_FM', 'man_old_th1', 'T-3', 170000, 'cash', '2026-12-17') || zz.old('U_FM', 'man_old_th2', 'T-3', 180000, 'terminal', '2026-12-18')
  || zz.old('U_FM', 'man_old_th3', 'T-3', 190000, 'terminal', '2026-12-23'), '"ok": true.*"ok": true.*"ok": true');
select zz.chk('H3 kassa va Z holati o''zgarmadi; o''chirilgan davrlar ro''yxati ham', zz.kdiff() || ' ' || (zz.get('zoff') = (select (extra -> 'zOff')::text from public.fin_org where id = 'main')), '^22 ta bo''lim, farq: yo''q true$');
select zz.chk('H4 o''chirilgan kun Z izohisiz tekshiriladi, eski tushum bunga xalaqit bermaydi',
  (zz.js(zz.as('U_FM', $q$select public.kassa_day_verify('main', '2026-12-17', true)::text$q$)) -> 'day' ->> 'status') || ' ' || zz.rcp('2026-12-17', '2026-12-17'), '^verified .*man_old_th1:cash=170000');
select zz.chk('H5 tekshiruv yoqildi', zz.as('U_DIR', $q$select public.fin_org_set('{"zCheck":true}')::text$q$), '"zOff": \[');
select zz.chk('H6 yoqilgan kunda eski tushum kiritilgach ham bugungi Z faqat bugungi pul bilan mos (naqd 100 000, karta 0)', zz.old('U_FM', 'man_old_th4', 'T-3', 210000, 'terminal', '2026-12-22')
  || (zz.js(zz.as('U_KAS', $q$select public.kassa_day_close('{"desk":"main","day":"2026-12-24","counted":6000000,"z":{"no":"Z-24","cash":100000,"card":0}}')::text$q$)) -> 'day' -> 'z' ->> 'ok'), '"ok": true.*true$');
select zz.chk('H7 kassa to''xtatildi', zz.as('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":null}')::text$q$) || app.kassa_live(), '"kassaGoLive": null.*false$');
truncate zz.k0; insert into zz.k0 select * from zz.kassa();
select zz.chk('H8 to''xtatilgan kassada ham Moliya menejeri kiritadi: kassa ishlagan va ishlamagan kun', zz.old('U_FM', 'man_old_th5', 'T-3', 220000, 'cash', '2026-12-18') || zz.old('U_FM', 'man_old_th6', 'T-3', 230000, 'cash', '2026-11-03'),
  '"ok": true.*"ok": true');
select zz.chk('H9 kassa o''zgarmadi; oddiy yo''l shu sana uchun yopiq', zz.kdiff() || ' ' || zz.pay('U_FM', 'man_h9_0001', 'T-3', 1000, 'cash', '', '2026-12-18', null), 'farq: yo''q ERR ');

-- ---------- (I) Google Sheets'dan import (reliz 64): fin_old_pay_site / fin_old_pay_import / fin_old_pay_batch_void ----------
set local session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s4','T-4','Sinov D',5,'A','uz','',4,'[]'), ('s5','T-5','Sinov E',5,'A','uz','',5,'[]');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status)
  select 'i' || s || m, 'T-' || s, 'Sinov', '2026-' || m, 1000000, 0, 'pending' from generate_series(4, 5) s, unnest(array['09','10','11','12']) m;
insert into public.payments (id, "studentId", provider, amount, status, "createdAt", raw) values ('click_777', null, 'click', 333000, 'unmatched', '2026-10-07 12:00+05', '{}');
set local session_replication_role = origin;
create or replace function zz.h(p text) returns text language sql as $$ select left(md5(p), 22) $$;
create or replace function zz.row(p_h text, p_sid text, p_amount numeric, p_method text, p_date text, p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('h', zz.h(p_h), 'sid', p_sid, 'amount', p_amount, 'method', p_method, 'date', p_date, 'note', 'Sheets',
                            'imp', jsonb_build_object('m', left(p_date, 7), 'r', '12', 'id', p_sid)) || p_extra $$;
create or replace function zz.imp(p_uid text, p_batch text, variadic p_rows jsonb[]) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_old_pay_import(%L::jsonb)::text', jsonb_build_object('batch', p_batch, 'rows', to_jsonb(p_rows)))) $$;
create or replace function zz.bvoid(p_uid text, p_batch text, p_skip jsonb default '[]') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_old_pay_batch_void(%L::jsonb)::text', jsonb_build_object('batch', p_batch, 'reason', 'Import xato', 'skip', p_skip))) $$;
create or replace function zz.old_all() returns text language sql as $$
  select md5(coalesce(string_agg(id || status || amount, ',' order by id), '')) from public.payments where raw ->> 'batch' is null $$;
truncate zz.k0; insert into zz.k0 select * from zz.kassa();
select zz.put('i0', zz.inv('T-4') || '#' || zz.cr('T-4') || '#' || zz.inv('T-5') || '#' || zz.cr('T-5'));
select zz.put('iold', zz.old_all());
select zz.chk('I1 kassir, buxgalter, bloklangan menejer: o''qish ham, import ham rad; anon — chaqira olmaydi',
  (select count(*)::text from unnest(array['U_KAS','U_ACC','U_TCH','U_FMX']) u where zz.as(u, 'select public.fin_old_pay_site()::text') ~ '^ERR 42501'
     and zz.imp(u, 'imp_test01', zz.row('a', 'T-4', 5, 'cash', '2026-10-05')) ~ '^ERR 42501' and zz.bvoid(u, 'imp_test01') ~ '^ERR 42501')
  || zz.as(null, 'select public.fin_old_pay_site()::text') || zz.imp(null, 'imp_test01', zz.row('a', 'T-4', 5, 'cash', '2026-10-05')) || zz.bvoid(null, 'imp_test01'),
  '^4ERR 42501 \[\].*ERR 42501 \[\].*ERR 42501 \[\]');
select zz.put('site', zz.as('U_FM', 'select public.fin_old_pay_site()::text'));
select zz.chk('I2 o''qish: tushumlar, biriktirilmagan Click ham, qarz / avans, kassa ishlagan kunlar', (select concat_ws(' ', j ->> 'ok', j ->> 'closed', j ->> 'from', j ->> 'to',
    j -> 'pays' @> '[["click_777", "", "2026-10-07", 333000, "click", false]]', j -> 'pays' @> '[["man_n1_0001", "T-3", "2026-12-17", 700000, "cash", false]]',
    (select count(*) from jsonb_array_elements(j -> 'pays') x where x ->> 0 = 'man_old_tf1'), j #>> '{debts,T-4}', j -> 'kassaDays' @> '["2026-12-17","2026-12-18"]', j -> 'kassaDays' @> '["2026-12-10"]') from (select zz.js(zz.get('site')) j) q),
  '^true false 2026-07-01 2026-12-23 t t 0 \[4000000, 0\] t f$');
select zz.put('I3', zz.imp('U_FM', 'imp_test01',
  zz.row('a1', 'T-4', 600000, 'cash', '2026-09-05'), zz.row('a2', 'T-4', 600000, 'cash', '2026-09-20'), zz.row('a3', 'T-5', 1200000, 'click', '2026-10-06'),
  zz.row('a4', 'T-5', 100000, 'cash', '2026-06-30'), zz.row('a5', 'T-99', 100000, 'cash', '2026-10-15'), zz.row('a6', 'T-5', 100000, 'payme', '2026-10-15'),
  zz.row('a7', 'T-5', 250000, 'cash', '2026-12-18'), jsonb_build_object('h', 'xx', 'sid', 'T-5')));
select zz.chk('I3 bo''laklar (bir oyda ikki bir xil summa) va Click yozildi; yaroqsiz qatorlar rad, qolganiga xalaqit bermaydi',
  (select string_agg(coalesce(x ->> 'ok', '?') || coalesce(':' || (x ->> 'hint'), ''), ' ' order by array_position(array[zz.h('a1'),zz.h('a2'),zz.h('a3'),zz.h('a4'),zz.h('a5'),zz.h('a6'),zz.h('a7'),'xx'], x ->> 'h'))
     from jsonb_array_elements(zz.js(zz.get('I3')) -> 'rows') x), '^true true true false:fin:old_pay_date false:fin:old_pay_bad false:fin:old_pay_bad true false$');
select zz.chk('I3b avvalgi importlar ro''yxati: soni, jami, kim', (select string_agg(concat_ws('/', x ->> 'batch', x ->> 'n', x ->> 'sum', x ->> 'by'), ' ') from jsonb_array_elements(zz.js(zz.as('U_DIR', 'select public.fin_old_pay_site()::text')) -> 'batches') x), '^imp_test01/4/2650000/f@x$');
select zz.chk('I4 qarz to''g''ri yopildi, tushum o''z kunida, kim kiritgani va jadval qatori yozilgan', zz.inv('T-4') || ' | ' || zz.inv('T-5') || ' | '
  || (select string_agg(app.pay_rday("createdAt", "receivedAt", raw) || provider || trim_scale(amount) || (raw ->> 'byUid') || (raw #>> '{imp,m}') || (raw #>> '{imp,r}'), ' ' order by "receivedAt") from public.payments where raw ->> 'batch' = 'imp_test01'),
  '^2026-09=1000000/paid 2026-10=200000/partial .* \| 2026-09=1000000/paid 2026-10=450000/partial .* \| 2026-09-05cash600000U_FM2026-0912 2026-09-20cash600000U_FM2026-0912 2026-10-06click1200000U_FM2026-1012 2026-12-18cash250000U_FM2026-1212$');
select zz.chk('I5 KASSA O''ZGARMADI: 22 bo''lim aynan avvalgidek; kassa hujjati va ota-onaga xabar yo''q', zz.kdiff() || ' ' || (select count("cashDocId") from public.payments where raw ? 'batch')
  || (select count(*) from public.notify_queue where id like 'pay__man_old_i%' and status = 'pending'), '^22 ta bo''lim, farq: yo''q 00$');
select zz.chk('I6 Click kabineti solishtiruvida qo''lda kiritilgan Click «tizimda bor, kabinetda yo''q» bo''lib chiqmaydi',
  (select count(*)::text from app.fin_rc_items('click', '2026-10-01', '2026-10-31')  i where i."payId" like 'man_old%'), '^0$');
select zz.put('I7', zz.imp('U_DIR', 'imp_test02', zz.row('a1', 'T-4', 600000, 'cash', '2026-09-05'), zz.row('a2', 'T-4', 600000, 'cash', '2026-09-20'), zz.row('a3', 'T-5', 1200000, 'click', '2026-10-06')));
select zz.chk('I7 o''sha fayl ikkinchi marta: hammasi «bor», yangi yozuv yo''q', (select bool_and((x ->> 'exists')::boolean)::text from jsonb_array_elements(zz.js(zz.get('I7')) -> 'rows') x)
  || (select count(*) from public.payments where raw ? 'batch'), '^true4$');
select zz.chk('I7b boshqa o''quvchi tanlangan bo''lsa ham jadval qatori ikki marta yozilmaydi', zz.imp('U_FM', 'imp_test02', zz.row('a1', 'T-5', 600000, 'cash', '2026-09-05')) || (select count(*) from public.payments where raw ? 'batch'), '"exists": true.*4$');
select zz.chk('I8 oldindan ko''rishdan keyin saytga tushgan to''lov — takror deb ushlanadi; hisobga olingani (known) — ushlanmaydi',
  zz.imp('U_FM', 'imp_test03', zz.row('b1', 'T-5', 250000, 'cash', '2026-12-16')) || ' # '
  || zz.imp('U_FM', 'imp_test03', zz.row('b1', 'T-5', 250000, 'cash', '2026-12-16', jsonb_build_object('known', jsonb_build_array('man_old_i' || zz.h('a7'))))), '"reason": "dup".* # .*"ok": true, .*"dup": false');
select zz.chk('I9 mijoz confirmDup yubora olmaydi, begona kalit ham', zz.imp('U_FM', 'imp_test04', zz.row('b2', 'T-5', 250000, 'cash', '2026-12-15', '{"confirmDup":true,"payId":"man_old_zzz1","batch":"imp_boshqa1"}')) || (select count(*) from public.payments where id = 'man_old_zzz1'), '"reason": "dup".*0$');
select zz.chk('I10 noto''g''ri import kaliti, bo''sh va 51 qatorli so''rov rad', zz.as('U_DIR', $q$select public.fin_old_pay_import('{"batch":"x","rows":[{}]}')::text$q$) || zz.as('U_DIR', $q$select public.fin_old_pay_import('{"batch":"imp_test01","rows":[]}')::text$q$)
  || zz.imp('U_DIR', 'imp_test01', variadic (select array_agg('{}'::jsonb) from generate_series(1, 51))), '^ERR 22023.*ERR 22023.*ERR 22023');
select zz.chk('I11 Click usuli faqat import bilan: oddiy eski tushumda yopiq', zz.old('U_DIR', 'man_old_ti11', 'T-4', 5, 'click', '2026-10-05'), '^ERR 22023');
select zz.chk('I12 butun importni Moliya menejeri bekor qila olmaydi', zz.bvoid('U_FM', 'imp_test01'), '^ERR 42501');
select zz.put('I13', zz.bvoid('U_DIR', 'imp_test01'));
select zz.chk('I13 Direktor: import butunlay bekor, boshqa importga tegmaydi', zz.get('I13') || (select string_agg(raw ->> 'batch' || '=' || status, ' ' order by raw ->> 'batch', id) from public.payments where raw ? 'batch'),
  '"done": 4, "left": 0, .*"failed": \[\].*imp_test01=canceled imp_test01=canceled imp_test01=canceled imp_test01=canceled imp_test03=applied$');
select zz.put('I14', zz.bvoid('U_DIR', 'imp_test03'));
select zz.chk('I14 ikkinchi import ham bekor: faktura va avans aynan qaytdi, boshqa to''lovlar o''zgarmadi', zz.get('I14')
  || (zz.get('i0') = zz.inv('T-4') || '#' || zz.cr('T-4') || '#' || zz.inv('T-5') || '#' || zz.cr('T-5')) || (zz.get('iold') = zz.old_all()) || zz.kdiff(), '"done": 1.*truetrue22 ta bo''lim, farq: yo''q$');
select zz.put('I15', zz.imp('U_DIR', 'imp_test05', zz.row('a1', 'T-4', 600000, 'cash', '2026-09-05')));
select zz.chk('I15 bekor qilingan qator qayta import qilinsa — yangi yozuv', zz.get('I15') || (select count(*) filter (where status = 'applied') || '/' || count(*) from public.payments where id like 'man_old_i' || zz.h('a1') || '%'),
  '"payId": "man_old_i[a-z0-9]{22}_2".*1/2$');
select zz.put('I16', zz.imp('U_DIR', 'imp_test06', zz.row('c1', 'T-4', 5000000, 'bank', '2026-11-05'), zz.row('c2', 'T-5', 70000, 'bank', '2026-11-05')));
set local session_replication_role = replica;
update public.student_credit set credit = 0 where id = 'T-4';
set local session_replication_role = origin;
select zz.chk('I16 bekor bo''lmaydigan yozuv qolganlariga xalaqit bermaydi va cheksiz takrorlanmaydi', zz.bvoid('U_DIR', 'imp_test06'), '"done": 1, "left": 0, .*"failed": \[\{"id": "man_old_i.*avans');

-- ---------- (J) Iyul va avgust (reliz 65): yangi o'quv yiliga yozda oldindan to'langanlar ----------
set local session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s6','T-6','Sinov F',5,'A','uz','',6,'[]'), ('s7','T-7','Sinov G',5,'A','uz','',7,'[]');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status)
  select 'i' || s || m, 'T-' || s, 'Sinov', '2026-' || m, 1000000, 0, 'pending' from generate_series(6, 7) s, unnest(array['09','10','11','12']) m
  union all select 'i705', 'T-7', 'Sinov', '2026-05', 1000000, 400000, 'partial';
set local session_replication_role = origin;
truncate zz.k0; insert into zz.k0 select * from zz.kassa();
create or replace function zz.mx(p_kind text, p_year int, p_m text) returns numeric language sql as $$   -- RP-09: shu oydagi o'quv to'lovlari (IN-01, hamma usul)
  select trim_scale(coalesce(sum((a.v -> ((select g.n - 1 from jsonb_array_elements_text(q.j -> 'months') with ordinality g(m, n) where g.m = p_m)::int))::text::numeric), 0))
    from (select zz.js(zz.as('U_DIR', format('select public.fin_matrix(%L, %s)::text', p_kind, p_year))) j) q, jsonb_array_elements(q.j -> 'rows') r, jsonb_each(r -> 'm') a(k, v)
   where r ->> 'dir' = 'in' and r ->> 'articleId' = 'IN-01' $$;
select zz.put('mx0', concat_ws(' ', zz.mx('school', 2025, '2026-07'), zz.mx('school', 2025, '2026-08'), zz.mx('school', 2026, '2026-09')));
select zz.put('J1', zz.old('U_FM', 'man_old_tj1', 'T-6', 700000, 'cash', '2026-07-01') || zz.old('U_FM', 'man_old_tj2', 'T-6', 500000, 'terminal', '2026-08-31')
  || zz.imp('U_FM', 'imp_test08', zz.row('j3', 'T-7', 900000, 'cash', '2026-07-16'), zz.row('j4', 'T-7', 250000, 'bank', '2026-08-14'), zz.row('j5', 'T-7', 10000, 'bank', '2026-06-30')));
select zz.chk('J1 iyul va avgust qabul qilinadi (oynada ham, importda ham), 30.06 — rad', zz.get('J1'), '"day": "2026-07-01".*"day": "2026-08-31".*"day": "2026-07-16".*"day": "2026-08-14".*fin:old_pay_date');
select zz.chk('J2 qarz: eng eski to''lanmagan oydan — yozgi oyda faktura bo''lmasa sentyabrga; eski qarz bo''lsa avval o''sha yopiladi', zz.inv('T-6') || ' | ' || zz.inv('T-7'),
  '^2026-09=1000000/paid 2026-10=200000/partial 2026-11=0/pending .* \| 2026-05=1000000/paid 2026-09=550000/partial 2026-10=0/pending');
select zz.chk('J3 tushum hisoboti — pul tushgan kunda; sentyabrga qo''shilmaydi', zz.rcp('2026-07-01', '2026-08-31') || ' | ' || (zz.rcp('2026-09-01', '2026-09-30') ~ 'tj'),
  '^2026-07-01:man_old_tj1:cash=700000 2026-07-16:man_old_i[a-z0-9]+:cash=900000 2026-08-14:man_old_i[a-z0-9]+:bank=250000 2026-08-31:man_old_tj2:terminal=500000 \| false$');
select zz.chk('J4 RP-09: 2025/2026 ning «yozgi ta''til» ustunlarida; 2026/2027 sentyabri o''zgarmaydi',
  zz.get('mx0') || ' > ' || concat_ws(' ', zz.mx('school', 2025, '2026-07'), zz.mx('school', 2025, '2026-08'), zz.mx('school', 2026, '2026-09'), zz.mx('calendar', 2026, '2026-07')), '^0 0 ([0-9]+) > 1600000 750000 \1 1600000$');
select zz.chk('J5 KASSA O''ZGARMADI: 22 bo''lim aynan avvalgidek, yozgi oy «hujjatsiz naqd»i yo''q', zz.kdiff() || app.kassa_cash_rows('2026-07-01', '2026-08-31', null)::text, '^22 ta bo''lim, farq: yo''q{"n": 0');
select zz.chk('J6 takror: shu oyda shu summa — ogohlantiradi', zz.old('U_DIR', 'man_old_tj6', 'T-6', 700000, 'bank', '2026-07-20'), '"reason": "dup"');
select zz.chk('J7 bekor qilinsa faktura aynan qaytadi', zz.void('U_DIR', 'man_old_tj2', 'xato') || zz.void('U_DIR', 'man_old_tj1', 'xato') || zz.bvoid('U_DIR', 'imp_test08') || zz.inv('T-6') || ' | ' || zz.inv('T-7'),
  '"done": 2.*2026-09=0/pending 2026-10=0/pending .* \| 2026-05=400000/partial 2026-09=0/pending');

-- ---------- (G) Yanvar boshi: 29.12 gacha ochiq; davr qulfi ----------
select zz.clock('2027-01-02 10:00+05');
select zz.chk('G1 02.01 da: 29.12 qabul, 30.12 rad', zz.old('U_DIR', 'man_old_tg1', 'T-1', 111000, 'cash', '2026-12-29') || zz.old('U_DIR', 'man_old_tg2', 'T-1', 111500, 'cash', '2026-12-30'),
  '"day": "2026-12-29".*ERR 22023 \[fin:old_pay_date\]');
select zz.chk('G2 qoldiq o''sha-o''sha', trim_scale(app.kassa_desk_balance('main'))::text, '^6000000$');
update public.fin_org set "lockedThrough" = '2026-12-31' where id = 'main';
select zz.chk('G3 davr yopilgach kiritish ham, bekor qilish ham rad', zz.old('U_DIR', 'man_old_tg3', 'T-1', 112000, 'cash', '2026-11-20') || ' / ' || zz.void('U_DIR', 'man_old_tg1', 'xato'),
  '^ERR 42501 \[fin:locked\].*/ ERR 42501 \[fin:locked\]');
select zz.chk('G4 rad etilganda hech narsa yozilmagan', (select count(*) from public.payments where id = 'man_old_tg3') || ':' || (select status from public.payments where id = 'man_old_tg1'), '^0:applied$');
update public.fin_org set "lockedThrough" = null where id = 'main';
set local session_replication_role = replica;
insert into public.gl_openings (id, "glStart", "createdBy") values ('gop_1', '2027-01-01', 'U_DIR');
set local session_replication_role = origin;
select zz.chk('G5 boshlang''ich qoldiq tuzilgach kiritish va bekor qilish rad', zz.old('U_DIR', 'man_old_tg5', 'T-1', 113000, 'cash', '2026-11-20') || ' / ' || zz.void('U_DIR', 'man_old_tg1', 'xato'),
  '^ERR P0001 \[fin:old_pay_closed\].*/ ERR P0001 \[fin:old_pay_closed\]');

select zz.chk('G6 import ham: qatorlar rad, oyna «yopilgan» deb biladi; bekor qilish ham o''zgartirmaydi', zz.imp('U_DIR', 'imp_test07', zz.row('d1', 'T-5', 114000, 'cash', '2026-11-20'))
  || (zz.js(zz.as('U_DIR', 'select public.fin_old_pay_site()::text')) ->> 'closed') || zz.bvoid('U_DIR', 'imp_test05'), '"hint": "fin:old_pay_closed".*true.*"done": 0');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  (olindi: ' || coalesce(left(got, 700), '<null>') || ' ; kutilgan: ' || pat || ')' end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
