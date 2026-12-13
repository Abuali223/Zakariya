-- =====================================================================
-- test-fin-compliance.sql — moliya ish rejasi 5-bosqichi, F5.6 (fin-compliance.sql) sinovi: muvofiqlik taqvimi va eslatmalar.
--   (A) huquq; (B) muddatlar (5-maktab ish kuni, 15-sana, oxirgi ish kuni, chorak, yil), holatlar va eslatma sonlari; (C) belgilash:
--   bajarildi, taalluqli emas (sabab majburiy), qaytarish, xato kiritmalar; avtomatik band (oy qulfi); (D) jadvalga to'g'ridan-to'g'ri yozish yo'q.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-compliance.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-compliance.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.s(p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, 'select public.fin_cal_state()::text')) $$;
-- band davrlari: davr@muddat=holat
create or replace function zz.occ(p jsonb, p_code text) returns text language sql as $$
  select coalesce(string_agg((o ->> 'period') || '@' || (o ->> 'due') || '=' || (o ->> 'status'), ' ' order by o ->> 'due'), '-')
    from jsonb_array_elements(p -> 'items') x, jsonb_array_elements(x -> 'occ') o where x ->> 'code' = p_code $$;
create or replace function zz.mk(p_code text, p_period text, p_status text, p_note text default '', p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_cal_mark(%L)::text', jsonb_build_object('code', p_code, 'period', p_period, 'status', p_status, 'note', p_note))) $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
delete from public.school_holidays where coalesce(day, id) between '2027-01-01' and '2027-12-31';
insert into public.school_holidays (id, day, name) values ('2027-03-08', '2027-03-08', 'Sinov bayrami');
set local session_replication_role = origin;
select zz.clock('2027-03-10 10:00+05');

-- ---------- (A) huquq ----------
select zz.chk('A1 kassir ko''rmaydi va belgilamaydi; Direktor, MM, buxgalter ko''radi',
  zz.as('U_KAS', 'select public.fin_cal_state()::text') || ' | ' || zz.mk('payroll_tax', '2027-01', 'done', '', 'U_KAS') || ' | '
  || (zz.s('U_DIR') ->> 'today') || ' ' || (zz.s('U_FM') ->> 'today') || ' ' || (zz.s() ->> 'today'),
  '^ERR 42501 \[fin:cal_rights\].* \| ERR 42501 \[fin:cal_rights\].* \| 2027-03-10 2027-03-10 2027-03-10$');
select zz.chk('A2 mehmon ham ko''rmaydi; ichki funksiyalar yopiq',
  zz.as(null, 'select public.fin_cal_state()::text') || ' | ' || zz.as('U_DIR', 'select app.fin_cal_calc()::text'),
  '^ERR 42501 .* \| ERR 42501 ');

-- ---------- (B) muddatlar va holatlar ----------
select zz.chk('B1 8 band, bosh kitob boshidan (2027-01-01); noma''lum kalit rad',
  (select jsonb_array_length(s -> 'items') || ' ' || (s ->> 'glStart') || ' ' || (s ->> 'soonDays') from zz.s() s) || ' | '
  || zz.as('U_ACC', $x$select public.fin_cal_state('{"x":1}')::text$x$),
  '^8 2027-01-01 7 \| ERR 22023 \[fin:bad_input\]');
select zz.chk('B2 oy yopish: keyingi oyning 5-maktab ish kuni (mart 1–5 ish kunlari); yanvar va fevral muddati o''tgan',
  zz.occ(zz.s(), 'gl_close'), '^2027-01@2027-02-05=overdue 2027-02@2027-03-05=overdue 2027-03@2027-04-07=upcoming$');
select zz.chk('B3 maosh soliqlari: 15-sana; fevral — 7 kun ichida (yaqin)',
  zz.occ(zz.s(), 'payroll_tax'), '^2027-01@2027-02-15=overdue 2027-02@2027-03-15=soon 2027-03@2027-04-15=upcoming$');
select zz.chk('B4 kassa inventarizatsiyasi: oyning oxirgi maktab ish kuni (yanvar 29 — juma, fevral 26 — juma)',
  zz.occ(zz.s(), 'kassa_inv'), '^2027-01@2027-01-29=overdue 2027-02@2027-02-26=overdue 2027-03@2027-03-31=upcoming$');
select zz.chk('B5 chorak va yil bandlari',
  zz.occ(zz.s(), 'food_inv') || ' | ' || zz.occ(zz.s(), 'year_count') || ' | ' || zz.occ(zz.s(), 'ko4_book') || ' | ' || zz.occ(zz.s(), 'annual_report'),
  '^2027-Q1@2027-03-31=upcoming \| 2027@2027-12-30=upcoming \| 2027@2028-01-15=upcoming \| 2027@2028-03-01=upcoming$');
select zz.chk('B6 eslatma sonlari: 5 ta muddati o''tgan, 1 ta yaqin; qisqa so''rov faqat sonlar',
  (select (s ->> 'overdue') || ' ' || (s ->> 'soon') from zz.s() s) || ' | ' || zz.as('U_ACC', $x$select public.fin_cal_state('{"brief":true}')::text$x$),
  '^5 1 \| \{"soon": 1, "today": "2027-03-10", "overdue": 5\}$');
select zz.clock('2026-12-15 10:00+05');
select zz.chk('B7 bosh kitob boshlanmagan — davrlar yo''q, eslatma 0',
  (select (s ->> 'overdue') || ' ' || (s ->> 'soon') || ' ' || zz.occ(s, 'gl_close') from zz.s() s), '^0 0 -$');
select zz.clock('2027-03-10 10:00+05');

-- ---------- (C) belgilash ----------
select zz.chk('C1 bajarildi: holat, kim; eslatma soni kamayadi',
  (zz.js(zz.mk('payroll_tax', '2027-01', 'done', 'Soliq kabinetida topshirildi')) ->> 'due') || ' | ' || zz.occ(zz.s(), 'payroll_tax') || ' | '
  || (select (o ->> 'by') || ' ' || (o ->> 'note') from jsonb_array_elements(zz.s() -> 'items') x, jsonb_array_elements(x -> 'occ') o
       where x ->> 'code' = 'payroll_tax' and o ->> 'period' = '2027-01') || ' | ' || (zz.s() ->> 'overdue'),
  '^2027-02-15 \| 2027-01@2027-02-15=done .* \| Sinov Buxgalter Soliq kabinetida topshirildi \| 4$');
select zz.chk('C2 taalluqli emas — sababsiz rad, sabab bilan qabul (MM)',
  zz.mk('kassa_inv', '2027-01', 'skip', 'yo''q') || ' | ' || (zz.js(zz.mk('kassa_inv', '2027-01', 'skip', 'Yanvarda kassa ishlamadi', 'U_FM')) ->> 'status')
  || ' | ' || zz.occ(zz.s(), 'kassa_inv'),
  '^ERR 22023 \[fin:cal_reason\].* \| skip \| 2027-01@2027-01-29=skip ');
select zz.chk('C3 qaytarish (open) — yana muddati o''tgan; takror belgilash — bitta qator',
  (zz.js(zz.mk('kassa_inv', '2027-01', 'open')) ->> 'status') || ' ' || zz.occ(zz.s(), 'kassa_inv') || ' | '
  || (zz.js(zz.mk('kassa_inv', '2027-02', 'done')) ->> 'status') || (zz.js(zz.mk('kassa_inv', '2027-02', 'done', 'qayta')) ->> 'status') || ' '
  || (select count(*) from public.fin_cal_marks where code = 'kassa_inv'),
  '^open 2027-01@2027-01-29=overdue .* \| donedone 1$');
select zz.chk('C4 xato kiritmalar: noma''lum band, mos bo''lmagan davr, boshlanishdan oldin, uzoq kelajak, noto''g''ri holat, ortiqcha kalit',
  zz.mk('xyz', '2027-01', 'done') || ' | ' || zz.mk('food_inv', '2027-01', 'done') || ' | ' || zz.mk('payroll_tax', '2026-12', 'done') || ' | '
  || zz.mk('payroll_tax', '2027-06', 'done') || ' | ' || zz.mk('payroll_tax', '2027-02', 'maybe') || ' | '
  || zz.as('U_ACC', $x$select public.fin_cal_mark('{"code":"payroll_tax","period":"2027-02","status":"done","x":1}')::text$x$),
  '^ERR 22023 \[fin:cal_item\].* \| ERR 22023 \[fin:cal_period\].* \| ERR 22023 \[fin:cal_period\].* \| ERR 22023 \[fin:cal_future\].* \| ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('C5 joriy oy va keyingi chorak boshi (31 kun ichida) belgilanadi; yil bandi (2027) — hali uzoq',
  (zz.js(zz.mk('payroll_tax', '2027-03', 'done')) ->> 'status') || ' ' || (zz.js(zz.mk('food_inv', '2027-Q1', 'done')) ->> 'status') || ' | '
  || zz.mk('annual_report', '2027', 'done'),
  '^done done \| ERR 22023 \[fin:cal_future\]');
select zz.chk('C6 oy yopish — qo''lda belgilanmaydi; oy qulflansa avtomatik bajarilgan',
  zz.mk('gl_close', '2027-01', 'done') || ' | '
  || zz.raw($x$insert into public.gl_periods (id, status, "lockedAt") values ('2027-01', 'locked', now()) on conflict (id) do update set status = 'locked', "lockedAt" = now() returning 1$x$)
  || ' ' || zz.occ(zz.s(), 'gl_close') || ' ' || (select (o ->> 'auto') || '/' || (o ->> 'canMark') from jsonb_array_elements(zz.s() -> 'items') x, jsonb_array_elements(x -> 'occ') o
       where x ->> 'code' = 'gl_close' and o ->> 'period' = '2027-01'),
  '^ERR 22023 \[fin:cal_auto\].* \| 1 2027-01@2027-02-05=done 2027-02@2027-03-05=overdue .* true/false$');

-- ---------- (D) jadval himoyasi ----------
select zz.chk('D1 to''g''ridan-to''g''ri yozish: foydalanuvchiga ruxsat yo''q, egasi uchun ham trigger rad etadi',
  zz.as('U_DIR', $x$insert into public.fin_cal_marks (id, code, period, status) values ('cm_00000000000000000000000000000000', 'payroll_tax', '2027-02', 'done') returning 1$x$)
  || ' | ' || zz.sys($x$delete from public.fin_cal_marks returning 1$x$),
  '^ERR 42501 .* \| ERR 42501 \[fin:cal_rpc_only\]');
select zz.chk('D2 o''qish: Direktor va 2-ro''yxat ko''radi, kassir — yo''q',
  zz.as('U_FM', 'select count(*)::text from public.fin_cal_marks') || ' ' || zz.as('U_KAS', 'select count(*)::text from public.fin_cal_marks'),
  '^[1-9][0-9]* 0$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
