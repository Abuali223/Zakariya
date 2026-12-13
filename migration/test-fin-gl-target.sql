-- =====================================================================
-- test-fin-gl-target.sql — moliya ish rejasi 4-bosqichi, F4.11 (fin-gl-target.sql) sinovi: maqsadli foydalanish reyestri (MC-12, 8840).
--   (A) huquq va bo'sh holat; (B) tekshiruvlar: summa, maqsad, kalit, sana, 8840 qoldig'i; (C) yozuv: Dt 8840 Kt 8530, ikki marta
--   bosish, qoldiqdan oshmaydi, oy holati; (D) qo'lda jurnal / qayta tasnif / storno 8840 reyestrni chetlab o'tmaydi; (E) bekor qilish
--   ochiq oyda — storno; (F) MC-12: mos — tasdiqlanadi, reyestrdan tashqari 8840 debeti — to'siq, tasdiq rad, qulf sababi «target»;
--   (G) jadval faqat RPC orqali; (H) qulflangan oyda bekor qilish — bugungi teskari yozuv, o'tgan oy mosligi o'zgarmaydi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-target.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-gl-target.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
-- reyestr RPC
create or replace function zz.tp(p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_target_post(%L)::text', p)) $$;
create or replace function zz.tv(p_id text, p_reason text default 'Sinov: noto''g''ri kiritilgan', p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_gl_target_void(%L)::text', jsonb_build_object('id', p_id, 'reason', p_reason))) $$;
create or replace function zz.ts(p_m text default '2027-01', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_gl_target_state(%L)::text', jsonb_build_object('month', p_m)))) $$;
create or replace function zz.tq(p_day text, p_amt numeric, p_req text, p_pur text default 'Sinov: o''quv xonasi jihozlari', p_doc text default '') returns jsonb language sql as $$
  select jsonb_build_object('day', p_day, 'amount', p_amt, 'reqId', p_req, 'purpose', p_pur, 'docRef', p_doc) $$;
-- moslik qisqachasi: ok sabablar qoldiq hisoblangan ishlatilgan/bosh kitob begona
create or replace function zz.ck(p jsonb) returns text language sql as $$
  select (p ->> 'ok') || ' ' || coalesce((select string_agg(x, ',') from jsonb_array_elements_text(p -> 'reasons') x), '-') || ' '
         || trim_scale((p ->> 'balance')::numeric) || ' ' || trim_scale((p ->> 'accrued')::numeric) || ' '
         || trim_scale((p ->> 'used')::numeric) || '/' || trim_scale((p ->> 'usedGl')::numeric) || ' ' || (p ->> 'foreign') $$;
create or replace function zz.mc12(p_m text default '2027-01') returns jsonb language sql as $$
  select s from jsonb_array_elements(zz.st(p_m) -> 'steps') s where s ->> 'code' = 'MC-12' $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');

-- ---------- (A) huquq va bo'sh holat ----------
select zz.chk('A1 kassir ko''rmaydi; Moliya menejeri ko''radi, lekin yozolmaydi',
  zz.as('U_KAS', 'select public.fin_gl_target_state()::text') || ' | ' || (zz.ts('2027-01', 'U_FM') ->> 'canPost') || ' | '
  || zz.tp(zz.tq('2027-01-20', 100, 'reqTA000001'), 'U_FM'),
  '^ERR 42501 \[fin:gl_rights\].* \| false \| ERR 42501 \[fin:gl_rights\]');
select zz.chk('A2 bo''sh holat: mos, qoldiq 0, yozuv yo''q; buxgalter yoza oladi',
  (select zz.ck(s -> 'check') || ' | ' || jsonb_array_length(s -> 'rows') || ' ' || (s ->> 'canPost') || ' ' || (s ->> 'month') from zz.ts() s),
  '^true - 0 0 0/0 0 \| 0 true 2027-01$');

-- ---------- (B) tekshiruvlar ----------
select zz.chk('B1 summa, maqsad, kalit, noma''lum maydon',
  zz.tp(zz.tq('2027-01-20', 0, 'reqTB000001')) || ' | ' || zz.tp(zz.tq('2027-01-20', 1.234, 'reqTB000001')) || ' | '
  || zz.tp(zz.tq('2027-01-20', 100, 'reqTB000001', 'abc')) || ' | ' || zz.tp(zz.tq('2027-01-20', 100, 'x')) || ' | '
  || zz.tp(zz.tq('2027-01-20', 100, 'reqTB000001') || '{"extra":1}'),
  '^ERR 22023 \[fin:gl_amount\].* \| ERR 22023 \[fin:gl_amount\].* \| ERR 22023 \[fin:gl_target_purpose\].* \| ERR 22023 \[fin:gl_man_req\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('B2 sana: kelajak va boshlanishdan oldin rad; 8840 da qoldiq yo''q — rad',
  zz.tp(zz.tq('2027-01-25', 100, 'reqTB000002')) || ' | ' || zz.tp(zz.tq('2026-12-30', 100, 'reqTB000002')) || ' | '
  || zz.tp(zz.tq('2027-01-20', 100, 'reqTB000002')),
  '^ERR 22023 \[fin:gl_day\].* \| ERR 22023 \[fin:gl_day\].* \| ERR 22023 \[fin:gl_target_balance\]');

-- ---------- (C) yozuv ----------
select null from (values
  (zz.mp(zz.p('2027-01-19', 'reqTF000001', 'pr63a', '[{"account":"9430","debit":1000000,"articleId":"EX-47"},{"account":"6410","credit":1000000,"analytics":{"TX":"Foyda solig''i"}}]'))),
  (zz.mp(zz.p('2027-01-19', 'reqTF000002', 'pr63b', '[{"account":"6410","debit":1000000,"analytics":{"TX":"Foyda solig''i"}},{"account":"8840","credit":1000000}]')))) v(x);
select zz.tp(zz.tq('2027-01-20', 300000, 'reqTC000001', 'Sinov: o''quv xonasi jihozlari', 'Sinov-001')) as c1r \gset
select zz.chk('C1 yozildi: Dt 8840 Kt 8530 (manba target_use), reyestr qatori',
  (select (r ->> 'id') || ' ' || (r ->> 'duplicate') || ' | ' || zz.ent(r ->> 'entryId') || ' | '
          || (select e."sourceType" || '/' || e."sourceId" || '/' || e."sourceKind" || ' ' || e.basis from public.gl_entries e where e.id = r ->> 'entryId')
     from (select zz.js(:'c1r') r) x),
  '^tu_reqTC000001 false \| auto 2027-01-20 \| 8840D300000;8530K300000 \| target_use/tu_reqTC000001/post PR-63 · Maqsadli foydalanish: Sinov: o''quv xonasi jihozlari \(Sinov-001\)$');
select zz.chk('C2 ikki marta bosish — avvalgisi qaytadi, ikkinchi yozuv yo''q',
  (zz.js(zz.tp(zz.tq('2027-01-20', 999, 'reqTC000001'))) ->> 'duplicate') || ' '
  || (select count(*) from public.gl_entries e where e."sourceType" = 'target_use') || ' ' || (select count(*) from public.gl_target_uses),
  '^true 1 1$');
select zz.chk('C3 qoldiqdan oshmaydi (700 000 qolgan); hisoblanishdan oldingi sanaga ham yo''q',
  zz.tp(zz.tq('2027-01-20', 700000.01, 'reqTC000002')) || ' | ' || zz.tp(zz.tq('2027-01-18', 100, 'reqTC000002')),
  '^ERR 22023 \[fin:gl_target_balance\] 8840 qoldig''i yetmaydi: 700000 .* \| ERR 22023 \[fin:gl_target_balance\] .*: 0 ');
select zz.chk('C4 oy holati: mos, qoldiq 700 000, hisoblangan 1 000 000, ishlatilgan 300 000; hisoblanish yozuvi ro''yxatda',
  (select zz.ck(s -> 'check') || ' | ' || jsonb_array_length(s -> 'rows') || ' ' || (s -> 'rows' -> 0 ->> 'status') || ' ' || (s -> 'rows' -> 0 ->> 'docRef')
          || ' ' || (s -> 'rows' -> 0 ->> 'byName') || ' ' || (s -> 'rows' -> 0 ->> 'canVoid') || ' | '
          || jsonb_array_length(s -> 'accruals') || ' ' || trim_scale((s -> 'accruals' -> 0 ->> 'amount')::numeric) || ' ' || trim_scale((s ->> 'balanceNow')::numeric)
     from zz.ts() s),
  '^true - 700000 1000000 300000/300000 0 \| 1 posted Sinov-001 Sinov Buxgalter true \| 1 1000000 700000$');

-- ---------- (D) chetlab o'tib bo'lmaydi ----------
select zz.chk('D1 qo''lda jurnal Dt 8840 rad; pr63c shabloni yo''q; qayta tasnif 8840 dan / ga rad',
  zz.mp(zz.p('2027-01-20', 'reqTD000001', null, '[{"account":"8840","debit":5},{"account":"8530","credit":5}]')) || ' | '
  || zz.mp(zz.p('2027-01-20', 'reqTD000002', 'pr63c', '[{"account":"8840","debit":5},{"account":"8530","credit":5}]')) || ' | '
  || zz.rc(jsonb_build_object('day', '2027-01-20', 'reason', 'Sinov: qayta tasnif urinishi', 'reqId', 'reqTD000003',
                              'from', jsonb_build_object('account', '8840'), 'to', jsonb_build_array(jsonb_build_object('account', '8530', 'amount', 5)))) || ' | '
  || zz.rc(jsonb_build_object('day', '2027-01-20', 'reason', 'Sinov: qayta tasnif urinishi', 'reqId', 'reqTD000004',
                              'from', jsonb_build_object('account', '6410', 'analytics', jsonb_build_object('TX', 'Foyda solig''i')),
                              'to', jsonb_build_array(jsonb_build_object('account', '8840', 'amount', 5)))),
  '^ERR 22023 \[fin:gl_8840_register\].* \| ERR 22023 \[fin:gl_man_template\].* \| ERR 22023 \[fin:gl_8840_register\].* \| ERR 22023 \[fin:gl_8840_register\]');
select zz.chk('D2 hisoblanish (pr63b) storno qilinmaydi — reyestrda ishlatilgan summadan kam qoladi',
  zz.mr(zz.src('gl_manual', 'reqTF000002', 'pr63b')) || ' | ' || zz.bal('2027-01-31', '^8840$'),
  '^ERR 22023 \[fin:gl_target_balance\].* \| 8840=-700000$');

-- ---------- (E) bekor qilish (ochiq oy) ----------
select zz.chk('E1 sabab majburiy; bekor qilish — o''sha kunga storno; ikkinchi marta rad',
  zz.tv('tu_reqTC000001', 'abc') || ' | '
  || (select (r ->> 'kind') || ' ' || (r ->> 'voidDay') || ' ' || zz.ent(r ->> 'entryId') from (select zz.js(zz.tv('tu_reqTC000001')) r) x) || ' | '
  || zz.tv('tu_reqTC000001') || ' | ' || zz.tv('tu_yoq0000001'),
  '^ERR 22023 \[fin:gl_reason\].* \| storno 2027-01-20 storno 2027-01-20 \| 8840D-300000;8530K-300000 \| ERR 22023 \[fin:gl_reversed\].* \| ERR P0002 \[fin:gl_not_found\]');
select zz.chk('E2 holat: qator bekor (sabab bilan), qoldiq yana 1 000 000, mos',
  (select zz.ck(s -> 'check') || ' | ' || (s -> 'rows' -> 0 ->> 'status') || ' ' || (s -> 'rows' -> 0 ->> 'voidReason') || ' ' || (s -> 'rows' -> 0 ->> 'canVoid')
     from zz.ts() s),
  '^true - 1000000 1000000 0/0 0 \| void Sinov: noto''g''ri kiritilgan false$');

-- ---------- (F) MC-12 ----------
select null from (values (zz.tp(zz.tq('2027-01-20', 400000, 'reqTF100001', 'Sinov: kutubxona kitoblari')))) v(x);
select zz.clock('2027-02-03 10:00+05');
select zz.chk('F1 oy tugadi: MC-12 qadami ma''lumotida reyestr mosligi, holat «todo», qulf sababida «target» yo''q',
  (select (m ->> 'status') || ' ' || zz.ck(m -> 'info' -> 'target') || ' ' || trim_scale((m #>> '{info,balance}')::numeric) from zz.mc12() m) || ' | '
  || (zz.rsn() ~ 'target')::text,
  '^todo true - 600000 1000000 400000/400000 0 -600000 \| false$');
select null from (select app.fin_gl_insert('auto', '2027-01-25', 'Sinov: reyestrsiz 8840 debeti', '[{"account":"8840","debit":100},{"account":"8530","credit":100}]',
                                          '{"type":"sinov","id":"tf2","kind":"post"}', null, null)) x;
select zz.chk('F2 reyestrdan tashqari 8840 debeti: MC-12 «to''siq», tasdiq rad, qulf sababi «target», holatda begona yozuv',
  (select (m ->> 'status') || ' ' || zz.ck(m -> 'info' -> 'target') from zz.mc12() m) || ' | ' || zz.conf('mc12') || ' | '
  || (zz.rsn() ~ 'target')::text || ' | '
  || (select trim_scale((s #>> '{check,foreignSum}')::numeric) || ' ' || (s #>> '{check,foreignList,0,basis}') from zz.ts() s),
  '^blocked false foreign 599900 999900 400000/400000 1 \| ERR 22023 \[fin:gl_target_mismatch\].* \| true \| 100 Sinov: reyestrsiz 8840 debeti$');
select null from (select app.fin_gl_reverse(zz.src('sinov', 'tf2'), null, 'Sinov: xato yozuv', null, null)) x;
select zz.chk('F3 begona yozuv storno qilindi — yana mos, MC-12 tasdiqlanadi',
  (select (m ->> 'status') || ' ' || zz.ck(m -> 'info' -> 'target') from zz.mc12() m) || ' | ' || zz.conf('mc12') || ' | ' || (zz.rsn() ~ 'target')::text,
  '^todo true - 600000 1000000 400000/400000 0 \| true \| false$');

-- ---------- (G) jadval faqat RPC orqali ----------
select zz.chk('G1 to''g''ridan-to''g''ri o''zgartirish / o''chirish rad; foydalanuvchi jadvalga yozolmaydi; Moliya menejeri o''qiydi',
  zz.sys($$update public.gl_target_uses set amount = 1 where id = 'tu_reqTF100001' returning 'x'$$) || ' | '
  || zz.sys($$delete from public.gl_target_uses where id = 'tu_reqTF100001' returning 'x'$$) || ' | '
  || zz.as('U_ACC', $$insert into public.gl_target_uses (id, "reqId", day, amount, purpose, "entryId") values ('tu_x0000000', 'x0000000', '2027-01-20', 1, 'Sinov xato', 'gl_x') returning 'x'$$) || ' | '
  || zz.as('U_FM', 'select count(*)::text from public.gl_target_uses') || ' ' || zz.as('U_KAS', 'select count(*)::text from public.gl_target_uses'),
  '^ERR 42501 \[fin:gl_rpc_only\].* \| ERR 42501 \[fin:gl_immutable\].* \| ERR 42501 .* \| 2 0$');

-- ---------- (H) qulflangan oy ----------
select zz.clock('2027-02-05 10:00+05');
select null from zz.raw($$update public.gl_periods set status = 'locked', "lockedAt" = now() where id = '2027-01' returning 1$$);
select zz.chk('H1 qulflangan oyga yozilmaydi; bekor qilish — bugungi teskari yozuv',
  zz.tp(zz.tq('2027-01-28', 100, 'reqTH000001')) || ' | '
  || (select (r ->> 'kind') || ' ' || (r ->> 'voidDay') || ' ' || zz.ent(r ->> 'entryId') from (select zz.js(zz.tv('tu_reqTF100001')) r) x),
  '^ERR 42501 \[fin:gl_locked\].* \| reverse 2027-02-05 reverse 2027-02-05 \| 8840K400000;8530D400000$');
select zz.chk('H2 yanvar mosligi o''zgarmadi (bekor qilish fevralda); fevral: mos, ishlatilgan 0; qoldiq hozir 1 000 000',
  zz.ck(zz.ts('2027-01') -> 'check') || ' | ' || zz.ck(zz.ts('2027-02') -> 'check') || ' | ' || trim_scale((zz.ts('2027-02') ->> 'balanceNow')::numeric)
  || ' ' || jsonb_array_length(zz.ts('2027-02') -> 'rows'),
  '^true - 600000 1000000 400000/400000 0 \| true - 1000000 1000000 0/0 0 \| 1000000 1$');
select zz.chk('H3 holat: noto''g''ri va kelajak oy rad',
  zz.as('U_ACC', $$select public.fin_gl_target_state('{"month":"2027-13"}')::text$$) || ' | ' || zz.as('U_ACC', $$select public.fin_gl_target_state('{"month":"2027-03"}')::text$$),
  '^ERR 22023 \[fin:gl_period\].* \| ERR 22023 \[fin:gl_future\]');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
