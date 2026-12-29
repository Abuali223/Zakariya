\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: dash-totals.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- dash-totals.sql — Direktor bosh sahifasi («Statistika») moliya jamlari serverda (R10-8, audit 2026-12-17).
--   Avval admin.html dashFinData har ochilishda invoices va payments jadvallarining BUTUN tarixini sahifalab yuklardi (1000 tadan,
--   ketma-ket: 30 ming faktura / 57 ming to'lovda ~90 so'rov, ~50 MB) — faqat 6 oylik yig'im, joriy oy qarzi, qarz yoshi va joriy oy
--   to'lov usullarini hisoblash uchun. public.dash_fin_totals shu jamlarni BITTA so'rovda qaytaradi; hisob-kitob admin.html dagi eski
--   (zaxira) yo'l bilan AYNAN bir xil — paidAmt, monthColl, joriy oy qarzi va hisoblangani, debtAgingCalc (invOverdue — 10-sana qoidasi),
--   cashByMethod (app.pay_was_receipt / app.pay_rday / provayder qaytarishi — test-fin-parity.cjs bilan tasdiqlangan ta'rif). Solishtiruv
--   sinovi: migration/test-dash-totals.cjs (eski JS hisobi = shu funksiya, tasodifiy va chegaraviy qatorlarda).
--   Ruxsat: faqat Direktor (app.is_admin) — bosh sahifa faqat Direktorga ochiq va u invoices / payments ni to'liq o'qiydi (RLS); boshqa
--   rol va anon chaqira olmaydi (42501). Funksiya yo'q bo'lsa (eski baza) sahifa avvalgi to'liq yuklashga qaytadi.
--   p_cur — joriy oy ('YYYY-MM', brauzer curMonth), p_months — oqim oylari (6 ta), p_today — Toshkent kuni ('YYYY-MM-DD'; qarz yoshi va
--   «bugun tushdi» shundan). Satr solishtiruvlari — JS kabi bayt tartibida (collate "C").
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
-- =====================================================================
create or replace function public.dash_fin_totals(p_cur text, p_months text[], p_today text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_day date; v_from date; v_to date; v_lo date; v_hi date; v_tcur text; v_tday int; r jsonb;
begin
  if not app.is_admin() then
    raise exception 'Ruxsat yo''q: bosh sahifa moliya jamlari faqat Direktor uchun' using errcode = '42501';
  end if;
  if coalesce(p_cur, '') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' or coalesce(p_today, '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
     or p_months is null or cardinality(p_months) > 24 then
    raise exception 'Noto''g''ri parametr (oy YYYY-MM, kun YYYY-MM-DD, ko''pi bilan 24 oy)' using errcode = '22023';
  end if;
  begin v_day := p_today::date; exception when others then raise exception 'Noto''g''ri kun: %', p_today using errcode = '22023'; end;
  v_from := (p_cur || '-01')::date;
  v_to := (v_from + interval '1 month')::date - 1;                   -- monthBounds(cur)
  v_lo := least(v_from, v_day); v_hi := greatest(v_to, v_day);       -- to'lovlar oynasi: joriy oy va bugun
  v_tcur := left(p_today, 7); v_tday := substr(p_today, 9, 2)::int;  -- debtAgingCalc: cur = today.slice(0,7)

  with inv as (
    -- JS: Number(x)||0 — null va NaN -> 0; paidAmt: 'paid' — to'liq summa, bekor / qaytarilgan — 0, aks holda paidAmount
    select i.month, coalesce(i.status, '') as st,
           coalesce(nullif(i."studentId", ''), i.id) as sid,
           case when i.amount is null or i.amount = 'NaN'::numeric then 0 else i.amount end as amt,
           case when coalesce(i.status, '') = 'paid' then (case when i.amount is null or i.amount = 'NaN'::numeric then 0 else i.amount end)
                when coalesce(i.status, '') in ('reversed', 'canceled') then 0
                when i."paidAmount" is null or i."paidAmount" = 'NaN'::numeric then 0 else i."paidAmount" end as paid
      from public.invoices i),
  ag as (
    -- debtAgingCalc: oyi bor, bekor / qaytarilgan emas, qoldig'i > 0; m = month.slice(0,7); sid = studentId || id
    select inv.sid, left(inv.month, 7) as m, greatest(0, inv.amt - inv.paid) as rem
      from inv where coalesce(inv.month, '') <> '' and inv.st not in ('canceled', 'reversed') and inv.amt - inv.paid > 0),
  ag2 as (
    -- invOverdue: to'g'ri oy va (oldingi oy yoki shu oy 10-sanadan keyin); aks holda m <= cur bo'lsa — «muddati kelmagan» (m0)
    select ag.*, (ag.m ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
                  and (ag.m collate "C" < v_tcur collate "C" or (ag.m = v_tcur and v_tday > 10))) as od
      from ag),
  per as (select ag2.sid, count(distinct ag2.m) as n, sum(ag2.rem) as s from ag2 where ag2.od group by ag2.sid),
  bk as (select case when per.n = 1 then 'm1' when per.n = 2 then 'm2' else 'm3' end as k, per.sid, per.s from per),
  rc as (
    -- cashByMethod: tushum o'z kassa kunida (app.pay_rday), provayder qaytarishi — qaytarilgan kunida manfiy; kalit — provider || ''
    select p.id, coalesce(p.provider, '') as k, p.amount as a, app.pay_rday(p."createdAt", p."receivedAt", p.raw) as d
      from public.payments p
     where coalesce(p."receivedAt", p."createdAt") >= (v_lo::timestamp at time zone 'Asia/Tashkent')
       and coalesce(p."receivedAt", p."createdAt") < ((v_hi + 32)::timestamp at time zone 'Asia/Tashkent')
       and app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt")
    union all
    select p.id, coalesce(p.provider, ''), -p.amount, (p."reversedAt" at time zone 'Asia/Tashkent')::date
      from public.payments p
     where p."reversedAt" >= (v_lo::timestamp at time zone 'Asia/Tashkent')
       and p."reversedAt" < ((v_hi + 1)::timestamp at time zone 'Asia/Tashkent')
       and coalesce(p.status, '') = 'reversed'
       and app.counts_as_receipt(p.id, 'applied', p.provider, p.amount))
  select jsonb_build_object(
    -- monthColl(k): shu oy fakturalarining to'langan qismi
    'coll', (select coalesce(jsonb_object_agg(m.k, coalesce((select sum(inv.paid) from inv where inv.month = m.k), 0)), '{}'::jsonb)
               from (select distinct x.k from unnest(p_months) x(k) where x.k is not null) m),
    'billed', (select coalesce(sum(inv.amt), 0) from inv where inv.month = p_cur and inv.st not in ('canceled', 'reversed')),
    'debt', (select coalesce(sum(greatest(0, inv.amt - inv.paid)), 0) from inv where inv.month = p_cur and inv.st not in ('canceled', 'reversed')),
    'aging', jsonb_build_object(
       'm0', (select jsonb_build_object('sum', coalesce(sum(ag2.rem), 0), 'ids', coalesce(jsonb_agg(distinct ag2.sid), '[]'::jsonb))
                from ag2 where not ag2.od and ag2.m collate "C" <= v_tcur collate "C"),
       'm1', (select jsonb_build_object('sum', coalesce(sum(bk.s), 0), 'ids', coalesce(jsonb_agg(bk.sid order by bk.sid), '[]'::jsonb)) from bk where bk.k = 'm1'),
       'm2', (select jsonb_build_object('sum', coalesce(sum(bk.s), 0), 'ids', coalesce(jsonb_agg(bk.sid order by bk.sid), '[]'::jsonb)) from bk where bk.k = 'm2'),
       'm3', (select jsonb_build_object('sum', coalesce(sum(bk.s), 0), 'ids', coalesce(jsonb_agg(bk.sid order by bk.sid), '[]'::jsonb)) from bk where bk.k = 'm3')),
    -- joriy oy to'lov usullari: [usul, summa] — birinchi uchragan to'lov (id tartibi) bo'yicha, JS obyektidagi kalit tartibi kabi
    'pm', (select coalesce(jsonb_agg(jsonb_build_array(x.k, x.s) order by x.f), '[]'::jsonb)
             from (select rc.k, sum(rc.a) as s, min(rc.id) as f from rc where rc.d between v_from and v_to group by rc.k) x),
    'today', (select coalesce(sum(rc.a), 0) from rc where rc.d = v_day),
    -- provayder qaytargan, o'quvchi hisobi hali qo'lda tuzatilmagan to'lovlar (To'lovlar -> «qo'lda qaytariladigan») — bosh sahifadagi eslatma uchun
    'mrev', (select jsonb_build_object('n', count(*), 'sum', coalesce(sum(p.amount), 0)) from public.payments p
              where p.status = 'reversed' and p.raw ->> 'needsManualReverse' = 'true' and coalesce(p.raw ->> 'manualReverseDone', '') <> 'true'))
  into r;
  return r;
end $$;
revoke all on function public.dash_fin_totals(text, text[], text) from public, anon;
grant execute on function public.dash_fin_totals(text, text[], text) to authenticated;

-- fin_rows_lite — Moliya, Buxgalteriya, Arxiv (qarz) va Moliya tekshiruvi ekranlari uchun faktura / to'lov qatorlari YENGIL shaklda: faqat shu
--   ekranlar ishlatadigan ustunlar, hammasi bitta javobda. Avval har ochilishda butun jadvallar barcha ustunlari bilan 1000 tadan sahifalab
--   yuklanardi. Hisob-kitob sahifada avvalgidek qoladi (raqamlar o'zgarmaydi) — faqat yuklash yengillashadi. Buxgalter invoices_acc /
--   payments_acc ko'rinishlarini beradi (fin-rights.sql): payerName ularda yo'q — null.
--   Ruxsat — jadvalni o'qiy oladigan xodimlar; qatorlar chaqiruvchining o'z huquqi bilan (security invoker): RLS aynan jadvalni o'qigandagidek. Funksiya yo'q bo'lsa sahifa eski yo'l bilan yuklaydi.
--   Javob: { cols: [...], rows: [[...], ...] } — id tartibida; ustun nomi bir marta (hajm ~4 baravar kam).
create or replace function public.fin_rows_lite(p_table text) returns json
language plpgsql stable security invoker set search_path = public, app, pg_temp as $$
declare r json; v_acc boolean := app.is_accountant();
begin
  -- moliya xodimlari — ikkalasi; O'IBDO' va qabulxona — faqat faktura (Arxivdagi qarz ustuni). Qolganlarga bo'sh ro'yxat emas, aniq rad.
  if not (app.is_admin() or app.is_finance() or app.is_cashier() or v_acc
          or (coalesce(p_table, '') = 'invoices' and (app.is_zavuch() or app.is_reception()))) then
    raise exception 'Ruxsat yo''q' using errcode = '42501';
  end if;
  if p_table = 'invoices' then
    execute format($q$select coalesce(json_agg(json_build_array(i.id, i."studentId", i."studentName", i."classKey", i.month, i.amount, i."paidAmount", i.status) order by i.id), '[]'::json)
                        from public.%I i$q$, case when v_acc then 'invoices_acc' else 'invoices' end) into r;
    return json_build_object('cols', json_build_array('id', 'studentId', 'studentName', 'classKey', 'month', 'amount', 'paidAmount', 'status'), 'rows', r);
  elsif p_table = 'payments' then
    -- raw: faqat to'lov kuni qoidasi (payDay / app.pay_rday) o'qiydigan ikki kalit va faqat qo'lda kiritilgan to'lovda
    execute format($q$select coalesce(json_agg(json_build_array(p.id, p."studentId", p.provider, p.amount, p.status, p."createdAt", p."receivedAt", p."reversedAt", %s,
                                      case when p.raw ? 'manual' then jsonb_build_object('manual', p.raw -> 'manual', 'date', p.raw -> 'date') end) order by p.id), '[]'::json)
                        from public.%I p$q$, case when v_acc then 'null::text' else 'p."payerName"' end, case when v_acc then 'payments_acc' else 'payments' end) into r;
    return json_build_object('cols', json_build_array('id', 'studentId', 'provider', 'amount', 'status', 'createdAt', 'receivedAt', 'reversedAt', 'payerName', 'raw'), 'rows', r);
  end if;
  raise exception 'Noto''g''ri jadval' using errcode = '22023';
end $$;
revoke all on function public.fin_rows_lite(text) from public, anon;
grant execute on function public.fin_rows_lite(text) to authenticated;

notify pgrst, 'reload schema';
