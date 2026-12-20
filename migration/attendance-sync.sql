\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: attendance-sync.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- attendance-sync.sql — o'quvchi davomati/baholarining HOSILA ma'lumotlarini bazada sinxron ushlash.
--
-- 1) SINF O'ZGARSA — joriy davr yozuvlarining "classKey"i yangi sinfga o'tadi.
--    attendance/grades/monitoring satrlari o'quvchining yozilgan paytidagi sinf kalitini saqlaydi va
--    RLS (att_upd / grades_upd / mon_upd) shu MAVJUD satrdagi kalitni tekshiradi. O'quvchi oy (yil)
--    o'rtasida boshqa sinfga o'tkazilsa (forma, import, «Sinflar»da qayta nomlash), yangi sinf
--    rahbari/o'qituvchisining upserti `new row violates row-level security policy (USING expression)`
--    bilan rad etilardi -> butun sinf davomati saqlanmay qolardi (kurator faqat «Xatolik: 42501»ni
--    ko'rardi), «Bemor» kunlari kasallik chegirmasiga yetib bormasdi.
--    Endi students'da sinf maydonlari (grade/classLetter/track/lang) o'zgarganda o'sha o'quvchining
--    JORIY va keyingi davr satrlari yangi kalitga o'tkaziladi:
--      attendance — month  >= joriy oy (Toshkent);
--      monitoring — period >= joriy oy, eski / yangi sinf raundi qulflangan (yopilgan) satrdan tashqari (audit 2026-12-17, R2-2);
--      grades     — year    = joriy o'quv yili ('YYYY-YYYY'; 2-sentyabr – 30-iyun, yozgi ta'tilda — o'zgarmaydi: app.acad_summer).
--    O'tgan davrlar (tarix) o'zgartirilmaydi. Kalit formulasi admin.html classKeyOf() bilan AYNAN bir xil.
--
-- 2) «DAVOMAT %» (students.attendance) — har davomat yozuvi o'zgarganda AVTOMATIK qayta hisoblanadi.
--    Ilgari faqat DIREKTOR saqlaganda (frontend) yangilanardi; davomatni kunda kurator/sinf rahbari
--    yuritadi va students'ga yozish huquqi yo'q -> «Davomat %» eskirib qolar, ota-ona kabinetida bir
--    sahifada ikki xil raqam chiqardi, xavf ostidagilar ro'yxati noto'g'ri edi.
--    Formula admin.html recomputeAttendancePct() bilan bir xil: (keldi + kech) / (jami − bemor − sababli).
--    Bir martalik tenglash (backfill) ham shu yerda: hosila maydon — har deployda qayta hisoblash xavfsiz
--    (faqat farq qilsa yoziladi; davomat yozuvi yo'q o'quvchiga TEGILMAYDI).
--
-- Ikkala trigger funksiyasi SECURITY DEFINER (kurator students'ga yoza olmaydi; RLS chetlab o'tiladi —
--   faqat hosila ustunlar yangilanadi), search_path qat'iy. Idempotent (run-all.sql zanjirida).
-- =====================================================================

-- O'quvchining sinf kaliti (admin.html classKeyOf: `${lang||'uz'}-${Number(grade)||0}-${classLetter||track||'-'}`).
create or replace function app.student_class_key(p_lang text, p_grade int, p_letter text, p_track text)
returns text language sql immutable set search_path = pg_catalog as $$
  select coalesce(nullif(p_lang, ''), 'uz') || '-' || coalesce(p_grade, 0)::text || '-'
      || coalesce(nullif(p_letter, ''), nullif(p_track, ''), '-')
$$;

-- ---- 1) Sinf o'zgarsa: joriy davr satrlarini yangi kalitga o'tkazish ----
-- Toshkent vaqti (UTC+5) — sinf ko'chirish qoidasi shundan oladi (sinovda vaqtni almashtirib tekshirish mumkin).
create or replace function app.tashkent_now() returns timestamp language sql stable as $$ select now() at time zone 'Asia/Tashkent' $$;

-- O'quv yili (egasi, 2026-12-20): «Sentyabr 2-sanasidan iyun 30-sanasiga qadar o'quv yili hisoblanadi; maktab yil yakuni o'quv yiliga
--   bog'liq». 1-iyul – 1-sentyabr — yozgi ta'til: hozirgina TUGAGAN o'quv yiliga tegishli (yangi yil 2-sentyabrdan). Avval chegara
--   1-sentyabr edi (extract(month) >= 9). Bitta ta'rif — barcha joyda shu yordamchilar (admin.html ACAD-YEAR bloki bilan AYNAN bir xil):
--     app.acad_year_start(kun) — kun tegishli (yozda — hozirgina tugagan) o'quv yili boshlangan kalendar yil: 2026-09-02 … 2027-09-01 -> 2026;
--     app.acad_year_key(kun)   — 'YYYY-YYYY' kaliti (baho, xarakteristika, fan izohi);
--     app.acad_summer(kun)     — yozgi ta'til (1-iyul … 1-sentyabr): sinf o'zgarishi = yangi o'quv yiliga o'tkazish.
--   Buxgalteriya yili (bosh kitob, yilni yopish, 31.12) — kalendar, bu yordamchilarga tegishli emas.
create or replace function app.acad_year_start(p_day date) returns int language sql immutable parallel safe as $$
  select extract(year from p_day)::int - case when extract(month from p_day)::int * 100 + extract(day from p_day)::int >= 902 then 0 else 1 end $$;
create or replace function app.acad_year_key(p_day date) returns text language sql immutable parallel safe as $$
  select app.acad_year_start(p_day)::text || '-' || (app.acad_year_start(p_day) + 1)::text $$;
create or replace function app.acad_summer(p_day date) returns boolean language sql immutable parallel safe as $$
  select extract(month from p_day)::int * 100 + extract(day from p_day)::int between 701 and 901 $$;

create or replace function app.sync_student_class_rows()
returns trigger language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_new  text := app.student_class_key(new.lang, new.grade, new."classLetter", new.track);
  v_old  text := app.student_class_key(old.lang, old.grade, old."classLetter", old.track);
  v_now  timestamp := app.tashkent_now();
  v_mon  text := to_char(v_now, 'YYYY-MM');
  v_ay   text := app.acad_year_key(v_now::date);   -- joriy (yozda — hozirgina tugagan) o'quv yili, 2-sentyabrdan
  v_sids text[];
begin
  if v_new = v_old then return new; end if;
  -- Davomat/baho satrlari o'quvchining studentId'si (bo'lmasa doc id) bilan kalitlangan (admin.html: s.studentId||s._id).
  --   Doc id faqat studentId bo'sh bo'lsa yoki boshqa o'quvchining studentId'si bilan TO'QNASHMASA qo'shiladi
  --   (aks holda boshqa o'quvchining davomat/baho qatorlari shu o'quvchining yangi sinfiga ko'chib ketardi).
  v_sids := array[coalesce(nullif(new."studentId", ''), new.id)];
  if coalesce(new."studentId", '') <> '' and new.id <> new."studentId"
     and not exists (select 1 from public.students s2 where s2."studentId" = new.id and s2.id <> new.id) then
    v_sids := v_sids || new.id;
  end if;
  if coalesce(array_length(v_sids, 1), 0) = 0 then return new; end if;
  update public.attendance set "classKey" = v_new
   where "studentId" = any(v_sids) and month >= v_mon and "classKey" is distinct from v_new;
  -- Monitoring (audit 2026-12-17, R2-2): eski YOKI yangi sinf raundi QULFLANGAN (yangi qoida davri, raund yopilgan —
  --   app.monitoring_round_locked, bonus-100.sql) satr KO'CHIRILMAYDI. Avval ko'chirilardi: monitoring_guard Direktor / O'IBDO' uchun
  --   qabul qiluvchi sinfning yopilgan raundini ko'rib BUTUN o'quvchi yangilanishini rad etardi (sinf umuman almashmasdi), qabulxona
  --   uchun esa qulf tekshirilmay satr yopilgan raundga yozilardi. Endi har rolda bir xil: o'quvchi sinfi o'zgaradi, qulflangan raund
  --   satri o'z joyida qoladi (raund qayta ochilsa — audit-11-talim.sql bir martalik tuzatishi keyingi deployda ko'chiradi). Ko'chgan
  --   satrning ASL sinfi "origClassKey" da saqlanadi (monitoring_guard, R2-1) — qabul qiluvchi sinf talabi o'zgarmaydi.
  update public.monitoring m set "classKey" = v_new
   where m."studentId" = any(v_sids) and m.period >= v_mon and m."classKey" is distinct from v_new
     and not app.monitoring_round_locked(m.period, m."classKey") and not app.monitoring_round_locked(m.period, v_new);
  -- O'quv yili yozuvlari (choraklik baho, tavsifnoma, fan izohlari) faqat O'QUV YILI ICHIDA (2-sentyabr – 30-iyun) ko'chiriladi —
  --   o'quvchi yil o'rtasida boshqa sinfga o'tsa, shu yilning yozuvlari u bilan ketadi. YOZGI TA'TILDA (1-iyul – 1-sentyabr) sinf
  --   o'zgarishi = yangi o'quv yiliga o'tkazish (5-A -> 6-A): v_ay hali TUGAGAN yil, uning yozuvlari eski sinfda qolishi kerak
  --   (ilgari tugagan yilning baholari va tavsifnomalari yangi sinf nomiga o'tib ketardi).
  if not app.acad_summer(v_now::date) then
    update public.grades set "classKey" = v_new
     where "studentId" = any(v_sids) and year = v_ay and "classKey" is distinct from v_new;
    -- Tavsifnoma / fan izohlari ham sinf kaliti bilan (RLS yangi sinf rahbariga shu kalit bo'yicha ruxsat beradi).
    update public.characteristics set "classKey" = v_new
     where "studentId" = any(v_sids) and year = v_ay and "classKey" is distinct from v_new;
    update public.subject_notes set "classKey" = v_new
     where "studentId" = any(v_sids) and year = v_ay and "classKey" is distinct from v_new;
  end if;
  update public.student_summaries set "classKey" = v_new
   where "studentId" = any(v_sids) and month >= v_mon and "classKey" is distinct from v_new;
  return new;
end $$;
revoke all on function app.sync_student_class_rows() from public, anon, authenticated;
grant execute on function app.sync_student_class_rows() to service_role;   -- supabase-grants.sql bilan bir xil (qayta deployda farq chiqmasin)
drop trigger if exists trg_student_class_rows on public.students;
create trigger trg_student_class_rows after update of grade, "classLetter", track, lang on public.students
  for each row execute function app.sync_student_class_rows();

-- ---- 2) «Davomat %» — davomat yozuvi o'zgarganda avtomatik ----
-- Bitta o'quvchi (studentId yoki doc id) bo'yicha foiz. Hisoblanadigan kun bo'lmasa — NULL («Davomat %» ham tozalanadi).
create or replace function app.student_attendance_pct(p_sid text)
returns int language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when x.total > 0 then round(100.0 * x.pres / x.total)::int end
    from (select count(*) filter (where coalesce(e.v, '') in ('present', 'late')) as pres,
                 count(*) filter (where coalesce(e.v, '') not in ('sick', 'excused')) as total
            from public.attendance a
            cross join lateral jsonb_each_text(case when jsonb_typeof(a.days) = 'object' then a.days else '{}'::jsonb end) as e(k, v)
           where a."studentId" = p_sid) x
$$;
revoke all on function app.student_attendance_pct(text) from public, anon;
grant execute on function app.student_attendance_pct(text) to authenticated, service_role;

create or replace function app.sync_student_attendance_pct()
returns trigger language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_pct int;
begin
  if coalesce(new."studentId", '') = '' then return new; end if;
  -- Hisoblanadigan kun qolmasa (masalan yagona «Yo'q» ma'lumotnoma bilan «Bemor»/«Sababli»ga tuzatildi) — foiz NULL bo'ladi
  --   va «Davomat %» ham tozalanadi. Ilgari bu holda trigger qaytib ketardi: eski 0% ota-ona kartasida («Davomat 0%», batafsil
  --   blokda esa «—») va xavf ro'yxatlarida (bosh sahifa, AI tahlil) qolib ketardi. Davomat satri bor o'quvchida bu maydonni
  --   faqat shu trigger yuritadi (admin.html saqlashda students.attendance'ga yozmaydi).
  v_pct := app.student_attendance_pct(new."studentId");
  -- students'da davomat kaliti: studentId; studentId bo'sh (eski) yozuvlarda — doc id.
  update public.students s set attendance = v_pct
   where (s."studentId" = new."studentId" or (coalesce(s."studentId", '') = '' and s.id = new."studentId"))
     and s.attendance is distinct from v_pct;
  return new;
end $$;
revoke all on function app.sync_student_attendance_pct() from public, anon, authenticated;
grant execute on function app.sync_student_attendance_pct() to service_role;
drop trigger if exists trg_attendance_pct on public.attendance;
create trigger trg_attendance_pct after insert or update of days on public.attendance
  for each row execute function app.sync_student_attendance_pct();

-- Bir martalik (va har deployda xavfsiz) tenglash: davomat yozuvi bor o'quvchilarning «Davomat %»i
--   haqiqiy davomatdan hisoblanadi (faqat farq qilsa yoziladi). Hisoblanadigan kuni yo'q (faqat «Bemor»/«Sababli») o'quvchida —
--   NULL (trigger bilan bir xil qoida; avval qolib ketgan eski 0% shu yerda tozalanadi).
--   MATERIALIZED: aks holda planner shartni skanga tushirib, funksiyani har davomat QATORI uchun
--   chaqirardi (3000 o'quvchi / 35k qator: ~4.9 s qulf ostida); endi har o'quvchi uchun bir marta.
with x as materialized (
  select d.sid, app.student_attendance_pct(d.sid) as pct
    from (select distinct a."studentId" as sid from public.attendance a where coalesce(a."studentId", '') <> '') d)
update public.students s set attendance = x.pct
  from x
 where (s."studentId" = x.sid or (coalesce(s."studentId", '') = '' and s.id = x.sid))
   and s.attendance is distinct from x.pct;

notify pgrst, 'reload schema';
