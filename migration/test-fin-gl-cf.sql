-- =====================================================================
-- test-fin-gl-cf.sql — moliya ish rejasi 5-bosqichi, F5.2 (fin-gl-cf.sql) sinovi: BHMS 9 pul oqimi (4-shakl) statiyalar bo'yicha.
--   (A) huquq; (B) tekshiruvlar, bo'sh holat; (C) yozuvlar: operatsion / investitsiya / moliyaviy / soliq satrlari, ikki variantli
--   statiyalar qarshi hisob bo'yicha, statiyasiz pul qatori (yozuvdagi statiya), valyuta farqi 221 ga, ichki o'tkazma oqimga kirmaydi;
--   230 + 220 + 221 = 240 va 1-shakl 320 bilan moslik; (E) CF belgisi bo'sh statiya va sof 0 bo'lmagan ichki o'tkazma — xato;
--   (D) qulf — «ok»; (F) keyingi yil: o'tgan yil ustuni, davr boshidagi pul.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-cf.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-cf.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.c(p_m text default '2027-01', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_cf(%L)::text', case when p_m is null then '{}'::jsonb else jsonb_build_object('period', p_m) end))) $$;
create or replace function zz.f(p_m text default '2027-01') returns jsonb language sql as $$
  select zz.js(zz.as('U_ACC', format('select public.fin_gl_forms(%L)::text', jsonb_build_object('period', p_m)))) $$;
-- 4-shakl satrlari: kod=joriy/o'tgan yil
create or replace function zz.f4(p jsonb, p_codes text) returns text language sql as $$
  select coalesce(string_agg((x ->> 'code') || '=' || coalesce(trim_scale((x ->> 'value')::numeric)::text, '-') || '/'
                             || coalesce(trim_scale((x ->> 'prev')::numeric)::text, '-'), ' ' order by o), '-')
    from jsonb_array_elements(p -> 'form4') with ordinality a(x, o) where (x ->> 'code') = any (string_to_array(p_codes, ' ')) $$;
-- tekshiruvlar: holat | ok 230 220 221 240 bosh kitob farq | xaritasiz | ichki sof, yozuvlar soni | ochiq oylar
create or replace function zz.cc(p jsonb) returns text language sql as $$
  select (p ->> 'status') || ' | ' || (c #>> '{cash,ok}') || ' ' || trim_scale((c #>> '{cash,f230}')::numeric) || ' ' || trim_scale((c #>> '{cash,f220}')::numeric)
         || ' ' || trim_scale((c #>> '{cash,f221}')::numeric) || ' ' || trim_scale((c #>> '{cash,f240}')::numeric) || ' '
         || trim_scale((c #>> '{cash,ledgerEnd}')::numeric) || ' ' || trim_scale((c #>> '{cash,diff}')::numeric) || ' | '
         || coalesce((select string_agg(coalesce(u ->> 'articleId', '-') || '=' || trim_scale((u ->> 'amount')::numeric), ',') from jsonb_array_elements(c -> 'unmapped') u), '-')
         || ' | ' || trim_scale((c #>> '{internal,net}')::numeric) || ' ' || jsonb_array_length(c #> '{internal,entries}') || ' | ' || (c -> 'openMonths')::text
    from (select p -> 'checks' c) x $$;
-- statiyalar bo'yicha: satr:statiya=summa
create or replace function zz.ba(p jsonb, p_re text) returns text language sql as $$
  select coalesce(string_agg((x ->> 'code') || ':' || (x ->> 'articleId') || '=' || trim_scale((x ->> 'amount')::numeric), ' '
                             order by x ->> 'code', x ->> 'articleId'), '-')
    from jsonb_array_elements(p -> 'byArticle') x where (x ->> 'articleId') ~ p_re $$;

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
  zz.as('U_KAS', 'select public.fin_gl_cf()::text') || ' | ' || (zz.c('2027-01', 'U_FM') ->> 'period') || ' ' || (zz.c('2027-01', 'U_DIR') ->> 'period'),
  '^ERR 42501 \[fin:gl_rights\].* \| 2027-01 2027-01$');

-- ---------- (B) tekshiruvlar va bo'sh holat ----------
select zz.chk('B1 noma''lum kalit, obyekt emas, noto''g''ri / kelajak / boshlanishdan oldingi davr',
  zz.as('U_ACC', $x$select public.fin_gl_cf('{"period":"2027-01","x":1}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_cf('[1]')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_cf('{"period":"2027-13"}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_cf('{"period":"2027-02"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_cf('{"period":"2026-12"}')::text$x$),
  '^ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:gl_period\].* \| ERR 22023 \[fin:gl_future\].* \| ERR 22023 \[fin:gl_period\] Bosh kitob 01.01.2027 dan boshlangan');
select zz.chk('B2 bo''sh davr — joriy oy (2027-01), yil boshidan; 28 satr; o''tgan yil ustuni yo''q; bo''sh bazada 0 = 0, qoralama',
  (select (f ->> 'period') || ' ' || (f ->> 'from') || ' ' || (f ->> 'to') || ' ' || coalesce(f ->> 'prevFrom', '-') || ' '
          || jsonb_array_length(f -> 'form4') from zz.c(null) f) || ' | ' || zz.cc(zz.c()) || ' | ' || zz.f4(zz.c(), '010 220 240'),
  '^2027-01 2027-01-01 2027-01-31 - 28 \| draft \| true 0 0 0 0 0 0 \| - \| 0 0 \| \["2027-01"\] \| 010=0/- 220=0/- 240=0/-$');
select zz.clock('2026-12-15 10:00+05');
select zz.chk('B3 bosh kitob hali boshlanmagan — faqat holat (notStarted)',
  (select (f ->> 'notStarted') || ' ' || (f ->> 'glStart') || ' ' || (f ->> 'period') from zz.c(null) f),
  '^true 2027-01-01 2027-01$');
select zz.clock('2027-01-20 10:00+05');
select zz.chk('B4 satr kodi: ikki variantli statiyalar qarshi hisob bo''yicha; bo''sh belgi — null',
  concat_ws(' ', app.fin_gl_cf_code('O·010 (−)', '{}'), app.fin_gl_cf_code('I·060/070', '{0820}'), app.fin_gl_cf_code('I·060/070', '{0430}'),
    app.fin_gl_cf_code('I·090 / O·040', '{4720}'), app.fin_gl_cf_code('I·090 / O·040', '{4730}'), app.fin_gl_cf_code('F·130/120', '{6610}'),
    app.fin_gl_cf_code('F·130/120', '{4610}'), app.fin_gl_cf_code('F·110; 221', '{9610}'), app.fin_gl_cf_code('F·110; 221', '{9540}'),
    app.fin_gl_cf_code('ichki', '{}'), app.fin_gl_cf_code('ichki', '{9620}'), app.fin_gl_cf_code('Tax·200', '{}'),
    coalesce(app.fin_gl_cf_code('', '{}'), 'null'), coalesce(app.fin_gl_cf_code(null, '{}'), 'null')),
  '^010 060 070 090 040 120 130 110 221 ichki 221 200 null null$');

-- ---------- (C) yozuvlar ----------
select zz.chk('C0 yozuvlar: boshlang''ich qoldiq va yanvar pul operatsiyalari',
  (select count(*)::text from (values
    (zz.man('2027-01-01', '[{"account":"5010","debit":200000,"articleId":"OP-23"},{"account":"5110","debit":800000,"articleId":"OP-23"},{"account":"5210","debit":100000},{"account":"8330","credit":1100000}]', 'opening')),
    (zz.man('2027-01-05', '[{"account":"5110","debit":1500000,"articleId":"IN-01"},{"account":"4890","credit":1500000}]')),
    (zz.man('2027-01-06', '[{"account":"5010","debit":300000,"articleId":"IN-02"},{"account":"4890","credit":300000}]')),
    (zz.man('2027-01-07', '[{"account":"4890","debit":50000},{"account":"5110","credit":50000,"articleId":"OP-15"}]')),
    (zz.man('2027-01-08', '[{"account":"6010","debit":400000},{"account":"5110","credit":400000,"articleId":"EX-10"}]')),
    (zz.man('2027-01-09', '[{"account":"6710","debit":600000},{"account":"5110","credit":600000,"articleId":"EX-01"}]')),
    (zz.man('2027-01-10', '[{"account":"6410","debit":100000},{"account":"5110","credit":100000,"articleId":"OP-14"}]')),
    (zz.man('2027-01-11', '[{"account":"5110","debit":200000,"articleId":"OP-02"},{"account":"5010","credit":200000,"articleId":"OP-02"}]')),
    (zz.man('2027-01-12', '[{"account":"0820","debit":250000},{"account":"5110","credit":250000,"articleId":"OP-18"}]')),
    (zz.man('2027-01-12', '[{"account":"0830","debit":90000},{"account":"5110","credit":90000,"articleId":"OP-18"}]')),
    (zz.man('2027-01-13', '[{"account":"5110","debit":500000,"articleId":"OP-19"},{"account":"7820","credit":500000}]')),
    (zz.man('2027-01-13', '[{"account":"5110","debit":1000000,"articleId":"OP-20"},{"account":"4610","credit":1000000}]')),
    (zz.man('2027-01-14', '[{"account":"6610","debit":80000},{"account":"5110","credit":80000,"articleId":"OP-20"}]')),
    (zz.man('2027-01-14', '[{"account":"4720","debit":70000},{"account":"5010","credit":70000,"articleId":"OP-22"}]')),
    (zz.man('2027-01-14', '[{"account":"5010","debit":20000,"articleId":"OP-22"},{"account":"4730","credit":20000}]')),
    (zz.man('2027-01-15', '[{"account":"5210","debit":30000},{"account":"9540","credit":30000,"articleId":"IN-07"}]')),
    (zz.man('2027-01-15', '[{"account":"9610","debit":15000,"articleId":"EX-46"},{"account":"5110","credit":15000,"articleId":"EX-46"}]')),
    (zz.man('2027-01-16', '[{"account":"5110","debit":110000,"articleId":"OP-05"},{"account":"5210","credit":100000},{"account":"9540","credit":10000,"articleId":"IN-07"}]'))
  ) v(id) where id ~ '^gl_'), '^18$');
select zz.chk('C1 operatsion: sotuv tushumi (qaytarilgani ayirib), mol yetkazib beruvchi, xodimlar, boshqa (4730); 050',
  zz.f4(zz.c(), '010 020 030 040 050'),
  '^010=1750000/- 020=-400000/- 030=-600000/- 040=20000/- 050=770000/-$');
select zz.chk('C2 investitsiya: asosiy vosita (0820), nomoddiy (0830), xodimga qarz (4720); moliyaviy: foiz, dividend (6610), ustav hissasi, kredit',
  zz.f4(zz.c(), '060 070 080 090 100 110 120 130 150 160 170 180'),
  '^060=-250000/- 070=-90000/- 080=0/- 090=-70000/- 100=-410000/- 110=-15000/- 120=-80000/- 130=1000000/- 150=500000/- 160=0/- 170=1405000/- 180=1765000/-$');
select zz.chk('C3 soliq 200; 220; kurs farqi 221 (qayta baholash + ayirboshlash farqi); 230 + 220 + 221 = 240 = bosh kitob; holat qoralama',
  zz.f4(zz.c(), '190 200 210 220 221 230 240') || ' || ' || zz.cc(zz.c()),
  '^190=0/- 200=-100000/- 210=-100000/- 220=1665000/- 221=40000/- 230=1100000/- 240=2805000/- \|\| draft \| true 1100000 1665000 40000 2805000 2805000 0 \| - \| 0 0 \| \["2027-01"\]$');
select zz.chk('C4 1-shakl 320 (pul mablag''lari) bilan bir xil: boshi = 230, oxiri = 240',
  (select (x ->> 'start') || '/' || (x ->> 'end') from jsonb_array_elements(zz.f() -> 'form1') x where x ->> 'code' = '320'),
  '^1100000(\.00)?/2805000(\.00)?$');
select zz.chk('C5 statiyalar bo''yicha: statiyasiz pul qatori yozuvdagi statiyani oladi (5210 → IN-07, OP-05), ichki o''tkazma ro''yxatda 0; boshlang''ich qoldiq kirmaydi',
  zz.ba(zz.c(), '^(IN-0[127]|OP-0[25]|OP-1[58]|OP-2[023])$'),
  '^010:IN-01=1500000 010:IN-02=300000 010:OP-15=-50000 040:OP-22=20000 060:OP-18=-250000 070:OP-18=-90000 090:OP-22=-70000 120:OP-20=-80000 130:OP-20=1000000 221:IN-07=30000 221:OP-05=10000 ichki:OP-02=0$');
select zz.chk('C6 satr turlari: sarlavha, item, jami',
  (select string_agg((x ->> 'code') || ':' || (x ->> 'kind'), ' ' order by o)
     from jsonb_array_elements(zz.c() -> 'form4') with ordinality a(x, o) where x ->> 'code' in ('O', '010', '050', '221', '230', '240')),
  '^O:head 010:item 050:total 221:item 230:item 240:total$');

-- ---------- (E) xatolar (vaqtinchalik, savepoint) ----------
savepoint e1;
select null from (values (zz.man('2027-01-17', '[{"account":"9430","debit":5000,"articleId":"EX-44"},{"account":"5110","credit":5000,"articleId":"EX-44"}]'))) v(x);
select zz.chk('E1 CF belgisi bo''sh statiya (EX-44) bilan pul chiqimi — xaritasiz, 240 bosh kitobdan farq qiladi, holat «xato»',
  zz.cc(zz.c()),
  '^error \| false 1100000 1665000 40000 2805000 2800000 5000 \| EX-44=-5000 \| 0 0 \| \["2027-01"\]$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');
savepoint e2;
select null from (values (zz.man('2027-01-17', '[{"account":"5110","debit":7000,"articleId":"OP-04"},{"account":"4890","credit":7000}]'))) v(x);
-- audit 2026-12-15 (A8-F1): qarshi (pul bo'lmagan) qatorda statiya yo'q — «ichki» qoldig'ini tushuntiradigan statiya yo'q, xato qoladi
select zz.chk('E2 sof 0 bo''lmagan «ichki» yozuv (qarshi qatorda statiya yo''q) — ro''yxatda, farq −7 000, holat «xato»',
  zz.cc(zz.c()) || ' || ' || (select (e ->> 'day') || ' ' || (e ->> 'net') from jsonb_array_elements(zz.c() #> '{checks,internal,entries}') e),
  '^error \| false 1100000 1665000 40000 2805000 2812000 -7000 \| - \| 7000 1 \| \["2027-01"\] \|\| 2027-01-17 7000(\.00)?$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e2;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');
-- audit 2026-12-15 (A8-F1): kanal hisob-kitobi komissiya bilan — bosh kitob sinxroni (fin-gl-sync, PR-12) shunday yozadi:
--   Dt 5110 sof [OP-03] + Dt 9430 komissiya [EX-41] / Kt 5710 yalpi [OP-03]. Ikkala pul qatori «ichki», sof = −komissiya (haqiqiy chiqim).
savepoint e3;
select null from (values
  (zz.man('2027-01-17', '[{"account":"5710","debit":100000,"articleId":"IN-01"},{"account":"4010","credit":100000,"analytics":{"S":"st_sinov"}}]')),
  (zz.man('2027-01-18', '[{"account":"5110","debit":99000,"articleId":"OP-03"},{"account":"9430","debit":1000,"articleId":"EX-41"},{"account":"5710","credit":100000,"articleId":"OP-03"}]'))
) v(x);
select zz.chk('E3 kanal hisob-kitobi komissiya bilan: «ichki» sof −1 000 komissiya statiyasi (EX-41) bo''yicha 040 ga; 230 + 220 + 221 = 240, ichki sof 0 — xato emas',
  zz.f4(zz.c(), '010 040 050 220 240') || ' || ' || zz.cc(zz.c()) || ' || ' || zz.ba(zz.c(), '^(EX-41|OP-03)$')
  || ' || ' || (select x ->> 'count' from jsonb_array_elements(zz.c() -> 'byArticle') x where x ->> 'articleId' = 'OP-03'),
  '^010=1850000/- 040=19000/- 050=869000/- 220=1764000/- 240=2904000/- \|\| draft \| true 1100000 1764000 40000 2904000 2904000 0 \| - \| 0 0 \| \["2027-01"\] \|\| 040:EX-41=-1000 ichki:OP-03=0 \|\| 2$');
-- storno (qizil, o'sha kunga) — komissiya ham qaytadi. Pul hisobvarag'i (5110 / 5710) qatorli qo'lda yozuvni storno faqat Direktor qiladi
--   (fin-gl-manual.sql, GL-5 — audit 2026-12-15).
select zz.chk('E4 hisob-kitob stornosi: 040 qaytadi (20 000), xato yo''q',
  coalesce(zz.js(zz.mr((select id from public.gl_entries where kind = 'manual' and day = '2027-01-18'), 'Sinov: xato yozuv bekor qilinadi', 'U_DIR')) ->> 'kind', 'ERR') || ' || '
  || zz.f4(zz.c(), '040 220') || ' || ' || zz.cc(zz.c()),
  '^storno \|\| 040=20000/- 220=1765000/- \|\| draft \| true 1100000 1765000 40000 2905000 2905000 0 \| - \| 0 0 \| \["2027-01"\]$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e3;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- ---------- (D) qulf ----------
select null from zz.raw($x$insert into public.gl_periods (id, status, "lockedAt", "lockedByName", note, "updatedAt") values ('2027-01', 'locked', now(), '', '', now())
  on conflict (id) do update set status = 'locked', "lockedAt" = now() returning 1$x$);
select zz.chk('D1 yanvar qulflangan — holat «ok»; bo''sh davr endi o''tgan oy',
  zz.cc(zz.c()) || ' || ' || (select f ->> 'period' from zz.c(null) f),
  '^ok \| true 1100000 1665000 40000 2805000 2805000 0 \| - \| 0 0 \| \[\] \|\| 2027-01$');

-- ---------- (F) keyingi yil ----------
select zz.clock('2028-02-10 10:00+05');
select zz.chk('F1 2028-01: davr boshidagi pul 2027 yozuvlaridan; o''tgan yil ustuni (2027-01)',
  (select (f ->> 'prevFrom') || ' ' || (f ->> 'prevTo') || ' ' || (f ->> 'from') from zz.c('2028-01') f) || ' | '
  || zz.f4(zz.c('2028-01'), '010 220 221 230 240'),
  '^2027-01-01 2027-01-31 2028-01-01 \| 010=0/1750000 220=0/1665000 221=0/40000 230=2805000/1100000 240=2805000/2805000$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
