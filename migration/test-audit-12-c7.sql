-- =====================================================================
-- test-audit-12-c7.sql — audit 2026-12-17 (C7 klasteri: xabarlar, sahifalar, bosh sahifa) tuzatishlari sinovi:
--   R9-2  — Telegram qabul qiluvchilari ulangan paytdagi ro'yxatdan ("studentIds") emas, HOZIRGI holatdan: hisobning faol farzand
--           bog'lanishlari (child_claims) + kartadagi raqam = bog'lanish raqami. Keyin qo'shilgan aka-uka (kartada o'sha raqam) xabar va
--           sinf e'lonini oladi; kartasida boshqa raqam bo'lgan farzand — kabinet kartasida «uncovered» (Qaytadan ulash).
--   R9-5  — tg_recipients_bulk bog'lanish raqamini ham beradi (ishchi botda o'chirilgan turni o'sha raqamga SMS bilan ham yubormaydi).
--   R8-8  — notify_queue holati 'sending' (ishchi e'lonni yuborishdan oldin shartli claim qiladi; ikkinchi nusxa ololmaydi).
--   R10-8 — public.dash_fin_totals: faqat Direktor; anon chaqira olmaydi; kichik to'plamda aniq qiymatlar (keng solishtiruv —
--           migration/test-dash-totals.cjs).
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-audit-12-c7.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.notify_queue) or exists (select 1 from public.telegram_links) then
    raise exception 'test-audit-12-c7.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
set local iqror.migrating = '1';
insert into public.users (id, email, role, status, phone) values
  ('C7-P1', '998000009301@phone.example.org', 'parent', 'active', '+998 00 000 93 01'), ('C7-P2', 'c7p2@example.org', 'parent', 'active', null),
  ('C7-DIR', 'c7dir@example.org', 'director', 'active', null), ('C7-FIN', 'c7fin@example.org', 'finance_mgr', 'active', null)
on conflict (id) do update set role = excluded.role, status = excluded.status, phone = excluded.phone;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus") values
  ('C7-S1', 'IQ-9301', 'Aka Sinov', 5, 'A', 'uz', ''), ('C7-S2', 'IQ-9302', 'Uka Sinov', 2, 'B', 'uz', ''),
  ('C7-S3', 'IQ-9303', 'Singil Sinov', 3, 'A', 'uz', ''), ('C7-S4', 'IQ-9304', 'Qoshni Sinov', 4, 'A', 'uz', ''),
  ('C7-S5', 'IQ-9305', 'Kutgan Sinov', 6, 'A', 'uz', '');
insert into public.student_private (id, "parentPhone") values
  ('C7-S1', '+998 00 000 93 01'), ('C7-S2', '+998 00 000 93 01'), ('C7-S3', '+998 00 000 93 09'), ('C7-S4', '+998 00 000 93 01'), ('C7-S5', '+998 00 000 93 01');
set local iqror.migrating = '';

create schema if not exists zz;
create or replace function zz.as(p_who text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  if p_who is null then
    perform set_config('request.jwt.claims', '', true); execute 'set local role anon';
  elsif p_who = 'service' then
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true); execute 'set local role service_role';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', p_who, 'role', 'authenticated')::text, true); execute 'set local role authenticated';
  end if;
  begin
    execute p_q into r;
  exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.try(p_q text) returns text language plpgsql as $$
declare r text;
begin
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  return coalesce(r, '<null>');
end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.code(p_doc text) returns text language sql as $$ select code from public.student_codes where id = p_doc $$;
-- javob matni -> jsonb (xato matni bo'lsa — satr sifatida; sinov to'xtamasin)
create or replace function zz.j(p text) returns jsonb language plpgsql as $$ begin return p::jsonb; exception when others then return to_jsonb(p); end $$;
-- qabul qiluvchilar: o'quvchi kaliti -> chat'lar ('-' — hech kim)
create or replace function zz.rcp(p_key text) returns text language sql as $$
  select coalesce((select string_agg(chat_id::text, ',' order by chat_id) from app.tg_recipients(p_key)), '-') $$;
-- kabinet kartasi (ota-ona nomidan my_telegram_status): har bog'lanish — holat|qamrab olingan|raqami o'zgargan|xabar bormaydigan
create or replace function zz.card(p_uid text) returns text language sql as $$
  select zz.as(p_uid, $q$select coalesce(string_agg((l->>'status') || '|' || (l->'students')::text || '|' || (l->'mismatch')::text || '|' || coalesce((l->'uncovered')::text, '?'),
                          ' ; ' order by l->>'verifiedAt'), '-') from jsonb_array_elements(public.my_telegram_status()->'links') l where l->>'kind' = 'parent'$q$) $$;

-- ===== R9-2: aka-uka keyin qo'shiladi =====
-- 1) Sentabr: ota-ona katta farzandni bog'laydi va Telegramni ulaydi (bot: /start, «Roziman», o'z kontakti)
-- (har qadam alohida buyruqda — keyingisi oldingisining yozuvini ko'rsin)
select zz.as('C7-P1', format($q$select public.claim_child('IQ-9301', %L)->>'ok'$q$, zz.code('C7-S1'))) as t00a \gset
select (public.tg_token_new('C7-P1', 'parent', 'h-c7a', 600)->>'ok') as t00b \gset
select (public.tg_start('h-c7a', 777001, 777001)->>'ok') as t00c \gset
select (public.tg_consent(777001)->>'ok') as t00d \gset
select (public.tg_contact(777001, 777001, '998000009301', 'uz')->>'ok') as t00e \gset
select zz.chk('T00 tayyorgarlik: katta farzand bog''landi, Telegram ulandi (studentIds = [S1])',
  :'t00a' || '|' || :'t00b' || '|' || :'t00c' || '|' || :'t00d' || '|' || :'t00e'
  || '|' || coalesce((select "studentIds"::text from public.telegram_links where "tgUserId" = 777001), '-'), '^true\|true\|true\|true\|true\|\["C7-S1"\]$');
-- 2) Yanvar: ukasi (kartada o'sha raqam) va singlisi (kartada onasining raqami) qo'shiladi; boshqa oila bolasi (o'sha raqam) va
--    tasdiq kutayotgan bog'lanish ham bor
select zz.chk('T01 keyin bog''landi: uka (o''sha raqam) — darhol; singil (boshqa raqam) va qo''shni oila (hisobda telefon yo''q) — Direktor tasdig''idan keyin',
  zz.as('C7-P1', format($q$select public.claim_child('IQ-9302', %L)->>'ok'$q$, zz.code('C7-S2')))
  || '|' || zz.as('C7-P1', format($q$select public.claim_child('IQ-9303', %L)->>'ok'$q$, zz.code('C7-S3')))
  || '|' || zz.as('C7-P2', format($q$select public.claim_child('IQ-9304', %L)->>'ok'$q$, zz.code('C7-S4'))), '^true\|false\|false$');
select zz.chk('T01b Direktor tasdiqladi', zz.as('C7-DIR', $q$select (public.child_claim_decide('C7-P1__IQ-9303', true)->>'status') || '|' || (public.child_claim_decide('C7-P2__IQ-9304', true)->>'status')$q$), '^active\|active$');
insert into public.child_claims (id, uid, "studentId", code, status) values ('C7-P1__IQ-9305', 'C7-P1', 'IQ-9305', zz.code('C7-S5'), 'pending');

select zz.chk('T02 R9-2: keyin qo''shilgan uka (kartada o''sha raqam) — Telegram qabul qiluvchisi bor (avval — hech kim)', zz.rcp('IQ-9302'), '^777001$');
select zz.chk('T03 katta farzand — avvalgidek', zz.rcp('IQ-9301'), '^777001$');
select zz.chk('T04 singil (kartada boshqa raqam) — yo''q; boshqa oila bolasi (o''sha raqam, lekin bu hisobniki emas) — yo''q; tasdiq kutayotgan — yo''q',
  zz.rcp('IQ-9303') || '|' || zz.rcp('IQ-9304') || '|' || zz.rcp('IQ-9305'), '^-\|-\|-$');
select zz.chk('T05 R9-2: ishchi xaritasi (tg_recipients_bulk) — ikkala farzand ham; R9-5: bog''lanish raqami ham',
  coalesce((select string_agg(r.student_key || '->' || r.chat_id || '/' || coalesce(to_jsonb(r) ->> 'phone', '?'), ',' order by r.student_key) from public.tg_recipients_bulk() r), '-'),
  '^IQ-9301->777001/998000009301,IQ-9302->777001/998000009301$');
select zz.chk('T06 R9-2: sinf e''loni (faqat Telegram) — ukaning sinfi (2-B) ota-onaga boradi (avval — hech kimga)',
  coalesce((select string_agg(chat_id::text, ',') from public.tg_announce_recipients('["uz-2-B"]'::jsonb)), '-')
  || '|' || coalesce((select string_agg(chat_id::text, ',') from public.tg_announce_recipients('["uz-3-A"]'::jsonb)), '-')
  || '|' || coalesce((select string_agg(chat_id::text, ',') from public.tg_announce_recipients('["uz-4-A"]'::jsonb)), '-'), '^777001\|-\|-$');
select zz.chk('T07 R9-2: kabinet kartasi — faol; qamrab olingan: Aka, Uka; xabar bormaydigan: Singil (Qaytadan ulash)', zz.card('C7-P1'),
  '^active\|\["Aka", "Uka"\]\|\[\]\|\["Singil"\]$');
select zz.chk('T08 Direktor statistikasi (tg_stats): ulangan o''quvchilar — 2 (aka va uka)', zz.as('C7-DIR', $q$select (public.tg_stats()->>'connected')$q$), '^2$');

-- 3) Akaning kartasidagi raqam o'zgardi -> unga xabar to'xtaydi; kartada «raqami o'zgargan»
update public.student_private set "parentPhone" = '+998 00 000 93 07' where id = 'C7-S1';
select zz.chk('T09 akaning kartasidagi raqam o''zgardi — unga Telegram yo''q, ukaga — bor', zz.rcp('IQ-9301') || '|' || zz.rcp('IQ-9302'), '^-\|777001$');
select zz.chk('T10 kabinet kartasi: qamrab olingan — Uka; raqami o''zgargan — Aka; xabar bormaydigan (hisob bo''yicha) — Aka, Singil', zz.card('C7-P1'),
  '^active\|\["Uka"\]\|\["Aka"\]\|\["Aka", "Singil"\]$');
-- 4) Onasi o'z Telegramini ulaydi (singilning kartasidagi raqam) -> singil qamrab olinadi
select (public.tg_token_new('C7-P1', 'parent', 'h-c7b', 600)->>'ok') as t11a \gset
select (public.tg_start('h-c7b', 777002, 777002)->>'ok') as t11b \gset
select (public.tg_consent(777002)->>'ok') as t11c \gset
select (public.tg_contact(777002, 777002, '998000009309', 'uz')->>'ok') as t11d \gset
select zz.chk('T11 onasi ulandi (o''sha kabinet hisobi, boshqa Telegram, singilning kartasidagi raqam) — singilga Telegram bor',
  :'t11a' || '|' || :'t11b' || '|' || :'t11c' || '|' || :'t11d' || '|' || zz.rcp('IQ-9303'), '^true\|true\|true\|true\|777002$');
select zz.chk('T12 kartalar: onasiniki — Singil; otasiniki — Uka (Aka raqami o''zgargan); xabar bormaydigan — faqat Aka',
  zz.card('C7-P1'), '^active\|\["Uka"\]\|\["Aka"\]\|\["Aka"\] ; active\|\["Singil"\]\|\[\]\|\["Aka"\]$');
-- 5) Ukaning bog'lanishi bekor qilindi -> unga ham xabar yo'q; otasining bog'lanishi hech kimni qamramaydi -> «qayta tasdiqlash»
update public.child_claims set status = 'revoked' where uid = 'C7-P1' and "studentId" = 'IQ-9302';
select zz.chk('T13 bog''lanish bekor qilingan farzandga xabar yo''q; otasining bog''lanishi — reverify', zz.rcp('IQ-9302') || '|' || zz.card('C7-P1'),
  '^-\|reverify\|\[\]\|\["Aka"\]\|\["Aka"\] ; active\|\["Singil"\]\|\[\]\|\["Aka"\]$');
-- 6) Bloklangan kabinet hisobi — hech narsa (avvalgidek)
update public.users set status = 'blocked' where id = 'C7-P1';
select zz.chk('T14 bloklangan hisob — Telegram qabul qiluvchisi yo''q (avvalgidek)', zz.rcp('IQ-9303'), '^-$');
update public.users set status = 'active' where id = 'C7-P1';

-- ===== R8-8: notify_queue 'sending' (claim) =====
set local iqror.migrating = '1';
insert into public.class_announcements (id, "classKeys", title, body) values ('C7-A1', '["all"]', 'Sinov e''lon', 'Sinov matni');
set local iqror.migrating = '';
-- (sinov bazasida service_role'da BYPASSRLS yo'q — prod'dagi kabi server nomidan postgres bilan)
select zz.chk('Q01 R8-8: ishchi (server) e''lonni shartli claim qiladi: pending -> sending (1 qator), ikkinchi nusxa — 0 qator',
  zz.try($q$with u as (update public.notify_queue set status = 'sending', attempts = attempts + 1, "processedAt" = now() where id = 'ann__C7-A1' and status = 'pending' returning 1) select count(*)::text from u$q$)
  || '|' || zz.try($q$with u as (update public.notify_queue set status = 'sending' where id = 'ann__C7-A1' and status = 'pending' returning 1) select count(*)::text from u$q$),
  '^1\|0$');
update public.class_announcements set title = 'Sinov e''lon (tahrir)' where id = 'C7-A1';
select zz.chk('Q02 yuborilayotgan (sending) nusxa tahrirda o''zgarmaydi', (select (payload->>'title') || '|' || status from public.notify_queue where id = 'ann__C7-A1'), '^Sinov e''lon\|sending$');
select zz.chk('Q03 yuborilgach: sending -> done', zz.try($q$with u as (update public.notify_queue set status = 'done', error = '2/2 ta chatga yuborildi' where id = 'ann__C7-A1' and status = 'sending' returning status) select status from u$q$), '^done$');
select zz.chk('Q04 noma''lum holat hali ham rad etiladi (cheklov o''rnida)', zz.try($q$update public.notify_queue set status = 'xato' where id = 'ann__C7-A1' returning status$q$), '^ERR 23514');

-- ===== R10-8: public.dash_fin_totals =====
set local iqror.migrating = '1';
set local session_replication_role = replica;   -- faqat ma'lumot (triggerlarsiz): navbat, moliya qo'riqchilari kerak emas
alter table public.invoices drop constraint if exists inv_month_chk;   -- eski buzuq oy holatini o'xshatish uchun
insert into public.invoices (id, "studentId", month, amount, "paidAmount", status) values
  ('DZ-I1', 'IQ-9301', '2026-11', 1000000, 1000000, 'paid'), ('DZ-I2', 'IQ-9302', '2026-11', 1000000, 400000, 'partial'),
  ('DZ-I3', 'IQ-9302', '2026-12', 1000000, 0, 'pending'), ('DZ-I4', 'IQ-9303', '2026-10', 800000, 0, 'pending'),
  ('DZ-I5', 'IQ-9303', '2026-11', 800000, 0, 'canceled'), ('DZ-I6', 'IQ-9304', '2026-12', 900000, 900000, 'paid'),
  ('DZ-I7', 'IQ-9305', '2026-09', 500000, 100000, 'partial'), ('DZ-ORPHAN', '', '2026-08', 300000, 0, null),
  ('DZ-I9', 'IQ-9301', '2027-01', 1000000, 0, 'pending'), ('DZ-I10', 'IQ-9301', '2026-00', 200000, 0, 'pending'),
  ('DZ-I11', 'IQ-9305', null, 700000, 0, 'pending');
insert into public.payments (id, "studentId", provider, amount, status, "createdAt", "receivedAt", "reversedAt", raw) values
  ('dz_p1', 'IQ-9301', 'click', 900000, 'applied', '2026-12-03 10:00+05', null, null, null),
  ('dz_p2', 'IQ-9302', 'cash', 300000, 'applied', '2026-12-15 09:00+05', null, null, null),
  ('dz_p3', 'IQ-9303', 'uzum', 500000, 'reversed', '2026-11-20 10:00+05', '2026-11-20 10:00:05+05', '2026-12-10 12:00+05', null),
  ('dz_p4', null, 'bank', 200000, 'unmatched', '2026-12-14 10:00+05', null, null, null),
  ('dz_p5', 'IQ-9301', 'reattr', 400000, 'applied', '2026-12-05 10:00+05', null, null, null),
  ('dz_p6:s:IQ-9301', 'IQ-9301', 'click', 100000, 'applied', '2026-12-05 10:00+05', null, null, null),
  ('dz_p7', null, 'click', 100000, 'split', '2026-12-01 00:30+05', null, null, null),
  ('dz_p8', 'IQ-9304', 'cash', 50000, 'applied', '2026-12-16 10:00+05', null, null, '{"manual":true,"date":"2026-11-28"}'),
  ('dz_p9', 'IQ-9305', 'click', 70000, 'applied', '2026-11-30 23:59:50+05', '2026-12-01 00:00:10+05', null, null);
set local session_replication_role = origin;
set local iqror.migrating = '';
select zz.chk('D01 anon chaqira olmaydi', zz.as(null, $q$select public.dash_fin_totals('2026-12', array['2026-12'], '2026-12-15')::text$q$), '^ERR 42501');
select zz.chk('D02 Direktordan boshqa xodim va ota-ona — rad (42501)',
  zz.as('C7-FIN', $q$select public.dash_fin_totals('2026-12', array['2026-12'], '2026-12-15')::text$q$) || ' | ' || zz.as('C7-P1', $q$select public.dash_fin_totals('2026-12', array['2026-12'], '2026-12-15')::text$q$),
  '^ERR 42501 .* \| ERR 42501 ');
select zz.chk('D03 noto''g''ri parametr — 22023', zz.as('C7-DIR', $q$select public.dash_fin_totals('2026-13', array['2026-12'], '2026-12-15')::text$q$), '^ERR 22023');
create temp table zz_dash on commit drop as
  select zz.j(zz.as('C7-DIR', $q$select public.dash_fin_totals('2026-12', array['2026-07','2026-08','2026-09','2026-10','2026-11','2026-12'], '2026-12-15')::text$q$)) as j15,
         zz.j(zz.as('C7-DIR', $q$select public.dash_fin_totals('2026-12', array['2026-07','2026-08','2026-09','2026-10','2026-11','2026-12'], '2026-12-05')::text$q$)) as j05;
select zz.chk('D04 oylik yig''im (to''langan qism; ''paid'' — to''liq summa, bekor — 0)', (select (j15->'coll')::text from zz_dash),
  '^\{"2026-07": 0, "2026-08": 0, "2026-09": 100000, "2026-10": 0, "2026-11": 1400000, "2026-12": 900000\}$');
select zz.chk('D05 joriy oy: hisoblangan 1 900 000, to''lanmagan 1 000 000', (select (j15->>'billed') || '|' || (j15->>'debt') from zz_dash), '^1900000\|1000000$');
select zz.chk('D06 qarz yoshi (15-dekabr): 1 oy — 3 o''quvchi, 2 oy — 1, muddati kelmagan — noto''g''ri oyli faktura (JS bilan bir xil)',
  (select (j15->'aging')::text from zz_dash),
  '^\{"m0": \{"ids": \["IQ-9301"\], "sum": 200000\}, "m1": \{"ids": \["DZ-ORPHAN", "IQ-9303", "IQ-9305"\], "sum": 1500000\}, "m2": \{"ids": \["IQ-9302"\], "sum": 1600000\}, "m3": \{"ids": \[\], "sum": 0\}\}$');
select zz.chk('D07 qarz yoshi (5-dekabr — joriy oy muddati hali kelmagan)', (select (j05->'aging')::text from zz_dash),
  '^\{"m0": \{"ids": \["IQ-9301", "IQ-9302"\], "sum": 1200000\}, "m1": \{"ids": \["DZ-ORPHAN", "IQ-9302", "IQ-9303", "IQ-9305"\], "sum": 2100000\}, "m2": \{"ids": \[\], "sum": 0\}, "m3": \{"ids": \[\], "sum": 0\}\}$');
select zz.chk('D08 to''lov usuli bo''yicha (dekabrda tushgan; provayder qaytarishi — manfiy; avans ko''chirmasi, bo''lingan to''lov bolasi, orqa sanali — yo''q; birinchi uchrash tartibi) va bugun tushgan',
  (select (j15->'pm')::text || '|' || (j15->>'today') from zz_dash), '^\[\["click", 1070000\], \["cash", 300000\], \["uzum", -500000\], \["bank", 200000\]\]\|300000$');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
