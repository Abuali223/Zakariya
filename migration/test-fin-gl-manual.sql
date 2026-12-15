-- =====================================================================
-- test-fin-gl-manual.sql — moliya ish rejasi 4-bosqichi, F4.8 (fin-gl-manual.sql) sinovi: qo'lda jurnal, storno, qayta tasnif, shablonlar.
--   (A) huquq va holat; (B) tekshiruvlar: sabab majburiy, so'rov kaliti, pul / 9910 / 0000 taqiqlangan, tahlil obyektlari, shablon
--   hisobvaraqlari, F4.1 qoidalari; (C) yozuv, ikki marta bosish, 007 bilan, erkin yozuv; (D) storno: faqat qo'lda yozuv, ochiq kunda
--   qizil storno, yopilgan kunda bugungi teskari yozuv; (E) qayta tasnif: 4210 xodimsiz tilimni bo'lish, statiya almashtirish, kredit
--   qoldiqli tilim, qoldiqdan oshmaydi; (F) SK 483 (PR-63) zanjiri 6410 → 8840 (Dt 8840 → 8530 — maqsadli reyestr, F4.11); (G) holat, qulflangan oy;
--   (H) pul hisobvaraqlari — faqat Direktor istisnosi, obyekt majburiy (audit 2026-12-15, GL-5).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-manual.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-manual.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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


-- qo'lda yozuv RPC: natija matni (xato — ERR …)
create or replace function zz.mp(p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_manual_post(%L)::text', p)) $$;
create or replace function zz.mr(p_id text, p_reason text default 'Sinov: xato yozuv bekor qilinadi', p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_manual_reverse(%L)::text', jsonb_build_object('id', p_id, 'reason', p_reason))) $$;
create or replace function zz.rc(p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_reclass(%L)::text', p)) $$;
create or replace function zz.ms(p_uid text default 'U_ACC', p_m text default '2027-01') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_manual_state(%L)::text', jsonb_build_object('month', p_m)))) $$;
-- natijadan yozuv id
create or replace function zz.id(p text) returns text language sql as $$ select zz.js(p) ->> 'id' $$;
-- tizim (avtomatik) yozuvi
create or replace function zz.auto(p_day date, p_lines text, p_src text) returns text language sql as $$
  select app.fin_gl_insert('auto', p_day, 'Sinov avtomatik yozuvi', p_lines::jsonb, jsonb_build_object('type', 'bank_line', 'id', p_src, 'kind', 'post'), null, null) ->> 'id' $$;
-- qisqa so'rov: kun, sabab, kalit, shablon, qatorlar
create or replace function zz.p(p_day text, p_req text, p_tpl text, p_lines text, p_reason text default 'Sinov: buxgalter ma''lumotnomasi asosida') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('day', p_day, 'reason', p_reason, 'reqId', p_req, 'template', p_tpl, 'lines', p_lines::jsonb)) $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.teachers (id, "teacherId", name) values ('t1', 'T001', 'Sinov Ustoz Bir'), ('t2', 'T002', 'Sinov Ustoz Ikki');
insert into public.students (id, name) values ('st1', 'Sinov Bola Bir'), ('st2', 'Sinov Bola Ikki');
insert into public.fin_counterparties (id, kind, name) values ('c1', 'org', 'Sinov MChJ');
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');

-- ---------- (A) huquq va holat ----------
select zz.chk('A1 kassir ko''ra olmaydi; Moliya menejeri ko''radi, lekin yozolmaydi',
  zz.as('U_KAS', 'select public.fin_gl_manual_state()::text') || ' | ' || (zz.ms('U_FM') ->> 'canPost') || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqFM000001', null, '[{"account":"6310","debit":1,"analytics":{"S":"st1"}},{"account":"9390","credit":1,"articleId":"IN-06"}]'), 'U_FM'),
  '^ERR 42501 \[fin:gl_rights\].* \| false \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('A2 buxgalter holati: 20 shablon (pr63c — F4.11 da reyestrga o''tdi), pul hisobvarag''i taqiqlangan, ismsiz',
  (select jsonb_array_length(s -> 'templates') || ' ' || (s ->> 'canPost') || ' '
          || (select string_agg(a ->> 'code' || '=' || (a ->> 'allowed'), ',' order by a ->> 'code') from jsonb_array_elements(s -> 'accounts') a
               where a ->> 'code' in ('5010', '5110', '5710', '5910', '6310', '9910'))
          || ' ' || (s ->> 'masked') || ' ' || coalesce((s -> 'people' -> 0 ->> 'name'), 'null') from zz.ms() s),
  '^20 true 5010=false,5110=false,5710=false,5910=true,6310=true,9910=false true null$');

-- ---------- (B) tekshiruvlar ----------
select zz.chk('B1 sabab majburiy (10+), so''rov kaliti, noma''lum maydon',
  zz.mp(zz.p('2027-01-15', 'reqB1000001', null, '[]', 'qisqa')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'bad key!', null, '[]')) || ' | '
  || zz.mp('{"reason":"Sinov: buxgalter ma''lumotnomasi","reqId":"reqB1000002","lines":[],"kind":"auto"}'),
  '^ERR 22023 \[fin:gl_man_reason\].* \| ERR 22023 \[fin:gl_man_req\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('B2 pul hisobvarag''i, 9910 va 0000 — qo''lda emas',
  zz.mp(zz.p('2027-01-15', 'reqB2000001', null, '[{"account":"4230","debit":5,"analytics":{"E":"teachers:t1"}},{"account":"5010","credit":5,"articleId":"OP-08","analytics":{"K":"main"}}]')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqB2000002', null, '[{"account":"9910","debit":5},{"account":"8710","credit":5}]')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqB2000003', null, '[{"account":"0000","debit":5},{"account":"8710","credit":5}]')),
  '^ERR 22023 \[fin:gl_man_account\] 2-qator: 5010.* \| ERR 22023 \[fin:gl_man_account\] 1-qator: 9910.* \| ERR 22023 \[fin:gl_man_account\] 1-qator: 0000');
select zz.chk('B3 tahlil obyektlari: o''quvchi, xodim kartasi, kontragent mavjud bo''lishi shart',
  zz.mp(zz.p('2027-01-15', 'reqB3000001', null, '[{"account":"6310","debit":5,"analytics":{"S":"st9"}},{"account":"9390","credit":5,"articleId":"IN-06"}]')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqB3000002', null, '[{"account":"6710","debit":5,"analytics":{"E":"t1"}},{"account":"6720","credit":5,"analytics":{"E":"teachers:t1"}}]')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqB3000003', null, '[{"account":"2010","debit":5,"articleId":"EX-10"},{"account":"6910","credit":5,"analytics":{"C":"c9"}}]')),
  '^ERR 22023 \[fin:gl_man_ref\] 1-qator: o''quvchi.* \| ERR 22023 \[fin:gl_man_ref\] 1-qator: xodim.* \| ERR 22023 \[fin:gl_man_ref\] 2-qator: kontragent');
select zz.chk('B4 shablon: hisobvaraq shablonda yo''q, noma''lum shablon',
  zz.mp(zz.p('2027-01-15', 'reqB4000001', 'pr17', '[{"account":"6310","debit":5,"analytics":{"S":"st1"}},{"account":"9430","credit":5,"articleId":"EX-49"}]')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqB4000002', 'pr99', '[{"account":"6310","debit":5},{"account":"9390","credit":5,"articleId":"IN-06"}]')),
  '^ERR 22023 \[fin:gl_man_template\] 2-qator: 9430 .*PR-17.* kredit .* \| ERR 22023 \[fin:gl_man_template\]');
select zz.chk('B5 F4.1 qoidalari ham: kelajak, glStart dan oldin, statiyasiz 2010, balanssiz',
  zz.mp(zz.p('2027-01-21', 'reqB5000001', null, '[{"account":"6710","debit":5},{"account":"6720","credit":5}]')) || ' | '
  || zz.mp(zz.p('2026-12-31', 'reqB5000002', null, '[{"account":"6710","debit":5},{"account":"6720","credit":5}]')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqB5000003', null, '[{"account":"2010","debit":5},{"account":"6910","credit":5}]')) || ' | '
  || zz.mp(zz.p('2027-01-15', 'reqB5000004', null, '[{"account":"6710","debit":5},{"account":"6720","credit":4}]')),
  '^ERR 22023 \[fin:gl_future\].* \| ERR 22023 \[fin:gl_before_start\].* \| ERR 22023 \[fin:gl_article\].* \| ERR 23514 \[fin:gl_unbalanced\]');
select zz.chk('B6 xatolardan keyin bosh kitob bo''sh', (select count(*)::text from public.gl_entries), '^0$');

-- ---------- (C) yozuv ----------
select zz.chk('C1 PR-17: muddati o''tgan avans daromadga — qo''lda yozuv',
  zz.ent(zz.id(zz.mp(zz.p('2027-01-15', 'reqC1000001', 'pr17', '[{"account":"6310","debit":200000,"analytics":{"S":"st1"}},{"account":"9390","credit":200000,"articleId":"IN-06"}]')))),
  '^manual 2027-01-15 \| 6310D200000\{S=st1\};9390K200000:IN-06$');
select zz.chk('C1b asos «PR-17 · sabab», kiritgan, manba kaliti',
  (select e.basis || ' | ' || e."createdByName" || ' | ' || e."sourceType" || '/' || e."sourceKind" from public.gl_entries e where e.id = zz.src('gl_manual', 'reqC1000001', 'pr17')),
  '^PR-17 · Sinov: buxgalter ma''lumotnomasi asosida \| .*Buxgalter.* \| gl_manual/pr17$');
select zz.chk('C2 ikki marta bosish (o''sha reqId) — yangi yozuv yo''q',
  (zz.js(zz.mp(zz.p('2027-01-15', 'reqC1000001', 'pr17', '[{"account":"6310","debit":200000,"analytics":{"S":"st1"}},{"account":"9390","credit":200000,"articleId":"IN-06"}]'))) ->> 'duplicate')
  || ' ' || (select count(*) from public.gl_entries), '^true 1$');
select zz.chk('C3 PR-18 balansdan tashqari 007 bilan (Direktor ham yoza oladi)',
  zz.ent(zz.id(zz.mp(zz.p('2027-01-16', 'reqC3000001', 'pr18', '[{"account":"9430","debit":150000,"articleId":"EX-45","analytics":{"S":"st2"}},{"account":"4010","credit":150000,"analytics":{"S":"st2","M":"2027-01"}},{"account":"007","debit":150000,"analytics":{"S":"st2"}}]'), 'U_DIR'))),
  '^manual 2027-01-16 \| 9430D150000:EX-45\{S=st2\};4010K150000\{M=2027-01,S=st2\};007D150000\{S=st2\}$');
select null from zz.mp(zz.p('2027-01-12', 'reqC4000001', null, '[{"account":"6710","debit":30000,"analytics":{"E":"teachers:t1"}},{"account":"6720","credit":30000,"analytics":{"E":"teachers:t1"}}]'));
select zz.chk('C4 shablonsiz erkin yozuv (manba turi free, asos — sabab)',
  (select e."sourceKind" || ' ' || e.basis from public.gl_entries e where e.id = zz.src('gl_manual', 'reqC4000001', 'free')),
  '^free Sinov: buxgalter ma''lumotnomasi asosida$');

-- ---------- (D) storno ----------
select zz.chk('D1 qo''lda yozuv storno — ochiq oy va kun: o''sha kunga qizil storno, qoldiq 0',
  (select zz.ent(zz.id(r)) || ' | ' || (zz.js(r) ->> 'kind') || ' | ' || zz.bal('2027-01-31', '^(6310|9390)$')
     from (select zz.mr(zz.src('gl_manual', 'reqC1000001', 'pr17')) r) x),
  '^storno 2027-01-15 \| 6310D-200000\{S=st1\};9390K-200000:IN-06 \| storno \| -$');
select zz.chk('D2 qayta storno, stornoning stornosi, avtomatik yozuv, qisqa sabab, kassir — rad',
  zz.mr(zz.src('gl_manual', 'reqC1000001', 'pr17')) || ' | '
  || zz.mr((select id from public.gl_entries where kind = 'storno' limit 1)) || ' | '
  || zz.mr(zz.auto('2027-01-17', '[{"account":"4210","debit":1500000},{"account":"5110","credit":1500000,"articleId":"OP-08","analytics":{"B":"b1"}}]', 'bl1')) || ' | '
  || zz.mr(zz.src('gl_manual', 'reqC3000001', 'pr18'), 'qisqa') || ' | '
  || zz.mr(zz.src('gl_manual', 'reqC3000001', 'pr18'), 'Sinov: kassir urinib ko''radi', 'U_KAS'),
  '^ERR 22023 \[fin:gl_reversed\].* \| ERR 22023 \[fin:gl_man_not_manual\] Storno.* \| ERR 22023 \[fin:gl_man_not_manual\] Avtomatik.* \| ERR 22023 \[fin:gl_man_reason\].* \| ERR 42501 \[fin:gl_rights\]');
select null from zz.raw($$update public.fin_org set "lockedThrough" = '2027-01-16' where id = 'main' returning 1$$);
select zz.chk('D3 yopilgan kun: yozuv rad; yopilgan kundagi qo''lda yozuv — bugungi teskari yozuv',
  zz.mp(zz.p('2027-01-14', 'reqD3000001', null, '[{"account":"6710","debit":5,"analytics":{"E":"teachers:t1"}},{"account":"6720","credit":5,"analytics":{"E":"teachers:t1"}}]')) || ' | '
  || (select zz.ent(zz.id(r)) || ' ' || (zz.js(r) ->> 'kind') from (select zz.mr(zz.src('gl_manual', 'reqC4000001', 'free')) r) x),
  '^ERR 42501 \[fin:gl_locked\].* \| reverse 2027-01-20 \| 6710K30000\{E=teachers:t1\};6720D30000\{E=teachers:t1\} reverse$');
select zz.chk('D4 teskari yozuv kiritilgan sana — joriy, asos «Teskari yozuv №…: sabab»',
  (select basis from public.gl_entries where kind = 'reverse'), '^Teskari yozuv №[0-9]+/2027 \(12\.01\.2027\): Sinov: xato yozuv bekor qilinadi$');

-- ---------- (E) qayta tasnif ----------
-- 4210: karta orqali bitta bank qatori bilan berilgan avans (xodim tahlilisiz, D2 dagi bl1, 17-yanvar) → xodimlarga
select zz.chk('E1 4210 xodimsiz tilim xodimlarga bo''linadi; qoldiq 0',
  (select zz.ent(zz.id(r)) || ' | ' || (zz.js(r) ->> 'balance') || '/' || (zz.js(r) ->> 'moved') || '/' || (zz.js(r) ->> 'left')
     from (select zz.rc(jsonb_build_object('day', '2027-01-18', 'reason', 'Sinov: bank qatori bo''yicha avans ro''yxati', 'reqId', 'reqE1000001',
             'from', jsonb_build_object('account', '4210', 'without', jsonb_build_array('E')),
             'to', jsonb_build_array(jsonb_build_object('analytics', jsonb_build_object('E', 'teachers:t1'), 'amount', 1000000),
                                     jsonb_build_object('analytics', jsonb_build_object('E', 'teachers:t2'), 'amount', 500000)))) r) x),
  '^manual 2027-01-18 \| 4210K1500000;4210D1000000\{E=teachers:t1\};4210D500000\{E=teachers:t2\} \| 1500000/1500000/0$');
select zz.chk('E2 takror (o''sha reqId) — avvalgisi; yangi reqId — tilimda qoldiq yo''q',
  (zz.js(zz.rc(jsonb_build_object('day', '2027-01-18', 'reason', 'Sinov: bank qatori bo''yicha avans ro''yxati', 'reqId', 'reqE1000001',
     'from', jsonb_build_object('account', '4210', 'without', jsonb_build_array('E')), 'to', jsonb_build_array(jsonb_build_object('analytics', jsonb_build_object('E', 'teachers:t1'), 'amount', 1))))) ->> 'duplicate')
  || ' | ' || zz.rc(jsonb_build_object('day', '2027-01-18', 'reason', 'Sinov: bank qatori bo''yicha avans ro''yxati', 'reqId', 'reqE2000002',
     'from', jsonb_build_object('account', '4210', 'without', jsonb_build_array('E')), 'to', jsonb_build_array(jsonb_build_object('analytics', jsonb_build_object('E', 'teachers:t1'), 'amount', 1)))),
  '^true \| ERR 22023 \[fin:gl_reclass_zero\]');
select null from zz.auto('2027-01-17', '[{"account":"2010","debit":300000,"articleId":"EX-10"},{"account":"5110","credit":300000,"articleId":"EX-10","analytics":{"B":"b1"}}]', 'bl2');
select null from zz.auto('2027-01-17', '[{"account":"5110","debit":500000,"articleId":"OP-01","analytics":{"B":"b1"}},{"account":"6310","credit":500000,"analytics":{"S":"st2"}}]', 'bl3');
select zz.chk('E3 xarajatni boshqa statiyaga: qoldiqdan ko''p — rad, qismi — Dt yangi / Kt eski',
  zz.rc(jsonb_build_object('day', '2027-01-18', 'reason', 'Sinov: ta''mir hisob-fakturasi ijara deb yozilgan', 'reqId', 'reqE3000001',
     'from', jsonb_build_object('account', '2010', 'articleId', 'EX-10'), 'to', jsonb_build_array(jsonb_build_object('articleId', 'EX-15', 'amount', 400000)))) || ' | '
  || zz.ent(zz.id(zz.rc(jsonb_build_object('day', '2027-01-18', 'reason', 'Sinov: ta''mir hisob-fakturasi ijara deb yozilgan', 'reqId', 'reqE3000002',
     'from', jsonb_build_object('account', '2010', 'articleId', 'EX-10'), 'to', jsonb_build_array(jsonb_build_object('articleId', 'EX-15', 'amount', 100000)))))),
  '^ERR 22023 \[fin:gl_reclass_over\].* \| manual 2027-01-18 \| 2010K100000:EX-10;2010D100000:EX-15$');
select zz.chk('E4 kredit qoldiqli tilim (avans st2 → st1): Dt eski / Kt yangi; qoldiqlar',
  zz.ent(zz.id(zz.rc(jsonb_build_object('day', '2027-01-19', 'reason', 'Sinov: ota-ona arizasi — avans boshqa farzandga', 'reqId', 'reqE4000001',
     'from', jsonb_build_object('account', '6310', 'analytics', jsonb_build_object('S', 'st2')),
     'to', jsonb_build_array(jsonb_build_object('analytics', jsonb_build_object('S', 'st1'), 'amount', 200000)))))),
  '^manual 2027-01-19 \| 6310D200000\{S=st2\};6310K200000\{S=st1\}$');
select zz.chk('E4b tilim qoldiqlari: st2 −300 000, st1 −200 000',
  trim_scale(app.fin_gl_man_slice('6310', null, '{"S":"st2"}', '{}', '2027-01-19')) || ' ' || trim_scale(app.fin_gl_man_slice('6310', null, '{"S":"st1"}', '{}', '2027-01-19')),
  '^-300000 -200000$');
select zz.chk('E5 bir xil tilim, pul hisobvarag''iga, sababsiz — rad; qayta tasnif storno qilinadi',
  zz.rc(jsonb_build_object('day', '2027-01-19', 'reason', 'Sinov: bir xil tilim', 'reqId', 'reqE5000001',
     'from', jsonb_build_object('account', '6310', 'analytics', jsonb_build_object('S', 'st2')), 'to', jsonb_build_array(jsonb_build_object('analytics', jsonb_build_object('S', 'st2'), 'amount', 1)))) || ' | '
  || zz.rc(jsonb_build_object('day', '2027-01-19', 'reason', 'Sinov: pulga o''tkazish urinishi', 'reqId', 'reqE5000002',
     'from', jsonb_build_object('account', '6310', 'analytics', jsonb_build_object('S', 'st2')), 'to', jsonb_build_array(jsonb_build_object('account', '5010', 'amount', 1)))) || ' | '
  || zz.rc(jsonb_build_object('day', '2027-01-19', 'reqId', 'reqE5000003', 'from', jsonb_build_object('account', '6310'), 'to', jsonb_build_array(jsonb_build_object('amount', 1)))) || ' | '
  || (zz.js(zz.mr(zz.src('gl_reclass', 'reqE4000001', 'reclass'))) ->> 'kind'),
  '^ERR 22023 \[fin:gl_reclass_same\].* \| ERR 22023 \[fin:gl_man_account\].* \| ERR 22023 \[fin:gl_man_reason\].* \| storno$');
select zz.chk('E5b stornodan keyin st2 qoldig''i yana −500 000',
  trim_scale(app.fin_gl_man_slice('6310', null, '{"S":"st2"}', '{}', '2027-01-19'))::text, '^-500000$');

-- ---------- (F) SK 483-modda (PR-63) zanjiri ----------
select zz.chk('F1 shartli soliq → 8840; 6410 yopiladi, 8840 = −1 000 000; Dt 8840 qo''lda emas — maqsadli reyestr (F4.11)',
  (select count(*) from (values
     (zz.id(zz.mp(zz.p('2027-01-19', 'reqF1000001', 'pr63a', '[{"account":"9430","debit":1000000,"articleId":"EX-47"},{"account":"6410","credit":1000000,"analytics":{"TX":"Foyda solig''i"}}]')))),
     (zz.id(zz.mp(zz.p('2027-01-19', 'reqF1000002', 'pr63b', '[{"account":"6410","debit":1000000,"analytics":{"TX":"Foyda solig''i"}},{"account":"8840","credit":1000000}]')))),
     (zz.id(zz.mp(zz.p('2027-01-19', 'reqF1000003', 'pr63c', '[{"account":"8840","debit":1000000},{"account":"8530","credit":1000000}]'))))) v(id) where id ~ '^gl_')
  || ' ' || zz.bal('2027-01-31', '^(6410|8840|8530|9430)$') || ' | '
  || zz.mp(zz.p('2027-01-19', 'reqF1000004', null, '[{"account":"8840","debit":1000000},{"account":"8530","credit":1000000}]')),
  '^2 8840=-1000000 9430=1150000 \| ERR 22023 \[fin:gl_8840_register\] 1-qator: 8840 debeti');
select zz.chk('F2 shablon tomoni tekshiriladi: PR-63b da Dt 9430 — rad',
  zz.mp(zz.p('2027-01-19', 'reqF2000001', 'pr63b', '[{"account":"9430","debit":5,"articleId":"EX-47"},{"account":"8840","credit":5}]')),
  '^ERR 22023 \[fin:gl_man_template\] 1-qator: 9430 .* debet');

-- ---------- (G) holat va qulflangan oy ----------
select zz.chk('G1 oy holati: qo''lda yozuvlar (storno belgisi bilan), shablonlar soni, Direktorga ismlar',
  (select jsonb_array_length(s -> 'entries') || ' ' || (s -> 'byTemplate')::text || ' '
          || (select count(*) from jsonb_array_elements(s -> 'entries') x where x -> 'reversedBy' <> 'null'::jsonb) || ' '
          || (select count(*) from jsonb_array_elements(s -> 'entries') x where x ->> 'type' = 'reclass')
     from zz.ms() s) || ' | '
  || (select (d ->> 'masked') || ' ' || (d #>> '{names,S,st2}') || ' ' || (select x ->> 'name' from jsonb_array_elements(d -> 'people') x where x ->> 'e' = 'teachers:t1')
        from zz.ms('U_DIR') d),
  '^8 \{"pr18": 1, "pr63a": 1, "pr63b": 1\} 3 3 \| false Sinov Bola Ikki Sinov Ustoz Bir$');
select zz.clock('2027-02-05 10:00+05');
select null from zz.raw($$update public.gl_periods set status = 'locked', "lockedAt" = now() where id = '2027-01' returning 1$$);
select zz.chk('G2 qulflangan oy: yozuv rad; storno — bugungi teskari yozuv (fevral)',
  zz.mp(zz.p('2027-01-25', 'reqG2000001', null, '[{"account":"6710","debit":5,"analytics":{"E":"teachers:t1"}},{"account":"6720","credit":5,"analytics":{"E":"teachers:t1"}}]')) || ' | '
  || (select zz.ent(zz.id(r)) from (select zz.mr(zz.src('gl_manual', 'reqF1000002', 'pr63b')) r) x),
  '^ERR 42501 \[fin:gl_period_locked\].* \| reverse 2027-02-05 \| 6410K1000000\{TX=Foyda solig''i\};8840D1000000$');
select zz.chk('G3 holat: noto''g''ri oy rad; fevralda qo''lda yozuv yo''q (teskari yozuv — storno turi)',
  zz.as('U_ACC', 'select public.fin_gl_manual_state(''{"month":"2027-13"}'')::text') || ' | ' || jsonb_array_length(zz.ms('U_ACC', '2027-02') -> 'entries'),
  '^ERR 22023 \[fin:gl_man_month\].* \| 0$');

-- ---------- (H) pul hisobvarag'i — faqat Direktor istisnosi (audit 2026-12-15, GL-5) ----------
--   Hujjatdan tashqari pul (kassa qayta ishga tushirish farqi «Д-», keyin boshlangan bank hisobi qoldig'i) boshqa yo'l bilan bosh
--   kitobga kirmaydi — Direktor sabab bilan qo'lda yozadi; obyekt (K / B / CH) majburiy.
select zz.chk('H1 pul hisobvarag''i: buxgalter — rad; Direktor — kassasiz (K) yoki sinov kassasi bilan rad, haqiqiy kassa bilan yoziladi',
  zz.mp(zz.p('2027-02-04', 'reqH1000001', null, '[{"account":"5010","debit":500000,"articleId":"IN-06","analytics":{"K":"main"}},{"account":"9390","credit":500000,"articleId":"IN-06"}]',
             'Sinov: kassa qayta ishga tushirish farqi (Д-dalolatnoma)')) || ' | '
  || zz.mp(zz.p('2027-02-04', 'reqH1000002', null, '[{"account":"5010","debit":500000,"articleId":"IN-06"},{"account":"9390","credit":500000,"articleId":"IN-06"}]',
             'Sinov: kassa qayta ishga tushirish farqi (Д-dalolatnoma)'), 'U_DIR') || ' | '
  || zz.mp(zz.p('2027-02-04', 'reqH1000003', null, '[{"account":"5010","debit":500000,"articleId":"IN-06","analytics":{"K":"sinov"}},{"account":"9390","credit":500000,"articleId":"IN-06"}]',
             'Sinov: kassa qayta ishga tushirish farqi (Д-dalolatnoma)'), 'U_DIR') || ' | '
  || zz.ent(zz.id(zz.mp(zz.p('2027-02-04', 'reqH1000004', null, '[{"account":"5010","debit":500000,"articleId":"IN-06","analytics":{"K":"main"}},{"account":"9390","credit":500000,"articleId":"IN-06"}]',
             'Sinov: kassa qayta ishga tushirish farqi (Д-dalolatnoma)'), 'U_DIR'))),
  '^ERR 22023 \[fin:gl_man_account\] 1-qator: 5010.* \| ERR 22023 \[fin:gl_man_ref\] 1-qator: 5010 — kassani.* \| ERR 22023 \[fin:gl_man_ref\] 1-qator: 5010 — kassani.* \| manual 2027-02-04 \| 5010D500000:IN-06\{K=main\};9390K500000:IN-06$');
select zz.chk('H2 asosda «Direktor, pul hisobvarag''i» belgisi; storno — buxgalter rad, Direktor qiladi; Direktor holatida 5010 ruxsat, 9910 — yo''q',
  (select e.basis from public.gl_entries e where e.id = zz.src('gl_manual', 'reqH1000004', 'free')) || ' | '
  || zz.mr(zz.src('gl_manual', 'reqH1000004', 'free')) || ' | '
  || (zz.js(zz.mr(zz.src('gl_manual', 'reqH1000004', 'free'), 'Sinov: Direktor xato yozuvni bekor qiladi', 'U_DIR')) ->> 'kind') || ' | '
  || (select string_agg(a ->> 'code' || '=' || (a ->> 'allowed'), ',' order by a ->> 'code') from jsonb_array_elements(zz.ms('U_DIR', '2027-02') -> 'accounts') a
       where a ->> 'code' in ('5010', '5710', '9910')),
  '^Direktor, pul hisobvarag''i · Sinov: kassa qayta ishga tushirish farqi \(Д-dalolatnoma\) \| ERR 42501 \[fin:gl_man_account\].* \| storno \| 5010=true,5710=true,9910=false$');
-- orderisiz naqd xarajat kabi kassasiz 5010 qatori → Direktor qayta tasnifi bilan kassaga (K)
select null from zz.auto('2027-02-03', '[{"account":"9420","debit":15000,"articleId":"EX-32"},{"account":"5010","credit":15000,"articleId":"EX-32"}]', 'blH3');
select zz.chk('H3 qayta tasnif: kassasiz 5010 tilimi Direktor bilan kassaga (K = main); buxgalter — rad',
  zz.rc(jsonb_build_object('day', '2027-02-04', 'reason', 'Sinov: orderisiz naqd xarajat asosiy kassadan', 'reqId', 'reqH3000001',
     'from', jsonb_build_object('account', '5010', 'articleId', 'EX-32', 'without', jsonb_build_array('K')),
     'to', jsonb_build_array(jsonb_build_object('analytics', jsonb_build_object('K', 'main'), 'articleId', 'EX-32', 'amount', 15000)))) || ' | '
  || zz.ent(zz.id(zz.rc(jsonb_build_object('day', '2027-02-04', 'reason', 'Sinov: orderisiz naqd xarajat asosiy kassadan', 'reqId', 'reqH3000002',
     'from', jsonb_build_object('account', '5010', 'articleId', 'EX-32', 'without', jsonb_build_array('K')),
     'to', jsonb_build_array(jsonb_build_object('analytics', jsonb_build_object('K', 'main'), 'articleId', 'EX-32', 'amount', 15000))), 'U_DIR'))),
  '^ERR 22023 \[fin:gl_man_account\].* \| manual 2027-02-04 \| 5010D15000:EX-32;5010K15000:EX-32\{K=main\}$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
