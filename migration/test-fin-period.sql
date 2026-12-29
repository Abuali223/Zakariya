-- =====================================================================
-- test-fin-period.sql — moliya ish rejasi 1a-bosqichi, F1.16 (fin-period.sql) sinovi:
--   (S) davr surati: faqat Direktor; mazmuni (qarzdorlik, kelgusi oy uchun oldindan to'lov, avans, biriktirilmagan tushum,
--       to'lanmagan ish haqi), jamlar, xesh, versiyalar, o'zgarmaslik;
--   (L) davr qulfi: yopilgan davr sanasi bilan to'lov, xarajat, maosh to'lovi, avans yozilmaydi va o'zgartirilmaydi (42501);
--       server (webhook) mustasno; qulfni faqat Direktor suradi — orqaga faqat sabab bilan; bugungi kun yopilmaydi;
--   (G) rollar.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, «--dev» zanjiridan keyin:
--     bash migration/chain.sh --dev --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-period.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Sinov ismlari to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.fin_snapshots) then
    raise exception 'test-fin-period.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' when p_uid = 'SYSTEM' then '{"role":"service_role"}'
                                                else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  -- SYSTEM (webhook serveri): faqat JWT da'vosi qo'yiladi — lokal sinov bazasida service_role RLS ni chetlab o'tmaydi (jonli bazada o'tadi)
  if p_uid is null then execute 'set local role anon'; elsif p_uid <> 'SYSTEM' then execute 'set local role authenticated'; end if;
  begin
    execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
-- Sinov natijasini JSON sifatida o'qish: xato matni (ERR …) yoki JSON bo'lmagan javobda — NULL (mutatsiyada tekshiruv FAIL bo'ladi,
--   to'plam «invalid json» ERROR bilan to'xtamaydi)
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
create table if not exists zz.v (k text primary key, v text);
truncate zz.res; truncate zz.v;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.put(p_k text, p_v text) returns text language plpgsql as $$
begin insert into zz.v (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v; return p_v; end $$;
create or replace function zz.get(p_k text) returns text language sql as $$ select v from zz.v where k = p_k $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- qo'lda to'lov (naqdsiz): (uid, payId, o'quvchi, summa, sana)
create or replace function zz.bank(p_uid text, p_id text, p_sid text, p_amount numeric, p_date text) returns text language sql as $$
  select zz.as(p_uid, format('select public.record_manual_payment(%L, %L, %s, %L, %L, %L, %L, %L, null, null)::text', p_id, p_sid, p_amount, 'bank', p_date, '', '', 'Sinov Ota')) $$;
create or replace function zz.tot(p_j text, p_k text) returns text language sql as $$ select trim_scale((zz.js(p_j) -> 'totals' ->> p_k)::numeric)::text $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_FM','f@x','Sinov Moliyachi','finance_mgr','active','[]'),
  ('U_KAS','k@x','Sinov Kassir','kassir','active','[]'), ('U_TCH','t@x','Sinov Muallim','teacher','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1','T-1','Sinov A',5,'A','uz','',1,'[]'), ('s2','T-2','Sinov B',5,'A','uz','',2,'[]'), ('s3','T-3','Sinov C',5,'A','uz','',3,'[]');
insert into public.teachers (id, "teacherId", name, pauses) values ('tch1','IQT-T1','Sinov O''qituvchi','[]');
insert into public.staff (id, "staffId", name, position) values ('st1','IQX-T1','Sinov Xodim','Farrosh');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status) values
  ('ia','T-1','Sinov A','2026-12',1000000,400000,'partial'),    -- qarz 600 000 (4010)
  ('ib','T-1','Sinov A','2027-01',1000000,0,'pending'),         -- kelgusi oy fakturasi (hali muddati kelmagan)
  ('ic','T-1','Sinov A','2027-02',1000000,1000000,'paid'),      -- kelgusi oy uchun oldindan to'langan (6310)
  ('id','T-3','Sinov C','2026-12',1000000,1000000,'paid'),      -- to'liq to'langan — suratga kirmaydi
  ('ie','T-3','Sinov C','2026-11',1000000,0,'canceled');        -- bekor qilingan — kirmaydi
insert into public.student_credit (id, "studentId", credit) values ('T-2','T-2',250000);
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw, "createdAt") values
  ('pu1', '', 'bank', 300000, 'unmatched', 'Noma''lum', false, '{}', '2026-12-30 10:00+05');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-12')
  on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('2026-12', 'approved', 'U_FM', now());
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable) values
  ('2026-12__teacher__IQT-T1', '2026-12', 'teacher', 'IQT-T1', 'tch1', 'Sinov O''qituvchi', 3000000, 3000000),
  ('2026-12__staff__IQX-T1', '2026-12', 'staff', 'IQX-T1', 'st1', 'Sinov Xodim', 2100000, 2000000);   -- hisoblangan 2 100 000 − avans 100 000
insert into public.salary_payments (id, "teacherId", "payeeRef", "teacherName", month, paid, date) values
  ('sp_d1', 'IQT-T1', 'teachers:tch1', 'Sinov', '2026-12', 1000000, '2026-12-28'), ('sp_d2', 'IQX-T1', 'staff:st1', 'Sinov', '2026-12', 2000000, '2026-12-28');
insert into public.expenses (id, date, month, category, amount, note) values ('ex_dec', '2026-12-20', '2026-12', 'Boshqa', 50000, 'dekabr xarajati');
insert into public.staff_advances (id, "teacherId", "payeeRef", "teacherName", amount, month, date) values ('adv_dec', 'IQX-T1', 'staff:st1', 'Sinov', 100000, '2026-12', '2026-12-15');
set local session_replication_role = origin;
select zz.clock('2027-01-02 10:00+05');

-- ---------- (S) davr surati ----------
select zz.chk('S0 suratni faqat Direktor oladi (Moliya menejeri, kassir — yo''q)',
  zz.as('U_FM', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31"}')::text$q$) || ' | ' || zz.as('U_KAS', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31"}')::text$q$), '^ERR 42501.* \| ERR 42501');
select zz.chk('S0b kelajakdagi sana — rad; bugungi kunni qulf bilan — rad',
  zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2027-01-03"}')::text$q$) || ' | ' || zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2027-01-02","lock":true}')::text$q$),
  '^ERR 22023 \[fin:bad_input\].* \| ERR 22023 \[fin:lock_day\]');
select zz.chk('S0c biriktirilmagan to''lov bor: qulf (surat bilan ham, alohida ham) soni va jamini aytib rad etadi; noto''g''ri son yoki jam — yana rad; surat yozilmaydi',
  zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true}')::text$q$) || ' | '
  || zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true,"ack":{"unmatched":1,"unmatchedSum":"299999"}}')::text$q$) || ' | '
  || zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31', 'biriktirilmagan: 11 ta')::text$q$) || ' | '
  || zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31')::text$q$) || ' | ' || (select count(*) from public.fin_snapshots),
  '^ERR P0001 \[fin:unmatched\] .*: 1 ta, jami 300000 so.m .*biriktirilmagan: 1 ta.* \| ERR P0001 \[fin:unmatched\].* \| ERR P0001 \[fin:unmatched\].* \| ERR P0001 \[fin:unmatched\].* \| 0$');
savepoint s0d;
select zz.chk('S0d sahifa oynasidagi tasdiq (soni va jami) bilan yopiladi; qulfsiz surat hech narsa so''ramaydi, lekin yil yakuni uchun «qulfsiz» deb belgilanadi',
  (select (x ->> 'locked') || ':' || (x ->> 'early') || ':' || (x -> 'warnings' -> 0 ->> 'kind') from (select zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31"}')::text$q$)) as x) q) || ' | '
  || (select (x ->> 'locked') || ':' || (x ->> 'lockedThrough') || ':' || jsonb_array_length(x -> 'warnings') from (select zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true,"ack":{"unmatched":1,"unmatchedSum":"300000"}}')::text$q$)) as x) q)
  || ' | ' || (select string_agg((i ->> 'version') || ':' || (i ->> 'locked'), ',') from jsonb_array_elements(zz.js(zz.as('U_DIR', $q$select public.fin_snapshots_list()::text$q$)) -> 'items') i),
  '^false:false:unlocked \| true:2026-12-31:0 \| 2:true,1:false$');
select zz.chk('S0e kun tugamasdan olingan surat — «early» belgisi va ogohlantirish',
  (select (x ->> 'early') || ':' || (x ->> 'late') || ':' || (x -> 'warnings' -> 0 ->> 'kind') from (select zz.js(zz.as('U_DIR', format($q$select public.fin_snapshot_take('{"asOf":"%s"}')::text$q$, app.fin_today()))) as x) q),
  '^true:false:early$');
select jsonb_agg(to_jsonb(r) order by n) as zzkeep from zz.res r \gset
rollback to savepoint s0d;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');
select zz.put('S1', zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","note":"Yil yakuni (sinov), biriktirilmagan: 1 ta","lock":true}')::text$q$));
select zz.chk('S1 yil yakuni surati: turi, versiya, «keyin olingan» belgisi, davr shu sanagacha yopildi',
  (zz.js(zz.get('S1')) ->> 'kind') || ':' || (zz.js(zz.get('S1')) ->> 'version') || ':' || (zz.js(zz.get('S1')) ->> 'late') || ':' || (zz.js(zz.get('S1')) ->> 'lockedThrough') || ':' || (zz.js(zz.get('S1')) ->> 'id'),
  '^year_end:1:true:2026-12-31:fs_20261231_1$');
select zz.chk('S1a jamlar: qarzdorlik 600 000 (4010), kelgusi oy fakturasi 1 000 000, oldindan to''langan 1 000 000 va avans 250 000 (6310), biriktirilmagan 300 000 (1 ta), to''lanmagan ish haqi 2 000 000',
  zz.tot(zz.get('S1'), 'receivable') || ':' || zz.tot(zz.get('S1'), 'receivableFuture') || ':' || zz.tot(zz.get('S1'), 'prepaid') || ':' || zz.tot(zz.get('S1'), 'credit') || ':' || zz.tot(zz.get('S1'), 'unmatched')
    || ':' || (zz.js(zz.get('S1')) -> 'totals' ->> 'unmatchedCount') || ':' || zz.tot(zz.get('S1'), 'salaryPayable') || ':' || (zz.js(zz.get('S1')) -> 'totals' ->> 'students') || ':' || zz.tot(zz.get('S1'), 'cash'),
  '^600000:1000000:1000000:250000:300000:1:2000000:2:0$');
select zz.put('S2', zz.as('U_FM', $q$select public.fin_snapshot_get('fs_20261231_1')::text$q$));
select zz.chk('S2 to''liq surat (2-ro''yxat ko''radi — ismsiz, ID bilan): xesh mos; o''quvchilar — T-1 (3 faktura) va T-2 (avans); to''liq to''langan va bekor qilingan fakturali T-3 yo''q',
  (zz.js(zz.get('S2')) ->> 'hashOk') || ':' || (zz.js(zz.get('S2')) ->> 'masked') || ':' || (select string_agg((s ->> 'studentId') || '/' || coalesce(s ->> 'name', '-') || '/' || jsonb_array_length(s -> 'invoices') || '/' || trim_scale((s ->> 'credit')::numeric), ',' order by s ->> 'studentId')
                                                  from jsonb_array_elements(zz.js(zz.get('S2')) -> 'data' -> 'students') s),
  '^true:true:T-1/-/3/0,T-2/-/0/250000$');
select zz.chk('S2a Direktor — ismlari bilan (FD-28: ismli nusxa faqat Direktorda); 2-ro''yxatda xodim ismi ham yo''q',
  (select (j ->> 'masked') || ':' || (select string_agg((s ->> 'studentId') || '/' || (s ->> 'name'), ',' order by s ->> 'studentId') from jsonb_array_elements(j -> 'data' -> 'students') s)
     from (select zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_get('fs_20261231_1')::text$q$)) as j) q)
  || ' | ' || (select count(*)::text from jsonb_array_elements(zz.js(zz.get('S2')) -> 'data' -> 'salary') x where x ? 'name'),
  '^false:T-1/Sinov A,T-2/Sinov B \| 0$');
select zz.chk('S2b fakturalar tafsiloti; ish haqi qatori — faqat qoldig''i bor xodim; biriktirilmagan tushum',
  (select string_agg((i ->> 'id') || '=' || (i ->> 'month') || ':' || trim_scale((i ->> 'amount')::numeric) || '-' || trim_scale((i ->> 'paid')::numeric) || ':' || (i ->> 'status'), ',' order by i ->> 'id')
     from jsonb_array_elements(zz.js(zz.get('S2')) -> 'data' -> 'students' -> 0 -> 'invoices') i)
  || ' / ' || (select string_agg((x ->> 'personId') || '=' || trim_scale((x ->> 'due')::numeric), ',') from jsonb_array_elements(zz.js(zz.get('S2')) -> 'data' -> 'salary') x)
  || ' / ' || (select string_agg((u ->> 'id') || '=' || trim_scale((u ->> 'amount')::numeric) || '@' || (u ->> 'day'), ',') from jsonb_array_elements(zz.js(zz.get('S2')) -> 'data' -> 'unmatched') u),
  '^ia=2026-12:1000000-400000:partial,ib=2027-01:1000000-0:pending,ic=2027-02:1000000-1000000:paid / IQT-T1=2000000 / pu1=300000@2026-12-30$');
-- audit 2026-12-15: to'lanmagan ish haqi — xodim bo'yicha JAMI qoldiq (app.salary_owed). Ikki ochiq oy (noyabr 1 000 000 dan 600 000 berilgan,
--   dekabr tasdiqlangan — oldingi qoldiq 400 000 bilan 1 400 000, berilmagan): qarz 1 400 000 (avval qatorlar qo'shilib 400 000 + 1 400 000 =
--   1 800 000 — 6710 ochilish qoldig'i oshardi). Savepoint ichida (surat va qulf sinovlari o'zgarmaydi).
savepoint zz_owed;
set local session_replication_role = replica;
update public.config set "payrollApprovalFrom" = '2026-11' where id = 'finance';
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('2026-11', 'approved', 'U_FM', now());
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable, "carryIn") values
  ('2026-11__teacher__IQT-T9', '2026-11', 'teacher', 'IQT-T9', 'tch9', 'Sinov To''qqiz', 1000000, 1000000, 0),
  ('2026-12__teacher__IQT-T9', '2026-12', 'teacher', 'IQT-T9', 'tch9', 'Sinov To''qqiz', 1000000, 1400000, 400000);
insert into public.salary_payments (id, "teacherId", "payeeRef", "teacherName", month, paid, date) values
  ('sp_n9', 'IQT-T9', 'teachers:tch9', 'Sinov', '2026-11', 600000, '2026-11-28');
set local session_replication_role = origin;
select (select string_agg(o."personId" || '@' || o.month || '=' || trim_scale(o.due), ',' order by o."personId") from app.salary_owed('2026-12') o where o.due <> 0)
  || ' | ' || trim_scale((app.fin_snapshot_data('2026-12-31'::date) -> 'totals' ->> 'salaryPayable')::numeric)
  || ' | ' || (select count(*)::text from jsonb_array_elements(app.fin_snapshot_data('2026-12-31'::date) -> 'salary') x where x ->> 'personId' = 'IQT-T9') as owed_v \gset
rollback to savepoint zz_owed;   -- natija zz.res'ga savepoint'dan KEYIN yoziladi (aks holda u ham bekor bo'lardi)
select zz.chk('S2c to''lanmagan ish haqi — xodim bo''yicha bitta qator, jami qoldiq: ikki ochiq oyli xodim 1 400 000 (ikki marta emas); surat jami 3 400 000',
  :'owed_v', '^IQT-T1@2026-12=2000000,IQT-T9@2026-12=1400000 \| 3400000 \| 1$');
select zz.chk('S3 xesh — saqlangan mazmunning SHA-256 izi (64 belgi), javobdagi bilan bir xil',
  (select (s.hash = encode(sha256(convert_to(s.payload::text, 'UTF8')), 'hex'))::text || ':' || length(s.hash) || ':' || (s.hash = zz.js(zz.get('S1')) ->> 'hash')::text from public.fin_snapshots s where s.id = 'fs_20261231_1'),
  '^true:64:true$');
create or replace function zz.try(p_q text) returns text language plpgsql as $$
declare v_hint text;
begin execute p_q; return 'ok';
exception when others then get stacked diagnostics v_hint = pg_exception_hint; return 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || ']'; end $$;
select zz.chk('S4 surat o''zgarmaydi va o''chirilmaydi — baza egasi uchun ham; mijoz uchun — umuman ruxsat yo''q',
  zz.try($q$update public.fin_snapshots set note = 'x' where id = 'fs_20261231_1'$q$) || ' | ' || zz.try($q$delete from public.fin_snapshots where id = 'fs_20261231_1'$q$) || ' | '
  || zz.as('U_DIR', $q$with x as (update public.fin_snapshots set note = 'x' returning id) select count(*)::text from x$q$),
  '^ERR 42501 \[kassa:immutable\] \| ERR 42501 \[kassa:immutable\] \| ERR 42501');
select zz.put('S5', zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2026-12-31","note":"Takroriy"}')::text$q$));
select zz.chk('S5 shu sana uchun ikkinchi surat — yangi versiya, oldingisi saqlanadi; ro''yxat — eng yangisi birinchi, mazmunsiz',
  (zz.js(zz.get('S5')) ->> 'version') || ':' || (select count(*) from public.fin_snapshots) || ':' ||
  zz.as('U_FM', $q$select (l ->> 'lockedThrough') || ':' || (select string_agg((i ->> 'id') || '/' || (i ->> 'byName') || '/' || ((i ? 'data')::text), ',') from jsonb_array_elements(l -> 'items') i) from public.fin_snapshots_list() l$q$),
  '^2:2:2026-12-31:fs_20261231_2/Sinov Direktor/false,fs_20261231_1/Sinov Direktor/false$');
select zz.chk('S6 bugungi kun uchun surat (qulfsiz): «qo''lda», kechikmagan',
  (select (j ->> 'kind') || ':' || (j ->> 'late') || ':' || (j ->> 'lockedThrough') from (select zz.js(zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2027-01-02"}')::text$q$)) as j) q), '^manual:false:2026-12-31$');

-- ---------- (L) davr qulfi ----------
select zz.chk('L1 yopilgan davr sanasi bilan qo''lda to''lov — rad (42501), iz qolmaydi',
  zz.bank('U_KAS', 'man_p_0001', 'T-1', 100000, '2026-12-31') || ' / ' || (select count(*) from public.payments where id = 'man_p_0001'), '^ERR 42501 \[fin:locked\] To‘lov: 31\.12\.2026 — yopilgan davr \(31\.12\.2026 gacha yopilgan\).* / 0$');
select zz.chk('L1b qulfdan keyingi sana bilan — yoziladi', (zz.js(zz.bank('U_KAS', 'man_p_0002', 'T-1', 100000, '2027-01-01')) ->> 'status'), '^applied$');
select zz.chk('L1c server (webhook) yopilgan davrga ham yoza oladi — tizim mustasno',
  zz.as('SYSTEM', $q$with x as (insert into public.payments (id, "studentId", provider, amount, status, matched, raw, "createdAt") values ('wh_old_1', 'T-1', 'click', 5000, 'pending', true, '{}', '2026-12-30 09:00+05') returning id) select id from x$q$), '^wh_old_1$');
select zz.chk('L1d server (webhook) yopilgan davr to''lovining holatini o''zgartira oladi — tizim mustasno (foydalanuvchiga — L8)',
  zz.as('SYSTEM', $q$with x as (update public.payments set status = 'refunded' where id = 'pu1' returning status) select status from x$q$), '^refunded$');
-- Mavjud to'lov: kuni (raw.manual / raw.date), summasi yoki kanali o'zgarsa — eski va yangi kun qulfga tekshiriladi.
set local session_replication_role = replica;
insert into public.payments (id, "studentId", provider, amount, status, matched, raw, "createdAt") values
  ('man_dec_late', 'T-1', 'bank', 70000, 'applied', true, '{"manual":true,"date":"2026-12-30"}', '2027-01-01 10:00+05'),   -- dekabr kuni bilan, yanvarda kiritilgan
  ('man_jan_1', 'T-1', 'bank', 80000, 'applied', true, '{"manual":true,"date":"2027-01-01"}', '2027-01-01 11:00+05'),
  ('man_jan_ph', 'T-1', 'bank', 90000, 'pending', true, '{"manual":true,"date":"2027-01-01"}', '2027-01-01 12:00+05');   -- takror (fantom) yozuv
set local session_replication_role = origin;
-- A4-01 (audit-10): to'lov qatorini to'g'ridan-to'g'ri (REST) faqat Direktor o'zgartiradi (moliya / kassir — 0 qator); qulf tekshiruvi
--   (trg_fin_zlock) Direktorning yozuvida ham avvalgidek BIRINCHI ishlaydi.
select zz.chk('L1e yopilgan davr to''lovini ochiq kunga ko''chirish, ochiq kun to''lovini yopilgan davrga ko''chirish, summa va kanalni o''zgartirish — rad',
  zz.as('U_DIR', $q$with x as (update public.payments set raw = raw - 'manual' where id = 'man_dec_late' returning id) select id from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (update public.payments set raw = raw || '{"date":"2026-12-29"}' where id = 'man_jan_1' returning id) select id from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (update public.payments set amount = 1 where id = 'man_dec_late' returning id) select id from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (update public.payments set provider = 'click' where id = 'man_dec_late' returning id) select id from x$q$) || ' | ' ||
  zz.as('U_KAS', $q$with x as (update public.payments set amount = 1 where id = 'man_dec_late' returning id) select id from x$q$) || ' | ' ||
  zz.as('U_FM', $q$with x as (update public.payments set provider = 'click' where id = 'man_dec_late' returning id) select id from x$q$) || ' | ' ||
  (select string_agg(app.pay_day("createdAt", raw)::text || '/' || trim_scale(amount)::text, ',' order by id) from public.payments where id in ('man_dec_late', 'man_jan_1')),
  '^ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\].* \| <null> \| <null> \| 2026-12-30/70000,2027-01-01/80000$');
select zz.chk('L1f kunga ta''sir qilmaydigan o''zgarish (izoh, Direktor) — avvalgidek; server — mustasno',
  zz.as('U_DIR', $q$with x as (update public.payments set raw = raw || '{"note":"izoh"}' where id = 'man_dec_late' returning id) select id from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (update public.payments set raw = raw - 'manual' where id = 'man_jan_1' returning id) select id from x$q$) || ' | ' ||
  zz.as('SYSTEM', $q$with x as (update public.payments set amount = 70001 where id = 'man_dec_late' returning id) select id from x$q$),
  '^man_dec_late \| man_jan_1 \| man_dec_late$');
-- Sahifaning setDoc'i — upsert (INSERT … ON CONFLICT (id) DO UPDATE, faqat berilgan ustunlar): «qo'lda tuzatildi» belgisi, fantom yozuvni bekor qilish.
select zz.put('L1g',
  zz.as('U_DIR', $q$with x as (insert into public.payments (id, raw) values ('man_dec_late', (select raw from public.payments where id = 'man_dec_late') || '{"manualReverseDone":true}') on conflict (id) do update set raw = excluded.raw returning id) select id from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (insert into public.payments (id, status) values ('man_dec_late', 'canceled') on conflict (id) do update set status = excluded.status returning id) select id from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (update public.payments set status = 'canceled' where id = 'man_dec_late' returning id) select id from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (insert into public.payments (id, status) values ('man_jan_ph', 'canceled') on conflict (id) do update set status = excluded.status returning id) select id from x$q$));
select zz.chk('L1g upsert bilan belgi qo''yish yopilgan davr to''lovida ham o''tadi; bekor qilish (upsert yoki UPDATE) — rad; ochiq davrda fantom yozuvni bekor qilish — avvalgidek',
  zz.get('L1g') || ' | ' || (select string_agg(id || '/' || status || '/' || coalesce(raw ->> 'manualReverseDone', '-') || '/' || app.pay_day("createdAt", raw)::text, ',' order by id) from public.payments where id in ('man_dec_late', 'man_jan_ph')),
  '^man_dec_late \| ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\].* \| man_jan_ph \| man_dec_late/applied/true/2026-12-30,man_jan_ph/canceled/-/2027-01-01$');
-- ---------- state-1: tushumga kirish / chiqish va hisoblangan to'lovning o'quvchisi ----------
--   Biriktirilmagan to'lovni qaytarish ('refunded'), holatni to'g'ridan-to'g'ri o'zgartirish ('reversed', 'pending', 'failed' …) va
--   biriktirish (o'quvchi o'zgaradi) — o'sha kun tushumini o'zgartiradi: yopilgan davrda rad (davrni qayta ochish tartibi bilan). Bo'lish
--   (ota qator 'split' — tushumda qoladi, bola qatorlari — yo'q) va ochiq davr — avvalgidek; server (webhook) — mustasno.
set local session_replication_role = replica;
insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw, "createdAt") values
  ('pu_s1', '', 'bank', 250000, 'unmatched', 'Noma''lum', false, '{}', '2026-12-20 10:00+05'),
  ('pu_s2', '', 'click', 150000, 'unmatched', 'Noma''lum 2', false, '{}', '2026-12-22 10:00+05'),
  ('pu_s3', '', 'click', 90000, 'unmatched', 'Noma''lum 3', false, '{}', '2026-12-23 10:00+05'),
  ('pc_s1', 'T-2', 'click', 100000, 'applied', 'Sinov Ota', true, '{}', '2026-12-21 10:00+05'),
  ('pu_j1', '', 'bank', 40000, 'unmatched', 'Noma''lum 4', false, '{}', '2027-01-02 09:00+05'),
  ('pc_j1', 'T-2', 'click', 60000, 'applied', 'Sinov Ota', true, '{}', '2027-01-02 09:10+05');
set local session_replication_role = origin;
select zz.put('L8r0', (select count(*) || ':' || trim_scale(sum(amount)) from app.fin_receipts('2026-12-01', '2026-12-31')));
select zz.chk('L8 yopilgan davr (20.12) biriktirilmagan to''lovini qaytarish (Direktor, refund_invoice) — rad, davrni qayta ochish tartibi aytiladi; to''lov va jurnal o''zgarmadi',
  zz.as('U_DIR', $q$select public.refund_invoice('payment', 'pu_s1', 250000, 'Egasi topilmadi', false, '', 'rf_l8_0001')::text$q$) || ' | '
  || (select status from public.payments where id = 'pu_s1') || ':' || (select count(*) from public.refunds where "targetId" = 'pu_s1'),
  '^ERR 42501 \[fin:locked\] To‘lov \(20\.12\.2026 kuni\) yopilgan davrga tegishli \(31\.12\.2026 gacha yopilgan\): uning holati yoki o''quvchisi o''zgarsa.*Direktor «Davr»da davrni sababi bilan qayta ochadi.* \| unmatched:0$');
select zz.chk('L8b yopilgan davr to''lovi holatini to''g''ridan-to''g''ri o''zgartirish: Direktor «reversed» / «failed» / «pending» — rad (qulf birinchi); moliya / kassir — 0 qator (A4-01)',
  zz.as('U_DIR', $q$with x as (update public.payments set status = 'reversed' where id = 'pc_s1' returning status) select status from x$q$) || ' | '
  || zz.as('U_DIR', $q$with x as (update public.payments set status = 'failed' where id = 'pc_s1' returning status) select status from x$q$) || ' | '
  || zz.as('U_DIR', $q$with x as (update public.payments set status = 'pending' where id = 'pc_s1' returning status) select status from x$q$) || ' | '
  || zz.as('U_FM', $q$with x as (update public.payments set status = 'reversed' where id = 'pc_s1' returning status) select status from x$q$) || ' | '
  || zz.as('U_KAS', $q$with x as (update public.payments set status = 'pending' where id = 'pc_s1' returning status) select status from x$q$) || ' | '
  || (select status from public.payments where id = 'pc_s1'),
  '^ERR 42501 \[fin:locked\] To‘lov \(21\.12\.2026 kuni\).* \| ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\].* \| <null> \| <null> \| applied$');
select zz.put('L8c1', zz.as('U_FM', $q$select public.assign_payment('pu_s2', 'T-1')::text$q$));
select zz.put('L8c2', zz.as('U_FM', $q$select public.split_payment('pu_s3', 'click', '[{"sid":"T-1","amount":90000}]')::text$q$));
--   Audit 2026-12-17 (R4-5): bo'lish ham rad — jami tushum o'zgarmasa-da, yopilgan oyning biriktirilmagan puli o'quvchilarga bo'linib, o'sha
--   oyning o'quvchi kesimidagi puli (ma'lumotnoma, solishtiruv) orqaga o'zgarardi (avval «avvalgidek» — o'tardi).
select zz.chk('L8c yopilgan davr biriktirilmagan to''lovini biriktirish (o''quvchi o''zgaradi) va bo''lish (o''quvchilarga bo''linadi) — rad; dekabr tushumi o''zgarmadi',
  zz.get('L8c1') || ' | ' || case when zz.get('L8c2') like '{%' then zz.js(zz.get('L8c2')) ->> 'ok' else zz.get('L8c2') end || ' | '
  || (select status from public.payments where id = 'pu_s2') || ':' || (select status from public.payments where id = 'pu_s3') || ' | '
  || ((select count(*) || ':' || trim_scale(sum(amount)) from app.fin_receipts('2026-12-01', '2026-12-31')) = zz.get('L8r0'))::text,
  '^ERR 42501 \[fin:locked\] To‘lov \(22\.12\.2026 kuni\).* \| ERR 42501 \[fin:locked\] To‘lov \(23\.12\.2026 kuni\).* \| unmatched:unmatched \| true$');
-- A4-01 (audit-10): qo'llangan to'lov holatini to'g'ridan-to'g'ri o'zgartirish ochiq davrda ham yo'q (moliya — 0 qator; Direktor — pay:direct):
--   qo'llangan to'lov «↩ Qaytarish» (refund_invoice) orqali, faqat qo'llanmagan (fantom) yozuv «🚫 Bekor» qilinadi (L1g).
select zz.chk('L8d ochiq davr (02.01): biriktirilmagan to''lovni qaytarish — avvalgidek; qo''llangan to''lov holatini to''g''ridan-to''g''ri o''zgartirish — rad',
  (zz.js(zz.as('U_DIR', $q$select public.refund_invoice('payment', 'pu_j1', 40000, 'Egasi topilmadi', false, '', 'rf_l8_0002')::text$q$)) ->> 'ok') || ' | '
  || zz.as('U_FM', $q$with x as (update public.payments set status = 'reversed' where id = 'pc_j1' returning status) select status from x$q$) || ' | '
  || zz.as('U_DIR', $q$with x as (update public.payments set status = 'reversed' where id = 'pc_j1' returning status) select status from x$q$) || ' | '
  || (select status from public.payments where id = 'pc_j1'),
  '^true \| <null> \| ERR 42501 \[pay:direct\].* \| applied$');
select zz.chk('L8e server (webhook) yopilgan davr to''lovini qaytara oladi — tizim mustasno',
  zz.as('SYSTEM', $q$with x as (update public.payments set status = 'reversed' where id = 'pc_s1' returning status) select status from x$q$) || ' | '
  || zz.as('SYSTEM', $q$with x as (update public.payments set status = 'applied' where id = 'pc_s1' returning status) select status from x$q$),
  '^reversed \| applied$');
select zz.put('L8f', zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-19', 'Biriktirilmagan to''lov qaytariladi (sinov)')::text$q$));
select zz.put('L8f2', zz.as('U_DIR', $q$select public.refund_invoice('payment', 'pu_s1', 250000, 'Egasi topilmadi', false, '', 'rf_l8_0003')::text$q$));
select zz.put('L8f3', zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31', 'biriktirilmagan: 2 ta')::text$q$));
select zz.chk('L8f mavjud tartib: Direktor davrni sababi bilan qayta ochadi — qaytarish o''tadi; davr yana yopiladi',
  (zz.js(zz.get('L8f')) ->> 'lockedThrough') || ' | ' || case when zz.get('L8f2') like '{%' then zz.js(zz.get('L8f2')) ->> 'ok' else zz.get('L8f2') end || ' | '
  || (zz.js(zz.get('L8f3')) ->> 'lockedThrough') || ':' || (select status from public.payments where id = 'pu_s1'),
  '^2026-12-19 \| true \| 2026-12-31:refunded$');
select zz.chk('L2 xarajat: yopilgan davr sanasi bilan yangi yozuv — rad; o''sha davr yozuvini o''zgartirish va o''chirish — rad',
  zz.as('U_FM', $q$with x as (insert into public.expenses (id, date, month, category, amount, note, method) values ('ex_l1', '2026-12-30', '2026-12', 'Boshqa', 1000, 'kech', 'bank') returning id) select id from x$q$) || ' | ' ||
  zz.as('U_FM', $q$with x as (update public.expenses set amount = 1 where id = 'ex_dec' returning id) select count(*)::text from x$q$) || ' | ' ||
  zz.as('U_DIR', $q$with x as (delete from public.expenses where id = 'ex_dec' returning id) select count(*)::text from x$q$),
  '^ERR 42501 \[fin:locked\] Xarajat: 30\.12\.2026.* \| ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\]');
select zz.chk('L2b joriy davr xarajati — avvalgidek; uni yopilgan davrga «ko''chirib» ham bo''lmaydi',
  zz.as('U_FM', $q$with x as (insert into public.expenses (id, date, month, category, amount, note, method) values ('ex_l2', '2027-01-02', '2027-01', 'Boshqa', 1000, 'yanvar', 'bank') returning id) select id from x$q$) || ' | ' ||
  zz.as('U_FM', $q$with x as (update public.expenses set date = '2026-12-31' where id = 'ex_l2' returning id) select count(*)::text from x$q$), '^ex_l2 \| ERR 42501 \[fin:locked\]');
select zz.chk('L3 maosh to''lovi va avans: yopilgan davr sanasi bilan — rad; joriy sana bilan — yoziladi',
  zz.as('U_KAS', $q$with x as (insert into public.salary_payments (id, "teacherId", "payeeRef", "teacherName", month, paid, date) values ('sp_l1','IQT-T1','teachers:tch1','Sinov','2026-12',1000,'2026-12-31') returning id) select id from x$q$) || ' | ' ||
  zz.as('U_KAS', $q$with x as (insert into public.salary_payments (id, "teacherId", "payeeRef", "teacherName", month, paid, date) values ('sp_l2','IQT-T1','teachers:tch1','Sinov','2026-12',1000,'2027-01-02') returning id) select id from x$q$) || ' | ' ||
  zz.as('U_FM', $q$with x as (insert into public.staff_advances (id, "teacherId", "payeeRef", "teacherName", amount, month, date) values ('adv_l1','IQX-T1','staff:st1','Sinov',1000,'2027-01','2026-12-31') returning id) select id from x$q$),
  '^ERR 42501 \[fin:locked\] Maosh to‘lovi.* \| sp_l2 \| ERR 42501 \[fin:locked\] Xodim avansi');
-- Audit 2026-12-15 (KX-1): hisobotlar xarajat va xodim avansini «month» bo'yicha guruhlaydi — qulf faqat «date»ni tekshirardi (sanasiz
--   yozuv esa tekshiruvdan butunlay o'tardi): ochiq sana + yopilgan oy, mavjud yanvar yozuvining oyini dekabrga o'zgartirish, sanasiz
--   'payroll__' qatori yopilgan dekabrni o'zgartirardi.
select zz.put('L3b', zz.as('U_FM', $q$with x as (insert into public.expenses (id, date, month, category, amount, note, method) values ('ex_k1', '2027-01-02', '2026-12', 'Boshqa', 5000000, 'Sinov', 'bank') returning id) select id from x$q$) || ' | '
  || zz.as('U_FM', $q$with x as (update public.expenses set month = '2026-12' where id = 'ex_l2' returning month) select month from x$q$));
select zz.chk('L3b (KX-1) xarajat: oy sanadan olinadi — ochiq sana + yopilgan oy (bank) yanvarga yoziladi; mavjud yanvar yozuvining oyi dekabrga o''tmaydi',
  zz.get('L3b') || ' | ' || (select string_agg(id || ':' || month, ',' order by id) from public.expenses where id in ('ex_k1', 'ex_l2')) || ' | '
  || (select count(*)::text from public.expenses where month = '2026-12'),
  '^ex_k1 \| 2027-01 \| ex_k1:2027-01,ex_l2:2027-01 \| 1$');
select zz.put('L3c', zz.as('U_FM', $q$with x as (insert into public.expenses (id, date, month, category, amount, note) values ('payroll__2026-12', null, '2026-12', 'Maosh', 7000000, 'Sinov') returning id) select id from x$q$) || ' | '
  || zz.as('U_DIR', $q$with x as (insert into public.expenses (id, date, month, category, amount, note, method) values ('ex_k2', '2026-13-45', '2026-12', 'Boshqa', 1000, 'Sinov', 'bank') returning id) select id from x$q$) || ' | '
  || zz.as('U_FM', $q$with x as (update public.expenses set date = '', month = '2026-12' where id = 'ex_l2' returning id) select id from x$q$));
select zz.chk('L3c (KX-1) sanasiz / noto''g''ri sanali xarajat yopilgan oyga (''payroll__'' hisoblash qatori ham) — oyi bo''yicha rad; mavjud yozuvni sanasiz qilib yopilgan oyga o''tkazish — rad',
  zz.get('L3c') || ' | ' || (select count(*)::text from public.expenses where id in ('payroll__2026-12', 'ex_k2')) || ':' || (select date || '/' || month from public.expenses where id = 'ex_l2'),
  '^ERR 42501 \[fin:locked\] Xarajat \(2026-12 oyi\).* \| ERR 42501 \[fin:locked\] Xarajat \(2026-12 oyi\).* \| ERR 42501 \[fin:locked\].* \| 0:2027-01-02/2027-01$');
select zz.put('L3d', zz.as('U_FM', $q$with x as (insert into public.staff_advances (id, "teacherId", "payeeRef", "teacherName", amount, month, date) values ('adv_k1','IQX-T1','staff:st1','Sinov',1000,'2026-11','2027-01-02') returning id) select id from x$q$) || ' | '
  || zz.as('U_FM', $q$with x as (insert into public.staff_advances (id, "teacherId", "payeeRef", "teacherName", amount, month, date) values ('adv_k2','IQX-T1','staff:st1','Sinov',1000,'2027-01','2027-01-02') returning id) select id from x$q$) || ' | '
  || zz.as('U_DIR', $q$with x as (update public.staff_advances set month = '2026-11' where id = 'adv_k2' returning id) select id from x$q$) || ' | '
  || zz.as('U_FM', $q$with x as (insert into public.staff_advances (id, "teacherId", "payeeRef", "teacherName", amount, month, date) values ('adv_k3','IQX-T1','staff:st1','Sinov',1000,'2026-11',null) returning id) select id from x$q$));
select zz.chk('L3d (KX-1) xodim avansi (vedomost tasdig''idan oldingi noyabr): yopilgan oy (ochiq sana bilan) — rad; yanvar avansini noyabrga o''tkazish — rad; sanasiz (noyabr) — rad; yanvar — yoziladi',
  zz.get('L3d') || ' | ' || (select string_agg(id || ':' || month, ',' order by id) from public.staff_advances where id like 'adv_k%'),
  '^ERR 42501 \[fin:locked\] Xodim avansi \(2026-11 oyi\).* \| adv_k2 \| ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\] Xodim avansi \(2026-11 oyi\).* \| adv_k2:2027-01$');
select zz.chk('L4 qulfni faqat Direktor suradi; bugungi kun yopilmaydi',
  zz.as('U_FM', $q$select public.fin_period_lock('2027-01-01')::text$q$) || ' | ' || zz.as('U_DIR', $q$select public.fin_period_lock('2027-01-02')::text$q$), '^ERR 42501.* \| ERR 22023 \[fin:lock_day\]');
select zz.chk('L4b oldinga surish — erkin (01.01.2027 gacha)', zz.as('U_DIR', $q$select public.fin_period_lock('2027-01-01')::text$q$), '"lockedThrough": "2027-01-01".*"previous": "2026-12-31"|"previous": "2026-12-31".*"lockedThrough": "2027-01-01"');
select zz.chk('L4c endi 01.01.2027 sanasi bilan ham to''lov yozilmaydi', zz.bank('U_KAS', 'man_p_0003', 'T-1', 100000, '2027-01-01'), '^ERR 42501 \[fin:locked\]');
select zz.put('L5', zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31')::text$q$) || ' | ' || zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31', 'Bank ko''chirmasi kech keldi')::text$q$));
select zz.chk('L5 orqaga surish (davrni qayta ochish) — sababsiz rad; sabab bilan — o''tadi va tarixda qoladi',
  zz.get('L5') || ' | ' || (select (o."lockedThrough")::text || ':' || (o.extra ->> 'lockNote') || ':' || (o.extra ->> 'lockPrev') from public.fin_org o where o.id = 'main'),
  '^ERR 22023 \[fin:lock_reason\].* \| \{.*"ok": true.*\} \| 2026-12-31:Bank ko''chirmasi kech keldi:2027-01-01$');
select zz.put('L5b', left(zz.as('U_DIR', $q$select public.fin_period_lock(null, 'Sinov: qulf olib tashlandi')::text$q$), 0) || (zz.js(zz.bank('U_KAS', 'man_p_0004', 'T-1', 100000, '2026-12-31')) ->> 'status'));
select zz.chk('L5b qulfni olib tashlash — sabab bilan; keyin dekabr sanasi bilan to''lov yana yoziladi',
  zz.get('L5b') || ':' || coalesce((select o."lockedThrough"::text from public.fin_org o where o.id = 'main'), 'yo''q'), '^applied:yo''q$');
select zz.chk('L6 qulf o''zgarishlari «O''zgarishlar tarixi»ga yozilgan',
  (select (count(*) >= 3)::text from public.change_log c where c.tbl = 'fin_org' and c.changes::text like '%lockedThrough%'), '^true$');
select zz.chk('L7 kassa holatida davr qulfi ko''rinadi (shakllarda eng erta sana shundan)',
  left(zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31', 'biriktirilmagan: 2 ta')::text$q$), 0) || zz.as('U_KAS', $q$select (public.kassa_state('main') ->> 'lockedThrough')$q$), '^2026-12-31$');

-- ---------- (K) davr qulfi va kassa kunlari ----------
select zz.put('K1', zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":500000,"startDay":"2026-12-31"}')::text$q$));
select zz.chk('K1 birinchi kassa kuni yopilgan davrga qo''yilmaydi', zz.get('K1'), '^ERR 42501 \[fin:locked\] Birinchi kassa kuni');
select zz.put('K2', left(zz.as('U_DIR', $q$select public.kassa_opening_set('{"amount":500000,"startDay":"2027-01-02"}')::text$q$), 0)
  || zz.as('U_KAS', $q$select public.kassa_receipt('{"op":"in_other","amount":10000,"partyType":"other","partyName":"Sinov Shaxs","articleId":"IN-06","basis":"Tilxat, 02.01.2027","note":"Sinov","fiscalNo":"FP-K2","clientRef":"p-k2-0001"}'::jsonb)::text$q$));
select zz.chk('K2 kassa ishga tushdi: 02.01.2027 kuni ochiq', (select status from public.cash_days where desk = 'main' and day = '2027-01-02'), '^open$');
select zz.clock('2027-01-03 10:00+05');   -- ertasi kun: kechagi kassa kuni hali sanalmagan
select zz.put('K3n', (select count(*)::text from public.fin_snapshots));
select zz.chk('K3 ochiq kassa kuni bor — davr yopilmaydi (qulf ham, qulfli surat ham); surat yozilmaydi',
  zz.as('U_DIR', $q$select public.fin_period_lock('2027-01-02')::text$q$) || ' | ' || zz.as('U_DIR', $q$select public.fin_snapshot_take('{"asOf":"2027-01-02","lock":true}')::text$q$)
  || ' | ' || ((select count(*)::text from public.fin_snapshots) = zz.get('K3n'))::text, '^ERR P0001 \[fin:open_day\].*02\.01\.2027.* \| ERR P0001 \[fin:open_day\].* \| true$');
select zz.put('K4', zz.as('U_KAS', $q$select public.kassa_day_close('{"desk":"main","day":"2027-01-02","counted":510000}')::text$q$));
select zz.chk('K4 kun sanab yopilgach davr 02.01.2027 gacha yopiladi',
  (zz.js(zz.get('K4')) -> 'day' ->> 'status') || ' | ' || zz.as('U_DIR', $q$select (public.fin_period_lock('2027-01-02', 'biriktirilmagan: 2 ta') ->> 'lockedThrough')$q$), '^closed \| 2027-01-02$');
select zz.put('K5', zz.as('U_DIR', $q$select public.kassa_day_reopen('main', '2027-01-02', 'Sanash xatosi')::text$q$));
select zz.put('K5b', left(zz.as('U_DIR', $q$select public.fin_period_lock('2027-01-01', 'Kassa kunini tuzatish')::text$q$), 0)
  || zz.as('U_DIR', $q$select (public.kassa_day_reopen('main', '2027-01-02', 'Sanash xatosi') -> 'day' ->> 'status')$q$));
select zz.chk('K5 yopilgan davrdagi kassa kuni qayta ochilmaydi; davr sabab bilan qayta ochilgach — ochiladi',
  zz.get('K5') || ' | ' || zz.get('K5b'), '^ERR 42501 \[fin:locked\] Kassa kuni.* \| open$');

-- ---------- (G) rollar ----------
select zz.chk('G1 kassir va o''qituvchi suratlarni ko''ra olmaydi; anon — hech narsa',
  zz.as('U_KAS', $q$select public.fin_snapshots_list()::text$q$) || ' | ' || zz.as('U_TCH', $q$select public.fin_snapshot_get('fs_20261231_1')::text$q$) || ' | ' || zz.as(null, $q$select public.fin_snapshots_list()::text$q$)
  || ' | ' || zz.as('U_KAS', $q$select count(*)::text from public.fin_snapshots$q$) || ' | ' || zz.as(null, $q$select count(*)::text from public.fin_snapshots$q$),
  '^ERR 42501.* \| ERR 42501.* \| ERR 42501.* \| 0 \| ERR 42501');
select zz.chk('G2 ichki funksiyalar mijozga yopiq',
  zz.as('U_DIR', $q$select app.fin_snapshot_data('2026-12-31')::text$q$) || ' | ' || zz.as('U_DIR', $q$select app.fin_lock_check('2026-12-31', 'x')::text$q$), '^ERR 42501.* \| ERR 42501');
select zz.chk('G3 jadvalni to''g''ridan-to''g''ri faqat Direktor o''qiydi (ismlar bor); 2-ro''yxat — 0 qator (faqat funksiya orqali, ismsiz); hech kim yoza olmaydi',
  zz.as('U_DIR', $q$select count(*)::text from public.fin_snapshots$q$) || ' | ' || zz.as('U_FM', $q$select count(*)::text from public.fin_snapshots$q$) || ' | '
  || zz.as('U_FM', $q$with x as (insert into public.fin_snapshots (id, kind, "asOf", payload, hash) values ('x','manual',now(),'{}','x') returning id) select id from x$q$),
  '^3 \| 0 \| ERR 42501');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  (olindi: ' || coalesce(left(got, 600), '<null>') || ' ; kutilgan: ' || pat || ')' end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
