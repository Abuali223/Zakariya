\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-card.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-card.sql — MOLIYA ISH REJASI, 3-BOSQICH (F3.5): KORPORATIV KARTA (5530 / 4230).
--   Reja: «Korporativ karta (5530 / 4230)»; qabul mezoni: «Karta xarajat emas». FD-35 (standart): alohida karta hisobi bo'lsa
--   5530 + 4230; FD-04: korporativ karta — 5530; PR-39: to'ldirish Dt 5530 Kt 5110, sarf Dt 4230 Kt 5530; FD-14: karta sarfi
--   hisoboti — 10 maktab ish kuni (sozlama fin_org.extra.cardDays, 1–30), muddati o'tsa ogohlantirish.
--   Qanday ishlaydi:
--     — karta — «🏦 Bank ko'chirmasi»dagi hisob, turi «korporativ karta» (fin_bank_accounts.kind = 'card') va egasi — hisobdor
--       xodim (holder); kartaning ko'chirmasi F3.2 dagidek yuklanadi;
--     — karta qatorlari xarajat emas (app.fin_card_art_ok — fin-bank.sql): chiqim — OP-06 (hisobdor sarfi, Dt 4230 Kt 5530),
--       OP-04 (kartadan o'z hisobiga qaytarish) yoki EX-40 (bank xizmati — haqiqiy xarajat); kirim — OP-04 (to'ldirish) yoki
--       OP-06 (sotuvchi qaytargan pul). Tizim tavsiyasi ham shu: do'kon nomidan chiqqan EX o'rniga OP-06 (fin_bank_autorun);
--       qo'lda belgilash (fin_bank_line_set) va bazaning o'zi (trg_fin_card_line_guard) boshqa statiyani rad etadi (fin:card_article);
--     — xarajat — chek: «Buxgalteriya» xarajat hujjati, usuli korporativ karta (fin_exp_docs.method = 'card'; Dt EX Kt 4230 —
--       avans hisoboti o'rnida). Chek sarf qatoriga biriktiriladi (linkSrc 'exp', summa teng, ±30 kun; har chek bitta qatorga) —
--       qator statiyasi OP-06 qoladi; avtomatik moslash (±3 kun) — F3.3 qoidasi bilan;
--     — hisobot qilinmagan sarf (karta bo'yicha 4230): chek biriktirilmagan sarf qatorlari − sotuvchi qaytargan pul (eng eski
--       sarfdan, FIFO); muddati o'tgani — sarfdan keyin cardDays maktab ish kunidan ko'p o'tgan (app.school_days).
--   RPC: fin_card_state() — kartalar ro'yxati (egasi, qoldiq, hisobot qilinmagan sarf, muddati o'tgani); fin_card_detail(hisob) —
--     hisobot qilinmagan sarflar (FIFO, yoshi), oxirgi hisobot qilinganlar, qaytgan pul va biriktiriladigan cheklar. Chekni
--     biriktirish / ajratish — fin_bank_line_set (articleId OP-06 + linkSrc 'exp'). Muddat sozlamasi — fin_org_set({cardDays}).
--   Kim: Direktor, Moliya menejeri, buxgalter (bank ko'chirmasi bilan bir xil).
--   Chegaralar: kassa RP-07 (hisobdorlar ro'yxati) va oylik to'plam E4 — kassa hujjatlari bo'yicha; karta sarfi alohida (shu oyna).
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2) (kassa moduli bilan birga).
-- =====================================================================

-- Karta sarfi hisoboti muddati (maktab ish kunlarida): fin_org.extra.cardDays (1–30), kalit yo'q yoki noto'g'ri — 10 (FD-14).
create or replace function app.fin_card_days() returns int
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select case when (o.extra ->> 'cardDays') ~ '^[0-9]{1,2}$' and (o.extra ->> 'cardDays')::int between 1 and 30
                               then (o.extra ->> 'cardDays')::int end
                     from public.fin_org o where o.id = 'main'), 10)
$$;
revoke all on function app.fin_card_days() from public, anon, authenticated;

-- Bazaning o'zida qoida: korporativ karta qatori xarajat emas; chek (usuli korporativ karta) faqat karta qatoriga va faqat OP-06 bilan,
--   bank hisobi qatoriga — yo'q.
create or replace function app.fin_card_line_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_kind text; v_card_doc boolean;
begin
  select a.kind into v_kind from public.fin_bank_accounts a where a.id = new."accountId";
  v_card_doc := new."linkSrc" = 'exp' and exists (select 1 from public.fin_exp_docs d where d.id = new."linkId" and d.method = 'card');
  if v_kind = 'card' then
    if new."articleId" is not null and not app.fin_card_art_ok(new."articleId", new.dir) then
      raise exception 'Korporativ karta qatori xarajat emas: chiqim — OP-06 (hisobdor sarfi), OP-04 yoki EX-40; kirim — OP-04 yoki OP-06'
        using errcode = '22023', hint = 'fin:card_article';
    end if;
    if new."linkSrc" is not null and not (coalesce(v_card_doc, false) and new."articleId" = 'OP-06' and new.dir = 'out') then
      raise exception 'Karta qatoriga faqat karta cheki (usuli korporativ karta) va faqat sarf qatoriga (OP-06) biriktiriladi'
        using errcode = '22023', hint = 'fin:card_link';
    end if;
  elsif coalesce(v_card_doc, false) then
    raise exception 'Karta cheki bank hisobi qatoriga biriktirilmaydi — u korporativ karta qatoriga' using errcode = '22023', hint = 'fin:card_link';
  end if;
  return new;
end $$;
revoke all on function app.fin_card_line_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_card_line_guard on public.fin_bank_lines;
create trigger trg_fin_card_line_guard before insert or update of "articleId", "linkSrc", "linkId", "accountId", dir on public.fin_bank_lines
  for each row execute function app.fin_card_line_guard();

-- Hisobot qilinmagan sarf (FIFO): chek biriktirilmagan sarf qatorlari (chiqim, statiyasi OP-04 / EX-40 emas — tasniflanmagani ham
--   sarf), sotuvchi qaytargan pul (kirim OP-06) eng eskisidan kamaytiradi. rest — qolgan summa; ortib qolgan qaytim — oxirgi qator
--   (lineId null, rest manfiy) bo'lib qaytadi. Qayta audit 2026-12-17 (R5-1): bekor qilingan chekka bog'liq qolgan qator (eski holat;
--   endi chek bekor qilinganda bog'lanish o'zi bekor bo'ladi — app.fin_bank_exp_follow) — hisobot qilinmagan (oldin «hisobot berilgan»
--   bo'lib, 10 maktab kunlik muddat nazoratidan chiqib qolardi).
create or replace function app.fin_card_open(p_acc text)
returns table("lineId" text, day date, amount numeric, rest numeric, "partyName" text, purpose text, rev int, state text)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_ref numeric; r record; v_take numeric;
begin
  select coalesce(sum(l.amount), 0) into v_ref from public.fin_bank_lines l
   where l."accountId" = p_acc and l.dir = 'in' and l."articleId" = 'OP-06';
  for r in
    select l.* from public.fin_bank_lines l
     where l."accountId" = p_acc and l.dir = 'out' and coalesce(l."articleId", '') not in ('OP-04', 'EX-40')
       and (l."linkSrc" is null or not exists (select 1 from public.fin_exp_docs d where d.id = l."linkId" and d.status = 'posted'))
     order by l.day, l."createdAt", l.id
  loop
    v_take := least(v_ref, r.amount);
    v_ref := v_ref - v_take;
    if r.amount - v_take > 0 then
      return query select r.id, r.day, r.amount, r.amount - v_take, r."partyName", r.purpose, r.rev, r.state;
    end if;
  end loop;
  if v_ref > 0 then
    return query select null::text, null::date, null::numeric, -v_ref, null::text, null::text, null::int, null::text;
  end if;
end $$;
revoke all on function app.fin_card_open(text) from public, anon, authenticated;

-- ---------- O'qish ----------
create or replace function public.fin_card_state() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_today date := app.fin_today(); v_days int := app.fin_card_days();
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q: korporativ kartani Moliya menejeri, buxgalter yoki Direktor ko''radi' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  return jsonb_build_object(
    'today', v_today, 'cardDays', v_days, 'canCfg', app.is_admin(), 'canLink', true,
    'cards', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'name', a.name, 'account', a.account, 'bankName', a."bankName", 'active', a.active,
               'holder', a.holder, 'holderName', app.kassa_party_label('employee', a.holder), 'holderLeft', app.kassa_emp_left(a.holder),
               'balance', case when a."openingBalance" is not null then a."openingBalance" + coalesce(s.net, 0) end,
               'lastDay', s.last_day, 'topup', coalesce(s.topup, 0), 'spent', coalesce(s.spent, 0), 'fees', coalesce(s.fees, 0),
               'reported', coalesce(s.reported, 0),
               'unreported', coalesce(o.unrep, 0), 'unreportedN', coalesce(o.n, 0), 'overdueN', coalesce(o.n_late, 0),
               'overdueSum', coalesce(o.late_sum, 0), 'oldestDay', o.oldest,
               'oldestWorkDays', case when o.oldest is not null then jsonb_array_length(app.school_days(o.oldest + 1, v_today)) end)
             order by a.active desc, a.name, a.id)
        from public.fin_bank_accounts a
        left join lateral (
          select max(l.day) as last_day,
                 sum(case when l.dir = 'in' then l.amount else -l.amount end) as net,
                 sum(l.amount) filter (where l.dir = 'in' and coalesce(l."articleId", 'OP-04') = 'OP-04') as topup,
                 sum(l.amount) filter (where l.dir = 'out' and coalesce(l."articleId", '') not in ('OP-04', 'EX-40')) as spent,
                 sum(l.amount) filter (where l.dir = 'out' and l."articleId" = 'EX-40') as fees,
                 -- audit 2026-12-17 (R5-1): bekor qilingan chekka bog'liq qolgan sarf — hisobot berilmagan (app.fin_card_open)
                 sum(l.amount) filter (where l.dir = 'out' and l."linkSrc" is not null
                                         and exists (select 1 from public.fin_exp_docs d where d.id = l."linkId" and d.status = 'posted')) as reported
            from public.fin_bank_lines l where l."accountId" = a.id) s on true
        left join lateral (
          select sum(f.rest) as unrep, count(f."lineId") as n, min(f.day) as oldest,
                 count(*) filter (where f.day is not null and jsonb_array_length(app.school_days(f.day + 1, v_today)) > v_days) as n_late,
                 sum(f.rest) filter (where f.day is not null and jsonb_array_length(app.school_days(f.day + 1, v_today)) > v_days) as late_sum
            from app.fin_card_open(a.id) f) o on true
       where a.kind = 'card'), '[]'::jsonb));
end $$;
revoke all on function public.fin_card_state() from public, anon;
grant execute on function public.fin_card_state() to authenticated;

-- Karta tafsiloti: hisobot qilinmagan sarflar (FIFO, ish kunlarida yoshi, muddati o'tgani), oxirgi 90 kunda hisobot qilinganlar
--   (chek bilan), sotuvchi qaytargan pul, to'ldirishlar va biriktiriladigan cheklar (usuli korporativ karta, hech qaysi qatorga
--   biriktirilmagan; eng eski ochiq sarfdan 30 kun oldindan bugungacha).
create or replace function public.fin_card_detail(p_account text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare a public.fin_bank_accounts%rowtype; v_today date := app.fin_today(); v_days int := app.fin_card_days(); v_from date;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q: korporativ kartani Moliya menejeri, buxgalter yoki Direktor ko''radi' using errcode = '42501', hint = 'fin:bank_rights';
  end if;
  select * into a from public.fin_bank_accounts x where x.id = p_account and x.kind = 'card';
  if not found then
    raise exception 'Korporativ karta topilmadi' using errcode = 'P0002', hint = 'fin:card_missing';
  end if;
  select least(coalesce(min(f.day), v_today), v_today - 90) - 30 into v_from from app.fin_card_open(a.id) f;
  return jsonb_build_object(
    'id', a.id, 'name', a.name, 'account', a.account, 'holder', a.holder, 'holderName', app.kassa_party_label('employee', a.holder),
    'today', v_today, 'cardDays', v_days,
    'open', coalesce((
      select jsonb_agg(jsonb_build_object('lineId', f."lineId", 'day', f.day, 'amount', f.amount, 'rest', f.rest, 'partyName', f."partyName",
                                          'purpose', f.purpose, 'rev', f.rev, 'state', f.state,
                                          'workDays', case when f.day is not null then jsonb_array_length(app.school_days(f.day + 1, v_today)) end,
                                          'overdue', f.day is not null and jsonb_array_length(app.school_days(f.day + 1, v_today)) > v_days)
                       order by f.day nulls last, f."lineId")
        from app.fin_card_open(a.id) f), '[]'::jsonb),
    'reported', coalesce((
      select jsonb_agg(jsonb_build_object('lineId', l.id, 'day', l.day, 'amount', l.amount, 'partyName', l."partyName", 'rev', l.rev,
                                          'docId', l."linkId", 'docLabel', m.label, 'docDay', m.day) order by l.day desc, l.id)
        from public.fin_bank_lines l
        left join app.fin_card_manual(l.day - 30, l.day + 30) m on m.src = 'exp' and m.id = l."linkId"
       where l."accountId" = a.id and l."linkSrc" = 'exp' and l.day >= v_today - 90
         and exists (select 1 from public.fin_exp_docs d where d.id = l."linkId" and d.status = 'posted')), '[]'::jsonb),   -- R5-1
    'refunds', coalesce((
      select jsonb_agg(jsonb_build_object('lineId', l.id, 'day', l.day, 'amount', l.amount, 'partyName', l."partyName") order by l.day desc, l.id)
        from public.fin_bank_lines l
       where l."accountId" = a.id and l.dir = 'in' and l."articleId" = 'OP-06' and l.day >= v_today - 90), '[]'::jsonb),
    'topups', coalesce((
      select jsonb_agg(jsonb_build_object('lineId', l.id, 'day', l.day, 'amount', l.amount) order by l.day desc, l.id)
        from public.fin_bank_lines l
       where l."accountId" = a.id and l.dir = 'in' and coalesce(l."articleId", 'OP-04') = 'OP-04' and l.day >= v_today - 90), '[]'::jsonb),
    'docs', coalesce((
      select jsonb_agg(jsonb_build_object('id', m.id, 'day', m.day, 'amount', m.amount, 'docNo', m."docNo", 'label', m.label)
                       order by m.day, m.id)
        from app.fin_card_manual(v_from, v_today) m
       where not exists (select 1 from public.fin_bank_lines l where l."linkSrc" = m.src and l."linkId" = m.id)), '[]'::jsonb));
end $$;
revoke all on function public.fin_card_detail(text) from public, anon;
grant execute on function public.fin_card_detail(text) to authenticated;
