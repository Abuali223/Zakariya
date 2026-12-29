-- =====================================================================
-- test-auth-rls.sql — kirish tizimi RLS sinovi: begona hisob va farzandni ko'rmaslik, o'ziga rol / tasdiq / telefon yoza olmaslik,
--   kutayotgan (pending) o'qituvchi cheklovi, OTP urinishlari. Har tekshiruv «PASS …» yoki «FAIL … olindi / kutildi».
--   FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin; hammasi BITTA tranzaksiyada, oxirida ROLLBACK. Ma'lumot to'qima.
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-auth-rls.sql
--   Xato bo'lsa chiqish kodi 3.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin if exists (select 1 from public.students) then raise exception 'test-auth-rls.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring'; end if; end $g$;
create schema zz;
create table zz.res (n serial, ok boolean);
-- p_uid nomidan (authenticated roli, RLS amal qiladi): select — qiymat, insert / update — «N qator», xato — «ERR <kod>»
create function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; n int;
begin
  perform set_config('app.uid', p_uid, true);
  begin
    execute 'set local role authenticated';
    if p_q ~* '^\s*(insert|update)' then execute p_q; get diagnostics n = row_count; r := n || ' qator'; else execute p_q into r; end if;
  exception when others then r := 'ERR ' || sqlstate; end;
  execute 'reset role'; perform set_config('app.uid', '', true);
  return coalesce(r, '-');
end $$;
-- «Keyin» holatni alohida so'rovda o'qiydi (volatile — bir so'rov ichida ham amaldan KEYINGI holatni ko'radi)
create function zz.q(p_q text) returns text language plpgsql volatile as $$ declare r text; begin execute p_q into r; return coalesce(r, '-'); end $$;
create function zz.chk(p_name text, p_got text, p_want text) returns text language plpgsql as $$
begin
  insert into zz.res (ok) values (coalesce(p_got ~ p_want, false));
  return case when p_got ~ p_want then 'PASS | ' || p_name else 'FAIL | ' || p_name || ' | olindi: ' || coalesce(p_got, '-') || ' | kutildi: ' || p_want end;
end $$;

insert into public.users(id,role,verified,status,phone) values
  ('u_admin','director',true,'active','998900000001'), ('u_pa','parent',true,'active','998900000002'),
  ('u_pb','parent',true,'active','998900000003'), ('u_tt','teacher',false,'pending','998900000004');
insert into public.students(id,"studentId",name) values ('S1','S1','Bola Bir'),('S2','S2','Bola Ikki');
insert into public.student_codes(id,code) values ('S1','CODE1'),('S2','CODE2') on conflict (id) do update set code=excluded.code;
insert into public.child_claims(id,uid,"studentId",code,status) values ('cc1','u_pa','S1','CODE1','active');
insert into public.student_private(id,"parentPhone") values ('S1','998900000002'),('S2','998900000003') on conflict (id) do update set "parentPhone"=excluded."parentPhone";
insert into public.invoices(id,"studentId",month,amount,status) values ('inv_s1','S1','2026-10',500000,'pending'),('inv_s2','S2','2026-10',500000,'pending');
insert into public.otp_codes(phone,"codeHash",purpose,"expiresAt") values ('998900000002','h','register', now()+interval '3 min');
insert into public.auth_login_attempts(phone,ok) values ('998900000002',false);

-- ===== Ota-ona =====
select zz.chk('ota-ona faqat o''z hisobini ko''radi', zz.as('u_pa', 'select string_agg(id, '','') from public.users'), '^u_pa$');
select zz.chk('ota-ona faqat o''z bog''lanishini ko''radi', zz.as('u_pa', 'select count(*) || ''/'' || min(id) from public.child_claims'), '^1/cc1$');
select zz.chk('maxfiy ma''lumot: o''z farzandi bor, begonasi yo''q', zz.as('u_pa', 'select string_agg(id, '','') from public.student_private'), '^S1$');
select zz.chk('faktura: o''z farzandi bor, begonasi yo''q', zz.as('u_pa', 'select string_agg("studentId", '','') from public.invoices'), '^S1$');
select zz.chk('otp_codes — butunlay yopiq', zz.as('u_pa', 'select count(*) from public.otp_codes'), '^(0|ERR 42501)$');
select zz.chk('auth_login_attempts — butunlay yopiq', zz.as('u_pa', 'select count(*) from public.auth_login_attempts'), '^(0|ERR 42501)$');
select zz.chk('ota-ona o''zini direktor qila olmaydi',
  zz.as('u_pa', 'update public.users set role=''director'' where id=''u_pa''') || '|' || zz.q($a$select role from public.users where id = 'u_pa'$a$), '^(0 qator|ERR 42501)\|parent$');

-- ===== Kutayotgan o'qituvchi va tasdiq =====
select zz.chk('kutayotgan o''qituvchi o''zini tasdiqlay olmaydi',
  zz.as('u_tt', 'update public.users set verified=true, status=''active'' where id=''u_tt''') || '|' || zz.q($a$select verified || '/' || status from public.users where id = 'u_tt'$a$), '^(0 qator|ERR 42501)\|false/pending$');
select zz.chk('direktor hamma hisobni ko''radi va kutayotganni tasdiqlaydi',
  zz.as('u_admin', 'select count(*) from public.users') || '|' || zz.as('u_admin', 'with u as (update public.users set verified=true, status=''active'' where id=''u_tt'' returning verified, status) select verified || ''/'' || status from u'), '^4\|true/active$');
insert into public.users(id,role,verified,status,"assignedClasses") values ('u_tp','teacher',false,'pending','["g5a"]'::jsonb);
insert into public.teachers(id,name) values ('t_x','O''qituvchi X');
select zz.chk('kutayotgan o''qituvchi o''qituvchilar va o''quvchilar ro''yxatini o''qiy olmaydi',
  zz.as('u_tp', 'select count(*) from public.teachers') || '|' || zz.as('u_tp', 'select count(*) from public.students'), '^0\|0$');

-- ===== O'z qatorini yaratish (yangi hisob) =====
select zz.chk('o''ziga o''qituvchi roli bilan qator yarata olmaydi',
  zz.as('u_hacker', $q$insert into public.users(id,role,verified,"assignedClasses") values ('u_hacker','teacher',false,'["g5a"]')$q$) || '|' || zz.q($a$select count(*) from public.users where id = 'u_hacker'$a$), '^ERR 42501\|0$');
select zz.chk('o''z qatoriga begona telefon yoza olmaydi',
  zz.as('u_sq1', $q$insert into public.users(id,role,verified,phone,name) values ('u_sq1','parent',false,'998000000771','Sinov')$q$) || '|' || zz.q($a$select count(*) from public.users where id = 'u_sq1' or phone = '998000000771'$a$), '^ERR 42501\|0$');
select zz.chk('o''ziga «pending» holat bilan qator yarata olmaydi',
  zz.as('u_sq2', $q$insert into public.users(id,role,verified,status,name) values ('u_sq2','parent',false,'pending','Sinov')$q$) || '|' || zz.q($a$select count(*) from public.users where id = 'u_sq2'$a$), '^ERR 42501\|0$');
select zz.chk('upsert (telefon + pending) ham rad',
  zz.as('u_sq3', $q$insert into public.users(id,role,verified,status,phone) values ('u_sq3','student',false,'pending','998000000773') on conflict (id) do update set phone=excluded.phone, status=excluded.status$q$)
  || '|' || zz.q($a$select count(*) from public.users where id = 'u_sq3' or phone = '998000000773'$a$), '^ERR 42501\|0$');
select zz.chk('oddiy yangi hisob (index.html askRole) yaratiladi: telefon bo''sh, holat active',
  zz.as('u_self1', $q$insert into public.users(id,email,name,role,verified,"createdAt") values ('u_self1','sinov.ota@example.org','Sinov Ota','parent',false,now())
    on conflict (id) do update set email=excluded.email, name=excluded.name, role=excluded.role, verified=excluded.verified$q$) || '|' || zz.q($a$select coalesce(phone, '') || '/' || coalesce(status, 'active') from public.users where id = 'u_self1'$a$), '^1 qator\|/active$');
select zz.chk('... keyin o''ziga telefon yoza olmaydi',
  zz.as('u_self1', $q$update public.users set phone='998000000774' where id='u_self1'$q$) || '|' || zz.q($a$select coalesce(phone, 'bosh') from public.users where id = 'u_self1'$a$), '^(0 qator|ERR 42501)\|bosh$');

-- ===== OTP: urinishlar soni bir qadamda =====
insert into public.otp_codes(phone,"codeHash",purpose,"expiresAt",attempts) values ('998900000009','GOOD','register', now()+interval '3 min',0), ('998900000010','GOOD2','register', now()+interval '3 min',0);
create temp table r (n serial, v text);
do $o$ begin for i in 1..5 loop insert into r (v) values (public.otp_consume('998900000009','register','BAD',5)->>'remaining'); end loop; end $o$;
select zz.chk('noto''g''ri kod qolgan urinishni kamaytiradi: 4,3,2,1,0', (select string_agg(v, ',' order by n) from r), '^4,3,2,1,0$');
select zz.chk('chegaradan keyin to''g''ri kod ham o''tmaydi', public.otp_consume('998900000009','register','GOOD',5)->>'locked', '^true$');
select zz.chk('to''g''ri kod o''tadi', public.otp_consume('998900000010','register','GOOD2',5)->>'ok', '^true$');
select zz.chk('ishlatilgan kod ikkinchi marta o''tmaydi', public.otp_consume('998900000010','register','GOOD2',5)->>'nocode', '^true$');

select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL (jami ' || count(*) || ')' from zz.res;
do $e$ begin if (select count(*) filter (where not ok) from zz.res) > 0 or (select count(*) from zz.res) <> 20 then raise exception 'test-auth-rls: XATO bor yoki sinovlar soni kutilganidan boshqa'; end if; end $e$;
rollback;
