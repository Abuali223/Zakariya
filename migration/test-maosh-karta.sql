-- =====================================================================
-- test-maosh-karta.sql — MAOSHNING KARTA VA NAQD QISMI sinovi (egasi, 2026-12-26: «ma'lum miqdori plastik karta orqali, qolgani naqd»;
--   payroll-approval.sql payroll_lines."cardDue", salary-carryover.sql teachers / staff."cardPay", fin-rights.sql).
--   H) kartadagi summa — huquq va tarix; B) bo'linish: to'liq oy, avans va ushlanma, oy o'rtasi, oldingi qoldiq, summa yo'q, hammasi karta;
--   P) to'lov: karta (kassa orderisiz) + naqd (KO-2), jami chegarasi, takror yo'q; T) hisob butunligi: maosh yozuvi va soliq bo'linishga
--   bog'liq emas; E) relizdan oldingi vedomost va qayta ochilgan oy. Har chaqiruv haqiqiy rol bilan. Ma'lumot to'qima.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-maosh-karta.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\set kutilgan 38
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.cash_docs) then
    raise exception 'test-maosh-karta.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; else execute 'set local role authenticated'; end if;
  begin execute p_q into r; exception when others then get stacked diagnostics v_hint = pg_exception_hint; r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm; end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create table zz.res (n serial, name text, got text, pat text, ok boolean);
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
create or replace function zz.hr(p_m text) returns text language sql as $$ select zz.as('U_HR', format('select public.payroll_hr_send(%L) ->> %L', p_m, 'ok')) $$;
create or replace function zz.sub(p_m text, p_lines text) returns text language sql as $$
  select zz.as('U_KAS', format($q$with x as (select public.payroll_submit(%L, %L::jsonb) j) select coalesce(j->>'ok','') || '|' || coalesce(j->>'payable','') || '|' || coalesce(j->>'card','') || '|' || coalesce(j->>'reason','ok') from x$q$, p_m, p_lines)) $$;
create or replace function zz.appr(p_m text) returns text language sql as $$
  select zz.as('U_FM', format('select public.payroll_decide(%L, true) ->> %L', p_m, 'status')) || ' ' || zz.as('U_DIR', format('select public.payroll_decide(%L, true) ->> %L', p_m, 'status')) $$;
-- xodim qatori: to'lanadigan / karta / naqd
create or replace function zz.ln(p_m text, p_pid text) returns text language sql as $$
  select trim_scale(payable) || '/' || coalesce(trim_scale("cardDue")::text, '-') || '/' || trim_scale(payable - coalesce("cardDue", 0)) from public.payroll_lines where "runId" = p_m and "personId" = p_pid $$;
create or replace function zz.pay(p_uid text, p_id text, p_meth text, p_pid text, p_m text, p_paid numeric) returns text language sql as $$
  select zz.as(p_uid, format('with x as (select public.kassa_salary_pay(%L::jsonb) j) select coalesce(j->>''method'', ''bor'') || ''|'' || (j->>''dup'') || ''|'' || coalesce(j->''kassa''->>''no'', ''ordersiz'') from x',
    jsonb_build_object('id', p_id, 'method', p_meth, 'teacherId', p_pid, 'teacherName', 'Sinov', 'month', p_m, 'paid', p_paid, 'date', '2027-01-04',
      'payeeRef', case when p_pid like 'IQT%' then 'teachers:' || (select id from public.teachers where "teacherId" = p_pid) else 'staff:' || (select id from public.staff where "staffId" = p_pid) end))) $$;
create or replace function zz.bal() returns text language sql as $$
  select coalesce((select trim_scale(app.kassa_day_balance(d.id))::text from public.cash_days d where d.desk = 'main' and d.status = 'open'), 'ochilmagan') $$;
-- oy maoshining bosh kitob yozuvi (hisoblash va soliq): hisob, tomon, summa
create or replace function zz.gl(p_m text) returns text language sql as $$
  select coalesce(string_agg(e || ':' || acc || ':' || trim_scale(amt) || ':' || trim_scale(pit) || ':' || trim_scale(soc), ' ' order by pid), '-') from app.fin_gl_pay_rows(p_m) $$;

set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, verified, "extraRoles") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active',true,'[]'), ('U_HR','h@example.org','Sinov Kadrlar','hr','active',true,'[]'),
  ('U_FM','f@example.org','Sinov Moliyachi','finance_mgr','active',true,'[]'), ('U_KAS','k@example.org','Sinov Kassir','kassir','active',true,'[]'),
  ('U_ACC','b@example.org','Sinov Buxgalter','accountant','active',true,'[]'), ('U_TCH','t@example.org','Sinov Oqituvchi','teacher','active',true,'[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, name = excluded.name;
insert into public.staff (id, "staffId", name, position, salary, pauses, "userUid") values
  ('s1','IQX-901','Sinov Toliq','Farrosh','10000000','[]',null), ('s2','IQX-902','Sinov Avansli','Farrosh','10000000','[]',null), ('s3','IQX-903','Sinov Yarim oy','Farrosh','10000000','[]',null),
  ('s4','IQX-904','Sinov Kartasiz','Farrosh','3000000','[]',null), ('s5','IQX-905','Sinov Hammasi karta','Farrosh','4000000','[]',null), ('s6','IQX-906','Sinov Kadrlar','HR','5000000','[]','U_HR');
insert into public.teachers (id, "teacherId", name, "baseSalary", salary, pauses) values ('t1','IQT-901','Sinov Oqituvchi Bir',8000000,8000000,'[]');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-11') on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into public.staff_advances (id, "teacherId", amount, month, date) values ('a1','IQX-902',1000000,'2026-12','2026-12-10');
-- noyabr: bu relizdan oldin tasdiqlangan vedomost ("cardDue" yo'q); IQX-904 ga 1 000 000 qolgan
insert into public.payroll_runs (id, status, "hrBy", "hrAt", "preparedBy", "submittedAt", "finBy", "finAt", "approvedBy", "approvedAt", totals, version) values
  ('2026-11','approved','U_HR','2026-12-01 10:00+05','U_KAS','2026-12-01 11:00+05','U_FM','2026-12-01 12:00+05','U_DIR','2026-12-01 13:00+05','{"count":2,"payable":13000000}',1);
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable) values
  ('2026-11__staff__IQX-901','2026-11','staff','IQX-901','s1','Sinov Toliq',10000000,10000000), ('2026-11__staff__IQX-904','2026-11','staff','IQX-904','s4','Sinov Kartasiz',3000000,3000000);
insert into public.salary_payments (id, "teacherId", month, paid, date) values ('p1','IQX-904','2026-11',2000000,'2026-12-02'), ('p2','IQX-901','2026-11',9000000,'2026-12-02');
set local session_replication_role = origin;
select zz.clock('2027-01-04 10:00+05');

-- ===== H) xodim kartasidagi summa: huquq va tarix =====
create or replace function zz.setc(p_uid text, p_tbl text, p_id text, p_v text) returns text language sql as $$
  select zz.as(p_uid, format('with x as (update public.%I set "cardPay" = %s where id = %L returning "cardPay") select trim_scale("cardPay") from x', p_tbl, p_v, p_id)) $$;
select zz.chk('H01 HR karta summasini yozadi (xodim va o''qituvchi)', zz.setc('U_HR','staff','s1','6000000') || ' ' || zz.setc('U_HR','teachers','t1','5000000'), '^6000000 5000000$');
select zz.chk('H02 kassir, Moliya menejeri, buxgalter va o''qituvchi o''zgartira olmaydi',
  concat_ws(' ', zz.setc('U_KAS','staff','s1','1'), zz.setc('U_FM','staff','s1','1'), zz.setc('U_ACC','staff','s1','1'), zz.setc('U_TCH','teachers','t1','1')) || ' ' || (select trim_scale("cardPay") from public.staff where id = 's1'),
  '^((<null>|ERR 42501[^E]*) ?){4} ?6000000$');
select zz.chk('H03 HR o''z kartasidagi summani o''zgartira olmaydi; Direktor — mumkin', left(zz.setc('U_HR','staff','s6','2000000'), 9) || ' ' || zz.setc('U_DIR','staff','s6','2000000'), '^ERR 42501 2000000$');
select zz.chk('H04 manfiy summa yozilmaydi', left(zz.setc('U_HR','staff','s2','-5'), 9), '^ERR 23514$');
select zz.setc('U_HR','staff','s2','6000000'), zz.setc('U_HR','staff','s3','6000000'), zz.setc('U_HR','staff','s5','4000000');
select zz.chk('H05 o''zgarishlar tarixida: kim, qaysi maydon, eski → yangi',
  (select actor_uid || '|' || (changes->'cardPay')::text from public.change_log where tbl = 'staff' and row_id = 's1' order by id desc limit 1), '^U_HR\|\[null, "?6000000"?\]$');
select zz.chk('H06 o''qituvchi va anonim karta summasini ko''rmaydi',
  zz.as('U_TCH', 'select count(*)::text from public.staff') || ' ' || zz.as('U_TCH', 'select count(*)::text from public.teachers') || ' ' || left(zz.as(null, 'select "cardPay"::text from public.staff limit 1'), 9), '^0 0 (ERR 42501|<null>)$');

-- ===== B) bo'linish (dekabr) =====
select zz.hr('2026-12');
\set dek '[{"personType":"staff","personId":"IQX-901","gross":10000000,"cardDue":1},{"personType":"staff","personId":"IQX-902","gross":10000000,"deduction":500000},{"personType":"staff","personId":"IQX-903","gross":5000000},{"personType":"staff","personId":"IQX-904","gross":3000000},{"personType":"staff","personId":"IQX-905","gross":4000000,"deduction":200000},{"personType":"staff","personId":"IQX-906","gross":5000000},{"personType":"teacher","personId":"IQT-901","gross":8000000}]'
select zz.sub('2026-12', :'dek') as b0 \gset
select zz.chk('B00 kassir tayyorlaydi: jami 45 300 000, kartaga 27 800 000', :'b0', '^true\|45300000\|27800000\|ok$');
select zz.chk('B01 egasining misoli: 10 mln — 6 kartaga, 4 naqd + noyabrdan qolgan 1 mln naqdda; mijoz yuborgan cardDue e''tiborsiz', zz.ln('2026-12','IQX-901'), '^11000000/6000000/5000000$');
select zz.chk('B02 avans 1 mln va ushlanma 0,5 mln naqd qismdan kamayadi', zz.ln('2026-12','IQX-902'), '^8500000/6000000/2500000$');
select zz.chk('B03 oy o''rtasidan ishlagan (5 mln) — hammasi kartaga, naqd 0', zz.ln('2026-12','IQX-903'), '^5000000/5000000/0$');
select zz.chk('B04 karta summasi belgilanmagan — hammasi naqd', zz.ln('2026-12','IQX-904'), '^4000000/0/4000000$');
select zz.chk('B05 to''liq kartaga, ushlanmadan keyin ham', zz.ln('2026-12','IQX-905'), '^3800000/3800000/0$');
select zz.chk('B06 o''qituvchida ham', zz.ln('2026-12','IQT-901'), '^8000000/5000000/3000000$');
select zz.chk('B07 jami: totals.card = qatorlar yig''indisi, karta + naqd = to''lanadigan',
  (select (r.totals->>'card')::numeric = sum(l."cardDue") and bool_and(l."cardDue" between 0 and l.payable) and (r.totals->>'payable')::numeric = sum(l.payable) from public.payroll_runs r join public.payroll_lines l on l."runId" = r.id where r.id = '2026-12' group by r.totals)::text, '^true$');
select zz.chk('B08 buxgalter karta qismini ko''radi (payroll_lines_acc)', zz.as('U_ACC', $q$select trim_scale(sum("cardDue"))::text from public.payroll_lines_acc where "runId" = '2026-12'$q$), '^27800000$');
select zz.chk('B09 kassir muhrlangan karta qismini o''zgartira olmaydi', left(zz.as('U_KAS', $q$with x as (update public.payroll_lines set "cardDue" = 0 where "runId" = '2026-12' returning 1) select count(*)::text from x$q$), 9), '^(ERR 42501|0)$');
select zz.chk('B10 kartadagi summa keyin o''zgarsa, yuborilgan vedomost o''zgarmaydi', zz.setc('U_HR','staff','s1','7000000') || ' ' || zz.ln('2026-12','IQX-901'), '^7000000 11000000/6000000/5000000$');
select zz.chk('B11 qaytarilib qayta tayyorlansa — kartadagi yangi summa bilan',
  zz.as('U_FM', $q$select public.payroll_decide('2026-12', false, 'Karta summasi o''zgardi') ->> 'status'$q$), '^returned$');
select zz.sub('2026-12', :'dek') as b12 \gset
select zz.chk('B12 … 7 kartaga, 4 naqd', :'b12' || ' ' || zz.ln('2026-12','IQX-901'), '^true\|45300000\|28800000\|ok 11000000/7000000/4000000$');
select zz.chk('B13 tasdiq tartibi o''zgarmagan: tasdiqsiz karta to''lovi ham yo''q', left(zz.pay('U_KAS','sp_b13','card','IQX-901','2026-12',7000000), 9), '^ERR 23514$');
select zz.chk('B14 Moliya menejeri, keyin Direktor tasdiqlaydi', zz.appr('2026-12'), '^fin_ok approved$');

-- ===== T) hisob butunligi: maosh va soliq bazasi butun summadan =====
select zz.chk('T01 maosh hisobi (bosh kitob qatorlari) karta / naqdga bo''linmaydi: 10 000 000 butun', zz.gl('2026-12'), 'staff:s1:[0-9]+:10000000:0:0');
select zz.gl('2026-12') as t0 \gset
update public.payroll_lines set "cardDue" = null where "runId" = '2026-12';
select zz.chk('T02 karta qismi olib tashlansa ham hisoblash yozuvi aynan o''sha', (zz.gl('2026-12') = :'t0')::text, '^true$');
update public.payroll_lines l set "cardDue" = least(l.payable, coalesce((select s."cardPay" from public.staff s where s."staffId" = l."personId"), (select t."cardPay" from public.teachers t where t."teacherId" = l."personId"), 0)) where l."runId" = '2026-12';
select zz.as('U_DIR', $q$select public.fin_gl_payroll_tax_set('{"from":"2027-01","pit":12,"inps":0.1,"social":12}'::jsonb)::text$q$) as t3 \gset
select zz.chk('T03 soliqlar yoqilsa JShDS butun hisoblangan maoshdan (10 mln × 12 % = 1,2 mln), faqat karta qismidan emas', trim_scale(app.payroll_pit('2027-01','staff','s1',10000000,0,0))::text, '^1200000$');
-- butun so'mga yaxlitlash: 354 000,24 — pastga, 354 000,84 — yuqoriga; roppa-rosa yarim (12,5 % dan 12 500,5) — yuqoriga
select zz.as('U_DIR', $q$select public.fin_gl_payroll_tax_set('{"from":"2027-01","pit":12.5,"inps":0.1,"social":12}'::jsonb)::text$q$) as t3 \gset
select trim_scale(app.payroll_pit('2027-01','staff','s1',100004,0,0)) as t3h \gset
select zz.as('U_DIR', $q$select public.fin_gl_payroll_tax_set('{"from":"2027-01","pit":12,"inps":0.1,"social":12}'::jsonb)::text$q$) as t3 \gset
select concat_ws(' ', trim_scale(app.payroll_pit('2027-01','staff','s1',2950002,0,0)), trim_scale(app.payroll_pit('2027-01','staff','s1',2950007,0,0))) as t3r \gset
select zz.chk('T03b JShDS yaxlitlash: pastga, yuqoriga, yarim so''m — yuqoriga', :'t3r' || ' ' || :'t3h', '^354000 354001 12501$');

-- ===== P) to'lov: karta + naqd =====
select left(zz.as('U_DIR', $q$select public.fin_org_set('{"kassaGoLive":"2027-01-04","t1":1000000,"l1":200000,"orgCashMax":1000000000}')::text$q$), 0)
  || zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":50000000,"startDay":"2027-01-04"}')::text$q$) as k0 \gset
select zz.chk('P00 kassa ishga tushdi, boshlang''ich qoldiq 50 000 000', :'k0', '"ok": true');
select zz.pay('U_KAS','sp_card_IQX-901_2026-12_0','card','IQX-901','2026-12',7000000) as p1 \gset
select zz.chk('P01 karta qismi: kassa orderisiz, kassadan hech narsa chiqmaydi', :'p1' || ' ' || zz.bal() || ' ' || (select count(*) from public.cash_docs where op = 'out_salary'), '^card\|false\|ordersiz ochilmagan 0$');
select zz.chk('P02 o''sha kalit bilan qayta bosish — takror yozilmaydi', zz.pay('U_KAS','sp_card_IQX-901_2026-12_0','card','IQX-901','2026-12',7000000) || ' ' || (select count(*) from public.salary_payments where "teacherId" = 'IQX-901' and month = '2026-12'), '^bor\|true\|ordersiz 1$');
select zz.pay('U_KAS','sp_IQX-901_n1','cash','IQX-901','2026-12',4000000) as p3 \gset
select zz.chk('P03 naqd qismi: KO-2 bilan, kassadan faqat 4 000 000', :'p3' || ' ' || zz.bal(), '^cash\|false\|1 46000000$');
select zz.chk('P04 ikkalasi bitta oy maoshi: berilgani 11 000 000, qoldiq 0', (select trim_scale(sum(paid)) || '/' || trim_scale(app.salary_carry('IQX-901','2027-01')) from public.salary_payments where "teacherId" = 'IQX-901' and month = '2026-12'), '^11000000/0$');
select zz.chk('P05 ikkala qism berilgach — yana karta yoki naqd yo''q', left(zz.pay('U_KAS','sp_p5a','card','IQX-901','2026-12',1000), 9) || ' ' || left(zz.pay('U_KAS','sp_p5b','cash','IQX-901','2026-12',1000), 9), '^ERR 23514 ERR 23514$');
select zz.pay('U_KAS','sp_p6a','cash','IQX-902','2026-12',2500000) as p6 \gset
select zz.chk('P06 tartib teskari ham bo''ladi: avval naqd, keyin karta', :'p6' || ' ' || zz.pay('U_KAS','sp_p6b','card','IQX-902','2026-12',6000000), '^cash\|false\|2 card\|false\|ordersiz$');
select zz.chk('P07 berilmagan karta qismi — keyingi oy oldingi qoldig''ida', trim_scale(app.salary_carry('IQT-901','2027-01'))::text, '^8000000$');
select zz.chk('P08 buxgalter kartaga berilganini usuli bilan ko''radi', zz.as('U_ACC', $q$select trim_scale(sum(paid))::text from public.salary_payments_acc where month = '2026-12' and method = 'card'$q$), '^13000000$');
select zz.chk('P09 HR va Moliya menejeri karta to''lovini yoza olmaydi', left(zz.pay('U_HR','sp_p9a','card','IQX-905','2026-12',1000), 9) || ' ' || left(zz.pay('U_FM','sp_p9b','card','IQX-905','2026-12',1000), 9), '^ERR 42501 ERR 42501$');

-- ===== E) relizdan oldingi vedomost va qayta ochish =====
select zz.chk('E01 noyabr (bo''linmagan, tasdiqlangan) o''zgarmagan', zz.ln('2026-11','IQX-901') || ' ' || (select status || version from public.payroll_runs where id = '2026-11'), '^10000000/-/10000000 approved1$');
select zz.chk('E02 noyabr qoldig''i avvalgidek yopilgan (dekabrda berilgan) — ortiq to''lov yo''q', left(zz.pay('U_KAS','sp_e02','card','IQX-901','2026-11',1000), 9), '^ERR 23514$');
select zz.as('U_DIR', $q$select public.payroll_reopen('2026-12', 'Tuzatish') ->> 'ok'$q$), zz.setc('U_HR','staff','s1','6000000');
select zz.sub('2026-12', :'dek') as e3 \gset
select zz.chk('E03 qayta ochilgan oy: summalar oxirgi tasdiqlangan qiymatda, bo''linish — kartadagi hozirgi summa', :'e3' || ' ' || zz.ln('2026-12','IQX-901') || ' ' || (select kept::text from public.payroll_lines where "runId" = '2026-12' and "personId" = 'IQX-901'), '^true\|45300000\|27800000\|ok 11000000/6000000/5000000 true$');

select zz.chk('ZZ yozilgan tekshiruvlar soni', (select count(*)::text from zz.res), '^' || :kutilgan || '$');
select case when ok then 'PASS ' || name else 'FAIL ' || name || E'\n     olindi:   ' || got || E'\n     kutilgan: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
