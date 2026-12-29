\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-control.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F5.5 (reliz 50): NAZORAT HISOBOTLARI (RP-21). Reja: «Nazorat hisobotlari»; qabul mezoni: «MC-13 dan oldin» — butunlik xatosi bo'lsa
--   oy qulflanmaydi (MC-1 «control» bandi, app.fin_gl_close_ready sababi «control»); ogohlantirishlar MC-1 da ko'rinadi, qulfni to'xtatmaydi.
-- =====================================================================================================================

-- Bitta oy bo'yicha nazorat hisobotlari (bosh kitob boshlangan oydan; o'qish — Direktor, Moliya menejeri, buxgalter):
--   1) Butunlik (xato bo'lsa — oy qulflanmaydi, MC-1 «control» bandi): aylanma Dt = Kt (oy va boshidan; balansdan tashqari BT qatorlarsiz —
--      audit 2026-12-15); 1-shakl 400 = 780, 0000 qoldig'i,
--      xaritasiz hisob (fin_gl_forms); 4-shakl 230 + 220 + 221 = 240, CF belgisiz pul qatorlari, ichki o'tkazmalar sof 0 (fin_gl_cf);
--      hisoblash matritsasi = 2-shakl 270 (fin_gl_accrual). 9xxx oy oxirida 0 — oy yopilgan / qulflangan bo'lsa (yopilmaganda — ma'lumot;
--      qulf sharti app.fin_gl_close_ready da avvaldan bor).
--   2) Qoldiqlar (ogohlantirish): tabiatiga teskari qoldiq (A — kredit, P — debet, KA — debet; 9xxx, balansdan tashqari va 0000 dan
--      tashqari); 6390 aniqlanmagan to'lovlar; 5910 qarorsiz kamomad; 4230 hisobdor qoldig'i 30 kundan ortiq harakatsiz.
--   3) Ko'rib chiqish: qo'lda yozuvlar, storno / teskari yozuvlar (ma'lumot); kech kiritilgan yozuvlar — oy kunlik, lekin oy tugaganidan
--      5 kundan keyin yozilgan (ogohlantirish; oy yopish va boshlang'ich qoldiq yozuvlaridan tashqari); eng katta 10 yozuv (ma'lumot).
--   Ismlar (4230 hisobdorlari) — faqat Direktorga (FD-28), boshqalarga ID. Ro'yxatlardagi yozuv asosi — app.fin_gl_rep_basis
--   (audit 2026-12-15: avtomatik yozuv asosi Direktor bo'lmaganga ismsiz, jurnal / kartochka / eksport kabi).
-- RPC: fin_gl_control({period: 'YYYY-MM'}) — bo'sh: o'tgan oy (bosh kitob boshlanmagan bo'lsa — notStarted).

create or replace function app.fin_gl_ctl_calc(p_m text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_from date := app.fin_gl_close_month(p_m); v_to date; v_st text := app.fin_gl_close_pstat(p_m); v_items jsonb := '[]'::jsonb;
  v_x jsonb; v_y jsonb; v_n int; v_s numeric; v_a numeric; v_b numeric; v_rows jsonb; v_lvl text; v_late date;
  v_dir boolean := app.is_admin();   -- audit 2026-12-15 (A8-F3): asos ismi faqat Direktorga (FD-28)
begin
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  v_late := v_to + 5;

  -- 1) butunlik
  -- audit 2026-12-15 (A8-F2): balansdan tashqari (BT: 001/006/007/014) qatorlar bir tomonlama — yozuv ularsiz balanslanadi
  --   (app.fin_gl_check), shuning uchun Dt = Kt tekshiruviga kirmaydi (aks holda bitta 007 qatori ham har oy qulfini to'sardi)
  select coalesce(sum(l.debit) filter (where e.day between v_from and v_to), 0) - coalesce(sum(l.credit) filter (where e.day between v_from and v_to), 0),
         coalesce(sum(l.debit - l.credit), 0)
    into v_a, v_b
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" join public.gl_accounts a on a.code = l.account
   where e.day <= v_to and a.kind <> 'BT';
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'tb', 'group', 'integrity', 'month', v_a, 'total', v_b,
    'n', (v_a <> 0)::int + (v_b <> 0)::int, 'level', case when v_a = 0 and v_b = 0 then 'ok' else 'error' end));

  v_x := public.fin_gl_forms(jsonb_build_object('period', p_m)) -> 'checks';
  v_n := (not coalesce((v_x #>> '{balance,ok}')::boolean, false))::int + (not coalesce((v_x #>> '{tech0000,ok}')::boolean, false))::int
         + jsonb_array_length(coalesce(v_x -> 'unmapped', '[]'::jsonb));
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'forms', 'group', 'integrity', 'n', v_n,
    'diff', v_x #> '{balance,diff}', 'diffStart', v_x #> '{balance,diffStart}', 'tech0000', v_x #> '{tech0000,end}', 'unmapped', v_x -> 'unmapped',
    'level', case when v_n = 0 then 'ok' else 'error' end));

  v_x := public.fin_gl_cf(jsonb_build_object('period', p_m)) -> 'checks';
  v_n := (not coalesce((v_x #>> '{cash,ok}')::boolean, false))::int + jsonb_array_length(coalesce(v_x -> 'unmapped', '[]'::jsonb))
         + (coalesce((v_x #>> '{internal,net}')::numeric, 0) <> 0)::int;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'cf', 'group', 'integrity', 'n', v_n,
    'diff', v_x #> '{cash,diff}', 'unmapped', jsonb_array_length(coalesce(v_x -> 'unmapped', '[]'::jsonb)), 'internalNet', v_x #> '{internal,net}',
    'level', case when v_n = 0 then 'ok' else 'error' end));

  v_x := public.fin_gl_accrual(jsonb_build_object('period', p_m)) -> 'checks';
  v_n := (not coalesce((v_x ->> 'ok')::boolean, false))::int;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'accrual', 'group', 'integrity', 'n', v_n,
    'diff', v_x -> 'diff', 'noArticle', v_x -> 'noArticle', 'level', case when v_n = 0 then 'ok' else 'error' end));

  v_y := app.fin_gl_close_tbal(v_to);
  v_n := jsonb_array_length(v_y);
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'nine', 'group', 'integrity', 'n', v_n, 'rows', v_y, 'status', v_st,
    'level', case when v_n = 0 then 'ok' when v_st = 'locked' then 'error' when exists (select 1 from public.gl_month_closes c where c.id = p_m and c."lastRunAt" is not null)
                  then 'warn' else 'info' end));

  -- 2) qoldiqlar
  select count(*), coalesce(jsonb_agg(jsonb_build_object('account', z.code, 'name', z.nm, 'kind', z.kind, 'balance', z.b) order by z.code), '[]'::jsonb)
    into v_n, v_rows
    from (select a.code, a."nameUz" as nm, a.kind, sum(l.debit - l.credit) as b
            from public.gl_lines l join public.gl_entries e on e.id = l."entryId" join public.gl_accounts a on a.code = l.account
           where e.day <= v_to and a.kind in ('A', 'P', 'KA')
           group by 1, 2, 3
          having (a.kind = 'A' and sum(l.debit - l.credit) < 0) or (a.kind in ('P', 'KA') and sum(l.debit - l.credit) > 0)) z;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'abnormal', 'group', 'balances', 'n', v_n, 'rows', v_rows,
    'level', case when v_n = 0 then 'ok' else 'warn' end));

  select coalesce(sum(l.credit - l.debit), 0) into v_s
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" where e.day <= v_to and l.account = '6390';
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'acc6390', 'group', 'balances', 'sum', v_s, 'n', (v_s <> 0)::int,
    'level', case when v_s = 0 then 'ok' else 'warn' end));

  select coalesce(sum(l.debit - l.credit), 0) into v_s
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" where e.day <= v_to and l.account = '5910';
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'acc5910', 'group', 'balances', 'sum', v_s, 'n', (v_s <> 0)::int,
    'level', case when v_s = 0 then 'ok' else 'warn' end));

  select count(*), coalesce(sum(z.b), 0),
         coalesce(jsonb_agg(jsonb_build_object('key', z.k, 'balance', z.b, 'lastDay', z.d, 'days', v_to - z.d) order by z.d, z.k) filter (where z.rn <= 100), '[]'::jsonb)
    into v_n, v_s, v_rows
    from (select y.*, row_number() over (order by y.d, y.k) as rn
            from (select coalesce(nullif(l.analytics ->> 'E', ''), '—') as k, sum(l.debit - l.credit) as b, max(e.day) as d
                    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
                   where e.day <= v_to and l.account = '4230' group by 1) y
           where y.b > 0 and y.d < v_to - 30) z;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'adv4230', 'group', 'balances', 'n', v_n, 'sum', v_s, 'rows', v_rows,
    'level', case when v_n = 0 then 'ok' else 'warn' end));

  -- 3) ko'rib chiqish
  -- audit 2026-12-15 (A8-F3): asos — app.fin_gl_rep_basis (jurnal / kartochka / eksport qoidasi): avtomatik yozuv (va uning stornosi)
  --   asosida o'quvchi / to'lovchi / kontragent ismi bo'ladi — Direktor bo'lmaganga manba turi va ID; qo'lda yozuv asosi o'zgarmaydi
  select count(*), coalesce(sum(e.amount), 0),
         coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'no', e.no, 'day', e.day, 'basis', app.fin_gl_rep_basis(e.g, v_dir) ->> 'basis',
                                               'amount', e.amount, 'by', e."createdByName")
                            order by e.day, e.no) filter (where e.rn <= 200), '[]'::jsonb)
    into v_n, v_s, v_rows
    from (select x.*, x as g, row_number() over (order by x.day, x.no) as rn from public.gl_entries x
           where x.day between v_from and v_to and x.kind = 'manual') e;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'manual', 'group', 'review', 'n', v_n, 'sum', v_s, 'rows', v_rows,
    'level', case when v_n = 0 then 'ok' else 'info' end));

  select count(*), coalesce(sum(e.amount), 0),
         coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'no', e.no, 'day', e.day, 'kind', e.kind, 'basis', app.fin_gl_rep_basis(e.g, v_dir) ->> 'basis',
                                               'amount', e.amount, 'of', (select r.no from public.gl_entries r where r.id = e."reversalOf")) order by e.day, e.no)
                  filter (where e.rn <= 100), '[]'::jsonb)
    into v_n, v_s, v_rows
    from (select x.*, x as g, row_number() over (order by x.day, x.no) as rn from public.gl_entries x
           where x.day between v_from and v_to and x.kind in ('storno', 'reverse')) e;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'storno', 'group', 'review', 'n', v_n, 'sum', v_s, 'rows', v_rows,
    'level', case when v_n = 0 then 'ok' else 'info' end));

  select count(*), coalesce(sum(e.amount), 0),
         coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'no', e.no, 'day', e.day, 'kind', e.kind, 'basis', app.fin_gl_rep_basis(e.g, v_dir) ->> 'basis',
                                               'amount', e.amount, 'createdDay', e.cd, 'by', e."createdByName") order by e.cd, e.no) filter (where e.rn <= 100), '[]'::jsonb)
    into v_n, v_s, v_rows
    from (select x.*, x as g, (x."createdAt" at time zone 'Asia/Tashkent')::date as cd,
                 row_number() over (order by x."createdAt", x.no) as rn
            from public.gl_entries x
           where x.day between v_from and v_to and x.kind not in ('close', 'opening')
             and (x."createdAt" at time zone 'Asia/Tashkent')::date > v_late) e;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'late', 'group', 'review', 'n', v_n, 'sum', v_s, 'rows', v_rows, 'after', v_late,
    'level', case when v_n = 0 then 'ok' else 'warn' end));

  select coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'no', z.no, 'day', z.day, 'kind', z.kind, 'basis', app.fin_gl_rep_basis(z.g, v_dir) ->> 'basis',
                                               'amount', z.amount)
                            order by z.amount desc, z.no), '[]'::jsonb) into v_rows
    from (select e.*, e as g from public.gl_entries e where e.day between v_from and v_to and e.kind not in ('close', 'opening')
           order by e.amount desc, e.no limit 10) z;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'big', 'group', 'review', 'n', jsonb_array_length(v_rows), 'rows', v_rows,
    'level', 'info'));

  -- provayder qaytargan, lekin o'quvchi hisobi hali qo'lda tuzatilmagan to'lovlar («To'lovlar» → qo'lda qaytariladiganlar): shu bo'lsa
  --   4010 − 6310 solishtiruvi mos kelmaydi va oy qulflanmaydi — sababi shu yerda ko'rinadi (ismsiz: to'lov kaliti, kun, summa)
  select count(*), coalesce(sum(z.amount), 0),
         coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'day', z.d, 'amount', z.amount) order by z.d, z.id) filter (where z.rn <= 100), '[]'::jsonb)
    into v_n, v_s, v_rows
    from (select y.*, row_number() over (order by y.d, y.id) as rn
            from (select p.id, p.amount, (coalesce(p."reversedAt", p."createdAt") at time zone 'Asia/Tashkent')::date as d
                    from public.payments p
                   where p.status = 'reversed' and p.raw ->> 'needsManualReverse' = 'true' and coalesce(p.raw ->> 'manualReverseDone', '') <> 'true') y
           where y.d <= v_to) z;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'mrev', 'group', 'review', 'n', v_n, 'sum', v_s, 'rows', v_rows,
    'level', case when v_n = 0 then 'ok' else 'warn' end));

  select count(*) filter (where x ->> 'level' = 'error'), count(*) filter (where x ->> 'level' = 'warn') into v_n, v_a
    from jsonb_array_elements(v_items) x;
  v_lvl := case when v_n > 0 then 'error' when v_a > 0 then 'warn' else 'ok' end;
  return jsonb_build_object('period', p_m, 'from', v_from, 'to', v_to, 'status', v_st, 'items', v_items,
                            'errors', v_n, 'warns', v_a::int, 'level', v_lvl);
end $$;
revoke all on function app.fin_gl_ctl_calc(text) from public, anon, authenticated;

-- MC-1 bandi (fin-gl-close.sql): butunlik xatolari soni — xato bo'lsa oy qulflanmaydi (yopishni ishga tushirishga to'sqinlik qilmaydi).
create or replace function app.fin_gl_ctl_mc1(p_m text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v jsonb := app.fin_gl_ctl_calc(p_m); v_err jsonb;
begin
  select coalesce(jsonb_agg(x ->> 'code'), '[]'::jsonb) into v_err
    from jsonb_array_elements(v -> 'items') x where x ->> 'level' = 'error' and x ->> 'group' = 'integrity' and x ->> 'code' <> 'nine';
  return jsonb_build_object('code', 'control', 'gate', 'lock', 'n', jsonb_array_length(v_err), 'failed', v_err, 'warns', v -> 'warns',
                            -- ogohlantirishlar MC-1 da to'sqinlik qilmaydi va daraja «ok» qoladi (soni — warns maydonida; to'liq ro'yxat — «Nazorat» hisobotida)
                            'level', case when jsonb_array_length(v_err) > 0 then 'error' else 'ok' end);
end $$;
revoke all on function app.fin_gl_ctl_mc1(text) from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function public.fin_gl_control(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_m text; v_from date; v_today date := app.fin_today(); v_start date := app.fin_gl_start(); v jsonb; v_an jsonb;
begin
  perform app.fin_gl_rep_rights();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_m := nullif(btrim(coalesce(p ->> 'period', '')), '');
  if v_m is null then
    v_from := greatest((date_trunc('month', v_today) - interval '1 month')::date, date_trunc('month', v_start)::date);
    if v_from > v_today then
      return jsonb_build_object('notStarted', true, 'glStart', v_start, 'today', v_today, 'period', to_char(v_from, 'YYYY-MM'));
    end if;
    v_m := to_char(v_from, 'YYYY-MM');
  end if;
  if v_m !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then raise exception 'Davr noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_period'; end if;
  if (v_m || '-01')::date > v_today then raise exception 'Kelajak davri uchun hisobot yo''q' using errcode = '22023', hint = 'fin:gl_future'; end if;
  if ((v_m || '-01')::date + interval '1 month' - interval '1 day')::date < v_start then
    raise exception 'Bosh kitob % dan boshlangan — undan oldingi davr uchun hisobot yo''q', to_char(v_start, 'DD.MM.YYYY')
      using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v := app.fin_gl_ctl_calc(v_m);
  select coalesce(jsonb_agg(jsonb_build_object('E', r ->> 'key')), '[]'::jsonb) into v_an
    from jsonb_array_elements(v -> 'items') x, jsonb_array_elements(coalesce(x -> 'rows', '[]'::jsonb)) r
   where x ->> 'code' = 'adv4230';
  return v || jsonb_build_object('today', v_today, 'glStart', v_start, 'masked', not app.is_admin(),
                                 'names', case when app.is_admin() then app.fin_gl_rep_names(v_an) end);
end $$;
revoke all on function public.fin_gl_control(jsonb) from public, anon;
grant execute on function public.fin_gl_control(jsonb) to authenticated;
