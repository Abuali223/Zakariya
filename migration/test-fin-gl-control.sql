-- =====================================================================
-- test-fin-gl-control.sql — moliya ish rejasi 5-bosqichi, F5.5 (fin-gl-control.sql) sinovi: nazorat hisobotlari (RP-21).
--   (A) huquq; (B) tekshiruvlar, bo'sh davr, notStarted; (C) toza oy — xato ham, ogohlantirish ham yo'q; (D) ogohlantirishlar: teskari
--   qoldiq, 6390, 5910, 4230 eskirgan avans (ismlar faqat Direktorga), kech kiritilgan yozuv, storno; ogohlantirish MC-1 da «ok» va
--   qulfga to'sqinlik qilmaydi; (E) butunlik xatosi (Dt ≠ Kt) — MC-1 «control» xato, qulf sababi «control»; tuzatilgach yo'qoladi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-control.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-control.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
-- yozuv kiritilgan vaqt («kech kiritilgan» tekshiruvi) — sinov soatida (standart now() haqiqiy sana: 2027 yilda sinov soatidan o'tib ketardi)
create or replace function zz.created() returns trigger language plpgsql as $$ begin new."createdAt" := app.fin_now(); return new; end $$;
create trigger zz_created before insert on public.gl_entries for each row execute function zz.created();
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

create or replace function zz.mp(p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_manual_post(%L)::text', p)) $$;
create or replace function zz.mr(p_id text, p_reason text default 'Sinov: xato yozuv bekor qilinadi', p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_manual_reverse(%L)::text', jsonb_build_object('id', p_id, 'reason', p_reason))) $$;
create or replace function zz.rc(p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_reclass(%L)::text', p)) $$;
create or replace function zz.id(p text) returns text language sql as $$ select zz.js(p) ->> 'id' $$;
create or replace function zz.p(p_day text, p_req text, p_tpl text, p_lines text, p_reason text default 'Sinov: buxgalter ma''lumotnomasi asosida') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('day', p_day, 'reason', p_reason, 'reqId', p_req, 'template', p_tpl, 'lines', p_lines::jsonb)) $$;
-- bosh kitobga yozuv (ichki funksiya orqali)
create or replace function zz.man(p_day date, p_lines text, p_kind text default 'manual') returns text language sql as $$
  select app.fin_gl_insert(p_kind, p_day, 'Sinov yozuvi', p_lines::jsonb, null, null, 'U_ACC') ->> 'id' $$;
-- hisobot
create or replace function zz.c(p_m text default '2027-01', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_control(%L)::text', case when p_m is null then '{}'::jsonb else jsonb_build_object('period', p_m) end))) $$;
-- bandlar qisqachasi: kod=daraja/n (faqat ok bo'lmaganlari)
create or replace function zz.ci(p jsonb) returns text language sql as $$
  select coalesce(string_agg((x ->> 'code') || '=' || (x ->> 'level') || '/' || (x ->> 'n'), ' ' order by o), '-')
    from jsonb_array_elements(p -> 'items') with ordinality a(x, o) where x ->> 'level' <> 'ok' $$;
create or replace function zz.it(p jsonb, p_code text) returns jsonb language sql as $$
  select x from jsonb_array_elements(p -> 'items') x where x ->> 'code' = p_code $$;
-- MC-1 «control» bandi: daraja n failed warns
create or replace function zz.mcc(p_m text default '2027-01') returns text language sql as $$
  select (i ->> 'level') || ' ' || (i ->> 'n') || ' ' || (i -> 'failed')::text || ' ' || (i ->> 'warns') || ' ' || (i ->> 'gate')
    from jsonb_array_elements(zz.st(p_m) -> 'mc1') i where i ->> 'code' = 'control' $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');

-- ---------- (A) huquq ----------
select zz.chk('A1 kassir ko''rmaydi; Moliya menejeri va Direktor ko''radi',
  zz.as('U_KAS', 'select public.fin_gl_control()::text') || ' | ' || (zz.c('2027-01', 'U_FM') ->> 'period') || ' ' || (zz.c('2027-01', 'U_DIR') ->> 'period'),
  '^ERR 42501 \[fin:gl_rights\].* \| 2027-01 2027-01$');
select zz.chk('A2 ichki funksiyalar foydalanuvchiga yopiq',
  zz.as('U_DIR', $x$select app.fin_gl_ctl_calc('2027-01')::text$x$) || ' | ' || zz.as('U_DIR', $x$select app.fin_gl_ctl_mc1('2027-01')::text$x$),
  '^ERR 42501 .* \| ERR 42501 ');

-- ---------- (B) tekshiruvlar ----------
select zz.chk('B1 obyekt emas, noto''g''ri / kelajak / boshlanishdan oldingi davr',
  zz.as('U_ACC', $x$select public.fin_gl_control('[1]')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_control('{"period":"2027-13"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_control('{"period":"2027-02"}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_control('{"period":"2026-12"}')::text$x$),
  '^ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:gl_period\].* \| ERR 22023 \[fin:gl_future\].* \| ERR 22023 \[fin:gl_period\] Bosh kitob 01.01.2027 dan boshlangan');
select zz.chk('B2 bo''sh davr: o''tgan oy bosh kitobdan oldin — joriy oy; bo''sh baza — 14 band, hammasi ok (9xxx ham, big — ma''lumot)',
  (select (c ->> 'period') || ' ' || (c ->> 'from') || ' ' || (c ->> 'to') || ' ' || (c ->> 'status') || ' ' || jsonb_array_length(c -> 'items') || ' '
          || (c ->> 'level') || ' ' || (c ->> 'errors') || ' ' || (c ->> 'warns') || ' ' || zz.ci(c) from zz.c(null) c),
  '^2027-01 2027-01-01 2027-01-31 open 14 ok 0 0 big=info/0$');
select zz.clock('2026-12-15 10:00+05');
select zz.chk('B3 bosh kitob hali boshlanmagan — faqat holat (notStarted)',
  (select (c ->> 'notStarted') || ' ' || (c ->> 'glStart') || ' ' || (c ->> 'period') from zz.c(null) c), '^true 2027-01-01 2027-01$');
select zz.clock('2027-01-20 10:00+05');

-- ---------- (C) toza oy ----------
select zz.chk('C0 yozuvlar: boshlang''ich qoldiq va yanvar operatsiyalari',
  (select count(*)::text from (values
    (zz.man('2027-01-01', '[{"account":"0130","debit":5000000},{"account":"0230","credit":1000000},{"account":"8330","credit":4000000}]', 'opening')),
    (zz.man('2027-01-05', '[{"account":"4890","debit":1500000},{"account":"9030","credit":1500000,"articleId":"IN-01"}]')),
    (zz.man('2027-01-06', '[{"account":"9050","debit":100000,"articleId":"IN-05"},{"account":"4890","credit":100000}]')),
    (zz.man('2027-01-10', '[{"account":"5110","debit":700000,"articleId":"IN-01","analytics":{"B":"ba1"}},{"account":"4890","credit":700000}]')),
    (zz.man('2027-01-15', '[{"account":"2010","debit":300000,"articleId":"EX-01"},{"account":"6990","credit":300000}]')),
    (zz.man('2027-01-16', '[{"account":"9420","debit":200000,"articleId":"EX-03"},{"account":"6010","credit":200000,"analytics":{"C":"c1"}}]'))
  ) v(id) where id ~ '^gl_'), '^6$');
select zz.chk('C1 toza oy: xato va ogohlantirish yo''q; 9xxx qoldig''i — ma''lumot (oy hali yopilmagan); qo''lda 5 yozuv, eng kattasi 1 500 000',
  (select (c ->> 'level') || ' ' || (c ->> 'errors') || ' ' || (c ->> 'warns') || ' | ' || zz.ci(c) || ' | ' || (zz.it(c, 'manual') ->> 'sum')
          || ' ' || (zz.it(c, 'big') #>> '{rows,0,amount}') || ' ' || (zz.it(c, 'tb') ->> 'month') || ' ' || (zz.it(c, 'tb') ->> 'total') from zz.c() c),
  '^ok 0 0 \| nine=info/3 manual=info/5 big=info/5 \| 2800000 1500000 0 0$');

-- ---------- (D) ogohlantirishlar ----------
savepoint d1;
select null from (values
  (zz.man('2027-01-17', '[{"account":"6410","debit":30000},{"account":"5110","credit":30000,"articleId":"EX-03","analytics":{"B":"ba1"}}]')),
  (zz.man('2027-01-18', '[{"account":"5110","debit":40000,"articleId":"IN-01","analytics":{"B":"ba1"}},{"account":"6390","credit":40000}]')),
  (zz.man('2027-01-19', '[{"account":"5910","debit":5000},{"account":"6990","credit":5000}]')),
  (zz.man('2027-01-02', '[{"account":"4230","debit":60000,"analytics":{"E":"emp_sinov"}},{"account":"5110","credit":60000,"articleId":"EX-03","analytics":{"B":"ba1"}}]')),
  (zz.man('2027-01-19', '[{"account":"4890","debit":1000},{"account":"9030","credit":1000,"articleId":"IN-01"}]'))
) v(x);
select null from (select zz.mr((select id from public.gl_entries where kind = 'manual' and amount = 1000))) x;
select zz.chk('D1 yanvar: teskari qoldiq (6410 debet), 6390, 5910 — ogohlantirish; 4230 hali 30 kun emas; storno — ma''lumot',
  (select (c ->> 'level') || ' ' || (c ->> 'errors') || ' | ' || zz.ci(c) || ' | ' || (zz.it(c, 'abnormal') -> 'rows')::text
          || ' | ' || (zz.it(c, 'acc6390') ->> 'sum') || ' ' || (zz.it(c, 'acc5910') ->> 'sum') from zz.c() c),
  '^warn 0 \| nine=info/3 abnormal=warn/1 acc6390=warn/1 acc5910=warn/1 manual=info/10 storno=info/1 big=info/10 \| .*"account": "6410".* \| 40000 5000$');
select zz.clock('2027-03-10 10:00+05');
select zz.chk('D2 fevral: 4230 avansi 30 kundan ortiq harakatsiz — ogohlantirish; buxgalterga ism ko''rinmaydi',
  (select (zz.it(c, 'adv4230') ->> 'level') || ' ' || (zz.it(c, 'adv4230') ->> 'n') || ' ' || (zz.it(c, 'adv4230') ->> 'sum') || ' '
          || (zz.it(c, 'adv4230') #>> '{rows,0,key}') || ' ' || (zz.it(c, 'adv4230') #>> '{rows,0,lastDay}') || ' ' || (zz.it(c, 'adv4230') #>> '{rows,0,days}')
          || ' ' || (c ->> 'masked') || ' ' || coalesce(c ->> 'names', '-') from zz.c('2027-02') c),
  '^warn 1 60000 emp_sinov 2027-01-02 57 true -$');
select zz.chk('D3 Direktor: ismlar qismi bor, maskasiz',
  (select (c ->> 'masked') || ' ' || jsonb_typeof(c -> 'names') from zz.c('2027-02', 'U_DIR') c), '^false (object|array)$');
select null from zz.raw($x$update public.gl_entries set "createdAt" = '2027-02-12 10:00+05' where kind = 'manual' and day = '2027-01-17' returning 1$x$);
select zz.chk('D4 kech kiritilgan yozuv (oy tugaganidan 5 kundan keyin) — ogohlantirish, chegara 2027-02-05',
  (select (zz.it(c, 'late') ->> 'level') || ' ' || (zz.it(c, 'late') ->> 'n') || ' ' || (zz.it(c, 'late') ->> 'after') || ' '
          || (zz.it(c, 'late') #>> '{rows,0,createdDay}') || ' ' || (zz.it(c, 'late') #>> '{rows,0,amount}') from zz.c() c),
  '^warn 1 2027-02-05 2027-02-12 30000');
select zz.clock('2027-02-03 10:00+05');
select zz.chk('D5 MC-1: ogohlantirishlar «control» bandida ok (soni — warns), qulf sababi emas',
  zz.mcc() || ' | ' || zz.rsn(), '^ok 0 \[\] [1-9][0-9]* lock \| ');
select zz.chk('D5b sabablar ro''yxatida «control» yo''q', zz.rsn(), '^((?!control).)*$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint d1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- ---------- (E) butunlik xatosi ----------
select zz.clock('2027-02-03 10:00+05');
select zz.chk('E0 toza holat: MC-1 «control» ok, sabab yo''q', zz.mcc() || ' | ' || (zz.rsn() ~ 'control')::text, '^ok 0 \[\] 0 lock \| false$');
savepoint e1;
select null from zz.raw($x$update public.gl_lines set debit = debit + 10 where account = '2010' returning 1$x$);
select zz.chk('E1 Dt ≠ Kt (to''g''ridan-to''g''ri buzilgan satr): tb xato, hisobot holati «error»',
  (select (c ->> 'level') || ' ' || (zz.it(c, 'tb') ->> 'level') || ' ' || (zz.it(c, 'tb') ->> 'month') || ' ' || (zz.it(c, 'tb') ->> 'total') from zz.c() c),
  '^error error 10(\.00)? 10(\.00)?$');
select zz.chk('E2 MC-1 «control» xato (tb ro''yxatda), oy qulflanmaydi — sabab «control»',
  zz.mcc() || ' | ' || (zz.rsn() ~ 'control')::text, '^error [1-9] \[.*"tb".*\] [0-9]+ lock \| true$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');
select zz.chk('E3 tuzatilgach — yana ok, sabab yo''q', zz.mcc() || ' | ' || (zz.rsn() ~ 'control')::text, '^ok 0 \[\] 0 lock \| false$');

-- audit 2026-12-15 (A8-F2): balansdan tashqari (BT: 001/006/007/014) qatorlar bir tomonlama (fin_gl_check ularsiz balanslaydi) —
--   aylanma Dt = Kt tekshiruviga kirmaydi: boshlang'ich qoldiq 001 da va PR-18 shabloni (007 qatori bilan)
savepoint e4;
select null from (values
  (zz.man('2027-01-01', '[{"account":"001","debit":2000000}]', 'opening')),
  (zz.man('2027-01-17', '[{"account":"9430","debit":150000,"articleId":"EX-45","analytics":{"S":"st2"}},{"account":"4010","credit":150000,"analytics":{"S":"st2"}},{"account":"007","debit":150000,"analytics":{"S":"st2"}}]'))
) v(x);
select zz.chk('E4 balansdan tashqari qatorlar (001 boshlang''ich qoldig''i, PR-18 dagi 007) — tb ok (0 / 0), MC-1 «control» ok, qulf sababi emas',
  (select (zz.it(c, 'tb') ->> 'level') || ' ' || (zz.it(c, 'tb') ->> 'month') || ' ' || (zz.it(c, 'tb') ->> 'total') from zz.c() c)
  || ' | ' || zz.mcc() || ' | ' || (zz.rsn() ~ 'control')::text,
  '^ok 0 0 \| ok 0 \[\] [0-9]+ lock \| false$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e4;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- audit 2026-12-15 (A8-F3): ro'yxatlardagi asos (FD-28) — avtomatik yozuv asosida ism bo'ladi (to'lovchi, o'quvchi, kontragent):
--   buxgalter va Moliya menejeriga ismsiz (app.fin_gl_rep_basis, jurnal / kartochka / eksport kabi), Direktorga to'liq
savepoint e5;
select null from (values (app.fin_gl_insert('auto', '2027-01-21', 'To''lov: Sinov Bola Bir (to''lov pay1)',
  '[{"account":"5110","debit":9000000,"articleId":"IN-01","analytics":{"B":"ba1"}},{"account":"4890","credit":9000000}]'::jsonb,
  '{"type":"payment","id":"pay1","kind":"recv","ver":1}'::jsonb, null, 'U_ACC') ->> 'id')) v(x);
select null from (values (app.fin_gl_reverse((select id from public.gl_entries where "sourceId" = 'pay1'), null, 'Sinov Bola Bir to''lovi xato', 'U_ACC') ->> 'id')) v(x);
select null from zz.raw($x$update public.gl_entries set "createdAt" = '2027-02-12 10:00+05' where "sourceId" = 'pay1' and kind = 'auto' returning 1$x$);
select zz.chk('E5 nazorat ro''yxatlarida asos: buxgalter / Moliya menejeriga ismsiz (kech kiritilgan, storno, eng katta), Direktorga to''liq',
  (select concat_ws(' ~ ', zz.it(c, 'late') #>> '{rows,0,basis}', zz.it(c, 'storno') #>> '{rows,0,basis}', zz.it(c, 'big') #>> '{rows,0,basis}') from zz.c('2027-01', 'U_ACC') c)
  || ' | ' || (select concat_ws(' ~ ', zz.it(c, 'storno') #>> '{rows,0,basis}', zz.it(c, 'big') #>> '{rows,0,basis}') from zz.c('2027-01', 'U_FM') c)
  || ' | ' || (select concat_ws(' ~ ', zz.it(c, 'late') #>> '{rows,0,basis}', zz.it(c, 'storno') #>> '{rows,0,basis}', zz.it(c, 'big') #>> '{rows,0,basis}') from zz.c('2027-01', 'U_DIR') c),
  '^To''lov \(pay1\) \[ismsiz\] ~ Storno: To''lov \(pay1\) \[ismsiz\] ~ To''lov \(pay1\) \[ismsiz\] \| Storno: To''lov \(pay1\) \[ismsiz\] ~ To''lov \(pay1\) \[ismsiz\] \| '
  || 'To''lov: Sinov Bola Bir \(to''lov pay1\) ~ Storno №[0-9]+/2027 \(21\.01\.2027\): Sinov Bola Bir to''lovi xato ~ To''lov: Sinov Bola Bir \(to''lov pay1\)$');
select zz.chk('E5b qo''lda yozuv asosi o''zgarmaydi (buxgalterga ham)',
  (select zz.it(c, 'manual') #>> '{rows,0,basis}' from zz.c('2027-01', 'U_ACC') c), '^Sinov yozuvi$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e5;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- qo'lda qaytarish kutayotgan to'lov (provayder qaytargan, o'quvchi hisobi tuzatilmagan): sabab nazorat ro'yxatida va bosh sahifa jamida ko'rinadi
savepoint e7;
select null from zz.raw($x$insert into public.payments (id, provider, status, amount, "studentId", "createdAt", "reversedAt", raw) values
  ('mr1', 'click', 'reversed', 700000, 'st1', '2027-01-05 10:00+05', '2027-01-10 10:00+05', '{"needsManualReverse": true}'),
  ('mr2', 'click', 'reversed', 300000, 'st1', '2027-01-05 10:00+05', '2027-01-11 10:00+05', '{"needsManualReverse": true, "manualReverseDone": true}'),
  ('mr3', 'click', 'reversed', 200000, 'st1', '2027-01-05 10:00+05', '2027-01-12 10:00+05', '{"reversedApplied": true, "needsManualReverse": false}'),
  ('mr4', 'click', 'reversed', 100000, 'st1', '2027-01-05 10:00+05', '2027-02-02 10:00+05', '{"needsManualReverse": true}') returning 1$x$);
select zz.chk('E7 nazorat: faqat tuzatilmagan va shu oy oxirigacha qaytgani — ogohlantirish; ism yo''q; MC-1 «control» xato emas',
  (select (zz.it(c, 'mrev') ->> 'level') || ' ' || (zz.it(c, 'mrev') ->> 'n') || ' ' || (zz.it(c, 'mrev') ->> 'sum') || ' ' || (zz.it(c, 'mrev') -> 'rows')::text from zz.c() c)
  || ' | ' || (select (zz.it(c, 'mrev') ->> 'n') || ' ' || (zz.it(c, 'mrev') ->> 'sum') from zz.c('2027-02') c) || ' | ' || (zz.mcc() ~ '^ok')::text,
  '^warn 1 700000 \[\{"id": "mr1", "day": "2027-01-10", "amount": 700000\}\] \| 2 800000 \| true$');
select zz.chk('E7b bosh sahifa jami (Direktor)', zz.js(zz.as('U_DIR', $x$select public.dash_fin_totals('2027-02', array['2027-02'], '2027-02-03')::text$x$)) ->> 'mrev', '^\{"n": 2, "sum": 800000\}$');
select null from (values (zz.as('U_DIR', $x$select public.fin_pay_rev_done('mr1')::text$x$)), (zz.as('U_DIR', $x$select public.fin_pay_rev_done('mr4')::text$x$))) v(x);
select zz.chk('E7c «Bajarildi» bosilgach — ikkala joyda ham yo''qoladi',
  (select zz.it(c, 'mrev') ->> 'level' from zz.c('2027-02') c) || ' ' || (zz.js(zz.as('U_DIR', $x$select public.dash_fin_totals('2027-02', array['2027-02'], '2027-02-03')::text$x$)) #>> '{mrev,n}'), '^ok 0$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e7;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- audit 2026-12-15 (A8-F1): kanal hisob-kitobi komissiya bilan (Dt 5110 sof [OP-03] + Dt 9430 komissiya [EX-41] / Kt 5710 yalpi [OP-03])
--   4-shakl butunligini buzmaydi — oy qulfi to'xtamaydi
savepoint e6;
select null from (values
  (zz.man('2027-01-17', '[{"account":"5710","debit":100000,"articleId":"IN-01"},{"account":"4890","credit":100000}]')),
  (zz.man('2027-01-18', '[{"account":"5110","debit":99000,"articleId":"OP-03"},{"account":"9430","debit":1000,"articleId":"EX-41"},{"account":"5710","credit":100000,"articleId":"OP-03"}]'))
) v(x);
select zz.chk('E6 Click / Uzum hisob-kitobi komissiya bilan: cf ok (ichki sof 0), MC-1 «control» ok, qulf sababi emas',
  (select (zz.it(c, 'cf') ->> 'level') || ' ' || (zz.it(c, 'cf') ->> 'internalNet') || ' ' || (zz.it(c, 'cf') ->> 'diff') from zz.c() c)
  || ' | ' || zz.mcc() || ' | ' || (zz.rsn() ~ 'control')::text,
  '^ok 0 0 \| ok 0 \[\] [0-9]+ lock \| false$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e6;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
