-- =====================================================================
-- test-audit-12-c1.sql — audit 2026-12-17 (C1 — maosh) tuzatishlari sinovi:
--   (R3-1 / R1a-1) app.salary_owed = app.salary_carry: qirqilgan to'lanadigan (O1), o'tish oyidan oldingi tasdiqlangan vedomost (O2),
--           vedomostda qatori yo'q tasdiqlangan oy to'lovi ikki marta ayirilmaydi (O3), eskirgan birinchi carryIn (O4), 6710 ochilish
--           qoldig'i (O5); davr surati va kassa oyi tekshiruvi shu sondan;
--   (R1a-2) to'lov chegarasi ikki tomonlama: oldingi oy qayta ochilganda keyingi oy maoshi beriladi (P1), oldingi oyga keyin qo'shilgan
--           bonus beriladi (P2), qayta ochilgan keyingi oy to'lovi oldingi oyni yopgan bo'lsa — oldingi oyga berilmaydi (P3, himoya saqlangan);
--   (R8-1)  bir xodimning ikki oyi parallel to'lansa ikkinchisi birinchisini kutadi va jami qoldiq bilan cheklanadi (R8 — alohida seanslar,
--           test-audit-12-c1-race.sh);
--   (R3-2)  qayta ochilgan oy qayta yuborilganda tuzatilmagan xodim — oxirgi tasdiqlangan qiymatda (K1), aniq tuzatish va qaytarilgan xodim
--           (K2), olib tashlash (K3), tasdiqlangan nusxa (K4), bu relizdan oldin tasdiqlangan oy (K5);
--   (R3-4 / R1a-3) HR o'z kartasining maosh / davomat maydonlarini o'zgartirmaydi (H1–H6), Kamera ID takrorlanmaydi (H7, H8);
--   (R3-5)  maosh qoldig'i bor xodim kartasini HR o'chirmaydi, payroll_key_info qoldiqni ko'rsatadi (D1–D3);
--   (R6-4)  bosh kitob JShDS yozuvi muhrlangan payroll_lines.pit dan — tasdiqdan keyin ozod qilinsa ham o'zgarmaydi (G1, G2).
--   Har chaqiruv haqiqiy rol bilan (authenticated + JWT sub) — RLS va GRANT haqiqiy. Sana — sinov soati (app.fin_clock; faqat fx_* / sinov /
--   test nomli bazada): bugun 2026-12-10, o'tish oyi 2026-09. Yangi ustunlar (kept, inputs) to_jsonb orqali, yangi jadval (payroll_approved) zz.q orqali o'qiladi — eski
--   zanjirda sinov yiqilmay FAIL ko'rsatadi. Har bo'lim savepoint ichida; qiymat \gset bilan olinadi, tekshiruv savepoint qaytarilgach.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin, migration/ papkasidan:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && (cd migration && psql -d sinov -X -f test-audit-12-c1.sql)
--   Hamma narsa (R8 poyga urug'idan tashqari — u o'zini o'zi tozalaydi) BITTA tranzaksiyada va oxirida ROLLBACK. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\set kutilgan 27
do $g0$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-audit-12-c1.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g0$;
-- (R8-1) poyga — alohida psql seanslari (urug' COMMIT qilinadi va o'chiriladi); asosiy tranzaksiyadan OLDIN
\set zz_race `f=test-audit-12-c1-race.sh; [ -f "$f" ] || f=migration/test-audit-12-c1-race.sh; [ -f "$f" ] || { echo "TOPILMADI: test-audit-12-c1-race.sh"; exit 0; }; bash "$f" :'HOST' :'PORT' :'USER' :'DBNAME' 2>&1 | tail -1`
begin;
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, verified, "extraRoles", "staffRefType", "staffRefId") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active',true,'[]',null,null),
  ('U_HR','h@example.org','Sinov Kadrlar','hr','active',true,'[]','staff','s_hr'),
  ('U_HR2','h2@example.org','Sinov Kadrlar Ikki','hr','active',true,'[]',null,null),
  ('U_HR3','h3@example.org','Sinov Kadrlar Uch','hr','active',true,'[]','staff','s_hr3'),
  ('U_FM','f@example.org','Sinov Moliyachi','finance_mgr','active',true,'[]',null,null),
  ('U_KAS','k@example.org','Sinov Kassir','kassir','active',true,'[]',null,null),
  ('U_ACC','b@example.org','Sinov Buxgalter','accountant','active',true,'[]',null,null)
on conflict (id) do update set role = excluded.role, status = excluded.status, name = excluded.name,
  "staffRefType" = excluded."staffRefType", "staffRefId" = excluded."staffRefId";
insert into public.teachers (id, "teacherId", name, "userUid", "cameraId", "baseSalary", languages) values
  ('t1','IQT-901','Sinov Oqituvchi Bir',null,'CAM-T1',3000000,'[]'),
  ('t_hr2','IQT-902','Sinov Kadrlar Ikki (o''qituvchi kartasi)','U_HR2','CAM-T2',4000000,'["en"]');
insert into public.staff (id, "staffId", name, "userUid", salary, position, phone, "cameraId", "workStart", "workEnd", "flexibleHours") values
  ('s1','IQX-901','Sinov Xodim Bir',null,'3000000','Qorovul','998000000001','CAM-901','08:00','17:00',''),
  ('s2','IQX-902','Sinov Xodim Ikki',null,'2000000','Farrosh','998000000002','CAM-902','08:00','17:00',''),
  ('s_hr','IQX-903','Sinov Kadrlar Kartasi',null,'4 000 000','HR menejer','998000000003','CAM-903','08:00','17:00',''),
  ('s4','IQX-904','Sinov Xodim To''rt',null,'1500000','Oshpaz','998000000004','CAM-904','08:00','17:00','');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-09')
  on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into app.fin_clock (id, t) values (1, '2026-12-10 10:00+05') on conflict (id) do update set t = excluded.t;
set local session_replication_role = origin;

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
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text;
begin
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  return coalesce(r, '<null>');
end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
-- maosh yozuvi (id, maosh ID, oy, berilgan, sana) — SQL matni (zz.as ichida bajariladi)
create or replace function zz.sp(p_id text, p_tid text, p_month text, p_paid numeric, p_date text) returns text language sql as $$
  select format($f$with x as (insert into public.salary_payments (id, "teacherId", month, gross, advance, deduction, "subBonus", net, paid, date)
                    values (%L, %L, %L, 0, 0, 0, 0, 0, %s, %L) returning id) select id from x$f$, p_id, p_tid, p_month, p_paid, p_date) $$;
-- tartib (egasi, 2026-12-24): HR yuboradi → kassir tayyorlaydi → Moliya menejeri → Direktor
create or replace function zz.submit(p_month text, p_lines text) returns text language plpgsql as $$
begin
  perform zz.as('U_HR', format($q$select public.payroll_hr_send(%L, null)::text$q$, p_month));
  return zz.as('U_KAS', format($q$select public.payroll_submit(%L, %L::jsonb, null)::text$q$, p_month, p_lines));
end $$;
create or replace function zz.approve(p_month text, p_uid text default 'U_DIR') returns text language plpgsql as $$
begin
  perform zz.as('U_FM', format($q$select public.payroll_decide(%L, true, null)::text$q$, p_month));
  return zz.as(p_uid, format($q$select public.payroll_decide(%L, true, null) ->> 'status'$q$, p_month));
end $$;
create or replace function zz.reopen(p_month text) returns text language sql as $$
  select zz.as('U_DIR', format($q$select public.payroll_reopen(%L, 'Sinov: qayta ochildi') ->> 'status'$q$, p_month)) $$;
create or replace function zz.owed(p_month text) returns text language sql as $$
  select coalesce(string_agg(o."personId" || '@' || o.month || ' due=' || trim_scale(o.due), '; ' order by o."personId"), '(yo''q)') from app.salary_owed(p_month) o $$;
-- vedomost qatori: maosh/ushlanma/o'rinbosarlik/kept (yangi ustun — to_jsonb orqali, eski zanjirda <null>)
create or replace function zz.ln(p_month text, p_pid text) returns text language sql as $$
  select coalesce((select trim_scale(l.gross) || '/' || trim_scale(l.deduction) || '/' || trim_scale(l."subBonus") || '/' || coalesce(to_jsonb(l) ->> 'kept', '<null>')
                     from public.payroll_lines l where l."runId" = p_month and l."personId" = p_pid), '(qator yo''q)') $$;
-- bosh kitob qoldig'i (Dt − Kt) shu kungacha, hisobvaraq regexp bo'yicha
create or replace function zz.bal(p_to date, p_re text) returns text language sql as $$
  select coalesce(string_agg(account || '=' || trim_scale(b), ' ' order by account), '-')
    from (select l.account, sum(l.debit - l.credit) as b from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where e.day <= p_to and l.account ~ p_re group by 1 having sum(l.debit - l.credit) <> 0) x $$;

-- ===================== (R3-1 / R1a-1) app.salary_owed = app.salary_carry =====================
-- O1: sentyabr — avans 2 500 000, maosh 3 000 000, ushlanma 1 500 000 → o'z qarzi −1 000 000, to'lanadigan 0 ga qirqilgan; oktyabr — oldingi
--   qoldiq −1 000 000, to'lanadigan 2 000 000 to'liq berildi. Haqiqiy qoldiq 0 (avval qirqilgan oy «qarz» 1 000 000 qoldirardi).
savepoint o1;
select zz.as('U_FM', $q$with x as (insert into public.staff_advances (id, "teacherId", "teacherName", amount, month, date) values ('o1_adv','IQX-901','Sinov',2500000,'2026-09','2026-09-10') returning id) select id from x$q$)
  || '|' || (zz.js(zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3000000,"deduction":1500000}]')) ->> 'payable') || '|' || zz.approve('2026-09')
  || '|' || (zz.js(zz.submit('2026-10', '[{"personType":"staff","personId":"IQX-901","gross":3000000}]')) ->> 'payable') || '|' || zz.approve('2026-10') as o1a \gset
select zz.as('U_KAS', zz.sp('o1_p10', 'IQX-901', '2026-10', 2000000, '2026-11-05')) as o1b \gset
select zz.owed('2026-10') || ' | ' || coalesce(app.fin_snapshot_data('2026-10-31') -> 'totals' ->> 'salaryPayable', '-') || ' | ' || app.salary_carry('IQX-901', '2026-11') as o1c \gset
rollback to savepoint o1;
select zz.chk('O1 qirqilgan oy (to''lanadigan 0, o''z qarzi −1 000 000): keyingi oy to''liq berilgach qarz 0 — surat ham 0 (avval 1 000 000)',
  :'o1a' || ' ' || :'o1b' || ' | ' || :'o1c', '^o1_adv\|0\|approved\|2000000\|approved o1_p10 \| IQX-901@2026-10 due=0 \| 0 \| 0$');
-- O2: o'tish oyi hali belgilanmagan; noyabr vedomosti sinov sifatida tasdiqlangan (ushlanma 200 000), lekin noyabr eski tartibda (yozuvdan)
--   to'langan: IQX-901 — 3 000 000 (ushlanma kechirilgan), IQX-902 — 1 000 000 (vedomostda yo'q). Keyin o'tish oyi 2026-12, dekabr to'liq
--   to'langan. Qoldiq 0 va 0 (avval −200 000 va −1 000 000: o'tish oyidan oldingi tasdiqlangan oy tasdiq tartibidagidek sanalardi).
savepoint o2;
set local session_replication_role = replica;
update public.config set "payrollApprovalFrom" = null where id = 'finance';
set local session_replication_role = origin;
select (zz.js(zz.submit('2026-11', '[{"personType":"staff","personId":"IQX-901","gross":3000000,"deduction":200000}]')) ->> 'payable') || '|' || zz.approve('2026-11', 'U_DIR')
  || '|' || zz.as('U_DIR', $q$with x as (insert into public.salary_payments (id, "teacherId", month, gross, advance, deduction, "subBonus", net, paid, date)
       values ('o2_11a','IQX-901','2026-11',3000000,0,0,0,3000000,3000000,'2026-12-03'), ('o2_11b','IQX-902','2026-11',1000000,0,0,0,1000000,1000000,'2026-12-03') returning id) select string_agg(id, ',') from x$q$)
  || '|' || zz.as('U_DIR', $q$with x as (update public.config set "payrollApprovalFrom" = '2026-12' where id = 'finance' returning "payrollApprovalFrom") select "payrollApprovalFrom" from x$q$) as o2a \gset
update app.fin_clock set t = '2027-01-02 10:00+05' where id = 1;
select (zz.js(zz.submit('2026-12', '[{"personType":"staff","personId":"IQX-901","gross":3000000},{"personType":"staff","personId":"IQX-902","gross":2000000}]')) ->> 'payable')
  || '|' || zz.approve('2026-12') || '|' || zz.as('U_KAS', zz.sp('o2_12a', 'IQX-901', '2026-12', 3000000, '2027-01-02')) || '|' || zz.as('U_KAS', zz.sp('o2_12b', 'IQX-902', '2026-12', 2000000, '2027-01-02')) as o2b \gset
select zz.owed('2026-12') || ' | ' || coalesce(app.fin_snapshot_data('2026-12-31') -> 'totals' ->> 'salaryPayable', '-') || ' | '
  || app.salary_carry('IQX-901', '2027-01') || '/' || app.salary_carry('IQX-902', '2027-01') as o2c \gset
rollback to savepoint o2;
select zz.chk('O2 o''tish oyidan oldingi tasdiqlangan (sinov) vedomost — eski tartibdagi oy: qarz salary_carry bilan bir xil (0 / 0), surat 0 (avval −1 200 000)',
  :'o2a' || ' ' || :'o2b' || ' | ' || :'o2c', '^2800000\|approved\|o2_11a,o2_11b\|2026-12 5000000\|approved\|o2_12a\|o2_12b \| IQX-901@2026-12 due=0; IQX-902@2026-12 due=0 \| 0 \| 0/0$');
-- O3: sentyabr tasdiqlangan oyda IQX-902 ning vedomost qatori yo'q (oy qayta ochilib, xodim olib tashlangan — holat to'g'ridan-to'g'ri),
--   lekin unga 2 000 000 berilgan; oktyabr — oldingi qoldiq −2 000 000, maosh 3 000 000, to'lanadigan 1 000 000 berildi. Qoldiq 0 (avval
--   −2 000 000: berilgan pul birinchi qator carryIn'ida ham, alohida «ex» sifatida ham ayirilardi).
savepoint o3;
select (zz.js(zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3000000},{"personType":"staff","personId":"IQX-902","gross":2000000}]')) ->> 'count')
  || '|' || zz.approve('2026-09') || '|' || zz.as('U_KAS', zz.sp('o3_p9', 'IQX-902', '2026-09', 2000000, '2026-10-02')) as o3a \gset
set local session_replication_role = replica;
delete from public.payroll_lines where "runId" = '2026-09' and "personId" = 'IQX-902';
set local session_replication_role = origin;
select (zz.js(zz.submit('2026-10', '[{"personType":"staff","personId":"IQX-902","gross":3000000}]')) ->> 'payable') || '|' || zz.approve('2026-10')
  || '|' || zz.as('U_KAS', zz.sp('o3_p10', 'IQX-902', '2026-10', 1000000, '2026-11-02')) as o3b \gset
select zz.owed('2026-10') || ' | ' || app.salary_carry('IQX-902', '2026-11') as o3c \gset
rollback to savepoint o3;
select zz.chk('O3 tasdiqlangan oyda qatori yo''q xodimga berilgani bir marta ayiriladi: IQX-902 qarzi 0 (avval −2 000 000); IQX-901 sentyabri to''lanmagan — 3 000 000',
  :'o3a' || ' ' || :'o3b' || ' | ' || :'o3c', '^2\|approved\|o3_p9 1000000\|approved\|o3_p10 \| IQX-901@2026-09 due=3000000; IQX-902@2026-10 due=0 \| 0$');
-- O4: o'tish oyi 2026-10; sentyabr (eski tartib) 3 000 000 to'lanmagan — oktyabr vedomostida oldingi qoldiq 3 000 000 (to'lanadigan 6 000 000).
--   Keyin Direktor sentyabr qarzini sentyabr oyi bilan berdi, kassir oktyabrning o'zini (3 000 000). Qoldiq 0 (avval 3 000 000 — muhrlangan
--   birinchi carryIn eskirgan).
savepoint o4;
set local session_replication_role = replica;
update public.config set "payrollApprovalFrom" = '2026-10' where id = 'finance';
insert into public.salary_payments (id, "teacherId", month, gross, advance, deduction, "subBonus", net, paid, date)
  values ('o4_acc','IQX-901','2026-09',3000000,0,0,0,3000000,0,'2026-09-30');
set local session_replication_role = origin;
select (zz.js(zz.submit('2026-10', '[{"personType":"staff","personId":"IQX-901","gross":3000000}]')) ->> 'payable') || '|' || zz.approve('2026-10')
  || '|' || zz.as('U_DIR', $q$with x as (insert into public.salary_payments (id, "teacherId", month, gross, advance, deduction, "subBonus", net, paid, date)
       values ('o4_dir','IQX-901','2026-09',3000000,0,0,0,3000000,3000000,'2026-11-03') returning id) select id from x$q$)
  || '|' || zz.as('U_KAS', zz.sp('o4_p10', 'IQX-901', '2026-10', 3000000, '2026-11-04')) as o4a \gset
select zz.owed('2026-10') || ' | ' || app.salary_carry('IQX-901', '2026-11') as o4b \gset
rollback to savepoint o4;
select zz.chk('O4 eski oy qarzi keyin (Direktor) to''langan — eskirgan birinchi carryIn yana sanalmaydi: qarz 0 (avval 3 000 000)',
  :'o4a' || ' | ' || :'o4b', '^6000000\|approved\|o4_dir\|o4_p10 \| IQX-901@2026-10 due=0 \| 0$');
-- O5: 6710 ochilish qoldig'i (yil yakuni surati → bosh kitob): oktyabr qirqilgan (avans 2 000 000 > maosh 1 500 000), noyabr to'liq berilgan —
--   to'lanmagan ish haqi yo'q (avval 6710 Kt 500 000 «To'lanmagan ish haqi» yozilardi).
savepoint o5;
set local session_replication_role = replica;
insert into public.teachers (id, "teacherId", name) values ('t801', 'IQT-801', 'Sinov Oqituvchi Sakkiz');
insert into public.staff_advances (id, "teacherId", "teacherName", amount, month, date) values ('o5_adv', 'IQT-801', 'Sinov', 2000000, '2026-10', '2026-10-15');
set local session_replication_role = origin;
select (zz.js(zz.submit('2026-10', '[{"personType":"teacher","personId":"IQT-801","gross":1500000}]')) ->> 'payable') || '|' || zz.approve('2026-10')
  || '|' || (zz.js(zz.submit('2026-11', '[{"personType":"teacher","personId":"IQT-801","gross":3000000}]')) ->> 'payable') || '|' || zz.approve('2026-11')
  || '|' || zz.as('U_KAS', zz.sp('o5_nov', 'IQT-801', '2026-11', 2500000, '2026-12-05')) as o5a \gset
update app.fin_clock set t = '2027-01-04 08:30+05' where id = 1;
select zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31"}') ->> 'id'$q$) || '|' || zz.as('U_ACC', $q$select public.fin_gl_opening_build('{}') ->> 'ok'$q$) as o5b \gset
select coalesce((select string_agg('Dt=' || trim_scale(l.debit) || ' Kt=' || trim_scale(l.credit), '; ') from public.gl_opening_lines l where l.account = '6710'), '6710 yo''q')
  || ' | ' || coalesce((select payload -> 'totals' ->> 'salaryPayable' from public.fin_snapshots where id = 'fs_20261231_1'), '-') as o5c \gset
rollback to savepoint o5;
select zz.chk('O5 yil yakuni surati va 6710 ochilish qoldig''i: to''lanmagan ish haqi yo''q (avval Kt 500 000)',
  :'o5a' || ' ' || :'o5b' || ' | ' || :'o5c', '^0\|approved\|2500000\|approved\|o5_nov fs_20261231_1\|true \| 6710 yo''q \| 0$');

-- ===================== (R1a-2) to'lov chegarasi ikki tomonlama =====================
-- P1: sentyabr to'liq berilgan, oktyabr tasdiqlangan; Direktor sentyabrni qayta ochdi — oktyabr maoshi beriladi (avval «berish mumkin: 0»),
--   ortig'i yo'q; sentyabr (o'zgarishsiz) qayta tasdiqlangach unga ham ortiqcha berilmaydi.
savepoint p1;
set local session_replication_role = replica;
insert into public.teachers (id, "teacherId", name) values ('t803', 'IQT-803', 'Sinov Uch');
set local session_replication_role = origin;
select (zz.js(zz.submit('2026-09', '[{"personType":"teacher","personId":"IQT-803","gross":2000000}]')) ->> 'payable') || '|' || zz.approve('2026-09')
  || '|' || zz.as('U_KAS', zz.sp('p1_s9', 'IQT-803', '2026-09', 2000000, '2026-10-03'))
  || '|' || (zz.js(zz.submit('2026-10', '[{"personType":"teacher","personId":"IQT-803","gross":2000000}]')) ->> 'payable') || '|' || zz.approve('2026-10')
  || '|' || zz.reopen('2026-09') as p1a \gset
select zz.as('U_KAS', zz.sp('p1_o10', 'IQT-803', '2026-10', 2000000, '2026-11-03')) as p1b \gset
select zz.as('U_KAS', zz.sp('p1_o10b', 'IQT-803', '2026-10', 1, '2026-11-03')) as p1c \gset
select (zz.js(zz.submit('2026-09', '[{"personType":"teacher","personId":"IQT-803","gross":2000000}]')) ->> 'payable') || '|' || zz.approve('2026-09')
  || '|' || zz.as('U_KAS', zz.sp('p1_s9b', 'IQT-803', '2026-09', 1, '2026-11-04')) as p1d \gset
select app.salary_carry('IQT-803', '2026-11')::text as p1e \gset
rollback to savepoint p1;
select zz.chk('P1 oldingi oy (sentyabr) qayta ochilgan paytda keyingi oy (oktyabr) maoshi beriladi; ortig''i — yo''q; sentyabr qayta tasdiqlangach unga ham ortiqcha yo''q, qoldiq 0',
  :'p1a' || ' | ' || :'p1b' || ' | ' || :'p1c' || ' | ' || :'p1d' || ' | ' || :'p1e',
  '^2000000\|approved\|p1_s9\|2000000\|approved\|returned \| p1_o10 \| ERR 23514 .*berish mumkin: 0 .* \| 2000000\|approved\|ERR 23514 .*berish mumkin: 0 .* \| 0$');
-- P2: oktyabr va noyabr berilgan; Direktor oktyabrni qayta ochdi — unutilgan bonus (o'rinbosarlik 500 000) qo'shilib qayta tasdiqlandi:
--   500 000 beriladi (avval «berish mumkin: 0» — noyabr to'lovi oktyabrdan ayirilardi), ortig'i yo'q, qoldiq 0.
savepoint p2;
set local session_replication_role = replica;
insert into public.teachers (id, "teacherId", name) values ('t804', 'IQT-804', 'Sinov To''rt');
set local session_replication_role = origin;
select (zz.js(zz.submit('2026-10', '[{"personType":"teacher","personId":"IQT-804","gross":2000000}]')) ->> 'payable') || '|' || zz.approve('2026-10')
  || '|' || zz.as('U_KAS', zz.sp('p2_oct', 'IQT-804', '2026-10', 2000000, '2026-11-03'))
  || '|' || (zz.js(zz.submit('2026-11', '[{"personType":"teacher","personId":"IQT-804","gross":2000000}]')) ->> 'payable') || '|' || zz.approve('2026-11')
  || '|' || zz.as('U_KAS', zz.sp('p2_nov', 'IQT-804', '2026-11', 2000000, '2026-12-03'))
  || '|' || zz.reopen('2026-10')
  || '|' || (zz.js(zz.submit('2026-10', '[{"personType":"teacher","personId":"IQT-804","gross":2000000,"subBonus":500000,"correct":true}]')) ->> 'payable') || '|' || zz.approve('2026-10') as p2a \gset
select zz.as('U_KAS', zz.sp('p2_top', 'IQT-804', '2026-10', 500000, '2026-12-08')) || ' | ' || zz.as('U_KAS', zz.sp('p2_more', 'IQT-804', '2026-10', 1, '2026-12-08')) as p2b \gset
select app.salary_carry('IQT-804', '2026-12')::text as p2c \gset
rollback to savepoint p2;
select zz.chk('P2 oldingi oyga keyin qo''shilgan bonus (top-up) beriladi — 500 000; ortig''i yo''q; qoldiq 0 (avval rad, qoldiq 500 000 osilib qolardi)',
  :'p2a' || ' | ' || :'p2b' || ' | ' || :'p2c', '^2000000\|approved\|p2_oct\|2000000\|approved\|p2_nov\|returned\|2500000\|approved \| p2_top \| ERR 23514 .*berish mumkin: 0 .* \| 0$');
-- P3: (himoya saqlangan) mart 600 000 berilgan, aprel tasdiqlangan (to'lanmagan), may (aprel qoldig'i bilan 2 400 000) to'liq berilgan;
--   Direktor mayni qayta ochdi — aprelga berilmaydi (may to'lovi aprelni yopgan; qayta ochilgan oy o'z hisobidan ortiq berilgani ayiriladi).
savepoint p3;
set local session_replication_role = replica;
insert into public.staff (id, "staffId", name) values ('s16', 'IQX-916', 'Sinov Xodim O''n Olti');
set local session_replication_role = origin;
update app.fin_clock set t = '2027-06-10 10:00+05' where id = 1;
select (zz.js(zz.submit('2027-03', '[{"personType":"staff","personId":"IQX-916","gross":1000000}]')) ->> 'ok') || '|' || zz.approve('2027-03')
  || '|' || zz.as('U_KAS', zz.sp('p3_mar', 'IQX-916', '2027-03', 600000, '2027-04-05'))
  || '|' || (zz.js(zz.submit('2027-04', '[{"personType":"staff","personId":"IQX-916","gross":1000000}]')) ->> 'payable') || '|' || zz.approve('2027-04')
  || '|' || (zz.js(zz.submit('2027-05', '[{"personType":"staff","personId":"IQX-916","gross":1000000}]')) ->> 'payable') || '|' || zz.approve('2027-05')
  || '|' || zz.as('U_KAS', zz.sp('p3_may', 'IQX-916', '2027-05', 2400000, '2027-06-05')) || '|' || zz.reopen('2027-05') as p3a \gset
select zz.as('U_KAS', zz.sp('p3_apr', 'IQX-916', '2027-04', 1400000, '2027-06-06')) || ' | ' || zz.as('U_KAS', zz.sp('p3_apr1', 'IQX-916', '2027-04', 1, '2027-06-06')) as p3b \gset
rollback to savepoint p3;
select zz.chk('P3 qayta ochilgan keyingi oy (may) to''lovi aprelni yopgan — aprelga berilmaydi (ikki marta to''lash yo''q)',
  :'p3a' || ' | ' || :'p3b', '^true\|approved\|p3_mar\|1400000\|approved\|2400000\|approved\|p3_may\|returned \| ERR 23514 .*berish mumkin: 0 .* \| ERR 23514 .*berish mumkin: 0 ');

-- ===================== (R8-1) poyga: bir xodim, ikki oy, parallel =====================
select zz.chk('R8 bir xodimning ikki oyi parallel: B (fevral) A (yanvar) tugashini kutadi va jami qoldiq bilan rad etiladi — jami 1 000 000 (avval 3 000 000, ikki baravar)',
  :'zz_race', '^A=sp_r8_a B=ERR .*berish mumkin: 1000000 .* jami=1000000$');

-- ===================== (R3-2) qayta ochilgan oy: tuzatilmagan xodim — oxirgi tasdiqlangan qiymatda =====================
-- K1: sentyabr (IQX-901, 3 000 000) tasdiqlangan va berilgan, oktyabr ham; noyabrda HR kartadagi oylikni 3 300 000 qildi. Dekabrda Direktor
--   sentyabrni unutilgan IQX-902 uchun qayta ochdi; sahifa (eski — belgisiz) IQX-901 ni bugungi kartadan 3 300 000 bilan yubordi. IQX-901
--   tasdiqlangan 3 000 000 da qoladi (kept), IQX-902 qo'shiladi; keyingi oy qoldig'i 0 (avval +300 000 jim to'lanardi).
savepoint k1;
select (zz.js(zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3000000,"inputs":{"salary":3000000}}]')) ->> 'payable') || '|' || zz.approve('2026-09')
  || '|' || zz.as('U_KAS', zz.sp('k1_p9', 'IQX-901', '2026-09', 3000000, '2026-10-02'))
  || '|' || (zz.js(zz.submit('2026-10', '[{"personType":"staff","personId":"IQX-901","gross":3000000}]')) ->> 'payable') || '|' || zz.approve('2026-10')
  || '|' || zz.as('U_KAS', zz.sp('k1_p10', 'IQX-901', '2026-10', 3000000, '2026-11-02'))
  || '|' || zz.as('U_HR', $q$with x as (update public.staff set salary = '3300000' where id = 's1' returning salary) select salary from x$q$)
  || '|' || zz.reopen('2026-09') as k1a \gset
select zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3300000,"inputs":{"salary":3300000}},{"personType":"staff","personId":"IQX-902","gross":2000000}]') as k1s \gset
select zz.approve('2026-09') as k1b \gset
select zz.ln('2026-09', 'IQX-901') || ' ' || zz.ln('2026-09', 'IQX-902') || ' | ' || app.salary_carry('IQX-901', '2026-12')
  || ' | ' || coalesce(zz.js(:'k1s') ->> 'kept', '-') || ':' || coalesce(zz.js(:'k1s') ->> 'corrected', '-') as k1c \gset
rollback to savepoint k1;
select zz.chk('K1 qayta ochilgan oy belgisiz qayta yuborildi — IQX-901 tasdiqlangan 3 000 000 da (bugungi 3 300 000 emas), IQX-902 qo''shildi; keyingi oy qoldig''i 0 (avval +300 000)',
  :'k1a' || ' ' || :'k1b' || ' | ' || :'k1c', '^3000000\|approved\|k1_p9\|3000000\|approved\|k1_p10\|3300000\|returned approved \| 3000000/0/0/true 2000000/0/0/false \| 0 \| 1:0$');
-- K2: aniq tuzatish ("correct": true) — yangi qiymat (ushlanma 100 000) va karta kiritmalari muhrlanadi; tasdiqlangan, lekin bu safar
--   yuborilmagan xodim (IQX-902) tasdiqlangan qiymati bilan qaytadi.
savepoint k2;
select (zz.js(zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3000000,"inputs":{"salary":3000000}},{"personType":"staff","personId":"IQX-902","gross":2000000}]')) ->> 'count')
  || '|' || zz.approve('2026-09') || '|' || zz.reopen('2026-09') as k2a \gset
select zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3000000,"deduction":100000,"correct":true,"inputs":{"salary":3000000,"workDays":"1,2,3,4,5"}}]') as k2s \gset
select coalesce(zz.js(:'k2s') ->> 'reopened', '-') || ':' || coalesce(zz.js(:'k2s') ->> 'kept', '-') || ':' || coalesce(zz.js(:'k2s') ->> 'corrected', '-') || ':' || coalesce(zz.js(:'k2s') ->> 'removed', '-')
  || ' | ' || zz.ln('2026-09', 'IQX-901') || ' ' || zz.ln('2026-09', 'IQX-902')
  || ' | ' || coalesce((select to_jsonb(l) -> 'inputs' ->> 'workDays' from public.payroll_lines l where l."runId" = '2026-09' and l."personId" = 'IQX-901'), '-') as k2b \gset
-- K3: HR qaytardi; Moliya menejeri IQX-902 ni olib tashlaydi, IQX-901 ni yubormaydi — IQX-901 oxirgi TASDIQLANGAN qiymatda (ushlanma 0,
--   qaytarilgan yuborishdagi 100 000 emas); oxirgi tasdiqlangan vedomostda yo'q xodimni «olib tashlash» — rad.
select zz.as('U_FM', $q$select public.payroll_decide('2026-09', false, 'Sinov: qaytarildi') ->> 'status'$q$) as k3a \gset
select zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-902","correct":true,"remove":true}]') as k3s \gset
select zz.as('U_FM', $q$select public.payroll_decide('2026-09', false, 'Sinov: yana qaytarildi') ->> 'status'$q$)
  || ' | ' || zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-904","correct":true,"remove":true}]') as k3b \gset
select coalesce(zz.js(:'k3s') ->> 'removed', '-') || ':' || coalesce(zz.js(:'k3s') ->> 'count', '-') || ' | ' || zz.ln('2026-09', 'IQX-901') || ' ' || zz.ln('2026-09', 'IQX-902') as k3c \gset
rollback to savepoint k2;
select zz.chk('K2 aniq tuzatish — yangi qiymat (ushlanma 100 000) va kiritmalar muhrlandi; yuborilmagan IQX-902 tasdiqlangan qiymati bilan qaytdi',
  :'k2a' || ' | ' || :'k2b', '^2\|approved\|returned \| true:1:1:0 \| 3000000/100000/0/false 2000000/0/0/true \| 1,2,3,4,5$');
select zz.chk('K3 olib tashlash — faqat belgi bilan (IQX-902 chiqdi); yuborilmagan IQX-901 oxirgi TASDIQLANGAN qiymatda (ushlanma 0); tasdiqlangan vedomostda yo''q xodimni olib tashlash — rad',
  :'k3a' || ' | ' || :'k3c' || ' | ' || :'k3b',
  '^returned \| 1:1 \| 3000000/0/0/true \(qator yo''q\) \| returned \| ERR 22023 .*olib tashlash faqat qayta ochilgan oyda.*$');
-- K4: tasdiqlashda qatorlar nusxasi (payroll_approved) saqlanadi — maosh va kiritmalar bilan
savepoint k4;
select (zz.js(zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3000000,"inputs":{"salary":3000000,"cameraId":"CAM-901"}}]')) ->> 'count') || '|' || zz.approve('2026-09') as k4a \gset
select zz.q($q$select (a.lines -> 'IQX-901' ->> 'gross') || ':' || (a.lines -> 'IQX-901' -> 'inputs' ->> 'cameraId') from public.payroll_approved a where a.id = '2026-09'$q$) as k4b \gset
rollback to savepoint k4;
select zz.chk('K4 tasdiqlangan qatorlar nusxasi (payroll_approved): maosh va karta kiritmalari', :'k4a' || ' | ' || :'k4b', '^1\|approved \| 3000000:CAM-901$');
-- K5: bu relizdan OLDIN tasdiqlangan oy (nusxa yo'q) qayta ochilib, hali qayta yuborilmagan — joriy qatorlari tasdiqlangan qatorlar: tuzatilmagan
--   xodim baribir saqlanadi (sahifa bugungi 3 300 000 ni yuborsa ham)
savepoint k5;
select (zz.js(zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3000000}]')) ->> 'count') || '|' || zz.approve('2026-09') as k5a \gset
do $k5$ begin
  if to_regclass('public.payroll_approved') is not null then
    execute 'delete from public.payroll_approved where id = ''2026-09''';
  end if;
end $k5$;
select zz.reopen('2026-09') || '|' || (zz.js(zz.submit('2026-09', '[{"personType":"staff","personId":"IQX-901","gross":3300000}]')) ->> 'payable') as k5b \gset
select zz.ln('2026-09', 'IQX-901') as k5c \gset
rollback to savepoint k5;
select zz.chk('K5 relizdan oldin tasdiqlangan, qayta ochilgan oy — birinchi qayta yuborishda joriy (tasdiqlangan) qatorlar olinadi: IQX-901 3 000 000 da',
  :'k5a' || ' | ' || :'k5b' || '|' || :'k5c', '^1\|approved \| returned\|3000000\|3000000/0/0/true$');

-- ===================== (R3-4 / R1a-3) HR o'z kartasi va Kamera ID =====================
savepoint h;
-- H1: HR o'z kartasida (asosiy havola users."staffRefId" = s_hr) «Erkin ish soati», ish boshlanishi, oylik, hamkasbining Kamera ID'si
select zz.as('U_HR', $q$with x as (update public.staff set "flexibleHours" = '1', "workStart" = '12:00', salary = '6000000', "cameraId" = 'CAM-HR-YANGI' where id = 's_hr' returning id) select id from x$q$) || ' / '
  || zz.as('U_HR', $q$with x as (update public.staff set "payStatus" = 'muzlatilgan' where id = 's_hr' returning id) select id from x$q$) || ' / '
  || zz.as('U_HR', $q$with x as (update public.staff set pauses = '[{"from":"2026-12-01","to":"2026-12-31"}]'::jsonb where id = 's_hr' returning id) select id from x$q$) || ' / '
  || zz.as('U_HR', $q$with x as (update public.staff set "workDays" = '1,2,3', "workEnd" = '13:00', "activeFrom" = '2026-12-20', "stopFrom" = '2026-12-01' where id = 's_hr' returning id) select id from x$q$) as h1 \gset
-- H2: oddiy maydonlar (telefon, lavozim) — o'tadi; maosh qiymati o'zgarmagan to'liq qator upsert'i (oylik «4000000» = «4 000 000») — o'tadi
select zz.as('U_HR', $q$with x as (update public.staff set phone = '998000000033', position = 'HR bosh menejer' where id = 's_hr' returning id) select id from x$q$) || ' / '
  || zz.as('U_HR', $q$insert into public.staff (id, "staffId", name, salary, position, "cameraId", "workStart", "workEnd", "flexibleHours", phone)
       values ('s_hr', 'IQX-903', 'Sinov Kadrlar Kartasi', '4000000', 'HR menejer', 'CAM-903', '08:00', '17:00', null, '998000000034')
       on conflict (id) do update set name = excluded.name, salary = excluded.salary, position = excluded.position, "cameraId" = excluded."cameraId",
         "workStart" = excluded."workStart", "workEnd" = excluded."workEnd", "flexibleHours" = excluded."flexibleHours", phone = excluded.phone
       returning phone$q$) as h2 \gset
-- H3: teskari havola (teachers."userUid" = U_HR2): o'qituvchi kartasidagi asosiy oylik, tillar, «Erkin ish soati» — rad; telefon — o'tadi
select zz.as('U_HR2', $q$with x as (update public.teachers set "baseSalary" = 9000000 where id = 't_hr2' returning id) select id from x$q$) || ' / '
  || zz.as('U_HR2', $q$with x as (update public.teachers set languages = '["en","de","fr"]'::jsonb, "flexibleHours" = '1' where id = 't_hr2' returning id) select id from x$q$) || ' / '
  || zz.as('U_HR2', $q$with x as (update public.teachers set phone = '998000000035' where id = 't_hr2' returning id) select id from x$q$) as h3 \gset
-- H4: HR boshqa xodim kartasida oylikni o'zgartiradi; Direktor HR kartasida — o'tadi
select zz.as('U_HR', $q$with x as (update public.staff set salary = '2100000' where id = 's2' returning salary) select salary from x$q$) || ' / '
  || zz.as('U_DIR', $q$with x as (update public.staff set salary = '4500000', "flexibleHours" = '1' where id = 's_hr' returning salary) select salary from x$q$) as h4 \gset
-- H5: HR o'ziga bog'langan YANGI karta ocha olmaydi (users."staffRefId" = s_hr3 — karta hali yo'q)
select zz.as('U_HR3', $q$insert into public.staff (id, "staffId", name, salary) values ('s_hr3', 'IQX-933', 'Sinov Kadrlar Uch', '9000000') returning id$q$) as h5 \gset
-- H7: Kamera ID — boshqa kartadagi qiymat (xodim / o'qituvchi, chetida bo'shliq bilan ham) — rad
select zz.as('U_DIR', $q$with x as (update public.staff set "cameraId" = 'CAM-901' where id = 's2' returning id) select id from x$q$) || ' / '
  || zz.as('U_DIR', $q$with x as (update public.teachers set "cameraId" = ' CAM-902 ' where id = 't1' returning id) select id from x$q$) || ' / '
  || zz.as('U_HR', $q$insert into public.staff (id, "staffId", name, "cameraId") values ('s_new', 'IQX-951', 'Sinov Yangi', 'CAM-T1') returning id$q$) as h7 \gset
-- H8: mavjud eski takror (urug' — trigger'siz) tegilmaydi: o'sha kartaning boshqa maydoni va o'sha Kamera ID bilan upsert — o'tadi;
--   noyob yangi qiymatga o'zgartirish — o'tadi
set local session_replication_role = replica;
update public.staff set "cameraId" = 'CAM-901' where id = 's4';
set local session_replication_role = origin;
select zz.as('U_DIR', $q$with x as (update public.staff set phone = '998000000044' where id = 's4' returning id) select id from x$q$) || ' / '
  || zz.as('U_DIR', $q$insert into public.staff (id, "staffId", name, "cameraId") values ('s4', 'IQX-904', 'Sinov Xodim To''rt', 'CAM-901')
       on conflict (id) do update set name = excluded.name, "cameraId" = excluded."cameraId" returning id$q$) || ' / '
  || zz.as('U_DIR', $q$with x as (update public.staff set "cameraId" = 'CAM-904' where id = 's4' returning "cameraId") select "cameraId" from x$q$) as h8 \gset
select (select "flexibleHours" || ':' || "workStart" || ':' || salary || ':' || "cameraId" || ':' || coalesce("payStatus", '') from public.staff where id = 's_hr')
  || ' / ' || (select trim_scale("baseSalary") || ':' || languages::text from public.teachers where id = 't_hr2') as h9 \gset
rollback to savepoint h;
select zz.chk('H1 HR o''z kartasida «Erkin ish soati», ish vaqti, oylik, Kamera ID, holat, to''xtatish, ish kunlari, sanalar — rad (avval o''zgarardi)',
  :'h1', '^ERR 42501 .*\(salary, workStart, flexibleHours, cameraId\).* / ERR 42501 .*\(payStatus\).* / ERR 42501 .*\(pauses\).* / ERR 42501 .*\(activeFrom, stopFrom, workEnd, workDays\).*$');
select zz.chk('H2 HR o''z kartasida telefon / lavozim — o''tadi; maosh qiymati o''zgarmagan to''liq qator (upsert, oylik bo''shliqsiz) — o''tadi',
  :'h2', '^s_hr / 998000000034$');
select zz.chk('H3 teskari havolali o''qituvchi kartasi: asosiy oylik, tillar, «Erkin ish soati» — rad; telefon — o''tadi',
  :'h3', '^ERR 42501 .*\(baseSalary\).* / ERR 42501 .*\(languages, flexibleHours\).* / t_hr2$');
select zz.chk('H4 HR boshqa xodim oyligini, Direktor HR kartasini o''zgartiradi', :'h4', '^2100000 / 4500000$');
select zz.chk('H5 HR o''ziga bog''langan yangi kartani o''zi ocha olmaydi', :'h5', '^ERR 42501 .*Direktor ochadi');
select zz.chk('H6 HR urinishlaridan keyin karta o''zgarmagan (Direktor tahriri — o''tgan)', :'h9', '^1:08:00:4500000:CAM-903: / 4000000:\["en"\]$');
select zz.chk('H7 Kamera ID boshqa kartada bor — rad (xodim, o''qituvchi — chetidagi bo''shliq bilan, yangi karta)',
  :'h7', '^ERR 23505 Kamera ID «CAM-901» boshqa kartada bor \(xodim «Sinov Xodim Bir»\).* / ERR 23505 Kamera ID «CAM-902».* / ERR 23505 Kamera ID «CAM-T1».*o''qituvchi.*$');
select zz.chk('H8 mavjud eski takror tegilmaydi (boshqa maydon, o''sha qiymat bilan upsert — o''tadi), noyob qiymatga tuzatish — o''tadi',
  :'h8', '^s4 / s4 / CAM-904$');

-- ===================== (R3-5) maosh qoldig'i bor xodim kartasini o'chirish =====================
-- D1: IQX-902 yangi kelib, shu oy ketgan — noyabr qatori (800 000) tasdiqlangan, hali to'lanmagan: payroll_key_info qatorni va qoldiqni
--   ko'rsatadi; HR kartani o'chira olmaydi (avval o'chirardi — keyin maoshni hech kim bera olmasdi)
savepoint d;
select (zz.js(zz.submit('2026-11', '[{"personType":"staff","personId":"IQX-902","gross":800000}]')) ->> 'payable') || '|' || zz.approve('2026-11') as d1a \gset
select zz.as('U_HR', $q$select coalesce(j ->> 'lines', '-') || ':' || coalesce(j ->> 'balance', '-') || ':' || (j ->> 'salary') from (select public.payroll_key_info('IQX-902') as j) q$q$)
  || ' | ' || zz.as('U_HR', $q$with x as (delete from public.staff where id = 's2' returning id) select id from x$q$) as d1b \gset
-- D2: to'liq berilgach (qoldiq 0) — HR o'chiradi
select zz.as('U_KAS', zz.sp('d_p11', 'IQX-902', '2026-11', 800000, '2026-12-05')) || ' | '
  || zz.as('U_HR', $q$select coalesce(j ->> 'balance', '-') from (select public.payroll_key_info('IQX-902') as j) q$q$) || ' | '
  || zz.as('U_HR', $q$with x as (delete from public.staff where id = 's2' returning id) select id from x$q$) as d2 \gset
rollback to savepoint d;
-- D3: Direktor (sahifa ogohlantirishi bilan) qoldig'i bor kartani o'chira oladi
savepoint d3;
select (zz.js(zz.submit('2026-11', '[{"personType":"staff","personId":"IQX-904","gross":700000}]')) ->> 'payable') || '|' || zz.approve('2026-11')
  || ' | ' || zz.as('U_DIR', $q$with x as (delete from public.staff where id = 's4' returning id) select id from x$q$) as d3 \gset
rollback to savepoint d3;
select zz.chk('D1 tasdiqlangan, to''lanmagan qatori bor xodim: payroll_key_info — 1 qator, qoldiq 800 000; HR kartani o''chira olmaydi',
  :'d1a' || ' | ' || :'d1b', '^800000\|approved \| 1:800000:0 \| ERR 42501 Bu xodimning maosh qoldig''i bor \(tasdiqlangan, lekin berilmagan: 800000 so''m\).*$');
select zz.chk('D2 maosh berilgach (qoldiq 0) — HR o''chiradi', :'d2', '^d_p11 \| 0 \| s2$');
select zz.chk('D3 Direktor qoldig''i bor kartani o''chira oladi (sahifa ogohlantiradi)', :'d3', '^700000\|approved \| s4$');

-- ===================== (R6-4) bosh kitob JShDS — muhrlangan payroll_lines.pit dan =====================
--   Soliqlar 2027-01 dan (JShDS 12 %, INPS 0,1 %, ijtimoiy 12 %); yanvar: IQT-901 5 000 000 → JShDS 600 000 ushlab qolindi (to'lanadigan
--   4 400 000). 3-fevral: o'qituvchi JShDS'dan ozod deb tasdiqlandi (tasdiqdan keyin) — vedomost (ushlangan) o'zgarmagan, bosh kitob ham
--   o'zgarmasligi kerak (avval 6410 yo'qolib, 6710 −5 000 000 bo'lardi — xodimga 600 000 «qarz»).
savepoint g;
insert into app.fin_clock (id, t) values (1, '2027-01-05 10:00+05') on conflict (id) do update set t = excluded.t;
select zz.as('U_DIR', $q$select public.fin_gl_payroll_tax_set('{"from":"2027-01","pit":12,"inps":0.1,"social":12}') ->> 'ok'$q$) as g0 \gset
update app.fin_clock set t = '2027-01-31 18:00+05' where id = 1;
select (zz.js(zz.submit('2027-01', '[{"personType":"teacher","personId":"IQT-901","gross":5000000}]')) ->> 'pit') || '|' || zz.approve('2027-01', 'U_DIR') as g1a \gset
update app.fin_clock set t = '2027-02-01 10:00+05' where id = 1;
select (app.fin_gl_sync('test', 'U_ACC', false) ->> 'posted') as g1s \gset
select :'g1s' || ' ' || zz.bal('2027-02-01', '^(6410|6520|6710)$') as g1b \gset
update app.fin_clock set t = '2027-02-03 10:00+05' where id = 1;
select zz.as('U_DIR', $q$select public.fin_gl_payroll_tax_set('{"from":"2027-01","pit":12,"inps":0.1,"social":12,"noPit":["teachers:t1"]}') ->> 'ok'$q$) as g2a \gset
select (app.fin_gl_sync('test', 'U_ACC', false) ->> 'posted') as g2s \gset
select :'g2s' || ' ' || zz.bal('2027-02-03', '^(6410|6520|6710)$')
  || ' | ' || coalesce((select trim_scale(pit) || ':' || trim_scale(payable) from public.payroll_lines where "runId" = '2027-01' and "personId" = 'IQT-901'), '-') as g2b \gset
rollback to savepoint g;
select zz.chk('G1 soliqlar yoqilgan oy: vedomostda JShDS 600 000 muhrlandi; bosh kitob: 6410 −595 000, 6520 −605 000 (INPS 5 000 + ijtimoiy 600 000), 6710 −4 400 000',
  :'g0' || ' ' || :'g1a' || ' | ' || :'g1b', '^true 600000\|approved \| 2 6410=-595000 6520=-605000 6710=-4400000$');
select zz.chk('G2 tasdiqdan keyin JShDS''dan ozod qilindi — bosh kitob ushlangan soliq bo''yicha qoladi (6410 −595 000, 6710 −4 400 000), avval qayta hisoblanib 6710 −5 000 000',
  :'g2a' || ' ' || :'g2b', '^true [0-9]+ 6410=-595000 6520=-605000 6710=-4400000 \| 600000:4400000$');

-- har tekshiruv yozildimi (savepoint ichida yo'qolgan yoki bajarilmay qolgan tekshiruv — FAIL)
select count(*)::text as yozilgan from zz.res \gset
select zz.chk('ZZ yozilgan tekshiruvlar soni = kutilgan', :'yozilgan', '^' || :'kutilgan' || '$');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL (jami ' || count(*) || ')' from zz.res;
rollback;
