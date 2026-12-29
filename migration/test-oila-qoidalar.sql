-- =====================================================================
-- test-oila-qoidalar.sql — egasining ikki qarori (2026-12-29; oila-qoidalar.sql, reattribute-avans.sql, payer-code-mask.sql, audit-11-elon.sql):
--   (A) avans faqat aka-ukaga ko'chadi: telefon va familiya belgisi, rad sababi, kim (Moliya menejeri; u yo'q bo'lsa Direktor; kartani o'zi o'zgartirgani — yo'q), izoh, tarix;
--   (B) adashib biriktirilgan to'lovni tuzatish — to'lov ID'si bilan, faqat Direktor / server;
--   (C) ota-ona hisobi telefoni kartaga mos — darhol; mos emas / telefonsiz — sinf rahbari, rahbar yo'q bo'lsa Direktor;
--   (D) rahbar faqat o'z sinfini ko'radi, ortiqcha ma'lumot berilmaydi; rad, qayta so'rov, chegaralar; eski bog'lanishlar va eski navbat.
--   FAQAT bo'sh sinov bazasida (to'liq zanjirdan keyin). Hammasi bitta tranzaksiyada, oxirida ROLLBACK. Ism va raqamlar to'qima.
--     psql -d <baza> -X -f migration/test-oila-qoidalar.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin if exists (select 1 from public.students) then raise exception 'test-oila-qoidalar.sql: faqat bo''sh sinov bazasida'; end if; end $g$;
create schema zz;
create table zz.res (n serial, name text, got text, pat text, ok boolean);
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.as(p_who text, p_q text) returns text language plpgsql as $$
declare r text;
begin
  if p_who = 'service' then perform set_config('request.jwt.claims', '{"role":"service_role"}', true); execute 'set local role service_role';
  else perform set_config('request.jwt.claims', json_build_object('sub', p_who, 'role', 'authenticated')::text, true); execute 'set local role authenticated'; end if;
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.mv(p_who text, p_from text, p_to text, p_amt numeric, p_ref text, p_note text default 'sinov izohi') returns text language sql as $$
  select zz.as(p_who, format('select coalesce(r ->> ''why'', r ->> ''reason'', case when r ? ''dup'' then ''dup'' else r ->> ''ok'' end) from public.reattribute_avans(%L, %L, %s, %L, %L) r', p_from, p_to, p_amt, p_note, p_ref)) $$;
create or replace function zz.cr(p text) returns text language sql as $$ select coalesce((select trim_scale(credit)::text from public.student_credit where id = p), '0') $$;
create or replace function zz.claim(p_who text, p_sid text) returns text language sql as $$
  select zz.as(p_who, format('select concat_ws(''|'', r ->> ''ok'', r ->> ''reason'', r ->> ''review'') from public.claim_child(%L, %L) r', p_sid, (select code from public.student_codes where id = p_sid))) $$;
create or replace function zz.st(p_uid text, p_sid text) returns text language sql as $$
  select coalesce((select concat_ws('/', status, review, "approvedBy") from public.child_claims where uid = p_uid and "studentId" = p_sid), '-') $$;
create or replace function zz.dec(p_who text, p_id text, p_ok boolean) returns text language sql as $$
  select zz.as(p_who, format('select coalesce(r ->> ''reason'', r ->> ''status'') from public.child_claim_decide(%L, %L) r', p_id, p_ok)) $$;
create or replace function zz.sees(p_who text, p_sid text) returns text language sql as $$ select zz.as(p_who, format('select count(*)::text from public.students where id = %L', p_sid)) $$;

set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, verified, phone, "homeroomClasses", "assignedClasses", "extraRoles") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active',true,null,'[]','[]','[]'),
  ('U_FM','f@example.org','Sinov Moliya','finance_mgr','active',true,null,'[]','[]','[]'),
  ('U_TRE','g@example.org','Sinov G''aznachi','treasurer','active',true,null,'[]','[]','[]'),
  ('U_KAS','k@example.org','Sinov Kassir','kassir','active',true,null,'[]','[]','[]'),
  ('U_REC','r@example.org','Sinov Qabul','reception','active',true,null,'[]','[]','[]'),
  ('U_K5A','k5a@example.org','Sinov Rahbar 5A','teacher','active',true,null,'["uz-5-A"]','["uz-6-B"]','[]'),
  ('U_K6B','k6b@example.org','Sinov Kurator 6B','kurator','active',true,null,'[]','["uz-6-B"]','[]'),
  ('U_K7','k7@example.org','Sinov Rahbar 7A','teacher','blocked',true,null,'["uz-7-A"]','[]','[]'),
  ('U_K8','k8@example.org','Sinov Sobiq Rahbar','hr','active',true,null,'["uz-7-A"]','[]','[]'),
  ('U_P1','998000005001@phone.example.org','Sinov Ota Mos','parent','active',true,'998000005001','[]','[]','[]'),
  ('U_P2','998000005099@phone.example.org','Sinov Ota Boshqa','parent','active',true,'998000005099','[]','[]','[]'),
  ('U_P3','ota3@example.org','Sinov Ota Google','parent','active',false,null,'[]','[]','[]'),
  ('U_P4','soxta@example.org','Sinov Soxta Raqam','parent','active',true,'998000005002','[]','[]','[]'),
  ('U_P5','p5@example.org','Sinov Besh','parent','active',true,null,'[]','[]','[]'),
  ('U_P6','p6@example.org','Sinov Olti','student','active',true,null,'[]','[]','[]'),
  ('U_P7','p7@example.org','Sinov Yetti','parent','active',true,null,'[]','[]','[]');
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus") values
  ('A1','A1','Karimov Ali',5,'A','uz',''), ('A2','A2','Karimova Malika',3,'A','uz',''), ('A3','A3','Каримова Зулфия',2,'A','uz','chiqdi'),
  ('B1','B1','Rahimov Jasur',5,'A','uz',''), ('C1','C1','Karimov Sardor',6,'B','uz',''), ('D1','D1','Karimov Bobur',6,'B','uz',''), ('E1','E1','Sobirov Anvar',7,'A','uz','');
insert into public.students (id, "studentId", name, grade, lang, "payStatus") select 'M' || g, 'M' || g, 'Karimov M' || g, 1, 'uz', '' from generate_series(1, 9) g;
insert into public.student_private (id, "fatherName", "motherName", "parentPhone", "parentPhone2", "siblingDiscount") values
  ('A1','Karimov Botir','','+998 00 000 50 01',null,null),
  ('A2','','Karimova Nodira','998 00 000 50 77','998000005001 (otasi)',null),   -- otasining raqami ikkinchi katakda, izoh bilan
  ('A3','Каримов Ботир','','998000005001',null,null),
  ('B1','Rahimov Olim','','998000005001',null,null),                           -- raqam bir, oila boshqa
  ('C1','Karimov Botir','','998000005003',null,null),                          -- ism bir, raqam boshqa
  ('D1','Karimov Botir','','998000005001',null,'Yoq'),                         -- «oiladan chiqarish» belgisi
  ('E1','Sobirov Tohir','','998000005002',null,null);
insert into public.student_private (id, "fatherName", "parentPhone") select 'M' || g, 'Karimov Hamid', '998000005555' from generate_series(1, 9) g;
insert into public.student_credit (id, "studentId", credit) values ('A1','A1',1000000), ('M1','M1',500000), ('B1','B1',300000);
insert into public.payments (id, "studentId", provider, amount, status, matched) values ('click_x1','A1','click',400000,'applied',true), ('click_x2','A1','click',400000,'unmatched',false);
insert into public.student_codes (id, code) select id, upper(left(md5(id), 11)) || 'A' from public.students on conflict (id) do update set code = excluded.code;
set local session_replication_role = origin;

-- ===== (A) aka-uka =====
-- Familiya o'zaklari — sahifadagi pmSurnameStems bilan bir xil: shu ro'yxatni assets/js/oila-qoidalar.test.mjs ham o'qiydi (ism | hammasi | faqat familiya)
select zz.chk('A0 familiya o''zagi: ' || v.x, array_to_string(app.name_stems(v.x), ',') || '|' || array_to_string(app.name_stems(v.x, true), ','), '^' || v.a || '[|]' || v.b || '$') from (values
/*stems*/
  ('Karimov Ali Botirovich', 'karim,ali,botir', 'karim'),
  ('КАРИМОВА Зулфия Ботир қизи', 'karim,zulfiya,botir', 'karim,botir'),
  ('G''ulomov Jasur', 'gulom,jasur', 'gulom'),
  ('Ғуломова Нодира', 'gulom,nodira', 'gulom'),
  ('Xasanov Anvar o‘g‘li', 'hasan,anvar', 'hasan,anvar'),
  ('Қодирова Малика', 'kodir,malika', 'kodir'),
  ('Ли Виктория', 'viktoriya', ''),
  ('Ozoda-Sabina 2B', 'ozoda,sab', '')
/*stems*/
) v(x, a, b);
select zz.chk('A1 begona bola — telefon boshqa: rad (Moliya menejeri, Direktor, server)', concat_ws(' ', zz.mv('U_FM','A1','C1',1000,'r1'), zz.mv('U_DIR','A1','C1',1000,'r1'), zz.mv('service','A1','C1',1000,'r1')), '^phone phone phone$');
select zz.chk('A2 telefon bir, oila boshqa — rad; «oiladan chiqarish» belgisi — rad; ko''p bolada turgan raqam — rad', concat_ws(' ', zz.mv('U_FM','A1','B1',1000,'r2'), zz.mv('U_FM','A1','D1',1000,'r2'), zz.mv('U_FM','M1','M2',1000,'r2')), '^surname excluded shared$');
select zz.chk('A3 rad javobida sabab va nima qilish kerakligi yozilgan', zz.as('U_FM', $q$select r ->> 'error' from public.reattribute_avans('A1','C1',1000,'sinov','r3') r$q$), 'faqat aka-uka.*bir xil telefon');
select zz.chk('A4 rad etilganda pul joyida, posbon yozilmagan', zz.cr('A1') || '/' || zz.cr('B1') || '/' || (select count(*) from public.applied_payments), '^1000000/300000/0$');
select zz.chk('A5 izohsiz — rad', zz.mv('U_FM','A1','A2',1000,'r4',' '), '^note-required$');
select zz.chk('A6 Moliya menejeri bor — Direktor o''zi ko''chirmaydi; g''aznachi va kassir — huquq yo''q', concat_ws(' ', zz.mv('U_DIR','A1','A2',1000,'r5'), left(zz.mv('U_TRE','A1','A2',1000,'r5'), 9), left(zz.mv('U_KAS','A1','A2',1000,'r5'), 9)), '^finance-mgr ERR 42501 ERR 42501$');
select zz.chk('A7 Moliya menejeri aka-ukaga (opa-singil, kirill yozuvli kartaga ham) ko''chirdi', zz.mv('U_FM','A1','A2',200000,'r6') || ' ' || zz.mv('U_FM','A1','A3',100000,'r7'), '^true true$');
select zz.chk('A7b summalar', concat_ws('/', zz.cr('A1'), zz.cr('A2'), zz.cr('A3')), '^700000/200000/100000$');
select zz.chk('A8 qayta yuborilsa — takror ko''chmaydi', zz.mv('U_FM','A1','A2',200000,'r6') || ' ' || zz.cr('A2'), '^dup 200000$');
select zz.chk('A9 jurnalda: kimga, izoh, kim bajargan', (select reason || ' # ' || note from public.credit_ledger where "studentId" = 'A1' and delta = -200000), '^reattribute-out → A2 \(sinov izohi\) # aka-ukaga; Sinov Moliya$');
select zz.chk('A10 o''zgarishlar tarixida kim', (select string_agg(distinct coalesce(actor_uid, '-'), ',') from public.change_log where tbl = 'credit_ledger'), 'U_FM');
select zz.chk('A11 ro''yxat (sahifa): faqat aka-ukalar, ruxsat belgisi; begona bola uchun — maslahat', zz.as('U_FM', $q$select (r ->> 'can') || ' ' || (select string_agg(k ->> 'sid', ',' order by k ->> 'sid') from jsonb_array_elements(r -> 'kids') k) || ' ' || coalesce(r ->> 'hint', '-') from public.credit_move_kids('A1') r$q$)
  || ' | ' || zz.as('U_DIR', $q$select (r ->> 'can') || ' ' || jsonb_array_length(r -> 'kids') || ' ' || (r ->> 'hint') from public.credit_move_kids('M1') r$q$), '^true A2,A3 - \| false 0 .*8 tadan ko''p');
select zz.chk('A12 ro''yxat boshqa rollarga yopiq', left(zz.as('U_KAS', $q$select public.credit_move_kids('A1')::text$q$), 9) || ' ' || left(zz.as('U_P1', $q$select public.credit_move_kids('A1')::text$q$), 9), '^ERR 42501 ERR 42501$');
savepoint fm;
update public.users set status = 'blocked' where id = 'U_FM';
select zz.chk('A13 faol Moliya menejeri yo''q — Direktor ko''chira oladi, begona bolaga — baribir yo''q', zz.mv('U_DIR','A1','A2',1000,'r8') || ' ' || zz.mv('U_DIR','A1','C1',1000,'r9'), '^true phone$');
select json_agg(r) as natija from zz.res r \gset
rollback to savepoint fm;
insert into zz.res (name, got, pat, ok) select x.name, x.got, x.pat, x.ok from json_to_recordset(:'natija') x(n int, name text, got text, pat text, ok boolean) where x.name not in (select name from zz.res) order by x.n;   -- natijalar orqaga qaytmaydi
select zz.chk('A14 karta to''g''rilangach (qabulxona) — aka-uka taniladi', zz.as('U_REC', $q$select public.student_private_put('C1', '{"parentPhone2":"998000005001"}')::text$q$) || ' ' || zz.mv('U_DIR','A1','C1',1000,'r10'), '^\{.*\} finance-mgr$');
update public.student_private set "parentPhone2" = null where id = 'C1';
select zz.chk('A15 Moliya menejeri kartani o''zi o''zgartira olmaydi', zz.as('U_FM', $q$with u as (update public.student_private set "parentPhone2" = '998000005001' where id = 'C1' returning 1) select count(*)::text from u$q$), '^(0|ERR 42501.*)$');

-- Kartani o'zi o'zgartirgan (qo'shimcha lavozimi — qabulxona) Moliya menejeri shu bolalar orasida 30 kun ko'chira olmaydi
savepoint own;
insert into public.users (id, email, name, role, status, verified, "extraRoles") values ('U_FM2','f2@example.org','Sinov Moliya 2','finance_mgr','active',true,'[]');
update public.users set "extraRoles" = '["reception"]' where id = 'U_FM';
select zz.chk('A16 lavozimning o''zi to''sqinlik emas; boshqa maydon (manzil) ham', zz.as('U_FM', $q$select public.student_private_put('A2', '{"address":"Sinov ko''cha"}')::text$q$) || zz.mv('U_FM','A1','A2',1000,'o1'), '\}true$');
select zz.chk('A16b telefonni o''zi o''zgartirgan — rad', zz.as('U_FM', $q$select public.student_private_put('A2', '{"parentPhone":"998000005078"}')::text$q$), 'ok');
select zz.chk('A16c … qabul qiluvchi va manba kartasida ham; sababi va muddati aytiladi', zz.mv('U_FM','A1','A2',1000,'o2') || ' ' || zz.as('U_FM', $q$select r ->> 'error' from public.reattribute_avans('A2','A1',1000,'sinov','o3') r$q$),
  '^own-edit .*o''zingiz o''zgartirgansiz.*Boshqa Moliya menejeri.*' || to_char((now() + interval '30 days') at time zone 'Asia/Tashkent', 'DD\.MM\.YYYY'));
select zz.chk('A16d … boshqa aka-ukaga (kartalariga tegmagan) — o''tadi; boshqa Moliya menejeri — hammasini', zz.mv('U_FM','A1','A3',1000,'o4') || ' ' || zz.mv('U_FM2','A1','A2',1000,'o5'), '^true true$');
select zz.chk('A16e … Direktor qoidasi o''zgarmagan', zz.mv('U_DIR','A1','A2',1000,'o6'), '^finance-mgr$');
update public.change_log set at = now() - interval '31 days' where actor_uid = 'U_FM';
select zz.chk('A16f 30 kundan keyin — o''tadi', zz.mv('U_FM','A1','A2',1000,'o7'), '^true$');
select zz.chk('A16g ota-ona F.I.Sh', zz.as('U_FM', $q$select public.student_private_put('A3', '{"motherName":"Karimova Nodira"}')::text$q$), 'ok');
select zz.chk('A16h', zz.mv('U_FM','A1','A3',1000,'o8'), '^own-edit$');
select zz.chk('A16i bola familiyasi', zz.as('U_FM', $q$with u as (update public.students set name = 'Karimova Malika Botirovna' where id = 'A2' returning 1) select count(*)::text from u$q$), '^1$');
select zz.chk('A16j', zz.mv('U_FM','A1','A2',1000,'o9'), '^own-edit$');
select zz.chk('A16k tarixda ism va F.I.Sh qiymatsiz — faqat «o''zgardi»', (select string_agg(distinct changes::text, ' ' order by changes::text) from public.change_log where actor_uid = 'U_FM' and (changes ? 'name' or changes ? 'motherName')), '^\{"motherName": \["\*\*\*", "\*\*\*"\]\} \{"name": \["\*\*\*", "\*\*\*"\]\}$');
select json_agg(r) as natija from zz.res r \gset
rollback to savepoint own;
insert into zz.res (name, got, pat, ok) select x.name, x.got, x.pat, x.ok from json_to_recordset(:'natija') x(n int, name text, got text, pat text, ok boolean) where x.name not in (select name from zz.res) order by x.n;   -- natijalar orqaga qaytmaydi

-- ===== (B) adashib biriktirilgan to'lov =====
select zz.chk('B1 Moliya menejeri — yo''q', left(zz.mv('U_FM','A1','C1',400000,'click_x1'), 9), '^ERR 42501$');
select zz.chk('B2 biriktirilmagan to''lov, to''lovdan ko''p summa, boshqa o''quvchining to''lovi — rad', concat_ws(' ', zz.mv('U_DIR','A1','C1',1000,'click_x2'), zz.mv('U_DIR','A1','C1',500000,'click_x1'), zz.mv('U_DIR','B1','C1',1000,'click_x1')), '^bad-payment bad-payment bad-payment$');
select zz.chk('B3 Direktor to''lov ID''si bilan begona bolaga ham tuzatadi — bir marta', zz.mv('U_DIR','A1','C1',400000,'click_x1') || ' ' || zz.mv('U_DIR','A1','C1',400000,'click_x1') || ' ' || zz.mv('service','A1','C1',1000,'click_x1'), '^true dup dup$');
select zz.chk('B4 pul va jurnal', concat_ws('/', zz.cr('A1'), zz.cr('C1'), (select note from public.credit_ledger where "studentId" = 'A1' and delta = -400000)), '^300000/400000/adashib biriktirilgan to''lov; Sinov Direktor$');

-- ===== (C) farzand bog'lash =====
select zz.chk('C1 telefon mos — darhol', zz.claim('U_P1','A1') || ' ' || zz.st('U_P1','A1') || ' ' || zz.sees('U_P1','A1'), '^true active 1$');
select zz.chk('C2 telefon ikkinchi katakda, izohli — mos', zz.claim('U_P1','A2'), '^true$');
select zz.chk('C3 telefon boshqa — sinf rahbari kutiladi, hech narsa ochilmaydi', zz.claim('U_P2','B1') || ' ' || zz.st('U_P2','B1') || ' ' || zz.sees('U_P2','B1'), '^false\|phone\|curator pending/curator 0$');
select zz.chk('C4 telefonsiz (Google) hisob — sinf rahbari (kurator, eski biriktiruv)', zz.claim('U_P3','C1'), '^false\|phone\|curator$');
select zz.chk('C5 profilga yozilgan, lekin SMS bilan tasdiqlanmagan raqam mos deb olinmaydi; sinfda faol rahbar yo''q — Direktor', zz.claim('U_P4','E1') || ' ' || zz.st('U_P4','E1'), '^false\|phone\|nocurator pending/nocurator$');
select zz.chk('C6 javob matni: kim tasdiqlashi aytiladi', zz.as('U_P2', $q$select public.claim_child('B1', (upper(left(md5('B1'), 11)) || 'A')) ->> 'error'$q$) || zz.as('U_P4', $q$select public.claim_child('E1', (upper(left(md5('E1'), 11)) || 'A')) ->> 'error'$q$), 'sinf rahbari tasdiqlaydi.*Direktor tasdiqlaydi');
select zz.chk('C7 boshqa hisobga bog''langan bola — avvalgidek Direktor (telefon mos bo''lsa ham)', zz.claim('U_P2','A1') || ' ' || zz.st('U_P2','A1'), '^false\|linked pending$');
select zz.chk('C8 kod ko''radigan xodim — avvalgidek Direktor; Direktorning o''zi — darhol', zz.claim('U_REC','E1') || ' ' || zz.claim('U_DIR','E1'), '^false\|staff true$');
delete from public.child_claims where uid = 'U_DIR';

-- ===== (D) sinf rahbari =====
select zz.chk('D1 rahbar faqat o''z sinfi so''rovini ko''radi', zz.as('U_K5A', $q$select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.child_claim_queue()) x$q$) || ' ' || zz.as('U_K6B', $q$select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.child_claim_queue()) x$q$)
  || ' ' || concat_ws('', zz.as('U_K8', 'select public.child_claim_queue()::text'), zz.as('U_FM', 'select public.child_claim_queue()::text'), zz.as('U_P1', 'select public.child_claim_queue()::text')), '^U_P2__B1 U_P3__C1 \[\]\[\]\[\]$');
select zz.chk('D2 maydonlar: faqat kerakli', zz.as('U_K5A', $q$select string_agg(k, ',' order by k) from jsonb_object_keys(public.child_claim_queue() -> 0) k$q$), '^at,child,grade,id,lang,letter,name,phone,role,why$');
select zz.chk('D3 ism, telefon, bola, sabab; tasdiqlanmagan raqam ko''rsatilmaydi', zz.as('U_K5A', $q$select concat_ws('|', x ->> 'name', x ->> 'phone', x ->> 'child', x ->> 'why') from jsonb_array_elements(public.child_claim_queue()) x$q$) || ' ' || zz.as('U_K6B', $q$select concat_ws('|', x ->> 'phone', x ->> 'why') from jsonb_array_elements(public.child_claim_queue()) x$q$), '^Sinov Ota Boshqa\|998000005099\|Rahimov Jasur\|other \|no_phone$');
select zz.chk('D4 rahbar jadvalni to''g''ridan-to''g''ri o''qiy olmaydi (kod, boshqa bog''lanishlar)', zz.as('U_K5A', 'select count(*)::text from public.child_claims') || zz.as('U_K5A', 'select count(*)::text from public.student_private') , '^00$');
select zz.chk('D5 begona sinf rahbari, sobiq rahbar, ota-ona, moliya — hal qila olmaydi; Direktor navbatidagi so''rovni rahbar ham', concat_ws(' ', left(zz.dec('U_K6B','U_P2__B1',true),9), left(zz.dec('U_K8','U_P4__E1',true),9), left(zz.dec('U_P2','U_P2__B1',true),9), left(zz.dec('U_FM','U_P2__B1',true),9), left(zz.dec('U_K5A','U_P2__A1',true),9)), '^(ERR 42501 ?){5}$');
select zz.chk('D6 Direktorga: qaysi so''rovni qaysi rahbar ko''radi (rahbarsizi ro''yxatda yo''q)', zz.as('U_DIR', $q$select string_agg((x ->> 'id') || ':' || (x -> 'curators' ->> 0), ',' order by x ->> 'id') from jsonb_array_elements(public.child_claim_queue()) x$q$), '^U_P2__B1:Sinov Rahbar 5A,U_P3__C1:Sinov Kurator 6B$');
select zz.chk('D7 rahbar tasdiqladi', zz.dec('U_K5A','U_P2__B1',true), '^active$');
select zz.chk('D7b endi ko''radi, kim tasdiqlagani yozilgan', zz.st('U_P2','B1') || ' ' || zz.sees('U_P2','B1'), '^active/curator/U_K5A 1$');
select zz.chk('D8 ikkinchi bosish — «ko''rib chiqilgan» (xato emas); navbat bo''sh', zz.dec('U_K5A','U_P2__B1',true) || ' ' || zz.as('U_K5A', 'select public.child_claim_queue()::text'), '^not_pending \[\]$');
select zz.chk('D9 kurator rad etdi — hech narsa ochilmaydi, natija ota-onaga ko''rinadi', zz.dec('U_K6B','U_P3__C1',false), '^rejected$');
select zz.chk('D9b', zz.st('U_P3','C1') || ' ' || zz.sees('U_P3','C1') || ' ' || zz.as('U_P3', $q$select string_agg(status, ',') from public.child_claims$q$), '^rejected/curator/U_K6B 0 rejected$');
select zz.chk('D10 rad etilgandan keyin yana so''rash mumkin, lekin 30 kunda 3 marta', zz.claim('U_P3','C1'), '^false\|phone\|curator$');
select zz.dec('U_K6B','U_P3__C1',false) \g /dev/null
select zz.chk('D10b uchinchisi', zz.claim('U_P3','C1') || ' ' || zz.st('U_P3','C1'), '^false\|phone\|curator pending/curator$');
select zz.dec('U_K6B','U_P3__C1',false) \g /dev/null
select zz.chk('D10c to''rtinchisi — chegara (qator o''chirib yuborilsa ham)', zz.claim('U_P3','C1') || ' ' || zz.as('U_P3', $q$with d as (delete from public.child_claims where uid = 'U_P3' returning 1) select count(*)::text from d$q$), '^false\|too_many 1$');
select zz.chk('D10d', zz.claim('U_P3','C1') || ' ' || zz.st('U_P3','C1'), '^false\|too_many -$');
select zz.chk('D11 bir hisobda ko''pi bilan 5 ta kutilayotgan', (select string_agg(zz.claim('U_P5', 'M' || g), ' ' order by g) from generate_series(1, 5) g), '^(false\|phone\|nocurator ?){5}$');
select zz.chk('D11b oltinchisi yozilmaydi', zz.claim('U_P5','M6') || ' ' || zz.st('U_P5','M6'), '^false\|too_many -$');
-- karta to'g'rilansa — kodni qayta kiritish bilan darhol ulanadi
select zz.claim('U_P4','C1') \g /dev/null
update public.student_private set "parentPhone2" = '998000005099' where id = 'C1';
select zz.claim('U_P7','C1') \g /dev/null
update public.users set phone = null where id = 'U_P2';
update public.users set phone = '998000005099', email = '998000005099@phone.example.org' where id = 'U_P7';
select zz.chk('D12 telefon mos bo''lgach kod qayta kiritilsa — darhol faol', zz.st('U_P7','C1') || ' ' || zz.claim('U_P7','C1'), '^pending/curator true$');
select zz.chk('D12b', zz.st('U_P7','C1'), '^active$');
select zz.chk('D13 shu orada bola boshqa hisobga bog''landi — rahbar emas, Direktor hal qiladi', zz.st('U_P4','C1') || ' ' || zz.dec('U_K6B','U_P4__C1',true), '^pending/curator director$');
select zz.chk('D13b so''rov Direktor navbatida, Direktor tasdiqlaydi', zz.st('U_P4','C1') || ' ' || zz.dec('U_DIR','U_P4__C1',true), '^pending active$');
select zz.chk('D14 rahbarsiz sinf: rahbar tayinlangach u ham ko''radi; o''z hisobidagi so''rovni o''zi tasdiqlamaydi', zz.as('U_DIR', $q$select public.class_supervisor_set('uz-7-A', null, 'U_K5A') ->> 'ok'$q$) || ' ' || zz.as('U_K5A', $q$select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.child_claim_queue()) x$q$), '^true U_P4__E1$');
insert into public.child_claims (id, uid, "studentId", code, status, review) values ('U_K5A__E1','U_K5A','E1',(select code from public.student_codes where id = 'E1'),'pending','curator');
select zz.chk('D14b', zz.as('U_K5A', $q$select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.child_claim_queue()) x$q$) || ' ' || left(zz.dec('U_K5A','U_K5A__E1',true),9), '^U_P4__E1 ERR 42501$');
select zz.chk('D15 Direktor rahbar navbatidagi so''rovni ham hal qila oladi (eski sahifa ham shu funksiya bilan)', zz.dec('U_DIR','U_P4__E1',false), '^rejected$');
select zz.chk('D15b', zz.st('U_P4','E1'), '^rejected/nocurator/U_DIR$');
update public.users set role = 'reception' where id = 'U_P5';
insert into public.child_claims (id, uid, "studentId", code, status, review) values ('U_P5__B1','U_P5','B1',(select code from public.student_codes where id = 'B1'),'pending','curator');
select zz.chk('D16 kod ko''radigan xodimga aylangan hisob so''rovi rahbarda ko''rinmaydi — Direktorda', zz.as('U_K5A', 'select public.child_claim_queue()::text') || ' ' || zz.dec('U_DIR','U_P5__B1',true), '^\[\] active$');
insert into public.child_claims (id, uid, "studentId", code, status) values ('U_P6__A3','U_P6','A3','X','pending'), ('U_P6__D1','U_P6','D1',null,'active');
select zz.chk('D17 eski so''rov (belgisiz) — Direktorda, rad etilsa avvalgidek o''chadi; eski faol bog''lanish (kodsiz) ishlayveradi', zz.dec('U_DIR','U_P6__A3',false) || ' ' || zz.sees('U_P6','D1'), '^rejected 1$');
select zz.chk('D17b', zz.st('U_P6','A3'), '^-$');
select zz.chk('D18 mehmon (anon) uchun yopiq; ichki yordamchilar hech kimga ochiq emas', concat_ws(' ', has_function_privilege('anon','public.child_claim_queue()','execute'), has_function_privilege('anon','public.credit_move_kids(text)','execute'), has_function_privilege('authenticated','app.card_phones(text)','execute'), has_function_privilege('authenticated','app.curator_claims()','execute'), has_function_privilege('authenticated','app.account_phone(text)','execute')), '^f f f f f$');

\echo
select case when ok then 'PASS ' || name else 'FAIL ' || name || '  (olindi: ' || got || ' ; kutilgan: ' || pat || ')' end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
