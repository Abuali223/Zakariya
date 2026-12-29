\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: staff-attendance.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- XODIMLAR DAVOMATI (keldi-ketdi + tanaffus) — Hikvision FaceID terminalidan.
--   Kamera (yuz terminali) internet orqali TO'G'RIDAN-TO'G'RI serverga hodisa yuboradi
--   (HTTP Listening) -> payments serveri /hik/<secret> endpointi -> shu jadvalga yozadi.
--   Har skan bitta qator: status = keldi/ketdi/tanaffus-chiqdi/tanaffus-qaytdi.
--   Admin «Xodimlar davomati» bo'limi personId<->cameraId bo'yicha xodimга bog'lab,
--   kelgan/ketgan/tanaffus/ish davomiyligini hisoblaydi.
-- Idempotent. run-all.sql + deploy.sh'да.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
-- =====================================================================

-- Kamera ID (Hikvision person/employee ID) — xodim/o'qituvchiга bog'lash kaliti.
alter table public.staff    add column if not exists "cameraId" text;
alter table public.teachers add column if not exists "cameraId" text;

create table if not exists public.staff_checkins (
  id          text primary key,          -- dedup kaliti (qurilma serial / hash) — takror yozilmaydi
  "personId"  text,                       -- Hikvision employeeNoString (xom ID)
  "staffId"   text,                        -- bizning xodim id (ko'rinishda resolve qilinadi; ixtiyoriy)
  name        text,                        -- ism (hodisadan)
  status      text,                        -- 'in' | 'out' | 'break_out' | 'break_in' | 'unknown'
  ts          timestamptz,                 -- hodisa vaqti
  day         text,                        -- 'YYYY-MM-DD' (filtr uchun)
  raw         jsonb,                        -- asl hodisa (format moslash/diagnostika uchun)
  "createdAt" timestamptz default now()
);
create index if not exists staff_checkins_day_idx    on public.staff_checkins(day);
create index if not exists staff_checkins_person_idx on public.staff_checkins("personId");

alter table public.staff_checkins enable row level security;
grant select on public.staff_checkins to authenticated;
grant all    on public.staff_checkins to service_role;

-- O'qish: direktor/HR (xodimlar davomati — payroll/HR ishi). Yozish: FAQAT server (service_role —
--   kamera ko'prigi); authenticated'ga insert/update/delete policy yo'q -> klient yoza olmaydi.
drop policy if exists sc_chk_sel on public.staff_checkins;
create policy sc_chk_sel on public.staff_checkins for select using (app.is_admin() or app.is_hr() or app.is_finance() or app.is_cashier());

-- ---------- Vaqti shubhali skanlar (kutish ro'yxati) ----------
--   Terminal hodisasining vaqti server soatidan ancha farq qilsa (bir necha kundan eski yoki kelajakdagi sana — payments/index.cjs), u
--   davomatga darhol yozilmaydi: shu ro'yxatga tushadi, Direktor ko'rib «qabul» yoki «rad» qiladi. Sabab — bitta skan butun kunni «keldi»
--   qiladi va maoshga ta'sir qiladi. Terminal uzoq vaqt internetsiz turgan bo'lsa ham skanlar yo'qolmaydi.
create table if not exists public.staff_checkins_hold (
  id          text primary key,           -- staff_checkins dagi bilan bir xil kalit
  "personId"  text not null,
  name        text,
  status      text,
  ts          timestamptz not null,
  day         text not null,
  raw         jsonb,
  reason      text not null default '',   -- 'old' | 'future'
  "createdAt" timestamptz not null default now(),
  decision    text check (decision in ('accepted', 'rejected')),
  "decidedAt" timestamptz,
  "decidedBy" text
);
create index if not exists staff_checkins_hold_open_idx on public.staff_checkins_hold ("createdAt" desc) where decision is null;
alter table public.staff_checkins_hold enable row level security;
revoke all on public.staff_checkins_hold from public, anon, authenticated;
grant select on public.staff_checkins_hold to authenticated;
grant all on public.staff_checkins_hold to service_role;
drop policy if exists sc_hold_sel on public.staff_checkins_hold;
create policy sc_hold_sel on public.staff_checkins_hold for select using (app.is_admin() or app.is_hr());

create or replace function public.checkin_hold_decide(p_ids text[], p_accept boolean) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_n int;
begin
  if not app.is_admin() then raise exception 'Shubhali skanlarni faqat Direktor ko''rib chiqadi' using errcode = '42501'; end if;
  if p_accept is null or coalesce(cardinality(p_ids), 0) not between 1 and 1000 then raise exception 'Ro''yxat noto''g''ri' using errcode = '22023'; end if;
  if p_accept then
    insert into public.staff_checkins (id, "personId", name, status, ts, day, raw, "createdAt")
      select h.id, h."personId", h.name, h.status, h.ts, h.day, coalesce(h.raw, '{}'::jsonb) || jsonb_build_object('qabul', app.uid()), h."createdAt"
        from public.staff_checkins_hold h where h.id = any(p_ids) and h.decision is null
      on conflict (id) do nothing;
  end if;
  update public.staff_checkins_hold set decision = case when p_accept then 'accepted' else 'rejected' end, "decidedAt" = now(), "decidedBy" = app.uid()
   where id = any(p_ids) and decision is null;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'n', v_n);
end $$;
revoke all on function public.checkin_hold_decide(text[], boolean) from public, anon;
grant execute on function public.checkin_hold_decide(text[], boolean) to authenticated;

notify pgrst, 'reload schema';
