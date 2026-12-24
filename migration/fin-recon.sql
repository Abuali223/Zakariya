\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-recon.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-recon.sql — MOLIYA ISH REJASI, 3-BOSQICH (F3.6): RP-11 «KANALLAR BO'YICHA PUL» VA CLICK / UZUM KABINETI BILAN KUNLIK SOLISHTIRISH.
--   Reja: «RP-11; Click/Uzum kabinet bilan kunlik solishtirish»; qabul mezoni: «Farqlar kunlik». 20-qaror (32-band): Moliya menejeri
--   Click / Uzum kabinetlari bilan solishtiradi; AC1.19 «Click/Uzum kabinet = kanal bloki, tushuntirilmagan farq yo'q».
--   Manba: kabinetdan yuklab olingan tranzaksiyalar reyestri (CSV / XLSX) — fayl brauzerda o'qiladi, serverga tranzaksiya ID, kun,
--   summa va holat (muvaffaqiyatli / bekor qilingan) boradi; to'lovchi ismi, telefoni va karta raqami YUBORILMAYDI va saqlanmaydi.
--   Kabinet API kalitlari kerak emas (ular faqat serverdagi config.json da — bu modul ularga tegmaydi).
--   Jadvallar:
--     public.fin_rc_imports — yuklangan kabinet fayllari: kanal (click / uzum), fayl nomi va xeshi (bir fayl qayta yuklanmaydi), davr,
--       qatorlar soni (yangi / o'zgarishsiz / o'zgargan), kim / qachon.
--     public.fin_rc_rows — kabinet tranzaksiyalari: kanal + tranzaksiya ID (takrorsiz), kun (kabinetdagi yakunlangan kun), summa, holat
--       (ok — muvaffaqiyatli, cancel — bekor qilingan / qaytarilgan). Keyingi fayl o'sha tranzaksiyani boshqacha ko'rsatsa (masalan,
--       keyin bekor qilingan) — qator yangilanadi.
--     public.fin_rc_days — kanal kunining izohi (farq tushuntirildi): id = kanal:kun, izoh, kim / qachon.
--   Solishtirish (app.fin_rc_items) — saqlanmaydi, har safar hisoblanadi: tizim to'lovi (public.payments: kanal provayderi, tushum —
--     app.pay_was_receipt, kun — app.pay_rday, provayder qaytargani — "reversedAt") kabinet qatori bilan tranzaksiya ID bo'yicha (Click —
--     click_trans_id yoki id «click_…», Uzum — transId yoki id «uzum_…»); ID'siz (qo'lda kiritilgan Click / Uzum) to'lov — o'sha kun va
--     o'sha summadagi juftsiz kabinet qatori bilan. Farq turlari: missing_sys (kabinetda bor, tizimda yo'q), missing_cab (tizimda bor,
--     kabinetda yo'q), amount (summa boshqa), day (kun boshqa), status (biri bekor qilingan, ikkinchisi — yo'q); manual — qo'lda
--     kiritilgan to'lov kabinet qatoriga summa va kun bo'yicha mos keldi (ma'lumot uchun, farq emas).
--   Qayta audit 2026-12-17 (R4-4): biriktirilmagan to'lov keyin egasiga qaytarib berilgan ('refunded') — kanal (kabinet) tomonidan tushum
--     bo'lib QOLADI (pul kanalga tushgan, qaytarish — alohida bank / naqd chiqimi): tizim tomoni app.fin_ch_moves (5710 kanal oyi, RP-08,
--     bosh kitob — GL-2) bilan bir xil. Oldin app.fin_receipts / app.pay_was_receipt bo'yicha olinardi — qaytarilgan to'lov tizimdan
--     tushib qolib, kabinet kuni tushuntirilmagan farq («missing_sys») ko'rsatar, RP-11 kunlik jami 5710 oyidan farq qilardi. Kassa
--     hisobotlari (app.fin_receipts, admin.html cashByMethod) o'zgarmaydi: ularda qaytarish hujjati o'zi chiqim.
--   Kun (app.fin_rc_days): tizim — app.fin_ch_moves tushumlari (app.fin_receipts + qaytarib berilgan biriktirilmagan; qaytarilgani — qaytarilgan kuni manfiy),
--     kabinet — muvaffaqiyatli qatorlar kabinet kunida (tizimda qaytarilgan va kabinetda bekor qilingan juftlik — tizim kabi: tushgan kuni
--     +, qaytarilgan kuni −), farq = tizim − kabinet. Holat: nodata (shu kun hech bir yuklangan fayl davriga kirmaydi), ok, diff
--     (tushuntirilmagan farq), explained (farq bor, izoh yozilgan).
--   RPC: fin_rc_import(p) (p.dryRun — oldindan ko'rish, hech narsa yozilmaydi), fin_rc_state(kanal, davr), fin_rc_day(kanal, kun),
--        fin_rc_note(p), fin_rp11(oy). Kim: Direktor, Moliya menejeri, buxgalter.
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2) (kassa moduli bilan birga).
-- =====================================================================

-- ---------- Jadvallar ----------
create table if not exists public.fin_rc_imports (
  id               text primary key,
  channel          text not null check (channel in ('click', 'uzum')),
  "fileName"       text not null default '' check (length("fileName") <= 255),
  "fileHash"       text not null check ("fileHash" ~ '^[0-9a-f]{64}$'),
  "periodFrom"     date not null check ("periodFrom" >= date '2025-01-01'),
  "periodTo"       date not null,
  "rowsTotal"      int not null check ("rowsTotal" > 0),
  "rowsNew"        int not null check ("rowsNew" >= 0),
  "rowsSame"       int not null check ("rowsSame" >= 0),
  "rowsChanged"    int not null check ("rowsChanged" >= 0),
  "okSum"          numeric not null default 0,
  "createdBy"      text,
  "createdByName"  text not null default '',
  "createdAt"      timestamptz not null default now(),
  constraint fin_rc_imports_period check ("periodTo" >= "periodFrom" and "periodTo" - "periodFrom" <= 92),
  constraint fin_rc_imports_counts check ("rowsNew" + "rowsSame" + "rowsChanged" = "rowsTotal"),
  constraint fin_rc_imports_hash_uq unique (channel, "fileHash")
);
create index if not exists fin_rc_imports_ch_idx on public.fin_rc_imports (channel, "periodFrom", "periodTo");

create table if not exists public.fin_rc_rows (
  id            text primary key,
  channel       text not null check (channel in ('click', 'uzum')),
  "transId"     text not null check ("transId" ~ '^[0-9A-Za-z_.:-]{1,64}$'),
  day           date not null check (day >= date '2025-01-01'),
  amount        numeric not null check (amount > 0 and amount < 1e12 and amount = round(amount, 2)),
  state         text not null check (state in ('ok', 'cancel')),
  "importId"    text not null references public.fin_rc_imports (id),
  "createdAt"   timestamptz not null default now(),
  "updatedAt"   timestamptz,
  constraint fin_rc_rows_trans_uq unique (channel, "transId")
);
create index if not exists fin_rc_rows_day_idx on public.fin_rc_rows (channel, day);

create table if not exists public.fin_rc_days (
  id             text primary key check (id ~ '^(click|uzum):[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
  channel        text not null check (channel in ('click', 'uzum')),
  day            date not null,
  note           text not null check (length(btrim(note)) between 5 and 500),
  "updatedBy"    text,
  "updatedByName" text not null default '',
  "updatedAt"    timestamptz not null default now(),
  constraint fin_rc_days_id_chk check (id = channel || ':' || to_char(day, 'YYYY-MM-DD'))
);

-- ---------- RLS: faqat o'qish (Direktor, Moliya menejeri, buxgalter); yozish — faqat RPC ----------
do $$ declare t text; begin
  foreach t in array array['fin_rc_imports', 'fin_rc_rows', 'fin_rc_days'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t || '_sel', t);
    execute format('create policy %I on public.%I for select using (app.is_admin() or app.fin_list2())', t || '_sel', t);
  end loop;
end $$;

select app.chlog_attach('fin_rc_days', 'note');

-- ---------- Ichki: solishtirish ----------
-- Tranzaksiyalar (bitta qator — bitta tizim to'lovi va / yoki bitta kabinet qatori), davr [p_from, p_to] ga tegishli («kun» — farq
--   ko'rinadigan kun). Davr chetida kun siljigan juftlik ham topilsin deb ikkala tomon ±3 kun kengroq o'qiladi. p_wide — kabinet kuni
--   yoki qaytarilgan kuni davrga tushgan qatorlar ham (kunlik jami uchun).
create or replace function app.fin_rc_items(p_ch text, p_from date, p_to date, p_wide boolean default false)
returns table(day date, issue text, "transId" text, "payId" text, "sysDay" date, "sysAmount" numeric, "revDay" date, "manual" boolean,
              "cabDay" date, "cabAmount" numeric, "cabState" text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with ch as (select c.providers from public.fin_channels c where c.id = p_ch and p_ch in ('click', 'uzum')),
  cab0 as (
    select r."transId", r.day, r.amount, r.state from public.fin_rc_rows r
     where r.channel = p_ch and r.day between p_from - 3 and p_to + 3),
  sys as (
    select p.id as pay_id,
           nullif(coalesce(nullif(case when p_ch = 'click' then p.click_trans_id else p."transId" end, ''),
                           case when p.id like p_ch || '\_%' then substr(p.id, length(p_ch) + 2) end), '') as key,
           app.pay_rday(p."createdAt", p."receivedAt", p.raw) as day, p.amount,
           case when coalesce(p.status, '') = 'reversed' and p."reversedAt" is not null
                then (p."reversedAt" at time zone 'Asia/Tashkent')::date end as rev_day
      from public.payments p, ch
     where p.provider = any (ch.providers)
       and coalesce(p.raw ->> 'backfill', '') <> 'true'   -- eski sanali tushum (old-pay.sql) qo'lda kiritilgan: kabinet raqami yo'q
       and (app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt")
            -- audit 2026-12-17 (R4-4): qaytarib berilgan biriktirilmagan to'lov — kanal tushumi (app.fin_ch_moves bilan bir xil)
            or (coalesce(p.status, '') = 'refunded' and app.counts_as_receipt(p.id, 'applied', p.provider, p.amount)))
       and ((coalesce(p."receivedAt", p."createdAt") >= ((p_from - 3)::timestamp at time zone 'Asia/Tashkent')
             and coalesce(p."receivedAt", p."createdAt") < ((p_to + 36)::timestamp at time zone 'Asia/Tashkent')
             and app.pay_rday(p."createdAt", p."receivedAt", p.raw) between p_from - 3 and p_to + 3)
         or (coalesce(p.status, '') = 'reversed' and p."reversedAt" >= (p_from::timestamp at time zone 'Asia/Tashkent')
             and p."reversedAt" < ((p_to + 1)::timestamp at time zone 'Asia/Tashkent'))
         or p.id in (select p_ch || '_' || c."transId" from cab0 c))),
  cab as (
    select * from cab0
    union
    select r."transId", r.day, r.amount, r.state from public.fin_rc_rows r
     where r.channel = p_ch and r."transId" in (select s.key from sys s where s.key is not null)),
  keyed as (
    select s.pay_id, coalesce(s.key, c."transId") as key, s.day as s_day, s.amount as s_amt, s.rev_day,
           c.day as c_day, c.amount as c_amt, c.state as c_state
      from (select * from sys where key is not null) s full join cab c on c."transId" = s.key),
  cab_only as (
    select k.*, row_number() over (partition by k.c_day, k.c_amt order by k.key) as rn
      from keyed k where k.pay_id is null and k.c_state = 'ok'),
  man as (
    select s.*, row_number() over (partition by s.day, s.amount order by s.pay_id) as rn
      from sys s where s.key is null),
  paired as (
    select co.key, co.c_day, co.c_amt, m.pay_id, m.day as s_day, m.amount as s_amt, m.rev_day
      from cab_only co join man m on m.day = co.c_day and m.amount = co.c_amt and m.rn = co.rn),
  items as (
    -- ikkala tomon ID bo'yicha
    select case when k.c_state = 'ok' and k.rev_day is not null then k.rev_day else k.s_day end as day,
           case when k.c_state = 'ok' then
                  case when k.rev_day is not null then 'status' when k.s_amt <> k.c_amt then 'amount' when k.s_day <> k.c_day then 'day' end
                else case when k.rev_day is null then 'status' when k.s_amt <> k.c_amt then 'amount' when k.s_day <> k.c_day then 'day' end end as issue,
           k.key, k.pay_id, k.s_day, k.s_amt, k.rev_day, false as manual, k.c_day, k.c_amt, k.c_state
      from keyed k where k.pay_id is not null and k.c_state is not null
    union all
    -- faqat tizimda (ID bilan)
    select k.s_day, 'missing_cab', k.key, k.pay_id, k.s_day, k.s_amt, k.rev_day, false, null, null, null
      from keyed k where k.pay_id is not null and k.c_state is null
    union all
    -- faqat kabinetda (muvaffaqiyatli): qo'lda kiritilgan to'lov bilan juftlangan — manual, aks holda missing_sys
    select co.c_day, case when pr.pay_id is not null then 'manual' else 'missing_sys' end, co.key, pr.pay_id, pr.s_day, pr.s_amt,
           pr.rev_day, pr.pay_id is not null, co.c_day, co.c_amt, 'ok'
      from cab_only co left join paired pr on pr.key = co.key
    union all
    -- qo'lda kiritilgan, kabinetda juftsiz
    select m.day, 'missing_cab', null, m.pay_id, m.day, m.amount, m.rev_day, true, null, null, null
      from man m where not exists (select 1 from paired pr where pr.pay_id = m.pay_id))
  select i.day, i.issue, i.key, i.pay_id, i.s_day, i.s_amt, i.rev_day, i.manual, i.c_day, i.c_amt, i.c_state
    from items i
   where i.day between p_from and p_to
      or (p_wide and (i.c_day between p_from and p_to or i.rev_day between p_from and p_to))
$$;
revoke all on function app.fin_rc_items(text, date, date, boolean) from public, anon, authenticated;

-- Shu kun kabinet fayli davriga kiradimi.
create or replace function app.fin_rc_covered(p_ch text, p_day date) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select exists (select 1 from public.fin_rc_imports i where i.channel = p_ch and p_day between i."periodFrom" and i."periodTo")
$$;
revoke all on function app.fin_rc_covered(text, date) from public, anon, authenticated;

-- Kunlar: tizim, kabinet (samarali), farq, farqlar soni, holat.
create or replace function app.fin_rc_days(p_ch text, p_from date, p_to date)
returns table(day date, sys numeric, "sysN" int, cab numeric, "cabN" int, diff numeric, issues int, "manualN" int, covered boolean,
              status text, note text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with d as (select g::date as day from generate_series(p_from, p_to, interval '1 day') g),
  it as (select * from app.fin_rc_items(p_ch, p_from, p_to, true)),
  -- audit 2026-12-17 (R4-4): tizim — 5710 kanal tushumi (app.fin_ch_moves: fin_receipts + qaytarib berilgan biriktirilmagan to'lov)
  s as (select m.day, sum(m.amount) as amt, count(*) filter (where m.amount > 0) as n
          from app.fin_ch_moves(p_from, p_to) m where m.channel = p_ch and m.kind = 'rcpt'
         group by m.day),
  c as (select x.day, sum(x.amt) as amt, count(*) filter (where x.amt > 0) as n
          from (select i."cabDay" as day, i."cabAmount" as amt from it i where i."cabState" = 'ok'
                union all select i."cabDay", i."cabAmount" from it i where i."cabState" = 'cancel' and i."revDay" is not null
                union all select i."revDay", -i."cabAmount" from it i where i."cabState" = 'cancel' and i."revDay" is not null) x
         group by x.day),
  q as (select i.day, count(*) filter (where i.issue is not null and i.issue <> 'manual') as n, count(*) filter (where i.issue = 'manual') as m
          from it i group by i.day)
  select d.day, coalesce(s.amt, 0), coalesce(s.n, 0)::int, coalesce(c.amt, 0), coalesce(c.n, 0)::int,
         coalesce(s.amt, 0) - coalesce(c.amt, 0), coalesce(q.n, 0)::int, coalesce(q.m, 0)::int, cv.v,
         case when not cv.v then 'nodata'
              when coalesce(s.amt, 0) = coalesce(c.amt, 0) and coalesce(q.n, 0) = 0 then 'ok'
              when n.note is not null then 'explained' else 'diff' end,
         n.note
    from d
    left join s on s.day = d.day
    left join c on c.day = d.day
    left join q on q.day = d.day
    left join public.fin_rc_days n on n.id = p_ch || ':' || to_char(d.day, 'YYYY-MM-DD')
    cross join lateral (select app.fin_rc_covered(p_ch, d.day) as v) cv
$$;
revoke all on function app.fin_rc_days(text, date, date) from public, anon, authenticated;

create or replace function app.fin_rc_rights() returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q: kabinet bilan solishtirishni Moliya menejeri, buxgalter yoki Direktor ko''radi' using errcode = '42501', hint = 'fin:rc_rights';
  end if;
end $$;
revoke all on function app.fin_rc_rights() from public, anon, authenticated;

create or replace function app.fin_rc_channel(p text) returns text
language plpgsql immutable set search_path = public, app, pg_temp as $$
begin
  if coalesce(p, '') not in ('click', 'uzum') then
    raise exception 'Kanal — click yoki uzum' using errcode = '22023', hint = 'fin:rc_channel';
  end if;
  return p;
end $$;
revoke all on function app.fin_rc_channel(text) from public, anon, authenticated;

-- ---------- RPC ----------
-- Kabinet faylini yuklash. p: { channel, fileName, fileHash, periodFrom?, periodTo?, rows: [{ transId, day, amount, state }], dryRun? }.
--   dryRun — qatorlar yoziladi, davr kunlari hisoblanadi va hammasi qaytariladi (hech narsa saqlanmaydi).
create or replace function public.fin_rc_import(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_dry   boolean := coalesce(p -> 'dryRun' = 'true'::jsonb, false);
  v_ch    text; v_fname text := left(btrim(coalesce(p ->> 'fileName', '')), 255);
  v_fhash text := lower(btrim(coalesce(p ->> 'fileHash', '')));
  v_n int; v_bad text; v_pf date; v_pt date; v_min date; v_max date;
  v_new int; v_same int; v_chg int; v_ok numeric;
  v_imp text := 'rci_' || replace(gen_random_uuid()::text, '-', ''); v_who text := app.fin_exp_who(app.uid());
  v_days jsonb; v_dup text; r record; v_res jsonb;
begin
  perform app.fin_rc_rights();
  if jsonb_typeof(p) is distinct from 'object' or jsonb_typeof(p -> 'rows') is distinct from 'array' then
    raise exception 'So''rov noto''g''ri' using errcode = '22023', hint = 'fin:rc_bad';
  end if;
  v_ch := app.fin_rc_channel(p ->> 'channel');
  if v_fhash !~ '^[0-9a-f]{64}$' then raise exception 'Fayl xeshi noto''g''ri' using errcode = '22023', hint = 'fin:rc_bad'; end if;
  v_n := jsonb_array_length(p -> 'rows');
  if v_n = 0 then raise exception 'Faylda tranzaksiya topilmadi' using errcode = '22023', hint = 'fin:rc_empty'; end if;
  if v_n > 20000 then raise exception 'Bitta faylda 20000 qatordan ko''p (hozir: %) — davrni bo''lib yuklang', v_n using errcode = '22023', hint = 'fin:rc_size'; end if;
  begin
    v_pf := nullif(btrim(coalesce(p ->> 'periodFrom', '')), '')::date;
    v_pt := nullif(btrim(coalesce(p ->> 'periodTo', '')), '')::date;
  exception when others then raise exception 'Davr noto''g''ri' using errcode = '22023', hint = 'fin:rc_bad';
  end;

  if to_regclass('pg_temp.fin_rc_in') is null then
    create temp table fin_rc_in (n int, "transId" text, day date, amount numeric, state text) on commit drop;
  end if;
  truncate pg_temp.fin_rc_in;
  for r in select e.value as v, e.ord::int as n from jsonb_array_elements(p -> 'rows') with ordinality e(value, ord) loop
    v_bad := null;
    if jsonb_typeof(r.v) is distinct from 'object' then v_bad := 'qator noto''g''ri';
    elsif coalesce(r.v ->> 'transId', '') !~ '^[0-9A-Za-z_.:-]{1,64}$' then v_bad := 'tranzaksiya ID noto''g''ri';
    elsif coalesce(r.v ->> 'day', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then v_bad := 'sana noto''g''ri';
    elsif jsonb_typeof(r.v -> 'amount') is distinct from 'number' or (r.v ->> 'amount')::numeric <= 0 or (r.v ->> 'amount')::numeric >= 1e12
          or (r.v ->> 'amount')::numeric <> round((r.v ->> 'amount')::numeric, 2) then v_bad := 'summa noto''g''ri';
    elsif coalesce(r.v ->> 'state', '') not in ('ok', 'cancel') then v_bad := 'holat noto''g''ri';
    end if;
    if v_bad is null then
      begin
        insert into pg_temp.fin_rc_in values (r.n, r.v ->> 'transId', (r.v ->> 'day')::date, (r.v ->> 'amount')::numeric, r.v ->> 'state');
      exception when others then v_bad := 'sana noto''g''ri';
      end;
    end if;
    if v_bad is not null then
      raise exception '%-qator: %', r.n, v_bad using errcode = '22023', hint = 'fin:rc_row';
    end if;
  end loop;
  select min(i."transId") into v_dup from (select "transId" from pg_temp.fin_rc_in group by 1 having count(*) > 1) i;
  if v_dup is not null then
    raise exception 'Faylda bir tranzaksiya ID ikki marta: %', v_dup using errcode = '22023', hint = 'fin:rc_dup_row';
  end if;
  select min(day), max(day), coalesce(sum(amount) filter (where state = 'ok'), 0) into v_min, v_max, v_ok from pg_temp.fin_rc_in;
  v_pf := coalesce(v_pf, v_min); v_pt := coalesce(v_pt, v_max);
  if v_pf > v_pt or v_min < v_pf or v_max > v_pt then
    raise exception 'Fayldagi sanalar (% — %) ko''rsatilgan davrdan (% — %) tashqarida', v_min, v_max, v_pf, v_pt using errcode = '22023', hint = 'fin:rc_period';
  end if;
  if v_pf < date '2025-01-01' or v_pt - v_pf > 92 then
    raise exception 'Davr 2025-01-01 dan keyin va 3 oydan oshmasin' using errcode = '22023', hint = 'fin:rc_period';
  end if;
  if v_pt > app.fin_today() then
    raise exception 'Davr bugundan keyingi kunni o''z ichiga oladi' using errcode = '22023', hint = 'fin:rc_period';
  end if;
  if exists (select 1 from public.fin_rc_imports i where i.channel = v_ch and i."fileHash" = v_fhash) then
    return jsonb_build_object('ok', true, 'dryRun', v_dry, 'duplicate', true, 'importId', null);
  end if;

  select count(*) filter (where x.id is null), count(*) filter (where x.id is not null and x.day = i.day and x.amount = i.amount and x.state = i.state),
         count(*) filter (where x.id is not null and not (x.day = i.day and x.amount = i.amount and x.state = i.state))
    into v_new, v_same, v_chg
    from pg_temp.fin_rc_in i left join public.fin_rc_rows x on x.channel = v_ch and x."transId" = i."transId";

  begin
    insert into public.fin_rc_imports (id, channel, "fileName", "fileHash", "periodFrom", "periodTo", "rowsTotal", "rowsNew", "rowsSame",
                                       "rowsChanged", "okSum", "createdBy", "createdByName")
    values (v_imp, v_ch, v_fname, v_fhash, v_pf, v_pt, v_n, v_new, v_same, v_chg, v_ok, app.uid(), coalesce(v_who, ''));
    insert into public.fin_rc_rows (id, channel, "transId", day, amount, state, "importId")
    select 'rcr_' || replace(gen_random_uuid()::text, '-', ''), v_ch, i."transId", i.day, i.amount, i.state, v_imp
      from pg_temp.fin_rc_in i
    on conflict (channel, "transId") do update
      set day = excluded.day, amount = excluded.amount, state = excluded.state, "importId" = excluded."importId", "updatedAt" = now()
      where (fin_rc_rows.day, fin_rc_rows.amount, fin_rc_rows.state) is distinct from (excluded.day, excluded.amount, excluded.state);
    select coalesce(jsonb_agg(to_jsonb(d) order by d.day), '[]'::jsonb) into v_days from app.fin_rc_days(v_ch, v_pf, v_pt) d;
    v_res := jsonb_build_object('ok', true, 'dryRun', v_dry, 'duplicate', false, 'importId', case when v_dry then null else v_imp end,
      'channel', v_ch, 'periodFrom', v_pf, 'periodTo', v_pt,
      'counts', jsonb_build_object('total', v_n, 'new', v_new, 'same', v_same, 'changed', v_chg), 'okSum', v_ok, 'days', v_days,
      'diffDays', (select count(*) from jsonb_array_elements(v_days) e where e.value ->> 'status' in ('diff', 'explained')));
    if v_dry then raise exception using errcode = 'P0D01', message = 'fin_rc_dry'; end if;
  exception when sqlstate 'P0D01' then
    null;   -- oldindan ko'rish: yozilganlar bekor qilindi, natija v_res da
  end;
  return v_res;
end $$;
revoke all on function public.fin_rc_import(jsonb) from public, anon;
grant execute on function public.fin_rc_import(jsonb) to authenticated;

-- Kanal holati davr bo'yicha: kunlar, jami, yuklangan fayllar, kabinet ma'lumoti yo'q kunlar (kechagacha).
create or replace function public.fin_rc_state(p_channel text, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_ch text; v_today date := app.fin_today(); v_days jsonb;
begin
  perform app.fin_rc_rights();
  v_ch := app.fin_rc_channel(p_channel);
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from > 92 then
    raise exception 'Davr noto''g''ri (3 oydan oshmasin)' using errcode = '22023', hint = 'fin:rc_period';
  end if;
  select coalesce(jsonb_agg(to_jsonb(d) order by d.day), '[]'::jsonb) into v_days from app.fin_rc_days(v_ch, p_from, least(p_to, v_today)) d;
  return jsonb_build_object(
    'channel', v_ch, 'from', p_from, 'to', p_to, 'today', v_today,
    'canNote', true,
    'days', v_days,
    'totals', (select jsonb_build_object('sys', coalesce(sum((e.value ->> 'sys')::numeric), 0), 'cab', coalesce(sum((e.value ->> 'cab')::numeric) filter (where (e.value ->> 'covered')::boolean), 0),
                                         'sysCovered', coalesce(sum((e.value ->> 'sys')::numeric) filter (where (e.value ->> 'covered')::boolean), 0),
                                         'diffDays', count(*) filter (where e.value ->> 'status' = 'diff'),
                                         'explainedDays', count(*) filter (where e.value ->> 'status' = 'explained'),
                                         'okDays', count(*) filter (where e.value ->> 'status' = 'ok'),
                                         'nodataDays', count(*) filter (where e.value ->> 'status' = 'nodata' and (e.value ->> 'day')::date < v_today))
                 from jsonb_array_elements(v_days) e),
    'lastCovered', (select max("periodTo") from public.fin_rc_imports where channel = v_ch),
    'imports', coalesce((select jsonb_agg(to_jsonb(x) order by x."createdAt" desc)
                           from (select i.* from public.fin_rc_imports i where i.channel = v_ch order by i."createdAt" desc limit 30) x), '[]'::jsonb));
end $$;
revoke all on function public.fin_rc_state(text, date, date) from public, anon;
grant execute on function public.fin_rc_state(text, date, date) to authenticated;

-- Kun tafsiloti: farqlar (turi, tranzaksiya, tizim va kabinet tomoni, o'quvchi), qo'lda kiritilgan juftliklar, mos kelganlar soni.
create or replace function public.fin_rc_day(p_channel text, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_ch text; v_d record;
begin
  perform app.fin_rc_rights();
  v_ch := app.fin_rc_channel(p_channel);
  if p_day is null then raise exception 'Kun ko''rsatilmagan' using errcode = '22023', hint = 'fin:rc_period'; end if;
  select * into v_d from app.fin_rc_days(v_ch, p_day, p_day);
  return jsonb_build_object(
    'channel', v_ch, 'day', p_day, 'sys', v_d.sys, 'sysN', v_d."sysN", 'cab', v_d.cab, 'cabN', v_d."cabN", 'diff', v_d.diff,
    'covered', v_d.covered, 'status', v_d.status, 'note', v_d.note,
    'noteBy', (select n."updatedByName" from public.fin_rc_days n where n.id = v_ch || ':' || to_char(p_day, 'YYYY-MM-DD')),
    'matched', (select count(*) from app.fin_rc_items(v_ch, p_day, p_day) i where i.issue is null),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object('issue', i.issue, 'transId', i."transId", 'payId', i."payId", 'sysDay', i."sysDay",
                                          'sysAmount', i."sysAmount", 'revDay', i."revDay", 'manual', i.manual, 'cabDay', i."cabDay",
                                          'cabAmount', i."cabAmount", 'cabState', i."cabState", 'studentName', s.name)
                       order by i.issue, coalesce(i."cabAmount", i."sysAmount") desc, i."transId")
        from app.fin_rc_items(v_ch, p_day, p_day) i
        left join public.payments p on p.id = i."payId"
        left join public.students s on s.id = p."studentId"
       where i.issue is not null), '[]'::jsonb));
end $$;
revoke all on function public.fin_rc_day(text, date) from public, anon;
grant execute on function public.fin_rc_day(text, date) to authenticated;

-- Kun izohi (farq tushuntirildi): p: { channel, day, note } — note bo'sh bo'lsa izoh o'chiriladi.
create or replace function public.fin_rc_note(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_ch text; v_day date; v_note text := btrim(regexp_replace(coalesce(p ->> 'note', ''), '[[:space:]]+', ' ', 'g'));
        v_id text; v_who text := app.fin_exp_who(app.uid());
begin
  perform app.fin_rc_rights();
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'So''rov noto''g''ri' using errcode = '22023', hint = 'fin:rc_bad'; end if;
  v_ch := app.fin_rc_channel(p ->> 'channel');
  begin v_day := (p ->> 'day')::date; exception when others then v_day := null; end;
  if v_day is null or v_day > app.fin_today() then raise exception 'Kun noto''g''ri' using errcode = '22023', hint = 'fin:rc_period'; end if;
  if v_note <> '' and length(v_note) < 5 then raise exception 'Izoh kamida 5 belgi' using errcode = '22023', hint = 'fin:rc_note'; end if;
  if length(v_note) > 500 then raise exception 'Izoh 500 belgidan oshmasin' using errcode = '22023', hint = 'fin:rc_note'; end if;
  v_id := v_ch || ':' || to_char(v_day, 'YYYY-MM-DD');
  if v_note = '' then
    delete from public.fin_rc_days where id = v_id;
  else
    insert into public.fin_rc_days (id, channel, day, note, "updatedBy", "updatedByName")
    values (v_id, v_ch, v_day, v_note, app.uid(), coalesce(v_who, ''))
    on conflict (id) do update set note = excluded.note, "updatedBy" = excluded."updatedBy", "updatedByName" = excluded."updatedByName", "updatedAt" = now();
  end if;
  return jsonb_build_object('ok', true, 'day', (select to_jsonb(d) from app.fin_rc_days(v_ch, v_day, v_day) d));
end $$;
revoke all on function public.fin_rc_note(jsonb) from public, anon;
grant execute on function public.fin_rc_note(jsonb) to authenticated;

-- RP-11 «Kanallar bo'yicha pul» (oy): har kanal — kunlik tushum (tizim), Click / Uzum uchun kabinet va farq, oy jami va 5710
--   (kirish qoldig'i, tushum, bankka kelgan, komissiya, chiqish qoldig'i — app.fin_ch_month bilan bir xil).
create or replace function public.fin_rp11(p_month date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m date := date_trunc('month', p_month)::date; v_end date; v_today date := app.fin_today();
begin
  perform app.fin_rc_rights();
  if p_month is null then raise exception 'Oy ko''rsatilmagan' using errcode = '22023', hint = 'fin:rc_period'; end if;
  v_end := (v_m + interval '1 month')::date - 1;
  return jsonb_build_object(
    'month', v_m, 'today', v_today,
    'days', (select coalesce(jsonb_agg(g::date order by g), '[]'::jsonb) from generate_series(v_m, least(v_end, v_today), interval '1 day') g),
    'channels', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'name', c.name,
               'recon', c.id in ('click', 'uzum'),
               'daily', case when c.id in ('click', 'uzum') and v_m <= v_today then (
                   select coalesce(jsonb_agg(jsonb_build_object('day', d.day, 'sys', d.sys, 'cab', d.cab, 'diff', d.diff, 'status', d.status) order by d.day), '[]'::jsonb)
                     from app.fin_rc_days(c.id, v_m, least(v_end, v_today)) d)
                 else (select coalesce(jsonb_agg(jsonb_build_object('day', m.day, 'sys', m.amt) order by m.day), '[]'::jsonb)
                         from (select x.day, sum(x.amount) as amt from app.fin_ch_moves(v_m, least(v_end, v_today)) x
                                where x.channel = c.id and x.kind <> 'set' group by x.day) m) end,
               'month5710', app.fin_ch_month(c.id, v_m))
             order by c.sort, c.id)
        from public.fin_channels c where c.active), '[]'::jsonb));
end $$;
revoke all on function public.fin_rp11(date) from public, anon;
grant execute on function public.fin_rp11(date) to authenticated;
