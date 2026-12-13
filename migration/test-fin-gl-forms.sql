-- =====================================================================
-- test-fin-gl-forms.sql — moliya ish rejasi 5-bosqichi, F5.1 (fin-gl-forms.sql) sinovi: 1-shakl (balans) va 2-shakl (moliyaviy natijalar)
--   qoralamasi bosh kitobdan. (A) huquq; (B) tekshiruvlar va bo'sh holat; (C) yozuvlar: satrlar, 400 = 780 (boshi va oxiri), 2-shakl,
--   qoralama holati; (E) 0000 qoldig'i va yopish yozuvisiz 9910 — xato; (D) oy yopish: MC-7 tannarx 2-shaklga kiradi, MC-8 … MC-11
--   kirmaydi, 270 = MC-11; qulf — holat «ok»; kechikkan yozuv yopilmasa — 270 ≠ MC-11, xato; (F) keyingi yil: o'tgan yil ustuni,
--   yil boshidagi qoldiq.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-forms.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-forms.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.f(p_m text default '2027-01', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_forms(%L)::text', case when p_m is null then '{}'::jsonb else jsonb_build_object('period', p_m) end))) $$;
-- 1-shakl satrlari: kod=boshi/oxiri (0 bo'lganlari tashlanadi)
create or replace function zz.f1(p jsonb, p_codes text) returns text language sql as $$
  select coalesce(string_agg((x ->> 'code') || '=' || coalesce(trim_scale((x ->> 'start')::numeric)::text, '-') || '/'
                             || coalesce(trim_scale((x ->> 'end')::numeric)::text, '-'), ' ' order by o), '-')
    from jsonb_array_elements(p -> 'form1') with ordinality a(x, o) where (x ->> 'code') = any (string_to_array(p_codes, ' ')) $$;
-- 2-shakl satrlari: kod=joriy/o'tgan yil
create or replace function zz.f2(p jsonb, p_codes text) returns text language sql as $$
  select coalesce(string_agg((x ->> 'code') || '=' || coalesce(trim_scale((x ->> 'value')::numeric)::text, '-') || '/'
                             || coalesce(trim_scale((x ->> 'prev')::numeric)::text, '-'), ' ' order by o), '-')
    from jsonb_array_elements(p -> 'form2') with ordinality a(x, o) where (x ->> 'code') = any (string_to_array(p_codes, ' ')) $$;
-- tekshiruvlar qisqachasi: holat | balans ok aktiv passiv (boshi) | natija applicable ok 270 mc11 ochiq oylar | 0000 | xaritasiz | manfiy
create or replace function zz.fc(p jsonb) returns text language sql as $$
  select (p ->> 'status') || ' | ' || (c #>> '{balance,ok}') || ' ' || trim_scale((c #>> '{balance,aktiv}')::numeric) || ' ' || trim_scale((c #>> '{balance,passiv}')::numeric)
         || ' (' || trim_scale((c #>> '{balance,aktivStart}')::numeric) || ' ' || trim_scale((c #>> '{balance,passivStart}')::numeric) || ') | '
         || (c #>> '{result,applicable}') || ' ' || (c #>> '{result,ok}') || ' ' || coalesce(trim_scale((c #>> '{result,f270}')::numeric)::text, '-') || ' '
         || trim_scale((c #>> '{result,mc11}')::numeric) || ' ' || (c #> '{result,openMonths}')::text || ' | '
         || (c #>> '{tech0000,ok}') || ' ' || trim_scale((c #>> '{tech0000,end}')::numeric) || ' | ' || (c -> 'unmapped')::text || ' | ' || (c -> 'negative')::text
    from (select p -> 'checks' c) x $$;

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
  zz.as('U_KAS', 'select public.fin_gl_forms()::text') || ' | ' || (zz.f('2027-01', 'U_FM') ->> 'period') || ' ' || (zz.f('2027-01', 'U_DIR') ->> 'period'),
  '^ERR 42501 \[fin:gl_rights\].* \| 2027-01 2027-01$');

-- ---------- (B) tekshiruvlar va bo'sh holat ----------
select zz.chk('B1 noma''lum kalit, obyekt emas, noto''g''ri / kelajak / boshlanishdan oldingi davr',
  zz.as('U_ACC', $x$select public.fin_gl_forms('{"period":"2027-01","x":1}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_forms('[1]')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_forms('{"period":"2027-13"}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_forms('{"period":"2027-02"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_gl_forms('{"period":"2026-12"}')::text$x$),
  '^ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:gl_period\].* \| ERR 22023 \[fin:gl_future\].* \| ERR 22023 \[fin:gl_period\] Bosh kitob 01.01.2027 dan boshlangan');
select zz.chk('B2 bo''sh davr: o''tgan oy bosh kitobdan oldin — joriy oy (2027-01); davr yil boshidan; o''tgan yil ustuni yo''q',
  (select (f ->> 'period') || ' ' || (f ->> 'from') || ' ' || (f ->> 'to') || ' ' || (f ->> 'yearStart') || ' ' || coalesce(f ->> 'prevFrom', '-') || ' '
          || jsonb_array_length(f -> 'form1') || ' ' || jsonb_array_length(f -> 'form2') from zz.f(null) f),
  '^2027-01 2027-01-01 2027-01-31 2027-01-01 - 88 27$');
select zz.chk('B3 bo''sh baza: balans 0 = 0, qoralama (yanvar ochiq), 270 = 0',
  zz.fc(zz.f()) || ' || ' || zz.f2(zz.f(), '010 270'),
  '^draft \| true 0 0 \(0 0\) \| false false 0 0 \["2027-01"\] \| true 0 \| \[\] \| \[\] \|\| 010=0/- 270=0/-$');
select zz.clock('2026-12-15 10:00+05');
select zz.chk('B4 bosh kitob hali boshlanmagan — faqat holat (notStarted)',
  (select (f ->> 'notStarted') || ' ' || (f ->> 'glStart') || ' ' || (f ->> 'period') from zz.f(null) f),
  '^true 2027-01-01 2027-01$');
select zz.clock('2027-01-20 10:00+05');

-- ---------- (C) yozuvlar ----------
select zz.chk('C0 yozuvlar: boshlang''ich qoldiq va yanvar operatsiyalari',
  (select count(*)::text from (values
    (zz.man('2027-01-01', '[{"account":"0130","debit":5000000},{"account":"0230","credit":1000000},{"account":"8330","credit":4000000}]', 'opening')),
    (zz.man('2027-01-05', '[{"account":"4890","debit":1500000},{"account":"9030","credit":1500000,"articleId":"IN-01"}]')),
    (zz.man('2027-01-06', '[{"account":"9050","debit":100000,"articleId":"IN-05"},{"account":"4890","credit":100000}]')),
    (zz.man('2027-01-10', '[{"account":"5110","debit":700000,"articleId":"IN-01","analytics":{"B":"ba1"}},{"account":"4890","credit":700000}]')),
    (zz.man('2027-01-15', '[{"account":"2010","debit":300000,"articleId":"EX-01"},{"account":"6990","credit":300000}]')),
    (zz.man('2027-01-16', '[{"account":"9420","debit":200000,"articleId":"EX-03"},{"account":"6010","credit":200000,"analytics":{"C":"c1"}}]'))
  ) v(id) where id ~ '^gl_'), '^6$');
select zz.chk('C1 1-shakl aktiv: asosiy vosita, eskirish, qoldiq qiymat; tugallanmagan (2010), debitor, bank; 400',
  zz.f1(zz.f(), '010 011 012 130 160 310 210 340 320 390 400'),
  '^010=5000000/5000000 011=1000000/1000000 012=4000000/4000000 130=4000000/4000000 160=0/300000 310=0/700000 210=0/700000 340=0/700000 320=0/700000 390=0/1700000 400=4000000/5700000$');
select zz.chk('C2 1-shakl passiv: ustav kapitali, yopilmagan natija 450 da, kreditorlar; 780 = 400',
  zz.f1(zz.f(), '410 450 480 610 760 600 770 780'),
  '^410=4000000/4000000 450=0/1200000 480=4000000/5200000 610=0/200000 760=0/300000 600=0/500000 770=0/500000 780=4000000/5700000$');
select zz.chk('C3 2-shakl: sof tushum (chegirma ayirilgan), ma''muriy xarajat, sof foyda; holat — qoralama',
  zz.f2(zz.f(), '010 020 030 060 040 100 220 240 270') || ' || ' || zz.fc(zz.f()),
  '^010=1400000/- 020=0/- 030=1400000/- 060=200000/- 040=200000/- 100=1200000/- 220=1200000/- 240=1200000/- 270=1200000/- \|\| draft \| true 5700000 5700000 \(4000000 4000000\) \| false false 1200000 0 \["2027-01"\] \| true 0 \| \[\] \| \[\]$');
select zz.chk('C4 satr turlari: sarlavha, jami, item; 2-shakl jami belgisi',
  (select string_agg((x ->> 'code') || ':' || (x ->> 'kind') || ':' || coalesce(x ->> 'total', '-'), ' ' order by o)
     from jsonb_array_elements(zz.f() -> 'form1') with ordinality a(x, o) where x ->> 'code' in ('A', '010', '012', '400', '780')) || ' | '
  || (select string_agg((x ->> 'code') || ':' || (x ->> 'kind') || ':' || (x ->> 'total'), ' ' order by o)
     from jsonb_array_elements(zz.f() -> 'form2') with ordinality a(x, o) where x ->> 'code' in ('010', '040', '270')),
  '^A:head:- 010:item:false 012:total:true 400:total:true 780:total:true \| 010:inc:false 040:exp:true 270:res:true$');

-- ---------- (E) xatolar (vaqtinchalik, savepoint) ----------
savepoint e1;
select null from (values (zz.man('2027-01-01', '[{"account":"4890","debit":100},{"account":"0000","credit":100}]', 'opening'))) v(x);
select zz.chk('E1 0000 da qoldiq — balans teng emas, holat «xato»',
  zz.fc(zz.f()),
  '^error \| false 5700100 5700000 \(4000100 4000000\) \| false false 1200000 0 \["2027-01"\] \| false -100 \| \[\] \| \[\]$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');
savepoint e2;
select null from (values (zz.man('2027-01-17', '[{"account":"4890","debit":10},{"account":"9910","credit":10,"articleId":"IN-01"}]'))) v(x);
select zz.chk('E2 yopish yozuvisiz 9910 harakati — xaritasiz ro''yxatda, holat «xato» (balans teng)',
  zz.fc(zz.f()),
  '^error \| true 5700010 5700010 .* \| \[\{"amount": -10, "account": "9910"\}\] \| \[\]$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e2;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');
savepoint e3;
select null from (values (zz.man('2027-01-17', '[{"account":"6010","debit":300000,"analytics":{"C":"c1"}},{"account":"5110","credit":300000,"articleId":"EX-03","analytics":{"B":"ba1"}}]'))) v(x);
select zz.chk('E3 manfiy satr ma''lumot uchun (6010 debet qoldig''i), holatga ta''sir qilmaydi',
  zz.fc(zz.f()) || ' || ' || zz.f1(zz.f(), '610'),
  '^draft \| true .* \| \[\] \| \[\{"code": "610", "value": -100000\}\] \|\| 610=0/-100000$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e3;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- ---------- (D) oy yopish ----------
select zz.clock('2027-02-03 10:00+05');
select null from (select zz.raw($x$update public.fin_channels set active = false returning 1$x$)) x;
select zz.chk('D1 oy yopish bajarildi: natija 1 200 000 − tannarx 300 000 = 900 000',
  zz.run(), '^[0-9]+/0/0/[0-9]+ r=900000$');
select zz.chk('D2 2-shakl: MC-7 tannarx kiradi (020), MC-8 … MC-11 yozuvlari kirmaydi; 270 = MC-11, lekin oy qulflanmagan — qoralama',
  zz.f2(zz.f(), '010 020 030 060 270') || ' || ' || zz.fc(zz.f()),
  '^010=1400000/- 020=300000/- 030=1100000/- 060=200000/- 270=900000/- \|\| draft \| true 5400000 5400000 \(4000000 4000000\) \| false false 900000 900000 \["2027-01"\] \| true 0 \| \[\] \| \[\]$');
select zz.chk('D3 1-shakl yopishdan keyin: 2010 nol, natija 8710 da (450)',
  zz.f1(zz.f(), '160 390 400 450 780'),
  '^160=0/0 390=0/1400000 400=4000000/5400000 450=0/900000 780=4000000/5400000$');
select null from zz.raw($x$update public.gl_periods set status = 'locked', "lockedAt" = now() where id = '2027-01' returning 1$x$);
select zz.chk('D4 yanvar qulflangan: 270 = MC-11 solishtirildi — holat «ok»',
  zz.fc(zz.f()), '^ok \| true 5400000 5400000 \(4000000 4000000\) \| true true 900000 900000 \[\] \| true 0 \| \[\] \| \[\]$');
select zz.chk('D5 bo''sh davr endi o''tgan oy — yanvar', zz.f(null) ->> 'period', '^2027-01$');
savepoint d6;
select null from zz.raw($x$update public.gl_periods set status = 'open', "lockedAt" = null where id = '2027-01' returning 1$x$);
select null from (values (zz.man('2027-01-25', '[{"account":"9420","debit":50000,"articleId":"EX-03"},{"account":"6010","credit":50000,"analytics":{"C":"c1"}}]'))) v(x);
select null from zz.raw($x$update public.gl_periods set status = 'locked', "lockedAt" = now() where id = '2027-01' returning 1$x$);
select zz.chk('D6 kechikkan xarajat qayta yopishsiz — 270 = 850 000, MC-11 = 900 000: holat «xato», balans baribir teng',
  (select (f ->> 'status') || ' ' || (f #>> '{checks,result,diff}') || ' ' || (f #>> '{checks,balance,ok}') from zz.f() f),
  '^error -50000(\.00)? true$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint d6;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- ---------- (F) keyingi yil ----------
select zz.clock('2028-02-10 10:00+05');
select zz.chk('F1 2028-01: o''tgan yil ustuni (2027-01), yil boshidagi qoldiq 2027 yozuvlaridan',
  (select (f ->> 'prevFrom') || ' ' || (f ->> 'prevTo') || ' ' || (f ->> 'from') from zz.f('2028-01') f) || ' | '
  || zz.f2(zz.f('2028-01'), '010 020 270') || ' | ' || zz.f1(zz.f('2028-01'), '340 400 450 780'),
  '^2027-01-01 2027-01-31 2028-01-01 \| 010=0/1400000 020=0/300000 270=0/900000 \| 340=700000/700000 400=5400000/5400000 450=900000/900000 780=5400000/5400000$');
select zz.chk('F2 2027-12 davri: yil boshidan 12 oy, ochiq oylar fevral … dekabr; 2-shakl yil bo''yi',
  (select (f ->> 'from') || ' ' || (f ->> 'to') || ' ' || jsonb_array_length(f #> '{checks,result,openMonths}') || ' ' || (f ->> 'status') from zz.f('2027-12') f)
  || ' | ' || zz.f2(zz.f('2027-12'), '270'),
  '^2027-01-01 2027-12-31 11 draft \| 270=900000/-$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
