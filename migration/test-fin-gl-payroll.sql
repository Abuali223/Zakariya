-- =====================================================================
-- test-fin-gl-payroll.sql — moliya ish rejasi 4-bosqichi, F4.7 (fin-gl-payroll.sql) sinovi: maosh hisoblash (PR-24) va soliqlar (PR-25…27).
--   (A) oy tugamagan — yozuv yo'q; (B) tasdiqlangan vedomost → oy oxiri yozuvi: lavozimdan xarajat hisobvarag'i, xodim tahlili,
--   ushlanma / o'rinbosarlik, nol qator tashlanadi, kartasiz va lavozimi noma'lum qator — ogohlantirish; qayta ishga tushirish — 0;
--   (C) soliq sozlamasi: huquq va tekshiruvlar; yoqilganda JShDS / INPS / ijtimoiy soliq, ozod xodim; stavka o'zgarsa — storno + v2;
--   (D) holat RPC: ismlar faqat Direktorga (FD-28); (E) vedomost qayta ochilsa — storno, ogohlantirish, MC-1 xatosi; qayta tasdiq — yangi
--   versiya; (G) sintetik oy: oy yopish MC-2 dan keyin 4210 = 0; qulf; qulflangan oy soliq yozuvi o'zgarmaydi; (H) tasdiqlanmagan oy.
--   Audit 2026-12-17 (R6-4): tasdiqlangan oyda JShDS — vedomost qatorida muhrlangani (payroll_lines.pit; payroll_submit ushlab qoladi), bosh
--   kitob uni sozlamadan qayta hisoblamaydi. Shu sabab soliqlar tasdiqdan keyin yoqilgan bu sinovda (C3) vedomost qayta yuborilgandek JShDS
--   qatorlarda muhrlanadi (C3b), qayta tasdiqda (E) — o'zgargan qator uchun qayta muhrlanadi; ijtimoiy soliq avvalgidek sozlamadan (C7).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-payroll.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-payroll.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
-- bosh kitobga qo'lda yozuv (F4.7 gacha jurnal ekrani yo'q — ichki funksiya orqali)
create or replace function zz.man(p_day date, p_lines text) returns text language sql as $$
  select app.fin_gl_insert('manual', p_day, 'Sinov yozuvi', p_lines::jsonb, null, null, 'U_ACC') ->> 'id' $$;
create or replace function zz.st(p_m text default '2027-01', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_close_state(%L)::text', p_m))) $$;
-- MC-1 xatolari (kod=daraja), sabablar
create or replace function zz.mc1(p_m text default '2027-01') returns text language sql as $$
  select coalesce(string_agg((i ->> 'code') || '=' || (i ->> 'level'), ',' order by i ->> 'code'), '-')
    from jsonb_array_elements(zz.st(p_m) -> 'mc1') i where i ->> 'level' in ('error', 'warn') $$;
create or replace function zz.rsn(p_m text default '2027-01') returns text language sql as $$
  select coalesce(string_agg(x, ',' order by x), '-') from jsonb_array_elements_text(zz.st(p_m) -> 'reasons') x $$;
-- yopish natijasi: yozildi/storno/o'zgarmagan/o'zgarish
create or replace function zz.run(p_m text default '2027-01', p_uid text default 'U_ACC', p_dry boolean default false) returns text language plpgsql as $$
declare r text; v jsonb;
begin
  r := zz.as(p_uid, format('select public.fin_gl_close_run(%L)::text', jsonb_build_object('period', p_m, 'dryRun', p_dry)));
  v := zz.js(r);
  if v is null then return r; end if;
  return (v ->> 'posted') || '/' || (v ->> 'reversed') || '/' || (v ->> 'unchanged') || '/' || (v ->> 'changes') || ' r=' || (v ->> 'result');
end $$;
create or replace function zz.conf(p_step text, p_uid text default 'U_ACC', p_note text default '', p_m text default '2027-01') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_close_confirm(%L) ->> %L', jsonb_build_object('period', p_m, 'step', p_step, 'note', p_note), 'confirmed')) $$;
-- yopish yozuvi (amaldagi versiya)
create or replace function zz.ce(p_kind text, p_ver int default 1, p_m text default '2027-01') returns text language sql as $$
  select zz.ent(zz.src('gl_close', p_m, p_kind, p_ver)) $$;
-- hisob qoldiqlari (kun oxirida, BT siz): hisob=summa
create or replace function zz.bal(p_to date, p_re text) returns text language sql as $$
  select coalesce(string_agg(account || '=' || trim_scale(b), ' ' order by account), '-')
    from (select l.account, sum(l.debit - l.credit) as b from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where e.day <= p_to and l.account ~ p_re group by 1 having sum(l.debit - l.credit) <> 0) x $$;
create or replace function zz.tb(p_to date) returns text language sql as $$ select zz.bal(p_to, '^9') $$;

-- sverka: yozildi/storno/o'zgarmagan/xato
create or replace function zz.sync() returns text language sql as $$
  select (r ->> 'posted') || '/' || (r ->> 'reversed') || '/' || (r ->> 'unchanged') || '/' || (r ->> 'failed')
    from (select app.fin_gl_sync('test', 'U_ACC') as r) x $$;
-- maosh yozuvi (amaldagi versiya)
create or replace function zz.pe(p_kind text, p_ver int default 1, p_m text default '2027-01') returns text language sql as $$
  select zz.ent(zz.src('payroll', p_m, p_kind, p_ver)) $$;
create or replace function zz.ps(p_uid text default 'U_ACC', p_m text default '2027-01') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_payroll_state(%L)::text', jsonb_build_object('month', p_m)))) $$;
create or replace function zz.tax(p jsonb, p_uid text default 'U_DIR') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_payroll_tax_set(%L)::text', p)) $$;
-- ochiq maosh muammolari: tur:manba
create or replace function zz.pp() returns text language sql as $$
  select coalesce(string_agg(kind || ':' || "sourceId", ',' order by kind, "sourceId"), '-')
    from public.gl_sync_problems where "resolvedAt" is null and "sourceType" = 'payroll' $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.teachers (id, "teacherId", name) values ('t1', 'T001', 'Sinov Ustoz Bir'), ('t2', 'T002', 'Sinov Ustoz Ikki');
insert into public.staff (id, "staffId", name, position) values ('s1', 'S001', 'Sinov Kassir Xodim', 'Kassir'),
  ('s2', 'S002', 'Sinov Qorovul', 'qorovul'), ('s3', 'S003', 'Sinov Yangi Lavozim', 'Sinovchi');
-- yanvar vedomosti (tasdiqlangan): t1 3 000 000 − 100 000 ushlanma + 50 000 o'rinbosarlik; t2 2 000 000; s1 1 500 000 (kassir → EX-03);
--   s2 — ushlanma nominaldan katta (0); s3 — noma'lum lavozim; S009 — kartaga bog'lanmagan qator
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('2027-01', 'approved', 'U_DIR', '2027-01-31 18:00+05');
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, deduction, "subBonus", advance, payable) values
  ('2027-01__teacher__T001', '2027-01', 'teacher', 'T001', 't1', 'Sinov Ustoz Bir', 3000000, 100000, 50000, 1000000, 1950000),
  ('2027-01__teacher__T002', '2027-01', 'teacher', 'T002', 't2', 'Sinov Ustoz Ikki', 2000000, 0, 0, 500000, 1500000),
  ('2027-01__staff__S001', '2027-01', 'staff', 'S001', 's1', 'Sinov Kassir Xodim', 1500000, 0, 0, 0, 1500000),
  ('2027-01__staff__S002', '2027-01', 'staff', 'S002', 's2', 'Sinov Qorovul', 1000000, 1200000, 0, 0, 0),
  ('2027-01__staff__S003', '2027-01', 'staff', 'S003', 's3', 'Sinov Yangi Lavozim', 800000, 0, 0, 0, 800000),
  ('2027-01__staff__S009', '2027-01', 'staff', 'S009', null, 'Sinov Kartasiz', 500000, 0, 0, 0, 500000);
insert into public.staff_advances (id, "teacherId", amount, month, date, method) values
  ('adv1', 'T001', 1000000, '2027-01', '2027-01-10', 'cash'), ('adv2', 'T002', 500000, '2027-01', '2027-01-12', 'cash');
update public.fin_channels set active = false;   -- kanallar bu sinovda ishlatilmaydi
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
-- avanslar (bank orqali — kassa kitobi bo'sh, F4.10 solishtiruvi 5010 = KO-4 mos qolsin; xodim kaliti kassa tomoni bilan bir xil)
select zz.chk('S1 avanslar bosh kitobda (4210, xodim bo''yicha)',
  (select count(*)::text from (values
    (zz.man('2027-01-10', '[{"account":"4210","debit":1000000,"analytics":{"E":"teachers:t1"}},{"account":"5110","credit":1000000,"articleId":"OP-08","analytics":{"B":"ba1"}}]')),
    (zz.man('2027-01-12', '[{"account":"4210","debit":500000,"analytics":{"E":"teachers:t2"}},{"account":"5110","credit":500000,"articleId":"OP-08","analytics":{"B":"ba1"}}]'))
  ) v(id) where id ~ '^gl_'), '^2$');

-- ---------- (A) oy tugamagan ----------
select zz.chk('A1 oy tugamagan — maosh yozuvi yo''q, muammo yo''q',
  zz.sync() || ' ' || zz.pe('accr') || ' ' || zz.pp(), '^0/0/0/0 - -$');

-- ---------- (B) hisoblash ----------
select zz.clock('2027-02-02 10:00+05');
select zz.chk('B1 oy tugadi — bitta hisoblash yozuvi (soliq o''chiq)', zz.sync(), '^1/0/0/0$');
select zz.chk('B2 yozuv: 31-yanvar, xodim bo''yicha (E, M), lavozimdan hisobvaraq va statiya; nol qator yo''q',
  zz.pe('accr'),
  '^auto 2027-01-31 \| 2010D2950000:EX-01\{E=teachers:t1,M=2027-01\};2010D2000000:EX-01\{E=teachers:t2,M=2027-01\};6710K1500000\{E=staff:s1,M=2027-01\};6710K800000\{E=staff:s3,M=2027-01\};6710K2950000\{E=teachers:t1,M=2027-01\};6710K2000000\{E=teachers:t2,M=2027-01\};6710K500000\{M=2027-01\};9420D1500000:EX-03\{E=staff:s1,M=2027-01\};9420D800000:EX-03\{E=staff:s3,M=2027-01\};9420D500000:EX-03\{M=2027-01\}$');
select zz.chk('B3 asos ismsiz; jami 7 750 000',
  (select basis || ' ' || trim_scale(amount) from public.gl_entries where id = zz.src('payroll', '2027-01', 'accr')),
  '^Ish haqi hisoblandi: 2027-01 vedomosti \(5 xodim\) 7750000$');
select zz.chk('B4 ogohlantirishlar: lavozim aniqlanmadi (s3, kartasiz), kartaga bog''lanmagan',
  zz.pp(), '^payroll_no_card:2027-01:S009,payroll_pos:2027-01:S003,payroll_pos:2027-01:S009$');
select zz.chk('B5 qayta ishga tushirish — 0 o''zgarish; soliq yozuvi yo''q',
  zz.sync() || ' ' || zz.pe('tax'), '^0/0/[0-9]+/0 -$');

-- ---------- (C) soliq sozlamasi ----------
select zz.chk('C1 huquq: buxgalter va kassir sozlay olmaydi',
  zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":12}', 'U_ACC') || ' | ' || zz.tax('{}', 'U_KAS'),
  '^ERR 42501 \[fin:gl_rights\].* \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('C2 tekshiruvlar: stavkasiz, INPS > JShDS, noto''g''ri oy, gacha < dan, stavka 100 dan katta, noma''lum xodim, noma''lum maydon',
  zz.tax('{"from":"2027-01","pit":12}') || ' | ' || zz.tax('{"from":"2027-01","pit":1,"inps":2,"social":12}') || ' | '
  || zz.tax('{"from":"2027-13","pit":12,"inps":0.1,"social":12}') || ' | ' || zz.tax('{"from":"2027-03","to":"2027-02","pit":12,"inps":0.1,"social":12}') || ' | '
  || zz.tax('{"from":"2027-01","pit":120,"inps":0.1,"social":12}') || ' | ' || zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":12,"noPit":["teachers:zz"]}') || ' | '
  || zz.tax('{"rate":1}'),
  '^ERR 22023 \[fin:pay_rate\].* \| ERR 22023 \[fin:pay_rate\].* \| ERR 22023 \[fin:pay_month\].* \| ERR 22023 \[fin:pay_range\].* \| ERR 22023 \[fin:pay_rate\].* \| ERR 22023 \[fin:pay_exempt\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('C3 Direktor yoqadi: yanvardan, 12 / 0,1 / 12; t2 (xorijiy) — ozod',
  zz.js(zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":12,"noPit":["teachers:t2"],"noSocial":["teachers:t2"]}')) #>> '{payTax,from}', '^2027-01$');
-- C3b (audit 2026-12-17, R6-4): soliqlar tasdiqdan keyin yoqildi — oy qayta ochilib qayta yuborilgandek JShDS qatorlarda muhrlanadi
--   (app.payroll_pit — payroll_submit bilan bir xil); muhrlanmagan (0) vedomostda bosh kitob JShDS yozmaydi — fin-paytax pit_withheld xatosi.
select null from (select zz.raw($x$update public.payroll_lines set pit = app.payroll_pit("runId", "personType", "refId", gross, deduction, "subBonus") where "runId" = '2027-01' returning 1$x$)) x;
select zz.chk('C4 sverka — soliq yozuvi qo''shildi', zz.sync(), '^1/0/[0-9]+/0$');
select zz.chk('C5 soliq yozuvi: JShDS, INPS (JShDS ichida), ijtimoiy soliq (EX-06, o''sha xarajat hisobvarag''i); t2 yo''q',
  zz.pe('tax'),
  '^auto 2027-01-31 \| 2010D354000:EX-06\{E=teachers:t1,M=2027-01\};6410D1500\{E=staff:s1,M=2027-01,TX=JShDS\};6410D800\{E=staff:s3,M=2027-01,TX=JShDS\};6410D2950\{E=teachers:t1,M=2027-01,TX=JShDS\};6410D500\{M=2027-01,TX=JShDS\};6410K180000\{E=staff:s1,M=2027-01,TX=JShDS\};6410K96000\{E=staff:s3,M=2027-01,TX=JShDS\};6410K354000\{E=teachers:t1,M=2027-01,TX=JShDS\};6410K60000\{M=2027-01,TX=JShDS\};6520K1500\{E=staff:s1,M=2027-01,TX=INPS\};6520K180000\{E=staff:s1,M=2027-01,TX=Ijtimoiy soliq\};6520K800\{E=staff:s3,M=2027-01,TX=INPS\};6520K96000\{E=staff:s3,M=2027-01,TX=Ijtimoiy soliq\};6520K2950\{E=teachers:t1,M=2027-01,TX=INPS\};6520K354000\{E=teachers:t1,M=2027-01,TX=Ijtimoiy soliq\};6520K500\{M=2027-01,TX=INPS\};6520K60000\{M=2027-01,TX=Ijtimoiy soliq\};6710D180000\{E=staff:s1,M=2027-01\};6710D96000\{E=staff:s3,M=2027-01\};6710D354000\{E=teachers:t1,M=2027-01\};6710D60000\{M=2027-01\};9420D180000:EX-06\{E=staff:s1,M=2027-01\};9420D96000:EX-06\{E=staff:s3,M=2027-01\};9420D60000:EX-06\{M=2027-01\}$');
select zz.chk('C6 qoldiqlar: 6410 = −684 250, 6520 = −695 750, 6710 = −7 060 000; xarajat 2010 / 9420',
  zz.bal('2027-01-31', '^(2010|9420|6410|6520|6710)$'), '^2010=5304000 6410=-684250 6520=-695750 6710=-7060000 9420=3136000$');
select zz.chk('C7 ijtimoiy soliq stavkasi o''zgardi (15) — soliq yozuvi storno + v2, hisoblash o''zgarmaydi',
  (zz.js(zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":15,"noPit":["teachers:t2"],"noSocial":["teachers:t2"]}')) #>> '{payTax,social}') || ' '
  || zz.sync() || ' ' || zz.bal('2027-01-31', '^6520$') || ' ' || (zz.pe('tax', 2) ~ '6520K442500\{E=teachers:t1,M=2027-01,TX=Ijtimoiy soliq\}')::text,
  '^15 1/1/[0-9]+/0 6520=-868250 true$');

-- ---------- (D) holat RPC ----------
select zz.chk('D1 Direktor: jami, statiyalar, ismlar, sinxron',
  (select concat_ws(' ', s #>> '{totals,n}', s #>> '{totals,amount}', s #>> '{totals,pit}', s #>> '{totals,inps}', s #>> '{totals,social}',
                    (select string_agg((a ->> 'art') || '=' || (a ->> 'amount'), ',' order by a ->> 'art') from jsonb_array_elements(s -> 'byArticle') a),
                    s #>> '{names,teachers:t1}', s ->> 'masked', s #>> '{synced,accr}', s #>> '{synced,tax}', s #>> '{run,status}', s #>> '{tax,on}', s ->> 'canSet')
     from (select zz.ps('U_DIR') as s) x),
  '^5 7750000 690000 5750 862500 EX-01=4950000,EX-03=2800000 Sinov Ustoz Bir false true true approved true true$');
select zz.chk('D2 buxgalter: ismsiz (FD-28), sozlay olmaydi, sverka qila oladi; ozod belgisi',
  (select concat_ws(' ', s ->> 'masked', coalesce(s ->> 'names', 'null'), s ->> 'canSet', s ->> 'canSync',
                    (select p ->> 'noPit' from jsonb_array_elements(s -> 'people') p where p ->> 'e' = 'teachers:t2'))
     from (select zz.ps() as s) x),
  '^true null false true true$');
select zz.chk('D3 kassir — rad; noto''g''ri oy — rad',
  zz.as('U_KAS', $x$select public.fin_gl_payroll_state('{}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_payroll_state('{"month":"2027-1"}')::text$x$),
  '^ERR 42501 \[fin:gl_rights\].* \| ERR 22023 \[fin:pay_month\]');

-- ---------- (E) qayta ochish va qayta tasdiq ----------
select null from (select zz.raw($x$update public.payroll_runs set status = 'returned' where id = '2027-01' returning 1$x$)) x;
select zz.chk('E1 vedomost qayta ochildi — ikkala yozuv storno, ogohlantirish, MC-1 xatosi',
  zz.sync() || ' ' || zz.bal('2027-01-31', '^(6710|6410|6520)$') || ' ' || zz.pp() || ' ' || zz.mc1(),
  '^0/2/[0-9]+/0 - payroll_unapproved:2027-01 .*payroll=error');
select null from (select zz.raw($x$update public.payroll_lines set "subBonus" = 100000, pit = app.payroll_pit("runId", "personType", "refId", gross, deduction, 100000) where id = '2027-01__teacher__T001' returning 1$x$)) x;
select null from (select zz.raw($x$update public.payroll_runs set status = 'approved' where id = '2027-01' returning 1$x$)) x;
select zz.chk('E2 qayta tasdiq (t1 o''rinbosarlik 100 000) — hisoblash v2, soliq v3; ogohlantirish yopildi',
  zz.sync() || ' ' || (zz.pe('accr', 2) ~ '2010D3000000:EX-01\{E=teachers:t1')::text || ' ' || (zz.pe('tax', 3) <> '-')::text || ' '
  || zz.bal('2027-01-31', '^6710$') || ' ' || (zz.pp() !~ 'unapproved')::text,
  '^2/0/[0-9]+/0 true true 6710=-7104000 true$');

-- ---------- (G) sintetik oy: oy yopish, 4210 = 0, qulf ----------
select zz.chk('G1 MC-1: vedomost bandi ok (faqat ogohlantirishlar), pul jadvallari qulfi', zz.mc1(), '^daylock=error,syncProblems=warn$');
select zz.chk('G2 yopish: MC-2 avanslar xodim bo''yicha hisobga olindi',
  (zz.run() ~ '^[0-9]+/0/0/[0-9]+ ')::text || ' ' || zz.ce('mc02_1'),
  '^true close 2027-01-31 \| 4210K1000000\{E=teachers:t1\};4210K500000\{E=teachers:t2\};6710D1000000\{E=teachers:t1\};6710D500000\{E=teachers:t2\}$');
select zz.chk('G3 qabul mezoni: 31-yanvar holatida 4210 = 0; 9xxx = 0; 6710 = hisoblangan − JShDS − avans',
  zz.bal('2027-01-31', '^(4210|6710)$') || ' | ' || zz.tb('2027-01-31'), '^6710=-5604000 \| -$');
select null from (select zz.raw($x$update public.fin_org set "lockedThrough" = '2027-01-31' where id = 'main' returning 1$x$)) x;
select zz.chk('G4 tasdiqlar (MC-1 ogohlantirishlari izoh bilan) va qulf',
  zz.conf('mc01', p_note => 'Lavozim ogohlantirishlari ko''rildi') || zz.conf('mc03', p_note => 'Eskirish yo''q') || zz.conf('mc04', p_note => 'Kelgusi davr xarajatlari yo''q')
  || zz.conf('mc05', p_note => 'Soliqlar avtomatik') || zz.conf('mc12', p_note => '8840 yo''q') || ' '
  || (zz.js(zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true, 'Yanvar yopildi')::text$x$)) ->> 'status'),
  '^truetruetruetruetrue locked$');
select zz.chk('G5 qulflangan oy: t2 ozodligi olib tashlansa ham soliq yozuvi o''zgarmaydi; holat «qulflangan»',
  (zz.js(zz.tax('{"from":"2027-01","pit":12,"inps":0.1,"social":15}')) #>> '{payTax,from}') || ' ' || zz.sync() || ' '
  || (select count(*)::text from public.gl_entries where "sourceType" = 'payroll') || ' ' || (zz.ps() ->> 'locked'),
  '^2027-01 0/0/[0-9]+/0 8 true$');

-- ---------- (H) tasdiqlanmagan oy ----------
set local session_replication_role = replica;
insert into public.staff_advances (id, "teacherId", amount, month, date, method) values ('adv3', 'T001', 300000, '2027-02', '2027-02-10', 'cash');
set local session_replication_role = origin;
select zz.clock('2027-03-02 10:00+05');
select zz.chk('H1 fevral: avans berilgan, vedomost yo''q — ogohlantirish va MC-1 xatosi; yozuv yo''q',
  zz.sync() || ' ' || (zz.pp() ~ 'payroll_unapproved:2027-02')::text || ' ' || (zz.mc1('2027-02') ~ 'payroll=error')::text || ' ' || zz.pe('accr', 1, '2027-02'),
  '^0/0/[0-9]+/0 true true -$');
select zz.chk('H2 soliq sozlamasini o''chirish (dan bo''sh) — qabul qilinadi',
  zz.tax('{}'), '"from": null');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
