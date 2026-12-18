-- =====================================================================
-- test-fin-gl-export.sql — moliya ish rejasi 4-bosqichi, F4.9 (fin-gl-export.sql) sinovi: oylik bosh kitob to'plami (RP-16, E5–E8)
--   va 1C shabloni (FD-03). (A) huquq va kiritma; (B) juftlar: ikki qatorli, bir Dt — ko'p Kt, ko'p Dt — ko'p Kt (ikki ko'rsatkich),
--   qizil storno; subkonto va statiya; yozuvlar ro'yxati; ismsiz rejim (FD-28); (C) qabul mezoni — juftlar OSV aylanmasiga qayta
--   yig'iladi (server check va sinovning o'z hisobi); (D) aralash ishorali yozuv (aylantirish belgisi), bo'sh oy.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-export.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-export.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.mp(p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_manual_post(%L)::text', p)) $$;
create or replace function zz.mr(p_id text, p_reason text default 'Sinov: xato yozuv bekor qilinadi', p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_manual_reverse(%L)::text', jsonb_build_object('id', p_id, 'reason', p_reason))) $$;
create or replace function zz.id(p text) returns text language sql as $$ select zz.js(p) ->> 'id' $$;
create or replace function zz.auto(p_day date, p_lines text, p_src text) returns text language sql as $$
  select app.fin_gl_insert('auto', p_day, 'Sinov avtomatik yozuvi', p_lines::jsonb, jsonb_build_object('type', 'bank_line', 'id', p_src, 'kind', 'post'), null, null) ->> 'id' $$;
create or replace function zz.p(p_day text, p_req text, p_lines text) returns jsonb language sql as $$
  select jsonb_build_object('day', p_day, 'reason', 'Sinov: buxgalter ma''lumotnomasi asosida', 'reqId', p_req, 'lines', p_lines::jsonb) $$;
-- eksport javobi
create or replace function zz.ex(p_m text default null, p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_export(%L)::text', case when p_m is null then '{}'::jsonb else jsonb_build_object('month', p_m) end))) $$;
-- juftlar qisqachasi: Dt/Kt/summa[*] ; … (bir tomonlama provodkada bo'sh tomon — bo'sh matn)
create or replace function zz.pairs(x jsonb) returns text language sql as $$
  select coalesce(string_agg(coalesce(r ->> 'd', '') || '/' || coalesce(r ->> 'k', '') || '/' || trim_scale((r ->> 'amount')::numeric) || case when r ? 'norm' then '*' else '' end, ';' order by o), '-')
    from jsonb_array_elements(x -> 'postings') with ordinality t(r, o) $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.teachers (id, "teacherId", name) values ('t1', 'T001', 'Sinov Ustoz Bir');
insert into public.students (id, name) values ('st1', 'Sinov Bola Bir'), ('st2', 'Sinov Bola Ikki');
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
select null from zz.auto('2027-01-10', '[{"account":"4210","debit":1500000,"analytics":{"E":"teachers:t1"}},{"account":"5110","credit":1500000,"articleId":"OP-08","analytics":{"B":"b1"}}]', 'bl1');
select null from zz.auto('2027-01-12', '[{"account":"4010","debit":1000000,"analytics":{"S":"st1"}},{"account":"9390","credit":700000,"articleId":"IN-06"},{"account":"6310","credit":300000,"analytics":{"S":"st2"}}]', 'bl2');
select null from zz.auto('2027-01-14', '[{"account":"2010","debit":300000,"articleId":"EX-10"},{"account":"4210","debit":200000,"analytics":{"E":"teachers:t1"}},{"account":"5110","credit":400000,"articleId":"EX-10","analytics":{"B":"b1"}},{"account":"6710","credit":100000,"analytics":{"E":"teachers:t1"}}]', 'bl3');
select zz.mr(zz.id(zz.mp(zz.p('2027-01-15', 'reqX0000001', '[{"account":"6310","debit":50000,"analytics":{"S":"st1"}},{"account":"9390","credit":50000,"articleId":"IN-06"}]')))) is not null as _;
select zz.clock('2027-02-03 10:00+05');
select null from zz.auto('2027-01-31', '[{"account":"2010","debit":1,"articleId":"EX-10"},{"account":"5110","credit":1,"articleId":"EX-10","analytics":{"B":"b1"}}]', 'bl4');
select null from zz.auto('2027-02-02', '[{"account":"2010","debit":7,"articleId":"EX-10"},{"account":"5110","credit":7,"articleId":"EX-10","analytics":{"B":"b1"}}]', 'bl5');

-- ---------- (A) huquq va kiritma ----------
select zz.chk('A1 kassir — rad; noto''g''ri oy — rad; massiv — rad; bo''sh oy — o''tgan oy (2027-01)',
  zz.as('U_KAS', 'select public.fin_gl_export(''{}'')::text') || ' | '
  || zz.as('U_ACC', 'select public.fin_gl_export(''{"month":"2027-13"}'')::text') || ' | '
  || zz.as('U_ACC', 'select public.fin_gl_export(''[]'')::text') || ' | '
  || (zz.ex() ->> 'month') || ' ' || (zz.ex() ->> 'from') || ' ' || (zz.ex() ->> 'to') || ' ' || (zz.ex() ->> 'period'),
  '^ERR 42501 \[fin:gl_rights\].* \| ERR 22023 \[fin:gl_exp_month\].* \| ERR 22023 \[fin:bad_input\].* \| 2027-01 2027-01-01 2027-01-31 open$');
select zz.chk('A2 Moliya menejeri va Direktor ham oladi',
  (zz.ex('2027-01', 'U_FM') ->> 'month') || ' ' || (zz.ex('2027-01', 'U_DIR') ->> 'month'), '^2027-01 2027-01$');

-- ---------- (B) juftlar ----------
-- audit 2026-12-17 (R6-5): Kt qatori — avval boshqa hisobvaraqdagi, o'sha statiya / tahlilli (bl3: 4210 [E] avval 6710 [E] bilan), keyin tartibda
select zz.chk('B1 juftlar: 1:1, 1 Dt — 2 Kt, 2 Dt — 2 Kt (o''sha tahlilli qator birinchi), qizil storno; fevral kirmaydi',
  zz.pairs(zz.ex('2027-01')),
  '^4210/5110/1500000;4010/9390/700000;4010/6310/300000;2010/5110/300000;4210/6710/100000;4210/5110/100000;6310/9390/50000;6310/9390/-50000;2010/5110/1$');
select zz.chk('B2 subkonto va statiya: Dt / Kt tahlili, statiya har tomon qatoridan',
  (select (r -> 'dAn')::text || ' ' || coalesce(r ->> 'dArt', '-') || ' ' || (r -> 'kAn')::text || ' ' || coalesce(r ->> 'kArt', '-')
     from jsonb_array_elements(zz.ex('2027-01') -> 'postings') r where r ->> 'k' = '6310') || ' | '
  || (select (r -> 'dAn')::text || ' ' || (r -> 'kAn')::text || ' ' || coalesce(r ->> 'kArt', '-') || ' ' || (r ->> 'n')
        from jsonb_array_elements(zz.ex('2027-01') -> 'postings') r where r ->> 'k' = '6710'),
  '^\{"S": "st1"\} - \{"S": "st2"\} - \| \{"E": "teachers:t1"\} \{"E": "teachers:t1"\} - 2$');
select zz.chk('B3 yozuvlar ro''yxati: 6 ta, turlari; storno asl yozuvga bog''langan',
  (select count(*)::text || ' ' || string_agg(v ->> 'kind', ',' order by (v ->> 'no')::int)
     from jsonb_each(zz.ex('2027-01') -> 'entries') e(k, v)) || ' | '
  || (select count(*) from jsonb_each(zz.ex('2027-01') -> 'entries') e(k, v) where v ->> 'reversalOf' is not null),
  '^6 auto,auto,auto,manual,storno,auto \| 1$');
select zz.chk('B4 FD-28: buxgalterga avtomatik yozuv asosi ismsiz, names yo''q; Direktorga asl asos va ismlar',
  (select string_agg(distinct v ->> 'basis', ',') from jsonb_each(zz.ex('2027-01') -> 'entries') e(k, v) where v ->> 'kind' = 'auto' and v ->> 'sourceId' = 'bl1')
  || ' ' || (zz.ex('2027-01') ->> 'masked') || ' ' || coalesce(zz.ex('2027-01') ->> 'names', 'null') || ' | '
  || (select string_agg(distinct v ->> 'basis', ',') from jsonb_each(zz.ex('2027-01', 'U_DIR') -> 'entries') e(k, v) where v ->> 'sourceId' = 'bl1')
  || ' ' || (zz.ex('2027-01', 'U_DIR') ->> 'masked') || ' ' || (zz.ex('2027-01', 'U_DIR') #>> '{names,S,st2}') || ' ' || (zz.ex('2027-01', 'U_DIR') #>> '{names,E,teachers:t1}'),
  '^Bank ko''chirmasi qatori \(bl1\) \[ismsiz\] true null \| Sinov avtomatik yozuvi false Sinov Bola Ikki Sinov Ustoz Bir$');
select zz.chk('B5 fevral: faqat fevral yozuvi',
  zz.pairs(zz.ex('2027-02')), '^2010/5110/7$');

-- ---------- (C) qabul mezoni: OSV ga qayta yig'iladi ----------
select zz.chk('C1 server tekshiruvi: mos, 9 juft, aylantirish yo''q, farq yo''q; jami summa',
  (select (c ->> 'ok') || ' ' || (c ->> 'pairs') || ' ' || (c ->> 'normalized') || ' ' || (c ->> 'accounts') || ' ' || jsonb_array_length(c -> 'diffs') || ' ' || trim_scale((c ->> 'amount')::numeric)
     from (select zz.ex('2027-01') -> 'check' c) x),
  '^true 9 0 7 0 3000001$');
select zz.chk('C2 sinovning o''z hisobi: har hisobvaraq Dt / Kt juftlar yig''indisi = OSV aylanmasi; OSV balansi teng',
  (with x as (select zz.ex('2027-01') j),
        ps as (select acc, sum(dt) dt, sum(kt) kt from (
                 select r ->> 'd' acc, (r ->> 'amount')::numeric dt, 0::numeric kt from x, jsonb_array_elements(j -> 'postings') r
                 union all select r ->> 'k', 0, (r ->> 'amount')::numeric from x, jsonb_array_elements(j -> 'postings') r) z group by acc),
        os as (select r ->> 'account' acc, (r ->> 'tDt')::numeric dt, (r ->> 'tKt')::numeric kt from x, jsonb_array_elements(j #> '{osv,rows}') r)
   select count(*) filter (where coalesce(ps.dt, 0) = coalesce(os.dt, 0) and coalesce(ps.kt, 0) = coalesce(os.kt, 0))::text || '/' || count(*)
          || ' ' || string_agg(coalesce(ps.acc, os.acc) || '=' || trim_scale(coalesce(ps.dt, 0)) || ':' || trim_scale(coalesce(ps.kt, 0)), ',' order by coalesce(ps.acc, os.acc))
     from ps full join os on os.acc = ps.acc) || ' ' || (zz.ex('2027-01') #>> '{osv,balanced}'),
  '^7/7 2010=300001:0,4010=1000000:0,4210=1700000:0,5110=0:1900001,6310=0:300000,6710=0:100000,9390=0:700000 true$');

-- ---------- (D) aralash ishora va bo'sh oy ----------
select null from zz.raw($$insert into public.gl_periods (id) values ('2027-03') on conflict do nothing returning 1$$);
select null from zz.raw($$with e as (insert into public.gl_entries (id, year, no, day, period, kind, basis, amount)
                                     values ('mix1', 2027, 9001, '2027-03-10', '2027-03', 'manual', 'Sinov aralash yozuv', 70) returning id)
                          insert into public.gl_lines (id, "entryId", "lineNo", account, debit, credit, analytics) values
                            ('mix1-1', 'mix1', 1, '4210', 100, 0, '{"E":"teachers:t1"}'), ('mix1-2', 'mix1', 2, '2010', -30, 0, '{}'),
                            ('mix1-3', 'mix1', 3, '6710', 0, 70, '{"E":"teachers:t1"}') returning 1$$);
select zz.chk('D1 aralash ishorali yozuv: aylantiriladi (belgi *), check — mos emas (2010), sanoq 2',
  zz.pairs(zz.ex('2027-03')) || ' | ' || (select (c ->> 'ok') || ' ' || (c ->> 'normalized') || ' ' || (c #>> '{diffs,0,account}') || ' ' || jsonb_array_length(c -> 'diffs')
                                            from (select zz.ex('2027-03') -> 'check' c) x),
  '^4210/6710/70\*;4210/2010/30\* \| false 2 2010 1$');
select zz.chk('D2 bo''sh oy: juft yo''q, check mos',
  zz.pairs(zz.ex('2027-05')) || ' ' || (zz.ex('2027-05') #>> '{check,ok}') || ' ' || (zz.ex('2027-05') #>> '{check,pairs}'), '^- true 0$');

-- ---------- (E) audit 2026-12-15: boshlang'ich qoldiq (A8-F6) va balansdan tashqari qator (A8-F5) ----------
select null from (values
  (app.fin_gl_insert('opening', '2027-01-01', 'Sinov boshlang''ich qoldiq', '[{"account":"0130","debit":5000000},{"account":"8330","credit":5000000}]'::jsonb, null, null, 'U_ACC') ->> 'id'),
  (app.fin_gl_insert('opening', '2027-01-01', 'Sinov boshlang''ich qoldiq (balansdan tashqari)', '[{"account":"001","debit":2000000}]'::jsonb, null, null, 'U_ACC') ->> 'id')
) v(x);
select zz.chk('E1 boshlang''ich qoldiq yozuvlari provodka emas (E6 OSV «Boshi» ustunida, 1C da «Ввод начальных остатков»): yanvar juftlari o''sha, check mos',
  zz.pairs(zz.ex('2027-01')) || ' | ' || (select (c ->> 'ok') || ' ' || (c ->> 'pairs') || ' ' || jsonb_array_length(c -> 'diffs') from (select zz.ex('2027-01') -> 'check' c) x)
  || ' | ' || (select string_agg((r ->> 'account') || '=' || trim_scale((r ->> 'oDt')::numeric) || '/' || trim_scale((r ->> 'tDt')::numeric), ',' order by r ->> 'account')
                 from jsonb_array_elements(zz.ex('2027-01') #> '{osv,rows}') r where r ->> 'account' in ('0130', '001')),
  '^4210/5110/1500000;4010/9390/700000;4010/6310/300000;2010/5110/300000;4210/6710/100000;4210/5110/100000;6310/9390/50000;6310/9390/-50000;2010/5110/1 \| true 9 0 \| 001=2000000/0,0130=5000000/0$');
select zz.clock('2027-04-10 10:00+05');
select null from (values (app.fin_gl_insert('manual', '2027-04-05', 'Sinov PR-18',
  '[{"account":"007","debit":150000,"analytics":{"S":"st2"}},{"account":"9430","debit":150000,"articleId":"EX-45","analytics":{"S":"st2"}},{"account":"4010","credit":150000,"analytics":{"S":"st2"}}]'::jsonb,
  null, null, 'U_ACC') ->> 'id')) v(x);
select zz.chk('E2 balansdan tashqari 007 qatori (PR-18) juftlashmaydi: 9430/4010 to''liq, 007 — bir tomonlama (Kt bo''sh); aylantirish yo''q, check mos, OSV balansi teng',
  zz.pairs(zz.ex('2027-04')) || ' | ' || (select (c ->> 'ok') || ' ' || (c ->> 'pairs') || ' ' || (c ->> 'normalized') || ' ' || jsonb_array_length(c -> 'diffs') from (select zz.ex('2027-04') -> 'check' c) x)
  || ' | ' || (zz.ex('2027-04') #>> '{osv,balanced}')
  || ' | ' || (select (r -> 'dAn')::text || ' ' || coalesce(r ->> 'kAn', 'null') || ' ' || coalesce(r ->> 'k', 'null') from jsonb_array_elements(zz.ex('2027-04') -> 'postings') r where r ->> 'd' = '007'),
  '^9430/4010/150000;007//150000 \| true 2 0 0 \| true \| \{"S": "st2"\} null null$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
