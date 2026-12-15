\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-export.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F4.9 (reliz 43): OYLIK BOSH KITOB TO'PLAMI (RP-16, E5–E8) VA 1C SHABLONI (FD-03).
--   Reja: «RP-16 eksport E1–E8 (1C shabloni — FD-03 bo‘yicha)»; qabul mezoni: «OSV ga qayta yig‘iladi».
--   E1–E4 — kassa qismi, har kassa bo'yicha (kassa_month_pack, F1.22). Bu fayl — bosh kitob qismi: bitta oy uchun bitta javob, sahifa
--   (assets/js/fin-gl.js) undan bitta XLSX tuzadi: E5 provodkalar jurnali, E6 OSV, E7 kartochkalar, E8 hisob tahlillari va
--   «1C provodkalar» — 1C «Загрузка данных из табличного документа» uchun (F2.15 dagi E8 ustunlari tartibida + subkontolar).
--
--   Provodka = bitta Dt hisobvaraq + bitta Kt hisobvaraq + summa (1C operatsiyasi shunday yuklanadi). Bosh kitob yozuvi ko'p qatorli
--   bo'lishi mumkin — app.fin_gl_exp_pairs uni juftlarga bo'ladi: qatorlar tartibida Dt va Kt navbatma-navbat «to'ldiriladi»
--   (ikki ko'rsatkich), har juft — kichigi; tiyin yo'qolmaydi, ulush / yaxlitlash yo'q. Shuning uchun har hisobvaraq bo'yicha
--   juftlar yig'indisi = OSV aylanmasi (Dt va Kt alohida) — javobdagi `check` shuni serverning o'zida tekshiradi.
--   Storno (manfiy summa) — juftlar ham manfiy (1C «красное сторно»). Bir yozuvda musbat va manfiy qatorlar aralash bo'lsa — har ishora
--   guruhi alohida juftlanadi; guruh o'zi balanslanmasa (amalda bo'lmaydi) — ishora tomonga aylantiriladi (manfiy Dt → Kt) va
--   juft `norm` belgisini oladi (aylanma emas, qoldiq mos keladi; check da sanog'i).
--   audit 2026-12-15: balansdan tashqari (BT: 001/006/007/014) qator juftlashmaydi — bir tomonlama provodka (faqat Dt yoki faqat Kt,
--   ikkinchi tomoni null; 1C dagi kabi); boshlang'ich qoldiq yozuvi (va uning stornosi) provodkalarga kirmaydi — E6 OSV «Boshi» ustunlarida
--   (1C da «Ввод начальных остатков»).
--   FD-28: ism faqat Direktorga (names); boshqalarga ID, «O» — «—», avtomatik yozuv asosi ismsiz (fin-gl-report.sql qoidalari).
-- RPC: fin_gl_export({month}) — o'qish huquqi (Direktor, Moliya menejeri, buxgalter).
-- =====================================================================================================================

-- Juftlar: [p_f, p_t] oralig'idagi har yozuv uchun (eid, seq, dline, kline, amount, norm).
create or replace function app.fin_gl_exp_pairs(p_f date, p_t date)
returns table (eid text, seq int, dline text, kline text, amount numeric, norm boolean)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  e record; g int; v_d text[]; v_da numeric[]; v_k text[]; v_ka numeric[]; i int; j int; m numeric; v_seq int; v_ok boolean; i_bt record;
begin
  -- audit 2026-12-15 (A8-F6): boshlang'ich qoldiq yozuvi (va uning stornosi) provodka emas — OSV da davr boshi qoldig'i (E6 «Boshi»
  --   ustunlari; 1C da «Ввод начальных остатков»), shuning uchun juftlarga (E5, E7, E8, 1C) kirmaydi
  for e in select x.id from public.gl_entries x left join public.gl_entries o on o.id = x."reversalOf"
            where x.day between p_f and p_t and x.kind <> 'opening' and coalesce(o.kind, '') <> 'opening'
            order by x.day, x.year, x.no loop
    v_seq := 0;
    -- ishora guruhlari balanslanadimi?
    -- audit 2026-12-15 (A8-F5): balansdan tashqari (BT) qatorlar bir tomonlama (app.fin_gl_check ularsiz balanslaydi) — juftlashga
    --   va balans tekshiruviga kirmaydi; pastda bir tomonlama provodka (faqat Dt yoki faqat Kt — 1C dagi kabi) bo'lib chiqadi
    select bool_and(s.ok) into v_ok from (
      select sign(l.debit + l.credit) sg, sum(l.debit) = sum(l.credit) ok
        from public.gl_lines l join public.gl_accounts a on a.code = l.account
       where l."entryId" = e.id and a.kind <> 'BT' group by 1) s;
    foreach g in array case when coalesce(v_ok, false) then array[1, -1] else array[0] end loop
      if g = 0 then        -- aylantirish: musbat Dt va manfiy Kt — Dt tomoni; musbat Kt va manfiy Dt — Kt tomoni (summalar musbat)
        select array_agg(l.id order by l."lineNo"), array_agg(abs(l.debit + l.credit) order by l."lineNo") into v_d, v_da
          from public.gl_lines l join public.gl_accounts a on a.code = l.account
         where l."entryId" = e.id and a.kind <> 'BT' and (l.debit > 0 or l.credit < 0);
        select array_agg(l.id order by l."lineNo"), array_agg(abs(l.debit + l.credit) order by l."lineNo") into v_k, v_ka
          from public.gl_lines l join public.gl_accounts a on a.code = l.account
         where l."entryId" = e.id and a.kind <> 'BT' and (l.credit > 0 or l.debit < 0);
      else
        select array_agg(l.id order by l."lineNo"), array_agg(abs(l.debit) order by l."lineNo") into v_d, v_da
          from public.gl_lines l join public.gl_accounts a on a.code = l.account
         where l."entryId" = e.id and a.kind <> 'BT' and l.debit <> 0 and sign(l.debit) = g;
        select array_agg(l.id order by l."lineNo"), array_agg(abs(l.credit) order by l."lineNo") into v_k, v_ka
          from public.gl_lines l join public.gl_accounts a on a.code = l.account
         where l."entryId" = e.id and a.kind <> 'BT' and l.credit <> 0 and sign(l.credit) = g;
      end if;
      if v_d is null or v_k is null then continue; end if;
      i := 1; j := 1;
      while i <= array_length(v_d, 1) and j <= array_length(v_k, 1) loop
        m := least(v_da[i], v_ka[j]);
        if m > 0 then
          v_seq := v_seq + 1;
          eid := e.id; seq := v_seq; dline := v_d[i]; kline := v_k[j]; amount := case when g = -1 then -m else m end; norm := g = 0;
          return next;
        end if;
        v_da[i] := v_da[i] - m; v_ka[j] := v_ka[j] - m;
        if v_da[i] = 0 then i := i + 1; end if;
        if v_ka[j] = 0 then j := j + 1; end if;
      end loop;
    end loop;
    -- audit 2026-12-15 (A8-F5): BT qatorlari — bir tomonlama provodka (ikkinchi tomoni null; storno — manfiy summa)
    for i_bt in select l.id, l.debit, l.credit from public.gl_lines l join public.gl_accounts a on a.code = l.account
                 where l."entryId" = e.id and a.kind = 'BT' order by l."lineNo" loop
      v_seq := v_seq + 1;
      eid := e.id; seq := v_seq; dline := case when i_bt.debit <> 0 then i_bt.id end; kline := case when i_bt.debit <> 0 then null else i_bt.id end;
      amount := i_bt.debit + i_bt.credit; norm := false;
      return next;
    end loop;
  end loop;
end $$;
revoke all on function app.fin_gl_exp_pairs(date, date) from public, anon, authenticated;

-- ---------- RP-16: oylik to'plam ----------
create or replace function public.fin_gl_export(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_m text := nullif(btrim(coalesce(p ->> 'month', '')), ''); v_f date; v_t date; v_dir boolean := app.is_admin();
  v_osv jsonb; v_rows jsonb; v_ent jsonb; v_chk jsonb; v_st text; v_run timestamptz; v_n int; v_norm int;
begin
  perform app.fin_gl_rep_rights();
  if p is not null and jsonb_typeof(p) <> 'object' then
    raise exception 'Kiritma noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if v_m is null then v_m := to_char(date_trunc('month', app.fin_today()) - interval '1 month', 'YYYY-MM'); end if;
  if v_m !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_exp_month';
  end if;
  v_f := (v_m || '-01')::date; v_t := (v_f + interval '1 month - 1 day')::date;
  select g.status into v_st from public.gl_periods g where g.id = v_m;
  select c."lastRunAt" into v_run from public.gl_month_closes c where c.id = v_m;

  if to_regclass('pg_temp.gl_exp') is null then
    create temp table gl_exp (eid text, seq int, dline text, kline text, amount numeric, norm boolean) on commit drop;
  end if;
  truncate gl_exp;
  insert into gl_exp select * from app.fin_gl_exp_pairs(v_f, v_t);
  select count(*), count(*) filter (where x.norm) into v_n, v_norm from gl_exp x;

  -- juftlar (yozuv tartibida); audit 2026-12-15 (A8-F5): balansdan tashqari qator — bir tomonlama (d yoki k null)
  select coalesce(jsonb_agg(jsonb_build_object(
           'e', x.eid, 'n', x.seq, 'd', dl.account, 'dAn', case when dl.id is not null then app.fin_gl_rep_an(dl.analytics, v_dir) end, 'dArt', dl."articleId",
           'k', kl.account, 'kAn', case when kl.id is not null then app.fin_gl_rep_an(kl.analytics, v_dir) end, 'kArt', kl."articleId", 'amount', x.amount)
           || case when x.norm then jsonb_build_object('norm', true) else '{}'::jsonb end
           order by e.day, e.year, e.no, x.seq), '[]'::jsonb)
    into v_rows
    from gl_exp x join public.gl_entries e on e.id = x.eid
    left join public.gl_lines dl on dl.id = x.dline left join public.gl_lines kl on kl.id = x.kline;

  -- yozuvlar (sarlavha ma'lumoti bir marta)
  select coalesce(jsonb_object_agg(e.id, jsonb_build_object('no', e.no, 'year', e.year, 'day', e.day, 'kind', e.kind, 'basis', b ->> 'basis',
           'sourceType', e."sourceType", 'sourceId', e."sourceId", 'reversalOf', e."reversalOf")), '{}'::jsonb)
    into v_ent
    from public.gl_entries e cross join lateral (select app.fin_gl_rep_basis(e, v_dir) as b) bb
   where e.id in (select distinct x.eid from gl_exp x);

  v_osv := public.fin_gl_osv(jsonb_build_object('from', v_f, 'to', v_t));

  -- qabul mezoni: juftlar har hisobvaraq bo'yicha OSV aylanmasiga qayta yig'iladi
  with pj as (
    select dl.account acc, x.amount dt, 0::numeric kt from gl_exp x join public.gl_lines dl on dl.id = x.dline
    union all
    select kl.account, 0, x.amount from gl_exp x join public.gl_lines kl on kl.id = x.kline),
  ps as (select acc, sum(dt) dt, sum(kt) kt from pj group by acc),
  os as (select r ->> 'account' acc, (r ->> 'tDt')::numeric dt, (r ->> 'tKt')::numeric kt
           from jsonb_array_elements(v_osv -> 'rows') r where (r ->> 'tDt')::numeric <> 0 or (r ->> 'tKt')::numeric <> 0),
  d as (select coalesce(ps.acc, os.acc) acc, coalesce(os.dt, 0) odt, coalesce(os.kt, 0) okt, coalesce(ps.dt, 0) pdt, coalesce(ps.kt, 0) pkt
          from ps full join os on os.acc = ps.acc)
  select jsonb_build_object(
           'ok', count(*) filter (where odt <> pdt or okt <> pkt) = 0,
           'accounts', count(*),
           'diffs', coalesce(jsonb_agg(jsonb_build_object('account', acc, 'tDt', odt, 'tKt', okt, 'pDt', pdt, 'pKt', pkt) order by acc)
                               filter (where odt <> pdt or okt <> pkt), '[]'::jsonb),
           'pairs', v_n, 'normalized', v_norm,
           'amount', coalesce((select sum(x.amount) from gl_exp x), 0))
    into v_chk from d;

  return jsonb_build_object('month', v_m, 'from', v_f, 'to', v_t, 'period', coalesce(v_st, 'open'), 'closeRunAt', v_run,
    'today', app.fin_today(), 'postings', v_rows, 'entries', v_ent, 'osv', v_osv, 'check', v_chk, 'masked', not v_dir,
    'names', case when v_dir then app.fin_gl_rep_names(coalesce((select jsonb_agg(z) from jsonb_array_elements(v_rows) r,
                                                                    lateral (values (r -> 'dAn'), (r -> 'kAn')) w(z)), '[]'::jsonb)) end);
end $$;
revoke all on function public.fin_gl_export(jsonb) from public, anon;
grant execute on function public.fin_gl_export(jsonb) to authenticated;

notify pgrst, 'reload schema';
