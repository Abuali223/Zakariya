\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-transit.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-transit.sql — MOLIYA ISH REJASI, 3-BOSQICH (F3.4): YO'LDAGI PUL (5710) KANAL BO'YICHA, KOMISSIYA (EX-41), OCHIQ QOLDIQLAR.
--   Reja: «5710 kanal bo‘yicha, komissiya (EX-41), ochiq qoldiqlar»; qabul mezoni: «5710 har oy yopiladi».
--   §4.8: 5710 — har kanal (pos, click, uzum, payme, qr, cash_in_transit), har oy kanal bo'yicha yopiladi; ekvayer — sof 5110,
--   komissiya 9430 (kutilgan stavka tekshiruvi). PR-09 / PR-10 (kanal tushumi Dt 5710), PR-12 (Dt 5110 sof + Dt 9430 EX-41 Kt 5710
--   yalpi), PR-50 / OP-02 (bankka naqd: Dt 5710 Kt 5010 → Dt 5110 Kt 5710), MC-1 «5710 ≤ T+3 yoki izohlangan».
--   Jadvallar:
--     public.fin_channels — kanallar va sozlamasi: qaysi to'lov usullari shu kanalga tushadi (providers: pos ← terminal, click, uzum,
--       payme, qr; cit — «Bankka topshirish» KO-2 orderlari), bank qatorini tanish uchun iboralar / tomon STIR / hisob raqami,
--       kutilgan komissiya stavkalari (% , ';' bilan — masalan terminal «0,2;1»), stavka bardoshi (foiz punkti), «yo'lda» kunlari
--       (lagDays, standart 3 — T+3), boshlang'ich qoldiq va boshlanish oyi (2027-01).
--     public.fin_ch_settlements — bank kirim qatorining kanal hisob-kitobi (bitta qator — bitta yozuv): kanal, yalpi summa (gross —
--       5710 dan chiqadigan), sof (net — bank qatori summasi), komissiya (fee = gross − net, EX-41 / 9430), usul (net — komissiya
--       ushlab qolingan; separate — yalpi tushgan, komissiya bankda alohida chiqim qatori), qamragan kunlar (periodFrom..periodTo),
--       stavka va tekshiruvi (rateOk), manba (auto / manual), izoh (stavka mos kelmasa — majburiy).
--     public.fin_ch_closes — kanal oyining yopilishi (surat: kirish qoldig'i, debet, kredit, komissiya, chiqish qoldig'i, «yo'lda»
--       qismi, eskirgan qismi, izoh, kim / qachon); qayta ochish faqat Direktor, sabab bilan — yozuv saqlanadi (reopened*).
--   Hisob (app.fin_ch_moves): Dt 5710[kanal] — kanal to'lovlari kassa kuni bo'yicha (app.fin_receipts: provayder qaytargani — manfiy,
--     qaytarilgan kuni) va «Bankka topshirish» (cit, KO-2 kuni); Kt 5710[kanal] — hisob-kitob yozuvi bank qatori kuni, yalpi summa.
--     Oy: kirish qoldig'i + debet − kredit = chiqish qoldig'i. «Yo'lda» — oxirgi lagDays kun debeti; eskirgan qism = chiqish qoldig'i −
--     «yo'lda» (> 0 bo'lsa) yoki manfiy qoldiq — yopishda izoh majburiy. Ochiq qoldiqlar — FIFO bo'yicha hali bankka kelmagan kunlar.
--   Yopish shartlari: oy tugagan; oldingi oy yopilgan (boshlanish oyidan tashqari); oyning bank kirim qatorlari tasdiqlangan; OP-03
--     (cit uchun OP-02) qatorlarining hammasida hisob-kitob yozuvi bor; eskirgan / manfiy qoldiq bo'lsa izoh. Yopilgan oyda hisob-kitob
--     yozuvi va unga bog'liq bank qatorining statiyasi / summasi o'zgarmaydi (fin:ch_closed). Davr qulfi (fin_lock_check) ham amal qiladi.
--   Faqat hisob-kitob va nazorat: buxgalteriya provodkasi (bosh kitob) — 4-bosqich; 5110 qoldig'i — bank ko'chirmasidan.
--   RPC: fin_ch_state(oy), fin_ch_detail(kanal, oy), fin_ch_lines(oy), fin_ch_settle(p), fin_ch_auto(p), fin_ch_close(p),
--        fin_ch_reopen(p), fin_ch_cfg_save(p). O'qish — Direktor, Moliya menejeri, buxgalter; hisob-kitob yozuvi — shular;
--        sozlama va yopish — Direktor yoki buxgalter; qayta ochish — faqat Direktor.
--   Audit 2026-12-15 (A6): bank qatori o'zgarib hisob-kitob o'chsa — davr qulfi (F4; «🔄 Qayta tasniflash» hisob-kitobli qatorga
--     tegmaydi — fin-bank.sql); cit (bankka topshirilgan naqd) — komissiyasiz, yalpi = sof (F6); cit da bir kunlik ikki KO-2 —
--     ustma-ust emas, fin_ch_auto rad etilgan qatorni o'tkazib yuboradi (F7). GL-2b — qaytarib berilgan ('refunded') biriktirilmagan
--     onlayn to'lov kanal tushumi bo'lib qoladi (app.fin_ch_moves; RP-08 va bosh kitob bilan bir xil).
--   Qayta audit 2026-12-17 (R8-6): kanal oyini yopish (fin_ch_close — qulf iqror_ch:<kanal>) va hisob-kitob yozuvini o'zgartirish
--     (fin_ch_settle, bank qatori o'zgarsa trg_fin_ch_line_guard — oldin faqat iqror_bank:<hisob>) parallel bo'lsa yopilayotgan oydan
--     hisob-kitob o'chib, oy baribir yopilardi (yopilgan oy surati keyingi hisobdan farq qiladi). Endi yozuvchilar ham iqror_ch:<kanal>
--     (eski va yangi kanal, tartib bilan) oladi — bank hisobi qulfidan KEYIN, «yopilganmi?» tekshiruvidan OLDIN; yopish faqat kanal qulfini
--     oladi. Qulf tartibi: iqror_bank:<hisob> (fin_ch_auto — barcha hisoblar, tartib bilan, oldindan) → iqror_ch:<kanal>.
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2) (kassa moduli bilan birga).
-- =====================================================================

-- ---------- Jadvallar ----------
create table if not exists public.fin_channels (
  id                text primary key check (id in ('pos', 'click', 'uzum', 'payme', 'qr', 'cit')),
  name              text not null check (length(btrim(name)) between 2 and 60),
  providers         text[] not null default '{}',
  words             text not null default '' check (length(words) <= 1000),
  "partyStir"       text not null default '' check ("partyStir" ~ '^([0-9]{9}|[0-9]{14})?$'),
  "partyAccount"    text not null default '' check ("partyAccount" ~ '^([0-9]{20})?$'),
  rates             text not null default '' check (length(rates) <= 60),
  "rateTol"         numeric not null default 0.05 check ("rateTol" >= 0 and "rateTol" <= 1),
  "lagDays"         int not null default 3 check ("lagDays" between 0 and 15),
  "openingBalance"  numeric not null default 0 check ("openingBalance" = round("openingBalance", 2) and abs("openingBalance") < 1e12),
  "startMonth"      date not null default date '2027-01-01' check ("startMonth" >= date '2027-01-01' and extract(day from "startMonth") = 1),
  sort              int not null default 100,
  active            boolean not null default true,
  rev               int not null default 0,
  "updatedAt"       timestamptz,
  "updatedBy"       text
);

insert into public.fin_channels (id, name, providers, words, rates, sort) values
  ('click', 'Click',                       '{click}',    'click;клик',                                                  '1',     10),
  ('uzum',  'Uzum',                        '{uzum}',     'uzum;apelsin',                                                '1',     20),
  ('payme', 'Payme',                       '{payme}',    'payme;paycom',                                                '',      30),
  ('qr',    'QR to''lov',                  '{qr}',       'qr-kod;qr kod;qr-код;qr код;qr to''lov',                      '',      40),
  ('pos',   'Terminal (POS)',              '{terminal}', 'terminal;терминал;эквайр;ekvayr;humo;uzcard;pos-terminal',     '0.2;1', 50),
  ('cit',   'Bankka topshirilgan naqd',    '{}',         '',                                                            '',      60)
on conflict (id) do nothing;

create table if not exists public.fin_ch_settlements (
  id              text primary key,
  "lineId"        text not null references public.fin_bank_lines (id),
  channel         text not null references public.fin_channels (id),
  net             numeric not null check (net > 0 and net = round(net, 2)),
  gross           numeric not null check (gross > 0 and gross < 1e12 and gross = round(gross, 2)),
  fee             numeric not null check (fee >= 0),
  "feeMode"       text not null default 'net' check ("feeMode" in ('net', 'separate')),
  "periodFrom"    date,
  "periodTo"      date,
  rate            numeric,
  "rateOk"        boolean,
  src             text not null default 'manual' check (src in ('auto', 'manual')),
  note            text not null default '' check (length(note) <= 500),
  "createdBy"     text,
  "createdByName" text not null default '',
  "createdAt"     timestamptz not null default now(),
  rev             int not null default 0,
  constraint fin_ch_settlements_line_uq unique ("lineId"),
  constraint fin_ch_settlements_sum check (gross = net + fee),
  constraint fin_ch_settlements_mode check ("feeMode" = 'net' or fee = 0),
  constraint fin_ch_settlements_period check (("periodFrom" is null) = ("periodTo" is null) and ("periodTo" is null or "periodTo" >= "periodFrom")),
  constraint fin_ch_settlements_note check ("rateOk" is not false or length(btrim(note)) >= 5)
);
create index if not exists fin_ch_settlements_ch_idx on public.fin_ch_settlements (channel);

create table if not exists public.fin_ch_closes (
  id              text primary key,
  channel         text not null references public.fin_channels (id),
  month           date not null check (extract(day from month) = 1),
  opening         numeric not null,
  debit           numeric not null,
  credit          numeric not null,
  fee             numeric not null,
  closing         numeric not null,
  recent          numeric not null,
  stale           numeric not null,
  note            text not null default '' check (length(note) <= 500),
  "closedBy"      text,
  "closedByName"  text not null default '',
  "closedAt"      timestamptz not null default now(),
  "reopenedAt"    timestamptz,
  "reopenedBy"    text,
  "reopenedByName" text not null default '',
  "reopenReason"  text not null default '' check (length("reopenReason") <= 500),
  constraint fin_ch_closes_sum check (closing = opening + debit - credit),
  constraint fin_ch_closes_note check ((stale = 0 and closing >= 0) or length(btrim(note)) >= 5),
  constraint fin_ch_closes_reopen check ("reopenedAt" is null or length(btrim("reopenReason")) >= 5)
);
create unique index if not exists fin_ch_closes_live_uq on public.fin_ch_closes (channel, month) where "reopenedAt" is null;

-- ---------- RLS: faqat o'qish (Direktor, Moliya menejeri, buxgalter); yozish — faqat RPC ----------
do $$ declare t text; begin
  foreach t in array array['fin_channels', 'fin_ch_settlements', 'fin_ch_closes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t || '_sel', t);
    execute format('create policy %I on public.%I for select using (app.is_admin() or app.fin_list2())', t || '_sel', t);
  end loop;
end $$;

select app.chlog_attach('fin_channels', 'words,partyStir,partyAccount,rates,rateTol,lagDays,openingBalance,startMonth,active');
select app.chlog_attach('fin_ch_settlements', 'lineId,channel,net,gross,fee,feeMode,periodFrom,periodTo,rateOk,note');
select app.chlog_attach('fin_ch_closes', 'channel,month,closing,stale,note,reopenedAt,reopenReason');

-- ---------- Yordamchilar ----------
-- Stavkalar matni → sonlar ('0,2;1' → {0.2, 1}); yaroqsiz bo'lak — e'tiborsiz (saqlashda fin_ch_cfg_save tekshiradi).
create or replace function app.fin_ch_rates(p text) returns numeric[]
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(array_agg(x::numeric order by x::numeric), '{}')
    from (select replace(btrim(w), ',', '.') as x from unnest(string_to_array(coalesce(p, ''), ';')) w) z
   where x ~ '^[0-9]{1,2}(\.[0-9]{1,3})?$'
$$;
revoke all on function app.fin_ch_rates(text) from public, anon, authenticated;

-- Komissiya stavkasi kutilganga mosmi: usul «separate» yoki stavka ro'yxati bo'sh — tekshirilmaydi (null).
create or replace function app.fin_ch_rate_ok(p_ch text, p_mode text, p_rate numeric) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when p_mode = 'separate' or cardinality(app.fin_ch_rates(c.rates)) = 0 then null
              else exists (select 1 from unnest(app.fin_ch_rates(c.rates)) r where abs(p_rate - r) <= c."rateTol" + 0.00005) end
    from public.fin_channels c where c.id = p_ch
$$;
revoke all on function app.fin_ch_rate_ok(text, text, numeric) from public, anon, authenticated;

-- Hisob-kitob yozuvi bo'la oladigan bank qatori: kirim, statiya OP-03 (ekvayring / Click / Uzum) yoki OP-02 (bankka topshirish).
create or replace function app.fin_ch_line_ok(p_dir text, p_article text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select p_dir = 'in' and coalesce(p_article, '') in ('OP-02', 'OP-03')
$$;
revoke all on function app.fin_ch_line_ok(text, text) from public, anon, authenticated;

create or replace function app.fin_ch_month_of(p_day date) returns date
language sql immutable set search_path = public, app, pg_temp as $$
  select date_trunc('month', p_day)::date
$$;
revoke all on function app.fin_ch_month_of(date) from public, anon, authenticated;

-- Kanal oyi yopilganmi (amaldagi yopilish).
create or replace function app.fin_ch_closed(p_ch text, p_month date) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select exists (select 1 from public.fin_ch_closes x where x.channel = p_ch and x.month = p_month and x."reopenedAt" is null)
$$;
revoke all on function app.fin_ch_closed(text, date) from public, anon, authenticated;

-- 5710 harakatlari: Dt (+) — kanal to'lovlari va bankka topshirilgan naqd; Kt (−) — hisob-kitob yozuvi (yalpi). kind: rcpt | dep | set.
--   Audit 2026-12-15 (GL-2b): biriktirilmagan onlayn to'lov keyin qaytarib berilgan ('refunded') — kanal tushumi bo'lib QOLADI: provayder
--   pulni baribir bankka o'tkazadi (5710 krediti — hisob-kitob yozuvi), qaytarish esa alohida hujjat (naqd KO-2 / bank chiqimi). Shu
--   qoida RP-08 matritsasida (fin-matrix.sql) va bosh kitob sinxronida (Kt 6390 / Dt 5710[kanal]) — aks holda F4.10 5710 solishtiruvi
--   kanal bo'yicha +summa farq ko'rsatib, oy qulfini to'sardi. Umumiy app.pay_was_receipt / app.fin_receipts o'zgarmaydi (kassa
--   hisobotlari: 'refunded' — tushumdan chiqadi, qaytarish hujjati o'zi chiqim).
create or replace function app.fin_ch_moves(p_from date, p_to date)
returns table(channel text, day date, kind text, amount numeric, ref text, label text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select c.id, r.day, 'rcpt', r.amount, r.id, ''
    from app.fin_receipts(p_from, p_to) r join public.fin_channels c on r.provider = any (c.providers)
  union all
  select c.id, app.pay_rday(p."createdAt", p."receivedAt", p.raw), 'rcpt', p.amount, p.id, ''
    from public.payments p join public.fin_channels c on coalesce(nullif(p.provider, ''), 'boshqa') = any (c.providers)
   where coalesce(p."receivedAt", p."createdAt") >= (p_from::timestamp at time zone 'Asia/Tashkent')
     and coalesce(p."receivedAt", p."createdAt") <  ((p_to + 32)::timestamp at time zone 'Asia/Tashkent')
     and coalesce(p.status, '') = 'refunded' and app.counts_as_receipt(p.id, 'applied', p.provider, p.amount)
     and app.pay_rday(p."createdAt", p."receivedAt", p.raw) between p_from and p_to
  union all
  select 'cit', d."businessDay", 'dep', d.amount, d.id, 'KO-2 №' || coalesce(d.no::text, '—')
    from public.cash_docs d join public.cash_desks k on k.id = d.desk
   where d.op = 'out_bank' and d.status = 'posted' and not coalesce(k."isTest", false) and d."businessDay" between p_from and p_to
  union all
  select s.channel, l.day, 'set', -s.gross, s.id, coalesce(nullif(l."docNo", ''), '')
    from public.fin_ch_settlements s join public.fin_bank_lines l on l.id = s."lineId"
   where l.day between p_from and p_to
$$;
revoke all on function app.fin_ch_moves(date, date) from public, anon, authenticated;

-- Kanal oyi: kirish qoldig'i, debet, kredit, komissiya, chiqish qoldig'i, «yo'lda» (oxirgi lagDays kun debeti), eskirgan qism.
create or replace function app.fin_ch_month(p_ch text, p_month date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_c public.fin_channels%rowtype; v_end date := (p_month + interval '1 month')::date - 1; v_open numeric; v_dt numeric; v_kt numeric;
        v_fee numeric; v_recent numeric; v_close numeric; v_stale numeric; v_n int;
begin
  select * into v_c from public.fin_channels where id = p_ch;
  if not found then return null; end if;
  if p_month < v_c."startMonth" then
    return jsonb_build_object('channel', p_ch, 'month', p_month, 'before', true);
  end if;
  select v_c."openingBalance" + coalesce(sum(m.amount) filter (where m.day < p_month), 0),
         coalesce(sum(m.amount) filter (where m.day >= p_month and m.kind <> 'set'), 0),
         coalesce(-sum(m.amount) filter (where m.day >= p_month and m.kind = 'set'), 0),
         coalesce(sum(m.amount) filter (where m.day > v_end - v_c."lagDays" and m.kind <> 'set'), 0),
         count(*) filter (where m.day >= p_month)
    into v_open, v_dt, v_kt, v_recent, v_n
    from app.fin_ch_moves(v_c."startMonth", v_end) m where m.channel = p_ch;
  select coalesce(sum(s.fee), 0) into v_fee
    from public.fin_ch_settlements s join public.fin_bank_lines l on l.id = s."lineId"
   where s.channel = p_ch and l.day between p_month and v_end;
  v_close := v_open + v_dt - v_kt;
  v_stale := greatest(v_close - greatest(v_recent, 0), 0);
  return jsonb_build_object('channel', p_ch, 'month', p_month, 'opening', v_open, 'debit', v_dt, 'credit', v_kt, 'fee', v_fee,
    'closing', v_close, 'recent', greatest(v_recent, 0), 'stale', v_stale, 'negative', v_close < 0, 'moves', v_n,
    'needsNote', v_stale > 0 or v_close < 0);
end $$;
revoke all on function app.fin_ch_month(text, date) from public, anon, authenticated;

-- Bank qatorining kanali: OP-02 — cit; aks holda kanal sozlamasi (tomon STIR, hisob raqami yoki iboralar), navbat — sort.
create or replace function app.fin_ch_detect(p_article text, p_purpose text, p_party text, p_stir text, p_acc text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when p_article = 'OP-02' then 'cit' else (
    select c.id from public.fin_channels c
     where c.active and c.id <> 'cit'
       and ((c."partyStir" <> '' and c."partyStir" = coalesce(p_stir, ''))
         or (c."partyAccount" <> '' and c."partyAccount" = coalesce(p_acc, ''))
         or (c.words <> '' and app.fin_bank_words_hit(app.fin_bank_norm(c.words), app.fin_bank_norm(coalesce(p_purpose, '') || ' ' || coalesce(p_party, '')))))
     order by (c."partyStir" <> '' and c."partyStir" = coalesce(p_stir, '')) desc,
              (c."partyAccount" <> '' and c."partyAccount" = coalesce(p_acc, '')) desc, c.sort, c.id
     limit 1) end
$$;
revoke all on function app.fin_ch_detect(text, text, text, text, text) from public, anon, authenticated;

-- Tavsiya (hisob-kitob yozuvi yo'q qator uchun): kanal; cit — yalpi = sof (bog'langan KO-2 kuni — davr); boshqa kanal — qator kunidan
--   oldingi 10 kun ichida, boshqa yozuvlar qamramagan ketma-ket 1–7 kunlik to'lovlar yig'indisi S ≥ sof, (S − sof) / S stavkasi kutilgan
--   stavkalardan biriga bardosh ichida (stavka ro'yxati bo'sh — faqat S = sof); eng yaqin stavka, keyin eng kech tugagan, keyin eng qisqa.
--   Topilmasa va stavka bitta bo'lsa — yalpi = sof / (1 − stavka) (davrsiz). Natija: { channel, gross, fee, periodFrom, periodTo, rate,
--   rateOk, how: ko2 | equal | days | rate } yoki faqat { channel } (summa topilmadi) yoki null (kanal topilmadi).
create or replace function app.fin_ch_guess(p_line text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_l public.fin_bank_lines%rowtype; v_ch text; v_c public.fin_channels%rowtype; v_rates numeric[]; v_days date[]; v_sums numeric[]; v_i int; v_k int; v_s numeric;
        v_rate numeric; v_diff numeric; v_best jsonb; v_bdiff numeric; v_from date; v_to date; v_day date;
begin
  select * into v_l from public.fin_bank_lines where id = p_line;
  if not found or not app.fin_ch_line_ok(v_l.dir, v_l."articleId") then return null; end if;
  v_ch := app.fin_ch_detect(v_l."articleId", v_l.purpose, v_l."partyName", v_l."partyStir", v_l."partyAccount");
  if v_ch is null then return null; end if;
  select * into v_c from public.fin_channels where id = v_ch;
  if v_ch = 'cit' then
    select d."businessDay" into v_day from public.cash_docs d where v_l."linkSrc" = 'ko2' and d.id = v_l."linkId";
    return jsonb_build_object('channel', v_ch, 'gross', v_l.amount, 'fee', 0, 'periodFrom', v_day, 'periodTo', v_day, 'rate', 0,
                              'rateOk', null, 'how', case when v_day is not null then 'ko2' else 'equal' end);
  end if;
  v_rates := app.fin_ch_rates(v_c.rates);
  -- qamralmagan to'lov kunlari (kun → yig'indi)
  select coalesce(array_agg(z.day order by z.day), '{}'), coalesce(array_agg(z.s order by z.day), '{}') into v_days, v_sums
    from (select m.day, sum(m.amount) as s from app.fin_ch_moves(v_l.day - 10, v_l.day) m
           where m.channel = v_ch and m.kind = 'rcpt'
             and not exists (select 1 from public.fin_ch_settlements s
                              where s.channel = v_ch and s."periodFrom" is not null and m.day between s."periodFrom" and s."periodTo")
           group by m.day) z;
  for v_i in 1..coalesce(array_length(v_days, 1), 0) loop
    for v_k in 1..7 loop
      v_from := v_days[v_i]; v_to := v_from + v_k - 1;
      exit when v_to > v_l.day;
      -- oraliq to'lov kunida tugaydi (oxiridagi to'lovsiz kunlar — boshqa uzunlikdagi bir xil oraliq)
      continue when not (v_to = any (v_days));
      -- ketma-ket kunlar: oraliqdagi har kun yo qamralmagan to'lov kuni, yo to'lovsiz kun (qamralgan kun — oraliqni uzadi)
      exit when exists (select 1 from public.fin_ch_settlements s
                         where s.channel = v_ch and s."periodFrom" is not null and s."periodFrom" <= v_to and s."periodTo" >= v_from);
      select coalesce(sum(v_sums[j]), 0) into v_s from generate_subscripts(v_days, 1) j where v_days[j] between v_from and v_to;
      continue when v_s < v_l.amount or v_s <= 0;
      v_rate := round((v_s - v_l.amount) / v_s * 100, 4);
      if cardinality(v_rates) = 0 then
        continue when v_s <> v_l.amount;
        v_diff := 0;
      else
        select min(abs(v_rate - r)) into v_diff from unnest(v_rates) r;
        continue when v_diff > v_c."rateTol" + 0.00005;
      end if;
      if v_best is null or v_diff < v_bdiff
         or (v_diff = v_bdiff and (v_to > (v_best ->> 'periodTo')::date
             or (v_to = (v_best ->> 'periodTo')::date and v_to - v_from < (v_best ->> 'periodTo')::date - (v_best ->> 'periodFrom')::date))) then
        v_bdiff := v_diff;
        v_best := jsonb_build_object('channel', v_ch, 'gross', v_s, 'fee', v_s - v_l.amount, 'periodFrom', v_from, 'periodTo', v_to,
                                     'rate', v_rate, 'rateOk', case when cardinality(v_rates) = 0 then null else true end, 'how', 'days');
      end if;
    end loop;
  end loop;
  if v_best is not null then return v_best; end if;
  if cardinality(v_rates) = 1 and v_rates[1] > 0 then
    v_s := round(v_l.amount / (1 - v_rates[1] / 100), 2);
    return jsonb_build_object('channel', v_ch, 'gross', v_s, 'fee', v_s - v_l.amount, 'periodFrom', null, 'periodTo', null,
                              'rate', round((v_s - v_l.amount) / v_s * 100, 4),
                              'rateOk', app.fin_ch_rate_ok(v_ch, 'net', round((v_s - v_l.amount) / v_s * 100, 4)), 'how', 'rate');
  end if;
  return jsonb_build_object('channel', v_ch);
end $$;
revoke all on function app.fin_ch_guess(text) from public, anon, authenticated;

create or replace function app.fin_ch_set_json(p_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select to_jsonb(s) || jsonb_build_object('channelName', c.name) from public.fin_ch_settlements s join public.fin_channels c on c.id = s.channel where s.id = p_id
$$;
revoke all on function app.fin_ch_set_json(text) from public, anon, authenticated;

-- ---------- Bank qatori o'zgarsa: yopilgan oyda — rad; yaroqsiz bo'lsa — hisob-kitob yozuvi olib tashlanadi ----------
create or replace function app.fin_ch_line_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_s public.fin_ch_settlements%rowtype;
begin
  select * into v_s from public.fin_ch_settlements where "lineId" = old.id;
  if not found then return new; end if;
  if (new."articleId", new.state, new.amount, new.day, new.dir) is not distinct from (old."articleId", old.state, old.amount, old.day, old.dir) then
    return new;
  end if;
  -- audit 2026-12-17 (R8-6): kanal navbati (fin_ch_close bilan bir kalit) — chaqiruvchining bank hisobi qulfidan keyin, «yopilganmi?»
  --   tekshiruvidan oldin: yopish shu orada tugagan bo'lsa — rad (yangi surat bilan ko'riladi), boshlanmagan bo'lsa — bizni kutadi
  perform pg_advisory_xact_lock(hashtext('iqror_ch:' || v_s.channel));
  if app.fin_ch_closed(v_s.channel, app.fin_ch_month_of(old.day)) then
    raise exception 'Bu qator % oyi yopilgan «%» kanali hisob-kitobida — avval kanal oyini qayta ochish kerak (faqat Direktor)',
      to_char(old.day, 'MM.YYYY'), (select c.name from public.fin_channels c where c.id = v_s.channel)
      using errcode = '42501', hint = 'fin:ch_closed';
  end if;
  if not app.fin_ch_line_ok(new.dir, new."articleId") or new.state = 'open' or new.amount <> old.amount or new.day <> old.day then
    -- audit 2026-12-15 (F4): kaskad o'chirish ham davr qulfiga bo'ysunadi (fin_ch_settle dagi kabi) — yopilgan davrdagi 5710 jim o'zgarmasin
    perform app.fin_lock_check(old.day, 'Kanal hisob-kitobi');
    delete from public.fin_ch_settlements where id = v_s.id;
  end if;
  return new;
end $$;
revoke all on function app.fin_ch_line_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_ch_line_guard on public.fin_bank_lines;
create trigger trg_fin_ch_line_guard before update on public.fin_bank_lines for each row execute function app.fin_ch_line_guard();

-- ---------- O'qish ----------
-- Oy holati. p_month — oyning istalgan kuni (bo'sh — joriy oy).
create or replace function public.fin_ch_state(p_month date default null) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m date := app.fin_ch_month_of(coalesce(p_month, app.fin_today())); v_end date; v_today date := app.fin_today();
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:ch_rights';
  end if;
  v_end := (v_m + interval '1 month')::date - 1;
  return jsonb_build_object(
    'month', v_m, 'today', v_today, 'monthOver', v_end < v_today,
    'canEdit', app.is_admin() or app.fin_list2(),
    'canClose', app.is_admin() or app.is_accountant(),
    'canCfg', app.is_admin() or app.is_accountant(),
    'canReopen', app.is_admin(),
    -- oyning tasdiqlanmagan bank kirim qatorlari (ichida hisob-kitob bo'lishi mumkin) va hisob-kitob yozuvi yo'q OP-03 / OP-02 qatorlari
    'bankOpen', (select count(*) from public.fin_bank_lines l where l.dir = 'in' and l.state <> 'done' and l.day between v_m and v_end),
    'unsettled', (select count(*) filter (where l."articleId" = 'OP-03') from public.fin_bank_lines l
                   where app.fin_ch_line_ok(l.dir, l."articleId") and l.day between v_m and v_end
                     and not exists (select 1 from public.fin_ch_settlements s where s."lineId" = l.id)),
    'unsettledCit', (select count(*) filter (where l."articleId" = 'OP-02') from public.fin_bank_lines l
                   where app.fin_ch_line_ok(l.dir, l."articleId") and l.day between v_m and v_end
                     and not exists (select 1 from public.fin_ch_settlements s where s."lineId" = l.id)),
    -- bankda alohida chiqim qatori bo'lgan komissiya (EX-41) — ma'lumot uchun (5710 ga ta'sir qilmaydi: Dt 9430 Kt 5110)
    'feeSeparate', coalesce((select sum(l.amount) from public.fin_bank_lines l where l.dir = 'out' and l."articleId" = 'EX-41' and l.day between v_m and v_end), 0),
    'channels', coalesce((
      select jsonb_agg(to_jsonb(c) || jsonb_build_object(
               'calc', app.fin_ch_month(c.id, v_m),
               'close', (select to_jsonb(x) from public.fin_ch_closes x where x.channel = c.id and x.month = v_m and x."reopenedAt" is null),
               'prevClosed', v_m = c."startMonth" or app.fin_ch_closed(c.id, (v_m - interval '1 month')::date),
               'nextClosed', app.fin_ch_closed(c.id, (v_m + interval '1 month')::date),
               'anyClose', exists (select 1 from public.fin_ch_closes x where x.channel = c.id and x."reopenedAt" is null))
             order by c.sort, c.id)
        from public.fin_channels c), '[]'::jsonb));
end $$;
revoke all on function public.fin_ch_state(date) from public, anon;
grant execute on function public.fin_ch_state(date) to authenticated;

-- Kanal oyi tafsiloti: harakatlar (to'lovlar — kun bo'yicha jamlangan; topshirish; hisob-kitob), har birida qoldiq; ochiq qoldiqlar (FIFO:
--   oy oxirigacha bankka kelmagan debet kunlari, «eskirgan» belgisi bilan).
create or replace function public.fin_ch_detail(p_channel text, p_month date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_c public.fin_channels%rowtype; v_m date := app.fin_ch_month_of(p_month); v_end date; v_calc jsonb; v_rows jsonb; v_open jsonb;
        v_kt numeric; v_cum numeric := 0; v_part numeric; v_items jsonb := '[]'::jsonb; v_days date[]; v_amts numeric[]; v_i int; v_j int;
        v_rem numeric;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:ch_rights';
  end if;
  select * into v_c from public.fin_channels where id = p_channel;
  if not found then
    raise exception 'Kanal topilmadi' using errcode = '22023', hint = 'fin:ch_channel';
  end if;
  if v_m is null then
    raise exception 'Oy ko''rsatilmagan' using errcode = '22023', hint = 'fin:period';
  end if;
  v_end := (v_m + interval '1 month')::date - 1;
  v_calc := app.fin_ch_month(p_channel, v_m);
  if coalesce((v_calc ->> 'before')::boolean, false) then
    return jsonb_build_object('channel', to_jsonb(v_c), 'calc', v_calc, 'rows', '[]'::jsonb, 'open', '[]'::jsonb);
  end if;
  with mv as (
    select m.day, m.kind, sum(m.amount) as amount, count(*) as n,
           case when m.kind = 'rcpt' then null else min(m.ref) end as ref,
           case when m.kind = 'rcpt' then '' else min(m.label) end as label
      from app.fin_ch_moves(v_m, v_end) m where m.channel = p_channel
     group by m.day, m.kind, case when m.kind = 'rcpt' then '' else m.ref end),
  ord as (
    select mv.*, (v_calc ->> 'opening')::numeric + sum(mv.amount) over (order by mv.day, case mv.kind when 'set' then 2 else 1 end, mv.ref rows unbounded preceding) as bal
      from mv)
  select coalesce(jsonb_agg(jsonb_build_object('day', o.day, 'kind', o.kind, 'amount', o.amount, 'n', o.n, 'ref', o.ref, 'label', o.label, 'balance', o.bal,
           'settlement', case when o.kind = 'set' then app.fin_ch_set_json(o.ref) end)
           order by o.day, case o.kind when 'set' then 2 else 1 end, o.ref), '[]'::jsonb)
    into v_rows from ord o;
  -- FIFO: jami kredit (hisob-kitob yozuvlari; boshlang'ich qoldiq manfiy bo'lsa — qo'shimcha kredit) musbat debet kunlariga eskisidan
  -- boshlab taqsimlanadi. Manfiy kun (provayder qaytarishi kunlik tushumdan ko'p) avval o'zidan oldingi eng yaqin musbat kunlarni
  -- kamaytiradi (qaytarilgan to'lov o'z kunini yopadi); oldida musbat kun qolmasa — kredit kabi.
  select coalesce(-sum(m.amount) filter (where m.kind = 'set'), 0) into v_kt
    from app.fin_ch_moves(v_c."startMonth", v_end) m where m.channel = p_channel;
  v_kt := v_kt - least(v_c."openingBalance", 0);
  select coalesce(array_agg(z.day order by z.day), '{}'), coalesce(array_agg(z.s order by z.day), '{}') into v_days, v_amts
    from (select m.day, sum(m.amount) as s from app.fin_ch_moves(v_c."startMonth", v_end) m
           where m.channel = p_channel and m.kind <> 'set' group by m.day) z;
  for v_i in 1..coalesce(array_length(v_days, 1), 0) loop
    if v_amts[v_i] < 0 then
      v_rem := -v_amts[v_i]; v_amts[v_i] := 0; v_j := v_i - 1;
      while v_rem > 0 and v_j >= 1 loop
        if v_amts[v_j] > 0 then
          v_part := least(v_amts[v_j], v_rem); v_amts[v_j] := v_amts[v_j] - v_part; v_rem := v_rem - v_part;
        end if;
        v_j := v_j - 1;
      end loop;
      v_kt := v_kt + v_rem;
    end if;
  end loop;
  if v_c."openingBalance" > 0 then
    v_cum := v_c."openingBalance";
    if v_cum > v_kt then
      v_items := v_items || jsonb_build_object('day', null, 'amount', v_c."openingBalance", 'open', v_cum - v_kt, 'stale', v_end - v_c."lagDays" >= v_c."startMonth");
    end if;
  end if;
  for v_i in 1..coalesce(array_length(v_days, 1), 0) loop
    continue when v_amts[v_i] <= 0;
    v_cum := v_cum + v_amts[v_i];
    if v_cum > v_kt then
      v_part := least(v_amts[v_i], v_cum - v_kt);
      v_items := v_items || jsonb_build_object('day', v_days[v_i], 'amount', v_amts[v_i], 'open', v_part, 'stale', v_days[v_i] <= v_end - v_c."lagDays");
    end if;
  end loop;
  v_open := (select coalesce(jsonb_agg(x order by (x ->> 'day') nulls first), '[]'::jsonb) from jsonb_array_elements(v_items) x);
  return jsonb_build_object('channel', to_jsonb(v_c), 'calc', v_calc, 'rows', v_rows, 'open', v_open,
    'close', (select to_jsonb(x) from public.fin_ch_closes x where x.channel = p_channel and x.month = v_m and x."reopenedAt" is null),
    'history', coalesce((select jsonb_agg(to_jsonb(x) order by x."closedAt") from public.fin_ch_closes x where x.channel = p_channel and x.month = v_m), '[]'::jsonb));
end $$;
revoke all on function public.fin_ch_detail(text, date) from public, anon;
grant execute on function public.fin_ch_detail(text, date) to authenticated;

-- Oyning hisob-kitob bo'la oladigan bank qatorlari (kirim, OP-03 / OP-02): hisob-kitob yozuvi yoki tavsiya bilan.
create or replace function public.fin_ch_lines(p_month date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m date := app.fin_ch_month_of(p_month); v_end date;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:ch_rights';
  end if;
  if v_m is null then
    raise exception 'Oy ko''rsatilmagan' using errcode = '22023', hint = 'fin:period';
  end if;
  v_end := (v_m + interval '1 month')::date - 1;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', l.id, 'accountId', l."accountId", 'accountName', a.name, 'day', l.day, 'amount', l.amount, 'docNo', l."docNo",
             'partyName', l."partyName", 'partyStir', l."partyStir", 'purpose', l.purpose, 'articleId', l."articleId", 'state', l.state,
             'settlement', app.fin_ch_set_json(s.id),
             'guess', case when s.id is null then app.fin_ch_guess(l.id) end,
             'closed', case when s.id is not null then app.fin_ch_closed(s.channel, v_m) end)
             order by l.day, l."createdAt", l.id)
      from public.fin_bank_lines l
      join public.fin_bank_accounts a on a.id = l."accountId"
      left join public.fin_ch_settlements s on s."lineId" = l.id
     where app.fin_ch_line_ok(l.dir, l."articleId") and l.day between v_m and v_end), '[]'::jsonb);
end $$;
revoke all on function public.fin_ch_lines(date) from public, anon;
grant execute on function public.fin_ch_lines(date) to authenticated;

-- ---------- Yozish ----------
-- Hisob-kitob yozuvi. p = { lineId, rev (yozuv bo'lsa), channel, gross, feeMode (net | separate), periodFrom, periodTo, note,
--   remove (true — yozuvni olib tashlash) }. Kim: Direktor, Moliya menejeri, buxgalter.
create or replace function public.fin_ch_settle(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_l public.fin_bank_lines%rowtype; v_s public.fin_ch_settlements%rowtype; v_c public.fin_channels%rowtype;
  v_m date; v_ch text; v_mode text; v_gross numeric; v_fee numeric; v_rate numeric; v_ok boolean; v_from date; v_to date; v_note text;
  v_id text; v_src text; v_x text;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:ch_rights';
  end if;
  if jsonb_typeof(p) is distinct from 'object' or coalesce(p ->> 'lineId', '') = '' then
    raise exception 'Bank qatori ko''rsatilmagan' using errcode = '22023', hint = 'fin:ch_line_missing';
  end if;
  select * into v_l from public.fin_bank_lines where id = p ->> 'lineId';
  if not found then
    raise exception 'Bank qatori topilmadi' using errcode = 'P0002', hint = 'fin:ch_line_missing';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_bank:' || v_l."accountId"));
  select * into v_l from public.fin_bank_lines where id = v_l.id for update;
  if not app.fin_ch_line_ok(v_l.dir, v_l."articleId") then
    raise exception 'Faqat «Ekvayring / Click / Uzum hisob-kitobi» (OP-03) yoki «Bankka topshirish» (OP-02) statiyali kirim qatori — avval qatorni tasniflang'
      using errcode = '22023', hint = 'fin:ch_line_kind';
  end if;
  v_m := app.fin_ch_month_of(v_l.day);
  select * into v_s from public.fin_ch_settlements where "lineId" = v_l.id for update;
  -- audit 2026-12-17 (R8-6): eski va yangi kanal navbati (fin_ch_close bilan bir kalit, tartib bilan) — bank hisobi qulfidan keyin, quyidagi
  --   «yopilganmi?» tekshiruvlaridan oldin. Oldin tekshiruv kanal qulfisiz edi: yopish shu orada o'tib, yopilgan oydan hisob-kitob o'chardi.
  v_ch := nullif(btrim(coalesce(p ->> 'channel', '')), '');
  for v_x in select distinct c.v from unnest(array[v_s.channel, case when not coalesce((p ->> 'remove')::boolean, false) then v_ch end]) c(v)
              where c.v is not null order by 1 loop
    perform pg_advisory_xact_lock(hashtext('iqror_ch:' || v_x));
  end loop;
  if v_s.id is not null and p ? 'rev' and (p ->> 'rev') is distinct from v_s.rev::text then
    raise exception 'Yozuvni boshqa foydalanuvchi o''zgartirdi — ro''yxatni yangilang' using errcode = '40001', hint = 'fin:ch_changed';
  end if;
  if v_s.id is not null and app.fin_ch_closed(v_s.channel, v_m) then
    raise exception '«%» kanalining % oyi yopilgan — avval qayta ochish kerak (faqat Direktor)',
      (select c.name from public.fin_channels c where c.id = v_s.channel), to_char(v_m, 'MM.YYYY') using errcode = '42501', hint = 'fin:ch_closed';
  end if;
  perform app.fin_lock_check(v_l.day, 'Kanal hisob-kitobi');

  if coalesce((p ->> 'remove')::boolean, false) then
    delete from public.fin_ch_settlements where id = v_s.id;
    return jsonb_build_object('ok', true, 'removed', v_s.id is not null);
  end if;

  select * into v_c from public.fin_channels where id = v_ch;
  if not found or not v_c.active then
    raise exception 'Kanal topilmadi' using errcode = '22023', hint = 'fin:ch_channel';
  end if;
  if (v_ch = 'cit') <> (v_l."articleId" = 'OP-02') then
    raise exception '% — % kanali bilan bo''ladi', case when v_l."articleId" = 'OP-02' then 'Bankka topshirilgan naqd' else 'Ekvayring hisob-kitobi' end,
      case when v_l."articleId" = 'OP-02' then '«Bankka topshirilgan naqd»' else 'to''lov (Click, Uzum, Payme, QR, terminal)' end
      using errcode = '22023', hint = 'fin:ch_channel_kind';
  end if;
  if app.fin_ch_closed(v_ch, v_m) then
    raise exception '«%» kanalining % oyi yopilgan — avval qayta ochish kerak (faqat Direktor)', v_c.name, to_char(v_m, 'MM.YYYY')
      using errcode = '42501', hint = 'fin:ch_closed';
  end if;
  if v_m < v_c."startMonth" then
    raise exception '«%» kanali % dan boshlab yuritiladi', v_c.name, to_char(v_c."startMonth", 'MM.YYYY') using errcode = '22023', hint = 'fin:ch_before_start';
  end if;
  v_mode := coalesce(nullif(btrim(coalesce(p ->> 'feeMode', '')), ''), 'net');
  if v_mode not in ('net', 'separate') then
    raise exception 'Komissiya usuli noto''g''ri' using errcode = '22023', hint = 'fin:ch_mode';
  end if;
  begin
    v_gross := case when v_mode = 'separate' then v_l.amount else (p ->> 'gross')::numeric end;
  exception when others then v_gross := null;
  end;
  if v_gross is null or v_gross <> round(v_gross, 2) or v_gross < v_l.amount or v_gross >= 1e12 then
    raise exception 'Yalpi summa bank qatori summasidan (% so''m) kam bo''lmasligi kerak (tiyin aniqligida)', v_l.amount
      using errcode = '22023', hint = 'fin:ch_gross';
  end if;
  -- audit 2026-12-15 (F6): bankka topshirilgan naqd komissiyasiz (§4.8; fin_ch_cfg_save stavkani rad etadi, stavka tekshiruvi esa
  --   stavkasiz kanalda null qaytaradi) — yalpi = bank qatori summasi
  if v_ch = 'cit' and v_gross <> v_l.amount then
    raise exception 'Bankka topshirilgan naqd komissiyasiz — yalpi summa bank qatori summasiga (% so''m) teng bo''lishi kerak', v_l.amount
      using errcode = '22023', hint = 'fin:ch_cit_fee';
  end if;
  begin
    v_from := nullif(p ->> 'periodFrom', '')::date; v_to := nullif(p ->> 'periodTo', '')::date;
  exception when others then
    raise exception 'Davr sanasi noto''g''ri' using errcode = '22023', hint = 'fin:ch_period';
  end;
  if (v_from is null) <> (v_to is null) or v_to < v_from or v_to > v_l.day or v_to - v_from > 31 or v_from < v_c."startMonth" - 31 then
    raise exception 'Qamragan kunlar: «dan» ≤ «gacha» ≤ bank qatori kuni, 31 kungacha' using errcode = '22023', hint = 'fin:ch_period';
  end if;
  -- audit 2026-12-15 (F7): cit davri — bog'langan KO-2 orderi kuni (faqat ma'lumot; cit tavsiyasi boshqa yozuv davriga qaramaydi):
  --   bir kunda ikki KO-2 (ikki topshirish) — ustma-ust emas
  if v_from is not null and v_ch <> 'cit' and exists (select 1 from public.fin_ch_settlements s where s.channel = v_ch and s."lineId" <> v_l.id
                                      and s."periodFrom" <= v_to and s."periodTo" >= v_from) then
    raise exception 'Bu kunlar shu kanalning boshqa hisob-kitobi bilan qamralgan' using errcode = '23505', hint = 'fin:ch_period_used';
  end if;
  v_note := btrim(regexp_replace(coalesce(p ->> 'note', ''), '[[:space:]]+', ' ', 'g'));
  if length(v_note) > 500 then
    raise exception 'Izoh 500 belgidan uzun' using errcode = '22023', hint = 'fin:ch_note';
  end if;
  v_fee := v_gross - v_l.amount;
  v_rate := round(v_fee / v_gross * 100, 4);
  v_ok := app.fin_ch_rate_ok(v_ch, v_mode, v_rate);
  if v_ok is false and length(v_note) < 5 then
    raise exception 'Komissiya stavkasi % %% kutilgan stavkaga (% %%) mos emas — izoh yozing (kamida 5 belgi)',
      trim(to_char(v_rate, 'FM990.0999')), replace(v_c.rates, ';', ' / ') using errcode = '22023', hint = 'fin:ch_note_req';
  end if;
  v_src := case when coalesce(p ->> 'src', '') = 'auto' then 'auto' else 'manual' end;

  if v_s.id is null then
    v_id := 'chs_' || replace(gen_random_uuid()::text, '-', '');
    insert into public.fin_ch_settlements (id, "lineId", channel, net, gross, fee, "feeMode", "periodFrom", "periodTo", rate, "rateOk", src, note,
                                           "createdBy", "createdByName")
      values (v_id, v_l.id, v_ch, v_l.amount, v_gross, v_fee, v_mode, v_from, v_to, v_rate, v_ok, v_src, v_note, v_uid, app.fin_exp_who(v_uid));
  else
    v_id := v_s.id;
    update public.fin_ch_settlements
       set channel = v_ch, net = v_l.amount, gross = v_gross, fee = v_fee, "feeMode" = v_mode, "periodFrom" = v_from, "periodTo" = v_to,
           rate = v_rate, "rateOk" = v_ok, src = v_src, note = v_note, "createdBy" = v_uid, "createdByName" = app.fin_exp_who(v_uid),
           "createdAt" = clock_timestamp(), rev = rev + 1
     where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'settlement', app.fin_ch_set_json(v_id));
end $$;
revoke all on function public.fin_ch_settle(jsonb) from public, anon;
grant execute on function public.fin_ch_settle(jsonb) to authenticated;

-- Tavsiyalarni qabul qilish. p = { month } — oyning hisob-kitob yozuvi yo'q qatorlari: summa topilgan va stavka mos (yoki tekshirilmaydigan)
--   tavsiyalar yoziladi (manba — auto); yopilgan kanal oyi va davr qulfidagi qatorlar o'tkazib yuboriladi.
--   Audit 2026-12-15 (F7): har qator alohida — fin_ch_settle rad etgan tavsiya (masalan kanal shu oydan keyin boshlanadi) butun
--   chaqiruvni bekor qilmaydi: o'tkazib yuboriladi va javobda sababi bilan (failed, 20 tagacha).
create or replace function public.fin_ch_auto(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_m date; v_end date; r record; v_g jsonb; v_ok int := 0; v_skip int := 0; v_lock date; v_fail jsonb := '[]'::jsonb; v_msg text; v_hint text;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501', hint = 'fin:ch_rights';
  end if;
  begin v_m := app.fin_ch_month_of((p ->> 'month')::date); exception when others then v_m := null; end;
  if v_m is null then
    raise exception 'Oy ko''rsatilmagan' using errcode = '22023', hint = 'fin:period';
  end if;
  v_end := (v_m + interval '1 month')::date - 1;
  -- audit 2026-12-17 (R8-6): hisob-kitob yozuvi endi kanal qulfini ham oladi (iqror_bank → iqror_ch). Barcha bank hisoblari oldindan,
  --   tartib bilan qulflanadi — sikl ichida kanal qulfidan keyin boshqa hisob qulfini kutib, bank qatorini o'zgartirayotgan seans bilan
  --   (iqror_bank → trigger iqror_ch) o'zaro qulflanib qolmasin
  for r in select distinct l."accountId" as acc from public.fin_bank_lines l
            where app.fin_ch_line_ok(l.dir, l."articleId") and l.day between v_m and v_end
              and not exists (select 1 from public.fin_ch_settlements s where s."lineId" = l.id)
            order by 1 loop
    perform pg_advisory_xact_lock(hashtext('iqror_bank:' || r.acc));
  end loop;
  select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main';
  for r in select l.id, l.day from public.fin_bank_lines l
            where app.fin_ch_line_ok(l.dir, l."articleId") and l.day between v_m and v_end
              and not exists (select 1 from public.fin_ch_settlements s where s."lineId" = l.id)
            order by l.day, l."createdAt", l.id loop
    v_g := app.fin_ch_guess(r.id);
    if v_g is null or v_g ->> 'gross' is null or (v_g ->> 'rateOk') = 'false' or app.fin_ch_closed(v_g ->> 'channel', v_m)
       or (v_lock is not null and r.day <= v_lock) then
      v_skip := v_skip + 1;
      continue;
    end if;
    begin
      perform public.fin_ch_settle(jsonb_build_object('lineId', r.id, 'channel', v_g ->> 'channel', 'gross', v_g ->> 'gross', 'feeMode', 'net',
                                                      'periodFrom', v_g ->> 'periodFrom', 'periodTo', v_g ->> 'periodTo', 'src', 'auto'));
      v_ok := v_ok + 1;
    exception when others then
      get stacked diagnostics v_msg = message_text, v_hint = pg_exception_hint;
      v_skip := v_skip + 1;
      if jsonb_array_length(v_fail) < 20 then
        v_fail := v_fail || jsonb_build_object('lineId', r.id, 'day', r.day, 'hint', v_hint, 'error', left(v_msg, 300));
      end if;
    end;
  end loop;
  return jsonb_build_object('ok', true, 'settled', v_ok, 'skipped', v_skip, 'failed', v_fail);
end $$;
revoke all on function public.fin_ch_auto(jsonb) from public, anon;
grant execute on function public.fin_ch_auto(jsonb) to authenticated;

-- Kanal oyini yopish. p = { channel, month, note }. Kim: Direktor yoki buxgalter.
create or replace function public.fin_ch_close(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_c public.fin_channels%rowtype; v_m date; v_end date; v_calc jsonb; v_note text; v_n int; v_id text;
begin
  if not (app.is_admin() or app.is_accountant()) then
    raise exception 'Ruxsat yo''q: kanal oyini buxgalter yoki Direktor yopadi' using errcode = '42501', hint = 'fin:ch_close_rights';
  end if;
  select * into v_c from public.fin_channels where id = p ->> 'channel';
  if not found then
    raise exception 'Kanal topilmadi' using errcode = '22023', hint = 'fin:ch_channel';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_ch:' || v_c.id));
  begin v_m := app.fin_ch_month_of((p ->> 'month')::date); exception when others then v_m := null; end;
  if v_m is null then
    raise exception 'Oy ko''rsatilmagan' using errcode = '22023', hint = 'fin:period';
  end if;
  v_end := (v_m + interval '1 month')::date - 1;
  if v_m < v_c."startMonth" then
    raise exception '«%» kanali % dan boshlab yuritiladi', v_c.name, to_char(v_c."startMonth", 'MM.YYYY') using errcode = '22023', hint = 'fin:ch_before_start';
  end if;
  if v_end >= app.fin_today() then
    raise exception 'Oy hali tugamagan — % oyini % dan keyin yopish mumkin', to_char(v_m, 'MM.YYYY'), to_char(v_end, 'DD.MM.YYYY')
      using errcode = '22023', hint = 'fin:ch_month_open';
  end if;
  if app.fin_ch_closed(v_c.id, v_m) then
    raise exception '«%» kanalining % oyi allaqachon yopilgan', v_c.name, to_char(v_m, 'MM.YYYY') using errcode = '23505', hint = 'fin:ch_already';
  end if;
  if v_m > v_c."startMonth" and not app.fin_ch_closed(v_c.id, (v_m - interval '1 month')::date) then
    raise exception 'Avval oldingi oyni (%) yoping', to_char((v_m - interval '1 month')::date, 'MM.YYYY') using errcode = '22023', hint = 'fin:ch_prev_open';
  end if;
  select count(*) into v_n from public.fin_bank_lines l where l.dir = 'in' and l.state <> 'done' and l.day between v_m and v_end;
  if v_n > 0 then
    raise exception 'Shu oyda tasdiqlanmagan bank kirim qatorlari bor (%) — avval «Qatorlar va tasnif»da tasdiqlang', v_n
      using errcode = '22023', hint = 'fin:ch_bank_open';
  end if;
  select count(*) into v_n from public.fin_bank_lines l
   where app.fin_ch_line_ok(l.dir, l."articleId") and l.day between v_m and v_end
     and (l."articleId" = 'OP-02') = (v_c.id = 'cit')
     and not exists (select 1 from public.fin_ch_settlements s where s."lineId" = l.id);
  if v_n > 0 then
    raise exception 'Shu oyda kanali ko''rsatilmagan hisob-kitob qatorlari bor (%) — avval ularga kanal va yalpi summani kiriting', v_n
      using errcode = '22023', hint = 'fin:ch_unsettled';
  end if;
  v_calc := app.fin_ch_month(v_c.id, v_m);
  v_note := btrim(regexp_replace(coalesce(p ->> 'note', ''), '[[:space:]]+', ' ', 'g'));
  if length(v_note) > 500 then
    raise exception 'Izoh 500 belgidan uzun' using errcode = '22023', hint = 'fin:ch_note';
  end if;
  if (v_calc ->> 'needsNote')::boolean and length(v_note) < 5 then
    raise exception 'Qoldiqning % so''mi % kundan eski yoki qoldiq manfiy — sababini izohda yozing (kamida 5 belgi)',
      case when (v_calc ->> 'negative')::boolean then (v_calc ->> 'closing') else (v_calc ->> 'stale') end, v_c."lagDays"
      using errcode = '22023', hint = 'fin:ch_note_req';
  end if;
  v_id := 'chc_' || replace(gen_random_uuid()::text, '-', '');
  insert into public.fin_ch_closes (id, channel, month, opening, debit, credit, fee, closing, recent, stale, note, "closedBy", "closedByName")
    values (v_id, v_c.id, v_m, (v_calc ->> 'opening')::numeric, (v_calc ->> 'debit')::numeric, (v_calc ->> 'credit')::numeric,
            (v_calc ->> 'fee')::numeric, (v_calc ->> 'closing')::numeric, (v_calc ->> 'recent')::numeric, (v_calc ->> 'stale')::numeric,
            v_note, v_uid, app.fin_exp_who(v_uid));
  return jsonb_build_object('ok', true, 'close', (select to_jsonb(x) from public.fin_ch_closes x where x.id = v_id));
end $$;
revoke all on function public.fin_ch_close(jsonb) from public, anon;
grant execute on function public.fin_ch_close(jsonb) to authenticated;

-- Kanal oyini qayta ochish. p = { channel, month, reason }. Faqat Direktor; keyingi oy yopiq bo'lsa — rad.
create or replace function public.fin_ch_reopen(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_m date; v_reason text; v_x public.fin_ch_closes%rowtype;
begin
  if not app.is_admin() then
    raise exception 'Ruxsat yo''q: kanal oyini faqat Direktor qayta ochadi' using errcode = '42501', hint = 'fin:ch_reopen_rights';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_ch:' || coalesce(p ->> 'channel', '')));
  begin v_m := app.fin_ch_month_of((p ->> 'month')::date); exception when others then v_m := null; end;
  select * into v_x from public.fin_ch_closes x where x.channel = p ->> 'channel' and x.month = v_m and x."reopenedAt" is null for update;
  if not found then
    raise exception 'Bu kanal oyi yopilmagan' using errcode = 'P0002', hint = 'fin:ch_not_closed';
  end if;
  v_reason := btrim(regexp_replace(coalesce(p ->> 'reason', ''), '[[:space:]]+', ' ', 'g'));
  if length(v_reason) < 5 or length(v_reason) > 500 then
    raise exception 'Qayta ochish sababini yozing (5–500 belgi)' using errcode = '22023', hint = 'fin:ch_reason';
  end if;
  if app.fin_ch_closed(v_x.channel, (v_m + interval '1 month')::date) then
    raise exception 'Keyingi oy (%) yopilgan — avval uni qayta oching', to_char((v_m + interval '1 month')::date, 'MM.YYYY')
      using errcode = '22023', hint = 'fin:ch_next_closed';
  end if;
  update public.fin_ch_closes set "reopenedAt" = clock_timestamp(), "reopenedBy" = v_uid, "reopenedByName" = app.fin_exp_who(v_uid), "reopenReason" = v_reason
   where id = v_x.id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.fin_ch_reopen(jsonb) from public, anon;
grant execute on function public.fin_ch_reopen(jsonb) to authenticated;

-- Kanal sozlamasi. p = { id, rev, words, partyStir, partyAccount, rates, rateTol, lagDays, openingBalance, active }.
--   Kim: Direktor yoki buxgalter. Boshlang'ich qoldiq — kanalda yopilgan oy bo'lmasa (fin:ch_opening_locked).
create or replace function public.fin_ch_cfg_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_c public.fin_channels%rowtype; v_words text; v_stir text; v_acc text; v_rates text; v_tol numeric; v_lag int;
        v_open numeric; v_active boolean; w text; v_bad text;
begin
  if not (app.is_admin() or app.is_accountant()) then
    raise exception 'Ruxsat yo''q: kanal sozlamasini buxgalter yoki Direktor o''zgartiradi' using errcode = '42501', hint = 'fin:ch_cfg_rights';
  end if;
  select * into v_c from public.fin_channels where id = p ->> 'id' for update;
  if not found then
    raise exception 'Kanal topilmadi' using errcode = '22023', hint = 'fin:ch_channel';
  end if;
  if p ? 'rev' and (p ->> 'rev') is distinct from v_c.rev::text then
    raise exception 'Sozlamani boshqa foydalanuvchi o''zgartirdi — yangilang' using errcode = '40001', hint = 'fin:ch_cfg_changed';
  end if;
  v_words := case when p ? 'words' then btrim(regexp_replace(coalesce(p ->> 'words', ''), '[[:space:]]+', ' ', 'g')) else v_c.words end;
  if length(v_words) > 1000 then
    raise exception 'Iboralar 1000 belgidan uzun' using errcode = '22023', hint = 'fin:ch_words';
  end if;
  foreach w in array string_to_array(v_words, ';') loop
    if btrim(w) <> '' and length(btrim(w)) < 3 then
      raise exception 'Har ibora kamida 3 belgi: «%»', btrim(w) using errcode = '22023', hint = 'fin:ch_words';
    end if;
  end loop;
  v_stir := case when p ? 'partyStir' then regexp_replace(coalesce(p ->> 'partyStir', ''), '\D', '', 'g') else v_c."partyStir" end;
  if v_stir !~ '^([0-9]{9}|[0-9]{14})?$' then
    raise exception 'STIR — 9 raqam (yoki JShShIR — 14)' using errcode = '22023', hint = 'fin:ch_stir';
  end if;
  v_acc := case when p ? 'partyAccount' then regexp_replace(coalesce(p ->> 'partyAccount', ''), '\D', '', 'g') else v_c."partyAccount" end;
  if v_acc !~ '^([0-9]{20})?$' then
    raise exception 'Hisob raqami — 20 raqam' using errcode = '22023', hint = 'fin:ch_account';
  end if;
  v_rates := case when p ? 'rates' then regexp_replace(replace(coalesce(p ->> 'rates', ''), ',', '.'), '[[:space:]]+', '', 'g') else v_c.rates end;
  select string_agg(x, ';') into v_bad from unnest(string_to_array(v_rates, ';')) x
   where x <> '' and (x !~ '^[0-9]{1,2}(\.[0-9]{1,3})?$' or x::numeric > 10);
  if v_bad is not null or cardinality(string_to_array(nullif(v_rates, ''), ';')) > 5 then
    raise exception 'Stavkalar — 0 dan 10 gacha foiz, ";" bilan, 5 tagacha (masalan 0.2;1)' using errcode = '22023', hint = 'fin:ch_rates';
  end if;
  v_rates := coalesce((select string_agg(trim(to_char(r, 'FM990.999'), '.'), ';' order by r) from (select distinct x::numeric as r
                                 from unnest(string_to_array(v_rates, ';')) x where x <> '') z), '');
  if v_c.id = 'cit' and v_rates <> '' then
    raise exception 'Bankka topshirilgan naqd uchun komissiya stavkasi yo''q' using errcode = '22023', hint = 'fin:ch_rates';
  end if;
  begin
    v_tol := case when p ? 'rateTol' then (p ->> 'rateTol')::numeric else v_c."rateTol" end;
    v_lag := case when p ? 'lagDays' then (p ->> 'lagDays')::int else v_c."lagDays" end;
    v_open := case when p ? 'openingBalance' then coalesce(nullif(p ->> 'openingBalance', '')::numeric, 0) else v_c."openingBalance" end;
  exception when others then
    raise exception 'Son noto''g''ri' using errcode = '22023', hint = 'fin:ch_number';
  end;
  if v_tol is null or v_tol < 0 or v_tol > 1 then
    raise exception 'Stavka bardoshi — 0 dan 1 foiz punktigacha' using errcode = '22023', hint = 'fin:ch_tol';
  end if;
  if v_lag is null or v_lag < 0 or v_lag > 15 then
    raise exception '«Yo''lda» kunlari — 0 dan 15 gacha' using errcode = '22023', hint = 'fin:ch_lag';
  end if;
  if v_open <> round(v_open, 2) or abs(v_open) >= 1e12 then
    raise exception 'Boshlang''ich qoldiq noto''g''ri' using errcode = '22023', hint = 'fin:ch_number';
  end if;
  if v_open <> v_c."openingBalance" and exists (select 1 from public.fin_ch_closes x where x.channel = v_c.id and x."reopenedAt" is null) then
    raise exception 'Kanalda yopilgan oy bor — boshlang''ich qoldiqni o''zgartirib bo''lmaydi' using errcode = '42501', hint = 'fin:ch_opening_locked';
  end if;
  v_active := case when p ? 'active' then coalesce((p ->> 'active')::boolean, true) else v_c.active end;
  update public.fin_channels
     set words = v_words, "partyStir" = v_stir, "partyAccount" = v_acc, rates = v_rates, "rateTol" = v_tol, "lagDays" = v_lag,
         "openingBalance" = v_open, active = v_active, rev = rev + 1, "updatedAt" = now(), "updatedBy" = v_uid
   where id = v_c.id;
  return jsonb_build_object('ok', true, 'channel', (select to_jsonb(c) from public.fin_channels c where c.id = v_c.id));
end $$;
revoke all on function public.fin_ch_cfg_save(jsonb) from public, anon;
grant execute on function public.fin_ch_cfg_save(jsonb) to authenticated;

notify pgrst, 'reload schema';
