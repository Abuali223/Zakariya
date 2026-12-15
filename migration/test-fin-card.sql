-- =====================================================================
-- test-fin-card.sql — moliya ish rejasi 3-bosqichi, F3.5 (fin-card.sql + fin-bank.sql dagi karta qismi) sinovi: korporativ karta
--   (5530 / 4230). Qabul mezoni: «Karta xarajat emas».
--   (A) huquqlar: kim ko'radi, kim karta hisobini kiritadi; ichki funksiyalar yopiq;
--   (B) karta hisobi: egasi majburiy, ro'yxatdan, ketgan xodim — yo'q, takror yuborish, tur noto'g'ri, eski sahifa (turi yo'q) — tur
--       saqlanadi, qatori bor kartada egasi qulf, holat va xodimlar ro'yxati;
--   (C) avtomatik tasnif: karta sarfi — OP-06 (do'kon nomidan chiqqan EX o'rniga), bank xizmati — EX-40, to'ldirish — OP-04, karta
--       cheki bilan moslash (statiya OP-06), bank hisobida — karta cheki moslanmaydi, to'ldirish (bank tomoni) — OP-04;
--   (D) qo'lda belgilash va bazadagi qoida: EX / OP-03 — rad, qoida — rad, chek summasi / statiyasi, chekni biriktirish va ajratish,
--       bank qatoriga karta cheki — rad, jadvalga to'g'ridan-to'g'ri EX — rad, qaytgan pul OP-06;
--   (E) hisobot qilinmagan sarf (FIFO, qaytgan pul), muddati o'tgani, tafsilot; «karta xarajat emas» — RP-09 matritsasi karta qatorlaridan
--       o'zgarmaydi, kassa 4230 qoldig'iga tegmaydi, karta qatorida EX (EX-40 dan boshqa) yo'q;
--   (F) muddat sozlamasi (faqat Direktor, 1–30), ketgan egasi belgisi, o'zgarishlar jurnali;
--   (G) audit 2026-12-15 (A6-F8): ikki faol karta — chek avtomatik moslanmaydi (qaysi kartaniki noma'lum), qo'lda biriktiriladi.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-card.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Nomlar, hisob raqamlari, summalar to'qima (raqamlar 0 bilan boshlanadi —
--   haqiqiy emas). Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.cash_docs) or exists (select 1 from public.fin_bank_accounts)
     or exists (select 1 from public.payments) then
    raise exception 'test-fin-card.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.own(p_q text) returns text language plpgsql as $$
declare r text;
begin
  begin
    execute p_q into r;
  exception when others then
    r := 'ERR ' || sqlstate || ' ' || sqlerrm;
  end;
  return coalesce(r, '<null>');
end $$;
-- bitta so'rov alohida EXECUTE bilan (oldingi chaqiruvlar natijasini ko'radi)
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
create or replace function zz.save(p_uid text, p jsonb) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_bank_account_save(%L::jsonb)::text', p::text)); end $$;
create or replace function zz.set(p_uid text, p jsonb) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_bank_line_set(%L::jsonb)::text', p::text)); end $$;
create or replace function zz.cstate(p_uid text) returns text language plpgsql as $$
begin return zz.as(p_uid, 'select public.fin_card_state()::text'); end $$;
create or replace function zz.det(p_uid text, p_acc text) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_card_detail(%L)::text', p_acc)); end $$;
create or replace function zz.cls(p_id text) returns text language plpgsql as $$
declare r text;
begin
  select coalesce("articleId", '-') || ':' || state || ':' || coalesce("classSrc", '-') || coalesce(':' || "linkId", '') into r from public.fin_bank_lines where id = p_id;
  return coalesce(r, '?');
end $$;
create or replace function zz.rv(p_id text) returns int language plpgsql as $$
declare r int; begin select rev into r from public.fin_bank_lines where id = p_id; return r; end $$;
create or replace function zz.card(p_uid text, p_acc text) returns jsonb language plpgsql as $$
begin return (select c from jsonb_array_elements(zz.js(zz.cstate(p_uid)) -> 'cards') c where c ->> 'id' = p_acc); end $$;
create or replace function zz.sum(p jsonb) returns text language sql as $$
  select trim_scale((p ->> 'topup')::numeric) || '/' || trim_scale((p ->> 'spent')::numeric) || '/' || trim_scale((p ->> 'fees')::numeric) || '/'
      || trim_scale((p ->> 'reported')::numeric) || '/' || trim_scale((p ->> 'unreported')::numeric) || '/' || (p ->> 'unreportedN') || '/'
      || (p ->> 'overdueN') || '/' || trim_scale((p ->> 'overdueSum')::numeric) $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.staff (id, "staffId", name, position) values ('st1', 'IQX-T1', 'Sinov Zavxoz', 'Zavxoz');
insert into public.staff (id, "staffId", name, position, "payStatus") values ('st9', 'IQX-T9', 'Sinov Ketgan', 'Haydovchi', 'chiqdi');
insert into public.teachers (id, "teacherId", name, pauses) values ('tch1', 'IQT-T1', 'Sinov O''qituvchi', '[]');
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name) values ('A1', '00208000000000000001', '00101', 'Sinov bank', 'Asosiy hisob');
insert into public.fin_exp_docs (id, origin, method, date, "partyName", "docNo", note, amount, lines, status, "clientRef", "createdAt") values
  ('x1', 'form', 'card', '2027-01-15', 'Sinov Market', '71', 'karta cheki', 250000, '[{"lineNo":1,"articleId":"EX-20","amount":250000,"note":""}]', 'posted', 'ref-x1-00000001', '2027-01-15 12:00+05'),
  ('x3', 'form', 'card', '2027-01-12', 'Sinov Kanstovar', '72', 'karta cheki', 80000, '[{"lineNo":1,"articleId":"EX-32","amount":80000,"note":""}]', 'posted', 'ref-x3-00000001', '2027-01-12 12:00+05'),
  ('x4', 'form', 'card', '2027-02-09', 'Sinov Market', '73', 'karta cheki', 40000, '[{"lineNo":1,"articleId":"EX-20","amount":40000,"note":""}]', 'posted', 'ref-x4-00000001', '2027-02-09 12:00+05'),
  ('x5', 'form', 'card', '2027-01-20', 'Sinov Market', '74', 'karta cheki', 77000, '[{"lineNo":1,"articleId":"EX-20","amount":77000,"note":""}]', 'posted', 'ref-x5-00000001', '2027-01-20 12:00+05');
insert into public.fin_bank_imports (id, "accountId", "periodFrom", "periodTo", "linesTotal", "linesNew", "linesDup", "linesEarly", "balanceCheck", "chainCheck")
  values ('I1', 'A1', '2027-01-01', '2027-01-31', 2, 2, 0, 0, 'none', 'none');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash) values
  ('B1', 'A1', 'I1', '2027-01-04', 'out', 500000, '1', 'Sinov bank', 'Korporativ kartani to''ldirish', md5('B1') || md5('b1')),
  ('B2', 'A1', 'I1', '2027-01-15', 'out', 250000, '2', 'Sinov Market', 'Oziq-ovqat uchun', md5('B2') || md5('b2'));
set local session_replication_role = origin;
select zz.clock('2027-02-10 10:00+05');
select set_config('zz.m0', zz.as('U_DIR', $q$select public.fin_matrix('calendar', 2027)::text$q$), true);

-- ---------- (A) huquqlar ----------
select zz.chk('A1 muallim, kassir va anonim kartalarni ko''rmaydi; Moliya menejeri, buxgalter va Direktor ko''radi',
  zz.h(zz.cstate('U_TCH')) || ' | ' || zz.h(zz.cstate('U_KAS')) || ' | ' || zz.h(zz.cstate(null)) || ' | '
  || (zz.js(zz.cstate('U_FM')) ->> 'cardDays') || ':' || (zz.js(zz.cstate('U_ACC')) ->> 'canCfg') || ':' || (zz.js(zz.cstate('U_DIR')) ->> 'canCfg'),
  '^fin:bank_rights \| fin:bank_rights \| ERR 42501 .* \| 10:false:true$');

select zz.chk('A2 ichki funksiyalar va jadvalga yozish yopiq; Moliya menejeri karta hisobini kiritmaydi',
  zz.h(zz.as('U_DIR', $q$select app.fin_card_open('A1')::text$q$)) || ' | ' || zz.h(zz.as('U_DIR', $q$select app.fin_card_art_ok('EX-20', 'out')::text$q$)) || ' | '
  || zz.h(zz.as('U_DIR', $q$select count(*)::text from app.fin_card_manual('2027-01-01', '2027-02-01')$q$)) || ' | '
  || zz.h(zz.as('U_DIR', $q$select count(*)::text from app.fin_acc_manual('A1', '2027-01-01', '2027-02-01')$q$)) || ' | '
  || zz.h(zz.as('U_DIR', $q$update public.fin_bank_accounts set kind = 'card' returning id$q$)) || ' | '
  || zz.h(zz.save('U_FM', '{"account":"00208000000000000099","mfo":"00101","name":"Sinov karta","kind":"card","holder":"staff:st1"}')),
  '^ERR 42501 .* \| ERR 42501 .* \| ERR 42501 .* \| ERR 42501 .* \| ERR 42501 .* \| fin:bank_rights$');

-- ---------- (B) karta hisobi ----------
select zz.chk('B1 egasiz karta, ro''yxatda yo''q ega, ketgan xodim va noto''g''ri tur — rad',
  zz.h(zz.save('U_ACC', '{"account":"22618000000000000011","mfo":"00101","name":"Sinov karta","kind":"card"}')) || ' | '
  || zz.h(zz.save('U_ACC', '{"account":"22618000000000000011","mfo":"00101","name":"Sinov karta","kind":"card","holder":"staff:yoq"}')) || ' | '
  || zz.h(zz.save('U_ACC', '{"account":"22618000000000000011","mfo":"00101","name":"Sinov karta","kind":"card","holder":"staff:st9"}')) || ' | '
  || zz.h(zz.save('U_ACC', '{"account":"22618000000000000011","mfo":"00101","name":"Sinov karta","kind":"visa","holder":"staff:st1"}')),
  '^fin:card_holder \| fin:card_holder \| fin:card_holder_left \| fin:bank_kind$');

select set_config('zz.c1', zz.save('U_ACC', '{"account":"22618000000000000011","mfo":"00101","bankName":"Sinov bank","name":"Zavxoz kartasi","kind":"card","holder":"staff:st1","openingBalance":0}'), true);
select set_config('zz.cid', zz.js(current_setting('zz.c1')) ->> 'id', true);
select zz.chk('B2 karta yozildi (tur, egasi); javob yo''qolib qayta yuborilsa — o''sha karta; bank hisobining turi — bank',
  (select (j ->> 'kind') || ':' || (j ->> 'holder') || ':' || (j ->> 'dup') from zz.js(current_setting('zz.c1')) j) || ' | '
  || (zz.js(zz.save('U_ACC', '{"account":"22618000000000000011","mfo":"00101","bankName":"Sinov bank","name":"Zavxoz kartasi","kind":"card","holder":"staff:st1","openingBalance":0}')) ->> 'dup') || ' | '
  || zz.q($q$select kind || ':' || coalesce(holder, '-') from public.fin_bank_accounts where id = 'A1'$q$),
  '^card:staff:st1:false \| true \| bank:-$');

select zz.chk('B3 eski sahifa (turi yo''q) bilan tahrir — tur va egasi saqlanadi; qatori yo''q kartada egasini o''zgartirish mumkin',
  (select (j ->> 'kind') || ':' || (j ->> 'holder') || ':' || (j ->> 'name') from zz.js(zz.save('U_ACC', jsonb_build_object('id', current_setting('zz.cid'), 'rev', 0,
     'account', '22618000000000000011', 'mfo', '00101', 'bankName', 'Sinov bank', 'name', 'Karta (zavxoz)', 'openingBalance', 0))) j) || ' | '
  || (select (j ->> 'holder') from zz.js(zz.save('U_ACC', jsonb_build_object('id', current_setting('zz.cid'), 'rev', 1, 'kind', 'card', 'holder', 'teachers:tch1',
     'account', '22618000000000000011', 'mfo', '00101', 'bankName', 'Sinov bank', 'name', 'Karta (zavxoz)', 'openingBalance', 0))) j) || ' | '
  || (select (j ->> 'holder') from zz.js(zz.save('U_ACC', jsonb_build_object('id', current_setting('zz.cid'), 'rev', 2, 'kind', 'card', 'holder', 'staff:st1',
     'account', '22618000000000000011', 'mfo', '00101', 'bankName', 'Sinov bank', 'name', 'Zavxoz kartasi', 'openingBalance', 0))) j),
  '^card:staff:st1:Karta \(zavxoz\) \| teachers:tch1 \| staff:st1$');

select zz.chk('B4 holat: kartada egasining nomi, xodimlar ro''yxati (ketgan xodim — yo''q); buxgalterga bor, Moliya menejeriga — bo''sh',
  (select (a ->> 'holderName') from jsonb_array_elements(zz.js(zz.as('U_ACC', 'select public.fin_bank_state()::text')) -> 'accounts') a where a ->> 'kind' = 'card') || ' | '
  || (select string_agg(p ->> 'id', ',' order by p ->> 'id') from jsonb_array_elements(zz.js(zz.as('U_ACC', 'select public.fin_bank_state()::text')) -> 'people') p) || ' | '
  || jsonb_array_length(zz.js(zz.as('U_FM', 'select public.fin_bank_state()::text')) -> 'people'),
  '^Sinov Zavxoz \| staff:st1,teachers:tch1 \| 0$');

-- karta ko'chirmasi (qatorlar tasniflanmagan holda; tasnif — fin_bank_auto)
set local session_replication_role = replica;
insert into public.fin_bank_imports (id, "accountId", "periodFrom", "periodTo", "linesTotal", "linesNew", "linesDup", "linesEarly", "balanceCheck", "chainCheck")
  values ('I2', current_setting('zz.cid'), '2027-01-01', '2027-02-09', 8, 8, 0, 0, 'none', 'none');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash) values
  ('K1', current_setting('zz.cid'), 'I2', '2027-01-04', 'in',  500000, '', 'Sinov bank', 'Пополнение корпоративной карты', md5('K1') || md5('k1')),
  ('K2', current_setting('zz.cid'), 'I2', '2027-01-05', 'out', 80000,  '', 'Sinov Kanstovar', 'Kanselyariya tovarlari', md5('K2') || md5('k2')),
  ('K3', current_setting('zz.cid'), 'I2', '2027-01-11', 'out', 120000, '', 'Sinov Market', 'Oziq-ovqat mahsulotlari', md5('K3') || md5('k3')),
  ('K4', current_setting('zz.cid'), 'I2', '2027-01-15', 'out', 250000, '', 'Sinov Market', 'Xarid', md5('K4') || md5('k4')),
  ('K5', current_setting('zz.cid'), 'I2', '2027-01-31', 'out', 5000,   '', 'Sinov bank', 'Komissiya за обслуживание', md5('K5') || md5('k5')),
  ('K6', current_setting('zz.cid'), 'I2', '2027-01-18', 'in',  20000,  '', 'Sinov Market', 'Возврат товара', md5('K6') || md5('k6')),
  ('K7', current_setting('zz.cid'), 'I2', '2027-02-04', 'out', 40000,  '', 'Sinov Market', 'Xarid', md5('K7') || md5('k7')),
  ('K8', current_setting('zz.cid'), 'I2', '2027-01-25', 'out', 77000,  '', 'Sinov Market', 'Xarid', md5('K8') || md5('k8'));
set local session_replication_role = origin;

select zz.chk('B5 ko''chirmasi bor kartada egasi o''zgarmaydi',
  zz.h(zz.save('U_ACC', jsonb_build_object('id', current_setting('zz.cid'), 'rev', 3, 'kind', 'card', 'holder', 'teachers:tch1',
     'account', '22618000000000000011', 'mfo', '00101', 'bankName', 'Sinov bank', 'name', 'Zavxoz kartasi', 'openingBalance', 0))) || ' | '
  || zz.h(zz.save('U_ACC', jsonb_build_object('id', current_setting('zz.cid'), 'rev', 3, 'kind', 'bank',
     'account', '22618000000000000011', 'mfo', '00101', 'bankName', 'Sinov bank', 'name', 'Zavxoz kartasi', 'openingBalance', 0))),
  '^fin:bank_acc_locked \| fin:bank_acc_locked$');

-- ---------- (C) avtomatik tasnif ----------
select zz.chk('C1 karta: to''ldirish — OP-04, kanselyariya va oziq-ovqat sarfi — OP-06 (EX emas), bank xizmati — EX-40, qaytgan pul — OP-04 (tavsiya), chek bilan moslangan sarf — OP-06 + chek',
  (zz.js(zz.as('U_ACC', format('select public.fin_bank_auto(%L::jsonb)::text', jsonb_build_object('accountId', current_setting('zz.cid'))))) #>> '{counts,auto}') || ' | '
  || zz.cls('K1') || ' ' || zz.cls('K2') || ' ' || zz.cls('K3') || ' ' || zz.cls('K4') || ' ' || zz.cls('K5') || ' ' || zz.cls('K6') || ' ' || zz.cls('K7') || ' ' || zz.cls('K8'),
  '^8 \| OP-04:auto:rule OP-06:auto:rule OP-06:auto:rule OP-06:auto:match:x1 EX-40:auto:rule OP-04:auto:rule OP-06:auto:rule OP-06:auto:rule$');

select zz.chk('C2 bank hisobi: karta cheki moslanmaydi (oziq-ovqat — EX-20), kartani to''ldirish — OP-04',
  (zz.js(zz.as('U_ACC', $q$select public.fin_bank_auto('{"accountId":"A1"}')::text$q$)) #>> '{counts,auto}') || ' | ' || zz.cls('B1') || ' ' || zz.cls('B2') || ' | '
  || (select count(*) from jsonb_array_elements(zz.js(zz.as('U_ACC', $q$select public.fin_bank_candidates('B2')::text$q$))) c),
  '^2 \| OP-04:auto:rule EX-20:auto:rule \| 0$');

select zz.chk('C3 karta qatoriga mos cheklar — faqat karta cheklari (summa teng): K2 uchun x3',
  (select string_agg((c ->> 'id') || ':' || (c ->> 'articleId'), ',') from jsonb_array_elements(zz.js(zz.as('U_ACC', $q$select public.fin_bank_candidates('K2')::text$q$))) c),
  '^x3:OP-06$');

-- ---------- (D) qo'lda belgilash va bazadagi qoida ----------
select zz.chk('D1 karta sarfiga EX-20, to''ldirishga OP-03 — rad (karta xarajat emas); karta qatoridan qoida — rad',
  zz.h(zz.set('U_FM', jsonb_build_object('id', 'K3', 'articleId', 'EX-20'))) || ' | ' || zz.h(zz.set('U_FM', jsonb_build_object('id', 'K1', 'articleId', 'OP-03'))) || ' | '
  || zz.h(zz.set('U_ACC', jsonb_build_object('id', 'K3', 'articleId', 'OP-06', 'makeRule', true))) || ' | ' || zz.cls('K3'),
  '^fin:card_article \| fin:card_article \| fin:card_rule \| OP-06:auto:rule$');

select zz.chk('D2 chek: summa teng emas — rad, chek bilan boshqa statiya — rad; to''g''ri chek biriktirildi (statiya OP-06, tasdiqlangan)',
  zz.h(zz.set('U_FM', jsonb_build_object('id', 'K3', 'articleId', 'OP-06', 'linkSrc', 'exp', 'linkId', 'x3'))) || ' | '
  || zz.h(zz.set('U_FM', jsonb_build_object('id', 'K2', 'articleId', 'EX-32', 'linkSrc', 'exp', 'linkId', 'x3'))) || ' | '
  || zz.h(zz.set('U_FM', jsonb_build_object('id', 'K2', 'rev', zz.rv('K2'), 'linkSrc', 'exp', 'linkId', 'x3'))) || ' | ' || zz.cls('K2'),
  '^fin:bank_link_amount \| fin:card_link \| ok \| OP-06:done:manual:x3$');

select zz.chk('D3 bank qatoriga karta cheki — topilmaydi; jadvalga to''g''ridan-to''g''ri (egasi nomidan): karta qatoriga EX-20 va bank qatoriga karta cheki — rad',
  zz.h(zz.set('U_FM', jsonb_build_object('id', 'B2', 'linkSrc', 'exp', 'linkId', 'x5'))) || ' | '
  || zz.own($q$update public.fin_bank_lines set "articleId" = 'EX-20' where id = 'K7' returning id$q$) || ' | '
  || zz.own($q$update public.fin_bank_lines set "linkSrc" = 'exp', "linkId" = 'x5', state = 'done', "decidedAt" = now() where id = 'B2' returning id$q$) || ' | '
  || zz.own($q$update public.fin_bank_lines set "linkSrc" = 'exp', "linkId" = 'x5', "articleId" = 'OP-04' where id = 'K8' returning id$q$),
  '^fin:bank_link_missing \| ERR 22023 Korporativ karta qatori xarajat emas.* \| ERR 22023 Karta cheki bank hisobi.* \| ERR 22023 Karta qatoriga faqat karta cheki.*$');

select zz.chk('D4 qaytgan pul — OP-06 (hisobdor qoldig''i kamayadi); bank xizmati EX-40 — ruxsat; chekni ajratish — qator OP-06 qoladi',
  zz.h(zz.set('U_FM', jsonb_build_object('id', 'K6', 'articleId', 'OP-06'))) || ':' || zz.cls('K6') || ' | '
  || zz.h(zz.set('U_FM', jsonb_build_object('id', 'K5', 'articleId', 'EX-40'))) || ' | '
  || zz.h(zz.set('U_FM', jsonb_build_object('id', 'K8', 'articleId', 'OP-06', 'linkSrc', 'exp', 'linkId', 'x5'))) || ':' || zz.cls('K8') || ' | '
  || zz.h(zz.set('U_FM', jsonb_build_object('id', 'K8', 'articleId', 'OP-06'))) || ':' || zz.cls('K8'),
  '^ok:OP-06:done:manual \| ok \| ok:OP-06:done:manual:x5 \| ok:OP-06:done:manual$');

-- ---------- (E) hisobot qilinmagan sarf va «karta xarajat emas» ----------
-- sarf: K2 80 000 (chek x3), K3 120 000, K4 250 000 (chek x1), K7 40 000, K8 77 000; qaytgan pul K6 20 000 (eng eski ochiq sarf K3 dan)
select zz.chk('E1 karta holati: to''ldirish / sarf / bank xizmati / chek bilan / hisobot qilinmagan / soni / muddati o''tgan (10 ish kuni) / summasi',
  zz.sum(zz.card('U_FM', current_setting('zz.cid'))) || ' | ' || (zz.card('U_FM', current_setting('zz.cid')) ->> 'oldestDay') || ':'
  || (zz.card('U_FM', current_setting('zz.cid')) ->> 'oldestWorkDays') || ':' || trim_scale((zz.card('U_FM', current_setting('zz.cid')) ->> 'balance')::numeric),
  '^500000/567000/5000/330000/217000/3/2/177000 \| 2027-01-11:22:-52000$');

select zz.chk('E2 tafsilot: ochiq sarflar FIFO (qaytgan pul K3 dan), yoshi va muddati; chek bilan yopilganlar; qaytgan pul; biriktiriladigan cheklar (x4, x5)',
  (select string_agg((o ->> 'lineId') || ':' || trim_scale((o ->> 'rest')::numeric) || ':' || (o ->> 'workDays') || ':' || (o ->> 'overdue'), ',')
     from jsonb_array_elements(zz.js(zz.det('U_ACC', current_setting('zz.cid'))) -> 'open') o) || ' | '
  || (select string_agg((o ->> 'lineId') || ':' || (o ->> 'docId') || ':' || left(o ->> 'docLabel', 11), ',' order by o ->> 'lineId')
        from jsonb_array_elements(zz.js(zz.det('U_ACC', current_setting('zz.cid'))) -> 'reported') o) || ' | '
  || (select string_agg(o ->> 'lineId', ',') from jsonb_array_elements(zz.js(zz.det('U_ACC', current_setting('zz.cid'))) -> 'refunds') o) || ' | '
  || (select string_agg(o ->> 'id', ',') from jsonb_array_elements(zz.js(zz.det('U_ACC', current_setting('zz.cid'))) -> 'docs') o) || ' | '
  || zz.h(zz.det('U_ACC', 'A1')) || ' | ' || zz.h(zz.det('U_KAS', current_setting('zz.cid'))),
  '^K3:100000:22:true,K8:77000:12:true,K7:40000:4:false \| K2:x3:Karta cheki,K4:x1:Karta cheki \| K6 \| x5,x4 \| fin:card_missing \| fin:bank_rights$');

select zz.chk('E3 karta xarajat emas: karta qatorlarida EX (EX-40 dan boshqa) yo''q; RP-09 matritsasi karta qatorlaridan o''zgarmadi; kassa 4230 qoldig''iga tegmaydi',
  zz.q($q$select count(*)::text from public.fin_bank_lines l join public.fin_bank_accounts a on a.id = l."accountId"
           where a.kind = 'card' and l."articleId" like 'EX-%' and l."articleId" <> 'EX-40'$q$) || ' | '
  || (zz.as('U_DIR', $q$select public.fin_matrix('calendar', 2027)::text$q$) = current_setting('zz.m0'))::text || ' | '
  || trim_scale(app.kassa_acc_open('staff:st1')),
  '^0 \| true \| 0$');

select zz.chk('E4 chek biriktirilgach ochiq sarf kamayadi (K7 — x4); qaytgan pul hamon eng eski sarfdan',
  (select zz.h(zz.set('U_FM', jsonb_build_object('id', 'K7', 'articleId', 'OP-06', 'linkSrc', 'exp', 'linkId', 'x4'))))
  || ' | ' || zz.q(format($q$select string_agg(coalesce(f."lineId", '-') || ':' || trim_scale(f.rest), ',') from app.fin_card_open(%L) f$q$, current_setting('zz.cid'))),
  '^ok \| K3:100000,K8:77000$');

-- ---------- (F) sozlama, ketgan ega, jurnal ----------
select zz.chk('F1 muddat sozlamasi: Moliya menejeri — rad, 0 — rad, Direktor 30 — yozildi (muddati o''tgani 0); 12 — K8 (12 ish kuni) muddatida, K3 — o''tgan',
  zz.h(zz.as('U_FM', $q$select public.fin_org_set('{"cardDays":5}')::text$q$)) || ' | '
  || zz.h(zz.as('U_DIR', $q$select public.fin_org_set('{"cardDays":0}')::text$q$)) || ' | '
  || zz.h(zz.as('U_DIR', $q$select public.fin_org_set('{"cardDays":30}')::text$q$)) || ':' || zz.q('select app.fin_card_days()::text') || ':' || (zz.card('U_FM', current_setting('zz.cid')) ->> 'overdueN') || ' | '
  || zz.h(zz.as('U_DIR', $q$select public.fin_org_set('{"cardDays":12}')::text$q$)) || ':' || (zz.card('U_FM', current_setting('zz.cid')) ->> 'overdueN'),
  '^ERR 42501 .* \| ERR 22023 \[\] fin_org_set: cardDays.* \| ok:30:0 \| ok:1$');

select zz.chk('F2 egasi ishdan ketsa — kartada belgi; o''zgarishlar jurnalida karta hisobi (tur va egasi)',
  (select (zz.card('U_FM', current_setting('zz.cid')) ->> 'holderLeft') from (select zz.q($q$update public.staff set "payStatus" = 'chiqdi' where id = 'st1' returning id$q$)) x) || ' | '
  || (select count(*) from public.change_log l where l.tbl = 'fin_bank_accounts' and l.row_id = current_setting('zz.cid') and l.op = 'INSERT') || ':'
  || (select count(*) from public.change_log l where l.tbl = 'fin_bank_accounts' and l.row_id = current_setting('zz.cid') and l.op = 'UPDATE' and l.changes ? 'holder'),
  '^true \| 1:2$');

select zz.chk('F3 qaytgan pul ochiq sarfdan ko''p bo''lsa — ortiqcha qism alohida manfiy qator (hisobot qilinmagan sarf manfiy)',
  zz.own($q$insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "partyName", purpose, hash, state, "articleId", "classSrc")
            select 'K9', id, 'I2', '2027-02-05', 'in', 300000, 'Sinov Market', 'Возврат', md5('K9') || md5('k9'), 'auto', 'OP-06', 'manual'
              from public.fin_bank_accounts where kind = 'card' returning id$q$) || ' | '
  || zz.q(format($q$select string_agg(coalesce(f."lineId", '-') || ':' || trim_scale(f.rest), ',') from app.fin_card_open(%L) f$q$, current_setting('zz.cid'))) || ' | '
  || trim_scale((zz.card('U_FM', current_setting('zz.cid')) ->> 'unreported')::numeric) || ':' || (zz.card('U_FM', current_setting('zz.cid')) ->> 'unreportedN'),
  '^K9 \| -:-123000 \| -123000:0$');

-- ---------- (G) audit 2026-12-15 (A6-F8): ikki faol karta — chek kartaga / egasiga bog'lanmagan, avtomatik moslanmaydi ----------
select set_config('zz.c2', zz.js(zz.save('U_ACC', '{"account":"22618000000000000022","mfo":"00101","bankName":"Sinov bank","name":"O''qituvchi kartasi","kind":"card","holder":"teachers:tch1","openingBalance":0}')) ->> 'id', true);
set local session_replication_role = replica;
insert into public.fin_bank_imports (id, "accountId", "periodFrom", "periodTo", "linesTotal", "linesNew", "linesDup", "linesEarly", "balanceCheck", "chainCheck")
  values ('I3', current_setting('zz.c2'), '2027-01-21', '2027-01-21', 1, 1, 0, 0, 'none', 'none');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash) values
  ('L1', current_setting('zz.c2'), 'I3', '2027-01-21', 'out', 77000, '', 'Sinov Market', 'Xarid', md5('L1') || md5('l1'));
set local session_replication_role = origin;
select zz.chk('G1 F8: ikki faol karta — x5 cheki (summa, ±3 kun mos) qaysi kartaniki ekani noma''lum: avtomatik moslanmaydi (sarf — OP-06 tavsiyasi); nomzodlarda bor, qo''lda biriktiriladi',
  coalesce(zz.js(zz.as('U_ACC', format('select public.fin_bank_auto(%L::jsonb)::text', jsonb_build_object('accountId', current_setting('zz.c2'))))) #>> '{counts,auto}', 'x') || ' | '
  || zz.cls('L1') || ' | '
  || coalesce((select string_agg(c ->> 'id', ',') from jsonb_array_elements(zz.js(zz.as('U_ACC', $q$select public.fin_bank_candidates('L1')::text$q$))) c), '-') || ' | '
  || zz.h(zz.set('U_FM', jsonb_build_object('id', 'L1', 'articleId', 'OP-06', 'linkSrc', 'exp', 'linkId', 'x5'))) || ':' || zz.cls('L1'),
  '^1 \| OP-06:auto:rule \| x5 \| ok:OP-06:done:manual:x5$');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
