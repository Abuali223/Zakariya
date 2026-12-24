-- =====================================================================
-- test-doc-prints.sql — HUJJATLARNI QAYTA CHOP ETISH VA «NUSXA» sinovi (egasi, 2026-12-24; doc-prints.sql, kassa-day.sql):
--   K) har hujjat chiqarilgan kundan 3 kalendar kun asl, 4-kundan «copy» — sanani SERVER belgilaydi, chop etish soni ta'sir qilmaydi;
--   I) vedomost — tayyorlangan kundan 3 ISH kuni (shanba, yakshanba va maktab dam olish kunlari sanalmaydi), qayta tayyorlansa — yangidan;
--   R) kim qaysi hujjatni ko'radi; J) jurnal o'zgarmaydi; N) qoralama va kassa orderi bor yozuv — chop etilmaydi (o'z hujjati bor).
--   Sana — sinov soati (app.fin_clock). Ma'lumot to'qima. Migratsiya EMAS. FAQAT BO'SH sinov bazasida:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && (cd migration && psql -d sinov -X -f test-doc-prints.sql)
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\set kutilgan 29
begin;
do $g$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-doc-prints.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, verified, "extraRoles") values
  ('U_DIR','d@example.org','Sinov Direktor','director','active',true,'[]'), ('U_HR','h@example.org','Sinov Kadrlar','hr','active',true,'[]'),
  ('U_FM','f@example.org','Sinov Moliyachi','finance_mgr','active',true,'[]'), ('U_KAS','k@example.org','Sinov Kassir','kassir','active',true,'[]'),
  ('U_ACC','b@example.org','Sinov Buxgalter','accountant','active',true,'[]'), ('U_TCH','t@example.org','Sinov Oqituvchi','teacher','active',true,'[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, name = excluded.name;
insert into public.salary_payments (id, "teacherId", "teacherName", month, gross, net, paid, method, date, "createdAt") values
  ('sp1','IQX-901','Sinov Xodim Bir','2026-11',2000000,2000000,2000000,'card','2026-12-24','2026-12-24 23:30+05'),
  ('sp2','IQX-902','Sinov Xodim Ikki','2026-11',1000000,1000000,1000000,'cash','2026-12-24','2026-12-24 11:00+05');
insert into public.staff_advances (id, "teacherId", "teacherName", amount, month, method, date, "createdAt") values ('ad1','IQX-901','Sinov Xodim Bir',300000,'2026-12','card','2026-12-22','2026-12-22 11:00+05');
insert into public.expenses (id, category, amount, method, date, "createdAt") values ('ex1','Sinov',50000,'bank','2026-12-24','2026-12-24 11:00+05');
insert into public.payroll_runs (id, status, "preparedBy", "hrBy", "hrAt", "submittedAt", totals, version) values
  ('2026-11','fin_ok','U_KAS','U_HR','2026-12-24 09:00+05','2026-12-24 10:00+05','{"count":1,"payable":2000000}',1),
  ('2026-10','hr_sent',null,'U_HR','2026-12-24 09:00+05',null,'{}',0);
insert into public.cash_days (id, desk, day, status, opening, "openedBy", "openedAt") values ('cd_main_2026-12-24','main','2026-12-24','open',0,'U_KAS','2026-12-24 08:00+05');
insert into public.cash_docs (id, year, no, form, op, desk, "businessDay", "dayId", amount, "partyType", "partyName", basis, status, "clientRef", "postedAt", "createdAt", "requestedBy", "postedBy")
  select 'cd1',2026,7,'KO1',(select min(op) from public.fin_op_rules where op like '%tuition%'),'main','2026-12-24','cd_main_2026-12-24',500000,'other','Sinov To''lovchi','Sinov','posted','sinov-cd1','2026-12-24 12:00+05','2026-12-24 12:00+05','U_KAS','U_KAS';
update public.salary_payments set "cashDocId" = 'cd1' where id = 'sp2';
insert into app.fin_clock (id, t) values (1, '2026-12-24 18:00+05') on conflict (id) do update set t = excluded.t;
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
create or replace function zz.mark(p_uid text, p_kind text, p_id text) returns text language sql as $$
  select zz.as(p_uid, format('select public.doc_print_mark(%L, %L)->>''mode''', p_kind, p_id)) $$;
create or replace function zz.info(p_uid text, p_kind text, p_id text) returns text language sql as $$
  select zz.as(p_uid, format($q$with x as (select public.doc_print_info(%L, %L) j) select coalesce(j->>'mode', j->>'reason') || '|' || coalesce(j->>'validUntil','') || '|' || coalesce(j->>'prior','') from x$q$, p_kind, p_id)) $$;
create or replace function zz.clock(p text) returns void language sql as $$ update app.fin_clock set t = p::timestamptz where id = 1 $$;
create or replace function zz.modes() returns text language sql as $$
  select concat_ws(' ', zz.mark('U_KAS','doc','cd1'), zz.mark('U_KAS','salary','sp1'), zz.mark('U_KAS','expense','ex1'), zz.mark('U_KAS','payroll','2026-11')) $$;

-- ===== K / I) 24-dekabr (payshanba) — chiqarilgan kun =====
select zz.chk('K01 24-dekabr (1-kun): order, maosh varaqasi, xarajat, vedomost — asl', zz.modes(), '^original original original original$');
select zz.chk('K02 shu kuni ikkinchi va uchinchi marta ham — asl (chop etish soni emas, sana hal qiladi)', zz.modes() || ' / ' || zz.modes(), '^(original ?){4} / (original ?){4}$');
select zz.chk('K03 muddat: order va varaqa — 26-dekabrgacha; vedomost (payshanba, juma, dushanba) — 28-dekabrgacha',
  zz.info('U_KAS','doc','cd1') || ' ' || zz.info('U_KAS','salary','sp1') || ' ' || zz.info('U_KAS','payroll','2026-11'), '^original\|2026-12-26\|3 original\|2026-12-26\|3 original\|2026-12-28\|3$');
select zz.clock('2026-12-26 23:59:59+05');
select zz.chk('K04 26-dekabr 23:59 (3-kun) — hammasi asl', zz.modes(), '^(original ?){4}$');
select zz.clock('2026-12-27 00:00:01+05');
select zz.chk('K05 27-dekabr 00:00 (4-kun) — order va varaqalar «nusxa», vedomost hali asl (yakshanba — ish kuni emas)', zz.modes(), '^copy copy copy original$');
select zz.clock('2026-12-28 23:59:59+05');
select zz.chk('I01 28-dekabr (3-ish kuni) — vedomost asl', zz.mark('U_KAS','payroll','2026-11'), '^original$');
select zz.clock('2026-12-29 00:00:01+05');
select zz.chk('I02 29-dekabrdan — vedomost «nusxa»', zz.mark('U_KAS','payroll','2026-11'), '^copy$');
select zz.chk('I03 muddat o''tgani vedomost holatini o''zgartirmaydi', (select status from public.payroll_runs where id = '2026-11'), '^fin_ok$');
select zz.chk('I04 kechqurun 23:30 da yozilgan varaqa — Toshkent sanasi bo''yicha (24-dekabr)', zz.info('U_KAS','salary','sp1'), '^copy\|2026-12-26\|');
-- maktab dam olish kuni sanalmaydi
savepoint h;
insert into public.school_holidays (id, day, name) values ('2026-12-25', '2026-12-25', 'Sinov bayrami') on conflict do nothing;
select zz.info('U_KAS','payroll','2026-11') as i05 \gset
rollback to savepoint h;
select zz.chk('I05 25-dekabr dam olish kuni deb belgilansa — vedomost 29-dekabrgacha asl', :'i05', '^original\|2026-12-29\|');
-- qayta tayyorlangan vedomost — yangi hujjat, muddat yangidan
update public.payroll_runs set version = 2, "submittedAt" = '2026-12-29 09:00+05' where id = '2026-11';
select zz.chk('I06 qayta tayyorlangan vedomost — yangi hujjat: asl, 31-dekabrgacha, chop etish soni 0', zz.info('U_KAS','payroll','2026-11'), '^original\|2026-12-31\|0$');

-- ===== N) hujjat emas =====
select zz.chk('N01 tayyorlanmagan vedomost (qoralama) — chop etish belgisi berilmaydi', zz.info('U_KAS','payroll','2026-10') || ' ' || zz.mark('U_KAS','payroll','2026-10'), '^not_issued\|\| ERR 22023 ');
select zz.chk('N02 kassa orderi bor maosh yozuvi varaqa bilan chop etilmaydi (hujjati — order)', zz.mark('U_KAS','salary','sp2'), '^ERR 22023 ');
select zz.chk('N03 yo''q hujjat va noma''lum tur', zz.mark('U_KAS','salary','yoq') || ' ' || zz.mark('U_KAS','boshqa','cd1'), '^ERR 22023 .* ERR 42501 ');

-- ===== R) kim nimani chop etadi =====
select zz.chk('R01 HR: vedomost va maosh varaqasi — ha; kassa orderi, xarajat — yo''q',
  zz.mark('U_HR','payroll','2026-11') || ' ' || zz.mark('U_HR','salary','sp1') || ' ' || left(zz.mark('U_HR','doc','cd1'), 9) || ' ' || left(zz.mark('U_HR','expense','ex1'), 9), '^original copy ERR 42501 ERR 42501$');
select zz.chk('R02 buxgalter, Moliya menejeri va Direktor — order, vedomost, maosh, xarajat',
  concat_ws(' ', zz.mark('U_ACC','doc','cd1'), zz.mark('U_ACC','payroll','2026-11'), zz.mark('U_ACC','salary','sp1'), zz.mark('U_ACC','expense','ex1'), zz.mark('U_FM','doc','cd1'), zz.mark('U_FM','payroll','2026-11'),
    zz.mark('U_DIR','doc','cd1'), zz.mark('U_DIR','payroll','2026-11')), '^copy original copy copy copy original copy original$');
select zz.chk('R03 o''qituvchi va anonim — hech narsa', concat_ws(' ', left(zz.mark('U_TCH','doc','cd1'), 9), left(zz.mark('U_TCH','payroll','2026-11'), 9), left(zz.info('U_TCH','salary','sp1'), 9),
  left(zz.mark(null,'doc','cd1'), 9), left(zz.as('U_TCH', 'select public.doc_register()::text'), 9), left(zz.as(null, 'select public.doc_register()::text'), 9)), '^(ERR 42501 ?){6}$');
select zz.chk('R04 HR reyestrida — faqat vedomost, maosh va avans turlari', zz.as('U_HR', $q$select string_agg(k, ',' order by k) from jsonb_array_elements_text(public.doc_register()->'kinds') k$q$), '^advance,payroll,salary$');
select zz.chk('R05 Moliya menejerining o''zi yozgan yo''l bilan jadvallarni ochib bo''lmaydi: doc_prints brauzerga yopiq',
  left(zz.as('U_DIR', 'select count(*)::text from public.doc_prints'), 9) || ' ' || left(zz.as('U_KAS', $q$insert into public.doc_prints (kind, "docId", mode, "issuedOn", "validUntil") values ('salary','sp1','original','2026-12-29','2026-12-31') returning id$q$), 9), '^ERR 42501 ERR 42501$');

-- ===== Reyestr =====
select zz.chk('G01 kassir reyestri: 5 yozuv (order, vedomost, maosh, avans, xarajat); orderli maosh ikki marta chiqmaydi',
  zz.as('U_KAS', $q$select (r->>'total') || ' ' || (select string_agg(x->>'kind' || ':' || (x->>'id'), ',' order by x->>'kind') from jsonb_array_elements(r->'rows') x) from public.doc_register('{"from":"2026-12-01","to":"2026-12-31"}') r$q$),
  '^5 advance:ad1,doc:cd1,expense:ex1,payroll:2026-11,salary:sp1$');
select zz.chk('G02 reyestrdagi belgi chop etish belgisi bilan bir xil', zz.as('U_KAS', $q$select string_agg(x->>'kind' || ':' || (x->>'mode'), ',' order by x->>'kind') from jsonb_array_elements(public.doc_register('{"from":"2026-12-01","to":"2026-12-31"}')->'rows') x$q$),
  '^advance:copy,doc:copy,expense:copy,payroll:original,salary:copy$');
select zz.chk('G03 tur va qidiruv filtri; «%» belgisi — oddiy harf',
  zz.as('U_KAS', $q$select concat_ws(' ', public.doc_register('{"kind":"salary"}')->>'total', public.doc_register('{"q":"xodim bir"}')->>'total', public.doc_register('{"q":"%"}')->>'total', public.doc_register('{"q":"k-7"}')->>'total')$q$), '^1 2 0 1$');
select zz.chk('G04 davr: 24-dekabr — 4 yozuv; noto''g''ri davr — xato', zz.as('U_KAS', $q$select public.doc_register('{"from":"2026-12-24","to":"2026-12-24"}')->>'total'$q$) || ' '
  || left(zz.as('U_KAS', $q$select public.doc_register('{"from":"2026-12-24","to":"2026-12-01"}')->>'total'$q$), 9), '^3 ERR 22023$');

-- ===== J) jurnal =====
select zz.chk('J01 har chop etish yozilgan: kim, qachon, belgisi (maosh varaqasi)', (select count(*) || '|' || count(*) filter (where "byUid" is not null and "byName" is not null and at is not null) || '|' || count(distinct mode) from public.doc_prints where "docId" = 'sp1'),
  '^([0-9]+)\|\1\|2$');
select zz.chk('J02 order chop etishlari — kassa jurnalida (cash_prints), doc_prints''da emas', (select (count(*) > 5)::text from public.cash_prints where "docId" = 'cd1') || ' ' || (select count(*) from public.doc_prints where kind in ('doc','book')), '^true 0$');
select zz.chk('J03 ko''rish (info) jurnalga yozmaydi', (select count(*)::text from public.doc_prints where "docId" = 'ad1') || zz.info('U_KAS','advance','ad1') || (select count(*)::text from public.doc_prints where "docId" = 'ad1'), '^0copy\|2026-12-24\|00$');
select zz.chk('J04 jurnal o''zgarmaydi va o''chmaydi (baza egasi ham)', left(zz.q($q$update public.doc_prints set mode = 'original' returning id$q$), 9) || ' ' || left(zz.q('delete from public.doc_prints returning id'), 9), '^ERR 42501 ERR 42501$');
select zz.chk('J05 brauzer «asl» deb so''ray olmaydi — belgi faqat sanadan (kassa_print_mark, qayta berish bayrog''i bilan ham)', zz.as('U_KAS', $q$select public.kassa_print_mark('doc', 'cd1', true)->>'mode'$q$), '^copy$');
select zz.chk('J06 kassa hujjati chop etilganda o''zgarmaydi', (select status || '|' || trim_scale(amount) from public.cash_docs where id = 'cd1'), '^posted\|500000$');

select zz.chk('ZZ yozilgan tekshiruvlar soni', (select count(*)::text from zz.res), '^' || :kutilgan || '$');
select case when ok then 'PASS ' || name else 'FAIL ' || name || E'\n     olindi:   ' || got || E'\n     kutilgan: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
