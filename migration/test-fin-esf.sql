-- =====================================================================
-- test-fin-esf.sql — moliya ish rejasi 6-bosqichi, F6.4 (fin-esf.sql) sinovi: ish beruvchi to'lovlari — oylik ro'yxat, dalolatnoma, ESF.
--   (A) huquq va oy; (B) oy ro'yxati, ESF maydonlari, ismlar faqat Direktorga; (C) sozlama; (D) ESF jurnali: so'rov, berildi, takror,
--   o'zgargan, bekor (Direktor); (E) yetishmayotgan maydonlar berishni to'xtatadi; (F) dalolatnoma ko'rinadi; (G) himoya trigger.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-esf.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari va summalari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.payments) or exists (select 1 from public.fin_certs) then
    raise exception 'test-fin-esf.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  begin execute p_q into r;
  exception when others then get stacked diagnostics v_hint = pg_exception_hint; r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm; end;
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
create or replace function zz.f(p_fn text, p jsonb, p_uid text default 'U_ACC') returns text language sql as $$
  select zz.as(p_uid, format('select public.%I(%L)::text', p_fn, p)) $$;
create or replace function zz.raw(p_q text) returns text language plpgsql as $$
declare r text;
begin
  set local session_replication_role = replica;
  execute p_q into r;
  set local session_replication_role = origin;
  return coalesce(r, '<null>');
end $$;
create or replace function zz.st(p_uid text default 'U_ACC', p_m text default '2027-02') returns jsonb language sql volatile as $$
  select zz.js(zz.f('fin_esf_state', jsonb_build_object('month', p_m), p_uid)) $$;
create or replace function zz.row(p_uid text default 'U_ACC', p_m text default '2027-02') returns jsonb language sql volatile as $$
  select zz.st(p_uid, p_m) -> 'rows' -> 0 $$;
create or replace function zz.miss(p_m text default '2027-02') returns text language sql volatile as $$
  select coalesce(string_agg(x, ',' order by x), '-') from jsonb_array_elements_text(zz.row('U_ACC', p_m) -> 'missing') x $$;
create or replace function zz.sv(p jsonb, p_uid text default 'U_ACC') returns text language sql volatile as $$
  select zz.f('fin_esf_save', jsonb_build_object('counterpartyId', 'cpo', 'month', '2027-02') || p, p_uid) $$;
create or replace function zz.es(p_uid text default 'U_ACC') returns text language sql volatile as $$
  select coalesce(r #>> '{esf,status}', '-') || ' ' || coalesce(r #>> '{esf,esfNo}', '-') || ' ' || coalesce(r #>> '{esf,amount}', '-') || ' '
         || coalesce(r #>> '{esf,items}', '-') || ' ' || coalesce(r #>> '{esf,changed}', '-')
    from (select zz.row(p_uid) as r) x $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
update public.fin_org set "nameUz" = 'Sinov maktabi', stir = '000000999' where id = 'main';
insert into public.students (id, "studentId", name, grade, "classLetter") values
  ('d1', 'st1', 'Karimova Aziza', 5, 'A'), ('d2', 'st2', 'Sinov Ikki', 7, 'B');
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt", "contractNo", "contractDate") values
  ('cpo', 'org', 'Sinov Zavod MChJ', '000000201', true, '2026-12-01 09:00+05', '12/27', '2027-01-05'),
  ('cps', 'supplier', 'Sinov Ta''minotchi', '000000101', true, '2026-12-01 09:00+05', '', null);
drop index if exists public.invoices_student_month_uq;   -- sinov bitta oyga bir nechta faktura yozadi (eski yozuvlar holati)
insert into public.invoices (id, "studentId", "studentName", month, amount, status, "createdAt") values
  ('i1', 'st1', 'Karimova Aziza', '2027-02', 500000, 'partial', '2027-02-01 08:00+05'),
  ('i2', 'st2', 'Sinov Ikki', '2027-02', 300000, 'paid', '2027-02-01 08:00+05'),
  ('i3', 'st2', 'Sinov Ikki', '2027-02', 100000, 'canceled', '2027-02-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p1', 'st1', null, 'click', 600000, 'applied', 'Sinov Ota', '2027-01-03 10:00+05', null, '2027-01-03 10:00+05'),
  ('p3', 'st1', null, 'payme', 80000, 'reversed', '', '2027-01-07 14:00+05', '2027-02-01 10:00+05', '2027-01-07 14:00+05'),
  ('p4', 'st1', 'i1', 'bank', 400000, 'applied', '', '2027-02-12 09:00+05', null, '2027-02-12 09:00+05'),
  ('p5', 'st2', 'i2', 'bank', 300000, 'applied', '', '2027-02-15 09:00+05', null, '2027-02-15 09:00+05'),
  ('p6', 'st1', null, 'click', 100000, 'applied', '', '2026-12-30 09:00+05', null, '2026-12-30 09:00+05'),
  ('p7', 'st1', null, 'uzum', 70000, 'pending', '', null, null, '2027-02-20 09:00+05');
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", active, kind) values
  ('ba1', '20208000000000000001', '00001', 'Sinov bank', 'Asosiy hisob', '2027-01-01', true, 'bank');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "counterpartyId", hash, state,
                                   "articleId", "linkSrc", "linkId", "decidedAt") values
  ('bl1', 'ba1', 'imp1', '2027-02-12', 'in', 400000, '01', 'Sinov Zavod MChJ', 'cpo', md5('bl1') || md5('bl1x'), 'done', 'IN-01', 'pay', 'p4', '2027-02-13 09:00+05'),
  ('bl2', 'ba1', 'imp1', '2027-02-15', 'in', 300000, '02', 'Sinov Zavod MChJ', 'cpo', md5('bl2') || md5('bl2x'), 'done', 'IN-01', 'pay', 'p5', '2027-02-16 09:00+05');
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", "postedAt", amount, "clientRef", "sourceSnapshot") values
  ('kd1', 'sinov', 'KO2', 'out_refund', 'posted', 2027, 1, '2027-03-05', 'day1', '2027-03-05 12:00+05', 50000, 'cr1', '{"studentId":"st1","target":"invoice"}'),
  ('kd2', 'sinov', 'KO2', 'out_refund', 'draft', 2027, null, '2027-03-06', null, null, 30000, 'cr2', '{"studentId":"st1","target":"invoice"}');
set local session_replication_role = origin;
select zz.clock('2027-03-20 10:00+05');

-- ---------- A) huquq va oy ----------
select zz.chk('A1 kassir va mehmon — rad',
  zz.f('fin_esf_state', '{}', 'U_KAS') || ' | ' || zz.f('fin_esf_save', '{}', null) || ' | ' || zz.f('fin_esf_cfg_save', '{}', 'U_KAS'),
  '^ERR 42501 \[fin:esf_rights\].* \| ERR 42501 .* \| ERR 42501 \[fin:esf_rights\]');
select zz.chk('A2 oy: tugamagan, noto''g''ri; bo''sh — oxirgi tugagan oy (fevral)',
  zz.f('fin_esf_state', '{"month":"2027-03"}') || ' | ' || zz.f('fin_esf_state', '{"month":"27-02"}') || ' | ' || (zz.js(zz.f('fin_esf_state', '{}')) ->> 'month'),
  '^ERR 22023 \[fin:esf_month\].* \| ERR 22023 \[fin:esf_month\].* \| 2027-02$');

-- ---------- B) ro'yxat va maydonlar ----------
select zz.chk('B1 fevral: bitta tashkilot, 2 o''quvchi, hisoblangan 800 000, to''langan 700 000, dalolatnoma va ESF yo''q',
  (select (r ->> 'name') || ' ' || (r ->> 'students') || ' ' || (r ->> 'charged') || ' ' || (r ->> 'paid') || ' ' || (r ->> 'esfTotal') || ' ' || (r -> 'act')::text || ' ' || (r -> 'esf')::text
     from (select zz.row() as r) x) || ' ' || (zz.st() -> 'summary' ->> 'noAct'),
  '^Sinov Zavod MChJ 2 800000 700000 800000 null null 1$');
select zz.chk('B2 yetishmayotgan maydonlar: xaridor hisobi, IKPU, o''lchov birligi', zz.miss(), '^buyer_account,ikpu,unit$');
select zz.chk('B3 ESF qatorlari: buxgalterda sinf belgisi, Direktorda ism; QQSsiz; sotuvchi hisobi',
  (select string_agg((i ->> 'name') || '=' || (i ->> 'amount') || ':' || (i ->> 'vat'), ' ; ' order by (i ->> 'no')::int)
     from jsonb_array_elements(zz.js(zz.f('fin_esf_fields', '{"counterpartyId":"cpo","month":"2027-02"}')) -> 'items') i) || ' | '
  || (zz.js(zz.f('fin_esf_fields', '{"counterpartyId":"cpo","month":"2027-02"}', 'U_DIR')) #>> '{items,0,name}') || ' | '
  || (zz.js(zz.f('fin_esf_fields', '{"counterpartyId":"cpo","month":"2027-02"}')) #>> '{seller,account}') || ' '
  || (zz.js(zz.f('fin_esf_fields', '{"counterpartyId":"cpo","month":"2027-02"}')) #>> '{buyer,contractNo}'),
  '^Ta''lim xizmati, 2027-yil fevral \(5A-sinf o''quvchisi\)=500000:QQSsiz ; Ta''lim xizmati, 2027-yil fevral \(7B-sinf o''quvchisi\)=300000:QQSsiz \| Ta''lim xizmati, 2027-yil fevral \(Karimova Aziza\) \| 20208000000000000001 12/27$');
select zz.chk('B4 noma''lum tashkilot, ta''minotchi — topilmadi',
  zz.f('fin_esf_fields', '{"counterpartyId":"zz","month":"2027-02"}') || ' | ' || zz.f('fin_esf_fields', '{"counterpartyId":"cps","month":"2027-02"}'),
  '^ERR P0002 \[fin:esf_party\].* \| ERR P0002 \[fin:esf_party\]');

-- ---------- C) sozlama ----------
select zz.chk('C1 tekshiruvlar: IKPU 16 raqam, noma''lum hisob, noma''lum maydon',
  zz.f('fin_esf_cfg_save', '{"ikpu":"1090100100100000"}') || ' | ' || zz.f('fin_esf_cfg_save', '{"accountId":"zz"}') || ' | ' || zz.f('fin_esf_cfg_save', '{"x":1}'),
  '^ERR 22023 \[fin:esf_cfg\].* \| ERR 22023 \[fin:esf_cfg\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('C2 buxgalter saqlaydi; xaridor hisobi kartada — yetishmayotgan maydon yo''q',
  (zz.js(zz.f('fin_esf_cfg_save', '{"serviceName":"O''quv xizmati","ikpu":"10901001001000000","unit":"1","accountId":"ba1"}')) ->> 'ikpu') || ' '
  || zz.raw($q$update public.fin_counterparties set account = '20208000000000000201', mfo = '00002' where id = 'cpo' returning id$q$) || ' ' || zz.miss()
  || ' ' || (zz.js(zz.f('fin_esf_fields', '{"counterpartyId":"cpo","month":"2027-02"}')) #>> '{items,0,name}'),
  '^10901001001000000 cpo - O''quv xizmati, 2027-yil fevral \(5A-sinf o''quvchisi\)$');

-- ---------- D) ESF jurnali ----------
select zz.chk('D1 so''rov: kelajak sana — rad; to''g''ri so''rov; takror — rad',
  zz.sv('{"action":"request","requestedOn":"2027-03-25"}') || ' | ' || coalesce(zz.js(zz.sv('{"action":"request","requestedOn":"2027-03-10","note":"Xat bilan"}')) #>> '{rows,0,esf,status}', '?')
  || ' | ' || zz.sv('{"action":"request"}'),
  '^ERR 22023 \[fin:esf_date\].* \| requested \| ERR 23505 \[fin:esf_dup\]');
select zz.chk('D2 berish tekshiruvlari: raqam, sana oydan oldin, kelajak, noma''lum amal',
  zz.sv('{"action":"issue","esfNo":"№ 1","esfDate":"2027-02-28"}') || ' | ' || zz.sv('{"action":"issue","esfNo":"ESF-1","esfDate":"2027-01-31"}') || ' | '
  || zz.sv('{"action":"issue","esfNo":"ESF-1","esfDate":"2027-03-21"}') || ' | ' || zz.sv('{"action":"x"}'),
  '^ERR 22023 \[fin:esf_no\].* \| ERR 22023 \[fin:esf_date\].* \| ERR 22023 \[fin:esf_date\].* \| ERR 22023 \[fin:bad_input\]');
select zz.chk('D3 berildi: summa 800 000, 2 qator, o''zgarmagan; takror berish — rad',
  coalesce(zz.js(zz.sv('{"action":"issue","esfNo":"ESF-1","esfDate":"2027-02-28"}')) #>> '{summary,issued}', '?') || ' ' || zz.es() || ' | '
  || zz.sv('{"action":"issue","esfNo":"ESF-2","esfDate":"2027-02-28"}'),
  '^1 issued ESF-1 800000 2 false \| ERR 23505 \[fin:esf_dup\]');
select zz.chk('D4 hisob o''zgardi (yangi faktura) — «o''zgargan»',
  zz.raw($q$insert into public.invoices (id, "studentId", "studentName", month, amount, status, "createdAt") values ('i4', 'st2', 'Sinov Ikki', '2027-02', 50000, 'unpaid', '2027-02-20 08:00+05') returning id$q$)
  || ' ' || zz.es() || ' ' || (zz.st() -> 'summary' ->> 'changed'), '^i4 issued ESF-1 800000 2 true 1$');
select zz.chk('D5 berilgan ESF: buxgalter bekor qila olmaydi; Direktor — qisqa sabab rad, keyin bekor',
  zz.sv('{"action":"cancel","reason":"Summa o''zgardi"}') || ' | ' || zz.sv('{"action":"cancel","reason":"x"}', 'U_DIR') || ' | '
  || coalesce(zz.js(zz.sv('{"action":"cancel","reason":"Summa o''zgardi"}', 'U_DIR')) #>> '{rows,0,esf,status}', '?'),
  '^ERR 42501 \[fin:esf_rights\].* \| ERR 22023 \[fin:esf_reason\].* \| canceled$');
select zz.chk('D6 bekordan keyin qayta berish — yangi summa 850 000; eski raqam bo''shagan',
  coalesce(zz.js(zz.sv('{"action":"issue","esfNo":"ESF-1","esfDate":"2027-03-01"}')) #>> '{rows,0,esf,amount}', '?') || ' '
  || zz.q($q$select count(*)::text from public.fin_esf where "counterpartyId" = 'cpo'$q$), '^850000 2$');

-- ---------- E) yetishmayotgan maydonlar ----------
select zz.chk('E1 qatorsiz oy (yanvar) — berish to''xtaydi (no_items)',
  zz.f('fin_esf_save', '{"counterpartyId":"cpo","month":"2027-01","action":"issue","esfNo":"ESF-9","esfDate":"2027-01-31"}'),
  '^ERR 22023 \[fin:esf_missing\].*no_items');
select zz.chk('E2 IKPU olib tashlansa — berish to''xtaydi',
  coalesce(zz.js(zz.f('fin_esf_cfg_save', '{"unit":"1"}')) ->> 'ikpu', '?') || ' '
  || zz.f('fin_esf_save', '{"counterpartyId":"cpo","month":"2027-01","action":"request"}') || ' ',
  '^ (\{|.*requested)');
select zz.chk('E3 yanvar so''rovi bor, IKPU yo''q — berish rad (ikpu)',
  zz.f('fin_esf_save', '{"counterpartyId":"cpo","month":"2027-01","action":"issue","esfNo":"ESF-9","esfDate":"2027-01-31"}'),
  '^ERR 22023 \[fin:esf_missing\].*ikpu');
select zz.chk('E4 so''rovni buxgalter bekor qiladi', coalesce(zz.js(zz.f('fin_esf_save', '{"counterpartyId":"cpo","month":"2027-01","action":"cancel","reason":"Xato so''rov"}')) ->> 'month', '?'),
  '^2027-01$');

-- ---------- F) dalolatnoma ----------
select zz.chk('F1 fevral uchun dalolatnoma berildi — ro''yxatda ko''rinadi',
  (zz.js(zz.f('fin_cert_issue', '{"kind":"employer","counterpartyId":"cpo","month":"2027-02"}')) ->> 'no') || ' ' || (zz.row() #>> '{act,no}') || ' ' || (zz.st() -> 'summary' ->> 'noAct'),
  '^ID-2027/0001 ID-2027/0001 0$');

-- ---------- G) himoya ----------
select zz.chk('G1 to''g''ridan-to''g''ri yozuv rad etiladi (egasi ham, foydalanuvchi ham); o''chirish yo''q',
  zz.q($q$insert into public.fin_esf (id, "counterpartyId", month, status) values ('es_00000000000000000000000000000001', 'cpo', '2027-02', 'requested') returning id$q$) || ' | '
  || zz.as('U_DIR', $q$insert into public.fin_esf (id, "counterpartyId", month, status) values ('es_00000000000000000000000000000001', 'cpo', '2027-02', 'requested') returning id$q$),
  '^ERR 42501 \[fin:esf_rpc_only\].* \| ERR 42501 ');
select zz.chk('G2 ismlar va bekor qilish huquqi: faqat Direktor',
  (zz.st() ->> 'names') || ' ' || (zz.st() ->> 'canCancelIssued') || ' ' || (zz.st('U_DIR') ->> 'names'), '^false false true$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n   got: ' || coalesce(got, '<null>') || E'\n   pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
