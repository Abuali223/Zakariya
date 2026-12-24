-- =====================================================================
-- test-fin-fiscal.sql — moliya ish rejasi 6-bosqichi, F6.1 1-qism (fin-fiscal.sql) sinovi: fiskal qamrov.
--   (A) huquq; (B) oy hisobi: naqd KO-1 (fiskal / istisno / talab qilinmaydi), terminal (Z-hisobot yo'q / farq / mos), onlayn kanal
--   usuli (sozlanmagan, provider, manual); (C) chek raqami, takror raqam, istisno (Direktor), olib tashlash; (D) jadval himoyasi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-fiscal.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-fin-fiscal.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.s(p_month text default '2027-02', p_uid text default 'U_ACC') returns jsonb language sql as $$
  select zz.js(zz.as(p_uid, format('select public.fin_fiscal_state(%L)::text', jsonb_build_object('month', p_month)))) $$;
create or replace function zz.mk(p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_fiscal_mark(%L)::text', p)) $$;
create or replace function zz.cfg(p jsonb, p_uid text default 'U_FM') returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_fiscal_cfg_save(%L)::text', p)) $$;
create or replace function zz.on(p jsonb, p_ch text) returns text language sql as $$
  select concat_ws(' ', 'mode=' || (p #>> array['online', p_ch, 'mode']), 'n=' || (p #>> array['online', p_ch, 'count']),
                   'prov=' || (p #>> array['online', p_ch, 'provider']), 'rec=' || (p #>> array['online', p_ch, 'receipt']),
                   'ex=' || (p #>> array['online', p_ch, 'exempt']), 'open=' || (p #>> array['online', p_ch, 'open'])) $$;

create or replace function zz.put_off(p_list text) returns text language plpgsql as $$ begin
  set local session_replication_role = replica;
  update public.fin_org set extra = coalesce(extra, '{}'::jsonb) || jsonb_build_object('zOff', p_list::jsonb);
  set local session_replication_role = origin;
  return '';
end $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.payments (id, "studentId", provider, amount, status, "createdAt", "receivedAt", raw) values
  ('zp_c1', null, 'click',    100000, 'applied',  '2027-02-03 10:00+05', '2027-02-03 10:00+05', '{}'),
  ('zp_c2', null, 'click',    200000, 'paid',     '2027-02-04 10:00+05', '2027-02-04 10:00+05', '{}'),
  ('zp_u1', null, 'uzum',     300000, 'applied',  '2027-02-05 10:00+05', '2027-02-05 10:00+05', '{}'),
  ('zp_cx', null, 'click',    999000, 'canceled', '2027-02-06 10:00+05', '2027-02-06 10:00+05', '{}'),
  ('zp_cm', null, 'click',     50000, 'applied',  '2027-03-02 10:00+05', '2027-03-02 10:00+05', '{}'),
  ('zp_t1', null, 'terminal', 400000, 'applied',  '2027-02-08 10:00+05', '2027-02-08 10:00+05', '{}'),
  ('zp_t2', null, 'terminal', 150000, 'applied',  '2027-02-09 10:00+05', '2027-02-09 10:00+05', '{}'),
  ('zp_t3', null, 'terminal',  70000, 'applied',  '2027-02-10 10:00+05', '2027-02-10 10:00+05', '{}');
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, "closedBy", "closedAt", counted, hash) values
  ('cd_main_2027-02-08', 'main', '2027-02-08', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-02-08 18:00+05', 0, 'zz'),
  ('cd_main_2027-02-09', 'main', '2027-02-09', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-02-09 18:00+05', 0, 'zz'),
  ('cd_main_2027-02-10', 'main', '2027-02-10', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-02-10 18:00+05', 0, 'zz');
insert into public.cash_day_events (id, "dayId", desk, day, kind, data) values
  ('ze_1', 'cd_main_2027-02-08', 'main', '2027-02-08', 'zreport', '{"no":"101","cash":0,"card":400000}'),
  ('ze_2', 'cd_main_2027-02-09', 'main', '2027-02-09', 'zreport', '{"no":"102","cash":0,"card":140000}');
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, "closedBy", "closedAt", counted, hash) values
  ('cd_sinov_2027-02-10', 'sinov', '2027-02-10', 'closed', 0, 0, 0, 0, 'U_KAS', '2027-02-10 18:00+05', 0, 'zz');
insert into public.cash_docs (id, desk, form, op, status, amount, "clientRef", "businessDay", "fiscalNo", "fiscalExempt", no, year, "postedAt", "dayId") values
  ('zd_1', 'main', 'KO1', 'in_tuition', 'posted', 500000, 'zz1', '2027-02-08', '7001', false, 1, 2027, '2027-02-08 10:00+05', 'cd_main_2027-02-08'),
  ('zd_2', 'main', 'KO1', 'in_tuition', 'posted', 250000, 'zz2', '2027-02-09', null, true,    2, 2027, '2027-02-09 10:00+05', 'cd_main_2027-02-09'),
  ('zd_3', 'main', 'KO1', 'in_other',   'posted',  60000, 'zz3', '2027-02-10', null, false,   3, 2027, '2027-02-10 10:00+05', 'cd_main_2027-02-10'),
  ('zd_4', 'main', 'KO1', 'in_tuition', 'void',   900000, 'zz4', '2027-02-10', '7002', false, 4, 2027, '2027-02-10 10:00+05', 'cd_main_2027-02-10'),
  ('zd_5', 'sinov','KO1', 'in_tuition', 'posted', 800000, 'zz5', '2027-02-10', '7003', false, 1, 2027, '2027-02-10 10:00+05', 'cd_sinov_2027-02-10');
set local session_replication_role = origin;
select zz.clock('2027-03-10 10:00+05');

-- ---------- (A) huquq ----------
select zz.chk('A1 kassir va mehmon ko''rmaydi; Direktor, MM, buxgalter ko''radi; ichki funksiya yopiq',
  zz.as('U_KAS', 'select public.fin_fiscal_state()::text') || ' | ' || zz.as(null, 'select public.fin_fiscal_state()::text') || ' | '
  || (zz.s('2027-02', 'U_DIR') ->> 'month') || (zz.s('2027-02', 'U_FM') ->> 'month') || (zz.s() ->> 'month') || ' | '
  || zz.as('U_DIR', $x$select app.fin_fiscal_calc('2027-02-01')::text$x$),
  '^ERR 42501 \[fin:fiscal_rights\].* \| ERR 42501 .* \| 2027-022027-022027-02 \| ERR 42501 ');
select zz.chk('A2 usul — buxgalter tanlamaydi; istisno — faqat Direktor; huquq bayroqlari',
  zz.cfg('{"channel":"click","mode":"manual"}', 'U_ACC') || ' | ' || zz.mk('{"paymentId":"zp_c1","exempt":true,"reason":"Sinov sababi"}', 'U_FM') || ' | '
  || (zz.s() ->> 'canCfg') || (zz.s() ->> 'canExempt') || ' ' || (zz.s('2027-02', 'U_DIR') ->> 'canExempt'),
  '^ERR 42501 \[fin:fiscal_rights\].* \| ERR 42501 \[fin:fiscal_rights\].* \| falsefalse true$');

-- ---------- (B) oy hisobi ----------
select zz.chk('B1 naqd KO-1: fiskal 1, istisno 1, talab qilinmaydi 1 (bekor qilingan va sinov kassasi hisobga olinmaydi)',
  (select (c ->> 'count') || ' ' || (c ->> 'fiscal') || ' ' || (c ->> 'exempt') || ' ' || (c ->> 'notRequired') || ' ' || (c ->> 'amount') from (select zz.s() -> 'cash' c) x),
  '^3 1 1 1 810000$');
select zz.chk('B2 terminal: 3 kun; 8-fevral mos, 9-fevral Z farqi, 10-fevral Z yo''q',
  (select (t ->> 'days') || ' ' || (t ->> 'ok') || ' ' || (t ->> 'diff') || ' ' || (t ->> 'noZ') || ' ' || (t ->> 'amount') || ' | '
          || (select string_agg((b ->> 'day') || '=' || (b ->> 'state'), ' ') from jsonb_array_elements(t -> 'badDays') b) from (select zz.s() -> 'terminal' t) x),
  '^3 1 1 1 620000 \| 2027-02-09=diff 2027-02-10=noZ$');
-- audit 2026-12-15 (A8-F8): Z farqli / Z yo'q kun terminal to'lovlari ekranda chek № yoki istisno uchun ro'yxatda (ilgari faqat
--   allaqachon belgilangani ko'rinardi — belgini ekrandan kiritib bo'lmasdi)
select zz.chk('B2b terminal: Z farqli / Z yo''q kun to''lovlari ro''yxatda (belgilanmagan — ochiq), Z mos kun to''lovi — yo''q',
  (select string_agg((x ->> 'id') || '=' || coalesce(x ->> 'kind', 'open'), ',' order by x ->> 'id') from jsonb_array_elements(zz.s() -> 'payments') x where x ->> 'channel' = 'terminal')
  || ' | ' || (select string_agg((b ->> 'day') || ':' || (b ->> 'open') || '/' || (b ->> 'marked'), ' ' order by b ->> 'day') from jsonb_array_elements(zz.s() #> '{terminal,badDays}') b)
  || ' ' || (zz.s() #>> '{terminal,marked}'),
  '^zp_t2=open,zp_t3=open \| 2027-02-09:1/false 2027-02-10:1/false 0$');
select zz.chk('B3 onlayn: sozlanmagan — hamma to''lov ochiq (bekor qilingan va mart to''lovi kirmaydi); jami bo''shliq 5; ro''yxatda 3 onlayn + 2 terminal (Z farqli / Z yo''q kun)',
  zz.on(zz.s(), 'click') || ' | ' || zz.on(zz.s(), 'uzum') || ' | ' || (zz.s() ->> 'gaps') || ' ' || (zz.s() ->> 'ok') || ' '
  || jsonb_array_length(zz.s() -> 'payments'),
  '^mode= n=2 prov=0 rec=0 ex=0 open=2 \| mode= n=1 prov=0 rec=0 ex=0 open=1 \| 5 false 5$');
select zz.chk('B4 provider usuli asossiz rad; asos bilan — Click to''lovlari yopiladi va ro''yxatdan chiqadi',
  zz.cfg('{"channel":"click","mode":"provider"}') || ' | ' || (zz.js(zz.cfg('{"channel":"click","mode":"provider","note":"Click kabinetida fiskal yoqilgan"}')) ->> 'mode')
  || ' | ' || zz.on(zz.s(), 'click') || ' | ' || (zz.s() ->> 'gaps') || ' ' || (select string_agg(x ->> 'id', ',') from jsonb_array_elements(zz.s() -> 'payments') x),
  '^ERR 22023 \[fin:fiscal_note\].* \| provider \| mode=provider n=2 prov=2 rec=0 ex=0 open=0 \| 3 zp_u1,zp_t2,zp_t3$');
select zz.chk('B5 oy: kelajak, bosh kitobdan oldin va noto''g''ri shakl rad; bo''sh — joriy oy',
  zz.as('U_ACC', $x$select public.fin_fiscal_state('{"month":"2027-04"}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_fiscal_state('{"month":"2026-12"}')::text$x$)
  || ' | ' || zz.as('U_ACC', $x$select public.fin_fiscal_state('{"month":"27-2"}')::text$x$) || ' | ' || zz.as('U_ACC', $x$select public.fin_fiscal_state('{"x":1}')::text$x$)
  || ' | ' || (zz.js(zz.as('U_ACC', 'select public.fin_fiscal_state()::text')) ->> 'month'),
  '^ERR 22023 \[fin:fiscal_month\].* \| ERR 22023 \[fin:fiscal_month\].* \| ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:bad_input\].* \| 2027-03$');

-- ---------- (C) belgilar ----------
select zz.chk('C1 Uzum qo''lda: chek raqami (buxgalter) — yopiladi; kim yozgani',
  (zz.js(zz.cfg('{"channel":"uzum","mode":"manual"}')) ->> 'mode') || ' ' || (zz.js(zz.mk('{"paymentId":"zp_u1","receiptNo":"UZ-0001"}')) ->> 'kind') || ' | '
  || zz.on(zz.s(), 'uzum') || ' | ' || (select (x ->> 'receiptNo') || ' ' || (x ->> 'by') from jsonb_array_elements(zz.s() -> 'payments') x where x ->> 'id' = 'zp_u1'),
  '^manual receipt \| mode=manual n=1 prov=0 rec=1 ex=0 open=0 \| UZ-0001 Sinov Buxgalter$');
select zz.chk('C2 xato kiritmalar: takror raqam, noto''g''ri raqam, ikki amal birga, bekor qilingan / naqd to''lov, ortiqcha kalit',
  zz.mk('{"paymentId":"zp_u1","receiptNo":"UZ-0001"}') || ' ok | '
  || zz.raw($x$insert into public.payments (id, provider, amount, status, "createdAt", "receivedAt", raw) values ('zp_u2', 'uzum', 1000, 'applied', '2027-02-11 10:00+05', '2027-02-11 10:00+05', '{}') returning 1$x$)
  || ' ' || zz.mk('{"paymentId":"zp_u2","receiptNo":"UZ-0001"}') || ' | ' || zz.mk('{"paymentId":"zp_u2","receiptNo":"№ 5"}') || ' | '
  || zz.mk('{"paymentId":"zp_u2","receiptNo":"5","clear":true}', 'U_FM') || ' | ' || zz.mk('{"paymentId":"zp_cx","receiptNo":"5"}') || ' | '
  || zz.mk('{"paymentId":"zp_u2","x":1}'),
  '^\{.*\} ok \| 1 ERR 23505 \[fin:fiscal_dup\].* \| ERR 22023 \[fin:fiscal_no\].* \| ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:fiscal_payment\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('C3 terminal (Z yo''q kun): chek raqami yoziladi va ro''yxatda ko''rinadi; Z holati o''zgarmaydi',
  (zz.js(zz.mk('{"paymentId":"zp_t3","receiptNo":"7777"}')) ->> 'channel') || ' | '
  || (select x ->> 'receiptNo' from jsonb_array_elements(zz.s() -> 'payments') x where x ->> 'id' = 'zp_t3') || ' ' || (zz.s() #>> '{terminal,noZ}'),
  '^terminal \| 7777 1$');
-- audit 2026-12-15 (A8-F8): «Har naqd/POS fiskal yoki belgilangan» — Z yo'q kunning hamma terminal to'lovi belgilangan bo'lsa, kun yopilgan
select zz.chk('C3b Z yo''q kunning hamma terminal to''lovi belgilangan — kun yopilgan (marked), bo''shliq kamayadi; Z farqli kun — ochiq',
  (select concat_ws(' ', t ->> 'noZ', t ->> 'diff', t ->> 'marked') from (select zz.s() -> 'terminal' t) x) || ' | '
  || (select string_agg((b ->> 'day') || '=' || (b ->> 'state') || ':' || (b ->> 'marked'), ' ' order by b ->> 'day') from jsonb_array_elements(zz.s() #> '{terminal,badDays}') b)
  || ' | ' || (zz.s() ->> 'gaps'),
  '^1 1 1 \| 2027-02-09=diff:false 2027-02-10=noZ:true \| 2$');
select zz.chk('C4 istisno: sababsiz rad, Direktor sabab bilan; buxgalter istisnoni o''zgartira olmaydi',
  zz.mk('{"paymentId":"zp_u2","exempt":true,"reason":"yo''q"}', 'U_DIR') || ' | '
  || (zz.js(zz.mk('{"paymentId":"zp_u2","exempt":true,"reason":"Sinov to''lovi qaytariladi"}', 'U_DIR')) ->> 'kind') || ' | '
  || zz.mk('{"paymentId":"zp_u2","receiptNo":"UZ-0002"}') || ' | ' || zz.on(zz.s(), 'uzum'),
  '^ERR 22023 \[fin:fiscal_reason\].* \| exempt \| ERR 42501 \[fin:fiscal_rights\].* \| mode=manual n=2 prov=0 rec=1 ex=1 open=0$');
select zz.chk('C5 olib tashlash — buxgalter emas, MM; to''lov yana ochiq',
  zz.mk('{"paymentId":"zp_u1","clear":true}') || ' | ' || (zz.js(zz.mk('{"paymentId":"zp_u1","clear":true}', 'U_FM')) ->> 'kind') || ' | ' || zz.on(zz.s(), 'uzum'),
  '^ERR 42501 \[fin:fiscal_rights\].* \| open \| mode=manual n=2 prov=0 rec=0 ex=1 open=1$');
select zz.chk('C6 usulni qaytarish (bo''sh) — Click yana ochiq',
  (zz.js(zz.cfg('{"channel":"click","mode":""}', 'U_DIR')) ->> 'mode') || '| ' || zz.on(zz.s(), 'click'),
  '^\| mode= n=2 prov=0 rec=0 ex=0 open=2$');

-- ---------- (D) jadval himoyasi ----------
select zz.chk('D1 to''g''ridan-to''g''ri yozish rad (foydalanuvchi va jadval egasi)',
  zz.as('U_DIR', $x$insert into public.fin_fiscal_cfg (channel, mode) values ('payme', 'manual') returning 1$x$) || ' | '
  || zz.sys($x$update public.fin_fiscal_marks set "receiptNo" = '1' returning 1$x$) || ' | ' || zz.sys($x$delete from public.fin_fiscal_cfg returning 1$x$),
  '^ERR 42501 .* \| ERR 42501 \[fin:fiscal_rpc_only\].* \| ERR 42501 \[fin:fiscal_rpc_only\]');
select zz.chk('D2 o''qish: MM ko''radi, kassir — yo''q',
  zz.as('U_FM', 'select count(*)::text from public.fin_fiscal_marks') || ' ' || zz.as('U_KAS', 'select count(*)::text from public.fin_fiscal_marks'),
  '^[1-9][0-9]* 0$');

-- ---------- (E) audit 2026-12-15 (A8-F8): kassa kuni ochilmagan kundagi terminal to'lovi ----------
select zz.chk('E1 kassa kuni ochilmagan kundagi terminal to''lovi — Z yo''q kun (ilgari hech qayerda ko''rinmasdi), ro''yxatda; belgilangach — yopiladi',
  zz.raw($x$insert into public.payments (id, provider, amount, status, "createdAt", "receivedAt", raw) values ('zp_t4', 'terminal', 30000, 'applied', '2027-02-13 10:00+05', '2027-02-13 10:00+05', '{}') returning 1$x$)
  || ' | ' || (select concat_ws(' ', t ->> 'days', t ->> 'noZ', t ->> 'marked', t ->> 'amount') from (select zz.s() -> 'terminal' t) x)
  || ' | ' || coalesce((select coalesce(x ->> 'kind', 'open') from jsonb_array_elements(zz.s() -> 'payments') x where x ->> 'id' = 'zp_t4'), '-')
  || ' | ' || (zz.js(zz.mk('{"paymentId":"zp_t4","receiptNo":"7778"}')) ->> 'kind') || ' ' || (zz.s() #>> '{terminal,marked}'),
  '^1 \| 4 2 1 650000 \| open \| receipt 2$');

-- reliz 63: Z-hisobot tekshiruvi vaqtincha o'chirilgan kun — alohida holat: mos ham, bo'shliq ham emas
select zz.put_off('[{"from":"2027-02-09","to":"2027-02-11","at":"2027-02-01T10:00:00+05:00"}]');
select zz.chk('F1 terminal: tekshiruv o''chirilgan 2 kun (09, 10-fevral) — «off»: mos kunlar soni o''zgarmaydi, bu kunlar ochiq holatda ham emas',
  (select concat_ws(' ', t ->> 'days', t ->> 'ok', t ->> 'off', t ->> 'diff', t ->> 'noZ', (select string_agg(b ->> 'day', ',') from jsonb_array_elements(t -> 'badDays') b)) from (select zz.s() -> 'terminal' t) x),
  '^4 1 2 0 1 2027-02-13$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
