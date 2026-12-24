\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: old-pay.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- old-pay.sql — ESKI SANALI TUSHUM (2026-12-24): Google Sheets'da kirim qilingan, lekin saytga kiritilmay qolgan o'quv to'lovlarini
--   HAQIQIY SANASI bilan (2026-07-01 … 2026-12-29) kiritish — KASSAGA TA'SIR QILMASDAN (kassa qoldig'i allaqachon sanab chiqilgan).
--   Oddiy yo'l (record_manual_payment) o'zgarmaydi: u sanani faqat 31 kun orqaga qabul qiladi, naqdga esa kirim orderi yozadi.
--     public.fin_old_pay_add(jsonb)          — yozuv qo'shish (Direktor va Moliya menejeri — egasi, 2026-12-24);
--     public.fin_old_pay_void(text, text)    — adashib kiritilgan yozuvni bekor qilish (faqat Direktor);
--       kim kiritgani — raw.byUid va o'zgarishlar jurnalida;
--     app.fin_old_pay_range()                — ochiq sana oralig'i: 01.07 dan — iyul va avgustda oldindan to'langanlar ham (reliz 65, egasi,
--       2026-12-24; avval 01.09 dan). O'zgartirilsa — shu yerda va admin.html OLD_PAY da;
--     Google Sheets'dan import (reliz 64; oyna — assets/js/old-pay-import.js, fayl faqat brauzerda o'qiladi, serverga tasdiqlangan
--     qatorlar keladi):
--     public.fin_old_pay_site()              — solishtirish uchun saytdagi tushumlar, qarz / avans, kassa ishlagan kunlar (faqat o'qish);
--     public.fin_old_pay_import(jsonb)       — tasdiqlangan qatorlar (≤ 50 ta); kalit — jadval qatorining izi: qayta import takror yozmaydi;
--     public.fin_old_pay_batch_void(jsonb)   — bitta importni butunlay bekor qilish (faqat Direktor), bo'lib-bo'lib.
--   Kassaga ta'sir qilmasligi nimadan iborat:
--     • kassa hujjati (KO-1), raqam, kassa kuni va fiskal chek YOZILMAYDI — kassa qoldig'i faqat kassa hujjatlaridan hisoblanadi;
--     • qatorda raw.backfill = true belgisi: kassa mosligi (app.kassa_reconcile_range P1), hujjatsiz naqd yozuvlar ro'yxati
--       (app.kassa_cash_rows), kassa kunining kanal jamlari va terminal / Z solishtiruvi (kassa-day.sql) bu qatorlarni hisobga olmaydi.
--   Nimaga ta'sir qiladi (kutilgan): o'quvchi qarzi / avansi, tushum hisobotlari — pul haqiqatda tushgan kun va oyda.
--   Kun: "receivedAt" = o'sha kun, 12:00 (Toshkent) — app.pay_recv_calc (fin-prereq.sql) faqat shu fayldagi funksiya bayrog'i
--     (iqror.pay_backfill) bilan; mijoz (REST) bayroq qo'ya olmaydi. "createdAt" — haqiqiy kiritilgan payt (jurnal uchun).
--   Yopilishi: davr qulfi (fin-period.sql) yopilgan oyni o'zi to'sadi; boshlang'ich qoldiq (gl_openings) tuzilgach funksiya rad etadi —
--     31.12 holati bo'yicha qarz va avanslar shundan keyin o'zgarmasin.
--   Sinov: migration/test-old-pay.sql
-- =====================================================================

create or replace function app.fin_old_pay_range() returns daterange
language sql immutable set search_path = public, app, pg_temp as $$ select daterange(date '2026-07-01', date '2026-12-29', '[]') $$;
revoke all on function app.fin_old_pay_range() from public, anon, authenticated;

-- p: payId (man_old_…), sid, amount, method (cash / bank / terminal / uzum), date (YYYY-MM-DD), note, period, payerName, confirmDup (true — takror
--   ogohlantirishidan keyin baribir yozish). Faqat import (batch bor): click — webhook'dan oldingi / kelmay qolgan Click tushumi (kabinet
--   solishtiruviga kirmaydi — app.fin_rc_items); known — oldindan ko'rishda hisobga olingan to'lovlar id'lari (takror deb sanalmaydi);
--   imp — jadvaldagi joyi (oy, qator, ID).
create or replace function public.fin_old_pay_add(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_id text := btrim(coalesce(p ->> 'payId', '')); v_in text := btrim(coalesce(p ->> 'sid', '')); v_method text := coalesce(p ->> 'method', '');
  v_dtxt text := btrim(coalesce(p ->> 'date', '')); v_rng daterange := app.fin_old_pay_range();
  v_amount numeric; v_day date; v_sid text; v_row record; v_dup jsonb; v_snap jsonb; v_res jsonb; v_cr numeric;
  v_batch text := coalesce(p ->> 'batch', ''); v_known text[] := '{}';
begin
  if not (app.is_admin() or app.is_finance()) then
    raise exception 'Ruxsat yo''q: eski sanali tushumni faqat Direktor yoki Moliya menejeri kiritadi' using errcode = '42501', hint = 'fin:old_pay_role';
  end if;
  if v_id !~ '^man_old_[A-Za-z0-9_]{3,60}$' then raise exception 'Noto''g''ri yozuv kaliti' using errcode = '22023', hint = 'fin:old_pay_bad'; end if;
  begin v_amount := (p ->> 'amount')::numeric; exception when others then v_amount := null; end;
  if v_amount is null or not (v_amount > 0 and v_amount < 1e12) or v_amount <> round(v_amount, 2) then
    raise exception 'Summa noto''g''ri' using errcode = '22023', hint = 'fin:old_pay_bad';
  end if;
  if v_batch <> '' and v_batch !~ '^imp_[A-Za-z0-9]{6,40}$' then raise exception 'Noto''g''ri import kaliti' using errcode = '22023', hint = 'fin:old_pay_bad'; end if;
  if v_batch <> '' and jsonb_typeof(p -> 'known') = 'array' then v_known := array(select jsonb_array_elements_text(p -> 'known')); end if;
  if v_method not in ('cash', 'bank', 'terminal', 'uzum') and not (v_method = 'click' and v_batch <> '') then
    raise exception 'To''lov usuli noto''g''ri (naqd / bank / terminal / uzum)' using errcode = '22023', hint = 'fin:old_pay_bad';
  end if;
  begin
    if v_dtxt ~ '^\d{4}-\d{2}-\d{2}$' then v_day := v_dtxt::date; end if;
  exception when others then v_day := null; end;
  -- bugungi pul — oddiy «To'lov» yo'li bilan (naqd bo'lsa kirim orderi yoziladi)
  if v_day is null or not (v_day <@ v_rng) or v_day >= app.fin_today() then
    raise exception 'Sana % … % oralig''ida va bugundan oldin bo''lsin (bugungi to''lov — oddiy «To''lov» oynasida)',
      to_char(lower(v_rng), 'DD.MM.YYYY'), to_char(upper(v_rng) - 1, 'DD.MM.YYYY') using errcode = '22023', hint = 'fin:old_pay_date';
  end if;
  if exists (select 1 from public.gl_openings g where g.status <> 'void') then
    raise exception 'Boshlang''ich qoldiq tuzilgan — eski sanali tushum endi kiritilmaydi (31.12 holati o''zgarib ketadi)'
      using errcode = 'P0001', hint = 'fin:old_pay_closed';
  end if;
  select coalesce(nullif(s."studentId", ''), s.id) into v_sid from public.students s where s.id = v_in or s."studentId" = v_in
   order by (s.id = v_in) desc limit 1;
  if v_sid is null then raise exception 'O''quvchi topilmadi (%)', v_in using errcode = '22023', hint = 'fin:old_pay_bad'; end if;

  -- o'quvchi bo'yicha navbat (apply_payment qulfi bilan bir xil kalit): takror tekshiruvi va taqsimot shu qulf ichida
  perform pg_advisory_xact_lock(hashtext('iqror_pay:' || v_sid));
  select x.id, x.status, x."studentId", x.amount, x.provider, x.raw ->> 'date' as d into v_row from public.payments x where x.id = v_id;
  if found then   -- qayta yuborilgan so'rov
    if v_row."studentId" = v_sid and v_row.amount = v_amount and v_row.provider = v_method and v_row.d = v_dtxt and v_row.status = 'applied' then
      return jsonb_build_object('ok', true, 'dup', true, 'payId', v_id, 'day', v_day);
    end if;
    return jsonb_build_object('ok', false, 'reason', 'exists', 'payId', v_id, 'status', v_row.status);
  end if;
  -- takror: shu o'quvchida shu summa — o'sha oyda yoki ±3 kun ichida allaqachon tushgan (qaysi yo'l bilan bo'lsa ham)
  if not coalesce(p ->> 'confirmDup', '') = 'true' then
    select jsonb_agg(jsonb_build_object('id', q.id, 'day', q.day, 'amount', q.amount, 'provider', q.provider, 'old', q.old) order by q.day, q.id) into v_dup
      from (select x.id, app.pay_rday(x."createdAt", x."receivedAt", x.raw) as day, x.amount, x.provider,
                   coalesce(x.raw ->> 'backfill', '') = 'true' as old
              from public.payments x
             where x."studentId" in (v_sid, v_in) and x.amount = v_amount and app.counts_as_receipt(x.id, x.status, x.provider, x.amount)
               and not (x.id = any (v_known)) and not (v_batch <> '' and coalesce(x.raw ->> 'batch', '') = v_batch)) q
     where to_char(q.day, 'YYYY-MM') = to_char(v_day, 'YYYY-MM') or q.day between v_day - 3 and v_day + 3;
    if v_dup is not null then return jsonb_build_object('ok', false, 'reason', 'dup', 'payId', v_id, 'matches', v_dup); end if;
  end if;

  -- «avval bank deb» holat: naqdda ham taqsimot yoziladi (app.fin_alloc_snap kassa o'rnatilgan bazada 'cash' ga NULL qaytaradi — uni KO-1 yozadi)
  v_snap := app.fin_alloc_snap(v_sid, v_amount, 'bank', v_id);
  perform set_config('iqror.money_rpc', '1', true);
  perform set_config('iqror.pay_backfill', '1', true);
  insert into public.payments (id, "studentId", provider, amount, status, "payerName", matched, raw)
    values (v_id, v_sid, v_method, v_amount, 'pending', left(coalesce(p ->> 'payerName', ''), 200), true,
            jsonb_build_object('manual', true, 'backfill', true, 'method', v_method, 'date', v_dtxt, 'note', left(coalesce(p ->> 'note', ''), 500),
                               'forPeriod', left(coalesce(p ->> 'period', ''), 500), 'byUid', app.uid())
            || case when v_batch = '' then '{}'::jsonb else jsonb_build_object('batch', v_batch, 'imp', jsonb_build_object(
                 'm', left(coalesce(p #>> '{imp,m}', ''), 7), 'r', left(coalesce(p #>> '{imp,r}', ''), 10), 'id', left(coalesce(p #>> '{imp,id}', ''), 40),
                 'n', left(coalesce(p #>> '{imp,n}', ''), 6))) end);
  v_res := public.apply_payment(v_sid, v_amount, v_method, v_id);
  if not coalesce((v_res ->> 'ok')::boolean, false) then
    raise exception 'To''lov qo''llanmadi (%)', coalesce(v_res::text, 'null') using errcode = 'P0001', hint = 'fin:old_pay_bad';
  end if;
  update public.payments set status = 'applied' where id = v_id;
  perform app.fin_alloc_write(v_id, v_amount, v_method, v_snap, null);
  perform set_config('iqror.pay_backfill', '', true);
  perform set_config('iqror.money_rpc', '', true);
  -- ota-onaga «to'lov qabul qilindi» xabari ketmaydi: pul oldin olingan, faqat yozuvi kech kiritildi
  update public.notify_queue set status = 'skipped', error = 'eski sanali tushum', "processedAt" = now() where id = 'pay__' || v_id and status = 'pending';
  select c.credit into v_cr from public.student_credit c where c.id = v_sid;
  return jsonb_build_object('ok', true, 'dup', false, 'payId', v_id, 'sid', v_sid, 'day', v_day, 'credit', coalesce(v_cr, 0),
    'months', coalesce((select jsonb_agg(jsonb_build_object('month', a.month, 'sum', a."fromCash" + a."fromCredit") order by a.month)
                          from public.payment_allocations a where a."paymentId" = v_id and a."invoiceId" is not null), '[]'::jsonb),
    -- 31.12 holati surati allaqachon olingan bo'lsa — Direktorga ogohlantirish (surat qayta olinishi kerak)
    'snapshot', exists (select 1 from public.fin_snapshots s where (s."asOf" at time zone 'Asia/Tashkent')::date >= date '2026-12-31'));
end $$;
revoke all on function public.fin_old_pay_add(jsonb) from public, anon;
grant execute on function public.fin_old_pay_add(jsonb) to authenticated;

-- Adashib kiritilgan eski yozuvni bekor qilish: fakturalardagi shu to'lov qismi va avans qaytadi; kassa hujjati yo'q — kassa o'zgarmaydi.
--   Shu to'lovdan keyin o'quvchiga pul qaytarilgan, faktura bekor qilingan yoki avans sarflangan bo'lsa — rad (qo'lda ko'riladi).
create or replace function public.fin_old_pay_void(p_id text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_pay public.payments%rowtype; v_reason text := btrim(coalesce(p_reason, '')); v_sid text; a record; v_i public.invoices%rowtype;
  v_paid numeric; v_new numeric; v_back numeric := 0; v_c0 numeric; v_c1 numeric; v_name text;
begin
  if not app.is_admin() then
    raise exception 'Ruxsat yo''q: eski sanali tushumni faqat Direktor bekor qiladi' using errcode = '42501', hint = 'fin:old_pay_role';
  end if;
  if length(v_reason) < 3 then raise exception 'Bekor qilish sababini yozing' using errcode = '22023', hint = 'fin:old_pay_bad'; end if;
  select x."studentId" into v_sid from public.payments x where x.id = p_id;
  perform pg_advisory_xact_lock(hashtext('iqror_pay:' || coalesce(v_sid, '')));
  select * into v_pay from public.payments x where x.id = p_id for update;
  if not found or coalesce(v_pay.raw ->> 'backfill', '') <> 'true' or v_pay."cashDocId" is not null then
    raise exception 'Bu eski sanali tushum yozuvi emas' using errcode = 'P0001', hint = 'fin:old_pay_not_old';
  end if;
  if v_pay.status = 'canceled' then return jsonb_build_object('ok', true, 'dup', true, 'payId', p_id); end if;
  if v_pay.status <> 'applied' or v_pay."studentId" is distinct from v_sid
     or not exists (select 1 from public.payment_allocations x where x."paymentId" = p_id)
     or exists (select 1 from public.payment_allocations x where x."paymentId" = p_id and x.mode <> 'exact') then
    raise exception 'Yozuv holati o''zgargan — avtomatik bekor qilinmaydi' using errcode = 'P0001', hint = 'fin:old_pay_moved';
  end if;
  if exists (select 1 from public.gl_openings g where g.status <> 'void') then
    raise exception 'Boshlang''ich qoldiq tuzilgan — eski sanali tushum endi o''zgartirilmaydi' using errcode = 'P0001', hint = 'fin:old_pay_closed';
  end if;
  if exists (select 1 from public.refunds r where r."studentId" = v_sid and r."createdAt" >= v_pay."createdAt") then
    raise exception 'Shu yozuvdan keyin o''quvchiga pul qaytarilgan — avtomatik bekor qilinmaydi' using errcode = 'P0001', hint = 'fin:old_pay_moved';
  end if;
  for a in select * from public.payment_allocations x where x."paymentId" = p_id order by x.month, x.id loop
    if a."invoiceId" is null then v_back := v_back - a."fromCash"; continue; end if;   -- avansga o'tgan qism avansdan chiqadi
    select * into v_i from public.invoices i where i.id = a."invoiceId" for update;
    v_paid := coalesce(v_i."paidAmount", 0); v_new := v_paid - a."fromCash" - a."fromCredit";
    if v_i.id is null or coalesce(v_i.status, '') not in ('paid', 'partial') or v_new < -0.009 then
      raise exception 'Shu yozuvdan keyin % fakturasi o''zgargan — avtomatik bekor qilinmaydi', coalesce(a.month, '') using errcode = 'P0001', hint = 'fin:old_pay_moved';
    end if;
    v_new := greatest(v_new, 0);
    update public.invoices
       set "paidAmount" = v_new, status = case when v_new > 0 then 'partial' else 'pending' end,
           provider = case when v_new > 0 then provider end, "paidAt" = case when v_new > 0 then "paidAt" end
     where id = v_i.id;
    v_back := v_back + a."fromCredit";
  end loop;
  if v_back <> 0 then
    select coalesce(c.credit, 0) into v_c0 from public.student_credit c where c.id = v_sid for update;
    v_c0 := coalesce(v_c0, 0); v_c1 := v_c0 + v_back;
    if v_c1 < -0.009 then
      raise exception 'Bu yozuvdan o''tgan avans allaqachon ishlatilgan — avtomatik bekor qilinmaydi' using errcode = 'P0001', hint = 'fin:old_pay_moved';
    end if;
    v_c1 := greatest(v_c1, 0);
    select s.name into v_name from public.students s where s."studentId" = v_sid or s.id = v_sid limit 1;
    insert into public.student_credit (id, "studentId", credit, "updatedAt") values (v_sid, v_sid, v_c1, now())
      on conflict (id) do update set credit = excluded.credit, "updatedAt" = now();
    insert into public.credit_ledger (id, "studentId", "studentName", delta, "balanceAfter", reason, provider, note, "at")
      values (gen_random_uuid()::text, v_sid, coalesce(v_name, ''), v_c1 - v_c0, v_c1, 'manual', v_pay.provider,
              'Eski sanali tushum bekor qilindi (' || coalesce(v_pay.raw ->> 'date', '') || '): ' || left(v_reason, 200), now());
  end if;
  perform set_config('iqror.money_rpc', '1', true);
  update public.payments set status = 'canceled',
         raw = raw || jsonb_build_object('voidReason', left(v_reason, 500), 'voidedBy', app.uid(), 'voidedAt', now())
   where id = p_id;
  perform set_config('iqror.money_rpc', '', true);
  return jsonb_build_object('ok', true, 'dup', false, 'payId', p_id, 'sid', v_sid);
end $$;
revoke all on function public.fin_old_pay_void(text, text) from public, anon;
grant execute on function public.fin_old_pay_void(text, text) to authenticated;

-- ===== GOOGLE SHEETS'DAN IMPORT (egasi, 2026-12-24) =====
-- Solishtirish uchun o'qish: ochiq oraliqdagi (va undan 31 kun oldingi) saytdagi tushumlar (biriktirilmaganlari ham; bo'lingan to'lovning ulushlari — alohida qator),
--   o'quvchilarning joriy qarzi / avansi, kassa ishlagan kunlar (naqd qator belgilanadi), importdan bekor qilingan yozuvlar.
create or replace function public.fin_old_pay_site() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_rng daterange := app.fin_old_pay_range(); v_today date := app.fin_today(); v_lo date := lower(app.fin_old_pay_range()) - 31;
begin
  if not (app.is_admin() or app.is_finance()) then
    raise exception 'Ruxsat yo''q: eski sanali tushumni faqat Direktor yoki Moliya menejeri kiritadi' using errcode = '42501', hint = 'fin:old_pay_role';
  end if;
  return jsonb_build_object('ok', true, 'today', v_today, 'from', lower(v_rng), 'to', least(upper(v_rng) - 1, v_today - 1),
    'closed', exists (select 1 from public.gl_openings g where g.status <> 'void'),
    'pays', coalesce((
      select jsonb_agg(jsonb_build_array(q.id, coalesce(q."studentId", ''), q.day, q.amount, coalesce(q.provider, ''), q.old) order by q.day, q.id)
        from (select x.id, x."studentId", app.pay_rday(x."createdAt", x."receivedAt", x.raw) as day, x.amount, x.provider,
                     coalesce(x.raw ->> 'backfill', '') = 'true' as old
                from public.payments x
               where x.amount > 0 and coalesce(x.status, '') <> 'split'
                 and (app.counts_as_receipt(x.id, x.status, x.provider, x.amount)
                      or (strpos(x.id, ':s:') > 0 and x.status = 'applied' and coalesce(x.provider, '') <> 'reattr'))) q
       where q.day >= v_lo), '[]'::jsonb),
    'voided', coalesce((select jsonb_agg(x.id order by x.id) from public.payments x where x.id like 'man\_old\_i%' and x.raw ? 'batch' and x.status = 'canceled'), '[]'::jsonb),
    'debts', coalesce((
      select jsonb_object_agg(z.sid, jsonb_build_array(z.debt, coalesce(c.credit, 0)))
        from (select i."studentId" as sid, sum(greatest(coalesce(i.amount, 0) - case when i.status = 'paid' then coalesce(i.amount, 0) else coalesce(i."paidAmount", 0) end, 0)) as debt
                from public.invoices i where coalesce(i."studentId", '') <> '' and coalesce(i.status, '') not in ('canceled', 'reversed') group by i."studentId") z
        left join public.student_credit c on c.id = z.sid), '{}'::jsonb),
    'batches', coalesce((
      select jsonb_agg(jsonb_build_object('batch', b.batch, 'at', b.at, 'n', b.n, 'sum', b.s, 'by', coalesce(nullif(u.name, ''), u.email, '')) order by b.at desc)
        from (select x.raw ->> 'batch' as batch, min(x."createdAt") as at, count(*) as n, sum(x.amount) as s, min(x.raw ->> 'byUid') as uid
                from public.payments x where x.id like 'man\_old\_i%' and x.raw ? 'batch' and x.status <> 'canceled' group by 1) b
        left join public.users u on u.id = b.uid), '[]'::jsonb),
    'kassaDays', coalesce((select jsonb_agg(g::date order by g) from generate_series(lower(v_rng), upper(v_rng) - 1, interval '1 day') g
                            where not app.kassa_pre_day('main', g::date)), '[]'::jsonb));
end $$;
revoke all on function public.fin_old_pay_site() from public, anon;
grant execute on function public.fin_old_pay_site() to authenticated;

-- Tasdiqlangan qatorlar: p = { batch: imp_…, rows: [{ h, sid, amount, method, date, note, known: [id…], imp: { m, r, id } }] }, bir chaqiruvda ≤ 50.
--   h — jadval qatorining izi (oy + ID + ism + usul + summa + sana + tartib; mijoz hisoblaydi): yozuv kaliti shundan. Shu izli yozuv
--   bekor qilinmagan bo'lsa — «exists» (faylni ikki marta import qilish, uzilgan so'rovni qayta yuborish — takror yozmaydi).
--   Har qator alohida: bittasi rad etilsa qolganlari yoziladi; natija qatorma-qator qaytadi. Qoidalar — fin_old_pay_add niki.
create or replace function public.fin_old_pay_import(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_batch text := coalesce(p ->> 'batch', ''); v_out jsonb := '[]'::jsonb; r record; v_h text; v_base text; v_id text; v_n int; v_used text; v_x jsonb; v_hint text;
begin
  if not (app.is_admin() or app.is_finance()) then
    raise exception 'Ruxsat yo''q: eski sanali tushumni faqat Direktor yoki Moliya menejeri kiritadi' using errcode = '42501', hint = 'fin:old_pay_role';
  end if;
  if v_batch !~ '^imp_[A-Za-z0-9]{6,40}$' or jsonb_typeof(p -> 'rows') is distinct from 'array' or jsonb_array_length(p -> 'rows') not between 1 and 50 then
    raise exception 'Import so''rovi noto''g''ri' using errcode = '22023', hint = 'fin:old_pay_bad';
  end if;
  for r in select t.v, t.n from jsonb_array_elements(p -> 'rows') with ordinality t(v, n) order by t.v ->> 'sid', t.n loop
    v_h := coalesce(r.v ->> 'h', '');
    if v_h !~ '^[a-z0-9]{22}$' then
      v_out := v_out || jsonb_build_object('h', v_h, 'ok', false, 'reason', 'error', 'msg', 'Noto''g''ri qator izi'); continue;
    end if;
    begin
      v_base := 'man_old_i' || v_h;
      perform pg_advisory_xact_lock(hashtext('iqror_oldimp:' || v_h));
      select count(*), max(x.id) filter (where x.status <> 'canceled') into v_n, v_used from public.payments x where left(x.id, length(v_base)) = v_base;
      if v_used is not null then
        v_out := v_out || jsonb_build_object('h', v_h, 'ok', true, 'exists', true, 'payId', v_used); continue;
      end if;
      v_id := v_base || case when v_n > 0 then '_' || (v_n + 1) else '' end;   -- avval bekor qilingan — yangi kalit
      v_x := public.fin_old_pay_add((r.v - 'h' - 'payId' - 'batch' - 'confirmDup')
               || jsonb_build_object('payId', v_id, 'batch', v_batch,
                    'imp', case when jsonb_typeof(r.v -> 'imp') = 'object' then r.v -> 'imp' else '{}'::jsonb end || jsonb_build_object('n', r.n)));
      v_out := v_out || (jsonb_build_object('h', v_h) || v_x);
    exception when others then
      get stacked diagnostics v_hint = pg_exception_hint;
      v_out := v_out || jsonb_build_object('h', v_h, 'ok', false, 'reason', 'error', 'msg', sqlerrm, 'hint', coalesce(v_hint, ''));
    end;
  end loop;
  return jsonb_build_object('ok', true, 'batch', v_batch, 'rows', v_out);
end $$;
revoke all on function public.fin_old_pay_import(jsonb) from public, anon;
grant execute on function public.fin_old_pay_import(jsonb) to authenticated;

-- Importni butunlay bekor qilish: p = { batch, reason, skip: [id…] }. Bir chaqiruvda 25 yozuv, oxirgisidan boshlab; mijoz left = 0 bo'lguncha
--   takrorlaydi. Bekor bo'lmagan yozuv (keyin pul qaytarilgan, avans sarflangan…) — failed ro'yxatida, qolganlari davom etadi.
create or replace function public.fin_old_pay_batch_void(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_batch text := coalesce(p ->> 'batch', ''); v_skip text[] := '{}'; v_done int := 0; v_fail jsonb := '[]'::jsonb; r record; v_left int;
begin
  if not app.is_admin() then
    raise exception 'Ruxsat yo''q: importni faqat Direktor bekor qiladi' using errcode = '42501', hint = 'fin:old_pay_role';
  end if;
  if v_batch !~ '^imp_[A-Za-z0-9]{6,40}$' then raise exception 'Import topilmadi' using errcode = '22023', hint = 'fin:old_pay_bad'; end if;
  if length(btrim(coalesce(p ->> 'reason', ''))) < 3 then raise exception 'Bekor qilish sababini yozing' using errcode = '22023', hint = 'fin:old_pay_bad'; end if;
  if jsonb_typeof(p -> 'skip') = 'array' then v_skip := array(select jsonb_array_elements_text(p -> 'skip')); end if;
  for r in select x.id from public.payments x
            where x.raw ->> 'batch' = v_batch and x.raw ->> 'backfill' = 'true' and x.status <> 'canceled' and not (x.id = any (v_skip))
            order by x."createdAt" desc, nullif(x.raw #>> '{imp,n}', '')::int desc nulls last, x.id desc limit 25 loop
    begin
      perform public.fin_old_pay_void(r.id, p ->> 'reason');
      v_done := v_done + 1;
    exception when others then
      v_fail := v_fail || jsonb_build_object('id', r.id, 'msg', sqlerrm);
    end;
  end loop;
  select count(*) into v_left from public.payments x
   where x.raw ->> 'batch' = v_batch and x.raw ->> 'backfill' = 'true' and x.status <> 'canceled' and not (x.id = any (v_skip))
     and not (v_fail @> jsonb_build_array(jsonb_build_object('id', x.id)));
  return jsonb_build_object('ok', true, 'done', v_done, 'failed', v_fail, 'left', v_left);
end $$;
revoke all on function public.fin_old_pay_batch_void(jsonb) from public, anon;
grant execute on function public.fin_old_pay_batch_void(jsonb) to authenticated;

notify pgrst, 'reload schema';
