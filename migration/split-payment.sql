\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: split-payment.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- split_payment — BITTA to'lovni bir necha o'quvchiga BO'LIB biriktirish.
--   Muammo: aka-uka (masalan 8-A, 5-A, 2-A) uchun ota-ona BITTA to'lov (masalan 5 000 000)
--   qiladi -> ismда 3 o'quvchi bo'lgani uchun avtomatik biriktirilmaydi (unmatched). Uni
--   qo'lда har o'quvchiga qismini biriktirish kerak.
--
--   Buni to'g'ri (balansли) qilish uchun HER o'quvchiga ALOHIDA to'lov yozuvi kerak:
--   P (real to'lov, payments bo'yicha studentId) = I+C (faktura+avans). Klient payments'ga
--   INSERT qila olmaydi (RLS) -> shu SECURITY DEFINER RPC har qismга child payment yozuvi
--   yaratadi va apply_payment bilan o'quvchiга qo'llaydi. Original to'lov 'split' deb belgilanadi
--   (P dan chiqadi, unmatched ro'yxatidan ketadi). BITTA tranzaksiya (atomik) + idempotent.
--
--   p_allocs = jsonb massiv: [{"sid":"IQ-0001","amount":1666667}, {"sid":"IQ-0002","amount":...}, ...].
--   Yig'indi = to'lov summasi bo'lishi shart (tiyin aniqligida, < 0.01 — audit 2026-12-17, R4-6). Ruxsat: kassir/moliya/direktor yoki server.
-- Idempotent (CREATE OR REPLACE). run-all.sql + deploy.sh'да.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
-- =====================================================================
create or replace function public.split_payment(p_pay_id text, p_provider text, p_allocs jsonb)
returns jsonb language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_claims jsonb;
  v_pay record;
  v_alloc jsonb;
  v_sid text; v_amt numeric; v_total numeric := 0; v_n int := 0;
  v_child_id text; v_res jsonb; v_results jsonb := '[]'::jsonb;
  v_pname text; v_provider text;
  v_agg jsonb := '{}'::jsonb;   -- { kanonik_sid: yig'ilgan_summa } — bir sid ikki marta kelsa QO'SHILADI (yo'qolmaydi)
  v_prev numeric;
  v_k text;
begin
  -- Ruxsat: to'lov biriktirish/bo'lish — kassir/moliya/direktor yoki server.
  v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  if not (app.is_admin() or app.is_finance() or app.is_cashier()
          or coalesce(v_claims->>'role','') = 'service_role') then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_allocs is null or jsonb_typeof(p_allocs) <> 'array' or jsonb_array_length(p_allocs) < 1 then
    return jsonb_build_object('ok', false, 'reason', 'no-allocs');
  end if;

  -- Original to'lovni qulflab olamiz (parallel bo'lishни seriyalash).
  select id, coalesce(amount,0) as amount, coalesce(status,'') as status,
         coalesce("payerName",'') as pname, coalesce(provider,'') as provider
    into v_pay from public.payments where id = p_pay_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  if v_pay.status = 'split' then return jsonb_build_object('dup', true); end if;   -- allaqachon bo'lingan
  if v_pay.status not in ('unmatched', '') then
    return jsonb_build_object('ok', false, 'reason', 'not-splittable', 'status', v_pay.status);
  end if;
  -- Audit 2026-12-17 (R4-5): yopilgan davr qulfi — biriktirish (assign_payment: to'lov qatorining o'quvchisi o'zgaradi -> trigger
  --   app.fin_lock_payments -> fin_lock_receipt) bilan BIR XIL. Bo'lishda ota qatorning o'quvchisi o'zgarmaydi (holat 'unmatched' -> 'split',
  --   ikkalasi ham tushum), bolalar esa bugungi yangi qatorlar — trigger qulfni ko'rmasdi: yopilgan oyning biriktirilmagan tushumi o'quvchilarga
  --   bo'linib, o'sha oyning o'quvchi kesimidagi pul (ma'lumotnoma, solishtiruv) orqaga o'zgarardi. Kun — to'lovning kassa kuni (app.pay_rday);
  --   server (service_role) mustasno (fin_lock_receipt o'zi). Moliya moduli yo'q bazada — avvalgidek.
  if to_regprocedure('app.fin_lock_receipt(date)') is not null then
    perform app.fin_lock_receipt(app.pay_rday(p."createdAt", p."receivedAt", p.raw)) from public.payments p where p.id = p_pay_id;
  end if;
  v_provider := coalesce(nullif(p_provider, ''), nullif(v_pay.provider, ''), 'click');
  v_pname := v_pay.pname;

  -- 1) Har allocatsiyani KANONIK sidга keltirib, sid bo'yicha YIG'AMIZ (bir sid bir necha marta
  --    kelsa summalar qo'shiladi). Yig'indi = to'lov summasi (< 0.01) bo'lishi SHART.
  for v_alloc in select value from jsonb_array_elements(p_allocs) loop
    v_amt := coalesce((v_alloc->>'amount')::numeric, 0);
    if v_amt <= 0 then continue; end if;
    -- kanonik studentId (audit-7 kabi: _id yoki studentId kelishi mumkin).
    --   O'quvchi topilmasa (shu orada o'chirilgan) — rad, assign_payment dagidek: avval kelgan matnning o'ziga avans yozilib, pul hech qaysi
    --   o'quvchida ko'rinmasdi. Hali hech narsa yozilmagan.
    select coalesce(nullif("studentId", ''), id) into v_sid from public.students
      where id = (v_alloc->>'sid') or "studentId" = (v_alloc->>'sid')
      order by (id = (v_alloc->>'sid')) desc limit 1;
    if v_sid is null then return jsonb_build_object('ok', false, 'reason', 'student-notfound', 'sid', v_alloc->>'sid'); end if;
    v_prev := coalesce((v_agg->>v_sid)::numeric, 0);
    v_agg := jsonb_set(v_agg, array[v_sid], to_jsonb(v_prev + v_amt));   -- QO'SHAMIZ (ustiga yozmaymiz)
    v_total := v_total + v_amt; v_n := v_n + 1;
  end loop;
  if v_n < 1 then return jsonb_build_object('ok', false, 'reason', 'no-positive-allocs'); end if;
  -- Audit 2026-12-17 (R4-6): avval ± 0.5 farq qabul qilinardi — kasr summali to'lov (Click: 1 000 000,40) butun so'mlarga bo'linsa, qoldiq
  --   (0,40) jim yo'qolardi: bolalar yig'indisi ota summasidan kam, bosh kitob esa bo'lingan to'lovni taqsimotsiz deb (pay_alloc_mismatch)
  --   butun summani o'quvchisiz 4010 ga yozardi. Endi yig'indi tiyin aniqligida teng bo'lishi shart (sahifa qoldiqni oxirgi bolaga qo'shadi).
  if abs(v_total - v_pay.amount) >= 0.01 then
    return jsonb_build_object('ok', false, 'reason', 'sum-mismatch', 'allocated', v_total, 'payment', v_pay.amount);
  end if;

  -- Audit 2026-12-17 (R8-7): barcha o'quvchilarning navbat qulfi OLDINDAN, bitta kanonik tartibda (qulf kaliti — hashtext — bo'yicha;
  --   reattribute_avans ham shunday). Avval qulflar apply_payment ichida jsonb kalit tartibida olinardi, avans ko'chirish esa manba -> qabul
  --   qiluvchi tartibida: bir vaqtda kelgan B->A ko'chirish va A/B bo'lish bir-birini kutib qolib (40P01) biri xato bilan uzilardi.
  --   apply_payment shu qulfni qayta oladi (tranzaksiya qulfi qayta kiriladi).
  for v_k in select k from jsonb_object_keys(v_agg) as t(k) order by hashtext('iqror_pay:' || k), k loop
    perform pg_advisory_xact_lock(hashtext('iqror_pay:' || v_k));
  end loop;

  -- 2) Har KANONIK o'quvchiga BITTA child payment yozuvi (P) + apply_payment (I+C). Atomik.
  --    (Yig'ilgani uchun bir sid ikki marta kelgan bo'lsa ham to'liq summa qo'llanadi, yo'qolmaydi.)
  for v_sid, v_amt in select key, value::numeric from jsonb_each_text(v_agg) loop
    v_child_id := p_pay_id || ':s:' || v_sid;
    insert into public.payments(id, "studentId", provider, amount, status, "payerName", matched, "createdAt")
      values (v_child_id, v_sid, v_provider, v_amt, 'applied', v_pname, true, now())
      on conflict (id) do nothing;
    -- A4-01 (audit-10): apply_payment musbat summani faqat ichki bayroq bilan qabul qiladi (RF-04) — ota qator yuqorida qulflangan va
    --   oxirida 'split' bo'ladi (takror bo'lish — dup). Bayroq bola qator yozilgandan KEYIN va faqat shu chaqiruv davomida (kassa
    --   qoidalari — naqd bola qator — o'zgarmaydi).
    perform set_config('iqror.assign_rpc', '1', true);
    v_res := public.apply_payment(v_sid, v_amt, v_provider, v_child_id);
    perform set_config('iqror.assign_rpc', '', true);
    v_results := v_results || jsonb_build_object('sid', v_sid, 'amount', v_amt, 'apply', v_res);
  end loop;

  -- Original to'lovni 'split' deb belgilaymiz (P/unmatched dan chiqadi; child yozuvlar hisoblanadi).
  update public.payments set status = 'split', matched = true where id = p_pay_id;

  return jsonb_build_object('ok', true, 'total', v_total, 'count', v_n, 'children', v_results);
end $$;
revoke all on function public.split_payment(text, text, jsonb) from public;
grant execute on function public.split_payment(text, text, jsonb) to authenticated, service_role;

notify pgrst, 'reload schema';
