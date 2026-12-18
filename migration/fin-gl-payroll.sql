\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-payroll.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F4.7 (reliz 41): MAOSH — bosh kitobda ish haqi hisoblash (PR-24) va maosh soliqlari (PR-25…27, sozlama bilan).
--   Reja: «Maosh: xodim bo‘yicha, oy oxiri sanasi, stavkalar sozlamadan; soliqlar FD-38 dan keyin»; qabul mezoni: «Sintetik G testi;
--   4210 = 0». FD-38: «Xodim bo‘yicha, lavozimdan xarajat markazi, oy oxiri sanasi; stavkalar sozlamada; soliqlar FD-44 dan keyin avtomatik».
--
-- Manba — F4.3 sverka-provodkachisi (app.fin_gl_sync_want shu fayldagi app.fin_gl_payroll_want ni chaqiradi; provodka triggeri yo'q):
--   payroll / accr  PR-24: HR TASDIQLAGAN oy vedomosti (payroll_runs.status = 'approved') — oyning oxirgi kuni bitta yozuv, har xodim
--                   ikki qator: Dt xarajat hisobvarag'i (lavozimdan statiya, app.fin_pos_article: EX-01/02 → 2010, EX-03 → 9420,
--                   EX-04 → 9410) Kt 6710; tahlil E = xodim kartasi ('teachers:<id>' / 'staff:<id>' — kassa hujjatlaridagi kalit,
--                   shuning uchun MC-2 avansni (4210 [E]) shu xodim hisobiga o'tkaza oladi), M = oy. Summa — RP-09 dagi bilan bir xil:
--                   round(max(0, nominal − davomat ushlanmasi) + o'rinbosarlik). Avans va oldingi qoldiq — to'lov, hisoblash emas.
--                   Vedomost qayta ochilsa — yozuv storno (F4.3 qoidasi); qayta tasdiqlansa — yangi versiya.
--                   Lavozimdan statiya aniqlanmasa — EX-03 (ma'muriy, 9420) va ogohlantirish (lavozimni tuzatish yoki buxgalter qayta tasnifi).
--   payroll / tax   PR-25 JShDS: Dt 6710 [E] Kt 6410 [TX JShDS, E]; PR-26 INPS (JShDS ichida, ro'yxat 3577): Dt 6410 Kt 6520 [TX INPS];
--                   PR-27 ijtimoiy soliq: Dt o'sha xarajat hisobvarag'i (statiya EX-06) Kt 6520 [TX Ijtimoiy soliq]. Faqat Direktor
--                   sozlamasi yoqilgan oylarda (fin_org.extra.payTax: «dan» oyi, ixtiyoriy «gacha» oyi, stavkalar %, JShDS va ijtimoiy
--                   soliqdan ozod xodimlar — 378-16 ariza, xorijiy o'qituvchilar 483-modda 68-qism). Standart holat — o'chiq: FD-44 tasdig'igacha
--                   soliqlar qo'lda (MC-5). Summalar so'mgacha yaxlitlanadi; INPS ≤ JShDS. Qulflangan oyning soliq yozuvi o'zgarmaydi
--                   (sozlama yoki ozodlik keyin o'zgarsa — faqat ochiq oylar qayta hisoblanadi). (audit 2026-12-17, R6-4) Tasdiqlangan
--                   oyda JShDS — vedomost qatorida muhrlangani (payroll_lines.pit), sozlamadan faqat ijtimoiy soliq qayta hisoblanadi.
--   Muammolar: vedomosti tasdiqlanmagan tugagan oy (maosh yoki avans berilgan) — ogohlantirish; vedomost qatori xodim kartasiga
--   bog'lanmagan — ogohlantirish (E tahlilisiz yoziladi).
-- Oy yopish (MC-1, fin-gl-close.sql): «payroll» bandi — oyda maosh / avans yoki vedomost bo'lsa, vedomost tasdiqlangan bo'lishi shart.
-- RPC: fin_gl_payroll_state(p) — o'qish (Direktor, Moliya menejeri, buxgalter; ismlar faqat Direktorga — FD-28);
--      fin_gl_payroll_tax_set(p) — soliq sozlamasi (faqat Direktor).
-- Kartadan to'langan avans va maosh bank ko'chirmasida bitta qator bo'lsa (xodimlarga bo'linmagan) — 4210 / 6710 xodim tahlilisiz qoladi
--   (bo'lish — qo'lda jurnal, F4.8).
-- =====================================================================================================================

-- ---------- Sozlama va hisob ----------
create or replace function app.fin_gl_pay_cfg() returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select case when jsonb_typeof(o.extra -> 'payTax') = 'object' then o.extra -> 'payTax' end
                     from public.fin_org o where o.id = 'main'), '{}'::jsonb)
$$;
revoke all on function app.fin_gl_pay_cfg() from public, anon, authenticated;

-- Xodim kartasi kaliti (kassa tomoni kaliti bilan bir xil)
create or replace function app.fin_gl_pay_ref(p_type text, p_ref text) returns text
language sql immutable set search_path = public, app, pg_temp as $$
  select case when coalesce(btrim(p_ref), '') = '' then null
              when p_type = 'teacher' then 'teachers:' || btrim(p_ref) else 'staff:' || btrim(p_ref) end
$$;
revoke all on function app.fin_gl_pay_ref(text, text) from public, anon, authenticated;

-- Hisoblangan ish haqi (RP-09 maosh taqsimoti bilan bir xil formula)
create or replace function app.fin_gl_pay_amt(p_gross numeric, p_ded numeric, p_sub numeric) returns numeric
language sql immutable set search_path = public, app, pg_temp as $$
  select round(greatest(0, coalesce(p_gross, 0) - coalesce(p_ded, 0)) + coalesce(p_sub, 0))
$$;
revoke all on function app.fin_gl_pay_amt(numeric, numeric, numeric) from public, anon, authenticated;

-- Shu oy uchun soliqlar avtomatikmi
create or replace function app.fin_gl_pay_tax_on(p_m text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(c ->> 'from', '') ~ '^\d{4}-(0[1-9]|1[0-2])$' and p_m >= c ->> 'from'
         and (coalesce(c ->> 'to', '') = '' or p_m <= c ->> 'to')
    from (select app.fin_gl_pay_cfg() as c) x
$$;
revoke all on function app.fin_gl_pay_tax_on(text) from public, anon, authenticated;

-- (audit 2026-12-15, A2-F2) Xodimning shu oy JShDS'i — vedomostda ish haqidan USHLAB QOLINADI (payroll_submit muhrlaydi: payroll_lines.pit;
--   to'lanadigan, to'lov chegarasi va keyingi oy qoldig'i shunchaga kam). Formula quyidagi app.fin_gl_pay_rows dagi soliq yozuvi (Dt 6710
--   Kt 6410) bilan AYNAN bir xil: soliqlar avtomatik oyda, JShDS'dan ozod bo'lmagan xodimga, hisoblangan ish haqi > 0 dan — aks holda 0.
--   O'zbekiston qoidasi (SK 381, F6.3 «qo'lga» ustuni): maosh hisoblangan (gross) summada kelishiladi, ish beruvchi JShDS'ni ushlab qoladi.
create or replace function app.payroll_pit(p_m text, p_type text, p_ref text, p_gross numeric, p_ded numeric, p_sub numeric) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when app.fin_gl_pay_tax_on(p_m) and a.amt > 0
                   and not ((case when jsonb_typeof(c.j -> 'noPit') = 'array' then c.j -> 'noPit' else '[]'::jsonb end)
                            ? coalesce(app.fin_gl_pay_ref(p_type, p_ref), ''))
              then round(a.amt * coalesce(nullif(c.j ->> 'pit', '')::numeric, 0) / 100) else 0 end
    from (select app.fin_gl_pay_cfg() as j) c cross join (select app.fin_gl_pay_amt(p_gross, p_ded, p_sub) as amt) a
$$;
revoke all on function app.payroll_pit(text, text, text, numeric, numeric, numeric) from public, anon, authenticated;

-- Oy vedomosti qatorlari → hisob (tasdiq holatidan qat'i nazar; chaqiruvchi tekshiradi).
--   (audit 2026-12-17, R6-4) TASDIQLANGAN vedomostda JShDS — qatorda muhrlangani (payroll_lines.pit: payroll_submit ushlab qolgan, xodim
--   qo'liga shunchaga kam berilgan), INPS — undan (JShDS ichida); soliq sozlamasidan qayta hisoblanmaydi. Avval har sverkada joriy sozlamadan
--   qayta hisoblanardi: tasdiqdan keyin xodim ozod qilinsa (yoki stavka o'zgarsa) ochiq oyning soliq yozuvi qayta yozilib, 6410 / 6710
--   haqiqatda ushlangan va to'langan summadan ajralib qolardi (6710 xodim qoldig'i maosh hisobi bilan mos kelmasdi). Ushlangani noto'g'ri
--   bo'lsa — fin-paytax pit_withheld xatosi: oy qayta ochilib, qayta yuboriladi (shunda yangi JShDS muhrlanadi va bu yerga o'tadi).
--   Ijtimoiy soliq (ish beruvchi xarajati, xodim summasiga ta'sir qilmaydi) — avvalgidek sozlamadan; tasdiqlanmagan oy (ko'rinish) — sozlamadan.
create or replace function app.fin_gl_pay_rows(p_m text)
returns table (e text, ptype text, pid text, art text, acc text, amt numeric, pit numeric, inps numeric, soc numeric, guess boolean)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with c as (select app.fin_gl_pay_cfg() as j),
  t as (select app.fin_gl_pay_tax_on(p_m) as tax,
               coalesce(nullif(c.j ->> 'pit', '')::numeric, 0) as rp, coalesce(nullif(c.j ->> 'inps', '')::numeric, 0) as ri,
               coalesce(nullif(c.j ->> 'social', '')::numeric, 0) as rs,
               case when jsonb_typeof(c.j -> 'noPit') = 'array' then c.j -> 'noPit' else '[]'::jsonb end as np,
               case when jsonb_typeof(c.j -> 'noSocial') = 'array' then c.j -> 'noSocial' else '[]'::jsonb end as ns
          from c),
  r as (select exists (select 1 from public.payroll_runs pr where pr.id = p_m and pr.status = 'approved') as appr),
  l as (select pl."personType" as ptype, pl."personId" as pid, app.fin_gl_pay_ref(pl."personType", pl."refId") as e,
               app.fin_pos_article(pl."personType", st.position) as art0,
               app.fin_gl_pay_amt(pl.gross, pl.deduction, pl."subBonus") as amt, pl.pit as lpit
          from public.payroll_lines pl
          left join public.staff st on pl."personType" = 'staff' and st.id = pl."refId"
         where pl."runId" = p_m)
  select l.e, l.ptype, l.pid, coalesce(l.art0, 'EX-03'), app.fin_gl_art_acc(coalesce(l.art0, 'EX-03')), l.amt,
         x.pit, case when x.pit > 0 then least(x.pit, round(l.amt * t.ri / 100)) else 0 end,
         case when t.tax and not (t.ns ? coalesce(l.e, '')) then round(l.amt * t.rs / 100) else 0 end,
         l.art0 is null
    from l cross join t cross join r
    cross join lateral (select case when r.appr then greatest(0, round(coalesce(l.lpit, 0)))
                                    when t.tax and not (t.np ? coalesce(l.e, '')) then round(l.amt * t.rp / 100) else 0 end as pit) x
   where l.amt > 0
$$;
revoke all on function app.fin_gl_pay_rows(text) from public, anon, authenticated;

-- ---------- Sverka manbasi ----------
--   pg_temp.gl_want / gl_prob — app.fin_gl_sync_want yaratadi (F4.3).
create or replace function app.fin_gl_payroll_want(p_start date, p_today date) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  r record; x record; v_day date; v_acc jsonb; v_tax jsonb; v_n int; v_bad int; v_an jsonb; v_cur text; v_cl jsonb;
begin
  for r in select pr.id as m from public.payroll_runs pr
            where pr.status = 'approved' and pr.id ~ '^\d{4}-(0[1-9]|1[0-2])$' order by pr.id loop
    v_day := ((r.m || '-01')::date + interval '1 month' - interval '1 day')::date;
    if v_day < p_start or v_day > p_today then continue; end if;
    v_acc := '[]'::jsonb; v_tax := '[]'::jsonb; v_n := 0; v_bad := 0;
    for x in select * from app.fin_gl_pay_rows(r.m) order by pid loop
      if x.acc is null then v_bad := v_bad + 1; continue; end if;
      if x.e is null then
        perform app.fin_gl_prob('payroll_no_card', 'warn', 'payroll', r.m || ':' || x.pid, v_day, x.amt,
          'Vedomost qatori xodim kartasiga bog''lanmagan — xodim tahlilisiz yozildi (oy yopishda avans bilan hisobga olinmaydi)');
      end if;
      if x.guess then
        perform app.fin_gl_prob('payroll_pos', 'warn', 'payroll', r.m || ':' || x.pid, v_day, x.amt,
          'Lavozimdan xarajat statiyasi aniqlanmadi — EX-03 (ma''muriy xodimlar, 9420) deb yozildi: lavozimni tuzating yoki buxgalter qayta tasniflasin');
      end if;
      v_an := jsonb_build_object('E', x.e, 'M', r.m);
      v_acc := v_acc || app.fin_gl_ln(x.acc, x.amt, 0, x.art, v_an) || app.fin_gl_ln('6710', 0, x.amt, null, v_an);
      if x.pit > 0 then
        v_tax := v_tax || app.fin_gl_ln('6710', x.pit, 0, null, v_an)
                       || app.fin_gl_ln('6410', 0, x.pit, null, v_an || jsonb_build_object('TX', 'JShDS'));
      end if;
      if x.inps > 0 then
        v_tax := v_tax || app.fin_gl_ln('6410', x.inps, 0, null, v_an || jsonb_build_object('TX', 'JShDS'))
                       || app.fin_gl_ln('6520', 0, x.inps, null, v_an || jsonb_build_object('TX', 'INPS'));
      end if;
      if x.soc > 0 then
        v_tax := v_tax || app.fin_gl_ln(x.acc, x.soc, 0, 'EX-06', v_an)
                       || app.fin_gl_ln('6520', 0, x.soc, null, v_an || jsonb_build_object('TX', 'Ijtimoiy soliq'));
      end if;
      v_n := v_n + 1;
    end loop;
    if v_bad > 0 then
      perform app.fin_gl_prob('payroll_no_account', 'error', 'payroll', r.m, v_day, null,
        'Maosh statiyasi uchun bosh kitob hisobvarag''i yo''q (' || v_bad || ' qator) — oy maoshi yozilmadi');
      continue;
    end if;
    if v_n > 0 then
      insert into pg_temp.gl_want values ('payroll', r.m, 'accr', v_day, true,
        'Ish haqi hisoblandi: ' || r.m || ' vedomosti (' || v_n || ' xodim)', v_acc);
    end if;
    -- soliqlar: qulflangan oyda mavjud yozuv o'zgarmaydi
    v_cur := null;
    if exists (select 1 from public.gl_periods p where p.id = r.m and p.status = 'locked') then
      select e.id into v_cur from public.gl_entries e
       where e."sourceType" = 'payroll' and e."sourceId" = r.m and e."sourceKind" = 'tax'
         and not exists (select 1 from public.gl_entries z where z."reversalOf" = e.id)
       order by e."sourceVer" desc limit 1;
    end if;
    if v_cur is not null then
      select coalesce(jsonb_agg(jsonb_build_object('account', l.account, 'debit', l.debit, 'credit', l.credit, 'articleId', l."articleId",
                                                   'analytics', l.analytics) order by l."lineNo"), '[]'::jsonb)
        into v_cl from public.gl_lines l where l."entryId" = v_cur;
      insert into pg_temp.gl_want values ('payroll', r.m, 'tax', v_day, true, 'Ish haqidan soliqlar: ' || r.m || ' vedomosti', v_cl);
    elsif jsonb_array_length(v_tax) > 0 then
      insert into pg_temp.gl_want values ('payroll', r.m, 'tax', v_day, true,
        'Ish haqidan soliqlar (JShDS, INPS, ijtimoiy soliq): ' || r.m || ' vedomosti', v_tax);
    end if;
  end loop;
  -- tugagan oy: maosh / avans berilgan yoki vedomost bor, lekin tasdiqlanmagan
  for r in select distinct q.m from (
             select pr.id as m from public.payroll_runs pr where pr.status <> 'approved'
             union select s.month from public.salary_payments s
             union select coalesce(nullif(a.month, ''), left(coalesce(a.date, ''), 7)) from public.staff_advances a) q
            where coalesce(q.m, '') ~ '^\d{4}-(0[1-9]|1[0-2])$'
              and not exists (select 1 from public.payroll_runs pr where pr.id = q.m and pr.status = 'approved') loop
    v_day := ((r.m || '-01')::date + interval '1 month' - interval '1 day')::date;
    if v_day < p_start or v_day > p_today then continue; end if;
    perform app.fin_gl_prob('payroll_unapproved', 'warn', 'payroll', r.m, v_day, null,
      'Oy vedomosti tasdiqlanmagan — ish haqi bosh kitobda hisoblanmadi (oy yopishdan oldin HR tasdiqlasin)');
  end loop;
end $$;
revoke all on function app.fin_gl_payroll_want(date, date) from public, anon, authenticated;

-- ---------- RPC ----------
-- Holat: p = {month?}. Oy berilmasa — eng so'nggi tasdiqlangan tugagan oy (bo'lmasa — o'tgan oy).
create or replace function public.fin_gl_payroll_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_m text := nullif(btrim(coalesce(p ->> 'month', '')), ''); v_today date := app.fin_today(); v_start date := app.fin_gl_start();
  v_dir boolean := app.is_admin(); v_day date; v_run public.payroll_runs%rowtype; v_cfg jsonb := app.fin_gl_pay_cfg();
  v_rows jsonb; v_tot jsonb; v_art jsonb; v_ent jsonb := '{}'::jsonb; v_names jsonb; k text; v_e record;
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: maosh yozuvlarini Direktor, Moliya menejeri yoki buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is not null and jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if v_m is null then
    select pr.id into v_m from public.payroll_runs pr
     where pr.status = 'approved' and pr.id ~ '^\d{4}-(0[1-9]|1[0-2])$'
       and ((pr.id || '-01')::date + interval '1 month' - interval '1 day')::date <= v_today
     order by pr.id desc limit 1;
    v_m := coalesce(v_m, to_char(v_today - interval '1 month', 'YYYY-MM'));
  end if;
  if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:pay_month';
  end if;
  v_day := ((v_m || '-01')::date + interval '1 month' - interval '1 day')::date;
  select * into v_run from public.payroll_runs pr where pr.id = v_m;

  select coalesce(jsonb_agg(jsonb_build_object('e', r.e, 'type', r.ptype, 'pid', r.pid, 'art', r.art, 'account', r.acc, 'amount', r.amt,
                                               'pit', r.pit, 'inps', r.inps, 'social', r.soc, 'guess', r.guess,
                                               'noPit', coalesce(v_cfg -> 'noPit', '[]'::jsonb) ? coalesce(r.e, ''),
                                               'noSocial', coalesce(v_cfg -> 'noSocial', '[]'::jsonb) ? coalesce(r.e, ''))
                            order by r.art, r.pid), '[]'::jsonb),
         jsonb_build_object('n', count(*), 'amount', coalesce(sum(r.amt), 0), 'pit', coalesce(sum(r.pit), 0),
                            'inps', coalesce(sum(r.inps), 0), 'social', coalesce(sum(r.soc), 0))
    into v_rows, v_tot from app.fin_gl_pay_rows(v_m) r;
  select coalesce(jsonb_agg(jsonb_build_object('art', a.art, 'name', coalesce(f."nameUz", a.art), 'account', a.acc, 'n', a.n,
                                               'amount', a.amt, 'social', a.soc) order by a.art), '[]'::jsonb)
    into v_art
    from (select r.art, r.acc, count(*) as n, sum(r.amt) as amt, sum(r.soc) as soc from app.fin_gl_pay_rows(v_m) r group by 1, 2) a
    left join public.fin_articles f on f.id = a.art;
  -- bosh kitobdagi amaldagi versiyalar
  foreach k in array array['accr', 'tax'] loop
    select e.id, e.year, e.no, e.day, e."sourceVer" as ver, e.amount into v_e from public.gl_entries e
     where e."sourceType" = 'payroll' and e."sourceId" = v_m and e."sourceKind" = k
       and not exists (select 1 from public.gl_entries z where z."reversalOf" = e.id)
     order by e."sourceVer" desc limit 1;
    if found then
      v_ent := v_ent || jsonb_build_object(k, jsonb_build_object('id', v_e.id, 'year', v_e.year, 'no', v_e.no, 'day', v_e.day, 'ver', v_e.ver,
                                                                 'amount', v_e.amount));
    end if;
  end loop;
  if v_dir then
    select coalesce(jsonb_object_agg(x.e, x.name), '{}'::jsonb) into v_names from (
      select distinct r.e, coalesce(case when r.ptype = 'teacher' then (select t.name from public.teachers t where 'teachers:' || t.id = r.e)
                                         else (select s.name from public.staff s where 'staff:' || s.id = r.e) end, '') as name
        from app.fin_gl_pay_rows(v_m) r where r.e is not null) x;
  end if;
  return jsonb_build_object(
    'month', v_m, 'day', v_day, 'today', v_today, 'glStart', v_start, 'ended', v_day <= v_today, 'inGl', v_day >= v_start,
    'run', case when v_run.id is null then null else jsonb_build_object('status', v_run.status, 'approvedAt', v_run."approvedAt") end,
    'months', (select coalesce(jsonb_agg(jsonb_build_object('month', pr.id, 'status', pr.status) order by pr.id desc), '[]'::jsonb)
                 from (select * from public.payroll_runs x where x.id ~ '^\d{4}-(0[1-9]|1[0-2])$' order by x.id desc limit 24) pr),
    'locked', exists (select 1 from public.gl_periods g where g.id = v_m and g.status = 'locked'),
    'tax', jsonb_build_object('on', app.fin_gl_pay_tax_on(v_m), 'from', v_cfg -> 'from', 'to', v_cfg -> 'to', 'pit', v_cfg -> 'pit',
                              'inps', v_cfg -> 'inps', 'social', v_cfg -> 'social', 'noPit', coalesce(v_cfg -> 'noPit', '[]'::jsonb),
                              'noSocial', coalesce(v_cfg -> 'noSocial', '[]'::jsonb), 'setAt', v_cfg -> 'setAt'),
    'totals', v_tot, 'byArticle', v_art, 'people', v_rows, 'entries', v_ent,
    'synced', jsonb_build_object(
      'accr', case when v_run.status is distinct from 'approved' or v_day > v_today or v_day < v_start then null
                   else coalesce((v_ent #>> '{accr,amount}')::numeric, 0) = (v_tot ->> 'amount')::numeric end,
      'tax', case when v_run.status is distinct from 'approved' or v_day > v_today or v_day < v_start then null
                  else coalesce((v_ent #>> '{tax,amount}')::numeric, 0)
                       = (v_tot ->> 'pit')::numeric + (v_tot ->> 'inps')::numeric + (v_tot ->> 'social')::numeric end),
    'problems', (select coalesce(jsonb_agg(jsonb_build_object('kind', g.kind, 'level', g.level, 'sourceId', g."sourceId", 'amount', g.amount,
                                                              'message', g.message) order by g.level, g.key), '[]'::jsonb)
                   from (select * from public.gl_sync_problems g where g."resolvedAt" is null and g."sourceType" = 'payroll'
                           and (g."sourceId" = v_m or g."sourceId" like v_m || ':%') order by g.key limit 200) g),
    'masked', not v_dir, 'names', v_names, 'canSet', v_dir, 'canSync', v_dir or app.is_accountant());
end $$;
revoke all on function public.fin_gl_payroll_state(jsonb) from public, anon;
grant execute on function public.fin_gl_payroll_state(jsonb) to authenticated;

-- Soliq sozlamasi (faqat Direktor): p = {from, to, pit, inps, social, noPit[], noSocial[]}. from bo'sh — soliqlar avtomatik emas.
create or replace function public.fin_gl_payroll_tax_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_from text; v_to text; v_r jsonb := '{}'::jsonb; k text; v_num numeric; v_list jsonb; x text;
begin
  if not app.is_admin() then
    raise exception 'Ruxsat yo''q: maosh soliqlari sozlamasini faqat Direktor o''zgartiradi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if exists (select 1 from jsonb_object_keys(p) j where j not in ('from', 'to', 'pit', 'inps', 'social', 'noPit', 'noSocial')) then
    raise exception 'Noma''lum maydon' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_from := nullif(btrim(coalesce(p ->> 'from', '')), ''); v_to := nullif(btrim(coalesce(p ->> 'to', '')), '');
  if (v_from is not null and v_from !~ '^\d{4}-(0[1-9]|1[0-2])$') or (v_to is not null and v_to !~ '^\d{4}-(0[1-9]|1[0-2])$') then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:pay_month';
  end if;
  if v_to is not null and (v_from is null or v_to < v_from) then
    raise exception '«Gacha» oyi «dan» oyidan oldin bo''lmasin' using errcode = '22023', hint = 'fin:pay_range';
  end if;
  foreach k in array array['pit', 'inps', 'social'] loop
    if p ? k and p -> k <> 'null'::jsonb and coalesce(p ->> k, '') <> '' then
      begin v_num := (p ->> k)::numeric; exception when others then v_num := null; end;
      if v_num is null or v_num = 'NaN'::numeric or v_num < 0 or v_num > 100 or v_num <> round(v_num, 2) then
        raise exception 'Stavka noto''g''ri: % (0 dan 100 gacha, 2 xona)', k using errcode = '22023', hint = 'fin:pay_rate';
      end if;
      v_r := v_r || jsonb_build_object(k, v_num);
    elsif v_from is not null then
      raise exception 'Soliqlar yoqilganda barcha stavkalar kerak (JShDS, INPS, ijtimoiy soliq)' using errcode = '22023', hint = 'fin:pay_rate';
    end if;
  end loop;
  if (v_r ->> 'inps')::numeric > (v_r ->> 'pit')::numeric then
    raise exception 'INPS JShDS ichida — JShDS stavkasidan katta bo''lmaydi' using errcode = '22023', hint = 'fin:pay_rate';
  end if;
  foreach k in array array['noPit', 'noSocial'] loop
    v_list := coalesce(nullif(p -> k, 'null'::jsonb), '[]'::jsonb);
    if jsonb_typeof(v_list) <> 'array' or jsonb_array_length(v_list) > 1000
       or exists (select 1 from jsonb_array_elements(v_list) y where jsonb_typeof(y) <> 'string')
       or (select count(distinct y #>> '{}') from jsonb_array_elements(v_list) y) <> jsonb_array_length(v_list) then
      raise exception 'Ozod xodimlar ro''yxati noto''g''ri' using errcode = '22023', hint = 'fin:pay_exempt';
    end if;
    for x in select y #>> '{}' from jsonb_array_elements(v_list) y loop
      if not ((left(x, 9) = 'teachers:' and exists (select 1 from public.teachers t where t.id = substr(x, 10)))
              or (left(x, 6) = 'staff:' and exists (select 1 from public.staff s where s.id = substr(x, 7)))) then
        raise exception 'Xodim kartasi topilmadi: %', left(x, 60) using errcode = '22023', hint = 'fin:pay_exempt';
      end if;
    end loop;
    v_r := v_r || jsonb_build_object(k, (select coalesce(jsonb_agg(y order by y #>> '{}'), '[]'::jsonb) from jsonb_array_elements(v_list) y));
  end loop;
  v_r := v_r || jsonb_build_object('from', v_from, 'to', v_to, 'setAt', app.fin_now(), 'setBy', app.uid());
  update public.fin_org set extra = extra || jsonb_build_object('payTax', v_r), "updatedAt" = now(), "updatedBy" = app.uid() where id = 'main';
  return jsonb_build_object('ok', true, 'payTax', v_r - 'setBy');
end $$;
revoke all on function public.fin_gl_payroll_tax_set(jsonb) from public, anon;
grant execute on function public.fin_gl_payroll_tax_set(jsonb) to authenticated;
