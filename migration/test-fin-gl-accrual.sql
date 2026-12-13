-- =====================================================================
-- test-fin-gl-accrual.sql — moliya ish rejasi 5-bosqichi, F5.3 (fin-gl-accrual.sql) sinovi: hisoblash asosidagi matritsa (statiya × oy).
--   (A) huquq; (B) tekshiruvlar, bo'sh holat; (C) yozuvlar: daromad / xarajat bo'limlari, oylar, jamlar, har oy va yil boshidan = 2-shakl 270;
--   (D) oy yopish: MC-7 tannarx matritsaga kiradi, MC-8 … MC-11 kirmaydi, natija = 2-shakl 270 = MC-11; qulf — «ok»; (F) keyingi yil.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-accrual.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-accrual.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.a(p_m text default '2027-02', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_accrual(%L)::text', case when p_m is null then '{}'::jsonb else jsonb_build_object('period', p_m) end))) $$;
-- qatorlar: bo'lim:statiya=oy1/oy2…|jami
create or replace function zz.ar(p jsonb) returns text language sql as $$
  select coalesce(string_agg((x ->> 'section') || ':' || coalesce(x ->> 'articleId', '-') || '='
           || (select string_agg(coalesce(trim_scale((x -> 'months' ->> m)::numeric)::text, '0'), '/' order by m) from jsonb_array_elements_text(p -> 'months') m)
           || '|' || trim_scale((x ->> 'total')::numeric), ' ' order by o), '-')
    from jsonb_array_elements(p -> 'rows') with ordinality a(x, o) $$;
-- jamlar: daromad / xarajat / natija / 270 (oylar|jami)
create or replace function zz.at(p jsonb) returns text language sql as $$
  select string_agg(k || '=' || (select string_agg(coalesce(trim_scale((t -> 'months' ->> m)::numeric)::text, '0'), '/' order by m) from jsonb_array_elements_text(p -> 'months') m)
           || '|' || trim_scale((t ->> 'total')::numeric), ' ' order by o)
    from (values ('inc', p #> '{totals,inc}', 1), ('exp', p #> '{totals,exp}', 2), ('res', p #> '{totals,result}', 3), ('f270', p -> 'f270', 4)) v(k, t, o) $$;
create or replace function zz.ac(p jsonb) returns text language sql as $$
  select (p ->> 'status') || ' | ' || (c ->> 'ok') || ' ' || trim_scale((c ->> 'matrix')::numeric) || ' ' || trim_scale((c ->> 'f270')::numeric) || ' '
         || trim_scale((c ->> 'diff')::numeric) || ' ' || (c -> 'monthDiffs')::text || ' na=' || trim_scale((c ->> 'noArticle')::numeric) || ' ' || (c -> 'openMonths')::text
    from (select p -> 'checks' c) x $$;
create or replace function zz.f(p_m text default '2027-01') returns jsonb language sql as $$
  select zz.js(zz.as('U_ACC', format('select public.fin_gl_forms(%L)::text', jsonb_build_object('period', p_m)))) $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
set local session_replication_role = origin;
select zz.clock('2027-02-20 10:00+05');

-- ---------- (A) huquq ----------
select zz.chk('A1 kassir ko''rmaydi; Moliya menejeri va Direktor ko''radi',
  zz.as('U_KAS', 'select public.fin_gl_accrual()::text') || ' | ' || (zz.a('2027-01', 'U_FM') ->> 'period') || ' ' || (zz.a('2027-01', 'U_DIR') ->> 'period'),
  '^ERR 42501 \[fin:gl_rights\].* \| 2027-01 2027-01$');

-- ---------- (B) tekshiruvlar va bo'sh holat ----------
select zz.chk('B1 noma''lum kalit, obyekt emas, noto''g''ri / kelajak / boshlanishdan oldingi davr',
  zz.as('U_ACC', $x$select public.fin_gl_accrual('{"period":"2027-01","x":1}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_accrual('[1]')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_accrual('{"period":"2027-13"}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_accrual('{"period":"2027-03"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_accrual('{"period":"2026-12"}')::text$x$),
  '^ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:gl_period\].* \| ERR 22023 \[fin:gl_future\].* \| ERR 22023 \[fin:gl_period\] Bosh kitob 01.01.2027 dan boshlangan');
select zz.chk('B2 bo''sh davr — o''tgan oy (2027-01); bo''sh bazada qator yo''q, jamlar 0, = 270, qoralama',
  (select (f ->> 'period') || ' ' || (f ->> 'from') || ' ' || (f ->> 'to') || ' ' || (f -> 'months')::text from zz.a(null) f) || ' | ' || zz.ar(zz.a()) || ' | ' || zz.at(zz.a()) || ' | ' || zz.ac(zz.a()),
  '^2027-01 2027-01-01 2027-01-31 \["2027-01"\] \| - \| inc=0/0\|0 exp=0/0\|0 res=0/0\|0 f270=0/0\|0 \| draft \| true 0 0 0 \[\] na=0 \["2027-01", "2027-02"\]$');
select zz.clock('2026-12-15 10:00+05');
select zz.chk('B3 bosh kitob hali boshlanmagan — faqat holat (notStarted)',
  (select (f ->> 'notStarted') || ' ' || (f ->> 'glStart') || ' ' || (f ->> 'period') from zz.a(null) f), '^true 2027-01-01 2027-01$');
select zz.clock('2027-02-20 10:00+05');

-- ---------- (C) yozuvlar ----------
select zz.chk('C0 yozuvlar: boshlang''ich qoldiq, yanvar va fevral',
  (select count(*)::text from (values
    (zz.man('2027-01-01', '[{"account":"0130","debit":5000000},{"account":"0230","credit":1000000},{"account":"8330","credit":4000000}]', 'opening')),
    (zz.man('2027-01-05', '[{"account":"4890","debit":1500000},{"account":"9030","credit":1500000,"articleId":"IN-01"}]')),
    (zz.man('2027-01-06', '[{"account":"9050","debit":100000,"articleId":"IN-05"},{"account":"4890","credit":100000}]')),
    (zz.man('2027-01-15', '[{"account":"2010","debit":300000,"articleId":"EX-01"},{"account":"6990","credit":300000}]')),
    (zz.man('2027-01-16', '[{"account":"9420","debit":200000,"articleId":"EX-03"},{"account":"6010","credit":200000,"analytics":{"C":"c1"}}]')),
    (zz.man('2027-02-10', '[{"account":"9430","debit":50000,"articleId":"EX-40"},{"account":"6990","credit":50000}]')),
    (zz.man('2027-02-12', '[{"account":"4890","debit":400000},{"account":"9030","credit":400000,"articleId":"IN-02"}]'))
  ) v(id) where id ~ '^gl_'), '^7$');
select zz.chk('C1 qatorlar: daromad (chegirma manfiy), xarajat; 2010 hali matritsada yo''q (oy yopilmagan)',
  zz.ar(zz.a()), '^inc:IN-01=1500000/0\|1500000 inc:IN-02=0/400000\|400000 inc:IN-05=-100000/0\|-100000 exp:EX-03=200000/0\|200000 exp:EX-40=0/50000\|50000$');
select zz.chk('C2 jamlar: natija har oy va yil boshidan = 2-shakl 270; holat qoralama',
  zz.at(zz.a()) || ' | ' || zz.ac(zz.a()),
  '^inc=1400000/400000\|1800000 exp=200000/50000\|250000 res=1200000/350000\|1550000 f270=1200000/350000\|1550000 \| draft \| true 1550000 1550000 0 \[\] na=0 \["2027-01", "2027-02"\]$');
select zz.chk('C3 qator ma''lumoti: statiya nomi va 2-shakl satrlari; davr 2027-01 — bitta ustun',
  (select (x ->> 'name') || ' ' || (x -> 'lines')::text from jsonb_array_elements(zz.a() -> 'rows') x where x ->> 'articleId' = 'IN-05') || ' | '
  || (select (x ->> 'name') || ' ' || (x -> 'lines')::text from jsonb_array_elements(zz.a() -> 'rows') x where x ->> 'articleId' = 'EX-40') || ' | '
  || (zz.a('2027-01') -> 'months')::text || ' ' || zz.at(zz.a('2027-01')),
  '^Chegirmalar va grantlar \["010"\] \| .+ \["070"\] \| \["2027-01"\] inc=1400000\|1400000 exp=200000\|200000 res=1200000\|1200000 f270=1200000\|1200000$');

-- ---------- (D) oy yopish ----------
select null from (select zz.raw($x$update public.fin_channels set active = false returning 1$x$)) x;
select zz.chk('D1 yanvar yopildi: natija 1 200 000 − tannarx 300 000 = 900 000', zz.run(), '^[0-9]+/0/0/[0-9]+ r=900000$');
select zz.chk('D2 MC-7 tannarx (9130, statiyasi EX-01 saqlanadi) xarajatga kiradi, MC-8 … MC-11 kirmaydi; natija yanvar 900 000 = 270 = MC-11',
  zz.ar(zz.a()) || ' || ' || zz.at(zz.a()) || ' || ' || ((zz.f('2027-01') #>> '{checks,result,mc11}')::numeric = 900000)::text,
  '^inc:IN-01=1500000/0\|1500000 inc:IN-02=0/400000\|400000 inc:IN-05=-100000/0\|-100000 exp:EX-01=300000/0\|300000 exp:EX-03=200000/0\|200000 exp:EX-40=0/50000\|50000 \|\| inc=1400000/400000\|1800000 exp=500000/50000\|550000 res=900000/350000\|1250000 f270=900000/350000\|1250000 \|\| true$');
select null from zz.raw($x$update public.gl_periods set status = 'locked', "lockedAt" = now() where id = '2027-01' returning 1$x$);
select zz.chk('D3 yanvar qulflangan: 2027-01 — «ok», 2027-02 — fevral ochiq, qoralama',
  zz.ac(zz.a('2027-01')) || ' || ' || zz.ac(zz.a()),
  '^ok \| true 900000 900000 0 \[\] na=0 \[\] \|\| draft \| true 1250000 1250000 0 \[\] na=0 \["2027-02"\]$');

-- ---------- (F) keyingi yil ----------
select zz.clock('2028-02-10 10:00+05');
select zz.chk('F1 2028-01: yangi yil ustunlari, 2027 kirmaydi',
  (select (f -> 'months')::text || ' ' || (f ->> 'from') from zz.a('2028-01') f) || ' | ' || zz.ar(zz.a('2028-01')) || ' | ' || zz.at(zz.a('2028-01')),
  '^\["2028-01"\] 2028-01-01 \| - \| inc=0\|0 exp=0\|0 res=0\|0 f270=0\|0$');
select zz.chk('F2 2027-12: 12 ustun, yil jami = 2-shakl 270',
  (select jsonb_array_length(f -> 'months') || ' ' || (f #>> '{checks,ok}') || ' ' || trim_scale((f #>> '{checks,matrix}')::numeric) from zz.a('2027-12') f),
  '^12 true 1250000$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
