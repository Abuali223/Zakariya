-- =====================================================================
-- test-baza-cheklov.sql — ma'lumot butunligi va bir amalda saqlash sinovi (baza-cheklov.sql, bir-amalda.sql, change-log.sql, admission-crm.sql):
--   (A) noto'g'ri summa / sana / oy / holat rad etiladi, to'g'risi o'tadi; eski buzuq qator ishlatilaveradi;
--   (B) takror o'quvchi ID'si va bitta oyga ikkinchi faktura; (C) pul turgan faktura o'chirilmaydi / ko'chirilmaydi, yo'q o'quvchiga yozilmaydi;
--   (D) o'zgarishlar tarixi: sana, usul, izoh; jurnal yozilmasa iz qoladi; (E) o'chirilgan karta va pul yozuvining to'liq nusxasi;
--   (F) davomat kuni, sinf rahbari, narx jadvali; (G) ta'til xabari, o'rinbosarlik oyi; (H) indekslar va jonli yangilanish.
--   FAQAT bo'sh sinov bazasida (to'liq zanjirdan keyin). Hammasi bitta tranzaksiyada, oxirida ROLLBACK. Ismlar to'qima.
--     psql -d <baza> -X -f migration/test-baza-cheklov.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin if exists (select 1 from public.students) then raise exception 'test-baza-cheklov.sql: faqat bo''sh sinov bazasida'; end if; end $g$;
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
create or replace function zz.try(p_q text) returns text language plpgsql as $$ begin execute p_q; return 'o''tdi'; exception when others then return sqlstate; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;

set local session_replication_role = replica;
insert into public.users (id, email, role, status, "homeroomClasses", "assignedClasses", "extraRoles") values
  ('U_DIR', 'd@x', 'director', 'active', '[]', '[]', '[]'), ('U_FM', 'f@x', 'finance_mgr', 'active', '[]', '[]', '[]'), ('U_ACC', 'a@x', 'accountant', 'active', '[]', '[]', '[]'),
  ('U_HR', 'h@x', 'hr', 'active', '[]', '[]', '[]'), ('U_REC', 'r@x', 'reception', 'active', '[]', '[]', '[]'),
  ('U_K1', 'k1@x', 'kurator', 'active', '["uz-5-A"]', '["uz-5-A"]', '[]'), ('U_K2', 'k2@x', 'kurator', 'active', '[]', '[]', '[]'),
  ('U_T1', 't1@x', 'teacher', 'active', '["uz-6-A"]', '["uz-5-A"]', '["kurator"]')
on conflict (id) do update set role = excluded.role, status = excluded.status;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('b1', 'T-1', 'Sinov A', 5, 'A', 'uz', '', 1, '[]'), ('b2', 'T-2', 'Sinov B', 5, 'A', 'uz', '', 2, '[]'), ('b3', null, 'Sinov C', 5, 'A', 'uz', '', 3, '[]');
insert into public.invoices (id, "studentId", month, amount, "paidAmount", status) values
  ('T-1__2030-01', 'T-1', '2030-01', 100000, 100000, 'paid'), ('T-1__2030-02', 'T-1', '2030-02', 100000, 40000, 'partial'), ('T-1__2030-03', 'T-1', '2030-03', 100000, 0, 'pending'),
  ('T-1__2030-04', 'T-1', '2030-04', 100000, 0, 'canceled');
insert into public.teachers (id, "teacherId", name, phone) values ('t1', 'IQT-T1', 'Sinov Ustoz', '998000000001');
insert into public.staff (id, "staffId", name, position) values ('st1', 'IQX-T1', 'Sinov Xodim', 'Xodim'), ('st2', 'IQX-T2', 'Sinov Xodim 2', 'Xodim');
insert into public.price_table (id, grade, lang, amount) values ('uz-5', 5, 'uz', 1000);
insert into public.payroll_runs (id, status) values ('2029-12', 'approved');
set local session_replication_role = origin;

-- ---------- A) qiymatlar ----------
select zz.chk('A1 xarajat: ' || x.n, zz.as('U_FM', format('insert into public.expenses (id, date, month, category, amount, method) values (%L, %L, %L, ''Boshqa'', %L, ''bank'')', 'a1' || x.n, x.d, x.m, x.a)), x.p)
  from (values ('NaN', '2030-01-05', '2030-01', 'NaN', '^ERR 23514'), ('manfiy', '2030-01-05', '2030-01', '-5000', '^ERR 23514'), ('nol', '2030-01-05', '2030-01', '0', '^1$'),
               ('cheksiz', '2030-01-05', '2030-01', 'Infinity', '^ERR 23514'), ('yo''q oy', '', 'zzz', '100', '^ERR 23514'), ('13-oy', '2030-13-40', '2030-01', '100', '^ERR (23514|22008|22007)'),
               ('to''g''ri', '2030-01-05', '2030-01', '5000', '^1$')) x(n, d, m, a, p);
select zz.chk('A2 oylik maosh hisobi qatori 0 bo''la oladi', zz.as('U_DIR', $q$insert into public.expenses (id, date, month, category, amount) values ('payroll__2030-01', '2030-01-01', '2030-01', 'Maosh', 0)$q$), '^1$');
select zz.chk('A3 faktura: ' || x.n, zz.as('U_DIR', format('insert into public.invoices (id, "studentId", month, amount, status) values (%L, ''T-2'', %L, %L, %L)', 'T-2__' || x.m, x.m, x.a, x.s)), x.p)
  from (values ('NaN', '2030-01', 'NaN', 'pending', '^ERR 23514'), ('manfiy', '2030-01', '-5', 'pending', '^ERR 23514'), ('holat', '2030-01', '5', 'zzz', '^ERR (23514|42501)'),
               ('13-oy', '2030-13', '5', 'pending', '^ERR 23514'), ('to''g''ri', '2030-01', '5', 'pending', '^1$')) x(n, m, a, s, p);
select zz.chk('A4 qaytarish: manfiy summa rad', zz.as('U_DIR', $q$insert into public.refunds (id, target, "targetId", "studentId", amount, reason) values ('a4', 'credit', 'T-1', 'T-1', -5, 'x')$q$), '^ERR (23514|42501)');
select zz.chk('A5 hamma cheklov tasdiqlangan (toza baza)', (select count(*)::text from pg_constraint where contype = 'c' and not convalidated and connamespace = 'public'::regnamespace), '^0$');
-- eski (tekshiruvdan oldin yozilgan) buzuq qatorlar: o'zgarmagan ustun qayta tekshirilmaydi — qator ishlatilaveradi
set local session_replication_role = replica;
insert into public.expenses (id, date, month, category, amount, method, kind) values ('eski_manfiy', '2026-12-05', '2026-12', 'Boshqa', -7, 'bank', 'expense'),
  ('eski_sana', '2026-12-05T00:00:00', '2026-12', 'Boshqa', 7000, 'bank', 'expense'), ('eski_oy', '2026-12-05', 'dekabr', 'Boshqa', 7000, 'bank', 'expense'), ('eski_nan', '2026-12-05', '2026-12', 'Boshqa', 'NaN', 'bank', 'expense');
insert into public.invoices (id, "studentId", month, amount, "paidAmount", status) values ('eski_f1', 'T-2', '2031-13', 100, 0, 'zzz'), ('eski_f2', 'T-2', '2031-02', -5, 0, 'pending');
insert into public.refunds (id, target, "targetId", "studentId", amount, reason, month) values ('eski_r', 'credit', 'T-1', 'T-1', -3, 'x', 'dekabr');
set local session_replication_role = origin;
select zz.chk('A6 eski buzuq xarajat: boshqa ustunni tahrirlash — o''tadi: ' || x, zz.as('U_DIR', format($q$update public.expenses set note = 'izoh' where id = %L$q$, x)), '^1$') from unnest(array['eski_manfiy', 'eski_sana', 'eski_oy', 'eski_nan']) x;
select zz.chk('A6b … yil yakunidagi tasnif (statiya) — o''tadi: ' || x, zz.as('U_ACC', format($q$select public.fin_exp_classify('[{"id":"%s","articleId":"EX-01","note":"izoh"}]')$q$, x)), '"ok": true')
  from unnest(array['eski_manfiy', 'eski_sana']) x;
select zz.chk('A6c … qiymatning o''zi o''zgarmagan', (select string_agg(id || '=' || amount || '/' || date, ' ' order by id) from public.expenses where id like 'eski%'),
  '^eski_manfiy=-7/2026-12-05 eski_nan=NaN/2026-12-05 eski_oy=7000/2026-12-05 eski_sana=7000/2026-12-05T00:00:00$');
select zz.chk('A6d eski buzuq faktura va qaytarish: boshqa ustun — o''tadi', zz.as('U_DIR', $q$update public.invoices set "discountInfo" = 'x' where id in ('eski_f1', 'eski_f2')$q$) || zz.as('U_DIR', $q$update public.refunds set reason = 'y' where id = 'eski_r'$q$), '^2(1|0|ERR 42501.*)$');
select zz.chk('A6e … to''liq qatorli saqlash (upsert, sahifa shunday yozadi) — o''tadi', zz.as('U_DIR', $q$insert into public.expenses (id, date, month, category, amount, method, note) values ('eski_manfiy', '2026-12-05', '2026-12', 'Boshqa', -7, 'bank', 'z') on conflict (id) do update set note = excluded.note, amount = excluded.amount$q$), '^1$');
select zz.chk('A7 eski qatorning o''sha ustuniga yana buzuq qiymat — rad, sababi o''zbekcha', zz.as('U_DIR', $q$update public.expenses set amount = -8 where id = 'eski_manfiy'$q$) || '#' || zz.as('U_DIR', $q$update public.expenses set date = '2026-1-6' where id = 'eski_sana'$q$)
  || '#' || zz.as('U_DIR', $q$update public.invoices set amount = -6 where id = 'eski_f2'$q$), '^ERR 23514 \[qiymat:expenses_amount_chk\] Xarajat summasi noto''g''ri[^#]*#ERR 23514 \[qiymat:expenses_date_chk\] Xarajat sanasi[^#]*#ERR 23514 \[qiymat:invoices_amount_chk\] Hisob-faktura summasi');
select zz.chk('A7b … to''g''risiga tuzatish — o''tadi; to''g''ri qatorni buzish — rad', zz.as('U_DIR', $q$update public.expenses set amount = 7 where id = 'eski_manfiy'$q$) || zz.as('U_DIR', $q$update public.expenses set amount = 'NaN' where id = 'eski_manfiy'$q$), '^1ERR 23514');
select zz.chk('A8 eskisini o''chirish mumkin', zz.as('U_DIR', $q$delete from public.expenses where id in ('eski_manfiy', 'eski_sana', 'eski_oy', 'eski_nan')$q$), '^4$');
select zz.chk('A9 server (service_role) va skript ham yangi buzuq qiymat yoza olmaydi', (select string_agg(zz.try(x), ' ') from unnest(array[$q$insert into public.expenses (id, amount) values ('a9', 'NaN')$q$, $q$insert into public.refunds (id, amount) values ('a9', 0)$q$, $q$update public.invoices set month = '2030-1' where id = 'T-1__2030-03'$q$]) x), '^23514 23514 23514$');
set local session_replication_role = replica;
delete from public.invoices where id like 'eski%'; delete from public.refunds where id like 'eski%';
set local session_replication_role = origin;

-- ---------- B) takrorlar ----------
select zz.chk('B1 band ID — aniq xabar', zz.as('U_REC', $q$insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('yangi1', 'T-1', 'Sinov D', 4, 'A', 'uz')$q$), '^ERR 23505 \[\] O''quvchi ID''si «T-1» band');
select zz.chk('B2 ID boshqa o''quvchining hujjat kaliti', zz.as('U_REC', $q$insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('yangi2', 'b3', 'Sinov D', 4, 'A', 'uz')$q$), '^ERR 23505');
select zz.chk('B3 yangi ID — o''tadi', zz.as('U_REC', $q$insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('yangi3', 'T-9', 'Sinov D', 4, 'A', 'uz')$q$), '^1$');
select zz.chk('B4 mavjud qatorni tahrirlash — o''tadi', zz.as('U_DIR', $q$insert into public.students (id, "studentId", name) values ('b1', 'T-1', 'Sinov A2') on conflict (id) do update set name = excluded.name$q$), '^1$');
do $$ begin insert into public.students (id, "studentId", name) values ('skript1', 'T-2', 'Sinov'); perform zz.chk('B5 skript (JWT''siz) ham takror yoza olmaydi', 'yozildi', 'rad');
exception when unique_violation then perform zz.chk('B5 skript (JWT''siz) ham takror yoza olmaydi', 'rad', 'rad'); end $$;
select zz.chk('B6 bitta oyga ikkinchi amaldagi faktura — rad', zz.as('U_DIR', $q$insert into public.invoices (id, "studentId", month, amount, status) values ('boshqa_id', 'T-1', '2030-03', 5, 'pending')$q$), '^ERR 23505');
select zz.chk('B7 … bekor qilingani o''rniga — mumkin', zz.as('U_DIR', $q$insert into public.invoices (id, "studentId", month, amount, status) values ('boshqa_id', 'T-1', '2030-04', 5, 'pending')$q$), '^1$');

-- ---------- C) faktura qatori ----------
select zz.chk('C1 to''langan fakturani o''chirish — Direktorga ham rad', zz.as('U_DIR', $q$delete from public.invoices where id = 'T-1__2030-01'$q$), '^ERR 42501 \[inv:paid\] To''lov turgan');
select zz.chk('C2 qisman to''langanini boshqa o''quvchiga ko''chirish — rad', zz.as('U_DIR', $q$update public.invoices set "studentId" = 'T-2' where id = 'T-1__2030-02'$q$), '^ERR 42501 \[inv:paid\]');
select zz.chk('C3 … oyini almashtirish — rad', zz.as('U_DIR', $q$update public.invoices set month = '2030-05' where id = 'T-1__2030-02'$q$), '^ERR 42501 \[inv:paid\]');
select zz.chk('C4 boshqa maydon (chegirma matni) — o''tadi', zz.as('U_DIR', $q$update public.invoices set "discountInfo" = 'x' where id = 'T-1__2030-02'$q$), '^1$');
select zz.chk('C5 to''lanmaganini o''chirish — avvalgidek', zz.as('U_DIR', $q$delete from public.invoices where id = 'T-1__2030-03'$q$), '^1$');
select zz.chk('C6 yo''q o''quvchiga faktura — rad', zz.as('U_DIR', $q$insert into public.invoices (id, "studentId", month, amount, status) values ('YOQ__2030-01', 'YOQ', '2030-01', 5, 'pending')$q$), '^ERR 23503');
select zz.chk('C7 ID''siz o''quvchi (hujjat kaliti bilan) — o''tadi', zz.as('U_DIR', $q$insert into public.invoices (id, "studentId", month, amount, status) values ('b3__2030-01', 'b3', '2030-01', 5, 'pending')$q$), '^1$');
select zz.chk('C8 o''chirish oynasi uchun qarz: Direktorga summa, boshqaga yo''q', zz.as('U_DIR', $q$select public.student_history('T-1') ->> 'debt'$q$) || '/' || zz.as('U_REC', $q$select coalesce(public.student_history('T-1') ->> 'debt', 'null')$q$), '^60005/null$');

-- ---------- D) o'zgarishlar tarixi ----------
select zz.as('U_FM', $q$insert into public.staff_advances (id, "teacherId", "payeeRef", "teacherName", amount, date, month, method) values ('adv1', 'IQX-T1', 'staff:st1', 'Sinov', 1000, '2030-01-05', '2030-01', 'bank')$q$) as d0 \gset
select zz.chk('D0 avans yozildi', :'d0', '^1$');
select zz.as('U_DIR', $q$update public.staff_advances set date = '2030-01-09', method = 'card', note = 'boshqa' where id = 'adv1'$q$) as d1 \gset
select zz.chk('D1 avansning sanasi, usuli va izohi o''zgarsa — tarixda', :'d1' || (select changes::text from public.change_log where tbl = 'staff_advances' and row_id = 'adv1' and op = 'UPDATE' order by id desc limit 1),
  '^1.*"date": \["2030-01-05", "2030-01-09"\].*"method": \["bank", "card"\]');
insert into public.payments (id, "studentId", provider, amount, status, "payerName", "createdAt") values ('p_d2', 'T-2', 'bank', 5000, 'applied', 'Sinov KOD123', '2030-01-05 10:00+05');
select zz.chk('D2 to''lovda sana bor, to''lovchi matni yashirin', (select changes::text from public.change_log where tbl = 'payments' and row_id = 'p_d2' limit 1), '"createdAt": \[null, "2030-01-05');
select zz.chk('D3 … matnning o''zi yo''q', (select changes::text from public.change_log where tbl = 'payments' and row_id = 'p_d2' limit 1), '"payerName": \["\*\*\*", "\*\*\*"\]');
alter table public.change_log add constraint zz_buzuq check (tbl <> 'expenses') not valid;
select zz.chk('D4 jurnal yozilmasa ham asosiy amal o''tadi', zz.as('U_FM', $q$insert into public.expenses (id, date, month, category, amount, method) values ('d4', '2030-01-05', '2030-01', 'Boshqa', 7000, 'bank')$q$), '^1$');
select zz.chk('D5 … va izi qoladi (qiymatsiz)', (select tbl || ':' || row_id || ':' || op || ':' || code from public.change_log_fails order by id desc limit 1), '^expenses:d4:INSERT:23514$');
select zz.chk('D6 … uni sahifa o''qiy olmaydi', zz.as('U_DIR', $q$select count(*) from public.change_log_fails$q$), '^ERR 42501');
alter table public.change_log drop constraint zz_buzuq;

-- ---------- E) o'chirilganining nusxasi ----------
select zz.as('U_DIR', $q$delete from public.teachers where id = 't1'$q$) || zz.as('U_DIR', $q$delete from public.expenses where id = 'd4'$q$) || zz.as('U_DIR', $q$delete from public.invoices where id = 'T-2__2030-01'$q$) as e0 \gset
select zz.chk('E1 o''qituvchi, xarajat va faktura o''chirilsa — to''liq nusxasi bor', :'e0' || (select string_agg(tbl || ':' || coalesce(row ->> 'phone', trim_scale((row ->> 'amount')::numeric)::text), ',' order by tbl) from public.deleted_records where tbl in ('teachers', 'expenses', 'invoices') and "rowId" in ('t1', 'd4', 'T-2__2030-01')),
  '^111expenses:7000,invoices:5,teachers:998000000001$');
select zz.chk('E2 nusxani faqat Direktor o''qiydi', zz.as('U_HR', $q$select count(*) from public.deleted_records$q$), '^0$');

-- ---------- F) bir amalda ----------
select to_char(app.tashkent_now(), 'YYYY-MM') as ym \gset
select zz.chk('F1 davomat: kun yoziladi', zz.as('U_K1', format($q$select public.attendance_mark_day('uz-5-A', %L, '01', '[{"sid":"T-1","s":"present","was":"","touched":true},{"sid":"T-2","s":"sick","was":"","touched":true}]')$q$, :'ym')), '"saved": \["T-1", "T-2"\]');
select zz.as('U_DIR', format($q$select public.attendance_mark_day('uz-5-A', %L, '02', '[{"sid":"T-1","s":"sick","was":"","touched":true}]')$q$, :'ym')) as f2a,
       zz.as('U_K1', format($q$select public.attendance_mark_day('uz-5-A', %L, '03', '[{"sid":"T-1","s":"late","was":"","touched":false}]')$q$, :'ym')) as f2b \gset
select zz.chk('F2 boshqa xodim qo''ygan kun yo''qolmaydi', (select days::text from public.attendance where id = 'T-1__' || :'ym'), '^\{"01": "present", "02": "sick", "03": "late"\}$');
select zz.chk('F3 tegilmagan va shu orada o''zgargan belgi ustiga yozilmaydi', zz.as('U_K1', format($q$select public.attendance_mark_day('uz-5-A', %L, '02', '[{"sid":"T-1","s":"present","was":"","touched":false}]')$q$, :'ym')) || (select days ->> '02' from public.attendance where id = 'T-1__' || :'ym'), '"kept": \["T-1"\].*sick$');
select zz.chk('F4 bitta xato qolganini to''xtatmaydi', zz.as('U_K1', format($q$select public.attendance_mark_day('uz-5-A', %L, '04', '[{"sid":"YOQ","s":"present","was":"","touched":true},{"sid":"T-2","s":"present","was":"","touched":true}]')$q$, :'ym')), '"saved": \["T-2"\].*"failed": \[\{"err"');
select zz.chk('F5 begona sinfga yozib bo''lmaydi', zz.as('U_K2', format($q$select public.attendance_mark_day('uz-5-A', %L, '05', '[{"sid":"T-2","s":"absent","was":"","touched":true}]')$q$, :'ym')) || coalesce((select days ->> '05' from public.attendance where id = 'T-2__' || :'ym'), '-'), '"saved": \[\].*-$');
select zz.chk('F6 yaroqsiz belgi — o''sha o''quvchida xato', zz.as('U_K1', format($q$select public.attendance_mark_day('uz-5-A', %L, '05', '[{"sid":"T-2","s":"zzz","was":"","touched":true}]')$q$, :'ym')), '"failed": \[\{"err": "Davomat:');
select zz.chk('F7 kirmagan odam chaqira olmaydi', has_function_privilege('anon', 'public.attendance_mark_day(text,text,text,jsonb)', 'execute')::text || has_function_privilege('anon', 'public.price_table_save(jsonb)', 'execute') || has_function_privilege('anon', 'public.class_supervisor_set(text,text,text)', 'execute'), '^falsefalsefalse$');
select zz.as('U_DIR', $q$select public.class_supervisor_set('uz-5-A', null, 'U_K2')$q$) as f8 \gset
select zz.chk('F8 sinf rahbari: eskisidan olinadi, yangisiga beriladi', :'f8' || (select string_agg(id || '=' || ("homeroomClasses")::text || ("assignedClasses")::text, ' ' order by id) from public.users where id in ('U_K1', 'U_K2', 'U_T1')),
  '"changed": 2.*U_K1=\[\]\[\] U_K2=\["uz-5-A"\]\[\] U_T1=\["uz-6-A"\]\["uz-5-A"\]$');
select zz.as('U_DIR', $q$select public.class_supervisor_set('uz-7-A', 'uz-6-A', 'U_T1')$q$) as f9 \gset
select zz.chk('F9 sinf nomi o''zgarsa — eski kalit olinadi, dars beradigan sinflar qoladi', (select ("homeroomClasses")::text || ("assignedClasses")::text from public.users where id = 'U_T1'), '^\["uz-7-A"\]\["uz-5-A"\]$');
select zz.chk('F10 rahbarni faqat Direktor biriktiradi', zz.as('U_HR', $q$select public.class_supervisor_set('uz-5-A', null, 'U_K1')$q$) || zz.as('U_DIR', $q$select public.class_supervisor_set('uz-5-A', null, 'YOQ')$q$), '^ERR 42501.*ERR P0002');
set local session_replication_role = replica;
insert into public.users (id, email, role, status, "homeroomClasses", "assignedClasses", "extraRoles") values
  ('U_OTA', 'o@x', 'parent', 'active', '[]', '[]', '["teacher"]'), ('U_BLK', 'b@x', 'teacher', 'blocked', '["uz-8-A"]', '[]', '[]'), ('U_KUT', 'w@x', 'teacher', 'pending', '[]', '[]', '[]'),
  ('U_KBL', 'kb@x', 'kurator', 'blocked', '[]', '["uz-8-C"]', '[]'),
  ('U_HRK', 'hk@x', 'hr', 'active', '[]', '[]', '["kurator"]'), ('U_ZAV', 'z@x', 'zavuch', '', '[]', '[]', '[]'), ('U_ADM', 'ad@x', 'admin', 'active', '[]', '[]', '[]');
set local session_replication_role = origin;
select zz.chk('F10b faol xodim bo''lmagan hisob rahbar qilinmaydi: ' || u, zz.as('U_DIR', format($q$select public.class_supervisor_set('uz-9-A', null, %L)$q$, u)), p)
  from (values ('U_OTA', '^ERR 22023.*lavozimi yo'), ('U_HR', '^ERR 22023.*lavozimi yo'), ('U_BLK', '^ERR 22023.*faol emas'), ('U_KUT', '^ERR 22023.*faol emas')) x(u, p);
select zz.chk('F10c … qonuniy lavozimlar (o''qituvchi, kurator, qo''shimcha kurator, O''IBDO'', admin) — biriktiriladi',
  (select string_agg(zz.as('U_DIR', format($q$select public.class_supervisor_set('uz-9-A', null, %L) ->> 'ok'$q$, u)), ' ' order by u) from unnest(array['U_T1', 'U_K2', 'U_HRK', 'U_ZAV', 'U_ADM']) u), '^true true true true true$');
select zz.chk('F10d hozirgi rahbar bloklangan bo''lsa ham sinfni tahrirlash to''xtamaydi (nomi o''zgarsa ham)', zz.as('U_DIR', $q$select public.class_supervisor_set('uz-8-A', null, 'U_BLK')$q$) || zz.as('U_DIR', $q$select public.class_supervisor_set('uz-8-B', 'uz-8-A', 'U_BLK')$q$) || zz.as('U_DIR', $q$select public.class_supervisor_set('uz-8-C', null, 'U_KBL') ->> 'ok'$q$)
  , '^\{"ok": true, "changed": 0\}\{"ok": true, "changed": 1\}true$');
select zz.as('U_DIR', $q$select public.class_supervisor_set('uz-8-B', null, '')$q$) as f10e \gset
select zz.chk('F10e rahbarni olib tashlash — o''tadi', :'f10e' || (select "homeroomClasses"::text from public.users where id = 'U_BLK'), '"changed": 1\}\[\]$');
select zz.chk('F11 narxlar: bittasi xato — hech biri yozilmaydi', zz.as('U_DIR', $q$select public.price_table_save('[{"id":"uz-5","grade":5,"lang":"uz","amount":2000,"order":1},{"id":"uz-6","grade":6,"lang":"uz","amount":-1,"order":2}]')$q$) || (select trim_scale(amount) from public.price_table where id = 'uz-5'), '^ERR 22023.*1000$');
select zz.as('U_FM', $q$select public.price_table_save('[{"id":"uz-5","grade":5,"lang":"uz","amount":2000,"order":1},{"id":"uz-6","grade":6,"lang":"uz","amount":3000,"order":2}]')$q$) as f12 \gset
select zz.chk('F12 to''g''ri ro''yxat — hammasi yoziladi (Moliya menejeri ham)', :'f12' || (select string_agg(id || '=' || trim_scale(amount), ' ' order by id) from public.price_table where id in ('uz-5', 'uz-6')), '"n": 2.*uz-5=2000 uz-6=3000$');
select zz.chk('F13 huquqi yo''q rol narx yoza olmaydi', zz.as('U_REC', $q$select public.price_table_save('[{"id":"uz-5","grade":5,"lang":"uz","amount":1,"order":1}]')$q$) || (select trim_scale(amount) from public.price_table where id = 'uz-5'), '^ERR 42501.*2000$');

-- ---------- G) maosh kiritmalari ----------
select zz.chk('G1 yopilgan oydan o''tgan ta''til: qaysi kundan yozish aytiladi', zz.as('U_HR', $q$insert into public.staff_leaves (id, "refType", "refId", type, "startDay", "endDay") values ('lv1', 'staff', 'st1', 'kasallik', '2029-12-30', '2030-01-08')$q$), '^ERR 42501.*2030-01-01 dan keyingi kunlarni alohida yozuv');
select zz.chk('G2 … butunlay yopilgan oyda — maslahat yo''q', zz.as('U_HR', $q$insert into public.staff_leaves (id, "refType", "refId", type, "startDay", "endDay") values ('lv1', 'staff', 'st1', 'kasallik', '2029-12-28', '2029-12-30')$q$), 'qayta ochadi$');
select zz.chk('G3 … yangi oy qismi o''tadi', zz.as('U_HR', $q$insert into public.staff_leaves (id, "refType", "refId", type, "startDay", "endDay") values ('lv1', 'staff', 'st1', 'kasallik', '2030-01-01', '2030-01-08')$q$), '^1$');
select zz.chk('G4 o''rinbosarlik: kun va oy mos emas — rad', zz.as('U_HR', $q$insert into public.staff_substitutions (id, day, month, "absentRefType", "absentRefId", "subRefType", "subRefId", lessons, "ratePerLesson") values ('sb1', '2029-12-29', '2030-01', 'staff', 'st1', 'staff', 'st2', 1, 1000)$q$), '^ERR 23514.*mos emas');
select zz.chk('G5 … mos — o''tadi', zz.as('U_HR', $q$insert into public.staff_substitutions (id, day, month, "absentRefType", "absentRefId", "subRefType", "subRefId", lessons, "ratePerLesson") values ('sb1', '2030-01-09', '2030-01', 'staff', 'st1', 'staff', 'st2', 1, 1000)$q$), '^1$');

-- ---------- H) indekslar, jonli yangilanish ----------
select zz.chk('H1 bitta jadvalda bir xil boshlanadigan ortiqcha indeks yo''q', (select coalesce(string_agg(i.indexrelid::regclass::text, ','), '-') from pg_index i join pg_index j on j.indrelid = i.indrelid and j.indexrelid <> i.indexrelid
    where i.indrelid in ('public.payroll_lines'::regclass, 'public.gl_opening_lines'::regclass, 'public.fin_ko4_signs'::regclass, 'public.cash_docs'::regclass)
      and i.indpred is null and j.indpred is null and i.indexprs is null and j.indexprs is null and (j.indkey::int2[])[0:i.indnkeyatts - 1] = i.indkey::int2[] and j.indnkeyatts > i.indnkeyatts), '^-$');
select zz.chk('H2 kerakli indekslar bor', (select string_agg(indexname, ',' order by indexname) from pg_indexes where schemaname = 'public' and indexname in ('cash_docs_bday_idx', 'invoices_month_idx', 'payments_received_at_idx', 'students_studentid_uq', 'invoices_student_month_uq')),
  '^cash_docs_bday_idx,invoices_month_idx,invoices_student_month_uq,payments_received_at_idx,students_studentid_uq$');
select zz.chk('H3 biznes sanalari Toshkent vaqtida (server kuni ishlatilmaydi)', (select coalesce(string_agg(p.proname, ','), '-') from pg_proc p where p.pronamespace in ('public'::regnamespace, 'app'::regnamespace) and p.prokind = 'f'
    and (p.prosrc ~* '\mcurrent_date\M' or p.prosrc ~* '(^|[^_a-z])now\(\)::date')), '^-$');
select zz.chk('H4 ishga qabul anketasi jonli yangilanadi (nashr bor bazada)', -- nashr egasi boshqa bo'lgan sinov bazasida hech bir jadval qo'shilmaydi: qabul arizasi bilan bir xil bo'lsin
  (select string_agg(tablename, ',' order by tablename) from (select tablename from pg_publication_tables where pubname = 'supabase_realtime' and tablename in ('enrollments', 'hr_applications') union all select '-') x), '^(-,enrollments,hr_applications|-)$');

-- ---------- I) vaqti shubhali skanlar ----------
insert into public.staff_checkins_hold (id, "personId", name, status, ts, day, raw, reason) values
  ('h1', '7', 'Sinov', 'in', '2025-01-02 08:00+05', '2025-01-02', '{"a":1}', 'old'), ('h2', '7', 'Sinov', 'in', '2031-01-02 08:00+05', '2031-01-02', '{}', 'future');
select zz.chk('I1 HR ko''radi, lekin qaror qila olmaydi; boshqalar ko''rmaydi', zz.as('U_HR', 'select count(*) from public.staff_checkins_hold') || zz.as('U_REC', 'select count(*) from public.staff_checkins_hold')
  || zz.as('U_HR', $q$select public.checkin_hold_decide(array['h1'], true)$q$), '^20ERR 42501');
select zz.as('U_DIR', $q$select public.checkin_hold_decide(array['h1'], true)$q$) || zz.as('U_DIR', $q$select public.checkin_hold_decide(array['h2'], false)$q$) || zz.as('U_DIR', $q$select public.checkin_hold_decide(array['h2'], true)$q$) as i2 \gset
select zz.chk('I2 qabul — davomatga o''tadi, rad — o''tmaydi; ikkinchi marta qaror yo''q', :'i2' || (select string_agg(id || day, ',') from public.staff_checkins where "personId" = '7') || (select string_agg(decision, ',' order by id) from public.staff_checkins_hold),
  '"n": 1.*"n": 1.*"n": 0.*h12025-01-02accepted,rejected$');
insert into public.staff_checkins_hold (id, "personId", ts, day) values ('l1', '91', '2029-12-10 08:00+05', '2029-12-10'), ('l2', '92', '2029-12-10 08:00+05', '2029-12-10'),
  ('l3', '93', '2029-12-10 08:00+05', '2029-12-10'), ('l4', '91', '2030-01-10 08:00+05', '2030-01-10'), ('l5', '91', '2029-12-11 08:00+05', '2029-12-11');   -- 2029-12 vedomosti tasdiqlangan
set local session_replication_role = replica;
update public.staff set "cameraId" = '91' where id = 'st1'; update public.students set "cameraId" = '92' where id = 'b2';
set local session_replication_role = origin;
select zz.as('U_DIR', $q$select public.checkin_hold_decide(array['l1', 'l4'], true)$q$) as i4 \gset
select zz.chk('I4 tasdiqlangan oy: xodim skani qabul qilinmaydi (ta''til va belgilar kabi), hech narsa saqlanmaydi', :'i4' || '#' || (select count(*) from public.staff_checkins where id like 'l_') || (select count(*) from public.staff_checkins_hold where id like 'l_' and decision is null),
  '^ERR 42501.*Oylik vedomost tasdiqlangan \(2029-12 — 1 ta\).*#05$');
select zz.chk('I5 … hech kimga bog''lanmagan skan ham', zz.as('U_DIR', $q$select public.checkin_hold_decide(array['l3'], true)$q$), '^ERR 42501');
select zz.as('U_DIR', $q$select public.checkin_hold_decide(array['l2', 'l4'], true)$q$) || zz.as('U_DIR', $q$select public.checkin_hold_decide(array['l1'], false)$q$) as i6 \gset
select zz.chk('I6 o''quvchi skani, ochiq oy va rad etish — o''tadi', :'i6' || (select string_agg(id, ',' order by id) from public.staff_checkins where id like 'l_'), '"n": 2.*"n": 1.*\}l2,l4$');
set local session_replication_role = replica; update public.payroll_runs set status = 'returned' where id = '2029-12'; set local session_replication_role = origin;
select zz.chk('I7 oy qayta ochilgach — qabul qilinadi', zz.as('U_DIR', $q$select public.checkin_hold_decide(array['l5'], true)$q$), '"n": 1');
set local session_replication_role = replica; update public.payroll_runs set status = 'approved' where id = '2029-12'; set local session_replication_role = origin;
select zz.chk('I3 sahifa bu jadvalga yoza olmaydi', zz.as('U_DIR', $q$insert into public.staff_checkins_hold (id, "personId", ts, day) values ('h3', '7', now(), '2030-01-01')$q$), '^ERR 42501');

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else ' — olindi: ' || coalesce(got, '<null>') || ' | kutilgan: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
