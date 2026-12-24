-- =====================================================================
-- test-student-codes.sql — student-ids.sql dagi «arvoh kodlar» (o'quvchisi yo'q student_codes) tozalashi sinovi (egasi, 2026-12-24):
--   moliyaviy yozuvi yoki ota-ona bog'lanishi bor arvoh kod HECH QACHON avtomatik o'chirilmaydi (har jadval alohida tekshiriladi);
--   yozuvi yo'q arvoh kod avvalgidek o'chadi; tirik o'quvchining kodi (id yoki studentId bo'yicha) tegilmaydi; himoya chegarasi
--   (max(5, 20%) va bo'sh o'quvchilar jadvali) avvalgidek; mijoz rollari funksiyalarni chaqira olmaydi; predeploy-checks.sql dagi
--   jadvallar ro'yxati app.student_code_refs dagi bilan BIR XIL.
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin (repo ildizidan):
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-student-codes.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi. Ma'lumot to'qima.
--   Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.student_codes) then
    raise exception 'test-student-codes.sql: o''quvchilar / kodlar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
-- Tashqi kalit va triggerlar bu yerda sinalmaydi: urug' to'g'ridan-to'g'ri yoziladi (superuser; faqat shu tranzaksiyada).
set local iqror.migrating = '1';
set local session_replication_role = replica;
create schema zz;
create table zz.res (n serial, ok boolean, name text, got text);
create or replace function zz.chk(p_name text, p_got text, p_want text) returns void language sql as
  $$ insert into zz.res (ok, name, got) values (p_got is not distinct from p_want, p_name, p_got) $$;
create or replace function zz.ids(p_like text) returns text language sql as
  $$ select coalesce(string_agg(id, ',' order by id), '-') from public.student_codes where id like p_like $$;

-- Tirik o'quvchilar: 60 ta oddiy + docX (studentId = IQ-0042; import dublikati: IQ-0042 kodi arvoh EMAS)
insert into public.students (id, "studentId", name) select 'IQ-1' || lpad(g::text, 3, '0'), 'IQ-1' || lpad(g::text, 3, '0'), 'Sinov' from generate_series(1, 60) g;
insert into public.students (id, "studentId", name) values ('docX', 'IQ-0042', 'Sinov');
insert into public.student_codes (id, code) select id, 'T' || md5(id) from public.students;
insert into public.student_codes (id, code) values ('IQ-0042', 'T0042');

-- A) Har jadval alohida: shu jadvaldagi bitta qator kodni saqlab qoladi. Urug' — ustun turiga qarab majburiy ustunlar to'ldiriladi.
create table zz.src (n serial, tbl text, col text);
insert into zz.src (tbl, col) values
  ('invoices', 'studentId'), ('payments', 'studentId'), ('applied_payments', 'studentId'), ('student_credit', 'id'), ('student_credit', 'studentId'),
  ('credit_ledger', 'studentId'), ('refunds', 'studentId'), ('payment_allocations', 'studentId'), ('cash_docs', 'partyId'),
  ('discount_requests', 'studentId'), ('monitoring_bonus', 'studentId'), ('referral_ledger', 'id'), ('referral_ledger', 'referrerId'),
  ('referral_requests', 'id'), ('referral_requests', 'referrerId'), ('pay_notes', 'id'), ('child_claims', 'studentId'), ('child_claim_attempts', 'studentId');
do $$ declare r record; c record; v_cols text; v_vals text; v_id text; r2 jsonb; k record; begin
  -- tekshiruv cheklovlari (CHECK) sinov qatoriga xalaqit bermasin — faqat shu tranzaksiyada
  for k in select conrelid::regclass t, conname from pg_constraint where contype = 'c'
             and conrelid in (select format('public.%I', tbl)::regclass from zz.src) loop
    execute format('alter table %s drop constraint %I', k.t, k.conname);
  end loop;
  for r in select * from zz.src order by n loop
    v_id := 'IQ-9' || lpad(r.n::text, 3, '0');
    insert into public.student_codes (id, code) values (v_id, 'G' || r.n), ('IQ-8001', 'Gx');
    v_cols := format('%I', r.col); v_vals := quote_literal(v_id);
    for c in select column_name, data_type from information_schema.columns
              where table_schema = 'public' and table_name = r.tbl and column_name <> r.col
                and is_nullable = 'NO' and column_default is null and is_identity = 'NO' and is_generated = 'NEVER' loop
      v_cols := v_cols || format(', %I', c.column_name);
      v_vals := v_vals || ', ' || case when c.data_type in ('text', 'character varying') then quote_literal('zz' || r.n)
        when c.data_type in ('numeric', 'integer', 'bigint', 'smallint') then r.n::text when c.data_type = 'boolean' then 'false'
        when c.data_type = 'date' then 'current_date' when c.data_type like 'timestamp%' then 'now()' when c.data_type = 'jsonb' then '''{}''' else 'null' end;
    end loop;
    execute format('insert into public.%I (%s) values (%s)', r.tbl, v_cols, v_vals);
    r2 := app.student_codes_orphan_cleanup();
    perform zz.chk(format('A%s %s.%s — kod qoldi, yozuvi yo''q qo''shni kod o''chdi', r.n, r.tbl, r.col),
      zz.ids(v_id) || '|' || zz.ids('IQ-8%') || '|' || (r2 ->> 'deleted') || '|' || (r2 -> 'kept')::text,
      v_id || '|-|1|' || jsonb_build_array(jsonb_build_object('id', v_id, 'refs', jsonb_build_array(r.tbl)))::text);
    execute format('delete from public.%I where %I = $1', r.tbl, r.col) using v_id;
    r2 := app.student_codes_orphan_cleanup();
    perform zz.chk(format('A%s yozuv yo''qolgach keyingi tozalash kodni o''chiradi', r.n), zz.ids(v_id) || '|' || (r2 ->> 'deleted'), '-|1');
  end loop;
end $$;

-- B) Bir nechta jadval, takror chaqiruv, tirik kodlar
insert into public.student_codes (id, code) values ('IQ-7001', 'B1'), ('IQ-7002', 'B2'), ('IQ-7003', 'B3');
insert into public.invoices (id, "studentId", month, amount) values ('zz_i1', 'IQ-7001', '2026-10', 100);
insert into public.child_claims (id, uid, "studentId", code) values ('zz_c1', 'U', 'IQ-7001', 'B1');
insert into public.attendance (id, "studentId", month) values ('zz_a1', 'IQ-7002', '2026-10');   -- moliya emas: avvalgidek o'chadi
select zz.chk('B1 yozuvi bori (2 jadval) qoldi; davomati bor / yozuvsizi o''chdi', app.student_codes_orphan_cleanup()::text,
  '{"all": 65, "kept": [{"id": "IQ-7001", "refs": ["invoices", "child_claims"]}], "ghosts": 3, "deleted": 2, "skipped": false}');
select zz.chk('B2 qayta chaqiruv hech narsani o''zgartirmaydi', app.student_codes_orphan_cleanup() ->> 'deleted' || '|' || zz.ids('IQ-7%'), '0|IQ-7001');
select zz.chk('B3 tirik o''quvchilar kodi (studentId bo''yicha ham) joyida', (select count(*)::text from public.student_codes where id not like 'IQ-7%'), '62');
insert into public.student_codes (id, code) values ('', 'B0');
insert into public.invoices (id, "studentId", month, amount) values ('zz_i0', '', '2026-10', 100);
select zz.chk('B4 bo''sh kalit bo''sh studentId''li fakturaga bog''lanmaydi', app.student_code_refs('')::text || app.student_code_refs(null)::text, '{}{}');
delete from public.student_codes where id = '';

-- C) Himoya chegarasi avvalgidek — hamma arvohlar bo'yicha: 83 kodda chegara 16, 75 kodda 15
insert into public.student_codes (id, code) select 'IQ-6' || lpad(g::text, 3, '0'), 'C' || g from generate_series(1, 20) g;
select zz.chk('C1 arvohlar 20% dan ko''p (21 / 83) — hech narsa o''chmaydi', (r ->> 'ghosts') || '|' || (r ->> 'deleted') || '|' || (r ->> 'skipped') || '|' || jsonb_array_length(r -> 'kept'), '21|0|true|1')
  from (select app.student_codes_orphan_cleanup() r) x;
delete from public.student_codes where id > 'IQ-6012' and id like 'IQ-6%';
select zz.chk('C2 chegara ichida (13 / 75) — yozuvsiz 12 tasi o''chadi', (r ->> 'ghosts') || '|' || (r ->> 'deleted') || '|' || (r ->> 'skipped'), '13|12|false')
  from (select app.student_codes_orphan_cleanup() r) x;
insert into public.student_codes (id, code) values ('IQ-6001', 'C1');
create temp table zz_st on commit drop as select * from public.students;
delete from public.students;
select zz.chk('C3 o''quvchilar jadvali bo''sh — hech narsa o''chmaydi', (r ->> 'deleted') || '|' || (r ->> 'skipped'), '0|true') from (select app.student_codes_orphan_cleanup() r) x;

-- D) Huquqlar
select zz.chk('D1 mijoz rollari chaqira olmaydi', string_agg(has_function_privilege(rl, f, 'execute')::text, ','), 'false,false,false,false')
  from unnest(array['anon', 'authenticated']) rl, unnest(array['app.student_code_refs(text)', 'app.student_codes_orphan_cleanup()']) f;

-- E) Ro'yxatlar bir xil: funksiya, predeploy-checks.sql 5-band va shu sinov (fayl repo ildizidan ishga tushirilganda o'qiladi)
\set pre `sed -n '/<kod-havolalari>/,/<\/kod-havolalari>/p' migration/deploy/predeploy-checks.sql | grep -oE "\('[a-z_]+', '[A-Za-z]+'\)" | LC_ALL=C sort | tr -d "' ()" | tr ',\n' '. '`
create function zz.fnlist() returns text language sql as $$
  select string_agg(m[1] || '.' || m[2], ' ' order by (m[1] || '.' || m[2]) collate "C")
    from regexp_matches(pg_get_functiondef('app.student_code_refs(text)'::regprocedure), '\(''([a-z_]+)'', ''([A-Za-z]+)''\)', 'g') m $$;
select zz.chk('E1 predeploy-checks.sql ro''yxati = app.student_code_refs ro''yxati', btrim(:'pre'), zz.fnlist());
select zz.chk('E2 sinovdagi ro''yxat = app.student_code_refs ro''yxati (yangi jadval — sinovga ham)', (select string_agg(tbl || '.' || col, ' ' order by (tbl || '.' || col) collate "C") from zz.src), zz.fnlist());

select case when ok then 'PASS ' || name else 'FAIL ' || name || ' — natija: ' || coalesce(got, 'null') end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
