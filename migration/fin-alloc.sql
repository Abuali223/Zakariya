\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-alloc.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-alloc.sql — MOLIYA ISH REJASI, 3-BOSQICH (F3.7, ixtiyoriy): BARCHA KANALLAR UCHUN `payment_allocations`.
--   Reja: «barcha kanallar uchun payment_allocations»; qabul mezoni: «Webhook testlari».
--   Avval taqsimot (to'lov qaysi fakturaga, avansdan / puldan qancha, 4010 yoki 6310) faqat kassa yo'lida yozilardi — naqd KO-1
--   (kassa-pay.sql: kassa_tuition_post) va o'zaro hisob (kassa-links.sql). Click, Uzum, bank / terminal va boshqa naqdsiz to'lovlar
--   balansga apply_payment (audit-7.sql) yoki apply_to_invoice (audit-5.sql) bilan qo'llanadi, lekin taqsimot izi qolmasdi.
--   Endi shu ikki funksiya (o'z fayllarida, ixcham qo'shimcha bilan) to'lovdan OLDINGI holatni oladi (app.fin_alloc_snap) va
--   qo'llangandan KEYIN taqsimotni yozadi (app.fin_alloc_write) — o'sha tranzaksiyada, o'quvchi navbat qulfi (L1) ostida.
--   apply_to_invoice da — ortiqcha avansga yozilgach, lekin avans boshqa fakturalarga qo'llanishidan (app.credit_sweep) OLDIN: ortiqcha
--   fakturasiz 6310 qatori bo'ladi, uning boshqa fakturaga o'tishi esa bosh kitobda faqat PR-08 (avval o'sha so'm «puldan» 4010 deb
--   ham, PR-08 bilan ham — ikki marta yozilardi; audit 2026-12-17, R4-1).
--   Kassa moduli yo'q bazada (prod zanjiri) funksiyalar bu yordamchilarni topmaydi — xatti-harakat o'zgarmaydi.
--
--   Qoidalar (kassa_tuition_alloc bilan bir xil):
--     • eski avans avval sarflanadi (eng eski fakturadan); aniq fakturaga to'lov (apply_to_invoice) — o'sha faktura avval puldan;
--     • faktura oyi joriy oydan keyin — 6310 (kelgusi oy, avans), aks holda 4010; ortiqcha pul — fakturasiz qator, 6310;
--     • nazorat: yangi avans = sarflanmagan eski avans + ortiqcha pul. Mos kelmasa (bir paytda boshqa tuzatish) — bitta qator
--       (4010, butun summa), mode = 'fallback'.
--   Yozilmaydi: summa 0 (avansni qayta taqsimlash), to'lov kaliti yo'q, avans ko'chirish ('reattr'), o'zaro hisob ('offset' —
--   kassa-links.sql o'zi yozadi), kassa funksiyasi ichidagi chaqiruv va kassa orqali o'tadigan naqd to'lov (kassa_tuition_post o'zi
--   yozadi), shu to'lov uchun taqsimot allaqachon bor bo'lsa.
--   To'lov kaliti: webhook posboni kaliti (Click — click_trans_id, Uzum — 'uzum_'+transId; faktura terminal bo'lib balansga o'tgani —
--   oxirida '_cr'). Taqsimotdagi "paymentId" — payments qatori id si (kalit, '_cr' siz kalit yoki 'click_' + kalit — qaysi biri bor).
--   Bekor qilish / qaytarish taqsimotni o'zgartirmaydi (jadval faqat qo'shiladi): to'lov holati (reversed / canceled) hal qiladi —
--   naqd KO-1 bekor qilinganda ham taqsimot qatorlari shunday qoladi.
--   Eski (F3.7 dan oldingi) naqdsiz to'lovlarga taqsimot qayta tiklanmaydi — bosh kitob (F4) ularni sverka orqali oladi.
-- =====================================================================

-- Kanal va usul: kassa qatorlarida bo'sh (kanal — naqd, usul — kassa hujjati suratida).
alter table public.payment_allocations add column if not exists channel text;
alter table public.payment_allocations add column if not exists mode text;
create index if not exists payment_allocations_channel_idx on public.payment_allocations (channel) where channel is not null;

-- To'lovdan OLDINGI holat (chaqiruvchi o'quvchi navbat qulfini — L1 — ushlab turadi). Yozilmaydigan holatda — NULL.
create or replace function app.fin_alloc_snap(p_sid text, p_amount numeric, p_provider text, p_pay_id text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_prov text := lower(btrim(coalesce(p_provider, ''))); v_c numeric;
begin
  if coalesce(p_amount, 0) <= 0 or nullif(btrim(coalesce(p_pay_id, '')), '') is null or coalesce(p_sid, '') = ''
     or v_prov in ('reattr', 'offset', 'credit')
     or coalesce(current_setting('iqror.kassa_rpc', true), '') = '1'
     or (v_prov = 'cash' and to_regprocedure('app.kassa_tuition_before(text,date,timestamptz,text)') is not null) then
    return null;
  end if;
  select c.credit into v_c from public.student_credit c where c.id = p_sid;
  return jsonb_build_object('sid', p_sid, 'credit', coalesce(v_c, 0), 'invoices', coalesce((
    select jsonb_agg(jsonb_build_object('id', i.id, 'month', i.month, 'paid', coalesce(i."paidAmount", 0))
                     order by coalesce(nullif(i.month, ''), i.id), i.id)
      from public.invoices i
     where i."studentId" = p_sid and (i.status is null or i.status not in ('paid', 'canceled', 'reversed'))), '[]'::jsonb));
end $$;
revoke all on function app.fin_alloc_snap(text, numeric, text, text) from public, anon, authenticated;

-- Qo'llangandan KEYIN: taqsimotni hisoblab yozadi. p_target — aniq faktura (apply_to_invoice), bo'lmasa NULL.
create or replace function app.fin_alloc_write(p_pay_id text, p_amount numeric, p_provider text, p_snap jsonb, p_target text)
returns void language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_sid text := p_snap ->> 'sid'; v_c0 numeric := coalesce((p_snap ->> 'credit')::numeric, 0); v_c1 numeric;
  v_month text := to_char(app.fin_today(), 'YYYY-MM');
  v_key text := btrim(p_pay_id); v_base text; v_pid text; v_prov text := lower(btrim(coalesce(p_provider, '')));
  -- Audit 2026-12-15 (L1): eski avans 0 dan kam hisoblanmaydi — kichik manfiy avans (−0,5…0, audit-8 ruxsat beradi) «avansdan» qismni
  --   manfiy qilib, payment_allocations ("fromCredit" >= 0) cheklovini buzardi va shu o'quvchining har naqdsiz to'lovi xato bilan qaytardi;
  --   endi nazorat (yangi avans = qoldiq + pul) mos kelmaydi -> bitta qator (fallback).
  v_cash numeric := p_amount; v_rem numeric := greatest(v_c0, 0); v_ok boolean := true;
  v_inv jsonb; v_paid numeric; v_delta numeric; v_fc numeric; v_fk numeric; v_acct text;
  v_alloc jsonb := '[]'::jsonb; v_flag text;
begin
  if p_snap is null or coalesce(p_amount, 0) <= 0 then return; end if;
  v_base := regexp_replace(v_key, '_cr$', '');
  select p.id into v_pid from public.payments p where p.id in (v_key, v_base, 'click_' || v_base)
   order by (p.id = v_key) desc, (p.id = v_base) desc limit 1;
  v_pid := coalesce(v_pid, v_key);
  if exists (select 1 from public.payment_allocations a where a."paymentId" = v_pid) then return; end if;
  select c.credit into v_c1 from public.student_credit c where c.id = v_sid;
  v_c1 := coalesce(v_c1, 0);
  -- aniq faktura birinchi (avval puldan), keyin qolganlari oy tartibida (avval eski avansdan)
  for v_inv in select x from jsonb_array_elements(p_snap -> 'invoices') with ordinality t(x, o)
                order by (x ->> 'id' is not distinct from p_target) desc, o loop
    select coalesce(i."paidAmount", 0) into v_paid from public.invoices i where i.id = v_inv ->> 'id';
    v_delta := coalesce(v_paid, 0) - (v_inv ->> 'paid')::numeric;
    if v_delta is null or v_delta <= 0 then continue; end if;
    if v_inv ->> 'id' is not distinct from p_target then
      v_fk := least(v_delta, v_cash); v_fc := v_delta - v_fk;
    else
      v_fc := least(v_delta, v_rem); v_fk := v_delta - v_fc;
    end if;
    if v_fc > v_rem + 0.001 or v_fk > v_cash + 0.001 then v_ok := false; exit; end if;
    v_rem := v_rem - v_fc; v_cash := v_cash - v_fk;
    v_acct := case when coalesce(v_inv ->> 'month', '') ~ '^\d{4}-\d{2}$' and (v_inv ->> 'month') > v_month then '6310' else '4010' end;
    v_alloc := v_alloc || jsonb_build_object('invoiceId', v_inv ->> 'id', 'month', v_inv ->> 'month', 'fromCash', v_fk, 'fromCredit', v_fc, 'account', v_acct);
  end loop;
  if not v_ok or abs(v_c1 - (v_rem + v_cash)) >= 0.01 then
    v_alloc := jsonb_build_array(jsonb_build_object('invoiceId', null, 'month', null, 'fromCash', p_amount, 'fromCredit', 0, 'account', '4010'));
    v_ok := false;
  elsif v_cash > 0 then
    v_alloc := v_alloc || jsonb_build_object('invoiceId', null, 'month', null, 'fromCash', v_cash, 'fromCredit', 0, 'account', '6310');
  end if;
  -- Taqsimot jadvali faqat kassa bayrog'i bilan yoziladi (trg_kassa_append_only) — shu qo'shish uchungina.
  v_flag := coalesce(current_setting('iqror.kassa_rpc', true), '');
  perform set_config('iqror.kassa_rpc', '1', true);
  insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode)
    select 'pa_' || replace(gen_random_uuid()::text, '-', ''), v_pid, null, v_sid, a ->> 'invoiceId', a ->> 'month',
           (a ->> 'fromCash')::numeric, (a ->> 'fromCredit')::numeric, a ->> 'account',
           coalesce(nullif(v_prov, ''), 'click'), case when v_ok then 'exact' else 'fallback' end
      from jsonb_array_elements(v_alloc) a;
  perform set_config('iqror.kassa_rpc', v_flag, true);
end $$;
revoke all on function app.fin_alloc_write(text, numeric, text, jsonb, text) from public, anon, authenticated;
