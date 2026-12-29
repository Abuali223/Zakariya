-- =====================================================================
-- KANONIK TO'LIQ BAZA ZANJIRI — YAGONA MANBA (toza o'rnatish HAM har bir deploy).
-- Barcha migratsiyalar TO'G'RI TARTIBDA (bog'liqlik: funksiya avval ta'riflanib, keyin ishlatiladi).
--
--   * deploy.sh SHU ro'yxatni (\ir qatorlarini) o'qib, butun zanjirni BITTA tranzaksiyada qo'llaydi —
--     prod holati = toza o'rnatish holati (drift yo'q). YANGI migratsiya qo'shish: faqat shu yerga \ir
--     (oxirgi uch qator — rls-timing.sql, rls-plpgsql.sql va rls-initplan.sql — dan OLDIN; ular doim oxirgi bo'lishi shart, chain.sh tekshiradi).
--   * Har bir fayl IDEMPOTENT va ma'lumot uchun XAVFSIZ bo'lishi SHART: qayta ishga tushirilganda xato
--     bermaydi va mavjud ma'lumotni o'zgartirmaydi (policy: drop if exists + create; ustun: add column
--     if not exists; funksiya: create or replace; bir martalik ma'lumot ko'chirish — guard bilan).
--   * Tekshiruv: migration/verify-db.sh (vaqtinchalik bazada shu zanjirni quradi va jonli bazaga
--     solishtiradi; deploy oxirida avtomatik).
--   * Har fayl boshida QO'RIQCHI bor (\if :{?iqror_chain}): faylni ALOHIDA ishga tushirish (`psql < X.sql`,
--     eski deploy.sh tsikli) xato bilan RAD etiladi va hech narsa o'zgarmaydi — chunki zanjirdagi keyingi fayllar
--     uni qayta belgilaydi (alohida ishlatilsa RLS/moliya funksiyalari ESKI holatga qaytardi). Zanjir belgisi
--     `\set iqror_chain 1` — chain.sh va shu fayl o'rnatadi. YANGI fayl qo'shganda boshiga xuddi shu qo'riqchini qo'ying.
--
-- Qo'lda ishlatish (odatda SHART EMAS — deploy.sh o'zi qiladi):
--   bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q
--   (DIQQAT: `docker exec -i ... psql < run-all.sql` ISHLAMAYDI — \ir konteyner ichida fayl qidiradi.
--    Konteynersiz, shu papkadan to'g'ridan-to'g'ri psql bilan: psql -f run-all.sql — ishlaydi.)
-- =====================================================================
-- Zanjir belgisi (har fayl boshidagi qo'riqchi uchun): psql -f run-all.sql ham ishlaydi.
\set iqror_chain 1
-- chain.sh bilan BIR XIL: butun zanjir BITTA tranzaksiyada (xato bo'lsa hech narsa o'zgarmaydi) va migratsiya paytidagi
--   ma'lumot tuzatishlari o'zgarishlar tarixiga (change_log) yozilmaydi — belgi faqat shu tranzaksiyada (set local), zanjir
--   o'rtada to'xtasa ham sessiyada qolib ketmaydi (keyingi qo'lda tuzatishlar tarixga yoziladi).
\set ON_ERROR_STOP on
begin;
set local iqror.migrating = '1';
-- BIRINCHI: hamma jadvalni bir martada qulflash (doim birinchi qator — chain.sh tekshiradi)
\ir chain-lock.sql
\ir schema.sql
\ir supabase-grants.sql
\ir rls.sql
\ir storage-rls.sql
\ir security-2a.sql
\ir security-2b.sql
\ir security-2c.sql
\ir security-2d.sql
\ir payments-balance.sql
\ir expenses-setup.sql
\ir marketing-setup.sql
\ir discounts.sql
\ir roles.sql
\ir fix-teachers-cameraid.sql
\ir audit-fixes.sql
\ir staff-access.sql
\ir teacher-salary.sql
\ir staff-advances.sql
\ir credit-ledger.sql
\ir manual-payments.sql
\ir roles-rbac.sql
\ir feedback.sql
\ir teacher-ratings.sql
\ir sick-panel.sql
\ir exams.sql
\ir olympiads.sql
\ir sms-log.sql
\ir audit-2.sql
\ir cashier-role.sql
\ir refunds.sql
\ir salary-payments.sql
\ir staff.sql
\ir audit-3.sql
\ir audit-4.sql
\ir audit-5.sql
\ir audit-6.sql
\ir bus.sql
\ir audit-7.sql
\ir reattribute-avans.sql
\ir audit-8.sql
\ir pay-notes.sql
\ir reverse-payment.sql
\ir audit-9.sql
\ir refund-rpc.sql
\ir adjust-credit.sql
\ir add-credit.sql
\ir reception-access.sql
\ir split-payment.sql
\ir staff-attendance.sql
\ir staff-leaves.sql
\ir student-status.sql
\ir staff-status.sql
\ir staff-workhours.sql
\ir staff-break-marks.sql
\ir staff-substitutions.sql
\ir salary-carryover.sql
\ir reception-guard.sql
\ir applications-guard.sql
\ir auth-phone.sql
\ir otp-codes.sql
\ir auth-login-attempts.sql
\ir parent-student-links.sql
\ir auth-hardening.sql
\ir staff-user-link.sql
\ir student-arrivals.sql
\ir school-holidays.sql
\ir attendance-sync.sql
\ir student-ids.sql
\ir invoice-guards.sql
\ir parent-link-canon.sql
\ir id-guards.sql
\ir camera-days.sql
\ir change-log.sql
\ir secdef-searchpath.sql
\ir bus-access.sql
\ir public-close.sql
\ir user-block.sql
\ir leave-paid.sql
\ir admission-crm.sql
\ir staff-d6.sql
\ir nurse-sick.sql
\ir bonus-100.sql
\ir discount-approval.sql
\ir payroll-approval.sql
\ir notify-settings.sql
\ir reports-roles.sql
\ir telegram.sql
\ir fin-prereq.sql
-- Moliya / «Kassa» moduli (moliya rejasi F1–F6; fin-core.sql … fin-version.sql va zanjir oxiridagi fin-guard.sql) — 2026-12-14 dan
--   JONLI ZANJIRDA (docs/moliya/ishga-tushirish.md §3.2): avval bu 43 qator «--dev \ir» bo'lib, faqat lokal sinovda qo'llanardi.
--   Modul «yashirin» o'rnatiladi (§3.3): kassa ishga tushirish sanasi (fin_org.kassaGoLive) bo'sh — Direktor belgilamaguncha kassa
--   yopiq. Tartib o'zgarmagan. Superuser bo'lmagan rol bilan sinov: bash migration/test-chain-nosuper.sh.
--   «--dev \ir fayl.sql» belgisi (chain.sh --dev) hali ham ishlaydi — kelgusida ishlab chiqilayotgan migratsiyalar uchun.
\ir fin-core.sql
\ir fin-seed.sql
\ir kassa.sql
\ir kassa-docs.sql
\ir kassa-day.sql
\ir kassa-pay.sql
\ir kassa-links.sql
\ir fin-period.sql
\ir fin-rights.sql
\ir fin-exp.sql
\ir fin-cp.sql
\ir kassa-fix.sql
-- F2.3: noyabr–yanvar eski xarajatlariga statiya — buxgalter tasnifi va imzosi (RP-09 shu yordamchilarni ishlatadi — fin-matrix.sql dan oldin)
\ir fin-class.sql
\ir fin-matrix.sql
\ir fin-bank.sql
-- F3.4: yo'ldagi pul (5710) kanal bo'yicha, komissiya, ochiq qoldiqlar va oylik yopish
\ir fin-transit.sql
-- F3.5: korporativ karta (5530 / 4230) — karta qatori xarajat emas, sarf chek bilan yopiladi
\ir fin-card.sql
\ir fin-recon.sql
-- F3.7 (ixtiyoriy): barcha kanallar uchun to'lov taqsimoti (apply_payment / apply_to_invoice yordamchilari)
\ir fin-alloc.sql
-- F4.1: bosh kitob asosi — yozuvlar, qatorlar, davrlar; balans va davr himoyasi
\ir fin-gl.sql
-- F4.2: kassa hujjatlaridan bosh kitobga provodka; 1-yanvardan orqaga o'tkazish
\ir fin-gl-docs.sql
-- F4.3: sverka-provodkachi (fakturalar, kanal to'lovlari, avans, bank, xarajat hujjatlari) + tungi sverka
\ir fin-gl-sync.sql
-- F4.4: bosh kitobning boshlang'ich qoldig'i (31.12.2026 holatiga) — surat, solishtiruv, Direktor tasdig'i
\ir fin-gl-opening.sql
-- F4.5: oy yopish yordamchisi MC-1…MC-13 (to'liqlik, yopish yozuvlari, 9xxx = 0) va oy qulfi
\ir fin-gl-close.sql
-- F4.6: bosh kitob hisobotlari — jurnal, OSV, kartochka, hisob tahlili (RP-13…16; ismlar faqat Direktorga — FD-28)
\ir fin-gl-report.sql
-- F4.7: maosh — PR-24 hisoblash (tasdiqlangan vedomost, xodim bo'yicha, oy oxiri) va soliqlar PR-25…27 (sozlama bilan; standart — o'chiq)
\ir fin-gl-payroll.sql
\ir fin-gl-manual.sql
-- F4.9: oylik bosh kitob to'plami (RP-16, E5–E8) va 1C shabloni (FD-03)
\ir fin-gl-export.sql
-- F4.10: hisob solishtiruvlari — 5010 = KO-4, 4010 − 6310, 5710, 4230 (MC-1 «recon» bandi)
\ir fin-gl-recon.sql
-- F4.11: maqsadli foydalanish reyestri — 8840 (MC-12, FD-40)
\ir fin-gl-target.sql
-- F5.1: moliyaviy hisobot qoralamasi — 1-shakl (balans) va 2-shakl (moliyaviy natijalar), RP-17
\ir fin-gl-forms.sql
-- F5.2: BHMS 9 pul oqimi (4-shakl) statiyalar bo'yicha — 230 + 220 + 221 = 240
\ir fin-gl-cf.sql
-- F5.3: hisoblash asosidagi matritsa — statiya × oy, = 2-shakl 270 (RP-19)
\ir fin-gl-accrual.sql
-- F5.4: ota-ona ma'lumotnomasi (QR) va ish beruvchi dalolatnomalari — raqam o'zgarmaydi, jurnal (RP-20, FD-34)
\ir fin-cert.sql
-- F5.5: nazorat hisobotlari (RP-21) — butunlik, qoldiqlar, ko'rib chiqish; MC-1 «control» bandi (MC-13 dan oldin)
\ir fin-gl-control.sql
-- F5.6: muvofiqlik taqvimi va eslatmalar (CL-* majburiyatlari, davr belgilari; Direktor, MM, buxgalter)
\ir fin-compliance.sql
-- F6.1 (1-qism): fiskal qamrov — naqd KO-1, terminal Z-hisoboti, Click / Uzum / Payme usuli va chek raqamlari (Direktor, MM, buxgalter)
\ir fin-fiscal.sql
-- F6.2: KO-4 (kassa kitobi varag'i) imzolari — qog'oz va ERI (E-IMZO PKCS#7), usul va sinov davri (kassir, buxgalter, Direktor)
\ir fin-ko4sign.sql
-- F6.3: maosh soliqlari moduli — xodim bo'yicha JShDS / INPS / ijtimoiy soliq, bosh kitob va topshirilgan hisobot bilan solishtiruv, 15-sana muddati, INPS reyestri
\ir fin-paytax.sql
-- F6.4: ish beruvchi to'lovlari — oy bo'yicha tashkilotlar, dalolatnoma, ESF maydonlari va jurnali (so'rov, berildi, bekor)
\ir fin-esf.sql
-- F6.5: B rejimga o'tish ro'yxati — 3 toza yopilish, KO-4 imzolari, buxgalterning yozma roziligi; rejimni Direktor o'tkazadi
\ir fin-regime.sql
-- Reliz 61: kassirning oylik hisoboti (RP-23) — kassa_month_report: oy kunlari, jamlar, statiya / operatsiya, ogohlantirishlar (Telegram — auth/tg-daily.cjs)
\ir kassa-month.sql
\ir fin-version.sql
\ir payer-code-mask.sql
\ir audit-10-davomat.sql
\ir audit-10-tolov.sql
\ir audit-11-platforma.sql
\ir audit-11-elon.sql
\ir audit-11-talim.sql
\ir audit-11-maosh.sql
\ir audit-11-moliya.sql
\ir sales-role.sql
\ir student-archive.sql
\ir sheets-sync.sql
\ir inv-parts.sql
\ir homework-marks.sql
-- R10-8 (audit 2026-12-17): Direktor bosh sahifasi moliya jamlari serverda (public.dash_fin_totals) — butun faktura / to'lov tarixi yuklanmaydi
\ir dash-totals.sql
-- 2026-12-24: eski sanali tushum (2026-07-01 … 2026-12-29) — kassa hujjatisiz, faqat Direktor
\ir old-pay.sql
-- F2.9 (moliya rejasi «Huquqlar II»): pul jadvallariga to'g'ridan-to'g'ri yozuv detektori / qulfi va pul funksiyalari bayrog'i —
--   zanjirning OXIRIDA (rls-* fayllaridan oldin): detektor triggerlari barcha pul jadvallari yaratilgandan keyin qo'yiladi.
\ir fin-guard.sql
-- 2026-12-18: baholar jurnali — ixtiyoriy modul bayrog'i (config/academic."gradesEnabled", standart o'chiq)
\ir grades-module.sql
\ir hr-recruit.sql
-- 2026-12-29: saytdagi ochiq formalar (qabul arizasi, o'qituvchilar tanlovi) — tekshiruvli RPC, uzunlik va son chegarasi
\ir public-forms.sql
-- 2026-12-21: Telegram bot kaliti admin paneldan (Sozlamalar → Telegram bot) — faqat server (service_role) o'qiydi
\ir tg-bot-config.sql
-- 2026-12-29: AI yordamchi kaliti — Direktor yozadi, faqat server o'qiydi
\ir ai-key.sql
-- 2026-12-22: xavfsizlik tekshiruvi — qaytarish PIN'i serverda (xesh), murojaat muallifi serverda to'ldiriladi
\ir refund-pin.sql
\ir feedback-author.sql
-- 2026-12-23: Face ID qurilmasiga xodimni admin paneldan qo'shish / o'chirish navbati — faqat server (service_role)
\ir hik-enroll.sql
-- 2026-12-24 (egasi): oylik vedomosti tartibi HR → kassir → Moliya menejeri → Direktor → tarqatish (qadamlar jurnali, HR yuborishi, eski
--   tartibda yuborilgan vedomostlar) va chiqarilgan hujjatlar: 3 kun asl, keyin «nusxa» (hujjatlar reyestri)
\ir payroll-flow.sql
\ir doc-prints.sql
-- 2026-12-24 (egasi): chat — o'qituvchi va o'quvchi, har sinf × fan alohida; fayllar; har 30-iyunda tozalanadi (auth/chat-cleanup.cjs)
\ir chat.sql
-- 2026-12-29: noto'g'ri qiymat, takror ID / faktura va to'langan fakturani o'chirish bazaning o'zida to'xtaydi (eski qatorlar tegilmaydi)
\ir baza-cheklov.sql
-- 2026-12-29: bitta amalda (yarim yozilmaydigan) saqlashlar: davomat kuni, sinf rahbari, narx jadvali
\ir bir-amalda.sql
-- 2026-12-29 (egasi): avans faqat aka-ukaga (Moliya menejeri); telefoni kartaga mos kelmagan ota-ona hisobini sinf rahbari tasdiqlaydi
\ir oila-qoidalar.sql
\ir student-docs.sql
-- YANGI migratsiyalar SHU QATORDAN YUQORIGA qo'shiladi: rls-timing.sql, rls-plpgsql.sql va rls-initplan.sql doim OXIRGI uch fayl (chain.sh tekshiradi).
\ir rls-timing.sql
\ir rls-plpgsql.sql
\ir rls-initplan.sql
commit;
-- >>> COMMITDAN KEYIN (chain.sh ham shu bo'limni oladi): faqat O'QIYDIGAN, sekin tekshiruvlar — jadvallar qulfsiz, sayt kutmaydi.
do $iqror_after$ begin perform app.payroll_deploy_notice(); exception when others then raise notice 'OGOHLANTIRISH: maosh qoldig''i tekshiruvi bajarilmadi (%)', sqlerrm; end $iqror_after$;
-- <<< COMMITDAN KEYIN
\echo '✅ To''liq baza qurildi (barcha migratsiyalar qo''llandi).'
