\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: payroll-approval.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- payroll-approval.sql — MAOSH VEDOMOSTI (egasi, 2026-12-24 — yangi tartib): HR oy ma'lumotini buxgalter va kassirga yuboradi →
--     kassir hisoblab, vedomost tayyorlaydi → Moliya menejeri tasdiqlaydi → Direktor imzolaydi va tizimda tasdiqlaydi → shundan keyin
--     kassir tarqatadi. (Avval, D2: Moliya menejeri tayyorlab, HR tasdiqlardi.)
--   * payroll_runs (id = 'YYYY-MM'; draft | hr_sent | submitted | fin_ok | approved | returned) + payroll_lines (har xodim: maosh,
--     ushlanma, o'rinbosarlik, avans, oldingi qoldiq, to'lanadigan). Yozish FAQAT shu fayldagi va payroll-flow.sql dagi RPC'lar orqali.
--   * payroll_hr_send (payroll-flow.sql) — HR; payroll_submit — kassir; payroll_decide — Moliya menejeri, keyin Direktor (bosqich
--     holatdan), hech kim o'zi tayyorlagan yoki o'zi tasdiqlagan bosqichni yana tasdiqlamaydi, qaytarish — izoh bilan;
--     payroll_approve_line — eski (HR tasdiqlagan) oylarda HR / Moliya menejerining O'Z maoshi; payroll_reopen — Direktor (sabab bilan).
--     Har qadam (kim, qachon, izoh, jamlar) — payroll_steps jurnali (payroll-flow.sql).
--   * O'tish oyi config/finance."payrollApprovalFrom": shu oydan boshlab maosh berish (salary_payments) faqat tasdiqlangan
--     vedomostdagi xodimga va tasdiqlangan summadan oshmasdan. Undan oldingi oylar — eski tartib.
--   * Tasdiqlangan oy uchun ta'til, chiqib-kelish belgilari, o'rinbosarlik, bayram kunlari va avans o'zgarmaydi (qayta
--     ochilgandan keyin — mumkin).
--   * Xodim kartasining login havolasi (staff / teachers."userUid") — «o'z qatori» qoidasi unga tayanadi: faqat Direktor yoki server
--     o'zgartiradi, HR o'zi bog'langan kartani o'chira olmaydi (7-bo'lim).
--   * (audit 2026-12-15) Soliqlar avtomatik oyda JShDS ish haqidan ushlab qolinadi (payroll_lines.pit, A2-F2); oldingi qoldiq tasdiqlangan,
--     lekin to'lanmagan oyni ham oladi, to'lov esa xodimning jami qoldig'i bilan cheklanadi (A2-F5); «Yangi noyob ID berish» vedomost
--     qatorlarini ham ko'chiradi (A2-F10); HR o'z davomatiga ta'til / belgi / o'rinbosarlik kiritmaydi (5b, A2-F8).
--   * (audit 2026-12-17) Davr surati / 6710 qarzi — xodimning app.salary_carry qoldig'i (R3-1); to'lov chegarasi ikki tomonlama — jami
--     qoldiq (R1a-2), navbat xodim bo'yicha (R8-1); qayta ochilgan oy qayta yuborilganda tuzatilmagan xodim qatori oxirgi tasdiqlangan
--     qiymatda qoladi, kiritmalar (karta) muhrlanadi (R3-2); HR o'z kartasining maosh / davomat maydonlarini o'zgartirmaydi, Kamera ID
--     takrorlanmaydi (7b, R3-4); qoldig'i bor xodim kartasini HR o'chirmaydi (7, R3-5).
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
-- =====================================================================

-- 1) Sozlama: o'tish oyi (faqat Direktor; shu oydan keyin maosh berilgan bo'lsa — o'zgarmaydi)
alter table public.config add column if not exists "payrollApprovalFrom" text;
create or replace function app.config_payroll_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_new text; v_old text; v_min text;
begin
  if new.id is distinct from 'finance' then return new; end if;
  -- Upsert (setDoc merge): qator bor bo'lsa haqiqiy o'zgarish UPDATE'da tekshiriladi.
  if tg_op = 'INSERT' and exists (select 1 from public.config x where x.id = new.id) then return new; end if;
  v_new := nullif(btrim(coalesce(new."payrollApprovalFrom", '')), '');
  v_old := case when tg_op = 'UPDATE' then nullif(btrim(coalesce(old."payrollApprovalFrom", '')), '') end;
  if v_new is not distinct from v_old then return new; end if;
  if not app.is_system() and not app.is_admin() then
    raise exception 'Maosh tasdig''i o''tish oyini faqat Direktor o''zgartiradi' using errcode = '42501';
  end if;
  if v_new is not null and v_new !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'O''tish oyi YYYY-MM' using errcode = '22023'; end if;
  v_min := least(v_new, v_old);
  if v_min is not null and exists (select 1 from public.salary_payments p where coalesce(p.month, '') >= v_min) then
    raise exception 'Maosh tasdig''i o''tish oyi: % oydan boshlab maosh allaqachon berilgan — o''tish oyini o''zgartirib bo''lmaydi (keyingi oyni tanlang)', v_min
      using errcode = '23514';
  end if;
  return new;
end $$;
revoke all on function app.config_payroll_guard() from public, anon, authenticated;
drop trigger if exists trg_config_payroll_guard on public.config;
create trigger trg_config_payroll_guard before insert or update on public.config
  for each row execute function app.config_payroll_guard();

-- 2) Vedomost jadvallari
create table if not exists public.payroll_runs (
  id              text primary key,                      -- 'YYYY-MM'
  status          text not null default 'draft',         -- draft | hr_sent | submitted | fin_ok | approved | returned (payroll-flow.sql)
  "preparedBy"    text, "preparedAt" timestamptz, "submittedAt" timestamptz, "prepNote" text,
  "approvedBy"    text, "approvedAt" timestamptz, "decisionNote" text,
  "returnedBy"    text, "returnedAt" timestamptz, "returnNote" text,
  "reopenedBy"    text, "reopenedAt" timestamptz, "reopenReason" text,
  totals          jsonb not null default '{}'::jsonb,
  version         int not null default 0
);
-- egasi, 2026-12-24: HR yuborgani va Moliya menejeri tasdig'i (Direktor tasdig'i — approvedBy / approvedAt)
alter table public.payroll_runs add column if not exists "hrBy" text, add column if not exists "hrAt" timestamptz, add column if not exists "hrNote" text,
  add column if not exists "finBy" text, add column if not exists "finAt" timestamptz, add column if not exists "finNote" text;
do $$ begin
  -- egasi, 2026-12-24: hr_sent — HR oy ma'lumotini yubordi; submitted — kassir tayyorladi (Moliya menejerida); fin_ok — Moliya menejeri
  --   tasdiqladi (Direktor imzosida); approved — Direktor tasdiqladi. Eski (torroq) cheklov yangilanadi.
  if not exists (select 1 from pg_constraint where conname = 'payroll_runs_status_chk' and pg_get_constraintdef(oid) like '%fin_ok%') then
    alter table public.payroll_runs drop constraint if exists payroll_runs_status_chk;
    alter table public.payroll_runs add constraint payroll_runs_status_chk check (status in ('draft','hr_sent','submitted','fin_ok','approved','returned'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'payroll_runs_id_chk') then
    alter table public.payroll_runs add constraint payroll_runs_id_chk check (id ~ '^\d{4}-(0[1-9]|1[0-2])$');
  end if;
end $$;
create table if not exists public.payroll_lines (
  id              text primary key,                      -- runId__personType__personId
  "runId"         text not null,
  "personType"    text not null,                         -- teacher | staff
  "personId"      text not null,                         -- maosh kaliti = salary_payments."teacherId" (teacherId / staffId)
  "refId"         text,                                  -- teachers/staff qator id
  name            text,
  gross           numeric not null default 0,            -- nominal (holat/sana prorata)
  deduction       numeric not null default 0,            -- davomat ushlanmasi (yo'qlama, kech, erta, o'z hisobidan, haqsiz ta'til)
  "subBonus"      numeric not null default 0,            -- o'rinbosarlik
  advance         numeric not null default 0,            -- shu oy avanslari (bazadan)
  "carryIn"       numeric not null default 0,            -- oldingi oylardan qolgan qoldiq (bazadan)
  payable         numeric not null default 0,            -- max(0, gross − avans − ushlanma + o'rinbosarlik + qoldiq)
  "workedMin"     numeric,
  details         jsonb not null default '{}'::jsonb,
  "needsDirector" boolean not null default false,        -- HR / Moliya menejerining o'z maoshi
  "directorOkBy"  text, "directorOkAt" timestamptz, "directorNote" text
);
-- (audit 2026-12-15, A2-F2) Ish haqidan USHLAB QOLINADIGAN JShDS: soliqlar avtomatik oyda (fin_org.extra.payTax, fin-gl-payroll.sql) bosh
--   kitob xodim bo'yicha Dt 6710 Kt 6410 yozadi — xodim qo'liga hisoblangan ish haqi − JShDS oladi (SK 381: ish beruvchi soliq agenti,
--   F6.3 «qo'lga» ustuni). payroll_submit bazadan hisoblaydi (app.payroll_pit — bosh kitob formulasi bilan bir xil) va muhrlaydi: to'lanadigan,
--   to'lov chegarasi (app.salary_payment_gate) va keyingi oylar qoldig'i (app.salary_carry) shunchaga kam. Soliqlar o'chiq oyda — 0 (avvalgidek).
--   Avval JShDS faqat bosh kitobda «ushlangan» edi, to'lanadigan va kassa chegarasi uni ayirmasdi: kassir to'liq hisoblangan summani berib,
--   6710 har oy JShDS miqdorida manfiy qolardi.
alter table public.payroll_lines add column if not exists pit numeric not null default 0;
-- (audit 2026-12-17, R3-2) Eski oy qayta ochilib qayta yuborilganda sahifa BARCHA qatorlarni BUGUNGI karta ma'lumotidan (oylik, bonus
--   stavkalari, ish kunlari / soati, «Erkin ish soati», Kamera ID) qayta hisoblardi — retroaktiv farq keyingi maosh bilan jim to'lanardi.
--   Endi: inputs — qator hisoblangan karta kiritmalari (sahifa yuboradi; muhrlanadi, «oxirgi tasdiqlangan → yangi» ko'rinishi uchun);
--   kept — qator oxirgi tasdiqlangan qiymatda qoldirilgan (qayta yuborishda xodim aniq «tuzatish» deb belgilanmagan — payroll_submit);
--   payroll_approved — oyning OXIRGI TASDIQLANGAN qatorlari nusxasi (payroll_decide yozadi; id = oy, lines = {maosh kaliti: qator}). Alohida
--   jadval: payroll_runs ko'p joyda to'liq o'qiladi (qoldiq hisobi, navbat soni) — nusxa faqat qayta yuborish va HR navbatida kerak.
alter table public.payroll_lines add column if not exists inputs jsonb not null default '{}'::jsonb;
alter table public.payroll_lines add column if not exists kept boolean not null default false;
-- (egasi, 2026-12-26) "cardDue" — to'lanadigan summaning KARTAGA o'tkaziladigan qismi: least(to'lanadigan, xodim kartasidagi oylik karta summasi —
--   teachers / staff."cardPay", salary-carryover.sql). Qolgani ("payable" − "cardDue") — kassadan naqd. Avval karta qismi to'ladi: avans,
--   ushlanma, oy o'rtasida ishga kirish naqd qismni kamaytiradi, oldingi qoldiq esa uni oshiradi. Bazadan muhrlanadi (mijoz qiymati emas).
--   Bo'sh (null) — bu relizdan oldin tayyorlangan vedomost (bo'linmagan, avvalgidek beriladi). Bo'linish summani o'zgartirmaydi: to'lov
--   chegarasi, oldingi qoldiq, JShDS va bosh kitob (Dt xarajat Kt 6710) butun summadan; karta qismi 6710 / 5110 (bank), naqd — 6710 / 5010.
alter table public.payroll_lines add column if not exists "cardDue" numeric;
create table if not exists public.payroll_approved (
  id            text primary key,                      -- 'YYYY-MM' (payroll_runs.id)
  lines         jsonb not null default '{}'::jsonb,    -- {maosh kaliti: oxirgi tasdiqlangan qator (id / runId / Direktor tasdig'isiz)}
  "approvedBy"  text, "approvedAt" timestamptz
);
alter table public.payroll_approved enable row level security;
revoke all on public.payroll_approved from anon, authenticated;
grant select on public.payroll_approved to authenticated;
grant all on public.payroll_approved to service_role;
drop policy if exists pa_sel on public.payroll_approved;
create policy pa_sel on public.payroll_approved for select using (app.can_see_salary());
drop index if exists public.payroll_lines_run_idx;   -- payroll_lines_person_uq ("runId", …) shu ishni bajaradi
create unique index if not exists payroll_lines_person_uq on public.payroll_lines("runId", "personId");
alter table public.payroll_runs enable row level security;
alter table public.payroll_lines enable row level security;
revoke all on public.payroll_runs, public.payroll_lines from anon, authenticated;
grant select on public.payroll_runs, public.payroll_lines to authenticated;
grant all on public.payroll_runs, public.payroll_lines to service_role;
drop policy if exists pr_sel on public.payroll_runs;
create policy pr_sel on public.payroll_runs for select using (app.can_see_salary());
drop policy if exists pl_sel on public.payroll_lines;
create policy pl_sel on public.payroll_lines for select using (app.can_see_salary());

-- Shu oy avanslari (bazadan; kassaga qaytarilgani — manfiy yozuv). Quyidagi qoldiq hisobi ham ishlatadi — shuning uchun undan OLDIN
--   (SQL funksiya tanasi yaratilganda tekshiriladi).
create or replace function app.payroll_adv(p_tid text, p_month text) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(coalesce(a.amount, 0)), 0) from public.staff_advances a
   where a."teacherId" = p_tid and coalesce(nullif(a.month, ''), left(coalesce(a.date, ''), 7)) = p_month
$$;
revoke all on function app.payroll_adv(text, text) from public, anon, authenticated;

-- Oldingi oylardan qolgan qoldiq — admin.html carryBalance() bilan AYNAN bir xil, oy bo'yicha:
--   * o'tish oyidan OLDINGI oylar (yoki o'tish oyi belgilanmagan) — eski tartib: oyning qarzi eng so'nggi (date) yozuvidan (teng
--     sanada — eng kattasi), to'lovlar yig'iladi; paid bo'sh (eski yozuv) — to'liq to'langan.
--   * o'tish oyidan boshlab (audit-11, A5-01 / A5-02) — oyning qarzi TASDIQLANGAN vedomost qatoridan: maosh − shu oy avanslari (bazadan)
--     − ushlanma + o'rinbosarlik (darvozadagi «hozirgi qarz» bilan bir xil), berilgani — shu oy yozuvlari paid yig'indisi (bo'sh — 0).
--     Sabab: mijoz yozadigan maosh yozuvidagi gross / ushlanma / avans maydonlariga ishonilardi — kassir (HR / moliya ham) soxta «gross»
--     yoki manfiy summa bilan keyingi oy «oldingi qoldig'i»ni oshirib, HR tasdiqlagan summadan ko'p pul chiqara olardi (HR ekranidagi
--     qayta hisob xuddi shu yozuvlardan hisoblagani uchun farq ko'rinmasdi). Oy qayta ochilib kamroq summa bilan qayta tasdiqlansa —
--     ortiqcha berilgani keyingi oyga MANFIY qoldiq bo'lib o'tadi (eski yozuvdagi eski ushlanma emas, yangi tasdiqlangan qator).
--     Oy hozir tasdiqlanmagan bo'lsa (qayta ochilgan / qayta yuborilgan, HR hali tasdiqlamagan) — shu oy qoldiqqa kirmaydi (faqat HR
--     tasdiqlagan qiymatlar), tasdiqlangach o'zi qo'shiladi; tasdiqlangan vedomostda qatori yo'q xodimga berilgani — butunlay ortiqcha.
--   (audit 2026-12-15, A2-F2) Oyning qarzidan muhrlangan JShDS (payroll_lines.pit) ham ayiriladi — u xodimga emas, byudjetga.
--   (audit 2026-12-15, A2-F5) Tasdiqlangan oy maosh yozuvi bo'lmasa ham (hali to'lanmagan) qoldiqqa KIRADI — tasdiqlangan qarzlarning haqiqiy
--     qoldig'i. Avval «to'lanadigan > 0, hali to'lanmagan oy» chiqarib tashlanardi (ikki marta to'lanmasin deb), lekin o'sha oy o'ziga olgan
--     oldingi qoldiq keyingi oyda YANA sanalardi: sentyabr 1 000 000 dan 600 000 berilgan, oktyabr (to'lanadigan 1 400 000) to'lanmagan, noyabr
--     yana 400 000 qoldiq bilan 1 400 000 — ikkala oy berilsa 3 400 000 (ishlagani 3 000 000); noyabr oldin berilsa — oktyabr esa abadiy
--     qolib ketardi. Ikki marta to'lashdan endi to'lov darvozasidagi JAMI qoldiq chegarasi saqlaydi (app.salary_payment_gate): keyingi oy
--     to'lovi shu oy qarzini ham yopgan bo'lsa, shu oyga berilmaydi.
--   (audit 2026-12-17, R1a-2) app.salary_carry_x — xuddi shu hisob, bitta maosh yozuvisiz (p_excl — yozuv id; null — hammasi): to'lov
--   darvozasi JAMI qoldiqni (p_before '9999-12') yozilayotgan / yangilanayotgan qatorning o'zisiz oladi (upsert'da eski qiymati ikki marta
--   ayirilmasin). app.salary_carry — uning p_excl = null holati (hisob BITTA joyda).
create or replace function app.salary_carry_x(p_tid text, p_before text, p_excl text) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  with f as (select nullif(btrim(coalesce((select c."payrollApprovalFrom" from public.config c where c.id = 'finance'), '')), '') as v_from),
  r as (
    select s.month, coalesce(s.date, '') as ord,
           case when s.gross is not null or s.advance is not null or s.deduction is not null
                then coalesce(s.gross, 0) - coalesce(s.advance, 0) - coalesce(s.deduction, 0) + coalesce(s."subBonus", 0)
                else coalesce(s.net, 0) + coalesce(s."subBonus", 0) end as due,
           s.paid, (f.v_from is not null and s.month >= f.v_from) as gated
      from public.salary_payments s cross join f
     where s."teacherId" = p_tid and coalesce(s.month, '') <> '' and s.month < p_before and s.id is distinct from p_excl),
  r2 as (select month, ord, due, coalesce(paid, due) as paidv from r where not gated),
  d as (select month, max(due) as due from r2 x where ord = (select max(ord) from r2 y where y.month = x.month) group by month),
  p as (select month, sum(paidv) as paid from r2 group by month),
  g as (select month, sum(coalesce(paid, 0)) as paid from r where gated group by month
        union all
        -- (audit, 5-raund) Tasdiqlangan oy, to'lanadigan 0 (oldingi ortiqcha yoki avans uni to'liq yopgan) va maosh yozuvi yo'q: oyning
        --   o'z summasi qoldiqqa kiradi. To'lanadigan 0 bo'lgani uchun hech kim 0 so'mlik yozuv kiritmaydi — avval bu oy o'zlashtirgan
        --   ortiqcha qism keyingi oyda yana ushlanardi (masalan 300 000 ortiqcha, dekabr 100 000 ni yopdi, yanvarda yana 300 000).
        --   (audit 2026-12-15, A2-F5) To'lanadigan > 0, lekin hali to'lanmagan tasdiqlangan oy ham (yuqoridagi izoh) — «payable <= 0» sharti yo'q.
        select l."runId", 0 from public.payroll_lines l
          join public.payroll_runs pr0 on pr0.id = l."runId" and pr0.status = 'approved'
          cross join f
         where l."personId" = p_tid and f.v_from is not null and l."runId" >= f.v_from and l."runId" < p_before
           and not exists (select 1 from r where r.gated and r.month = l."runId")),
  gd as (select coalesce(l.gross - app.payroll_adv(p_tid, g.month) - l.deduction + l."subBonus" - l.pit, 0) - g.paid as bal
           from g join public.payroll_runs pr on pr.id = g.month and pr.status = 'approved'
           left join public.payroll_lines l on l."runId" = g.month and l."personId" = p_tid)
  select coalesce(round(coalesce((select sum(d.due - p.paid) from d join p using (month)), 0) + coalesce((select sum(gd.bal) from gd), 0)), 0)
$$;
revoke all on function app.salary_carry_x(text, text, text) from public, anon, authenticated;
create or replace function app.salary_carry(p_tid text, p_before text) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select app.salary_carry_x(p_tid, p_before, null)
$$;
revoke all on function app.salary_carry(text, text) from public, anon, authenticated;
-- (audit 2026-12-15) Oy oxirida to'lanmagan (yoki ortiqcha to'langan) ish haqi — XODIM bo'yicha BITTA qator, jami qoldiq. Davr surati
--   (6710 ochilish qoldig'i — fin-period.sql app.fin_snapshot_data) va kassa oyi tekshiruvi (kassa-day.sql) shundan oladi. Avval vedomost
--   QATORLARI bo'yicha (to'lanadigan − berilgan) qo'shilardi: to'lanadigan oldingi qoldiqni ("carryIn") o'z ichiga oladi — bir xodimning ikki
--   ochiq oyi (qisman to'langan oy va keyingi tasdiqlangan oy; A2-F5 dan keyin — to'lanmagan oy va keyingisi ham) qoldiqni IKKI MARTA sanardi.
--   (audit 2026-12-17, R3-1 / R1a-1) Qarz — XODIMNING app.salary_carry QOLDIG'I (p_month dan keyingi oy oldidan): to'lov darvozasi va keyingi
--   oy «oldingi qoldig'i» aynan shu hisob bilan ishlaydi, surat / 6710 ochilish qoldig'i / kassa oyi tekshiruvi ham shu sonni ko'radi.
--   Avvalgi «to'lanadigan − carryIn − berilgan» qatorlar yig'indisi salary_carry'dan ajralib ketardi: (1) to'lanadigan 0 ga qirqilgan oy
--   (avans + ushlanma > maosh) manfiy qismni yo'qotib, keyingi oy to'liq berilgach ham «qarz» qolardi; (2) o'tish oyidan OLDINGI tasdiqlangan
--   (sinov) vedomost tasdiqlash rejimidagidek sanalardi — o'sha oy eski tartibda (maosh yozuvidan) to'langan bo'lsa manfiy «qarz»; (3) oy qayta
--   ochilib xodim vedomostdan olib tashlansa, unga berilgani ikki marta ayirilardi (birinchi qatorning carryIn'i ham uni o'z ichiga olgan);
--   (4) birinchi qatorning muhrlangan carryIn'i eskirardi — eski oy qarzi keyin Direktor tomonidan to'lansa yana sanalardi. Endi bunday
--   farq yo'q. Nomzodlar — shu oygacha tasdiqlangan vedomost qatori yoki maosh yozuvi bor maosh kalitlari (eski tartibdagi to'lanmagan
--   qoldiq ham — 6710 shuni ham o'z ichiga oladi); qarzi 0 bo'lgani ham qaytadi (iste'molchilar due <> 0 bilan filtrlaydi).
--   month — xodimning shu oygacha oxirgi tasdiqlangan vedomost oyi (bo'lmasa — oxirgi maosh yozuvi oyi; 6710 xodim kartasi shu oy qatoridan
--   aniqlanadi); payable — o'sha oy qatoriniki (qatori yo'q — null), paid — o'sha oy uchun berilgani (ikkalasi ma'lumot uchun).
create or replace function app.salary_owed(p_month text)
returns table(month text, "personId" text, name text, payable numeric, paid numeric, due numeric)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with nx as (select to_char(to_date(p_month || '-01', 'YYYY-MM-DD') + interval '1 month', 'YYYY-MM') as m),
  k as (select l."personId" as pid from public.payroll_lines l join public.payroll_runs r on r.id = l."runId" and r.status = 'approved'
         where l."runId" <= p_month and coalesce(l."personId", '') <> ''
        union
        select s."teacherId" from public.salary_payments s
         where coalesce(s.month, '') <> '' and s.month <= p_month and coalesce(s."teacherId", '') <> ''),
  ll as (select distinct on (l."personId") l."personId" as pid, l."runId" as m, nullif(btrim(coalesce(l.name, '')), '') as nm, l.payable as pay
           from public.payroll_lines l join public.payroll_runs r on r.id = l."runId" and r.status = 'approved'
          where l."runId" <= p_month order by l."personId", l."runId" desc),
  sp as (select distinct on (s."teacherId") s."teacherId" as pid, s.month as m, nullif(btrim(coalesce(s."teacherName", '')), '') as nm
           from public.salary_payments s where coalesce(s.month, '') <> '' and s.month <= p_month
          order by s."teacherId", s.month desc, coalesce(s.date, '') desc),
  x as (select k.pid, coalesce(ll.m, sp.m) as m, ll.pay,
               coalesce(ll.nm, (select t.name from public.teachers t where coalesce(nullif(btrim(t."teacherId"), ''), t.id) = k.pid order by t.id limit 1),
                        (select s.name from public.staff s where coalesce(nullif(btrim(s."staffId"), ''), s.id) = k.pid order by s.id limit 1), sp.nm, '') as nm
          from k left join ll on ll.pid = k.pid left join sp on sp.pid = k.pid)
  select x.m, x.pid, x.nm, x.pay,
         coalesce((select sum(coalesce(s.paid, 0)) from public.salary_payments s where s."teacherId" = x.pid and s.month = x.m), 0),
         app.salary_carry(x.pid, nx.m)
    from x cross join nx
$$;
revoke all on function app.salary_owed(text) from public, anon, authenticated;

-- 3) RPC: yuborish — kassir (egasi, 2026-12-24; avval Moliya menejeri / Direktor)
--   (audit 2026-12-17, R3-2) Qayta ochilgan (avval tasdiqlangan) oy qayta yuborilganda: oxirgi tasdiqlangan vedomostdagi xodim qatori
--   OXIRGI TASDIQLANGAN qiymatda qoladi (maosh, ushlanma, o'rinbosarlik, ishlagan vaqt, tafsilot, karta kiritmalari) — qator faqat aniq
--   tuzatish belgisi bilan ("correct": true) yangi qiymat oladi; tasdiqlangan, lekin bu safar yuborilmagan xodim ham tasdiqlangan qiymati
--   bilan qaytadi — uni vedomostdan faqat {"personType", "personId", "correct": true, "remove": true} olib tashlaydi. Avans, oldingi qoldiq
--   va JShDS (soliq sozlamasi — pit_withheld tuzatish yo'li) har doim bazadan qayta hisoblanadi. Yangi xodim — yuborilgan qiymat bilan.
--   Sabab: sahifa barcha qatorlarni BUGUNGI karta ma'lumotidan qayta hisoblardi (oylik oshirilgan, bonus stavkasi, ish kunlari, «Erkin ish
--   soati», Kamera ID o'zgargan) — bitta unutilgan xodimni qo'shish uchun ochilgan oy hammaga retroaktiv farq berib, u keyingi maosh bilan
--   jim to'lanardi (qayta tekshiruv ham bugungi ma'lumotdan hisoblagani uchun farq ko'rinmasdi). Eski (keshdagi) sahifa belgisiz yuborsa
--   ham — tasdiqlangan qiymatlar saqlanadi. Oxirgi tasdiqlangan qatorlar — payroll_approved (payroll_decide yozadi); bu jadvaldan oldin
--   tasdiqlangan oy qayta ochilib, hali qayta yuborilmagan bo'lsa — joriy qatorlari aynan tasdiqlangan qatorlar (birinchi qayta yuborishda
--   olinadi). Qator xodimga maosh kaliti, bo'lmasa xodim kartasi (personType + refId) bo'yicha moslanadi — ID shu orada tuzatilgan
--   (rekey_payroll_id) bo'lsa ham bir odam ikki qator bo'lib qolmaydi.
create or replace function public.payroll_submit(p_month text, p_lines jsonb, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); r public.payroll_runs%rowtype; x jsonb; v_type text; v_pid text; v_ref text; v_name text; v_link text;
        v_g numeric; v_d numeric; v_s numeric; v_a numeric; v_c numeric; v_p numeric; v_w numeric; v_nd boolean; v_pit numeric;
        n int := 0; t_g numeric := 0; t_d numeric := 0; t_p numeric := 0; t_pit numeric := 0; v_ids text[] := '{}'; n_over int; s_over numeric;
        v_prev jsonb; v_pk text; v_old jsonb; v_kept boolean; v_fix boolean; v_det jsonb; v_inp jsonb; v_nm text; v_used text[] := '{}';
        n_kept int := 0; n_fix int := 0; n_del int := 0; v_cp numeric; v_cd numeric; t_cd numeric := 0;
begin
  if v_uid is null or not app.is_cashier() then
    raise exception 'Ruxsat yo''q: oylik vedomostni kassir tayyorlaydi' using errcode = '42501';
  end if;
  if coalesce(p_month, '') !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'Oy YYYY-MM' using errcode = '22023'; end if;
  -- (audit-11, A5-03) Kelgusi (hali boshlanmagan) oy uchun vedomost yo'q: davomat ushlanmasi va o'rinbosarlik hali yo'q, tasdiqlansa
  --   o'sha oyning ta'til / avans / o'rinbosarlik kiritmalari oldindan qulflanardi. Joriy (tugamagan) oy — tayyorlash mumkin (ushlanma
  --   «bugungacha»), lekin oy tugaguncha uni faqat Direktor tasdiqlaydi (payroll_decide). Sana — server (Toshkent) kuni.
  if p_month > to_char(app.fin_today(), 'YYYY-MM') then
    return jsonb_build_object('ok', false, 'reason', 'future', 'month', p_month);
  end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'empty');
  end if;
  insert into public.payroll_runs(id) values (p_month) on conflict (id) do nothing;
  select * into r from public.payroll_runs where id = p_month for update;
  if r.status in ('submitted', 'fin_ok', 'approved') then return jsonb_build_object('ok', false, 'reason', 'status', 'status', r.status); end if;
  -- egasi, 2026-12-24: avval HR oy ma'lumotini (xodimlar, davomat, ta'til) buxgalter va kassirga yuboradi (payroll_hr_send)
  if r."hrBy" = v_uid then return jsonb_build_object('ok', false, 'reason', 'self', 'status', r.status); end if;
  if r."hrAt" is null then return jsonb_build_object('ok', false, 'reason', 'no_hr', 'status', r.status); end if;
  -- (R3-2) oxirgi tasdiqlangan qatorlar: saqlangani (payroll_approved), bo'lmasa — qayta ochilgandan beri qayta yuborilmagan oyning joriy
  --   qatorlari (qayta yuborish "approvedAt"ni bo'shatadi: tasdiqlangan, qayta ochilgan va hali qayta yuborilmagan oyda u bor — qatorlar o'sha
  --   tasdiqniki; bu relizdan oldin tasdiqlangan oylar shu yo'l bilan olinadi va saqlanadi)
  select a.lines into v_prev from public.payroll_approved a where a.id = p_month and jsonb_typeof(a.lines) = 'object';
  if v_prev is null and r.status in ('returned', 'hr_sent') and r."reopenedAt" is not null and r."approvedAt" is not null then
    select jsonb_object_agg(l."personId", to_jsonb(l) - array['id', 'runId', 'needsDirector', 'directorOkBy', 'directorOkAt', 'directorNote', 'kept'])
      into v_prev from public.payroll_lines l where l."runId" = p_month;
    if v_prev is not null then
      insert into public.payroll_approved (id, lines, "approvedBy", "approvedAt") values (p_month, v_prev, r."approvedBy", r."approvedAt")
        on conflict (id) do nothing;
    end if;
  end if;
  delete from public.payroll_lines where "runId" = p_month;
  for x in select value from jsonb_array_elements(p_lines) loop
    v_type := x->>'personType'; v_pid := btrim(coalesce(x->>'personId', ''));
    if coalesce(v_type, '') not in ('teacher', 'staff') or v_pid = '' then
      raise exception 'Vedomost qatori noto''g''ri (xodim turi yoki ID yo''q)' using errcode = '22023';
    end if;
    if v_pid = any(v_ids) then raise exception 'Vedomostda takroriy maosh ID: %', v_pid using errcode = '23505'; end if;
    v_ids := v_ids || v_pid;
    -- Xodim bazadan (ID, ism, teskari havola): mijoz yuborgan refId'ga ishonilmaydi (o'z qatori «Direktor tasdig'i»dan chetlab o'tmasin).
    v_ref := null; v_name := null; v_link := null; v_cp := null;
    if v_type = 'teacher' then
      select t.id, t.name, t."userUid", t."cardPay" into v_ref, v_name, v_link, v_cp from public.teachers t where coalesce(nullif(btrim(t."teacherId"), ''), t.id) = v_pid limit 1;
    else
      select s.id, s.name, s."userUid", s."cardPay" into v_ref, v_name, v_link, v_cp from public.staff s where coalesce(nullif(btrim(s."staffId"), ''), s.id) = v_pid limit 1;
    end if;
    -- (R3-2) shu xodimning oxirgi tasdiqlangan qatori: maosh kaliti, bo'lmasa xodim kartasi bo'yicha
    v_fix := coalesce(x -> 'correct' = 'true'::jsonb, false);
    v_old := null; v_pk := null;
    if v_prev is not null then
      if v_prev ? v_pid and not (v_pid = any(v_used)) then v_pk := v_pid;
      elsif v_ref is not null then
        select e.key into v_pk from jsonb_each(v_prev) e
         where e.value ->> 'personType' = v_type and e.value ->> 'refId' = v_ref and not (e.key = any(v_used)) order by e.key limit 1;
      end if;
      if v_pk is not null then v_old := v_prev -> v_pk; v_used := v_used || v_pk; end if;
    end if;
    if coalesce(x -> 'remove' = 'true'::jsonb, false) then
      if v_old is null or not v_fix then
        raise exception 'Vedomost: «%» qatorini olib tashlash faqat qayta ochilgan oyda, oxirgi tasdiqlangan vedomostdagi xodim uchun va tuzatish belgisi bilan', v_pid
          using errcode = '22023';
      end if;
      n_del := n_del + 1;
      continue;
    end if;
    if v_ref is null then raise exception 'Vedomost: «%» ID''li xodim topilmadi (o''chirilgan yoki ID o''zgargan) — qayta hisoblang', v_pid using errcode = '23503'; end if;
    v_kept := v_old is not null and not v_fix;
    if v_kept then
      v_g := round(coalesce((v_old ->> 'gross')::numeric, 0)); v_d := round(coalesce((v_old ->> 'deduction')::numeric, 0));
      v_s := round(coalesce((v_old ->> 'subBonus')::numeric, 0)); v_w := (v_old ->> 'workedMin')::numeric;
      v_det := case when jsonb_typeof(v_old -> 'details') = 'object' then v_old -> 'details' else '{}'::jsonb end;
      v_inp := case when jsonb_typeof(v_old -> 'inputs') = 'object' then v_old -> 'inputs' else '{}'::jsonb end;
      v_nm := nullif(btrim(coalesce(v_old ->> 'name', '')), '');
      n_kept := n_kept + 1;
    else
      begin
        v_g := round(coalesce((x->>'gross')::numeric, 0)); v_d := round(coalesce((x->>'deduction')::numeric, 0));
        v_s := round(coalesce((x->>'subBonus')::numeric, 0)); v_w := (x->>'workedMin')::numeric;
      exception when others then raise exception 'Vedomost qatori: summa noto''g''ri (%)', v_pid using errcode = '22023'; end;
      if v_g < 0 or v_d < 0 or v_s < 0 then raise exception 'Vedomost qatori: manfiy summa (%)', v_pid using errcode = '22023'; end if;
      v_det := case when jsonb_typeof(x->'details') = 'object' then x->'details' else '{}'::jsonb end;
      -- karta kiritmalari (oylik, holat / sanalar, ish vaqti, Kamera ID) — sahifa yuboradi; ko'rsatish va keyingi qayta yuborish uchun muhrlanadi
      v_inp := case when jsonb_typeof(x->'inputs') = 'object' and length((x->'inputs')::text) <= 4000 then x->'inputs' else '{}'::jsonb end;
      v_nm := nullif(btrim(coalesce(x->>'name', '')), '');
      if v_old is not null then n_fix := n_fix + 1; end if;
    end if;
    -- Avans va oldingi qoldiq — BAZADAN (mijoz qiymati emas).
    v_a := app.payroll_adv(v_pid, p_month);
    v_c := app.salary_carry(v_pid, p_month);
    -- (audit 2026-12-15, A2-F2) Ushlab qolinadigan JShDS — bazadan (soliqlar avtomatik oyda; bosh kitob soliq yozuvi bilan bir xil formula:
    --   app.payroll_pit, fin-gl-payroll.sql — zanjirda keyinroq, plpgsql chaqiruv ishga tushganda aniqlanadi). Soliqlar o'chiq — 0.
    v_pit := coalesce(app.payroll_pit(p_month, v_type, v_ref, v_g, v_d, v_s), 0);
    v_p := greatest(0, round(v_g - v_a - v_d + v_s + v_c - v_pit));
    v_cd := least(v_p, greatest(0, round(coalesce(v_cp, 0))));   -- karta qismi: xodim kartasidagi HOZIRGI summadan (qayta ochilgan oyda ham)
    -- HR / Moliya menejerining o'z qatori — Direktor tasdig'ida. Xodim kartasi foydalanuvchiga ikki yo'l bilan bog'lanadi: asosiy havola
    --   (users."staffRefType" / "staffRefId") yoki teskari havola (staff / teachers."userUid", staff-user-link.sql — ikkinchi lavozim
    --   kartasi shu yo'l bilan bog'lanadi); ikkalasi ham tekshiriladi (kassa moduli app.kassa_user_cards bilan bir xil qoida).
    v_nd := exists (select 1 from public.users u where u.role in ('hr', 'finance_mgr')
                     and ((u."staffRefType" = v_type and u."staffRefId" = v_ref) or u.id = nullif(v_link, '')));
    insert into public.payroll_lines(id, "runId", "personType", "personId", "refId", name, gross, deduction, "subBonus", advance, "carryIn", payable,
                                     "workedMin", details, "needsDirector", pit, inputs, kept, "cardDue")
    values (p_month || '__' || v_type || '__' || v_pid, p_month, v_type, v_pid, v_ref, coalesce(v_nm, v_name),
            v_g, v_d, v_s, v_a, v_c, v_p, v_w, v_det, v_nd, v_pit, v_inp, v_kept, v_cd);
    n := n + 1; t_g := t_g + v_g; t_d := t_d + v_d; t_p := t_p + v_p; t_pit := t_pit + v_pit; t_cd := t_cd + v_cd;
  end loop;
  -- (R3-2) oxirgi tasdiqlangan vedomostdagi, lekin bu safar yuborilmagan (va olib tashlanmagan) xodimlar — tasdiqlangan qiymati bilan
  if v_prev is not null then
    for v_pk, v_old in select e.key, e.value from jsonb_each(v_prev) e where not (e.key = any(v_used)) order by e.key loop
      v_type := v_old ->> 'personType';
      if coalesce(v_type, '') not in ('teacher', 'staff') then continue; end if;
      v_ref := nullif(btrim(coalesce(v_old ->> 'refId', '')), ''); v_pid := null; v_name := null; v_link := null; v_cp := null;
      -- karta bo'lsa — uning HOZIRGI maosh kaliti (ID shu orada tuzatilgan bo'lishi mumkin); karta yo'q — tasdiqlangan kalit
      if v_ref is not null and v_type = 'teacher' then
        select coalesce(nullif(btrim(t."teacherId"), ''), t.id), t.name, t."userUid", t."cardPay" into v_pid, v_name, v_link, v_cp from public.teachers t where t.id = v_ref;
      elsif v_ref is not null then
        select coalesce(nullif(btrim(s."staffId"), ''), s.id), s.name, s."userUid", s."cardPay" into v_pid, v_name, v_link, v_cp from public.staff s where s.id = v_ref;
      end if;
      v_pid := coalesce(v_pid, v_pk);
      if v_pid = any(v_ids) then continue; end if;   -- shu xodim (yangi kaliti bilan) yuqorida yuborilgan
      v_ids := v_ids || v_pid;
      v_g := round(coalesce((v_old ->> 'gross')::numeric, 0)); v_d := round(coalesce((v_old ->> 'deduction')::numeric, 0));
      v_s := round(coalesce((v_old ->> 'subBonus')::numeric, 0)); v_w := (v_old ->> 'workedMin')::numeric;
      v_a := app.payroll_adv(v_pid, p_month);
      v_c := app.salary_carry(v_pid, p_month);
      v_pit := coalesce(app.payroll_pit(p_month, v_type, v_ref, v_g, v_d, v_s), 0);
      v_p := greatest(0, round(v_g - v_a - v_d + v_s + v_c - v_pit));
      v_cd := least(v_p, greatest(0, round(coalesce(v_cp, 0))));
      v_nd := v_ref is not null and exists (select 1 from public.users u where u.role in ('hr', 'finance_mgr')
                                             and ((u."staffRefType" = v_type and u."staffRefId" = v_ref) or u.id = nullif(v_link, '')));
      insert into public.payroll_lines(id, "runId", "personType", "personId", "refId", name, gross, deduction, "subBonus", advance, "carryIn", payable,
                                       "workedMin", details, "needsDirector", pit, inputs, kept, "cardDue")
      values (p_month || '__' || v_type || '__' || v_pid, p_month, v_type, v_pid, v_ref, coalesce(nullif(btrim(coalesce(v_old ->> 'name', '')), ''), v_name),
              v_g, v_d, v_s, v_a, v_c, v_p, v_w, case when jsonb_typeof(v_old -> 'details') = 'object' then v_old -> 'details' else '{}'::jsonb end,
              v_nd, v_pit, case when jsonb_typeof(v_old -> 'inputs') = 'object' then v_old -> 'inputs' else '{}'::jsonb end, true, v_cd);
      n := n + 1; n_kept := n_kept + 1; t_g := t_g + v_g; t_d := t_d + v_d; t_p := t_p + v_p; t_pit := t_pit + v_pit; t_cd := t_cd + v_cd;
    end loop;
  end if;
  if n = 0 then raise exception 'Vedomost bo''sh qoldi (hamma qator olib tashlandi)' using errcode = '22023'; end if;
  -- Yuborilgan vaqt — moliya soati (app.fin_now: jonli bazada now(), sinov bazasida test soati): payroll_decide shu vaqtni yuqoridagi
  --   «bugun» (app.fin_today) bilan bir soatda solishtiradi (oy tugamasdan yuborilganmi — audit-11 r4, A5-03).
  update public.payroll_runs
     set status = 'submitted', "preparedBy" = v_uid, "preparedAt" = app.fin_now(), "submittedAt" = app.fin_now(),
         "prepNote" = nullif(btrim(coalesce(p_note, '')), ''), "approvedBy" = null, "approvedAt" = null, "decisionNote" = null,
         "finBy" = null, "finAt" = null, "finNote" = null, totals = jsonb_build_object('count', n, 'gross', t_g, 'deduction', t_d, 'payable', t_p, 'pit', t_pit, 'card', t_cd), version = version + 1
   where id = p_month;
  perform app.payroll_step(p_month, 'submit', p_note, true);
  -- (audit-11, A5-02) Qayta ochilgan oy: shu oy allaqachon berilgani yangi to'lanadigandan ko'p bo'lsa — ortiqchasi yo'qolmaydi, keyingi
  --   oy vedomostida «oldingi qoldiq» (manfiy) bo'lib ushlanadi (app.salary_carry); Moliya menejeriga shu yerda ko'rsatiladi.
  select count(*), coalesce(sum(o.paid - o.payable), 0) into n_over, s_over
    from (select l.payable, (select coalesce(sum(coalesce(s.paid, 0)), 0) from public.salary_payments s
                              where s."teacherId" = l."personId" and s.month = p_month) as paid
            from public.payroll_lines l where l."runId" = p_month) o
   where o.paid > o.payable + 0.5;
  return jsonb_build_object('ok', true, 'count', n, 'payable', t_p, 'version', r.version + 1, 'overpaid', n_over, 'overpaidSum', s_over, 'pit', t_pit, 'card', t_cd,
                            'reopened', v_prev is not null, 'kept', n_kept, 'corrected', n_fix, 'removed', n_del);
end $$;
revoke all on function public.payroll_submit(text, jsonb, text) from public, anon;
grant execute on function public.payroll_submit(text, jsonb, text) to authenticated, service_role;

-- Tasdiqlash (egasi, 2026-12-24): Moliya menejeri (submitted → fin_ok), keyin Direktor imzosi (fin_ok → approved). Bosqich vedomost
--   holatidan aniqlanadi; har bosqichda faqat o'sha rol. Tayyorlagan odam tasdiqlamaydi, Moliya menejeri sifatida tasdiqlagan odam
--   Direktor sifatida tasdiqlamaydi (reason 'self'). Izoh bilan qaytarish — shu bosqich egasida (kassir tuzatib qayta yuboradi).
--   Oy tugamasdan yuborilgan vedomost ham o'tishi mumkin (masalan dekabr maoshi): oxirgi qaror doim Direktorda; sahifa ogohlantiradi.
--   HR menejer endi tasdiqlamaydi (u oy ma'lumotini yuboradi — payroll_hr_send, payroll-flow.sql): avval HR oxirgi tasdiqni berardi.
--   Direktor tasdiqlaganda «Direktor tasdig'i kerak» qatorlari (HR / Moliya menejerining o'z maoshi) ham shu tasdiq bilan yopiladi.
create or replace function public.payroll_decide(p_month text, p_approve boolean, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); r public.payroll_runs%rowtype; v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if v_uid is null or not (app.has_role('finance_mgr') or app.has_role('director')) then
    raise exception 'Ruxsat yo''q: oylik vedomostni Moliya menejeri, keyin Direktor tasdiqlaydi' using errcode = '42501';
  end if;
  select * into r from public.payroll_runs where id = p_month for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  if r.status not in ('submitted', 'fin_ok') then return jsonb_build_object('ok', false, 'reason', 'not_submitted', 'status', r.status); end if;
  if r.status = 'submitted' and not app.has_role('finance_mgr') then
    return jsonb_build_object('ok', false, 'reason', 'stage', 'need', 'finance_mgr', 'status', r.status);
  end if;
  if r.status = 'fin_ok' and not app.has_role('director') then
    return jsonb_build_object('ok', false, 'reason', 'stage', 'need', 'director', 'status', r.status);
  end if;
  if r."preparedBy" = v_uid or (r.status = 'fin_ok' and r."finBy" = v_uid) then return jsonb_build_object('ok', false, 'reason', 'self'); end if;
  if not coalesce(p_approve, false) then
    if v_note is null then return jsonb_build_object('ok', false, 'reason', 'note_required'); end if;
    update public.payroll_runs set status = 'returned', "returnedBy" = v_uid, "returnedAt" = app.fin_now(), "returnNote" = v_note where id = p_month;
    perform app.payroll_step(p_month, 'return', v_note, false);
    return jsonb_build_object('ok', true, 'status', 'returned');
  end if;
  if p_month > to_char(app.fin_today(), 'YYYY-MM') then return jsonb_build_object('ok', false, 'reason', 'future', 'status', r.status); end if;
  if r.status = 'submitted' then
    update public.payroll_runs set status = 'fin_ok', "finBy" = v_uid, "finAt" = app.fin_now(), "finNote" = v_note where id = p_month;
    perform app.payroll_step(p_month, 'fin_ok', v_note, false);
    return jsonb_build_object('ok', true, 'status', 'fin_ok');
  end if;
  -- Direktor butun vedomostni tasdiqlaydi — HAR qator belgilanadi (reports-roles.sql 5b keyingi deployda «Direktor tasdig'i»siz qatorni
  --   qayta so'ramasin)
  update public.payroll_lines l set "directorOkBy" = v_uid, "directorOkAt" = app.fin_now() where l."runId" = p_month and l."directorOkAt" is null;
  update public.payroll_runs set status = 'approved', "approvedBy" = v_uid, "approvedAt" = app.fin_now(), "decisionNote" = v_note where id = p_month;
  -- (audit 2026-12-17, R3-2) tasdiqlangan qatorlar nusxasi: oy qayta ochilib qayta yuborilganda tuzatilmagan xodim shu qiymatda qoladi
  --   (payroll_submit) va «oxirgi tasdiqlangan → yangi» farqi ko'rsatiladi (sahifa).
  insert into public.payroll_approved (id, lines, "approvedBy", "approvedAt")
  select p_month, coalesce(jsonb_object_agg(l."personId", to_jsonb(l) - array['id', 'runId', 'needsDirector', 'directorOkBy', 'directorOkAt', 'directorNote', 'kept']), '{}'::jsonb),
         v_uid, app.fin_now()
    from public.payroll_lines l where l."runId" = p_month
  on conflict (id) do update set lines = excluded.lines, "approvedBy" = excluded."approvedBy", "approvedAt" = excluded."approvedAt";
  perform app.payroll_step(p_month, 'approve', v_note, true);
  return jsonb_build_object('ok', true, 'status', 'approved');
end $$;
revoke all on function public.payroll_decide(text, boolean, text) from public, anon;
grant execute on function public.payroll_decide(text, boolean, text) to authenticated, service_role;

-- HR / Moliya menejerining o'z maosh qatori — faqat Direktor tasdig'i bilan to'lanadi.
create or replace function public.payroll_approve_line(p_line text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); l public.payroll_lines%rowtype; v_st text;
begin
  if v_uid is null or not app.has_role('director') then raise exception 'Ruxsat yo''q: faqat Direktor' using errcode = '42501'; end if;
  select * into l from public.payroll_lines where id = p_line for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  if not l."needsDirector" then return jsonb_build_object('ok', false, 'reason', 'not_needed'); end if;
  select status into v_st from public.payroll_runs where id = l."runId";
  if coalesce(v_st, '') not in ('submitted', 'fin_ok', 'approved') then return jsonb_build_object('ok', false, 'reason', 'not_submitted'); end if;
  update public.payroll_lines set "directorOkBy" = v_uid, "directorOkAt" = now(), "directorNote" = nullif(btrim(coalesce(p_note, '')), '')
   where id = p_line;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.payroll_approve_line(text, text) from public, anon;
grant execute on function public.payroll_approve_line(text, text) to authenticated, service_role;

-- Direktor: tasdiqlangan oyni qayta ochish (sabab bilan) — berilgan maoshlar saqlanadi; kassir qayta tayyorlaydi (yangi tartibdan oldin
--   tasdiqlangan oyda avval HR ma'lumotni yuboradi).
create or replace function public.payroll_reopen(p_month text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); r public.payroll_runs%rowtype;
begin
  if v_uid is null or not app.has_role('director') then raise exception 'Ruxsat yo''q: oyni faqat Direktor qayta ochadi' using errcode = '42501'; end if;
  if coalesce(btrim(p_reason), '') = '' then return jsonb_build_object('ok', false, 'reason', 'note_required'); end if;
  select * into r from public.payroll_runs where id = p_month for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  if r.status <> 'approved' then return jsonb_build_object('ok', false, 'reason', 'not_approved', 'status', r.status); end if;
  update public.payroll_runs set status = 'returned', "reopenedBy" = v_uid, "reopenedAt" = now(), "reopenReason" = btrim(p_reason),
         "returnedBy" = v_uid, "returnedAt" = now(), "returnNote" = 'Qayta ochildi: ' || btrim(p_reason)
   where id = p_month;
  perform app.payroll_step(p_month, 'reopen', p_reason, false);
  return jsonb_build_object('ok', true, 'status', 'returned');
end $$;
revoke all on function public.payroll_reopen(text, text) from public, anon;
grant execute on function public.payroll_reopen(text, text) to authenticated, service_role;

-- 4) To'lov darvozasi (o'tish oyidan): tasdiqlangan vedomost, xodim qatori, Direktor tasdig'i (kerak bo'lsa), summa chegarasi.
--   Kassaga qaytarilgan maosh (moliya moduli, kassa-links.sql «Xodim qaytargan pul») — MANFIY yozuv, faqat kassa funksiyasi ichida
--   (bayroq iqror.kassa_rpc): berilganni kamaytiradi, chegaradan oshmaydi — darvozadan o'tadi (oy shu orada qayta ochilgan bo'lsa ham).
--   Kassa moduli o'rnatilmagan bazada bu bayroqni hech narsa qo'ymaydi — darvoza avvalgidek.
--   (audit-11, A5-01) Darvoza mijoz yozgan maydonlarga ishonmaydi (kassir / HR / moliya PostgREST orqali o'z JWT'si bilan yozadi):
--     * manfiy summa — faqat kassa funksiyasidan (yuqoridagi istisno), boshqa yo'l bilan HECH QAYSI oyga yozilmaydi (o'tish oyi
--       belgilanmagan bo'lsa ham): avval manfiy qator chegaraga kirmasdan «berilgan»ni kamaytirib, keyingi to'lovni tasdiqlangan
--       summadan oshirishga yo'l ochardi;
--     * o'tish oyi belgilangach undan OLDINGI oy (eski tartib, chegarasiz) maoshini faqat Direktor (yoki server) yozadi: eski oyga soxta
--       «gross»li qator keyingi oylar «oldingi qoldig'i»ni oshirib, vedomost tasdig'ini chetlab o'tardi (kassa moduli ham bunday oy
--       uchun naqd maoshni faqat Direktorga beradi — kassa_salary_pay; kassaga qaytgan pul — yuqoridagi istisno). Xodim ID'sini
--       tuzatish (rekey_payroll_id — faqat kalit o'zgaradi) bu qoidaga kirmaydi;
--     * o'tish oyidan boshlab yozuvning maosh / ushlanma / o'rinbosarlik / avans / qoldiq maydonlari tasdiqlangan vedomost qatori va
--       bazadan yoziladi (mijoz yuborgani e'tiborsiz) — chek, hisobot va kassa qaytimi (oy hisob qiymatlari) shu qiymatni ko'radi.
--   (audit-11, A5-02) Summa chegarasi faqat pul berilganda (paid > 0): oy qayta ochilib kamroq summa bilan qayta tasdiqlangan bo'lsa,
--     0 so'mlik tuzatish yozuvi pul chiqarmaydi va rad etilmaydi (ortiqcha berilgani app.salary_carry bilan keyingi oyga o'tadi).
--   (audit 2026-12-15, A2-F5) Oy chegarasidan tashqari JAMI qoldiq chegarasi: xodimga jami berilgan shu oygacha (shu oy bilan) tasdiqlangan
--     qarzlardan oshmaydi — keyingi oylar va hozir tasdiqlanmagan (qayta ochilgan) oy uchun berilgani shu oy chegarasidan ayiriladi (ular
--     app.salary_carry ga kirmaydi). Navbat — avvalgidek xodim-oy bo'yicha.
--   (audit 2026-12-15, A2-F2) Hozirgi qarz va keyingi oyga qoldiq — muhrlangan JShDS (payroll_lines.pit) ayirilgan holda.
--   (audit 2026-12-15, A2-F10) «Yangi noyob ID berish» (rekey_payroll_id, iqror.rekey) yoki server faqat kalitni ko'chirsa — tekshiruvsiz: summa
--     va oy o'zgarmaydi, vedomost qatori ham shu amalda yangi kalitga ko'chadi. Avval tasdiqlangan vedomost bo'yicha maosh olgan xodimning
--     yozuvlari «vedomostda yo'q» bo'lib, ID tuzatish butunlay rad etilardi.
--   (audit 2026-12-17, R1a-2) JAMI qoldiq chegarasi ikki tomonlama: xodimning barcha tasdiqlangan (va eski tartibdagi) oylari qoldig'i —
--     app.salary_carry_x(.., '9999-12', shu yozuvsiz) — keyingi oylarda berilgani ham, keyin oshirilgan oldingi oy ham shu yerda; hozir
--     tasdiqlanmagan (qayta ochilgan) oy esa qoldiqqa kirmaydi (o'z hisobi ham, berilgani ham) — faqat o'sha oy uchun o'z hisobidan (vedomost
--     qatori) ORTIQ berilgani oldingi qarzni yopgan deb ayiriladi. Avvalgi chegara (shu oy qarzi − keyingi va tasdiqlanmagan oylar uchun
--     berilgan HAMMA pul) bir tomonlama edi: Direktor sentyabrni qayta ochsa oktyabr maoshini umuman berib bo'lmasdi (sentyabrga berilgani
--     oktyabrdan ayirilardi, sentyabr hisobi esa qoldiqda yo'q), oldingi oyga keyin qo'shilgan bonus (top-up) ham rad etilardi.
--   (audit 2026-12-17, R8-1) Navbat — XODIM bo'yicha ('iqror_salpay:<maosh kaliti>'), avval xodim+oy edi: chegara xodimning BARCHA oylari
--     to'lovini o'qiydi, bir xodimning ikki oyi parallel to'lansa ikkalasi ham bir-birining to'lovini ko'rmay chegaradan o'tardi (ikki baravar).
--     Shu navbatni kassa qaytimi (kassa-links.sql: app.kassa_link_prelock, app.kassa_cash_guard) ham oladi; qulf tartibi o'zgarmagan: S → P → L4.
create or replace function app.salary_payment_gate() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_from text; v_st text; l public.payroll_lines%rowtype; v_paid numeric; v_live numeric; v_cap numeric;
        v_adv numeric; v_carry numeric; v_moved boolean := false; v_other numeric; v_tot numeric; v_unap numeric;
begin
  if tg_op = 'INSERT' and coalesce(new.paid, 0) < 0 and coalesce(current_setting('iqror.kassa_rpc', true), '') = '1' then return new; end if;
  if tg_op = 'UPDATE' and new.paid is not distinct from old.paid and new.month is not distinct from old.month then
    if new."teacherId" is not distinct from old."teacherId" then return new; end if;
    v_moved := true;   -- faqat xodim kaliti o'zgardi (ID tuzatish) — summa va oy o'sha
    if coalesce(current_setting('iqror.rekey', true), '') = '1' or app.is_system() then return new; end if;
  end if;
  if not v_moved and coalesce(new.paid, 0) < 0 then
    raise exception 'Maosh yozuvi: berilgan summa manfiy bo''lmaydi — xodim qaytargan pul faqat «Kassa» orqali (kirim orderi bilan) yoziladi'
      using errcode = '23514';
  end if;
  select nullif(btrim(coalesce(c."payrollApprovalFrom", '')), '') into v_from from public.config c where c.id = 'finance';
  if v_from is null then return new; end if;
  if coalesce(new.month, '') < v_from then
    if v_moved or app.is_system() or app.is_admin() then return new; end if;
    raise exception 'Maosh berilmaydi: % oy maosh tasdig''i tartibidan (o''tish oyi %) oldingi oy — bunday oy maoshini faqat Direktor yozadi',
      coalesce(nullif(new.month, ''), '(oysiz)'), v_from using errcode = '42501';
  end if;
  select status into v_st from public.payroll_runs where id = new.month;
  if coalesce(v_st, '') <> 'approved' then
    raise exception 'Maosh berilmaydi: % oy vedomostini Direktor tasdiqlamagan', new.month using errcode = '23514';
  end if;
  -- egasi, 2026-12-24: tasdiqdan keyin oylikni kassir tarqatadi (naqd ham, karta ham); Direktor — favqulodda; HR va Moliya menejeri — yo'q
  if not v_moved and not (app.is_system() or app.is_cashier() or app.is_admin()) then
    raise exception 'Ruxsat yo''q: tasdiqlangan vedomost bo''yicha oylikni kassir tarqatadi' using errcode = '42501';
  end if;
  select * into l from public.payroll_lines where "runId" = new.month and "personId" = new."teacherId";
  if not found then
    raise exception 'Maosh berilmaydi: bu xodim % oy tasdiqlangan vedomostida yo''q (Direktor oyni qayta ochadi, vedomost yangilanadi)', new.month using errcode = '23514';
  end if;
  if l."needsDirector" and l."directorOkAt" is null then
    raise exception 'Maosh berilmaydi: HR / Moliya menejerining o''z maoshi — Direktor tasdig''i kerak' using errcode = '23514';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_salpay:' || coalesce(new."teacherId", '')));   -- (R8-1) xodim bo'yicha navbat (S)
  select coalesce(sum(coalesce(p.paid, 0)), 0) into v_paid from public.salary_payments p
   where p."teacherId" = new."teacherId" and p.month = new.month and p.id <> new.id;
  -- Tasdiqlangan summa, lekin hozirgi haqiqiy qarzdan ko'p emas (tasdiqdan keyin oldingi oy ortiqcha to'langan bo'lsa).
  v_adv := app.payroll_adv(new."teacherId", new.month);
  v_carry := app.salary_carry(new."teacherId", new.month);
  v_live := greatest(0, l.gross - v_adv - l.deduction + l."subBonus" - l.pit + v_carry);
  -- (R1a-2) jami qoldiq (shu yozuvsiz) va hozir tasdiqlanmagan oylarga o'z hisobidan ortiq berilgani (oldingi qarzni yopgan qism)
  v_tot := app.salary_carry_x(new."teacherId", '9999-12', new.id);
  select coalesce(sum(greatest(0, u.paid - u.own)), 0) into v_unap
    from (select p.month, sum(coalesce(p.paid, 0)) as paid,
                 coalesce((select x.gross - app.payroll_adv(new."teacherId", p.month) - x.deduction + x."subBonus" - x.pit
                             from public.payroll_lines x where x."runId" = p.month and x."personId" = new."teacherId"), 0) as own
            from public.salary_payments p
           where p."teacherId" = new."teacherId" and p.id <> new.id and coalesce(p.month, '') >= v_from and p.month <> new.month
             and not exists (select 1 from public.payroll_runs r where r.id = p.month and r.status = 'approved')
           group by p.month) u;
  -- (A2-F5) xabar uchun: keyingi oylar va hozir tasdiqlanmagan oy uchun berilgani
  select coalesce(sum(coalesce(p.paid, 0)), 0) into v_other from public.salary_payments p
   where p."teacherId" = new."teacherId" and p.id <> new.id and coalesce(p.month, '') >= v_from and p.month <> new.month
     and (p.month > new.month or not exists (select 1 from public.payroll_runs r where r.id = p.month and r.status = 'approved'));
  v_cap := least(least(l.payable, v_live) - v_paid, v_tot - v_unap);
  if coalesce(new.paid, 0) > 0 and new.paid > v_cap + 0.5 then
    raise exception 'Maosh berilmaydi: tasdiqlangan summadan oshadi (berish mumkin: % so''m)%', greatest(0, round(v_cap)),
      case when v_other > 0.5 and least(l.payable, v_live) - v_paid > v_cap + 0.5
           then ' — xodimga keyingi (yoki qayta ochilgan) oy uchun ' || round(v_other) || ' so''m berilgan: shu oy qarzi o''sha to''lovda hisoblangan'
           else '' end using errcode = '23514';
  end if;
  if not v_moved then
    new.gross := l.gross; new.deduction := l.deduction; new."subBonus" := l."subBonus"; new.advance := v_adv;
    new.net := greatest(0, l.gross - v_adv - l.deduction);
    new."carryIn" := v_carry;
    new."carryOut" := round(l.gross - v_adv - l.deduction + l."subBonus" - l.pit + v_carry - v_paid - coalesce(new.paid, 0));
  end if;
  return new;
end $$;
revoke all on function app.salary_payment_gate() from public, anon, authenticated;
drop trigger if exists trg_salary_payment_gate on public.salary_payments;
create trigger trg_salary_payment_gate before insert or update on public.salary_payments
  for each row execute function app.salary_payment_gate();

-- 5) Tasdiqlangan oy kiritmalari qulfi
create or replace function app.payroll_locked_month(p_from text, p_to text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select min(r.id) from public.payroll_runs r
   where r.status = 'approved' and r.id >= left(coalesce(p_from, ''), 7) and r.id <= left(coalesce(nullif(p_to, ''), p_from, ''), 7)
$$;
revoke all on function app.payroll_locked_month(text, text) from public, anon, authenticated;
create or replace function app.payroll_input_lock() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare j jsonb; a text; b text; m text;
begin
  if app.is_system() then return coalesce(new, old); end if;
  -- (audit 2026-12-15, A2-F10) «Yangi noyob ID berish» (rekey_payroll_id, iqror.rekey) avansni faqat yangi kalitga ko'chiradi — oy, sana va
  --   summa o'sha: tasdiqlangan oyda ham o'tadi (avval tasdiqlangan oy avansi bor xodimning ID'sini tuzatib bo'lmasdi).
  if tg_op = 'UPDATE' and tg_table_name = 'staff_advances' and coalesce(current_setting('iqror.rekey', true), '') = '1'
     and (to_jsonb(new) ->> 'amount', to_jsonb(new) ->> 'month', to_jsonb(new) ->> 'date')
         is not distinct from (to_jsonb(old) ->> 'amount', to_jsonb(old) ->> 'month', to_jsonb(old) ->> 'date') then
    return new;
  end if;
  foreach j in array array[case when tg_op <> 'INSERT' then to_jsonb(old) end, case when tg_op <> 'DELETE' then to_jsonb(new) end] loop
    if j is null then continue; end if;
    if tg_table_name = 'staff_leaves' then a := j->>'startDay'; b := coalesce(nullif(j->>'endDay', ''), j->>'startDay');
    elsif tg_table_name = 'staff_advances' then a := coalesce(nullif(j->>'month', ''), left(coalesce(j->>'date', ''), 7)); b := a;
    elsif tg_table_name = 'staff_substitutions' then a := coalesce(nullif(j->>'month', ''), left(coalesce(j->>'day', ''), 7)); b := a;
    else a := j->>'day'; b := a; end if;   -- staff_break_marks, school_holidays
    m := app.payroll_locked_month(a, b);
    if m is not null then
      -- Ta'til / kasallik tasdiqlangan oyda boshlanib, keyingi oyga o'tsa — faqat keyingi qismi yoziladi (avval butun yozuv sababsizdek
      --   rad etilib, yangi oy kunlari kiritilmay qolardi va yo'qlama bo'lib ushlanardi).
      raise exception 'Oylik vedomost tasdiqlangan (%): bu oy uchun ta''til, avans, o''rinbosarlik, bayram va chiqib-kelish belgilari o''zgarmaydi — Direktor oyni qayta ochadi%', m,
        case when tg_table_name = 'staff_leaves' and tg_op = 'INSERT' and left(b, 7) > m and app.payroll_locked_month(to_char((m || '-01')::date + interval '1 month', 'YYYY-MM'), b) is null
             then '. ' || to_char((m || '-01')::date + interval '1 month', 'YYYY-MM-DD') || ' dan keyingi kunlarni alohida yozuv qilib kiriting' else '' end
        using errcode = '42501';
    end if;
  end loop;
  return coalesce(new, old);
end $$;
revoke all on function app.payroll_input_lock() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['staff_leaves', 'staff_break_marks', 'staff_substitutions', 'school_holidays', 'staff_advances'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    execute format('drop trigger if exists trg_payroll_input_lock on public.%I', t);
    execute format('create trigger trg_payroll_input_lock before insert or update or delete on public.%I for each row execute function app.payroll_input_lock()', t);
  end loop;
end $$;

-- 5b) (audit 2026-12-15, A2-F8) O'z davomati kiritmalari: HR o'zi bog'langan xodim kartasiga (asosiy havola users."staffRefType" /
--   "staffRefId" yoki teskari havola staff / teachers."userUid" — payroll_submit «o'z qatori» qoidasi bilan bir xil) ta'til, chiqib-kelish
--   belgisi va o'rinbosarlik (o'rinbosar ham, kelmagan ham) yoza, o'zgartira va o'chira olmaydi — buni Direktor kiritadi (server — mustasno).
--   Avval HR o'z yo'qlamasini «Sababli» qilib, o'ziga haqli ta'til va o'rinbosarlik darslari yozardi; Direktor HR'ning o'z maosh qatorini
--   tasdiqlaganda faqat yakuniy summalarni ko'rardi. Yozish huquqi yo'q rollarni RLS rad etadi (bu yerda faqat HR tekshiriladi).
create or replace function app.payroll_own_card(p_type text, p_ref text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select app.uid() is not null and coalesce(p_ref, '') <> '' and (
    exists (select 1 from public.users u where u.id = app.uid() and u."staffRefType" = p_type and u."staffRefId" = p_ref)
    or (p_type = 'teacher' and exists (select 1 from public.teachers t where t.id = p_ref and t."userUid" = app.uid()))
    or (p_type = 'staff' and exists (select 1 from public.staff s where s.id = p_ref and s."userUid" = app.uid())))
$$;
revoke all on function app.payroll_own_card(text, text) from public, anon, authenticated;
create or replace function app.payroll_self_input_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare j jsonb; v_hit boolean := false;
begin
  if app.is_system() or app.is_admin() or not app.is_hr() then return coalesce(new, old); end if;
  foreach j in array array[case when tg_op <> 'INSERT' then to_jsonb(old) end, case when tg_op <> 'DELETE' then to_jsonb(new) end] loop
    if j is null then continue; end if;
    if tg_table_name = 'staff_substitutions' then
      v_hit := v_hit or app.payroll_own_card(j->>'subRefType', j->>'subRefId') or app.payroll_own_card(j->>'absentRefType', j->>'absentRefId');
    else
      v_hit := v_hit or app.payroll_own_card(j->>'refType', j->>'refId');
    end if;
  end loop;
  if v_hit then
    raise exception 'O''z davomatingiz bo''yicha yozuvni (ta''til, chiqib-kelish belgisi, o''rinbosarlik) o''zingiz kirita, o''zgartira yoki o''chira olmaysiz — uni Direktor kiritadi'
      using errcode = '42501';
  end if;
  return coalesce(new, old);
end $$;
revoke all on function app.payroll_self_input_guard() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['staff_leaves', 'staff_break_marks', 'staff_substitutions'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    execute format('drop trigger if exists trg_payroll_self_input on public.%I', t);
    execute format('create trigger trg_payroll_self_input before insert or update or delete on public.%I for each row execute function app.payroll_self_input_guard()', t);
  end loop;
end $$;

-- 6) O'zgarishlar tarixi
select app.chlog_attach('payroll_runs',  'status,hrBy,hrNote,preparedBy,prepNote,finBy,finNote,approvedBy,decisionNote,returnNote,reopenReason,totals,version');
select app.chlog_attach('payroll_lines', 'runId,personId,gross,deduction,subBonus,advance,carryIn,payable,needsDirector,directorOkBy,directorNote,pit,cardDue');
select app.chlog_attach('config',        '!refundPin,sickRate,sickApprovalFrom,bonusApprovalFrom,discountApprovalFrom,invoiceCreators,referralAmount,payrollApprovalFrom,entryDeadlineDay,lessonRate,latePenalty,earlyPenalty,allowedBreakMin,breakPenaltyPerHour,clickServiceId,clickMerchantId,uzumUrlTemplate,flatAmount,perYear,monthsPerYear,tenureYears,yearsCap,degree,category,languages,russian,langLevel');

-- 7) Xodim kartasining login havolasi (staff / teachers."userUid" — teskari havola, staff-user-link.sql) himoyasi.
--    «O'z qatori Direktor tasdig'ida» qoidasi (payroll_submit, reports-roles.sql: app.payroll_line_extra_hr) va kassa moduli
--    (app.kassa_user_cards) shu havolaga ishonadi, staff_upd / teachers_upd esa HR'ga butun qatorni yozishga ruxsat beradi: HR o'z
--    kartasidagi havolani uzib (yoki boshqa kartaga ko'chirib) o'z maosh qatorini Direktor tasdig'isiz qoldira olardi. Asosiy havolani
--    (users."staffRefType" / "staffRefId") users_upd qotiradi; teskari havolani endi ham faqat Direktor («Foydalanuvchilar» → bog'lash)
--    yoki server (ro'yxatdan o'tish — service_role, migratsiya, psql) o'zgartiradi, boshqa foydalanuvchida — 42501. Havola o'zgarmagan
--    yozuv o'tadi (boshqa maydonlarni tahrirlash, shu qiymat bilan to'liq qator upsert'i); null va '' — bir xil (bog'lanmagan):
--    Direktor / serverdan boshqa yozuvchining null ↔ '' almashtirishi saqlangan qiymatga qaytariladi (tarixda «— → —» qatori chiqmaydi).
--    O'zi bog'langan kartani (asosiy yoki teskari havola) HR o'chira olmaydi (staff_del HR'ga ochiq; teachers_del — faqat Direktor):
--    o'chirib, bog'lanmagan yangi karta ochsa ham o'z qatori tasdiqsiz qolardi (bunday kartani Direktor o'chiradi).
--    O'zgarishlar tarixida — change-log.sql («userUid» ustuni).
--    (audit 2026-12-17, R3-5) Maosh qoldig'i bor (tasdiqlangan, lekin berilmagan yoki ortiqcha berilgan — app.salary_carry, barcha oylar)
--    xodim kartasini ham HR o'chira olmaydi: karta o'chgach maosh kaliti egasiz qoladi — tasdiqlangan qatorni hech kim to'lay olmaydi
--    (guard_payroll_key, id-guards.sql), qarz esa 6710 / davr suratida abadiy qolardi (avval o'chirish ogohlantirishi faqat maosh / avans
--    yozuvlarini sanardi — yangi kelib, shu oy ketgan xodimda ogohlantirish ham chiqmasdi). Direktor — sahifa ogohlantirishi bilan o'chira oladi.
create or replace function app.guard_card_user_link() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_cur text; v_hit boolean; v_key text; v_bal numeric;
begin
  if app.is_system() or app.is_admin() then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then
    if (coalesce(old."userUid", '') <> '' and old."userUid" = app.uid())
       or exists (select 1 from public.users u
                   where u.id = app.uid() and u."staffRefId" = old.id
                     and u."staffRefType" = case tg_table_name when 'teachers' then 'teacher' else 'staff' end) then
      raise exception 'O''zingiz bog''langan xodim kartasini o''chira olmaysiz — uni Direktor o''chiradi' using errcode = '42501';
    end if;
    v_key := coalesce(nullif(to_jsonb(old) ->> case tg_table_name when 'teachers' then 'teacherId' else 'staffId' end, ''), old.id);   -- maosh kaliti (guard_payroll_key kabi)
    v_bal := coalesce(app.salary_carry(v_key, '9999-12'), 0);
    if abs(v_bal) > 0.5 then
      raise exception 'Bu xodimning maosh qoldig''i bor (%: % so''m) — karta o''chirilsa uni berib / ushlab bo''lmaydi (maosh kaliti «%» egasiz qoladi). Avval maoshni bering yoki kartani «Holat → Ishdan chiqqan» qiling; zarur bo''lsa Direktor o''chiradi',
        case when v_bal > 0 then 'tasdiqlangan, lekin berilmagan' else 'ortiqcha berilgan' end, trim_scale(abs(v_bal)), v_key using errcode = '42501';
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE' then
    -- Havola o'zgarmagan — o'tadi; null ↔ '' almashtirishda saqlangan qiymat qoladi (no-op tarix qatori bo'lmasin).
    if coalesce(new."userUid", '') = coalesce(old."userUid", '') then new."userUid" := old."userUid"; return new; end if;
  else
    -- INSERT: yozish huquqi yo'q rolni RLS (staff_ins / teachers_ins) rad etadi (trigger RLS'dan OLDIN ishlaydi — javob farqi
    --   yozuv borligini oshkor qilmasin). Bo'sh havola — o'tadi; upsert (INSERT ... ON CONFLICT DO UPDATE) bog'lanmagan mavjud
    --   qatorga mos kelsa — saqlangan qiymat (null yoki '') bilan. Mavjud qatorga o'sha qiymatni yozsa — o'tadi (UPDATE bosqichini
    --   shu trigger yana tekshiradi).
    if not app.is_hr() then return new; end if;
    execute format('select "userUid", true from public.%I where id = $1', tg_table_name) into v_cur, v_hit using new.id;
    if coalesce(new."userUid", '') = '' then
      if v_hit and coalesce(v_cur, '') = '' then new."userUid" := v_cur; end if;
      return new;
    end if;
    if coalesce(v_cur, '') = new."userUid" then return new; end if;
  end if;
  raise exception 'Xodim kartasining login hisobiga bog''lanishini faqat Direktor o''zgartiradi («Foydalanuvchilar» bo''limi)'
    using errcode = '42501';
end $$;
revoke all on function app.guard_card_user_link() from public, anon, authenticated;
drop trigger if exists trg_teacher_user_link on public.teachers;
create trigger trg_teacher_user_link before insert or update or delete on public.teachers
  for each row execute function app.guard_card_user_link();
drop trigger if exists trg_staff_user_link on public.staff;
create trigger trg_staff_user_link before insert or update or delete on public.staff
  for each row execute function app.guard_card_user_link();

-- 7b) (audit 2026-12-17, R3-4 / R1a-3) HR o'z kartasining (asosiy havola users."staffRefType" / "staffRefId" yoki teskari havola
--     staff / teachers."userUid" — app.payroll_own_card, 5b bilan bir xil) maosh va davomat maydonlarini o'zgartira olmaydi: oylik (o'qituvchida
--     — maosh tarkibi: asosiy oylik, daraja, toifa, tillar, boshqa sertifikatlar, staj), holat va sanalar (to'xtatish / ishga kirish), ish
--     vaqti / kunlari, «Erkin ish soati» (kech kelish / erta ketish / yo'qlama avtomatik kesilmaydi), Kamera ID (hamkasbining skanlari o'ziniki
--     bo'lib ketardi). A2-F8 tuzatishi faqat ta'til / chiqib-kelish belgisi / o'rinbosarlikni yopgan edi — HR kartasidagi shu maydonlar orqali
--     o'z ushlanmasini yo'qotib, oyligini oshirardi (Direktor o'z qatorini tasdiqlaganda faqat yakuniy summani ko'rardi). Boshqa maydonlar
--     (telefon, lavozim va h.k.) — avvalgidek; qiymat o'zgarmagan to'liq qator yozuvi (upsert) — o'tadi (bo'sh / null / [] — bir xil, matn chetidagi
--     bo'shliqsiz, maosh — ichidagi bo'shliqsiz ham). HR'ning o'zi bog'langan YANGI karta ochishi ham — rad (kartani Direktor ochadi).
--     Direktor va server — cheklanmaydi; yozish huquqi yo'q rollarni RLS rad etadi.
create or replace function app.payroll_card_norm(p jsonb, p_key text) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select case when p is null or jsonb_typeof(p) = 'null' or p in ('""'::jsonb, '[]'::jsonb, '{}'::jsonb) then null
              when jsonb_typeof(p) = 'string' then
                nullif(to_jsonb(case when p_key in ('salary', 'baseSalary') then regexp_replace(p #>> '{}', '\s', '', 'g') else btrim(p #>> '{}') end), '""'::jsonb)
              else p end
$$;
revoke all on function app.payroll_card_norm(jsonb, text) from public, anon, authenticated;
create or replace function app.payroll_card_self_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_type text := case tg_table_name when 'teachers' then 'teacher' else 'staff' end; v_o jsonb; v_n jsonb; k text; v_bad text[] := '{}';
        v_hit boolean := false;
begin
  if app.is_system() or app.is_admin() or not app.is_hr() then return new; end if;
  if tg_op = 'INSERT' then
    -- upsert mavjud qatorga — UPDATE bosqichini shu trigger tekshiradi; yangi karta HR'ning o'zi bo'lsa (asosiy havola shu id'ga) — rad
    execute format('select true from public.%I where id = $1', tg_table_name) into v_hit using new.id;
    if coalesce(v_hit, false) then return new; end if;
    if app.payroll_own_card(v_type, new.id) then
      raise exception 'O''zingizga bog''langan xodim kartasini o''zingiz ocha olmaysiz — uni Direktor ochadi (maosh va davomat maydonlari bilan)'
        using errcode = '42501';
    end if;
    return new;
  end if;
  if not (app.payroll_own_card(v_type, old.id) or app.payroll_own_card(v_type, new.id)) then return new; end if;
  v_o := to_jsonb(old); v_n := to_jsonb(new);
  foreach k in array case when tg_table_name = 'teachers'
                          then array['baseSalary', 'cardPay', 'degree', 'category', 'languages', 'otherCerts', 'years',
                                     'payStatus', 'activeFrom', 'stopFrom', 'pauses', 'workStart', 'workEnd', 'workDays', 'flexibleHours', 'cameraId']
                          else array['salary', 'cardPay', 'payStatus', 'activeFrom', 'stopFrom', 'pauses', 'workStart', 'workEnd', 'workDays', 'flexibleHours', 'cameraId'] end loop
    if app.payroll_card_norm(v_o -> k, k) is distinct from app.payroll_card_norm(v_n -> k, k) then v_bad := v_bad || k; end if;
  end loop;
  if cardinality(v_bad) > 0 then
    raise exception 'O''z kartangizdagi maosh / davomat maydonlarini (%) o''zingiz o''zgartira olmaysiz — ularni Direktor o''zgartiradi', array_to_string(v_bad, ', ')
      using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function app.payroll_card_self_guard() from public, anon, authenticated;
drop trigger if exists trg_teacher_self_card on public.teachers;
create trigger trg_teacher_self_card before insert or update on public.teachers
  for each row execute function app.payroll_card_self_guard();
drop trigger if exists trg_staff_self_card on public.staff;
create trigger trg_staff_self_card before insert or update on public.staff
  for each row execute function app.payroll_card_self_guard();
-- Kamera ID — yuz terminalidagi shaxs ID'si: ikki kartada bir xil bo'lsa ikkalasi ham shu skanlarni oladi (oylik hisobot, ushlanma). Bazada
--   endi takroriy YANGI qiymat yozilmaydi (o'qituvchi + xodim, chetidagi bo'shliqsiz — skan bilan moslash qoidasi); mavjud eski takror
--   (agar bo'lsa) tegilmaydi — o'sha kartani boshqa maydonlari bilan saqlash o'tadi (qiymat o'zgarmagan), uni tuzatish — yangi qiymat bilan.
--   Parallel yozuvlar Kamera ID bo'yicha navbatga turadi. Server (import, migratsiya) — cheklanmaydi.
create or replace function app.payroll_card_camera_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_cam text := btrim(coalesce(new."cameraId", '')); v_hit boolean := false; v_who text;
begin
  if v_cam = '' or app.is_system() then return new; end if;
  if tg_op = 'UPDATE' and btrim(coalesce(old."cameraId", '')) = v_cam then return new; end if;
  if tg_op = 'INSERT' then   -- upsert mavjud qatorga o'sha qiymat bilan — o'zgarish emas
    execute format('select true from public.%I where id = $1 and btrim(coalesce("cameraId", '''')) = $2', tg_table_name) into v_hit using new.id, v_cam;
    if coalesce(v_hit, false) then return new; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_cam:' || v_cam));
  select x.who into v_who from (
    select 'o''qituvchi «' || coalesce(nullif(btrim(t.name), ''), t.id) || '»' as who from public.teachers t
     where btrim(coalesce(t."cameraId", '')) = v_cam and not (tg_table_name = 'teachers' and t.id = new.id)
    union all
    select 'xodim «' || coalesce(nullif(btrim(s.name), ''), s.id) || '»' from public.staff s
     where btrim(coalesce(s."cameraId", '')) = v_cam and not (tg_table_name = 'staff' and s.id = new.id)) x
   limit 1;
  if v_who is not null then
    raise exception 'Kamera ID «%» boshqa kartada bor (%) — bitta Kamera ID ikki kishiga berilmaydi (skanlari aralashib, maosh / ushlanma noto''g''ri chiqadi)', v_cam, v_who
      using errcode = '23505';
  end if;
  return new;
end $$;
revoke all on function app.payroll_card_camera_guard() from public, anon, authenticated;
drop trigger if exists trg_teacher_camera_uq on public.teachers;
create trigger trg_teacher_camera_uq before insert or update of "cameraId" on public.teachers
  for each row execute function app.payroll_card_camera_guard();
drop trigger if exists trg_staff_camera_uq on public.staff;
create trigger trg_staff_camera_uq before insert or update of "cameraId" on public.staff
  for each row execute function app.payroll_card_camera_guard();

notify pgrst, 'reload schema';
