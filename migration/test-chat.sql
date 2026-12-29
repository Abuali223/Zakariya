-- =====================================================================
-- test-chat.sql — chat.sql sinovi (egasi, 2026-12-24): sinf × fan xonalari, shaxsiy yozishma, fayl yo'li va storage policy, chegaralar,
--   umumiy chat (kim yozadi), shikoyat, yashirish, Direktor o'qishi, ota-ona rejimi va 30-iyun tozalashi (faqat chat ma'lumoti o'chadi).
--   Har chaqiruv haqiqiy rol bilan (anon yoki authenticated + JWT sub) — GRANT va RLS haqiqiy.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-chat.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.chat_messages) then
    raise exception 'test-chat.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
set local iqror.migrating = '1';
insert into public.users (id, name, email, role, status) values
  ('U_DIR','Direktor','d@example.org','director','active'), ('U_ZAV','Zavuch','z@example.org','zavuch','active'),
  ('U_RUS','Rus Ustoz','rus@example.org','teacher','active'), ('U_MAT','Mat Ustoz','mat@example.org','teacher','active'),
  ('U_ADB','Adabiyot Ustoz','adb@example.org','teacher','active'), ('U_BLK','Bloklangan Ustoz','blk@example.org','teacher','blocked'),
  ('U_KUR','Kurator','kur@example.org','kurator','active'), ('U_HOM','Sinf Rahbari','hom@example.org','teacher','active'),
  ('U_KAS','Kassir','kas@example.org','kassir','active'),
  ('U_S1','O''quvchi 1','s1@example.org','student','active'), ('U_S2','O''quvchi 2','s2@example.org','student','active'),
  ('U_S3','O''quvchi 3','s3@example.org','student','active'), ('U_P1','Ota-ona 1','p1@example.org','parent','active'),
  ('U_NEW','Bog''lanmagan','n@example.org','student','active'), ('U_PEN','Kutilayotgan','pen@example.org','student','active'),
  ('U_ARX','Arxiv','arx@example.org','student','active'), ('U_P2','Ota-ona 2','p2@example.org','parent','active')
on conflict (id) do update set role = excluded.role, status = excluded.status, name = excluded.name;
update public.users set "assignedClasses" = '["uz-5-B","uz-6-A"]', "assignedSubjects" = '["Rus tili","Adabiyot"]' where id = 'U_RUS';   -- 5-B rus tili, 6-A adabiyot
update public.users set "assignedClasses" = '["uz-5-B"]', "assignedSubjects" = '["Matematika"]' where id = 'U_MAT';
update public.users set "assignedClasses" = '["uz-5-B"]', "assignedSubjects" = '["Adabiyot"]'   where id = 'U_ADB';
update public.users set "assignedClasses" = '["uz-5-B"]', "assignedSubjects" = '["Kimyo"]'      where id = 'U_BLK';
update public.users set "assignedClasses" = '["uz-5-B"]' where id = 'U_KUR';
update public.users set "homeroomClasses" = '["uz-5-B"]', "assignedSubjects" = '["Rus tili"]' where id = 'U_HOM';
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "exitAt") values
  ('IQ-0501','IQ-0501','Bola Bir',5,'B','uz','',null), ('IQ-0502','IQ-0502','Bola Ikki',5,'B','uz','',null),
  ('IQ-0601','IQ-0601','Bola Olti',6,'A','uz','',null), ('IQ-0599','IQ-0599','Bola Chiqqan',5,'B','uz','chiqdi','2026-01-10');
insert into public.child_claims (id, uid, "studentId", code, status) values
  ('c1','U_S1','IQ-0501','A','active'), ('c2','U_S2','IQ-0502','B','active'), ('c3','U_S3','IQ-0601','C','active'),
  ('c4','U_P1','IQ-0501','A','active'), ('c5','U_PEN','IQ-0501','A','pending'), ('c6','U_ARX','IQ-0599','D','active'),
  ('c7','U_P2','IQ-0501','A','active'), ('c8','U_P2','IQ-0502','B','active');   -- bir sinfda ikki farzand
insert into public.homework (id, "classKey", subject, text, "dueDate") values ('hw1','uz-5-B','Rus tili','Sinov','2026-12-02');
insert into public.homework_marks (id, "homeworkId", "studentId", status) values ('x','hw1','IQ-0501','done');
set local iqror.migrating = '';
grant usage on schema storage to anon, authenticated;
grant select, insert, update, delete on storage.objects to anon, authenticated;   -- haqiqiy Supabase'dagidek: chegara — faqat RLS

create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; else execute 'set local role authenticated'; end if;
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;
create or replace function zz.id(p text) returns uuid language sql immutable as $$ select md5(p)::uuid $$;
-- yuborish: 'ok' yoki xato
create or replace function zz.send(p_uid text, p_key text, p_ck text, p_subj text, p_sid text, p_body text, p_kind text default 'msg', p_files uuid[] default null, p_as text default null) returns text language sql as $$
  select zz.as(p_uid, format('select case when (public.chat_send(%L, %L, %L, %L, %L, %L, %L, %L::uuid[], %L))->>''id'' is not null then ''ok'' end',
    zz.id(p_key), p_ck, p_subj, p_sid, p_body, p_kind, case when p_kind = 'homework' then '2026-12-30' end, p_files, p_as)) $$;
create or replace function zz.list(p_uid text, p_ck text, p_subj text, p_sid text) returns text language sql as $$
  select zz.as(p_uid, format('select (r->>''as'') || ''/'' || (r->>''canWrite'') || '':'' || coalesce((select string_agg(coalesce(i->>''body'', ''-''), ''|'' order by (i->>''seq'')::int) from jsonb_array_elements(r->''items'') i), '''') from public.chat_list(%L, %L, %L) r', p_ck, p_subj, p_sid)) $$;
-- fayl: joy so'rash -> storage'ga (chaqiruvchi nomidan) yozish. zz.f da id va yo'l
create table if not exists zz.f (key text primary key, id uuid, path text);
truncate zz.f;
create or replace function zz.up(p_uid text, p_key text, p_ck text, p_subj text, p_sid text, p_mime text, p_size bigint) returns text language plpgsql as $$
declare r text;
begin
  r := zz.as(p_uid, format('select public.chat_upload(%L, %L, %L, %L, %L, %L)::text', p_ck, p_subj, p_sid, 'daftar.x', p_mime, p_size));
  if r like 'ERR%' then return r; end if;
  insert into zz.f values (p_key, (r::jsonb ->> 'id')::uuid, r::jsonb ->> 'path');
  return 'ok';
end $$;
create or replace function zz.put(p_uid text, p_path text, p_mime text, p_size bigint) returns text language sql as $$
  select zz.as(p_uid, format('with x as (insert into storage.objects (bucket_id, name, metadata) values (''chat'', %L, %L) returning 1) select count(*)::text from x',
    p_path, jsonb_build_object('size', p_size, 'mimetype', p_mime))) $$;
create or replace function zz.see(p_uid text, p_path text) returns text language sql as $$
  select zz.as(p_uid, format('select count(*)::text from storage.objects where bucket_id = ''chat'' and name = %L', p_path)) $$;
create or replace function zz.pt(p_key text) returns text language sql as $$ select path from zz.f where key = p_key $$;
create or replace function zz.fid(p_key text) returns uuid[] language sql as $$ select array[id] from zz.f where key = p_key $$;

-- ===== A. Yozish: sinf va fan =====
select zz.chk('A01 rus tili o''qituvchisi 5-B ga uy vazifasi beradi', zz.send('U_RUS','a1','uz-5-B','Rus tili',null,'RUS-VAZIFA','homework'), '^ok$');
select zz.chk('A02 matematika o''qituvchisi rus tili chatiga yoza olmaydi', zz.send('U_MAT','a2','uz-5-B','Rus tili',null,'x'), '^ERR 42501');
select zz.chk('A03 matematika o''qituvchisi 6-A matematikasiga (biriktirilmagan sinf) yoza olmaydi', zz.send('U_MAT','a3','uz-6-A','Matematika',null,'x'), '^ERR 42501');
select zz.chk('A04 o''quvchi o''z rus tili o''qituvchisiga savol beradi', zz.send('U_S1','a4','uz-5-B','Rus tili','IQ-0501','BIR-SAVOL'), '^ok$');
select zz.chk('A05 o''qituvchi javob beradi', zz.send('U_RUS','a5','uz-5-B','Rus tili','IQ-0501','JAVOB'), '^ok$');
select zz.chk('A06 o''quvchi umumiy chatga yozadi (standart); boshqa sinf va o''qituvchisi yo''q fan — yo''q',
  zz.send('U_S1','a6','uz-5-B','Rus tili',null,'BIR-UMUMIY') || '|' || zz.send('U_S3','a6b','uz-5-B','Rus tili',null,'x') || '|' || zz.send('U_S1','a6c','uz-5-B','Fizika',null,'x'), '^ok\|ERR 42501 Bu chat sizga[^|]*\|ERR 42501.*biriktirilmagan$');
select zz.chk('A07 o''quvchi sinfdoshi nomidan / yozishmasiga yoza olmaydi', zz.send('U_S1','a7','uz-5-B','Rus tili','IQ-0502','x'), '^ERR 42501');
select zz.chk('A08 6-A o''quvchisi 5-B chatiga yoza olmaydi (o''z raqami bilan ham)', zz.send('U_S3','a8','uz-5-B','Rus tili','IQ-0601','x'), '^ERR 42501');
select zz.chk('A09 o''quvchi o''qituvchisi yo''q fanga yoza olmaydi (Fizika; bloklangan o''qituvchi — Kimyo)',
  zz.send('U_S1','a9','uz-5-B','Fizika','IQ-0501','x') || '|' || zz.send('U_S1','a9b','uz-5-B','Kimyo','IQ-0501','x'), '^ERR 42501.*o''qituvchi biriktirilmagan\|ERR 42501');
select zz.chk('A10 bloklangan o''qituvchi, kurator, sinf rahbari, O''IBDO'', kassir yoza olmaydi',
  zz.send('U_BLK','b1','uz-5-B','Kimyo',null,'x') || '|' || zz.send('U_KUR','b2','uz-5-B','Rus tili',null,'x') || '|' || zz.send('U_HOM','b3','uz-5-B','Rus tili',null,'x')
  || '|' || zz.send('U_ZAV','b4','uz-5-B','Rus tili',null,'x') || '|' || zz.send('U_KAS','b5','uz-5-B','Rus tili',null,'x'), '^(ERR 42501[^|]*(\||$)){5}$');
select zz.chk('A11 Direktor yozmaydi', zz.send('U_DIR','a11','uz-5-B','Rus tili',null,'x'), '^ERR 42501 Direktor chatni faqat o''qiydi');
select zz.chk('A12 bog''lanmagan, tasdiqlanmagan va chiqqan o''quvchi yoza olmaydi',
  zz.send('U_NEW','b6','uz-5-B','Rus tili','IQ-0501','x') || '|' || zz.send('U_PEN','b7','uz-5-B','Rus tili','IQ-0501','x') || '|' || zz.send('U_ARX','b8','uz-5-B','Rus tili','IQ-0599','x'), '^(ERR 42501[^|]*(\||$)){3}$');
select zz.chk('A13 o''qituvchi boshqa sinf yoki chiqqan o''quvchiga 5-B chatidan yoza olmaydi',
  zz.send('U_RUS','b9','uz-5-B','Rus tili','IQ-0601','x') || '|' || zz.send('U_RUS','b10','uz-5-B','Rus tili','IQ-0599','x'), '^(ERR 42501[^|]*(\||$)){2}$');
select zz.chk('A14 kirmagan (anon) — funksiya yopiq', zz.send(null,'b11','uz-5-B','Rus tili',null,'x'), '^ERR 42501 permission denied');
select zz.chk('A15 o''quvchi uy vazifasi turida yubora olmaydi', zz.send('U_S1','b12','uz-5-B','Rus tili','IQ-0501','x','homework'), '^ERR 42501');
select zz.chk('A16 bo''sh va 4000 dan uzun xabar', zz.send('U_S1','b13','uz-5-B','Rus tili','IQ-0501','  ') || '|' || zz.send('U_S1','b14','uz-5-B','Rus tili','IQ-0501',repeat('a',4001)), '^ERR 22023 Xabar bo''sh\|ERR 22023 Xabar juda uzun');
select zz.chk('A17 qayta yuborilgan (bir xil raqam) — bitta xabar; birovning raqami — xato',
  zz.send('U_S1','a4','uz-5-B','Rus tili','IQ-0501','BIR-SAVOL') || '|' || zz.q($q$select count(*)::text from public.chat_messages where body = 'BIR-SAVOL'$q$) || '|' || zz.send('U_S2','a4','uz-5-B','Rus tili','IQ-0502','x'), '^ok\|1\|ERR 23505');
select zz.chk('A18 muallif nomi va roli serverdan', zz.q($q$select string_agg("authorName" || '/' || "authorRole", ',' order by seq) from public.chat_messages$q$), '^Rus Ustoz/teacher,Bola Bir/student,Rus Ustoz/teacher,Bola Bir/student$');

-- ===== B. O'qish =====
select zz.send('U_S2','c1','uz-5-B','Rus tili','IQ-0502','IKKI-SAVOL'), zz.send('U_MAT','c2','uz-5-B','Matematika',null,'MAT-VAZIFA'), zz.send('U_RUS','c3','uz-6-A','Adabiyot',null,'OLTI-A') \g /dev/null
select zz.chk('B01 o''quvchi: umumiy chat va o''z maxsus chati', zz.list('U_S1','uz-5-B','Rus tili',null) || ' ' || zz.list('U_S1','uz-5-B','Rus tili','IQ-0501'), '^student/true:RUS-VAZIFA\|BIR-UMUMIY student/true:BIR-SAVOL\|JAVOB$');
select zz.chk('B02 o''quvchi sinfdoshining savolini ko''rmaydi', zz.list('U_S1','uz-5-B','Rus tili','IQ-0502'), '^ERR 42501');
select zz.chk('B03 boshqa sinf o''quvchisi hech narsasini ko''rmaydi', zz.list('U_S3','uz-5-B','Rus tili',null) || '|' || zz.list('U_S3','uz-5-B','Rus tili','IQ-0501'), '^ERR 42501[^|]*\|ERR 42501');
select zz.chk('B04 boshqa fan o''qituvchisi ko''rmaydi', zz.list('U_MAT','uz-5-B','Rus tili',null) || '|' || zz.list('U_MAT','uz-5-B','Rus tili','IQ-0501'), '^ERR 42501[^|]*\|ERR 42501');
select zz.chk('B05 Direktor hammasini o''qiydi, yoza olmaydi', zz.list('U_DIR','uz-5-B','Rus tili','IQ-0501') || ' ' || zz.list('U_DIR','uz-5-B','Rus tili','IQ-0502'), '^admin/false:BIR-SAVOL\|JAVOB admin/false:IKKI-SAVOL$');
select zz.chk('B06 O''IBDO'', kurator, sinf rahbari, kassir, chiqqan, tasdiqlanmagan — yo''q',
  (select string_agg(left(zz.list(u,'uz-5-B','Rus tili',null), 9), '|') from unnest(array['U_ZAV','U_KUR','U_HOM','U_KAS','U_ARX','U_PEN','U_NEW']) u), '^(ERR 42501(\||$)){7}$');
select zz.chk('B07 jadvallarga to''g''ridan-to''g''ri kirish yo''q (Direktor, o''qituvchi, o''quvchi, anon)',
  (select string_agg(zz.as(u, 'select count(*)::text from public.' || t), '|') from unnest(array['U_DIR','U_RUS','U_S1',null]) u
     cross join unnest(array['chat_messages','chat_files','chat_reads','chat_reports','chat_off','chat_settings','chat_purges']) t), '^(ERR 42501[^|]*(\||$)){28}$');
select zz.chk('B08 to''g''ridan-to''g''ri yozish ham yo''q',
  zz.as('U_RUS', $q$insert into public.chat_messages (id,"classKey",subject,"authorUid","authorRole") values (gen_random_uuid(),'uz-5-B','Rus tili','U_RUS','teacher') returning 1$q$) || '|' ||
  zz.as('U_DIR', $q$delete from public.chat_messages returning 1$q$), '^ERR 42501[^|]*\|ERR 42501');
select zz.chk('B09 ichki yordamchilar va tozalash mijozga yopiq',
  zz.as('U_DIR', 'select public.chat_purge_commit()::text') || '|' || zz.as('U_DIR', 'select public.chat_purge_paths()::text') || '|' || zz.as('U_S1', $q$select app.chat_class_pupils('uz-5-B')::text$q$), '^(ERR 42501[^|]*(\||$)){3}$');
select zz.chk('B10 o''quvchi xonalari: faqat o''z sinfidagi fanlar, o''qituvchi ismi bilan',
  zz.as('U_S1', $q$select string_agg((r->>'classKey') || '/' || (r->>'subject') || '/' || (r->'teachers'->>0), ',' order by r->>'subject') from jsonb_array_elements(public.chat_rooms()->'rooms') r$q$),
  '^uz-5-B/Adabiyot/Adabiyot Ustoz,uz-5-B/Matematika/Mat Ustoz,uz-5-B/Rus tili/Rus Ustoz$');
select zz.chk('B11 o''qituvchi xonalari', zz.as('U_MAT', $q$select string_agg((r->>'classKey') || '/' || (r->>'subject'), ',') from jsonb_array_elements(public.chat_rooms()->'rooms') r$q$), '^uz-5-B/Matematika$');
select zz.chk('B12 o''qilmagan: o''qituvchida 1 (Ikki), ochgach 0',
  zz.as('U_RUS', $q$select string_agg((t->>'studentId') || '=' || (t->>'unread'), ',' order by t->>'studentId') from jsonb_array_elements(public.chat_threads('uz-5-B','Rus tili')) t$q$)
  || ' ' || zz.list('U_RUS','uz-5-B','Rus tili','IQ-0502') || ' ' || zz.list('U_RUS','uz-5-B','Rus tili','IQ-0501') || ' ' ||
  zz.as('U_RUS', $q$select sum((r->>'unread')::int)::text from jsonb_array_elements(public.chat_rooms()->'rooms') r where r->>'classKey' = 'uz-5-B'$q$), 'IQ-0502=1 .* 0$');
select zz.chk('B13 o''quvchilar ro''yxatini o''quvchi va boshqa fan o''qituvchisi olmaydi',
  zz.as('U_S1', $q$select public.chat_threads('uz-5-B','Rus tili')::text$q$) || '|' || zz.as('U_MAT', $q$select public.chat_threads('uz-5-B','Rus tili')::text$q$), '^ERR 42501[^|]*\|ERR 42501');

-- ===== C. Ortiqcha juftlik (sinflar × fanlar) =====
select zz.chk('C01 rus tili o''qituvchisi 5-B adabiyotini ham ko''radi (biriktirish natijasi) — Direktor o''chiradi',
  zz.list('U_RUS','uz-5-B','Adabiyot',null) || ' ' || zz.as('U_DIR', $q$select public.chat_off_set('U_RUS','uz-5-B','Adabiyot',true)::text$q$) || ' ' || zz.list('U_RUS','uz-5-B','Adabiyot',null) || ' ' || zz.list('U_RUS','uz-6-A','Adabiyot',null),
  '^teacher/true:  ERR 42501[^/]*teacher/true:OLTI-A$');
select zz.chk('C02 o''chirishni faqat Direktor', zz.as('U_RUS', $q$select public.chat_off_set('U_RUS','uz-5-B','Adabiyot',false)::text$q$) || '|' || zz.as('U_ZAV', $q$select public.chat_admin()::text$q$), '^ERR 42501[^|]*\|ERR 42501');

-- ===== D. Fayllar =====
select zz.chk('D01 o''qituvchi PDF: joy, yuklash, yuborish',
  zz.up('U_RUS','pdf','uz-5-B','Rus tili',null,'application/pdf',900000) || '|' || zz.put('U_RUS', zz.pt('pdf'), 'application/pdf', 900000) || '|' || zz.send('U_RUS','d1','uz-5-B','Rus tili',null,'','homework', zz.fid('pdf')), '^ok\|1\|ok$');
select zz.chk('D02 o''z sinfi o''quvchilari ochadi, 6-A, boshqa fan o''qituvchisi, O''IBDO'', kassir, anon — yo''q; Direktor — ha',
  (select string_agg(zz.see(u, zz.pt('pdf')), '') from unnest(array['U_S1','U_S2','U_DIR','U_RUS','U_S3','U_MAT','U_ZAV','U_KAS','U_KUR','U_ARX',null]) with ordinality x(u, n)), '^11110000000$');
select zz.chk('D03 shaxsiy yozishma rasmi: sinfdosh ko''rmaydi',
  zz.up('U_S1','img','uz-5-B','Rus tili','IQ-0501','image/jpeg',300000) || '|' || zz.put('U_S1', zz.pt('img'), 'image/jpeg', 250000) || '|' || zz.send('U_S1','d3','uz-5-B','Rus tili','IQ-0501','rasm','msg', zz.fid('img'))
  || '|' || zz.see('U_S1', zz.pt('img')) || zz.see('U_RUS', zz.pt('img')) || zz.see('U_DIR', zz.pt('img')) || zz.see('U_S2', zz.pt('img')) || zz.see('U_S3', zz.pt('img')) || zz.see('U_MAT', zz.pt('img')), '^ok\|1\|ok\|111000$');
select zz.chk('D04 so''ralmagan yo''lga, birovning yo''liga, yuborilgan faylning yo''liga yuklab bo''lmaydi',
  zz.put('U_S1','2026/uz-5-B/rus_tili/sinf/x.pdf','application/pdf',10) || '|' || zz.put('U_S2', zz.pt('img'),'image/jpeg',10) || '|' || zz.put('U_S1', zz.pt('img'),'image/jpeg',10) || '|' || zz.put(null, 'x.pdf','application/pdf',10), '^(ERR 42501[^|]*(\||$)){4}$');
select zz.chk('D05 boshqa sinf / fan / yozishma uchun joy so''rab bo''lmaydi',
  zz.up('U_S3','n1','uz-5-B','Rus tili','IQ-0501','image/png',10) || '|' || zz.up('U_MAT','n2','uz-5-B','Rus tili',null,'image/png',10) || '|' || zz.up('U_S3','n3','uz-5-B','Rus tili',null,'image/png',10) || '|' || zz.up('U_DIR','n4','uz-5-B','Rus tili',null,'image/png',10), '^(ERR 42501[^|]*(\||$)){4}$');
select zz.up('U_S1','mv','uz-5-B','Rus tili','IQ-0501','image/png',100), zz.put('U_S1', zz.pt('mv'), 'image/png', 100) \g /dev/null
select zz.chk('D06 bir chat uchun yuklangan fayl boshqa chatga yoki boshqa odam xabariga qo''shilmaydi',
  zz.send('U_S1','d6','uz-5-B','Matematika','IQ-0501','x','msg', zz.fid('mv')) || '|' || zz.send('U_RUS','d6b','uz-5-B','Rus tili','IQ-0501','x','msg', zz.fid('mv')) || '|' || zz.q($q$select count(*)::text from public.chat_messages where body = 'x'$q$), '^ERR 42501 Fayl[^|]*\|ERR 42501 Fayl[^|]*\|0$');
select zz.chk('D07 turlar: HTML, SVG, EXE yo''q; o''quvchi videosi yo''q, o''qituvchiniki bor',
  zz.up('U_RUS','t1','uz-5-B','Rus tili',null,'text/html',10) || '|' || zz.up('U_RUS','t2','uz-5-B','Rus tili',null,'image/svg+xml',10) || '|' || zz.up('U_S1','t3','uz-5-B','Rus tili','IQ-0501','video/mp4',10) || '|' || zz.up('U_RUS','t4','uz-5-B','Rus tili',null,'video/mp4',5000000), '^ERR 22023 Faqat[^|]*\|ERR 22023 Faqat[^|]*\|ERR 22023 Videoni[^|]*\|ok$');
select zz.chk('D08 fayl chegarasi: rasm 5, PDF 10, video 20 MB',
  zz.up('U_RUS','s1','uz-5-B','Rus tili',null,'image/png',5000001) || '|' || zz.up('U_RUS','s2','uz-5-B','Rus tili',null,'application/pdf',10000001) || '|' || zz.up('U_RUS','s3','uz-5-B','Rus tili',null,'video/mp4',20000001), '5 MB\|.*10 MB\|.*20 MB$');
select zz.up('U_RUS','lie','uz-5-B','Rus tili',null,'image/png',100), zz.put('U_RUS', zz.pt('lie'), 'image/png', 4000000), zz.up('U_RUS','ghost','uz-5-B','Rus tili',null,'image/png',100),
       zz.up('U_RUS','type','uz-5-B','Rus tili',null,'image/png',100), zz.put('U_RUS', zz.pt('type'), 'text/html', 100) \g /dev/null
select zz.chk('D09 haqiqiy hajm so''ralganidan katta, yuklanmagan yoki turi boshqa fayl yuborilmaydi',
  zz.send('U_RUS','d9','uz-5-B','Rus tili',null,'','msg',zz.fid('lie')) || '|' || zz.send('U_RUS','d9b','uz-5-B','Rus tili',null,'','msg',zz.fid('ghost')) || '|' || zz.send('U_RUS','d9c','uz-5-B','Rus tili',null,'','msg',zz.fid('type')), '^ERR 22023[^|]*katta\|ERR 22023 Fayl yuklanmagan[^|]*\|ERR 22023 Fayl turi');
select zz.chk('D10 o''quvchi kunlik chegarasi 15 MB',
  zz.up('U_S2','k1','uz-5-B','Rus tili','IQ-0502','application/pdf',10000000) || '|' || zz.up('U_S2','k2','uz-5-B','Rus tili','IQ-0502','application/pdf',10000000), '^ok\|ERR 54000 Bugungi');
select zz.as('U_DIR', $q$select public.chat_settings_set('{"totalGb":1}')::text$q$) \g /dev/null
insert into public.chat_files (path, name, mime, size, "classKey", subject, "uploadedBy") values ('2026/x/x/x/katta.mp4','x','video/mp4',1073741824,'uz-5-B','Rus tili','boshqa');
select zz.chk('D11 jami joy to''lsa fayl olinmaydi, matn ishlayveradi',
  zz.up('U_RUS','full','uz-5-B','Rus tili',null,'image/png',100) || '|' || zz.send('U_RUS','d11','uz-5-B','Rus tili',null,'MATN'), '^ERR 54000 Chat uchun ajratilgan joy[^|]*\|ok$');
delete from public.chat_files where path = '2026/x/x/x/katta.mp4';
select zz.chk('D12 bucket yopiq', zz.q($q$select public::text from storage.buckets where id = 'chat'$q$), '^false$');

-- ===== E. Yashirish va shikoyat =====
select zz.chk('E01 o''quvchi o''qituvchi xabarini, sinfdosh birovnikini o''chira olmaydi',
  zz.as('U_S1', format('select public.chat_hide(%L)::text', zz.id('a5'))) || '|' || zz.as('U_S2', format('select public.chat_hide(%L)::text', zz.id('a4'))) || '|' || zz.as('U_MAT', format('select public.chat_hide(%L)::text', zz.id('a1'))), '^(ERR 42501[^|]*(\||$)){3}$');
select zz.chk('E02 o''quvchi shikoyat qiladi; begona xabarga — yo''q; ro''yxat faqat Direktorga',
  zz.as('U_S1', format('select public.chat_report(%L, %L)::text', zz.id('a5'), 'qo''pol')) || '|' || zz.as('U_S3', format('select public.chat_report(%L)::text', zz.id('a5'))) || '|' || zz.as('U_RUS', 'select public.chat_reports_list()::text') || '|' ||
  zz.as('U_DIR', $q$select string_agg((r->>'by') || ':' || (r->>'reason') || ':' || (r->>'body'), ',') from jsonb_array_elements(public.chat_reports_list()) r$q$), '^\|ERR 42501[^|]*\|ERR 42501[^|]*\|Bola Bir:qo''pol:JAVOB$');
select zz.chk('E03 Direktor yashiradi: o''quvchiga matn ham, fayl ham ko''rinmaydi, Direktorga ko''rinadi',
  zz.as('U_DIR', format('select public.chat_hide(%L)::text', zz.id('d3'))) || zz.list('U_S1','uz-5-B','Rus tili','IQ-0501') || ' ' || zz.list('U_DIR','uz-5-B','Rus tili','IQ-0501') || ' ' || zz.see('U_S1', zz.pt('img')) || zz.see('U_RUS', zz.pt('img')) || zz.see('U_DIR', zz.pt('img')),
  '^student/true:BIR-SAVOL\|JAVOB\|- admin/false:BIR-SAVOL\|JAVOB\|rasm 001$');
select zz.chk('E04 shikoyat ko''rib chiqildi', zz.as('U_DIR', $q$select public.chat_report_done((public.chat_reports_list()->0->>'id')::uuid)::text$q$) || zz.as('U_DIR', $q$select (public.chat_rooms()->>'reports')$q$), '^0$');

-- ===== F. Ota-ona rejimi, o'chirgich, sozlama =====
select zz.chk('F01 ota-ona hisobi — o''z farzandi, «ota-ona» belgisi bilan; boshqa bola — yo''q',
  zz.send('U_P1','f1','uz-5-B','Rus tili','IQ-0501','OTA') || '|' || zz.q($q$select "authorRole" from public.chat_messages where body = 'OTA'$q$) || '|' || zz.list('U_P1','uz-5-B','Rus tili','IQ-0502'), '^ok\|parent\|ERR 42501');
select zz.chk('F02 faqat o''qish rejimi', zz.as('U_DIR', $q$select public.chat_settings_set('{"parentMode":"read"}')->>'parentMode'$q$) || '|' || zz.send('U_P1','f2','uz-5-B','Rus tili','IQ-0501','x') || '|' || left(zz.list('U_P1','uz-5-B','Rus tili','IQ-0501'), 12), '^read\|ERR 42501 Ota-ona[^|]*\|parent/false$');
select zz.chk('F03 ota-ona yopiq rejimi: chat ham, fayl ham; o''quvchi hisobi ishlaydi',
  zz.as('U_DIR', $q$select public.chat_settings_set('{"parentMode":"off"}')->>'parentMode'$q$) || '|' || zz.list('U_P1','uz-5-B','Rus tili',null) || '|' || zz.see('U_P1', zz.pt('pdf')) || '|' || zz.as('U_P1', $q$select jsonb_array_length(public.chat_rooms()->'rooms')::text$q$) || '|' || left(zz.list('U_S1','uz-5-B','Rus tili',null), 7), '^off\|ERR 42501[^|]*\|0\|0\|student$');
select zz.chk('F04 sozlamani faqat Direktor; noto''g''ri qiymat', zz.as('U_RUS', $q$select public.chat_settings_set('{"totalGb":400}')::text$q$) || '|' || zz.as('U_DIR', $q$select public.chat_settings_set('{"videoMb":500}')::text$q$) || '|' || zz.as('U_DIR', $q$select public.chat_settings_set('{"parentMode":"hamma"}')::text$q$), '^ERR 42501[^|]*\|ERR 22023[^|]*\|ERR 22023');
select zz.chk('F05 chat o''chirilsa — hamma uchun yopiq, Direktor o''qiydi', zz.as('U_DIR', $q$select public.chat_settings_set('{"enabled":false}')->>'enabled'$q$) || '|' || zz.list('U_RUS','uz-5-B','Rus tili',null) || '|' || zz.send('U_S1','f5','uz-5-B','Rus tili','IQ-0501','x') || '|' || left(zz.list('U_DIR','uz-5-B','Rus tili',null), 5), '^false\|ERR 42501[^|]*\|ERR 42501[^|]*\|admin$');
select zz.as('U_DIR', $q$select public.chat_settings_set('{"enabled":true,"parentMode":"write"}')::text$q$) \g /dev/null

-- ===== U. Umumiy chat (egasi, 2026-12-25: «O'quvchilar ham yozsin»; ota-ona kabinetidan ham) =====
create or replace function zz.un(p_uid text, p_subj text) returns text language sql as $$   -- umumiy/maxsus o'qilmaganlar (5-B)
  select zz.as(p_uid, format('select (r->>''unreadClass'') || ''/'' || (r->>''unread'') from jsonb_array_elements(public.chat_rooms()->''rooms'') r where r->>''classKey'' = ''uz-5-B'' and r->>''subject'' = %L limit 1', p_subj)) $$;
select zz.chk('U01 sinfdoshi va o''qituvchi umumiy xabarni ko''radi (ismi bilan), Direktor ham; maxsus yozishma umumiy ro''yxatga chiqmaydi',
  zz.as('U_S2', $q$select string_agg((i->>'name') || '/' || (i->>'role') || '/' || (i->>'mine'), ',') from jsonb_array_elements(public.chat_list('uz-5-B','Rus tili')->'items') i where i->>'body' = 'BIR-UMUMIY'$q$)
  || '|' || (zz.list('U_RUS','uz-5-B','Rus tili',null) ~ 'BIR-UMUMIY')::text || '|' || (zz.list('U_DIR','uz-5-B','Rus tili',null) ~ '^admin/false:.*BIR-UMUMIY')::text || '|' || (zz.list('U_S2','uz-5-B','Rus tili',null) ~ 'SAVOL|JAVOB|OTA|rasm')::text,
  '^Bola Bir/student/false\|true\|true\|false$');
select zz.chk('U02 begona sinf, boshqa fan o''qituvchisi, kurator, kassir umumiy chatni ko''rmaydi', (select string_agg(left(zz.list(u,'uz-5-B','Rus tili',null), 9), '|') from unnest(array['U_S3','U_MAT','U_KUR','U_KAS',null]) u), '^(ERR 42501(\||$)){5}$');
select zz.chk('U03 uy vazifasi turida — umumiy chatda ham faqat o''qituvchi', zz.send('U_S1','u3','uz-5-B','Rus tili',null,'x','homework'), '^ERR 42501 Uy vazifasini');
select zz.chk('U04 ota-ona hisobi umumiy chatga ham yozadi (standart) — farzandi nomi va «ota-ona» belgisi bilan',
  zz.q('select "classWrite" from public.chat_settings') || '|' || left(zz.list('U_P1','uz-5-B','Rus tili',null), 11) || '|' || zz.send('U_P1','u4','uz-5-B','Rus tili',null,'OTA-UMUMIY') || '|' || zz.as('U_S2', $q$select (i->>'name') || '/' || (i->>'role') from jsonb_array_elements(public.chat_list('uz-5-B','Rus tili')->'items') i where i->>'body' = 'OTA-UMUMIY'$q$), '^family\|parent/true\|ok\|Bola Bir/parent$');
select zz.chk('U04b bir sinfda ikki farzand: xabar tanlangan farzand nomidan; tanlanmasa — ikkalasi; begona yoki boshqa sinfdagi bola nomidan — yo''q',
  zz.send('U_P2','u5b','uz-5-B','Rus tili',null,'P2-A','msg',null,'IQ-0502') || '|' || zz.send('U_P2','u5c','uz-5-B','Rus tili',null,'P2-B') || '|' || zz.send('U_P2','u5d','uz-5-B','Rus tili',null,'x','msg',null,'IQ-0601') || '|' || zz.send('U_P1','u5e','uz-5-B','Rus tili',null,'x','msg',null,'IQ-0502') || '|' ||
  zz.q($q$select string_agg("authorName", ';' order by seq) from public.chat_messages where body like 'P2-_'$q$), '^ok\|ok\|ERR 42501 Bu o''quvchi[^|]*\|ERR 42501 Bu o''quvchi[^|]*\|Bola Ikki;Bola Bir, Bola Ikki$');
select zz.chk('U05 «o''qituvchi va o''quvchilar» rejimi: ota-ona hisobi umumiyni faqat o''qiydi, maxsusga yozadi',
  zz.as('U_DIR', $q$select public.chat_settings_set('{"classWrite":"student"}')->>'classWrite'$q$) || '|' || left(zz.list('U_P1','uz-5-B','Rus tili',null), 12) || '|' || zz.send('U_P1','u5','uz-5-B','Rus tili',null,'x') || '|' || zz.up('U_P1','u4f','uz-5-B','Rus tili',null,'image/png',10) || '|' || zz.send('U_P1','u5f','uz-5-B','Rus tili','IQ-0501','OTA-2'), '^student\|parent/false\|ERR 42501 Umumiy chatni ota-ona[^|]*\|ERR 42501[^|]*\|ok$');
select zz.chk('U06 ota-ona rejimi «faqat o''qish» umumiy chatdan ustun',
  zz.as('U_DIR', $q$select public.chat_settings_set('{"parentMode":"read","classWrite":"family"}')->>'parentMode'$q$) || '|' || zz.send('U_P1','u6','uz-5-B','Rus tili',null,'x') || '|' || zz.send('U_S1','u6b','uz-5-B','Rus tili',null,'BIR-YANA'), '^read\|ERR 42501 Ota-ona[^|]*\|ok$');
select zz.chk('U07 «faqat o''qituvchi» rejimi: o''quvchi umumiyga yozmaydi (o''qiydi), maxsusga yozadi; o''qituvchi yozadi',
  zz.as('U_DIR', $q$select public.chat_settings_set('{"classWrite":"teacher","parentMode":"write"}')->>'classWrite'$q$) || '|' || zz.send('U_S1','u7','uz-5-B','Rus tili',null,'x') || '|' || zz.up('U_S1','u7f','uz-5-B','Rus tili',null,'image/png',10) || '|' || left(zz.list('U_S1','uz-5-B','Rus tili',null), 13)
  || '|' || zz.send('U_S1','u7b','uz-5-B','Rus tili','IQ-0501','BIR-MAXSUS') || '|' || zz.send('U_RUS','u7c','uz-5-B','Rus tili',null,'ELON') || '|' || zz.as('U_S1', $q$select public.chat_rooms()->>'classWrite'$q$), '^teacher\|ERR 42501 Umumiy chatga faqat[^|]*\|ERR 42501[^|]*\|student/false\|ok\|ok\|teacher$');
select zz.chk('U08 sozlama: faqat Direktor, faqat ma''lum qiymatlar', zz.as('U_RUS', $q$select public.chat_settings_set('{"classWrite":"student"}')::text$q$) || '|' || zz.as('U_DIR', $q$select public.chat_settings_set('{"classWrite":"hamma"}')::text$q$) || '|' || zz.as('U_DIR', $q$select public.chat_settings_set('{"classWrite":"family"}')->>'classWrite'$q$), '^ERR 42501[^|]*\|ERR 22023[^|]*\|family$');
select zz.list('U_RUS','uz-5-B','Rus tili',null), zz.list('U_RUS','uz-5-B','Rus tili','IQ-0501'), zz.list('U_RUS','uz-5-B','Rus tili','IQ-0502'), zz.list('U_S2','uz-5-B','Rus tili',null), zz.list('U_S2','uz-5-B','Rus tili','IQ-0502') \g /dev/null
select zz.chk('U09 o''qilmaganlar umumiy va maxsusda alohida; ikki marta sanalmaydi; ochgach 0',
  zz.un('U_RUS','Rus tili') || ' ' || zz.send('U_S1','u9','uz-5-B','Rus tili',null,'U9-A') || zz.send('U_S1','u9b','uz-5-B','Rus tili',null,'U9-B') || zz.send('U_S1','u9c','uz-5-B','Rus tili','IQ-0501','U9-C') || ' ' || zz.un('U_RUS','Rus tili') || ' ' || zz.un('U_S2','Rus tili') || ' ' || zz.un('U_S1','Rus tili')
  || ' ' || left(zz.list('U_RUS','uz-5-B','Rus tili',null), 12) || ' ' || zz.un('U_RUS','Rus tili'), '^0/0 okokok 2/1 2/0 0/0 teacher/true 0/1$');
select zz.chk('U10 o''quvchi umumiy chatga rasm yuboradi: sinf ochadi, begona sinf — yo''q; video — yo''q',
  zz.up('U_S1','ug','uz-5-B','Rus tili',null,'image/jpeg',1000) || '|' || zz.put('U_S1', zz.pt('ug'), 'image/jpeg', 900) || '|' || zz.send('U_S1','u10','uz-5-B','Rus tili',null,'','msg', zz.fid('ug')) || '|' || (select string_agg(zz.see(u, zz.pt('ug')), '' order by n) from unnest(array['U_S2','U_RUS','U_DIR','U_P1','U_S3','U_MAT',null]) with ordinality x(u, n))
  || '|' || zz.up('U_S1','uv','uz-5-B','Rus tili',null,'video/mp4',10), '^ok\|1\|ok\|1111000\|ERR 22023 Videoni');
select zz.chk('U11 shikoyat va yashirish umumiy chatda ham: sinfdoshi o''chira olmaydi, shikoyat qiladi; Direktor yashirgach sinfga ko''rinmaydi',
  zz.as('U_S2', format('select public.chat_hide(%L)::text', zz.id('u9'))) || '|' || zz.as('U_S2', format('select public.chat_report(%L, %L)::text', zz.id('u9'), 'haqorat')) || '|' || zz.as('U_S3', format('select public.chat_report(%L)::text', zz.id('u9'))) || '|' || zz.as('U_P2', format('select public.chat_report(%L)::text', zz.id('u9'))) || '|' ||
  zz.as('U_DIR', $q$select string_agg((r->>'by') || ':' || (r->>'author') || ':' || (r->>'body') || ':' || coalesce(r->>'studentId','umumiy'), ';' order by r->>'by') from jsonb_array_elements(public.chat_reports_list()) r$q$) || '|' ||
  zz.as('U_DIR', format('select public.chat_hide(%L)::text', zz.id('u9'))) || '|' || (zz.list('U_S2','uz-5-B','Rus tili',null) ~ 'U9-A')::text || '|' || (zz.list('U_DIR','uz-5-B','Rus tili',null) ~ 'U9-A')::text,
  '^ERR 42501[^|]*\|(<null>)?\|ERR 42501[^|]*\|(<null>)?\|Bola Bir, Bola Ikki \(ota-ona hisobi\):Bola Bir:U9-A:umumiy;Bola Ikki:Bola Bir:U9-A:umumiy\|(<null>)?\|false\|true$');
select zz.chk('U12 kunlik chegara umumiy va maxsus uchun birga', zz.as('U_DIR', $q$select public.chat_settings_set('{"familyDayMsgs":1}')->>'familyDayMsgs'$q$) || '|' || zz.send('U_S1','u12','uz-5-B','Rus tili',null,'x') || '|' || zz.as('U_DIR', $q$select public.chat_settings_set('{"familyDayMsgs":60}')->>'familyDayMsgs'$q$), '^1\|ERR 54000 Bugun juda[^|]*\|60$');

-- ===== K. Xodimning o'z farzandi (egasi, 2026-12-25: «O'qituvchi biriktirilsa ham kabinetda biriktirilmagan chiqyapti» — kabinet Direktor hisobida) =====
set local iqror.migrating = '1';
insert into public.users (id, name, email, role, status) values ('U_DK','Direktor Ota','dk@example.org','director','active'), ('U_TK','Ustoz Ona','tk@example.org','teacher','active')
  on conflict (id) do update set role = excluded.role, status = excluded.status, name = excluded.name;
update public.users set "assignedClasses" = '["uz-5-B"]', "assignedSubjects" = '["Tarix"]' where id = 'U_TK';
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus") values
  ('IQ-0503','IQ-0503','Bola Dir',5,'B','uz',''), ('IQ-0504','IQ-0504','Bola Ust',5,'B','uz',''), ('IQ-0703','IQ-0703','Bola Yetti',7,'A','ru','');
insert into public.child_claims (id, uid, "studentId", code, status) values ('k1','U_DK','IQ-0503','K','active'), ('k2','U_TK','IQ-0504','L','active'), ('k3','U_DK','IQ-0703','M','active');
set local iqror.migrating = '';
create or replace function zz.fr(p_uid text, p_fam boolean) returns text language sql as $$   -- xonalar: kim/sinf/fan/farzand
  select zz.as(p_uid, format('select coalesce(string_agg(concat_ws(''/'', r->>''as'', r->>''classKey'', r->>''subject'', r->>''studentId''), '','' order by r->>''as'', r->>''subject''), ''yoq'') from jsonb_array_elements(public.chat_rooms(p_family => %L)->''rooms'') r', p_fam)) $$;
create or replace function zz.fs(p_uid text, p_key text, p_ck text, p_subj text, p_sid text, p_body text, p_as text default null, p_files uuid[] default null, p_kind text default 'msg') returns text language sql as $$
  select zz.as(p_uid, format('select case when (public.chat_send(%L, %L, %L, %L, %L, %L, null, %L::uuid[], %L, true))->>''id'' is not null then ''ok'' end', zz.id(p_key), p_ck, p_subj, p_sid, p_body, p_kind, p_files, p_as)) $$;
create or replace function zz.fl(p_uid text, p_ck text, p_subj text, p_sid text, p_fam boolean default true) returns text language sql as $$   -- kim/yozadi: matn(m = meniki)
  select zz.as(p_uid, format('select (r->>''as'') || ''/'' || (r->>''canWrite'') || '':'' || coalesce((select string_agg(coalesce(i->>''body'', ''-'') || case when (i->>''mine'')::boolean then ''(m)'' else '''' end, ''|'' order by (i->>''seq'')::int) from jsonb_array_elements(r->''items'') i where i->>''body'' like ''K-%%'' or i->>''body'' is null), '''') from public.chat_list(%L, %L, %L, null, 100, %L) r', p_ck, p_subj, p_sid, p_fam)) $$;
select zz.chk('K01 Direktor: panelda — yozishmasi bor xonalar (admin), kabinetda — o''z farzandining fanlari (ota-ona), xabar hali yo''q bo''lsa ham',
  (zz.fr('U_DK',false) ~ '^admin/')::text || '|' || (zz.fr('U_DK',false) ~ 'parent|IQ-0503|Tarix')::text || '|' || zz.fr('U_DK',true),
  '^true\|false\|parent/uz-5-B/Adabiyot/IQ-0503,parent/uz-5-B/Matematika/IQ-0503,parent/uz-5-B/Rus tili/IQ-0503,parent/uz-5-B/Tarix/IQ-0503$');
select zz.chk('K02 Direktor kabinetdan ikkala bo''limga farzandi nomidan yozadi va «ota-ona» belgisi bilan chiqadi; o''qituvchi va (umumiyni) sinfdosh ko''radi',
  zz.fs('U_DK','k2a','uz-5-B','Tarix',null,'K-UMUM','IQ-0503') || '|' || zz.fs('U_DK','k2b','uz-5-B','Tarix','IQ-0503','K-MAXSUS') || '|' || zz.q($q$select string_agg("authorName" || '/' || "authorRole", ',' order by seq) from public.chat_messages where body like 'K-%'$q$)
  || '|' || zz.fl('U_DK','uz-5-B','Tarix',null) || '|' || zz.fl('U_DK','uz-5-B','Tarix','IQ-0503') || '|' || zz.fl('U_TK','uz-5-B','Tarix','IQ-0503',false) || '|' || zz.fl('U_S1','uz-5-B','Tarix',null) || '|' || zz.fl('U_S1','uz-5-B','Tarix','IQ-0503'),
  '^ok\|ok\|Bola Dir/parent,Bola Dir/parent\|parent/true:K-UMUM\(m\)\|parent/true:K-MAXSUS\(m\)\|teacher/true:K-MAXSUS\|student/true:K-UMUM\|ERR 42501');
select zz.chk('K03 bu yo''l Direktorga birovning chatini ochmaydi: begona bola, boshqa sinf, begona bola nomi, uy vazifasi — yo''q; panelda ham yozmaydi',
  zz.fs('U_DK','k3a','uz-5-B','Rus tili','IQ-0501','x') || '|' || zz.fs('U_DK','k3b','uz-6-A','Adabiyot',null,'x') || '|' || zz.fs('U_DK','k3c','uz-5-B','Rus tili',null,'x','IQ-0501') || '|' || zz.fs('U_DK','k3d','uz-5-B','Rus tili',null,'x','IQ-0503',null,'homework')
  || '|' || zz.fl('U_DK','uz-5-B','Rus tili','IQ-0501') || '|' || zz.fl('U_DK','uz-6-A','Adabiyot',null) || '|' || zz.send('U_DK','k3e','uz-5-B','Tarix','IQ-0503','x') || '|' || zz.send('U_DK','k3f','uz-5-B','Tarix',null,'x'),
  '^(ERR 42501[^|]*\|){6}ERR 42501 Direktor chatni faqat o''qiydi\|ERR 42501 Direktor chatni faqat o''qiydi$');
select zz.chk('K04 farzandi bog''lanmagan Direktor va o''qituvchi kabinet yo''li bilan hech narsa o''qimaydi va yozmaydi',
  zz.fr('U_DIR',true) || '|' || zz.fl('U_DIR','uz-5-B','Tarix',null) || '|' || zz.fs('U_DIR','k4','uz-5-B','Tarix',null,'x') || '|' || zz.fr('U_MAT',true) || '|' || zz.fl('U_MAT','uz-5-B','Matematika',null) || '|' || zz.fs('U_MAT','k4b','uz-5-B','Matematika',null,'x'),
  '^yoq\|ERR 42501[^|]*\|ERR 42501[^|]*\|yoq\|ERR 42501[^|]*\|ERR 42501');
select zz.chk('K05 o''qituvchi-ota-ona o''z fani va sinfida: kabinetda ota-ona, panelda o''qituvchi; ikkala tomonda «meniki» aralashmaydi',
  zz.fr('U_TK',true) || '|' || zz.fs('U_TK','k5a','uz-5-B','Tarix','IQ-0504','K-ONA') || '|' || zz.send('U_TK','k5b','uz-5-B','Tarix','IQ-0504','K-USTOZ') || '|' || zz.fl('U_TK','uz-5-B','Tarix','IQ-0504') || '|' || zz.fl('U_TK','uz-5-B','Tarix','IQ-0504',false)
  || '|' || zz.q($q$select string_agg("authorName" || '/' || "authorRole", ',' order by seq) from public.chat_messages where body in ('K-ONA','K-USTOZ')$q$) || '|' || zz.fl('U_TK','uz-5-B','Tarix','IQ-0503'),
  '^parent/uz-5-B/Adabiyot/IQ-0504,parent/uz-5-B/Matematika/IQ-0504,parent/uz-5-B/Rus tili/IQ-0504,parent/uz-5-B/Tarix/IQ-0504\|ok\|ok\|parent/true:K-ONA\(m\)\|K-USTOZ\|teacher/true:K-ONA\|K-USTOZ\(m\)\|Bola Ust/parent,Ustoz Ona/teacher\|ERR 42501');
create or replace function zz.fu(p_uid text, p_key text, p_sid text) returns text language plpgsql as $$
declare r text;
begin
  r := zz.as(p_uid, format('select public.chat_upload(%L, %L, %L, %L, %L, %L, true)::text', 'uz-5-B', 'Tarix', p_sid, 'daftar.x', 'image/jpeg', 1000));
  if r like 'ERR%' then return r; end if;
  insert into zz.f values (p_key, (r::jsonb ->> 'id')::uuid, r::jsonb ->> 'path'); return 'ok';
end $$;
select zz.chk('K06 Direktor kabinetdan rasm yuboradi (o''z farzandi yozishmasiga); begona bolaga joy berilmaydi; panel yo''li bilan ham yo''q',
  zz.fu('U_DK','kf','IQ-0503') || '|' || zz.put('U_DK', zz.pt('kf'), 'image/jpeg', 900) || '|' || zz.fs('U_DK','k6','uz-5-B','Tarix','IQ-0503','K-RASM',null, zz.fid('kf')) || '|' || (select string_agg(zz.see(u, zz.pt('kf')), '' order by n) from unnest(array['U_DK','U_TK','U_S1','U_P1','U_MAT']) with ordinality x(u, n))
  || '|' || zz.fu('U_DK','kf2','IQ-0501') || '|' || zz.up('U_DK','kf3','uz-5-B','Tarix','IQ-0503','image/jpeg',10), '^ok\|1\|ok\|11000\|ERR 42501[^|]*\|ERR 42501 Direktor');
select zz.chk('K07 ota-ona rejimi Direktorning kabinetiga ham amal qiladi (faqat o''qish, yopiq); chat o''chirilsa — yopiq',
  zz.as('U_DIR', $q$select public.chat_settings_set('{"parentMode":"read"}')->>'parentMode'$q$) || '|' || left(zz.fl('U_DK','uz-5-B','Tarix','IQ-0503'), 13) || '|' || zz.fs('U_DK','k7','uz-5-B','Tarix','IQ-0503','x') || '|' ||
  zz.as('U_DIR', $q$select public.chat_settings_set('{"parentMode":"off"}')->>'parentMode'$q$) || '|' || zz.fr('U_DK',true) || '|' || zz.fl('U_DK','uz-5-B','Tarix','IQ-0503') || '|' ||
  zz.as('U_DIR', $q$select public.chat_settings_set('{"parentMode":"write","enabled":false}')->>'enabled'$q$) || '|' || zz.fr('U_DK',true) || '|' || zz.fl('U_DK','uz-5-B','Tarix','IQ-0503') || '|' || zz.as('U_DIR', $q$select public.chat_settings_set('{"enabled":true}')->>'enabled'$q$),
  '^read\|parent/false:\|ERR 42501 Ota-ona[^|]*\|off\|yoq\|ERR 42501[^|]*\|false\|yoq\|ERR 42501[^|]*\|true$');
select zz.chk('K08 kabinetda o''z xabarini o''chiradi, birovnikini — yo''q; shikoyat farzand nomidan',
  zz.as('U_DK', format('select public.chat_hide(%L, true)::text', zz.id('k5a'))) || '|' || zz.as('U_DK', format('select public.chat_hide(%L, true)::text', zz.id('u7c'))) || '|' || zz.as('U_DK', format('select public.chat_hide(%L, true)::text', zz.id('k2a')))
  || '|' || zz.q(format('select "deletedByRole" from public.chat_messages where id = %L', zz.id('k2a'))) || '|' || zz.as('U_DK', format('select public.chat_report(%L, %L, true)::text', zz.id('u7c'), 'sinov')) || '|' || zz.as('U_DK', format('select public.chat_report(%L, %L)::text', zz.id('u7c'), 'sinov'))
  || '|' || zz.q(format('select "byName" from public.chat_reports where "messageId" = %L', zz.id('u7c'))), '^ERR 42501[^|]*\|ERR 42501[^|]*\|(<null>)?\|parent\|(<null>)?\|ERR 42501[^|]*\|Bola Dir \(ota-ona hisobi\)$');
select zz.chk('K09 xona chiqmasa sababi ko''rinadi: farzandlar va sinfi (o''qituvchisi yo''q 7-A ham); panel javobida bu yo''q',
  zz.as('U_DK', $q$select string_agg((k->>'studentId') || '=' || (k->>'classKey'), ',') from jsonb_array_elements(public.chat_rooms(true)->'kids') k$q$) || '|' || zz.as('U_DK', $q$select (public.chat_rooms() ? 'kids')::text$q$), '^IQ-0503=uz-5-B,IQ-0703=ru-7-A\|false$');
select zz.chk('K10 o''qituvchi-ota-onaning kunlik xabar chegarasi ikki tomonda alohida',
  zz.as('U_DIR', $q$select public.chat_settings_set('{"familyDayMsgs":2}')->>'familyDayMsgs'$q$) || '|' || zz.send('U_TK','k10a','uz-5-B','Tarix',null,'x') || '|' || zz.fs('U_TK','k10b','uz-5-B','Rus tili','IQ-0504','x') || '|' || zz.fs('U_TK','k10c','uz-5-B','Rus tili','IQ-0504','x')
  || '|' || zz.send('U_TK','k10d','uz-5-B','Tarix',null,'x') || '|' || zz.as('U_DIR', $q$select public.chat_settings_set('{"familyDayMsgs":60}')->>'familyDayMsgs'$q$), '^2\|ok\|ok\|ERR 54000[^|]*\|ok\|60$');
select zz.chk('K11 har funksiyaning bitta nusxasi (eskisi qolsa PostgREST chalkashadi); parametrsiz (eski sahifa) chaqiruv ham ishlaydi; anon — yopiq',
  zz.q($q$select string_agg(p.proname || cnt, ',' order by p.proname) from (select proname, count(*) from pg_proc where proname in ('chat_acc','chat_acc_write','chat_rooms','chat_list','chat_send','chat_upload','chat_hide','chat_report') group by 1) p(proname, cnt)$q$)
  || '|' || zz.as('U_P1', $q$select (jsonb_array_length(public.chat_rooms()->'rooms') > 0)::text$q$) || '|' || zz.as(null, 'select public.chat_rooms(true)::text'), '^chat_acc1,chat_acc_write1,chat_hide1,chat_list1,chat_report1,chat_rooms1,chat_send1,chat_upload1\|true\|ERR 42501 permission');

delete from storage.objects where name = zz.pt('kf'); delete from public.chat_files where path = zz.pt('kf');   -- H bo'limi fayllarni sanaydi

-- ===== G. Sinf almashsa =====
update public.students set "classLetter" = 'A', grade = 6 where id = 'IQ-0502';
select zz.chk('G01 boshqa sinfga o''tgan o''quvchi eski sinf chatini ko''rmaydi, yangisini ko''radi; o''qituvchi eski yozishmani o''qiydi, yozmaydi',
  zz.list('U_S2','uz-5-B','Rus tili',null) || '|' || zz.list('U_S2','uz-5-B','Rus tili','IQ-0502') || '|' || zz.list('U_S2','uz-6-A','Adabiyot',null) || '|' || zz.list('U_RUS','uz-5-B','Rus tili','IQ-0502'), '^ERR 42501[^|]*\|ERR 42501[^|]*\|student/true:OLTI-A\|teacher/false:IKKI-SAVOL$');

-- ===== H. 30-iyun tozalashi =====
create or replace function zz.sys(p_q text) returns text language plpgsql as $$   -- service_role (PostgREST'dagidek)
declare r text;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true); return coalesce(r, '<null>');
end $$;
create or replace function app.tashkent_now() returns timestamp language sql stable as $$ select coalesce(nullif(current_setting('zz.now', true), '')::timestamp, now() at time zone 'Asia/Tashkent') $$;
create temp table snap as select (select count(*) from public.homework) h, (select count(*) from public.homework_marks) hm, (select count(*) from public.students) s, (select count(*) from public.users) u, (select count(*) from public.child_claims) c, (select count(*) from public.chat_settings) st, (select count(*) from public.chat_off) o;
-- yuqoridagi xabarlar haqiqiy soatda yozilgan: sinov yilida (1-iyul 2027) qaysi kuni yurgizilsa ham 30-iyundan OLDINGI bo'lsin
update public.chat_messages set "createdAt" = least("createdAt", '2027-06-01 10:00+05');
update public.chat_reads set "readAt" = least("readAt", '2027-06-01 10:00+05');
select set_config('zz.now', '2027-06-30 23:59:59', true) \g /dev/null
select zz.chk('H01 chegara: 30-iyun 23:59 da — hali o''tgan yilniki; 1-iyul 00:00 da — shu yilniki',
  zz.q($q$select to_char(app.chat_cutoff() at time zone 'Asia/Tashkent', 'YYYY-MM-DD HH24:MI')$q$) || '|' || set_config('zz.now', '2027-07-01 00:00:00', true) || '|' || zz.q($q$select to_char(app.chat_cutoff() at time zone 'Asia/Tashkent', 'YYYY-MM-DD HH24:MI')$q$), '^2026-07-01 00:00\|.*\|2027-07-01 00:00$');
select set_config('zz.now', '2027-06-30 23:59:59', true) \g /dev/null
select zz.chk('H02 30-iyun tugamaguncha hech narsa o''chmaydi (yangi yuklangan, yuborilmagan fayl ham)',
  zz.sys('select jsonb_array_length(public.chat_purge_paths()->''paths'')::text') || '|' || zz.sys($q$select r->>'messages' || '/' || (r->>'files') from public.chat_purge_commit() r$q$), '^0\|0/0$');
-- keyingi o'quv yili xabari (1-iyul 00:00:05) va shu paytdagi chegaradagi xabar
update public.chat_messages set "createdAt" = '2027-06-30 23:59:59+05' where body = 'OTA';
insert into public.chat_messages (id, "classKey", subject, body, "authorUid", "authorRole", "createdAt") values (zz.id('yangi'), 'uz-5-B', 'Rus tili', 'YANGI-YIL', 'U_RUS', 'teacher', '2027-07-01 00:00:05+05');
insert into storage.objects (bucket_id, name) values ('medical', 'notes/x/y.pdf'), ('chat', 'yetim.pdf');
update storage.objects set created_at = now() - interval '2 days' where name in ('yetim.pdf', 'notes/x/y.pdf');
-- server 30-iyunda o'chiq bo'lgan, avgustda yoqilgan
select set_config('zz.now', '2027-08-12 10:00:00', true) \g /dev/null
select zz.chk('H03 kech yoqilgan server: muddati o''tgan fayllar va yetim fayl ro''yxatda, boshqa bucket — yo''q',
  zz.sys($q$select (p @> to_jsonb(array['yetim.pdf'])) || '/' || (p::text like '%notes/%') || '/' || (jsonb_array_length(p) >= 3) from (select public.chat_purge_paths()->'paths' p) x$q$), '^true/false/true$');
select zz.chk('H04 fayl hali o''chmagan bo''lsa uning xabari ham qoladi (keyingi safar qayta)',
  zz.sys($q$select (r->>'left') from public.chat_purge_commit() r$q$) || '|' || zz.q($q$select count(*)::text from public.chat_messages m where exists (select 1 from public.chat_files f where f."messageId" = m.id)$q$), '^3\|3$');
delete from storage.objects o where o.bucket_id = 'chat' and (select public.chat_purge_paths()->'paths') ? o.name;   -- Storage API ishi
select zz.chk('H05 keyin hammasi o''chadi, 1-iyuldan keyingi xabar qoladi', zz.sys($q$select (r->>'left') from public.chat_purge_commit() r$q$) || '|' || zz.q($q$select string_agg(body, ',') from public.chat_messages$q$)
  || '|' || zz.q($q$select count(*)::text from public.chat_files where "messageId" is not null$q$) || '|' || zz.q($q$select count(*)::text from public.chat_reports$q$), '^0\|YANGI-YIL\|0\|0$');
select zz.chk('H06 boshqa ma''lumotga tegilmadi (uy vazifasi, belgilar, o''quvchi, hisob, bog''lanish, sozlama, medical fayl)',
  (select (snap.h = (select count(*) from public.homework) and hm = (select count(*) from public.homework_marks) and s = (select count(*) from public.students) and u = (select count(*) from public.users)
     and c = (select count(*) from public.child_claims) and st = (select count(*) from public.chat_settings) and o = (select count(*) from public.chat_off) and hm = 1)::text from snap)
  || '|' || zz.q($q$select count(*)::text from storage.objects where bucket_id = 'medical'$q$), '^true\|1$');
select zz.chk('H07 qayta ishga tushirish — hech narsa; jurnal bor', zz.sys($q$select (r->>'messages') || '/' || (r->>'files') from public.chat_purge_commit() r$q$) || '|' || zz.q($q$select (sum(messages) > 5 and sum(files) >= 2)::text from public.chat_purges$q$), '^0/0\|true$');
select zz.chk('H08 yuborilmay qolgan fayl 24 soatdan, yashirilgan xabar fayli 30 kundan keyin ro''yxatga tushadi',
  zz.q($q$with a as (insert into public.chat_messages (id,"classKey",subject,"authorUid","authorRole","createdAt","deletedAt") values (zz.id('y1'),'uz-5-B','Rus tili','U_RUS','teacher','2027-08-01', now() - interval '31 days'), (zz.id('y2'),'uz-5-B','Rus tili','U_RUS','teacher','2027-08-01', now() - interval '3 days') returning 1) select count(*)::text from a$q$) || '|' ||
  zz.q($q$with a as (insert into public.chat_files ("messageId",path,name,mime,size,"classKey",subject,"uploadedBy","createdAt") values (zz.id('y1'),'p1','a','image/png',1,'c','s','u',now()),(zz.id('y2'),'p2','a','image/png',1,'c','s','u',now()),(null,'p3','a','image/png',1,'c','s','u',now()-interval '25 hours'),(null,'p4','a','image/png',1,'c','s','u',now()-interval '2 hours') returning 1) select count(*)::text from a$q$) || '|' ||
  zz.q($q$select string_agg(path, ',' order by path) from app.chat_due_files() where path like 'p_'$q$), '^2\|4\|p1,p3$');

-- ===== I. Tezlik: jsonb / jadval funksiyali RPC'larda JIT o'chiq (aks holda har chaqiruvga 0,3–0,7 s protsessor) =====
select zz.chk('I01 chat RPC''lari JIT''siz', zz.q($q$select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname in ('chat_rooms','chat_threads','chat_list','chat_send','chat_admin','chat_reports_list') and 'jit=off' = any(p.proconfig)$q$), '^chat_admin,chat_list,chat_reports_list,chat_rooms,chat_send,chat_threads$');

select 'XATO  ' || name || E'\n      olindi: ' || got || E'\n      kutildi: ' || pat from zz.res where not ok order by n;
select 'test-chat: ' || count(*) filter (where ok) || ' / ' || count(*) from zz.res;
\set kutilgan 88
do $$ begin if exists (select 1 from zz.res where not ok) then raise exception 'test-chat: XATO bor'; end if; end $$;
select count(*) = :kutilgan as soni from zz.res \gset
\if :soni
\else
  \echo 'test-chat: sinovlar soni kutilganidan boshqa'
\endif
rollback;
