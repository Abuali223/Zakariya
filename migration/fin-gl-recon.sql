\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-recon.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F4.10 (reliz 44): HISOB SOLISHTIRUVLARI — bosh kitob ↔ yordamchi hisoblar (subledger).
--   Reja: «Solishtiruvlar: 5010 = KO-4; 4010 − 6310; 5710; 4230»; qabul mezoni: «MC-1 talab qiladi».
--
--   Har bo'lim — kalit bo'yicha ikki son: bosh kitob qoldig'i (gl) va yordamchi hisob qoldig'i (sub), farq = gl − sub.
--     cash  5010 [K kassa], oy oxiri: kassa kitobi (KO-4) — oy oxirigacha bo'lgan oxirgi kassa kuni: yopilgan — kun oxiri qoldig'i,
--           ochiq — kunning hozirgi qoldig'i; kassa kuni yo'q — tayyorlangan qayta ishga tushirish summasi (kuni oy oxirigacha bo'lsa)
--           yoki kassaning boshlang'ich qoldig'i. Sinov kassasi hujjatlari bosh kitobga yozilmaydi (CT-20; audit 2026-12-15, GL-1) —
--           uning kassa kitobi solishtirilmaydi; bosh kitobda sinov kassasi kaliti bo'lsa (eski / begona yozuv) — qator «test» belgisi
--           bilan ko'rsatiladi, MC-1 da sanalmaydi.
--     ch    5710 [CH kanal], oy oxiri: F3.4 kanal oyining chiqish qoldig'i (app.fin_ch_month). KO-2 «Bankka topshirish» yozuvida
--           kanal kaliti yo'q (kassa hujjati tahlili) — bunday 5710 qatorlari inkassatsiya kanali (cit) deb olinadi.
--     acc   4230 [E hisobdor], oy oxiri: kassa — berilgan avanslar − naqd qaytim − avans hisobotlarining 4230 qismi (kassa_acc_part;
--           barcha kassalar, oy oxirigacha o'tkazilgan hujjatlar); korporativ karta (F3.5) — sarf qatorlari (chiqim, OP-04 / EX-40 emas)
--           − sotuvchi qaytargan pul (kirim OP-06) − kartaga biriktirilgan o'tkazilgan cheklar (xarajat hujjati, usuli karta).
--     st    4010 − 6310 [S o'quvchi], BUGUNGI holat: o'quvchi kartochkasi — hisoblangan (hisoblanish kuni bugungacha) fakturalar qarzi
--           (summa − to'langan; to'langan faktura — ortiqcha to'lov bo'lsa manfiy) − hali hisoblanmagan fakturalarga oldindan to'langan
--           − avans (student_credit). Kartochka o'tgan sana holatini saqlamaydi, shuning uchun bosh kitob ham bugungacha olinadi
--           (oy oxiridan keyingi harakat ikki tomonda ham bor; MC-6 qayta tasnifi 4010 − 6310 sofini o'zgartirmaydi).
--   Faqat qoldig'i yoki farqi bor kalitlar. Farq 0 dan farq qilsa — sabab: sverka yoki kassa hujjati bosh kitobga yozilmagan,
--   boshlang'ich qoldiq noto'g'ri, qo'lda jurnal yordamchi hisobsiz yozilgan va h.k. — buxgalter qo'lda jurnal (F4.8) yoki manbani
--   tuzatadi.
--   MC-1: «recon» bandi (fin-gl-close.sql) — farqlar soni; farq bo'lsa — xato, oy qulfini to'xtatadi (yopishni ishga tushirishni emas:
--   yopish yozuvlari baribir qayta hisoblanadi).
-- RPC: fin_gl_recon({month}) — o'qish huquqi (Direktor, Moliya menejeri, buxgalter); ismlar faqat Direktorga (FD-28).
-- =====================================================================================================================

-- Hisoblash: pg_temp.gl_recon (sec, key, gl, sub, test). p_to — oy oxiri.
create or replace function app.fin_gl_recon_calc(p_to date) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_today date := app.fin_today(); v_m date := date_trunc('month', p_to)::date; k record; v numeric; c record;
        v_did text; v_day date; v_st text; v_close numeric;
begin
  if to_regclass('pg_temp.gl_recon') is null then
    create temp table gl_recon (sec text, key text, gl numeric not null default 0, sub numeric not null default 0, test boolean not null default false)
      on commit drop;
    create temp table gl_recon_raw (sec text, key text, gl numeric not null default 0, sub numeric not null default 0) on commit drop;
  end if;
  truncate pg_temp.gl_recon; truncate pg_temp.gl_recon_raw;

  -- ===== bosh kitob =====
  insert into pg_temp.gl_recon_raw (sec, key, gl)
  select case l.account when '5010' then 'cash' when '5710' then 'ch' when '4230' then 'acc' else 'st' end,
         coalesce(case l.account when '5010' then l.analytics ->> 'K' when '5710' then coalesce(nullif(l.analytics ->> 'CH', ''), 'cit')
                                 when '4230' then l.analytics ->> 'E' else l.analytics ->> 'S' end, ''),
         sum(l.debit - l.credit)
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where (l.account in ('5010', '5710', '4230') and e.day <= p_to) or l.account in ('4010', '6310')
   group by 1, 2;

  -- ===== 5010: KO-4 (sinov kassasisiz — uning hujjatlari bosh kitobga yozilmaydi; audit 2026-12-15, GL-1) =====
  for k in select * from public.cash_desks x where not coalesce(x."isTest", false) order by x.id loop
    v := null; v_did := null; v_day := null;
    select x.id, x.day, x.status, x.closing into v_did, v_day, v_st, v_close
      from public.cash_days x where x.desk = k.id and x.day <= p_to order by x.day desc limit 1;
    if v_did is not null then
      v := case when v_st = 'open' then app.kassa_day_balance(v_did) else v_close end;
    end if;
    if k."restartDay" is not null and k."restartDay" <= p_to and (v_day is null or k."restartDay" > v_day) then
      v := k."restartAmount";
    elsif v_did is null then
      v := k."openingAmount";
    end if;
    insert into pg_temp.gl_recon_raw (sec, key, sub) values ('cash', k.id, coalesce(v, 0));
  end loop;

  -- ===== 5710: kanal oyi =====
  for c in select x.id from public.fin_channels x where x."startMonth" <= v_m order by x.id loop
    insert into pg_temp.gl_recon_raw (sec, key, sub)
    values ('ch', c.id, coalesce((app.fin_ch_month(c.id, v_m) ->> 'closing')::numeric, 0));
  end loop;

  -- ===== 4230: kassa avanslari va korporativ karta =====
  insert into pg_temp.gl_recon_raw (sec, key, sub)
  select 'acc', x."partyId", sum(case when x.op = 'out_accountable' then x.amount else -app.kassa_acc_part(x.id, x.op, x.amount) end)
    from public.cash_docs x
   where x."partyType" = 'employee' and coalesce(x."partyId", '') <> '' and x.status = 'posted'
     and x.op in ('out_accountable', 'in_acc_return', 'nc_adv_report') and x."businessDay" <= p_to
   group by 2;
  insert into pg_temp.gl_recon_raw (sec, key, sub)
  select 'acc', coalesce(b.holder, ''), sum(case when l.dir = 'out' then l.amount else -l.amount end)
    from public.fin_bank_lines l join public.fin_bank_accounts b on b.id = l."accountId" and b.kind = 'card'
   where l.day <= p_to
     and ((l.dir = 'out' and coalesce(l."articleId", '') not in ('OP-04', 'EX-40')) or (l.dir = 'in' and l."articleId" = 'OP-06'))
   group by 2;
  insert into pg_temp.gl_recon_raw (sec, key, sub)
  select 'acc', coalesce(b.holder, ''), -sum(x.amount)
    from public.fin_exp_docs x
    join public.fin_bank_lines l on l."linkSrc" = 'exp' and l."linkId" = x.id
    join public.fin_bank_accounts b on b.id = l."accountId" and b.kind = 'card'
   where x.status = 'posted' and x.method = 'card' and x.date <= p_to
   group by 2;

  -- ===== 4010 − 6310: o'quvchi kartochkasi (bugun) =====
  insert into pg_temp.gl_recon_raw (sec, key, sub)
  select 'st', i.sid,
         sum(case when i.day <= v_today then case when i.st = 'paid' then least(i.amt - i.paid, 0) else i.amt - i.paid end
                  else -case when i.st = 'paid' then greatest(i.paid, i.amt) else i.paid end end)
    from (select x."studentId" as sid, coalesce(x.amount, 0) as amt, coalesce(x."paidAmount", 0) as paid, coalesce(x.status, '') as st,
                 case when to_char(greatest((x.month || '-01')::date, coalesce(app.fin_text_day(x."billedFrom"), (x.month || '-01')::date)), 'YYYY-MM') = x.month
                      then greatest((x.month || '-01')::date, coalesce(app.fin_text_day(x."billedFrom"), (x.month || '-01')::date))
                      else (x.month || '-01')::date end as day
            from public.invoices x
           where coalesce(x.status, '') not in ('canceled', 'cancelled', 'reversed') and coalesce(x."studentId", '') <> ''
             and coalesce(x.month, '') ~ '^\d{4}-(0[1-9]|1[0-2])$') i
   group by 2;
  insert into pg_temp.gl_recon_raw (sec, key, sub)
  select 'st', s.id, -sum(coalesce(s.credit, 0)) from public.student_credit s where coalesce(s.credit, 0) <> 0 group by 2;

  insert into pg_temp.gl_recon (sec, key, gl, sub, test)
  select r.sec, r.key, sum(r.gl), sum(r.sub),
         r.sec = 'cash' and coalesce((select x."isTest" from public.cash_desks x where x.id = r.key), false)
    from pg_temp.gl_recon_raw r group by r.sec, r.key having sum(r.gl) <> 0 or sum(r.sub) <> 0;
end $$;
revoke all on function app.fin_gl_recon_calc(date) from public, anon, authenticated;

-- MC-1 bandi: farqli kalitlar soni (sinov kassasisiz), bo'limlar bo'yicha; ismsiz.
create or replace function app.fin_gl_recon_mc1(p_m text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_to date := ((p_m || '-01')::date + interval '1 month' - interval '1 day')::date; v_n int; v_s numeric; v_by jsonb;
begin
  perform app.fin_gl_recon_calc(v_to);
  select count(*), coalesce(sum(abs(r.gl - r.sub)), 0) into v_n, v_s from pg_temp.gl_recon r where r.gl <> r.sub and not r.test;
  select coalesce(jsonb_object_agg(z.sec, z.n), '{}'::jsonb) into v_by
    from (select r.sec, count(*) as n from pg_temp.gl_recon r where r.gl <> r.sub and not r.test group by 1) z;
  return jsonb_build_object('code', 'recon', 'gate', 'lock', 'n', v_n, 'sum', v_s, 'sections', v_by,
                            'level', case when v_n = 0 then 'ok' else 'error' end);
end $$;
revoke all on function app.fin_gl_recon_mc1(text) from public, anon, authenticated;

-- ---------- RPC ----------
--   Javob: { month, from, to, today, period, ok, bad, sum, masked, sections: { cash | ch | acc | st: { asOf, n, bad, gl, sub, diff, rows } }, names }
--   rows: { key, gl, sub, diff, test? } — kassa va kanal: hammasi; hisobdor va o'quvchi: faqat farqlilari (≤ 200, katta farq birinchi).
--   names — faqat Direktorga: { S: {id: ism}, E: {…} } (kassa va kanal nomlari — hammaga: desks, channels).
create or replace function public.fin_gl_recon(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_m text; v_f date; v_t date; v_today date := app.fin_today(); v_dir boolean := app.is_admin(); v_sec jsonb := '{}'::jsonb; s text;
  v_bad int; v_sum numeric;
begin
  perform app.fin_gl_rep_rights();
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_m := nullif(btrim(coalesce(p ->> 'month', '')), '');
  if v_m is null then
    -- Standart — o'tgan oy; bosh kitobning birinchi oyida (o'tgan oy boshlanishdan oldin) — joriy birinchi oy, shunda varaq xato bilan ochilmaydi.
    v_m := to_char(date_trunc('month', v_today) - interval '1 month', 'YYYY-MM');
    if (v_m || '-01')::date < date_trunc('month', app.fin_gl_start())::date and date_trunc('month', app.fin_gl_start())::date <= v_today then
      v_m := to_char(app.fin_gl_start(), 'YYYY-MM');
    end if;
  end if;
  if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_recon_month';
  end if;
  v_f := (v_m || '-01')::date; v_t := (v_f + interval '1 month - 1 day')::date;
  if v_f < date_trunc('month', app.fin_gl_start())::date then
    raise exception 'Oy bosh kitob boshlanishidan oldin' using errcode = '22023', hint = 'fin:gl_before_start';
  end if;
  if v_f > v_today then
    raise exception 'Oy hali boshlanmagan' using errcode = '22023', hint = 'fin:gl_future';
  end if;
  perform app.fin_gl_recon_calc(v_t);
  foreach s in array array['cash', 'ch', 'acc', 'st'] loop
    v_sec := v_sec || jsonb_build_object(s, (
      select jsonb_build_object(
               'asOf', case when s = 'st' then v_today else least(v_t, v_today) end,
               'n', count(*), 'bad', count(*) filter (where r.gl <> r.sub and not r.test),
               'gl', coalesce(sum(r.gl) filter (where not r.test), 0), 'sub', coalesce(sum(r.sub) filter (where not r.test), 0),
               'diff', coalesce(sum(r.gl - r.sub) filter (where not r.test), 0),
               'rows', coalesce((select jsonb_agg(jsonb_build_object('key', z.key, 'gl', z.gl, 'sub', z.sub, 'diff', z.gl - z.sub)
                                                  || case when z.test then '{"test":true}'::jsonb else '{}'::jsonb end
                                                  order by abs(z.gl - z.sub) desc, z.key)
                                  from (select * from pg_temp.gl_recon y
                                         where y.sec = s and (s in ('cash', 'ch') or y.gl <> y.sub)
                                         order by abs(y.gl - y.sub) desc, y.key limit 200) z), '[]'::jsonb))
        from pg_temp.gl_recon r where r.sec = s));
  end loop;
  select count(*), coalesce(sum(abs(r.gl - r.sub)), 0) into v_bad, v_sum from pg_temp.gl_recon r where r.gl <> r.sub and not r.test;
  return jsonb_build_object('month', v_m, 'from', v_f, 'to', v_t, 'today', v_today,
    'period', coalesce((select g.status from public.gl_periods g where g.id = v_m), 'open'),
    'ok', v_bad = 0, 'bad', v_bad, 'sum', v_sum, 'sections', v_sec, 'masked', not v_dir,
    'desks', coalesce((select jsonb_object_agg(x.id, x.name) from public.cash_desks x), '{}'::jsonb),
    'channels', coalesce((select jsonb_object_agg(x.id, x.name) from public.fin_channels x), '{}'::jsonb),
    'names', case when v_dir then app.fin_gl_rep_names(coalesce((
               select jsonb_agg(jsonb_build_object(case r.sec when 'st' then 'S' else 'E' end, r.key))
                 from pg_temp.gl_recon r where r.sec in ('st', 'acc') and r.key <> '' and r.gl <> r.sub), '[]'::jsonb)) end);
end $$;
revoke all on function public.fin_gl_recon(jsonb) from public, anon;
grant execute on function public.fin_gl_recon(jsonb) to authenticated;
