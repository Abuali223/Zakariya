-- =====================================================================
-- test-audit-12-c4.sql — qayta audit 2026-12-17, C4 to'plami (kassa / bank / karta / xarajat) tuzatishlari sinovi:
--   (A) R5-1: xarajat hujjati «Tuzatish» (fin_exp_save replaces) yoki bekor qilinganda (fin_exp_void) bog'langan bank / karta ko'chirmasi
--       qatori yangi hujjatga o'tadi (o'sha usul, summa, ±30 kun) yoki qarori bekor qilinib qayta tasniflanadi; bosh kitob — yangi statiya,
--       karta cheki — 4230 [E egasi]; bekor hujjatga bog'liq qolgan (eski) qator — sverka ogohlantirishi, karta sarfi — hisobot qilinmagan;
--   (B) R5-2: RP-10 kontragent ko'chirmasi va RP-09 matritsasi — boshqa manbaga bog'lanmagan tasdiqlangan bank qatorlari (ichki o'tkazma,
--       maosh / avans, korporativ karta qatorlarisiz);
--   (C) R5-3: bank orqali INPS — alohida statiya OP-25 (6520, TX INPS): maosh soliqlari moduli «kam to'langan» demaydi;
--   (D) R5-6: «oldingi qaror» tavsiyasi — tomon tarixida bir nechta statiya bo'lsa (g'aznachilik hisobi) avval iboralar (tizim qoidalari);
--   (E) R5-4: ota-onaga bank orqali qaytarish «↩ Qaytarish» yozuviga bog'lanadi (linkSrc 'refund') — bosh kitobda o'quvchi (S) kaliti,
--       4010 − 6310 solishtiruvi farqsiz; bog'lanmagani — ogohlantirish;
--   (F) R5-5: bank (karta emas) hisobida OP-06 / OP-07 — rad (hisobdorsiz 4230); qoida tavsiyasi ham qo'llanmaydi; eski qator — ogohlantirish;
--   (H) R4-4: qaytarib berilgan ('refunded') biriktirilmagan Click to'lovi kabinet solishtiruvida (fin_rc_items / fin_rc_days) va RP-11 da
--       tushum bo'lib qoladi (5710 kanal oyi bilan bir xil);
--   (G) R6-1 (bank qismi) va R5-1: yopilgan davrdagi bank qatori qayta tasniflanmaydi / bekor qilinmaydi, unga bog'langan xarajat hujjati
--       bekor qilinmaydi (fin:locked).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-audit-12-c4.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Nomlar, hisob raqamlari va summalar to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
--   5710 kanal oyini yopish poygasi (R8-6) — alohida: migration/test-audit-12-c4-race.sh.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.fin_bank_accounts) or exists (select 1 from public.fin_exp_docs)
     or exists (select 1 from public.payments) then
    raise exception 'test-audit-12-c4.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;
-- ma'lumotni to'g'ridan-to'g'ri yozish (triggerlarsiz — eski / buzilgan holatni taqlid qiladi)
create or replace function zz.raw(p_q text) returns text language plpgsql as $$
declare r text;
begin
  set local session_replication_role = replica;
  execute p_q into r;
  set local session_replication_role = origin;
  return coalesce(r, '<null>');
end $$;
-- xato matnidan maslahat kodi (xatosiz — 'ok')
create or replace function zz.h(p text) returns text language sql as $$
  select coalesce(nullif(substring(p from '^ERR [0-9A-Z]{5} \[([^]]*)\]'), ''), case when p like 'ERR%' then p else 'ok' end) $$;
-- bank: hisob, ko'chirma qatori, yuklash, qatorni belgilash, tasdiqlash, tasnif qisqachasi
create or replace function zz.acc(p_uid text, p jsonb) returns text language sql as $$
  select coalesce(zz.js(zz.as(p_uid, format('select public.fin_bank_account_save(%L::jsonb)::text', p::text))) ->> 'id', 'ERR') $$;
create or replace function zz.l(p_day text, p_dir text, p_amount numeric, p_doc text, p_name text, p_stir text, p_acc text, p_purpose text)
returns jsonb language sql as $$
  select jsonb_build_object('day', p_day, 'dir', p_dir, 'amount', p_amount, 'docNo', p_doc, 'partyName', p_name, 'partyStir', p_stir,
                            'partyAccount', p_acc, 'partyMfo', case when p_acc <> '' then '00101' else '' end, 'purpose', p_purpose) $$;
create or replace function zz.imp(p_uid text, p_acc text, p_lines jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_import(%L::jsonb)::text',
                             jsonb_build_object('accountId', p_acc, 'fileName', 'sinov.csv', 'lines', p_lines)::text)) $$;
create or replace function zz.ln(p_acc text, p_doc text) returns text language sql as $$
  select l.id from public.fin_bank_lines l where l."accountId" = p_acc and l."docNo" = p_doc $$;
create or replace function zz.set(p_uid text, p jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_bank_line_set(%L::jsonb)::text', p::text)) $$;
create or replace function zz.conf(p_uid text, p_ids text[]) returns text language sql as $$
  select coalesce(zz.js(zz.as(p_uid, format('select public.fin_bank_confirm(%L::jsonb)::text',
           jsonb_build_object('items', (select jsonb_agg(jsonb_build_object('id', l.id, 'rev', l.rev)) from public.fin_bank_lines l where l.id = any(p_ids)))::text)))
           ->> 'confirmed', 'ERR') $$;
create or replace function zz.cls(p_id text) returns text language sql as $$
  select coalesce("articleId", '-') || ':' || state || ':' || coalesce("classSrc", '-') || ':' || coalesce("linkSrc", '-') || '/' || coalesce("linkId", '-')
    from public.fin_bank_lines where id = p_id $$;
-- xarajat hujjati
create or replace function zz.save(p_uid text, p jsonb) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_exp_save(%L::jsonb)::text', p::text)) $$;
create or replace function zz.void(p_uid text, p_id text, p_reason text) returns text language sql as $$
  select zz.as(p_uid, format('select public.fin_exp_void(%L, %L)::text', p_id, p_reason)) $$;
create table if not exists zz.v (k text primary key, v text);
truncate zz.v;
create or replace function zz.put(p_k text, p_v text) returns text language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; return p_v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.id(p_k text) returns text language sql as $$ select coalesce(zz.js(zz.get(p_k)) ->> 'id', zz.get(p_k)) $$;
-- bosh kitob: sverka, manbaning amaldagi yozuvi (hisob D/K summa:statiya{tahlil}), ochiq muammo darajasi
create or replace function zz.sync() returns text language plpgsql as $$
declare v jsonb;
begin
  v := app.fin_gl_sync('test', 'U_ACC', false);
  return (v ->> 'posted') || '/' || (v ->> 'reversed') || '/' || (v ->> 'unchanged') || '/' || (v ->> 'late') || '/' || (v ->> 'failed');
end $$;
create or replace function zz.ent(p_id text) returns text language sql as $$
  select coalesce((select string_agg(
            l.account || case when l.debit <> 0 then 'D' || trim_scale(l.debit) else 'K' || trim_scale(l.credit) end
            || coalesce(':' || l."articleId", '')
            || coalesce('{' || (select string_agg(k || '=' || (l.analytics ->> k), ',' order by k) from jsonb_object_keys(l.analytics) k) || '}', ''),
            ';' order by l."lineNo")
     from public.gl_lines l where l."entryId" = p_id), '-') $$;
create or replace function zz.cur(p_type text, p_id text, p_kind text default 'post') returns text language sql as $$
  select coalesce((select zz.ent(e.id) from public.gl_entries e
                    where e."sourceType" = p_type and e."sourceId" = p_id and e."sourceKind" = p_kind
                      and not exists (select 1 from public.gl_entries x where x."reversalOf" = e.id)
                    order by e."sourceVer" desc limit 1), '-') $$;
create or replace function zz.prob(p_kind text, p_sid text) returns text language sql as $$
  select coalesce((select p.level from public.gl_sync_problems p where p.kind = p_kind and p."sourceId" = p_sid and p."resolvedAt" is null), '-') $$;
-- solishtiruv (F4.10): bo'lim kalitlari bo'yicha farqlilar (kalit=gl/sub)
create or replace function zz.recon(p_to date, p_sec text, p_keys text[]) returns text language plpgsql as $$
declare r text;
begin
  perform app.fin_gl_recon_calc(p_to);
  select coalesce(string_agg(coalesce(nullif(x.key, ''), '<bo''sh>') || '=' || trim_scale(x.gl) || '/' || trim_scale(x.sub), ',' order by x.key), 'farqsiz') into r
    from pg_temp.gl_recon x where x.sec = p_sec and x.key = any(p_keys) and x.gl <> x.sub;
  return r;
end $$;
-- korporativ karta holati (bitta karta)
create or replace function zz.card(p_uid text, p_acc text) returns jsonb language sql as $$
  select c from jsonb_array_elements(zz.js(zz.as(p_uid, 'select public.fin_card_state()::text')) -> 'cards') c where c ->> 'id' = p_acc $$;
-- RP-09 matritsasi qatori: statiya × usul — 12 oy
create or replace function zz.mx(p_m jsonb, p_dir text, p_art text, p_method text) returns text language sql as $$
  select coalesce((select (r -> 'm' -> p_method)::text from jsonb_array_elements(p_m -> 'rows') r
                    where r ->> 'dir' = p_dir and coalesce(r ->> 'articleId', '') = p_art), '-') $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.staff (id, "staffId", name, position) values ('st1', 'IQX-T1', 'Sinov Zavxoz', 'Zavxoz');
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1', 'T-1', 'Sinov A', 5, 'A', 'uz', '', 1, '[]');
insert into public.fin_counterparties (id, kind, name, stir, account, mfo, active) values
  ('cp1', 'supplier', 'Sinov Kanstovar MChJ', '300000001', '', '', true),
  ('cp2', 'supplier', 'Sinov Ijara MChJ', '300000002', '00208000900000000777', '00102', true);
-- (C) maosh soliqlari: yanvar vedomosti (test-fin-paytax.sql dagi kabi; jami JShDS 690 000, INPS 5 750, ijtimoiy soliq 690 000)
insert into public.teachers (id, "teacherId", name, pauses) values ('t1', 'T001', 'Sinov Ustoz Bir', '[]'), ('t2', 'T002', 'Sinov Ustoz Ikki', '[]');
insert into public.staff (id, "staffId", name, position) values ('s1', 'S001', 'Sinov Kassir Xodim', 'Kassir'),
  ('s2', 'S002', 'Sinov Qorovul', 'qorovul'), ('s3', 'S003', 'Sinov Yangi Lavozim', 'Sinovchi');
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('2027-01', 'approved', 'U_DIR', '2027-01-31 18:00+05');
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, deduction, "subBonus", advance, payable, pit) values
  ('2027-01__teacher__T001', '2027-01', 'teacher', 'T001', 't1', 'Sinov Ustoz Bir', 3000000, 100000, 50000, 0, 2596000, 354000),
  ('2027-01__teacher__T002', '2027-01', 'teacher', 'T002', 't2', 'Sinov Ustoz Ikki', 2000000, 0, 0, 0, 2000000, 0),
  ('2027-01__staff__S001', '2027-01', 'staff', 'S001', 's1', 'Sinov Kassir Xodim', 1500000, 0, 0, 0, 1320000, 180000),
  ('2027-01__staff__S002', '2027-01', 'staff', 'S002', 's2', 'Sinov Qorovul', 1000000, 1200000, 0, 0, 0, 0),
  ('2027-01__staff__S003', '2027-01', 'staff', 'S003', 's3', 'Sinov Yangi Lavozim', 800000, 0, 0, 0, 704000, 96000),
  ('2027-01__staff__S009', '2027-01', 'staff', 'S009', null, 'Sinov Kartasiz', 500000, 0, 0, 0, 440000, 60000);
set local session_replication_role = origin;
select zz.clock('2027-02-10 10:00+05');

-- ===================== (A) R5-1: xarajat hujjati tuzatilsa / bekor qilinsa — bog'langan ko'chirma qatori =====================
-- A.1 korporativ karta (egasi — staff:st1): to'ldirish 1 000 000, sarf 250 000 va 90 000
select zz.put('card', zz.acc('U_ACC', '{"account":"22618000000000000011","mfo":"00101","bankName":"Sinov bank","name":"Zavxoz kartasi","kind":"card","holder":"staff:st1","openingBalance":0}'));
select zz.put('card_imp', zz.imp('U_ACC', zz.get('card'), jsonb_build_array(
  zz.l('2027-02-01', 'in', 1000000, 'k1', 'Sinov Bank', '', '', 'Пополнение корпоративной карты'),
  zz.l('2027-02-03', 'out', 250000, 'k2', 'SINOV MARKET', '', '', 'Покупка'),
  zz.l('2027-02-04', 'out', 90000, 'k3', 'SINOV MARKET', '', '', 'Покупка'))));
select zz.put('cd1', zz.save('U_FM', '{"clientRef":"ref-c4-card-0001","method":"card","date":"2027-02-03","docNo":"71","lines":[{"articleId":"EX-20","amount":250000,"note":"xojalik mollari"}]}'));
select zz.put('k2_link', zz.set('U_FM', jsonb_build_object('id', zz.ln(zz.get('card'), 'k2'), 'articleId', 'OP-06', 'linkSrc', 'exp', 'linkId', zz.id('cd1'))));
select zz.put('cd2', zz.save('U_FM', format('{"clientRef":"ref-c4-card-0002","method":"card","date":"2027-02-03","docNo":"71","replaces":"%s","lines":[{"articleId":"EX-32","amount":250000,"note":"kanstovar"}]}', zz.id('cd1'))::jsonb));
select zz.chk('A1 karta cheki tuzatildi — karta sarfi qatori yangi chekka bog''landi (OP-06, tasdiqlangan); yangi chek «biriktiriladigan»lar ro''yxatida emas',
  zz.h(zz.get('k2_link')) || ' ' || (zz.js(zz.get('cd2')) ->> 'status') || ' | '
  || replace(zz.cls(zz.ln(zz.get('card'), 'k2')), zz.id('cd2'), 'CD2') || ' | '
  || coalesce((select string_agg(case when d ->> 'id' = zz.id('cd2') then 'CD2' else d ->> 'id' end, ',')
                 from jsonb_array_elements(zz.js(zz.as('U_FM', format('select public.fin_card_detail(%L)::text', zz.get('card')))) -> 'docs') d), '-'),
  '^ok posted \| OP-06:done:manual:exp/CD2 \| -$');
select zz.put('k3_conf', zz.conf('U_ACC', array[zz.ln(zz.get('card'), 'k3')]));
select zz.put('syncA1', zz.sync());
select zz.chk('A2 bosh kitob: yangi chek — Dt xarajat Kt 4230 [E egasi], ogohlantirish yo''q; 4230 egasi va bo''sh kalit bo''yicha farqsiz',
  zz.get('k3_conf') || ' | ' || zz.cur('exp_doc', zz.id('cd2')) || ' | ' || zz.prob('card_receipt_unlinked', zz.id('cd2')) || ' | '
  || zz.recon('2027-02-28', 'acc', array['', 'staff:st1']),
  '^1 \| 4230K250000\{E=staff:st1\};9420D250000:EX-32 \| - \| farqsiz$');
select zz.put('cd2_void', zz.void('U_FM', zz.id('cd2'), 'Soxta chek aniqlandi'));
select zz.chk('A3 chek bekor qilindi — karta sarfi qatori qayta ochildi (OP-06 tavsiyasi, chek yo''q), hisobot qilinmagan sarf 340 000, hisobot berilgan 0',
  zz.h(zz.get('cd2_void')) || ' | ' || zz.cls(zz.ln(zz.get('card'), 'k2')) || ' | '
  || trim_scale((zz.card('U_FM', zz.get('card')) ->> 'unreported')::numeric) || '/' || trim_scale((zz.card('U_FM', zz.get('card')) ->> 'reported')::numeric),
  '^ok \| OP-06:auto:rule:-/- \| 340000/0$');
-- A.2 bank o'tkazmasi: hujjat EX-20 (300 000, № 15) → ko'chirma qatori tizim tomonidan moslandi va tasdiqlandi → tuzatish EX-32
select zz.put('bank1', zz.acc('U_ACC', '{"account":"20208000000000000001","mfo":"00101","bankName":"Sinov bank","name":"Asosiy hisob"}'));
select zz.put('bd1', zz.save('U_FM', '{"clientRef":"ref-c4-bank-0001","method":"bank","date":"2027-02-02","counterpartyId":"cp1","docNo":"15","lines":[{"articleId":"EX-20","amount":300000,"note":"tovar"}]}'));
select zz.put('bank1_imp', zz.imp('U_ACC', zz.get('bank1'), jsonb_build_array(
  zz.l('2027-02-02', 'out', 300000, '15', 'SINOV KANSTOVAR', '', '', 'Оплата за товар по счету 15'))));
select zz.put('b15_conf', zz.conf('U_ACC', array[zz.ln(zz.get('bank1'), '15')]));
select zz.put('syncA2', zz.sync());
select zz.put('bd2', zz.save('U_FM', format('{"clientRef":"ref-c4-bank-0002","method":"bank","date":"2027-02-02","counterpartyId":"cp1","docNo":"15","replaces":"%s","lines":[{"articleId":"EX-32","amount":300000,"note":"kanstovar"}]}', zz.id('bd1'))::jsonb));
select zz.put('syncA3', zz.sync());
select zz.chk('A4 bank xarajat hujjati tuzatildi — qator yangi hujjatga o''tdi (statiya EX-32, tasdiq saqlandi); bosh kitob — yangi statiya, «bog''lanmagan hujjat» muammosi yo''q',
  zz.get('b15_conf') || ' ' || (zz.js(zz.get('bd2')) ->> 'status') || ' | ' || replace(zz.cls(zz.ln(zz.get('bank1'), '15')), zz.id('bd2'), 'BD2') || ' | '
  || zz.cur('bank_line', zz.ln(zz.get('bank1'), '15')) || ' | ' || zz.prob('bank_exp_unlinked', zz.id('bd2')),
  '^1 posted \| EX-32:done:match:exp/BD2 \| 5110K300000:EX-32\{B=ba_[0-9a-f]+\};9420D300000:EX-32\{C=cp1\} \| -$');
select zz.put('bd2_void', zz.void('U_FM', zz.id('bd2'), 'Xato kiritilgan'));
select zz.put('syncA4', zz.sync());
select zz.chk('A5 bank hujjati bekor qilindi — qator qarori bekor (ochiq, tasdiq kutadi), bosh kitobdan storno',
  zz.h(zz.get('bd2_void')) || ' | ' || zz.cls(zz.ln(zz.get('bank1'), '15')) || ' | ' || zz.cur('bank_line', zz.ln(zz.get('bank1'), '15')) || ' | '
  || zz.prob('bank_unconfirmed', zz.ln(zz.get('bank1'), '15')),
  '^ok \| -:open:-:-/- \| - \| warn$');
-- A.3 eski (tuzatishdan oldin yozilgan) holat: qator bekor qilingan hujjatga bog'liq qolgan — sverka ogohlantiradi, karta sarfi hisobot qilinmagan
select zz.raw($q$
  insert into public.fin_exp_docs (id, origin, method, date, "partyName", "docNo", amount, lines, status, "clientRef", "createdAt", "voidReason", "voidedAt") values
    ('xv_card', 'form', 'card', '2027-02-05', 'Sinov Market', '81', 60000, '[{"lineNo":1,"articleId":"EX-20","amount":60000}]', 'void', 'ref-c4-xv-card', '2027-02-05 12:00+05', 'Bekor', '2027-02-06 12:00+05'),
    ('xv_bank', 'form', 'bank', '2027-02-05', 'Sinov Kanstovar', '82', 45000, '[{"lineNo":1,"articleId":"EX-32","amount":45000}]', 'void', 'ref-c4-xv-bank', '2027-02-05 12:00+05', 'Bekor', '2027-02-06 12:00+05')
  returning 'ok'$q$);
select zz.raw(format($q$
  insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash, state, "articleId", "linkSrc", "linkId", "classSrc", "decidedAt") values
    ('bl_xv_card', %L, (select "importId" from public.fin_bank_lines where id = %L), '2027-02-05', 'out', 60000, 'k9', 'SINOV MARKET', 'Покупка',
     md5('bl_xv_card') || md5('xbl_xv_card'), 'done', 'OP-06', 'exp', 'xv_card', 'manual', '2027-02-06 12:00+05'),
    ('bl_xv_bank', %L, (select "importId" from public.fin_bank_lines where id = %L), '2027-02-05', 'out', 45000, '82', 'SINOV KANSTOVAR', 'Оплата',
     md5('bl_xv_bank') || md5('xbl_xv_bank'), 'done', 'EX-32', 'exp', 'xv_bank', 'match', '2027-02-06 12:00+05')
  returning 'ok'$q$, zz.get('card'), zz.ln(zz.get('card'), 'k2'), zz.get('bank1'), zz.ln(zz.get('bank1'), '15')));
select zz.put('syncA5', zz.sync());
select zz.chk('A6 bekor hujjatga bog''liq qolgan qator: sverka ogohlantiradi (bank va karta); karta sarfi hisobot qilinmagan ro''yxatda, «hisobot berilgan»da yo''q',
  zz.prob('bank_exp_void', 'bl_xv_bank') || '/' || zz.prob('bank_exp_void', 'bl_xv_card') || ' | '
  || coalesce(zz.q(format($q$select string_agg(f."lineId", ',') from app.fin_card_open(%L) f where f."lineId" = 'bl_xv_card'$q$, zz.get('card'))), '-') || ' | '
  || coalesce((select string_agg(o ->> 'lineId', ',') from jsonb_array_elements(zz.js(zz.as('U_FM', format('select public.fin_card_detail(%L)::text', zz.get('card')))) -> 'reported') o
               where o ->> 'lineId' = 'bl_xv_card'), '-'),
  '^warn/warn \| bl_xv_card \| -$');

-- ===================== (B) R5-2: RP-10 va RP-09 — bank ko'chirmasi operatsiyalari =====================
select zz.put('bank2', zz.acc('U_ACC', '{"account":"20208000000000000002","mfo":"00101","bankName":"Sinov bank","name":"Ikkinchi hisob","openingBalance":20000000}'));
select zz.put('bank2_imp', zz.imp('U_ACC', zz.get('bank2'), jsonb_build_array(
  zz.l('2027-02-03', 'out', 5000000, '21', 'SINOV IJARA MCHJ', '300000002', '00208000900000000777', 'Оплата за аренду помещения за февраль 2027'),
  zz.l('2027-02-05', 'in', 200000, '7', 'SINOV IJARA MCHJ', '300000002', '00208000900000000777', 'Возврат переплаты по аренде'),
  zz.l('2027-02-06', 'out', 500000, '22', 'Sinov Bank', '', '', 'Пополнение корпоративной карты'),
  zz.l('2027-02-07', 'out', 1000000, '23', 'Sinov Bank', '', '', 'Заработная плата за январь 2027'))));
select zz.put('bank2_conf', zz.conf('U_ACC', array(select id from public.fin_bank_lines where "accountId" = zz.get('bank2'))));
select zz.chk('B0 tasniflandi va tasdiqlandi: ijara EX-10 (kontragent), qaytgan pul OP-17, karta to''ldirish OP-04, maosh OP-09',
  zz.get('bank2_conf') || ' | ' || (select string_agg(l."docNo" || '=' || coalesce(l."articleId", '-') || ':' || coalesce(l."counterpartyId", '-'), ',' order by l."docNo")
                                      from public.fin_bank_lines l where l."accountId" = zz.get('bank2')),
  '^4 \| 21=EX-10:cp2,22=OP-04:-,23=OP-09:-,7=OP-17:cp2$');
select zz.put('rp10', zz.as('U_ACC', $q$select public.fin_cp_statement('cp2', '2027-02-01', '2027-02-28')::text$q$));
select zz.chk('B1 RP-10: kontragent bilan bank operatsiyalari (ijara to''lovi va qaytgan pul) ko''chirmada',
  coalesce((zz.js(zz.get('rp10')) #>> '{totals,in}') || '/' || (zz.js(zz.get('rp10')) #>> '{totals,out}') || '/' || (zz.js(zz.get('rp10')) #>> '{totals,n}'), zz.get('rp10')) || ' | '
  || coalesce((select string_agg((r ->> 'src') || ':' || (r ->> 'method') || ':' || (r -> 'arts' ->> 0) || ':' || (r ->> 'in') || ':' || (r ->> 'out'), ',' order by r ->> 'day')
                 from jsonb_array_elements(zz.js(zz.get('rp10')) -> 'rows') r), '-'),
  '^200000/5000000/2 \| bank:bank:EX-10:0:5000000,bank:bank:OP-17:200000:0$');
select zz.put('rp09', zz.as('U_ACC', $q$select public.fin_matrix('calendar', 2027)::text$q$));
select zz.chk('B2 RP-09: bank manbasi — ijara (EX-10) va qaytgan pul (OP-17) fevralda; ichki o''tkazma (OP-04) va maosh (OP-09, maosh to''lovlari manbasida) — yo''q',
  coalesce((select string_agg(s ->> 'key', ',') from jsonb_array_elements(zz.js(zz.get('rp09')) -> 'sources') s where s ->> 'key' = 'bank'), '-') || ' | '
  || zz.mx(zz.js(zz.get('rp09')), 'out', 'EX-10', 'bank') || ' | ' || zz.mx(zz.js(zz.get('rp09')), 'in', 'OP-17', 'bank') || ' | '
  || zz.mx(zz.js(zz.get('rp09')), 'out', 'OP-04', 'bank') || ' | ' || zz.mx(zz.js(zz.get('rp09')), 'out', 'OP-09', 'bank'),
  '^bank \| \[0, 5000000, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0\] \| \[0, 200000, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0\] \| - \| -$');

-- ===================== (E) R5-4: ota-onaga bank orqali qaytarish — o'quvchi kaliti =====================
set local session_replication_role = replica;
insert into public.student_credit (id, credit) values ('T-1', 500000);
set local session_replication_role = origin;
select zz.put('e_base', app.fin_gl_insert('manual', '2027-02-01', 'Sinov: avans bank orqali',
  '[{"account":"5110","debit":500000,"articleId":"IN-01","analytics":{"B":"x"}},{"account":"6310","credit":500000,"analytics":{"S":"T-1"}}]'::jsonb, null, null, 'U_ACC') ->> 'id');
select zz.put('e_ref', zz.as('U_DIR', $q$select public.fin_refund_credit('{"sid":"T-1","amount":200000,"method":"bank","reason":"Ota-ona arizasi","payee":"Sinov Ota Onasi","clientRef":"rf-c4-0001"}')::text$q$));
-- sinov soati: qaytarish yozuvi «hozir» (fin_now) bilan — jonli bazada now() bilan bir xil
select zz.raw(format($q$update public.refunds set "createdAt" = '2027-02-10 10:05+05' where id = %L returning 'ok'$q$, zz.id('e_ref')));
select zz.put('bank5', zz.acc('U_ACC', '{"account":"20208000000000000005","mfo":"00101","bankName":"Sinov bank","name":"Qaytarish hisobi"}'));
select zz.put('bank5_imp', zz.imp('U_ACC', zz.get('bank5'), jsonb_build_array(
  zz.l('2027-02-10', 'out', 200000, '51', 'SINOV OTA ONASI', '', '86000000000000000002', 'Возврат денежных средств (avans) по заявлению'))));
select zz.chk('E1 bank qatori «↩ Qaytarish» yozuviga moslandi (OP-15, linkSrc refund)',
  replace(zz.cls(zz.ln(zz.get('bank5'), '51')), zz.id('e_ref'), 'REF'), '^OP-15:auto:match:refund/REF$');
select zz.put('e_conf', zz.conf('U_ACC', array[zz.ln(zz.get('bank5'), '51')]));
select zz.put('syncE1', zz.sync());
select zz.chk('E2 bosh kitob: Dt 6310 [S o''quvchi] Kt 5110; 4010 − 6310 solishtiruvi o''quvchi va bo''sh kalit bo''yicha farqsiz',
  zz.get('e_conf') || ' | ' || zz.cur('bank_line', zz.ln(zz.get('bank5'), '51')) || ' | ' || zz.recon('2027-02-28', 'st', array['', 'T-1']),
  '^1 \| 5110K200000:OP-15\{B=ba_[0-9a-f]+\};6310D200000:OP-15\{S=T-1\} \| farqsiz$');
select zz.put('bank5_imp2', zz.imp('U_ACC', zz.get('bank5'), jsonb_build_array(
  zz.l('2027-02-10', 'out', 150000, '52', 'SINOV OTA ONASI 2', '', '86000000000000000003', 'Возврат средств родителю'))));
select zz.put('e_conf2', zz.conf('U_ACC', array[zz.ln(zz.get('bank5'), '52')]));
select zz.put('syncE2', zz.sync());
select zz.chk('E3 qaytarish yozuviga bog''lanmagan OP-15 qatori — ogohlantirish (o''quvchi kaliti yo''q, oy qulfini to''sadi)',
  zz.cls(zz.ln(zz.get('bank5'), '52')) || ' | ' || zz.prob('bank_refund_party', zz.ln(zz.get('bank5'), '52')),
  '^OP-15:done:rule:-/- \| warn$');

-- ===================== (F) R5-5: bank hisobida hisobdor avansi (OP-06 / OP-07) =====================
select zz.put('bank6', zz.acc('U_ACC', '{"account":"20208000000000000006","mfo":"00101","bankName":"Sinov bank","name":"Xo''jalik hisobi"}'));
select zz.put('bank6_imp', zz.imp('U_ACC', zz.get('bank6'), jsonb_build_array(
  zz.l('2027-02-04', 'out', 300000, '41', 'SINOV XODIM', '', '86000000000000000001', 'Подотчет на хоз. нужды'),
  zz.l('2027-02-05', 'in', 12000, '42', 'SINOV XODIM', '', '86000000000000000001', 'Qaytarilgan hisobdor qoldiq'))));
select zz.chk('F1 bank hisobi qatoriga OP-06 (chiqim) va OP-07 (kirim) — rad (hisobdor xodimsiz 4230)',
  zz.h(zz.set('U_ACC', jsonb_build_object('id', zz.ln(zz.get('bank6'), '41'), 'articleId', 'OP-06', 'note', 'Xodimga hisobdor avans'))) || ' | '
  || zz.h(zz.set('U_ACC', jsonb_build_object('id', zz.ln(zz.get('bank6'), '42'), 'articleId', 'OP-07', 'note', 'Qoldiq qaytdi'))) || ' | '
  || zz.cls(zz.ln(zz.get('bank6'), '41')),
  '^fin:bank_accountable \| fin:bank_accountable \| -:open:-:-/-$');
select zz.put('f_rule', zz.as('U_ACC', $q$select public.fin_bank_rule_save('{"name":"Sinov hisobdor qoidasi","dir":"out","words":"подотчет","articleId":"OP-06"}')::text$q$));
select zz.put('f_auto', zz.as('U_ACC', format('select public.fin_bank_auto(%L::jsonb)::text', jsonb_build_object('accountId', zz.get('bank6')))));
select zz.chk('F2 OP-06 qoidasi bank hisobi qatoriga qo''llanmaydi (qator ochiq qoladi)',
  zz.h(zz.get('f_rule')) || ' ' || zz.h(zz.get('f_auto')) || ' | ' || zz.cls(zz.ln(zz.get('bank6'), '41')), '^ok ok \| -:open:-:-/-$');
select zz.raw(format($q$
  insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash, state, "articleId", "classSrc", "decidedAt") values
    ('bl_f_old', %L, (select "importId" from public.fin_bank_lines where id = %L), '2027-02-06', 'out', 70000, '43', 'SINOV XODIM', 'Подотчет',
     md5('bl_f_old') || md5('xbl_f_old'), 'done', 'OP-06', 'manual', '2027-02-06 12:00+05')
  returning 'ok'$q$, zz.get('bank6'), zz.ln(zz.get('bank6'), '41')));
select zz.put('syncF', zz.sync());
select zz.chk('F3 bank hisobidagi eski OP-06 qatori — sverka ogohlantiradi (4230 xodimsiz)', zz.prob('bank_accountable', 'bl_f_old'), '^warn$');

-- ===================== (H) R4-4: qaytarib berilgan biriktirilmagan Click to'lovi — kabinet solishtiruvi va RP-11 =====================
set local session_replication_role = replica;
insert into public.payments (id, "studentId", provider, click_trans_id, amount, status, "payerName", "receivedAt", "createdAt") values
  ('click_7001', '', 'click', '7001', 250000, 'refunded', '', '2027-01-05 10:00+05', '2027-01-05 10:00+05'),
  ('click_7002', 'T-9', 'click', '7002', 1000000, 'applied', '', '2027-01-05 11:00+05', '2027-01-05 11:00+05');
set local session_replication_role = origin;
select zz.put('h_rc', zz.as('U_DIR', $q$select public.fin_rc_import('{"channel":"click","fileName":"c.csv","fileHash":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","periodFrom":"2027-01-05","periodTo":"2027-01-05","rows":[{"transId":"7001","day":"2027-01-05","amount":250000,"state":"ok"},{"transId":"7002","day":"2027-01-05","amount":1000000,"state":"ok"}]}')::text$q$));
select zz.chk('H1 kabinet kuni: tizim = kabinet (qaytarilgan biriktirilmagan to''lov ham tushum), farq yo''q; tranzaksiya farqi yo''q',
  zz.h(zz.get('h_rc')) || ' | '
  || (select string_agg(trim_scale(d.sys) || '/' || trim_scale(d.cab) || '/' || trim_scale(d.diff) || ':' || d.status, ',') from app.fin_rc_days('click', '2027-01-05', '2027-01-05') d) || ' | '
  || coalesce((select string_agg(i.issue || ':' || i."transId", ',') from app.fin_rc_items('click', '2027-01-05', '2027-01-05', false) i where i.issue is not null), '-'),
  '^ok \| 1250000/1250000/0:ok \| -$');
select zz.chk('H2 RP-11: Click kunlik tizim jami = 5710 kanal oyi debeti',
  coalesce((select (select trim_scale(sum((d ->> 'sys')::numeric)) from jsonb_array_elements(c -> 'daily') d) || ' = ' || trim_scale((c -> 'month5710' ->> 'debit')::numeric)
              from jsonb_array_elements(zz.js(zz.as('U_DIR', $q$select public.fin_rp11('2027-01-01')::text$q$)) -> 'channels') c where c ->> 'id' = 'click'), '-'),
  '^1250000 = 1250000$');

-- ===================== (C) R5-3: bank orqali INPS — 6520 (OP-25, TX INPS) =====================
select zz.put('c_tax', zz.as('U_DIR', $q$select public.fin_gl_payroll_tax_set('{"from":"2027-01","pit":12,"inps":0.1,"social":12,"noPit":["teachers:t2"],"noSocial":["teachers:t2"]}')::text$q$));
select zz.put('bank3', zz.acc('U_ACC', '{"account":"20208000000000000003","mfo":"00101","bankName":"Sinov bank","name":"Soliq hisobi"}'));
select zz.put('bank3_imp', zz.imp('U_ACC', zz.get('bank3'), jsonb_build_array(
  zz.l('2027-02-10', 'out', 684250, '31', 'Davlat byudjeti', '', '', 'ЖШДС (ндфл) за январь 2027'),
  zz.l('2027-02-10', 'out', 5750, '32', 'Xalq banki', '', '', 'ИНПС за январь 2027'),
  zz.l('2027-02-10', 'out', 690000, '33', 'Davlat byudjeti', '', '', 'Ijtimoiy soliq yanvar 2027'))));
select zz.chk('C1 tizim qoidalari: JShDS — OP-12, INPS — OP-25 (alohida qoida), ijtimoiy soliq — OP-13',
  (select string_agg(l."docNo" || '=' || coalesce(l."articleId", '-') || '(' || coalesce(l."ruleId", '-') || ')', ', ' order by l."docNo")
     from public.fin_bank_lines l where l."accountId" = zz.get('bank3')),
  '^31=OP-12\(sys_out_pit\), 32=OP-25\(sys_out_inps\), 33=OP-13\(sys_out_soc\)$');
select zz.put('c_conf', zz.conf('U_ACC', array(select id from public.fin_bank_lines where "accountId" = zz.get('bank3'))));
select zz.put('syncC', zz.sync());
select zz.clock('2027-02-20 10:00+05');
select zz.put('c_st', zz.as('U_ACC', $q$select public.fin_ptax_state('{"month":"2027-01"}')::text$q$));
select zz.chk('C2 bosh kitob: INPS — Dt 6520 [TX INPS]; maosh soliqlari: 6410 va 6520 to''liq to''langan, «kam to''langan» yo''q',
  zz.get('c_conf') || ' | ' || zz.cur('bank_line', zz.ln(zz.get('bank3'), '32')) || ' | '
  || coalesce((zz.js(zz.get('c_st')) #>> '{pay,paid6410}') || '/' || (zz.js(zz.get('c_st')) #>> '{pay,need6410}') || ' ' || (zz.js(zz.get('c_st')) #>> '{pay,paid6520}') || '/' || (zz.js(zz.get('c_st')) #>> '{pay,need6520}'), zz.get('c_st')) || ' | '
  || coalesce((select string_agg(i ->> 'code', ',' order by i ->> 'code') from jsonb_array_elements(zz.js(zz.get('c_st')) -> 'problems') i where i ->> 'code' = 'paid_short'), '-'),
  '^3 \| 5110K5750:OP-25\{B=ba_[0-9a-f]+\};6520D5750:OP-25\{TX=INPS\} \| 684250/684250 695750/695750 \| -$');

-- ===================== (D) R5-6: «oldingi qaror» — bir nechta statiyali tomon (g'aznachilik hisobi) =====================
select zz.put('bank4', zz.acc('U_ACC', '{"account":"20208000000000000004","mfo":"00101","bankName":"Sinov bank","name":"G''aznachilik to''lovlari"}'));
select zz.put('bank4_imp1', zz.imp('U_ACC', zz.get('bank4'), jsonb_build_array(
  zz.l('2027-02-14', 'out', 611000, '61', 'Gaznachilik', '200000001', '23402000000000000001', 'ЖШДС за январь 2027'),
  zz.l('2027-02-14', 'out', 622000, '62', 'Gaznachilik', '200000001', '23402000000000000001', 'Ijtimoiy soliq yanvar 2027'),
  zz.l('2027-02-14', 'out', 133000, '63', 'Gaznachilik', '200000001', '23402000000000000001', 'Mol-mulk solig''i 1-chorak'))));
select zz.put('d_conf', zz.conf('U_ACC', array(select id from public.fin_bank_lines where "accountId" = zz.get('bank4'))));
select zz.clock('2027-03-20 10:00+05');
select zz.put('bank4_imp2', zz.imp('U_ACC', zz.get('bank4'), jsonb_build_array(
  zz.l('2027-03-14', 'out', 711000, '71', 'Gaznachilik', '200000001', '23402000000000000001', 'ЖШДС за февраль 2027'),
  zz.l('2027-03-14', 'out', 722000, '72', 'Gaznachilik', '200000001', '23402000000000000001', 'Ijtimoiy soliq fevral 2027'),
  zz.l('2027-03-14', 'out', 144000, '73', 'Gaznachilik', '200000001', '23402000000000000001', 'Mol-mulk solig''i 1-chorak'),
  zz.l('2027-03-15', 'out', 155000, '74', 'Gaznachilik', '200000001', '23402000000000000001', 'Byudjetga o''tkazma'))));
select zz.chk('D1 g''aznachilik hisobi (tarixida uch xil statiya): mart soliqlari iboralar bo''yicha — OP-12 / OP-13 / OP-14; iborasiz qator — oldingi qaror',
  zz.get('d_conf') || ' | ' || (select string_agg(l."docNo" || '=' || coalesce(l."articleId", '-') || '/' || coalesce(l."classSrc", '-'), ', ' order by l."docNo")
                                  from public.fin_bank_lines l where l."accountId" = zz.get('bank4') and l.day >= '2027-03-01'),
  '^3 \| 71=OP-12/rule, 72=OP-13/rule, 73=OP-14/rule, 74=OP-1[234]/history$');
select zz.put('bank2_imp2', zz.imp('U_ACC', zz.get('bank2'), jsonb_build_array(
  zz.l('2027-03-03', 'out', 5000001, '24', 'SINOV IJARA MCHJ', '300000002', '00208000900000000777', 'To''lov № 3 shartnoma bo''yicha'))));
select zz.chk('D2 bitta statiyali tomon (ijara) — oldingi qaror avvalgidek tavsiya qilinadi',
  zz.cls(zz.ln(zz.get('bank2'), '24')), '^EX-10:auto:history:-/-$');

-- ===================== (G) R6-1 / R5-1: yopilgan davrdagi bank qatori =====================
select zz.put('bank7', zz.acc('U_ACC', '{"account":"20208000000000000007","mfo":"00101","bankName":"Sinov bank","name":"Yanvar hisobi"}'));
select zz.put('gd1', zz.save('U_FM', '{"clientRef":"ref-c4-lock-0001","method":"bank","date":"2027-02-02","counterpartyId":"cp1","docNo":"91","lines":[{"articleId":"EX-32","amount":310000,"note":"kanstovar"}]}'));
select zz.put('bank7_imp', zz.imp('U_ACC', zz.get('bank7'), jsonb_build_array(
  zz.l('2027-01-20', 'out', 77000, '81', 'SINOV KANSTOVAR', '', '', 'Kanselyariya tovarlari'),
  zz.l('2027-01-30', 'out', 310000, '91', 'SINOV KANSTOVAR', '', '', 'Оплата по счету 91'),
  zz.l('2027-02-11', 'out', 66000, '83', 'SINOV KANSTOVAR', '', '', 'Kanselyariya tovarlari'))));
select zz.put('g_conf', zz.conf('U_ACC', array[zz.ln(zz.get('bank7'), '81'), zz.ln(zz.get('bank7'), '91')]));
select zz.raw($q$update public.fin_org set "lockedThrough" = '2027-01-31' where id = 'main' returning 'ok'$q$);
select zz.chk('G1 yopilgan davr (31.01 gacha): bank qatorini qayta tasniflash va qarorini bekor qilish — rad; ochiq davr qatori — ruxsat',
  zz.get('g_conf') || ' | ' || replace(zz.cls(zz.ln(zz.get('bank7'), '91')), zz.id('gd1'), 'GD1') || ' | '
  || zz.h(zz.set('U_ACC', jsonb_build_object('id', zz.ln(zz.get('bank7'), '81'), 'articleId', 'EX-10'))) || ' | '
  || zz.h(zz.set('U_ACC', jsonb_build_object('id', zz.ln(zz.get('bank7'), '81'), 'reset', true))) || ' | ' || zz.cls(zz.ln(zz.get('bank7'), '81')) || ' | '
  || zz.h(zz.set('U_ACC', jsonb_build_object('id', zz.ln(zz.get('bank7'), '83'), 'articleId', 'EX-32'))),
  '^2 \| EX-32:done:match:exp/GD1 \| fin:locked \| fin:locked \| EX-32:done:rule:-/- \| ok$');
select zz.chk('G2 hujjat ochiq davrda, unga bog''langan bank qatori yopilgan davrda — hujjatni bekor qilish rad (fin:locked), hujjat va qator o''zgarmadi',
  zz.h(zz.void('U_FM', zz.id('gd1'), 'Xato kiritilgan')) || ' | ' || zz.q(format('select status from public.fin_exp_docs where id = %L', zz.id('gd1'))) || ' | '
  || replace(zz.cls(zz.ln(zz.get('bank7'), '91')), zz.id('gd1'), 'GD1'),
  '^fin:locked \| posted \| EX-32:done:match:exp/GD1$');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
