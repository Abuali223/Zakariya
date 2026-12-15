-- =====================================================================
-- test-fin-transit.sql — moliya ish rejasi 3-bosqichi, F3.4 (fin-transit.sql) sinovi: yo'ldagi pul (5710) kanal bo'yicha, komissiya
--   (EX-41), ochiq qoldiqlar va oylik yopish. Qabul mezoni: «5710 har oy yopiladi».
--   (A) huquqlar: kim ko'radi, kim hisob-kitob yozuvini kiritadi, kim yopadi / qayta ochadi; jadvalga to'g'ridan-to'g'ri yozish va ichki
--       funksiyalar yopiq;
--   (B) oy hisobi: kanal tushumlari (provayder qaytarishi — manfiy, qaytarilgan kuni), bankka topshirilgan naqd (sinov kassasi va bekor
--       qilingan order — yo'q), boshqa usullar kirmaydi; «yo'lda» va eskirgan qism;
--   (C) tavsiya: kunlik tushum yig'indisi va kutilgan stavka, KO-2 bog'lanishi, stavkasiz kanal; avtomatik qabul qilish;
--   (D) qo'lda yozuv tekshiruvlari: qator turi, kanal turi, yalpi summa, davr, band qilingan kunlar, stavka mos emas — izoh,
--       versiya, alohida komissiya usuli, davr qulfi;
--   (E) oylik yopish: oy tugamagan, tasdiqlanmagan bank qatori, kanalsiz hisob-kitob qatori, oldingi oy, izoh, takror; yopilgan oy
--       himoyasi (hisob-kitob yozuvi va bank qatori), qayta ochish (faqat Direktor, sabab, keyingi oy), tarix;
--   (F) tafsilot va ochiq qoldiqlar (FIFO), sozlama, jadval cheklovlari va o'zgarishlar jurnali;
--   (G) audit 2026-12-15 (A6, GL-2b): qayta tasniflash hisob-kitobni o'chirmaydi, kaskad o'chirish — davr qulfi, avtomatik qabulda bir
--       kunlik ikki KO-2 va rad etilgan qator, cit komissiyasiz, qaytarib berilgan (refunded) onlayn to'lov 5710 da tushum.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-transit.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Nomlar, STIR, hisob raqamlari, summalar to'qima (raqamlar 0 bilan
--   boshlanadi — haqiqiy emas). Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.cash_docs) or exists (select 1 from public.fin_bank_accounts)
     or exists (select 1 from public.payments) then
    raise exception 'test-fin-transit.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
-- RPC qisqartmalari
create or replace function zz.state(p_uid text, p_m text) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_state(%L::date)::text', p_m)); end $$;
create or replace function zz.lines(p_uid text, p_m text) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_lines(%L::date)::text', p_m)); end $$;
create or replace function zz.det(p_uid text, p_ch text, p_m text) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_detail(%L, %L::date)::text', p_ch, p_m)); end $$;
create or replace function zz.settle(p_uid text, p jsonb) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_settle(%L::jsonb)::text', p::text)); end $$;
create or replace function zz.auto(p_uid text, p_m text) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_auto(%L::jsonb)::text', jsonb_build_object('month', p_m)::text)); end $$;
create or replace function zz.close(p_uid text, p_ch text, p_m text, p_note text default '') returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_close(%L::jsonb)::text', jsonb_build_object('channel', p_ch, 'month', p_m, 'note', p_note)::text)); end $$;
create or replace function zz.reopen(p_uid text, p_ch text, p_m text, p_reason text) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_reopen(%L::jsonb)::text', jsonb_build_object('channel', p_ch, 'month', p_m, 'reason', p_reason)::text)); end $$;
create or replace function zz.cfg(p_uid text, p jsonb) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_ch_cfg_save(%L::jsonb)::text', p::text)); end $$;
-- xato javobidan faqat hint
create or replace function zz.h(p text) returns text language sql as $$
  select coalesce(nullif(substring(p from '^ERR [0-9A-Z]{5} \[([^]]*)\]'), ''), case when p like 'ERR%' then p else 'ok' end) $$;
-- kanal oyi hisobi: ochish/debet/kredit/komissiya/yopish/yo'lda/eskirgan
create or replace function zz.calc(p_ch text, p_m text) returns text language plpgsql as $$
declare j jsonb := app.fin_ch_month(p_ch, p_m::date);
begin
  return trim_scale((j ->> 'opening')::numeric) || '/' || trim_scale((j ->> 'debit')::numeric) || '/' || trim_scale((j ->> 'credit')::numeric) || '/'
      || trim_scale((j ->> 'fee')::numeric) || '/' || trim_scale((j ->> 'closing')::numeric) || '/' || trim_scale((j ->> 'recent')::numeric) || '/'
      || trim_scale((j ->> 'stale')::numeric);
end $$;
-- hisob-kitob yozuvi: kanal:yalpi:komissiya:davr:manba
create or replace function zz.st(p_line text) returns text language plpgsql as $$
declare r text;
begin
  select s.channel || ':' || trim_scale(s.gross) || ':' || trim_scale(s.fee) || ':' || coalesce(to_char(s."periodFrom", 'DD') || '-' || to_char(s."periodTo", 'DD'), '-')
         || ':' || s.src into r from public.fin_ch_settlements s where s."lineId" = p_line;
  return coalesce(r, '-');
end $$;
create or replace function zz.rev(p_line text) returns int language plpgsql as $$
declare r int; begin select rev into r from public.fin_ch_settlements where "lineId" = p_line; return r; end $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
-- to'lovlar (kassa kuni = "createdAt", "receivedAt" bo'sh)
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw, "createdAt", "reversedAt") values
  ('c1', 'S1', 'click',    100000, 'applied',  '', true, '{}', '2027-01-05 10:00+05', null),
  ('c2', 'S2', 'click',     50000, 'applied',  '', true, '{}', '2027-01-05 11:00+05', null),
  ('c3', 'S1', 'click',    200000, 'applied',  '', true, '{}', '2027-01-06 10:00+05', null),
  ('c4', 'S3', 'click',     30000, 'reversed', '', true, '{}', '2027-01-07 10:00+05', '2027-01-09 12:00+05'),
  ('c5', 'S3', 'click',     60000, 'applied',  '', true, '{}', '2027-01-20 10:00+05', null),
  ('c6', 'S1', 'click',     80000, 'applied',  '', true, '{}', '2027-01-30 10:00+05', null),
  ('c7', 'S2', 'click',     20000, 'applied',  '', true, '{}', '2027-01-31 18:00+05', null),
  ('t1', 'S4', 'terminal', 1000000, 'applied', '', true, '{}', '2027-01-10 10:00+05', null),
  ('t2', 'S5', 'terminal',  500000, 'applied', '', true, '{}', '2027-01-11 10:00+05', null),
  ('u1', 'S6', 'uzum',      400000, 'applied', '', true, '{}', '2027-01-20 10:00+05', null),
  ('m1', 'S7', 'payme',      70000, 'applied', '', true, '{}', '2027-01-14 10:00+05', null),
  ('n1', 'S8', 'cash',        9990, 'applied', '', true, '{}', '2027-01-05 10:00+05', null),
  ('b1', 'S8', 'bank',      777000, 'applied', '', true, '{}', '2027-01-05 10:00+05', null),
  ('x1', 'S9', 'click',      11000, 'pending', '', false, '{}', '2027-01-06 10:00+05', null);
-- bankka topshirish (KO-2): asosiy kassa — hisobga; sinov kassasi va bekor qilingan — yo'q
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyName", basis, "clientRef", "postedAt", "createdAt") values
  ('k2', 'main',  'KO2', 'out_bank', 'posted', 2027, 6, '2027-01-07', 'cd_main_2027-01-07',  2000000, 'bank', 'Sinov Bank', 'Tushum bankka', 'r-k2-00001', '2027-01-07 17:00+05', '2027-01-07 16:00+05'),
  ('k3', 'sinov', 'KO2', 'out_bank', 'posted', 2027, 1, '2027-01-07', 'cd_sinov_2027-01-07', 300000,  'bank', 'Sinov Bank', 'sinov',        'r-k3-00001', '2027-01-07 17:00+05', '2027-01-07 16:00+05'),
  ('k4', 'main',  'KO2', 'out_bank', 'void',   2027, 7, '2027-01-08', 'cd_main_2027-01-08',  900000,  'bank', 'Sinov Bank', 'bekor',        'r-k4-00001', '2027-01-08 17:00+05', '2027-01-08 16:00+05');
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name) values ('A1', '00208000000000000001', '00101', 'Sinov bank', 'Asosiy hisob');
insert into public.fin_bank_imports (id, "accountId", "periodFrom", "periodTo", "linesTotal", "linesNew", "linesDup", "linesEarly", "balanceCheck", "chainCheck")
  values ('I1', 'A1', '2027-01-01', '2027-02-05', 9, 9, 0, 0, 'none', 'none');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash, state, "articleId", "linkSrc", "linkId",
                                   "classSrc", "decidedAt") values
  ('B1', 'A1', 'I1', '2027-01-06', 'in',  148500,  '11', 'Sinov to''lov tizimi', 'CLICK hisob-kitobi 05.01',  md5('B1') || md5('b1'), 'done', 'OP-03', null, null, 'rule', '2027-02-01 10:00+05'),
  ('B2', 'A1', 'I1', '2027-01-07', 'in',  198000,  '12', 'Sinov to''lov tizimi', 'Click 06.01 tushum',        md5('B2') || md5('b2'), 'done', 'OP-03', null, null, 'rule', '2027-02-01 10:00+05'),
  ('B3', 'A1', 'I1', '2027-01-12', 'in',  1497000, '13', 'Sinov bank',           'Terminal hisob-kitobi',     md5('B3') || md5('b3'), 'done', 'OP-03', null, null, 'rule', '2027-02-01 10:00+05'),
  ('B4', 'A1', 'I1', '2027-01-08', 'in',  2000000, '14', 'Sinov bank',           'Naqd tushum topshirildi',   md5('B4') || md5('b4'), 'done', 'OP-02', 'ko2', 'k2', 'match', '2027-02-01 10:00+05'),
  ('B5', 'A1', 'I1', '2027-01-25', 'in',  396000,  '15', 'Sinov to''lov tizimi', 'UZUM 20.01',                md5('B5') || md5('b5'), 'done', 'OP-03', null, null, 'rule', '2027-02-01 10:00+05'),
  ('B6', 'A1', 'I1', '2027-01-31', 'out', 2500,    '16', 'Sinov bank',           'Ekvayring komissiya',       md5('B6') || md5('b6'), 'done', 'EX-41', null, null, 'rule', '2027-02-01 10:00+05'),
  ('B7', 'A1', 'I1', '2027-01-20', 'in',  69300,   '17', 'Sinov to''lov tizimi', 'Payme 14.01',               md5('B7') || md5('b7'), 'auto', 'OP-03', null, null, 'rule', null),
  ('B8', 'A1', 'I1', '2027-01-21', 'in',  300000,  '18', 'Sinov to''lovchi',     'O''qish to''lovi',          md5('B8') || md5('b8'), 'done', 'IN-01', null, null, 'rule', '2027-02-01 10:00+05'),
  ('B9', 'A1', 'I1', '2027-02-03', 'in',  99000,   '19', 'Sinov to''lov tizimi', 'Click 30-31.01',            md5('B9') || md5('b9'), 'done', 'OP-03', null, null, 'rule', '2027-02-04 10:00+05');
set local session_replication_role = origin;
select zz.clock('2027-02-10 10:00+05');

-- ---------- (A) huquqlar ----------
select zz.chk('A1 muallim, kassir va anonim kanal holatini ko''rmaydi; Moliya menejeri va buxgalter ko''radi',
  zz.h(zz.state('U_TCH', '2027-01-01')) || ' | ' || zz.h(zz.state('U_KAS', '2027-01-01')) || ' | ' || zz.h(zz.state(null, '2027-01-01')) || ' | '
  || (zz.js(zz.state('U_FM', '2027-01-01')) ->> 'month') || ':' || (zz.js(zz.state('U_ACC', '2027-01-01')) ->> 'canClose'),
  '^fin:ch_rights \| fin:ch_rights \| ERR 42501 .* \| 2027-01-01:true$');

select zz.chk('A2 jadvalga to''g''ridan-to''g''ri yozish va ichki funksiyalar yopiq; Moliya menejeri — yopish va sozlama huquqi yo''q',
  zz.as('U_DIR', $q$insert into public.fin_ch_settlements (id, "lineId", channel, net, gross, fee) values ('z', 'B1', 'click', 148500, 150000, 1500) returning id$q$) || ' | '
  || zz.as('U_DIR', $q$update public.fin_channels set rates = '5' where id = 'click' returning id$q$) || ' | '
  || zz.as('U_DIR', $q$select app.fin_ch_guess('B1')::text$q$) || ' | '
  || (select (j ->> 'canClose') || ':' || (j ->> 'canCfg') || ':' || (j ->> 'canReopen') from zz.js(zz.state('U_FM', '2027-01-01')) j),
  '^ERR 42501 .* \| ERR 42501 .* \| ERR 42501 .* \| false:false:false$');

-- ---------- (B) oy hisobi ----------
select zz.chk('B1 kanal tushumlari: Click (qaytarilgan to''lov — tushgan kuni +, qaytarilgan kuni −), terminal, Uzum, Payme; naqd, bank va kutilayotgan to''lov kirmaydi',
  zz.calc('click', '2027-01-01') || ' | ' || zz.calc('pos', '2027-01-01') || ' | ' || zz.calc('uzum', '2027-01-01') || ' | ' || zz.calc('payme', '2027-01-01') || ' | '
  || zz.calc('qr', '2027-01-01'),
  '^0/510000/0/0/510000/100000/410000 \| 0/1500000/0/0/1500000/0/1500000 \| 0/400000/0/0/400000/0/400000 \| 0/70000/0/0/70000/0/70000 \| 0/0/0/0/0/0/0$');

select zz.chk('B2 bankka topshirilgan naqd (cit): faqat asosiy kassaning o''tkazilgan KO-2 orderi (sinov kassasi va bekor qilingan — yo''q)',
  zz.calc('cit', '2027-01-01'),
  '^0/2000000/0/0/2000000/0/2000000$');

select zz.chk('B3 holat: kanalsiz OP-03 (5) va OP-02 (1) qatorlari, tasdiqlanmagan bank kirimi (1), alohida komissiya qatori (EX-41)',
  (select (j ->> 'unsettled') || '/' || (j ->> 'unsettledCit') || '/' || (j ->> 'bankOpen') || '/' || trim_scale((j ->> 'feeSeparate')::numeric) || '/'
          || jsonb_array_length(j -> 'channels') from zz.js(zz.state('U_FM', '2027-01-01')) j),
  '^5/1/1/2500/6$');

-- ---------- (C) tavsiya va avtomatik qabul qilish ----------
select zz.chk('C1 tavsiya: Click — 05.01 va 06.01 kunlik tushumi (1 %), terminal — 10–11.01 (0,2 %), KO-2 ga bog''langan topshirish, Uzum — 20.01, Payme — faqat kanal (stavka yo''q, summa teng emas)',
  (select string_agg((r ->> 'id') || '=' || coalesce(r #>> '{guess,channel}', '-') || ':' || coalesce(trim_scale((r #>> '{guess,gross}')::numeric)::text, '-') || ':'
                     || coalesce(r #>> '{guess,how}', '-') || ':' || coalesce(to_char((r #>> '{guess,periodFrom}')::date, 'DD') || '-' || to_char((r #>> '{guess,periodTo}')::date, 'DD'), '-'),
                     ',' order by r ->> 'id')
     from jsonb_array_elements(zz.js(zz.lines('U_FM', '2027-01-01'))) r),
  '^B1=click:150000:days:05-05,B2=click:200000:days:06-06,B3=pos:1500000:days:10-11,B4=cit:2000000:ko2:07-07,B5=uzum:400000:days:20-20,B7=payme:-:-:-$');

select zz.chk('C2 B6 (chiqim, EX-41) va B8 (o''quv haqi) ro''yxatda yo''q; fevral qatori — fevral ro''yxatida',
  (select count(*) from jsonb_array_elements(zz.js(zz.lines('U_FM', '2027-01-01'))) r where r ->> 'id' in ('B6', 'B8')) || ':'
  || (select string_agg(r ->> 'id', ',') from jsonb_array_elements(zz.js(zz.lines('U_FM', '2027-02-01'))) r),
  '^0:B9$');

select zz.chk('C3 avtomatik qabul qilish: 5 ta yozildi (manba — auto), Payme o''tkazib yuborildi',
  (select (j ->> 'settled') || '/' || (j ->> 'skipped') from zz.js(zz.auto('U_FM', '2027-01-01')) j) || ' | '
  || zz.q($q$select string_agg("lineId" || '=' || zz.st("lineId"), ',' order by "lineId") from public.fin_ch_settlements$q$),
  '^5/1 \| B1=click:150000:1500:05-05:auto,B2=click:200000:2000:06-06:auto,B3=pos:1500000:3000:10-11:auto,B4=cit:2000000:0:07-07:auto,B5=uzum:400000:4000:20-20:auto$');

select zz.chk('C4 stavka tekshiruvi: Click 1 % va terminal 0,2 % — mos; cit — tekshirilmaydi',
  zz.q($q$select string_agg("lineId" || ':' || trim_scale(rate) || ':' || coalesce("rateOk"::text, '-'), ',' order by "lineId") from public.fin_ch_settlements where "lineId" in ('B1', 'B3', 'B4')$q$),
  '^B1:1:true,B3:0\.2:true,B4:0:-$');

select zz.chk('C5 qayta avtomatik: yangi yozuv yo''q; hisobdan keyin: Click krediti 350 000, komissiya 3 500; terminal va Uzum 0 ga yopiladi',
  (select (j ->> 'settled') || '/' || (j ->> 'skipped') from zz.js(zz.auto('U_FM', '2027-01-01')) j) || ' | '
  || zz.calc('click', '2027-01-01') || ' | ' || zz.calc('pos', '2027-01-01') || ' | ' || zz.calc('uzum', '2027-01-01') || ' | ' || zz.calc('cit', '2027-01-01'),
  '^0/1 \| 0/510000/350000/3500/160000/100000/60000 \| 0/1500000/1500000/3000/0/0/0 \| 0/400000/400000/4000/0/0/0 \| 0/2000000/2000000/0/0/0/0$');

-- ---------- (D) qo'lda yozuv tekshiruvlari ----------
select zz.chk('D1 kassir va muallim yoza olmaydi; qator turi: chiqim (EX-41) va o''quv haqi qatori — rad; qator topilmadi',
  zz.h(zz.settle('U_KAS', '{"lineId":"B7","channel":"payme","gross":70000}')) || ' | ' || zz.h(zz.settle('U_TCH', '{"lineId":"B7","channel":"payme","gross":70000}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B6","channel":"click","gross":2500}')) || ' | ' || zz.h(zz.settle('U_FM', '{"lineId":"B8","channel":"click","gross":300000}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"BX","channel":"click","gross":1}')),
  '^fin:ch_rights \| fin:ch_rights \| fin:ch_line_kind \| fin:ch_line_kind \| fin:ch_line_missing$');

select zz.chk('D2 kanal turi: OP-03 qatoriga cit, OP-02 qatoriga Click — rad; noma''lum kanal; yalpi summa sofdan kam / bo''sh / 3 xonali tiyin',
  zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"cit","gross":69300}')) || ' | ' || zz.h(zz.settle('U_FM', '{"lineId":"B4","channel":"click","gross":2000000}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"visa","gross":70000}')) || ' | ' || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"payme","gross":69000}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"payme"}')) || ' | ' || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"payme","gross":70000.001}')),
  '^fin:ch_channel_kind \| fin:ch_channel_kind \| fin:ch_channel \| fin:ch_gross \| fin:ch_gross \| fin:ch_gross$');

select zz.chk('D3 davr: bitta sana, qatordan keyin, teskari, 31 kundan uzun — rad; shu kanalning boshqa yozuvi qamragan kunlar — rad',
  zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"payme","gross":70000,"periodFrom":"2027-01-14"}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"payme","gross":70000,"periodFrom":"2027-01-14","periodTo":"2027-01-21"}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"payme","gross":70000,"periodFrom":"2027-01-14","periodTo":"2027-01-13"}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B9","channel":"click","gross":100000,"periodFrom":"2026-12-29","periodTo":"2027-01-31"}')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"click","gross":70000,"periodFrom":"2027-01-05","periodTo":"2027-01-05","note":"sinov izoh"}')),
  '^fin:ch_period \| fin:ch_period \| fin:ch_period \| fin:ch_period \| fin:ch_period_used$');

select zz.chk('D4 stavka mos emas (Click 1 % kutilgan, 3,2 %) — izohsiz rad; stavkasiz kanal (Payme) — tekshirilmaydi, yoziladi (manba — manual)',
  zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"click","gross":71590}')) || ' | '
  || coalesce(zz.js(zz.settle('U_FM', '{"lineId":"B7","channel":"payme","gross":70000,"periodFrom":"2027-01-14","periodTo":"2027-01-14"}')) #>> '{settlement,rateOk}', 'null') || ':'
  || zz.st('B7'),
  '^fin:ch_note_req \| null:payme:70000:700:14-14:manual$');

select zz.chk('D5 versiya: eski rev bilan — rad; to''g''ri rev bilan stavka mos emas + izoh — yoziladi (rateOk false)',
  zz.h(zz.settle('U_FM', jsonb_build_object('lineId', 'B1', 'rev', zz.rev('B1') + 5, 'channel', 'click', 'gross', 150000))) || ' | '
  || (zz.js(zz.settle('U_FM', jsonb_build_object('lineId', 'B1', 'rev', zz.rev('B1'), 'channel', 'click', 'gross', 151000, 'periodFrom', '2027-01-05', 'periodTo', '2027-01-05',
                                                  'note', 'Click aksiya stavkasi'))) #>> '{settlement,rateOk}') || ':' || zz.st('B1'),
  '^fin:ch_changed \| false:click:151000:2500:05-05:manual$');

select zz.chk('D6 alohida komissiya usuli: yalpi = sof, komissiya 0, stavka tekshirilmaydi; qaytarish — 1 % ga',
  zz.q($q$select coalesce((zz.js(zz.settle('U_FM', '{"lineId":"B1","channel":"click","gross":999999,"feeMode":"separate","periodFrom":"2027-01-05","periodTo":"2027-01-05"}')) #>> '{settlement,feeMode}'), 'x')$q$) || ':' || zz.st('B1') || ':'
  || zz.q($q$select coalesce("rateOk"::text, '-') from public.fin_ch_settlements where "lineId" = 'B1'$q$) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B1","channel":"click","gross":150000,"periodFrom":"2027-01-05","periodTo":"2027-01-05"}')) || ':' || zz.st('B1'),
  '^separate:click:148500:0:05-05:manual:- \| ok:click:150000:1500:05-05:manual$');

select zz.chk('D7 davr qulfi: yopilgan davrdagi qatorga yozuv — rad (fin:locked); avtomatik — o''tkazib yuboriladi',
  zz.q($q$select 'x' from (select zz.own($o$update public.fin_org set "lockedThrough" = '2027-01-31' where id = 'main' returning id$o$)) z$q$) || ':'
  || zz.h(zz.settle('U_FM', '{"lineId":"B7","channel":"payme","gross":70000,"periodFrom":"2027-01-14","periodTo":"2027-01-14"}')) || ':'
  || zz.q($q$select 'y' from (select zz.own($o$update public.fin_org set "lockedThrough" = null where id = 'main' returning id$o$)) z$q$),
  '^x:fin:locked:y$');

-- ---------- (E) oylik yopish ----------
select zz.chk('E1 Moliya menejeri yopa olmaydi; fevral (tugamagan) — rad; tasdiqlanmagan bank kirimi bor — rad',
  zz.h(zz.close('U_FM', 'pos', '2027-01-01')) || ' | ' || zz.h(zz.close('U_ACC', 'click', '2027-02-01')) || ' | ' || zz.h(zz.close('U_ACC', 'pos', '2027-01-01')),
  '^fin:ch_close_rights \| fin:ch_month_open \| fin:ch_bank_open$');

select zz.chk('E2 tavsiyani tasdiqlash (F3.3) — hisob-kitob yozuvi saqlanadi; endi terminal 0 qoldiq bilan izohsiz yopiladi (surat)',
  coalesce(zz.js(zz.as('U_FM', $q$select public.fin_bank_confirm('{"ids":["B7"]}'::jsonb)::text$q$)) ->> 'confirmed', 'x') || ':' || zz.st('B7') || ' | '
  || (select (j #>> '{close,channel}') || ':' || trim_scale((j #>> '{close,debit}')::numeric) || ':' || trim_scale((j #>> '{close,credit}')::numeric) || ':'
             || trim_scale((j #>> '{close,fee}')::numeric) || ':' || trim_scale((j #>> '{close,closing}')::numeric) || ':' || (j #>> '{close,closedByName}')
        from zz.js(zz.close('U_ACC', 'pos', '2027-01-01')) j),
  '^1:payme:70000:700:14-14:manual \| pos:1500000:1500000:3000:0:.+$');

select zz.chk('E3 takror yopish — rad; Click: eskirgan 60 000 (20.01) — izohsiz rad, izoh bilan — yopiladi (yo''lda 100 000)',
  zz.h(zz.close('U_ACC', 'pos', '2027-01-01')) || ' | ' || zz.h(zz.close('U_ACC', 'click', '2027-01-01')) || ' | '
  || (select trim_scale((j #>> '{close,closing}')::numeric) || ':' || trim_scale((j #>> '{close,recent}')::numeric) || ':' || trim_scale((j #>> '{close,stale}')::numeric) || ':' || (j #>> '{close,note}')
        from zz.js(zz.close('U_DIR', 'click', '2027-01-01', '20.01 tushum fevralda keladi')) j),
  '^fin:ch_already \| fin:ch_note_req \| 160000:100000:60000:20\.01 tushum fevralda keladi$');

select zz.chk('E4 kanalsiz hisob-kitob qatori: cit yozuvi olib tashlansa — cit yopilmaydi; qaytarilgach — yopiladi; boshqa kanallarga ta''sir qilmaydi',
  zz.h(zz.settle('U_FM', '{"lineId":"B4","remove":true}')) || ':' || zz.h(zz.close('U_ACC', 'cit', '2027-01-01')) || ':'
  || zz.h(zz.close('U_ACC', 'uzum', '2027-01-01')) || ' | '
  || zz.h(zz.settle('U_FM', '{"lineId":"B4","channel":"cit","gross":2000000,"periodFrom":"2027-01-07","periodTo":"2027-01-07"}')) || ':'
  || zz.h(zz.close('U_ACC', 'cit', '2027-01-01')) || ':' || zz.h(zz.close('U_ACC', 'payme', '2027-01-01')),
  '^ok:fin:ch_unsettled:ok \| ok:ok:ok$');

select zz.chk('E5 yopilgan oy himoyasi: hisob-kitob yozuvini o''zgartirish / olib tashlash — rad; bank qatorining statiyasini o''zgartirish (F3.3) — rad',
  zz.h(zz.settle('U_FM', jsonb_build_object('lineId', 'B2', 'channel', 'click', 'gross', 200000))) || ' | ' || zz.h(zz.settle('U_FM', '{"lineId":"B2","remove":true}')) || ' | '
  || zz.h(zz.as('U_FM', $q$select public.fin_bank_line_set('{"id":"B2","articleId":"IN-01"}'::jsonb)::text$q$)) || ' | '
  || zz.h(zz.as('U_FM', $q$select public.fin_bank_line_set('{"id":"B2","reset":true}'::jsonb)::text$q$)) || ':' || zz.st('B2'),
  '^fin:ch_closed \| fin:ch_closed \| fin:ch_closed \| fin:ch_closed:click:200000:2000:06-06:auto$');

select zz.chk('E6 holat: yopilgan kanallar va «oldingi oy yopilgan» belgisi; fevral: Click oldingi oyi yopiq, QR — yo''q',
  (select string_agg((c ->> 'id') || '=' || case when c -> 'close' <> 'null'::jsonb then 'Y' else 'n' end, ',' order by c ->> 'id') from jsonb_array_elements(zz.js(zz.state('U_ACC', '2027-01-15')) -> 'channels') c) || ' | '
  || (select string_agg((c ->> 'id') || '=' || (c ->> 'prevClosed'), ',' order by c ->> 'id') from jsonb_array_elements(zz.js(zz.state('U_ACC', '2027-02-01')) -> 'channels') c where c ->> 'id' in ('click', 'qr')),
  '^cit=Y,click=Y,payme=Y,pos=Y,qr=n,uzum=Y \| click=true,qr=false$');

select zz.chk('E7 oldingi oy yopilmagan — rad (mart soatida fevral QR); fevral Click yopiladi (B9 avtomatik: 30–31.01, 1 %)',
  zz.q($q$select 'c' from (select zz.clock('2027-03-05 10:00+05')) z$q$) || ':' || zz.h(zz.close('U_ACC', 'qr', '2027-02-01')) || ' | '
  || (select (j ->> 'settled') from zz.js(zz.auto('U_FM', '2027-02-01')) j) || ':' || zz.st('B9') || ':' || zz.h(zz.close('U_ACC', 'click', '2027-02-01', 'Fevral tushumi yo''q')),
  '^c:fin:ch_prev_open \| 1:click:100000:1000:30-31:auto:ok$');

select zz.chk('E8 qayta ochish: Moliya menejeri / buxgalter — rad; sabab qisqa — rad; keyingi oy yopiq — rad; fevral, keyin yanvar — Direktor',
  zz.h(zz.reopen('U_FM', 'click', '2027-01-01', 'Xato hisob-kitob')) || ' | ' || zz.h(zz.reopen('U_ACC', 'click', '2027-01-01', 'Xato hisob-kitob')) || ' | '
  || zz.h(zz.reopen('U_DIR', 'click', '2027-01-01', 'xato')) || ' | ' || zz.h(zz.reopen('U_DIR', 'click', '2027-01-01', 'Xato hisob-kitob')) || ' | '
  || zz.h(zz.reopen('U_DIR', 'click', '2027-02-01', 'Fevral qayta')) || ':' || zz.h(zz.reopen('U_DIR', 'click', '2027-01-01', 'Xato hisob-kitob')) || ':'
  || zz.h(zz.reopen('U_DIR', 'qr', '2027-01-01', 'Yopilmagan oy')),
  '^fin:ch_reopen_rights \| fin:ch_reopen_rights \| fin:ch_reason \| fin:ch_next_closed \| ok:ok:fin:ch_not_closed$');

select zz.chk('E9 qayta ochilgandan keyin: bank qatori statiyasi o''zgarsa — hisob-kitob yozuvi o''zi olib tashlanadi; qayta yopish — tarixda 2 yozuv',
  zz.h(zz.as('U_FM', $q$select public.fin_bank_line_set('{"id":"B2","articleId":"IN-01"}'::jsonb)::text$q$)) || ':' || zz.st('B2') || ' | '
  || zz.h(zz.close('U_ACC', 'click', '2027-01-01', 'Qayta yopildi, 06.01 aniqlanmoqda')) || ':'
  || (select jsonb_array_length(j -> 'history') || ':' || (j -> 'history' -> 0 ->> 'reopenReason') || ':' || ((j -> 'history' -> 1 ->> 'reopenedAt') is null)
        from zz.js(zz.det('U_FM', 'click', '2027-01-01')) j),
  '^ok:- \| ok:2:Xato hisob-kitob:true$');

-- ---------- (F) tafsilot, ochiq qoldiqlar, sozlama, cheklovlar ----------
select zz.chk('F1 tafsilot: 05.01 da 2 to''lov bitta qatorda, hisob-kitob qatori qoldiq bilan, oxirgi qoldiq = chiqish qoldig''i',
  (select (r ->> 'n') || ':' || trim_scale((r ->> 'amount')::numeric) from jsonb_array_elements(zz.js(zz.det('U_FM', 'click', '2027-01-01')) -> 'rows') r
    where r ->> 'day' = '2027-01-05' and r ->> 'kind' = 'rcpt') || ' | '
  || (select (r ->> 'kind') || ':' || trim_scale((r ->> 'amount')::numeric) || ':' || trim_scale((r ->> 'balance')::numeric) || ':' || (r #>> '{settlement,channelName}')
        from jsonb_array_elements(zz.js(zz.det('U_FM', 'click', '2027-01-01')) -> 'rows') r where r ->> 'kind' = 'set') || ' | '
  || (select trim_scale((j -> 'rows' -> -1 ->> 'balance')::numeric) || '=' || trim_scale((j #>> '{calc,closing}')::numeric) from zz.js(zz.det('U_FM', 'click', '2027-01-01')) j),
  '^2:150000 \| set:-150000:200000:Click \| 360000=360000$');

select zz.chk('F2 ochiq qoldiqlar (FIFO): Click — 06.01 (200 000, eskirgan), 20.01 (eskirgan), 30.01 va 31.01 (yo''lda); qaytarilgan to''lov ochiq qolmaydi',
  (select string_agg(to_char((o ->> 'day')::date, 'DD') || ':' || trim_scale((o ->> 'open')::numeric) || ':' || (o ->> 'stale'), ',' order by o ->> 'day')
     from jsonb_array_elements(zz.js(zz.det('U_FM', 'click', '2027-01-01')) -> 'open') o),
  '^06:200000:true,20:60000:true,30:80000:false,31:20000:false$');

select zz.chk('F3 sozlama: Moliya menejeri — rad; stavka, ibora, STIR, kunlar, bardosh tekshiruvi; cit ga stavka — rad',
  zz.h(zz.cfg('U_FM', '{"id":"qr","rates":"1"}')) || ' | ' || zz.h(zz.cfg('U_ACC', '{"id":"qr","rates":"0.2;abc"}')) || ' | '
  || zz.h(zz.cfg('U_ACC', '{"id":"qr","rates":"11"}')) || ' | ' || zz.h(zz.cfg('U_ACC', '{"id":"qr","words":"qr kod;ab"}')) || ' | '
  || zz.h(zz.cfg('U_ACC', '{"id":"qr","partyStir":"123"}')) || ' | ' || zz.h(zz.cfg('U_ACC', '{"id":"qr","lagDays":20}')) || ' | '
  || zz.h(zz.cfg('U_ACC', '{"id":"qr","rateTol":2}')) || ' | ' || zz.h(zz.cfg('U_ACC', '{"id":"cit","rates":"1"}')),
  '^fin:ch_cfg_rights \| fin:ch_rates \| fin:ch_rates \| fin:ch_words \| fin:ch_stir \| fin:ch_lag \| fin:ch_tol \| fin:ch_rates$');

select zz.chk('F4 sozlama saqlanadi (stavkalar tartiblanadi); boshlang''ich qoldiq — QR hisobiga kiradi (eskirgan); yopilgan oyi bor kanalda o''zgarmaydi; versiya',
  (select (j #>> '{channel,rates}') || ':' || (j #>> '{channel,partyStir}') from zz.js(zz.cfg('U_ACC', '{"id":"qr","rates":"1,5; 0.2","partyStir":"000 000 777","openingBalance":5000}')) j) || ' | '
  || zz.calc('qr', '2027-01-01') || ' | ' || zz.h(zz.cfg('U_ACC', '{"id":"click","openingBalance":100}')) || ' | '
  || zz.h(zz.cfg('U_ACC', '{"id":"qr","rev":0,"lagDays":2}')),
  '^0\.2;1\.5:000000777 \| 5000/0/0/0/5000/0/5000 \| fin:ch_opening_locked \| fin:ch_cfg_changed$');

select zz.chk('F5 kanal tanish: kanal STIR i ibora oldidan; OP-02 — doim cit',
  coalesce(zz.q($q$select app.fin_ch_detect('OP-03', 'Click tushumi', 'X', '000000777', '')$q$), '-') || ':'
  || coalesce(zz.q($q$select app.fin_ch_detect('OP-03', 'Terminal', 'X', '', '')$q$), '-') || ':'
  || coalesce(zz.q($q$select app.fin_ch_detect('OP-02', 'Click', 'X', '', '')$q$), '-') || ':'
  || coalesce(zz.q($q$select app.fin_ch_detect('OP-03', 'Noma''lum', 'X', '', '')$q$), '-'),
  '^qr:pos:cit:-$');

select zz.chk('F6 jadval cheklovlari (egasi yozsa ham): yalpi ≠ sof + komissiya, alohida usulda komissiya, stavka mos emas izohsiz, izohsiz eskirgan yopish, ikki amaldagi yopish',
  zz.own($q$insert into public.fin_ch_settlements (id, "lineId", channel, net, gross, fee) values ('z1', 'B8', 'click', 300000, 300000, 5) returning id$q$) || ' | '
  || zz.own($q$insert into public.fin_ch_settlements (id, "lineId", channel, net, gross, fee, "feeMode") values ('z2', 'B8', 'click', 300000, 300005, 5, 'separate') returning id$q$) || ' | '
  || zz.own($q$insert into public.fin_ch_settlements (id, "lineId", channel, net, gross, fee, "rateOk") values ('z3', 'B8', 'click', 300000, 300005, 5, false) returning id$q$) || ' | '
  || zz.own($q$insert into public.fin_ch_closes (id, channel, month, opening, debit, credit, fee, closing, recent, stale) values ('z4', 'qr', '2027-01-01', 0, 10, 0, 0, 10, 0, 10) returning id$q$) || ' | '
  || zz.own($q$insert into public.fin_ch_closes (id, channel, month, opening, debit, credit, fee, closing, recent, stale) values ('z5', 'pos', '2027-01-01', 0, 0, 0, 0, 0, 0, 0) returning id$q$),
  '^ERR 23514 .*fin_ch_settlements_sum.* \| ERR 23514 .*fin_ch_settlements_mode.* \| ERR 23514 .*fin_ch_settlements_note.* \| ERR 23514 .*fin_ch_closes_note.* \| ERR 23505 .*fin_ch_closes_live_uq.*$');

select zz.chk('F7 o''zgarishlar jurnali: hisob-kitob yozuvlari, yopish / qayta ochish va sozlama',
  (select count(*) filter (where l.tbl = 'fin_ch_settlements') > 0 and count(*) filter (where l.tbl = 'fin_ch_closes' and l.op = 'UPDATE' and l.actor_uid = 'U_DIR') = 2
          and count(*) filter (where l.tbl = 'fin_channels' and l.actor_uid = 'U_ACC') >= 1
     from public.change_log l)::text,
  '^true$');

-- ---------- (G) audit 2026-12-15 (A6, GL-2b): qayta tasniflash va davr qulfi, avtomatik qabul, cit komissiyasi, qaytarilgan to'lov ----------
set local session_replication_role = replica;
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyName", basis, "clientRef", "postedAt", "createdAt") values
  ('k5', 'main', 'KO2', 'out_bank', 'posted', 2027, 8, '2027-02-03', 'cd_main_2027-02-03', 500000, 'bank', 'Sinov Bank', 'Tushum bankka', 'r-k5-00001', '2027-02-03 12:00+05', '2027-02-03 11:00+05'),
  ('k6', 'main', 'KO2', 'out_bank', 'posted', 2027, 9, '2027-02-03', 'cd_main_2027-02-03', 700000, 'bank', 'Sinov Bank', 'Tushum bankka', 'r-k6-00001', '2027-02-03 17:00+05', '2027-02-03 16:00+05');
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw, "createdAt", "reversedAt") values
  ('m2', 'S7', 'payme', 25000, 'applied',  '', true,  '{}', '2027-02-02 10:00+05', null),
  ('c8', null, 'click', 45000, 'refunded', '', false, '{}', '2027-02-07 10:00+05', null);
insert into public.fin_bank_imports (id, "accountId", "periodFrom", "periodTo", "linesTotal", "linesNew", "linesDup", "linesEarly", "balanceCheck", "chainCheck")
  values ('I2', 'A1', '2027-02-01', '2027-02-28', 4, 4, 0, 0, 'none', 'none');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash, state, "articleId", "linkSrc", "linkId",
                                   "classSrc", "decidedAt") values
  ('B10', 'A1', 'I2', '2027-02-05', 'in', 30000,  '20', 'Sinov to''lov tizimi', 'Payme 03.02',             md5('B10') || md5('b10'), 'auto', 'OP-03', null, null, 'rule', null),
  ('B11', 'A1', 'I2', '2027-02-04', 'in', 500000, '21', 'Sinov bank',           'Naqd tushum topshirildi', md5('B11') || md5('b11'), 'done', 'OP-02', 'ko2', 'k5', 'match', '2027-02-05 10:00+05'),
  ('B12', 'A1', 'I2', '2027-02-04', 'in', 700000, '22', 'Sinov bank',           'Naqd tushum topshirildi', md5('B12') || md5('b12'), 'done', 'OP-02', 'ko2', 'k6', 'match', '2027-02-05 10:00+05'),
  ('B13', 'A1', 'I2', '2027-02-04', 'in', 25000,  '23', 'Sinov to''lov tizimi', 'Payme 02.02',             md5('B13') || md5('b13'), 'done', 'OP-03', null, null, 'rule', '2027-02-05 10:00+05');
set local session_replication_role = origin;

select zz.chk('G1 F4: «🔄 Qayta tasniflash» (fin_bank_auto) tasdiqlanmagan qatorning 5710 hisob-kitobini o''chirmaydi (qator tavsiyasi ham joyida)',
  zz.h(zz.settle('U_FM', '{"lineId":"B10","channel":"payme","gross":30000}')) || ':' || zz.st('B10') || ' | '
  || coalesce(zz.js(zz.as('U_FM', $q$select public.fin_bank_auto('{"accountId":"A1"}')::text$q$)) #>> '{counts,auto}', 'x') || ':' || zz.st('B10') || ':'
  || zz.q($q$select state || ':' || "articleId" from public.fin_bank_lines where id = 'B10'$q$),
  '^ok:payme:30000:0:-:manual \| 1:payme:30000:0:-:manual:auto:OP-03$');

select zz.chk('G2 F4: davr yopiq — bank qatori statiyasi o''zgarsa hisob-kitob jim o''chmaydi: rad (fin:locked), yozuv joyida',
  zz.q($q$select 'x' from (select zz.own($o$update public.fin_org set "lockedThrough" = '2027-02-28' where id = 'main' returning id$o$)) z$q$) || ':'
  || zz.h(zz.as('U_FM', $q$select public.fin_bank_line_set('{"id":"B10","articleId":"IN-06","note":"Boshqa tushum"}'::jsonb)::text$q$)) || ':' || zz.st('B10') || ':'
  || zz.q($q$select 'y' from (select zz.own($o$update public.fin_org set "lockedThrough" = null where id = 'main' returning id$o$)) z$q$),
  '^x:fin:locked:payme:30000:0:-:manual:y$');

-- Payme kanali martdan boshlansin — fevral Payme qatorining tavsiyasini fin_ch_settle rad etadi (fin:ch_before_start)
select zz.own($q$update public.fin_channels set "startMonth" = '2027-03-01' where id = 'payme' returning id$q$);
select set_config('zz.g3', zz.auto('U_FM', '2027-02-01'), true);
select zz.own($q$update public.fin_channels set "startMonth" = '2027-01-01' where id = 'payme' returning id$q$);
select zz.chk('G3 F7: avtomatik qabul — bir kunda ikki KO-2 (cit) ikkalasi yoziladi; fin_ch_settle rad etgan qator o''tkazib yuboriladi (sababi bilan), chaqiruv bekor bo''lmaydi',
  coalesce((select (j ->> 'settled') || '/' || (j ->> 'skipped') || ':' || coalesce(j #>> '{failed,0,lineId}', '-') || ':' || coalesce(j #>> '{failed,0,hint}', '-')
              from zz.js(current_setting('zz.g3')) j where j is not null), zz.h(current_setting('zz.g3'))) || ' | '
  || zz.st('B11') || ' ' || zz.st('B12') || ' ' || zz.st('B13'),
  '^2/1:B13:fin:ch_before_start \| cit:500000:0:03-03:auto cit:700000:0:03-03:auto -$');

select zz.chk('G4 F6: bankka topshirilgan naqd komissiyasiz — cit yozuvida yalpi > sof rad (fin:ch_cit_fee), yozuv o''zgarmaydi',
  zz.h(zz.settle('U_FM', jsonb_build_object('lineId', 'B11', 'rev', zz.rev('B11'), 'channel', 'cit', 'gross', 501000, 'periodFrom', '2027-02-03', 'periodTo', '2027-02-03',
                                            'note', 'Bank komissiya ushlagan'))) || ':' || zz.st('B11'),
  '^fin:ch_cit_fee:cit:500000:0:03-03:auto$');

select zz.chk('G5 GL-2b: biriktirilmagan Click to''lovi keyin qaytarib berilgan (refunded) — 5710 kanal tomonida tushum bo''lib qoladi (RP-08 va bosh kitob kabi); umumiy tushum qoidasi (fin_receipts) o''zgarmagan',
  zz.q($q$select coalesce(sum(amount), 0)::text from app.fin_ch_moves('2027-02-01', '2027-02-28') where channel = 'click' and kind = 'rcpt' and ref = 'c8'$q$) || ' | '
  || trim_scale((app.fin_ch_month('click', '2027-02-01') ->> 'debit')::numeric)::text || ' | '
  || zz.q($q$select count(*)::text from app.fin_receipts('2027-02-01', '2027-02-28') where id = 'c8'$q$),
  '^45000 \| 45000 \| 0$');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
