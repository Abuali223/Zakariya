-- =====================================================================
-- test-public-forms.sql — ochiq formalar (public-forms.sql): qabul arizasi, o'qituvchilar tanlovi; ishga qabul chegarasi (hr-recruit.sql).
--   FAQAT bo'sh sinov bazasida (to'liq zanjirdan keyin). Bitta tranzaksiya, oxirida ROLLBACK. Telefonlar to'qima.
--     psql -d <baza> -X -f migration/test-public-forms.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
create schema if not exists zz;
create or replace function zz.as(p_who text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  if p_who = 'anon' then perform set_config('request.jwt.claims', '{"role":"anon"}', true); execute 'set local role anon';
  else perform set_config('request.jwt.claims', json_build_object('sub', p_who, 'role', 'authenticated')::text, true); execute 'set local role authenticated'; end if;
  begin if p_q ~* '^insert' then execute p_q; else execute p_q into r; end if; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.chk(n text, got text, pat text) returns text language sql as $$
  select case when coalesce(got ~ pat, false) then 'PASS | ' || n else 'FAIL | ' || n || ' | got=' || coalesce(left(got, 200), '<null>') || ' | want~' || pat end $$;
set local iqror.migrating = '1';
insert into public.users (id, email, role, status) values ('PF_DIR', 'a@example.org', 'director', 'active'), ('PF_QAB', 'b@example.org', 'reception', 'active'), ('PF_OTA', 'c@example.org', 'parent', 'active');
-- Eski (cheklovdan oldingi) qatorlar tegilmaydi va tahrirlanaveradi
insert into public.enrollments (id, name, phone, status, created) values ('pf_eski', repeat('x', 5000), 'raqam yo''q', 'yangi', now() - interval '40 days');
insert into public.applications (id, name, phone, specialty, status, created) values ('pf_eski', repeat('y', 5000), '-', 'x', 'submitted', now() - interval '40 days');

-- (1) Oddiy ariza
select zz.chk('A01 kirmagan odam ariza yuboradi', zz.as('anon', $q$select public.site_enroll('{"name":"  Sinov Ota-ona ","phone":"+998 90 000 11 22","grade":"5-sinf","direction":"IT","lang":"uz","ts":"x","note":"izoh","status":"qabul","source":"instagram"}')->>'ok'$q$), '^true$');
select zz.chk('A02 qator: holat yangi, manba sayt, izohsiz, vaqt serverniki', (select status || '|' || source || '|' || coalesce(note, '-') || '|' || name || '|' || (ts ~ '^\d{4}-\d\d-\d\dT.*Z$')::text from public.enrollments where phone = '+998 90 000 11 22'), '^yangi\|sayt\|-\|Sinov Ota-ona\|true$');
select zz.chk('A03 kirgan ota-ona ham yubora oladi', zz.as('PF_OTA', $q$select public.site_enroll('{"name":"Sinov Ona","phone":"901112233","lang":"ru"}')->>'ok'$q$), '^true$');
select zz.chk('A04 shahar raqami va chet el raqami', zz.as('anon', $q$select (public.site_enroll('{"name":"Sinov Bir","phone":"(74) 222-33-44"}')->>'ok') || (public.site_enroll('{"name":"Sinov Ikki","phone":"+7 903 157 11 24"}')->>'ok')$q$), '^truetrue$');
select zz.chk('A05 telefon yaroqsiz — sababi bilan', zz.as('anon', $q$select (public.site_enroll('{"name":"Sinov Uch","phone":"12345"}')->>'reason') || (public.site_enroll('{"name":"Sinov Uch","phone":"menga yozing 901112233"}')->>'reason')$q$), '^phonephone$');
select zz.chk('A06 ism bo''sh / juda uzun', zz.as('anon', $q$select (public.site_enroll('{"name":" ","phone":"901112233"}')->>'reason') || '|' || (public.site_enroll(jsonb_build_object('name', repeat('x', 200), 'phone', '901112233'))->>'reason') || '|' || (public.site_enroll(jsonb_build_object('name', repeat('x', 2000000), 'phone', '901112233'))->>'reason')$q$), '^name\|long\|long$');
select zz.chk('A07 bo''sh so''rov', zz.as('anon', $q$select (public.site_enroll(null)->>'reason') || (public.site_enroll('[]')->>'reason')$q$), '^longlong$');
-- (2) Oldin ochilgan / orqaga qaytarilgan bosh sahifa jadvalga o'zi yozadi: ariza yo'qolmaydi, tekshiruv va tozalash o'sha
select zz.chk('B01 eski sahifa (to''g''ridan-to''g''ri) — ariza qabul qilinadi', zz.as('anon', $q$insert into public.enrollments (id, name, phone, grade, direction, lang, ts, created) values ('pf_eski_sahifa', ' Sinov Eski Sahifa ', '+998 90 000 55 66', '5-sinf', 'IT', 'uz', '2020-01-01', '2020-01-01')$q$)
  || zz.as('PF_OTA', $q$insert into public.enrollments (id, name, phone) values ('pf_eski_ota', 'Sinov Eski Ona', '900005567')$q$), '^<null><null>$');
select zz.chk('B01b … qator serverniki: kaliti, vaqti, holati', (select (id <> 'pf_eski_sahifa')::text || (created > now() - interval '1 minute')::text || status || source from public.enrollments where name = 'Sinov Eski Sahifa'), '^truetrueyangisayt$');
select zz.chk('B02 … yaroqsiz telefon — rad; xodim ustunlari olinmaydi', zz.as('anon', $q$insert into public.enrollments (id, name, phone) values ('pf_x', 'Sinov Bir', '12')$q$)
  || zz.as('anon', $q$insert into public.enrollments (id, name, phone, status, note, source, "createdBy") values ('pf_x', 'Sinov Soxta', '900005568', 'qabul', 'izoh', 'instagram', 'PF_DIR')$q$), '^ERR P0001 phone<null>$');
select zz.chk('B02a …', (select status || source || coalesce(note, '-') || coalesce("createdBy", '-') from public.enrollments where name = 'Sinov Soxta'), '^yangisayt--$');
select zz.chk('B02b … ko''p qatorli yozish chegaraga tushadi', zz.as('anon', $q$insert into public.enrollments (id, name, phone) select g::text, 'Sinov Kop', '9122' || lpad(g::text, 5, '0') from generate_series(1, 1500) g$q$), '^ERR P0001 busy$');
select zz.chk('B02c sayt formasi xodim seansida ham tekshiriladi', zz.as('PF_QAB', $q$select public.site_enroll('{"name":"Sinov Xodim","phone":"12"}')->>'reason'$q$) || zz.as('PF_QAB', $q$select public.site_enroll('{"name":"Sinov Xodim","phone":"900005569"}')->>'ok'$q$), '^phonetrue$');
select zz.chk('B03 qabulxona «+ Murojaat» — ishlaydi', zz.as('PF_QAB', $q$with x as (insert into public.enrollments (id, name, phone, source, status, note) values ('pf_q', 'Sinov Murojaat', '901110000', 'telefon', 'yangi', 'izoh') returning "createdBy") select * from x$q$), '^PF_QAB$');
select zz.chk('B04 Direktor ko''radi, eski uzun qatorni tahrirlaydi', zz.as('PF_DIR', $q$with x as (update public.enrollments set status = 'boglanildi' where id = 'pf_eski' returning length(name)) select * from x$q$), '^5000$');
-- (3) Ochiq eshiklar kuni: bir soatda 200 oila (har birida 2 farzand) bitta Wi-Fi'dan
create or replace function zz.fam(p_from int, p_to int) returns text language plpgsql as $$
declare n int := 0; i int; k int; r jsonb;
begin for i in p_from..p_to loop for k in 1..2 loop
  r := public.site_enroll(jsonb_build_object('name', 'Sinov Oila ' || i || ' farzand ' || k, 'phone', '+99891' || lpad(i::text, 7, '0'), 'grade', k || '-sinf'));
  if (r->>'ok')::boolean then n := n + 1; end if; end loop; end loop; return n::text; end $$;
grant usage on schema zz to anon, authenticated; grant execute on all functions in schema zz to anon, authenticated;
select zz.chk('C01 200 oila × 2 ariza bir soatda — hammasi o''tadi', zz.as('anon', 'select zz.fam(1, 200)'), '^400$');
select zz.chk('C02 bitta raqamdan sutkada 10 tagacha', zz.as('anon', $q$select string_agg(coalesce(public.site_enroll(jsonb_build_object('name', 'Sinov Takror ' || g, 'phone', case when g % 2 = 0 then '+998 93 555 00 01' else '935550001' end))->>'reason', 'ok'), ',' order by g) from generate_series(1, 12) g$q$), '^(ok,){10}phone_limit,phone_limit$');
select zz.chk('C03 skript: umumiy soatlik chegarada to''xtaydi', zz.as('anon', 'select zz.fam(1000, 1600)'), '^\d+$');
select zz.chk('C04 … jami soatiga 1000 dan oshmadi, keyingisi — busy', (select count(*)::text from public.enrollments where created > now() - interval '1 hour') || '|' || zz.as('anon', $q$select public.site_enroll('{"name":"Sinov Keyingi","phone":"909998877"}')->>'reason'$q$), '^1000\|busy$');
select zz.chk('C05 xodim «+ Murojaat» bu chegaraga tushmaydi', zz.as('PF_QAB', $q$with x as (insert into public.enrollments (id, name, phone, status) values ('pf_q2', 'Sinov Murojaat', '901110001', 'yangi') returning id) select * from x$q$), '^pf_q2$');
-- (4) Imtihon
select zz.chk('D01 imtihon javoblari yuboriladi', zz.as('anon', $q$select public.exam_submit('{"name":"Sinov Nomzod","phone":"+998 90 000 33 44","specialty":"Matematika","answers":[{"qid":"q1","text":"javob $x^2$\n2-qator"}],"result":{"b":1},"status":"graded"}')->>'ok'$q$), '^true$');
select zz.chk('D02 qator: submitted, natijasiz, javob matni o''zgarmagan', (select status || '|' || coalesce(result::text, '-') || '|' || (answers->0->>'text' = E'javob $x^2$\n2-qator')::text || '|' || (day ~ '^\d{4}-\d\d-\d\d$')::text || (ts is not null)::text from public.applications where name = 'Sinov Nomzod'), '^submitted\|-\|true\|truetrue$');
select zz.chk('D03 telefonsiz ham mumkin', zz.as('anon', $q$select public.exam_submit('{"name":"Sinov Telefonsiz","phone":"","specialty":"Fizika","answers":[{"qid":"q1","text":"a"}]}')->>'ok'$q$), '^true$');
select zz.chk('D04 noto''g''ri maydonlar — sababi bilan', zz.as('anon', $q$select (public.exam_submit('{"name":"S","specialty":"Fizika","answers":[{}]}')->>'reason') || '|' || (public.exam_submit('{"name":"Sinov","phone":"12","specialty":"Fizika","answers":[{}]}')->>'reason') || '|' || (public.exam_submit('{"name":"Sinov","specialty":"","answers":[{}]}')->>'reason') || '|' || (public.exam_submit('{"name":"Sinov","specialty":"Fizika","answers":"x"}')->>'reason') || '|' || (public.exam_submit(jsonb_build_object('name', 'Sinov', 'specialty', 'Fizika', 'answers', jsonb_build_array(jsonb_build_object('qid', 'q1', 'text', repeat('z', 300000)))))->>'reason')$q$), '^name\|phone\|specialty\|long\|long$');
select zz.chk('D05 oldin ochilgan sahifa (to''g''ridan-to''g''ri) — imtihon yo''qolmaydi, telefon matni ham to''smaydi', zz.as('anon', $q$insert into public.applications (id, name, phone, specialty, answers, status, ts, day, created) values ('pf_old', 'Sinov Eski Sahifa', 'bilmayman', 'Kimyo', '[{"qid":"q1","text":"a"}]', 'submitted', '2026-01-01T00:00:00Z', '2026-01-01', '2020-01-01')$q$), '^<null>$');
select zz.chk('D06 … vaqti va kaliti serverniki', (select (id <> 'pf_old')::text || (created > now() - interval '1 minute')::text from public.applications where name = 'Sinov Eski Sahifa'), '^truetrue$');
select zz.chk('D07 … o''lcham chegarasi u yerda ham', zz.as('anon', $q$insert into public.applications (id, name, specialty, answers, status) values ('pf_big', 'Sinov', 'Kimyo', jsonb_build_array(jsonb_build_object('qid', 'q', 'text', repeat('z', 300000))), 'submitted')$q$), '^ERR P0001 long');
select zz.chk('D08 … ko''p qatorli yozish rad etiladi', zz.as('anon', $q$insert into public.applications (id, name, specialty, answers, status) select g::text, 'Sinov ' || g, 'Kimyo', '[{"qid":"q","text":"a"}]', 'submitted' from generate_series(1, 2000) g$q$) || (select count(*) from public.applications where created > now() - interval '1 hour'), '^ERR P0001 busy3$');
select zz.chk('D09 baholangan qilib yozib bo''lmaydi', zz.as('anon', $q$insert into public.applications (id, name, specialty, answers, status, result) values ('pf_g', 'Sinov Baho', 'Kimyo', '[{"qid":"q","text":"a"}]', 'graded', '{"ball":100}')$q$), '^<null>$');
select zz.chk('D09b … holati submitted, natijasiz', (select status || coalesce(result::text, '-') from public.applications where name = 'Sinov Baho'), '^submitted-$');
select zz.chk('D10 Direktor ko''radi va baholaydi (eski uzun qator ham)', zz.as('PF_DIR', $q$with x as (update public.applications set status = 'graded', result = '{"ball":5}' where id = 'pf_eski' returning status) select * from x$q$), '^graded$');
-- (5) Ishga qabul: ommaviy chegara to'lsa ham shaxsiy taklif havolasi ishlaydi
insert into public.hr_departments (id, name_uz, active) values ('pf_d', 'Sinov', true);
insert into public.hr_positions (id, dept_id, name_uz, active, questions) values ('pf_p', 'pf_d', 'Sinov lavozim', true, '[]');
insert into public.hr_invites (id, position_id, full_name, phone) values ('pf_inv', 'pf_p', 'Sinov Nomzod', '998900000001');
insert into public.hr_sessions (id, position_id, lang) select 'pf_s' || g, 'pf_p', 'uz' from generate_series(1, 300) g;
select zz.chk('E01 300 ta boshlashdan keyin ham ommaviy ariza ochiq', zz.as('anon', $q$select public.hr_start('pf_p', 'uz')->>'ok'$q$), '^true$');
insert into public.hr_sessions (id, position_id, lang) select 'pf_t' || g, 'pf_p', 'uz' from generate_series(1, 1500) g;
select zz.chk('E02 ommaviy chegara to''ldi — busy', zz.as('anon', $q$select public.hr_start('pf_p', 'uz')->>'msg'$q$), '^busy$');
select zz.chk('E03 taklif havolasi baribir ochiladi', zz.as('anon', $q$select public.hr_start('', 'uz', 'pf_inv')->>'ok'$q$), '^true$');
select zz.chk('E04 bitta havola bilan cheksiz boshlab bo''lmaydi', zz.as('anon', $q$select string_agg(coalesce(public.hr_start('', 'uz', 'pf_inv')->>'msg', 'ok'), ',' order by g) from generate_series(1, 31) g$q$), '^(ok,){29}busy,busy$');
rollback;
