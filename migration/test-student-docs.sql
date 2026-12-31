-- =====================================================================
-- test-student-docs.sql — bolaning hujjat raqamlari va sog'liq izohi (student-docs.sql): kim o'qiydi, kim faqat kiritadi, eski sahifa
--   hech narsa o'chirmaydi. Haqiqiy rollar (RLS) bilan.
--   (A) o'qish: jadval / ochiq ko'rinish / hujjatlar — har rol; (B) yopiq uch maydonga boshqa yo'l yo'q; (C) qabulxona yozuvi;
--   (D) yangilanishdan oldin ochilgan sahifa; (E) tarix, o'chirish va tiklash; (F) chegirma maydonlari shu yo'ldan yozilmaydi.
--   FAQAT bo'sh sinov bazasida (to'liq zanjirdan keyin). Hammasi bitta tranzaksiyada, oxirida ROLLBACK. Ma'lumotlar to'qima.
--     psql -d <baza> -X -f migration/test-student-docs.sql
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin if exists (select 1 from public.students) then raise exception 'test-student-docs.sql: faqat bo''sh sinov bazasida'; end if; end $g$;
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


set local session_replication_role = replica;
insert into public.users (id, email, role, status, "homeroomClasses", "assignedClasses", "extraRoles") values
  ('U_DIR', 'd@x', 'director', 'active', '[]', '[]', '[]'), ('U_NUR', 'n@x', 'nurse', 'active', '[]', '[]', '[]'), ('U_REC', 'r@x', 'reception', 'active', '[]', '[]', '[]'),
  ('U_ZAV', 'z@x', 'zavuch', 'active', '[]', '[]', '[]'), ('U_ADM', 'a@x', 'admin', 'active', '[]', '[]', '[]'), ('U_AH', 'ah@x', 'admin_head', 'active', '[]', '[]', '[]'),
  ('U_FM', 'f@x', 'finance_mgr', 'active', '[]', '[]', '[]'), ('U_TRE', 'tr@x', 'treasurer', 'active', '[]', '[]', '[]'), ('U_KAS', 'k@x', 'kassir', 'active', '[]', '[]', '[]'),
  ('U_ACC', 'ac@x', 'accountant', 'active', '[]', '[]', '[]'), ('U_HR', 'h@x', 'hr', 'active', '[]', '[]', '[]'), ('U_MKT', 'm@x', 'marketing_mgr', 'active', '[]', '[]', '[]'),
  ('U_SAL', 's@x', 'sales', 'active', '[]', '[]', '[]'), ('U_TCH', 't@x', 'teacher', 'active', '["uz-5-A"]', '["uz-5-A"]', '[]'), ('U_KUR', 'ku@x', 'kurator', 'active', '["uz-5-A"]', '["uz-5-A"]', '[]'),
  ('U_KUREC', 'kr@x', 'kurator', 'active', '[]', '[]', '["reception"]'), ('U_TNUR', 'tn@x', 'teacher', 'active', '[]', '[]', '["nurse"]'),
  ('U_RBL', 'rb@x', 'reception', 'blocked', '[]', '[]', '[]'), ('U_NBL', 'nb@x', 'nurse', 'blocked', '[]', '[]', '[]'),
  ('U_PA', 'pa@x', 'parent', 'active', '[]', '[]', '[]'), ('U_PB', 'pb@x', 'parent', 'active', '[]', '[]', '[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, "extraRoles" = excluded."extraRoles";
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('b1', 'T-1', 'Sinov A', 5, 'A', 'uz', '', 1, '[]'), ('b2', 'T-2', 'Sinov B', 5, 'A', 'uz', '', 2, '[]'), ('b3', 'T-3', 'Sinov C', 6, 'A', 'uz', '', 3, '[]');
insert into public.child_claims (id, uid, "studentId", code, status) values ('cc1', 'U_PA', 'T-1', 'KOD1', 'active');
insert into public.student_private (id, pinfl, metrika, health, "parentPhone", "fatherName", address, "specialCategory", "contractAmount") values
  ('b1', '10000000000001', 'ZZ-MET 1', 'ZZSOG 1', '+998000000001', 'Sinov Ota', 'ZZMANZIL 1', 'contract', 1500000), ('b2', null, '  ', null, '+998000000002', null, null, null, null);
set local session_replication_role = origin;
create or replace function zz.q(p_q text) returns text language plpgsql volatile as $$ declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;   -- yozuvdan KEYINGI holat
create or replace function zz.row1() returns text language sql as $$ select concat_ws('|', pinfl, metrika, health, "parentPhone", "fatherName", address, "specialCategory", "contractAmount") from public.student_private where id = 'b1' $$;

-- ---------- A) kim nimani o'qiydi ----------
select zz.chk('A1 jadval / ochiq ko''rinish / hujjatlar: Direktor 2/2/2; qabulxona va O''IBDO'' 0/2/0; hamshira 0/0/2; ota-ona — o''z farzandi 1/0/0; qolganlar 0/0/0',
  (select string_agg(u || '=' || zz.as(u, 'select count(*) from public.student_private') || '/' || zz.as(u, 'select count(*) from public.student_private_open')
                     || '/' || zz.as(u, 'select count(*) from public.student_docs'), ' ' order by u collate "C")
     from unnest(array['U_DIR','U_NUR','U_REC','U_ZAV','U_ADM','U_AH','U_FM','U_TRE','U_KAS','U_ACC','U_HR','U_MKT','U_SAL','U_TCH','U_KUR','U_KUREC','U_TNUR','U_RBL','U_NBL','U_PA','U_PB']) u),
  '^U_ACC=0/0/0 U_ADM=0/0/0 U_AH=0/0/0 U_DIR=2/2/2 U_FM=0/0/0 U_HR=0/0/0 U_KAS=0/0/0 U_KUR=0/0/0 U_KUREC=0/2/0 U_MKT=0/0/0 U_NBL=0/0/0 U_NUR=0/0/2 U_PA=1/0/0 U_PB=0/0/0 U_RBL=0/0/0 U_REC=0/2/0 U_SAL=0/0/0 U_TCH=0/0/0 U_TNUR=0/0/2 U_TRE=0/0/0 U_ZAV=0/2/0$');
select zz.chk('A2 hamshira qiymatni ko''radi (telefon va manzilsiz)', zz.as('U_NUR', $q$select to_jsonb(d)::text from public.student_docs d where id = 'b1'$q$),
  '^\{"id": "b1", "pinfl": "10000000000001", "health": "ZZSOG 1", "metrika": "ZZ-MET 1"\}$');
select zz.chk('A3 qabulxona / O''IBDO'': telefon, manzil, chegirma bor; hujjatlar — faqat belgi (bo''sh joydan iborat qiymat — kiritilmagan)',
  zz.as('U_REC', $q$select string_agg(to_jsonb(v)::text, ' ' order by id) from public.student_private_open v$q$) || '#'
  || (zz.as('U_REC', $q$select string_agg(to_jsonb(v)::text, ' ' order by id) from public.student_private_open v$q$) = zz.as('U_ZAV', $q$select string_agg(to_jsonb(v)::text, ' ' order by id) from public.student_private_open v$q$))::text,
  '"address": "ZZMANZIL 1".*"hasPinfl": true.*"hasHealth": true.*"hasMetrika": true.*"parentPhone": "\+998000000001".*"contractAmount": 1500000.*"hasPinfl": false.*"hasHealth": false.*"hasMetrika": false.*#true$');
select zz.chk('A4 … qiymatlarning o''zi javobda yo''q', zz.as('U_REC', $q$select string_agg(to_jsonb(v)::text, ' ') from public.student_private_open v$q$), '^((?!10000000000001|ZZ-MET|ZZSOG).)*$');
select zz.chk('A5 ota-ona kabineti — avvalgidek (o''z farzandi, to''liq)', zz.as('U_PA', 'select concat_ws(''|'', id, pinfl, metrika, health, "parentPhone") from public.student_private'), '^b1\|10000000000001\|ZZ-MET 1\|ZZSOG 1\|\+998000000001$');
select set_config('request.jwt.claims', '{"role":"anon"}', true) \gset x_
set local role anon;
-- rad javoblari blok ichida ushlanadi: psql chiqishida «ERROR» qatori qolmaydi (run-tests.sh uni xato deb sanardi)
do $a6$
declare v text := ''; q text;
begin
  foreach q in array array['select count(*) from public.student_private_open', 'select count(*) from public.student_docs', $q$select public.student_private_put('b1', '{}')$q$] loop
    begin execute q; v := v || ' OK'; exception when others then v := v || ' ' || sqlstate; end;
  end loop;
  perform set_config('zz.a6', btrim(v), true);
end $a6$;
reset role; select set_config('request.jwt.claims', '', true) \gset x_
select zz.chk('A6 kirmagan foydalanuvchi — uchalasi ham rad', current_setting('zz.a6', true), '^42501 42501 42501$');

-- ---------- B) boshqa yo'l yo'q ----------
select zz.chk('B1 student_private''ning HAR ustuni ongli ajratilgan: ochiq ko''rinishda yo''qlari — aynan shu uchtasi',
  (select string_agg(column_name, ',' order by column_name) from information_schema.columns c where table_schema = 'public' and table_name = 'student_private'
     and not exists (select 1 from information_schema.columns o where o.table_schema = 'public' and o.table_name = 'student_private_open' and o.column_name = c.column_name)), '^health,metrika,pinfl$');
select zz.chk('B2 uch ustunga tayanadigan ko''rinishlar — faqat shu ikkitasi',
  (select string_agg(distinct w.ev_class::regclass::text, ',' order by w.ev_class::regclass::text) from pg_depend d join pg_rewrite w on w.oid = d.objid
     join pg_attribute t on t.attrelid = d.refobjid and t.attnum = d.refobjsubid
    where d.classid = 'pg_rewrite'::regclass and d.refobjid = 'public.student_private'::regclass and t.attname in ('pinfl', 'metrika', 'health')), '^student_docs,student_private_open$');
select zz.chk('B3 bu maydonlarni ishlatadigan ochiq funksiya — faqat yozuvchi', (select string_agg(p.proname, ',') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosrc ~* 'pinfl|metrika'), '^student_private_put$');
select zz.chk('B4 qiymat bo''yicha qidirib topib bo''lmaydi (ko''rinishda bunday ustun yo''q)', zz.as('U_REC', $q$select count(*) from public.student_private_open where pinfl like '1%'$q$), '^ERR 42703');
select zz.chk('B5 ko''rinishlar orqali yozib bo''lmaydi: ' || x.u || ' ' || x.v, zz.as(x.u, format('update public.%I set id = id', x.v)), '^ERR 42501')
  from (values ('U_REC', 'student_private_open'), ('U_ZAV', 'student_private_open'), ('U_NUR', 'student_docs'), ('U_REC', 'student_docs'), ('U_DIR', 'student_docs')) x(u, v);

-- ---------- C) qabulxona kiritadi ----------
select zz.chk('C1 faqat telefon yuborildi — hujjatlar va qolgan maydonlar joyida', zz.as('U_REC', $q$select public.student_private_put('b1', '{"parentPhone": "+998000000011"}')$q$) || '#' || zz.row1(),
  '^\{"ok": true\}#10000000000001\|ZZ-MET 1\|ZZSOG 1\|\+998000000011\|Sinov Ota\|ZZMANZIL 1\|contract\|1500000$');
select zz.chk('C2 bo''sh / null / bo''sh joy yuborilsa ham hujjatlar O''CHMAYDI; oddiy maydon bo''shatiladi',
  zz.as('U_REC', $q$select public.student_private_put('b1', '{"pinfl": "", "metrika": null, "health": "   ", "address": ""}')$q$) || '#' || zz.row1(),
  '^\{"ok": true\}#10000000000001\|ZZ-MET 1\|ZZSOG 1\|\+998000000011\|Sinov Ota\|\|contract\|1500000$');
select zz.chk('C3 almashtirish: yangi qiymat yoziladi, javobda qiymat yo''q', zz.as('U_REC', $q$select public.student_private_put('b1', '{"pinfl": " 20000000000002 "}')$q$) || '#' || zz.row1(), '^\{"ok": true\}#20000000000002\|ZZ-MET 1\|ZZSOG 1\|');
select zz.chk('C4 maxfiy qatori yo''q o''quvchi: hammasi bilan yaratiladi', zz.as('U_REC', $q$select public.student_private_put('b3', '{"pinfl": "30000000000003", "metrika": "", "birthDate": "2015-01-02", "guardian": "Ota", "hearAbout": "dost"}')$q$)
  || zz.q($q$select '#' || pinfl || '|' || coalesce(metrika, 'null') || '|' || "birthDate" || '|' || guardian || '|' || "hearAbout" from public.student_private where id = 'b3'$q$), '^\{"ok": true\}#30000000000003\|null\|2015-01-02\|Ota\|dost$');
select zz.chk('C5 kirituvchidan keyin belgi chiqadi, qiymat — yo''q', zz.as('U_REC', $q$select "hasPinfl" || '/' || "hasMetrika" from public.student_private_open where id = 'b3'$q$), '^true/false$');
select zz.chk('C6 qo''shimcha «qabulxona» lavozimi ham kiritadi', zz.as('U_KUREC', $q$select public.student_private_put('b2', '{"metrika": "ZZ-MET 2"}')$q$) || zz.q($q$select metrika from public.student_private where id = 'b2'$q$), '^\{"ok": true\}ZZ-MET 2$');
select zz.chk('C7 yozish huquqi yo''q: ' || u, zz.as(u, $q$select public.student_private_put('b1', '{"pinfl": "99999999999999"}')$q$), '^ERR 42501')
  from unnest(array['U_ZAV','U_NUR','U_ADM','U_AH','U_FM','U_KAS','U_HR','U_TCH','U_KUR','U_PA','U_RBL','U_SAL']) u;
select zz.chk('C8 noto''g''ri so''rov: ' || x.n, zz.as('U_REC', format('select public.student_private_put(%L, %L::jsonb)', x.i, x.p)), x.w)
  from (values ('yo''q o''quvchi', 'yoq1', '{"pinfl": "1"}', '^ERR P0002'), ('massiv', 'b1', '[1]', '^ERR 22023'), ('ichma-ich', 'b1', '{"address": {"a": 1}}', '^ERR 22023'),
               ('noma''lum maydon', 'b1', '{"id": "b2"}', '^ERR 22023'), ('bo''sh', 'b1', '{}', '^\{"ok": true\}$')) x(n, i, p, w);
select zz.chk('C9 rad etilganlardan keyin qator o''zgarmagan', zz.row1(), '^20000000000002\|ZZ-MET 1\|ZZSOG 1\|\+998000000011\|Sinov Ota\|\|contract\|1500000$');

-- ---------- D) yangilanishdan oldin ochilgan sahifa (jadvalga to'g'ridan-to'g'ri upsert / update) ----------
select zz.chk('D1 eski qabulxona sahifasi (hamma maydon bo''sh holda upsert): rad, hech narsa o''chmaydi',
  zz.as('U_REC', $q$insert into public.student_private (id, pinfl, metrika, health, "parentPhone", address) values ('b1', '', '', '', '', '')
                   on conflict (id) do update set pinfl = excluded.pinfl, metrika = excluded.metrika, health = excluded.health, "parentPhone" = excluded."parentPhone", address = excluded.address$q$) || '#' || zz.row1(),
  '^ERR 42501.*#20000000000002\|ZZ-MET 1\|ZZSOG 1\|\+998000000011\|');
select zz.chk('D2 … yangi qator qo''shish va to''g''ridan-to''g''ri tahrir ham yo''q', zz.as('U_REC', $q$insert into public.student_private (id, "parentPhone") values ('b9', '1')$q$)
  || '#' || zz.as('U_REC', $q$update public.student_private set pinfl = ''$q$) || '#' || zz.row1(), '^ERR 42501[^#]*#0#20000000000002\|');
select zz.chk('D3 Direktor sahifasi (eski ham) — avvalgidek: ko''radi, tahrirlaydi, ataylab bo''shata oladi',
  zz.as('U_DIR', $q$insert into public.student_private (id, health) values ('b1', '') on conflict (id) do update set health = excluded.health$q$) || '#' || zz.row1(), '^1#20000000000002\|ZZ-MET 1\|\|\+998000000011\|');

-- ---------- E) tarix, o'chirish, tiklash ----------
select zz.chk('E1 almashtirish tarixda: kim va qaysi maydon, qiymatsiz', (select string_agg(changes::text, ' ') from public.change_log where tbl = 'student_private' and row_id = 'b1' and changes ? 'pinfl'), '^((?!0000000).)+$');
select zz.chk('E2 o''chirilgan o''quvchi tiklanganda hujjatlari qaytadi', zz.as('U_DIR', $q$delete from public.students where id = 'b3'$q$) || zz.as('U_DIR', $q$delete from public.student_private where id = 'b3'$q$)
  || zz.as('U_DIR', $q$select count(*) from (select public.restore_deleted_student((select id from public.deleted_records where tbl = 'students' and "rowId" = 'b3'))) x$q$)
  || zz.q($q$select pinfl from public.student_private where id = 'b3'$q$), '^11130000000000003$');
select zz.chk('E3 o''chirilganlar nusxasini qabulxona, O''IBDO'' va hamshira ko''rmaydi', (select string_agg(zz.as(u, 'select count(*) from public.deleted_records'), '') from unnest(array['U_REC','U_ZAV','U_NUR']) u), '^000$');

-- ---------- F) chegirma maydonlari ----------
select zz.chk('F1 toifa / kontrakt shu yo''ldan yozilmaydi', zz.as('U_REC', $q$select public.student_private_put('b2', '{"specialCategory": "contract"}')$q$) || zz.as('U_REC', $q$select public.student_private_put('b2', '{"contractAmount": 1}')$q$), '^ERR 22023.*ERR 22023');

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else ' — olindi: ' || coalesce(got, '<null>') || ' | kutilgan: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
