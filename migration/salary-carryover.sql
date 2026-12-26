\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: salary-carryover.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- MAOSH QOLDIG'I (carry-over) + o'rinbosarlik — salary_payments ustunlari.
--   Alohida fayl: RLS policy tartibini (audit-3 cashier) BUZMAYDI — faqat
--   idempotent ALTER (add column if not exists). run-all + deploy.sh'da
--   audit-3.sql'DAN KEYIN ishlaydi.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
--
-- Maqsad: xodimga HAQIQATDA berilgan summa (paid) hisoblangan oylikdan (net)
--   kam bo'lsa — qoldiq KELASI OYLARGA to'planib boradi.
--   subBonus — o'rinbosarlik (kelmagan o'qituvchi o'rniga dars o'tib berilgani).
--   QOLDIQ formulasi (kod, admin.html): balans = Σ(net + subBonus − coalesce(paid, net+subBonus)).
--   Eski yozuvlarda paid=NULL -> to'liq to'langan deb qaraladi (qoldiq 0, orqaga moslik).
-- =====================================================================

alter table public.salary_payments add column if not exists deduction  numeric;   -- davomat ushlanmasi (chek/ma'lumot)
alter table public.salary_payments add column if not exists "subBonus" numeric;    -- o'rinbosarlik (dars o'tib berib qo'shilgan)
alter table public.salary_payments add column if not exists paid       numeric;    -- HAQIQATDA naqd berilgan summa
alter table public.salary_payments add column if not exists "carryIn"  numeric;    -- payout vaqtida oldingi qoldiq (ma'lumot)
alter table public.salary_payments add column if not exists "carryOut" numeric;    -- payoutdan keyingi qoldiq (ma'lumot)

-- MAOSHNING KARTA QISMI (egasi, 2026-12-26): «ma'lum miqdori plastik karta orqali, qolgani naqd» — har xodimga OYIGA kartaga
--   o'tkaziladigan summa (qo'lga; bo'sh — karta qismi belgilanmagan). Bu — bitta maoshning QANDAY berilishi, xolos: hisoblangan maosh,
--   vedomost, soliq va bosh kitob butun summadan hisoblanadi (o'zgarmaydi). Bo'linish — payroll-approval.sql (payroll_lines."cardDue").
alter table public.teachers add column if not exists "cardPay" numeric;
alter table public.staff    add column if not exists "cardPay" numeric;
do $$ declare t text; begin
  foreach t in array array['teachers', 'staff'] loop
    if not exists (select 1 from pg_constraint where conname = t || '_card_pay_chk') then
      execute format('alter table public.%I add constraint %I check ("cardPay" is null or "cardPay" >= 0)', t, t || '_card_pay_chk');
    end if;
  end loop;
end $$;

notify pgrst, 'reload schema';
