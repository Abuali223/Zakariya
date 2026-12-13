-- =====================================================================
-- test-fin-recon.sql — moliya ish rejasi 3-bosqichi, F3.6 (fin-recon.sql) sinovi: RP-11 va Click / Uzum kabineti bilan kunlik
--   solishtirish. Qabul mezoni: «Farqlar kunlik».
--   (A) huquqlar: kim ko'radi, kim yuklaydi va izoh yozadi; ichki funksiyalar va jadvallar yopiq;
--   (B) faylni tekshirish: kanal, xesh, bo'sh fayl, qator xatolari (raqami bilan), takror ID, davr;
--   (C) oldindan ko'rish (hech narsa yozilmaydi), yuklash, o'sha faylni qayta yuklash;
--   (D) kunlik farqlar: summa, tizimda / kabinetda yo'q, kun siljishi, bekor qilish holati, qo'lda kiritilgan to'lov, ma'lumot yo'q
--       kun; kun tafsiloti; keyingi fayl qatorni yangilaydi;
--   (E) kun izohi (tushuntirildi), kanal holati, o'zgarishlar jurnali;
--   (F) Uzum alohida, RP-11 oy hisoboti.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-recon.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Nomlar, tranzaksiya raqamlari, summalar to'qima (raqamlar 0 bilan boshlanadi —
--   haqiqiy emas). Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.fin_rc_rows)
     or exists (select 1 from public.payments) then
    raise exception 'test-fin-recon.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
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
create or replace function zz.imp(p_uid text, p jsonb) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_rc_import(%L::jsonb)::text', p::text)); end $$;
create or replace function zz.st(p_uid text, p_ch text, p_from date, p_to date) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_rc_state(%L, %L, %L)::text', p_ch, p_from, p_to)); end $$;
create or replace function zz.day(p_uid text, p_ch text, p_day date) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_rc_day(%L, %L)::text', p_ch, p_day)); end $$;
create or replace function zz.note(p_uid text, p jsonb) returns text language plpgsql as $$
begin return zz.as(p_uid, format('select public.fin_rc_note(%L::jsonb)::text', p::text)); end $$;
-- kunlar qisqa ko'rinishda: KK:holat:farq:farqlar soni
create or replace function zz.days(p_ch text, p_from date, p_to date) returns text language plpgsql as $$
declare r text;
begin
  execute format($q$select string_agg(to_char(d.day, 'DD') || ':' || d.status || ':' || trim_scale(d.diff) || ':' || d.issues, '|' order by d.day)
                      from app.fin_rc_days(%L, %L, %L) d$q$, p_ch, p_from, p_to) into r;
  return r;
end $$;
create or replace function zz.items(p jsonb) returns text language sql as $$
  select coalesce(string_agg((i ->> 'issue') || ':' || coalesce(i ->> 'transId', '-') || ':' || coalesce(i ->> 'studentName', '-'), ',' order by o), '')
    from jsonb_array_elements(p -> 'items') with ordinality x(i, o) $$;
create or replace function zz.file(p_ch text, p_hash text, p_rows jsonb, p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('channel', p_ch, 'fileName', 'kabinet.csv', 'fileHash', repeat(p_hash, 64), 'rows', p_rows) || p_extra $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1','T-1','Sinov A',5,'A','uz','',1,'[]'), ('s2','T-2','Sinov B',5,'A','uz','',2,'[]');
insert into public.payments (id, "studentId", provider, amount, status, matched, raw, click_trans_id, "transId", "createdAt", "reversedAt") values
  ('click_0101', 's1', 'click', 100000, 'applied',  true, '{}', '0101', null, '2027-01-05 10:00+05', null),
  ('click_0102', 's2', 'click',  50000, 'applied',  true, '{}', '0102', null, '2027-01-05 11:00+05', null),
  ('click_0103', 's1', 'click', 200000, 'applied',  true, '{}', '0103', null, '2027-01-06 10:00+05', null),
  ('click_0105', 's2', 'click',  30000, 'reversed', true, '{}', '0105', null, '2027-01-07 10:00+05', '2027-01-09 12:00+05'),
  ('click_0106', 's1', 'click',  60000, 'reversed', true, '{}', '0106', null, '2027-01-07 11:00+05', '2027-01-09 13:00+05'),
  ('click_0107', 's2', 'click',  40000, 'applied',  true, '{}', '0107', null, '2027-01-08 10:00+05', null),
  ('click_0108', 's1', 'click',  25000, 'applied',  true, '{}', '0108', null, '2027-01-08 23:50+05', null),
  ('click_0109', 's1', 'click',  33000, 'pending',  false, '{}', '0109', null, '2027-01-08 12:00+05', null),
  ('man_t1',     's1', 'click',  15000, 'applied',  true, '{"manual":true}', null, null, '2027-01-10 10:00+05', null),
  ('man_t2',     's2', 'click',  12000, 'applied',  true, '{"manual":true}', null, null, '2027-01-10 11:00+05', null),
  ('uzum_U1',    's1', 'uzum',  300000, 'applied',  true, '{}', null, 'U1', '2027-01-06 10:00+05', null),
  ('uzum_U2',    's2', 'uzum',   50000, 'applied',  true, '{}', null, 'U2', '2027-01-06 12:00+05', null),
  ('n1',         's2', 'cash',   99000, 'applied',  true, '{}', null, null, '2027-01-06 12:00+05', null);
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
select set_config('zz.f1', zz.file('click', 'a', $j$[
  {"transId":"0101","day":"2027-01-05","amount":100000,"state":"ok"},
  {"transId":"0102","day":"2027-01-05","amount":45000,"state":"ok"},
  {"transId":"0104","day":"2027-01-06","amount":70000,"state":"ok"},
  {"transId":"0105","day":"2027-01-07","amount":30000,"state":"cancel"},
  {"transId":"0106","day":"2027-01-07","amount":60000,"state":"ok"},
  {"transId":"0107","day":"2027-01-08","amount":40000,"state":"cancel"},
  {"transId":"0108","day":"2027-01-09","amount":25000,"state":"ok"},
  {"transId":"0110","day":"2027-01-10","amount":15000,"state":"ok"},
  {"transId":"0111","day":"2027-01-10","amount":9000,"state":"cancel"}]$j$, '{"periodFrom":"2027-01-05","periodTo":"2027-01-10"}')::text, true);

-- ---------- (A) huquqlar ----------
select zz.chk('A1 muallim, kassir va anonim solishtirishni ko''rmaydi; Moliya menejeri, buxgalter va Direktor ko''radi',
  zz.h(zz.st('U_TCH', 'click', '2027-01-05', '2027-01-10')) || ' | ' || zz.h(zz.st('U_KAS', 'click', '2027-01-05', '2027-01-10')) || ' | '
  || zz.h(zz.st(null, 'click', '2027-01-05', '2027-01-10')) || ' | '
  || (zz.js(zz.st('U_FM', 'click', '2027-01-05', '2027-01-10')) ->> 'channel') || ':' || (zz.js(zz.st('U_ACC', 'click', '2027-01-05', '2027-01-10')) ->> 'channel')
  || ':' || (zz.js(zz.st('U_DIR', 'uzum', '2027-01-05', '2027-01-10')) ->> 'channel'),
  '^fin:rc_rights \| fin:rc_rights \| ERR 42501 .* \| click:click:uzum$');

select zz.chk('A2 ichki funksiyalar va jadvallarga to''g''ridan-to''g''ri yozish yopiq; kassir fayl yuklamaydi va izoh yozmaydi',
  zz.h(zz.as('U_DIR', $q$select count(*)::text from app.fin_rc_items('click', '2027-01-05', '2027-01-10')$q$)) || ' | '
  || zz.h(zz.as('U_DIR', $q$select count(*)::text from app.fin_rc_days('click', '2027-01-05', '2027-01-10')$q$)) || ' | '
  || zz.h(zz.as('U_DIR', $q$insert into public.fin_rc_days (id, channel, day, note) values ('click:2027-01-05', 'click', '2027-01-05', 'qo''lda izoh') returning id$q$)) || ' | '
  || zz.h(zz.imp('U_KAS', current_setting('zz.f1')::jsonb)) || ' | '
  || zz.h(zz.note('U_KAS', '{"channel":"click","day":"2027-01-05","note":"Sinov izohi"}')),
  '^ERR 42501 .* \| ERR 42501 .* \| ERR 42501 .* \| fin:rc_rights \| fin:rc_rights$');

-- ---------- (B) faylni tekshirish ----------
select zz.chk('B1 noto''g''ri kanal, xesh, bo''sh fayl, ID / summa / holat / sana noto''g''ri qator — rad (qator raqami bilan)',
  zz.h(zz.imp('U_FM', zz.file('payme', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"ok"}]'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"ok"}]') || '{"fileHash":"xyz"}')) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[]'))) || ' | '
  || zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"ok"},{"transId":"2","day":"2027-01-05","amount":-5,"state":"ok"}]')) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1 2","day":"2027-01-05","amount":1,"state":"ok"}]'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":"100","state":"ok"}]'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1.005,"state":"ok"}]'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"pending"}]'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-02-31","amount":1,"state":"ok"}]'))),
  '^fin:rc_channel \| fin:rc_bad \| fin:rc_empty \| ERR 22023 \[fin:rc_row\] 2-qator: summa noto''g''ri \| fin:rc_row \| fin:rc_row \| fin:rc_row \| fin:rc_row \| fin:rc_row$');

select zz.chk('B2 faylda takror ID, davrdan tashqari sana, kelajakdagi davr va 3 oydan uzun davr — rad',
  zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"ok"},{"transId":"1","day":"2027-01-06","amount":2,"state":"ok"}]'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"ok"}]', '{"periodFrom":"2027-01-06","periodTo":"2027-01-10"}'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"ok"}]', '{"periodFrom":"2027-01-05","periodTo":"2027-01-25"}'))) || ' | '
  || zz.h(zz.imp('U_FM', zz.file('click', 'a', '[{"transId":"1","day":"2027-01-05","amount":1,"state":"ok"}]', '{"periodFrom":"2026-10-01","periodTo":"2027-01-10"}'))),
  '^fin:rc_dup_row \| fin:rc_period \| fin:rc_period \| fin:rc_period$');

-- ---------- (C) oldindan ko'rish va yuklash ----------
select zz.chk('C1 oldindan ko''rish: sanoq va farqli kunlar qaytadi, bazaga hech narsa yozilmaydi',
  (select (j ->> 'dryRun') || ':' || coalesce(j ->> 'importId', '-') || ':' || (j -> 'counts' ->> 'total') || '/' || (j -> 'counts' ->> 'new') || ':'
          || trim_scale((j ->> 'okSum')::numeric) || ':' || (j ->> 'diffDays') || ':' || jsonb_array_length(j -> 'days')
     from (select zz.js(zz.imp('U_FM', current_setting('zz.f1')::jsonb || '{"dryRun":true}')) j) x) || ' | '
  || zz.q('select count(*)::text || ''/'' || (select count(*) from public.fin_rc_imports) from public.fin_rc_rows'),
  '^true:-:9/9:315000:5:6 \| 0/0$');

select zz.chk('C2 yuklash: 9 ta yangi qator, kim yuklagani yoziladi; o''sha fayl qayta — hech narsa o''zgarmaydi',
  (select (j ->> 'dryRun') || ':' || (j ->> 'duplicate') || ':' || ((j ->> 'importId') like 'rci\_%')::text || ':' || (j -> 'counts' ->> 'new') || ':' || (j ->> 'diffDays')
     from (select zz.js(zz.imp('U_FM', current_setting('zz.f1')::jsonb)) j) x) || ' | '
  || (zz.js(zz.imp('U_ACC', current_setting('zz.f1')::jsonb)) ->> 'duplicate') || ' | '
  || zz.q($q$select count(*)::text || ':' || (select "createdByName" || ':' || "rowsTotal" || ':' || "periodFrom" || '..' || "periodTo" from public.fin_rc_imports) from public.fin_rc_rows$q$),
  '^false:false:true:9:5 \| true \| 9:Sinov Moliyachi:9:2027-01-05\.\.2027-01-10$');

-- ---------- (D) kunlik farqlar ----------
select zz.chk('D1 kunlar: summa farqi, tizimda yo''q / kabinetda yo''q, kun siljishi, bekor qilish holati, qo''lda kiritilgan to''lov; fayl davridan tashqari — ma''lumot yo''q',
  zz.q($q$select zz.days('click', '2027-01-05', '2027-01-11')$q$),
  '^05:diff:5000:1\|06:diff:130000:2\|07:ok:0:0\|08:diff:65000:2\|09:diff:-85000:1\|10:diff:12000:1\|11:nodata:0:0$');

select zz.chk('D2 kun tafsiloti: farq turi, tranzaksiya va o''quvchi; qaytarilgan va bekor qilingan juftlik — mos',
  zz.items(zz.js(zz.day('U_FM', 'click', '2027-01-06'))) || ' | ' || zz.items(zz.js(zz.day('U_FM', 'click', '2027-01-08'))) || ' | '
  || zz.items(zz.js(zz.day('U_FM', 'click', '2027-01-09'))) || ' | ' || zz.items(zz.js(zz.day('U_FM', 'click', '2027-01-10'))) || ' | '
  || (zz.js(zz.day('U_FM', 'click', '2027-01-07')) ->> 'matched') || ':' || (zz.js(zz.day('U_FM', 'click', '2027-01-07')) ->> 'status'),
  '^missing_cab:0103:Sinov A,missing_sys:0104:- \| day:0108:Sinov A,status:0107:Sinov B \| status:0106:Sinov A \| manual:0110:Sinov A,missing_cab:-:Sinov B \| 1:ok$');

select zz.chk('D3 kun tafsiloti: tizim va kabinet summasi, farq; kutilayotgan (pending) to''lov hisobga kirmaydi',
  (select trim_scale((j ->> 'sys')::numeric) || '/' || trim_scale((j ->> 'cab')::numeric) || '/' || trim_scale((j ->> 'diff')::numeric) || ':' || (j ->> 'sysN') || ':' || (j ->> 'cabN')
     from (select zz.js(zz.day('U_ACC', 'click', '2027-01-08')) j) x),
  '^65000/0/65000:2:0$');

select zz.chk('D4 keyingi fayl qatorni o''zgartiradi (summa tuzatildi): sanoq yangi / o''zgarishsiz / o''zgargan, 5-kun mos',
  (select (j -> 'counts' ->> 'total') || '/' || (j -> 'counts' ->> 'new') || '/' || (j -> 'counts' ->> 'same') || '/' || (j -> 'counts' ->> 'changed')
     from (select zz.js(zz.imp('U_FM', zz.file('click', 'b', '[{"transId":"0101","day":"2027-01-05","amount":100000,"state":"ok"},{"transId":"0102","day":"2027-01-05","amount":50000,"state":"ok"}]'))) j) x) || ' | '
  || zz.q($q$select zz.days('click', '2027-01-05', '2027-01-05')$q$) || ' | '
  || zz.q($q$select count(*)::text from public.fin_rc_imports$q$),
  '^2/0/1/1 \| 05:ok:0:0 \| 2$');

-- ---------- (E) izoh ----------
select zz.chk('E1 izoh: qisqa izoh va kelajak kuni — rad; izoh yozilsa kun «tushuntirildi», o''chirilsa — yana farq',
  zz.h(zz.note('U_FM', '{"channel":"click","day":"2027-01-06","note":"abc"}')) || ' | '
  || zz.h(zz.note('U_FM', '{"channel":"click","day":"2027-01-25","note":"Kelajak kuni izohi"}')) || ' | '
  || (zz.js(zz.note('U_ACC', '{"channel":"click","day":"2027-01-06","note":"Kabinet  hisoboti   kechikdi"}')) -> 'day' ->> 'status') || ':'
  || (zz.js(zz.day('U_FM', 'click', '2027-01-06')) ->> 'note') || ':' || (zz.js(zz.day('U_FM', 'click', '2027-01-06')) ->> 'noteBy') || ' | '
  || (zz.js(zz.note('U_DIR', '{"channel":"click","day":"2027-01-08","note":"Sinov izohi"}')) -> 'day' ->> 'status') || ':'
  || (zz.js(zz.note('U_DIR', '{"channel":"click","day":"2027-01-08","note":""}')) -> 'day' ->> 'status'),
  '^fin:rc_note \| fin:rc_period \| explained:Kabinet hisoboti kechikdi:Sinov Buxgalter \| explained:diff$');

select zz.chk('E2 kanal holati: kunlar soni (mos / farq / tushuntirilgan / ma''lumot yo''q), oxirgi yopilgan kun, fayllar ro''yxati',
  (select (t ->> 'okDays') || '/' || (t ->> 'diffDays') || '/' || (t ->> 'explainedDays') || '/' || (t ->> 'nodataDays') || ':' || (j ->> 'lastCovered') || ':'
          || jsonb_array_length(j -> 'imports') || ':' || jsonb_array_length(j -> 'days')
     from (select zz.js(zz.st('U_FM', 'click', '2027-01-05', '2027-01-12')) j) x, lateral (select j -> 'totals' t) y),
  '^2/3/1/2:2027-01-10:2:8$');

select zz.chk('E3 izoh o''zgarishlar jurnaliga yoziladi',
  zz.q($q$select count(*)::text from public.change_log where tbl = 'fin_rc_days'$q$),
  '^[1-9][0-9]*$');

-- ---------- (F) Uzum va RP-11 ----------
select zz.chk('F1 Uzum alohida: o''z fayli va kunlari; Click kunlari o''zgarmaydi',
  (zz.js(zz.imp('U_FM', zz.file('uzum', 'a', '[{"transId":"U1","day":"2027-01-06","amount":300000,"state":"ok"}]'))) -> 'counts' ->> 'new') || ' | '
  || zz.q($q$select zz.days('uzum', '2027-01-06', '2027-01-07')$q$) || ' | '
  || zz.items(zz.js(zz.day('U_FM', 'uzum', '2027-01-06'))) || ' | '
  || zz.q($q$select zz.days('click', '2027-01-07', '2027-01-07')$q$),
  '^1 \| 06:diff:50000:1\|07:nodata:0:0 \| missing_cab:U2:Sinov B \| 07:ok:0:0$');

select zz.chk('F2 RP-11: har kanal kunlik tushum, Click / Uzum — kabinet va holat, oy 5710 bloki; muallim ko''rmaydi',
  (select string_agg((c ->> 'id') || ':' || (c ->> 'recon') || ':' || jsonb_array_length(c -> 'daily') || ':' || (c -> 'month5710' is not null)::text, ',' order by c ->> 'id')
     from jsonb_array_elements(zz.js(zz.as('U_FM', $q$select public.fin_rp11('2027-01-15')::text$q$)) -> 'channels') c
    where c ->> 'id' in ('click', 'uzum', 'pos')) || ' | '
  || (select (d ->> 'status') || ':' || trim_scale((d ->> 'cab')::numeric)
        from jsonb_array_elements(zz.js(zz.as('U_FM', $q$select public.fin_rp11('2027-01-15')::text$q$)) -> 'channels') c, jsonb_array_elements(c -> 'daily') d
       where c ->> 'id' = 'uzum' and d ->> 'day' = '2027-01-06') || ' | '
  || zz.h(zz.as('U_TCH', $q$select public.fin_rp11('2027-01-15')::text$q$)),
  '^click:true:20:true,pos:false:[0-9]+:true,uzum:true:20:true \| diff:300000 \| fin:rc_rights$');

-- ---------- Natija ----------
select (case when ok then 'PASS' else 'FAIL' end) || ' ' || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
