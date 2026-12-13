-- =====================================================================
-- test-fin-regime.sql — moliya ish rejasi 6-bosqichi, F6.5 (fin-regime.sql) sinovi: B rejimga o'tish ro'yxati.
--   (A) huquq; (B) ro'yxat: toza yopilishlar, KO-4 imzolari, rozilik qaydi; (C) B ga o'tish va A ga qaytish, oy qayta ochilganda;
--   (D) jadval himoyasi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-regime.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-regime.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.sys(p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  begin
    execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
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
create or replace function zz.st(p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, 'select public.fin_regime_state()::text')) $$;
create or replace function zz.sv(p jsonb, p_uid text default 'U_DIR') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_regime_save(%L)::text', p)) $$;
create or replace function zz.it(p jsonb, p_code text) returns jsonb language sql as $$
  select (select e from jsonb_array_elements(p -> 'checks') e where e ->> 'code' = p_code) $$;
create or replace function zz.sign(p_day text, p_role text) returns text language sql as $$
  select zz.raw(format($q$insert into public.fin_ko4_signs (id, "dayId", version, "dayHash", role, method, "byId", "byName")
                         select 'ks_' || md5(%L || %L), d.id, d."reopenCount", d.hash, %L, 'paper', 'U_KAS', 'Sinov Kassir'
                           from public.cash_days d where d.id = %L returning 1$q$, p_day, p_role, p_role, p_day)) $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'),
  ('U_TCH','t@x','Sinov O''qituvchi','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.gl_periods (id, status, "lockedAt", "lockedBy", "lockedByName") values
  ('2027-01', 'locked', '2027-02-05 10:00+05', 'U_DIR', 'Sinov Direktor'), ('2027-02', 'locked', '2027-03-05 10:00+05', 'U_DIR', 'Sinov Direktor'),
  ('2027-03', 'locked', '2027-04-05 10:00+05', 'U_DIR', 'Sinov Direktor'), ('2027-04', 'locked', '2027-05-05 10:00+05', 'U_DIR', 'Sinov Direktor');
insert into public.cash_desks (id, name, "isTest") values ('sinov', 'Sinov kassa', true) on conflict (id) do update set "isTest" = true;
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, "closedBy", "closedAt", counted, hash) values
  ('cd_main_2027-01-10', 'main', '2027-01-10', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-01-10 18:00+05', 0, 'zz'),
  ('cd_main_2027-02-10', 'main', '2027-02-10', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-02-10 18:00+05', 0, 'zz'),
  ('cd_main_2027-03-10', 'main', '2027-03-10', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-03-10 18:00+05', 0, 'zz'),
  ('cd_main_2027-04-10', 'main', '2027-04-10', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-04-10 18:00+05', 0, 'zz'),
  ('cd_sinov_2027-03-11', 'sinov', '2027-03-11', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-03-11 18:00+05', 0, 'zz');
insert into public.cash_days (id, desk, day, status, opening) values ('cd_main_2027-04-12', 'main', '2027-04-12', 'open', 0);
update public.cash_days set hash = app.kassa_day_hash(id) where status <> 'open';
set local session_replication_role = origin;
select null where (zz.sign('cd_main_2027-02-10', 'cashier') || zz.sign('cd_main_2027-02-10', 'accountant')
       || zz.sign('cd_main_2027-03-10', 'cashier') || zz.sign('cd_main_2027-03-10', 'accountant') || zz.sign('cd_main_2027-04-10', 'cashier')) is null;
select zz.clock('2027-05-20 10:00+05');

-- ---------- (A) huquq ----------
select zz.chk('A1 o''qituvchi, mehmon va kassir ko''rmaydi; buxgalter, MM, Direktor ko''radi; ichki funksiyalar yopiq',
  zz.as('U_TCH', 'select public.fin_regime_state()::text') || ' | ' || zz.as(null, 'select public.fin_regime_state()::text') || ' | '
  || zz.as('U_KAS', 'select public.fin_regime_state()::text') || ' | '
  || (zz.st() ->> 'mode') || (zz.st('U_FM') ->> 'mode') || (zz.st('U_DIR') ->> 'mode') || ' | '
  || zz.as('U_DIR', 'select app.fin_regime_check()::text'),
  '^ERR 42501 \[fin:regime_rights\].* \| ERR 42501 .* \| ERR 42501 \[fin:regime_rights\].* \| AAA \| ERR 42501 ');
select zz.chk('A2 MM saqlamaydi; buxgalter rejimni o''tkazmaydi va rozilikni olib tashlamaydi; huquq bayroqlari',
  zz.sv('{"action":"consent","consentOn":"2027-05-10","consentDoc":"Ariza 12","consentBy":"Sinov Buxgalter"}', 'U_FM') || ' | '
  || zz.sv('{"action":"switch","mode":"B"}', 'U_ACC') || ' | '
  || zz.sv('{"action":"consent_clear","note":"Xato qayd"}', 'U_ACC') || ' | ' || zz.sv('{"action":"boshqa"}') || ' | '
  || (zz.st() ->> 'canConsent') || (zz.st() ->> 'canSwitch') || ' ' || (zz.st('U_FM') ->> 'canConsent') || (zz.st('U_FM') ->> 'canSwitch')
  || ' ' || (zz.st('U_DIR') ->> 'canConsent') || (zz.st('U_DIR') ->> 'canSwitch'),
  '^ERR 42501 \[fin:regime_rights\].* \| ERR 42501 \[fin:regime_rights\].* \| ERR 42501 \[fin:regime_rights\].* \| ERR 22023 \[fin:bad_input\].* \| truefalse falsefalse truetrue$');

-- ---------- (B) ro'yxat ----------
select zz.chk('B1 boshlang''ich: 4 toza oy (oxirgi 3 — aprel, mart, fevral); aprel varag''i qisman (sinov kassasi, ochiq kun va yanvar kirmaydi); rozilik yo''q',
  (select (zz.it(s, 'clean3') ->> 'ok') || ' ' || (zz.it(s, 'clean3') ->> 'n') || ' ' || (zz.it(s, 'clean3') ->> 'months') || ' | '
          || (zz.it(s, 'signs') ->> 'ok') || ' ' || (zz.it(s, 'signs') ->> 'n') || ' ' || (zz.it(s, 'signs') #>> '{days,0,dayId}') || ' '
          || (zz.it(s, 'signs') #>> '{days,0,state}') || ' ' || (zz.it(s, 'signs') ->> 'ko4Mode') || ' | '
          || (zz.it(s, 'consent') ->> 'ok') || ' ' || (s ->> 'ready') || ' ' || (s ->> 'missing') || ' ' || coalesce(s ->> 'consent', 'null')
     from (select zz.st() s) x),
  '^true 4 \["2027-04", "2027-03", "2027-02"\] \| false 1 cd_main_2027-04-10 partial paper \| false false \["signs", "consent"\] null$');
select zz.chk('B2 ro''yxat bajarilmagan — B ga o''tib bo''lmaydi (nima yetishmasligi aytiladi)',
  zz.sv('{"action":"switch","mode":"B"}'),
  '^ERR 22023 \[fin:regime_not_ready\] B rejimga o''tib bo''lmaydi: signs, consent$');
select zz.chk('B3 rozilik: kelgusi sana, buzuq sana, qisqa hujjat yoki imzolovchi rad; buxgalter qayd etadi',
  zz.sv('{"action":"consent","consentOn":"2027-06-01","consentDoc":"Ariza 12","consentBy":"Sinov Buxgalter"}', 'U_ACC') || ' | '
  || zz.sv('{"action":"consent","consentOn":"yoq","consentDoc":"Ariza 12","consentBy":"Sinov Buxgalter"}', 'U_ACC') || ' | '
  || zz.sv('{"action":"consent","consentOn":"2027-05-10","consentDoc":"A","consentBy":"Sinov Buxgalter"}', 'U_ACC') || ' | '
  || zz.sv('{"action":"consent","consentOn":"2027-05-10","consentDoc":"Ariza 12","consentBy":""}', 'U_ACC') || ' | '
  || (select (s #>> '{consent,on}') || ' ' || (s #>> '{consent,doc}') || ' ' || (s #>> '{consent,byName}') || ' ' || (zz.it(s, 'consent') ->> 'ok')
             || ' ' || (s ->> 'missing')
        from (select zz.js(zz.sv('{"action":"consent","consentOn":"2027-05-10","consentDoc":"Ariza 12","consentBy":"Sinov Buxgalter","note":"Qog''oz nusxa seyfda"}', 'U_ACC')) s) x),
  '^ERR 22023 \[fin:regime_date\].* \| ERR 22023 \[fin:regime_date\].* \| ERR 22023 \[fin:regime_doc\].* \| ERR 22023 \[fin:regime_doc\].* \| 2027-05-10 Ariza 12 Sinov Buxgalter true \["signs"\]$');
select null from zz.sign('cd_main_2027-04-10', 'accountant');
select zz.chk('B4 aprel varag''i to''liq imzolangach ro''yxat bajarildi; MM ko''radi, lekin o''tkaza olmaydi',
  (select (s ->> 'ready') || ' ' || (s ->> 'missing') || ' ' || (zz.it(s, 'signs') ->> 'n') || ' ' || (s ->> 'canSwitch') || ' ' || (s ->> 'broken')
     from (select zz.st('U_FM') s) x),
  '^true \[\] 0 false false$');

-- ---------- (C) o'tish va qaytish ----------
select zz.chk('C1 Direktor B ga o''tkazadi; takror — o''zgarishsiz; B da rozilik o''zgarmaydi va olib tashlanmaydi',
  (select (s ->> 'mode') || ' ' || (s #>> '{modeInfo,byName}') from (select zz.js(zz.sv('{"action":"switch","mode":"B","note":"3 oy toza yopildi"}')) s) x) || ' | '
  || (zz.js(zz.sv('{"action":"switch","mode":"B"}')) #>> '{modeInfo,note}') || ' | '
  || zz.sv('{"action":"consent","consentOn":"2027-05-11","consentDoc":"Ariza 13","consentBy":"Sinov Buxgalter"}', 'U_ACC') || ' | '
  || zz.sv('{"action":"consent_clear","note":"Xato qayd"}'),
  '^B Sinov Direktor \| 3 oy toza yopildi \| ERR 22023 \[fin:regime_mode\].* \| ERR 22023 \[fin:regime_mode\]');
select null from zz.raw($x$insert into public.change_log (actor_uid, actor_role, actor_name, tbl, row_id, op, changes)
                          values ('U_DIR', 'director', 'Sinov Direktor', 'gl_periods', '2027-03', 'UPDATE', '{"status":["locked","open"]}') returning 1$x$);
select zz.chk('C2 mart qayta ochilgan (va qayta qulflangan): toza ketma-ketlik faqat aprel; rejim B qoladi, «shart buzildi» belgisi',
  (select (zz.it(s, 'clean3') ->> 'ok') || ' ' || (zz.it(s, 'clean3') ->> 'n') || ' '
          || (select e ->> 'reopens' from jsonb_array_elements(zz.it(s, 'clean3') -> 'locked') e where e ->> 'month' = '2027-03') || ' '
          || (zz.it(s, 'signs') ->> 'ok') || ' ' || (s ->> 'missing') || ' ' || (s ->> 'mode') || ' ' || (s ->> 'broken')
     from (select zz.st() s) x),
  '^false 1 1 false \["clean3", "signs"\] B true$');
select zz.chk('C3 A ga qaytish: sababsiz rad, sabab bilan — A; endi B ga o''tib bo''lmaydi',
  zz.sv('{"action":"switch","mode":"A"}') || ' | ' || (zz.js(zz.sv('{"action":"switch","mode":"A","note":"Mart qayta ochildi"}')) ->> 'mode') || ' | '
  || zz.sv('{"action":"switch","mode":"B"}'),
  '^ERR 22023 \[fin:regime_note\].* \| A \| ERR 22023 \[fin:regime_not_ready\] B rejimga o''tib bo''lmaydi: clean3, signs$');
select zz.chk('C4 rozilikni olib tashlash: sababsiz rad, Direktor sabab bilan; tarix (o''zgarishlar jurnali) yangisidan',
  zz.sv('{"action":"consent_clear"}') || ' | '
  || (select coalesce(s ->> 'consent', 'null') || ' ' || (s ->> 'missing') || ' ' || (jsonb_array_length(s -> 'history') >= 4)::text || ' '
             || (s #>> '{history,0,byName}') || ' ' || (s #>> '{history,1,changes,mode}')
        from (select zz.js(zz.sv('{"action":"consent_clear","note":"Yangi buxgalter"}')) s) x),
  '^ERR 22023 \[fin:regime_note\].* \| null \["clean3", "signs", "consent"\] true Sinov Direktor \["B", "A"\]$');
select zz.chk('C5 haqiqiy qayta ochish (Direktor, bosh kitob qulfi) jurnalga aynan shu ko''rinishda yoziladi; aprel endi ro''yxatda emas',
  (zz.js(zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-04', false, 'Tuzatish uchun')::text$x$)) ->> 'status') || ' | '
  || zz.sys($x$select (changes -> 'status')::text from public.change_log where tbl = 'gl_periods' and row_id = '2027-04' order by id desc limit 1$x$) || ' | '
  || (select (zz.it(s, 'clean3') ->> 'n') || ' ' || jsonb_array_length(zz.it(s, 'clean3') -> 'locked') from (select zz.st() s) x),
  '^open \| \["locked", "open"\] \| 0 3$');

-- ---------- (D) jadval himoyasi ----------
select zz.chk('D1 to''g''ridan-to''g''ri yozish rad (foydalanuvchi va jadval egasi)',
  zz.as('U_DIR', $x$update public.fin_regime set mode = 'B' returning 1$x$) || ' | '
  || zz.sys($x$update public.fin_regime set mode = 'A' returning 1$x$) || ' | ' || zz.sys($x$delete from public.fin_regime returning 1$x$),
  '^ERR 42501 .* \| ERR 42501 \[fin:regime_rpc_only\].* \| ERR 42501 \[fin:regime_rpc_only\]');
select zz.chk('D2 jadvalni o''qish: buxgalter ko''radi, kassir — yo''q',
  zz.as('U_ACC', 'select count(*)::text from public.fin_regime') || ' ' || zz.as('U_KAS', 'select count(*)::text from public.fin_regime'),
  '^1 0$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
