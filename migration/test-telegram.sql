-- =====================================================================
-- test-telegram.sql — telegram.sql xabar navbati triggerlari (notify_queue) sinovi (audit 2026-12-15):
--   A9-F3 — «to'lov qabul qilindi» faqat o'quvchiga haqiqiy pul kelganda: oddiy to'lov va bo'lingan to'lovning bola qatorlari — navbatga;
--           avans ko'chirmasi (reattribute_avans, provider 'reattr') va bo'lingan to'lovning ota qatori ('split') — YO'Q.
--   A9-F4 — sinf e'loni nusxasida muddat ("expiresAt"): yozilganda, muddat tahririda (uzaytirish / olib tashlash) yangilanadi; sarlavha
--           tahriri muddatni saqlaydi; yuborilgan ('done') nusxa o'zgarmaydi.
--   Pul RPC'lari (reattribute_avans, split_payment) — haqiqiy, server (service_role) nomidan.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-telegram.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.notify_queue) then
    raise exception 'test-telegram.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
set local iqror.migrating = '1';
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus") values
  ('TG-1', 'IQ-7001', 'Sinov Bir', 5, 'A', 'uz', ''), ('TG-2', 'IQ-7002', 'Sinov Ikki', 5, 'A', 'uz', ''),
  ('TG-3', 'IQ-7003', 'Sinov Uch', 6, 'B', 'uz', '');
insert into public.student_private (id, "fatherName", "parentPhone") values ('TG-1','Sinov Karim','998000007001'), ('TG-2','Sinov Karim','998000007001');   -- aka-uka: umumiy telefon va ota ismi (avans ko'chirish sharti)
insert into public.student_credit (id, "studentId", credit) values ('IQ-7001', 'IQ-7001', 1000000);
set local iqror.migrating = '';

create schema if not exists zz;
-- p_who: 'service' (server: service_role) | foydalanuvchi id (authenticated + JWT sub)
create or replace function zz.as(p_who text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  if p_who = 'service' then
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
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
-- navbat yozuvi: holat va to'lov o'quvchisi / summasi ('-' — yozuv yo'q)
create or replace function zz.q(p_id text) returns text language sql as $$
  select coalesce((select status || ':' || coalesce(payload ->> 'studentId', '') || ':' || coalesce(payload ->> 'amount', '') from public.notify_queue where id = p_id), '-')
$$;
-- e'lon nusxasidagi muddat: '<ISO>' | 'null' (maydon bor, qiymati yo'q) | 'yo''q' (maydon yo'q)
create or replace function zz.exp(p_id text) returns text language sql as $$
  select coalesce((select case when not (payload ? 'expiresAt') then 'yo''q' when payload ->> 'expiresAt' is null then 'null'
                               else to_char((payload ->> 'expiresAt')::timestamptz at time zone 'Asia/Tashkent', 'YYYY-MM-DD HH24:MI') end
                     from public.notify_queue where id = p_id), '-')
$$;

-- ===== (P) «To'lov qabul qilindi» navbati =====
set local iqror.migrating = '1';
insert into public.payments (id, "studentId", provider, amount, status, matched, "createdAt") values
  ('TP1', 'IQ-7001', 'click', 500000, 'applied', true, now());
set local iqror.migrating = '';
select zz.chk('P01 oddiy (qo''llangan) to''lov — navbatga tushdi (o''quvchi, summa)', zz.q('pay__TP1'), '^pending:IQ-7001:500000$');

-- RPC alohida so'rovda (\gset): natijasi keyingi so'rovda o'qiladi (bitta so'rov ichida uning yozuvlari ko'rinmaydi)
select zz.as('service', $q$select (public.reattribute_avans('IQ-7001', 'IQ-7002', 300000, 'Sinov', 'mv1') ->> 'ok')$q$) as p02 \gset
select zz.chk('P02 avans ko''chirmasi (reattribute_avans) bajarildi',
  :'p02' || '|' || (select string_agg(id || '/' || provider || '/' || amount::text, ',' order by id) from public.payments where id like 'reattr:mv1:%'),
  '^true\|reattr:mv1:in/reattr/300000,reattr:mv1:out/reattr/-300000$');
select zz.chk('P03 A9-F3: avans ko''chirmasi — «to''lov qabul qilindi» navbatga YOZILMADI (yangi pul emas; ikkala qator ham)',
  zz.q('pay__reattr:mv1:in') || '|' || zz.q('pay__reattr:mv1:out'), '^-\|-$');

-- bo'lingan to'lov: ota qatorda taxminiy o'quvchi (IQ-7003) bor, haqiqatda pul IQ-7001 va IQ-7002 niki
set local iqror.migrating = '1';
insert into public.payments (id, "studentId", provider, amount, status, matched, "payerName", "createdAt") values
  ('TP2', 'IQ-7003', 'click', 900000, 'unmatched', false, 'Sinov To''lovchi', now());
set local iqror.migrating = '';
select zz.chk('P04 biriktirilmagan to''lov — navbatga tushmadi (avvalgidek)', zz.q('pay__TP2'), '^-$');
select zz.as('service', $q$select (public.split_payment('TP2', 'click', '[{"sid":"IQ-7001","amount":400000},{"sid":"IQ-7002","amount":500000}]'::jsonb) ->> 'ok')$q$) as p05 \gset
select zz.chk('P05 to''lov bo''lindi (split_payment)', :'p05' || '|' || (select status from public.payments where id = 'TP2'), '^true\|split$');
select zz.chk('P06 A9-F3: bo''lingan to''lovning ota qatori — navbatga YOZILMADI (taxminiy o''quvchiga butun summa bilan xabar ketmaydi)',
  zz.q('pay__TP2'), '^-$');
select zz.chk('P07 bo''lingan to''lovning bola qatorlari — har biri o''z o''quvchisi va summasi bilan navbatda (haqiqiy pul)',
  zz.q('pay__TP2:s:IQ-7001') || '|' || zz.q('pay__TP2:s:IQ-7002'), '^pending:IQ-7001:400000\|pending:IQ-7002:500000$');
select zz.chk('P08 navbatdagi to''lov yozuvlari — faqat haqiqiy pullar (oddiy to''lov va ikki bola qator)',
  (select string_agg(id, ',' order by id) from public.notify_queue where type = 'payment'), '^pay__TP1,pay__TP2:s:IQ-7001,pay__TP2:s:IQ-7002$');

-- ===== (E) Sinf e'loni nusxasidagi muddat =====
set local iqror.migrating = '1';
insert into public.class_announcements (id, "classKeys", title, body, "expiresAt") values
  ('TA1', '["uz-5-A"]', 'Sinov: ertaga maktab yopiq', 'Sinov matni', '2026-12-15 23:59+05'),
  ('TA2', '["all"]', 'Sinov: muddatsiz', null, null);
set local iqror.migrating = '';
select zz.chk('E01 A9-F4: yangi e''lon nusxasida muddat bor (Toshkent vaqti); muddatsiz e''londa — null',
  zz.exp('ann__TA1') || '|' || zz.exp('ann__TA2') || '|' || (select status from public.notify_queue where id = 'ann__TA1'),
  '^2026-12-15 23:59\|null\|pending$');
update public.class_announcements set "expiresAt" = '2026-12-16 12:00+05' where id = 'TA1';
select zz.chk('E02 A9-F4: faqat muddat tahrirlandi (uzaytirildi) — hali yuborilmagan nusxa ham yangilandi', zz.exp('ann__TA1'), '^2026-12-16 12:00$');
update public.class_announcements set title = 'Sinov: ertaga maktab yopiq (tuzatildi)' where id = 'TA1';
select zz.chk('E03 sarlavha tahriri — sarlavha yangilandi, muddat saqlandi',
  (select payload ->> 'title' from public.notify_queue where id = 'ann__TA1') || '|' || zz.exp('ann__TA1'),
  '^Sinov: ertaga maktab yopiq \(tuzatildi\)\|2026-12-16 12:00$');
update public.class_announcements set "expiresAt" = null where id = 'TA1';
select zz.chk('E04 A9-F4: muddat olib tashlandi — nusxada ham null', zz.exp('ann__TA1'), '^null$');
update public.notify_queue set status = 'done', "processedAt" = now() where id = 'ann__TA2';
update public.class_announcements set "expiresAt" = '2026-12-01 00:00+05' where id = 'TA2';
select zz.chk('E05 yuborilgan («done») nusxa tahrirda o''zgarmaydi', zz.exp('ann__TA2') || '|' || (select status from public.notify_queue where id = 'ann__TA2'), '^null\|done$');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
