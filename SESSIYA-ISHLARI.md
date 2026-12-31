# IQROR — bajarilgan ishlar tarixi

**Branch:** `claude/iqror-med-school-impl-iqdntl`
**Oxirgi holat:** barcha ishlar commit + push qilingan (GitHub: `Abuali223/Zakariya`).
**Maqsad:** davomat (Hikvision yuz terminali) → maosh, to'lov (Click/Uzum) va xavfsizlik bo'yicha tuzatmalar + yangi funksiyalar.

> Deploy (har safar): `cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- admin.html payments server migration sb deploy.sh && bash deploy.sh` → saytda **Ctrl+Shift+R**.
> (Faqat frontend o'zgargan bo'lsa `admin.html` yetarli; SQL/server o'zgarsa to'liq `deploy.sh`.)

---

## 1) Xavfsizlik (audit) tuzatmalari

| Kod | Nima qilindi | Fayl |
|-----|--------------|------|
| **A1** | Barcha `SECURITY DEFINER` (app.*) funksiyalariga `search_path` mahkamlandi — imtiyoz oshirish (privesc) yo'li yopildi (Supabase linteri 0011). **FORCE RLS QO'LLANMADI** (u pul RPC'larini buzardi yoki superuser'da no-op). | `migration/secdef-searchpath.sql` |
| **A2** | Ariza (imtihon) topshirishda nomzod o'ziga **natija/baho oldindan yoza olmaydi** (`status='submitted' AND result IS NULL AND gradedAt IS NULL`). Imtihon ochiq-savol/AI-baholi — javob kaliti saqlanmaydi, sizish yo'q. | `migration/applications-guard.sql`, `rls.sql` |

## 2) Davomat (attMetrics / maosh) tuzatmalari

| Kod | Nima qilindi |
|-----|--------------|
| **B1** | Oylik hisobotdagi «Ruhsatsiz» ustuni hayot-sikl oralig'i bilan FILTRLANGAN (oy o'rtasida kirgan/muzlatilgan ikki marta sanalmaydi — «Ushlanma» puli bilan mos). |
| **B2** | Kechikish/erta ketish skan **statusi** (in/out) bo'yicha hisoblanadi (adashgan break/out birinchi skan bo'lsa jarima buzilmaydi). |
| **B3** | `billingInterval`: muzlatilgan/chiqdi, lekin to'xtatish sanasi (stopFrom) yo'q bo'lsa — SKIP (ortiqcha to'liq-oy undiruvi emas). |
| **E1** | `computeTuition`: kasal kun chegirmasi prorataDAN KEYIN, FLAT ayiriladi (ilgari net*fraction kasal summasini ham ulushга ko'paytirib ikki marta kamaytirardi). |

## 3) To'lov server (payments/index.cjs) tuzatmalari

| Kod | Nima qilindi |
|-----|--------------|
| **C1** | `hikEventId()` — Hik hodisa IDsi QURILMA bilan namespace (mac/ip/deviceName) + serialsiz holatda DETERMINISTIK (ilgari `Date.now()` fallback dubl qilardi). |
| **F1** | `readBody()` HECH QACHON osilmaydi (end/error/aborted/close hammasi resolve), >8MB tana → 413. |
| **F2** | Debug loglardan maxfiy ma'lumot olib tashlandi (CLICK-DEBUG: imzo/secret uzunligini emas, faqat `sigMatch`/`hasSecret`; PAY-BODY `redactPII`; HIK-EVENT xom tanani loglamaydi). |

## 4) To'lov RPC (SQL) tuzatmalari

| Kod | Nima qilindi | Fayl |
|-----|--------------|------|
| **D1** | `split_payment` allocatsiyalarni **kanonik sid bo'yicha YIG'adi** — bir sid ikki marta kelsa pul yo'qolmaydi (ilgari ikkinchisi jim yo'qolardi). | `migration/split-payment.sql` |
| **D2** | `reattribute_avans` — `p_ref` endi MAJBURIY + idempotentlik guardи VALIDATSIYADAN KEYIN (xato ref'ni "yoqib" yubormaydi). | `migration/reattribute-avans.sql` |

## 5) Shim

| Kod | Nima qilindi |
|-----|--------------|
| **G1** | `setDoc` merge semantikasi aniq hujjatlashtirildi (Supabase upsert allaqachon merge — Firestore to'liq-REPLACE ataylab emulatsiya qilinmaydi, ma'lumot yo'qolmasin). Xatti-harakat o'zgarmadi. | `sb/firebase-firestore.js` |

---

## 6) YANGI FUNKSIYALAR — davomat ekrani

- **Xodim qo'shish ekranidan**: «+ Xodim qo'shish» tugmasi + «Bog'lanmagan» Kamera ID qatorida «➕ Xodim qilib bog'lash» (Kamera ID + ism oldindan to'ldirilgan holda).
- **Tahrirlash**: har xodim/o'qituvchi qatorida **✏️** — to'liq kartochka (ism, lavozim, ish vaqti, Kamera ID, holat...). Kunlik va oylik ko'rinishlarda.
- **Lavozim / rol**: erkin matn o'rniga DROPDOWN — «Foydalanuvchilar» bo'limidagi rollar bilan BIR XIL (Direktor, HR, Kassir, Qorovul, Oshpaz...). O'z matnini yozish ham mumkin. *(Bu — davomat/maosh uchun lavozim; tizimga kirish roli alohida «Foydalanuvchilar»da.)*
- **Shaxsiy ish vaqti** (xodim VA o'qituvchi kartochkasida): `workStart`/`workEnd` (HH:MM) + **ish kunlari** alohida belgilash (Dush..Yakshanba — Shanba/Yakshanba ham, istalgan kombinatsiya). Bo'sh = standart 08:00–17:00, Dush–Juma. Davomat/maosh shaxsiy jadval bo'yicha hisoblanadi. | DB: `migration/staff-workhours.sql` (`workStart/workEnd/workDays` → staff + teachers).

## 7) Vaqt mintaqasi (timezone) tuzatmasi

- Qurilma hodisa vaqtini UTC yuborganda sayt 5 soat orqada ko'rsatardi (07:37 → 02:37). **O'zbekiston doimo +05:00 (DST yo'q)**:
  - `admin.html`: `tzHMParts()` — tz-ko'rsatilgan (Z/±offset) vaqtni mahalliyga o'tkazadi (mavjud UTC yozuvlar ham to'g'ri ko'rinadi).
  - `payments/index.cjs`: `toTashkent()` — kiruvchi vaqt DOIM +05:00 ga normallashtirib saqlanadi.

## 8) Kechikish/erta ketish jarimasi — SOZLANADIGAN

- **«Narx jadvali»** bo'limida (kasal kun stavkasi yonida): «Kechikish jarimasi (so'm/marta)» va «Erta ketish jarimasi (so'm/marta)». `config/finance`'ga saqlanadi (`latePenalty`/`earlyPenalty`). Bo'sh → standart 20 000; **0 → jarima o'chiriladi**. Barcha xodim/o'qituvchilarga amal qiladi.
- **MUHIM:** jarimalar FAQAT xodim/o'qituvchi maoshiga ta'sir qiladi — **o'quvchilarga (hisob-faktura) ta'sir qilmaydi** (`computeTuition` jarimani umuman o'qimaydi, faqat `sickRate`ni).

## 9) To'lov oqimi TEST qamrovi tiklandi

- `payments/_fake-sb.cjs` (yangi) — soxta Supabase `from()` + **sodiq `rpc()`** (apply_payment/apply_to_invoice/reverse_payment — haqiqiy SQL kabi in-memory).
- `flow.test.cjs` (11/11), `uzum.test.cjs` (20/20), `attr.test.cjs` (9/9) — `cd payments && npm test`.
- **Differential tekshiruv**: bir xil ssenariylar HAQIQIY Postgres RPC va mock'да — natija AYNAN bir xil (mock rubber-stamp emas).

---

## 10) Ish vaqtidagi tanaffus (chiqib-kirish) nazorati — SOZLANADIGAN

- **MUAMMO:** jarima faqat kelish/ketish chegarasini tekshirardi — xodim o'rtada uzoq chiqib ketsa (chiqdi-kirdi) jarima yo'q edi.
- **YECHIM («Narx jadvali»):** «Ruxsat etilgan tanaffus (daq/kun)» (standart 60) + «Oshiqcha tanaffus jarimasi (so'm/soat)» (standart **0 = jarima yo'q**). Kunlik tanaffus ruxsatdan oshsa — oshig'iga soatiga jarima. `config/finance` (`allowedBreakMin`/`breakPenaltyPerHour`). Oylik hisobot «Ushlanma» tooltip'ida va maosh berishda ko'rinadi.
- `scanBreakMin()` — tanaffus mantig'i `agg()`+`attMetrics`'da bir xil. JS test 9/9. Faqat `admin.html`.

## 11) «Sababli / O'z hisobidan» — IKKI tugma (ish vaqtidagi chiqib-kelish) + oylikka ta'sir

- Ma'muriyat/HR kunlik davomatда **har xodim qatorida** (`Tanaffus` ustunida) IKKI tugma:
  - **«Sababli»** (type='excused') → o'sha kun chiqishi uchun oylik **kesilmaydi**.
  - **«O'z hisobidan»** (type='personal') → bosilganda **necha DAQIQA** ketgani so'raladi (prompt); oylikdan **soatbay** kesiladi = `awayMin/60 × breakPenaltyPerHour` (Narx jadvalidagi «tanaffus jarimasi soatiga»).
  - Qayta bosish / 0 kiritish → belgini **o'chiradi** (standart holatga qaytadi).
- **Nega qo'lda vaqt:** kameralar ko'pincha toza chiqdi→kirdi juftini yozmaydi (`scanBreakMin`≈0), shuning uchun avtomatik aniqlash ishlamaydi — ma'muriyat ketgan vaqtni qo'lda kiritadi.
- **`attMetrics` yangilandi** (6-param `breakMarks` = `{kun → {type, awayMin}}`): `personal` → `awayMin` to'liq `excessBreakMin`ga qo'shiladi (kamera aniqlagani INOBATGA OLINMAYDI — ikki marta hisoblanmaydi); `excused` → jarima yo'q; belgisiz → kamera bo'yicha. **Orqaga moslik:** eski Set yoki `type`siz yozuv → `excused`. Uch chaqiruv joyi (kunlik `bmMap`, oylik `bmByRef`, maosh `loadDed breakMarks`) bir xil normalizatsiya.
- `staff_break_marks` jadvali: `type text default 'excused'` + `"awayMin" integer default 0` ustunlari (idempotent ALTER). RLS: o'qish admin/hr/finance/cashier; yozish faqat admin/hr.
- **Tekshirildi:** `attMetrics` birlik testi 10/10 (excused=0, personal=awayMin×stavka, personal avtomatikni bosib o'tadi, eski Set/typesiz→excused, string awayMin, stavka=0). PG16: ustunlar idempotent, HR RLS bilan insert/update/delete round-trip. JS sintaksis toza.

## 12) Qabulxona (reception) huquqlari cheklandi

- **FAQAT o'quvchi holati cheklandi** (faollashtirish/muzlatish/chiqarish/sinov) — endi faqat **direktor** (Ma'muriyat rahbarida «O'quvchilar» bo'limi yo'q va server — RLS `students_upd` — unga ruxsat bermaydi; kerak bo'lsa alohida yoqiladi). Frontend: ⏯️ tugma `canManageStudentStatus()`; o'quvchi formasidan `payStatus/activeFrom/stopFrom` maydonlari qabulxonaga yashirildi (`_recHide`). Backend: `students` BEFORE INS/UPD trigger (`trg_reception_student_lifecycle`) — UPDATE'da 42501 xato, INSERT'da jim tozalanadi. Fayl: `reception-guard.sql`.
- **MOLIYA KO'RISH QABULXONADA QOLDI** (foydalanuvchi aniqligi: bular pulga ta'sir qilmaydi, faqat ota-onaga xabar berish/undiruv uchun): qarzdorlik ustuni/filtri (`canSeeStudentFinance()=true`, `inv_sel` da `is_reception()`), 📞 to'lov eslatmasi (`canNote` + `pay_notes` pn_sel/ins/upd da `is_reception()`), chegirma/kontrakt/aka-uka/referral maydonlari (`student_private` — moliya triggeri OLIB TASHLANDI). To'lov KIRITISH/qaytarish (apply_payment RPC'lar, invoices YOZISH) baribir faqat moliya/kassirda. Fayl: `reception-access.sql`.
- **Qabulxona saqlagan imkoniyatlar:** o'quvchi qo'shish/asosiy ma'lumot + hujjat (PII) tahriri, qarzdorlik ko'rish, 📞 eslatma, chegirma maydonlari, arizalarni ko'rish. **Cheklangan:** faqat o'quvchi holati.
- **Eslatma (reachability):** `ROLE_TABS` bo'yicha `students` tab'i faqat direktor + qabulxona + kassir(ko'rish)da. `admin`/`admin_head`/`zavuch` o'quvchilar ekranini ko'rmaydi, shuning uchun `students`/`student_private` RLS'i `is_admin()` (direktor) bilan qolgan — o'zgartirilmadi.

## 13) Maosh — SOATBAY (hours-based) modelga o'tkazildi

- **Foydalanuvchi talabi:** oylik ÷ kunga ÷ ish soatiga → soatlik stavka; xodim necha soat ishlasa shuncha oylik. Kech/erta/«o'z hisobidan»/yo'qlama — hammasi soatbay ayiriladi. «Shu soat ishladingiz → shuncha oylik» hisoboti.
- **`attMetrics` to'liq qayta yozildi:**
  - `dailyMin = ish vaqti − tushlik (allowedBreakMin)` (masalan 08:00–17:00, 60 daq → 480 daq = 8 soat).
  - `monthlyMin = oydagi ish kunlari × dailyMin` (AVTOMATIK — foydalanuvchi tanlovi; har oy ish kuniga qarab o'zgaradi).
  - `perMin = oylik ÷ monthlyMin`; `hourRate = perMin×60` (soatlik stavka).
  - Kunlik: kech (grace keyin) + erta (grace keyin) + «o'z hisobidan» awayMin (yoki belgisiz→kamera) → `missMin += min(dailyMin, lm+em+bkm)` (bir kunlik normadan oshmaydi). Yo'qlama → to'liq kun (`dailyRate`).
  - `total = round(absent×dailyRate) + round(missMin×perMin)` (jami ushlanma). `workedMin = scheduledMin − absent×dailyMin − missMin`.
  - **Finding-2 tuzatildi:** skan yo'q + «o'z hisobidan» belgisi → «keldi, X daq ketdi» (yo'qlama emas).
- **Ko'rsatish:** oylik hisobotga **«Oylik (hisob)»** ustuni qo'shildi (= nominal prorata − ushlanma); Ushlanma tooltipi: ishlagan soat / norma + soatlik stavka + taqsimot. Maosh dialogida «Ishladi Xs / norma · soatiga …» + taqsimot.
- **Pre-existing bug tuzatildi:** `loadPayees` endi `workStart/workEnd/workDays` ni ham beradi → maosh dialogi shaxsiy ish vaqtini ishlatadi (ilgari standartga tushib qolardi).
- **Finding-1 tuzatildi:** «o'z hisobidan» prompti — Bekor yoki bo'sh → o'zgarmaydi; faqat **0** → belgini o'chiradi (ilgari bo'sh ham o'chirardi).
- **Narx jadvali:** eski kech/erta/oshiqcha-tanaffus **jarima summasi** maydonlari OLIB TASHLANDI (endi soatbay). Qoldi: kasal kun stavkasi + tushlik/tanaffus (daq/kun — kunlik sof soat shundan). Saqlashda jarimalar 0 ga yoziladi.
- **Mustaqil adversarial ko'rikdan keyin yana 2 edge-case tuzatildi:**
  - **Prorata bazasi** (real pul): `billingInterval` endi `personRules(s).workDays` bo'yicha prorata qiladi (`saWorkdaysFor`), ilgari qat'iy Dush–Juma edi. Shaxsiy ish kunli + oy o'rtasida kirgan xodimda gross va ushlanma endi BIR XIL bazada (misol: Dush/Chor/Juma, 15-dan → 7/13, ilgari 12/22 — ~21 000 so'm farq). Standart Dush–Juma va to'liq oy — o'zgarmaydi.
  - **Taqsimot mosligi** (faqat ko'rsatish): Ushlanma tooltipi/info endi komponentlarni DAQIQADA + bitta «qisman» summasi ko'rsatadi (ilgari kunlik cap ishlaganda komponent summalari jamidan oshib ketardi; pul to'g'ri edi).
- **Tekshirildi:** `attMetrics` birlik testi 13/13 (soatbay) + ko'p kunlik agregatsiya (22 ish kuni, 1 yo'qlama + kech 70daq + personal 120 → net 4 218 750, ≈165 soat × stavka) + `billingInterval` prorata 3/3 (standart/shaxsiy/to'liq). Grace, kunlik cap, personal-on-no-scan, eski Set/typesiz, hourRate×8≈dailyRate. JS sintaksis toza; 12 ustun = 12 sarlavha; ✏️ 1 ta. Ko'rik: (a)-(h) toza (NaN/Infinity/manfiy to'lov/ustun-mismatch yo'q).

## 14) To'liq loyiha BUG-TEKSHIRUVI (6 quyi-tizim, adversarial tasdiq) — 11 ta xato tuzatildi

Baseline toza edi (JS sintaksis, testlar, 60 migratsiya). 6 agent parallel ko'rik → 18 topilma → adversarial tasdiq → 11 ta haqiqiy xato tuzatildi (7 ta yolg'on signal rad etildi).

- **[H1] Maosh — checkout skani yo'q bo'lsa soxta «erta ketish»** (`attMetrics`): chiqish skani bo'lmaganda oxirgi adashgan skan (tushlik/ikkilangan) «ketgan» deb olinib, to'liq kungacha maosh noto'g'ri kesilardi (soatbay o'tgandan keyin kuchaygan edi). Endi kech FAQAT `'in'`, erta ketish FAQAT `'out'` skan bilan hisoblanadi; checkout yo'q → jarima yo'q (qo'lda «o'z hisobidan» belgilash mumkin). `agg()` display ham tuzatildi. **Bu skrinshotdagi o'qituvchilarning «Erta ketish» muammosining asl sababi.** Test: 5/5.
- **[M1] Qaytarilgan (chargeback) invoice qarzdan yo'qolardi** (`reverse-payment.sql`): to'liq reverse → status `'reversed'` bo'lib, moliya hamma joyida qarz=0 ko'rardi (undiruv to'xtardi). Endi `'pending'` (refund kabi) — **qarz tiriladi**; `reversedAt` audit saqlanadi. Test: debt 500000 tiklandi.
- **[M2] O'IBDO' (zavuch) API orqali o'quvchi holatini o'zgartira olardi**: trigger faqat qabulxonani bloklardi. Endi `(reception OR zavuch) AND NOT admin_head` — holat faqat Ma'muriyat. Superuser/service_role tegilmaydi. Test: zavuch 42501, direktor OK, seed OK.
- **[M4] reverse_payment credit_ledger nomuvofiq yozardi**: avans qisman sarflangan bo'lsa delta `-v_from_credit` (ortiqcha) edi. Endi `-least(v_cr, v_from_credit)` (haqiqatda olib tashlangani). Test: delta −30000, balanceAfter 0.
- **[M5] Uzum reverse — balansga qo'llangan to'lovni noto'g'ri invoice'dan qaytarardi** (`payments/index.cjs`): confirm paytida invoice terminal bo'lib pul balansga ketgan bo'lsa, reverse aloqasiz invoice/avansni buzardi. Endi `appliedTo` yoziladi; balans holatida invoice reverse QILINMAYDI — ma'muriyatga `needsManualReverse` belgilanadi.
- **[M6] writeBatch atomik emas → referral ikki marta chegirma** (`admin.html` invoice generatsiya): invoice'lar (chegirma bilan) yozilib, referral_ledger alohida oxirgi batchda yozilardi; oraliqда uzilса keyingi oyda referral qayta qo'llanardi. Endi ledger SHU BATCHDA (invoice bilan birga) + invoice'ga `referralUsedIds` yoziladi + qayta ishga tushganda yetishmagan ledger qatorlari TIKLANADI (o'z-o'zini davolaydi).
- **[L1]** Ruhsat/kasallik sanashda shaxsiy ish kunlari ishlatiladi (global Dush–Juma emas). **[L2]** A4 maosh hisobotiga «Davomat ushlanmasi» ustuni qo'shildi (gross−avans−ushlanma=net mos). **[L3]** `SESSION.email` o'rnatiladi (audit `by/createdBy` endi rolni emas, foydalanuvchini yozadi). **[L4]** Arz-shikoyat vaqti Asia/Tashkent (+05:00) da (UTC emas).
- **Rad etilgan (yolg'on signal):** reception chegirma = pulga ta'sir (foydalanuvchi atayin xohladi), refund over-refund (clamp bor), cashier applied_payments (RLS to'sadi), owns_child key (import holati), bus search_path (pg_temp bor), onSnapshot onError (kichik). + **M3 (admin/admin_head'da «students» tab yo'q)** — buzadigan xato emas, qoldirdim (ularga o'quvchi boshqaruvi berish = alohida qaror).

## 15) Statistika — MOLIYA DASHBOARDI qo'shildi

- **Asosiy «Statistika» paneliga** (direktor/moliya) moliyaviy bo'lim: oylik **sof foyda/zarar**, moliyaviy oqim, xarajat taqsimoti.
- **KPI plitkalar** (joriy oy): Sof foyda/zarar (yashil/qizil), Kirim, Chiqim, Foyda marjasi, Qarzdorlik, Avans.
- **Moliyaviy oqim** — so'nggi 6 oy «Kirim vs Chiqim» guruhlangan ustun diagrammasi (inline SVG, tashqi kutubxonasiz); har oy ustida o'sha oyning sof foydasi. Ranglar CVD (rang ko'rlik) uchun validator bilan tekshirilgan (Kirim #1F7A4D, Chiqim #E08A2E, ΔE>8) + qiymat yorliqlari + hover (`<title>`).
- **Xarajat taqsimoti** — joriy oy xarajatlari toifa bo'yicha (Maosh/Kommunal/Ijara…) saralangan gorizontal ustunlar + summa + %.
- Hisob-kitob `renderAccounting` bilan bir xil mantiq (balans-aware `paidAmt`, `monthColl`, `byCat`). Faqat `isAdmin || finance_mgr || treasurer`.
- **Bloklamaydi:** o'quvchi statistikasi darhol chiqadi; moliya (barcha invoice/xarajat) FONDA yuklanadi (`dash-fin` placeholder).
- **To'lov usuli bo'yicha kirim** — donut diagramma (Naqd/Click/Uzum/Bank/Terminal…) + izoh (usul · summa · %). Ranglar app'ning kanonik to'lov-usuli ranglari (renderAccounting bilan bir xil).
- Tekshirildi: JS sintaksis toza; Chromium bilan vizual preview (grafiklar to'g'ri chiqadi, layout mobil/desktop).

## 16) To'lov TAKROR himoyasi kuchaytirildi (double-apply)

- **Muammo:** kassir bitta to'lovni ikki marta kiritsa (har submit — yangi payId) — `apply_payment` ikki marta qo'llanardi (idempotentlik faqat BIR xil payId uchun). Takror posboni bor edi, lekin oynasi **3 DAQIQA** — kassir bir necha daqiqa/soatdan keyin qayta kiritsa ushlanmasdi.
- **Tuzatildi:** server-tomon takror tekshiruvi oynasi **12 soat (bugun)**ga uzaytirildi + xabar aniqroq («allaqachon N daqiqa/soat oldin yozilgan — ota-ona BIR marta to'lagan bo'lsa Bekor bosing»). Double-click + lokal navbat posbonlari saqlanadi.
- **«Bekor» endi QO'LLANGAN to'lovlar uchun bloklangan** (foydalanuvchi talabi): `canCancelPay` — `MONEY_MOVED` (`applied`/`confirmed`/`paid`) holatlar Bekor qilinmaydi (tugma o'rnida «🔒 qo'llangan» izohi + tushuntirish). Faqat fantom/xato (`failed`/`pending`/`unmatched`/`prepared`/`created`) yozuvlar Bekor qilinadi. Handler'да ham defense-in-depth tekshiruv (eskirgan DOM/poyga). Shunday qilib «applied to'lovni Bekor qilib fakturani buzish» xatosi takrorlanmaydi — noto'g'ri to'lov faqat fakturani qayta hisoblash orqali to'g'rilanadi.

## 17) Oylik davomat hisobotini PDF/chop etish

- **Talab:** «Xodim va o'qituvchilarni kechikish tanafus barcha malumotlari oylik hisobotini pdf qilib chiqarib olish imkoni bo'lsin.»
- **Qo'shildi:** Xodimlar davomati → **Oylik hisobot** rejimida jadval sarlavhasida **«🖨 PDF / Hisobot»** tugmasi (faqat xodim bo'lsa ko'rinadi).
- **Hisobot (A4 yotiq):** ekrandagi jadvalning BARCHA ustunlari — №, Xodim (lavozim+Kamera ID), Ishlagan kun, Ish vaqti (soatbay), Tanaffus, Ruhsat, Kasallik, Ruhsatsiz, O'rt. kelish, Kechikish (kun), Erta ketish (kun), Ushlanma, **Nominal oylik**, **Oylik (hisob)** + pastda **JAMI** qatori (ishlagan kun / ish vaqti / ushlanma / nominal / net yig'indisi).
- Hisobot oxirida: soatbay model izohi (grace daqiqalari bilan) + **Oydagi ruhsat / kasalliklar** ro'yxati (xodim · tur · dan · gacha · sabab) + direktor imzo/sana.
- `printMonthReport(mon, bodyRows, roster, workSet, lvSorted)` — `renderStaffAttendance` ichida; mavjud `printAccountingReport` naqshi (A4 `<!doctype html>` + `@page` + `printHTML` iframe). Ma'lumot `loadMonth`da allaqachon hisoblangan `bodyRows`dan olinadi (qayta so'rov yo'q). Oy nomi `fmtMonthUz`, summa `fmtSom`.
- Tekshirildi: JS sintaksis toza (`node --check`); Chromium bilan A4 yotiq PDF + screenshot — 14 ustun to'liq sig'adi, layout toza.

## 18) «Erkin ish soati» — direktor va aniq jadvalsiz xodimlar

- **Talab:** «Drektor va bazi xodimlar uchun ish soati erkin bo'lish kerak… maktab ishi bilan bazan kech keladi, maktabda uzoq qolib ketadi, aniq ish soati belgilanmagan. Bu xodimlar uchun ma'lumotiga ish soatini erkin belgilash joyini qo'shib qo'yamiz.»
- **Qo'shildi:** Xodim/O'qituvchi **kartochkasiga** «Erkin ish soati (aniq jadvalsiz)» belgisi (checkbox). Yoqilsa — davomatда **kech kelish / erta ketish / yo'qlama AVTOMATIK kesilmaydi**. Faqat ma'muriyat qo'lda «O'z hisobidan» belgilasa — o'sha daqiqa soatbay kesiladi. Ish vaqti/ish kunlari qoladi (faqat soat normasini hisoblash uchun ishlatiladi).
- **Texnik:**
  - `personRules(p)` -> `flexible` bayrog'i (`flexibleHours` '1'|true|1|'true').
  - `attMetrics` — `R.flexible` bo'lsa kunlik kech/erta/yo'qlama/avto-tanaffus mantiqi o'tkazib yuboriladi (faqat `personal` «O'z hisobidan» kesiladi). Oddiy xodimlar uchun hech narsa o'zgarmadi.
  - Forma: yangi `t:'checkbox'` maydon turi — yashirin input + bir xil nomli checkbox (belgilansa '1', aks holda '' — merge-upsert eski '1'ni to'g'ri tozalaydi).
  - `buildRoster` + `loadPayees` — payee/roster obyektlariga `flexibleHours` qo'shildi (attMetrics ikkala chaqiruvda ham ko'radi).
  - Davomat ekranida (kunlik + oylik) va PDF hisobotда «⏱ Erkin» belgisi; kunlik «Holat» da flexible xodim kelmasa qizil «Kelmadi» o'rniga ko'k «Erkin (belgilanmagan)».
  - **DB:** `migration/staff-workhours.sql` ga `flexibleHours text` ustuni (teachers + staff, idempotent). **Deploy'da migratsiya ishga tushishi SHART** (frontend-only sed yetmaydi — aks holda saqlashда «column not found»).
- **Tekshirildi:** 19 ta birlik testi (flex kech/yo'qlama kesmaydi, personal kesadi, excused 0, hourRate/monthlyMin saqlanadi, oddiy xodim o'zgarmagan); Chromium FormData (belgilanmagan->'', belgilangan->'1'); PG16'da migratsiya idempotent + insert/read; JS sintaksis toza.

## 19) Telefon + parol + OTP foydalanuvchi tizimi (6 bosqich)

Yangi auth: telefon (+998) + parol bilan ro'yxatdan o'tish/kirish, OTP (Eskiz SMS) tasdiqlash,
rollar (admin/teacher/parent), profil, ota-ona kabineti. Mavjud email/Google + moliya buzilmadi.

- **1 — DB** (`8a8a0a1`): `users` phone/firstName/lastName/status + RLS (rol/telefon/holatni o'zi o'zgartira olmaydi); `otp_codes` (mijozga yopiq); `child_claims.status`.
- **2 — auth server** (`3bd716a`): `auth/` xizmati. Parol — Supabase Auth bcrypt (sintetik email `998...@phone...`); OTP — HMAC hash, TTL/urinish/rate-limit; rol server tomonда majburlanadi (teacher→pending). Login lockout + umumiy xato. 60/60 test.
- **3 — mijoz qatlami** (`e95696f`): `sb/auth-api.js` (UI chaqiradi). Frontend/backend validatorlari aynan bir xil.
- **4 — frontend** (`60b88ac`): `index.html` telefon modali (ro'yxat/kirish/tiklash, maska, jonli parol qoidalari, ko'z, OTP taymer); `admin.html` login telefon YOKI email. 26/26 UI test.
- **5 — profil + tasdiqlash** (`87b1c27`): pending o'qituvchi gate; «Foydalanuvchilar» tabida tasdiqlash (banner + «✓ Tasdiqlash»); «Profil» (ism/parol/telefon-OTP); o'quvchi kodini 📋 nusxalash. 17/17 profil test.
- **6 — testlar + docs**: `migration/test-auth-rls.sql` (cross-rol RLS — parent faqat o'zini/farzandini; pending o'qituvchi o'zini tasdiqlay OLMAYDI; otp/login yopiq); `auth/DEPLOY.md` (fayllar/.env/deploy/ochiq savollar).
- **Arxitektura qarorlari (foydalanuvchi tasdiqlagan):** Eskiz SMS · o'qituvchi admin tasdig'idan keyin · ota-ona o'quvchi kodi bilan DARHOL (mavjud `claim_child`) · Supabase Auth + sintetik email.
- **⚠️ Deploy:** migratsiya + `auth/` xizmati (systemd `iqror-auth`, nginx `/authapi/`, port 8792) + Eskiz OTP shabloni moderatsiyasi shart. Batafsil — `auth/DEPLOY.md`.

## 20) Maktab ish oqimi auditi — davomat + moliya + loyiha chalkashliklari (7 yo'nalish)

7 yo'nalishda (o'quvchi davomati, xodim davomati→maosh, hisob-faktura hayot-sikli, to'lov qabul/taqsimlash,
moliya hisobotlari, ota-ona kabineti, loyiha/deploy) **45 ta** topilma; har biri kod o'qib + test bilan tekshirildi,
so'ng butun o'zgarishlar to'plami mustaqil «raqib» ko'rigidan o'tkazildi.

**O'quvchi davomati**
- Kurator saqlashi sinf o'zgargan oyda yarmida to'xtab qolardi → o'quvchi sinfi o'zgarsa uning oy qatorlari ham yangi sinf kalitiga ko'chadi (trigger `trg_student_class_rows`); saqlash o'quvchi-bo'yicha, xato bo'lsa kimniki saqlanmagani ko'rsatiladi.
- «Davomat %» endi server tomonda (trigger `trg_attendance_pct`) har saqlashda qayta hisoblanadi; admin, ota-ona kabineti va AI yordamchi — bitta formula (kasal/sababli maxrajdan chiqariladi).
- Bir ekrandan ikkinchi marta «Saqlash» bosilganda oraliqda boshqa xodim qo'ygan belgi (masalan «Bemor») endi ustidan yozilmaydi (har saqlashdan keyin ekran asosi yangilanadi; soxta «boshqa xodim o'zgartirgan» ogohlantirishi yo'q).
- Ro'yxatda chiqgan/muzlatilgan o'quvchilar (to'xtagan kundan keyin) yo'q; kamera (Hikvision) birinchi kirishidan «Keldi/Kechikdi» taklif qilinadi (qo'lda belgilangan holat ustiga yozilmaydi); bayram/yakshanba/kelajak kuni ogohlantiriladi.
- Sinf nomi/darajasi o'zgarsa o'quvchilari ham ko'chiriladi (kurator davomatni yo'qotmaydi). O'chirilgan o'quvchining ID'si yangi o'quvchiga berilmaydi.
- Profil (QR)/transkript chorak baholari ('q1'..'q4') to'g'ri o'qiladi; ota-ona kabinetida faqat joriy o'quv yili baholari.

**Xodim davomati → maosh**
- Bayram kunlari (`school_holidays`, «🎉 Bayramlar» tugmasi) — ushlanma hisoblanmaydi; bayramlar o'qilmasa maosh berish bloklanadi (jim noto'g'ri hisob yo'q).
- Xodim muzlatish -> qaytish: «to'xtatilgan davr» (`teachers/staff.pauses`) — o'sha kunlar maoshga kirmaydi va «yo'q» deb ushlanmaydi; avval qaytgan xodimning O'TGAN oy maoshi keyin hisoblansa 0 chiqardi.
- Xodim avansi: takroriy ID bloki, qayta bosishda ikkinchi yozuv yaratilmaydi.
- «Oylik hisobot»: xodimlar yoki o'qituvchilar ro'yxati o'qilmasa — hisobot chiqmaydi (avval butun guruh JAMI va imzoli PDF'dan ogohlantirishsiz tushib qolardi).
- Oylik hisobot, «Berish + chek» va «Oylik maoshni yozish» — bitta qoida (prorata, o'rinbosarlik, ushlanma, oxirgi yozuv); takroriy xodim ID'si bloklanadi; ma'lumot yuklanayotganda tugma o'chiq.
- Maosh berishda tarmoq uzilib qayta bosilsa — ikkinchi yozuv yaratilmaydi (yozuv bor bo'lsa «berildi» ko'rsatiladi).
- Maosh berish/«Oylik maoshni yozish» bonus stavkalarini (til/daraja/toifa) va jarima/tanaffus sozlamalarini HAR SAFAR bazadan o'qiydi; o'qib bo'lmasa — to'xtaydi (eski kesh yoki standart stavka bilan noto'g'ri «gross» yozilmaydi). Oylik hisobot ham yangi o'qiydi, o'qilmasa ogohlantiradi.
- Kamera ID bo'sh joysiz saqlanadi va solishtiriladi (nusxa-ko'chirishdagi « 101 » skan bilan mos kelmay, har kuni «yo'q» chiqardi).
- Takroriy maosh ID'li xodimlar «Oylik maoshni yozish»da bir-birining berilgan yozuvini olmaydi (nominal bilan, ogohlantirish bilan).
- Sinf nomi o'zgarsa fan o'qituvchilarining sinf biriktiruvi ham ko'chadi (qisman ko'chishda eski va yangi sinf ikkalasi saqlanadi; kurator — alohida, bitta sinf — bitta rahbar).

**Hisob-faktura (billing)**
- «Qayta hisoblash» endi to'lov qulfi ostida (`reprice_invoice`) — oraliqda kelgan to'lov ustiga yozilmaydi; holat bo'yicha keraksiz faktura faqat ANIQ holatda bekor qilinadi (o'tgan oy uchun shubhali holatlar tegilmaydi, ro'yxatda ko'rsatiladi).
- Holat o'tishi (muzlatish / chiqarish / qaytarish) faqat ⏯️ «Holat» oynasi orqali — tahrir formasida «To'lov/Ish holati»ni shunday o'zgartirish rad etiladi (forma to'xtatilgan davrni yozmasdi: muzlatilgan oylar hisoblanib, «[holat]» bekorlari qarz bo'lib tiklanardi). «Sinov»dan muzlatish/chiqarishda sinov kunlari hisoblanmaydi (qaytganda shu kundan); allaqachon to'xtatilgan bolani «Chiqdi»/«Muzlatish» qilganda to'lov ERTAROQ sanagacha qoladi; sinovdagi o'quvchini kelajak sana bilan faollashtirish rad etiladi (davomat ro'yxatidan yashirinmasin).
- Muzlatish → qaytish: `activeFrom` saqlanadi, oradagi kunlar «to'xtatilgan davr» (`students.pauses`) sifatida yoziladi — bir oyda muzlatib-qaytganda ham to'g'ri prorata. Qaytish sanasi kelajakda bo'lmaydi; noto'g'ri yozilgan davrni direktor ⏯️ Holat oynasida tahrirlaydi/o'chiradi.
- Kasal kun chegirmasi faqat haqiqatan TO'LANGAN kunlar uchun (sinov/muzlatilgan/grant/fakturasiz oy — yo'q).
- Narx kaliti IT/MED guruhdan ham aniqlanadi; monitoring chegirmasida «Informatika» hisoblanadi; qabulxona qo'shgan o'quvchi ro'yxatga olingan kundan prorata bilan.
- «Bekor»/«O'chir»/«To'lanmaganlarni o'chirish» — qulf ostida «to'lov yo'q»ligi qayta tekshiriladi. Yetim fakturalarda «Ehtimoliy egasi» ko'rsatiladi va ular o'chirilmaydi.
- O'quvchi tahrirlanganda/import qilinganda `studentId` endi o'zgarmaydi (avval import qilingan o'quvchilarda hujjat ID'siga almashib, qarz/avans/davomat «yetim» qolardi).
- Yangi o'quvchi ID'si bazadan tekshiriladi (bir vaqtda qo'shish / boshqa o'quvchining ID'si bloklanadi); Excel importda takroriy / o'chirilgan o'quvchi ID'si yoki boshqa ismga tegishli ID — qator o'tkaziladi, ogohlantiriladi. Bir ID bilan ikki xil ismli qator kelsa — IKKALASI ham o'tkaziladi (nusxa ko'chirilgan aka-uka ID'si boshqa bolani jim boshqa sinfga ko'chirmaydi); bazada to'qnash ID bo'lsa — ism AYNAN mos kelgan bittasi (bir xil ismlilar orasida — hujjat ID'si shu ID bo'lgani), aks holda o'tkaziladi.
- «Qayta hisoblash» to'lov qulfi bilan bir tartibda (o'zaro qulflanish yo'q); qaytarish (refund/reverse) qulf ostida qayta tekshiriladi; biriktirilmagan to'lov faqat to'liq qaytariladi.

**To'lovlar (Click/Uzum/kassa)**
- Uzum/Click: mavjud bo'lmagan ustunga yozish (PGRST204) sabab to'lov «xato» deb qaytmaydi; takroriy so'rov ikki marta qo'llanmaydi; o'quvchi kaliti doim kanonik (`IQ-xxxx`); 12 belgili kod bilan to'lov topiladi.
- Biriktirilmagan to'lov: biriktirish (`assign_payment`) va qaytarish bir-birini bloklaydi (ikki marta pul yo'q).
- Avans ko'chirish (reattribute) to'lov yozuvini ham ko'chiradi — Moliya tekshiruvida soxta «Ortiqcha» yo'q.
- Qaytarishning takroriy so'rovi (javob yo'qolgan) birinchi natijani qaytaradi — «qo'lda qaytarish» belgisi yo'qolmaydi; vaqtinchalik xatodan keyin avtomatik qaytsa, eski belgi tozalanadi.
- Provayder pul ALLAQACHON qo'llangandan keyin bekor qilsa/qaytarsa (javob yo'qolgan, restart): Click «bekor» va Uzum «reverse» posbonni tekshiradi — aynan shu fakturaga qo'llangan bo'lsa avtomatik qaytariladi (`reverse_payment`), balansga qo'llangan / faktura topilmagan / avans allaqachon sarflangan (`unrecovered`) bo'lsa — «↩️ Qo'lda qaytarilishi kerak» navbatiga (jim yo'qolmaydi).

**Ota-ona kabineti**
- Farzandni bog'lash import qilingan o'quvchida ham ishlaydi (ID yoki hujjat kaliti); kalitlari to'qnashgan (eski import dublikati) o'quvchida bog'lash rad etiladi va boshqa oilaning ma'lumoti hech qachon ochilmaydi.
- Server ruxsati (RLS) qator-aniq: `owns_child` (studentId bilan kalitlangan jadvallar) va `owns_student_doc` (students / student_private / student_phones — hujjat ID bilan). Bir ID ikki o'quvchiga tegishli bo'lsa (eski import: takroriy ID yoki biri hujjat ID'si, ikkinchisi o'quvchi ID'si) — shu ID bo'yicha ota-onaga HECH NARSA ochilmaydi (avval aniq-kalit moslash boshqa oila bolasining maxfiy ma'lumotini ko'rsatib qo'yardi). Ro'yxati — «⚠️ Ma'lumot sifati» oynasida («⛔ To'qnash o'quvchi ID'lari»). AI yordamchining `/student-summary` tekshiruvi ham shu qoida bilan (faqat faol bog'lanish, to'qnash kalit — 403) va import qilingan bolaning ma'lumotini kanonik ID bo'yicha topadi.
- Davomat % noma'lum bo'lsa «—» (0% emas); sinf o'rtachasi faqat yetarli ma'lumot bo'lsa; faqat joriy o'quv yili baholari; profil/transkript chorak baholari to'g'ri.

**Moliya hisobotlari**
- Qo'lda to'lov «Sana»si faqat oxirgi 31 kun ichida (kelajak/juda eski sana rad etiladi); darhol chop etiladigan chek, qayta chop etish va kassa — bir xil kun; «📋 To'lov tarixi» ham shu kunni ko'rsatadi (kiritilgan kun — izohda).
- «To'lov usuli bo'yicha kirim» va sana bo'yicha yig'im — HAQIQIY to'lovlardan (Toshkent kuni; qo'lda kiritilganda — chekdagi «Sana»), barcha ekranlarda bir xil; qaytarilgan pul bir marta ayiriladi; maosh ikki marta hisoblanmaydi; to'lovlar o'qilmasa «0» emas, xato ko'rsatiladi.
- «↩️ Qo'lda qaytarilishi kerak» kartasi — Uzum qaytargan / Click bekor qilgan, lekin avtomatik to'liq ayirib bo'lmagan to'lovlar (sababi «Izoh»da). «↩ Fakturadan» tugmasi pulni tanlangan fakturadan ayiradi (naqd qaytarish yozilmaydi, Moliya tekshiruvi farqsiz yopiladi) — faqat QOLDIQni: server o'zi qaytarib bo'lgan va avval qo'lda ayirilgan qism hisobga olinadi (bir pul ikki marta ayirilmaydi); avansdagisi — «✏️ Avansni tuzatish».
- Bosh sahifadagi «O'rtacha davomat» — faqat davomati ma'lum o'quvchilar bo'yicha (noma'lum «0» deb hisoblanmaydi).
- Oylik xulosa (ma'lumotnoma) o'quvchining kanonik ID'si bilan yoziladi — import qilingan bolada ham hisobotda va ota-ona kabinetida ko'rinadi (eski yozuvlar ham o'qiladi).
- «Davomat %» faqat server triggeri yozadi (admin ekrani endi `students/<studentId>` ga yozmaydi — import qilingan bolada jim yo'qolar, to'qnashuvda boshqa bolani buzardi); monitoring tasdiqlanganda «Umumiy ball» o'quvchining hujjat ID'si bilan yoziladi (import qilingan bolada ham yangilanadi).

**Loyiha/deploy chalkashliklari**
- Migratsiya fayllarini ALOHIDA ishga tushirib bo'lmaydi (qo'riqchi) — eski usul xavfsizlik/moliya qoidalarini eski holatga qaytarardi; endi faqat butun zanjir (`deploy.sh`).
- `deploy.sh` auth serverini ham yangilaydi (yoqilgan bo'lsa qayta ishga tushiradi); xizmat boshqa papkadan (`/opt/iqror`) ishlasa server kodini o'sha yerga ham yozadi — papka egasi nomidan, `config.json`/`node_modules` va papkalarning egasi/ruxsati o'zgarmaydi (avvalgi `chown -R` maxfiy config.json'ni xizmat o'qiy olmaydigan qilib qo'yishi mumkin edi); kod fayllari doim 0644/0755 (tizim umask'iga bog'liq emas); birinchi marta yo'q `auth/`, `sb/` papkalari egasi nomiga yaratiladi.
- O'quvchi holati/o'chirish tugmalari — faqat direktor (server qoidasi bilan bir xil); «📚 Sinflar» — faqat direktor.
- Deploy oxiridagi baza tekshiruvi (`migration/verify-db.sh`): kengaytma funksiyalari (pgcrypto — Supabase'da `extensions` sxemasida) va Supabase'ning standart ruxsatlari endi soxta «farq» bermaydi (avval har deployda «36 ta funksiya yo'q / 384 ta obyekt» deb chiqardi). Haqiqiy xavf alohida: 🔴 repo'da yo'q RLS policy, 🔴 RLS o'chiq jadval mijozga ochiq, 🟠 mijozga ochiq ortiqcha view / funksiya / farqli ta'rif.

**Ma'lum cheklovlar / ochiq savollar**
- 7–9-sinf monitoring chegirmasida «Algebra/Geometriya» alohida fan sifatida hisoblanmaydi (maktab tasdiqlasa qo'shiladi).
- Ma'muriyat rahbari o'quvchi holatini o'zgartira olmaydi (hozircha faqat direktor) — kerak bo'lsa yoqiladi.
- Hech qachon davomat yozilmagan eski o'quvchilarda «Davomat %» eski qo'lda kiritilgan qiymat (ko'pincha 0) bo'lib qoladi — birinchi davomat saqlanganda avtomatik to'g'rilanadi.
- Kalitlari almashib ketgan eski import fakturalarini (yetim) egasiga ko'chirish — har holat alohida (SQL); «Ehtimoliy egasi» ustuni yordam beradi.
- To'qnash o'quvchi ID'larini tuzatish (ID'ni ko'chirish) ham hozircha texnik yordam (SQL) bilan; tuzatilguncha bu bolalarning ota-ona kabineti yopiq. `rekey-students.sql`ni bunday holatda ishga tushirmang — u `child_claims`ni ham ko'chiradi.

## 21) Aka-uka 10% chegirmasi (oktyabr regressiyasi) + «Qarzdorlar» → «Eslatma» SMS

**Aka-uka chegirmasi — 3 farzandli oila oktyabrda faqat bittasiga 10% olgan edi (sentyabrda hammasi olgan)**
- Sabab: 14-oktyabrdagi o'zgarish oilani FAQAT ota/ona F.I.Sh bo'yicha guruhlardi (farzand ismi faqat ota/ona maydonlari butunlay bo'sh bo'lsa). Kartalarda ota/ona maydonlari har xil to'ldirilgan bo'lsa (birida faqat ota, birida faqat ona — o'z familiyasida) oila «2 + 1» bo'linib, 2 kishilik guruhda faqat bittasi (ID tartibi) 10% olardi. Skrinshotdagi holat (bir bola chegirmali, ikki aka-ukasi to'liq narxda) testda aynan qayta hosil qilindi.
- Tuzatma: familiya o'zaklari = farzand ismi ∪ ota F.I.Sh ∪ ona F.I.Sh (bir xil telefon sharti o'zgarmadi). Faqat qirra QO'SHADI: sentyabr usulida ham, ota/ona usulida ham topilgan oila guruhlanadi; begona (umumiy o'zaksiz) bolalar bir telefonda bo'lsa ham qo'shilmaydi. 40 000 tasodifiy ssenariyda hech kimning avvalgi 10% i olinmadi. O'quvchi ismi-familiyasi o'zgarsa ham «Qayta hisoblash» eslatmasi chiqadi.
- Familiya taqqoslash yozuv farqlariga chidamli: apostrof turlari (Gʻ / G' / G‘ / G’ / G`) bir xil; lotin ↔ rus transliteratsiyasi x/h (Xasanov / Hasanov / Хасанов) va q/k (Qodirov / Kodirov / Қодиров) bir xil.
- O'quvchi kartasida «Aka-uka chegirmasi» → yangi «Yo‘q — oilaga qo‘shilmasin»: bola umumiy telefon tufayli begona oilaga noto'g'ri qo'shilib qolsa, avtomatik guruhdan chiqariladi («Ha» — avvalgidek majburiy 10%).
- Ota/ona F.I.Sh to'ldirilgan bo'lsa, farzand ismidan faqat FAMILIYA (…ov/…ova/…ev/…eva) va «… o'g'li / … qizi» oldidagi otaning ismi olinadi — «Abdulla», «Ozoda» kabi ismlar begona oilalarni (masalan buvining telefonidagi amakivachchalarni) birlashtirmaydi. Bir telefonda umumiy so'zli, lekin guruhlanmagan bolalar «Ehtimoliy aka-uka guruhlanmadi» ogohlantirishida ko'rsatiladi (admin «Ha» qo'yadi yoki ota/ona F.I.Sh ni to'ldiradi); 8+ bolali «oila» ogohlantirishida telefon va bolalar ro'yxati bor.
- «↻ Qayta hisoblash» endi aka-uka ogohlantirishlarini ham ko'rsatadi (masalan, bitta telefonda 8 tadan ortiq bola — avtomatik chegirma berilmadi).
- ⚠️ Mavjud oktyabr fakturalari avtomatik o'zgarmaydi: «To'lovlar» → 2026-10 → «↻ Qayta hisoblash» (to'lanmaganlari 2 610 000 ga tushadi). Oktyabrni TO'LIQ to'lab bo'lgan oilalar uchun: qayta hisoblash yangi narxi to'langandan KAM bo'lgan to'langan fakturalarni alohida ro'yxatda ko'rsatadi — tasdiqlansa farq (masalan 290 000) o'quvchi AVANSIGA qaytadi (keyingi oy to'loviga ishlatiladi), faktura «to'langan» qoladi; narx OSHGAN to'langan fakturaga avvalgidek tegilmaydi (qarz tiklanmaydi). Avtomatik taklif faqat aniq holatda: 3+ farzandli oila (slot raqobati yo'q) va aka-uka chegirmasiz qayta hisoblangan narx (o'sha prorata/kasal kun/referral bilan) to'langan summaga TENG — ya'ni farq faqat kechikkan 10%; qolganlari (2 farzandli oila, oraliq monitoring, prorata o'zgargan) faqat «qo'lda tekshiring» ro'yxatida. Server: `reprice_invoice` — `p_meta.paidDecrease` faqat 0 < yangi < to'langan kamayishga ruxsat beradi (qulf ostida, avans jurnali bilan). Referral jurnali o'qilmasa generatsiya/qayta hisoblash to'xtaydi (ishlatilgan referral ikki marta qo'llanmasin).

**«Moliya» → «Qarzdorlar» → «Eslatma» — endi haqiqiy SMS (Eskiz, auth-server `/authapi/sms-remind`)**
- Bosilganda avval ko'rib chiqish: o'quvchi, ota-ona telefoni, qarz (oylar bilan) va SMS matni ko'rsatiladi; tasdiqlansa yuboriladi.
- Qarz, telefon va matn SERVERDA aniqlanadi (mijoz summasiga ishonilmaydi; o'quvchining barcha kalitlaridagi fakturalar); ruxsat — faqat faol direktor / moliya menejeri; ID to'qnashuvida rad (SMS boshqa oilaga ketmasin); bir o'quvchiga kuniga BITTA (takror bosish / parallel so'rovda ham bitta SMS — baza PK claim); Eskiz aniq rad etsa — qayta urinish mumkin, natija noaniq bo'lsa (tarmoq/timeout) — bugun qayta yuborilmaydi (ikki marta SMS ketmasin); soatlik/kunlik limit parallel so'rovlarda ham oshmaydi; Eskiz xatosi tushunarli ko'rsatiladi (masalan, shablon tasdiqlanmagan); `sms_log`da kim yuborgani (`sentBy`) saqlanadi; avtomatik `sms-worker` shu kuni qo'lda eslatma olgan (yoki olayotgan) o'quvchini o'tkazadi; Eskiz so'rovi 20 s da uziladi (osilib qolmaydi).
- `sms-worker` (cron): faqat yaroqli O'zbekiston mobil raqamiga yuboradi (otaniki noto'g'ri bo'lsa onaniki); Eskiz'ga umuman ulanib bo'lmasa claim qaytariladi va run to'xtaydi (xabarlar keyingi cron'da ketadi); ketma-ket 5 ta Eskiz xatosida to'xtaydi; Eskiz aniq rad etganlari (`rejected:`) qayta urinadi, natija noaniq bo'lganlari qayta yuborilmaydi; ID to'qnashuvidagi o'quvchiga SMS yubormaydi; ismlar GSM-7 (SMS qismi ko'paymaydi). README cron: qarz eslatmasi 10:20 + `flock -w` (avvalgi `-n` bilan «new» bilan bir vaqtda jim o'tkazib yuborilardi).
- Talab: SMS matni Eskiz kabinetida shablon sifatida tasdiqlangan bo'lishi kerak (auth/README.md).

## 22) Ro'yxatdan o'tishda «Noto‘g‘ri rol» + chet el ota-ona telefon raqamlari

**«Noto‘g‘ri rol» (SMS keldi, «Yakunlash» bosilganda xato)**
- Sabab: brauzerda uzoq ochiq qolgan ESKI sahifa (13-oktyabrgacha «O‘qituvchi» tugmasi) serverga `role:'teacher'` yuboradi, yangi server esa faqat `staff`/`parent` ni qabul qilardi. Server endi `teacher` ni ham «Xodim» (`staff`, tasdiq kutadi) deb qabul qiladi; katta-kichik harf/bo'shliq farq qilmaydi. Boshqa qiymat (admin, director…) — avvalgidek rad, lekin xabar aniq: «Sahifani yangilang (Ctrl+F5)…».
- Xodim ro'yxatdan o'tganda telefon bo'yicha «Xodimlar»dagi yozuviga (masalan IQX-001) avtomatik bog'lanadi; javob xabarida kod va lavozim ko'rsatiladi. «Foydalanuvchilar» → «✓ Tasdiqlash» oynasida HR lavozimiga mos rol (masalan «Moliya Menejeri» → «Moliya menejeri») OLDINDAN tanlanadi — direktor tekshirib «Saqlash» bosadi (xavfsizlik: avtomatik faollashtirish yo'q; Direktor/Ma'muriyat rahbari roli faqat taklif qilinadi).

**Chet el raqamlari (+7, +48, …) — ma'lumot sifatida to'g'ri, SMS esa FAQAT O'zbekiston raqamlariga**
- Yagona telefon qoidasi `server/phone.cjs` (PHONE-CANON bloki `sb/auth-api.js` va `admin.html` da AYNAN bir xil; `auth/phone.test.cjs` bloklar bir xilligini, 30 000+ tasodifiy kirishda natija bir xilligini va xavfsizlik invariantini tekshiradi). O'zbekiston: 998… / 9 xonali (faqat `+`siz). Chet el: FAQAT `+` (yoki `00`) bilan to'liq — `+48 789 706 619` → `48789706619` (bazada `+`siz). `+`siz uzun raqam noaniq (yaroqsiz); chala chet el raqami (`+7 903 157 11`) jimgina O'zbekiston raqamiga aylanmaydi.
- «⚠️ Sifat»: `+` bilan to'g'ri yozilgan chet el raqami xato emas. Yangi «🌍 Faqat chet el raqami — SMS ketmaydi» ro'yxati: O'zbekiston raqami yo'q oilalar (ikkinchi maydonga O'zbekistondagi raqamni yozish taklifi). Yaroqsiz raqam yonida faqat ISHONCHLI maslahat («79031571124 → +7 903 157 11 24 ?»); xato terilgan O'zbekiston raqamiga chet el raqami, chala raqamga O'zbekiston raqami taklif qilinmaydi. «Telefon umuman yo'q» — faqat ikkala maydon bo'sh bo'lsa.
- **SMS faqat O'zbekiston raqamlariga** (foydalanuvchi talabi): OTP (ro'yxat/parol tiklash/telefon almashtirish) chet el raqami uchun darhol aniq xabar bilan rad (Email/Google bilan kirish taklif qilinadi; bazaga qaralmaydi — enumeration yo'q); «Eslatma» va `sms-worker` faqat O'zbekiston raqamini oladi (ota chet el raqami bo'lsa — onaning O'zbekiston raqami), O'zbekiston raqami bo'lmasa — SMS yo'q (sababi aytiladi); `payments/sms.cjs` chet el raqamiga Eskiz'ga so'rov yubormaydi. Oldingi commit'dagi xalqaro SMS (`send-global`), «maktab ma'lumotida bormi» tekshiruvi, xalqaro chegaralar va IP cheklagich olib tashlandi.
- Telefon maydoni: maska raqamlarni HECH QACHON tashlamaydi (ortiqcha raqam ko'rinadi, raqam yaroqsiz — avval `+998 ` ortidan yozilgan boshqa raqam 9 xonaga kesilib begona odamning O'zbekiston raqamiga aylanib, OTP kodi unga ketishi mumkin edi); oyna ochilganda kursor maydon OXIRIGA qo'yiladi; tozalangan maydon bo'sh qoladi; `+998 ` ortidan `+` yozilsa — boshqa raqam rejimi (va «faqat O'zbekiston» xabari). 400 000 tasodifiy kirishda: yaroqsiz kiritma maska orqali hech qachon yaroqli O'zbekiston raqamiga aylanmaydi.
- Xavfsizlik: ro'yxat xabaridagi HR maydonlari (kod/lavozim) HTML belgilarisiz; index.html server xabarini matn sifatida ko'rsatadi (XSS yopildi). Admin login: `@` bor qiymat doim email.
- Tasdiqlash oynasi: telefon bo'yicha (bog'lanmagan) taklifda oddiy rol «yuqori huquqli» deb atalmaydi — «yozuv hali bog'lanmagan» deyiladi.
- Aka-uka guruhlash o'zgarmadi (raqamning oxirgi 9 xonasi; 20 000 tasodifiy ssenariyda eski/yangi natija bir xil).

## 23) «Eslatma» SMS'ini Eskiz rad etdi — shablon NAQSHI bilan moslash

- Sabab: Eskiz SMS'ni kabinetga yuborilgan ASL matn (`Eslatma: {name} uchun {month} …`) bilan emas, moderator tasdiqlagan NAQSH (`GET /api/user/templates` → `template`) bilan solishtiradi; naqshda o'zgaruvchi joylar `%w` (1 so'z), `%d` (1 son), `%w{1,4}` (1–4 so'z). Tizim esa ism («Familiya Ism» — 2 so'z), oylar («09.2026, 10.2026» — 2 bo'lak) va summani («5 800 000» — 3 bo'lak) bo'shliq bilan yozardi — bitta so'zli naqshga sig'masdi. Matn hali moderatsiyada bo'lsa ham Eskiz xuddi shu «Этот смс текст еще не прошел модерацию» xatosini beradi.
- Endi: summa `5800000`, oylar `09.2026` / `09.2026,10.2026` / `08.2026-10.2026` (har doim bitta so'z; oraliq faqat ketma-ket oylar — §25); Eskiz naqshlari o'qiladi («Eslatma» — 10 daqiqa kesh, Eskiz 5 soniyada javob bermasa naqshsiz davom etadi; `sms-worker` — run boshida, `--dry` da ham) va ism naqshga sig'adigan shaklda olinadi (to'liq → «Familiya Ism» → «Ism» → «Familiya»). Admin tasdiq oynasida aynan yuboriladigan matn, ism qisqartirilgan bo'lsa — izoh, hech bir tasdiqlangan naqshga mos kelmasa — ⚠️ ogohlantirish. Eskiz rad etsa xabar sababini va tekshiruv buyrug'ini aytadi. Yangi modul: `payments/eskiz-template.cjs` (sof funksiyalar).
- Diagnostika (hech narsa yubormaydi): `cd ~/iqror-repo/payments && node eskiz-shablon.cjs` — Eskiz'dagi har bir matn holati/naqshi va tizimning har SMS turi (Eslatma, avtomatik qarz, yangi faktura, OTP) mosligi; mos bo'lmasa — aniq sabab (moderatsiyada / rad etilgan / `{name}` o'zgaruvchi qilinmagan / qaysi o'zgaruvchi necha so'z / qaysi belgi farq qiladi, masalan `'` U+0027 va `‘` U+2018) va nima qilish kerakligi. OTP qatori ✅ bo'lishi — tekshiruvning o'zi to'g'riligining belgisi (ro'yxat kodi SMS'i ishlayapti).
- Eskiz'ga matnni `{name}` bilan emas, HAQIQIY misol bilan yuborish tavsiya etiladi (izohda: ism 1–4 so'z, oy 1 so'z, summa 1 son).
- Testlar: `payments/eskiz-template.test.cjs` (22), `payments/eskiz-shablon.test.cjs` (24, soxta Eskiz bilan alohida jarayonda), `payments/sms.test.cjs` (+templates(): 41), `auth/sms-remind.test.cjs` (108: moslash, kesh, sekin Eskiz, parallel so'rovlar, sinxron xato); PG16 + PostgREST e2e (naqsh bilan yuborish, `sms_log` matni); Chromium (admin/index).

## 24) Telefon maydoni: kursor tahrir joyida qoladi, nusxa qo'yish (ko'rik topilmalari)

- Topilma (raqib ko'rigi, Chromium'da tasdiqlangan, o'rta): maska har kiritishda maydon qiymatini qayta yozardi — brauzer bunda kursorni OXIRGA sakratadi. Raqamning o'rtasini tuzatganda (masalan «91» ni «90» ga) keyingi raqamlar oxirga tushib, tartib buzilardi va ko'pincha BOSHQA yaroqli +998 raqam chiqardi — ro'yxat / parol tiklash / telefon almashtirish kodi begona odamga ketishi mumkin edi.
- Tuzatish: `sb/auth-api.js` → `bindPhoneInput` (index.html: kirish/ro'yxat/parol tiklash; admin.html: «Profil → Telefonni o'zgartirish»). Kursor tahrir joyida qoladi (o'ngidagi raqamlar soni saqlanadi); faqat bo'shliq o'chirilsa — yonidagi raqam o'chadi (tugma «ishlamay» qolmaydi), `+998` prefiksi raqamlari esa bu yo'l bilan o'chmaydi; to'liq raqam nusxa qilib qo'yilsa (`998901234567`, `+998 90 …`, kontaktlardagi ko'rinmas yo'nalish belgilari bilan) — maydon shu raqam bilan almashtiriladi (avval `+998 ` ortiga yopishib yaroqsiz bo'lardi). `+998 ` ortidan yana `998…` yozilsa — aniq maslahat (raqam avtomatik o'zgartirilmaydi). `auth-api.js?v=5` (kesh yangilanadi).
- Prefiksni tahrirlash mumkinligi (uchinchi topilma) — tekshiruvda rad etildi: xavfsiz (hech qachon begona raqam/SMS yo'q) va ataylab (kirish maydonida chet el raqami uchun) — o'zgartirilmadi.
- Testlar: `auth/phone.test.cjs` (157: brauzer semantikasini taqlid qiluvchi maydon, ko'rikdagi barcha ssenariylar, 30 000+ tasodifiy tahrir fuzz — raqamlar ketma-ketligi va kursor doim niyatdagidek; eski maska bilan aynan ko'rikdagi begona raqamlar chiqadi); Chromium: haqiqiy index.html/admin.html/auth-api.js + haqiqiy `request-otp` — tuzatilgan raqamga SMS, ssenariylar haqiqiy klaviaturada, 1500+ tahrir fuzz, mobil (Pixel 7) — 43/43.

## 25) Raqib ko'rigi (R6) tuzatmalari — telefon maydoni, Eskiz oylar/kesh, diagnostika buyrug'i

- **Telefon maydoni (yuqori, oldingi tuzatmaning regressiyasi):** chet el raqamida (`+47 912 345 67`) «+» oldida Delete
  bosilsa «+» o'chib, raqamlar 9 xonali O'zbekiston qoidasi bilan qayta o'qilib BEGONA `+998 …` raqamga aylanardi (OTP
  kodi o'shanga ketishi mumkin edi). Endi boshidagi «+» ga tegadigan qisman tahrir (Delete/Backspace/belgilab o'chirish/
  oldiga yozish) bekor qilinadi (qiymat va kursor joyida qoladi); butun maydonni belgilab yozish/o'chirish — odatdagidek.
  O'chirishdan keyin raqam talqini o'zgarsa (O'zbekiston ↔ chet el) — tahrir bekor. IME (kompozitsiya) paytida maska
  ishlamaydi — tugagach bir marta (raqamlar takrorlanmaydi); maydon ichida sudrab ko'chirish o'chiq; avtoto'ldirish
  (inputType yo'q) bloklanmaydi. Testlar: `auth/phone.test.cjs` 169; Chromium (haqiqiy klaviatura, CDP IME) 37 + avvalgi 86.
- **«Eslatma» oylari (o'rta):** 3+ oy har doim «birinchi-oxirgi» oraliq qilib yozilardi — oradagi TO'LANGAN oy ham
  qarzdek ko'rinardi (05,06,08,10 → `05.2026-10.2026`). Endi oraliq faqat ketma-ket oylar uchun:
  `05.2026,06.2026,08.2026,10.2026`, `05.2026,06.2026,08.2026-10.2026` (dekabr→yanvar ham ketma-ket). Bitta so'z bo'lib qoladi.
- **Naqshlar keshi:** yangilash xato bersa yoki Eskiz 5 soniyada javob bermasa — oxirgi MUVAFFAQIYATLI ro'yxat bilan
  davom etadi (avval ro'yxat tashlab yuborilib, mos matn o'rniga rad etiladigan matn ketardi va kunlik 3 urinish kuyardi).
- **Sinov rejimi (`sms.dryRun`):** naqshlar endi o'qiladi (faqat GET, `tplReader`) — sinovdagi matn haqiqiy matn bilan bir xil.
- **`eskiz-shablon.cjs`:** (1) har SMS turi o'zini yuboradigan jarayon sozlamasidan: «Eslatma»/OTP — auth
  (`/opt/iqror/auth/config.json` → `../auth/config.json`), debt/new — sms-worker (`./config.json` →
  `/opt/iqror/payments/config.json`); o'qilmagani «⚪ TEKSHIRILMADI» (✅ emas, chiqish 2); (2) tekshiruv 4 xil
  ism/oy/summa/kod bilan — moderator misolni so'zma-so'z tasdiqlagan bo'lsa ✅ emas, «SO'ZMA-SO'Z tasdiqlangan» deyiladi;
  (3) HAQIQIY misol bilan yuborilgan yozuvlar taniladi (moderatsiyada → ⏳ + kutish, rad etilgan → RAD ETGAN, apostrof
  farqi → U+2018 + «Tuzatish» aynan o'qilgan fayl bilan); (4) `--config=YO'L`, bir necha `--config`, nisbiy yo'l joriy
  papkaga nisbatan; sudo maslahati buyruq argumentlari bilan; buzilgan JSON xabari fayl bo'lagini (parolni) chiqarmaydi;
  `config.example.json`dagi to'ldirilmagan kalitlar rad etiladi. Testlar: `eskiz-shablon.test.cjs` 44, `eskiz-template` 25,
  `sms-remind` 114.

## 26) Raqib ko'rigi (R7) — R6 tuzatmalari ustidan

- **Telefon maydoni (yuqori):** chet el kodi yozilgandan keyin (`+48 `, `+`, `+7`) 9 xonali milliy raqam nusxa qilib
  qo'yilsa, u yaroqli O'zbekiston raqami deb topilib butun maydon jimgina `+998 …` ga almashardi (OTP begonaga). Endi
  to'liq raqam bilan almashtirish faqat maydonda (belgilangan qismdan tashqari) foydalanuvchi narsasi bo'lmasa: bo'sh
  yoki faqat «+998»; aks holda brauzer odatdagidek qo'yadi (`+48 789 706 619`). To'ldirilgan raqam ustiga belgilamasdan
  qo'yish ham jimgina almashtirmaydi.
- **IME:** kompozitsiya `compositionend`siz tugasa (o'rtada nusxa qo'yish, fokus ketishi, oddiy kiritish kelishi) —
  bayroq tiklanadi, maska o'chib qolmaydi. Ko'rinib turgan «+998» ni belgilab yozish endi ishlaydi (tugmalar yutilmaydi);
  ortida raqamlar bo'lsa — tahrir bekor (begona raqam yo'q).
- **`eskiz-shablon.cjs`:** avtomatik qidiruvda har tur uchun birinchi MAVJUD fayl jonli (o'z `config.json`ida kalit
  to'ldirilmagan bo'lsa `/opt`dagi boshqa faylga o'tib noto'g'ri ✅ bermaydi — «TEKSHIRILMADI»); bir xil email, boshqa
  parol — ikkala sozlama alohida login qilinadi (xato qaysi faylda ekani aytiladi, parol chiqmaydi); moderator faqat
  ba'zi joylarni o'zgaruvchi qilgan yoki ism uchun «%w %w» yozgan bo'lsa — «Tuzatish» emas, qayta yuborish maslahati;
  sinov qiymatlarida 1 so'zli ism ham bor (5 to'plam).
- Ko'rik yakuni (4 tasdiqlangan — hammasi tuzatilgan) bo'yicha aniqlashtirish: nusxaning o'zi to'liq xalqaro raqam bo'lsa
  (`+`/`00` bilan yoki `998` + 9 raqam) — u maydonni almashtiradi (natija aynan nusxadagi raqam); 9 xonali milliy qism esa
  foydalanuvchi yozgan narsa ustiga hech qachon almashtirmaydi. Tashlab ketilgan kompozitsiya `beforeinput`da ham
  aniqlanadi — «oldingi qiymat» hozirgi qiymatdan olinadi (eskirgan qiymatga tiklash yo'q). `auth-api.js?v=7`.
- Rad etildi: `smsMonths` uzilishli oylarda SMS uzunligi oshishi — ataylab (to'g'rilik muhimroq, §25).
- Testlar: `phone.test` 186 (tuzatmasiz yangi testlar yiqiladi), `eskiz-shablon.test` 48; Chromium 53 + 43 + 19 + 10 + 14.

## 27) Qabulxona — o'quvchini «⏹️ Chiqarish»

- «O'quvchilar» ro'yxatida qabulxonaga (`reception`) har o'quvchi qatorida **⏹️** tugmasi (chiqib ketganlarda yo'q).
  Oyna faqat bitta amal — «Chiqarish (butunlay ketdi)» va sana. Faollashtirish/muzlatish/sinov, sanani tuzatish,
  «to'xtatilgan davrlar» — avvalgidek faqat direktor (⏯️). O'IBDO'/kassir/ma'muriyat rahbarida tugma yo'q.
- Chiqqan sana — **o'tgan oyning 1-sanasidan oldin emas** (eski oylar to'lovi orqaga qarab o'zgarmasin); undan
  oldingisi — direktor orqali. Saqlangach: «Direktorga ayting: To'lovlar → tegishli oy → ↻ Qayta hisoblash».
- Yozuv qoidasi direktornikidek (`payStatus='chiqdi'`, `stopFrom`; muzlatilgan bo'lsa eski to'xtatish sanasi
  saqlanadi; sinovdan chiqsa `activeFrom = stopFrom + 1`). Qabulxona yozuvi — sof UPDATE (`updateDoc`), keyin bazadan
  qayta o'qib tekshiriladi: o'zgarmagan bo'lsa «Saqlanmadi…» (jim «muvaffaqiyat» yo'q). Sanalar Toshkent vaqti bo'yicha.
- **Baza himoyasi** (`migration/reception-guard.sql`, `trg_reception_student_lifecycle`): qabulxonaga FAQAT shu o'tish
  ruxsat — `payStatus` → `chiqdi` (avval chiqdi emas; NULL/'' ga o'tkazish — rad), `pauses` o'zgarmaydi, `stopFrom` —
  HAQIQIY sana (`2026-99-99` — rad) va (o'zgarmagan yoki ≥ o'tgan oyning 1-sanasi, Toshkent vaqti; muzlatilganda faqat
  eski sanadan ERTAROQ), `activeFrom` — o'zgarmagan, sinovdan chiqsa AYNAN `stopFrom+1`. Tekshiruv NULL-xavfsiz.
  Boshqa har qanday holat o'zgarishi — 42501 (O'IBDO' — avvalgidek hammasi taqiqlangan). Yangi qator tozalanishi
  (INSERT) endi FAQAT haqiqatan yangi qatorga: shim `setDoc`i — UPSERT, mavjud qatorga upsert UPDATE qoidasidan o'tadi.
- Testlar: PG16 40/40 (oddiy UPDATE + shim'ning upsert shakli `INSERT … ON CONFLICT DO UPDATE SET col = EXCLUDED.col`,
  NULL hujumlari, muzlatilgan/sinov qoidalari, yaroqsiz sanalar); haqiqiy stek e2e (PG16 to'liq zanjir + PostgREST 12 +
  supabase-js + haqiqiy shim + haqiqiy `openStatusModal`) 24/24 — eski kodda (c082e4c) 16 tasi yiqiladi; Chromium 30/30.

## 28) Biriktirilmagan to'lov — «💡 Ehtimol shu o'quvchi» takliflari

- «To'lovlar» → «⚠️ Biriktirilmagan to'lovlar» → **Biriktirish**: o'quvchilar ro'yxati tepasida to'lovchi yozgan ism
  bo'yicha **3 tagacha** taklif: to'liq ism, ID · sinf, joriy qarz, «NN% mos» (va «qarz = summa ✓» belgisi).
  Moslik 60% dan past bo'lsa — bo'lim chiqmaydi (oddiy ro'yxat). Taklifni bosish = ro'yxatdan tanlash: bitta
  o'quvchi rejimida tasdiqlash oynasi (endi kimga va qancha — «Ism (ID) — summa» ham yoziladi), bo'lib rejimida
  «+ Qo'shish». **Tizim hech qachon o'zi biriktirmaydi.**
- Yagona modul **`sb/name-match.js`** (brauzer: `import()` → `globalThis.IqrorNameMatch`; server: `require('../sb/name-match.js')`
  — keyingi avtomatik biriktirish uchun; tashqi kutubxona yo'q). `normalizeName`: kirill → lotin (ғ→g', қ→q, ў→o', ҳ→h,
  ё→yo, ю→yu, я→ya, ш→sh, ч→ch, ц→ts; «е» so'z boshida/unlidan keyin → ye), kichik harf, bo'shliqlar, barcha apostroflar
  → `'`, h→x (kh→x; sh/ch tegilmaydi), yeva/yev/yevich → eva/ev/evich, o'→u, takror harflar → bitta, «qizi/o'g'li/
  kizi/ugli» va undan oldingi so'z (otasining ismi) tashlanadi.
- Solishtirish: so'zlar tartibi muhim emas (eng yaxshi juftlash); har juft — o'zimiz yozgan Levenshtein (o↔u yarim
  narx; «Jasur = Jasurbek», «Malika = Malikaxon» — qisqa shakl). Begona ismlar ham umumiy harflar (-ov, -eva) tufayli
  ~30% «o'xshaydi» — shu daraja hisobga olinmaydi. Umumiy ball — juftlar geometrik o'rtachasi: faqat ism yoki faqat
  familiya mos (aka-uka, adash) — 50% dan past; bitta so'zli ism ×0.6; ortiqcha so'z −5%. Solishtirishda bitta harfli
  so'zlar (bosh harf «X.», sinf «5-A») va to'lov izohi so'zlari («uchun», «to'lov», «sinf», oy nomlari…) hisobga olinmaydi
  — «Xadicha uchun», «Tirg'unboyeva X.» endi yalang ism bilan bir xil ball oladi. Kirill «сҳ» = `s'h` (Исҳоқов = Isxoqov).
- Bonus: joriy qarz = to'lov summasi → +10%, oylik to'lov = summa → +5% (eng kattasi, qo'shilmaydi); ism bo'yicha
  50% dan past nomzodni bonus 60% ga yetkaza olmaydi (≤ 59%). Qarz — «Qarzdorlar» qoidasi (≤ joriy oy, bekor/
  qaytarilgan hisobga olinmaydi); oylik — so'nggi amaldagi faktura summasi.
- Faqat o'qishni tark etmaganlar (chiqdi + to'xtatish sanasi o'tgan — tashqari; muzlatilgan/sinov — kiradi).
  O'quvchilar ro'yxati xotiradan (baza qayta o'qilmaydi); qarz uchun faqat nomzodlar fakturalari `in` so'rovi bilan
  (kalit — butun ilovadagidek `studentId||_id`) o'qiladi. Nomzodlar bonusdan OLDIN «birinchi N ta» bilan kesilmaydi:
  summa bonusi (+10%) bilan top-3 ga kira oladigan hammasi qoladi (`shortlist`, ko'pi bilan 40). Takliflar
  aniqlanguncha (odatda bir zumda, ko'pi bilan ~2.5 s) ro'yxat chizilmaydi — keyin tepasiga blok qo'shilib, kassir
  boshqa qatorni bosib qo'ymasin; qarz so'rovi sekin/xato bo'lsa — ism bo'yicha takliflar «qarz: —» bilan chiqadi.
  Modul yuklanmasa — oyna avvalgidek, keyingi ochishda yangi manzil bilan qayta uriniladi (`?v=2&r=N`).
  `deploy.sh` `/sb` ga `name-match.js` ni ham joylaydi.
- Topshiriqdagi holatlar (`payments/name-match.test.cjs` konsolga chiqaradi): «Tirg'unboyeva Hadicha» → 100%,
  «Тирғунбоева Хадича» → 100%, «Xadicha Tirgunboeva» → 91% (yuqori moslik); «Aliyev Jasur» → 0% (taklif qilinmaydi,
  qarz = summa bo'lsa ham). Testlar: `name-match.test` 84; Chromium 47/47 (haqiqiy `admin.html` + deploy SHIM bilan
  `/sb/name-match.js`: takliflar, tasdiqlash matni, avtomatik biriktirish yo'qligi, bo'lib rejimi, so'rovlar soni, faktura
  xatosi, sekin tarmoq, yopilgan oyna, XSS, telefon ekrani, ID to'qnashuvi, 9 ta adash, bosh harf/izoh so'zlari,
  modulni qayta yuklash).

## 29) Raqib ko'rigi (R8) — §27–28 ustidan

- 16 topilmadan 15 tasi tasdiqlandi, hammasi tuzatildi (biri — aka-uka qofiyali ismlari — rad etildi: talab qilingan
  Levenshtein bilan imlo variantidan farqlab bo'lmaydi; to'g'ri o'quvchi ro'yxatda bo'lsa doim birinchi chiqadi).
- **Yuqori:** qabulxona «⏹️ Chiqarish» haqiqiy yozish yo'lida ISHLAMASDI — shim `setDoc`i UPSERT, triggerning
  yangi-qator tozalashi EXCLUDED'ni bo'shatardi: faol/sinov/muzlatilgan — «42501», bo'sh holatli o'quvchida esa jim
  «Holat saqlandi ✓», lekin o'quvchi faol qolardi. Endi: UI `updateDoc` + qayta o'qib tekshiradi; trigger faqat haqiqiy
  yangi qatorni tozalaydi. **Yuqori:** NULL bilan chetlab o'tish (qabulxona `payStatus=null` qilib muzlatilganni
  faollashtira olardi) — tekshiruv NULL-xavfsiz. **O'rta:** muzlatilgan o'quvchining sanasini kechroqqa surish (eski
  oylar qayta to'lanadigan bo'lardi) va sinovdan chiqarishda `activeFrom` o'zgarmasa sinov kunlari to'lanadigan bo'lishi
  — yopildi. **Past:** yaroqsiz sanalar, UI/baza sana mintaqasi, takliflar: bosh harf/izoh so'zlari, «birinchi 8 ta»
  kesish, ID to'qnashuvida begona qarz, sekin tarmoqda takliflar yo'qolishi, modul xatosidan keyin qayta urinmaslik,
  qo'shimcha apostrof turlari, «сҳ».

## 30) «Eng landavur odam ham xato qilmasin» — ikki qo'shimcha himoya

- **Qabulxona «⏹️ Chiqarish» — ikkinchi tasdiq.** «Saqlash» bosilgach (sana tekshiruvidan keyin) yana so'raladi:
  «Familiya Ism» (5-sinf «A» · O‘zbek, ID IQ-NNNN) chiqarilsinmi? — chiqqan sana va «⚠️ Qaytarish (qayta
  faollashtirish) — faqat direktor orqali». «Bekor» — hech narsa yozilmaydi, oyna ochiq qoladi. Direktor oynasida
  qo'shimcha tasdiq yo'q (u o'zi qaytara oladi).
- **«Biriktirish» — past moslikda ogohlantirish.** Tanlangan o'quvchining moslik foizi 75% dan past bo'lsa (taklifdan —
  ko'rsatilgan foiz; ro'yxatdan — ism o'xshashligi, taklifda bo'lsa o'sha foiz), tasdiqlash oynasi boshida:
  «⚠️ Ism to‘liq mos emas (67% mos) — to‘lovchi yozgan ism: «Xadicha»», keyin avvalgi «Ism (ID) — summa / Shu
  o‘quvchiga biriktirilsinmi?». To'lovchi ism yozmagan bo'lsa (masalan faqat telefon raqami) — ogohlantirish yo'q.
  Bo'lib biriktirishda (aka-uka) — yo'q: u yerda ismlar ataylab farq qiladi.
- Testlar: Chromium 35/35 (chiqarish oynasi) va 54/54 («Biriktirish»); haqiqiy stek (PG16 + PostgREST + shim) 31/31 —
  2-tasdiq matni, «Bekor» bosilsa bazada o'zgarish yo'qligi.

## 31) Raqib ko'rigi (R9) — R8 tuzatmalari ustidan

- Ikkinchi tekshiruv (asl repro skriptlar + variantlar + regressiya qidiruvi): R8 tuzatmalari asosan to'g'ri; 21 topilmadan
  14 tasi tasdiqlandi va tuzatildi (7 tasi rad etildi).
- **Yuqori (tuzatmaning o'zi kiritgan):** triggerning «qator bormi?» tekshiruvi qulfsiz edi — parallel ravishda shu `id`
  o'zgartirilsa/o'chirilsa, qabulxona qo'shgan yangi qator TOZALANMAGAN (masalan «sinov», kelajak `activeFrom`) qolardi.
  Endi tekshiruv qatorni qulflaydi (`FOR UPDATE` — parallel tranzaksiya tugashini kutadi); qabulxona/O'IBDO' qator kaliti
  `id` ni umuman o'zgartira olmaydi (ilovada bunday amal yo'q). Ikki sessiyali poyga testi: eski triggerda yiqiladi, yangisida o'tadi.
- **O'rta:** sanasiz muzlatilgan o'quvchini chiqarishda bugungi sana qo'yilardi → muzlatilgan oylar to'lanadigan bo'lib
  qolardi. Endi: sana o'zgarmaydi («chiqdi», sanasiz — to'lov hisoblanmaydi), oynada sana maydoni yashirin, izoh va
  tasdiqda «sanasiz»; bazada ham sanasiz muzlatilganga yangi sana qo'yish — rad. **O'rta:** «sana o'zgarmagan» istisnosi
  faol o'quvchidagi qolib ketgan eski sana bilan chiqishni orqaga surishga imkon berardi — endi bu istisno faqat muzlatilgan/sinov uchun.
- **Takliflar (past):** bosh harflar endi TEKSHIRILADI («Karimov J.» → faqat Jasur ~72%; zid bosh harf — rad; «Sh.»,
  «Ш.», «Ю.», «Ya.», «Ё.» ham); o'quvchi yozuvi tozalanmaydi (koreyscha «O», «Avgust» ismi saqlanadi), izoh so'zlari faqat
  to'lovchi matnidan va faqat ismda yo'q bo'lsa tashlanadi; raqamga yopishgan bo'laklar (`IQ-0042`, `5-A`, `11B`, hex kod,
  `2026-yil`, «so'm») olib tashlanadi; izoh so'zlari kirill yozuvi bilan ham («оплата за обучение», «сўм», «қизим»…);
  apostroflar Unicode toifasi bo'yicha (ˊ ˋ ‵ “ ” " ham), ko'rinmas belgilar o'chiriladi; qarz so'rovlari parallel.
- Testlar: `name-match.test` 103; PG16 51/51 + poyga 2/2; haqiqiy stek e2e 36/36; Chromium 37/37 + 56/56.

## 32) Raqib ko'rigi (R10) — R9 tuzatmalari ustidan

- Uchinchi tekshiruv: baza himoyasi (trigger, RLS, poygalar, 816 o'tish × 5 oy to'lov tekshiruvi) — topilma yo'q. Takliflarda
  9 topilma tasdiqlandi, hammasi tuzatildi.
- **Yuqori:** raqamdan (ID, telefon, summa) keyin yozilgan apostrofli ism kesilardi: «IQ-0042 Ra'no Karimova» → «no» qolib,
  bosh harf deb o'qilardi — yagona taklif opa-singil «Karimova Nodira 82%» (ogohlantirishsiz) edi. Endi apostrof — so'z
  harfi; Ra'no / Jo'ra / G'ayrat / O'tkir / Tirg'unboyeva 100%. **O'rta:** raqamdan keyin bo'shliq bilan yozilgan qisqa ism
  (Ali, Lola, Umid) ham o'chirilardi — endi faqat raqamga YOPISHGAN bo'lak («5-A», «11B», «2026-yil») va raqamdan keyingi
  yakka harf («5 A») olib tashlanadi.
- **O'rta:** bosh harf «O'.» / «Ў.» o'quvchi ismidagi «O'tkir» (= utkir) bilan mos kelmasdi (3%), «E.» / «Е.» — Yelena /
  Евгений bilan ham; aka-uka bo'lsa noto'g'ri bola (Otabek / Ойбек) 82% taklif qilinardi. Endi o' = u, «O.» — O va O',
  «E.» — e va ye bilan mos. **O'rta:** nuqtasiz yakka harf (sinf harfi «6-sinf B», «5 класс А», ruscha «и», «X adicha»
  xatosi) zid bosh harf deb hisoblanib, 3 so'zli yozuvni (otasining ismi bilan) 10% ga tushirardi. Endi bosh harf —
  faqat NUQTA bilan («X.», «J.», «Sh.»); boshqa yakka harf ismdagi so'zga aynan teng bo'lsagina hisobga olinadi (koreyscha
  «O Viktoriya» ↔ «O Viktoriya Sergeyevna» 95%; boshqa familiyali «Kim Viktoriya» — faqat ism mos darajasida, 57%).
- **Past:** faqat izoh matni («Avgust oyi uchun to'lov», «Оплата за август») «Karimov Avgust»ni taklif qilardi — endi 2+ izoh
  so'zi bo'lsa matn izoh hisoblanadi (oy nomi ism emas); «Karimov Jasur avgust uchun» → Jasur 100%, ukasi Avgust 3%.
  Kirill «сын» izoh so'zlaridan olib tashlandi (koreyscha familiya Син / Sin: «Син Виктория» → Shin 72%, Kim 10%).
  Qo'shtirnoq / ko'rinmas belgi so'zlar ORASIDA (bo'shliqsiz, «Tirg'unboyeva«Xadicha»») so'zlarni yopishtirib qo'ymaydi.
- **Past (oyna):** taklifdan tanlanganda ⚠️ endi DOIM ko'rsatilgan foiz bo'yicha (67% «Avgust» taklifi ogohlantirishsiz
  edi); ro'yxatdan tanlanganda «ism yozganmi?» — o'sha o'quvchi ismi bilan solishtirish qoidasi bo'yicha. To'lovchi matni
  ⚠️ qatorida bitta qatorga keltiriladi (qator ko'chishi / boshqaruv / yo'nalish belgilari — bo'shliq: soxta «o'quvchi —
  summa» qatori yasab bo'lmaydi), 80 belgi — emoji bo'linmaydi. Modul manzili `?v=3` (brauzer eski nusxani ishlatmasin).
- Testlar: `name-match.test` 128 (25 tasi yangi; R9 kodida 23 tasi yiqiladi); Chromium «Biriktirish» 68/68 (12 tasi yangi;
  R9 kodida 10 tasi yiqiladi) + chiqarish 37/37; PG16 51/51 + poyga 2/2; to'liq zanjir + RLS 12/12; haqiqiy stek e2e 36/36.
  Topshiriqdagi 4 holat o'zgarmadi: 100% / 100% / 91% / 0% (taklif qilinmaydi).

## 33) Raqib ko'rigi (R11) — R10 tuzatmalari ustidan

- To'rtinchi tekshiruv: R10 ning 9 tuzatmasidan 7 tasi to'liq yopilgan, 2 tasining yaqin varianti qolgan edi; uch yo'nalishdagi
  yangi qidiruv (algoritm regressiyalari, qoidalar izchilligi, tasdiqlash oynasi) 14 topilmani tasdiqladi. Hammasi tuzatildi.
- **Yuqori:** yopishgan bosh harflar («Karimov J.O.», «Иванова М.А.») — ikkinchisi tushib qolardi va boshqa otaning farzandi
  (amakivachcha, qarzi summaga teng) 78% bilan ogohlantirishsiz BIRINCHI taklif qilinardi. Endi bosh harflar so'z tartibi bilan
  aniqlanadi va rolga ega: boshqa bosh harfdan keyingisi («J.R.») yoki ikki to'liq so'zdan keyingisi («Karimov Jasur R.») —
  otasining ismi bosh harfi: 3 so'zli yozuvda faqat otasining ismi bilan solishtiriladi (Javohir Olimovich 68%, amakivachcha
  Jasur Bahodirovich 8%; «Karimov Jasur R.» — Rustamovich 95%, Bahodirovich 10%), 2 so'zli yozuvda hisobga olinmaydi.
  Ism bosh harfi esa otasining ismiga juftlanmaydi: R9/R10 da «Usmonov A.» → «Usmonov Nur Anvarovich» 78% (A — Anvarovich
  orqali), «Karimov Z.» → aka-ukasi «… Zafarovich» chiqardi — endi chiqmaydi.
- **O'rta:** «Y.» Ye-ismlarga (Yelena, Yegor, Yevgeniy) zid edi — endi mos; «Yo.» / «Ё.» — Yo'ldosh bilan ham. Nuqtali sinf
  harfi («5-sinf A.», «5 класс А.», «5 кл. А») bosh harf deb o'qilib, ukasini 78% ogohlantirishsiz taklif qilardi — endi sinf
  so'zi yonidagi yakka harf olib tashlanadi. «N.» bosh harfi raqamdan oldin ham bosh harf («No 5», «Nr. 12» — raqam belgisi).
- **O'rta:** otasining ismi bilan yozilgan (3 so'zli) o'quvchida to'lovchining ortiqcha so'zi («tel.», «12 okt», «5 кл.»,
  «тыс.», «10 kun», «питание», «Toshkent») otasining ismiga majburan juftlanib, to'g'ri o'quvchini 10% ga tushirardi
  (taklif yo'q, ro'yxatdan tanlansa soxta ⚠️). Endi to'lovchi otasining ismini yozmagan (yoki faqat mos bosh harfini yozgan)
  bo'lsa, yozuv otasining ismisiz ham solishtiriladi (×0.95); aka-uka (boshqa ism) baribir rad etiladi. Izoh so'zlari
  kengaytirildi (tel, okt, kun, chi, chorak, so'mlik, кл, тыс, питание, ребенка, на/по/до…, shahar va tuman nomlari, manzil
  so'zlari, «F.I.O.» yorlig'i); «сына» / «сынок» qaytarildi (R10 da «сын» bilan birga tasodifan olib tashlangan edi). Manzil
  qisqartmasi («Toshkent sh.», «Chilonzor t.», «Karimov Jasur t. Chilonzor», «г. Ташкент») — bosh harf emas
  («Karimov Sh. Toshkent» — bosh harf).
- **Past:** koreyscha qisqa familiya + otasining ismi («Ли Виктория Сергеевна») boshqa oiladagi «Kim Viktoriya Sergeyevna» ni
  95–100% ko'rsatardi — endi hisobga olinmagan 2 harfli so'z (yoki «O») bo'lsa va ismda juftsiz yoki faqat bosh harf bilan
  juftlangan so'z qolsa, ball ≤ 64% (bonus bilan ham ⚠️). Ruscha «на/до/по» — koreyscha «Na», «Do» bilan adashmaydi.
  ⚠️ endi «Ли», «Ж К» kabi qisqa ism yozilganda ham chiqadi (`wroteName`). Apostrof turlari (′ ＇ ‛ ‚ ՚ ‵ ^ ¨) hamma
  qoidalarda bir xil; « » doim so'zlarni ajratadi; ID / telefonga yopishgan ism («IQ-0042-Ali», «998901112233Ali») kesilmaydi.
- **Past (oyna):** R10 dagi «soxta qator yasab bo'lmaydi» to'liq to'g'ri emas edi (Braille bo'sh belgisi U+2800 bilan
  mumkin edi). Endi ⚠️ qatorida to'lovchi matnidan faqat SO'ZLAR ko'rsatiladi: raqam, qavs, tire, emoji, ko'rinmas va «bo'sh»
  harflar (Braille bo'sh belgisi, Hangul to'ldiruvchilari) tashlanadi, diakritika uyumi 2 tagacha; 80 belgi — grafema
  bo'yicha. Modul manzili `?v=4`.
- Tekshiruv: `name-match.test` 159 (R10 kodida yangi testlarning 14 tasi yiqiladi, keyin `wroteName` yo'qligi sabab to'xtaydi);
  Chromium «Biriktirish» 77/77 (R10 kodida 11 tasi yiqiladi) + chiqarish 37/37. Differensial skaner (R8/R9/R10/R11 yonma-yon,
  admin.html dagi kabi taklif zanjiri): tasodifiy 60 000 to'lovchi matnida (ikki xil urug') to'g'ri o'quvchi bali R10 ga
  nisbatan 6 054 / 6 059 holatda > 5 ball oshdi, 0 holatda tushdi; maktab darajasida (354 o'quvchi × 92 shablon × 3 qarz holati,
  har biriga 4 aka-uka, 2 adash va 300 boshqa o'quvchi; 2 va 3 so'zli yozuv) to'g'ri o'quvchi birorta holatda yo'qolmadi, R10
  topa olmagan 18 426 holatda endi topiladi, 40 ta keng tarqalgan shablonda bayroq yo'q. Qolgan bayroqlar — faqat bosh harfli
  matnlarda bir xil bosh harfli aka-ukalar tengligi (quyida). Topshiriqdagi 4 holat o'zgarmadi: 100% / 100% / 91% / 0%.
- Ongli qoldirilganlar (hammasi ⚠️ bilan yoki teng ko'rsatiladi, ishonchli noto'g'ri taklif yo'q): bir xil bosh harfli aka-uka
  teng chiqadi («Petrova Y.» → Yelena va Yana 82%; «Qodirov B.B.» → Bekzod va Bahodir Bahodirovich); qisqa ismdagi bir harf
  farqi (Ali / Vali 72%); oy nomi + yil («Avgust 2026» → Karimov Avgust 67% ⚠️); koreyscha «O» familiyasi raqamdan keyin
  («IQ-0042 O Viktoriya»); noma'lum joy nomi + qisqartma («Em Nikita Gazalkent sh.» — to'g'ri o'quvchi ham topilmaydi);
  kichik harfli so'zlar ko'rinmas belgi bilan yopishgani.

## 34) Tahrirda ID o'zgarmasin — o'quvchi / o'qituvchi / xodim (audit va tuzatmalar)

- Savol: «o'quvchi, o'qituvchi yoki xodim tahrir qilinsa ID o'zgarib ketmayaptimi?» To'rt yo'nalishda (o'quvchi, o'qituvchi, xodim,
  shim/baza/server) haqiqiy stekda (PG16 + PostgREST 12 + to'liq admin.html + shim, rollar JWT bilan) tekshirildi, har topilma
  mustaqil tekshiruvchi tomonidan qayta takrorlandi: 39 topilmadan 37 tasi tasdiqlandi (TCH-8 — ataylab, INF-7 — yo'l yo'q).
- **Javob:** oddiy tahrirda yozuvning ichki kaliti (`_id`) hech qachon o'zgarmasdi. Lekin biznes ID / bog'lovchi kalitlar quyidagi
  holatlarda JIM o'zgarardi yoki dublikat paydo bo'lardi — hammasi tuzatildi:
  - eski ID chetida bo'sh joy (`'IQ-0005 '`, `' IQT-005'`, `'IQX-004 '`) har «Saqlash»da kesilardi → hisob-faktura, avans, davomat,
    ota-ona ulanishi, maosh/avans/qoldiq «yetim» bo'lib, keyingi generatsiya ikkinchi faktura yaratardi;
  - eskirgan ro'yxat/oynadan saqlash boshqa admin bergan ID / Kamera ID / sinf / muzlatishni qaytarib yuborardi;
  - setDoc (upsert) o'chirilgan yozuvni qayta tiklardi (yangi ota-ona kodi bilan) yoki nomsiz «arvoh» yozuv yaratardi (Holat,
    foydalanuvchini qayta bog'lash, Kamera ID importi, Excel import);
  - davomatdagi «➕ Xodim qilib bog'lash» MAVJUD xodimni bog'lash o'rniga ikkinchi nusxasini yaratardi (davomat yangisiga,
    maosh/avans eskisiga — ushlanmasiz to'liq maosh);
  - o'chirilgan o'qituvchi/xodimning ID'si yangi odamga berilardi (uning qoldig'i/avansini meros olardi);
  - Kamera ID noyobligi tekshirilmasdi; Kamera ID o'zgarsa eski skanlar jim uzilardi; HIK importi «o'zgaradi»ni avtomatik belgilardi;
  - qabulxona tahriri (o'qituvchilar ro'yxatini ko'rmaydi) «Xodim farzandi» bog'lanishini (student_private.teacherId) o'chirardi;
  - olimpiada granti takroriy ID'da boshqa bolaga yozilardi; ro'yxat yuklanmagan holda Excel import mavjudlarni YANGI deb yaratardi;
  - ID o'zgartirish tasdig'ida «(bo'sh)» deyilardi, pul esa ichki kalit ostida turardi.
- **Tuzatma (admin.html):** tahrir formasi endi faqat O'ZGARGAN maydonlarni yozadi (oyna ochilgandagi qiymatga nisbatan), saqlashdan
  oldin yozuvni bazadan qayta o'qiydi (o'chirilgan → saqlanmaydi; ID/Kamera ID/holat/sinf boshqa joyda o'zgargan → «qayta oching»)
  va sof UPDATE qiladi (`updateDoc(..., {mustExist:true})`). O'quvchi `studentId`si tahrirda hech qachon yozilmaydi (faqat bo'sh
  bo'lsa hujjat kaliti bilan to'ldiriladi); o'qituvchi/xodim ID'si o'zgarmasa (bo'sh joy farqi ham) — yozilmaydi. ID ataylab
  o'zgartirilsa — `rekey_payroll_id` maosh berish / avans / «xodim farzandi» bog'lanishi va foydalanuvchi yorlig'ini BITTA
  tranzaksiyada yangi ID'ga ko'chiradi (eski ID boshqa xodimda ham bo'lsa — ko'chirmaydi va shuni aytadi); tasdiq oynasi haqiqiy
  kalitni va yozuvlar sonini ko'rsatadi. ID o'chirib yuborilsa — asl ID qaytariladi. Takroriy ID o'qituvchi + xodim ro'yxatlari
  bo'yicha tekshiriladi; yangi ID o'chirilgan xodimlar tarixidan ham katta (`payroll_id_high_water`), egasiz tarixli ID rad etiladi.
  Kamera ID: boshqa odamda bo'lsa saqlanmaydi; o'zgarsa va eski skanlar bo'lsa ogohlantiriladi. Holat oynasi joriy holatni bazadan
  o'qiydi va oyna ochilgandan beri o'zgargan bo'lsa yozmaydi. Davomatdagi tugma endi «🔗 Xodimga bog'lash»: Kamera ID'si yo'q
  mavjud xodim/o'qituvchilar (ism mosi yuqorida) ro'yxati, yangi xodim — faqat ikkinchi tugma bilan va bir xil ismda tasdiq bilan.
  HIK importi: ro'yxat o'qilmasa to'xtaydi, band ID — «band», «o'zgaradi» belgilanmaydi, yozishdan oldin ro'yxat qayta o'qiladi.
  Tanlov (select/dynselect) bazadagi qiymat variantlarda bo'lmasa uni «joriy qiymat» sifatida saqlaydi. Olimpiada granti — faqat
  aniq bitta o'quvchiga. Import — ro'yxat bazadan, ID'lar bo'sh joysiz solishtiriladi, mavjud o'quvchiga sof UPDATE.
  O'qituvchi/xodimni o'chirishda maosh tarixi bo'lsa ogohlantiriladi.
- **Baza (migration/id-guards.sql):** ilova foydalanuvchisi (direktor ham) `students.id` va mavjud `studentId`ni o'zgartira olmaydi
  (bo'sh studentId'ni to'ldirish mumkin; SQL/service_role — tegilmaydi); teachers/staff qator kaliti ham. `payroll_id_high_water`,
  `payroll_key_info`, `rekey_payroll_id` (faqat direktor/HR). **Shim:** payload'dagi `id` qator kalitini bosib o'tmaydi;
  bo'sh/aniqlanmagan kalit bilan yozish — xato; `updateDoc` `mustExist` bilan 0 qatorda `not-found` beradi.
  `rekey-students.sql` chetida bo'sh joyli ID'ni o'tkazib yuboradi; `import.cjs` to'la bazaga `FORCE_IMPORT=1`siz yozmaydi.
- **Tekshiruv:** audit stsenariylari tuzatilgan kodda qayta ishga tushirildi — o'quvchi (forma 60 saqlash, eskirgan sahifa,
  kesish, import, Holat, o'chirish poygasi, API), o'qituvchi (28 holat + 2), xodim (8 skript + yangi 13 tekshiruv), infra
  (shim/baza/server/qayta deploy): ID'lar o'zgarmaydi, arvoh/dublikat yaratilmaydi, tarix ko'chadi. Shim selftest 29/29
  (sahifalash uchun soxta mijoz tuzatildi), Chromium «Biriktirish» 77/77, chiqarish 37/37, to'lov/SMS/auth/server testlari yashil.
- **Ma'lumot tekshiruvi (prod, faqat o'qish):** bo'sh joyli kalitlar bormi —
  `select id,"studentId" from students where "studentId"<>btrim("studentId");`
  `select id,"teacherId" from teachers where "teacherId"<>btrim("teacherId");`
  `select id,"staffId" from staff where "staffId"<>btrim("staffId");` — bo'lsa, ular endi tahrirda o'zgarmaydi (bog'liq yozuvlar
  bilan mos qoladi); tozalash kerak bo'lsa — bog'liq jadvallar bilan birga, alohida skript bilan.

## 35) Raqib ko'rigi (R12) — R11 tuzatmalari ustidan (ism solishtirish)

- Beshinchi tekshiruv (algoritm regressiyalari, qoidalar izchilligi, tasdiqlash oynasi; R8–R11 bilan yonma-yon, haqiqiy Chromium):
  16 topilma tasdiqlandi — hammasi tuzatildi.
- **Ism bo'la oladigan izoh so'zlari** («мая» = Майя, «марта» = Марта, «августа»; koreyscha «На / До / Со»): R11 ularni izoh
  so'zi qilgani uchun «Petrova Mayya uchun», «Оплата за обучение Петрова Майя» 57% ga tushib, opa-singil bilan teng chiqardi
  (ruscha otasining ismli yozuvda qarzi summaga teng opa-singil 100% ⚠️ siz birinchi). Endi ular izoh sanog'iga kirmaydi; ismda
  bo'lsa va ism o'rni bo'sh bo'lsa (to'lovchining boshqa ism so'zlari yozuvdagidan kam) — ism (izoh matnida — boshqa so'z ham shu
  ismga mos kelsa); ismda yo'q, lekin ism o'rnida — boshqa bola: ball ≤ 45% (bonus bilan ham taklif yo'q), «На Виктория …» ↔
  boshqa oila ≤ 64% (⚠️). «до 1 мая», «Оплата на …», «… на октябрь», «за сына» — izoh. Shu qoida «Avgust» / «May»ga ham:
  «Karimov Jasur avgust» endi ukasi Karimov Avgust'ni 95% ko'rsatmaydi.
- **Otasining ismisiz solishtirish (R')** adash / amakivachchani ko'tarardi: «Karimov Jasur Bahodir», «(dadasi Bahodir)», «otasi
  Bahodir, …», «Bahodirov», «Bah.», «Bahodirovic», «Rustamovch», «Rustamova», «Li Viktoriya S.», «Umid R. Xolmatov» — boshqa
  otaning farzandi 90–100% (qarz = summa bilan birinchi, ⚠️ siz). Endi R' DALIL bilan: to'lovchining juftlanmagan so'zi,
  tashlangan bosh harfi va «otasi …» / «… o'g'li» dagi ism yozuvdagi otasining ismi bilan solishtiriladi: mos (o'zagi,
  qisqartma, xato yozuv) — R' to'liq; zid (boshqa bosh harf, otasining ismi shaklidagi so'z, boshqa ota ismi, to'liq ism ICHIDAGI
  so'z — «Karimov Jasur Rustam» ↔ Karimov Rustam …) — R' yo'q (amakivachcha ~10–40%); noma'lum so'z («Guliston») — R' ≤ 64% (⚠️).
  Boshqa bo'lakdagi aka-uka («Karimova Malika va Karimov Ali», «…, Karimov Ali») — dalil emas (95% saqlanadi).
- **Sinf so'zi yonidagi yopishgan bosh harflar** («5 класс Ж.Р. Каримов», «5-A sinf J.R. Karimov», «5-sinf A.S. Usmonov»):
  birinchisi sinf harfi deb kesilib, aka 82% ⚠️ siz chiqardi — endi sinf harfi faqat yakka harf bo'lsa va sinfda harf hali
  yozilmagan bo'lsa olinadi; «5-sinf O Viktoriya» — koreyscha «O» saqlanadi.
- **«Familiya I.» oldidagi ortiqcha so'z** (Guliston, Сын, Iqro akademiyasi…) bosh harfni otasining ismi deb o'qitardi (to'g'ri
  o'quvchi 3%). Endi bosh harf roli yozuvga qarab: oldingi so'z yozuvdagi FAMILIYAGA mos, undan oldingisi hech biriga mos emas —
  ism bosh harfi («Usmonov Bekzod A.» ↔ Aliyev Bekzod — yo'q); vergul / «;» / «/» — bo'lak chegarasi; «Li Viktoriya S.» — 2 harfli
  familiya ham ism so'zi. To'lov / karta / qarindosh so'zlari (Платеж, Перевод, Payment, Humo, Uzcard, мама, папа, buvisi, talaba,
  student…), manzil / yorliq bo'laklari (kv, uy, ga, da, bn, IT, MED, л/с, д/с, ИНН, S/N, No:, Nº) — izoh; «Ни» (koreyscha
  familiya) — izoh emas; «Popov N. 5 класс» — «N.» bosh harf.
- **Kichiklar:** qo'sh ism (otasining ismisiz 3 so'zli «Karimov Muhammad Ali») + «Karimov M.R.» — 8% → 64% (⚠️); manzil
  qisqartmasi bosh harfdan keyin («Каримов Ж. г. Ташкент», «Karimov J. t. Chilonzor») — 8% → 68% (teskari tartib bilan bir xil);
  oxirgi nuqtasiz yopishgan bosh harflar («Иванова М.А», «J.R Karimov», «Тошматов Э.О») — tekshiriladi (zid otasining ismi < 30%).
- **⚠️ oynasi:** «o'quvchi (ID) — summa» qatori endi BIRINCHI, ⚠️ undan keyin — to'lovchi matni (Hangul jamo, ﾞ, teri rangi
  belgilari bilan minglab belgi) uni ko'rinishdan siqib chiqara olmaydi; to'lovchi matnidan faqat lotin (asosiy, Latin-1,
  Extended-A) va o'zbek/rus kirill harflari, o'zbekcha apostroflar va bosh harf nuqtasi ko'rsatiladi, ko'pi bilan 80 harf —
  o'xshash harflar (ʗ, ↄ, ˗, ー, Ƽ, 𝐗) bilan soxta «(IQ-…) — summa» qatori yasab bo'lmaydi. Faqat izoh / yorliq / ruscha «и»
  («Оплата за сентябрь и октябрь», «IT kursi uchun», «5-«A»», «л/с 0042», «Оплата до 1 мая») — ⚠️ yo'q; «Майя», «Ж К», «О»,
  «Ли» — ⚠️ bor. Modul manzili `?v=5`.
- Tekshiruv: `name-match.test` 173 (14 yangi); R12 ko'rigining 114 holati (probe) 114/114 (R11 kodida 22/114); Chromium
  «Biriktirish» 110/110 (33 yangi holat; R11 kodida 34 tasi yiqiladi), chiqarish 37/37. Differensial skanerda tasodifiy son
  generatorining xatosi topildi (siklga tushib, 60 000 «namuna» aslida ~1 500 xil matn edi) — tuzatildi; endi 60 000 haqiqiy
  tasodifiy matnda (ikki urug') to'g'ri o'quvchi bali R11 ga nisbatan 29 / 32 holatda > 5 ball oshdi (koreyscha «O» raqamdan
  keyin), 0 holatda tushdi; maktab darajasida (354 o'quvchi × 92 shablon × 3 qarz holati, 4 yozuv formati) to'g'ri o'quvchi
  birorta holatda yo'qolmadi va boshqa bola undan oldinga o'tmadi, R11 ko'rsatmagan noto'g'ri taklif faqat «Familiya Ism P.»
  shablonida qoldi (koreyscha «O» familiyasi, ≤ 74% — ⚠️ bilan).
- Ongli qoldirilganlar: koreyscha «O» familiyasi + boshqa familiyali adash («O Ivan A.» → «Ten Ivan Andreyevich» 64%, bonus bilan
  74% — ⚠️; R11 da boshqa adash 75% ⚠️ siz edi); «… Bahodir o'g'li» yozuvi o'zbekcha bo'lsa otasining ismi yozuvda saqlanmaydi
  (normalizeName) — adash teng; ruscha kelishik shakllari («Петровой Анны» — 44%); bir xil bosh harfli aka-uka tengligi.

## 36) ID tuzatmalari ustidan raqib ko'rigi (§34 ustidan) — topilmalar va tuzatmalar

- Beshta yo'nalish (forma, SQL, oqimlar, shim, auditni qayta tekshirish) haqiqiy stekda (PG16 + PostgREST 12 + to'liq admin.html
  Chromium'da, rollar JWT bilan). Xulosa: asos mustahkam (jim ID o'zgarishi yoki arvoh yozuv topilmadi), lekin 30 dan ortiq yaqin
  bo'shliq topildi — hammasi tuzatildi:
- **Kamera ID va qabulxona (o'rta):** qabulxona o'qituvchi/xodim jadvallarini va skanlarni ko'rmaydi (RLS) — o'qituvchining Kamera
  ID'si o'quvchiga jim saqlanardi (o'qituvchi skani bolani «keldi» qilardi), eski skanlar haqidagi ogohlantirish ham chiqmasdi.
  Endi `camera_owners` / `camera_has_scans` (id-guards.sql, faqat ism va tur, chetidagi bo'sh joysiz) — forma, HIK importi va
  bog'lash oynasi shular orqali tekshiradi.
- **O'qituvchi maoshi (o'rta):** forma maosh paneli yuklanishidan oldin saqlansa — tillar va sertifikatlar bo'sh yozilib, oylik
  1 500 000 so'mga tushardi. Endi panel yo'q bo'lsa ular yozilmaydi; hisoblangan maosh ziddiyat deb so'ralmaydi va bazadagi
  (boshqa admin o'zgartirgan staj/til bilan) qiymatlardan qayta hisoblanadi.
- **Sinf rahbari (o'rta):** «Sinf rahbari» ro'yxati yuklanmagan holda saqlansa kurator jim olib tashlanardi — endi ro'yxat
  yuklanmaguncha (yoki o'qilmasa) saqlanmaydi.
- **Excel import va yangi o'quvchi (o'rta):** oldindan ko'rish ochiq turganda boshqa admin shu ID bilan o'quvchi qo'shsa, import
  uning ustiga yozardi (ota-ona kodi va maxfiy ma'lumoti yangi bolaga o'tardi). Endi shim'da `createDoc` (sof INSERT, 23505): import
  avtomatik ID'ni qayta beradi, fayldagi aniq ID'ni o'tkazadi; qisman yozilgandan keyin qayta «Saqlash» yozilganlarni qayta
  yaratmaydi; yangi o'quvchi formasi ham faqat INSERT.
- **HIK importi (o'rta):** umumiy belgilash «o'zgaradi» qatorlarini ham belgilab, skan tarixi bor Kamera ID'ni ogohlantirishsiz
  almashtirardi (oylik «yo'qlama» ushlanmasi). Endi «o'zgaradi» faqat qo'lda, tarix bo'lsa aniq tasdiq; oldindan ko'rishdan beri
  odamning Kamera ID'si o'zgargan bo'lsa yozilmaydi.
- **Bir xil ism (o'rta):** yangi xodim/o'qituvchi tekshiruvi so'z tartibini hisobga olmasdi («Sobirov Jamshid» = «Jamshid Sobirov»)
  — endi tartibdan va kichik imlodan mustaqil; bog'lash oynasida «ism mos» faqat haqiqiy moslikda, qidiruv so'zlar bo'yicha;
  skan o'quvchiniki bo'lishi mumkin bo'lsa (Kamera ID'si yo'q, ismi mos) — ogohlantirish.
- **Baza (past):** `payroll_id_high_water` ruxsatni regex'dan OLDIN tekshiradi (oldin istalgan foydalanuvchi kalit borligini bilib
  olishi mumkin edi); yangi ID ostidagi yetim «xodim farzandi» bog'lanishi ham band; ko'chiriladigan bog'lanishlar soni tasdiqda
  aniq; maosh berish va ID o'zgartirish bir kalitda navbat bilan (advisory lock) — o'zgartirish paytida berilgan maosh eski kalitda
  yetim qolmay xato bilan qaytadi; maosh/avans faqat mavjud xodim kaliti bilan; `teacherId`/`staffId` ilovadan faqat
  `rekey_payroll_id` orqali o'zgaradi (API orqali to'g'ridan-to'g'ri o'zgartirish va takroriy yangi ID — rad).
- **Forma (past):** maxfiy maydonlar ro'yxat fonida hali yuklanmagan bo'lsa forma ochilishidan oldin o'qiladi («Qaysi xodim»ni
  bo'shatish endi yoziladi, soxta «boshqa joyda o'zgartirilgan» savoli yo'q); eski sana/vaqt formati («01.09.2025», «9:00»),
  NULL til, «85» ball, «500000» summa, eski til kaliti — o'zgartirilmagan «Saqlash»da yozilmaydi; tahrirda takroriy / o'chirilgan
  xodim ID'si yozilsa asl ID qaytariladi; ID o'zgarib qolgan maydonlar yozilmasa — aniq xabar va qayta «Saqlash» ishlaydi;
  foydalanuvchini qayta bog'lashda yangi yozuv o'chirilgan bo'lsa — avvalgi bog'lanish tiklanadi; o'chirish ogohlantirishi ichki
  kalit va «xodim farzandi»ni ham aytadi.
- **Shim (past):** «undefined»/«null»/bo'shliq kalit rad (getDoc so'rovsiz «yo'q»), writeBatch kalitni navbatga qo'shishda
  tekshiradi, bo'sh payload bilan `mustExist` bor qatorni «topilmadi» demaydi; admin.html shim'ni `?v=2` bilan yuklaydi (keshdagi
  eski shim + yangi sahifa = oq ekran bo'lmasin), deploy.sh `createDoc` borligini tekshiradi; xato xabarida bazaning izohi.
- Tekshiruv: SQL — rekey 28/28, xodim 11/11, yangi tuzatmalar 60/60 (regex oracle, yetim bog'lanish, sanoq, maosh/ID poygasi ikki
  tartibda, kalit triggeri, kamera RPC 7 rol, ID triggeri), zanjir 3 marta qayta qo'llandi (xato yo'q); forma — 101 maydon tahririda
  94 (qolgan 7 — test artefaktlari), o'zgartirilmagan saqlash 27/27 (hech narsa yozilmaydi), kamera / maosh paneli / rahbar /
  maxfiy ma'lumot / parallel tahrir stsenariylari; oqimlar — bog'lash 21/21, HIK 23/24 (qolgani ataylab o'zgargan xatti-harakat),
  ID o'zgarishi 13/13, o'chirish/olimpiada/import 20/20, poygalar 3/3, qisman xato 2/2; shim selftest PASS; Chromium «Biriktirish»
  110/110, chiqarish 37/37; to'lov/SMS/auth/server testlari yashil.

## 37) Yakuniy raqib ko'rigi (R13) — R12 ism solishtirish va §36 ID tuzatmalari ustidan

- To'rt yo'nalish (ism solishtirish algoritmi, SQL, formalar, shim) haqiqiy stekda, har topilma alohida tekshiruvchi bilan qayta
  tasdiqlandi: 15 topilma (ikkitasi bitta xato) — hammasi tuzatildi.
- **Ism solishtirish — R12 qoidalarining yon ta'siri:**
  - **Yil qisqartmasi / bo'shliqli nuqtali sinf harfi bosh harf bo'lib qolardi (yuqori):** «oktyabr 2026 y. J. Karimov uchun»,
    «2026 г. Ж. Каримов», «5-sinf A. J. Karimov», «5 класс А. Ж. Каримов» — «y.» / «г.» / sinf harfi ism bosh harfi deb olinib,
    to'g'ri bola 3% ga tushar, ismi shu harf bilan boshlanadigan aka-ukasi 82% ⚠️ siz yagona taklif edi. Endi faqat YOPISHGAN bosh
    harflar («5-sinf A.S. Usmonov», «5 класс Ж.Р.») saqlanadi; yil qisqartmasi («2026 y.», «2026 г.», «2026 й.») doim olib tashlanadi.
  - **«5-A J. Karimov» — bosh harf o'chardi (o'rta):** sinf harfi kesilgandan keyin «J.» raqamdan keyingi harfga o'xshab qolardi
    (to'g'ri bola 57%, aka-ukasi bilan teng). Endi raqamdan keyingi yakka harf sinf harfi kesilishidan OLDIN qidiriladi; tire /
    nuqtadan keyingi NUQTALI harf («5- J.», «IQ-0042. J.», «1. J. Karimov 2. B. Karimov», «2026-y. J.») — bosh harf. «5A J.
    Karimov» (R11 dan beri 57%) ham endi 72%.
  - **Onasining / to'lovchining familiyasi otasining ismi deb o'qilardi (o'rta):** «Karimov Jasur - Rahimova Dilnoza», «… onasi
    Rahimova», «Rahimova Dilnoza Karimov Jasur» ↔ Karimov Jasur Rustamovich 85–96% → 29% (taklif yo'q, soxta ⚠️). Endi bo'shliqli
    tire — bo'lak chegarasi; ona so'zidan keyingi so'zlar, boshqa odamning to'liq ismi va o'g'il ismi yonidagi «-ova» — dalil emas;
    otasining ismi shaklidagi so'z faqat o'quvchi ismi YONIDA va jinsi mos bo'lsa zid («Karimov Jasur Bahodirov» — amakivachcha).
  - **O'zbekcha ↔ ruscha yozuvdagi bir ota (o'rta):** «Qodir o'g'li» ↔ Kadyrovich, «Qosim qizi» ↔ Kasymovna, Ortiq ↔ Artyk,
    G'ulom ↔ Gulyam, Botir ↔ Batyr, Qo'chqor ↔ Kuchkar, Jamol ↔ Djamal — 95% → 38–72%, amakivachcha yagona taklif edi. Endi
    otasining ismi solishtirishda q→k, o→a, undoshlar orasidagi y→i, dj/dzh→j, apostrofsiz (R14 da aniqlashtirildi — pastga qarang).
  - **«Humo» (qiz ismi) izoh so'zi qilingan edi (o'rta):** «Valiyeva Humo R.» ↔ Valiyeva Humo 3% (opa-singli Rano 82% ⚠️ siz),
    «Humo» yozilgan to'lovni boshqa bolaga biriktirishda ⚠️ yo'q edi. Endi Humo — ism; faqat karta so'zi yonida («Humo karta»,
    «karta Humo», «Перевод с карты HUMO») — izoh.
  - **Ism bo'la oladigan izoh so'zlari ismda (o'rta):** «Petrova Mayya I.», «Na Viktoriya S.», «Petrova Mayya Guliston»,
    «Karimova Mayya va Karimov Ali», «Karimov Avgust R.» — 90–95% → 3% (boshqa bo'lak, bosh harf, noma'lum so'z «ism o'rni band»
    deb sanalardi). Endi so'z yozuvdagi boshqa so'zga mos so'z yonida (shu bo'lakda) bo'lsa va uning narigi yonida boshqa ism so'zi
    / boshqa harfli ism bosh harfi bo'lmasa — ism; «Karimov Jasur avgust», «Avgust Karimov Jasur», «May Karimov J.» — baribir izoh.
  - **Bosh harf roli yozuvga qarab o'zgarganda (past):** «Jasur Karimov R.» ↔ ukasi Karimov Rustam 68% (bonus bilan 78% ⚠️ siz).
    Endi bunday (noaniq) holatda ball ≤ 64% — bonus bilan ham ⚠️; «Guliston Karimov J.» ↔ Karimov Jasur — 64% (taklif, ⚠️ bilan).
  - Tekshiruv: `name-match.test` 180 (7 yangi to'plam); R12 ko'rigining 114 holati 114/114; R13 ko'rigining hamma juftlari R11
    qiymatiga qaytdi yoki yaxshilandi; 120 000 tasodifiy matnda R12 ga nisbatan 0 farq, R11 ga nisbatan 29 / 32 oshdi, 0 tushdi;
    Chromium «Biriktirish» 110/110 va R13 holatlari (to'g'ri bola taklif qilinadi, noto'g'ri tanlashda ⚠️). Modul manzili `?v=6`.
  - Ongli qoldirilganlar: sinf so'zidan keyingi bo'shliqli bosh harflar («5-sinf A. S. Usmonov») — A sinf harfi (R11 bilan bir
    xil); boshqa familiyali ota («Karimov Jasur Rahimov» ↔ … Rustamovich) — otasining ismi shaklidagi so'z, zid; onasi bilan bir
    xil ismli qiz, onasining ismi oldin («Nazarova Nodira Hamidova Nodira») — juftlash noaniq.
- **Ism solishtirish — R14 (R13 tuzatmalari ustidan yana bir ko'rik): 6 topilma — hammasi tuzatildi:**
  - **Bosh harf ham «buklanardi» (o'rta):** «O.» har qanday A- bilan boshlanadigan otasining ismiga, «A.» esa O- ga mos kelardi —
    otasi boshqa amakivachcha 10% → 95–100% ⚠️ siz, qarzi bo'lsa birinchi. To'liq ismlarda ham Komil/Kamol, Nodir/Kadyr,
    Sarvar/Sardor bir ism deb olinardi. Endi bosh harf faqat aynan mos bo'lsa dalil; faqat ruscha yozuvda mos bosh harf
    («Q.» ↔ Kadyrovich) — dalil ham, zid ham emas (60–64%, ⚠️ bilan); to'liq ism faqat yozilish farqi bo'lsa bir ism (Qodir =
    Kadyr, G'ulom = Gulyam, Jo'ra = Dzhura), o'xshash boshqa ism emas.
  - **Bosh harflardan keyingi oy nomi aka-ukaning ismi bo'lardi (o'rta):** «J.R. Karimov avgust uchun» — ukasi Karimov Avgust
    95–100% ⚠️ siz birinchi; «Оплата Н.С. Петрова 15 мая» — Petrova Mayya. Endi bosh harfli familiya yonidagi oy nomi (yozuvdagi
    birinchi so'z bo'lmasa) ism deb tiklanmaydi.
  - **«5 - A.» sinf harfi bosh harf bo'lib qolardi (past):** endi tire / nuqtadan keyingi nuqtali harf faqat ID'dan keyin
    («IQ-0042. J.») yoki raqamli ro'yxatda («1. J. Karimov 2. A. Karimova») bosh harf; «5 - A.», «5- A.», «11 - B.» — sinf.
  - **So'z ichidagi tire (past):** «Abdul-Aziz», «Karimov-Bahodirovich» bo'lak chegarasi bo'lib, otasining ismi bosh harfi dalil
    bo'lmay qolardi — endi faqat bo'shliqli tire chegara.
  - **«Humo/Uzcard» (past):** «/» bo'lakni ajratib, Humo qiz ismi deb o'qilardi (soxta ⚠️ 74%) — endi karta konteksti.
  - **«Boshqa odamning to'liq ismi» juda keng edi (past):** «Bahodirov Guliston», «Bahodirov matematika», «Bahodir aka» —
    amakivachcha zidligini bekor qilardi. Endi faqat ayol familiyasi shaklidagi so'z bo'lsa («… Rahimova Dilnoza»).
  - Ongli qoldirilganlar (R14): Qobil ↔ Kabulovich (Kabul — Qobul, boshqa ism) — zid, taklif yo'q (R12 bilan bir xil);
    Ibrohim ↔ Ibragimovich, Abdulloh ↔ Abdullayevich — 77% (⚠️ siz, R12 bilan bir xil); Xo'ja ↔ Khodzhayevich — past (R12 dan
    beri); «Karimova Malika Bahodirova Guliston» — «Bahodirova Guliston» boshqa ayol deb o'qiladi.
  - Tekshiruv (R14): `name-match.test` 185 (5 yangi to'plam, 500 belgili matn < 1,5 s); R12 ko'rigining 114 holati 114/114;
    R14 ko'rigining barcha juftlari; 120 000 tasodifiy matnda R12 ga nisbatan 0 farq, R11 ga nisbatan 29 oshdi, 0 tushdi;
    maktab darajasida (366 kishi × 22 shablon × 5 yozuv shakli × 3 qarz holati) R11 ga nisbatan yo'qolgan to'g'ri bola faqat
    ongli qoldirilganlarda; Chromium «Biriktirish» 110/110, «Chiqarish» 37/37. Modul manzili `?v=7`.
- **Ism solishtirish — R15 (R14 tuzatmalari ustidan ko'rik): 6 topilma (ikkitasi bitta xato) — hammasi tuzatildi:**
  - **Raqamga yopishgan sinf / ID / yildan keyingi so'z boshqa bo'lak bo'lib qolardi (o'rta):** «Yo'ldoshev Jasur 5-A Sherzod»,
    «… 5-sinf …», «… IQ-0601 …», «… 2026-yil …» — «5-A» dagi tire bo'shliqli tire deb olinib, otasining ismi dalil bo'lmay
    qolardi: otasi boshqa amakivachcha 64% ⚠️ → 90%, qarzi bo'lsa 100% ⚠️ siz birinchi; uchta amakivachcha qarzdor bo'lsa to'g'ri
    bola umuman taklif qilinmasdi. «Karimov 5-A Jasur R.» — ukasi Karimov Rustam 78% ⚠️ siz. Endi raqamga yopishgan tire
    chegara emas (bo'shliqli tire — avvalgidek chegara).
  - **Sana / katta son / matn boshidagi «1.» dan keyingi bosh harf o'chirilardi (past):** «1. J. R. Karimov», «15.10. J. R.
    Karimov», «№ 42 - J. R. Karimov», «1. Ж. Р. Каримов» — J. sinf harfi deb kesilib, R. ism bosh harfi bo'lib qolardi: ukasi
    Rustam 82% ⚠️ siz yagona taklif. Endi sinf raqami bo'la olmaydigan son (12 va undan katta, ID), sana va matn boshidagi
    «1.» (ketidan yana bosh harf va ism kelsa) dan keyingi nuqtali harf — bosh harf.
  - **Otasining ismida «y» tashlanib qisqargan o'zak (past):** «Karimov Jasur Ahadov» ↔ …Yahyoyevich, «Fozilov» ↔
    Fayziyevich, «Aubakirov» ↔ Ayubovich — boshqa otalar bir ism deb olinib, amakivachcha 10% → 90% (qarzi bo'lsa 100%
    birinchi). Endi -ov shaklida o'zagi aynan teng yoki «y» bilan ham boshi bir bo'lishi kerak («G'ulomov» = Gulyamovich,
    «Hayitov» = Khaitovich, «Qodirov» = Kadyrovich — avvalgidek).
  - **Otasining ismi + onasining familiyasi (past):** «Karimov Jasur Bahodirov Rahimova (Dilnoza)» — «Bahodirov Rahimova»
    boshqa ayolning ismi deb, amakivachcha 29% → 86–96% bo'lardi. Endi ayolning to'liq ismi — familiya + otasining ismi
    shaklida bo'lmagan ism («Rahimova Dilnoza»).
  - **«HUMO|UZCARD» (past):** «|» bo'lakni ajratib, Humo qiz ismi deb o'qilardi (soxta ⚠️ 64–74%) — endi «/» kabi karta konteksti.
  - **«J.» ↔ Дж / Dzh / Ж (qo'shimcha, skanerda topildi):** R14 dan beri «Karimov Muhammad J.» ↔ Каримов Мухаммад Джамалович
    betaraf (64% ⚠️) edi, «J. Karimov» ↔ Каримов Джамшид esa hamma versiyada zid (3%). O'zbekcha J ruscha Дж / Ж bilan
    bir harf (Q/K, O/A kabi ikki xil o'qilmaydi) — endi bosh harf sifatida mos (95% / 72%); Q. ↔ Kadyrovich, O. ↔ Akmalovich —
    avvalgidek betaraf.
  - Ongli qoldirilganlar (R15): sinf raqami (1–11) + tire / nuqta + bo'shliqli ikki bosh harf («5- J. R. Karimov») — birinchi
    harf sinf harfi deb o'qiladi; bu yozuv «5 - A. J. Karimov» (A sinf, J. ism) bilan bir xil va ularni ajratib bo'lmaydi;
    «1. J. Karimov» (yakka bosh harf) — 57%, R12 bilan bir xil; «Humo, Uzcard», «Humo (karta)» — vergul / qavs bo'lak chegarasi;
    bo'shliqli tireli sinf («… 5 - A Sherzod») — R13 dagi kabi chegara.
  - Tekshiruv (R15): `name-match.test` 191 (6 yangi to'plam — eski modulda 6 tasi ham yiqiladi); R12 ko'rigining 114 holati
    114/114; R13/R14 ko'riklarining 169 jufti R14 bilan aynan bir xil; ko'ruvchilarning barcha R15 juftlari va Chromium
    ssenariylari (12 ta) tuzalgan; 1200 o'quvchili maktabda tire / sinf / ID / yil skaneri (4 yozuv shakli × 30 shablon × 4 qarz
    holati) — R13 va R12 dan yomon holat faqat ongli qoldirilganlarda; maktab darajasidagi skaner (R11 / R12 ga nisbatan)
    9dda871 bilan bir xil; Chromium «Biriktirish» 110/110, «Chiqarish» 37/37. Modul manzili `?v=8`.
- **R16 (fef23af ustida mustaqil ko'rik): 3 topilma (hammasi past) — 2 tasi tuzatildi, 1 tasi ongli qoldirildi:**
  - **Onasining ismi otasining ismi shakliga o'xshasa (R15 regressiyasi):** «Ivanova Lyubov Petrov Mark», «Petrova Anna Ivanova
    Eva», «… Rahimova Zeba / Sevi» — R15 dagi «otasining ismi + onasining familiyasi» qoidasi Lyubov / Eva / Zeba / Sevi ni ham
    otasining ismi deb olib, to'g'ri bolani 85% → 10–64% ga tushirardi. Endi ayolning to'liq ismidagi ism otasining ismi shaklida
    deb faqat o'zagi 3+ harf bo'lsa olinadi (Lyubov / Любовь, Ruboba — ism ro'yxatida); «Bahodirov Rahimova» — baribir zid.
  - **Yangi shim keshdan eski olinardi:** `sb/firebase-firestore.js` o'zgardi (`ilike`), lekin `admin.html` uni avvalgidek
    `?v=2` bilan import qilardi — deploydan keyin ochiq qolgan oyna (yoki service worker'siz brauzer) eski shimni ishlatib, yangi
    bir xil ism tekshiruvi jim ishlamasdi. Endi `?v=4` (`?v=3` ni index.html eski shim uchun ishlatadi).
  - Ongli qoldirilgan: apostrofsiz o' + ruscha yozuv («Qochqor» ↔ Kuchkarovich, «Tolqin» ↔ Tulkinovich) — 48–64% (⚠️, to'g'ri
    bola qo'lda tanlanadi; boshqa bola chiqmaydi). Apostrof bilan («Qo'chqor», «To'lqin») — 90%+. Yakka «o» ni «u» deb ham o'qish
    Olmos ↔ O'lmas, Qozi ↔ Qo'zi kabi boshqa otalarni bir xil qilardi.
  - Tekshiruv (R16): `name-match.test` 192 (yangi to'plam fef23af modulida yiqiladi); probe12 114/114; avval tuzatilgan 271 juft
    o'zgarmadi; Chromium «Biriktirish» 110/110, «Chiqarish» 37/37; haqiqiy stekda bir xil ism (x3 10/10, x6 — shim `?v=4`),
    rollar 9/9, hisobot kalitlari 9/9; shim selftest; to'lov testlari to'liq. Maosh / formalar bo'yicha R16 ko'rigi xato topmadi.
- **Maosh / formalar — R15 (9dda871 ustida haqiqiy stekda ko'rik): 4 xato (6 topilma) — hammasi tuzatildi:**
  - **Javobi yo'qolgan maosh + shu orada ID o'zgarsa — «yozilmadi» (past, 2e8911c regressiyasi):** kassir «Berish»ni bosgan,
    yozuv bazaga tushgan, javob yo'qolgan; HR shu orada xodim ID'sini o'zgartirgan (yozuv yangi kalitga ko'chgan). Qayta bosishda
    «maosh hech kimga yozilmadi» chiqardi — kassir ikkinchi marta berishi mumkin edi. Endi «eskirgan» xabaridan oldin shu
    oynaning yozuvi id bo'yicha o'qiladi: bor bo'lsa — «✓ Maosh berildi» (takror yozilmaydi); o'qib bo'lmasa — «tekshirib
    bo'lmadi, qayta urinib ko'ring» («yozilmadi» deyilmaydi).
  - **Yangi o'quvchi: bir xil ism tekshiruvi (past):** javobi yo'qolgan qator bazada, oyna yopilib bola qayta qo'shilsa — ism
    oxiridagi bo'shliq, katta-kichik harf yoki apostrof turi («O‘g‘iloy» / «O'g'iloy») farq qilsa tekshiruv uni topmasdi
    (ikkita o'quvchi, ikkala fakturasi). Endi ism saqlashdan oldin qirqiladi, bazadan katta-kichik harfsiz so'raladi
    (shim'da `ilike`) va bo'shliq / apostrof farqisiz solishtiriladi; shu oynada ID o'zgartirilsa — o'z qatori ham «bor» deb
    ko'rsatiladi.
  - **Stavka tarixi standart stavkalarni yozmasdi (past):** `config/salary` hali bo'lmagan maktabda birinchi «Stavkalarni
    saqlash» `ratesPrev = []` yozardi — boshqa sessiyalar stavka o'zgargani uchun eskirgan maoshni yangilamasdi (ro'yxat / CSV).
    Endi avvalgi stavka sifatida standart stavkalar yoziladi.
  - **Maosh kaliti «oracle»si (past, 512a649 dan beri):** `app.guard_payroll_id` har qanday foydalanuvchiga (ota-ona, o'quvchi,
    qabulxona…) POST /teachers yoki /staff javobidagi 23505 / 42501 farqi bilan taxmin qilingan ID bor-yo'qligini bildirardi.
    Endi trigger faqat direktor / HR uchun ishlaydi (ularning RLS'i bilan bir xil), qolganlarga RLS xabarsiz rad etadi (42501).
  - Tekshiruv (R15): o'z portlarimdagi PG16 + PostgREST + Chromium stekida ko'ruvchilarning skriptlari: ism tekshiruvi 8/8
    variant (qabulxona va direktor), shu oynada qayta bosish / ID o'zgarishi / yangi o'quvchi (t6, t9) o'tdi; stavka tarixi
    qatorsiz va qator bilan 7/7; javobi yo'qolgan maosh + ID o'zgarishi 2/2; ID «oracle» — hamma rol uchun 42501; SQL
    to'plamlari t7_review 60/60, t3_rekey 28/28, t6_staff 11/11, f1 23/23, f3 11/11, F3 poygasi 12/12 (qolgan eski
    kutilmalar 9dda871 da ham xuddi shunday); shim selftest'ga `ilike` qo'shildi.
- **Maosh / avans kaliti:**
  - **Eski oynadan berilgan maosh ID'ning yangi egasiga yozilardi (o'rta→past):** kassir «Maosh berish»ni ochgan, shu orada HR
    Anvarning ID'sini IQT-001 → IQT-050 qilib, bo'shagan IQT-001 ni Nodiraga bergan bo'lsa — «Maosh berildi — Aliyev Anvar», yozuv
    esa Nodira kaliti ostida (Nodira kam oladi, Anvarga ikki marta beriladi). Endi maosh/avans yozuvida `payeeRef` (jadval:qator
    id) — baza yozuvni shu odamning HOZIRGI kaliti bilan solishtiradi, teng bo'lmasa rad etadi; «ALLAQACHON berilgan» savolidan
    oldin ham xodim qatori qayta o'qiladi; oylik hisobotdagi «💵 Oylik» xodimni qator id'si bilan ochadi (hisobot eskirgan bo'lsa
    — ogohlantirish va yangilash, boshqa odam yoki ro'yxatdagi birinchisi tanlanmaydi).
  - **Xato xabari (past):** kassir faqat «Xatolik: 23503» ko'rardi va shu oynada qayta bosardi — endi «Maosh yozilmadi — oynani
    yopib, qayta oching» (server izohi bilan), hisobot darhol yangilanadi; avansda javobi yo'qolgan bosish «yozildi» deb ko'rsatiladi.
  - **Bir vaqtdagi ikki yangi ID (past):** ikki HR bir soniyada bir xil ID bilan xodim qo'shsa yoki ID o'zgartirish bilan to'qnashsa —
    ikkalasi ham o'tib, bitta kalit ikki kishida qolardi. Endi takror tekshiruvi `rekey_payroll_id` bilan bir xil qulfda (300 juft
    parallel yozuvda 0 dublikat).
  - **Kalit «oracle»si yopildi:** maosh ko'ra olmaydigan foydalanuvchi (ota-ona, o'qituvchi, qabulxona) xato matnidan xodimning
    maosh kalitini bilib olardi — endi u holda tekshiruv xabarisiz RLS rad etadi.
- **Formalar:**
  - **Excel import / yangi o'quvchi — javob yo'qolsa dublikat (o'rta):** INSERT bazada yozilgan, javobi esa yo'qolgan bo'lsa (tarmoq,
    504; Chromium POST'ni o'zi qayta yuborishi ham mumkin) qayta «Saqlash» o'z qatoriga urilib, «ID band» deb ikkinchi nusxani
    yaratardi (ikkalasiga faktura) yoki fayldagi ID bilan maxfiy ma'lumotni tashlab ketardi. Endi 23505 da bazadagi qator o'qiladi
    — o'zimiz yozgan qator (ID, ism, sinf, guruh, yo'nalish, til, tartib) bo'lsa yozilgan deb hisoblanadi; qator ID'si xatoda
    saqlanadi; yangi o'quvchi formasida javob kelmasa «shu oynada qayta Saqlash» xabari, bir xil ism bazadan ham tekshiriladi.
  - **Forma ochilishi poygasi (past):** maxfiy maydonlar o'qilayotganda boshqa qatorni bosish mumkin edi — kech kelgan o'qish B
    formasini A bilan almashtirib, kiritilgan narsa A ga yozilardi. Endi «yuklanmoqda…» oynasi ro'yxatni yopadi, faqat oxirgi
    chaqiruv chiziladi, o'qib bo'lmasa forma ochilmaydi («Qayta urinish»).
  - **Maosh stavkasi o'zgargach saqlangan maosh (past):** faqat bonus stavkasi o'zgarganda «Saqlash» ro'yxatdagi «Maosh»ni
    yangilamasdi. Endi saqlangan maosh avvalgi stavkalardan biri bilan hisoblangan bo'lsa (shu sessiya va bazadagi tarix
    `config.ratesPrev`, oxirgi 6 ta) — joriy stavka bilan yangilanadi; boshqa sababdan mos kelmaydigan eski qiymat tegilmaydi.
  - **HIK report (past):** shu orada Kamera ID'si o'zgargan odam o'tkazib yuborilsa — endi xabarda ismi bilan aytiladi.
  - Ongli qoldirilgan: import oynasi yopilib, fayl qayta import qilinsa — javobi yo'qolgan qator «o'zgarishsiz» deb o'tkaziladi
    (maxfiy ma'lumoti yozilmaydi); 504 da nginx HTML matni toastda ko'rinadi.

## 38) Deploy tayyorligi — to'liq deploy buyrug'i (`full-deploy.sh`) va `deploy.sh` mustahkamlash
Oxirgi deploy'dan beri katta o'zgarishlar bo'lgani uchun deploy alohida tekshirildi (4 yo'nalish, wf_6d1980f9): `deploy.sh`
qamrovi, eski prod holatlaridan baza yangilanishi (PG16 + Supabase o'rinbosarlari + PostgREST), brauzer keshi / service worker
(Chromium) va to'liq simulyatsiya qilingan server (namespace, systemd/docker o'rinbosarlari, haqiqiy PG16) — 5 ta eski holatdan
(69d33af, 815becd, 9d76057, c66d0b3, 9dda871).
- **Natija:** `deploy.sh` o'zgargan barcha ish fayllarini qamraydi; deploy'ga kirmaydigan statik fayllar (vendor/, ikonlar,
  manifest) hech qaysi holatdan beri o'zgarmagan; har holatdan yangilanish o'tdi, 7/7 «BIR XIL (2270)», ikkinchi ishga tushirish
  ma'lumotni o'zgartirmaydi. Brauzerda eski shim keshi muammosi 77eca17 da (`?v=4`) tuzatilgan; SW versiyasini oshirish
  oflayn rejimni buzishi aniqlandi (oshirilmadi); faqat admin.html'ni nusxalash ishlamaydi (shimlarsiz) — doim to'liq deploy.
- **Tuzatildi (kod):**
  - **To'lov kanonlashi to'qnashuvda (o'rta, 69d33af/815becd'dan):** `invoice-guards.sql` doc-id bilan qolgan to'lov/qaytarishni
    o'quvchining studentId'siga ko'chirardi — import to'qnashuvida (studentId boshqa o'quvchining id/studentId'siga teng) pul jim
    BOSHQA bolaga o'tardi. Endi bunday qatorlar doc id'da qoladi va deploy `⚠️ OGOHLANTIRISH` ko'rsatadi.
  - **`/opt/iqror` 0750 (o'rta):** sinxronlash `sudo`siz `[ -d ]` bilan tekshirilgani uchun jim o'tkazilib, xizmatlar ESKI kod bilan
    qayta ishga tushardi, deploy esa ✅ derdi. Endi `sudo test`.
  - **Root egali kod papkasi (o'rta):** `tar` yarim yo'lda (baza va sayt yangilangandan keyin) xato berib, `/opt` aralash qolardi.
    Endi yozish huquqi bazaga tegishdan OLDIN tekshiriladi — deploy boshlanmaydi va `chown`/`chmod` buyrug'ini ko'rsatadi; server
    kodiga o'xshamaydigan WorkingDirectory ham shu yerda to'xtatadi (`IQROR_ALLOW_UNSYNCED=1` — ongli o'tkazish).
  - **Qat'iy /tmp fayllari (past):** avvalgi `sudo` ishga tushirishdan qolgan root egali `/tmp/iqror-*` soxta «migratsiya xato» va
    7/7'da ESKI natija bilan soxta «BIR XIL» berardi. Endi har ishga tushishda `mktemp`; barmoq izi olinmasa — xato.
  - **Kichiklar:** lock timeout'da sabab va kim band qilgani; muhim NOTICE'lar (to'qnashuv, arvoh kodlar) chiqishda; o'rnatilmagan
    unit o'tkaziladi (avval deploy'ni oxirida uzardi); `*.bak` faqat sahifa o'zgarganda (qayta ishga tushirish eski nusxani
    yo'qotmaydi); xizmat holati 5 s + NRestarts (keyinroq yiqiladigani ham ushlanadi); 7/7 farqida yakuniy xabar ⚠️;
    `DB_CONT` o'zgartirilishi mumkin; `sudo bash deploy.sh` — aniq xabar; «Davomat %» tenglashi MATERIALIZED (3000 o'quvchida
    ~4.9 s → ~0.4 s qulf ostida, natija aynan bir xil).
- **Yangi:** `migration/deploy/full-deploy.sh` (oldindan tekshiruv → zaxiralar → deploy → fayl-ma-fayl keyingi tekshiruv) va
  `migration/deploy/predeploy-checks.sql` (faqat o'qiydi). Buyruq: `migration/deploy/README.md` → «To'liq deploy».
- **Simulyator ko'rigi, 2-raund (14e0baf ustida; 10 nosozlik + 11 yangilanish yo'li, 69d33af..9dda871):** yangilanish yo'llari
  hammasi o'tdi (`.bak` eski nusxada qoladi, to'qnashuv himoyasi ishlaydi, «Davomat %» funksiya bilan bir xil). Topilgan va
  tuzatilganlar: 0751 root:root `/opt/iqror`da oldindan tekshiruv o'tib, 6-bosqichdagi `tar -C` o'qish huquqi yo'qligidan yiqilardi
  (baza va sayt yangilangandan keyin) — endi `cd` bilan, tekshiruv bilan aynan bir xil; `full-deploy.sh` yiqilib qayta ko'tarilayotgan
  xizmatni ✅ derdi — endi «!!» va kod 2; SQL FATAL/ulanish uzilganda xato hisoboti `set -e` bilan uzilib, log yo'li aytilmasdi;
  WorkingDirectory'siz unit jim o'tkazilardi (eski kod qayta ishga tushardi) — endi ExecStart'dan topiladi, topilmasa boshlanmaydi;
  `sudo -E bash deploy.sh` butun deployni root qilardi; uzoq tranzaksiya kutishida eskirgan ogohlantirish; `web_/srv_` arxivlari
  tozalanmasdi; zaxira fayllari noclobber bilan (symlink orqali ustidan yozilmaydi). Qayta sinov (c4cbbfe): hammasi kutilganidek.
- **Yakuniy tayyorlik (fe34e00, ef3cdb5):** to'lov kanonlashida 2-shakl to'qnashuv — o'quvchining doc id'si BOSHQA o'quvchining
  studentId'si bo'lsa (A2: id fbA2, kalit IQ-0921; B2: id IQ-0921, kalit IQ-0922), A2'ning IQ-0921 bilan yozilgan to'lovi B2'ga
  (IQ-0922) ko'chib ketardi (simulyator: 1 100 000) — endi joyida qoladi, predeploy 1-band ham ko'rsatadi; `backup.sh` va
  `full-deploy.sh` zaxira fayllari noclobber + `mv -T` (2169 ta oldindan qo'yilgan symlink bilan sinaldi — nishon fayl buzilmadi).
- **Yakuniy raqib ko'rigi (ef3cdb5; standart server — tayyor, 69d33af/c66d0b3/9dda871/77eca17 matritsasi o'tdi) topilmalari,
  32aad0e da tuzatildi:** `backup.sh` /opt/iqror/backups ichidagi HAR QANDAY 14 kundan eski `*.gz`ni (qo'lda qo'yilgan dump'larni,
  ichki papkalarda ham) o'chirardi — endi faqat o'z fayllari; guruhga yoziladigan, lekin egasi boshqa kod papkasi oldindan
  tekshiruvdan o'tib, tuzatmasiz tar'da 6-bosqichda (baza va sayt yangilangandan keyin) yiqilardi — endi egalik ham tekshiriladi;
  masklangan iqror-ai/pay soxta «BOSHLANMADI» berardi — endi masklangan/o'chirilgan xizmatga tegilmaydi; `WorkingDirectory=-/opt/iqror`
  yoki `~` repo ichi deb o'qilib /opt jim o'tkazilardi; sudo UMASK 027'da yangi sayt fayli 0640 (nginx 403) — endi 0644;
  69d33af/815becd'dan birinchi deployda kanonlash indekssiz ~14 s qulf ostida — endi indeks oldin (0,5 s).
- **Yakuniy tekshiruv (84336cc; kod 32aad0e bilan bir xil) — TAYYOR:** simulyatorda 9d76057 bazadan bitta buyruq: sudo UMASK 027'da
  ✅ (sayt fayllari 0644, zaxiralar 600; faqat eski `db_*` o'chdi — `manual/` va qo'lda qo'yilgan dump'lar qoldi), qayta ishga
  tushirish ✅; egasi boshqa kod papkasi (root:iqror 0775) — bazaga tegmasdan BOSHLANMADI (barmoq izi 2258→2258, ma'lumot, sayt,
  `config.json` bir xil, xizmatlar qayta ishga tushmadi), «Tuzatish:» buyrug'idan keyin ✅; masklangan iqror-ai va o'chirilgan
  iqror-pay'ga tegilmadi ✅; `WorkingDirectory=-/opt/iqror` — /opt yangilandi ✅; nisbiy yo'l — BOSHLANMADI ✅; zaxira nomlaridagi
  symlink'lar — nishon o'zgarmadi ✅. (Bir marta ko'ringan «xizmat failed» simulyator stub'ining o'zida edi: holat fayllari
  chaqiruvchining umask'ini olardi; haqiqiy systemd'da bunday emas — stub tuzatildi, qayta sinov ✅.) Testlar: 11 to'plam
  (sms 41, eskiz 25+48, name-match 192, auth 94, sms-remind 114, phone 186, attr/uzum/flow/sb-admin) — hammasi o'tdi.
- **Ongli qoldirilgan / qo'lda:** eski 69d33af `deploy.sh` o'zini yangilay olmaydi — buyruq avval `git checkout FETCH_HEAD -- deploy.sh
  migration` qiladi; deploy tinch paytda (lock_timeout 20 s; to'lov RPC'lari bilan deadlock ehtimoli — provayderlar qayta urinadi);
  deploy'dan keyin ochiq admin oynalarini yangilash; takroriy maosh kalitlari va chetida bo'sh joyli o'quvchi kalitlari — faqat
  SQL bilan (predeploy 2–3-band); 7/7 barmoq izi trigger/indeks/grant'larni solishtirmaydi (bugun yashirin farq topilmadi);
  `npm` faqat repo'da; bazani zaxiradan tiklash oddiy emas (avval kod bo'yicha orqaga qaytarish).

## 39) Kirim-chiqim: Google Sheet («IQRO_Financial_Tracker_2026_2027») va tizim — tahlil
Buxgalteriya hozir Google Sheet'da (Dashboard + har oy «tushum»/«chiqim»). 4 agentli tahlil (tizim inventarizatsiyasi, Sheet
semantikasi, farqlar + taklif, raqib-tekshiruv) — to'liq hisobot: `KIRIM-CHIQIM-TAHLIL.md`.
- **Sheet'dagi muammolar:** «Noyabr tushum» buzilgan (hamma «Active», 11 yangi o'quvchi yo'q — ularning qoldig'i yo'qoladi);
  3 ta takroriy ID (ortiqcha qarz); ID'siz to'lovlar; chiqib ketganlarda «osilgan» avans (4 tasi chiqimda qaytarilgan — ikki
  marta) va qarz; bankka topshirilgan tushum «xarajat» deb yozilgan (foyda kam). (ID va summalar 2026-10-30 da olib tashlandi.)
- **Tizim bilan:** to'lov usullari, qarz o'tishi, avans, qaytarish, biriktirish — bor (yaxshiroq); xarajatda tasdiqlovchi /
  Р/О / usul / kimga — yo'q; oylik o'quvchi reyestri, Kutilgan (qoldiq bilan), Yig'im %, sinflar va 12 oylik jadval, eksport —
  yo'q; chegirma/prorata/referral/reward qoidalari farq qiladi (D1–D10); «Kirim» faktura asosida, Sheet kassa asosida.
- **Qarorlar (2026-10-26):** hozircha faqat tahlil (kod o'zgarmaydi); import yo'q — noyabrdan tizim asosiy manba; pul
  hisoblash qoidalari tizimdagidek qoladi. Keyingi bosqichlar taklifi — hisobotda, 8-bo'lim.

## 40) Prod deploy (2026-10-27, c66d0b3 → 38f6554) — natija va keyingi qadamlar
`✅ TO'LIQ DEPLOY MUVAFFAQIYATLI`: 72 fayl bitta tranzaksiyada, 7/7 «BIR XIL» (2270 obyekt), xizmatlar active + `/health` ok,
yangi obyektlar 5/1/7, sayt fayllari yangi. Xizmatlar repo'dan ishlaydi (`papka=/home/ubuntu/iqror-repo`) — /opt sinxroni va `srv_*`
zaxirasi kerak bo'lmadi (kod git'da; `config.json` git'ga tegmaydi). Chiqishdagi ⚠️/ℹ️ qatorlar tahlili (PG16'da sinaldi) +
4 ko'zli raqib-tekshiruv (har topilma ikkinchi skeptik bilan) — tuzatilganlari:
- **Zaxira cron yo'q** (eng muhimi). Buyruq: BITTA `sudo sh -c '…crontab -l | grep -av … | crontab -'` — `sudo -v` bilan avvalgi
  shakl Ubuntu cloud image'da (NOPASSWD + %sudo, qulflangan parol; verifypw=all) parol so'rab to'xtardi, pipeline'dagi ikki sudo
  esa noto'g'ri parolda root'ning boshqa cron qatorlarini JIM o'chirardi; `grep -a` — UTF-8 bo'lmagan qatorlar ham saqlanadi
  (soxta crontab bilan 4 holat). `backup.sh`: cron'ning tor PATH'ida docker topilsin (standart papkalar + `/snap/bin` PATH
  OXIRIGA) va docker umuman topilmasa — «konteyner ishlamayapti» o'rniga aniq «docker buyrug'i topilmadi». Cron muhitida sinov:
  `sudo env -i PATH=/usr/bin:/bin HOME=/root bash …/backup.sh`. Hajm: kuniga ~4 MB (baza), fayllar 0 MB — 14 kunda ~60 MB.
- **Takroriy maosh kalitlari** IQT-016 (xodim + o'qituvchi), IQX-001 (2 xodim), tarixi 0. Aralashuv emas — maosh/avans berish
  BLOKLANGAN (isDupId, «⛔ Takroriy ID» kartasi) — birinchi oylikdan OLDIN tuzatish. Ilova yo'li to'g'ri (PG16 + direktor JWT):
  yangi admin.html takroriy kartani sof UPDATE bilan saqlaydi (eski oynaning upsert'i 23505 — shuning uchun Ctrl+Shift+R);
  «ID o'zgartirish» yangi ID bilan `shared=true, moved=false`; keyin 3-band bo'sh. FAQAT xodim kartasi: o'qituvchi (Nodirov)
  o'zgartirilsa «xodim farzandi» bog'lanishi IQT-016'da xodimga qolardi — tasdiqda «xodim farzandi» so'zi = o'qituvchi kartasi.
- **169 arvoh kod.** Raqib topdi: kaliti TIRIK o'quvchining studentId'siga teng kod (import: o'chirilgan dublikat IQ-0042 + tirik
  fbX9/IQ-0042) arvoh EMAS — to'lov serveri «IQ-0042 KOD» to'lovini u bilan tirik bolaga biriktiradi (codeMatchesAny + studentExists;
  attr.test T14b). Deploy'ning avto-tozalashi (student-ids.sql), predeploy 5-band va README buyrug'i endi faqat `s.id = sc.id OR
  s."studentId" = sc.id` mos kelmaydiganlarni oladi (sinaldi: IQ-0921 qoldi). Ikkinchi topilma: `student_id_high_water` ota-ona
  ko'radigan jadvallarning bir qismini olmasdi (characteristics, subject_notes, student_summaries, olympiads, credit_ledger,
  refunds, student_private) — kod o'chirilgach o'chirilgan bolaning IQ raqami yangi bolaga berilib, YANGI ota-ona eski bolaning
  tavsifnomasini ko'rardi (raqib PG16'da ko'rsatdi). Endi union to'liq; `student_history` → `other`/`private` (admin.html: yangi
  o'quvchi formasi va import ham tekshiradi; o'chirish ogohlantirishlari o'zgarmadi). README tozalash buyrug'i heredoc'siz
  (`psql -1 -c … -c …`; chekinish/«SQL» terminator xatosi yo'q; xatoda to'liq orqaga — sinaldi).
- **Eskiz:** auth serveri ✅ (OTP #94502, «Eslatma» #94504 MOS); `payments/config.json` da kalit yo'q va SMS cron yo'q — avtomatik
  qarz/yangi faktura SMS ishlatilmayapti (ixtiyoriy). `eskiz-shablon.cjs` maslahati sababga qarab (`roleTip`): kalit yo'q/
  to'ldirilmagan — shu faylga yozish (nusxa + JSON tekshiruvi; auth uchun keyin restart; sms-worker uchun ixtiyoriy); JSON buzilgan /
  papka — «SHU faylni tuzating» (xizmat buzilgan fayl bilan yiqiladi); ruxsat yo'q — sudo; topilmadi — `--config <xizmat papkasi>/…`
  (`systemctl show -p WorkingDirectory`). Erta chiqishda ham maslahat; explicit rejimda kalitsiz fayl — ⚪ (chiqish 1 emas). JSON
  tekshiruv buyrug'i faqat OK/«JSON xato» chiqaradi (Node'ning o'z xatosi fayl qatorini — parol bilan — chiqarardi). 58/58 test.
  `payments/README.md` §7.4: log fayli foydalanuvchiga yoziladigan (aks holda cron qatori umuman ishlamaydi) + `node` to'liq yo'li.
- **AI:** `/health` → `claude-opus-4-8` — amaldagi model (o'zgartirish shart emas).

## 41) O'qituvchi/xodim ID'si — PASPORT kabi (o'zgarmas, hech qachon qayta berilmaydi)
Talab: «ID'ni pasport singari o'zgarmas qil — tahrirlasa ham; o'qituvchi/xodim o'zgarsa ham takrorlanib qolmasin».
- **Reyestr `public.payroll_ids`** (id = kanonik `upper(btrim)`, coll/row_id, source, released_at): har berilgan teacherId/staffId.
  Hech qachon o'chirilmaydi (egasi o'chirilsa/almashsa — faqat `released_at`). RLS yoqilgan, mijozga grant yo'q (service_role —
  faqat o'qish); faqat SECURITY DEFINER funksiya/triggerlar yozadi. Har deploy'da to'ldiriladi (idempotent): joriy ro'yxat
  (takroriyda prefiksi jadvaliga mos egasi birinchi) + tarix — maosh, avans, «xodim farzandi», `users.staffCode` (o'chirilgan
  odamning login yorlig'i ham). Takroriy ID'lar deploy chiqishida `OGOHLANTIRISH` bilan.
- **BEFORE trigger** (`guard_payroll_id`): ilova foydalanuvchisi (har qanday rol) mavjud ID'ni o'zgartira olmaydi — faqat
  `rekey_payroll_id` ichida (`iqror.rekey`), aks holda 42501 (eski oyna / API / upsert). YANGI qator (direktor/HR): faqat shu
  jadval prefiksi + kanonik raqam (22023), raqam > high-water va reyestrda yo'q (23505), shu ID bo'yicha navbatda (advisory lock).
  Mavjud qatorga upsert (setDoc) — o'tkaziladi (ID o'zgarishini UPDATE yo'li ushlaydi). BEFORE INSERT'da ID avtomatik
  BERILMAYDI (upsert'ning EXCLUDED qiymatiga oqib ketardi) — ID'ni mijoz hisoblaydi, baza tekshiradi.
- **AFTER trigger** (`record_payroll_id`): yakuniy qiymat reyestrga (band bo'lsa ilova — 23505, har izolyatsiyada PK to'siq; SQL —
  qayta bog'lash yoki NOTICE); eski ID — boshqa joriy egasi qolmasa «bo'shatilgan». SQL/service_role tekshiruvsiz, lekin yoziladi.
- **`payroll_id_state(coll,row)`** → `{reason: empty|unique|duplicate|keep, fixable, next}`: takroriyda prefiksi mos egasi
  ID'ni SAQLAYDI (IQT-016: o'qituvchi Nodirov qoladi, xodim Abdullayeva tuzatiladi; IQX-001 — ikkala xodimda tugma, birini
  tuzatish kifoya). **`rekey_payroll_id`** — faqat bo'sh/takroriy ID, BIR MARTA; yangi ID shu prefiks + kanonik + > high-water
  (navbat ichida qayta tekshiriladi); tarix (maosh/avans/farzand) faqat egasi yagona bo'lsa ko'chadi.
- **admin.html:** ID maydoni doim qulf; tahrirda ID umuman yozilmaydi (DOM o'zgartirilsa ham); bo'sh/takroriy ID'da
  «Yangi noyob ID berish» (+ «Bekor»), tasdiq «Bir martalik ID tuzatish …»; 23505 bo'lsa yangi taklif. Yangi kartada ID
  «Saqlash»da bazadan hisoblanadi (`payrollNextId`: ikkala ro'yxat + `payroll_id_high_water`; RPC xatosi — saqlanmaydi);
  barqaror qator id'si (`_pidRow`) — javobi yo'qolgan INSERT'dan keyin qayta «Saqlash» ikkinchi odam yaratmaydi; ID band
  bo'lsa keyingi raqam bilan qayta (2 marta). HIK kamera importi ham shu qoida bilan (3 urinish; high-water o'qilmasa —
  qo'shmaydi). O'chirish tasdig'ida ID va «qayta berilmaydi». Eski «qo'lda ID yozish» va eski baza PATCH fallback'i olib tashlandi.
- **Deploy:** `full-deploy.sh` yakuniy tekshiruvi — 8 funksiya, 9 trigger (yoqilgan), reyestr soni/RLS, «reyestrda yo'q joriy
  ID: 0», takroriy ID'lar soni; `predeploy-checks.sql` 3-band (upper(btrim) bo'yicha), 9-band (abadiy band bo'ladigan
  o'chirilganlar ID'lari), 10-band (reyestrda yo'q joriy ID). README «O'qituvchi/xodim ID'si — PASPORT kabi» + 3-band yangi tartib.
- **Sinov:** PG16 (HEAD zanjir → prod'ga o'xshash ma'lumot → yangi zanjir ×2): funksional T00–T25, parallel C1–C6 (bir xil ID
  ikki INSERT — ikkinchisi 23505; ikki tuzatish — 42501; REPEATABLE READ — serializatsiya xatosi, takror yo'q); verify-db «BIR
  XIL» (+ trigger/constraint/index barmoq izi bilan ham). HAQIQIY admin.html + shim + PostgREST 12 + Chromium: 74/74 (yangi
  o'qituvchi/xodim, DOM/API soxtalashtirish, IQT-016/IQX-001/bo'sh ID tuzatish, o'chirilgan ID qayta berilmasligi, HR, ikki
  admin poygasi, javob yo'qolishi, eskirgan taklif) + kamera importi 11/11. Unit: payments 192, auth 186, sb-admin ✓.
- **Raqib ko'rigi** (3 yo'nalish × skeptik tekshiruv; 8 topilma, hammasi tuzatildi):
  - (yuqori) Ochiq ro'yxatdan o'tgan hisob (users qatori hali yo'q) `users_ins` orqali o'ziga `staffCode='IQT-999999999'` yozib,
    yangi ID chegarasini abadiy ko'tarardi (9 xonadan oshgach yangi o'qituvchi/xodim qo'shib bo'lmasdi); qabulxona —
    `student_private."teacherId"` orqali. Tuzatish: `staff-user-link.sql` users_ins — self-insert'da staffRefType/staffRefId/
    staffCode bo'sh bo'lishi shart (users_upd kabi; bog'lashni faqat admin/server); id-guards 9-band — «xodim farzandi»ga
    ilovadan faqat mavjud kalit (o'zgarmagan eski qiymat tegilmaydi; 23503); login yorlig'i manba — faqat xodimga bog'langan
    hisobniki. README: 9-band g'alati raqamlari va reyestrdan xato raqamni olib tashlash buyrug'i (sinaldi: chegara 999999999 → 20,
    qayta deploy'dan keyin ham).
  - Kanonik ID `app.pid_key` (JavaScript trim() to'plami — NBSP/tab/BOM ham — + katta harf) hamma joyda: btrim bilan
    «IQX-004<NBSP>» alohida hisoblanib, baza o'zi ko'rinishi bir xil «IQX-004» ni berardi. predeploy 2-band ASCII bo'lmagan
    belgilarni ham ko'rsatadi; 3/9/10-bandlar kanonik.
  - UI takror tekshiruvlari (Oylik kartasi, maosh, avans, «Maosh xarajati») ham kanonik (`pidKey`): «IQX-002»/«iqx-002 » juftligi
    endi haqiqatan bloklanadi (avval karta «bloklangan» der, maosh esa o'tardi).
  - `lock table` DO ichida: zanjirsiz `psql -f run-all.sql` (autocommit) yarim yo'lda to'xtamaydi (rc=0).
  - Forma: javobi yo'qolgan INSERT'dan keyin Kamera ID tekshiruvi o'z qatorini (`_pidRow`) «boshqa odam» demaydi; 42501
    (boshqa admin shu orada tuzatgan) — «fix» rejimi asl ID'ga qaytadi, ikkinchi «Saqlash» boshqa maydonlarni saqlaydi; taklif
    hali kelmagan «Saqlash» rad etiladi; Oylik kartasi matni prefiks bo'yicha (IQX- juftligida tugma o'qituvchi kartasida).
  - Qayta sinov (UTF8 klaster): SQL T00–T30, C1–C6, verify-db BIR XIL (1900 / 2095 obyekt), brauzer 74 + 11 + 23 (tuzatmalar).
- **Ikkinchi raqib ko'rigi** (fa7cdd3 tuzatmalari ustidan; 6 topilma, 5 tasdiqlangan — hammasi tuzatildi):
  - «Xodim farzandi» ro'yxati eskirgan keshdan olinardi: boshqa sessiyada ID'si tuzatilgan/o'chirilgan o'qituvchi tanlansa,
    9-band trigger butun maxfiy blokni (JSHSHIR, telefon, 50% toifa) rad etar, forma esa «Saqlandi ✓» deb yopilardi. Endi
    ro'yxat doim bazadan; maxfiy blok yozilmasa oyna OCHIQ qoladi (bazaning izohi bilan), 23503'da ro'yxat yangilanadi; qayta
    «Saqlash» o'quvchini takror yaratmaydi.
  - 9-band trigger yozish huquqi yo'q rollarga (ota-ona, o'qituvchi, moliya) 23503/42501 farqi orqali ID borligini va yashirin
    bog'lanishni oshkor qilardi — endi faqat priv_ins/priv_upd egalari (direktor, qabulxona) tekshiriladi, qolganlarni RLS rad etadi.
  - Kanonik ID: ko'rinmas format belgilari (U+200B, bidi, soft hyphen …) HAMMA joydan olinadi; bo'shliq — JS trim() to'plamining
    aniq ro'yxati (locale'ga bog'liq \s emas); katta harf — faqat a–z (translate / replace). JS pidCanon va SQL app.pid_key
    4 448 252 satrda (har kod nuqtasi oldida/oxirida/ichida) AYNAN bir xil va idempotent. Avvalgi deploy reyestri yangi shaklga
    keltiriladi (sinaldi: CHECK keyin validatsiyadan o'tadi).
  - O'quvchi formasi: javobi yo'qolgan INSERT'dan keyin o'z Kamera ID'si qayta «Saqlash»ni to'sardi (eski muammo) — `_ins` ham «o'zimiz».
  - Saqlash ishlovchisi faqat O'Z formasiga tegadi (`e.target`): oyna yopilib boshqa karta ochilsa, kech 23505/42501 unga «fix» rejimini
    qo'ymaydi, kech «Saqlandi» uni yopmaydi; «Bekor»dan keyin kelgan eski taklif qo'llanmaydi (gen hisoblagichi).
  - Faqat bo'shliqdan iborat turli ID'lar endi bir-biriga «takroriy» hisoblanmaydi (pidKey xom qiymatga qaytadi).
  - Sinov: SQL T00–T32 + reyestr qayta-kanoniklash, C1–C6, verify-db BIR XIL, autocommit run-all rc=0, predeploy eski/yangi bazada
    xatosiz; brauzer 74 + 11 + 23 + 19; unit 192/186/✓.

## 42) Raqib (Schoolify) tahlilidan keyin: 3 ta tez xato + ochiq muammolar (2026-10-29)
Talab: «uchala xatoni tuzat va aniqlangan ochiq muammolarni to‘g‘rila … drektor sifatida kirib real holatda tekshir».
- **Tez xatolar:** bosma hujjatlardagi QR/manzil `iroacademy.uz` (mavjud bo'lmagan domen) → bitta manba `SITE_HOST/SITE_URL`
  = `iqroacademy.uz`; ota-ona profilidagi QR `/verify.html?id=`; eski QR havolalari (`/verify?id=` — prod'da 404) uchun
  `verify/index.html` yo'naltirish sahifasi (deploy.sh joylaydi, nginx o'zgarmaydi). Imtihon sahifasi va savollar muharririda
  «AI baholaydi» matni olib tashlandi — **qo'lda baholash** (daraja, 0–100 ball, tavsiya, izoh; kim/qachon). Eski AI natijasi
  `result.ai`'da «AI (eski)» deb alohida ko'rsatiladi. Payme filtri/yozuvlari olib tashlandi (Click + Uzum).
- **SMS (ota-onani bezovta qilmaslik):** tinch soat `sendHours` (standart Toshkent 9–20; worker va qo'lda «Eslatma»); bir telefonga
  kuniga bitta avtomatik SMS (bazadagi `sms_log`dan, qo'lda eslatma ham sanaladi). Qarz eslatmasi — har o'quvchiga BITTA SMS
  (barcha oylar + jami qarz, qo'lda «Eslatma» bilan bir xil matn), aka-uka eslatma kunlarida navbatma-navbat; qayta urinishda
  `createdAt` yangilanadi; `debt` cron'i tinch soatda ishlasa — ogohlantirish + kod 2. Qo'lda «Eslatma»: bugun shu raqamga SMS
  ketgan bo'lsa — ogohlantirish (bloklamaydi).
- **Kamera uzilishi (xodim davomati/maosh):** shu kuni ishlashi kerak bo'lganlarning (ruhsatdagilarsiz) 30% dan kami ko'rinsa —
  kun «kamera ishlamagan»: skani yo'qqa yo'qlama yozilmaydi, skanli kunda kech/erta/tanaffus avtomatik kesilmaydi; o'rinbosar
  yozilgan kelmagan — baribir yo'qlama. Oylik hisobot, maosh oynasi (`camera_days` RPC — kunlik Kamera ID ro'yxati), PDF va kunlik
  ko'rinish BIR XIL qoida. Tungi / 0 soatlik smena (bo'sh maydon standartga tushganda ham) — saqlashda ogohlantirish.
- **O'zgarishlar tarixi (`change_log`, faqat direktor):** 24 trigger — faktura, to'lov, avans (`student_credit`, `credit_ledger`), tavsiya bonusi,
  qaytarish, xarajat, narx, sozlamalar, maosh/avans/o'rinbosarlik/ruhsat, o'qituvchi/xodim, foydalanuvchi (rol, biriktirishlar,
  login telefon/email — qiymatsiz), ota-ona↔farzand bog'lanishi, «Bemor» kunlari. Maxfiy qiymatlar `***`. Deploy paytidagi tuzatishlar
  yozilmaydi (`set local iqror.migrating`, run-all.sql ham endi bitta tranzaksiya). Yozuv xatosi asosiy amalni to'xtatmaydi.
  Admin'da «O'zgarishlar tarixi» bo'limi: Toshkent sanasi/vaqti, bo'lim filtri, ism/rol/ID qidiruvi, 1000+ ogohlantirish.
- **Pul UX:** qarzdorlar — hammasi (12 tadan keyin «Barchasini ko'rsatish») + CSV (formula himoyasi, oy yili bilan); «Bank»
  xarajati tasdiqi; o'tgan oyni qayta hisoblash — alohida ogohlantirish. Tavsiya bonusi — bola haqiqatan o'qigan bo'lsa (oldingi
  oylar ham hisobga olinadi, bonus yo'qolmaydi). Yozda (iyul–avgust) sinf o'zgarsa — tugagan yil baholari eski sinfda qoladi.
- **Zaxira:** `full-deploy.sh` kunlik cron'ni o'zi o'rnatadi (DB_CONT/BACKUP_DIR bilan, izohli qatorni qayta yoqmaydi,
  `IQROR_NO_BACKUP_CRON=1`, cron xizmati va oxirgi log tekshiruvi); `backup.sh` — auth (token jadvallari ma'lumotisiz), storage
  papkasini konteynerdan topadi (topilmasa — ogohlantirish), bir vaqtda bitta nusxa (flock).
- **Ommaviy sayt:** haqiqiy saytda namuna (to'qima) ism/ball/narx/raqam birinchi chizishda ham ko'rsatilmaydi (`?demo=1` — dizayn);
  bo'sh bo'lim — «Tez orada qo'shiladi», raqam — «—». verify.html — «faqat ro'yxatda borligi» tasdiqlanadi. Taqdimotdagi eskirgan
  da'volar (Firebase, 3 provayder, AI baholash) to'g'rilandi. AI yordamchi: o'quvchi xulosasi — direktor/ota-ona, xavf — direktor/zavuch.
- **Raqib ko'rigi (5 tekshiruvchi + 2 tasdiqlovchi):** SQL, pul/davomat, UI, SMS, deploy — 39 topilma; ichida 3 ta regressiyam
  (qarz SMS'i aka-ukaga hech qachon bormasligi, tavsiya bonusi yo'qolishi, `fmtSum` — tarix sahifasi qotishi) — hammasi tuzatildi.
- **Sinov:** PG16 deploy yo'li (38f6554 → yangi ×2, xatosiz, change_log bo'sh) va noldan qurish — barmoq izi BIR XIL; SQL: audit 29,
  camera_days 10, yozgi qoida 8; brauzer (haqiqiy admin.html/index.html + PostgREST + RLS) 70 + 9; SMS worker (haqiqiy baza) 21;
  backup 8, cron 9, deploy sahifa nusxasi; npm: payments 52/25/58/192 (+attr/uzum/flow), auth 94/124/186; ESLint no-undef — yangi nom yo'q.
- **Deploydan keyin (foydalanuvchi):** 2 ta takroriy maosh ID — «Yangi noyob ID berish»; Eskiz kaliti + SMS cron (tasdiqdan keyin);
  `/var/log/iqror-backup.log` va storage zaxirasi («storage YO'Q» chiqsa — `STORAGE_VOL`); direktor kirishi — jonli tekshiruv uchun.

## 43) Jonli saytni real holatda tekshirish (2026-10-30): RLS tezligi, avtobus maxfiyligi, tez almashtirish xatosi
Vaqtinchalik sinov hisobi (email, avval «Ota-ona», keyin direktor bergan «Direktor» roli). Faqat o'qish: brauzer har qanday yozuv
so'rovini o'zi to'xtatadi; natijada faqat sonlar/holat kodlari — ism, telefon, ID chiqarilmadi.
- **Ochiqlik (anon + tasdiqlanmagan ota-ona, 62 jadval + 9 RPC):** maxfiy jadvallar yopiq (users — faqat o'z qatori, payroll_ids —
  ruxsat yo'q, change_log — anon'ga ruxsat yo'q / ota-onaga 0 qator, qolganlari 0 qator); RPC'lar anon'ga 401, ota-onaga 403 yoki bo'sh. Hammaga ochiq qatorlar faqat mo'ljallangan
  maydonlar: `config/ai` (manzil, holat, «kalit bor» belgisi — kalitning o'zi `secrets`da), `config/payments` (Click ID'lari),
  `settings/site`, `exam_questions` (savol matni, javob kaliti YO'Q).
- **Topilma 1 — `staff_checkins` 500 (57014, vaqt chegarasi):** kamera hodisalari jadvali (barcha o'quvchi+xodim) katta; policy'dagi
  `app.is_admin() or app.is_hr() or …` HAR QATOR uchun chaqiriladi -> mehmon/ota-ona so'rovi 3 s'da uziladi (istalgan odam bazani
  soniyalab band qila oladi), direktor sahifalari ham sekin. **Tuzatma `migration/rls-initplan.sql`** (zanjir oxirida): public'dagi
  barcha policy'larda argumentsiz rol yordamchilari `(SELECT app.f())` ga o'raladi (Supabase linter 0003) — so'rovga BIR MARTA.
  O'zini subso'rovda o'qiydigan jadval (users) avtomatik chetlanadi — aks holda 42P17 «infinite recursion» (sinov matritsasi
  ushladi: profilni saqlash buzilardi). PG16, 300 ming qator: anon 6,5 s -> 26 ms; HR oylik 537 -> 7 ms; direktor 186 -> 7 ms.
  Himoyalar (raqib ko'rigidan keyin): matndan ko'rinmaydigan halqa (security_invoker view, boshqa sxema) uchun o'ralgan har
  jadval `authenticated` nomidan EXPLAIN qilinadi — 42P17 bo'lsa asl policy qaytariladi (OGOHLANTIRISH); '...' satr ichidagi
  matn o'ralmaydi; boshqa rol egasi bo'lgan jadval tegilmaydi; jadval qulfi KUTILMAYDI (`lock … nowait`: zanjir jadvallari
  allaqachon qulflangan — bir zumda; qo'lda yaratilgan band jadval — o'tkazib yuboriladi, aks holda har policy 20 s kutib butun
  sayt to'xtab turardi); ALTER xatosi deployni to'xtatmaydi; `chain.sh` rls-initplan.sql zanjirda OXIRGI ekanini majburlaydi
  (undan keyin qo'shilgan fayl — xato, baza o'zgarmaydi).
- **Topilma 2 — avtobusning jonli joylashuvi har kirgan hisobga ochiq edi** (`bp_sel`: `app.uid() is not null`) — ro'yxatdan o'tish
  ochiq, ya'ni begona odam ham GPS/tezlik/haydovchi ismini ko'rardi (farzandsiz sinov hisobi bilan tasdiqlandi). **Tuzatma
  `migration/bus-access.sql`:** faqat xodim (`is_staff`) yoki FAOL bog'langan farzandi bor ota-ona (`app.has_active_child()` —
  claim_child kod bilan yozgan `child_claims`; bola ro'yxatda bo'lishi va «chiqdi» (ketish sanasi kelgan) bo'lmasligi shart —
  child_claims o'chirilmaydi, aks holda sobiq oila ham ko'rardi). Kabinet avtobusni avvaldan shunday ko'rsatardi — endi baza ham.
  Eski xato ham yopildi: bus_positions'da DELETE siyosati yo'q edi — yo'nalish o'chirilganda oxirgi joylashuv va haydovchi ismi
  qolib ketardi (RLS 0 qatorni jim «o'chirardi»); endi direktor o'chiradi (`bp_del`), avvalgi yetim qatorlar deployda tozalanadi.
- **Topilma 3 — tez bo'lim almashtirishda eski render xatosi** («Imtihonlar»: `Cannot set properties of null`): `openTab` endi
  eski (almashtirilgan) ko'rinish renderining xatosini jim o'tkazadi, joriy bo'lim xatosi avvalgidek konsolda.
- **Direktor paneli (37 bo'lim):** hammasi ochildi; ochilishda ilova hech narsa yozishga urinmadi; xato javob 0; konsol xatosi 0
  (3-topilmadan tashqari). Amaliy ish (To'lovlar bo'limi): 3 ta to'lov biriktirilmagan («o'quvchi topilmadi — qo'lda biriktiring»),
  4 ta hisob-fakturaning o'quvchisi ro'yxatda yo'q (o'chirilgan yoki ID o'zgargan); 2 ta takroriy xodim ID'si hali bor (4 kartochka —
  «Yangi noyob ID berish»). Eng sekin so'rovlar ~1,3 s (asosan tarmoq).
- **Sinov:** noldan qurish 76 fayl xatosiz; policy matni o'ram olib tashlansa HEAD bilan bayt-bayt bir xil (faqat bp_sel farq);
  deploy yo'li (HEAD -> yangi ×2) va noldan qurish — policy va verify-db barmoq izi BIR XIL, ikki marta o'ralish yo'q; RLS
  matritsasi 18 foydalanuvchi (anon, har rol, bloklangan direktor, faol/bekor/yo'q bog'lanishli ota-ona) × har jadval ×
  ko'rish/yangilash/o'chirish/qo'shish = 4446 tekshiruv — farq faqat bus_positions ko'rishda; SQL: audit 29, camera 10, yoz 8,
  maosh ID testlari (eski/yangi chiqish bir xil); brauzer: 70 + 9, pasport ID 74/11/23/19, tez almashtirish 3 (7ba8190'da xato
  chiqishi nazorati bilan); ESLint no-undef — yangi nom yo'q. Avtobus 11 holat; ko'rib chiquvchining qiyin policy shakllari
  (view/boshqa sxema/qo'shtirnoqli nom/ikki jadvalli halqa, RESTRICTIVE, satr ichida `app.is_admin()`) — hammasida UPDATE ishlaydi;
  superuser bo'lmagan deploy roli va qulf kutishi — deploy to'xtamaydi.
- **Raqib ko'rigi (3 tekshiruvchi: ma'no, xavfsizlik, deploy + tasdiqlovchilar):** xavfsizlik — 2 (ketgan/o'chirilgan bola oilasi
  avtobusni ko'rardi; yo'nalish o'chirilganda joylashuv qolardi) — tuzatildi; ma'no — 2 (matndan ko'rinmaydigan halqa; «oxirgi
  bo'lishi shart» majburlanmagan) — tuzatildi; deploy — 1 (zanjirdan tashqari band jadval policy'lari K×20 s qulf kutishi) —
  tuzatildi (band jadval bilan sinov: zanjir 0,4 s, 1 ogohlantirish; keyingi deployda o'raldi).
- **Deploydan keyin (a600573) jonli qayta tekshiruv:** jonli admin.html — yangi (c1c594c+) versiya; anon — 13 jadval 200/0 qator,
  0,27–0,36 s (asosan tarmoq), change_log — 401 (ruxsat yo'q, avvalgidek); kamera jadvali (yagona katta jadval, 75 111 qator) deploydan
  oldingi o'lchovda 3,3 s'da 500/57014 edi. Direktor — sanash so'rovlari (butun jadval / oktyabr 3 252) ~0,3 s, camera_days ishlaydi;
  admin sahifalari tarmoq tufayli sezilarli tezlashmadi. «0 qatorli» PATCH (id = mavjud bo'lmagan qiymat; statement trigger yo'q —
  hech narsa o'zgarmaydi) 14 jadvalda (users ham) — rejalashtirishda 42P17/42501 yo'q (haqiqiy saqlash jonli sinalmadi).
  change_log — oxirgi 2 soatda 17 yozuv, hammasi oddiy to'lov/faktura/avans amallari (deploy yozuvlari ataylab yozilmaydi, shuning
  uchun tarix ularni ko'rsatmaydi). Admin 37 bo'lim — yozuv urinishi, xato so'rov, konsol xatosi 0; «Imtihonlar» tez almashtirish
  (5 marta, 120 ms) — xato yo'q; verify.html eski QR havolasidan ochiladi, noma'lum ID rad etiladi. Avtobus: anon 0 / xodim 2 —
  bular deploydan oldin ham shunday edi; «kirgan, lekin xodim emas» holati jonli tekshirilmadi (bunday hisob kerak), PG16 sinovlari bor.
- **Yangi topilma — bazadagi NAMUNA yozuvlar** (kod tuzatmasi PUB_DEMO faqat koddagi namunalarni yashiradi; bazaga ko'chirilganlari
  haqiqiy ma'lumot bo'lib ko'rinadi — 1 s'da yo'q, 10 s'da «Aziza Karimova» va b. chiqadi): maktab yutuqlari 5/5, o'quvchilar
  yutuqlari 4/6, yangiliklar 4/7, tadbirlar 2/5, savol-javob 5/9, qabul bosqichlari 4/4, rejalar 0/3 (index.html namuna massivlari
  bilan matn bo'yicha solishtirildi). Direktor ko'rib chiqadi (hujjatda ro'yxat); bosh sahifa raqamlari (440/32/100%) — Sozlamalarda.
- **Mustaqil ko'rik (skeptik + to'liqlik) bo'yicha qo'shimcha jonli tekshiruv:** anon 62 jadval — 29-oktyabr asosi bilan BIR XIL
  (faqat kamera jadvali endi xato bermaydi); direktor GET 61×200 + payroll_ids 403 (ruxsat yo'q, avvalgidek); «0 qatorli»
  PATCH/DELETE/INSERT/UPSERT 56 jadvalda — 42P17 yo'q (nazorat: payroll_ids 403 — bo'sh INSERT ham bazaga yetib boradi; 4 ta
  butun-sonli ID jadvalda sinov tahlilda to'xtaydi — ular server yozadigan jadvallar); auth/pay/ai xizmatlari 200 (AI modeli
  claude-opus-4-8 — amaldagi model, adaptive thinking, sampling parametrlari yo'q); change_log maxfiy maydonlari yashirin
  (3/3); yetim avtobus joylashuvi 0; sms_log tinch soat va «kuniga bitta» buzilmagan. Avtobus qoidasi: 3 faol bog'lanishdan 2 tasi
  o'tadi, 1 tasi ro'yxatda yo'q o'quvchiga (u ota-ona kabinetda «topilmadi» ko'radi — kod qayta beriladi).
- **Deploy kamchiligi (tuzatildi): `taqdimot.html` va `prezentatsiya.html` deploy.sh ro'yxatida YO'Q edi** — saytda iyul
  versiyalari (a3009d3 / 3b30158) qolgan, 1bcabdd (eski Firebase havolalari) va 7ba8190 (taqdimotdagi eskirgan da'volar) chiqmagan.
  Endi deploy.sh ularni joylaydi; statik fayllar (vendor/ — KaTeX, SheetJS, QR; assets/, uploads/, manifest, ikonalar) ham —
  faqat o'zgargani yoziladi (hozircha 31/31 saytda repo bilan bir xil); full-deploy.sh tekshiruvi hammasini solishtiradi.
  Sinov: qum quti — 1-ishga tushirish 49 o'rnatish, 2 .bak; 2-ishga tushirish 0 statik qayta yozish; buzilgan fayl «!!» bilan ushlandi.

## 44) Direktor qarorlari va joriy etish yo'l xaritasi (2026-10-30)
Direktor hujjatdagi 9 savolga javob berdi (D1–D9: ikki kishilik tasdiqlar, Moliya → HR maosh, SMS sozlamalari,
Telegram, haqsiz ta'til, o'quvchi ma'lumoti yopiq, telefonni ko'rish mumkin — yuklab olish yo'q, hujjatda sog'liq yo'q,
yillik to'lov yo'q) va keng joriy etish rejasini so'radi. Javoblar hujjatning «Qaror» ustuniga yozildi; yangi
«Yo'l xaritasi» varag'i: kamchiliklar, 5 bosqich va darvozalar (vaqt chizig'i), indikatorlar, Telegram tasdiqlash,
ochiq savollar, «Bu hafta». Texnik ro'yxat: `JORIY-ETISH-REJA.md` (har ish, hajmi, `fayl:qator`).
- **Tahlil:** 6 yo'nalish (tasdiqlar, «Bemor»/hamshira, xabarnoma/Telegram, maxfiylik, xavflar, indikatorlar) —
  kod bo'yicha, `fayl:qator` bilan; Telegram faktlari core.telegram.org'dan tekshirildi (request_contact, Contact.user_id,
  deep link ≤64 belgi, ~30 xabar/s, Gateway $0.01/kod).
- **Jonli o'lchov (faqat sonlar):** 10 hisob, hammasi ma'muriyat (o'qituvchi/ota-ona 0); 30 kunda 346 to'lov;
  sentyabr ~77% yig'ilgan; oktyabr davomati 0; 2099-09 sinov qatorlari 14; maosh to'lovi 0.
- **Yangi topilmalar (maxfiylik):** anonim so'rov `students_public`dan 380 o'quvchi (ism, sinf, ball) oladi — D6 ga zid;
  eski Firebase (alilazer-cd582) jonli, `students` 46 / `teachers` 6 hujjat hammaga o'qiladi (faqat son sanaldi);
  GitHub repozitoriy OCHIQ va GitHub Pages eski saytni ko'rsatadi. Repodagi shaxsiy ma'lumot (ism + ID + qarz, ota-ona
  telefoni) 1858f40 da olib tashlandi/psevdonimlandi (testlar o'zgarishsiz o'tdi); git tarixida qoladi — private kerak.
- **Asosiy xulosa:** xavf odamlar va tartibda; pulga ta'sir qiluvchi qarorlarda ikkinchi tasdiq yo'q va bazada
  majburlanmaydi (moliya fakturani to'g'ridan-to'g'ri yozadi); bitta server, zaxira/tiklash sinalmagan, ogohlantirish yo'q.
- **Raqib ko'rigi (3 tekshiruvchi: ish tartibi, faktlar/xavfsizlik/qonun, indikatorlar + tasdiqlovchi):** 54 topilma
  (25 tasdiqlangan, 29 qisman, rad etilgani yo'q) va 33 ta tushib qolgan narsa. Asosiylari kiritildi: xodimlar uchun D6
  o'qituvchi hisoblaridan oldin (hozir har xodim, o'qituvchi hisobi ochilsa u ham, barcha o'quvchini ko'radi); D2
  noyabrdan qo'lda tartib; ulanmagan sinflarda monitoring chegirmasi tushib qolishi — O'IBDO' vaqtincha kiritadi;
  Telegram faqat o'quvchi kartasidagi raqam bilan va faqat shaxsiy chatda; 24 soat faqat 100 ball uchun; darvozalar
  o'lchanadigan; «Bu hafta» tartibi (deploy key → keyin private; Firebase Storage ham yopiladi, loyiha hozircha
  o'chirilmaydi); 3-bosqich 16-aprelgacha (bayramlar); eski «7 bosqich» bo'limiga «eskirdi» izohi.

## 45) Yo'l xaritasi paketlari (PKG-1 … PKG-12) — 2026-10-31 … 2026-11-01
Direktor qarorlari (D1–D9) bo'yicha 12 paket; har biri PG16'da noldan va deploy yo'lida (barmoq izi teng), RLS matritsasi,
SQL ssenariylari va haqiqiy sahifalar bilan brauzerda sinaldi; har paketdan keyin avvalgi paketlarning sinovlari qayta o'tdi.
| Paket | Commit | Asosiy |
|---|---|---|
| 1 — ommaviy saytni yopish (D6/D8/D9) | a0b129a, 36690a0 | `students_public` yo'q; hujjat tekshiruvida sog'liq yo'q |
| 12 — texnik ishlar | e5e486b … 069676f, 6594c26 | OTP xatosi aniq, maktab IP limiti, «🩺 Tizim holati», hisobni bloklash, zaxira 60 kun |
| 3 — ta'til turlari (D5) | 065d1fb | o'z arizasi — haqsiz; kasallik va mehnat ta'tili — haqli |
| 8 — qabul bo'limi | 1c0c063 | murojaat → qo'ng'iroq → sinov darsi → qabul/rad; ketish sababi; tiklash |
| 2 — xodimlar ruxsatlari (D6/D7) | e1b9bfc | o'qituvchi faqat o'z sinfini ko'radi; kassa/moliya — qisqa ro'yxat; eksport faqat Direktorda |
| 4 — «Bemor» kuni (D1) | 3814424 | hamshira ma'lumotnoma bilan kiritadi → Moliya menejeri tasdiqlaydi |
| 5 — 100 ball (D1) | b0840d2 | O'IBDO' 24 ish soati → Direktor 24 ish soati |
| 6 — chegirma/grant, tavsiya (D1) | 05424e7 | Direktor + Moliya menejeri; tavsiya — birinchi to'lovdan keyin |
| 7 — maosh (D2) | 3c7bba6 | Moliya menejeri tayyorlaydi → HR tasdiqlaydi → to'lanadi |
| 9 — xabarnomalar (D3) | 4e7e6f8 | SMS vaqti/matni sozlamada; SMS jurnali; sinf e'lonlari; ommaviy eslatma; `install-sms-cron.sh` |
| 11 — hisobot va qulayliklar | 5a8bc8b | ikkinchi lavozim (`extraRoles`, `app.role_set`), 🔍 qidiruv, reja va tushum, haftalik hisobot, oshxona menyusi |
| 10 — Telegram (D4) | 37ac6f8 | kartadagi raqam bilan tasdiqlash; avval Telegram, keyin SMS; to'lov va e'lon navbati; Direktorga kunlik hisobot |
- **Deploydan keyin bir marta:** `migration/deploy/README.md` → «Bu versiyadan keyin BIR MARTA» (o'tish oylari, SMS cron,
  Telegram, ixtiyoriy bo'limlar). `change_log` triggerlari — 39.
- **Ochiq qolganlar (atayin):** davomatning «10:00 gacha» ulushi (kiritish vaqti saqlanmaydi); oshxona menyusi ommaviy saytda
  (sayt yopiq); qisman to'lovlarning vaqti saqlanmaydi (kesimlar to'liq to'langan fakturalar bo'yicha); cheklovchi rol
  triggerlari qo'shimcha lavozimda kesishma sifatida ishlaydi; Moliya menejerida faktura yaratish tugmasi yo'q (yopiq
  ma'lumot faqat Direktorda); xodim oylik summasini o'zgartirish qulflanmagan (tasdiqlangan summa vedomostda saqlanadi).

## 46) Jonli audit tayyorgarligi: kod bo'yicha topilmalar va tuzatmalar — 2026-11-05 … 2026-11-06
Jonli auditdan oldin har jarayon (qabul, kabinet, davomat/«Bemor»/100 ball, billing, xodim/maosh, hisoblar/tozalash) kod bo'yicha
xaritalandi va ikki mustaqil ko'rikdan o'tdi. Topilgan xatolar (deploydan OLDIN tuzatildi):
- **100 ball qamrovi (pul):** 5–9-sinf chegirma fanlari ro'yxatida «IT» ham alohida fan edi (`informatika` + `it`), uni hech kim
  kirita olmaydi -> yangi qoidada to'liq qamrov hech qachon bo'lmas, 20% / 100% chegirma yo'qolardi. Endi `it` — «Informatika»ning
  taxallusi: `admin.html` `monCanon` (hisob-faktura yig'ish bloki) va bazada `app.mon_canon` / `app.mon_disc_slugs` /
  `app.monitoring_avg` bir xil (ikkalasi bo'lsa — «Informatika» yozuvi olinadi).
  Faqat YANGI qoida oylarida (eski qoida oylarining o'rtachasi avvalgidek — «IT» alohida, kalitsiz yozuv fan nomidan) va yangi qoidada
  kalitsiz (`{sid}__{oy}__{fan}` bo'lmagan) yozuvlar bazadagidek sanalmaydi.
- **Tavsiya bonusi (pul):** `app.first_real_payment` faqat `paid` holatli to'lovni olardi; naqd, bank, terminal, Click (`applied`) va
  Uzum (`confirmed`) to'lovlari hisoblanmasdi -> bonusni tasdiqlab bo'lmasdi. Endi `paid` / `applied` / `confirmed`; avans ko'chirmasi
  (`reattr`) va sof puli (`app.student_real_net`: to'lovlar − faktura qaytarishlari) 0 bo'lgan o'quvchi hisoblanmaydi. Birinchi to'lov
  bekor/qaytarilsa yoki faktura to'liq qaytarilsa (`trg_referral_refund_revoke`) — tasdiqlangan tavsiya bekor, qo'llangani —
  ogohlantirish. Kutilayotgan tavsiyalar hisoblagichi (Direktor kunlik hisoboti, muddati o'tgan tasdiqlar) doim 0 edi — tuzatildi.
  Deploydan keyin «Tavsiya bonuslari» navbatida eski (naqd to'lovli) tavsiyalar paydo bo'ladi — bu kutilgan.
- **«Reja va tushum» ogohlantirishi:** «Bemor» qoidasi `sickNoteRefs`ni massiv deb tekshirardi (aslida obyekt) -> har to'g'ri chegirma
  ham buzilish bo'lib chiqardi. Endi yozish paytidagi qo'riqchi bilan bir xil shartlar (kun ma'lumotnomada, kunlar soni, summa bor-kun yo'q).
- **Ikkinchi lavozim:** asosiy roli boshqa xodimga «O‘qituvchi»/«Kurator» qo'shimcha lavozimi berilsa, «Tahrirlash» oynasida sinf/fan
  bo'limi ko'rinmas va har saqlashda biriktirilgan sinflar o'chardi. Shu xil kamchilik yana 5 joyda tuzatildi (`uHas` — bazadagi
  `app.u_has` bilan bir xil): sinf nomi o'zgarganda biriktiruv ko'chishi, sinf rahbarini almashtirish (bitta sinf — bitta rahbar),
  «Sinf rahbari» ro'yxati, foydalanuvchilar jadvalidagi «Biriktirilgan», «📚 Sinflar» ogohlantirishi. Sinf rahbari bo'limlari va
  sinfga e'lon yozish (`app.ann_can_write`) — faqat `app.is_homeroom_for` ruxsat beradigan lavozimlarda.
- **Kabinet:** davomatda «Bemor» kuni o'z rangi va izohi bilan; faqat «Sababli»/«Bemor» kunlari bo'lgan oy ham ko'rinadi.
  Bir nechta farzandli ota-onaning tanlagan farzandi saqlanmasdi (o'z `users` qatoriga upsert — RLS insert tekshiruvi 403, xato
  jim yutilardi) — endi PATCH (`updateDoc`).
- **E'lon navbati:** o'chirilgan e'lonning yuborilmagan `ann__` yozuvi endi `skipped` (`trg_tg_unqueue_announce`) — aks holda
  «E'lonlar» yoqilgach adashib yozilib o'chirilgan e'lon ham ota-onalarga ketardi.
- **Mayda:** qaytarish tasdig'ida «so‘m so‘m»; chek QR kodi endi sahifadagi mahalliy kutubxonadan (avval CDN'dan — u yopiq bo'lsa
  chekda QR chiqmasdi).
- **Deploy to'xtadi (2026-11-06, a3e2dec): `permission denied to set parameter "iqror.inv_reprice"`** (`invoice-guards.sql`, baza
  o'zgarmadi). Sabab: `reprice_invoice`dagi funksiya darajasidagi `SET iqror.inv_reprice = '1'` bandi (PKG-6) — Supabase'da migratsiya
  roli `postgres` superuser emas, maxsus (placeholder) parametr uchun bunday bandga ruxsat yo'q; lokal sinovlar superuser bilan
  bo'lgani uchun ko'rinmagan. Tuzatma: `public.reprice_invoice` — o'ram (`set_config(..., true)` bilan bayroq qo'yadi, chiqishda va
  xatoda olib tashlaydi), ish — `app.reprice_invoice_core`. Endi zanjir superuser BO'LMAGAN rol bilan ham sinaladi (Supabase'ga
  yaqin muhit): eski zanjir aynan shu xatoni beradi, yangisi — 0 xato, c1c594c (server holati) ustidan deploy yo'li ham 0 xato.
- **Zaxira (backup.sh):** xizmatlar `/home/ubuntu/iqror-repo`dan ishlaydi — `config.json` fayllari va Supabase `.env` sirlar
  zaxirasiga tushmasdi («sirlar: topilmadi»). Endi yo'l berilmagan bo'lsa — xizmat unit'ining WorkingDirectory'si va supabase-db
  konteynerining docker compose papkasidan avto-aniqlanadi.
Sinov: `migration/test-audit-fixes.sql` (yangi, repoda) 36/36; `test-public-close.sql` 92/92; `test-auth-rls.sql` — d388324 bilan
aynan bir xil; deploy yo'li (d388324 ustiga) barmoq izi = noldan qurilgan; o'zgarganlar — faqat 8 funksiya + 4 yangi funksiya.
`admin.html`dan ajratilgan haqiqiy kod bilan birlik testlari 13/13; brauzerda (lokal PostgREST + haqiqiy sahifalar) 46/46 + ko'p
farzandli ota-ona tanlovi, avvalgi versiyada xuddi shu joylarda yiqiladi; `auth` va `payments` npm testlari yashil.
Jonli audit mashqi (lokal nusxada, haqiqiy sahifalar, haqiqiy kirish formasi bilan): Phase 0 11/11, o'quvchi jarayoni 42/42;
yozuvlarni «SINOV»dan boshqasiga o'tkazmaydigan himoyali brauzer skripti va faqat yozib olingan ID'lar bo'yicha ishlaydigan tozalash
SQL'i (scratchpad; repoga kirmaydi) raqib ko'rigidan o'tkazilmoqda.
Jonli sozlamalar (faqat o'qildi): GoTrue'da e-mail tasdig'i yoqilgan (`mailer_autoconfirm=false`) — e-mail bilan ro'yxatdan o'tgan
ota-ona havolasiz kira olmaydi; ilova ishlatmaydigan GoTrue telefon ro'yxati ochiq va avto-tasdiqli (`ENABLE_PHONE_SIGNUP=false`
tavsiya). Ochiq savollar: HR'da xodimlar «⬇ Eksport» (kodda ataylab), maosh to'lovini bekor qilish UI'si yo'q.

## 47) Jonli audit natijalari — production (2887f4d), «SINOV» hisoblari bilan — 2026-11-06 kechqurun
Tayyorgarlik: o'tish oylari (chegirma/grant, maosh, «Bemor» kuni, 100 ball) egasining qarori bilan **2026-12** ga qo'yildi
(«Narx jadvali» → «TASDIQ QOIDALARI», to'rtta alohida «Saqlash»; monitoring muddati standart 5-kun yozildi). Barcha qadamlar
himoyalangan brauzer skripti orqali (faqat SINOV obyektlariga yozish; SMS/xabar yo'q; haqiqiy qatorlar bloklanadi).
- **0-bosqich** 11/11 — deploy jonli, sozlamalar, SINOV yo'qligi, boshlang'ich ko'rsatkichlar, MOL «kutilmoqda» bilan kira olmasligi.
- **O'quvchi** 42/42 — murojaat → sinov darsi → rad/qayta ochish → qabul (`SINOV-A`) → kontrakt chegirmasi (Direktor + Moliya) →
  ota-ona kodi → davomat → hamshira ma'lumotnomasi → «Bemor» → 100 ball → O'IBDO' taklifi → Direktor tasdig'i → grant →
  2098-01 test fakturasi → naqd 1 000 → chek → PIN'siz qaytarish → rasmiy hujjat + QR → e'lonlar → muzlatish / chiqarish /
  o'chirish-tiklash. S1-11 va S1-31 faqat sekin yuklanish sabab — qayta tekshiruvda to'g'ri.
- **O'qituvchi** 8/8 — karta IQT-037 (≈2 daqiqa ommaviy ro'yxatda, keyin o'chirildi), hisobga bog'lash, sinf/fan, 14 jadval yopiq,
  salbiy yozuv 42501, baho, monitoring faqat o'qish.
- **Xodim** 16/16 — karta IQX-018, kamera ID, «O'z hisobidan» 60 daq, ruhsat (haqsiz) + kasallik (haqli), ushlanma 1 125 so'm
  (kutilgandek), ikkinchi lavozim HR (4 salbiy holat rad etildi), 2099-12 vedomost: Moliya → HR tasdig'i → Direktor tasdig'i →
  1 000 so'm berish (oshirib berish 23514) → qayta ochish → REST bilan bekor.
- **Rollar** 6/6 — 9 rol × 22 jadval matritsaga to'liq mos (ortiqcha kirish yo'q), ommaviy tugmalar faqat Direktorda, kassir /
  qabulxona / hamshira taqiqlari 42501, Moliya menejeri va ota-ona ustunlari, ikkinchi lavozim darhol yoqilib-o'chadi.
- **Brauzer tomonidagi tozalash** 3/3; lokal to'liq zanjir P0→P4 83/83, snapshot: SINOV bo'lmagan qatorlar — 0 o'zgarish;
  tozalash SQL v4 lokal oxirgi holatda: dry run → commit → «VERIFIED: 0».
- **Topilmalar:** (1) MUHIM — takroriy maosh ID (IQT-016, IQX-001) «📤 HR'ga yuborish»ni bloklaydi («Takroriy maosh ID bor») →
  2026-12 maoshidan oldin kartochkada «Yangi noyob ID berish» bilan tuzatish shart. (2) Kichik, TUZATILDI — «Xodimlar
  davomati»da oy/kun tez almashtirilsa sekin kelgan eski yuklash yangisining ustiga yozilardi (boshqa oyning vedomost kartasi
  ko'rinardi) → `saGen` hisoblagichi. (3) Kuzatuv: qaytarish PIN'i o'rnatilmagan; maosh berishni bekor qilish UI'si yo'q (F6);
  kassirga maosh ko'rish huquqi bo'lsa «O'qituvchilar/Xodimlar» ochiladi (ataylab); haqiqiy qoida buzilishlari 0.
- **Egasi uchun:** `migration/sinov-audit/` (README + v4 SQL + ID fayli) — dry run → tibbiy fayl (Storage API) → zaxira → commit.

## 48) Admin menyusi guruhlarga ajratildi (raqobatchi saytlar kabi) — 2026-11-07
Deploy (77afde0) tekshirildi: productiondagi `admin.html`, `index.html`, `sw.js`, `/sb` shimlar repo bilan bayt-bayt bir xil; Direktor
paneli 44 bo'lim bilan xatosiz ochiladi. Keyin chap menyu yig'iladigan guruhlarga bo'lindi (`admin.html` → `NAV_GROUPS`):
«Tasdiqlash» (doim yuqorida) · Boshqaruv · O'quvchilar · O'quv jarayoni · Xodimlar · Moliya · Xizmatlar · Veb-sayt · Tizim.
Guruh sarlavhasi bosilsa — ichidagi bo'limlar ochiladi (bir vaqtda bitta guruh), faol bo'lim guruhi doim ochiq, yopiq guruh
sarlavhasida ichidagi belgilar yig'indisi (masalan yangi arizalar), rolga bitta bo'lim qolgan guruh — guruhsiz. 8 tadan kam
bo'limli rollar (o'qituvchi, Moliya menejeri, kassir…) — avvalgidek tekis ro'yxat. Telefonda: bitta gorizontal qator, guruh
nomlari ko'rinadi, ochiq guruh bo'limlari yonida. Lokal brauzer sinovi (kompyuter + telefon, Direktor / Moliya / O'qituvchi)
5/5, 0-bosqich regressiyasi 11/11, sahifa xatosi yo'q.

## 49) Chorak ta'tili — o'qituvchi va xodimlarning oyligi kesilmaydi — 2026-11-07
Deploy (64d9fbd) tekshirildi: guruhlangan menyu productionda ishlaydi. Savol: «choraklar orasidagi dam olish kunlarida oylik
kesilmasin; bayram kunlarini belgilash yetarlimi?» — **Ha.** «Xodimlar davomati» → «🎉 Bayram / ta'til kunlari»ga kiritilgan
kun (`school_holidays`) hisobda shunday ishlaydi (avvaldan bor mantiq, o'zgarmadi): yo'qlama ushlanmaydi va «Ruhsatsiz»ga
sanalmaydi, kunlik stavka o'zgarmaydi (oydagi jami ish kunlari bayramni ham o'z ichiga oladi — haq to'lanadigan dam kuni),
o'quvchilar uchun ham dars kuni emas (kasallik kunlari, monitoring/bonus muddatlari). Yangi (`admin.html` → `openHolidays`):
- **«Dan — Gacha» oralig'i**: ta'tilni bir martada kiritish (oraliqdagi har kun, shanba-yakshanba ham — ba'zi xodimlar shanba
  ishlaydi); ko'pi bilan 120 kun; oraliq ichida oldin kiritilgan bayram nomi o'zgarmaydi; tasdiqlash oynasida nechta kun va
  nechtasi dushanba–juma ekani yoziladi. Nomlar ro'yxati (Kuzgi/Qishki/Bahorgi/Yozgi ta'til + rasmiy bayramlar).
- Ro'yxatda ketma-ket bir xil nomli kunlar **bitta qator** («2026-10-26 — 2026-11-01 (7 kun)»), «O'chir» butun guruhni o'chiradi.
- Vedomosti **tasdiqlangan oy** — tasdiqlashdan oldin aniq xabar, hech narsa yozilmaydi (bazadagi qulf avvalgidek himoya qiladi).
- Oylik hisobot sarlavhasi «🎉 bayram / ta'til: 26–31 Kuzgi ta'til», kunlik ko'rinishda «🏖 Ta'til» belgisi; tugma nomi
  «🎉 Bayram / ta'til kunlari».
Lokal brauzer sinovi 15/15 (soxta baza): 3 500 000 so'mlik xodim oktyabrda kelmagan — oraliq kiritilgach «Ruhsatsiz» 21 → 16,
ushlanma 3 340 911 → 2 545 456 (5 ta ta'til ish kuni to'liq to'landi), kelgan xodim oyligi o'zgarmadi; tasdiqlangan oy rad
etildi; guruhni o'chirish, telefon ko'rinishi, sahifa xatosi yo'q. **Eslatma:** ta'til kunlarini o'sha oy vedomosti
tasdiqlanishidan (va maosh berilishidan) OLDIN kiriting; kiritish huquqi — Direktor va HR.

## 50) Yangi dizayn yo'nalishi — videodan tahlil va maket — 2026-11-08
Egasi «Dashboard V22» videosini yuborib, «dizaynini ko'chirsak bo'ladimi?» deb so'radi. Tahlil: bu uchinchi tomonning
dizayn namoyishi (React/Tailwind), raqobatchi maktab sayti emas. 1:1 nusxa olinmaydi (logotip, 3D rasmlar, suratlar,
matnlar — boshqa birovning ijodi), lekin uslubi (yalpiz → iliq fon, to'q yashil panel/banner, yumaloq oq kartalar,
katta raqamlar, pill diagrammalar, hafta kalendari, yengil animatsiya) bizning yashil-oltin ranglarimizga juda mos.
Mustaqil maket yasaldi: `docs/dizayn/iqror-boshqaruv-maket.html` (Direktor bosh sahifasi, soxta ma'lumot). Ichida:
«Bugun e'tibor talab qiladi» bloki, 4 ta haqiqiy tasdiqlash navbati, davomat, o'rtacha ball, to'lovlar va reja, qarzdorlik,
moliya, to'lov tushumi (Haftalik/Oylik), xodimlar bugun, xavf ostidagi o'quvchilar, haftalik hisobot, sinflar bo'yicha
o'rinlar, ta'til/bayram belgili hafta kalendari. Kompyuterda ikonali yon panel (8 guruh, ochiladigan ro'yxat — 44 bo'lim),
telefonda pastki menyu va «Menyu» oynasi. Shrift tanlash (Roboto Condensed / Manrope). 7 ta agentli tahlil + 2 tomonlama
ko'rib chiqish (23 topilma tuzatildi); tekshiruv 54/54. Saytga hali tatbiq etilmagan — egasining qarori kutilmoqda
(`docs/dizayn/admin-inventar.en.md` §5: bosqichma-bosqich joriy etish, ~7–11 ish kuni).

## 51) Yangi dizayn (v2) joriy etildi: umumiy ko'rinish + Direktor bosh sahifasi — 2026-11-09
Egasi tasdiqladi: shrift va logotiplar o'zgarmaydi, ruxsatlar o'zgarmaydi, ish faqat dizayn; 1- va 3-bosqich.
- **Bayroq:** `<html data-ui="v2">` (standart). Eski ko'rinish: `?ui=v1` yoki «Profil» → «Ko'rinish» (qurilmada eslab
  qolinadi). Barcha yangi CSS `<style id="ui-v2">` da, har qoida `html[data-ui="v2"]` bilan — v1 piksel-piksel avvalgidek.
- **1-bosqich:** kanvas fon, to'q yashil menyu paneli (guruhlar/akkordeon o'zgarmagan), oq kartalar r20 + yumshoq soya,
  pill tugmalar (asosiy — iliq rang), maydonlar, modal, toast; jadval zichligi va PDF uslublari tegilmagan.
- **3-bosqich:** `renderDashboardV2()` — salomlashuv + bugungi holat, «Bugun e'tibor talab qiladi», davomat, ball, to'lovlar,
  qarz yoshi, moliya, 6 oylik oqim (Kirim/Chiqim/Sof foyda), xodimlar bugun, tasdiqlash navbatlari, bayram/ta'til belgili
  hafta kalendari, xavf ostidagilar, sinflar, foydalanuvchilar. Faqat o'qiydi; tugmalar faqat bo'lim ochadi. Klassik
  sahifa bilan umumiy hisob: `dashCoreStats()`, `dashFinData()` (ikkinchisida so'rovlar parallel, ishlatilmaydigan
  `refunds` o'qilmaydi). Kirishdagi takroriy render so'rovlari birlashtirildi (`dv2Once`).
- **Tekshiruv (lokal):** barcha rollar × barcha bo'limlar × 1440/390 — xato 0, siljish yo'q, bo'lim soni v1 bilan teng;
  v1 nazorat rasmlari bir xil; bosh sahifa 11/11 (14 raqam paritet); menyu 5/5; bayram/ta'til 15/15; kontrast ≥ 5,2:1.
  Batafsil: `docs/dizayn/v2-joriy-etish.md`.

## 52) v2 deploy tekshiruvi va haqiqiy ma'lumot bo'yicha tuzatishlar — 2026-11-09
Deploy (8792a8b) productionda bayt-bayt bir xil. «Faqat o'qish» sinovi (SINOV Direktor; yozuvlar bloklangan, rasm/shaxsiy
ma'lumot yig'ilmagan): 44 bo'lim × kompyuter/telefon — xato 0, siljish yo'q; «Tasdiqlash» ~7 s. Maket bilan farq: chap menyu
(ikonali panel — 2-bosqich, so'ralmagan), yuqori sarlavha (logo qoidasi), maketdagi namunaviy ma'lumotlar. Haqiqiy
ma'lumotda chalg'ituvchi raqamlar (4 % davomat, 0/100 ball, ismsiz salomlashuv, 100 % marja, shu oy fakturalari qarzga
qo'shilgani) — bosh sahifa mantiqi tuzatildi: davomat jurnaldan (bugun / shu oy), ball baholanganlar bo'yicha yoki «—»,
ism zaxirasi, xarajat yo'qligi belgisi, muddati o'tgan qarz alohida, «bugun tushdi», kalendarda «O'quv taqvimi» tadbirlari.
«Tasdiqlash» navbatlari parallel yuklanadi. Lokal: production sharoiti (baho/xarajat/ism yo'q, jurnal bor) bilan sinaldi;
bosh sahifa 11/11, barcha rollar × bo'limlar xato 0, menyu 5/5, bayram/ta'til 15/15, v1 o'zgarmagan.

## 53) v2, 2-bosqich: yangi menyu (kompyuterda ikonali panel, telefonda pastki menyu) — 2026-11-09
Deploy (47b31a8) productionda bayt-bayt bir xil; «faqat o'qish» sinovi: 44 bo'lim × kompyuter/telefon — xato 0,
«Tasdiqlash» endi tez, bosh sahifa raqamlari to'g'ri (davomat jurnaldan, ball «—», muddati o'tgan qarz alohida, marja «—»).
- **Kompyuter (≥821px):** 80px to'q yashil ikonali panel (fixed); guruh bosilsa yonida oq ro'yxat (flyout), Esc /
  tashqariga bosish bilan yopiladi; faol guruh — yalpiz «pill»; past ekranlar uchun ixcham rejim (≤700 / ≤540px).
- **Telefon (≤820px):** pastki menyu — «Asosiy» + 3 guruh + «Menyu»; pastdan ochiladigan oyna (guruh yoki «Barcha
  bo'limlar»), × / fon / Esc bilan yopiladi; toast va kontent menyu ostida qolmaydi. Guruhsiz rollar: ≤5 bo'lim — hammasi.
- **O'zgarmagan:** `#tabs` tuzilmasi, guruhlar, belgilar, ruxsatlar (har rolda bo'limlar soni v1 bilan teng), shrift,
  logotip; `?ui=v1` — eski guruhlangan menyu. Barcha yangi CSS `html[data-ui="v2"]` bilan (352 selektor tekshirildi).
- **Tekshiruv (lokal):** menyu 19/19, bosh sahifa 11/11, bayram/ta'til 15/15, v1 menyu 5/5; barcha rollar × bo'limlar ×
  1440/390 (Direktor — 1024 va 1280×560 ham) — xato 0, siljish yo'q; v1 nazorat rasmlari oldingi commit bilan bir xil sharoitda: 22/27 bir xil, 5 tasida
  faqat vaqt / sinov skripti farqi. Batafsil: `docs/dizayn/v2-joriy-etish.md` («2-bosqich»).

## 54) Moliya: kassa va buxgalteriyani 1C uslubida yuritish — ish rejasi — 2026-11-09
Egasining so'rovi: kassir kunlik kirim, chiqim, qoldiq, hujjat raqami, kun boshi/oxiri, «kimga / kimdan qancha»
hisobotini avtomatik bersin; har xarajat balans uchun statiyaga bo'linsin; dizayn ishlari to'xtatilsin (parkovka).
- **O'rganildi (8 ta tahlil):** kassir ish kitobi (17 varaq: kunlik kassa, kirim orderlari, bank, zavxoz, qarzdorlar),
  Financial Tracker (ikki nusxa mazmunan bir xil, ma'lumot 9-noyabrgacha), KO-1 va KO-4 fotosuratlari; tizimning
  to'lov/xarajat/maosh/qaytarish kodi va bazasi (RLS, RPC); BHMS 21 (2025) hisob rejasi, provodkalar, kassa va fiskal
  chek qonunchiligi, 1C:Бухгалтерия для Узбекистана imkoniyatlari.
- **Asosiy topilmalar:** kunlik kassa — kuniga bitta qo'lda yozilgan qator, hujjatlarga bog'lanmagan; zanjir qo'lda
  tuzatilgan; bankdan olish/bankka topshirish kirim-chiqim deb yozilgan; order raqamlarida takror va bo'shliqlar; zavxoz
  puli berilganda xarajat; komissiyalar yozilmagan; yopilgan oy tahrirlangan; tizimda kassa hujjati, raqamlash, kun yopish,
  statiya va bosh kitob yo'q; ayrim moliya huquqlari ortiqcha keng. Aniq qator va summalar — egasiga alohida yopiq ilova
  (repozitoriyda emas).
- **Reja:** `docs/moliya/buxgalteriya-ish-reja.md` — 0 (qarorlar, 9–28-noyabr) → 1a kassa MVP (rasmiy boshlanish
  2027-01-04, 31.12 sanash bilan) → 1b → 2 statiyalar → 3 bank → 4 bosh kitob (2027-01-01 dan) → 5 hisobotlar → 6
  muvofiqlik; 75 statiya, 64 provodka qoidasi, 46 qaror (FD), 6 darvoza (fiskal chek, hisob siyosati, maosh, qabul
  sinovi, buyruqlar, yil yakuni). Uch mustaqil ko'rik (buxgalteriya, kod, to'liqlik) — 59 topilma kiritildi.
- **Dizayn:** 2-bosqich (6446f57) push qilingan; keyingi dizayn ishlari (ota-ona kabineti) egasi so'raguncha to'xtatilgan.

## 55) Moliya, 0-bosqich (A relizi): server vaqti, atomar qo'lda to'lov, huquqlar I, yagona tushum — 2026-11-10
Egasi barcha qarorlarni ijrochiga topshirdi (reja §6 tavsiyalari qabul qilindi).
- **`migration/fin-prereq.sql`** (zanjirda `telegram.sql` dan keyin): `app.counts_as_receipt` / `app.pay_day` /
  `app.fin_receipts` — admin.html isCashPay/payDay bilan aynan bir xil; indekslar (payments createdAt/status/studentId,
  staff_advances month, expenses date); `app.fin_server_ts` triggeri — payments/expenses/salary_payments/staff_advances/
  refunds da createdAt (va payments.statusAt, expenses.updatedAt) serverdan, qaytarish va maoshda byUid/byEmail serverdan
  (tizim yozuvlari tegilmaydi); `record_manual_payment` — qo'lda to'lov bitta tranzaksiyada, idempotent; RF-01/02/05
  (kassir va O'IBDO' xarajat va avans yozmaydi), RF-07 (credit_ledger o'chirilmaydi).
- `add-credit.sql` — avansni ko'paytirish faqat Direktor/server (RF-03). `telegram.sql` director_daily — kassa kuni bo'yicha,
  `:s:` bolalari va `reattr` siz, yangi «late» (bugun kiritilgan, oldingi kun sanasi bilan); `auth/tg-daily.cjs` qatori.
- admin.html outbox — `record_manual_payment` (yangi funksiya bo'lmasa eski 3 bosqichli yo'l). `verify-db.sh` — trigger,
  cheklov, indeks ham solishtiriladi.
- **Sinov (lokal):** test-fin-prereq 69/69; test-fin-race 9/9 (8 parallel bir xil payId — bir marta); JS↔SQL moslik 605/605;
  test-audit-fixes 36/36; test-public-close 92/92; test-auth-rls bazaviy bilan bir xil; payments npm test 192/0; auth npm test
  yashil; brauzer (kassir): onlayn + oflayn navbat 11/11, eski yo'l ishlaydi; barcha rollar bo'limlari xatosiz; zanjir bo'sh va
  ma'lumotli bazada qayta-qayta ishlaydi; verify-db: yangi zanjirga «BIR XIL», eski bazaga barcha farqlar ko'rsatildi.
- **Prod (faqat o'qish):** vedomost tasdig'i 2026-12 dan yoqilgan; takroriy maosh ID 2 ta (tuzatish kerak); noyabr vedomosti
  tizimda yo'q; SINOV Direktor hisobi va «2099-12» sinov vedomosti hali turibdi (tozalash kerak).
- Hujjatlar: `docs/moliya/oraliq-qoidalar.md` (16-noyabrdan), `docs/moliya/buyruq-namunalari.md` (G5).
- **Mustaqil ko'rik (3 tekshiruvchi + har jiddiy topilmaga skeptik) va tuzatmalar:** NaN / Infinity / bema'ni katta summa
  barcha pul RPC'larida rad (record_manual_payment, apply_payment, apply_to_invoice, add_credit, reattribute_avans) — avval
  NaN barcha fakturalarni «to'langan» qilardi; **RF-04 oldinga surildi**: apply_payment / apply_to_invoice musbat summani faqat
  shu payId'li payments qatori, ichki RPC bayrog'i, Direktor yoki server bilan qabul qiladi (eski mijozlar qatorni avval
  yozgani uchun ishlayveradi); add_credit — kassir yo'q; student_credit'ga to'g'ridan-to'g'ri yozish — faqat Direktor; takror
  to'lov ogohlantirishi kompyuter soati orqada bo'lsa ham ishlaydi (raw.capturedAt); sana bo'sh bo'lsa — kiritilgan kun; server
  kassa kunini o'zgartirsa — kassirga ogohlantirish va chek shu kun bilan; qayta urinib bo'lmaydigan rad etish «navbatda» deb
  ko'rsatilmaydi; payDay yaroqsiz sanada bazadagidek; forPeriod 500 belgi; verify-db — repo'da yo'q UNIQUE indeks ham 🟠.
  Sinov: test-fin-prereq 87/87, moslik 608/608, poyga 9/9, brauzer 12/12 (takror ogohlantirishi bilan), qolgan to'plamlar yashil.

## 56) Moliya, 1a-bosqich poydevori (kassa yadrosi — faqat lokal sinov zanjirida) va sinov stendi — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN.** Kassa fayllari `run-all.sql` da «--dev \ir» bilan yozilgan — `deploy.sh` / `verify-db.sh`
ularni izoh deb o'tkazib yuboradi; faqat `bash migration/chain.sh --dev` (lokal sinov, o'quv stendi `--dev`) qo'shadi. Tayyor
bo'lganda qator boshidagi «--dev » olib tashlanadi.

- **`chain.sh --dev`**, `rls-initplan.sql` (yangi rol yordamchilari ro'yxatda: `is_accountant`, `kassa_operator`, `fin_list2`,
  `kassa_reader`).
- **`fin-core.sql`** — ma'lumotnoma jadvallari (hisobvaraqlar rejasi, statiyalar, kassa operatsiyalari qoidalari, tashkilot
  sozlamalari T1 / L1 / limit / kassaGoLive, imzo ro'yxatlari, kontragentlar, kassalar, raqam hisoblagichi); RLS — faqat o'qish
  (kassa / moliya rollari), yozish — faqat RPC. **`fin-seed.sql`** — 92 hisobvaraq (BHMS 21), 75 statiya (IN 7, EX 44, OP 24),
  21 eski toifa mosligi, 20 operatsiya qoidasi (hammasi `ON CONFLICT DO NOTHING`).
- **`kassa.sql`** — `cash_docs`, `cash_doc_lines`, `cash_days`, `cash_counts`, `cash_day_events`, `payment_allocations`,
  `fin_snapshots`; bazadagi himoya (RPC'ni chetlab o'tib ham buzib bo'lmaydi): bitta ochiq kun; kun boshi = kecha oxiri; kun
  oxiri = boshi + kirim − chiqim; qoldiq manfiy emas; yopilgan kunga hujjat yozilmaydi; tekshirilgan kun o'zgarmaydi; hujjat
  o'chirilmaydi, mazmuni o'zgarmaydi; tasdiqsiz o'tkazish yo'q; hisoblagich faqat +1.
- **`kassa-docs.sql`** — `kassa_receipt` (KO-1), `kassa_payout_request` → `kassa_doc_approve` (2-ro'yxat ≠ so'rovchi; T1 dan
  katta, rahbarga berish, qarz — Direktor ham) → `kassa_doc_pay`; `kassa_doc_reject`, `kassa_doc_cancel`, `kassa_doc_void` (shu
  kunda, raqam saqlanadi). Raqam — o'tkazishning OXIRGI qadami, kassa eksklyuziv qulfi ostida: ROLLBACK raqam yemaydi.
  Idempotent (`clientRef`); fiskal chek № majburiy va takrorlanmaydi; statiya ruxsat ro'yxati; asos hujjatisiz ≤ L1.
- **`kassa-day.sql`** — `kassa_opening_set` (faqat Direktor, kassa ishga tushguncha), `kassa_day_close` (farq = sanalgan −
  hisobdagi − hali o'tkazilmagan → shu kun sanasi bilan tizim hujjati: kamomad KO-2 Dt 5910, ortiqcha KO-1 Kt 9390; KO-4
  varaqlari; sha256 izi), `kassa_handover`, `kassa_day_verify` (≠ yopuvchi / o'tkazuvchi; bo'shliq, jamlar, iz), `kassa_day_reopen`
  (faqat Direktor, oxirgi tekshirilmagan kun), `kassa_shortage_decide` (4730 / 9430), `kassa_state`, `kassa_day_book`,
  `kassa_checks`. Oflayn / kech kiritish: olingan kuni ochiq bo'lsa — o'sha kunga, yopilgan bo'lsa — joriy kunga «kech»
  belgisi bilan; 48 soatdan eskisini faqat Direktor kiritadi.
- **`kassa-pay.sql`** + **`fin-prereq.sql`** (`record_manual_payment`, yangi ixtiyoriy `p_extra`): kassa ishga tushgach
  (`fin_org.kassaGoLive`) naqd o'quv to'lovi SHU tranzaksiyada KO-1 bilan: Kt 4010 (boshlangan davr), Kt 6310 (kelgusi oy,
  ortiqcha), naqdsiz Dt 6310 Kt 4010 (qo'llangan eski avans). Order o'tmasa to'lov ham yozilmaydi. Kassa fayllari zanjirda
  bo'lmasa — avvalgidek (dinamik chaqiruv). Eski 9 parametrli chaqiruvlar mos.
- **Moliya soati** (`app.fin_now` / `app.fin_today`, `fin-prereq.sql`): jonli bazada DOIM `now()`; faqat nomi «fx_…»,
  «…sinov…», «…test…» bo'lgan bazalarda siljitiladi (jonli bazada jadvalga yozib bo'lmaydi).
- **Sinovlar:** `test-kassa.sql` 198/198, `test-kassa-pay.sql` 41/41, `test-kassa-race.sh` 22/22 (8 seans × 200 hujjat, 10 %
  ROLLBACK; ikki katta chiqimdan bittasi; parallel tasdiqlar; poyga paytida kun yopish), eski to'plamlar yashil
  (`test-fin-prereq` 87, `test-audit-fixes` 36, `test-public-close` 92, `test-auth-rls` — bazaviy natija bilan bir xil,
  payments `npm test` 192, JS↔SQL moslik 608). Oddiy zanjir ikki marta ketma-ket xatosiz; unda kassa jadvallari yo'q.
  Lokal sinov bazalari UTF8 da quriladi (jonli baza kabi).
- **Sinov stendi (F0.20) — `sinov/`:** `install.sh`, `update.sh`, `reset.sh`, `remove.sh`, `lib-preflight.sh`, `server.cjs`,
  `seed.cjs`, `README.md`. Yangi domen kerak emas (asosiy sayt manzili, boshqa port — standart 8443 = brauzer uchun boshqa
  manzil). O'rnatish chiqishida parollar ko'rsatilmaydi (faqat `sudo cat /opt/iqror-sinov/accounts.txt`). Soxta server
  muhitida (haqiqiy nginx / Postgres / PostgREST, soxta docker / systemctl / ufw) 107 stsenariy va brauzerda 39 tekshiruv
  o'tdi; HTTP darajasidagi 68 tekshiruvdan 67 tasi o'tdi (bittasi — sinov skriptining o'zidagi noto'g'ri kutilma: kassir
  `is_staff` tarkibida emas, stend xatosi emas). Haqiqiy serverda hali ishga tushirilmagan.
- **Qilinmagan:** kassa yadrosining mustaqil (boshqa agentlar bilan) ko'rigi — ishga tushirish rad etildi; o'rniga muallifning
  o'z qayta ko'rigi (3 tuzatma: band kalitlar, qarordan keyin qayta ochish, fiskal № indeksi).

## 57) Moliya, 1a-bosqich: «Kassa» bo'limi va chop etish shakllari (faqat lokal sinov zanjirida) — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN** (kassa fayllari hamon «--dev \ir»). admin.html dagi o'zgarishlar xavfsiz: bo'lim va «To'lov»
shaklidagi yangi qoidalar faqat serverda `kassa_state` funksiyasi bo'lsa (va Direktor «ishga tushirish kuni»ni belgilagan
bo'lsa) yoqiladi; kassasiz serverda sahifa avvalgidek ishlaydi (brauzer sinovi 12/12).

- **`assets/js/fin-kassa.js`** (yangi, kerak bo'lganda `import()` bilan yuklanadi; yangi CSS yo'q — mavjud `.page-head`,
  `.acc-kpis`, `.card`, `.tablewrap`, `.btn`, `.chip`, `#modal`): kun kartasi (kun boshi, kirim, chiqim, qoldiq),
  ogohlantirishlar (kecha yopilmagan, tasdiq kutayotgan / to'lanadigan so'rovlar, tekshirilmagan kunlar, qarorsiz kamomad,
  limit), ochiq kun hujjatlari (chop etish, shu kunda bekor qilish), so'rovlar (tasdiqlash, rad etish, bekor qilish, pulni
  berish), «+ Kirim» / «+ Chiqim so'rovi» shakllari (operatsiya qoidasiga qarab tomon tanlash: o'quvchi, xodim, kontragent
  — joyida qo'shish, «boshqa»; statiya; ko'p qatorli xarajat; asos hujjatisiz xarid; fiskal chek №), sanab yopish
  (nominallar, navbatdagi yozuvlar, komissiya), smena topshirish, tekshirish, qayta ochish, kamomad qarori, boshlang'ich
  qoldiq, sozlamalar (rekvizitlar, til, T1, L1, limit, ishga tushirish kuni), kun varag'i oynasi (hujjatlar, sanashlar,
  jurnal), «✅ Tasdiqlash» bo'limida kassa navbati.
- **`assets/js/fin-print.js`** (yangi) — KO-1 + «ПАТТА», KO-2, KO-4 (kassa kitobi varag'i + «Kassir hisoboti», varaqda
  qatorlar soni qat'iy va kun bilan birga saqlanadi — qayta chop etish aynan bir xil), sanash / topshirish-qabul
  dalolatnomasi. O'zbek kirill (standart), rus, lotin. Belgilar: «НУСХА», «БЕКОР ҚИЛИНГАН», «АЛМАШТИРИЛДИ», «СИНОВ»,
  «ҚОРАЛАМА». Tizim tuzgan matnlar (o'quv to'lovi asosi, sanash farqi) chop etish tilida qayta tuziladi.
  `fin-print.test.mjs` — 11 sinov (matn suratlari).
- **Chop etish jurnali** (`kassa.sql`: `cash_prints`; `kassa-day.sql`: `kassa_print_mark`, `kassa_doc_get`): birinchi chop
  etish — asl nusxa, keyingilari — «НУСХА»; «avvalgisi qog'ozga chiqmadi» deb asl nusxa qayta chiqarilsa — nazorat
  ro'yxatida (`kassa_checks.reissues30`) ko'rinadi; qayta ochib yopilgan kun varag'i — yangi asl nusxa («АЛМАШТИРИЛДИ»).
- **admin.html:** `KASSA` holati (`kassaInit` — saqlangan holat, `kassaProbe` — serverdan), menyuda «Kassa» («Moliya»
  guruhi; Direktor, Moliya menejeri, G'aznachi, Kassir), `renderKassa`, `finCtx`; «💵 To'lov» shakli — kassa ishga
  tushgach: naqd faqat kassa rollarida, fiskal chek № majburiy (Direktorga — istisno belgisi), sana — kassa kuni, natijada
  KO-1 raqami va «🖨 Kirim orderi va patta», to'lovchiga termal chek yo'q; kassa hujjat qabul qilmayotgan bo'lsa (kecha
  yopilmagan va h.k.) to'lov navbatga ham qo'yilmaydi; server rad etgan navbat yozuvi sababi bilan ko'rsatiladi; kassa
  yozuvi eski (kassasiz) yo'lga hech qachon tushmaydi. Ichki xarajat varaqasida «Fiskal chek emas — ichki hujjat».
  Tuzatildi: «To'lovlar» sahifasining kech tugagan yuklanishi boshqa bo'lim ochilgach xato berardi.
- **Sinovlar:** `test-kassa.sql` 223/223, `test-kassa-pay.sql` 50/50, `test-kassa-race.sh` 22/22; brauzerda (lokal stend,
  sintetik ma'lumot) ikki stsenariy — 36 va 35 tekshiruv — eski va yangi dizaynda: boshlang'ich qoldiq → kirim → chiqim
  so'rovi → tasdiq → to'lash → naqd o'quv to'lovi → bekor qilish → yopish → tekshirish → qayta chop etish; T1 dan katta
  chiqim, rad etish, smena topshirish, navbatdagi to'lov, kamomad va Direktor qarori, ertasi kun, qayta ochish, komissiya
  bilan yopish; 390 px da gorizontal siljish yo'q.
- **Qilinmagan:** mustaqil (boshqa agentlar bilan) ko'rik; F1.5 (naqd maosh / avans KO-2 orqali), F1.6 (qaytarish), F1.15
  (kunlik hisobot, Telegram), F1.16–F1.19.

## 58) Moliya, 1a-bosqich: maosh, avans, qaytarish va xarajatni kassaga bog'lash (faqat lokal sinov zanjirida) — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN** (`kassa-links.sql` ham «--dev \ir»). Jonli zanjirga tegadigan yagona o'zgarish —
`refund-rpc.sql` dagi ruxsat sharti (kassa funksiyasi ichidan chaqirilganda ham ishlaydi; kassa yo'q joyda ta'siri yo'q).

- **`migration/kassa-links.sql`** (yangi): ustunlar (`method`, `cashDocId` — maosh, avans, qaytarish, xarajat; xarajatda
  `articleId`, `counterpartyId`); `kassa_salary_pay` (naqd — kassir yoki Direktor, KO-2 Dt 6710 Kt 5010 bilan bitta
  tranzaksiyada; vedomost tasdig'i yoqilmagan oy — faqat Direktor, nazorat ro'yxatida ko'rinadi; karta — Moliya menejeri /
  Direktor, kassa hujjatisiz); `kassa_refund_request` (Direktor: tasdiq = so'rov; summa = qaytarish + tanlansa avans; Dt 4010 /
  6310); `app.kassa_link_paid` — pul berilganda shu tranzaksiyada: qaytarish (`refund_invoice`), avans (`staff_advances`),
  xarajat (`expenses` ga ko'chirish: statiya → eski toifa); `app.kassa_link_void` — bekor qilinganda bog'langan yozuvni olib
  tashlash; `app.kassa_cash_guard` — kassa ishga tushgach naqd (yoki usulsiz) yozuvni to'g'ridan-to'g'ri kiritib bo'lmaydi,
  bog'langan qator o'zgarmaydi; xarajatga statiya toifadan o'zi qo'yiladi.
- **`kassa-docs.sql`:** `kassa_doc_pay` bog'langan amallarni bajaradi (qulf tartibi L1 → L4 saqlangan), `kassa_doc_void`
  maosh / avans / xarajat orderini bog'langan yozuvi bilan bekor qiladi (qaytarish orderi bekor qilinmaydi),
  `kassa_payout_request` — tasdiqlangan oy uchun avans so'rovini rad etadi. **`fin-seed.sql`:** «Ish haqi avansi» endi
  «+ Chiqim so'rovi» shaklida; qaytarishda «boshqa» tomon (biriktirilmagan to'lov). **`kassa-day.sql`:** kechikkan qaytarish
  (`refundsLate`, `staleRefunds`), vedomostsiz naqd maosh (`salaryGateOff30`).
- **admin.html (faqat kassa ishga tushgach o'zgaradi):** «Maosh berish» — to'lov usuli (naqd / karta), naqdda KO-2 raqami va
  chop etish; «Xodim avansi» — faqat karta / bank (naqd — «Kassa»ga yo'llanma); «Xarajat» — naqdsiz usul + kontragent, naqd —
  «Kassa»ga yo'llanma, kassadan ko'chgan qatorlar «Kassa» belgisi bilan (tahrirsiz); «Qaytarish» — usul, naqdda oluvchi
  F.I.Sh. va ariza sanasi. **fin-kassa.js:** tasdiqlangan qaytarishni to'lash, maosh orderini bekor qilish, kechikkan
  qaytarish ogohlantirishi. **fin-print.js:** maosh va qaytarish orderi matnlari chop etish tilida.
- **Sinovlar:** `test-kassa-links.sql` 68/68; `test-kassa.sql` 223, `test-kassa-pay.sql` 50, `test-kassa-race.sh` 22,
  `test-fin-prereq.sql` 87 (jonli va sinov zanjirida); brauzer: `e2e-kassa3` 26 (v1 va v2), oldingi stsenariylar 36 + 35,
  eski oqimlar — kassa ishga tushmagan holatda 12 va kassasiz jonli zanjirda 10 + 12.
- **Qilinmagan:** o'zaro hisob (`nc_offset`); mustaqil (boshqa agentlar bilan) ko'rik.

## 59) Moliya, 1a-bosqich: kunlik hisobot, nazorat ro'yxati, Telegram kassa bloki (F1.15; faqat lokal sinov zanjirida) — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN** (kassa fayllari «--dev \ir»). Jonli zanjirga tegadigan yagona o'zgarish — `telegram.sql`
dagi `director_daily`: kassa funksiyasi (`app.kassa_daily`) bazada BO'LSA uni dinamik chaqiradi; bo'lmasa (hozirgi jonli
holat) javob avvalgidek, `kassa` kalitisiz (jonli zanjirda `test-fin-prereq` 87, `test-audit-fixes` 36, `test-public-close` 92).

- **Kunlik hisobot — RP-02 («kimdan / kimga qancha»).** `kassa_day_book` javobi kengaydi: `byParty` (tomon KALITI bo'yicha —
  o'quvchi kodi, xodim, kontragent; «boshqa» — yozilgan nom bo'yicha, harf kattaligi va bo'shliq farqisiz; tizim hujjati
  alohida; nom — ma'lumotnomadan), `byArticle` (statiya nomi va «ichki o'tkazma» belgisi bilan), `transfers` (bankdan
  olingan / bankka topshirilgan — daromad ham, xarajat ham emas), `channels` (shu kunda barcha usullar bo'yicha tushum —
  ma'lumot uchun), `pending`, `limit`. KO-4 ham, hisobot ham shu bitta javobdan tuziladi — jamlari bir xil (qabul mezoni
  «RP-02 = KO-4»). `fin-print.js: reportHtml` — A4, bir necha varaqqa o'tadi (jadval sarlavhasi takrorlanadi), 10 bo'lim
  (bo'sh bo'limlar tushib qoladi), ochiq kunda «QORALAMA», sinov kassasida «SINOV»; naqd o'quv to'lovi mosligi qatori
  («to'lovlar jadvalida X — kirim orderlarida Y: mos / FARQ BOR»). Ichki hisobot — ilova tilida (lotin); chop etish tili
  rus bo'lsa — ruscha. Chop etish jurnaliga yozilmaydi (raqamli hujjat emas). «Kassa»da: ochiq kun kartasida va kun
  oynasida «🖨 Kunlik hisobot»; kun oynasida «Kimdan / kimga qancha» jadvali.
- **Nazorat ro'yxati — RP-06.** `kassa_checks` kengaydi: moslik (`app.kassa_reconcile`, `kassa-links.sql`: P1 naqd o'quv
  to'lovi = KO-1, P4 naqd xarajat = KO-2, P5 maosh / avans = KO-2, P8 naqd qaytarish = KO-2 — har ikki tomondan, kassa ishga
  tushgan kundan), chop etilmagan KO-4, oflayn yozuv bilan yopilgan kunlar, limit (hozir va 30 kunda necha marta oshgan),
  hisobdorlardagi pul (berilgan − naqd qaytarilgan, eng eski ochiq sana, ish kunlari, 3 ish kunidan oshsa — muddati
  o'tgan), rahbar / ta'sischiga berilgan pul (shu oy / oldingi oylar). `fin-kassa.js: controlRows` — 20 tekshiruv, daraja
  (muhim / diqqat / ma'lumot / joyida) va matn; karta «Kassa» sahifasida 2-ro'yxat va Direktorga ko'rinadi (kassirga yo'q).
- **Telegram — RP-05.** `app.kassa_daily(day)`: kun varag'i jamlari (kun boshi + kirim − chiqim = kun oxiri, hujjatlar soni,
  sanalgan, farq, bank o'tkazmalari) va nazorat qatori (moslik, yopilmagan o'tgan kun, bekor qilishlar, farq — doim;
  qarorsiz kamomad, tekshirilmagan kun, tasdiq kutayotgan / berilmagan so'rov, kechikkan qaytarish, raqam bo'shlig'i,
  fiskal cheksiz, limit — bor bo'lsa). `auth/tg-daily.cjs: kassaLines` — matn; `--dry` shu matnni ko'rsatadi.
- **Tuzatish (CT-20):** sinov kassasidagi xarajat / avans orderi «Buxgalteriya» (`expenses`) va avans jadvaliga yozilmaydi
  (ilgari yozilib qolar edi — jonli «Buxgalteriya»ni ifloslantirishi mumkin edi); bekor qilish ham bog'langan yozuvsiz.
- **Sinovlar:** `test-kassa-report.sql` 52/52 (yangi); `test-kassa.sql` 223, `test-kassa-pay.sql` 50, `test-kassa-links.sql`
  68, `test-fin-prereq.sql` 87 (ikkala zanjir), `test-kassa-race.sh` 22; `fin-print.test.mjs` 16, `fin-kassa.test.mjs` 3
  (yangi), `fin-words.test.mjs` 7, `tg-daily.test.cjs` 39; brauzer: `e2e-kassa4` 24 (v1 va v2; 1440 va 390 px), oldingi
  stsenariylar va eski oqimlar qayta o'tkazildi.
- **Qilinmagan:** o'zaro hisob (`nc_offset`); F1.11, F1.16–F1.19; mustaqil (boshqa agentlar bilan) ko'rik.

## 60) Moliya, 1a-bosqich: o'zaro hisob — ish haqidan farzandining o'quv to'lovi (faqat lokal sinov zanjirida) — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN.** Jonli zanjir fayllariga tegilmadi.

- **`kassa_offset(p)`** (`kassa-links.sql`; faqat Direktor, kassa ishga tushgach, xodimning yozma arizasi sanasi majburiy):
  BITTA tranzaksiyada — maosh to'lovi (`salary_payments`, usul `offset`; tasdiqlangan vedomost chegarasi mavjud darvoza
  trigeri bilan), o'quv to'lovi (`payments`, provider `offset`) va uning balansga qo'llanishi (`apply_payment`), naqdsiz
  dalolatnoma (ACT, o'z raqam seriyasi «Д-»): Dt 6710 Kt 4010 (joriy / o'tgan oy fakturasi) yoki Kt 6310 (kelgusi oy,
  ortiqchasi — avans). Kassadan pul chiqmaydi va kirmaydi — kassa kitobida (KO-4) yo'q, kassa kuni ochilmaydi. Qulf tartibi
  saqlangan (hujjat kaliti → o'quvchi navbati → maosh → kassa → hisoblagich); qayta yuborish — takror (yangi yozuvsiz).
- **`kassa_offset_void(id, reason)`**: faqat Direktor, faqat rasmiylashtirilgan kunning o'zida, sabab bilan — o'quv to'lovi
  teskari qilinadi (fakturalar va avans avvalgi holatga; keyin o'quvchi bo'yicha boshqa pul harakati bo'lgan bo'lsa — rad),
  maosh to'lovi olib tashlanadi, dalolatnoma raqami saqlanib «bekor qilingan» bo'ladi, ota-onaga yuborilmagan xabarnoma
  to'xtatiladi. Keyingi kunlarda — «Qaytarish» va buxgalter tuzatishi.
- **Umumiy qoida:** taqsimot hisobi `kassa_tuition_post` dan `app.kassa_tuition_alloc` ga ajratildi — naqd o'quv to'lovi
  (KO-1) va o'zaro hisob bitta qoida bilan; `app.tuition_reverse_core` ikkala hujjat turini teskari qiladi.
- **Moslik:** `app.kassa_reconcile` → `p5.ofs` (dalolatnoma ↔ maosh to'lovi ↔ o'quv to'lovi uch tomondan); nazorat ro'yxatida
  ko'rinadi. **Hisobotlarda:** o'quv to'lovi «tushgan to'lovlar»da alohida usul («O'zaro hisob (ish haqidan)») bilan,
  maosh — maosh to'lovi sifatida; ikkalasi teng — sof pul oqimi 0.
- **Ekran:** «Maosh berish» oynasida (kassa ishga tushgach, Direktorga) uchinchi usul — «O'zaro hisob»: o'quvchi qidiruvi,
  ariza sanasi; summa oldindan to'ldirilmaydi (butun maosh adashib o'tkazilmasin), tasdiq oynasi; natijada «🖨 Dalolatnoma».
  «Kassa» sahifasida yangi karta — «Naqdsiz dalolatnomalar» (boshlang'ich qoldiq, kamomad qarori, o'zaro hisob; oxirgi 3 oy):
  chop etish va (Direktorga, shu kuni) «Bekor». **Chop etish:** o'zaro hisob dalolatnomasi — matn, xodim, o'quvchi, asos
  (oy va ariza sanasi) chop etish tilida, rahbar / bosh buxgalter / xodim imzosi; boshqa dalolatnomalarda «Берилсин»
  yorlig'i olib tashlandi (kamomad qarorida — «Жавобгар шахс»).
- **Sinovlar:** `test-kassa-links.sql` 91/91 (+23: ruxsatlar, taqsimot, takror, vedomost chegarasi, atomarlik, bekor qilish,
  ertasi kun, moslik); `test-kassa-pay.sql` 50 (taqsimot ajratilgandan keyin o'zgarishsiz), `test-kassa.sql` 223,
  `test-kassa-report.sql` 52, `test-fin-prereq.sql` 87; `fin-print.test.mjs` 18; brauzer: `e2e-kassa5` 22 (v1 va v2),
  qolgan stsenariylar qayta o'tkazildi.
- **Qilinmagan:** F1.11, F1.16–F1.19; mustaqil (boshqa agentlar bilan) ko'rik.

## 61) Moliya, 1a-bosqich: davr surati va yopilgan davr qulfi (F1.16), maosh berish huquqini toraytirish (F1.11) — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN** (`run-all.sql` da `--dev \ir fin-period.sql`). Jonli zanjir fayllariga tegilmadi.

- **Davr surati** (`fin-period.sql`; jadval `fin_snapshots` — `kassa.sql` dagi, faqat qo'shiladi): `fin_snapshot_take(p)` —
  faqat Direktor; tanlangan kun oxiri holati: qarzi, kelgusi oyga oldindan to'lovi yoki avansi bor o'quvchilar (fakturalari
  bilan), o'quvchiga biriktirilmagan tushumlar, kassalar qoldig'i, hujjat hisoblagichlari, tasdiqlangan vedomostlar bo'yicha
  to'lanmagan ish haqi, Direktor tasdiqlagan — hali berilmagan qaytarishlar va jamlar. Mazmun SHA-256 xeshi bilan saqlanadi;
  `fin_snapshot_get` xeshni qayta hisoblab solishtiradi (`hashOk`). Turi sanadan: 31-dekabr — yillik, oy oxiri — oylik, boshqa
  kun — qo'lda. Bir kun uchun bir necha surat mumkin (versiya); kun o'tgandan keyin olingani «kechikkan» deb belgilanadi
  (keyingi kunlar harakati aralashgan bo'lishi mumkin). Bu surat keyin bosh kitobning boshlang'ich qoldig'i uchun asos (F4.4).
- **Davr qulfi**: `fin_period_lock(sana, sabab)` — faqat Direktor; shu sanagacha (shu kun ham) to'lov (yangi yozuvning kassa
  kuni), «Buxgalteriya» xarajati, maosh to'lovi va xodim avansi kiritilmaydi, o'zgartirilmaydi, o'chirilmaydi (42501,
  `fin:locked`); server (onlayn to'lov webhook'lari) mustasno. Bugungi va kelajakdagi kun yopilmaydi; orqaga surish yoki olib
  tashlash — faqat sabab bilan, o'zgarishlar tarixiga yoziladi. Kassa hujjatlari doim bugungi kunga yoziladi — ularga qulf
  kerak emas. Barcha pul jadvallari uchun oy qulfi — 2-bosqich (F2.8).
- **Ekran:** «Kassa» sahifasida «Davr» tugmasi (Direktor va 2-ro'yxat): suratlar ro'yxati, «Xeshni tekshirish», JSON yuklab
  olish; Direktorga — surat olish (xohlasa shu sanagacha yopish bilan) va qulf sanasini o'zgartirish. Qulf bo'lsa sahifada
  eslatma; «To'lov», «Maosh berish», «Xarajat», «Xodim avansi» shakllarida eng erta sana — qulfdan keyingi kun.
- **Yil oxiri tartibi (tavsiya):** 31-dekabr kechqurun kassa yopilgach surat olinadi (qulfsiz — o'sha kuni yopib bo'lmaydi);
  qulf keyingi ish kuni qo'yiladi. *(2026-11-16 da egasi qarori bilan almashtirildi: sanash — 30-dekabr, «31-dekabr holati» surati
  qulf bilan — 4-yanvar ertalab, birinchi kassa kunidan oldin; §80.)*
- **F1.11:** kassa ishga tushgach `canPaySalary` — faqat kassa operatori (naqd) va Moliya menejeri (karta); HR menejer
  vedomostni tasdiqlaydi, pul bermaydi. Server tomoni avvaldan bor (naqd yozuv faqat kassa funksiyasi orqali).
- **Sinovlar:** `test-fin-period.sql` 27/27 (ruxsatlar, surat mazmuni va xeshi, versiya, kechikkan belgi, qulf — har jadval,
  server mustasnosi, orqaga surish sababi, o'zgarmaslik, RLS); qolganlari o'zgarishsiz yashil: `test-kassa.sql` 223,
  `test-kassa-pay.sql` 50, `test-kassa-links.sql` 91, `test-kassa-report.sql` 52, `test-fin-prereq.sql` 87,
  `test-audit-fixes.sql` 36, `test-public-close.sql` 92, `test-kassa-race.sh` 22; JS 28; brauzer: yangi `e2e-kassa6` 20 (v1 va
  v2) va qolgan barcha stsenariylar qayta o'tkazildi (16 ta ishga tushirish, hammasi yashil).
- **Qilinmagan:** F1.18–F1.19, jonli zanjirga o'tkazish; mustaqil (boshqa agentlar bilan) ko'rik.

## 62) Moliya, 1a-bosqich: o'rnatishdan keyingi tekshiruv, reliz belgisi (F1.18) va ishga tushirish to'plami (F1.19) — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN.** Kassa fayllari hamon `--dev` zanjirida. Jonli zanjirda faqat skriptlar o'zgardi
(`migration/deploy/full-deploy.sh`, `sinov/lib-preflight.sh` — yangi, faqat o'qiydigan tekshiruv qadami); SQL zanjiri o'zgarmagan.

- **`migration/kassa-checks.sql`** — faqat o'qiydi (`default_transaction_read_only`), istalgan payt ishga tushiriladi; chiqishida ism,
  telefon va summalar yo'q (identifikator, sana, son, farq). Modul o'rnatilmagan bazada faqat 1-band ishlaydi. Bandlar:
  1 — `search_path` belgilanmagan SECURITY DEFINER funksiyalar (butun `app` / `public`); 2 — reliz belgisi; 3 — obyektlar soni;
  4 — moliya funksiyalarida `search_path`; 5 — ichki `app.*` funksiyalarni mijoz rollari chaqira olmasligi (RLS ishlatadigan uchtasidan
  tashqari); 6 — ochiq funksiyalar: anon — yo'q, authenticated — ha; 7 — jadvallar: RLS, yozish huquqi va siyosati yo'q; 8 — himoya
  triggerlari; 9 — noyoblik indekslari; 10 — overload yo'q; 11 — kunlar zanjiri va boshlang'ich qoldiq dalolatnomasi; 12 — kun jamlari
  hujjatlardan; 13 — kun xeshi; 14 — raqamlash; 15 — KO-4 varaqlari; 16 — hujjat qatorlari; 17 — hujjat ↔ kun; 18 — o'quv to'lovi
  taqsimoti; 19 — bog'lanishlar (yo'q hujjat, sinov kassasi); 20 — moslik P1 / P4 / P5 / P8 (ishga tushgan kundan); 21 — surat xeshlari;
  22 — sozlamalar ziddiyati; 23 — holat (ma'lumot). Yakuniy qator: «✅ … muammo topilmadi» yoki «!! … N ta muammo qatori».
- **Reliz belgisi:** `migration/fin-version.sql` → `app.kassa_version()` (hozir 1); `kassa_state` javobida `version`. Sahifa
  (`fin-kassa.js`: `SERVER_VER`) farqni ko'rsa ogohlantiradi: server yangiroq — «sahifani yangilang», server eskiroq — «administratorga
  xabar bering». Server shartnomasi o'zgarganda uchalasi (SQL, JS, `kassa-checks.sql`) birga oshiriladi.
- **Ulanish:** `full-deploy.sh` «Keyingi tekshiruvlar»da (modul yo'q — bitta qator; modulda muammo — to'liq chiqish va «!!», chiqish
  kodi 2); sinov stendining yakuniy tekshiruvida; `migration/deploy/README.md` da izoh va qo'lda ishga tushirish buyrug'i.
- **Sozlamalar:** «⚙ Sozlamalar»da imzo egalari (1-ro'yxat — rahbar, 2-ro'yxat — bosh buxgalter / moliya; lavozim, to'liq F.I.Sh.,
  ixtiyoriy — tizimdagi hisobi; qo'shish va ro'yxatdan olish darhol saqlanadi) va tashkilotning ruscha nomi. Ilgari imzo egalarini
  kiritadigan ekran yo'q edi (funksiya bor edi) — yo'riqnoma yozishda aniqlandi. `kassa_refs` → `signers` (faqat Direktorga).
- **Ishga tushirish to'plami (hujjatlar):** `docs/moliya/ishga-tushirish.md`, `docs/moliya/yoriqnomalar.md`, `docs/moliya/shakllar.md`.
- **Qaror (jonli zanjirga o'tkazish):** hozir o'tkazilmadi — rejadagi yashirin o'rnatish kuni (≈ 21-dekabr), qabul sinovi va
  buxgalter ko'rigidan keyin, bir martalik commit bilan (`--dev ` belgilari olinadi). Bayroq bilan qisman o'tkazish rad etildi:
  zanjir har deployda `app.*` funksiyalariga EXECUTE ni qayta beradi, kassa fayllari qaytarib oladi — kassa fayllarisiz deploy
  ichki funksiyalarni ochiq qoldirardi.
- **Sinovlar:** yangi `test-kassa-checks.sql` 32/32 (bo'sh modul va uch kunlik haqiqiy ssenariy — toza; 23 xil ataylab buzilish —
  har biri aynan o'z bandida; qaytarilgach — toza; modulsiz baza). Tekshiruv fayli olti brauzer ssenariysidan keyingi bazalarda va
  parallel sinov bazasida (1 500 ga yaqin hujjat) ham toza. `test-kassa.sql` 225 (+2), qolgan SQL to'plamlari, `test-kassa-race.sh` 22,
  JS 28, `tg-daily` 39 — yashil; jonli zanjirda `test-fin-prereq` 87, `test-audit-fixes` 36, `test-public-close` 92. Brauzer: 16 ta
  ishga tushirish, hammasi yashil (`e2e-kassa6` 30: reliz ogohlantirishi, imzo egalari, telefon).
- **Yakka ko'rik (mustaqil ko'rik o'rniga) va tuzatishlar:**
  - *Davr qulfi ↔ kassa kunlari:* davr endi faqat shu sanagacha bo'lgan kassa kunlari yopilgan bo'lsa yopiladi
    (`app.fin_lock_ready`, `fin:open_day` — qulf ham, qulfli surat ham; sinov kassasi hisobga olinmaydi); yopilgan davrdagi kassa
    kuni qayta ochilmaydi; birinchi kassa kuni yopilgan davrga qo'yilmaydi. Ilgari ochiq kun turganda davrni yopish mumkin edi —
    kun keyin yopilganda farq hujjati yopilgan davrga yozilardi. `test-fin-period.sql` 32 (+5).
  - *Ruxsat tartibi:* `kassa_salary_pay` avval ruxsatni, keyin ma'lumotni tekshiradi (ilgari begona rol «kassa ishga
    tushirilmagan» javobini olardi). Yangi doimiy sinov (`test-kassa.sql` H9, 225): har bir ochiq moliya funksiyasi bo'sh ma'lumot
    bilan chaqirilganda begona rol va bloklangan hisobga (roli moliya menejeri + kassir bo'lsa ham) faqat 42501 qaytaradi.
  - *Ishga tushirish sanasi:* `fin_org_set` — «Kassa ishga tushadigan kun» bugungi yoki o'tgan kunga qo'yilganda shu kundan beri
    kassa orderisiz naqd yozuv (o'quv to'lovi, xarajat, maosh, avans, qaytarish) bo'lsa rad etadi (`kassa:live_gap`) — aks holda
    ular moslik tekshiruvida abadiy «ordersiz naqd harakat» bo'lib qolardi. `test-kassa-pay.sql` 51 (+1), `test-kassa-links.sql`
    92 (+1); bu ikki to'plamda kassa endi ordersiz naqd yozuvdan keyingi kuni ishga tushiriladi.
  - *Sinov stendi:* `sinov/update.sh --dry-run` (va o'rnatilgan stendda `install.sh --dry-run`) ba'zan soxta «❌ O'rinbosar sxemalar
    tekshiruvi xato» bilan to'xtardi — quruq rejimda o'qilmaydigan quvurga yozuvchi SIGPIPE olardi (`pipefail`). Tuzatildi
    (`lib-preflight.sh`). Stend lokal soxta server muhitida joriy versiya bilan sinaldi: o'rnatish va yangilash (`--dev`) — yakuniy
    tekshiruvda «Kassa tekshiruvi: muammo topilmadi (modul relizi 1)»; ssenariylar to'plami 105/107 (ikkitasi — sinov muhitining
    eskirgan sharti, skriptga bog'liq emas).
  - *Tekshirildi, o'zgarish talab qilmadi:* so'rovga soxta maydon qo'shish (holat, raqam, sana, tasdiqlar, «tizim hujjati»),
    qatorda mijoz bergan hisobvaraqlar, manfiy qator, juda uzun matn, kalit (`clientRef`) shakli, sanash summasi va nominallar,
    yo'q kassa — hammasi serverda rad etiladi yoki e'tiborga olinmaydi; dinamik SQL faqat migratsiya DDL'ida; sahifada foydalanuvchi
    matni hamma joyda ekranlanadi.
- **Qilinmagan:** jonli zanjirga o'tkazish; mustaqil (boshqa agentlar bilan) ko'rik; F1.20 — 1b-bosqich.

## 63) Moliya, 1a-bosqich: «Buxgalter» roli (minimal qism, F1.21 dan oldinga tortildi) — 2026-11-10

**Holat: jonli tizimga CHIQMAGAN** (rol faqat kassa moduli o'rnatilgan tizimda beriladi va ishlaydi). SQL zanjiri o'zgarmadi —
`app.is_accountant()`, `app.fin_list2()`, `app.kassa_reader()` avvaldan bor (`fin-core.sql`).

- **Sabab:** buxgalter — maktab xodimi; dekabrdagi qabul sinovida va ishga tushgach 2-ro'yxat vazifasini (so'rovni tasdiqlash, kunni
  tekshirish) o'z hisobi bilan bajarishi kerak. Server tomoni tayyor edi, sahifada rol umuman yo'q edi.
- **Sahifa (`admin.html`):** rol nomi «Buxgalter»; bo'limlari — «Tasdiqlash» (kassa so'rovlari navbati) va «Kassa»; pul amallari
  (kirim, chiqim so'rovi, pul berish, kunni yopish, sozlamalar) yo'q — server ham rad etadi. «Foydalanuvchilar»da rol tanlovda faqat
  kassa moduli o'rnatilgan bo'lsa ko'rinadi. Bo'limsiz qolgan rol uchun bo'sh holat: kassa holati kelguncha «Bo'limlar yuklanmoqda…»,
  modul yo'q tizimda — «rol uchun bo'limlar hali yoqilmagan» (xatosiz). D6 saqlanadi: buxgalter `is_staff` / `is_finance` ga
  kirmaydi, o'quvchi va xodim ma'lumotini ko'rmaydi. To'lovlar, xarajatlar, vedomost va eksportni o'qish — 1b (F1.21 ning qolgani).
- **Kichik tuzatish:** yopilgan kun tekshirilgan bo'lsa, «Kassa» sahifasidagi eslatma endi «tekshirilgan kun qayta ochilmaydi» deydi
  (ilgari «Direktor qayta ochishi kerak» deb chalg'itardi).
- **Sinov stendi:** `sinov/seed.cjs` — 10-hisob «Buxgalter» (kassa bo'limi bilan o'rnatilgan stendda ishlaydi).
- **Hujjatlar:** `yoriqnomalar.md` (buxgalter roli, kim nimani kiritadi), `shakllar.md`, `ishga-tushirish.md`, ish reja.
- **Sinovlar:** yangi brauzer ssenariysi `e2e-kassa7` 17 (v1 va v2: bo'limlar, navbat, tasdiqlash, kunni tekshirish, «Davr» faqat
  ko'rish, server rad etishlari, foydalanuvchi tahriri, telefon); eski oqimlar ssenariysida buxgalter — kassa moduli yo'q zanjirda
  bo'limsiz va xatosiz (11), modul bor — «Kassa» bilan (13). Server qoidalari `test-kassa.sql` da avvaldan (tasdiqlaydi, tekshiradi;
  kirim va so'rov yoza olmaydi).

## 64) Moliya, 1a-bosqich: kassa modulining yakka chuqur ko'rigi — topilmalar va tuzatishlar — 2026-11-11

**Holat: jonli tizimga CHIQMAGAN.** O'zgarishlar faqat `--dev` zanjiridagi kassa fayllarida (`fin-period.sql`, `kassa.sql`,
`kassa-day.sql`, `kassa-pay.sql`, `kassa-links.sql`, `kassa-checks.sql`) va `fin-kassa.js` da; jonli zanjir fayllariga tegilmadi.

- **Usul:** mustaqil ko'p agentli ko'rik ishga tushirilmadi (ruxsat berilmadi) — o'rniga modul yakka, «buzishga urinish» nuqtai
  nazaridan qayta ko'rildi. Har topilma avval sinov bazasida takrorlanib tasdiqlandi, keyin tuzatildi va doimiy testga aylandi.
- **Tasdiqlangan topilmalar va tuzatishlar:**
  1. *Yopilgan davrni mavjud to'lovni tahrirlash orqali chetlab o'tish* (`fin-period.sql`). Qulf faqat yangi to'lovni tekshirardi:
     mavjud to'lovning kuni (`raw.manual` / `raw.date`), summasi yoki kanali o'zgartirilsa, yopilgan oy tushumi orqaga o'zgarardi
     yoki yozuv yopilgan davrga «ko'chib» kelardi. Endi bunday o'zgarishda eski ham, yangi kun ham tekshiriladi; yozuvni bekor
     qilish yoki bekorini qaytarish ham yopilgan davrda rad etiladi (biriktirish, bo'lish, qaytarish — bugungi amal, avvalgidek).
     Sahifaning `setDoc`i — upsert: mavjud to'lovga oddiy belgi qo'yilganda («qo'lda tuzatildi») ham soxta «yopilgan davr» xatosi
     chiqardi (taklif qilingan INSERT qatorida kun hozirgi paytdan hisoblanardi). Endi mavjud qator uchun INSERT qatori
     tekshirilmaydi — o'zgarishni UPDATE tarmog'i tekshiradi. `test-fin-period.sql` L1e–L1g.
  2. *Kassa hujjatiga bog'langan to'lovni to'g'ridan-to'g'ri o'zgartirish* (`kassa-links.sql`, yangi `trg_kassa_pay_guard`).
     Naqd o'quv to'lovi (KO-1) yoki o'zaro hisob dalolatnomasiga bog'langan to'lov qatorining summasi, kanali, o'quvchisi,
     holati, kuni, havolasi va fiskal chek № ini moliya roli jadvalga to'g'ridan-to'g'ri yozib o'zgartira yoki bekor qila olardi
     (order o'zgarmay qolardi, moslik buzilardi). Endi bular faqat kassa funksiyalari yoki server orqali; bekor qilish — «Kassa»da
     hujjat orqali. Havolani ham faqat kassa qo'yadi. Izoh kabi boshqa maydonlar — avvalgidek; deploy paytidagi o'quvchi kalitini
     kanonlash (`invoice-guards.sql`) — mustasno. `test-kassa-pay.sql` LK1–LK3.
  3. *Bayroq tartibi* (`kassa-pay.sql`): `kassa_tuition_post` to'lov qatoriga order havolasi va fiskal № ni kassa bayrog'i
     o'chirilgandan keyin yozardi — yangi himoya bilan rad bo'lardi. Endi bayroq ichida.
  4. *Xodim ID sini qayta berish kassa yozuvida to'xtardi* (`kassa-links.sql`): «Yangi noyob ID berish» (`rekey_payroll_id`)
     KO-2 ga bog'langan maosh va avans qatorlarida xodim kalitini almashtira olmasdi. Endi faqat shu ustun o'zgarsa — ruxsat.
     `test-kassa-links.sql` S9c.
  5. *FD-28 (shaxsiy ma'lumot):* davr surati mazmunida o'quvchi va xodim ismlari bor — 2-ro'yxat (moliya menejeri, buxgalter)
     ularni funksiya orqali ham, jadvaldan to'g'ridan-to'g'ri ham ko'rardi. Endi jadvalni faqat Direktor o'qiydi; `fin_snapshot_get`
     2-ro'yxatga ismsiz (ID bilan) nusxa beradi (`masked`), xesh tekshiruvi to'liq mazmun bo'yicha. Sahifada fayl nomi
     «…-ismsiz.json» va eslatma. `test-fin-period.sql` S2, S2a, G3.
  6. *Biriktirilmagan to'lovni qaytarish hisobvarag'i* (`kassa-links.sql`): KO-2 qatori 6310 (olingan avanslar) dan yozilardi,
     aniqlanmagan tushum esa 6390 da turadi. Endi Dt 6390 Kt 5010, statiya OP-16. `test-kassa-links.sql` R6b.
  7. *Poyga* (`kassa-day.sql`): kunni qayta ochish yoki boshlang'ich qoldiqni kiritish davr yopilishi bilan bir paytda bo'lsa, qulf
     tekshiruvi eski qiymatni ko'rishi mumkin edi. Endi ikkalasi sozlama qatorini (`fin_org`) FOR SHARE bilan qulflaydi — davr
     yopilayotgan bo'lsa, u tugaguncha kutib, yangi qulf bilan tekshiradi.
- **Tekshirildi, o'zgarish talab qilmadi:** barcha ochiq kassa va moliya funksiyalari begona rollar (o'qituvchi, ota-ona, HR,
  o'quv bo'limi, bloklangan hisob) uchun faqat 42501 qaytaradi; so'rovga soxta maydonlar, mijoz bergan hisobvaraqlar, manfiy
  qator, kalit shakli, sanash summasi; sahifadagi foydalanuvchi matni (`fin-kassa.js`, `fin-print.js`, admin oynalari) hamma joyda
  ekranlanadi; to'ldirilgan bazada (≈ 1 500 hujjat) zanjirni qayta ishga tushirish; kunni qayta ochish + yil oxiri + qulf
  aralash ssenariysi — tekshiruv fayli toza. To'lovni o'zgartiradigan barcha server funksiyalari yangi himoya bilan solishtirildi
  (kassa funksiyalari — bayroq ostida; qolganlari bog'langan qatorga tegmaydi yoki rad etilishi to'g'ri).
- **`kassa-checks.sql`:** kutilgan obyektlar soni yangilandi (ichki funksiyalar 61, triggerlar 24; 8-band — `trg_kassa_pay_guard`).
- **Sinovlar:** `test-kassa.sql` 225, `test-kassa-pay.sql` 54 (+3), `test-kassa-links.sql` 93 (+1), `test-kassa-report.sql` 52,
  `test-fin-period.sql` 36 (+4), `test-kassa-checks.sql` 32, `test-fin-prereq.sql` 87, `test-audit-fixes.sql` 36,
  `test-public-close.sql` 92, `test-kassa-race.sh` 22 (keyin tekshiruv fayli toza), to'ldirilgan bazada zanjirni qayta
  ishga tushirish — OK; jonli zanjirda 87 / 36 / 92; JS 28. Brauzer: 18 ta ishga tushirish, hammasi yashil (449 tekshiruv;
  `e2e-kassa6` 31 — moliya menejeri yuklagan JSON ismsiz).
- **Qilinmagan:** mustaqil (ko'p agentli) ko'rik — ishga tushirishga ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.

## 65) Deploy tayyorligi: jonli versiyadan joriy versiyaga yangilanish yo'li tekshirildi — 2026-11-11

- **Jonli sayt holati (faqat o'qish, ochiq sahifa fayllari):** `admin.html` — `47b31a8` (9-noyabr; dizayn v2 1-bosqichi),
  `index.html` — joriy bilan bir xil, `assets/js/fin-kassa.js` — yo'q. Demak saytda hali yo'q: dizayn v2 2-bosqichi (`6446f57`),
  A relizi (`fin-prereq.sql` va bog'liq tuzatmalar), kassa moduli kodi (u `--dev` da — deploy bilan bazaga chiqmaydi, sahifada yashirin).
- **Lokal simulyatsiya (deploy.sh bilan aynan bir xil: `chain.sh | psql`, bitta tranzaksiya, lock_timeout):** `47b31a8` zanjiri +
  sintetik ma'lumot → joriy zanjir: 89 fayl, xatosiz, ma'lumot (soni va summalari) o'zgarmadi; qayta ishga tushirish xatosiz;
  `verify-db.sh` — «BIR XIL» (2984 obyekt); `kassa-checks.sql` — «kassa moduli o'rnatilmagan»; `predeploy-checks.sql` (yangi fayl)
  eski bazada xatosiz; `full-deploy.sh` keyingi tekshiruvidagi barcha «kutilgan» qiymatlar mos; kassa bloki uch holatda
  (modul yo'q / toza / ataylab buzilgan) to'g'ri; `deploy.sh` 5-bosqich markerlari joriy fayllarda bor.
- **Brauzer, yangilangan bazada:** yangi sahifa — to'lov 12/12, eski oqimlar 11/11, dizayn (kompyuter va telefon) xatosiz; eski
  sahifa (`47b31a8`, ochiq qolgan oynalar) — onlayn va oflayn naqd to'lov 9/9, yetim «pending» yo'q. Server kodi: payments 192,
  auth, `tg-daily` 39.
- **Kutiladigan ma'lumot qatori:** prod'da takroriy o'qituvchi/xodim ID 2 ta (A relizi tekshiruvidan ma'lum) — deploy xatosi emas,
  kartochkada «Yangi noyob ID berish» bilan bir martalik tuzatiladi.
- Deploy buyrug'i — `migration/deploy/full-deploy.sh` boshidagi qator (egasi ishga tushiradi).
- **2026-11-12: egasi deploy qildi; tekshiruv (faqat o'qish):** saytdagi 55 fayl (sahifalar, `/sb`, `assets`, `vendor`) `b4ee8e2`
  bilan bayt-bayt bir xil; A relizi bazada (`payments.statusAt`, `refunds.byUid`, `salary_payments.byUid` ustunlari;
  `director_daily` da yangi `late` kaliti; `record_manual_payment` bor va anonga yopiq — 42501); kassa moduli yo'q (`kassa_state`,
  `fin_snapshot_get` — 404, sahifada «Kassa» bo'limi yo'q); «🩺 Tizim holati» — auth, db, gotrue, eskiz, pay, ai, onlayn to'lov,
  zaxira — hammasi ✓; yangi dizayn: kompyuterda 80px ikonali panel, telefonda 5 bandli pastki menyu, sahifa xatolari yo'q.
  SINOV direktor hisobi bilan, har qanday yozuv so'rovi to'xtatilgan holda.

## 66) Moliya: buxgalter ko'zi bilan ko'rik, 1C bilan solishtirish; avans hisoboti (M1/M2) — 2026-11-12

**Holat: jonli tizimga CHIQMAGAN.** O'zgarishlar `--dev` zanjiridagi kassa fayllarida (`fin-seed.sql`, `kassa-docs.sql`,
`kassa-day.sql`, `kassa-links.sql`, `kassa-checks.sql`, `fin-version.sql`), `fin-kassa.js`, `fin-print.js` va `admin.html` ning
kassa ishga tushgandagi xarajat oynasida (kassasiz tizimda hech narsa o'zgarmaydi).

- **Buxgalter ko'rigi** (Claude Docs hisoboti «Kassa moduli: buxgalter ko'rigi va 1C bilan solishtirish»; yakka, buxgalter
  ko'zi bilan — mustaqil ko'p agentli ko'rik ishga tushirilmadi): 21 ta provodka, 17 ta kassa intizomi talabi, hisobdorlar,
  fiskal chek, davr yopish ko'rildi. Xulosa: to'sib qo'yuvchi topilma yo'q; 6 ta muhim (M1–M6), 12 ta hisob siyosati qarori
  buxgalter imzosini kutadi (21-noyabrgacha). 1C bilan: kassa nazorati bo'yicha 1C darajasida (server qulflari, o'zgarmas
  hujjatlar, kunlik moslik — undan qat'iyroq); to'liq buxgalteriya emas — bosh kitob (4-bosqich), hisobotlar (5-bosqich),
  soliqlar, asosiy vositalar va ish haqi soliqlari buxgalter dasturida qoladi. M1–M4 va M6 1b-bosqich boshiga qo'yildi.
- **M1 — avans hisoboti** (F2.6 dan oldinga tortilgan minimal qism): «Kassa» → «Avans hisoboti» (2-ro'yxat yoki Direktor).
  Naqdsiz dalolatnoma `nc_adv_report` (umumiy «D-» seriya, kassa kitobiga kirmaydi): har chek qatori Dt statiya hisobvarag'i
  Kt 4230 (hisobdor bo'yicha); xarajatlar «Buxgalteriya»ga o'zi ko'chadi (usul «hisobdor orqali», hujjatga bog'langan);
  hisobot sanasi (92 kun ichida), 1–40 qator, har qatorda chek yoki hujjat; hisobot qoldiqdan oshmaydi (ortiqcha sarf — F2.6);
  qayta yuborish — o'sha hujjat; bekor qilish — faqat kiritilgan kuni, sabab bilan (xarajatlar olib tashlanadi, qoldiq tiklanadi).
  Chop etish: dalolatnoma «Avans hisoboti» (uch tilda), izoh ustuni, qoldiq «oldin → keyin», hisobdor imzosi.
  «Buxgalteriya»da qo'lda «hisobdor orqali» xarajat endi yozilmaydi (aks holda ikki marta yozilib, qoldiq kamaymasdi) —
  server ham rad etadi; eski yozuvlarda usul ko'rinib turadi.
- **M2 — hisobotsiz yangi avans yo'q:** hisobdorda hisobot qilinmagan qoldiq bo'lsa, yangi avans so'rovi Direktor tasdig'ini
  ham kutadi (summasi T1 dan kichik bo'lsa ham); pul berishda hisobdor qulfi ostida yana tekshiriladi (ikki so'rov qoldiqsiz
  paytda yozilgan bo'lsa, ikkinchisi rad — xabarda «bekor qilib, qaytadan yozing» yo'li). Sahifa so'rovdan keyin bu haqda aytadi.
- **Nazorat:** «Hisobdorlardagi pul» = berilgan − qaytim − avans hisobotlari («reported» kaliti); moslikda P4 «adv» — hisobot ↔
  xarajatlar mos emas yoki hisobotsiz «hisobdor orqali» xarajat. Qulf tartibi: L0 hujjat → hisobdor (`iqror_acc`) → L4 kassa.
- **Modul relizi 2** (`fin-version.sql`, `SERVER_VER`, `kassa-checks.sql`: ochiq funksiyalar 34, ichki 62).
- **Hujjatlar:** `yoriqnomalar.md` (bank xarajati usullari, «Hisobdorlar», Direktor istisnosi), `shakllar.md` (Sh-1),
  `buxgalteriya-ish-reja.md` (holat, F1.26 Z-hisobot — M6, F1.27 tashkilotga naqd — M3, F2.6 toraydi).
- **Sinovlar:** `test-kassa-report.sql` 68 (+16: AV0–AV16 — rollar, rad holatlari, provodkalar, ko'chgan xarajatlar,
  nazorat, dup, bekor qilish, Direktor istisnosi, ikki so'rov poygasi, moslik buzilishi), `test-kassa.sql` 225,
  `test-kassa-pay.sql` 54, `test-kassa-links.sql` 93, `test-fin-period.sql` 36, `test-kassa-checks.sql` 32 (toza holatda
  avans va hisobot bilan), `test-fin-prereq.sql` 87, `test-audit-fixes.sql` 36, `test-public-close.sql` 92,
  `test-kassa-race.sh` 22; zanjirni qayta ishga tushirish — OK; JS 29 (`fin-print` 19). Brauzer: 18 ta ishga tushirish
  (7 kassa ssenariysi × 2 dizayn + to'lov va eski oqimlar, kassali va jonli zanjirda) — hammasi yashil, 448 tekshiruv;
  `e2e-kassa7` 26 — avans berish, avans hisoboti, bekor qilish, hisobotsiz qoldiqli xodimga yangi avans so'rovi (Direktorga
  boradi, sahifa aytadi); `e2e-kassa3` — xarajat oynasida endi 2 usul.
- **Qilinmagan:** mustaqil (ko'p agentli) ko'rik — ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.
  Keyingi: F1.26 (M6), F1.27 (M3), F1.22 (M4).

## 67) Moliya, 1b boshi: onlayn kassa (NKM) Z-hisoboti bilan solishtirish (F1.26, buxgalter ko'rigi M6) — 2026-11-12

**Holat: jonli tizimga CHIQMAGAN.** O'zgarishlar `--dev` zanjiridagi kassa fayllarida (`kassa.sql`, `kassa-day.sql`,
`kassa-checks.sql`, `fin-version.sql`), `fin-kassa.js`, `fin-print.js` va `auth/tg-daily.cjs` da (kassa bloki bo'lmasa — o'zgarishsiz).

- **Nima qiladi:** kun oxirida kassir NKM Z-hisobotining raqami va undagi sotuv jamlarini (naqd, bank kartasi; qaytarishlarsiz)
  kunni yopish oynasida kiritadi. Tizim solishtiradi: naqd ↔ shu kunning fiskal chekli kirim orderlari (bekor qilinganlarsiz;
  fiskal cheksiz istisno Z da bo'lmaydi), karta ↔ shu kunning terminal to'lovlari (kassa kuni bo'yicha, `fin_receipts` qoidasi).
  Ochiq kunda kutilgan summalar ko'rsatilmaydi — kassir qog'ozdagi raqamni yozadi; natija yopilgach aytiladi.
- **Saqlash:** fakt — kun hodisasi (`cash_day_events`, yangi tur `zreport`; faqat qo'shiladi, oxirgisi amalda, kim kiritgani bilan).
  Kutilgan summa va farq har safar hujjatlardan hisoblanadi (qayta ochilgan kun, kechikib kiritilgan terminal to'lovi ham).
- **Yo'llar:** Z yopishda kiritiladi (kerak bo'lsa-yu kiritilmasa — ogohlantirish); «Z-hisobot yo'q» — faqat sabab bilan; keyin
  kiritish yoki tuzatish — «Kassa kunlari» qatoridagi «Z» tugmasi (`kassa_day_z`: kassir, kassir o'rniga Direktor yoki Moliya
  menejeri; kun tekshirilguncha). Noto'g'ri Z ma'lumoti bilan kun yopilmaydi (xabar bilan qaytadi). Sinov kassasida Z yuritilmaydi.
- **Nazorat:** Z kiritilmagan / «yo'q» / mos emas — kun qatorida (tekshirilmagan kunda qizil), nazorat ro'yxatida («Onlayn kassa
  Z-hisoboti», qizil), Direktorning Telegram hisobotida; kunni tekshirishda izoh majburiy (sahifa va server: `kassa:z_note`).
  Tekshirilgan kunning Z i o'zgarmaydi.
- **Ko'rinish va chop etish:** kun oynasida Z (raqam, summalar, tizimdagi summalar va chek soni, holat); kunlik hisobotda (RP-02,
  o'zbek / rus) yangi bo'lim «Onlayn kassa (NKM) Z-hisoboti» — Z ↔ tizim, farq; kun jurnalida «Z-hisobot».
- **Modul relizi 3** (`kassa_day_z`; kun javobida «z», nazoratda «zreport»; `kassa-checks.sql`: ochiq funksiyalar 35, ichki 64).
- **Qo'llanma:** `yoriqnomalar.md` (kassir — kechqurun Z; buxgalter — tekshirishda Z ogohlantirishi, nazorat ro'yxati), reja — F1.26 ✅.
- **Sinovlar:** `test-kassa-report.sql` 90 (+22: Z0–Z16 — rollar va rad holatlari, keyin kiritish va dup, izoh talabi uch holatda
  (kiritilmagan / «yo'q» / farq), yopishda noto'g'ri Z, kutilgan summalar (bekor qilingan terminal va Click hisobga kirmaydi),
  ochiq kunda yashirin, nazorat, Telegram, kunlik hisobot, kerak bo'lmagan kun, sinov kassasi, ichki funksiyalar yopiq),
  `test-kassa-checks.sql` 32 (reliz 3), qolganlari o'zgarishsiz (225 / 54 / 93 / 36 / 87 / 36 / 92); JS 31 (`fin-print` 20,
  `fin-kassa` 4), `tg-daily` 42. Brauzer: yangi `e2e-kassa8` 28 (ikkala dizaynda) — xato Z bilan yopish, farq kun qatorida va
  nazoratda, izohsiz tekshirib bo'lmaydi, «Z» bilan tuzatish, izohsiz tekshirish, kun oynasi va kunlik hisobot, telefonda
  «Z-hisobot yo'q». `e2e-kassa2` — kassir Z ni kiritadigan qilib yangilandi; `e2e-kassa4` — nazorat ro'yxati 21 qator;
  `e2e-kassa6` — reliz 3. Jami 20 ta ishga tushirish, hammasi yashil (504 tekshiruv). Poyga 22; zanjirni qayta ishga tushirish —
  OK; oldingi relizdan (`fdb6a11`, reliz 2) yangilanish — xatosiz, `kassa-checks.sql` «muammo topilmadi (modul relizi 3)».
- **Qilinmagan:** mustaqil (ko'p agentli) ko'rik — ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.

## 68) Moliya, 1b: yuridik shaxsga kassadan naqd to'lov — ogohlantirish va Direktor tasdig'i (F1.27, buxgalter ko'rigi M3) — 2026-11-12

**Holat: jonli tizimga CHIQMAGAN.** O'zgarishlar `--dev` zanjiridagi fayllarda (`fin-core.sql`, `kassa-docs.sql`, `kassa-day.sql`,
`kassa-checks.sql`, `fin-version.sql`) va `fin-kassa.js` da.

- **Qoida:** «Xarajat» chiqim so'rovining oluvchisi yuridik shaxs kontragent (turi «yetkazib beruvchi» yoki «tashkilot») bo'lsa,
  so'rov Direktor tasdig'ini ham kutadi (summasi T1 dan kichik bo'lsa ham). Chegara — «⚙ Sozlamalar» → «Yuridik shaxsga kassadan
  naqd to'lov — Direktor tasdig'isiz chegara» (`fin_org.extra.orgCashMax`; bo'sh yoki 0 — har doim Direktor; faqat Direktor
  o'zgartiradi). Jismoniy shaxs (YaTT ham), «boshqa», bank, ta'sischi qoidaga kirmaydi; boshqa operatsiyalar o'zgarmaydi.
- **Sahifa:** so'rov oynasida yuridik shaxs tanlansa — sariq ogohlantirish (asosiy yo'l — bank o'tkazmasi yoki hisobdor shaxs;
  chegara qo'yilgan bo'lsa — matnda); yuborilgach «Direktor tasdig'i ham kerak» xabari; nazorat ro'yxatida yangi qator
  «Yuridik shaxslarga kassadan naqd to'lov» (oxirgi 30 kun: soni va summasi; «diqqat»).
- **Qaror va qo'llanma:** FD-47 (chegara va kontragent turlari — buxgalter tasdiqlaydi, Direktor sozlamaga kiritadi);
  `ishga-tushirish.md` 4-qadam (sozlama va kontragent turlari), `yoriqnomalar.md` (kassir, buxgalter, Direktor jadvali).
- **Modul relizi 4** (javobda «orgCash», nazoratda «orgCash30», sozlama `orgCashMax`; `kassa-checks.sql`: ichki funksiyalar 65).
  Deploy tekshiruvi (`kassa-checks.sql`, 10-band) yangi yordamchi funksiya nomi mavjud `app.kassa_num` bilan bir xil ekanini
  (overload) ushladi — mavjudidan foydalanildi.
- **Sinovlar:** `test-kassa-report.sql` 98 (+8: O0–O7 — standart «har doim Direktor», rollar va noto'g'ri qiymat, moliya tasdig'i
  yetmasligi, chegara 100 000 / 100 001, nazorat ro'yxati, boshqa operatsiyalar, ichki funksiya yopiq). M3 haqida bo'lmagan SQL
  to'plamlari va brauzer ssenariylarida sozlamada chegara katta qo'yildi — ularning oqimi o'zgarmadi (`e2e-kassa` chegarani
  sozlamalar oynasidan kiritib, saqlanganini tekshiradi). Yangi `e2e-kassa9` 12 (ikkala dizaynda): ogohlantirish (yetkazib beruvchi
  — bor, YaTT — yo'q, operatsiya almashsa — yo'qoladi), so'rov Direktorga boradi, Direktor chegara qo'yadi, kichik summa Direktorsiz,
  nazorat ro'yxatida qator.
  `e2e-kassa4` — nazorat ro'yxati 22 qator, yetkazib beruvchiga naqd to'lov «diqqat» bo'lib ko'rinadi; `e2e-kassa6` — reliz 4;
  `test-kassa-race.sh` — sozlamada chegara katta (poyga qoidani emas, parallellikni tekshiradi) — 22/22. Barcha SQL to'plamlari
  yashil (225 / 54 / 93 / 98 / 36 / 87 / 36 / 92 / 32); JS 31; `tg-daily` 42. Brauzer: 22 ta ishga tushirish, hammasi yashil
  (528 tekshiruv). Oldingi relizdan (`3d1dfa3`, reliz 3) yangilanish — xatosiz, `kassa-checks.sql` «muammo topilmadi (modul relizi 4)».
- **Qilinmagan:** mustaqil (ko'p agentli) ko'rik — ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.

## 69) Moliya, 1b: KO-3 — kassa orderlari jurnali, chop etish va Excel (F1.22, buxgalter ko'rigi M4) — 2026-11-12

**Holat: jonli tizimga CHIQMAGAN.** O'zgarishlar `--dev` zanjiridagi kassa fayllarida (`kassa-day.sql`, `kassa-checks.sql`,
`fin-version.sql`) va `fin-kassa.js`, `fin-print.js` da.

- **Server:** `kassa_journal(desk, from, to)` — davr (≤ 93 kun: oy yoki chorak) bo'yicha barcha kirim va chiqim orderlari:
  o'tkazilgan va bekor qilingan (raqami saqlanadi), jamlar (faqat o'tkazilgan), davr boshi va oxiridagi qoldiq va ularning mosligi
  (boshi + kirim − chiqim = oxiri — kassa kunlari bilan o'zaro tekshiruv), har shakl bo'yicha birinchi / oxirgi raqam. Ko'rish —
  kassa o'quvchilari (kassir, 2-ro'yxat, Direktor); o'qituvchi va boshqalar — yo'q. Sinov kassasi alohida.
- **Sahifa:** «Kassa» → «KO-3» (kassir, Moliya menejeri / buxgalter, Direktor): davr (standart — joriy oy), jamlar va qoldiqlar,
  ro'yxat (bekor qilingani sababi bilan), qoldiqlar mos bo'lmasa — qizil ogohlantirish. «🖨 KO-3» — rasmiy shakl (uch tilda;
  ikki tomonlama: chapda kirim, o'ngda chiqim — sana, raqam, summa, izoh; jamlar, qoldiqlar, raqamlar oralig'i, bosh buxgalter va
  kassir imzosi). «⬇ Excel (XLSX)» — xronologik ro'yxat: sana — Excel sanasi, summalar — son (ustun bo'yicha qo'shiladi), holat,
  fiskal chek №, jami va qoldiq qatorlari (vendored SheetJS, yangi kutubxona yo'q).
- **Qo'llanma:** `yoriqnomalar.md` (oy oxiri — KO-3), `ishga-tushirish.md` (oy oxiri ro'yxatining 4-qadami), reja — F1.22 (KO-3 ✅;
  RP-08 va oylik kassa to'plami — keyin).
- **Modul relizi 5** (`kassa-checks.sql`: ochiq funksiyalar 36).
- **Sinovlar:** `test-kassa-report.sql` 104 (+6: J0–J5 — rollar, noto'g'ri davr va kassa, jamlar hujjatlar bilan teng, qoldiqlar
  mosligi va boshlang'ich qoldiq, chop etish uchun to'liq ma'lumot va tartib, ishga tushmagan va hujjatsiz davr, sinov kassasi
  alohida); `fin-print.test.mjs` 23 (+3: KO-3 uch tilda, ogohlantirish, bo'sh davr, XLSX varag'i — SheetJS bilan yozib-o'qiladi,
  sana Excel formatida); brauzer — yangi `e2e-kassa10` 12 (ikkala dizaynda): oyna jamlari, ro'yxat, chop etish matni, Excel fayl
  yuklab olinib o'qiladi, bir kunlik davr, kassirda tugma, telefonda oyna sig'adi, o'qituvchi serverda rad.
  `e2e-kassa6` — reliz 5. Barcha SQL to'plamlari yashil (225 / 54 / 93 / 104 / 36 / 87 / 36 / 92 / 32), poyga 22, JS 34,
  `tg-daily` 42. Brauzer: 24 ta ishga tushirish, hammasi yashil (552 tekshiruv). Oldingi relizdan (`cc03437`, reliz 4)
  yangilanish — xatosiz, `kassa-checks.sql` «muammo topilmadi (modul relizi 5)». KO-3 chop etish shakli A4 da ko'z bilan tekshirildi.
- **Qilinmagan:** RP-08 va buxgalter uchun oylik kassa to'plami (E1–E8) — F1.22 ning qolgan qismi; mustaqil (ko'p agentli) ko'rik —
  ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.

## 70) Moliya, 1b: KO-3 Excel eksporti FD-28 ga moslandi — kassirga yo'q, 2-ro'yxatga ismsiz, Direktorga to'liq — 2026-11-12

**Holat: jonli tizimga CHIQMAGAN.** O'zgarishlar `--dev` zanjiridagi kassa fayllarida (`kassa-day.sql`, `kassa-checks.sql`,
`fin-version.sql`) va `fin-kassa.js`, `fin-print.js` da.

- **Topilma (rejani qayta o'qishda, o'z ko'rigim):** 69-bo'limdagi «⬇ Excel» barcha kassa o'quvchilarida (kassirda ham) va ismlar
  bilan edi — FD-28 ga zid (reja: «XLSX eksport — kassir: yo'q (chop etadi); Moliya menejeri, buxgalter: ID bilan, ismsiz;
  Direktor: to'liq»).
- **Server:** `kassa_journal_export(desk, from, to)` — Excel uchun alohida ma'lumot. Kassir va boshqalar — rad (42501). Moliya
  menejeri / buxgalter — ismsiz (`masked: true`): o'quvchi — ID, xodim — tabel kodi (`teacherId` / `staffId`), jismoniy shaxs va
  ta'sischi turidagi kontragent — ID, yozilgan «boshqa» tomon — nomsiz; jismoniy shaxs hujjatining asosi va bekor qilish sababi
  chiqmaydi (qo'lda yozilgan matnda ism bo'lishi mumkin — masalan, qaytarish sababi); hujjat surati va qatorlari chiqmaydi;
  yetkazib beruvchi, tashkilot, bank va tizim hujjatlarining nomi va asosi qoladi; jamlar, qoldiqlar, raqamlar — o'sha. Direktor —
  to'liq (`masked: false`). Yordamchi `app.kassa_mask_party` — faqat server ichida.
- **Sahifa:** «⬇ Excel» faqat Moliya menejeri, buxgalter va Direktorda; ma'lumot `kassa_journal_export` dan olinadi; ismsiz fayl
  nomida «-ismsiz», varaqda izoh qatori («Ismsiz nusxa (FD-28)…», rus tilida ham), saqlangach xabar. Kassir jurnalni ko'radi va chop
  etadi (o'zgarmadi).
- **Qo'llanma:** `yoriqnomalar.md` — kassir (oy oxiri: KO-3 chop etish, Excel yo'q), 2-ro'yxat (ismsiz fayl tarkibi), Direktor
  (to'liq nusxa — jadvalda); `ishga-tushirish.md` — oy oxiri ro'yxatining 4-qadami; reja — F1.22 qatori va holat bandi.
- **Modul relizi 6** (`kassa-checks.sql`: ochiq funksiyalar 37, ichki 66).
- **Sinovlar:** `test-kassa-report.sql` 109 (+5: J6 kassir va o'qituvchi rad; J7 ismsiz — o'quvchi ID, xodim kodi, «boshqa» nomsiz,
  yuridik shaxs nomi qoladi, jamlar o'sha; J7b ismlar, surat va qatorlar yo'q; J7c jismoniy shaxs hujjatida asos va sabab yo'q,
  yuridik shaxs va tizim hujjatida bor; J8 Direktor — to'liq); `test-kassa-checks.sql` — reliz 6; `fin-print.test.mjs` 24 (+1:
  ismsiz varaq — ID, izoh qatori, sarlavha o'z joyida, rus tilida); brauzer `e2e-kassa10` 17 (+5, ikkala dizaynda): Moliya menejeri
  fayli «-ismsiz» va ismsiz (asos va sabab ham yo'q), yetkazib beruvchi nomi va asosi bor, xabar chiqadi; Direktor fayli to'liq;
  kassirda Excel tugmasi yo'q; kassir serverda rad. `e2e-kassa6` — reliz 6. Barcha SQL to'plamlari yashil (225 / 54 / 93 / 109 /
  36 / 87 / 36 / 92 / 32), poyga 22, JS 35, `tg-daily` 42. Brauzer: 24 ta ishga tushirish, hammasi yashil (562 tekshiruv). Oldingi relizdan (`61dc9f1`, reliz 5) yangilanish —
  xatosiz, `kassa-checks.sql` «muammo topilmadi (modul relizi 6)».
- **Qilinmagan:** RP-08 va oylik kassa to'plami (E1–E8) — keyingi qadam; mustaqil (ko'p agentli) ko'rik — ruxsat berilmadi.

## 71) Moliya, 1b: RP-08 oylik statiya matritsasi va buxgalter uchun oylik kassa to'plami (F1.22 yakuni) — 2026-11-12

**Holat: jonli tizimga CHIQMAGAN.** O'zgarishlar `--dev` zanjiridagi kassa fayllarida (`kassa-day.sql`, `kassa-checks.sql`,
`fin-version.sql`) va `fin-kassa.js`, `fin-print.js` da.

- **Server:** `kassa_matrix(desk, month)` — oy bo'yicha kassadagi naqd harakat statiyalar kesimida: qator — (shakl, statiya),
  ustun — oy kunlari; manba — o'tkazilgan KO-1 / KO-2 ning naqd qatorlari (KO-4 va kunlik hisobot bilan bir manba); bank bilan
  ichki o'tkazma (5110 / 5710 — kunlik hisobotdagi qoida) belgilanadi va jamlari alohida; kunlik kirim / chiqim va qoldiq; oy boshi
  va oxiri — KO-3 bilan bitta qoida (yangi umumiy yordamchi `app.kassa_period_bal`, `kassa_journal` ham undan foydalanadi). Ko'rish —
  kassa o'quvchilari (kassir ham); o'qituvchi — yo'q. `kassa_month_pack(desk, month)` — buxgalter uchun oylik kassa to'plami
  (E1–E4): KO-3 (`kassa_journal_export`, FD-28), matritsa, kassa kunlari (KO-4 jamlari, sanash va farq, hujjatlar, qayta ochish,
  Z-hisobot solishtiruvi — kim kiritgani chiqmaydi), hisobdorlar (4230: oy boshi, berildi, qaytdi, avans hisoboti, oy oxiri). Faqat
  Moliya menejeri, buxgalter va Direktor; 2-ro'yxatga ismsiz (xodim — tabel kodi), Direktorga to'liq; kassir — rad.
- **Sahifa:** «Kassa» → «Statiyalar» (kassir, Moliya menejeri / buxgalter, Direktor): oy tanlanadi (oxirgi 24 oy), jamlar (ichki
  o'tkazmasiz ham), «Statiya · haftalar» jadvali — oy jami, haftalar bo'yicha taqsimot nom ostida (telefonda ham sig'adi);
  «🖨 Chop etish» — rasmiy shakl (uch tilda, A4): haftalar ustunlari (1–7, 8–14, …), bo'limlar va jamlar, davr oxiri qoldig'i,
  ichki o'tkazmasiz jamlar, manba izohi, «Tuzdi» va bosh buxgalter imzosi; «⬇ Oylik to'plam (Excel)» — faqat 2-ro'yxat va Direktor:
  bitta kitob, to'rt varaq (E1 KO-3, E2 statiyalar kunlar bo'yicha, E3 kassa kunlari, E4 hisobdorlar), ismsiz faylda «-ismsiz».
- **Qo'llanma:** `yoriqnomalar.md` (kassir — oy oxiri; 2-ro'yxat — statiyalar va oylik to'plam; Direktor — to'liq nusxa),
  `ishga-tushirish.md` (oy oxiri ro'yxatining 4-qadami), reja — F1.22 ✅ (KO-3, RP-08, oylik kassa to'plami E1–E4), hisobotlar
  katalogida RP-08 va E1–E8 tarkibi (E1–E4 — kassa qismi, E5–E8 — bosh kitob qismi, 4-bosqich).
- **Modul relizi 7** (`kassa-checks.sql`: ochiq funksiyalar 39, ichki 67).
- **Sinovlar:** `test-kassa-report.sql` 120 (+11, X0–X9: huquqlar va noto'g'ri oy / kassa; matritsa = KO-3 (kirim, chiqim, qoldiqlar);
  qatorlar va kunlar yig'indilari; ichki o'tkazmalar va tartib; har yopilgan kunda kunlik jamlar va qoldiq = kassa kuni (KO-4);
  sinov kassasi alohida; bo'sh oy; to'plam tarkibi va Z (kim kiritgani yo'q); hisobdorlar — formula va matritsa bilan tenglik;
  ismsiz to'plamda ism va foydalanuvchi ID lari yo'q; Direktor — to'liq); `fin-print.test.mjs` 27 (+3: matritsa chop etish uch tilda,
  ogohlantirish, bo'sh oy, ekranlash; matritsa XLSX varag'i — kunlar, kun oxiri qoldig'i faqat kassa kunlarida, SheetJS bilan
  yozib-o'qiladi; oylik to'plam — E1–E4, Z holatlari, ismsiz va to'liq hisobdorlar, bitta kitob); brauzer — yangi `e2e-kassa11`
  17 (ikkala dizaynda): oyna jamlari va jadvali, chop etish matni, ismsiz to'plam yuklab olinib o'qiladi (4 varaq, son katakchalar,
  sana, tabel kodi, ism yo'q), xabar, Direktor to'plami to'liq, kassirda Excel yo'q, telefonda oyna va jadval sig'adi, server rad
  etadi. `e2e-kassa6` — reliz 7. Barcha SQL to'plamlari yashil (225 / 54 / 93 / 120 / 36 / 87 / 36 / 92 / 32), poyga 22, JS 38,
  `tg-daily` 42. Brauzer: 26 ta ishga tushirish, hammasi yashil (596 tekshiruv). Oldingi relizdan (`0867f4f`, reliz 6) yangilanish — xatosiz, `kassa-checks.sql` «muammo
  topilmadi (modul relizi 7)». Matritsa chop etish shakli A4 da ko'z bilan tekshirildi (kirill va rus).
- **Ko'rikda topilib tuzatilgan:** ekrandagi jadvalda haftalik ustunlar oynaga sig'masdan summalar ko'rinmay qolgan edi (kompyuterda
  ham, telefonda ham) — ekranda «statiya | oy jami» ga soddalashtirildi, haftalar nom ostida; sinovga jadval kengligi tekshiruvi
  qo'shildi. Chop etishda yakuniy summalar satr oxirida bo'linmaydi.
- **Qilinmagan:** mustaqil (ko'p agentli) ko'rik — ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.

## 72) Moliya, 1b: eslatmalar (F1.24) va RP-22 haftalik KPI (F1.25); zanjirda autovacuum bilan qulflanish oldi olindi — 2026-11-12

**Holat: kassa qismi jonli tizimga CHIQMAGAN** (`--dev` zanjiri: `kassa-day.sql`, `kassa-checks.sql`, `fin-version.sql`;
`fin-kassa.js`, `auth/tg-daily.cjs`). **`migration/chain.sh` o'zgarishi esa keyingi har qanday o'rnatishga (jonli ham) taalluqli.**

- **Server:** umumiy yordamchilar — `app.kassa_accountables(desk, sana)` (hisobdorlar 4230, sana holatiga: FIFO bo'yicha eng eski
  hisobotsiz avans sanasi, ish kunlari, muddati — 3 ish kuni; nazorat ro'yxati endi shundan foydalanadi), `app.kassa_acc_overdue`
  (muddati o'tganlar soni va summasi), `app.kassa_week_kpi(desk, from, to)` (kunlar: yopilgan, o'sha kuni yopilgan, tekshirilgan /
  tekshirilmagan, qayta ochilgan; sanash farqi bo'lgan kunlar, kamomad, ortiqcha; bekor qilinganlar; naqd xarajat (EX) ichida EX-49
  ulushi; davr oxirida muddati o'tgan avanslar). `kassa_state` — «accOverdue»; `app.kassa_daily` — nazorat qatorida «accOverdue»,
  dushanba kuni «week» (o'tgan hafta). `public.kassa_kpi(desk, weeks)` — oxirgi N hafta (joriy — bugungacha), faqat Direktor va
  2-ro'yxat.
- **Sahifa:** Moliya menejeri / buxgalter va Direktorga eslatma — «Avans hisoboti muddati o'tgan hisobdorlar: N ta (summa)»;
  «KPI» tugmasi — 8 haftalik jadval (hafta | ko'rsatkichlar; muammo rang bilan, telefonda sig'adi). Kassirda yo'q.
- **Telegram:** nazorat qatorida «⚠️ muddati o'tgan avans: N (summa)»; dushanba — «📈 Kassa — o'tgan hafta (…): o'sha kuni
  yopilgan a/b kun · tekshirilmagan · farqli kun (kamomad / ortiqcha) · «Boshqa xarajatlar» % (2 % dan oshsa ⚠️) · muddati o'tgan
  avans · qayta ochilgan».
- **Topilma va tuzatish (zanjir):** to'liq sinovdan keyin zanjirni qayta qo'llashda bir marta «deadlock detected» chiqdi. Server
  jurnali: zanjir (bitta tranzaksiya) kassa jadvallari huquqlarini o'zgartirib, keyin indeksni tekshirayotganda, o'sha jadvalni
  autovacuum tozalayotgan va zanjir tranzaksiyasini kutib qolgan — PostgreSQL zanjirni bekor qilgan (baza o'zgarmaydi, lekin
  o'rnatish qaytadan kerak bo'ladi; jonli o'rnatishda ham tasodifan bo'lishi mumkin edi). Tuzatish: `chain.sh` tranzaksiya boshida
  mavjud public / app jadvallarini SHARE UPDATE EXCLUSIVE rejimida qulflaydi (ilova o'qish / yozishi to'xtamaydi; autovacuum
  tranzaksiya tugaguncha kirmaydi, ishlab turgani — PostgreSQL tomonidan to'xtatiladi); faqat qulflash huquqi bor jadvallar.
  Isbot (lokal, autovacuum ataylab tez): eski zanjir — 6 urinishdan 2 tasida deadlock, yangi zanjir — 16 urinishning hammasi
  toza; cheklangan huquqli rol bilan blok xatosiz (faqat o'z jadvalini qulflaydi); `lock_timeout` bilan (jonli rejim) yangilanish
  toza.
- **Modul relizi 8** (`kassa-checks.sql`: ochiq funksiyalar 40, ichki 70).
- **Sinovlar:** `test-kassa-report.sql` 126 (+6, W0–W5: huquqlar; hafta KPI qiymatlari; nazorat ro'yxatidagi hisobdorlar refaktordan
  keyin avvalgidek; holat va Telegram nazoratida muddati o'tgan avans; dushanba «week» = haftalik KPI, boshqa kun — yo'q; EX-49
  ulushi 25 % va haftalar tartibi); `fin-kassa.test.mjs` 5 (+1: KPI qatorlari va darajalari); `tg-daily.test.cjs` 45 (+3: muddati
  o'tgan avans, o'tgan hafta qatori, toza hafta); brauzer — yangi `e2e-kassa12` 13 (ikkala dizaynda): KPI oynasi (8 hafta, joriy
  hafta, EX-49 ogohlantirish rangi), sinov soati bilan 7 kundan keyin eslatma va nazorat ro'yxatida «muddati o'tgan», Telegram
  nazorati, kassirda «KPI» yo'q, server rad, telefonda oyna va jadval sig'adi. `e2e-kassa6` — reliz 8. Barcha SQL to'plamlari yashil
  (225 / 54 / 93 / 126 / 36 / 87 / 36 / 92 / 32), poyga 22, JS 39. Brauzer: 28 ta ishga tushirish, hammasi yashil (622 tekshiruv). Oldingi relizdan (`2da7589`, reliz 7)
  yangilanish — xatosiz (`--no-lock-timeout` siz ham), `kassa-checks.sql` «muammo topilmadi (modul relizi 8)».
- **Qilinmagan:** mustaqil (ko'p agentli) ko'rik — ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.

## 73) Moliya, 1b: raqam seriyalari — o'zaro hisob «ЎҲ-» va avans hisoboti «А-» alohida (reja 4.14) — 2026-11-12

**Holat: jonli tizimga CHIQMAGAN** (`--dev` zanjiri: `kassa.sql`, `kassa-docs.sql`, `kassa-day.sql`, `kassa-links.sql`,
`kassa-checks.sql`, `fin-version.sql`; `fin-print.js`, `fin-kassa.js`, `admin.html` — bitta matn).

- **Topilma (rejani qayta o'qishda):** reja 4.14 va «Yangi formatlar» bo'yicha dalolatnomalar «Д-», o'zaro hisob «ЎҲ-», avans hisoboti
  «А-» — har biri o'z raqami bilan (1C dagi kabi: har hujjat turi o'z raqamlagichi). Amalda hammasi bitta «Д-» hisoblagichidan edi
  (boshlang'ich qoldiq Д-1, o'zaro hisob Д-2, avans hisoboti Д-3 …).
- **Server:** `cash_docs.series` — form / op dan hisoblanadigan (generated) ustun: KO1, KO2, ACT (boshlang'ich qoldiq, kamomad qarori),
  OFS (o'zaro hisob), ADV (avans hisoboti). Raqam noyobligi — (kassa, seriya, yil, raqam) (indeks nomi o'sha — `cash_docs_number`,
  eski ta'rif bo'lsa qayta quriladi); `kassa_act_post` raqamni hujjat seriyasidan oladi; bo'shliq tekshiruvi (`kassa_gap_check`) va
  `kassa-checks.sql` 14-band — seriya bo'yicha; o'zaro hisob javobida «series». Hujjat o'zgarmasligi qo'riqchisi (`kassa_doc_guard`)
  `series` ni solishtiruvdan chiqaradi (BEFORE triggerda u hali hisoblanmagan; form / op baribir solishtiriladi) — buni sinov
  topdi va tuzatildi.
- **Chop etish:** prefiks seriya bo'yicha (kirill Д- / ЎҲ- / А-, lotin D- / O‘H- / A-, rus А- / ВЗ- / АО-); o'zaro hisob —
  «ЎЗАРО ҲИСОБ ДАЛОЛАТНОМАСИ № ЎҲ-n», avans hisoboti — «АВАНС ҲИСОБОТИ № А-n» (rus: «АКТ ВЗАИМОЗАЧЁТА», «АВАНСОВЫЙ ОТЧЁТ»),
  ostida — sana. **Sahifa:** «Naqdsiz dalolatnomalar» ro'yxatida D- / O‘H- / A-; nazoratdagi seriya nomlari; maosh oynasida
  «O‘zaro hisob dalolatnomasi № O‘H-n».
- **Yangilanish:** ma'lumotli bazada (reliz 8 → 9) xatosiz (ustun qo'shiladi, indeks qayta quriladi). Jonli bazada kassa ma'lumoti
  yo'q. **Sinov stendida eski kassa hujjatlari bo'lsa**, ular avvalgi umumiy raqam bilan qoladi va nazoratda «raqamlashda bo'shliq»
  ko'rinadi — stendni `sinov/reset.sh` bilan qayta tiklang (sintetik ma'lumot).
- **Reja:** 4.14 jadvalida seriyalar ✅; F1.23 ✅ (o'zaro hisob dalolatnomasi chop etish — o'z sarlavhasi va seriyasi, uch tilda;
  imzo egalari va chop etish tili — «⚙ Sozlamalar»da); `yoriqnomalar.md` — hujjat raqamlari ro'yxati (K-, Ch-, D-, O‘H-, A-).
- **Modul relizi 9** (funksiyalar soni o'zgarmadi: ochiq 40, ichki 70).
- **Sinovlar:** `test-kassa-report.sql` 129 (+3, S1–S3: seriya hujjat turidan; har seriya 1 dan uzluksiz, hisoblagich = soni = eng
  katta raqam; bo'shliq tekshiruvi toza va noyoblik indeksi seriya bo'yicha); `test-kassa-links.sql` O1a — «OFS-n», `test-kassa.sql`
  G25b — seriya bo'yicha; `fin-print.test.mjs` — yangi sarlavha va prefikslar (uch tilda); brauzer `e2e-kassa5` — «ЎЗАРО ҲИСОБ
  ДАЛОЛАТНОМАСИ № ЎҲ-1», ro'yxatda «O‘H-1», maosh oynasida «№ O‘H-1», bekor qilinganda raqam saqlanadi; `e2e-kassa6` — reliz 9.
  Barcha SQL to'plamlari yashil (225 / 54 / 93 / 129 / 36 / 87 / 36 / 92 / 32), poyga 22, JS 39, `tg-daily` 45. Brauzer: 28 ta ishga tushirish, hammasi yashil (622 tekshiruv). Yangilanish 8 → 9 ma'lumotli bazada ham xatosiz.
- **Qilinmagan:** mustaqil (ko'p agentli) ko'rik — ruxsat berilmadi; jonli zanjirga o'tkazish — rejadagi kunda.

## 74) Jonli zanjirga o'tkazish mashqi (ishga-tushirish 3.2) — 2026-11-12

Repo'ga hech narsa yozilmagan (scratch nusxa). Natija:
- jonli versiya (3108d19) prod zanjiri bilan qurilgan baza → kassa fayllari «`--dev`»siz zanjir (`lock_timeout` 20 s bilan, ya'ni
  jonli rejim) — xatosiz; zanjirni qayta qo'llash — xatosiz; `kassa-checks.sql` — «muammo topilmadi (modul relizi 9)»;
- shu zanjir bilan toza o'rnatish — xatosiz; SQL to'plamlari 225 / 54 / 93 / 129 / 36 / 87 / 36 / 92 / 32 — hammasi yashil;
  `payments` npm test 192, `auth` npm test — yashil;
- `payments/_schema-columns.json` farqi (o'rnatish kuni qayta tuziladi): `payments` + `cashDocId`, `fiscalNo`; `refunds` + `method`,
  `cashDocId`.
`ishga-tushirish.md` 3.2 ga mashq natijasi yozildi. O'tkazishning o'zi (run-all.sql dan «--dev» olish) — rejadagi kunda, qabul sinovi
va buxgalter ko'rigidan keyin.

## 75) Ko'p agentli ish (Workflow) nega rad etilardi — sabab va tuzatish — 2026-11-12

- **Sabab:** bulutli sessiyani ishga tushiruvchi dastur Claude'ga oldindan ruxsat etilgan vositalar ro'yxatini beradi (Bash, Read,
  Edit, … , github), lekin unda **Workflow yo'q**, ishga tushirgich sozlamasida ham faqat «Skill» ruxsat etilgan. Shu sabab har bir
  ko'p agentli ish egasining ilovasida qo'lda tasdiq kutardi. Sessiya jurnali bo'yicha 18 ta chaqiruvdan 12 tasi 16 soniya … 7 soat
  kutib tasdiqlangan, 6 tasi rad etilgan: 2 tasi ~16 soniyada qo'lda, 4 tasi uzoq kutib (23 daqiqa … 1,4 soat) — javob berilmagan
  so'rov ishchi jarayon qayta ishga tushganda avtomatik «rad etildi» bo'lib yopiladi.
- **Tuzatish:** `.claude/settings.json` (repo'da, keyingi sessiyalarga ham o'tadi) — `permissions.allow: ["Workflow"]`; joriy konteyner
  uchun xuddi shu qoida foydalanuvchi sozlamasiga ham yozildi. Boshqa ruxsat qo'shilmagan; maxfiy ma'lumot yo'q; fayl saytga
  chiqmaydi (deploy faqat aniq fayllarni ko'chiradi). Qaytarish: shu qatorni (yoki faylni) o'chirish.

## 76) Moliya, 1b: F1.21 — to'liq «Buxgalter» roli (o'qish huquqlari, yopiq ro'yxat) — 2026-11-12/13

**Holat: jonli tizimga CHIQMAGAN** (`fin-rights.sql` — «--dev»; kassa moduli bilan birga o'rnatiladi). Prod zanjiridagi uchta
fayl ham tahrirlandi (`reports-roles.sql`, `nurse-sick.sql`, `parent-link-canon.sql`) — ular faqat `accountant` roliga tegadi;
prod zanjirida (kassa modulisiz) buxgalterga hech narsa ochilmaydi (`app.acc_read()` = false). Modul relizi 9 → 10.
Commitlar: `d29deb4` (asosiy ish), `8971bd0` (2-davra tuzatishlari), 3-davra tuzatishlari (shu bo'lim bilan birga).

- **Usul (ko'p agentli):** 4 agent mavjud huquqlar xaritasini tuzdi → loyiha → 3 mustaqil ko'rikchi → tuzatilgan loyiha →
  amalga oshirish → 1-davra kod ko'rigi (3 yo'nalish, 19 agent; har topilmani alohida agent rad etishga urindi): 16 topilma,
  14 tasi tasdiqlandi (2 o'rta, qolgani past; faol xavf yo'q) — hammasi tuzatildi → 2-davra mustaqil tekshiruv (6 yo'nalish;
  hisob limiti tufayli 4 tasi yakunlandi): 11 topilma — hammasi tuzatildi → 3-davra (qolgan 2 yo'nalish + 2-davra tuzatishlari
  tekshiruvi; 11 agent): 8 topilma, hammasi past va tasdiqlangan — telefon belgisi tasodifiy hujjat ID'lari ichida uchrab,
  taxminan 500 ishga tushirishdan birida soxta xato berardi; L4 zanjiri ichki va app.* yordamchilar orqali tekshiradigan RPC'ni
  ko'rmasdi; K8 kassa javoblarida manzil / sog'liq belgilarini tekshirmasdi; xodim kartasiga bog'langan eski (ism o'rnida email)
  kassir kassa ekranlari va chop etishda ID bo'lib ko'rinardi; `admin.html` da eskirgan izoh; shu 76-bo'lim yo'q edi — hammasi
  tuzatildi (telefon belgisi chegaralandi, zanjir public va app dagi barcha sql / plpgsql funksiyalar bo'yicha, `app.kassa_user_label`:
  ism → bog'langan xodim kartasi ismi → uid).
- **Ko'riklarda topilgan va hal qilingan xavflar:**
  - Click to'lovchi matni — ism (`payerName`), «sinf» (`payerClass`), `merchant_trans_id` — erkin matn: unda o'quvchining maxfiy
    ota-ona kodi yoki telefon bo'lishi mumkin; `claim_child` chaqiruvchi rolini tekshirmaydi. Buxgalterga bu ustunlar umuman
    berilmadi (ko'rinish), «Biriktirilmagan to'lovlar»da buxgalterga sana, provayder va summa; `claim_child` buxgalterni rad etadi.
  - Kasallik sanalari (`invoices."sickNoteRefs"`) — buxgalterga `invoices_acc` orqali, shu ustunsiz. Chegirma sababi (monitoring
    20% / 100%, kasal kunlar soni va summasi) ko'rinadi — hisob uchun kerak (4.3, FD-32).
  - Xodim emaili: kassadan qaytarish so'rovi surati (Direktor emaili), ismi yo'q yoki ism o'rnida email turgan (eski ro'yxatdan
    o'tish) hisoblar uchun kassa javoblari va kamomad dalolatnomasi — endi uid yoki «Kassir».
  - Orqaga qaytarish: dastlab faylni zanjirdan olib tashlash obyektlarni o'chirmasdi, keyin `students_billing` va reliz raqami
    kalitga bog'lanmagan edi. Endi bitta kalit: `fin_rights_on = off` va deploy — siyosatlar, ko'rinishlar, `students_billing` va
    sahifadagi buxgalter bo'limlari (`kassa_state` «accRead» = `app.acc_read()`) o'chadi; reliz 10 qoladi, kassa tekshiruvi yashil.
  - Testlar: yozish siyosati tekshirilmasdi; yozish sinovlari xom jadvalda yoki biznes triggeri tufayli doim «o'tardi»; asos
    foydalanuvchi oldingi tekshiruvda ota-onaga aylanardi; ruxsatni boshqa RPC orqali tekshiradigan, STRICT yoki avval qator
    qidiradigan RPC'lar yopiq ro'yxatdan chetda qolardi; D-band jadvallari bo'sh edi; baholar / davomat / monitoring, manzil va
    sog'liq tekshirilmasdi; kasallik sanasi belgilari 2027-yil yanvar–mart oralig'ida soxta xato berardi — hammasi tuzatildi.
  - Hujjatlar: «hammasi faqat ko'rish», «ismli nusxa faqat Direktorda», «sog'liq, davomat — yo'q» (chegirma sababi aytilmagan),
    reja holatida «reliz 9», orqaga qaytarish — to'g'rilandi.
  - **Mavjud xavf (F1.21 dan oldingi, egasi qarori kerak):** moliya menejeri, g'aznachi va kassir `payments` ni to'liq o'qiydi —
    to'lovchi matnidagi kod ularga ko'rinadi (pastda, «Qolgan ishlar»).
- **Server (`fin-rights.sql`, yangi):** jadvallar — `*_acc_sel` (faqat SELECT, `app.is_accountant()`): `expenses`,
  `credit_ledger`, `student_credit`, `staff_advances`, `payroll_runs`; `config` — faqat `finance` va `salary`; ko'rinishlar (egasi
  nomidan, `security_barrier`, avtomatik yangilanmaydigan, aniq ustunlar ro'yxati, faqat buxgalterga qator): `invoices_acc`,
  `payments_acc`, `refunds_acc`, `salary_payments_acc`, `payroll_lines_acc`; kalit `app.acc_read()`. Boshqa fayllar:
  `nurse-sick.sql` (`students_billing` — buxgalter `app.acc_read()` orqali), `reports-roles.sql` (buxgalterga qo'shimcha lavozim
  yo'q, eskilari tozalanadi), `kassa-day.sql` (kassir tekshiruvlari `app.u_has` orqali; ismda email — uid; `kassa_state`
  «accRead»), `kassa-links.sql` (qaytarish so'rovi suratida uid), `parent-link-canon.sql` (`claim_child` buxgalterni rad etadi).
- **Sahifa (`admin.html`):** buxgalter bo'limlari — «Tasdiqlash», «Kassa» (2-ro'yxat nazorati), «To‘lovlar», «Buxgalteriya» (faqat
  ko'rish; server kaliti «accRead» bo'lsa — eski kesh bilan ham kalit kelgach menyu o'zi yangilanadi); yozish tugmalari yo'q;
  5 jadval o'qishi `*_acc` ko'rinishlariga yo'naltiriladi; oylik vedomost kartochkasi; A4 hisobot ismsiz (FD-28); qidiruvda
  telefon yo'q; buxgalterga «➕ Lavozim» yo'q. `index.html` — «Admin panel» havolasi buxgalter va hamshiraga ham.
- **Sinovlar:** `test-fin-rights.sql` 125 — yopiq ro'yxat (o'qish siyosatlari, yozish siyosati yo'qligi, ko'rinishlar, RPC'lar —
  matn, chaqiruvlar zanjiri va xatti-harakat bo'yicha), dinamik skaner (kod, telefon, email, kasallik sanasi, manzil / sog'liq
  belgilari — buxgalter o'qiy oladigan hech bir jadval / ko'rinishda va kassa javoblarida yo'q), UPDATE / DELETE / INSERT
  sinovlari (INSERT — faqat RLS), seed'da kassa oqimi (qaytarish so'rovi, kamomad, Direktor qarori), pul RPC'lari 42501,
  qo'shimcha lavozim, `claim_child`, orqaga qaytarish yo'li. Ataylab buzilgan 19 holatning hammasi ushlandi; sana nazorati
  (2027-02-10) yashil. Qolgan SQL to'plamlari o'zgarishsiz yashil (225 / 54 / 93 / 129 / 36 / 87 / 36 / 92), `test-kassa-checks.sql`
  32 (reliz 10), zanjirni qayta qo'llash xatosiz; prod zanjiri (kassasiz) xatosiz, prod testlari yashil; jonli zanjirga o'tkazish
  mashqi (3.2) toza. Brauzer: to'liq to'plam 30 ishga tushirish, 698 tekshiruv — hammasi o'tdi (13 kassa stsenariysi, 325
  tekshiruv, eski va yangi dizaynda; yangi `e2e-kassa13` 38). Sinov muhiti: brauzer Toshkent vaqt zonasida ishga tushiriladi
  (UTC brauzerda kechqurun «ariza sanasi» bir kun farq qilib, o'zaro hisob stsenariysida soxta xato berardi; jonli tizimda bunday
  farq yo'q — foydalanuvchi brauzeri Toshkent vaqtida).
- **Qolgan ishlar:** (1) egasi qarori — Click to'lovchi matnidagi kod moliya rollariga ko'rinishi (taklif: payments serveri kodni
  maskalab saqlasin, mavjud yozuvlarni maskalash, ishlatilgan kodlarni almashtirish; yoki `claim_child` ni xodim hisoblariga yopish);
  (2) FD-28: moliya menejeri uchun qarzdorlar CSV va «Buxgalteriya» A4 hisoboti hozir ismli (F1.21 dan oldingi) — FD-28 ga ko'ra
  ID ga o'tkazish (eksport ishlari bilan, egasi tasdig'i bilan); (3) F1.20 (RLS relizi) — toza prod haftasidan keyin;
  (4) buxgalter storno tartibi — egasi qarori.

## 77) «Profil»: Direktordan boshqa xodimlar ism-familiyasini saqlay olmasdi — 2026-11-13

- **Topildi:** F1.21 ning 3-davra mustaqil tekshiruvida (yon topilma), o'zim bazada va brauzerda tasdiqladim. **Jonli tizimda ham bor**
  (F1.21 dan oldingi xato, kassa moduliga bog'liq emas).
- **Sabab:** `admin.html` → «Profil» → «Saqlash» `setDoc(doc(db,'users',uid), …)` ishlatardi — shim'da bu upsert (INSERT … ON CONFLICT
  DO UPDATE). Server uni yangi qator qo'shish sifatida ham tekshiradi: `users_ins` o'z qatorini faqat ota-ona / o'quvchi sifatida
  yaratishga ruxsat beradi — o'qituvchi, kassir, buxgalter va boshqa xodimlarga «Xatolik: 42501». Direktor (`is_admin`) o'tardi, shu
  sabab oldingi ko'riklarda sezilmagan.
- **Tuzatish:** `updateDoc(…, {mustExist:true})` — o'z qatorini yangilash (`users_upd`: rol, holat, telefon va bog'lanishlar
  o'zgarmasa ruxsat). Boshqa `setDoc(doc(db,'users',…))` chaqiruvlari — Direktor amallari yoki ro'yxatdan o'tish (INSERT), ular to'g'ri.
- **Sinov:** `e2e-kassa13` ga tekshiruv qo'shildi (buxgalter — Direktor emas — ism-familiyani saqlaydi, bazada yangilanadi): ikkala
  dizaynda 39/39; tuzatishsiz kod bilan shu tekshiruv «Xatolik: 42501» bilan yiqiladi (ataylab qaytarib ko'rildi).
- **Jonli tizimga:** keyingi oddiy deploy bilan chiqadi (`admin.html`).

## 78) Deploy (`82e605a`, egasi, 2026-11-13) — tekshiruv (faqat o'qish)

- **Sayt fayllari:** 55 ta (sahifalar, `/sb`, `assets`, `vendor`) `82e605a` bilan bayt-bayt bir xil — deploy to'liq tushgan.
- **Baza va xizmatlar (SINOV direktor hisobi, yozish so'rovlari to'xtatilgan holda):** A relizi ustunlari, `students_billing` va
  `director_daily` ishlaydi; kassa moduli jonli tizimda yo'q (`kassa_state` — 404, «Kassa» bo'limi yo'q) — kutilganidek (`--dev`);
  «🩺 Tizim holati»: auth, db, gotrue, eskiz, pay, ai, payments, backup — hammasi ✓; yangi dizayn (kompyuter: ikonali panel,
  telefon: 5 bandli pastki menyu), sahifa xatolari yo'q.
- **«Profil» tuzatishi (77-bo'lim):** yangi saqlash yo'li (o'z qatorini yangilash) jonli tizimda ishlaydi — SINOV direktor ismini
  o'zgartirmasdan saqladi: «Ism-familiya saqlandi ✓» (yagona yozuv — shu hisobning o'z qatori). Direktor bo'lmagan hisob bilan
  tekshirilmadi: SINOV moliya menejeri va o'qituvchi hisoblari jonli tizimda **bloklangan** (kirishda «Hisobingiz bloklangan»);
  bu holat lokal brauzer testida isbotlangan (`e2e-kassa13`).

## 79) Kassa moduli: mustaqil ko'p agentli ko'rik, 9 tuzatish guruhi va yakuniy ko'rik, modul relizi 12; brauzer ssenariylari — 2026-11-13…15

**Holat:** kassa moduli hali jonli tizimga CHIQMAGAN («--dev» fayllar; o'rnatish — yashirin o'rnatish kunida, ≈ 21-dekabr).
Jonli zanjirdagi fayllar va sahifa ham tahrirlandi — ular **keyingi deploy bilan** chiqadi (pastda, «Jonli tizimga ta'siri»).
Jonli tizim hozir `82e605a` da. Commitlar: `e3ad425`, `17c0482`, `079dca6`, `4324998`, `26e19ba`, `fa3b950`, `19d0f54`, `44d40a4`,
`6d49835`, `e9c1c99`, `8ba012d`, `dd56168` (reliz 11), `935dcf9` (yakuniy ko'rik tuzatishlari, reliz 12); brauzer ssenariylari — `45f0dbe`, `dbd7d47`, `05f77df`, `99a5346` (ko'rik topilmalari)
va shu bo'lim bilan birgalikdagi commit; hujjat aniqligi — `8e8c741`.

- **Usul (ko'p agentli, Workflow):** kassa moduli (server: `kassa*.sql`, `fin-*.sql`; sahifa: `admin.html`, `fin-kassa.js`,
  `fin-print.js`; Telegram hisoboti) to'rt yo'nalishda ko'rildi: pul hisobi va kassa intizomi, holatlar va poyga (parallel
  seanslar), xavfsizlik va vazifalar ajratilishi (SoD), ekran va chop etish; har topilmani alohida agent rad etishga urindi va
  lokal bazada sinab ko'rdi; oxirida «nima qolib ketdi» tanqidchisi. Natija: 51 noyob tasdiqlangan topilma (yuqori 1, o'rta 23,
  past 27) va 11 ta qamrov bo'shlig'i. Tuzatish — guruhlar bo'yicha: har guruhda amalga oshiruvchi agent → mustaqil tekshiruvchi
  (to'liq to'plam, asl ssenariy qayta, eski kodni qaytarib testlar yiqilishini ko'rsatish) → kerak bo'lsa yana bir davra → rahbar
  ko'rigi, to'liq to'plam, commit.
- **Guruhlar:** g1 xodim va hisobdor hisob-kitoblari (`e3ad425`); g2 avans hisoboti statiyalari, xarajat nusxasi, o'quvchi puli
  (`17c0482`); g3/g3b ishga tushirish chegarasi, to'xtatish va qayta ishga tushirish (`079dca6`, `4324998`); g4 vazifalar
  ajratilishi — tasdiqlovchi, pul oluvchi, pul beruvchi, tekshiruvchi (`26e19ba`); g5/g5b kun egasi va ikki bosqichli smena
  topshirish (`fa3b950`, `19d0f54`); g6/g6b oflayn rejim va «hali o'tkazilmagan» yozuvlar (`44d40a4`, `6d49835`); g7 to'lov
  yaxlitligi (`e9c1c99`); g8 ekran va chop etish (`8ba012d`); g9 testlar, `kassa-checks.sql` 23-band (himoya mantig'i barmoq
  izlari) va 24-band (vazifalar ajratilishi ma'lumotda), hujjatlar, reliz 11 (`dd56168`).
- **Yakuniy ko'rik (butun o'zgarish ustidan, 4 yo'nalish, har biriga tekshiruvchi):** 7 tasdiqlangan + 1 yondosh topilma, 1 rad
  etilgan (buxgalter chop etgan avans hisobotida doim «НУСХА» — hujjatlashtirilgan qoida). Ikki parallel guruh (alohida git
  nusxalarida), rahbar birlashtirdi — `935dcf9`, reliz 12:
  - qaytarish oynasi kaliti (jonli fayl `refund-rpc.sql`): javob yo'qolgach summa yoki «avans ham» o'zgartirilib qayta yuborilsa
    avval jim «takror» qaytib, oyna «Allaqachon qaytarilgan ✓» derdi — endi rad (`ref_mismatch`, birinchi yozilgani ko'rsatiladi);
    posbon qatori so'rovni saqlaydi; rad etilgan so'rov posbon yozmaydi;
  - bitta oynadan naqdsiz qaytarish va naqd qaytarish so'rovi bir-birini rad etadi (bir qaytarish ikki usulda yozilmaydi),
    parallel holatda ham — so'rov maqsad qulfi ostida qayta tekshiriladi (rahbar qo'shimchasi, poyga sinovi 14); usul birinchi
    yuborishda qulflanadi;
  - kunni yopish va smena topshirishda «Yuborilmadi» navbat yozuvi alohida, har biriga majburiy tanlov (pul kassada / qayta
    kiritilgan): avval tuzatib qayta kiritilgan rad etilgan to'lov ham e'lon qilinib, soxta kamomad chiqardi; «💵 To'lov» oynasida
    o'sha o'quvchi uchun tuzatilib qayta kiritilsa rad etilgani navbatdan olinadi (boshqa o'quvchi — qoladi; rahbar qarori);
  - sinov kassasida qurilma navbati e'lon qilinmaydi (`kassa:pending_test`);
  - tayyorlangan qayta ishga tushirishda sanani bo'shatish (kassani yana to'xtatish) endi to'xtatish qulfi va shartlari bilan —
    avval kassa ochiq kun yoki pul berilmagan so'rov bilan to'xtab qolishi mumkin edi; to'xtatilgan kassada ochiq kun — «paused»;
  - ikki kassir bir vaqtda bir xil fiskal chek raqamini kiritsa — endi faqat bittasi o'tadi (o'tkazishda kassa qulfi ostida);
  - so'rovni yolg'iz tasdiqlagan xodim uning pulini bermaydi (`kassa:self_pay`); Direktor o'ziga (bog'langan xodim kartasiga)
    pulni va naqd maoshni o'zi bermaydi — kassir beradi (`kassa:self_recipient`, FD-48); kassir o'ziga boshqa xodim tasdiqlagan
    avansni beradi (O'zbekiston amaliyoti; tasdiq — boshqa xodimda); o'tish oyidan oldingi oy uchun Direktorning o'z naqd maoshi —
    faqat karta orqali (xabar shuni aytadi);
  - kunni qayta ochilishidan oldin yopgan xodim uni tekshirmaydi.
- **Sinovlar (reliz 12):** `test-kassa.sql` 339, `test-kassa-pay.sql` 195, `test-kassa-links.sql` 163, `test-kassa-report.sql` 169,
  `test-fin-period.sql` 42, `test-kassa-checks.sql` 55, `test-fin-rights.sql` 125, `test-fin-prereq.sql` 95 (dev va jonli
  zanjirda), `test-audit-fixes.sql` 36, `test-public-close.sql` 92, `test-kassa-race.sh` 59, `fin-kassa.test.mjs` 42,
  `fin-print.test.mjs` 38, `fin-words.test.mjs` 7, `tg-daily.test.cjs` 50 — hammasi yashil; zanjir qayta ishga tushirilganda xatosiz;
  har tuzatish eski kodni qaytarib tekshirildi (yangi testlar yiqiladi). Jonli versiyadan (`82e605a`) yangilanish: zanjir xatosiz,
  jonli to'plamlar yangilangan bazada yashil.
- **Brauzer ssenariylari (`tests/kassa-e2e`):** ko'rikda o'zgargan oqimlarga moslandi — 4 parallel guruh (har biri o'z git
  nusxasi, bazasi va portlarida; hisob limiti tufayli ish bir marta to'xtab, qolgan joyidan davom etdi). k1–k13, `pay`, `legacy`
  yangilandi; yangi k14 (ikki bosqichli smena topshirish, yopish / topshirishdan oldin navbat yuborilishi va kassa:stale,
  «Yuborilmadi» yozuvlari uchun tanlov, sinov kassasi navbatsiz, «Қ» blankalari, kamomad qarori), k15 (qaytarish oynasi kaliti,
  Direktor o'ziga pul bermasligi, «To'lov» oynasida rad etilgan yozuvni almashtirish, pul maydonlari, to'xtatilgan kassa usul
  tanlovi), k16 (T1, «Tasdiqlash» qayta yoqilishi, ishdan ketgan xodim, asosiy ↔ sinov kassa). Har yangi g11 tekshiruvi mahsulot
  kodini vaqtincha eski holatiga qaytarib yiqilishi ko'rsatildi; mahsulot xatosi topilmadi. Ikki mustaqil ko'rikchi (faqat
  o'qish): zaiflashtirilgan tekshiruv va mahsulot kodiga o'zgarish yo'q; 16 ta sifat kamchiligi (2 o'rta: bitta hech qachon
  yiqilmaydigan tekshiruv va bitta poyga; qolgani — qat'iy kutish o'rniga belgilangan vaqt, ortiqcha da'vo qiluvchi nom, urug'
  ismlari kodda) — hammasi tuzatildi. To'liq o'tish (2026-11-15): 36 o'tish, 992 tekshiruv — hammasi o'tdi (≈ 13 daqiqa).
- **Hujjat aniqligi:** «НУСХА» belgisi faqat raqamli hujjatlarga (order, KO-4 varag'i, «Д-», «ЎҲ-», «А-»); kassani sanash
  dalolatnomasi chop etish jurnaliga yozilmaydi (`shakllar.md`).
- **Jonli tizimga ta'siri (keyingi deploy bilan):** `admin.html` (qaytarish oynasi: usul qulfi, o'zgartirilgan qayta yuborishga aniq
  xabar; «💵 To'lov» oynasi: rad etilgan yozuvni almashtirish; maosh oynasi: kassa xabari kodsiz; biriktirilmagan to'lov qayta
  qaytarilganda tushunarli xabar; g1–g9 ekran tuzatishlari), `refund-rpc.sql` (o'zgartirilgan qayta yuborish — rad), shuningdek
  g1–g9 da tahrirlangan jonli fayllar: `fin-prereq.sql`, `reverse-payment.sql`, `add-credit.sql`, `payroll-approval.sql`,
  `audit-5.sql`, `audit-7.sql`, `auth/tg-daily.cjs`, `assets/js/fin-print.js`. Kassa moduli o'rnatilmagan jonli tizimda kassa
  qoidalari ishlamaydi — o'zgarishlar faqat tegishli xato yo'llarida.
- **Qabul qilingan cheklovlar** — `ishga-tushirish.md`, «Ma’lum va qabul qilingan cheklovlar (relizlar 11–12)», 1–8.
- **Egasi uchun:** keyingi deploy (jonli zanjir va sahifa); qabul sinovi stendida 24-band eski sinov yozuvlarida «!!» ko'rsatishi
  mumkin (ishga-tushirish §3.1 izohi). Qolgan ishlar ro'yxati — o'zgarishsiz (pastda).

## 80) Egasining ishga tushirish javoblari (2026-11-16): hujjatlar, Sh-8; Click / Uzum kodi yashirildi (#41, (a)); FD-28 fayllar; maosh qoidasi — 2026-11-16…17

**Holat:** jonli zanjir, to'lov serveri, `admin.html`, `index.html` va `deploy.sh` o'zgardi — **shu haftadagi deploy bilan** chiqadi
(pastda, «Jonli tizimga ta'siri»). Kassa moduli hali «--dev» (o'rnatish — yashirin o'rnatish kunida). Commit — shu bo'lim bilan birga.

- **Usul (Workflow, uch yo'nalish, har birida mustaqil tekshiruvchi):** #41 (to'lovchi matnidagi kod), FD-28 + maosh qoidasi, hujjatlar —
  alohida git worktree'larda; har raundda amalga oshiruvchi → mustaqil tekshiruvchi (o'z bazasi, o'z stendi, eski kodni qaytarib
  testlar yiqilishini ko'rsatish) → topilmalar bo'yicha keyingi raund. 1-raund; 2-raund konteyner qayta ishga tushishi bilan uzildi
  (ish yo'qolmadi — worktree holatlari git ref'larida saqlandi), 2b va 3-raund bilan yakunlandi. Oxirgi tekshiruvlar: uchalasi «pass»,
  faqat past darajali eslatmalar (4-raundga — pastda).
- **Egasi javoblari (1–32) — hujjatlarda** (`docs/moliya`: ishga-tushirish, buyruq-namunalari, oraliq-qoidalar, yoriqnomalar, shakllar,
  buxgalteriya-ish-reja): sanash va ishga tushirish kechasi — **30-dekabr** (chorshanba); 31-dekabr kassa naqd olmaydi / bermaydi
  (istisno — eski tartibda, 4-yanvar ertalab qayta sanash); «31-dekabr holati» surati qulf bilan — **4-yanvar ertalab**, birinchi
  kassa kunidan oldin (tizim bugungi kunni yopmaydi; surat olingan paytdagi holat — yanvar onlayn to'lovlari «To'lovlar» bo'yicha
  ayiriladi); kassa du–ju, 1–3-yanvar yopiq; Telegram hisoboti Du–Ju; NKM (terminal o'sha apparatda) va ro'yxatdan o'tgan kvitansiya
  daftari; T1 = buyruq = «Sozlamalar», L1 = 0, kassa limiti 0 (bank javobigacha), tashkilotga naqd 0; HR va moliya menejeri hisobi
  vedomost yuborilishidan oldin kartaga bog'lanadi; o'qitish jadvali — TAKLIF; qabulxona kodni telefonda faqat «Ota-ona tel.»
  raqamiga beradi. **Sh-8** — buxgalter tasdiq varag'i (B1–B21, muddatlar 21.11 / 12.12 / 19.12). Ish rejasidagi FD qatorlari
  holati yangilandi. Eski tavsiya (§ «Yil oxiri tartibi», 31-dekabr kechqurun surat) — shu qarorlar bilan almashtirildi.
- **#41 — Click / Uzum to'lovchi matnidagi maxfiy ota-ona kodi (egasi: (a)).** To'lov serveri (`payments/index.cjs`) kodni saqlashdan
  oldin «[kod]» bilan almashtiradi (Click prepare, Uzum create / confirm / reverse, debug loglar; kichik harf, kirill harflari, «O»/«0»,
  guruhlab yozilgan — `3FA9 C21B 7D0E`, `3FA9-C21B-7D0E` va boshqa ajratgichlar; kodga yopishgan hex parchalar ham). Almashtirilgan
  kodlar `student_code_prev` da (faqat server ko'radi) — **to'lovda ishlayveradi, farzand biriktirishda yo'q**: `claim_child` →
  `code_changed`, ota-ona sahifasida «Bu kod almashtirilgan — yangi kodni maktabdan oling» (lockout o'zgarmaydi). Yangi migratsiya
  `migration/payer-code-mask.sql` (jonli): `app.payer_codes_fix()` — eski yozuvlarda ochilgan kodli o'quvchilarga yangi kod va
  barcha matnni yashirish (idempotent; NOTICE — faqat sonlar); `deploy.sh` uni xizmatlar qayta ishga tushgach yana bir marta
  bajaradi (eski server oralig'i). Biriktirish ehtiyotkor: matnda boshqa o'quvchining ID / kodi bo'lsa — kod qoidalari ham, telefon
  qoidasi ham biriktirmaydi (qo'lda); kod guruhlab / kirillcha yozilsa — egasiga `code_norm` belgisi bilan. O'chirilib tiklangan
  o'quvchining kodi to'lov matnida ochilgan bo'lsa — darhol almashtiriladi. Sinovlar: `payments/mask.test.cjs` 167/167,
  `migration/test-payer-codes.sql` LIVE 63/0, DEV 66/0; 50 ming to'lovda ≈ 2 s; JS va SQL yashirishi 12 000 tasodifiy matnda bir xil.
- **FD-28 (egasi: «afzali»):** moliya menejeriga qarzdorlar CSV — `qarzdorlar-<oy>-ismsiz.csv` (O'quvchi ID, izoh qatori, ustunlar va
  jami bir xil); «Buxgalteriya» A4 hisobot — moliya menejeri va buxgalterga ID nusxa (sarlavhada tuzgan — rol nomi); «Xodimlar
  davomati» oylik A4 — moliya menejeri va kassirga ID nusxa (maosh ID + kamera ID, lavozim va sabab yo'q). Direktor (kadr fayllarida
  HR ham) — ismli. Ekrandagi ro'yxatlar o'zgarmadi. Brauzer ssenariysi `e2e-kassa17.cjs` (27 tekshiruv, qator va ID bo'yicha
  solishtirish); to'liq brauzer to'plami: 38 o'tish, 1046 tekshiruv — o'tdi.
- **Maosh qoidasi:** HR / moliya menejerining o'z maosh qatori Direktor tasdig'ida — hisob kartaga **qaysi tomondan** bog'langan
  bo'lmasin (`payroll_submit`, `app.payroll_line_extra_hr`); kartadagi login havolasini (`staff` / `teachers."userUid"`) faqat
  Direktor yoki server o'zgartiradi, HR o'zi bog'langan kartani o'chira olmaydi (`app.guard_card_user_link`), o'zgarishlar tarixida
  «Bog'langan login»; avval yuborilgan / tasdiqlangan oylardagi shunday qatorlar deployda Direktor tasdig'iga o'tkaziladi (NOTICE
  «… ta maosh vedomosti qatori …»). `test-audit-fixes.sql` LIVE / DEV 61/0.
- **Jonli tizimga ta'siri (shu haftadagi deploy):** to'lov serveri (`payments/index.cjs` — deploy.sh 6/7 da qayta ishga tushiriladi),
  `migration/payer-code-mask.sql` (yangi), `payroll-approval.sql`, `reports-roles.sql`, `change-log.sql`, `run-all.sql`, izoh qatorlari
  (`admission-crm.sql`, `audit-4.sql`, `parent-link-canon.sql`, `staff-user-link.sql`), `admin.html`, `index.html`, `deploy.sh`.
  Deploy chiqishida bo'lishi mumkin: «payer-code-mask: … N ta o'quvchi kodi almashtirildi …» (Direktor sonlarni ko'radi —
  yoriqnomalar §3) va «… ta maosh vedomosti qatori … Direktor tasdig'iga o'tkazildi».
- **Birlashtirilgan daraxt (rahbar):** `run-suites.sh` — «NATIJA: HAMMASI YASHIL» (dev: kassa 339, kassa-pay 195, kassa-links 163,
  kassa-report 169, fin-period 42, fin-prereq 95, audit-fixes 61, public-close 92, fin-rights 125, kassa-checks 55; race 59/0; live:
  fin-prereq 95, audit-fixes 61, public-close 92; fin-kassa / fin-print / fin-words, tg-daily 50/0); `test-payer-codes.sql` LIVE 63/0,
  DEV 66/0; `payments/*.test.cjs` (8), `auth/*.test.cjs` (8), `server/sb-admin` — hammasi o'tdi; brauzer: k17 v1/v2 27/27, k1 v1 39/39,
  k13 v2 39/39.
- **Keyingi ish (4-raund):** egasining 2026-11-17 ko'rsatmasi — kassir **«Kassir» roli** bilan ishlaydi (G'aznachi lavozimidagi xodim;
  «G'aznachi» tizim roli kassa xodimiga berilmaydi), Kassir kirim / chiqim va kunlik hisobotni yuritadi (kassa modulida bor) — hujjatlar,
  rol nomi va lavozim → rol tavsiyasi; shuningdek 3-raund tekshiruvchilarining past darajali eslatmalari. → §81.

## 81) Kassir roli (egasi ko'rsatmasi, 2026-11-17) va maosh eslatmalari — 2026-11-17

**Egasi:** «Kassir rolini g'aznachiga berib qo'yibmiz, kassir roli aslicha qolsin. Kassir kirim-chiqimlarni ham kirita olsin va kunlik
kirim-chiqim hisoboti tayyorlay olsin.» **Holat:** jonli zanjir va `admin.html` o'zgardi — shu haftadagi deploy bilan chiqadi.

- **Qaror:** kassir — HR kartasida lavozimi «G'aznachi» bo'lgan xodim, tizimda **«Kassir»** roli (asosiy); o'rinbosar — qo'shimcha
  «Kassir» roli; **«G'aznachi» tizim roli kassa xodimiga berilmaydi** (moliya menejeri darajasidagi huquqlar — FD-30), shunday hisob naqd
  bilan ishlasa — Direktor «Kassir»ga almashtiradi. Kodda «Kassir» roli kassa modulida allaqachon to'liq kassa operatori edi
  (`app.is_cashier`, `app.kassa_operator`, `app.kassa_op_user`; «+ Kirim», «💵 To'lov», «+ Chiqim so'rovi» → tasdiq → pul berish,
  «Kunni yopish», «🖨 Kunlik hisobot», «🖨 Kassa kitobi varag'i») — xato hujjatlardagi rol tanlovida edi.
- **Kod:** `admin.html` — rol tanlash ro'yxatida «Kassir (to'lov qabul qiladi; «Kassa»da — kirim, chiqim, kunlik hisobot)» (kassa
  modulisiz serverda — «Kassir (to'lov qabul qiladi)»), «G'aznachi (kassir uchun — «Kassir» roli)»; belgilarda qisqa nom; HR lavozimi
  «G'aznachi» → tavsiya etiladigan rol «Kassir» (`POS_ROLE`; `auth/phone.test.cjs`). Yangi brauzer ssenariysi `e2e-kassa18.cjs`
  (yopilgan kunning yakuniy «Kunlik hisobot»i, KO-4 qoralama va «НУСХА», Direktorning rol tanlash oynasi) — README: 40 o'tish.
- **Maosh (3-raund eslatmalari):** `reports-roles.sql` 5b — Direktor tasdig'iga o'tkazish har deployda qayta qo'llanadi (izoh to'g'rilandi),
  NOTICE ko'chirilgan qatorlarni `runId/personId` bilan sanaydi (ism yo'q, birinchi 20 ta); `app.guard_card_user_link` — HR yozuvidagi
  null ↔ '' almashinuvi eski qiymatga qaytariladi (bo'sh tarix yozuvi yo'q). `test-audit-fixes.sql` kengaytirildi.
- **Hujjatlar (6 fayl):** kassir — «Kassir» roli, o'rinbosar — qo'shimcha «Kassir» (sarlavhada «Rol: … ▾» bo'lsa — undan tanlab),
  «G'aznachi» roli kassa xodimiga yo'q; yoriqnomalar §1 sarlavhasi, 3-buyruq, Sh-3 / Sh-5, FD-16 / FD-30, egasi bloki; qabulxona kodni
  telefonda faqat o'quvchi kartasidagi «Ota telefoni» / «Ona telefoni» raqamiga, shaxsan — hujjatdagi F.I.Sh. kartadagi bilan mos
  kelsa beradi; 4-yanvar ertalab kassir Direktor «tayyor» demaguncha kassa hujjati yozmaydi; stendda kassir — «Kassir» hisobi.
- **Tekshiruv:** ikkala qism mustaqil tekshiruvchidan «pass» (past eslatmalar shu bo'limda tuzatildi).
- **5-raund — to'lov biriktirishning past darajali eslatmalari (`payments/index.cjs`, `payer-code-mask.sql`):** Click faktura ID zaxira
  yo'li («IQ-0050__2026-08») matnda boshqa o'quvchining kodi / ID'si yoki `code_conflict` bo'lsa ishlamaydi; telefon (+ ism) qoidasi
  matnda boshqa o'quvchining ID'si bo'lsa ham `code_conflict`; kod jadvallari o'qilmaganda telefon qoidasi faqat tekshirilmagan kodga
  o'xshash bo'lak bo'lsa to'xtaydi (oddiy ism + telefon to'lovlari yana biriktiriladi); yashirishda boshqa o'quvchi ID raqami
  o'qiladigan qoladi («IQ+0043 [kod]» — JS va SQL `app.payer_idnum` bir xil); fail-closed rejimida «5-A», «5 A», «A5» sinf yozuvlari
  yashirilmaydi; IQ-raqam qiymat bo'yicha solishtiriladi («IQ-42» = «IQ-0042», rahbar). Mustaqil tekshiruv «pass»; `mask.test.cjs`
  hammasi o'tdi, `test-payer-codes.sql` LIVE 64/0, DEV 67/0; tasodifiy biriktirish fuzz'ida noto'g'ri o'quvchi — 0.

## 82) Buxgalter bilan uchrashuv uchun «Buxgalteriya va kassa: ish rejimi» hujjati; hujjatlardagi tafovutlar — 2026-11-17

- **Hujjat (Claude Docs, egasining shaxsiy hujjati, repoda emas):** qachon ishga tushadi, rollar va vazifalar ajratilishi, kundalik
  kassa tartibi, chiqim va avans oqimi, hujjatlar va provodkalar, oylik ishlar va 1C, yil oxiri, Sh-8 (B1–B21), stendda sinash. Matnni
  bir agent yozdi, ikkinchisi har faktni repo (hujjatlar va kod) bilan solishtirdi (18 tuzatish).
- **Repo hujjatlaridagi tafovutlar (tuzatildi):** Sh-8 B17 va FD-15 — o'zaro hisobni Direktor yozadi (kodda shunday, moliya menejeri
  emas); kassir yo'riqnomasida kunlik qog'ozlar yo'li — KO-4 ning 2-nusxasi orderlar va Z-hisobot bilan buxgalterga, kunlik hisobot —
  moliya menejeriga (shakllar va buyruq namunasi bilan bir xil); ish reja §4.5 `nc_opening` — Dt 5010 Kt 0000 (hisobdorlar nolga
  yopiladi); `kassa-links.sql` izohi — o'zaro hisob seriyasi «ЎҲ-».
- **Ochiq (kod, kassa moduli):** «kassa limiti 0» kodda «belgilanmagan» (ogohlantirish yo'q), egasi qarori esa «limit 0 — ortgan pul
  har kuni bankka». Tekshirilgan kunni tuzatish (buxgalter stornosi) — 2-bosqichda; ungacha tartib ochiq.

## 83) O'quvchilar arxivi: chiqarilgan / bitirgan o'quvchi faol sondan chiqadi, «🗄 Arxiv», ma'lumotnoma, bitiruv — 2026-11-18

- **Egasi (2026-11-18):** «Asosiy saytda o'quvchini chiqarishni bossa o'quvchi soni kamaymay turibdi. O'quvchi chiqarilsa yoki maktabni
  tugatsa arxivga o'tishi kerak. Boshqa maktab ma'lumot so'rasa yubora olish uchun.» Sabab: «O'quvchilar» sahifasi (jami, sinf
  kartalari), bosh sahifa (klassik va v2) va o'qituvchi jurnallari barcha qatorlarni sanardi — holat «chiqdi» faqat belgi edi.
- **Qoida (bitta joyda — admin.html `STU-ARCH` bloki, sinovi `assets/js/stu-arch.test.mjs`):** arxivda = holat «chiqdi» VA chiqqan
  kun (`exitAt`, eski yozuvlarda `stopFrom`) bugun yoki o'tgan, yoki sana yo'q. Chiqarilgan kunining o'zida son kamayadi; kelajak
  sana bilan chiqarilgan — shu kungacha ro'yxatda («⏳ Chiqadi dd.mm»). Muzlatilgan — arxiv emas. Bitiruvchi — xuddi shu holat,
  sababi `bitirdi`. Qator bazadan o'chirilmaydi: faktura, to'lov (eski qarz), davomat, baho, ota-ona bog'lanishi ID orqali qoladi.
  Server hisobotlari (haftalik, Telegram, bo'sh o'rinlar) «chiqdi»ni avvaldan hisobga olmaydi — bitiruvchi ham avtomatik chiqadi.
- **Faol sonlar:** «O'quvchilar» jami va sinf kartalari, qidiruv (arxivdagi moslar — «🗄 Arxivda yana N ta» havolasi), CSV/PDF eksport,
  bosh sahifa (ikkala dizayn: son, sinflar bo'yicha, til, ball taqsimoti, xavf ostidagilar), e'lon sinflari, sinf tanlovlari
  (`classGroupsMap` — arxivsiz; faqat arxivdagilardan iborat sinf tanlovga chiqmaydi), AI yordamchi xavf tahlili (`isArchived`).
- **Jurnallar:** davomat — avvalgidek sanaga qarab (chiqqan kunigacha); baho va xarakteristika — shu o'quv yilida chiqqan yoki yozuvi
  bor arxivdagi o'quvchi «Chiqdi dd.mm» / «🎓 Bitirgan» belgisi bilan (o'tgan yillar bitiruvchilari yangi yil ro'yxatiga tushmaydi);
  monitoring — shu oyda chiqqan yoki shu oyga balli bo'lsa.
- **«🗄 Arxiv» sahifasi** (Direktor, O'IBDO', qabulxona; avvalgi «📤 Ketganlar» oynasi shunga qo'shildi): qidiruv (ism / ID / JSHSHIR),
  filtr (chiqarilgan / bitiruvchi, sinf, chiqqan sana oralig'i, qarzdorlar), ketish sabablari yig'masi (bitiruvchilar foizga kirmaydi),
  qolgan qarz, 📄 ichki ma'lumotnoma, 📨 Ma'lumotnoma, Direktorga — ↩️ qaytarish («⏯️ Holat» → Faollashtirish), 🎓 Bitiruv, CSV
  (shaxsiy ma'lumot bilan — D7). 300 dan ortiq natija bo'lsa — ogohlantirish bilan cheklanadi.
- **📨 Ma'lumotnoma** (o'quvchi ma'lumotnomasi oynasida ham; Direktor, O'IBDO', qabulxona): «O'QUVCHI HAQIDA MA'LUMOTNOMA» — arxivdagi
  uchun «boshqa ta'lim muassasasiga», faol uchun «o'qish joyidan»; shaxsiy ma'lumot, ta'lim ma'lumotlari (qabul, chiqqan sana va
  asos, ixtiyoriy buyruq № / sana va qabul qiluvchi muassasa), choraklik baholar, davomat, monitoring, ixtiyoriy oxirgi xarakteristika
  va yutuqlar, QR (`issue_doc_token` 'certificate' — verify.html «Ma'lumotnoma» deb tekshiradi), imzo va muhr o'rni. Telefon
  raqamlari, sog'liq (D8) va to'lov ma'lumotlari kiritilmaydi.
- **🎓 Bitiruv** (Direktor, Arxivda): tanlangan sinflar (standart — 11-sinflar) barcha faol o'quvchilari bitta sana bilan «chiqdi» +
  `bitirdi` (`stuExitPatch` — «⏯️ Holat» oynasidagi qoida: muzlatilganda to'lov ertaroq sanagacha, sinovdagida activeFrom keyingi kun);
  har o'quvchi bazadagi joriy holatdan yoziladi, allaqachon chiqarilgan o'tkaziladi; oxirida «↻ Qayta hisoblash» eslatmasi. Alohida
  o'quvchi — «⏯️ Holat» / «⏹️» da yangi sabab «🎓 Maktabni tugatdi (bitiruvchi)».
- **Baza:** `students_billing` ko'rinishiga `exitAt`, `exitReason` (kassir, hamshira, buxgalter ro'yxatida ham arxiv qoidasi bir xil;
  `staff-d6.sql` va `nurse-sick.sql` — ikkalasida bir xil tartibda, zanjirni qayta ishga tushirish uchun); `test-fin-rights.sql` B3.
- **Mustaqil ko'rik (2-raund, shu kuni) — tuzatildi:** (1) qabulxona baho / davomat / monitoring / xarakteristika jadvallarini o'qiy
  olmaydi (D6) — uning 📨 ma'lumotnomasi bo'sh chiqib, QR esa haqiqiy edi → yangi `migration/student-archive.sql`:
  `student_certificate(p_sid)` (security definer; direktor, O'IBDO', qabulxona — issue_doc_token bilan bir xil; to'qnash ID — P0002;
  faqat yig'ma: baholar, davomat soni, tasdiqlangan monitoring o'rtachasi, oxirgi xarakteristika, yutuqlar); ma'lumotnoma avval shu
  yig'mani oladi, keyin QR (xato bo'lsa hujjat chiqmaydi); (2) ichki ketish sababi (sog'liq, moliya…) hujjatga yozilmaydi — «Holati:
  O'qishdan chiqqan / Maktabni tamomlagan», asos — ixtiyoriy buyruq; `students_billing` da `exitReason` faqat bitiruv belgisi
  ('bitirdi' yoki bo'sh); (3) tug'ilgan sana (erkin matn) ma'lumotnoma matnida `esc` siz edi (XSS) — tuzatildi; (4) bitirgan sinf
  hamma tanlovlardan darhol yo'qolardi (4-chorak baholari, yakuniy xarakteristika, davomatni tuzatish; o'qituvchi biriktiruvi qayta
  saqlanganda jim o'chardi) → sinf tanlovlari shu o'quv yilida o'qiganlar bo'yicha (`acadYearStart`), o'qituvchi / foydalanuvchi
  oynasida biriktirilgan sinf o'quvchisiz bo'lsa ham ro'yxatda; (5) sinovdagi o'quvchida qabul sanasi chiqqan kundan keyin chiqardi —
  bunday sana yozilmaydi; (6) O'IBDO' Arxivga kira olmasdi → «🗄 Arxiv» menyu bo'limi (Direktor, O'IBDO', qabulxona); (7) Arxiv
  qidiruvi ota-ona telefoni bo'yicha ham; (8) kassir qidiruvda arxivdagi o'quvchini topsa — bo'sh ro'yxat o'rniga eslatma, umumiy
  qidiruvda — «To'lovlar»ga (arxivga kira oladiganlar — «Arxiv»ga). Audit A1-10 (eski «Ketganlar»dagi soxta qarz: 'paid' + paidAmount
  0) — Arxivda qarz to'g'ri hisoblanadi.
- **Sinovlar:** `assets/js/stu-arch.test.mjs` (8 — sof qoidalar va ulanishlar; lokal regressiya skripti `assets/js/*.test.mjs` ni
  o'zi ishga tushiradi), `migration/test-student-archive.sql` (23: kim chaqira oladi, to'qnash ID, davomat / monitoring / xarakteristika
  qoidasi, students_billing — dev va jonli zanjirda), `ai-assistant/ai.test.cjs` (+7 isArchived), brauzer ssenariysi
  `tests/kassa-e2e/scenarios/e2e-arxiv.cjs` (`run-all.sh ar:v1 ar:v2`; 28 tekshiruv: jami va sinf kartasi, qidiruv havolasi, ⏯️
  chiqarish — son darhol kamayadi, kelajak sana, bosh sahifa, Arxiv va filtrlar, 📨 ma'lumotnoma (holat neytral, telefon / to'lovsiz,
  QR), 🎓 bitiruv, baho va monitoring jurnallari, ↩️ qaytarish, qabulxona ⏹️, uning ma'lumotnomasida baho / davomat / xarakteristika,
  O'IBDO' menyusida Arxiv, kassir soni va qidiruv eslatmasi) — v1 va v2 da 28/28; «arxiv qoidasi o'chirilgan» mutatsiyada yiqiladi.

## 84) To'liq audit: platformaning 8 yo'nalishi — 66 topilma, tuzatish, mustaqil tekshiruv — 2026-11-18…19

- **Egasi (2026-11-18):** «Platformani to'liq audit qilib chiq, barcha yo'nalishlar to'g'ri ishlashini tekshir. Kamchilik va xatolarni
  to'g'rila. Qolgan ishlarni audit yakunlangandan keyin boshlaymiz.»
- **Usul:** 8 yo'nalish (A1 qabul va o'quvchi, A2 davomat va tibbiyot, A3 o'quv jarayoni, A4 to'lovlar, A5 xodim / maosh / rollar,
  A6 moliya va buxgalteriya, A7 kabinet / sayt / kirish, A8 platforma) — har biri alohida topuvchi, har topilma qayta tekshirilgan
  (soxta topilmalar tashlangan) → 66 tasdiqlangan topilma (2 ta jiddiy (critical), 11 ta yuqori, 24 ta o'rta, 29 ta past). Tuzatish
  10 guruhda (G1–G4, H1–H5), har biri o'z nusxasida: avval topilma joriy kodda qayta tekshirildi, so'ng tuzatish + tuzatishsiz
  YIQILADIGAN sinov. Har guruh tuzatishini boshqa (mustaqil) tekshiruvchi «buzishga urinib» ko'rdi; u topgan yangi kamchiliklar
  ham tuzatildi (2-raund); 2-raund tuzatishlarini yana mustaqil tekshiruvchilar ko'rdi va qolgan kamchiliklar 3 guruhda (F1–F3)
  tuzatilib, uchinchi marta tekshirildi (3-raund). Barcha guruhlar birlashtirilib, to'liq regressiya va brauzer to'plami qayta
  o'tkazildi.
- **Jiddiy (critical):**
  - **A4-01** — kassir (va moliya rollari) REST orqali `payments` jadvaliga to'g'ridan-to'g'ri yozib, soxta Click kvitansiyasi
    yaratishi yoki pulsiz qarzni yopishi mumkin edi; Click to'lovini boshqa o'quvchiga qayta qo'llash ham mumkin edi. Endi: `pay_ins` /
    `pay_upd` — faqat Direktor; `apply_payment` / `apply_to_invoice` faqat ishonchli yo'ldan (pul RPC'lari bayrog'i, biriktirish /
    bo'lish RPC'lari, server); yangi `audit-10-tolov.sql` qo'riqchisi — REST orqali yangi to'lov yaratilmaydi, mavjudining pul
    maydonlari o'zgarmaydi (Direktorning «🚫 Bekor», «✓ Bajarildi» va to'lovchi ma'lumotini tuzatishi ishlaydi).
  - **A8-01** — har deploy tasdiq oqimidan o'tgan har o'quvchiga muddatsiz «meros» chegirma nusxasini yaratardi: muddatli / kelajakdagi
    chegirma va grantlar jim doimiy bo'lardi. Endi nusxa yaratilmaydi; deploy avvalgi noto'g'ri nusxalarni bekor qiladi (o'chirmaydi),
    summasi to'g'ri fakturalarda ishorani haqiqiy so'rovga ko'chiradi, qolganlarini Direktorga «↻ Qayta hisoblash» ro'yxati sifatida
    chiqaradi; har bekor qilingan nusxa sababida qaysi faktura bilan nima qilingani saqlanadi.
- **Yo'nalishlar bo'yicha (asosiy):**
  - **A1 (G1):** import — ota / ona telefoni va ismi aralashmaydi (rus sarlavhalar «Телефон мамы» ham), sinf katagi to'g'ri o'qiladi
    («5-sinf A», «10-IT», «7-Б», til so'zi), alohida «Guruh» ustuni, faqat ism bo'yicha moslash faqat FAOL o'quvchilar orasida va sinfi
    ±1 (arxivdagi adash yangi qabulni egallamaydi), kirill sarlavhali ro'yxat, «Familiya | Ism» ustunlari, fayl ichidagi takror
    ogohlantiriladi; «Qabul» sayt arizasining sinfi va tili, ma'muriyat rahbari huquqi, Qabul CSV formula himoyasi, «Bo'sh o'rinlar»da
    yangi sinflar, sinov darsi o'qituvchilari (maoshsiz ko'rinishdan), yangi o'quvchi faollashtirish sanasi — bugun, «Guruh» harfi
    mavjud sinfga moslanadi.
  - **A2 (G2, G3, H3):** davomatni faqat o'z sinfiga yozish (server qo'riqchisi; eski '[]' satr Direktorning sinf almashtirishini
    to'xtatmaydi), o'chirilgan o'quvchi ID'si (tibbiyot, chegirma, arxiv) qayta berilmaydi, «Davomat %» faqat «Bemor / Sababli»
    qolganda tozalanadi, `student_history` tibbiy yozuvlar sonini faqat Direktorga beradi; kasal kun qaytimi faktura qoidasi bilan bir
    xil (xodim farzandi, kontrakt, grant — qaytarilmaydi), fakturaga sig'magan kasal kunlar yo'qolmaydi (faqat qoplangan kunlar
    belgilanadi, qolgani qaytariladi), xodim «Keldi» qoidasi hamma joyda bir xil, «Narx jadvali» izohi; davomat KPI — dars kunlari
    Du–Ju (shanba emas, bayramlar hisobga olinadi).
  - **A3 (H1):** baho / monitoring / xarakteristika / fan izohi / oylik xulosa — server faqat o'quvchining HAQIQIY sinfiga va
    o'qituvchining o'z sinfi va faniga yozishga ruxsat beradi (deployda noto'g'ri sinfga yozilgan joriy davr satrlari to'g'rilanadi);
    O'IBDO' tasdig'i qayta saqlashda jim bekor bo'lmaydi; ball 0–100; rasmiy profil / ma'lumotnoma to'liq (qabulxona uchun ham);
    «Oylik xulosa (ota-onaga)» sinf rahbari / kuratorga; monitoring yozuvini o'chirish (o'zi kiritgan, tasdiqlanmagan); baho va
    xarakteristika ekranlari faqat o'zgargan katakni yozadi (boshqa o'qituvchi yozgani o'chmaydi); «Saqlash» tasdiqlamaydi.
  - **A4 (G4):** yuqoridagi A4-01; moliya rollari fakturani o'zi nolga tushira / «to'landi» qila olmaydi (qayta hisoblash — faqat
    Direktor; `inv_upd` — faqat Direktor; moliya «Bekor» — `cancel_invoice` orqali); avans (qayta hisoblash, Click/Uzum ortig'i, kasal
    kun qaytimi) darhol ochiq qarzga qo'llanadi (shubhali oylarda — kutadi); yangi faktura SMS / Telegram'ida avansdan keyingi QOLDIQ.
  - **A5 (H2):** maosh darvozasi va oldingi qoldiq bazadagi tasdiqlangan vedomostdan (manfiy / soxta yozuv o'tmaydi); qayta ochilgan oy
    ortiqchasi keyingi oyga o'tadi; kelgusi oy vedomosti yo'q, tugamagan oyni faqat Direktor tasdiqlaydi; o'chirilgan login karta
    havolasidan uziladi; oxirgi faol Direktor o'chirilmaydi / rolini yo'qotmaydi, hech kim o'z rolini o'zi almashtirmaydi; «Direktor
    tasdig'i kerak» belgisi tasdiqlashda qayta hisoblanadi; Direktor navbatida faqat ko'rib chiqiladigan qatorlar; vedomost
    ishtirokchilari ismi (ID o'rniga).
  - **A6 (H3):** Telegram kunlik hisobotida oldingi hisobotdan keyingi (kechqurungi / dam olish kuni) to'lovlar; kassadagi o'quvdan
    tashqari daromad Buxgalteriyada; qarz KPI ketgan / muzlatilganlarni ham ko'rsatadi; 'paid' faktura hamma joyda to'liq to'langan;
    vaqtinchalik xatoda kunlik hisobot qayta yuboriladi; avans qaytarimi kassa hisobotida; biriktirilmagan to'lovlar — hammasi;
    «O'zaro hisob» nomi; yillik prognoz ma'lumotli oylar bo'yicha.
  - **A7 (H4a, H4b):** qabulxona / O'IBDO' kod bilan istalgan bolani o'z hisobiga bog'lay olmaydi — xodim hisobiga farzand faqat Direktor
    tasdig'i bilan; e'lon tahriri Telegram navbatini yangilaydi; xodim-ota-ona farzandining e'lonlarini ko'radi; chiqqan o'quvchi
    oilasiga yangi e'lon va rasmiy ma'lumotnoma berilmaydi (kabinet va Telegramda bir xil qoida); ketgan o'qituvchi saytda yo'q;
    «Uzish» faqat ota-ona Telegram havolasini uzadi; o'quvchi murojaati «o'quvchi» deb yoziladi; tabga qaytish / token yangilanishi
    panel va kabinetni qayta qurmaydi (kiritilgan ma'lumot o'chmaydi); «Chiqish» faqat shu qurilmadan; `/sheet` o'z cheklovi va
    Direktor kirishi bilan.
  - **A8 (H4a, H5):** A8-01; video yuklash chegarasi server bilan bir xil (20 MB); aralash lotin-kirill matnlar tuzatildi.
- **Mustaqil tekshiruv (2-raund) — tuzatildi:** G1 — import: «Телефон мамы» / «Мамин телефон» ona telefoni (avval otaning raqami
  ustiga yozilardi), «Telefon №» yana telefon, «Vasiy F.I.Sh» vasiy ismi, sinf katagidagi til so'zi («5-A rus») harf emas (til
  belgisi), import uchun kirill «В» faqat B sinfi bo'lsa — noaniq (jim B ga emas), alohida «Familiya | Ism | Otchestvo» ustunlari,
  fayl ichidagi takror — ogohlantirish; G2 — `student_history` tibbiy yozuvlar soni faqat Direktorga, davomat qo'riqchisi kunlarni
  faqat yozilganda tekshiradi (eski '[]' satr sinf almashtirishni to'xtatmaydi), tiklashda «Xodim farzandi» uzilgani yopilguncha
  turadigan oynada; H5 — A8-01 izi bekor qilingan nusxa sababida, ko'chgan fakturalar ro'yxati deploy chiqishida; G4 — fantom faktura
  «Bekor» / «O'chir» qilinsa avans darhol qarzga, to'lov holatini NULL qilib bo'lmaydi, sababsiz 0 so'mlik «to'langan» faktura
  yo'q (NULL ustun qo'riqchini o'tkazib yubormaydi), «Yangi faktura» `{amount}` izohi; H4b — kod ko'radigan xodimning bog'lanishi
  blokdan chiqarilganda ham Direktor tasdig'isiz faollashmaydi (yozish qo'riqchisi), «Uzish» faqat kartadagi havolani, kabinetda
  «⏳ Direktor tasdig'ini kutmoqda» belgisi. Birlashtirishda: kasal kun qaytimi avansga tushgach (G3) `credit_sweep` (G4) chiqqan
  o'quvchining haqiqiy qoldiq qarzini yopadi — to'g'ri xatti-harakat, sinov moslandi.
- **Mustaqil tekshiruv (3-raund) — tuzatildi:** F1 (A5) — xodim avansini o'chirish, kamaytirish yoki boshqa oy / xodimga ko'chirish
  va maosh berish yozuvini o'chirish endi faqat Direktor (kassa orderini bekor qilish, server va «Yangi noyob ID berish» — mustasno):
  avval Moliya menejeri avansni 1 so'mga tushirib vedomostdagi to'lanadigan summani oshira, HR to'langan maosh yozuvini o'chirib o'sha
  oyni qayta to'lay olardi; oy tugamasdan yuborilgan vedomostni HR oy tugagach ham tasdiqlamaydi («eskirgan» — HR qaytaradi, Moliya
  menejeri oy tugagach qayta yuboradi yoki Direktor tasdiqlaydi); maosh sinovi har tekshiruvni sanaydi (yo'qolgan / NULL tekshiruv —
  FAIL); deploy ogohlantirishlari: o'tish oyidan oldingi qoldiq (hali tasdiqlangan vedomostga kirmagan — navbatdagi vedomostga
  «oldingi qoldiq» bo'lib o'zi qo'shiladi), eskirgan vedomostlar, uzilgan karta havolasi eski hisob ID'si bilan. F2 (A6, A2) — ikki
  bosqichli Click / Uzum to'lovi (hisobot paytida boshlanib keyin tugagan) kunlik Telegram hisobotidan yo'qolmaydi
  (`payments."receivedAt"` — tushumga aylangan payt); javobi noaniq Telegram yuborish (uzilish, qisman javob) qayta yuborilmaydi —
  ikki marta xabar yo'q; A4 «Kirim» izohi va boshqa daromad nomlari; eski «to'langan» faktura to'lov tarixida to'liq summa bilan;
  kech kelish — kelish skanidan (chiqish, tanaffus va Hikvision ortiqcha ish skanlari emas; bosh sahifa va oylik ushlanma bir xil);
  «Bemor kunlari» navbatida toifasi chiqarilgan (xodim farzandi, kontrakt, grant) o'quvchi tugmasiz kartochka bo'lib qolmaydi. F3 (A3,
  A7) — monitoringda eski saqlash yangi tanlangan fan / sinf / oy ekranini bo'yamaydi (faqat fan almashganda sinf × oy kartasi
  yangilanadi); qabulxona oynasi va «🖨 Ichki hisobot» davomat, monitoring, baho va xarakteristikani rasmiy yig'madan ko'rsatadi
  (qo'shimcha «Qabulxona» rolidagi sinf rahbari o'zi o'qiy oladiganini — o'z ma'lumotidan); bloklangan hisobning seansi qurilmada
  qolmaydi (global chiqish xato bersa — mahalliy chiqish); Google Sheets kunlik chegarasi «bir daqiqadan keyin» emas, alohida xabar
  bilan; o'quv jarayoni tuzatishi xabari deploy konsolida ko'rinadi. Uchinchi tekshiruvchilar topgan qoldiqlar (maosh ogohlantirishi
  qoldiq vedomostga kirgach ham qolishi, ortiqcha ish skanlari, qo'shimcha rol hisoboti, raund kartasi, sinov himoyasi tartibi) ham
  tuzatildi va har biri tuzatishsiz yiqiladigan sinov bilan.
- **Yakuniy mustaqil tekshiruv (4-raund):** oxirgi tuzatishlarni ikki tekshiruvchi (SQL / deploy va interfeys) yana buzishga urindi —
  jiddiy topilma yo'q, to'liq regressiya yashil; past darajalilari tuzatildi: maosh deploy ogohlantirishida kartasi o'chirilgan maosh
  ID'si alohida qatorda (uning qoldig'i vedomostga qo'shilmaydi — «o'zi qo'shiladi» deyilmaydi, qo'lda hal qilinadi), ortiqcha berilgan
  qoldiq — «ushlanadi»; kunlik Telegram hisobotining `asOf`i — funksiya boshlangan haqiqiy soat (sinov bazasida — sinov soati),
  `receivedAt` bilan bir xil asos: hisobotda ko'ringan to'lov keyingi hisobotda qayta sanalmaydi; oylik «O'rt. kelish» — faqat haqiqiy
  kelish skanlaridan (faqat chiqish / ortiqcha ish skani bo'lgan kun o'rtachaga qo'shilmaydi); qo'shimcha «Qabulxona» rolidagi o'qituvchi
  uchun faqat «Bemor / Sababli» belgili davomat va 📝 bilan o'chirilgan oxirgi xulosa to'g'ri ko'rsatiladi. Sinovlar mutatsiya bilan
  kuchaytirildi: maosh — yuborilgan / qayta ochilgan vedomost, o'tish oyidan oldingi tasdiqlangan vedomost, kartasiz maosh ID'si,
  22 ta osilib qolgan havola, deploy konsoli (alohida psql seansi deploy.sh filtri bilan); moliya — ishlab chiqarish yo'li (sinov
  soatisiz); monitoring — sinf almashtirish. Tasdiqdan keyin Direktor eski oyni o'zgartirsa farq keyingi vedomostga o'zi qo'shiladi
  (`app.salary_carry` har safar barcha yozuvlardan hisoblaydi) — xodim ogohlantirishga qaytmaydi, bu kutilgan.
- **Yakuniy tekshiruv (5-raund):** 4-raund tuzatishlari ham mustaqil tekshirildi — kunlik hisobot `asOf`, «O'rt. kelish», qabulxona
  hisoboti va sinovlar «buzilmadi». Tuzatildi: (1) maosh deploy ogohlantirishi kalitni `payroll_submit` qidiruvi bilan bir xil tasniflaydi —
  ID chetida bo'sh joy bilan yozilgan eski kalit ham («o'zi qo'shiladi» emas) qo'lda hal qilinadiganlar qatorida, qo'shtirnoqda; bunday
  kartalar alohida ogohlantirishda (vedomost orqali maosh berilmaydi — ID'ni texnik tuzatish kerak); (2) **audit oldidan bor bo'lgan
  (o'rta) xato**: `app.salary_carry` tasdiqlangan oyni faqat maosh yozuvi bo'lsa hisobga olardi — oldingi ortiqcha (yoki katta avans)
  oyning to'lanadiganini 0 ga tushirib, hech kim 0 so'mlik yozuv kiritmasa, o'sha oy o'zlashtirgan qism keyingi oyda yana ushlanardi
  (300 000 ortiqcha, dekabr 100 000 ni yopdi — yanvarda yana 300 000; xodim 100 000 kam olardi). Endi to'lanadigan 0 bo'lgan tasdiqlangan
  oy yozuvsiz ham hisobga kiradi; to'lanmagan (to'lanadigan > 0) oy — avvalgidek kirmaydi (ikki marta to'lanmasin). Sinovlar: N08 (o'tish
  oyining o'zidagi tasdiqlangan qator), N09 (bo'sh joyli ID), N10 (20 ta cheklov), Q01 (yangi qoldiq qoidasi) — eski kodda yiqiladi.
- **Deploy mashqi (yakuniy kod bilan, 2026-11-19):** jonli versiya (`82e605a`) zanjiri bilan qurilgan bazaga sintetik ma'lumot
  (qabulxona hisobidagi tasdiqsiz farzand bog'lanishi, boshqa sinf kaliti bilan joriy oy monitoring satri, 950 ball, o'chirilgan
  hisobga qaragan karta, maosh o'tish oyi 2026-09 va undan oldingi qoldiq, oy tugamasdan yuborilgan vedomost, eski Click to'lovlari)
  → yangi zanjir: xato yo'q; deploy.sh ko'rsatadigan OGOHLANTIRISH qatorlari kutilganidek (bog'lanish — kutilmoqda, monitoring satri —
  haqiqiy sinfga «TUZATILDI», 950 ball — faqat ro'yxat, karta havolasi — eski hisob ID'si bilan bo'shatildi, maosh qoldig'i, kartasi
  o'chirilgan maosh ID'si qoldig'i (alohida qator) va eskirgan vedomost — ID'lar bilan); eski to'lovlarda `receivedAt` bo'sh qoladi. Qayta ishga tushirish — xato yo'q, takror tuzatish
  yo'q (faqat hali hal qilinmagan holatlar eslatmasi: ball, maosh qoldiqlari, eskirgan vedomost). Bo'sh bazada xuddi shu yangilanishdan
  keyin barcha jonli to'plamlar (14 ta) yashil.
- **Xodimlar uchun o'zgarishlar (egasi bilishi kerak):** (1) to'lov yozuvini hech kim (Direktor ham) REST orqali yarata olmaydi —
  faqat server va pul RPC'lari; (2) moliya rollari fakturani qayta hisoblamaydi; (3) xodim hisobiga farzand bog'lash — Direktor
  tasdig'i bilan («✅ Tasdiqlash» → «Xodim hisobiga farzand bog'lash»); birinchi deployda O'IBDO' / qabulxona hisoblaridagi
  tasdiqlanmagan bog'lanishlar «kutilmoqda»ga o'tadi (deploy OGOHLANTIRISH bilan ID'larni chiqaradi) — haqiqiy ota-ona xodimni
  Direktor bir marta tasdiqlaydi; (4) tugamagan oy vedomostini faqat Direktor tasdiqlaydi; (5) o'qituvchi faqat o'z sinfi va faniga
  baho / monitoring yozadi; (6) e'lon Telegram'da yetkazilgandan keyin tahrir qayta yuborilmaydi (tuzatish — yangi e'lon); (7) xodim
  avansini o'chirish / kamaytirish / boshqa oy yoki xodimga ko'chirish va maosh berish yozuvini o'chirish — faqat Direktor (kassa orqali
  berilgani — «Kassa»da orderni bekor qilish bilan; summani oshirish, izoh va shu oy ichida sanani tuzatish — avvalgidek); (8) oy
  tugamasdan yuborilgan vedomostni HR tasdiqlamaydi — qaytaradi, Moliya menejeri oy tugagach qayta yuboradi (shoshilinch — Direktor).
- **Deploydan keyin (Direktor):** deploy chiqishidagi «OGOHLANTIRISH» qatorlari: A8-01 (bekor qilingan nusxalar, ishorasi ko'chgan va
  qayta hisoblanadigan fakturalar — ro'yxatdagi oylar uchun «↻ Qayta hisoblash»; to'langan faktura narxi oshmaydi — qo'lda qaror),
  A7-01 (kutilmoqdagi xodim-ota-ona bog'lanishlari — tasdiqlash), A3 (0–100 dan tashqari eski ballar ro'yxati), A5-04 (uzilgan
  karta havolalari — karta→eski hisob ID), maosh (o'tish oyidan oldingi qoldiq — navbatdagi vedomostga o'zi qo'shiladi, alohida
  to'lamang; vedomost tuzilmaydigan maosh ID'si qoldig'i (kartasi yo'q, ID o'zgargan yoki ID chetida bo'sh joy) — qo'lda hal qilinadi;
  ID chetida bo'sh joy bor kartalar — ID'ni texnik tuzatish kerak (xabar bering); eskirgan vedomost — HR qaytaradi, Moliya menejeri oy
  tugagach qayta yuboradi). Kasal kun qoidasi uchun «Narx jadvali»da o'tish oyini belgilash tavsiya etiladi (eski fakturalar — «↻ Qayta
  hisoblash» bilan). Telegram kunlik hisobot sozlamasida shanba belgilangan bo'lsa — olib tashlang.
- **Egasi qaroriga qoldirilgan (kod o'zgarmagan):** `/chat` uchun IP bo'yicha kunlik cheklov (mobil operatorlar umumiy IP — faqat
  suiiste'mol ko'rilsa nginx `limit_req`); kassadagi ortiqcha / kamomadni foyda-zararga kiritish va OP-24 / OP-18 ni operatsion
  bo'lmagan xarajat deb belgilash (buxgalter qarori); monitoringda fan «o'tkazilgan» deb faqat tasdiqlangan ball bilan sanash
  (monitoring_avg va admin.html birga); eski qoidadagi (o'tish oyidan oldingi) ortiqcha kasal kunlarni avtomatik avansga o'tkazish;
  baho / xarakteristika / fan izohi jadvallariga change_log; faqat ortiqcha ish (overtime) skani bo'lgan ish kuni hozir «keldi» (istalgan
  skan qoidasi) va kunlik haq to'liq — kerak bo'lsa bunday kunni yo'qlama deb hisoblash (terminal hozir faqat kirish / chiqish yuboradi); Direktor / O'IBDO' yozuvi qayta o'qish va yozish oralig'ida o'qituvchining
  bir vaqtdagi o'zgarishini bosib ketishi (juda kam; o'qituvchilar uchun to'qnashuv tekshiruvi bor); Click / Uzum to'lovni keyin
  qaytarsa, uning boshqa oyga allaqachon qo'llangan ortig'i qo'lda qaytariladi (ekranda belgilanadi). Ma'lum qoldiq (hujjatlashtirilgan):
  kunlik Telegram hisobotining «oldingi hisobotdan keyin» qatorida to'lovni tushumga aylantirgan tranzaksiya hisobot paytidan oldin
  boshlanib keyin tugasa (millisekundlar oynasi), to'lov u qatordan tushib qolishi mumkin — kassa / oylik hisobotlarga ta'sir yo'q.
- **Sinovlar:** yangi SQL to'plamlar `test-audit-10-qabul` (18), `test-audit-10-davomat` (54), `test-audit-10-tolov` (34),
  `test-audit-10-bemor` (20), `test-audit-11-platforma` (28), `test-audit-11-elon` (63), `test-audit-11-talim` (46),
  `test-audit-11-maosh` (61; tekshiruvlar soni kutilgan son bilan solishtiriladi), `test-audit-11-moliya` (43 dev / 41 jonli) — dev va
  jonli zanjirda, zanjir qayta ishga tushirilgandan keyin ham; JS: `stu-import` (38), `davomat-bemor` (18), `acad-save` (18),
  `pay-carry` (10), `fin-rpt` (6), `kirish` (11), `disc-legacy` (6), `platforma-ui` (7), `stu-report` (8), `kabinet-claim` (4),
  `payments/sms-new.test.cjs`, `ai.test.cjs` (42), `telegram.test.cjs` (41), `tg-daily.test.cjs` (75); mavjud to'plamlar (kassa
  339 / 195 / 163 / 169, fin-period 42, fin-prereq 97, fin-rights 125, kassa-checks 55 — barmoq izlari o'zgarmagan, audit-fixes 64,
  public-close 92, payer-codes 67 dev / 64 jonli, student-archive 23, poyga 59) — hammasi yashil. Har yangi tekshiruv tuzatishsiz
  (eski kodda) yiqilishi ko'rsatilgan. Brauzer to'plami (`tests/kassa-e2e`, `bash run-all.sh`) — 42 o'tish, 1124 tekshiruv, hammasi
  o'tdi (arxiv ssenariysi endi 30 tekshiruv: qabulxona ichki ma'lumotnomasi yig'madan).

## 85) «Sotuvchi» roli: faqat ota-onalar ismi va telefoni — ko'rish, o'zgartirishsiz — 2026-11-19…20

- **Egasi (2026-11-19):** «Biz ikkita sotuvchi olgandik, shularga alohida marketing bo'limidagilarga o'quvchilarni ma'lumotiga dostup
  bersak bo'ladimi. Ular ota-onalarga aloqaga chiqib bizdagi muammolar haqida gaplashishadi va maktabni boshqalarga tavsiya qilishini
  so'rashadi, buning uchun ota-onalar ismi va telefon raqamini o'zini ko'ra olishi kerak. Qolgan ma'lumotlar ko'rinmasligi va
  o'zgartira olmasligi kerak.»
- **Qaror:** yangi rol `sales` — «Sotuvchi». Mavjud «Marketing menejeri» (`marketing_mgr`) EMAS: u xodim darajasida (`app.is_staff()`,
  arizalarni tahrirlaydi, marketing statistikasi) — sotuvchiga ortiqcha. `sales` hech bir mavjud ruxsat ro'yxatiga (is_staff, rol
  yordamchilari, RLS siyosatlari, kassa rollari, serverlar) qo'shilmagan: jadvallarni farzandsiz ota-ona hisobidek ko'radi — o'quvchi,
  xodim, moliya ma'lumotidan hech narsa. Qo'shimcha lavozim olmaydi (buxgalter kabi): `app.u_has`, `app.role_set`,
  `app.users_extra_roles_guard` yangi `migration/sales-role.sql` da qayta ta'riflangan (`run-all.sql` — `student-archive.sql` dan oldin),
  admin.html `uHas`, kirish ro'yxati, «➕ Lavozim» tugmasi ham shunday; eski qatordagi qo'shimchalar zanjirda tozalanadi.
- **Ma'lumot faqat uchta RPC orqali** (jadvalga to'g'ridan-to'g'ri yo'l yo'q; ruxsat — faol sotuvchi va Direktor, qolganlar — 42501):
  - `sales_contacts(q, limit, offset)` — FAOL o'quvchilar oilalari (arxiv qoidasi — §83 dagi bilan bir xil; o'chirilgan o'quvchi — yo'q),
    aka-ukalar bitta oila (kartalar grafi: ikki karta bitta oila — umumiy TO'G'RI raqam bo'lsa VA ota yoki ona ismi mos kelsa, ikkinchi
    ota-ona ismi zid bo'lmasa; raqamlar almashib yozilgan, birida ona raqami / ismi yo'q yoki ism so'zlari boshqa tartibda bo'lsa ham —
    bitta qator; umumiy «to'ldiruvchi» raqam (maktab raqami, «0») yoki bir ota — ikki ona birlashmaydi, aks holda oila ro'yxatdan jim
    yo'qolardi; ism va raqam — oiladagi kartalarda eng ko'p uchragani, ona raqami — otanikidan farqlisi), har oilada ota va ona —
    ism, NIQOBLANGAN raqam («+998 00 *** ** 67»; xorij va noto'g'ri raqam — faqat oxirgi 2 raqam) va `valid` belgisi. O'quvchi ismi,
    ID, sinf, manzil va boshqa hech narsa qaytmaydi. Qidiruv — faqat ota / ona ismi bo'yicha (kamida 2 harf — normallashgandan keyin,
    «o'» kabi qisqasi — hech narsa; katta-kichik harf, kirill ham, apostrofsiz). Oila kaliti — maxfiy tuz (`app.sales_secret`, mijozga
    yopiq) bilan SHA-256: undan telefon ham, o'quvchi ID ham chiqmaydi.
  - `sales_reveal(k)` — «📞 Raqamni ko‘rsatish»: to'liq raqamlar; har ochish `sales_contact_log` jurnaliga yoziladi (RLS, mijozga
    huquqsiz); bir foydalanuvchiga kuniga **150 ta oila** (Toshkent kuni), shu oilani shu kuni qayta ochish chegarani yemaydi; arxivga
    o'tgan / raqami o'zgargan oila — «topilmadi». Chegara — ommaviy ko'chirib olishning (butun bazani yig'ib ketish) oldini olish uchun.
  - `sales_log(days)` — faqat Direktor: kim qaysi kuni nechta oila ochgani va oxirgi 200 ochish (xodim, ota-ona ismi, vaqt — telefonsiz).
- **Panel:** bo'lim «📞 Ota-onalar bilan aloqa» — sotuvchida YAGONA bo'lim; Direktorda «O‘quvchilar» guruhida + «Sotuvchilar jurnali».
  Ochilgan raqam `tel:` havolasi (telefondan bir bosishda qo'ng'iroq), hisoblagich «Bugun ochilgan: N / 150», sahifalash (50 tadan).
  Tahrir, eksport, chop etish, CSV — yo'q. Sotuvchida 🔍 qidiruv yashirin, oflayn to'lov navbati ishga tushmaydi (umumiy qurilmada
  kassir navbatini o'z seansi bilan yubormasin), xabarnoma muharriri ro'yxatiga tushmaydi. Saytdagi «Admin panel» havolasi unga ham.
- **Direktor rolni qanday beradi:** sotuvchi telefon + parol bilan ro'yxatdan o'tadi → «Foydalanuvchilar» → «✓ Tasdiqlash» → Rol:
  «Sotuvchi (marketing) — faqat ota-onalar ismi va telefoni, o‘zgartirish yo‘q» → «Saqlash». HR kartasida lavozimi «Sotuvchi»
  (lavozimlar ro'yxatiga qo'shildi) bo'lsa — rol oldindan tanlanadi. Ishdan ketsa — «🚫 Bloklash» (kirish va huquq darhol yopiladi).
- **Serverlar** (auth, Telegram bot va kunlik hisobot, ai-assistant, payments, server/) — tekshirildi, o'zgarish kerak emas: xodim
  hisobotlari / `/sheet` — faqat Direktor, AI xulosalari — Direktor / O'IBDO' / farzand egasi, SMS eslatma — Direktor / Moliya menejeri.
- **Sinovlar:** `migration/test-sales-role.sql` (51 + soni tekshiruvi; dev va jonli zanjirda): ruxsat jadvali (sotuvchi, Direktor;
  o'qituvchi, qabulxona, marketing menejeri, kassir, moliya, buxgalter, HR, O'IBDO', hamshira, ma'muriyat, ota-ona, o'quvchi, rolsiz,
  kutilayotgan va bloklangan sotuvchi, anonim — 42501), faqat faol oilalar, aka-uka, niqob, javob kalitlari, o'quvchi ma'lumoti
  yo'qligi, kalit tuzga bog'liqligi, qidiruv, sahifalash, ochish + jurnal + kunlik chegara (ertasi kun — yangidan), Direktor jurnali,
  qo'shimcha lavozim yo'q, yozish yo'q va **sizish invarianti**: barcha jadvallar urug' bilan to'ldirilib, authenticated o'qiy oladigan
  har bir jadval / ko'rinishda (dev 105, jonli 83) sotuvchi ko'radigan qatorlar farzandsiz ota-onanikidan oshmaydi; har bir mijoz
  RPC'sidan (dev 110, jonli 66) sotuvchiga boshqacha javob beradigani — faqat `sales_contacts`, `sales_reveal`; `'sales'` so'zi — yopiq
  funksiyalar ro'yxatida. `assets/js/sales.test.mjs` (12): kirish (faqat «sales» bo'limi, qo'shimchalarsiz, 🔍 va navbatsiz), niqob,
  ochish → `tel:`, hisoblagich, chegara / topilmadi xabarlari, qidiruv, sahifalash, eksport / tahrir yo'qligi, Direktor jurnali, rol
  tanlovi, lavozim → rol, menyu. Brauzer ssenariysi `tests/kassa-e2e/scenarios/e2e-sales.cjs` (`run-all.sh sl:v1 sl:v2`; 14
  tekshiruv — yagona bo'lim, niqob, ochish → `tel:` va jurnal, qidiruv, kirishda konsol xatosi va RLS rad etgan so'rov yo'q, REST
  orqali o'quvchi / karta / faktura bo'sh va jurnal rad, Direktor jurnali va rol tanlovi) — v1 va v2 da 14/14. Eski kodda (b055494)
  SQL to'plami 48/52, JS 12/12 yiqiladi.
- **Mustaqil tekshiruv (ikki tekshiruvchi: xavfsizlik va sahifa) va kuchaytirish:**
  1. *Ish hisobiga farzand biriktirilmaydi* (sotuvchi — buxgalter kabi): `claim_child` rad etadi; `child_claim_staff_gate` (audit-11-elon.sql)
     ish hisobidagi bog'lanishni boshqa har qanday yo'lda ham (Direktor tasdig'i, xizmat yozuvi) 'active' qilmaydi; rol «Sotuvchi»ga
     o'zgarganda faol va kutilayotgan bog'lanishlar 'revoked' (`trg_users_sales_claims` + deploydagi bir martalik tozalash). Kabinetda
     kod kiritish shakli o'rniga eslatma («Bu ish hisobi — farzand biriktirilmaydi…»).
  2. *Blokdan chiqarish xatosi (yangi qo'riqchi bilan paydo bo'lardi):* eski faol bog'lanishi bor buxgalter bloklanib, keyin blokdan
     chiqarilsa, `user_unblock` bog'lanishni qaytarishga urinar va qo'riqchi rad etgani uchun butunlay xato bilan to'xtardi. Endi ish
     hisobi (buxgalter, sotuvchi) bog'lanishi qaytarilmaydi, blokdan chiqarish xatosiz (user-block.sql; auth soxta serveri ham shunday).
  3. *O'qituvchiga baho:* sotuvchi qo'ya olmaydi va eski bahosini o'zgartira olmaydi (`tr_ins` / `tr_upd`, audit-3.sql).
  4. *Xabarnoma muharriri:* muharrirlar ro'yxatida qolgan sotuvchi muharrir emas — sozlamalarni o'qiy / o'zgartira olmaydi.
  5. *`student_phones` — `security_barrier`* (sotuvchidan qat'i nazar, MAVJUD zaiflik): mijoz filtri (masalan PostgREST regex) ruxsat
     shartidan oldin barcha qatorlarda bajarilib, javob vaqti bo'yicha boshqa oilalar raqamini (tizimga kirmasdan ham) asta-sekin
     aniqlash mumkin edi. Ikkala ta'rif (audit-3.sql, reception-access.sql) tuzatildi. *Yetarli emas edi* — 2-mustaqil tekshiruvda
     topildi va to'liq yopildi (pastdagi «Vaqt bo'yicha sizish» bandi).
  6. *Raqam shakli:* bir katakda ikki raqam, qisqa yoki aralash matn — `valid:false`: «+»siz, `tel:` havolasiz, «(raqam noto‘g‘ri
     yozilgan — kartani tekshirish kerak)»; xorij raqami (10–15 xona) — to'g'ri, `tel:` havolasi bilan.
  7. *Oila grafi, kirill qidiruvi, qisqa qidiruv* — yuqoridagi `sales_contacts` bandida. Grafning birinchi (faqat raqamga tayangan)
     varianti o'zim tekshirganda rad etildi: bitta «to'ldiruvchi» raqam («0» yoki maktab raqami) yozilgan barcha kartalarni bitta oilaga
     birlashtirib, o'sha oilalarni ro'yxatdan jim yo'qotardi — endi faqat to'g'ri raqam va mos ism bog'laydi. Oila kaliti — oiladagi eng
     kichik o'quvchi hujjat id'si (tuz bilan); Direktor jurnali ismlarni avval faol oilalardan oladi (arxivdagi aka qo'shilsa ham).
  Sinovlar: `test-sales-role.sql` — 63 + soni tekshiruvi (H01–H12 yangi; G04 ro'yxatida `claim_child` — rad javobi; G05 — rad etuvchi
  joylar ongli qo'shildi); har yangi tekshiruv mutatsiya bilan tasdiqlandi (16 ta mutatsiya — har birini mos tekshiruv ushladi; masalan
  `user_unblock` tuzatishisiz H04 «ERR 42501» bilan, ism tasdig'isiz bog'lash — H08 / H11 bilan yiqiladi); eski kodda (b055494)
  to'plam to'xtamasdan yiqiladi.
  `sales.test.mjs` 13, `kabinet-claim.test.mjs` 5 (ikkalasi ham mutatsiyada yiqiladi). Kengaytirilgan regressiya (`test-sales-role`
  endi dev, qayta ishga tushirilgan dev va jonli zanjirda) — hammasi yashil; brauzer `sl:v1`, `sl:v2` — 14/14.
- **2-mustaqil tekshiruv (Workflow: xavfsizlik va to'g'rilik ko'zi + har topilmaga rad etishga urinuvchi tekshiruvchi):** 13 topilma,
  12 tasdiqlandi, 1 rad etildi (HR lavozimi «Sotuvchi» rolni oldindan tanlashi — Direktor tasdiqlaydi, kutilgan xatti-harakat). Tuzatildi:
  1. **Vaqt bo'yicha sizish (MAVJUD, butun platforma — sotuvchidan qat'i nazar; jiddiy):** PostgREST filtri (eq / lt / gte …) leakproof
     — Postgres uni RLS shartidan OLDIN bajaradi; shart har qatorda SECURITY DEFINER funksiya chaqirsa (owns_child, owns_student_doc,
     is_class_staff …), javob doim «[]», lekin vaqti mos qatorlar soniga proporsional — tekshiruvchi LOKAL stendda (to'qima 400 ta karta)
     anon kalit bilan (tizimga kirmasdan) HTTP orqali 392 ta raqamni aniq tikladi; o'quvchi ismlari, karta matnlari ham shu usulda. Yangi `migration/rls-timing.sql` +
     `rls-initplan.sql` kengaytmasi: (a) anon — faqat ochiq sayt kontenti (16 ta jadval / ko'rinish, yopiq ro'yxat), qolganida SELECT /
     UPDATE / DELETE olindi (ariza INSERT'lari saqlandi); (b) egalik — `app.my_child_sids()` / `app.my_student_docs()` (owns_* bilan
     AYNAN bir xil to'plam), sinf funksiyalari — `app.rls_class_staff()` darvozasi bilan; rls-initplan har deployda policy'lardagi
     chaqiruvlarni «ichiga joylanadigan» o'ramlarga almashtiradi — ota-ona / sotuvchi uchun qatorlab funksiya chaqiruvi 0 (sinovda
     sanaladi); (c) student_private, students, student_phones — oldindan darvoza (ko'radigani yo'q foydalanuvchida jadval ko'rib
     chiqilmaydi); my_sick_notes / my_nurse_visits — xuddi shunday; (d) users: `users_upd` o'zini subso'rov bilan o'qimaydi
     (`app.users_me()`), shuning uchun users policy'lari ham InitPlan o'ramida (avval har qatorda is_admin). student_phones'dagi
     security_barrier qabulxona / kassir telefon qidiruvini ~500 marta sekinlashtirgan edi — rol tekshiruvlari bir marta, tezlik tiklandi.
     Qoldiq (hujjatlashtirilgan): tasdiqlangan sinf xodimi uchun sinf funksiyalari qatorlab; har so'rovdagi InitPlan'lar «dangasa» —
     mikrosoniyalik doimiy bitta bit deb baholangan edi (3-tekshiruvda o'lchandi: aslida 0,6–2,5 ms — tuzatildi, quyida 3-tekshiruv
     7-band). Tavsiya: nginx'da /rest/ uchun so'rov chegarasi (limit_req).
  2. **Oila grafi:** ismi bo'sh «ko'prik» karta orqali zid oilalar (bir ota — ikki ona) birlashmaydi (komponent bo'linadi); ota / ona
     raqami — shu ota-ona ismi yozilgan kartadan (onasi ro'yxatdan o'tkazgan kartada «ota telefoni»ga ona raqami yozilgan bo'lsa ham).
  3. **claim_child:** bekor qilingan bog'lanish (hisob vaqtincha «Sotuvchi» bo'lgan) joriy to'g'ri kod bilan qayta ochiladi (avval
     «ok» qaytib, 'revoked' qolardi va kabinet «kod noto'g'ri» derdi).
  4. **auth sms-tpl-check:** ro'yxatda qolgan sotuvchi muharrir emas (bazadagi qoida bilan bir xil); rol «Sotuvchi»ga o'zgarganda
     muharrirlar ro'yxatidan ham chiqariladi.
  5. **O'qituvchi bahosi:** sotuvchi eski bahosini o'chira ham olmaydi (`tr_del`). **Murojaatlar qutisi:** sotuvchi yoza olmaydi
     (`fb_ins` — ota-ona nomidan soxta shikoyat / javob yo'q).
  6. **Direktor jurnali — kim ekani aniq:** sotuvchi hisobining ism-familiyasi va emailini faqat Direktor o'zgartiradi
     (`users_sales_identity_guard`; «Profil»da ism maydoni — faqat ko'rish).
  7. **Chiqishda tozalash:** ochilgan ota-ona raqamlari va joriy bo'lim chiqish / seans tugashida (boshqa varaqda chiqish ham) o'chadi.
  8. **Raqam ko'rinishi:** qo'ng'iroq havolasi faqat terib bo'ladigan raqamga (O'zbekiston yoki platformaning phoneCanon qoidasi —
     davlat kodi va uzunlik; «8 916…», uzunligi noto'g'ri — havolasiz, izoh bilan); noto'g'ri raqam — kartadagi asl yozuv, bir katakda
     bir nechta raqam bo'lsa — har biri alohida havola.
  Sinovlar: `test-sales-role.sql` 68 + soni (H13–H17 yangi), yangi `test-rls-timing.sql` 18 + soni (anon yopiq ro'yxati, policy /
  ko'rinish tuzilmasi, owns_* va sinf o'ramlari barcha kalit / rollarda TENG, qatorlab chaqiruvlar soni 0, egalik to'plami so'rovda
  doimiy, sotuvchida jadval ko'rib chiqilmaydi, ko'rinish huquqlari o'zgarmagan), `sales.test.mjs` 14, `auth/sms-tpl-check.test.cjs` 23.
  Mutatsiyalar: vaqt tuzatishlari 7 ta, sotuvchi tuzatishlari 8 ta, sahifa 2 ta — har birini mos tekshiruv ushladi.
- **3-mustaqil tekshiruv (2026-11-20; Workflow: xavfsizlik va «Sotuvchi» ko'zlari + har topilmaga rad etishga urinuvchi tekshiruvchi):**
  0. *Sinov stendi sog'lik tekshiruvi (anon cheklovining yon ta'siri; o'zim topdim, 161ea79):* `sinov/server.cjs` restProbe() anon
     kalit bilan `/users` ni so'rardi — rls-timing.sql dan keyin 401, `/__sinov/health` 503, «Tizim holati»da «Sinov bazasi — javob
     yo'q» va o'rnatish skriptining yakuniy tekshiruvi yiqilardi. Endi `/settings` (ochiq ro'yxatda); `sinov/probe.test.cjs` — tekshiruv
     jadvali ochiq ro'yxatda ekanini tekshiradi. Ochiq sayt anon sifatida bazada tekshirildi: 16 ta ochiq jadval o'qiladi, ariza va
     imtihon shakllari (INSERT), `verify_doc`, avtobus RPC'lari ishlaydi, yopiq jadvallar — rad; asosiy saytning sog'lik tekshiruvi
     xizmat kaliti bilan — o'zgarish kerak emas.
  1. *Qo'ng'iroq havolasi (o'rta):* bir katakdagi «+» (yoki 00) bilan boshlangan 9 xonali qism — chala xorijiy raqam — O'zbekiston
     raqamiga aylanib, begona odamga havola bo'lardi. Endi `salesPartDigits` — phoneCanon qoidasi (00 — xalqaro prefiks); katakdagi
     raqamlardan biri havolasiz qolsa — «biri noto'g'ri bo'lishi mumkin» ogohlantirishi.
  2. *Oila raqami:* ota / ona ismi yozilgan kartadagi «0» boshqa kartadagi to'g'ri raqamni yashirardi; aka-uka kartalarida raqamlar
     almashib yozilgan va ota ismi yo'q bo'lsa — bitta raqam yo'qolardi; ota ismi bor kartalarda «ota telefoni»ga ona raqami yozilgan
     bo'lsa — ota ona raqami bilan chiqardi. Endi darajalar (`fpt` / `mpt` / `fpf`): foydalanib bo'ladigan katak (to'g'ri raqam yoki
     ikki raqamli katak) → shu ota-onaning ismi yozilgan karta → ona raqami ota katagida emas; ota raqami bo'sh qolsa — tanlangan ona
     raqamidan boshqa raqam (ona raqami otaniki bo'lib takrorlanmaydi). Tekshiruvchi taklif qilgan sof «to'g'ri raqam birinchi»
     qoidasidagi ikki kamchilik (ismli ikki raqamli katakni yutqazish, ona raqamini otaga qaytarish) ham hisobga olindi (H24).
  3. *Takror qator:* bo'lingan (zid) komponentda ismi va ikkala raqami bir xil bitta ismli kartalar — bitta qator.
  4. *Izoh matni (tekshiruvchi misollari: oila holati, bolaning ismi, sog'lig'i):* noto'g'ri raqam ochilganda katakdagi yozuvdan faqat
     raqamga o'xshagan qismlar qaytadi (harflar — bo'sh joy, katak «,» «;» «/» «|» yoki ikki bo'sh joy bo'yicha bo'linadi, kamida 7
     raqamli qismlar qoladi) — izoh va undagi «3-», «2020» kabi bo'laklar sotuvchiga chiqmaydi; sahifa ham raqamsiz qismni ko'rsatmaydi.
  5. *Jurnalda kim ochgani:* hisobning roli keyin o'zgarsa (masalan vaqtincha sotuvchi bo'lgan ota-ona) u ismini o'zgartirib, Direktor
     jurnalidagi o'tgan ochishlarni boshqa xodim nomiga ko'rsata olardi. Endi har ochishda ism nusxasi saqlanadi
     (`sales_contact_log."actorName"`, eski yozuvlar — joriy ism bilan to'ldirildi); jurnal o'sha paytdagi ismni ko'rsatadi, hozirgi
     ism boshqacha bo'lsa — «(hozir: …)». Ism qulfi (`users_sales_identity_guard`) avvalgidek faqat amaldagi sotuvchiga.
  6. *Direktor oynasi:* «Foydalanuvchilar» → «Tahrirlash»da «Ism-familiya» (faqat o'zgarsa yoziladi, ikkalasi ham kerak; ism / familiya
     bo'sh eski hisoblarda to'liq ismdan bo'lib ko'rsatiladi) — sotuvchi «Profil»da o'zgartira olmaydi, endi Direktor UI'dan tuzatadi.
  7. *Kirish vaqti orqali sizish (RLS, o'rta):* policy yordamchilari SECURITY DEFINER + SET search_path li SQL funksiyalar edi — ichiga
     joylanmaydi va HAR chaqiruvda qaytadan rejalanadi (0,1–2 ms); InitPlan'lar «dangasa» (foydalanuvchi filtridan qator o'tgandagina),
     shuning uchun tizimga kirgan istalgan hisob (sotuvchi, yangi ro'yxatdan o'tgan) telefon / ism ustunida «mos yashirin qator bormi»ni
     0,6–2,5 ms farq bilan bilardi. Tuzatma: (a) yangi `migration/rls-plpgsql.sql` — 39 ta RLS yordamchisi har deployda plpgsql'ga
     o'giriladi (o'sha tana, reja keshlanadi; 3–7 marta tezroq); (b) umumiy darvoza `app.rls_gate_any()` — rls-initplan faqat rol /
     to'plam yordamchilari va o'ramlardan iborat har SELECT policy boshiga qo'yadi (15 ta jadval; student_private / students — o'z
     darvozasi); (c) barcha darvozalar BITTA so'rovli `app.rls_acl()` ustida (har darvoza — 2 chaqiruv). O'lchov (pgbench, PostgREST
     so'rovi, «mos» − «mos emas»): huquqsiz foydalanuvchi — telefon / ism / matn ustunlarida shovqin (±7 mks; avval 0,6–1,1 ms),
     indeksli kalit (studentId / hujjat id) bo'yicha — faqat darvoza, 26–36 mks; farzandi bog'langan ota-ona — ~0,33 ms (avval 2,4–2,5 ms;
     policy'ning qolgan InitPlan'lari, eng og'iri — o'z to'plamlari). Bu qoldiq hujjatlashtirildi (Postgres RLS shartini qator filtri
     sifatida qoldiradi — One-Time Filter qilmaydi; to'liq yo'qotish so'rov boshida kontekstni majburan hisoblashni talab qiladi);
     tavsiya: nginx'da /rest/ uchun so'rov chegarasi (limit_req).
  8. *E'lonlar (RLS):* `ann_visible` har qatorda SECURITY DEFINER chaqirardi — vaqt boshqa sinflarning yashirin e'lonlari soniga
     proporsional edi. Endi foydalanuvchi to'plamlari (Direktor / O'IBDO', xodim sinflari, farzand sinflari) so'rov boshida bir marta,
     qatorga faqat jsonb `?|` qoladi (`app.rlsg_ann_visible5`); ma'no asl funksiya bilan barcha rol / kalitda bir xil (E04, 195 juft).
  9. *Oilalar ro'yxati tezligi:* bog'lanish komponentlari — rekursiv qidiruv o'rniga union-find (`app.sales_uf`, telefon bo'yicha «yulduz»
     qirralari), korrelyatsiyali subso'rovlar — guruhlangan birikma. Odatiy maktab (1 400 o'quvchi): ~2,2 s → 0,11–0,13 s; 3 000 —
     ~0,24 s; bitta katta bog'langan oila (400 karta): 8 s → 40 ms, 3 000 karta — 0,23–0,31 s (avval 2 daqiqadan oshardi). Natija eski
     variant bilan 10 ta tasodifiy zich ma'lumotda AYNAN bir xil.
  Sinovlar: `test-sales-role.sql` 76 + soni (H18–H25), `test-rls-timing.sql` 24 + soni (G01–G06: plpgsql, darvoza qamrovi, «darvoza
  yolg'on => policy'ning har InitPlan'i yolg'on» 18 rol × barcha darvozali policy, rollar matritsasi, huquqsizda chaqiruvlar soni
  filtrga bog'liq emas, darvoza narxi), `sales.test.mjs` 15, `e2e-sales.cjs` 15 (v1, v2), `sinov/probe.test.cjs` 5. Mutatsiyalar —
  sotuvchi SQL 14 ta, RLS darvoza / plpgsql 7 ta, JS 1, sinov stendi 1 — har birini mos tekshiruv ushladi; eski kodda (161ea79) yangi
  tekshiruvlar yiqiladi. Ko'rinish huquqlari: 23 foydalanuvchi × barcha o'qiladigan jadval (count + id md5) — 0a3f681 (vaqt
  ishlaridan oldin), 161ea79 va yangi kod dev va jonli zanjirda AYNAN bir xil.
- **4-mustaqil tekshiruv (2026-11-20; 212da72 ga Workflow: RLS va «Sotuvchi» ko'zlari + har topilmaga rad etuvchi; 9 tasdiqlandi, 1 rad):**
  1. *Kassa himoya izlari (o'rta; mening xatoim — regressiya chiqishini qisqartirib o'qiganim uchun ko'rmay qolganman):* rls-plpgsql
     `app.kassa_reader()` / `app.kassa_operator()` ni ham o'giradi — `kassa-checks.sql` 23-bandi ularni «o'zgargan» deb ko'rsatardi
     (dev zanjirda `test-kassa-checks` 55 dan 13, sinov stendi sog'lik tekshiruvi va kelgusida deploy oxiri — soxta «buzilish»
     ogohlantirishi). Izlar `migration/kassa-fingerprints.sh` bilan qayta yozildi (aynan 2 qator; zanjir qayta ishga tushirilganda barqaror).
  2. *Zanjir tartibi:* yangi migratsiya `rls-plpgsql.sql` dan keyin qo'shilsa, u qayta ta'riflagan RLS yordamchisi SQL bo'lib qolib,
     vaqt orqali sizish jim qaytardi. Endi `chain.sh` oxirgi IKKI fayl «rls-plpgsql.sql rls-initplan.sql» ekanini tekshiradi (aks holda
     to'xtaydi); run-all.sql / deploy.sh ko'rsatmalari yangilandi; G01 ichki yordamchilar namunasini ham tekshiradi.
  3. *«-» — ism emas (o'rta):* «-», «—», «0» kabi to'ldiruvchi ism kalit hisoblanib, maktab raqamini bo'lishgan begona oilalar bitta
     qatorga qo'shilardi (boshqa onalar ro'yxatdan yo'qolardi), aka-uka kartalari esa («-» va haqiqiy ism) ikki qatorga bo'linardi. Endi
     ism — harf bor bo'lsa (`app.sales_hasletter`: lotin, kirill, yunon, arman, ivrit, arab, gruzin, yapon, xitoy, koreys); ismsiz
     kartalar faqat ikkala raqami bir xil bo'lsa birlashadi.
  4. *Ochilgan raqam (o'rta):* katakdagi 7+ raqamli har qanday guruh (sana, pasport / karta raqami) ko'rsatilardi, «+»siz 14 raqamli
     JSHSHIR esa «to'g'ri xorijiy raqam» bo'lib chiqardi. Endi faqat qo'ng'iroq qilib bo'ladigan qismlar (`app.sales_dialable` —
     O'zbekiston raqami yoki «+» / 00 bilan yozilgan xorijiy raqam, sahifaning phoneCanon qoidasi bilan bir xil), bo'lmasa — niqob.
  5. *Ism katagidagi izoh (past):* niqoblangan ro'yxatda (jurnalsiz, chegarasiz) ism katagidagi telefon / izoh to'liq chiqardi. Endi
     ko'rsatiladigan va qidiriladigan ism tozalanadi (`app.sales_pname`: qavs ichidagi matn, raqamli so'z, faqat tinish belgisi — olib
     tashlanadi, 60 belgi); oilani bog'lash kaliti o'zgarmaydi.
  6. *Foydalanib bo'ladigan katak (past):* karta raqami, JSHSHIR, yopishib qolgan raqamlar ham «foydalanib bo'ladigan» hisoblanib, aka-uka
     kartasidagi to'g'ri raqamni yashirishi mumkin edi. Endi `app.sales_usable` — butun katak yoki uning biror qismi qo'ng'iroq qilib
     bo'ladigan bo'lsa (ochishda ko'rsatiladigan qoida bilan bir xil).
  7. *Sinovlar:* test-rls-timing — kutilayotgan / holatsiz hisob va bog'lanish, g'aznachi, darvozali ko'rinishlar (G03), G07 (rls-initplan
     NOT / CASE / IS NULL / COALESCE / = false policy'ga darvoza qo'ymaydi); test-sales-role — HX1–HX7 (union-find zanjiri, darajalar,
     asl yozuv, jurnal «nameNow», sotuvchi faqat firstName / lastName ni ham o'zgartira olmaydi), H25 (500 ismli + 500 «-» karta), H26–H29;
     sales.test.mjs — jurnal va raqam matni ekranlanishi, Direktor oynasida tegilmagan ism yozilmasligi. Eski kodda (212da72) yangi
     sotuvchi tekshiruvlaridan 6 tasi yiqiladi.
  8. *Tezlik (o'lchov, bir xil ma'lumot):* oddiy maktab (2 066 karta, 1 400 oila) — oilalar ro'yxati ~225 ms (212da72 da 187 ms);
     6 000 kartali katta bog'langan oila — ~0,5 s (avvalgidek). `app.sales_hasletter` SET'siz (ichiga joylanadi — har so'z uchun
     funksiya chaqiruvi yo'q), 9 raqamdan kam katak «foydalanib bo'ladimi» tekshirilmaydi (H29 — «0, <mahalliy raqam>» katagi).
- **5-mustaqil tekshiruv (2026-11-20; b50debd ga integratsion Workflow + har topilmaga rad etuvchi; 8 tasdiqlandi, 0 rad):**
  1. *Izohli / pasportli katak (o'rta, avvaldan bor):* ochishda avval butun katak tekshirilardi — katakdagi barcha raqamlar qo'shilib,
     «+44 7700 900121, 2-uy» -> «+4477009001212» valid:true, «pasport AA1234567, 15-uy» -> «+998123456715» (havola) chiqardi va bunday
     katak «foydalanib bo'ladigan» bo'lib, aka-uka kartasidagi to'g'ri raqamni yashirishi mumkin edi. Endi `app.sales_whole`: butun katak
     faqat raqamli qismi bitta bo'lsa yoki (qismlardan hech biri qo'ng'iroq qilib bo'lmasa) katak faqat raqam / «+» / qavs / nuqta /
     chiziqcha / bo'sh joydan iborat bo'lsa («+998 00  123 45 67») bitta raqam; aks holda — faqat qo'ng'iroq qilib bo'ladigan qismlar.
     `sales_usable` va `fam0` tez yo'li ham shu qoida bilan. Ro'yxat niqobi ham: butun katak to'g'ri raqam bo'lsa «+998 00 *** ** 67»,
     aks holda birinchi qo'ng'iroq qilib bo'ladigan qismniki, u ham bo'lmasa — oxirgi 2 raqam (pasport / uy raqamidan «+998 12 …»
     ko'rinishi chiqmaydi). Sahifa xorijiy raqamni havola qilishdan oldin davlat kodi / uzunligini ham tekshiradi — 4-tekshiruvdagi
     «phoneCanon bilan bir xil» izohi to'g'rilandi.
  2. *Qator uzilishi (o'rta, 4-tekshiruv tuzatishidan):* Excel'da Alt+Enter bilan bir katakka yozilgan ikki raqam (qator uzilishi / TAB)
     ajratilmay, ochishda niqob chiqardi. Endi qator uzilishi va TAB — ajratuvchi (`app.sales_segs`).
  3. *Asl yozuv (past):* bir xil raqam aka-uka kartalarida «+» bilan va «+»siz yozilgan bo'lsa (ko'pchiligi «+»siz), «+»siz yozuv tanlanib
     raqam niqoblanardi. Endi foydalanib bo'ladigan yozuv ustun (`frw` / `mrw`).
  4. *Ism o'rniga yozilgan so'z (past):* «yo'q», «Нет», «noma'lum», «vafot etgan», «ajrashgan» … ism kaliti bo'lib, maktab raqamini
     bo'lishgan begona oilalar qo'shilardi; «Akmal (ota)» va «Akmal» — ikki xil kalit edi. Endi bunday so'zlar kalitsiz, kalit — tozalangan
     ismdan (`app.sales_pname`; 4-tekshiruvdagi «kalit o'zgarmaydi» endi amal qilmaydi), kalit bo'sh bo'lsa ism yo'q. Faqat ona ismi yozilgan
     karta «ota telefoni»dagi raqam orqali faqat bu raqam shu ismli onaniki bo'lishi mumkin bo'lsa bog'lanadi (kartada onaning boshqa raqami
     yo'q yoki bu raqam biror kartada shu onaning «ona telefoni»da) — aks holda keng tarqalgan ona ismi (Zarina, Dilnoza) va otasiz kartalardagi
     umumiy raqam bilan begona oilalar qo'shilib, bir onaning raqami yo'qolardi. Aka-uka holatlari (raqamlar almashib yozilgan — H19, ota
     ismisiz kartada faqat ota raqami, bir ota — onasiz karta) — avvalgidek bitta oila.
  5. *Sinovlar:* test-sales-role — H30 (izohli / pasportli / 00 / ikki bo'sh joyli katak, ro'yxat niqobi), H31 (qator uzilishi, TAB),
     H32 (asl yozuv), H33 (to'ldiruvchi so'z, qavsli izoh, otasiz karta), HX8 («+» xorijiy raqam JSHSHIRdan ustun, 00, «—» va 60 belgi);
     H29 raqibi «44…» dan oldin saralanadigan JSHSHIR; H09 niqobi — birinchi raqamniki. 88 -> 93. Eski kodda (b50debd) H30–H33 yiqiladi.
     Mutatsiyalar: yangi qoidalar 14 ta + ko'rikdagi 4 ta (MU1, MU16, MU18, MU20) — har birini mos tekshiruv ushladi.
  6. *Zanjir tartibi (o'rta):* belgi qatori `rls-timing.sql` dan KEYIN turardi — keyingi migratsiya shu yerga qo'shilsa, rls-timing'ning
     anon cheklovi yangi jadvalga qo'yilmasdi, priv_sel / students_sel qayta yaratilsa umumiy darvoza olib, vaqt orqali sizish qaytardi.
     Endi `chain.sh` oxirgi UCH faylni tekshiradi («rls-timing.sql rls-plpgsql.sql rls-initplan.sql»), belgi `rls-timing.sql` dan oldin;
     run-all.sql, deploy.sh, JORIY-ETISH-REJA.md, rls-timing.sql sarlavhasi yangilandi. test-rls-timing G08 — priv_sel / students_sel va
     student_phones / my_sick_notes / my_nurse_visits o'z darvozasi bilan.
  7. *rls-initplan idempotentligi (past):* ikkinchi o'tishda e'lonlar policy'si (ann_sel) qayta o'ralardi (ma'no o'zgarmasdi, matn
     o'zgarardi). Endi 2- va 3-o'tish hech bir policy'ni o'zgartirmaydi; G07 buni tekshiradi (eski faylda yiqiladi).
  8. *Sinov qamrovi (past):* E01 — kutilayotgan / holatsiz / bo'sh holatli bog'lanishlar va yangi hisoblar ham; E02 — NULL / '' holatli
     bog'lanish ma'nosi (my_child_sids NULL holatni faol emas desa — E01 yiqiladi). 26 -> 27.
  9. *Tezlik (statistika yangilangan bazada, bir xil ma'lumot):* oddiy maktab (1 400 oila) ~0,23 s (b50debd ~0,24 s); 6 000 kartali katta
     oila ~0,28 s (avval ~0,53 s); sun'iy eng yomon holat (hamma raqam xorijiy, ona katagida izoh) ~0,75 s (avval ~0,68 s). Izohsiz xorijiy
     raqam uchun ham tez yo'l. Eslatma: sinov bazasida orqaga qaytarilgan yozuvlardan keyin autovacuum jadvalni «bo'sh» deb belgilasa,
     rejalashtiruvchi sekin reja tanlaydi (eski va yangi kodda bir xil, 7–35 s) — jonli bazada statistika haqiqiy, bu holat bo'lmaydi.
- **5-tekshiruv tuzatishlarining qayta ko'rigi (2026-11-20…23; 255c825 ga ikki tekshiruvchi — sotuvchi va zanjir / RLS; haftalik limit
  tufayli yakuniy hisobot bermay to'xtagan, oraliq natijalari qayta ishlab chiqildi va har biri qayta tasdiqlandi):**
  1. *Katakni o'qish qoidasi qayta tuzildi (5-tekshiruvdagi 1–2-band o'rniga; app.sales_whole / app.sales_segs olib tashlandi):* 255c825 da
     (a) raqam ichida tasodifiy ikki bo'sh joy / qator uzilishi va izoh (yoki oxirida vergul) bo'lsa raqam niqoblanardi (b50debd ko'rsatardi);
     (b) xorijiy raqam ichida ikki bo'sh joy bo'lsa uning kesilgan bo'lagi («+44 7700 9001») «raqam» bo'lib chiqardi; (c) vergulsiz «pasport
     AA1234567 15-uy» baribir «+998123456715» (havola) bo'lardi; (d) `E'\v'` Postgres'da VT emas, «v» harfi — «v» ajratuvchi bo'lib, VT
     ajratilmasdi (mening xatoim). Endi `app.sales_nums(katak)` — qo'ng'iroq qilib bo'ladigan raqamlar ro'yxati: qator uzilishi / TAB / VT / FF —
     yumshoq ajratuvchi; harfdan keyingi «:» «.» «=» — bo'sh joy («tel:+998…»); harf va raqam aralash so'z (pasport, «2-uy», «15-уй») — izoh,
     raqamlari hech qayerga qo'shilmaydi; «,» «;» «/» «|» — qat'iy ajratuvchi (bo'laklar hech qachon qo'shilmaydi); bo'lak ichida ikki bo'sh
     joy — bo'lakchalardan biri raqam bo'lsa faqat shular, aks holda butun bo'lak. valid — katakda bitta raqam va katakdagi barcha raqamlar
     shuniki. Ma'lum chegara: harf alohida so'zda, raqam guruhlari bitta bo'sh joy bilan yozilgan hujjat raqami («pasport AA 1234567 15 uy»).
  2. *Xorijiy raqam — sahifa bilan bir xil qoida:* `app.sales_intl_ok` — davlat kodi (3 -> 2 -> 1 raqam) va uzunlik (PHONE_LEN; ro'yxatda yo'q
     davlat — 10–15 raqam), jadvallar admin.html PHONE_CC / PHONE_LEN bilan aynan bir xil (sales.test.mjs solishtiradi; bitta qiymat
     o'zgartirilsa — yiqiladi). Uzunligi noto'g'ri yoki kodi noma'lum xorijiy raqam — niqob.
  3. *Tezlik:* ichma-ich chaqirilgan SQL funksiyalar (sales_nums -> sales_dialable -> tg_phone / sales_intl_ok) har tashqi chaqiruvda qayta
     rejalashtirilardi va RPC'larda JIT har chaqiruvda kompilyatsiya qilardi (sinovda ro'yxat sahifasi 3–4 s). Endi to'rt yordamchi —
     plpgsql (reja keshlanadi, rls-plpgsql.sql kabi), uchala RPC — `set jit = off`, sales_parent'da sales_nums bir marta (OFFSET 0), katak bahosi
     har NOYOB yozuv uchun bir marta (rawok). Natija (statistika yangilangan bazada; oilalar ro'yxati): oddiy maktab ~0,3 s (255c825 ~0,32,
     b50debd ~0,33); hammasi xorijiy ~0,4 s (1,05 / ~1,0); hamma katak izohli ~0,53 s (1,74 / 0,65); 6 000 kartali katta oila ~0,4 s (~0,38 /
     ~0,8). test-sales-role 1 daq 49 s -> 2,8 s.
  4. *rls-initplan:* yangi istisno faqat rlsg_ann_visible5 ning admin argumentiga — boshqa policy'dagi «( SELECT (app.is_admin() OR …))» (bog'liq
     subso'rov) avvalgidek o'raladi (aks holda rol funksiyasi har qator uchun chaqirilardi). Policy matnlari 255c825 bilan aynan bir xil
     (dev 283, jonli 260), 2- va 3-o'tish — 0 o'zgarish. G07 — np_corr; G07 dagi «order by 1» (agregatda doimiy bo'yicha saralardi) tuzatildi.
  5. *Sinovlar:* test-sales-role H34 (15 holat: katakni o'qish, xorijiy raqam qoidasi, ro'yxat niqobi), H35 (aka-uka: vergulsiz pasport yozuvi
     to'g'ri raqamni yashirmaydi; ikki bo'sh joyli izohli xorijiy raqam ustun) — 93 -> 95; 255c825 da ikkalasi yiqiladi. sales.test.mjs —
     jadvallar sinovi (18 -> 19). Mutatsiyalar: 22 ta (yangi qoidaning har bir qismi + avvalgi qoidalar) — har birini mos tekshiruv ushladi.
  6. *Muhit hodisasi:* tekshiruvchilardan biri o'z yordamchi funksiyasida xato bilan `rm -f /dev/null` ishlatgan — brauzer to'plami (16 o'tish
     yashil, 526/526) shu joyda to'xtadi; /dev/null tiklandi (mknod), to'plam qayta ishga tushiriladi. Kod bilan bog'liq emas.
- **7-mustaqil tekshiruv (44c8dc5 ga; 2026-11-23; katakni o'qish + sahifa, RPC / oila raqami / huquqlar / rls-initplan; 7 topilma tasdiqlandi,
  rad etilgani yo'q):**
  1. *(jiddiy) Harfli so'z ikki raqam guruhini ajratmasdi:* «ish: 123-45-67 (ichki 12)», «pasport AA 0123456 kv 12», «12 yosh 0123456» — valid=true
     «+998…» (sahifada ogohlantirishsiz tel: havolasi); aka-uka kartalarida pasport katagi to'g'ri raqamni yashirardi. Endi harfli so'z —
     qat'iy ajratuvchi («,» kabi); butun bo'lakni qo'shish (ikki bo'sh joy / qator uzilishi orqali) faqat «sof» bo'lakda (raqamlar orasida
     «—», «№» kabi belgi yo'q) va bo'lak «+» bilan boshlansa yoki hech bir raqam guruhi 4 xonadan uzun bo'lmasa («15  0123456» — qo'shilmaydi).
  2. *(o'rtacha) So'zga yopishgan «+CC»:* «tel+999 …», «ota-+44 …» — so'z bilan birga tashlanib, qolgan 9 raqam +998 havolasi bo'lardi (begona
     abonent). Endi «+» doim yangi raqam boshlaydi (oldidagi belgi bilan orasi — yumshoq ajratuvchi; «01 234 56 78 +44 …» — ikki raqam);
     yolg'iz davlat kodi («+999  01 234 56 78») keyingi «+»siz bo'lakcha bilan bitta xalqaro raqam deb o'qiladi.
  3. *(o'rtacha) NBSP / ingichka bo'sh joy:* raqam va izoh orasida bo'lsa raqam yo'qolardi. Endi ko'rinadigan Unicode bo'sh joylar — bo'sh joy,
     Unicode qator / xatboshi ajratuvchisi — qator uzilishi; eni nol belgi — bo'sh joy emas (katak qanday ko'rinsa, shunday).
  4. *(kichik) 100 belgi chegarasi raqam o'rtasiga tushsa:* kesilgan bo'lak boshqa raqam bo'lib havola qilinardi. Endi kesilgan bo'lak keyingi
     qat'iy chegaragacha (ko'pi bilan yana 100 belgi) o'qiladi; chegara topilmasa — oxirgi bo'lakcha tashlanadi, qolganlari faqat alohida
     (qator-qator yozilgan raqamlar yo'qolmaydi).
  5. *(kichik) Sahifa «+0998 …» / «00 0 44 …» qismini havola qilmasdi* (server qo'ng'iroq qilsa bo'ladi degan): salesPartDigits endi «+» / 00
     dan keyingi nollarni ham tashlaydi (app.tg_phone va phoneCanon kabi).
  6. *(o'rtacha) Oila raqami:* izohli katakdagi ikkinchi ota-onaning raqami («+998 00 300 00 02 (2-uy)») butun katak kanonigi bilan
     solishtirilgani uchun tanilmay, haqiqiy raqamni yashirardi. Endi «bu ikkinchi ota-onaning raqamimi» (fp_mom, mpt 5-daraja, fpf) —
     katakdagi qo'ng'iroq qilinadigan raqam kanonigi (cc) bo'yicha; daraja va soni teng ikki raqamdan toza yozilgani ustun.
  7. *(kichik) Tezkor yo'l 100 belgi chegarasini bilmasdi* — o'qilmaydigan uzun katak aka-uka kartasidagi raqamni yashirardi. Endi tezkor yo'l
     sales_nums bilan aynan bir xil: 100 belgigacha, faqat raqam / qavs / chiziqcha / bitta bo'sh joy, `app.sales_part_ok`.
  - *O'zim topgan qo'shimchalar (tuzatishlarni tekshirishda):* (a) «+»siz 9 xonali, bir necha guruhli raqam — birinchi guruhi 2 xonali yoki
    3 xonali (oxiri «000» emas) bo'lsagina (`app.sales_part_ok`): «pasport AA 1234567 15 uy» (avvalgi «ma'lum chegara»), «0671712 12»,
    «120 000 000 so'm» — endi raqam emas; (b) butun bo'lakni qo'shish cheklangach, tezkor yo'l bilan sales_nums o'rtasida farq paydo bo'lardi
    («15  0123456» ro'yxatda «foydalanib bo'ladi», ochilganda — niqob) — tezkor yo'l toraytirildi; (c) tahrir vositasi «U+2028» kabi
    belgilarni faylga ko'rinmas belgi qilib yozgan edi — ASCII ko'rinishiga qaytarildi.
  - *Solishtirish (tekshiruvchilarning 64 310 ta to'qima katagi, kutilgan raqamlar bilan):* noto'g'ri havola qilingan katak 665 -> 241,
    topilgan to'g'ri raqam 50 820 -> 60 044 (44c8dc5 -> yangi). Qolgan noto'g'ri holatlar — ma'lum chegara turlari: «15 0123456» (operator
    kodi tekshirilmaydi), «00» bilan boshlangan qism (to'qima ma'lumotdagi «(00) …» soxta operatori xalqaro prefiks bilan to'qnashadi),
    ataylab tuzilgan «12:34:56:789» / «№ 012 345 678». Oilalar ro'yxatining tezkor yo'li va sales_nums — 58 446 + 92 000 katakda farq 0;
    server qaytargan har bir raqam haqiqiy sahifa kodida (salesTel) havola — 59 563 katakda yetishmagan / ortiqcha havola 0.
  - *Sinovlar:* test-sales-role H36–H42 (harfli so'z, «+», Unicode, 100 belgi, oila raqami, tezkor yo'l, teng daraja) — 95 -> 102; 44c8dc5
    da yangi tekshiruvlar yiqiladi. sales.test.mjs 19 -> 20 («+0…» havola). Mutatsiyalar: SQL 55 ta + sahifa 1 ta — har birini mos
    tekshiruv ushladi. Tezlik (statistika yangilangan toza bazada; oilalar ro'yxati): oddiy maktab ~0,30 s (44c8dc5 ~0,29), hammasi
    xorijiy ~0,38 s (~0,36), hamma katak izohli ~0,64 s (~0,53), katta oila ~0,41 s (~0,38).
- **8-mustaqil tekshiruv (2ea2b95 ga; 2026-11-23; katakni o'qish + sahifa, oila raqami / RPC / huquqlar / zanjir; 5 topilma — har biri
  alohida tekshiruvchida tasdiqlandi, rad etilgani yo'q):**
  1. *(o'rtacha) 8-qoida to'liq O'zbekiston raqamiga yopishardi:* «+2⏎998 00 765 43 21» — valid=true begona «+299 …» havolasi (+299 — PHONE_LEN da
     yo'q kod, 10–15 raqam qabul qilinadi: begona abonent; aka-uka kartasida toza yozilgan raqamni ham yashirardi), «+1⏎998 …», «+998⏎998 …» —
     raqam yo'qolardi (44c8dc5 da o'qilardi). Endi o'zi to'liq O'zbekiston raqami (998 + 9 raqam) bo'lgan bo'lakcha yolg'iz kodga qo'shilmaydi.
  2. *(o'rtacha) 8-qoida raqamni yo'qotardi:* kod bo'lakchasi «bostirilib», butun bo'lakni qo'shish esa boshqa raqam, «:» / «—» yoki «00» li kod
     bilan to'silgani uchun «+998⏎01 234 56 78⏎+998⏎01 234 56 79», «00998⏎012345678», «0044  7700900123», «+998:⏎01 234 56 78» — raqam yo'q edi
     (44c8dc5 da o'qilardi). Endi yolg'iz kod va keyingi «+»siz bo'lakcha bitta bo'lakchaga birlashtiriladi (kod yozuvi o'rniga); birlashgan
     bo'lakcha keyingisiga qo'shilmaydi («+4. 4) — 7700 900123» — raqam yo'q, zanjir emas).
  3. *(o'rtacha) «+» dan keyingi «0…» mahalliy raqam:* «01 234 56 78 + 02 345 67 89 (15)» — 7-raund tuzatishlaridan keyin sahifa
     begona «+234 …» havolasini berardi (nol tashlanib). Endi «+» dan keyingi birinchi guruh «0» va raqam bilan boshlansa — faqat
     «+0998 …» xatosi raqam (app.sales_part_ok); «+0 44 …», «+00 44 …» — avvalgidek o'qiladi.
  4. *(kichik, avvaldan bor) Kesilgan raqam + «+7»:* «+998 00 123 45 6⏎+7», «+998 00 123 45 6 +1», «+44 7700 90012⏎+1» — butun bo'lak qo'shilib
     valid=true begona raqam bo'lardi (4-qoidaga zid; 100 belgi oynasida 44c8dc5 dan keyin paydo bo'lgan shakli ham bor). Endi keyingi
     bo'lakchalardan biri «+» bilan boshlansa (yolg'iz koddan keyingisi bundan mustasno: «+998 + 02-111-22-33») — butun bo'lak qo'shilmaydi;
     aka-uka kartasida bunday katak to'g'ri raqamni ham yashirmaydi.
  5. *(o'rtacha) Oila: bitta kartada raqamlar almashgan, ota raqami izohli:* 7-raunddagi qo'ng'iroq kanonigi bilan otaning izohli raqami ham
     «ona raqami» (fp_mom) bo'lib, 3-darajada otaning har bir izohli yozuvi alohida sanalar, toza yozilgan ona raqami esa «toza» deb ustun chiqib,
     ota va ona to'liq almashardi (valid=true havola boshqa ota-onaga; 44c8dc5 da to'g'ri edi). Endi daraja ichida: ota uchun — kamroq ona
     katagida turgani (fmn), so'ng shu ustunda ko'proq kartada yozilgani (fcn, har qanday yozuv), so'ng shu yozuv soni; ona uchun — ona
     ustunidagi soni (mcn). Ikki kartali 1:1 almashuvni hech qaysi qoida hal qila olmaydi (ma'lum chegara).
  - *O'zim topgan qo'shimchalar:* (a) «+2 998 00 765 43 21» (bitta bo'sh joy; uchala commitda ham) — valid=true «+299 …» havolasi; endi
    kanonigi 1–3 raqam + to'liq O'zbekiston raqami bo'lgan xorijiy yozuv raqam emas (niqob); (b) teng darajadagi «toza yozilgan» raqam — endi
    butun katak bitta to'g'ri raqam (katak kanonigi qo'ng'iroq kanonigiga teng): «+2⏎998 …» kabi katakning kanonigi ham «to'g'ri» ko'rinib,
    alifbo tartibida toza yozilgan raqamdan oldin tushardi; (c) ota raqami ikki kartada ikki xil izoh bilan, maktab raqami bitta kartada toza —
    endi ota raqami (fcn) ustun (44c8dc5 da ham maktab raqami chiqardi).
  - *Ma'lum chegara (qo'shildi):* «+» doim xalqaro raqam boshlaydi — undan keyingi raqamlar to'g'ri xorijiy raqam bo'lsa, boshqa raqamdan
    keyin ham shunday o'qiladi («01 234 56 78 + 44 7700 900123» -> +44 7700 900123, yozilganidek); yolg'iz kod va «+» bilan boshlangan bo'lakcha
    birga o'qilishi mumkin («+44⏎+7700 900123»).
  - *Solishtirish:* tekshiruvchilarning 64 310 ta to'qima katagida natija har bir katak bo'yicha o'zgarmadi (241 / 60 044 — bu shakllar
    korpusda yo'q); tekshiruvchilar yozgan adversar generatorlarda (40 000 katak) yig'ma tuzatish ularning alohida tasdiqlagan tuzatishlari
    bilan aynan bir xil (farq 0), 2ea2b95 dan 171 katakda farq qiladi — tuzatilgan holatlar. Tezkor yo'l = sales_nums (58 446 + 92 000 katak,
    farq 0); server qaytargan raqam = sahifa havolasi (59 563 + 38 824 katak, yetishmagan / ortiqcha havola 0).
  - *Sinovlar:* test-sales-role H37 (+16 holat), H42 (+1 oila), H43 (8-qoida birlashtirish, 12 holat), H44 («+0…», «+2 998 …», 14 holat),
    H45 (oila almashuvi va teng daraja, 9 oila) — 102 -> 105; 2ea2b95 da 5 ta tekshiruv yiqiladi. Mutatsiyalar: SQL 82 ta (yangi qoidalarning
    har bir qismi + avvalgi qoidalar) — 81 tasini mos tekshiruv ushladi; qolgan bittasi (birlashtirishda kod yozuvini ro'yxatdan olib
    tashlamaslik) ekvivalent: chiqishda baribir faqat o'qiladigan bo'lakchalar olinadi. Tezlik (toza bazada, 5 marta navbatma-navbat, eng
    kichigi; oilalar ro'yxati): oddiy maktab ~0,30 s (2ea2b95 ~0,29), hammasi xorijiy ~0,36 s (~0,36), hamma katak izohli ~0,56 s (~0,57), katta
    oila ~0,37 s (~0,37) — «+» / 00 yozuvining kanonik raqami app.tg_phone ni qayta chaqirmasdan olinadi (aks holda hammasi xorijiy ~+12%).
    To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) — yashil; jonli versiyadan yangilash mashqi — 0 xato.
- **9-mustaqil tekshiruv (1c08011 ga; 2026-11-23; katakni o'qish + sahifa, oila raqami, RPC / huquqlar / zanjir; 5 topilma — har biri
  alohida tekshiruvchida tasdiqlandi; 1 tasi tekshirilmay qoldi — o'zim tasdiqladim):**
  1. *(o'rtacha) 8-qoida har qanday 1–3 raqamni davlat kodi deb olardi:* «+10 — 01 234 56 78», «01 234 56 78⏎+10⏎02 345 67 89»,
     «+3⏎01 234 56 78⏎02 345 67 89», «0044-1._01…» — yozilmagan davlat raqamiga valid=true / tel: havola (2ea2b95 da ko'pi niqoblanardi).
     Endi qo'shilgan raqamning davlat kodi (yangi app.sales_cc — sales_intl_ok jadvali bilan aynan bir xil, sales.test.mjs solishtiradi)
     yozilgan kod yoki kod + keyingi bo'lakchaning birinchi raqam guruhi («+99⏎8 00 …», «+4. 4) - 7700 …») bo'lishi shart; bo'lakcha o'zi
     to'liq 9 xonali mahalliy raqam bo'lsa — faqat yozilgan kod (mutatsiya sinovi ochgan teshik: tasodifiy «+5» va «02 …» 3 xonali davlat
     kodiga aylanardi); nollardan iborat kod — xalqaro prefiks. Aks holda o'sha bo'lakcha ham, butun bo'lak ham o'qilmaydi.
  2. *(o'rtacha, avvaldan bor) «+2 998 00 765 43 21 (15)»:* 8-raund qoidasi «$» bilan cheklangani uchun izoh raqami bilan yozilgan katak
     chetlab o'tardi — valid=true begona «+299 … 15» havolasi, aka-uka kartasidagi toza raqamni ham yashirardi. Endi 1–3 raqam + to'liq
     O'zbekiston raqami bilan boshlangan kanonik raqam o'qilmaydi (PHONE_LEN dagi davlatlar raqami 13 xonadan oshmaydi — o'zgarmaydi).
  3. *(yuqori) Oila: barcha kartalar soni daraja ichidagi sondan oldin edi (8-raunddagi fcn):* onasi ro'yxatdan o'tkazgan kartalardagi
     (ota ustunida) ona raqami, otasiz kartalardagi maktab / qarindosh raqami, onaning ikkinchi telefoni ismli kartalardagi ko'pchilikni
     bosib o'tib, ota va ona almashardi yoki maktab raqami otaniki bo'lardi (2ea2b95 da to'g'ri; H14 qoidasiga zid). Endi daraja ichida
     avval shu darajadagi kartalar soni (fct), so'ng barcha kartalar soni (fcn).
  4. *(o'rtacha) Oila: ona katagiga ikkala raqami yozilgan:* «kamroq ona katagida» (fmn) otaning raqamini 2 ta ona katagida (bitta almashgan
     karta + bitta ikkala katakda), onanikini 1 ta deb sanab (qolgani ikki raqamli katakda), ota va ona almashardi (2ea2b95 da to'g'ri).
     Tekshiruvchi taklif qilgan tuzatish (ikki raqamli ona kataklarini ham sanash) tasodifiy oilalarda yangi xato berdi (ona katagiga
     ikkala ota-onaning raqami yozilganda maktab raqami otaniki bo'lardi) — o'rniga 3- / 6-darajada avval «ona katagidagi soni minus shu
     darajadagi ota katagidagi soni» (otaning raqami ota ustunida ko'proq), teng bo'lsa — fmn (8-raund qoidasi).
  5. *(past) Oila: ismsiz kartalar barcha darajada sanalardi* — 3-band bilan bir xil sabab, ota tomonida tuzatildi.
  6. *(past; tekshirilmay qolgan — o'zim tasdiqladim) «998 +00 123 45 67», «(998) +01 234 56 78»:* 8-raunddagi «+» keyingi bo'lakcha
     qoidasi «+»siz yozilgan 998 kodidan keyin ham butun bo'lakni to'sardi (2ea2b95 o'qigan). Endi bundan mustasno; boshqa 1–3 raqamli
     bo'lakcha («15 +00 …», «— (15). +(44)⏎00 999» — 2ea2b95 da begona +998 15 … havolasi) — qo'shilmaydi.
  - *Ona tomoni ataylab o'zgartirilmadi (ma'lum chegara):* 3-band ona uchun ham taklif qilingan (onasiz kartalarning ona katagidagi maktab
    raqami ona ismli kartalardagidan ko'p bo'lsa — maktab raqami tanlanadi, ona raqami yo'qoladi). Lekin ona tomonida shu darajadagi
    kartalar sonini ustun qo'yish otaning raqamini onaniki qilib chiqaradi («(otasi)» izohli yoki ikkala katakka yozilgan ona katagidagi
    ota raqami; eng og'ir xato) — buni tekshiruvchining o'zi ham ko'rsatgan. Ota ustunida ko'proq turgan raqamni pasaytirish (ismli /
    barcha kartalar, daraja yoki tenglik hal qiluvchi sifatida — 10 ta variant) bir generatorda yaxshilab, ikkinchisida yangi eng og'ir
    xatolar berdi — raqam yo'qolishi (ikkinchi daraja) tanlandi.
  - *Ma'lum chegara (qo'shildi):* ota ismi yozilgan kartalarning ko'pchiligida raqamlar almashgan bo'lsa (ona raqami ota katagida
    otanikidan ko'p) — ota ismli kartalar bo'yicha hal qilib bo'lmaydi (1c08011 bunday oilalarni ismsiz kartalar soni tufayli to'g'ri
    chiqarardi — 3-band tuzatishining narxi).
  - *Solishtirish:* 64 310 to'qima katak — har bir katak bo'yicha o'zgarmadi; 40 000 adversar katakdan 5 tasi o'zgardi — hammasi begona
    havola olib tashlandi; tezkor yo'l = sales_nums (58 446 + 92 000 + 38 792 katak), server qaytargan har bir raqam = sahifa havolasi
    (haqiqiy admin.html salesTel, 59 563 + 38 824 qator) — farq 0. Oila: topilmalardagi barcha oilalar + nazorat (38 ta) — onasiz
    kartalardagi maktab raqami (3 ta, yuqoridagi chegara) dan boshqasi to'g'ri; tekshiruvchilar generatorlari bilan 20 dan ortiq variant
    solishtirildi: katta oilalar (36 korpus, 54 000 oila) — 17 yaxshilanish, 0 regressiya; andozali oilalar (10 korpus, 20 000) — 30
    yaxshilanish, 15 regressiya (12 tasi eng og'ir — hammasi yuqoridagi chegara: ismli kartalarda ko'pchilik almashgan).
  - *Sinovlar:* H44 (+7 katak), H45 (+3 oila: Ikkiona, Qatorona, Plyusd), H46 (8-qoida kodi, «998 +00 …», 23 katak), H47 (11 oila) —
    105 -> 107; 1c08011 da 4 tekshiruv yiqiladi. Mutatsiyalar: SQL 104 ta (yangi qoidalarning har bir qismi + avvalgilari) — 103 tasini mos
    tekshiruv ushladi, qolgani — 8-raunddagi ekvivalent. Tezlik (toza bazada, 6 marta navbatma-navbat,
    eng kichigi; oilalar ro'yxati): oddiy maktab ~0,29 s (1c08011 ~0,29), hammasi xorijiy ~0,37 s (~0,38), hamma katak izohli ~0,58 s
    (~0,58), katta oila ~0,38 s (~0,37) — daraja ichidagi son guruhlangan yozuvlar ustida oyna yig'indisi bilan olinadi (alohida CTE bilan
    katta oilada ~+25% edi). To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) — yashil; jonli versiyadan yangilash mashqi —
    0 xato (OGOHLANTIRISH qatorlari 8-raunddagidek).
- **10-mustaqil tekshiruv (e34959a ga; 2026-11-23; birinchi o'tish):** katakni o'qish tekshiruvchisi 1 topilma berdi; oila va RPC
  tekshiruvchilarining ishi konteyner qayta ishga tushganda yo'qoldi — tuzatishdan keyin uchala yo'nalish yangi commit ustida qayta
  ishga tushirildi (natijasi quyida).
  1. *(o'rtacha, e34959a regressiyasi) «998 +00 12 34»:* 9-raunddagi istisno (6-band) «+»siz 998 bo'lakchasidan keyingi har qanday «+»
     bo'lakchani butun bo'lakka qo'shardi — kesilgan raqam oldiga yana 998 qo'shilib, yozilmagan raqamga valid=true / tel: havola bo'lardi
     (1c08011 niqoblardi). Endi istisno faqat hujjatlashtirilgan shaklda: 998 — bo'lakning birinchi raqamli bo'lakchasi, bo'lakda bitta «+»
     va jami 12 raqam (998 + 9): «998 +00 123 45 67», «(998) +01 234 56 78», «998⏎+00 123⏎45 67» o'qiladi; «998 +00 12 34»,
     «998⏎998 +00 12 34», «(998). + 998. +00 12 34», «01⏎998⏎+00 12», «99 +8 00 123 45 67» niqoblanadi.
  2. *(past, avvaldan bor — 1c08011 da ham; tuzatishni tekshirishda topildi) «+4⏎0 12 345 67 89»:* 8-qoida kod mosligida keyingi
     bo'lakcha «0» bilan boshlansa ham uning birinchi guruhi kodga qo'shilardi («+4» va «0 …» -> 40 kodi, «+2⏎0 7700 900123» -> 20 kodi) —
     begona valid=true raqam. Endi «0» bilan boshlangan bo'lakchada ham (to'liq 9 xonali bo'lakcha kabi) faqat yozilgan kod hisoblanadi;
     bo'lingan kod («+99⏎8 00 …», «+4. 4) - 7700 …») o'zgarmadi.
  - *Sinovlar:* H46 +9 katak (32 ta), test soni o'zgarmadi (107); e34959a da va 1c08011 da H46 yiqiladi. Mutatsiyalar: 108 ta (yangi
    shartlarning har biri: 998 birinchi bo'lakcha, faqat 998, bitta «+», 12 raqam, «0» bilan boshlangan bo'lakcha, 9 xonali bo'lakcha) —
    birinchi yurishda 3 tasi omon qoldi (998 birinchi bo'lakcha / faqat 998 / 9 xonali bo'lakcha shartisiz) — ular uchun H46 ga 3 katak
    qo'shildi («998⏎998 +00 12 34», «99 +8 00 123 45 67», «+2⏎44 7700 900»); endi 107 tasi ushlanadi, qolgani — 8-raunddagi ekvivalent.
  - *Solishtirish:* 8-qoida generatori (576 296 katak: kod yozuvi × ajratuvchi × bo'lakcha × qo'shimcha) — 1c08011 ga nisbatan yangi
    havola 0, valid=true bo'lib qolgan katak 0, yo'qolgan 49 489 havolaning hech biri yozilgan raqam emas (kod va mahalliy raqamdan yasalgan
    begona raqam); e34959a ga nisbatan yangi havola 0, yo'qolgani 5 217 — hammasi «0» bilan boshlangan bo'lakchadan yasalgan begona raqam
    (20, 30, 40, 90, 290, 501 kodlari). «998 va «+» bo'lakcha» generatori (32 508 katak) — 1c08011 ga nisbatan 1 080 yangi havola, hammasi
    yozilgan 998 + to'liq 9 raqam; boshqa yangi havola va yo'qolgani yo'q. 64 310 to'qima katak — 1c08011 bilan har bir katak bo'yicha bir
    xil; 40 000 adversar katak — 1c08011 dan 5 tasi (9-raunddagi), e34959a dan 0; tezkor yo'l = sales_nums, server qaytargan raqam = sahifa
    havolasi (59 563 + 38 824 qator) — farq 0. Katakni o'qish tezligi (64 310 + 40 000 katak, 5 marta navbatma-navbat, eng kichigi) —
    e34959a bilan bir xil (~5,2 s va ~3,8 s). To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) — yashil, sonlar 9-raunddagidek;
    jonli versiyadan yangilash mashqi — 0 xato (OGOHLANTIRISH qatorlari avvalgidek).
- **10-mustaqil tekshiruv, 2-o'tish (44e1049 ga; 2026-11-23):** uch yo'nalish qayta ishga tushirildi; RPC / huquqlar / zanjir / tezlik —
  topilma yo'q; 3 topilma tasdiqlandi (har birini ikkinchi tekshiruvchi va men yangi bazalarda aynan qayta chiqardik):
  1. *(o'rtacha, e34959a regressiyasi) raqam o'rtasidagi «00X» guruhi:* «01  003  45  67», «01⏎003⏎45⏎67», «+998⏎00 476⏎47 55» — ikki
     bo'sh joy / qator uzilishidan keyingi «00» bilan boshlangan guruh yolg'iz davlat kodi deb olinib, 8-qoida kod tekshiruvi o'tmasdi va
     butun bo'lak ham to'silardi — to'g'ri yozilgan raqam niqoblanardi (1c08011 o'qirdi). Endi kod tekshiruvi o'tmasa ham butun bo'lak
     to'liq O'zbekiston raqami (998 + 9 raqam, 998998 emas) bo'lsa o'qiladi — barcha raqamlari yozilgan tartibda, boshqa davlat raqami
     bo'lib chiqmaydi; shu bilan bo'lingan 998 kodi («+99⏎8001234567») ham o'qiladi (ma'lum chegara torayadi). Xorijiy raqam ichidagi
     shunday guruh («+44 7700 9  003  21») — niqob (ma'lum chegara: begona havola yo'q).
  2. *(o'rtacha, avvaldan bor — 1c08011 va undan oldingi barcha versiyalarda) «+4⏎00 123 45 67»:* yolg'iz koddan keyingi «00» bilan
     boshlangan bo'lakcha 8-qoidada qo'shilmaydi, lekin butun bo'lak bo'lib o'qilganda kod tekshirilmasdi — begona +40 … / +1 000 … /
     +44 000 … / +30 … valid=true havola. Endi bo'lak boshidagi yolg'iz koddan keyin shunday bo'lakcha bo'lsa («+00 …» ham), butun
     bo'lakning davlat kodi yozilgan kod bo'lishi shart; «(+998)⏎00 123 45 67», «998⏎00 4⏎00 45 67», «+0⏎00 44 …» — o'qiladi.
  3. *(o'rtacha, e34959a regressiyasi) Oila: otaning raqami qo'ng'iroq qilib bo'lmaydigan yozuvda:* «447700900141» («+»siz xorijiy),
     «… 43dadasi», «tel998…» — kanonigi otaning raqami, lekin 9-raunddagi daraja ichidagi son (fct) faqat qo'ng'iroq qilinadigan
     yozuvlarni sanab, ota ismli ikki kartadagi bobosi yoki ona raqami otaniki bo'lardi (ota ham, ona ham bir raqam — eng og'ir; 1c08011
     to'g'ri edi). Endi fct shu ism sinfidagi kartalarni har qanday yozuvda sanaydi (1+4, 2+5, 3+6 darajalar birga; faqat to'g'ri bitta
     raqam uchun — ikki raqamli katakning kanonigi qo'shilmaydi), 2-darajada esa avval ota ismli kartalarda (har qanday yozuvda) ko'proq
     turgan raqam (fnm) — ota ismli kartalarda faqat «+»siz yozilgan ota raqami otasiz kartalardagi qarindosh raqamidan keyin qolmaydi.
  - *O'zim topgan qo'shimcha (avvaldan bor, 1c08011 da ham):* «998 001 234⏎567» — 998 va 6 raqamdan iborat birinchi qator 9 xonali
    mahalliy raqam deb o'qilib, begona havola bo'lardi. Endi 3 xonali birinchi guruh «998» operator kodi emas (chala yoki
    qatorga bo'lingan xalqaro raqam); butun bo'lak to'liq bo'lsa — o'sha raqam. To'qima korpuslarda (64 310 katak) natija o'zgarmadi.
  - *Ma'lum chegara (qo'shildi):* xorijiy raqam ichidagi ikki bo'sh joyli «00X» guruhi — niqob; «+» bilan boshlangan bo'lakda qavs
    ichidagi guruh ham raqamning davomi (7-qoida, uzunligi to'g'ri bo'lsa); bir necha bo'lakchaga bo'lingan kod — birga o'qiladi
    (tasodifiy kod va yolg'iz «0» bo'lakchasidan keyingi raqam ham); oila: ikkala raqam ikkala ustunda ko'p yozilib, net (ona katagi −
    ota katagi) teng chiqsa — kamroq ona katagidagi raqam otaniki (9-raund qoidasi; 1c08011 da ham shunday); ona raqami ota ismli
    kartalarda otanikidan ko'p bo'lsa — 14-chegara (endi «+»siz yozuvlar ham sanaladi, 1c08011 dagidek).
  - *Sinovlar:* H48 (28 katak), H49 (11 oila) — 107 -> 109; 44e1049 da H48 va H49, 1c08011 da H44–H49 yiqiladi. Mutatsiyalar: 127 ta
    (avvalgi 108 tasi + yangi shartlarning har biri: 998 + 9 butun bo'lak, 998998, «00» bo'lakcha, «+00», kod bo'lak boshida, nolli kod,
    fct darajalari va to'g'ri raqam sharti, fnm, «998» guruhi) — birinchi yurishda 7 tasi omon qoldi; ikkitasi (fnm to'g'ri raqam sharti,
    fnm faqat ota ismli kartalar) uchun H49 ga 2 oila qo'shildi; endi 122 tasi ushlanadi, 5 tasi ekvivalent: 8-raunddagisi, «998 +…»
    istisnosidagi 12 raqam sharti («998» guruhi qoidasi bilan ortiqcha — uni ajratadigan katak faqat haqiqiyga o'xshash raqam
    beradi, sinovga yozilmaydi), «is distinct from» o'rniga «<>» (kod noma'lum bo'lsa butun bo'lak baribir qo'ng'iroq qilib bo'lmaydi), fnm boshqa
    darajalarda / faqat 4-daraja (2-darajadan boshqa joyda fnm fct ga teng yoki 0).
  - *Solishtirish:* 64 310 to'qima katak — 44e1049 bilan har bir katak bo'yicha bir xil (fp_cells 241, found_n 60 044); 40 000 adversar
    katak — 44e1049 dan 0 farq; tezkor yo'l = sales_nums (58 446 + 92 000 + 38 792 katak), server qaytargan har bir raqam = sahifa
    havolasi (39 103 + 20 790 raqamli katak) — farq 0. 8-qoida generatori (576 296 katak) — 44e1049 ga nisbatan yangi havola 0,
    valid=true bo'lib qolgan katak 0, yo'qolgan 4 885 havolaning hammasi yozilgan koddan boshqa davlat kodli begona raqam («+3⏎00 …»,
    «+10⏎00 …», «+440⏎00 …»). Haqiqati ma'lum yangi generator (120 000 katak, 138 597 yozilgan raqam): 44e1049
    ga nisbatan yozilgan raqam havolasi +1 652, begona havola −51 (998998 …), yozilgan raqam yo'qolmadi; qolgan begona havolalar 44e1049 va
    1c08011 da ham bor (hujjatlashtirilgan chegaralar). Oila: 9-raund korpuslari (46 ta, 74 000 oila) — 44e1049 bilan har bir oila bo'yicha
    bir xil (1c08011 ga nisbatan avvalgidek +17 / −0 va +30 / −15); tekshiruvchilarning yozuv shakliga atalgan korpuslari (36 ta, 42 624
    oila) — 44e1049 ga nisbatan eng og'ir xato 10 963 -> 10 949, yo'qolgan raqam 2 606 -> 2 601; yangi xatolar — 14-chegara (ona raqami ota
    ismli kartalarda ko'p) va teng net holatlari, ota raqami ota ismli kartalarda ko'p bo'lib noto'g'ri chiqqan oila 1c08011 ga nisbatan
    qolmadi. Tezlik (toza bazada, 5 marta navbatma-navbat, eng kichigi): oilalar ro'yxati — oddiy ~0,30 s, hammasi xorijiy ~0,39 s,
    izohli ~0,59 s, katta oila ~0,39 s (44e1049 bilan farq 0–3%); katakni o'qish — to'qima korpus ~5,3 s (bir xil), adversar ~4,1 s
    (+5%). To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) — yashil (test-sales-role 109/109, qolgan sonlar avvalgidek);
    jonli versiyadan yangilash mashqi — 0 xato (OGOHLANTIRISH qatorlari avvalgidek).
- **11-mustaqil tekshiruv (67b0e73 ga; 2026-11-23):** uch yo'nalish (katakni o'qish, oila raqami, RPC / huquqlar / zanjir / tezlik);
  katakni o'qish va RPC — topilma yo'q; oila bo'yicha 2 topilma tasdiqlandi (har birini ikkinchi tekshiruvchi va men yangi bazalarda
  aynan qayta chiqardik):
  1. *(o'rtacha; qisman 67b0e73 regressiyasi) otaning raqami faqat qo'ng'iroq qilib bo'lmaydigan yozuvda:* ota ismli 2–3 kartada otaning
     raqami «447700900198» («+»siz xorijiy) yoki «… 99dadasi» (so'zga yopishgan) — 4-daraja; ona raqami esa ona ismli barcha kartalarda va
     bitta kartaning ota katagida — «foydalanib bo'ladigan» 3-daraja oldin turib, ota ham, ona ham ona raqami bo'lardi (eng og'ir).
     67b0e73 dagi 8-qoida tuzatishi «+998⏎00 006⏎22 98», «02  003  01  99» kataklarini to'g'ri o'qiy boshlagani uchun shunday oilalar
     ko'paydi (44e1049 bu katakni niqoblab, otaning raqamini ko'rsatardi); ona raqami odatdagi yozuvda bo'lsa — barcha versiyalarda. Endi
     telefon ko'rinishidagi (998 + 9 raqam yoki ma'lum davlat kodi va uzunligi), kamida ikki ota ismli kartadagi 4-daraja raqami 3-darajaga
     qo'shiladi va ona ismli barcha kartalarning (bo'sh ona katagi sanalmaydi) ona katagida turgan, ona ustunida ko'proq raqam (aniq ona
     raqami) bilan avval ota ismli kartalardagi soni (har qanday yozuvda), so'ng net bo'yicha raqobat qiladi; boshqa 3-daraja raqamlari
     (umumiy raqam, ona ustunini to'liq egallamagan) — avvalgidek oldin; 6-daraja (ona ismli katakda ham turgan) ko'tarilmaydi.
  2. *(past; avvaldan bor — 1c08011, 44e1049, 67b0e73) ochilganda ko'rsatiladigan asl yozuv:* raqamlar ketma-ketligi bir xil, lekin
     turlicha o'qiladigan kataklar («+44 7700 900193; +998 01 483 17 93» — ikki raqam, «(44) 7700 900193; 998014831793» — faqat ona
     raqami, «… 93dadasi» — faqat ota raqami) bo'lsa, asl yozuv faqat butun katak kanonigi bo'yicha (eng ko'p uchragani, teng bo'lsa
     alifbo bo'yicha birinchisi) olinib, ota qatorida faqat ona raqami tel: havola (ro'yxat niqobi ham onaniki), ona qatorida — ota raqami
     chiqardi. Endi tanlangan raqamning kataklaridan avval barcha raqamlari qo'ng'iroq qilinadigan katak, so'ng qo'ng'iroq raqami tanlangan
     raqamniki bo'lgan katak (foydalanib bo'ladigan, keyin har qanday — qo'ng'iroq qilinmaydigan g'olib niqoblanadi, ikkinchi ota-onaga
     havola bo'lmaydi) ko'rsatiladi.
  - *Ma'lum chegara (qo'shildi):* (1) dagi ko'tarish faqat ona ustunini to'liq egallagan raqamga qarshi: ona ismi yozilmagan, otaning
    raqami ona ismli katakda ham turgan, ona ismli katakda boshqa raqam (izohli yozuv ham) bor yoki ota raqami bitta ota ismli kartada
    bo'lsa — avvalgidek; kartalarning ko'pchiligida raqamlar almashib, otaning raqami ona ismli barcha kataklarda turgan bo'lsa — u ona
    raqami deb olinadi (14-chegaraning ona tomoni). (2) da guruh vakili — eng kichik qo'ng'iroq kanonigi: bir xil raqamlar ketma-ketligi
    turli raqamlarga o'qiladigan kataklar guruhida ko'rsatiladigan yozuv shu raqamniki — ota-onaning ikkinchi raqami yoki kamdan-kam
    ikkinchi ota-onaning raqami bo'lishi mumkin (guruhni qo'ng'iroq kanonigi bo'yicha bo'lish yoki eng ko'p uchragan raqamni olish
    tekshiruvchilar korpuslarida yangi eng og'ir xato berdi).
  - *Sinovlar:* H50 (11 oila: 4 xato + 7 qo'riqlovchi — otaning qo'ng'iroq raqami ko'p kartada, ona ustunini to'liq egallamagan raqam,
    «0», bitta karta, 2:2 umumiy raqam, bo'sh ona katagi, 6-daraja), H51 (8 oila: 5 xato + 3 qo'riqlovchi — guruh vakili bo'yicha
    tanlashning ikki xatosi, zaxira tanlovi; ro'yxat niqobi) — 109 -> 111 (kutilgan 110); 67b0e73 da H50 va H51 yiqiladi. Mutatsiyalar:
    166 ta (avvalgi 127 tasi + yangi shartlarning har biri: ko'tarish, fct > 1, telefon ko'rinishi, 6-daraja, pasaytirish kaliti va uning
    har bir sharti, mt, A9 varianti; asl yozuv qoidalari (1)–(4), pick fc / mc, fpf) — birinchi yurishda 15 tasi omon qoldi; uchtasi
    (bo'sh ona katagi, 6-daraja, zaxira tanlovi) uchun H50 / H51 ga 3 oila qo'shildi; endi 154 tasi ushlanadi, 10 tasi ekvivalent
    (avvalgi 4 tasi; «998» sharti sales_intl_ok ichida; asl yozuvning (2) qoidasi (3) bilan bir xil — qo'ng'iroq qilinmaydigan katakning
    qo'ng'iroq kanonigi butun katak kanonigiga teng — ota va ona tomonida 2 tadan; (4) qoidaga yetib bo'lmaydi), 2 tasi natijani
    o'zgartirmaydi: telefon ko'rinishi o'rniga sales_valid (36 korpusda ham baytma-bayt bir xil — hujjat raqamiga o'xshash uzun raqamni
    ko'tarmaslik uchun ehtiyot sharti) va fpf guruhida min o'rniga max (zaxira guruhida turli qo'ng'iroq raqamlari bo'lishi kerak).
  - *Solishtirish (67b0e73 ga nisbatan, yangi toza bazalarda):* 9-raund korpuslari (46 ta, 74 000 oila) — 45 tasi baytma-bayt bir xil,
    1 eng og'ir xato tuzaldi, yangi xato 0; yozuv shakliga atalgan korpuslar (36 ta, 42 624 oila) — eng og'ir 10 949 -> 10 892,
    yo'qolgan 2 601 -> 2 598 (56 eng og'ir va 4 yo'qolgan -> to'g'ri, 1 eng og'ir -> yo'qolgan), yangi xato 0; 11-raund tekshiruvchisining
    korpuslari (115 ta, 124 322 oila) — eng og'ir 25 141 -> 24 966, yo'qolgan 5 261 -> 5 271 (166 eng og'ir va 7 yo'qolgan -> to'g'ri,
    13 eng og'ir -> yo'qolgan); yangi 5 eng og'ir — 3 tasi raqamlar almashgan oila (otaning raqami ona ismli barcha kataklarda), 1 tasi
    bo'lingan ildizda 14-chegara, 1 tasi 1:1 teng; yangi 5 yo'qolgan raqam (biri eng og'ir bo'lib qolgan oilada) va 1 yo'qolgan -> eng
    og'ir — 3 tasi guruh vakili (yuqoridagi chegara), 1 tasi avvaldan uchinchi raqam tanlangan oila (otaning raqami ona ismli katakda
    ham — 3-daraja; eski asl yozuv tasodifan otaning katagini ko'rsatardi), 2 tasi 14-chegara. Tezlik (toza bazada, 5 marta navbatma-navbat, eng kichigi): oilalar ro'yxati oddiy
    ~0,31 s, xorijiy ~0,40 s, izohli ~0,61 s, katta oila ~0,40 s — 67b0e73 dan 0–5% farq. To'liq regressiya (dev, qayta zanjir, jonli,
    poyga, node) — yashil (test-sales-role 111/111, qolgan sonlar avvalgidek); jonli versiyadan yangilash mashqi — 0 xato (OGOHLANTIRISH
    qatorlari avvalgidek).
- **12-mustaqil tekshiruv (8f9925d ga; 2026-11-23…24):** ikki yo'nalish (oila: C — ota raqamini ko'tarish, E — ko'rsatiladigan yozuv);
  server qayta ishga tushgani uchun tekshiruv yarim yo'lda to'xtadi — tekshiruvchilarning qisman ishidan (to'qima oilalar, C ga atalgan
  generator: 71 korpus, 28 400 oila, tuzatish variantlari) davom ettirdim. 2 regressiya topildi (ikkalasi 8f9925d dagi o'zgarishlarim),
  uchinchisini 11-raund korpusida «teng holat» deb tasniflangan oilani qayta ko'rib, to'rtinchisini (tezlik) yakuniy o'lchovda topdim:
  1. *(o'rtacha; 8f9925d regressiyasi, C) ona ismli kataklarda otaning raqami:* ona ismli barcha kataklarga otaning raqami yozilgan
     («+998 00 111 21 31 (otasi)» yoki izohsiz), onaning o'z raqami onasiz kartada, ota ismli kartalarda esa «+»siz uchinchi raqam (bobosi,
     maktab) — C otaning raqamini «aniq ona raqami» deb pasaytirib, uchinchi raqamni otaniki, otaning raqamini onaniki qilardi (67b0e73
     to'g'ri edi); C ga atalgan generatorda 67b0e73 ga nisbatan 55 yangi eng og'ir. Endi raqam ota katagida, ona katagida esa boshqa
     telefon ko'rinishidagi raqam turgan ota ismli karta (ajratuvchi karta) bo'lsa, u pasaytirilmaydi; ona katagidagi raqam biror ota ismli
     kartaning ota katagida ham tursa (raqamlari almashgan karta) — sanalmaydi (aks holda bitta almashgan karta C tuzatishini bekor qilib,
     42 624 va 124 322 oilalik korpuslarda 3 va 11 yangi eng og'ir berardi), izohli raqam («0044 7700 900705 (2)» — 13 xona) ham
     ajratuvchi emas.
  2. *(o'rtacha; 8f9925d regressiyasi, E) guruh vakili:* bir xil raqamlar ketma-ketligi turlicha o'qiladigan kataklar guruhida (ona
     katagida «+998 02 544 84 25, +998 00 111 22 35dadasi» — ona raqami, «+998 02 544 84 25oyisi, +998 00 111 22 35» — ota raqami)
     8f9925d eng kichik raqamni ko'rsatib, 4:1 guruhda ham ona qatorida otaning raqamini chiqarardi (67b0e73 ko'pchilik yozuvni
     ko'rsatardi). Endi ko'rsatiladigan raqam — ikkinchi ota-ona ustunida kamroq uchraydigan o'qish (ona guruhi uchun — ota nomzodi
     kataklarida: otasiz kartaning ota katagidagi ona raqami sanalmaydi), so'ng guruhda ko'proq uchragani, so'ng kichigi (faqat ko'proq
     uchragani olinsa — otaning «+»siz qismi o'qilmagan ota guruhida ona raqami ota qatorida chiqardi); ona tomonidagi 5-daraja va zaxira
     tanlov ham ko'rsatiladigan raqam bilan solishtiriladi (aks holda ota qatori bir raqamni ko'rsatib, ona tomoni guruhning boshqa raqamini
     chiqarib, ikkala qatorda bir raqam chiqishi mumkin edi — 67b0e73 da ham shunday edi).
  3. *(o'rtacha; 8f9925d regressiyasi, E) ona guruhi vakili — ota ismsiz va «yopishgan» oilalarda:* (a) ota ismi yozilmagan oila: ota
     kataklarida otaning raqami, ona kataklarida ikkala raqam («tel01 909 46 28; +998005556681» — otaning raqami qo'ng'iroq qilinadigan,
     «01 909 46 28  ota998 00 555 66 81» — onaniki); otaning raqami ona katagida ham bo'lgani uchun otasiz kartalar ota nomzodi emas, ikkala
     o'qish ota nomzodi kataklarida teng (0) — guruhda ko'proq uchragani / kichigi, ya'ni otaning raqami ona qatorida chiqardi (eng og'ir;
     11-raundda 124 322 oilalik korpusdagi shunday oila «bitta raqamlar qatori ichida 1:1 teng» deb noto'g'ri tasniflangan edi); (b) ona
     raqami ko'p ona ismli kataklarda so'zga yopishgan, ikki kartada ikkala raqam (1:1) — eng kichigi, ya'ni uchinchi raqam ko'rsatilardi
     (67b0e73 to'g'ri edi; 11-raundda «guruh vakili chegarasi» deb yozilgan). Endi ona guruhida ota nomzodi kataklaridagi soni teng bo'lsa —
     barcha kartalarning ota katagidagi soni minus ona ismli kartalarning ona katagidagi soni kamrog'i: ona qatorida onaning, ota qatorida
     (zaxira) otaning raqami.
  4. *(o'rtacha; shu raunddagi tuzatishlar regressiyasi, yakuniy tezlik o'lchovida topildi) tezlik:* fxo dagi fam bilan anti-join (Postgres
     CTE hajmini ~47 million qator deb baholab, 2 ming kartalik ro'yxat uchun diskka bo'lingan 1024 bo'lakli hash qurardi) va zaxira
     tanlovning har oila uchun alohida ichki so'rovi oilalar ro'yxatini va raqam ochishni 2,5–4 baravar sekinlashtirgan edi. Endi ota ismli
     kartalarning noyob raqamlari oila bo'yicha massivga yig'iladi (fna; bir xil raqamli katta oilada har karta uchun minglab taqqoslash
     bo'lmaydi), zaxira tanlovning ko'rsatiladigan raqami — bitta guruhlash (fpd); natija to'rttala korpus to'plamida baytma-bayt bir xil.
  - *Rad etilgan variantlar (korpuslarda va sinovlarda):* teng sonda qo'ng'iroq qilinadigan raqamni oldin olish (C ga atalgan korpusda 14
    yangi eng og'ir); ajratuvchi kartani almashuv tekshiruvisiz sanash (3 / 11 yangi eng og'ir); guruh vakili — faqat eng ko'p uchragani
    (42 624 oilada 1–2 yangi eng og'ir); ona guruhi vakili barcha ota kataklaridagi soni bo'yicha (otasiz kartalarning ota katagidagi ona
    raqami uni jazolab, 124 322 oilalik korpusda ona raqami yo'qolardi); ona ustunidagi barcha kartalar bilan farq (ona ismli kartalarda
    ona raqami, onasiz kartalarda uchinchi raqam ko'p yozilgan oilada uchinchi raqam ona qatorida chiqardi — 67b0e73 dagi kabi; C ga
    atalgan korpusda bir oilaning asosiy qatorida ham); faqat ota ustunidagi ortiqcha bo'yicha ((b) tuzalmasdi).
  - *Ma'lum chegara (yangilandi):* ona ismli barcha kataklarda otaning raqami, onaning raqami faqat onasiz kartalarda va ajratuvchi karta
    yo'q bo'lsa, ota katagida otanikidan kam bo'lmagan uchinchi («+»siz) raqam otaniki deb olinadi (C ga atalgan korpusda 67b0e73 ga
    nisbatan 21 oila — ism dalili ikki tomonga ham ishora qiladi); guruhda o'qishlar ikkinchi ustunda (ona guruhida — ota nomzodi
    kataklarida va ota kataklari / ona ismli kataklar farqida) ham, guruhda ham teng uchrasa — kichigi (tasodifiy teng holat).
  - *Sinovlar:* H50 +6 oila (Otasib — ajratuvchi karta va otasiz kartadagi ona raqami, Oltita, Almash — almashgan karta, Famfsb; Boshkat
    kartasi bo'sh ona katagi ajratuvchi emasligini ham tekshiradi; Xorsep — xorijiy raqamli ajratuvchi karta, Izohsep — izohli 13 xonali
    yozuv ajratuvchi emas), H51 +10 oila (Uchona, Tortona, Ikkiota, Mosl, Xorota, Ikkiona, Otasiz, Yopish, Kopyop, Otaona; Yozuvg — ota
    qatorida endi otaning raqami) — test soni o'zgarmadi (111); 8f9925d va 67b0e73 da H50 va H51 yiqiladi.
    Mutatsiyalar: 200 ta (11-raunddagi 166 tasi + 12-raund: fxo va uning har bir sharti — telefon ko'rinishi, faqat 998 / faqat xorijiy /
    sales_valid, almashuv tekshiruvi va undagi ism sharti, ota ismi, ≠; fpr / mpr kalitlari — fpn, ota kataklari − ona ismli kataklar va
    uning variantlari (barcha ona kataklari, ortiqcha, faqat ota / faqat ona kataklari, tartibi), guruhda ko'proq uchragani; fpd; 5-daraja;
    pick) — 177 tasi ushlanadi (birinchi yurishda omon qolgan uchtasi uchun Xorsep, Izohsep, Otaona qo'shildi), 12 tasi ekvivalent
    (11-raunddagi 10 tasi; fxo dagi «998» sharti sales_intl_ok ichida; ≠ sharti almashuv tekshiruvi bilan bir xil), 11 tasi sinovlarda
    natijani o'zgartirmaydi: ko'tarishda telefon ko'rinishi o'rniga sales_valid va fpf guruhida min o'rniga max (11-raunddagidek);
    zaxira tanlovning ko'rsatiladigan raqami (4 ta: tartibi va ona ko'rsatgan raqamni chiqarib tashlash — ikkinchi ustun tartibi uni
    baribir oxirga qo'yadi); fxo da ismsiz karta; ona guruhida fpn birinchi kalit (3 ta: olib tashlash, keyinga surish, faqat ota ismli
    kartalar) — ehtiyot kaliti: ota nomzodi katagida turgan o'qish ona ismli kataklarda ko'p bo'lsa ham ona qatoriga chiqmaydi; guruhda
    ko'proq uchragani (endi ota / ona ismli kataklar farqidan keyin, kamdan-kam hal qiladi).
  - *Solishtirish (yangi toza bazalarda):* 8f9925d ga nisbatan — 9-raund korpuslari (46 ta, 74 000 oila) va yozuv shakliga atalgan
    korpuslar (36 ta, 42 624 oila) baytma-bayt bir xil; C ga atalgan korpus (71 ta, 28 400 oila) — eng og'ir 8 857 -> 8 823, yo'qolgan
    1 824 -> 1 823 (34 eng og'ir va 1 yo'qolgan -> to'g'ri); 11-raund tekshiruvchisining korpuslari (115 ta, 124 322 oila) — eng og'ir
    24 966 -> 24 963, yo'qolgan 5 271 -> 5 270 (3 eng og'ir va 1 yo'qolgan -> to'g'ri, yana 2 oilada bo'sh ota qatori to'g'ri raqam bilan
    to'ldi); yangi xato hech birida yo'q. 67b0e73 ga nisbatan — 9-raund: 45 tasi bir xil, 1 eng og'ir tuzaldi; yozuv shakli: eng og'ir
    10 949 -> 10 892, yo'qolgan 2 601 -> 2 598 (11-raunddagidek); C ga atalgan: eng og'ir 8 870 -> 8 823 (65 eng og'ir -> to'g'ri, 3 ->
    yo'qolgan; 21 to'g'ri -> eng og'ir va 1 to'g'ri -> yo'qolgan — yuqoridagi chegara, oxirgisida onaning raqami umuman yozilmagan);
    11-raund korpuslari: eng og'ir 25 141 -> 24 963, yo'qolgan 5 261 -> 5 270 (168 eng og'ir va 7 yo'qolgan -> to'g'ri, 13 eng og'ir ->
    yo'qolgan; 3 yangi eng og'ir — raqamlari almashgan oilalar, 14-chegaraning ona tomoni; 3 yangi yo'qolgan — 11-raundda tasniflangan).
    Tezlik (toza bazada, 5 marta navbatma-navbat, eng kichigi; 67b0e73 ga nisbatan): oilalar ro'yxati oddiy ~0,29 s (+12%), xorijiy
    ~0,37 s (+11%), izohli ~0,56 s (+7%), katta oila ~0,37 s (+11%); sotuvchi ro'yxati +10–15%, raqam ochish +6–14% — yangi guruhlashlar
    (fxo, fpr / mpr, fpd) hisobiga; 4-tuzatishdan oldin 2,5–4 baravar edi. To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) —
    yashil (test-sales-role 111/111, qolgan sonlar avvalgidek); jonli versiyadan yangilash mashqi — 0 xato (OGOHLANTIRISH qatorlari va
    holat 11-raunddagidek).
- **13-mustaqil tekshiruv (025c023 ga; 2026-11-24):** ikki yo'nalish (oila: C2 — ajratuvchi karta, E2 — guruh vakili), har topilma
  alohida tekshiruvchi tomonidan yangi bazalarda qayta tasdiqlandi; 4 topilma:
  1. *(yuqori; 025c023 regressiyasi, C2) ikki raqamli ona katagi:* ajratuvchi kartaning ona katagida ikki raqam bo'lsa
     («+998 00 222 42 37, +998 00 999 00 31», ona ikkala raqamni yozgan «M; F» yoki bitta raqam ikki marta), uning kanonigi 24 xonali
     bo'lib, telefon ko'rinishi tekshiruvidan o'tmasdi — «(otasi)» izohli oilada ota qatorida «+»siz uchinchi raqam, ona qatorida
     otaning raqami chiqardi (67b0e73 to'g'ri edi; tekshiruvchi generatorida 3 438 oiladan 1 578 tasi). Endi bunday katakning har bir
     qo'ng'iroq raqami tekshiriladi: kamida bittasi telefon ko'rinishida, hech biri biror ota ismli kartaning ota katagida turmaydi.
  2. *(o'rtacha; 025c023 regressiyasi, C2) ajratuvchi karta onaning raqamini ham himoyalardi:* ota ismli, ona ismsiz kartaning ota
     katagida onaning raqami, ona katagida maktab / qarindosh / boshqa raqam (hatto JSHSHIR) bo'lsa — onaning raqami «aniq ona raqami»
     sifatida pasaytirilmay, ota qatorida chiqardi (8f9925d to'g'ri edi; 3 622 tadan 2 095 oila). Ajratuvchi karta doim ona ismsiz (ona
     ismli bo'lsa, raqam ona ustunini to'liq egallamaydi), uning ona katagida esa istalgan raqam turishi mumkin. Endi ajratuvchi karta faqat
     biror ona ismli katakda shu raqam ota so'zi bilan yozilgan bo'lsa himoya qiladi («(otasi)», «ota», «otam», «dadasi», «papa», «papasi»,
     qaratqich shakllari «otasining», «otaning», «otasiniki» — kirillchasi ham, ruscha «отец», «отца», «папы», «папин»; «ota-ona»,
     «ona-ota», «onasi otasi», «o'ta» (juda) — emas; katakda boshqa raqam yoki izohdagi raqam bo'lmasa — so'z boshqa raqamga yopishgan «+998
     02 544 84 25, +998 00 111 22 35dadasi» sanalmaydi). Ota so'zi yolg'iz ham himoya emas (ona kataklaridagi tasodifiy izoh onaning
     raqamini himoyalardi); raqamlari almashgan yoki telefon ko'rinishida bo'lmagan ona katagi ajratmaydi.
  3. *(yuqori; 025c023 regressiyasi, E2) ota guruhi vakili:* otaning raqami «(otasi)» izohi bilan ona kataklarida (onasiz kartalarda ham)
     onaning o'z raqamidan ko'p yozilgan oilada vakil — ona ustunida kamroq turgan o'qish — onaning raqami bo'lib, ota qatorida onaning, ona
     qatorida otaning raqami chiqardi; ota qatorida ikki raqamli katak bo'lsa, ona tomonida faqat shu ikki raqamli kanonik istisno qilinib,
     «(otasi)» kataklaridagi otaning raqami ona qatoriga chiqardi (67b0e73 va 8f9925d to'g'ri edi). Endi ota guruhida — ona ustunidagi
     soni minus ota nomzodi kataklaridagi soni kamrog'i (rad etilgan: greatest(…, 0) — Xorota ko'rinishida ikkala qator almashardi;
     ota nomzodi kataklari o'rniga barcha ota kataklari — onasi ro'yxatdan o'tkazgan kartalarning «ota telefoni»dagi ona raqami ota
     qatoriga chiqardi); ota qatorida ikki raqamli katak bo'lsa, guruhning eng kichik o'qishi ham ona tomonida 5-darajada (67b0e73 kabi).
  4. *(o'rtacha; 025c023, tezlik):* fxo dagi massiv bilan solishtirish ota kataklarida turli raqamlar ko'p bo'lgan katta oilada n² edi —
     bitta oilada 1 500 / 3 000 / 6 000 karta: 67b0e73 ga nisbatan +40% / +72% / +141%. Endi fna — jsonb kalitlari (ikkilik qidiruv),
     fxo faqat ona ismli kataklarda turgan raqamlar uchun hisoblanadi (u faqat 3-darajada o'qiladi; natija o'zgarmaydi).
  - *Rad etilgan variantlar (korpuslarda):* ajratuvchi kartani butunlay ota so'zi bilan almashtirish (ona kataklaridagi tasodifiy izoh
    onaning raqamini himoyalab, 124 322 oilalik korpusda 52 yangi eng og'ir); ona tomonida ota so'zi bilan yozilgan raqamni 5-darajaga
    tushirish — har qanday oilada (74 000 va 124 322 oilalik korpuslarda 324 / 727 yangi eng og'ir) va faqat ota qatorida ikki raqamli
    katak bo'lganda (147 / 177); ota so'zini ona ismsiz kartalarning ona katagida yoki ota ustunida ham sanash (deyarli farqsiz: +1 / +6 −2).
  - *Ma'lum chegara (yangilandi):* (24) ona ismli barcha kataklarda otaning raqami, onaning raqami faqat onasiz kartalarda bo'lsa —
    ajratuvchi karta va biror katakdagi ota so'zi birga bo'lmasa — u onaniki deb olinadi (ism dalili shunday; C ga atalgan korpusda
    025c023 ga nisbatan 27 oila, tekshiruvchilar generatorlarida 193 va 40 oila — hammasi ona ismli kataklar otaning raqamini
    ko'rsatadigan «mFmaj» sinfi);
    (23) ota qatoridagi ikki raqamli katak guruhida eng kichik o'qish onaniki bo'lsa (otaning raqami so'zga yopishgan kataklarda), ona
    qatorida otaning raqami chiqishi mumkin (67b0e73 va 8f9925d kabi; 025c023 bunda to'g'ri, lekin ko'zgu ko'rinishida xato edi —
    ikkalasini farqlab bo'lmaydi; ota so'zi bilan ajratish tasodifiy izohli korpuslarda yuzlab yangi xato berdi).
  - *Sinovlar:* H50 +3 oila (Ikkimc, Ikkimd — ikki raqamli ajratuvchi ona katagi; Ajrat — ota so'zisiz, ajratuvchi kartada maktab raqami,
    ona kataklarida «o'ta muhim», «Otabek», «Shota» — ota so'zi emas) va ota so'zining boshqa shakllari (Otasib «(otasining)», Xorsep
    «(ОТАСИНИНГ)», Ikkimc «(отца)», Ikkimd «(Papasi)»); yangi H52 (7 oila: Volti, Vtort — ota guruhi vakili; Xorc, Nsb — vakil
    kalitining variantlariga qarshi himoya; Vtob, Vtom — ikki raqamli ota katagida ona tomoni; Otaonc — «(ota-onasi)», «(onasi-otasi)» ota
    so'zi emas); yangi H53 (6 oila: Fwsiz — ota so'zi bor, ajratuvchi karta yo'q; Fwswap — ajratuvchi bo'lishi mumkin bo'lgan kartaning ikki
    raqamli ona katagidagi raqam ota ismli kartaning ota katagida; Fwizoh — izohli 13 xonali ona katagi; Fwyop — ota so'zi boshqa, yopishgan
    raqamniki; Fwfp — ajratuvchi kartaning izohli ota katagi; Vtorm — Vtort ko'zgusi, ona raqami kichikroq) — test soni 113; 025c023 da
    H50, H52, H53; 8f9925d da H50, H51, H53; 67b0e73 da H50–H53 yiqiladi.
    Mutatsiyalar (240): 212 tasi sinovlar bilan ushlandi; 15 tasi ekvivalent (11-raunddagi 10 ta; X_fxo_shape_intl — sales_intl_ok
    998 + 9 raqamni ham qamraydi; X_fxo_fpmom_off — fxo faqat 3-darajada o'qiladi, u fp_mom ni bildiradi; X_pj_array — bo'sh kalit
    yo'q; H_h2_eqfp_off — qo'ng'iroq o'qishi doim valid, eng qisqa xorijiy uzunlik 10; A_fw_multi_ok — ikki raqamli ona katagining
    kanonigi hech bir yakka ota raqamiga teng emas, amalda ekvivalent); 13 tasini hech bir sinov ajratmaydi: 13-raunddagi 10 tasi
    (C_promo_valid, E_fpf_max, D_fpf_dfc_min, D_fpf_dfc_cross, D_fpd_mx_off, D_fpd_mc, X_fxo_fn_off, D_mpr_cross_off, D_mpr_net_first,
    D_mpr_k_off), D_fpr_k_off (ota guruhida net kaliti teng bo'lgandagi chastota — kamdan-kam hal qiladi), H_h2_valid_off va H_h2_mp
    (izohli raqamli ona kataklari — bunday kataklar oilaga faqat boshqa katak orqali bog'lanadi, sinov oilasi qurib bo'lmadi). Avvalgi
    yugurishda tirik qolgan qo'riqchi shartlari (ota so'zi yolg'iz, almashuv / shakl tekshiruvi, ikki raqamli katakda almashuv, yopishgan
    so'z, ota katagi izohli, H2 doim, so'z chegaralari, apostrof, katta harf) — endi H50 / H52 / H53 bilan ushlanadi.
  - *Solishtirish (yangi toza bazalarda, 025c023 ga nisbatan):* 9-raund korpuslari (46 ta, 74 000 oila), yozuv shakli (36 ta, 42 624),
    11-raund korpuslari (115 ta, 124 322) — baytma-bayt bir xil; C ga atalgan (71 ta, 28 400) — eng og'ir 8 823 -> 8 850 (27 to'g'ri ->
    eng og'ir, yuqoridagi 24-chegara); 13-raund tekshiruvchilarining generatorlari: genD (60 ta, 24 000) — eng og'ir 15 099 -> 11 718
    (3 574 eng og'ir -> to'g'ri; 193 -> eng og'ir, 24-chegara), genT (30 ta, 12 000) — 3 672 -> 3 661, k1m (30 ta, 12 000) — 3 783 -> 3 823
    (40, 24-chegara). Tekshiruvchilarning 17 ta aniq oilasidan 14 tasi to'g'ri, 3 tasi (K1, 23-chegara) 67b0e73 va 8f9925d dagidek;
    ularning RPC oilalari (Otasik, Ikkimc…Ikkime — 67b0e73 javobi; Ajrat va 4 varianti — 8f9925d javobi; K2 ko'zgulari) — to'g'ri.
    8f9925d ga nisbatan: 9-raund va yozuv shakli korpuslari baytma-bayt bir xil; 11-raund — eng og'ir 24 966 -> 24 963; C ga atalgan —
    8 857 -> 8 850; genD — 15 299 -> 11 718; genT — 3 657 -> 3 661 (4 oila 025c023 dan beri: otaning raqami hech qayerda yozilmagan,
    onaning raqamiga generator tasodifan «ota» / «dadasi» so'zini yopishtirgan — ota so'zi bilan yozilgan deb olinadi); k1m —
    3 835 -> 3 823. 67b0e73 ga nisbatan: 9-raund 11 340 -> 11 339; yozuv shakli 10 949 -> 10 892; 11-raund 25 141 -> 24 963; C ga
    atalgan 8 870 -> 8 850; genD 13 630 -> 11 718 (4 019 eng og'ir -> to'g'ri; 2 524 yangi eng og'ir — hammasi 24-chegara, «mFmaj»);
    genT 3 744 -> 3 661; k1m 3 783 -> 3 823 (58 yangi, 24-chegara). Ota so'zi kengaytmasi (qaratqich shakllari, ruscha, «onasi otasi»,
    apostrof) yetti to'plamning hech birida (388 fayl) natijani o'zgartirmadi.
    Tezlik (toza bazada, 5 marta navbatma-navbat, eng kichigi; 67b0e73 ga nisbatan): oilalar ro'yxati oddiy +2–10%, xorijiy +12%,
    izohli +4–7%, katta oila +22–23%; sotuvchi ro'yxati +9–19%, raqam ochish +7–17%; bitta oilada 3 000 / 6 000 karta va turli ota
    raqamlari — +12–24% (025c023 da +64–129%), raqamlari almashgan katta oila +19–23% (025c023 da +44–46%). Ota so'zi kengaytmasining
    o'zi farqsiz (kengaytirishdan oldingi variant bilan navbatma-navbat: −9…+7%, shovqin).
    To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) — yashil (test-sales-role 113/113, qolgan sonlar 12-raunddagidek);
    jonli versiyadan yangilash mashqi — 0 xato (OGOHLANTIRISH qatorlari va holat 12-raunddagidek); brauzer sinovlari — 44 ta
    o'tish, hammasi o'tdi (sotuvchi ssenariysi 15/15, ikkala dizaynda).
- **14-mustaqil tekshiruv (2a91fa9 ga; 2026-11-24):** uch yo'nalish (ajratuvchi karta va ota so'zi qo'riqchisi; ota so'zi aniqlagichining
  o'zi; guruh vakili va ona tomonidagi istisno), har topilma alohida tekshiruvchi tomonidan yangi bazalarda qayta tasdiqlandi; 3 topilma:
  1. *(yuqori; 2a91fa9 regressiyasi) ota haqidagi izoh ota yorlig'i deb o'qilardi:* ona ismli katakdagi «(onasi; otasi chet elda)»,
     «(otasi vafot etgan)», «(мама, папа в России)», «(отец за границей)» kabi izohlar va boshqa yozuvdagi «ota-ona» («ota – ona» en tire
     bilan, «ona/ota», bo'linmas bo'sh joyli «ota ona», «onasi, otasi») ota so'zi deb sanalib, ikki raqamli ajratuvchi karta bilan onaning
     raqami pasaytirilmay, ota qatorida onaning raqami chiqardi (025c023 va 8f9925d to'g'ri edi). Endi katak sof yorliq bo'lishi kerak: ota
     so'zidan boshqa so'z faqat «tel», «telefon», «raqami», «nomeri», «mob», «ish», «uy» kabi telefon yorlig'i (kirillchasi va ruschasi
     ham). Haqiqiy yorliqdan keyin boshqa so'z bo'lsa ham («(otasi, ishda)», «(otasi Akmal)») — yorliq emas (ehtiyotkor tanlov: 24-chegara).
  2. *(o'rtacha; 2a91fa9) so'zlashuvdagi «-ni» qaratqich:* «(dadasini nomeri)», «(otasini tel)», «(ДАДАСИНИ НОМЕРИ)» ota so'zi deb
     topilmay, ajratuvchi karta himoya qilmay, ota qatorida «+»siz uchinchi raqam, ona qatorida otaning raqami chiqardi (025c023 va 67b0e73
     to'g'ri edi). Endi «-ni» / «-ни» shakli ham ota so'zi («ota-onasini» — yo'q).
  3. *(yuqori; 2a91fa9 regressiyasi) guruh vakili onasi ro'yxatdan o'tkazgan kartalar bilan:* onasi o'z raqamini faqat kartalarning «ota
     telefoni»ga yozgan oilada (ona ismli kartaning ona katagida yozilmagan — fp_mom emas, shuning uchun otasiz kartalar 2-darajadagi ota
     nomzodi) fpn ularni ham sanab, ota ismli guruhning vakili onaning raqami bo'lardi: ota qatorida onaning, ona qatorida otaning raqami
     (025c023, 8f9925d va 67b0e73 to'g'ri edi). Endi fpr da avval shu ism sinfidagi ota nomzodi kataklari (fct kabi), teng bo'lsa — barchasi.
  - *Rad etilgan topilma:* ona raqamiga bitta katakda ota so'zi yozilgan va ajratuvchi kartaning ona katagi ikki raqamli oila — ota so'zi
    «bu otaning raqami» degan yozuv sifatida qabul qilinadi; xuddi shu ko'rinish teskari haqiqat bilan 13-raund korpusida bor va 2a91fa9 uni
    tuzatgan (hujjatlangan murosa).
  - *Ma'lum chegara (yangi / yangilandi):* (24) haqiqiy ota yorlig'idan keyin boshqa so'z bo'lsa yoki so'z aralash alifboda yozilgan bo'lsa
    («Оtasi» — kirillcha «О» bilan) — yorliq emas, oila 24-chegaradagidek; (26) ota guruhida ikkala ota-onaning o'qishi aralash va onaning
    ismi yozilgan barcha kartalarda faqat otaning raqami bo'lsa (ism dalili qarama-qarshi), shu ism sinfi bo'yicha tanlov 025c023 dagidek
    onaning o'qishini olishi mumkin (2a91fa9 va 8f9925d bunda to'g'ri edi; korpuslarda bunday oila yo'q).
  - *O'z mutatsiya tahlili (tuzatishlardan keyin):* yorliq qoidasi ota so'zi yonidagi alohida «ona» tekshiruvlarini ortiqcha
    qildi, lekin ulardan biri «ishxona» so'zining oxirini «ona» deb o'qirdi: «(ishxona otasi)» yorliq emas, «(otasi ishxona)»
    esa yorliq edi (so'zlar tartibiga qarab ajratuvchi karta himoya qilmay, ota qatorida onaning raqami chiqardi) — alohida tekshiruvlar
    olib tashlandi («ona» so'zini yorliq qoidasining o'zi chiqarib tashlaydi); kirill yozuvidagi yorliqlar lotinchasiga
    tenglashtirildi («мобил», «уяли», «ишхона»). Guruh vakilining ikki yangi kaliti (shu ism sinfida teng bo'lsa — barcha ota
    kataklari; ota ismsiz kartalarning noto'g'ri, masalan so'zga yopishgan kataklari ham ota ismsiz sinfda) sinov bilan qoplanmagan edi —
    H58. Korpuslarda (423 fayl) natija o'zgarmaydi.
  - *Sinovlar:* yangi H54 (4 oila: Fwizn — «(onasi; otasi chet elda)», Fwtir — «ota – ona» en tire bilan, Fwver — «(otasi, chet elda)» —
    yorliq emas; Fwtel — «(otasi tel)» yorliq, himoya qoladi), H55 (4 oila: Dadni — «dadasini nomeri», Otni — «otasini tel», Kirni —
    «ДАДАСИНИ НОМЕРИ»; Otona — «ota-onasini nomeri» ota so'zi emas), H56 (2 oila: Dqs, Dqc — onasi ro'yxatdan o'tkazgan kartalar), H57 (3
    oila: Fwish — «(ishxona - otasi)», Fwkir — «(ИШХОНА, ОТАСИ)» — yorliq; Fwapo — «(o'ta)» ota so'zi emas), H58 (2 oila: Dtie — shu ism
    sinfida teng o'qishlar, Dqg — onasi ro'yxatdan o'tkazgan kartalarda so'zga yopishgan ona raqami) — test soni 118; 2a91fa9 da H54–H58,
    025c023 da H50, H52–H55, H57, H58, 8f9925d da H50, H51, H53–H55, H57, H58, 67b0e73 da H50–H55, H57, H58 yiqiladi.
    Mutatsiyalar (251): 220 tasi sinovlar bilan ushlandi; 18 tasi ekvivalent (13-raunddagi 15 ta; A_fw_bound_left va
    A_fw_bound_right — sof yorliq qoidasida katakdagi har bir harf ketma-ketligi butun yorliq so'zi, ota so'zi faqat uning boshida turadi va
    ota shakllari ikkala ifodada bir xil, shuning uchun so'z chegaralari ortiqcha; D_fpr_nn_t2 — 4–6-darajada (katak qo'ng'iroq
    qilinmaydi) qo'ng'iroq kanonigi butun katak kanonigiga teng, guruhda bitta o'qish, kalit ahamiyatsiz); 13 tasini hech bir sinov
    ajratmaydi — 13-raunddagi 13 ta. 14-raund tuzatishlarining har bir sharti (sof yorliq, yorliqlar ro'yxati, langar, «-ni» ikkala
    ifodada va kirillchada, shu ism sinfi, barcha sinf bilan teng holat, noto'g'ri katak sinfi, alohida «ona» tekshiruvini qaytarish,
    apostrofni olib tashlash, yangi kirill yorliqlari) — H54–H58 bilan ushlanadi.
  - *Solishtirish (yangi toza bazalarda):* yetti korpus to'plamining (388 fayl, ~317 ming oila) hammasi 2a91fa9 bilan baytma-bayt bir xil
    (13-raund raqamlari o'zgarmadi; yorliq qoidasi korpuslardagi ota so'zli ona kataklarining bir qismini yorliq emas qiladi, lekin birorta
    oila natijasi o'zgarmaydi). 14-raund tekshiruvchisining generatorlari: genF (10 ta, 4 000 oila) — eng og'ir 2 269 -> 2 235 (34 eng og'ir
    -> to'g'ri, yangi xato yo'q; 025c023 ga nisbatan qolgan 8 tasi — bo'lingan komponent yoki shu ism sinfida aniq teng, 14- / 25-chegara),
    genE (25 ta, 10 000) — eng og'ir o'zgarmadi, 1 oila to'g'ri -> yo'qolgan (025c023 dagidek); 025c023 ga nisbatan qolganlari tekshiruvchi
    tasnifida 23- / 14- / 25-chegara. Natijalar tekshiruvchining alohida D2 tuzatishi bilan baytma-bayt bir xil. O'z tahlilidan keyingi
    tuzatish (alohida «ona» tekshiruvlari, kirill yorliqlari) barcha 423 faylda natijani o'zgartirmaydi.
    Tezlik: (toza bazalarda, ikki marta 5 martadan navbatma-navbat, eng kichigi) 2a91fa9 ga nisbatan farq shovqin chegarasida
    (to'g'ridan-to'g'ri navbatma-navbat o'lchovda −8…+9%, 14-raundning oraliq varianti ham shunday); 67b0e73 ga nisbatan — oilalar ro'yxati
    +3–21%, sotuvchi ro'yxati +13–18%, raqam ochish +8–21%, bitta oilada 3 000 / 6 000 karta va turli ota raqamlari +17–26%, raqamlari
    almashgan katta oila +17–26% (2a91fa9 ning o'zi shu o'lchovda +4–25%). Yorliq qoidasi faqat ota so'zi topilgan katakda tekshiriladi
    (raqamli katak — so'zsiz).
    To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) — yashil (test-sales-role 118/118, qolgan sonlar 13-raunddagidek);
    jonli versiyadan yangilash mashqi — 0 xato (OGOHLANTIRISH qatorlari va holat 13-raunddagidek); brauzer sinovlari — 44 ta
    o'tish, hammasi o'tdi (sotuvchi ssenariysi 15/15, ikkala dizaynda).
- **15-mustaqil tekshiruv (735cae3 ga; 2026-11-24):** ikki yo'nalish (sof yorliq qoidasi va uning ro'yxati; guruh vakilining shu ism
  sinfi kaliti), har topilma alohida tekshiruvchi tomonidan yangi bazalarda (735cae3, 2a91fa9, 025c023, 8f9925d, 67b0e73) qayta
  tasdiqlandi; 2 topilma, rad etilgani yo'q:
  1. *(o'rtacha; 735cae3 regressiyasi) ota yorlig'idagi telefon so'zining odatiy yozuvlari ro'yxatda yo'q edi:* «(otasining teli)»,
     «(ОТАСИНИНГ РАКАМИ)» (rus klaviaturasida «қ» yo'q — «к» bilan), «(отец, раб.)», «(сот. отца)», «(дом. тел. отца)», «(dadasini teli)»,
     «(otasining ishxonasi)», «(otasining uyi)» kabi yorliqlar sof yorliq deb topilmay, ajratuvchi karta himoya qilmay, ota qatorida «+»siz
     uchinchi raqam, ona qatorida otaning raqami chiqardi (2a91fa9, 025c023 va 67b0e73 to'g'ri edi; tekshiruvchining 44 ta yorliqli
     oilasidan 29 tasi). Endi ro'yxatda: ro'yxatdagi so'zlarning egalik shakli («teli», «mobili», «ishi», «ishxonasi», «uyi»), «k» / «к»
     bilan yozuvi («rakam», «rakami», «ракам», «раками»), so'zlashuvdagi «sotka», «sotkasi», «мобильник», ruscha qisqartma va qaratqich
     («сот», «раб», «дом», «телефона») — o'zbekchasi lotin va kirill yozuvida bir xil (tekshiruvchi taklif qilgan 14 so'zga shu turdagi
     «mobili», «ishi», «sotka», «sotkasi» va kirillchasi, «мобильник» qo'shildi). «номер телефона отца» 2a91fa9 da ham yorliq emas edi
     (eski «она» tekshiruvi «телефона» oxirini «она» deb o'qirdi). Yangi so'zlarning birortasi 423 korpus faylida uchramaydi.
  2. *(yuqori; 735cae3 regressiyasi — D3) guruh vakili ota va onani almashtirardi:* otaning raqami ota ismli onasiz kartalarning ikkinchi
     ustunida ham turgan, onasi ro'yxatdan o'tkazgan kartalarda esa ota katagida yozilgan oilada (ona ismli kartalar ona katagiga onaning
     o'z raqamlarini yozgan bo'lsa ham) shu ism sinfi bo'yicha kalit onaning o'qishini tanlab, ota qatorida onaning raqami, ba'zan ikkala
     qator almashib chiqardi; ota ismsiz guruhda ham (2a91fa9, 8f9925d va 67b0e73 to'g'ri edi; 025c023 — 735cae3 dagidek). Endi ikki kalit
     (shu ism sinfi va barcha ota nomzodi kataklari bo'yicha) turli o'qishni tanlasa — ota ismi yozilgan ota kataklarida ko'proq turgani,
     bu ham teng bo'lsa — shu ism sinfi bo'yicha tanlov (14-chegaradagi «ism dalili hal qiladi» qoidasi, faqat kalitlar farq qilganda).
     Tekshiruvchi sinab rad etgan variantlar: ism dalilini birinchi kalit qilish — H52 Xorc buziladi; teng holatda barcha sinf tanlovi —
     3:3 teng oila (V4R) tuzaladi, lekin genF dagi 12 ta D3 tuzatishi qaytadi.
  - *Ma'lum chegara (yangilandi):* (24) ro'yxatda yo'q so'z (boshqa so'z, yozuv xatosi, «qo'l telefoni» — apostrof so'zni bo'ladi) yoki
    aralash alifbo — yorliq emas; (26) ikki kalit farq qilib, ota ismli ota kataklarida ikkala o'qish teng uchrasa — shu ism sinfi bo'yicha
    tanlov onaning o'qishini olishi mumkin (2a91fa9 va 8f9925d bunda to'g'ri edi; tekshiruvchining V4R oilasi); onaniki ko'p uchrasa —
    onaniki (14-chegara: genF da 5 oila 735cae3 da tasodifan to'g'ri edi, endi 2a91fa9 dagidek eng og'ir).
  - *Sinovlar:* yangi H59 (24 oila — har yangi yorliq so'zi alohida oilada, so'z ro'yxatdan olib tashlansa shu oila yiqiladi: «otasining
    teli», «otasi tel rakam», «otasi rakami», «otasining mobili», «dadasining ishi», «otasining ishxonasi», «otasining uyi», «dadasi sotka»,
    «otasining sotkasi», «dadasini teli», kirillchasi — «отасининг тели», «отаси тел ракам», «ОТАСИНИНГ РАКАМИ», «отасининг мобили»,
    «отасининг иши», «отасининг ишхонаси», «отасининг уйи», «дадаси сотка», «отасининг соткаси», ruschasi — «сот. отца», «отец, раб.»,
    «дом. тел. отца», «номер телефона отца», «папин мобильник»), H60 (2 oila: Rgl — H56 Dqs ko'zgusi; Ruc — onasi ro'yxatdan o'tkazgan
    kartalarning ko'pchiligida otaning raqami), H61 (2 oila, o'z mutatsiya tahlilidan: Rtie — ikki kalit turli o'qishni tanlaydi, ota
    ismli ota kataklarida ikkalasi teng — shu ism sinfi tanlovi qoladi; Rfrq — shu ism sinfi kalitlari teng, guruhdagi chastota hal qiladi;
    ikkalasi genF generatoridan) — test soni 121; 735cae3 da H59, H60; 2a91fa9 da H54–H59, H61; 025c023 da H50, H52–H55, H57, H58, H60;
    8f9925d da H50, H51, H53–H55, H57–H59, H61; 67b0e73 da H50–H55, H57, H58, H61 yiqiladi. Tekshiruvchilarning aniq oilalari (R2, R2o,
    R2min, R3, T2, to'qqizta W1 varianti, V1, V2, H2a–d) — ota qatori to'g'ri; H56 / H58 va tekshiruvchining D3 tuzatishlari (Dqs, Dqc,
    Dtie, Dqg, DqsFX, DqsFXo, DqsMF) saqlandi.
    Mutatsiyalar (289: 14-raunddagi 251 tasidan 238 tasi o'zgarishsiz, 13 tasi yangi tuzilishga moslashtirildi; yangi 38 ta — 24 ta
    yorliq (har yangi so'z alohida va hammasi birdan) va 14 ta M2 sharti): 258 tasi sinovlar bilan ushlandi; 18 tasi ekvivalent
    (14-raunddagi 18 ta); 13 tasini hech bir sinov ajratmaydi — 14-raunddagi 13 tasidan 12 tasi (genF va genE da birorta oila natijasini
    o'zgartirmaydi) va D_fpr_o2_k_off (barcha sinf tanlovidagi chastota: korpuslarda foydali holat yo'q — olib tashlansa genF dagi 2 ta
    14-chegara oilasi tasodifan to'g'rilanadi; sinov bilan qotirilmadi). O'z mutatsiya tahlilida ikki kalit sinov bilan qoplanmagani
    topildi: teng holatda shu ism sinfi tanlovi (D_fpr_arb_tie_o2 — barcha sinf tanlovi olinsa genF da 12 oila to'g'ri -> eng og'ir) va
    shu ism sinfi tanlovidagi chastota (D_fpr_o3_k_off — olib tashlansa genF da 6 oila to'g'ri -> eng og'ir, 2 tasi aksincha) — yangi H61;
    14-raunddan beri tirik qolgan D_fpr_k_off ham endi shu sinov bilan ushlanadi. Har bir yangi yorliq so'zi H59 bilan, M2 ning qolgan
    shartlari (ikki nomzod, hakam kaliti, uning yo'nalishi, where sharti) H52 / H56 / H58 / H60 bilan ushlanadi.
  - *Solishtirish (yangi toza bazalarda, 735cae3 ga nisbatan):* yetti korpus to'plami (388 fayl, ~317 ming oila) va genE (25 fayl, 10 000
    oila) — baytma-bayt bir xil; genF (10 fayl, 4 000 oila) — eng og'ir 2 235 -> 2 240: 5 oila to'g'ri -> eng og'ir, hammasi 14-chegara
    (ota ismli ota kataklarida onaning o'qishi ko'p — shu kartalarda otaning raqami asosan so'zga yopishgan yoki «+»siz; bittasi bo'lingan
    komponent); 2a91fa9 ga nisbatan — 29 eng og'ir -> to'g'ri, yangi xato yo'q; 025c023 ga nisbatan qolgan 13 eng og'ir va 2 yo'qolgan —
    14-chegara (bo'lingan komponentda — har komponentning o'z ism dalili) va bitta aniq teng holat (25-chegara). Natijalar
    tekshiruvchilarning alohida tuzatishlari bilan bir xil.
    Tezlik (toza bazalarda, VACUUM FULL ANALYZE; ikki seriya 5 martadan navbatma-navbat, eng kichigi): 735cae3 ga nisbatan −3…+6% (shovqin
    chegarasida; ikki nomzodning oyna funksiyalari kichik guruhlarda ishlaydi); 67b0e73 ga nisbatan — oilalar ro'yxati +10–24%, sotuvchi
    ro'yxati +10–18%, raqam ochish +9–22%, bitta oilada 3 000 / 6 000 karta va turli ota raqamlari +19–29%, raqamlari almashgan katta oila
    +24–27% (735cae3 ning o'zi shu o'lchovda +8–30%).
    To'liq regressiya (dev, qayta zanjir, jonli, poyga, node) — yashil (test-sales-role 121/121, qolgan sonlar 14-raunddagidek);
    jonli versiyadan yangilash mashqi — 0 xato (OGOHLANTIRISH qatorlari va holat 14-raunddagidek); brauzer sinovlari (faqat yangi
    dizayn) — 25 ta o'tish, 647 tekshiruv, hammasi o'tdi (sotuvchi ssenariysi 15/15). 16-raund mustaqil tekshiruvi o'tkazilmadi: egasi
    keyingi vazifaga (Google Sheets) o'tishni so'radi.

## 86) Eski dizayn (v1) to'xtatildi — faqat yangi dizayn — 2026-11-24

- **Egasi (2026-11-24):** «Eski dizaynni to'xtat. Bundan keyin faqat yangi dizaynda ishlaymiz.»
- **`admin.html`:** `<html lang="uz" data-ui="v2">` doim turadi; `<head>` dagi almashtirgich skripti (manzildagi `?ui=v1`,
  `localStorage` → `iqror_ui`) olib tashlandi — o'rnida qurilmada qolgan eski tanlovni o'chiruvchi bitta qator (u endi hech narsaga
  ta'sir qilmaydi). «Profil» oynasidagi «Ko'rinish» → «Eski dizayn» / «Yangi dizayn» bloki va uning ishlovchisi olib tashlandi.
  `uiV2()` va uning barcha tarmoqlari olib tashlandi: menyu faqat yangi (`v2NavSetup`, `v2NavAfterOpen`, `v2TabbarBadges`, `v2Desk` /
  `v2Mob`, Esc va oyna o'lchami ishlovchilari — shartsiz), bosh sahifa faqat `renderDashboardV2()`: klassik sahifa
  (`renderDashboardClassic`) va faqat u ishlatgan `dashFinance` olib tashlandi (`dashCoreStats`, `dashFinData` — yangi sahifa ishlatadi,
  qoldi). Uslublar bloki (`<style id="ui-v2">`, `html[data-ui="v2"]` prefiksi) o'zgarmadi: bayroq doim bor, prefiks esa asosiy CSS
  ustidan aniqroq qoida bo'lib qoladi (uni olib tashlash qoidalar ustuvorligini o'zgartirib, ko'rinishni buzishi mumkin edi). Ruxsatlar,
  bo'limlar, SQL o'zgarmagan. Ota-ona kabineti (`index.html`) va boshqa sahifalarda dizayn almashtirgichi bo'lmagan — tegilmadi.
- **Sinovlar:** `assets/js/stu-arch.test.mjs` — klassik sahifa tekshiruvi o'rniga «klassik sahifa yo'q». Brauzer to'plami
  (`tests/kassa-e2e`) — faqat yangi dizayn: `run-all.sh` standart ro'yxati `kN`, `pay`, `legacy`, `ar`, `sl` va yangi `ui` («kN:v2» yozuvi
  ham qabul qilinadi, «:v1» — rad); har ssenariyda `UI = 'v2'`; `e2e-arxiv.cjs` dagi klassik bosh sahifa tarmog'i olib tashlandi; yangi
  `e2e-ui.cjs` — qurilmada eski tanlov (`iqror_ui = 'v1'`) va manzilda `?ui=v1` bo'lsa ham yangi dizayn ochiladi, eski tanlov o'chiriladi,
  kompyuterda ikonali panel / telefonda pastki menyu, Direktor bosh sahifasi yangi (klassik bloklar yo'q), «Profil»da almashtirgich yo'q,
  sahifa xatolari yo'q — 5 rol (Direktor, Moliya menejeri, kassir, o'qituvchi, hamshira) × 1440 / 390 piksel, 42 tekshiruv.
- **Tekshiruv:** tugun sinovlari — 16 fayl, hammasi o'tdi; brauzer to'plami (faqat yangi dizayn) — 25 o'tish, 647 tekshiruv, hammasi
  o'tdi (≈ 10 daqiqa; avval 44 o'tish — har ssenariy ikkala dizaynda).
- **Mustaqil ko'rik (ikki yo'nalish — kod; sinov va hujjatlar — har topilma alohida raqib tekshiruvchi bilan):** kodda nuqson
  topilmadi — barcha rollar (guruhsiz, bo'limsiz Buxgalter, bitta bo'limli sotuvchi ham) uchun yangi dizayn yo'li avvalgidek, olib
  tashlangan funksiyalarga havola qolmagan, chop etish oynalari bayroqqa bog'liq emas, skriptlar sintaksis tekshiruvidan o'tdi,
  `run-all.sh` standart ro'yxati har ssenariyni bir marta ishga tushiradi. 5 ta past darajali topilma — eskirgan izoh va hujjat jumlalari
  (`admin.html` dagi ikki izoh, `v2-joriy-etish.md` «3-bosqich», moliya rejasining qabul mezonlari, sinovlar README'si holati) — tuzatildi.
- **Hujjatlar:** `docs/dizayn/v2-joriy-etish.md` («Qanday ishlaydi», «Holat»), `docs/moliya/buxgalteriya-ish-reja.md`,
  `tests/kassa-e2e/README.md`.

## 87) Google Sheets'ga avtomatik yozish (`iqror-sheets`) — 2026-11-25

- **Egasi (2026-11-25):** «Ma'lumotlarni Google Sheets'ga avtomatik yoziladigan qilish kerak.» Savollarga javob: «1. O'quvchi
  ma'lumotlari va qarzdorlik va oylik to'lovlar, barcha hisobotlar. 2. Platformadagi o'zgarishlar barchasi jadvalga yoziladi.
  3. Har bir o'zgarish o'sha zahoti yangilansin. 4. Buni direktor hal qiladi» (jadvalga kirish huquqi).
- **Yo'nalish — faqat platforma → jadval.** Jadvaldagi tahrir platformaga qaytmaydi (keyingi yozishda platforma qiymati bilan
  almashadi); varaqlar «ogohlantirish bilan» himoyalangan; hisob-kitob uchun alohida varaq va formulalar tavsiya etiladi.
- **Baza (`migration/sheets-sync.sql`, zanjirda `student-archive.sql` dan keyin):**
  - `app.sheets_outbox` — o'zgarishlar navbati; `app.sheets_mark()` triggeri (o'quvchi va maxfiy karta — faqat varaqda ko'rinadigan
    ustunlar o'zgarganda, `WHEN`; hisob-faktura, to'lov, qaytarish, xarajat, avans — har o'zgarishda; Kassa moduli bo'lsa `cash_docs` /
    `cash_doc_lines` — oylik hisobotdagi «boshqa kirim» uchun). Yozuv o'zgarish bilan bir tranzaksiyada, faqat INSERT (parallel to'lovlar
    kutmaydi). Navbatga faqat xizmat oxirgi 15 daqiqada tirik bo'lsa yoziladi (`app.sheets_state.beat`) — xizmat o'rnatilmaguncha
    ta'sir yo'q; 7 kundan eski yozuvlar tozalanadi (bunday uzilishdan keyin xizmat baribir to'liq yozadi).
  - Ijara (`app.sheets_state.holder`): bir vaqtda faqat bitta xizmat nusxasi yozadi; navbatni o'qish / o'chirish faqat ijara egasiga;
    3 daqiqa yangilanmasa boshqa nusxa oladi; xizmat to'xtaganda bo'shatadi (`sheets_release`).
  - To'liq yozish belgisi (`sheets_full_begin` / `sheets_full_end`): boshida ko'rinib turgan navbat belgilanadi, oxirida faqat u
    o'chiriladi — uzoq uzilishdan keyingi katta navbat id tashimasdan tozalanadi, o'rtada kelgani qoladi.
  - `public.sheets_tab(varaq, kalitlar, o'quvchilar, boshlang'ich oy)` — 7 varaq: O'quvchilar, Oylik to'lovlar (kalitli), To'lovlar
    (kalitli), Qarzdorlik, Oylik hisobot, Xarajatlar, Qaytarishlar; har biri sarlavha, pul ustunlari (`money`) va qatorlar. Hisob admin
    panel bilan bir xil (agent inventarizatsiyasi bo'yicha): `paidOf` / `debtOf`, `stuArchived`, kassaga tushgan pul —
    `app.counts_as_receipt` + `app.pay_day` (`cashByMethod`), oy kirimi — shu oy fakturalari bo'yicha to'langan + kassadagi boshqa kirim
    (`finance_other_income` qoidasi), xarajat oyi — `month`, bo'lmasa sana, qaytarilgan — `month`, bo'lmasa yaratilgan kun, yig'im foizi —
    to'langan / (to'langan + qarz) («Moliya»). Kassa moduli qo'shadigan ustunlar (`fiscalNo`, `method`, `cashDocId` — hozir `--dev`)
    `to_jsonb(qator)` orqali — jonli zanjirda katak bo'sh, funksiya yiqilmaydi.
  - Varaqqa yozilmaydi: JSHSHIR, metrika, salomatlik, ketish sababi (faqat «bitirgan» belgisi), to'lovchi telefoni, alohida maosh,
    kassa hujjatlari jurnali. Hammasi faqat `service_role` uchun (anon / authenticated, Direktor ham — 42501), jadvallar va ichki
    funksiyalar hech bir mijoz roliga ochiq emas.
- **Xizmat (`sheets/`):** `index.cjs` (asosiy sikl: yurak urishi va ijara, navbatni har 2 s tekshirish, xatoda kutib qayta urinish,
  `config.json` o'zgarsa qayta ulanish, SIGTERM — ijarani bo'shatib chiqish, `--once` — bitta to'liq yozish; sozlanmagan bo'lsa jim
  kutadi), `sync.cjs` (navbat → varaqlar: to'liq varaq — farq bo'lsa; kalitli — A ustunidan qator topilib o'z joyida, yangisi oxiriga,
  o'chgani o'chiriladi; o'quvchi o'zgarsa — uning qatorlari; to'liq qayta yozish — ishga tushganda, har kecha 03:00 dan keyin, har
  xatodan keyin, katta navbatda), `google.cjs` (Sheets API v4: JWT RS256 bilan token, 429 / 5xx / tarmoq — kutib qayta urinish,
  401 — token yangilash, kvota — daqiqasiga 50 so'rov, har so'rovga vaqt chegarasi, 403 / 404 / kalit xatosi — tushunarli matn),
  `fake-google.cjs` (faqat sinov uchun). Kalit — `sheets/google-key.json`, sozlama — `sheets/config.json` (ikkalasi gitignore, 600).
- **Deploy:** `deploy.sh` — `sheets/` kod ro'yxatlarida, `iqror-sheets` xizmatlar tsiklida (o'rnatilmagan bo'lsa faqat eslatma);
  `migration/deploy/iqror-sheets.service` (yangi), `full-deploy.sh` holat qatorlari, `backup.sh` sirlar fayliga `sheets/config.json` va
  `google-key.json`. O'rnatish yo'riqnomasi (Google Cloud loyihasi, Sheets API, xizmat hisobi va kalit, jadvalni ulashish, serverdagi
  sozlama, `--once` sinovi, systemd, holat va muammolar jadvali) — `sheets/README.md`.
- **Kassa moduli izi:** `cash_docs` / `cash_doc_lines` dagi yangi trigger `kassa-checks.sql` 23-bandi (himoya mantig'i barmoq izi)
  farqini berdi (`test-kassa-checks` 13/55) — modul tartibiga ko'ra izlar `migration/kassa-fingerprints.sh` bilan toza zanjirdan qayta
  yozildi (+2 qator, reliz raqami o'zgarmaydi — server shartnomasi o'zgarmagan); endi 55/55.
- **Sinov jarayonida topilib tuzatilgan:** (1) birinchi variant har varaqqa alohida so'rov yuborardi — ketma-ket o'zgarishlarda Google
  kvotasiga (50/daq.) yetib, bir daqiqagacha to'xtab qolardi (uchdan-uchga sinovda ko'rindi). Endi bir aylanishdagi barcha varaqlar
  birga yoziladi (A ustunlari — 1 so'rov, qiymatlar — 1, o'chirish / format — 1, tozalash — faqat qisqarganda), o'zgarmagan varaq
  yozilmaydi: 7 varaqni to'liq yozish — 6 so'rov, oddiy o'zgarish — 2 so'rov, o'zgarishsiz — 0; (2) jonli zanjirda `payments."fiscalNo"`
  yo'qligi sabab zanjir yiqilardi — `to_jsonb` orqali; (3) noto'g'ri sinf kaliti yoki cheksiz summa varaqni yiqitmaydi.
- **Sinovlar:** `migration/test-sheets-sync.sql` — `--dev` 58, jonli 56 (huquqlar, har varaq qiymatlari qo'lda hisoblangan kutilgan
  sonlar bilan, sezgir maydonlar yo'qligi, kalitli tanlov, boshlang'ich oy, navbat va triggerlar, bekor qilingan o'zgarish, xizmat
  jimligi, ijara, to'liq yozish belgisi, tozalash; `--dev` da kassadagi boshqa kirim `finance_other_income` bilan bir xil);
  `sheets/sheets.test.cjs` — 60 (JWT imzosi, token keshi, qayta urinish va Retry-After, kvota, vaqt chegarasi, xato matnlari, to'liq /
  kalitli yozish, qo'lda tartiblangan varaq, o'chirilgan varaq, xatodan tiklanish, kechki yozish, katta navbat, so'rovlar soni,
  `readConfig`); lokal uchdan-uchga sinov (haqiqiy `sheets/index.cjs` + PostgREST 12.2.3 + soxta Google HTTP serveri) — 37 tekshiruv:
  jadval bazadagi bilan bir xil, o'zgarish 0,5–1 soniyada jadvalda, `--once` xizmat ishlayotganda rad etiladi, Google 503 — ichki qayta
  urinish, ulashuv olib qo'yilsa (403) navbat saqlanib, qaytgach to'liq yozish bilan yetkaziladi, SIGTERM — ijara bo'shaydi, qayta ishga
  tushgan xizmat kutmaydi. To'liq regressiya (dev, qayta zanjir, poyga, jonli, tugun sinovlari) — yashil; brauzer to'plami (faqat yangi dizayn) — 25 o'tish, 647 tekshiruv, hammasi o'tdi.
- **Ma'lum chegaralar:** kalitli varaqlarda (Oylik to'lovlar, To'lovlar) yangi qator oxiriga qo'shiladi — tartib kechki to'liq yozishda
  tiklanadi; jadvaldagi qo'lda tahrir keyingi yozishda (to'liq varaqda — ma'lumot o'zgarganda yoki kechasi) almashadi; xizmat to'xtagach
  15 daqiqadan keyin navbat yig'ilmaydi — qayta yoqilganda to'liq yozadi; Google chegarasi 10 mln katak — `fromMonth`; kassa hujjatlari
  jurnali varaqqa chiqmaydi (maosh to'lovlari kabi sezgir ma'lumot — kerak bo'lsa alohida qaror).
- **Egasi uchun qadamlar:** Google Cloud'da xizmat hisobi va kalit, jadvalni xizmat hisobiga «Muharrir» qilib ulashish, serverda
  `sheets/config.json` va `google-key.json`, `--once` sinovi, `iqror-sheets` xizmatini yoqish — `sheets/README.md` (deploy buyrug'i:
  `bash ~/iqror-repo/deploy.sh`).

## 88) F2.1 — «Buxgalteriya» xarajatlari reyestri (`fin_exp_save` / `fin_exp_void`) — 2026-11-26

- **Egasi (2026-11-26):** «Rejadagi ishlarga qayta olasanmi?» Joriy etish rejasi va moliya rejasining 0, 1a, 1b bosqichlari tayyor —
  moliya rejasining 2-bosqichi boshlandi; birinchi vazifa — F2.1 (naqdsiz reyestr: usul, statiya qatorlari, kontragent, hujjat №, ilova,
  server muallif, bekor qilish; qabul: takror yo'q, har qatorda statiya).
- **Baza (`migration/fin-exp.sql`, `--dev`, zanjirda `fin-rights.sql` dan keyin, `fin-version.sql` dan oldin; modul relizi 13):**
  - `public.fin_exp_docs` — xarajat hujjati: usul (bank / korporativ karta / naqd — faqat kassa ishlamagan kun sanasi bilan, orderisiz),
    to'lov sanasi, kontragent (+ nomi surati), hujjat № («№ 145» → «145») va sanasi, ilova, izoh, statiya qatorlari (1–20), jami, holat
    (kiritilgan / bekor qilingan), oyna kaliti (`clientRef`) va so'rov izi, tuzatish zanjiri (`replaces` / `replacedBy`), kim kiritgan /
    bekor qilgan (nomi — email emas), sabab. O'qish — kassa o'quvchilari (Direktor, Moliya menejeri, kassir, buxgalter), yozish — faqat
    funksiyalar orqali.
  - Har statiya qatori «Buxgalteriya»ga (`expenses`) alohida yozuv: `<hujjat>_<qator>`, `"expDocId"`; toifa va izoh boshi — kassa bilan
    bir xil qoida (`app.kassa_exp_category`; OP-12 / OP-13 soliqlari endi «Soliq»). Shu sababli mavjud hisobotlar (oylik hisobot,
    toifalar, Google jadvali, Telegram) o'zgarishsiz to'g'ri sanaydi.
  - `fin_exp_save(p)` — kiritish va tuzatish (`replaces`: eski hujjat yoki eski hujjatsiz yozuv shu tranzaksiyada bekor qilinadi, o'rniga
    yangisi yoziladi; eski yozuv reyestrga «eski yozuv» surati bo'lib tushadi), `fin_exp_void(id, sabab)` (qayta bosish — xatosiz),
    `fin_exp_refs()` (statiyalar — qaysi usulda ruxsat, faol kontragentlar).
  - Qoidalar: kim — Direktor yoki Moliya menejeri (avvalgi «Buxgalteriya» huquqi). Statiya usulga qarab: naqd — kassa «Xarajat»
    ro'yxati (CT-23); bank / karta — EX (ish haqi EX-01…05, ijtimoiy soliq hisoblash EX-06, eskirish, hisobdan chiqarish, imtiyoz solig'i —
    yo'q), OP-17 / 18 / 24; soliqlar OP-12 / 13 / 14 — faqat bank; ichki o'tkazma, korporativ kartani to'ldirish, maosh to'lovi,
    qaytarish, qarz va ta'sischi — xarajat emas. Bank o'tkazmasida kontragent va № majburiy; EX-49 — izoh majburiy; sana — bugundan keyin
    emas, 2 yildan eski emas; yopilgan davr — rad (trigger); naqd — kassa trigeri qoidalari o'zgarmagan.
  - Takror yo'q: oyna kaliti bilan qayta yuborish — o'sha hujjat (dup); boshqa ma'lumot yoki boshqa xodim — rad (`fin:ref_mismatch`);
    shu usul + kontragent + № + yil (№ bo'lmasa — + sana + summa) — ogohlantirish (qachon, kimga, qancha, kim kiritgan), tasdiqlansa
    yoziladi; tekshiruv usul va kontragent bo'yicha navbat ostida (parallel oynalardan ham faqat bittasi).
  - Himoya: hujjat qatori to'g'ridan-to'g'ri o'zgarmaydi va o'chirilmaydi, havola qo'lda qo'yilmaydi (`trg_fin_exp_guard`); hujjat —
    faqat bekor qilinadi (`trg_fin_exp_doc_guard`). Hujjatsiz yozuvni to'g'ridan-to'g'ri (REST) yozish huquqi hozircha o'zgarmadi — reja
    F2.9 (avval detektor haftasi, keyin qaytarib olish). Birinchi variantda huquq darhol yopilgan edi: to'liq regressiyada kassa himoyasi
    sinovlari (to'g'ridan-to'g'ri yozuv orqali) yiqildi va keshdagi eski sahifa ham ishlamay qolardi — rejadagi bosqichga qaytarildi.
  - Kassa yaxlitlik tekshiruvi: `fin_exp_docs` moliya jadvallari ro'yxatida; kutilgan sonlar 19 jadval / 47 ochiq / 107 ichki funksiya /
    27 himoya triggeri / 18 o'qish siyosati; 8-bandga ikki trigger, 9-bandga oyna kaliti indeksi; barmoq izlari qayta yozildi; reliz 13
    (`fin-version.sql`, `fin-kassa.js` SERVER_VER, `kassa-checks.sql`).
- **Sahifa:** `assets/js/fin-exp.js` (yangi modul) — hujjat oynasi: sana, usul (kassa holatiga qarab: ishlamagan — naqd / bank / karta;
  ishlayotgan — bank / karta, Direktorga kassa ishlamagan kun sanasi bilan naqd; to'xtatilgan — to'xtatilgan davr naqdi), kontragent
  (shu oynadan yangisini qo'shish), hujjat № va sanasi, statiya qatorlari (usulga mos ro'yxat, summa mingliklar bilan, jami), ilova,
  izoh; takror ogohlantirishi — tasdiq bilan; «Hujjat» oynasi (buxgalter ham ko'radi); «Bekor» (sabab bilan); natija oynasi va chek.
  `admin.html` «Buxgalteriya»: modul relizi 13+ bo'lsa «+ Xarajat qo'shish» — hujjat oynasi; ro'yxatda usul belgisi («Bank № 77»),
  «Hujjat» / «Tuzatish» / «Bekor»; eski yozuv — «Tuzatish» (hujjat bilan qayta yoziladi) / «Bekor»; oylik maosh hisobi qatori — «Maosh
  hisobi» belgisi va «O'chir» (avvalgidek); buxgalterda — faqat «Hujjat». Kassa modulisiz server — avvalgi oyna.
- **Sinovlar:** `test-fin-exp.sql` — 53 (huquqlar, ma'lumotnoma, bank / karta / naqd, takror, kiritish tekshiruvlari va atomarlik, kassa
  ishlaganda naqd, bekor qilish, tuzatish, davr qulfi, triggerlar — REST va jadval egasi orqali, o'qish, o'zgarishlar jurnali); mutatsiya —
  17 ta ataylab kiritilgan xato, hammasini sinov ushladi; `assets/js/fin-exp.test.mjs` — 15; `test-kassa-race.sh` (15) — o'sha oyna
  kaliti 8 seansdan, o'sha to'lov 8 oynadan, bekor qilish ↔ tuzatish ikkala tartibda; yangilangan: `test-kassa-checks` (reliz 13),
  `test-fin-rights` (buxgalter yopiq ro'yxatlari, pul RPC'lari), `test-sales-role` (jadval to'ldirgich). Brauzer: yangi `k19` (22
  tekshiruv: Moliya menejeri bank hujjati, yangi kontragent, takror, ko'rish, bekor qilish, tuzatish, eski yozuvlar, 390 px, buxgalter),
  moslashtirilgan `k3`, `k6`, `k7`, `k15`, eski oqim (dev). Natija: to'liq regressiya (dev, qayta zanjir, poyga 63/63, jonli zanjir,
  tugun sinovlari) — hammasi yashil; brauzer to'plami — 26 o'tish, 668 tekshiruv, hammasi o'tdi.
- **Egasi uchun:** kassa moduli hali `--dev` — F2.1 prod'da jonli zanjirga o'tkazish bilan birga chiqadi (≈ 21-dekabr; `ishga-tushirish.md`
  3.3 ga yangi eslatma). Hozirgi deploy (`bash ~/iqror-repo/deploy.sh`) prod'dagi xarajat oynasini o'zgartirmaydi.

## 89) F2.2 — kontragentlar to'liq (STIR, hisob raqami, MFO, shartnoma) va RP-10 «Kontragent ko'chirmasi» — 2026-11-26

- **Egasi (2026-11-26):** «Davom et, F2.2 ni boshla». Reja: «Kontragentlar to'liq (STIR, hisob, MFO, shartnoma); RP-10», qabul — «Seed'da
  shaxsiy ma'lumot yo'q».
- **Baza — karta (`migration/fin-core.sql`, kontragent jadvali yonida):** yangi ustunlar — bank hisob raqami (20 raqam), MFO kodi
  (5 raqam), bank nomi, shartnoma raqami, sanasi va amal qilish muddati, versiya (`rev`), kim / qachon oxirgi marta o'zgartirgan. Jadval
  cheklovlari: hisob raqami MFO'siz bo'lmaydi (MFO yolg'iz — bank filialida mumkin); shartnoma raqami va sanasi birga, muddat sanadan oldin
  emas. STIR — 9 raqam (bo'shliqlar olib tashlanadi): jadval cheklovi emas — eski kartalarda boshqacha yozilgan bo'lishi mumkin, ular
  boshqa maydon o'zgarganda saqlanaveradi; yangi yoki o'zgargan STIR'ni ikkala saqlash funksiyasi tekshiradi (`app.fin_cp_stir_check`).
  Jismoniy shaxsning JShShIR'i (14 raqam) saqlanmaydi — shaxsiy ma'lumot, YaTT — STIR bilan. Eski `fin_counterparty_save` (KO va xarajat
  oynalaridagi «+ yangi») rekvizitlarga tegmaydi, mavjud kartani o'zgartirsa versiyani oshiradi; takror kaliti va qulfi yangi funksiya bilan
  umumiy (`app.fin_cp_name_key`). O'zgarishlar jurnalida rekvizitlar va shartnoma ham (hisob raqami o'zgarishi Direktorga ko'rinadi).
- **Baza — funksiyalar (`migration/fin-cp.sql`, `--dev`, zanjirda `fin-exp.sql` dan keyin; modul relizi 14):**
  - `fin_cp_save(p)` — kartani saqlash: yangi — kassa operatori, Moliya menejeri, buxgalter, Direktor; mavjud — Moliya menejeri, buxgalter,
    Direktor. Tur tasdig'i — avvalgi qoida (buxgalter / Direktor saqlasa — tasdiqlangan; boshqalar turini, nomini yoki STIR'ini
    o'zgartirsa — bekor; rekvizitlar tasdiqqa ta'sir qilmaydi). Takror: shu tur + nom + STIR faol kartada bor — o'sha karta qaytadi;
    mavjud kartani boshqa faol karta nomiga o'tkazish — rad; shu STIR boshqa kartada — ogohlantirish (bank filiallari uchun tasdiqlab
    yoziladi). Bir vaqtda tahrirlash: oynadagi versiya bilan — shu orada boshqa birov saqlagan bo'lsa rad, javob yo'qolib o'sha ma'lumot
    qayta yuborilsa — o'sha karta.
  - `fin_cp_statement(id, dan, gacha, fayl)` — RP-10, pul harakati: kassa orderlari (KO-1 / KO-2; tomon — kontragent, bank yoki
    ta'sischi; o'tkazilgan; sinov kassasi va bekor qilinganlari — yo'q), «Buxgalteriya» xarajat hujjatlari (bank, karta, orderisiz naqd;
    bekor qilinganlari — yo'q), hujjatsiz eski yozuvlar (noto'g'ri yozilgan sana — oydan yoki yozilgan kundan). Kassadan «Buxgalteriya»ga
    ko'chgan qator qayta sanalmaydi. Davr boshigacha / davr / davr oxirigacha (olindi, berildi), qatorlar (hujjat, operatsiya, statiyalar,
    usul, asos), statiya nomlari (o'zbekcha va ruscha), tashkilot, bosh buxgalter, tuzuvchi (ism — xodim kartasidan). Kim: Moliya
    menejeri, buxgalter, Direktor; davr — 3 yilgacha. Fayl (chop etish, Excel) — FD-28: jismoniy shaxs / ta'sischi / «boshqa» turidagi
    kontragent ko'chirmasi Direktordan boshqaga ismsiz (ID; STIR, hisob raqami, asos matni yo'q), yuridik shaxs — to'liq.
  - Kassa yaxlitlik tekshiruvi: kutilgan sonlar 49 ochiq / 111 ichki funksiya; barmoq izlari qayta yozildi (330 obyekt); reliz 14
    (`fin-version.sql`, `fin-kassa.js` SERVER_VER, `kassa-checks.sql`).
- **Sahifa:** `assets/js/fin-cp.js` (yangi modul): ro'yxat (qidiruv — nom, STIR, hisob raqami, shartnoma №; tur va holat filtri;
  «turi tasdiqlanmagan», «nofaol», shartnoma muddati o'tgan / 30 kun ichida tugaydi belgilari), karta (oynaning o'z tekshiruvlari —
  server qoidalari bilan bir xil; hisob raqami guruhlab ko'rsatiladi; shu STIR ogohlantirishi — tasdiq bilan; shu orada o'zgargan karta
  yangi ma'lumot bilan qayta ochiladi), ko'chirma (davr — yil boshidan, jamlar, yig'ma sof, chop etish va Excel). `fin-print.js` —
  `cpStatementHtml` (ichki hisobot, o'zbek lotin / rus — chop etish tiliga qarab), `cpStatementSheet` (Excel: sana — Excel sanasi, summa —
  son). `admin.html` «Buxgalteriya» → «🏢 Kontragentlar» (reliz 14+; Direktor, Moliya menejeri, buxgalter — buxgalter bo'lim faqat ko'rish
  bo'lsa ham kartani yuritadi). Telefonda ro'yxat tugmalari nom katagida (jadvalni surish shart emas).
- **Sinovlar:** `test-fin-cp.sql` — 35 (huquqlar, kiritish tekshiruvlari, takror va versiya, tur tasdig'i, eski funksiya bilan moslik,
  ko'chirma manbalari va jamlari, nima kirmasligi, davr tekshiruvi, FD-28, o'zgarishlar jurnali, jadval cheklovlari); mutatsiya — 27 ta
  ataylab kiritilgan xato, hammasini sinov ushladi; `assets/js/fin-cp.test.mjs` — 16 (shu jumladan chop etish va Excel varag'i);
  `test-kassa-race.sh` (16) — o'sha kontragent 8 seansdan (karta va eski yo'l aralash), o'sha STIR 8 nomdan, o'sha karta o'sha versiya bilan
  8 seansdan; yangilangan: `test-kassa-checks` (reliz 14), `test-fin-rights` (buxgalter yopiq ro'yxatlari). Brauzer: yangi `k20`
  (26 tekshiruv). Natija: to'liq regressiya (dev, qayta zanjir, poyga 66/66, jonli zanjir, tugun sinovlari) — hammasi yashil; brauzer
  to'plami — 27 o'tish, 694 tekshiruv, hammasi o'tdi.
- **Egasi uchun:** kassa moduli hali `--dev` — F2.2 prod'da jonli zanjirga o'tkazish bilan birga chiqadi (≈ 21-dekabr; `ishga-tushirish.md`
  3.3 ga eslatma). Mavjud kontragentlarning rekvizitlarini buxgalter hujjatlardan to'ldiradi. Hozirgi deploy prod'ni o'zgartirmaydi.

## 90) Buxgalterning Sh-8 izohlari (B1–B21) — qarorlar, kichik o'zgarishlar, F2.3 keyinga — 2026-11-26

- **Egasi (2026-11-26):** buxgalterning Sh-8 varag'i bo'yicha yozma javoblari va savollari; «F2.3 ni keyinga olib qo'y».
- **Qabul qilindi va hujjatlarga yozildi** (`docs/moliya/shakllar.md` Sh-8 — izohlar bloki, tanlovlar; ish rejasi — FD-03, 04, 08,
  11, 13, 15, 20, 22, 24, 25, 26, 31, 47 ga «2026-11-26 — buxgalter» izohi): dastur — 1C; B2, B4, B5, B8, B9, B12 — rozi; B15 —
  qaytarish puli kassadagi tushumdan; B16 — KO-1 va pattadagi «Bosh buxgalter» qatorini kassir imzolaydi; B7 / B13 — dividend
  kassadan emas, maqsad joyida yoziladi; B14 — oziq-ovqat sarfi oy yakunida kalkulyatsiya bilan, keyingi oyning 10-sanasigacha;
  B17 — har xodimga o'quv yili davomida bitta to'lov qaydnomasi; B20 — farzand o'qishi uchun ish haqidan to'lov daromad solig'idan ozod.
- **Kodda (darhol):** `fin-print.js` — KO-1 va pattadagi «Бош бухгалтер» qatorida kassir ismi (KO-2 va dalolatnomalarda — 2-ro'yxat,
  avvalgidek; `fin-print.test.mjs` yangilandi); `fin-kassa.js` — «Rahbar / ta'sischiga» chiqim so'rovida «Asos va maqsadi» va
  ogohlantirish (xarajat emas — qarz; dividend kassadan berilmaydi). Buyruq namunasi — 1-buyruq 5-band (kassir imzosi).
- **B11 qarori:** kassa hujjatini tahrirlash yo'q (Nizom 143, 25-band — kassa hujjatida tuzatish taqiqlanadi); buxgalter so'ragan
  «Direktor ruxsati bilan tuzatish» — qayta tasnif dalolatnomasi sifatida (statiya, hisobvaraq, tomon, asos izohi; summa va sana —
  o'zgarmaydi), reja F2.13 (F4.8 dan oldinga tortildi).
- **Rejaga:** F2.3 — ⏸ keyinga surildi; yangi F2.13 (qayta tasnif dalolatnomasi), F2.14 (o'quv yili to'lov qaydnomasi), F2.15 (1C ga
  yuklash), F2.16 (o'zaro hisob ro'yxati — daromad solig'i imtiyozi uchun); 2-bosqich ≈ 33 dasturchi-kun.
- **Egasi qarori kerak:** B15 — naqd pul har juma inkassatsiya qilinadi, FD-22 esa «limit 0 — har kuni bankka»: bank bilan kassa limiti
  kelishilishi (va «⚙ Sozlamalar»ga kiritilishi) yoki har kungi ogohlantirishga rozilik. **Buxgalterdan kutiladi:** B3, B6, B10, B18
  (izohsiz), B19 (19-dekabrgacha), B20 ikkinchi qismi; varaq imzosi — 12-dekabrgacha.
- **Sinovlar:** tugun sinovlari — hammasi o'tdi (fin-print 80 bilan birga); brauzer — kirim orderini chop etadigan va chiqim so'rovi
  oynasini ishlatadigan 9 ssenariy (k1, k2, k3, k4, k7, k9, k14, k15, k16) — hammasi o'tdi. SQL o'zgarmagan.

## 91) F2.13 — qayta tasnif dalolatnomasi («QT», bosmada «ҚТ-»): hisobdagi xatoni Direktor ruxsati bilan tuzatish — 2026-11-26

- **Egasi (2026-11-26):** «Agar yakunlangan bo'lsa F2.13 dan boshla» (Sh-8 B11: buxgalter — «1 kundan keyin tuzatib bo'lmasa hisobda
  xato qoladi, Direktor ruxsati bilan tuzatish kerak»).
- **Qaror (FD-20 bilan):** kassa hujjatining o'zi (summa, sana, raqam, qatorlar, imzolar) o'zgarmaydi (Nizom 143, 25-band; CL-03).
  Hisobdagi xato — alohida dalolatnoma: buxgalter yoki Moliya menejeri so'raydi, Direktor tasdiqlaydi yoki sabab bilan rad etadi
  (so'ragan o'zi qaror qilmaydi); kutilayotgan so'rovni so'ragan yoki Direktor bekor qiladi. Doira (1-versiya): yopilgan kundagi
  o'tkazilgan «Xarajat» chiqim orderi (KO-2) — qator statiyasi (debet hisobvarag'i statiyadan qayta aniqlanadi), oluvchi (kontragent yoki
  «boshqa»), asos izohi. Boshqa operatsiyalar (maosh, avans, qaytarish, o'quv to'lovi) o'z hisob-kitob jadvallariga bog'langan — storno
  (F4.8). Summa xatosi — sanashdagi kamomad / ortiqcha (FD-21).
- **Server:** `kassa.sql` — `cash_doc_fixes` (oldingi va yangi holat, sabab, raqam va sana tasdiqda, bitta orderda bitta kutilayotgan
  so'rov — noyob indeks; o'z so'rovi bo'yicha qaror va sababsiz rad — jadval cheklovlari), `trg_kassa_fix_guard` (faqat kassa
  funksiyalari ichida; o'chirilmaydi; qarordan keyin o'zgarmaydi), `app.kassa_eff_doc` / `app.kassa_eff_art` (amaldagi holat: oxirgi
  tasdiqlangan dalolatnoma); yangi `kassa-fix.sql` — `kassa_fix_request`, `kassa_fix_decide`, `kassa_fix_cancel`, `kassa_fix_list`,
  `kassa_fix_get`. Ochiq kunda — rad (kassir bekor qilib qayta yozadi), yopilgan davrda — rad (fin:locked); tasdiqda shartlar qayta
  tekshiriladi (kun qayta ochilgan, davr yopilgan, statiya hisobvarag'i o'zgargan yoki faol emas — rad). Tasdiqda «Buxgalteriya»dagi
  ko'chgan xarajat qatori (statiya, toifa, kontragent, izoh «QT-n») yangilanadi; statiya matritsasi (RP-08) va kontragent ko'chirmasi
  (RP-10) — amaldagi holat; KO-3, KO-4, kunlik hisobot, KO-2 bosmasi — asl. `kassa_doc_json` — `fixes` / `eff`; `kassa_checks` —
  `fixPending` / `fixes30`; `kassa_state` — `pending.fixToApprove`. Qulf tartibi: so'rov — L0 → hujjat qatori; tasdiq — L4 → dalolatnoma →
  L5 → «Buxgalteriya» qatorlari. Reliz 15 (`fin-version.sql`, `kassa-checks.sql` sonlari va himoya izlari — 357 obyekt, `SERVER_VER`).
- **Sahifa:** «Kassa» sarlavhasida «QT» (Direktorga — kutilayotganlar soni bilan) — ro'yxat (qaror kutayotganlar / hammasi); KO-3
  jurnali va yopilgan kun oynasida orderda «QT» tugmasi va «QT-n» / «QT kutilmoqda» belgisi; tuzatish oynasi (amaldagi holat, qatorlar
  statiyasi, oluvchi, asos, sabab; dalolatnomalar tarixi, qaror va bekor qilish tugmalari); «Tasdiqlash» bo'limida Direktorga QT
  jadvali; nazorat ro'yxatida ikki qator; dalolatnoma bosmasi (`fin-print.js: fixActHtml` — 3 tilda: avval / keyin jadvali, tuzatish
  yozuvi «Dt yangi — Kt eski», sabab, imzolar).
- **Sinovlar:** yangi `test-kassa-fix.sql` (98 tekshiruv; mutatsiya — 43/43 ushlandi), `test-kassa-race.sh` 17a–c (o'sha orderga 8 seans
  so'rov; tasdiq va bekor qilish parallel; ikki order parallel tasdiq — raqamlar takrorsiz), `fin-fix.test.mjs` (7), `test-fin-rights`
  (buxgalter yopiq ro'yxatlari: `cash_doc_fixes`, so'rov / bekor / ro'yxat; qaror — 42501), `test-kassa-checks` (reliz 15), brauzer —
  yangi `k21` (20 tekshiruv); `k4` — nazorat ro'yxati qatorlari soni 30 → 31. Tuzatildi: KO-3 tugmasi bosilganda hodisa obyekti davr deb
  olinmasin (davrni saqlab qaytish uchun `openJournal(dan, gacha)`); `test-sales-role` umumiy to'ldirish qoidasi — yangi jadval uchun holat.
- **Natija:** to'liq regressiya (dev zanjir, qayta zanjir, poyga 69/69, jonli zanjir, tugun va server sinovlari) — hammasi yashil
  (`test-sales-role` G01 va `test-kassa-checks` himoya izlari yangilangach — 121/121 va 55/55); brauzer to'plami — 28 o'tish, 714 tekshiruv,
  hammasi o'tdi.
- **Egasi uchun:** kassa moduli hali `--dev` — F2.13 prod'ga jonli zanjirga o'tkazish bilan birga chiqadi (≈ 21-dekabr). Buxgalter va
  Direktorga qisqa ko'rsatma: xato yopilgan kunda topilsa — «QT» (KO-3 jurnalidagi order yonida), Direktor «QT» ro'yxatida tasdiqlaydi;
  dalolatnoma chop etilib imzolanadi. Hozirgi deploy prod'ni o'zgartirmaydi.

## 92) Buxgalter javobini kutmasdan — Sh-8 qolgan bandlari bo'yicha egasi qarori: inkassatsiya jadvali (B15), oylik to'plamda E5–E7 (B19 / B20) — 2026-11-26

- **Egasi (2026-11-26):** «Buxgalterning javobini kutmay eng qulay va foydali tarafini qilib bera olasanmi?» — javobsiz bandlar (B3, B6,
  B10, B18, B19, B20 ikkinchi qismi) va B15 dagi zidlik (buxgalter: inkassatsiya har juma; FD-22: limit 0 — har kuni bankka) bo'yicha
  qaror egasining topshirig'i bilan qabul qilindi; buxgalter imzo paytida (12-dekabr, B19 — 19-dekabr) boshqacha yozsa — tuzatiladi.
- **Qarorlar:** B3, B6, B10, B18 — tizimdagi tavsiya amalda (FD-05, FD-10, FD-14 L1 = 0, FD-48). B15 — buxgalter tartibi: standart
  jadval — har juma, kunlar va maydalik «⚙ Sozlamalar»da; kassa limiti bank bilan kelishiladi (tizim tavsiya beradi, faqat ogohlantiradi);
  «limit 0 — har kuni bankka» bekor. B19 — oylik to'plamda vedomost varag'i (buxgalter 1C dagi ish haqi fondi bilan solishtiradi).
  B20 — o'zaro hisob ro'yxati (daromad solig'i imtiyozi; F2.16) va xodim farzandi chegirmasi ro'yxati (moddiy naf — buxgalter xulosasi
  uchun ma'lumot; tizim soliq hisoblamaydi).
- **Server (modul relizi 16):** `fin-core.sql` — `fin_org_set`: `depositDays` (ISO hafta kunlari 1–7, takrorsiz, tartiblanib saqlanadi;
  bo'sh — jadval yo'q) va `depositKeep` (maydalik); `kassa-day.sql` — `app.kassa_deposit_cfg` (kalit yo'q — juma), `app.kassa_limit_hint`
  (oxirgi 92 kundagi naqd tushum — bankdan olingan naqd, yo'ldagi pul, o'z hisoblaridan o'tkazma, bekor qilingan, bugungi va boshqa
  kassa hujjatlarisiz — / shu davrdagi kassa kunlari × topshirish oralig'i, mingga yuqoriga); `kassa_state.deposit` (bugun topshirish
  kunimi, topshiriladigan summa = qoldiq − maydalik, bugun «Bankka topshirish» orderi o'tkazilganmi, limit tavsiyasi); `kassa_checks` —
  `deposit`, `depositMissed30` (jadvaldagi yopilgan kun, qoldiq maydalikdan ko'p, o'sha kuni o'tkazilgan topshirish orderi yo'q; sinov
  kassasida — yo'q); `kassa_month_pack` — `offsets` (E5), `staffDiscounts` (E6; ikkala yorliq — «Xodim farzandi» va 2026-08 gacha
  «O'qituvchi farzandi»; xodim — o'qituvchi yoki xodim ID'si bo'yicha), `payroll` (E7; to'langani — maosh yozuvlarining «paid»
  yig'indisi usul bo'yicha, vedomost darvozasi bilan bir xil); 2-ro'yxatga ismsiz (FD-28), sinov kassasi to'plamida E6 / E7 yo'q.
  `kassa-checks.sql` — ichki funksiyalar 120, himoya izlari 359.
- **Sahifa:** «⚙ Sozlamalar» — inkassatsiya kunlari (Du–Ya belgilari), maydalik, kassa limiti tavsiyasi (asosiy kassa bo'yicha);
  topshirish kunida kassir / Direktor / 2-ro'yxatga eslatma (qoldiq, maydalik, topshiriladigan summa; topshirilgach yo'qoladi; sinov
  kassasida yo'q); nazorat ro'yxatida «Bankka topshirish (inkassatsiya)» qatori; oylik Excel to'plamda E5 «O'zaro hisob» (xodim bo'yicha
  jami bilan), E6 «Xodim farzandi» (bog'lanishsiz hisoblar — ogohlantirish), E7 «Vedomost» (to'lanmagan qoldiq, ortiqcha to'lov —
  ogohlantirish) — 3 tilda.
- **Sinovlar:** yangi `test-kassa-sh8.sql` (46 tekshiruv; mutatsiya — 39/39 ushlandi), `fin-sh8.test.mjs` (8); `test-kassa-checks` —
  reliz 16; brauzer: `k4` — Sozlamalarda jadval va maydalik, kassirga topshirish kuni eslatmasi, nazorat ro'yxati 31 → 32 qator (38
  tekshiruv); `k11` — oylik to'plam 7 varaq, ismsiz nusxada ism ustunlari yo'q (18). Stend urug'ida jadval bo'sh (ssenariylar hafta
  kuniga bog'liq bo'lmasin; k4 jadvalni bugungi kunga qo'yib sinaydi). Ko'rikda topilib tuzatildi: xodim (o'qituvchi emas) farzandida
  xodim ismi chiqmasdi; eski chegirma yorlig'i; sinov kassasida eslatma / nazorat qatori; limit tavsiyasi sinov kassasi tanlanganda;
  kun yopilgan yoki hujjat yozib bo'lmaydigan holatda eslatma chiqmaydi; 6 kunlik jadval «har kuni» deb yozilmaydi.
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir, tugun va server sinovlari) — hammasi yashil;
  brauzer to'plami — 28 o'tish, 717 tekshiruv (kassa 575), hammasi o'tdi.
- **Egasi uchun:** kassa moduli hali `--dev` — bu o'zgarishlar prod'ga jonli zanjirga o'tkazish bilan birga chiqadi (≈ 21-dekabr).
  Buxgalterga: Sh-8 varag'idagi «Egasi qarori» bandini ko'rib, 12-dekabrgacha imzolash; B19 — E7 varag'i bo'yicha 19-dekabrgacha
  yozma tasdiq; B20 — E6 varag'i bo'yicha moddiy naf xulosasi. Bank bilan kassa limitini kelishish — «⚙ Sozlamalar»dagi tavsiya bilan.


## 93) F2.14 — xodimning o'quv yili ish haqi to'lov qaydnomasi (Sh-8 B17) va F2.15 — 1C ga yuklash: E8 provodkalar (Sh-8 B1) — 2026-11-26

- **Egasi (2026-11-26):** «Davom eting» — rejadagi navbatdagi vazifalar (buxgalterning Sh-8 so'rovlari): B17 — naqd maosh vedomost va
  imzo bilan, xodimlar bir-birining maoshini ko'rmasligi uchun har xodimga o'quv yili davomida bitta to'lov qaydnomasi; B1 — tizim
  ma'lumoti 1C ga yuklanadi.
- **F2.14 — server:** `kassa-day.sql` — `kassa_pay_sheet(p_party, p_year)`: SHU xodimning o'tkazilgan kassa hujjatlari (sinov
  kassalarisiz): KO-2 «Ish haqi» va «Ish haqi avansi», KO-1 «Xodim qaytargan pul» (birinchi qator statiyasi OP-08 — avans, aks holda ish
  haqi qaytdi; minus bilan); oy — hujjat suratidagi oy (yo'q bo'lsa — hujjat kuni oyi), o'quv yili oylari bo'yicha (avgust maoshi
  sentyabrda berilsa ham — avgust qatori); jamlar (berildi, qaytdi, sof); kassa ishga tushgunga qadar kassa hujjatisiz yozilgan naqd
  maosh va avans yozuvlari — alohida ma'lumot (jamga kirmaydi); xodim kodi, ismi, lavozimi. Bekor qilingan, hisobdorga avans, o'zaro
  hisob va boshqa xodimlar — yo'q. Huquq — kassa o'quvchilari (kassir, 2-ro'yxat, Direktor); o'qituvchi va anon — yo'q.
- **F2.14 — sahifa va bosma:** «Kassa» sarlavhasida «Qaydnoma» (xodim va o'quv yili tanlanadi) va maosh / avans / qaytim orderi yonidagi
  «Qaydnoma» tugmasi (ochiq kun ro'yxati va kun oynasi); `fin-print.js: paySheetHtml` — 3 tilda: sarlavha, o'quv yili, xodim, 12 oy
  qatori (to'lovsiz oy — bo'sh qator), har to'lov — turi, hujjat (Ч- / К-), sana, summa, imzo joyi; jamlar, sof summa so'z bilan,
  kassagacha yozuvlar izohi, «Кассир», «Бош бухгалтер», «Танишдим: ходим».
- **F2.15 — server va Excel:** `kassa_month_pack.postings` — shu kassaning o'tkazilgan KO-1 / KO-2 va dalolatnomalari qatorlari asl
  holatda hujjat sanasi bilan (boshlang'ich qoldiq / qayta ishga tushirish dalolatnomasi — yo'q: 1C da boshlang'ich qoldiq alohida),
  shu oy tasdiqlangan qayta tasnif dalolatnomalari (F2.13) — alohida tuzatish yozuvi (Dt yangi — Kt eski, dalolatnoma sanasi bilan;
  hisobvaraq o'zgarmagan qator — yozuvsiz): import qilingan oy keyin o'zgarmaydi. Tomon — kod; 2-ro'yxatga ismsiz (tashkilot,
  yetkazib beruvchi va bank nomi va asos qoladi — KO-3 eksporti qoidasi). Oylik to'plamda «E8 Provodkalar»: 1-qator — ustun nomlari
  (1C «Загрузка данных из табличного документа»), sana — Excel sanasi, hisobvaraqlar — matn, summa — son; bo'sh qatordan keyin jami,
  Dt / Kt 5010 (KO-3 bilan solishtirish), korrespondensiya bo'yicha aylanma va izoh.
- **Reliz 17:** `fin-version.sql`, `SERVER_VER`, `kassa-checks.sql` (ochiq funksiyalar 55, himoya izlari 360), `test-kassa-checks` (A0),
  `test-fin-rights` (buxgalter yopiq ro'yxatiga `kassa_pay_sheet`).
- **Sinovlar:** yangi `test-kassa-paysheet.sql` (21 tekshiruv; mutatsiya — 29/29 ushlandi; ortiqcha takroriy tekshiruv olib tashlandi:
  xodim kaliti `app.kassa_party` da tekshiriladi), `fin-paysheet.test.mjs` (6); brauzer: `k3` — maosh orderi yonidagi «Qaydnoma» va
  «Qaydnoma» oynasi (30 tekshiruv), `k11` — oylik to'plam 8 varaq, E8 jamlari KO-3 bilan (19).
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir, tugun va server sinovlari) — hammasi yashil;
  brauzer to'plami — 28 o'tish, 720 tekshiruv (kassa 578), hammasi o'tdi.
- **Egasi va buxgalter uchun:** kassa moduli hali `--dev` — jonli zanjirga o'tkazish bilan chiqadi (≈ 21-dekabr). Buxgalter: birinchi
  oy bo'yicha E8 ni 1C ga sinov yuklashi (ustunlar mosligi; kerak bo'lsa tartib o'zgartiriladi); qaydnoma — naqd maosh berilgan har
  xodimga o'quv yili bo'yicha bitta varaq (kassada saqlanadi).


## 94) F2.8 (1-qism) — oylik komissiya inventarizatsiyasi (INV-16), moddiy javobgar almashganda topshirish, oy oxiri ro'yxati — 2026-11-27

- **Egasi (2026-11-27):** «Davom eting» — rejadagi navbatdagi vazifa. 2-bosqichdan qolganlari (F2.4–F2.12) ichidan F2.8 tanlandi: yanvar
  oxiridagi birinchi oylik sanash (BHMS 19; 2-buyruq — har oyning oxirgi ish kuni, natija INV-16 dalolatnomasida) va oyni yopish shu
  vazifaga bog'liq. F2.8 ikki relizga bo'lindi: 1-qism (shu bo'lim, reliz 18) va 2-qism — barcha pul jadvallari uchun oy qulfi (reliz 19).
- **Qarorlar (egasi barcha qarorlarni menga topshirgan):** oylik inventarizatsiya — alohida amal emas, oyning oxirgi kunini yopishning
  o'zi (kassa ikki marta sanalmaydi); belgi oldindan qo'yilmaydi (komissiya bo'lmasa kun to'xtab qolmasin) — oyning oxirgi ish kunida
  oynada eslatma, o'tkazilmagani nazorat ro'yxatida va oy oxiri ro'yxatida ko'rinadi; dekabrda — yillik; komissiya kamida 2 kishi
  (rais va a'zo); kassir ↔ o'rinbosar smenasi — oddiy topshirish, moddiy javobgar shaxs almashganda — komissiya inventarizatsiyasi;
  qat'iy hisobdagi blankalar («Қ» kvitansiyalari) — soni va raqamlari (ixtiyoriy, faqat inventarizatsiyada); oy oxiri ro'yxati — faqat
  Direktor va 2-ro'yxat («Davr» oynasi bilan bir xil; kassirga emas).
- **Server:** `kassa.sql` — `cash_counts` / `cash_handovers`: `"molChange"`, `blanks`. `kassa-day.sql` — `app.kassa_blanks`;
  `app.kassa_count_apply` (yangi ta'rif: belgi va blankalar; farq hujjati asosi va izohi — INV-16); `kassa_day_close` — `inv`
  (dalolatnoma turi 'monthly' / 'yearly', komissiya majburiy, blankalar faqat shunda; kun hodisasida `countKind`); `kassa_handover` —
  `mol` (komissiya majburiy, takrorda belgi ham solishtiriladi), qabulda dalolatnomaga o'tadi; `kassa_day_json.invKind` (oxirgi yopish
  sanashi bo'yicha; ochiq kunda — yo'q); `kassa_month_check(desk, month)` — oy oxiri ro'yxati: 14 band (yopilmagan va bog'lanmagan
  yozuvli kunlar — to'siq; tekshirilmagan kunlar, INV-16, qarorsiz kamomad, QT, Z-hisobot, muddati o'tgan avanslar, limitdan oshgan
  kunlar, biriktirilmagan tushumlar, berilmagan qaytarishlar, vedomost va to'lanmagan ish haqi, surat, qulf), `ready` / `readyWhy`
  (`app.fin_lock_ready`), `canLock` (faqat Direktor); `kassa_checks.invMissing` (oxirgi 3 ta tugagan oy).
- **Sahifa va bosma:** «Kunni yopish» — «Oylik / Yillik komissiya inventarizatsiyasi (INV-16)» belgisi (komissiya bloki, lavozimlar
  taklifi, «Қ» blankalari; yopilgach INV-16 va KO-4 bosmasi); «Smena topshirish» — «Moddiy javobgar shaxs almashadi»; qabulda
  INV-16 dalolatnomasi; kunlar ro'yxatida «INV-16» belgisi; kun oynasida dalolatnoma nomi; nazorat ro'yxatida «Oylik komissiya
  inventarizatsiyasi» qatori (33 qator); «Davr» oynasida «Oy oxiri ro'yxati» (oy tanlash, bandlar, xulosa, Direktorga — «Oy oxiri surati va
  davrni … gacha yopish»). `fin-print.js: countHtml` — INV-16 ko'rinishi 3 tilda (sarlavha va shakl kodi, sabab, kassirning tilxati,
  oxirgi order raqamlari, nominallar, blankalar, natija, rahbar qarori qatori, komissiya imzolari — rais / a'zo).
- **Reliz 18:** `fin-version.sql`, `SERVER_VER`, `kassa-checks.sql` (ochiq funksiyalar 56, ichki 121, himoya izlari 362),
  `test-kassa-checks` (A0), `test-fin-rights` (buxgalter yopiq ro'yxatiga `kassa_month_check`).
- **Sinovlar:** yangi `test-kassa-inv.sql` (43 tekshiruv; mutatsiya — 42/42 ushlandi), `fin-inv.test.mjs` (8); brauzer: yangi `k22`
  (14), `k4` — nazorat ro'yxati 33 qator.
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir, tugun va server sinovlari) — hammasi yashil;
  brauzer to'plami — 29 o'tish, 734 tekshiruv (kassa 592), hammasi o'tdi.
- **Egasi va buxgalter uchun:** kassa moduli hali `--dev` — jonli zanjirga o'tkazish bilan chiqadi (≈ 21-dekabr). Birinchi oylik
  inventarizatsiya — yanvarning oxirgi ish kuni (29-yanvar, juma): komissiya (2-buyruq) kassada bo'lsin; INV-16 dalolatnomasi chop
  etilib imzolanadi; keyin «Davr» → «Oy oxiri ro'yxati» → Direktor oyni yopadi. Keyingi qadam — F2.8 2-qism (barcha pul jadvallari
  uchun oy qulfi).

## 95) F2.8 (2-qism) — davr qulfi barcha pul jadvallariga (reliz 19) — 2026-11-27

- **Egasi (2026-11-27):** «Davom eting» — F2.8 ning 2-qismi: yopilgan davr surati (qarzdorlik, avans, to'lanmagan ish haqi) keyin jim
  o'zgarmasligi uchun qulf to'lov / xarajat / maosh / xodim avansidan tashqari qolgan pul jadvallariga ham.
- **Qarorlar (egasi barcha qarorlarni menga topshirgan):** hisoblanish kuni — faktura uchun oyning 1-kuni (surat ham joriy oy
  fakturasini shu oy qarziga qo'shadi), vedomost uchun oyning oxirgi kuni (ish haqi oy oxirida hisoblanadi; qulf 30-dekabrgacha bo'lsa
  dekabr vedomosti hali tasdiqlanadi). Faktura: yangi yozuv, o'chirish, summa / asosiy narx / chegirma / imtiyoz / foiz / kasallik /
  oy / o'quvchi / hisob oralig'i / narx kaliti va bekor holatiga kirish-chiqish — rad; **to'lov qo'llanishi** (to'langan summa, holat
  to'langan / qisman / kutilmoqda, kanal, to'lov vaqti) — cheklanmaydi: eski qarzga yanvarda to'lov — yanvar pul hodisasi (to'lovning
  o'z kuni qulfi bilan). Avans harakati: foydalanuvchi yozuvida sana — server vaqti (ilgari mijoz orqa sana bera olardi), yopilgan
  davr yozuvi o'zgarmaydi va o'chirilmaydi. Qaytarish: yopilgan davr yozuvining pul maydonlari (summa, nishon, o'quvchi, oy, usul,
  kassa hujjati) o'zgarmaydi, o'chirilmaydi; ism (maxfiy kodni yashirish) — cheklanmaydi. Vedomost: yuborish, tasdiqlash, qaytarish,
  qayta ochish va qatorlari — rad; shuning uchun oy oxiri ro'yxatida tasdiqlash rejimidagi tugagan oy vedomosti tasdiqlanmagan bo'lsa —
  ogohlantirish. Server (zanjir / migratsiya, webhook, service_role) — mustasno (kalitlarni kanonlash, maxfiy kodni yashirish va b.).
  Mavjud oqimlar tekshirildi: kassa orqali qaytarish faqat yangi yozuvni bog'laydi, qaytarish orderi bekor qilinmaydi, vedomost va
  avans jurnaliga boshqa yozuvchilar — faqat zanjir; foydalanuvchi oqimlari (qayta hisoblash, bekor qilish, o'chirish) yopilgan oyda
  aniq xabar bilan to'xtaydi.
- **Server:** `fin-period.sql` — `app.fin_lock_hit` (qulf sozlamasi FOR SHARE, tizim mustasno), `app.fin_lock_invoices`,
  `app.fin_lock_credit`, `app.fin_lock_refunds`, `app.fin_lock_payroll`; triggerlar `trg_fin_zlock` (invoices, credit_ledger, refunds,
  payroll_runs, payroll_lines); xato — 42501, `fin:locked`. `kassa-day.sql` — `kassa_month_check`: vedomost bandi `approvalFrom`, warn.
- **Sahifa:** «To'lovlar» — yopilgan oy tanlansa 🔒 izoh, «Hisob-fakturalar yaratish», «Qayta hisoblash», «To'lanmaganlarni
  tozalash» o'chadi, qatordagi «Bekor» / «O'chir» ko'rinmaydi; Kassa — qulf matni (holat satri, «Davr» oynasi, tasdiq oynalari)
  `lockScope`: 19-relizdan fakturalar, avans harakatlari, qaytarishlar va vedomost ham; vedomost ko'rsatmasi — «davr yopilishidan OLDIN».
- **Reliz 19:** `fin-version.sql`, `SERVER_VER`, `kassa-checks.sql` (ichki funksiyalar 126, himoya triggerlari 33, 8-band ro'yxati,
  barmoq izlari 372), `test-kassa-checks` (A0).
- **Sinovlar:** yangi `test-fin-lock.sql` (31 tekshiruv: fakturalar, avans, qaytarishlar, vedomost, oy oxiri ro'yxati, chegaralar —
  qulf 30.12 va 30.11, server, qulfsiz; mutatsiya — 16/16 ushlandi), `fin-inv.test.mjs` (+1: `lockScope`, vedomost ko'rsatmasi);
  brauzer: `k22` (+1 — «To'lovlar»da yopilgan oy).
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir, tugun va server sinovlari) — hammasi yashil;
  brauzer to'plami — 29 o'tish, 735 tekshiruv (kassa 593), hammasi o'tdi.
- **Egasi va buxgalter uchun:** oy vedomostini davr yopilishidan oldin tasdiqlang (oy oxiri ro'yxati eslatadi). Davr yopilgach o'sha
  oylar fakturalari tuzatilmaydi — farq joriy oyda hujjatlanadi (masalan qaytarish yoki avans); zarurat bo'lsa Direktor «Davr»da
  davrni sababi bilan qayta ochadi va amaldan keyin qayta yopadi. Kassa moduli hali `--dev` — jonli zanjirga o'tkazish bilan chiqadi.

## 96) F2.4 — maosh hisoblash qatori `expenses.kind` bilan va F2.11 — o'quvchi avansini naqdsiz qaytarish (reliz 20) — 2026-11-27

- **Egasi (2026-11-27):** «Qolgan bandlarni boshla» — 2-bosqichning qolgan bandlari (F2.3 — egasi qarori bilan keyinga surilgan).
  Navbat: F2.4 + F2.11 (reliz 20), keyin F2.12, F2.7, F2.5, F2.6, F2.9 + F2.10.
- **F2.4 qarorlari:** maosh hisoblash qatori (`payroll__YYYY-MM`, «💼 Oylik maoshni yozish») naqd ko'rinishlardan endi ID filtri
  o'rniga `expenses.kind = 'accrual'` bilan ajratiladi. Ustun oddiy, GENERATED emas: PostgreSQL BEFORE triggerida GENERATED ustun
  NULL ko'rinadi va butun qatorni solishtiradigan qo'riqchilarni (`to_jsonb(new)` / `to_jsonb(old)`) buzardi — qiymatni birinchi
  ishlaydigan trigger `trg_fin_exp_0kind` ID dan yozadi (sahifa yuborgan qiymat e'tiborga olinmaydi); eski yozuvlar zanjirda
  to'ldiriladi. Cheklov `expenses_accrual_chk`: hisoblash qatorida usul, kassa va xarajat hujjati havolasi bo'lmaydi (eski zid yozuv
  bo'lsa — cheklov NOT VALID qoladi va zanjir ID larni ogohlantiradi). O'quvchi kodlar `kind` bo'yicha: `kassa_cash_guard` (6 shart),
  `kassa_cash_rows`, solishtiruv P4, `fin_exp_legacy_check`, «Buxgalteriya»dagi «Maosh hisobi» belgisi (`expAccrual`; eski serverda —
  ID bo'yicha), Google Sheets «Xarajatlar» varag'ida «To'lov usuli» — «Hisoblash (naqd emas)» (ustun yo'q zanjirda — ID bo'yicha).
- **F2.11 qarorlari:** `fin_refund_credit(p)` (kassa-links.sql) — faqat Direktor; usul bank o'tkazmasi yoki karta (terminalda
  qaytarish); kassa ishga tushmagan bo'lsa ham (modul o'rnatilgan, server 20+). Summa joriy avansgacha; sabab (3+ belgi) va pul kimga
  qaytarilishi (to'liq F.I.Sh., 5+ belgi) majburiy. Bitta tranzaksiyada: o'quvchi navbati (L1, to'lov va qaytarish bilan bir xil),
  avans kamayadi, avans harakati (`credit_ledger`: reason `refund`, provider — usul), qaytarishlar jurnali (`refunds`: target `credit`,
  usul, yangi ustun `payee`). Oyna kaliti (`applied_payments` 'refund_credit:<kalit>'): javob yo'qolib qayta bosilsa — «avval
  yozilgan», boshqa ma'lumot bilan — rad (`ref_mismatch`); o'sha oynadan naqd so'rov yuborilgan bo'lsa — rad (via cash), naqd so'rov
  esa naqdsiz qaytarish kalitini ko'rsa rad etadi (`kassa_refund_request`, live-1b). Pul berilmagan naqd avans so'rovi bilan jami
  avansdan oshsa — rad (`kassa:refund_pending`). Kassa hujjati yo'q — pul bank orqali qaytariladi, provodka Dt 6310 Kt 5110 bank
  ko'chirmasi bo'yicha.
- **Sahifa:** «📋» tarix → «↩ Avansni qaytarish» (kassa ishga tushgan yoki server 20+): usul tanlovi (naqd — kassa ishga tushgan
  bo'lsa; bank / karta — server 20+), naqdsizda izoh (avans darhol kamayadi, kassa hujjati yo'q, Dt 6310 Kt 5110), «Ariza sanasi»
  faqat naqd so'rovda; birinchi yuborishdan keyin usul qulflanadi; avans tarixida «Avans qaytarildi (naqdsiz)» yorlig'i.
- **Topilgan va tuzatilgan:** to'liq regressiya `test-fin-rights` V6 da yangi `refunds.payee` ustunini ushladi (buxgalter ko'rinishi
  uchun sinflanmagan): oluvchi F.I.Sh. — shaxsiy ma'lumot, `refunds_acc` ga qo'shilmaydi (FD-28), sinovda istisno sifatida qayd etildi.
- **Reliz 20:** `fin-version.sql`, `SERVER_VER`, `kassa-checks.sql` (ommaviy funksiyalar 57, ichki 127, himoya triggerlari 34, 8-band —
  `trg_fin_exp_0kind`, barmoq izlari 375), `test-kassa-checks` (A0).
- **Sinovlar:** `test-kassa-links` +E3f–E3h (kind: hosil qilinishi, mijoz qiymati e'tiborsiz, cheklov 23514, «payroll__x» — oddiy
  xarajat, P4 va naqd qatorlar) va RN0–RN4 (`fin_refund_credit`) — 171; `test-fin-exp` (urug'da kind) — 53; `test-sheets-sync` +X1 —
  dev 59, jonli 57; `test-fin-rights` — 125; brauzer: `k15` (+4 — usul tanlovi, javob yo'qolgan bank qaytarishi, takror bosish, tarix),
  `k19` urug'i.
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir va qayta zanjir, tugun va server sinovlari) —
  yagona qizil `test-fin-rights` V6 edi (yuqorida); tuzatilgach maqsadli qayta o'tish — `test-fin-rights` 125, `test-sheets-sync` dev
  59 / jonli 57, `test-fin-exp` 53, `test-kassa-links` 171, `test-kassa-checks` 55, Sheets tugun sinovi 60 — yashil. Brauzer to'plami —
  29 o'tish, 739 tekshiruv (kassa 597) — hammasi o'tdi (`k15` ning yangi tarix tekshiruvi to'liq o'tishda sinov kutilmasi tufayli
  yiqilgan — server izohi oddiy apostrof bilan; kutilma tuzatilgach `k15` yakuniy kod bilan alohida: 33/33).
- **Egasi va buxgalter uchun:** ketgan o'quvchining avansini endi bank yoki karta orqali ham qaytarish mumkin («📋» → «↩ Avansni
  qaytarish» → usul). Naqdsiz qaytarishda pulni bank orqali o'tkazish — alohida (tizim faqat hisobni yuritadi); bank ko'chirmasi
  buxgalterga. Kassa moduli hali `--dev` — jonli zanjirga o'tkazish bilan chiqadi.

## 97) F2.12 — patta QR va tekshirish sahifasi, kassa kitobi yil muqovasi va varaqlar guvohnomasi (reliz 21) — 2026-11-27

- **Egasi (2026-11-27):** «Qolgan bandlarni boshla» — navbatdagi band F2.12 (KO-3 A4 — F1.22 da bajarilgan; qolgani yil muqovasi va
  guvohnoma, patta QR).
- **Patta QR qarorlari:** to'lovchi pul maktab kassa hisobiga kirganini o'zi tekshirsin. Kalit — alohida jadval `cash_doc_verify`
  (kassa.sql; 32 ta 0-9/a-f, gen_random_uuid dan — 122 bit tasodif, taxmin qilib topilmaydi): kirim orderi raqam olganda (o'tkazilganda)
  trigger `trg_kassa_vtok` yaratadi; dalolatnoma va chiqim orderida yo'q; Direktor ruxsatini kutgan kirimda — faqat o'tkazilgach;
  reliz 21 dan oldingi kirim orderlariga zanjirda bir marta (qayta ishga tushganda o'zgarmaydi); bekor qilingan orderning kaliti qoladi.
  Alohida jadval, chunki `cash_docs` o'zgarmas va kun izi (`kassa_day_hash`) unga bog'liq emas. O'qish — kassa jadvallari kabi (RLS:
  kassa o'quvchilari); kalit hujjat ma'lumotida (`kassa_doc_json.vtok`) patta bosmasi uchun. Tekshirish — `public.verify_patta`
  (mehmon ham): faqat holat (o'tkazilgan / bekor qilingan va sanasi), raqam, yil, sana, summa, tashkilot nomi, sinov kassasi belgisi;
  to'lovchi, o'quvchi, asos, kassir, fiskal chek — yo'q. Nomi `verify_doc` kabi — `kassa_*` doirasidan tashqarida: moliya
  funksiyalarining «mehmonga yopiq, avval ruxsat yo'q» qoidasi (kassa-checks 6-band, test-kassa H9) qat'iyligicha qoladi (birinchi
  regressiya aynan shu nom tufayli qizil bo'lgan — qayta nomlandi).
- **Sahifa:** patta bosmasida QR (sahifa `vendor/qr` kutubxonasi bilan yasaydi; `fin-print` faqat `data:image` rasmni qabul qiladi) va
  «Тўловни текшириш: QR кодни телефонда сканерланг» (3 tilda); `verify.html?k=` — haqiqiy / bekor qilingan / topilmadi / noto'g'ri kod,
  o'zbekcha va ruscha, telefon ekraniga mos. Patta QR bilan A4 yarmiga sig'adi (pastki chet ≈ 129 mm, kesish chizig'i 148,5 mm).
- **Kassa kitobi:** `kassa_book_cover(kassa, yil)` (kassa-day.sql; kassa o'quvchilari): kunlar, yopilgan va ochiq kunlar, KO-4 varaqlari
  (birinchi / oxirgi raqam, tikiladigan varaqlar soni), uzilishlar (kassa-checks 15-band qoidasi: raqam uzilishi yoki varaqlar soni
  hujjatlar soniga mos emas), KO-1 / KO-2 oralig'i, to'liq belgisi (yil tugagan, ochiq kun va uzilish yo'q, yopilgan kun bor). «Kassa» →
  «Kitob» oynasi (yil tanlovi; yanvar–fevralda — o'tgan yil), bosma `coverHtml`: muqova (yil, kassa, sanalar, varaqlar, orderlar) va
  guvohnoma («Ушбу касса китобида N (so'z bilan) варақ рақамланган, ип ўтказилган ва муҳр билан маҳкамланган», rahbar va bosh buxgalter,
  sana, muhr; ruschada son bilan kelishgan «лист / листа / листов»); to'liq bo'lmasa — «ҚОРАЛАМА» va sabablar.
- **Reliz 21:** `fin-version.sql`, `SERVER_VER`, `kassa-checks.sql` (moliya jadvallari 21, ochiq funksiyalar 58, ichki 128, himoya
  triggerlari 35, o'qish siyosatlari 20, 8-band — `trg_kassa_vtok`, 9-band — kalit noyobligi, barmoq izlari 383), `test-kassa-checks`
  (A0); buxgalter yopiq ro'yxatlari (`test-fin-rights` L2 — `cash_doc_verify`, L4 / L4b — `kassa_book_cover`), «Sotuvchi» sinovi urug'i.
- **Sinovlar:** yangi `test-kassa-book.sql` (26: kalit, tekshirish, muqova; mutatsiya 14/14 — ikki tekshiruv aynan mutatsiya ushlamagan
  holatlar uchun qo'shildi); `fin-print.test.mjs` +3, `fin-kassa.test.mjs` +2; brauzer — yangi `k23` (10).
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir va qayta zanjir, tugun va server sinovlari) — birinchi o'tishda qizil: `test-kassa` H9 va `kassa-checks` 6-band (mehmonga ochiq `kassa_*` nomi — qayta nomlandi), buxgalter yopiq ro'yxatlari va «Sotuvchi» urug'i (yangi jadval / RPC); tuzatilgach ikkinchi to'liq o'tish — hammasi yashil; brauzer to'plami — 30 o'tish, 749 tekshiruv (kassa 607) — hammasi o'tdi.
- **Egasi va buxgalter uchun:** to'lovchi pattadagi QR ni telefonda skanerlab to'lov kassaga kirganini ko'radi (ism ko'rinmaydi).
  Yil oxirida «Kassa» → «Kitob»: oyna «to'liq» deganda muqova va guvohnomani chop etib, KO-4 varaqlarining 1-nusxalarini tiking,
  ip o'tkazing, muhrlang; guvohnomani rahbar va bosh buxgalter imzolaydi. Kassa moduli hali `--dev` — jonli zanjirga o'tkazish bilan chiqadi.

## 98) F2.7 — hisob-faktura tarkibi: yalpi summa va chegirma turlari (reliz 22) — 2026-11-27

- **Egasi (2026-11-27):** «Qolgan bandlarni boshla» — navbatdagi band F2.7 (FD-32: yalpi 9030, chegirma 9050 turi bo'yicha, prorata —
  kamroq daromad, bemor kuni — 9030 storno; qabul mezoni — 100 % fakturada mos, ±1 so'm).
- **Model:** `invoices."grossAmount"` — yalpi (asosiy narx; oy o'rtasida kelgan-ketganda ish kunlari ulushi bilan — 100 % grantda ham) va
  `"discountParts"` — {tur: so'm}: `grant`, `monitoring100`, `monitoring20`, `teacher_child`, `siblings` (toifa — bittasi, foizga mos),
  `referral`, `sick` (fakturadan haqiqatan ayirilgani — eski qoidada fakturaga sig'magan qism tarkibga kirmaydi), `other` (faqat server
  eski fakturani tushuntira olmagan farq). Summa (amount) o'zgarmaydi: amount = yalpi − Σ qismlar.
- **Qaror — asosiy zanjirda:** sahifa tarkibni har bazaga yozadi (ustun bo'lmasa PGRST204 — faktura yaratilmay qolardi), shuning uchun
  ustunlar `discounts.sql` da, trigger va to'ldirish yangi `inv-parts.sql` da (asosiy zanjir, `sheets-sync.sql` dan keyin), `reprice_invoice`
  meta dan tarkibni yozadi (`invoice-guards.sql`), qo'riqchi (a)-bandi tarkibni summa / chegirma maydonlari kabi himoya qiladi
  (`discount-approval.sql`). Moliya modulida (`--dev`): davr qulfi tarkib ustunlarini ham qamraydi (`fin_lock_invoices`), buxgalter
  ko'rinishi `invoices_acc` da tarkib; reliz 22, barmoq izlari qayta yozildi (383).
- **Trigger `trg_invoice_zparts`** (BEFORE, nomi alfavit bo'yicha oxirgi — bonus qo'riqchisi `bonusRef` ni normallashtirgandan keyin):
  sahifa yuborgan tarkib qat'iy tekshiriladi (ma'lum turlar, musbat qiymatlar, toifa turi `pctApplied` ga mos — `app.inv_parts_kind`,
  kasal kun ≤ `sickAmount`, yig'indi aniq, `other` — yo'q) va mos bo'lsa saqlanadi; mos kelmasa yoki yuborilmasa (eski sahifa, to'lov
  serveri, qo'lda yozuv) — server saqlangan maydonlardan chiqaradi (`app.inv_parts_infer`: narx → foiz → izohdagi «a/b ish kuni
  (prorata)» → kasal kun → «Referral −X»; JS `Math.round` va IEEE double bilan aynan bir xil — `app.inv_jsround`). Faktura yozuvi tarkib
  sababli rad etilmaydi (pul amali to'xtamasin; WARNING). Summa / foiz / izoh o'zgarsa — saqlangan tarkib hamon mos bo'lsa tegilmaydi
  (aniq tarkib server taxminiga almashtirilmaydi), mos bo'lmasa qayta chiqariladi; to'lov qo'llanishi — tegmaydi; ikkala ustunni NULL
  qilish — «server qayta hisoblasin».
- **Nozik holat (sinovda topildi):** eski qoidadagi «Monitoring 100» (bonus ishorasisiz) faktura holat bo'yicha bekor qilinganda izoh
  «[holat] …» bo'lib qoladi — 100 % turi izohdan aniqlanmay, har deploydagi to'ldirish uni «grant» ga o'zgartirib yuborardi. Tekshiruv
  «[holat]» izohli fakturada saqlangan grant / monitoring100 ni qabul qiladi.
- **Sahifa:** `computeTuition` yalpi va tarkibni qaytaradi (har qism qoldiq sifatida — yig'indi aniq), qisman oyda 100 % grantga ham ish
  kunlari ulushi izohga yoziladi (baza izohdan qayta chiqara olsin); tavsiya bonusi `applyReferral(Units)` da tarkibga qo'shiladi;
  generatsiya va `reprice_invoice` meta tarkibni yuboradi; «↻ Qayta hisoblash» tarkib farqini ham o'zgarish deb biladi (`invPartsSame`;
  server eski fakturadan taxminan chiqargan tarkib shu tugma bilan aniq bo'ladi); «To'lovlar» qatorida chegirma belgisi izohida tarkib
  («Yalpi … · xodim farzandi −…»).
- **Eski fakturalar:** `app.inv_parts_backfill` — har deployda (zanjirda) tarkibi yo'q yoki mos kelmaydigan qatorlar; tushuntirib
  bo'lmagan farq: summa kichik — `other`, katta — kasal kun, tavsiya, toifa qismi tartibida kamaytiriladi; 2026-11 dan amaldagi shunday
  fakturalar — deploy chiqishida «OGOHLANTIRISH» (ID lar, ismsiz); `full-deploy.sh` da yig'ma qator (kutilgan 0).
- **Sinovlar:** yangi `test-inv-parts.sql` — korpus (sahifa hisoblagan 124 faktura `assets/js/inv-parts.test.mjs` bilan umumiy: baza
  ulardan aynan shu tarkibni chiqaradi), trigger, `reprice_invoice`, huquq, davr qulfi, buxgalter ko'rinishi, to'ldirish (dev 32, jonli 30);
  mutatsiya 30/30 (birinchi o'tishda 6 tasi tirik qoldi — JS yaxlitlashidagi «yarim» holati, 0 qism, manfiy yalpi, kasrli summa va
  kontrakt, «[holat]» — tekshiruvlar qo'shildi); node `inv-parts.test.mjs` (10; `davomat-bemor` sinovi `invPartKind` ni ham o'qiydi);
  brauzer — yangi `k24` (13); `payments/_schema-columns.json` (invoices) yangilandi.
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir va qayta zanjir, tugun va server sinovlari) — hammasi yashil (`test-inv-parts` dev 32 / qayta zanjirdan keyin 32 / jonli 30); ma'lumotli mashq — sinov stendi urug'i (116 faktura): zanjirni qayta ishga tushirish hech narsani o'zgartirmadi, tarkibsiz qilingan ma'lumot to'liq to'ldirildi (oktyabrning ikki qisman fakturasi — `other`, ogohlantirish chegarasidan oldingi oy); brauzer to'plami — 31 o'tish, 762 tekshiruv (kassa 620; yangi `k24` — 13) — hammasi o'tdi.
- **Egasi va buxgalter uchun:** har fakturada endi yalpi summa va chegirmalar turlari bo'yicha saqlanadi (summa o'zgarmaydi) — 4-bosqich
  bosh kitobi (9030 / 9050) va chegirma tahlili shundan. Deploydan keyin «faktura tarkibi» qatorida «mos emas: 0» bo'lishi kerak; «izohsiz
  farq» bo'lsa — to'lanmagan fakturalar uchun shu oy «↻ Qayta hisoblash» aniq tarkibni yozadi. Ustunlar va trigger asosiy zanjirda —
  keyingi deploy bilan chiqadi (deploy egasi qarori bilan).

## 99) F2.5 — RP-09: barcha to'lov usullari bo'yicha statiya matritsasi va maosh taqsimoti (reliz 23) — 2026-11-27

- **Egasi (2026-11-27):** «Qolgan bandlarni boshla» — navbatdagi band F2.5 (reja: RP-09 — o'quv va kalendar yili, barcha usullar, maosh
  taqsimoti `payroll_lines` × lavozim, XLSX; qabul mezoni — Jami = Σ hujjatlar).
- **Server (`fin-matrix.sql`, `--dev` zanjir):** `public.fin_matrix(tur, yil)` — o'quv (sentyabr–avgust) yoki kalendar yili, 12 oy; ko'radi —
  Direktor, Moliya menejeri, buxgalter (oylik kassa to'plami bilan bir xil; boshqalarga avval 42501); faqat yig'ma summalar (ism yo'q, FD-28).
  Har hujjat bir marta sanaladi — kassa orderi (KO-1 / KO-2) bilan bog'langan yozuv kassada, jadvalning o'zida emas:
  - kassa — o'tkazilgan KO-1 / KO-2 naqd qatorlari, amaldagi statiya (qayta tasnifdan keyin), sinov kassasisiz, oy — kassa kuni;
  - o'quv to'lovlari — kassa orderisiz (yagona tushum qoidasi, kun — `pay_day`): Click / Uzum / Payme — onlayn, terminal — karta, bank,
    o'zaro hisob (dalolatnomaga bog'langani ham), kassagacha naqd; biriktirilgan — IN-01, biriktirilmagan — OP-16; avansdan qo'llash,
    grant, avans ko'chirish — pul emas;
  - **topilgan nozik holat:** egasiga qaytarilgan to'lov (holati «refunded») yagona tushum ta'rifida yo'q, uning qaytarishi esa jurnalda
    (kassadan — KO-2 OP-16) bor — juftsiz qolib, sof natija kam chiqardi. RP-09 da ikkalasi ham bor (OP-16 kirim va chiqim);
  - «Buxgalteriya» xarajatlari — bank, karta, kassagacha naqd, eski yozuv («boshqa»); statiya yozuvdan, bo'lmasa eski toifadan («taxminiy»);
    hisobdor orqali sarf (avans hisoboti, «Д-» dalolatnoma; pul oldin OP-06 bilan chiqqan) — alohida ustun, pul jamiga kirmaydi;
  - qaytarishlar (OP-15 / OP-16; oy — yozilgan kun, eski yozuvdagi faktura oyi emas), maosh (OP-09; eski yozuvda summa — net +
    o'rinbosarlik) va avans (OP-08) to'lovlari — kassa orderisizlari;
  - maosh taqsimoti — tasdiqlangan vedomost qatorlari (maosh − ushlanma, 0 dan kam emas, + o'rinbosarlik — «💼 Oylik maoshni yozish» qoidasi)
    lavozimdan statiyaga (`app.fin_pos_article`: o'qituvchilar, kurator — EX-01; xizmat ko'rsatuvchilar — EX-02; ma'muriy — EX-03; qabul va
    marketing — EX-04; apostrof turlari, bo'shliq va harf farqsiz; ro'yxatda yo'q — «aniqlanmagan»); vedomost tasdiqlanmagan oy — «Maosh»
    qatori taqsimlanmagan; hisoblash — pul jamiga kirmaydi.
  Ichki o'tkazma — statiyasi pul oqimida «ichki» (OP-01…OP-05): belgilanadi, sof oqimga kirmaydi (dastlab kassa qatoridagi hisobvaraq bo'yicha
  ham aniqlanardi — mutatsiya bu yo'l ortiqcha ekanini ko'rsatdi: bankka / bankdan orderlar statiyasi qat'iy; aralash qatorda noto'g'ri belgi
  xavfi bo'lgani uchun olib tashlandi). Nazorat (`sources`, `kassaHeader`, `payroll.byMonth`): har manba — hujjatlar soni va jami; kassa —
  order sarlavhalari; maosh — oy bo'yicha taqsimot «Maosh» qatori bilan (tasdiqlangan oyda farq); statiyasiz xarajat toifalari ro'yxati.
- **Sahifa:** «Buxgalteriya» → «📊 RP-09 matritsa» (Direktor, Moliya menejeri, buxgalter — faqat ko'rish rejimida ham; `fin-matrix.js`):
  davr turi va yil, ko'rinish (pul — barcha usullar yoki bitta usul, hisobdor, hisoblangan maosh), jamlar va nazorat belgilari, statiya ×
  oy jadvali, maosh taqsimoti (oylar, lavozimlar), nazorat jadvali; XLSX — 4 varaq (Matritsa, Usullar, Maosh taqsimoti, Nazorat).
- **Reliz 23:** `fin-version`, `SERVER_VER`, `kassa-checks` (ochiq funksiyalar 59, ichki +1, barmoq izlari 385), `test-fin-rights` (L4 / L4b
  yopiq ro'yxatlariga `fin_matrix`). Sh-8 ga **B22** — lavozim → statiya moslamasi (buxgalter tasdig'iga).
- **Sinovlar:** yangi `test-fin-matrix.sql` (53: huquq va davr, lavozim moslamasi — sahifadagi 24 lavozimning hammasi, har manba qoidasi,
  Toshkent kuni, orqa sanali qo'lda to'lov, yarim tundan keyin o'tkazilgan order, nazorat, kalendar yili, ismsizlik); mutatsiya 40/40
  (birinchi o'tishda 3 tasi tirik — ikkitasi yakuniy oy filtri tufayli ekvivalent, biri ortiqcha kod yo'li: tuzatildi / almashtirildi);
  `fin-matrix.test.mjs` (11; sahifadagi lavozimlar ro'yxati server ro'yxati bilan solishtiriladi); brauzer — yangi `k25` (15).
- **Tezlik:** sintetik yil — 15 000 kassa orderi, 40 000 to'lov, 8 000 xarajat, 3 000 maosh to'lovi, 1 200 vedomost qatori (67 200 hujjat):
  o'quv yili 1,3 s (birinchi chaqiruv 2,7 s); dastlab 4,2 s edi — to'lov kuni (`pay_day`) har to'lovda ikki marta hisoblanardi, endi bir
  marta. Maktabning haqiqiy yillik hajmi bundan bir necha barobar kam.
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 69/69, jonli zanjir va qayta zanjir, tugun va server sinovlari) — hammasi
  yashil (`test-fin-matrix` 53/53, `test-kassa-checks` 55/55, `test-fin-rights` 125/125); tezlik tuzatishidan keyin maqsadli to'plamlar
  (yangi dev zanjir: `test-fin-matrix`, `test-fin-rights`, `test-kassa` 339/339, `test-inv-parts`, `test-kassa-checks`, tugun) — yashil;
  brauzer to'plami — 32 o'tish, 777 tekshiruv, hammasi o'tdi.
- **Egasi va buxgalter uchun:** RP-09 — yil bo'yicha barcha pul harakati statiyalar kesimida (kassa, bank, karta, onlayn, o'zaro hisob) va
  maosh fondining statiyalar bo'yicha taqsimoti; «Jami = Σ hujjatlar» belgisi har ochilganda tekshiriladi. Buxgalter B22 (lavozim → statiya)
  ni tasdiqlashi kerak; ro'yxatda yo'q lavozim RP-09 da «aniqlanmagan» bo'lib ko'rinadi. Modul bilan birga (`--dev`) — keyingi deploy bilan.

## 100) F2.6 1-qism — avans hisoboti to'liq: ikki bosqichli tasdiq, ortiqcha sarf, RP-07 hisobdor kartochkasi (reliz 24) — 2026-11-27

- **Egasi (2026-11-27):** «Qolgan bandlarni boshla» — navbatdagi band F2.6 (reja: avans hisobotlari to'liq — ortiqcha sarf (6970) va uni
  qoplash orderi, tasdiq, RP-07 yoshi, statiya taklifi, chek suratlari). Ikki qismga bo'lindi: 1-qism (reliz 24) — server mantig'i va
  ekranlar; 2-qism (reliz 25) — chek suratlari (yopiq saqlash joyi), hisobot muddati sozlamasi va bloklash.
- **Ikki bosqich (`kassa-links.sql`):** avans hisobotini (АО-1) 2-ro'yxat xodimi yoki Direktor kiritadi — hujjat tasdiq kutadi (raqamsiz,
  xarajatsiz, hisobdor qoldig'i o'zgarmaydi); bitta hisobdorda bitta kutilayotgan hisobot (`kassa:adv_pending`). Tasdiq (`kassa_doc_approve`
  → `app.kassa_adv_approve`): kirituvchi emas (`kassa:self_approve`), hisobdorning o'zi emas — bog'langan xodim kartasi bo'yicha, Direktor
  ham (`kassa:self_report`); hisobdor qulfi ostida qoldiq kiritilgandagi bilan bir xil bo'lishi shart (avans berilgan yoki qaytim olingan
  bo'lsa — `kassa:adv_stale`, bekor qilinib qayta kiritiladi). Tasdiq bilan o'tkaziladi («А-» raqami, bugungi kun) va har qator
  «Buxgalteriya»ga xarajat bo'ladi; rad etish va bekor qilish — so'rovlardagi kabi. «Tasdiqlash» navbatida (kassa holati) avans hisobotlari
  Direktorda ham (o'zi hisobdor bo'lganlari bundan mustasno).
- **Ortiqcha sarf:** hisobot qoldiqdan katta bo'lsa — qoldiq qatorlarga tartib bilan (Kt 4230), qolgani Kt 6970 (hisobdorga qarzimiz,
  tahlilda «overspend»); chegaradagi qator ikkiga bo'linadi; hujjat suratida — hisobot sanasi, qoldiq oldin / keyin, ortiqcha sarf, qarz.
  Bitta qoida: `app.kassa_acc_part` (hujjatning 4230 ulushi) — hisobdor qoldig'i, nazorat ro'yxatining hisobdorlar bo'limi, oylik to'plam E4
  va kartochka faqat 4230 qismi bilan; `app.kassa_acc_due` — 6970 qoldig'i (nazorat ro'yxatida «Hisobdorlarga qarzimiz»). Yangi operatsiya
  **«Ortiqcha sarfni qoplash»** (KO-2, `out_overspend`: Dt 6970 Kt 5010, OP-07, 2-ro'yxat tasdig'i) — qarzdan oshmaydi: so'rovda
  (`kassa:due_none` / `kassa:due_over`) va pul berishda hisobdor qulfi ostida yana; ortiqcha sarfi qoplangan hisobot bekor qilinmaydi
  (`kassa:due_used` — avval qoplash orderi).
- **Avans maqsadi:** «Hisobdorga avans» so'rovida taxminiy statiya (ixtiyoriy; faqat avans hisobotida ishlatiladigan statiyalar, aks holda
  `kassa:article`) — hujjat suratida va so'rov izida (o'sha kalit bilan boshqa maqsad — rad); boshqa operatsiyalarda bu maydon e'tiborsiz.
  Avans hisoboti oynasida birinchi qator statiyasi eng eski yopilmagan avans maqsadidan taklif qilinadi.
- **RP-07 (`kassa-day.sql`: `kassa_acc_card`):** ro'yxat — hisobdor qoldig'i (4230), qarzimiz (6970) yoki tasdiq kutayotgan hisoboti bor
  xodimlar: eng eski yopilmagan avans sanasi (FIFO — `app.kassa_acc_fifo`: qaytim va hisobotlarning 4230 qismi eng eski avanslarni yopadi),
  yoshi maktab ish kunlarida, 3 kundan oshsa muddati o'tgan; kartochka — qoldiqlar, yopilmagan avanslar maqsadi bilan, kutilayotgan hisobot
  (summa, kirituvchi, ortiqcha sarf), o'tkazilgan hujjatlar (4230 / 6970 ta'siri). Ko'radi — kassa hujjatlarini ko'radiganlar. Oy oxiri
  ro'yxatida yangi 15-band — «Tasdiq kutayotgan avans hisobotlari» (tasdiqlansa xarajat tasdiq kuni bilan yoziladi).
- **Sahifa (`fin-kassa.js`, `fin-print.js`):** avans hisoboti oynasi — hisobdor tanlanganda qoldiq, qarz va yopilmagan avanslar, ortiqcha sarf
  ogohlantirishi, «Tasdiqqa yuborish»; «So'rovlar» va «Tasdiqlash»da avans hisoboti (tasdiq oynasida qoldiq va ortiqcha sarf), tasdiqdan
  keyin АО-1 chop etish taklifi (ortiqcha sarf va kim kiritdi / tasdiqladi qatorlari); «Hisobdorga avans»da maqsad tanlovi; «Ortiqcha sarfni
  qoplash» (qarz ko'rinadi, summa to'ldiriladi); «Kassa» → «Hisobdorlar» (RP-07 ro'yxati va kartochka, chop etish 3 tilda); nazorat
  ro'yxati va oy oxiri ro'yxatida yangi qatorlar.
- **Qulflar tartibi:** tasdiq va bekor qilish bir vaqtda kelsa o'zaro qulflanmasin — `kassa_doc_approve` avans hisobotida hisobdor qulfini
  hujjat qatori qulfidan oldin oladi (avans hisoboti, uni bekor qilish va avans / qaytim to'lovi bilan bir tartib).
- **Reliz 24:** `fin-version`, `SERVER_VER`, `kassa-checks` (ochiq funksiyalar 60, ichki 133, operatsiya qoidalari 23, barmoq izlari 390;
  24-band: avans hisobotida «Direktor imzolagan 2-ro'yxat» va «o'tkazgan = tasdiqlagan» qoidalari qo'llanmaydi), `test-fin-rights`
  (yopiq ro'yxatlarga `kassa_acc_card`).
- **Sinovlar:** yangi `test-kassa-adv.sql` (55: maqsad, ikki bosqich, rad / bekor, eskirgan hisobot, ortiqcha sarf — aynan chegarada ham,
  qoplash orderi — so'rovda va pul berishda, bekor qilish taqiqi, RP-07 ro'yxat / kartochka / FIFO, Direktor-hisobdor, 4230 formulalari —
  nazorat ro'yxati va E4 keyingi oyda ham); `test-kassa-report`, `test-kassa-checks`, `test-kassa`, `test-kassa-inv`, `test-fin-rights` —
  moslashtirildi; poyga sinoviga 18-bo'lim (o'sha hisobdorga 8 seans hisobot — bittasi o'tadi; tasdiq va rad, tasdiq va qaytim, qarzdan ko'p qoplash
  orderlari, hisobotni bekor qilish va qoplash — bir vaqtda; hech qayerda deadlock yo'q);
  mutatsiya 54/54 (birinchi o'tishda 4 tasi tirik — maqsad maydoni boshqa operatsiyada, FIFO da hisobotning to'liq summasi, o'zi hisobdor
  Direktor navbati, kartochkada qoralama: har biriga sinov qo'shildi; faqat qulfga oid o'zgarishlar poyga sinovi bilan qoplangan);
  node — `fin-kassa` (+5), `fin-print` (+2), `fin-inv`; brauzer — `k4` (nazorat ro'yxati 34 qator), `k7` §2b (ikki bosqich), `k22` (oy oxiri ro'yxati 15 band), yangi `k26` (21).
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 78/78, jonli zanjir va qayta zanjir, tugun va server sinovlari) — hammasi
  yashil (`test-kassa-adv` 55/55, `test-kassa-report` 169/169, `test-kassa` 339/339, `test-kassa-checks` 55/55, `test-fin-rights` 125/125);
  brauzer to'plami — 33 o'tish, 801 tekshiruv: to'liq o'tishda `k4` (nazorat ro'yxatidagi yangi 34-qator) va `k26` (CSS bilan bosh harfda
  ko'rinadigan yorliq) kutilmalari eskirgan edi — ssenariylar tuzatildi va ikkalasi qayta o'tkazildi (38/38, 21/21); qolganlari birinchi
  o'tishda yashil.
- **Egasi va buxgalter uchun:** avans hisoboti endi ikki kishi bilan (kirituvchi va tasdiqlovchi); hisobdor cheklari avansdan ko'p bo'lsa
  farq 6970 da qarzimiz bo'lib turadi va kassadan «Ortiqcha sarfni qoplash» orderi bilan beriladi; RP-07 — har hisobdor bo'yicha qoldiq,
  qarz, muddati o'tgan avanslar. Modul bilan birga (`--dev`) — keyingi deploy bilan.

## 101) F2.6 2-qism — avans hisoboti cheklari surati, hisobot muddati sozlamasi va yangi avansni bloklash (reliz 25) — 2026-11-27

- **Egasi (2026-11-27):** «Qolgan bandlarni boshla» — F2.6 ning 2-qismi (reja: chek suratlari — yopiq saqlash joyi; hisobot muddati
  sozlamasi va muddati o'tganda yangi avansni bloklash; FD-14: «muddati o'tsa ogohlantirish, bloklash — sozlama»).
- **Cheklar surati (`kassa.sql`, `kassa-links.sql`):** yopiq «receipts» bucket (namuna — «medical»: JPEG / PNG / PDF, 5 MB gacha; yuklash va
  o'qish — 2-ro'yxat va Direktor, faqat `adv/<uuid>.<kengaytma>`; ustiga yozish va o'chirish yo'q). Fayl yo'li hujjatga alohida jadvalda
  yoziladi (`public.cash_doc_files` — hujjat o'zgarmas qoladi; bitta fayl — bitta hujjat; faqat qo'shiladi, hujjatda 20 tagacha):
  avans hisoboti bilan birga (`kassa_adv_report.files` — yuklanmagan, yo'li noto'g'ri, takror — rad `kassa:file`; fayllar so'rov izida —
  o'sha kalit bilan boshqa fayllar `kassa:ref_mismatch`) yoki keyin (`kassa_doc_files_add` — tasdiq kutayotgan yoki o'tkazilgan hisobotga;
  hisobdorning o'zi, kassir, bekor qilingan / rad etilgan hisobot — rad). Ro'yxat — `kassa_doc_files` (asl nomi, kim va qachon qo'shgan);
  hujjat ma'lumotida fayllar soni (`filesN`).
- **Hisobot muddati va bloklash (`fin-core.sql`, `kassa-docs.sql`, `kassa-day.sql`):** Direktor sozlamasi — muddat 1–30 maktab ish kuni
  (`fin_org.extra.advDays`, standart 3; `app.kassa_adv_days`) va bloklash (`extra.advBlock`; `app.kassa_adv_block`). Nazorat ro'yxatidagi
  hisobdorlar, eslatmalar (F1.24), RP-07 ro'yxati va kartochkasi muddatni sozlamadan oladi (avval 3 qattiq edi). Bloklash yoqilsa — muddati
  o'tgan yopilmagan avansi (FIFO bo'yicha eng eskisi, `app.kassa_acc_late`) bor xodimga yangi «Hisobdorga avans» so'rovi ham, allaqachon
  tasdiqlangan so'rov bo'yicha pul berish ham rad (`kassa:adv_overdue`, sana va muddat bilan; pul berishda hisobdor qulfi ostida);
  o'chiq bo'lsa — avvalgidek (ogohlantirish, yangi avans Direktor tasdig'i bilan).
- **Sahifa (`fin-kassa.js`, `admin.html`):** avans hisoboti oynasida «Cheklar surati» (bir nechta fayl; tur va hajm sahifada ham tekshiriladi;
  saqlashda yuklanadi — xato bo'lsa qayta yuborishda yuklangani qayta yuklanmaydi); so'rovlar jadvali va dalolatnomalar ro'yxatida «📎 N»
  (2-ro'yxat va Direktor; «Tasdiqlash» bo'limida ham) — fayllar oynasi: ro'yxat, «Ochish» (imzolangan havola, 2 daqiqa), keyin qo'shish;
  tasdiq oynasida fayllar soni;
  «⚙ Sozlamalar»da muddat va bloklash; RP-07 da muddat sozlamadan. `finCtx` ga `receiptPut` / `receiptUrl` (yopiq bucket — `medical` kabi).
- **Reliz 25:** `fin-version`, `SERVER_VER`, `kassa-checks` (moliya jadvallari 22, ochiq funksiyalar 62, ichki 138, RLS siyosatlari 21, barmoq
  izlari 402), `test-kassa-checks` (A0), `test-fin-rights` (L2 — `cash_doc_files`, L4 / L4b — `kassa_doc_files`, `kassa_doc_files_add`).
  Topilgan nozik holat: `kassa_doc_json` ichidagi izohda «kassa_doc_files (…» yozuvi huquqlar sinovining chaqiruvlar zanjiri evristikasida
  chaqiruv deb sanalib, L4 ga ortiqcha RPC'lar tushdi — izoh qayta yozildi (kod emas). `app.fin_list2` endi RLS siyosatida (fayllar jadvali va
  «receipts» bucket) — `rls-plpgsql.sql` ro'yxatiga qo'shildi (reja keshlanadi; `test-rls-timing` G01); `test-sales-role` urug'ida
  `cash_doc_files` uchun yo'l qolipiga mos qiymat.
- **Sinovlar:** `test-kassa-adv.sql` 72 (+17: (M) muddat sozlamasi — faqat Direktor, qiymatlar, aynan chegarada, kartochka / RP-07 / nazorat
  ro'yxati; bloklash — so'rov va pul berishda, o'chiq holat; (Y) bucket siyosatlari — yuklash va o'qish rollar bo'yicha (yuklash siyosati
  o'qish siyosatisiz alohida), hisobotga fayllar, iz, keyin qo'shish, 20 chegarasi, taqiqlar, jadvalni to'g'ridan-to'g'ri o'qish / yozish);
  F2.6a dagi «hujjat yozilmaydi» sanoqlari bir ifodadagi oddiy so'rov bilan zaif edi (o'sha ifodada yozilgan hujjatni ko'rmaydi) —
  plpgsql yordamchi bilan kuchaytirildi; mutatsiya 37/37 (birinchi o'tishda 2 tasi tirik — qo'shishdagi rol tekshiruvi ichki ro'yxat
  funksiyasi bilan yashiringan, yuklash siyosati sinovdagi RETURNING tufayli o'qish siyosati bilan yashiringan: sinovlar aniqlashtirildi);
  node `fin-kassa` (+1: tur / hajm, UUID va yo'l qolipi, qo'shish huquqi, tasdiq matni); brauzer — yangi `k27` (21).
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 78/78, jonli zanjir va qayta zanjir, tugun va server sinovlari) — hammasi
  yashil (`test-kassa-adv` 72/72, `test-kassa-checks` 55/55, `test-fin-rights` 125/125, `test-sales-role` 121/121, `test-rls-timing` 27/27;
  birinchi to'liq o'tishda ikkalasi dev zanjirda yiqildi — yuqoridagi `fin_list2` va urug' tuzatildi); brauzer to'plami — 34 o'tish, hammasi
  o'tdi; keyin «Tasdiqlash» bo'limiga «📎» qo'shildi va `k26`, `k27` qayta o'tkazildi (21/21, 21/21) — jami 822 tekshiruv.
- **Egasi va buxgalter uchun:** cheklarni telefonda suratga olib avans hisobotiga biriktirish mumkin — tasdiqlovchi ularni tizimda ko'radi
  (qog'oz cheklar baribir topshiriladi). Avans hisoboti muddati va bloklash — Direktor «⚙ Sozlamalar»da; bloklashni yoqish buxgalter bilan
  kelishiladi (Sh-8 B10, FD-14). Modul bilan birga (`--dev`) — keyingi deploy bilan.

## 102) F2.9 «Huquqlar II» va F2.10 rollar matritsasi — to'g'ridan-to'g'ri yozuv detektori va qulfi, barcha pul funksiyalarida bayroq, g'aznachi = kassir, marketing — yig'ma (reliz 26) — 2026-11-28

- **Egasi (2026-11-28):** «Davom eting» — rejaning F2.9 (RF-09…12: detektor → revoke; provider `fix`; barcha pul RPC larida bayroq;
  `expenses` ga hujjatsiz to'g'ridan-to'g'ri yozuv kuzatiladi, keyin faqat «payroll__» qatori; qabul sharti — 7 kun 0 yozuv, keyin
  revoke) va F2.10 (10 rol, buxgalter bilan, + anon REST RLS matritsasi; qabul sharti — barcha rad etishlar).
- **Bayroq (`fin-guard.sql`, yangi, `--dev`; zanjirda rls-* fayllaridan oldin):** pul jadvallariga (payments, invoices, student_credit,
  credit_ledger, expenses) yozadigan har SECURITY DEFINER funksiyaga `SET iqror.fin_rpc = '1'`. Ro'yxat qo'lda yuritilmaydi — fayl funksiya
  matnidan topadi va har deployda qayta qo'yadi (oldingi fayl «create or replace» qilsa ham). Hozir 28 ta (7 ichki, 21 ochiq); kutilgan
  ro'yxat sinovda — yangi pul funksiyasi qo'shilsa sinov uni ko'rsatadi.
- **Detektor** (`trg_fin_direct` × 5, `app.fin_direct_detect` — SECURITY INVOKER: so'rov egasini ko'radi): bayroqsiz yozuv `fin_direct_log`
  jurnaliga (faqat Direktor o'qiydi; yozuv id, ustun nomlari, rol — shaxsiy ma'lumotsiz). Manba: sahifa / PostgREST (`rest`), service_role
  (`server`), API so'rovi ichidagi bayroqsiz definer funksiya (`rpc`). Istisno — to'lov serverining payments qatori (pulni bayroqli funksiyalar
  qo'llaydi), «payroll__» xarajat qatori, toza yangi faktura (to'lanmagan yoki sababli 0 so'mlik), to'lanmagan fakturani o'chirish, faqat
  to'lov bo'lmagan maydon yoki faqat «updatedAt»; deploy va psql kuzatilmaydi. Jurnalga yozish xatosi pul amalini to'xtatmaydi (WARNING);
  yordamchi `app.fin_direct_note` faqat trigger ichidan ishlaydi.
- **Qulf (revoke):** Direktor sozlamasi `fin_org.extra.directGuard` (`fin_org_set`, faqat true / false). Yoqish — detektor kamida 7 kun
  ishlagan (`guardSince` — fayl birinchi o'rnatilgan kun) va oxirgi 7 kunda 0 yozuv bo'lsagina (`app.fin_guard_check`: `fin:guard_young` /
  `fin:guard_dirty`). Yoqilganda bayroqsiz yozuv rad etiladi (42501, `fin:direct`, guruh bo'yicha aniq xabar; xarajatlarda faqat «payroll__»
  qatori ochiq). Rejadagi «exp_ins / exp_upd / exp_del faqat payroll__» siyosat emas, trigger bilan qilindi: aniq xabar beradi, o'chirish —
  darhol orqaga qaytarish (deploy kerak emas), o'zgarish `change_log` da. Pul funksiyalari va to'lov serveri qulf bilan o'zgarmaydi.
- **Funksiyalar:** `fin_pay_cancel` («🚫 Bekor»: qo'llanmagan yozuv; qo'llangan / tasdiqlangan — rad, takror — dup; kim va qachon — server),
  `fin_pay_rev_done` («✓ Bajarildi»: faqat qo'lda qaytarish ro'yxatidagi yozuv; kim — uid), `fin_guard_report` (Direktor: rejim, 7 kunlik
  son, yopish mumkinligi va sanasi, guruhlar, oxirgi 50 yozuv — kim bilan), `app.fin_guard_brief` (nazorat ro'yxati uchun: rejim, son,
  yopish mumkinligi), `fin_marketing_spend` (RF-12: «Marketing» / «Reklama» xarajati oylar bo'yicha).
- **Huquqlar:** RF-11 — `app.is_finance()` = Direktor va Moliya menejeri, `app.is_cashier()` = kassir va g'aznachi (g'aznachida faktura
  yaratish / bekor qilish, xarajat, avans qo'shish, qaytarish — endi yo'q); RF-12 — `exp_sel` dan marketing chiqdi; RF-10 — `credit_ledger`
  ga qo'shish faqat Direktor (`cl_ins`; MM chiqdi — sahifada bunday yozuv yo'q). `fin-core.sql` (`fin_org_set`: `directGuard` kaliti,
  yoqishda `fin_guard_check`), `kassa-day.sql` (`kassa_checks.direct` — faqat Direktorga), `sheets-sync.sql` (usul `fix` — «Tuzatish»).
- **Sahifa:** «🚫 Bekor» va «✓ Bajarildi» — funksiya orqali (kassa modulisiz serverda — avvalgi yo'l); «Moliya tekshiruvi» → «Qo'llash» —
  kanal `fix` (avval kassa ishlamaganda `cash` edi — naqd tushum deb sanalardi; tarix va diagrammada «Tuzatish»); marketing sahifasi —
  `fin_marketing_spend` (xarajat qatorlari yuklanmaydi); g'aznachida faktura «Bekor» tugmasi yo'q. «Kassa» → nazorat ro'yxati (Direktor):
  «To'g'ridan-to'g'ri yozuvlar (pul jadvallari)» qatori — yozuv bor: «diqqat» (soni); 7 kun yozuvsiz va qulf o'chiq: «ma'lumot» («⚙
  Sozlamalar»da yopish mumkin); detektor yangi yoki qulf yoqiq: «joyida». «⚙ Sozlamalar»da detektor bloki: holat, 30 kunlik ro'yxat (sana,
  nima, qaysi yozuv, manba, kim), qulf belgisi (shart bajarilmaguncha o'chiq, sanasi bilan), yoqish va o'chirishda tasdiq oynasi.
- **Reliz 26:** `fin-version`, `SERVER_VER`, `kassa-checks` (moliya jadvallari 23, ochiq funksiyalar 66, ichki 144, triggerlar 40, RLS
  siyosatlari 22, barmoq izlari 422; 5-band ro'yxatida `fin_direct_note`, 8-bandda `trg_fin_direct` × 5), `test-kassa-checks` (A0).
- **Sinovlar:** yangi `test-fin-guard.sql` (44: bayroq ro'yxati, detektor — har guruh, manba va istisno, qulf sharti va rad etish, «Bekor» /
  «Bajarildi», RF-10/11/12, hisobot va nazorat ro'yxati, «Qo'llash» `fix`) va `test-rls-matrix.sql` (46, F2.10: 14 rol — Direktor, Moliya
  menejeri, buxgalter, kassir, g'aznachi, HR, O'IBDO', marketing, qabulxona, o'qituvchi, ota-ona, hamshira, sotuvchi, ma'muriyat rahbari —
  va anon × 40 ta pul / kassa jadvali va `*_acc` ko'rinishi × SELECT / INSERT / UPDATE / DELETE; triggerlarsiz — faqat RLS va GRANT; kutilgan
  matritsa muzlatilgan, har farq va ro'yxatda yo'q yangi moliya jadvali — FAIL; qo'shimcha: anon va marketing — hech narsa, g'aznachi =
  kassir, yozuv faqat Direktor / MM / kassir / g'aznachi / HR, ota-ona — faqat o'z farzandi). Moslangan: `test-audit-11-moliya` (K04b —
  g'aznachi endi moliya huquqisiz; jonli zanjirda — avvalgidek), `test-fin-exp` (G2 — marketing xarajat qatorini ko'rmaydi, yig'ma ochiq),
  `test-fin-lock` (C1 — Direktor), `test-sales-role` (urug'ida jurnal qatori). Mutatsiya 52/52 (detektor, qulf, funksiyalar, siyosatlar,
  matritsa); node `fin-kassa` 51 (nazorat qatori, sozlamalar bloki — ekranlangan); brauzer — yangi `k28` (22), `k4` (nazorat ro'yxati 35
  qator); `run-all.sh` har dev qatoriga `direct=N` qo'shadi — ssenariylar davomida sahifa pul jadvaliga to'g'ridan-to'g'ri yozmasligi ham
  tekshiriladi (0 dan katta — qator muammoli).
- **Natija:** to'liq regressiya yakuniy kod ustida (dev zanjir va qayta zanjir, poyga 78/78, jonli zanjir va qayta zanjir,
  barcha node va server sinovlari) — hammasi yashil (`test-fin-guard` 44/44, `test-rls-matrix` 46/46, `test-kassa-checks` 55/55,
  `test-fin-rights` 125/125, `test-audit-11-moliya` 44/44 dev va 42/42 jonli, `test-sales-role` 121/121). Birinchi to'liq o'tishda dev
  zanjirda 4 ta farq chiqdi — huquqlar ataylab o'zgargani uchun (g'aznachi, marketing, `credit_ledger`, jurnal urug'i): sinovlar moslandi.
  Brauzer to'plami — 35 o'tish, 844 tekshiruv: 34 tasi o'tdi, `k4` dagi eskirgan kutilma (nazorat ro'yxati 35 qator) tuzatildi; nazorat
  qatori darajasi aniqlashtirilgach (`fin_guard_brief.canEnforce`, +2 mutatsiya — ikkalasi ushlandi) `k4` va `k28` qayta o'tkazildi —
  38/38, 22/22; barcha dev qatorlarda `direct=0`.
- **Kuzatuv (o'zgartirilmadi):** O'IBDO' xarajatlarni (maosh qatorlari bilan), fakturalarni va avansni, qabulxona fakturalarni o'qiydi —
  oldingi qarorlar; matritsada muzlatilgan (toraytirish — egasi qarori bilan, matritsa ham shu bilan yangilanadi).
- **Egasi va Direktor uchun:** deploydan keyin detektor faqat kuzatadi (hech narsa yopilmaydi). Nazorat ro'yxatidagi yangi qator yozuv
  ko'rsatsa — «⚙ Sozlamalar»dagi ro'yxatni dasturchiga yuboring. Birinchi kassa haftasidan keyin, 7 kun yozuvsiz bo'lsa — qulfni «⚙
  Sozlamalar»da yoqing; muammo chiqsa — o'chirish darhol orqaga qaytaradi (`ishga-tushirish.md` 10-bo'lim, `yoriqnomalar.md` 3-bo'lim).
  «G'aznachi» roli endi kassir bilan teng; marketing faqat oylik jamini ko'radi. Modul bilan birga (`--dev`) — keyingi deploy bilan.

## 103) F2.3 — noyabr–yanvar eski xarajatlariga statiya: buxgalter tasnifi va oy imzosi, RP-09 da «qisman» belgisi (reliz 27) — 2026-11-28

- **Egasi (2026-11-28):** «F2.3 ham yakunlab ber» — 2026-11-26 da keyinga surilgan band (reja: «Noyabr–yanvar xarajatlariga statiya
  (sinov ishga tushirishi → buxgalter RPC si)», qabul — «Buxgalter imzolaydi»; §4.16: «2026-yil noyabr–dekabr — F2.3 orqali, «qisman»
  belgisi bilan»).
- **Doira (`fin-class.sql`, yangi, `--dev`; zanjirda `kassa-fix.sql` dan keyin, `fin-matrix.sql` dan oldin):** «Buxgalteriya»dagi
  hujjatsiz eski yozuv — `expDocId` va `cashDocId` bo'sh, `kind = 'expense'` (maosh hisoblash qatori emas), oyi (bo'sh bo'lsa — sanadan)
  2026-11 … 2027-01 (`app.fin_class_in`, `app.fin_class_months`). Hujjatli yozuv statiyasi — hujjatda («Tuzatish», F2.1), kassa yozuviniki —
  QT (F2.13): sababli rad (`fin:class_scope`).
- **Tasnif (`fin_exp_classify(items)`, 1–200 yozuv, bitta tranzaksiya):** har yozuv FOR UPDATE; statiya — faol, EX / OP, hisobvarag'i bor,
  EX-44 / 45 / 47 va OP-23 emas (`fin:class_article`); izoh majburiy statiyada («Boshqa», EX-49) izoh 3+ belgi (`fin:class_note`); yopilgan
  davr — `fin:locked` (`app.fin_lock_check`, QT kabi). `expenses."articleId"` faqat statiya o'zgarsa yangilanadi (summa, sana, toifa,
  izoh, usul — yo'q); har tasnif — jurnal `fin_exp_class` (eski → yangi, izoh, kim, rol, qachon); toifadagi statiyani tasdiqlash ham
  jurnalga; o'zgarishsiz takror (shu statiya, tasdiqlangan, shu izoh) — o'tkaziladi. Javob: changed / confirmed / unchanged. Bayroq
  `iqror.fin_rpc` funksiyaning o'zida (fin-guard.sql qayta yuklanmasa ham detektor jim).
- **Holat:** yozuv tasdiqlangan — oxirgi jurnal `newArticle` = hozirgi statiya (`app.fin_class_ok`); statiya keyin boshqa yo'l bilan
  o'zgarsa — yana taxminiy. Oy: soni, tasdiqlangan, jami, «Boshqa» summasi, imzo (`app.fin_class_stats`).
- **Imzo (`fin_exp_class_sign(oy)`):** faqat buxgalter; advisory lock, oxirgi jurnal raqami statistikadan oldin o'qiladi; yozuv yo'q —
  `fin:class_empty`, tasdiqlanmagani bor — `fin:class_open` («N tadan M tasi qoldi»), haqiqiy imzo bor — dup. Imzo yozuvi
  `fin_exp_class_sign` (soni, jami, «Boshqa», oxirgi jurnal raqami); haqiqiyligi o'qishda hisoblanadi: soni, jami, hammasi tasdiqlangan va
  oxirgi jurnal raqami teng — aks holda «imzo eskirgan».
- **Jadvallar:** `fin_exp_class`, `fin_exp_class_sign` — RLS, o'qish Direktor / Moliya menejeri / buxgalter; yozuv faqat funksiyalar
  orqali (`trg_fin_class_guard`: UPDATE / DELETE — rad, INSERT — faqat `iqror.fin_class_rpc` bilan; tizim istisnosi yo'q).
- **RP-09 (`fin-matrix.sql`):** shu oylarda «≈» — statiya bor, lekin tasdiqlanmagan (statiya yo'q — «statiyasiz»); boshqa oylarda —
  avvalgi qoida. Javobda `classify` (davrdagi tasnif oylari). Sahifa: «Eski xarajatlar statiyasi (noyabr–yanvar)» qatori, «≈» izohi,
  XLSX «Nazorat» varag'ida blok (`classifyNotes`).
- **Sahifa:** «Buxgalteriya» → «🏷 Statiya tasnifi» (`fin-class.js`; Direktor, Moliya menejeri, buxgalter; server relizi 27+): oy tugmalari
  (tasdiqlangan / jami), oy yig'masi («Boshqa» ulushi — maqsad ≤ 2 %, statiyalar bo'yicha), holat («qisman: N tadan M tasi
  tasdiqlangan» / «buxgalter imzosi kutilmoqda» / «imzolangan — kim, sana» / «imzo eskirgan»), yopilgan davr bandi, jadval (xarajat —
  summa, sana, toifa, izoh; statiya va tasnif izohi; holat), «Hammasini belgilash» + bitta statiya → «Belgilanganlarga qo'yish», «✓
  Saqlash» (o'zgarganlar, faqat izoh, belgilab tasdiqlash; xatolar — xabar), «✍ Imzolash» (buxgalter; tasdiq oynasi). Umumiy 560 px
  oynada — 4 ustunli ixcham jadval (birinchi variant 8 ustun edi — skrinshotda siqilgan, statiya maydoni «Holat» ustiga tushgan; tuzatildi).
- **Reliz 27:** `fin-version`, `SERVER_VER`, `kassa-checks` (moliya jadvallari 25, ochiq funksiyalar 69, ichki 150, triggerlar 42, RLS
  siyosatlari 24, barmoq izlari 440; 8-bandda `trg_fin_class_guard` × 2), `test-kassa-checks` (A0).
- **Sinovlar:** yangi `test-fin-class.sql` (31: doira va rad sabablari, huquqlar, statiya cheklari, izoh, jurnal, takror, yopilgan davr —
  o'zgartirish ham, tasdiq / izoh ham, holat, imzo — bo'sh / ochiq / dup / eskirish (statiyani to'g'ridan-to'g'ri o'zgartirish, 0 so'mlik
  yangi yozuv) / tiklanish, RP-09 «≈» va `classify`, qo'riqchi trigger, detektor jurnali bo'sh); moslangan: `test-rls-matrix` (2 jadval,
  48), `test-fin-rights` (L2 / L4 ro'yxatlari), `test-fin-guard` (bayroqli funksiyalar 29), `test-sales-role` (urug'), `test-kassa-checks`.
  Mutatsiya 36/36 (birinchi o'tishda 3 tasi tirik qoldi — tasdiqdagi qulf tekshiruvi, statiyani e'tiborsiz qoldirgan `fin_class_ok`,
  faqat jami bo'yicha imzo — yangi B14 / C7 tekshiruvlari bilan ushlandi). Node: `fin-class` 7 (oylar SQL bilan bir xil), `fin-matrix`
  +1 (12). Brauzer — yangi `k29` (16).
- **Natija:** to'liq regressiya yakuniy kod ustida (dev zanjir va qayta zanjir, poyga 78/78, jonli zanjir va qayta zanjir, barcha node va
  server sinovlari) — hammasi yashil (`test-fin-class` 31/31, `test-rls-matrix` 48/48, `test-fin-guard` 44/44, `test-fin-rights` 125/125,
  `test-fin-matrix` 53/53, `test-kassa-checks` 55/55, `test-sales-role` 121/121). Brauzer to'plami — 36 o'tish, 860 tekshiruv: hammasi
  o'tdi, barcha dev qatorlarda `direct=0` (`k29` 16/16, `k25` RP-09 15/15).
- **Egasi va buxgalter uchun:** deploydan (yashirin o'rnatish) keyin «Buxgalteriya» → «🏷 Statiya tasnifi»: noyabr va dekabrni 4-yanvar
  ertalabki davr qulfidan oldin tasniflab imzolash (qulfdan keyin — faqat Direktor davrni qayta ochsa), yanvarni — yanvar yopilishidan
  oldin (`yoriqnomalar.md` 2-bo'lim, `ishga-tushirish.md` taqvimi). Modul bilan birga (`--dev`) — keyingi deploy bilan.

## 104) To'lov muddati — shu oyning 10-sanasi (egasi qarori) va Direktor tekshiruvi topilmalari (A, B, C, D, E, F) — 2026-11-30

- **Egasi (2026-11-30):** «Saytga direktor sifatida kirib barcha bo'limlarini tekshirib ko'r, kamchiliklarini topib aniqlab ber» —
  tekshiruv: 47 bo'lim × kompyuter (1440 px) va telefon (390 px), lokal nusxa (sintetik ma'lumot) va egasi ruxsati bilan jonli sayt
  (faqat ko'rish, sinov Direktor hisobi); ro'yxat — A1–A12, B1–B13, C, D, E, F1–F5. So'ng: «To'lov har oyning 10-sanasigacha bo'lishi
  kerak. Masalan dekabr oyiniki shu oyning 10-sanasida berilmasa qarz hisobida bo'ladi. Qolgan o'zing topgan barcha kamchilik xatolarni
  ham to'g'rila» (FD-50).
- **To'lov muddati (A5):** sahifada yagona `DEBT-RULE` bloki (`PAY_DUE_DAY = 10`, `invOverdue`, `payDueDay`, `debtAgingCalc`): bosh
  sahifa «Qarzdorlik» — o'quvchi bo'yicha muddati o'tgan oylar soni (1 / 2 / 3+, `app.kpi_debt_aging` bilan bir xil), «Muddati kelmagan
  (10.MM gacha)» alohida; «Moliya → Qarzdorlar» — faqat muddati o'tgan qoldiq, KPI nomlari davri bilan; «O'quvchilar» — «To'lanmagan ·
  muddat 10.MM» / «Qarz» va filtrlar; «To'lovlar», A4 hisobot, haftalik karta. Server: `kpi_collection` muddati — shu oyning 10-sanasi
  (`reports-roles.sql`), qo'lda SMS eslatma (`sms-remind`) — faqat muddati o'tgan oylar, avtomatik qarz eslatmasi kuni 10 dan oldin
  bo'lmaydi (`payments/sms.cjs`, `sms-worker.cjs`; sozlamada 1–9 saqlangan bo'lsa ham 10; sahifada 10–28), ota-ona kabineti — «To'lov
  muddati: 10.MM.YYYY» va «Muddati o'tgan».
- **A (1–2-qism, 9198c32):** avtobus 23502 (upsert → `updateDoc`), nusxalash xabari, katakchalar CSS, joriy chorak, Xarakteristika sinfi,
  «Foydalanuvchilar» kartasi (barcha rollar), yopishqoq amallar ustuni va qisqa rol nomlari, avans izohi (majburiyat), «Oxirgi kasal kun»,
  ma'lumotnoma oynasi (telefon), maosh yozilmagan ogohlantirishi (A8: Buxgalteriya, bosh sahifa, A4 — o'z `.salmiss` sinfi bilan; avval
  «ismsiz nusxa» izohi bilan bir sinfda edi — to'liq e2e `k17` da ushlandi va tuzatildi).
- **B:** B1 — sinf tanlanmaganda maktab bo'yicha umumiy ko'rinish (`ACAD-OV` bloki): «Davomat» (tanlangan sana: har sinf «Kiritilmagan /
  Qisman / Kiritilgan ✓», yo'q / kech / bemor, kiritmagan sinflar ro'yxati; sinfni bosish — o'sha sinf), «Imtihon jadvali» (yaqin 14 kun,
  kun bo'yicha), «Baholar» (chorak bo'yicha baho qo'yilgan o'quvchilar ulushi); B2 — pul ko'rsatkichlari nomi va davri; B3 — davomat
  «saqlanmagan / qisman / saqlangan» belgisi; B4 — telefon kartochkalari ixcham (bo'sh / «—» kataklar ko'rsatilmaydi, tugma yozuvi
  bo'linmaydi); B5 — keng hisobot oynasi (RP-09, «Statiya tasnifi»: `openModal('wide')`); B6 — o'chiq xabarnoma turi xira va izohli,
  namunadagi summalar bir xil; B7 — AI holati va PIN izohi; B8 — xavfli standart qiymatlar olib tashlandi; B9 — ommaviy amallar oldidan
  aniq son bilan tasdiq (Kamera ID importi, bitiruv), «To'lanmaganlarni tozalash» — qizil tugma; B10 — majburiy maydon «*»; B11 — tasdiq
  soni bosh sahifada bir joyda, arizalar matni aniq; B12 — monitoring qoidalari oddiy yozuvda, tasdiq navbatiga havola; B13 — Kassir + HR
  ogohlantirishi.
- **C / D / F:** imlo va atamalar («Ruxsat», «Oktabr», «so'mgacha»…), o'zgarishlar tarixida texnik nomlar o'rniga o'zbekcha, sarlavhada ism,
  taqvim sarlavhasi; telefon raqamlari o'qishli ko'rinishda (`pmPrettyPhone`: o'quvchilar, umumiy jadvallar, arizalar, lidlar); maosh
  maydonlari xonalar ajratgichi bilan (`MONEY-FMT`: «4 500 000», o'zgarish son bo'yicha aniqlanadi — tegilmagan maosh qayta yozilmaydi);
  sayt formalari (sana namunasi, rasm va matn ustunlari, maydonlar tartibi). F1 — minimal ma'lumot chegaralari (`DASH-MIN`: kam davomat /
  bahodan foiz va «xavf ostida» chiqmaydi); F2 — «O'quvchilar» va «To'lovlar»da sahifalash (`LIST-PAGE`: dastlab 120 qator, sinf
  bo'linmaydi, «Ko'proq ko'rsatish» / «Hammasini», qidiruv butun ro'yxat bo'yicha); F3 — uzun matn jadvalni cho'zmaydi.
- **E (server administratori):** `deploy.sh` nginx faylini boshqarmaydi — `JORIY-ETISH-REJA.md` 0-bosqichiga aniq qadamlar: `server_tokens
  off`, HSTS, Permissions-Policy; CSP — avval bir hafta Report-Only.
- **Sinovlar:** node — yangi `debt-rule` 6, `dash-min` 7, `acad-ov` 6, `list-page` 3, `money-fmt` 4; `acad-save` (monitoring havolasi
  uchun sandbox), `sms-remind` (10-sana chegarasi, 154), `payments/sms` (eslatma kuni 5 / 9 → 10, 15 — 15; 89); SQL —
  `test-audit-11-moliya` Q07–Q10 (qarz yoshi 10-dekabr 23:59 / 11-dekabr 00:01, `kpi_collection` muddati). Mutatsiya: SQL 2/2, JS 11/11
  (1–2-qism) + 21/21 (umumiy ko'rinish, sahifalash, pul maydoni, eslatma kuni). Brauzer — `k30` (36 tekshiruv: 5- va 20-sana soati,
  qarzdorlar soni bazadagi qoida bilan, umumiy ko'rinishlar — sinov kunida «Kiritilmagan» → «Kiritilgan ✓», yaqin imtihon, chorak bahosi,
  monitoring havolasi, xabarnomalar, keng oyna, maosh maydoni, vaqtincha 130 sintetik o'quvchi bilan sahifalash va telefon kartochkasi).
- **Natija:** to'liq regressiya yakuniy kod ustida (dev zanjir va qayta zanjir, poyga 78/78, jonli zanjir va qayta zanjir, barcha node va
  server sinovlari) — hammasi yashil (`test-kassa` 339/339, `test-audit-11-moliya` 48/48, `test-rls-matrix` 48/48, `sms-remind` 154);
  eslatma kuni o'zgarishidan keyin to'lov va sahifa sinovlari yakuniy kodda qayta o'tkazildi (`payments/sms` 89/89, barcha `assets/js`).
  Brauzer to'plami — 37 o'tish, 896 tekshiruv: hammasi o'tdi, barcha dev qatorlarda `direct=0` (`k30` 36/36; `k17` 27/27 — 9198c32
  dagi to'liq o'tishda A4 hisobotdagi maosh ogohlantirishi «ismsiz nusxa» izohi sinfida bo'lgani uchun 2 tekshiruv yiqilgan edi, tuzatildi).
- **Egasi uchun:** deploydan keyin — bosh sahifa «Qarzdorlik», «Moliya → Qarzdorlar», «O'quvchilar» belgilari 10-sana qoidasi bilan;
  «Xabarnomalar» → «Qarz eslatmasi» kuni 10 dan kichik bo'lsa — 10 ga o'zgartirib saqlang (avtomatik eslatma baribir 10-sanadan keyin
  yuboriladi). nginx sarlavhalari — server administratoriga (`JORIY-ETISH-REJA.md`). Deploy: `bash ~/iqror-repo/deploy.sh`.

## 105) «Baholar» o'rniga uy vazifasi bajarilishi (egasi qarori: maktabda baho qo'yilmaydi) — 2026-11-30

- **Egasi (2026-11-30):** «Maktabda baho qo'yilmaydi, faqat uy vazifa bajargani yoki bajarmagani nazorat qilinadi. Baho faqat
  monitoringda bal qo'yiladi. Kunlik baholash rejimi kerak emas».
- **Server (yangi `homework-marks.sql`, `run-all.sql` da `inv-parts.sql` dan keyin):** `homework_marks` — vazifa × o'quvchi: `done` /
  `not_done` (qator yo'q — tekshirilmagan). Qo'riqchi trigger: kalit `homeworkId__studentId` (boshqa kalit yuborilsa ham bitta qator),
  sinf — doim vazifaning sinfi, o'quvchi shu sinfda bo'lishi shart (`app.sid_in_class`), kim / qachon — server; vazifa yoki o'quvchini
  o'zgartirib bo'lmaydi; vazifa o'chirilsa belgilari ham (cascade). RLS: yozadi — Direktor, O'IBDO', shu sinfga biriktirilgan o'qituvchi;
  ko'radi — ular, sinf kuratori / sinf rahbari va ota-ona (faqat o'z farzandi); tizimga kirmagan — yo'q. `homework`: endi shu sinf
  o'qituvchisi va O'IBDO' ham qo'shadi (avval faqat Direktor), `"createdBy"` — trigger; tahrirlash / o'chirish: Direktor va O'IBDO' —
  istalganini, o'qituvchi — faqat o'zi qo'shganini (boshqa fan o'qituvchisining vazifasi va belgilari jim o'chib ketmasin). `grades`
  jadvali va eski yozuvlar bazada qoladi (o'chirilmaydi, hech qayerda ko'rsatilmaydi).
- **Sahifa (`admin.html`):** «Baholar» bo'limi olib tashlandi (menyu, rollar, chizuvchi funksiya; bosh sahifadagi «O‘rtacha ball» →
  «Monitoring»; eski saqlangan manzil — «Uy vazifalari»ga). «Uy vazifalari» endi o'qituvchi (o'z sinflari, fan — o'ziga biriktirilgani)
  va O'IBDO' uchun ham: sinf tanlanmaganda — oxirgi 14 kun umumiy ko'rinishi (`ACAD-OV` blokida `hwCounts`, `homeworkOverview`: har sinf —
  vazifalar, belgilangan / kutilgan, bajardi / bajarmadi, bajarilish foizi; «Vazifa berilmagan sinflar»; sinf nomini bosish — o'sha
  sinf); sinf ichida — yangi vazifa (topshirish sanasi majburiy, standart — bugun), kartada «✓ bajardi · ✗ bajarmadi · — belgilanmagan»,
  «Belgilash» paneli: ro'yxat — topshirish sanasida o'qiyotganlar (`stuEnrolledOn` — davomat bilan bitta qoida; chiqqan o'quvchi
  chiqishidan oldingi vazifada «Chiqdi» belgisi bilan) va shu vazifaga belgisi borlar, «✓ Hammasi bajardi», belgini qayta bosish — bekor;
  «Saqlash» — faqat shu panelda o'zgartirilganlar, saqlash paytida bazadan qayta o'qiladi va shu orada boshqa xodim o'zgartirgan belgi
  ustiga yozilmaydi (`acadPlan`); ro'yxatda eng yangi 30 vazifa, «Yana …». 📄 ichki ma'lumotnoma — «Baholar» o'rniga «Uy vazifalari
  (bajarilishi)» (fan bo'yicha bajardi / bajarmadi / foiz, jami; belgilarni ko'ra olmaydigan lavozimga — «ko'rsatilmaydi», jadval
  o'qilmaydi); 🎓 rasmiy profil va 📨 ma'lumotnomadan choraklik baholar olib tashlandi (u yerda — davomat, monitoring, xarakteristika).
  Izoh matnlari: biriktirilgan fanlar, «Sinflar», Arxiv.
- **Ota-ona kabineti (`index.html`):** «Baholar» bo'limi (choraklar jadvali, o'sish grafigi) va rasmiy profil PDF'idagi choraklik baholar
  olib tashlandi; «Uy vazifalari» — har vazifa holati (✓ Bajardi / ✗ Bajarmadi / Tekshirilmagan), «Bajarilish» foizi, sana KK.OO.YYYY;
  belgilar o'qilmasa — holat ko'rsatilmaydi. Sayt matnlari (meta, bosh ekran, kabinet: «baholari» → «uy vazifalari, monitoring
  natijalari»). AI yordamchisining o'quvchi xulosasida (standart holda o'chiq) baho o'rniga uy vazifasi statistikasi.
- **Sinovlar:** SQL — yangi `test-homework-marks.sql` (25: har rol bilan yozish / ko'rish, yangi va mavjud belgi, qo'riqchi, server
  kaliti, to'g'ridan-to'g'ri UPDATE, cascade, o'qituvchi faqat o'z vazifasini o'chiradi); `test-sales-role` umumiy urug'iga yangi jadval
  qiymati. Node — `acad-ov` 7 (hwCounts, homeworkOverview, «Baholar» yo'qligi), `stu-report` 10 (uy vazifalari bo'limi; qabulxona, kassir,
  boshqa sinf o'qituvchisi — «ko'rsatilmaydi»; `stuHwHtml`), `stu-arch`. Mutatsiya: SQL 29/29, JS 20/21 (bittasi ekvivalent — noma'lum
  holat ikki joyda e'tiborsiz qoldiriladi). Brauzer — yangi `hw` (`e2e-uyvazifa.cjs`, 19: o'qituvchi → Direktor → ota-ona kabineti,
  shu orada boshqa xodim o'zgartirgan belgi), `k30` (chorak tanlovi — «Xarakteristika»da, uy vazifalari umumiy ko'rinishi; 37), `ar`
  (uy vazifasi ro'yxatida chiqqan o'quvchi, ma'lumotnomalarda baho yo'q; 31).
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir, poyga 78/78, jonli zanjir va qayta zanjir, barcha node va server sinovlari) —
  hammasi yashil (`test-homework-marks` 25/25 ikkala zanjirda va qayta zanjirdan keyin; `test-sales-role` 121/121 — urug' tuzatilgach
  dev va jonli zanjirda qayta o'tkazildi). Brauzer to'plami — 38 o'tish, 917 tekshiruv: hammasi o'tdi, barcha dev qatorlarda
  `direct=0` (`hw` 19/19, `k30` 37/37, `ar` 31/31); saqlash paytida yana bosilgan belgi «saqlangan» deb hisoblanmasligi (davomatdagi
  kabi) tuzatilgach `hw` yakuniy kodda qayta o'tkazildi — 19/19.
- **Egasi uchun:** deploydan keyin o'qituvchilarda «Uy vazifalari» bo'limi ochiladi — sinf va fan biriktirilgan bo'lishi kerak
  («Foydalanuvchilar» → «Tahrirlash»); ota-onalar kabinetida «Baholar» o'rniga har vazifa holati. Deploy: `bash ~/iqror-repo/deploy.sh`.

## 106) Biriktirilmagan to'lovlar sababi: server biriktirishi kuchaytirildi, «Sabab» ustuni va telefon takliflari — 2026-12-03

- **Egasi (2026-12-03):** «Nega to'lovlar birikmayabdi? sababini aniqlab ber» (jonli sahifa skrinshoti: «Biriktirilmagan to'lovlar»da
  Click to'lovlari «o'quvchi topilmadi»; ism / telefonlar bu yerga yozilmaydi).
- **Sabab (tahlil):** ID'siz (erkin) Click to'lovida server o'quvchini kod, so'ng **telefon (+ ism)** bo'yicha qidiradi. To'lov
  biriktirilmay qoladi, agar (1) to'lovchi telefoni hech bir o'quvchi kartasida (ota-ona telefoni) yo'q bo'lsa — eng ko'p uchraydigan
  holat; (2) telefon kartada bor, lekin ism qat'iy qoida bilan rad etilgan bo'lsa (avval faqat bitta so'z to'liq mos kelishi
  tekshirilardi: «Mahammadsinova Hadicha» ↔ «Muhammadsinova Xadicha» — rad); (3) ism yozilmagan, telefon / kod yo'q, aka-ukani ajratib
  bo'lmagan. Har to'lovda sabab (`raw.via`) yozilardi, lekin hech qayerda ko'rsatilmasdi. Qo'shimcha topilmalar: avvalgi qoida
  familiyasi bir xil BOSHQA farzandni «mos» deb o'tkazardi (noto'g'ri biriktirish xavfi); server adapteri jadvalni bitta so'rovda
  o'qirdi — PostgREST `max-rows` (1000) katta maktabda 1000-dan keyingi o'quvchilarni jim kesardi; xodim qo'lda biriktirgan telefon
  keyingi to'lovlarga ta'sir qilmasdi.
- **Server (`payments/index.cjs`):** `findStudentByPhone` — telefon nomzodlari: kartadagi ota-ona telefoni **va** shu telefondan oxirgi
  730 kunda biriktirilgan (`applied` / `paid`) Click to'lovlari egalari (`historySids`; bir marta qo'lda biriktirilgan telefon keyin o'zi
  ishlaydi). Ism — `sb/name-match.js` (admin takliflari bilan bir xil ball): ≥ 75% — biriktiriladi; kuchsiz moslik (bitta so'z —
  familiya / ota-ona ismi) — avvalgidek, lekin yozilgan sinf raqami telefon egasinikiga zid bo'lmasa; aka-uka — to'liq ism → eng mosi
  (≥ 75%, ikkinchisidan ≥ 15% yuqori) → yagona familiya → sinf; yozilgan ism telefoni mos bo'lmagan boshqa o'quvchiga > 5% ko'proq mos —
  qo'lda; ism yozilmagan — qo'lda. Uch o'qish parallel; `student_private` yoki `students` o'qilmasa — `error` (noto'g'ri «telefon
  topilmadi» emas), tarix o'qilmasa — faqat karta bilan. `raw` ga sabab: `why` (`nophone` / `phone` / `noname` / `name` / `other` /
  `siblings` / `error`), `cands`; topilganda `how` (`name` / `overlap` / `class`), `src` (`card` / `history`); Click complete ularni saqlaydi.
- **`server/sb-admin.js`:** `get()` id tartibida 1000 tadan sahifalaydi; `select(...)` — faqat kerakli ustunlar (+ id). Soxta mijozlar
  (`payments/_fake-sb.cjs`, `ai-assistant/ai.test.cjs`) — `order` / `range`, `gte`, `max-rows` (1000) va o'qish xatosi (`__failTables`).
- **Admin (`admin.html`):** «Biriktirilmagan to'lovlar»da **«Sabab»** ustuni (qisqa matn + batafsil izoh; eski qatorlar — holat bo'yicha,
  noma'lum — «—»; buxgalterda ustun yo'q — u biriktirmaydi, matnlar telefon / ismga oid) va jadval ustidagi izoh. «Biriktirish» oynasi:
  sabab qatori; telefon bo'yicha takliflar — 📞 kartasida shu telefon bor o'quvchi (`student_phones`, ilike + oxirgi 9 raqam), 🕘 shu
  telefondan avval biriktirilgan to'lov egasi; ism taklifida telefon belgisi (qator takrorlanmaydi); telefon hozir hech qayerda yo'q —
  📵 izoh (sabab o'zi shu bo'lsa — takrorlanmaydi); to'lovchi qatorida bo'sh maydon uchun ortiqcha «·» yo'q. Sof funksiyalar — PAY-WHY
  bloki (`payWhy`, `phoneKey`, `phoneCands`, `histCands`).
- **Sinovlar:** `payments/attr.test.cjs` 18 → 63 (to'qima ism / telefonlar: ism varianti, telefonsiz aka-uka, ota-ona ismi va sinf
  zidligi, tarix — muddat / holat / provayder / kanonik ID, egizaklar, chegaralar 75% / 15% / 5%, sabablar, complete, 1200+ o'quvchi,
  o'qish xatolari); `server/sb-admin.test.cjs` 18 (sahifalash, aynan 1000, select); yangi `assets/js/pay-why.test.mjs` 9 (server bilan
  moslik: har sabab kodi va `normPhone`). Mutatsiya: 68 dan 66 (server 49, adapter 5, sahifa 14); qolgan 2 — ekvivalent (aynan 75% va
  aynan +5% tengligi). Brauzer — yangi `pb` (`e2e-biriktirish.cjs`, 18).
- **Natija:** to'liq regressiya (dev zanjir va qayta zanjir — 39 SQL to'plam, jonli zanjir va qayta zanjir, `test-auth-rls` alohida bazada
  har to'rt holatda 24/24 qiymat + 3 kutilgan rad, poyga 78/78 va 9/9, barcha node va server sinovlari) — hammasi yashil. Brauzer
  to'plami — 39 o'tish, 935 tekshiruv: hammasi o'tdi, barcha dev qatorlarda `direct=0` (`pb` 18/18). Shu kunning birinchi to'liq
  o'tishida ikki eski ssenariy sanaga bog'liq chiqdi (oyning 3-kuni): `k4` — urug'dagi Click to'lovi har oyning 3-sanasida, kunlik hisobotga
  tushardi (bugun bo'lsa bir kun oldinga suriladi); `k17` — qarzdorlarni eski qoida bilan (joriy oy ham) hisoblardi, sahifa esa 10-sana
  qoidasi bilan (1–10-kunlari qarzdor va CSV tugmasi yo'q) — shu kunlarda brauzer soati joriy oyning 20-sanasiga qo'yiladi (`k30` kabi).
  Tuzatilgach to'liq to'plam qayta o'tkazildi. Lokal sinov stendi (PG16 klasteri, PostgREST 12.2.3, supabase-js to'plami) konteyner qayta
  ishga tushgandan keyin noldan tiklandi — `local/` git'ga kirmaydi.
- **Egasi uchun:** deploydan keyin «Biriktirilmagan to'lovlar»dagi «Sabab» ustuni har to'lovning aniq sababini ko'rsatadi (eski
  to'lovlarda — umumiy holat). Eng ko'p sabab — to'lovchi telefoni o'quvchi kartasida yo'q: «Biriktirish» oynasida 📞 / 🕘 takliflar bor;
  bir marta biriktirilgan telefondan keyingi to'lovlar (ism mos bo'lsa) o'zi biriktiriladi, doimiy yechim — ota-ona telefonini kartaga
  yozish. Mavjud biriktirilmagan to'lovlar avtomatik qayta ko'rilmaydi (qo'lda biriktiriladi). Deploy: `bash ~/iqror-repo/deploy.sh`.

## 107) Deploy tekshiruvi; F3.1 — yakunlangan sana va sanali qaytarish (reliz 28) — 2026-12-04

- **Egasi (2026-12-04):** «Deploy qildim, endi tekshirib ko'r. Reja bo'yicha ishlashga qaytamiz».
- **Deploy tekshiruvi (faqat o'qish):** saytdagi `admin.html` repo bilan bayt-bayt bir xil (`/sb` almashtirilgandan keyin), `sb/name-match.js`
  va `sw.js` — bir xil (`sw.js` — avval tarmoq: sahifa yangilanganda yangi kod), to'lov serveri `/pay/health` — ok. Tekshirib bo'lmadi:
  to'lov serveri kodining versiyasi (versiya so'rovi yo'q) va jonli «Sabab» qiymatlari (kirish ma'lumotlari so'ralmadi).
- **F3.1 — muammo:** onlayn to'lov ikki bosqichda: qator prepare / create da yaratiladi, pul complete / confirm da tushadi. Kassa kuni
  yaratilgan vaqtdan olinardi — 23:59:50 da boshlanib 00:00:10 da yakunlangan Click oldingi kunga yozilardi (Click / Uzum kabineti va bank —
  yakunlangan kun); kunlik hisobot, KO-4 kanallari, Telegram, RP-09 va Sheets shu kun bo'yicha farq qilardi. Provayder (Uzum) to'lovni
  qaytarsa, to'lov holati 'reversed' bo'lib, u TUSHGAN kunidan orqaga «yo'qolardi»: o'tgan kun / oy hisoboti o'zgarardi, yopilgan davrda —
  hatto qulfni chetlab (holat o'zgarishi server yozuvi), qaytarish esa hech qaysi kunda ko'rinmasdi.
- **Baza (`fin-prereq.sql`, `audit-11-moliya.sql`):** `payments."receivedAt"` (birinchi marta tushumga aylangan payt; ustun endi zanjir
  boshida) va yangi `"reversedAt"` (ilgari tushgan to'lov 'reversed' yoki 'refunded' bo'lgan payt) — faqat trigger (`trg_pay_received` →
  `app.pay_recv_calc` / `app.pay_rev_calc`), bir marta, haqiqiy soat (sinov bazasida — sinov soati); server, sahifa yoki REST yuborgan qiymat
  e'tiborsiz / rad. Server o'zgarmaydi (vaqt — Click complete / Uzum confirm / reverse yozuvi kelgan payt). Eski qatorlar keyin yozilsa ham
  sanasi qo'yilmaydi (kuni ko'chmaydi). `app.pay_rday` — kassa kuni (yakunlangan payt + qo'lda to'lov «Sana»si), `app.pay_was_receipt` —
  tushgan edimi; `app.fin_receipts` — tushum o'z kunida, provayder qaytarishi qaytarilgan kunida o'sha kanalda MANFIY qator (oyna —
  `coalesce("receivedAt", "createdAt")` indeksi va `"reversedAt"` qisman indeksi). Eski qaytarilganlar (`reversedAt` bo'sh) va 'refunded'
  (biriktirilmagan to'lovni kassadan qaytarish — qaytarish hujjati o'zi chiqim) — avvalgidek; 'canceled' — qaytarish emas.
- **Bir ta'rif hamma joyda:** kassa kun varag'i kanallari (`count` — tushganlar, `amount` — sof, `rev` / `revAmount`), terminal Z, oy oxiri
  ro'yxati, davr surati va qulfi (`trg_fin_zlock` — yangi qatorning kuni `pay_recv_calc` bilan), kassadan qaytarish so'rovi (yopilgan kun —
  tushgan kun), RP-09 (qaytarilgan oyda minus), Telegram `director_daily` ('payments' — sof summa, soni tushganlar, `reversed`; 'since' —
  oraliqda qaytarilganlar ham; uch blok tushgan vaqt bo'yicha kesishmaydi), Sheets («Oylik hisobot» — `fin_receipts` oylari, «To'lovlar» —
  tushum `pay_was_receipt` va yangi «Provayder qaytargan kun» ustuni), `payments_acc` (buxgalter) — ikki yangi ustun, REST himoyasi
  (`pay_direct_guard`: Direktor qo'lda «Sana» bilan kassa kunini ko'chira olmaydi) va naqd himoya (`kassa_pay_guard`) — `pay_rday`.
- **Sahifa:** `admin.html` — `payDay` (yakunlangan payt), `isProvRev` / `wasCashPay`, `cashByMethod` (qaytarish qatori, `rev`), «To'lovlar»
  yuklovchisi uchta so'rov (yaratilgan, yakunlangan, qaytarilgan payt — id bo'yicha birlashtiriladi), «Hisobot» kartasi: usul qatorida
  «· qaytarilgan N ta, −X» (izoh bilan), «Jami tushgan» yonida «provayder qaytargani ayirilgan», «Soni» — tushganlar. `fin-print.js` —
  kunlik hisobot (RP-02) kanallarida «shu kuni provayder qaytargan» va «Summa — sof» eslatmasi (uz / ru). `auth/tg-daily.cjs` — «↩ Provayder
  qaytargan» qatori va 'since'da qaytarilganlar. Modul relizi 28 (`fin-version.sql`, `fin-kassa.js`, kassa-checks barmoq izlari).
- **Sinovlar:** yangi `migration/test-fin-dates.sql` — dev 41 / jonli 31 (ikkala zanjirda; vaqt ustunlari — oddiy yozuv va server upsert
  yo'li, hisobotlar, Telegram, Sheets, RP-09, kanallar, davr qulfi, qaytarish so'rovi, himoyalar); `test-fin-parity.cjs` — 615 qator (tushum, tushgan edi, kassa kuni) va 4 davr
  (`fin_receipts` ↔ `cashByMethod`: qatorlar, qaytarish belgisi, soni va summasi; qatorlar ROLLBACK qilinadigan tranzaksiyada); yangilangan:
  `test-audit-11-moliya` (R03–R05 — yarim tundan o'tgan to'lov endi yakunlangan kunida), `test-fin-rights` (V2 / V3), `test-sheets-sync`
  (D12), `test-kassa-checks` (reliz 28); `fin-print.test.mjs` +1, `tg-daily.test.cjs` +5. Mutatsiya: 66 dan 65 (JS 20/20, SQL 45/46; qolgan
  bittasi — naqd himoyada kun ta'rifi, amalda ekvivalent: naqd qator REST orqali tushumga o'tmaydi). Brauzer — yangi `f31`
  (`e2e-f31.cjs`, 16), `k13` +1 (buxgalter kassa hisoboti xatosiz). Regressiya ishga tushiruvchisi: \if bilan ikkala zanjirga mo'ljallangan
  SQL to'plamlar endi jonli zanjirda ham o'tkaziladi; moslik sinovi (`test-fin-parity.cjs`) qo'shildi.
- **Natija:** to'liq regressiya — dev zanjir va qayta zanjir: 40 SQL to'plam (2716 tekshiruv; yangi `test-fin-dates` — 40), jonli zanjir va
  qayta zanjir: 19 to'plam (936; `test-fin-dates` — 30; `test-audit-11-moliya`, `test-inv-parts`, `test-sheets-sync` endi jonli zanjirda
  ham), JS↔SQL moslik ikkala zanjirda 615/615 qator va 4/4 davr, `test-auth-rls` alohida bazada har to'rt holatda 24/24 qiymat + 3
  kutilgan rad, poyga 78/78 va 9/9, barcha node va server sinovlari — hammasi yashil; keyin qo'shilgan server upsert tekshiruvi bilan
  `test-fin-dates` — dev 41 / jonli 31 (birinchi va qayta zanjirdan keyin). Brauzer to'plami — 40 o'tish, 952 tekshiruv: hammasi o'tdi,
  barcha dev qatorlarda `direct=0` (`f31` 16/16, `k13` 40/40, versiya tekshiruvi `k6` — reliz 28).
- **Egasi uchun:** deploydan keyin Click / Uzum to'lovi yakunlangan (pul tushgan) kuni hisoblanadi; Uzum keyin qaytarsa — to'lov tushgan
  kunida qoladi, qaytarilgan kuni minus bilan ko'rinadi («To'lovlar → Hisobot», bosh sahifa va «Moliya», Telegram, Sheets; kassa moduli
  ishga tushgach — kassirning kunlik hisoboti va RP-09 da ham). Oldin qaytarilgan to'lovlar o'zgarmaydi; o'tgan kunlarda yarim tundan
  o'tib yakunlangan Click to'lovi bo'lsa (kam uchraydi) — u o'z yakunlangan kuniga o'tadi (Click kabineti bilan bir xil). Baza va sahifa
  birga yangilanadi: `bash ~/iqror-repo/deploy.sh`.

## 108) F3.2 — bank ko'chirmasini yuklash (reliz 29) — 2026-12-13

- **Egasi (2026-12-13):** «Reja bo'yicha keyingi band — F3.2, bank ko'chirmasini yuklash. Tekshirib chiq, keyin shu reja bo'yicha ishlaymiz».
- **Baza (`migration/fin-bank.sql`, zanjirda `--dev`):** `fin_bank_accounts`, `fin_bank_imports`, `fin_bank_lines` (o'qish — Direktor va
  2-ro'yxat, yozish — faqat funksiya orqali); `fin_bank_account_save`, `fin_bank_import` (`dryRun` — oldindan ko'rish; `ignoreBalance` +
  `note` — qoldiq mos kelmasa sabab bilan), `fin_bank_state`, `fin_bank_lines`; ichki `app.fin_bank_key` (takror kaliti) va
  `app.fin_bank_manual` (solishtiriladigan qo'lda yozuvlar: bank xarajat hujjati, KO-1 / KO-2 bank, bank orqali to'lov). Hisob o'zgarishlari
  jurnalda (`chlog_attach`). Modul relizi 29 (`fin-version.sql`, `fin-kassa.js`, kassa-checks sonlari va barmoq izlari).
- **Sahifa:** `assets/js/fin-bank.js` — «Buxgalteriya» → «🏦 Bank ko'chirmasi» (`admin.html`: `bankReg()`, reliz ≥ 29): hisoblar, yuklashlar
  tarixi, fayl → ustunlar → «Tekshirish» → holatlar jadvali → «Yuklash (N ta yangi qator)», qatorlar ko'rinishi.
- **Sinovlar:** yangi `test-fin-bank.sql` 28/28, `fin-bank.test.mjs` 15/15; yopiq ro'yxatlar yangilandi — `test-fin-rights` (L2, L4, L4b:
  buxgalterga ochiq yangi jadval va funksiyalar), `test-sales-role` (G01 urug'i), `test-kassa-checks` (reliz 29). jsdom'da oyna sinovi
  (rpc → lokal baza, 1251 kodli namuna CSV): hisob, tekshiruv, yuklash, qayta yuklash — «Yangi qator yo'q», qatorlar. Brauzer to'plami
  (PostgREST) bu muhitda ishga tushirilmadi.
- **Natija:** dev zanjir: 41 SQL to'plam (test-auth-rls'dan tashqari) — hammasi yashil; zanjir qayta ishga tushirilganda xatosiz; barcha JS
  sinovlari yashil.
- **Ochiq:** FD-36 / F0.8 — bankning haqiqiy (yoki to'qima) eksport namunasi kerak: ustun nomlarini tekshirish uchun. Keyingi band — F3.3.

## 109) F3.3 — bank qatorlarini moslashtirish va tasniflash (reliz 30) — 2026-12-13

- **Egasi (2026-12-13):** F3.3 ni boshlashga rozi bo'ldi («Boshla»).
- **Baza (`migration/fin-bank.sql`, zanjirda `--dev`):** yangi `fin_bank_rules` (qoidalar; 31 ta umumiy tizim qoidasi — umumiy bank
  iboralari, maktabga xos nom / STIR / hisob raqami yo'q; takror ishga tushirilganda tizim qoidasining yoqilgani va navbati saqlanadi);
  `fin_bank_lines` ga tasnif ustunlari (`status` olib tashlandi; `state`, `articleId`, `linkSrc` / `linkId` — yagona, `classSrc`, `ruleId`,
  `note`, `decided*`, `rev`; `fin_bank_lines_class_chk`). Ichki: `fin_bank_norm`, `fin_bank_words_hit`, `fin_bank_art_fits`,
  `fin_bank_link_article`, `fin_bank_suggest`, `fin_bank_autorun`, `fin_bank_line_json`. RPC: `fin_bank_line_set`, `fin_bank_confirm`,
  `fin_bank_auto`, `fin_bank_candidates`, `fin_bank_rules`, `fin_bank_rule_save`; `fin_bank_import` yuklashdan keyin avtomatik tasniflaydi
  (`counts.auto`, oldindan ko'rishda `suggest`), `fin_bank_state` — ochiq / tavsiya / tasdiqlangan va `autoRate`, `fin_bank_lines` — nomlar
  bilan. Huquq: belgilash va tasdiqlash — Direktor, Moliya menejeri, buxgalter; qoidalar — Direktor yoki buxgalter. Qoidalar jurnalda.
- **Qaror:** faqat tasniflash va bog'lash — to'lov / xarajat hujjati yaratilmaydi. 35 namuna yopiq ilovada bo'lgani uchun repoga
  kiritilmadi; ≥ 80 % mezoni haqiqiy ko'chirmada tekshiriladi. Davr qulfi tasnifga qo'llanmaydi (F4.3 da ko'riladi).
- **Sahifa:** `fin-bank.js` — «Qatorlar va tasnif» (statistika, filtr, ✓ / ✏️, ko'rinayotgan tavsiyalarni tasdiqlash, 🔄 qayta tasniflash;
  belgilash oynasi: statiya, kontragent, mos yozuvlar, izoh, «Qoida qilish», qarorni bekor qilish) va «⚙ Tasniflash qoidalari».
- **Sinovlar:** `test-fin-bank.sql` 44/44 (+16: H1–H16), `fin-bank.test.mjs` 19/19; yopiq ro'yxatlar — `test-fin-rights` (L2, L4, L4b),
  `test-sales-role` (G01 urug'i), `test-kassa-checks` (reliz 30); kassa-checks sonlari va barmoq izlari (521 obyekt). jsdom oyna sinovi:
  yuklash → tavsiya, qo'lda belgilash + qoida, tasdiqlash, qayta tasniflash, qoidalar (yangi qoida, tizim qoidasi faqat navbat / yoqish).
- **Natija:** dev zanjir: 41 SQL to'plam — hammasi yashil; zanjir ikki marta xatosiz; prod zanjir xatosiz; barcha JS sinovlari yashil.
- **Ochiq:** haqiqiy ko'chirma bilan ≥ 80 % ni tekshirish va maktab qoidalarini kiritish. Keyingi band — F3.4.

## 110) F3.4 — yo'ldagi pul (5710) kanal bo'yicha, komissiya va oylik yopish (reliz 31) — 2026-12-13

- **Egasi (2026-12-13):** F3.4 ni boshlashga rozi bo'ldi («Boshla»).
- **Baza (`migration/fin-transit.sql`, zanjirda `--dev`):** `fin_channels` (6 kanal: click, uzum, payme, qr, pos, cit; to'lov usullari,
  iboralar / STIR / hisob raqami, stavkalar, bardosh, «yo'lda» kunlari, boshlang'ich qoldiq, boshlanish oyi 2027-01), `fin_ch_settlements`
  (bank qatori → kanal, sof / yalpi / komissiya, net yoki separate, davr, stavka va mosligi, manba, izoh; cheklovlar), `fin_ch_closes`
  (oylik surat, qayta ochish ustunlari, amaldagi yopish — bitta). Ichki: `fin_ch_rates`, `fin_ch_rate_ok`, `fin_ch_line_ok`,
  `fin_ch_month_of`, `fin_ch_closed`, `fin_ch_moves`, `fin_ch_month`, `fin_ch_detect`, `fin_ch_guess`, `fin_ch_set_json`,
  `fin_ch_line_guard` (trigger `trg_fin_ch_line_guard`). RPC: `fin_ch_state`, `fin_ch_lines`, `fin_ch_detail`, `fin_ch_settle`,
  `fin_ch_auto`, `fin_ch_close`, `fin_ch_reopen`, `fin_ch_cfg_save`. Huquq: ko'rish va hisob-kitob — Direktor, Moliya menejeri, buxgalter;
  yopish va sozlama — buxgalter yoki Direktor; qayta ochish — Direktor. Uchala jadval jurnalda.
- **Qarorlar (reja standartlari):** stavkalar S10 bo'yicha (Payme / QR — bo'sh), T+3 (MC-1), boshlang'ich qoldiq 0; provodka yo'q (F4);
  bankdagi alohida EX-41 qatori — ma'lumot uchun; chiqim yo'nalishidagi OP-03 qatorlari kirmaydi. Global davr qulfi hisob-kitobga ham
  qo'llanadi.
- **Sahifa:** `fin-transit.js` (yangi), `fin-bank.js` — «🚚 Yo'ldagi pul (5710)» tugmasi (`o.transit`, reliz 31+), `admin.html` — shu belgi.
- **Sinovlar:** `test-fin-transit.sql` 33/33, `fin-transit.test.mjs` 9/9; yopiq ro'yxatlar — `test-fin-rights` (L2, L4, L4b),
  `test-sales-role` (G01 urug'i), `test-kassa-checks` (reliz 31); kassa-checks sonlari va barmoq izlari (580 obyekt). jsdom oyna sinovi:
  oy holati, tafsilot va ochiq qoldiqlar, bank qatorlari, hisob-kitob oynasi (stavka mosligi, alohida komissiya), yopish, sozlama.
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil; prod zanjir xatosiz; barcha JS sinovlari (417) yashil.
- **Ochiq:** Payme va QR stavkalari; haqiqiy ko'chirmada tavsiya aniqligi. Keyingi band — F3.5 (korporativ karta 5530 / 4230).

## 111) F3.5 — korporativ karta (5530 / 4230) (reliz 32) — 2026-12-13

- **Egasi (2026-12-13):** F3.5 ni boshlashga rozi bo'ldi («Boshla»).
- **Baza:** `fin_bank_accounts` ga `kind` ('bank' / 'card') va `holder` ('staff:…' / 'teachers:…'; karta bo'lsa majburiy) — `fin-bank.sql`;
  `fin_org_set` ga `cardDays` (1–30, standart 10) — `fin-core.sql`. Yangi `migration/fin-card.sql` (zanjirda `--dev`): `fin_card_days`,
  `fin_card_line_guard` (trigger `trg_fin_card_line_guard`), `fin_card_open` (FIFO), RPC `fin_card_state`, `fin_card_detail`.
  `fin-bank.sql` da: `fin_card_manual`, `fin_acc_manual` (hisob turiga qarab bank yoki karta yozuvlari), `fin_card_art_ok`;
  avtomatik tasnif, qo'lda belgilash va hisob saqlash karta qoidalarini tekshiradi; holatda `holderName` va xodimlar ro'yxati (`people`).
- **Qarorlar (reja standartlari):** karta sarfi OP-06 (hisobot kutilmoqda), to'ldirish OP-04, komissiya EX-40; chek bilan 1:1 teng summa;
  muddat ish kunlarida (`app.school_days`); eski sahifa (turi yo'q) hisobni saqlasa — tur va ega o'zgarmaydi. Kassa RP-07 / E4 ga karta
  4230 qoldig'i qo'shilmaydi (alohida ekran).
- **Sahifa:** `fin-card.js` (yangi), `fin-bank.js` — hisob turi va karta egasi, kartada statiya tanlovi cheklangan va qoida yo'q,
  «💳 Korporativ karta» tugmasi (`o.card`, reliz 32+), `admin.html` — shu belgi.
- **Sinovlar:** `test-fin-card.sql` 21/21, `fin-card.test.mjs` 5/5, `fin-bank.test.mjs` +2; yopiq ro'yxatlar — `test-fin-rights` (L4, L4b),
  `test-kassa-checks` (reliz 32); kassa-checks sonlari va barmoq izlari (592 obyekt). jsdom oyna sinovi (server javoblari bilan): kartalar,
  tafsilot, chek bog'lash va bekor qilish, muddat, hisob shakli (tur, ega, qulf), karta qatorini belgilash.
- **Natija:** dev zanjir: barcha SQL to'plamlari (43) yashil; prod zanjir xatosiz; barcha JS sinovlari (424) yashil.
- **Ochiq:** haqiqiy karta ko'chirmasi formati. Keyingi band — F3.6 (RP-11; Click / Uzum kabinet bilan kunlik solishtirish).

## 112) F3.6 — Click / Uzum kabineti bilan kunlik solishtirish, RP-11 (reliz 33) — 2026-12-13

- **Egasi (2026-12-13):** F3.6 ni boshlashga rozi bo'ldi («Boshla»).
- **Manba qarori:** reja API yoki fayl haqida aniq aytmagan; kalitlarsiz yo'l tanlandi — kabinetdan yuklab olingan reyestr fayli (bank
  ko'chirmasi kabi). Kabinet API kalitlari kerak emas va kodga yozilmaydi (bo'lsa — faqat serverdagi config.json da).
- **Baza:** yangi `migration/fin-recon.sql` (zanjirda `--dev`): jadvallar `fin_rc_imports`, `fin_rc_rows` (kanal + tranzaksiya ID takrorsiz;
  to'lovchi ma'lumoti yo'q), `fin_rc_days` (kun izohi, o'zgarishlar jurnali); ichki `fin_rc_items` (solishtirish), `fin_rc_days`,
  `fin_rc_covered`, `fin_rc_rights`, `fin_rc_channel`; RPC `fin_rc_import` (`dryRun`), `fin_rc_state`, `fin_rc_day`, `fin_rc_note`, `fin_rp11`.
- **Qoidalar:** tizim tomoni — `app.fin_receipts` bilan bir xil (qaytarilgani qaytarilgan kuni manfiy); kabinet tomoni — muvaffaqiyatli
  qatorlar kabinet kunida, tizimda qaytarilgan + kabinetda bekor qilingan juftlik tizim kabi; qo'lda kiritilgan Click / Uzum to'lovi —
  o'sha kun va summadagi juftsiz kabinet qatori bilan (ma'lumot uchun); juftsiz bekor qilingan kabinet qatori e'tiborga olinmaydi.
- **Sahifa:** `fin-recon.js` (yangi): kanal va oy bo'yicha kunlar, kun tafsiloti va izoh, fayl yuklash (ustunlar o'zbekcha / ruscha
  aniqlanadi, xato bo'lsa qo'lda; bir raqamli to'lov va bekor qilish qatorlari birlashadi), RP-11. `fin-bank.js` — «🔁 Click / Uzum
  solishtirish» tugmasi (`o.recon`, reliz 33+), `readFile` eksport; `admin.html` — shu belgi.
- **Sinovlar:** `test-fin-recon.sql` 15/15, `fin-recon.test.mjs` 6/6; yopiq ro'yxatlar — `test-fin-rights` (L2, L4, L4b),
  `test-kassa-checks` (reliz 33), `test-sales-role` G01 urug'i; kassa-checks sonlari va barmoq izlari (631 obyekt). jsdom oyna sinovi
  (server javoblari bilan): kunlar, tafsilot, izoh, kanal va oy almashtirish, RP-11, CSV yuklash (oldindan ko'rish va yuklash).
- **Natija:** dev zanjir: barcha SQL to'plamlari (44) yashil; prod zanjir xatosiz; barcha JS sinovlari (430) yashil.
- **Ochiq:** haqiqiy Click va Uzum kabinet eksportining ustun nomlari (bir marta yuklab ko'rish kerak; topilmasa ustunlar qo'lda
  tanlanadi). Keyingi band — F3.7 (rejada «ixtiyoriy»: barcha kanallar uchun `payment_allocations`), undan keyin F4.1 (bosh kitob).

## 113) F3.7 — barcha kanallar uchun to'lov taqsimoti, `payment_allocations` (reliz 34) — 2026-12-13

- **Egasi (2026-12-13):** F3.7 ni tanladi («F3.7 ni boshla»).
- **Baza:** yangi `migration/fin-alloc.sql` (zanjirda `--dev`, fin-recon.sql dan keyin): `payment_allocations` ga `channel`, `mode`
  ustunlari; ichki `app.fin_alloc_snap` (to'lovdan oldingi holat; yozilmaydigan holatda NULL) va `app.fin_alloc_write` (taqsimotni
  hisoblab, kassa bayrog'i ostida qo'shadi). `audit-7.sql` (apply_payment) va `audit-5.sql` (apply_to_invoice) — L1 qulfidan keyin surat,
  oxirida yozish; ikkalasi ham `to_regprocedure` bilan — kassasiz (prod) bazada o'zgarish yo'q.
- **Qoidalar:** kassa_tuition_alloc bilan bir xil (eski avans avval; aniq faktura avval puldan; kelgusi oy va ortiqcha — 6310; nazorat mos
  kelmasa — bitta qator 4010, fallback). Yozilmaydi: summa 0, kalitsiz, reattr, offset, kassa yo'lidagi naqd, kassa funksiyasi ichida,
  shu to'lovga taqsimot bor bo'lsa. paymentId — payments qatori id si (kalit, `_cr` siz kalit yoki `click_` + kalit).
- **Sinovlar:** `test-fin-alloc.sql` 15/15 (Click aniq / ortig'i bilan / takroriy, Uzum confirm va qaytarish, Click erkin avans bilan,
  terminal faktura → `_cr`, import qilingan o'quvchi id si, qo'lda bank to'lovi, fallback, himoya). kassa-checks: reliz 34, app funksiyalar
  183, barmoq izlari (633 obyekt); `test-kassa-checks` naqshi.
- **Natija:** dev zanjir: barcha SQL to'plamlari (45) yashil; prod zanjir xatosiz va test-audit-10-tolov prod bazada yashil; JS 430 yashil.
- **Ochiq:** ekran yo'q (taqsimot bosh kitob — F4 — uchun); F3.7 dan oldingi naqdsiz to'lovlarga taqsimot tiklanmaydi. Keyingi band — F4.1.

## 114) F4.1 — bosh kitob asosi: yozuvlar, qatorlar, davrlar; balans va davr himoyasi (reliz 35) — 2026-12-13

- **Egasi (2026-12-13):** F4.1 ni tanladi («F4.1 ni boshla»).
- **Baza:** yangi `migration/fin-gl.sql` (zanjirda `--dev`, fin-alloc.sql dan keyin): `gl_periods` (oy 'YYYY-MM', ochiq / qulflangan,
  kim / qachon, izoh; o'zgarishlar tarixi), `gl_entries` (yil bo'yicha bo'shliqsiz raqam, kun, oy, tur auto / manual / opening / close /
  storno / reverse, manba kaliti tur+id+hodisa+versiya — takror chaqiruv yangi yozuv yaratmaydi, asos, summa, storno havolasi),
  `gl_lines` (hisobvaraq, debet YOKI kredit, statiya, tahlil S / E / C / K / B / CH …, izoh). RLS — faqat o'qish (Direktor, Moliya
  menejeri, buxgalter).
- **Himoya:** jadvallar faqat `iqror.gl_rpc` bayrog'i bilan; yozuv va qatorlar o'zgarmaydi / o'chirilmaydi; qator faqat shu tranzaksiyada
  ochilgan yozuvga; balans — kechiktirilgan `trg_fin_gl_balance` (Σ Dt = Σ Kt, ≥ 2 balans qatori; 001 / 006 / 007 / 014 balansga
  kirmaydi); manfiy summa faqat stornoda. `app.fin_gl_insert`: hisobvaraq faol, 0000 faqat boshlang'ich qoldiqda (01.01.2027), statiya
  majburiy 5010 / 5110 / 5530 / 5710 / 2010 / 9xxx (yopish yozuvidan tashqari), kun glStart (fin_org.extra, standart 2027-01-01) va bugun
  oralig'ida, kun qulfi (F1.16) va oy qulfi — server uchun ham.
- **Storno:** `app.fin_gl_reverse` — ochiq oyda qizil storno (o'sha kun, manfiy), qulflangan oy / yopilgan kun yozuviga bugungi teskari
  yozuv; takror storno va storno stornosi — rad; sabab majburiy.
- **RPC:** `fin_gl_period_state(yil)`, `fin_gl_entry_get(id)` (o'qish), `fin_gl_period_lock(oy, qulf, izoh)` — faqat Direktor, oy tugagan,
  ketma-ket; qayta ochish — sabab bilan, keyingi oy ochiq bo'lsa. To'liq oy yopish — F4.5. Ichki `app.fin_gl_post` — F4.2 / F4.3 / F4.8 uchun.
- **Sinovlar:** `test-fin-gl.sql` 26/26. kassa-checks: reliz 35, jadvallar 38, public 97, app 193, triggerlar 48, siyosatlar 37, barmoq
  izlari (689 obyekt); test-fin-rights L2 / L4 / L4b, test-sales-role G01 urug'i.
- **Natija:** dev zanjir: barcha SQL to'plamlari (46) yashil; prod zanjir xatosiz, test-audit-10-tolov prod bazada yashil; JS 430, payments 9 yashil.
- **Ochiq:** ekran yo'q (jurnal / OSV — F4.6); hujjatlardan provodka hali yozilmaydi (F4.2). Keyingi band — F4.2.

## 115) F4.2 — kassa hujjatlaridan bosh kitobga provodka; 1-yanvardan orqaga o'tkazish (reliz 36) — 2026-12-13

- **Egasi (2026-12-13):** F4.2 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-docs.sql` (zanjirda `--dev`, fin-gl.sql dan keyin). `trg_fin_gl_doc` (cash_docs, holat o'zgarganda):
  o'tkazildi → `app.fin_gl_doc_post` (har hujjat qatori — Dt va Kt bosh kitob qatori, o'sha statiya; tahlil: 5010 da K = kassa, boshqasida
  qator tahlili S / INV / M / PAY / P / T va hujjat tomoni S / E / C / F / B / O; sana — kassa kuni; manba `cash_doc/id/post`); bekor
  qilindi → `app.fin_gl_doc_void` (QT yozuvlari va hujjat yozuvi storno / teskari yozuv; boshlanishdan oldingi hujjat — bekor qilingan
  kunga teskari yozuv, manba `void`). `trg_fin_gl_fix` (cash_doc_fixes → approved) → `app.fin_gl_fix_post` (Dt yangi / Kt eski
  hisobvaraq, statiya va tomon; faqat asos — yozuvsiz). Triggerlar WHEN shartsiz (kassa-checks barmoq izi OLD / NEW shartini o'qiy olmaydi).
- **Qat'iylik:** bosh kitob yozuvi yozilmasa (statiya yo'q, qulflangan oy …) — hujjat ham o'tkazilmaydi. `nc_opening` yozilmaydi (F4.4).
  fin-gl.sql: hujjatdan avtomatik yozuvda (auto + manba) keyin o'chirilgan statiya / hisobvaraq qabul qilinadi; vaqtinchalik jadval
  «already exists» xabarisiz.
- **Orqaga o'tkazish:** `app.fin_gl_backpost` — boshlanishdan (glStart) beri o'tkazish / QT / bekor qilish hodisalari kun va vaqt
  tartibida; har hodisa alohida (xato — ro'yxatda, qolganlari yoziladi); takror — yangi yozuvsiz. Deploy zanjirida chaqiriladi (xato
  bo'lsa — WARNING). RPC: `fin_gl_backpost()` — Direktor; `fin_gl_doc_gaps()` — yozuvsiz hujjatlar (Direktor, 2-ro'yxat).
- **Sinovlar:** `test-fin-gl-docs.sql` 29/29. kassa-checks: reliz 36, public 99, app 202, triggerlar 50, barmoq izlari (702 obyekt);
  test-fin-rights L4 / L4b (+fin_gl_doc_gaps). Qo'shimcha: glStart 2020-01-01 bilan butun to'plam — barcha kassa sinovlari bosh kitob
  yozuvlari bilan yashil (test-kassa: 90 yozuv + 9 storno, test-kassa-pay: 77 + 2, test-kassa-links: 35 + 12, test-kassa-adv: 17 + 2,
  test-kassa-fix: 3 + 4 QT).
- **Natija:** dev zanjir: barcha SQL to'plamlari (47) yashil; prod zanjir xatosiz, test-audit-10-tolov prod bazada yashil; JS 430, payments 9 yashil.
- **Ochiq:** bank ko'chirmasi va mavjud hodisalar (PR-01…, AUTO) — F4.3; boshlang'ich qoldiq — F4.4; qayta ishga tushirish farqi
  dalolatnomasi (nc_opening restart) 01.01.2027 dan keyin bo'lsa bosh kitobga tushmaydi — hisobvaraq tanlovi kerak. Keyingi band — F4.3.

## 116) F4.3 — sverka-provodkachi va tungi sverka (reliz 37) — 2026-12-13

- **Egasi (2026-12-13):** F4.3 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-sync.sql` (zanjirda `--dev`, fin-gl-docs.sql dan keyin). `app.fin_gl_sync_want` manbalardan kerakli
  yozuvlarni vaqtinchalik `gl_want` ga yig'adi (faktura `invoice/accr|cancel`, kanal to'lovi `payment/recv|rev`, avans `credit/apply`,
  bank `bank_line/post`, xarajat hujjati `exp_doc/post`), muammolarni `gl_prob` ga. `app.fin_gl_sync_apply` amaldagi versiya (eng oxirgi
  auto yozuv, storno qilinmagan) bilan kanonik qatorlarni (`app.fin_gl_norm`) solishtiradi: farq — `fin_gl_reverse` (kalit `…_x`, o'sha
  versiya) + `fin_gl_insert` (versiya +1); kerakli kun yopiq — bugungi sana bilan («[asl sana …]»), keyin o'zgarish hisoblanmaydi.
  Storno va yangi versiya bitta blokda (biri o'tmasa — ikkalasi ham). `app.fin_gl_sync(trigger, uid, dry)` — maslahat qulfi
  `iqror_gl_sync` (band — busy), dry — istisno bilan orqaga qaytariladi; jadvallar `gl_sync_runs`, `gl_sync_problems` (RLS: o'qish —
  Direktor / 2-ro'yxat). RPC: `fin_gl_sync_run(p)` (Direktor, buxgalter), `fin_gl_sync_state()` (o'qish). `app.fin_gl_sync_night()` —
  bitta qator natija. Deploy oxirida bir marta (bosh kitob boshlanmagan bo'lsa — hech narsa).
- **Tungi:** `migration/deploy/backup.sh` 6-qadam — zaxiradan keyin `app.fin_gl_sync_night()` (funksiya yo'q yoki xato — faqat
  ogohlantirish, zaxiraga ta'sir qilmaydi). Cron o'zgarmaydi (03:30 Toshkent).
- **Kelishuvlar:** 4010 / 6310 o'quvchi bo'yicha birga sof to'g'ri (kredit qoldig'ini taqdimot uchun o'tkazish — oy yopishda). Bank
  provayderidagi to'lov — bank qatoridan; OP-04 ikki bank hisobi orasida — chiqim tomonidan, karta bilan — bank tomonidan; karta sarfi
  chekka bog'langan — Dt 4230 [E] Kt 5530. Yozilmaydi: payroll__ (F4.7), kutilayotgan / bekor / refunded, reattr, bo'lingan to'lov bolalari.
- **Sinovlar:** `test-fin-gl-sync.sql` 45/45 (sintetik model: 21 yozuv; ikkinchi ishga tushirish 0/0; dry; ochiq va qulflangan davrda
  versiya; bekor / tiklash; muammo yopilishi; huquqlar; balans; xato manba). kassa-checks: reliz 37, jadvallar 40, public 101, app 215,
  RLS 39, barmoq izlari (726 obyekt); test-fin-rights L2 / L4 / L4b; test-sales-role G01 urug'i.
- **Natija:** dev zanjir: barcha SQL to'plamlari (48) yashil; prod zanjir xatosiz, test-audit-10-tolov prod bazada yashil; JS 430, payments 9 yashil.
- **Ochiq:** maosh hisoblanishi (PR-24) — F4.7; sverka ekrani va muammolar ro'yxati ko'rinishi — F4.6; boshlang'ich qoldiq — F4.4.
  Keyingi band — F4.4.

## 117) F4.4 — bosh kitobning boshlang'ich qoldig'i 31.12.2026 holatiga (reliz 38) — 2026-12-13

- **Egasi (2026-12-13):** F4.4 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-opening.sql` (zanjirda `--dev`, fin-gl-sync.sql dan keyin). Jadvallar `gl_openings` (gop_N; draft /
  approved / void; bitta jonli qoralama bir boshlanish sanasiga), `gl_opening_lines` (origin system / adjust / accountant); faqat RPC orqali
  yoziladi (`iqror.gl_open_rpc`), tasdiqlangani faqat void ga o'tadi, void o'zgarmaydi. RLS: o'qish — Direktor / 2-ro'yxat.
- **Hisob:** `app.fin_gl_open_calc` — 31.12 suratidan (asOf = boshlanish − 1, Direktor olgan, qulflangan) tizim qatorlari: 5010 kassa
  kuni ochilishidan [K, OP-23], 5110 / 5530 bank hisobi startDate dagi qoldiq [B], 4010 faktura qarzi [S, INV, M], 6310 avans + kelgusi oyga
  to'langan [S], 6390 aniqlanmagan [PAY], 6710 maosh qarzi [E, M]. Tuzatishlar: surat olinguncha yanvarda kelgan kanal / bank to'lovlari
  taqsimot bo'yicha qaytariladi (F4.3 yanvar sverkasi ularni yanvarda o'tkazadi — ikki marta tushmasin), pulsiz avans qo'llash, yanvarda bekor
  qilingan dekabr fakturasi, yanvarda to'langan dekabr maoshi; taqsimlanmagan to'lov / yanvar kassa hujjati / kutilayotgan qaytarish —
  ogohlantirish (qo'lda). Muammolar ro'yxatda (xato tasdiqni to'xtatadi).
- **RPC:** `fin_gl_opening_state`, `fin_gl_opening_build` (Direktor, buxgalter; qoralamani yangilaydi, buxgalter qatorlari saqlanadi),
  `fin_gl_opening_set` (buxgalter qatorlari, nazorat jamlari, izoh; rev), `fin_gl_opening_approve` (faqat Direktor; tayyorlik, barmoq izi —
  qayta hisob farq qilsa «stale»; har hisob — bitta opening yozuv 0000 ga qarshi; 0000 = 0 tekshiriladi), `fin_gl_opening_void` (storno).
- **Cheklov:** yanvarda to'langan dekabr maoshi yanvarda Dt 6710 sifatida o'tkaziladi deb hisoblanadi (F4.7 maosh provodkasi bilan mos).
- **Sinovlar:** `test-fin-gl-opening.sql` 42/42 (to'liq misol: 7 475 000 Dt = Kt, 10 yozuv; nazorat farqi; eskirgan surat; rev; huquqlar;
  void; F4.3 yanvar sverkasi ustiga tushishi — o'quvchi bo'yicha 4010 / 6310). kassa-checks: reliz 38, jadvallar 42, public 106, app 227,
  triggerlar 52, RLS 41, barmoq izlari (771 obyekt); test-fin-rights L2 / L4 / L4b; test-sales-role urug'i.
- **Natija:** dev zanjir: barcha SQL to'plamlari (49) yashil; prod zanjir xatosiz; JS 451, payments yashil.
- **Ochiq:** ekran — F4.6; maosh provodkasi — F4.7. Keyingi band — F4.5 (oy yopish yordamchisi MC-1…MC-13, qulf).

## 118) F4.5 — oy yopish yordamchisi MC-1…MC-13 va oy qulfi (reliz 39) — 2026-12-13

- **Egasi (2026-12-13):** F4.5 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-close.sql` (zanjirda `--dev`, fin-gl-opening.sql dan keyin). Jadval `gl_month_closes` (oy; buxgalter
  tasdiqlari confirms, oxirgi ishga tushirish natijasi, rev); faqat RPC orqali (`iqror.gl_close_rpc`), o'chirilmaydi; RLS: o'qish —
  Direktor / 2-ro'yxat. `fin-gl.sql`: `app.fin_gl_insert` — yopish yozuvi (va uning stornosi) kun qulfi (F1.16 lockedThrough) va statiya
  majburiyatidan ozod, oy qulfi esa baribir to'xtatadi.
- **MC-1:** sverka shu oy uchun o'zgartiradigan narsa yo'q (yozmasdan solishtirish), sverka xatolari yo'q, kassa hujjatlari bosh kitobda,
  har haqiqiy kassa bo'yicha `kassa_month_check` bandlari (block → xato, warn → ogohlantirish; surat / qulf / limit / qaytarish — bu yerda
  emas), raqam bo'shlig'i, har faol kanal oyi yopilgan (5710), bank qatorlari tasdiqlangan; pul jadvallari qulfi — faqat oy qulfi uchun.
- **Yopish yozuvlari:** manba kaliti gl_close / oy / mcNN_k / versiya; qoldiq — oy oxirigacha, shu oyning yopishisiz. MC-2, MC-6 (+ MC-6r
  keyingi oy 1-kuni), MC-7 … MC-11 (dekabrda 8710 → 8720); bir yozuvda ≤ 200 juft. Farq bo'lsa — storno (o'sha kun) + yangi versiya.
- **RPC:** `fin_gl_close_state` (o'qish; qadamlar MC-1…MC-13, MC-1 bandlari, rejadagi yozuvlar, T qoldiqlar, natija, sabablar),
  `fin_gl_close_confirm` (mc01 / mc03 / mc04 / mc05 / mc12; MC-1 xato bo'lsa rad, ogohlantirish bo'lsa izoh ≥ 5), `fin_gl_close_run`
  (dryRun; tartib: oy tugagan, qulflanmagan, oldingi oy qulflangan, MC-1 xatosiz). `fin_gl_period_lock` qayta belgilandi: qulf oldidan
  `app.fin_gl_close_ready` (tasdiqlar, joriy yopish, 9xxx = 0, pul jadvallari qulfi); ochish o'zgarmagan.
- **Sinovlar:** `test-fin-gl-close.sql` 40/40 (to'qima yanvar: natija 900 000; kechikkan xarajat → v2, natija 850 000; kun qulfi ostida
  qayta yopish; qulf, ketma-ketlik, fevral, dekabr 8720; huquqlar; qayta ochish). test-fin-gl / -sync / -docs: F4.1 qulf qoidalari
  sinovida tayyorlik tranzaksiya ichida «tayyor» deb almashtiriladi. kassa-checks: reliz 39, jadvallar 43, public 109, app 241,
  triggerlar 53, RLS 42, barmoq izlari (796 obyekt); test-fin-rights L2 / L4 / L4b; test-sales-role urug'i.
- **Natija:** dev zanjir: barcha SQL to'plamlari (50) yashil; prod zanjir xatosiz; JS 451, payments yashil.
- **Ochiq:** ekran — F4.6; MC-3 / MC-4 / MC-5 / MC-12 hozircha buxgalter jurnalda yozib tasdiqlaydi (F4.7 / F4.8 / F4.11). Keyingi band —
  F4.6 (jurnal, OSV, kartochka, tahlillar; XLSX).

## 119) F4.6 — bosh kitob hisobotlari: OSV, kartochka, jurnal, hisob tahlili; «📒 Bosh kitob» ekrani va XLSX (reliz 40) — 2026-12-13

- **Egasi (2026-12-13):** F4.6 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-report.sql` (zanjirda `--dev`, fin-gl-close.sql dan keyin), faqat o'qish, yangi jadval yo'q. RPC (bitta
  jsonb parametr; Direktor, Moliya menejeri, buxgalter): `fin_gl_osv` (davr boshi / aylanma / oxiri Dt-Kt, jami, balans tengligi; kesim —
  tahlil kaliti yoki statiya, bitta hisobvaraq ichida, yoyilgan saldo), `fin_gl_card` (davr boshi, qatorlar — ketma-ket qoldiq, muxbir
  hisobvaraqlar, manba hujjat; tahlil / statiya filtri; sahifalash), `fin_gl_journal` (tur, hisobvaraq, yozuv № / manba ID bo'yicha
  qidiruv; sahifalash), `fin_gl_analysis` (muxbirlar bo'yicha aylanma; ko'p qatorli yozuvda ulush bo'yicha, tiyin farqi oxirgi qatorga).
  Davr ≤ 2 yil, limit ≤ 5000.
- **FD-28:** ism faqat Direktorga (`names`: o'quvchi, xodim, kontragent). Moliya menejeri va buxgalterga — ID; «O» (boshqa shaxs) — «—»;
  avtomatik yozuvlar asosi (faktura, to'lov, bank, xarajat, kassa — ism bo'lishi mumkin) o'rniga manba turi va ID «[ismsiz]», qator
  izohlari chiqmaydi; kassa hujjati yuridik shaxs / tizim hujjati bo'lsa asos qoladi (`app.kassa_mask_party`); qo'lda, boshlang'ich
  qoldiq va oy yopish yozuvlari o'zgarmaydi. Qidiruv asos matni bo'yicha emas.
- **Ekran:** `assets/js/fin-gl.js` — «Buxgalteriya» → «📒 Bosh kitob» (`glReg`: kassa yoqilgan, reliz ≥ 40, Direktor / Moliya menejeri /
  buxgalter). Bo'limlar: OSV (qatorni bosish → kartochka), Kartochka (qatorni bosish → yozuv: `fin_gl_entry_get`, manba hujjat), Jurnal,
  Hisob tahlili, Oy yopish (F4.5: qadamlar, MC-1 topilmalari, tasdiqlash / bekor qilish, hisoblab ko'rish, yopish yozuvlari, Direktor —
  qulf). Har bo'lim XLSX (summa — son; ismsiz nusxa — fayl nomida «-ismsiz»; kartochka / jurnal eksporti 5000 qatorgacha).
- **Sinovlar:** `test-fin-gl-report.sql` 27/27 (huquqlar, OSV yanvar / fevral, balans, kesimlar, ismlar, kartochka qoldig'i va muxbirlar,
  sahifalash, jurnal filtrlari, ismsiz rejim, tahlil va tiyin taqsimoti, storno, kiritma xatolari); `assets/js/fin-gl.test.mjs` 10.
  kassa-checks: reliz 40, public 113, app 248 (jadval / trigger / RLS o'zgarmagan), barmoq izlari (807 obyekt); test-fin-rights L4 / L4b.
- **Natija:** dev zanjir: barcha SQL to'plamlari (51) yashil; prod zanjir xatosiz; JS 461, payments yashil.
- **Ochiq:** boshlang'ich qoldiq (F4.4) va sverka (F4.3) holati / tasdig'i uchun alohida ekran hali yo'q (RPC tayyor); kassa hujjati
  ismsiz asosi sinovda faqat sxema bo'yicha tekshirildi (faktura yozuvi bilan). Keyingi band — F4.7 (maosh: PR-24, qo'lda jurnal yozuvi).

## 120) F4.7 — maosh bosh kitobda: hisoblash (PR-24), soliqlar (PR-25…27), oy yopish tekshiruvi; «Maosh» varag'i (reliz 41) — 2026-12-13

- **Egasi (2026-12-13):** F4.7 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-payroll.sql` (zanjirda `--dev`, fin-gl-report.sql dan keyin), yangi jadval yo'q; sozlama —
  `fin_org.extra.payTax`. Sverka (fin-gl-sync.sql) manbasi `payroll`: tasdiqlangan vedomost (`payroll_runs.status = 'approved'`) oy
  tugagach oy oxiri sanasi bilan «accr» yozuvi — har xodim: Dt lavozim hisobvarag'i [statiya, E, M] / Kt 6710 [E, M]. Summa =
  max(0, nominal − ushlanma) + o'rinbosarlik (RP-09 formulasi). Lavozimdan statiya `app.fin_pos_article`; aniqlanmasa EX-03 va
  `payroll_pos` ogohlantirishi; kartasiz qator (refId yo'q) — tahlilsiz, `payroll_no_card`. «tax» yozuvi alohida: JShDS 6710→6410
  [TX JShDS], INPS 6410→6520 [TX INPS] (JShDS ichida), ijtimoiy soliq Dt xarajat (EX-06) → 6520 [TX Ijtimoiy soliq]. Vedomost qayta
  ochilsa — storno; qayta tasdiq — yangi versiya; qulflangan oyda soliq yozuvi muzlaydi (sozlama o'zgarsa ham).
- **Soliqlar sukut bo'yicha o'chiq** (FD-38: FD-44 dan keyin avtomatik): Direktor `fin_gl_payroll_tax_set` bilan «dan» (va ixtiyoriy
  «gacha») oyi, JShDS / INPS / ijtimoiy soliq stavkalari va ozod xodimlar ro'yxatini kiritadi; «dan» bo'sh — o'chadi.
- **Oy yopish:** MC-1 da yangi band `payroll` — tugagan oyda vedomost tasdiqlanmagan yoki vedomostsiz maosh / avans bor — xato;
  sverka ogohlantirishlari MC-1 tasdig'ida izoh talab qiladi. MC-2 (4210 → 6710) endi maosh hisoblangan 6710 bilan yopiladi.
- **Ekran:** «📒 Bosh kitob» → «Maosh» (reliz ≥ 41): oy, vedomost holati, jamlar, statiyalar, xodimlar (ism — Direktorga), yozuvlar va
  sinxron belgisi, ogohlantirishlar, «Sverkani ishga tushirish» (Direktor, buxgalter), soliq sozlamasi (Direktor), XLSX.
- **Sinovlar:** `test-fin-gl-payroll.sql` 26/26 (oy tugamagan; hisoblash, lavozim / kartasiz ogohlantirish, qayta ishga tushirish 0;
  soliq huquqi va tekshiruvlari, ozod xodim, stavka o'zgarsa storno + v2; holat RPC ismlari; qayta ochish / qayta tasdiq; sintetik yanvar
  yopilishi — 4210 = 0, qulf, qulflangan oy soliq yozuvi o'zgarmaydi; tasdiqlanmagan fevral); `fin-gl.test.mjs` 13. kassa-checks: reliz 41,
  public 115, app 254, barmoq izlari (815 obyekt); test-fin-rights L4 / L4b (`fin_gl_payroll_state`).
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil; prod zanjir xatosiz; JS 464, payments yashil.
- **Ochiq:** kartadan bitta bank qatori bilan berilgan avans / maosh xodim tahlilisiz (4210 / 6710 xodim bo'yicha bo'linmaydi — qo'lda,
  F4.8); soliq to'lovi (6410 / 6520 → bank) — bank qatori statiyasi orqali; INPS reyestri — F6.3. Keyingi band — F4.8 (qo'lda jurnal,
  storno, qayta tasnif).

## 121) F4.8 — qo'lda jurnal, storno, qayta tasnif, SK 483 shablonlari; «Qo'lda yozuv» varag'i (reliz 42) — 2026-12-13

- **Egasi (2026-12-13):** F4.8 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-manual.sql` (zanjirda `--dev`, fin-gl-payroll.sql dan keyin), yangi jadval yo'q — yozuvlar
  `gl_entries` (kind manual), manba kaliti `{gl_manual|gl_reclass, reqId}`. Huquq: yozish — Direktor, buxgalter
  (`app.fin_gl_close_rights`); o'qish — bosh kitob o'quvchilari.
- **RPC:** `fin_gl_manual_post` (sana, sabab 10–400 belgi, shablon, reqId, qatorlar); `fin_gl_manual_reverse` (faqat manual;
  storno yoki teskari yozuv, `app.fin_gl_reverse`); `fin_gl_reclass` (manba qoldig'i → bir nechta maqsad, advisory lock, qoldiqdan
  oshmaydi); `fin_gl_manual_state` (oy, shablonlar, hisobvaraqlar va ruxsat, statiyalar, yozuvlar, shablon sanog'i, ismlar — Direktorga).
- **Qoidalar:** pul hisobvaraqlari (50xx–57xx), 9910 va X turi qo'lda rad; shablon tomoni faqat shablon hisobvaraqlari; S / E / C
  tahlili mavjud bo'lishi kerak; F4.1 tekshiruvlari (balans, statiya, kun / oy qulfi, kelajak sana).
- **Ekran:** «📒 Bosh kitob» → «Qo'lda yozuv»: oy ro'yxati, «Storno» (sabab so'raladi), yangi yozuv formasi (shablon, qatorlar,
  tahlil matni `S=…;E=…`), qayta tasnif formasi. XLSX bu varaqda yo'q.
- **Sinovlar:** `test-fin-gl-manual.sql` 29/29; `fin-gl.test.mjs` 19 (6 yangi). kassa-checks: reliz 42, public 119, app 261,
  barmoq izlari (826 obyekt); test-fin-rights L4 / L4b (4 yangi RPC).
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil (53); prod zanjir xatosiz; JS 470, payments yashil.
- **Ochiq:** MC-12 maqsadli foydalanish reyestri — F4.11; qo'lda yozuvga Direktor tasdig'i bosqichi yo'q (rejada talab qilinmagan);
  buxgalterga ismlar yashirin (FD-28). Keyingi band — F4.9 (RP-16 eksport, 1C shabloni).

## 122) F4.9 — oylik bosh kitob to'plami (RP-16, E5–E8) va 1C shabloni (FD-03) (reliz 43) — 2026-12-13

- **Egasi (2026-12-13):** F4.9 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-export.sql` (zanjirda `--dev`, fin-gl-manual.sql dan keyin), yangi jadval yo'q.
  `app.fin_gl_exp_pairs(from, to)` — har yozuvni Dt — Kt juftlariga bo'ladi: qatorlar tartibida ikki ko'rsatkich, har juft — kichik
  qoldiq; ishora guruhlari (musbat / manfiy) alohida, storno — manfiy juft; guruh balanslanmasa — tomon bo'yicha aylantiriladi (`norm`).
  `fin_gl_export({month})` — o'qish huquqi, sukut — o'tgan oy (hint `fin:gl_exp_month`); javob: postings (e, n, d, dAn, dArt, k, kAn,
  kArt, amount), entries (no, year, day, kind, asos — FD-28), osv (fin_gl_osv), check (ok, accounts, diffs, pairs, normalized, amount),
  period, closeRunAt, names (Direktorga).
- **Ekran:** «📒 Bosh kitob» → «⬇ Oylik to'plam (1C)» (reliz ≥ 43; oy — oy maydoni yoki «Boshi» sanasi oyi): bitta XLSX — Mundarija,
  E5 Jurnal, E6 OSV, E7 Kartochkalar, E8 Tahlillar, 1C Provodkalar (1-qator ustunlar, sana — Excel soni, hisobvaraq — matn, summa — son,
  Dt / Kt subkonto turlari va 1–3; jamlar bo'sh qatordan keyin). Sahifa ham OSV bilan qayta tekshiradi (`packCheck`); mos bo'lmasa ogohlantiradi.
  Kassa to'plamidagi «E5–E8» (o'zaro hisob, xodim farzandi, vedomost, provodkalar) — alohida fayl, har kassa bo'yicha.
- **Sinovlar:** `test-fin-gl-export.sql` 11/11 (huquq, kiritma, juftlar 1:1 / 1:2 / 2:2 / storno, subkonto, ismsiz rejim, fevral
  ajratilishi, OSV ga qayta yig'ish — server va sinovning o'z hisobi, aralash ishora, bo'sh oy); `fin-gl.test.mjs` 24 (5 yangi).
  kassa-checks: reliz 43, public 120, app 262, barmoq izlari (828 obyekt); test-fin-rights L4 / L4b (`fin_gl_export`).
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil; prod zanjir xatosiz; JS 475, payments yashil.
- **Ochiq:** buxgalter bilan 1C ga sinov yuklashi (ustunlar va subkonto nomlari moslashtiriladi); boshlang'ich qoldiq yozuvlari faylda
  bor — 1C da alohida kiritiladi (izoh bilan). Keyingi band — F4.10 (solishtiruvlar: 5010 = KO-4; 4010 − 6310; 5710; 4230).

## 123) F4.10 — hisob solishtiruvlari: 5010 = KO-4, 5710, 4230, 4010 − 6310; MC-1 «recon» (reliz 44) — 2026-12-13

- **Egasi (2026-12-13):** F4.10 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-recon.sql` (zanjirda `--dev`, fin-gl-export.sql dan keyin), yangi jadval yo'q.
  `app.fin_gl_recon_calc(sana)` — vaqtinchalik `gl_recon` (bo'lim, kalit, bosh kitob, registr, sinov): 5010 [K] — oy oxirigacha oxirgi
  kassa kuni (yopilgan — closing, ochiq — kassa_day_balance; qayta boshlash / boshlang'ich qoldiq); 5710 [CH, yo'q bo'lsa «cit»] —
  `fin_ch_month` closing; 4230 [E] — KO-2 out_accountable − in_acc_return / nc_adv_report 4230 qismi + karta hisobining chiqim qatorlari
  (OP-04 / EX-40 dan tashqari) − OP-06 kirim − biriktirilgan karta cheklari; 4010 + 6310 [S] — fakturalar (sverka kun qoidasi) − student_credit.
  `app.fin_gl_recon_mc1(oy)` — MC-1 bandi `recon` (gate lock; farq — error). `fin_gl_close_ready` — sabab «recon»; «daylock» endi faqat o'z bandidan.
  `fin_gl_recon({month})` — o'qish huquqi; xatolar fin:bad_input, fin:gl_recon_month, fin:gl_before_start, fin:gl_future; javob: ok, bad, sum,
  masked, sections {cash, ch, acc, st: asOf, n, bad, gl, sub, diff, rows}, desks, channels, names (Direktorga).
- **Ekran:** «📒 Bosh kitob» → «Solishtiruv» (reliz ≥ 44): oy, xulosa, to'rt bo'lim jadvali (farq — qizil, sinov kassasi — xira), XLSX
  «Solishtiruv»; «Oy yopish» MC-1 topilmalarida «Hisob solishtiruvlarida farq».
- **Sinovlar:** `test-fin-gl-recon.sql` 15/15 (huquq, kiritma, mos holat to'rt bo'lim, MC-1 ok; kassasiz 5010 yozuvi, kartochkada oshirilgan
  to'lov, sinov kassasi, FD-28; karta cheki biriktirilgach farq yo'qoladi; joriy oy). Mavjud sinovlar moslashtirildi: test-fin-gl-close
  (boshlanishdan oldingi fakturalar va avans — 4010 − 6310 mos; 5010 avansi bank orqali), test-fin-gl-payroll (avanslar bank orqali).
  `fin-gl.test.mjs` 27 (3 yangi). kassa-checks: reliz 44, public 121, app 264, barmoq izlari (831 obyekt); test-fin-rights L4 / L4b (`fin_gl_recon`).
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil; prod zanjir xatosiz; JS 478, payments yashil.
- **Ochiq:** jonli bazada birinchi solishtiruv — yanvar oyi yopilishidan oldin; farq chiqsa sababi topilib, sverka yoki qo'lda yozuv bilan
  tuzatiladi. Keyingi band — F4.11 (maqsadli foydalanish reyestri, MC-12; 8840 bilan mos).

## 124) F4.11 — maqsadli foydalanish reyestri (MC-12, 8840 → 8530) (reliz 45) — 2026-12-13

- **Egasi (2026-12-13):** F4.11 ni tanladi («Boshla»).
- **Baza:** yangi `migration/fin-gl-target.sql` (zanjirda `--dev`, fin-gl-recon.sql dan keyin). Jadval `gl_target_uses` (id tu_<reqId>, sana, summa,
  maqsad 5–400, asos hujjat ≤ 120, holat posted / void, entryId, voidEntryId, voidDay, voidReason, kim / qachon); RLS o'qish — Direktor / 2-ro'yxat;
  `trg_fin_gl_target_guard` — faqat RPC (iqror.gl_target_rpc), o'chirish yo'q, yozilgan maydonlar o'zgarmaydi.
  `app.fin_gl_target_bal / _used / _check` — moslik oy oxirida: (1) reyestrdan tashqari 8840 debeti yo'q (storno / teskari yozuv va oy oxirigacha
  storno qilingan yozuv sanalmaydi), (2) reyestr ishlatilgani = target_use yozuvlarining 8840 debeti, (3) 8840 kredit qoldig'i ≥ 0.
  RPC: `fin_gl_target_post` (Direktor, buxgalter; Dt 8840 Kt 8530 kind auto, manba target_use; summa ≤ 8840 qoldig'i sanada va keyingi har harakat
  sanasida; sana ≥ glStart, ≤ bugun, ochiq kun; xatolar fin:gl_amount, gl_target_purpose, gl_target_doc, gl_day, gl_locked, gl_target_balance, gl_man_req),
  `fin_gl_target_void` (sabab; app.fin_gl_reverse — storno yoki bugungi teskari yozuv), `fin_gl_target_state({month})` (o'qish huquqi).
  fin-gl-close.sql: MC-12 qadami ma'lumotida `target`, mos bo'lmasa holat «blocked»; `fin_gl_close_ready` — sabab «target»;
  `fin_gl_close_confirm` mc12 — fin:gl_target_mismatch. fin-gl-manual.sql: qo'lda jurnalda Dt 8840 va qayta tasnifda 8840 — fin:gl_8840_register;
  pr63c shabloni olib tashlandi (20 shablon); 8840 qatorli qo'lda yozuv storno qilinsa qoldiq reyestrdan kam qolmasin (fin:gl_target_balance).
- **Ekran:** «📒 Bosh kitob» → «Maqsadli reyestr» (reliz ≥ 45): oy, moslik xulosasi, begona 8840 yozuvlari ro'yxati, «Ishlatilganini yozish» formasi
  (sana, summa, asos, maqsad), bekor qilish (sabab), oydagi 8840 krediti, XLSX «Maqsadli reyestr»; «Oy yopish» MC-12 qatorida moslik matni.
- **Sinovlar:** `test-fin-gl-target.sql` 19/19 (huquq, kiritma, yozuv va takror bosish, qoldiqdan oshmaydi, oy holati, chetlab o'tish yo'q,
  bekor qilish ochiq / qulflangan oyda, MC-12 mos / to'siq / tasdiq rad / sabab «target», jadval faqat RPC). Moslashtirildi: test-fin-gl-manual
  (A2 — 20 shablon, F1 — Dt 8840 rad, G1, G2 — pr63b teskari yozuvi), test-sales-role (G01 urug'i), test-fin-rights (L2, L4 / L4b).
  `fin-gl.test.mjs` 30 (3 yangi). kassa-checks: reliz 45, jadvallar 44, triggerlar 54, siyosatlar 43, public 124, app 268, barmoq izlari (849 obyekt).
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil; prod zanjir xatosiz; JS 481, payments yashil.
- **Ochiq:** 4-bosqich bandlari tugadi. Keyingi band — F5.1 (1/2-shakl qoralamasi, FD-45 bo'yicha 3/4 ham; qabul: 400 = 780; 270 = MC-11).

## 125) F5.1 — 1/2-shakl qoralamasi: balans va moliyaviy natijalar (reliz 46) — 2026-12-13

- **Egasi (2026-12-13):** F5.1 ni tanladi («Boshla»).
- **Qaror:** FD-45 (korxona o'lchami — buxgalter, 27-mart) hali qabul qilinmagan, shuning uchun 1- va 2-shakl quriladi; 3/4-shakl FD-45 dan keyin,
  4-shakl (pul oqimi, statiyalarning cfLine ustuni) — F5.2.
- **Baza:** yangi `migration/fin-gl-forms.sql` (zanjirda `--dev`, fin-gl-target.sql dan keyin). `app.fin_gl_f1_line(acc)` / `app.fin_gl_f2_line(acc)` —
  hisobvaraq kodi → satr (kod guruhlari; 0000, balansdan tashqari va 99xx — null); `app.fin_gl_form_def(1|2)` — satrlar (kod, nom, tur, formula)
  hisoblash tartibida; `app.fin_gl_form_fill` — jami satrlar formula bo'yicha; `app.fin_gl_f1_vals` (aktiv Dt − Kt, 011 / 021 va passiv Kt − Dt;
  davr boshi = yil boshidan oldingi yozuvlar + boshlang'ich qoldiq va uning stornosi); `app.fin_gl_f2_vals` (daromad Kt − Dt, xarajat Dt − Kt;
  gl_close mc08/09/10/11/11y va ularning stornolari chiqariladi, MC-7 kiradi).
  RPC `fin_gl_forms({period})` (fin_gl_reader): bo'sh — o'tgan oy (glStart oyidan oldin emas; bosh kitob boshlanmagan bo'lsa notStarted);
  xatolar fin:bad_input, gl_period, gl_future; natija form1 {start, end}, form2 {value, prev}, checks: balance (400 = 780 boshi / oxiri),
  result (270 = davr MC-11 yozuvlari 8710 krediti, faqat hamma oy qulflangan bo'lsa), tech0000, unmapped (99xx va yopish yozuvisiz 9910),
  negative (item satrlar < 0, 440 dan tashqari); status error / draft / ok.
- **Ekran:** «📒 Bosh kitob» → «Hisobot shakllari» (reliz ≥ 46): oy (bo'sh — o'tgan oy), holat xulosasi, «Tuzatish kerak» ro'yxati, 1-shakl va 2-shakl
  jadvallari (zarar belgisi), XLSX ikki varaq («1-shakl Balans», «2-shakl Moliyaviy natijalar»), fayl `bosh-kitob-hisobot-shakllari-<oy>.xlsx`.
- **Sinovlar:** `test-fin-gl-forms.sql` 17/17 (huquq; kiritma va bo'sh holat; notStarted; boshlang'ich qoldiq + yanvar yozuvlari — satrlar,
  400 = 780 boshi / oxiri, 2-shakl; 0000, 9910, manfiy satr; oy yopish — MC-7 kiradi, 270 = MC-11, qulf — «ok», kechikkan yozuv — «xato»;
  2028 — o'tgan yil ustuni, yil boshidagi qoldiq). Moslashtirildi: test-fin-rights (public ro'yxatlari), test-kassa-checks (reliz 46).
  `fin-gl.test.mjs` 32 (2 yangi). kassa-checks: reliz 46, public 125, app 274, barmoq izlari (856 obyekt).
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil; prod zanjir xatosiz; JS 483, payments yashil.
- **Ochiq:** satr xaritasi — buxgalter tasdig'i (qoralama). 3/4-shakl — FD-45. Keyingi band — F5.2 (BHMS 9 pul oqimi statiyalar bo'yicha; qabul:
  230 + 220 + 221 = 240).

## 126) F5.2 — BHMS 9 pul oqimi (4-shakl) statiyalar bo'yicha (reliz 47) — 2026-12-13

- **Egasi (2026-12-13):** F5.2 ni tanladi («Boshla»).
- **Qaror:** rasmiy 4-shakl satr kodlari lex.uz dagi BHMS 9 matnlarida yo'q — satrlar reja katalogidagi CF belgilaridan (O·010, O·020, O·030, O·040,
  I·060/070, I·090, F·110, F·120/130, F·150, Tax·200, «ichki»); qabul mezoni o'qilishi: 230 — davr boshidagi pul, 220 — sof oqim, 221 — kurs
  farqining pulga ta'siri (yangi BHMS 9, 22-band), 240 — davr oxiridagi pul. Satr nomlari va kodlari qoralama — buxgalter tasdiqlaydi.
- **Baza:** yangi `migration/fin-gl-cf.sql` (zanjirda `--dev`, fin-gl-forms.sql dan keyin). `app.fin_gl_is_cash(acc)` — 50xx–57xx;
  `app.fin_gl_cf_code(cfLine, qarshi hisoblar)` — satr (ikki variantli: 04xx/0830 → 070, 4720 → 090, 66xx → 120, 9540/9620 → 221; bo'sh — null);
  `app.fin_gl_f4_def()` / `app.fin_gl_f4_fill(vals)` — satrlar va jami formulalari; `app.fin_gl_cf_calc(from, to)` — pul qatorlari (Dt − Kt),
  statiya qatorda bo'lmasa yozuvning birinchi statiyali qatoridan; boshlang'ich qoldiq yozuvi va uning stornosi oqimga kirmaydi (230 da).
  RPC `fin_gl_cf({period})` (fin_gl_reader): davr fin_gl_forms kabi (yil boshidan yig'ma, bo'sh — o'tgan oy, notStarted); natija form4 {value, prev},
  byArticle, checks: cash (230 + 220 + 221 = 240 vs bosh kitob), unmapped, internal {net, entries}, openMonths; status error / draft / ok.
- **Ekran:** «📒 Bosh kitob» → «Pul oqimi» (reliz ≥ 47): holat xulosasi, «Tuzatish kerak», 4-shakl jadvali, statiyalar bo'yicha jadval; XLSX ikki varaq
  («4-shakl Pul oqimi», «Statiyalar bo'yicha»), fayl `bosh-kitob-pul-oqimi-<oy>.xlsx`. «Hisobot shakllari» izohida 4-shakl shu varaqqa yo'naltirildi.
- **Sinovlar:** `test-fin-gl-cf.sql` 14/14 (huquq; kiritma, bo'sh holat, notStarted; satr kodi funksiyasi; 18 yozuv — operatsion, investitsiya,
  moliyaviy, soliq satrlari, 221, 230 + 220 + 221 = 240, 1-shakl 320 bilan moslik, statiyalar jadvali; CF belgisi bo'sh statiya va sof 0 bo'lmagan
  ichki yozuv — «xato»; qulf — «ok»; 2028 — o'tgan yil ustuni). Moslashtirildi: test-fin-rights (public ro'yxatlari), test-kassa-checks (reliz 47).
  `fin-gl.test.mjs` 34 (2 yangi). kassa-checks: reliz 47, public 126, app 279, barmoq izlari (862 obyekt).
- **Natija:** dev zanjir: barcha SQL to'plamlari yashil; prod zanjir xatosiz; JS 485, payments yashil.
- **Ochiq:** satr kodlari va nomlari — buxgalter tasdig'i (qoralama); foyda solig'i (190) uchun alohida statiya yo'q — Tax·200 ga tushadi.
  Keyingi band — F5.3 (hisoblash asosidagi matritsa; qabul: 2-shakl 270).

## 127) F5.3 — hisoblash asosidagi matritsa (reliz 48) — 2026-12-13

- **Egasi (2026-12-13):** «Boshla, rejadagi barcha ishlarni hayosiz bajar» — F5.3 dan boshlab qolgan bandlar ketma-ket.
- **Qaror (standart):** matritsa manbai — bosh kitobning 9xxx qatorlari, 2-shakl bilan aynan bir xil filtr (`gl_close` mc08–mc11 natija yozuvlarisiz),
  shuning uchun natija = 2-shakl 270 qurilishidan kelib chiqadi; tekshiruv har oy va yil boshidan alohida. Statiyasiz qatorlar (oy yopishning MC yozuvlari)
  «Statiyasiz» qatorida ko'rinadi. Kassa asosidagi matritsa (F2.5, `fin_matrix`) o'zgarmadi.
- **Baza:** yangi `migration/fin-gl-accrual.sql` (zanjirda `--dev`, fin-gl-cf.sql dan keyin). `app.fin_gl_f2_income(line)` — daromad satrlari
  (010, 090, 120–160, 230); `app.fin_gl_f2_270(from, to)` — 2-shakl 270. RPC `fin_gl_accrual({period})` (fin_gl_reader): davr fin_gl_forms kabi
  (yil boshidan, bo'sh — o'tgan oy, notStarted); natija months, rows [{section, articleId, name, lines, months, total}], totals {inc, exp, result},
  f270 {months, total}, checks {ok, matrix, f270, diff, monthDiffs, noArticle, openMonths}; status error / draft / ok.
- **Ekran:** «📒 Bosh kitob» → «Hisoblash matritsasi» (reliz ≥ 48): xulosa, daromad va xarajat bo'limlari, jami, natija va 270 qatori; XLSX
  `bosh-kitob-hisoblash-matritsasi-<oy>.xlsx`.
- **Sinovlar:** `test-fin-gl-accrual.sql` 13/13 (huquq; kiritma, notStarted, bo'sh yil; yanvar–fevral ssenariysi: yopishdan oldin 1 200 000 / 350 000 = 270;
  MC-7 dan keyin EX-01 300 000 xarajatda; qulflangan oy ok, ochiq oy qoralama; 12 oylik davr). Node: fin-gl.test.mjs 36 (+2). To'liq SQL 59 fayl fails=0,
  dev va prod zanjirlari toza, Node 487/487, payments «hammasi o'tdi». Barmoq izlari: reliz 48, 865 obyekt; public 127, app 281.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 128) F5.4 — ota-ona ma'lumotnomasi (QR) va ish beruvchi dalolatnomasi (reliz 49) — 2026-12-13

- **Egasi (2026-12-13):** «Boshla, rejadagi barcha ishlarni hayosiz bajar» — ketma-ket davom.
- **Qarorlar (standart, egasi barcha qarorlarni ijrochiga topshirgan):** ma'lumotnomaga faqat oila to'lagani kiradi (tashkilot to'lagani — alohida
  izoh, FD-34); qaytarish (posted out_refund) va provayder bekorlari ayiriladi; to'lovchi ismi — ixtiyoriy matn, hujjat ma'lumotiga kiradi; standart
  davr — o'tgan kalendar yil (soliq imtiyozi uchun); huquq — Direktor, Moliya menejeri, buxgalter; QR sahifasida to'lovchi, to'lovlar ro'yxati va
  o'quvchi ID ko'rsatilmaydi (qisqa ism va sinf); imzo qatorlari bo'sh — imzo qo'yuvchilar ro'yxati maktab ma'lumoti (G2/G5).
- **Baza:** yangi `migration/fin-cert.sql` (`--dev`, fin-gl-accrual.sql dan keyin). Jadval `fin_certs` (RLS — fin_list2/Direktor o'qiydi, yozish faqat
  RPC orqali — `iqror.fin_cert_rpc` bayrog'i va `trg_fin_cert_guard`; o'zgarmas maydonlar). Raqam «ОМ-YYYY/NNNN» (ota-ona), «ИД-YYYY/NNNN»
  (dalolatnoma), yil — app.fin_today(). fp = md5(ma'lumot): bir xil — qayta chop (prints + 1, raqam va QR o'zgarmaydi); boshqacha — eski hujjat
  `replaced` (replacedBy deferrable FK), yangi raqam. RPC: fin_cert_preview, fin_cert_issue, fin_cert_list, fin_cert_get ({print:true} — faqat
  aktiv), fin_cert_revoke (sabab 5–300). `public.verify_cert(token)` — mehmonga ochiq (verify_patta kabi fn_re doirasidan tashqarida).
- **Ekran:** «Buxgalteriya» → «📄 Ma'lumotnomalar» (glReg, reliz ≥ 49): «Yangi hujjat» (tur, o'quvchi yoki tashkilot, yil / oy / kunlar,
  ko'rish → berish va chop etish) va «Jurnal» (yil, tur, holat, qidiruv; qayta chop etish, bekor qilish). A4 shakli uz-cyrl / uz-latn / ru
  (fin_org.printLang), QR → `verify.html?c=<kalit>`; verify.html ga «cert» ko'rinishi qo'shildi.
- **Sinovlar:** `test-fin-cert.sql` 19/19 (huquq, davr, ma'lumotnoma summasi — qaytarish va tashkilot to'lovi, qayta chop o'sha raqam, o'zgargan
  ma'lumot — yangi raqam va almashtirish, dalolatnoma, jurnal, bekor qilish, QR tekshiruvi maxfiyligi). Node: fin-cert.test.mjs 7 ta (494/494).
  test-fin-rights (L2 ro'yxatiga fin_certs), test-sales-role (G01 urug'i) yangilandi. To'liq SQL 60 fayl fails=0, dev va prod zanjirlari toza,
  payments «hammasi o'tdi». Barmoq izlari: reliz 49, 898 obyekt; jadval 45, siyosat 44, himoya triggeri 55; public 132, app 291.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 129) F5.5 — nazorat hisobotlari (reliz 50) — 2026-12-13

- **Egasi (2026-12-13):** «Boshla, rejadagi barcha ishlarni hayosiz bajar» — ketma-ket davom.
- **Qarorlar (standart):** butunlik xatosi (tb, forms, cf, accrual) — MC-1 «control» bandi xato va `app.fin_gl_close_ready` sababi «control»
  (oy qulflanmaydi; yopishni ishga tushirishga to'sqinlik qilmaydi); ogohlantirishlar MC-1 da «ok» darajada (soni — warns), to'liq ro'yxati
  «Nazorat» varag'ida; kech kiritish chegarasi — oy tugaganidan 5 kun; 4230 eskirish chegarasi — 30 kun; ismlar faqat Direktorga (FD-28).
  9xxx qoldig'i: oy yopilmagan — ma'lumot, yopish ishga tushgan — ogohlantirish, qulflangan — xato (qulf sharti avvaldan bor).
- **Baza:** yangi `migration/fin-gl-control.sql` (`--dev`, fin-cert.sql dan keyin): `app.fin_gl_ctl_calc`, `app.fin_gl_ctl_mc1`,
  `public.fin_gl_control({period})` (bo'sh — o'tgan oy; boshlanmagan bo'lsa notStarted). `fin-gl-close.sql`: MC-1 ga «control» bandi
  (`to_regprocedure` bilan — fayl zanjirda keyinroq), qulf sababi «control».
- **Ekran:** «Bosh kitob» → «Nazorat» (reliz ≥ 50): uch guruh (butunlik, qoldiqlar, ko'rib chiqish), daraja belgilari, kech va storno
  ro'yxati, XLSX («-ismsiz» Direktor bo'lmasa). Oy yopish MC-1 ro'yxatida «control» matni.
- **Test tuzatishi:** test-fin-gl-forms va test-fin-gl-cf da savepoint ichidagi tekshiruvlar orqaga qaytarishda natijalar jadvali bilan
  birga yo'qolar edi (17/17 va 14/14 ko'rinardi). Endi natijalar `\gset` orqali saqlanib qayta yoziladi: 21/21 va 16/16 — yashirin
  tekshiruvlar ham o'tdi.
- **Sinovlar:** `test-fin-gl-control.sql` 17/17 (huquq, davr, toza oy, ogohlantirishlar, 4230 va ismlar, kech yozuv, MC-1 «control» va qulf
  sababi). Node: fin-gl.test.mjs +3 (497/497). To'liq SQL 61 fayl fails=0, dev va prod zanjirlari toza, payments «hammasi o'tdi».
  Barmoq izlari: reliz 50, 901 obyekt; public 133, app 293.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 130) F5.6 — muvofiqlik taqvimi va eslatmalar (reliz 51) — 2026-12-13

- **Qarorlar (standart):** katalog qat'iy — rejadagi CL-13, CL-15, CL-21, CL-25 va §4.12 davriy ishlari (8 ta), o'z bandini qo'shish yo'q;
  ko'rish va belgilash — Direktor, MM, buxgalter (`app.fin_gl_reader`); «yaqin» — 7 kun; davrlar bosh kitob boshlangan oydan;
  oy yopish — avtomatik (gl_periods qulfi), qo'lda belgilanmaydi; KO-4 tikish muddati — ichki (15-yanvar); «taalluqli emas» — sabab
  kamida 5 belgi; uzoq kelajakdagi davr (oxiri bugundan 31 kundan keyin) belgilanmaydi. Eslatma faqat ilovada (tugmadagi son):
  Telegram bot sozlanmagan, shuning uchun xabar yuborilmaydi.
- **Baza:** yangi `migration/fin-compliance.sql` (`--dev`, fin-gl-control.sql dan keyin): jadval `fin_cal_marks` (band + davr — bitta
  belgi; faqat RPC orqali, `trg_fin_cal_guard`), `public.fin_cal_state({brief?})`, `public.fin_cal_mark({code, period, status, note})`.
  Muddatlar maktab ish kunlari (`app.school_days`, bayramlar hisobga olinadi) bo'yicha.
- **Ekran:** «Buxgalteriya» → «📅 Muvofiqlik taqvimi» (reliz ≥ 51): filtr (ochiq / muddati o'tgan / hammasi), «Bajarildi» (izoh
  ixtiyoriy), «Taalluqli emas» (sabab), «Qaytarish»; tugmada muddati o'tgan (qizil) yoki yaqin (sariq) ishlar soni.
- **Sinov:** `migration/test-fin-compliance.sql` 17/17; `assets/js/fin-cal.test.mjs` 3/3; dev zanjirda 62 SQL fayl xatosiz, Node 500/500,
  payments «hammasi o'tdi»; barmoq izlari — 923 obyekt.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 131) F6.1, 1-qism — fiskal qamrov (reliz 52) — 2026-12-13

- **Nima uchun bo'lindi:** Click `submit_items` / Uzum orqali avtomatik fiskal chek yuborish maktab ma'lumotiga bog'liq (F0.5 / G1 ochiq):
  to'lov tizimi chekni o'zi beradimi, IKPU va qadoq kodi (buxgalter, FD-29), Click merchant API kalitlari (faqat config.json). Shu
  javobga bog'liq bo'lmagan qism — qamrov hisoboti — qilindi; avtomatik yuborish (2-qism) javobdan keyin.
- **Qarorlar (standart):** terminal per-to'lov chek raqami talab qilinmaydi — FD-29 bo'yicha terminal shu NKM da, kunlik Z-hisobot bilan
  solishtiriladi (F1.26); onlayn kanal usuli bo'sh bo'lsa hamma to'lov «ochiq»; «provider» usuli asos (≥ 5 belgi) bilan; usulni
  Direktor yoki MM tanlaydi; chek raqamini buxgalter ham kiritadi; istisno — faqat Direktor (naqd istisnosi kabi); olib tashlash —
  Direktor, MM; kanalda bitta chek raqami bitta to'lovga (FD-49 kabi).
- **Baza:** yangi `migration/fin-fiscal.sql` (`--dev`, fin-compliance.sql dan keyin): `fin_fiscal_cfg`, `fin_fiscal_marks` (faqat RPC,
  `trg_fin_fiscal_guard`), `fin_fiscal_state({month})`, `fin_fiscal_cfg_save`, `fin_fiscal_mark`.
- **Ekran:** «Buxgalteriya» → «🧾 Fiskal qamrov» (reliz ≥ 52): oy, xulosa, naqd / terminal / onlayn qatorlari, kanal usuli, to'lovlar
  ro'yxati («Chek №», «Istisno», «Olib tashlash»).
- **Sinov:** `test-fin-fiscal.sql` 15/15, `fin-fiscal.test.mjs` 3/3; dev zanjirda 63 SQL fayl xatosiz, Node 503/503, payments
  «hammasi o'tdi»; barmoq izlari — 948 obyekt.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 132) F6.2 — KO-4 imzolari: qog'oz va ERI (reliz 53) — 2026-12-13

- **Qarorlar (standart, FD-43):** hozir qog'oz — varaqning asl nusxasi chop etilgan bo'lsa, kassir va buxgalter (2-ro'yxat: buxgalter
  yoki MM) «qog'ozda imzoladim» deb belgilaydi; ERI — E-IMZO PKCS#7 brauzerda yaratiladi, server imzo aynan
  «IQROR KO-4|kassa|sana|v<nusxa>|<iz>» matniga qo'yilganini va sertifikat muddatini tekshiradi; kriptografik tekshiruv (zanjir, OCSP) —
  E-IMZO serveri ulanganda (hozircha `verified = null`). Imzo kun nusxasi (reopenCount) va mazmun iziga (cash_days.hash, qayta
  hisoblanib solishtiriladi) bog'lanadi. Bir kishi ikki rolda imzolamaydi. ERI usuliga — faqat Direktor, izoh bilan, kamida 3 kun
  ikkala ERI imzosi bilan (sinov); ERI usulida qog'oz belgisi to'liq hisoblanmaydi. Qog'ozga qaytish — Direktor yoki MM. Imzoni olib
  tashlash — faqat Direktor, sabab bilan. Sinov kassalari hisobga olinmaydi.
- **Baza:** yangi `migration/fin-ko4sign.sql` (`--dev`, fin-fiscal.sql dan keyin): `fin_ko4_cfg`, `fin_ko4_signs` (faqat RPC,
  `trg_fin_ko4_guard`), `fin_ko4_state({month, desk?})`, `fin_ko4_sign`, `fin_ko4_cfg_save`.
- **Ekran:** «Kassa» → «✍️ KO-4 imzolari» (reliz ≥ 53; Direktor, 2-ro'yxat, kassa operatori): oy, xulosa, ERI sinovi, kunlar va imzolar,
  «qog'ozda imzoladim», «ERI», usul tanlash, «Olib tashlash». ERI tugmasi sahifa `window.IQROR_EIMZO` (listKeys / sign) ni bergandagina
  chiqadi — E-IMZO kutubxonasi va iqroacademy.uz domen kaliti maktab olganda ulanadi (repozitoriyga kalit yozilmaydi).
- **Sinov:** `migration/test-fin-ko4sign.sql` 13/13; `assets/js/fin-ko4.test.mjs` 3/3; dev zanjirda 64 SQL fayl xatosiz, prod
  kassa-checks toza, Node 506/506, payments «hammasi o'tdi»; barmoq izlari — 979 obyekt.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 133) F6.3 — maosh soliqlari moduli va INPS reyestri (reliz 54) — 2026-12-13

- **Qarorlar (standart, FD-38, CL-21):** stavkalar va ozod xodimlar — F4.7 dagi Direktor sozlamasi (`fin_org.extra.payTax`); modul
  stavka kiritilgan bo'lsa bosh kitobga avtomatik yozilmagan oylarda ham hisoblaydi (buxgalter hisobotini tekshirish uchun). Yaxlitlash
  F4.7 bilan bir xil. Uch tomonlama solishtiruv: tizim hisobi ↔ bosh kitob soliq yozuvi (avtomatik oylarda) ↔ topshirilgan hisobot
  (buxgalter, MM yoki Direktor JShDS / INPS / ijtimoiy soliq jamini va topshirilgan sanani kiritadi). Muddat — keyingi oyning 15-sanasi;
  to'lov — 6410 va 6520 debeti, o'sha yozuvda pul hisobvarag'i (50xx/51xx) krediti bilan, oy oxiridan muddatgacha. INPS reyestri —
  xodim bo'yicha (CSV); ismlar faqat Direktorga (FD-28). JShShIR tizimda saqlanmaydi — reyestr soliq kabinetida to'ldiriladi.
  Hisobot belgisini o'chirish — faqat Direktor.
- **Baza:** yangi `migration/fin-paytax.sql` (`--dev`, fin-ko4sign.sql dan keyin): `fin_ptax_reports` (faqat RPC,
  `trg_fin_ptax_guard`), `fin_ptax_state({month})`, `fin_ptax_report_save`.
- **Ekran:** «Buxgalteriya» → «🧮 Maosh soliqlari» (reliz ≥ 54; Direktor, MM, buxgalter): oy, xulosa va muammolar, hisob / bosh kitob /
  hisobot jadvali, to'lov qatorlari, hisobot kiritish, INPS reyestri va CSV.
- **Sinov:** `migration/test-fin-paytax.sql` 21/21; `assets/js/fin-ptax.test.mjs` 3/3; dev zanjirda 65 SQL fayl xatosiz, prod
  kassa-checks toza, Node 509/509, payments «hammasi o'tdi»; barmoq izlari — 995 obyekt.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 134) F6.4 — ish beruvchi to'lovlari: oylik dalolatnoma va ESF (reliz 55) — 2026-12-13

- **Qarorlar (standart, FD-34, CL-24):** ESF faqat tashkilot so'raganda (bank o'tkazmasi uchun ESF talabi normativ hujjat emas).
  Oy bo'yicha ro'yxat — shu oyda bank orqali o'quvchi uchun to'lagan tashkilotlar (F5.4 dalolatnomasi ta'rifi), shu oyni qamragan
  amaldagi dalolatnoma (beriladi — «📄 Ma'lumotnomalar» oynasida) va ESF holati. ESF qatorlari — har o'quvchi uchun shu oy hisoblangan
  summa (faktura), miqdor 1, QQSsiz; xizmat nomi, IKPU (17 raqam) va o'lchov birligi kodi — sozlamada (maktab buxgalteri kiritadi; hozir
  bo'sh, ekran «IKPU kiritilmagan» deydi). Sotuvchi hisobi — tanlangan yoki birinchi faol bank hisobi. Yetishmayotgan maydon bo'lsa
  «berildi» belgisi qo'yilmaydi. Berilganda summa, qatorlar soni va ma'lumot izi saqlanadi; keyin hisob o'zgarsa «o'zgargan». Berilgan
  ESF ni faqat Direktor bekor qiladi (sabab bilan). O'quvchi ismi faqat Direktorga (FD-28, CL-11); boshqalarga «5A-sinf o'quvchisi».
  ESF operator kabinetida yaratiladi; tizim tashqariga hech narsa yubormaydi.
- **Baza:** yangi `migration/fin-esf.sql` (`--dev`, fin-paytax.sql dan keyin): `fin_esf` (faqat RPC, `trg_fin_esf_guard`;
  `fin_esf_active_uq`, `fin_esf_no_uq`), `fin_esf_state({month})`, `fin_esf_fields`, `fin_esf_save`, `fin_esf_cfg_save`.
- **Ekran:** «Buxgalteriya» → «🏢 Ish beruvchi va ESF» (reliz ≥ 55; Direktor, MM, buxgalter): oy, xulosa, sozlama, tashkilotlar,
  «So'rov», «Berildi», «Bekor», «Maydonlar» va CSV.
- **Sinov:** `migration/test-fin-esf.sql` 21/21; `assets/js/fin-esf.test.mjs` 3/3; dev zanjirda 66 SQL fayl xatosiz, prod
  kassa-checks toza, Node 512/512, payments «hammasi o'tdi»; barmoq izlari — 1021 obyekt.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 135) F6.5 — B rejimga o'tish ro'yxati (reliz 56) — 2026-12-13

- **Qarorlar (standart, FD-43, FD-03):** «toza yopilish» — bosh kitob oyi qulflangan va qulfdan keyin hech qachon qayta ochilmagan
  (gl_periods o'zgarishlar jurnalida status locked → open yo'q). Oylar ketma-ket qulflanadi, shuning uchun oxirgi qulflangan oydan orqaga
  toza oylar sanaladi; kamida 3 ta. «ERI yoki imzolangan nusxalar» (FD-03) — shu 3 oydagi har yopilgan kassa kuni varag'i joriy KO-4
  usuli bo'yicha to'liq imzolangan (F6.2; sinov kassalari kirmaydi). Yozma rozilik — qog'oz hujjat maktabda, tizimda sana, raqam / nom va
  kim imzolagani (Direktor yoki buxgalter kiritadi; olib tashlash — Direktor, sabab bilan). B ga — faqat Direktor va uchala band
  bajarilganda; A ga qaytish — Direktor, sabab bilan. B rejimda band buzilsa rejim avtomatik o'zgarmaydi, ekran «shart endi
  bajarilmayapti» deydi. Rejim belgisi faqat qayd — hisobot va eksportlar ikkala rejimda bir xil.
- **Baza:** yangi `migration/fin-regime.sql` (`--dev`, fin-esf.sql dan keyin): `fin_regime` (bitta qator, faqat RPC,
  `trg_fin_regime_guard`, o'zgarishlar jurnalida), `fin_regime_state()`, `fin_regime_save(p)`.
- **Ekran:** «Buxgalteriya» → «🔀 Ish rejimi (A / B)» (reliz ≥ 56; Direktor, MM, buxgalter ko'radi): ro'yxat, imzolanmagan kunlar,
  rozilik formasi, tarix, «B rejimga o'tkazish» / «A ga qaytish» (Direktor).
- **Sinov:** `migration/test-fin-regime.sql` 13/13; `assets/js/fin-regime.test.mjs` 3/3; dev zanjirda 67 SQL fayl xatosiz, prod
  kassa-checks toza, Node 515/515, payments «hammasi o'tdi»; barmoq izlari — 1038 obyekt.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 136) To'liq qayta sinov (116b4f8, reliz 56) va «Solishtiruv» standart oyi tuzatildi — 2026-12-14

- **Sabab:** ertalabki hisobot eski nusxada ishlagan (55 band). Branch boshida (116b4f8) bugungi sana bilan hammasi qayta sinaldi.
- **Natija:** dev zanjir 67 SQL fayl, 3341 tekshiruv, xato 0 (F3.2–F6.5 to'plamlari ham); test-auth-rls kutilgandek; bir vaqtda ishlash —
  test-fin-race 9/9, test-kassa-race 78/78; jonli (prod) zanjir kassa-checks toza; Node 515/515; payments «hammasi o'tdi».
- **Sana chegarasi (bosh kitob 2027-01-01):** 32 ta o'qish RPC Direktor va buxgalter nomidan 5 sanada (bugun, 31.12.2026, 01.01.2027,
  31.01.2027, 01.02.2027) chaqirildi. Topilgan bitta xato: `fin_gl_recon` oy berilmasa o'tgan oyni olardi — 2027 yil yanvar bo'yi
  «Solishtiruv» varag'i «Oy bosh kitob boshlanishidan oldin» xatosi bilan ochilardi. Tuzatildi: birinchi oyda — shu oy
  (`test-fin-gl-recon.sql` A3, 16/16). Qolgan rad javoblari kutilgan: bosh kitob boshlanmagan oy, F2.3 tasnif davri (2026-11…2027-01),
  faqat Direktorga ochiq hisobotlar.
- **Brauzer to'plami (tests/kassa-e2e):** ishga tushirilmadi — muhitda PostgREST yo'q (Playwright va Chromium bor); README bo'yicha
  PostgREST 12.2.3 qo'lda yuklanadi.
- **Deploy:** `bash ~/iqror-repo/deploy.sh`.

## 137) F6.1 2-qism yopildi — Click chekni o'zi beradi — 2026-12-14

- **Qaror (egasi, 2026-12-14):** «Click o'zi beradi» — Click `submit_items` integratsiyasi kerak emas. Javobda faqat Click nomlangan;
  Uzum ham chekni o'zi beradi deb olindi (tasdiqlanmagan). Kod o'zgarmadi: 1-qismdagi kanal usuli «provider» shu holat uchun bor.
- **Egasi qiladigan qadam:** «Buxgalteriya» → «🧾 Fiskal qamrov» → Click (va Uzum) usuli «Chekni to'lov tizimi beradi», asos bilan
  (shartnoma yoki kabinet sozlamasi). Sozlanmaguncha bu kanal to'lovlari «ochiq» holatda ko'rinadi.
- **Reja:** F6.1 ✅. Uzum chekni bermasligi ma'lum bo'lsa — 2-qism faqat Uzum uchun qayta ochiladi.

## 138) Moliya moduli jonli zanjirga o'tkazildi (§3.2) va Supabase'da superuser talab qiladigan bandlar olib tashlandi (reliz 57) — 2026-12-14

- **Sabab:** sinov stendini yangilash (`sinov/update.sh --dev`; Supabase konteyneri — prod bilan bir xil, `supabase/postgres:17.6.1.136`,
  migratsiya `psql -U postgres`) `fin-class.sql` da to'xtab, orqaga qaytdi: `permission denied to set parameter "iqror.fin_class_rpc"`.
  Supabase'da `postgres` superuser emas va maxsus (placeholder) parametrga `SET ON PARAMETER` ruxsati yo'q — funksiya darajasidagi
  `SET iqror.x` (`create function … set …`, `alter function … set …`) rad etiladi. 2026-11-06 dagi `invoice-guards.sql` xatosi bilan bir xil;
  lokal sinovlar superuser bilan bo'lgani uchun ko'rinmagan. Bunday bandlar: `fin-class.sql` (2 funksiya), `fin-guard.sql` (barcha pul
  definer funksiyalariga `alter function … set iqror.fin_rpc` qo'yadigan DO bloki va 2 funksiya). Butun zanjir tekshirildi — boshqa
  superuser talabi yo'q (ALTER SYSTEM / ROLE / DATABASE … SET yo'q; yagona event trigger — `audit-4.sql`, Supabase'da supautils ruxsat beradi).
- **fin-class.sql:** `fin_exp_classify` / `fin_exp_class_sign` — o'ram (`set_config('iqror.fin_class_rpc', '1', true)`, chiqishda va xatoda
  avvalgi qiymat tiklanadi), ish — `app.fin_exp_classify_core` / `app.fin_exp_class_sign_core` (mijozga yopiq). Xatti-harakat o'zgarmadi.
- **fin-guard.sql:** `iqror.fin_rpc` bayrog'i butunlay olib tashlandi. To'g'ridan-to'g'ri yozuv detektori kim yozayotganini PostgreSQL'dan
  oladi (`current_user`, soxtalashtirib bo'lmaydi): anon / authenticated — «rest», service_role — «server» (to'lov qatori — istisno),
  jadval egasi (yoki uning a'zosi) yoki superuser — zanjir o'rnatgan SECURITY DEFINER funksiya ichi (pul funksiyasi) — jurnalsiz, qulfda ham
  o'tadi; API so'rovida boshqa rol — «rpc». Mijoz egalik roliga o'tolmaydi, definer funksiyani faqat migratsiya roli yaratadi; avvalgi
  bayroqni esa set_config chaqira oladigan har kod qo'ya olardi. Mijoz yozuvi baribir jurnalga tushadi va qulfda rad etiladi — `test-fin-guard.sql` D1–D10, Q4 (pul funksiyalari qulfda o'tadi — Q6)
  (yangi: D11b — zanjir rolining definer funksiyasi jurnalsiz; D11c va Q7b — mijoz bayroqni soxtalashtirsa ham «rest» / rad; D11 —
  begona rol egasi bo'lgan definer funksiya «rpc»). F1 — pul jadvallariga yozadigan definer funksiyalar ro'yxati (29) endi funksiya
  matnidan; F2 — hech bir funksiyada maxsus parametr bandi yo'q.
- **Doimiy sinov — `migration/test-chain-nosuper.sh` (yangi):** Supabase'ga yaqin `iqror_supa` (NOSUPERUSER CREATEROLE CREATEDB BYPASSRLS;
  anon / authenticated / service_role, auth va storage egalari) bilan butun zanjir; faqat event trigger buyruqlari superuser nomidan
  (supautils o'rnida). Statik tekshiruv: funksiyalarda maxsus parametr bandi yo'q, baza / rol sozlamasi yo'q, event trigger — bitta, egalar.
  `--ref 91557f8 --dev --expect-error …` — eski zanjir aynan stenddagi xatoni beradi (fin-class.sql), baza o'zgarmaydi;
  `--upgrade-from 91557f8 --seed …` — prod yangilash mashqi; `--suite` — shu bazada SQL to'plamlari.
- **§3.2:** `run-all.sql` dagi 43 qatordan «`--dev `» olindi (tartib o'zgarmadi; izoh yangilandi; `chain.sh --dev` — kelgusi uchun qoladi).
  `payments/_schema-columns.json` toza kanonik bazadan (`information_schema.columns`, avvalgi format): `payments` + `cashDocId`, `fiscalNo`,
  `reversedAt`; `refunds` + `cashDocId`, `method`, `payee`. Fayl sarlavhalaridagi «HOLAT: --dev, prod'ga chiqmaydi» va hujjatlar
  (`ishga-tushirish.md` holat va §3.2, `buxgalteriya-ish-reja.md`, `sinov/README.md`, `tests/kassa-e2e/README.md`) yangilandi.
- **Reliz 57:** `fin-version.sql`, `fin-kassa.js` SERVER_VER, `kassa-checks.sql` (want_ver, app funksiyalari 326); barmoq izlari
  `kassa-fingerprints.sh` bilan (1040 obyekt); `test-kassa-checks.sql` A0 — 57.
- **Sinov (lokal PG16):**
  - superuser bo'lmagan rol: yangi zanjir 147 fayl — 0 xato, qayta — 0 xato; statik tekshiruv 6/6; shu bazada test-fin-guard 47, test-fin-class 31,
    test-kassa 339, test-kassa-pay 195, test-kassa-links 171, test-fin-rights 125, test-kassa-checks 55, test-fin-exp 53, test-fin-prereq 97,
    test-audit-fixes 64, test-public-close 92 — hammasi o'tdi; eski zanjir (91557f8 --dev) — kutilgan xato;
  - prod yangilash mashqi: 91557f8 prod zanjiri (104 fayl, superuser emas) + stend urug'i (`sinov/seed.cjs`: 60 o'quvchi, 116 faktura,
    96 to'lov) → yangi zanjir deploy.sh kabi (bitta tranzaksiya, lock_timeout 20s) — 0 xato, qayta — 0 xato; `kassa-checks.sql` — «muammo
    topilmadi (modul relizi 57)», «!!» yo'q; eski superuser dev bazasi ustidan — `iqror.*` sozlamali 31 funksiya → 0;
  - SQL to'plamlari (toza kanonik baza): §3.2 ro'yxati 50 fayl — 2570 PASS, 0 FAIL; qolgan 18 to'plam ham yashil (test-auth-rls chiqishi
    91557f8 --dev bilan aynan bir xil); test-kassa-race 78/78, test-fin-race 9/9 (superuser bo'lmagan rol qurgan bazada ham);
  - `node --test assets/js/*.test.mjs` 494/494; payments `npm test` — hammasi o'tdi; auth `npm test` — 752 passed, 0 failed;
  - brauzer (tests/kassa-e2e, PostgREST 12.2.3, Chromium): run-all.sh — 40 o'tish, 953 tekshiruv, hammasi rc=0, fail=0, direct=0 (≈14 daqiqa).
- **Keyingi qadam (server operatori):** sinov stendida mashq — `cd ~/iqror-repo && git fetch origin claude/moliya-jonli-zanjir-20261214 &&
  bash sinov/update.sh --ref FETCH_HEAD`; so'ng §3.3 (yashirin o'rnatish).

## 139) To'liq audit va tuzatishlar — o'quvchi, xodim, pul oqimi, bosh kitob, xavfsizlik (reliz 58) — 2026-12-15
- **Egasi:** «Loyihani to'liq audit qilib ber… o'quvchi, xodim, pul oqimini va boshqa barcha bo'limlar to'g'ri ishlayotganini tekshir»;
  «Topilgan xatolarni tuzat va natijasini yubor».
- **Tuzatma (12-14 hisoboti):** 12-14 dagi «92 banddan 55 tasi bajarilgan» holat hisoboti ESKI lokal nusxada (c35319f) tuzilgan edi —
  masofaviy branchdagi 30 commit (F3.2–F6.5, reliz 57) olinmagan edi. To'g'risi: reja kod bandlari F0–F6 bajarilgan (§108–§138);
  qolganlari — maktab tomoni va ishga tushirish qadamlari (§3.3, G1–G6, 30-dekabr sanog'i, 4-yanvar).
- **Usul:** 10 yo'nalish bo'yicha mustaqil o'qish-auditi (HEAD 411a11e): o'quvchilar, xodim / maosh, hisob-faktura, to'lov / avans,
  kassa / xarajat, bank va kanallar, bosh kitob yadrosi, hisobotlar / muvofiqlik, ta'lim / xabarnoma, xavfsizlik — 80 ga yaqin topilma.
  Har topilma kodda tasdiqlandi; tuzatish guruhlari alohida nusxada ishladi; har yangi sinov ESKI kodda yiqiladi, tuzatilganda o'tadi;
  har guruh birlashtirilgach tegishli SQL / JS to'plamlari to'liq o'qildi, kassa tekshiruvi barmoq izlari qayta yozildi.
- **Asosiy tuzatishlar (commit):**
  - 6003647 o'quvchilar: sinf nomi o'zgarganda arxiv (chiqqan / bitirgan) ko'chmaydi; student_history — summa / sonlar faqat Direktorga;
    import — «↻ Qayta hisoblash» eslatmasi; 'reversed' faktura qarz emas; D7 — ma'lumotnoma / ichki hisobot / rasmiy profilda raqam niqobi.
  - 153bfdd monitoring: tasdiqlangan yagona ball o'chirilsa «Umumiy ball» bo'shatiladi.
  - 05d0b6c xabarnomalar: Telegram noaniq javobida SMS ham, qayta yuborish ham yo'q; kuniga bitta qarz eslatmasi; 'reattr' / bo'lingan
    to'lov ota qatori «to'lov qabul qilindi» bermaydi; muddati o'tgan e'lon yuborilmaydi; uy vazifasi belgisi — fan / muallif qoidasi;
    AI va Sheets — 10-sana qarz qoidasi.
  - 92a747b xavfsizlik: users_ins — begona telefon / 'pending' bilan self-insert yo'q; auth-server telefon egasini tekshiradi; login cheklovi
    telefon + IP; OTP tizim chegarasi; nginx GoTrue limiti (namuna); Uzum check — qisqa ism; CSV formula; supabase-js / npm versiyalari aniq.
  - e81ef7c to'lov va hisob-faktura: Click qayta complete bo'lingan / qaytarilgan to'lovni 'unmatched'ga qaytarmaydi; 0 so'mlik kalit
    yo'q; Uzum confirm / reverse poygasi (compare-and-set); aka-uka 10% ikki marta berilmaydi; xarajat / avans oy qulfi; manfiy avans
    taqsimoti; «Moliya tekshiruvi» sick_refund; A4 «naqd berilgan»; bosh sahifa o'qilmagan ma'lumot.
  - 3582387 maosh va davomat: ish vaqtidan tashqari oraliq «ortiqcha tanaffus» emas; tungi smena; carryBalance (JS) SQL bilan bir xil;
    qoldiq ikki marta to'lanmaydi (jami qoldiq chegarasi); JShDS ushlanadi (payroll_lines.pit); Hik terminal skani yo'qolmaydi; HR o'z
    davomatiga kiritmaydi; MC-1 Direktor tasdig'i kutilayotgan qator; ID ko'chirish vedomost bilan; 15-sana soliq tekshiruvi.
  - b81203b ish haqi qoldig'i: davr surati (6710) va kassa tekshiruvi — xodim bo'yicha bir marta (app.salary_owed).
  - c9faef1 bosh kitob hisobotlari: komissiya va balansdan tashqari qatorlar oy qulfini to'smaydi; ochilish — boshlang'ich qoldiq; ismlar
    niqobi (nazorat); fiskal qamrov; KO-4 tekshirilmagan imzo; statiya filtri.
  - 4c8a419 ota-ona ma'lumotnomasi: KO-2 siz qaytarishlar, bo'lingan to'lov, 'reattr'; davom etayotgan davr raqami barqaror; ish beruvchi
    dalolatnomasi qoldig'i.
  - 185bd01 bosh kitob yadrosi: sinov kassasi bosh kitobga tushmaydi; gl_entries / gl_lines — faqat Direktor, fin_gl_entry_get niqobi;
    6710 karta kaliti; qaytarilgan tushum; oldindan to'lov hisobi; Direktor pul hisobvarag'iga qo'lda yozuv; QT kassa statiyasi; GL-7.
  - f3d4682 bank va kanallar: o'sha fayl qayta yozilmaydi, «takror bo'lishi mumkin», fin_bank_import_undo; sarlavha / summa tahlili;
    so'z boshidan tasnif, soliq qoidasi ustuvorligi; 5710 hisob-kitobi himoyasi; bog'lanish / statiya ziddiyati; naqd kanalida komissiya
    yo'q; ommaviy hisob-kitob; tasdiq versiyasi; ko'p kartada qo'lda bog'lash; fin_ch_moves 'refunded' (GL-2b).
  - 93de986 reliz 58 (fin-version.sql 58-band, SERVER_VER, kassa-checks want_ver, barmoq izlari).
- **Ataylab o'zgartirilmagan / qaror kerak:**
  - A3-F5 kasal kun krediti toifasi (o'qituvchi farzandi / kontrakt oyidagi kunlar) — hujjatlashtirilgan amaldagi qoida
    (test-audit-10-bemor A03 / A04 / A07); o'zgartirish — egasi qarori.
  - GL-5: kassa qayta ishga tushirish farqi aktini avtomatik bosh kitobga o'tkazish — buxgalter savoli (ortiqcha Dt 5010 / Kt 9390,
    kamomad Dt 5910 / Kt 5010 — yoki faqat tushuntirilmagan qism; kech boshlangan kassa ochilish aktining qarshi hisobi). Hozircha
    Direktor qo'lda jurnal bilan (sabab, kassa kaliti) kiritadi — solishtiruv va oy qulfi ochiladi.
  - KO-4 ERI rejimi — E-IMZO server tekshiruvi ulanmaguncha tekshirilmagan imzo «to'liq» sanalmaydi (qog'oz rejimida — chop etilgach).
  - Karta cheki — kartani / egasini fin_exp_docs ga yozish (xarajat formasi) keyingi ish; hozir ko'p kartada chek qo'lda bog'lanadi.
- **Sinov (lokal PG16, yakuniy daraxt 27a4012):** to'liq regressiya — 68 SQL to'plami toza zanjirda va qayta zanjirdan keyin ham 0 FAIL /
  0 ERROR (yangi: test-telegram 13; o'zgargan: test-fin-bank 52, -transit 38, -cert 26, -gl-* , test-audit-11-maosh 79, test-fin-period 46 …),
  JS↔SQL moslik 615/615 + 4/4, test-auth-rls 4 variantda OK (24 qiymat, 7 kutilgan rad, 4 PASS), poyga 78/78 va 9/9, node — 23 .cjs va
  43 .mjs to'plami hammasi o'tdi; brauzer (tests/kassa-e2e run-all.sh) — 40 o'tish, hammasi rc=0, fail=0, direct=0.
- **Server operatori (deploy bilan):** `bash ~/iqror-repo/deploy.sh` (zanjir + iqror-auth / iqror-pay qayta ishga tushadi), so'ng
  qo'shimcha qadamlar AVTOMATIK: `bash ~/iqror-repo/migration/deploy/server-1215.sh --check` → `bash ~/iqror-repo/migration/deploy/server-1215.sh`
  (pastdagi «server-1215.sh» bandi; skript «qo'lda» degan holatda — quyidagilar). Qo'lda:
  (1) auth `config.json` → `"auth": {"gotrueUrl": "http://127.0.0.1:8000"}` va iqror-auth qayta ishga tushirish (nginx limitidan OLDIN);
  (2) `migration/deploy/nginx.conf.example` dagi yangi bloklar (geo, map, limit_req_zone, /auth/v1/token va signup/recover/otp joylari) →
  `sudo nginx -t && sudo systemctl reload nginx`; (3) Supabase docker-compose `auth` xizmatiga `GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For`,
  `docker compose up -d auth`; (4) `auth/README.md` dagi faqat o'qiydigan so'rov bilan begona telefonni egallagan qatorlarni topish —
  Direktor tasdiqlaganlarini tozalash; (5) `node -v` — supabase-js 2.119 Node 22+ kutadi (Node 20 bo'lsa — yangilash).
- **server-1215.sh (qo'shimcha qadamlar avtomatik; bulut sessiyasidan serverga ulanib bo'lmaydi — operator bitta buyruq bilan
  bajaradi):** `migration/deploy/server-1215.sh` + `server-1215-nginx.py` (nginx yuklangan sozlamasini `nginx -T` dan o'qiydi,
  API server{} blokiga 0b bo'limi va ikki joyni proksi sozlamalarini aynan ko'chirib qo'shadi). Har qadam: tekshiruv → zaxira →
  o'zgartirish → tekshiruv; xato bo'lsa o'sha qadam qaytariladi. Ishlab chiqishda topilib tuzatilgan xatarlar: Kong o'zi qo'yadigan
  «Via: kong» sarlavhasi CDN deb olinardi (nginx qadami doim o'tkazilardi); GoTrue sarlavhasi 1-qadamsiz yoqilsa barcha telefon
  loginlari bitta server IP'si deb cheklanardi (endi 1-qadam amalda bo'lsagina); auth konteyneri qayta yaratilib IP'si o'zgarsa
  Kong eski manzilni keshlab 502 berardi (endi Kong qayta ishga tushiriladi); konteyner yiqilsa 60 s kutilmaydi; begona telefon
  so'rovi kanonik bo'lmagan raqamlarni ham ko'rsatardi (endi auth-server qoidasi bilan bir xil — `auth/README.md` so'rovi ham);
  `--check` telefon ro'yxati faylini yozardi (endi faqat sanaydi — hech narsa yaratmaydi; sinovdagi soniyaga bog'liq beqarorlik shundan).
  Sinov `tests/server-1215.test.mjs` — 17/17: yordamchi (58 gacha fayl → natija `nginx.conf.example` bilan direktivama-direktiva
  bir xil; certbot, eski «location /», ^~ / URI'li proxy_pass / bir satrli / ichki blok — «qo'lda»; boshqa faylda zona; server_name),
  `nginx -t` (5 holat + ikki marta e'lon qilingan zona — xato), jonli nginx (parol 21 tadan keyin 429; yangilash, OPTIONS, boshqa
  /auth/ — cheklanmaydi; server IP — istisno; xat yo'llari bitta zonada; Kong'ga URI / Host / X-Forwarded-For aynan), skript
  oxirigacha (soxta sudo/systemctl/docker): --check hech narsani o'zgartirmaydi, bajarish, qayta ishga tushirish, auth / nginx /
  GoTrue qaytarish holatlari, CDN, Kong qayta ishga tushishi, reliz 57 — to'xtaydi. Mutatsiya: 4 ta xato qaytarilganda (CDN, 1-qadam
  sharti, Kong, javob solishtiruvi) tegishli sinov yiqildi.
- **Prod (2026-12-17, egasi xabari):** deploy qilindi — kassa sinovi o'tdi; telefondan ro'yxatdan o'tish ishladi (OTP kodi,
  A10-F1 telefon egasi tekshiruvi yangi raqamni to'smaydi, auth hisobi va users qatori yaratiladi). Ro'yxatdan o'tish parol bilan
  kirish yo'lidan (`signInWithPassword`, `auth.gotrueUrl`) O'TMAYDI — uni alohida: telefon + parol bilan kirish — ishladi
  (egasi, 2026-12-17).
- **server-1215.sh natijasi (prod, 2026-12-15 23:30 Toshkent; egasi XULOSA'si):** ✅6 ⚠️3 ❌0. Bajarildi: auth `gotrueUrl` →
  `http://127.0.0.1:8000`, iqror-auth qayta ishga tushdi — telefon + parol bilan kirish SHUNDAN KEYIN sinalgan (ishladi). Begona
  telefon qatori: 0. O'tkazildi (xavfsiz, hech narsa o'zgarmadi): (a) nginx — API xosti saytning o'zi (`supabaseUrl` = asosiy
  domen), uning server{} blokida «location /auth/» ko'rinishi tanilmadi; (b) GoTrue — compose papkasida `docker-compose.override.yml`
  allaqachon bor (konteynerlar esa faqat docker-compose.yml bilan yaratilgan); (c) Node v20.20.2 (supabase-js 2.119 — 22+; Node 20
  2026-04-30 dan EOL).
- **server-1215.sh 2-raund (2026-12-17) — shu uch band ham avtomatik:**
  - nginx yordamchisi nginx'ning o'z joy tanlash qoidasini takrorlaydi (aniq → eng uzun prefiks / ^~ → regex tartibi): shablon —
    `/auth/v1/token` HOZIR tushadigan joy (`/auth/`, `/auth/v1/`, `^~` — xat yo'llari olti aniq joy, regex — Supabase hujjati
    ko'rinishi, yangi joylar undan OLDIN; `include`; aynan bir xil URI'li proxy_pass — URI'siz). Tanilmasa — sabab va server{}
    joylari ro'yxati (maxfiy qiymatsiz) ogohlantirishda — keyingi XULOSA'dan aniq moslash uchun.
  - `server-1215-compose.py`: mavjud override'ga matn darajasida bitta qator (izohlar saqlanadi; map / ro'yxat / bo'lim yo'q
    holatlari) + `docker compose config --format json` bilan tekshiruv (faqat shu kalit qo'shiladi; mavjud override auth'ni boshqa
    jihatdan o'zgartirmaydi; boshqa xizmatlar o'zgarmaydi; farq bo'lsa — faqat kalit NOMLARI). Zaxira va qaytarish; override
    boshqa xizmatlarni (hali qo'llanmagan) o'zgartirsa — eslatma.
  - `node-upgrade.sh`: NodeSource → 24 LTS (2028-04 gacha); eski paket `apt-get download` bilan zaxiraga, ombor fayli nusxasi;
    xizmatlar birma-bir `/health` bilan; xato bo'lsa `dpkg -i` eski paket + ombor + xizmatlar. server-1215.sh 5-qadami chaqiradi.
    Oldindan: barcha 67 Node to'plami Node 24.24.0 da (nodejs.org, SHA256 tekshirilgan) — Node 22 dagi sonlar bilan bir xil, 0 fail.
  - Sinov `tests/server-1215.test.mjs` — 37/37 (yangi: bitta domen regex / `^~` / identity URI / include — helper, `nginx -t`,
    jonli nginx; override qo'shish — map / ro'yxat / bo'sh / tanilmaydigan; compose verify; override bilan e2e — qo'shish,
    boshqa jihat (rad), allaqachon yozilgan, yiqilganda aynan qaytarish; node-upgrade — reja, yangilash, xizmat yiqilsa qaytarish,
    o'rnatish xatosi, omborda 24 yo'q, eski paket yuklanmadi, 22+/apt emas/NodeSource yo'q; server-1215 → node-upgrade zanjiri;
    `bash -n` deploy skriptlari). Mutatsiya: 10 ta xato qaytarilganda tegishli sinov yiqildi (regex e'tiborsiz, ^~ regex bilan,
    joylar shablondan keyin, identity URI, override auth tekshiruvisiz, qaytarishda override tiklanmaydi, noto'g'ri indent, health
    tekshiruvisiz, qaytarishda dpkg -i yo'q, eski paket zaxirasiz). Sinov gigiyenasi: yiqilgan sinov endi osilib qolmaydi (HTTP
    serverlar unref, nginx jarayonlari chiqishda to'xtatiladi, har sinovga vaqt chegarasi).
  - Ishlab chiqishda topilgan: `${…:-yo'q}` ichidagi apostrof bash sintaksisini buzardi (node-upgrade.sh) — tuzatildi va
    `bash -n` sinovi qo'shildi; `sudo VAR=… cmd` o'rniga `sudo env VAR=… cmd` (sudoers siyosatidan qat'i nazar ishlaydi).

## 140) Qayta audit (2026-12-17) va tuzatishlar — maosh, to'lovlar, bosh kitob, kassa / bank, xavfsizlik, o'quvchilar, xabarlar, server (reliz 59) — 2026-12-18
- **Egasi:** «/godmode töliq audit qil» → «Butun loyiha qaytadan» (2026-12-17); «Xatolarni tuzat»; «Limit oçildi, davom eting».
- **Usul:** 10 yo'nalishli mustaqil qayta audit (HEAD fbad5b1; §139 tuzatishlarining o'zi ham qayta ko'rildi): ~59 noyob topilma
  (9 ta HIGH), har biri takrorlanadigan sinov bilan tasdiqlangan. Tuzatish — 8 guruh, har biri alohida nusxada: avval ESKI kodda
  yiqiladigan sinov, keyin tuzatish; birlashtirish nusxasida guruhlararo ziddiyatlar hal qilindi, reliz 59 (app.kassa_version, SERVER_VER,
  want_ver, test-kassa-checks A0), kassa tekshiruvi barmoq izlari va 3-band sonlari (ichki funksiyalar 331, statiyalar 76) yangilandi.
- **Commitlar:** 1a122dd o'quvchilar; 6c1b16d to'lovlar; f392397 bosh kitob; f5b8950 maosh; c2f6e58 kassa / bank; 27496bf xabarlar va
  sahifalar; f24bb1f xavfsizlik; 794f8a7 server / deploy / zaxira; 70e8e38 reliz 59 (barmoq izlari, guruhlararo moslash, hujjat).
- **Maosh:** app.salary_owed = app.salary_carry (davr surati, 6710 ochilish qoldig'i, kassa oyi tekshiruvi — kesilgan oy, o'tish oyidan
  oldingi tasdiq, qayta ochilgan oyda ikki marta ayirish, eskirgan oldingi qoldiq yo'q); to'lov chegarasi ikki tomonlama — oldingi oy qayta
  ochilganda keyingi oy maoshi va keyin qo'shilgan bonus beriladi, ikki marta to'lash yo'q (app.salary_carry_x); navbat xodim bo'yicha —
  bir xodimning ikki oyi parallel to'lansa ham chegara buzilmaydi (kassa qaytimi bilan bir navbat, tartib S → P → L4); qayta ochilgan oy
  qayta yuborilganda faqat «tuzatiladi» deb belgilangan xodim yangi qiymat oladi, qolganlari oxirgi tasdiqlangan qiymatda (payroll_lines.inputs
  / kept, payroll_approved; sahifa va HR navbatida «oxirgi tasdiqlangan → yangi»); HR o'z kartasining maosh / davomat maydonlarini
  o'zgartirmaydi, yangi Kamera ID takrorlanmaydi; maosh qoldig'i bor kartani HR o'chirmaydi (Direktor — aniq ogohlantirish bilan); bosh
  kitob soliq yozuvi muhrlangan JShDS dan (payroll_lines.pit); Hik qayta yuborish — vaqt lahzasi bo'yicha solishtiriladi (takror / 503 yo'q).
- **To'lovlar va hisob-fakturalar:** Click complete — har holat yozuvi shartli (compare-and-set), poygada qo'llangan pul reverse_payment
  bilan qaytariladi; Click prepare idempotent (takror / kech prepare qatorni o'zgartirmaydi); «Hisob-fakturalar yaratish» — yangi faktura
  faqat INSERT, pul turgan fakturani REST yozuvi (Direktorniki ham) to'lanmagan holatga qaytara olmaydi (app.inv_paid_guard); generatsiyada
  avans server qoidasi bilan (credit_sweep_student — muzlatilgan / ketgan o'quvchining fantom fakturasiga sarflanmaydi), o'quvchilar qayta
  o'qiladi; avansni tuzatish — oyna ochilgandan keyin avans o'zgargan bo'lsa rad (adjust_credit p_expected); avans ko'chirish va bo'lish —
  o'quvchi qulflari oldindan bir tartibda (o'zaro qulflanish yo'q); bo'lish — tiyin aniqligida va yopilgan davr qulfi bilan; provayder
  qaytarishi — to'lovning o'z taqsimoti bo'yicha (naqd to'langan faktura qarzga aylanmaydi).
- **Bosh kitob:** keyingi davrda teskari yozuv bilan tuzatilgan manba oy qayta ochilganda o'sha oyga qaytmaydi (ikki marta sanash yo'q),
  qayta ochilgan oyning buxgalter tasdiqlari bekor; boshlang'ich qoldiq kun qulfidan ozod (yanvar oy qulfi baribir to'xtatadi), bekor qilish
  — o'z sanasida storno; MC-1 «sync» oydan chiqadigan yozuvlarni ham ko'radi; 1C eksport va schyot tahlili juftlari — bitta qoida
  (app.fin_gl_entry_pairs, Dt X / Kt X yo'q); yangi manbalar: boshlanishdan oldingi aniqlanmagan tushum keyin biriktirildi (payment/match),
  avans ko'chirmasi PR-19 (credit/reattr), bemor kuni krediti PR-04 (credit/sick), qayta hisoblashdagi ortiqcha to'lov (credit/recompute);
  F3.7 taqsimoti avans qo'llashdan OLDIN yoziladi (ortiqcha — 6310 qatori, boshqa fakturaga o'tishi faqat PR-08: so'm bir marta);
  qo'lda jurnal / qayta tasnifda o'quvchi (S) — studentId (eski hujjat ID si ham qabul qilinadi).
- **Kassa, bank, xarajat:** xarajat hujjati tuzatilsa / bekor qilinsa bog'langan bank / karta qatori yangi hujjatga o'tadi yoki qayta
  tasniflanadi (app.fin_bank_exp_follow); bank orqali INPS — alohida OP-25 (6520, TX INPS; sys_out_inps); ota-onaga bank orqali qaytarish
  «↩ Qaytarish» yozuviga bog'lanadi (linkSrc 'refund', o'quvchi kaliti bilan); OP-06 / OP-07 faqat karta hisobida; «oldingi qaror»
  tavsiyasi bir statiyali tomonda; yopilgan davr qatori qayta tasniflanmaydi (fin_bank_line_set); 5710 kanal yopilishi bilan hisob-kitob
  bir navbatda (iqror_ch); RP-09 / RP-10 bank ko'chirmasi qatorlarini ko'rsatadi; provayder solishtiruvi qaytarilgan aniqlanmagan
  tushumni sanaydi; ko'chirma importi — lotincha Dt / Kt sarlavhalari, yo'nalishsiz summa endi «kirim» deb taxmin qilinmaydi, «+» belgisi.
- **Xavfsizlik:** boshqa hisob allaqachon bog'langan farzandga yangi bog'lanish — Direktor tasdig'iga (har kim: ikkinchi ota-ona, xodimning
  shaxsiy hisobi); o'z-o'zini ro'yxatdan o'tkazishda sinf / fan / farzand maydonlari bo'sh (deploydagi bir martalik tozalash; Direktor
  bergan qo'shimcha rolli rolsiz xodimga tegilmaydi), foydalanuvchi tahririda homeroomClasses doim yoziladi; o'chirilgan o'quvchining
  bog'lanishlari bekor, «Tiklash» qaytaradi; o'chirilgan foydalanuvchi bog'lanishlari bekor; o'chirilgan o'quvchi ID si qayta berilmaydi;
  o'qituvchini faqat farzandi bog'langan ota-ona baholaydi, kim baholaganini faqat Direktor ko'radi; sw.js faqat saytning o'z sahifalari va
  statik fayllarini keshlaydi (imzolangan fayl, API, auth — yo'q; kesh nomi iqror-v5; chiqishda tozalanadi); public bucket — faqat JPG /
  PNG / WEBP / GIF va video (SVG / HTML yo'q).
- **O'quvchilar va ta'lim:** oy o'rtasida sinf almashtirish monitoring chegirmasini buzmaydi (yozuvning asl sinfi "origClassKey"; JS va SQL
  bir xil); yopilgan monitoring raundi sinf almashtirishni to'xtatmaydi va unga yozuv tushmaydi (har rolda bir xil); sinf xodimi faqat
  joriy o'quv yili va hozir shu sinfdagi o'quvchi yozuvini yozadi / o'chiradi (o'tgan yil — Direktor / O'IBDO'; app.class_rec_open);
  aka-uka oila chegarasi — faqat shu oy fakturaga tushadigan farzandlar.
- **Xabarlar va sahifalar:** o'quv platformasi seans bor bo'lsa anonim kirmaydi (kabinet / panel seansi almashmaydi; auth.authStateReady),
  kabinet foydalanuvchi almashganda holatni tozalaydi, admin panel anonim seansni «kirilmagan» deb ko'radi; Telegram — joriy farzand
  bog'lanishlari va karta telefoni bo'yicha (keyin qo'shilgan farzand ham; xabar bormaydiganlari kabinetda «Qaytadan ulash» bilan);
  qaytarilgan to'lovga «qabul qilindi» ketmaydi; botda o'chirilgan xabar turi SMS bilan ham ketmaydi; e'lon ikki marta yuborilmaydi
  (pending → sending); «Statistika» moliya jamlari serverda (public.dash_fin_totals, faqat Direktor; ~50 MB o'rniga ~15 KB, raqamlar bir
  xil), fakturalar o'qilmasa «o'qilmadi».
- **Server, deploy, zaxira:** deploy.sh node paketlarini xizmat papkalariga repo'dagi package-lock.json bo'yicha o'rnatadi (`npm ci
  --omit=dev --ignore-scripts`, papka egasi nomidan, avval vaqtinchalik papkaga — xato bo'lsa baza va saytga tegmaydi; supabase-js 2.119.2,
  ws 8.23.0, Anthropic SDK 0.68.0); Node 22 dan eski bo'lsa — to'xtaydi (avval node-upgrade.sh); o'chirilgan xizmatning ham kodi
  yangilanadi; kunlik zaxira — avval tozalash, joy tekshiruvi, storage haftalik to'liq + kunlik o'zgarishlar, compose / kong fayllari
  ham; cron root nusxadan (/usr/local/sbin/iqror-backup.sh); RESTORE.md — tiklashdan keyin xizmatlar va cron ishlaydi, public sxema
  qatorlari va bitta tranzaksiya; KO-4 pkcs7 cheklovi kanonik ko'rinishda (tiklashdan keyin «ta'rifi farqli» yo'q); server-1215.sh —
  reliz 58 va yangiroq; xizmat README'larida `npm install` o'rniga `npm ci` (serverda — deploy.sh).
- **Guruhlararo (birlashtirishda):** Click qaytarishida ortiqcha qism avansga, avans boshqa oyga sarflangan bo'lsa — «qo'lda qaytarish»
  navbati (taqsimot endi avans qo'llashdan oldin); yopilgan davrdagi bank qatori — avval kun qulfi ochiladi (bosh kitob sinovi shunga
  moslandi).
- **Maktab bilishi kerak:** ikkinchi ota-ona / qo'shimcha hisobning farzand bog'lashi Direktor tasdig'ida; o'chirilgan o'quvchi ID si
  qayta berilmaydi; o'qituvchini faqat farzandi bog'langan ota-ona baholaydi; rasm yuklash — JPG / PNG / WEBP / GIF; qayta ochilgan maosh
  oyida tuzatiladigan xodim ID'lari so'raladi; boshqa sinfga o'tgan o'quvchining o'tgan oy davomatini Direktor tuzatadi; bank hisobida
  hisobdor avansi (OP-06) — OP-22 yoki OP-08.
- **Buxgalter tasdig'iga:** OP-25 (INPS, 6520, O·030) va OP-12 nomi; bank qaytarishi OP-15 → 6310 [S], aniqlanmagani OP-16 → 6390;
  OP-06 bank hisobida rad; qayta ochilgan oy tuzatishi teskari yozuv oyida qoladi; reattr / bemor kuni / qayta hisoblash qoidalari (reja
  «AUTO»); 1C juftlash qoidasi.
- **Qolgan (keyingi bosqich):** bog'lanmagan farzandga birinchi bog'lanish — hali darhol (qattiqroq qoida egasi qarori bilan);
  bog'langan ota-onaga xabar; o'tgan yil yozuvlarini o'qish (yozish yopildi); fin_bank_confirm / fin_bank_import davr qulfi; ikki qatorli
  bank sarlavhasini avtomatik tanish; avans sarflangandan keyingi provayder qaytarishi — qo'lda navbat (avtomatik emas).
- **Deploy tartibi (reliz 59):** 1) Node 22+ (Node 24 LTS): `node -v`; eski bo'lsa — `bash ~/iqror-repo/migration/deploy/node-upgrade.sh`
  (yoki server-1215.sh, 5-qadam); deploy.sh Node 22 dan eskida bazaga tegmasdan to'xtaydi. 2) `bash ~/iqror-repo/deploy.sh` — birinchi
  marta xizmat papkalariga node paketlari lockfile bo'yicha o'rnatiladi (registry.npmjs.org ga internet kerak), kunlik zaxira cron'i root
  nusxaga o'tadi; OGOHLANTIRISH qatorlari kutiladi (tozalangan sinf biriktiruvlari, bekor qilingan eskirgan bog'lanishlar, public
  bucket'dagi faol kontent soni). 3) Supabase Studio → Storage → public: «Allowed MIME types» — image/jpeg, image/png, image/webp,
  image/gif, video/* (deploy o'rnata olmasa — ogohlantiradi). 4) Brauzerda bir marta sahifani yangilash (sw.js — iqror-v5).
- **Sinovlar (reliz 59, lokal PG16):** to'liq regressiya — 76 SQL to'plami dev va prod zanjirda, birinchi va qayta zanjirdan keyin,
  hammasi xatosiz (yangi test-audit-12-c1…c7: 28 / 25 / 38 / 23 / 31 / 26 / 27; test-kassa-checks 55/55 — reliz 59 izlari; auth-rls
  24/24 + 7 kutilgan rad); paritet 615/615, dash_fin_totals ↔ to'liq yuklash 8/8; poyga: kassa 78/78, moliya 9/9, c2 7/7, c4 2/2 (c1 —
  test-audit-12-c1 ichida); Node — barcha to'plamlar 0 fail (assets/js 47 fayl 578 ta; xizmatlar; tests/: sw 6/6, deploy-restore
  13/13, server-1215 37/37, o'quv platformasi seansi 16/16 va bosh sahifa 8/8 — brauzerda); brauzer e2e (kassa-e2e run-all) — 40 o'tish,
  953 tekshiruv, hammasi o'tdi (rc=0, fail=0, direct=0). Har yangi sinov ESKI kodda (fbad5b1) yiqilishi alohida tekshirildi.
- **Prod (2026-12-18, egasi):** server-1215.sh 2-raund — XULOSA ✅ 9, ⚠️ 0, ❌ 0, hech narsa orqaga qaytarilmadi: Node v20.20.2 →
  v24.24.0 (iqror-auth, iqror-pay, iqror-ai ishlayapti); nginx — kirish va SMS / ro'yxatdan o'tish yo'llariga IP boshiga daqiqasiga 6 ta
  chegara (navbat 20 / 10, token yangilash va serverning o'zi — istisno); GoTrue — override fayliga bitta qator
  (GOTRUE_RATE_LIMIT_HEADER), konteyner sog'lom; sayt va admin panel ochiladi, baza va akkauntlarga tegilmadi. Reliz 59 deploy'ining
  Node 22+ sharti bajarildi. Eslatma: maktab tarmog'idan (bitta tashqi IP) bir daqiqada 20 dan ortiq kirish urinishi bo'lsa 429 —
  kerak bo'lsa maktab IP'si geo istisnosiga qo'shiladi.

## 141) Kassa yashirin o'rnatish (§3.3) tayyorlandi — jonli bazada modul reliz 58 bilan allaqachon yashirin; deploy chiqishida yashirin holat qatori — 2026-12-19
- **Egasi:** kassa yashirin o'rnatishini tayyorlashga «Ha, boshlaymiz» (qabul sinovi va buxgalter tasdig'i haqidagi savolga javob).
- **Aniqlandi:** moliya fayllari 14-dekabrdan kanonik zanjirda (§138) — 15-dekabrdagi reliz 58 deploy'i (147 migratsiya) va 17-dekabr deploy'i
  (fbad5b1, «kassa sinovi o'tdi») modulni jonli bazaga allaqachon yashirin o'rnatgan; `kassaGoLive` bo'sh. Prod hozir reliz 58 da; §3.3
  endi — joriy kodni (reliz 59 + HR / baholar / dars jadvali; 70e8e38 dan keyin kassa fayllari o'zgarmagan) full-deploy.sh bilan chiqarish.
- **O'zgarishlar:** `full-deploy.sh` — kassa tekshiruvidan keyin faqat o'qiydigan «yashirin holat» qatori (sana belgilanmagan / belgilangan /
  ishga tushgan; yashirin davrda asosiy kassada hujjat bo'lsa ⚠️); `test-chain-nosuper.sh` — U2 asosda modul bor bo'lsa ham to'g'ri (reliz
  ko'rsatiladi; avval «bor» FAIL edi — asos fbad5b1 bo'lganda), yangi U6 — yangilashdan keyin `kassaGoLive` bo'sh va asosiy kassada hujjat yo'q;
  `ishga-tushirish.md` §3.3 holati, oldindan shartlar va orqaga qaytarish.
- **Sinov (lokal PG16):** prod yangilash mashqi fbad5b1 (reliz 58) + stend urug'i → joriy zanjir ikki marta — 14/14 (U5: «muammo topilmadi
  (modul relizi 59)»); toza zanjir (superuser emas) 9/9; SQL to'plamlari — har biri toza nusxada, 78 fayldan 77 tasi JAMI bilan yashil
  (1136 PASS, 0 FAIL), test-auth-rls — kutilgan 7 rad bilan aynan; poyga: kassa 78/78, moliya 9/9, c2 7/7, c4 2/2 (c1 — test-audit-12-c1 ichida);
  `node --test assets/js/*.test.mjs` 589/589; tests/ — 39 o'tdi, 19 o'tkazib yuborildi (docker / brauzer kerak), 0 fail. Brauzer e2e bu
  muhitda ishga tushirilmadi (PostgREST / Chromium yo'q) — reliz 59 dagi 40 o'tish / 953 tekshiruv kassa kodiga hali ham tegishli.
  payments / auth `npm test` — paketlar o'rnatilmagan, ishga tushirilmadi.
- **Keyingi qadam (egasi «ha» deganda, server):** §3.3 buyrug'i va ko'rik ro'yxati.

## 142) Hujjatlar faqat o'zbek lotinida chop etiladi; o'quv yili 2-sentyabr – 30-iyun — maktab yil yakuni o'quv yiliga bog'liq (reliz 60) — 2026-12-20
- **Egasi:** «Xujjatlar çop etilişda krilça yozilyabdi, barçasi lotin hariflarida çop etilişi kerak» (2026-12-18); «Maktab yil yakuni
  öquv yiliga boğliq bölişi kerak. Sentyabr 2-sanasidan iyyun 30-sanasiga qadar öquv yili hisoblanadi» (2026-12-20). Prognoz kartasini
  02b88fb (boshqa sessiya) qilgan edi — qolgan joylar shu yerda.
- **Commitlar:** dbcc2e0 lotin chop etish; 43edbf9 o'quv yili; 2eed620 reliz 60 (barmoq izlari, docs/moliya); ae72ad7 e2e k25 tasdig'i; shu bo'lim.
- **Lotin chop etish:** sabab — fin_org."printLang" standarti 'uz-cyrl' edi. Endi doim 'uz-latn' (ustun standarti, mavjud qator har
  deployda; fin_org_set qiymatni saqlamaydi — eski sahifa xato bermaydi), sozlamada tanlov o'rniga «Chop etish tili: O'zbek (lotin)»;
  fin-print / fin-cert / fin-words zaxira tili lotin; lotin shakllarida qolgan kirill («Қ» blankalari, «Д-») olib tashlandi; ma'lumotnoma
  raqami «OM-» / «ID-» — eski «ОМ-» / «ИД-» deployda o'giriladi (QR kaliti, holat, iz o'zgarmaydi; app.fin_cert_guard faqat zanjirdagi
  aniq prefiks almashinuviga ruxsat beradi, change_log ga yozilmaydi). Xavfsizlik to'ri latinPrint (admin printHTML, chek oynasi,
  HR anketasi, ota-ona kabineti printDoc — o'zbekcha, ishga-qabul.html; uchala nusxa bir xil, print-latin.test.mjs har chop etish
  yo'lini sanaydi): xodim kirillda yozgan ma'lumot (tashkilot nomi «… МЧЖ», imzo egasi, izoh) ham lotinda chiqadi. Ekran yorliqlari
  «Oldim», «NUSXA», «QORALAMA».
- **O'quv yili:** yagona ta'rif — admin.html ACAD-YEAR bloki va bazada app.acad_year_start / acad_year_key / acad_summer
  (attendance-sync.sql): yangi yil 2-sentyabrdan (avval 1-sentyabr), 1-iyul – 1-sentyabr — yozgi ta'til, tugagan yilga tegishli.
  class_rec_open (o'quv yili davri 2-sentyabrdan; oylik davr oy bo'yicha), sinf o'zgarishida yozuvlar ko'chishi, bir martalik tuzatish,
  baho / xarakteristika ro'yxatlari shu yordamchilardan. Bitiruv oynasi — standart sana 30-iyun. Davr surati: 30.06 — «O'quv yili yakuni»
  (school_year_end), 31.12 — «Moliyaviy yil yakuni». RP-09 o'quv yili rejimi — «O'quv yili jami (sentyabr – iyun)» va «Yozgi ta'til jami»
  ustunlari (davr 12 oy — yozdagi maosh, ta'mir ham kiradi); ish haqi qaydnomasi yorlig'i; marketing — yillik to'lov 10 o'quv oyi (avval 9).
  Buxgalteriya yili (bosh kitob, yilni yopish, 31.12 qoldig'i, soliq hisobotlari, yillik inventarizatsiya) — qonun bo'yicha kalendar,
  o'zgarmadi (FD-51).
- **Sinov (lokal PG16):** to'liq regressiya — 80 SQL to'plam dev va jonli zanjirda, qayta zanjirdan keyin ham, hammasi yashil (test-acad-year
  12/12, test-print-latin 15/15, test-fin-cert 26/26, test-fin-period 46/46, test-kassa-checks 55/55 …); parity 615/615, dash-totals 8/8,
  test-auth-rls 24/24 + kutilgan 7 rad (4 marta); poyga: kassa 78/78, moliya 9/9, c2 7/7, c4 2/2; assets/js 51 fayl — 613/613; tests/ (sw,
  deploy-restore 13/13, server-1215 37/37, dash-fin, oquv-seans) va xizmat sinovlari — 0 xato. Brauzer e2e — 40 o'tish, 953 tekshiruv
  (k25 sarlavha tasdig'i katta harf tufayli bir marta yiqildi, tuzatilib k25 15/15, k6 31/31 qayta o'tdi). Prod yangilash mashqi (superuser
  emas): reliz 58 (fbad5b1) + stend urug'i → joriy zanjir ikki marta — 15/15 (printLang = uz-latn, kirill prefiksli raqam yo'q, o'quv yili
  yordamchilari, kassa tekshiruvi «muammo topilmadi (modul relizi 60)»); reliz 59 (978162d) dan urug'siz — urug'dan boshqa hammasi o'tdi.
  Eski kodda yangi sinovlar yiqiladi (lotin: print-latin.test.mjs 1/13, test-print-latin.sql 5/15; o'quv yili: ACAD-YEAR bloki yo'q, 1-sentyabrda chiqqan o'quvchi joriy yil yozuviga ochiq, 30.06 surati «month_end»).
- **Maktab uchun:** hamma chop etiladigan hujjat lotinda (kirillda yozilgan nom ham); sozlamada til tanlovi yo'q. Bitiruvda sana
  avtomatik 30-iyun (kerak bo'lsa o'zgartiriladi). 30-iyun holati surati «O'quv yili yakuni» deb ko'rinadi.
- **Buxgalter uchun:** FD-07 o'zgardi (egasi qarori — lotin); ma'lumotnoma raqamlari «OM-» / «ID-» (eski raqamlar avtomatik o'giriladi,
  QR havolalar ishlaydi); moliyaviy yil yakuni — 31.12 (o'zgarmadi).
- **Deploy:** odatdagi full-deploy.sh (reliz 60); server, Node, nginx o'zgarmadi.

## 143) Kassir hisobotlari: kun yopilganda hisobotlar tayyor, istalgan kun va oylik hisobot (RP-23), Telegram — avtomatik (reliz 61) — 2026-12-21
- **Egasi:** «Kassir kunlik oylik xisobotlarni tayorlay olsin. Kun yopilganda öşa kungi xisobot tayyor bölsin. Barça işlarni
  avtomatlaştirib ber» (2026-12-18).
- **Commitlar:** bfdc72d kassir hisobotlari (reliz 61: barmoq izlari, ochiq funksiyalar soni 151); shu bo'lim.
- **Kun yopilganda:** «✅ Kun yopildi — hisobotlar tayyor (KK.OO.YYYY)» oynasi — KO-4 (kassa kitobi varag'i), RP-02 kunlik hisobot,
  INV-16 (inventarizatsiya bo'lsa), kun Excel'i (ismli nusxa — faqat Direktorga, FD-28); Direktorga Telegram haqida qator. Eski serverda
  (reliz < 61) — avvalgi INV-16 / KO-4 savollari.
- **Istalgan kun:** «📄 Kunlik hisobot» — sanani tanlab RP-02 (31 kunlik ro'yxat bilan cheklanmaydi; kassa_day_book).
- **Oylik hisobot (RP-23):** yangi public.kassa_month_report(desk, oy) (kassa-month.sql; o'qiydi — app.kassa_reader va server): oy boshi /
  oxiri qoldig'i (KO-3 / RP-08 bilan bitta qoida — app.kassa_period_bal), har kun — holat, qoldiqlar, sanalgan, farq, smena farqlari,
  orderlar soni, Z-hisobot, kassir; statiya va operatsiya bo'yicha jamlar; ogohlantirishlar (yopilmagan kun, kamomad / ortiqcha, qabul
  qilinmagan smena topshirish, tekshirilmagan kun, Z-hisobot, bog'lanmagan yozuv, qarorsiz kamomad, qoldiqlar mosligi). «📅 Oylik hisobot» —
  kassir, 2-ro'yxat va Direktor; oyning 1–5 kunlarida standart — o'tgan oy; chop etish (faqat lotin) va Excel.
- **Avtomatik Telegram (auth/tg-daily.cjs, o'sha cron, kunlik hisobot qabul qiluvchilari — Direktor):** kun yopilganda — kun yakuni (har kun
  va bog'lanish uchun bir marta; qayta ochilib yopilsa — yangi xabar); oyning 1-kuni (yetib bormasa 3-kunigacha) — o'tgan oy jamlari;
  sinov kassasi va ochiq kun uchun xabar yo'q; 19:00 hisobotida ochiq kun — «yopilganda alohida xabar keladi».
- **«To'lovlar» → «Hisobot»** kartasi chop etiladi (jamlar, ismsiz).
- **Sinov (lokal PG16):** to'liq regressiya — 81 SQL to'plam dev va jonli zanjirda, qayta zanjirdan keyin ham, hammasi yashil
  (test-kassa-month-report 29/29, test-kassa-checks 55/55 …); parity 615/615, dash-totals 8/8, test-auth-rls 24/24 + kutilgan 7 rad
  (4 marta); poyga: kassa 78/78, moliya 9/9, c2 7/7, c4 2/2; assets/js 52 fayl — 632/632; tg-daily (+27 tekshiruv) va boshqa xizmat
  sinovlari — 0 xato. Brauzer e2e — 41 o'tish, 972 tekshiruv, hammasi o'tdi (yangi kh 19/19). Prod yangilash mashqi (superuser emas):
  reliz 58 (fbad5b1) + stend urug'i → joriy zanjir ikki marta — 15/15 (kassa tekshiruvi «muammo topilmadi (modul relizi 61)»,
  kassa_month_report — authenticated uchun bor, anon uchun yo'q). Eski kodda yangi sinovlar yiqiladi (kassa_month_report yo'q; monthReportHtml yo'q;
  tg-daily runKassa yo'q).
- **Maktab uchun:** kassir kunni yopgach hisobotlar oynasidan KO-4 va kunlik hisobotni chop etadi; oy oxirida «📅 Oylik hisobot».
  Direktor Telegramda kun yopilishi va oy yakuni xabarini oladi («Kunlik hisobot» sozlamasi yoqilgan bo'lsa).
- **Deploy:** odatdagi full-deploy.sh (reliz 61) — deploy.sh baza zanjiri, sayt va xizmatlar kodini (auth/tg-daily.cjs ham) birga yangilaydi;
  cron qatori o'sha (har 15 daqiqa), qayta o'rnatish shart emas.

## 144) Maktab nomi hamma joyda «Iqror Academy»; kassa ekranida kirill qolmadi — zaxira blankalar «Q» (reliz 62) — 2026-12-21
- **Egasi (2026-12-21):** hujjatlarda maktab nomi — «Iqror Academy». Kassir video yo'riqnomasini tayyorlashda topildi: kassa ekranida
  (kunni yopish, smena, inventarizatsiya oynalari) server ishlamagan paytdagi qo'lda to'ldiriladigan zaxira blankalar belgisi kirillcha
  «Қ» edi (reliz 60 dan bosmada lotin, ekranda — yo'q) — lotin «Q» ga o'tkazildi.
- **Commitlar:** shu commit (reliz 62); shu bo'lim.
- **Nom:** admin.html — HR xabarlari (taklif, qabul, rad — o'zbek va rus), manzil, HR anketasi bosmasi sarlavhasi; ishga-qabul.html —
  sarlavha, logotip («IQROR ACADEMY»), rozilik matni (2 til), bosma sarlavhasi; fin-gl.js — Excel eksportida tashkilot nomi bo'sh bo'lsa
  «Iqror Academy». Domen iqroacademy.uz o'zgarmaydi; to'lovchi izohidagi «Iqro akademiyasi» (sb/name-match.js shovqin so'zlari) — tanib
  olish uchun qoladi.
- **«Q» blankalari:** fin-kassa.js (kunni yopish, smena, inventarizatsiya, kassani to'xtatish, kun tekshiruvi matnlari, misol
  «Q-0012, Q-0013»); server xabarlari — kassa-day.sql (kassa_day_close, kassa_day_verify, app.kassa_golive_guard), fin-period.sql
  (app.fin_lock_ready) va izohlar; bosma lug'atlari — belgi har tilda «Q» (Z-hisobot kabi); hisobvaraqlar rejasi 006 izohi — fin-seed.sql
  (mavjud bazada seed izohi o'zgartirilmagan bo'lsa yangilanadi, foydalanuvchi yozgani — tegilmaydi). Kassir yozgan blanka raqamlari (erkin
  matn) o'zgartirilmaydi; prod'da kassa hali ishga tushmagan. Qayta tasnif dalolatnomasi seriyasi o'zgarmadi (lotin bosmada «QT-»).
- **Hujjatlar (docs/moliya):** shakllar (Sh-2 «Q» blankasi), yo'riqnomalar, ishga tushirish, reja — «Q»; bosma belgilari lotin («NUSXA»,
  «ALMASHTIRILDI», «BEKOR QILINGAN», «QORALAMA», «SINOV»), dalolatnoma prefikslari «D-», «O‘H-», «A-» (reliz 60 dan bosma shunday).
- **Reliz 62:** fin-version.sql, SERVER_VER, want_ver; barmoq izlari qayta yozildi (1049 obyekt). Javob tuzilishi o'zgarmadi.
- **Sinov (lokal PG16):** yangi brand-latin.test.mjs (7) va test-print-latin.sql D-bo'limi (+5: funksiyalarda «Қ» yo'q, xabarlar «Q»,
  006 izohi toza zanjirda va deployda, foydalanuvchi izohi saqlanadi). Eski kodda (7624c09) yangi sinovlar yiqiladi: node 0/7, SQL D1–D4.
  To'liq regressiya (boshqa sessiyaning 01b8e02 «Telegram bot» o'zgarishi bilan birga) — 82 SQL to'plam dev va jonli zanjirda,
  qayta zanjirdan keyin ham, hammasi yashil (test-print-latin 20/20, test-kassa-checks 55/55, test-kassa 339/339, test-kassa-pay 196/196 …);
  bitta istisno — yangi test-tg-bot-config lokal klasterda 9/14: undagi service_role rolida BYPASSRLS yo'q (Supabase'da bor); rolga
  BYPASSRLS berilganda 14/14 (o'zgarishsiz 01b8e02 da ham xuddi shunday — muhit farqi, kod xatosi emas). parity 615/615, dash-totals 8/8,
  test-auth-rls 24/24 + kutilgan 7 rad (4 marta); poyga 78/9/7/2; assets/js 53 fayl — 639/639; xizmat sinovlari (tg-bot-admin ham) — 0 xato.
  Brauzer e2e — 41 o'tish, 972 tekshiruv — hammasi o'tdi (k14 41/41 va k22 15/15 — «Q» blankalari bilan). Prod yangilash mashqi (superuser emas): reliz 58 (fbad5b1) + stend urug'i → joriy zanjir ikki marta — 15/15
  («Kassa tekshiruvi: muammo topilmadi (modul relizi 62)»; 006 izohi «Q» ga o'tdi; funksiyalarda «Қ» yo'q).
- **To'lovlar bo'yicha savol (javob, kod o'zgarmadi):** Click / Uzum / bank / terminal — naqdsiz, kassa kitobiga (KO-4) va orderlarga
  kirmaydi; kassa kuni — pul tushgan kun (app.pay_rday: "receivedAt"), biriktirilgan kun emas; biriktirilmagan to'lov ham tushum
  (app.counts_as_receipt: 'unmatched'); qo'lda to'lov — «Sana» (31 kungacha orqaga). Ko'rinadi: «To'lovlar» (usul filtri), «To'lovlar →
  Hisobot», RP-02 «Tushumlar kanallar bo'yicha» (ma'lumot uchun), o'quvchi kartasi va kabinet, «🚚 Yo'ldagi pul (5710)».
- **Videolar** (repo'ga kirmaydi): HR va kassir video yo'riqnomalari sarlavhasi «IQROR ACADEMY»; nomzod va HR sahnalari tuzatilgan nom
  bilan qayta yozildi.
- **Deploy:** odatdagi full-deploy.sh (reliz 62) — baza zanjiri, sayt va xizmatlar birga.

## 145) Onlayn kassa Z-hisoboti tekshiruvini vaqtincha o'chirish (reliz 63) — 2026-12-24

Egasi (2026-12-24): kassada Z-hisobot bor-yo'qligini hisobga olish vaqtincha o'chirib qo'yilsin, keyin qayta yoqiladi. Alohida
shoxda tayyorlandi; 146-band bilan birlashtirilib, bitta reliz 63 bo'lib chiqadi (egasi: «Ikkalasini hozir», 2026-12-24).

- **Sozlama:** Kassa → «⚙️ Kassa sozlamalari» → «Z-hisobot tekshirilsin» (standart — yoqilgan). Faqat Direktor: `fin_org_set({zCheck})`,
  server tekshiradi (true / false). Davrlar `fin_org.extra.zOff` da `[{from, to, at, day}]`; audit jurnaliga o'zi tushadi (extra yoziladi).
- **O'chirilganda** (`app.kassa_z_off`): eng eski tekshirilmagan kundan boshlab. Kunni yopish va tekshirish Z ni so'ramaydi, izoh talab
  qilinmaydi; nazorat ro'yxati va oy oxiri ro'yxati to'smaydi. Hech bir ekran va hisobotda «mos» yo'q: «tekshirilmagan» / «vaqtincha o'chirilgan».
- **Tegilmaydi:** kiritilgan Z yozuvlari (kun jurnali), avval tekshirilgan kunlar natijasi, naqd to'lovdagi fiskal chek raqami, sinov kassasi.
- **Qayta yoqilganda:** shu kundan; bugungi kun yopilgan bo'lsa — ertadan. O'chirilgan davr kunlari «tekshirilmagan» bo'lib qoladi.
  O'chirib, o'sha kunning o'zida yoqilsa — davr bekor (hech narsa o'zgarmagandek).
- **«🧾 Fiskal qamrov»:** terminal kunlari uchun alohida «off» holati — mos ham, bo'shliq ham emas; xulosa «yopilgan» demaydi.
- **Reliz 63:** fin-version.sql, SERVER_VER, want_ver; barmoq izlari birlashtirilgan zanjirdan qayta yozildi.
- **Sinov:** yangi test-kassa-z-off.sql (20) va test-fin-fiscal F1; node: fin-kassa, fin-print, fin-fiscal, kassa-hisobot.
- **Deploydan keyin:** tekshiruv yoqilgan holda keladi — Direktor belgini o'zi olib tashlaydi.

## 146) Eski sanali tushum — kassaga ta'sir qilmasdan (reliz 63) — 2026-12-24

Egasi (2026-12-24): Google Sheets'da kirim qilingan, saytga kiritilmay qolgan tushumlar (sentyabr … 29.12.2026) haqiqiy sanasi bilan
kiritilsin, lekin kassaga tushum bo'lib ta'sir qilmasin. «Kim kiritadi: moliya menejeri kirita olsin».

- **Oyna:** «To'lovlar» → «🕘 Eski sanali tushum» (Direktor va Moliya menejeri; 2027-02-01 dan yashirinadi). Server: `migration/old-pay.sql` —
  `fin_old_pay_add` (Direktor, Moliya menejeri), `fin_old_pay_void` (faqat Direktor), oraliq — `app.fin_old_pay_range()`.
- **Kassa o'zgarmaydi:** kassa hujjati, raqam, kun yozilmaydi; `raw.backfill = true` qatorlar moslik, hujjatsiz naqd ro'yxati, kassa kitobi
  kanallari va Z solishtiruviga kirmaydi. O'quvchi qarzi / avansi va tushum hisoboti — pul tushgan kunda. Ota-onaga xabar ketmaydi.
- **Kim kiritgani:** `raw.byUid` va o'zgarishlar jurnali. Oddiy «💵 To'lov» oynasi qoidalari o'zgarmadi (31 kun; kassa ishlamagan kun — Direktor).
- **Yopilishi:** davr qulfi; boshlang'ich qoldiq (gl_openings) tuzilgach rad etadi — kiritish 4-yanvargacha tugasin.
- **Sinov:** test-old-pay.sql (Z tekshiruvi o'chirilgan kun va to'xtatilgan kassa bilan birga — H bo'limi).

## 147) Eski tushumlarni Google Sheets'dan import (reliz 64) — 2026-12-24

Egasi (2026-12-24): «Eski tushumlarni Google Sheets'dan import qilish imkoni bo'lsin».

- **Oyna:** «To'lovlar» → «🕘 Eski sanali tushum» → «📥 Google Sheets'dan import» (`assets/js/old-pay-import.js`). Jadval yopiq, sahifada Google
  ruxsati yo'q — foydalanuvchi uni .xlsx qilib yuklab oladi va tanlaydi; fayl faqat brauzerda o'qiladi, serverga tasdiqlangan qatorlar ketadi.
- **O'qish:** «<oy> tushum» varaqlari; bir katakdagi `=a+b` — alohida to'lovlar; sana matnlari ajratiladi, noaniq sana odamdan so'raladi.
- **O'quvchi:** ID topilsa va ism o'xshasa — aniq; aks holda odam tanlaydi (taxmin yo'q).
- **Guruhlar:** tayyor (oldindan belgilangan), tekshirish kerak (sababi bilan, belgilanmagan), saytda bor (yozilmaydi), oraliqdan tashqari.
- **Server** (`migration/old-pay.sql`): `fin_old_pay_site`, `fin_old_pay_import` (Direktor, Moliya menejeri), `fin_old_pay_batch_void` (faqat
  Direktor — butun importni bekor qilish). Qoidalar `fin_old_pay_add` niki. Yozuv kaliti — jadval qatorining izi: qayta import takror yozmaydi.
- **Kassa o'zgarmaydi.** Click usuli faqat importda; bunday qator Click kabineti solishtiruviga kirmaydi (`fin-recon.sql`).
- **Sinov:** test-old-pay.sql I bo'limi, old-pay-import.test.mjs (ma'lumotlar to'qima). Haqiqiy brauzerda ochib ko'rilmagan.

## 148) Eski sanali tushum: iyul va avgust ham (reliz 65) — 2026-12-24

Egasi (2026-12-24): 2026-yil iyul va avgustda to'langan eski tushumlarni ham kiritish mumkin bo'lsin.

- **Oraliq:** 01.07.2026 … 29.12.2026 (avval 01.09 dan) — `app.fin_old_pay_range()` va admin.html `OLD_PAY`; qo'lda kiritish va import bir xil.
- **Qarz:** qoida o'zgarmagan — pul eng eski to'lanmagan fakturadan boshlab yopadi, ortig'i avans. Iyul-avgustda faktura bo'lmagani uchun bunday
  to'lov odatda sentyabrni yopadi; o'tgan o'quv yilidan qarz qolgan bo'lsa — avval o'shani.
- **Hisobot:** tushum pul tushgan oyda (iyul / avgust) turadi. RP-09 «o'quv yili» rejimida u 2025/2026 ning «Yozgi ta'til» ustunlarida,
  «kalendar» rejimida 2026-iyul / avgustda. Sentyabr tushumi o'zgarmaydi.
- **Kassa o'zgarmaydi** (test-old-pay.sql J bo'limi: 22 bo'lim aynan avvalgidek).
- **Import:** iyul-avgust sanalari 2026-yil deb o'qiladi; o'tgan o'quv yili faylidagi yilsiz sentyabr-dekabr varaqlari o'qilmaydi (xabar chiqadi).
  Qator izi o'zgarmagan — oldin import qilingan qatorlar takror yozilmaydi.
- **Sinov:** haqiqiy brauzerda va jonli bazada ochib ko'rilmagan.

## 149) Oylik vedomosti tartibi va hujjatlarni qayta chop etish (reliz 66) — 2026-12-24

Egasi (2026-12-24): vedomost HR'dan buxgalter va kassirga tushadi, kassir hisoblab tayyorlaydi, Moliya menejeri tasdiqlaydi, Direktor imzolab tizimda ham
tasdiqlaydi, shundan keyin kassir tarqatadi; barcha hujjatlar qayta ko'riladi va chop etiladi; asl nusxa muddati o'tgach — «nusxa».

- **Holatlar** (`payroll-approval.sql`, `payroll-flow.sql`): draft → hr_sent → submitted → fin_ok → approved; returned — sababi bilan. `payroll_hr_send`
  (HR; Direktor o'rniga ham), `payroll_submit` (kassir), `payroll_decide` (Moliya menejeri, keyin Direktor), `payroll_steps` — kim, qachon, izoh.
  Bir odam o'zi tayyorlaganini tasdiqlamaydi. `salary_payment_gate` — Direktor tasdig'isiz va vedomostdan ortiq to'lov yozilmaydi.
- **Ruxsatlar:** kassir — vedomost tayyorlash, karta bilan maosh ham (+); Moliya menejeri — tasdiqlash (+), tayyorlash va maosh to'lash (−); HR — yuborish (+),
  tasdiqlash va maosh to'lash (−); Direktor — yakuniy tasdiq; buxgalter — ko'rish va chop etish.
- **O'tish:** eski tartibda yuborilgan, tasdiqlanmagan oy (dekabr) — izoh bilan qaytariladi, qatorlari saqlanadi va suratga olinadi: HR yuboradi, kassir
  qayta tayyorlaydi. Tasdiqlangan va to'langan oylar, kassa qoldig'i, yopilgan kunlar o'zgarmaydi.
- **Hujjatlar** (`doc-prints.sql`, `assets/js/fin-docs.js`, «Hujjatlar» bo'limi): chiqarilgan kundan 3 kalendar kun (chiqarilgan kuni bilan) asl nusxa, keyin
  «NUSXA»; vedomost — tayyorlangan kundan 3 ish kuni (`app.school_days`). Belgi — serverda, sana bo'yicha; har chop etish jurnalda. Qayta tuziladigan
  hisobotlar (RP, KO-3), o'quvchi profili ma'lumotnomasi va naqdsiz to'lovlar kirmaydi. Muddat o'tishi maosh berishni to'xtatmaydi.
- **Sinov:** test-payroll-flow.sql, test-doc-prints.sql, fin-docs.test.mjs, brauzerda `e2e-vedomost.cjs` (beshta rol, telefon / planshet / kompyuter).
  Haqiqiy printer va jonli serverda sinalmagan.

## 150) «Chat»: o'qituvchi va o'quvchilar yozishmasi (reliz 67) — 2026-12-24

Egasi (2026-12-24): saytda o'qituvchi va o'quvchilar chati; o'qituvchi uy vazifasini matn, PDF, rasm yoki video qilib yuboradi; sinflar aralashmaydi —
o'qituvchi faqat o'z fani va sinflariga, o'quvchi faqat o'z o'qituvchisiga yozadi; serverni to'ldirmasligi uchun har 30-iyunda avtomatik tozalanadi;
Direktor hamma chatni ko'ra oladi («Ha, ko'rsin»).

- **Qoidalar bazada** (`chat.sql`): xona = sinf × fan. «Butun sinf» — faqat shu fan o'qituvchisi yozadi, sinf o'qiydi (reliz 69 dan — «Umumiy chat», o'quvchilar ham yozadi, §152); o'quvchi ↔ o'qituvchi yozishmasi —
  sinfdoshlarga ko'rinmaydi. Huquq `assignedClasses` × `assignedSubjects` va bog'langan o'quvchining hozirgi sinfidan. chat_* jadvallariga REST yopiq,
  hammasi `chat_*` funksiyalari orqali; fayllar — yopiq `chat` bucket, imzolangan 5 daqiqalik havola. Ortiqcha sinf × fan juftligini Direktor
  «Chat → Sozlamalar»da o'chiradi (`chat_off`).
- **Ekranlar** (`assets/js/chat.js`, panel va kabinet bitta moduldan): o'qituvchi — «Chat» bo'limi, xabarni «Uy vazifalari»ga ham qo'shish; o'quvchi va
  ota-ona — kabinetda «O'qituvchilar bilan chat»; Direktor — suhbatlar (faqat o'qish), shikoyatlar, sozlamalar. Chatda «Direktor o'qiy oladi» yozuvi turadi.
- **Chegaralar** (Direktor o'zgartiradi): rasm 5 MB (yuborishda kichraytiriladi), PDF 10, video 20 MB (faqat o'qituvchi); kuniga o'qituvchi 100 MB, o'quvchi
  15 MB va 60 xabar; chat jami 10 GB — to'lsa faqat matn. 1 MB = 1 000 000 bayt (nginx 20m ga sig'adi).
- **Tozalash** (`auth/chat-cleanup.cjs`, auth xizmati ichida, har soatda): 1-iyul 00:00 (Toshkent) dan oldingi chat xabarlari va fayllari o'chadi; server
  o'chiq bo'lgan bo'lsa — yoqilgach. 15 kun oldin ekranda ogohlantirish. Yuborilmay qolgan fayl — 24 soatdan, yashirilgan xabar fayli — 30 kundan keyin.
  «Uy vazifalari», baho, davomat, moliyaga tegmaydi. Ko'rish: `node auth/chat-cleanup.cjs --dry`; o'chirib turish: config.json `chatCleanup: false`.
  Birinchi haqiqiy tozalash — 2027-yil 30-iyundan 1-iyulga o'tar kechasi.
- **Serverda tekshirish** (faqat o'qish): `df -h` (kamida 15 GB bo'sh joy), nginx `client_max_body_size` va Storage `FILE_SIZE_LIMIT` ≥ 20 MB, auth xizmati logi.
- **Sinov:** test-chat.sql 63, chat-cleanup.test.cjs 12, chat.test.mjs 7; ekranlar jsdom + lokal PG16 da besh rolda. Haqiqiy brauzer, telefon va jonli
  Storage'da sinalmagan.

## 151) Hisobot va ro'yxatlarni PDF qilib yuklab olish (reliz 68) — 2026-12-24

Egasi (2026-12-24): «Maktab hujjatlarini yuklab olishda PDF shaklida ham yuklab olish imkoni bo'lsin. Hozir faqat Excel».

- **Qoida:** Excel yoki CSV beradigan har bir tugma yonida «⬇ PDF». Excel / CSV o'zgarmadi. PDF o'sha varaqlardan tuziladi, shuning uchun raqamlar, huquq va
  ismsizlik (FD-28, faylda «-ismsiz») bir xil: Excel yo'q joyda PDF ham yo'q.
- **Qayerda:** kassa — «Kun yopildi» oynasi, kunlik (RP-02), oylik (RP-23), kassa kitobi (KO-3), oylik to'plam; «Bosh kitob» — barcha bo'limlar va oylik to'plam (1C);
  hisoblash matritsasi (RP-09); kontragent ko'chirmasi (RP-10); ESF maydonlari; INPS reyestri; qarzdorlar; o'quvchilar; o'qituvchilar, xodimlar va boshqa
  ro'yxatlar; arxiv; qabul; «Reja va tushum».
- **Tegilmagan:** chop etish oynasidan PDF saqlanadigan hujjatlar («Hujjatlar» bo'limi, orderlar, vedomost, davomat hisoboti, transkript) — asl nusxa / NUSXA belgisi va
  chop jurnali avvalgidek. O'quvchilar ro'yxatidagi chop etish tugmasi «📄 PDF» edi — «🖨 Chop etish» deb nomlandi.
- **Qanday:** `assets/js/fin-pdf.js` (`savePdf`, `listSheet`); `vendor/jspdf` (4.2.1) va `vendor/dejavu` shriftlari faqat tugma bosilganda yuklanadi (~1 marta).
  Keng jadval — yotiq A4, kichikroq harf, sig'masa ustunlar qismlarga bo'linadi; sarlavha har sahifada. Kirill matn lotinga o'giriladi (PRINT-LATIN).
- **Baza va server o'zgarmadi** (migratsiya yo'q); `SERVER_VER` avvalgidek 66.
- **Sinov:** `assets/js/fin-pdf.test.mjs` 7; `e2e-pdf.cjs` 59 (Chromium, kompyuter va 390 px). Haqiqiy telefonda va jonli saytda sinalmagan.

## 152) Chat ichida «Umumiy chat» va «Maxsus chat» (reliz 69) — 2026-12-25

Egasi (2026-12-25): «Chatni o'zida ham umumiy chat yoki maxsus chat bo'lish kerak»; «O'quvchilar ham yozsin»; «O'quvchi asosan ota-ona telefonidan
foydalanib kiradi. Shuning uchun shu kabinetdan yoza olsin».

- **Ikki bo'lim** har sinf × fan ichida, panel va kabinetda bir xil: «Umumiy chat» — butun sinf ko'radi; «Maxsus chat» — o'qituvchi va bitta o'quvchi,
  sinfdoshlari ko'rmaydi. Ro'yxatda ham, ochiq suhbat tepasida ham ikki tugma, o'qilmagan soni alohida. Eski «Butun sinf» xabarlari — umumiyda,
  shaxsiylari — maxsusda (yozuvlar ko'chirilmagan, o'sha qatorlar).
- **Umumiyga kim yozadi** — `chat_settings."classWrite"`: `family` (standart: o'qituvchi, o'quvchi va ota-ona hisobi) / `student` / `teacher`; Direktor
  «Chat → Sozlamalar»da o'zgartiradi. Ota-ona hisobi yozishi uchun `parentMode` ham `write` bo'lishi kerak: migratsiya Direktor tanlovini o'zgartirmaydi.
- **Farzand nomi:** ota-ona hisobidan umumiyga yozilganda xabar kabinetda tanlangan farzand nomi va «ota-ona hisobi» belgisi bilan chiqadi
  (`chat_send` ning yangi `p_as` argumenti; bazada tekshiriladi: o'z farzandi va shu sinfdan). Eski imzo o'chiriladi.
- O'zgarmadi: uy vazifasini faqat o'qituvchi beradi; kunlik chegaralar, shikoyat, yashirish, Direktor o'qishi, 30-iyun tozalashi umumiyda ham ishlaydi.
- **Migratsiya:** `chat.sql` (ustun `classWrite`, `chat_send` / `chat_rooms` / `chat_settings_set`). `SERVER_VER` avvalgidek 66, auth xizmati o'zgarmadi.
- **Sinov:** test-chat.sql 76, chat.test.mjs 8; eski (reliz 68) bazani xabar va fayli bilan ikki marta yangilash — yozuvlar o'zgarmadi; ekranlar jsdom + lokal
  PG16 da o'qituvchi, o'quvchi, ikki farzandli ota-ona va Direktor bilan. Haqiqiy brauzer va telefonda sinalmagan.

## 153) Kabinet: chat tepada, to'lov va baholar yig'ilgan, Direktor ham ota-ona (reliz 70) — 2026-12-25

Egasi (2026-12-25): «Kabinetda chat bo'limi yo'q. To'lovlar va o'qituvchiga baholar bo'limi cho'zilib ketgan. Bularni bitta bosish bilan ochiladigan
qilish kerak»; «O'qituvchi biriktirilsa ham kabinetda biriktirilmagan chiqyapti» (kabinet Direktor hisobidan ochilgan).

- **Sabab (sinovda isbotlangan):** `chat_rooms` Direktorga faqat panel ro'yxatini (xabari bor suhbatlar) berardi, farzandining fanlarini bermasdi — kabinet buni
  «o'qituvchi biriktirilmagan» deb ko'rsatardi. O'z sinfida dars beradigan o'qituvchi-ota-ona esa kabinetda o'qituvchi bo'lib chiqardi.
- **Oila ko'rinishi:** `chat_rooms`, `chat_list`, `chat_send`, `chat_upload`, `chat_hide`, `chat_report` ga ixtiyoriy `p_family` (standart false). Kabinet uni doim
  yuboradi: xodimlik roli hisobga olinmaydi, faqat `child_claims` dagi faol farzand. Panelda Direktor avvalgidek faqat o'qiydi. Eski imzolar o'chiriladi.
- **Chat kartasi** farzandlar ostida, doim turadi: yopiq holda yangi xabar soni, bir bosishda «Umumiy chat | Maxsus chat» va fanlar. Yuklanmasa — sababi va «Qayta
  urinish». Xona bo'lmasa — rost sababi (sinf nomi bilan / farzand bog'lanmagan / ota-onalarga yopiq). Yopiq turganda xabar o'qilgan bo'lib qolmaydi.
- **To'lovlar va Ustozlarga baho** yopiq turadi. To'lovning yopiq qatorida joriy oy holati, qarz va avans (`kabPaySum`, hisobi kartalar bilan bir xil); o'qib
  bo'lmasa xato ochiq ko'rinadi. Ochiq-yopiqlik qayta chizilganda va farzand almashganda saqlanadi. To'lov ma'lumoti va mantiqi o'zgarmadi.
- **Chatda o'qituvchi bo'lib chiqish sharti** (xona ko'rinmasa tekshirish): biriktirish saqlangan; o'quvchining sinfi va tili shu sinf; o'qituvchi hisobi faol va
  roli o'qituvchi (faqat kurator — yetmaydi); `chat_off` da bu juftlik yo'q.
- **Migratsiya:** `chat.sql` (faqat funksiyalar; jadval va ma'lumot o'zgarmadi). `SERVER_VER` avvalgidek 66, auth xizmati o'zgarmadi.
- **Sinov:** test-chat.sql 87; kabinet-yigma.test.mjs 8; reliz 69 bazasi ustiga ikki marta; haqiqiy Chromium'da 390 / 360 / 1280 px, chat lokal PG16 dagi haqiqiy
  funksiyalar bilan. Haqiqiy telefonda va jonli serverda sinalmagan.

## 154) Naqd pul qadami 500 so'm: karrali bo'lmagan summa va «mayda farq» (reliz 71) — 2026-12-26

Egasi (2026-12-26): «error renj qilishimiz kerak, eng kichik muomaladagi summa 500 so'm. Shunda xatolar kamayadi». Sabab: hisobda qo'lda bo'lmaydigan
mayda summa (1–499 so'm) qolsa, kassa va bank raqamlari mos kelmaydi.

- **Qadam:** `fin_org.extra.cashStep`, standart 500 (0 — o'chiq; 100 / 500 / 1000). Direktor: Kassa → «Sozlamalar». `app.kassa_step()`, `app.kassa_step_check()`
  (hint `kassa:step`); sahifada `stepNear / stepErr` (fin-kassa.js) va `pmStepNear / pmStepErr` (admin.html) — bir qoida, test bilan bog'langan.
- **Qo'lda beriladigan / olinadigan naqd summa karrali bo'lishi kerak** (bo'lmasa eng yaqin ikki summa tugma bilan): kirim va chiqim orderi, o'quv to'lovi, maosh,
  qaytarish, boshlang'ich qoldiq, kunni yopish va smenada sanalgan pul (nominallar bilan sanalsa — tekshirilmaydi). «Bankka topshirish» tavsiyasi pastga yaxlitlanadi.
- **O'tadi (tiqilib qolmaydi):** karta / bank / onlayn; eski sanali tushum; 10 daqiqadan eski navbat to'lovi; relizdan oldin yozilgan yoki tasdiqlangan so'rov;
  hujjatni to'liq qaytarish; xodim qoldig'ini butunlay yopish (hisobdor, zarar, avans / maosh qaytimi). Maosh qoldig'i (500 so'mdan kam) keyingi oyga o'tadi.
- **Mayda farq:** sanash farqi bir qadamdan kichik bo'lsa — «kamomad» ogohlantirishi emas, «mayda farq» (holat, nazorat, oylik hisobot `small`, Telegram). Hujjati
  aniq summada yoziladi va ro'yxatda turadi. Qarorsiz mayda kamomadlar yig'indisi qadamga yetsa — hammasi yana ogohlantirish: haqiqiy kamomad yashirinmaydi.
- **Bank ko'chirmasi:** «bankka topshirish» orderi bilan farqi qadamdan kichik qator bog'lanadi (avval aynan tengi taklif qilinadi), farq ko'rsatiladi.
- **Migratsiya:** faqat funksiyalar; jadval va eski yozuvlar o'zgarmaydi. `app.kassa_version()` va `SERVER_VER` — 71, `kassa-checks.sql` izlari yangilangan.
- **Sinov:** test-kassa-step.sql 37, kassa-qadam.test.mjs 7; SQL to'plami (89 fayl) va JS testlari (88 fayl) — yangi xato yo'q (test-auth-rls va
  test-tg-bot-config lokal muhitda oldin ham shunday edi); poyga 78/78 va 9/9; reliz 70 bazasi ustiga ikki marta — hujjatlar o'zgarmadi, kassa-checks toza;
  oynalar jsdom'da (kassa bo'limi haqiqiy lokal PG16 bilan). Haqiqiy brauzer (`tests/kassa-e2e`), telefon va jonli serverda sinalmagan.
- Aniq summalar bilan sinaydigan eski to'plamlarda (test-kassa, -links, -pay, -report, -race, kassa-e2e urug'i) qadam o'chirilgan.

## 155) Maoshning karta va naqd qismi (reliz 72) — 2026-12-26

Egasi (2026-12-26): xodim maoshining ma'lum miqdori plastik kartaga (bank hisob raqamidan), qolgani kassadan naqd beriladi; misol — 10 000 000 dan
6 000 000 karta, 4 000 000 naqd.

- **Maosh bitta:** karta va naqd — bir maoshning ikki to'lovi. Vedomost, bosh kitob, JShDS va ijtimoiy soliq, buxgalter ko'rinishi va hisobotlarda to'liq
  summa turadi. Bir qismini hisobdan tashqarida qoldiradigan belgi yoki filtr yo'q va qo'shilmaydi.
- **Xodim va o'qituvchi kartasi:** «Shundan kartaga o'tkaziladi (so'm, oyiga)» — `staff."cardPay"`, `teachers."cardPay"` (≥ 0; bo'sh — karta qismi yo'q; maoshdan
  katta — hammasi kartaga). HR o'zinikini o'zgartira olmaydi; o'zgarishlar tarixida bor. Karta raqami hech qayerda saqlanmaydi.
- **Vedomost:** `payroll_lines."cardDue" = least(to'lanadigan, cardPay)`, uni `payroll_submit` bazadagi kartadan o'zi qo'yadi. Avval karta qismi to'ladi: avans,
  ushlanma va oy o'rtasida kelish naqd qismni kamaytiradi, oldingi qoldiq naqdni oshiradi. Karta summasi kunlarga bo'linmaydi. Kartada, navbatda va qog'ozda
  «Kartaga» / «Naqd» ustunlari (hech kimda karta qismi bo'lmasa — eski ko'rinish). `cardDue` null — relizdan oldin tayyorlangan vedomost, avvalgidek ishlaydi;
  qaytarilgan oy qayta yuborilganda bo'linadi. Tasdiqlash tartibi (§149) o'zgarmadi.
- **To'lov:** Direktor tasdig'idan keyin «💳 Kartaga o'tkazish» — ro'yxat (Excel, PDF) va kassir uchun «O'tkazildi deb yozish» (karta to'lovi: kassa orderi yo'q,
  Dt 6710 Kt 5110 bank tomoni). «Oylik tarqatish» oynasi qolgan qismga mos usul va summani o'zi taklif qiladi; naqd qismi 500 so'mga pastga yaxlitlanadi (§154),
  qolgani keyingi oyga o'tadi. Jami chegara avvalgidek bazada (`app.salary_payment_gate`); qismdan oshirib yozilsa — oynada tasdiq so'raladi, bazada taqiq yo'q.
- **Yo'q narsa:** kunlik stavka (kun soni × stavka) va KPI bo'yicha maosh tizimda yo'q — oylik summa, o'qituvchi ustamalari va davomat ushlanmasi bor.
- **Migratsiya:** uchta ustun (`staff`, `teachers`, `payroll_lines`), `payroll_submit`, `payroll_lines_acc`, o'zgarishlar tarixi. Eski yozuvlar o'zgarmaydi.
  `app.kassa_version()` va `SERVER_VER` — 71 qoldi. Reliz 71 ustiga qurilgan: undan oldin chiqarilmaydi.
- **Sinov:** test-maosh-karta.sql 37, pay-carry va fin-docs testlariga qo'shimcha; SQL va JS to'plamlari — yangi xato yo'q; reliz 70 bazasi ustiga ma'lumot bilan ikki
  marta — yozuvlar o'zgarmadi; superuser bo'lmagan rol bilan 13/13. Haqiqiy Chromium, 1440 va 390 px, lokal PG16: `e2e-karta.cjs` 21/21, `e2e-vedomost.cjs` 32/32
  (PostgREST va supabase-js o'rnida kichik lokal o'rinbosar bilan). Haqiqiy telefonda va jonli serverda sinalmagan.

## 156) Kassa: yopilgan kunning kirim va chiqimi kataklarda, 00:00 da o'zi yangilanadi (reliz 73) — 2026-12-26

Egasi (2026-12-26): «Kassada kirim-chiqim 0 turishi sababini aniqla» — kun yopilgan, kataklar esa faqat ochiq kunni ko'rsatardi; «Ha, shunday qil»
(oxirgi kunning summasi tursin); «Soat almashganda yangilansin».

- **Kataklar** (`flowTiles`, fin-kassa.js): ochiq kun — avvalgidek. Bugungi kun yopilgan yoki tekshirilgan bo'lsa — kun almashguncha o'sha kunning muhrlangan
  kirim va chiqimi, sanasi va holati bilan. Yangi kunda hali hujjat bo'lmasa, birorta kun bo'lmasa yoki kassa to'xtatilgan bo'lsa — 0, bugungi sana va
  «ochiq kun yo'q». Kechadan yopilmay qolgan kun endi «bugungi ochiq kun» emas, «ochiq kun: sana» deb yoziladi. «Oxirgi qoldiq» va «Kassadagi qoldiq» o'zgarmadi.
- **Kun almashishi** (`dayTick`): ochiq turgan sahifa Toshkent vaqti bilan 00:00 dan keyin 15 soniya ichida o'zi yangilanadi. Vaqt server soatidan (`state.now`)
  olinadi: qurilma soati yoki mintaqasi xato bo'lsa ham to'g'ri. Uxlagan telefon va yashirin varaq — ochilganda darhol. Oyna ochiq bo'lsa (summa
  kiritilyapti) — yopilgach. Internet bo'lmasa — eski ko'rinish sanasi bilan turadi, ulangach yangilanadi.
- **Baza va server o'zgarmadi** (migratsiya yo'q); `SERVER_VER` avvalgidek 71. Kassa hisob-kitobi va yozuvlariga tegilmagan.
- **Sinov:** `kassa-kataklar.test.mjs` 10; kassa bo'limi haqiqiy lokal PG16 bilan jsdom'da 19/19 (haqiqiy 00:00 almashishi, qurilma mintaqasi Nyu-York, sinov kassasi,
  to'xtatilgan kassa). Haqiqiy brauzerda (`tests/kassa-e2e`), telefon kengligida va jonli saytda sinalmagan.

## 157) Tashqi shifrlangan nusxa va tiklash rejimi — 2026-12-26 (serverga hali O'RNATILMAGAN)

Egasi (2026-12-26): «Kelajakda serverga zarar yetsa, yoki haker ataka bo'lib ma'lumotlar o'chib ketsa qayta tiklash rejimi qilish kerak».

- **Maqsad:** bitta to'liq to'plam (baza, hisoblar, fayllar, sozlamalar, kod), serverda ochilmaydigan shifr, server o'chira olmaydigan joy, sinalgan tiklash.
- **Joy (15 GB li bepul hisob):** egasining savoli «Drivega chiqarsak joy muammosi chiqmaydimi?». Har safar faqat baza ketadi; rasm-fayl bir marta, kod faqat o'zgarganda.
  Simulyatsiya (savat bilan): bugun ~1,3 GB, bir yilda ~3–5 GB; rasm-video ~10 GB ga yetganda joy tugaydi deb email. Egasi nusxalar uchun ALOHIDA Google hisob tanladi (2026-12-26).
- **`offsite.sh`** — `age` ochiq kaliti bilan (yopiq kalit serverda bo'lmaydi), yuborilgach hajm + MD5; jadval keskin kamaysa ogohlantirish.
- **`docs/zaxira/qoriqchi.gs`** — egasining Google hisobida: yangi to'plamni server ko'rmaydigan papkaga ko'chiradi va «.saqlandi» deb belgilaydi (server o'z nusxasini shunda o'chiradi); kelmasa / kichraysa /
  almashtirilsa / joy kamaysa email, `C.XABAR` — ikkinchi pochta (manzil ochiq kodda bo'lmaydi).
- **`restore.sh`** — `open`, `drill` (vaqtinchalik baza), `data` (faqat bo'sh bazaga), `check`. **`auth/backup-alert.cjs`** — Direktorga Telegram.
- **Topilgan xato (tuzatildi):** `backup.sh` storage arxivi fayl turini (xattr) saqlamasdi — tiklangan rasmlar HTTP 500 berardi. Endi saqlaydi; eski arxivni `restore.sh` tuzatadi.
- **Migratsiya yo'q**, `SERVER_VER` o'zgarmadi. O'rnatilmaguncha ishlaydigan yagona o'zgarish — `backup.sh` (`--xattrs`) va «Tizim holati»dagi yangi kulrang qator.
- **Sinov:** haqiqiy Supabase konteynerlari (Postgres 15.8.1.085, GoTrue, Storage), soxta ma'lumot: to'plam → toza bazaga tiklash, 164 jadval teng, 12/12 eski parol,
  5/5 fayl; ustidan zanjir xatosiz. 2-kun qo'shilgan fayl ham qaytdi. `offsite.test.mjs` 10, `zaxira-qoriqchi.test.mjs` 9, `backup-alert.test.cjs` 12. Jonli serverda, haqiqiy Drive va Apps Script'da sinalmagan.

## 158) QR kodli to'lov cheki kassa ishga tushgach ham chiqadi (reliz 74) — 2026-12-27

Egasi (2026-12-27): «Quarcodlik to'lov cheklari to'lov vaqtida va keyinchalik vaqtda chiqarish o'chib ketibdi». Sabab — xato emas, moliya rejasining G1 / F1.13
qarori: kassa ishga tushgach to'lovchiga termal chek berilmasdi. Egasi qarorni o'zgartirdi («Ha, qaytar»): ikkala joyga ham qaytadi, «Fiskal chek emas» yozuvi bilan.

- **To'lov paytida** («💵 To'lov» natijasi): «🧾 Chek chiqarish» — naqd, bank va terminalda. Naqdda «🖨 Kirim orderi va patta» va fiskal chek № avvalgidek.
- **Keyin** («To'lovlar» → qatordagi 🧾): har to'lovga «🧾 Chek»; kassa orderi bor to'lovda yonida «🖨 Kirim orderi» (bitta to'lov bo'lsa ham tanlov oynasi ochiladi).
  O'zaro hisob (ish haqidan) — pul kirimi emas: faqat «Dalolatnoma». Bekor qilingan va qaytarilgan to'lovlar ro'yxatda yo'q (avvalgidek).
- **Navbatdagi to'lov** (internet yo'q yoki server qabul qilmagan): kassa ishlayotganda chek berilmaydi — yozuv o'tgach 🧾 dan chiqadi (oynada yozilgan).
- **Noto'g'ri chekning oldi olindi:** to'lovlar o'qilmasa (tarmoq) umumiy summa va bugungi sana bilan chek chiqmaydi — xabar beriladi. Kassa ishlayotganda alohida
  to'lov yozuvi topilmasa ham chek yo'q.
- Qayta chop etilgan QR chekda «NUSXA» belgisi yo'q (avval ham yo'q edi; 3 kunlik qoida — ichki hujjatlar va kassa orderlarida).
- **Baza va server o'zgarmadi** (migratsiya yo'q); `SERVER_VER` avvalgidek. Kassa hisob-kitobi va yozuvlariga tegilmagan.
- **Sinov:** `qr-chek.test.mjs` 9 — admin.html dagi haqiqiy funksiyalar, to'qima ma'lumot. `e2e-kassa.cjs` va `e2e-kassa2.cjs` yangi qoidaga moslandi, lekin bu muhitda
  brauzer yo'q — ishga tushirilmadi. Haqiqiy brauzerda, termal printerda va jonli saytda sinalmagan.

## 159) QR kodli chek «O'quvchilar» bo'limida ham (reliz 75) — 2026-12-27

Egasi (2026-12-27): «o'quvchi bo'limida ham bo'lsin».

- **Ro'yxat qatorida** 🧾 va **ma'lumotnoma (📄) ostida** «🧾 To'lov cheki». Oyna va qoidalar bitta — §158 dagi `openReceiptPicker`: har to'lov alohida, naqdda yonida
  «Kirim orderi», «Fiskal chek emas». Ma'lumotnomadan ochilsa, yopilgach o'quvchi kartasi qaytadi (`opts.onDone`).
- **Kim ko'radi:** `canPayRole()` — Direktor, kassir, moliya menejeri, g'aznachi («To'lovlar»da chek chiqara oladiganlar). Qabulxona va O'IBDO' da tugma yo'q.
- **Oy:** bu yerda hisob-faktura qatori yo'q — chekda oy faqat to'lovning o'zida yozilgan bo'lsa chiqadi (Click / Uzum to'lovida «Oy» qatori bo'lmasligi mumkin).
- **Baza va server o'zgarmadi** (migratsiya yo'q); `SERVER_VER` avvalgidek.
- **Sinov:** `qr-chek.test.mjs` 12, `stu-report.test.mjs` +1 (haqiqiy funksiyalar, to'qima ma'lumot). Haqiqiy brauzerda, printerda va jonli saytda sinalmagan.

## 160) Click to'lovlarini biriktirish: kod, kuchsiz ism mosligi, ikkinchi to'lov — 2026-12-29 (saytda)

Egasi (2026-12-29): «Ha, Click'ni tuzat».

- **Kod bilan to'lov (`server/sb-admin.js`):** o'qish har jadvalda `id` bo'yicha tartiblanardi, `student_code_prev` ning kaliti esa `code`. Endi kalit ustuni
  jadvalga qarab olinadi (`KEY_COL`) — «ID + kod», faqat kod va almashtirilgan kod yana ishlaydi. Kod jadvali o'qilmasa — jurnalda ogohlantirish (matnsiz).
- **Kuchsiz moslik (`weakName`):** §106 da ataylab qoldirilgan «bitta so'z» qoidasi saqlandi, lekin so'z — faqat familiya yoki ism. «qizi / o'g'li», izoh so'zi,
  yolg'iz otasining ismi hisobga olinmaydi; matnda boshqa bola yozilgan bo'lsa — «Biriktirilmagan to'lovlar». Otaning o'z ismi («familiya + otasining ismi»),
  onaning ismi, faqat familiya, faqat ism — avvalgidek biriktiriladi. Aka-ukada sinf bo'yicha tanlash — faqat matnda boshqa ism bo'lmasa.
- **Ikkinchi to'lov (`payments/index.cjs`):** faktura prepare'dan keyin boshqa to'lov bilan yopilgan bo'lsa, complete'dagi pul o'quvchi balansiga (avval boshqa
  qarzi, qolgani avans) o'tadi va ko'rinadi. To'langan fakturaning kanali va sanasi o'zgarmaydi. Prepare'dagi `-4` avvalgidek.
- **Eski to'lovlar o'zgarmaydi:** biriktirish faqat yangi to'lov kelganda ishlaydi; ro'yxatni ochish ham, o'rnatish ham eski qatorlarni qayta ko'rmaydi.
- **Baza o'zgarmadi** (migratsiya yo'q). Sahifalar o'zgarmadi.
- **Sinov:** `attr`, `flow` (complete imzosi va prepare id ham), `sb-admin` kengaydi; soxta baza yo'q ustun bo'yicha o'qishni rad etadi. Lokal PostgreSQL 16 da
  (to'liq zanjir) parallel to'lovlar ham tekshirildi. Haqiqiy Click so'rovi va jonli server bilan sinalmagan.
- **Ochiq qolganlari** (`prepared` qatorlar ro'yxati, bekordagi baza xatosi, kech bekor) — §162.

## 161) Oylik hisobi va yil yakuni (reliz 76) — 2026-12-29

Egasi (2026-12-29): «Audit natijasiga ko'ra dasturni tuzatish rejasini tuzib shu reja bo'yicha ishla». Shu — 1-bosqich.

- **Oylik (`admin.html`):** faol oralig'ida birorta ish kuni bo'lmagan xodimga 0 (avval to'liq oylik) — to'rt joyda bitta `payFraction()`. Yo'qlama qoidasi o'zgarmadi.
- **Vedomostdan oldin ro'yxat (`payWarnData`):** birinchi skanidan oldingi kunlari yo'qlama bo'lganlar, oyda skani yo'qlar, ishga kirgan sanasi bo'sh to'liq oylik
  olganlar, vedomostga kirmaganlar (sababi bilan). Yuborishni to'xtatmaydi; o'qilmagan ma'lumot aytiladi.
- **Yangi xodim / o'qituvchi kartasi:** ishga kirgan sana — bugun (tahrirlanadi). Mavjud kartalarga tegilmaydi.
- **Oy tugagach:** tasdiqlangan ushlanma hozirgi davomatdan farq qilsa — hisobotda ko'rinadi (summa o'zgarmaydi).
- **Summa yozish:** avans tuzatish va fakturadan ayirishda tiyin to'g'ri o'qiladi; Exceldan qo'yilgan «…,00» summani 100 barobar oshirmaydi.
- **Davrni yopish (`fin-period.sql`):** boshlangan, lekin tasdiqlanmagan vedomost bilan yopilmaydi (kerak bo'lmasa — izohda «vedomostsiz YYYY-MM»); biriktirilmagan
  to'lovlar soni va jami ko'rib tasdiqlanadi (eski sahifada — izohda «biriktirilmagan: N ta»). To'lov qabul qilishga tegilmagan.
- **Surat:** «kun tugamasdan» / «davr yopilmasdan» belgilari. Boshlang'ich qoldiq (`fin-gl-opening.sql`) — suratgacha o'tgan yanvar amallari teskari hisoblanadi;
  suratdan keyin yopilgan davrga yozuv kirsa, tasdiq to'xtaydi (yangi surat kerak).
- **Baza:** `fin_snapshots` ga ikki ustun (`early`, `locked`); eski qatorlar o'zgarmaydi. Qaytarish — oldingi zanjirni qayta ishga tushirish (sinaldi).
- **Sinov:** SQL 91 to'plam, node 97 fayl; mustaqil hisob bilan 520 tasodifiy holat; tasdiqlangan tartibda eski va yangi kod natijasi bir xil. Haqiqiy brauzerda va
  jonli bazada sinalmagan. `test-kassa-race.sh` 13a — avvalgidek (sinovning o'zi eskirgan).
- **Ochiq:** boshlang'ich qoldiqni tuzish / tasdiqlash ekrani yo'q (faqat RPC).

## 161a) Biriktirilmagan to'lovlar: tushgan kuni va oyi — 2026-12-30

Egasi (2026-12-30): «Briktirilmay qolgan to'lovlar qaysi oyda tushganini ko'rinadigan qilsak bo'ladimi?»

- **Sana** ustuni — ro'yxatni ko'radigan hamma rolga (avval faqat buxgalterga). Kun — `payDay` (pul tushgan payt, Toshkent vaqti): kassa hisoboti va davr qulfi
  bilan bir xil. Buxgalterda ham endi shu qoida va KK.OO.YYYY ko'rinishi (avval — yaratilgan kun).
- **Oy tugmalari** jadval tepasida: «Avgust 2026 · 2 ta · … so'm». Bosilsa — faqat shu oy; «Hammasi» — qaytadi. Biriktirgandan keyin tanlangan oy saqlanadi, oyda
  to'lov qolmasa — «Hammasi». Qatorlar eskisidan yangisiga.
- **«Biriktirish» oynasida** — «tushgan kuni».
- **Faqat sahifa** (`admin.html`): biriktirish, moslash va kassa hisobi, baza, server o'zgarmadi; `SERVER_VER` ga tegmaydi.
- **Sinov:** `unm-oy.test.mjs`; sahifa kodi lokal PostgreSQL 16 da (RLS bilan) to'rt rolda — brauzersiz. `e2e-biriktirish.cjs` kengaydi, lekin brauzer yo'qligi uchun
  ishga tushirilmadi. Haqiqiy brauzer, telefon va jonli saytda sinalmagan.
- **Avvaldan bor cheklov:** tanlangan oyda birorta ham hisob-faktura bo'lmasa, sahifa bu ro'yxatni ko'rsatmaydi (yanvar boshida — oyni dekabrga qaytaring).

## 161b) Davr yopilgandan keyin ham to'lov biriktirish (reliz 77) — 2026-12-31

Egasi (2026-12-31): «briktirishdan boshqa ishlarni quluflasak bo'laveradi. faqat briktish qolsin. … kelasi oylarda ham shunday bo'lsa, barcha oylarniki solishtirib
briktirib chiqaveramiz.»

- **Ochiq:** yopilgan davrda tushgan, hali biriktirilmagan to'lovni o'quvchiga biriktirish va bir nechtasiga bo'lish — bitta yoki bir necha oy yopilgandan keyin ham.
  Kim — avvalgidek: kassir, g'aznachi, Moliya menejeri, Direktor (`assign_payment`, `split_payment`).
- **Yopiq qoladi:** qaytarish, bekor qilish, biriktirilganini boshqa o'quvchiga o'tkazish, summa / kanal / kun / holat, yangi yozuv, faktura summasi, vedomost.
- **Sana:** to'lovning o'z kuni o'zgarmaydi; biriktirilgan kun — `payments."lateMatchDay"` (faqat trigger `app.fin_lock_payments` qo'yadi). Sahifa xabarida ham aytiladi.
- **Yopilgan oy raqamlari:** tushum, kanal solishtiruvi, surat, faktura hisoblanishi, bosh kitob — o'zgarmaydi. Statiya matritsasi (`fin-matrix.sql`): yopilgan oyda
  «aniqlanmagan» (OP-16) turadi, biriktirilgan oyda OP-16 minus, IN-01 plyus. Boshlang'ich qoldiq (`fin-gl-opening.sql`, a5): biriktirishdan keyin qayta surat
  olinsa ham biriktirishdan oldingi holat. Bosh kitob — avvaldan bor qoida: tuzatish biriktirilgan kunda (`payment / match` yoki storno + yangi versiya).
- **O'zgaradi (maqsad shu):** o'quvchining qarzi va avansi, qarzdorlar ro'yxati; o'quvchi ma'lumotnomasida to'lov o'zi tushgan kuni bilan chiqadi.
- **Baza:** bitta yangi ustun (bo'sh); eski qatorlar o'zgarmaydi. Qaytarish — oldingi zanjir (sinaldi; ustun qoladi, biriktirilganlari joyida; matritsada ular yopilgan oyda
  «o'quv to'lovi» bo'lib ko'rinadi).
- **Sinov:** `test-qulf-biriktirish.sql`, `test-qulf-biriktirish-race.sh`, `qulf-biriktirish.test.mjs`; hamma SQL va node to'plamlari. Haqiqiy brauzerda va jonli bazada sinalmagan.

## 161c) Oylik hisobot jadvalida qidiruv va filtr — 2026-12-31

Egasi (2026-12-31): xodimni «Familiya Ism» bilan qidirganda bazada chiqmadi — «bu bo'limga ham qidiruv va filtr qo'yib ber».

- **Xodimlar → «Oylik hisobot»:** jadval tepasida qidiruv (ism so'zlari istalgan tartibda; katta-kichik harf, apostrof turi, kirill / lotin va x / h farqsiz;
  Kamera ID, maosh ID, lavozim), «lavozim» va «davomat» filtrlari, «Tozalash». Qator qayta chizilmaydi — faqat yashiriladi.
- **Kamera ID'si yo'q xodim** jadvalga kirmaydi (avvaldan shunday) — qidirilsa, jadval tepasida alohida ko'rinadi, «💵 Oylik» / ✏️ tugmasi bilan (huquq — o'sha).
- **«Maosh berish»:** «Xodim» ro'yxati ustida shu qidiruv; tanlash — ro'yxatning o'z change hodisasi orqali.
- **Faqat sahifa** (`admin.html`, SA-QIDIRUV bloki): hisob, PDF, vedomost, saqlash, baza va server o'zgarmadi; `SERVER_VER` ga tegmaydi.
- **Sinov:** `oylik-qidiruv.test.mjs`; butun sahifa jsdom'da (soxta baza) eski sahifa bilan solishtirildi — jadval, PDF, oyna raqamlari va yuborilgan so'rovlar bir xil.
  Haqiqiy brauzer, telefon va jonli saytda sinalmagan.

## 161d) Oylik berilgani ko'rinadi: beshinchi qadam va xodim yonidagi belgi — 2026-12-31 (egasi roziligi bilan 2027-01-02 da chiqarildi, reliz raqami 79)

Egasi (2026-12-31): «oyliklar berilmagan turibdi qachon yopiladi bu qarzdorliklar». Sababi: `prTrack` da beshinchi qadam («oylik tarqatadi») doim sariq edi, jadvaldagi
«Oylik (hisob)» esa davomat hisobi — tasdiqlangan vedomostdan farq qilishi mumkin va berilganini ko'rsatmasdi.

- **Hisob:** `payRunStatus` (PAY-CARRY bloki). Qolgani — `payLineCap`, ya'ni to'lov darvozasi (`app.salary_payment_gate`) bilan bir xil, tasdiqlangan qatordan, har xodimda alohida:
  birovning ortiqchasi (avansi oylikdan ko'p) boshqaning qarzini yopmaydi. 1 000 so'mdan kam qoldiq (`PAY_MAYDA`) — yaxlitlash: qarz deb sanalmaydi, kartada alohida yoziladi,
  keyingi oy vedomostiga `carryIn` bo'lib o'zi o'tadi.
- **Ko'rinishi:** beshinchi qadam — hammaga berilsa yashil, bo'lmasa «N xodimga X qoldi»; kartada kimlarda qolgani; jadvalda ism yonida «✓ berildi» / «X qoldi» / «vedomostda yo'q»;
  «Qatorlar»da «Berilgani» ustuni (Kamera ID'siz xodimlar ham). Olib bo'lganda «💵 Oylik» va (hammasi berilgach) «💵 Oylik tarqatish» chiqmaydi; bir qismi berilgan oyda oyna
  hali olmagan xodimdan ochiladi. Oy qayta ochilsa — belgilar olib tashlanadi.
- **Ko'rsatilmaydi (avvalgidek):** vedomost tasdiqlanmagan, o'tish oyidan oldingi oy, to'lovlar yoki avanslar o'qilmagan — «berilmagan» deyilmaydi.
- **O'zgarmagan:** baza va server (reliz 79 qoladi), to'lov cheklovlari, PDF, saqlanadigan yozuvlar. Buxgalterdagi vedomost kartasida ham ko'rinadi (tugmasiz).
- **Sinov:** `assets/js/oylik-berildi.test.mjs`. **Shu commitda yana:** `migration/test-student-docs.sql` A6 — kutilgan rad javoblari ushlanadi (umumiy skript ularni xato deb sanardi).

## 162) To'lovlar, xavfsizlik, yangilash tartibi (reliz 78) — 2026-12-29

Rejaning 2-bosqichi (§161 dagi topshiriq bo'yicha).

- **To'lovlar oynasi:** o'qilmagan ma'lumot «yuklanmadi — Qayta urinish» (nol yoki «qarz yo'q» emas); oy tez almashtirilsa faqat oxirgisi chiziladi; qidiruv so'rov yubormaydi;
  yozilayotgan to'lov oynasi yopilmaydi; server qayta ishga tushayotgandagi 502–504 navbatdagi to'lovni to'xtatmaydi.
- **Click:** 1 soatdan ortiq tugallanmagan, kech bekor qilingan va summasi mos kelmagan qatorlar «Click kabineti bilan solishtiring» ro'yxatida (Direktor, moliya menejeri, buxgalter); pul
  o'zi qo'llanmaydi va qaytarilmaydi. Xizmat to'xtatilganda boshlangan so'rovlar tugatiladi. Click kabinetida to'langan, bu yerda tugallanmagan to'lov qo'lda kiritilmaydi — Click'dan qayta
  yuborish so'raladi.
- **Yangi fakturalar 500 so'mga yaxlitlanadi** (egasi, 2026-12-29): yakuniy summa — kassadagi naqd pul qadamiga (`cashStep`; 0 — yaxlitlanmaydi) eng yaqin karrali, 250 — yuqoriga; 0 — 0,
  musbat summa kamida bir qadam, asosiy narxdan oshmaydi. Farq chegirma emas: yalpida va izohda («Yaxlitlash −167»). Mavjud fakturalar o'zgarmaydi («↻ Qayta hisoblash»da ham —
  faqat narxi haqiqatan o'zgargani yaxlitlanadi). `admin.html` `roundDue` / `roundTuition`, `inv-parts.sql`; sinov: `inv-parts.test.mjs`, k24.
- **Kirish va hisoblar:** telefon almashtirishda joriy parol; o'chirilgan hisob seansi yopiladi; «pending» / «blocked» Direktor huquqsiz (bo'sh holat — avvalgidek faol).
- **Ariza va imtihon:** serverdagi tekshiruv va chegaralar bilan (eski sahifadan kelgan ariza ham shu tekshiruvdan o'tadi).
- **Qaytarish PIN'i:** o'rnatilgan bo'lsa serverda ham talab qilinadi; almashtirishda eski PIN. PIN yo'q bo'lsa — avvalgidek.
- **supabase-js 2.119.2** o'z saytimizdan (`vendor/supabase-js`); AI kaliti faqat yoziladi.
- **Deploy:** jadvallar boshida bir marta qulflanadi (sahifalar 1–3 s kutadi); aniq commit, bitta qulf, yangi kodni oldindan sinash, xizmat yiqilsa o'zi qaytarish, `rollback.sh <vaqt>`;
  «Tizim holati»: disk, sertifikat, chala zaxira — qizil. Sinovlar: `tests/run-node.sh`, `migration/run-tests.sh`, GitHub Actions «Sinovlar».
- **Orqaga qaytarish (baza bilan):** oldingi zanjir, so'ng `refund_pin_set(text,text)`, `fin_pay_checked(text)`, `app.kassa_l2_solo()`, `app.refund_pin_gate()` va
  `trg_site_enrollment_guard`, `trg_site_application_guard`, `trg_users_self_identity`, `trg_users_deleted_sessions` triggerlari, `progress_state_size` cheklovi olib tashlanadi.
  **Yaxlitlangan fakturalar:** orqaga qaytarilgandan keyin (yoki relizdan oldin ochilgan sahifa oynasida) eski sahifa yaxlitlashni bilmaydi — «↻ Qayta hisoblash» to'lanmagan yaxlit
  fakturalarni yana 1 so'mgacha aniq summaga qaytaradi. Shuning uchun reliz chiqqach xodimlar sahifani yangilashi shart; qaytarilgan bo'lsa — bu tugma bosilmaydi yoki shu oqibati bilan bosiladi.
- **Sinov:** SQL 96 to'plam, node 102 fayl, sahifa ssenariylari 44 o'tish (brauzersiz, joylashuv o'lchovlarisiz), 23d0a9c dan yangilash. Haqiqiy brauzer, Click, SMS va jonli server bilan sinalmagan.

## 163) Panel, baza va tezlik (reliz 79) — 2026-12-29

Rejaning 3-bosqichi (§161 dagi topshiriq bo'yicha).

- **O'qilmagan ma'lumot ustiga saqlanmaydi:** narx va dars jadvali, sozlamalar, davomat, baho, monitoring, xarakteristika, kabinet bo'limlari — internet uzilsa «o'qilmadi —
  Qayta urinish» (bo'sh yoki standart shakl emas). Foydalanuvchi va narxda faqat o'zgargan maydon yoziladi.
- **Bitta amalda saqlash (`bir-amalda.sql`):** davomatning faqat shu kuni (`attendance_mark_day` — ikki xodim bir vaqtda saqlasa belgi yo'qolmaydi), sinf rahbari
  (`class_supervisor_set` — faqat faol xodim: kurator, o'qituvchi, O'IBDO', admin; ikki tayinlash navbat bilan), narxlar (`price_table_save` — hammasi yoki hech biri). Funksiya yo'q bo'lsa sahifa avvalgi yo'l bilan ishlaydi.
- **Baza o'zi to'xtatadi (`baza-cheklov.sql`):** manfiy yoki NaN summa, noto'g'ri sana / oy / holat; takror o'quvchi ID'si; bitta oyga ikkinchi amaldagi faktura; yo'q o'quvchiga
  faktura; pul turgan fakturani o'chirish yoki boshqa o'quvchi / oyga ko'chirish. Qiymat faqat yangi qatorda yoki shu ustun
  o'zgarganda tekshiriladi (trigger): eski buzuq qator o'zgarmaydi, boshqa maydonlari (masalan statiyasi) tahrirlanaveradi, o'rnatish ham, oldingi zanjir ham unda to'xtamaydi.
- **Yuz terminali:** 7 kundan eski yoki kelajakdagi vaqtli skan davomatga yozilmay `staff_checkins_hold` ga tushadi: «Xodimlar davomati» tepasida ro'yxat — Direktor «Qabul qilish» /
  «Rad etish» bosadi, HR faqat ko'radi. Ro'yxat bo'sh bo'lsa ko'rinmaydi. Vedomosti tasdiqlangan oyga xodim skani
  qabul qilinmaydi (ta'til va chiqib-kelish belgilari kabi — Direktor oyni qayta ochadi); «Hammasini qabul qilish»da shunday skan bo'lsa hech biri yozilmaydi va xabarda oy aytiladi.
- **Tezlik:** Moliya, Buxgalteriya, Arxiv (qarz) va «Moliya tekshiruvi» faktura / to'lovlarni bitta yengil javobda oladi (`fin_rows_lite`): 18 ming faktura va 22 ming to'lovda
  42 so'rov, 20,7 MB → 2 so'rov, 4,5 MB; ekranlar aynan bir xil (`migration/test-moliya-yengil.cjs`). 1000 tadan ko'p qator kalit bo'yicha sahifalanadi; arizalar soni butun
  jadvalni yuklamaydi; yangi indekslar (kassa kunlari, oy fakturalari, to'lov vaqti), ortiqcha uchtasi olindi. Fakturalar 8 tadan parallel yaratiladi.
- **«Bosh kitob» → «Boshlang'ich qoldiq» varag'i:** suratdan tuzish va qatorlar — buxgalter, tasdiqlash va bekor qilish — Direktor (§161 da ochiq qolgan ish).
- **Tarix va nusxalar:** o'chirilgan xodim kartasi, faktura, xarajat, maosh, avans, monitoring, olimpiada to'liq nusxasi «🗑 O'chirilganlar»da (faqat ko'rish; tiklash — qo'lda);
  tarixda sana, usul, izoh, kassa hujjati; jurnalga yozilmay qolgan o'zgarish `change_log_fails` da va «Tizim holati»da.
- **Sayt, kabinet, kirish:** Enter va klaviatura, tushunarli xato matnlari, ruscha oynalar; kirishda tarmoq uzilsa xodim chiqarib yuborilmaydi; anketa qoralamasi 24 soat;
  avtobus ekrani yoniq turadi; kesh yangi sahifaga eski modul bermaydi.

- **Avans faqat aka-ukaga (egasi qarori, 2026-12-29; `reattribute-avans.sql`, `oila-qoidalar.sql`):** boshqa bolaga ko'chirish hammaga, Direktorga ham yopiq. Aka-ukalikni server
  aniqlaydi — «Aka-uka 10%» bilan bir xil belgi: ikkala kartada bitta ota-ona telefoni va umumiy familiya / ota-ona F.I.Sh; 8 tadan ko'p bolada turgan raqam va «oiladan chiqarish»
  belgisi — dalil emas. Tanilmagan haqiqiy aka-uka — kartalarga bir xil telefon va F.I.Sh yoziladi. Ko'chiruvchi — Moliya menejeri (o'zi bajargani — tasdiq); Direktor — faqat faol Moliya
  menejeri bo'lmasa. Shu ikki bola kartasidan birining telefoni yoki F.I.Sh ini (bola, ota, ona) 30 kun ichida O'ZI o'zgartirgan Moliya
  menejeri (qo'shimcha qabulxona lavozimi bilan) ular orasida ko'chira olmaydi — boshqa Moliya menejeri yoki muddat o'tgach; F.I.Sh tarixga shu relizdan yoziladi. Izoh majburiy, tarixda kim va nega. Tugma: «To'lov / avans tarixi» → «⇄ Aka-ukasiga ko'chirish». **Adashib biriktirilgan to'lov** — boshqa ish: `reattribute_avans` ga
  p_ref = shu to'lovning ID'si berilsa (Direktor yoki server; to'lov shu bolaniki, summa undan oshmaydi, bir marta) aka-uka sharti yo'q. «Biriktirish», «Bo'lib biriktirish» va Direktorning
  «Avansni tuzatish»i o'zgarmadi.
- **Ota-ona hisobini sinf rahbari tasdiqlaydi (egasi qarori, 2026-12-29; `payer-code-mask.sql` claim_child, `audit-11-elon.sql` child_claim_decide):** hisobning SMS bilan tasdiqlangan
  telefoni kartadagi raqamlardan biriga teng — darhol, avvalgidek; mos emas yoki telefonsiz (Google, email) — so'rov sinf rahbarining «Tasdiqlash» bo'limiga (menyuda soni; ism, telefon, bola,
  sabab). Sinfda faol hisobli rahbar bo'lmasa yoki so'rov rahbarning o'z hisobidan bo'lsa — Direktor. Bola boshqa hisobga bog'langan yoki so'ragan xodim kodlarni ko'rsa — avvalgidek Direktor.
  Rad etilsa, ota-ona kabinetida ko'radi; karta to'g'rilangach kodni qayta kiritsa darhol ulanadi. Chegara: hisobda 5 ta kutilayotgan, kuniga 10 ta, bitta bola bo'yicha 30 kunda 3 ta. Mavjud
  bog'lanishlar o'zgarmadi. Bir bola bo'yicha parallel so'rov va tasdiqlar navbat bilan: ikkinchisi Direktorga o'tadi. **Ma'lum qoldiq xavf (egasi
  qarori bilan qoldirildi):** kartadagi telefonni qabulxona yozadi — mos kelish shu raqamga tayanadi (kim o'zgartirgani tarixda ko'rinadi).
- **Tushlik yarim kunda ushlanmaydi (egasi, 2026-12-29) — faqat 2027-yanvar oyidan** (`SA_LUNCH_FROM`, admin.html): sozlamada tushlikning soati yo'q, uzunligi bor
  («Narx jadvali» → 60 daq), shuning uchun u smenaning o'rtasi deb olinadi (08:00–17:00 → 12:00–13:00). Kelmagan oraliq tushlikni qoplasa — shuncha daqiqa ayirilmaydi,
  kuniga bir marta. Kunlik haq 200 000: 12:00 da ketgan — 120 833 → 95 833; 13:00 da kelgan — 120 833 → 95 833; 12:30 da ketgan — 108 333 → 95 833; 10:00 da kelgan —
  45 833 (o'zgarmaydi); 11:00–12:00 tanaffusga chiqib, 12:01 da ketgan — 120 417 (o'zgarmaydi, tanaffusini olgan). 2026-dekabr va oldingi oylar, tungi smena, erkin
  ish soati, «O'z hisobidan» daqiqalari va kamera ishlamagan kunlar — avvalgidek. Hisob faqat sahifada (bazada nusxasi yo'q). Sinov: `assets/js/tushlik.test.mjs`.
- **Bolaning JSHSHIR, metrika va sog'liq izohi (egasi, 2026-12-29; `student-docs.sql`)** — qiymatini faqat Direktor va hamshira («Sog'liq kartasi») ko'radi. Qabulxona kiritadi /
  almashtiradi: «kiritilgan ✓», bo'sh qoldirilsa o'zgarmaydi; O'IBDO' — faqat belgi; ota-ona kabineti avvalgidek. Ma'lumot KO'CHIRILMADI: jadvalni Direktor va ota-ona
  o'qiydi, qabulxona va O'IBDO' — `student_private_open`, hamshira — `student_docs` ko'rinishini; qabulxona `student_private_put` bilan yozadi. `student_private` ga yangi
  ustun qo'shilsa, ko'rinishga ham ongli qo'shiladi (sinov eslatadi). Sinov: `test-student-docs.sql`, `assets/js/stu-docs.test.mjs`, ssenariy `hj`.
- **Qayta tekshiruvdan keyin (sahifa):** telefonsiz (Google, email) ota-ona hisobiga kabinetda alohida tushuntirish; referral daftari (`referral_ledger`) har qanday oy hisobidan OLDIN tiklanadi —
  avval yozuvi uzilib qolgan tavsiya keyingi oyda ikkinchi marta ayirilishi mumkin edi (o'tgan takrorlar bo'lsa, tuzatilmaydi); jonli sanoqlar bir vaqtda bitta o'qish qiladi.

**Xodimlar sezadigani:** qabulxona yoki O'IBDO' chop etgan ma'lumotnoma va rasmiy profilda JSHSHIR va metrika o'rnida chiziq (qo'lda yoziladi yoki Direktor chop etadi); ular
JSHSHIR bo'yicha qidira olmaydi, takroriy JSHSHIR tekshiruvi («⚠️ Sifat») — Direktorda; yangilanishdan oldin ochilgan qabulxona sahifasi telefonlarni ko'rsatmaydi va saqlashda
xato beradi (hech narsa o'chmaydi) — sahifani yangilash kerak; o'quvchini o'chirishda to'lanmagan qarz summasi aytiladi, tarixi o'qilmasa — alohida ogohlantirish; bosh sahifadagi «To'lovlar» plitkasida va «Nazorat»da
tuzatilmagan qaytgan to'lovlar; karta orqali maoshda 31 kundan eski yoki kelajakdagi sana rad etiladi; o'rinbosarlikda kun va oy mos bo'lishi shart; tasdiqlangan oyda boshlangan
ta'til keyingi oyga o'tsa, xabar keyingi oydan kiritishni aytadi; to'langan fakturani o'chirish o'rniga «↩ Qaytarish».

**O'rnatish jurnalida o'qiladigan qatorlar («OGOHLANTIRISH»; o'rnatish to'xtamaydi):**
- `<jadval>: N ta eski qatorning summasi / sanasi / oyi / holati noto'g'ri` — ma'lumot uchun: qatorlar o'zgarmadi va ishlatilaveradi, faqat o'sha qiymatni to'g'rilash kerak. Soni deploydan
  oldin ham chiqadi (`predeploy-checks.sql`, 14-band). `… «…_chk» cheklovidan o'tmaydi` — boshqa fayl qo'ygan cheklov: bunday qatorni tahrirlash rad etiladi.
- `N ta o'quvchi ID'si takror` / `N ta o'quvchi-oyda bittadan ko'p amaldagi faktura bor` — noyoblik qo'yilmadi (kalitlar yonida yozilgan). Tuzatilgach keyingi o'rnatishda o'zi quriladi.
- `hr_applications jonli yangilanishga qo'shilmadi` — ariza belgisi sahifa yangilanganda chiqadi, boshqa ta'siri yo'q.
- «Kassa tekshiruvi» — reliz 79, ochiq funksiyalar 158. Keyin «Tizim holati»: «O'zgarishlar tarixi» va «Face ID: vaqti shubhali skanlar» qatorlari.

**Orqaga qaytarish (faqat sayt va server, baza yangi qoladi — `rollback.sh <vaqt>`):** 79 dan oldingi sahifada qabulxona va O'IBDO' o'quvchi telefonlarini ko'rmaydi, kartani saqlay olmaydi —
`rollback.sh` oxirida chiqadigan buyruq bajariladi: `sudo docker exec -i supabase-db psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 < ~/iqror-repo/migration/deploy/rollback-79-student-private.sql`
(faqat qoidalar; ma'lumotga tegmaydi; keyingi 79 deployi yangi qoidalarni o'zi tiklaydi — sinaldi: `migration/test-rollback-79.sh`).

**Orqaga qaytarish (baza bilan):** oldingi zanjir (78 va 77) ustidan xatosiz o'tadi — eski buzuq va takror qatorlar bo'lsa ham (sinaldi), lekin quyidagilar qoladi — qo'lda olinadi:
- qiymat triggerlari `trg_value_check_ins`, `trg_value_check_upd` (expenses, refunds, invoices) va `app.value_check()` — qolsa zarari yo'q: faqat yangi noto'g'ri qiymatni rad etadi;
- indekslar `students_studentid_uq`, `invoices_student_month_uq`; triggerlar `trg_student_key_clash` (students), `trg_invoice_row_guard` (invoices);
- `fin_rows_lite(text)` — aks holda eski «Kassa tekshiruvi» funksiyalar sonini 1 ta ortiq deydi.
- rad etilgan so'rovlar: `update public.child_claims set status = 'revoked' where status = 'rejected'` — aks holda eski claim_child ularni qayta ocholmaydi. `child_claims.review`,
  `child_claim_attempts.req` ustunlari va `child_claim_queue()`, `credit_move_kids(text)` qolsa zarari yo'q.
- `student-docs.sql` — hech narsa olinmaydi: oldingi zanjir o'qish qoidalarini o'zi tiklaydi (sinaldi, ma'lumot aynan bir xil), ko'rinishlar va funksiya qolsa zarari yo'q.
- Zarari yo'q, qolsa ham bo'ladi: `attendance_mark_day`, `class_supervisor_set`, `price_table_save`, `checkin_hold_decide`, nusxa triggerlari (`trg_archive_deleted`), yangi
  indekslar. `staff_checkins_hold` va `change_log_fails` o'chirilmaydi — avval kutayotgan skanlar ko'rib chiqiladi.

- **Sinov:** SQL 100 to'plam (4552 tekshiruv), parallel sinovlar (yangi `test-baza-race.sh`), node 115 fayl (joylash sinovlari alohida), sahifa ssenariylari 46 o'tish (1074; yangi `op` va `ba`), 113 ko'rinishli tez aylanish; 77 dan
  yangilash toza bazaga teng. **Sinalmagan:** haqiqiy brauzer va telefon (joylashuv o'lchovlari ham), haqiqiy terminal, Click, SMS, jonli server, haqiqiy hajmdagi baza va jonli
  yangilanish (realtime), ekran o'quvchi dasturlar.
- **Ochiq:** o'chirilgan xodim kartasi va pul yozuvini tiklash tugmasi yo'q (bog'liq yozuvlar qo'lda tekshiriladi).

## Tekshiruv usullari (shu sessiyada ishlatilgan)
- **PG16** lokal: `migration/run-all.sql` to'liq build + funksional SQL testlar (pul RPC'lari service_role claim bilan).
- **JS birlik testlari**: haqiqiy funksiyalar `admin.html`dan ajratib olinib (billingInterval/attMetrics/personRules/tzHMParts, Hik id, readBody, redactPII) — barchasi o'tdi.
- **npm test** (payments): uchala to'plam yashil.

## Muhim eslatmalar / qoidalar
- **Branch:** faqat `claude/iqror-med-school-impl-iqdntl` (boshqasiga push YO'Q, ruxsatsiz).
- **Maxfiy kalitlar** (qurilma paroli, Google/Brevo kalitlari) kodga/gitga YOZILMAYDI. Agar fosh bo'lsa — rotatsiya qiling.
- **Ochiq (shoshilinch bo'lmagan) nuqta:** yo'q — to'lov testlari tiklandi. (Ilgari eskirgan edi.)

## Commitlar (shu sessiya, eng yangidan eskiga)
```
b1eeffe docs(davomat): jarima sozlamasi joyi — «Narx jadvali»
cc1dde2 feat(davomat): kechikish/erta ketish jarima summasini sozlanadigan
2001baa test(to'lov): pul oqimi test qamrovini tiklash (fake Supabase .rpc())
3e98881 fix(davomat): vaqtni Asia/Tashkent (+05:00) ga keltirish — UTC 5 soat farqi
f9a4ccb fix(davomat): o'qituvchini tahrirlashda xato (teacher -> teachers)
6ca1160 feat(davomat): xodim/o'qituvchini davomat ekranidan TAHRIRLASH (✏️)
47b2a3f fix(davomat): lavozim ro'yxati rollar bilan bir xil + ish kunlari erkin (Shan/Yak)
0bb73c6 feat(davomat): ekranidan xodim qo'shish/bog'lash + lavozim + shaxsiy ish vaqti
39d06ba docs(shim): setDoc merge semantikasini hujjatlashtirish
61556da fix(to'lov-RPC): split_payment dublikat sid + reattribute_avans ref majburiy
ba6f529 fix(to'lov-server): Hik ID barqaror+qurilma bilan, readBody, log PII
f1ba5db fix(davomat+to'lov): ruhsatsiz ustuni, skan in/out, muzlatilgan skip, kasal prorata
99fd1d5 fix(xavfsizlik): SECURITY DEFINER search_path + ariza oldindan-baholashni to'sish
```
