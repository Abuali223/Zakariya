-- =====================================================================
-- test-rpc-qamrov.sql — boshqa to'plamlarda chaqirilmaydigan funksiyalar: rol, chegara va takror chaqiruv sinovi.
--   (B) 100 ball bonusi qarori; (S) kasallik ma'lumotnomasi qarori; (C) chegirma so'rovini bekor qilish; (R) tavsiya; (P) vedomostni o'zi
--   tayyorlagan odam tasdiqlay olmaydi; (Q) qaytarish PIN holati; (K) kamera yordamchilari; (T) Telegram va server funksiyalari.
--   FAQAT bo'sh sinov bazasida (to'liq zanjirdan keyin). Hammasi bitta tranzaksiyada, oxirida ROLLBACK. Ismlar to'qima.
--     psql -d <baza> -X -f migration/test-rpc-qamrov.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin if exists (select 1 from public.students) then raise exception 'test-rpc-qamrov.sql: faqat bo''sh sinov bazasida'; end if; end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    if p_q ~* '^\s*(insert|update|delete)' then execute 'with x as (' || p_q || ' returning 1) select count(*) from x' into r; else execute p_q into r; end if;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;

create or replace function zz.srv(p_q text) returns text language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true); execute 'set local role service_role';
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate; end;
  execute 'reset role'; perform set_config('request.jwt.claims', '', true); return coalesce(r, '<null>');
end $$;

set local session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles", "assignedClasses", "homeroomClasses") values
  ('U_DIR', 'd@x', 'director', 'active', '[]', '[]', '[]'), ('U_FM', 'f@x', 'finance_mgr', 'active', '[]', '[]', '[]'), ('U_FK', 'fk@x', 'finance_mgr', 'active', '["kassir"]', '[]', '[]'),
  ('U_KAS', 'k@x', 'kassir', 'active', '[]', '[]', '[]'), ('U_ZAV', 'z@x', 'zavuch', 'active', '[]', '[]', '[]'), ('U_NUR', 'n@x', 'nurse', 'active', '[]', '[]', '[]'),
  ('U_NUR2', 'n2@x', 'nurse', 'active', '[]', '[]', '[]'), ('U_REC', 'r@x', 'reception', 'active', '[]', '[]', '[]'), ('U_MKT', 'm@x', 'marketing_mgr', 'active', '[]', '[]', '[]'),
  ('U_HR', 'h@x', 'hr', 'active', '[]', '[]', '[]'), ('U_TCH', 't@x', 'teacher', 'active', '[]', '["uz-5-A"]', '[]'), ('U_PAR', 'p@x', 'parent', 'active', '[]', '[]', '[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, "extraRoles" = excluded."extraRoles";
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "cameraId", "order", pauses) values
  ('q1', 'Q-1', 'Sinov A', 5, 'A', 'uz', '801', 1, '[]'), ('q2', 'Q-2', 'Sinov B', 5, 'A', 'uz', '802', 2, '[]'), ('q3', 'Q-3', 'Sinov C', 6, 'A', 'uz', null, 3, '[]');
insert into public.staff (id, "staffId", name, position, "cameraId") values ('x1', 'IQX-901', 'Sinov Xodim', 'Xodim', '803');
insert into public.monitoring (id, "studentId", "classKey", subject, period, score, status)   -- 5-sinfda talab qilingan hamma fan
  select x.sid || '__2030-01__' || g, x.sid, 'uz-5-A', g, '2030-01', x.b, 'approved' from (values ('Q-1', 100), ('Q-2', 90)) x(sid, b), unnest(app.mon_disc_slugs(5, 'uz')) g;
insert into public.monitoring_bonus (id, "studentId", period, status, "proposedBy", "proposedAt", "decideDeadline", late) values
  ('Q-1__2030-01', 'Q-1', '2030-01', 'proposed', 'U_ZAV', now(), now() + interval '1 day', false), ('Q-2__2030-01', 'Q-2', '2030-01', 'proposed', 'U_ZAV', now(), now() + interval '1 day', false),
  ('Q-1__2030-02', 'Q-1', '2030-02', 'proposed', 'U_DIR', now(), now() + interval '1 day', false), ('Q-1__2030-03', 'Q-1', '2030-03', 'proposed', 'U_ZAV', now(), now() - interval '1 day', false);
insert into public.sick_notes (id, "studentId", "fromDay", "toDay", "schoolDays", status, "enteredBy") values
  ('n1', 'Q-1', '2030-01-07', '2030-01-08', '["2030-01-07","2030-01-08"]', 'pending', 'U_NUR'), ('n2', 'Q-1', '2030-01-09', '2030-01-09', '["2030-01-09"]', 'pending', 'U_NUR'),
  ('n3', 'Q-2', '2030-01-09', '2030-01-09', '["2030-01-09"]', 'pending', 'U_FM');
insert into public.attendance (id, "studentId", "classKey", month, days) values ('Q-1__2030-01', 'Q-1', 'uz-5-A', '2030-01', '{"07":"sick","08":"present"}'), ('Q-2__2030-01', 'Q-2', 'uz-5-A', '2030-01', '{"07":"present"}');
insert into public.staff_checkins (id, "personId", status, ts, day) values ('c1', '801', 'in', '2030-01-08 08:05+05', '2030-01-08'), ('c2', '801', 'out', '2030-01-08 07:00+05', '2030-01-08'),
  ('c3', '803', 'in', '2030-01-08 07:50+05', '2030-01-08'), ('c4', '802', 'in', '2030-01-08 08:10+05', '2030-01-08');
insert into public.discount_requests (id, "studentId", kind, status, "requestedBy") values ('d1', 'Q-1', 'social', 'pending', 'U_REC'), ('d2', 'Q-1', 'social', 'pending', 'U_REC'), ('d3', 'Q-1', 'social', 'approved', 'U_REC');
insert into public.payroll_runs (id, status, "preparedBy") values ('2026-01', 'submitted', 'U_FK');
insert into public.invoices (id, "studentId", month, amount, "paidAmount", status) values ('Q-1__2030-01', 'Q-1', '2030-01', 1000, 1000, 'paid'), ('Q-2__2030-01', 'Q-2', '2030-01', 3000, 3000, 'paid'), ('Q-3__2030-01', 'Q-3', '2030-01', 9000, 0, 'pending');
insert into public.telegram_links (id, uid, kind, status, "tgUserId", "chatId", prefs) values ('tl1', 'U_PAR', 'parent', 'active', 5001, 6001, '{}'), ('tl2', 'U_PAR', 'parent', 'active', 5002, 6002, '{}');
insert into auth.users (id, email) values ('00000000-0000-4000-8000-000000000901', 'Qamrov@Example.org');
set local session_replication_role = origin;

-- ---------- B) 100 ball bonusi ----------
select zz.chk('B1 bonusni faqat Direktor hal qiladi', left(zz.as('U_FM', $q$select public.bonus_decide('Q-1__2030-01', true)$q$), 9) || left(zz.as('U_ZAV', $q$select public.bonus_decide('Q-1__2030-01', true)$q$), 9), '^ERR 42501ERR 42501$');
select zz.chk('B2 rad etish — izoh shart; o''zi taklif qilganini hal qila olmaydi; muddati o''tgani — izoh shart',
  zz.as('U_DIR', $q$select public.bonus_decide('Q-1__2030-01', false, ' ') ->> 'reason'$q$) || zz.as('U_DIR', $q$select public.bonus_decide('Q-1__2030-02', true) ->> 'reason'$q$) || zz.as('U_DIR', $q$select public.bonus_decide('Q-1__2030-03', true) ->> 'reason'$q$),
  '^note_requiredselfnote_required$');
select zz.chk('B3 ball 100 dan tushgan bo''lsa — tasdiqlanmaydi', zz.as('U_DIR', $q$select public.bonus_decide('Q-2__2030-01', true)$q$) || (select status from public.monitoring_bonus where id = 'Q-2__2030-01'), '"reason": "changed".*proposed$');
select zz.as('U_DIR', $q$select public.bonus_decide('Q-1__2030-01', true)$q$) as b4 \gset
select zz.chk('B4 tasdiq yoziladi, ikkinchi marta — yo''q', :'b4' || (select status || ':' || "decidedBy" from public.monitoring_bonus where id = 'Q-1__2030-01') || zz.as('U_DIR', $q$select public.bonus_decide('Q-1__2030-01', false, 'x') ->> 'reason'$q$), '"ok": true.*approved:U_DIRnot_pending$');
select zz.chk('B5 muddati o''tgan nomzod: faqat Direktor, izoh bilan, muddat o''tgach, ball yetsa',
  left(zz.as('U_FM', $q$select public.bonus_decide_expired('Q-2', '2020-01', true, 'x')$q$), 9) || zz.as('U_DIR', $q$select public.bonus_decide_expired('Q-2', '2020-01', true, '') ->> 'reason'$q$)
  || zz.as('U_DIR', $q$select public.bonus_decide_expired('Q-2', '2099-01', true, 'x') ->> 'reason'$q$) || zz.as('U_DIR', $q$select public.bonus_decide_expired('Q-2', '2020-01', true, 'x') ->> 'reason'$q$),
  '^ERR 42501note_requirednot_expirednot_eligible$');
select zz.as('U_DIR', $q$select public.bonus_decide_expired('Q-2', '2020-01', false, 'Sabab') ->> 'status'$q$) || zz.as('U_DIR', $q$select public.bonus_decide_expired('Q-2', '2020-01', false, 'Sabab') ->> 'reason'$q$) as b6 \gset
select zz.chk('B6 rad yoziladi, takror — yo''q', :'b6', '^rejectedalready$');

-- ---------- S) ma'lumotnoma ----------
select zz.chk('S1 tasdiqlovchi — faqat Moliya menejeri / Direktor', left(zz.as('U_NUR', $q$select public.review_sick_note('n1', 'approved')$q$), 9) || left(zz.as('U_KAS', $q$select public.review_sick_note('n1', 'approved')$q$), 9) || left(zz.as('U_NUR', $q$select public.sick_note_checks('n1')$q$), 9), '^(ERR 42501){3}$');
select zz.chk('S2 rad — izoh bilan; o''zi kiritganini tasdiqlamaydi; noto''g''ri qaror', zz.as('U_FM', $q$select public.review_sick_note('n1', 'rejected', '') ->> 'reason'$q$) || zz.as('U_FM', $q$select public.review_sick_note('n3', 'approved') ->> 'reason'$q$) || left(zz.as('U_FM', $q$select public.review_sick_note('n1', 'zz')$q$), 9), '^note_requiredselfERR 22023$');
select zz.chk('S3 solishtirish: davomat belgisi va birinchi kirish (chiqish hisobga olinmaydi)', zz.as('U_FM', $q$select public.sick_note_checks('n1')$q$), '"day": "2030-01-07", "mark": "sick", "firstIn": null.*"mark": "present", "firstIn": "2030-01-08T(03:05:00\+00:00|08:05:00\+05:00)');
select zz.as('U_FM', $q$select public.review_sick_note('n1', 'approved') ->> 'status'$q$) || zz.as('U_FM', $q$select public.review_sick_note('n1', 'rejected', 'x') ->> 'reason'$q$) as s4 \gset
select zz.chk('S4 tasdiq bir marta', :'s4' || (select status || "reviewedBy" from public.sick_notes where id = 'n1'), '^approvednot_pendingapprovedU_FM$');
select zz.as('U_NUR2', $q$select public.withdraw_sick_note('n2') ->> 'reason'$q$) || zz.as('U_NUR', $q$select public.withdraw_sick_note('n2') ->> 'ok'$q$) || zz.as('U_NUR', $q$select public.withdraw_sick_note('n1') ->> 'reason'$q$) || left(zz.as('U_REC', $q$select public.withdraw_sick_note('n1')$q$), 9) as s5 \gset
select zz.chk('S5 qaytarib olish: faqat o''zi kiritgan, kutilayotgan', :'s5', '^not_ownertruenot_pendingERR 42501$');
select zz.chk('S6 oydagi «Bemor» belgilari: hamshira / O''IBDO'' / Direktor; oy tekshiriladi', zz.as('U_NUR', $q$select public.attendance_sick_marks('2030-01')$q$) || left(zz.as('U_TCH', $q$select public.attendance_sick_marks('2030-01')$q$), 9) || left(zz.as('U_NUR', $q$select public.attendance_sick_marks('2030-1')$q$), 9), '^\[\{"days": \["07"\], "classKey": "uz-5-A", "studentId": "Q-1"\}\]ERR 42501ERR 22023$');

-- ---------- C, R) chegirma so'rovi, tavsiya ----------
select zz.as('U_FM', $q$select public.cancel_discount_request('d1')$q$) || zz.as('U_REC', $q$select public.cancel_discount_request('d1') ->> 'ok'$q$) || zz.as('U_DIR', $q$select public.cancel_discount_request('d2') ->> 'ok'$q$)
  || zz.as('U_DIR', $q$select public.cancel_discount_request('d3') ->> 'reason'$q$) || zz.as('U_DIR', $q$select public.cancel_discount_request('yoq') ->> 'reason'$q$) as c1 \gset
select zz.chk('C1 so''rovni so''ragan odam yoki Direktor bekor qiladi; tasdiqlangani — yo''q', :'c1' || (select string_agg(status, ',' order by id) from public.discount_requests), '^ERR 42501.*truetruenot_pendingnot_foundcanceled,canceled,approved$');
select zz.as('U_TCH', $q$select public.referral_register('Q-3', 'Q-1')$q$) || zz.as('U_REC', $q$select public.referral_register('Q-3', 'Q-3') ->> 'reason'$q$) || zz.as('U_REC', $q$select public.referral_register('Q-3', 'YOQ') ->> 'reason'$q$)
  || zz.as('U_REC', $q$select public.referral_register('Q-3', 'Q-1') ->> 'ok'$q$) as r1 \gset
select zz.chk('R1 tavsiya: huquq, o''ziga — yo''q, topilmagan — yo''q; yoziladi va kartada ko''rinadi', :'r1' || (select "referrerId" || ':' || status from public.referral_requests where id = 'Q-3') || (select "referrerId" from public.student_private where id = 'q3'), '^ERR 42501.*selfnot_foundtrueQ-1:pending_paymentQ-1$');
update public.referral_requests set status = 'approved' where id = 'Q-3';
select zz.chk('R2 tasdiqlangan tavsiya almashtirilmaydi', zz.as('U_REC', $q$select public.referral_register('Q-3', 'Q-2') ->> 'reason'$q$), '^already$');

-- ---------- P, Q) vedomost, PIN ----------
select zz.chk('P1 o''zi tayyorlagan vedomostni (Moliya menejeri + kassir) o''zi tasdiqlamaydi', zz.as('U_FK', $q$select public.payroll_decide('2026-01', true, null) ->> 'reason'$q$) || (select status from public.payroll_runs where id = '2026-01'), '^selfsubmitted$');
select zz.chk('P2 … o''zi izoh bilan qaytara ham olmaydi; boshqa Moliya menejeri tasdiqlaydi', zz.as('U_FK', $q$select public.payroll_decide('2026-01', false, 'x') ->> 'reason'$q$) || zz.as('U_FM', $q$select public.payroll_decide('2026-01', true, null) ->> 'status'$q$), '^selffin_ok$');
select zz.chk('Q1 qaytarish PIN holati: faqat Direktor, faqat bor / yo''q', zz.as('U_DIR', 'select public.refund_pin_status()') || left(zz.as('U_FM', 'select public.refund_pin_status()'), 9), '^falseERR 42501$');

-- ---------- K) kamera, marketing, ID ----------
select zz.chk('K1 kamera egasi: o''quvchi ismi faqat ruxsatli rollarga', zz.as('U_REC', $q$select public.camera_owners('801') #>> '{0,name}'$q$) || '/' || zz.as('U_HR', $q$select coalesce(public.camera_owners('801') #>> '{0,name}', '-') || (public.camera_owners('801') #>> '{0,coll}')$q$) || '/' || zz.as('U_PAR', $q$select public.camera_owners('801')$q$), '^Sinov A/-students/<null>$');
select zz.chk('K2 skanlari bormi', zz.as('U_HR', $q$select public.camera_has_scans(' 801 ')$q$) || zz.as('U_HR', $q$select public.camera_has_scans('999')$q$) || zz.as('U_PAR', $q$select public.camera_has_scans('801')$q$), '^truefalse<null>$');
select zz.chk('K3 kamera kunlari: faqat xodimlar; oraliq tekshiriladi', zz.as('U_HR', $q$select public.camera_days('2030-01-01', '2030-01-31')$q$) || left(zz.as('U_TCH', $q$select public.camera_days('2030-01-01', '2030-01-31')$q$), 9) || left(zz.as('U_HR', $q$select public.camera_days('2030-01-01', '2030-06-01')$q$), 9), '^\{"days": \{"2030-01-08": \["803"\]\}, "tracked": 1\}ERR 42501ERR 22023$');
select zz.chk('K4 sinf kelishi: faqat kirish, faqat o''z sinfi', zz.as('U_DIR', $q$select string_agg("studentId" || to_char("firstIn" at time zone 'Asia/Tashkent', 'HH24:MI'), ',' order by 1) from public.class_arrivals('uz-5-A', '2030-01-08')$q$) || '/' || zz.as('U_TCH', $q$select count(*) from public.class_arrivals('uz-5-A', '2030-01-08')$q$) || zz.as('U_KAS', $q$select count(*) from public.class_arrivals('uz-5-A', '2030-01-08')$q$), '^Q-108:05,Q-208:10/20$');
select zz.chk('K5 marketing: faqat son va o''rtacha', zz.as('U_MKT', 'select public.marketing_fee_stats()') || left(zz.as('U_TCH', 'select public.marketing_fee_stats()'), 9), '^\{"avgPaid": 2000, "paidCount": 2\}ERR 42501$');
select zz.chk('K6 xodim ID''sining eng kattasi: Direktor / HR; boshqaga 0', zz.as('U_HR', $q$select public.payroll_id_high_water('IQX-')$q$) || '/' || zz.as('U_TCH', $q$select public.payroll_id_high_water('IQX-')$q$) || '/' || zz.as('U_HR', $q$select public.payroll_id_high_water('zz')$q$), '^901/0/0$');

-- ---------- M) moliya ekranlari uchun yengil qatorlar: huquq aynan jadvalniki ----------
insert into public.users (id, email, role, status, "extraRoles") values ('U_ACC', 'ac@x', 'accountant', 'active', '[]') on conflict (id) do update set role = excluded.role;
delete from public.payments; delete from public.invoices;
insert into public.invoices (id, "studentId", month, amount, "paidAmount", status) values ('mi1', 'Q-1', '2030-01', 100, 40, 'partial'), ('mi2', 'Q-2', '2030-01', 200, 0, 'pending');
insert into public.payments (id, "studentId", provider, amount, status, "payerName", "payerPhone", raw) values ('mp1', 'Q-1', 'cash', 40, 'applied', 'Sinov To''lovchi', '998', '{"manual": true, "date": "2030-01-05", "note": "maxfiy"}');
select string_agg(u || '=' || left(zz.as(u, $q$select json_array_length(public.fin_rows_lite('invoices') -> 'rows')::text$q$), 9) || '/' || left(zz.as(u, $q$select json_array_length(public.fin_rows_lite('payments') -> 'rows')::text$q$), 9), ' ' order by u) as m1
  from unnest(array['U_ACC', 'U_DIR', 'U_FM', 'U_KAS', 'U_REC', 'U_TCH', 'U_PAR']) u \gset
select zz.chk('M1 qatorlar: Direktor, moliya, kassir, buxgalter — hammasi; qabulxona — faqat faktura; o''qituvchi va ota-ona — rad', :'m1',
  '^U_ACC=2/1 U_DIR=2/1 U_FM=2/1 U_KAS=2/1 U_PAR=ERR 42501/ERR 42501 U_REC=2/ERR 42501 U_TCH=ERR 42501/ERR 42501$');
select zz.chk('M2 to''lov kuni kalitlari bor, izoh va telefon yo''q; buxgalterga to''lovchi ismi berilmaydi',
  zz.as('U_DIR', $q$select public.fin_rows_lite('payments') #>> '{rows,0}'$q$) || ' ~ ' || zz.as('U_ACC', $q$select public.fin_rows_lite('payments') #>> '{rows,0}'$q$),
  '^\["mp1", "Q-1", "cash", 40, "applied", .*"Sinov To''lovchi", \{"date": "2030-01-05", "manual": true\}\] ~ ((?!lovchi|maxfiy|998).)*$');
select zz.chk('M3 boshqa jadval so''ralmaydi', zz.as('U_DIR', $q$select public.fin_rows_lite('users')::text$q$), '^ERR 22023');

-- ---------- T) faqat server chaqiradigan funksiyalar ----------
select zz.chk('T1 sahifa ularni chaqira olmaydi', (select string_agg(distinct zz.as('U_DIR', q)::char(9), ',') from unnest(array['select public.tg_prefs(5001)', 'select public.tg_status(''U_PAR'')', 'select public.tg_stop(5001)', 'select public.tg_seen_update(1)',
  'select public.tg_blocked(6001)', 'select public.auth_uid_by_email(''qamrov@example.org'')', 'select public.hik_next_employee_no()']) q), '^ERR 42501$');
select zz.srv($q$select public.tg_prefs(5001, 'debt')$q$) || zz.srv($q$select public.tg_prefs(5001, 'zz')$q$) || zz.srv('select public.tg_prefs(9999)') as t2 \gset
select zz.chk('T2 xabar turi yoqiladi / o''chiriladi; noma''lum tur — xato; bog''lanmagan — null', :'t2', '"debt": false.*ERR 22023<null>$');
select zz.srv('select public.tg_seen_update(777)') || zz.srv('select public.tg_seen_update(777)') || zz.srv('select public.tg_blocked(6001)') || zz.srv('select public.tg_stop(5002)') || zz.srv('select public.tg_stop(5002)') as t3 \gset
select zz.chk('T3 takror xabar aniqlanadi; bloklangan va to''xtatilgan chat', :'t3' || (select string_agg(status, ',' order by id) from public.telegram_links where id in ('tl1', 'tl2')), '^truefalse110blocked,unlinked$');
select zz.chk('T4 hisob email bo''yicha (katta-kichik harf farqsiz); terminal uchun keyingi raqam', zz.srv($q$select public.auth_uid_by_email('qamrov@example.org')$q$) || '/' || zz.srv('select public.hik_next_employee_no()') || '/' || zz.srv($q$select public.tg_status('U_PAR') is not null$q$), '000000000901/804/true$');

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else ' — olindi: ' || coalesce(got, '<null>') || ' | kutilgan: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
