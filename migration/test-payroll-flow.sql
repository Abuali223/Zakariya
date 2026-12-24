-- =====================================================================
-- test-payroll-flow.sql — OYLIK VEDOMOSTI TARTIBI sinovi (egasi, 2026-12-24; payroll-approval.sql, payroll-flow.sql):
--   HR → buxgalter va kassir → kassir tayyorlaydi → Moliya menejeri → Direktor → kassir tarqatadi.
--   R) har qadamda faqat o'z roli (HR, Moliya menejeri, Direktor, buxgalter, g'aznachi, o'qituvchi, anonim); T) tartibni buzib o'tish
--   yo'q; P) Direktor tasdig'isiz to'lov yo'q; V) qaytarish va qayta tayyorlash; S) o'z ishini o'zi tasdiqlamaydi; J) jurnal: kim, qachon,
--   o'zgarmaydi; M) eski tartibda yuborilgan (dekabr) vedomost — qatorlari bilan qaytariladi, tasdiqlangan va to'langan oylarga tegilmaydi.
--   Har chaqiruv haqiqiy rol bilan (authenticated + JWT sub). Sana — sinov soati (app.fin_clock): 2026-12-24. Ma'lumot to'qima.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && (cd migration && psql -d sinov -X -f test-payroll-flow.sql)
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\set kutilgan 45
begin;
do $g$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-payroll-flow.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, verified, "extraRoles") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active',true,'[]'), ('U_DIR2','d2@example.org','Sinov Direktor Ikki','director','active',true,'[]'),
  ('U_HR','h@example.org','Sinov Kadrlar','hr','active',true,'[]'), ('U_FM','f@example.org','Sinov Moliyachi','finance_mgr','active',true,'[]'),
  ('U_KAS','k@example.org','Sinov Kassir','kassir','active',true,'[]'), ('U_KAS2','k2@example.org','Sinov Kassir Ikki','kassir','active',true,'["hr"]'),
  ('U_ACC','b@example.org','Sinov Buxgalter','accountant','active',true,'[]'), ('U_TR','g@example.org','Sinov Gaznachi','treasurer','active',true,'[]'),
  ('U_TCH','t@example.org','Sinov Oqituvchi','teacher','active',true,'[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, name = excluded.name, "extraRoles" = excluded."extraRoles";
insert into public.staff (id, "staffId", name) values ('s1','IQX-901','Sinov Xodim Bir'), ('s2','IQX-902','Sinov Xodim Ikki');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-09') on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into app.fin_clock (id, t) values (1, '2026-12-24 10:00+05') on conflict (id) do update set t = excluded.t;
-- eski tartib: oktabr — tasdiqlangan va to'langan; dekabr — oy tugamasdan yuborilgan, tasdiq kutayotgan (HR yuborishisiz)
insert into public.payroll_runs (id, status, "preparedBy", "submittedAt", "approvedBy", "approvedAt", totals, version) values
  ('2026-10','approved','U_FM','2026-11-01 10:00+05','U_HR','2026-11-02 10:00+05','{"count":1,"payable":2000000}',1),
  ('2026-12','submitted','U_FM','2026-12-20 10:00+05',null,null,'{"count":2,"payable":5000000}',1);
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable) values
  ('2026-10__staff__IQX-901','2026-10','staff','IQX-901','s1','Sinov Xodim Bir',2000000,2000000),
  ('2026-12__staff__IQX-901','2026-12','staff','IQX-901','s1','Sinov Xodim Bir',2000000,2000000),
  ('2026-12__staff__IQX-902','2026-12','staff','IQX-902','s2','Sinov Xodim Ikki',3000000,3000000);
insert into public.salary_payments (id, "teacherId", month, gross, net, paid, date) values ('p_okt','IQX-901','2026-10',2000000,2000000,2000000,'2026-11-03');
set local session_replication_role = origin;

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
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text;
begin
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  return coalesce(r, '<null>');
end $$;
create table zz.res (n serial, name text, got text, pat text, ok boolean);
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.hr(p_uid text, p_month text) returns text language sql as $$
  select zz.as(p_uid, format($q$with x as (select public.payroll_hr_send(%L, 'Tekshirildi') j) select coalesce(j->>'status','') || '|' || coalesce(j->>'reason','ok') from x$q$, p_month)) $$;
create or replace function zz.sub(p_uid text, p_month text, p_gross int) returns text language sql as $$
  select zz.as(p_uid, format($q$with x as (select public.payroll_submit(%L, '[{"personType":"staff","personId":"IQX-901","gross":%s},{"personType":"staff","personId":"IQX-902","gross":3000000}]'::jsonb, null) j)
    select coalesce(j->>'ok','') || '|' || coalesce(j->>'payable','') || '|' || coalesce(j->>'reason','ok') from x$q$, p_month, p_gross)) $$;
create or replace function zz.dec(p_uid text, p_month text, p_ok boolean, p_note text) returns text language sql as $$
  select zz.as(p_uid, format($q$with x as (select public.payroll_decide(%L, %L, %L) j) select coalesce(j->>'ok','') || '|' || coalesce(j->>'status','') || '|' || coalesce(j->>'reason','ok') from x$q$, p_month, p_ok, p_note)) $$;
create or replace function zz.pay(p_uid text, p_id text, p_month text, p_paid int) returns text language sql as $$
  select zz.as(p_uid, format($f$with x as (insert into public.salary_payments (id, "teacherId", month, gross, advance, deduction, "subBonus", net, paid, date)
     values (%L, 'IQX-901', %L, 0, 0, 0, 0, 0, %s, '2026-12-24') returning id) select id from x$f$, p_id, p_month, p_paid)) $$;
create or replace function zz.st(p_month text) returns text language sql as $$ select status from public.payroll_runs where id = p_month $$;

-- ===== M) eski tartibda yuborilgan dekabr — payroll-flow.sql qayta ishga tushiriladi (deploydagi kabi) =====
savepoint m0;
\set iqror_chain 1
\ir payroll-flow.sql
select zz.chk('M01 dekabr (eski tartibda yuborilgan) — «Qaytarilgan», izoh bilan',
  (select status || '|' || ("returnNote" like 'Yangi tartib:%') from public.payroll_runs where id = '2026-12'), '^returned\|true$');
select zz.chk('M02 qatorlari o''chmagan (2 ta, jami 5 000 000) va jurnalda nusxasi bor',
  (select count(*) || '|' || trim_scale(sum(payable)) from public.payroll_lines where "runId" = '2026-12') || '|'
  || (select step || '|' || jsonb_array_length(lines) from public.payroll_steps where "runId" = '2026-12'), '^2\|5000000\|migrate\|2$');
select zz.chk('M03 tasdiqlangan va to''langan oktabr o''zgarmagan',
  (select status || '|' || "approvedBy" || '|' || version from public.payroll_runs where id = '2026-10') || '|'
  || (select trim_scale(paid) from public.salary_payments where id = 'p_okt') || '|' || (select count(*) from public.payroll_steps where "runId" = '2026-10'), '^approved\|U_HR\|1\|2000000\|0$');
\ir payroll-flow.sql
select zz.chk('M04 fayl yana ishga tushirilsa — yangi yozuv yo''q (idempotent)', (select count(*)::text from public.payroll_steps), '^1$');
select zz.chk('M05 dekabrga hozir maosh yozib bo''lmaydi', zz.pay('U_KAS', 'p_m', '2026-12', 100000), '^ERR .*Direktor');

-- ===== T) tartib: HR yubormaguncha kassir tayyorlay olmaydi =====
select zz.chk('T01 HR yubormagan oyni kassir yubora olmaydi', zz.sub('U_KAS', '2026-11', 2000000), 'hr|HR');
select zz.chk('T02 yuborilmagan oyni Moliya menejeri ham, Direktor ham tasdiqlay olmaydi',
  zz.dec('U_FM', '2026-11', true, null) || ' ' || zz.dec('U_DIR', '2026-11', true, null), '^false\|draft\|not_submitted false\|draft\|not_submitted$');

-- ===== R) HR bosqichi — faqat HR menejer (yoki Direktor) =====
select zz.chk('R01 kassir, Moliya menejeri, buxgalter, g''aznachi, o''qituvchi va anonim HR nomidan yubora olmaydi',
  concat_ws(' ', left(zz.hr('U_KAS','2026-11'), 9), left(zz.hr('U_FM','2026-11'), 9), left(zz.hr('U_ACC','2026-11'), 9), left(zz.hr('U_TR','2026-11'), 9),
            left(zz.hr('U_TCH','2026-11'), 9), left(zz.hr(null,'2026-11'), 9)), '^(ERR 42501 ?){6}$');
select zz.chk('R02 HR menejer yuboradi', zz.hr('U_HR', '2026-11'), '^hr_sent\|ok$');
select zz.chk('R03 kelgusi oy yuborilmaydi', zz.hr('U_HR', '2027-01'), '^\|future$');

-- ===== R) tayyorlash — faqat kassir =====
select zz.chk('R04 Moliya menejeri, HR, buxgalter, Direktor, o''qituvchi vedomostni tayyorlay olmaydi',
  concat_ws(' ', left(zz.sub('U_FM','2026-11',2000000), 9), left(zz.sub('U_HR','2026-11',2000000), 9), left(zz.sub('U_ACC','2026-11',2000000), 9),
            left(zz.sub('U_DIR','2026-11',2000000), 9), left(zz.sub('U_TCH','2026-11',2000000), 9)), '^(ERR 42501 ?){5}$');
select zz.chk('R05 buxgalter HR yuborganini va qatorlarni ko''radi (payroll_flow, vedomost qatorlari buxgalter ko''rinishida)',
  zz.as('U_ACC', $q$select public.payroll_flow('2026-11')->>'status'$q$), '^hr_sent$');
select zz.chk('R06 kassir tayyorlab Moliya menejeriga yuboradi', zz.sub('U_KAS', '2026-11', 2000000) || ' ' || zz.st('2026-11'), '^true\|5000000\|ok submitted$');
select zz.chk('P01 Moliya menejeri tasdig''igacha to''lov yo''q — kassir, g''aznachi, Direktor',
  zz.pay('U_KAS','p1','2026-11',100000) || ' # ' || zz.pay('U_TR','p1','2026-11',100000) || ' # ' || zz.pay('U_DIR','p1','2026-11',100000), '^ERR .* # ERR .* # ERR ');
select zz.chk('T03 Direktor Moliya menejeri bosqichini o''tkazib yubora olmaydi', zz.dec('U_DIR', '2026-11', true, null) || ' ' || zz.st('2026-11'), '^false\|submitted\|stage submitted$');
select zz.chk('R07 HR, kassir, buxgalter, g''aznachi va o''qituvchi tasdiqlay olmaydi',
  concat_ws(' ', left(zz.dec('U_HR','2026-11',true,null), 9), left(zz.dec('U_KAS','2026-11',true,null), 9), left(zz.dec('U_ACC','2026-11',true,null), 9),
            left(zz.dec('U_TR','2026-11',true,null), 9), left(zz.dec('U_TCH','2026-11',true,null), 9)), '^(ERR 42501 ?){5}$');

-- ===== V) qaytarish =====
select zz.chk('V01 izohsiz qaytarib bo''lmaydi', zz.dec('U_FM', '2026-11', false, '  '), '^false\|\|note_required$');
select zz.chk('V02 Moliya menejeri izoh bilan kassirga qaytaradi', zz.dec('U_FM', '2026-11', false, 'Bir xodim summasi noto''g''ri') || ' ' || zz.st('2026-11'), '^true\|returned\|ok returned$');
select zz.sub('U_KAS', '2026-11', 2500000) as v03 \gset
select zz.chk('V03 kassir tuzatib (HR qayta yubormasdan) yana yuboradi; versiya 2', :'v03' || ' ' || (select version || zz.st('2026-11') from public.payroll_runs where id = '2026-11'), '^true\|5500000\|ok 2submitted$');
select zz.chk('V04 yuborilgan vedomost ustidan HR qayta yubormaydi', zz.hr('U_HR', '2026-11'), '^submitted\|status$');
select zz.sub('U_KAS', '2026-11', 9000000) as v05 \gset
select zz.chk('V05 kassir yuborilgan vedomostni o''zi almashtira olmaydi', :'v05' || ' ' || (select version from public.payroll_runs where id = '2026-11'), '^(false\|\||ERR ).* 2$');

-- ===== Moliya menejeri → Direktor =====
select zz.chk('T04 Moliya menejeri tasdiqlaydi — Direktor imzosiga', zz.dec('U_FM', '2026-11', true, null) || ' ' || zz.st('2026-11'), '^true\|fin_ok\|ok fin_ok$');
select zz.chk('P02 Moliya menejeri tasdig''i YETARLI EMAS: kassir, g''aznachi, Moliya menejeri, HR, Direktor ham maosh yoza olmaydi',
  concat_ws(' # ', zz.pay('U_KAS','p2','2026-11',100000), zz.pay('U_TR','p2','2026-11',100000), zz.pay('U_FM','p2','2026-11',100000), zz.pay('U_HR','p2','2026-11',100000), zz.pay('U_DIR','p2','2026-11',100000)),
  '^ERR .* # ERR .* # ERR .* # ERR .* # ERR ');
select zz.chk('T05 Moliya menejeri Direktor o''rniga yakuniy tasdiq bera olmaydi', zz.dec('U_FM', '2026-11', true, null) || ' ' || zz.st('2026-11'), '^false\|fin_ok\|stage fin_ok$');
select zz.chk('V06 Direktor ham izoh bilan qaytaradi', zz.dec('U_DIR', '2026-11', false, 'Izoh') || ' ' || zz.st('2026-11'), '^true\|returned\|ok returned$');
select zz.sub('U_KAS', '2026-11', 2000000) as v07 \gset
select zz.chk('V07 qaytarilgandan keyin tartib boshidan: kassir → Moliya menejeri (eski tasdiq o''chgan)',
  :'v07' || ' ' || (select coalesce("finBy", '-') from public.payroll_runs where id = '2026-11') || ' ' || zz.dec('U_DIR', '2026-11', true, null), '^true\|5000000\|ok - false\|submitted\|stage$');
select zz.chk('T06 Moliya menejeri, keyin Direktor tasdiqlaydi', zz.dec('U_FM', '2026-11', true, null) || ' ' || zz.dec('U_DIR', '2026-11', true, 'Imzolandi') || ' ' || zz.st('2026-11'),
  '^true\|fin_ok\|ok true\|approved\|ok approved$');
select zz.chk('T07 ikkinchi marta tasdiqlab / qaytarib bo''lmaydi', zz.dec('U_DIR', '2026-11', true, null) || ' ' || zz.dec('U_FM', '2026-11', false, 'x'), '^false\|approved\|not_submitted false\|approved\|not_submitted$');

-- ===== P) to'lov — Direktor tasdig'idan keyin =====
select zz.chk('P03 kassir maosh beradi', zz.pay('U_KAS', 'p3', '2026-11', 1500000), '^p3$');
select zz.chk('P04 vedomostdan ortiq berilmaydi (qolgan 500 000)', zz.pay('U_KAS', 'p4', '2026-11', 600000), '^ERR ');
select zz.chk('P05 HR, buxgalter va o''qituvchi maosh yoza olmaydi', concat_ws(' ', left(zz.pay('U_HR','p5','2026-11',1000), 9), left(zz.pay('U_ACC','p5','2026-11',1000), 9), left(zz.pay('U_TCH','p5','2026-11',1000), 9)), '^(ERR 42501 ?){3}$');
select zz.chk('P06 vedomostda yo''q odamga / boshqa oyga yo''q', zz.pay('U_KAS', 'p6', '2026-12', 1000), '^ERR ');

-- ===== S) o'z ishini o'zi tasdiqlamaydi =====
select zz.chk('S01 HR nomidan yuborgan odam (ikki rolli) kassir sifatida tayyorlay olmaydi',
  zz.hr('U_KAS2', '2026-12') || ' ' || zz.sub('U_KAS2', '2026-12', 2000000), '^hr_sent\|ok (false\|\|self|ERR 42501)');
select zz.chk('S02 dekabr: oy tugamagan bo''lsa ham kassir tayyorlaydi, tartib o''sha', zz.sub('U_KAS', '2026-12', 2000000), '^true\|');
-- (qo'shimcha lavozim qo'riqchisi buni taqiqlaydi — eski yozuv kabi, qo'riqchisiz qo'yiladi)
set local session_replication_role = replica;
update public.users set role = 'finance_mgr', "extraRoles" = '["director"]' where id = 'U_DIR2';
set local session_replication_role = origin;
select zz.chk('S03 ikki rolli odam ikkala bosqichni o''zi tasdiqlay olmaydi; boshqa Direktor — mumkin',
  zz.dec('U_DIR2', '2026-12', true, null) || ' ' || zz.dec('U_DIR2', '2026-12', true, null) || ' ' || zz.dec('U_DIR', '2026-12', true, null), '^true\|fin_ok\|ok (false\|(fin_ok)?\|(self|stage)) true\|approved\|ok$');

-- ===== qayta ochish =====
select zz.chk('V08 tasdiqlangan oyni faqat Direktor qayta ochadi',
  left(zz.as('U_FM', $q$select public.payroll_reopen('2026-12', 'x')->>'ok'$q$), 9) || ' ' || left(zz.as('U_KAS', $q$select public.payroll_reopen('2026-12', 'x')->>'ok'$q$), 9) || ' '
  || zz.as('U_DIR', $q$select public.payroll_reopen('2026-12', 'Tuzatish')->>'ok'$q$), '^ERR 42501 ERR 42501 true$');
select zz.chk('V09 qayta ochilgan oyga to''lov yana yopiq', zz.pay('U_KAS', 'p7', '2026-12', 1000), '^ERR ');

-- ===== J) jurnal =====
select zz.chk('J01 noyabr jurnali: har qadam, kim (rol) va tartib',
  (select string_agg(step || ':' || "byRole", ' ' order by seq) from public.payroll_steps where "runId" = '2026-11'),
  '^hr_send:hr submit:kassir return:finance_mgr submit:kassir fin_ok:finance_mgr return:director submit:kassir fin_ok:finance_mgr approve:director$');
select zz.chk('J02 har qadamda ism va vaqt bor', (select count(*)::text from public.payroll_steps where step <> 'migrate' and ("byName" is null or at is null or "byUid" is null)), '^0$');
select zz.chk('J03 brauzer rollari jurnalga yozolmaydi, o''zgartirolmaydi, o''chirolmaydi (Direktor ham)',
  concat_ws(' ', left(zz.as('U_DIR', $q$insert into public.payroll_steps (id, "runId", seq, step) values ('x','2026-11',99,'approve') returning id$q$), 9),
    left(zz.as('U_DIR', $q$update public.payroll_steps set note = 'x' returning id$q$), 9), left(zz.as('U_DIR', $q$delete from public.payroll_steps returning id$q$), 9)), '^(ERR 42501 ?){3}$');
select zz.chk('J04 baza egasi ham o''zgartirolmaydi (trigger)', left(zz.q($q$update public.payroll_steps set note = 'x' returning id$q$), 9), '^ERR 42501$');
select zz.chk('J05 vedomost holatini to''g''ridan-to''g''ri yozib «tasdiqlangan» qilib bo''lmaydi (kassir, Moliya menejeri, HR, Direktor)',
  concat_ws(' ', left(zz.as('U_KAS', $q$update public.payroll_runs set status = 'approved' where id = '2026-12' returning id$q$), 9), left(zz.as('U_FM', $q$update public.payroll_runs set status = 'approved' where id = '2026-12' returning id$q$), 9),
    left(zz.as('U_HR', $q$update public.payroll_runs set status = 'approved' where id = '2026-12' returning id$q$), 9), left(zz.as('U_DIR', $q$update public.payroll_runs set status = 'approved' where id = '2026-12' returning id$q$), 9)), '^((ERR 42501|<null>) ?){4}$');
select zz.chk('J05b holat o''zgarmagan', zz.st('2026-12'), '^draft$|^returned$|^hr_sent$');
select zz.chk('J06 o''qituvchi va anonim vedomostni ham, jurnalni ham ko''rmaydi',
  left(zz.as('U_TCH', $q$select public.payroll_flow('2026-11')->>'status'$q$), 9) || ' ' || zz.as('U_TCH', $q$select count(*)::text from public.payroll_steps$q$) || ' '
  || zz.as('U_TCH', $q$select count(*)::text from public.payroll_lines$q$) || ' ' || left(zz.as(null, $q$select public.payroll_flow('2026-11')->>'status'$q$), 9), '^ERR 42501 0 0 ERR 42501$');
select zz.chk('J07 sahifa javobida qatorlar nusxasi yo''q, ism va izoh bor',
  zz.as('U_HR', $q$select (f::text not like '%IQX-901%') || '|' || jsonb_array_length(f->'steps') || '|' || (f->'steps'->0->>'byName') from public.payroll_flow('2026-11') f$q$), '^true\|9\|Sinov Kadrlar$');

select zz.chk('ZZ yozilgan tekshiruvlar soni', (select count(*)::text from zz.res), '^' || :kutilgan || '$');
select case when ok then 'PASS ' || name else 'FAIL ' || name || E'\n     olindi:   ' || got || E'\n     kutilgan: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
