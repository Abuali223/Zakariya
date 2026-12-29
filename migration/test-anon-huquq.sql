-- =====================================================================
-- test-anon-huquq.sql — kirmagan odam huquqlari va o'z qatorini yozish chegaralari:
--   (A) anon — faqat ro'yxatdagi jadvallarni o'qiydi, faqat ro'yxatdagi funksiyalarni chaqiradi; yangi jadval o'zi ochilib qolmaydi;
--   (R) hamma public jadvalda RLS yoqilgan;  (K) AI kaliti — Direktor yozadi, o'qiy olmaydi;  (P) progress hajmi;  (U) o'z email / ismi.
--   FAQAT bo'sh sinov bazasida (to'liq zanjirdan keyin). Bitta tranzaksiya, oxirida ROLLBACK.
--   Yangi ochiq jadval / funksiya ATAYLAB qo'shilsa — quyidagi ro'yxat ham yangilanadi.
--     psql -d <baza> -X -f migration/test-anon-huquq.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
create schema if not exists zz;
create or replace function zz.as(p_who text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  if p_who = 'service' then perform set_config('request.jwt.claims', '{"role":"service_role"}', true); execute 'set local role service_role';
  elsif p_who = 'anon' then perform set_config('request.jwt.claims', '{"role":"anon"}', true); execute 'set local role anon';
  else perform set_config('request.jwt.claims', json_build_object('sub', p_who, 'role', 'authenticated')::text, true); execute 'set local role authenticated'; end if;
  begin if p_q ~* '^(insert|update)' then execute p_q; else execute p_q into r; end if; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.chk(n text, got text, pat text) returns text language sql as $$
  select case when coalesce(got ~ pat, false) then 'PASS | ' || n else 'FAIL | ' || n || ' | got=' || coalesce(left(got, 300), '<null>') || ' | want~' || pat end $$;

-- (A) anon
select zz.chk('A01 anon o''qiydigan jadval / ko''rinishlar — faqat ro''yxatdagilar', (select string_agg(c.relname, ' ' order by c.relname::text collate "C") from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p', 'f') and has_table_privilege('anon', c.oid, 'SELECT')),
  '^achievements_school achievements_students admission_steps bus_routes_public classes config events exam_questions exams faq gallery news plans settings teachers_public testimonials$');
select zz.chk('A02 anon yoza oladigan jadval — faqat applications va enrollments (tekshiruvli trigger bilan)', (select string_agg(c.relname || case when has_table_privilege('anon', c.oid, 'UPDATE, DELETE, TRUNCATE') then '!' else '' end, ' ' order by c.relname::text collate "C") from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p', 'f') and has_table_privilege('anon', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE')), '^applications enrollments$');
select zz.chk('A03 anon chaqira oladigan public funksiyalar — faqat ro''yxatdagilar', (select string_agg(p.proname, ' ' order by p.proname::text collate "C") from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and has_function_privilege('anon', p.oid, 'EXECUTE')),
  '^exam_submit hr_catalog hr_questions hr_start hr_submit site_enroll stop_bus update_bus_position verify_cert verify_doc verify_patta$');
select zz.chk('A04 kirgan foydalanuvchi va server to''lov funksiyasini avvalgidek chaqira oladi',
  has_function_privilege('authenticated', 'public.apply_payment(text,numeric,text,text)', 'EXECUTE')::text || has_function_privilege('service_role', 'public.reattribute_avans(text,text,numeric,text,text)', 'EXECUTE')::text, '^truetrue$');
-- jadvalni migratsiya roli (zanjir egasi) yaratadi — standart huquqlar yaratuvchi rolga bog'liq
select format('set role %I', tableowner) from pg_tables where schemaname = 'public' and tablename = 'users' \gexec
create table public.zz_yangi (id text primary key, x text);
reset role;
select zz.chk('A05 yangi jadval: anon — huquqsiz (RLS unutilgan bo''lsa ham), xodim huquqi avvalgidek', has_table_privilege('anon', 'public.zz_yangi', 'SELECT, INSERT, UPDATE, DELETE')::text || has_table_privilege('authenticated', 'public.zz_yangi', 'SELECT')::text, '^falsetrue$');
drop table public.zz_yangi;
-- (R)
select zz.chk('R01 hamma public jadvalda RLS yoqilgan', coalesce((select string_agg(c.relname, ' ') from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relrowsecurity), '-'), '^-$');

set local iqror.migrating = '1';
insert into public.users (id, email, role, status) values ('AH_DIR', 'dir@example.org', 'director', 'active'), ('AH_KAS', 'kas@example.org', 'kassir', 'active');
set local iqror.migrating = '';
-- (K) AI kaliti: oldingi kalit joyida, server o'qiydi, sahifadagi saqlash (upsert) ishlaydi
insert into public.secrets (id, "anthropicKey") values ('ai', 'eski-kalit');
select zz.chk('K01 server saqlangan kalitni o''qiydi', zz.as('service', $q$select "anthropicKey" from public.secrets where id = 'ai'$q$), '^eski-kalit$');
select zz.chk('K02 Direktor kalitni o''qiy olmaydi (* ham)', zz.as('AH_DIR', $q$select "anthropicKey" from public.secrets$q$) || zz.as('AH_DIR', $q$select row_to_json(s)::text from public.secrets s$q$) || zz.as('AH_DIR', $q$select count(*)::text from public.secrets where "anthropicKey" like 'e%'$q$), '^ERR 42501.*ERR 42501.*ERR 42501');
select zz.chk('K03 Direktor jadvalga to''g''ridan-to''g''ri ham yoza olmaydi', zz.as('AH_DIR', $q$insert into public.secrets (id, "anthropicKey") values ('ai2', 'x')$q$), '^ERR 42501');
select zz.chk('K04 Direktor yangi kalit saqlaydi; javobda kalit yo''q', zz.as('AH_DIR', $q$select public.ai_key_set(' yangi-kalit_0123456789abcdef ')::text$q$), '^\{"ok": true\}$');
select zz.chk('K05 … server yangisini o''qiydi, holat «kalit bor»', zz.as('service', $q$select "anthropicKey" || (select "keySet" from public.config where id = 'ai')::text from public.secrets where id = 'ai'$q$), '^yangi-kalit_0123456789abcdeftrue$');
select zz.chk('K06 noto''g''ri ko''rinishdagi kalit va boshqa rol — rad, kalit o''zgarmaydi', zz.as('AH_DIR', $q$select public.ai_key_set('qisqa')::text$q$) || zz.as('AH_KAS', $q$select public.ai_key_set('yangi-kalit_0123456789abcdef')::text$q$) || zz.as('anon', $q$select public.ai_key_set('yangi-kalit_0123456789abcdef')::text$q$) || (select "anthropicKey" from public.secrets where id = 'ai'), '^ERR 22023.*ERR 42501.*ERR 42501.*yangi-kalit_0123456789abcdef$');
-- (P) o'quv platformasi holati
select zz.chk('P01 odatdagi holat saqlanadi', zz.as('AH_KAS', $q$insert into public.progress (id, state) values ('AH_KAS', jsonb_build_object('xp', 10, 'tutorLog', repeat('a', 100000)))$q$), '^<null>$');
select zz.chk('P02 juda katta holat — rad', zz.as('AH_KAS', $q$update public.progress set state = jsonb_build_object('x', repeat('a', 1000000)) where id = 'AH_KAS'$q$), '^ERR 23514.*progress_state_size');
-- (U) o'z qatori: email — kirish hisobidagisi
insert into auth.users (id, email) values ('00000000-0000-4000-8000-0000000000a1', 'haqiqiy@example.org');
select zz.chk('U01 yangi hisob begona email yozadi', zz.as('00000000-0000-4000-8000-0000000000a1', $q$insert into public.users (id, email, name, role, verified) values ('00000000-0000-4000-8000-0000000000a1', 'dir@example.org', E'Sinov\n Ona ', 'parent', false)$q$), '^<null>$');
select zz.chk('U02 … qatorda o''z emaili va bir qatorli ism', (select email || '|' || name from public.users where id = '00000000-0000-4000-8000-0000000000a1'), '^haqiqiy@example.org\|Sinov Ona$');
select zz.chk('U03 keyin ham almashtira olmaydi; ismini o''zgartira oladi', zz.as('00000000-0000-4000-8000-0000000000a1', $q$update public.users set email = 'dir@example.org', name = 'Sinov Yangi' where id = '00000000-0000-4000-8000-0000000000a1'$q$), '^<null>$');
select zz.chk('U04 …', (select email || '|' || name from public.users where id = '00000000-0000-4000-8000-0000000000a1'), '^haqiqiy@example.org\|Sinov Yangi$');
select zz.chk('U05 Direktor va server cheklanmaydi', zz.as('AH_DIR', $q$update public.users set email = 'boshqa@example.org' where id = 'AH_KAS'$q$) || zz.as('service', $q$insert into public.users (id, email, name, role) values ('AH_SRV', '998900000001@phone.test', 'Sinov Telefon', 'parent')$q$), '^<null><null>$');
select zz.chk('U06 …', (select string_agg(email, ',' order by id) from public.users where id in ('AH_KAS', 'AH_SRV')), '^boshqa@example.org,998900000001@phone.test$');
rollback;
