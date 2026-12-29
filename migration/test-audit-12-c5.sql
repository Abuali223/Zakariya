-- =====================================================================
-- test-audit-12-c5.sql — audit 2026-12-17 (R7, xavfsizlik 2-raund; C5 klasteri) sinovi:
--   (K) R7-1 farzand bog'lanishi BOLA bo'yicha ham: bolada boshqa hisobning faol bog'lanishi bo'lsa — yangi bog'lanish Direktor
--       tasdig'iga (kod ko'radigan xodimning ikkinchi, shaxsiy hisobi ham); birinchi ota-ona — darhol; ikkinchi ota-ona — Direktor
--       tasdig'idan keyin; Direktor — darhol; blokdan chiqarish ota-onaning bog'lanishini qayta tasdiqsiz qaytaradi; bloklangan hisob
--       bog'lanishi «boshqa hisob» emas (payer-code-mask.sql claim_child);
--   (U) R7-2 self-insert'da sinf / fan / farzand maydonlari bo'sh (reports-roles.sql users_ins); Direktor ko'targanda (yangi tahrirlash
--       oynasi — homeroomClasses aniq) begona sinf rahbarligi o'tmaydi; ota-ona / o'quvchi / rolsiz qatorlar tozalanadi, xodim va
--       bloklangan hisob — tegilmaydi (app.users_nonstaff_class_cleanup);
--   (S) R7-3 o'quvchi o'chirilsa bog'lanish 'revoked' (kutilayotgani — o'chiriladi; admission-crm.sql archive_deleted_row); ID qayta
--       berilmaydi (id-guards.sql guard_student_key_reuse); eski bog'lanish kod bilan tekshiriladi — yangi bolaga o'tmaydi, eski
--       (kodsiz / almashtirilgan kodli) bog'lanish ishlayveradi (claim_row); tiklashda bog'lanish qaytadi (restore_deleted_student);
--       users qatori o'chsa — 'revoked' (users_delete_claims); to'qnash ID; har deploydagi himoya to'ri (app.child_claims_orphan_cleanup);
--   (T) R7-4 o'qituvchiga baho — faqat farzandi bog'langan hisob, o'z farzandi nomidan (audit-3.sql tr_ins / tr_upd); kim baholagani —
--       faqat o'zi va Direktor (teacher-ratings.sql tr_sel); yig'ma reyting (teachers_public) — avvalgidek;
--   (F) R7-6 public bucket — faqat panel shaklidagi rasm (jpg/png/webp/gif) va video yo'li, faol kontent (SVG / HTML) yo'q (audit-4.sql).
--   Har chaqiruv haqiqiy rol bilan (authenticated + JWT sub) — RLS va GRANT haqiqiy; server RPC'lari (user_block / user_unblock) va
--   tuzatish funksiyalari — tizim nomidan. Yangi funksiya bo'lmasa (eski kod) — xato matn bo'lib qaytadi, sinov to'xtamaydi (FAIL).
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin, migration/ papkasidan:
--     bash migration/chain.sh --no-lock-timeout | psql -d fx_sinov -q && (cd migration && psql -d fx_sinov -X -f test-audit-12-c5.sql)
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi. Ism / telefonlar to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
-- yozilishi kerak bo'lgan tekshiruvlar soni (ZZ dan tashqari): yangi tekshiruv qo'shilsa — oshiriladi
\set kutilgan 30
begin;
do $g$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-audit-12-c5.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;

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
-- Tizim (baza egasi, JWT'siz) nomidan; xato — 'ERR <sqlstate> …' matni.
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text;
begin begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end; return coalesce(r, '<null>'); end $$;
create or replace function zz.cnt(p_uid text, p_rel text) returns text language sql as $$
  select zz.as(p_uid, format('select count(*)::text from %s', p_rel)) $$;
create or replace function zz.j(p text) returns jsonb language plpgsql immutable as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
-- Yozuv / RPC natijasi shu jadvalga (o'z so'rovida), tekshiruv — KEYINGI so'rovda.
create temp table zz_t (k text primary key, v text) on commit drop;
create or replace function pg_temp.v(p_k text) returns text language sql as $$ select coalesce((select v from zz_t where k = p_k), '<yoq>') $$;
-- Supabase standart huquqlari (sinov o'rinbosarida yo'q): storage sxemasi va storage.objects — authenticated'ga (siyosatlar haqiqiy).
grant usage on schema storage to authenticated;
grant select, insert on storage.objects to authenticated;

-- ---------- Urug' (triggerlarsiz; to'qima) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, verified, "extraRoles", "homeroomClasses", "assignedClasses", "assignedSubjects", phone, "blockedRole") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active',true,'[]','[]','[]','[]','998000000001',null),
  ('U_ZAV','z@example.org','Sinov Oibdo','zavuch','active',true,'[]','[]','[]','[]',null,null),
  ('U_REC','r@example.org','Sinov Qabulxona','reception','active',true,'[]','[]','[]','[]',null,null),
  ('U_HR','h@example.org','Sinov Kadrlar','hr','active',true,'[]','[]','[]','[]',null,null),
  ('U_NUR','n@example.org','Sinov Hamshira','nurse','active',true,'[]','[]','[]','[]',null,null),
  ('U_TCH','t@example.org','Sinov Oqituvchi','teacher','active',true,'[]','["uz-5-A"]','["uz-5-A"]','["Matematika"]',null,null),
  ('U_ACC','a@example.org','Sinov Buxgalter','accountant','active',true,'[]','[]','[]','[]',null,null),
  ('U_PAR','p@example.org','Sinov Ota A','parent','active',true,'[]','[]','[]','[]','998000000011',null),
  ('U_PAR2','p2@example.org','Sinov Ota B','parent','active',true,'[]','[]','[]','[]','998000000012',null),
  ('U_PAR0','p0@example.org','Sinov Ota Farzandsiz','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_PAR4','p4@example.org','Sinov Ota Ketgan','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_PA3','pa3@example.org','Sinov Ota Uch','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_MA3','ma3@example.org','Sinov Ona Uch','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_PA5','pa5@example.org','Sinov Ota Besh','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_LEG','lg@example.org','Sinov Ota Eski','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_OLDPAR','op@example.org','Sinov Eski Ota','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_OP2','op2@example.org','Sinov Eski Ona','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_OLDP79','op79@example.org','Sinov Eski Ota Yetti','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_R78','r78@example.org','Sinov Ota Tiklash','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_R78L','r78l@example.org','Sinov Ona Tiklash','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_D1','d1@example.org','Sinov Ota Dub Bir','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_D2','d2@example.org','Sinov Ota Dub Ikki','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_ORPH','or@example.org','Sinov Ota Yetim','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_ORPHP','orp@example.org','Sinov Ota Yetim Kutadi','parent','active',true,'[]','[]','[]','[]',null,null),
  ('U_PEND','pe@example.org','Sinov Kutilmoqda','staff','pending',false,'[]','[]','[]','[]',null,null),
  -- (U) eski (tuzatishdan oldingi) qatorlar: o'zi yozib qo'ygan sinflar
  ('U_OLD','old@example.org','Sinov Eski Hisob','parent','active',false,'[]','["uz-7-B"]','[]','["Fizika"]',null,null),
  ('U_LP','lp@example.org','Sinov Eski Ota Sinf','parent','active',true,'[]','["uz-5-A"]','[]','[]',null,null),
  ('U_LS','ls@example.org','Sinov Eski Oquvchi Sinf','student','active',true,'[]','[]','["uz-5-A"]','[]',null,null),
  ('U_LN','ln@example.org','Sinov Eski Rolsiz',null,'active',false,'[]','[]','[]','["Fizika"]',null,null),
  ('U_LST','lst@example.org','Sinov Eski Xodim Kutadi','staff','pending',false,'[]','["uz-7-B"]','[]','[]',null,null),
  ('U_LT','lt@example.org','Sinov Haqiqiy Rahbar','teacher','active',true,'[]','["uz-7-B"]','["uz-7-B"]','[]',null,null),
  ('U_LSX','lsx@example.org','Sinov Rolsiz Xodim Qoshimcha Oqituvchi','staff','active',true,'["teacher"]','["uz-7-B"]','["uz-7-B"]','[]',null,null),
  ('U_LB','lb@example.org','Sinov Bloklangan Oqituvchi',null,'blocked',true,'[]','["uz-5-A"]','["uz-5-A"]','[]',null,'teacher'),
  ('U_BLK','bk@example.org','Sinov Bloklangan Ota',null,'blocked',true,'[]','[]','[]','[]',null,'parent');
insert into public.classes (id, grade, lang, letter) values ('uz-5-A',5,'uz','A'), ('uz-7-B',7,'uz','B') on conflict (id) do nothing;
drop index if exists public.students_studentid_uq;   -- eski bazada uchragan takror ID holatini o'xshatish uchun
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "stopFrom", "order") values
  ('s1','IQ-S01','Sinov Bola Bir',5,'A','uz','',null,1), ('s2','IQ-S02','Sinov Bola Ikki',7,'B','uz','',null,2),
  ('s3','IQ-S03','Sinov Bola Uch',5,'A','uz','',null,3), ('s4','IQ-S04','Sinov Bola Ketgan',7,'B','uz','chiqdi','2026-09-01',4),
  ('s5','IQ-S05','Sinov Bola Besh',5,'A','uz','',null,5), ('s6','IQ-S06','Sinov Bola Eski',5,'A','uz','',null,6),
  ('s77','IQ-S77','Sinov Bola Ochiriladi',5,'A','uz','',null,77), ('s78','IQ-S78','Sinov Bola Tiklanadi',5,'A','uz','',null,78),
  ('s79','IQ-S79','Sinov Bola Eski Ochirilgan',5,'A','uz','',null,79),
  ('sd1','IQ-DUP','Sinov Bola Dub Bir',5,'A','uz','',null,90), ('sd2','IQ-DUP','Sinov Bola Dub Ikki',7,'B','uz','',null,91),
  ('s9','','Sinov Bola IDsiz',5,'A','uz','',null,99);
insert into public.student_codes (id, code) values ('s1','A1A1A1A1A1A1'), ('s2','B2B2B2B2B2B2'), ('s3','C3C3C3C3C3C3'), ('s4','D4D4D4D4D4D4'),
  ('s5','E5E5E5E5E5E5'), ('s6','F6F6F6F6F6F6'), ('s77','AAAA1111BBBB'), ('s78','CCCC2222DDDD'), ('s79','BBBB3333CCCC'), ('sd1','DD11DD11DD11'), ('sd2','DD22DD22DD22'),
  ('s9','9A9A9A9A9A9A');
update public.users set phone = v.p, email = v.p || '@phone.example.org' from (values ('U_PA3', '998000000013'), ('U_PA5', '998000000015')) v(id, p) where users.id = v.id;   -- telefoni kartadagi raqamga teng hisob (SMS bilan tasdiqlangan) — kod bilan darhol ulanadi
insert into public.student_private (id, "parentPhone") values ('s3', '+998000000013'), ('s5', '+998000000015');
insert into public.student_private (id, pinfl, "fatherName", "parentPhone", address) values
  ('s1','ZZPINFL1','Sinov Ota A','+998000000011','ZZADDR1'), ('s2','ZZPINFL2','Sinov Ota B','+998000000012','ZZADDR2'),
  ('s77','ZZPINFL77','Sinov Eski Ota','+998000000077','ZZADDR77'), ('s78','ZZPINFL78','Sinov Ota Tiklash','+998000000078','ZZADDR78');
insert into public.student_health (id, "studentId", allergies) values ('s1','IQ-S01','ZZALLERGY1'), ('s2','IQ-S02','ZZALLERGY2');
insert into public.nurse_visits (id, "studentId", complaint, action, temperature) values ('nv2','IQ-S02','ZZCOMPLAINT2','rest',38.1);
insert into public.sick_notes (id, "studentId", "fromDay", "toDay", status) values ('sn2','IQ-S02','2026-11-10','2026-11-11','pending');
insert into public.attendance (id, "studentId", "classKey", month, days) values ('IQ-S02__2026-11','IQ-S02','uz-7-B','2026-11','{"03":"absent"}');
insert into public.grades (id, "studentId", "classKey", year, subjects) values ('IQ-S02__2026-2027','IQ-S02','uz-7-B','2026-2027','{}');
insert into public.child_claims (id, uid, "studentId", code, status, "approvedBy") values
  ('U_PAR__IQ-S01','U_PAR','IQ-S01','A1A1A1A1A1A1','active',null), ('U_PAR2__IQ-S02','U_PAR2','IQ-S02','B2B2B2B2B2B2','active',null),
  ('U_PAR4__IQ-S04','U_PAR4','IQ-S04','D4D4D4D4D4D4','active',null), ('U_BLK__IQ-S05','U_BLK','IQ-S05','E5E5E5E5E5E5','active',null),
  ('U_LEG__IQ-S06','U_LEG','IQ-S06','','active',null),                                         -- eski (security-2b childIds ko'chirmasi) — kodsiz
  ('U_OLDPAR__IQ-S77','U_OLDPAR','IQ-S77','AAAA1111BBBB','active',null), ('U_OP2__IQ-S77','U_OP2','IQ-S77','AAAA1111BBBB','pending',null),
  ('U_OLDP79__IQ-S79','U_OLDP79','IQ-S79','BBBB3333CCCC','active',null),
  ('U_R78__IQ-S78','U_R78','IQ-S78','CCCC2222DDDD','active',null), ('U_R78L__IQ-S78','U_R78L','IQ-S78','','active',null),
  ('U_ACC__IQ-S78','U_ACC','IQ-S78','CCCC2222DDDD','active','U_DIR'),                               -- eski: buxgalter hisobidagi bog'lanish
  ('U_D1__IQ-DUP','U_D1','IQ-DUP','DD11DD11DD11','active',null), ('U_D2__IQ-DUP','U_D2','IQ-DUP','DD22DD22DD22','active',null);
insert into public.teachers (id, "teacherId", name, rating, votes) values ('t1','IQT-S01','Sinov Ustoz',5.0,1);
insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", "studentId", stars, comment) values ('U_PAR2__t1','t1','U_PAR2','parent','IQ-S02',5,'ZZCOMMENT');
set local session_replication_role = origin;

-- ===================== (K) R7-1: bog'lanish bola bo'yicha ham =====================
insert into zz_t select 'k01', zz.as('U_REC', $q$select (r->>'ok') || '|' || (r->>'pending') || '|' || coalesce(r->>'reason', '-') from (select public.claim_child('IQ-S02', 'B2B2B2B2B2B2') r) x$q$);
insert into zz_t select 'k02ins', zz.as('U_REC_HOME', $q$insert into public.users (id, email, name, role, verified) values ('U_REC_HOME','rec.home@example.org','Sinov Qabulxona Uy','parent',false) returning role$q$);
insert into zz_t select 'k02', zz.as('U_REC_HOME', $q$select (r->>'ok') || '|' || (r->>'pending') || '|' || coalesce(r->>'reason', '-') from (select public.claim_child('IQ-S02', 'B2B2B2B2B2B2') r) x$q$);
select zz.chk('K01 qabulxona o''z hisobi bilan — avvalgidek Direktor tasdig''i (pending, sabab: xodim)', pg_temp.v('k01'), '^false\|true\|(staff|-)$');
select zz.chk('K02 kod ko''radigan xodimning SHAXSIY (o''zi ro''yxatdan o''tkazgan ota-ona) hisobi: bola boshqa ota-onaga bog''langan -> pending (linked); sog''liq, hamshira, ma''lumotnoma, davomat, baho — yopiq',
  pg_temp.v('k02ins') || ' ' || pg_temp.v('k02') || ' ' || coalesce((select status from public.child_claims where uid = 'U_REC_HOME'), '-')
  || ' ' || zz.cnt('U_REC_HOME', 'public.student_health') || zz.cnt('U_REC_HOME', 'public.my_nurse_visits') || zz.cnt('U_REC_HOME', 'public.my_sick_notes')
  || zz.cnt('U_REC_HOME', 'public.attendance') || zz.cnt('U_REC_HOME', 'public.grades'),
  '^parent false\|true\|linked pending 00000$');
-- Ikki ota-onali oila
insert into zz_t select 'k03a', zz.as('U_PA3', $q$select (r->>'ok') from (select public.claim_child('IQ-S03', 'C3C3C3C3C3C3') r) x$q$);
insert into zz_t select 'k03b', zz.as('U_MA3', $q$select (r->>'ok') || '|' || coalesce(r->>'reason', '-') from (select public.claim_child('IQ-S03', 'c3c3c3c3c3c3') r) x$q$);
insert into zz_t select 'k03c', zz.cnt('U_MA3', 'public.students');
insert into zz_t select 'k03d', zz.as('U_DIR', $q$select public.child_claim_decide('U_MA3__IQ-S03', true) ->> 'status'$q$);
select zz.chk('K03 ikki ota-onali oila: birinchi ota-ona (bog''lanmagan bola) — darhol faol; ikkinchisi — kutadi (linked), bolani ko''rmaydi; Direktor tasdiqlagach ikkalasi ham ko''radi',
  pg_temp.v('k03a') || ' ' || pg_temp.v('k03b') || ' ' || pg_temp.v('k03c') || ' ' || pg_temp.v('k03d')
  || ' ' || (select string_agg(id || ':' || status, ',' order by id) from public.child_claims where "studentId" = 'IQ-S03')
  || ' ' || zz.cnt('U_PA3', 'public.students') || zz.cnt('U_MA3', 'public.students'),
  '^true false\|linked 0 active U_MA3__IQ-S03:active,U_PA3__IQ-S03:active 11$');
insert into zz_t select 'k04', zz.as('U_DIR', $q$select (r->>'ok') from (select public.claim_child('IQ-S02', 'B2B2B2B2B2B2') r) x$q$);
insert into zz_t select 'k05', zz.as('U_PAR2', $q$select (r->>'ok') from (select public.claim_child('IQ-S02', 'B2B2B2B2B2B2') r) x$q$);
select zz.chk('K04 Direktor — darhol (bog''langan bola ham); K05 ota-onaning o''z faol bog''lanishiga qayta urinish — ok',
  pg_temp.v('k04') || ' ' || (select status from public.child_claims where id = 'U_DIR__IQ-S02') || ' ' || pg_temp.v('k05'), '^true active true$');
-- Blokdan chiqarish: bolada boshqa ota-ona bo'lsa ham ota-onaning bog'lanishi qayta tasdiqsiz qaytadi (bu yangi so'rov emas).
insert into zz_t select 'k06b', zz.q($q$select public.user_block('U_PA3', 'U_DIR') ->> 'claims'$q$);
insert into zz_t select 'k06u', zz.q($q$select public.user_unblock('U_PA3', 'U_DIR') ->> 'claims'$q$);
do $rs$ begin perform set_config('app.uid', '', true); perform set_config('iqror.user_block', '', true); end $rs$;   -- user_block / user_unblock qo'ygan qiymatlar
select zz.chk('K06 blokdan chiqarish: ota-onaning bog''lanishi qaytadi (ikkinchi ota-ona bor — qayta tasdiq so''ralmaydi)',
  pg_temp.v('k06b') || '/' || pg_temp.v('k06u') || ' ' || (select status from public.child_claims where id = 'U_PA3__IQ-S03'), '^1/1 active$');
insert into zz_t select 'k07', zz.as('U_PA5', $q$select (r->>'ok') || '|' || coalesce(r->>'reason', '-') from (select public.claim_child('IQ-S05', 'E5E5E5E5E5E5') r) x$q$);
select zz.chk('K07 bloklangan hisobning (eski) bog''lanishi «boshqa hisob» hisoblanmaydi — ota-ona darhol faol',
  pg_temp.v('k07') || ' ' || (select status from public.child_claims where id = 'U_PA5__IQ-S05'), '^true\|- active$');

-- ===================== (U) R7-2: self-insert'da sinf / fan / farzand maydonlari bo'sh =====================
insert into zz_t select 'u01', zz.as('U_NEW1', $q$insert into public.users (id, email, name, role, verified, "homeroomClasses") values ('U_NEW1','n1@example.org','Sinov Yangi','parent',false,'["uz-7-B"]') returning id$q$);
insert into zz_t select 'u02', zz.as('U_NEW2', $q$insert into public.users (id, email, name, role, verified, "assignedClasses") values ('U_NEW2','n2@example.org','Sinov Yangi','parent',false,'["uz-7-B"]') returning id$q$)
  || ' | ' || zz.as('U_NEW3', $q$insert into public.users (id, email, name, role, verified, "assignedSubjects") values ('U_NEW3','n3@example.org','Sinov Yangi','student',false,'["Fizika"]') returning id$q$)
  || ' | ' || zz.as('U_NEW4', $q$insert into public.users (id, email, name, role, verified, "childIds") values ('U_NEW4','n4@example.org','Sinov Yangi','parent',false,'["IQ-S02"]') returning id$q$)
  || ' | ' || zz.as('U_NEW5', $q$insert into public.users (id, email, name, role, verified, "childId") values ('U_NEW5','n5@example.org','Sinov Yangi','parent',false,'IQ-S02') returning id$q$)
  || ' | ' || zz.as('U_NEW6', $q$insert into public.users (id, email, name, role, verified, "homeroomClasses") values ('U_NEW6','n6@example.org','Sinov Yangi','parent',false,'["uz-7-B"]') on conflict (id) do update set "homeroomClasses" = excluded."homeroomClasses" returning id$q$);
insert into zz_t select 'u03', zz.as('U_NEW7', $q$insert into public.users (id, email, name, role, verified, "createdAt") values ('U_NEW7','n7@example.org','Sinov Ota','parent',false,now()) returning id$q$)
  || ' | ' || zz.as('U_NEW8', $q$insert into public.users (id, email, name, role, verified) values ('U_NEW8','n8@example.org','Sinov Oquvchi','student',false) on conflict (id) do update set email = excluded.email, name = excluded.name, role = excluded.role, verified = excluded.verified returning id$q$);
select zz.chk('U01 self-insert homeroomClasses bilan — rad (42501)', pg_temp.v('u01'), '^ERR 42501 ');
select zz.chk('U02 self-insert assignedClasses / assignedSubjects / childIds / childId bilan, shim upsert''i (homeroomClasses) bilan ham — har biri rad; hech bir qator yozilmadi',
  pg_temp.v('u02') || ' | ' || (select count(*)::text from public.users where id in ('U_NEW1','U_NEW2','U_NEW3','U_NEW4','U_NEW5','U_NEW6')),
  '^ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| 0$');
select zz.chk('U03 oddiy self-insert (index.html askRole) va shim upsert''i — ishlaydi', pg_temp.v('u03'), '^U_NEW7 \| U_NEW8$');
-- Direktor eski (tuzatishdan oldin sinf yozib qo'yilgan) hisobni ko'taradi — yangi tahrirlash oynasi homeroomClasses'ni ANIQ yozadi ([]).
insert into zz_t select 'u04', zz.as('U_DIR', $q$insert into public.users (id, role, verified, status, "assignedClasses", "assignedSubjects", "homeroomClasses")
  values ('U_OLD','teacher',true,'active','["uz-5-A"]','["Matematika"]','[]')
  on conflict (id) do update set role = excluded.role, verified = excluded.verified, status = excluded.status, "assignedClasses" = excluded."assignedClasses",
     "assignedSubjects" = excluded."assignedSubjects", "homeroomClasses" = excluded."homeroomClasses" returning role || ' ' || "homeroomClasses"::text$q$);
select zz.chk('U04 ko''tarilgan hisob begona sinf (7-B) rahbari emas: ma''lumotnoma va hamshira yozuvlari ochilmaydi',
  pg_temp.v('u04') || ' ' || zz.as('U_OLD', $q$select app.is_homeroom_for('uz-7-B')::text$q$) || ' ' || zz.cnt('U_OLD', 'public.my_sick_notes') || zz.cnt('U_OLD', 'public.my_nurse_visits'),
  '^teacher \[\] false 00$');
insert into zz_t select 'u05a', zz.q($q$select app.users_nonstaff_class_cleanup()::text$q$);
insert into zz_t select 'u05b', zz.q($q$select app.users_nonstaff_class_cleanup()::text$q$);
select zz.chk('U05 tozalash: ota-ona / o''quvchi / rolsiz / kutilayotgan xodim qatoridagi sinflar tozalanadi (4); haqiqiy rahbar, bloklangan o''qituvchi va qo''shimcha rolli rolsiz xodim — tegilmaydi; qayta — 0',
  pg_temp.v('u05a') || '/' || pg_temp.v('u05b') || ' ' || (select string_agg(id || '=' || "homeroomClasses"::text || "assignedClasses"::text || "assignedSubjects"::text, ',' order by id)
     from public.users where id in ('U_LP','U_LS','U_LN','U_LST','U_LSX','U_LT','U_LB')),
  '^4/0 U_LB=\["uz-5-A"\]\["uz-5-A"\]\[\],U_LN=\[\]\[\]\[\],U_LP=\[\]\[\]\[\],U_LS=\[\]\[\]\[\],U_LST=\[\]\[\]\[\],U_LSX=\["uz-7-B"\]\["uz-7-B"\]\[\],U_LT=\["uz-7-B"\]\["uz-7-B"\]\[\]$');

-- ===================== (S) R7-3: o'chirilgan o'quvchi / foydalanuvchi bog'lanishi =====================
insert into zz_t select 's01', zz.as('U_DIR', $q$with d as (delete from public.students where id = 's77' returning 1) select count(*)::text from d$q$);
select zz.chk('S01 Direktor o''quvchini o''chiradi: faol bog''lanish — revoked (o''chirish vaqti bilan), kutilayotgan so''rov — o''chirildi',
  pg_temp.v('s01') || ' ' || coalesce((select status from public.child_claims where id = 'U_OLDPAR__IQ-S77'), '-')
  || ' ' || (select count(*)::text from public.child_claims where id = 'U_OP2__IQ-S77')
  || ' ' || ((select "updatedAt" from public.child_claims where id = 'U_OLDPAR__IQ-S77')
             = (select "deletedAt" from public.deleted_records where tbl = 'students' and "rowId" = 's77'))::text,
  '^1 revoked 0 true$');
insert into zz_t select 's02', zz.as('U_REC', $q$insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('s88','IQ-S77','Sinov Boshqa Oila Bolasi',7,'B','uz') returning id$q$)
  || ' | ' || zz.as('U_REC', $q$insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('s77','IQ-S7X','Sinov Boshqa Oila Bolasi',7,'B','uz') returning id$q$)
  || ' | ' || zz.as('U_DIR', $q$update public.students set "studentId" = 'IQ-S77' where id = 's9' returning id$q$)
  || ' | ' || zz.as('U_REC', $q$insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('s99','IQ-S99','Sinov Yangi Bola',7,'B','uz') returning id$q$);
select zz.chk('S02 o''chirilgan o''quvchi ID''si (studentId yoki doc id) yangi bolaga berilmaydi — 23505 (qabulxona REST, Direktor ID to''ldirishi); yangi ID — ruxsat',
  pg_temp.v('s02'), '^ERR 23505 O''quvchi ID''si «IQ-S77» [^|]*\| ERR 23505 O''quvchi ID''si «s77» [^|]*\| ERR 23505 O''quvchi ID''si «IQ-S77» [^|]*\| s99$');
-- Tuzatishdan OLDIN berilgan ID holati: o'quvchi o'chirilgan (arxivda), bog'lanish 'active' qolib ketgan (eski kod triggeri yo'q edi),
--   so'ng shu ID tizim nomidan (import / qo'lda SQL) BOSHQA bolaga berilgan — eski oila uni ko'rmasligi kerak.
delete from public.students where id = 's79';
set local session_replication_role = replica;
update public.child_claims set status = 'active' where id = 'U_OLDP79__IQ-S79';
set local session_replication_role = origin;
insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('s89','IQ-S79','Sinov Boshqa Oila Bolasi',7,'B','uz') on conflict (id) do nothing;
insert into public.student_private (id, pinfl, "parentPhone", address) values ('s89','ZZPINFL89','+998000000089','ZZADDR89') on conflict (id) do nothing;
select zz.chk('S03 eski bog''lanish (eski kod) shu ID berilgan YANGI bolaga o''tmaydi: ism, maxfiy karta — yo''q',
  coalesce(app.claim_row('IQ-S79', 'BBBB3333CCCC'), '<null>') || ' ' || zz.as('U_OLDP79', $q$select coalesce(string_agg(name, ','), '-') from public.students$q$)
  || ' ' || zz.as('U_OLDP79', $q$select coalesce(string_agg(pinfl, ','), '-') from public.student_private$q$),
  '^<null> - -$');
select set_config('iqror.code_fresh', '', true);   -- s1 kodi ota-onaga OLDINGI tranzaksiyada berilgan (almashtirish eski kodni saqlaydi)
update public.student_codes set code = 'A1A1A1A1A1A2' where id = 's1';
select zz.chk('S04 eski kodsiz bog''lanish (kalit hech qachon boshqa bolaniki bo''lmagan) va almashtirilgan (eski) kodli bog''lanish — ishlayveradi',
  coalesce(app.claim_row('IQ-S06', ''), '<null>') || ' ' || zz.cnt('U_LEG', 'public.students') || ' ' || coalesce(app.claim_row('IQ-S01', 'A1A1A1A1A1A1'), '<null>')
  || ' ' || zz.cnt('U_PAR', 'public.students') || zz.cnt('U_PAR', 'public.student_private'),
  '^s6 1 s1 11$');
-- Tiklash (panel kabi: o'quvchi, maxfiy karta va kod qatori o'chiriladi)
insert into zz_t select 's05d', zz.as('U_DIR', $q$with d as (delete from public.students where id = 's78' returning 1) select count(*)::text from d$q$)
  || zz.as('U_DIR', $q$with d as (delete from public.student_private where id = 's78' returning 1) select count(*)::text from d$q$)
  || zz.as('U_DIR', $q$with d as (delete from public.student_codes where id = 's78' returning 1) select count(*)::text from d$q$);
insert into zz_t select 's05s', (select string_agg(id || ':' || status, ',' order by id) from public.child_claims where "studentId" = 'IQ-S78');
insert into zz_t select 's05r', zz.as('U_DIR', format($q$select public.restore_deleted_student(%L)::text$q$,
  (select id from public.deleted_records where tbl = 'students' and "rowId" = 's78')));
select zz.chk('S05 tiklash: shu o''chirishda bekor qilingan bog''lanishlar qaytadi (kodli va eski kodsiz), ish hisobi (buxgalter) — qaytmaydi, tiklash to''xtamaydi; ota-ona yana ko''radi',
  pg_temp.v('s05d') || ' ' || pg_temp.v('s05s') || ' ' || coalesce((zz.j(pg_temp.v('s05r')) ->> 'ok') || '/' || (zz.j(pg_temp.v('s05r')) ->> 'claims'), pg_temp.v('s05r'))
  || ' ' || (select string_agg(id || ':' || status, ',' order by id) from public.child_claims where "studentId" = 'IQ-S78')
  || ' ' || zz.cnt('U_R78', 'public.students') || zz.cnt('U_R78L', 'public.students'),
  '^111 U_ACC__IQ-S78:revoked,U_R78L__IQ-S78:revoked,U_R78__IQ-S78:revoked true/2 U_ACC__IQ-S78:revoked,U_R78L__IQ-S78:active,U_R78__IQ-S78:active 11$');
insert into zz_t select 's06', zz.as('U_DIR', $q$with d as (delete from public.users where id = 'U_PAR2' returning 1) select count(*)::text from d$q$);
select zz.chk('S06 users qatori o''chirilsa — bog''lanish revoked; eski JWT farzandni (ism, sog''liq, telefon) ko''rmaydi',
  pg_temp.v('s06') || ' ' || coalesce((select status from public.child_claims where id = 'U_PAR2__IQ-S02'), '-')
  || ' ' || zz.cnt('U_PAR2', 'public.students') || zz.cnt('U_PAR2', 'public.student_health') || zz.cnt('U_PAR2', 'public.student_phones'),
  '^1 revoked 000$');
insert into zz_t select 's07', zz.as('U_DIR', $q$with d as (delete from public.students where id = 'sd2' returning 1) select count(*)::text from d$q$);
select zz.chk('S07 to''qnash ID: dublikat o''chirilsa — qolgan o''quvchining (kodi mos) bog''lanishi faol, dublikatniki — revoked',
  pg_temp.v('s07') || ' ' || (select string_agg(id || ':' || status, ',' order by id) from public.child_claims where "studentId" = 'IQ-DUP')
  || ' ' || zz.cnt('U_D1', 'public.students') || zz.cnt('U_D2', 'public.students'),
  '^1 U_D1__IQ-DUP:active,U_D2__IQ-DUP:revoked 10$');
-- Himoya to'ri (har deployda): tuzatishdan OLDIN qolgan bog'lanishlar
set local session_replication_role = replica;
insert into public.child_claims (id, uid, "studentId", code, status) values
  ('U_GONE__IQ-S01','U_GONE','IQ-S01','A1A1A1A1A1A2','active'),   -- users qatori yo'q (o'chirilgan) hisob
  ('U_ORPH__IQ-S55','U_ORPH','IQ-S55','X','active'),               -- o'quvchisi yo'q (tuzatishdan oldin o'chirilgan)
  ('U_ORPHP__IQ-S56','U_ORPHP','IQ-S56','X','pending');            -- o'quvchisiz kutilayotgan so'rov
set local session_replication_role = origin;
insert into zz_t select 's08a', zz.q($q$select app.child_claims_orphan_cleanup()::text$q$);
insert into zz_t select 's08b', zz.q($q$select app.child_claims_orphan_cleanup()::text$q$);
select zz.chk('S08 himoya to''ri: users qatori yo''q hisob (1), o''quvchisi yo''q / boshqa bolaga o''tgan (2: IQ-S55, IQ-S79) -> revoked; o''quvchisiz kutilayotgan (1) -> o''chirildi; qayta — 0',
  coalesce((zz.j(pg_temp.v('s08a')) ->> 'users') || '/' || (zz.j(pg_temp.v('s08a')) ->> 'students') || '/' || (zz.j(pg_temp.v('s08a')) ->> 'pending') || '/' || (zz.j(pg_temp.v('s08a')) ->> 'skipped'), pg_temp.v('s08a'))
  || ' ' || coalesce((zz.j(pg_temp.v('s08b')) ->> 'users') || '/' || (zz.j(pg_temp.v('s08b')) ->> 'students') || '/' || (zz.j(pg_temp.v('s08b')) ->> 'pending'), pg_temp.v('s08b'))
  || ' ' || (select string_agg(id || ':' || status, ',' order by id) from public.child_claims where id in ('U_GONE__IQ-S01', 'U_ORPH__IQ-S55', 'U_ORPHP__IQ-S56', 'U_OLDP79__IQ-S79'))
  || ' ' || ((select "updatedAt" from public.child_claims where id = 'U_OLDP79__IQ-S79')
             = (select "deletedAt" from public.deleted_records where tbl = 'students' and "rowId" = 's79'))::text,
  '^1/2/1/false 0/0/0 U_GONE__IQ-S01:revoked,U_OLDP79__IQ-S79:revoked,U_ORPH__IQ-S55:revoked true$');
savepoint s09;
set local session_replication_role = replica;
insert into public.child_claims (id, uid, "studentId", code, status) select 'U_PAR0__IQ-Z' || g, 'U_PAR0', 'IQ-Z' || g, 'X', 'active' from generate_series(1, 9) g;
set local session_replication_role = origin;
select zz.q($q$select app.child_claims_orphan_cleanup()::text$q$) as s09 \gset
select (select count(*)::text from public.child_claims where uid = 'U_PAR0' and status = 'active') as s09s \gset
rollback to savepoint s09;
select zz.chk('S09 himoya to''ri: g''ayrioddiy ko''p (tiklash / import) — tegilmaydi (skipped)',
  coalesce((zz.j(:'s09') ->> 'skipped') || '/' || (zz.j(:'s09') ->> 'students'), :'s09') || ' ' || :'s09s',
  '^true/9 9$');
select zz.chk('S10 himoya to''ri va tuzatish funksiyalari mijozga yopiq (Direktorga ham)',
  zz.as('U_DIR', $q$select app.child_claims_orphan_cleanup()::text$q$) || ' | ' || zz.as('U_DIR', $q$select app.users_nonstaff_class_cleanup()::text$q$),
  '^ERR 42501 [^|]*\| ERR 42501 ');

-- ===================== (T) R7-4: o'qituvchiga baho =====================
insert into zz_t select 't01', zz.as('U_PAR0', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", "studentId", stars) values ('U_PAR0__t1','t1','U_PAR0','parent','IQ-S02',1) returning id$q$)
  || ' | ' || zz.as('U_PEND', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", stars) values ('U_PEND__t1','t1','U_PEND','parent',1) returning id$q$)
  || ' | ' || zz.as('U_GHOST', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", stars) values ('U_GHOST__t1','t1','U_GHOST','parent',1) returning id$q$)
  || ' | ' || zz.as('U_REC_HOME', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", "studentId", stars) values ('U_REC_HOME__t1','t1','U_REC_HOME','parent','IQ-S02',1) returning id$q$);
select zz.chk('T01 farzandsiz ota-ona, kutilayotgan xodim, users qatori yo''q hisob, kutilayotgan bog''lanishli hisob — baho qo''ya olmaydi (42501)',
  pg_temp.v('t01'), '^ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 ');
insert into zz_t select 't02a', zz.as('U_PAR', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", "studentId", stars) values ('U_PAR__t1','t1','U_PAR','parent','IQ-S02',1) returning id$q$)
  || ' | ' || zz.as('U_PAR', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", stars) values ('U_PAR__t1','t1','U_PAR','parent',1) returning id$q$)
  || ' | ' || zz.as('U_PAR4', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", "studentId", stars) values ('U_PAR4__t1','t1','U_PAR4','parent','IQ-S04',1) returning id$q$);
insert into zz_t select 't02b', zz.as('U_PAR', $q$insert into public.teacher_ratings (id, "teacherId", uid, "raterRole", "studentId", stars, comment) values ('U_PAR__t1','t1','U_PAR','parent','IQ-S01',4,'ZZ') on conflict (id) do update set stars = excluded.stars, "studentId" = excluded."studentId" returning id$q$);
select zz.chk('T02 boshqa bola nomidan / studentId''siz / farzandi maktabdan chiqqan ota-ona — rad; o''z farzandi nomidan (shim upsert''i) — ruxsat',
  pg_temp.v('t02a') || ' | ' || pg_temp.v('t02b'), '^ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| U_PAR__t1$');
select zz.chk('T03 kim baholagani: o''qituvchi, qabulxona, HR, O''IBDO'' — 0 qator; ota-ona — faqat o''zini; Direktor — hammasi',
  zz.cnt('U_TCH', 'public.teacher_ratings') || zz.cnt('U_REC', 'public.teacher_ratings') || zz.cnt('U_HR', 'public.teacher_ratings') || zz.cnt('U_ZAV', 'public.teacher_ratings')
  || ' ' || zz.as('U_PAR', $q$select string_agg(id, ',') from public.teacher_ratings$q$) || ' ' || zz.cnt('U_DIR', 'public.teacher_ratings'),
  '^0000 U_PAR__t1 2$');
select zz.chk('T04 ommaviy yig''ma reyting (teachers_public) — yangilanadi (5 va 4 -> 4.5, 2 ovoz), anon ham ko''radi',
  zz.as(null, $q$select rating || '/' || votes from public.teachers_public where id = 't1'$q$), '^4\.5/2$');
update public.child_claims set status = 'revoked', "updatedAt" = now() where id = 'U_PAR__IQ-S01';
insert into zz_t select 't05', zz.as('U_PAR', $q$update public.teacher_ratings set stars = 1 where id = 'U_PAR__t1' returning id$q$);
select zz.chk('T05 bog''lanishi bekor qilingan hisob o''z bahosini o''zgartira olmaydi', pg_temp.v('t05') || ' ' || (select stars::text from public.teacher_ratings where id = 'U_PAR__t1'), '^ERR 42501 .* 4$');

-- ===================== (F) R7-6: public bucket — faqat rasm va video =====================
insert into zz_t select 'f01', zz.as('U_HR', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','images/teachers/1734000000000_avatar.svg','{"mimetype":"image/svg+xml"}') returning name$q$)
  || ' | ' || zz.as('U_ZAV', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','x/evil.svg','{"mimetype":"image/svg+xml"}') returning name$q$)
  || ' | ' || zz.as('U_DIR', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','images/news/1734000000000_a.svg','{"mimetype":"image/svg+xml"}') returning name$q$)
  || ' | ' || zz.as('U_HR', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','images/teachers/1734000000000_a.png','{"mimetype":"image/svg+xml"}') returning name$q$)
  || ' | ' || zz.as('U_HR', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','images/teachers/1734000000000_a.html','{"mimetype":"text/html"}') returning name$q$)
  || ' | ' || zz.as('U_DIR', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','videos/news/1734000000000_a.mp4','{"mimetype":"text/html"}') returning name$q$);
select zz.chk('F01 HR / O''IBDO'' / Direktor: SVG / HTML (nomi yoki turi) public bucket''ga — rad',
  pg_temp.v('f01'), '^ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 ');
insert into zz_t select 'f02', zz.as('U_HR', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','images/teachers/1734000000000_avatar.jpg','{"mimetype":"image/jpeg"}') returning name$q$)
  || ' | ' || zz.as('U_ZAV', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','images/students/1734000000001_Rasm_1.PNG','{"mimetype":"image/png"}') returning name$q$)
  || ' | ' || zz.as('U_DIR', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','videos/news/1734000000002_clip.mp4','{"mimetype":"video/mp4"}') returning name$q$)
  || ' | ' || zz.as('U_HR', $q$insert into storage.objects (bucket_id, name) values ('public','images/teachers/1734000000003_b.webp') returning name$q$);
select zz.chk('F02 panel shaklidagi rasm (jpg / png / webp) va video — ruxsat (metadata''siz oldindan tekshiruv ham)',
  pg_temp.v('f02'), '^images/teachers/1734000000000_avatar\.jpg \| images/students/1734000000001_Rasm_1\.PNG \| videos/news/1734000000002_clip\.mp4 \| images/teachers/1734000000003_b\.webp$');
insert into zz_t select 'f03', zz.as('U_HR', $q$insert into storage.objects (bucket_id, name) values ('public','images/teachers/../1734000000000_x.jpg') returning name$q$)
  || ' | ' || zz.as('U_HR', $q$insert into storage.objects (bucket_id, name) values ('public','images/teachers/abc_x.jpg') returning name$q$)
  || ' | ' || zz.as('U_HR', $q$insert into storage.objects (bucket_id, name) values ('public','public/1734000000000_x.jpg') returning name$q$)
  || ' | ' || zz.as('U_HR', $q$insert into storage.objects (bucket_id, name) values ('public','images/teachers/1734000000000_x y.jpg') returning name$q$)
  || ' | ' || zz.as('U_TCH', $q$insert into storage.objects (bucket_id, name, metadata) values ('public','images/teachers/1734000000000_t.jpg','{"mimetype":"image/jpeg"}') returning name$q$);
select zz.chk('F03 yo''l shakli tashqarisi (.., vaqt belgisisiz, boshqa papka, bo''sh joy) — rad; o''qituvchi (huquqsiz) — avvalgidek rad',
  pg_temp.v('f03'), '^ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 [^|]*\| ERR 42501 ');
insert into zz_t select 'f04', zz.as('U_NUR', $q$insert into storage.objects (bucket_id, name) values ('medical','notes/IQ-S01/0f8fad5b-d9cb-469f-a165-70867728950e.jpg') returning name$q$)
  || ' | ' || zz.as('U_NUR', $q$insert into storage.objects (bucket_id, name) values ('medical','notes/IQ-S01/x.svg') returning name$q$);
select zz.chk('F04 nazorat: medical bucket qoidasi o''zgarmagan (hamshira ma''lumotnomasi — ruxsat, SVG — rad)',
  pg_temp.v('f04'), '^notes/IQ-S01/0f8fad5b-d9cb-469f-a165-70867728950e\.jpg \| ERR 42501 ');

-- ---------- Natija ----------
select zz.chk('ZZ yozilgan tekshiruvlar soni = kutilgan (' || :kutilgan || ')', (select count(*)::text from zz.res), '^' || :kutilgan || '$');
select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
