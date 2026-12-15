-- =====================================================================
-- test-fin-gl.sql — moliya ish rejasi 4-bosqichi, F4.1 (fin-gl.sql) sinovi: bosh kitob asosi.
--   Qabul mezoni: «Balanssiz / qulflangan yozuv rad».
--   (A) huquqlar va bazadagi himoya: kim ko'radi, kim qulflaydi; jadvallarga to'g'ridan-to'g'ri yozish, yozuvni o'zgartirish /
--       o'chirish, begona yozuvga qator qo'shish — rad;
--   (B) balans: balansli yozuv, balanssiz, bitta qator, noto'g'ri summalar, kechiktirilgan balans triggeri, balansdan tashqari qatorlar;
--   (C) hisobvaraq va statiya: rejada yo'q / nofaol, 0000 faqat boshlang'ich qoldiqda, statiya majburiy hisobvaraqlar, tahlil;
--   (D) sana va davr: glStart dan oldin, kelajak, yil raqami, oy qulfi (ketma-ket, sabab bilan ochish), kun qulfi — server uchun ham;
--   (E) storno: ochiq oyda qizil storno, qulflangan oy yozuviga bugungi teskari yozuv, takror storno, storno stornosi;
--   (F) manba kaliti: takror chaqiruv yangi yozuv yaratmaydi; (G) RPC natijalari (audit 2026-12-15: yozuv / qatorlar jadvali faqat
--       Direktorga, fin_gl_entry_get ismlarni Direktor bo'lmaganga yashiradi — FD-28).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Summalar to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.gl_entries) or exists (select 1 from public.students) then
    raise exception 'test-fin-gl.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
-- tizim (server) nomidan: xato bo'lsa — kod va maslahat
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
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return r; end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create table if not exists zz.v (k text primary key, v text);
truncate zz.res; truncate zz.v;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
create or replace function zz.h(p text) returns text language sql as $$
  select coalesce(nullif(substring(p from '^ERR [0-9A-Z]{5} \[([^]]*)\]'), ''), case when p like 'ERR%' then p else 'ok' end) $$;
-- yozuv (tizim nomidan): natija jsonb matni yoki xato
create or replace function zz.post(p jsonb) returns text language plpgsql as $$
begin return zz.sys(format('select app.fin_gl_post(%L::jsonb, %L)::text', p::text, 'U_ACC')); end $$;
create or replace function zz.rev(p_id text, p_day date, p_reason text) returns text language plpgsql as $$
begin return zz.sys(format('select app.fin_gl_reverse(%L, %L::date, %L, %L)::text', p_id, p_day, p_reason, 'U_ACC')); end $$;
-- qisqa yozuv: kun, Dt hisob, Kt hisob, summa, Dt statiya
create or replace function zz.e(p_day text, p_dt text, p_kt text, p_amt numeric, p_art text default null, p_kind text default 'auto',
                                p_kt_art text default null) returns jsonb language sql as $$
  select jsonb_build_object('day', p_day, 'kind', p_kind, 'basis', 'Sinov yozuvi', 'lines', jsonb_build_array(
    jsonb_strip_nulls(jsonb_build_object('account', p_dt, 'debit', p_amt, 'articleId', p_art)),
    jsonb_strip_nulls(jsonb_build_object('account', p_kt, 'credit', p_amt, 'articleId', p_kt_art)))) $$;
create or replace function zz.lines(p_id text) returns text language sql as $$
  select string_agg(l.account || ':' || trim_scale(l.debit) || ':' || trim_scale(l.credit), ',' order by l."lineNo")
    from public.gl_lines l where l."entryId" = p_id $$;
create or replace function zz.lock(p_uid text, p_m text, p_lock boolean, p_note text default '') returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_gl_period_lock(%L, %L, %L)::text', p_m, p_lock, p_note)); end $$;

-- ---------- Urug' ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
update public.gl_accounts set active = false where code = '5020';
set local session_replication_role = origin;
-- F4.5: oy qulfi endi oy yopilganini talab qiladi (app.fin_gl_close_ready — test-fin-gl-close.sql da tekshiriladi). Bu sinov F4.1 qulf
--   qoidalarini tekshiradi, shuning uchun tayyorlik shu tranzaksiya ichida «tayyor» deb almashtiriladi (oxirida ROLLBACK).
create or replace function app.fin_gl_close_ready(p_m text) returns jsonb language sql as $$ select '{"ready": true, "reasons": []}'::jsonb $$;
select zz.clock('2027-03-15 10:00+05');

-- ---------- (B) balans ----------
select set_config('zz.r1', zz.post(zz.e('2027-03-15', '5010', '4010', 100000, 'IN-01')), true);
insert into zz.v values ('e1', zz.js(current_setting('zz.r1')) ->> 'id');
select zz.chk('B1 balansli yozuv: raqam 1/2027, oy 2027-03, summa, qatorlar, kim',
  (select (r ->> 'no') || '/' || (r ->> 'year') || ' ' || (r ->> 'period') || ' ' || (r ->> 'duplicate') from (select zz.js(current_setting('zz.r1')) r) x) || ' | '
  || (select trim_scale(e.amount) || ' ' || e.kind || ' ' || e."createdByName" from public.gl_entries e where e.id = (select v from zz.v where k = 'e1')) || ' | '
  || zz.lines((select v from zz.v where k = 'e1')),
  '^1/2027 2027-03 false \| 100000 auto Sinov Buxgalter.* \| 5010:100000:0,4010:0:100000$');

select zz.chk('B2 balanssiz yozuv rad (Dt 100 000 ≠ Kt 90 000); raqam sarflanmaydi',
  zz.h(zz.post(jsonb_build_object('day', '2027-03-15', 'basis', 'Sinov yozuvi', 'lines', jsonb_build_array(
    jsonb_build_object('account', '5010', 'debit', 100000, 'articleId', 'IN-01'), jsonb_build_object('account', '4010', 'credit', 90000))))) || ' | '
  || (select count(*) from public.gl_entries),
  '^fin:gl_unbalanced \| 1$');

select zz.chk('B3 bitta qator, bo''sh qatorlar — rad',
  zz.h(zz.post(jsonb_build_object('day', '2027-03-15', 'basis', 'Sinov yozuvi', 'lines', jsonb_build_array(
    jsonb_build_object('account', '4010', 'debit', 100))))) || ' | '
  || zz.h(zz.post(jsonb_build_object('day', '2027-03-15', 'basis', 'Sinov yozuvi', 'lines', '[]'::jsonb))),
  '^fin:gl_lines \| fin:gl_lines$');

select zz.chk('B4 qatorda debet ham kredit ham / nol / 3 xona — rad; oddiy yozuvda manfiy — rad; asos yo''q — rad',
  zz.h(zz.post(jsonb_build_object('day', '2027-03-15', 'basis', 'Sinov yozuvi', 'lines', jsonb_build_array(
    jsonb_build_object('account', '4010', 'debit', 100, 'credit', 100), jsonb_build_object('account', '6310', 'credit', 0))))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '4010', '6310', 0))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '4010', '6310', 10.005))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '4010', '6310', -50))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '4010', '6310', 50) || '{"basis":" "}')),
  '^fin:gl_amount \| fin:gl_amount \| fin:gl_amount \| fin:gl_sign \| fin:gl_basis$');

select zz.chk('B5 bazadagi balans triggeri: funksiyani chetlab balanssiz yozuv (bayroq bilan) — tranzaksiya oxirida rad',
  zz.sys($x$do $d$ begin
      perform set_config('iqror.gl_rpc', '1', true);
      insert into public.gl_periods (id) values ('2027-03') on conflict do nothing;
      insert into public.gl_entries (id, year, no, day, period, kind, basis, amount) values ('gl_raw', 2027, 900, '2027-03-15', '2027-03', 'manual', 'Chetlab', 500);
      perform set_config('iqror.gl_entry', 'gl_raw', true);
      insert into public.gl_lines (id, "entryId", "lineNo", account, debit) values ('gll_raw', 'gl_raw', 1, '4010', 500);
      set constraints public.trg_fin_gl_balance immediate;
    end $d$$x$) || ' | ' || (select count(*) from public.gl_entries where id = 'gl_raw'),
  '^ERR 23514 \[fin:gl_lines\].* \| 0$');

select zz.chk('B6 murakkab yozuv (Dt 5110 + Dt 9430 / Kt 5710) va balansdan tashqari qatorlar: faqat 001 — mumkin, aralash — 001 balansga kirmaydi',
  (zz.js(zz.post(jsonb_build_object('day', '2027-03-10', 'basis', 'Kanal hisob-kitobi', 'lines', jsonb_build_array(
     jsonb_build_object('account', '5110', 'debit', 99000, 'articleId', 'OP-03'),
     jsonb_build_object('account', '9430', 'debit', 1000, 'articleId', 'EX-41'),
     jsonb_build_object('account', '5710', 'credit', 100000, 'articleId', 'OP-03', 'analytics', '{"CH":"click"}'::jsonb))))) ->> 'ok') || ' | '
  || zz.q(format('select trim_scale(amount)::text from public.gl_entries where id = %L',
       zz.js(zz.post(jsonb_build_object('day', '2027-03-10', 'basis', 'Ijara obyekti', 'lines', jsonb_build_array(
                     jsonb_build_object('account', '001', 'debit', 5000000))))) ->> 'id')) || ' | '
  || zz.q(format('select trim_scale(amount)::text from public.gl_entries where id = %L',
       zz.js(zz.post(jsonb_build_object('day', '2027-03-10', 'basis', 'Aralash', 'lines', jsonb_build_array(
                     jsonb_build_object('account', '4010', 'debit', 700), jsonb_build_object('account', '6310', 'credit', 700),
                     jsonb_build_object('account', '006', 'debit', 3))))) ->> 'id')),
  '^true \| 5000000 \| 700$');

-- ---------- (C) hisobvaraq va statiya ----------
select zz.chk('C1 rejada yo''q hisobvaraq va nofaol hisobvaraq — rad',
  zz.h(zz.post(zz.e('2027-03-15', '4011', '6310', 10))) || ' | ' || zz.h(zz.post(zz.e('2027-03-15', '5020', '6310', 10, 'OP-04'))),
  '^fin:gl_account \| fin:gl_account$');

select zz.chk('C2 0000 oddiy yozuvda — rad; boshlang''ich qoldiq faqat 01.01.2027; 01.01 da Dt 5010 / Kt 0000 — mumkin',
  zz.h(zz.post(zz.e('2027-03-15', '5010', '0000', 10, 'OP-23'))) || ' | '
  || zz.h(zz.post(zz.e('2027-01-05', '5010', '0000', 10, 'OP-23', 'opening'))) || ' | '
  || (select (r ->> 'ok') || ' ' || (r ->> 'no') from (select zz.js(zz.post(zz.e('2027-01-01', '5010', '0000', 250000, 'OP-23', 'opening'))) r) x),
  '^fin:gl_0000 \| fin:gl_opening_day \| true [0-9]+$');
insert into zz.v select 'op', e.id from public.gl_entries e where e.kind = 'opening';

select zz.chk('C3 statiya: 5010 va 9030 da majburiy, 4010 da — yo''q; yopish yozuvida (close) 9xxx statiyasiz; noma''lum statiya — rad',
  zz.h(zz.post(zz.e('2027-03-15', '5010', '4010', 10))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '4010', '9030', 10))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '4010', '9030', 10, null, 'auto', 'IN-01'))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '9030', '9910', 10, null, 'close'))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '5010', '4010', 10, 'XX-99'))),
  '^fin:gl_article \| fin:gl_article \| ok \| ok \| fin:gl_article$');

select zz.chk('C4 tahlil: kalit — katta harflar, qiymat — matn; noto''g''ri — rad; to''g''ri tahlil saqlanadi',
  zz.h(zz.post(jsonb_build_object('day', '2027-03-15', 'basis', 'Sinov yozuvi', 'lines', jsonb_build_array(
    jsonb_build_object('account', '4010', 'debit', 10, 'analytics', '{"student":"s1"}'::jsonb), jsonb_build_object('account', '6310', 'credit', 10))))) || ' | '
  || zz.h(zz.post(jsonb_build_object('day', '2027-03-15', 'basis', 'Sinov yozuvi', 'lines', jsonb_build_array(
    jsonb_build_object('account', '4010', 'debit', 10, 'analytics', '{"S":5}'::jsonb), jsonb_build_object('account', '6310', 'credit', 10))))) || ' | '
  || zz.q(format('select analytics::text from public.gl_lines where "lineNo" = 1 and "entryId" = %L',
       zz.js(zz.post(jsonb_build_object('day', '2027-03-15', 'basis', 'Sinov yozuvi', 'lines', jsonb_build_array(
               jsonb_build_object('account', '4010', 'debit', 10, 'analytics', '{"S":"s1","P":"parent"}'::jsonb),
               jsonb_build_object('account', '6310', 'credit', 10, 'analytics', '{"S":"s1"}'::jsonb))))) ->> 'id')),
  '^fin:gl_line \| fin:gl_line \| \{"P": "parent", "S": "s1"\}$');

-- ---------- (D) sana va davr ----------
select zz.chk('D1 bosh kitob boshlanishidan oldin (31.12.2026) va kelajakdagi sana — rad; storno turini oddiy yozuv bilan — rad',
  zz.h(zz.post(zz.e('2026-12-31', '4010', '6310', 10))) || ' | ' || zz.h(zz.post(zz.e('2027-03-16', '4010', '6310', 10))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-15', '4010', '6310', 10, null, 'storno'))),
  '^fin:gl_before_start \| fin:gl_future \| fin:gl_kind$');

select zz.chk('D2 raqamlar yil ichida bo''shliqsiz (rad etilganlar raqam olmaydi)',
  (select string_agg(no::text, ',' order by no) from public.gl_entries where year = 2027) || ' | '
  || (select (max(no) = count(*))::text from public.gl_entries where year = 2027),
  '^1(,[0-9]+)+ \| true$');

select zz.post(zz.e('2027-01-20', '4010', '6310', 300));
select zz.post(zz.e('2027-02-10', '4010', '6310', 400));
select zz.chk('D3 oy qulfi: Moliya menejeri / buxgalter — yo''q; fevral yanvardan oldin — yo''q; mart (tugamagan) — yo''q; yanvar, keyin fevral — Direktor',
  zz.h(zz.lock('U_FM', '2027-01', true)) || ' | ' || zz.h(zz.lock('U_ACC', '2027-01', true)) || ' | '
  || zz.h(zz.lock('U_DIR', '2027-02', true)) || ' | ' || zz.h(zz.lock('U_DIR', '2027-03', true)) || ' | '
  || zz.h(zz.lock('U_DIR', '2026-12', true)) || ' | '
  || (zz.js(zz.lock('U_DIR', '2027-01', true, 'Yanvar yopildi')) ->> 'changed') || ' '
  || (zz.js(zz.lock('U_DIR', '2027-02', true)) ->> 'changed') || ' '
  || (zz.js(zz.lock('U_DIR', '2027-02', true)) ->> 'changed') || ' | '
  || zz.q($x$select status || ' ' || "lockedByName" from public.gl_periods where id = '2027-01'$x$),
  '^fin:gl_rights \| fin:gl_rights \| fin:gl_lock_order \| fin:gl_lock_day \| fin:gl_before_start \| true true false \| locked Sinov Direktor.*$');

select zz.chk('D4 QABUL: qulflangan oyga yozuv rad — server (tizim) uchun ham; ochiq oyga — mumkin',
  zz.h(zz.post(zz.e('2027-02-10', '4010', '6310', 10))) || ' | ' || zz.h(zz.post(zz.e('2027-01-31', '4010', '6310', 10))) || ' | '
  || zz.h(zz.post(zz.e('2027-03-01', '4010', '6310', 10))),
  '^fin:gl_period_locked \| fin:gl_period_locked \| ok$');

select zz.chk('D5 qayta ochish: yanvar (fevral qulflangan) — yo''q; sababsiz — yo''q; sabab bilan — mumkin, o''zgarishlar tarixida',
  zz.h(zz.lock('U_DIR', '2027-01', false, 'Xato tuzatiladi')) || ' | ' || zz.h(zz.lock('U_DIR', '2027-02', false, '')) || ' | '
  || (zz.js(zz.lock('U_DIR', '2027-02', false, 'Bank qatori unutilgan')) ->> 'status') || ' | '
  || zz.q($x$select count(*)::text from public.change_log c where c.tbl = 'gl_periods' and c.row_id = '2027-02' and c.op = 'UPDATE'$x$) || ' | '
  || zz.h(zz.post(zz.e('2027-02-11', '4010', '6310', 10))),
  '^fin:gl_lock_order \| fin:gl_lock_reason \| open \| 2 \| ok$');

set local session_replication_role = replica;
update public.fin_org set "lockedThrough" = '2027-03-05' where id = 'main';
set local session_replication_role = origin;
select zz.chk('D6 kun qulfi (F1.16): 05.03.2027 gacha yopilgan — 04.03 ga yozuv rad (server uchun ham), 06.03 — mumkin',
  zz.h(zz.post(zz.e('2027-03-04', '4010', '6310', 10))) || ' | ' || zz.h(zz.post(zz.e('2027-03-06', '4010', '6310', 10))),
  '^fin:gl_locked \| ok$');

-- ---------- (A) huquqlar va himoya ----------
select zz.chk('A1 mijoz jadvalga to''g''ridan-to''g''ri yoza olmaydi; ichki funksiyani chaqira olmaydi',
  zz.as('U_FM', $q$insert into public.gl_entries (id, year, no, day, period, kind, basis, amount) values ('x', 2027, 999, '2027-03-15', '2027-03', 'manual', 'xx x', 0) returning id$q$) || ' | '
  || zz.as('U_DIR', $q$update public.gl_periods set status = 'open' returning id$q$) || ' | '
  || zz.as('U_ACC', $q$select app.fin_gl_post('{}'::jsonb, 'U_ACC')::text$q$) || ' | '
  || zz.as('U_ACC', format('select app.fin_gl_reverse(%L, null, %L)::text', (select v from zz.v where k = 'e1'), 'xatolik bor')),
  '^ERR 42501 .* \| ERR 42501 .* \| ERR 42501 .* \| ERR 42501 .*$');

select zz.chk('A2 bazada: bayroqsiz yozish — rad; yozuvni o''zgartirish / o''chirish — bayroq bilan ham rad; begona yozuvga qator — rad; davrni o''chirish — rad',
  zz.h(zz.sys($q$insert into public.gl_periods (id) values ('2027-09') returning id$q$)) || ' | '
  || zz.h(zz.sys(format($q$select set_config('iqror.gl_rpc', '1', true); update public.gl_entries set amount = 1 where id = %L returning id$q$, (select v from zz.v where k = 'e1')))) || ' | '
  || zz.h(zz.sys(format($q$with c as (select set_config('iqror.gl_rpc', '1', true)) delete from public.gl_lines where "entryId" = %L returning id$q$, (select v from zz.v where k = 'e1')))) || ' | '
  || zz.h(zz.sys(format($q$with c as (select set_config('iqror.gl_rpc', '1', true), set_config('iqror.gl_entry', 'boshqa', true))
                 insert into public.gl_lines (id, "entryId", "lineNo", account, debit) select 'gll_x', %L, 9, '4010', 5 from c returning id$q$, (select v from zz.v where k = 'e1')))) || ' | '
  || zz.h(zz.sys($q$with c as (select set_config('iqror.gl_rpc', '1', true)) delete from public.gl_periods where id = '2027-01' returning id$q$)) || ' | '
  || (select count(*) from public.gl_lines where "entryId" = (select v from zz.v where k = 'e1')),
  '^fin:gl_rpc_only \| fin:gl_immutable \| fin:gl_immutable \| fin:gl_rpc_only \| fin:gl_immutable \| 2$');
select set_config('iqror.gl_rpc', '', true), set_config('iqror.gl_entry', '', true);

select zz.chk('A3 o''qish: Direktor — yozuv va qatorlar jadvali; Moliya menejeri va buxgalter — faqat davrlar (yozuv / qatorlar — ismsiz RPC orqali, FD-28; audit 2026-12-15, GL-4); kassir va muallim — yozuvlar ko''rinmaydi, RPC rad',
  zz.as('U_DIR', 'select (count(*) > 0)::text from public.gl_entries') || ' ' || zz.as('U_DIR', 'select (count(*) > 0)::text from public.gl_lines') || ' '
  || zz.as('U_FM', 'select (count(*) > 0)::text from public.gl_lines') || ' ' || zz.as('U_ACC', 'select (count(*) > 0)::text from public.gl_entries') || ' '
  || zz.as('U_FM', 'select (count(*) > 0)::text from public.gl_periods') || ' '
  || zz.as('U_ACC', 'select (count(*) > 0)::text from public.gl_periods') || ' | '
  || zz.as('U_KAS', 'select count(*)::text from public.gl_entries') || ' ' || zz.as('U_TCH', 'select count(*)::text from public.gl_lines') || ' | '
  || zz.h(zz.as('U_KAS', 'select public.fin_gl_period_state(2027)::text')) || ' '
  || zz.h(zz.as('U_TCH', format('select public.fin_gl_entry_get(%L)::text', (select v from zz.v where k = 'e1')))) || ' '
  || zz.h(zz.as(null, 'select public.fin_gl_period_state(2027)::text')),
  '^true true false false true true \| 0 0 \| fin:gl_rights fin:gl_rights ERR 42501 .*$');

-- ---------- (E) storno ----------
select set_config('zz.s1', zz.rev((select v from zz.v where k = 'e1'), null, 'Summa xato kiritilgan'), true);
select zz.chk('E1 ochiq oydagi yozuv stornosi: o''sha kun, o''sha hisobvaraqlar, manfiy summa; aylanma netto 0',
  (zz.js(current_setting('zz.s1')) ->> 'kind') || ' ' || (zz.js(current_setting('zz.s1')) ->> 'day') || ' | '
  || zz.lines(zz.js(current_setting('zz.s1')) ->> 'id') || ' | '
  || (select trim_scale(e.amount) || ' ' || (e."reversalOf" = (select v from zz.v where k = 'e1'))::text || ' ' || left(e.basis, 17)
        from public.gl_entries e where e.id = zz.js(current_setting('zz.s1')) ->> 'id') || ' | '
  || (select trim_scale(sum(l.debit) - sum(l.credit)) from public.gl_lines l
       where l."entryId" in ((select v from zz.v where k = 'e1'), zz.js(current_setting('zz.s1')) ->> 'id') and l.account = '5010'),
  '^storno 2027-03-15 \| 5010:-100000:0,4010:0:-100000 \| -100000 true Storno №1/2027 \(1 \| 0$');

select zz.chk('E2 takror storno — rad; storno stornosi — rad; sababsiz — rad; yozuv yo''q — rad; asl yozuvdan oldingi sana — rad',
  zz.h(zz.rev((select v from zz.v where k = 'e1'), null, 'Yana bir marta')) || ' | '
  || zz.h(zz.rev(zz.js(current_setting('zz.s1')) ->> 'id', null, 'Qaytarib qo''yamiz')) || ' | '
  || zz.h(zz.rev((select id from public.gl_entries where day = '2027-03-10' and amount = 100000), null, 'xa')) || ' | '
  || zz.h(zz.rev('gl_yoq', null, 'Topilmaydi')) || ' | '
  || zz.h(zz.rev((select id from public.gl_entries where day = '2027-03-10' and amount = 100000), '2027-03-09', 'Sana oldin')),
  '^fin:gl_reversed \| fin:gl_rev_of_rev \| fin:gl_reason \| fin:gl_not_found \| fin:gl_day$');

select zz.lock('U_DIR', '2027-02', true);
select set_config('zz.s2', zz.rev((select v from zz.v where k = 'op'), null, 'Qoldiq qayta hisoblandi'), true);
select zz.chk('E3 qulflangan yanvardagi boshlang''ich qoldiq — bugungi (15.03) teskari yozuv: Dt ↔ Kt, 0000 ruxsat; yopilgan kun (05.03 gacha) yozuvi ham — bugun',
  (zz.js(current_setting('zz.s2')) ->> 'kind') || ' ' || (zz.js(current_setting('zz.s2')) ->> 'day') || ' | '
  || zz.lines(zz.js(current_setting('zz.s2')) ->> 'id') || ' | '
  || (select (r ->> 'kind') || ' ' || (r ->> 'day') from (select zz.js(zz.rev((select id from public.gl_entries where day = '2027-03-01' and kind = 'auto'),
        null, 'Kun yopilgan edi')) r) x) || ' | '
  || zz.h(zz.rev((select id from public.gl_entries where day = '2027-03-06' and kind = 'auto'), '2027-02-20', 'Qulflangan oyga')),
  '^reverse 2027-03-15 \| 5010:0:250000,0000:250000:0 \| reverse 2027-03-15 \| fin:gl_day$');

-- ---------- (F) manba kaliti ----------
select set_config('zz.f1', zz.post(zz.e('2027-03-12', '4010', '6310', 1500) || '{"source":{"type":"invoice","id":"inv_01","kind":"accrual","ver":1}}'), true);
select zz.chk('F1 takror manba kaliti — yangi yozuv yo''q (o''sha id); yangi versiya — yangi yozuv; noto''g''ri kalit — rad',
  (zz.js(current_setting('zz.f1')) ->> 'duplicate') || ' | '
  || (select (r ->> 'duplicate') || ' ' || (r ->> 'id' = zz.js(current_setting('zz.f1')) ->> 'id')::text
        from (select zz.js(zz.post(zz.e('2027-03-12', '4010', '6310', 1500) || '{"source":{"type":"invoice","id":"inv_01","kind":"accrual","ver":1}}')) r) x) || ' | '
  || (select count(*) from public.gl_entries where "sourceId" = 'inv_01') || ' | '
  || (zz.js(zz.post(zz.e('2027-03-12', '4010', '6310', 1600) || '{"source":{"type":"invoice","id":"inv_01","kind":"accrual","ver":2}}')) ->> 'duplicate') || ' | '
  || zz.h(zz.post(zz.e('2027-03-12', '4010', '6310', 1) || '{"source":{"type":"Invoice!","id":"x"}}')),
  '^false \| true true \| 1 \| false \| fin:gl_source$');

-- ---------- (G) RPC ----------
select zz.chk('G1 oylar holati (buxgalter): 12 oy, yanvar / fevral qulflangan, mart ochiq; 2026 — boshlanishdan oldin',
  (select jsonb_array_length(r -> 'periods') || ' ' || (r ->> 'glStart') || ' ' || (r ->> 'lockedThrough') || ' | '
          || (select string_agg((p ->> 'id') || ':' || (p ->> 'status') || ':' || (p ->> 'ended') || ':' || (p ->> 'entries'), ',' order by p ->> 'id')
                from jsonb_array_elements(r -> 'periods') p where p ->> 'id' <= '2027-03')
     from (select zz.js(zz.as('U_ACC', 'select public.fin_gl_period_state(2027)::text')) r) x) || ' | '
  || (zz.js(zz.as('U_FM', 'select public.fin_gl_period_state(2026)::text')) -> 'periods' -> 0 ->> 'beforeStart'),
  '^12 2027-01-01 2027-03-05 \| 2027-01:locked:true:[0-9]+,2027-02:locked:true:[0-9]+,2027-03:open:false:[0-9]+ \| true$');

select zz.chk('G2 bitta yozuv (Moliya menejeri): qatorlar hisobvaraq va statiya nomi bilan, storno havolasi',
  (select (r ->> 'no') || ' ' || jsonb_array_length(r -> 'lines') || ' ' || (r -> 'lines' -> 0 ->> 'accountName' <> '')::text || ' '
          || (r -> 'lines' -> 0 ->> 'articleId') || ' ' || (r -> 'lines' -> 0 ->> 'articleName' <> '')::text || ' '
          || (r ->> 'reversedBy' = zz.js(current_setting('zz.s1')) ->> 'id')::text
     from (select zz.js(zz.as('U_FM', format('select public.fin_gl_entry_get(%L)::text', (select v from zz.v where k = 'e1')))) r) x) || ' | '
  || zz.h(zz.as('U_FM', $q$select public.fin_gl_entry_get('gl_yoq')::text$q$)),
  '^1 2 true IN-01 true true \| fin:gl_not_found$');

-- FD-28: to'lov yozuvi (asosda to'lovchi ismi, qator izohi va «O» tahlilida shaxs ismi)
select set_config('zz.r9', zz.sys($x$select app.fin_gl_insert('auto', '2027-03-15', 'Click to''lovi: Sinov To''lovchi Ismi (p1)',
  '[{"account":"5710","debit":5000,"articleId":"IN-01","analytics":{"CH":"click","PAY":"p1"}},
    {"account":"6390","credit":5000,"analytics":{"PAY":"p1","O":"Sinov Begona Shaxs"},"note":"Sinov izoh: Sinov To''lovchi Ismi"}]'::jsonb,
  '{"type":"payment","id":"p1","kind":"recv","ver":1}'::jsonb, null, 'U_ACC')::text$x$), true);
create or replace function zz.eg(p_uid text) returns text language sql as $$
  select (x.r ->> 'basis') || ' | ' || coalesce(x.r -> 'lines' -> 1 -> 'analytics' ->> 'O', '-') || ' | ' || coalesce(x.r -> 'lines' -> 1 ->> 'note', '-')
         || ' | ' || coalesce(x.r ->> 'masked', '-')
    from (select zz.js(zz.as(p_uid, format('select public.fin_gl_entry_get(%L)::text', zz.js(current_setting('zz.r9')) ->> 'id'))) as r) x $$;
select zz.chk('G4 bitta yozuv — ismlar faqat Direktorga, serverda (FD-28; audit 2026-12-15, GL-4): buxgalter va Moliya menejeriga asos ismsiz, qator izohi yo''q, «O» — «—»',
  zz.eg('U_ACC') || ' || ' || zz.eg('U_FM') || ' || ' || zz.eg('U_DIR'),
  '^To''lov \(p1\) \[ismsiz\] \| — \|  \| true \|\| To''lov \(p1\) \[ismsiz\] \| — \|  \| true \|\| Click to''lovi: Sinov To''lovchi Ismi \(p1\) \| Sinov Begona Shaxs \| Sinov izoh: Sinov To''lovchi Ismi \| false$');

select zz.clock('2028-01-05 10:00+05');
select zz.chk('G3 yangi yil — raqam 1 dan; har yangi yozuv balansli (bazadagi tekshiruv)',
  (zz.js(zz.post(zz.e('2028-01-03', '4010', '6310', 10))) ->> 'no') || ' | '
  || (select count(*) from public.gl_entries e
       where (select coalesce(sum(l.debit) - sum(l.credit), 0) from public.gl_lines l join public.gl_accounts a on a.code = l.account
               where l."entryId" = e.id and a.kind <> 'BT') <> 0),
  '^1 \| 0$');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
