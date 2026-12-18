\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-close.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-gl-close.sql — MOLIYA ISH REJASI, 4-BOSQICH (F4.5): OY YOPISH YORDAMCHISI MC-1…MC-13 VA OY QULFI.
--   Reja: «Oy yopish yordamchisi MC-1…MC-13, qulf»; qabul mezoni: «9xxx = 0; qulf ishlaydi». §4.6 «Oy yopish (qayta bajarilsa natija
--   o'zgarmaydi) [BUX, FD-39]». FD-39: 5-ish kunigacha, qulf; faqat Direktor ochadi; kechikkanlar — joriy davrga.
--
--   Qadamlar:
--     MC-1  to'liqlik (tekshiruv, buxgalter tasdig'i bilan): manbalar bosh kitobga o'tkazilgan (sverka shu oy uchun hech narsa o'zgartirmaydi —
--           oyga kiradigan va oydan chiqadigan yozuvlar ham, audit 2026-12-17, R6-3; sverka xatolari yo'q), kassa hujjatlari yozilgan
--           (fin_gl_doc_gaps), har haqiqiy kassa bo'yicha oy oxiri ro'yxati
--           (kassa_month_check: ochiq kun, bog'lanmagan yozuvlar — xato; tekshirilmagan kun, oylik sanash (INV-16), 5910 qarorlari, muddati
--           o'tgan avans hisobotlari, vedomost — ogohlantirish), raqam bo'shlig'i yo'q, 5710 har kanal bo'yicha oy yopilgan (F3.4: T+3
--           yoki izoh), bank qatorlari tasdiqlangan, oy vedomosti tasdiqlangan (F4.7, «payroll»: oyda maosh, avans yoki vedomost bo'lsa), pul jadvallari oy oxirigacha qulflangan (F1.16; faqat qulf uchun shart), hisob solishtiruvlari farqsiz
--           (F4.10, «recon», fin-gl-recon.sql: 5010 = KO-4, 5710 = kanal oyi, 4230 = hisobdor, 4010 − 6310 = o'quvchi kartochkasi; faqat qulf uchun). Manfiy kassa
--           — bazadagi cheklov (cash_days.closing ≥ 0), rahbar / ta'sischiga berilgan pul — KO-2 da tomon bo'yicha darhol tasniflanadi.
--     MC-2  Dt 6710 Kt 4210 — xodim bo'yicha ish haqi avansi hisoblangan ish haqiga (kichigi; hisoblash PR-24 — F4.7, fin-gl-payroll.sql).
--     MC-3  eskirish, MC-4 kelgusi davr xarajatlari, MC-5 maosh soliqlari, MC-12 8840 va maqsadli foydalanish reyestri — buxgalter qo'lda
--           jurnalda yozadi (F4.7 / F4.8 / F4.11) va bu yerda tasdiqlaydi; ekranda tegishli hisoblar aylanmasi / qoldig'i.
--           MC-12 (F4.11, fin-gl-target.sql): 8840 debeti — faqat maqsadli foydalanish reyestri orqali; reyestr 8840 bilan mos bo'lmasa
--           (reyestrdan tashqari 8840 debeti, reyestr ≠ bosh kitob, 8840 manfiy) — qadam «to'siq», tasdiqlanmaydi, oy qulflanmaydi («target»).
--     MC-6  taqdimot uchun qayta tasnif (oy oxiri): 4010 kredit qoldig'i (o'quvchi bo'yicha) → 6310; 6410 / 6520 debet (soliq turi bo'yicha)
--           → 4410 / 4520; 6010 debet (kontragent bo'yicha) → 4330. Keyingi oyning 1-kuni teskari yozuv (MC-6r).
--     MC-7  Dt 9130 Kt 2010; MC-8 Dt 9030 Kt 9050; MC-9 daromadlar (90xx, 92xx, 93xx, 95xx) → 9910; MC-10 9910 → xarajatlar (91xx, 94xx,
--           96xx, 97xx, 98xx); MC-11 9910 → 8710, dekabrda 8710 → 8720. Statiya va tahlil saqlanadi (9910 — statiya bo'yicha).
--     MC-13 qulf — fin_gl_period_lock (faqat Direktor): endi oy yopilgan bo'lishi shart (quyida).
--   Yopish yozuvlari (kind 'close', manba kaliti gl_close / oy / mcNN_k / versiya) har ishga tushirishda qayta hisoblanadi va bosh kitobdagi
--     amaldagi versiya bilan solishtiriladi (F4.3 kabi): farq — storno (o'sha kun) + yangi versiya; bir xil — hech narsa. Shuning uchun
--     qayta bajarish natijani o'zgartirmaydi, oy qayta ochilib kechikkan yozuv qo'shilsa — keyingi ishga tushirish yopishni yangilaydi.
--     Qoldiq hisobi: oy oxirigacha barcha yozuvlar, shu oyning o'z yopish yozuvlarisiz (oldingi oyning MC-6r yozuvi kiradi). Bir yozuvda
--     ≤ 400 qator (juftlar bo'yicha bo'linadi). Yopish yozuvi kun qulfi (F1.16 lockedThrough) ostida ham yoziladi (fin-gl.sql), oy qulfi —
--     yo'q. Kechikkan Click / Uzum qaytarishlari — qulflangan oyga emas, sverka joriy davrga tuzatma yozadi (F4.3).
--   Ishga tushirish shartlari: oy tugagan, bosh kitob boshlangan oydan, oy qulflanmagan, oldingi oy qulflangan (ketma-ket), MC-1 da xato
--     yo'q (pul jadvallari qulfidan tashqari). dryRun — faqat hisoblaydi.
--   Qulf shartlari (app.fin_gl_close_ready): yuqoridagilar + pul jadvallari oy oxirigacha qulflangan, solishtiruvlar farqsiz, maqsadli reyestr
--     8840 bilan mos, MC-1 / MC-3 / MC-4 / MC-5 / MC-12 tasdiqlangan, yopish yozuvlari joriy (qayta hisob — 0 o'zgarish), oy oxirida 9xxx hisoblari = 0.
--   Jadval: public.gl_month_closes — oy (YYYY-MM), buxgalter tasdiqlari (confirms: {mc01: {by, byName, at, note}, …}), oxirgi ishga
--     tushirish, rev. Faqat RPC orqali (iqror.gl_close_rpc), o'chirilmaydi. RLS: o'qish — Direktor / 2-ro'yxat.
--   RPC: fin_gl_close_state(oy) — o'qish (Direktor, Moliya menejeri, buxgalter); fin_gl_close_confirm(p) va fin_gl_close_run(p) — Direktor
--     yoki buxgalter; fin_gl_period_lock — qayta belgilandi (qulf oldidan tayyorlik). Ekran — F4.6.
--   Qulf tartibi: iqror_gl_close → iqror_gl_sync (sverka bilan bir vaqtda emas) → bosh kitob qulflari.
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2) (kassa moduli bilan birga).
-- =====================================================================

-- ---------- Jadval ----------
create table if not exists public.gl_month_closes (
  id              text primary key check (id ~ '^20[0-9]{2}-(0[1-9]|1[0-2])$'),
  confirms        jsonb not null default '{}'::jsonb check (jsonb_typeof(confirms) = 'object'),
  "lastRunAt"     timestamptz,
  "lastRunBy"     text,
  "lastRunByName" text not null default '',
  "lastResult"    jsonb not null default '{}'::jsonb check (jsonb_typeof("lastResult") = 'object'),
  rev             int not null default 0 check (rev >= 0),
  "updatedAt"     timestamptz not null default now()
);

do $$ begin
  alter table public.gl_month_closes enable row level security;
  revoke all on table public.gl_month_closes from public, anon, authenticated;
  grant select on table public.gl_month_closes to authenticated;
  grant all on table public.gl_month_closes to service_role;
  drop policy if exists gl_month_closes_sel on public.gl_month_closes;
  create policy gl_month_closes_sel on public.gl_month_closes for select using (app.is_admin() or app.fin_list2());
end $$;
select app.chlog_attach('gl_month_closes', 'confirms');

create or replace function app.fin_gl_close_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Oy yopish yozuvi o''chirilmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  if coalesce(current_setting('iqror.gl_close_rpc', true), '') <> '1' then
    raise exception 'Oy yopish faqat uning funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:gl_rpc_only';
  end if;
  if tg_op = 'UPDATE' and new.id <> old.id then
    raise exception 'Oy kodi o''zgarmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  return new;
end $$;
revoke all on function app.fin_gl_close_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_gl_close_guard on public.gl_month_closes;
create trigger trg_fin_gl_close_guard before insert or update or delete on public.gl_month_closes
  for each row execute function app.fin_gl_close_guard();

-- ---------- Ichki yordamchilar ----------
create or replace function app.fin_gl_close_rights() returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(app.is_admin() or app.is_accountant(), false)
$$;
revoke all on function app.fin_gl_close_rights() from public, anon, authenticated;

-- Oy kodi → 1-kun (noto'g'ri yoki boshlanishdan oldin — xato).
create or replace function app.fin_gl_close_month(p_m text) returns date
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_d date; v_start date := app.fin_gl_start();
begin
  if coalesce(p_m, '') !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v_d := (p_m || '-01')::date;
  if v_d < date_trunc('month', v_start)::date then
    raise exception 'Bosh kitob % dan boshlanadi', to_char(v_start, 'DD.MM.YYYY') using errcode = '22023', hint = 'fin:gl_before_start';
  end if;
  return v_d;
end $$;
revoke all on function app.fin_gl_close_month(text) from public, anon, authenticated;

create or replace function app.fin_gl_close_pstat(p_m text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select p.status from public.gl_periods p where p.id = p_m), 'open')
$$;
revoke all on function app.fin_gl_close_pstat(text) from public, anon, authenticated;

-- Sverka shu oy uchun nimani o'zgartirardi (yozmasdan): F4.3 kerakli yozuvlari va amaldagi versiyalar (app.fin_gl_sync_apply bilan bir
--   xil taqqoslash), kuni p_to gacha bo'lganlari. Natija: {pending, items[≤20], errors, warns} (yangi hisoblangan muammolar, kuni p_to gacha).
create or replace function app.fin_gl_close_sync_pending(p_to date) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_n int; v_items jsonb; v_err int; v_warn int;
begin
  perform app.fin_gl_sync_want();
  with cur as (
    select distinct on (e."sourceType", e."sourceId", e."sourceKind") e.id, e."sourceType" as stype, e."sourceId" as sid, e."sourceKind" as skind,
           e.day, not exists (select 1 from public.gl_entries x where x."reversalOf" = e.id) as active
      from public.gl_entries e
     where e.kind = 'auto' and e."sourceType" in ('invoice', 'payment', 'credit', 'bank_line', 'exp_doc', 'payroll') and e."sourceKind" not like '%\_x'
     order by e."sourceType", e."sourceId", e."sourceKind", e."sourceVer" desc
  ), fl as (   -- audit 2026-12-17 (R6-1): app.fin_gl_sync_apply bilan bir xil — keyingi davrdagi teskari yozuvdan oldinga qaytmaydi
    select x."sourceType" as stype, x."sourceId" as sid, left(x."sourceKind", length(x."sourceKind") - 2) as skind, max(x.day) as fl
      from public.gl_entries x
     where x.kind = 'reverse' and x."sourceType" in ('invoice', 'payment', 'credit', 'bank_line', 'exp_doc', 'payroll') and x."sourceKind" like '%\_x'
     group by 1, 2, 3
  ), j0 as (
    select coalesce(w.stype, c.stype) as stype, coalesce(w.sid, c.sid) as sid, coalesce(w.skind, c.skind) as skind,
           w.fixed, case when w.day is not null then greatest(w.day, f.fl) end as wday, c.day as cday, coalesce(c.active, false) as active,
           w.lines, c.id as cid
      from pg_temp.gl_want w full join cur c on c.stype = w.stype and c.sid = w.sid and c.skind = w.skind
      left join fl f on f.stype = coalesce(w.stype, c.stype) and f.sid = coalesce(w.sid, c.sid) and f.skind = coalesce(w.skind, c.skind)
     where w.stype is not null or coalesce(c.active, false)
  ), j as (
    select stype, sid, skind, coalesce(wday, cday) as day, fixed, wday, cday,
           nullif(case when lines is null then null else app.fin_gl_norm(lines) end, '[]'::jsonb) as wn,
           case when active then app.fin_gl_entry_norm(cid) end as cn
      from j0
     -- Audit 2026-12-17 (R6-3): oyga KIRADIGAN (kerakli sana oy ichida) va oydan CHIQADIGAN (amaldagi yozuv oy ichida, kerakli sana —
     --   keyin yoki manba yo'q) o'zgarishlar ham. Avval faqat coalesce(kerakli, amaldagi) sana bo'yicha — oy ichidagi yozuv keyingi oyga
     --   ko'chishi kerak bo'lsa (masalan faktura oyi tuzatildi) «sync» bandi uni ko'rmay, oy noto'g'ri daromad bilan qulflanardi.
     where wday <= p_to or (active and cday <= p_to)
  ), d as (
    select * from j
     where not (wn is null and cn is null)
       and (wn is distinct from cn or (wn is not null and fixed and cday is distinct from wday and app.fin_gl_day_open(wday)))
  )
  select count(*), coalesce((select jsonb_agg(jsonb_build_object('type', x.stype, 'id', x.sid, 'kind', x.skind, 'day', x.day,
                                                                 'action', case when x.cn is null then 'new' when x.wn is null then 'remove' else 'change' end)
                                              order by x.day, x.stype, x.sid) from (select * from d order by day, stype, sid limit 20) x), '[]'::jsonb)
    into v_n, v_items from d;
  select count(*) filter (where p.level = 'error' and (p.day is null or p.day <= p_to)),
         count(*) filter (where p.level = 'warn' and (p.day is null or p.day <= p_to))
    into v_err, v_warn from pg_temp.gl_prob p;
  return jsonb_build_object('pending', v_n, 'items', v_items, 'errors', v_err, 'warns', v_warn);
end $$;
revoke all on function app.fin_gl_close_sync_pending(date) from public, anon, authenticated;

-- MC-1: to'liqlik bandlari [{code, level (error | warn | ok | info), gate ('run' — ishga tushirishni ham to'xtatadi, 'lock' — faqat qulfni),
--   n, …}]. Ismlar yo'q (soni, summa, sana, kod).
create or replace function app.fin_gl_close_mc1(p_m text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_from date := app.fin_gl_close_month(p_m); v_to date; v_start date := app.fin_gl_start();
  v_items jsonb := '[]'::jsonb; v_x jsonb; v_n int; v_s numeric; v_list jsonb; d record; i jsonb; v_lock date; v_pst text;
begin
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  -- manbalar: sverka shu oy uchun hech narsa o'zgartirmasin
  v_x := app.fin_gl_close_sync_pending(v_to);
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'sync', 'gate', 'run', 'n', (v_x ->> 'pending')::int, 'items', v_x -> 'items',
    'level', case when (v_x ->> 'pending')::int = 0 then 'ok' else 'error' end));
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'syncProblems', 'gate', 'run', 'n', (v_x ->> 'errors')::int,
    'warns', (v_x ->> 'warns')::int,
    'level', case when (v_x ->> 'errors')::int > 0 then 'error' when (v_x ->> 'warns')::int > 0 then 'warn' else 'ok' end));
  -- kassa hujjatlari bosh kitobda
  select count(*) into v_n from public.cash_docs c
   where c.status in ('posted', 'void') and c.op is distinct from 'nc_opening' and c."businessDay" between v_start and v_to
     and not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest")   -- sinov kassasi yozilmaydi (audit 2026-12-15, GL-1)
     and not exists (select 1 from public.gl_entries e where e."sourceType" = 'cash_doc' and e."sourceId" = c.id and e."sourceKind" = 'post');
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'docs', 'gate', 'run', 'n', v_n, 'level', case when v_n = 0 then 'ok' else 'error' end));
  -- maosh (F4.7): oyda vedomost, maosh yoki avans bo'lsa — vedomost HR tomonidan tasdiqlangan (PR-24 shundan yoziladi)
  select pr.status into v_pst from public.payroll_runs pr where pr.id = p_m;
  v_n := case when v_pst = 'approved' then 0
              when v_pst is not null or exists (select 1 from public.salary_payments s where s.month = p_m)
                   or exists (select 1 from public.staff_advances a where coalesce(nullif(a.month, ''), left(coalesce(a.date, ''), 7)) = p_m) then 1
              else 0 end;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'payroll', 'gate', 'run', 'n', v_n, 'status', v_pst,
    'level', case when v_n = 0 then 'ok' else 'error' end));
  -- (audit 2026-12-15, A2-F9) HR / Moliya menejerining o'z maosh qatori Direktor tasdig'ini kutmoqda (yuborilgan / tasdiqlangan vedomostda):
  --   davr qulflangach vedomost qatorlari o'zgarmaydi (fin-period.sql) — Direktor uni tasdiqlay olmaydi va bu maosh davr qayta ochilguncha
  --   berilmaydi. Shuning uchun qulfdan oldin tasdiqlansin: xato, faqat qulfni to'xtatadi (yopish yozuvlariga ta'sir qilmaydi).
  select count(*) into v_n from public.payroll_lines l join public.payroll_runs r on r.id = l."runId"
   where l."runId" = p_m and r.status in ('submitted', 'approved') and l."needsDirector" and l."directorOkAt" is null;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'payrollDir', 'gate', 'lock', 'n', v_n,
    'level', case when v_n = 0 then 'ok' else 'error' end));
  -- har haqiqiy kassa: oy oxiri ro'yxati (surat, qulf, limit, qaytarishlar — bu yerda emas) va raqam bo'shlig'i
  for d in select k.id from public.cash_desks k where not k."isTest" order by k.id loop
    for i in select x from jsonb_array_elements(public.kassa_month_check(d.id, p_m) -> 'items') x loop
      continue when i ->> 'code' in ('snapshot', 'lock', 'limit', 'refunds');
      v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'kassa_' || (i ->> 'code'), 'desk', d.id, 'gate', 'run',
        'n', coalesce((i ->> 'n')::numeric, 0), 'sum', i -> 'sum', 'days', i -> 'days', 'run', i -> 'run',
        'level', case i ->> 'level' when 'block' then 'error' when 'warn' then 'warn' when 'ok' then 'ok' else 'info' end));
    end loop;
    v_list := app.kassa_gap_check(d.id, extract(year from v_to)::int);
    v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'gaps', 'desk', d.id, 'gate', 'run', 'n', jsonb_array_length(v_list), 'series', v_list,
      'level', case when jsonb_array_length(v_list) = 0 then 'ok' else 'error' end));
  end loop;
  -- 5710: har faol kanal bo'yicha oy yopilgan (F3.4)
  select count(*), coalesce(jsonb_agg(c.id order by c.sort, c.id), '[]'::jsonb) into v_n, v_list from public.fin_channels c
   where c.active and c."startMonth" <= v_from
     and not exists (select 1 from public.fin_ch_closes x where x.channel = c.id and x.month = v_from and x."reopenedAt" is null);
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'ch5710', 'gate', 'run', 'n', v_n, 'channels', v_list,
    'level', case when v_n = 0 then 'ok' else 'error' end));
  -- bank qatorlari tasdiqlangan
  select count(*), coalesce(sum(l.amount), 0) into v_n, v_s from public.fin_bank_lines l where l.day between v_from and v_to and l.state <> 'done';
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'bank', 'gate', 'run', 'n', v_n, 'sum', v_s,
    'level', case when v_n = 0 then 'ok' else 'error' end));
  -- F4.10: hisob solishtiruvlari (5010 = KO-4, 5710, 4230, 4010 − 6310) — farq bo'lsa oy qulflanmaydi (fin-gl-recon.sql)
  v_items := v_items || jsonb_build_array(app.fin_gl_recon_mc1(p_m));
  -- F5.5: nazorat hisobotlari (fin-gl-control.sql, zanjirda keyinroq) — butunlik xatosi bo'lsa oy qulflanmaydi (yopishga to'sqinlik qilmaydi)
  if to_regprocedure('app.fin_gl_ctl_mc1(text)') is not null then
    execute 'select app.fin_gl_ctl_mc1($1)' into v_x using p_m;
    v_items := v_items || jsonb_build_array(v_x);
  end if;
  -- pul jadvallari oy oxirigacha qulflangan (F1.16) — faqat qulf uchun
  select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main';
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'daylock', 'gate', 'lock', 'lockedThrough', v_lock,
    'n', case when v_lock >= v_to then 0 else 1 end, 'level', case when v_lock >= v_to then 'ok' else 'error' end));
  return v_items;
end $$;
revoke all on function app.fin_gl_close_mc1(text) from public, anon, authenticated;

-- Juft (bitta pul harakati, ikki qator) — pg_temp.gl_cpair ga va qoldiqlarga.
create or replace function app.fin_gl_close_pair(p_kind text, p_ord text, p_dacc text, p_dart text, p_dan jsonb,
                                                 p_cacc text, p_cart text, p_can jsonb, p_amt numeric) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if coalesce(p_amt, 0) = 0 then return; end if;
  if p_amt < 0 then
    perform app.fin_gl_close_pair(p_kind, p_ord, p_cacc, p_cart, p_can, p_dacc, p_dart, p_dan, -p_amt);
    return;
  end if;
  insert into pg_temp.gl_cpair (kind, ord, lines) values (p_kind, p_ord, jsonb_build_array(
    app.fin_gl_ln(p_dacc, p_amt, 0, p_dart, p_dan), app.fin_gl_ln(p_cacc, 0, p_amt, p_cart, p_can)));
  insert into pg_temp.gl_cbal (account, art, an, amt) values
    (p_dacc, p_dart, app.fin_gl_an(p_dan), p_amt), (p_cacc, p_cart, app.fin_gl_an(p_can), -p_amt);
end $$;
revoke all on function app.fin_gl_close_pair(text, text, text, text, jsonb, text, text, jsonb, numeric) from public, anon, authenticated;

-- Hisob(lar) qoldig'ini boshqa hisobga o'tkazish: har (hisob, statiya, tahlil) guruhi; statiya saqlanadi, tahlil — p_keep_an bo'lsa.
create or replace function app.fin_gl_close_xfer(p_kind text, p_re text, p_to text, p_keep_an boolean) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare r record;
begin
  for r in select b.account, b.art, b.an, sum(b.amt) as amt from pg_temp.gl_cbal b
            where b.account ~ p_re and b.account <> p_to group by 1, 2, 3 having sum(b.amt) <> 0 order by 1, 2 nulls first, 3::text loop
    -- qoldiq debetda (amt > 0): Dt p_to Kt hisob; kreditda — teskari
    perform app.fin_gl_close_pair(p_kind, r.account || '|' || coalesce(r.art, '') || '|' || r.an::text,
                                  p_to, r.art, case when p_keep_an then r.an else '{}'::jsonb end, r.account, r.art, r.an, r.amt);
  end loop;
end $$;
revoke all on function app.fin_gl_close_xfer(text, text, text, boolean) from public, anon, authenticated;

-- Kerakli yopish yozuvlari: pg_temp.gl_cwant (kind, day, basis, lines). Qoldiqlar — pg_temp.gl_cbal.
create or replace function app.fin_gl_close_want(p_m text) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_from date := app.fin_gl_close_month(p_m); v_to date; v_next date; r record; v_lbl text; v_k text; v_n int; v_i int;
  v_base text; v_day date; v_tot int; v_lines jsonb;
begin
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  v_next := v_to + 1;
  if to_regclass('pg_temp.gl_cbal') is null then
    create temp table gl_cbal (account text, art text, an jsonb, amt numeric) on commit drop;
    create temp table gl_cpair (n serial, kind text, ord text, lines jsonb) on commit drop;
    create temp table gl_cwant (kind text primary key, day date, basis text, lines jsonb) on commit drop;
  end if;
  truncate pg_temp.gl_cbal; truncate pg_temp.gl_cpair; truncate pg_temp.gl_cwant;
  insert into pg_temp.gl_cbal (account, art, an, amt)
  select l.account, l."articleId", app.fin_gl_an(l.analytics), sum(l.debit - l.credit)
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" join public.gl_accounts a on a.code = l.account
   where e.day <= v_to and a.kind <> 'BT' and (e."sourceType" is distinct from 'gl_close' or e."sourceId" is distinct from p_m)
   group by 1, 2, 3 having sum(l.debit - l.credit) <> 0;
  v_lbl := to_char(v_from, 'MM.YYYY');

  -- MC-2: xodim bo'yicha avans (4210 debet) va hisoblangan ish haqi (6710 kredit) — kichigi
  for r in with x as (select b.an ->> 'E' as e, sum(b.amt) filter (where b.account = '4210') as adv, -sum(b.amt) filter (where b.account = '6710') as sal
                        from pg_temp.gl_cbal b where b.account in ('4210', '6710') and b.an ? 'E' group by 1)
           select e, least(adv, sal) as amt from x where adv > 0 and sal > 0 order by e loop
    perform app.fin_gl_close_pair('mc02', r.e, '6710', null, jsonb_build_object('E', r.e), '4210', null, jsonb_build_object('E', r.e), r.amt);
  end loop;
  -- MC-6: taqdimot uchun qayta tasnif (keyingi oy boshida teskari)
  for r in select b.an ->> 'S' as s, sum(b.amt) as amt from pg_temp.gl_cbal b where b.account = '4010'
            group by 1 having sum(b.amt) < 0 order by 1 nulls first loop
    perform app.fin_gl_close_pair('mc06', '4010|' || coalesce(r.s, ''), '4010', null, jsonb_build_object('S', r.s),
                                  '6310', null, jsonb_build_object('S', r.s), -r.amt);
  end loop;
  for r in select b.account, b.an ->> 'TX' as tx, sum(b.amt) as amt from pg_temp.gl_cbal b where b.account in ('6410', '6520')
            group by 1, 2 having sum(b.amt) > 0 order by 1, 2 nulls first loop
    perform app.fin_gl_close_pair('mc06', r.account || '|' || coalesce(r.tx, ''), case r.account when '6410' then '4410' else '4520' end, null,
                                  jsonb_build_object('TX', r.tx), r.account, null, jsonb_build_object('TX', r.tx), r.amt);
  end loop;
  for r in select b.an ->> 'C' as c, sum(b.amt) as amt from pg_temp.gl_cbal b where b.account = '6010'
            group by 1 having sum(b.amt) > 0 order by 1 nulls first loop
    perform app.fin_gl_close_pair('mc06', '6010|' || coalesce(r.c, ''), '4330', null, jsonb_build_object('C', r.c),
                                  '6010', null, jsonb_build_object('C', r.c), r.amt);
  end loop;
  -- MC-7 … MC-10
  perform app.fin_gl_close_xfer('mc07', '^2010$', '9130', false);
  perform app.fin_gl_close_xfer('mc08', '^9050$', '9030', true);
  perform app.fin_gl_close_xfer('mc09', '^9[0235]', '9910', false);
  perform app.fin_gl_close_xfer('mc10', '^9[14678]', '9910', false);
  -- MC-11: 9910 (statiya bo'yicha) → 8710
  for r in select b.art, sum(b.amt) as amt from pg_temp.gl_cbal b where b.account = '9910'
            group by 1 having sum(b.amt) <> 0 order by 1 nulls first loop
    perform app.fin_gl_close_pair('mc11', coalesce(r.art, ''), '8710', null, '{}'::jsonb, '9910', r.art, '{}'::jsonb, r.amt);
  end loop;
  -- dekabr: yil natijasi 8710 → 8720
  if extract(month from v_from) = 12 then
    perform app.fin_gl_close_pair('mc11y', '', '8720', null, '{}'::jsonb, '8710', null, '{}'::jsonb,
                                  (select sum(b.amt) from pg_temp.gl_cbal b where b.account = '8710'));
  end if;

  -- yozuvlarga: har qadam juftlar tartibida, ≤ 200 juft (400 qator) bir yozuvda; MC-6 teskarisi keyingi oyning 1-kuni
  for v_k in select distinct p.kind from pg_temp.gl_cpair p order by 1 loop
    v_base := case v_k
      when 'mc02' then 'MC-2. Ish haqi avanslarini hisoblangan ish haqiga hisobga olish (Dt 6710 Kt 4210)'
      when 'mc06' then 'MC-6. Taqdimot uchun qayta tasnif (4010 kredit → 6310; 6410/6520 debet → 4410/4520; 6010 debet → 4330)'
      when 'mc07' then 'MC-7. Xizmat tannarxi (Dt 9130 Kt 2010)'
      when 'mc08' then 'MC-8. Berilgan chegirmalar daromaddan (Dt 9030 Kt 9050)'
      when 'mc09' then 'MC-9. Daromadlar yakuniy moliyaviy natijaga (→ 9910)'
      when 'mc10' then 'MC-10. Xarajatlar yakuniy moliyaviy natijaga (9910 →)'
      when 'mc11' then 'MC-11. Yakuniy moliyaviy natija taqsimlanmagan foydaga (9910 → 8710)'
      when 'mc11y' then 'MC-11. Yil natijasi jamg''arilgan foydaga (8710 → 8720)' end;
    select count(*) into v_n from pg_temp.gl_cpair p where p.kind = v_k;
    v_tot := (v_n + 199) / 200;
    for v_i in 1 .. v_tot loop
      select jsonb_agg(l order by x.ord, x.n) into v_lines
        from (select p.ord, p.n, p.lines from pg_temp.gl_cpair p where p.kind = v_k order by p.ord, p.n offset (v_i - 1) * 200 limit 200) x,
             jsonb_array_elements(x.lines) l;
      insert into pg_temp.gl_cwant values (v_k || '_' || v_i, v_to,
        left(v_base || ' — ' || v_lbl || case when v_tot > 1 then ' (' || v_i || '/' || v_tot || ')' else '' end, 500), app.fin_gl_norm(v_lines));
      if v_k = 'mc06' then
        insert into pg_temp.gl_cwant values ('mc06r_' || v_i, v_next,
          left('MC-6. Qayta tasnifning teskarisi (oy boshida) — ' || v_lbl || case when v_tot > 1 then ' (' || v_i || '/' || v_tot || ')' else '' end, 500),
          app.fin_gl_norm(app.fin_gl_swap(v_lines)));
      end if;
    end loop;
  end loop;
end $$;
revoke all on function app.fin_gl_close_want(text) from public, anon, authenticated;

-- Kerakli va yozilgan yopish yozuvlarini solishtirish; p_apply — storno + yangi versiya. Natija: {posted, reversed, unchanged, changes,
--   entries: [{kind, day, amount, lines, action: new | change | remove | same, entryId}]}.
create or replace function app.fin_gl_close_diff(p_m text, p_apply boolean, p_uid text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  r record; v_wn jsonb; v_cn jsonb; v_act text; v_ver int; v_res jsonb; v_posted int := 0; v_rev int := 0; v_same int := 0;
  v_entries jsonb := '[]'::jsonb; v_id text;
begin
  perform app.fin_gl_close_want(p_m);
  for r in
    with cur as (
      select distinct on (e."sourceKind") e.id, e."sourceKind" as kind, e."sourceVer" as ver, e.day,
             not exists (select 1 from public.gl_entries x where x."reversalOf" = e.id) as active
        from public.gl_entries e
       where e."sourceType" = 'gl_close' and e."sourceId" = p_m and e.kind = 'close' and e."sourceKind" not like '%\_x'
       order by e."sourceKind", e."sourceVer" desc
    )
    select coalesce(w.kind, c.kind) as kind, w.day as wday, w.basis, w.lines, c.id as cid, c.ver, c.day as cday, coalesce(c.active, false) as active
      from pg_temp.gl_cwant w full join cur c on c.kind = w.kind
     where w.kind is not null or c.active
     order by coalesce(w.day, c.day), 1
  loop
    v_wn := nullif(r.lines, '[]'::jsonb);
    v_cn := case when r.active then app.fin_gl_entry_norm(r.cid) end;
    v_act := case when v_wn is null and v_cn is null then null
                  when v_cn is null then 'new' when v_wn is null then 'remove'
                  when v_wn = v_cn and r.wday = r.cday then 'same' else 'change' end;
    continue when v_act is null;
    v_id := r.cid;
    if v_act = 'same' then
      v_same := v_same + 1;
    elsif p_apply then
      if r.active then
        perform app.fin_gl_reverse(r.cid, r.cday,
          case when v_wn is null then 'Oy yopish qayta hisoblandi — yozuv endi kerak emas' else 'Oy yopish qayta hisoblandi — yangi versiya' end,
          p_uid, jsonb_build_object('type', 'gl_close', 'id', p_m, 'kind', r.kind || '_x', 'ver', r.ver));
        v_rev := v_rev + 1;
      end if;
      if v_wn is not null then
        v_ver := coalesce(r.ver, 0) + 1;
        v_res := app.fin_gl_insert('close', r.wday, left(r.basis || case when v_ver > 1 then ' (v' || v_ver || ')' else '' end, 500), v_wn,
                                   jsonb_build_object('type', 'gl_close', 'id', p_m, 'kind', r.kind, 'ver', v_ver), null, p_uid);
        v_id := v_res ->> 'id';
        v_posted := v_posted + 1;
      else
        v_id := null;
      end if;
    end if;
    v_entries := v_entries || jsonb_build_array(jsonb_build_object('kind', r.kind, 'day', coalesce(r.wday, r.cday), 'basis', r.basis,
      'amount', (select coalesce(sum((x ->> 'debit')::numeric), 0) from jsonb_array_elements(coalesce(v_wn, v_cn)) x),
      'lines', jsonb_array_length(coalesce(v_wn, v_cn)), 'action', v_act, 'entryId', v_id));
  end loop;
  return jsonb_build_object('posted', v_posted, 'reversed', v_rev, 'unchanged', v_same,
    'changes', (select count(*) from jsonb_array_elements(v_entries) x where x ->> 'action' <> 'same'), 'entries', v_entries,
    'result', (select coalesce(sum((x ->> 'credit')::numeric - (x ->> 'debit')::numeric), 0)
                 from pg_temp.gl_cwant w, jsonb_array_elements(w.lines) x where w.kind like 'mc11\_%' and x ->> 'account' = '8710'));
end $$;
revoke all on function app.fin_gl_close_diff(text, boolean, text) from public, anon, authenticated;

-- Oy oxirida 9xxx (va boshqa T) hisoblari qoldig'i — bosh kitobdagi yozuvlar bo'yicha (yopish yozuvlari bilan).
create or replace function app.fin_gl_close_tbal(p_to date) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('account', x.account, 'balance', x.b) order by x.account), '[]'::jsonb)
    from (select l.account, sum(l.debit - l.credit) as b
            from public.gl_lines l join public.gl_entries e on e.id = l."entryId" join public.gl_accounts a on a.code = l.account
           where e.day <= p_to and a.kind = 'T' group by 1 having sum(l.debit - l.credit) <> 0) x
$$;
revoke all on function app.fin_gl_close_tbal(date) from public, anon, authenticated;

-- Qo'lda tasdiqlanadigan qadamlar.
create or replace function app.fin_gl_close_steps() returns text[]
language sql immutable set search_path = public, app, pg_temp as $$
  select array['mc01', 'mc03', 'mc04', 'mc05', 'mc12']
$$;
revoke all on function app.fin_gl_close_steps() from public, anon, authenticated;

-- Tayyorlik (qulf uchun): {ready, canRun, reasons[], mc1, close, tBalances, confirms, ended, prevLocked, status}.
create or replace function app.fin_gl_close_ready(p_m text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_from date := app.fin_gl_close_month(p_m); v_to date; v_start date := app.fin_gl_start(); v_today date := app.fin_today();
  v_mc1 jsonb; v_close jsonb; v_tbal jsonb; v_conf jsonb; v_reasons text[] := '{}'; v_run text[] := '{}';
  v_ended boolean; v_prev boolean; v_status text; s text;
begin
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  v_ended := v_to < v_today;
  v_status := app.fin_gl_close_pstat(p_m);
  v_prev := v_from = date_trunc('month', v_start)::date or app.fin_gl_close_pstat(to_char(v_from - interval '1 month', 'YYYY-MM')) = 'locked';
  if not v_ended then v_run := v_run || 'not_ended'::text; end if;
  if v_status = 'locked' then v_run := v_run || 'locked'::text; end if;
  if not v_prev then v_run := v_run || 'prev_open'::text; end if;
  v_mc1 := app.fin_gl_close_mc1(p_m);
  if exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error' and i ->> 'gate' = 'run') then
    v_run := v_run || 'mc1_errors'::text;
  end if;
  v_reasons := v_run;
  if exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error' and i ->> 'gate' = 'lock' and i ->> 'code' = 'daylock') then
    v_reasons := v_reasons || 'daylock'::text;
  end if;
  if exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error' and i ->> 'gate' = 'lock' and i ->> 'code' = 'recon') then
    v_reasons := v_reasons || 'recon'::text;
  end if;
  if exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error' and i ->> 'gate' = 'lock' and i ->> 'code' = 'control') then
    v_reasons := v_reasons || 'control'::text;   -- F5.5: nazorat hisobotlari (butunlik)
  end if;
  -- F4.11: maqsadli foydalanish reyestri 8840 bilan mos (fin-gl-target.sql)
  if not (app.fin_gl_target_check(v_to) ->> 'ok')::boolean then
    v_reasons := v_reasons || 'target'::text;
  end if;
  select coalesce(c.confirms, '{}'::jsonb) into v_conf from public.gl_month_closes c where c.id = p_m;
  v_conf := coalesce(v_conf, '{}'::jsonb);
  foreach s in array app.fin_gl_close_steps() loop
    if not v_conf ? s then v_reasons := v_reasons || ('confirm:' || s); end if;
  end loop;
  v_close := app.fin_gl_close_diff(p_m, false, null);
  if (v_close ->> 'changes')::int > 0 then v_reasons := v_reasons || 'close_pending'::text; end if;
  v_tbal := app.fin_gl_close_tbal(v_to);
  if jsonb_array_length(v_tbal) > 0 then v_reasons := v_reasons || 't_not_zero'::text; end if;
  return jsonb_build_object('ready', cardinality(v_reasons) = 0, 'canRun', cardinality(v_run) = 0, 'reasons', to_jsonb(v_reasons),
    'runReasons', to_jsonb(v_run), 'mc1', v_mc1, 'close', v_close, 'tBalances', v_tbal, 'confirms', v_conf,
    'ended', v_ended, 'prevLocked', v_prev, 'status', v_status, 'from', v_from, 'to', v_to);
end $$;
revoke all on function app.fin_gl_close_ready(text) from public, anon, authenticated;

-- Hisob(lar) aylanmasi (oy) yoki qoldig'i (oy oxiri) — qo'lda qadamlar ma'lumoti uchun.
create or replace function app.fin_gl_close_turn(p_re text, p_from date, p_to date, p_bal boolean) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object('debit', coalesce(sum(l.debit), 0), 'credit', coalesce(sum(l.credit), 0), 'balance', coalesce(sum(l.debit - l.credit), 0))
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where l.account ~ p_re and e.day <= p_to and (p_bal or e.day >= p_from)
     and (e."sourceType" is distinct from 'gl_close' or e."sourceId" is distinct from to_char(p_from, 'YYYY-MM'))
$$;
revoke all on function app.fin_gl_close_turn(text, date, date, boolean) from public, anon, authenticated;

-- ---------- RPC ----------
-- Holat. p_period berilmasa — qulflanmagan eng eski tugagan oy (bo'lmasa — o'tgan oy, boshlanishdan oldin bo'lsa — boshlanish oyi).
create or replace function public.fin_gl_close_state(p_period text default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_m text := nullif(btrim(coalesce(p_period, '')), ''); v_start date := app.fin_gl_start(); v_today date := app.fin_today();
  v_r jsonb; v_from date; v_to date; v_conf jsonb; v_entries jsonb; v_steps jsonb := '[]'::jsonb; v_mc1 jsonb; k text; v_e jsonb;
  v_st text; v_rev int; v_x jsonb;
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: bosh kitobni Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if v_m is null then
    select to_char(m, 'YYYY-MM') into v_m
      from generate_series(date_trunc('month', v_start)::date, date_trunc('month', v_today)::date - 1, interval '1 month') m
     where app.fin_gl_close_pstat(to_char(m, 'YYYY-MM')) <> 'locked' order by m limit 1;
    v_m := coalesce(v_m, to_char(greatest(date_trunc('month', v_start)::date, (date_trunc('month', v_today) - interval '1 month')::date), 'YYYY-MM'));
  end if;
  v_from := app.fin_gl_close_month(v_m);
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  if v_from > v_today then
    raise exception 'Kelajakdagi oy' using errcode = '22023', hint = 'fin:gl_future';
  end if;
  v_r := app.fin_gl_close_ready(v_m);
  v_conf := v_r -> 'confirms'; v_entries := v_r #> '{close,entries}'; v_mc1 := v_r -> 'mc1';
  select c.rev into v_rev from public.gl_month_closes c where c.id = v_m;
  -- qadamlar
  v_steps := v_steps || jsonb_build_array(jsonb_build_object('code', 'MC-1', 'mode', 'check', 'confirm', v_conf -> 'mc01',
    'errors', (select count(*) from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error'),
    'warns', (select count(*) from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'warn'),
    'status', case when exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error') then 'blocked'
                   when v_conf ? 'mc01' then 'done' else 'todo' end));
  foreach k in array array['mc02', 'mc03', 'mc04', 'mc05', 'mc06', 'mc07', 'mc08', 'mc09', 'mc10', 'mc11', 'mc12'] loop
    if k in ('mc03', 'mc04', 'mc05', 'mc12') then
      v_x := case k when 'mc03' then app.fin_gl_close_turn('^(02|05)', v_from, v_to, false)
                    when 'mc04' then app.fin_gl_close_turn('^31', v_from, v_to, true)
                    when 'mc05' then app.fin_gl_close_turn('^(6410|6520)$', v_from, v_to, false)
                    else app.fin_gl_close_turn('^8840$', v_from, v_to, true) || jsonb_build_object('target', app.fin_gl_target_check(v_to)) end;
      v_steps := v_steps || jsonb_build_array(jsonb_build_object('code', 'MC-' || ltrim(substr(k, 3), '0'), 'mode', 'manual',
        'confirm', v_conf -> k, 'info', v_x,
        'status', case when k = 'mc12' and not coalesce((v_x #>> '{target,ok}')::boolean, true) then 'blocked'
                       when v_conf ? k then 'done' else 'todo' end));
    else
      select coalesce(jsonb_agg(e), '[]'::jsonb) into v_e from jsonb_array_elements(v_entries) e
       where e ->> 'kind' like k || '\_%' or (k = 'mc06' and e ->> 'kind' like 'mc06r\_%') or (k = 'mc11' and e ->> 'kind' like 'mc11y\_%');
      v_st := case when jsonb_array_length(v_e) = 0 then 'na'
                   when exists (select 1 from jsonb_array_elements(v_e) e where e ->> 'action' <> 'same') then 'todo' else 'done' end;
      v_steps := v_steps || jsonb_build_array(jsonb_build_object('code', 'MC-' || ltrim(substr(k, 3), '0'), 'mode', 'auto', 'entries', v_e,
        'status', v_st));
    end if;
  end loop;
  v_steps := v_steps || jsonb_build_array(jsonb_build_object('code', 'MC-13', 'mode', 'lock',
    'status', case when v_r ->> 'status' = 'locked' then 'done' when (v_r ->> 'ready')::boolean then 'todo' else 'blocked' end));
  return jsonb_build_object('period', v_m, 'from', v_from, 'to', v_to, 'today', v_today, 'glStart', v_start,
    'ended', v_r -> 'ended', 'status', v_r -> 'status', 'prevLocked', v_r -> 'prevLocked',
    'lockedThrough', (select o."lockedThrough" from public.fin_org o where o.id = 'main'),
    'mc1', v_mc1, 'steps', v_steps, 'close', v_r -> 'close', 'result', v_r #> '{close,result}', 'tBalances', v_r -> 'tBalances',
    'confirms', v_conf, 'rev', coalesce(v_rev, 0),
    'canRun', (v_r ->> 'canRun')::boolean and app.fin_gl_close_rights(), 'runReasons', v_r -> 'runReasons',
    'ready', v_r -> 'ready', 'reasons', v_r -> 'reasons', 'canLock', (v_r ->> 'ready')::boolean and app.is_admin());
end $$;
revoke all on function public.fin_gl_close_state(text) from public, anon;
grant execute on function public.fin_gl_close_state(text) to authenticated;

-- Qo'lda qadam tasdig'i: p = {period, step: mc01 | mc03 | mc04 | mc05 | mc12, ok (true — tasdiqlash, false — olib tashlash), note, rev?}.
--   Direktor yoki buxgalter; oy tugagan va qulflanmagan. MC-1: xato bo'lsa — tasdiqlanmaydi; ogohlantirish bo'lsa — izoh (≥ 5 belgi) majburiy.
create or replace function public.fin_gl_close_confirm(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_m text := btrim(coalesce(p ->> 'period', '')); v_step text := lower(btrim(coalesce(p ->> 'step', '')));
  v_ok boolean; v_note text := btrim(coalesce(p ->> 'note', '')); v_from date; v_to date; v_rev int; v_mc1 jsonb; v_conf jsonb; v_prev text;
begin
  if not app.fin_gl_close_rights() then
    raise exception 'Oy yopishni faqat Direktor yoki buxgalter bajaradi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  v_from := app.fin_gl_close_month(v_m);
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  if v_step <> all (app.fin_gl_close_steps()) then
    raise exception 'Qadam noto''g''ri' using errcode = '22023', hint = 'fin:gl_close_step';
  end if;
  begin v_ok := coalesce((p ->> 'ok')::boolean, true); exception when others then
    raise exception 'ok — true yoki false' using errcode = '22023', hint = 'fin:gl_close_step';
  end;
  if length(v_note) > 300 then
    raise exception 'Izoh juda uzun (≤ 300)' using errcode = '22023', hint = 'fin:gl_close_note';
  end if;
  if v_to >= app.fin_today() then
    raise exception 'Oy hali tugamagan' using errcode = '22023', hint = 'fin:gl_close_month';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_close'));
  if app.fin_gl_close_pstat(v_m) = 'locked' then
    raise exception 'Oy % qulflangan — avval Direktor qayta ochadi', v_m using errcode = '42501', hint = 'fin:gl_period_locked';
  end if;
  select c.rev, c.confirms into v_rev, v_conf from public.gl_month_closes c where c.id = v_m for update;
  if p ? 'rev' and (p ->> 'rev')::int is distinct from coalesce(v_rev, 0) then
    raise exception 'Ma''lumot boshqa foydalanuvchi tomonidan o''zgargan — qayta oching' using errcode = '40001', hint = 'fin:gl_close_rev';
  end if;
  if v_ok and v_step = 'mc01' then
    v_mc1 := app.fin_gl_close_mc1(v_m);
    if exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error' and i ->> 'gate' = 'run') then
      raise exception 'MC-1: to''liqlik tekshiruvida xatolar bor — avval tuzating' using errcode = '22023', hint = 'fin:gl_close_not_ready';
    end if;
    if exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'warn') and length(v_note) < 5 then
      raise exception 'MC-1: ogohlantirishlar bor — izoh yozing (≥ 5 belgi)' using errcode = '22023', hint = 'fin:gl_close_note';
    end if;
  end if;
  if v_ok and v_step = 'mc12' and not (app.fin_gl_target_check(v_to) ->> 'ok')::boolean then
    raise exception 'MC-12: maqsadli foydalanish reyestri 8840 bilan mos emas — «Maqsadli reyestr»ni tekshiring' using errcode = '22023', hint = 'fin:gl_target_mismatch';
  end if;
  v_conf := coalesce(v_conf, '{}'::jsonb);
  v_conf := case when v_ok then v_conf || jsonb_build_object(v_step, jsonb_build_object('by', app.uid(), 'byName', app.fin_exp_who(app.uid()),
                                                                                         'at', now(), 'note', v_note))
                 else v_conf - v_step end;
  v_prev := current_setting('iqror.gl_close_rpc', true);
  perform set_config('iqror.gl_close_rpc', '1', true);
  insert into public.gl_month_closes as c (id, confirms, rev, "updatedAt") values (v_m, v_conf, 1, now())
  on conflict (id) do update set confirms = excluded.confirms, rev = c.rev + 1, "updatedAt" = now();
  perform set_config('iqror.gl_close_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'period', v_m, 'step', v_step, 'confirmed', v_ok, 'rev', coalesce(v_rev, 0) + 1);
end $$;
revoke all on function public.fin_gl_close_confirm(jsonb) from public, anon;
grant execute on function public.fin_gl_close_confirm(jsonb) to authenticated;

-- Yopish yozuvlarini yozish (MC-2, MC-6 … MC-11): p = {period, dryRun}. Direktor yoki buxgalter.
create or replace function public.fin_gl_close_run(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_m text := btrim(coalesce(p ->> 'period', '')); v_dry boolean; v_from date; v_to date; v_start date := app.fin_gl_start();
  v_mc1 jsonb; v_res jsonb; v_prev text; v_uid text := app.uid();
begin
  if not app.fin_gl_close_rights() then
    raise exception 'Oy yopishni faqat Direktor yoki buxgalter bajaradi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  v_from := app.fin_gl_close_month(v_m);
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  begin v_dry := coalesce((p ->> 'dryRun')::boolean, false); exception when others then v_dry := false; end;
  if v_to >= app.fin_today() then
    raise exception 'Oy hali tugamagan — yopilmaydi' using errcode = '22023', hint = 'fin:gl_close_month';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_close'));
  perform pg_advisory_xact_lock(hashtext('iqror_gl_sync'));
  if app.fin_gl_close_pstat(v_m) = 'locked' then
    raise exception 'Oy % qulflangan — avval Direktor qayta ochadi', v_m using errcode = '42501', hint = 'fin:gl_period_locked';
  end if;
  if v_from > date_trunc('month', v_start)::date and app.fin_gl_close_pstat(to_char(v_from - interval '1 month', 'YYYY-MM')) <> 'locked' then
    raise exception 'Avval oldingi oyni (%) yopib qulflang', to_char(v_from - interval '1 month', 'YYYY-MM') using errcode = '22023', hint = 'fin:gl_close_order';
  end if;
  if v_dry then
    v_res := app.fin_gl_close_diff(v_m, false, v_uid);
    return jsonb_build_object('ok', true, 'dry', true, 'period', v_m) || v_res;
  end if;
  v_mc1 := app.fin_gl_close_mc1(v_m);
  if exists (select 1 from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error' and i ->> 'gate' = 'run') then
    raise exception 'MC-1: to''liqlik tekshiruvida xatolar bor — avval tuzating'
      using errcode = '22023', hint = 'fin:gl_close_not_ready',
            detail = (select string_agg(i ->> 'code', ', ') from jsonb_array_elements(v_mc1) i where i ->> 'level' = 'error' and i ->> 'gate' = 'run');
  end if;
  v_res := app.fin_gl_close_diff(v_m, true, v_uid);
  v_prev := current_setting('iqror.gl_close_rpc', true);
  perform set_config('iqror.gl_close_rpc', '1', true);
  insert into public.gl_month_closes as c (id, "lastRunAt", "lastRunBy", "lastRunByName", "lastResult", rev, "updatedAt")
  values (v_m, now(), v_uid, case when v_uid is null then '' else app.fin_exp_who(v_uid) end,
          jsonb_build_object('posted', v_res -> 'posted', 'reversed', v_res -> 'reversed', 'unchanged', v_res -> 'unchanged', 'result', v_res -> 'result'),
          1, now())
  on conflict (id) do update set "lastRunAt" = excluded."lastRunAt", "lastRunBy" = excluded."lastRunBy", "lastRunByName" = excluded."lastRunByName",
    "lastResult" = excluded."lastResult", rev = c.rev + 1, "updatedAt" = now();
  perform set_config('iqror.gl_close_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'dry', false, 'period', v_m) || v_res;
end $$;
revoke all on function public.fin_gl_close_run(jsonb) from public, anon;
grant execute on function public.fin_gl_close_run(jsonb) to authenticated;

-- MC-13. Oy qulfi (F4.1 dagi fin_gl_period_lock — qayta belgilandi): FAQAT Direktor. Qulflash — oy tugagan, oldingi oy qulflangan va oy
--   yopilgan (app.fin_gl_close_ready). Qayta ochish — sabab bilan va keyingi oy ochiq bo'lsa; oyning buxgalter tasdiqlari bekor
--   qilinadi — qayta qulflashdan oldin yangidan tasdiqlanadi (audit 2026-12-17, R6-1).
create or replace function public.fin_gl_period_lock(p_period text, p_lock boolean, p_note text default '') returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_id text := btrim(coalesce(p_period, '')); v_note text := left(btrim(coalesce(p_note, '')), 300);
  v_d date; v_start date := app.fin_gl_start(); v_cur text; v_prev text; v_next text; v_prev_rpc text; v_ready jsonb; v_prev_close text;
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
  perform pg_advisory_xact_lock(hashtext('iqror_gl_close'));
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
    v_ready := app.fin_gl_close_ready(v_id);
    if not (v_ready ->> 'ready')::boolean then
      raise exception 'Oy % yopilmagan — qulflanmaydi: %', v_id, (select string_agg(x #>> '{}', ', ') from jsonb_array_elements(v_ready -> 'reasons') x)
        using errcode = '22023', hint = 'fin:gl_close_not_ready';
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
    -- Audit 2026-12-17 (R6-1): qayta ochilgan oyga keyin nima yozilishi (kechikkan hujjat, qo'lda yozuv) noma'lum — birinchi yopishdagi
    --   buxgalter tasdiqlari (MC-1, MC-3, MC-4, MC-5, MC-12) bekor qilinadi: qayta qulflashdan oldin oy yangidan tekshirilib tasdiqlanadi
    --   (avval eski tasdiqlar bilan qayta qulflash hech narsa bilan to'xtamasdi). O'zgarishlar tarixida qoladi (chlog: confirms).
    v_prev_close := current_setting('iqror.gl_close_rpc', true);
    perform set_config('iqror.gl_close_rpc', '1', true);
    update public.gl_month_closes c set confirms = '{}'::jsonb, rev = c.rev + 1, "updatedAt" = now()
     where c.id = v_id and c.confirms <> '{}'::jsonb;
    perform set_config('iqror.gl_close_rpc', coalesce(v_prev_close, ''), true);
  end if;
  perform set_config('iqror.gl_rpc', coalesce(v_prev_rpc, ''), true);
  return jsonb_build_object('ok', true, 'period', v_id, 'status', case when p_lock then 'locked' else 'open' end, 'changed', true);
end $$;
revoke all on function public.fin_gl_period_lock(text, boolean, text) from public, anon;
grant execute on function public.fin_gl_period_lock(text, boolean, text) to authenticated;

notify pgrst, 'reload schema';
