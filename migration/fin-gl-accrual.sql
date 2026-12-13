\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-accrual.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F5.3 (reliz 48): HISOBLASH ASOSIDAGI MATRITSA — statiya × oy, bosh kitobdan (RP-19).
--   Reja: «Hisoblash asosidagi matritsa»; qabul mezoni: «= 2-shakl 270». RP-09 (fin_matrix) — kassa / to'lov asosida; bu — hisoblash
--   asosida: daromad va xarajat bosh kitobga tushgan oyda (to'langan oyda emas).
--
--   Manba: 9xxx hisoblari qatorlari (2-shakl satriga tushadiganlari — app.fin_gl_f2_line), oy yopishning natija yozuvlarisiz (MC-8 … MC-11 va
--   ularning stornolari) — 2-shakl bilan aynan bir xil filtr. Har qator statiyasi bo'yicha (9xxx da statiya majburiy; oy yopish yozuvlarida
--   bo'lmasligi mumkin — «statiyasiz» qatori). Bo'lim — 2-shakl satri: daromad (010, 090, 120 … 160, 230) Kt − Dt, xarajat (qolgani) Dt − Kt.
--   Natija = daromad − xarajat; har oy va yil boshidan jami 2-shakl 270 bilan solishtiriladi (tekshiruv).
--
--   RPC: fin_gl_accrual({period: 'YYYY-MM'}) — o'qish (Direktor, Moliya menejeri, buxgalter: app.fin_gl_reader()). Ustunlar — hisobot yili
--   oylari (bosh kitob boshlangan oydan) shu oygacha. Bo'sh — o'tgan oy. Faqat yig'ma, ism yo'q.
-- =====================================================================================================================

-- 2-shakl satri daromad bo'limimi (Kt − Dt)
create or replace function app.fin_gl_f2_income(p_line text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(p_line in ('010', '090', '120', '130', '140', '150', '160', '230'), false)
$$;
revoke all on function app.fin_gl_f2_income(text) from public, anon, authenticated;

-- 2-shakl 270 [p_from, p_to] — fin_gl_forms bilan bir xil hisob
create or replace function app.fin_gl_f2_270(p_from date, p_to date) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select (x ->> 'value')::numeric from jsonb_array_elements(app.fin_gl_form_fill(2, app.fin_gl_f2_vals(p_from, p_to))) x
   where x ->> 'code' = '270'
$$;
revoke all on function app.fin_gl_f2_270(date, date) from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function public.fin_gl_accrual(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_today date := app.fin_today(); v_start date := app.fin_gl_start(); v_m text; v_from date; v_to date; v_y0 date;
  v_months jsonb; v_rows jsonb; v_tot jsonb; v_f270 jsonb; v_ytd numeric; v_res numeric; v_mdiff jsonb; v_open jsonb; v_na numeric; v_ok boolean;
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: hisoblash matritsasini Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is not null and jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if exists (select 1 from jsonb_object_keys(coalesce(p, '{}'::jsonb)) k where k <> 'period') then
    raise exception 'Noma''lum parametr (faqat period)' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_m := nullif(btrim(coalesce(p ->> 'period', '')), '');
  if v_m is null then
    v_from := greatest((date_trunc('month', v_today) - interval '1 month')::date, date_trunc('month', v_start)::date);
    if v_from > v_today then
      return jsonb_build_object('notStarted', true, 'glStart', v_start, 'today', v_today, 'period', to_char(v_from, 'YYYY-MM'));
    end if;
    v_m := to_char(v_from, 'YYYY-MM');
  end if;
  if v_m !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Davr noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v_to := ((v_m || '-01')::date + interval '1 month' - interval '1 day')::date;
  if (v_m || '-01')::date > v_today then
    raise exception 'Kelajak davri uchun hisobot yo''q' using errcode = '22023', hint = 'fin:gl_future';
  end if;
  if v_to < v_start then
    raise exception 'Bosh kitob % dan boshlangan — undan oldingi davr uchun hisobot yo''q', to_char(v_start, 'DD.MM.YYYY')
      using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v_y0 := date_trunc('year', v_to)::date;
  v_from := greatest(v_y0, v_start);

  select jsonb_agg(to_char(g, 'YYYY-MM') order by g) into v_months
    from generate_series(date_trunc('month', v_from), date_trunc('month', v_to), interval '1 month') g;

  -- qatorlar: bo'lim × statiya × oy
  with l as (
    select case when app.fin_gl_f2_income(app.fin_gl_f2_line(gl.account)) then 'inc' else 'exp' end as sec,
           gl."articleId" as aid, to_char(e.day, 'YYYY-MM') as m, app.fin_gl_f2_line(gl.account) as line,
           case when app.fin_gl_f2_income(app.fin_gl_f2_line(gl.account)) then gl.credit - gl.debit else gl.debit - gl.credit end as v
      from public.gl_lines gl join public.gl_entries e on e.id = gl."entryId"
     where e.day between v_from and v_to and app.fin_gl_f2_line(gl.account) is not null
       and not (e."sourceType" = 'gl_close' and e."sourceKind" ~ '^mc(08|09|10|11y?)_')
  ), r as (
    select sec, aid, jsonb_object_agg(m, s) as mon, sum(s) as total,
           (select jsonb_agg(distinct x.line order by x.line) from l x where x.sec = g.sec and x.aid is not distinct from g.aid) as lines
      from (select sec, aid, m, sum(v) as s from l group by 1, 2, 3) g
     group by sec, aid
  )
  select coalesce(jsonb_agg(jsonb_build_object('section', r.sec, 'articleId', r.aid,
            'name', coalesce(f."nameUz", 'Statiyasiz (oy yopish yozuvlari)'), 'lines', r.lines, 'months', r.mon, 'total', r.total)
            order by r.sec desc, r.aid nulls last), '[]'::jsonb)
    into v_rows
    from r left join public.fin_articles f on f.id = r.aid;

  -- jamlar: daromad, xarajat, natija (oy bo'yicha va yil boshidan)
  select jsonb_build_object(
           'inc', jsonb_build_object('months', coalesce((select jsonb_object_agg(m, s) from (select k as m, sum((x -> 'months' ->> k)::numeric) as s
                     from jsonb_array_elements(v_rows) x, jsonb_object_keys(x -> 'months') k where x ->> 'section' = 'inc' group by 1) a), '{}'::jsonb),
                                     'total', coalesce((select sum((x ->> 'total')::numeric) from jsonb_array_elements(v_rows) x where x ->> 'section' = 'inc'), 0)),
           'exp', jsonb_build_object('months', coalesce((select jsonb_object_agg(m, s) from (select k as m, sum((x -> 'months' ->> k)::numeric) as s
                     from jsonb_array_elements(v_rows) x, jsonb_object_keys(x -> 'months') k where x ->> 'section' = 'exp' group by 1) a), '{}'::jsonb),
                                     'total', coalesce((select sum((x ->> 'total')::numeric) from jsonb_array_elements(v_rows) x where x ->> 'section' = 'exp'), 0)))
    into v_tot;
  v_tot := v_tot || jsonb_build_object('result', jsonb_build_object(
      'months', (select jsonb_object_agg(m, coalesce((v_tot #>> array['inc', 'months', m])::numeric, 0) - coalesce((v_tot #>> array['exp', 'months', m])::numeric, 0))
                   from jsonb_array_elements_text(v_months) m),
      'total', (v_tot #>> '{inc,total}')::numeric - (v_tot #>> '{exp,total}')::numeric));

  -- 2-shakl 270: har oy va yil boshidan
  select jsonb_object_agg(m, app.fin_gl_f2_270((m || '-01')::date, ((m || '-01')::date + interval '1 month' - interval '1 day')::date))
    into v_f270 from jsonb_array_elements_text(v_months) m;
  v_ytd := app.fin_gl_f2_270(v_from, v_to);
  v_res := (v_tot #>> '{result,total}')::numeric;
  select coalesce(jsonb_agg(jsonb_build_object('month', m, 'matrix', (v_tot #>> array['result', 'months', m])::numeric,
                                               'f270', (v_f270 ->> m)::numeric,
                                               'diff', (v_tot #>> array['result', 'months', m])::numeric - (v_f270 ->> m)::numeric) order by m), '[]'::jsonb)
    into v_mdiff
    from jsonb_array_elements_text(v_months) m
   where (v_tot #>> array['result', 'months', m])::numeric <> (v_f270 ->> m)::numeric;
  select coalesce(sum((x ->> 'total')::numeric * case x ->> 'section' when 'inc' then 1 else -1 end), 0) into v_na
    from jsonb_array_elements(v_rows) x where x ->> 'articleId' is null;
  select coalesce(jsonb_agg(to_char(g, 'YYYY-MM') order by g), '[]'::jsonb) into v_open
    from generate_series(date_trunc('month', v_from), date_trunc('month', v_to), interval '1 month') g
   where not exists (select 1 from public.gl_periods x where x.id = to_char(g, 'YYYY-MM') and x.status = 'locked');

  v_ok := v_res = v_ytd and jsonb_array_length(v_mdiff) = 0;
  return jsonb_build_object(
    'period', v_m, 'from', v_from, 'to', v_to, 'yearStart', v_y0, 'today', v_today, 'glStart', v_start,
    'months', v_months, 'rows', v_rows, 'totals', v_tot, 'f270', jsonb_build_object('months', v_f270, 'total', v_ytd),
    'checks', jsonb_build_object('ok', v_ok, 'matrix', v_res, 'f270', v_ytd, 'diff', v_res - v_ytd, 'monthDiffs', v_mdiff,
                                 'noArticle', v_na, 'openMonths', v_open),
    'status', case when not v_ok then 'error' when jsonb_array_length(v_open) > 0 then 'draft' else 'ok' end);
end $$;
revoke all on function public.fin_gl_accrual(jsonb) from public, anon;
grant execute on function public.fin_gl_accrual(jsonb) to authenticated;
