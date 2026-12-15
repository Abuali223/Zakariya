-- =====================================================================
-- test-fin-gl-recon.sql — moliya ish rejasi 4-bosqichi, F4.10 (fin-gl-recon.sql) sinovi: hisob solishtiruvlari.
--   (A) huquq va kiritma; (B) mos holat: 5010 = KO-4 (kassa kunlari), 5710 = kanal oyi, 4230 = kassa avansi va karta sarfi,
--   4010 − 6310 = o'quvchi kartochkasi (sverka yozgan faktura va to'lovlar, oldindan to'lov, avans); MC-1 «recon» = ok;
--   (C) farqlar: bosh kitobga kassasiz yozuv, sverka qilinmagan to'lov, sinov kassasi (hujjati bosh kitobga yozilmaydi, kassa kitobi
--       solishtirilmaydi — audit 2026-12-15; begona sinov kaliti — sanalmaydi), FD-28 ismlar; MC-1 xato va
--   qulf sababi «recon»; (D) karta cheki biriktirilgach farq yo'qoladi; joriy oy; (E) kassa qayta ishga tushirish farqi Direktor
--   qo'lda yozuvi bilan bosh kitobga kiradi (audit 2026-12-15, GL-5).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-recon.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-recon.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.raw(p_q text) returns text language plpgsql as $$
declare r text;
begin
  set local session_replication_role = replica;
  execute p_q into r;
  set local session_replication_role = origin;
  return coalesce(r, '<null>');
end $$;
create or replace function zz.auto(p_day date, p_lines text, p_src text) returns text language sql as $$
  select app.fin_gl_insert('auto', p_day, 'Sinov avtomatik yozuvi', p_lines::jsonb, jsonb_build_object('type', 'sinov', 'id', p_src, 'kind', 'post'), null, null) ->> 'id' $$;  -- sverka tegmaydigan manba turi
create or replace function zz.h(p text) returns text language sql as $$ select md5(p) || md5(p || 'x') $$;
-- solishtiruv javobi
create or replace function zz.rc(p_m text default '2027-01', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_recon(%L)::text', case when p_m is null then '{}'::jsonb else jsonb_build_object('month', p_m) end))) $$;
-- bo'lim qisqachasi: kalit=gl/sub[!] ; …  (! — farq, t — sinov)
create or replace function zz.sec(x jsonb, p_s text) returns text language sql as $$
  select coalesce(string_agg((r ->> 'key') || '=' || trim_scale((r ->> 'gl')::numeric) || '/' || trim_scale((r ->> 'sub')::numeric)
                             || case when (r ->> 'diff')::numeric <> 0 then '!' else '' end || case when r ? 'test' then 't' else '' end, ';' order by r ->> 'key'), '-')
    from jsonb_array_elements(x -> 'sections' -> p_s -> 'rows') r $$;
create or replace function zz.mc1(p_m text default '2027-01') returns jsonb language sql as $$
  select i from jsonb_array_elements(zz.js(zz.as('U_ACC', format('select public.fin_gl_close_state(%L)::text', p_m))) -> 'mc1') i where i ->> 'code' = 'recon' $$;
create or replace function zz.rsn(p_m text default '2027-01') returns text language sql as $$
  select coalesce(string_agg(x, ',' order by x), '-')
    from jsonb_array_elements_text(zz.js(zz.as('U_ACC', format('select public.fin_gl_close_state(%L)::text', p_m))) -> 'reasons') x $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.teachers (id, "teacherId", name) values ('t1', 'T001', 'Sinov Ustoz Bir');
insert into public.students (id, name) values ('st1', 'Sinov Bola Bir'), ('st2', 'Sinov Bola Ikki'), ('st3', 'Sinov Bola Uch');
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt") values
  ('cp1', 'supplier', 'Sinov Ta''minotchi', '000000101', true, '2026-12-01 09:00+05');
-- kassa kunlari (KO-4): 10-yanvar 500 000, 12-yanvar avans 100 000 → 400 000; fevralda ochiq kun
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, counted, hash, "closedBy", "closedAt", "openedAt") values
  ('cd_main_2027-01-10', 'main', '2027-01-10', 'closed', 0, 500000, 0, 500000, 500000, 'h1', 'U_KAS', '2027-01-10 18:00+05', '2027-01-10 08:00+05'),
  ('cd_main_2027-01-12', 'main', '2027-01-12', 'closed', 500000, 0, 100000, 400000, 400000, 'h2', 'U_KAS', '2027-01-12 18:00+05', '2027-01-12 08:00+05');
insert into public.cash_days (id, desk, day, status, opening, "openedAt") values ('cd_main_2027-02-02', 'main', '2027-02-02', 'open', 400000, '2027-02-02 08:00+05');
-- hisobdor: avans 100 000 (KO-2), avans hisoboti 60 000 (dalolatnoma)
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyId", "partyName", basis, "noBasis",
                              "clientRef", "postedAt", "postedBy", "postedByName", "createdAt") values
  ('g1', 'main', 'KO2', 'out_accountable', 'posted', 2027, 1, '2027-01-12', 'cd_main_2027-01-12', 100000, 'employee', 'teachers:t1', 'Sinov Ustoz Bir', 'Xo''jalik mollari uchun', false, 'r-g1-0001', '2027-01-12 11:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-12 10:00+05'),
  ('g2', 'main', 'ACT', 'nc_adv_report', 'posted', 2027, 1, '2027-01-20', null, 60000, 'employee', 'teachers:t1', 'Sinov Ustoz Bir', 'Avans hisoboti', false, 'r-g2-0001', '2027-01-20 11:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-20 10:00+05');
insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash, analytics) values
  ('l1', 'g1', 1, '4230', '5010', 100000, 'OP-06', true, '{}'),
  ('l2', 'g2', 1, '9420', '4230', 60000, 'EX-10', false, '{}');
-- fakturalar va to'lovlar: st1 — yanvar 1 000 000, Click 300 000; st2 — fevral fakturasiga (10-fevraldan) Uzum 200 000 oldindan;
--   st3 — terminal 150 000 avans
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('i1', 'st1', 'Sinov Bola Bir', '2027-01', 1000000, 300000, 'partial', '2027-01-01', 1000000, '{}', 0, '2027-01-01 08:00+05'),
  ('i2', 'st2', 'Sinov Bola Ikki', '2027-02', 500000, 200000, 'partial', '2027-02-10', 500000, '{}', 0, '2027-01-20 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p1', 'st1', 'i1', 'click', 300000, 'applied', '', '2027-01-15 10:00+05', null, '2027-01-15 10:00+05'),
  ('p2', 'st2', 'i2', 'uzum', 200000, 'applied', '', '2027-01-20 11:00+05', null, '2027-01-20 11:00+05'),
  ('p3', 'st3', null, 'click', 150000, 'applied', '', '2027-01-21 12:00+05', null, '2027-01-21 12:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('a1', 'p1', null, 'st1', 'i1', '2027-01', 300000, 0, '4010', 'click', 'exact'),
  ('a2', 'p2', null, 'st2', 'i2', '2027-02', 200000, 0, '6310', 'uzum', 'exact'),
  ('a3', 'p3', null, 'st3', null, null, 150000, 0, '6310', 'click', 'exact');
insert into public.student_credit (id, "studentId", credit) values ('st3', 'st3', 150000);
-- korporativ karta: sarf 50 000 (OP-06), chek hali biriktirilmagan
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", active, kind, holder) values
  ('ba2', '22618000000000000002', '00001', 'Sinov bank', 'Korporativ karta', '2027-01-01', true, 'card', 'teachers:t1');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "partyAccount", "counterpartyId", hash, state,
                                   "articleId", "linkSrc", "linkId", "decidedAt") values
  ('bl1', 'ba2', 'imp1', '2027-01-18', 'out', 50000, '01', 'Sinov Do''kon', '', null, zz.h('bl1'), 'done', 'OP-06', null, null, '2027-01-19 09:00+05');
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
select null from zz.auto('2027-01-10', '[{"account":"5010","debit":500000,"articleId":"IN-06","analytics":{"K":"main"}},{"account":"9390","credit":500000,"articleId":"IN-06"}]', 'x1');
select null from zz.sys($x$select app.fin_gl_doc_post('g1')::text$x$);
select null from zz.sys($x$select app.fin_gl_doc_post('g2')::text$x$);
select zz.clock('2027-02-03 10:00+05');
select null from zz.sys($x$select app.fin_gl_sync('test', 'U_ACC', false)::text$x$);

-- ---------- (A) huquq va kiritma ----------
select zz.chk('A1 huquq: buxgalter, Moliya menejeri, Direktor — ha; kassir, mehmon — yo''q',
  (zz.rc() ->> 'month') || ' ' || (zz.rc('2027-01', 'U_FM') ->> 'month') || ' ' || (zz.rc('2027-01', 'U_DIR') ->> 'month') || ' | '
  || zz.as('U_KAS', $x$select public.fin_gl_recon('{}')::text$x$) || ' | ' || zz.as(null, $x$select public.fin_gl_recon('{}')::text$x$),
  '^2027-01 2027-01 2027-01 \| ERR 42501 \[fin:gl_rights\].* \| ERR 42501 .*');
select zz.chk('A2 kiritma: oy berilmasa — o''tgan oy; noto''g''ri oy, boshlanishdan oldin, kelajak, massiv — rad',
  (zz.rc(null) ->> 'month') || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_recon('{"month":"2027-13"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_recon('{"month":"2026-12"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_recon('{"month":"2027-03"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_recon('[]')::text$x$),
  '^2027-01 \| ERR 22023 \[fin:gl_recon_month\].* \| ERR 22023 \[fin:gl_before_start\].* \| ERR 22023 \[fin:gl_future\].* \| ERR 22023 \[fin:bad_input\]');

select zz.clock('2027-01-25 10:00+05');
create temp table zz_a3 as select (zz.rc(null) ->> 'month') as m1;
select zz.clock('2026-12-14 10:00+05');
update zz_a3 set m1 = m1 || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_recon('{}')::text$x$);
select zz.chk('A3 oy berilmasa, bosh kitobning birinchi oyida — shu oy (o''tgan oy boshlanishdan oldin); boshlanishdan oldin — avvalgidek rad',
  (select m1 from zz_a3), '^2027-01 \| ERR 22023 \[fin:gl_before_start\]');
select zz.clock('2027-02-03 10:00+05');

-- ---------- (B) mos holat ----------
select zz.chk('B1 5010 = KO-4: kassa main — bosh kitob 400 000, oy oxirigacha oxirgi yopilgan kun 400 000',
  zz.sec(zz.rc(), 'cash') || ' ' || (zz.rc() #>> '{desks,main}'), '^main=400000/400000 .+$');
select zz.chk('B2 5710 = kanal oyi qoldig''i: Click 450 000 (ikki to''lov), Uzum 200 000',
  zz.sec(zz.rc(), 'ch'), '^click=450000/450000;uzum=200000/200000$');
select zz.chk('B3 4230: hisobdor — kassa avansi 100 000 − hisobot 60 000 + karta sarfi 50 000 (chek yo''q) = 90 000; farqli qator ko''rsatilmaydi',
  (select coalesce(trim_scale(sum(l.debit - l.credit)::numeric)::text, '0') from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
    where l.account = '4230' and l.analytics ->> 'E' = 'teachers:t1' and e.day <= '2027-01-31') || ' ' || zz.sec(zz.rc(), 'acc')
  || ' ' || (zz.rc() #>> '{sections,acc,n}') || ' ' || (zz.rc() #>> '{sections,acc,bad}'), '^90000 - [1-9][0-9]* 0$');
select zz.chk('B4 4010 − 6310 = o''quvchi kartochkasi: farqli qator yo''q; bo''lim qatnashganlar sanog''i 3',
  zz.sec(zz.rc(), 'st') || ' ' || (zz.rc() #>> '{sections,st,n}') || ' ' || (zz.rc() #>> '{sections,st,bad}') || ' ' || (zz.rc() #>> '{sections,st,asOf}'),
  '^- 3 0 2027-02-03$');
select zz.chk('B5 umumiy: ok, farq 0; davr ochiq; FD-28 — buxgalterga ismlar yo''q',
  (zz.rc() ->> 'ok') || ' ' || (zz.rc() ->> 'bad') || ' ' || trim_scale((zz.rc() ->> 'sum')::numeric) || ' ' || (zz.rc() ->> 'period') || ' ' || coalesce(zz.rc() ->> 'names', 'null'),
  '^true 0 0 open null$');
select zz.chk('B6 MC-1 «recon» bandi: ok, qulf darvozasi; sabablarda «recon» yo''q',
  (zz.mc1() ->> 'level') || ' ' || (zz.mc1() ->> 'gate') || ' ' || (zz.mc1() ->> 'n') || ' ' || zz.rsn(), '^ok lock 0 (?!.*recon).*$');

-- ---------- (C) farqlar ----------
-- M1: kassasiz bosh kitob yozuvi 5010 dan 20 000 (kassa kitobida yo'q)
select zz.clock('2027-01-25 10:00+05');
select null from zz.auto('2027-01-25', '[{"account":"9430","debit":20000,"articleId":"EX-49"},{"account":"5010","credit":20000,"articleId":"EX-49","analytics":{"K":"main"}}]', 'x2');
select zz.clock('2027-02-03 10:00+05');
select zz.chk('C1 5010 ≠ KO-4: main 380 000 / 400 000, farq −20 000; ok=false',
  zz.sec(zz.rc(), 'cash') || ' ' || trim_scale((zz.rc() #>> '{sections,cash,rows,0,diff}')::numeric) || ' ' || (zz.rc() ->> 'ok') || ' ' || (zz.rc() ->> 'bad'),
  '^main=380000/400000! -20000 false 1$');
select zz.chk('C2 MC-1: recon = error, sanoq 1, Σ|farq| 20 000; qulf sababi «recon»',
  (zz.mc1() ->> 'level') || ' ' || (zz.mc1() ->> 'n') || ' ' || trim_scale((zz.mc1() ->> 'sum')::numeric) || ' ' || (zz.mc1() #>> '{sections,cash}') || ' | ' || zz.rsn(),
  '^error 1 20000 1 \| .*recon.*$');
-- M2: to'lov kartochkada oshirildi, bosh kitobga tushmadi
select null from zz.raw($x$update public.invoices set "paidAmount" = 350000 where id = 'i1' returning 1$x$);
select zz.chk('C3 o''quvchi: st1 bosh kitob 700 000, kartochka 650 000 — farq 50 000; faqat farqli qator',
  zz.sec(zz.rc(), 'st') || ' ' || (zz.rc() #>> '{sections,st,bad}'), '^st1=700000/650000! 1$');
select zz.chk('C4 FD-28: Direktorga o''quvchi va hisobdor ismlari; buxgalterga yo''q',
  (zz.rc('2027-01', 'U_DIR') #>> '{names,S,st1}') || ' | ' || coalesce(zz.rc() #>> '{names,S,st1}', 'null'), '^Sinov Bola Bir \| null$');
-- M3: sinov kassasi (CT-20; audit 2026-12-15, GL-1): kassir mashq qildi — «Boshqa kirim» 7 000 (kassa kuni yopilgan, KO-4 da 7 000).
--   Hujjat bosh kitobga yozilmaydi, sinov kassasining kassa kitobi solishtirilmaydi (avval C5 uni bosh kitobda kutardi — noto'g'ri edi).
select null from zz.raw($x$insert into public.cash_desks (id, name, "isTest") values ('sinov', 'Sinov kassa', true) on conflict (id) do update set "isTest" = true returning 1$x$);
select null from zz.raw($x$insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, counted, hash, "closedBy", "closedAt", "openedAt") values
  ('cd_sinov_2027-01-26', 'sinov', '2027-01-26', 'closed', 0, 7000, 0, 7000, 7000, 'hs1', 'U_KAS', '2027-01-26 18:00+05', '2027-01-26 08:00+05') returning 1$x$);
select null from zz.raw($x$insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyId", "partyName", basis, "noBasis",
                              "clientRef", "postedAt", "postedBy", "postedByName", "createdAt") values
  ('gs1', 'sinov', 'KO1', 'in_other', 'posted', 2027, 1, '2027-01-26', 'cd_sinov_2027-01-26', 7000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Sinov: boshqa kirim', false,
   'r-gs1-0001', '2027-01-26 11:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-26 10:55+05') returning 1$x$);
select null from zz.raw($x$insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash, analytics) values
  ('ls1', 'gs1', 1, '5010', '9390', 7000, 'IN-06', true, '{}') returning 1$x$);
select zz.chk('C5 sinov kassasi hujjati bosh kitobga yozilmaydi; uning kassa kitobi (7 000) solishtirilmaydi — qator yo''q, farq sanog''i o''zgarmaydi',
  zz.sys($x$select coalesce(app.fin_gl_doc_post('gs1')::text, 'null')$x$) || ' ' || zz.sec(zz.rc(), 'cash') || ' ' || (zz.rc() ->> 'bad')
  || ' ' || (zz.rc() #>> '{sections,cash,bad}'), '^null main=380000/400000! 2 1$');
-- bosh kitobda sinov kassasi kaliti bo'lsa (eski / begona yozuv) — ko'rsatiladi, sanalmaydi
select zz.clock('2027-01-26 10:00+05');
select null from zz.auto('2027-01-26', '[{"account":"5010","debit":7000,"articleId":"IN-06","analytics":{"K":"sinov"}},{"account":"9390","credit":7000,"articleId":"IN-06"}]', 'x3');
select zz.clock('2027-02-03 10:00+05');
select zz.chk('C5b bosh kitobda sinov kassasi kaliti (begona yozuv): qator «t» belgisi bilan, umumiy farq sanog''iga qo''shilmaydi',
  zz.sec(zz.rc(), 'cash') || ' ' || (zz.rc() ->> 'bad') || ' ' || (zz.rc() #>> '{sections,cash,bad}'), '^main=380000/400000!;sinov=7000/0!t 2 1$');

-- ---------- (D) karta cheki, joriy oy ----------
select null from zz.raw($x$insert into public.fin_exp_docs (id, origin, method, date, "counterpartyId", "partyName", "docNo", note, amount, lines, status, "clientRef", "createdAt") values
  ('e1', 'form', 'card', '2027-01-19', 'cp1', 'Sinov Ta''minotchi', '75', 'karta cheki', 50000, '[{"lineNo":1,"articleId":"EX-10","amount":50000,"note":""}]', 'posted', 'ref-e1-00000001', '2027-01-19 12:00+05') returning 1$x$);
select null from zz.raw($x$update public.fin_bank_lines set "linkSrc" = 'exp', "linkId" = 'e1' where id = 'bl1' returning 1$x$);
select null from zz.sys($x$select app.fin_gl_sync('test', 'U_ACC', false)::text$x$);
select zz.chk('D1 karta cheki biriktirildi: 4230 da teachers:t1 farqi yo''q (bosh kitob ham, kartochka ham 40 000)',
  (select coalesce(trim_scale(sum(l.debit - l.credit)::numeric)::text, '0') from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
    where l.account = '4230' and l.analytics ->> 'E' = 'teachers:t1' and e.day <= '2027-01-31') || ' ' || zz.sec(zz.rc(), 'acc'), '^40000 -$');
select zz.chk('D2 joriy oy (fevral): ishlaydi, 5010 = ochiq kun qoldig''i',
  (zz.rc('2027-02') ->> 'to') || ' ' || zz.sec(zz.rc('2027-02'), 'cash'), '^2027-02-28 main=380000/400000!;sinov=7000/0!t$');

-- ---------- (E) kassa qayta ishga tushirish farqi (audit 2026-12-15, GL-5) ----------
--   Kassa 2-fevral kunidan keyin to'xtatildi va 3-fevraldan 900 000 sanab qayta ishga tushirildi (+500 000 — «Д-» dalolatnomasi; u bosh
--   kitobga yozilmaydi). KO-4 qayta ishga tushirish summasini oladi — bosh kitobga uni Direktor qo'lda jurnal bilan kiritadi (pul
--   hisobvarag'i istisnosi), aks holda MC-1 «recon» oy qulfini yo'lsiz to'xtatib turardi.
select null from zz.raw($x$update public.cash_days set status = 'closed', closing = 400000, counted = 400000, hash = 'h3', "closedBy" = 'U_KAS', "closedAt" = '2027-02-02 18:00+05'
  where id = 'cd_main_2027-02-02' returning 1$x$);
select null from zz.raw($x$update public.cash_desks set "restartDay" = '2027-02-03', "restartAmount" = 900000 where id = 'main' returning 1$x$);
select zz.chk('E1 qayta ishga tushirish farqi: KO-4 900 000, bosh kitob 380 000 → Direktor yozuvi (Dt 5010 [K main]) bilan 880 000 (qolgan −20 000 — C1 dagi farq)',
  zz.sec(zz.rc('2027-02'), 'cash') || ' → '
  || coalesce(zz.js(zz.as('U_DIR', format('select public.fin_gl_manual_post(%L)::text', jsonb_build_object('day', '2027-02-03', 'reqId', 'reqRecE1001',
       'reason', 'Sinov: kassa qayta ishga tushirish farqi (Д-dalolatnoma)',
       'lines', jsonb_build_array(jsonb_build_object('account', '5010', 'debit', 500000, 'articleId', 'IN-06', 'analytics', jsonb_build_object('K', 'main')),
                                  jsonb_build_object('account', '9390', 'credit', 500000, 'articleId', 'IN-06')))))) ->> 'ok', 'rad')
  || ' → ' || zz.sec(zz.rc('2027-02'), 'cash'),
  '^main=380000/900000!;sinov=7000/0!t → true → main=880000/900000!;sinov=7000/0!t$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
