\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-opening.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-gl-opening.sql — MOLIYA ISH REJASI, 4-BOSQICH (F4.4): BOSH KITOBNING BOSHLANG'ICH QOLDIG'I (31.12.2026 HOLATIGA).
--   Reja: «31.12.2026 boshlang'ich qoldiq: sub-registr ↔ nazorat hisoblari solishtiruvi, 31.12 suratidan (4-yanvarda olinadi — yanvarda
--   surat olinguncha kelgan onlayn / bank to'lovlari «To'lovlar» ro'yxati bo'yicha ayiriladi), direktor tasdig'i»; qabul mezoni:
--   «Jamlar mos; 0000 = 0 sun'iy tenglashtirishsiz». FD-37: buxgalter qoldiqlari + tizimdagi 5010 va o'quvchilar; avval solishtiruv.
--   FD-42: boshlang'ich majburiyatlarni buxgalter tasdiqlaydi (yopiq ilova ro'yxati — repozitoriyda emas, buxgalter o'zi kiritadi).
--
--   Ish tartibi:
--     1) 4-yanvar ertalab Direktor «31-dekabr holati» suratini qulf bilan oladi (F1.16, fin_snapshot_take).
--     2) Buxgalter (yoki Direktor) «tuzish»: fin_gl_opening_build — tizim qismi suratdan va jadvallardan:
--          5010 — har kassa (K): 1-yanvar va keyingi birinchi kassa kunining boshlang'ich summasi; kun hali bo'lmasa — kassaning
--                 boshlang'ich qoldig'i (D-1 dalolatnomasi, nc_opening — F4.2 uni bosh kitobga yozmaydi, shu yerga keladi);
--          5110 / 5530 — bosh kitob kunidan boshlanadigan bank hisobi va karta (B): hisobning boshlang'ich qoldig'i (F3.2);
--          4010 — suratdagi to'lanmagan fakturalar, oyi dekabr va undan oldin (S, INV, M);
--          6310 — o'quvchi avansi + kelgusi oylar fakturalariga to'langan (S);
--          6390 — 1-yanvargacha kelgan biriktirilmagan tushumlar (PAY);
--          6710 — tasdiqlangan vedomostlar bo'yicha to'lanmagan ish haqi (E — xodim kartasi kaliti, boshqa yozuvlardagi kabi; M).
--        Tuzatish qatorlari («adjust») — surat kechikib olingani uchun: 1-yanvardan surat olingunicha kelgan va surat paytida amalda
--          bo'lgan onlayn / bank to'lovlarining taqsimoti (payment_allocations) teskari qo'shiladi (4010 ga qaytadi, 6310 dan ayiriladi,
--          avansdan sarflangani avansga qaytadi); naqd to'lov (KO-1) va o'zaro hisob — xuddi shunday; shu oraliqda qaytarilgan pul
--          (fakturadan, avansdan, biriktirilmagan to'lovdan) va provayder qaytargan dekabr to'lovi ham teskari; avansdan yanvar
--          fakturasiga qo'llangani — 6310 da qoladi (suratda «oldindan to'langan»); shu oraliqda bekor qilingan eski fakturalar 4010 ga
--          qaytadi (sverka ularni yanvarda bekor qiladi — F4.3); shu oraliqda berilgan dekabr va undan oldingi maosh 6710 ga qaytadi
--          (eski tartibdagi oylarniki ham). Shunda yanvar yozuvlari (F4.2, F4.3) boshlang'ich qoldiq ustiga to'g'ri tushadi.
--          Taqsimoti yo'q to'lov — ogohlantirish (buxgalter qo'lda ayiradi).
--        Surat eskirgan bo'lsa (kun tugamasdan olingan yoki suratdan KEYIN 1-yanvargacha bo'lgan davrga yozuv kirgan) — xato darajasidagi
--          muammo: tasdiqlanmaydi, Direktor yangi surat oladi va qayta tuziladi (app.fin_gl_open_stale).
--     3) Buxgalter o'z qoldiqlarini kiritadi: fin_gl_opening_set — qolgan hisobvaraqlar qatorlari (asosiy vositalar, materiallar,
--          5710 yo'ldagi pul, soliqlar, ustav, taqsimlanmagan foyda …) va NAZORAT jamlari — o'z dasturidagi 31.12 aylanma-saldo
--          qaydnomasi bo'yicha har hisobvaraq qoldig'i. Tizim qatorlari bor har hisobvaraqqa nazorat jami majburiy; farq bo'lsa —
--          buxgalter o'z raqamini tuzatadi yoki izohli qator qo'shadi (masalan, tizimda yo'q o'quvchi). Farq hech qachon o'zi
--          tenglashtirilmaydi.
--     4) Direktor tasdiqlaydi: fin_gl_opening_approve — tekshiruvlar: surat bor, xeshi to'g'ri, o'sha kun uchun eng oxirgi versiya,
--          31.12 gacha davr yopilgan, xato darajasidagi muammo yo'q, har nazorat jami mos, debet = kredit (0000 = 0, sun'iy qatorsiz),
--          tizim qismi hozir qayta hisoblanganda o'zgarmagan. Keyin bosh kitobga «opening» turidagi yozuvlar: har hisobvaraq — bitta
--          yozuv (400 qatordan ko'p bo'lsa — bo'laklar), qarshi tomoni 0000; hammasi birga 0000 qoldig'i 0.
--     5) Xato topilsa — Direktor bekor qiladi (fin_gl_opening_void): yozuvlar o'z sanasida storno (yanvar kunlari yopilgan bo'lsa ham —
--          kun qulfi boshlang'ich qoldiqni to'xtatmaydi; audit 2026-12-17, R6-2); keyin yangi tuzish. Yanvar bosh kitobda qulflangan bo'lsa
--          bekor qilish ham, yangi boshlang'ich qoldiq ham yo'q (tayyorlik sababi period_locked) — avval Direktor oyni qayta ochadi.
--   Jadvallar: public.gl_openings (bitta tirik — tuzilgan / tasdiqlangan — har bosh kitob boshlanishi uchun), public.gl_opening_lines.
--     Yozish faqat shu fayl funksiyalari orqali; tasdiqlangan / bekor qilingan boshlang'ich qoldiq qatorlari o'zgarmaydi.
--   RPC: fin_gl_opening_state (o'qish — Direktor, Moliya menejeri, buxgalter), fin_gl_opening_build, fin_gl_opening_set (buxgalter,
--     Direktor), fin_gl_opening_approve, fin_gl_opening_void (faqat Direktor). Ekran — F4.6.
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2) (kassa moduli bilan birga).
-- =====================================================================

-- ---------- Jadvallar ----------
create table if not exists public.gl_openings (
  id               text primary key check (id ~ '^gop_[0-9]{1,9}$'),
  "glStart"        date not null,
  status           text not null default 'draft' check (status in ('draft', 'approved', 'void')),
  "snapshotId"     text references public.fin_snapshots (id),
  "snapshotHash"   text not null default '',
  "builtAt"        timestamptz,
  "builtBy"        text,
  "builtByName"    text not null default '',
  controls         jsonb not null default '{}'::jsonb check (jsonb_typeof(controls) = 'object'),
  problems         jsonb not null default '[]'::jsonb check (jsonb_typeof(problems) = 'array'),
  note             text not null default '' check (length(note) <= 500),
  rev              int not null default 0,
  entries          jsonb not null default '[]'::jsonb check (jsonb_typeof(entries) = 'array'),
  "approvedAt"     timestamptz,
  "approvedBy"     text,
  "approvedByName" text not null default '',
  "voidedAt"       timestamptz,
  "voidedBy"       text,
  "voidedByName"   text not null default '',
  "voidReason"     text not null default '' check (length("voidReason") <= 300),
  "createdAt"      timestamptz not null default now(),
  "createdBy"      text,
  constraint gl_openings_appr_chk check (status <> 'approved' or "approvedAt" is not null),
  constraint gl_openings_void_chk check ((status = 'void') = ("voidedAt" is not null))
);
create unique index if not exists gl_openings_live_uq on public.gl_openings ("glStart") where status <> 'void';

create table if not exists public.gl_opening_lines (
  id           text primary key,
  "openingId"  text not null references public.gl_openings (id),
  "lineNo"     int not null check ("lineNo" between 1 and 100000),
  account      text not null references public.gl_accounts (code),
  debit        numeric not null default 0 check (debit >= 0 and debit < 1e12 and debit = round(debit, 2)),
  credit       numeric not null default 0 check (credit >= 0 and credit < 1e12 and credit = round(credit, 2)),
  "articleId"  text references public.fin_articles (id),
  analytics    jsonb not null default '{}'::jsonb check (jsonb_typeof(analytics) = 'object'),
  origin       text not null check (origin in ('system', 'adjust', 'accountant')),
  ref          text not null default '' check (length(ref) <= 160),
  note         text not null default '' check (length(note) <= 300),
  constraint gl_opening_lines_side_chk check ((debit <> 0) <> (credit <> 0)),
  constraint gl_opening_lines_no_uq unique ("openingId", "lineNo")
);
drop index if exists public.gl_opening_lines_op_idx;   -- gl_opening_lines_no_uq ("openingId", …) shu ishni bajaradi

do $$ declare t text; begin
  foreach t in array array['gl_openings', 'gl_opening_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t || '_sel', t);
    execute format('create policy %I on public.%I for select using (app.is_admin() or app.fin_list2())', t || '_sel', t);
  end loop;
end $$;

-- ---------- Bazadagi himoya ----------
-- Yozish faqat shu fayl funksiyalari ichida (iqror.gl_open_rpc); o'chirish yo'q (qatorlar — faqat tuzilayotgan boshlang'ich qoldiqniki);
--   holat: draft → approved | void, approved → void; bekor qilingani o'zgarmaydi; tasdiqlangan / bekor qilinganning qatorlari o'zgarmaydi.
create or replace function app.fin_gl_open_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_st text;
begin
  if coalesce(current_setting('iqror.gl_open_rpc', true), '') <> '1' then
    raise exception 'Boshlang''ich qoldiq faqat uning funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:gl_rpc_only';
  end if;
  if tg_table_name = 'gl_openings' then
    if tg_op = 'DELETE' then
      raise exception 'Boshlang''ich qoldiq o''chirilmaydi — bekor qilinadi' using errcode = '42501', hint = 'fin:gl_immutable';
    end if;
    if tg_op = 'UPDATE' then
      if new.id <> old.id or new."glStart" <> old."glStart" then
        raise exception 'Boshlang''ich qoldiq kaliti o''zgarmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
      end if;
      if old.status = 'void' or (old.status = 'approved' and new.status <> 'void')
         or (old.status = 'approved' and (new.controls <> old.controls or new."snapshotId" is distinct from old."snapshotId" or new.entries <> old.entries)) then
        raise exception 'Tasdiqlangan yoki bekor qilingan boshlang''ich qoldiq o''zgarmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
      end if;
    end if;
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  select o.status into v_st from public.gl_openings o where o.id = case when tg_op = 'DELETE' then old."openingId" else new."openingId" end;
  if tg_op = 'UPDATE' and new."openingId" <> old."openingId" then
    raise exception 'Qator boshqa boshlang''ich qoldiqqa ko''chmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  if v_st is distinct from 'draft' then
    raise exception 'Tasdiqlangan yoki bekor qilingan boshlang''ich qoldiq qatorlari o''zgarmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function app.fin_gl_open_guard() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['gl_openings', 'gl_opening_lines'] loop
    execute format('drop trigger if exists trg_fin_gl_open_guard on public.%I', t);
    execute format('create trigger trg_fin_gl_open_guard before insert or update or delete on public.%I for each row execute function app.fin_gl_open_guard()', t);
  end loop;
end $$;

-- ---------- Ichki yordamchilar ----------
create or replace function app.fin_gl_open_rights() returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(app.is_admin() or app.is_accountant(), false)
$$;
revoke all on function app.fin_gl_open_rights() from public, anon, authenticated;

-- Hisoblash qatori (ishorali: musbat — debet, manfiy — kredit; 0 — yozilmaydi).
create or replace function app.fin_gl_open_add(p_acc text, p_amt numeric, p_art text, p_an jsonb, p_origin text, p_ref text, p_note text)
returns void language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if coalesce(p_amt, 0) = 0 then return; end if;
  insert into pg_temp.gl_open_calc values (p_acc, greatest(p_amt, 0), greatest(-p_amt, 0), p_art,
    coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(coalesce(p_an, '{}'::jsonb)) e
               where jsonb_typeof(e.value) = 'string' and btrim(e.value #>> '{}') <> ''), '{}'::jsonb),
    p_origin, left(coalesce(p_ref, ''), 160), left(coalesce(p_note, ''), 300));
end $$;
revoke all on function app.fin_gl_open_add(text, numeric, text, jsonb, text, text, text) from public, anon, authenticated;

create or replace function app.fin_gl_open_prob(p_level text, p_kind text, p_ref text, p_amt numeric, p_msg text)
returns void language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  insert into pg_temp.gl_open_prob values (p_level, p_kind, coalesce(p_ref, ''), p_amt, p_msg);
end $$;
revoke all on function app.fin_gl_open_prob(text, text, text, numeric, text) from public, anon, authenticated;

-- Bosh kitob boshlanishidan oldingi kun uchun eng oxirgi surat (xeshi to'g'ri yoki yo'q — tekshiruv alohida).
create or replace function app.fin_gl_open_snap(p_start date) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select s.id from public.fin_snapshots s where s."asOfDay" = p_start - 1 order by s.version desc limit 1
$$;
revoke all on function app.fin_gl_open_snap(date) from public, anon, authenticated;

-- Surat eskirganmi: kun tugamasdan olingan yoki undan keyin YOPILAYOTGAN davrga (boshlanishdan oldingi kunlarga) suratdagi raqamlarni
--   o'zgartiradigan yozuv kirgan. Xato darajasida — tasdiqlab bo'lmaydi; yechimi har doim bitta: Direktor yangi surat oladi (qulf bilan),
--   boshlang'ich qoldiq qayta tuziladi (yanvar harakatlari o'zi ayiriladi). Xarajat va xodim avansi tizim qismini o'zgartirmaydi
--   (buxgalter raqamlariga ta'sir qiladi) — ogohlantirish.
create or replace function app.fin_gl_open_stale(p_start date, p_snap text) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare s public.fin_snapshots%rowtype; v_at timestamptz; v_m text; r record; v_t0 timestamptz := p_start::timestamp at time zone 'Asia/Tashkent';
        v_from text; v_fix text := ' — surat eskirgan: Direktor «Davr»da yangi surat olsin (davrni yopib), keyin qayta tuzing';
begin
  select * into s from public.fin_snapshots x where x.id = p_snap;
  if not found then return; end if;
  v_at := s."createdAt"; v_m := to_char(p_start - 1, 'YYYY-MM');
  if v_at < v_t0 then
    perform app.fin_gl_open_prob('error', 'snapshot_early', 'snap:' || s.id, null,
      'Surat ' || to_char(v_at at time zone 'Asia/Tashkent', 'DD.MM.YYYY HH24:MI') || ' da, kun tugamasdan olingan' || v_fix);
  end if;
  select nullif(btrim(coalesce(c."payrollApprovalFrom", '')), '') into v_from from public.config c where c.id = 'finance';
  for r in
    select 'payments' as k, 'to''lov (eski sanali tushum ham)' as nm, count(*) as n, sum(q.amount) as amt from (
      select p.amount from public.payments p
       where coalesce(p.amount, 0) > 0 and app.pay_rday(p."createdAt", p."receivedAt", p.raw) < p_start
         and ((greatest(p."createdAt", p."receivedAt") > v_at
               and (app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt") or coalesce(p.status, '') = 'refunded'))
              -- suratda bor eski sanali tushum keyin bekor qilingan
              or (p.status = 'canceled' and p.raw ->> 'backfill' = 'true' and p."createdAt" <= v_at and p."statusAt" > v_at))) q
    union all
    select 'refunds', 'pul qaytarish', count(*), sum(f.amount) from public.refunds f left join public.cash_docs c on c.id = f."cashDocId"
     where f."createdAt" > v_at and coalesce(c."businessDay", (f."createdAt" at time zone 'Asia/Tashkent')::date) < p_start
    union all
    select 'credit', 'avans harakati', count(*), sum(abs(l.delta)) from public.credit_ledger l where l.at > v_at and l.at < v_t0
    union all
    select 'invoices', 'hisob-faktura (yangi, o''chirilgan yoki summasi o''zgargan)', count(*), null from (
      select i.id from public.invoices i where i.month <= v_m and coalesce(i.amount, 0) > 0 and i."createdAt" > v_at and coalesce(i.status, '') not in ('canceled', 'reversed')
      union
      select c.row_id from public.change_log c left join public.invoices i on i.id = c.row_id
       where c.tbl = 'invoices' and c.at > v_at
         and ((c.op = 'UPDATE' and i.month <= v_m and (c.changes ? 'amount' or c.changes ? 'month' or c.changes ? 'studentId'
                                                      or c.changes -> 'status' ->> 0 in ('canceled', 'reversed')
                                                      or (c.at < v_t0 and c.changes -> 'status' ->> 1 in ('canceled', 'reversed'))))
              or (c.op = 'DELETE' and c.changes -> 'month' ->> 0 <= v_m and coalesce(c.changes -> 'status' ->> 0, '') not in ('canceled', 'reversed')))) q
    union all
    select 'salary', 'maosh to''lovi', count(*), sum(sp.paid) from public.salary_payments sp where sp."createdAt" > v_at and app.fin_text_day(sp.date) < p_start
    union all
    select 'payroll', 'oylik vedomost (keyin tasdiqlangan yoki qayta ochilgan)', count(*), null from public.payroll_runs x
     where v_from is not null and x.id >= v_from and x.id <= v_m and (x."approvedAt" > v_at or x."reopenedAt" > v_at)
  loop
    if r.n > 0 then
      perform app.fin_gl_open_prob('error', 'after_snapshot', 'after:' || r.k, r.amt, 'Suratdan keyin ' || to_char(p_start - 1, 'DD.MM.YYYY')
        || ' gacha bo''lgan davrga yozuv kirgan: ' || r.nm || ' — ' || r.n || ' ta' || coalesce(', jami ' || trim_scale(r.amt) || ' so''m', '') || v_fix);
    end if;
  end loop;
  for r in
    select 'expenses' as k, 'xarajat' as nm, count(*) as n, sum(e.amount) as amt from public.expenses e
     where e."createdAt" > v_at and app.fin_text_day(e.date) < p_start and coalesce(e.kind, '') <> 'accrual' and e.id not like 'payroll\_\_%'
    union all
    select 'advances', 'xodim avansi', count(*), sum(a.amount) from public.staff_advances a where a."createdAt" > v_at and app.fin_text_day(a.date) < p_start
  loop
    if r.n > 0 then
      perform app.fin_gl_open_prob('warn', 'after_snapshot_exp', 'after:' || r.k, r.amt, 'Suratdan keyin ' || to_char(p_start - 1, 'DD.MM.YYYY')
        || ' gacha bo''lgan davrga ' || r.nm || ' kiritilgan: ' || r.n || ' ta, jami ' || trim_scale(r.amt) || ' so''m — tizim qismi o''zgarmaydi, buxgalter o''z qoldiqlarini tekshiradi');
    end if;
  end loop;
end $$;
revoke all on function app.fin_gl_open_stale(date, text) from public, anon, authenticated;

-- Tizim qismini hisoblash: pg_temp.gl_open_calc (qatorlar) va pg_temp.gl_open_prob (muammolar).
create or replace function app.fin_gl_open_calc(p_start date, p_snap text) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  s public.fin_snapshots%rowtype; v_m text; v_at timestamptz; v numeric; v_snapcash numeric; v_n int;
  k record; b record; st jsonb; iv jsonb; u jsonb; x jsonb; a record; r record; v_psum numeric; v_gross numeric; v_card jsonb;
  v_t0 timestamptz := p_start::timestamp at time zone 'Asia/Tashkent'; v_pcard jsonb; v_from text; v_fut numeric; v_known boolean;
begin
  if to_regclass('pg_temp.gl_open_calc') is null then
    create temp table gl_open_calc (account text, debit numeric, credit numeric, article text, analytics jsonb, origin text, ref text, note text) on commit drop;
    create temp table gl_open_prob (level text, kind text, ref text, amount numeric, message text) on commit drop;
  end if;
  truncate pg_temp.gl_open_calc; truncate pg_temp.gl_open_prob;
  select * into s from public.fin_snapshots x where x.id = p_snap;
  if not found then return; end if;
  v_m := coalesce(s.payload ->> 'month', to_char(p_start - 1, 'YYYY-MM'));
  v_at := s."createdAt";
  perform app.fin_gl_open_stale(p_start, p_snap);

  -- ===== 5010: kassalar (sinov kassasi — yo'q) =====
  for k in select * from public.cash_desks d where d.active and not coalesce(d."isTest", false) order by d.id loop
    v := null;
    select d.opening into v from public.cash_days d where d.desk = k.id and d.day >= p_start order by d.day limit 1;
    if v is null then
      if exists (select 1 from public.cash_days d where d.desk = k.id and d.day < p_start and d.status = 'open') then
        perform app.fin_gl_open_prob('error', 'desk_day_open', 'desk:' || k.id, null,
          'Kassa «' || k.id || '»: 1-yanvargacha ochiq kassa kuni bor — avval kunni yoping');
        continue;
      end if;
      select d.closing into v from public.cash_days d where d.desk = k.id and d.day < p_start and d.status <> 'open' order by d.day desc limit 1;
      v := coalesce(v, k."openingAmount");
    end if;
    if v is null then
      perform app.fin_gl_open_prob('error', 'desk_no_opening', 'desk:' || k.id, null,
        'Kassa «' || k.id || '»: boshlang''ich qoldiq (D-1) kiritilmagan');
      continue;
    end if;
    perform app.fin_gl_open_add('5010', v, 'OP-23', jsonb_build_object('K', k.id), 'system', 'desk:' || k.id, 'Kassa qoldig''i');
    select (c ->> 'balance')::numeric into v_snapcash from jsonb_array_elements(coalesce(s.payload -> 'cash', '[]'::jsonb)) c where c ->> 'desk' = k.id;
    if v_snapcash is distinct from v then
      perform app.fin_gl_open_prob('warn', 'cash_snapshot_diff', 'desk:' || k.id, coalesce(v, 0) - coalesce(v_snapcash, 0),
        'Kassa «' || k.id || '»: suratdagi qoldiq boshlang''ich qoldiqdan farq qiladi — sanash dalolatnomasi bilan solishtiring');
    end if;
  end loop;

  -- ===== 5110 / 5530: bank hisoblari va kartalar =====
  for b in select * from public.fin_bank_accounts f order by f.id loop
    if b."startDate" > p_start then
      perform app.fin_gl_open_prob('info', 'bank_late_start', 'bank:' || b.id, b."openingBalance",
        'Hisob «' || b.name || '» bosh kitobdan keyin boshlanadi — uning boshlang''ich qoldig''ini Direktor qo''lda jurnal bilan kiritadi (F4.8, pul hisobvarag''i istisnosi)');
      continue;
    end if;
    if b."startDate" < p_start then continue; end if;
    if b."openingBalance" is null then
      perform app.fin_gl_open_prob('error', 'bank_opening_missing', 'bank:' || b.id, null,
        'Hisob «' || b.name || '»: boshlang''ich qoldiq kiritilmagan (bank ko''chirmasi bo''yicha)');
      continue;
    end if;
    perform app.fin_gl_open_add(case when b.kind = 'card' then '5530' else '5110' end, b."openingBalance", 'OP-23',
      jsonb_build_object('B', b.id), 'system', 'bank:' || b.id, case when b.kind = 'card' then 'Karta qoldig''i' else 'Bank qoldig''i' end);
  end loop;

  -- ===== 4010 va 6310: o'quvchilar (surat) =====
  for st in select e from jsonb_array_elements(coalesce(s.payload -> 'students', '[]'::jsonb)) e loop
    v := coalesce((st ->> 'credit')::numeric, 0);
    for iv in select e from jsonb_array_elements(coalesce(st -> 'invoices', '[]'::jsonb)) e loop
      if iv ->> 'month' <= v_m then
        if iv ->> 'status' <> 'paid' and (iv ->> 'amount')::numeric - (iv ->> 'paid')::numeric > 0 then
          perform app.fin_gl_open_add('4010', (iv ->> 'amount')::numeric - (iv ->> 'paid')::numeric, null,
            jsonb_build_object('S', st ->> 'studentId', 'INV', iv ->> 'id', 'M', iv ->> 'month'), 'system', 'inv:' || (iv ->> 'id'), '');
        end if;
      else
        v := v + coalesce((iv ->> 'paid')::numeric, 0);
      end if;
    end loop;
    if v <> 0 then
      perform app.fin_gl_open_add('6310', -v, null, jsonb_build_object('S', st ->> 'studentId'), 'system', 'st:' || (st ->> 'studentId'),
        'Avans va kelgusi oylar uchun to''lov');
      if v < 0 then
        perform app.fin_gl_open_prob('warn', 'credit_negative', 'st:' || (st ->> 'studentId'), v, 'O''quvchi avansi manfiy — tekshiring');
      end if;
    end if;
  end loop;

  -- ===== 6390: biriktirilmagan tushumlar (1-yanvargacha kelgani) =====
  for u in select e from jsonb_array_elements(coalesce(s.payload -> 'unmatched', '[]'::jsonb)) e loop
    if app.fin_text_day(u ->> 'day') is null or app.fin_text_day(u ->> 'day') >= p_start then continue; end if;
    perform app.fin_gl_open_add('6390', -(u ->> 'amount')::numeric, null, jsonb_build_object('PAY', u ->> 'id'), 'system', 'pay:' || (u ->> 'id'),
      'Aniqlanmagan tushum');
  end loop;

  -- ===== 6710: to'lanmagan ish haqi (tasdiqlangan vedomostlar) =====
  --   E — xodim kartasi kaliti ('teachers:<id>' / 'staff:<id>'): maosh hisoblash (F4.7, app.fin_gl_pay_ref), kassa KO-2 va MC-2 shu
  --   kalitdan foydalanadi. Suratdagi maosh ID (vedomost qatori "personId") kartaga o'giriladi: vedomost qatorining "refId" si, bo'lmasa
  --   xodim ID raqami (teachers."teacherId" / staff."staffId"); topilmasa — maosh ID qoladi va ogohlantirish (audit 2026-12-15, A2-F4).
  select coalesce(jsonb_object_agg(pl."runId" || '|' || pl."personId", c.card), '{}'::jsonb) into v_card
    from public.payroll_lines pl
    cross join lateral (select coalesce(
             case when coalesce(btrim(pl."refId"), '') <> '' then case when pl."personType" = 'teacher' then 'teachers:' else 'staff:' end || btrim(pl."refId") end,
             case when pl."personType" = 'teacher'
                  then (select 'teachers:' || t.id from public.teachers t where coalesce(nullif(btrim(t."teacherId"), ''), t.id) = pl."personId" order by t.id limit 1)
                  else (select 'staff:' || st.id from public.staff st where coalesce(nullif(btrim(st."staffId"), ''), st.id) = pl."personId" order by st.id limit 1)
             end) as card) c
   where c.card is not null;
  --   Vedomostsiz (eski tartibdagi) oylar: xodim ID raqami bo'yicha kartasi, bo'lmasa — maosh yozuvidagi karta kaliti ("payeeRef").
  select coalesce(jsonb_object_agg(q.pid, q.card), '{}'::jsonb) into v_pcard
    from (select z.pid, coalesce(
             (select 'teachers:' || t.id from public.teachers t where coalesce(nullif(btrim(t."teacherId"), ''), t.id) = z.pid order by t.id limit 1),
             (select 'staff:' || st.id from public.staff st where coalesce(nullif(btrim(st."staffId"), ''), st.id) = z.pid order by st.id limit 1),
             (select btrim(sp."payeeRef") from public.salary_payments sp where sp."teacherId" = z.pid and btrim(sp."payeeRef") ~ '^(teachers|staff):.+'
               order by sp.month desc, sp.date desc, sp.id limit 1)) as card
            from (select e ->> 'personId' as pid from jsonb_array_elements(coalesce(s.payload -> 'salary', '[]'::jsonb)) e
                  union select sp."teacherId" from public.salary_payments sp where app.fin_text_day(sp.date) >= p_start and coalesce(sp.month, '') <= v_m) z
           where coalesce(z.pid, '') <> '') q
   where q.card is not null;
  for x in select e from jsonb_array_elements(coalesce(s.payload -> 'salary', '[]'::jsonb)) e loop
    if not v_card ? ((x ->> 'month') || '|' || (x ->> 'personId')) and not v_pcard ? (x ->> 'personId') then
      perform app.fin_gl_open_prob('warn', 'salary_no_card', 'sal:' || (x ->> 'personId') || ':' || (x ->> 'month'), (x ->> 'due')::numeric,
        'Ish haqi «' || (x ->> 'personId') || '» xodim kartasiga bog''lanmadi — 6710 maosh ID bilan (oy yopishda avans bilan hisob-kitob qilinmaydi)');
    end if;
    perform app.fin_gl_open_add('6710', -(x ->> 'due')::numeric, null,
      jsonb_build_object('E', coalesce(v_card ->> ((x ->> 'month') || '|' || (x ->> 'personId')), v_pcard ->> (x ->> 'personId'), x ->> 'personId'), 'M', x ->> 'month'), 'system',
      'sal:' || (x ->> 'personId') || ':' || (x ->> 'month'), 'To''lanmagan ish haqi');
    if (x ->> 'due')::numeric < 0 then
      perform app.fin_gl_open_prob('info', 'salary_overpaid', 'sal:' || (x ->> 'personId') || ':' || (x ->> 'month'), (x ->> 'due')::numeric,
        'Ish haqi ortiqcha to''langan — 6710 debet qoldig''i');
    end if;
  end loop;

  -- ===== Tuzatish: surat kechikib olingan — 1-yanvardan surat paytigacha bo'lgan harakatlar teskari =====
  -- (a) onlayn / bank to'lovlari: sverka (F4.3, fin_gl_pay_lines) yanvarda nima yozsa, surat paytigacha amalda bo'lgan qismi teskari.
  --     Taqsimot surat paytigacha yaratilgan bo'lishi kerak (keyin biriktirilgani suratda ko'rinmagan — tuzatish kerak emas).
  --     Surat paytigacha qaytarilgan to'lov: pul qismi yanvarda o'zi teskari bo'ladi, faqat avansdan qo'llangan qism qoladi.
  for a in select al.*, p.id as pid, p."reversedAt" as prev, i.month as imonth
             from public.payments p
             join public.payment_allocations al on al."docId" is null and split_part(al."paymentId", ':s:', 1) = p.id
             left join public.invoices i on i.id = al."invoiceId"
            where (lower(coalesce(p.provider, '')) = 'bank'
                   or exists (select 1 from public.fin_channels c where c.id <> 'cit' and lower(coalesce(p.provider, '')) = any (c.providers)))
              and app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt")
              and app.pay_rday(p."createdAt", p."receivedAt", p.raw) >= p_start
              and p."createdAt" <= v_at and coalesce(al."createdAt", p."createdAt") <= v_at
            order by p.id, al.id loop
    v := case when a.prev is not null and a.prev <= v_at then 0 else coalesce(a."fromCash", 0) end
         + case when coalesce(a.account, '4010') <> '6310' then coalesce(a."fromCredit", 0) else 0 end;
    if a."invoiceId" is not null and a.imonth is not null and a.imonth <= v_m then
      perform app.fin_gl_open_add('4010', v, null, jsonb_build_object('S', a."studentId", 'INV', a."invoiceId", 'M', a.imonth), 'adjust',
        'pay:' || a.pid, 'Surat paytigacha kelgan yanvar to''lovi ayirildi');
    elsif (a."invoiceId" is not null and a.imonth is not null) or a.account = '6310' then
      perform app.fin_gl_open_add('6310', v, null, jsonb_build_object('S', a."studentId"), 'adjust', 'pay:' || a.pid,
        'Surat paytigacha kelgan yanvar to''lovi ayirildi');
    else
      perform app.fin_gl_open_prob('warn', 'jan_pay_manual', 'pay:' || a.pid, v,
        'Yanvar to''lovi taqsimotida faktura yo''q — buxgalter qo''lda ayiradi («To''lovlar» ro''yxati)');
      continue;
    end if;
    if coalesce(a.account, '4010') <> '6310' and coalesce(a."fromCredit", 0) <> 0 then
      perform app.fin_gl_open_add('6310', -a."fromCredit", null, jsonb_build_object('S', a."studentId"), 'adjust', 'pay:' || a.pid,
        'Yanvar to''lovida sarflangan avans qaytarildi');
    end if;
  end loop;
  -- (a0) naqd to'lov (KO-1) va o'zaro hisob dalolatnomasi — o'sha qoida, taqsimoti hujjat bilan (payment_allocations."docId"). Hujjat bosh
  --     kitobga o'z kassa kuni bilan yoziladi (F4.2), shuning uchun faqat boshlanishdan keyingi kun hujjatlari. Surat paytigacha bekor
  --     qilingani — ta'siri yo'q (o'quvchi hisobi to'lovdan oldingi holatga qaytgan).
  for a in select al.*, c.op, c.no, i.month as imonth, coalesce(c."sourceSnapshot" ->> 'allocation', 'exact') as amode
             from public.cash_docs c
             join public.cash_desks kd on kd.id = c.desk and not coalesce(kd."isTest", false)
             join public.payment_allocations al on al."docId" = c.id
             left join public.invoices i on i.id = al."invoiceId"
            where c.op in ('in_tuition', 'nc_offset') and c.status in ('posted', 'void') and c."businessDay" >= p_start
              and c."postedAt" <= v_at and not coalesce(c."voidedAt" <= v_at, false)
            order by c.id, al.id loop
    v := coalesce(a."fromCash", 0) + case when coalesce(a.account, '4010') <> '6310' then coalesce(a."fromCredit", 0) else 0 end;
    if (a."invoiceId" is not null and a.imonth > v_m) or (a."invoiceId" is null and a.account = '6310') then
      perform app.fin_gl_open_add('6310', v, null, jsonb_build_object('S', a."studentId"), 'adjust', 'doc:' || a."docId",
        'Surat paytigacha qabul qilingan yanvar naqd to''lovi ayirildi');
    else
      perform app.fin_gl_open_add('4010', v, null, jsonb_build_object('S', a."studentId", 'INV', a."invoiceId", 'M', a.imonth), 'adjust', 'doc:' || a."docId",
        'Surat paytigacha qabul qilingan yanvar naqd to''lovi ayirildi');
    end if;
    if coalesce(a.account, '4010') <> '6310' and coalesce(a."fromCredit", 0) <> 0 then
      perform app.fin_gl_open_add('6310', -a."fromCredit", null, jsonb_build_object('S', a."studentId"), 'adjust', 'doc:' || a."docId",
        'Yanvar naqd to''lovida sarflangan avans qaytarildi');
    end if;
    if a.amode <> 'exact' then
      perform app.fin_gl_open_prob('warn', 'jan_doc_split', 'doc:' || a."docId", v,
        'Yanvar naqd to''lovi (№ ' || coalesce(a.no::text, '—') || ', o''quvchi ' || a."studentId" || ') taqsimoti aniq emas: butun summa 4010 ga qaytarildi — qarz (4010) va avans (6310) orasidagi bo''linishni buxgalter tekshiradi');
    end if;
  end loop;
  for r in select p.id, p.amount from public.payments p
            where (lower(coalesce(p.provider, '')) = 'bank' or (lower(coalesce(p.provider, '')) = 'cash' and p."cashDocId" is null)
                   or exists (select 1 from public.fin_channels c where c.id <> 'cit' and lower(coalesce(p.provider, '')) = any (c.providers)))
              and coalesce(p.status, '') not in ('unmatched', 'split') and coalesce(p."studentId", '') <> ''
              and app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt")
              and app.pay_rday(p."createdAt", p."receivedAt", p.raw) >= p_start
              and p."createdAt" <= v_at and (p."reversedAt" is null or p."reversedAt" > v_at)
              and not exists (select 1 from public.payment_allocations al where al."docId" is null and split_part(al."paymentId", ':s:', 1) = p.id)
            order by p.id loop
    perform app.fin_gl_open_prob('warn', 'jan_pay_manual', 'pay:' || r.id, r.amount,
      'Yanvar to''lovining taqsimoti yo''q — suratdagi ta''sirini buxgalter qo''lda ayiradi («To''lovlar» ro''yxati)');
  end loop;
  -- (a1) boshlanishdan OLDIN kelgan to'lovni provayder 1-yanvardan surat paytigacha qaytargan: suratda qarz qayta ochilgan, qaytarish
  --     yozuvi esa yanvarda (sverka: payment / rev) — pul qismi teskari (avansdan qo'llangan qism qaytarishda tiklanmaydi)
  for r in select p.id, p.amount, p."studentId" from public.payments p
            where coalesce(p.status, '') = 'reversed' and p."reversedAt" >= v_t0 and p."reversedAt" <= v_at
              and (lower(coalesce(p.provider, '')) = 'bank'
                   or exists (select 1 from public.fin_channels c where c.id <> 'cit' and lower(coalesce(p.provider, '')) = any (c.providers)))
              and app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt")
              and app.pay_rday(p."createdAt", p."receivedAt", p.raw) < p_start
            order by p.id loop
    v_known := false;
    for a in select al.*, i.month as imonth from public.payment_allocations al left join public.invoices i on i.id = al."invoiceId"
              where al."docId" is null and split_part(al."paymentId", ':s:', 1) = r.id and al."createdAt" <= v_at order by al.id loop
      v_known := true;
      if (a."invoiceId" is not null and a.imonth > v_m) or (a."invoiceId" is null and a.account = '6310') then
        perform app.fin_gl_open_add('6310', -a."fromCash", null, jsonb_build_object('S', a."studentId"), 'adjust', 'pay:' || r.id,
          'Surat paytigacha provayder qaytargan dekabr to''lovi (yanvar yozuvi)');
      else
        perform app.fin_gl_open_add('4010', -a."fromCash", null, jsonb_build_object('S', a."studentId", 'INV', a."invoiceId", 'M', a.imonth), 'adjust',
          'pay:' || r.id, 'Surat paytigacha provayder qaytargan dekabr to''lovi (yanvar yozuvi)');
      end if;
    end loop;
    if not v_known and coalesce(r."studentId", '') = '' then
      perform app.fin_gl_open_add('6390', -r.amount, null, jsonb_build_object('PAY', r.id), 'adjust', 'pay:' || r.id,
        'Surat paytigacha provayder qaytargan aniqlanmagan tushum (yanvar yozuvi)');
    elsif not v_known then
      perform app.fin_gl_open_prob('warn', 'jan_pay_manual', 'pay:' || r.id, r.amount,
        'Yanvarda qaytarilgan dekabr to''lovining taqsimoti yo''q — suratdagi ta''sirini buxgalter qo''lda ayiradi («To''lovlar» ro''yxati)');
    end if;
  end loop;
  -- (a5) reliz 77: boshlanishdan OLDIN kelgan biriktirilmagan to'lov davr yopilgandan keyin biriktirilgan ("lateMatchDay", fin-period.sql) va
  --     shundan keyin QAYTA surat olingan: suratda u endi qarzni yopgan, 31-dekabrda esa hali aniqlanmagan (6390) edi. Biriktirish — bugungi
  --     amal (sverka: payment / match, Dt 6390), shuning uchun qoldiq biriktirishdan oldingi holatga qaytariladi. Biriktirishdan oldin olingan
  --     suratga ta'siri yo'q. Keyin provayder qaytargani — pul qismi (a1) da; bu yerda ham teskari (jami — suratgacha hech narsa bo'lmagandek).
  for a in select al.*, p.id as pid, i.month as imonth
             from public.payments p
             join public.payment_allocations al on al."docId" is null and split_part(al."paymentId", ':s:', 1) = p.id
             left join public.invoices i on i.id = al."invoiceId"
            where p."lateMatchDay" >= p_start and al."createdAt" <= v_at
              and app.pay_rday(p."createdAt", p."receivedAt", p.raw) < p_start
              and not exists (select 1 from jsonb_array_elements(coalesce(s.payload -> 'unmatched', '[]'::jsonb)) e where e ->> 'id' = p.id)
            order by p.id, al.id loop
    v := coalesce(a."fromCash", 0) + case when coalesce(a.account, '4010') <> '6310' then coalesce(a."fromCredit", 0) else 0 end;
    if a."invoiceId" is not null and a.imonth is not null and a.imonth <= v_m then
      perform app.fin_gl_open_add('4010', v, null, jsonb_build_object('S', a."studentId", 'INV', a."invoiceId", 'M', a.imonth), 'adjust',
        'pay:' || a.pid, 'Davr yopilgach biriktirilgan to''lov — biriktirishdan oldingi qarz');
    elsif a."invoiceId" is null and coalesce(a.account, '4010') <> '6310' then   -- taqsimoti aniq emas: biriktirilgan holicha qoladi
      perform app.fin_gl_open_prob('warn', 'late_match_manual', 'pay:' || a.pid, v,
        'Davr yopilgach biriktirilgan to''lov taqsimotida faktura yo''q — suratdagi ta''sirini buxgalter qo''lda ayiradi («To''lovlar» ro''yxati)');
      continue;
    else
      perform app.fin_gl_open_add('6310', v, null, jsonb_build_object('S', a."studentId"), 'adjust', 'pay:' || a.pid,
        'Davr yopilgach biriktirilgan to''lov — biriktirishdan oldingi avans');
    end if;
    if coalesce(a.account, '4010') <> '6310' and coalesce(a."fromCredit", 0) <> 0 then
      perform app.fin_gl_open_add('6310', -a."fromCredit", null, jsonb_build_object('S', a."studentId"), 'adjust', 'pay:' || a.pid,
        'Davr yopilgach biriktirishda sarflangan avans qaytarildi');
    end if;
    perform app.fin_gl_open_add('6390', -coalesce(a."fromCash", 0), null, jsonb_build_object('PAY', a.pid), 'adjust', 'pay:' || a.pid, 'Aniqlanmagan tushum');
  end loop;
  -- (a2) pulsiz avans qo'llash (sverka 3-bo'limi: Dt 6310 Kt 4010) surat paytigacha. Boshlanish oyi (va keyingi oy) fakturasiga
  --     qo'llangani teskari qilinmaydi: suratda u «oldindan to'langan» bo'lib allaqachon 6310 da. Qaysi fakturaga ketgani —
  --     app.fin_credit_moves (o'zgarishlar jurnali); aniqlanmasa — avvalgidek (dekabr qarziga) va ogohlantirish.
  for r in select l.* from public.credit_ledger l
            where l.provider = 'credit' and l.reason = 'applied' and coalesce(l.delta, 0) < 0
              and l.at >= v_t0 and l.at <= v_at order by l.id loop
    select coalesce(sum(m.amount) filter (where m.month > v_m), 0), count(*) > 0 into v_fut, v_known from app.fin_credit_moves(r."studentId", r.at, -r.delta) m;
    if not v_known then
      perform app.fin_gl_open_prob('warn', 'credit_apply_unknown', 'cl:' || r.id, -r.delta, 'O''quvchi ' || r."studentId"
        || ': yanvarda qo''llangan avans qaysi oy fakturasiga ketgani aniqlanmadi — dekabr qarziga deb olindi; yanvar fakturasiga ketgan bo''lsa 4010 va 6310 ni buxgalter kamaytiradi');
    end if;
    perform app.fin_gl_open_add('4010', -r.delta - v_fut, null, jsonb_build_object('S', r."studentId"), 'adjust', 'cl:' || r.id,
      'Surat paytigacha avansdan qoplangan qarz qaytarildi');
    perform app.fin_gl_open_add('6310', r.delta + v_fut, null, jsonb_build_object('S', r."studentId"), 'adjust', 'cl:' || r.id,
      'Surat paytigacha qo''llangan avans qaytarildi');
  end loop;
  -- (a2b) audit 2026-12-17 (R4-2, R6-6): sverkaning yangi avans manbalari surat paytigacha — ular yanvarda yoziladi, suratda esa allaqachon
  --   bor; o'quvchi qatorlaridagi ta'siri teskari (fin-gl-sync.sql 3b bilan bir xil qatorlar): bemor kuni krediti (Kt 6310) va avans
  --   ko'chirmasi (PR-19: Dt 6310 [manba] Kt 6310 [qabul qiluvchi]; qabul qiluvchi fakturalariga qo'llangan qismi — Dt 6310 Kt 4010).
  for r in select l.* from public.credit_ledger l
            where l.reason = 'sick_refund' and coalesce(l.delta, 0) > 0
              and l.at >= (p_start::timestamp at time zone 'Asia/Tashkent') and l.at <= v_at order by l.id loop
    perform app.fin_gl_open_add('6310', r.delta, null, jsonb_build_object('S', r."studentId"), 'adjust', 'cl:' || r.id,
      'Surat paytigacha avansga qaytarilgan bemor kunlari ayirildi');
  end loop;
  for r in select * from app.fin_reattr_used(p_start, v_at) q order by q.id loop
    continue when coalesce(r.sfrom, '') = '' or coalesce(r.sto, '') = '';
    select coalesce(sum(m.amount) filter (where m.month > v_m), 0), count(*) > 0 into v_fut, v_known from app.fin_credit_moves(r.sto, r.at, r.used) m;
    if r.used > 0 and not v_known then
      perform app.fin_gl_open_prob('warn', 'credit_apply_unknown', 'pay:' || r.id, r.used, 'O''quvchi ' || r.sto
        || ': yanvarda ko''chirilgan avans qaysi oy fakturasiga ketgani aniqlanmadi — dekabr qarziga deb olindi; yanvar fakturasiga ketgan bo''lsa 4010 va 6310 ni buxgalter kamaytiradi');
    end if;
    perform app.fin_gl_open_add('6310', -r.amount, null, jsonb_build_object('S', r.sfrom), 'adjust', 'pay:' || r.id,
      'Surat paytigacha ko''chirilgan avans manbaga qaytarildi');
    perform app.fin_gl_open_add('6310', r.amount - r.used + v_fut, null, jsonb_build_object('S', r.sto), 'adjust', 'pay:' || r.id,
      'Surat paytigacha ko''chirilgan avans qabul qiluvchidan ayirildi');
    perform app.fin_gl_open_add('4010', r.used - v_fut, null, jsonb_build_object('S', r.sto), 'adjust', 'pay:' || r.id,
      'Surat paytigacha ko''chirilgan avansdan qoplangan qarz qaytarildi');
  end loop;
  -- (a2c) eski (boshlanishdan oldingi oy) faktura narxi tushgan yoki holat bo'yicha bekor bo'lib, ortiqcha to'lov avansga o'tgan (sverka
  --     3b (c): yanvarda Dt 4010 Kt 6310) — shu ko'chish teskari. Narx tuzatmasining o'zi dekabrniki (suratdagi yangi summa).
  for r in select l.*, (select i.id from public.invoices i where i."studentId" = l."studentId" and i.month = l.month
                         order by (i.id = l."studentId" || '__' || l.month) desc, i.id limit 1) as inv
             from public.credit_ledger l
            where l.provider = 'recompute' and l.reason = 'recompute' and coalesce(l.delta, 0) > 0 and coalesce(l.month, '') <= v_m
              and l.at >= v_t0 and l.at <= v_at order by l.id loop
    perform app.fin_gl_open_add('4010', -r.delta, null, jsonb_build_object('S', r."studentId", 'INV', r.inv, 'M', r.month), 'adjust', 'cl:' || r.id,
      'Surat paytigacha avansga o''tgan ortiqcha to''lov (yanvar yozuvi)');
    perform app.fin_gl_open_add('6310', r.delta, null, jsonb_build_object('S', r."studentId"), 'adjust', 'cl:' || r.id,
      'Surat paytigacha avansga o''tgan ortiqcha to''lov (yanvar yozuvi)');
  end loop;
  -- (a2d) qo'lda tuzatilgan avans (add_credit / adjust_credit): bosh kitobga avtomatik yozilmaydi (PR-20 — qo'lda jurnal), qaysi davrniki
  --     ekanini tizim bilmaydi — suratdagi holat qoladi, buxgalter hal qiladi
  for r in select l.* from public.credit_ledger l
            where l.at >= v_t0 and l.at <= v_at and coalesce(l.provider, '') = '' and coalesce(l.delta, 0) <> 0 and coalesce(l.reason, '') <> 'sick_refund'
              and not exists (select 1 from public.refunds f where f.target = 'credit' and f."studentId" = l."studentId" and f."createdAt" = l.at)
            order by l.id loop
    perform app.fin_gl_open_prob('warn', 'jan_credit_manual', 'cl:' || r.id, r.delta, 'O''quvchi ' || r."studentId" || ' avansi '
      || to_char(r.at at time zone 'Asia/Tashkent', 'DD.MM.YYYY') || ' kuni qo''lda tuzatilgan (' || trim_scale(r.delta)
      || ' so''m) va boshlang''ich qoldiqqa kirgan — yangi yil tuzatmasi bo''lsa buxgalter ayiradi');
  end loop;
  -- (a4) qaytarilgan pul (naqd KO-2, bank, karta) surat paytigacha: fakturadan — qarz qayta ochilgan, avansdan — avans kamaygan,
  --     biriktirilmagan to'lovdan — 6390 dan chiqqan; bosh kitobda bu yanvar yozuvi (kassa hujjati / bank qatori). Naqd qaytarish kuni —
  --     hujjatning kassa kuni.
  for r in select f.*, i.month as imonth, p.id as pid, app.pay_rday(p."createdAt", p."receivedAt", p.raw) as pday
             from public.refunds f
             left join public.cash_docs c on c.id = f."cashDocId"
             left join public.invoices i on f.target = 'invoice' and i.id = f."targetId"
             left join public.payments p on f.target = 'payment' and p.id = f."targetId"
            where coalesce(f.amount, 0) > 0 and f."createdAt" <= v_at
              and coalesce(c."businessDay", (f."createdAt" at time zone 'Asia/Tashkent')::date) >= p_start
            order by f.id loop
    if r.target = 'invoice' and coalesce(r.imonth, r.month, '') <= v_m then
      perform app.fin_gl_open_add('4010', -r.amount, null, jsonb_build_object('S', r."studentId", 'INV', r."targetId", 'M', r.imonth), 'adjust', 'rf:' || r.id,
        'Surat paytigacha fakturadan qaytarilgan pul (yanvar yozuvi)');
    elsif r.target in ('invoice', 'credit') then
      perform app.fin_gl_open_add('6310', -r.amount, null, jsonb_build_object('S', r."studentId"), 'adjust', 'rf:' || r.id,
        'Surat paytigacha avansdan qaytarilgan pul (yanvar yozuvi)');
    elsif r.target = 'payment' and r.pday < p_start then
      perform app.fin_gl_open_add('6390', -r.amount, null, jsonb_build_object('PAY', r.pid), 'adjust', 'rf:' || r.id,
        'Surat paytigacha qaytarilgan aniqlanmagan tushum (yanvar yozuvi)');
    end if;
  end loop;
  -- (a3) kassa: surat olinguncha o'tgan yanvar hujjatlari (haqiqiy hujjatlar soni — kun hali yopilmagan bo'lsa ham)
  for r in select c.desk, c."businessDay" as day, count(*) as n, sum(c.amount) as amt
             from public.cash_docs c join public.cash_desks kd on kd.id = c.desk
            where not coalesce(kd."isTest", false) and c."businessDay" >= p_start and c.op in ('in_tuition', 'out_refund', 'nc_offset', 'out_salary')
              and c.status in ('posted', 'void') and c."postedAt" <= v_at and not coalesce(c."voidedAt" <= v_at, false)
            group by 1, 2 order by 1, 2 loop
    perform app.fin_gl_open_prob('info', 'jan_cash_docs', 'desk:' || r.desk || ':' || r.day, r.amt,
      'Kassa «' || r.desk || '» ' || to_char(r.day, 'DD.MM') || ': surat olinguncha ' || r.n
      || ' ta hujjat (o''quv to''lovi, qaytarish, o''zaro hisob, maosh) — tuzatish qatorlari bilan ayirildi');
  end loop;

  -- (b) eski (boshlanishdan oldingi oy) faktura 1-yanvardan surat paytigacha bekor qilingan — sverka uni yanvarda bekor qiladi
  for r in select i.*, (select min(cl.at) from public.change_log cl
                         where cl.tbl = 'invoices' and cl.row_id = i.id and cl.op = 'UPDATE'
                           and cl.changes -> 'status' ->> 1 in ('canceled', 'cancelled', 'reversed')) as cat
             from public.invoices i
            where coalesce(i.status, '') in ('canceled', 'cancelled', 'reversed') and coalesce(i.month, '') ~ '^\d{4}-(0[1-9]|1[0-2])$'
              and (i.month || '-01')::date < p_start and coalesce(i."studentId", '') <> ''
            order by i.id loop
    if r.cat is null or (r.cat at time zone 'Asia/Tashkent')::date < p_start or r.cat > v_at then continue; end if;
    select coalesce(sum(case when jsonb_typeof(e.value) = 'number' then (e.value #>> '{}')::numeric else 0 end), 0) into v_psum
      from jsonb_each(case when jsonb_typeof(r."discountParts") = 'object' then r."discountParts" else '{}'::jsonb end) e;
    v_gross := coalesce(r."grossAmount", coalesce(r.amount, 0) + v_psum);
    if v_gross <= 0 then continue; end if;
    perform app.fin_gl_open_add('4010', v_gross - v_psum, null, jsonb_build_object('S', r."studentId", 'INV', r.id, 'M', r.month), 'adjust',
      'inv:' || r.id, 'Surat paytigacha bekor qilingan faktura qaytarildi (yanvarda bekor yozuvi)');
    if coalesce(r."paidAmount", 0) > 0 then
      perform app.fin_gl_open_prob('warn', 'jan_cancel_paid', 'inv:' || r.id, r."paidAmount",
        'Bekor qilingan fakturaga to''lov bor edi — buxgalter tekshiradi');
    end if;
  end loop;

  -- (c) dekabr va undan oldingi maosh 1-yanvardan surat paytigacha berilgan. Suratdagi qarz (app.salary_owed) xodimning HAMMA oylarini
  --     yig'adi: tasdiqlash tartibidan oldingi oyda — maosh yozuvining o'zi, tasdiqlash tartibida — vedomosti tasdiqlangan oy. Shu
  --     qarzni kamaytirgan har to'lov teskari qo'shiladi (vedomost qatori bor-yo'qligidan qat'i nazar).
  select nullif(btrim(coalesce(c."payrollApprovalFrom", '')), '') into v_from from public.config c where c.id = 'finance';
  for r in select sp."teacherId" as pid, sp.month, sum(coalesce(sp.paid, 0)) as paid
             from public.salary_payments sp
            where app.fin_text_day(sp.date) >= p_start and sp."createdAt" <= v_at and coalesce(sp.month, '') <> '' and sp.month <= v_m
              and coalesce(sp."teacherId", '') <> ''
              and (v_from is null or sp.month < v_from or exists (select 1 from public.payroll_runs pr where pr.id = sp.month and pr.status = 'approved'))
            group by sp."teacherId", sp.month order by 1, 2 loop
    perform app.fin_gl_open_add('6710', -r.paid, null, jsonb_build_object('E', coalesce(v_card ->> (r.month || '|' || r.pid), v_pcard ->> r.pid, r.pid), 'M', r.month),
      'adjust', 'sal:' || r.pid || ':' || r.month, 'Surat paytigacha berilgan maosh qaytarildi (yanvar to''lovi)');   -- E — karta (A2-F4)
  end loop;
  for r in select x.id, x.status from public.payroll_runs x
            where v_from is not null and x.id >= v_from and x.id <= v_m and x.status <> 'approved' order by x.id loop
    perform app.fin_gl_open_prob('warn', 'payroll_open', 'run:' || r.id, null,
      r.id || ' oyi vedomosti tasdiqlanmagan — shu oy maosh qarzi 6710 ga kirmagan');
  end loop;

  -- (d) tasdiqlangan, kassadan berilmagan qaytarishlar — buxgalter hal qiladi (avansda turgan bo'lsa — 6310 da bor)
  for x in select e from jsonb_array_elements(coalesce(s.payload -> 'refundsPending', '[]'::jsonb)) e loop
    perform app.fin_gl_open_prob('warn', 'refund_pending', 'doc:' || (x ->> 'id'), (x ->> 'amount')::numeric,
      'Berilmagan qaytarish — majburiyat 6310 da hisobga olinganini buxgalter tekshiradi (FD-42)');
  end loop;

  if s.late then
    select count(*) into v_n from pg_temp.gl_open_calc c where c.origin = 'adjust';
    perform app.fin_gl_open_prob('info', 'snapshot_late', 'snap:' || s.id, null,
      'Surat ' || to_char(s."createdAt" at time zone 'Asia/Tashkent', 'DD.MM.YYYY HH24:MI') || ' da olingan — shu paytgacha yanvar harakatlari uchun '
      || v_n || ' ta tuzatish qatori');
  end if;
end $$;
revoke all on function app.fin_gl_open_calc(date, text) from public, anon, authenticated;

-- Tizim qismi barmoq izi (tasdiqlashdan oldin qayta hisoblash bilan solishtirish uchun).
create or replace function app.fin_gl_open_fp_calc() returns text
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v text;
begin
  select coalesce(string_agg(concat_ws('|', c.account, trim_scale(c.debit), trim_scale(c.credit), c.article, c.analytics::text, c.origin, c.ref),
                             E'\n' order by c.origin, c.account, c.ref, c.analytics::text, c.debit, c.credit), '')
    into v from pg_temp.gl_open_calc c;
  return v;
end $$;
revoke all on function app.fin_gl_open_fp_calc() from public, anon, authenticated;

create or replace function app.fin_gl_open_fp_stored(p_id text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(string_agg(concat_ws('|', l.account, trim_scale(l.debit), trim_scale(l.credit), l."articleId", l.analytics::text, l.origin, l.ref),
                             E'\n' order by l.origin, l.account, l.ref, l.analytics::text, l.debit, l.credit), '')
    from public.gl_opening_lines l where l."openingId" = p_id and l.origin <> 'accountant'
$$;
revoke all on function app.fin_gl_open_fp_stored(text) from public, anon, authenticated;

-- Tekshiruv: hisobvaraqlar bo'yicha jamlar, nazorat va farq, balans, tayyorlik sabablari.
create or replace function app.fin_gl_open_check(p_id text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  o public.gl_openings%rowtype; s public.fin_snapshots%rowtype; v_reasons text[] := '{}'; v_acc jsonb; v_dt numeric; v_kt numeric;
  v_lock date; v_hash_ok boolean; v_latest text; r record;
begin
  select * into o from public.gl_openings x where x.id = p_id;
  if not found then return null; end if;
  if o."snapshotId" is null then
    v_reasons := v_reasons || 'no_snapshot'::text;
  else
    select * into s from public.fin_snapshots x where x.id = o."snapshotId";
    v_hash_ok := s.hash = encode(sha256(convert_to(s.payload::text, 'UTF8')), 'hex') and s.hash = o."snapshotHash";
    if not v_hash_ok then v_reasons := v_reasons || 'snapshot_hash'::text; end if;
    v_latest := app.fin_gl_open_snap(o."glStart");
    if v_latest is distinct from o."snapshotId" then v_reasons := v_reasons || 'snapshot_newer'::text; end if;
  end if;
  select f."lockedThrough" into v_lock from public.fin_org f where f.id = 'main';
  if v_lock is null or v_lock < o."glStart" - 1 then v_reasons := v_reasons || 'not_locked'::text; end if;
  -- Audit 2026-12-17 (R6-2): kun qulfi (yanvar kunlari yopilgan) boshlang'ich qoldiqni endi to'xtatmaydi (fin_gl_insert), lekin
  --   boshlanish oyi bosh kitobda qulflangan bo'lsa yozuv yozilmaydi — tayyorlik shuni oldindan aytadi (avval «tayyor» deb, tasdiqlashda
  --   fin:gl_period_locked bilan rad etilardi).
  if exists (select 1 from public.gl_periods g where g.id = to_char(o."glStart", 'YYYY-MM') and g.status = 'locked') then
    v_reasons := v_reasons || 'period_locked'::text;
  end if;
  if o."glStart" > app.fin_today() then v_reasons := v_reasons || 'future'::text; end if;
  if exists (select 1 from jsonb_array_elements(o.problems) e where e ->> 'level' = 'error') then v_reasons := v_reasons || 'problem_errors'::text; end if;
  if not exists (select 1 from public.gl_opening_lines l where l."openingId" = o.id) then v_reasons := v_reasons || 'empty'::text; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'account', g.account, 'name', g.name, 'kind', g.kind,
           'system', g.sys, 'adjust', g.adj, 'accountant', g.accl, 'total', g.tot, 'lines', g.n,
           'required', g.req, 'control', g.ctl,
           'diff', case when g.ctl is not null then g.tot - g.ctl end,
           'ok', case when g.ctl is null then not g.req else g.tot = g.ctl end) order by g.account), '[]'::jsonb)
    into v_acc
    from (select coalesce(l.account, c.key) as account, a."nameUz" as name, a.kind,
                 coalesce(l.sys, 0) as sys, coalesce(l.adj, 0) as adj, coalesce(l.accl, 0) as accl,
                 coalesce(l.sys, 0) + coalesce(l.adj, 0) + coalesce(l.accl, 0) as tot, coalesce(l.n, 0) as n,
                 coalesce(l.req, false) as req,
                 case when c.key is not null then coalesce((c.value ->> 'debit')::numeric, 0) - coalesce((c.value ->> 'credit')::numeric, 0) end as ctl
            from (select x.account,
                         sum(x.debit - x.credit) filter (where x.origin = 'system') as sys,
                         sum(x.debit - x.credit) filter (where x.origin = 'adjust') as adj,
                         sum(x.debit - x.credit) filter (where x.origin = 'accountant') as accl,
                         count(*) as n, bool_or(x.origin <> 'accountant') as req
                    from public.gl_opening_lines x where x."openingId" = o.id group by x.account) l
            full join jsonb_each(o.controls) c on c.key = l.account
            left join public.gl_accounts a on a.code = coalesce(l.account, c.key)) g;
  for r in select e from jsonb_array_elements(v_acc) e loop
    if (r.e ->> 'required')::boolean and r.e -> 'control' = 'null'::jsonb then
      v_reasons := v_reasons || ('control_missing:' || (r.e ->> 'account'));
    elsif r.e -> 'control' <> 'null'::jsonb and (r.e ->> 'diff')::numeric <> 0 then
      v_reasons := v_reasons || ('control_diff:' || (r.e ->> 'account'));
    end if;
  end loop;
  -- jamlar — hisobvaraqlar qoldig'i bo'yicha (debet qoldiqlari jami = kredit qoldiqlari jami bo'lishi kerak)
  select coalesce(sum(greatest(t.s, 0)), 0), coalesce(sum(greatest(-t.s, 0)), 0) into v_dt, v_kt
    from (select l.account, sum(l.debit - l.credit) as s from public.gl_opening_lines l join public.gl_accounts a on a.code = l.account
           where l."openingId" = o.id and a.kind <> 'BT' group by l.account) t;
  if v_dt <> v_kt then v_reasons := v_reasons || 'unbalanced'::text; end if;
  return jsonb_build_object('ready', cardinality(v_reasons) = 0, 'reasons', to_jsonb(v_reasons), 'accounts', v_acc,
                            'debit', v_dt, 'credit', v_kt, 'diff0000', v_kt - v_dt, 'snapshotHashOk', v_hash_ok, 'latestSnapshot', v_latest,
                            'lockedThrough', v_lock);
end $$;
revoke all on function app.fin_gl_open_check(text) from public, anon, authenticated;

-- Hisoblangan qatorlarni saqlash (buxgalter qatorlari saqlanib qoladi, raqamlar qaytadan).
create or replace function app.fin_gl_open_store(p_id text, p_acc jsonb) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  delete from public.gl_opening_lines l where l."openingId" = p_id;
  insert into public.gl_opening_lines (id, "openingId", "lineNo", account, debit, credit, "articleId", analytics, origin, ref, note)
  select 'gopl_' || replace(gen_random_uuid()::text, '-', ''), p_id, row_number() over (order by z.ord, z.account, case z.origin when 'system' then 0 when 'adjust' then 1 else 2 end, z.ref, z.n), z.account, z.debit,
         z.credit, z.article, z.analytics, z.origin, z.ref, z.note
    from (select 1 as ord, c.account, c.debit, c.credit, c.article, c.analytics, c.origin, c.ref, c.note, 0 as n from pg_temp.gl_open_calc c
          union all
          select 2, x ->> 'account', (x ->> 'debit')::numeric, (x ->> 'credit')::numeric, nullif(x ->> 'articleId', ''), coalesce(x -> 'analytics', '{}'::jsonb),
                 'accountant', '', coalesce(x ->> 'note', ''), n::int
            from jsonb_array_elements(coalesce(p_acc, '[]'::jsonb)) with ordinality t(x, n)) z;
end $$;
revoke all on function app.fin_gl_open_store(text, jsonb) from public, anon, authenticated;

create or replace function app.fin_gl_open_acc_lines(p_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('account', l.account, 'debit', l.debit, 'credit', l.credit, 'articleId', l."articleId",
                                               'analytics', l.analytics, 'note', l.note) order by l."lineNo"), '[]'::jsonb)
    from public.gl_opening_lines l where l."openingId" = p_id and l.origin = 'accountant'
$$;
revoke all on function app.fin_gl_open_acc_lines(text) from public, anon, authenticated;

-- Tirik (bekor qilinmagan) boshlang'ich qoldiq, bo'lmasa — eng oxirgisi.
create or replace function app.fin_gl_open_current(p_start date) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select o.id from public.gl_openings o where o."glStart" = p_start order by (o.status <> 'void') desc, o."createdAt" desc, o.id desc limit 1
$$;
revoke all on function app.fin_gl_open_current(date) from public, anon, authenticated;

-- ---------- RPC ----------
-- Holat: boshlang'ich qoldiq (sarlavha, qatorlar, hisobvaraqlar bo'yicha solishtiruv, muammolar, tayyorlik), suratlar, 0000 qoldig'i.
create or replace function public.fin_gl_opening_state() returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_start date := app.fin_gl_start(); v_id text; o public.gl_openings%rowtype;
begin
  if not app.fin_gl_reader() then
    raise exception 'Bosh kitobni ko''rish huquqi yo''q' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  v_id := app.fin_gl_open_current(v_start);
  select * into o from public.gl_openings x where x.id = v_id;
  return jsonb_build_object(
    'start', v_start, 'asOf', v_start - 1, 'today', app.fin_today(),
    'can', jsonb_build_object('edit', app.fin_gl_open_rights(), 'approve', app.is_admin()),   -- faqat tugmalar uchun; huquqni har RPC o'zi tekshiradi
    'snapshots', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'version', s.version, 'takenAt', s."createdAt", 'late', s.late, 'early', s.early, 'locked', s.locked,
                                                               'hashOk', s.hash = encode(sha256(convert_to(s.payload::text, 'UTF8')), 'hex'),
                                                               'totals', s.payload -> 'totals') order by s.version desc)
                             from public.fin_snapshots s where s."asOfDay" = v_start - 1), '[]'::jsonb),
    'gl0000', (select coalesce(sum(l.debit - l.credit), 0) from public.gl_lines l where l.account = '0000'),
    'opening', case when v_id is null then null else jsonb_build_object(
      'id', o.id, 'status', o.status, 'rev', o.rev, 'snapshotId', o."snapshotId", 'builtAt', o."builtAt", 'builtByName', o."builtByName",
      'note', o.note, 'approvedAt', o."approvedAt", 'approvedByName', o."approvedByName", 'voidedAt', o."voidedAt",
      'voidedByName', o."voidedByName", 'voidReason', o."voidReason", 'entries', o.entries, 'problems', o.problems,
      'controls', o.controls,
      'check', app.fin_gl_open_check(o.id),
      'lines', coalesce((select jsonb_agg(jsonb_build_object('lineNo', l."lineNo", 'account', l.account, 'debit', l.debit, 'credit', l.credit,
                                                             'articleId', l."articleId", 'analytics', l.analytics, 'origin', l.origin, 'ref', l.ref,
                                                             'note', l.note) order by l."lineNo")
                           from (select * from public.gl_opening_lines x where x."openingId" = o.id order by x."lineNo" limit 5000) l), '[]'::jsonb)) end);
end $$;
revoke all on function public.fin_gl_opening_state() from public, anon;
grant execute on function public.fin_gl_opening_state() to authenticated;

-- Tuzish (qayta tuzish): tizim qismini suratdan hisoblaydi; buxgalter qatorlari va nazorat jamlari saqlanadi.
--   p = { snapshotId (bo'sh — o'sha kunning eng oxirgi surati) }.
create or replace function public.fin_gl_opening_build(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_start date := app.fin_gl_start(); v_snap text := nullif(btrim(coalesce(p ->> 'snapshotId', '')), '');
  o public.gl_openings%rowtype; s public.fin_snapshots%rowtype; v_id text; v_acc jsonb; v_prev text; v_have boolean;
begin
  if not app.fin_gl_open_rights() then
    raise exception 'Boshlang''ich qoldiqni buxgalter yoki Direktor tuzadi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_opening'));
  v_snap := coalesce(v_snap, app.fin_gl_open_snap(v_start));
  select * into s from public.fin_snapshots x where x.id = v_snap;
  if not found or s."asOfDay" is distinct from v_start - 1 then
    raise exception '% holati surati topilmadi — avval Direktor «Davr» → «Yangi surat» bilan uni oladi', to_char(v_start - 1, 'DD.MM.YYYY')
      using errcode = 'P0002', hint = 'fin:gl_opening_no_snapshot';
  end if;
  if s.hash <> encode(sha256(convert_to(s.payload::text, 'UTF8')), 'hex') then
    raise exception 'Surat xeshi mos emas — surat buzilgan' using errcode = '22023', hint = 'fin:gl_opening_snapshot';
  end if;
  v_id := app.fin_gl_open_current(v_start);
  select * into o from public.gl_openings x where x.id = v_id and x.status <> 'void' for update;
  v_have := found;
  if v_have and o.status = 'approved' then
    raise exception 'Boshlang''ich qoldiq tasdiqlangan — o''zgartirish uchun Direktor uni bekor qiladi' using errcode = '22023', hint = 'fin:gl_opening_approved';
  end if;
  v_prev := current_setting('iqror.gl_open_rpc', true);
  perform set_config('iqror.gl_open_rpc', '1', true);
  if not v_have then
    v_id := 'gop_' || (select coalesce(max(substr(x.id, 5)::int), 0) + 1 from public.gl_openings x);
    insert into public.gl_openings (id, "glStart", "createdBy") values (v_id, v_start, v_uid);
    v_acc := '[]'::jsonb;
  else
    v_acc := app.fin_gl_open_acc_lines(v_id);
  end if;
  perform app.fin_gl_open_calc(v_start, v_snap);
  perform app.fin_gl_open_store(v_id, v_acc);
  update public.gl_openings set "snapshotId" = v_snap, "snapshotHash" = s.hash, "builtAt" = app.fin_now(), "builtBy" = v_uid,
         "builtByName" = case when v_uid is null then '' else app.fin_exp_who(v_uid) end, rev = rev + 1,
         problems = coalesce((select jsonb_agg(jsonb_build_object('level', g.level, 'kind', g.kind, 'ref', g.ref, 'amount', g.amount, 'message', g.message)
                                               order by case g.level when 'error' then 0 when 'warn' then 1 else 2 end, g.kind, g.ref)
                                from pg_temp.gl_open_prob g), '[]'::jsonb)
   where id = v_id;
  perform set_config('iqror.gl_open_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'id', v_id, 'snapshotId', v_snap, 'check', app.fin_gl_open_check(v_id),
                            'rev', (select x.rev from public.gl_openings x where x.id = v_id));
end $$;
revoke all on function public.fin_gl_opening_build(jsonb) from public, anon;
grant execute on function public.fin_gl_opening_build(jsonb) to authenticated;

-- Buxgalter qatorlari va nazorat jamlari (to'liq almashtiriladi). p = { id, rev, lines: [{account, debit, credit, articleId, analytics, note}],
--   controls: [{account, debit, credit}], note }.
create or replace function public.fin_gl_opening_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  o public.gl_openings%rowtype; v_l jsonb; v_i int := 0; v_acc public.gl_accounts%rowtype; v_art public.fin_articles%rowtype;
  v_dt numeric; v_kt numeric; v_lines jsonb := '[]'::jsonb; v_ctl jsonb := '{}'::jsonb; v_an jsonb; v_note text; v_prev text;
  v_sys text[];
begin
  if not app.fin_gl_open_rights() then
    raise exception 'Boshlang''ich qoldiqni buxgalter yoki Direktor kiritadi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Ma''lumot yuborilmagan' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_opening'));
  select * into o from public.gl_openings x where x.id = p ->> 'id' for update;
  if not found then
    raise exception 'Boshlang''ich qoldiq topilmadi — avval tuzing' using errcode = 'P0002', hint = 'fin:gl_not_found';
  end if;
  if o.status <> 'draft' then
    raise exception 'Faqat tuzilayotgan boshlang''ich qoldiq o''zgaradi' using errcode = '22023', hint = 'fin:gl_opening_approved';
  end if;
  if (p ->> 'rev') is null or (p ->> 'rev') !~ '^\d+$' or (p ->> 'rev')::int <> o.rev then
    raise exception 'Boshlang''ich qoldiq boshqa joyda o''zgargan — yangilab, qayta kiriting' using errcode = '40001', hint = 'fin:gl_opening_rev';
  end if;
  select coalesce(array_agg(distinct l.account), '{}') into v_sys from public.gl_opening_lines l where l."openingId" = o.id and l.origin <> 'accountant';

  if p ? 'lines' and jsonb_typeof(p -> 'lines') <> 'array' then
    raise exception 'Qatorlar ro''yxat bo''lishi kerak' using errcode = '22023', hint = 'fin:gl_line';
  end if;
  if jsonb_array_length(coalesce(p -> 'lines', '[]'::jsonb)) > 2000 then
    raise exception 'Qatorlar juda ko''p (2000 gacha)' using errcode = '22023', hint = 'fin:gl_line';
  end if;
  for v_l in select x from jsonb_array_elements(coalesce(p -> 'lines', '[]'::jsonb)) x loop
    v_i := v_i + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception '%-qator noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    select * into v_acc from public.gl_accounts a where a.code = v_l ->> 'account';
    if not found or not v_acc.active then
      raise exception '%-qator: hisobvaraq «%» yo''q yoki faol emas', v_i, coalesce(v_l ->> 'account', '') using errcode = '22023', hint = 'fin:gl_account';
    end if;
    if v_acc.kind in ('T', 'X') then
      raise exception '%-qator: % — boshlang''ich qoldig''i bo''lmaydi (daromad / xarajat hisoblari yil oxirida yopiladi, 0000 — texnik)', v_i, v_acc.code
        using errcode = '22023', hint = 'fin:gl_opening_account';
    end if;
    begin
      v_dt := coalesce(nullif(v_l ->> 'debit', '')::numeric, 0);
      v_kt := coalesce(nullif(v_l ->> 'credit', '')::numeric, 0);
    exception when others then
      raise exception '%-qator: summa noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_amount';
    end;
    if (v_dt <> 0) = (v_kt <> 0) or v_dt < 0 or v_kt < 0 or v_dt <> round(v_dt, 2) or v_kt <> round(v_kt, 2) or v_dt >= 1e12 or v_kt >= 1e12 then
      raise exception '%-qator: debet yoki kreditdan bittasi (musbat, 2 xonali)', v_i using errcode = '22023', hint = 'fin:gl_amount';
    end if;
    v_art := null;
    if nullif(v_l ->> 'articleId', '') is not null then
      select * into v_art from public.fin_articles f where f.id = v_l ->> 'articleId';
      if not found or not v_art.active then
        raise exception '%-qator: statiya «%» yo''q yoki faol emas', v_i, v_l ->> 'articleId' using errcode = '22023', hint = 'fin:gl_article';
      end if;
    end if;
    if v_l ? 'analytics' and jsonb_typeof(v_l -> 'analytics') not in ('object', 'null') then
      raise exception '%-qator: tahlil noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    v_an := coalesce(nullif(v_l -> 'analytics', 'null'::jsonb), '{}'::jsonb);
    if exists (select 1 from jsonb_each(v_an) e
                where e.key !~ '^[A-Z]{1,4}$' or jsonb_typeof(e.value) <> 'string' or length(e.value #>> '{}') not between 1 and 120) then
      raise exception '%-qator: tahlil kalitlari (S, E, C, K, B, CH …) va qiymatlari matn bo''lishi kerak', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    v_note := btrim(coalesce(v_l ->> 'note', ''));
    if length(v_note) > 300 then
      raise exception '%-qator: izoh juda uzun', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    if v_acc.code = any (v_sys) and length(v_note) < 3 then
      raise exception '%-qator: % — tizim hisoblagan hisobvaraq; qo''shimcha qatorga izoh yozing (farq sababi)', v_i, v_acc.code
        using errcode = '22023', hint = 'fin:gl_opening_note';
    end if;
    v_lines := v_lines || jsonb_build_object('account', v_acc.code, 'debit', v_dt, 'credit', v_kt,
      'articleId', coalesce(v_art.id, case when app.fin_gl_needs_article(v_acc.code) then 'OP-23' end), 'analytics', v_an, 'note', v_note);
  end loop;

  if p ? 'controls' then
    if jsonb_typeof(p -> 'controls') <> 'array' then
      raise exception 'Nazorat jamlari ro''yxat bo''lishi kerak' using errcode = '22023', hint = 'fin:gl_line';
    end if;
    v_i := 0;
    for v_l in select x from jsonb_array_elements(p -> 'controls') x loop
      v_i := v_i + 1;
      select * into v_acc from public.gl_accounts a where a.code = v_l ->> 'account';
      if not found then
        raise exception 'Nazorat %: hisobvaraq «%» rejada yo''q', v_i, coalesce(v_l ->> 'account', '') using errcode = '22023', hint = 'fin:gl_account';
      end if;
      begin
        v_dt := coalesce(nullif(v_l ->> 'debit', '')::numeric, 0);
        v_kt := coalesce(nullif(v_l ->> 'credit', '')::numeric, 0);
      exception when others then
        raise exception 'Nazorat %: summa noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_amount';
      end;
      if (v_dt <> 0 and v_kt <> 0) or v_dt < 0 or v_kt < 0 or v_dt <> round(v_dt, 2) or v_kt <> round(v_kt, 2) or v_dt >= 1e12 or v_kt >= 1e12 then
        raise exception 'Nazorat %: debet yoki kreditdan bittasi (musbat, 2 xonali; 0 — qoldiq yo''q)', v_i using errcode = '22023', hint = 'fin:gl_amount';
      end if;
      if v_ctl ? v_acc.code then
        raise exception 'Nazorat %: hisobvaraq % ikki marta', v_i, v_acc.code using errcode = '22023', hint = 'fin:gl_line';
      end if;
      v_ctl := v_ctl || jsonb_build_object(v_acc.code, jsonb_build_object('debit', v_dt, 'credit', v_kt));
    end loop;
  else
    v_ctl := o.controls;
  end if;

  v_prev := current_setting('iqror.gl_open_rpc', true);
  perform set_config('iqror.gl_open_rpc', '1', true);
  if p ? 'lines' then
    -- tizim qatorlari o'zgarmaydi: ularni vaqtinchalik jadvalga olib, buxgalter qatorlari bilan qayta saqlaymiz
    perform app.fin_gl_open_calc(o."glStart", null);   -- bo'sh vaqtinchalik jadvallar
    insert into pg_temp.gl_open_calc
    select l.account, l.debit, l.credit, l."articleId", l.analytics, l.origin, l.ref, l.note
      from public.gl_opening_lines l where l."openingId" = o.id and l.origin <> 'accountant' order by l."lineNo";
    perform app.fin_gl_open_store(o.id, v_lines);
  end if;
  update public.gl_openings set controls = v_ctl, rev = rev + 1,
         note = case when p ? 'note' then left(btrim(coalesce(p ->> 'note', '')), 500) else note end
   where id = o.id;
  perform set_config('iqror.gl_open_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'id', o.id, 'rev', o.rev + 1, 'check', app.fin_gl_open_check(o.id));
end $$;
revoke all on function public.fin_gl_opening_set(jsonb) from public, anon;
grant execute on function public.fin_gl_opening_set(jsonb) to authenticated;

-- Tasdiqlash (FAQAT Direktor): tekshiruvlar va bosh kitobga «opening» yozuvlari. p = { id, rev }.
create or replace function public.fin_gl_opening_approve(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); o public.gl_openings%rowtype; v_chk jsonb; v_prev text; v_entries jsonb := '[]'::jsonb;
  r record; v_lines jsonb; v_dt numeric; v_kt numeric; v_res jsonb; v_parts int; v_part int; v_kindbt boolean;
begin
  if not app.is_admin() then
    raise exception 'Boshlang''ich qoldiqni faqat Direktor tasdiqlaydi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Ma''lumot yuborilmagan' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_opening'));
  select * into o from public.gl_openings x where x.id = p ->> 'id' for update;
  if not found then
    raise exception 'Boshlang''ich qoldiq topilmadi' using errcode = 'P0002', hint = 'fin:gl_not_found';
  end if;
  if o.status <> 'draft' then
    raise exception 'Boshlang''ich qoldiq allaqachon tasdiqlangan yoki bekor qilingan' using errcode = '22023', hint = 'fin:gl_opening_approved';
  end if;
  if (p ->> 'rev') is null or (p ->> 'rev') !~ '^\d+$' or (p ->> 'rev')::int <> o.rev then
    raise exception 'Boshlang''ich qoldiq siz ko''rgandan keyin o''zgargan — yangilab, qayta ko''ring' using errcode = '40001', hint = 'fin:gl_opening_rev';
  end if;
  v_chk := app.fin_gl_open_check(o.id);
  if not (v_chk ->> 'ready')::boolean then
    raise exception 'Boshlang''ich qoldiq tayyor emas: %', (select string_agg(x, ', ') from jsonb_array_elements_text(v_chk -> 'reasons') x)
      using errcode = '22023', hint = 'fin:gl_opening_not_ready', detail = (v_chk -> 'reasons')::text;
  end if;
  -- tizim qismi hozir ham shundaymi (tuzilgandan keyin ma'lumot o'zgarmaganmi)
  perform app.fin_gl_open_calc(o."glStart", o."snapshotId");
  if app.fin_gl_open_fp_calc() <> app.fin_gl_open_fp_stored(o.id) then
    raise exception 'Tuzilgandan keyin ma''lumot o''zgargan — boshlang''ich qoldiqni qayta tuzing' using errcode = '22023', hint = 'fin:gl_opening_stale';
  end if;
  -- tuzilgandan keyin suratni eskirtirgan yozuv kirgan bo'lsa (qatorlar o'zgarmagan bo'lsa ham)
  if exists (select 1 from pg_temp.gl_open_prob q where q.level = 'error') then
    raise exception 'Boshlang''ich qoldiq tayyor emas: %', (select string_agg(q.message, '; ' order by q.kind, q.ref) from pg_temp.gl_open_prob q where q.level = 'error')
      using errcode = '22023', hint = 'fin:gl_opening_stale';
  end if;

  -- yozuvlar: har hisobvaraq — bitta (400 qatordan ko'p — bo'laklar), qarshi tomoni 0000 (balansdan tashqari — 0000 siz)
  for r in select g.account, a."nameUz" as name, a.kind = 'BT' as bt, count(*) as n
             from (select l.account, l."articleId", l.analytics from public.gl_opening_lines l where l."openingId" = o.id
                    group by l.account, l."articleId", l.analytics having sum(l.debit - l.credit) <> 0) g
             join public.gl_accounts a on a.code = g.account
            group by g.account, a."nameUz", a.kind order by g.account loop
    v_parts := ceil(r.n / 400.0)::int;
    for v_part in 1 .. v_parts loop
      select coalesce(jsonb_agg(jsonb_build_object('account', q.account, 'debit', greatest(q.net, 0), 'credit', greatest(-q.net, 0),
                                                   'articleId', q.art, 'analytics', q.an) order by q.rn), '[]'::jsonb),
             coalesce(sum(greatest(q.net, 0)), 0), coalesce(sum(greatest(-q.net, 0)), 0)
        into v_lines, v_dt, v_kt
        from (select l.account, l."articleId" as art, l.analytics as an, sum(l.debit - l.credit) as net,
                     row_number() over (order by min(l."lineNo")) as rn
                from public.gl_opening_lines l where l."openingId" = o.id and l.account = r.account
               group by l.account, l."articleId", l.analytics having sum(l.debit - l.credit) <> 0) q
       where q.rn > (v_part - 1) * 400 and q.rn <= v_part * 400;
      if not r.bt then
        if v_dt > 0 then v_lines := v_lines || jsonb_build_object('account', '0000', 'debit', 0, 'credit', v_dt, 'note', 'Boshlang''ich qoldiq'); end if;
        if v_kt > 0 then v_lines := v_lines || jsonb_build_object('account', '0000', 'debit', v_kt, 'credit', 0, 'note', 'Boshlang''ich qoldiq'); end if;
      end if;
      v_res := app.fin_gl_insert('opening', o."glStart",
        left('Boshlang''ich qoldiq ' || to_char(o."glStart" - 1, 'DD.MM.YYYY') || ' holatiga: ' || r.account || ' ' || coalesce(r.name, '')
             || case when v_parts > 1 then ' (' || v_part || '/' || v_parts || ')' else '' end, 500),
        v_lines, jsonb_build_object('type', 'gl_opening', 'id', o.id, 'kind', 'a' || lower(r.account) || '_' || v_part, 'ver', 1), null, v_uid);
      v_entries := v_entries || to_jsonb(v_res ->> 'id');
    end loop;
  end loop;
  -- 0000 = 0 (yozuvlar birgalikda)
  if (select coalesce(sum(l.debit - l.credit), 0) from public.gl_lines l
       where l.account = '0000' and l."entryId" in (select jsonb_array_elements_text(v_entries))) <> 0 then
    raise exception '0000 qoldig''i 0 emas — boshlang''ich qoldiq balanslanmagan' using errcode = '23514', hint = 'fin:gl_unbalanced';
  end if;
  v_prev := current_setting('iqror.gl_open_rpc', true);
  perform set_config('iqror.gl_open_rpc', '1', true);
  update public.gl_openings set status = 'approved', entries = v_entries, "approvedAt" = app.fin_now(), "approvedBy" = v_uid,
         "approvedByName" = case when v_uid is null then '' else app.fin_exp_who(v_uid) end, rev = rev + 1
   where id = o.id;
  perform set_config('iqror.gl_open_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'id', o.id, 'entries', v_entries, 'debit', v_chk -> 'debit', 'credit', v_chk -> 'credit');
end $$;
revoke all on function public.fin_gl_opening_approve(jsonb) from public, anon;
grant execute on function public.fin_gl_opening_approve(jsonb) to authenticated;

-- Bekor qilish (FAQAT Direktor): tasdiqlangan — yozuvlari storno / teskari yozuv; tuzilayotgani — shunchaki bekor. p = { id, reason }.
create or replace function public.fin_gl_opening_void(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); o public.gl_openings%rowtype; v_reason text := btrim(coalesce(p ->> 'reason', '')); v_e text; v_rev jsonb := '[]'::jsonb;
  v_prev text;
begin
  if not app.is_admin() then
    raise exception 'Boshlang''ich qoldiqni faqat Direktor bekor qiladi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then
    raise exception 'Bekor qilish sababini yozing (5–300 belgi)' using errcode = '22023', hint = 'fin:gl_reason';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_opening'));
  select * into o from public.gl_openings x where x.id = p ->> 'id' for update;
  if not found then
    raise exception 'Boshlang''ich qoldiq topilmadi' using errcode = 'P0002', hint = 'fin:gl_not_found';
  end if;
  if o.status = 'void' then
    raise exception 'Allaqachon bekor qilingan' using errcode = '22023', hint = 'fin:gl_opening_void';
  end if;
  -- Audit 2026-12-17 (R6-2): tasdiqlangan boshlang'ich qoldiq faqat o'z sanasida (glStart) storno qilinadi — kun qulfi to'xtatmaydi
  --   (fin_gl_reverse). Boshlanish oyi bosh kitobda qulflangan bo'lsa storno ham, yangi boshlang'ich qoldiq ham yozilmaydi; avval bugungi
  --   teskari yozuv bo'lardi — u keyingi oyni «davr boshi» qilib (hisobotlar uni boshlang'ich qoldiq deb oladi), yanvar oxiri bilan fevral
  --   boshi farq qilardi va yangi boshlang'ich qoldiqni tasdiqlab bo'lmasdi. Shuning uchun — rad, avval Direktor oyni qayta ochadi.
  if o.status = 'approved' and exists (select 1 from public.gl_periods g where g.id = to_char(o."glStart", 'YYYY-MM') and g.status = 'locked') then
    raise exception 'Bosh kitobning % oyi qulflangan — boshlang''ich qoldiq bekor qilinmaydi. Avval Direktor oyni qayta ochadi', to_char(o."glStart", 'YYYY-MM')
      using errcode = '42501', hint = 'fin:gl_period_locked';
  end if;
  for v_e in select jsonb_array_elements_text(o.entries) loop
    v_rev := v_rev || to_jsonb(app.fin_gl_reverse(v_e, null, 'Boshlang''ich qoldiq bekor qilindi: ' || v_reason, v_uid) ->> 'id');
  end loop;
  v_prev := current_setting('iqror.gl_open_rpc', true);
  perform set_config('iqror.gl_open_rpc', '1', true);
  update public.gl_openings set status = 'void', "voidedAt" = app.fin_now(), "voidedBy" = v_uid,
         "voidedByName" = case when v_uid is null then '' else app.fin_exp_who(v_uid) end, "voidReason" = left(v_reason, 300), rev = rev + 1
   where id = o.id;
  perform set_config('iqror.gl_open_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'id', o.id, 'reversals', v_rev);
end $$;
revoke all on function public.fin_gl_opening_void(jsonb) from public, anon;
grant execute on function public.fin_gl_opening_void(jsonb) to authenticated;

notify pgrst, 'reload schema';
