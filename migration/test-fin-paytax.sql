-- =====================================================================
-- test-fin-paytax.sql — moliya ish rejasi 6-bosqichi, F6.3 (fin-paytax.sql) sinovi: maosh soliqlari moduli va INPS reyestri.
--   (A) huquq; (B) stavka kiritilmagan — xato belgisi, ismlar faqat Direktorga (FD-28); (C) stavkalar → xodim bo'yicha JShDS / INPS /
--   ijtimoiy soliq, ozod xodim, bosh kitob bilan mos; (D) topshirilgan hisobot: tekshiruvlar, farq, mos; (E) stavka o'zgarsa — bosh kitob
--   farqi, sverkadan keyin mos; (F) muddat (15-sana): hisobot yo'q / to'lov kam → to'lov yozuvi bilan yopiladi; (G) Direktor belgini
--   o'chiradi; himoya trigger; oylar ro'yxati. audit 2026-12-15: (E4) vedomostda ushlab qolingan JShDS hisobdan farq qilsa — pit_withheld
--   (A2-F2); (F1b) boshqa soliq to'lovi (OP-14, statiyasiz 6520) maosh soliqlari to'loviga qo'shilmaydi (A2-F11).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-paytax.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-paytax.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.man(p_day date, p_lines text) returns text language sql as $$
  select app.fin_gl_insert('manual', p_day, 'Sinov yozuvi', p_lines::jsonb, null, null, 'U_ACC') ->> 'id' $$;
create or replace function zz.sync() returns text language sql as $$
  select (r ->> 'posted') || '/' || (r ->> 'reversed') || '/' || (r ->> 'unchanged') || '/' || (r ->> 'failed')
    from (select app.fin_gl_sync('test', 'U_ACC') as r) x $$;
create or replace function zz.tax(p jsonb, p_uid text default 'U_DIR') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_payroll_tax_set(%L)::text', p)) $$;

-- holat (o'qish) va hisobot saqlash
create or replace function zz.st(p_uid text default 'U_ACC', p_m text default '2027-01') returns jsonb language sql volatile as $$
  select zz.js(zz.as(p_uid, format('select public.fin_ptax_state(%L)::text', jsonb_build_object('month', p_m)))) $$;
create or replace function zz.rep(p jsonb, p_uid text default 'U_ACC') returns text language sql volatile as $$
  select zz.as(p_uid, format('select public.fin_ptax_report_save(%L)::text', p)) $$;
-- muammolar: kod=daraja
create or replace function zz.pr(p_uid text default 'U_ACC', p_m text default '2027-01') returns text language sql volatile as $$
  select coalesce(string_agg((i ->> 'code') || '=' || (i ->> 'level'), ',' order by i ->> 'code'), '-')
    from jsonb_array_elements(zz.st(p_uid, p_m) -> 'problems') i $$;
create or replace function zz.tot(p_uid text default 'U_ACC', p_m text default '2027-01') returns text language sql volatile as $$
  select t ->> 'n' || ' ' || (t ->> 'amount') || ' ' || (t ->> 'pit') || ' ' || (t ->> 'inps') || ' ' || (t ->> 'social') || ' ' || (t ->> 'net')
    from (select zz.st(p_uid, p_m) -> 'totals' as t) x $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.teachers (id, "teacherId", name) values ('t1', 'T001', 'Sinov Ustoz Bir'), ('t2', 'T002', 'Sinov Ustoz Ikki');
insert into public.staff (id, "staffId", name, position) values ('s1', 'S001', 'Sinov Kassir Xodim', 'Kassir'),
  ('s2', 'S002', 'Sinov Qorovul', 'qorovul'), ('s3', 'S003', 'Sinov Yangi Lavozim', 'Sinovchi');
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('2027-01', 'approved', 'U_DIR', '2027-01-31 18:00+05');
-- pit — vedomostda ushlab qolingan JShDS (audit 2026-12-15, A2-F2: payroll_submit muhrlaydi; bu yerda — soliqlar yanvardan 12 % bilan
--   yuborilgandek: t2 ozod, S002 hisoblangani 0); payable = hisoblangan − JShDS.
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, deduction, "subBonus", advance, payable, pit) values
  ('2027-01__teacher__T001', '2027-01', 'teacher', 'T001', 't1', 'Sinov Ustoz Bir', 3000000, 100000, 50000, 0, 2596000, 354000),
  ('2027-01__teacher__T002', '2027-01', 'teacher', 'T002', 't2', 'Sinov Ustoz Ikki', 2000000, 0, 0, 0, 2000000, 0),
  ('2027-01__staff__S001', '2027-01', 'staff', 'S001', 's1', 'Sinov Kassir Xodim', 1500000, 0, 0, 0, 1320000, 180000),
  ('2027-01__staff__S002', '2027-01', 'staff', 'S002', 's2', 'Sinov Qorovul', 1000000, 1200000, 0, 0, 0, 0),
  ('2027-01__staff__S003', '2027-01', 'staff', 'S003', 's3', 'Sinov Yangi Lavozim', 800000, 0, 0, 0, 704000, 96000),
  ('2027-01__staff__S009', '2027-01', 'staff', 'S009', null, 'Sinov Kartasiz', 500000, 0, 0, 0, 440000, 60000);
update public.fin_channels set active = false;
set local session_replication_role = origin;
select zz.clock('2027-02-02 10:00+05');

-- ---------- (A) huquq ----------
select zz.chk('A1 kassir va anonim — ruxsat yo''q; buxgalter o''qiydi',
  zz.as('U_KAS', 'select public.fin_ptax_state(''{}'')::text') || ' | ' || zz.as(null, 'select public.fin_ptax_state(''{}'')::text') || ' | '
  || (zz.st() ->> 'month'),
  '^ERR 42501 \[fin:ptax_rights\].* \| ERR 42501 .* \| 2027-01$');
select zz.chk('A2 oy: noto''g''ri, kelajak',
  zz.as('U_ACC', 'select public.fin_ptax_state(''{"month":"2027-13"}'')::text') || ' | ' || zz.as('U_ACC', 'select public.fin_ptax_state(''{"month":"2027-03"}'')::text'),
  '^ERR 22023 \[fin:ptax_month\].* \| ERR 22023 \[fin:ptax_month\]');

-- ---------- (B) stavka yo'q ----------
select zz.chk('B1 stavka kiritilmagan — no_rates, soliq 0, hisoblangan 7 750 000 (5 xodim, nol qator yo''q)',
  zz.pr() || ' ' || zz.tot(), '^no_rates=error 5 7750000 0 0 0 7750000$');
select zz.chk('B2 ismlar faqat Direktorga: buxgalterda yashirin, Direktorda bor',
  coalesce((zz.st() -> 'people') -> 0 ->> 'name', '-') || ' ' || (zz.st() ->> 'masked') || ' | ' || ((zz.st('U_DIR') -> 'people') -> 0 ->> 'name') || ' ' || (zz.st('U_DIR') ->> 'masked'),
  '^- true \| Sinov Kassir Xodim false$');

-- ---------- (C) stavkalar ----------
select zz.chk('C1 Direktor yoqadi (yanvardan, 12 / 0,1 / 12; t2 ozod), sverka — hisoblash + soliq yozuvi',
  (zz.js(zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":12,"noPit":["teachers:t2"],"noSocial":["teachers:t2"]}')) #>> '{payTax,from}') || ' ' || zz.sync(),
  '^2027-01 2/0/[0-9]+/0$');
select zz.chk('C2 jami: JShDS 690 000, INPS 5 750, ijtimoiy 690 000, qo''lga 7 060 000; muammo yo''q (muddat 15-fevral)',
  zz.tot() || ' ' || zz.pr() || ' ' || (zz.st() ->> 'due') || ' ' || (zz.st() ->> 'autoGl'), '^5 7750000 690000 5750 690000 7060000 - 2027-02-15 true$');
select zz.chk('C3 bosh kitob bilan mos; to''lanishi kerak: 6410 = 684 250, 6520 = 695 750',
  (zz.st() -> 'gl' ->> 'pit') || '/' || (zz.st() -> 'gl' ->> 'inps') || '/' || (zz.st() -> 'gl' ->> 'social') || ' '
  || (zz.st() -> 'pay' ->> 'need6410') || ' ' || (zz.st() -> 'pay' ->> 'need6520'),
  '^690000/5750/690000 684250 695750$');
select zz.chk('C4 INPS reyestri: xodim bo''yicha; t2 ozod (JShDS 0, INPS 0); kartasiz qator kalitsiz',
  (select string_agg(coalesce(p ->> 'e', '-') || ':' || (p ->> 'inps') || ':' || (p ->> 'pit') || ':' || (p ->> 'noPit'), ' ' order by p ->> 'pid')
     from jsonb_array_elements(zz.st() -> 'people') p),
  '^staff:s1:1500:180000:false staff:s3:800:96000:false -:500:60000:false teachers:t1:2950:354000:false teachers:t2:0:0:true$');

-- ---------- (D) topshirilgan hisobot ----------
select zz.chk('D1 tekshiruvlar: kassir, oy tugamagan, INPS > JShDS, sana oy ichida, kelajak sana, manfiy, noma''lum maydon',
  zz.rep('{"month":"2027-01","pit":1,"inps":0,"social":1,"filedOn":"2027-02-01"}', 'U_KAS') || ' | '
  || zz.rep('{"month":"2027-02","pit":1,"inps":0,"social":1,"filedOn":"2027-02-01"}') || ' | '
  || zz.rep('{"month":"2027-01","pit":1,"inps":2,"social":1,"filedOn":"2027-02-01"}') || ' | '
  || zz.rep('{"month":"2027-01","pit":1,"inps":0,"social":1,"filedOn":"2027-01-30"}') || ' | '
  || zz.rep('{"month":"2027-01","pit":1,"inps":0,"social":1,"filedOn":"2027-02-05"}') || ' | '
  || zz.rep('{"month":"2027-01","pit":-1,"inps":0,"social":1,"filedOn":"2027-02-01"}') || ' | '
  || zz.rep('{"month":"2027-01","pit":1,"inps":0,"social":1,"filedOn":"2027-02-01","x":1}'),
  '^ERR 42501 \[fin:ptax_rights\].* \| ERR 22023 \[fin:ptax_month\].* \| ERR 22023 \[fin:ptax_amount\].* \| ERR 22023 \[fin:ptax_date\].* \| ERR 22023 \[fin:ptax_date\].* \| ERR 22023 \[fin:ptax_amount\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('D2 hisobotda JShDS boshqacha — report_diff xatosi',
  (zz.js(zz.rep('{"month":"2027-01","pit":680000,"inps":5750,"social":690000,"filedOn":"2027-02-01"}')) ->> 'ok') || ' ' || zz.pr(),
  '^false report_diff=error$');
select zz.chk('D3 to''g''rilandi — hisobot bilan mos; kim kiritgani',
  (zz.js(zz.rep('{"month":"2027-01","pit":690000,"inps":5750,"social":690000,"filedOn":"2027-02-01","note":"Soliq kabinetida"}')) ->> 'ok') || ' '
  || (zz.st() -> 'report' ->> 'byName') || ' ' || (zz.st() -> 'report' ->> 'filedOn'),
  '^true Sinov Buxgalter 2027-02-01$');

-- ---------- (E) stavka o'zgardi ----------
select zz.chk('E1 ijtimoiy soliq 15 — sverkagacha bosh kitob va hisobot farqi',
  (zz.js(zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":15,"noPit":["teachers:t2"],"noSocial":["teachers:t2"]}')) #>> '{payTax,social}') || ' ' || zz.pr(),
  '^15 gl_diff=error,report_diff=error$');
select zz.chk('E2 sverkadan keyin bosh kitob mos (ijtimoiy 862 500), hisobot farqi qoladi',
  zz.sync() || ' ' || (zz.st() -> 'gl' ->> 'social') || ' ' || zz.pr(), '^1/1/[0-9]+/0 862500 report_diff=error$');
select zz.chk('E3 hisobot yangilandi — mos',
  zz.js(zz.rep('{"month":"2027-01","pit":690000,"inps":5750,"social":862500,"filedOn":"2027-02-02"}')) ->> 'ok', '^true$');
-- audit 2026-12-15 (A2-F2): JShDS stavkasi vedomost tasdiqlangandan keyin o'zgardi (13 %) — vedomostda ushlab qolingani (690 000) hisobdan
--   (747 500) farq qiladi: xodimlarga ushlanmagan soliq — pit_withheld xatosi (oyni qayta ochib, qayta yuborish kerak); qaytarilsa — mos.
select zz.chk('E4 JShDS stavkasi tasdiqdan keyin o''zgardi — vedomostda ushlangani farq qiladi (pit_withheld), qaytarilgach mos',
  (zz.js(zz.tax('{"from":"2027-01","pit":13,"inps":0.1,"social":15,"noPit":["teachers:t2"],"noSocial":["teachers:t2"]}')) #>> '{payTax,pit}') || ' '
  || zz.pr() || ' ' || (zz.st() ->> 'withheld') || ' | '
  || (zz.js(zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":15,"noPit":["teachers:t2"],"noSocial":["teachers:t2"]}')) #>> '{payTax,pit}') || ' ' || zz.pr(),
  '^13 gl_diff=error,pit_withheld=error,report_diff=error 690000 \| 12 -$');

-- ---------- (F) muddat ----------
select zz.clock('2027-02-20 10:00+05');
select zz.chk('F1 15-fevraldan keyin, to''lov yo''q — paid_short ogohlantirish',
  zz.pr() || ' ' || (zz.st() -> 'pay' ->> 'paid6410') || ' ' || (zz.st() -> 'pay' ->> 'need6520'), '^paid_short=warn 0 868250$');
-- audit 2026-12-15 (A2-F11): muddatgacha boshqa soliqlar (OP-14 — mol-mulk solig'i, statiyasiz 6520 debeti) to'langan — maosh soliqlari
--   to'lovi hisoblanmaydi (avval 684 250 / 868 250 «to'langan» bo'lib, ogohlantirish yo'qolardi)
select zz.chk('F1b boshqa soliq to''lovi (OP-14 → 6410; 6520 debeti statiyasiz / tahlilsiz) maosh soliqlari to''loviga qo''shilmaydi — paid_short qoladi',
  (select count(*)::text from (values
    (zz.man('2027-02-08', '[{"account":"6410","debit":684250,"articleId":"OP-14"},{"account":"5110","credit":684250,"articleId":"OP-14","analytics":{"B":"ba1"}}]')),
    (zz.man('2027-02-08', '[{"account":"6520","debit":868250},{"account":"5110","credit":868250,"articleId":"OP-14","analytics":{"B":"ba1"}}]'))
  ) v(id) where id ~ '^gl_') || ' ' || zz.pr() || ' ' || (zz.st() -> 'pay' ->> 'paid6410') || ' ' || (zz.st() -> 'pay' ->> 'paid6520'),
  '^2 paid_short=warn 0 0$');
select zz.chk('F2 bankdan 10-fevral to''lov (Dt 6410 / 6520 Kt 5110) — muammo yo''q',
  (select count(*)::text from (values
    (zz.man('2027-02-10', '[{"account":"6410","debit":684250,"analytics":{"TX":"JShDS"}},{"account":"5110","credit":684250,"articleId":"OP-12","analytics":{"B":"ba1"}}]')),
    (zz.man('2027-02-10', '[{"account":"6520","debit":868250,"analytics":{"TX":"INPS"}},{"account":"5110","credit":868250,"articleId":"OP-13","analytics":{"B":"ba1"}}]'))
  ) v(id) where id ~ '^gl_') || ' ' || zz.pr() || ' ' || (zz.st() -> 'pay' ->> 'paid6410') || ' ' || (zz.st() -> 'pay' ->> 'paid6520'),
  '^2 - 684250 868250$');
select zz.chk('F3 muddatdan keyin topshirilgan hisobot — report_late ogohlantirish',
  (zz.js(zz.rep('{"month":"2027-01","pit":690000,"inps":5750,"social":862500,"filedOn":"2027-02-18"}')) ->> 'ok') || ' ' || zz.pr(),
  '^false report_late=warn$');

-- ---------- (G) o'chirish, himoya, oylar ----------
select zz.chk('G1 belgini buxgalter o''chira olmaydi; Direktor o''chiradi — hisobot yo''q xatosi',
  zz.rep('{"month":"2027-01","clear":true}') || ' | ' || (zz.js(zz.rep('{"month":"2027-01","clear":true}', 'U_DIR')) ->> 'cleared') || ' ' || zz.pr(),
  '^ERR 42501 \[fin:ptax_rights\].* \| true report_missing=error$');
select zz.chk('G2 himoya: to''g''ridan-to''g''ri yozuv rad etiladi (egasi ham, foydalanuvchi ham)',
  zz.sys('insert into public.fin_ptax_reports (month, pit, inps, social, "filedOn") values (''2027-01'', 1, 0, 1, ''2027-02-01'') returning month') || ' | '
  || zz.as('U_DIR', 'insert into public.fin_ptax_reports (month, pit, inps, social, "filedOn") values (''2027-01'', 1, 0, 1, ''2027-02-01'') returning month'),
  '^ERR 42501 \[fin:ptax_rpc_only\].* \| ERR 42501 ');
select zz.chk('G3 oylar ro''yxati: vedomost oylari, hisobot belgisi; Direktor o''chira oladi, buxgalter yo''q',
  (zz.st() -> 'months' -> 0 ->> 'month') || ' ' || (zz.st() -> 'months' -> 0 ->> 'reported') || ' ' || (zz.st() ->> 'canClear') || ' ' || (zz.st('U_DIR') ->> 'canClear'),
  '^2027-01 false false true$');
select zz.chk('G4 bo''sh oy — oxirgi tugagan oy (yanvar)', zz.st('U_ACC', '') ->> 'month', '^2027-01$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
