-- =====================================================================
-- test-acad-year.sql — o'quv yili chegarasi (egasi, 2026-12-20): «Sentyabr 2-sanasidan iyun 30-sanasiga qadar o'quv yili hisoblanadi;
--   maktab yil yakuni o'quv yiliga bog'liq». Sinaladi:
--   (A) app.acad_year_start / app.acad_year_key / app.acad_summer (attendance-sync.sql) — aniq sanalarda (1-sentyabr — hali yozgi
--       ta'til, 2-sentyabrdan yangi yil, 30-iyun — yil ichida, 1-iyul – 1-sentyabr — yozgi ta'til); admin.html ACAD-YEAR bloki bilan bir xil;
--   (B) app.class_rec_open (audit-11-talim.sql): o'quv yili davri 2-sentyabrdan — 1-sentyabrda (yozda) chiqqan o'quvchi joriy yil
--       yozuviga ochiq emas, 2-sentyabrda chiqqan — ochiq; oylik davr oy bo'yicha (sentyabr — yangi yil, iyul–avgust — tugagan yil);
--       o'tgan yil — yopiq, joriy va keyingi — ochiq;
--   (C) davr surati turi (fin-period.sql): 30.06 — 'school_year_end', 31.12 — 'year_end' (moliyaviy yil), boshqa oy oxiri — 'month_end'.
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-acad-year.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Ma'lumot to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) or exists (select 1 from public.fin_snapshots) then
    raise exception 'test-acad-year.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<null>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin execute p_q into r;
  exception when others then get stacked diagnostics v_hint = pg_exception_hint; r := 'ERR ' || sqlstate || coalesce(' [' || nullif(v_hint, '') || ']', '') || ' ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;

-- ---------- (A) yordamchilar: aniq sanalar ----------
select zz.chk('A1 app.acad_year_start: 1-sentyabr — o''tgan yil (yozgi ta''til), 2-sentyabrdan yangi; 30-iyun, 1-iyul, 1-sentyabr — o''sha yil',
  (select string_agg(d || '=' || app.acad_year_start(d::date), ' ' order by d) from unnest(array['2026-08-31', '2026-09-01', '2026-09-02', '2026-12-20',
     '2027-01-15', '2027-06-30', '2027-07-01', '2027-09-01', '2027-09-02']) d),
  '^2026-08-31=2025 2026-09-01=2025 2026-09-02=2026 2026-12-20=2026 2027-01-15=2026 2027-06-30=2026 2027-07-01=2026 2027-09-01=2026 2027-09-02=2027$');
select zz.chk('A2 app.acad_year_key: ''YYYY-YYYY'' kaliti (baho, xarakteristika, fan izohi)',
  app.acad_year_key('2026-09-01') || ' ' || app.acad_year_key('2026-09-02') || ' ' || app.acad_year_key('2027-06-30') || ' ' || app.acad_year_key('2027-08-15'),
  '^2025-2026 2026-2027 2026-2027 2026-2027$');
select zz.chk('A3 app.acad_summer: 1-iyul – 1-sentyabr (30-iyun va 2-sentyabr — o''quv kuni)',
  (select string_agg(d || '=' || app.acad_summer(d::date), ' ' order by d) from unnest(array['2027-06-30', '2027-07-01', '2027-08-31', '2027-09-01', '2027-09-02', '2026-12-20']) d),
  '^2026-12-20=false 2027-06-30=false 2027-07-01=true 2027-08-31=true 2027-09-01=true 2027-09-02=false$');
select zz.chk('A4 yordamchilar o''zgarmas (immutable) — indeks / reja keshida xavfsiz',
  (select string_agg(p.proname || ':' || p.provolatile::text, ',' order by p.proname) from pg_proc p
    where p.pronamespace = 'app'::regnamespace and p.proname in ('acad_year_start', 'acad_year_key', 'acad_summer')),
  '^acad_summer:i,acad_year_key:i,acad_year_start:i$');
select zz.chk('A5 eski oy chegarasi (extract(month) >= 9 / not in (7, 8)) o''quv funksiyalarida qolmagan',
  (select count(*)::text from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname in ('class_rec_open', 'sync_student_class_rows')
      and (p.prosrc ~ 'extract\(month from v_now\) >= 9' or p.prosrc ~ 'not in \(7, 8\)'))
  || ':' || (select count(*)::text from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname in ('class_rec_open', 'sync_student_class_rows')
      and p.prosrc ~ 'app\.acad_(year_start|year_key|summer)'),
  '^0:2$');

-- ---------- (B) app.class_rec_open: joriy o'quv yili 2-sentyabrdan ----------
select set_config('zz.y', app.acad_year_start(app.tashkent_now()::date)::text, true);
select set_config('zz.ay', current_setting('zz.y') || '-' || (current_setting('zz.y')::int + 1), true),
       set_config('zz.py', (current_setting('zz.y')::int - 1) || '-' || current_setting('zz.y'), true),
       set_config('zz.ny', (current_setting('zz.y')::int + 1) || '-' || (current_setting('zz.y')::int + 2), true);
set local iqror.migrating = '1';
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "exitAt") values
  ('IQ-AY1', 'IQ-AY1', 'Sinov Faol', 5, 'A', 'uz', '', null),
  ('IQ-AY2', 'IQ-AY2', 'Sinov Yozda Ketgan', 5, 'A', 'uz', 'chiqdi', current_setting('zz.y') || '-09-01'),
  ('IQ-AY3', 'IQ-AY3', 'Sinov Ikkinchi Sentyabr', 5, 'A', 'uz', 'chiqdi', current_setting('zz.y') || '-09-02');
set local iqror.migrating = '';
select zz.chk('B1 joriy o''quv yili (''YYYY-YYYY'' va chorak): faol — ochiq; 1-sentyabrda (yozgi ta''til) chiqqan — yopiq; 2-sentyabrda chiqqan — ochiq',
  app.class_rec_open('IQ-AY1', 'uz-5-A', current_setting('zz.ay')) || ' ' || app.class_rec_open('IQ-AY1', 'uz-5-A', current_setting('zz.ay') || '-q2')
  || ' ' || app.class_rec_open('IQ-AY2', 'uz-5-A', current_setting('zz.ay')) || ' ' || app.class_rec_open('IQ-AY3', 'uz-5-A', current_setting('zz.ay')),
  '^true true false true$');
select zz.chk('B2 o''tgan o''quv yili — yopiq; keyingi — ochiq (joriy yoki keyingi)',
  app.class_rec_open('IQ-AY1', 'uz-5-A', current_setting('zz.py')) || ' ' || app.class_rec_open('IQ-AY1', 'uz-5-A', current_setting('zz.ny')),
  '^false true$');
select zz.chk('B3 oylik davr oy bo''yicha: sentyabr — joriy yil (ochiq), avgust — o''tgan yilning yozgi ta''tili (yopiq), keyingi iyun va iyul — joriy yil (ochiq)',
  app.class_rec_open('IQ-AY1', 'uz-5-A', current_setting('zz.y') || '-09') || ' ' || app.class_rec_open('IQ-AY1', 'uz-5-A', current_setting('zz.y') || '-08')
  || ' ' || app.class_rec_open('IQ-AY1', 'uz-5-A', (current_setting('zz.y')::int + 1) || '-06') || ' ' || app.class_rec_open('IQ-AY1', 'uz-5-A', (current_setting('zz.y')::int + 1) || '-07'),
  '^true false true true$');
select zz.chk('B4 oylik davr (sentyabr) — 1-sentyabrda chiqqan o''quvchining shu oy yozuvi avvalgidek ochiq (oy boshi bilan solishtiriladi); boshqa sinf — yopiq',
  app.class_rec_open('IQ-AY2', 'uz-5-A', current_setting('zz.y') || '-09') || ' ' || app.class_rec_open('IQ-AY1', 'uz-6-A', current_setting('zz.ay')),
  '^true false$');
select zz.chk('B5 noto''g''ri davr — yopiq',
  app.class_rec_open('IQ-AY1', 'uz-5-A', '2026') || ' ' || app.class_rec_open('IQ-AY1', 'uz-5-A', '2026-13') || ' ' || app.class_rec_open('IQ-AY1', 'uz-5-A', null),
  '^false false false$');

-- ---------- (C) davr surati turi ----------
set local iqror.migrating = '1';
insert into public.users (id, email, role, status) values ('U_DIR', 'd@example.org', 'director', 'active')
  on conflict (id) do update set role = excluded.role, status = excluded.status;
set local iqror.migrating = '';
-- eng yaqin o'tgan 30-iyun va 31-dekabr (400 kunlik oyna ichida), boshqa oy oxiri (bugungi oydan oldingi oy oxiri, 30.06 / 31.12 emas)
select set_config('zz.jun', (make_date(extract(year from app.fin_today())::int - case when app.fin_today() > make_date(extract(year from app.fin_today())::int, 6, 30) then 0 else 1 end, 6, 30))::text, true),
       set_config('zz.dec', (make_date(extract(year from app.fin_today())::int - 1, 12, 31))::text, true);
select set_config('zz.me', (select v.d::text from (values (date_trunc('month', app.fin_today())::date - 1),
                                                         ((date_trunc('month', app.fin_today()) - interval '1 month')::date - 1)) v(d)
                            where to_char(v.d, 'MM-DD') not in ('06-30', '12-31') order by v.d desc limit 1), true);
select zz.chk('C1 surat turi: 30.06 — o''quv yili yakuni (school_year_end), 31.12 — moliyaviy yil yakuni (year_end), boshqa oy oxiri — month_end',
  (select string_agg(x ->> 'kind', ' ' order by o) from (values (1, current_setting('zz.jun')), (2, current_setting('zz.dec')), (3, current_setting('zz.me'))) v(o, d)
     cross join lateral (select zz.as('U_DIR', format($q$select public.fin_snapshot_take('{"asOf":"%s","note":"Sinov"}')::text$q$, v.d))::jsonb as x) j),
  '^school_year_end year_end month_end$');
select zz.chk('C2 ro''yxatda turlar saqlangan (fin_snapshots_list)',
  zz.as('U_DIR', $q$select string_agg(i ->> 'kind', ',' order by i ->> 'kind') from jsonb_array_elements(public.fin_snapshots_list() -> 'items') i$q$),
  '^month_end,school_year_end,year_end$');

select (case when ok then 'PASS ' else 'FAIL ' end) || name || case when ok then '' else E'\n     got: ' || got || E'\n     pat: ' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS, ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
