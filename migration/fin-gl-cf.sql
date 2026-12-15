\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-cf.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F5.2 (reliz 47): BHMS 9 PUL OQIMI (4-SHAKL «PUL OQIMLARI TO'G'RISIDA HISOBOT») STATIYALAR BO'YICHA — QORALAMA.
--   Reja: «BHMS 9 pul oqimi statiyalar bo'yicha»; qabul mezoni: «230 + 220 + 221 = 240». Statiyalar katalogidagi CF ustuni
--   (fin_articles."cfLine"): O — operatsion, I — investitsiya, F — moliyaviy, Tax — soliq bo'limi; raqam — 4-shakl satri;
--   «ichki» — pul hisoblari orasida (oqimga kirmaydi).
--
--   Hammasi bosh kitobdan: pul hisoblari — 50xx–57xx (1-shakl 320-satri bilan bir xil: 5010, 5020, 5110, 5210, 5530, 5710).
--   Har pul qatori (Dt − Kt: kirim +, chiqim −) o'z statiyasi bo'yicha (qatorda statiya bo'lmasa — yozuvning birinchi statiyali
--   qatori) 4-shakl satriga tushadi. Ikki variantli statiyalar yozuvning qarshi (pul bo'lmagan) hisobi bo'yicha ajratiladi:
--     I·060/070       — qarshi hisob 04xx / 0830 → 070 (nomoddiy aktiv), aks holda 060 (asosiy vosita);
--     I·090 / O·040   — qarshi hisob 4720 (xodimga qarz) → 090, aks holda 040;
--     F·130/120       — qarshi hisob 66xx (dividend) → 120, aks holda 130 (ustav hissasi);
--     F·110; 221      — qarshi hisob 9540 / 9620 (kurs farqi) → 221, aks holda 110 (foizlar);
--     ichki           — yozuvda 9540 / 9620 bo'lsa (valyuta ayirboshlash farqi) → 221, aks holda oqimga kirmaydi (sof 0 bo'lishi shart).
--   audit 2026-12-15 (A8-F1): pul qatorlari faqat «ichki» bo'lgan yozuvning sof qoldig'i (kanal hisob-kitobi PR-12: Dt 5110 sof [OP-03]
--     + Dt 9430 komissiya [EX-41] / Kt 5710 yalpi [OP-03] — sof = −komissiya) haqiqiy pul oqimi: u yozuvning statiyali, pul bo'lmagan
--     (balansdagi) qatorlariga o'z summasi bilan (Kt − Dt) o'sha statiya satriga o'tadi (EX-41 → 040), «ichki» dan shuncha ayiriladi.
--     Qarshi qatorda statiya bo'lmasa — qoldiq «ichki» da qoladi (sof 0 emas — xato, tushuntirilmagan).
--   Satr kodlari — reja katalogidagi raqamlar (O·010 … Tax·200); 4-shakl satrlari va nomlari QORALAMA, buxgalter hisob siyosati
--   to'plamida tasdiqlaydi (§1.4).
--
--   Davr — yil boshidan hisobot oyi oxirigacha (yig'ma, fin_gl_forms kabi). 230 — davr boshidagi pul (oldingi yozuvlar +
--   boshlang'ich qoldiq yozuvi va uning stornosi), 240 — davr oxiridagi pul (bosh kitob qoldig'i). Tekshiruv: 230 + 220 + 221 = 240.
--   Farq bo'lsa sababi: statiyasi yo'q yoki CF belgisi bo'sh pul qatori (unmapped) yoki sof 0 bo'lmagan ichki o'tkazma.
--
--   RPC: fin_gl_cf({period: 'YYYY-MM'}) — o'qish (Direktor, Moliya menejeri, buxgalter: app.fin_gl_reader()).
-- =====================================================================================================================

-- Pul hisobi (4-shakl va 1-shakl 320-satri uchun bir xil)
create or replace function app.fin_gl_is_cash(p_acc text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(p_acc ~ '^5[0-7][0-9]{2}$', false)
$$;
revoke all on function app.fin_gl_is_cash(text) from public, anon, authenticated;

-- Statiya CF belgisi + yozuvning qarshi hisoblari → 4-shakl satri. null — noma'lum (unmapped); 'ichki' — pul hisoblari orasida.
create or replace function app.fin_gl_cf_code(p_cf text, p_counter text[]) returns text
language sql immutable set search_path = public, app, pg_temp as $$
  select case
    when v is null or v = '' then null
    when v = 'ichki' then case when p_counter && array['9540', '9620'] then '221' else 'ichki' end
    when v like 'I·060/070%' then case when exists (select 1 from unnest(p_counter) a where a ~ '^0(4|83)') then '070' else '060' end
    when v like 'I·090%' then case when '4720' = any(p_counter) then '090' else '040' end
    when v like 'F·130/120%' then case when exists (select 1 from unnest(p_counter) a where a ~ '^66') then '120' else '130' end
    when v like 'F·110%' then case when p_counter && array['9540', '9620'] then '221' else '110' end
    else substring(v from '^(?:[OIF]|Tax)·([0-9]{3})')
  end
  from (select btrim(coalesce(p_cf, '')) as v) s
$$;
revoke all on function app.fin_gl_cf_code(text, text[]) from public, anon, authenticated;

-- 4-shakl satrlari: [kod, nom, tur, formula]. tur: head | item | total. Formula — boshqa satrlar yig'indisi.
create or replace function app.fin_gl_f4_def() returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select '[
    ["O", "Operatsion faoliyat", "head", ""],
    ["010", "Mahsulot (tovar, ish, xizmat) sotishdan tushgan pul (qaytarilgani ayirib)", "item", ""],
    ["020", "Mol yetkazib beruvchi va pudratchilarga to''langan pul", "item", ""],
    ["030", "Xodimlarga va ular nomidan to''langan pul", "item", ""],
    ["040", "Boshqa operatsion tushum va to''lovlar", "item", ""],
    ["050", "Operatsion faoliyatdan sof pul oqimi (010 – 040)", "total", "+010+020+030+040"],
    ["I", "Investitsiya faoliyati", "head", ""],
    ["060", "Asosiy vositalar (sotib olish, sotish, ijaradagi binoga qo''yilma)", "item", ""],
    ["070", "Nomoddiy aktivlar", "item", ""],
    ["080", "Uzoq muddatli investitsiyalar", "item", ""],
    ["090", "Boshqa investitsiya tushum va to''lovlari (berilgan qarzlar)", "item", ""],
    ["100", "Investitsiya faoliyatidan sof pul oqimi (060 – 090)", "total", "+060+070+080+090"],
    ["F", "Moliyaviy faoliyat", "head", ""],
    ["110", "Olingan va to''langan foizlar", "item", ""],
    ["120", "To''langan dividendlar", "item", ""],
    ["130", "Ustav kapitaliga hissalar", "item", ""],
    ["150", "Kredit va qarzlar (olish, qaytarish)", "item", ""],
    ["160", "Boshqa moliyaviy tushum va to''lovlar", "item", ""],
    ["170", "Moliyaviy faoliyatdan sof pul oqimi (110 – 160)", "total", "+110+120+130+150+160"],
    ["180", "Soliq to''lovlarigacha sof pul oqimi (050 + 100 + 170)", "total", "+050+100+170"],
    ["T", "Soliqlar", "head", ""],
    ["190", "Foyda solig''i", "item", ""],
    ["200", "Boshqa soliq va majburiy to''lovlar", "item", ""],
    ["210", "Soliq to''lovlari, jami (190 + 200)", "total", "+190+200"],
    ["220", "Sof pul oqimi (180 + 210)", "total", "+180+210"],
    ["221", "Valyuta kursi farqining pul mablag''lariga ta''siri", "item", ""],
    ["230", "Davr boshidagi pul mablag''lari", "item", ""],
    ["240", "Davr oxiridagi pul mablag''lari (230 + 220 + 221)", "total", "+230+220+221"]
  ]'::jsonb
$$;
revoke all on function app.fin_gl_f4_def() from public, anon, authenticated;

-- 4-shakl qatorlari: item qiymatlari (p_vals: {satr: summa}; null — davr yo'q) → [{code, name, kind, value}].
create or replace function app.fin_gl_f4_fill(p_vals jsonb) returns jsonb
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare d jsonb; v jsonb := '{}'::jsonb; out jsonb := '[]'::jsonb; f text; s numeric; m text[];
begin
  for d in select x from jsonb_array_elements(app.fin_gl_f4_def()) x loop
    if d ->> 2 = 'head' then
      out := out || jsonb_build_array(jsonb_build_object('code', d ->> 0, 'name', d ->> 1, 'kind', 'head'));
      continue;
    end if;
    f := d ->> 3;
    if p_vals is null then
      s := null;
    elsif f = '' then
      s := coalesce((p_vals ->> (d ->> 0))::numeric, 0);
    else
      s := 0;
      for m in select regexp_matches(f, '([+-])([0-9]{3})', 'g') loop
        s := s + case m[1] when '+' then 1 else -1 end * coalesce((v ->> m[2])::numeric, 0);
      end loop;
    end if;
    v := v || jsonb_build_object(d ->> 0, s);
    out := out || jsonb_build_array(jsonb_build_object('code', d ->> 0, 'name', d ->> 1, 'kind', d ->> 2, 'value', s));
  end loop;
  return out;
end $$;
revoke all on function app.fin_gl_f4_fill(jsonb) from public, anon, authenticated;

-- Davr [p_from, p_to] pul oqimi: {vals {satr: summa, 230, 240 (bosh kitob)}, byArticle, unmapped, internal {net, entries}}.
create or replace function app.fin_gl_cf_calc(p_from date, p_to date) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_vals jsonb; v_art jsonb; v_un jsonb; v_int jsonb; v_inet numeric; v_start numeric; v_end numeric;
begin
  -- n — qator sanog'i (1 — pul qatori yoki qoldiqni olgan qarshi qator; 0 — «ichki» dan ayirish, audit 2026-12-15 A8-F1)
  create temp table if not exists fin_gl_cf_t (code text, "articleId" text, cf text, amount numeric, "entryId" text, n int) on commit drop;
  truncate pg_temp.fin_gl_cf_t;
  insert into pg_temp.fin_gl_cf_t
  select app.fin_gl_cf_code(f."cfLine", c.acc), coalesce(l."articleId", fa.id), f."cfLine", l.debit - l.credit, e.id, 1
    from public.gl_lines l
    join public.gl_entries e on e.id = l."entryId"
    left join lateral (select l2."articleId" as id from public.gl_lines l2
                        where l2."entryId" = e.id and l2."articleId" is not null order by l2."lineNo" limit 1) fa on true
    left join public.fin_articles f on f.id = coalesce(l."articleId", fa.id)
    left join lateral (select coalesce(array_agg(distinct l3.account), '{}'::text[]) as acc from public.gl_lines l3
                        where l3."entryId" = e.id and not app.fin_gl_is_cash(l3.account)) c on true
   where app.fin_gl_is_cash(l.account) and e.day between p_from and p_to
     and e.kind <> 'opening'
     and not exists (select 1 from public.gl_entries o where o.id = e."reversalOf" and o.kind = 'opening');

  -- audit 2026-12-15 (A8-F1): pul qatorlari faqat «ichki» va sof 0 emas (kanal hisob-kitobi komissiyasi) — qoldiq statiyali qarshi
  --   (pul bo'lmagan, balansdagi) qatorlarga o'z summasi bilan; «ichki» dan shu yig'indi ayiriladi (yozuvning birinchi «ichki» statiyasida).
  insert into pg_temp.fin_gl_cf_t
  with r as (
    select t."entryId" as eid, min(t."articleId") as aid, min(t.cf) as cf from pg_temp.fin_gl_cf_t t
     group by 1 having count(*) filter (where t.code is distinct from 'ichki') = 0 and sum(t.amount) <> 0),
  x as (
    select app.fin_gl_cf_code(f."cfLine", c.acc) as code, l."articleId" as aid, f."cfLine" as cf, l.credit - l.debit as amount, r.eid
      from r join public.gl_lines l on l."entryId" = r.eid
      join public.gl_accounts a on a.code = l.account
      left join public.fin_articles f on f.id = l."articleId"
      cross join lateral (select coalesce(array_agg(distinct l3.account), '{}'::text[]) as acc from public.gl_lines l3
                           where l3."entryId" = r.eid and not app.fin_gl_is_cash(l3.account)) c
     where not app.fin_gl_is_cash(l.account) and a.kind <> 'BT' and l."articleId" is not null and l.credit - l.debit <> 0)
  select x.code, x.aid, x.cf, x.amount, x.eid, 1 from x
  union all
  select 'ichki', r.aid, r.cf, -sum(x.amount), r.eid, 0 from x join r on r.eid = x.eid group by r.eid, r.aid, r.cf;

  select coalesce(jsonb_object_agg(x.code, x.s), '{}'::jsonb) into v_vals
    from (select code, sum(amount) as s from pg_temp.fin_gl_cf_t where code is not null and code <> 'ichki' group by 1) x;
  select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'articleId', x.aid, 'name', coalesce(fa."nameUz", ''),
                            'cfLine', coalesce(x.cf, ''), 'amount', x.s, 'count', x.n) order by x.code, x.aid), '[]'::jsonb) into v_art
    from (select code, "articleId" as aid, cf, sum(amount) as s, sum(n) as n from pg_temp.fin_gl_cf_t
           where code is not null group by 1, 2, 3 having sum(amount) <> 0 or count(*) > 0) x
    left join public.fin_articles fa on fa.id = x.aid;
  select coalesce(jsonb_agg(jsonb_build_object('articleId', x.aid, 'name', coalesce(fa."nameUz", ''), 'cfLine', coalesce(x.cf, ''),
                            'amount', x.s, 'count', x.n) order by x.aid nulls first), '[]'::jsonb) into v_un
    from (select "articleId" as aid, cf, sum(amount) as s, sum(n) as n from pg_temp.fin_gl_cf_t where code is null group by 1, 2) x
    left join public.fin_articles fa on fa.id = x.aid;
  select coalesce(sum(amount), 0) into v_inet from pg_temp.fin_gl_cf_t where code = 'ichki';
  select coalesce(jsonb_agg(jsonb_build_object('no', x.no, 'year', x.year, 'day', x.day, 'net', x.s) order by x.day, x.year, x.no), '[]'::jsonb)
    into v_int
    from (select e.no, e.year, e.day, sum(t.amount) as s from pg_temp.fin_gl_cf_t t join public.gl_entries e on e.id = t."entryId"
           where t.code = 'ichki' group by 1, 2, 3 having sum(t.amount) <> 0 order by e.day, e.year, e.no limit 50) x;

  -- 230 / 240: bosh kitobdagi pul qoldig'i
  select coalesce(sum(l.debit - l.credit) filter (where e.day < p_from or (e.day <= p_to and (e.kind = 'opening'
            or exists (select 1 from public.gl_entries o where o.id = e."reversalOf" and o.kind = 'opening')))), 0),
         coalesce(sum(l.debit - l.credit) filter (where e.day <= p_to), 0)
    into v_start, v_end
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where app.fin_gl_is_cash(l.account);

  return jsonb_build_object('vals', v_vals || jsonb_build_object('230', v_start), 'ledgerEnd', v_end,
    'byArticle', v_art, 'unmapped', v_un, 'internal', jsonb_build_object('net', v_inet, 'entries', v_int));
end $$;
revoke all on function app.fin_gl_cf_calc(date, date) from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function public.fin_gl_cf(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_today date := app.fin_today(); v_start date := app.fin_gl_start(); v_m text; v_from date; v_to date; v_y0 date;
  v_pf date; v_pt date; v_c jsonb; v_cp jsonb; v_rows jsonb; v_prow jsonb; v_220 numeric; v_221 numeric; v_230 numeric;
  v_240 numeric; v_end numeric; v_open jsonb; v_ok boolean; v_diff numeric;
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: pul oqimi hisobotini Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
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

  v_c := app.fin_gl_cf_calc(v_from, v_to);
  v_pt := (v_to - interval '1 year')::date;
  v_pt := (date_trunc('month', v_pt) + interval '1 month' - interval '1 day')::date;
  v_pf := greatest((v_y0 - interval '1 year')::date, v_start);
  v_cp := case when v_pt >= v_start then app.fin_gl_cf_calc(v_pf, v_pt) end;

  v_rows := app.fin_gl_f4_fill(v_c -> 'vals');
  v_prow := app.fin_gl_f4_fill(v_cp -> 'vals');
  v_rows := (select jsonb_agg(c || jsonb_build_object('prev', pr -> 'value') order by o)
               from jsonb_array_elements(v_rows) with ordinality a(c, o)
               join jsonb_array_elements(v_prow) with ordinality b(pr, o2) on o2 = o);
  select (x ->> 'value')::numeric into v_220 from jsonb_array_elements(v_rows) x where x ->> 'code' = '220';
  select (x ->> 'value')::numeric into v_221 from jsonb_array_elements(v_rows) x where x ->> 'code' = '221';
  select (x ->> 'value')::numeric into v_230 from jsonb_array_elements(v_rows) x where x ->> 'code' = '230';
  select (x ->> 'value')::numeric into v_240 from jsonb_array_elements(v_rows) x where x ->> 'code' = '240';
  v_end := (v_c ->> 'ledgerEnd')::numeric;
  v_diff := v_240 - v_end;

  select coalesce(jsonb_agg(to_char(g, 'YYYY-MM') order by g), '[]'::jsonb) into v_open
    from generate_series(date_trunc('month', v_from), date_trunc('month', v_to), interval '1 month') g
   where not exists (select 1 from public.gl_periods x where x.id = to_char(g, 'YYYY-MM') and x.status = 'locked');

  v_ok := v_diff = 0 and jsonb_array_length(v_c -> 'unmapped') = 0 and (v_c #>> '{internal,net}')::numeric = 0
          and jsonb_array_length(v_c #> '{internal,entries}') = 0;
  return jsonb_build_object(
    'period', v_m, 'from', v_from, 'to', v_to, 'yearStart', v_y0, 'today', v_today, 'glStart', v_start,
    'prevFrom', case when v_pt >= v_start then v_pf end, 'prevTo', case when v_pt >= v_start then v_pt end,
    'form4', v_rows, 'byArticle', v_c -> 'byArticle',
    'checks', jsonb_build_object(
      'cash', jsonb_build_object('ok', v_diff = 0, 'f230', v_230, 'f220', v_220, 'f221', v_221, 'f240', v_240,
                                 'ledgerEnd', v_end, 'diff', v_diff),
      'unmapped', v_c -> 'unmapped', 'internal', v_c -> 'internal', 'openMonths', v_open),
    'status', case when not v_ok then 'error' when jsonb_array_length(v_open) > 0 then 'draft' else 'ok' end);
end $$;
revoke all on function public.fin_gl_cf(jsonb) from public, anon;
grant execute on function public.fin_gl_cf(jsonb) to authenticated;
