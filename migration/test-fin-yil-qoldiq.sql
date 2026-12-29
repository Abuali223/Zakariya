-- =====================================================================
-- test-fin-yil-qoldiq.sql — yil almashishi: 31.12 surati, davr qulfi va bosh kitobning boshlang'ich qoldig'i (fin-period.sql,
--   fin-gl-opening.sql, fin-gl-sync.sql) — amallar qaysi tartibda bo'lishidan qat'i nazar qoldiq 31.12 dagi HAQIQIY holatga teng.
--   Usul: 31-dekabr oxiridagi qarz / avans / aniqlanmagan tushum / maosh qarzi jadvallardan mustaqil olinadi (zz.truth); keyin yanvarda
--   HAQIQIY funksiyalar bilan har xil amal qilinadi, surat shulardan KEYIN (qulf bilan) olinadi va tizim hisoblagan qoldiq solishtiriladi:
--   (A) yanvar fakturasi va unga avans, naqd to'lov (KO-1), Click, qaytarishlar (faktura, avans, biriktirilmagan to'lov; naqd va bank),
--       provayder qaytargan dekabr to'lovi, avans ko'chirish, narxi tushgan dekabr fakturasi, dekabr va noyabr (eski tartib) maoshi;
--   (B) tasdiq va sverkadan keyin bosh kitobdagi har o'quvchi — hozirgi haqiqiy holatga teng (hech narsa ikki marta sanalmaydi);
--   (C) eskirgan surat: kun tugamasdan olingan yoki undan keyin eski davrga yozuv kirgan — tasdiqlanmaydi; yangi surat bilan o'tadi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-yil-qoldiq.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Ma'lumot to'qima. Natija: PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-yil-qoldiq.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.svc(p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  begin
    execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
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
-- sinov bazasida now() — sinov soatiga (jonli bazadagi kabi now() = app.fin_now())
create or replace function zz.restamp() returns trigger language plpgsql as $$
declare j jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end; k text; t timestamptz := now(); f timestamptz := app.fin_now(); ch boolean := false;
begin
  if f = t then return new; end if;
  for k in select a.attname from pg_attribute a where a.attrelid = tg_relid and a.atttypid = 'timestamptz'::regtype and a.attnum > 0 and not a.attisdropped loop
    if (j ->> k) is not null and (j ->> k)::timestamptz = t and (o is null or (o ->> k) is distinct from (j ->> k)) then j := jsonb_set(j, array[k], to_jsonb(f)); ch := true; end if;
  end loop;
  if ch then new := jsonb_populate_record(new, j); end if;
  return new;
end $$;
create or replace function zz.restamp_on() returns int language plpgsql as $$
declare r record; n int := 0;
begin
  for r in select distinct c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace join pg_attribute a on a.attrelid = c.oid
            where s.nspname = 'public' and c.relkind = 'r' and a.atttypid = 'timestamptz'::regtype and a.attnum > 0 and not a.attisdropped
              and c.relname not like 'gl\_%' loop
    execute format('create trigger aaa_zz_restamp before insert or update on public.%I for each row execute function zz.restamp()', r.relname);
    n := n + 1;
  end loop;
  return n;
end $$;

-- amal bajarildimi: {"ok": true} yoki xatosiz natija — «ok», aks holda javobning o'zi
create or replace function zz.do(p_uid text, p_q text) returns text language plpgsql as $$
declare r text := case when p_uid = 'SRV' then zz.svc(p_q) else zz.as(p_uid, p_q) end;
begin return case when r like 'ERR%' or zz.js(r) ->> 'ok' = 'false' or zz.js(r) ? 'error' then r else 'ok' end; end $$;
-- MUSTAQIL holat (jadvallardan): d — dekabr va oldingi fakturalar qarzi; p — avans + yanvar va keyingi fakturalarga to'langan
create or replace function zz.state(p_m text) returns table(sid text, d numeric, p numeric) language sql as $$
  select s, sum(x.d), sum(x.p) from (
    select i."studentId" as s, case when i.month <= p_m then greatest(i.amount - coalesce(i."paidAmount", 0), 0) else 0 end as d,
           case when i.month > p_m then coalesce(i."paidAmount", 0) else 0 end as p
      from public.invoices i where i.status not in ('canceled', 'reversed')
    union all select c.id, 0, c.credit from public.student_credit c) x group by 1 $$;
create or replace function zz.truth() returns text language sql as $$
  select (select string_agg(sid || '=' || trim_scale(d) || '/' || trim_scale(p), ' ' order by sid) from zz.state('2026-12') where d <> 0 or p <> 0) $$;
-- boshlang'ich qoldiqning tizim qismi: o'quvchi = 4010 / 6310;  6390 — to'lov, 6710 — xodim kartasi bo'yicha
create or replace function zz.open_st() returns text language sql as $$
  select string_agg(s || '=' || trim_scale(d) || '/' || trim_scale(p), ' ' order by s)
    from (select l.analytics ->> 'S' as s, coalesce(sum(l.debit - l.credit) filter (where l.account = '4010'), 0) as d,
                 coalesce(sum(l.credit - l.debit) filter (where l.account = '6310'), 0) as p
            from public.gl_opening_lines l join public.gl_openings o on o.id = l."openingId" and o.status <> 'void'
           where l.account in ('4010', '6310') and l.origin <> 'accountant' group by 1) x where d <> 0 or p <> 0 $$;
create or replace function zz.open_acc(p_acc text, p_key text) returns text language sql as $$
  select coalesce(string_agg(k || '=' || trim_scale(v), ' ' order by k), '-')
    from (select l.analytics ->> p_key as k, sum(l.credit - l.debit) as v from public.gl_opening_lines l join public.gl_openings o on o.id = l."openingId" and o.status <> 'void'
           where l.account = p_acc and l.origin <> 'accountant' group by 1 having sum(l.credit - l.debit) <> 0) x $$;
create or replace function zz.probs(p_lvl text) returns text language sql as $$
  select coalesce(string_agg((e ->> 'kind') || ':' || (e ->> 'ref'), ' ' order by e ->> 'kind', e ->> 'ref'), '-')
    from public.gl_openings o, jsonb_array_elements(o.problems) e where o.status <> 'void' and e ->> 'level' = p_lvl $$;
create or replace function zz.build() returns text language sql as $$ select zz.do('U_ACC', $q$select public.fin_gl_opening_build('{}')::text$q$) $$;
create or replace function zz.approve() returns text language plpgsql as $$
declare o record; v_t jsonb; v_s numeric; r text;
begin
  select x.id, x.rev into o from public.gl_openings x where x.status = 'draft';
  select jsonb_agg(jsonb_build_object('account', account, 'debit', greatest(s, 0), 'credit', greatest(-s, 0))), sum(s) into v_t, v_s
    from (select l.account, sum(l.debit - l.credit) as s from public.gl_opening_lines l where l."openingId" = o.id and l.origin <> 'accountant' group by 1) q;
  r := zz.do('U_ACC', format('select public.fin_gl_opening_set(%L)::text', jsonb_build_object('id', o.id, 'rev', o.rev, 'controls', v_t,
         'lines', jsonb_build_array(jsonb_build_object('account', '8530', case when v_s > 0 then 'credit' else 'debit' end, abs(v_s), 'note', 'Sinov: qolgan qoldiqlar')))));
  if r <> 'ok' then return r; end if;
  return zz.do('U_DIR', format('select public.fin_gl_opening_approve(%L)::text', jsonb_build_object('id', o.id, 'rev', o.rev + 1)));
end $$;
create or replace function zz.click(p_id text, p_sid text, p_amt numeric) returns text language plpgsql as $$
begin
  insert into public.payments (id, "studentId", provider, amount, status) values (p_id, p_sid, 'click', p_amt, 'applied');
  return zz.do('SRV', format('select public.apply_payment(%L, %s, ''click'', %L)::text', p_sid, p_amt, p_id));
end $$;
create or replace function zz.cash(p_id text, p_sid text, p_amt numeric) returns text language sql as $$
  select zz.do('U_KAS', format('select public.record_manual_payment(%L, %L, %s, %L, null, %L, %L, %L, null, %L)::text', p_id, p_sid, p_amt, 'cash', '', '', 'Ota Sinov',
                               jsonb_build_object('fiscalNo', p_id))) $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", pauses)
  select 'Y-' || lpad(g::text, 2, '0'), 'Y-' || lpad(g::text, 2, '0'), 'Sinov ' || g, 5, 'A', 'uz', '', '[]' from generate_series(1, 12) g;
insert into public.student_private (id, "fatherName", "parentPhone") values ('Y-08','Sinov Karim','998000002208'), ('Y-12','Sinov Karim','998000002208');   -- aka-uka: umumiy telefon va ota ismi (avans ko'chirish sharti)
-- dekabr: 1 000 000 dan; 1–4 — to'lanmagan, 5–8 — to'langan, 9–12 — yarmi
insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "grossAmount", "discountParts", "paidAmount", status, "billedFrom", "billedTo", "createdAt")
  select 'Y-' || lpad(g::text, 2, '0') || '__2026-12', 'Y-' || lpad(g::text, 2, '0'), 'Sinov ' || g, '2026-12', 1000000, 1000000, 1000000, '{}',
         case when g between 5 and 8 then 1000000 when g > 8 then 500000 else 0 end, case when g between 5 and 8 then 'paid' when g > 8 then 'partial' else 'pending' end,
         '2026-12-01', '2026-12-31', '2026-12-01 08:00+05' from generate_series(1, 12) g;
insert into public.student_credit (id, "studentId", credit) values ('Y-05', 'Y-05', 700000), ('Y-06', 'Y-06', 400000), ('Y-07', 'Y-07', 300000), ('Y-08', 'Y-08', 600000);
insert into public.staff (id, "staffId", name, position, salary, pauses) values ('sx1', 'IQX-901', 'Sinov Eski', 'Farrosh', '5000000', '[]'), ('sx2', 'IQX-902', 'Sinov Yangi', 'Farrosh', '4000000', '[]');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-12') on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into public.payroll_runs (id, status, "approvedAt") values ('2026-12', 'approved', '2026-12-28 10:00+05');
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable) values ('pl1', '2026-12', 'staff', 'IQX-902', 'sx2', 'Sinov Yangi', 4000000, 4000000);
-- noyabr (tasdiqlash tartibidan oldin): 5 000 000 dan 3 000 000 berilgan — vedomosti yo'q
insert into public.salary_payments (id, "teacherId", "payeeRef", "teacherName", month, gross, advance, deduction, "subBonus", net, paid, date, method, "createdAt") values
  ('sp_old', 'IQX-901', 'staff:sx1', 'Sinov Eski', '2026-11', 5000000, 0, 0, 0, 5000000, 3000000, '2026-12-02', 'cash', '2026-12-02 12:00+05');
set local session_replication_role = origin;
select null from (select zz.restamp_on()) x;
select zz.clock('2026-12-30 09:00+05');
select zz.chk('0a kassa ishga tushdi', zz.do('U_DIR', $q$select public.fin_org_set('{"nameUz":"Sinov","orgCashMax":100000000,"zCheck":false}')::text$q$) || ' '
  || zz.do('U_DIR', $q$select public.kassa_opening_set('{"amount":30000000,"startDay":"2026-12-30"}')::text$q$) || ' '
  || zz.do('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":"2026-12-30"}')::text$q$), '^ok ok ok$');
select zz.chk('0b dekabr amallari: Click to''lovlari (biri biriktirilmagan), kun yopildi', zz.click('clk_d9', 'Y-09', 300000) || ' ' || zz.click('clk_d10', 'Y-10', 800000), '^ok ok$');
insert into public.payments (id, provider, amount, status) values ('unm_d', 'uzum', 250000, 'unmatched');
select zz.chk('0c dekabr naqd to''lovi va kunni yopish', zz.cash('man_yil_d1', 'Y-11', 200000) || ' ' || zz.do('U_KAS', $q$select public.kassa_day_close('{"day":"2026-12-30","counted":30200000}')::text$q$), '^ok ok$');
select zz.clock('2026-12-31 23:00+05');
select zz.truth() as truth \gset
select zz.chk('0d 31.12 holati (mustaqil): qarz / avans', :'truth',
  '^Y-01=1000000/0 Y-02=1000000/0 Y-03=1000000/0 Y-04=1000000/0 Y-05=0/700000 Y-06=0/400000 Y-07=0/300000 Y-08=0/600000 Y-09=200000/0 Y-10=0/300000 Y-11=300000/0 Y-12=500000/0$');

-- ===== (A) yanvar amallari SURATDAN OLDIN =====
select zz.clock('2027-01-01 10:00+05');
select null from (select zz.raw($q$insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "grossAmount", "discountParts", "paidAmount", status, "billedFrom", "billedTo", "createdAt")
  select 'Y-' || lpad(g::text, 2, '0') || '__2027-01', 'Y-' || lpad(g::text, 2, '0'), 'Sinov ' || g, '2027-01', 1000000, 1000000, 1000000, '{}', 0, 'pending', '2027-01-01', '2027-01-31', app.fin_now()
    from generate_series(5, 12) g returning id$q$)) x;
select zz.chk('A1 avans yanvar fakturasiga qo''llandi (Y-05: 700 000)', zz.do('U_DIR', $q$select public.credit_sweep_student('Y-05')::text$q$), '^ok$');
select zz.clock('2027-01-02 10:00+05');
select zz.chk('A2 naqd to''lovlar: dekabr qarzi + yanvar + avans (Y-01), avansi bor o''quvchi (Y-06)', zz.cash('man_yil_j1', 'Y-01', 1500000) || ' ' || zz.cash('man_yil_j2', 'Y-06', 200000), '^ok ok$');
select zz.clock('2027-01-02 10:30+05');
select zz.chk('A3 naqd to''lov va o''sha kuni bekor qilindi (Y-02)', zz.cash('man_yil_j3', 'Y-02', 400000) || ' '
  || (select count(*) from public.payments where id = 'man_yil_j3'), '^ok ');
select zz.chk('A3b bekor bo''ldi', zz.do('U_KAS', format('select public.kassa_doc_void(%L, ''xato yozuv'')::text', (select id from public.cash_docs where "sourceId" = 'man_yil_j3'))) || ' '
  || (select count(*) from public.cash_docs where "sourceId" = 'man_yil_j3'), '^ok 1$');
select zz.clock('2027-01-02 11:00+05');
select zz.chk('A4 avans bankdan qaytarildi (Y-07: 100 000), to''langan dekabr fakturasidan bankdan (Y-08: 250 000)',
  zz.do('U_DIR', $q$select public.fin_refund_credit('{"sid":"Y-07","amount":100000,"method":"bank","reason":"sabab bor","payee":"Ota Sinov","clientRef":"rfc_yil_1"}')::text$q$) || ' '
  || zz.do('U_DIR', $q$select public.refund_invoice('invoice', 'Y-08__2026-12', 250000, 'sabab bor', false, '', 'rfi_yil_1')::text$q$), '^ok ok$');
select zz.clock('2027-01-02 12:00+05');
select zz.chk('A5 naqd qaytarish (Y-06 dekabr fakturasidan 100 000): so''rov', zz.do('U_DIR', $q$select public.kassa_refund_request('{"target":"invoice","id":"Y-06__2026-12","amount":100000,"reason":"sabab bor","payee":"Ota Sinov Aa","clientRef":"rfq_yil_1"}')::text$q$), '^ok$');
select zz.chk('A5b pul berildi', zz.do('U_KAS', format('select public.kassa_doc_pay(%L)::text', (select id from public.cash_docs where op = 'out_refund'))), '^ok$');
select zz.clock('2027-01-03 10:00+05');
select zz.chk('A6 biriktirilmagan dekabr to''lovi qaytarildi', zz.do('U_DIR', $q$select public.refund_invoice('payment', 'unm_d', 250000, 'egasi topildi', false, '', 'rfp_yil_1')::text$q$), '^ok$');
select zz.chk('A7 provayder dekabr to''lovini qaytardi (Y-09: 300 000)', zz.do('SRV', $q$select public.reverse_payment('Y-09__2026-12', 300000, 'click', 'clk_d9')::text$q$), '^ok$');
update public.payments set status = 'reversed' where id = 'clk_d9';
select zz.chk('A8 avans boshqa o''quvchiga ko''chdi: Y-08 → Y-12 (600 000: 500 000 dekabr qarziga, 100 000 yanvar fakturasiga)',
  zz.do('U_FM', $q$select public.reattribute_avans('Y-08', 'Y-12', 600000, 'sinov', 'ra_yil_1')::text$q$), '^ok$');
select zz.clock('2027-01-03 11:00+05');
select zz.chk('A9 Click: dekabr qarzi va yanvar (Y-11: 900 000)', zz.click('clk_j11', 'Y-11', 900000), '^ok$');
select zz.chk('A10 noyabr (vedomostsiz) maoshidan 1 000 000 va dekabrdan 1 500 000 berildi',
  zz.do('U_DIR', $q$select public.kassa_salary_pay('{"id":"sp_yil1","method":"card","teacherId":"IQX-901","payeeRef":"staff:sx1","teacherName":"Sinov","month":"2026-11","gross":5000000,"advance":0,"deduction":0,"subBonus":0,"net":5000000,"paid":1000000}')::text$q$) || ' '
  || zz.do('U_DIR', $q$select public.kassa_salary_pay('{"id":"sp_yil2","method":"card","teacherId":"IQX-902","payeeRef":"staff:sx2","teacherName":"Sinov","month":"2026-12","paid":1500000}')::text$q$), '^ok ok$');
select zz.clock('2027-01-04 08:00+05');
select zz.chk('A11 surat qulf bilan: yanvar hujjatlari haqida ogohlantirish (kun hali ochiq bo''lsa ham)',
  (select (x ->> 'lockedThrough') || ' ' || (select string_agg(w ->> 'kind' || ':' || coalesce(w ->> 'n', ''), ',') from jsonb_array_elements(x -> 'warnings') w)
     from (select zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true}')::text$q$)) as x) q), '^2026-12-31 jan_docs:3$');
select zz.chk('A12 surat yanvar aralashgan holatni ko''rsatadi (31.12 dan farq qiladi) — shuning uchun tuzatish kerak', case when zz.truth() = :'truth' then 'bir xil' else 'farqli' end, '^farqli$');
-- suratdan keyingi amallar qoldiqqa ta'sir qilmaydi
select zz.clock('2027-01-04 10:00+05');
select zz.chk('A13 suratdan keyin: kun yopildi, yana naqd to''lov va avans qo''llash', zz.do('U_KAS', $q$select public.kassa_day_close('{"day":"2027-01-02","counted":31800000}')::text$q$) || ' ' || zz.cash('man_yil_j9', 'Y-03', 700000) || ' ' || zz.do('U_DIR', $q$select public.credit_sweep_student('Y-07')::text$q$), '^ok ok ok$');
select zz.chk('A14 boshlang''ich qoldiq tuzildi, xato va ogohlantirish yo''q', zz.build() || ' | ' || zz.probs('error'), '^ok \| -$');
select zz.chk('A15 4010 / 6310 har o''quvchi bo''yicha 31.12 dagi mustaqil holatga AYNAN teng', zz.open_st(), '^' || :'truth' || '$');
select zz.chk('A16 6390: qaytarilgan dekabr tushumi qoldiqda (yanvarda qaytarish yozuvi yopadi)', zz.open_acc('6390', 'PAY'), '^unm_d=250000$');
select zz.chk('A17 6710: noyabr qarzi 2 000 000 va dekabr 4 000 000 — yanvarda berilgani qaytarib qo''shilgan, xodim kartasi kaliti bilan', zz.open_acc('6710', 'E'), '^staff:sx1=2000000 staff:sx2=4000000$');
select zz.chk('A18 yanvar kassa hujjatlari soni — haqiqiy hujjatlar (3 ta), ma''lumot sifatida', (select string_agg(e ->> 'ref' || ':' || (e ->> 'amount'), ' ') from public.gl_openings o, jsonb_array_elements(o.problems) e where e ->> 'kind' = 'jan_cash_docs'),
  '^desk:main:2027-01-02:1800000$');

-- ===== (B) tasdiq va sverka: bosh kitob = hozirgi haqiqiy holat (o'quvchi bo'yicha sof; bank orqali qaytarilgani — Y-07, Y-08 — ko'chirma yuklanganda yoziladi) =====
select zz.chk('B1 Direktor tasdiqladi', zz.approve(), '^ok$');
select null from (select app.fin_gl_sync('test', 'U_ACC', false)) x;
select zz.chk('B2 har o''quvchi: 4010 − 6310 = hozirgi qarz − avans', coalesce((select string_agg(coalesce(g.s, r.sid) || ':' || trim_scale(coalesce(g.v, 0)) || '<>' || trim_scale(coalesce(r.v, 0)), ' ' order by 1)
  from (select l.analytics ->> 'S' as s, sum(l.debit - l.credit) as v from public.gl_lines l where l.account in ('4010', '6310') group by 1) g
  full join (select sid, d - p as v from zz.state('2027-01')) r on r.sid = g.s where coalesce(g.v, 0) <> coalesce(r.v, 0)), 'teng'),
  '^Y-07:700000<>800000 Y-08:1000000<>1250000$');
select zz.chk('B3 avans yanvar fakturasiga qo''llangan o''quvchi (Y-05): 4010 = 300 000, 6310 = 0 — 6310 dan bir marta yopildi',
  (select trim_scale(coalesce(sum(debit - credit) filter (where account = '4010'), 0)) || '/' || trim_scale(coalesce(sum(debit - credit) filter (where account = '6310'), 0))
     from public.gl_lines where analytics ->> 'S' = 'Y-05'), '^300000/0$');

-- ===== (C) eskirgan surat =====
select null from (select zz.do('U_DIR', format('select public.fin_gl_opening_void(%L)::text', jsonb_build_object('id', (select id from public.gl_openings where status = 'approved'), 'reason', 'Sinov: qayta tuzish')))) x;
select null from (select zz.as('U_DIR', $q$select public.fin_period_lock(null, 'Sinov: davr ochildi')::text$q$)) x;
select zz.clock('2027-01-05 09:00+05');
select zz.chk('C1 suratdan keyin eski sanali tushum va xarajat kiritildi', zz.do('U_FM', $q$select public.fin_old_pay_add('{"payId":"man_old_yil1","sid":"Y-04","amount":300000,"method":"bank","date":"2026-12-20"}')::text$q$), '^ok$');
insert into public.expenses (id, date, month, category, amount, method) values ('ex_y1', '2026-12-29', '2026-12', 'kommunal', 90000, 'bank');
select null from (select zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31')::text$q$)) x;
select zz.chk('C2 tuzishda «surat eskirgan» — xato darajasida (to''lov), xarajat — ogohlantirish; tayyor emas', zz.build() || ' | ' || zz.probs('error') || ' | '
  || (zz.probs('warn') ~ 'after_snapshot_exp:after:expenses')::text || ' | ' || zz.approve(), '^ok \| after_snapshot:after:payments \| true \| ERR .*problem_errors');
select zz.clock('2027-01-05 10:00+05');
select null from (select zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true}')::text$q$)) x;
select zz.chk('C3 yangi surat va qayta tuzish: xato yo''q; Y-04 qarzi 700 000 ga tushdi, qolganlari o''zgarmadi', zz.build() || ' | ' || zz.probs('error') || ' | ' || zz.open_st(),
  '^ok \| - \| ' || replace(:'truth', 'Y-04=1000000/0', 'Y-04=700000/0') || '$');
select zz.chk('C4 tuzilgandan keyin (qatorlar o''zgarmasa ham) eskirtiradigan yozuv kirsa — tasdiq rad',
  zz.raw($q$insert into public.credit_ledger (id, "studentId", delta, "balanceAfter", reason, at) values ('cl_y', 'Y-01', 1000, 1000, 'manual', '2026-12-31 23:59+05') returning id$q$)
  || zz.raw($q$update public.fin_snapshots set "createdAt" = '2026-12-31 23:30+05' where version = 2 returning id$q$) || ' ' || zz.approve(), 'ERR 22023 \[fin:gl_opening_(stale|not_ready)\]');
select zz.chk('C5 kun tugamasdan olingan surat — xato darajasida', zz.build() || ' | ' || zz.probs('error'), '^ok \| after_snapshot:after:credit .*snapshot_early:snap:');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
