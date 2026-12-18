-- =====================================================================
-- test-fin-gl-close.sql — moliya ish rejasi 4-bosqichi, F4.5 (fin-gl-close.sql) sinovi: oy yopish yordamchisi MC-1…MC-13 va oy qulfi.
--   (A) oy tugamagan — yopilmaydi, qulflanmaydi; (B) MC-1: kanal oyi yopilmagan va pul jadvallari qulfi — xato, ishga tushirish va MC-1
--   tasdig'i rad, dryRun ishlaydi [audit 2026-12-15 (A2-F9): B6 — Direktor tasdig'ini kutayotgan HR / MM o'z maosh qatori — qulf darvozasi
--   xatosi]; (C) yopish: MC-2, MC-6 (+ 1-kuni teskarisi), MC-7 … MC-11, 9xxx = 0, natija; qayta bajarish — 0 o'zgarish;
--   (D) kechikkan yozuv — yangi versiyalar (storno + v2), pul jadvallari kun qulfi ostida ham; (E) qulf: tasdiqlarsiz rad, buxgalter
--   qulflay olmaydi, keyin Direktor qulflaydi; qulflangan oy — yopish va tasdiq rad; (G) ketma-ketlik, fevral, dekabr (8710 → 8720);
--   (H) huquqlar va himoya; (I) qayta ochish va qayta yopish — 0 o'zgarish; tasdiqlar bekor, yangidan tasdiqlanadi (audit 2026-12-17, R6-1).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-close.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-close.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
-- F4.10: o'quvchi kartochkasi bosh kitobdagi 4010 − 6310 bilan mos bo'lsin (MC-1 «recon»): boshlanishdan oldingi oy fakturalari
--   (sverka ularni yozmaydi) — st1 qarzi 900 000, st2 to'langan va 200 000 avans
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "grossAmount", "discountParts", discount, "createdAt") values
  ('i1', 'st1', 'Sinov Bola Bir', '2026-12', 900000, 0, 'unpaid', 900000, '{}', 0, '2026-12-01 08:00+05'),
  ('i2', 'st2', 'Sinov Bola Ikki', '2026-12', 500000, 500000, 'paid', 500000, '{}', 0, '2026-12-01 08:00+05');
insert into public.student_credit (id, "studentId", credit) values ('st2', 'st2', 200000);
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
-- yanvar: daromad 1 500 000 (st1 1 000 000, st2 500 000), chegirma 100 000, st2 dan 700 000 bankka (200 000 oldindan to'lov),
--   tannarx 300 000 (o'qituvchi t1, avansi 100 000), ma'muriy xarajat 200 000 (c1), c2 ga 50 000 oldindan to'lov, INPS 30 000 ortiqcha
select zz.chk('S1 yanvar yozuvlari',
  (select count(*)::text from (values
    (zz.man('2027-01-05', '[{"account":"4010","debit":1000000,"analytics":{"S":"st1"}},{"account":"4010","debit":500000,"analytics":{"S":"st2"}},{"account":"9030","credit":1500000,"articleId":"IN-01"}]')),
    (zz.man('2027-01-06', '[{"account":"9050","debit":100000,"articleId":"IN-05"},{"account":"4010","credit":100000,"analytics":{"S":"st1"}}]')),
    (zz.man('2027-01-10', '[{"account":"5110","debit":700000,"articleId":"IN-01","analytics":{"B":"ba1"}},{"account":"4010","credit":700000,"analytics":{"S":"st2"}}]')),
    (zz.man('2027-01-15', '[{"account":"2010","debit":300000,"articleId":"EX-01"},{"account":"6710","credit":300000,"analytics":{"E":"t1"}}]')),
    (zz.man('2027-01-12', '[{"account":"4210","debit":100000,"analytics":{"E":"t1"}},{"account":"5110","credit":100000,"articleId":"OP-09","analytics":{"B":"ba1"}}]')),
    (zz.man('2027-01-16', '[{"account":"9420","debit":200000,"articleId":"EX-10"},{"account":"6010","credit":200000,"analytics":{"C":"c1"}}]')),
    (zz.man('2027-01-17', '[{"account":"6010","debit":50000,"analytics":{"C":"c2"}},{"account":"5110","credit":50000,"articleId":"EX-10","analytics":{"B":"ba1"}}]')),
    (zz.man('2027-01-18', '[{"account":"6410","debit":30000,"analytics":{"TX":"inps"}},{"account":"5110","credit":30000,"articleId":"OP-14","analytics":{"B":"ba1"}}]'))
  ) v(id) where id ~ '^gl_'), '^8$');

-- ---------- (A) oy tugamagan ----------
select zz.chk('A1 oy tugamagan — yopilmaydi, tasdiqlanmaydi, qulflanmaydi',
  zz.run() || ' | ' || zz.conf('mc03') || ' | ' || zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true)::text$x$),
  '^ERR 22023 \[fin:gl_close_month\].* \| ERR 22023 \[fin:gl_close_month\].* \| ERR 22023 \[fin:gl_lock_day\]');
select zz.chk('A2 holat: joriy oy, tugamagan, ishga tushirib bo''lmaydi',
  (zz.st() ->> 'period') || ' ' || (zz.st() ->> 'ended') || ' ' || (zz.st() ->> 'canRun') || ' ' || (zz.st() -> 'runReasons')::text,
  '^2027-01 false false \["not_ended", "mc1_errors"\]$');
select zz.chk('A3 noto''g''ri / boshlanishdan oldingi / kelajakdagi oy',
  zz.as('U_ACC', $x$select public.fin_gl_close_state('2027-13')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_close_state('2026-12')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_close_state('2027-03')::text$x$),
  '^ERR 22023 \[fin:gl_period\].* \| ERR 22023 \[fin:gl_before_start\].* \| ERR 22023 \[fin:gl_future\]');

-- ---------- (B) MC-1 ----------
select zz.clock('2027-02-03 10:00+05');
select zz.chk('B1 holat (oy berilmasa — qulflanmagan eng eski oy): tugagan; MC-1 xatolari — kanal oylari va pul jadvallari qulfi',
  (zz.st(null) ->> 'period') || ' ' || (zz.st() ->> 'ended') || ' ' || zz.mc1(), '^2027-01 true ch5710=error,daylock=error$');
select zz.chk('B2 kanal oylari yopilmagan — ishga tushirish va MC-1 tasdig''i rad',
  zz.run() || ' | ' || zz.conf('mc01'), '^ERR 22023 \[fin:gl_close_not_ready\].* \| ERR 22023 \[fin:gl_close_not_ready\]');
select zz.chk('B3 dryRun — yozmasdan rejadagi yozuvlar (8 ta), natija 900 000',
  zz.run(p_dry => true) || ' ' || (select count(*)::text from public.gl_entries where kind = 'close'), '^0/0/0/8 r=900000 0$');
select zz.chk('B4 qadamlar holati (MC-1 to''xtagan, avtomatik qadamlar kutmoqda, MC-13 to''xtagan)',
  (select string_agg((x ->> 'code') || '=' || (x ->> 'status'), ' ') from jsonb_array_elements(zz.st() -> 'steps') x),
  '^MC-1=blocked MC-2=todo MC-3=todo MC-4=todo MC-5=todo MC-6=todo MC-7=todo MC-8=todo MC-9=todo MC-10=todo MC-11=todo MC-12=todo MC-13=blocked$');
-- kanallar hali ishlatilmaydi (sinov) — o'chiramiz; endi faqat pul jadvallari qulfi (u faqat oy qulfini to'xtatadi)
select null from (select zz.raw($x$update public.fin_channels set active = false returning 1$x$)) x;
select zz.chk('B5 MC-1: faqat pul jadvallari qulfi qoldi, ishga tushirish mumkin',
  zz.mc1() || ' ' || (zz.st() ->> 'canRun'), '^daylock=error true$');
-- audit 2026-12-15 (A2-F9): HR / Moliya menejerining o'z maosh qatori Direktor tasdig'ini kutmoqda — MC-1 xatosi (faqat qulfni to'xtatadi):
--   qulfdan keyin vedomost qatori o'zgarmaydi, Direktor tasdiqlay olmasdi va bu maosh davr qayta ochilguncha berilmasdi. Savepoint ichida.
savepoint f9;
set local session_replication_role = replica;
insert into public.payroll_runs (id, status) values ('2027-01', 'approved');
insert into public.payroll_lines (id, "runId", "personType", "personId", gross, payable, "needsDirector") values
  ('2027-01__staff__S9', '2027-01', 'staff', 'S9', 1000000, 1000000, true);
set local session_replication_role = origin;
select coalesce((select (i ->> 'level') || ':' || (i ->> 'n') || ':' || (i ->> 'gate') from jsonb_array_elements(zz.st() -> 'mc1') i where i ->> 'code' = 'payrollDir'), '-') as f9a \gset
set local session_replication_role = replica;
update public.payroll_lines set "directorOkAt" = now(), "directorOkBy" = 'U_DIR' where id = '2027-01__staff__S9';
set local session_replication_role = origin;
select coalesce((select (i ->> 'level') || ':' || (i ->> 'n') from jsonb_array_elements(zz.st() -> 'mc1') i where i ->> 'code' = 'payrollDir'), '-') as f9b \gset
rollback to savepoint f9;
select zz.chk('B6 (A2-F9) Direktor tasdig''ini kutayotgan HR / MM o''z maosh qatori — MC-1 xatosi (faqat qulf darvozasi); Direktor tasdiqlagach — ok',
  :'f9a' || ' ' || :'f9b', '^error:1:lock ok:0$');

-- ---------- (C) yopish ----------
select zz.chk('C1 yopish: 8 yozuv, natija (foyda) 900 000',
  zz.run(), '^8/0/0/8 r=900000$');
select zz.chk('C2 MC-2: avans ish haqiga (t1, 100 000)', zz.ce('mc02_1'), '^close 2027-01-31 \| 4210K100000\{E=t1\};6710D100000\{E=t1\}$');
select zz.chk('C3 MC-6: 4010 kredit → 6310, 6010 debet → 4330, 6410 debet → 4410; 1-fevralda teskari',
  zz.ce('mc06_1') || ' || ' || zz.ce('mc06r_1'),
  '^close 2027-01-31 \| 4010D200000\{S=st2\};4330D50000\{C=c2\};4410D30000\{TX=inps\};6010K50000\{C=c2\};6310K200000\{S=st2\};6410K30000\{TX=inps\} \|\| close 2027-02-01 \| 4010K200000\{S=st2\};4330K50000\{C=c2\};4410K30000\{TX=inps\};6010D50000\{C=c2\};6310D200000\{S=st2\};6410D30000\{TX=inps\}$');
select zz.chk('C4 MC-7 tannarx (statiya saqlanadi), MC-8 chegirma',
  zz.ce('mc07_1') || ' || ' || zz.ce('mc08_1'),
  '^close 2027-01-31 \| 2010K300000:EX-01;9130D300000:EX-01 \|\| close 2027-01-31 \| 9030D100000:IN-05;9050K100000:IN-05$');
select zz.chk('C5 MC-9 / MC-10 / MC-11',
  zz.ce('mc09_1') || ' || ' || zz.ce('mc10_1') || ' || ' || zz.ce('mc11_1'),
  '^close 2027-01-31 \| 9030D1500000:IN-01;9030K100000:IN-05;9910D100000:IN-05;9910K1500000:IN-01 \|\| close 2027-01-31 \| 9130K300000:EX-01;9420K200000:EX-10;9910D300000:EX-01;9910D200000:EX-10 \|\| close 2027-01-31 \| 8710D600000;8710K1500000;9910D1500000:IN-01;9910K300000:EX-01;9910K200000:EX-10;9910K100000:IN-05$');
select zz.chk('C6 qabul mezoni: 31-yanvar holatida 9xxx = 0; 8710 = −900 000; 4010 / 6310 / 4330 / 4410',
  zz.tb('2027-01-31') || ' | ' || zz.bal('2027-01-31', '^(8710|4010|6310|4330|4410|6410|6010|4210|6710|2010)$'),
  '^- \| 4010=900000 4330=50000 4410=30000 6010=-200000 6310=-200000 6710=-200000 8710=-900000$');
select zz.chk('C7 1-fevraldan qayta tasnif teskari (4010 st2 yana kredit)',
  zz.bal('2027-02-01', '^(4010|6310|4330|4410|6410)$'), '^4010=700000 6410=30000$');
select zz.chk('C8 qayta bajarish — hech narsa o''zgarmaydi', zz.run() || ' ' || (select count(*)::text from public.gl_entries where kind = 'close'), '^0/0/8/0 r=900000 8$');
select zz.chk('C9 holat: avtomatik qadamlar bajarilgan, T qoldiqlar 0, natija',
  (select string_agg((x ->> 'code') || '=' || (x ->> 'status'), ' ') from jsonb_array_elements(zz.st() -> 'steps') x where x ->> 'mode' = 'auto')
  || ' ' || (zz.st() -> 'tBalances')::text || ' ' || (zz.st() ->> 'result') || ' ' || (zz.q($x$select "lastResult"::text from public.gl_month_closes where id = '2027-01'$x$)),
  '^MC-2=done MC-6=done MC-7=done MC-8=done MC-9=done MC-10=done MC-11=done \[\] 900000 \{"posted": 0, "result": 900000, "reversed": 0, "unchanged": 8\}$');

-- ---------- (D) kechikkan yozuv ----------
select zz.chk('D1 kechikkan xarajat (25-yanvar, 50 000) — 9xxx yana nol emas, yopish eskirgan',
  zz.man('2027-01-25', '[{"account":"9420","debit":50000,"articleId":"EX-10"},{"account":"6010","credit":50000,"analytics":{"C":"c1"}}]') ~ '^gl_' || ' '
  || zz.tb('2027-01-31') || ' ' || zz.rsn(),
  '^true 9420=50000 close_pending,confirm:mc01,confirm:mc03,confirm:mc04,confirm:mc05,confirm:mc12,daylock,t_not_zero$');
-- pul jadvallari 31-yanvargacha qulflanadi (F1.16): oddiy yozuv rad, yopish yozuvi esa yoziladi
select null from (select zz.raw($x$update public.fin_org set "lockedThrough" = '2027-01-31' where id = 'main' returning 1$x$)) x;
select zz.chk('D2 kun qulfi: qo''lda yozuv rad etiladi',
  zz.sys($x$select app.fin_gl_insert('manual', '2027-01-26', 'Sinov', '[{"account":"9420","debit":1,"articleId":"EX-10"},{"account":"6010","credit":1,"analytics":{"C":"c1"}}]'::jsonb, null, null, 'U_ACC')::text$x$),
  '^ERR .*');
select zz.chk('D3 qayta yopish (kun qulfi ostida): MC-10 va MC-11 — storno + v2, natija 850 000', zz.run(), '^2/2/6/2 r=850000$');
select zz.chk('D3b MC-10 v2; stornolar o''sha kun bilan (manba kaliti …_x)',
  zz.ce('mc10_1', 2) || ' || ' || (select string_agg(kind || ':' || "sourceKind" || ':' || day, ',' order by "sourceKind")
     from public.gl_entries where "sourceType" = 'gl_close' and "sourceKind" like '%\_x'),
  '^close 2027-01-31 \| 9130K300000:EX-01;9420K250000:EX-10;9910D300000:EX-01;9910D250000:EX-10 \|\| storno:mc10_1_x:2027-01-31,storno:mc11_1_x:2027-01-31$');
select zz.chk('D4 yana 9xxx = 0, 8710 = −850 000, qayta bajarish — 0',
  zz.tb('2027-01-31') || ' ' || zz.bal('2027-01-31', '^8710$') || ' ' || zz.run(), '^- 8710=-850000 0/0/8/0 r=850000$');

-- ---------- (E) qulf ----------
select zz.chk('E1 tasdiqlarsiz Direktor qulflay olmaydi; buxgalter umuman qulflamaydi',
  zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true)::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_period_lock('2027-01', true)::text$x$),
  '^ERR 22023 \[fin:gl_close_not_ready\].*confirm:mc01.* \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('E2 tasdiqlar (buxgalter): MC-1, MC-3, MC-4, MC-5, MC-12; noto''g''ri qadam rad; kassir tasdiqlay olmaydi',
  zz.conf('mc01') || zz.conf('mc03') || zz.conf('mc04', p_note => 'Kelgusi davr xarajatlari yo''q') || zz.conf('mc05', 'U_DIR') || zz.conf('mc12')
  || ' | ' || zz.conf('mc07') || ' | ' || zz.conf('mc03', 'U_KAS'),
  '^truetruetruetruetrue \| ERR 22023 \[fin:gl_close_step\].* \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('E3 tasdiq izohi va muallifi saqlanadi; rev o''sadi; eski rev — rad',
  zz.q($x$select (confirms -> 'mc04' ->> 'note') || ' ' || (confirms -> 'mc05' ->> 'by') || ' ' || rev from public.gl_month_closes where id = '2027-01'$x$) || ' | '
  || zz.as('U_ACC', $x$select public.fin_gl_close_confirm('{"period":"2027-01","step":"mc03","rev":1}')::text$x$),
  '^Kelgusi davr xarajatlari yo''q U_DIR [0-9]+ \| ERR 40001 \[fin:gl_close_rev\]');
select zz.chk('E4 tasdiqni olib tashlash va qaytarish',
  zz.as('U_ACC', $x$select public.fin_gl_close_confirm('{"period":"2027-01","step":"mc12","ok":false}') ->> 'confirmed'$x$) || ' ' || zz.rsn() || ' ' || zz.conf('mc12') || ' ' || zz.rsn(),
  '^false confirm:mc12 true -$');
select zz.chk('E5 holat: qulflash mumkin (faqat Direktorga)',
  (zz.st() ->> 'ready') || ' ' || (zz.st() ->> 'canLock') || ' ' || (zz.st(p_uid => 'U_DIR') ->> 'canLock'), '^true false true$');
select zz.chk('E6 Direktor qulflaydi (MC-13)',
  zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true, 'Yanvar yopildi')::text$x$) || ' '
  || (select string_agg((x ->> 'code') || '=' || (x ->> 'status'), ' ') from jsonb_array_elements(zz.st() -> 'steps') x where x ->> 'code' in ('MC-1', 'MC-13')),
  '^\{"ok": true, "period": "2027-01", "status": "locked", "changed": true\} MC-1=done MC-13=done$');
select zz.chk('E7 qulflangan oy: yopish, tasdiq rad; qayta qulf — o''zgarishsiz',
  zz.run() || ' | ' || zz.conf('mc03') || ' | ' || zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true)::text$x$),
  '^ERR 42501 \[fin:gl_period_locked\].* \| ERR 42501 \[fin:gl_period_locked\].* \| \{.*"changed": false\}$');

-- ---------- (G) ketma-ketlik, fevral, dekabr ----------
select zz.chk('G1 fevral hali tugamagan; holat (oy berilmasa, tugagan ochiq oy yo''q) — o''tgan oy',
  zz.run('2027-02') || ' | ' || (zz.st(null) ->> 'period'), '^ERR 22023 \[fin:gl_close_month\].* \| 2027-01$');
select zz.clock('2027-03-02 10:00+05');
select zz.chk('G2 fevral: MC-6 qayta tasnifi yana (oy boshidagi teskarisidan keyin), boshqa yozuv yo''q, natija 0',
  zz.run('2027-02') || ' ' || zz.ce('mc06_1', 1, '2027-02') || ' ' || zz.tb('2027-02-28'),
  '^2/0/0/2 r=0 close 2027-02-28 \| 4010D200000\{S=st2\};4330D50000\{C=c2\};4410D30000\{TX=inps\};6010K50000\{C=c2\};6310K200000\{S=st2\};6410K30000\{TX=inps\} -$');
select zz.chk('G3 mart: fevral qulflanmagan — avval fevral',
  (zz.clock('2027-04-02 10:00+05')::text is null)::text || ' ' || zz.run('2027-03'), '^true ERR 22023 \[fin:gl_close_order\]');
select zz.clock('2027-03-02 10:00+05');
select null from (select app.fin_gl_close_want('2027-12')) x;
select zz.chk('G4 dekabr: yil natijasi 8710 → 8720 (yopish yozuvlari rejasi)',
  zz.q($x$select string_agg(kind || ' ' || day || ' ' || lines::text, ' ; ') from pg_temp.gl_cwant where kind like 'mc11y%'$x$),
  '^mc11y_1 2027-12-31 \[\{"debit": 850000, "credit": 0, "account": "8710".*\{"debit": 0, "credit": 850000, "account": "8720"');

-- ---------- (H) huquqlar va himoya ----------
select zz.chk('H1 kassir holatni ko''rmaydi, yopmaydi',
  zz.as('U_KAS', $x$select public.fin_gl_close_state('2027-01')::text$x$) || ' | ' || zz.run('2027-02', 'U_KAS'),
  '^ERR 42501 \[fin:gl_rights\].* \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('H2 jadval: mijoz yozolmaydi; bayroqsiz yozuv va o''chirish rad',
  zz.as('U_DIR', $x$update public.gl_month_closes set rev = 99 returning id$x$) || ' | '
  || zz.sys($x$update public.gl_month_closes set rev = 99 where id = '2027-01' returning id$x$) || ' | '
  || zz.sys($x$delete from public.gl_month_closes where id = '2027-01' returning id$x$),
  '^ERR 42501 .*permission denied.* \| ERR 42501 \[fin:gl_rpc_only\].* \| ERR 42501 \[fin:gl_immutable\]');
select zz.chk('H3 o''qish: Direktor va buxgalter ko''radi, kassir — yo''q',
  zz.as('U_ACC', $x$select count(*)::text from public.gl_month_closes$x$) || ' ' || zz.as('U_KAS', $x$select count(*)::text from public.gl_month_closes$x$),
  '^2 0$');
select zz.chk('H4 ichki funksiyalar mijozga yopiq',
  zz.as('U_DIR', $x$select app.fin_gl_close_diff('2027-02', true, 'U_DIR')::text$x$) || ' | ' || zz.as('U_DIR', $x$select app.fin_gl_close_ready('2027-02')::text$x$),
  '^ERR 42501 .*permission denied.* \| ERR 42501 .*permission denied');

-- ---------- (I) qayta ochish ----------
select zz.chk('I1 qayta ochish: sababsiz rad; sabab bilan ochiladi; qayta yopish — 0 o''zgarish',
  zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', false)::text$x$) || ' | '
  || zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', false, 'Kechikkan hujjat tekshiruvi') ->> 'status'$x$) || ' | ' || zz.run(),
  '^ERR 22023 \[fin:gl_lock_reason\].* \| open \| 0/0/8/0 r=850000$');
-- audit 2026-12-17 (R6-1): qayta ochilgan oyning buxgalter tasdiqlari bekor — qayta qulflashdan oldin oy yangidan tekshirilib tasdiqlanadi
select zz.chk('I2 qayta ochilganda tasdiqlar bekor: eski tasdiqlar bilan qulflanmaydi; yangidan tasdiqlangach Direktor qulflaydi',
  zz.q($x$select confirms::text from public.gl_month_closes where id = '2027-01'$x$) || ' | '
  || zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true) ->> 'status'$x$) || ' | '
  || zz.conf('mc01') || zz.conf('mc03') || zz.conf('mc04', p_note => 'Kelgusi davr xarajatlari yo''q') || zz.conf('mc05', 'U_DIR') || zz.conf('mc12') || ' | '
  || zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true) ->> 'status'$x$),
  '^\{\} \| ERR 22023 \[fin:gl_close_not_ready\].*confirm:mc01.* \| truetruetruetruetrue \| locked$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
