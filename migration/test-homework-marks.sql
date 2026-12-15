-- =====================================================================
-- test-homework-marks.sql — homework-marks.sql sinovi (egasi qarori 2026-11-30: baho qo'yilmaydi — faqat uy vazifasi bajarilishi):
--   homework_marks (bajardi / bajarmadi) — kim yozadi va ko'radi (Direktor, O'IBDO', shu sinf o'qituvchisi; kurator / sinf rahbari va
--   ota-ona — faqat ko'radi, ota-ona faqat o'z farzandini; yangi va mavjud belgi, REST'dagi to'g'ridan-to'g'ri UPDATE ham), qo'riqchi (kalit
--   — server qo'yadi, sinf uy vazifasidan, o'quvchi shu sinfda, holat, o'zgarmas kalitlar), uy vazifasi o'chirilsa belgilari ham; homework —
--   o'qituvchi faqat o'z sinfiga yozadi va faqat o'zi qo'shganini tahrirlaydi / o'chiradi (O'IBDO' / Direktor — istalganini), "createdBy".
--   A9-F5 (audit 2026-12-15): FAN qoidasi — o'qituvchi faqat O'Z FANIGA vazifa qo'shadi (fanini boshqasiga o'zgartira olmaydi); belgini shu
--   sinfning shu FAN o'qituvchisi yoki vazifa muallifi qo'yadi / o'zgartiradi / o'chiradi (boshqa fan o'qituvchisi — yo'q).
--   Har chaqiruv haqiqiy rol bilan (anon yoki authenticated + JWT sub) — RLS va GRANT haqiqiy.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-homework-marks.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.homework) then
    raise exception 'test-homework-marks.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
set local iqror.migrating = '1';
insert into public.users (id, email, role, status) values
  ('U_DIR','d@example.org','director','active'), ('U_ZAV','z@example.org','zavuch','active'),
  ('U_T5','t5@example.org','teacher','active'), ('U_T7','t7@example.org','teacher','active'),
  ('U_K5','k5@example.org','kurator','active'), ('U_H5','h5@example.org','teacher','active'),
  ('U_KAS','kas@example.org','kassir','active'), ('U_REC','rec@example.org','reception','active'),
  ('U_PA','pa@example.org','parent','active'), ('U_PB','pb@example.org','parent','active'),
  ('U_F5','f5@example.org','teacher','active')
on conflict (id) do update set role = excluded.role, status = excluded.status;
update public.users set "assignedClasses" = '["uz-5-A"]', "assignedSubjects" = '["Matematika"]' where id = 'U_T5';
update public.users set "assignedClasses" = '["uz-5-A"]', "assignedSubjects" = '["Fizika"]' where id = 'U_F5';     -- 5-A Fizika o'qituvchisi
update public.users set "assignedClasses" = '["uz-7-B"]', "assignedSubjects" = '["Matematika"]' where id = 'U_T7';
update public.users set "assignedClasses" = '["uz-5-A"]' where id = 'U_K5';        -- kurator
update public.users set "homeroomClasses" = '["uz-5-A"]' where id = 'U_H5';        -- sinf rahbari (fan o'qituvchisi emas)
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus") values
  ('IQ-0501','IQ-0501','Sinov Besh A',5,'A','uz',''), ('IQ-0502','IQ-0502','Sinov Besh A Ikki',5,'A','uz',''),
  ('IQ-0503','IQ-0503','Sinov Besh A Uch',5,'A','uz',''),
  ('IQ-0701','IQ-0701','Sinov Yetti B',7,'B','uz','')
on conflict (id) do nothing;
insert into public.child_claims (id, uid, "studentId", code, status) values
  ('cc_pa','U_PA','IQ-0501','X','active'), ('cc_pb','U_PB','IQ-0701','Y','active') on conflict (id) do nothing;
insert into public.homework (id, "classKey", subject, text, "dueDate") values
  ('hw5','uz-5-A','Matematika','Sinov: 12-mashq','2026-12-02'), ('hw7','uz-7-B','Matematika','Sinov: 3-mashq','2026-12-02'),
  ('hw5b','uz-5-A','Fizika','Sinov: 4-mashq','2026-12-03');
-- eski vazifa: fan qoidasidan oldin Matematika o'qituvchisi (U_T5) Fizika vazifasini qo'shgan (muallif — u)
insert into public.homework (id, "classKey", subject, text, "dueDate", "createdBy") values ('hwL','uz-5-A','Fizika','Sinov: eski vazifa','2026-12-04','U_T5');
set local iqror.migrating = '';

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
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;
-- admin.html yozuvi bilan bir xil: setDoc(doc('homework_marks', hw__sid), {...}, {merge:true}) = upsert
create or replace function zz.mk(p_hw text, p_sid text, p_status text, p_ck text default null) returns text language sql as $$
  select format($f$with x as (insert into public.homework_marks (id, "homeworkId", "studentId", "classKey", status) values (%L, %L, %L, %L, %L)
     on conflict (id) do update set status = excluded.status returning 1) select count(*)::text from x$f$,
    p_hw || '__' || p_sid, p_hw, p_sid, coalesce(p_ck, 'uz-5-A'), p_status)
$$;

-- ===== homework: kim qo'shadi =====
select zz.chk('H01 o''qituvchi o''z sinfiga uy vazifasi qo''shadi; "createdBy" — o''zi (yuborgani e''tiborsiz)',
  zz.as('U_T5', $q$with x as (insert into public.homework (id, "classKey", subject, text, "createdBy") values ('hwT5','uz-5-A','Matematika','Sinov','U_DIR') returning 1) select count(*)::text from x$q$)
  || '|' || zz.q($q$select "createdBy" from public.homework where id = 'hwT5'$q$), '^1\|U_T5$');
select zz.chk('H02 o''qituvchi boshqa sinfga qo''sha olmaydi',
  zz.as('U_T5', $q$with x as (insert into public.homework (id, "classKey", subject, text) values ('hwT5b','uz-7-B','Matematika','Sinov') returning 1) select count(*)::text from x$q$),
  '^ERR 42501');
select zz.chk('H03 O''IBDO'' va Direktor istalgan sinfga qo''shadi',
  zz.as('U_ZAV', $q$with x as (insert into public.homework (id, "classKey", subject, text) values ('hwZ','uz-7-B','Fizika','Sinov') returning 1) select count(*)::text from x$q$)
  || '|' || zz.as('U_DIR', $q$with x as (insert into public.homework (id, "classKey", subject, text) values ('hwD','uz-5-A','Fizika','Sinov') returning 1) select count(*)::text from x$q$),
  '^1\|1$');
select zz.chk('H04 kassir, qabulxona, kurator, ota-ona qo''sha olmaydi',
  zz.as('U_KAS', $q$insert into public.homework (id, "classKey", subject, text) values ('x1','uz-5-A','a','b') returning 1$q$) || '|' ||
  zz.as('U_REC', $q$insert into public.homework (id, "classKey", subject, text) values ('x2','uz-5-A','a','b') returning 1$q$) || '|' ||
  zz.as('U_K5',  $q$insert into public.homework (id, "classKey", subject, text) values ('x3','uz-5-A','a','b') returning 1$q$) || '|' ||
  zz.as('U_PA',  $q$insert into public.homework (id, "classKey", subject, text) values ('x4','uz-5-A','a','b') returning 1$q$),
  '^ERR 42501.*\|ERR 42501.*\|ERR 42501.*\|ERR 42501');
select zz.chk('H05 o''qituvchi boshqa sinf vazifasini o''chira / o''zgartira olmaydi; o''zi qo''shganini o''zgartiradi; "createdBy" o''zgarmaydi',
  zz.as('U_T5', $q$with x as (delete from public.homework where id = 'hw7' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_T5', $q$with x as (update public.homework set text = 'o''zgardi' where id = 'hw7' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_T5', $q$with x as (update public.homework set text = 'Sinov: 12–13-mashq', "createdBy" = 'U_ZAV' where id = 'hwT5' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.q($q$select text || '/' || coalesce("createdBy", '-') from public.homework where id = 'hwT5'$q$),
  '^0\|0\|1\|Sinov: 12–13-mashq/U_T5$');
select zz.chk('H06 o''qituvchi o''z sinfidagi BOSHQA xodim qo''shgan vazifani o''zgartira / o''chira olmaydi; O''IBDO'' — ha',
  zz.as('U_T5', $q$with x as (update public.homework set text = 'o''zgardi' where id = 'hwD' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_T5', $q$with x as (delete from public.homework where id = 'hwD' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_ZAV', $q$with x as (update public.homework set text = 'Sinov: tuzatildi' where id = 'hwD' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.q($q$select text || '/' || coalesce("createdBy", '-') from public.homework where id = 'hwD'$q$),
  '^0\|0\|1\|Sinov: tuzatildi/U_DIR$');

-- ===== homework_marks: yozish va qo'riqchi =====
select zz.chk('M01 o''qituvchi o''z sinfi vazifasiga belgi qo''yadi: kalit, sinf, kim — server qo''yadi',
  zz.as('U_T5', zz.mk('hw5', 'IQ-0501', 'done'))
  || '|' || zz.q($q$select id || '/' || "classKey" || '/' || status || '/' || "markedBy" from public.homework_marks where "homeworkId" = 'hw5'$q$),
  '^1\|hw5__IQ-0501/uz-5-A/done/U_T5$');
select zz.chk('M02 yuborilgan sinf kaliti e''tiborsiz — doim uy vazifasining sinfi',
  zz.as('U_T5', zz.mk('hw5', 'IQ-0502', 'not_done', 'uz-7-B'))
  || '|' || zz.q($q$select "classKey" from public.homework_marks where id = 'hw5__IQ-0502'$q$), '^1\|uz-5-A$');
select zz.chk('M03 o''qituvchi boshqa sinf vazifasiga belgi qo''ya olmaydi (sinf kaliti yuborilsa ham)',
  zz.as('U_T5', zz.mk('hw7', 'IQ-0701', 'done', 'uz-5-A')) || '|' || zz.as('U_T7', zz.mk('hw5', 'IQ-0501', 'not_done')),
  '^ERR 42501.*\|ERR 42501');
select zz.chk('M04 o''quvchi shu sinfda bo''lishi shart',
  zz.as('U_T5', zz.mk('hw5', 'IQ-0701', 'done')) || '|' || zz.as('U_DIR', zz.mk('hw5', 'IQ-9999', 'done')),
  '^ERR 22023 O''quvchi bu uy vazifasi sinfida emas\|ERR 22023 O''quvchi bu uy vazifasi sinfida emas$');
select zz.chk('M05 holat faqat done / not_done; uy vazifasi bo''lishi shart',
  zz.as('U_T5', zz.mk('hw5', 'IQ-0501', 'partial')) || '|' || zz.as('U_T5', zz.mk('hwX', 'IQ-0501', 'done')),
  '^ERR 23514.*\|ERR 23503 Uy vazifasi topilmadi');
select zz.chk('M06 holatni o''zgartirish (bajardi -> bajarmadi) — o''qituvchi; vaqt yangilanadi',
  zz.as('U_T5', $q$with x as (update public.homework_marks set status = 'not_done', "markedAt" = '2000-01-01' where id = 'hw5__IQ-0501' returning 1) select count(*)::text from x$q$)
  || '|' || zz.q($q$select status || '/' || ("markedAt" > now() - interval '1 hour')::text from public.homework_marks where id = 'hw5__IQ-0501'$q$),
  '^1\|not_done/true$');
select zz.chk('M07 o''quvchi yoki vazifani o''zgartirib bo''lmaydi',
  zz.as('U_DIR', $q$update public.homework_marks set "studentId" = 'IQ-0502' where id = 'hw5__IQ-0501' returning 1$q$),
  '^ERR 22023 Uy vazifasi yoki o''quvchini o''zgartirib bo''lmaydi');
select zz.chk('M08 kurator, sinf rahbari, ota-ona, kassir belgi qo''ya olmaydi (mavjudini o''zgartira ham)',
  zz.as('U_K5', zz.mk('hw5', 'IQ-0501', 'done')) || '|' || zz.as('U_H5', zz.mk('hw5', 'IQ-0501', 'done')) || '|' ||
  zz.as('U_PA', zz.mk('hw5', 'IQ-0501', 'done')) || '|' || zz.as('U_KAS', zz.mk('hw5', 'IQ-0501', 'done')),
  '^ERR 42501.*\|ERR 42501.*\|ERR 42501.*\|ERR 42501');
select zz.chk('M08b ular YANGI belgi ham qo''ya olmaydi (o''qiy oladigan qator bo''lsa ham: kurator — o''z sinfi, ota-ona — o''z farzandi)',
  zz.as('U_K5', zz.mk('hw5', 'IQ-0503', 'done')) || '|' || zz.as('U_H5', zz.mk('hw5', 'IQ-0503', 'done')) || '|' ||
  zz.as('U_PA', $q$insert into public.homework_marks (id, "homeworkId", "studentId", status) values ('x', 'hw5b', 'IQ-0501', 'done')$q$) || '|' ||
  zz.as('U_KAS', zz.mk('hw5', 'IQ-0503', 'done')) || '|' || zz.q($q$select count(*)::text from public.homework_marks where "studentId" = 'IQ-0503' or "homeworkId" = 'hw5b'$q$),
  '^ERR 42501.*\|ERR 42501.*\|ERR 42501.*\|ERR 42501.*\|0$');
select zz.chk('M09 O''IBDO'' istalgan sinfga belgi qo''yadi',
  zz.as('U_ZAV', zz.mk('hw7', 'IQ-0701', 'done', 'uz-7-B')), '^1$');
select zz.chk('M10 kalitni server qo''yadi: boshqa kalit bilan yuborilgan belgi — o''sha bitta qatorni yangilaydi (ikkinchi nusxa yo''q)',
  zz.as('U_T5', $q$with x as (insert into public.homework_marks (id, "homeworkId", "studentId", status) values ('boshqa', 'hw5', 'IQ-0502', 'done')
     on conflict (id) do update set status = excluded.status returning id) select string_agg(id, ',') from x$q$) || '|' ||
  zz.q($q$select count(*)::text || '/' || min(status) from public.homework_marks where "homeworkId" = 'hw5' and "studentId" = 'IQ-0502'$q$),
  '^hw5__IQ-0502\|1/done$');
-- REST orqali to'g'ridan-to'g'ri PATCH (UPDATE) — sahifa doim upsert qiladi (u yerda INSERT siyosati ham tekshiriladi), lekin UPDATE siyosati
--   alohida ham yopiq bo'lishi kerak
select zz.chk('M11 kurator, sinf rahbari, ota-ona to''g''ridan-to''g''ri UPDATE bilan belgini o''zgartira olmaydi',
  zz.as('U_K5', $q$with x as (update public.homework_marks set status = 'not_done' where id = 'hw5__IQ-0501' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_H5', $q$with x as (update public.homework_marks set status = 'not_done' where id = 'hw5__IQ-0501' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_PA', $q$with x as (update public.homework_marks set status = 'done' where id = 'hw5__IQ-0501' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.q($q$select status from public.homework_marks where id = 'hw5__IQ-0501'$q$),
  '^0\|0\|0\|not_done$');

-- ===== ko'rish =====
select zz.chk('S01 ota-ona faqat o''z farzandining belgisini ko''radi',
  zz.as('U_PA', $q$select string_agg(id, ',' order by id) from public.homework_marks$q$) || '|' ||
  zz.as('U_PB', $q$select string_agg(id, ',' order by id) from public.homework_marks$q$),
  '^hw5__IQ-0501\|hw7__IQ-0701$');
select zz.chk('S02 kurator va sinf rahbari — o''z sinfi; boshqa sinf o''qituvchisi va kassir — yo''q; Direktor / O''IBDO'' — hammasi',
  zz.as('U_K5', $q$select count(*)::text from public.homework_marks$q$) || '|' || zz.as('U_H5', $q$select count(*)::text from public.homework_marks$q$) || '|' ||
  zz.as('U_T7', $q$select count(*)::text from public.homework_marks where "classKey" = 'uz-5-A'$q$) || '|' || zz.as('U_KAS', $q$select count(*)::text from public.homework_marks$q$) || '|' ||
  zz.as('U_DIR', $q$select count(*)::text from public.homework_marks$q$) || '|' || zz.as('U_ZAV', $q$select count(*)::text from public.homework_marks$q$),
  '^2\|2\|0\|0\|3\|3$');
select zz.chk('S03 tizimga kirmagan (anon) — ko''ra olmaydi',
  zz.as(null, $q$select count(*)::text from public.homework_marks$q$), '^ERR 42501');

-- ===== o'chirish =====
select zz.chk('D01 ota-ona va boshqa sinf o''qituvchisi o''chira olmaydi; o''z sinfi o''qituvchisi — ha',
  zz.as('U_PA', $q$with x as (delete from public.homework_marks where id = 'hw5__IQ-0501' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_T7', $q$with x as (delete from public.homework_marks where id = 'hw5__IQ-0501' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_T5', $q$with x as (delete from public.homework_marks where id = 'hw5__IQ-0501' returning 1) select count(*)::text from x$q$),
  '^(0|ERR 42501.*)\|0\|1$');
select zz.chk('D02 o''qituvchi muallifsiz (eski) vazifani o''chira olmaydi; Direktor o''chirsa — belgilari ham (cascade)',
  zz.q($q$select count(*)::text from public.homework_marks where "homeworkId" = 'hw5'$q$) || '|' ||
  zz.as('U_T5', $q$with x as (delete from public.homework where id = 'hw5' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_DIR', $q$with x as (delete from public.homework where id = 'hw5' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.q($q$select count(*)::text from public.homework_marks where "homeworkId" = 'hw5'$q$), '^1\|0\|1\|0$');
select zz.chk('D03 o''qituvchi o''zi qo''shgan vazifani o''chiradi',
  zz.as('U_T5', $q$with x as (delete from public.homework where id = 'hwT5' returning 1) select count(*)::text from x$q$), '^1$');
select zz.chk('D04 O''IBDO'' boshqa xodim qo''shgan vazifani o''chiradi',
  zz.as('U_ZAV', $q$with x as (delete from public.homework where id = 'hwD' returning 1) select count(*)::text from x$q$), '^1$');

-- ===== A9-F5 (audit 2026-12-15): FAN qoidasi (baholar / monitoring / fan izohidagi A3-02 bilan bir xil — app.teacher_has_subject) =====
select zz.chk('F01 o''qituvchi faqat O''Z FANIGA vazifa qo''shadi: Matematika o''qituvchisi Fizika vazifasini qo''sha olmaydi; o''z fani — ha; Fizika o''qituvchisi — Fizika',
  zz.as('U_T5', $q$insert into public.homework (id, "classKey", subject, text) values ('hwX5','uz-5-A','Fizika','Sinov') returning 1$q$) || '|' ||
  zz.as('U_T5', $q$with x as (insert into public.homework (id, "classKey", subject, text) values ('hwM5','uz-5-A','Matematika','Sinov: 7-mashq') returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_F5', $q$with x as (insert into public.homework (id, "classKey", subject, text) values ('hwF5','uz-5-A','Fizika','Sinov: 2-mashq') returning 1) select count(*)::text from x$q$),
  '^ERR 42501.*\|1\|1$');
select zz.chk('F02 o''qituvchi o''z vazifasining fanini o''ziga biriktirilmagan fanga o''zgartira olmaydi; matnini — o''zgartiradi',
  zz.as('U_T5', $q$update public.homework set subject = 'Fizika' where id = 'hwM5' returning 1$q$) || '|' ||
  zz.as('U_T5', $q$with x as (update public.homework set text = 'Sinov: 7–8-mashq' where id = 'hwM5' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.q($q$select subject || '/' || text from public.homework where id = 'hwM5'$q$),
  '^ERR 42501.*\|1\|Matematika/Sinov: 7–8-mashq$');
select zz.chk('F03 shu sinfning BOSHQA fan o''qituvchisi belgi qo''ya olmaydi (Matematika -> Fizika vazifasi, Fizika -> Matematika vazifasi)',
  zz.as('U_T5', zz.mk('hw5b', 'IQ-0501', 'done')) || '|' || zz.as('U_F5', zz.mk('hwM5', 'IQ-0501', 'done')),
  '^ERR 42501.*\|ERR 42501');
select zz.chk('F04 shu FAN o''qituvchisi belgi qo''yadi (muallifsiz / boshqa xodim qo''shgan vazifaga ham); Direktor — ham',
  zz.as('U_F5', zz.mk('hw5b', 'IQ-0501', 'not_done')) || '|' || zz.as('U_T5', zz.mk('hwM5', 'IQ-0502', 'done')) || '|' ||
  zz.as('U_DIR', zz.mk('hw5b', 'IQ-0502', 'done')),
  '^1\|1\|1$');
select zz.chk('F05 boshqa fan o''qituvchisi mavjud belgini o''zgartira / o''chira olmaydi (to''g''ridan-to''g''ri UPDATE / DELETE ham)',
  zz.as('U_T5', $q$with x as (update public.homework_marks set status = 'done' where id = 'hw5b__IQ-0501' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.as('U_T5', $q$with x as (delete from public.homework_marks where id = 'hw5b__IQ-0501' returning 1) select count(*)::text from x$q$) || '|' ||
  zz.q($q$select status from public.homework_marks where id = 'hw5b__IQ-0501'$q$),
  '^0\|0\|not_done$');
select zz.chk('F06 vazifa muallifi o''z (eski, fani unga biriktirilmagan) vazifasiga belgi qo''yadi; shu fan o''qituvchisi ham',
  zz.as('U_T5', zz.mk('hwL', 'IQ-0501', 'done')) || '|' || zz.as('U_F5', zz.mk('hwL', 'IQ-0502', 'not_done')), '^1\|1$');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
