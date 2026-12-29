\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: reattribute-avans.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- reattribute_avans — noto'g'ri o'quvchiga tushgan AVANSNI to'g'risiga ko'chirish.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
-- Idempotent (CREATE OR REPLACE) — funksiyani o'rnatadi. run-all.sql + deploy.sh'да.
--
-- QACHON KERAK: bir xil telefonли to'lovlar noto'g'ri bir bolага 'applied' bo'lib,
--   uning avansига o'tirib qolganда. Bu funksiya manba avansdan p_amount ni AYIRADI
--   va uni to'g'ri o'quvchiга apply_payment orqali QO'LLAYDI (fakturasini yopadi,
--   ortig'i o'sha bolaning avansига). Har ikkala harakat credit_ledger'ga yoziladi.
--
--   ★ Money-move — faqat DIREKTOR/MOLIYA yoki server (service_role). BITTA tranzaksiya
--     (atomik): apply_payment xato bersa — manbadan ayirish ham bekor bo'ladi.
--
--   KIMGA (egasi qarori, 2026-12-29): avans BOSHQA bolaga ko'chmaydi — faqat aka-ukaga (app.sibling_why — oila-qoidalar.sql: ikkala
--     kartada bitta ota-ona telefoni va umumiy familiya / ota-ona ismi). Bu hammaga, Direktorga ham. Kim: Moliya menejeri (o'zi bajargani —
--     tasdiq; kartaning telefoni yoki F.I.Sh ini 30 kun ichida o'zi o'zgartirgan bo'lsa — boshqa Moliya menejeri); Direktor — faqat faol Moliya
--     menejeri hisobi bo'lmasa; server. Izoh majburiy, kim bajargani jurnalda (note) va tarixda.
--   ADASHIB BIRIKTIRILGAN TO'LOV — avans ko'chirish emas: p_ref = shu to'lovning ID'si (payments.id). Shunda aka-uka sharti yo'q, lekin
--     to'lov manba o'quvchiga biriktirilgan haqiqiy to'lov, summa undan oshmasligi va qo'llangan bo'lishi shart; bitta to'lov bir marta
--     tuzatiladi; faqat Direktor yoki server. Hali biriktirilmagan to'lov avvalgidek (assign_payment, split_payment — ular bu yerga kirmaydi).
--
--   Ishlatish (admin TASDIQLAGACH, har biriга alohida). 5-argument p_ref — TAKRORLANISH
--   himoyasi: bir xil ref bilan ikki marta ishga tushirilса, 2-marta {dup:true} qaytadi
--   (pul ikki marta KO'CHMAYDI). Har ko'chirishga NOYOB ref bering:
--     select public.reattribute_avans('IQ-9259','IQ-9256', 2610000, 'Familiya Ism 2B', 'move-2026-09-01');
-- =====================================================================
-- Eski 4-argli imzoni olib tashlaymiz (yangi 5-argli, p_ref bilan almashtiramiz) — aks holда
-- 4-argli chaqiruv ikkala imzoga mos kelib "function is not unique" xatosini berardi.
drop function if exists public.reattribute_avans(text, text, numeric, text);
create or replace function public.reattribute_avans(p_from text, p_to text, p_amount numeric, p_note text default '', p_ref text default '')
returns jsonb language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_from text; v_to text;
  v_from_credit numeric := 0;
  v_fname text;
  v_claims jsonb;
  v_res jsonb;
  v_inserted int := 0;
  v_k text; v_dfrom text; v_dto text; v_srv boolean; v_pay record; v_why text; v_actor text; v_own timestamptz;
begin
  -- Ruxsat: pul ko'chirish — faqat direktor/moliya yoki server (kim qaysi holatda — quyida, o'quvchilar aniqlangach).
  v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  if not (app.is_admin() or app.is_finance()
          or coalesce(v_claims->>'role','') = 'service_role') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  p_amount := coalesce(p_amount, 0);
  if p_amount <= 0 then return jsonb_build_object('ok', false, 'reason', 'amount<=0'); end if;
  if p_amount = 'NaN'::numeric or p_amount >= 1e12 then return jsonb_build_object('ok', false, 'reason', 'bad-amount'); end if;
  -- p_ref MAJBURIY: takrorlanish himoyasi (va audit izi) HAR DOIM bo'lsin. Refsiz
  --   ikki marta chaqirilса pul ikki marta ko'chib ketardi.
  if coalesce(p_ref, '') = '' then return jsonb_build_object('ok', false, 'reason', 'ref-required'); end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then
    return jsonb_build_object('ok', false, 'reason', 'note-required', 'error', 'Nega ko''chirilayotganini yozing (kamida 3 belgi).');
  end if;

  -- Kanonik studentId (audit-7 kabi): _id yoki studentId kelishi mumkin.
  select id, "studentId" into v_dfrom, v_from from public.students where id = p_from or "studentId" = p_from order by (id = p_from) desc limit 1;
  v_from := coalesce(nullif(v_from, ''), p_from);
  select id, "studentId" into v_dto, v_to   from public.students where id = p_to   or "studentId" = p_to   order by (id = p_to) desc limit 1;
  v_to := coalesce(nullif(v_to, ''), p_to);
  if v_from = v_to then return jsonb_build_object('ok', false, 'reason', 'from=to'); end if;
  if v_dto is null then return jsonb_build_object('ok', false, 'reason', 'student-notfound', 'error', 'Qabul qiluvchi o''quvchi topilmadi.'); end if;

  -- Kimga va kim (egasi qarori 2026-12-29 — fayl boshidagi izoh).
  v_srv := coalesce(v_claims->>'role','') = 'service_role';
  select p.id, p."studentId" as sid, coalesce(p.amount, 0) as amount, coalesce(p.status, '') as status, coalesce(p.provider, '') as provider
    into v_pay from public.payments p where p.id = p_ref;
  if found then   -- adashib biriktirilgan to'lovni tuzatish
    if not (app.is_admin() or v_srv) then
      raise exception 'Adashib biriktirilgan to''lovni faqat Direktor tuzatadi' using errcode = '42501';
    end if;
    if coalesce(v_pay.sid, '') not in (v_from, v_dfrom) or v_pay.status not in ('applied', 'confirmed', 'paid') or v_pay.provider in ('reattr', 'credit')
       or p_amount > v_pay.amount + 0.5 then
      return jsonb_build_object('ok', false, 'reason', 'bad-payment',
        'error', 'Bu to''lov manba o''quvchiga biriktirilgan emas, qo''llanmagan yoki summasi kam.');
    end if;
  else
    v_why := case when v_dfrom is null then 'phone' else app.sibling_why(v_dfrom, v_dto) end;
    if v_why <> '' then
      return jsonb_build_object('ok', false, 'reason', 'not-siblings', 'why', v_why, 'error', app.sibling_text(v_why));
    end if;
    if not (v_srv or app.credit_move_ok()) then
      return jsonb_build_object('ok', false, 'reason', 'finance-mgr', 'error', 'Avansni aka-ukaga Moliya menejeri ko''chiradi (egasi qarori).');
    end if;
    -- Kartani o'zi to'ldirgan odam pulni o'zi ko'chirmaydi (Direktor va server — yuqoridagi qoida bo'yicha).
    if not v_srv and not app.is_admin() then
      v_own := app.card_own_edit(v_dfrom, v_dto);
      if v_own is not null then
        return jsonb_build_object('ok', false, 'reason', 'own-edit', 'until', v_own + interval '30 days',
          'error', 'Bu ikki boladan birining telefoni yoki F.I.Sh ini yaqinda o''zingiz o''zgartirgansiz — avansni ular orasida siz ko''chira olmaysiz. Boshqa Moliya menejeri ko''chiradi yoki '
                   || to_char((v_own + interval '30 days') at time zone 'Asia/Tashkent', 'DD.MM.YYYY') || ' dan keyin o''zingiz.');
      end if;
    end if;
  end if;
  v_actor := coalesce((select coalesce(nullif(btrim(u.name), ''), nullif(btrim(u.email), ''), u.id) from public.users u where u.id = app.uid()), 'server');

  -- Manba avansини qulflab tekshiramiz.
  -- Audit 2026-12-17 (R8-7): IKKALA o'quvchining navbat qulfi OLDINDAN, bitta kanonik tartibda (qulf kaliti — hashtext — bo'yicha; split_payment
  --   ham shunday). Avval faqat manba qulflanib, qabul qiluvchi qulfi keyinroq apply_payment ichida olinardi: bir vaqtda kelgan bo'lish
  --   (split_payment — o'quvchilar jsonb kalit tartibida) yoki teskari ko'chirish (A->B va B->A) bilan o'zaro qulflanish (40P01) — tranzaksiyalardan
  --   biri xato bilan uzilardi. apply_payment shu qulfni qayta oladi (tranzaksiya qulfi qayta kiriladi).
  for v_k in select k from unnest(array[v_from, v_to]) as t(k) order by hashtext('iqror_pay:' || k), k loop
    perform pg_advisory_xact_lock(hashtext('iqror_pay:' || v_k));
  end loop;
  -- Shu ref bilan ko'chirish ALLAQACHON bajarilgan bo'lsa (tarmoq qayta urinishi / ikki marta bosish) — validatsiyadan
  --   OLDIN {dup}: aks holda manba avansi endi yetmagani uchun «insufficient» qaytib, bajarilgan amal xato bo'lib ko'rinardi.
  --   (Faqat o'qish — muvaffaqiyatsiz urinish ref'ni «yoqmaydi»; posbon pastda, validatsiyadan keyin yoziladi.)
  if exists (select 1 from public.applied_payments where id = 'reattr:' || p_ref) then
    return jsonb_build_object('dup', true, 'ref', p_ref);
  end if;
  select coalesce(credit, 0) into v_from_credit from public.student_credit where id = v_from for update;
  if coalesce(v_from_credit, 0) < p_amount - 0.5 then
    return jsonb_build_object('ok', false, 'reason', 'insufficient', 'have', coalesce(v_from_credit, 0), 'need', p_amount);
  end if;
  -- 0,5 so'mgacha yaxlitlash farqi — boridan ortig'i ko'chmaydi: manba avansi manfiyga tushmasin.
  p_amount := least(p_amount, coalesce(v_from_credit, 0));
  if p_amount <= 0 then return jsonb_build_object('ok', false, 'reason', 'insufficient', 'have', coalesce(v_from_credit, 0), 'need', p_amount); end if;

  -- TAKRORLANISHДАН HIMOYA — endi, VALIDATSIYA O'TGACH (aks holда muvaffaqiyatsiz urinish ham
  --   ref'ni "yoqib" yuborib, keyingi TO'G'RI urinishни {dup} bilan bloklardi). Kanonik v_to bilan.
  insert into public.applied_payments(id, "studentId", amount, "createdAt")
    values ('reattr:' || p_ref, v_to, p_amount, now()) on conflict (id) do nothing;
  get diagnostics v_inserted = row_count;
  if v_inserted = 0 then return jsonb_build_object('dup', true, 'ref', p_ref); end if;

  -- 1) Manbadan AYIRAMIZ + jurnal.
  update public.student_credit set credit = credit - p_amount, "updatedAt" = now() where id = v_from;
  select name into v_fname from public.students where id = v_from or "studentId" = v_from limit 1;
  insert into public.credit_ledger(id, "studentId", "studentName", delta, "balanceAfter", reason, provider, note, "at")
    values (gen_random_uuid()::text, v_from, coalesce(v_fname, ''), -p_amount, v_from_credit - p_amount,
            'reattribute-out' || case when coalesce(p_note,'') <> '' then ' → ' || p_to || ' (' || p_note || ')' else ' → ' || p_to end,
            'reattr', case when v_pay.id is null then 'aka-ukaga; ' else 'adashib biriktirilgan to''lov; ' end || v_actor, now());

  -- 1b) TO'LOV YOZUVI ham pul bilan birga ko'chadi (Moliya tekshiruvi: P = I + C har o'quvchida). Ikki imzoli
  --     qator: manbadan −, qabul qiluvchiga + (provider 'reattr' — kassa/chek hisobotlariga KIRMAYDI). Avval yozuv
  --     manbada qolib, qabul qiluvchi doimiy «⚠️ Ortiqcha (soxta)», manba «Qo'llanmagan» ko'rinardi.
  insert into public.payments(id, "studentId", provider, amount, status, matched, "payerName", "createdAt")
    values ('reattr:' || p_ref || ':out', v_from, 'reattr', -p_amount, 'applied', true, coalesce(v_fname,''), now()),
           ('reattr:' || p_ref || ':in',  v_to,   'reattr',  p_amount, 'applied', true, coalesce(v_fname,''), now())
    on conflict (id) do nothing;

  -- 2) To'g'ri o'quvchига QO'LLAYMIZ (fakturasi + ortiqcha avans). apply_payment ichki
  --    ravishda kanonik kalitga keltiradi, jurnal ham yozadi.
  --    Ichki pul RPC'si bayrog'i: apply_payment musbat summani payments qatorisiz qabul qilmaydi (RF-04) — bu yerda pul
  --    yangi emas (boshqa o'quvchining avansidan ko'chadi, 1b-banddagi 'reattr' qatorlari yozilgan).
  perform set_config('iqror.money_rpc', '1', true);
  v_res := public.apply_payment(v_to, p_amount, 'reattr',
             'reattr-' || v_from || '-' || v_to || '-' || substr(md5(random()::text || clock_timestamp()::text), 1, 10));
  perform set_config('iqror.money_rpc', '', true);

  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'amount', p_amount, 'target', v_res);
end $$;
grant execute on function public.reattribute_avans(text, text, numeric, text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
