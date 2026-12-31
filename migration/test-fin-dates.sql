-- =====================================================================
-- test-fin-dates.sql — moliya rejasi F3.1 sinovi: YAKUNLANGAN SANA va SANALI QAYTARISH.
--   (A) payments."receivedAt" / "reversedAt" — faqat trigger qo'yadi (app.pay_recv_calc / app.pay_rev_calc), BIR MARTA: yarim tundan o'tgan
--       Click (23:59:50 prepare, 00:00:10 complete) — kassa kuni tushgan kun (app.pay_rday); Uzum confirm → reverse — "reversedAt";
--       qaytarib berilgan ('refunded') — "reversedAt" bor, hisobot qoidasi o'zgarmagan; bekor ('canceled' — tushmagan yoki Direktor bekor
--       qilgan biriktirilmagan to'lov) va tasdiqlanmasdan qaytarilgan Uzum — qaytarish emas; eski qatorlar ("receivedAt" / "reversedAt"
--       bo'sh) keyin yozilsa ham sanasi qo'yilmaydi — kuni ko'chmaydi, eski qaytarilgan avvalgidek hisobga kirmaydi; server / Direktor
--       REST yuborgan qiymat — e'tiborsiz / rad; Direktor REST orqali kassa kunini (qo'lda «Sana» bilan) ko'chira olmaydi.
--   (B) hisobotlar: app.fin_receipts — tushum o'z kunida, provayder qaytarishi qaytarilgan kunida manfiy (sof summa); director_daily —
--       'payments' (son — tushganlar, summa — sof, 'reversed'), 'late', 'since' (oldingi hisobotdan keyin tushgan va qaytarilgan);
--       qo'lda to'lov — kassir tanlagan «Sana» o'zgarmagan; Sheets: «To'lovlar» (kassa kuni, tushum, provayder qaytargan kun) va
--       «Oylik hisobot»dagi «Kassaga tushgan (jami)» = fin_receipts oylari.
--   (K) faqat kassa moduli bor zanjirda (dev bayrog'i bilan qurilgan): RP-09 (fin_matrix) — tushgan va qaytarilgan oylar; davr qulfi — yopilgan kun bilan
--       chegaradagi to'lovni biriktirish va kassadan qaytarish so'rovi (tushgan kun ochiq — ruxsat, yopilgan kunda tushgan — fin:locked);
--       kassa kun varag'i kanallari (rev / revAmount); oy oxiri ro'yxatidagi biriktirilmagan tushumlar; davr surati (biriktirilmagan — tushgan kun).
--   Server yozuvi — JWT'siz (app.is_system), mijoz chaqiruvi — haqiqiy rol bilan (authenticated + JWT sub). Vaqt — sinov soati
--   (app.fin_clock; faqat fx_* / *sinov* / *test* bazada). Ma'lumot to'qima.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin (ikkala zanjirda — jonli va dev; (K) bloki
--   kassa jadvali bo'lsa o'zi qo'shiladi):
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-dates.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.payments) then
    raise exception 'test-fin-dates.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
select to_regclass('public.cash_docs') is not null as kassa \gset
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; else execute 'set local role authenticated'; end if;
  begin
    execute p_q into r;
  exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- to'lov ustuni (to_jsonb orqali — tuzatishsiz bazada ham FAIL, xato emas); vaqt — Toshkent «DD HH24:MI:SS»
create or replace function zz.ts(p_id text, p_col text) returns text language sql as $$
  select coalesce(to_char((to_jsonb(p) ->> p_col)::timestamptz at time zone 'Asia/Tashkent', 'MM-DD HH24:MI:SS'), 'NULL')
    from public.payments p where p.id = p_id $$;
-- fin_receipts qatorlari (shu to'lovlar bo'yicha): «id kun summa», tartib bilan
create or replace function zz.rc(p_from date, p_to date, p_ids text[]) returns text language sql as $$
  select coalesce(string_agg(r.id || ' ' || to_char(r.day, 'MM-DD') || ' ' || trim_scale(r.amount), ', ' order by r.day, r.id, r.amount), '-')
    from app.fin_receipts(p_from, p_to) r where r.id = any(p_ids) $$;
create or replace function zz.daily(p_day text) returns jsonb language sql as $$
  select (zz.as('U_DIR', format('select public.director_daily(%L)::text', p_day)))::jsonb $$;
-- Sheets «To'lovlar» varag'i: shu to'lov qatoridagi ustunlar (sarlavha nomi bo'yicha), «|» bilan
create or replace function zz.shp(p_id text, p_cols text[]) returns text language sql as $$
  with t as (select app.sheets_tab_payments(null, null, null) j),
       r as (select x from t, jsonb_array_elements(t.j -> 'rows') x where x ->> 0 = p_id)
  select string_agg(coalesce(r.x ->> (select (o - 1)::int from t, jsonb_array_elements_text(t.j -> 'header') with ordinality h(n, o) where h.n = c), 'null'), '|' order by k)
    from r, unnest(p_cols) with ordinality u(c, k) $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active','[]'), ('U_FM','f@example.org','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@example.org','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('IQ-0401','IQ-0401','Sinov Bir',5,'A','uz','',1,'[]'), ('IQ-0402','IQ-0402','Sinov Ikki',5,'A','uz','',2,'[]');
-- eski (F3.1 dan oldin) qaytarilgan Uzum to'lovi: ustunlar bo'sh
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values
  ('uz_old', 'IQ-0401', 'uzum', 70000, 'reversed', '{}', true, '2026-11-20 10:00+05');
-- eski tushum qatori (audit-11 dan oldin — "receivedAt" bo'sh)
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values
  ('p_leg', 'IQ-0401', 'bank', 30000, 'applied', '{}', true, '2026-11-20 10:00+05');
-- eski qaytarilgan, lekin "receivedAt" bor (audit-11 dan keyin tushgan, F3.1 dan oldin qaytarilgan) — qo'lda qaytarish belgisi bilan
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt", "receivedAt") values
  ('uz_old2', 'IQ-0402', 'uzum', 90000, 'reversed', '{"needsManualReverse":true}', true, '2026-11-25 10:00+05', '2026-11-25 10:00:05+05');
-- kunlik hisobot jurnali: 30-noyabr va 2-dekabr 19:00 da yuborilgan (keyingisi — 1-dekabr / 4-dekabr; 'since' oralig'i)
insert into public.sms_log (id, type, status, channel, phone, "createdAt") values
  ('daily__2026-11-30__L1', 'daily', 'sent', 'telegram', '', '2026-11-30 19:00:00+05'),
  ('daily__2026-12-02__L1', 'daily', 'sent', 'telegram', '', '2026-12-02 19:00:00+05');
set local session_replication_role = origin;

-- ===== (A) vaqt ustunlari — server yozuvi (JWT'siz), sinov soati bilan, xronologik tartibda =====
-- 30-noyabr: Uzum to'lovi tushdi (keyin 1-dekabrda qaytariladi — oy chegarasi); biriktirilmagan Click — o'sha kuni tushgan
select zz.clock('2026-11-30 10:00+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values
  ('uz_n', 'IQ-0401', 'uzum', 150000, 'created', '{}', true, '2026-11-30 10:00+05');
select zz.clock('2026-11-30 10:00:05+05');
update public.payments set status = 'confirmed' where id = 'uz_n';
select zz.clock('2026-11-30 20:00+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt", "payerName") values
  ('un_p', '', 'click', 120000, 'unmatched', '{"mode":"freeform","via":"notfound"}', false, '2026-11-30 20:00+05', 'Sinov Tolovchi');
-- 30-noyabr 23:59:50 prepare, 1-dekabr 00:00:10 complete (biriktirilmagan) — yarim tundan o'tgan
select zz.clock('2026-11-30 23:59:50+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt", "payerName") values
  ('click_a', '', 'click', 100000, 'prepared', '{"mode":"freeform"}', false, '2026-11-30 23:59:50+05', 'Sinov Ota');
select zz.chk('A01 prepare — tushum emas: "receivedAt" bo''sh, 30-noyabr tushumlarida yo''q',
  zz.ts('click_a', 'receivedAt') || ' | ' || zz.rc('2026-11-30', '2026-11-30', array['click_a']), '^NULL \| -$');
select zz.clock('2026-12-01 00:00:10+05');
update public.payments set status = 'unmatched', raw = raw || '{"via":"notfound"}' where id = 'click_a';
select zz.chk('A02 complete (00:00:10) — "receivedAt" = tushgan payt, "createdAt" o''zgarmagan; kassa kuni — 1-dekabr (prepare kuni — 30-noyabr)',
  zz.ts('click_a', 'receivedAt') || ' ' || zz.ts('click_a', 'createdAt') || ' | '
  || (select to_char(app.pay_day(p."createdAt", p.raw), 'MM-DD') || '→' || to_char(app.pay_rday(p."createdAt", p."receivedAt", p.raw), 'MM-DD')
        from public.payments p where p.id = 'click_a'),
  '^12-01 00:00:10 11-30 23:59:50 \| 11-30→12-01$');
select zz.chk('A03 fin_receipts: 30-noyabrda yo''q, 1-dekabrda bor (yakunlangan kun)',
  zz.rc('2026-11-30', '2026-11-30', array['click_a']) || ' | ' || zz.rc('2026-12-01', '2026-12-01', array['click_a']), '^- \| click_a 12-01 100000$');
-- 1-dekabr 09:00: 30-noyabrda tushgan Uzum qaytarildi
select zz.clock('2026-12-01 09:00+05');
update public.payments set status = 'reversed' where id = 'uz_n';
select zz.chk('A04 provayder qaytardi: "reversedAt" = qaytarilgan payt, "receivedAt" o''zgarmagan',
  zz.ts('uz_n', 'receivedAt') || ' / ' || zz.ts('uz_n', 'reversedAt'), '^11-30 10:00:05 / 12-01 09:00:00$');
select zz.chk('A05 sanali qaytarish: 30-noyabrda +150 000 qoladi, 1-dekabrda −150 000; davr bo''yicha sof 0',
  zz.rc('2026-11-30', '2026-11-30', array['uz_n']) || ' | ' || zz.rc('2026-12-01', '2026-12-01', array['uz_n']) || ' | '
  || (select trim_scale(sum(r.amount))::text from app.fin_receipts('2026-11-01', '2026-12-31') r where r.id = 'uz_n'),
  '^uz_n 11-30 150000 \| uz_n 12-01 -150000 \| 0$');
-- 2-dekabr: Uzum tushdi (3-dekabrda qaytariladi); biriktirilmagan Click (3-dekabrda qaytarib beriladi); Click bekor qilindi
select zz.clock('2026-12-02 10:00+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values
  ('uz_b', 'IQ-0402', 'uzum', 200000, 'created', '{}', true, '2026-12-02 10:00+05');
select zz.clock('2026-12-02 10:00:05+05');
update public.payments set status = 'confirmed' where id = 'uz_b';
select zz.clock('2026-12-02 12:00+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt", "payerName") values
  ('un_c', '', 'click', 300000, 'unmatched', '{"mode":"freeform"}', false, '2026-12-02 12:00+05', 'Sinov Begona');
select zz.clock('2026-12-02 12:30+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt", "payerName") values
  ('un_x', '', 'click', 25000, 'unmatched', '{"mode":"freeform"}', false, '2026-12-02 12:30+05', 'Sinov Tolovchi');
select zz.clock('2026-12-02 12:40+05');
select zz.chk('A06 Direktor biriktirilmagan (tushgan) to''lovni bekor qildi — qaytarish emas: "reversedAt" bo''sh, tushumdan chiqadi (manfiy qator yo''q)',
  zz.as('U_DIR', $q$with x as (update public.payments set status = 'canceled' where id = 'un_x' returning 1) select count(*)::text from x$q$)
  || ' | ' || zz.ts('un_x', 'receivedAt') || ' ' || zz.ts('un_x', 'reversedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['un_x']),
  '^1 \| 12-02 12:30:00 NULL \| -$');
select zz.clock('2026-12-02 13:00+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values
  ('click_d', '', 'click', 50000, 'prepared', '{"mode":"freeform"}', false, '2026-12-02 13:00+05');
select zz.clock('2026-12-02 13:05+05');
update public.payments set status = 'canceled' where id = 'click_d';
select zz.chk('A07 bekor qilingan (prepare → canceled) — tushmagan: ikkala ustun bo''sh, tushumda yo''q',
  zz.ts('click_d', 'receivedAt') || ' ' || zz.ts('click_d', 'reversedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['click_d']), '^NULL NULL \| -$');
select zz.clock('2026-12-02 14:00+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values
  ('uz_c', 'IQ-0401', 'uzum', 60000, 'created', '{}', true, '2026-12-02 14:00+05');
select zz.clock('2026-12-02 14:05+05');
update public.payments set status = 'reversed' where id = 'uz_c';
select zz.chk('A08 Uzum tasdiqlanmasdan qaytarildi (created → reversed) — tushmagan: "reversedAt" bo''sh, manfiy qator yo''q',
  zz.ts('uz_c', 'receivedAt') || ' ' || zz.ts('uz_c', 'reversedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['uz_c']), '^NULL NULL \| -$');
-- to'lov serveri yozuvi — upsert (server/sb-admin.js: INSERT … ON CONFLICT (id) DO UPDATE, faqat yuborilgan ustunlar): create → confirm → reverse
select zz.clock('2026-12-02 14:10+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt")
  values ('uz_u', 'IQ-0402', 'uzum', 60000, 'created', '{}', true, '2026-12-02 14:10+05')   -- server "createdAt"ni o'z soati bilan yuboradi
  on conflict (id) do update set "studentId" = excluded."studentId", provider = excluded.provider, amount = excluded.amount, status = excluded.status,
                                 raw = excluded.raw, matched = excluded.matched, "createdAt" = excluded."createdAt";
select zz.clock('2026-12-02 14:10:05+05');
insert into public.payments (id, status) values ('uz_u', 'confirmed') on conflict (id) do update set status = excluded.status;
select zz.clock('2026-12-02 14:20+05');
insert into public.payments (id, status, raw) values ('uz_u', 'reversed', '{"needsManualReverse":true}')
  on conflict (id) do update set status = excluded.status, raw = excluded.raw;
select zz.chk('A09 server upsert yo''li (create → confirm → reverse): "receivedAt" — tasdiq payti, "reversedAt" — qaytarish payti; o''sha kuni + va −',
  zz.ts('uz_u', 'createdAt') || ' ' || zz.ts('uz_u', 'receivedAt') || ' ' || zz.ts('uz_u', 'reversedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['uz_u']),
  '^12-02 14:10:00 12-02 14:10:05 12-02 14:20:00 \| uz_u 12-02 -60000, uz_u 12-02 60000$');
-- 2-dekabr 23:59:50 prepare, 3-dekabr 00:00:10 complete — biriktirilgan Click (oldingi hisobotdan keyin tushgan; 'since' kuni)
select zz.clock('2026-12-02 23:59:50+05');
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values
  ('click_f', 'IQ-0402', 'click', 40000, 'prepared', '{}', true, '2026-12-02 23:59:50+05');
select zz.clock('2026-12-03 00:00:10+05');
update public.payments set status = 'applied' where id = 'click_f';
select zz.chk('A10 biriktirilgan Click yarim tundan o''tib yakunlandi: kassa kuni — 3-dekabr',
  zz.rc('2026-12-02', '2026-12-03', array['click_f']), '^click_f 12-03 40000$');
\if :kassa
-- kassa: 3-dekabrdan ishga tushadi (kun varag'i — kanallar sinovi uchun)
select zz.clock('2026-12-03 08:00+05');
select left(zz.as('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":"2026-12-03","t1":1000000,"l1":200000,"cashLimit":5000000,"orgCashMax":1000000000}')::text$q$), 0)
    || left(zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":1000000,"startDay":"2026-12-03"}')::text$q$), 0) as kassa_start \gset
select zz.clock('2026-12-03 09:00+05');
select zz.as('U_KAS', $q$select public.kassa_receipt('{"op":"in_other","amount":50000,"partyType":"other","partyName":"Sinov Shaxs","articleId":"IN-06","basis":"Tilxat, 03.12.2026","note":"Kitob uchun","fiscalNo":"FD-3101","clientRef":"c-f31-0001"}')::text$q$) as kassa_rec \gset
\endif
-- 3-dekabr: Uzum qaytarildi; biriktirilmagan Click qaytarib berildi (server yozuvi — hisobot qoidasi o'zgarmagan)
select zz.clock('2026-12-03 11:00+05');
update public.payments set status = 'reversed' where id = 'uz_b';
select zz.clock('2026-12-03 12:00+05');
update public.payments set status = 'refunded' where id = 'un_c';
select zz.chk('A11 qaytarib berilgan (refunded): "reversedAt" yoziladi; tushum qoidasi o''zgarmagan — 2-dekabrda ham, 3-dekabrda ham qator yo''q',
  zz.ts('un_c', 'receivedAt') || ' / ' || zz.ts('un_c', 'reversedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['un_c']),
  '^12-02 12:00:00 / 12-03 12:00:00 \| -$');
select zz.chk('A12 eski qaytarilgan qator ("reversedAt" bo''sh) — avvalgidek: hech qaysi kunda yo''q',
  zz.rc('2026-11-01', '2026-12-31', array['uz_old']), '^-$');
-- BIR MARTA: keyingi yozuvlar (izoh, holat qaytishi) va server yuborgan qiymat — o'zgartirmaydi
select zz.clock('2026-12-03 15:00+05');
update public.payments set raw = raw || '{"note":"tekshirildi"}', "reversedAt" = '2026-01-01 00:00+05', "receivedAt" = '2026-01-01 00:00+05' where id = 'uz_b';
update public.payments set "reversedAt" = '2026-01-01 00:00+05', raw = raw || '{"x":1}' where id = 'click_a';
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt", "reversedAt", "receivedAt") values
  ('p_ins', 'IQ-0401', 'bank', 1000, 'pending', '{}', true, '2026-12-03 15:00+05', '2026-01-01 00:00+05', '2026-01-01 00:00+05');
select zz.chk('A13 bir marta va faqat trigger: server yuborgan "receivedAt" / "reversedAt" e''tiborsiz (uz_b, click_a, yangi qator)',
  zz.ts('uz_b', 'receivedAt') || ' ' || zz.ts('uz_b', 'reversedAt') || ' | ' || zz.ts('click_a', 'reversedAt') || ' | '
  || zz.ts('p_ins', 'receivedAt') || ' ' || zz.ts('p_ins', 'reversedAt'),
  '^12-02 10:00:05 12-03 11:00:00 \| NULL \| NULL NULL$');
update public.payments set raw = raw || '{"manualReverseDone":true}' where id = 'uz_old2';
update public.payments set raw = raw || '{"note":"eski"}' where id = 'p_leg';
select zz.chk('A14 eski tushum qatori ("receivedAt" bo''sh) keyin yozilsa — tushgan payt qo''yilmaydi, kassa kuni ko''chmaydi (20-noyabr)',
  zz.ts('p_leg', 'receivedAt') || ' | ' || zz.rc('2026-11-01', '2026-12-31', array['p_leg']), '^NULL \| p_leg 11-20 30000$');
select zz.chk('A15 eski qaytarilgan qator ("receivedAt" bor, "reversedAt" bo''sh) keyin yozilsa (holat o''zgarmagan) — qaytarish sanasi qo''yilmaydi, hisobga kirmaydi',
  zz.ts('uz_old2', 'receivedAt') || ' ' || zz.ts('uz_old2', 'reversedAt') || ' | ' || zz.rc('2026-11-01', '2026-12-31', array['uz_old2']), '^11-25 10:00:05 NULL \| -$');
select zz.chk('A16 Direktor REST orqali kassa kunini ko''chira olmaydi: yarim tundan o''tgan Click (1-dekabr) ga qo''lda «Sana» 30-noyabr — rad; kunsiz izoh — mumkin',
  zz.as('U_DIR', $q$with x as (update public.payments set raw = raw || '{"manual":true,"date":"2026-11-30"}' where id = 'click_a' returning 1) select count(*)::text from x$q$)
  || ' | ' || zz.as('U_DIR', $q$with x as (update public.payments set raw = raw || '{"note":"tekshirildi"}' where id = 'click_a' returning 1) select count(*)::text from x$q$),
  '^ERR 42501 .* \| 1$');
select zz.chk('A17 Direktor REST orqali "reversedAt"ni yoza olmaydi (pay_direct_guard — pul ustuni)',
  zz.as('U_DIR', $q$with x as (update public.payments set "reversedAt" = now() where id = 'uz_b' returning 1) select count(*)::text from x$q$), '^ERR 42501');
-- holat qaytsa (xato tuzatish) — "reversedAt" saqlanadi, lekin to'lov endi qaytarilgan emas: manfiy qator yo'q, tushum o'z kunida
update public.payments set status = 'confirmed' where id = 'uz_b';
select zz.chk('A18 holat qaytdi (reversed → confirmed): "reversedAt" saqlangan; manfiy qator yo''q, 2-dekabrda +200 000',
  zz.ts('uz_b', 'reversedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['uz_b']), '^12-03 11:00:00 \| uz_b 12-02 200000$');
select zz.chk('A19 holat qaytgan to''lov (reversedAt saqlangan, holati tasdiqlangan) — Sheets «To''lovlar»da tushum, qaytarilgan kun yo''q',
  zz.shp('uz_b', array['Tushumga kiradimi', 'Provayder qaytargan kun']), '^Ha\|null$');
update public.payments set status = 'reversed' where id = 'uz_b';
select zz.chk('A20 yana qaytarildi — sana birinchi qaytarishniki (bir marta): 2-dekabr +200 000, 3-dekabr −200 000',
  zz.ts('uz_b', 'reversedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['uz_b']), '^12-03 11:00:00 \| uz_b 12-02 200000, uz_b 12-03 -200000$');
-- qo'lda (bank) to'lov — Moliya menejeri, kassir tanlagan «Sana» 1-dekabr (kiritilgan kun — 3-dekabr)
select zz.clock('2026-12-03 16:00+05');
select zz.as('U_FM', $q$select public.record_manual_payment('man_fd_b1', 'IQ-0402', 80000, 'bank', '2026-12-01', '', '', 'Sinov Ota', null, null)::text$q$) as man1 \gset
select zz.chk('A21 qo''lda to''lov: "receivedAt" = kiritilgan payt (3-dekabr 16:00); kassa kuni — tanlangan «Sana» (1-dekabr), o''zgarmagan',
  zz.ts('man_fd_b1', 'receivedAt') || ' | ' || zz.rc('2026-12-01', '2026-12-31', array['man_fd_b1']), '^12-03 16:00:00 \| man_fd_b1 12-01 80000$');

-- ===== (B) hisobotlar =====
select zz.chk('B01 fin_receipts 1-dekabr: Click (yakunlangan kuni), Uzum qaytarishi (−), qo''lda to''lov (tanlangan sana) — sof 30 000',
  zz.rc('2026-12-01', '2026-12-01', array['click_a', 'uz_n', 'uz_b', 'un_c', 'man_fd_b1', 'un_p']) || ' | '
  || (select trim_scale(coalesce(sum(r.amount), 0))::text from app.fin_receipts('2026-12-01', '2026-12-01') r),
  '^click_a 12-01 100000, man_fd_b1 12-01 80000, uz_n 12-01 -150000 \| 30000$');
select zz.chk('B02 director_daily 1-dekabr: 2 ta tushum, sof 30 000; provayder qaytargan 1 ta 150 000; Click 100 000, Uzum −150 000; yarim tundan o''tgan Click — «orqa sana bilan» emas',
  (select (d -> 'payments' ->> 'count') || ' ' || (d -> 'payments' ->> 'sum') || ' | ' || (d -> 'payments' -> 'reversed' ->> 'count') || ' '
          || (d -> 'payments' -> 'reversed' ->> 'sum') || ' | ' || (d -> 'payments' -> 'byProvider' ->> 'click') || ' ' || (d -> 'payments' -> 'byProvider' ->> 'uzum')
          || ' | ' || (d -> 'late' ->> 'count')
     from (select zz.daily('2026-12-01') d) x),
  '^2 30000 \| 1 150000 \| 100000 -150000 \| 0$');
select zz.chk('B03 director_daily 1-dekabr ''since'' (30-noyabr 19:00 dan): biriktirilmagan Click 120 000; 23:59:50 da boshlanib 00:00:10 da tushgani — bugungi ''payments''da, bu yerda yo''q',
  (select (d -> 'since' ->> 'count') || ' ' || (d -> 'since' ->> 'sum') || ' ' || (d -> 'since' -> 'reversed' ->> 'count') from (select zz.daily('2026-12-01') d) x),
  '^1 120000 0$');
select zz.chk('B04 director_daily 3-dekabr: tushum — yarim tundan o''tgan Click 40 000, Uzum qaytarishi −200 000 (refunded — qatorsiz); «orqa sana bilan» — qo''lda to''lov (1-dekabr uchun) 80 000',
  (select (d -> 'payments' ->> 'count') || ' ' || (d -> 'payments' ->> 'sum') || ' | ' || (d -> 'payments' -> 'reversed' ->> 'count') || ' '
          || (d -> 'payments' -> 'reversed' ->> 'sum') || ' | ' || (d -> 'late' ->> 'count') || ' ' || (d -> 'late' ->> 'sum')
     from (select zz.daily('2026-12-03') d) x),
  '^1 -160000 \| 1 200000 \| 1 80000$');
select zz.chk('B05 director_daily 30-noyabr: Uzum (keyin qaytarilgan) va biriktirilmagan Click — tushgan kunida, 2 ta 270 000',
  (select (d -> 'payments' ->> 'count') || ' ' || (d -> 'payments' ->> 'sum') || ' ' || (d -> 'payments' -> 'reversed' ->> 'count') from (select zz.daily('2026-11-30') d) x),
  '^2 270000 0$');
select zz.chk('B06 director_daily 4-dekabr ''since'' (2-dekabr 19:00 dan): qo''lda to''lov +80 000 (1-dekabr uchun), yarim tundan o''tgan Click +40 000 va Uzum qaytarishi −200 000 (3-dekabr); 1-dekabrdagi qaytarish — oldingi hisobotgacha, yo''q',
  (select (d -> 'since' ->> 'count') || ' ' || (d -> 'since' ->> 'sum') || ' | ' || (d -> 'since' -> 'reversed' ->> 'count') || ' ' || (d -> 'since' -> 'reversed' ->> 'sum')
          || ' | ' || (select string_agg((b ->> 'day') || ':' || (b ->> 'count') || ':' || (b ->> 'sum'), ',' order by b ->> 'day') from jsonb_array_elements(d -> 'since' -> 'byDay') b)
     from (select zz.daily('2026-12-04') d) x),
  '^2 -80000 \| 1 200000 \| 2026-12-01:1:80000,2026-12-03:1:-160000$');
select zz.chk('B07 director_daily 3-dekabr ''since'' (2-dekabr 19:00 dan, 3-dekabr boshigacha): tushum ham, qaytarish ham yo''q',
  (select (d -> 'since' ->> 'count') || ' ' || (d -> 'since' ->> 'sum') || ' ' || (d -> 'since' -> 'reversed' ->> 'count') from (select zz.daily('2026-12-03') d) x),
  '^0 0 0$');
select zz.chk('B08 Sheets «To''lovlar»: kassa kuni — yakunlangan kun; provayder qaytargani — «Ha» va qaytarilgan kun; eski qaytarilgan — «Yo''q», kunsiz',
  zz.shp('click_a', array['Sana (kassa kuni)', 'Tushumga kiradimi', 'Provayder qaytargan kun']) || ' / '
  || zz.shp('uz_n', array['Sana (kassa kuni)', 'Holati', 'Tushumga kiradimi', 'Provayder qaytargan kun']) || ' / '
  || zz.shp('uz_old', array['Tushumga kiradimi', 'Provayder qaytargan kun']) || ' / ' || zz.shp('un_c', array['Tushumga kiradimi', 'Provayder qaytargan kun']),
  '^2026-12-01\|Ha\|null / 2026-11-30\|Qaytarilgan \(bekor\)\|Ha\|2026-12-01 / Yo''q\|null / Yo''q\|null$');
select zz.chk('B09 biriktirilmagan: eng eskisi — tushgan kun (30-noyabr); yarim tundan o''tgani 1-dekabr',
  (select (d ->> 'unmatched') || ' ' || (d ->> 'unmatchedSince') from (select zz.daily('2026-12-03') d) x), '^2 2026-11-30$');
select zz.chk('B10 Sheets oylik varag''i: «Kassaga tushgan (jami)» = fin_receipts oylari (noyabr 300 000, dekabr 70 000 — fin_receipts bilan bir xil)',
  (with m as (select app.sheets_tab_monthly(null) j),
        h as (select (select o - 1 from jsonb_array_elements_text(m.j -> 'header') with ordinality h(n, o) where h.n = 'Kassaga tushgan (jami)') as k, m.j from m)
   select string_agg((r ->> 0) || '=' || trim_scale((r ->> h.k::int)::numeric)
                     || case when trim_scale((r ->> h.k::int)::numeric) = (select trim_scale(coalesce(sum(x.amount), 0)) from app.fin_receipts(to_date(r ->> 0, 'YYYY-MM'), (to_date(r ->> 0, 'YYYY-MM') + interval '1 month')::date - 1) x)
                            then '' else ' FARQ' end, ' ' order by r ->> 0)
     from h, jsonb_array_elements(h.j -> 'rows') r where r ->> 0 in ('2026-11', '2026-12')),
  '^2026-11=300000 2026-12=70000$');

\if :kassa
-- ===== (K) kassa moduli (dev zanjiri) =====
select zz.chk('K01 RP-09 (2026 kalendar): onlayn IN-01 — noyabr +150 000 (Uzum tushgan oyi), dekabr −110 000 (qaytarilgan −150 000, Click +40 000; 2-dekabrdagi Uzum +/− sof 0)',
  (select trim_scale((x -> 'm' -> 'online' ->> 10)::numeric) || ' ' || trim_scale((x -> 'm' -> 'online' ->> 11)::numeric)
     from jsonb_array_elements((zz.as('U_FM', $q$select public.fin_matrix('calendar', 2026)::text$q$))::jsonb -> 'rows') x
    where x ->> 'dir' = 'in' and x ->> 'articleId' = 'IN-01'),
  '^150000 -110000$');
select zz.chk('K02 RP-09: onlayn OP-16 (biriktirilmagan) — noyabr 120 000, dekabr 400 000 (yarim tundan o''tgan Click 100 000 + qaytarib berilgan 300 000 — tushum)',
  (select trim_scale((x -> 'm' -> 'online' ->> 10)::numeric) || ' ' || trim_scale((x -> 'm' -> 'online' ->> 11)::numeric)
     from jsonb_array_elements((zz.as('U_FM', $q$select public.fin_matrix('calendar', 2026)::text$q$))::jsonb -> 'rows') x
    where x ->> 'dir' = 'in' and x ->> 'articleId' = 'OP-16'),
  '^120000 400000$');
select zz.chk('K03 kun varag''i kanallari (3-dekabr): Click — 1 ta 40 000; Uzum — tushgan 0, sof −200 000, qaytarilgan 1 ta −200 000',
  (select string_agg((c ->> 'provider') || ' ' || (c ->> 'count') || ' ' || trim_scale((c ->> 'amount')::numeric) || ' ' || (c ->> 'rev') || ' ' || trim_scale((c ->> 'revAmount')::numeric), ', ' order by c ->> 'provider')
     from jsonb_array_elements((zz.as('U_FM', $q$select public.kassa_day_book('main', '2026-12-03')::text$q$))::jsonb -> 'channels') c),
  '^click 1 40000 0 0, uzum 0 -200000 1 -200000$');
select zz.chk('K04 oy oxiri ro''yxati — biriktirilmagan tushumlar tushgan oy bo''yicha: noyabr 1 ta 120 000, dekabr 1 ta 100 000 (yarim tundan o''tgani)',
  (select string_agg(m || ':' || (i ->> 'n') || ':' || trim_scale((i ->> 'sum')::numeric), ' ' order by m)
     from (values ('2026-11'), ('2026-12')) v(m),
          lateral jsonb_array_elements((zz.as('U_FM', format('select public.kassa_month_check(%L, %L)::text', 'main', m)))::jsonb -> 'items') i
    where i ->> 'code' = 'unmatched'),
  '^2026-11:1:120000 2026-12:1:100000$');
select zz.chk('K05 davr surati: biriktirilmagan to''lov kuni — tushgan kun (yarim tundan o''tgani 1-dekabr)',
  (select string_agg((u ->> 'id') || ' ' || (u ->> 'day'), ', ' order by u ->> 'id') from jsonb_array_elements(app.fin_snapshot_data('2026-12-03') -> 'unmatched') u),
  '^click_a 2026-12-01, un_p 2026-11-30$');
-- davr qulfi: 30-noyabrgacha yopiladi; 30-noyabrda tushgan biriktirilmagan to'lovni qaytarish — rad (K09), biriktirish —
--   biriktirilgan kun belgisi bilan (K11, reliz 77); yarim tundan o'tgani (1-dekabr) — ochiq kunda, belgisiz (K08)
select zz.clock('2026-12-04 10:00+05');
select zz.chk('K06 Direktor 30-noyabrgacha yopdi',
  zz.as('U_DIR', $q$select public.fin_period_lock('2026-11-30', 'F3.1 sinovi; biriktirilmagan: 1 ta')::text$q$), '"ok": true');
select zz.as('U_DIR', $q$select public.assign_payment('click_a', 'IQ-0401')::text$q$) as asg \gset
select zz.chk('K08 30-noyabr 23:59:50 da boshlanib 1-dekabrda tushgan to''lov — ochiq kunda: biriktiriladi',
  :'asg' || ' | ' || (select p.status || ' ' || p."studentId" from public.payments p where p.id = 'click_a'),
  '"ok": true.* \| applied IQ-0401$');
-- yopilgan kunda (30-noyabr) boshlanib, bugun (4-dekabr) yakunlangan biriktirilmagan Click — tushgan kun ochiq
insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt", "payerName") values
  ('click_e', '', 'click', 50000, 'prepared', '{"mode":"freeform"}', false, '2026-11-30 23:59:58+05', 'Sinov Tolovchi');
select zz.clock('2026-12-04 10:05+05');
update public.payments set status = 'unmatched' where id = 'click_e';
select zz.chk('K09 kassadan qaytarish so''rovi: yopilgan kunda (30-noyabr) tushgan biriktirilmagan to''lov — fin:locked',
  zz.as('U_DIR', $q$select public.kassa_refund_request('{"target":"payment","id":"un_p","amount":120000,"reason":"Sinov qaytarish","payee":"Sinov Tolovchi","clientRef":"zz-f31-r001"}')::text$q$),
  '^ERR 42501 .*yopilgan davr');
select zz.chk('K11 o''sha to''lovni biriktirish — mumkin: 4-dekabr belgisi bilan; 1-dekabrda tushgani (K08) — belgisiz',
  (zz.as('U_DIR', $q$select public.assign_payment('un_p', 'IQ-0401')::text$q$)::jsonb ->> 'late') || ' | ' || coalesce(:'asg'::jsonb ->> 'late', '-'), '^2026-12-04 \| -$');
select zz.chk('K10 kassadan qaytarish so''rovi: yopilgan kunda boshlanib, ochiq kunda (4-dekabr) tushgan to''lov — so''rov yoziladi',
  zz.as('U_DIR', $q$select public.kassa_refund_request('{"target":"payment","id":"click_e","amount":50000,"reason":"Sinov qaytarish","payee":"Sinov Tolovchi","clientRef":"zz-f31-r002"}')::text$q$),
  '"ok": true');
\endif

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
