-- =====================================================================
-- test-fin-gl-report.sql — moliya ish rejasi 4-bosqichi, F4.6 (fin-gl-report.sql) sinovi: jurnal, OSV, kartochka, hisob tahlili.
--   (R) huquqlar; (O) OSV: davr boshi / aylanma / oxiri, balans tengligi, tahlil va statiya kesimi, ismlar faqat Direktorga (FD-28);
--   (K) kartochka: ketma-ket qoldiq, muxbir hisobvaraqlar, manba hujjat, kesim filtri, sahifalash; OSV → kartochka → hujjat zanjiri;
--   (J) jurnal: filtrlar, qidiruv, sahifalash; ismsiz rejim — asos, izoh va «O» tahlili; (A) hisob tahlili — ko'p qatorli yozuvda
--   taqsimot, jami = aylanma; (S) storno; (V) kiritma tekshiruvi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-report.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-report.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.man(p_day date, p_lines text, p_basis text default 'Sinov yozuvi', p_src jsonb default null) returns text language sql as $$
  select app.fin_gl_insert(case when p_src is null then 'manual' else 'auto' end, p_day, p_basis, p_lines::jsonb, p_src, null, 'U_ACC') ->> 'id' $$;
create or replace function zz.r(p_uid text, p_fn text, p jsonb) returns jsonb language sql as $$
  select coalesce(zz.js(zz.as(p_uid, format('select public.%I(%L)::text', p_fn, p))), to_jsonb(zz.as(p_uid, format('select public.%I(%L)::text', p_fn, p)))) $$;
-- OSV qatori: hisob[/kalit]=oDt/oKt/tDt/tKt/cDt/cKt
create or replace function zz.osv(p_uid text, p jsonb) returns text language sql as $$
  select coalesce(string_agg((x ->> 'account') || case when x ->> 'key' <> '' then '/' || (x ->> 'key') else '' end || '='
           || concat_ws('/', trim_scale((x ->> 'oDt')::numeric), trim_scale((x ->> 'oKt')::numeric), trim_scale((x ->> 'tDt')::numeric),
                        trim_scale((x ->> 'tKt')::numeric), trim_scale((x ->> 'cDt')::numeric), trim_scale((x ->> 'cKt')::numeric)), ' '), '-')
    from jsonb_array_elements(zz.r(p_uid, 'fin_gl_osv', p) -> 'rows') x $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, name) values ('st1', 'Sinov Bola Bir'), ('st2', 'Sinov Bola Ikki');
insert into public.fin_counterparties (id, kind, name) values ('c1', 'org', 'Sinov MChJ');
insert into public.staff (id, name) values ('s1', 'Sinov Xodim');
set local session_replication_role = origin;
select zz.clock('2027-02-20 10:00+05');
select zz.chk('U1 yozuvlar',
  (select count(*)::text from (values
    (zz.man('2027-01-05', '[{"account":"4010","debit":1000000,"analytics":{"S":"st1"}},{"account":"4010","debit":500000,"analytics":{"S":"st2"}},{"account":"9030","credit":1500000,"articleId":"IN-01"}]')),
    (zz.man('2027-01-06', '[{"account":"9050","debit":100000,"articleId":"IN-05"},{"account":"4010","credit":100000,"analytics":{"S":"st1"}}]')),
    (zz.man('2027-01-10', '[{"account":"5110","debit":700000,"articleId":"IN-01","analytics":{"B":"ba1"}},{"account":"4010","credit":700000,"analytics":{"S":"st2"}}]')),
    (zz.man('2027-01-16', '[{"account":"9420","debit":200000,"articleId":"EX-10"},{"account":"6010","credit":200000,"analytics":{"C":"c1"}}]')),
    (zz.man('2027-01-20', '[{"account":"5010","debit":100000,"articleId":"IN-01","analytics":{"K":"main"}},{"account":"5110","debit":200000,"articleId":"IN-01","analytics":{"B":"ba1"}},{"account":"4010","credit":300000,"analytics":{"S":"st1"}}]')),
    (zz.man('2027-02-03', '[{"account":"4010","debit":10,"analytics":{"S":"st1"}},{"account":"4010","debit":10,"analytics":{"S":"st2"}},{"account":"9030","credit":6.67,"articleId":"IN-01"},{"account":"9050","credit":13.33,"articleId":"IN-05"}]')),
    (zz.man('2027-02-04', '[{"account":"6010","debit":200000,"analytics":{"C":"c1"}},{"account":"5110","credit":200000,"articleId":"EX-10","analytics":{"B":"ba1"}}]')),
    (zz.man('2027-02-05', '[{"account":"4210","debit":50000,"analytics":{"E":"staff:s1"},"note":"Sinov izoh"},{"account":"5010","credit":50000,"articleId":"OP-09","analytics":{"K":"main","O":"Sinov Begona Shaxs"}}]')),
    (zz.man('2027-02-06', '[{"account":"4010","debit":40000,"analytics":{"S":"st1","INV":"inv1"},"note":"Sinov Bola Bir uchun"},{"account":"9030","credit":40000,"articleId":"IN-01"}]',
            'O''quv haqi hisoblandi: Sinov Bola Bir, 2027-02 (faktura inv1)', '{"type":"invoice","id":"inv1","kind":"accr","ver":1}'))
  ) v(id) where id is not null), '^9$');

-- ---------- (R) huquqlar ----------
select zz.chk('R1 kassir va mehmon — rad (4 hisobot)',
  (zz.r('U_KAS', 'fin_gl_osv', '{}') #>> '{}') || ' | ' || (zz.r('U_KAS', 'fin_gl_card', '{"account":"4010"}') #>> '{}') || ' | '
  || (zz.r('U_KAS', 'fin_gl_journal', '{}') #>> '{}') || ' | ' || (zz.r('U_KAS', 'fin_gl_analysis', '{"account":"4010"}') #>> '{}') || ' | '
  || (zz.r(null, 'fin_gl_osv', '{}') #>> '{}'),
  '^ERR 42501 \[fin:gl_rights\].* \| ERR 42501 \[fin:gl_rights\].* \| ERR 42501 \[fin:gl_rights\].* \| ERR 42501 \[fin:gl_rights\].* \| ERR 42501 .*$');
select zz.chk('R2 buxgalter va Direktor o''qiydi; masked — faqat buxgalterda',
  (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-01-31"}') ->> 'masked') || '/' || (zz.r('U_DIR', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-01-31"}') ->> 'masked'),
  '^true/false$');

-- ---------- (O) OSV ----------
select zz.chk('O1 yanvar OSV: davr boshi 0, aylanma va oxiri',
  zz.osv('U_ACC', '{"from":"2027-01-01","to":"2027-01-31"}'),
  '^(?=.*4010=0/0/1500000/1100000/400000/0)(?=.*5010=0/0/100000/0/100000/0)(?=.*5110=0/0/900000/0/900000/0)(?=.*6010=0/0/0/200000/0/200000)(?=.*9030=0/0/0/1500000/0/1500000).*$');
select zz.chk('O2 yanvar jami: Σ Dt = Σ Kt (uch juft), balanced',
  (select concat_ws('/', trim_scale((t ->> 'tDt')::numeric), trim_scale((t ->> 'tKt')::numeric), trim_scale((t ->> 'cDt')::numeric), trim_scale((t ->> 'cKt')::numeric))
     from (select zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-01-31"}') -> 'totals' t) z)
  || ' ' || (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-01-31"}') ->> 'balanced'),
  '^2800000/2800000/1700000/1700000 true$');
select zz.chk('O3 fevral OSV: davr boshi yanvar oxiridan',
  zz.osv('U_ACC', '{"from":"2027-02-01","to":"2027-02-28"}'),
  '^(?=.*4010=400000/0/40020/0/440020/0)(?=.*6010=0/200000/200000/0/0/0)(?=.*5010=100000/0/0/50000/50000/0).*$');
select zz.chk('O4 fevral balansi va oxiri (yanvar + fevral) teng',
  (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-02-01","to":"2027-02-28"}') ->> 'balanced') || ' '
  || (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-02-28"}') ->> 'balanced'), '^true true$');
select zz.chk('O5 4010 o''quvchilar kesimi (yoyilgan saldo)',
  zz.osv('U_ACC', '{"from":"2027-01-01","to":"2027-01-31","account":"4010","by":"S"}'),
  '^4010/st1=0/0/1000000/400000/600000/0 4010/st2=0/0/500000/700000/0/200000$');
select zz.chk('O6 ismlar: Direktorga bor, buxgalterga yo''q (FD-28)',
  coalesce(zz.r('U_DIR', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-01-31","account":"4010","by":"S"}') #>> '{names,S,st1}', '-') || ' | '
  || coalesce(zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-01-31","account":"4010","by":"S"}') ->> 'names', '-'),
  '^Sinov Bola Bir \| -$');
select zz.chk('O7 statiya kesimi (5110)',
  zz.osv('U_ACC', '{"from":"2027-01-01","to":"2027-02-28","account":"5110","by":"article"}'),
  '^5110/EX-10=0/0/0/200000/0/200000 5110/IN-01=0/0/900000/0/900000/0$');
select zz.chk('O8 «O» kesimi: buxgalterga — «—», Direktorga — matn',
  zz.osv('U_ACC', '{"from":"2027-02-01","to":"2027-02-28","account":"5010","by":"O"}') || ' | '
  || zz.osv('U_DIR', '{"from":"2027-02-01","to":"2027-02-28","account":"5010","by":"O"}'),
  '^5010=100000/0/0/0/100000/0 5010/—=0/0/0/50000/0/50000 \| 5010=100000/0/0/0/100000/0 5010/Sinov Begona Shaxs=0/0/0/50000/0/50000$');

-- ---------- (K) kartochka ----------
select zz.chk('K1 4010 kartochkasi (yanvar): qatorlar, ketma-ket qoldiq, oxiri = OSV',
  (select v ->> 'count' || ' ' || trim_scale((v ->> 'opening')::numeric) || ' ' || trim_scale((v ->> 'closing')::numeric) || ' '
          || (select string_agg(trim_scale((x ->> 'balance')::numeric)::text, ',') from jsonb_array_elements(v -> 'lines') x)
     from (select zz.r('U_ACC', 'fin_gl_card', '{"account":"4010","from":"2027-01-01","to":"2027-01-31"}') v) z),
  '^5 0 400000 1000000,1500000,1400000,700000,400000$');
select zz.chk('K2 muxbir hisobvaraqlar va manba (OSV → kartochka → hujjat)',
  (select string_agg(x ->> 'corr', ' ' order by (x ->> 'day'), (x ->> 'no')::int, (x ->> 'lineNo')::int)
     from jsonb_array_elements(zz.r('U_ACC', 'fin_gl_card', '{"account":"4010","from":"2027-01-01","to":"2027-01-31"}') -> 'lines') x)
  || ' | ' || (select (zz.js(zz.as('U_ACC', format('select public.fin_gl_entry_get(%L)::text', x ->> 'entryId'))) ->> 'basis')
                 from jsonb_array_elements(zz.r('U_ACC', 'fin_gl_card', '{"account":"4010","from":"2027-01-20","to":"2027-01-20"}') -> 'lines') x),
  '^\["9030"\] \["9030"\] \["9050"\] \["5110"\] \["5010", "5110"\] \| Sinov yozuvi$');
select zz.chk('K3 kesim filtri: 4010 / st2 (yanvar–fevral)',
  (select v ->> 'count' || ' ' || trim_scale((v ->> 'closing')::numeric) || ' ' || trim_scale((v ->> 'tDt')::numeric) || ' ' || trim_scale((v ->> 'tKt')::numeric)
     from (select zz.r('U_ACC', 'fin_gl_card', '{"account":"4010","from":"2027-01-01","to":"2027-02-28","key":"S","value":"st2"}') v) z),
  '^3 -199990 500010 700000$');
select zz.chk('K4 sahifalash: limit 2, offset 1 — qoldiq to''liq ro''yxatdagidek, truncated',
  (select jsonb_array_length(v -> 'lines') || ' ' || (v ->> 'truncated') || ' ' || trim_scale((v #>> '{lines,0,balance}')::numeric)
     from (select zz.r('U_ACC', 'fin_gl_card', '{"account":"4010","from":"2027-01-01","to":"2027-01-31","limit":2,"offset":1}') v) z),
  '^2 true 1500000$');
select zz.chk('K5 davr boshi qoldig''i (fevral) va statiya filtri',
  trim_scale((zz.r('U_ACC', 'fin_gl_card', '{"account":"4010","from":"2027-02-01","to":"2027-02-28"}') ->> 'opening')::numeric) || ' '
  || (zz.r('U_ACC', 'fin_gl_card', '{"account":"5110","from":"2027-01-01","to":"2027-02-28","article":"EX-10"}') ->> 'count'),
  '^400000 1$');
select zz.chk('K6 «O» kesimi kartochkada buxgalterga yopiq',
  zz.r('U_ACC', 'fin_gl_card', '{"account":"5010","key":"O","value":"x","from":"2027-02-01","to":"2027-02-28"}') #>> '{}', '^ERR 42501 \[fin:gl_rights\]');

-- ---------- (J) jurnal ----------
select zz.chk('J1 jurnal: soni, jami, tartib',
  (select v ->> 'count' || ' ' || trim_scale((v ->> 'amount')::numeric) || ' ' || (select string_agg(x ->> 'day', ',') from jsonb_array_elements(v -> 'entries') x)
     from (select zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-01-31"}') v) z),
  '^5 2800000 2027-01-05,2027-01-06,2027-01-10,2027-01-16,2027-01-20$');
select zz.chk('J2 filtrlar: hisobvaraq, tur, qidiruv (raqam), sahifa',
  (zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-02-28","account":"5010"}') ->> 'count') || ' '
  || (zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-02-28","kind":"auto"}') ->> 'count') || ' '
  || (zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-02-28","q":"inv1"}') ->> 'count') || ' '
  || (select jsonb_array_length(v -> 'entries') || '/' || (v ->> 'truncated') from (select zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-02-28","limit":4,"offset":8}') v) z),
  '^2 1 1 1/false$');
select zz.chk('J3 ismsiz rejim: avtomatik yozuv asosi va izohi (buxgalter) / to''liq (Direktor)',
  (select (x ->> 'basis') || ' ~ ' || (x #>> '{lines,0,note}') from jsonb_array_elements(zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-02-06","to":"2027-02-06"}') -> 'entries') x)
  || ' | ' || (select (x ->> 'basis') || ' ~ ' || (x #>> '{lines,0,note}') from jsonb_array_elements(zz.r('U_DIR', 'fin_gl_journal', '{"from":"2027-02-06","to":"2027-02-06"}') -> 'entries') x),
  '^O''quv haqi hisoblandi \(inv1\) \[ismsiz\] ~  \| O''quv haqi hisoblandi: Sinov Bola Bir, 2027-02 \(faktura inv1\) ~ Sinov Bola Bir uchun$');
select zz.chk('J4 qo''lda yozuv izohi qoladi; «O» tahlili buxgalterga «—»; Direktor ismlari (E, S, C)',
  (select (x #>> '{lines,0,note}') || ' / ' || (x #>> '{lines,1,analytics,O}') from jsonb_array_elements(zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-02-05","to":"2027-02-05"}') -> 'entries') x)
  || ' | ' || (select (x #>> '{lines,1,analytics,O}') from jsonb_array_elements(zz.r('U_DIR', 'fin_gl_journal', '{"from":"2027-02-05","to":"2027-02-05"}') -> 'entries') x)
  || ' | ' || (select concat_ws(',', v #>> '{names,E,staff:s1}', v #>> '{names,S,st1}', v #>> '{names,C,c1}') from (select zz.r('U_DIR', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-02-28"}') v) z)
  || ' | ' || coalesce(zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-02-28"}') ->> 'names', '-'),
  '^Sinov izoh / — \| Sinov Begona Shaxs \| Sinov Xodim,Sinov Bola Bir,Sinov MChJ \| -$');
select zz.chk('J5 qidiruv asos matni bo''yicha emas (ism bilan topilmaydi)',
  zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-01-01","to":"2027-02-28","q":"Sinov Bola Bir"}') ->> 'count', '^0$');

-- ---------- (A) hisob tahlili ----------
select zz.chk('A1 4010 tahlili (yanvar): muxbirlar, jami = aylanma', (select
  (select string_agg((x ->> 'account') || '=' || trim_scale((x ->> 'amount')::numeric), ',') from jsonb_array_elements(v -> 'debit') x) || ' | '
  || (select string_agg((x ->> 'account') || '=' || trim_scale((x ->> 'amount')::numeric), ',') from jsonb_array_elements(v -> 'credit') x) || ' | '
  || trim_scale((v ->> 'tDt')::numeric) || '/' || trim_scale((v ->> 'tKt')::numeric)
  from (select zz.r('U_ACC', 'fin_gl_analysis', '{"account":"4010","from":"2027-01-01","to":"2027-01-31"}') v) z),
  '^9030=1500000 \| 5010=100000,5110=900000,9050=100000 \| 1500000/1100000$');
select zz.chk('A2 tiyin taqsimoti: jami aylanmaga teng (fevral 4010 Dt)',
  (select trim_scale(sum((x ->> 'amount')::numeric))::text || '=' || trim_scale((v ->> 'tDt')::numeric) from (select zz.r('U_ACC', 'fin_gl_analysis', '{"account":"4010","from":"2027-02-03","to":"2027-02-03"}') v) z,
     jsonb_array_elements(v -> 'debit') x group by v), '^20=20$');

-- ---------- (S) storno ----------
select zz.chk('S1 storno — aylanma manfiy, OSV balansda, 4010 oxiri kamayadi',
  (select coalesce(app.fin_gl_reverse(zz.q($q$select e.id from public.gl_entries e where e.day = '2027-02-06'$q$), '2027-02-10', 'Sinov storno sababi', 'U_ACC') ->> 'id', '-') <> '-')::text
  || ' ' || (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-02-01","to":"2027-02-28"}') ->> 'balanced') || ' '
  || zz.osv('U_ACC', '{"from":"2027-02-01","to":"2027-02-28","account":"4010"}')
  || ' ' || (select x ->> 'basis' from jsonb_array_elements(zz.r('U_ACC', 'fin_gl_journal', '{"from":"2027-02-10","to":"2027-02-10"}') -> 'entries') x),
  '^true true 4010=400000/0/20/0/400020/0 Storno: O''quv haqi hisoblandi \(inv1\) \[ismsiz\]$');

-- ---------- (V) kiritma ----------
select zz.chk('V1 davr, hisobvaraq, kesim xatolari',
  (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-02-01","to":"2027-01-01"}') #>> '{}') || ' | ' || (zz.r('U_ACC', 'fin_gl_osv', '{"from":"x"}') #>> '{}') || ' | '
  || (zz.r('U_ACC', 'fin_gl_osv', '{"by":"S"}') #>> '{}') || ' | ' || (zz.r('U_ACC', 'fin_gl_osv', '{"account":"4010","by":"s;x"}') #>> '{}') || ' | '
  || (zz.r('U_ACC', 'fin_gl_card', '{"account":"9999x"}') #>> '{}') || ' | ' || (zz.r('U_ACC', 'fin_gl_journal', '{"kind":"zz"}') #>> '{}') || ' | '
  || (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2024-01-01","to":"2027-01-01"}') #>> '{}'),
  '^ERR 22023 \[fin:gl_rep_range\].* \| ERR 22023 \[fin:gl_rep_range\].* \| ERR 22023 \[fin:gl_rep_account\].* \| ERR 22023 \[fin:gl_rep_by\].* \| ERR 22023 \[fin:gl_rep_account\].* \| ERR 22023 \[fin:gl_rep_by\].* \| ERR 22023 \[fin:gl_rep_range\].*$');
select zz.chk('V2 standart davr — joriy oy (fevral)',
  (zz.r('U_ACC', 'fin_gl_osv', '{}') ->> 'from') || '/' || (zz.r('U_ACC', 'fin_gl_osv', '{}') ->> 'to'), '^2027-02-01/2027-02-28$');

-- ---------- (P) audit 2026-12-15: boshlang'ich qoldiq (A8-F6) va balansdan tashqari hisobvaraqlar (A8-F5) ----------
--   Boshlang'ich qoldiq yozuvi bosh kitob boshlanish kuni (01.01.2027) bilan — OSV / kartochka / tahlilda davr boshi qoldig'i (yanvar
--   aylanmasi emas), uning teskari yozuvi ham (1-shakl / 4-shakl kabi). BT (001/006/007/014) — bir tomonlama: OSV jamisi va balans
--   tengligiga kirmaydi (offBalance), tahlilda muxbir emas.
savepoint p1;
select zz.clock('2027-03-20 10:00+05');
select null from (values
  (app.fin_gl_insert('opening', '2027-01-01', 'Sinov boshlang''ich qoldiq', '[{"account":"0130","debit":5000000},{"account":"8330","credit":5000000}]'::jsonb, null, null, 'U_ACC') ->> 'id'),
  (app.fin_gl_insert('opening', '2027-01-01', 'Sinov boshlang''ich qoldiq (balansdan tashqari)', '[{"account":"001","debit":2000000}]'::jsonb, null, null, 'U_ACC') ->> 'id'),
  (app.fin_gl_insert('manual', '2027-03-05', 'Sinov PR-18', '[{"account":"007","debit":150000,"analytics":{"S":"st2"}},{"account":"9430","debit":150000,"articleId":"EX-45","analytics":{"S":"st2"}},{"account":"4010","credit":150000,"analytics":{"S":"st2"}}]'::jsonb, null, null, 'U_ACC') ->> 'id')
) v(x);
select null from (values (app.fin_gl_insert('opening', '2027-01-01', 'Sinov boshlang''ich qoldiq (xato)', '[{"account":"0130","debit":100},{"account":"8330","credit":100}]'::jsonb, null, null, 'U_ACC') ->> 'id')) v(x);
select null from (values (app.fin_gl_reverse((select id from public.gl_entries where kind = 'opening' and amount = 100), '2027-02-10', 'Sinov qoldiq xatosi', 'U_ACC') ->> 'kind')) v(x);
select zz.chk('P1 yanvar OSV: boshlang''ich qoldiq — davr boshi (aylanma emas); jami va balans 001 siz (offBalance — alohida)',
  zz.osv('U_ACC', '{"from":"2027-01-01","to":"2027-01-31","account":"0130"}') || ' | '
  || (select concat_ws('/', trim_scale((t ->> 'oDt')::numeric), trim_scale((t ->> 'oKt')::numeric), trim_scale((t ->> 'tDt')::numeric),
                       trim_scale((t ->> 'tKt')::numeric), trim_scale((t ->> 'cDt')::numeric), trim_scale((t ->> 'cKt')::numeric))
            || ' ' || (v ->> 'balanced') || ' ' || coalesce(trim_scale((v #>> '{offBalance,oDt}')::numeric)::text, '-')
            || ' ' || (select string_agg(x ->> 'account', ',') from jsonb_array_elements(v -> 'rows') x where x ->> 'kind' = 'BT')
        from (select zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-01-01","to":"2027-01-31"}') v) z, lateral (select v -> 'totals' t) tt),
  '^0130=5000100/0/0/0/5000100/0 \| 5000100/5000100/2800000/2800000/6700100/6700100 true 2000000 001$');
select zz.chk('P2 fevral OSV: boshlang''ich qoldiqning teskari yozuvi (10.02) ham davr boshiga — aylanmada yo''q',
  zz.osv('U_ACC', '{"from":"2027-02-01","to":"2027-02-28","account":"0130"}') || ' | ' || (zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-02-01","to":"2027-02-28"}') ->> 'balanced'),
  '^0130=5000000/0/0/0/5000000/0 \| true$');
select zz.chk('P3 kartochka va tahlil (0130, yanvar): davr boshi 5 000 100, qator / aylanma / muxbir yo''q',
  (select concat_ws(' ', v ->> 'count', trim_scale((v ->> 'opening')::numeric), trim_scale((v ->> 'tDt')::numeric), trim_scale((v ->> 'closing')::numeric))
     from (select zz.r('U_ACC', 'fin_gl_card', '{"account":"0130","from":"2027-01-01","to":"2027-01-31"}') v) z) || ' | '
  || (select concat_ws(' ', trim_scale((v ->> 'opening')::numeric), trim_scale((v ->> 'tDt')::numeric), (v -> 'debit')::text, trim_scale((v ->> 'closing')::numeric))
        from (select zz.r('U_ACC', 'fin_gl_analysis', '{"account":"0130","from":"2027-01-01","to":"2027-01-31"}') v) z),
  '^0 5000100 0 5000100 \| 5000100 0 \[\] 5000100$');
select zz.chk('P4 mart OSV: PR-18 dagi 007 qatori jamiga kirmaydi — balans teng; offBalance: 001 qoldig''i va 007 aylanmasi',
  (select concat_ws('/', trim_scale((v #>> '{totals,tDt}')::numeric), trim_scale((v #>> '{totals,tKt}')::numeric)) || ' ' || (v ->> 'balanced') || ' '
          || concat_ws('/', trim_scale((v #>> '{offBalance,oDt}')::numeric), trim_scale((v #>> '{offBalance,tDt}')::numeric), trim_scale((v #>> '{offBalance,cDt}')::numeric))
     from (select zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-03-01","to":"2027-03-31"}') v) z),
  '^150000/150000 true 2000000/150000/2150000$');
select zz.chk('P5 mart tahlili: 4010 Kt aylanmasi to''liq 9430 ga (007 ga ulush yo''q); 007 — muxbirsiz',
  (select (select string_agg((x ->> 'account') || '=' || trim_scale((x ->> 'amount')::numeric), ',') from jsonb_array_elements(v -> 'credit') x) || ' ' || trim_scale((v ->> 'tKt')::numeric)
     from (select zz.r('U_ACC', 'fin_gl_analysis', '{"account":"4010","from":"2027-03-01","to":"2027-03-31"}') v) z) || ' | '
  || (select (v -> 'debit')::text || ' ' || trim_scale((v ->> 'tDt')::numeric)
        from (select zz.r('U_ACC', 'fin_gl_analysis', '{"account":"007","from":"2027-03-01","to":"2027-03-31"}') v) z),
  '^9430=150000 150000 \| \[\] 150000$');
select zz.chk('P6 bitta hisobvaraq (007) tanlansa — jami o''sha qatorlar (balans tengligi tekshirilmaydi)',
  (select concat_ws('/', trim_scale((v #>> '{totals,oDt}')::numeric), trim_scale((v #>> '{totals,tDt}')::numeric)) || ' ' || coalesce(v ->> 'balanced', '-') || ' ' || coalesce(v ->> 'offBalance', '-')
     from (select zz.r('U_ACC', 'fin_gl_osv', '{"from":"2027-03-01","to":"2027-03-31","account":"007"}') v) z),
  '^0/150000 - -$');
-- natijalar savepoint orqaga qaytarilganda yo'qolmasin
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint p1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
