\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-sync.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F4.3 (reliz 37): SVERKA-PROVODKACHI — eski va onlayn manbalardan bosh kitobga deterministik provodka; versiyalash; muammolar
--   ro'yxati; tungi sverka. Reja: «Sverka-provodkachi + tungi sverka; versiyalash; muammolar ro‘yxati; sintetik model SQL testi»;
--   qabul mezoni: «Ikki ishga tushirish — 0 o‘zgarish». §4.17: «eski va onlayn manbalar deterministik sverka-provodkachi orqali
--   (storno + versiya; qulflangan davr — joriy davrda tuzatma); provodka triggerlari yo‘q».
--
-- Qanday ishlaydi (app.fin_gl_sync): har ishga tushirishda manbalardan KERAKLI yozuvlar to'plami hisoblanadi (sana + qatorlar), so'ng
--   bosh kitobdagi shu manba kalitining amaldagi versiyasi bilan solishtiriladi:
--     • yozuv kerak, bosh kitobda yo'q — yangi versiya yoziladi;
--     • qatorlar (yoki o'zgartirsa bo'ladigan sana) farq qiladi — amaldagi versiya storno qilinadi (ochiq oy — qizil storno o'sha kunga,
--       qulflangan davr — bugungi teskari yozuv), keyin yangi versiya; manba kaliti (turi, id, hodisa, versiya), storno — hodisa + '_x';
--     • manba yo'qoldi / bekor qilindi — amaldagi versiya storno qilinadi;
--     • bir xil — hech narsa (shuning uchun ikkinchi ishga tushirish 0 o'zgarish).
--   Kerakli sana yopilgan kunda yoki qulflangan oyda bo'lsa — yozuv bugungi sana bilan (joriy davrda tuzatma); keyingi ishga
--   tushirishlarda bu farq o'zgarish hisoblanmaydi (qulflangan sanaga baribir yozib bo'lmaydi). Kelajakdagi sana — hali kerak emas.
--   Avvalgi versiya keyingi davrda teskari yozuv bilan tuzatilgan bo'lsa — keyingi versiyalar o'sha teskari yozuv kunidan oldinga
--   qaytmaydi (oy keyin qayta ochilsa ham): eski versiya o'z oyida qolgani uchun aks holda manba o'sha oyda ikki marta sanalardi
--   (audit 2026-12-17, R6-1; oy yopishning MC-1 «sync» tekshiruvi ham shunday — fin-gl-close.sql).
--   Har manba alohida (xato — muammolar ro'yxatida, qolganlari yoziladi).
--
-- Manbalar (§4.6; kassa hujjatlari — F4.2 o'zi yozadi; maosh PR-24…27 — F4.7, fin-gl-payroll.sql: payroll / accr, payroll / tax):
--   invoice / accr   PR-01…06: birinchi hisoblangan kun (billedFrom, bo'lmasa oyning 1-kuni): Dt 4010 Kt 9030 yalpi (IN-01);
--                    chegirmalar (F2.7 discountParts) — Dt 9050 (IN-05, T = tur) Kt 4010; bemor kuni (sick) — Dt 9030 Kt 4010 (FD-32:
--                    9030 storno); 'other' — 9050 + muammo (buxgalter tasnifi). Kelgusi oy fakturasiga oldindan to'langan pul (taqsimot
--                    hisobvarag'i 6310, to'lov / KO-1 amalda; bo'lingan to'lov bolasi — ota to'lov bo'yicha; boshlang'ich qoldiq suratidagi
--                    taqsimotsiz to'langan qism ham — audit 2026-12-15) — shu yozuvda Dt 6310 Kt 4010 (PR-08). Qayta narxlash, to'lovdan keyingi
--                    chegirma — yangi versiya; bekor qilingan / o'chirilgan faktura — storno (PR-06).
--   invoice / cancel boshlanishdan oldingi faktura boshlanishdan keyin bekor qilinsa (o'zgarishlar jurnali bo'yicha kun) — teskari yozuv.
--   payment / recv   PR-09, PR-10, PR-13: Click, Uzum, Payme, QR, terminal (fin_channels) — kassa kuni (app.pay_rday): Dt 5710
--                    [CH kanal] (IN-01) Kt taqsimot bo'yicha 4010 / 6310 (F3.7; bo'lingan to'lov — bolalarining taqsimoti); avansdan
--                    fakturaga qo'llangan qism — Dt 6310 Kt 4010 (PR-08). Biriktirilmagan (unmatched) — Kt 6390 (OP-16).
--                    Qaytarib berilgan biriktirilmagan ('refunded') — tushum qoladi (Kt 6390; qaytarish hujjati Dt 6390; audit 2026-12-15).
--   payment / rev    PR-16: provayder qaytarishi — qaytarilgan kuni, tushum qatorlari teskari.
--   payment / match  PR-13: boshlang'ich qoldiqdagi (6390) aniqlanmagan tushum boshlanishdan keyin biriktirildi — biriktirilgan kuni Dt 6390
--                    [PAY] / Kt taqsimot bo'yicha 4010 / 6310 (audit 2026-12-17, R6-6).
--   credit / apply   PR-08: yangi pulsiz avans qo'llash (apply_payment(…, 0, 'credit') — credit_ledger 'applied'): Dt 6310 Kt 4010.
--   credit / reattr  PR-19: avans o'quvchilar o'rtasida ko'chirildi (reattribute_avans): Dt 6310 [S1] Kt 6310 [S2] + qo'llangan qismi PR-08.
--   credit / sick    PR-04: bemor kuni krediti avansga (sick_note_refund): Dt 9030 [T sick] Kt 6310.
--   credit / recompute PR-04: to'langan faktura narxi tushdi / holat bo'yicha bekor — ortiqcha to'lov avansga: Dt 4010 Kt 6310 (audit
--                    2026-12-17, R4-1 / R4-2 / R6-6).
--   bank_line / post BANK (F3.2–F3.5, faqat tasdiqlangan qatorlar): hisob 5110 (karta — 5530) ↔ statiya hisobvarag'i, C = kontragent;
--                    bank orqali to'lovga bog'langan — o'sha to'lov taqsimoti (PR-11/14); xarajat hujjatiga bog'langan — hujjat
--                    qatorlari; OP-03 — kanal hisob-kitobi (Dt 5110 sof + Dt 9430 EX-41 komissiya Kt 5710 yalpi, PR-12); OP-04 — o'z
--                    hisoblari orasida (bank tomonidan bir marta); OP-06 karta — Dt 4230 [E egasi] Kt 5530; KO-1 «Bankdan naqd» ga
--                    bog'langan qator — yozilmaydi (KO-1 yozadi); o'quv to'lovi (IN-01…03) to'lovga bog'lanmagan — 6390 + muammo.
--   exp_doc / post   «Buxgalteriya» xarajat hujjati: karta cheki — Dt statiya hisobvarag'i Kt 4230 [E — karta egasi] (avans hisoboti
--                    o'rnida); orderisiz naqd — Kt 5010; bank o'tkazmasi — bank qatoridan (bu yerda yozilmaydi).
--   Hech qachon: payroll__YYYY-MM, kutilayotgan / bekor to'lovlar, 'reattr' va bo'lingan to'lov bolalari naqd sifatida ('reattr' —
--   faqat PR-19 avans ko'chirmasi, yuqorida), fakturadagi 'credit' / 'cash' provayderi, moliya auditining fix_ yo'li, add_credit /
--   adjust_credit (PR-20 — sabab bilan qo'lda jurnal).
--   4010 va 6310: o'quvchi bo'yicha birgalikda (sof) to'g'ri; kredit qoldiqni 6310 ga taqdimot uchun o'tkazish — oy yopishda (MC-6).
--
-- Muammolar ro'yxati (public.gl_sync_problems): har ishga tushirish joriy muammolarni yozadi (kalit — tur + manba), yo'qolgani —
--   «hal bo'ldi» (resolvedAt). Daraja: error (yozilmadi), warn (yozildi, lekin tekshirish kerak / hali yozilmaydi), info.
-- Ishga tushirishlar (public.gl_sync_runs): kim / qachon / natija. Bir vaqtda bitta (maslahat qulfi; band bo'lsa — busy).
-- RPC: fin_gl_sync_run(p) — Direktor yoki buxgalter (p.dryRun — faqat hisoblaydi, hech narsa yozmaydi); fin_gl_sync_state() — o'qish
--   (Direktor, Moliya menejeri, buxgalter): oxirgi ishga tushirishlar va ochiq muammolar.
-- Tungi sverka: app.fin_gl_sync_night() — kunlik zaxira skripti (migration/deploy/backup.sh, 03:30) zaxiradan keyin chaqiradi;
--   deploy oxirida ham bir marta. Bosh kitob boshlanmagan bo'lsa — hech narsa.
-- Qulf tartibi: iqror_gl_sync (eksklyuziv, try) → bosh kitob (fin_org FOR SHARE, oy FOR SHARE, yil qulfi).
-- =====================================================================================================================

-- ---------- Jadvallar ----------
create table if not exists public.gl_sync_runs (
  id            text primary key,
  trigger       text not null check (trigger in ('manual', 'night', 'deploy', 'test')),
  dry           boolean not null default false,
  "startedAt"   timestamptz not null default now(),
  "finishedAt"  timestamptz,
  result        jsonb not null default '{}'::jsonb,
  "runBy"       text,
  "runByName"   text not null default ''
);
create index if not exists gl_sync_runs_started_idx on public.gl_sync_runs ("startedAt" desc);

create table if not exists public.gl_sync_problems (
  key           text primary key check (length(key) between 3 and 200),
  kind          text not null check (kind ~ '^[a-z][a-z0-9_]{1,40}$'),
  level         text not null check (level in ('error', 'warn', 'info')),
  "sourceType"  text,
  "sourceId"    text,
  day           date,
  amount        numeric,
  message       text not null default '' check (length(message) <= 500),
  "firstSeen"   timestamptz not null default now(),
  "lastSeen"    timestamptz not null default now(),
  "resolvedAt"  timestamptz
);
create index if not exists gl_sync_problems_open_idx on public.gl_sync_problems (level, kind) where "resolvedAt" is null;

do $$ declare t text; begin
  foreach t in array array['gl_sync_runs', 'gl_sync_problems'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t || '_sel', t);
    execute format('create policy %I on public.%I for select using (app.is_admin() or app.fin_list2())', t || '_sel', t);
  end loop;
end $$;

-- ---------- Qator yordamchilari ----------
-- Tahlil: bo'sh / null qiymatlar tashlanadi, qiymat — matn (≤ 120).
create or replace function app.fin_gl_an(p jsonb) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_object_agg(e.key, to_jsonb(left(btrim(e.value #>> '{}'), 120))), '{}'::jsonb)
    from jsonb_each(coalesce(p, '{}'::jsonb)) e
   where jsonb_typeof(e.value) in ('string', 'number') and btrim(e.value #>> '{}') <> ''
$$;
revoke all on function app.fin_gl_an(jsonb) from public, anon, authenticated;

create or replace function app.fin_gl_ln(p_acc text, p_dt numeric, p_kt numeric, p_art text, p_an jsonb) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select jsonb_build_object('account', p_acc, 'debit', round(coalesce(p_dt, 0), 2), 'credit', round(coalesce(p_kt, 0), 2),
                            'articleId', nullif(p_art, ''), 'analytics', app.fin_gl_an(p_an))
$$;
revoke all on function app.fin_gl_ln(text, numeric, numeric, text, jsonb) from public, anon, authenticated;

-- Kanonik ko'rinish: bir xil (hisobvaraq, tomon, statiya, tahlil) qatorlar qo'shiladi, 0 lar tashlanadi, tartib qat'iy.
--   Kerakli va mavjud yozuv shu ko'rinishda solishtiriladi.
create or replace function app.fin_gl_norm(p_lines jsonb) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  with l as (
    select x ->> 'account' as a, nullif(x ->> 'articleId', '') as r, app.fin_gl_an(x -> 'analytics') as n,
           coalesce(nullif(x ->> 'debit', '')::numeric, 0) as d, coalesce(nullif(x ->> 'credit', '')::numeric, 0) as c
      from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) x
  ), g as (
    select a, r, n, (d <> 0) as dside, trim_scale(sum(d)) as d, trim_scale(sum(c)) as c
      from l where d <> 0 or c <> 0 group by a, r, n, (d <> 0)
  )
  select coalesce(jsonb_agg(jsonb_build_object('account', a, 'debit', d, 'credit', c, 'articleId', r, 'analytics', n)
                            order by a, dside desc, r nulls first, n::text, d, c) filter (where d <> 0 or c <> 0), '[]'::jsonb)
    from g
$$;
revoke all on function app.fin_gl_norm(jsonb) from public, anon, authenticated;

create or replace function app.fin_gl_entry_norm(p_entry text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select app.fin_gl_norm(coalesce(jsonb_agg(jsonb_build_object('account', l.account, 'debit', l.debit, 'credit', l.credit,
                                                                'articleId', l."articleId", 'analytics', l.analytics)), '[]'::jsonb))
    from public.gl_lines l where l."entryId" = p_entry
$$;
revoke all on function app.fin_gl_entry_norm(text) from public, anon, authenticated;

-- Kunga yozsa bo'ladimi: boshlanishdan keyin, bugundan oldin, kun yopilmagan va oy qulflanmagan.
create or replace function app.fin_gl_day_open(p_day date) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select p_day is not null and p_day >= app.fin_gl_start() and p_day <= app.fin_today()
     and not exists (select 1 from public.fin_org o where o.id = 'main' and o."lockedThrough" is not null and p_day <= o."lockedThrough")
     and not exists (select 1 from public.gl_periods p where p.id = to_char(p_day, 'YYYY-MM') and p.status = 'locked')
$$;
revoke all on function app.fin_gl_day_open(date) from public, anon, authenticated;

-- Statiya → bosh kitob hisobvarag'i (statiya kartasidagi accountCode).
create or replace function app.fin_gl_art_acc(p_art text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select nullif(a."accountCode", '') from public.fin_articles a where a.id = p_art
$$;
revoke all on function app.fin_gl_art_acc(text) from public, anon, authenticated;

-- ---------- Kerakli yozuvlar (manbalardan) ----------
-- pg_temp.gl_want (manba turi, id, hodisa, kun, sana o'zgartirsa bo'ladimi (fixed), asos, qatorlar) va pg_temp.gl_prob (muammolar).
create or replace function app.fin_gl_prob(p_kind text, p_level text, p_stype text, p_sid text, p_day date, p_amount numeric, p_msg text)
returns void language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  insert into pg_temp.gl_prob (key, kind, level, stype, sid, day, amount, msg)
  values (left(p_kind || ':' || coalesce(p_stype, '') || ':' || coalesce(p_sid, ''), 200), p_kind, p_level, p_stype, p_sid, p_day, p_amount,
          left(coalesce(p_msg, ''), 500))
  on conflict (key) do nothing;
end $$;
revoke all on function app.fin_gl_prob(text, text, text, text, date, numeric, text) from public, anon, authenticated;

-- To'lov taqsimoti qatorlari (kredit tomoni): F3.7 taqsimoti; yo'q yoki summa mos kelmasa — butun summa 4010 (muammo bilan).
--   p_sign 1 — tushum (Kt 4010/6310), -1 — qaytarish (Dt). p_credit — avansdan qo'llangan qism (Dt 6310 Kt 4010) qo'shilsinmi.
create or replace function app.fin_gl_pay_lines(p_pid text, p_sid text, p_inv text, p_amount numeric, p_unmatched boolean,
                                                p_credit boolean, p_stype text, p_srcid text, p_day date)
returns jsonb language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v jsonb := '[]'::jsonb; v_sum numeric; r record;
begin
  if p_unmatched then
    return jsonb_build_array(app.fin_gl_ln('6390', 0, p_amount, null, jsonb_build_object('PAY', p_pid)));
  end if;
  select coalesce(sum(a."fromCash"), 0) into v_sum from pg_temp.gl_alloc a where a.base = p_pid;
  if v_sum = 0 or abs(v_sum - p_amount) >= 0.01 then
    if v_sum = 0 then
      perform app.fin_gl_prob('pay_no_alloc', 'warn', p_stype, p_srcid, p_day, p_amount,
        'To''lov taqsimoti (qaysi faktura / avans) yo''q — butun summa 4010 ga yozildi');
    else
      perform app.fin_gl_prob('pay_alloc_mismatch', 'warn', p_stype, p_srcid, p_day, p_amount,
        'Taqsimot jami (' || trim_scale(v_sum) || ') to''lov summasiga teng emas — butun summa 4010 ga yozildi');
    end if;
    return jsonb_build_array(app.fin_gl_ln('4010', 0, p_amount, null, jsonb_build_object('S', p_sid, 'INV', p_inv, 'PAY', p_pid)));
  end if;
  for r in select a.* from pg_temp.gl_alloc a where a.base = p_pid order by a.id loop
    if r."fromCash" > 0 then
      v := v || app.fin_gl_ln(case when r.account = '6310' then '6310' else '4010' end, 0, r."fromCash", null,
                              jsonb_build_object('S', r."studentId", 'INV', r."invoiceId", 'M', r.month, 'PAY', p_pid));
    end if;
    if p_credit and r."fromCredit" > 0 and coalesce(r.account, '4010') <> '6310' then
      v := v || app.fin_gl_ln('6310', r."fromCredit", 0, null, jsonb_build_object('S', r."studentId", 'INV', r."invoiceId", 'T', 'credit_applied'))
             || app.fin_gl_ln('4010', 0, r."fromCredit", null, jsonb_build_object('S', r."studentId", 'INV', r."invoiceId", 'M', r.month));
    end if;
  end loop;
  return v;
end $$;
revoke all on function app.fin_gl_pay_lines(text, text, text, numeric, boolean, boolean, text, text, date) from public, anon, authenticated;

-- Qatorlarni teskari qilish (debet ↔ kredit).
create or replace function app.fin_gl_swap(p_lines jsonb) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_agg(x || jsonb_build_object('debit', x -> 'credit', 'credit', x -> 'debit')), '[]'::jsonb)
    from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) x
$$;
revoke all on function app.fin_gl_swap(jsonb) from public, anon, authenticated;

-- Avans ko'chirmasi (reattribute_avans) — boshlanishdan p_to paytigacha: manba, qabul qiluvchi, summa va uning ochiq fakturalariga darhol
--   qo'llangan qismi (used), amal vaqti. p_sid — faqat shu qabul qiluvchi (bo'sh — hammasi).
create or replace function app.fin_reattr_used(p_start date, p_to timestamptz, p_sid text default null)
returns table(id text, sfrom text, sto text, amount numeric, used numeric, at timestamptz)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select p.id, (select o."studentId" from public.payments o where o.id = left(p.id, length(p.id) - 3) || ':out'), p."studentId", p.amount,
         greatest(p.amount - (select coalesce(sum(l.delta), 0) from public.credit_ledger l
                               where l."studentId" = p."studentId" and l.provider = 'reattr' and l.reason in ('overpay', 'applied') and l.at = x.at), 0), x.at
    from public.payments p
    cross join lateral (select coalesce((select ap."createdAt" from public.applied_payments ap where ap.id = left(p.id, length(p.id) - 3)), p."createdAt") as at) x
   where p.provider = 'reattr' and p.id like 'reattr:%:in' and coalesce(p.amount, 0) > 0 and coalesce(p.status, '') in ('applied', 'paid', 'confirmed')
     and (p_sid is null or p."studentId" = p_sid)
     and app.pay_rday(p."createdAt", p."receivedAt", p.raw) >= p_start and p."createdAt" <= p_to
$$;
revoke all on function app.fin_reattr_used(date, timestamptz, text) from public, anon, authenticated;

-- Bitta amalda (p_at — tranzaksiya vaqti) o'quvchi avansidan qaysi fakturaga qancha qo'llangani: avans jurnalida faktura yozilmaydi,
--   shuning uchun o'zgarishlar jurnalidan (invoices."paidAmount" o'sishi, shu payt) olinadi; shu amaldagi pul taqsimoti (payment_allocations)
--   ayiriladi. Jami p_amount ga aniq teng bo'lmasa — hech narsa qaytarmaydi (chaqiruvchi ehtiyot yo'lini tanlaydi).
create or replace function app.fin_credit_moves(p_sid text, p_at timestamptz, p_amount numeric)
returns table(inv text, month text, amount numeric)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with d as (
    select i.id, i.month,
           coalesce((select sum(greatest(0, coalesce(nullif(c.changes -> 'paidAmount' ->> 1, '')::numeric, 0) - coalesce(nullif(c.changes -> 'paidAmount' ->> 0, '')::numeric, 0)))
                       from public.change_log c
                      where c.tbl = 'invoices' and c.row_id = i.id and c.op = 'UPDATE' and c.at = p_at and c.changes ? 'paidAmount'), 0)
           - coalesce((select sum(a."fromCash" + a."fromCredit") from public.payment_allocations a where a."invoiceId" = i.id and a."createdAt" = p_at), 0) as amt
      from public.invoices i where i."studentId" = p_sid)
  select d.id, d.month, d.amt from d
   where d.amt > 0 and abs((select sum(x.amt) from d x where x.amt > 0) - p_amount) < 0.01
$$;
revoke all on function app.fin_credit_moves(text, timestamptz, numeric) from public, anon, authenticated;

create or replace function app.fin_gl_sync_want() returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_start date := app.fin_gl_start(); v_today date := app.fin_today();
  r record; d record; v_day date; v_lines jsonb; v_gross numeric; v_parts jsonb; v_psum numeric; v_k text; v_v numeric;
  v_an jsonb; v_pre numeric; v_ch text; v_acc text; v_main text; v_x text; v_art text; v_oa record; v_hold text; v_n int;
  v_dsum numeric; v_card_only text; v_un boolean; v_snap text; v_sat timestamptz; v_opre jsonb;
begin
  if to_regclass('pg_temp.gl_want') is null then
    create temp table gl_want (stype text, sid text, skind text, day date, fixed boolean, basis text, lines jsonb,
                               primary key (stype, sid, skind)) on commit drop;
    create temp table gl_prob (key text primary key, kind text, level text, stype text, sid text, day date, amount numeric, msg text) on commit drop;
    create temp table gl_alloc (id text, base text, "studentId" text, "invoiceId" text, month text, "fromCash" numeric, "fromCredit" numeric,
                                account text) on commit drop;
  end if;
  truncate pg_temp.gl_want; truncate pg_temp.gl_prob; truncate pg_temp.gl_alloc;
  if v_start > v_today then return; end if;

  -- naqdsiz to'lov taqsimoti (bo'lingan to'lov bolalari — ota to'lov kaliti bilan)
  insert into pg_temp.gl_alloc
  select a.id, split_part(a."paymentId", ':s:', 1), a."studentId", a."invoiceId", a.month, coalesce(a."fromCash", 0), coalesce(a."fromCredit", 0), a.account
    from public.payment_allocations a where a."docId" is null and a."paymentId" is not null;

  -- Boshlang'ich qoldiq (F4.4) suratdagi kelgusi oylar fakturalariga to'langan pulni 6310 ga qo'ygan (oyi surat oyidan keyin — «paid»):
  --   amaldagi boshlang'ich qoldiqning surati, u yo'q bo'lsa — boshlanishdan oldingi kunning oxirgi surati. Shu fakturalar hisoblanganda
  --   taqsimotsiz qism (eski naqd / F3.7 dan oldingi to'lov, pulsiz avans) ham 6310 dan yopiladi (audit 2026-12-15, GL-3).
  select s.id into v_snap from public.fin_snapshots s where s."asOfDay" = v_start - 1 order by s.version desc limit 1;
  if to_regclass('public.gl_openings') is not null then   -- (fin-gl-opening.sql zanjirda keyin; deploy sverkasi undan oldin ham ishlaydi)
    select coalesce((select o."snapshotId" from public.gl_openings o
                      where o."glStart" = v_start and o.status <> 'void' and o."snapshotId" is not null limit 1), v_snap) into v_snap;
  end if;
  select s."createdAt", (select jsonb_object_agg(iv ->> 'id', (iv ->> 'paid')::numeric)
                           from jsonb_array_elements(case when jsonb_typeof(s.payload -> 'students') = 'array' then s.payload -> 'students' else '[]' end) st,
                                jsonb_array_elements(case when jsonb_typeof(st -> 'invoices') = 'array' then st -> 'invoices' else '[]' end) iv
                          where iv ->> 'id' is not null and iv ->> 'month' > coalesce(s.payload ->> 'month', to_char(v_start - 1, 'YYYY-MM'))
                            and coalesce((iv ->> 'paid')::numeric, 0) > 0)
    into v_sat, v_opre from public.fin_snapshots s where s.id = v_snap;
  v_opre := coalesce(v_opre, '{}'::jsonb);

  -- ===== 1) Fakturalar: hisoblash (PR-01…06, PR-08) =====
  for r in select i.* from public.invoices i
            where coalesce(i.status, '') not in ('canceled', 'cancelled', 'reversed') and coalesce(i.month, '') ~ '^\d{4}-(0[1-9]|1[0-2])$'
            order by i.id loop
    v_day := greatest((r.month || '-01')::date, coalesce(app.fin_text_day(r."billedFrom"), (r.month || '-01')::date));
    if to_char(v_day, 'YYYY-MM') <> r.month then v_day := (r.month || '-01')::date; end if;
    if v_day < v_start or v_day > v_today then continue; end if;
    v_parts := case when jsonb_typeof(r."discountParts") = 'object' then r."discountParts" else '{}'::jsonb end;
    select coalesce(sum(case when jsonb_typeof(e.value) = 'number' then (e.value #>> '{}')::numeric else 0 end), 0) into v_psum
      from jsonb_each(v_parts) e;
    v_gross := coalesce(r."grossAmount", coalesce(r.amount, 0) + v_psum);
    if r."grossAmount" is null and coalesce(r.discount, 0) > 0 and v_psum = 0 then
      perform app.fin_gl_prob('inv_no_parts', 'warn', 'invoice', r.id, v_day, r.discount, 'Faktura chegirmasi tarkibi (F2.7) yo''q — chegirma yalpi daromaddan ayirilgan holda yozildi');
    end if;
    if abs(v_gross - v_psum - coalesce(r.amount, 0)) >= 0.01 then
      perform app.fin_gl_prob('inv_parts', 'warn', 'invoice', r.id, v_day, v_gross - v_psum - coalesce(r.amount, 0),
        'Yalpi − chegirmalar faktura summasiga teng emas — farq «boshqa» chegirma (yoki yalpi) sifatida yozildi');
      if v_gross - v_psum > coalesce(r.amount, 0) then
        v_parts := v_parts || jsonb_build_object('other', coalesce((v_parts ->> 'other')::numeric, 0) + (v_gross - v_psum - coalesce(r.amount, 0)));
      else
        v_gross := coalesce(r.amount, 0) + v_psum;
      end if;
    end if;
    if v_gross <= 0 then continue; end if;
    v_an := jsonb_build_object('S', r."studentId", 'INV', r.id, 'M', r.month);
    v_lines := jsonb_build_array(app.fin_gl_ln('4010', v_gross, 0, null, v_an), app.fin_gl_ln('9030', 0, v_gross, 'IN-01', v_an));
    for v_k, v_v in select e.key, (e.value #>> '{}')::numeric from jsonb_each(v_parts) e where jsonb_typeof(e.value) = 'number' order by e.key loop
      if v_v is null or v_v = 0 then continue; end if;
      if v_k = 'sick' then
        v_lines := v_lines || app.fin_gl_ln('9030', v_v, 0, 'IN-01', v_an || jsonb_build_object('T', 'sick')) || app.fin_gl_ln('4010', 0, v_v, null, v_an);
      else
        v_lines := v_lines || app.fin_gl_ln('9050', v_v, 0, 'IN-05', v_an || jsonb_build_object('T', v_k)) || app.fin_gl_ln('4010', 0, v_v, null, v_an);
        if v_k = 'other' then
          perform app.fin_gl_prob('inv_other', 'info', 'invoice', r.id, v_day, v_v, 'Chegirmaning «boshqa» qismi — buxgalter tasnifi kerak (9050)');
        end if;
      end if;
    end loop;
    -- kelgusi oy fakturasiga oldindan to'langan pul (taqsimotda 6310): amaldagi to'lov / KO-1. Bo'lingan to'lov bolasining taqsimoti —
    --   ota to'lov bo'yicha (tushum ham ota kaliti bilan yoziladi: gl_alloc.base; audit 2026-12-15, GL-3)
    select coalesce(sum(coalesce(a."fromCash", 0) + coalesce(a."fromCredit", 0)), 0) into v_pre
      from public.payment_allocations a
     where a."invoiceId" = r.id and a.account = '6310'
       and ((a."docId" is null and exists (select 1 from public.payments p where p.id = split_part(a."paymentId", ':s:', 1)
                                             and app.counts_as_receipt(p.id, p.status, p.provider, p.amount)))
            or (a."docId" is not null and exists (select 1 from public.cash_docs c where c.id = a."docId" and c.status = 'posted')));
    -- boshlang'ich qoldiqdagi taqsimotsiz qism: suratdagi to'langan − surat paytida amalda bo'lgan taqsimotlar (ular yuqorida yoki
    --   tushumni qaytarish yozuvida hisobga olinadi)
    if v_opre ? r.id then
      v_pre := v_pre + greatest(0, (v_opre ->> r.id)::numeric - coalesce((
                 select sum(coalesce(a."fromCash", 0) + coalesce(a."fromCredit", 0)) from public.payment_allocations a
                  where a."invoiceId" = r.id and a."createdAt" <= v_sat
                    and not exists (select 1 from public.payments p where a."docId" is null and p.id = split_part(a."paymentId", ':s:', 1)
                                                                      and p."reversedAt" <= v_sat)
                    and not exists (select 1 from public.cash_docs c where c.id = a."docId" and c."voidedAt" <= v_sat)), 0)
                 -- boshlanishdan surat paytigacha AVANSDAN qo'llangan qism: u shu davrda o'z yozuvi bilan (3 / 3b bo'limlar) Dt 6310 Kt 4010
                 --   qiladi — bu yerda ikkinchi marta yopilmasin
                 - coalesce((select sum(m.amount) from public.credit_ledger l
                               cross join lateral app.fin_credit_moves(l."studentId", l.at, -l.delta) m
                              where l."studentId" = r."studentId" and l.provider = 'credit' and l.reason = 'applied' and coalesce(l.delta, 0) < 0
                                and l.at >= (v_start::timestamp at time zone 'Asia/Tashkent') and l.at <= v_sat and m.inv = r.id), 0)
                 - coalesce((select sum(m.amount) from app.fin_reattr_used(v_start, v_sat, r."studentId") u
                               cross join lateral app.fin_credit_moves(u.sto, u.at, u.used) m where m.inv = r.id), 0));
    end if;
    if v_pre > 0 then
      v_lines := v_lines || app.fin_gl_ln('6310', v_pre, 0, null, v_an || jsonb_build_object('T', 'prepaid')) || app.fin_gl_ln('4010', 0, v_pre, null, v_an);
    end if;
    insert into pg_temp.gl_want values ('invoice', r.id, 'accr', v_day, true,
      left('O''quv haqi hisoblandi: ' || coalesce(nullif(r."studentName", ''), r."studentId", '') || ', ' || r.month || ' (faktura ' || r.id || ')', 500), v_lines);
  end loop;

  -- boshlanishdan oldingi faktura boshlanishdan keyin bekor qilingan (o'zgarishlar jurnali bo'yicha kun) — teskari yozuv
  for r in select i.*, (select min(cl.at) from public.change_log cl
                         where cl.tbl = 'invoices' and cl.row_id = i.id and cl.op = 'UPDATE'
                           and cl.changes -> 'status' ->> 1 in ('canceled', 'cancelled', 'reversed')) as cat
             from public.invoices i
            where coalesce(i.status, '') in ('canceled', 'cancelled', 'reversed') and coalesce(i.month, '') ~ '^\d{4}-(0[1-9]|1[0-2])$'
              and (i.month || '-01')::date < v_start
            order by i.id loop
    if r.cat is null then continue; end if;
    v_day := (r.cat at time zone 'Asia/Tashkent')::date;
    if v_day < v_start or v_day > v_today then continue; end if;
    v_parts := case when jsonb_typeof(r."discountParts") = 'object' then r."discountParts" else '{}'::jsonb end;
    select coalesce(sum(case when jsonb_typeof(e.value) = 'number' then (e.value #>> '{}')::numeric else 0 end), 0) into v_psum from jsonb_each(v_parts) e;
    v_gross := coalesce(r."grossAmount", coalesce(r.amount, 0) + v_psum);
    if v_gross <= 0 then continue; end if;
    v_an := jsonb_build_object('S', r."studentId", 'INV', r.id, 'M', r.month);
    v_lines := jsonb_build_array(app.fin_gl_ln('9030', v_gross, 0, 'IN-01', v_an), app.fin_gl_ln('4010', 0, v_gross, null, v_an));
    for v_k, v_v in select e.key, (e.value #>> '{}')::numeric from jsonb_each(v_parts) e where jsonb_typeof(e.value) = 'number' order by e.key loop
      if v_v is null or v_v = 0 then continue; end if;
      v_lines := v_lines || app.fin_gl_ln('4010', v_v, 0, null, v_an)
                         || app.fin_gl_ln(case when v_k = 'sick' then '9030' else '9050' end, 0, v_v, case when v_k = 'sick' then 'IN-01' else 'IN-05' end,
                                          v_an || jsonb_build_object('T', v_k));
    end loop;
    insert into pg_temp.gl_want values ('invoice', r.id, 'cancel', v_day, true,
      left('Faktura bekor qilindi (boshlanishdan oldingi): ' || coalesce(nullif(r."studentName", ''), r."studentId", '') || ', ' || r.month, 500), v_lines);
  end loop;

  -- ===== 2) Kanal to'lovlari: tushum (PR-09/10/13) va qaytarish (PR-16) =====
  --   Qaytarib berilgan biriktirilmagan to'lov ('refunded', refund_invoice): pul kanalga tushgan (provayder hisob-kitobi 5710 dan yalpi
  --   yechadi), qaytarish hujjati (KO-2 / bank) o'zi Dt 6390 — tushum yozuvi (Kt 6390) qoladi; aks holda keyingi sverka uni storno qilib,
  --   6390 da debet, 5710 da kamomad qolardi (audit 2026-12-15, GL-2; fin-matrix.sql dagi ta'rif bilan bir xil; app.pay_was_receipt
  --   o'zgarmaydi — kassa / tushum hisobotlarida qaytarish hujjati o'zi chiqim).
  for r in select p.*, c.id as ch, app.pay_rday(p."createdAt", p."receivedAt", p.raw) as rday
             from public.payments p
             join public.fin_channels c on c.id <> 'cit' and lower(coalesce(p.provider, '')) = any (c.providers)
            where (app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt")
                   or (coalesce(p.status, '') = 'refunded' and app.counts_as_receipt(p.id, 'applied', p.provider, p.amount)))
              and (coalesce(p."receivedAt", p."createdAt") >= (v_start::timestamp at time zone 'Asia/Tashkent') - interval '40 days'
                   or p."reversedAt" >= (v_start::timestamp at time zone 'Asia/Tashkent'))
            order by p.id loop
    v_un := coalesce(r.status, '') in ('unmatched', 'refunded')
            or (coalesce(r."studentId", '') = '' and not exists (select 1 from pg_temp.gl_alloc a where a.base = r.id));
    v_lines := app.fin_gl_pay_lines(r.id, r."studentId", r."invoiceId", r.amount, v_un, true, 'payment', r.id, r.rday);
    if r.rday >= v_start and r.rday <= v_today then
      insert into pg_temp.gl_want values ('payment', r.id, 'recv', r.rday, true,
        left(initcap(r.ch) || ' to''lovi: ' || coalesce(nullif(r."payerName", ''), r."studentId", '') || ' (' || r.id || ')', 500),
        jsonb_build_array(app.fin_gl_ln('5710', r.amount, 0, case when v_un then 'OP-16' else 'IN-01' end,
                                        jsonb_build_object('CH', r.ch, 'PAY', r.id))) || v_lines);
      if coalesce(r.status, '') = 'unmatched' and r.rday < v_today - 30 then
        perform app.fin_gl_prob('pay_unmatched_30', 'warn', 'payment', r.id, r.rday, r.amount,
          'Aniqlanmagan tushum (6390) 30 kundan ortiq biriktirilmagan (FD-33)');
      end if;
    end if;
    if coalesce(r.status, '') = 'reversed' and r."reversedAt" is not null then
      v_day := (r."reversedAt" at time zone 'Asia/Tashkent')::date;
      if v_day >= v_start and v_day <= v_today then
        -- qaytarishda avansdan qo'llangan (naqdsiz) qism qayta tiklanmaydi — faqat pul qatorlari teskari
        v_lines := app.fin_gl_pay_lines(r.id, r."studentId", r."invoiceId", r.amount, v_un, false, 'payment', r.id, v_day);
        insert into pg_temp.gl_want values ('payment', r.id, 'rev', v_day, true,
          left(initcap(r.ch) || ' to''lovi qaytarildi: ' || coalesce(nullif(r."payerName", ''), r."studentId", '') || ' (' || r.id || ')', 500),
          app.fin_gl_swap(jsonb_build_array(app.fin_gl_ln('5710', r.amount, 0, case when v_un then 'OP-16' else 'IN-01' end,
                                                          jsonb_build_object('CH', r.ch, 'PAY', r.id))) || v_lines));
      end if;
    end if;
  end loop;

  -- ===== 2b) Boshlanishdan oldingi aniqlanmagan tushum keyin biriktirildi (PR-13) =====
  --   Audit 2026-12-17 (R6-6a): boshlang'ich qoldiqda 6390 [PAY] bo'lib turgan (31.12 gacha kelgan, surat paytida biriktirilmagan) to'lov
  --   boshlanishdan keyin biriktirilsa (assign_payment / split_payment — taqsimot) bosh kitobga hech narsa yozilmasdi (tushum yozuvi
  --   faqat boshlanishdan keyingi kassa kuni uchun): 6390 va o'quvchi qarzi 4010 qolib, o'quvchi solishtiruvi oy qulfini to'sardi.
  --   Endi biriktirilgan kuni (taqsimot yaratilgan kun, boshlanishdan oldin emas): Dt 6390 [PAY] / Kt taqsimot bo'yicha 4010 / 6310
  --   (avansdan qo'llangan qism — Dt 6310 Kt 4010). Faqat TASDIQLANGAN boshlang'ich qoldiqda 6390 qatori bor to'lovlar (surat paytigacha
  --   biriktirilgani qoldiqqa 6390 bo'lib kirmagan). Qaytarib berilgani ('refunded') — qaytarish hujjati o'zi Dt 6390.
  if to_regclass('public.gl_openings') is not null then   -- (fin-gl-opening.sql zanjirda keyin)
    for r in select p.*, (select min(a."createdAt") from public.payment_allocations a
                           where a."docId" is null and split_part(a."paymentId", ':s:', 1) = p.id) as aat
               from public.payments p
              where coalesce(p.status, '') in ('applied', 'paid', 'confirmed', 'split', 'reversed') and coalesce(p.amount, 0) > 0
                and exists (select 1 from public.gl_opening_lines ol join public.gl_openings o on o.id = ol."openingId"
                             where o."glStart" = v_start and o.status = 'approved' and ol.account = '6390' and ol.credit > 0
                               and ol.analytics ->> 'PAY' = p.id)
              order by p.id loop
      if coalesce(r."studentId", '') = '' and not exists (select 1 from pg_temp.gl_alloc a where a.base = r.id) then continue; end if;
      v_day := greatest(v_start, (coalesce(r.aat, r."statusAt", r."createdAt") at time zone 'Asia/Tashkent')::date);
      if v_day > v_today then continue; end if;
      insert into pg_temp.gl_want values ('payment', r.id, 'match', v_day, true,
        left('Boshlanishdan oldingi aniqlanmagan tushum biriktirildi: ' || coalesce(nullif(r."payerName", ''), r."studentId", '') || ' (' || r.id || ')', 500),
        jsonb_build_array(app.fin_gl_ln('6390', r.amount, 0, null, jsonb_build_object('PAY', r.id)))
        || app.fin_gl_pay_lines(r.id, r."studentId", r."invoiceId", r.amount, false, true, 'payment', r.id, v_day));
    end loop;
  end if;

  -- ===== 3) Yangi pulsiz avans qo'llash (PR-08) =====
  for r in select l.* from public.credit_ledger l
            where l.provider = 'credit' and l.reason = 'applied' and coalesce(l.delta, 0) < 0
              and l.at >= (v_start::timestamp at time zone 'Asia/Tashkent') order by l.id loop
    v_day := (r.at at time zone 'Asia/Tashkent')::date;
    if v_day > v_today then continue; end if;
    insert into pg_temp.gl_want values ('credit', r.id, 'apply', v_day, true,
      left('Avans fakturaga qo''llandi: ' || coalesce(nullif(r."studentName", ''), r."studentId", ''), 500),
      jsonb_build_array(app.fin_gl_ln('6310', -r.delta, 0, null, jsonb_build_object('S', r."studentId", 'T', 'credit_applied')),
                        app.fin_gl_ln('4010', 0, -r.delta, null, jsonb_build_object('S', r."studentId"))));
  end loop;

  -- ===== 3b) Pulsiz avans manbalari (audit 2026-12-17; avval bosh kitobga yozilmasdi — o'quvchi solishtiruvi oy qulfini to'sardi) =====
  --   (a) PR-19 avansni o'quvchilar o'rtasida ko'chirish (reattribute_avans; R6-6b, R4-2): Dt 6310 [S manba] / Kt 6310 [S qabul qiluvchi];
  --       ko'chgan pul o'sha zahoti qabul qiluvchining ochiq fakturalariga qo'llangan qismi — PR-08 (Dt 6310 Kt 4010). Manba — to'lov
  --       qatori 'reattr:<ref>:in' (qabul qiluvchi, summa, kun) va ':out' (manba); qo'llangan qism — o'sha amaldagi qabul qiluvchining
  --       'reattr' avans jurnali qatoridan (posbon 'reattr:<ref>' bilan bir tranzaksiya vaqti). 'reattr' naqd tushum sifatida hech
  --       qachon yozilmaydi (to'lov kanali emas) — bu faqat avansning egasi almashishi.
  for r in select p.id, p."studentId" as sto, p.amount, app.pay_rday(p."createdAt", p."receivedAt", p.raw) as rday,
                  (select o."studentId" from public.payments o where o.id = left(p.id, length(p.id) - 3) || ':out') as sfrom,
                  (select coalesce(sum(l.delta), 0) from public.credit_ledger l
                    where l."studentId" = p."studentId" and l.provider = 'reattr' and l.reason in ('overpay', 'applied')
                      and l.at = coalesce((select ap."createdAt" from public.applied_payments ap where ap.id = left(p.id, length(p.id) - 3)),
                                          p."createdAt")) as kept
             from public.payments p
            where p.provider = 'reattr' and p.id like 'reattr:%:in' and coalesce(p.amount, 0) > 0
              and coalesce(p.status, '') in ('applied', 'paid', 'confirmed')
            order by p.id loop
    if r.rday is null or r.rday < v_start or r.rday > v_today or coalesce(r.sfrom, '') = '' or coalesce(r.sto, '') = '' then continue; end if;
    v_pre := greatest(r.amount - r.kept, 0);   -- qabul qiluvchining fakturalariga qo'llangan qism
    insert into pg_temp.gl_want values ('credit', left(r.id, length(r.id) - 3), 'reattr', r.rday, true,
      left('Avans o''quvchilar o''rtasida ko''chirildi: ' || r.sfrom || ' → ' || r.sto, 500),
      jsonb_build_array(app.fin_gl_ln('6310', r.amount, 0, null, jsonb_build_object('S', r.sfrom, 'T', 'reattr')),
                        app.fin_gl_ln('6310', 0, r.amount, null, jsonb_build_object('S', r.sto, 'T', 'reattr')))
      || case when v_pre > 0 then jsonb_build_array(app.fin_gl_ln('6310', v_pre, 0, null, jsonb_build_object('S', r.sto, 'T', 'credit_applied')),
                                                    app.fin_gl_ln('4010', 0, v_pre, null, jsonb_build_object('S', r.sto)))
              else '[]'::jsonb end);
  end loop;
  --   (b) PR-04 bemor kuni krediti (ketgan / muzlatilgan o'quvchi — sick_note_refund, nurse-sick.sql; R4-2): Dt 9030 [T = sick]
  --       (daromad storno, FD-32) / Kt 6310 [S] — kun: jurnal qatori kuni. Keyin avans ochiq qarzga qo'llansa — PR-08 (yuqorida).
  for r in select l.* from public.credit_ledger l
            where l.reason = 'sick_refund' and coalesce(l.delta, 0) > 0
              and l.at >= (v_start::timestamp at time zone 'Asia/Tashkent') order by l.id loop
    v_day := (r.at at time zone 'Asia/Tashkent')::date;
    if v_day > v_today then continue; end if;
    insert into pg_temp.gl_want values ('credit', r.id, 'sick', v_day, true,
      left('Kasal kunlar krediti avansga: ' || coalesce(nullif(r."studentName", ''), r."studentId", ''), 500),
      jsonb_build_array(app.fin_gl_ln('9030', r.delta, 0, 'IN-01', jsonb_build_object('S', r."studentId", 'M', r.month, 'T', 'sick')),
                        app.fin_gl_ln('6310', 0, r.delta, null, jsonb_build_object('S', r."studentId", 'T', 'sick'))));
  end loop;
  --   (c) PR-04 «4010 (6310)»: to'langan faktura narxi tushirilsa (paidDecrease) yoki holat bo'yicha bekor qilinsa (reprice_invoice —
  --       jurnal 'recompute'), ortiqcha to'lov avansga o'tadi (R4-1). Faktura yozuvining yangi versiyasi 4010 ni kamaytiradi, to'lov esa
  --       4010 ni yopgan — ortiqcha 4010 kreditida qolib, avans keyin boshqa fakturaga qo'llanganda (credit_sweep, PR-08) 6310 debet
  --       qoldiq bo'lardi. Endi o'sha kuni Dt 4010 [S, INV] / Kt 6310 [S]. Qo'lda tuzatma (add_credit / adjust_credit — PR-20, MAN)
  --       bu yerga kirmaydi (jurnal qatorida provider 'recompute' faqat reprice_invoice da).
  for r in select l.*, (select i.id from public.invoices i where i."studentId" = l."studentId" and i.month = l.month
                         order by (i.id = l."studentId" || '__' || l.month) desc, i.id limit 1) as inv
             from public.credit_ledger l
            where l.provider = 'recompute' and l.reason = 'recompute' and coalesce(l.delta, 0) > 0
              and l.at >= (v_start::timestamp at time zone 'Asia/Tashkent') order by l.id loop
    v_day := (r.at at time zone 'Asia/Tashkent')::date;
    if v_day > v_today then continue; end if;
    insert into pg_temp.gl_want values ('credit', r.id, 'recompute', v_day, true,
      left('Qayta hisoblash: ortiqcha to''lov avansga: ' || coalesce(nullif(r."studentName", ''), r."studentId", '') || coalesce(', ' || r.month, ''), 500),
      jsonb_build_array(app.fin_gl_ln('4010', r.delta, 0, null, jsonb_build_object('S', r."studentId", 'INV', r.inv, 'M', r.month)),
                        app.fin_gl_ln('6310', 0, r.delta, null, jsonb_build_object('S', r."studentId", 'T', 'recompute'))));
  end loop;

  -- ===== 4) Bank ko'chirmasi (BANK; faqat tasdiqlangan qatorlar) =====
  select min(b.id) into v_card_only from public.fin_bank_accounts b where b.kind = 'card' and b.active
   having count(*) = 1;
  for r in select l.*, b.kind as akind, b.holder, b.name as aname, b.account as anum
             from public.fin_bank_lines l join public.fin_bank_accounts b on b.id = l."accountId"
            where l.day >= v_start and l.day <= v_today order by l.day, l.id loop
    if r.state <> 'done' then
      perform app.fin_gl_prob('bank_unconfirmed', 'warn', 'bank_line', r.id, r.day, r.amount,
        'Bank qatori tasdiqlanmagan (tasnif kutilmoqda) — bosh kitobga yozilmagan');
      continue;
    end if;
    v_main := case when r.akind = 'card' then '5530' else '5110' end;
    v_lines := null; v_art := r."articleId";
    -- KO-1 «Bankdan naqd»: hujjat yozadi
    if r.akind = 'bank' and (r."linkSrc" = 'ko1' or v_art = 'OP-01') then
      if r."linkSrc" is distinct from 'ko1' then
        perform app.fin_gl_prob('bank_cash_unlinked', 'warn', 'bank_line', r.id, r.day, r.amount,
          'Bankdan naqd olish qatori KO-1 «Bankdan naqd» orderiga bog''lanmagan — KO-1 yozuvi bilan qoplanadi');
      end if;
      continue;
    end if;
    -- bank orqali to'lovga bog'langan (PR-11/14)
    if r.akind = 'bank' and r."linkSrc" = 'pay' then
      select * into d from public.payments p where p.id = r."linkId";
      v_lines := jsonb_build_array(app.fin_gl_ln(v_main, r.amount, 0, coalesce(v_art, 'IN-01'), jsonb_build_object('B', r."accountId", 'PAY', r."linkId")))
                 || app.fin_gl_pay_lines(r."linkId", d."studentId", d."invoiceId", r.amount,
                      coalesce(d."studentId", '') = '' and not exists (select 1 from pg_temp.gl_alloc a where a.base = r."linkId"),
                      true, 'bank_line', r.id, r.day);
      if r.dir = 'out' then v_lines := app.fin_gl_swap(v_lines); end if;
    -- karta sarfi chekka bog'langan (OP-06): Dt 4230 [E — karta egasi] Kt 5530; chek o'zi Dt xarajat Kt 4230 yozadi
    elsif r.akind = 'card' and r."linkSrc" = 'exp' then
      -- qayta audit 2026-12-17 (R5-1): chek bekor qilingan (eski holat — endi bekor qilishda bog'lanish o'zi bekor bo'ladi): sarf hisobot
      --   qilinmagan (app.fin_card_open) — ogohlantirish; yozuv o'zgarmaydi (karta sarfi chekdan qat'i nazar hisobdorga avans)
      if not exists (select 1 from public.fin_exp_docs e where e.id = r."linkId" and e.status = 'posted') then
        perform app.fin_gl_prob('bank_exp_void', 'warn', 'bank_line', r.id, r.day, r.amount,
          'Karta sarfi bekor qilingan chekka bog''langan — sarf hisobot qilinmagan: yangi chekni biriktiring');
      end if;
      v_lines := jsonb_build_array(app.fin_gl_ln('4230', r.amount, 0, 'OP-06', jsonb_build_object('E', r.holder)),
                                   app.fin_gl_ln(v_main, 0, r.amount, 'OP-06', jsonb_build_object('B', r."accountId")));
      if r.dir = 'in' then v_lines := app.fin_gl_swap(v_lines); end if;
    -- xarajat hujjatiga bog'langan bank o'tkazmasi — hujjat qatorlari
    elsif r.akind = 'bank' and r."linkSrc" = 'exp' then
      select * into d from public.fin_exp_docs e where e.id = r."linkId";
      select coalesce(sum((x ->> 'amount')::numeric), 0) into v_dsum from jsonb_array_elements(coalesce(d.lines, '[]'::jsonb)) x;
      -- qayta audit 2026-12-17 (R5-1): bekor qilingan (yoki yo'q) hujjatga bog'liq qolgan qator (eski holat — endi tuzatish / bekor qilish
      --   bog'lanishni o'zi ko'chiradi yoki bekor qiladi) — ogohlantirish (oldin qator statiyasi bilan jim yozilardi, yangi hujjat esa
      --   «bog'lanmagan» edi); statiyasi bo'lsa — avvalgidek shu statiya bilan yoziladi (5110 ko'chirma bilan mos qoladi)
      if d.id is null or d.status is distinct from 'posted' then
        perform app.fin_gl_prob('bank_exp_void', 'warn', 'bank_line', r.id, r.day, r.amount,
          'Bank qatori bekor qilingan (yoki topilmagan) xarajat hujjatiga bog''langan — qatorni yangi hujjatga bog''lang yoki qarorini bekor qiling');
      end if;
      if d.id is not null and d.status = 'posted' and abs(v_dsum - r.amount) < 0.01
         and not exists (select 1 from jsonb_array_elements(d.lines) x where app.fin_gl_art_acc(x ->> 'articleId') is null) then
        v_lines := '[]'::jsonb;
        for v_k, v_v in select x ->> 'articleId', (x ->> 'amount')::numeric from jsonb_array_elements(d.lines) x order by (x ->> 'lineNo')::int loop
          v_acc := app.fin_gl_art_acc(v_k);
          -- audit 2026-12-17 (R5-3): INPS (OP-25) — 6520 da maosh hisobidagi bilan bir xil soliq tahlili (TX INPS)
          v_lines := v_lines || app.fin_gl_ln(v_acc, v_v, 0, v_k, jsonb_build_object('C', d."counterpartyId")
                                              || case when v_k = 'OP-25' then jsonb_build_object('TX', 'INPS') else '{}'::jsonb end)
                             || app.fin_gl_ln(v_main, 0, v_v, v_k, jsonb_build_object('B', r."accountId"));
        end loop;
        if r.dir = 'in' then v_lines := app.fin_gl_swap(v_lines); end if;
      elsif v_art is null then
        if d.status = 'posted' then   -- bekor qilingan hujjat — yuqorida ogohlantirildi
          perform app.fin_gl_prob('bank_exp_mismatch', 'warn', 'bank_line', r.id, r.day, r.amount,
            'Bog''langan xarajat hujjati bekor qilingan yoki summasi / statiyasi mos emas — qatorga statiya qo''ying');
        end if;
        continue;
      end if;
    -- qayta audit 2026-12-17 (R5-4): ota-onaga qaytarish «↩ Qaytarish» yozuviga bog'langan — o'quvchi kaliti bilan (oldin S yo'q edi:
    --   4010 − 6310 solishtiruvi o'quvchi bo'yicha farq qilib, oy qulfini to'sardi): o'quv to'lovi / avans qaytarishi — Dt 6310 [S, INV]
    --   (OP-15), biriktirilmagan to'lov qaytarishi — Dt 6390 [PAY] (OP-16); Kt 5110
    elsif r.akind = 'bank' and r."linkSrc" = 'refund' then
      select * into d from public.refunds f where f.id = r."linkId";
      if d.id is null then
        perform app.fin_gl_prob('bank_refund_missing', 'warn', 'bank_line', r.id, r.day, r.amount,
          'Bog''langan qaytarish yozuvi topilmadi — qatorni qayta belgilang (qator statiyasi bilan yozildi)');
      else
        v_art := case when d.target = 'payment' then 'OP-16' else 'OP-15' end;
        v_an := case when d.target = 'payment' then jsonb_build_object('PAY', d."targetId")
                     else jsonb_build_object('S', d."studentId", 'INV', case when d.target = 'invoice' then d."targetId" end) end;
        v_lines := jsonb_build_array(app.fin_gl_ln(app.fin_gl_art_acc(v_art), r.amount, 0, v_art, v_an),
                                     app.fin_gl_ln(v_main, 0, r.amount, v_art, jsonb_build_object('B', r."accountId")));
        if r.dir = 'in' then v_lines := app.fin_gl_swap(v_lines); end if;
      end if;
    end if;
    if v_lines is null then
      if v_art is null then
        perform app.fin_gl_prob('bank_no_article', 'warn', 'bank_line', r.id, r.day, r.amount, 'Bank qatorida statiya yo''q — yozilmadi');
        continue;
      end if;
      if v_art = 'OP-03' then   -- kanal hisob-kitobi (PR-12)
        select * into d from public.fin_ch_settlements s where s."lineId" = r.id;
        if d.id is null then
          perform app.fin_gl_prob('bank_settle_missing', 'warn', 'bank_line', r.id, r.day, r.amount,
            'Ekvayring / Click / Uzum tushumi kanal hisob-kitobisiz (F3.4) — yozilmadi');
          continue;
        end if;
        v_lines := jsonb_build_array(app.fin_gl_ln(v_main, d.net, 0, 'OP-03', jsonb_build_object('B', r."accountId")),
                                     app.fin_gl_ln('9430', d.fee, 0, 'EX-41', jsonb_build_object('CH', d.channel)),
                                     app.fin_gl_ln('5710', 0, d.gross, 'OP-03', jsonb_build_object('CH', d.channel)));
      elsif v_art = 'OP-04' then   -- o'z hisoblari orasida
        select b.id, b.kind into v_oa from public.fin_bank_accounts b
         where b.account = r."partyAccount" and b.id <> r."accountId" and coalesce(r."partyAccount", '') <> '' limit 1;
        if r.akind = 'card' then continue; end if;   -- karta tomoni — bank qatoridan yoziladi
        if v_oa.id is null and v_card_only is not null then
          v_oa.id := v_card_only; v_oa.kind := 'card';
        end if;
        if v_oa.id is null then
          perform app.fin_gl_prob('bank_transfer_unknown', 'warn', 'bank_line', r.id, r.day, r.amount,
            'O''z hisoblari orasidagi o''tkazma: qaysi hisob ekani aniqlanmadi — yozilmadi');
          continue;
        end if;
        if v_oa.kind = 'bank' and r.dir = 'in' then continue; end if;   -- ikki bank hisobi — chiqim tomonidan bir marta
        v_x := case when v_oa.kind = 'card' then '5530' else '5110' end;
        v_lines := jsonb_build_array(app.fin_gl_ln(v_x, r.amount, 0, 'OP-04', jsonb_build_object('B', v_oa.id)),
                                     app.fin_gl_ln(v_main, 0, r.amount, 'OP-04', jsonb_build_object('B', r."accountId")));
        if r.dir = 'in' then v_lines := app.fin_gl_swap(v_lines); end if;
      else
        v_x := app.fin_gl_art_acc(v_art);
        v_an := jsonb_build_object('C', r."counterpartyId");
        if r.dir = 'in' and v_art in ('IN-01', 'IN-02', 'IN-03') then
          perform app.fin_gl_prob('bank_tuition_unlinked', 'warn', 'bank_line', r.id, r.day, r.amount,
            'Bank orqali o''quv to''lovi to''lov yozuviga bog''lanmagan — 6390 (aniqlanmagan) ga yozildi');
          v_x := '6390'; v_art := 'OP-16';
        elsif v_x is null or v_x = '0000' then
          perform app.fin_gl_prob('art_no_account', 'warn', 'bank_line', r.id, r.day, r.amount,
            'Statiya ' || v_art || ' uchun bosh kitob hisobvarag''i yo''q — yozilmadi');
          continue;
        elsif v_x = '4230' and r.akind = 'card' then
          v_an := jsonb_build_object('E', r.holder);
        elsif v_x = '4230' then
          -- qayta audit 2026-12-17 (R5-5): bank hisobidan hisobdor avansi (OP-06 / OP-07) — xodim (E) yo'q, 4230 solishtiruvi farq qiladi
          --   (endi qo'lda ham, tavsiya bilan ham qo'yilmaydi — eski qator)
          perform app.fin_gl_prob('bank_accountable', 'warn', 'bank_line', r.id, r.day, r.amount,
            'Bank hisobidan hisobdor avansi (4230) — hisobdor xodim yo''q: qatorni qayta tasniflang (OP-22 yoki kassa / korporativ karta orqali)');
        elsif v_x = '5710' then
          v_an := jsonb_build_object('CH', 'cit');
        elsif v_x = '6310' then
          -- qayta audit 2026-12-17 (R5-4): info → warn — o'quvchi kalitisiz 6310 o'quvchi solishtiruvini buzadi (oy qulfi to'siladi)
          perform app.fin_gl_prob('bank_refund_party', 'warn', 'bank_line', r.id, r.day, r.amount,
            'Ota-onaga bank orqali qaytarish «↩ Qaytarish» yozuviga bog''lanmagan — o''quvchi (S) yo''q, 4010 − 6310 solishtiruvi farq qiladi: qatorni qaytarish yozuviga bog''lang');
        elsif v_art = 'OP-25' then
          v_an := v_an || jsonb_build_object('TX', 'INPS');   -- audit 2026-12-17 (R5-3): 6520, maosh hisobidagi INPS bilan bir tahlil
        end if;
        v_lines := jsonb_build_array(app.fin_gl_ln(v_x, r.amount, 0, v_art, v_an), app.fin_gl_ln(v_main, 0, r.amount, v_art, jsonb_build_object('B', r."accountId")));
        if r.dir = 'in' then v_lines := app.fin_gl_swap(v_lines); end if;
      end if;
    end if;
    insert into pg_temp.gl_want values ('bank_line', r.id, 'post', r.day, true,
      left('Bank ko''chirmasi ' || coalesce(nullif(r.aname, ''), r.anum, '') || case when r.dir = 'in' then ' (kirim): ' else ' (chiqim): ' end
           || coalesce(nullif(r."partyName", ''), '—') || case when coalesce(r."docNo", '') <> '' then ', № ' || r."docNo" else '' end, 500), v_lines);
  end loop;

  -- ===== 5) Xarajat hujjatlari: karta cheki, orderisiz naqd =====
  for r in select e.* from public.fin_exp_docs e
            where e.status = 'posted' and e.origin = 'form' and e.date >= v_start and e.date <= v_today order by e.id loop
    if r.method = 'bank' then
      if not exists (select 1 from public.fin_bank_lines l where l."linkSrc" = 'exp' and l."linkId" = r.id) then
        perform app.fin_gl_prob('bank_exp_unlinked', 'info', 'exp_doc', r.id, r.date, r.amount,
          'Bank o''tkazmasi xarajat hujjati ko''chirma qatoriga bog''lanmagan — ko''chirma yuklanib tasdiqlanganda yoziladi');
      end if;
      continue;
    end if;
    if exists (select 1 from jsonb_array_elements(r.lines) x where app.fin_gl_art_acc(x ->> 'articleId') is null) then
      perform app.fin_gl_prob('art_no_account', 'warn', 'exp_doc', r.id, r.date, r.amount, 'Hujjat statiyasi uchun bosh kitob hisobvarag''i yo''q — yozilmadi');
      continue;
    end if;
    v_hold := null;
    if r.method = 'card' then
      select b.holder into v_hold from public.fin_bank_lines l join public.fin_bank_accounts b on b.id = l."accountId"
       where l."linkSrc" = 'exp' and l."linkId" = r.id and b.kind = 'card' limit 1;
      if v_hold is null then
        perform app.fin_gl_prob('card_receipt_unlinked', 'warn', 'exp_doc', r.id, r.date, r.amount,
          'Karta cheki karta sarfi qatoriga bog''lanmagan — 4230 hisobdorsiz yozildi');
      end if;
    end if;
    v_lines := '[]'::jsonb;
    for v_k, v_v in select x ->> 'articleId', (x ->> 'amount')::numeric from jsonb_array_elements(r.lines) x order by (x ->> 'lineNo')::int loop
      v_lines := v_lines || app.fin_gl_ln(app.fin_gl_art_acc(v_k), v_v, 0, v_k, jsonb_build_object('C', r."counterpartyId"))
                         || case when r.method = 'card' then app.fin_gl_ln('4230', 0, v_v, null, jsonb_build_object('E', v_hold))
                                 else app.fin_gl_ln('5010', 0, v_v, v_k, '{}'::jsonb) end;
    end loop;
    insert into pg_temp.gl_want values ('exp_doc', r.id, 'post', r.date, true,
      left(case when r.method = 'card' then 'Karta cheki: ' else 'Naqd xarajat (orderisiz): ' end || coalesce(nullif(r."partyName", ''), '—')
           || case when coalesce(r."docNo", '') <> '' then ', № ' || r."docNo" else '' end, 500), v_lines);
  end loop;

  -- bank orqali to'lov (qo'lda kiritilgan) ko'chirma qatoriga bog'lanmagan — bank qatoridan yoziladi
  for r in select p.id, p.amount, app.pay_rday(p."createdAt", p."receivedAt", p.raw) as rday from public.payments p
            where lower(coalesce(p.provider, '')) = 'bank' and app.counts_as_receipt(p.id, p.status, p.provider, p.amount)
              and coalesce(p."receivedAt", p."createdAt") >= (v_start::timestamp at time zone 'Asia/Tashkent')
              and not exists (select 1 from public.fin_bank_lines l where l."linkSrc" = 'pay' and l."linkId" = p.id) loop
    perform app.fin_gl_prob('bank_pay_unlinked', 'info', 'payment', r.id, r.rday, r.amount,
      'Bank orqali to''lov ko''chirma qatoriga bog''lanmagan — ko''chirma yuklanib tasdiqlanganda yoziladi');
  end loop;

  -- hujjatsiz «Buxgalteriya» yozuvi (eski yo'l) — bosh kitobga yozilmaydi
  for r in select x.id, x.amount, app.fin_text_day(x.date) as dd from public.expenses x
            where coalesce(x.kind, '') <> 'accrual' and x.id not like 'payroll\_\_%' and x."expDocId" is null and x."cashDocId" is null
              and app.fin_text_day(x.date) >= v_start loop
    perform app.fin_gl_prob('exp_legacy', 'warn', 'expense', r.id, r.dd, r.amount,
      'Hujjatsiz «Buxgalteriya» yozuvi — bosh kitobga yozilmaydi (xarajat hujjati orqali kiriting)');
  end loop;

  -- ===== Maosh: PR-24 hisoblash, PR-25…27 soliqlar (F4.7, fin-gl-payroll.sql) =====
  if to_regprocedure('app.fin_gl_payroll_want(date,date)') is not null then
    perform app.fin_gl_payroll_want(v_start, v_today);
  end if;
end $$;
revoke all on function app.fin_gl_sync_want() from public, anon, authenticated;

-- ---------- Solishtirish va yozish ----------
create or replace function app.fin_gl_sync_apply(p_uid text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  r record; v_want_norm jsonb; v_cur_norm jsonb; v_ver int; v_day date; v_late boolean; v_res jsonb; v_changed boolean;
  v_posted int := 0; v_rev int := 0; v_same int := 0; v_late_n int := 0; v_failed int := 0; v_err text; v_hint text;
  v_by jsonb := '{}'::jsonb; v_today date := app.fin_today();
begin
  perform app.fin_gl_sync_want();
  for r in
    with cur as (
      select distinct on (e."sourceType", e."sourceId", e."sourceKind") e.id, e."sourceType" as stype, e."sourceId" as sid, e."sourceKind" as skind,
             e."sourceVer" as ver, e.day,
             not exists (select 1 from public.gl_entries x where x."reversalOf" = e.id) as active
        from public.gl_entries e
       where e.kind = 'auto' and e."sourceType" in ('invoice', 'payment', 'credit', 'bank_line', 'exp_doc', 'payroll') and e."sourceKind" not like '%\_x'
       order by e."sourceType", e."sourceId", e."sourceKind", e."sourceVer" desc
    ),
    -- Audit 2026-12-17 (R6-1): kalitning avvalgi versiyasi qulflangan oy uchun keyingi davrda TESKARI yozuv (kind 'reverse') bilan
    --   tuzatilgan bo'lsa, o'sha versiya o'z oyida qoladi. Oy keyin qayta ochilsa yangi (yoki amaldagi) versiyani asl sanaga qaytarish
    --   manbani o'sha oyda IKKI marta sanardi (eski versiya + qaytarilgan versiya, teskarisi esa keyingi oyda). Shuning uchun kerakli
    --   sana bunday teskari yozuvning eng so'nggi kunidan oldin bo'lmaydi (tuzatish o'sha davrda qoladi).
    fl as (
      select x."sourceType" as stype, x."sourceId" as sid, left(x."sourceKind", length(x."sourceKind") - 2) as skind, max(x.day) as fl
        from public.gl_entries x
       where x.kind = 'reverse' and x."sourceType" in ('invoice', 'payment', 'credit', 'bank_line', 'exp_doc', 'payroll') and x."sourceKind" like '%\_x'
       group by 1, 2, 3
    )
    select coalesce(w.stype, c.stype) as stype, coalesce(w.sid, c.sid) as sid, coalesce(w.skind, c.skind) as skind,
           case when w.day is not null then greatest(w.day, f.fl) end as wday, w.day as wday0,
           w.fixed, w.basis, w.lines, c.id as cid, c.ver, c.day as cday, coalesce(c.active, false) as active
      from pg_temp.gl_want w full join (select * from cur) c on c.stype = w.stype and c.sid = w.sid and c.skind = w.skind
      left join fl f on f.stype = coalesce(w.stype, c.stype) and f.sid = coalesce(w.sid, c.sid) and f.skind = coalesce(w.skind, c.skind)
     where w.stype is not null or c.active
     order by coalesce(w.day, c.day), 1, 2, 3
  loop
    v_want_norm := case when r.lines is null then null else app.fin_gl_norm(r.lines) end;
    if v_want_norm = '[]'::jsonb then v_want_norm := null; end if;
    v_cur_norm := case when r.active then app.fin_gl_entry_norm(r.cid) end;
    if v_want_norm is null and not r.active then continue; end if;
    v_changed := v_want_norm is distinct from v_cur_norm
                 or (v_want_norm is not null and r.fixed and r.cday is distinct from r.wday and app.fin_gl_day_open(r.wday));
    if not v_changed then v_same := v_same + 1; continue; end if;
    v_late := false;
    begin   -- storno va yangi versiya birga: biri o'tmasa, ikkalasi ham bekor
      if r.active then
        perform app.fin_gl_reverse(r.cid, null,
          case when v_want_norm is null then 'Manba bekor qilindi yoki o''chirildi (sverka)' else 'Manba o''zgardi — yangi versiya (sverka)' end,
          p_uid, jsonb_build_object('type', r.stype, 'id', r.sid, 'kind', r.skind || '_x', 'ver', r.ver));
      end if;
      if v_want_norm is not null then
        v_ver := coalesce(r.ver, 0) + 1;
        v_late := not app.fin_gl_day_open(r.wday);
        v_day := case when v_late then v_today else r.wday end;
        v_res := app.fin_gl_insert('auto', v_day,
                   left(r.basis || case when v_late then ' [asl sana ' || to_char(r.wday0, 'DD.MM.YYYY') || ' — yopilgan davr, joriy davrda]'
                                        when r.wday > r.wday0 then ' [asl sana ' || to_char(r.wday0, 'DD.MM.YYYY')
                                                                   || ' — avvalgi versiya keyingi davrda teskari yozilgan, tuzatish shu davrda]'
                                        else '' end
                        || case when v_ver > 1 then ' (v' || v_ver || ')' else '' end, 500),
                   v_want_norm, jsonb_build_object('type', r.stype, 'id', r.sid, 'kind', r.skind, 'ver', v_ver), null, p_uid);
      end if;
      if r.active then v_rev := v_rev + 1; end if;
      if v_want_norm is not null then
        v_posted := v_posted + 1;
        if v_late then v_late_n := v_late_n + 1; end if;
        v_by := jsonb_set(v_by, array[r.stype], to_jsonb(coalesce((v_by ->> r.stype)::int, 0) + 1));
      end if;
    exception when others then
      get stacked diagnostics v_err = message_text, v_hint = pg_exception_hint;
      v_failed := v_failed + 1;
      perform app.fin_gl_prob('sync_error', 'error', r.stype, r.sid || '/' || r.skind, coalesce(r.wday, r.cday), null,
        left(v_err || coalesce(' [' || nullif(v_hint, '') || ']', ''), 500));
    end;
  end loop;
  return jsonb_build_object('posted', v_posted, 'reversed', v_rev, 'unchanged', v_same, 'late', v_late_n, 'failed', v_failed, 'bySource', v_by,
           'problems', (select jsonb_build_object('error', count(*) filter (where level = 'error'), 'warn', count(*) filter (where level = 'warn'),
                                                  'info', count(*) filter (where level = 'info')) from pg_temp.gl_prob));
end $$;
revoke all on function app.fin_gl_sync_apply(text) from public, anon, authenticated;

-- Asosiy: bitta ishga tushirish. p_trigger: manual | night | deploy | test. p_dry — hisoblaydi, bosh kitob va muammolar o'zgarmaydi.
create or replace function app.fin_gl_sync(p_trigger text, p_uid text default null, p_dry boolean default false) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_res jsonb; v_run text := 'gls_' || replace(gen_random_uuid()::text, '-', ''); v_det text; v_t0 timestamptz := clock_timestamp();
        v_start date := app.fin_gl_start();
begin
  if p_trigger not in ('manual', 'night', 'deploy', 'test') then
    raise exception 'Ishga tushirish turi noto''g''ri' using errcode = '22023', hint = 'fin:gl_sync_trigger';
  end if;
  if not pg_try_advisory_xact_lock(hashtext('iqror_gl_sync')) then
    return jsonb_build_object('ok', false, 'busy', true);
  end if;
  if v_start > app.fin_today() then
    return jsonb_build_object('ok', true, 'skipped', true, 'start', v_start);
  end if;
  begin
    v_res := app.fin_gl_sync_apply(p_uid);
    if p_dry then
      raise exception using errcode = 'P0001', message = 'iqror_gl_dry', detail = v_res::text;
    end if;
    -- muammolar ro'yxati: joriylari yangilanadi, yo'qolganlari — hal bo'ldi
    insert into public.gl_sync_problems as g (key, kind, level, "sourceType", "sourceId", day, amount, message)
    select p.key, p.kind, p.level, p.stype, p.sid, p.day, p.amount, p.msg from pg_temp.gl_prob p
    on conflict (key) do update set level = excluded.level, day = excluded.day, amount = excluded.amount, message = excluded.message,
      "lastSeen" = now(), "resolvedAt" = null, "firstSeen" = case when g."resolvedAt" is not null then now() else g."firstSeen" end;
    update public.gl_sync_problems g set "resolvedAt" = now()
     where g."resolvedAt" is null and not exists (select 1 from pg_temp.gl_prob p where p.key = g.key);
  exception when sqlstate 'P0001' then
    get stacked diagnostics v_det = pg_exception_detail;
    if sqlerrm <> 'iqror_gl_dry' then raise; end if;
    v_res := v_det::jsonb;
  end;
  v_res := jsonb_build_object('ok', true, 'run', v_run, 'trigger', p_trigger, 'dry', p_dry, 'start', v_start,
                              'ms', round(extract(epoch from clock_timestamp() - v_t0) * 1000)) || v_res;
  insert into public.gl_sync_runs (id, trigger, dry, "startedAt", "finishedAt", result, "runBy", "runByName")
  values (v_run, p_trigger, p_dry, v_t0, clock_timestamp(), v_res, p_uid, case when p_uid is null then '' else app.fin_exp_who(p_uid) end);
  return v_res;
end $$;
revoke all on function app.fin_gl_sync(text, text, boolean) from public, anon, authenticated;

-- Tungi sverka (backup.sh): bitta qator natija.
create or replace function app.fin_gl_sync_night() returns text
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v jsonb;
begin
  v := app.fin_gl_sync('night', null, false);
  if coalesce((v ->> 'skipped')::boolean, false) then return 'bosh kitob hali boshlanmagan (' || (v ->> 'start') || ')'; end if;
  if coalesce((v ->> 'busy')::boolean, false) then return 'boshqa sverka ishlayapti — o''tkazildi'; end if;
  return format('yozildi %s, storno %s, o''zgarmagan %s, kechikkan %s, xato %s; muammolar: xato %s, ogohlantirish %s',
                v ->> 'posted', v ->> 'reversed', v ->> 'unchanged', v ->> 'late', v ->> 'failed',
                v #>> '{problems,error}', v #>> '{problems,warn}');
end $$;
revoke all on function app.fin_gl_sync_night() from public, anon, authenticated;

-- ---------- RPC ----------
-- Qo'lda ishga tushirish: Direktor yoki buxgalter. p = { dryRun: true|false }.
create or replace function public.fin_gl_sync_run(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if not (app.is_admin() or app.is_accountant()) then
    raise exception 'Sverkani faqat Direktor yoki buxgalter ishga tushiradi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  return app.fin_gl_sync('manual', app.uid(), coalesce((p ->> 'dryRun')::boolean, false));
end $$;
revoke all on function public.fin_gl_sync_run(jsonb) from public, anon;
grant execute on function public.fin_gl_sync_run(jsonb) to authenticated;

-- Holat: oxirgi 10 ishga tushirish, ochiq muammolar (daraja va tur bo'yicha soni, birinchi 200 tasi), manba bo'yicha yozuvlar soni.
create or replace function public.fin_gl_sync_state() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not app.fin_gl_reader() then
    raise exception 'Bosh kitobni ko''rish huquqi yo''q' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  return jsonb_build_object(
    'start', app.fin_gl_start(),
    'runs', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'trigger', x.trigger, 'dry', x.dry, 'startedAt', x."startedAt",
                                                          'finishedAt', x."finishedAt", 'result', x.result, 'by', x."runByName") order by x."startedAt" desc)
                        from (select * from public.gl_sync_runs order by "startedAt" desc limit 10) x), '[]'::jsonb),
    'counts', coalesce((select jsonb_agg(jsonb_build_object('level', g.level, 'kind', g.kind, 'count', g.n, 'amount', g.s) order by g.level, g.kind)
                          from (select level, kind, count(*) as n, coalesce(sum(amount), 0) as s from public.gl_sync_problems
                                 where "resolvedAt" is null group by level, kind) g), '[]'::jsonb),
    'problems', coalesce((select jsonb_agg(jsonb_build_object('key', x.key, 'kind', x.kind, 'level', x.level, 'sourceType', x."sourceType",
                                                              'sourceId', x."sourceId", 'day', x.day, 'amount', x.amount, 'message', x.message,
                                                              'firstSeen', x."firstSeen") order by x.ord, x.day nulls last, x.key)
                            from (select p.*, case p.level when 'error' then 0 when 'warn' then 1 else 2 end as ord from public.gl_sync_problems p
                                   where p."resolvedAt" is null order by ord, p.day nulls last, p.key limit 200) x), '[]'::jsonb),
    'entries', coalesce((select jsonb_object_agg(s.t, s.n) from (select e."sourceType" as t, count(*) as n from public.gl_entries e
                           where e."sourceType" in ('invoice', 'payment', 'credit', 'bank_line', 'exp_doc', 'payroll') group by 1) s), '{}'::jsonb));
end $$;
revoke all on function public.fin_gl_sync_state() from public, anon;
grant execute on function public.fin_gl_sync_state() to authenticated;

-- Deploy: bir marta sverka (bosh kitob boshlanmagan bo'lsa — hech narsa).
do $iqror_sync$
declare v jsonb;
begin
  v := app.fin_gl_sync('deploy', null, false);
  if coalesce((v ->> 'failed')::int, 0) > 0 then
    raise warning 'F4.3: sverkada yozilmagan manbalar: % (public.fin_gl_sync_state → problems, sync_error)', v ->> 'failed';
  end if;
end $iqror_sync$;
