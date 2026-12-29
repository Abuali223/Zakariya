-- =====================================================================
-- test-fin-gl-opening.sql — moliya ish rejasi 4-bosqichi, F4.4 (fin-gl-opening.sql) sinovi: bosh kitobning 31.12.2026 boshlang'ich qoldig'i.
--   (A) surat yo'q — tuzib bo'lmaydi; huquqlar; tizim qismi (5010 kassa, 5110 / 5530 bank, 4010 qarz, 6310 avans va oldindan to'lov,
--       6390 aniqlanmagan tushum, 6710 ish haqi) va kechikkan surat tuzatishlari (yanvar to'lovlari, avansdan qo'llash, bekor qilingan
--       eski faktura, yanvarda berilgan dekabr maoshi); muammolar ro'yxati;
--   (B) tayyorlik: davr yopilmagan, yangi surat, nazorat jamlari (yo'q / farq), buxgalter qatorlari tekshiruvi, versiya;
--   (C) qabul mezoni: tasdiqlash — jamlar mos, 0000 = 0 sun'iy tenglashtirishsiz; tuzilgandan keyin o'zgargan ma'lumot — rad;
--   (D) himoya: qayta tasdiqlash / tuzish yo'q, qatorlar o'zgarmaydi; bekor qilish — storno, keyin yangi tuzish.
--   Audit 2026-12-15: 6710 E — xodim kartasi kaliti (A2-F4); dekabrda taqsimotsiz to'langan yanvar fakturasi — sverkada 6310 dan yopiladi (GL-3).
--   Audit 2026-12-17 (R3-1): suratdagi ish haqi qarzi — xodimning app.salary_carry qoldig'i; urug' haqiqiy holatga keltirildi: o'tish oyi
--   (2026-12) belgilangan, vedomost qatorida maosh (gross) bor (payroll_submit kabi). Avval qatorda faqat «to'lanadigan» bor, o'tish oyi yo'q
--   edi — bunday vedomost eski tartibdagi oy (maosh yozuvidan) hisoblanadi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-opening.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-opening.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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

create or replace function zz.st(p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, 'select public.fin_gl_opening_state()::text')) $$;
-- hisobvaraq bo'yicha solishtiruv qisqachasi: hisob=jami/nazorat
create or replace function zz.accs() returns text language sql as $$
  select string_agg((a ->> 'account') || '=' || (a ->> 'total') || coalesce('/' || nullif(a ->> 'control', ''), ''), ' ' order by a ->> 'account')
    from jsonb_array_elements(zz.st() -> 'opening' -> 'check' -> 'accounts') a $$;
create or replace function zz.rsn() returns text language sql as $$
  select coalesce(string_agg(x, ',' order by x), '-') from jsonb_array_elements_text(zz.st() -> 'opening' -> 'check' -> 'reasons') x $$;
create or replace function zz.rev() returns int language sql as $$ select (zz.st() -> 'opening' ->> 'rev')::int $$;
create or replace function zz.opid() returns text language sql as $$ select zz.st() -> 'opening' ->> 'id' $$;

-- ---------- Urug' (triggerlarsiz): 4-yanvar ertalab holati ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
drop index if exists public.invoices_student_month_uq;   -- sinov bitta oyga bir nechta faktura yozadi (eski yozuvlar holati)
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "grossAmount", "discountParts", "createdAt") values
  ('i1', 'st1', 'Sinov Bir', '2026-12', 500000, 200000, 'partial', 500000, '{}', '2026-12-01 08:00+05'),
  ('i2', 'st2', 'Sinov Ikki', '2026-11', 400000, 80000, 'partial', 400000, '{}', '2026-11-01 08:00+05'),
  ('i3', 'st3', 'Sinov Uch', '2027-01', 600000, 250000, 'partial', 600000, '{}', '2026-12-20 08:00+05'),
  ('i4', 'st2', 'Sinov Ikki', '2026-12', 300000, 300000, 'paid', 300000, '{}', '2026-12-01 08:00+05'),
  ('i5', 'st3', 'Sinov Uch', '2026-12', 200000, 0, 'canceled', null, null, '2026-12-01 08:00+05'),
  ('i6', 'st1', 'Sinov Bir', '2026-12', 100000, 100000, 'paid', 100000, '{}', '2026-12-01 08:00+05'),
  ('i7', 'st3', 'Sinov Uch', '2026-12', 10000, 10000, 'paid', 10000, '{}', '2026-12-01 08:00+05');
insert into public.change_log (at, tbl, row_id, op, changes) values
  ('2027-01-02 11:00+05', 'invoices', 'i5', 'UPDATE', '{"status":["pending","canceled"]}'),
  ('2027-01-02 09:00+05', 'invoices', 'i7', 'UPDATE', '{"status":["pending","paid"],"paidAmount":[0,10000]}');   -- c1: avans dekabr fakturasiga qo'llangan
insert into public.student_credit (id, "studentId", credit, "updatedAt") values
  ('st1', 'st1', 50000, '2027-01-03 12:00+05'), ('st3', 'st3', 30000, '2027-01-02 09:00+05');
-- i3 (yanvar fakturasi) dekabrda to'langan: Click 150 000 (taqsimot 6310) + eski naqd 100 000 (taqsimotsiz — kassadan oldingi yo'l; GL-3)
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "receivedAt", "reversedAt", "createdAt") values
  ('p1', 'st3', 'i3', 'click', 150000, 'applied', '2026-12-20 10:00+05', null, '2026-12-20 10:00+05'),
  ('p11', 'st3', 'i3', 'cash', 100000, 'applied', '2026-12-21 10:00+05', null, '2026-12-21 10:00+05'),
  ('p2', 'st1', 'i6', 'click', 100000, 'applied', '2027-01-02 10:00+05', null, '2027-01-02 10:00+05'),
  ('p3', 'st1', null, 'uzum', 30000, 'applied', '2027-01-03 12:00+05', null, '2027-01-03 12:00+05'),
  ('p4', 'st2', 'i2', 'click', 60000, 'applied', '2027-01-03 13:00+05', null, '2027-01-03 13:00+05'),
  ('p5', null, null, 'click', 45000, 'unmatched', '2026-12-15 09:00+05', null, '2026-12-15 09:00+05'),
  ('p6', null, null, 'payme', 25000, 'unmatched', '2027-01-02 09:00+05', null, '2027-01-02 09:00+05'),
  ('p8', 'st2', null, 'bank', 50000, 'applied', '2027-01-03 09:00+05', null, '2027-01-03 09:00+05'),
  ('p9', 'st1', 'i1', 'click', 40000, 'reversed', '2027-01-02 15:00+05', '2027-01-03 15:00+05', '2027-01-02 15:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode, "createdAt") values
  ('a1', 'p1', null, 'st3', 'i3', '2027-01', 150000, 0, '6310', 'click', 'exact', '2026-12-20 10:00+05'),
  ('a2', 'p2', null, 'st1', 'i6', '2026-12', 100000, 0, '4010', 'click', 'exact', '2027-01-02 10:00+05'),
  ('a3', 'p3', null, 'st1', null, null, 30000, 0, '6310', 'uzum', 'exact', '2027-01-03 12:00+05'),
  ('a4', 'p4', null, 'st2', 'i2', '2026-11', 60000, 20000, '4010', 'click', 'exact', '2027-01-03 13:00+05'),
  ('a9', 'p9', null, 'st1', 'i1', '2026-12', 40000, 0, '4010', 'click', 'exact', '2027-01-02 15:00+05');
insert into public.credit_ledger (id, "studentId", "studentName", delta, "balanceAfter", reason, provider, at) values
  ('c1', 'st3', 'Sinov Uch', -10000, 30000, 'applied', 'credit', '2027-01-02 09:00+05'),
  ('c2', 'st2', 'Sinov Ikki', -20000, 0, 'applied', 'click', '2027-01-03 13:00+05');
-- maosh: vedomost kaliti — xodim ID raqami (IQX-…), karta — teachers / staff qatori (A2-F4): o'qituvchida refId bor, xodimda yo'q
--   (ID raqami bo'yicha topiladi)
insert into public.teachers (id, "teacherId", name) values ('tc1', 'IQX-001', 'Sinov O''qituvchi');
insert into public.staff (id, "staffId", name) values ('sf1', 'IQX-002', 'Sinov Xodim');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-12')
  on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into public.payroll_runs (id, status, "approvedAt") values ('2026-12', 'approved', '2026-12-28 10:00+05');
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable) values
  ('pl1', '2026-12', 'teacher', 'IQX-001', 'tc1', 'Sinov O''qituvchi', 2000000, 2000000),
  ('pl2', '2026-12', 'staff', 'IQX-002', null, 'Sinov Xodim', 1000000, 1000000);
insert into public.salary_payments (id, "teacherId", "teacherName", month, paid, net, date, "createdAt") values
  ('sp1', 'IQX-001', 'Sinov O''qituvchi', '2026-12', 1000000, 1000000, '2026-12-30', '2026-12-30 15:00+05'),
  ('sp2', 'IQX-002', 'Sinov Xodim', '2026-12', 500000, 500000, '2027-01-03', '2027-01-03 15:00+05');
update public.cash_desks set "startDay" = '2027-01-04', "openingAmount" = 1200000 where id = 'main';
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", "openingBalance", active, kind, holder) values
  ('ba1', '20208000000000000001', '00001', 'Sinov bank', 'Asosiy hisob', '2027-01-01', 5000000, true, 'bank', null),
  ('ca1', '22618000000000000002', '00001', 'Sinov bank', 'Korporativ karta', '2027-01-01', 200000, true, 'card', 'staff:s1'),
  ('ba2', '20208000000000000003', '00002', 'Sinov bank 2', 'Yangi hisob', '2027-02-01', 700000, true, 'bank', null);
set local session_replication_role = origin;
select zz.clock('2027-01-04 08:30+05');

-- ---------- (A) surat yo'q, huquqlar ----------
select zz.chk('A1 surat yo''q — tuzib bo''lmaydi',
  zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}')::text$x$), '^ERR P0002 \[fin:gl_opening_no_snapshot\]');
select zz.chk('A2 kassir tuza olmaydi, holatni ko''rmaydi',
  zz.as('U_KAS', $x$select public.fin_gl_opening_build('{}')::text$x$) || ' | ' || zz.as('U_KAS', 'select public.fin_gl_opening_state()::text'),
  '^ERR 42501 \[fin:gl_rights\].* \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('A3 holat: hali boshlang''ich qoldiq yo''q, 0000 = 0',
  (zz.st() -> 'opening')::text || ' ' || (zz.st() ->> 'gl0000') || ' ' || (zz.st() ->> 'start'), '^null 0 2027-01-01$');
select zz.chk('A3b tugmalar uchun huquq belgisi: buxgalter tuzadi, Direktor tasdiqlaydi ham',
  (zz.st() ->> 'can') || ' ' || (zz.st('U_DIR') ->> 'can'), '^\{"edit": true, "approve": false\} \{"edit": true, "approve": true\}$');
-- Direktor 31-dekabr suratini (hozircha qulfsiz) oladi
select zz.chk('A4 surat olindi (qulfsiz)',
  zz.as('U_DIR', $x$select public.fin_snapshot_take('{"asOf":"2026-12-31"}') ->> 'id'$x$), '^fs_20261231_1$');
select zz.chk('A5 buxgalter tuzadi',
  zz.as('U_ACC', $x$select (public.fin_gl_opening_build('{}') - 'check')::text$x$), '"id": "gop_1".*"ok": true.*"snapshotId": "fs_20261231_1"');
select zz.chk('A6 hisobvaraqlar jami (debet +, kredit −)',
  zz.accs(), '^4010=1010000 5010=1200000 5110=5000000 5530=200000 6310=-330000 6390=-45000 6710=-2000000$');
select zz.chk('A7 tizim qatorlari: kassa K, bank B, qarz S/INV/M, aniqlanmagan PAY, ish haqi E (xodim kartasi kaliti — audit 2026-12-15, A2-F4)/M',
  zz.q($x$select string_agg(account || ':' || origin || ':' || coalesce("articleId", '-') || ':' || (debit - credit) || ':' || analytics::text, ' ' order by "lineNo")
          from public.gl_opening_lines where origin = 'system' and account in ('5010', '5530', '6390', '6710')$x$),
  '^5010:system:OP-23:1200000:\{"K": "main"\} 5530:system:OP-23:200000:\{"B": "ca1"\} 6390:system:-:-45000:\{"PAY": "p5"\} 6710:system:-:-1000000:\{"E": "teachers:tc1", "M": "2026-12"\} 6710:system:-:-500000:\{"E": "staff:sf1", "M": "2026-12"\}$');
select zz.chk('A7b 6710 E — maosh ID (IQX-…) emas, xodim kartasi kaliti (KO-2 / maosh hisoblash / MC-2 dagi kabi): vedomost refId yoki ID raqami; tuzatish qatorida ham',
  zz.q($x$select string_agg(origin || ':' || (analytics ->> 'E'), ' ' order by origin, analytics ->> 'E') from public.gl_opening_lines where account = '6710'$x$),
  '^adjust:staff:sf1 system:staff:sf1 system:teachers:tc1$');
select zz.chk('A8 tizim qismi 4010: faqat dekabr va oldingi to''lanmagan fakturalar (i1 300 000, i2 320 000)',
  zz.q($x$select string_agg(analytics ->> 'INV' || '=' || debit, ',' order by analytics ->> 'INV') from public.gl_opening_lines where origin = 'system' and account = '4010'$x$),
  '^i1=300000,i2=320000$');
select zz.chk('A9 tizim qismi 6310: avans + kelgusi oy uchun to''lov (st1 50 000, st3 30 000 + 250 000)',
  zz.q($x$select string_agg(analytics ->> 'S' || '=' || credit, ',' order by analytics ->> 'S') from public.gl_opening_lines where origin = 'system' and account = '6310'$x$),
  '^st1=50000,st3=280000$');
select zz.chk('A10 tuzatishlar: yanvar to''lovlari (p2, p4 + avans), avans to''lovi p3, pulsiz avans c1, bekor i5, maosh; qaytarilgan p9 — yo''q',
  zz.q($x$select string_agg(account || ':' || ref || ':' || (debit - credit), ' ' order by account, ref, debit - credit) from public.gl_opening_lines where origin = 'adjust'$x$),
  '^4010:cl:c1:10000 4010:inv:i5:200000 4010:pay:p2:100000 4010:pay:p4:80000 6310:cl:c1:-10000 6310:pay:p3:30000 6310:pay:p4:-20000 6710:sal:IQX-002:2026-12:-500000$');
select zz.chk('A11 muammolar: taqsimotsiz yanvar to''lovi (p8), kech boshlanadigan hisob, kechikkan surat',
  zz.q($x$select string_agg(e ->> 'level' || ':' || (e ->> 'kind') || ':' || (e ->> 'ref'), ' ' order by e ->> 'kind') from public.gl_openings o, jsonb_array_elements(o.problems) e where o.id = 'gop_1'$x$),
  '^info:bank_late_start:bank:ba2 warn:jan_pay_manual:pay:p8 info:snapshot_late:snap:fs_20261231_1$');
select zz.chk('A12 tayyor emas: davr yopilmagan, nazorat jamlari yo''q, balans yo''q (0000 bilan tenglashtirilmaydi)',
  zz.rsn(), '^control_missing:4010,control_missing:5010,control_missing:5110,control_missing:5530,control_missing:6310,control_missing:6390,control_missing:6710,not_locked,unbalanced$');

-- ---------- (B) yangi surat, buxgalter qatorlari, nazorat ----------
-- surat olingandan keyin kelgan to'lov (p7): 1-surat bo'yicha hisobga kirmaydi
set local session_replication_role = replica;
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "receivedAt", "createdAt") values
  ('p7', 'st1', 'i1', 'click', 70000, 'applied', '2027-01-04 10:00+05', '2027-01-04 10:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode, "createdAt") values
  ('a7', 'p7', null, 'st1', 'i1', '2026-12', 70000, 0, '4010', 'click', 'exact', '2027-01-04 10:00+05');
update public.invoices set "paidAmount" = 270000 where id = 'i1';
set local session_replication_role = origin;
select zz.clock('2027-01-04 10:30+05');
select zz.chk('B1 surat paytidan keyingi to''lov qayta tuzishda ham hisobga kirmaydi (1-surat)',
  zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}') ->> 'rev'$x$) || ' ' || zz.accs(),
  '^2 4010=1010000 ');
select zz.chk('B2 Direktor 2-suratni qulf bilan oladi — boshlang''ich qoldiq eski suratda',
  zz.as('U_DIR', $x$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true,"note":"biriktirilmagan: 1 ta"}') ->> 'lockedThrough'$x$) || ' ' || zz.rsn(),
  '^2026-12-31 control_missing:.*snapshot_newer,unbalanced$');
select zz.chk('B3 qayta tuzish: 2-surat, p7 endi tuzatish qatori, jamlar o''zgarmadi',
  zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}') ->> 'snapshotId'$x$) || ' ' || zz.accs() || ' '
  || zz.q($x$select string_agg(analytics ->> 'INV' || '=' || (debit - credit), ',' order by "lineNo") from public.gl_opening_lines where account = '4010' and analytics ->> 'INV' = 'i1'$x$),
  '^fs_20261231_2 4010=1010000 5010=1200000 5110=5000000 5530=200000 6310=-330000 6390=-45000 6710=-2000000 i1=230000,i1=70000$');
select zz.chk('B4 buxgalter qatori: daromad hisobi (9030) rad',
  zz.as('U_ACC', format($x$select public.fin_gl_opening_set('{"id":"gop_1","rev":%s,"lines":[{"account":"9030","credit":1000,"articleId":"IN-01"}]}')::text$x$, zz.rev())),
  '^ERR 22023 \[fin:gl_opening_account\]');
select zz.chk('B5 buxgalter qatori: 0000 rad (sun''iy tenglashtirish yo''q)',
  zz.as('U_ACC', format($x$select public.fin_gl_opening_set('{"id":"gop_1","rev":%s,"lines":[{"account":"0000","debit":1000}]}')::text$x$, zz.rev())),
  '^ERR 22023 \[fin:gl_opening_account\]');
select zz.chk('B6 tizim hisoblagan hisobvaraqqa izohsiz qator — rad',
  zz.as('U_ACC', format($x$select public.fin_gl_opening_set('{"id":"gop_1","rev":%s,"lines":[{"account":"6310","credit":10000,"analytics":{"S":"st9"}}]}')::text$x$, zz.rev())),
  '^ERR 22023 \[fin:gl_opening_note\]');
select zz.chk('B7 eski versiya — rad; kassir — rad',
  zz.as('U_ACC', $x$select public.fin_gl_opening_set('{"id":"gop_1","rev":1,"lines":[]}')::text$x$) || ' | '
  || zz.as('U_KAS', format($x$select public.fin_gl_opening_set('{"id":"gop_1","rev":%s,"lines":[]}')::text$x$, zz.rev())),
  '^ERR 40001 \[fin:gl_opening_rev\].* \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('B8 buxgalter qoldiqlari va nazorat jamlari: 6310 farq qiladi (buxgalterda 340 000)',
  zz.as('U_ACC', format($x$select public.fin_gl_opening_set('{"id":"gop_1","rev":%s,
      "lines":[{"account":"5710","debit":65000,"analytics":{"CH":"click"},"note":"31.12 Click o‘tkazmasi"},
               {"account":"8330","credit":1000000},{"account":"8710","credit":4090000}],
      "controls":[{"account":"5010","debit":1200000},{"account":"5110","debit":5000000},{"account":"5530","debit":200000},
                  {"account":"4010","debit":1010000},{"account":"6310","credit":340000},{"account":"6390","credit":45000},
                  {"account":"6710","credit":2000000},{"account":"5710","debit":65000}],
      "note":"Buxgalter 31.12 aylanma-saldo qaydnomasi"}') -> 'check' ->> 'ready'$x$, zz.rev())) || ' ' || zz.rsn()
  || ' ' || (zz.st() -> 'opening' -> 'check' ->> 'diff0000'),
  '^false control_diff:6310,unbalanced -10000$');
select zz.chk('B9 5710 statiyasi avtomatik OP-23',
  zz.q($x$select "articleId" from public.gl_opening_lines where account = '5710'$x$), '^OP-23$');
select zz.chk('B10 izohli qator (tizimda yo''q o''quvchi) — tayyor; tizim qatorlari saqlangan',
  zz.as('U_ACC', format($x$select public.fin_gl_opening_set('{"id":"gop_1","rev":%s,
      "lines":[{"account":"5710","debit":65000,"analytics":{"CH":"click"},"note":"31.12 Click o‘tkazmasi"},
               {"account":"8330","credit":1000000},{"account":"8710","credit":4090000},
               {"account":"6310","credit":10000,"analytics":{"S":"st9"},"note":"Sinov: 1C dagi avans, tizimga kiritilmagan"}]}') -> 'check' ->> 'ready'$x$, zz.rev()))
  || ' ' || zz.rsn() || ' ' || zz.q($x$select count(*) filter (where origin = 'system') || '/' || count(*) filter (where origin = 'accountant') from public.gl_opening_lines$x$),
  '^true - 10/4$');
select zz.chk('B11 holat: surat xeshi to''g''ri, balans 7 475 000',
  (zz.st() -> 'opening' -> 'check' ->> 'snapshotHashOk') || ' ' || (zz.st() -> 'opening' -> 'check' ->> 'debit') || ' ' || (zz.st() -> 'opening' -> 'check' ->> 'credit'),
  '^true 7475000 7475000$');

-- ---------- (C) tasdiqlash ----------
select zz.chk('C1 buxgalter tasdiqlay olmaydi',
  zz.as('U_ACC', format($x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":%s}')::text$x$, zz.rev())), '^ERR 42501 \[fin:gl_rights\]');
select zz.chk('C2 tuzilgandan keyin bank qoldig''i o''zgardi — rad (qayta tuzish kerak)',
  zz.raw($x$update public.fin_bank_accounts set "openingBalance" = 5000001 where id = 'ba1' returning id$x$) || ' '
  || zz.as('U_DIR', format($x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":%s}')::text$x$, zz.rev())) || ' '
  || zz.raw($x$update public.fin_bank_accounts set "openingBalance" = 5000000 where id = 'ba1' returning id$x$),
  '^ba1 ERR 22023 \[fin:gl_opening_stale\].* ba1$');
select zz.chk('C3 eski versiya bilan tasdiqlash — rad',
  zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":1}')::text$x$), '^ERR 40001 \[fin:gl_opening_rev\]');
select zz.chk('C4 Direktor tasdiqlaydi: har hisobvaraq — bitta yozuv (10 ta)',
  zz.as('U_DIR', format($x$select jsonb_array_length(public.fin_gl_opening_approve('{"id":"gop_1","rev":%s}') -> 'entries')::text$x$, zz.rev())),
  '^10$');
select zz.chk('C5 qabul mezoni: bosh kitobda 0000 = 0, hamma yozuv «opening» 01.01.2027, balansli',
  (zz.st() ->> 'gl0000') || ' ' || zz.q($x$select string_agg(distinct kind || ' ' || day, ',') from public.gl_entries$x$) || ' '
  || zz.q($x$select count(*) filter (where s <> 0) from (select sum(l.debit - l.credit) s from public.gl_lines l group by l."entryId") x$x$),
  '^0 opening 2027-01-01 0$');
select zz.chk('C6 bosh kitob qoldiqlari nazorat jamlariga teng',
  zz.q($x$select string_agg(account || '=' || s, ' ' order by account) from (select l.account, sum(l.debit - l.credit) s from public.gl_lines l
          where l.account <> '0000' group by 1) x$x$),
  '^4010=1010000 5010=1200000 5110=5000000 5530=200000 5710=65000 6310=-340000 6390=-45000 6710=-2000000 8330=-1000000 8710=-4090000$');
select zz.chk('C7 tahlil bo''yicha yig''ilgan: st1 avansi — bitta qator K 20 000 (50 000 − 30 000)',
  zz.q($x$select string_agg(zz.ent(e.id), '') from public.gl_entries e where e.basis like '%: 6310 %'$x$),
  '6310K20000\{S=st1\}');
select zz.chk('C7b bosh kitobda 6710 xodim kartasi bo''yicha (yanvar KO-2 / MC-2 shu kalitda hisob-kitob qiladi; A2-F4)',
  zz.q($x$select string_agg(k || '=' || s, ' ' order by k) from (select l.analytics ->> 'E' as k, sum(l.debit - l.credit) as s from public.gl_lines l
          where l.account = '6710' group by 1) x$x$),
  '^staff:sf1=-1000000 teachers:tc1=-1000000$');
select zz.chk('C8 yozuv asosi va manba kaliti',
  zz.q($x$select basis || ' | ' || "sourceType" || ':' || "sourceId" || ':' || "sourceKind" from public.gl_entries where basis like '%: 5010 %'$x$),
  '^Boshlang''ich qoldiq 31\.12\.2026 holatiga: 5010 .* \| gl_opening:gop_1:a5010_1$');
select zz.chk('C9 holat: tasdiqlangan, tasdiqlagan Direktor',
  (zz.st() -> 'opening' ->> 'status') || ' ' || (zz.st() -> 'opening' ->> 'approvedByName'), '^approved Sinov Direktor$');

select zz.chk('C10 yanvar sverkasi (F4.3) boshlang''ich qoldiq ustiga tushadi: 4010, 6310, 6390 hozirgi holatga teng',
  zz.run() || ' ' || zz.q($x$select string_agg(k || '=' || s, ' ' order by k) from (
      select l.account || ':' || coalesce(l.analytics ->> 'S', '-') as k, sum(l.debit - l.credit) as s from public.gl_lines l
       where l.account in ('4010', '6310', '6390') group by 1 having sum(l.debit - l.credit) <> 0) x$x$),
  '^[0-9]+/0/0/0/0 4010:st1=230000 4010:st2=320000 4010:st3=350000 6310:st1=-50000 6310:st3=-30000 6310:st9=-10000 6390:-=-70000$');
select zz.chk('C10b yanvar fakturasi dekabrda to''langan (Click taqsimoti 150 000 + eski naqd 100 000 taqsimotsiz): hisoblashda 6310 dan butun 250 000 yopiladi — boshlang''ich qoldiq qoidasi bilan bir xil (audit 2026-12-15, GL-3)',
  zz.ent(zz.src('invoice', 'i3', 'accr')),
  '^auto 2027-01-01 \| 4010D600000\{INV=i3,M=2027-01,S=st3\};4010K250000\{INV=i3,M=2027-01,S=st3\};6310D250000\{INV=i3,M=2027-01,S=st3,T=prepaid\};9030K600000:IN-01\{INV=i3,M=2027-01,S=st3\}$');

-- ---------- (D) himoya, bekor qilish ----------
select zz.chk('D1 qayta tasdiqlash, tuzish, o''zgartirish — rad',
  zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":99}')::text$x$) || ' | '
  || zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}')::text$x$) || ' | '
  || zz.as('U_ACC', $x$select public.fin_gl_opening_set('{"id":"gop_1","rev":99}')::text$x$),
  '^ERR 22023 \[fin:gl_opening_approved\].* \| ERR 22023 \[fin:gl_opening_approved\].* \| ERR 22023 \[fin:gl_opening_approved\]');
select zz.chk('D2a jadvalga to''g''ridan-to''g''ri yozish yo''q',
  zz.sys($x$update public.gl_opening_lines set debit = debit + 1 where account = '5010' returning id$x$), '^ERR 42501 \[fin:gl_rpc_only\]');
select set_config('iqror.gl_open_rpc', '1', false);
select zz.chk('D2b tasdiqlangan qatorlar o''zgarmaydi, boshlang''ich qoldiq o''chirilmaydi',
  zz.sys($x$update public.gl_opening_lines set note = 'x' where account = '5010' returning id$x$) || ' | '
  || zz.sys($x$delete from public.gl_openings where id = 'gop_1' returning id$x$),
  '^ERR 42501 \[fin:gl_immutable\].* \| ERR 42501 \[fin:gl_immutable\]');
select set_config('iqror.gl_open_rpc', '', false);
select zz.chk('D3 mijoz jadvalga yoza olmaydi; buxgalter o''qiydi, kassir ko''rmaydi',
  zz.as('U_DIR', $x$update public.gl_openings set note = 'x' returning id$x$) || ' | '
  || zz.as('U_ACC', 'select count(*)::text from public.gl_opening_lines') || '/' || zz.as('U_KAS', 'select count(*)::text from public.gl_opening_lines'),
  '^ERR 42501 .* \| 23/0$');
select zz.chk('D4 bekor qilish: buxgalter — rad, sababsiz — rad',
  zz.as('U_ACC', $x$select public.fin_gl_opening_void('{"id":"gop_1","reason":"Xato topildi"}')::text$x$) || ' | '
  || zz.as('U_DIR', $x$select public.fin_gl_opening_void('{"id":"gop_1","reason":"x"}')::text$x$),
  '^ERR 42501 \[fin:gl_rights\].* \| ERR 22023 \[fin:gl_reason\]');
select zz.chk('D5 Direktor bekor qiladi: 10 ta storno, bosh kitob qoldiqlari 0',
  zz.as('U_DIR', $x$select jsonb_array_length(public.fin_gl_opening_void('{"id":"gop_1","reason":"Sinov: bank qoldig''i xato"}') -> 'reversals')::text$x$)
  || ' ' || zz.q($x$select count(*) from (select l.account from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
                                           where e."sourceType" = 'gl_opening' or e."reversalOf" in (select x.id from public.gl_entries x where x."sourceType" = 'gl_opening')
                                           group by 1 having sum(l.debit - l.credit) <> 0) x$x$)
  || ' ' || zz.q($x$select string_agg(distinct kind || ' ' || day, ',' order by kind || ' ' || day) from public.gl_entries where kind <> 'auto'$x$) || ' ' || (zz.st() -> 'opening' ->> 'status'),
  '^10 0 opening 2027-01-01,storno 2027-01-01 void$');
select zz.chk('D6 qayta bekor qilish — rad; yangi tuzish — gop_2 (buxgalter qatorlarisiz)',
  zz.as('U_DIR', $x$select public.fin_gl_opening_void('{"id":"gop_1","reason":"Yana bir marta"}')::text$x$) || ' | '
  || zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}') ->> 'id'$x$) || ' '
  || zz.q($x$select count(*) from public.gl_opening_lines where "openingId" = 'gop_2' and origin = 'accountant'$x$) || ' ' || zz.opid(),
  '^ERR 22023 \[fin:gl_opening_void\].* \| gop_2 0 gop_2$');
select zz.chk('D7 yanvar qulflangan — yangi boshlang''ich qoldiq yozilmaydi: tayyorlik buni oldindan aytadi (period_locked; audit 2026-12-17, R6-2)',
  zz.raw($x$insert into public.gl_periods (id, status, "lockedAt") values ('2027-01', 'locked', now()) on conflict (id) do update set status = 'locked', "lockedAt" = now() returning id$x$) || ' '
  || zz.as('U_ACC', format($x$select public.fin_gl_opening_set('{"id":"gop_2","rev":%s,
      "lines":[{"account":"5710","debit":65000,"analytics":{"CH":"click"},"note":"31.12 Click o‘tkazmasi"},
               {"account":"8330","credit":1000000},{"account":"8710","credit":4090000},
               {"account":"6310","credit":10000,"analytics":{"S":"st9"},"note":"Sinov: 1C dagi avans"}],
      "controls":[{"account":"5010","debit":1200000},{"account":"5110","debit":5000000},{"account":"5530","debit":200000},
                  {"account":"4010","debit":1010000},{"account":"6310","credit":340000},{"account":"6390","credit":45000},
                  {"account":"6710","credit":2000000}]}') -> 'check' ->> 'ready'$x$, zz.rev())) || ' '
  || zz.as('U_DIR', format($x$select public.fin_gl_opening_approve('{"id":"gop_2","rev":%s}')::text$x$, zz.rev())) || ' '
  || zz.q($x$select status from public.gl_openings where id = 'gop_2'$x$),
  '^2027-01 false ERR 22023 \[fin:gl_opening_not_ready\].*period_locked.* draft$');
select zz.chk('D8 ichki funksiyalar mijozga yopiq',
  zz.as('U_DIR', $x$select app.fin_gl_open_calc('2027-01-01', 'fs_20261231_2')::text$x$), '^ERR 42501 .*permission denied');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
