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
--       tasnif (F3.3) — quyida.
--   F3.3 — MOSLASHTIRISH VA TASNIFLASH (reliz 30). Reja: «Moslashtirish va tasniflash (35 namuna) + qo'lda moslashtirish ekrani»;
--     qabul mezoni: «Har satr moslashgan yoki izohlangan; ≥ 80 % avtomatik». 35 namunaviy to'lov maqsadi — rejaning yopiq ilovasida
--     (repozitoriyga kiritilmaydi), shuning uchun bu yerda faqat umumiy bank iboralari (tizim qoidalari); maktabga xos qoidalar
--     (tomon nomi, STIR, hisob raqami) — faqat bazada, ekrandan qo'shiladi.
--     public.fin_bank_rules — qoidalar: iboralar (to'lov maqsadi yoki tomon nomida), tomon STIR / hisob raqami, kontragent → statiya.
--     fin_bank_lines tasnifi: state open | auto (tizim tavsiyasi, tasdiqlanmagan) | done (tasdiqlangan); statiya; qo'lda kiritilgan
--       yozuvga bog'lanish (har yozuv — faqat bitta qatorga); tavsiya manbai (match | rule | history | manual); izoh.
--     Avtomatik tasnif (app.fin_bank_autorun): yuklashdan keyin — avval qo'lda kiritilgan yozuvga moslash, keyin foydalanuvchi qoidalari,
--       shu tomonning oldingi qarori, tizim qoidalari. Faqat tasniflaydi va bog'laydi — to'lov yoki xarajat hujjati YARATMAYDI.
--     RPC: fin_bank_line_set (qo'lda belgilash, qoida yaratish), fin_bank_confirm (tavsiyalarni tasdiqlash), fin_bank_auto (qayta
--       tasniflash), fin_bank_candidates (qatorga mos yozuvlar), fin_bank_rules / fin_bank_rule_save (qoidalar; Direktor yoki buxgalter).
--   Funksiyalar:
--     public.fin_bank_account_save(p) — hisob raqamini qo'shish / o'zgartirish (Direktor yoki buxgalter). Qatorlari bor hisobning
--       raqami va "startDate"i o'zgarmaydi (fin:bank_acc_locked). p.rev — bir vaqtda tahrirlash (fin:bank_acc_changed).
--     public.fin_bank_import(p) — ko'chirmani tekshirish (p.dryRun — oldindan ko'rish, hech narsa yozilmaydi) va yuklash. Kim: Direktor,
--       Moliya menejeri, buxgalter (fin:bank_rights). Qoldiq: kirish + kirim − chiqim = chiqish; mos kelmasa yuklash rad
--       (fin:bank_balance) — faqat p.ignoreBalance va sabab (p.note, 5+ belgi) bilan. Kelajak sanasi — rad (fin:bank_future);
--       5000 qatordan ko'p — rad (fin:bank_size); fayldagi hisob raqami boshqa — rad (fin:bank_acc_mismatch).
--     public.fin_bank_state() — hisoblar (qatorlar soni, oxirgi sana, hisoblangan qoldiq) va oxirgi 50 yuklash.
--     public.fin_bank_lines(hisob, dan, gacha) — qatorlar ro'yxati (3 yilgacha).
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2) (kassa moduli bilan birga).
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
-- F3.5 (FD-35, PR-39): hisob turi — bank (hisob-kitob hisobi, 5110) yoki korporativ karta (alohida karta hisobi, 5530). Kartaning
--   egasi (holder) — hisobdor xodim ('staff:<id>' / 'teachers:<id>'): kartadan sarf — unga avans (Dt 4230 Kt 5530), xarajat esa
--   chek bilan («Buxgalteriya» xarajat hujjati, usul — korporativ karta: Dt EX Kt 4230). Qoidalar — fin-card.sql.
alter table public.fin_bank_accounts add column if not exists kind text not null default 'bank' check (kind in ('bank', 'card'));
alter table public.fin_bank_accounts add column if not exists holder text check (holder is null or holder ~ '^(staff|teachers):.+$');
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'fin_bank_accounts_holder_chk') then
    alter table public.fin_bank_accounts add constraint fin_bank_accounts_holder_chk check ((kind = 'card') = (holder is not null));
  end if;
end $$;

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
  "createdAt"       timestamptz not null default now(),
  constraint fin_bank_lines_hash_uq unique ("accountId", hash)
);
create index if not exists fin_bank_lines_day_idx on public.fin_bank_lines ("accountId", day);
create index if not exists fin_bank_lines_import_idx on public.fin_bank_lines ("importId");

-- ---------- F3.3: moslashtirish va tasniflash ----------
-- Qoidalar: to'lov maqsadi / tomon nomidagi so'zlar (';' bilan ajratilgan iboralar — birortasi uchrasa), tomon STIR / hisob raqami
--   yoki kontragent sharti → statiya (IN / EX / OP) va ixtiyoriy kontragent. Tizim qoidalari (system) — umumiy bank iboralari,
--   faqat yoqish / o'chirish va navbat (priority) o'zgaradi; maktabga xos qoidalar (tomon nomi, STIR, hisob raqami) — faqat bazada.
create table if not exists public.fin_bank_rules (
  id                   text primary key,
  name                 text not null check (length(btrim(name)) between 2 and 100),
  dir                  text not null default 'any' check (dir in ('in', 'out', 'any')),
  words                text not null default '' check (length(words) <= 1000),
  "partyStir"          text not null default '' check ("partyStir" ~ '^([0-9]{9}|[0-9]{14})?$'),
  "partyAccount"       text not null default '' check ("partyAccount" ~ '^([0-9]{20})?$'),
  "counterpartyId"     text references public.fin_counterparties (id),
  "articleId"          text not null references public.fin_articles (id),
  "setCounterpartyId"  text references public.fin_counterparties (id),
  priority             int not null default 100 check (priority between 1 and 999),
  active               boolean not null default true,
  system               boolean not null default false,
  rev                  int not null default 0,
  "createdAt"          timestamptz not null default now(),
  "createdBy"          text,
  "updatedAt"          timestamptz,
  "updatedBy"          text,
  constraint fin_bank_rules_cond check (words <> '' or "partyStir" <> '' or "partyAccount" <> '' or "counterpartyId" is not null)
);

-- Qator tasnifi: state — open (tavsiya yo'q), auto (tizim tavsiya qildi, tasdiqlanmagan), done (tasdiqlangan / qo'lda belgilangan).
--   "articleId" — statiya; "linkSrc"/"linkId" — qo'lda kiritilgan yozuv (exp — xarajat hujjati, ko1 — KO-1 «Bankdan naqd», ko2 — KO-2
--   «Bankka topshirish», pay — bank orqali to'lov), har yozuv faqat bitta qatorga; "classSrc" — tavsiya manbai (match — yozuvga
--   moslash, rule — qoida, history — shu tomonning oldingi qarori, manual — qo'lda); note — izoh (EX-49 va OP-16 da majburiy).
alter table public.fin_bank_lines drop column if exists status;
alter table public.fin_bank_lines add column if not exists state text not null default 'open' check (state in ('open', 'auto', 'done'));
alter table public.fin_bank_lines add column if not exists "articleId" text references public.fin_articles (id);
alter table public.fin_bank_lines add column if not exists "linkSrc" text check ("linkSrc" in ('exp', 'ko1', 'ko2', 'pay'));
alter table public.fin_bank_lines add column if not exists "linkId" text;
alter table public.fin_bank_lines add column if not exists "classSrc" text check ("classSrc" in ('match', 'rule', 'history', 'manual'));
alter table public.fin_bank_lines add column if not exists "ruleId" text references public.fin_bank_rules (id);
alter table public.fin_bank_lines add column if not exists note text not null default '' check (length(note) <= 500);
alter table public.fin_bank_lines add column if not exists "decidedBy" text;
alter table public.fin_bank_lines add column if not exists "decidedByName" text not null default '';
alter table public.fin_bank_lines add column if not exists "decidedAt" timestamptz;
alter table public.fin_bank_lines add column if not exists rev int not null default 0;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'fin_bank_lines_class_chk') then
    alter table public.fin_bank_lines add constraint fin_bank_lines_class_chk check (
      ("linkSrc" is null) = ("linkId" is null)
      and (state = 'open') = ("articleId" is null and "linkSrc" is null)
      and (state = 'done') = ("decidedAt" is not null));
  end if;
end $$;
create unique index if not exists fin_bank_lines_link_uq on public.fin_bank_lines ("linkSrc", "linkId") where "linkSrc" is not null;
create index if not exists fin_bank_lines_open_idx on public.fin_bank_lines ("accountId", state) where state <> 'done';
create index if not exists fin_bank_lines_cp_idx on public.fin_bank_lines ("counterpartyId", dir) where state = 'done';

-- ---------- RLS: faqat o'qish (Direktor, Moliya menejeri, buxgalter); yozish — faqat RPC ----------
do $$ declare t text; begin
  foreach t in array array['fin_bank_accounts', 'fin_bank_imports', 'fin_bank_lines', 'fin_bank_rules'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t || '_sel', t);
    execute format('create policy %I on public.%I for select using (app.is_admin() or app.fin_list2())', t || '_sel', t);
  end loop;
end $$;

select app.chlog_attach('fin_bank_accounts', 'account,mfo,bankName,name,startDate,openingBalance,active,kind,holder');
select app.chlog_attach('fin_bank_rules', 'name,dir,words,partyStir,partyAccount,counterpartyId,articleId,setCounterpartyId,priority,active');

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

-- F3.5: korporativ karta hisobi uchun qo'lda kiritilgan yozuvlar — karta cheklari: «Buxgalteriya» xarajat hujjati, usuli korporativ
--   karta (o'tkazilgan). Karta qatoriga biriktirilsa — sarf hisobot qilingan (avans hisoboti o'rnida), qator statiyasi OP-06 qoladi.
create or replace function app.fin_card_manual(p_from date, p_to date)
returns table(src text, id text, dir text, day date, amount numeric, "docNo" text, label text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select 'exp', d.id, 'out', d.date, d.amount, d."docNo",
         'Karta cheki' || case when d."docNo" <> '' then ' №' || d."docNo" else '' end || case when d."partyName" <> '' then ' — ' || d."partyName" else '' end
    from public.fin_exp_docs d
   where d.origin = 'form' and d.method = 'card' and d.status = 'posted' and d.date between p_from and p_to
$$;
revoke all on function app.fin_card_manual(date, date) from public, anon, authenticated;

-- Hisob turiga qarab qo'lda kiritilgan yozuvlar: bank hisobi — app.fin_bank_manual, korporativ karta — app.fin_card_manual.
create or replace function app.fin_acc_manual(p_acc text, p_from date, p_to date)
returns table(src text, id text, dir text, day date, amount numeric, "docNo" text, label text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select m.* from app.fin_bank_manual(p_from, p_to) m
   where coalesce((select a.kind from public.fin_bank_accounts a where a.id = p_acc), 'bank') <> 'card'
  union all
  select m.* from app.fin_card_manual(p_from, p_to) m
   where (select a.kind from public.fin_bank_accounts a where a.id = p_acc) = 'card'
$$;
revoke all on function app.fin_acc_manual(text, date, date) from public, anon, authenticated;

-- F3.5: korporativ karta qatoriga tanlanadigan statiya («Karta xarajat emas»): chiqim — OP-06 (hisobdor sarfi, Dt 4230 Kt 5530),
--   OP-04 (kartadan o'z hisobiga qaytarish), EX-40 (bank xizmati / karta komissiyasi — haqiqiy xarajat); kirim — OP-04 (kartani
--   to'ldirish, Dt 5530 Kt 5110), OP-06 (sotuvchi qaytargan pul — hisobdor qoldig'i kamayadi). Boshqa EX / IN — yo'q.
create or replace function app.fin_card_art_ok(p_art text, p_dir text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select case p_dir when 'out' then coalesce(p_art, '') in ('OP-06', 'OP-04', 'EX-40')
                    when 'in' then coalesce(p_art, '') in ('OP-04', 'OP-06') else false end
$$;
revoke all on function app.fin_card_art_ok(text, text) from public, anon, authenticated;

-- ---------- F3.3: tasniflash yordamchilari ----------
-- Matnni solishtirish uchun: kichik harf, tutuq belgilari bitta ('), bo'shliqlar bitta.
create or replace function app.fin_bank_norm(p text) returns text
language sql immutable set search_path = public, app, pg_temp as $$
  select btrim(regexp_replace(lower(translate(coalesce(p, ''), 'ʻʼ’‘`´', '''''''''''''')), '[[:space:]]+', ' ', 'g'))
$$;
revoke all on function app.fin_bank_norm(text) from public, anon, authenticated;

-- Iboralardan birortasi matnda bormi (bo'sh ro'yxat — shart yo'q).
create or replace function app.fin_bank_words_hit(p_words text, p_text text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(p_words, '') = ''
      or exists (select 1 from unnest(string_to_array(p_words, ';')) w where btrim(w) <> '' and position(btrim(w) in coalesce(p_text, '')) > 0)
$$;
revoke all on function app.fin_bank_words_hit(text, text) from public, anon, authenticated;

-- Statiya turi qator yo'nalishiga mosmi: kirim — IN yoki OP, chiqim — EX yoki OP.
create or replace function app.fin_bank_art_fits(p_kind text, p_dir text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select case p_dir when 'in' then p_kind in ('IN', 'OP') when 'out' then p_kind in ('EX', 'OP') else p_kind = 'OP' end
$$;
revoke all on function app.fin_bank_art_fits(text, text) from public, anon, authenticated;

-- Qo'lda kiritilgan yozuvdan statiya: KO-1 bankdan naqd — OP-01, KO-2 bankka topshirish — OP-02, bank to'lovi — IN-01,
--   xarajat hujjati — hujjatdagi statiya (bir nechta turli statiya bo'lsa — null: tasnif hujjat bo'yicha); F3.5: karta cheki
--   (usuli korporativ karta) — OP-06: karta qatori xarajat emas, chek — hisobdor sarfining hisoboti.
create or replace function app.fin_bank_link_article(p_src text, p_id text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case p_src when 'ko1' then 'OP-01' when 'ko2' then 'OP-02' when 'pay' then 'IN-01'
                    when 'exp' then (select case when min(d.method) = 'card' then 'OP-06'
                                                 when count(distinct e.v ->> 'articleId') = 1 then min(e.v ->> 'articleId') end
                                       from public.fin_exp_docs d, jsonb_array_elements(d.lines) e(v) where d.id = p_id) end
$$;
revoke all on function app.fin_bank_link_article(text, text) from public, anon, authenticated;

-- Tavsiya: 1) foydalanuvchi qoidalari (navbat bo'yicha), 2) shu tomonning oxirgi tasdiqlangan qarori (kontragent, tomon hisob raqami
--   yoki STIR; OP-16 «aniqlanmagan» — namuna emas), 3) tizim qoidalari. Statiya yo'nalishga mos kelmasa — qoida o'tkazib yuboriladi.
create or replace function app.fin_bank_suggest(p_dir text, p_purpose text, p_party text, p_stir text, p_acc text, p_cp text, p_skip text default null)
returns table("articleId" text, "ruleId" text, "counterpartyId" text, src text)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_txt text := app.fin_bank_norm(coalesce(p_purpose, '') || ' ' || coalesce(p_party, '')); r record; v_sys boolean;
begin
  foreach v_sys in array array[false, true] loop
    if v_sys then
      select l."articleId" as aid into r
        from public.fin_bank_lines l
       where l.state = 'done' and l."articleId" is not null and l."articleId" <> 'OP-16' and l.dir = p_dir and l.id is distinct from p_skip
         and ((p_cp is not null and l."counterpartyId" = p_cp) or (coalesce(p_acc, '') <> '' and l."partyAccount" = p_acc)
              or (coalesce(p_stir, '') <> '' and l."partyStir" = p_stir))
       order by l."decidedAt" desc, l.id limit 1;
      if found then
        return query select r.aid, null::text, p_cp, 'history'::text;
        return;
      end if;
    end if;
    select x.id, x."articleId", x."setCounterpartyId" into r
      from public.fin_bank_rules x join public.fin_articles a on a.id = x."articleId" and a.active
     where x.active and x.system = v_sys and x.dir in (p_dir, 'any') and app.fin_bank_art_fits(a.kind, p_dir)
       and (x."partyStir" = '' or x."partyStir" = coalesce(p_stir, ''))
       and (x."partyAccount" = '' or x."partyAccount" = coalesce(p_acc, ''))
       and (x."counterpartyId" is null or x."counterpartyId" = p_cp)
       and app.fin_bank_words_hit(x.words, v_txt)
     order by x.priority, x.id limit 1;
    if found then
      return query select r."articleId", r.id, coalesce(p_cp, r."setCounterpartyId"), 'rule'::text;
      return;
    end if;
  end loop;
end $$;
revoke all on function app.fin_bank_suggest(text, text, text, text, text, text, text) from public, anon, authenticated;

-- Tasdiqlanmagan qatorlarni qayta tasniflash (hisob bo'yicha; ixtiyoriy — bitta yuklash yoki bitta qator): avval qo'lda kiritilgan
--   yozuvlarga moslash (yo'nalish va summa teng, ±3 kun; yuklashdagi taklif, keyin hujjat №, keyin sana yaqini; birma-bir; boshqa
--   qator band qilgan yozuv — yo'q), keyin qoidalar va oldingi qarorlar. Tasdiqlangan (done) qatorlarga tegilmaydi.
--   F3.5: korporativ karta hisobida yozuvlar — karta cheklari (app.fin_card_manual), tavsiya — faqat karta statiyasi
--   (app.fin_card_art_ok), mos kelmasa chiqim — OP-06 (hisobdor sarfi), kirim — OP-04 (to'ldirish).
create or replace function app.fin_bank_autorun(p_acc text, p_import text default null, p_line text default null) returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare r record; s record; v_from date; v_to date;
  v_card boolean := coalesce((select a.kind = 'card' from public.fin_bank_accounts a where a.id = p_acc), false);
begin
  update public.fin_bank_lines l
     set state = 'open', "articleId" = null, "linkSrc" = null, "linkId" = null, "classSrc" = null, "ruleId" = null, rev = l.rev + 1
   where l."accountId" = p_acc and l.state = 'auto'
     and (p_import is null or l."importId" = p_import) and (p_line is null or l.id = p_line);

  select min(l.day) - 3, max(l.day) + 3 into v_from, v_to
    from public.fin_bank_lines l
   where l."accountId" = p_acc and l.state = 'open' and (p_import is null or l."importId" = p_import) and (p_line is null or l.id = p_line);
  if v_from is null then return; end if;

  if to_regclass('pg_temp.fin_bank_cand') is null then
    create temp table fin_bank_cand (src text, id text, dir text, day date, amount numeric, "docNo" text, used boolean) on commit drop;
  end if;
  truncate pg_temp.fin_bank_cand;
  insert into pg_temp.fin_bank_cand
    select m.src, m.id, m.dir, m.day, m.amount, m."docNo", false
      from app.fin_acc_manual(p_acc, v_from, least(v_to, app.fin_today())) m
     where not exists (select 1 from public.fin_bank_lines l where l."linkSrc" = m.src and l."linkId" = m.id);

  for r in
    select l.id as lid, c.src, c.id as cid
      from public.fin_bank_lines l join pg_temp.fin_bank_cand c
        on c.dir = l.dir and c.amount = l.amount and c.day between l.day - 3 and l.day + 3
     where l."accountId" = p_acc and l.state = 'open' and (p_import is null or l."importId" = p_import) and (p_line is null or l.id = p_line)
     order by (coalesce(l."manualRef" ->> 'src', '') = c.src and coalesce(l."manualRef" ->> 'id', '') = c.id) desc,
              (l."docNo" <> '' and lower(c."docNo") = lower(l."docNo")) desc, abs(c.day - l.day), l.day, l.id, c.day, c.id
  loop
    if exists (select 1 from public.fin_bank_lines where id = r.lid and "linkSrc" is not null)
       or exists (select 1 from pg_temp.fin_bank_cand where src = r.src and id = r.cid and used) then
      continue;
    end if;
    update public.fin_bank_lines l
       set "linkSrc" = r.src, "linkId" = r.cid, "articleId" = app.fin_bank_link_article(r.src, r.cid), "classSrc" = 'match', state = 'auto',
           "counterpartyId" = coalesce(l."counterpartyId",
                                       case when r.src = 'exp' then (select d."counterpartyId" from public.fin_exp_docs d where d.id = r.cid) end)
     where l.id = r.lid;
    update pg_temp.fin_bank_cand set used = true where src = r.src and id = r.cid;
  end loop;

  for r in
    select l.* from public.fin_bank_lines l
     where l."accountId" = p_acc and l.state = 'open' and (p_import is null or l."importId" = p_import) and (p_line is null or l.id = p_line)
     order by l.day, l.id
  loop
    select * into s from app.fin_bank_suggest(r.dir, r.purpose, r."partyName", r."partyStir", r."partyAccount", r."counterpartyId", r.id);
    -- F3.5: korporativ kartada faqat karta statiyalari; boshqa tavsiya (masalan, do'kon nomidan EX) — o'rniga chiqim OP-06, kirim OP-04
    if v_card and not app.fin_card_art_ok(s."articleId", r.dir) then
      update public.fin_bank_lines l
         set "articleId" = case when r.dir = 'out' then 'OP-06' else 'OP-04' end, "ruleId" = null, "classSrc" = 'rule', state = 'auto'
       where l.id = r.id;
    elsif s."articleId" is not null then
      update public.fin_bank_lines l
         set "articleId" = s."articleId", "ruleId" = s."ruleId", "classSrc" = s.src, state = 'auto',
             "counterpartyId" = coalesce(l."counterpartyId", s."counterpartyId")
       where l.id = r.id;
    end if;
  end loop;
end $$;
revoke all on function app.fin_bank_autorun(text, text, text) from public, anon, authenticated;

-- Qator — mijozga (statiya, yozuv, kontragent va qoida nomlari bilan).
create or replace function app.fin_bank_line_json(p_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select to_jsonb(l) || jsonb_build_object(
           'counterpartyName', c.name, 'articleName', a."nameUz", 'articleKind', a.kind,
           'needsNote', coalesce(a."needsNote", false) or l."articleId" = 'OP-16',
           'ruleName', r.name,
           'linkLabel', (select m.label from app.fin_acc_manual(l."accountId", l.day - 30, l.day + 30) m where m.src = l."linkSrc" and m.id = l."linkId"))
    from public.fin_bank_lines l
    left join public.fin_counterparties c on c.id = l."counterpartyId"
    left join public.fin_articles a on a.id = l."articleId"
    left join public.fin_bank_rules r on r.id = l."ruleId"
   where l.id = p_id
$$;
revoke all on function app.fin_bank_line_json(text) from public, anon, authenticated;

-- ---------- F3.3: tizim qoidalari (umumiy bank iboralari; maktabga xos ism, STIR, hisob raqami yo'q) ----------
--   Takror ishga tushirilganda iboralar, nom va statiya yangilanadi; yoqilgan / o'chirilgani va navbati — foydalanuvchiniki qoladi.
insert into public.fin_bank_rules (id, name, dir, words, "articleId", priority, system) values
  ('sys_out_fee',      'Bank komissiyasi va hisob xizmati', 'out', 'komissiya;комиссия;hisob raqamiga xizmat;обслуживание счета;за ведение счета;за обслуживание;rko uchun;рко;bank xizmati;банковские услуги', 'EX-40', 501, true),
  ('sys_out_acq_fee',  'Ekvayring komissiyasi', 'out', 'ekvayring komissiya;эквайринг;эквайер;ekvayr', 'EX-41', 502, true),
  ('sys_out_cash',     'Bankdan naqd olish', 'out', 'naqd pul;наличн;pul cheki;денежный чек;kassaga', 'OP-01', 505, true),
  ('sys_out_salary',   'Ish haqi kartaga', 'out', 'ish haqi;иш ҳақи;иш хаки;заработн;зарплат;oylik maosh;ойлик маош;plastik kartaga;пластиковые карт', 'OP-09', 520, true),
  ('sys_out_pit',      'JShDS va INPS', 'out', 'jshds;жшдс;ндфл;jismoniy shaxslardan olinadigan daromad;daromad solig;inps;инпс;shaxsiy jamg''arib;индивидуальн накопит', 'OP-12', 530, true),
  ('sys_out_soc',      'Ijtimoiy soliq', 'out', 'ijtimoiy soliq;ижтимоий солиқ;социальный налог;соц. налог;соцналог', 'OP-13', 531, true),
  ('sys_out_tax',      'Boshqa soliqlar', 'out', 'qqs;ққс;ндс;mol-mulk solig;налог на имущ;yer solig;земельн;foyda solig;налог на прибыль;aylanmadan olinadigan;налог с оборота;soliq;солиқ;налог', 'OP-14', 539, true),
  ('sys_out_own',      'O''z hisoblari va korporativ karta', 'out', 'o''z hisob;собственн счет;korporativ kart;корпоративн карт;kartani to''ldirish;пополнение карт;пополнение корпоратив', 'OP-04', 550, true),
  ('sys_out_loan',     'Qarz qaytarish / berish', 'out', 'qarz;заем;займ;заём;ssuda;ссуда', 'OP-19', 555, true),
  ('sys_out_refund',   'Ota-onaga qaytarish', 'out', 'qaytar;возврат', 'OP-15', 560, true),
  ('sys_out_rent',     'Bino ijarasi', 'out', 'ijara;ижара;аренд', 'EX-10', 600, true),
  ('sys_out_power',    'Elektr energiyasi', 'out', 'elektr energiya;elektr ta''minot;hududiy elektr;электроэнерг;электр энергия;электр таъминот', 'EX-11', 601, true),
  ('sys_out_gas',      'Gaz va isitish', 'out', 'tabiiy gaz;gaz uchun;hududgaz;худудгаз;ҳудудгаз;природный газ;за газ;issiqlik;отоплен;теплоснаб', 'EX-12', 602, true),
  ('sys_out_water',    'Suv, kanalizatsiya, chiqindi', 'out', 'ichimlik suv;suv ta''minot;suvoqova;водоснаб;водоканал;kanalizatsiya;канализац;chiqindi;вывоз мусора;мусор', 'EX-13', 603, true),
  ('sys_out_net',      'Internet va telefon', 'out', 'internet;интернет;uztelecom;узтелеком;aloqa xizmat;услуги связи;mobil aloqa;сотовая связь', 'EX-14', 604, true),
  ('sys_out_guard',    'Qo''riqlash', 'out', 'qo''riqlash;охран', 'EX-17', 605, true),
  ('sys_out_food',     'Oziq-ovqat', 'out', 'oziq-ovqat;oziq ovqat;озиқ-овқат;продукты питания;продовольств', 'EX-20', 606, true),
  ('sys_out_bus',      'O''quvchilar avtobusi', 'out', 'avtobus;автобус;tashish xizmat;перевозк', 'EX-22', 607, true),
  ('sys_out_books',    'Darsliklar va kitoblar', 'out', 'darslik;kitob;учебник;книг', 'EX-25', 608, true),
  ('sys_out_office',   'Kanselyariya va chop etish', 'out', 'kanselyar;канцел;chop etish;полиграф;печать', 'EX-32', 609, true),
  ('sys_out_soft',     'Dasturiy ta''minot, xosting, ERI', 'out', 'dasturiy;программн;xosting;хостинг;litsenziya kaliti;eri kalit;эцп;домен', 'EX-33', 610, true),
  ('sys_out_lic',      'Litsenziya va davlat boji', 'out', 'davlat boj;госпошлин;litsenziya;лиценз;ruxsatnoma', 'EX-36', 611, true),
  ('sys_out_ad',       'Reklama', 'out', 'reklama;реклам', 'EX-38', 612, true),
  ('sys_out_fine',     'Jarima va penya', 'out', 'jarima;штраф;penya;пеня;пени', 'EX-43', 613, true),
  ('sys_in_cash',      'Bankka naqd topshirish', 'in', 'naqd pul;наличн;inkassa;инкасс;взнос налич;topshirilgan tushum;сдача выручки', 'OP-02', 505, true),
  ('sys_in_acq',       'Ekvayring / Click / Uzum hisob-kitobi', 'in', 'click;payme;uzum;apelsin;paynet;эквайр;ekvayr;terminal;терминал;humo;uzcard', 'OP-03', 510, true),
  ('sys_in_taxback',   'Soliq qaytimi', 'in', 'soliq qaytar;qaytarilgan soliq;возврат налог;возврат излишне', 'OP-14', 515, true),
  ('sys_in_tuition',   'O''quv haqi (bank o''tkazmasi)', 'in', 'o''qish uchun;o''qish to''lov;o''quv;ta''lim;таълим;shartnoma;kontrakt;контракт;за обучение;обучени;за учебу;ўқиш', 'IN-01', 530, true),
  ('sys_in_loan',      'Qarz olish / qaytib kelishi', 'in', 'qarz;заем;займ;заём;ssuda;ссуда', 'OP-19', 570, true),
  ('sys_in_capital',   'Ustav kapitaliga hissa', 'in', 'ustav;уставн', 'OP-20', 575, true),
  ('sys_in_return',    'Yetkazib beruvchidan qaytgan pul', 'in', 'qaytar;возврат', 'OP-17', 580, true)
on conflict (id) do update set name = excluded.name, dir = excluded.dir, words = excluded.words, "articleId" = excluded."articleId", system = true
 where public.fin_bank_rules.system;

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
  v_kind   text; v_holder text;
begin
  if not (app.is_admin() or app.is_accountant()) then
    raise exception 'Ruxsat yo''q: bank hisob raqamini buxgalter yoki Direktor kiritadi' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'So''rov noto''g''ri' using errcode = '22023', hint = 'fin:bank_bad'; end if;
  -- F3.5: tur (bank / card) va karta egasi. Tahrirda «kind» berilmasa (eski sahifa) — avvalgi tur va egasi qoladi.
  if v_id is not null and not (p ? 'kind') then
    select a.kind, a.holder into v_kind, v_holder from public.fin_bank_accounts a where a.id = v_id;
  else
    v_kind := coalesce(nullif(btrim(coalesce(p ->> 'kind', '')), ''), 'bank');
    v_holder := nullif(btrim(coalesce(p ->> 'holder', '')), '');
  end if;
  if v_kind is not null and v_kind not in ('bank', 'card') then
    raise exception 'Hisob turi noto''g''ri (bank hisobi yoki korporativ karta)' using errcode = '22023', hint = 'fin:bank_kind';
  end if;
  if v_kind = 'card' then
    if v_holder is null then
      raise exception 'Korporativ karta egasini — hisobdor xodimni tanlang' using errcode = '22023', hint = 'fin:card_holder';
    end if;
    begin
      perform app.kassa_party('employee', v_holder, null);
    exception when others then
      raise exception 'Karta egasi topilmadi (xodimlar yoki o''qituvchilar ro''yxatidan tanlang)' using errcode = '22023', hint = 'fin:card_holder';
    end;
  else
    v_holder := null;
  end if;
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
         and v_cur."openingBalance" is not distinct from v_open and v_cur.kind = v_kind and v_cur.holder is not distinct from v_holder then
        return to_jsonb(v_cur) || jsonb_build_object('ok', true, 'dup', true);   -- javob yo'qolib qayta yuborilgan
      end if;
      raise exception 'Bu hisob raqami allaqachon kiritilgan' using errcode = '23505', hint = 'fin:bank_acc_dup';
    end if;
    if v_kind = 'card' and app.kassa_emp_left(v_holder) then
      raise exception 'Ishdan ketgan xodimga korporativ karta biriktirilmaydi' using errcode = '22023', hint = 'fin:card_holder_left';
    end if;
    v_id := 'ba_' || replace(gen_random_uuid()::text, '-', '');
    insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", "openingBalance", active, kind, holder, "createdBy")
      values (v_id, v_acc, v_mfo, v_bank, v_name, v_start, v_open, coalesce(v_active, true), v_kind, v_holder, app.uid());
    return (select to_jsonb(a) from public.fin_bank_accounts a where a.id = v_id) || jsonb_build_object('ok', true, 'dup', false);
  end if;

  select * into v_cur from public.fin_bank_accounts a where a.id = v_id for update;
  if not found then raise exception 'Bank hisobi topilmadi' using errcode = 'P0002', hint = 'fin:bank_acc_missing'; end if;
  v_rev := case when jsonb_typeof(p -> 'rev') = 'number' then (p ->> 'rev')::int end;
  if v_rev is distinct from v_cur.rev then
    if v_cur.account = v_acc and v_cur.mfo = v_mfo and v_cur.name = v_name and v_cur."bankName" = v_bank and v_cur."startDate" = v_start
       and v_cur."openingBalance" is not distinct from v_open and v_cur.active = coalesce(v_active, v_cur.active)
       and v_cur.kind = v_kind and v_cur.holder is not distinct from v_holder then
      return to_jsonb(v_cur) || jsonb_build_object('ok', true, 'dup', true);
    end if;
    raise exception 'Hisobni shu orada boshqa birov o''zgartirdi — oynani yangilab qayta urinib ko''ring' using errcode = '40001', hint = 'fin:bank_acc_changed';
  end if;
  select exists (select 1 from public.fin_bank_lines l where l."accountId" = v_id) into v_has;
  if v_has and (v_cur.account <> v_acc or v_cur."startDate" <> v_start or v_cur.kind <> v_kind or v_cur.holder is distinct from v_holder) then
    raise exception 'Ko''chirma yuklangan hisobning raqami, boshlanish sanasi, turi va karta egasi o''zgarmaydi' using errcode = '22023', hint = 'fin:bank_acc_locked';
  end if;
  if v_kind = 'card' and v_cur.holder is distinct from v_holder and app.kassa_emp_left(v_holder) then
    raise exception 'Ishdan ketgan xodimga korporativ karta biriktirilmaydi' using errcode = '22023', hint = 'fin:card_holder_left';
  end if;
  if v_cur.account <> v_acc and exists (select 1 from public.fin_bank_accounts a where a.account = v_acc and a.id <> v_id) then
    raise exception 'Bu hisob raqami allaqachon kiritilgan' using errcode = '23505', hint = 'fin:bank_acc_dup';
  end if;
  update public.fin_bank_accounts
     set account = v_acc, mfo = v_mfo, "bankName" = v_bank, name = v_name, "startDate" = v_start, "openingBalance" = v_open,
         active = coalesce(v_active, active), kind = v_kind, holder = v_holder, rev = rev + 1, "updatedAt" = now(), "updatedBy" = app.uid()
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
        from app.fin_acc_manual(v_acc.id, (select min(day) - 3 from pg_temp.fin_bank_in where st = 'new'),
                                least((select max(day) + 3 from pg_temp.fin_bank_in where st = 'new'), v_today)) m
       where not exists (select 1 from public.fin_bank_lines l
                          where (l."manualRef" ->> 'src' = m.src and l."manualRef" ->> 'id' = m.id) or (l."linkSrc" = m.src and l."linkId" = m.id));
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
                                               'manual', i.mref,
                                               'suggest', case when i.st = 'new' then (
                                                 select jsonb_build_object('articleId', x.aid, 'articleName', a."nameUz", 'src', x.src)
                                                   from (select case when i.mref is not null then app.fin_bank_link_article(i.mref ->> 'src', i.mref ->> 'id') end as aid,
                                                                'match' as src, 1 as ord
                                                         union all
                                                         select g."articleId", g.src, 2
                                                           from app.fin_bank_suggest(i.dir, i.purpose, i."partyName", i."partyStir", i."partyAccount", i.cp) g) x
                                                   join public.fin_articles a on a.id = x.aid
                                                  order by x.ord limit 1) end) order by i.n), '[]'::jsonb)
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
    perform app.fin_bank_autorun(v_acc.id, v_imp);
  end if;

  return jsonb_build_object(
    'ok', true, 'dryRun', v_dry, 'importId', v_imp, 'accountId', v_acc.id,
    'periodFrom', v_pf, 'periodTo', v_pt,
    'counts', jsonb_build_object('total', v_n, 'new', v_cnt_new, 'dup', v_cnt_dup, 'early', v_cnt_early,
                                 'manual', (select count(*) from pg_temp.fin_bank_in where mref is not null),
                                 'counterparty', (select count(*) from pg_temp.fin_bank_in where cp is not null),
                                 'auto', (select count(*) from public.fin_bank_lines l where v_imp is not null and l."importId" = v_imp and l.state = 'auto')),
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
               'holderName', case when a.holder is not null then app.kassa_party_label('employee', a.holder) end,
               'lineCount', s.cnt, 'firstDay', s.first_day, 'lastDay', s.last_day,
               'open', s.n_open, 'auto', s.n_auto, 'done', s.n_done,
               'autoRate', case when s.n_done > 0 then round(100.0 * s.n_done_auto / s.n_done) end,
               'balance', case when a."openingBalance" is not null then a."openingBalance" + coalesce(s.net, 0) end)
             order by a.active desc, a.name, a.id)
        from public.fin_bank_accounts a
        left join lateral (select count(*) as cnt, min(l.day) as first_day, max(l.day) as last_day,
                                  sum(case when l.dir = 'in' then l.amount else -l.amount end) as net,
                                  count(*) filter (where l.state = 'open') as n_open, count(*) filter (where l.state = 'auto') as n_auto,
                                  count(*) filter (where l.state = 'done') as n_done,
                                  count(*) filter (where l.state = 'done' and l."classSrc" <> 'manual') as n_done_auto
                             from public.fin_bank_lines l where l."accountId" = a.id) s on true), '[]'::jsonb),
    'canEditRules', app.is_admin() or app.is_accountant(),
    -- F3.5: karta egasini tanlash uchun xodimlar (hisob kirituvchiga; ketganlar — yo'q)
    'people', case when app.is_admin() or app.is_accountant() then coalesce((
      select jsonb_agg(jsonb_build_object('id', x.ref, 'name', x.name) order by x.name, x.ref)
        from (select 'teachers:' || t.id as ref, t.name from public.teachers t
              union all select 'staff:' || s.id, s.name from public.staff s) x
       where coalesce(btrim(x.name), '') <> '' and not app.kassa_emp_left(x.ref)), '[]'::jsonb) else '[]'::jsonb end,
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
    select jsonb_agg(to_jsonb(l) || jsonb_build_object(
             'counterpartyName', c.name, 'articleName', a."nameUz", 'articleKind', a.kind,
             'needsNote', coalesce(a."needsNote", false) or l."articleId" = 'OP-16', 'ruleName', r.name, 'linkLabel', m.label)
             order by l.day, l."createdAt", l.id)
      from public.fin_bank_lines l
      left join public.fin_counterparties c on c.id = l."counterpartyId"
      left join public.fin_articles a on a.id = l."articleId"
      left join public.fin_bank_rules r on r.id = l."ruleId"
      left join app.fin_acc_manual(p_account, p_from - 30, p_to + 30) m on m.src = l."linkSrc" and m.id = l."linkId"
     where l."accountId" = p_account and l.day between p_from and p_to), '[]'::jsonb);
end $$;
revoke all on function public.fin_bank_lines(text, date, date) from public, anon;
grant execute on function public.fin_bank_lines(text, date, date) to authenticated;
-- ---------- F3.3: moslashtirish va tasniflash RPC'lari ----------
-- Qatorni belgilash. p = { id, rev, articleId, linkSrc, linkId, counterpartyId (kalit bo'lsa — o'rnatiladi, bo'sh — olib tashlanadi),
--   note, reset (true — qaror bekor, tizim qayta tavsiya qiladi), makeRule (true — shu tomon uchun qoida: kontragent, bo'lmasa
--   tomon hisob raqami yoki STIR → shu statiya; Direktor yoki buxgalter) }. Kim: Direktor, Moliya menejeri, buxgalter.
create or replace function public.fin_bank_line_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_l public.fin_bank_lines%rowtype; v_art public.fin_articles%rowtype; v_aid text; v_src text; v_lid text;
  v_cp text; v_note text; v_m record; v_other public.fin_bank_lines%rowtype; v_csrc text; v_rule text; v_rid text;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  if jsonb_typeof(p) is distinct from 'object' or coalesce(p ->> 'id', '') = '' then
    raise exception 'Qator ko''rsatilmagan' using errcode = '22023', hint = 'fin:bank_line_missing';
  end if;
  select * into v_l from public.fin_bank_lines where id = p ->> 'id';
  if not found then
    raise exception 'Qator topilmadi' using errcode = 'P0002', hint = 'fin:bank_line_missing';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_bank:' || v_l."accountId"));
  select * into v_l from public.fin_bank_lines where id = v_l.id for update;
  if p ? 'rev' and (p ->> 'rev') is distinct from v_l.rev::text then
    raise exception 'Qatorni boshqa foydalanuvchi yoki tizim o''zgartirdi — ro''yxatni yangilang' using errcode = '40001', hint = 'fin:bank_line_changed';
  end if;

  if coalesce((p ->> 'reset')::boolean, false) then
    update public.fin_bank_lines
       set state = 'open', "articleId" = null, "linkSrc" = null, "linkId" = null, "classSrc" = null, "ruleId" = null, note = '',
           "decidedBy" = null, "decidedByName" = '', "decidedAt" = null, rev = rev + 1
     where id = v_l.id;
    perform app.fin_bank_autorun(v_l."accountId", null, v_l.id);
    return jsonb_build_object('ok', true, 'line', app.fin_bank_line_json(v_l.id));
  end if;

  v_aid := nullif(btrim(coalesce(p ->> 'articleId', '')), '');
  v_src := nullif(btrim(coalesce(p ->> 'linkSrc', '')), '');
  v_lid := nullif(btrim(coalesce(p ->> 'linkId', '')), '');
  v_cp := case when p ? 'counterpartyId' then nullif(btrim(coalesce(p ->> 'counterpartyId', '')), '') else v_l."counterpartyId" end;
  v_note := btrim(regexp_replace(coalesce(p ->> 'note', ''), '[[:space:]]+', ' ', 'g'));
  if length(v_note) > 500 then
    raise exception 'Izoh 500 belgidan uzun' using errcode = '22023', hint = 'fin:bank_note';
  end if;
  if (v_src is null) <> (v_lid is null) or (v_src is not null and v_src not in ('exp', 'ko1', 'ko2', 'pay')) then
    raise exception 'Qo''lda kiritilgan yozuv noto''g''ri ko''rsatilgan' using errcode = '22023', hint = 'fin:bank_link';
  end if;
  if v_aid is null and v_src is null then
    raise exception 'Statiyani yoki qo''lda kiritilgan yozuvni tanlang' using errcode = '22023', hint = 'fin:bank_class_empty';
  end if;

  if v_src is not null then
    select m.* into v_m from app.fin_acc_manual(v_l."accountId", v_l.day - 30, v_l.day + 30) m where m.src = v_src and m.id = v_lid;
    if not found then
      raise exception 'Yozuv topilmadi (yoki sanasi qatordan 30 kundan uzoq)' using errcode = '22023', hint = 'fin:bank_link_missing';
    end if;
    if v_m.dir <> v_l.dir or v_m.amount <> v_l.amount then
      raise exception 'Yozuv summasi yoki yo''nalishi qatorga mos emas' using errcode = '22023', hint = 'fin:bank_link_amount';
    end if;
    select * into v_other from public.fin_bank_lines where "linkSrc" = v_src and "linkId" = v_lid and id <> v_l.id;
    if found then
      raise exception 'Bu yozuv boshqa qatorga biriktirilgan (% , % so''m) — avval o''sha qatorni o''zgartiring', to_char(v_other.day, 'DD.MM.YYYY'), v_other.amount
        using errcode = '23505', hint = 'fin:bank_link_used';
    end if;
    if v_aid is null then v_aid := app.fin_bank_link_article(v_src, v_lid); end if;
  end if;

  if v_aid is not null then
    select * into v_art from public.fin_articles where id = v_aid;
    if not found or not v_art.active then
      raise exception 'Statiya topilmadi' using errcode = '22023', hint = 'fin:bank_article';
    end if;
    if not app.fin_bank_art_fits(v_art.kind, v_l.dir) then
      raise exception '% qatoriga % statiya tanlab bo''lmaydi (kirim — IN yoki OP, chiqim — EX yoki OP)',
        case when v_l.dir = 'in' then 'Kirim' else 'Chiqim' end, v_art.kind using errcode = '22023', hint = 'fin:bank_article_dir';
    end if;
    if (v_art."needsNote" or v_aid = 'OP-16') and length(v_note) < 5 then
      raise exception '«%» uchun izoh yozing (kamida 5 belgi)', v_art."nameUz" using errcode = '22023', hint = 'fin:bank_note_req';
    end if;
  end if;
  -- F3.5: korporativ karta qatori xarajat emas — faqat karta statiyalari; chek biriktirilsa statiya OP-06 (trg_fin_card_line_guard ham)
  if exists (select 1 from public.fin_bank_accounts a where a.id = v_l."accountId" and a.kind = 'card') then
    if v_src is not null and v_aid is distinct from 'OP-06' then
      raise exception 'Karta cheki faqat sarf qatoriga (OP-06 — hisobdor sarfi) biriktiriladi' using errcode = '22023', hint = 'fin:card_link';
    end if;
    if not app.fin_card_art_ok(v_aid, v_l.dir) then
      raise exception 'Korporativ karta qatori xarajat emas: chiqim — OP-06 (hisobdor sarfi), OP-04 yoki EX-40 (bank xizmati); kirim — OP-04 yoki OP-06. Xarajat statiyasi chekda yoziladi («Buxgalteriya» — korporativ karta)'
        using errcode = '22023', hint = 'fin:card_article';
    end if;
    if coalesce((p ->> 'makeRule')::boolean, false) then
      raise exception 'Karta qatorlari uchun qoida kerak emas — tizim ularni o''zi tasniflaydi' using errcode = '22023', hint = 'fin:card_rule';
    end if;
  end if;

  if v_cp is not null and v_cp is distinct from v_l."counterpartyId"
     and not exists (select 1 from public.fin_counterparties c where c.id = v_cp and c.active) then
    raise exception 'Kontragent topilmadi' using errcode = '22023', hint = 'fin:bank_cp';
  end if;

  v_csrc := case when v_l.state = 'auto' and v_l."articleId" is not distinct from v_aid
                      and v_l."linkSrc" is not distinct from v_src and v_l."linkId" is not distinct from v_lid
                 then v_l."classSrc" else 'manual' end;
  update public.fin_bank_lines
     set state = 'done', "articleId" = v_aid, "linkSrc" = v_src, "linkId" = v_lid, "counterpartyId" = v_cp, note = v_note,
         "classSrc" = v_csrc, "ruleId" = case when v_csrc = 'rule' then v_l."ruleId" end,
         "decidedBy" = v_uid, "decidedByName" = app.fin_exp_who(v_uid), "decidedAt" = clock_timestamp(), rev = rev + 1
   where id = v_l.id;

  if coalesce((p ->> 'makeRule')::boolean, false) then
    if not (app.is_admin() or app.is_accountant()) then
      raise exception 'Qoidani faqat Direktor yoki buxgalter qo''sha oladi' using errcode = '42501', hint = 'fin:bank_rule_rights';
    end if;
    if v_aid is null then
      raise exception 'Qoida uchun statiya kerak' using errcode = '22023', hint = 'fin:bank_rule_article';
    end if;
    if v_cp is null and v_l."partyAccount" = '' and v_l."partyStir" = '' then
      raise exception 'Qoida uchun tomon (kontragent, hisob raqami yoki STIR) kerak' using errcode = '22023', hint = 'fin:bank_rule_cond';
    end if;
    v_rid := 'br_' || replace(gen_random_uuid()::text, '-', '');
    insert into public.fin_bank_rules (id, name, dir, "partyStir", "partyAccount", "counterpartyId", "articleId", "setCounterpartyId", "createdBy")
      values (v_rid, left(coalesce(nullif(btrim(coalesce((select c.name from public.fin_counterparties c where c.id = v_cp), v_l."partyName")), ''), 'Tomon'), 100),
              v_l.dir,
              case when v_cp is null and v_l."partyAccount" = '' then v_l."partyStir" else '' end,
              case when v_cp is null then v_l."partyAccount" else '' end,
              v_cp, v_aid, null, v_uid);
  end if;

  return jsonb_build_object('ok', true, 'line', app.fin_bank_line_json(v_l.id), 'ruleId', v_rid);
end $$;
revoke all on function public.fin_bank_line_set(jsonb) from public, anon;
grant execute on function public.fin_bank_line_set(jsonb) to authenticated;

-- Tavsiyalarni tasdiqlash. p = { ids: [...] } — faqat «auto» qatorlar; izoh majburiy statiyada izohsizlari o'tkazib yuboriladi.
create or replace function public.fin_bank_confirm(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_ids text[]; v_acc text; v_n int; v_who text := app.fin_exp_who(app.uid());
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  if jsonb_typeof(p -> 'ids') is distinct from 'array' or jsonb_array_length(p -> 'ids') = 0 or jsonb_array_length(p -> 'ids') > 5000 then
    raise exception 'Qatorlar ko''rsatilmagan' using errcode = '22023', hint = 'fin:bank_ids';
  end if;
  select array_agg(distinct v) into v_ids from jsonb_array_elements_text(p -> 'ids') v;
  for v_acc in select distinct l."accountId" from public.fin_bank_lines l where l.id = any(v_ids) order by 1 loop
    perform pg_advisory_xact_lock(hashtext('iqror_bank:' || v_acc));
  end loop;
  update public.fin_bank_lines l
     set state = 'done', "decidedBy" = v_uid, "decidedByName" = v_who, "decidedAt" = clock_timestamp(), rev = l.rev + 1
   where l.id = any(v_ids) and l.state = 'auto'
     and not ((l."articleId" = 'OP-16' or exists (select 1 from public.fin_articles a where a.id = l."articleId" and a."needsNote"))
              and length(l.note) < 5);
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'confirmed', v_n, 'skipped', cardinality(v_ids) - v_n);
end $$;
revoke all on function public.fin_bank_confirm(jsonb) from public, anon;
grant execute on function public.fin_bank_confirm(jsonb) to authenticated;

-- Tasdiqlanmagan qatorlarni qayta tasniflash (yangi qoida yoki yangi kiritilgan yozuvlardan keyin). p = { accountId }.
create or replace function public.fin_bank_auto(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_acc text := p ->> 'accountId';
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  if not exists (select 1 from public.fin_bank_accounts a where a.id = v_acc) then
    raise exception 'Hisob topilmadi' using errcode = 'P0002', hint = 'fin:bank_account_missing';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_bank:' || v_acc));
  perform app.fin_bank_autorun(v_acc);
  return jsonb_build_object('ok', true, 'counts', (
    select jsonb_build_object('open', count(*) filter (where state = 'open'), 'auto', count(*) filter (where state = 'auto'),
                              'done', count(*) filter (where state = 'done'))
      from public.fin_bank_lines where "accountId" = v_acc));
end $$;
revoke all on function public.fin_bank_auto(jsonb) from public, anon;
grant execute on function public.fin_bank_auto(jsonb) to authenticated;

-- Qatorga mos qo'lda kiritilgan yozuvlar: yo'nalish va summa teng, ±30 kun; boshqa qatorga biriktirilgani — usedBy bilan.
create or replace function public.fin_bank_candidates(p_line text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_l public.fin_bank_lines%rowtype;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  select * into v_l from public.fin_bank_lines where id = p_line;
  if not found then
    raise exception 'Qator topilmadi' using errcode = 'P0002', hint = 'fin:bank_line_missing';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('src', m.src, 'id', m.id, 'day', m.day, 'amount', m.amount, 'docNo', m."docNo", 'label', m.label,
                                        'articleId', app.fin_bank_link_article(m.src, m.id),
                                        'usedBy', case when o.id is not null then jsonb_build_object('id', o.id, 'day', o.day) end,
                                        'current', m.src = v_l."linkSrc" and m.id = v_l."linkId")
                     order by abs(m.day - v_l.day), m.day, m.src, m.id)
      from app.fin_acc_manual(v_l."accountId", v_l.day - 30, least(v_l.day + 30, app.fin_today())) m
      left join public.fin_bank_lines o on o."linkSrc" = m.src and o."linkId" = m.id and o.id <> v_l.id
     where m.dir = v_l.dir and m.amount = v_l.amount), '[]'::jsonb);
end $$;
revoke all on function public.fin_bank_candidates(text) from public, anon;
grant execute on function public.fin_bank_candidates(text) to authenticated;

-- Qoidalar ro'yxati (+ ekran uchun faol statiyalar va kontragentlar).
create or replace function public.fin_bank_rules() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  return jsonb_build_object(
    'canEdit', app.is_admin() or app.is_accountant(),
    'articles', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.kind, 'nameUz', a."nameUz",
                                                              'needsNote', a."needsNote" or a.id = 'OP-16') order by a.kind, a.id)
                            from public.fin_articles a where a.active), '[]'::jsonb),
    'counterparties', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'stir', c.stir) order by c.name, c.id)
                                  from public.fin_counterparties c where c.active), '[]'::jsonb),
    'rules', coalesce((
      select jsonb_agg(to_jsonb(r) || jsonb_build_object(
               'articleName', a."nameUz", 'articleKind', a.kind, 'counterpartyName', c.name, 'setCounterpartyName', s.name,
               'hits', (select count(*) from public.fin_bank_lines l where l."ruleId" = r.id))
             order by r.system, r.priority, r.id)
        from public.fin_bank_rules r
        join public.fin_articles a on a.id = r."articleId"
        left join public.fin_counterparties c on c.id = r."counterpartyId"
        left join public.fin_counterparties s on s.id = r."setCounterpartyId"), '[]'::jsonb));
end $$;
revoke all on function public.fin_bank_rules() from public, anon;
grant execute on function public.fin_bank_rules() to authenticated;

-- Qoida qo'shish / o'zgartirish. p = { id?, rev?, name, dir, words (';' yoki yangi qator bilan), partyStir, partyAccount, counterpartyId,
--   articleId, setCounterpartyId, priority, active }. Kim: Direktor yoki buxgalter. Tizim qoidasida faqat active va priority o'zgaradi.
create or replace function public.fin_bank_rule_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_r public.fin_bank_rules%rowtype; v_id text; v_name text; v_dir text; v_words text; v_stir text; v_acc text;
  v_cp text; v_aid text; v_scp text; v_pri int; v_act boolean; v_art public.fin_articles%rowtype;
begin
  if not (app.is_admin() or app.is_accountant()) then
    raise exception 'Qoidani faqat Direktor yoki buxgalter o''zgartira oladi' using errcode = '42501', hint = 'fin:bank_rule_rights';
  end if;
  if jsonb_typeof(p) is distinct from 'object' then
    raise exception 'Ma''lumot noto''g''ri' using errcode = '22023', hint = 'fin:bank_rule';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_bank_rules'));
  v_id := nullif(btrim(coalesce(p ->> 'id', '')), '');
  if v_id is not null then
    select * into v_r from public.fin_bank_rules where id = v_id for update;
    if not found then
      raise exception 'Qoida topilmadi' using errcode = 'P0002', hint = 'fin:bank_rule_missing';
    end if;
    if p ? 'rev' and (p ->> 'rev') is distinct from v_r.rev::text then
      raise exception 'Qoidani boshqa foydalanuvchi o''zgartirdi — ro''yxatni yangilang' using errcode = '40001', hint = 'fin:bank_rule_changed';
    end if;
  end if;
  v_pri := coalesce(case when (p ->> 'priority') ~ '^[0-9]{1,3}$' then (p ->> 'priority')::int end, v_r.priority, 100);
  if v_pri not between 1 and 999 then
    raise exception 'Navbat 1 dan 999 gacha' using errcode = '22023', hint = 'fin:bank_rule_priority';
  end if;
  v_act := coalesce((p ->> 'active')::boolean, v_r.active, true);
  if v_r.system then
    update public.fin_bank_rules set priority = v_pri, active = v_act, rev = rev + 1, "updatedAt" = now(), "updatedBy" = v_uid where id = v_id;
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;

  v_name := btrim(regexp_replace(coalesce(p ->> 'name', ''), '[[:space:]]+', ' ', 'g'));
  if length(v_name) not between 2 and 100 then
    raise exception 'Qoida nomi 2–100 belgi' using errcode = '22023', hint = 'fin:bank_rule_name';
  end if;
  v_dir := coalesce(nullif(p ->> 'dir', ''), 'any');
  if v_dir not in ('in', 'out', 'any') then
    raise exception 'Yo''nalish noto''g''ri' using errcode = '22023', hint = 'fin:bank_rule_dir';
  end if;
  select coalesce(string_agg(w, ';' order by o), '') into v_words
    from (select distinct on (app.fin_bank_norm(x)) app.fin_bank_norm(x) as w, o
            from regexp_split_to_table(coalesce(p ->> 'words', ''), '[;\n\r]+') with ordinality t(x, o)
           where app.fin_bank_norm(x) <> '' order by app.fin_bank_norm(x), o) q;
  if exists (select 1 from unnest(string_to_array(v_words, ';')) w where length(w) < 3) then
    raise exception 'Har bir ibora kamida 3 belgi' using errcode = '22023', hint = 'fin:bank_rule_words';
  end if;
  if length(v_words) > 1000 then
    raise exception 'Iboralar juda uzun (1000 belgigacha)' using errcode = '22023', hint = 'fin:bank_rule_words';
  end if;
  v_stir := app.fin_cp_digits(p ->> 'partyStir');
  v_acc := app.fin_cp_digits(p ->> 'partyAccount');
  if v_stir !~ '^([0-9]{9}|[0-9]{14})?$' then
    raise exception 'STIR 9 yoki 14 raqam' using errcode = '22023', hint = 'fin:bank_rule_stir';
  end if;
  if v_acc !~ '^([0-9]{20})?$' then
    raise exception 'Hisob raqami 20 raqam' using errcode = '22023', hint = 'fin:bank_rule_account';
  end if;
  v_cp := nullif(btrim(coalesce(p ->> 'counterpartyId', '')), '');
  v_scp := nullif(btrim(coalesce(p ->> 'setCounterpartyId', '')), '');
  if (v_cp is not null and not exists (select 1 from public.fin_counterparties c where c.id = v_cp))
     or (v_scp is not null and not exists (select 1 from public.fin_counterparties c where c.id = v_scp and c.active)) then
    raise exception 'Kontragent topilmadi' using errcode = '22023', hint = 'fin:bank_cp';
  end if;
  if v_words = '' and v_stir = '' and v_acc = '' and v_cp is null then
    raise exception 'Kamida bitta shart kerak: iboralar, STIR, hisob raqami yoki kontragent' using errcode = '22023', hint = 'fin:bank_rule_cond';
  end if;
  v_aid := nullif(btrim(coalesce(p ->> 'articleId', '')), '');
  select * into v_art from public.fin_articles where id = v_aid;
  if not found or not v_art.active then
    raise exception 'Statiya topilmadi' using errcode = '22023', hint = 'fin:bank_article';
  end if;
  if not app.fin_bank_art_fits(v_art.kind, v_dir) then
    raise exception 'Statiya yo''nalishga mos emas (kirim — IN yoki OP, chiqim — EX yoki OP, ikkalasi — faqat OP)'
      using errcode = '22023', hint = 'fin:bank_article_dir';
  end if;

  if v_id is null then
    v_id := 'br_' || replace(gen_random_uuid()::text, '-', '');
    insert into public.fin_bank_rules (id, name, dir, words, "partyStir", "partyAccount", "counterpartyId", "articleId", "setCounterpartyId",
                                       priority, active, "createdBy")
      values (v_id, v_name, v_dir, v_words, v_stir, v_acc, v_cp, v_aid, v_scp, v_pri, v_act, v_uid);
  else
    update public.fin_bank_rules
       set name = v_name, dir = v_dir, words = v_words, "partyStir" = v_stir, "partyAccount" = v_acc, "counterpartyId" = v_cp,
           "articleId" = v_aid, "setCounterpartyId" = v_scp, priority = v_pri, active = v_act, rev = rev + 1,
           "updatedAt" = now(), "updatedBy" = v_uid
     where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.fin_bank_rule_save(jsonb) from public, anon;
grant execute on function public.fin_bank_rule_save(jsonb) to authenticated;
