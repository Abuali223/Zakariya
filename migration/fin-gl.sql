\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-gl.sql — MOLIYA ISH REJASI, 4-BOSQICH (F4.1): BOSH KITOB ASOSI — YOZUVLAR, QATORLAR, DAVRLAR; BALANS VA DAVR HIMOYASI.
--   Reja: «fin-gl.sql: yozuvlar, qatorlar, davrlar; balans va davr himoyasi»; qabul mezoni: «Balanssiz / qulflangan yozuv rad».
--   §4.6 kelishuvlari: yozuv = sarlavha + ≥ 2 qator, Σ Dt = Σ Kt; manba kaliti (manba turi, manba ID, hodisa turi, versiya);
--   5010 / 5110 / 5530 / 5710 / 9xxx / 2010 qatorlarida statiya; qulflangan kun yoki oyga yozuv yo'q; tuzatish — ochiq davrda storno,
--   qulflangan davrga bugungi sana bilan teskari yozuv [BUX, FD-20]. FD-37: bosh kitob 2027-01-01 dan (fin_org.extra.glStart).
--   4.1-qoida (3): o'tkazilgan yozuv tahrirlanmaydi va o'chirilmaydi — faqat storno / teskari yozuv. Provodka triggerlari yo'q.
--   Jadvallar:
--     public.gl_periods — oylar ('YYYY-MM'): ochiq / qulflangan, kim / qachon, izoh. Qator birinchi yozuvda yoki qulflashda paydo bo'ladi.
--     public.gl_entries — yozuv sarlavhasi: yil bo'yicha tartib raqami (bo'shliqsiz, yil qulfi ostida), kun, oy, tur (auto — sverka /
--       hujjat, manual — buxgalter jurnali, opening — boshlang'ich qoldiq, close — oy / yil yopish, storno — ochiq davrda qizil storno
--       (o'sha hisobvaraqlar, manfiy summa), reverse — qulflangan davr yozuvini bugungi sana bilan teskari yozuv), manba kaliti, asos,
--       summa (Σ Dt balans qatorlari), storno qilingan yozuv, kim / qachon.
--     public.gl_lines — qatorlar: hisobvaraq, debet YOKI kredit (bittasi), statiya, tahlil (S o'quvchi, E xodim, C kontragent, K kassa,
--       B bank, CH kanal …), izoh.
--   Himoya (bazada, funksiyani chetlab ham):
--     • uchala jadval — faqat bosh kitob funksiyalari orqali (iqror.gl_rpc); yozuv va qatorlar o'zgarmaydi va o'chirilmaydi; qator faqat
--       shu tranzaksiyada ochilgan yozuvga qo'shiladi;
--     • balans — kechiktirilgan cheklov triggeri: tranzaksiya oxirida har yangi yozuv Σ Dt = Σ Kt (balansdan tashqari 001 / 006 / 007 / 014
--       qatorlari hisobga olinmaydi), kamida 2 balans qatori (yoki faqat balansdan tashqari qatorlar), summa sarlavhaga mos;
--     • manfiy summa faqat storno qatorida.
--   Tekshiruv (app.fin_gl_insert): hisobvaraq bor va faol (storno / teskari — nofaol ham), 0000 faqat boshlang'ich qoldiqda (va uning
--     stornosida), statiya majburiy hisobvaraqlarda, kun ≥ glStart va ≤ bugun, kun yopilmagan (F1.16 "lockedThrough") va oy qulflanmagan —
--     HAMMA uchun, server / sverka ham (qulflangan davrga tuzatish — joriy davrda). Takror manba kaliti — yangi yozuv emas, mavjudi qaytadi.
--   RPC (o'qish — Direktor, Moliya menejeri, buxgalter): fin_gl_period_state(yil), fin_gl_entry_get(id) (ismlar faqat Direktorga — FD-28).
--        Jadvallarning o'zi: gl_periods — shu uch rol, gl_entries / gl_lines — faqat Direktor (audit 2026-12-15).
--        Qulf (faqat Direktor): fin_gl_period_lock(oy, qulf, izoh) — oy tugagan bo'lsa, ketma-ket (oldingi oy qulflangan); qayta ochish —
--        sabab bilan va keyingi oy ochiq bo'lsa. To'liq oy yopish (MC-1…MC-13) — F4.5.
--   Ichki: app.fin_gl_post(p, uid), app.fin_gl_reverse(yozuv, kun, sabab, uid) — F4.2 (hujjat RPC lari), F4.3 (sverka-provodkachi),
--        F4.8 (qo'lda jurnal) chaqiradi. Ekranlar — F4.6.
--   QULF TARTIBI (kassa.sql ga qo'shimcha): yozuvchi — fin_org 'main' FOR SHARE → gl_periods qatori FOR SHARE → iqror_gl:<yil> (oxirgi,
--     L5 doc_counters dan keyin ham bo'lishi mumkin). Qulflovchi — iqror_gl_period (hamma qulflash bir navbatda) → gl_periods FOR UPDATE.
--     Qulflovchi boshqa qulf olmaydi — halqa yo'q; yozuv qulf tugashini kutadi va yangi holat bilan tekshiriladi.
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2) (kassa moduli bilan birga).
-- =====================================================================

-- ---------- Jadvallar ----------
create table if not exists public.gl_periods (
  id              text primary key check (id ~ '^20[0-9]{2}-(0[1-9]|1[0-2])$'),
  status          text not null default 'open' check (status in ('open', 'locked')),
  "lockedAt"      timestamptz,
  "lockedBy"      text,
  "lockedByName"  text not null default '',
  note            text not null default '' check (length(note) <= 300),
  "updatedAt"     timestamptz not null default now(),
  constraint gl_periods_lock_chk check ((status = 'locked') = ("lockedAt" is not null))
);

create table if not exists public.gl_entries (
  id              text primary key,
  year            int not null check (year between 2025 and 2100),
  no              int not null check (no > 0),
  day             date not null,
  period          text not null references public.gl_periods (id),
  kind            text not null check (kind in ('auto', 'manual', 'opening', 'close', 'storno', 'reverse')),
  "sourceType"    text check ("sourceType" ~ '^[a-z][a-z0-9_]{1,40}$'),
  "sourceId"      text check (length("sourceId") between 1 and 120),
  "sourceKind"    text not null default '' check ("sourceKind" ~ '^[a-z0-9_]{0,40}$'),
  "sourceVer"     int not null default 1 check ("sourceVer" between 1 and 100000),
  basis           text not null check (length(btrim(basis)) between 3 and 500),
  amount          numeric not null check (abs(amount) < 1e13),
  "reversalOf"    text references public.gl_entries (id),
  "createdAt"     timestamptz not null default now(),
  "createdBy"     text,
  "createdByName" text not null default '',
  constraint gl_entries_no_uq unique (year, no),
  constraint gl_entries_year_chk check (year = extract(year from day)::int),
  constraint gl_entries_period_chk check (period = to_char(day, 'YYYY-MM')),
  constraint gl_entries_src_chk check (("sourceType" is null) = ("sourceId" is null)),
  constraint gl_entries_rev_chk check ((kind in ('storno', 'reverse')) = ("reversalOf" is not null)),
  constraint gl_entries_rev_uq unique ("reversalOf")
);
create unique index if not exists gl_entries_src_uq on public.gl_entries ("sourceType", "sourceId", "sourceKind", "sourceVer")
  where "sourceType" is not null;
create index if not exists gl_entries_day_idx on public.gl_entries (day);
create index if not exists gl_entries_period_idx on public.gl_entries (period);

create table if not exists public.gl_lines (
  id              text primary key,
  "entryId"       text not null references public.gl_entries (id),
  "lineNo"        int not null check ("lineNo" between 1 and 500),
  account         text not null references public.gl_accounts (code),
  debit           numeric not null default 0 check (abs(debit) < 1e13 and debit = round(debit, 2)),
  credit          numeric not null default 0 check (abs(credit) < 1e13 and credit = round(credit, 2)),
  "articleId"     text references public.fin_articles (id),
  analytics       jsonb not null default '{}'::jsonb check (jsonb_typeof(analytics) = 'object'),
  note            text not null default '' check (length(note) <= 300),
  constraint gl_lines_side_chk check ((debit <> 0) <> (credit <> 0)),
  constraint gl_lines_no_uq unique ("entryId", "lineNo")
);
create index if not exists gl_lines_account_idx on public.gl_lines (account);

-- ---------- RLS: faqat o'qish; yozish — faqat bosh kitob funksiyalari ----------
--   gl_periods — Direktor, Moliya menejeri, buxgalter. gl_entries / gl_lines — jadvalning o'zi faqat Direktorga (audit 2026-12-15, GL-4):
--   asosda o'quvchi / to'lovchi ismi, qator izohi va «O» tahlilida shaxs ismi bo'lishi mumkin (FD-28 — ismlar faqat Direktorga). Moliya
--   menejeri va buxgalter bosh kitobni ismsiz RPC lar orqali ko'radi (hisobotlar, fin_gl_entry_get — hammasi SECURITY DEFINER, RLS ularga
--   ta'sir qilmaydi); sahifa (assets/js/fin-gl.js) jadvallarni to'g'ridan-to'g'ri o'qimaydi.
do $$ declare t text; begin
  foreach t in array array['gl_periods', 'gl_entries', 'gl_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    execute format('grant select on table public.%I to authenticated', t);
    execute format('grant all on table public.%I to service_role', t);
    execute format('drop policy if exists %I on public.%I', t || '_sel', t);
    execute format('create policy %I on public.%I for select using (%s)', t || '_sel', t,
                   case when t = 'gl_periods' then 'app.is_admin() or app.fin_list2()' else 'app.is_admin()' end);
  end loop;
end $$;

select app.chlog_attach('gl_periods', 'status,note');

-- ---------- Bazadagi himoya ----------
-- Yozuv va qatorlar: faqat qo'shiladi, faqat bosh kitob funksiyasi ichida; qator — shu tranzaksiyada ochilgan yozuvga (iqror.gl_entry);
--   manfiy summa — faqat storno yozuvida, musbat — boshqalarida.
create or replace function app.fin_gl_append_only() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_kind text;
begin
  if tg_op <> 'INSERT' then
    raise exception 'Bosh kitob yozuvlari o''zgartirilmaydi va o''chirilmaydi — faqat storno' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  if coalesce(current_setting('iqror.gl_rpc', true), '') <> '1' then
    raise exception 'Bosh kitob faqat uning funksiyalari orqali yoziladi' using errcode = '42501', hint = 'fin:gl_rpc_only';
  end if;
  if tg_table_name = 'gl_lines' then
    if new."entryId" is distinct from nullif(current_setting('iqror.gl_entry', true), '') then
      raise exception 'Qator faqat shu paytda ochilgan yozuvga qo''shiladi' using errcode = '42501', hint = 'fin:gl_rpc_only';
    end if;
    select e.kind into v_kind from public.gl_entries e where e.id = new."entryId";
    if (v_kind = 'storno') <> (new.debit + new.credit < 0) then
      raise exception 'Manfiy summa faqat storno qatorida' using errcode = '22023', hint = 'fin:gl_sign';
    end if;
  end if;
  return new;
end $$;
revoke all on function app.fin_gl_append_only() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['gl_entries', 'gl_lines'] loop
    execute format('drop trigger if exists trg_fin_gl_append_only on public.%I', t);
    execute format('create trigger trg_fin_gl_append_only before insert or update or delete on public.%I for each row execute function app.fin_gl_append_only()', t);
  end loop;
end $$;

-- Davrlar: o'chirilmaydi; qo'shish / o'zgartirish — faqat bosh kitob funksiyalari ichida.
create or replace function app.fin_gl_period_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Bosh kitob davri o''chirilmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  if coalesce(current_setting('iqror.gl_rpc', true), '') <> '1' then
    raise exception 'Bosh kitob davri faqat uning funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:gl_rpc_only';
  end if;
  if tg_op = 'UPDATE' and new.id <> old.id then
    raise exception 'Davr kodi o''zgarmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  return new;
end $$;
revoke all on function app.fin_gl_period_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_gl_period_guard on public.gl_periods;
create trigger trg_fin_gl_period_guard before insert or update or delete on public.gl_periods
  for each row execute function app.fin_gl_period_guard();

-- Yozuv balansi (bitta yozuv uchun). Balansdan tashqari (BT) qatorlar balansga kirmaydi.
create or replace function app.fin_gl_check(p_entry text) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_amt numeric; v_on int; v_bt int; v_dt numeric; v_kt numeric; v_btsum numeric;
begin
  select e.amount into v_amt from public.gl_entries e where e.id = p_entry;
  if not found then return; end if;
  select count(*) filter (where a.kind <> 'BT'), count(*) filter (where a.kind = 'BT'),
         coalesce(sum(l.debit) filter (where a.kind <> 'BT'), 0), coalesce(sum(l.credit) filter (where a.kind <> 'BT'), 0),
         coalesce(sum(l.debit + l.credit) filter (where a.kind = 'BT'), 0)
    into v_on, v_bt, v_dt, v_kt, v_btsum
    from public.gl_lines l join public.gl_accounts a on a.code = l.account
   where l."entryId" = p_entry;
  if v_on = 1 or (v_on = 0 and v_bt = 0) then
    raise exception 'Yozuvda kamida ikki qator bo''lishi kerak (debet va kredit)' using errcode = '23514', hint = 'fin:gl_lines';
  end if;
  if v_dt <> v_kt then
    raise exception 'Yozuv balanslanmagan: debet % ≠ kredit %', trim_scale(v_dt), trim_scale(v_kt) using errcode = '23514', hint = 'fin:gl_unbalanced';
  end if;
  if v_amt <> (case when v_on > 0 then v_dt else v_btsum end) then
    raise exception 'Yozuv summasi qatorlarga mos emas' using errcode = '23514', hint = 'fin:gl_unbalanced';
  end if;
end $$;
revoke all on function app.fin_gl_check(text) from public, anon, authenticated;

create or replace function app.fin_gl_balance_trg() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  perform app.fin_gl_check(new.id);
  return null;
end $$;
revoke all on function app.fin_gl_balance_trg() from public, anon, authenticated;
drop trigger if exists trg_fin_gl_balance on public.gl_entries;
create constraint trigger trg_fin_gl_balance after insert on public.gl_entries
  deferrable initially deferred for each row execute function app.fin_gl_balance_trg();

-- ---------- Ichki yordamchilar ----------
-- Bosh kitob boshlanish sanasi (FD-37): fin_org.extra.glStart, standart 2027-01-01.
create or replace function app.fin_gl_start() returns date
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(app.fin_text_day((select o.extra ->> 'glStart' from public.fin_org o where o.id = 'main')), date '2027-01-01')
$$;
revoke all on function app.fin_gl_start() from public, anon, authenticated;

-- Statiya majburiy hisobvaraqlar (§4.6): 5010, 5110, 5530, 5710, 2010, 9xxx.
create or replace function app.fin_gl_needs_article(p_acc text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select p_acc in ('5010', '5110', '5530', '5710', '2010') or p_acc ~ '^9[0-9]{3}$'
$$;
revoke all on function app.fin_gl_needs_article(text) from public, anon, authenticated;

-- Yozuvni tekshirib yozish. p_lines: [{account, debit, credit, articleId, analytics, note}]. p_rev — storno qilinayotgan yozuv (storno /
--   reverse turida). Natija: {ok, id, year, no, day, period, duplicate}.
create or replace function app.fin_gl_insert(p_kind text, p_day date, p_basis text, p_lines jsonb, p_src jsonb, p_rev text, p_uid text)
returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_kind text := lower(btrim(coalesce(p_kind, '')));
  v_basis text := btrim(coalesce(p_basis, ''));
  v_start date := app.fin_gl_start();
  v_lock date; v_period text; v_pstat text; v_year int; v_no int; v_id text; v_dup text;
  v_stype text; v_sid text; v_skind text; v_sver int;
  v_l jsonb; v_i int := 0; v_acc public.gl_accounts%rowtype; v_art public.fin_articles%rowtype;
  v_dt numeric; v_kt numeric; v_on int := 0; v_bt int := 0; v_sdt numeric := 0; v_skt numeric := 0; v_btsum numeric := 0;
  v_rev_open boolean := v_kind in ('storno', 'reverse');
  v_allow_x boolean; v_prev_rpc text; v_prev_entry text;
  v_close boolean;      -- F4.5: yopish yozuvi yoki uning stornosi
  v_open boolean;       -- F4.4: boshlang'ich qoldiq yoki uning o'z sanasidagi stornosi (audit 2026-12-17, R6-2)
  v_keep_old boolean;   -- F4.2: storno / hujjatdan avtomatik yozuv — hujjatdagi (keyin o'chirilgan) hisobvaraq va statiya qabul qilinadi
begin
  if v_kind not in ('auto', 'manual', 'opening', 'close', 'storno', 'reverse') then
    raise exception 'Yozuv turi noto''g''ri' using errcode = '22023', hint = 'fin:gl_kind';
  end if;
  if length(v_basis) < 3 or length(v_basis) > 500 then
    raise exception 'Yozuv asosini yozing (3–500 belgi)' using errcode = '22023', hint = 'fin:gl_basis';
  end if;
  if p_day is null then
    raise exception 'Yozuv sanasi yo''q' using errcode = '22023', hint = 'fin:gl_day';
  end if;
  if p_day < v_start then
    raise exception 'Bosh kitob % dan boshlanadi', to_char(v_start, 'DD.MM.YYYY') using errcode = '22023', hint = 'fin:gl_before_start';
  end if;
  if p_day > app.fin_today() then
    raise exception 'Kelajakdagi sanaga yozuv yo''q' using errcode = '22023', hint = 'fin:gl_future';
  end if;
  if v_kind = 'opening' and p_day <> v_start then
    raise exception 'Boshlang''ich qoldiq faqat % sanasi bilan', to_char(v_start, 'DD.MM.YYYY') using errcode = '22023', hint = 'fin:gl_opening_day';
  end if;
  if v_rev_open <> (p_rev is not null) then
    raise exception 'Storno faqat mavjud yozuvga' using errcode = '22023', hint = 'fin:gl_kind';
  end if;
  v_allow_x := v_kind = 'opening' or (v_rev_open and exists (select 1 from public.gl_entries e where e.id = p_rev and e.kind = 'opening'));

  -- manba kaliti
  if p_src is not null and jsonb_typeof(p_src) = 'object' and coalesce(p_src ->> 'type', '') <> '' then
    v_stype := p_src ->> 'type'; v_sid := btrim(coalesce(p_src ->> 'id', '')); v_skind := coalesce(p_src ->> 'kind', '');
    begin v_sver := coalesce((p_src ->> 'ver')::int, 1); exception when others then v_sver := null; end;
    if v_stype !~ '^[a-z][a-z0-9_]{1,40}$' or length(v_sid) not between 1 and 120 or v_skind !~ '^[a-z0-9_]{0,40}$'
       or v_sver is null or v_sver not between 1 and 100000 then
      raise exception 'Manba kaliti noto''g''ri' using errcode = '22023', hint = 'fin:gl_source';
    end if;
  end if;

  v_keep_old := v_rev_open or (v_kind = 'auto' and v_stype is not null);
  -- F4.5: oy yopish yozuvi (va uning stornosi) — kun qulfi (F1.16) uni to'xtatmaydi: yopish oy oxiri sanasi bilan, pul jadvallari
  --   qulflangandan keyin yoziladi; oy qulfi (gl_periods) esa baribir to'xtatadi.
  v_close := v_kind = 'close' or (v_kind = 'storno' and exists (select 1 from public.gl_entries e where e.id = p_rev and e.kind = 'close'));
  -- Audit 2026-12-17 (R6-2): boshlang'ich qoldiq (glStart sanasi bilan) va uning o'sha sanadagi stornosi — kun qulfi (F1.16) ularni
  --   to'xtatmaydi: yanvar kunlari yopilgach (yanvar yopishi uchun shart) boshlang'ich qoldiqni na tasdiqlab, na tuzatib bo'lardi —
  --   yagona yo'l (kun qulfini orqaga surish) yanvarni ikki marta sanardi. Oy qulfi (gl_periods) esa baribir to'xtatadi.
  v_open := v_kind = 'opening' or (v_kind = 'storno' and exists (select 1 from public.gl_entries e where e.id = p_rev and e.kind = 'opening'));

  -- qatorlar
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 or jsonb_array_length(p_lines) > 500 then
    raise exception 'Yozuv qatorlari yo''q' using errcode = '22023', hint = 'fin:gl_lines';
  end if;
  if to_regclass('pg_temp.fin_gl_in') is null then   -- F4.2: «already exists» xabarisiz (bir tranzaksiyada ko'p yozuv)
    create temp table fin_gl_in (n int, account text, debit numeric, credit numeric, article text, analytics jsonb, note text) on commit drop;
  end if;
  truncate pg_temp.fin_gl_in;
  for v_l in select x from jsonb_array_elements(p_lines) x loop
    v_i := v_i + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception '%-qator noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    select * into v_acc from public.gl_accounts a where a.code = v_l ->> 'account';
    if not found then
      raise exception '%-qator: hisobvaraq «%» rejada yo''q', v_i, coalesce(v_l ->> 'account', '') using errcode = '22023', hint = 'fin:gl_account';
    end if;
    if not v_acc.active and not v_keep_old then
      raise exception '%-qator: hisobvaraq % faol emas', v_i, v_acc.code using errcode = '22023', hint = 'fin:gl_account';
    end if;
    if v_acc.kind = 'X' and not v_allow_x then
      raise exception '%-qator: % — texnik hisobvaraq, faqat boshlang''ich qoldiqda', v_i, v_acc.code using errcode = '22023', hint = 'fin:gl_0000';
    end if;
    begin
      v_dt := coalesce(nullif(v_l ->> 'debit', '')::numeric, 0);
      v_kt := coalesce(nullif(v_l ->> 'credit', '')::numeric, 0);
    exception when others then
      raise exception '%-qator: summa noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_amount';
    end;
    if (v_dt <> 0) = (v_kt <> 0) or v_dt <> round(v_dt, 2) or v_kt <> round(v_kt, 2) or abs(v_dt) >= 1e12 or abs(v_kt) >= 1e12 then
      raise exception '%-qator: debet yoki kreditdan bittasi (0 dan farqli, 2 xonali)', v_i using errcode = '22023', hint = 'fin:gl_amount';
    end if;
    if (v_kind = 'storno') <> (v_dt + v_kt < 0) then
      raise exception '%-qator: manfiy summa faqat stornoda', v_i using errcode = '22023', hint = 'fin:gl_sign';
    end if;
    if nullif(v_l ->> 'articleId', '') is not null then
      select * into v_art from public.fin_articles f where f.id = v_l ->> 'articleId';
      if not found or (not v_art.active and not v_keep_old) then
        raise exception '%-qator: statiya «%» yo''q yoki faol emas', v_i, v_l ->> 'articleId' using errcode = '22023', hint = 'fin:gl_article';
      end if;
    elsif app.fin_gl_needs_article(v_acc.code) and not v_close then
      raise exception '%-qator: % hisobvarag''ida statiya majburiy', v_i, v_acc.code using errcode = '22023', hint = 'fin:gl_article';
    end if;
    if v_l ? 'analytics' and jsonb_typeof(v_l -> 'analytics') not in ('object', 'null') then
      raise exception '%-qator: tahlil noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    if exists (select 1 from jsonb_each(coalesce(nullif(v_l -> 'analytics', 'null'::jsonb), '{}')) e
                where e.key !~ '^[A-Z]{1,4}$' or jsonb_typeof(e.value) <> 'string' or length(e.value #>> '{}') not between 1 and 120) then
      raise exception '%-qator: tahlil kalitlari (S, E, C, K, B, CH …) va qiymatlari matn bo''lishi kerak', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    if length(coalesce(v_l ->> 'note', '')) > 300 then
      raise exception '%-qator: izoh juda uzun', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    if v_acc.kind = 'BT' then
      v_bt := v_bt + 1; v_btsum := v_btsum + v_dt + v_kt;
    else
      v_on := v_on + 1; v_sdt := v_sdt + v_dt; v_skt := v_skt + v_kt;
    end if;
    insert into pg_temp.fin_gl_in values (v_i, v_acc.code, v_dt, v_kt, nullif(v_l ->> 'articleId', ''),
      coalesce(nullif(v_l -> 'analytics', 'null'::jsonb), '{}'::jsonb), coalesce(v_l ->> 'note', ''));
  end loop;
  if v_on = 1 or (v_on = 0 and v_bt = 0) then
    raise exception 'Yozuvda kamida ikki qator bo''lishi kerak (debet va kredit)' using errcode = '23514', hint = 'fin:gl_lines';
  end if;
  if v_sdt <> v_skt then
    raise exception 'Yozuv balanslanmagan: debet % ≠ kredit %', trim_scale(v_sdt), trim_scale(v_skt) using errcode = '23514', hint = 'fin:gl_unbalanced';
  end if;

  -- kun qulfi (F1.16) — hamma uchun, server ham (oy yopish va boshlang'ich qoldiq yozuvlaridan tashqari — yuqorida)
  select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main' for share;
  if v_lock is not null and p_day <= v_lock and not v_close and not v_open then
    raise exception 'Sana % — yopilgan davr (% gacha yopilgan). Tuzatish — joriy davrda', to_char(p_day, 'DD.MM.YYYY'), to_char(v_lock, 'DD.MM.YYYY')
      using errcode = '42501', hint = 'fin:gl_locked';
  end if;

  v_prev_rpc := current_setting('iqror.gl_rpc', true);
  v_prev_entry := current_setting('iqror.gl_entry', true);
  perform set_config('iqror.gl_rpc', '1', true);
  -- oy qulfi
  v_period := to_char(p_day, 'YYYY-MM');
  insert into public.gl_periods (id) values (v_period) on conflict (id) do nothing;
  select p.status into v_pstat from public.gl_periods p where p.id = v_period for share;
  if v_pstat = 'locked' then
    perform set_config('iqror.gl_rpc', coalesce(v_prev_rpc, ''), true);
    raise exception 'Oy % qulflangan — yozuv yo''q. Tuzatish — joriy davrda', v_period using errcode = '42501', hint = 'fin:gl_period_locked';
  end if;

  -- yil raqami (bo'shliqsiz) va takror manba
  v_year := extract(year from p_day)::int;
  perform pg_advisory_xact_lock(hashtext('iqror_gl:' || v_year));
  if v_stype is not null then
    select e.id into v_dup from public.gl_entries e
     where e."sourceType" = v_stype and e."sourceId" = v_sid and e."sourceKind" = v_skind and e."sourceVer" = v_sver;
    if v_dup is not null then
      perform set_config('iqror.gl_rpc', coalesce(v_prev_rpc, ''), true);
      return (select jsonb_build_object('ok', true, 'duplicate', true, 'id', e.id, 'year', e.year, 'no', e.no, 'day', e.day, 'period', e.period)
                from public.gl_entries e where e.id = v_dup);
    end if;
  end if;
  select coalesce(max(e.no), 0) + 1 into v_no from public.gl_entries e where e.year = v_year;
  v_id := 'gl_' || replace(gen_random_uuid()::text, '-', '');

  insert into public.gl_entries (id, year, no, day, period, kind, "sourceType", "sourceId", "sourceKind", "sourceVer", basis, amount,
                                 "reversalOf", "createdBy", "createdByName")
  values (v_id, v_year, v_no, p_day, v_period, v_kind, v_stype, case when v_stype is not null then v_sid end, coalesce(v_skind, ''),
          coalesce(v_sver, 1), v_basis, case when v_on > 0 then v_sdt else v_btsum end, p_rev, p_uid,
          case when p_uid is null then '' else app.fin_exp_who(p_uid) end);
  perform set_config('iqror.gl_entry', v_id, true);
  insert into public.gl_lines (id, "entryId", "lineNo", account, debit, credit, "articleId", analytics, note)
  select 'gll_' || replace(gen_random_uuid()::text, '-', ''), v_id, i.n, i.account, i.debit, i.credit, i.article, i.analytics, i.note
    from pg_temp.fin_gl_in i order by i.n;
  perform app.fin_gl_check(v_id);
  perform set_config('iqror.gl_entry', coalesce(v_prev_entry, ''), true);
  perform set_config('iqror.gl_rpc', coalesce(v_prev_rpc, ''), true);
  return jsonb_build_object('ok', true, 'duplicate', false, 'id', v_id, 'year', v_year, 'no', v_no, 'day', p_day, 'period', v_period);
end $$;
revoke all on function app.fin_gl_insert(text, date, text, jsonb, jsonb, text, text) from public, anon, authenticated;

-- Yangi yozuv. p: {day (bo'sh — bugun), kind: auto | manual | opening | close, basis, source: {type, id, kind, ver}, lines: [...]}.
create or replace function app.fin_gl_post(p jsonb, p_uid text default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_kind text := lower(btrim(coalesce(p ->> 'kind', 'auto'))); v_day date;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Yozuv ma''lumoti yo''q' using errcode = '22023', hint = 'fin:gl_lines';
  end if;
  if v_kind not in ('auto', 'manual', 'opening', 'close') then
    raise exception 'Yozuv turi noto''g''ri (storno — alohida funksiya)' using errcode = '22023', hint = 'fin:gl_kind';
  end if;
  if nullif(p ->> 'day', '') is null then v_day := app.fin_today();
  else
    v_day := app.fin_text_day(p ->> 'day');
    if v_day is null then raise exception 'Yozuv sanasi noto''g''ri' using errcode = '22023', hint = 'fin:gl_day'; end if;
  end if;
  return app.fin_gl_insert(v_kind, v_day, p ->> 'basis', p -> 'lines', p -> 'source', null, p_uid);
end $$;
revoke all on function app.fin_gl_post(jsonb, text) from public, anon, authenticated;

-- Storno. Asl yozuv oyi ochiq va kuni yopilmagan bo'lsa — o'sha kunga qizil storno (o'sha hisobvaraqlar, manfiy summa); aks holda —
--   bugungi sana bilan teskari yozuv (debet ↔ kredit). p_day berilsa: asl oyida — storno, keyingi oyda — teskari yozuv. Storno qilingan
--   yozuv yana storno qilinmaydi, storno / teskari yozuvning o'zi ham storno qilinmaydi (xato tuzatish — yangi yozuv).
--   p_src — ixtiyoriy manba kaliti (sverka-provodkachi versiyasi uchun). Natija: fin_gl_insert natijasi + kind.
create or replace function app.fin_gl_reverse(p_entry text, p_day date, p_reason text, p_uid text default null, p_src jsonb default null)
returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_e public.gl_entries%rowtype; v_reason text := btrim(coalesce(p_reason, '')); v_day date; v_kind text;
  v_lock date; v_pstat text; v_lines jsonb; v_res jsonb;
begin
  if length(v_reason) < 5 or length(v_reason) > 300 then
    raise exception 'Storno sababini yozing (5–300 belgi)' using errcode = '22023', hint = 'fin:gl_reason';
  end if;
  select * into v_e from public.gl_entries e where e.id = p_entry;
  if not found then
    raise exception 'Yozuv topilmadi' using errcode = 'P0002', hint = 'fin:gl_not_found';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_rev:' || v_e.id));
  if v_e.kind in ('storno', 'reverse') then
    raise exception 'Storno yozuvining o''zi storno qilinmaydi — xatoni yangi yozuv bilan tuzating' using errcode = '22023', hint = 'fin:gl_rev_of_rev';
  end if;
  if exists (select 1 from public.gl_entries e where e."reversalOf" = v_e.id) then
    raise exception 'Yozuv allaqachon storno qilingan' using errcode = '22023', hint = 'fin:gl_reversed';
  end if;
  if p_day is null then
    select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main';
    select p.status into v_pstat from public.gl_periods p where p.id = v_e.period;
    -- Audit 2026-12-17 (R6-2): boshlang'ich qoldiq yozuvi kun qulfidan qat'i nazar o'z sanasida (glStart) storno qilinadi, oy ochiq
    --   bo'lsa — bugungi teskari yozuv keyingi oyni «davr boshi» qilib, yanvar yopilish qoldig'i bilan fevral boshi farq qilardi
    --   (fin_gl_insert ham buni kun qulfidan ozod qiladi).
    if coalesce(v_pstat, 'open') = 'open' and (v_lock is null or v_e.day > v_lock or v_e.kind = 'opening') then
      v_day := v_e.day; v_kind := 'storno';
    else
      v_day := app.fin_today(); v_kind := 'reverse';
    end if;
  else
    if p_day < v_e.day then
      raise exception 'Storno sanasi asl yozuvdan oldin bo''lmaydi' using errcode = '22023', hint = 'fin:gl_day';
    end if;
    v_day := p_day;
    v_kind := case when to_char(p_day, 'YYYY-MM') = v_e.period then 'storno' else 'reverse' end;
  end if;
  select jsonb_agg(jsonb_build_object(
           'account', l.account,
           'debit',  case when v_kind = 'storno' then -l.debit  else l.credit end,
           'credit', case when v_kind = 'storno' then -l.credit else l.debit end,
           'articleId', l."articleId", 'analytics', l.analytics, 'note', l.note) order by l."lineNo")
    into v_lines from public.gl_lines l where l."entryId" = v_e.id;
  v_res := app.fin_gl_insert(v_kind, v_day, left((case when v_kind = 'storno' then 'Storno' else 'Teskari yozuv' end) || ' №' || v_e.no || '/' || v_e.year
                                                  || ' (' || to_char(v_e.day, 'DD.MM.YYYY') || '): ' || v_reason, 500),
                             v_lines, p_src, v_e.id, p_uid);
  return v_res || jsonb_build_object('kind', v_kind);
end $$;
revoke all on function app.fin_gl_reverse(text, date, text, text, jsonb) from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function app.fin_gl_reader() returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(app.is_admin() or app.fin_list2(), false)
$$;
revoke all on function app.fin_gl_reader() from public, anon, authenticated;

-- Yil oylari: holat, yozuvlar soni va aylanma (Σ Dt balans qatorlari).
create or replace function public.fin_gl_period_state(p_year int default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_year int := coalesce(p_year, extract(year from app.fin_today())::int); v_start date := app.fin_gl_start();
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: bosh kitobni Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if v_year not between 2025 and 2100 then
    raise exception 'Yil noto''g''ri' using errcode = '22023', hint = 'fin:gl_period';
  end if;
  return jsonb_build_object(
    'year', v_year, 'glStart', v_start, 'today', app.fin_today(),
    'lockedThrough', (select o."lockedThrough" from public.fin_org o where o.id = 'main'),
    'periods', (
      select jsonb_agg(jsonb_build_object(
               'id', m.id, 'beforeStart', m.d < date_trunc('month', v_start)::date,
               'ended', (m.d + interval '1 month')::date <= app.fin_today(),
               'status', coalesce(p.status, 'open'), 'lockedAt', p."lockedAt", 'lockedByName', coalesce(p."lockedByName", ''),
               'note', coalesce(p.note, ''),
               'entries', coalesce(s.n, 0), 'turnover', coalesce(s.t, 0)) order by m.id)
        from (select to_char(d, 'YYYY-MM') as id, d::date as d
                from generate_series(make_date(v_year, 1, 1), make_date(v_year, 12, 1), interval '1 month') d) m
        left join public.gl_periods p on p.id = m.id
        left join lateral (select count(*) as n, coalesce(sum(e.amount), 0) as t
                             from public.gl_entries e where e.period = m.id) s on true));
end $$;
revoke all on function public.fin_gl_period_state(int) from public, anon;
grant execute on function public.fin_gl_period_state(int) to authenticated;

-- Oy qulfi: FAQAT Direktor. Qulflash — oy tugagan, bosh kitob boshlangan oydan, oldingi oy qulflangan bo'lsa (ketma-ket). Qayta ochish —
--   sabab bilan (o'zgarishlar tarixida qoladi) va keyingi oy ochiq bo'lsa.
create or replace function public.fin_gl_period_lock(p_period text, p_lock boolean, p_note text default '') returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_id text := btrim(coalesce(p_period, '')); v_note text := left(btrim(coalesce(p_note, '')), 300);
  v_d date; v_start date := app.fin_gl_start(); v_cur text; v_prev text; v_next text; v_prev_rpc text;
begin
  if not app.is_admin() then
    raise exception 'Ruxsat yo''q: bosh kitob oyini faqat Direktor qulflaydi va ochadi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if v_id !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' or p_lock is null then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v_d := (v_id || '-01')::date;
  if v_d < date_trunc('month', v_start)::date then
    raise exception 'Bosh kitob % dan boshlanadi', to_char(v_start, 'DD.MM.YYYY') using errcode = '22023', hint = 'fin:gl_before_start';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_period'));
  v_prev_rpc := current_setting('iqror.gl_rpc', true);
  perform set_config('iqror.gl_rpc', '1', true);
  insert into public.gl_periods (id) values (v_id) on conflict (id) do nothing;
  select p.status into v_cur from public.gl_periods p where p.id = v_id for update;
  if p_lock then
    if (v_d + interval '1 month')::date > app.fin_today() then
      raise exception 'Oy hali tugamagan — qulflanmaydi' using errcode = '22023', hint = 'fin:gl_lock_day';
    end if;
    if v_d > date_trunc('month', v_start)::date then
      select p.status into v_prev from public.gl_periods p where p.id = to_char(v_d - interval '1 month', 'YYYY-MM');
      if coalesce(v_prev, 'open') <> 'locked' then
        raise exception 'Avval oldingi oyni (%) qulflang', to_char(v_d - interval '1 month', 'YYYY-MM') using errcode = '22023', hint = 'fin:gl_lock_order';
      end if;
    end if;
    if v_cur = 'locked' then
      perform set_config('iqror.gl_rpc', coalesce(v_prev_rpc, ''), true);
      return jsonb_build_object('ok', true, 'period', v_id, 'status', 'locked', 'changed', false);
    end if;
    update public.gl_periods
       set status = 'locked', "lockedAt" = now(), "lockedBy" = app.uid(), "lockedByName" = app.fin_exp_who(app.uid()),
           note = v_note, "updatedAt" = now()
     where id = v_id;
  else
    if v_cur = 'open' then
      perform set_config('iqror.gl_rpc', coalesce(v_prev_rpc, ''), true);
      return jsonb_build_object('ok', true, 'period', v_id, 'status', 'open', 'changed', false);
    end if;
    if length(v_note) < 5 then
      raise exception 'Qulflangan oyni qayta ochish uchun sababni yozing' using errcode = '22023', hint = 'fin:gl_lock_reason';
    end if;
    select p.status into v_next from public.gl_periods p where p.id = to_char(v_d + interval '1 month', 'YYYY-MM');
    if coalesce(v_next, 'open') = 'locked' then
      raise exception 'Avval keyingi oyni (%) qayta oching', to_char(v_d + interval '1 month', 'YYYY-MM') using errcode = '22023', hint = 'fin:gl_lock_order';
    end if;
    update public.gl_periods
       set status = 'open', "lockedAt" = null, "lockedBy" = null, "lockedByName" = '', note = v_note, "updatedAt" = now()
     where id = v_id;
  end if;
  perform set_config('iqror.gl_rpc', coalesce(v_prev_rpc, ''), true);
  return jsonb_build_object('ok', true, 'period', v_id, 'status', case when p_lock then 'locked' else 'open' end, 'changed', true);
end $$;
revoke all on function public.fin_gl_period_lock(text, boolean, text) from public, anon;
grant execute on function public.fin_gl_period_lock(text, boolean, text) to authenticated;

-- Bitta yozuv: sarlavha, qatorlar (hisobvaraq va statiya nomi bilan), storno havolalari.
--   FD-28 (audit 2026-12-15, GL-4): Moliya menejeri va buxgalterga asos, qator izohlari va «O» (boshqa shaxs) tahlili hisobotlardagi
--   qoida bilan serverda yashiriladi (app.fin_gl_rep_basis / app.fin_gl_rep_an — fin-gl-report.sql); Direktorga — to'liq. masked — belgi.
create or replace function public.fin_gl_entry_get(p_id text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v jsonb; v_dir boolean := app.is_admin();
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: bosh kitobni Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  select to_jsonb(e) || jsonb_build_object(
           'basis', b ->> 'basis', 'masked', not v_dir,
           'reversedBy', (select r.id from public.gl_entries r where r."reversalOf" = e.id),
           'lines', (select jsonb_agg(to_jsonb(l) || jsonb_build_object('analytics', app.fin_gl_rep_an(l.analytics, v_dir),
                                                                         'note', case when (b ->> 'hide')::boolean then '' else l.note end,
                                                                         'accountName', a."nameUz", 'accountKind', a.kind,
                                                                         'articleName', f."nameUz") order by l."lineNo")
                       from public.gl_lines l join public.gl_accounts a on a.code = l.account
                       left join public.fin_articles f on f.id = l."articleId"
                      where l."entryId" = e.id))
    into v from public.gl_entries e cross join lateral (select app.fin_gl_rep_basis(e, v_dir) as b) bb where e.id = p_id;
  if v is null then
    raise exception 'Yozuv topilmadi' using errcode = 'P0002', hint = 'fin:gl_not_found';
  end if;
  return v;
end $$;
revoke all on function public.fin_gl_entry_get(text) from public, anon;
grant execute on function public.fin_gl_entry_get(text) to authenticated;
