\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-bank.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-bank.sql — MOLIYA ISH REJASI, 3-BOSQICH (F3.2): BANK KO'CHIRMASINI YUKLASH.
--   Reja: «Bank jadvallari; 2027-01-01 dan import, xeshli takrorsizlik, qoldiq tekshiruvi, qo'lda yozuvlar bilan solishtirish».
--   Qabul mezoni: «Qayta import hech narsa qo'shmaydi». Format — FD-36: bank-mijoz CSV / XLSX (hujjat №, STIR, hisob raqami);
--   faylni o'qish va ustunlarni aniqlash — brauzerda (assets/js/fin-bank.js), bu yerga tayyor qatorlar keladi.
--   Jadvallar:
--     public.fin_bank_accounts — maktabning bank hisob raqamlari (20 raqam, faqat so'm: 6–8-raqamlar «000»; MFO — 5 raqam);
--       "startDate" — shu kundan boshlab ko'chirma qabul qilinadi (2027-01-01 dan oldin emas); "openingBalance" — "startDate" kuni
--       boshidagi qoldiq (ixtiyoriy; bo'lsa — keyingi ko'chirmalarning kirish qoldig'i shu bilan solishtiriladi).
--     public.fin_bank_imports — har yuklash: fayl nomi va xeshi, davr, fayldagi kirish / chiqish qoldig'i, qatorlar soni (jami,
--       yangi, takror, "startDate"dan oldingi), kirim / chiqim jami, qoldiq tekshiruvi (ok | mismatch — sabab bilan | none) va
--       zanjir tekshiruvi (ok | gap — farq bilan | none). Yangi qator bo'lmasa — yuklash yozilmaydi (qayta import hech narsa qo'shmaydi).
--     public.fin_bank_lines — ko'chirma qatorlari: sana, yo'nalish (in — kirim, out — chiqim), summa, hujjat №, tomon (nomi, STIR,
--       hisob raqami, MFO), to'lov maqsadi; kontragent (hisob raqami yoki STIR bo'yicha faqat bitta faol karta mos kelsa); xesh —
--       hisob raqami ichida yagona (sana | yo'nalish | summa | hujjat № | tomon hisob raqami | tomon STIR | maqsad + fayldagi bir xil
--       qatorlarning tartib raqami — bir kunda ikki bir xil komissiya ham alohida qator, o'sha fayl qayta yuklansa ikkalasi ham takror);
--       "manualRef" — shu pul qo'lda kiritilgan bo'lishi mumkin bo'lgan yozuv (xarajat hujjati, KO-1, KO-2 yoki bank orqali to'lov);
--       status — 'new' (tasniflash va 5110 bo'yicha o'tkazish — F3.3 / F3.4).
--   Funksiyalar:
--     public.fin_bank_account_save(p) — hisob raqamini qo'shish / o'zgartirish (Direktor yoki buxgalter). Qatorlari bor hisobning
--       raqami va "startDate"i o'zgarmaydi (fin:bank_acc_locked). p.rev — bir vaqtda tahrirlash (fin:bank_acc_changed).
--     public.fin_bank_import(p) — ko'chirmani tekshirish (p.dryRun — oldindan ko'rish, hech narsa yozilmaydi) va yuklash. Kim: Direktor,
--       Moliya menejeri, buxgalter (fin:bank_rights). Qoldiq: kirish + kirim − chiqim = chiqish; mos kelmasa yuklash rad
--       (fin:bank_balance) — faqat p.ignoreBalance va sabab (p.note, 5+ belgi) bilan. Kelajak sanasi — rad (fin:bank_future);
--       5000 qatordan ko'p — rad (fin:bank_size); fayldagi hisob raqami boshqa — rad (fin:bank_acc_mismatch).
--     public.fin_bank_state() — hisoblar (qatorlar soni, oxirgi sana, hisoblangan qoldiq) va oxirgi 50 yuklash.
--     public.fin_bank_lines(hisob, dan, gacha) — qatorlar ro'yxati (3 yilgacha).
--   HOLAT: run-all.sql'da «--dev \ir» — prod'ga hali chiqmaydi (kassa moduli bilan birga).
-- =====================================================================

-- ---------- Jadvallar ----------
create table if not exists public.fin_bank_accounts (
  id                 text primary key,
  account            text not null check (account ~ '^[0-9]{20}$' and substr(account, 6, 3) = '000'),
  mfo                text not null check (mfo ~ '^[0-9]{5}$'),
  "bankName"         text not null default '' check (length("bankName") <= 200),
  name               text not null check (length(btrim(name)) between 2 and 100),
  "startDate"        date not null default date '2027-01-01' check ("startDate" >= date '2027-01-01'),
  "openingBalance"   numeric check ("openingBalance" is null or ("openingBalance" = round("openingBalance", 2) and abs("openingBalance") < 1e12)),
  active             boolean not null default true,
  rev                int not null default 0,
  "createdAt"        timestamptz not null default now(),
  "createdBy"        text,
  "updatedAt"        timestamptz,
  "updatedBy"        text,
  constraint fin_bank_accounts_account_uq unique (account)
);

create table if not exists public.fin_bank_imports (
  id               text primary key,
  "accountId"      text not null references public.fin_bank_accounts (id),
  "fileName"       text not null default '' check (length("fileName") <= 255),
  "fileHash"       text not null default '' check ("fileHash" ~ '^([0-9a-f]{64})?$'),
  "periodFrom"     date not null,
  "periodTo"       date not null,
  opening          numeric,
  closing          numeric,
  "linesTotal"     int not null check ("linesTotal" >= 0),
  "linesNew"       int not null check ("linesNew" > 0),
  "linesDup"       int not null check ("linesDup" >= 0),
  "linesEarly"     int not null check ("linesEarly" >= 0),
  "inSum"          numeric not null default 0,
  "outSum"         numeric not null default 0,
  "balanceCheck"   text not null check ("balanceCheck" in ('ok', 'mismatch', 'none')),
  "balanceDiff"    numeric,
  "chainCheck"     text not null check ("chainCheck" in ('ok', 'gap', 'none')),
  "chainDiff"      numeric,
  note             text not null default '' check (length(note) <= 500),
  "createdBy"      text,
  "createdByName"  text not null default '',
  "createdAt"      timestamptz not null default now(),
  constraint fin_bank_imports_period check ("periodTo" >= "periodFrom"),
  constraint fin_bank_imports_counts check ("linesNew" + "linesDup" + "linesEarly" = "linesTotal"),
  constraint fin_bank_imports_mismatch_note check ("balanceCheck" <> 'mismatch' or length(btrim(note)) >= 5)
);
create index if not exists fin_bank_imports_acc_idx on public.fin_bank_imports ("accountId", "createdAt" desc);

create table if not exists public.fin_bank_lines (
  id                text primary key,
  "accountId"       text not null references public.fin_bank_accounts (id),
  "importId"        text not null references public.fin_bank_imports (id),
  day               date not null check (day >= date '2027-01-01'),
  dir               text not null check (dir in ('in', 'out')),
  amount            numeric not null check (amount > 0 and amount < 1e12 and amount = round(amount, 2)),
  "docNo"           text not null default '' check (length("docNo") <= 60),
  "partyName"       text not null default '' check (length("partyName") <= 300),
  "partyStir"       text not null default '' check ("partyStir" ~ '^([0-9]{9}|[0-9]{14})?$'),
  "partyAccount"    text not null default '' check ("partyAccount" ~ '^([0-9]{20})?$'),
  "partyMfo"        text not null default '' check ("partyMfo" ~ '^([0-9]{5})?$'),
  purpose           text not null default '' check (length(purpose) <= 1000),
  "counterpartyId"  text references public.fin_counterparties (id),
  hash              text not null check (hash ~ '^[0-9a-f]{64}$'),
  "manualRef"       jsonb check ("manualRef" is null or jsonb_typeof("manualRef") = 'object'),
  status            text not null default 'new' check (status in ('new')),
  "createdAt"       timestamptz not null default now(),
  constraint fin_bank_lines_hash_uq unique ("accountId", hash)
);
create index if not exists fin_bank_lines_day_idx on public.fin_bank_lines ("accountId", day);
create index if not exists fin_bank_lines_import_idx on public.fin_bank_lines ("importId");

-- ---------- RLS: faqat o'qish (Direktor, Moliya menejeri, buxgalter); yozish — faqat RPC ----------
do $$ declare t text; begin
  foreach t in array array['fin_bank_accounts', 'fin_bank_imports', 'fin_bank_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t || '_sel', t);
    execute format('create policy %I on public.%I for select using (app.is_admin() or app.fin_list2())', t || '_sel', t);
  end loop;
end $$;

select app.chlog_attach('fin_bank_accounts', 'account,mfo,bankName,name,startDate,openingBalance,active');

-- ---------- Yordamchilar ----------
-- Qator kaliti (xesh manbai): sana | yo'nalish | summa | hujjat № | tomon hisob raqami | tomon STIR | maqsad (bo'shliqlar bitta,
--   kichik harf, 200 belgigacha). Tomon nomi kiritilmaydi — bank eksportlarida bir xil tomon nomi turlicha yozilishi mumkin.
create or replace function app.fin_bank_key(p_day date, p_dir text, p_amount numeric, p_doc text, p_pacc text, p_pstir text, p_purpose text)
returns text language sql immutable set search_path = public, app, pg_temp as $$
  select concat_ws('|', p_day::text, p_dir, round(p_amount, 2)::text,
                   lower(btrim(coalesce(p_doc, ''))), coalesce(p_pacc, ''), coalesce(p_pstir, ''),
                   left(lower(btrim(regexp_replace(coalesce(p_purpose, ''), '[[:space:]]+', ' ', 'g'))), 200))
$$;
revoke all on function app.fin_bank_key(date, text, numeric, text, text, text, text) from public, anon, authenticated;

-- Qo'lda kiritilgan bank yozuvlari (solishtirish uchun): out — «Buxgalteriya» xarajat hujjati (bank, o'tkazilgan), KO-1 «Bankdan naqd»
--   (o'tkazilgan; sinov kassasi — yo'q); in — KO-2 «Bankka topshirish», bank orqali o'quvchi to'lovi (app.fin_receipts, provider bank).
create or replace function app.fin_bank_manual(p_from date, p_to date)
returns table(src text, id text, dir text, day date, amount numeric, "docNo" text, label text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select 'exp', d.id, 'out', d.date, d.amount, d."docNo",
         'Xarajat hujjati' || case when d."docNo" <> '' then ' №' || d."docNo" else '' end || case when d."partyName" <> '' then ' — ' || d."partyName" else '' end
    from public.fin_exp_docs d
   where d.origin = 'form' and d.method = 'bank' and d.status = 'posted' and d.date between p_from and p_to
  union all
  select case when c.op = 'in_bank' then 'ko1' else 'ko2' end, c.id, case when c.op = 'in_bank' then 'out' else 'in' end,
         c."businessDay", c.amount, coalesce(c.no::text, ''),
         case when c.op = 'in_bank' then 'KO-1 «Bankdan naqd»' else 'KO-2 «Bankka topshirish»' end || coalesce(' №' || c.no, '')
    from public.cash_docs c join public.cash_desks k on k.id = c.desk
   where c.op in ('in_bank', 'out_bank') and c.status = 'posted' and not k."isTest" and c."businessDay" between p_from and p_to
  union all
  select 'pay', r.id, 'in', r.day, r.amount, '', 'Bank orqali to''lov'
    from app.fin_receipts(p_from, p_to) r
   where r.provider = 'bank' and r.amount > 0
$$;
revoke all on function app.fin_bank_manual(date, date) from public, anon, authenticated;

-- ---------- Hisob raqami ----------
create or replace function public.fin_bank_account_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_id     text := nullif(btrim(coalesce(p ->> 'id', '')), '');
  v_acc    text := app.fin_cp_digits(p ->> 'account');
  v_mfo    text := app.fin_cp_digits(p ->> 'mfo');
  v_bank   text := btrim(coalesce(p ->> 'bankName', ''));
  v_name   text := btrim(coalesce(p ->> 'name', ''));
  v_sd     text := btrim(coalesce(p ->> 'startDate', ''));
  v_start  date; v_open numeric; v_active boolean; v_rev int;
  v_cur    public.fin_bank_accounts%rowtype;
  v_has    boolean;
begin
  if not (app.is_admin() or app.is_accountant()) then
    raise exception 'Ruxsat yo''q: bank hisob raqamini buxgalter yoki Direktor kiritadi' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'So''rov noto''g''ri' using errcode = '22023', hint = 'fin:bank_bad'; end if;
  if v_acc !~ '^[0-9]{20}$' then
    raise exception 'Hisob raqami — 20 ta raqam (hozir: %)', length(v_acc) using errcode = '22023', hint = 'fin:bank_account';
  end if;
  if substr(v_acc, 6, 3) <> '000' then
    raise exception 'Faqat so''mdagi hisob raqami (6–8-raqamlar «000»)' using errcode = '22023', hint = 'fin:bank_account';
  end if;
  if v_mfo !~ '^[0-9]{5}$' then raise exception 'Bank MFO kodi — 5 ta raqam' using errcode = '22023', hint = 'fin:bank_mfo'; end if;
  if length(v_name) not between 2 and 100 then raise exception 'Hisob nomi 2–100 belgi bo''lsin' using errcode = '22023', hint = 'fin:bank_name'; end if;
  if length(v_bank) > 200 then raise exception 'Bank nomi 200 belgidan oshmasin' using errcode = '22023', hint = 'fin:bank_name'; end if;
  begin
    v_start := coalesce(nullif(v_sd, '')::date, date '2027-01-01');
  exception when others then
    raise exception 'Boshlanish sanasi noto''g''ri' using errcode = '22023', hint = 'fin:bank_start';
  end;
  if v_sd <> '' and v_sd !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Boshlanish sanasi noto''g''ri' using errcode = '22023', hint = 'fin:bank_start'; end if;
  if v_start < date '2027-01-01' then
    raise exception 'Bank ko''chirmasi 2027-01-01 dan boshlab yuritiladi' using errcode = '22023', hint = 'fin:bank_start';
  end if;
  if jsonb_typeof(p -> 'openingBalance') = 'number' then
    v_open := (p ->> 'openingBalance')::numeric;
    if v_open <> round(v_open, 2) or abs(v_open) >= 1e12 then
      raise exception 'Boshlang''ich qoldiq noto''g''ri' using errcode = '22023', hint = 'fin:bank_opening';
    end if;
  elsif coalesce(jsonb_typeof(p -> 'openingBalance'), 'null') <> 'null' then
    raise exception 'Boshlang''ich qoldiq noto''g''ri' using errcode = '22023', hint = 'fin:bank_opening';
  end if;
  v_active := case when jsonb_typeof(p -> 'active') = 'boolean' then (p ->> 'active')::boolean end;

  perform pg_advisory_xact_lock(hashtext('iqror_bank_acc:' || v_acc));
  if v_id is null then
    select * into v_cur from public.fin_bank_accounts a where a.account = v_acc;
    if found then
      if v_cur.mfo = v_mfo and v_cur.name = v_name and v_cur."bankName" = v_bank and v_cur."startDate" = v_start
         and v_cur."openingBalance" is not distinct from v_open then
        return to_jsonb(v_cur) || jsonb_build_object('ok', true, 'dup', true);   -- javob yo'qolib qayta yuborilgan
      end if;
      raise exception 'Bu hisob raqami allaqachon kiritilgan' using errcode = '23505', hint = 'fin:bank_acc_dup';
    end if;
    v_id := 'ba_' || replace(gen_random_uuid()::text, '-', '');
    insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", "openingBalance", active, "createdBy")
      values (v_id, v_acc, v_mfo, v_bank, v_name, v_start, v_open, coalesce(v_active, true), app.uid());
    return (select to_jsonb(a) from public.fin_bank_accounts a where a.id = v_id) || jsonb_build_object('ok', true, 'dup', false);
  end if;

  select * into v_cur from public.fin_bank_accounts a where a.id = v_id for update;
  if not found then raise exception 'Bank hisobi topilmadi' using errcode = 'P0002', hint = 'fin:bank_acc_missing'; end if;
  v_rev := case when jsonb_typeof(p -> 'rev') = 'number' then (p ->> 'rev')::int end;
  if v_rev is distinct from v_cur.rev then
    if v_cur.account = v_acc and v_cur.mfo = v_mfo and v_cur.name = v_name and v_cur."bankName" = v_bank and v_cur."startDate" = v_start
       and v_cur."openingBalance" is not distinct from v_open and v_cur.active = coalesce(v_active, v_cur.active) then
      return to_jsonb(v_cur) || jsonb_build_object('ok', true, 'dup', true);
    end if;
    raise exception 'Hisobni shu orada boshqa birov o''zgartirdi — oynani yangilab qayta urinib ko''ring' using errcode = '40001', hint = 'fin:bank_acc_changed';
  end if;
  select exists (select 1 from public.fin_bank_lines l where l."accountId" = v_id) into v_has;
  if v_has and (v_cur.account <> v_acc or v_cur."startDate" <> v_start) then
    raise exception 'Ko''chirma yuklangan hisobning raqami va boshlanish sanasi o''zgarmaydi' using errcode = '22023', hint = 'fin:bank_acc_locked';
  end if;
  if v_cur.account <> v_acc and exists (select 1 from public.fin_bank_accounts a where a.account = v_acc and a.id <> v_id) then
    raise exception 'Bu hisob raqami allaqachon kiritilgan' using errcode = '23505', hint = 'fin:bank_acc_dup';
  end if;
  update public.fin_bank_accounts
     set account = v_acc, mfo = v_mfo, "bankName" = v_bank, name = v_name, "startDate" = v_start, "openingBalance" = v_open,
         active = coalesce(v_active, active), rev = rev + 1, "updatedAt" = now(), "updatedBy" = app.uid()
   where id = v_id;
  return (select to_jsonb(a) from public.fin_bank_accounts a where a.id = v_id) || jsonb_build_object('ok', true, 'dup', false);
end $$;
revoke all on function public.fin_bank_account_save(jsonb) from public, anon;
grant execute on function public.fin_bank_account_save(jsonb) to authenticated;

-- ---------- Ko'chirmani tekshirish va yuklash ----------
create or replace function public.fin_bank_import(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_dry     boolean := coalesce(p -> 'dryRun' = 'true'::jsonb, false);
  v_ign     boolean := coalesce(p -> 'ignoreBalance' = 'true'::jsonb, false);
  v_note    text := btrim(coalesce(p ->> 'note', ''));
  v_fname   text := left(btrim(coalesce(p ->> 'fileName', '')), 255);
  v_fhash   text := lower(btrim(coalesce(p ->> 'fileHash', '')));
  v_facc    text := app.fin_cp_digits(p ->> 'fileAccount');
  v_today   date := app.fin_today();
  v_acc     public.fin_bank_accounts%rowtype;
  v_n       int; v_bad text;
  v_from    date; v_to date; v_pf date; v_pt date;
  v_open    numeric; v_close numeric; v_in numeric; v_out numeric; v_calc numeric;
  v_bcheck  text := 'none'; v_bdiff numeric;
  v_ccheck  text := 'none'; v_cdiff numeric; v_cexp numeric;
  v_cnt_new int; v_cnt_dup int; v_cnt_early int; v_new_in numeric; v_new_out numeric;
  v_imp     text; v_who text := app.fin_exp_who(app.uid());
  v_lines   jsonb;
  r         record;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q: bank ko''chirmasini Moliya menejeri, buxgalter yoki Direktor yuklaydi' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  if jsonb_typeof(p) is distinct from 'object' or jsonb_typeof(p -> 'lines') is distinct from 'array' then
    raise exception 'So''rov noto''g''ri' using errcode = '22023', hint = 'fin:bank_bad';
  end if;
  select * into v_acc from public.fin_bank_accounts a where a.id = nullif(btrim(coalesce(p ->> 'accountId', '')), '');
  if not found then raise exception 'Bank hisobi topilmadi' using errcode = 'P0002', hint = 'fin:bank_acc_missing'; end if;
  if not v_acc.active then raise exception 'Bank hisobi nofaol' using errcode = '22023', hint = 'fin:bank_acc_inactive'; end if;
  if v_facc <> '' and v_facc <> v_acc.account then
    raise exception 'Fayldagi hisob raqami (%) tanlangan hisobga (%) mos emas', v_facc, v_acc.account using errcode = '22023', hint = 'fin:bank_acc_mismatch';
  end if;
  if v_fhash <> '' and v_fhash !~ '^[0-9a-f]{64}$' then raise exception 'Fayl xeshi noto''g''ri' using errcode = '22023', hint = 'fin:bank_bad'; end if;
  v_n := jsonb_array_length(p -> 'lines');
  if v_n = 0 then raise exception 'Faylda ko''chirma qatori topilmadi' using errcode = '22023', hint = 'fin:bank_empty'; end if;
  if v_n > 5000 then raise exception 'Bitta faylda 5000 qatordan ko''p (hozir: %) — davrni bo''lib yuklang', v_n using errcode = '22023', hint = 'fin:bank_size'; end if;
  if length(v_note) > 500 then raise exception 'Izoh 500 belgidan oshmasin' using errcode = '22023', hint = 'fin:bank_note'; end if;
  begin
    v_open  := case when jsonb_typeof(p -> 'opening') = 'number' then (p ->> 'opening')::numeric end;
    v_close := case when jsonb_typeof(p -> 'closing') = 'number' then (p ->> 'closing')::numeric end;
    v_pf    := nullif(btrim(coalesce(p ->> 'periodFrom', '')), '')::date;
    v_pt    := nullif(btrim(coalesce(p ->> 'periodTo', '')), '')::date;
  exception when others then
    raise exception 'Fayl sarlavhasi (davr yoki qoldiq) noto''g''ri' using errcode = '22023', hint = 'fin:bank_bad';
  end;

  -- Qatorlarni o'qish va tekshirish
  if to_regclass('pg_temp.fin_bank_in') is null then
  create temp table fin_bank_in (
    n int, day date, dir text, amount numeric, "docNo" text, "partyName" text, "partyStir" text, "partyAccount" text,
    "partyMfo" text, purpose text, key text, hash text, st text, cp text, mref jsonb
  ) on commit drop;
  end if;
  truncate pg_temp.fin_bank_in;
  for r in select e.value as v, e.ord::int as n from jsonb_array_elements(p -> 'lines') with ordinality e(value, ord) loop
    v_bad := null;
    if jsonb_typeof(r.v) is distinct from 'object' then v_bad := 'qator noto''g''ri';
    elsif coalesce(r.v ->> 'day', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then v_bad := 'sana noto''g''ri';
    elsif coalesce(r.v ->> 'dir', '') not in ('in', 'out') then v_bad := 'kirim yoki chiqim aniqlanmadi';
    elsif jsonb_typeof(r.v -> 'amount') is distinct from 'number' then v_bad := 'summa noto''g''ri';
    elsif (r.v ->> 'amount')::numeric <= 0 or (r.v ->> 'amount')::numeric >= 1e12 or (r.v ->> 'amount')::numeric <> round((r.v ->> 'amount')::numeric, 2) then
      v_bad := 'summa noto''g''ri';
    elsif length(coalesce(r.v ->> 'docNo', '')) > 60 then v_bad := 'hujjat raqami 60 belgidan uzun';
    elsif length(coalesce(r.v ->> 'partyName', '')) > 300 then v_bad := 'tomon nomi 300 belgidan uzun';
    elsif length(coalesce(r.v ->> 'purpose', '')) > 1000 then v_bad := 'to''lov maqsadi 1000 belgidan uzun';
    elsif app.fin_cp_digits(r.v ->> 'partyStir') !~ '^([0-9]{9}|[0-9]{14})?$' then v_bad := 'tomon STIR / JShShIR noto''g''ri';
    elsif app.fin_cp_digits(r.v ->> 'partyAccount') !~ '^([0-9]{20})?$' then v_bad := 'tomon hisob raqami noto''g''ri';
    elsif app.fin_cp_digits(r.v ->> 'partyMfo') !~ '^([0-9]{5})?$' then v_bad := 'tomon MFO kodi noto''g''ri';
    end if;
    if v_bad is null then
      begin
        perform (r.v ->> 'day')::date;
      exception when others then v_bad := 'sana noto''g''ri';
      end;
    end if;
    if v_bad is not null then
      raise exception '%-qator: %', r.n, v_bad using errcode = '22023', hint = 'fin:bank_line';
    end if;
    if (r.v ->> 'day')::date > v_today then
      raise exception '%-qator: sana (%) bugundan keyin', r.n, r.v ->> 'day' using errcode = '22023', hint = 'fin:bank_future';
    end if;
    insert into pg_temp.fin_bank_in (n, day, dir, amount, "docNo", "partyName", "partyStir", "partyAccount", "partyMfo", purpose)
      values (r.n, (r.v ->> 'day')::date, r.v ->> 'dir', (r.v ->> 'amount')::numeric,
              btrim(regexp_replace(btrim(coalesce(r.v ->> 'docNo', '')), '^(№|#)+[[:space:]]*', '')),
              btrim(coalesce(r.v ->> 'partyName', '')), app.fin_cp_digits(r.v ->> 'partyStir'),
              app.fin_cp_digits(r.v ->> 'partyAccount'), app.fin_cp_digits(r.v ->> 'partyMfo'),
              btrim(regexp_replace(coalesce(r.v ->> 'purpose', ''), '[[:space:]]+', ' ', 'g')));
  end loop;

  select min(day), max(day), coalesce(sum(amount) filter (where dir = 'in'), 0), coalesce(sum(amount) filter (where dir = 'out'), 0)
    into v_from, v_to, v_in, v_out from pg_temp.fin_bank_in;
  v_pf := coalesce(v_pf, v_from); v_pt := coalesce(v_pt, v_to);
  if v_pf > v_from or v_pt < v_to or v_pt > v_today then
    raise exception 'Fayldagi davr (% — %) qator sanalariga mos emas', v_pf, v_pt using errcode = '22023', hint = 'fin:bank_period';
  end if;

  -- Qoldiq tekshiruvi (butun fayl bo'yicha)
  if v_open is not null and v_close is not null then
    v_calc := v_open + v_in - v_out;
    v_bdiff := v_close - v_calc;
    v_bcheck := case when v_bdiff = 0 then 'ok' else 'mismatch' end;
  end if;

  perform pg_advisory_xact_lock(hashtext('iqror_bank:' || v_acc.id));

  -- Xesh: kalit + fayldagi bir xil qatorlarning tartib raqami
  update pg_temp.fin_bank_in i
     set key = app.fin_bank_key(i.day, i.dir, i.amount, i."docNo", i."partyAccount", i."partyStir", i.purpose);
  update pg_temp.fin_bank_in i
     set hash = encode(sha256(convert_to(i.key || '#' || x.ord, 'UTF8')), 'hex')
    from (select n, row_number() over (partition by key order by n) as ord from pg_temp.fin_bank_in) x
   where x.n = i.n;
  update pg_temp.fin_bank_in i
     set st = case when i.day < v_acc."startDate" then 'early'
                   when exists (select 1 from public.fin_bank_lines l where l."accountId" = v_acc.id and l.hash = i.hash) then 'dup'
                   else 'new' end;

  -- Kontragent: hisob raqami, bo'lmasa STIR bo'yicha — faqat bitta faol karta mos kelsa
  update pg_temp.fin_bank_in i
     set cp = coalesce(
           (select min(c.id) from public.fin_counterparties c where c.active and i."partyAccount" <> '' and c.account = i."partyAccount"
             having count(*) = 1),
           (select min(c.id) from public.fin_counterparties c where c.active and i."partyStir" <> '' and c.stir = i."partyStir"
             having count(*) = 1))
   where i.st = 'new';

  -- Qo'lda kiritilgan yozuvlar bilan solishtirish: yo'nalish va summa bir xil, sana ±3 kun; avval hujjat raqami mos kelgani,
  --   keyin sanasi yaqini; har yozuv faqat bitta qatorga (oldin yuklangan qatorlar band qilganlari — yo'q).
  if exists (select 1 from pg_temp.fin_bank_in where st = 'new') then
    if to_regclass('pg_temp.fin_bank_man') is null then
      create temp table fin_bank_man (src text, id text, dir text, day date, amount numeric, "docNo" text, label text, used boolean) on commit drop;
    end if;
    truncate pg_temp.fin_bank_man;
    insert into pg_temp.fin_bank_man
      select m.src, m.id, m.dir, m.day, m.amount, m."docNo", m.label, false
        from app.fin_bank_manual((select min(day) - 3 from pg_temp.fin_bank_in where st = 'new'),
                                 least((select max(day) + 3 from pg_temp.fin_bank_in where st = 'new'), v_today)) m
       where not exists (select 1 from public.fin_bank_lines l where l."manualRef" ->> 'src' = m.src and l."manualRef" ->> 'id' = m.id);
    for r in
      select i.n as ln, m.src, m.id, m.day, m.label
        from pg_temp.fin_bank_in i join pg_temp.fin_bank_man m
          on m.dir = i.dir and m.amount = i.amount and m.day between i.day - 3 and i.day + 3
       where i.st = 'new'
       order by (i."docNo" <> '' and lower(m."docNo") = lower(i."docNo")) desc, abs(m.day - i.day), i.n, m.day, m.id
    loop
      if exists (select 1 from pg_temp.fin_bank_in where n = r.ln and mref is not null)
         or exists (select 1 from pg_temp.fin_bank_man where src = r.src and id = r.id and used) then
        continue;
      end if;
      update pg_temp.fin_bank_in set mref = jsonb_build_object('src', r.src, 'id', r.id, 'day', r.day, 'label', r.label) where n = r.ln;
      update pg_temp.fin_bank_man set used = true where src = r.src and id = r.id;
    end loop;
  end if;

  select count(*) filter (where st = 'new'), count(*) filter (where st = 'dup'), count(*) filter (where st = 'early'),
         coalesce(sum(amount) filter (where st = 'new' and dir = 'in'), 0), coalesce(sum(amount) filter (where st = 'new' and dir = 'out'), 0)
    into v_cnt_new, v_cnt_dup, v_cnt_early, v_new_in, v_new_out from pg_temp.fin_bank_in;

  -- Zanjir: fayl kirish qoldig'i = boshlang'ich qoldiq + davr boshigacha yuklangan qatorlar
  if v_open is not null and v_acc."openingBalance" is not null and v_pf >= v_acc."startDate" then
    select v_acc."openingBalance" + coalesce(sum(case when l.dir = 'in' then l.amount else -l.amount end), 0) into v_cexp
      from public.fin_bank_lines l where l."accountId" = v_acc.id and l.day < v_pf;
    v_cdiff := v_open - v_cexp;
    v_ccheck := case when v_cdiff = 0 then 'ok' else 'gap' end;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('n', i.n, 'status', i.st, 'counterpartyId', i.cp,
                                               'counterpartyName', (select c.name from public.fin_counterparties c where c.id = i.cp),
                                               'manual', i.mref) order by i.n), '[]'::jsonb)
    into v_lines from pg_temp.fin_bank_in i;

  if not v_dry and v_cnt_new > 0 then
    if v_bcheck = 'mismatch' and not (v_ign and length(v_note) >= 5) then
      raise exception 'Qoldiq mos emas: kirish % + kirim % − chiqim % = %, faylda chiqish %', v_open, v_in, v_out, v_calc, v_close
        using errcode = '22023', hint = 'fin:bank_balance';
    end if;
    v_imp := 'bi_' || replace(gen_random_uuid()::text, '-', '');
    insert into public.fin_bank_imports (id, "accountId", "fileName", "fileHash", "periodFrom", "periodTo", opening, closing,
                                         "linesTotal", "linesNew", "linesDup", "linesEarly", "inSum", "outSum",
                                         "balanceCheck", "balanceDiff", "chainCheck", "chainDiff", note, "createdBy", "createdByName")
      values (v_imp, v_acc.id, v_fname, v_fhash, v_pf, v_pt, v_open, v_close, v_n, v_cnt_new, v_cnt_dup, v_cnt_early, v_new_in, v_new_out,
              v_bcheck, v_bdiff, v_ccheck, v_cdiff, v_note, app.uid(), v_who);
    insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "partyStir", "partyAccount",
                                       "partyMfo", purpose, "counterpartyId", hash, "manualRef")
      select 'bl_' || replace(gen_random_uuid()::text, '-', ''), v_acc.id, v_imp, i.day, i.dir, i.amount, i."docNo", i."partyName",
             i."partyStir", i."partyAccount", i."partyMfo", i.purpose, i.cp, i.hash, i.mref
        from pg_temp.fin_bank_in i where i.st = 'new' order by i.n;
  end if;

  return jsonb_build_object(
    'ok', true, 'dryRun', v_dry, 'importId', v_imp, 'accountId', v_acc.id,
    'periodFrom', v_pf, 'periodTo', v_pt,
    'counts', jsonb_build_object('total', v_n, 'new', v_cnt_new, 'dup', v_cnt_dup, 'early', v_cnt_early,
                                 'manual', (select count(*) from pg_temp.fin_bank_in where mref is not null),
                                 'counterparty', (select count(*) from pg_temp.fin_bank_in where cp is not null)),
    'inSum', v_in, 'outSum', v_out, 'newIn', v_new_in, 'newOut', v_new_out,
    'balance', jsonb_build_object('check', v_bcheck, 'opening', v_open, 'closing', v_close, 'calc', v_calc, 'diff', v_bdiff),
    'chain', jsonb_build_object('check', v_ccheck, 'expected', v_cexp, 'diff', v_cdiff),
    'lines', v_lines);
end $$;
revoke all on function public.fin_bank_import(jsonb) from public, anon;
grant execute on function public.fin_bank_import(jsonb) to authenticated;

-- ---------- O'qish ----------
create or replace function public.fin_bank_state() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  return jsonb_build_object(
    'canEditAccounts', app.is_admin() or app.is_accountant(),
    'today', app.fin_today(),
    'accounts', coalesce((
      select jsonb_agg(to_jsonb(a) || jsonb_build_object(
               'lineCount', s.cnt, 'firstDay', s.first_day, 'lastDay', s.last_day,
               'balance', case when a."openingBalance" is not null then a."openingBalance" + coalesce(s.net, 0) end)
             order by a.active desc, a.name, a.id)
        from public.fin_bank_accounts a
        left join lateral (select count(*) as cnt, min(l.day) as first_day, max(l.day) as last_day,
                                  sum(case when l.dir = 'in' then l.amount else -l.amount end) as net
                             from public.fin_bank_lines l where l."accountId" = a.id) s on true), '[]'::jsonb),
    'imports', coalesce((
      select jsonb_agg(to_jsonb(x) order by x."createdAt" desc)
        from (select i.* from public.fin_bank_imports i order by i."createdAt" desc, i.id limit 50) x), '[]'::jsonb));
end $$;
revoke all on function public.fin_bank_state() from public, anon;
grant execute on function public.fin_bank_state() to authenticated;

create or replace function public.fin_bank_lines(p_account text, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1096 then
    raise exception 'Davr noto''g''ri (3 yilgacha)' using errcode = '22023', hint = 'fin:period';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(l) || jsonb_build_object('counterpartyName', c.name) order by l.day, l."createdAt", l.id)
      from public.fin_bank_lines l left join public.fin_counterparties c on c.id = l."counterpartyId"
     where l."accountId" = p_account and l.day between p_from and p_to), '[]'::jsonb);
end $$;
revoke all on function public.fin_bank_lines(text, date, date) from public, anon;
grant execute on function public.fin_bank_lines(text, date, date) to authenticated;
