-- =====================================================================
-- test-audit-12-c6.sql — qayta audit 2026-12-17 (R2 — o'quvchilar / monitoring / o'quv yozuvlari) tuzatishlari sinovi:
--   R2-1 sinf almashtirilganda monitoring «to'liq qamrov» talabi: o'quvchi talabi — o'z yozuvlari ASL sinf(lar)ida o'tkazilgan fanlar
--        (monitoring."origClassKey"; bonus-100.sql app.monitoring_avg / monitoring_guard) — qabul qiluvchi sinf talabi ko'chgan bolaning
--        eski sinf fanlari bilan kengaymaydi (bonus_propose), ko'chgan bola o'tgan oy (lag) chegirmasini yo'qotmaydi; mijoz asl kalitni
--        soxtalashtira olmaydi. admin.html pmLoadCtx (monFullFn) — assets/js/stu-mon.test.mjs (xuddi shu holatlar);
--   R2-2 yopilgan monitoring raundi: Direktorning sinf almashtirishi bloklanmaydi, qabulxona satrni yopilgan raundga yoza olmaydi
--        (attendance-sync.sql sync_student_class_rows + app.monitoring_round_locked; monitoring_guard rolga bog'liq emas); deploydagi
--        bir martalik tuzatish (audit-11-talim.sql) ham qulflangan satrni ko'chirmaydi, raund qayta ochilsa — ko'chiradi;
--   R2-4 sinf kalitlari har yili qayta ishlatiladi: keyingi yil shu kalit xodimi bitiruvchining o'tgan yil xarakteristikasi, oylik
--        xulosasi, davomati, fan izohi, bahosi va monitoringini qayta yoza / o'chira olmaydi, bitiruvchiga yangi yozuv qo'sha olmaydi,
--        sinfdan ketgan o'quvchining satriga tegmaydi (audit-11-talim.sql app.class_rec_open + RLS 5-bo'lim); joriy o'quvchi, shu yil
--        chiqqan o'quvchi va Direktor / O'IBDO' — avvalgidek.
--   Har chaqiruv haqiqiy rol bilan (authenticated + JWT sub) — RLS va GRANT haqiqiy. Sanalar Toshkent soatiga nisbatan (yil chegarasida ham).
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-audit-12-c6.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-audit-12-c6.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
-- joriy / o'tgan oy; joriy o'quv yili (2-sentyabr – 30-iyun, yozda — tugagan yil; app.acad_year_start) va o'tgan o'quv yili, uning may oyi
--   va bitiruv kuni (Toshkent)
select set_config('zz.m',  to_char(app.tashkent_now(), 'YYYY-MM'), true),
       set_config('zz.pm', to_char(app.tashkent_now() - interval '1 month', 'YYYY-MM'), true),
       set_config('zz.y0', app.acad_year_start(app.tashkent_now()::date)::text, true);
select set_config('zz.ay',   current_setting('zz.y0') || '-' || (current_setting('zz.y0')::int + 1), true),
       set_config('zz.pay',  (current_setting('zz.y0')::int - 1) || '-' || current_setting('zz.y0'), true),
       set_config('zz.pmay', current_setting('zz.y0') || '-05', true),
       set_config('zz.grad', current_setting('zz.y0') || '-05-31', true);
set local iqror.migrating = '1';
-- yangi qoida (100 ball bonusi / raund qulfi) joriy va o'tgan oy monitoringiga qo'llanadi
insert into public.config (id, "bonusApprovalFrom") values ('finance', current_setting('zz.m'))
  on conflict (id) do update set "bonusApprovalFrom" = excluded."bonusApprovalFrom";
insert into public.users (id, email, role, status) values
  ('U_DIR','d@example.org','director','active'), ('U_ZAV','z@example.org','zavuch','active'), ('U_REC','r@example.org','reception','active'),
  ('U_H11','h11@example.org','teacher','active'), ('U_K11','k11@example.org','kurator','active'), ('U_T11','t11@example.org','teacher','active')
on conflict (id) do update set role = excluded.role, status = excluded.status;
update public.users set "homeroomClasses" = '["uz-11-A"]' where id = 'U_H11';                                          -- keyingi yil 11-A sinf rahbari
update public.users set "assignedClasses" = '["uz-11-A"]' where id = 'U_K11';                                          -- 11-A kuratori
update public.users set "assignedClasses" = '["uz-11-A"]', "assignedSubjects" = '["Matematika"]' where id = 'U_T11';  -- 11-A Matematika
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "stopFrom", "exitAt", "exitReason") values
  -- R2-1: 10-IT -> 10-MED (sinf ro'yxati bo'yicha talab: 10-sinf)
  ('IQ-1201','IQ-1201','Sinov Kochadi',10,'IT','uz','',null,null,null),
  ('IQ-1202','IQ-1202','Sinov Med A',10,'MED','uz','',null,null,null),
  ('IQ-1203','IQ-1203','Sinov Med B',10,'MED','uz','',null,null,null),
  ('IQ-1206','IQ-1206','Sinov Ikki Sinf',10,'IT','uz','',null,null,null),
  ('IQ-1207','IQ-1207','Sinov Yozuvsiz',10,'MED','uz','',null,null,null),
  -- R2-2: 11-IT / 11-MED (raund yopilgan) / 11-FIZ (raund yopilgan) / 11-BIO
  ('IQ-1211','IQ-1211','Sinov Direktor Kochiradi',11,'IT','uz','',null,null,null),
  ('IQ-1212','IQ-1212','Sinov Qabulxona Kochiradi',11,'IT','uz','',null,null,null),
  ('IQ-1213','IQ-1213','Sinov Yopiq Manba',11,'FIZ','uz','',null,null,null),
  ('IQ-1214','IQ-1214','Sinov Ochiq Raund',11,'IT','uz','',null,null,null),
  ('IQ-1215','IQ-1215','Sinov Eski Kalit',11,'BIO','uz','',null,null,null),
  -- R2-4: 11-A — o'tgan yil bitiruvchisi (arxiv, oxirgi kalitida), joriy o'quvchi, shu yil chiqqan, shu yil 11-B ga o'tgan
  ('IQ-1221','IQ-1221','Sinov Bitiruvchi',11,'A','uz','chiqdi',current_setting('zz.grad'),current_setting('zz.grad'),'bitirdi'),
  ('IQ-1222','IQ-1222','Sinov Joriy 11A',11,'A','uz','',null,null,null),
  ('IQ-1223','IQ-1223','Sinov Shu Yil Chiqdi',11,'A','uz','chiqdi',greatest(date_trunc('month', app.tashkent_now())::date, make_date(app.acad_year_start(app.tashkent_now()::date), 9, 2))::text,greatest(date_trunc('month', app.tashkent_now())::date, make_date(app.acad_year_start(app.tashkent_now()::date), 9, 2))::text,'boshqa'),   -- shu o'quv yilida (sentyabrda — 2-sentyabrdan)
  ('IQ-1224','IQ-1224','Sinov 11B ga Otdi',11,'B','uz','',null,null,null)
on conflict (id) do nothing;
-- R2-1 monitoring: o'tgan oy (lag) va joriy oy — IT: Matematika + Informatika, MED: Biologiya + Kimyo (hammasi tasdiqlangan)
insert into public.monitoring (id, "studentId", "classKey", subject, period, score, status)
select x.sid || '__' || p.per || '__' || x.slug, x.sid, x.ck, x.subj, p.per, x.score, 'approved'
  from (values ('IQ-1201','uz-10-IT','Matematika','matematika',95), ('IQ-1201','uz-10-IT','Informatika','informatika',95),
               ('IQ-1202','uz-10-MED','Biologiya','biologiya',100), ('IQ-1202','uz-10-MED','Kimyo','kimyo',100),
               ('IQ-1203','uz-10-MED','Biologiya','biologiya',92),  ('IQ-1203','uz-10-MED','Kimyo','kimyo',92),
               ('IQ-1206','uz-10-IT','Matematika','matematika',95), ('IQ-1206','uz-10-IT','Informatika','informatika',95)) x(sid, ck, subj, slug, score),
       (values (current_setting('zz.pm')), (current_setting('zz.m'))) p(per);
-- R2-2 monitoring (joriy oy) va raundlar: 11-MED va 11-FIZ yopilgan
insert into public.monitoring (id, "studentId", "classKey", subject, period, score, status) values
  ('IQ-1211__' || current_setting('zz.m') || '__matematika', 'IQ-1211', 'uz-11-IT',  'Matematika', current_setting('zz.m'), 95, 'approved'),
  ('IQ-1212__' || current_setting('zz.m') || '__matematika', 'IQ-1212', 'uz-11-IT',  'Matematika', current_setting('zz.m'), 80, 'approved'),
  ('IQ-1213__' || current_setting('zz.m') || '__matematika', 'IQ-1213', 'uz-11-FIZ', 'Matematika', current_setting('zz.m'), 85, 'approved'),
  ('IQ-1214__' || current_setting('zz.m') || '__matematika', 'IQ-1214', 'uz-11-IT',  'Matematika', current_setting('zz.m'), 75, 'approved'),
  ('IQ-1215__' || current_setting('zz.m') || '__matematika', 'IQ-1215', 'uz-11-IT',  'Matematika', current_setting('zz.m'), 70, 'pending');   -- eski (sinf o'zgarganda ko'chmay qolgan) kalit
insert into public.monitoring_rounds (id, period, "classKey", "closedAt", "closedBy") values
  (current_setting('zz.m') || '__uz-11-MED', current_setting('zz.m'), 'uz-11-MED', now() - interval '1 day', 'U_DIR'),
  (current_setting('zz.m') || '__uz-11-FIZ', current_setting('zz.m'), 'uz-11-FIZ', now() - interval '1 day', 'U_DIR');
-- R2-4: bitiruvchining O'TGAN o'quv yili yozuvlari (11-A kalitida — o'sha yilgi sinf rahbari / o'qituvchilari yozgan)
insert into public.characteristics (id, "studentId", "classKey", year, quarter, term, text, "byName") values
  ('IQ-1221__' || current_setting('zz.pay') || '-q4', 'IQ-1221', 'uz-11-A', current_setting('zz.pay'), 'q4', current_setting('zz.pay') || '-q4',
   'Sinov: a''lochi, intizomli', 'Sinov Eski Rahbar');
insert into public.student_summaries (id, "studentId", "classKey", month, text) values
  ('IQ-1221__' || current_setting('zz.pmay'), 'IQ-1221', 'uz-11-A', current_setting('zz.pmay'), 'Sinov: may oyi yaxshi o''tdi'),
  ('IQ-1224__' || current_setting('zz.m'), 'IQ-1224', 'uz-11-A', current_setting('zz.m'), 'Sinov: 11-A dagi oy');           -- endi 11-B da
insert into public.attendance (id, "studentId", "classKey", month, days) values
  ('IQ-1221__' || current_setting('zz.pmay'), 'IQ-1221', 'uz-11-A', current_setting('zz.pmay'), '{"05":"present","06":"present"}');
insert into public.subject_notes (id, "studentId", "classKey", subject, slug, year, quarter, term, text) values
  ('IQ-1221__' || current_setting('zz.pay') || '-q4__matematika', 'IQ-1221', 'uz-11-A', 'Matematika', 'matematika', current_setting('zz.pay'), 'q4',
   current_setting('zz.pay') || '-q4', 'Sinov: olimpiadaga tayyor');
insert into public.grades (id, "studentId", "classKey", year, subjects) values
  ('IQ-1221__' || current_setting('zz.pay'), 'IQ-1221', 'uz-11-A', current_setting('zz.pay'), '{"Matematika":{"q4":5}}');
set local session_replication_role = replica;   -- «kiritgan: U_T11» belgisi bilan (monitoring_guard uni o'zi qo'yadi — urug' uchun chetlab)
insert into public.monitoring (id, "studentId", "classKey", subject, period, score, status, "enteredBy") values
  ('IQ-1221__' || current_setting('zz.pmay') || '__matematika', 'IQ-1221', 'uz-11-A', 'Matematika', current_setting('zz.pmay'), 90, 'pending', 'U_T11');
set local session_replication_role = origin;
set local iqror.migrating = '';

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
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
-- Holatni o'qish (superuser): VOLATILE — shu buyruqdagi oldingi zz.as amalini ko'radi. Xato — matn bilan (tuzatishdan oldingi bazada
--   ham sinov oxirigacha borsin: yangi ustun yo'qligi FAIL bo'lib ko'rinadi).
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text;
begin
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  return coalesce(r, '<null>');
end $$;
-- admin.html yozuvlari bilan bir xil: setDoc(doc(...), {...}, {merge:true}) = upsert (ON CONFLICT id DO UPDATE berilgan ustunlar).
--   p_orig — mijoz yuborgan soxta "origClassKey" (faqat berilsa yuboriladi).
create or replace function zz.mon(p_sid text, p_ck text, p_subj text, p_score text, p_status text default 'pending', p_period text default null, p_orig text default null) returns text language sql as $$
  select format($f$with x as (insert into public.monitoring (id, "studentId", "classKey", subject, period, score, status%s, "updatedAt") values (%L, %L, %L, %L, %L, %s, %L%s, now())
     on conflict (id) do update set "studentId" = excluded."studentId", "classKey" = excluded."classKey", subject = excluded.subject, period = excluded.period,
       score = excluded.score, status = excluded.status%s, "updatedAt" = excluded."updatedAt"
     returning 1) select count(*)::text from x$f$,
    case when p_orig is null then '' else ', "origClassKey"' end,
    p_sid || '__' || coalesce(p_period, current_setting('zz.m')) || '__' || app.mon_slug(p_subj), p_sid, p_ck, p_subj,
    coalesce(p_period, current_setting('zz.m')), p_score, p_status,
    case when p_orig is null then '' else format(', %L', p_orig) end,
    case when p_orig is null then '' else ', "origClassKey" = excluded."origClassKey"' end)
$$;
create or replace function zz.chr(p_sid text, p_ck text, p_text text, p_term text) returns text language sql as $$
  select format($f$with x as (insert into public.characteristics (id, "studentId", "classKey", year, quarter, term, text, "byUid", "byName", "updatedAt") values (%L, %L, %L, %L, %L, %L, %L, 'SOXTA_UID', 'Sinov', now())
     on conflict (id) do update set "studentId" = excluded."studentId", "classKey" = excluded."classKey", year = excluded.year, quarter = excluded.quarter, term = excluded.term,
       text = excluded.text, "byUid" = excluded."byUid", "byName" = excluded."byName", "updatedAt" = excluded."updatedAt"
     returning 1) select count(*)::text from x$f$,
    p_sid || '__' || p_term, p_sid, p_ck, left(p_term, 9), right(p_term, 2), p_term, p_text)
$$;
create or replace function zz.sum(p_sid text, p_ck text, p_text text, p_month text) returns text language sql as $$
  select format($f$with x as (insert into public.student_summaries (id, "studentId", "classKey", month, text, "byUid", "byName") values (%L, %L, %L, %L, %L, 'SOXTA_UID', 'Sinov')
     on conflict (id) do update set "studentId" = excluded."studentId", "classKey" = excluded."classKey", month = excluded.month, text = excluded.text,
       "byUid" = excluded."byUid", "byName" = excluded."byName"
     returning 1) select count(*)::text from x$f$,
    p_sid || '__' || p_month, p_sid, p_ck, p_month, p_text)
$$;
create or replace function zz.att(p_sid text, p_ck text, p_days text, p_month text) returns text language sql as $$
  select format($f$with x as (insert into public.attendance (id, "studentId", "classKey", month, days) values (%L, %L, %L, %L, %L::jsonb)
     on conflict (id) do update set "studentId" = excluded."studentId", "classKey" = excluded."classKey", month = excluded.month, days = excluded.days
     returning 1) select count(*)::text from x$f$,
    p_sid || '__' || p_month, p_sid, p_ck, p_month, p_days)
$$;
create or replace function zz.note(p_sid text, p_ck text, p_text text, p_term text) returns text language sql as $$
  select format($f$with x as (insert into public.subject_notes (id, "studentId", "classKey", subject, slug, year, quarter, term, text, "byUid", "byName") values (%L, %L, %L, 'Matematika', 'matematika', %L, %L, %L, %L, 'SOXTA_UID', 'Sinov')
     on conflict (id) do update set "studentId" = excluded."studentId", "classKey" = excluded."classKey", text = excluded.text, "byUid" = excluded."byUid", "byName" = excluded."byName"
     returning 1) select count(*)::text from x$f$,
    p_sid || '__' || p_term || '__matematika', p_sid, p_ck, left(p_term, 9), right(p_term, 2), p_term, p_text)
$$;
create or replace function zz.gr(p_sid text, p_ck text, p_subj text, p_year text) returns text language sql as $$
  select format($f$with x as (insert into public.grades (id, "studentId", "classKey", year, subjects) values (%L, %L, %L, %L, %L::jsonb)
     on conflict (id) do update set "studentId" = excluded."studentId", "classKey" = excluded."classKey", year = excluded.year, subjects = excluded.subjects
     returning 1) select count(*)::text from x$f$,
    p_sid || '__' || p_year, p_sid, p_ck, p_year, p_subj)
$$;
create or replace function zz.upd(p_tbl text, p_set text, p_id text) returns text language sql as $$
  select format($f$with x as (update public.%I set %s where id = %L returning 1) select count(*)::text from x$f$, p_tbl, p_set, p_id)
$$;
create or replace function zz.del(p_tbl text, p_id text) returns text language sql as $$
  select format($f$with x as (delete from public.%I where id = %L returning 1) select count(*)::text from x$f$, p_tbl, p_id)
$$;
create or replace function zz.move(p_sid text, p_letter text) returns text language sql as $$
  select format($f$with x as (update public.students set "classLetter" = %L where id = %L returning 1) select count(*)::text from x$f$, p_letter, p_sid)
$$;
-- monitoring_avg qisqa ko'rinishi: «n/required full»
create or replace function zz.ma(p_sid text, p_period text) returns text language sql as $$
  select (a->>'n') || '/' || (a->>'required') || ' ' || (a->>'full') from (select app.monitoring_avg(p_sid, p_period) a) x
$$;

-- ===== R2-1: sinf almashtirish monitoring talabini buzmaydi =====
select zz.chk('A00 tayyorgarlik: ko''chishdan oldin — hammasi to''liq (2/2), joriy va o''tgan oy',
  zz.ma('IQ-1201', current_setting('zz.pm')) || ' | ' || zz.ma('IQ-1201', current_setting('zz.m')) || ' | ' || zz.ma('IQ-1202', current_setting('zz.m'))
  || ' | ' || zz.ma('IQ-1203', current_setting('zz.m')),
  '^2/2 true \| 2/2 true \| 2/2 true \| 2/2 true$');
select zz.chk('A01 Direktor IQ-1201 ni 10-IT -> 10-MED ga o''tkazadi: joriy oy satrlari yangi sinfga ko''chadi, ASL sinfi (origClassKey) saqlanadi; o''tgan oy — tegilmaydi',
  zz.as('U_DIR', zz.move('IQ-1201', 'MED')) || zz.as('U_DIR', zz.move('IQ-1206', 'MED'))
  || ' | ' || zz.q($q$select string_agg(period || ':' || "classKey" || '<' || coalesce("origClassKey", '-'), ',' order by period, id) from public.monitoring where "studentId" = 'IQ-1201'$q$),
  '^11 \| [0-9-]+:uz-10-IT<-,[0-9-]+:uz-10-IT<-,[0-9-]+:uz-10-MED<uz-10-IT,[0-9-]+:uz-10-MED<uz-10-IT$');
select zz.chk('A02 qabul qiluvchi sinf (10-MED) talabi kengaymaydi: MED-A / MED-B joriy oyda to''liq (2/2) — avval 4 ta fan talab qilinib, ikkalasi ham to''liq emas edi',
  zz.ma('IQ-1202', current_setting('zz.m')) || ' | ' || zz.ma('IQ-1203', current_setting('zz.m')),
  '^2/2 true \| 2/2 true$');
select zz.chk('A03 100 ball bonusi MED-A uchun taklif qilinadi (avval not_eligible, required 4)',
  zz.as('U_ZAV', $q$select (public.bonus_propose('IQ-1202', current_setting('zz.m'))->>'ok')$q$), '^true$');
select zz.chk('A04 ko''chgan bola: o''tgan oy (lag — eski sinfda qolgan) va joriy oy (ko''chirilgan) monitoringi o''z sinfi fanlari bilan — to''liq (avval o''tgan oy 0/2)',
  zz.ma('IQ-1201', current_setting('zz.pm')) || ' | ' || zz.ma('IQ-1201', current_setting('zz.m')), '^2/2 true \| 2/2 true$');
select zz.chk('A05 sinf ro''yxati kartasi (monitoring_round_status 10-MED): MED-A, MED-B, ko''chgan bola — to''liq',
  zz.as('U_ZAV', $q$select string_agg((e->>'studentId') || '=' || (e->'mon'->>'full'), ',' order by e->>'studentId')
                      from jsonb_array_elements(public.monitoring_round_status('uz-10-MED', current_setting('zz.m'))->'students') e
                     where e->>'studentId' in ('IQ-1201','IQ-1202','IQ-1203')$q$),
  '^IQ-1201=true,IQ-1202=true,IQ-1203=true$');
select zz.chk('A06 ikki sinfda yozuvi bor bola (IT dan ko''chgan + MED da Biologiya) — talab birlashma (4), Kimyo yo''q -> to''liq emas; yozuvsiz bola — hozirgi sinf talabi (0/2)',
  zz.as('U_ZAV', zz.mon('IQ-1206', 'uz-10-MED', 'Biologiya', '95', 'approved')) || ' | ' || zz.ma('IQ-1206', current_setting('zz.m'))
  || ' | ' || zz.ma('IQ-1207', current_setting('zz.m')),
  '^1 \| 3/4 false \| 0/2 false$');
select zz.chk('A07 asl kalitni mijoz soxtalashtira olmaydi: yangi yozuvda — NULL; mavjud yozuvni PATCH — o''zgarmaydi',
  zz.as('U_ZAV', zz.mon('IQ-1207', 'uz-10-MED', 'Kimyo', '50', 'pending', null, 'uz-10-IT'))
  || '|' || zz.q($q$select coalesce("origClassKey", 'null') from public.monitoring where id = 'IQ-1207__' || current_setting('zz.m') || '__kimyo'$q$)
  || '|' || zz.as('U_ZAV', zz.upd('monitoring', $s$"origClassKey" = 'uz-10-MED'$s$, 'IQ-1201__' || current_setting('zz.m') || '__matematika'))
  || '|' || zz.q($q$select "origClassKey" from public.monitoring where id = 'IQ-1201__' || current_setting('zz.m') || '__matematika'$q$),
  '^1\|null\|1\|uz-10-IT$');

-- ===== R2-4: keyingi yil sinf xodimi bitiruvchining o'tgan yil yozuvlarini o'zgartira / o'chira olmaydi =====
select set_config('zz.c_old', 'IQ-1221__' || current_setting('zz.pay') || '-q4', true);
select zz.chk('C01 tavsifnoma (o''tgan yil): sinf rahbari PATCH — 0 qator (avval 1), upsert — rad, o''chirish — 0 (avval 1); matn joyida',
  zz.as('U_H11', zz.upd('characteristics', $s$text = 'Intizomsiz'$s$, current_setting('zz.c_old')))
  || ' / ' || zz.as('U_H11', zz.chr('IQ-1221', 'uz-11-A', 'Intizomsiz', current_setting('zz.pay') || '-q4'))
  || ' / ' || zz.as('U_H11', zz.del('characteristics', current_setting('zz.c_old')))
  || ' | ' || zz.q($q$select text from public.characteristics where id = current_setting('zz.c_old')$q$),
  '^0 / ERR 42501 «IQ-1221» — o''tgan o''quv yili.* / 0 \| Sinov: a''lochi, intizomli$');
select zz.chk('C02 bitiruvchiga JORIY yil tavsifnomasi qo''shib bo''lmaydi (ma''lumotnoma «oxirgi» xarakteristikani chop etadi) — rad (avval 1)',
  zz.as('U_H11', zz.chr('IQ-1221', 'uz-11-A', 'Intizomsiz', current_setting('zz.ay') || '-q1'))
  || ' | ' || zz.as('U_REC', $q$select public.student_certificate('IQ-1221')->'char'->>'text'$q$),
  '^ERR 42501 «IQ-1221» — o''tgan o''quv yili.* \| Sinov: a''lochi, intizomli$');
select zz.chk('C03 oylik xulosa (o''tgan yil): PATCH / o''chirish — 0 / 0 (avval 1 / 1)',
  zz.as('U_H11', zz.upd('student_summaries', $s$text = 'Sinov: yomon'$s$, 'IQ-1221__' || current_setting('zz.pmay')))
  || ' / ' || zz.as('U_H11', zz.del('student_summaries', 'IQ-1221__' || current_setting('zz.pmay'))),
  '^0 / 0$');
select zz.chk('C04 davomat (o''tgan yil): kurator PATCH — 0 (avval 1); upsert — rad',
  zz.as('U_K11', zz.upd('attendance', $s$days = '{"05":"absent","06":"absent"}'$s$, 'IQ-1221__' || current_setting('zz.pmay')))
  || ' / ' || zz.as('U_K11', zz.att('IQ-1221', 'uz-11-A', '{"05":"absent"}', current_setting('zz.pmay'))),
  '^0 / ERR 42501 new row violates row-level security policy');
select zz.chk('C05 fan izohi (o''tgan yil): fan o''qituvchisi PATCH / o''chirish — 0 / 0 (avval 1 / 1)',
  zz.as('U_T11', zz.upd('subject_notes', $s$text = 'Sinov: tayyor emas'$s$, 'IQ-1221__' || current_setting('zz.pay') || '-q4__matematika'))
  || ' / ' || zz.as('U_T11', zz.del('subject_notes', 'IQ-1221__' || current_setting('zz.pay') || '-q4__matematika')),
  '^0 / 0$');
select zz.chk('C06 baho va monitoring (o''tgan yil): o''qituvchi — rad (avval 1); o''zi kiritgan kutilayotgan ballni o''chirish — 0 (avval 1)',
  zz.as('U_T11', zz.gr('IQ-1221', 'uz-11-A', '{"Matematika":{"q4":2}}', current_setting('zz.pay')))
  || ' / ' || zz.as('U_T11', zz.upd('monitoring', 'score = 40', 'IQ-1221__' || current_setting('zz.pmay') || '__matematika'))
  || ' / ' || zz.as('U_T11', zz.del('monitoring', 'IQ-1221__' || current_setting('zz.pmay') || '__matematika')),
  '^ERR 42501 Baholar: «IQ-1221» — o''tgan o''quv yili.* / ERR 42501 Monitoring: «IQ-1221» — o''tgan o''quv yili.* / 0$');
select zz.chk('C07 shu yil 11-B ga o''tgan o''quvchining 11-A kalitidagi satriga eski sinf rahbari tegolmaydi (avval 1)',
  zz.as('U_H11', zz.upd('student_summaries', $s$text = 'Sinov: begona'$s$, 'IQ-1224__' || current_setting('zz.m'))), '^0$');
select zz.chk('C08 joriy o''quvchi (11-A) — avvalgidek: tavsifnoma, xulosa, davomat, fan izohi, baho, monitoring saqlanadi',
  zz.as('U_H11', zz.chr('IQ-1222', 'uz-11-A', 'Sinov: faol', current_setting('zz.ay') || '-q1'))
  || zz.as('U_H11', zz.sum('IQ-1222', 'uz-11-A', 'Sinov: yaxshi', current_setting('zz.m')))
  || zz.as('U_K11', zz.att('IQ-1222', 'uz-11-A', '{"02":"present"}', current_setting('zz.m')))
  || zz.as('U_T11', zz.note('IQ-1222', 'uz-11-A', 'Sinov: yaxshi', current_setting('zz.ay') || '-q1'))
  || zz.as('U_T11', zz.gr('IQ-1222', 'uz-11-A', '{"Matematika":{"q1":5}}', current_setting('zz.ay')))
  || zz.as('U_T11', zz.mon('IQ-1222', 'uz-11-A', 'Matematika', '88')),
  '^111111$');
select zz.chk('C09 shu o''quv yilida chiqqan o''quvchi — yakuniy tavsifnoma va chiqqan oyining davomati yoziladi (stuInPeriod bilan bir xil)',
  zz.as('U_H11', zz.chr('IQ-1223', 'uz-11-A', 'Sinov: yakuniy', current_setting('zz.ay') || '-q1'))
  || zz.as('U_K11', zz.att('IQ-1223', 'uz-11-A', '{"01":"present"}', current_setting('zz.m'))),
  '^11$');
select zz.chk('C10 o''tgan yil yozuvini Direktor va O''IBDO'' tuzatadi',
  zz.as('U_DIR', zz.upd('characteristics', $s$text = 'Sinov: a''lochi (tuzatildi)'$s$, current_setting('zz.c_old')))
  || zz.as('U_ZAV', zz.upd('student_summaries', $s$text = 'Sinov: tuzatildi'$s$, 'IQ-1221__' || current_setting('zz.pmay')))
  || zz.as('U_DIR', zz.upd('attendance', $s$days = '{"05":"present","06":"late"}'$s$, 'IQ-1221__' || current_setting('zz.pmay'))),
  '^111$');

-- ===== R2-2: yopilgan raund va sinf almashtirish — rolga bog'liq emas =====
select zz.chk('B01 Direktor IQ-1211 ni 11-MED ga (raund yopilgan) o''tkazadi — sinf o''zgaradi (avval 42501 bilan butunlay rad), satr 11-IT da qoladi',
  zz.as('U_DIR', zz.move('IQ-1211', 'MED'))
  || '|' || zz.q($q$select "classLetter" from public.students where id = 'IQ-1211'$q$)
  || '|' || zz.q($q$select "classKey" || '<' || coalesce("origClassKey", '-') from public.monitoring where "studentId" = 'IQ-1211'$q$),
  '^1\|MED\|uz-11-IT<-$');
select zz.chk('B02 qabulxona IQ-1212 ni 11-MED ga o''tkazadi — satr YOPILGAN raundga yozilmaydi (avval yozilardi)',
  zz.as('U_REC', zz.move('IQ-1212', 'MED'))
  || '|' || zz.q($q$select "classKey" from public.monitoring where "studentId" = 'IQ-1212'$q$),
  '^1\|uz-11-IT$');
select zz.chk('B03 manba raundi yopilgan (11-FIZ): Direktor ochiq 11-IT ga o''tkazadi — sinf o''zgaradi, satr yopilgan raunddan chiqmaydi',
  zz.as('U_DIR', zz.move('IQ-1213', 'IT'))
  || '|' || zz.q($q$select "classLetter" from public.students where id = 'IQ-1213'$q$)
  || '|' || zz.q($q$select "classKey" from public.monitoring where "studentId" = 'IQ-1213'$q$),
  '^1\|IT\|uz-11-FIZ$');
select zz.chk('B04 ikkala raund ochiq: qabulxona IQ-1214 ni 11-BIO ga — satr ko''chadi, asl sinf saqlanadi (qo''riqchi qabulxonada ham ishlaydi)',
  zz.as('U_REC', zz.move('IQ-1214', 'BIO'))
  || '|' || zz.q($q$select "classKey" || '<' || coalesce("origClassKey", '-') from public.monitoring where "studentId" = 'IQ-1214'$q$),
  '^1\|uz-11-BIO<uz-11-IT$');
select zz.chk('B05 to''g''ridan-to''g''ri ko''chirish (o''quvchi haqiqiy sinfiga) yopilgan raundga ham, yopilgan raunddan ham — Direktorga rad (qulf ikkala tomonda; avval faqat yangi sinf tekshirilardi)',
  zz.as('U_DIR', zz.upd('monitoring', $s$"classKey" = 'uz-11-MED'$s$, 'IQ-1211__' || current_setting('zz.m') || '__matematika'))
  || ' / ' || zz.as('U_DIR', zz.upd('monitoring', $s$"classKey" = 'uz-11-IT'$s$, 'IQ-1213__' || current_setting('zz.m') || '__matematika')),
  '^ERR 42501 Bu sinf monitoring raundi yopilgan.* / ERR 42501 Bu sinf monitoring raundi yopilgan');
\set iqror_chain 1
\ir audit-11-talim.sql
select zz.chk('B06 deploydagi tuzatish (audit-11-talim.sql qayta): qulflangan raund satrlari ko''chmaydi; ochiq raunddagi eski kalitli satr — ko''chadi (asl sinf bilan)',
  zz.q($q$select string_agg("studentId" || '=' || "classKey" || '<' || coalesce("origClassKey", '-'), ',' order by "studentId") from public.monitoring
           where "studentId" in ('IQ-1211','IQ-1212','IQ-1213','IQ-1215')$q$),
  '^IQ-1211=uz-11-IT<-,IQ-1212=uz-11-IT<-,IQ-1213=uz-11-FIZ<-,IQ-1215=uz-11-BIO<uz-11-IT$');
select zz.chk('B07 Direktor 11-MED raundini qayta ochadi — keyingi deployda IQ-1211 / IQ-1212 satrlari haqiqiy sinfga o''tadi (asl sinf bilan)',
  zz.as('U_DIR', $q$select (public.monitoring_round_set('uz-11-MED', current_setting('zz.m'), 'reopen', 'Sinov: qayta ochildi')->>'ok')$q$),
  '^true$');
\ir audit-11-talim.sql
select zz.chk('B08 qayta ochilgan raund: tuzatish ko''chirdi; 11-FIZ (hali yopiq) — tegilmadi',
  zz.q($q$select string_agg("studentId" || '=' || "classKey" || '<' || coalesce("origClassKey", '-'), ',' order by "studentId") from public.monitoring
           where "studentId" in ('IQ-1211','IQ-1212','IQ-1213')$q$),
  '^IQ-1211=uz-11-MED<uz-11-IT,IQ-1212=uz-11-MED<uz-11-IT,IQ-1213=uz-11-FIZ<-$');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
