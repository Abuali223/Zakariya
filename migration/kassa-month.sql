\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: kassa-month.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- kassa-month.sql — MOLIYA RELIZ 61: KASSIRNING OYLIK HISOBOTI (RP-23).
--   Egasi (2026-12-18): «Kassir kunlik oylik xisobotlarni tayorlay olsin. Kun yopilganda öşa kungi xisobot tayyor bölsin. Barça işlarni
--   avtomatlaştirib ber.» Kunlik hisobot (RP-02) — kassa_day_book (kassa-day.sql; istalgan kun, kun cheklovi yo'q); bu fayl — OY bo'yicha.
--   kassa_month_report(desk, month) — bitta javob: oy kunlari (holat, kun boshi, kirim, chiqim, kun oxiri, sanalgan, farq, hujjatlar soni,
--     Z-hisobot, kassir), oy jamlari (oy boshi, kirim, chiqim, oy oxiri — KO-3 / RP-08 bilan bitta qoida: app.kassa_period_bal), statiya va
--     operatsiya bo'yicha jamlar, ogohlantirishlar (yopilmagan kunlar, kamomad / ortiqcha, qabul qilinmagan smena topshirish, tekshirilmagan
--     kunlar, Z-hisobot, hali bog'lanmagan yozuvlar, qarorsiz kamomad, qoldiqlar mosligi).
--   Kim o'qiydi: kassa o'quvchilari (app.kassa_reader — Direktor, Moliya menejeri, kassir, g'aznachi, buxgalter) va server (service_role —
--     auth/tg-daily.cjs: kun yopilganda va oy boshida Direktorga Telegram xabari). Chop etish (RP-23) va XLSX — sahifada (fin-print.js:
--     monthReportHtml, monthReportSheets); faylda (XLSX) kassir ismi faqat Direktorga (FD-28: "masked" — sahifa ustunni chiqarmaydi).
--   Raqamlar kassa_day_book (KO-4 / RP-02) va kassa_journal (KO-3) bilan bir xil manbadan: kun jamlari — yopilgan kunda cash_days (yopishda
--     muzlatilgan), ochiq kunda — hujjatlardan (app.kassa_day_json); oy kirim / chiqimi — o'tkazilgan KO-1 / KO-2 (hujjat kuni shu oyda);
--     statiya — amaldagi (F2.13 qayta tasnifidan keyingi, RP-08 dagi kabi), summa va kun — asl hujjatniki.
--   Sinov kassasi: o'z hujjatlari bilan alohida, desk.isTest — chop etishda «SINOV» belgisi; Z-hisobot yuritilmaydi (applies = false).
--   Huquq: faqat o'qiydi, hech narsa yozmaydi. Kelajakdagi oy — rad (kassa:bad_input).
--   HOLAT: run-all.sql'da jonli zanjirda, fin-version.sql dan oldin (moliya fayllari tartibi).
-- =====================================================================

create or replace function public.kassa_month_report(p_desk text, p_month text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_k public.cash_desks%rowtype; v_today date := app.fin_today();
  v_from date; v_to date; v_open numeric; v_close numeric; v_adj numeric; v_days jsonb; v_t jsonb; v_s jsonb; v_art jsonb; v_ops jsonb;
  v_w jsonb := '[]'::jsonb; v_list jsonb; v_n int; v_sum numeric; v_bal boolean; v_step numeric := app.kassa_step();
begin
  if not (app.kassa_reader() or app.is_system()) then
    raise exception 'Ruxsat yo''q: oylik hisobot — kassa xodimlari, 2-ro''yxat va Direktor' using errcode = '42501';
  end if;
  if coalesce(p_month, '') !~ '^20\d{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  select * into v_k from public.cash_desks k where k.id = v_desk;
  if not found then raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:bad_desk'; end if;
  v_from := to_date(p_month || '-01', 'YYYY-MM-DD'); v_to := (v_from + interval '1 month')::date - 1;
  if v_from > v_today then
    raise exception 'Oy noto''g''ri: bu oy hali boshlanmagan' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  -- oy boshi va oxiridagi qoldiq, qayta ishga tushirish farqi — KO-3 va RP-08 bilan bitta qoida (oy boshi + kirim − chiqim + farq = oy oxiri)
  select b.o_open, b.o_close, b.o_adj into v_open, v_close, v_adj from app.kassa_period_bal(v_desk, v_from, v_to) b;

  -- kunlar: yopilgan kun — yopishda muzlatilgan jamlar (KO-4 bilan bir xil), ochiq kun — hujjatlardan; hujjatlar soni — o'tkazilgan kirim /
  --   chiqim orderlari va bekor qilinganlari; Z-hisobot — kun javobidagidek (kim kiritgani va vaqti chiqmaydi); handoverPending — qabul
  --   qilinmagan smena topshirish; pendingOpen — hali bog'lanmagan yozuvlar (qurilma navbati, «Q» blankalari; ro'yxatsiz)
  with d as (select x.*, app.kassa_day_json(x.id) as j from public.cash_days x where x.desk = v_desk and x.day between v_from and v_to),
       n as (select c."dayId" as did,
                    count(*) filter (where c.form = 'KO1' and c.status = 'posted') as n1,
                    count(*) filter (where c.form = 'KO2' and c.status = 'posted') as n2,
                    count(*) filter (where c.status = 'void') as nv
               from public.cash_docs c
              where c.desk = v_desk and c.form in ('KO1', 'KO2') and c.status in ('posted', 'void') and c."businessDay" between v_from and v_to
              group by c."dayId")
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'day', d.day, 'status', d.status, 'opening', d.opening,
           'in', case when d.status = 'open' then (d.j ->> 'receiptsLive')::numeric else d.receipts end,
           'out', case when d.status = 'open' then (d.j ->> 'payoutsLive')::numeric else d.payouts end,
           'closing', case when d.status = 'open' then (d.j ->> 'balance')::numeric else d.closing end,
           'counted', d.counted, 'diff', d.diff,
           'handoverDiff', (d.j ->> 'handoverDiff')::numeric, 'handoverDiffs', coalesce(d.j -> 'handoverDiffs', '[]'::jsonb),
           'nIn', coalesce(n.n1, 0), 'nOut', coalesce(n.n2, 0), 'voids', coalesce(n.nv, 0),
           'reopens', d."reopenCount", 'cashierName', d."cashierName", 'closedByName', d."closedByName", 'verifiedByName', d."verifiedByName",
           'closedAt', d."closedAt", 'verifiedAt', d."verifiedAt", 'pendingSum', d."pendingSum", 'pendingCount', d."pendingCount",
           'pendingOpen', (d.j -> 'pendingOpen') - 'refs', 'invKind', d.j ->> 'invKind',
           'handoverPending', exists (select 1 from public.cash_handovers h where h."dayId" = d.id and h.status = 'pending'),
           'z', (d.j -> 'z') - 'byUid' - 'at')
         order by d.day), '[]'::jsonb)
    into v_days
    from d left join n on n.did = d.id;

  -- oy jamlari — KO-3 (kassa_journal) bilan bir xil ta'rif: o'tkazilgan KO-1 / KO-2, hujjat kuni shu oyda; bekor qilinganlar — soni
  select jsonb_build_object(
           'in', coalesce(sum(c.amount) filter (where c.form = 'KO1' and c.status = 'posted'), 0),
           'nIn', count(*) filter (where c.form = 'KO1' and c.status = 'posted'),
           'out', coalesce(sum(c.amount) filter (where c.form = 'KO2' and c.status = 'posted'), 0),
           'nOut', count(*) filter (where c.form = 'KO2' and c.status = 'posted'),
           'voids', count(*) filter (where c.status = 'void'),
           'firstKo1', min(c.no) filter (where c.form = 'KO1'), 'lastKo1', max(c.no) filter (where c.form = 'KO1'),
           'firstKo2', min(c.no) filter (where c.form = 'KO2'), 'lastKo2', max(c.no) filter (where c.form = 'KO2'))
    into v_t
    from public.cash_docs c
   where c.desk = v_desk and c.form in ('KO1', 'KO2') and c.status in ('posted', 'void') and c."businessDay" between v_from and v_to;
  -- ichki o'tkazmalar (bank 5110 / yo'ldagi pul 5710 — RP-02 va RP-08 dagi qoida): daromad ham, xarajat ham emas
  select v_t || jsonb_build_object(
           'transferIn', coalesce(sum(l.amount) filter (where c.form = 'KO1' and l.credit in ('5110', '5710')), 0),
           'transferOut', coalesce(sum(l.amount) filter (where c.form = 'KO2' and l.debit in ('5110', '5710')), 0))
    into v_t
    from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id and l.cash
   where c.desk = v_desk and c.status = 'posted' and c.form in ('KO1', 'KO2') and c."businessDay" between v_from and v_to;
  -- kunlar soni va sanash farqlari: kunni yopishdagi (cash_days.diff) va smena topshirishdagi (qabul qilingan topshirishlar) — alohida
  --   yig'iladi (acc-6); kamomad va ortiqcha musbat summa sifatida
  select jsonb_build_object(
           'days', count(*), 'closedDays', count(*) filter (where x ->> 'status' = 'closed'),
           'verifiedDays', count(*) filter (where x ->> 'status' = 'verified'), 'openDays', count(*) filter (where x ->> 'status' = 'open'),
           'shortage', coalesce(sum(greatest(-coalesce((x ->> 'diff')::numeric, 0), 0)
                                    + (select coalesce(sum(-h::numeric), 0) from jsonb_array_elements_text(x -> 'handoverDiffs') h where h::numeric < 0)), 0),
           'surplus', coalesce(sum(greatest(coalesce((x ->> 'diff')::numeric, 0), 0)
                                   + (select coalesce(sum(h::numeric), 0) from jsonb_array_elements_text(x -> 'handoverDiffs') h where h::numeric > 0)), 0))
    into v_s
    from jsonb_array_elements(v_days) x;
  v_t := v_t || v_s;
  v_bal := v_open + (v_t ->> 'in')::numeric - (v_t ->> 'out')::numeric + v_adj = v_close;

  -- statiya bo'yicha — RP-08 (kassa_matrix) qatorlari jamlari bilan bir xil: naqd qatorlar, amaldagi statiya; count — hujjatlar soni
  with l as (select c.form, coalesce(app.kassa_eff_art(c.id, l."lineNo", l."articleId"), '') as art, c.id as doc, l.amount,
                    (case when c.form = 'KO1' then l.credit else l.debit end) in ('5110', '5710') as transfer
               from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
              where c.desk = v_desk and c.status = 'posted' and c.form in ('KO1', 'KO2') and l.cash and c."businessDay" between v_from and v_to),
       g as (select l.form, l.art, bool_or(l.transfer) as transfer, count(distinct l.doc) as n, sum(l.amount) as amount from l group by l.form, l.art)
  select coalesce(jsonb_agg(jsonb_build_object('form', g.form, 'articleId', nullif(g.art, ''), 'kind', a.kind, 'nameUz', a."nameUz", 'nameRu', a."nameRu",
                                               'transfer', g.transfer, 'count', g.n, 'amount', g.amount)
                            order by g.form, coalesce(a."sortOrder", 9999), g.art), '[]'::jsonb)
    into v_art
    from g left join public.fin_articles a on a.id = g.art;
  -- operatsiya bo'yicha (o'quv to'lovi, xarajat, avans, bankka topshirish …): hujjatlar soni va summasi
  select coalesce(jsonb_agg(jsonb_build_object('form', x.form, 'op', x.op, 'nameUz', r."nameUz", 'nameRu', r."nameRu", 'count', x.n, 'amount', x.s)
                            order by x.form, coalesce(r."sortOrder", 9999), x.op), '[]'::jsonb)
    into v_ops
    from (select c.form, c.op, count(*) as n, sum(c.amount) as s from public.cash_docs c
           where c.desk = v_desk and c.status = 'posted' and c.form in ('KO1', 'KO2') and c."businessDay" between v_from and v_to
           group by c.form, c.op) x
    left join public.fin_op_rules r on r.op = x.op;

  -- ogohlantirishlar: {code, level ('bad' — darhol hal qilinadi, 'warn' — ko'rib chiqiladi), n, days | items, sum}
  --   unclosed — o'tgan kunlardan yopilmagani (bugungi ochiq kun — ish jarayoni, ogohlantirish emas)
  select coalesce(jsonb_agg(x -> 'day' order by x ->> 'day'), '[]'::jsonb) into v_list
    from jsonb_array_elements(v_days) x where x ->> 'status' = 'open' and (x ->> 'day')::date < v_today;
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'unclosed', 'level', 'bad', 'n', jsonb_array_length(v_list), 'days', v_list));
  end if;
  --   small (reliz 71) — bir qadamdan (500 so'm, app.kassa_step) kichik sanash farqlari: qo'lda bo'lmaydigan pul, ma'lumot sifatida ('info').
  --     Oy ichidagi mayda KAMOMADLAR yig'ilib qadamga yetsa — v_step 0 ga tushadi va hammasi avvalgidek shortage / surplus bo'lib chiqadi.
  select coalesce(sum(-v) filter (where v < 0), 0) into v_sum
    from (select (x ->> 'diff')::numeric as v from jsonb_array_elements(v_days) x
          union all select h::numeric from jsonb_array_elements(v_days) x cross join lateral jsonb_array_elements_text(x -> 'handoverDiffs') h) q
   where v > -v_step;
  if v_sum >= v_step then v_step := 0; end if;
  select coalesce(jsonb_agg(i order by i ->> 'day', i ->> 'kind'), '[]'::jsonb), coalesce(sum((i ->> 'amount')::numeric), 0) into v_list, v_sum
    from (select jsonb_build_object('day', x -> 'day', 'kind', 'close', 'amount', (x ->> 'diff')::numeric) as i
            from jsonb_array_elements(v_days) x where (x ->> 'diff')::numeric <> 0 and abs((x ->> 'diff')::numeric) < v_step
          union all
          select jsonb_build_object('day', x -> 'day', 'kind', 'handover', 'amount', h::numeric)
            from jsonb_array_elements(v_days) x cross join lateral jsonb_array_elements_text(x -> 'handoverDiffs') h
           where h::numeric <> 0 and abs(h::numeric) < v_step) q;
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'small', 'level', 'info', 'n', jsonb_array_length(v_list), 'items', v_list, 'sum', v_sum, 'step', v_step));
  end if;
  --   shortage / surplus — har sanash alohida (kunni yopishdagi va smena topshirishdagi)
  select coalesce(jsonb_agg(i order by i ->> 'day', i ->> 'kind'), '[]'::jsonb), coalesce(sum((i ->> 'amount')::numeric), 0) into v_list, v_sum
    from (select jsonb_build_object('day', x -> 'day', 'kind', 'close', 'amount', -(x ->> 'diff')::numeric) as i
            from jsonb_array_elements(v_days) x where (x ->> 'diff')::numeric < 0 and (x ->> 'diff')::numeric <= -v_step
          union all
          select jsonb_build_object('day', x -> 'day', 'kind', 'handover', 'amount', -h::numeric)
            from jsonb_array_elements(v_days) x cross join lateral jsonb_array_elements_text(x -> 'handoverDiffs') h where h::numeric < 0 and h::numeric <= -v_step) q;
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'shortage', 'level', 'bad', 'n', jsonb_array_length(v_list), 'items', v_list, 'sum', v_sum));
  end if;
  select coalesce(jsonb_agg(i order by i ->> 'day', i ->> 'kind'), '[]'::jsonb), coalesce(sum((i ->> 'amount')::numeric), 0) into v_list, v_sum
    from (select jsonb_build_object('day', x -> 'day', 'kind', 'close', 'amount', (x ->> 'diff')::numeric) as i
            from jsonb_array_elements(v_days) x where (x ->> 'diff')::numeric > 0 and (x ->> 'diff')::numeric >= v_step
          union all
          select jsonb_build_object('day', x -> 'day', 'kind', 'handover', 'amount', h::numeric)
            from jsonb_array_elements(v_days) x cross join lateral jsonb_array_elements_text(x -> 'handoverDiffs') h where h::numeric > 0 and h::numeric >= v_step) q;
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'surplus', 'level', 'warn', 'n', jsonb_array_length(v_list), 'items', v_list, 'sum', v_sum));
  end if;
  --   handover — qabul qilinmagan (kutilayotgan) smena topshirish bor kunlar
  select coalesce(jsonb_agg(x -> 'day' order by x ->> 'day'), '[]'::jsonb) into v_list
    from jsonb_array_elements(v_days) x where (x ->> 'handoverPending')::boolean;
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'handover', 'level', 'bad', 'n', jsonb_array_length(v_list), 'days', v_list));
  end if;
  --   unverified — yopilgan, buxgalter / moliya menejeri hali tekshirmagan kunlar
  select coalesce(jsonb_agg(x -> 'day' order by x ->> 'day'), '[]'::jsonb) into v_list
    from jsonb_array_elements(v_days) x where x ->> 'status' = 'closed';
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'unverified', 'level', 'warn', 'n', jsonb_array_length(v_list), 'days', v_list));
  end if;
  --   z — onlayn kassa Z-hisoboti kiritilmagan yoki tizim bilan mos emas (yopilgan kunlar; sinov kassasida — yo'q)
  select coalesce(jsonb_agg(x -> 'day' order by x ->> 'day'), '[]'::jsonb) into v_list
    from jsonb_array_elements(v_days) x
   where x ->> 'status' <> 'open' and coalesce((x -> 'z' ->> 'applies')::boolean, false) and (x -> 'z' ->> 'ok')::boolean is false;
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'z', 'level', 'warn', 'n', jsonb_array_length(v_list), 'days', v_list));
  end if;
  --   pending — hali bog'lanmagan yozuvlar bilan yopilgan kunlar (qurilma navbati yozuvining kech kirim orderi kelmagan, «Q» blankalari)
  select coalesce(jsonb_agg(x -> 'day' order by x ->> 'day'), '[]'::jsonb) into v_list
    from jsonb_array_elements(v_days) x
   where x ->> 'status' <> 'open' and (coalesce((x -> 'pendingOpen' ->> 'n')::int, 0) > 0 or coalesce((x -> 'pendingOpen' ->> 'paperCount')::int, 0) > 0);
  if jsonb_array_length(v_list) > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'pending', 'level', 'warn', 'n', jsonb_array_length(v_list), 'days', v_list));
  end if;
  --   undecided — shu oy kamomad hujjatlari bo'yicha Direktor qarori hali yo'q
  select (x ->> 'n')::int, (x ->> 'sum')::numeric into v_n, v_sum from (select app.kassa_undecided(v_desk, v_from, v_to) as x) q;
  if v_n > 0 then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'undecided', 'level', 'warn', 'n', v_n, 'sum', v_sum));
  end if;
  --   unbalanced — oy boshi + kirim − chiqim (+ qayta ishga tushirish farqi) oy oxiriga teng emas
  if not v_bal then
    v_w := v_w || jsonb_build_array(jsonb_build_object('code', 'unbalanced', 'level', 'bad', 'n', 1));
  end if;

  return jsonb_build_object('ok', true, 'cashStep', app.kassa_step(), 'month', p_month, 'from', v_from, 'to', v_to, 'nDays', v_to - v_from + 1, 'today', v_today,
    'ended', v_to < v_today,                                                  -- oy tugaganmi (tugamagan oy — oraliq hisobot)
    'hasOpen', exists (select 1 from jsonb_array_elements(v_days) x where x ->> 'status' = 'open'),
    'desk', jsonb_build_object('id', v_k.id, 'name', v_k.name, 'isTest', v_k."isTest"),
    'masked', not (app.is_admin() or app.is_system()),                        -- FD-28: faylda (XLSX) kassir ismi faqat Direktorga
    'opening', v_open, 'closing', v_close, 'restartAdj', v_adj, 'balanced', v_bal,
    'totals', v_t, 'days', v_days, 'byArticle', v_art, 'byOp', v_ops, 'warnings', v_w);
end $$;
revoke all on function public.kassa_month_report(text, text) from public, anon;
grant execute on function public.kassa_month_report(text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
