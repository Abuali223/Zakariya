-- =====================================================================
-- test-kassa-month-report.sql — moliya reliz 61: kassirning oylik hisoboti (RP-23, kassa_month_report) va istalgan kunning kunlik
--   hisoboti (RP-02, kassa_day_book) sinovi:
--   (S) tuzilma: SECURITY DEFINER, search_path, barqaror (o'qish), huquqlar — anon yo'q, authenticated va server (service_role) bor;
--   (M) oy hisoboti = KO-3 (kassa_journal) va RP-08 (kassa_matrix): oy boshi, kirim, chiqim, oy oxiri, hujjatlar soni, qoldiqlar mosligi;
--       kun qatorlari = kun varag'i (kassa_day_book: KO-4 / RP-02 manbai) — yopilgan, tekshirilgan va ochiq kun; kunlar yig'indisi = oy jami;
--       statiya va operatsiya bo'yicha jamlar = oy jami; ichki o'tkazmalar; kassir ismlari, yopilgan vaqti, Z-hisobot (kim kiritgani — yo'q);
--   (W) ogohlantirishlar: yopilmagan o'tgan kun, kamomad (yopishda) va ortiqcha (smena topshirishda), qabul qilinmagan smena topshirish,
--       tekshirilmagan kun, Z-hisobot, qarorsiz kamomad; hammasi hal qilingach — faqat haqiqiy farqlar va Z qoladi;
--   (G) rollar: kassir, Moliya menejeri, buxgalter, Direktor (FD-28 «masked» — faylda kassir ismi faqat Direktorga), server (cron); o'qituvchi
--       va mehmon — rad; noto'g'ri oy, kassa, kelajakdagi oy — rad;
--   (T) sinov kassasi alohida (isTest, Z-hisobot yo'q); (E) bo'sh oy (ishga tushishdan oldin);
--   (D) kunlik hisobot (kassa_day_book) — «Kassa» ro'yxatidagi 31 kundan eski kun uchun ham (kassir, buxgalter).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-kassa-month-report.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov ismlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.cash_docs) then
    raise exception 'test-kassa-month-report.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
-- p_uid: foydalanuvchi (authenticated); null — mehmon (anon); '#service' — server (service_role, cron kabi: foydalanuvchisiz)
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' when p_uid = '#service' then '{"role":"service_role"}'
                                                else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; elsif p_uid = '#service' then execute 'set local role service_role'; else execute 'set local role authenticated'; end if;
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
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create table if not exists zz.v (k text primary key, v text);
truncate zz.res; truncate zz.v;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.put(p_k text, p_v text) returns text language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; return p_v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.id(p_k text) returns text language sql as $$ select zz.js(v) ->> 'id' from zz.v where k = p_k $$;
-- JSON javobdan maydon; javob xato matni bo'lsa — matnning o'zi (tekshiruv ERR bilan to'xtamaydi, FAIL bo'lib ko'rinadi)
create or replace function zz.f(p text, variadic p_path text[]) returns text language sql as $$
  select case when p ~ '^\s*\{' and zz.js(p) is not null then (zz.js(p) #>> p_path) else left(coalesce(p, '<null>'), 300) end $$;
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
-- Qo'lda naqd o'quv to'lovi: (uid, payId, o'quvchi, summa, to'lovchi, fiskal chek №)
create or replace function zz.tui(p_uid text, p_id text, p_sid text, p_amount numeric, p_payer text, p_fiscal text) returns text language sql as $$
  select zz.as(p_uid, format('select public.record_manual_payment(%L, %L, %s, %L, null, %L, %L, %L, null, %L::jsonb)::text',
                             p_id, p_sid, p_amount, 'cash', '', '', p_payer, jsonb_build_object('fiscalNo', p_fiscal)::text)) $$;
-- Oy hisoboti (kim nomidan, kassa, oy) va kun varag'i (Moliya menejeri nomidan)
create or replace function zz.mr(p_uid text, p_desk text, p_month text) returns text language sql as $$
  select zz.as(p_uid, format('select public.kassa_month_report(%L, %L)::text', p_desk, p_month)) $$;
create or replace function zz.book(p_desk text, p_day text) returns jsonb language sql as $$
  select zz.js(zz.as('U_FM', format('select public.kassa_day_book(%L, %L)::text', p_desk, p_day))) $$;
create or replace function zz.jr(p_desk text, p_from text, p_to text) returns jsonb language sql as $$
  select zz.js(zz.as('U_FM', format('select public.kassa_journal(%L, %L, %L)::text', p_desk, p_from, p_to))) $$;
create or replace function zz.n(p jsonb) returns text language sql as $$ select trim_scale((p #>> '{}'::text[])::numeric)::text $$;
-- kun qatori: «kun:holat:boshi:kirim:chiqim:oxiri:sanalgan:farq:K/Ch/bekor:Z ok»
create or replace function zz.dayrow(p jsonb) returns text language sql as $$
  select (p ->> 'day') || ':' || (p ->> 'status') || ':' || trim_scale((p ->> 'opening')::numeric) || ':' || trim_scale((p ->> 'in')::numeric) || ':' || trim_scale((p ->> 'out')::numeric)
      || ':' || trim_scale((p ->> 'closing')::numeric) || ':' || coalesce(trim_scale((p ->> 'counted')::numeric)::text, '-') || ':' || coalesce(trim_scale((p ->> 'diff')::numeric)::text, '-')
      || ':' || (p ->> 'nIn') || '/' || (p ->> 'nOut') || '/' || (p ->> 'voids') || ':' || coalesce(p -> 'z' ->> 'ok', '-') $$;

-- ---------- Urug' (triggerlarsiz; to'qima ma'lumot) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_KAS2','k2@x','Sinov Kassir Ikki','kassir','active','[]'),
  ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'), ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1','T-1','Sinov A',5,'A','uz','',1,'[]'), ('s2','T-2','Sinov B',5,'A','uz','',2,'[]');
insert into public.staff (id, "staffId", name, position) values ('st1','IQX-T1','Sinov Zavxoz','Zavxoz');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status) values
  ('ia','T-1','Sinov A','2027-01',1000000,0,'pending'), ('ib','T-2','Sinov B','2027-01',1000000,0,'pending');
insert into public.fin_counterparties (id, kind, name, stir, active) values
  ('cp_bank','bank','Sinov Bank','',true), ('cp_sup','supplier','Sinov Ta''minot MChJ','',true);
set local session_replication_role = origin;
select zz.clock('2027-01-04 10:00+05');

-- ---------- (S) tuzilma va huquqlar ----------
select zz.chk('S1 kassa_month_report: SECURITY DEFINER, search_path bilan, barqaror (faqat o''qiydi); bitta ta''rif',
  (select count(*) || ':' || bool_and(p.prosecdef) || ':' || bool_and(p.provolatile = 's') || ':' || bool_and(array_to_string(p.proconfig, ',') ~ 'search_path=')
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'kassa_month_report'), '^1:true:true:true$');
select zz.chk('S2 huquq: mehmon (anon) — yo''q; kirgan foydalanuvchi — bor (ichida kassa_reader tekshiriladi); server (service_role, cron) — bor',
  (select has_function_privilege('anon', 'public.kassa_month_report(text, text)', 'execute') || ':' || has_function_privilege('authenticated', 'public.kassa_month_report(text, text)', 'execute')
       || ':' || has_function_privilege('service_role', 'public.kassa_month_report(text, text)', 'execute')), '^false:true:true$');

-- ---------- Kassa ishga tushadi; 1-kun (04.01.2027, dushanba) ----------
select zz.chk('N1 ishga tushirish: boshlang''ich qoldiq 2 000 000; sinov kassasi — 100 000',
  left(zz.as('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":"2027-01-04","t1":1000000,"l1":200000,"cashLimit":3000000,"orgCashMax":1000000000}')::text$q$), 0)
  || zz.f(zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":2000000,"startDay":"2027-01-04"}')::text$q$), 'ok')
  || ':' || zz.f(zz.as('U_DIR', $q$select public.kassa_opening_set('{"desk":"sinov","amount":100000,"startDay":"2027-01-04"}')::text$q$), 'ok'), '^true:true$');
select zz.put('P1', zz.tui('U_KAS', 'man_mr_0001', 'T-1', 600000, 'Sinov Ota', '111'));
select zz.put('P2', zz.tui('U_KAS', 'man_mr_0002', 'T-2', 400000, 'Sinov Ona', '112'));
select zz.put('K3', zz.rpc('U_KAS', 'kassa_receipt', '{"op":"in_bank","amount":1000000,"partyType":"bank","partyId":"cp_bank","basis":"Chek № 12, 04.01.2027","clientRef":"mr-k3-0001"}'));
select zz.put('C1', zz.rpc('U_KAS', 'kassa_payout_request', '{"op":"out_expense","amount":300000,"partyType":"counterparty","partyId":"cp_sup","basis":"Hisob-faktura № 5","clientRef":"mr-c1-0001","lines":[{"articleId":"EX-32","amount":200000},{"articleId":"EX-07","amount":100000}]}'));
select zz.put('C1p', left(zz.appr('U_FM', zz.id('C1')), 0) || zz.pay('U_KAS', zz.id('C1')));
select zz.put('C2', zz.rpc('U_KAS', 'kassa_payout_request', '{"op":"out_bank","amount":1500000,"partyType":"bank","partyId":"cp_bank","basis":"Inkassatsiya, 04.01.2027","clientRef":"mr-c2-0001"}'));
select zz.put('C2p', left(zz.appr('U_FM', zz.id('C2')), 0) || left(zz.appr('U_DIR', zz.id('C2')), 0) || zz.pay('U_KAS', zz.id('C2')));
select zz.put('C3', zz.rpc('U_KAS', 'kassa_payout_request', '{"op":"out_expense","amount":50000,"partyType":"other","partyName":"Bozor sotuvchisi","noBasis":true,"clientRef":"mr-c3-0001","lines":[{"articleId":"EX-07","amount":50000}]}'));
select zz.put('C3p', left(zz.appr('U_FM', zz.id('C3')), 0) || left(zz.pay('U_KAS', zz.id('C3')), 0) || zz.void('U_KAS', zz.id('C3'), 'Xato kiritilgan'));
select zz.put('T1', zz.rpc('U_KAS', 'kassa_receipt', '{"desk":"sinov","op":"in_other","amount":20000,"partyType":"counterparty","partyId":"cp_sup","articleId":"IN-06","basis":"Sinov hujjati","note":"Sinov kassasi","clientRef":"mr-t1-0001"}'));
select zz.chk('H1 1-kun: 3 kirim (o''quv to''lovi ×2, bankdan), 2 chiqim (xarajat, bankka), 1 bekor; qoldiq 2 200 000; sinov kassasida 1 kirim',
  (select count(*) filter (where form = 'KO1' and status = 'posted') || ':' || count(*) filter (where form = 'KO2' and status = 'posted') || ':' || count(*) filter (where status = 'void')
     from public.cash_docs where desk = 'main' and form in ('KO1', 'KO2'))
  || ':' || trim_scale(app.kassa_day_balance('cd_main_2027-01-04')) || ':' || zz.f(zz.get('T1'), 'status') || '/' || zz.f(zz.get('T1'), 'desk'), '^3:2:1:2200000:posted/sinov$');
-- 1-kun yopiladi: 5 000 kamomad; Z-hisobot — fiskal chekli o'quv to'lovlari (1 000 000) bilan mos; Moliya menejeri tekshiradi
select zz.put('CL1', zz.rpc('U_KAS', 'kassa_day_close', '{"desk":"main","day":"2027-01-04","counted":2195000,"z":{"no":"Z-0104","cash":1000000,"card":0}}'));
select zz.put('V1', zz.as('U_FM', $q$select public.kassa_day_verify('main', '2027-01-04', true)::text$q$));
select zz.chk('H2 1-kun yopildi (farq −5 000, kamomad orderi) va tekshirildi; Z mos',
  zz.f(zz.get('CL1'), 'diff') || ':' || zz.f(zz.get('V1'), 'day', 'status') || ':' || zz.f(zz.get('CL1'), 'day', 'z', 'ok'), '^-5000:verified:true$');

-- ---------- 2-kun (05.01): smena topshirishda +3 000 ortiqcha; Z-hisobotsiz yopiladi ----------
select zz.clock('2027-01-05 10:00+05');
select zz.put('K4', zz.rpc('U_KAS', 'kassa_receipt', '{"op":"in_other","amount":50000,"partyType":"other","partyName":"Sinov Mehmon","articleId":"IN-06","basis":"Tilxat, 05.01.2027","note":"Yo''qolgan kitob uchun","fiscalNo":"FR-M4","clientRef":"mr-k4-0001"}'));
select zz.put('C4', zz.rpc('U_KAS', 'kassa_payout_request', '{"op":"out_accountable","amount":400000,"partyType":"employee","partyId":"staff:st1","basis":"Xo''jalik xaridlari uchun","clientRef":"mr-c4-0001"}'));
select zz.put('C4p', left(zz.appr('U_FM', zz.id('C4')), 0) || zz.pay('U_KAS', zz.id('C4')));
select zz.put('HO1', zz.rpc('U_KAS', 'kassa_handover', format('{"counted":%s,"toUid":"U_KAS2"}', app.kassa_day_balance('cd_main_2027-01-05') + 3000)));
select zz.put('HO1a', zz.as('U_KAS2', format('select public.kassa_handover_accept(%L)::text', zz.js(zz.get('HO1')) #>> '{handover,id}')));
select zz.put('CL2', zz.rpc('U_KAS2', 'kassa_day_close', format('{"desk":"main","day":"2027-01-05","counted":%s}', app.kassa_day_balance('cd_main_2027-01-05'))));
select zz.chk('H3 2-kun: smena qabul qilindi (+3 000 ortiqcha), U_KAS2 farqsiz yopdi (Z-hisobot kiritilmagan)',
  zz.f(zz.get('HO1a'), 'diff') || ':' || zz.f(zz.get('CL2'), 'diff') || ':' || zz.f(zz.get('CL2'), 'day', 'closing') || ':' || zz.f(zz.get('CL2'), 'day', 'z', 'recorded'),
  '^3000:0:1848000:false$');

-- ---------- 3-kun (06.01): o'quv to'lovi; smena topshirish qabul qilinmay qoladi; kun ochiq qoladi ----------
select zz.clock('2027-01-06 10:00+05');
select zz.put('P3', zz.tui('U_KAS2', 'man_mr_0003', 'T-1', 100000, 'Sinov Ota', '113'));
select zz.put('HO2', zz.rpc('U_KAS2', 'kassa_handover', format('{"counted":%s,"toUid":"U_KAS"}', app.kassa_day_balance('cd_main_2027-01-06'))));
select zz.chk('H4 3-kun: qoldiq 1 948 000, smena topshirish kutilmoqda (qabul qilinmagan)',
  trim_scale(app.kassa_day_balance('cd_main_2027-01-06')) || ':' || zz.f(zz.get('HO2'), 'handover', 'status'), '^1948000:pending$');
select zz.clock('2027-01-07 09:00+05');

-- ---------- (M) oy hisoboti = KO-3, RP-08, kun varag'i ----------
select zz.put('R1', zz.mr('U_KAS', 'main', '2027-01'));
select zz.put('J1', zz.jr('main', '2027-01-01', '2027-01-31')::text);
select zz.chk('M1 kassir ko''radi: oy, davr, 31 kun, oy hali tugamagan, ochiq kun bor, asosiy kassa; faylda ism — faqat Direktorga (masked)',
  zz.f(zz.get('R1'), 'ok') || ':' || zz.f(zz.get('R1'), 'month') || ':' || zz.f(zz.get('R1'), 'from') || '…' || zz.f(zz.get('R1'), 'to') || ':' || zz.f(zz.get('R1'), 'nDays')
  || ':' || zz.f(zz.get('R1'), 'ended') || ':' || zz.f(zz.get('R1'), 'hasOpen') || ':' || zz.f(zz.get('R1'), 'desk', 'id') || '/' || zz.f(zz.get('R1'), 'desk', 'isTest')
  || ':' || zz.f(zz.get('R1'), 'masked'),
  '^true:2027-01:2027-01-01…2027-01-31:31:false:true:main/false:true$');
select zz.chk('M2 oy jamlari = KO-3 (kassa_journal): oy boshi 2 000 000, kirim 2 153 000 (6 ta), chiqim 2 205 000 (4 ta), 1 bekor, oy oxiri 1 948 000; mos',
  (select zz.n(r -> 'opening') || ':' || zz.n(r -> 'totals' -> 'in') || '/' || (r -> 'totals' ->> 'nIn') || ':' || zz.n(r -> 'totals' -> 'out') || '/' || (r -> 'totals' ->> 'nOut')
          || ':' || (r -> 'totals' ->> 'voids') || ':' || zz.n(r -> 'closing') || ':' || (r ->> 'balanced') || ':' || zz.n(r -> 'restartAdj')
          || ' = ' || zz.n(j -> 'opening') || ':' || zz.n(j -> 'totals' -> 'in') || '/' || (j -> 'totals' ->> 'nIn') || ':' || zz.n(j -> 'totals' -> 'out') || '/' || (j -> 'totals' ->> 'nOut')
          || ':' || (j -> 'totals' ->> 'voids') || ':' || zz.n(j -> 'closing') || ':' || (j ->> 'balanced') || ':' || zz.n(j -> 'restartAdj')
          || ' | ' || (r -> 'totals' ->> 'firstKo1') || '-' || (r -> 'totals' ->> 'lastKo1') || '/' || (r -> 'totals' ->> 'firstKo2') || '-' || (r -> 'totals' ->> 'lastKo2')
     from (select zz.js(zz.get('R1')) r, zz.js(zz.get('J1')) j) q),
  '^2000000:2153000/6:2205000/4:1:1948000:true:0 = 2000000:2153000/6:2205000/4:1:1948000:true:0 \| 1-6/1-5$');
select zz.chk('M3 kun qatorlari: 04.01 tekshirilgan (kamomad −5 000, Z mos), 05.01 yopilgan (smena +3 000 — kirimda, Z kiritilmagan), 06.01 ochiq (joriy qoldiq)',
  (select string_agg(zz.dayrow(x), ' | ' order by x ->> 'day') from jsonb_array_elements(zz.js(zz.get('R1')) -> 'days') x),
  '^2027-01-04:verified:2000000:2000000:1805000:2195000:2195000:-5000:3/3/1:true \| 2027-01-05:closed:2195000:53000:400000:1848000:1848000:0:2/1/0:false \| 2027-01-06:open:1848000:100000:0:1948000:-:-:1/0/0:-$');
select zz.chk('M4 kun qatori = kun varag''i (kassa_day_book — KO-4 / RP-02 manbai): har kunda kun boshi, kirim, chiqim, kun oxiri, sanalgan va farq bir xil',
  (select string_agg((x ->> 'day') || '=' || ((x ->> 'opening')::numeric = (b -> 'day' ->> 'opening')::numeric
            and (x ->> 'in')::numeric = coalesce((b -> 'day' ->> 'receipts')::numeric, (b -> 'day' ->> 'receiptsLive')::numeric)
            and (x ->> 'out')::numeric = coalesce((b -> 'day' ->> 'payouts')::numeric, (b -> 'day' ->> 'payoutsLive')::numeric)
            and (x ->> 'closing')::numeric = coalesce((b -> 'day' ->> 'closing')::numeric, (b -> 'day' ->> 'balance')::numeric)
            and (x ->> 'counted') is not distinct from (b -> 'day' ->> 'counted') and (x ->> 'diff') is not distinct from (b -> 'day' ->> 'diff'))::text, ',' order by x ->> 'day')
     from jsonb_array_elements(zz.js(zz.get('R1')) -> 'days') x cross join lateral (select zz.book('main', x ->> 'day') as b) bb),
  '^2027-01-04=true,2027-01-05=true,2027-01-06=true$');
select zz.chk('M5 kunlar yig''indisi = oy jami (kirim, chiqim, hujjatlar soni, bekor qilinganlar)',
  (select (sum((x ->> 'in')::numeric) = (r -> 'totals' ->> 'in')::numeric and sum((x ->> 'out')::numeric) = (r -> 'totals' ->> 'out')::numeric
           and sum((x ->> 'nIn')::int) = (r -> 'totals' ->> 'nIn')::int and sum((x ->> 'nOut')::int) = (r -> 'totals' ->> 'nOut')::int
           and sum((x ->> 'voids')::int) = (r -> 'totals' ->> 'voids')::int)::text
     from (select zz.js(zz.get('R1')) r) q cross join lateral jsonb_array_elements(r -> 'days') x group by r), '^true$');
select zz.chk('M6 statiya bo''yicha = RP-08 (kassa_matrix) qatorlari jamlari; shakl bo''yicha jami = oy kirim / chiqimi; ichki o''tkazmalar belgilangan va = matritsa',
  (select (select string_agg((a ->> 'form') || '/' || coalesce(a ->> 'articleId', '-') || '=' || zz.n(a -> 'amount'), ',' order by a ->> 'form', a ->> 'articleId') from jsonb_array_elements(r -> 'byArticle') a)
          || ' # ' || (select string_agg((m2 ->> 'form') || '/' || coalesce(m2 ->> 'articleId', '-') || '=' || zz.n(m2 -> 'total'), ',' order by m2 ->> 'form', m2 ->> 'articleId') from jsonb_array_elements(m -> 'rows') m2)
          || ' | ' || ((select sum((a ->> 'amount')::numeric) from jsonb_array_elements(r -> 'byArticle') a where a ->> 'form' = 'KO1') = (r -> 'totals' ->> 'in')::numeric
                   and (select sum((a ->> 'amount')::numeric) from jsonb_array_elements(r -> 'byArticle') a where a ->> 'form' = 'KO2') = (r -> 'totals' ->> 'out')::numeric)::text
          || ' | ' || (select string_agg((a ->> 'form') || '/' || (a ->> 'articleId'), ',' order by a ->> 'form') from jsonb_array_elements(r -> 'byArticle') a where (a ->> 'transfer')::boolean)
          || ' | ' || zz.n(r -> 'totals' -> 'transferIn') || '/' || zz.n(r -> 'totals' -> 'transferOut') || '=' || zz.n(m -> 'transferIn') || '/' || zz.n(m -> 'transferOut')
     from (select zz.js(zz.get('R1')) r, zz.js(zz.as('U_FM', $q$select public.kassa_matrix('main', '2027-01')::text$q$)) m) q),
  '^([^#]+) # \1 \| true \| KO1/OP-01,KO2/OP-02 \| 1000000/1500000=1000000/1500000$');
select zz.chk('M7 operatsiya bo''yicha: soni va summasi (bekor qilingan kirmaydi); shakl bo''yicha jami = oy kirim / chiqimi; nomlari bilan',
  (select string_agg((o ->> 'form') || ' ' || (o ->> 'op') || ' ' || (o ->> 'count') || ' ' || zz.n(o -> 'amount') || case when coalesce(o ->> 'nameUz', '') = '' then ' ?' else '' end, ', ' order by o ->> 'form', o ->> 'op')
          || ' | ' || ((select sum((o ->> 'amount')::numeric) from jsonb_array_elements(r -> 'byOp') o where o ->> 'form' = 'KO1') = (r -> 'totals' ->> 'in')::numeric
                   and (select sum((o ->> 'amount')::numeric) from jsonb_array_elements(r -> 'byOp') o where o ->> 'form' = 'KO2') = (r -> 'totals' ->> 'out')::numeric)::text
     from (select zz.js(zz.get('R1')) r) q cross join lateral jsonb_array_elements(r -> 'byOp') o group by r),
  '^KO1 in_bank 1 1000000, KO1 in_other 1 50000, KO1 in_surplus 1 3000, KO1 in_tuition 3 1100000, KO2 out_accountable 1 400000, KO2 out_bank 1 1500000, KO2 out_expense 1 300000, KO2 out_shortage 1 5000 \| true$');
select zz.chk('M8 kunlar soni va sanash farqlari: 3 kun (yopilgan 1, tekshirilgan 1, ochiq 1); kamomad 5 000 (yopishda), ortiqcha 3 000 (smenada)',
  (select (t ->> 'days') || ':' || (t ->> 'closedDays') || ':' || (t ->> 'verifiedDays') || ':' || (t ->> 'openDays') || ':' || zz.n(t -> 'shortage') || ':' || zz.n(t -> 'surplus')
     from (select zz.js(zz.get('R1')) -> 'totals' t) q), '^3:1:1:1:5000:3000$');
select zz.chk('M9 ismlar va vaqt: kassa egasi, yopgan, tekshirgan — amal paytidagi ismlar; yopilgan kunda vaqt bor, ochiq kunda — yo''q; smena farqi kun qatorida',
  (select string_agg((x ->> 'day') || '=' || coalesce(x ->> 'cashierName', '-') || '/' || coalesce(x ->> 'closedByName', '-') || '/' || coalesce(x ->> 'verifiedByName', '-')
                     || '/' || (x ->> 'closedAt' is not null)::text || '/' || (x -> 'handoverDiffs')::text, ' | ' order by x ->> 'day')
     from jsonb_array_elements(zz.js(zz.get('R1')) -> 'days') x),
  '^2027-01-04=Sinov Kassir/Sinov Kassir/Sinov Moliyachi/true/\[\] \| 2027-01-05=Sinov Kassir Ikki/Sinov Kassir Ikki/-/true/\[3000\] \| 2027-01-06=Sinov Kassir Ikki/-/-/false/\[\]$');
select zz.chk('M10 Z-hisobot kun qatorida: raqami va solishtiruv (04.01 — mos), kiritilmagan (05.01); kim kiritgani va vaqti chiqmaydi',
  (select string_agg((x ->> 'day') || '=' || coalesce(x -> 'z' ->> 'no', '-') || '/' || coalesce(x -> 'z' ->> 'recorded', '-') || '/' || coalesce(x -> 'z' ->> 'ok', '-'), ' | ' order by x ->> 'day')
          || ' | ' || (position('byUid' in r::text) = 0 and position('"at"' in r::text) = 0 and position('U_KAS' in r::text) = 0)::text
     from (select zz.js(zz.get('R1')) r) q cross join lateral jsonb_array_elements(r -> 'days') x group by r),
  '^2027-01-04=Z-0104/true/true \| 2027-01-05=-/false/false \| 2027-01-06=-/false/- \| true$');

-- ---------- (W) ogohlantirishlar ----------
select zz.chk('W1 ogohlantirishlar: yopilmagan o''tgan kun (06.01), kamomad (04.01, yopishda 5 000), ortiqcha (05.01, smenada 3 000), qabul qilinmagan smena (06.01), tekshirilmagan (05.01), Z (05.01), qarorsiz kamomad (1 ta, 5 000)',
  (select string_agg((w ->> 'code') || '/' || (w ->> 'level') || '/' || (w ->> 'n') || coalesce('/' || (w -> 'days')::text, '')
                     || coalesce('/' || (select string_agg((i ->> 'day') || ':' || (i ->> 'kind') || ':' || zz.n(i -> 'amount'), ';') from jsonb_array_elements(w -> 'items') i), '')
                     || coalesce('/' || zz.n(w -> 'sum'), ''), ' | ' order by o)
     from jsonb_array_elements(zz.js(zz.get('R1')) -> 'warnings') with ordinality x(w, o)),
  '^unclosed/bad/1/\["2027-01-06"\] \| shortage/bad/1/2027-01-04:close:5000/5000 \| surplus/warn/1/2027-01-05:handover:3000/3000 \| handover/bad/1/\["2027-01-06"\] \| unverified/warn/1/\["2027-01-05"\] \| z/warn/1/\["2027-01-05"\] \| undecided/warn/1/5000$');

-- ---------- (G) rollar va kirish ----------
select zz.chk('G1 o''qituvchi va mehmon — rad; Moliya menejeri va buxgalter — ismsiz fayl belgisi (masked), Direktor — to''liq; jamlari bir xil',
  left(zz.mr('U_TCH', 'main', '2027-01'), 9) || ' | ' || left(zz.mr(null, 'main', '2027-01'), 9)
  || ' | ' || zz.f(zz.mr('U_FM', 'main', '2027-01'), 'masked') || ':' || zz.f(zz.mr('U_ACC', 'main', '2027-01'), 'masked') || ':' || zz.f(zz.mr('U_DIR', 'main', '2027-01'), 'masked')
  || ' | ' || ((zz.js(zz.mr('U_DIR', 'main', '2027-01')) - 'masked') = (zz.js(zz.get('R1')) - 'masked')
               and (zz.js(zz.mr('U_ACC', 'main', '2027-01')) - 'masked') = (zz.js(zz.get('R1')) - 'masked'))::text,
  '^ERR 42501 \| ERR 42501 \| true:true:false \| true$');
select zz.chk('G2 server (service_role — Telegram cron, foydalanuvchisiz): o''qiydi, ismsiz emas; kassirnikiga teng',
  zz.f(zz.mr('#service', 'main', '2027-01'), 'masked') || ':' || ((zz.js(zz.mr('#service', 'main', '2027-01')) - 'masked') = (zz.js(zz.get('R1')) - 'masked'))::text, '^false:true$');
select zz.chk('G3 noto''g''ri oy (13-oy, qisqa yil, bo''sh), noto''g''ri kassa, hali boshlanmagan oy — rad',
  zz.mr('U_FM', 'main', '2027-13') || ' | ' || zz.mr('U_FM', 'main', '27-01') || ' | ' || zz.mr('U_FM', 'main', null) || ' | ' || zz.mr('U_FM', 'nokassa', '2027-01')
  || ' | ' || zz.mr('U_FM', 'main', '2027-02'),
  '^ERR 22023 \[kassa:bad_input\].* \| ERR 22023 \[kassa:bad_input\].* \| ERR 22023 \[kassa:bad_input\].* \| ERR 22023 \[kassa:bad_desk\].* \| ERR 22023 \[kassa:bad_input\] Oy noto''g''ri: bu oy hali boshlanmagan$');
select zz.chk('G4 kassa nomi berilmasa — asosiy kassa', zz.f(zz.mr('U_KAS', '', '2027-01'), 'desk', 'id') || ':' || zz.f(zz.mr('U_KAS', null, '2027-01'), 'totals', 'in'), '^main:2153000$');

-- ---------- (T) sinov kassasi va (E) bo'sh oy ----------
select zz.chk('T1 sinov kassasi alohida: isTest, o''z hujjati (20 000), boshi 100 000; Z-hisobot yuritilmaydi — ogohlantirish faqat yopilmagan kun',
  (select (r -> 'desk' ->> 'isTest') || ':' || zz.n(r -> 'totals' -> 'in') || '/' || (r -> 'totals' ->> 'nIn') || ':' || zz.n(r -> 'opening') || ':' || zz.n(r -> 'closing')
          || ':' || (r -> 'days' -> 0 -> 'z' ->> 'applies') || ':' || (select string_agg(w ->> 'code', ',') from jsonb_array_elements(r -> 'warnings') w)
     from (select zz.js(zz.mr('U_FM', 'sinov', '2027-01')) r) q), '^true:20000/1:100000:120000:false:unclosed$');
select zz.chk('T2 asosiy kassa hisobotida sinov hujjati yo''q (kirim — faqat asosiy kassa orderlari)',
  ((zz.js(zz.get('R1')) -> 'totals' ->> 'in')::numeric = (select sum(amount) from public.cash_docs where desk = 'main' and form = 'KO1' and status = 'posted'))::text
  || ':' || (select count(*) from jsonb_array_elements(zz.js(zz.get('R1')) -> 'days') x where x ->> 'id' like 'cd_sinov%'), '^true:0$');
select zz.chk('E1 bo''sh oy (kassa ishga tushishidan oldin): kunlar yo''q, jamlar 0, qoldiq 0, mos, ogohlantirish yo''q, oy tugagan',
  (select jsonb_array_length(r -> 'days') || ':' || zz.n(r -> 'totals' -> 'in') || ':' || zz.n(r -> 'totals' -> 'out') || ':' || zz.n(r -> 'opening') || ':' || zz.n(r -> 'closing')
          || ':' || (r ->> 'balanced') || ':' || jsonb_array_length(r -> 'warnings') || ':' || (r ->> 'ended') || ':' || jsonb_array_length(r -> 'byArticle') || ':' || (r ->> 'nDays')
     from (select zz.js(zz.mr('U_KAS', 'main', '2026-12')) r) q), '^0:0:0:0:0:true:0:true:0:31$');

-- ---------- hammasi hal qilinadi: smena bekor, 3-kun yopiladi, kamomad bo'yicha qaror, kunlar tekshiriladi ----------
select zz.put('HO2c', zz.as('U_KAS2', format('select public.kassa_handover_cancel(%L, %L)::text', zz.js(zz.get('HO2')) #>> '{handover,id}', 'Qabul qiluvchi kelmadi')));
select zz.put('CL3', zz.rpc('U_KAS2', 'kassa_day_close', format('{"desk":"main","day":"2027-01-06","counted":%s}', app.kassa_day_balance('cd_main_2027-01-06'))));
select zz.put('DEC', zz.as('U_DIR', format('select public.kassa_shortage_decide(%L, %L, %L)::text', (select id from public.cash_docs where op = 'out_shortage' and desk = 'main'), 'writeoff', 'Direktor qarori (sinov)')));
select zz.put('V2', zz.as('U_FM', $q$select public.kassa_day_verify('main', '2027-01-05', true, 'Z-hisobot qog''ozda, keyin kiritiladi (sinov)')::text$q$));
select zz.put('V3', zz.as('U_FM', $q$select public.kassa_day_verify('main', '2027-01-06', true, 'Z-hisobot qog''ozda, keyin kiritiladi (sinov)')::text$q$));
select zz.chk('H5 smena bekor qilindi, 3-kun yopildi, kamomad hisobdan chiqarildi, 05.01 va 06.01 tekshirildi',
  zz.f(zz.get('HO2c'), 'handover', 'status') || ':' || zz.f(zz.get('CL3'), 'day', 'status') || ':' || zz.f(zz.get('DEC'), 'ok') || ':' || zz.f(zz.get('V2'), 'day', 'status') || ':' || zz.f(zz.get('V3'), 'day', 'status'),
  '^cancelled:closed:true:verified:verified$');
select zz.clock('2027-02-01 10:00+05');
select zz.put('R2', zz.mr('U_KAS', 'main', '2027-01'));
select zz.put('J2', zz.jr('main', '2027-01-01', '2027-01-31')::text);
select zz.chk('W2 oy tugagach: hammasi tekshirilgan, ochiq kun yo''q; qolgan ogohlantirishlar — haqiqiy farqlar va Z-hisobot (05.01, 06.01); KO-3 bilan mos',
  (select (r ->> 'ended') || ':' || (r ->> 'hasOpen') || ':' || (r -> 'totals' ->> 'verifiedDays') || '/' || (r -> 'totals' ->> 'days')
          || ':' || (select string_agg((w ->> 'code') || coalesce('=' || (w -> 'days')::text, ''), ',' order by o) from jsonb_array_elements(r -> 'warnings') with ordinality x(w, o))
          || ':' || ((r -> 'totals' ->> 'in')::numeric = (j -> 'totals' ->> 'in')::numeric and (r -> 'totals' ->> 'out')::numeric = (j -> 'totals' ->> 'out')::numeric
                     and (r ->> 'closing')::numeric = (j ->> 'closing')::numeric and (r ->> 'opening')::numeric = (j ->> 'opening')::numeric)::text
          || ':' || (r ->> 'balanced') || ':' || zz.n(r -> 'closing')
     from (select zz.js(zz.get('R2')) r, zz.js(zz.get('J2')) j) q),
  '^true:false:3/3:shortage,surplus,z=\["2027-01-05", "2027-01-06"\]:true:true:1948000$');

-- ---------- (D) kunlik hisobot (RP-02) — «Kassa» ro'yxatidagi oxirgi 31 kundan eski kun ham ----------
select zz.clock('2027-03-10 10:00+05');
select zz.chk('D1 65 kundan keyin ham 04.01 kunlik hisoboti (kassa_day_book) — kassir va buxgalter o''qiydi (kun cheklovi yo''q); o''qituvchi — rad',
  (select (b -> 'day' ->> 'status') || ':' || trim_scale((b -> 'day' ->> 'receipts')::numeric) || ':' || jsonb_array_length(b -> 'docs') from (select zz.js(zz.as('U_KAS', $q$select public.kassa_day_book('main', '2027-01-04')::text$q$)) b) q)
  || ' | ' || zz.f(zz.as('U_ACC', $q$select public.kassa_day_book('main', '2027-01-04')::text$q$), 'day', 'day')
  || ' | ' || left(zz.as('U_TCH', $q$select public.kassa_day_book('main', '2027-01-04')::text$q$), 9),
  '^verified:2000000:7 \| 2027-01-04 \| ERR 42501$');
select zz.chk('D2 kassa ochilmagan kun — bo''sh javob (xato emas): kun yo''q', coalesce(zz.f(zz.as('U_KAS', $q$select public.kassa_day_book('main', '2027-01-09')::text$q$), 'day'), '-') || ':'
  || zz.f(zz.as('U_KAS', $q$select public.kassa_day_book('main', '2027-01-09')::text$q$), 'ok'), '^-:true$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  (olindi: ' || coalesce(left(got, 700), '<null>') || ' ; kutilgan: ' || pat || ')' end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
