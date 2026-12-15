-- =====================================================================
-- test-fin-gl-docs.sql — moliya ish rejasi 4-bosqichi, F4.2 (fin-gl-docs.sql) sinovi: kassa hujjatlaridan bosh kitobga provodka
--   va bosh kitob boshlanishidan (01.01.2027) orqaga o'tkazish.
--   (A) orqaga o'tkazish: KO-2 (ikki statiya), KO-1 (tahlil: o'quvchi, faktura, oy; naqdsiz «avans qo'llandi» qatori), o'zaro hisob
--       dalolatnomasi, boshlang'ich qoldiq dalolatnomasi (yozilmaydi), boshlanishdan oldingi hujjat (yozilmaydi; keyin bekor qilinsa —
--       teskari yozuv), shu kuni bekor qilingan hujjat (storno), qayta tasnif (tuzatish yozuvi; faqat asos — yozuvsiz), nofaol statiya,
--       takror ishga tushirish, xato hodisa ro'yxati va «yozilmagan hujjatlar»;
--   (B) jonli: o'tkazishda yozuv (kassa_doc_post ichida), statiyasiz qator — hujjat ham o'tkazilmaydi, bekor qilishda storno,
--       QT tasdig'ida tuzatish yozuvi, qulflangan oydagi hujjat bekor qilinsa — bugungi teskari yozuv (QT yozuvi — storno);
--   (C) huquqlar va qo'lda yozuvda nofaol statiya;
--   (D) sinov kassasi (CT-20; audit 2026-12-15, GL-1): hujjatlari bosh kitobga hech qachon yozilmaydi.
--   Audit 2026-12-15: QT da naqd qatori ham yangi statiyaga o'tadi (GL-6, A9 / B5 / B7); boshlang'ich qoldiq tasdiqlanishidan oldin bekor
--   qilingan boshlanishdan oldingi hujjat — teskari yozuvsiz (GL-7, A7b).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-gl-docs.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov nomlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.cash_docs) or exists (select 1 from public.gl_entries) then
    raise exception 'test-fin-gl-docs.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.src(p_type text, p_id text, p_kind text default 'post') returns text language sql as $$
  select e.id from public.gl_entries e where e."sourceType" = p_type and e."sourceId" = p_id and e."sourceKind" = p_kind $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;

-- ---------- Urug' (triggerlarsiz: hujjatlar «oldin» o'tkazilgan) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt") values
  ('cp1', 'supplier', 'Sinov Ta''minotchi', '000000101', true, '2026-12-01 09:00+05');
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, counted, hash, "closedBy", "closedAt", "openedAt") values
  ('cd_main_2026-12-20', 'main', '2026-12-20', 'closed', 500000, 0, 300000, 200000, 200000, 'h0', 'U_KAS', '2026-12-20 18:00+05', '2026-12-20 08:00+05'),
  ('cd_main_2027-01-05', 'main', '2027-01-05', 'closed', 1000000, 70000, 645000, 425000, 425000, 'h1', 'U_KAS', '2027-01-05 18:00+05', '2027-01-05 08:00+05');
insert into public.cash_days (id, desk, day, status, opening, "openedAt") values ('cd_main_2027-02-10', 'main', '2027-02-10', 'open', 1000000, '2027-02-10 08:00+05');
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyId", "partyName", basis, "noBasis",
                              "clientRef", "postedAt", "postedBy", "postedByName", "createdAt") values
  ('g1', 'main', 'KO2', 'out_expense', 'posted', 2027, 1, '2027-01-05', 'cd_main_2027-01-05', 600000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Sinov xarid — hisob-faktura № 0-12', false, 'r-g1-0001', '2027-01-05 11:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-05 10:00+05'),
  ('g2', 'main', 'KO1', 'in_tuition', 'posted', 2027, 1, '2027-01-05', 'cd_main_2027-01-05', 70000, 'student', 'st1', 'Sinov O''quvchi', '', true, 'r-g2-0001', '2027-01-05 11:10+05', 'U_KAS', 'Sinov Kassir', '2027-01-05 11:05+05'),
  ('g3', 'main', 'KO2', 'out_expense', 'void', 2026, 40, '2026-12-20', 'cd_main_2026-12-20', 300000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Dekabr xaridi', false, 'r-g3-0001', '2026-12-20 11:00+05', 'U_KAS', 'Sinov Kassir', '2026-12-20 10:00+05'),
  ('g4', 'main', 'KO2', 'out_expense', 'void', 2027, 2, '2027-01-05', 'cd_main_2027-01-05', 15000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Bekor qilinadi', false, 'r-g4-0001', '2027-01-05 12:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-05 11:30+05'),
  ('g5', 'main', 'ACT', 'nc_opening', 'posted', 2027, 1, '2027-01-05', null, 1000000, null, null, '', 'Boshlang''ich qoldiq', true, 'r-g5-0001', '2027-01-05 08:00+05', 'U_DIR', 'Sinov Direktor', '2027-01-05 07:55+05'),
  ('g6', 'main', 'ACT', 'nc_offset', 'posted', 2027, 1, '2027-01-05', null, 30000, 'employee', 'staff:s1', 'Sinov Xodim', 'Ariza № 0-3', false, 'r-g6-0001', '2027-01-05 13:00+05', 'U_DIR', 'Sinov Direktor', '2027-01-05 12:55+05'),
  ('g7', 'main', 'KO2', 'out_expense', 'posted', 2027, 3, '2027-01-05', 'cd_main_2027-01-05', 10000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Eski statiya', false, 'r-g7-0001', '2027-01-05 14:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-05 13:55+05'),
  ('g8', 'main', 'KO2', 'out_expense', 'posted', 2027, 4, '2027-01-05', 'cd_main_2027-01-05', 20000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Keyin tuzatiladi', false, 'r-g8-0001', '2027-01-05 15:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-05 14:55+05'),
  ('g10', 'main', 'KO2', 'out_expense', 'void', 2026, 41, '2026-12-20', 'cd_main_2026-12-20', 4000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Dekabr xaridi 2', false, 'r-g10-0001', '2026-12-20 12:00+05', 'U_KAS', 'Sinov Kassir', '2026-12-20 11:55+05');
update public.cash_docs set "voidedAt" = '2027-01-06 10:00+05', "voidedBy" = 'U_KAS', "voidReason" = 'Dekabr xatosi' where id = 'g3';
-- GL-7: g10 boshlang'ich qoldiq tasdiqlanishidan (04.01) OLDIN bekor qilingan — qoldiq bekor qilingandan keyingi kun yakunidan olingan;
--   g3 — tasdiqdan KEYIN (qoldiqqa kirgan)
update public.cash_docs set "voidedAt" = '2027-01-03 10:00+05', "voidedBy" = 'U_KAS', "voidReason" = 'Dekabr xatosi (boshlang''ich qoldiqdan oldin)' where id = 'g10';
insert into public.gl_openings (id, "glStart", status, "approvedAt", "approvedBy", "approvedByName") values
  ('gop_1', '2027-01-01', 'approved', '2027-01-04 12:00+05', 'U_DIR', 'Sinov Direktor');
update public.cash_docs set "voidedAt" = '2027-01-05 16:00+05', "voidedBy" = 'U_KAS', "voidReason" = 'Xato summa' where id = 'g4';
insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash, analytics) values
  ('l1a', 'g1', 1, '9420', '5010', 400000, 'EX-32', true, '{}'), ('l1b', 'g1', 2, '9430', '5010', 200000, 'EX-49', true, '{}'),
  ('l2a', 'g2', 1, '5010', '4010', 70000, 'IN-01', true, '{"studentId":"st1","invoiceId":"inv1","month":"2027-01"}'),
  ('l2b', 'g2', 2, '6310', '4010', 5000, null, false, '{"studentId":"st1","invoiceId":"inv1","month":"2027-01","kind":"credit_applied"}'),
  ('l3', 'g3', 1, '9420', '5010', 300000, 'EX-32', true, '{}'), ('l4', 'g4', 1, '9420', '5010', 15000, 'EX-32', true, '{}'),
  ('l5', 'g5', 1, '5010', '0000', 1000000, 'OP-23', true, '{}'), ('l6', 'g6', 1, '6710', '4010', 30000, 'OP-11', false, '{"studentId":"st1"}'),
  ('l7', 'g7', 1, '2010', '5010', 10000, 'EX-10', true, '{}'), ('l8', 'g8', 1, '9420', '5010', 20000, 'EX-32', true, '{}'),
  ('l10', 'g10', 1, '9420', '5010', 4000, 'EX-32', true, '{}');
insert into public.cash_doc_fixes (id, "docId", desk, status, year, no, "actDay", reason, before, after, "clientRef", "reqHash",
                                   "requestedBy", "requestedAt", "decidedBy", "decidedAt", "decidedByName") values
  ('fx1', 'g1', 'main', 'approved', 2027, 1, '2027-01-06', 'Statiya xato — hisob-faktura bo''yicha',
   '{"partyType":"counterparty","partyId":"cp1","partyName":"Sinov Ta''minotchi","basis":"Sinov xarid — hisob-faktura № 0-12","lines":[{"lineNo":1,"articleId":"EX-32","debit":"9420","amount":400000},{"lineNo":2,"articleId":"EX-49","debit":"9430","amount":200000}]}',
   '{"partyType":"counterparty","partyId":"cp1","partyName":"Sinov Ta''minotchi","basis":"Sinov xarid — hisob-faktura № 0-12","lines":[{"lineNo":1,"articleId":"EX-49","debit":"9430","amount":400000},{"lineNo":2,"articleId":"EX-49","debit":"9430","amount":200000}]}',
   'r-fx1', 'h', 'U_ACC', '2027-01-06 09:00+05', 'U_DIR', '2027-01-06 12:00+05', 'Sinov Direktor'),
  ('fx2', 'g1', 'main', 'approved', 2027, 2, '2027-01-06', 'Asos aniqlashtirildi',
   '{"partyType":"counterparty","partyId":"cp1","partyName":"Sinov Ta''minotchi","basis":"Sinov xarid — hisob-faktura № 0-12","lines":[{"lineNo":1,"articleId":"EX-49","debit":"9430","amount":400000},{"lineNo":2,"articleId":"EX-49","debit":"9430","amount":200000}]}',
   '{"partyType":"counterparty","partyId":"cp1","partyName":"Sinov Ta''minotchi","basis":"Hisob-faktura № 0-12, 04.01.2027","lines":[{"lineNo":1,"articleId":"EX-49","debit":"9430","amount":400000},{"lineNo":2,"articleId":"EX-49","debit":"9430","amount":200000}]}',
   'r-fx2', 'h', 'U_ACC', '2027-01-06 12:30+05', 'U_DIR', '2027-01-06 13:00+05', 'Sinov Direktor');
update public.fin_articles set active = false where id = 'EX-10';
insert into public.doc_counters (desk, series, year, "lastNo") values ('main', 'KO2', 2027, 10), ('main', 'KO1', 2027, 10);   -- hujjatdan keyin o'chirilgan statiya
set local session_replication_role = origin;
-- F4.5: oy qulfi endi oy yopilganini talab qiladi (app.fin_gl_close_ready — test-fin-gl-close.sql da tekshiriladi). Bu sinov F4.1 qulf
--   qoidalarini tekshiradi, shuning uchun tayyorlik shu tranzaksiya ichida «tayyor» deb almashtiriladi (oxirida ROLLBACK).
create or replace function app.fin_gl_close_ready(p_m text) returns jsonb language sql as $$ select '{"ready": true, "reasons": []}'::jsonb $$;
select zz.clock('2027-02-10 12:00+05');

-- ===================== (A) orqaga o'tkazish =====================
select zz.chk('A1 orqaga o''tkazish: 6 hujjat, 2 bekor, 1 QT, xatosiz',
  (select (v ->> 'posted') || '/' || (v ->> 'voided') || '/' || (v ->> 'fixes') || '/' || (v ->> 'duplicates') || '/' || (v ->> 'failedCount') || '/' || (v ->> 'start')
     from (select app.fin_gl_backpost() v) x), '^6/2/1/0/0/2027-01-01$');
select zz.chk('A2 KO-2: ikki statiya qatori, tomon C, kassa K',
  zz.ent(zz.src('cash_doc', 'g1')),
  '^auto 2027-01-05 \| 9420D400000:EX-32\{C=cp1\};5010K400000:EX-32\{K=main\};9430D200000:EX-49\{C=cp1\};5010K200000:EX-49\{K=main\}$');
select zz.chk('A3 KO-1: o''quvchi / faktura / oy tahlili; avans qo''llandi qatori (statiyasiz, T)',
  zz.ent(zz.src('cash_doc', 'g2')),
  '^auto 2027-01-05 \| 5010D70000:IN-01\{K=main\};4010K70000:IN-01\{INV=inv1,M=2027-01,S=st1\};6310D5000\{INV=inv1,M=2027-01,S=st1,T=credit_applied\};4010K5000\{INV=inv1,M=2027-01,S=st1,T=credit_applied\}$');
select zz.chk('A4 asos: hujjat raqami, sanasi, asosi',
  (select basis from public.gl_entries where id = zz.src('cash_doc', 'g1')), '^KO-2 №1/2027 \(05\.01\.2027\): Sinov xarid');
select zz.chk('A5 o''zaro hisob dalolatnomasi: xodim E, o''quvchi S',
  zz.ent(zz.src('cash_doc', 'g6')), '^auto 2027-01-05 \| 6710D30000:OP-11\{E=staff:s1,S=st1\};4010K30000:OP-11\{E=staff:s1,S=st1\}$');
select zz.chk('A6 boshlang''ich qoldiq dalolatnomasi va boshlanishdan oldingi hujjat — yozuvsiz',
  coalesce(zz.src('cash_doc', 'g5'), '-') || '/' || coalesce(zz.src('cash_doc', 'g3'), '-'), '^-/-$');
select zz.chk('A7 boshlanishdan oldingi hujjat boshlang''ich qoldiq tasdiqlangandan keyin bekor qilindi (06.01) — teskari yozuv',
  zz.ent(zz.src('cash_doc', 'g3', 'void')), '^auto 2027-01-06 \| 5010D300000:EX-32\{K=main\};9420K300000:EX-32\{C=cp1\}$');
select zz.chk('A7b boshlanishdan oldingi hujjat boshlang''ich qoldiq tasdiqlanishidan oldin bekor qilindi (03.01) — teskari yozuv yo''q (qoldiqda u allaqachon yo''q; audit 2026-12-15, GL-7)',
  coalesce(zz.src('cash_doc', 'g10', 'void'), '-') || '/' || coalesce(zz.src('cash_doc', 'g10'), '-'), '^-/-$');
select zz.chk('A8 shu kuni bekor qilingan hujjat — o''sha kunga qizil storno',
  zz.ent(zz.src('cash_doc', 'g4', 'void')) || ' ' || ((select "reversalOf" from public.gl_entries where id = zz.src('cash_doc', 'g4', 'void')) = zz.src('cash_doc', 'g4'))::text,
  '^storno 2027-01-05 \| 9420D-15000:EX-32\{C=cp1\};5010K-15000:EX-32\{K=main\} true$');
select zz.chk('A9 QT: Dt yangi hisobvaraq / Kt eski, dalolatnoma sanasi; statiya o''zgargani uchun naqd qatori ham (Dt 5010 eski / Kt 5010 yangi statiya — audit 2026-12-15, GL-6); faqat asos — yozuvsiz',
  zz.ent(zz.src('cash_fix', 'fx1')) || ' / ' || coalesce(zz.src('cash_fix', 'fx2'), '-'),
  '^auto 2027-01-06 \| 9430D400000:EX-49\{C=cp1\};9420K400000:EX-32\{C=cp1\};5010D400000:EX-32\{K=main\};5010K400000:EX-49\{K=main\} / -$');
select zz.chk('A9b QT dan keyin g1 ning 5010 qatorlari statiya bo''yicha: EX-32 = 0, EX-49 = −600 000 (pul oqimi yangi statiya bo''yicha; kassa qoldig''i o''zgarmaydi)',
  zz.q($x$select string_agg(a || '=' || s, ',' order by a) from (select l."articleId" as a, trim_scale(sum(l.debit - l.credit))::text as s
          from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
         where l.account = '5010' and ((e."sourceType" = 'cash_doc' and e."sourceId" = 'g1') or (e."sourceType" = 'cash_fix' and e."sourceId" in ('fx1', 'fx2')))
         group by 1) x$x$),
  '^EX-32=0,EX-49=-600000$');
select zz.chk('A10 nofaol bo''lib qolgan statiya — hujjatdan yozuv yoziladi',
  zz.ent(zz.src('cash_doc', 'g7')), '^auto 2027-01-05 \| 2010D10000:EX-10\{C=cp1\};5010K10000:EX-10\{K=main\}$');
select zz.chk('A11 raqamlar ketma-ket (1–9), sana tartibida',
  (select string_agg(no::text, ',' order by no) || ' ' || bool_and(ok)::text
     from (select no, day >= lag(day, 1, day) over (order by no) ok from public.gl_entries where year = 2027) x), '^1,2,3,4,5,6,7,8,9 true$');
select zz.chk('A12 takror ishga tushirish — yangi yozuv yo''q',
  (select (v ->> 'posted') || '/' || (v ->> 'voided') || '/' || (v ->> 'fixes') || '/' || (v ->> 'failedCount') from (select app.fin_gl_backpost() v) x)
  || ' ' || zz.q('select count(*) from public.gl_entries'), '^0/0/0/0 9$');
-- yozuvsiz qolgan hujjat (statiyasiz qator) — xato ro'yxatda, qolganlari yoziladi
set local session_replication_role = replica;
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyId", "partyName", basis, "noBasis",
                              "clientRef", "postedAt", "postedBy", "postedByName", "createdAt") values
  ('g9', 'main', 'KO2', 'out_expense', 'posted', 2027, 5, '2027-01-05', 'cd_main_2027-01-05', 5000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Statiyasiz', false, 'r-g9-0001', '2027-01-05 17:00+05', 'U_KAS', 'Sinov Kassir', '2027-01-05 16:55+05');
insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash) values ('l9', 'g9', 1, '9420', '5010', 5000, null, true);
set local session_replication_role = origin;
select zz.chk('A13 xato hodisa: ro''yxatda (hujjat, sabab), boshqalar buzilmaydi',
  (select (v ->> 'failedCount') || '/' || (v -> 'failed' -> 0 ->> 'id') || '/' || (v -> 'failed' -> 0 ->> 'hint') from (select app.fin_gl_backpost() v) x)
  || ' ' || zz.q('select count(*) from public.gl_entries'), '^1/g9/fin:gl_article 9$');
select zz.chk('A14 yozilmagan hujjatlar (buxgalter): 1 ta, g9',
  (select (j ->> 'count') || '/' || (j -> 'docs' -> 0 ->> 'id') from (select zz.js(zz.as('U_ACC', 'select public.fin_gl_doc_gaps()::text')) j) x), '^1/g9$');

-- ===================== (B) jonli =====================
set local session_replication_role = replica;
insert into public.cash_docs (id, desk, form, op, status, amount, "partyType", "partyId", "partyName", basis, "noBasis", "clientRef", "createdAt") values
  ('h1', 'main', 'KO2', 'out_expense', 'draft', 25000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Bugungi xarid', false, 'r-h1-0001', '2027-02-10 09:00+05'),
  ('h2', 'main', 'KO2', 'out_expense', 'draft', 7000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Statiyasiz xarid', false, 'r-h2-0001', '2027-02-10 09:05+05');
insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash) values
  ('lh1', 'h1', 1, '9420', '5010', 25000, 'EX-32', true), ('lh2', 'h2', 1, '9420', '5010', 7000, null, true);
set local session_replication_role = origin;
select zz.chk('B1 o''tkazish (kassa_doc_post) — o''sha tranzaksiyada yozuv, bugungi kassa kuni',
  zz.sys($x$select (app.kassa_doc_post('h1', 'U_KAS')).status$x$, true) || ' ' || zz.ent(zz.src('cash_doc', 'h1'))
  || ' ' || zz.q($x$select "createdByName" from public.gl_entries where "sourceType" = 'cash_doc' and "sourceId" = 'h1'$x$),
  '^posted auto 2027-02-10 \| 9420D25000:EX-32\{C=cp1\};5010K25000:EX-32\{K=main\} Sinov Kassir$');
select zz.chk('B2 bosh kitob yozuvi yozilmasa — hujjat ham o''tkazilmaydi',
  zz.sys($x$select (app.kassa_doc_post('h2', 'U_KAS')).status$x$, true) || ' / ' || (select status from public.cash_docs where id = 'h2')
  || ' / ' || coalesce(zz.src('cash_doc', 'h2'), '-'), '^ERR 22023 \[fin:gl_article\].* / draft / -$');
select zz.chk('B3 bekor qilish — o''sha kunga storno',
  zz.sys($x$update public.cash_docs set status = 'void', "voidedAt" = now(), "voidedBy" = 'U_KAS', "voidReason" = 'Sinov bekor' where id = 'h1' returning status$x$, true)
  || ' ' || zz.ent(zz.src('cash_doc', 'h1', 'void')),
  '^void storno 2027-02-10 \| 9420D-25000:EX-32\{C=cp1\};5010K-25000:EX-32\{K=main\}$');
select zz.chk('B4 storno asosi: «Storno №…: hujjat bekor qilindi — sabab»',
  (select basis from public.gl_entries where id = zz.src('cash_doc', 'h1', 'void')), '^Storno №[0-9]+/2027 \(10\.02\.2027\): hujjat bekor qilindi — Sinov bekor$');
-- QT tasdig'i (jonli): g8 1-qator EX-32 → EX-49, tomon «boshqa»
select zz.chk('B5a QT so''rovi yozildi', zz.sys($x$insert into public.cash_doc_fixes (id, "docId", desk, status, reason, before, after, "clientRef", "reqHash", "requestedBy", "requestedByName")
  values ('fx3', 'g8', 'main', 'pending', 'Statiya va oluvchi xato',
          '{"partyType":"counterparty","partyId":"cp1","partyName":"Sinov Ta''minotchi","basis":"Keyin tuzatiladi","lines":[{"lineNo":1,"articleId":"EX-32","debit":"9420","amount":20000}]}',
          '{"partyType":"other","partyId":null,"partyName":"Sinov Shaxs","basis":"Keyin tuzatiladi","lines":[{"lineNo":1,"articleId":"EX-49","debit":"9430","amount":20000}]}',
          'r-fx3', 'h', 'U_ACC', 'Sinov Buxgalter') returning id$x$, true), '^fx3$');
select zz.chk('B5 QT tasdiqlandi — tuzatish yozuvi (yangi tomon O, eski C)',
  zz.sys($x$update public.cash_doc_fixes set status = 'approved', year = 2027, no = 3, "actDay" = '2027-02-10', "decidedBy" = 'U_DIR', "decidedAt" = now(),
            "decidedByName" = 'Sinov Direktor' where id = 'fx3' returning status$x$, true) || ' ' || zz.ent(zz.src('cash_fix', 'fx3')),
  '^approved auto 2027-02-10 \| 9430D20000:EX-49\{O=Sinov Shaxs\};9420K20000:EX-32\{C=cp1\};5010D20000:EX-32\{K=main\};5010K20000:EX-49\{K=main\}$');
select zz.chk('B6 yanvar qulflandi (Direktor)',
  zz.as('U_DIR', $x$select (public.fin_gl_period_lock('2027-01', true, 'Sinov'))->>'ok'$x$), '^true$');
-- 05.01 kuni qayta ochilgan holat (Direktor kunni qayta ochadi; fevral kuni yopilgan)
set local session_replication_role = replica;
update public.cash_days set status = 'closed', "closedAt" = '2027-02-10 11:00+05', "closedBy" = 'U_KAS', closing = 1000000, counted = 1000000, hash = 'h2' where id = 'cd_main_2027-02-10';
update public.cash_days set status = 'open', closing = null where id = 'cd_main_2027-01-05';
set local session_replication_role = origin;
select zz.chk('B7 qulflangan oydagi hujjat bekor qilindi — bugungi teskari yozuv; QT yozuvi (fevral) — storno',
  zz.sys($x$update public.cash_docs set status = 'void', "voidedAt" = now(), "voidedBy" = 'U_KAS', "voidReason" = 'Kun qayta ochildi' where id = 'g8' returning status$x$, true)
  || ' ' || zz.ent(zz.src('cash_doc', 'g8', 'void')) || ' / ' || zz.ent(zz.src('cash_fix', 'fx3', 'void')),
  '^void reverse 2027-02-10 \| 9420K20000:EX-32\{C=cp1\};5010D20000:EX-32\{K=main\} / storno 2027-02-10 \| 9430D-20000:EX-49\{O=Sinov Shaxs\};9420K-20000:EX-32\{C=cp1\};5010D-20000:EX-32\{K=main\};5010K-20000:EX-49\{K=main\}$');
select zz.chk('B8 bosh kitobda g8 bo''yicha qoldiq nol (hujjat + QT + ikki storno)',
  (select string_agg(account || '=' || trim_scale(s), ',' order by account) from (
     select l.account, sum(l.debit - l.credit) s from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
      where (e."sourceType" = 'cash_doc' and e."sourceId" = 'g8') or (e."sourceType" = 'cash_fix' and e."sourceId" = 'fx3') group by 1) x),
  '^5010=0,9420=0,9430=0$');
select zz.chk('B9 jonli yozuvlardan keyin orqaga o''tkazish — yangisi yo''q (faqat g9 xatosi)',
  (select (v ->> 'posted') || '/' || (v ->> 'voided') || '/' || (v ->> 'fixes') || '/' || (v ->> 'failedCount') from (select app.fin_gl_backpost() v) x), '^0/0/0/1$');

-- ===================== (C) huquqlar =====================
select zz.chk('C1 orqaga o''tkazish RPC: buxgalter — yo''q, Direktor — bor, anon — yo''q',
  zz.as('U_ACC', 'select public.fin_gl_backpost()::text') || ' | ' || (zz.js(zz.as('U_DIR', 'select public.fin_gl_backpost()::text')) ->> 'failedCount')
  || ' | ' || zz.as(null, 'select public.fin_gl_backpost()::text'),
  '^ERR 42501 \[fin:gl_rights\].* \| 1 \| ERR 42501 .*permission denied');
select zz.chk('C2 yozilmagan hujjatlar: kassir — yo''q',
  zz.as('U_KAS', 'select public.fin_gl_doc_gaps()::text'), '^ERR 42501 \[fin:gl_rights\]');
select zz.chk('C3 ichki funksiyalar yopiq',
  zz.as('U_DIR', $x$select app.fin_gl_doc_post('g1')::text$x$) || ' | ' || zz.as('U_DIR', 'select app.fin_gl_backpost()::text'),
  '^ERR 42501 .*permission denied.* \| ERR 42501 .*permission denied');
select zz.chk('C4 qo''lda yozuvda nofaol statiya — rad (faqat hujjatdan avtomatik yozuvda qabul qilinadi)',
  zz.sys($x$select app.fin_gl_post('{"kind":"manual","day":"2027-02-10","basis":"Sinov qo''lda","lines":[{"account":"2010","debit":100,"articleId":"EX-10"},{"account":"5010","credit":100,"articleId":"EX-10"}]}'::jsonb, 'U_ACC')::text$x$),
  '^ERR 22023 \[fin:gl_article\]');
select zz.chk('C5 bosh kitob qatorlari balansli (hamma yozuv)',
  (select count(*) filter (where s <> 0)::text from (select sum(l.debit - l.credit) s from public.gl_lines l join public.gl_accounts a on a.code = l.account
                                                     where a.kind <> 'BT' group by l."entryId") x), '^0$');

-- ===================== (D) sinov kassasi (CT-20; audit 2026-12-15, GL-1) =====================
--   Kassir sinov kassasida mashq qiladi: «Boshqa kirim» 7 000, xarajat 3 000 (keyin QT), dekabrdagi hujjat fevralda bekor qilindi,
--   jonli xarajat 2 000 o'tkazilib bekor qilinadi — bosh kitobga hech biri yozilmaydi (hisobotlarga, Buxgalteriyaga kirmaydi).
set local session_replication_role = replica;
update public.cash_desks set "isTest" = true where id = 'sinov';
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, counted, hash, "closedBy", "closedAt", "openedAt") values
  ('cd_sinov_2026-12-20', 'sinov', '2026-12-20', 'closed', 10000, 0, 5000, 5000, 5000, 'hs0', 'U_KAS', '2026-12-20 18:00+05', '2026-12-20 08:00+05'),
  ('cd_sinov_2027-02-01', 'sinov', '2027-02-01', 'closed', 0, 7000, 3000, 4000, 4000, 'hs1', 'U_KAS', '2027-02-01 18:00+05', '2027-02-01 08:00+05');
insert into public.cash_days (id, desk, day, status, opening, "openedAt") values ('cd_sinov_2027-02-10', 'sinov', '2027-02-10', 'open', 4000, '2027-02-10 08:00+05');
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyId", "partyName", basis, "noBasis",
                              "clientRef", "postedAt", "postedBy", "postedByName", "createdAt") values
  ('s1', 'sinov', 'KO1', 'in_other', 'posted', 2027, 1, '2027-02-01', 'cd_sinov_2027-02-01', 7000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Sinov: boshqa kirim', false, 'r-s1-0001', '2027-02-01 10:00+05', 'U_KAS', 'Sinov Kassir', '2027-02-01 09:55+05'),
  ('s2', 'sinov', 'KO2', 'out_expense', 'posted', 2027, 1, '2027-02-01', 'cd_sinov_2027-02-01', 3000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Sinov: xarajat', false, 'r-s2-0001', '2027-02-01 11:00+05', 'U_KAS', 'Sinov Kassir', '2027-02-01 10:55+05'),
  ('s3', 'sinov', 'KO2', 'out_expense', 'void', 2026, 1, '2026-12-20', 'cd_sinov_2026-12-20', 5000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Sinov: dekabr', false, 'r-s3-0001', '2026-12-20 11:00+05', 'U_KAS', 'Sinov Kassir', '2026-12-20 10:55+05');
update public.cash_docs set "voidedAt" = '2027-02-02 10:00+05', "voidedBy" = 'U_KAS', "voidReason" = 'Sinov bekor' where id = 's3';
insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash, analytics) values
  ('ls1', 's1', 1, '5010', '9390', 7000, 'IN-06', true, '{}'), ('ls2', 's2', 1, '9420', '5010', 3000, 'EX-32', true, '{}'),
  ('ls3', 's3', 1, '9420', '5010', 5000, 'EX-32', true, '{}');
insert into public.cash_doc_fixes (id, "docId", desk, status, year, no, "actDay", reason, before, after, "clientRef", "reqHash",
                                   "requestedBy", "requestedAt", "decidedBy", "decidedAt", "decidedByName") values
  ('fx9', 's2', 'sinov', 'approved', 2027, 1, '2027-02-03', 'Sinov: statiya',
   '{"partyType":"counterparty","partyId":"cp1","partyName":"Sinov Ta''minotchi","basis":"Sinov: xarajat","lines":[{"lineNo":1,"articleId":"EX-32","debit":"9420","amount":3000}]}',
   '{"partyType":"counterparty","partyId":"cp1","partyName":"Sinov Ta''minotchi","basis":"Sinov: xarajat","lines":[{"lineNo":1,"articleId":"EX-49","debit":"9430","amount":3000}]}',
   'r-fx9', 'h', 'U_ACC', '2027-02-03 09:00+05', 'U_DIR', '2027-02-03 12:00+05', 'Sinov Direktor');
insert into public.cash_docs (id, desk, form, op, status, amount, "partyType", "partyId", "partyName", basis, "noBasis", "clientRef", "createdAt") values
  ('s4', 'sinov', 'KO2', 'out_expense', 'draft', 2000, 'counterparty', 'cp1', 'Sinov Ta''minotchi', 'Sinov: jonli xarajat', false, 'r-s4-0001', '2027-02-10 09:10+05');
insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash) values ('ls4', 's4', 1, '9420', '5010', 2000, 'EX-32', true);
insert into public.doc_counters (desk, series, year, "lastNo") values ('sinov', 'KO2', 2027, 10), ('sinov', 'KO1', 2027, 10);
set local session_replication_role = origin;
-- MC-1 «docs» bandi (oy yopish; kassa ro'yxati buxgalter nomidan o'qiladi)
create or replace function zz.mc1docs(p_m text) returns text language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', 'U_ACC', 'role', 'authenticated')::text, true);
  select i ->> 'n' into r from jsonb_array_elements(app.fin_gl_close_mc1(p_m)) i where i ->> 'code' = 'docs';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
select zz.chk('D1 sinov kassasi: orqaga o''tkazish uning hujjatlarini, bekor qilinganini va QT sini yozmaydi; bosh kitobda sinov kaliti yo''q; «yozilmagan hujjatlar»da yo''q',
  (select (v ->> 'posted') || '/' || (v ->> 'voided') || '/' || (v ->> 'fixes') || '/' || (v ->> 'failedCount') from (select app.fin_gl_backpost() v) x)
  || ' ' || zz.q($x$select count(*) from public.gl_entries where "sourceId" in ('s1', 's2', 's3', 'fx9')$x$)
  || ' ' || zz.q($x$select count(*) from public.gl_lines where analytics ->> 'K' = 'sinov'$x$)
  || ' ' || (select (j ->> 'count') || '/' || (j -> 'docs' -> 0 ->> 'id') from (select zz.js(zz.as('U_ACC', 'select public.fin_gl_doc_gaps()::text')) j) x),
  '^0/0/0/1 0 0 1/g9$');
select zz.chk('D2 jonli: sinov kassasida o''tkazish va bekor qilish — bosh kitobga yozilmaydi; MC-1 «docs» ularni sanamaydi (faqat g9 — statiyasiz, A13)',
  zz.sys($x$select (app.kassa_doc_post('s4', 'U_KAS')).status$x$, true)
  || ' ' || zz.sys($x$update public.cash_docs set status = 'void', "voidedAt" = now(), "voidedBy" = 'U_KAS', "voidReason" = 'Sinov bekor' where id = 's4' returning status$x$, true)
  || ' ' || zz.q($x$select count(*) from public.gl_entries where "sourceId" = 's4'$x$)
  || ' ' || zz.mc1docs('2027-02'),
  '^posted void 0 1$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
