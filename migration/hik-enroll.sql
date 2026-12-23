\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: hik-enroll.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- hik-enroll.sql — Face ID (Hikvision yuz terminali) qurilmasiga xodimni ADMIN PANELDAN qo'shish / o'chirish navbati.
--   Admin panel («Xodimlar» / «O'qituvchilar» → «Tahrirlash» → «📷 Face ID qurilmasi») auth-server'ga (auth/hik-admin.cjs) murojaat qiladi;
--   server vazifani shu jadvalga yozadi va o'zi bajaradi (to'g'ridan-to'g'ri rejim) yoki maktabdagi agent (hik-agent/agent.cjs) olib bajaradi.
--   * Jadvalni FAQAT server (service_role) o'qiydi / yozadi: anon / authenticated (Direktor ham) — hech qanday huquq yo'q
--     (RLS yoqilgan, policy yo'q, grant olingan). Sabab: «photo» ustunida yuz rasmi (biometrik) vazifa bajarilguncha turadi —
--     natija yozilishi bilan server uni o'chiradi (null).
--   * hik_next_employee_no() — yangi xodimga beriladigan bo'sh Kamera ID raqami (o'quvchi / o'qituvchi / xodim kartalari, kamera skanlari
--     va oldingi vazifalardagi eng katta raqam + 1; 9 xonadan uzun raqamlar hisobga olinmaydi). Faqat service_role chaqiradi.
-- Idempotent — QAYTA ishga tushirishga xavfsiz. (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida.)
-- =====================================================================
create table if not exists public.hik_enroll_jobs (
  id            text primary key,
  op            text not null,                 -- 'upsert' (qo'shish / yangilash + yuz) | 'delete'
  "refType"     text not null,                 -- 'staff' | 'teacher'
  "refId"       text not null,                 -- staff.id / teachers.id
  "employeeNo"  text not null,                 -- qurilmadagi shaxs ID (= kartadagi «Kamera ID»)
  name          text,
  photo         text,                          -- MAXFIY: yuz rasmi (base64 JPEG) — faqat bajarilguncha
  fresh         boolean not null default false,-- Kamera ID sayt tomonidan yangi berilgan (qurilmadagi boshqa odam ustiga yozilmaydi)
  status        text not null default 'pending', -- pending | running | done | failed
  attempts      integer not null default 0,
  error         text,
  "errorCode"   text,
  "deviceName"  text,                          -- «taken» bo'lsa: qurilmada shu ID'dagi odam ismi
  "createdBy"   text,                          -- users.id (Direktor / HR)
  "createdAt"   timestamptz not null default now(),
  "updatedAt"   timestamptz not null default now(),
  "claimedAt"   timestamptz,
  "doneAt"      timestamptz
);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'hik_enroll_jobs_op_chk') then
    alter table public.hik_enroll_jobs add constraint hik_enroll_jobs_op_chk check (op in ('upsert', 'delete'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'hik_enroll_jobs_status_chk') then
    alter table public.hik_enroll_jobs add constraint hik_enroll_jobs_status_chk check (status in ('pending', 'running', 'done', 'failed'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'hik_enroll_jobs_ref_chk') then
    alter table public.hik_enroll_jobs add constraint hik_enroll_jobs_ref_chk check ("refType" in ('staff', 'teacher'));
  end if;
  -- yakunlangan vazifada yuz rasmi qolmasin (server unutsa ham)
  if not exists (select 1 from pg_constraint where conname = 'hik_enroll_jobs_photo_chk') then
    alter table public.hik_enroll_jobs add constraint hik_enroll_jobs_photo_chk check (photo is null or status in ('pending', 'running'));
  end if;
end $$;
create index if not exists hik_enroll_jobs_ref_idx on public.hik_enroll_jobs ("refId", "createdAt" desc);
create index if not exists hik_enroll_jobs_open_idx on public.hik_enroll_jobs ("createdAt") where status in ('pending', 'running');
alter table public.hik_enroll_jobs enable row level security;
revoke all on public.hik_enroll_jobs from public, anon, authenticated;
grant all on public.hik_enroll_jobs to service_role;

create or replace function public.hik_next_employee_no() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select greatest(
    coalesce((select max(btrim("cameraId")::bigint) from public.students where btrim(coalesce("cameraId", '')) ~ '^[0-9]{1,9}$'), 0),
    coalesce((select max(btrim("cameraId")::bigint) from public.teachers where btrim(coalesce("cameraId", '')) ~ '^[0-9]{1,9}$'), 0),
    coalesce((select max(btrim("cameraId")::bigint) from public.staff    where btrim(coalesce("cameraId", '')) ~ '^[0-9]{1,9}$'), 0),
    coalesce((select max(btrim("personId")::bigint) from public.staff_checkins where btrim(coalesce("personId", '')) ~ '^[0-9]{1,9}$'), 0),
    coalesce((select max("employeeNo"::bigint) from public.hik_enroll_jobs where "employeeNo" ~ '^[0-9]{1,9}$'), 0)
  ) + 1
$$;
revoke all on function public.hik_next_employee_no() from public, anon, authenticated;
grant execute on function public.hik_next_employee_no() to service_role;

notify pgrst, 'reload schema';
