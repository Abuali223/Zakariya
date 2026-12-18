\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: reverse-payment.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- AUDIT (High B) — reverse_payment: to'lovni QAYTARISH (Uzum reverse) ATOMIK + IDEMPOTENT.
--   Muammo: payments/index.cjs uzReverse() atomik BO'LMAGAN JS waterfall edi —
--     (1) invoice.paidAmount kamaytirish, (2) student_credit o'qish, (3) student_credit
--     kamaytirish, (4) credit_ledger yozish — 4 alohida yozuv. Oraliqда jarayon uzilса
--     yoki parallel reverse kelsa: invoice ikki marta kamayishi / avans qaytarilmasligi /
--     jurnalsiz qolishi mumkin edi (balans buziladi).
--   Yechim: apply_to_invoice / reattribute_avans kabi — BITTA tranzaksiya, invoice qulfi
--     + advisory lock + p_ref idempotentlik posboni (applied_payments'да 'reverse:'+ref).
-- Idempotent (CREATE OR REPLACE) — QAYTA ishga tushirishга xavfsiz. run-all.sql + deploy.sh'да.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
-- =====================================================================
create or replace function public.reverse_payment(p_invoice text, p_amount numeric, p_provider text, p_ref text)
returns jsonb language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_claims jsonb;
  v_inv record;
  v_sid text;
  v_from_invoice numeric;
  v_from_credit numeric;
  v_newpaid numeric;
  v_status text;
  v_cr numeric := 0;
  v_name text;
  v_provider text;
  v_inserted int := 0;
  v_res jsonb;
  v_kdoc numeric := 0;
  v_kref numeric := 0;
  v_kday boolean := false;
  -- Audit 2026-12-17 (R4-7): shu to'lovning o'z taqsimoti — [{inv, cash}] (yo'q / mos kelmasa — NULL: avvalgi qoida)
  v_alloc jsonb; v_asum numeric; v_aok boolean;
  v_a jsonb; v_i record; v_take numeric; v_need numeric; v_ip numeric; v_ist text;
  v_invs jsonb := '[]'::jsonb;
begin
  -- Ruxsat: pulни QAYTARISH — sezgir money-move. Faqat direktor/moliya yoki server (Uzum/Click webhook).
  -- Kassir EMAS (kassir faqat to'lov QABUL qiladi, qaytarmaydi).
  v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  if not (app.is_admin() or app.is_finance()
          or coalesce(v_claims->>'role','') = 'service_role') then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  p_amount := coalesce(p_amount, 0);
  if p_amount <= 0 then return jsonb_build_object('ok', false, 'reason', 'amount<=0'); end if;
  v_provider := coalesce(nullif(p_provider, ''), 'uzum');

  -- 1) Invoysни qulflab o'qib, notfound holatини posbonNI OLMASDAN qaytaramiz
  --    (apply_to_invoice bilan bir xil xavfsiz tartib). for update -> parallel reverse'lar seriyalanadi.
  --    paid: ESKI 'paid' yozuvlarda paidAmount 0 bo'lishi mumkin -> to'langan = amount (admin.html paidOf kabi);
  --    aks holda butun summa aloqasiz avansdan qaytarib olinardi.
  --    QULF TARTIBI: AVVAL o'quvchi advisory qulfi, KEYIN qator (apply_payment / reprice_invoice bilan BIR XIL).
  --    Avval teskari (qator -> advisory) edi: bir vaqtda kelgan apply_payment/qayta hisoblash bilan o'zaro
  --    qulflanish (40P01) Uzum/Click so'rovini xato bilan uzardi.
  select "studentId" into v_sid from public.invoices where id = p_invoice;
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  -- 2) O'quvchi bo'yicha boshqa to'lovlar bilan seriyalash (apply_payment/apply_to_invoice bilan bir xil advisory lock).
  perform pg_advisory_xact_lock(hashtext('iqror_pay:' || coalesce(v_sid, '')));
  select id, "studentId", coalesce(amount,0) as amount,
         case when status = 'paid' then greatest(coalesce("paidAmount",0), coalesce(amount,0)) else coalesce("paidAmount",0) end as paid, status
    into v_inv from public.invoices where id = p_invoice for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'notfound'); end if;
  if coalesce(v_inv."studentId",'') <> coalesce(v_sid,'') then   -- oraliqda kalit o'zgargan — chaqiruvchi qayta urinadi
    return jsonb_build_object('ok', false, 'error', 'retry');
  end if;

  -- 3) IDEMPOTENTLIK POSBONI: aynan shu reverse faqat BIR marta pulни harakatlantiradi. Bir xil
  --    p_ref bilan qayta chaqirilса (webhook retry / crash-recovery) -> {dup:true}, invoice/avans
  --    IKKI marta kamaymaydi. applied_payments'da 'reverse:'+ref namespace (apply bilan to'qnashmaydi).
  if p_ref is not null and p_ref <> '' then
    insert into public.applied_payments(id, "studentId", amount, "createdAt")
      values ('reverse:' || p_ref, coalesce(v_sid,''), p_amount, now())
      on conflict (id) do nothing;
    get diagnostics v_inserted = row_count;
    -- Takroriy chaqiruv: BIRINCHI natija ham qaytadi (masalan «unrecovered») — provayder qayta yuborganda yoki javob
    --   yo'qolganda «qo'lda qaytarish» belgisi tushib qolmasin.
    if v_inserted = 0 then
      return coalesce((select ap.result from public.applied_payments ap where ap.id = 'reverse:' || p_ref), '{}'::jsonb)
             || jsonb_build_object('dup', true, 'ref', p_ref);
    end if;
  end if;

  -- Audit 2026-12-17 (R4-7): provayder qaytarishi (server; p_ref — to'lov qatori id si: 'uzum_<transId>', 'click_<ct>') — shu to'lovning O'Z
  --   taqsimoti (F3.7, payment_allocations: webhook yo'li yozgan, kassa hujjatisiz, aniq rejim, summasi to'lovga teng) bo'lsa, pul AYNAN
  --   o'sha joylardan qaytariladi: fakturaga tushgan puli (fromCash) — o'sha fakturadan (ortig'i avans orqali boshqa oy fakturasiga o'tgan
  --   bo'lsa — o'sha fakturadan ham), avansga qolgani — avansdan. Avval summa doim avval p_invoice ning to'langan qismidan olinardi: masalan
  --   faktura shu orada NAQD to'langan va Uzum puli to'liq avansga o'tgan bo'lsa, qaytarish naqd to'langan fakturani qayta qarzga aylantirib,
  --   Uzum puli avansda qolardi (bosh kitob esa storno'ni taqsimot bo'yicha — 6310 dan — yozadi, kichik daftar bilan farq). Avansdan olib
  --   bo'lmagani — avvalgidek «unrecovered» (qo'lda qaytarish navbati). Taqsimot yo'q / 'fallback' / qo'lda qaytarish ('mrev:' kaliti,
  --   Direktor / moliya) — avvalgi qoida (kassa tekshiruvlari ham o'zgarmagan).
  if coalesce(v_claims->>'role','') = 'service_role' and coalesce(p_ref, '') <> '' and to_regclass('public.payment_allocations') is not null then
    execute 'select jsonb_agg(jsonb_build_object(''inv'', a."invoiceId", ''cash'', coalesce(a."fromCash", 0))
                              order by a."invoiceId" is null, a.month, a."invoiceId", a.id),
                    coalesce(sum(a."fromCash"), 0),
                    bool_and(coalesce(a.mode, '''') = ''exact'' and coalesce(a."studentId", '''') = $2)
               from public.payment_allocations a where a."paymentId" = $1 and a."docId" is null'
      into v_alloc, v_asum, v_aok using p_ref, coalesce(v_sid, '');
    if v_alloc is null or not coalesce(v_aok, false) or abs(v_asum - p_amount) >= 0.01 then v_alloc := null; end if;
  end if;

  -- Moliya rejasi 1a (g8; kassa moduli o'rnatilgan bazada — payment_allocations / cash_docs, kassa.sql): KASSA HUJJATI bilan to'langan pul
  --   (naqd kirim orderi yoki o'zaro hisob dalolatnomasi — taqsimoti fakturaga yozilgan, kassadan qaytarilgani ayirilgan) bu yo'l bilan
  --   ayirilmaydi: fakturaning qolgan to'langan summasi shundan kam bo'lmasin — xato bo'lsa «Kassa»da orderni shu kunda bekor qilish yoki
  --   Direktorning «Qaytarish»i (kassadan chiqim orderi bilan). Kassa ishlay boshlagach (asosiy kassa kuni bor — avansda kirim orderidan o'tgan
  --   naqd ortiqcha bo'lishi mumkin) avansdan qaytarib olish (summa fakturaning to'langan qismidan katta) — faqat to'lov serveri (provayder
  --   qaytarishi); avans — Direktorning «Avansni tuzatish»i orqali (jurnal bilan). Server (Click / Uzum webhook), kassasiz baza va hali
  --   ishlamagan (yashirin o'rnatilgan) kassa — avvalgidek.
  if coalesce(v_claims->>'role','') <> 'service_role' and to_regclass('public.payment_allocations') is not null then
    execute 'select coalesce(sum(a."fromCash" + a."fromCredit"), 0) from public.payment_allocations a join public.cash_docs c on c.id = a."docId"
              where a."invoiceId" = $1 and c.status = ''posted'''
      into v_kdoc using p_invoice;
    execute 'select coalesce(sum(r.amount), 0) from public.refunds r where r.target = ''invoice'' and r."targetId" = $1 and r."cashDocId" is not null'
      into v_kref using p_invoice;
    v_kdoc := greatest(0, v_kdoc - v_kref);
    if v_kdoc > 0 and v_inv.paid - least(p_amount, v_inv.paid) < v_kdoc - 0.5 then
      raise exception 'Bu fakturaning % so''m qismi kassa hujjati (naqd kirim orderi yoki o''zaro hisob dalolatnomasi) bilan to''langan — uni bu yo''l bilan ayirib bo''lmaydi (ayirish mumkin: % so''m). Xato bo''lsa — «Kassa»da orderni shu kunda bekor qiling yoki Direktor «Qaytarish» bilan kassadan qaytaradi',
        trim_scale(v_kdoc), trim_scale(greatest(0, v_inv.paid - v_kdoc)) using errcode = '42501', hint = 'kassa:linked_row';
    end if;
    if p_amount > v_inv.paid + 0.5 then
      execute 'select exists (select 1 from public.cash_days d join public.cash_desks k on k.id = d.desk where not k."isTest")' into v_kday;
    end if;
    if v_kday then
      raise exception 'Ayiriladigan summa fakturaning to''langan qismidan (% so''m) katta: avansdan qaytarib olish bu yo''l bilan bo''lmaydi (faqat to''lov serveri — provayder qaytarishi); avans — Direktorning «Avansni tuzatish»i orqali',
        trim_scale(v_inv.paid) using errcode = '42501', hint = 'kassa:reverse_credit';
    end if;
  end if;

  -- 4) AYNAN shu tranzaksiya summasini ayiramiz (boshqa to'lovlar saqlanadi): paidAmount'dan
  --    min(summa, paid), qolган ortiqcha (avansга o'tган qism) student_credit'dan qaytariladi.
  --    R4-7: taqsimot bo'lsa — p_invoice dan faqat shu to'lovning unga tushgan puli (fakturaning hozirgi to'langan qismidan ko'p emas).
  if v_alloc is null then
    v_from_invoice := least(p_amount, v_inv.paid);
  else
    select coalesce(sum((x ->> 'cash')::numeric), 0) into v_take from jsonb_array_elements(v_alloc) x where x ->> 'inv' = p_invoice;
    v_from_invoice := least(v_take, v_inv.paid, p_amount);
  end if;
  v_from_credit  := greatest(0, p_amount - v_from_invoice);
  v_newpaid := greatest(0, v_inv.paid - v_from_invoice);
  -- To'liq qaytarilsa -> 'pending' (NE 'reversed'): refund_invoice kabi QARZ TIRILADI (ota-ona pulni
  --   qaytarib oldi, lekin o'qish haqi hali qarzda — aks holda moliya hamma joyida qarz=0 ko'rib,
  --   undiruvni to'xtatardi). «reversedAt» belgisi audit sifatida saqlanadi.
  --   BEKOR QILINGAN faktura (masalan holat bo'yicha '[holat]' bekor — puli avansga o'tgan) bekorligicha qoladi:
  --   aks holda qaytarishdan keyin to'liq narxli «kutilmoqda» qarz bo'lib tirilardi (pul esa avansdan olingan).
  v_status  := case when v_inv.status in ('canceled','reversed') then v_inv.status
                    when v_newpaid <= 0 then 'pending'
                    when v_newpaid >= v_inv.amount - 0.5 then 'paid'
                    else 'partial' end;
  -- R4-7: taqsimot bo'yicha qaytarishda shu to'lov puli tushmagan p_invoice ga tegilmaydi (holati, to'langan qismi o'zgarmaydi).
  if v_alloc is null or v_from_invoice > 0 then
    update public.invoices
       set "paidAmount" = v_newpaid, status = v_status, "reversedAt" = now()
     where id = p_invoice;
  else
    v_status := coalesce(v_inv.status, '');
  end if;

  -- R4-7: taqsimotda shu to'lovning boshqa oy fakturasi qatori bo'lsa (bu relizgacha yozilgan taqsimot: ortiqcha avans orqali
  --   app.credit_sweep bilan o'tgan qism o'sha fakturaga «puldan» yozilardi) — o'sha qism shu fakturalardan qaytariladi (o'quvchi navbat
  --   qulfi ostida, qatorlar qulflanib; boshqa o'quvchiniki bo'lib qolgan faktura — o'tkaziladi). Yangi taqsimotda ortiqcha — fakturasiz
  --   6310 qatori (audit-5.sql, R4-1): u avansdan qaytariladi; avans shu orada sarflangan bo'lsa — «unrecovered» (qo'lda qaytarish navbati).
  --   Fakturadan olib bo'lmagani (shu orada qaytarilgan / bekor qilingan) — avvalgidek avansdan.
  if v_alloc is not null then
    v_need := v_from_credit;
    for v_a in select x from jsonb_array_elements(v_alloc) x
                where x ->> 'inv' is not null and x ->> 'inv' <> p_invoice and coalesce((x ->> 'cash')::numeric, 0) > 0 loop
      exit when v_need <= 0;
      select i.id, coalesce(i.amount, 0) as amount, coalesce(i.status, '') as status, coalesce(i."studentId", '') as sid,
             case when i.status = 'paid' then greatest(coalesce(i."paidAmount", 0), coalesce(i.amount, 0)) else coalesce(i."paidAmount", 0) end as paid
        into v_i from public.invoices i where i.id = v_a ->> 'inv' for update;
      if not found or v_i.sid <> coalesce(v_sid, '') then continue; end if;
      v_take := least((v_a ->> 'cash')::numeric, v_i.paid, v_need);
      if v_take <= 0 then continue; end if;
      v_ip := greatest(0, v_i.paid - v_take);
      v_ist := case when v_i.status in ('canceled', 'reversed') then v_i.status
                    when v_ip <= 0 then 'pending'
                    when v_ip >= v_i.amount - 0.5 then 'paid'
                    else 'partial' end;
      update public.invoices set "paidAmount" = v_ip, status = v_ist, "reversedAt" = now() where id = v_i.id;
      v_need := v_need - v_take;
      v_from_invoice := v_from_invoice + v_take;
      v_invs := v_invs || jsonb_build_object('id', v_i.id, 'from', v_take, 'newPaid', v_ip, 'status', v_ist);
    end loop;
    v_from_credit := greatest(0, v_need);
  end if;

  -- 5) Avansга o'tган ortiqcha qismни qaytarib olamiz (avans manfiy bo'lmaydi: max(0, …)).
  if v_from_credit > 0 and v_sid is not null and v_sid <> '' then
    select coalesce(credit,0) into v_cr from public.student_credit where id = v_sid for update;
    if not found then v_cr := 0; end if;
    insert into public.student_credit(id, "studentId", credit, "updatedAt")
      values (v_sid, v_sid, greatest(0, v_cr - v_from_credit), now())
      on conflict (id) do update set credit = excluded.credit, "updatedAt" = now();
    select name into v_name from public.students where id = v_sid or "studentId" = v_sid limit 1;
    -- delta = HAQIQATDA olib tashlangan avans (= least(mavjud, qaytariladigan)); aks holda avans
    --   allaqachon (qisman) sarflangan bo'lsa, delta balanceAfter bilan mos kelmay, ledger yig'indisi buziladi.
    insert into public.credit_ledger(id, "studentId", "studentName", delta, "balanceAfter", reason, provider, "at")
      values (gen_random_uuid()::text, v_sid, coalesce(v_name,''), -least(v_cr, v_from_credit),
              greatest(0, v_cr - v_from_credit), 'reversed', v_provider, now());
  end if;

  -- unrecovered: avansdan qaytarib olinishi kerak bo'lgan, lekin avans allaqachon sarflangani uchun OLINMAGAN qism
  --   (chaqiruvchi — pay-server — buni «qo'lda qaytarish» navbatiga qo'yadi; jim yo'qolmasin).
  --   R4-7: status / newPaid — p_invoice niki; fromInvoice — fakturalardan jami ayirilgan; taqsimot bo'yicha bo'lsa 'alloc' va boshqa
  --   fakturalar ro'yxati ('invoices').
  v_res := jsonb_build_object('ok', true, 'status', v_status, 'fromInvoice', v_from_invoice,
                            'fromCredit', v_from_credit, 'newPaid', v_newpaid, 'studentId', coalesce(v_sid,''),
                            'unrecovered', greatest(0, v_from_credit - (case when v_sid is not null and v_sid <> '' then v_cr else 0 end)));
  if v_alloc is not null then
    v_res := v_res || jsonb_build_object('alloc', true, 'invoices', v_invs);
  end if;
  if p_ref is not null and p_ref <> '' then
    update public.applied_payments set result = v_res where id = 'reverse:' || p_ref;
  end if;
  return v_res;
end $$;
revoke all on function public.reverse_payment(text, numeric, text, text) from public;
grant execute on function public.reverse_payment(text, numeric, text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
