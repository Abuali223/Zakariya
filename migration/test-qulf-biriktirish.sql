-- =====================================================================
-- test-qulf-biriktirish.sql — davr yopilgandan keyin biriktirilmagan to'lovni o'quvchiga biriktirish (reliz 77; fin-period.sql:
--   app.fin_lock_payments, payments."lateMatchDay"; invoice-guards.sql: assign_payment; split-payment.sql; fin-matrix.sql; fin-gl-opening.sql):
--   (A) qulfdan oldin biriktirish — avvalgidek, belgisiz; yopishdagi ogohlantirish matni; surat va qulf;
--   (B) qulfdan keyin har rol: kassir, g'aznachi, Moliya menejeri, Direktor — mumkin; boshqalar — avvalgidek yo'q; takror bosish; bo'lish;
--   (C) yopiq qoladi: qaytarish, bekor qilish, boshqa o'quvchiga o'tkazish, qayta bo'lish, summa / kanal / kun / holat o'zgarishi;
--   (D) yopilgan oy raqamlari o'zgarmaydi: surat xeshi, kunlik va oylik tushum, kanal solishtiruvi, statiya matritsasi, faktura hisoblanishi,
--       kunlik hisobot, boshlang'ich qoldiq (qayta surat olinsa ham), bosh kitob yozuvlari;
--   (E) uch oy yopilgandan keyin, o'quv yili oxirida bir necha oyning to'lovini birdan biriktirish.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-qulf-biriktirish.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Ism va summalar to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.payments) or exists (select 1 from public.fin_snapshots) then
    raise exception 'test-qulf-biriktirish.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
-- p_def — funksiya egasi nomidan (SECURITY DEFINER ichidagi yozuv kabi: RLS va REST himoyasi yo'q, faqat foydalanuvchi da'vosi)
create or replace function zz.as(p_uid text, p_q text, p_def boolean default false) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' when p_uid = 'SYSTEM' then '{"role":"service_role"}'
                                                else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_def or p_uid = 'SYSTEM' then null; elsif p_uid is null then execute 'set local role anon'; else execute 'set local role authenticated'; end if;
  begin execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint; r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$ begin return p::jsonb; exception when others then return null; end $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$ declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;
create table zz.res (n serial, name text, got text, pat text, ok boolean);
create table zz.v (k text primary key, v text);
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.put(p_k text, p_v text) returns text language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; return p_v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- Taqsimot vaqti jadvalda server soati (now()) bilan qo'yiladi — sinov soatiga keltiramiz (jonli bazada ikkalasi bir xil)
create or replace function zz.vaqt() returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  update public.payment_allocations set "createdAt" = app.fin_now() where "createdAt" = now();
  set local session_replication_role = origin;
end $$;
create or replace function zz.bir(p_uid text, p_pay text, p_sid text) returns text language plpgsql as $$   -- biriktirish: ok/late yoki xato
declare r text := zz.as(p_uid, format('select public.assign_payment(%L, %L)::text', p_pay, p_sid));
begin
  perform zz.vaqt();
  return case when r like '{%' then coalesce(zz.js(r) ->> 'ok', '-') || '/' || coalesce(zz.js(r) ->> 'late', '-') || coalesce('/' || (zz.js(r) ->> 'reason'), '') else left(r, 60) end;
end $$;
create or replace function zz.bol(p_uid text, p_pay text, p_all jsonb) returns text language plpgsql as $$
declare r text := zz.as(p_uid, format('select public.split_payment(%L, %L, %L)::text', p_pay, 'click', p_all));
begin
  perform zz.vaqt();
  return case when r like '{%' then coalesce(zz.js(r) ->> 'ok', zz.js(r) ->> 'dup', '-') || '/' || coalesce(zz.js(r) ->> 'late', '-') || coalesce('/' || (zz.js(r) ->> 'reason'), '') else left(r, 60) end;
end $$;
create or replace function zz.p(p_id text) returns text language sql as $$
  select coalesce("studentId", '') || ':' || coalesce(status, '') || ':' || trim_scale(amount) || ':' || provider || ':' || app.pay_rday("createdAt", "receivedAt", raw) || ':' || coalesce("lateMatchDay"::text, '-')
    from public.payments where id = p_id $$;
create or replace function zz.inv(p_id text) returns text language sql as $$ select status || ':' || trim_scale("paidAmount") || '/' || trim_scale(amount) from public.invoices where id = p_id $$;
create or replace function zz.cr(p_sid text) returns text language sql as $$ select trim_scale(coalesce((select credit from public.student_credit where id = p_sid), 0))::text $$;
-- statiya matritsasi: p_to oyigacha bo'lgan ustunlar (nol bo'lmagan kataklar)
create or replace function zz.mx(p_from text, p_to text) returns text language sql as $$
  select coalesce(string_agg(t.a || ' ' || t.meth || ' ' || t.m || '=' || t.v, ', ' order by t.m, t.a, t.meth), '-')
    from (select r ->> 'dir' || ':' || coalesce(r ->> 'articleId', '?') as a, me.key as meth, x.m ->> (c.i::int - 1) as m, trim_scale((c.v #>> '{}')::numeric) as v
            from (select zz.js(zz.as('U_FM', format('select public.fin_matrix(''calendar'', %s)::text', y))) as j from generate_series(2026, 2027) y) z
            cross join lateral (select z.j -> 'months' as m) x
            cross join lateral jsonb_array_elements(z.j -> 'rows') r
            cross join lateral jsonb_each(r -> 'm') me
            cross join lateral jsonb_array_elements(me.value) with ordinality c(v, i)) t
   where t.v <> 0 and t.m between p_from and p_to $$;
-- Yopilgan davr (p_to kunigacha) hisobotlari — bittada: istalgan raqam o'zgarsa, matn o'zgaradi
create or replace function zz.yopiq(p_to date) returns text language sql as $$
  select concat_ws(E'\n',
    'tushum ' || (select string_agg(r.id || '=' || trim_scale(r.amount) || '@' || r.day || '/' || r.provider, ',' order by r.id, r.day, r.amount) from app.fin_receipts('2026-09-01', p_to) r),
    'kanal ' || zz.as('U_FM', format('select ((public.fin_rc_state(''click'', %L, %L)) - ''today'')::text', greatest(p_to - 60, '2026-12-01'::date), p_to)),
    'matritsa ' || zz.mx('2026-09', to_char(p_to, 'YYYY-MM')),
    'faktura ' || (select string_agg(i.id || '=' || i.month || ':' || i."studentId" || ':' || i.amount || ':' || coalesce(i.discount, 0) || ':' || (i.status = 'canceled'), ',' order by i.id) from public.invoices i where i.month <= to_char(p_to, 'YYYY-MM')),
    'kun ' || (select string_agg(d.d || '=' || (zz.js(zz.as('U_DIR', format('select public.director_daily(%L)::text', d.d))) -> 'payments')::text, ',' order by d.d)
                 from (values ('2026-12-10'), ('2026-12-22')) d(d)),
    'surat ' || (select string_agg(s.id || ':' || s.hash || ':' || (s.hash = encode(sha256(convert_to(s.payload::text, 'UTF8')), 'hex')), ',' order by s.id) from public.fin_snapshots s where s."asOfDay" <= p_to),
    'kitob ' || coalesce((select md5(string_agg(e.id || e.day || l."lineNo" || l.account || l.debit || '/' || l.credit || coalesce(l.analytics::text, ''), ',' order by e.id, l."lineNo"))
                  from public.gl_entries e join public.gl_lines l on l."entryId" = e.id where e.day <= p_to or e.kind = 'opening'), '-')) $$;
-- boshlang'ich qoldiq: hisobvaraq va tahlil bo'yicha sof (qator manbasidan qat'i nazar)
create or replace function zz.qoldiq() returns text language sql as $$
  select string_agg(t.k || '=' || t.s, ' ' order by t.k) from (
    select l.account || ':' || coalesce(l.analytics ->> 'S', l.analytics ->> 'PAY', '-') || coalesce('/' || (l.analytics ->> 'INV'), '') as k, trim_scale(sum(l.debit - l.credit)) as s
      from public.gl_opening_lines l join public.gl_openings o on o.id = l."openingId" where o.status <> 'void' and l.origin <> 'accountant' group by 1 having sum(l.debit - l.credit) <> 0) t $$;
create or replace function zz.gl(p_acc text[]) returns text language sql as $$   -- bosh kitob qoldig'i
  select coalesce(string_agg(t.k || '=' || t.s, ' ' order by t.k), '-') from (
    select l.account || ':' || coalesce(l.analytics ->> 'S', case when l.account = '6390' then l.analytics ->> 'PAY' end, '-') as k, trim_scale(sum(l.debit - l.credit)) as s
      from public.gl_lines l where l.account = any(p_acc) group by 1 having sum(l.debit - l.credit) <> 0) t $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'),
  ('U_GAZ','g@x','Sinov Gaznachi','treasurer','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'), ('U_TCH','t@x','Sinov Muallim','teacher','active','[]'),
  ('U_REC','r@x','Sinov Qabul','reception','active','[]'), ('U_HR','h@x','Sinov HR','hr','active','[]'), ('U_PAR','p@x','Sinov Ota','parent','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses)
  select 's' || g, 'T-' || g, 'Sinov ' || g, 5, 'A', 'uz', '', g, '[]' from generate_series(1, 9) g;
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "grossAmount", "discountParts", "createdAt")
  select 'T-' || g || '__2026-12', 'T-' || g, 'Sinov ' || g, '2026-12', 1000000, 0, 'pending', 1000000, '{}', '2026-12-01 08:00+05' from generate_series(1, 9) g;
update public.invoices set "paidAmount" = 300000, status = 'partial' where id = 'T-9__2026-12';
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "grossAmount", "discountParts", "createdAt") values
  ('T-3__2027-01', 'T-3', 'Sinov 3', '2027-01', 1200000, 0, 'pending', 1200000, '{}', '2026-12-30 08:00+05');   -- yanvar fakturasi: dekabr to'lovining ortig'i shunga o'tadi
update public.cash_desks set "startDay" = '2027-01-02', "openingAmount" = 0 where id = 'main';
insert into public.student_credit (id, "studentId", credit, "updatedAt") values ('T-4', 'T-4', 200000, '2026-12-20 12:00+05');   -- sarflanmagan eski avans
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw, "createdAt", "receivedAt") values
  ('click_p0', '', 'click', 400000, 'unmatched', 'Noma''lum 0', false, '{}', '2026-12-05 10:00+05', '2026-12-05 10:00+05'),
  ('click_p1', '', 'click', 1000000, 'unmatched', 'Noma''lum 1', false, '{}', '2026-12-10 10:00+05', '2026-12-10 10:00+05'),
  ('click_p2', '', 'click', 600000, 'unmatched', 'Noma''lum 2', false, '{}', '2026-12-10 11:00+05', '2026-12-10 11:00+05'),
  ('uzum_p3', '', 'uzum', 1500000, 'unmatched', 'Noma''lum 3', false, '{}', '2026-12-22 10:00+05', '2026-12-22 10:00+05'),
  ('click_p4', '', 'click', 900000, 'unmatched', 'Noma''lum 4', false, '{}', '2026-12-31 23:59:50+05', '2026-12-31 23:59:58+05'),
  ('click_p5', '', 'click', 1000000.40, 'unmatched', 'Noma''lum 5', false, '{}', '2026-12-22 11:00+05', '2026-12-22 11:00+05'),
  ('click_p6', '', 'click', 350000, 'unmatched', 'Noma''lum 6', false, '{}', '2026-12-23 11:00+05', '2026-12-23 11:00+05'),
  ('click_p7', '', 'click', 250000, 'unmatched', 'Noma''lum 7', false, '{}', '2026-12-24 11:00+05', '2026-12-24 11:00+05'),
  ('click_pq', '', 'click', 110000, '', 'Holatsiz', false, '{}', '2026-12-24 12:00+05', null),
  ('click_pp', '', 'click', 120000, 'prepared', 'Tugallanmagan', false, '{}', '2026-12-24 13:00+05', null),
  ('click_ok', 'T-9', 'click', 300000, 'applied', 'Sinov Ota', true, '{}', '2026-12-15 10:00+05', '2026-12-15 10:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode, "createdAt") values
  ('a_ok', 'click_ok', null, 'T-9', 'T-9__2026-12', '2026-12', 300000, 0, '4010', 'click', 'exact', '2026-12-15 10:00+05');
insert into public.config (id) values ('finance') on conflict (id) do nothing;
set local session_replication_role = origin;

-- ---------- (A) qulfdan oldin, qulf va surat ----------
select zz.clock('2026-12-28 10:00+05');
select zz.chk('A1 davr ochiq: biriktirish avvalgidek — belgi («lateMatchDay») va «late» yo''q', zz.bir('U_KAS', 'click_p0', 'T-8') || ' | ' || zz.p('click_p0') || ' | ' || zz.inv('T-8__2026-12'),
  '^true/- \| T-8:applied:400000:click:2026-12-05:- \| partial:400000/1000000$');
select zz.clock('2027-01-02 09:00+05');
select zz.chk('A2 yopishdagi ogohlantirish: biriktirish keyin ham mumkin, qaytarib bo''lmaydi; soni va jami avvalgidek so''raladi',
  zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true}')::text$q$),
  '^ERR P0001 \[fin:unmatched\] .*: 7 ta, jami 5600000\.4 so.m .*davr yopilgandan keyin ham .*biriktirish mumkin, lekin qaytarib bo.lmaydi.* Baribir yopish uchun izohga «biriktirilmagan: 7 ta»');
select zz.chk('A3 surat va qulf', zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true,"ack":{"unmatched":7,"unmatchedSum":"5600000.4"}}')::text$q$)) ->> 'lockedThrough', '^2026-12-31$');
-- boshlang'ich qoldiq (buxgalter qatori bilan tenglashtirilgan) tasdiqlanadi va yanvar sverkasi yuradi
create or replace function zz.och() returns text language plpgsql as $$
declare v jsonb; v_id text; v_rev text; v_diff numeric; v_ctl jsonb; r text;
begin
  r := zz.as('U_ACC', $q$select public.fin_gl_opening_build('{}')::text$q$); if r like 'ERR%' then return r; end if;
  select id, rev::text into v_id, v_rev from public.gl_openings where status = 'draft';
  select -sum(debit - credit) into v_diff from public.gl_opening_lines where "openingId" = v_id;
  select jsonb_agg(jsonb_build_object('account', x.account, case when x.s > 0 then 'debit' else 'credit' end, abs(x.s))) into v_ctl
    from (select account, sum(debit - credit) s from public.gl_opening_lines where "openingId" = v_id group by 1 having sum(debit - credit) <> 0) x;
  r := zz.as('U_ACC', format('select public.fin_gl_opening_set(%L)::text', jsonb_build_object('id', v_id, 'rev', v_rev::int, 'controls', v_ctl,
         'lines', jsonb_build_array(jsonb_build_object('account', '8710', case when v_diff > 0 then 'debit' else 'credit' end, abs(v_diff)))))); if r like 'ERR%' then return r; end if;
  select rev::text into v_rev from public.gl_openings where id = v_id;
  r := zz.as('U_DIR', format('select public.fin_gl_opening_approve(%L)::text', jsonb_build_object('id', v_id, 'rev', v_rev::int)));
  return case when r like 'ERR%' then r else 'ok' end;
end $$;
savepoint ochilmagan;
select zz.put('OCH', zz.och());
select zz.chk('A4 boshlang''ich qoldiq tasdiqlandi: 6390 — 7 ta biriktirilmagan to''lov', zz.get('OCH') || ' ' || (select count(*) || ':' || trim_scale(sum(credit)) from public.gl_opening_lines where account = '6390'), '^ok 7:5600000\.4$');
select zz.put('Q0', zz.qoldiq());
select zz.put('SV0', (app.fin_gl_sync('test', 'U_ACC', false) ->> 'failed'));
select zz.put('Y0', zz.yopiq('2026-12-31'));

-- ---------- (B) qulfdan keyin biriktirish ----------
select zz.clock('2027-01-12 10:00+05');
select zz.chk('B1 huquq avvalgidek: buxgalter, o''qituvchi, qabulxona, HR, ota-ona, mehmon biriktira olmaydi va bo''la olmaydi; to''lov joyida',
  (select string_agg(coalesce(u, 'mehmon') || '=' || (zz.as(u, $q$select public.assign_payment('click_p1','T-1')::text$q$) like 'ERR 42501%')::text || (zz.as(u, $q$select public.split_payment('click_p1','click','[{"sid":"T-1","amount":1000000}]')::text$q$) like 'ERR 42501%')::text, ',' order by u)
     from unnest(array['U_ACC', 'U_TCH', 'U_REC', 'U_HR', 'U_PAR', null]) u) || ' | ' || zz.p('click_p1'),
  '^U_ACC=truetrue,U_HR=truetrue,U_PAR=truetrue,U_REC=truetrue,U_TCH=truetrue,mehmon=truetrue \| :unmatched:1000000:click:2026-12-10:-$');
select zz.chk('B2 kassir: dekabr to''lovi biriktirildi — 12.01 sanasi bilan; to''lov kuni, summasi, kanali o''zgarmadi; dekabr qarzi yopildi',
  zz.bir('U_KAS', 'click_p1', 'T-1') || ' | ' || zz.p('click_p1') || ' | ' || zz.inv('T-1__2026-12'), '^true/2027-01-12 \| T-1:applied:1000000:click:2026-12-10:2027-01-12 \| paid:1000000/1000000$');
select zz.chk('B3 g''aznachi: qisman to''lov', zz.bir('U_GAZ', 'click_p2', 's2') || ' | ' || zz.p('click_p2') || ' | ' || zz.inv('T-2__2026-12'), '^true/2027-01-12 \| T-2:applied:600000:click:2026-12-10:2027-01-12 \| partial:600000/1000000$');
select zz.chk('B4 Moliya menejeri, Uzum: dekabr qarzidan ortig''i yanvar fakturasiga', zz.bir('U_FM', 'uzum_p3', 'T-3') || ' | ' || zz.p('uzum_p3') || ' | ' || zz.inv('T-3__2026-12') || ' ' || zz.inv('T-3__2027-01') || ' | ' || zz.cr('T-3'),
  '^true/2027-01-12 \| T-3:applied:1500000:uzum:2026-12-22:2027-01-12 \| paid:1000000/1000000 partial:500000/1200000 \| 0$');
select zz.chk('B5 Direktor: 31.12 yarim tunga yaqin tushgan to''lov; o''quvchining eski avansi ham sarflanadi', zz.bir('U_DIR', 'click_p4', 'T-4') || ' | ' || zz.p('click_p4') || ' | ' || zz.inv('T-4__2026-12') || ' | ' || zz.cr('T-4')
  || ' | ' || zz.q($q$select string_agg(coalesce("invoiceId", '-') || ':' || trim_scale("fromCash") || '/' || trim_scale("fromCredit") || ':' || account, ',' order by "invoiceId" nulls last) from public.payment_allocations where "paymentId" = 'click_p4'$q$),
  '^true/2027-01-12 \| T-4:applied:900000:click:2026-12-31:2027-01-12 \| paid:1000000/1000000 \| 100000 \| T-4__2026-12:800000/200000:4010,-:100000/0:6310$');
select zz.chk('B6 takror bosish: ikkinchi marta qo''llanmaydi (o''sha yoki boshqa o''quvchiga)',
  zz.bir('U_KAS', 'click_p1', 'T-1') || ' | ' || zz.bir('U_KAS', 'click_p1', 'T-5') || ' | ' || zz.p('click_p1') || ' | ' || zz.inv('T-1__2026-12') || ':' || zz.cr('T-1') || ' | ' || zz.inv('T-5__2026-12'),
  '^false/-/not-unmatched \| false/-/not-unmatched \| T-1:applied:1000000:click:2026-12-10:2027-01-12 \| paid:1000000/1000000:0 \| pending:0/1000000$');
select zz.chk('B7 bo''lish: yig''indi mos emas yoki o''quvchi yo''q — hech narsa yozilmaydi',
  zz.bol('U_KAS', 'click_p5', '[{"sid":"T-5","amount":500000},{"sid":"T-6","amount":500000}]') || ' | ' || zz.bir('U_KAS', 'click_p5', 'T-404') || ' | ' || zz.p('click_p5'),
  '^false/-/sum-mismatch \| false/-/student-notfound \| :unmatched:1000000\.4:click:2026-12-22:-$');
select zz.chk('B8 aka-uka: bitta to''lov ikki o''quvchiga bo''linadi; ota qator belgilandi, bola qatorlar — bugungi, tushumga qo''shilmaydi',
  zz.bol('U_KAS', 'click_p5', '[{"sid":"T-5","amount":500000},{"sid":"T-6","amount":500000.40}]') || ' | ' || zz.p('click_p5') || ' | ' || zz.inv('T-5__2026-12') || ' ' || zz.inv('T-6__2026-12') || ' | '
  || zz.q($q$select string_agg("studentId" || ':' || trim_scale(amount) || ':' || coalesce("lateMatchDay"::text, '-') || ':' || app.counts_as_receipt(id, status, provider, amount), ',' order by "studentId") from public.payments where id like 'click_p5:s:%'$q$),
  '^true/2027-01-12 \| :split:1000000\.4:click:2026-12-22:2027-01-12 \| partial:500000/1000000 partial:500000\.4/1000000 \| T-5:500000:-:false,T-6:500000\.4:-:false$');
select zz.chk('B9 takror bo''lish — ikkinchi marta qo''llanmaydi', zz.bol('U_KAS', 'click_p5', '[{"sid":"T-5","amount":500000},{"sid":"T-6","amount":500000.40}]') || ' | ' || zz.inv('T-5__2026-12') || ' | ' || (select count(*) from public.payments where id like 'click_p5:s:%'),
  '^true/- \| partial:500000/1000000 \| 2$');

-- ---------- (C) qolgani yopiq ----------
select zz.chk('C1 biriktirilmagan dekabr to''lovini qaytarish (Direktor) va bekor qilish — rad; to''lov joyida',
  left(zz.as('U_DIR', $q$select public.refund_invoice('payment', 'click_p6', 350000, 'Egasi topilmadi', false, '', 'rf_qb_0001')::text$q$), 22) || ' | ' || left(zz.as('U_DIR', $q$select public.fin_pay_cancel('click_p6')::text$q$), 22) || ' | ' || zz.p('click_p6') || ' | ' || (select count(*) from public.refunds),
  '^ERR 42501 \[fin:locked\] \| ERR 42501 \[fin:locked\] \| :unmatched:350000:click:2026-12-23:- \| 0$');
select zz.chk('C2 biriktirilgan to''lovni (qulfdan oldin yoki keyin) boshqa o''quvchiga biriktirish va bo''lish — rad',
  (select string_agg(x || '=' || zz.bir('U_DIR', x, 'T-7') || ',' || zz.bol('U_DIR', x, '[{"sid":"T-7","amount":300000}]'), ' ' order by x) from unnest(array['click_ok', 'click_p2']) x) || ' | ' || zz.p('click_ok') || ' ' || zz.p('click_p2'),
  '^click_ok=false/-/not-unmatched,false/-/not-splittable click_p2=false/-/not-unmatched,false/-/not-splittable \| T-9:applied:300000:click:2026-12-15:- T-2:applied:600000:click:2026-12-10:2027-01-12$');
select zz.chk('C3 funksiya egasi nomidan ham (himoya bazaning o''zida): biriktirilganini boshqa o''quvchiga, biriktirilmagan holatga (o''quvchisiz), «bekor», «qaytarilgan» — rad',
  (select string_agg(left(zz.as('U_DIR', format('with x as (update public.payments set %s where id = %L returning id) select id from x', c, i), true), 22), ' ' order by o)
     from (values (1, 'click_ok', $c$"studentId" = 'T-7'$c$), (2, 'click_p2', $c$"studentId" = 'T-7'$c$), (3, 'click_p2', $c$"studentId" = '', status = 'unmatched'$c$),
                  (4, 'click_p2', $c$status = 'canceled'$c$), (5, 'click_p2', $c$status = 'reversed'$c$), (6, 'click_p5', $c$status = 'canceled'$c$)) v(o, i, c)),
  '^(ERR 42501 \[fin:locked\] ?){6}$');
select zz.chk('C4 biriktirish bahonasida summa, kanal yoki kunni o''zgartirish; holatsiz va tugallanmagan yozuvni «tushum» qilish — rad',
  (select string_agg(left(zz.as('U_DIR', format('with x as (update public.payments set "studentId" = ''T-7'', status = ''applied''%s where id = %L returning id) select id from x', c, i), true), 22), ' ' order by o)
     from (values (1, 'click_p6', ', amount = 1'), (2, 'click_p6', $c$, provider = 'uzum'$c$), (3, 'click_p6', $c$, raw = '{"manual":true,"date":"2026-12-20"}'$c$), (4, 'click_pq', ''), (5, 'click_pp', '')) v(o, i, c))
  || ' | ' || zz.bir('U_KAS', 'click_pq', 'T-7') || ' | ' || zz.bir('U_KAS', 'click_pp', 'T-7') || ' | ' || zz.p('click_p6'),
  '^(ERR 42501 \[fin:locked\] ?){5} \| ERR 42501 \[fin:locked\].* \| false/-/not-unmatched \| :unmatched:350000:click:2026-12-23:-$');
select zz.chk('C5 REST orqali to''g''ridan-to''g''ri biriktirish yo''q (faqat funksiyalar): Direktor — rad, kassir va Moliya menejeri — 0 qator; belgini ham o''zgartirib bo''lmaydi',
  left(zz.as('U_DIR', $q$with x as (update public.payments set "studentId" = 'T-7', status = 'applied' where id = 'click_p6' returning id) select id from x$q$), 22) || ' | '
  || zz.as('U_KAS', $q$with x as (update public.payments set "studentId" = 'T-7', status = 'applied' where id = 'click_p6' returning id) select id from x$q$) || ' | '
  || zz.as('U_FM', $q$with x as (update public.payments set "studentId" = 'T-7', status = 'applied' where id = 'click_p6' returning id) select id from x$q$) || ' | '
  || left(zz.as('U_DIR', $q$with x as (update public.payments set "lateMatchDay" = null where id = 'click_p1' returning id) select id from x$q$), 22) || ' | ' || zz.p('click_p6') || ' ' || zz.p('click_p1'),
  '^ERR 42501 \[pay:direct\] \| <null> \| <null> \| ERR 42501 \[pay:direct\] \| :unmatched:350000:click:2026-12-23:- T-1:applied:1000000:click:2026-12-10:2027-01-12$');
select zz.chk('C6 yopilgan davrga yangi to''lov yozish va dekabr fakturasi summasini o''zgartirish — avvalgidek rad',
  left(zz.as('U_KAS', $q$select public.record_manual_payment('man_qb_0001', 'T-7', 100000, 'bank', '2026-12-31', '', '', 'Sinov', null, null)::text$q$), 22) || ' | '
  || left(zz.as('U_DIR', $q$with x as (update public.invoices set amount = 1 where id = 'T-7__2026-12' returning id) select id from x$q$), 22), '^ERR 42501 \[fin:locked\] \| ERR 42501 \[fin:locked\]$');

-- ---------- (D) yopilgan oy raqamlari ----------
select zz.chk('D1 dekabr hisobotlari (tushum, kanal solishtiruvi, matritsa, faktura hisoblanishi, kunlik hisobot, surat xeshi) biriktirishdan oldingi bilan AYNAN bir xil',
  case when zz.yopiq('2026-12-31') = zz.get('Y0') then 'bir xil ' || length(zz.get('Y0')) else (select string_agg(split_part(a, ' ', 1), ',') from (select unnest(string_to_array(zz.yopiq('2026-12-31'), E'\n')) a except select unnest(string_to_array(zz.get('Y0'), E'\n'))) x) end, '^bir xil [0-9]{3,}$');
select zz.chk('D1b taqqoslash bo''sh emas: har bo''limda ma''lumot bor', (select string_agg(split_part(a, ' ', 1) || ':' || (length(a) > 20 and a !~ 'ERR|<null>')::text, ',') from unnest(string_to_array(zz.get('Y0'), E'\n')) a),
  '^tushum:true,kanal:true,matritsa:true,faktura:true,kun:true,surat:true,kitob:true$');
select zz.chk('D2 matritsa: dekabrda «aniqlanmagan» (OP-16) joyida; yanvarda OP-16 minus, IN-01 plyus — jami 0', zz.mx('2026-12', '2027-01'),
  '^in:IN-01 online 2026-12=700000, in:OP-16 online 2026-12=5600000\.4, in:IN-01 online 2027-01=5000000\.4, in:OP-16 online 2027-01=-5000000\.4$');
select zz.put('SV1', (select (v ->> 'posted') || '/' || (v ->> 'reversed') || '/' || (v ->> 'failed') from (select app.fin_gl_sync('test', 'U_ACC', false) v) x));
select zz.chk('D3 bosh kitob: har biriktirish — 12.01 sanali bitta yozuv (Dt 6390 / Kt 4010, 6310); boshqa yozuvlar o''zgarmadi; ikkinchi sverka — 0 o''zgarish',
  zz.get('SV0') || ' | ' || zz.get('SV1') || ' | ' || (select string_agg(e."sourceId" || '@' || e.day, ',' order by e."sourceId") from public.gl_entries e where e."sourceKind" = 'match') || ' | ' || zz.gl(array['6390'])
  || ' | ' || (select (v ->> 'posted') || '/' || (v ->> 'reversed') from (select app.fin_gl_sync('test', 'U_ACC', false) v) x),
  '^0 \| 5/0/0 \| click_p1@2027-01-12,click_p2@2027-01-12,click_p4@2027-01-12,click_p5@2027-01-12,uzum_p3@2027-01-12 \| 6390:click_p6=-350000 6390:click_p7=-250000 \| 0/0$');
select zz.chk('D4 bosh kitobdagi o''quvchi qarzi va avansi = hozirgi faktura qoldig''i va avans',
  zz.gl(array['4010', '6310']) || ' # ' || (select string_agg(t.k || '=' || t.s, ' ' order by t.k) from (
     select '4010:' || "studentId" as k, trim_scale(sum(amount - "paidAmount")) as s from public.invoices group by 1 having sum(amount - "paidAmount") <> 0
     union all select '6310:' || "studentId", trim_scale(-credit) from public.student_credit where credit <> 0) t), '^(.+) # \1$');
select zz.chk('D5 suratdagi va hozirgi holat: 31.12 surati o''zgarmagan (biriktirilmagan 7 ta), jonli hisob — 2 ta',
  (select s.payload -> 'totals' ->> 'unmatchedCount' from public.fin_snapshots s where s.id = 'fs_20261231_1') || ':' || (app.fin_snapshot_data('2026-12-31') -> 'totals' ->> 'unmatchedCount'), '^7:2$');

select zz.chk('D6 buxgalter ko''rinishida belgi bor (to''lovchi matnisiz)', zz.as('U_ACC', $q$select "lateMatchDay" || ':' || status from public.payments_acc where id = 'click_p1'$q$), '^2027-01-12:applied$');

-- ---------- (E) bir necha oy yopilgan, o'quv yili oxiri ----------
set local session_replication_role = replica;
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw, "createdAt", "receivedAt") values
  ('click_j1', '', 'click', 450000, 'unmatched', 'Noma''lum J', false, '{}', '2027-01-20 10:00+05', '2027-01-20 10:00+05'),
  ('uzum_f1', '', 'uzum', 550000, 'unmatched', 'Noma''lum F', false, '{}', '2027-02-10 10:00+05', '2027-02-10 10:00+05');
set local session_replication_role = origin;
select zz.clock('2027-02-02 10:00+05');
select zz.put('SVj', (app.fin_gl_sync('test', 'U_ACC', false) ->> 'failed'));
select zz.chk('E1 yanvar yopiladi: faqat yangi (yanvar) biriktirilmagan to''lov soni so''raladi', zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2027-01-31","lock":true,"note":"biriktirilmagan: 1 ta"}')::text$q$)) ->> 'lockedThrough', '^2027-01-31$');
select zz.clock('2027-03-02 10:00+05');
select zz.put('SVf', (app.fin_gl_sync('test', 'U_ACC', false) ->> 'failed'));
select zz.chk('E2 fevral yopildi', zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2027-02-28","lock":true,"note":"biriktirilmagan: 1 ta"}')::text$q$)) ->> 'lockedThrough', '^2027-02-28$');
select zz.put('Y2', zz.yopiq('2027-02-28'));
select zz.clock('2027-05-28 15:00+05');
select zz.chk('E3 may oyida uch oyning to''lovi birdan biriktiriladi (biri bo''linadi)',
  zz.bir('U_KAS', 'click_p6', 'T-7') || ' ' || zz.bir('U_FM', 'click_j1', 'T-7') || ' ' || zz.bol('U_GAZ', 'uzum_f1', '[{"sid":"T-2","amount":400000},{"sid":"T-7","amount":150000}]') || ' | '
  || zz.p('click_p6') || ' ' || zz.p('click_j1') || ' ' || zz.p('uzum_f1') || ' | ' || zz.inv('T-7__2026-12') || ' ' || zz.inv('T-2__2026-12'),
  '^true/2027-05-28 true/2027-05-28 true/2027-05-28 \| T-7:applied:350000:click:2026-12-23:2027-05-28 T-7:applied:450000:click:2027-01-20:2027-05-28 :split:550000:uzum:2027-02-10:2027-05-28 \| partial:950000/1000000 paid:1000000/1000000$');
select zz.put('SVm', (select (v ->> 'posted') || '/' || (v ->> 'reversed') || '/' || (v ->> 'failed') from (select app.fin_gl_sync('test', 'U_ACC', false) v) x));
select zz.chk('E4 dekabr, yanvar va fevral hisobotlari hamda bosh kitob yozuvlari biriktirishdan (va sverkadan) keyin ham AYNAN bir xil',
  case when zz.yopiq('2027-02-28') = zz.get('Y2') then 'bir xil' else (select string_agg(left(a, 400), ' ## ') from (select unnest(string_to_array(zz.yopiq('2027-02-28'), E'\n')) a except select unnest(string_to_array(zz.get('Y2'), E'\n'))) x) end, '^bir xil$');
select zz.chk('E5 matritsa: yopilgan oylar joyida, o''tish may oyida', zz.mx('2027-01', '2027-05'),
  '^in:IN-01 online 2027-01=5000000\.4, in:OP-16 online 2027-01=-4550000\.4, in:OP-16 online 2027-02=550000, in:IN-01 online 2027-05=1350000, in:OP-16 online 2027-05=-1350000$');
select zz.chk('E6 bosh kitob: yanvar va fevral tushumi o''z oyida qoldi, o''tish 28.05 da; kanal qoldig''i (5710) o''zgarmadi; faqat p7 biriktirilmagan',
  zz.get('SVj') || zz.get('SVf') || ' | ' || zz.get('SVm') || ' | ' || zz.gl(array['6390']) || ' | ' || (select string_agg(m || '=' || s, ' ' order by m) from (select to_char(e.day, 'MM') m, trim_scale(sum(l.debit - l.credit)) s
     from public.gl_lines l join public.gl_entries e on e.id = l."entryId" where l.account = '5710' group by 1) x) || ' | ' || zz.gl(array['4010', '6310']) || ' # ' || (select string_agg(t.k || '=' || t.s, ' ' order by t.k) from (
     select '4010:' || "studentId" as k, trim_scale(sum(amount - "paidAmount")) as s from public.invoices group by 1 having sum(amount - "paidAmount") <> 0
     union all select '6310:' || "studentId", trim_scale(-credit) from public.student_credit where credit <> 0) t),
  '^00 \| 3/2/0 \| 6390:click_p7=-250000 \| 01=450000 02=550000 05=0 \| (.+) # \1$');
select zz.chk('E7 ma''lumotnoma: to''lov o''zi tushgan kuni bilan chiqadi (bo''lingan qismi ham)',
  (select string_agg((r ->> 'day') || '=' || (r ->> 'amount'), ',' order by r ->> 'day') from jsonb_array_elements(app.fin_cert_parent('T-7', '2026-12-01', '2027-05-31', '') -> 'rows') r), '^2026-12-23=350000,2027-01-20=450000,2027-02-10=150000$');
select zz.chk('E8 Direktor davrni sababi bilan qayta ochsa — eski yo''l (qaytarish) ishlaydi',
  left(zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-20', 'Sinov: qaytarish uchun')::text$q$), 0) || (zz.js(zz.as('U_DIR', $q$select public.refund_invoice('payment', 'click_p7', 250000, 'Egasi topilmadi', false, '', 'rf_qb_0002')::text$q$)) ->> 'ok') || ' ' || zz.p('click_p7'),
  '^true :refunded:250000:click:2026-12-24:-$');

-- ---------- (F) boshlang'ich qoldiq: biriktirishdan keyin qayta surat olinsa ham o'sha ----------
select jsonb_agg(to_jsonb(r) order by n) as zzres from zz.res r \gset
select jsonb_object_agg(k, v) as zzv from zz.v \gset
rollback to savepoint ochilmagan;
insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzres') x where not exists (select 1 from zz.res y where y.n = x.n);
insert into zz.v select key, value from jsonb_each_text(:'zzv') on conflict do nothing;
select setval('zz.res_n_seq', 1000);
select zz.clock('2027-01-12 10:00+05');
select zz.put('F0', zz.bir('U_KAS', 'click_p1', 'T-1') || zz.bir('U_FM', 'uzum_p3', 'T-3') || zz.bir('U_DIR', 'click_p4', 'T-4') || zz.bol('U_KAS', 'click_p5', '[{"sid":"T-5","amount":500000},{"sid":"T-6","amount":500000.40}]'));
select zz.clock('2027-01-14 10:00+05');
select zz.put('F1', zz.och());
select zz.chk('F1 biriktirish boshlang''ich qoldiq tuzilishidan OLDIN bo''lsa ham (1-surat bilan) — qoldiq o''sha', zz.get('F0') || ' ' || zz.get('F1') || ' ' || (zz.qoldiq() = zz.get('Q0'))::text, '^(true/2027-01-12){4} ok true$');
select jsonb_agg(to_jsonb(r) order by n) as zzres from zz.res r \gset
rollback to savepoint ochilmagan;
insert into zz.v select key, value from jsonb_each_text(:'zzv') on conflict do nothing;
select zz.clock('2027-01-12 10:00+05');
select zz.put('F0', zz.bir('U_KAS', 'click_p1', 'T-1') || zz.bir('U_FM', 'uzum_p3', 'T-3') || zz.bir('U_DIR', 'click_p4', 'T-4') || zz.bol('U_KAS', 'click_p5', '[{"sid":"T-5","amount":500000},{"sid":"T-6","amount":500000.40}]'));
select zz.clock('2027-01-14 10:00+05');
select zz.put('F2s', zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31"}')::text$q$)) ->> 'id');
select zz.put('F2', zz.och());
select zz.put('F2q', zz.qoldiq());
select zz.put('F2v', (app.fin_gl_sync('test', 'U_ACC', false) ->> 'failed') || ' ' || zz.gl(array['6390']) || ' | ' || zz.gl(array['4010', '6310']) || ' # ' || (select string_agg(t.k || '=' || t.s, ' ' order by t.k) from (
     select '4010:' || "studentId" as k, trim_scale(sum(amount - "paidAmount")) as s from public.invoices group by 1 having sum(amount - "paidAmount") <> 0
     union all select '6310:' || "studentId", trim_scale(-credit) from public.student_credit where credit <> 0) t));
insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzres') x where not exists (select 1 from zz.res y where y.n = x.n);
select zz.chk('F2 qulfdan keyin biriktirilgach QAYTA surat olinsa ham boshlang''ich qoldiq o''sha (biriktirishdan oldingi holat)', zz.get('F2s') || ' ' || zz.get('F2') || ' ' || case when zz.get('F2q') = zz.get('Q0') then 'bir xil' else zz.get('F2q') || ' <> ' || zz.get('Q0') end, '^fs_20261231_2 ok bir xil$');
select zz.chk('F3 shundan keyin sverka: 6390 — faqat haqiqatan biriktirilmaganlar; o''quvchi qarzi va avansi hozirgi holatga teng', zz.get('F2v'), '^0 6390:click_p2=-600000 6390:click_p6=-350000 6390:click_p7=-250000 \| (.+) # \1$');

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
