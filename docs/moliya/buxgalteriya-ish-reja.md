# Moliya bo‘limi: kassa va buxgalteriya hisobini 1C uslubida yuritish — ish rejasi

**Sana:** 2026-11-09 (dushanba). **Holat:** egasi (direktor) va maktab buxgalteri tasdig‘i uchun. **Asos:** namunalar,
kod va qonunchilik bo‘yicha 8 ta o‘rganish; uch yo‘nalishdagi loyiha; uch mustaqil ko‘rik (buxgalteriya, kod, to‘liqlik)
— barcha topilmalar kiritilgan yoki sababi bilan rad etilgan; `KIRIM-CHIQIM-TAHLIL.md`, `JORIY-ETISH-REJA.md` (D1–D9,
muhandislik qoidalari); kod `6446f57` holatida tekshirilgan.

**Qisqacha.** Har bir naqd pul harakati pul qo‘ldan chiqqan yoki kelgan paytda tizim yaratadigan, raqamlangan va
o‘zgarmas hujjatga aylanadi: kassa kirim orderi (ПКО, KO-1) yoki kassa chiqim orderi (РКО, KO-2). Kassirning kunlik
hisoboti (kun boshi, kirim, chiqim, kun oxiri, hujjat raqamlari, kimdan / kimga qancha) qo‘lda yozilmaydi — hujjatlardan
hisoblanadi; kassa kitobi (кассовая книга, KO-4) varaqlari kun yopilganda muzlatiladi. Har xarajat statiyaga (статья)
ega, statiya BHMS 21 hisobvarag‘iga bog‘langan — boshqaruv hisobi, bosh kitob va hisobotlar shundan quriladi. Ish 7
bosqichda (1-bosqich ikki qismga bo‘lingan): **0** — qarorlar, tayyorgarlik, 16-noyabrdan oraliq qoidalar; **1a** —
kassa (MVP): noyabr–dekabrda quriladi, dekabrda sinov stendida qabul sinovi va prod’da bayroq ostida yashirin o‘rnatish,
**rasmiy ishga tushirish — 2027-yil yanvardagi birinchi kassa kuni (rejada 4-yanvar)**, boshlang‘ich qoldiq — 30-dekabr
komissiya sanash dalolatnomasi (egasi qarori, 2026-11-16); **1b** — yanvarda qo‘shimchalar; **2** — statiyalar hamma joyda, avans hisobotlari, oy
qulfi (fevral); **3** — bank va yo‘ldagi pul (mart); **4** — 2027-01-01 dan bosh kitob (aprel); **5** — hisobotlar
(may–iyun); **6** — muvofiqlik kengaytmalari. Ishga tushirish 6 ta darvozaga bog‘langan (§5); biri bajarilmasa sana
fevralning birinchi kassa kuniga suriladi, qamrov qisqarmaydi. Dizayn ishlari to‘xtatilgan: faqat mavjud komponentlar,
v1 va v2 ko‘rinishlarida (2026-11-24 dan — faqat yangi dizayn, v2: eski dizayn olib tashlandi). Jami mehnat ≈ 161 dasturchi-kun.

### Egasi uchun qisqa ko‘rinish
| Bosqich | Qachon | Nima o‘zgaradi |
|---|---|---|
| 0 — Qarorlar va tayyorgarlik | 9–28-noyabr | 14-noyabr — qarorlar yig‘ilishi; 16-noyabrdan dasturdagi o‘zgarishlarsiz «oraliq qoidalar» (§8.3: bankka topshirish xarajat emas, har kech pul sanaladi, kun boshi qo‘lda tuzatilmaydi…); tizimdagi ortiqcha huquqlar va pul yozishdagi kamchiliklar tuzatiladi |
| 1a — Kassa (asosiy qism) | quriladi 16-noyabr – 26-dekabr; rasmiy boshlanish — 2027-yil 4-yanvar | «Kassa» bo‘limi: har kirim va chiqim tizim raqamlagan order (KO-1 patta bilan, KO-2); kun boshi kechagi qoldiqdan avtomatik; chiqim to‘lovdan oldin tasdiqlanadi; kechqurun sanash va kunni yopish; KO-4 kassa kitobi chop etiladi; «kimdan / kimga qancha» kunlik hisoboti; direktorga Telegramda kunlik kassa |
| 1b — Qo‘shimchalar | 4–23-yanvar | ≤ 5 ish kunlik parallel yuritish, keyin Excel kunlik varag‘i to‘xtaydi; buxgalter roli; KO-3 jurnali; Excel’ga eksport; eslatmalar |
| 2 — Statiyalar hamma joyda | fevral | bankdan to‘langan xarajatlar ham statiya va kontragent bilan; zavxoz avans hisoboti; oyni qulflash |
| 3 — Bank va onlayn to‘lovlar | mart | bank ko‘chirmasini yuklash; Click, Uzum va terminal komissiyalari avtomatik |
| 4 — Bosh kitob (provodkalar) | aprel | 2027-yil 1-yanvardan provodkalar, aylanma-saldo vedomosti, oy yopish |
| 5 — Hisobotlar | may–iyun | balans (1-shakl), moliyaviy natijalar (2-shakl), pul oqimi, ota-onalar uchun to‘lov ma’lumotnomasi |
| 6 — Muvofiqlik | iyundan (kerak bo‘lsa oldinroq) | fiskal chek integratsiyasi, elektron imzo (ERI), maosh soliqlari moduli |

**Hozir egasidan kerak (2026-11-10 holati; qarorlar dasturchiga topshirilgan, fiskal kassa va buxgalter — bor):**
(1) 0-bosqich tuzatmalarini jonli tizimga o‘rnatish (`migration/deploy/README.md`, «To‘liq deploy»); (2) sinov stendini
o‘rnatish (`sinov/README.md`; kassa bilan — `update.sh --dev`) — qabul sinovi va o‘qitish shu yerda; (3) buxgalter
21-noyabrgacha hisob qismini (hisobvaraqlar, statiyalar, operatsiyalar — §4.2–4.6), `docs/moliya/shakllar.md` va buyruq
namunalarini ko‘rib chiqadi; (4) bank bilan kassa limiti bormi — javob; (5) 12-dekabrgacha: buyruqlar imzolanadi va
fiskal kassa bo‘yicha yozma tasdiq (G1, G5); (6) 14–26-dekabr: har rol stendda qabul sinovini o‘tkazib imzolaydi (G4).
Ishga tushirish tartibi va tekshiruv ro‘yxatlari — `docs/moliya/ishga-tushirish.md`. **2026-11-16:** egasi ishga tushirish
savollariga javob berdi (§5, 0-bosqich, «Egasi javoblari — 2026-11-16»); buxgalter savollari — `docs/moliya/shakllar.md`, Sh-8.

**Belgilar.** `F<bosqich>.<n>` — vazifa; `FD-nn` — qaror; `IN-` / `EX-` / `OP-` — statiya (daromad / foyda-zararga
kiradigan xarajat / kirmaydigan operatsiya); `PR` — provodka qoidasi; `MC` — oy yopish qadami; `RP` — hisobot; `CT` —
nazorat; `RF` — huquq tuzatmasi; `RK` — xavf; `CL` — qonunchilik bandi; `G1…G6` — darvoza. **[BUX]** — buxgalter
tasdiqlaydigan hisob siyosati tanlovi; tavsiya doim yozilgan; egasi F0.1 da «[BUX] tavsiyalarini vaqtincha qabul
qilaman» deydi, buxgalter kassa qismini 21-noyabrgacha tasdiqlaydi; dastur tavsiyalar bo‘yicha quriladi, imzolarni faqat
rasmiy ishga tushirish kutadi. **Hajm:** S < 1 kun, M 1–3 kun, L > 3 kun (bitta dasturchi, testlar bilan); «kun» —
taxminiy mehnat. **Ommaviy repozitoriy:** ism, telefon, ID, kontragent va maktab summalari yo‘q (faqat sonlar, foizlar,
qonuniy stavkalar, sintetik qiymatlar); rekvizit va chegaralar RLS li sozlama jadvallarida; hisob siyosati to‘plami va
**yopiq ilova** (namunalardagi aniq qatorlar, summalar, huquqiy baho talab qiladigan topilmalar) repozitoriyga
kiritilmaydi. Har commit oldidan: shaxsiy ma’lumot, summa va maktab haqida huquqiy xavf yoki jarima bayonoti yo‘q.

---

## 1. Maqsad va qamrov

**1.1 Maqsad.** (1) Har pul harakati — raqamlangan, o‘zgarmas boshlang‘ich hujjat: kim, qancha, asos, statiya,
korrespondent hisobvaraq. (2) Kunlik kassa hisoboti hujjatlardan hisoblanadi; qo‘lda yozilgan qoldiq yo‘q. (3) Har
xarajat statiya orqali BHMS 21 hisobvarag‘iga bog‘langan.

**1.2 «1C kabi» bu yerda nimani anglatadi**
| «1С:Бухгалтерия 8 для Узбекистана» | Bu tizimda | Bosqich |
|---|---|---|
| Operatsiya turi hisobvaraq va statiyani to‘ldiradigan ПКО/РКО | Operatsiyalar katalogi (§4.5): Dt/Kt operatsiyadan, kassir statiya va tomonni tanlaydi | 1a |
| KO-4 kassa kitobi, varaqlar 1-yanvardan, 2 nusxa; orderlar jurnali va raqamlash nazorati | Hujjatlardan quriladigan, yopishda muzlatiladigan KO-4; uzluksiz server raqamlari; KO-3 | 1a / 1b |
| Qaydnoma doirasida maosh; to‘lovni hisob-kitob va avansga ajratish | Tasdiqlangan vedomost bilan cheklangan har kishilik KO-2; KO-1 da Kt 4010 + 6310 | 1a |
| Hisobdor shaxslar va avans hisoboti (АО-1); bank-mijoz | 4230 (1a), avans hisoboti (2); ko‘chirma importi va 5710 (3) | 1a–3 |
| Taqiqlash sanasi; oy yopish yordamchisi; ОСВ, kartochka, tahlil | Kun qulfi va 31.12 surati (1a), barcha pul jadvallari uchun oy qulfi (2); MC-1…MC-13 va hisobotlar (4) | 1a–4 |
| Reglamentlangan hisobotlar | 1- va 2-shakl (kichik korxona bo‘lmasa 3-, 4-shakl ham, FD-45) qoralamalari | 5 |

Qamrovga kirmaydi: 1C litsenziyasi yoki integratsiyasi, soliq hisobotlari, tovar bo‘yicha ombor, valyuta kassasi, bir
nechta kassa.

**1.3 Qamrov.** Ichida: 5010 kassa; barcha pul harakatlarida statiya; hisobdor shaxslar; bank va 5710; 2027-01-01 dan
boshqaruv bosh kitobi; hisobot qoralamalari; qaror qilingan muvofiqlik kengaytmalari. Tashqarida: soliqlarni hisoblash va
topshirish (buxgalter; tizim faqat hisob yozuvlarini beradi), sentyabr–oktyabr importi (2026-10-26 qarori), vizual qayta
dizayn, asosiy vositalar va yetkazib beruvchi hisob-fakturalari modullari (buxgalter jurnallari bilan).

**1.4 Buxgalterning roli.** Hisob siyosati to‘plamini (hisobvaraqlar, statiyalar, provodka qoidalari, shakllar,
raqamlash, imzo ro‘yxatlari, hujjatlar aylanishi grafigi) tasdiqlaydi; 2-ro‘yxat bo‘yicha imzolaydi va kunlarni
tekshiradi (yoki moliya menejeriga topshiradi); avans hisobotlari, qo‘lda jurnallar, boshlang‘ich qoldiq va oy yopishni
o‘tkazadi; A rejimda statutor registrlarni yuritadi (oylik eksport bilan); har bosqichning qabul sinovchisi.

---

## 2. Namunalar tahlili (topilgan muammolar va ularning yechimi)
Namunalar: kassir va buxgalter ish kitobi (9 varaq), «Financial Tracker» (ikki nusxa, mazmuni bir xil, 26 varaq), KO-1
shabloni va KO-4 sahifasi fotosuratlari. Faqat sonlar va foizlar; huquqiy baho talab qiladigan topilmalar va aniq
qatorlar — yopiq ilovada. Tuzilmalar — B-ilovada.

| № | Topilma | Yechim | Qayerda |
|---|---|---|---|
| S1 | Kunlik varaqda kuniga bitta qator, hujjat tafsiloti yo‘q; jamlar qo‘lda yoki «=a+b» bilan | Jamlar faqat o‘tkazilgan hujjatlardan | F1.9, RP-02 |
| S2 | Kun boshi qoldig‘i 3 marta hujjatsiz tuzatilgan; bir kirim 3 kun zanjirdan tashqarida | Kun boshi = kecha kun oxiri; farq faqat dalolatnoma orqali | CT-02 |
| S3 | Kunlik chiqim jamlari va xarajat reyestri ayrim kunlarda mos emas | Naqd chiqim faqat KO-2; KO-4 faqat KO-1/KO-2 dan | F1.4 |
| S4 | Bankdan olingan naqd kirim deb hisoblangan (oktyabr naqd kirimining 34,5 %, noyabr 51,4 %); bankka topshirish 2 marta xarajat deb yozilgan | `in_bank` / `out_bank` ichki o‘tkazma (5110 / 5710); daromad ham, xarajat ham emas | §4.5 |
| S5 | Sentyabr chiqimlarining 72 % raqamsiz; oktyabr Р/О da 7 takror, 10 bo‘shliq; П/О da 23 tadan 1 takror, 1 bo‘shliq; noyabrda raqam sakrashi | Server beradigan, tur va yil bo‘yicha uzluksiz seriyalar; bo‘shliq tekshiruvi | F1.3 |
| S6 | Imzo yo‘q; tasdiq matn ustunida, bitta rol 82–97 % qatorni tasdiqlagan, summaga bog‘liq emas | Ikki imzo ro‘yxati; to‘lovdan oldin 2-ro‘yxat tasdig‘i; T1; tekshiruvchi ≠ o‘tkazuvchi | F1.10 |
| S7 | Zavxozga xarid puli berilganda xarajat (oktyabr oziq-ovqatining 98 %), qaytim kirim; hisobdor varag‘i oktyabr boshida to‘xtagan | 4230 bo‘nak, qaytim KO-1, avans hisoboti, muddat nazorati | F1.4, F2.6 |
| S8 | «Oylik»da avans, hisob-kitob, ta’til puli va boshqa xarajatlar aralash; xodim bo‘yicha yo‘q; o‘zaro hisob naqd deb yozilgan | Faqat tasdiqlangan vedomostdan har kishilik to‘lov; 4210; o‘zaro hisob dalolatnomasi; KO-2 da maosh statiyasi taqiqlangan | F1.5 |
| S9 | Qaytarish «Boshqa» xarajat (biri ikki marta); «Boshqa»ning 43,2 % xarajat emas | Qaytarish = tasdiqlangan qaytarishga KO-2 (6310/4010); «Boshqa» izohli, ≤ 2 % | F1.6 |
| S10 | Ekvayring komissiyasi yozilmagan (Click/Uzum 1 %, terminal 0,2 % yoki 1 %); varaq hammasiga 1 %; kanal ustunlari to‘liq emas | 1a da kanal bloki; 3-bosqichda komissiya bilan 5710 | F3.4 |
| S11 | Ikki kirim kitobi ≈ 10 % farq; summalar matn; havolalar qator o‘rni bo‘yicha (6 tasi boshqa o‘quvchiga); yopilgan oy keyin tahrirlangan (+5,2 %) | Yagona manba — hujjatlar; 31.12 surati; oy qulfi | F1.16, F2.8 |
| S12 | Hisob kodlari yo‘q; fotoda «51.10» (= 5110) va rasmiy bo‘lmagan «40.11» (4010 guruhi) | BHMS 21 to‘rt xonali kod + analitika | FD-09 |
| S13 | KO-1 da joy, lavozim, F.I.Sh., bosh buxgalter va kassir qatorlari yo‘q, imlo xatolari; KO-4 da hujjat raqami bo‘sh, sana va varaq qo‘lda, 1 nusxa | Barcha rekvizitlar sozlamadan, server sanasi, muzlatilgan varaqlar, 2 nusxa | F1.14 |
| S14 | Kunlik sanash dalolatnomasi yo‘q; ortiqcha faqat izohda; bir kunning kassa hisoboti yo‘q | Majburiy kechki sanash; farq shu kun hujjatlashtiriladi | F1.9 |
| S15 | Izoh va kvitansiyalarda shaxsiy ma’lumot; mahalliy Excel fayllari | Ma’lumot faqat tizimda, RLS; cheklangan eksport | FD-28 |
| S16 | Tracker dekabr–iyun shablonlari noyabr xatolarini takrorlaydi; «Sof foyda» = kirim − barcha chiqim (o‘tkazmalar, qaytarish, avans bilan) | Sheet yangi oylarga ishlatilmaydi; natija faqat foyda-zarar statiyalaridan | FD-27 |

---

## 3. Hozirgi tizim — nima bor, nima yetishmaydi

**3.1 Qayta ishlatiladi**
| Komponent | Joyi | Nima uchun |
|---|---|---|
| Qo‘lda to‘lov shakli, outbox, takrorga qarshi himoya | admin.html:11784-11910, 11678-11716 | O‘quv to‘lovi KO-1 old qismi |
| `apply_payment` (atomar, idempotent, eng eski fakturadan, `credit_ledger`) | audit-7.sql:28-121 | KO-1 ortidagi hisob-kitob |
| Advisory lock, idempotentlik, `set_config(...,true)` bayrog‘i | audit-7.sql:62-89; refund-rpc.sql:47-71; invoice-guards.sql:152-166 | Kassa RPC namunasi |
| Maosh tasdig‘i, to‘lov chegarasi, kiritmalar qulfi | payroll-approval.sql:126-312 | Kun yopish namunasi; maosh KO-2 chegarasi |
| `APPROVAL_QUEUES`; `printHTML`; SheetJS; `downloadCSV` | admin.html:1434-1438; 2998-3004; 21; 2130-2139 | Navbatlar, chop etish, XLSX |
| `tkDay` / `payDay` / `isCashPay` / `CASH_PAY_ST`; `PROV_LBL` | admin.html:904-921; 896 | Serverda yagona kirim ta’rifi; kanal nomlari |
| RPC orqali ishlaydigan RLS jadvali; QR | `issued_documents` public-close.sql:126-147 | Yangi jadvallar shakli; patta QR |
| `chlog_attach`; `app.tashkent_now()`; `app.has_role()`; `payeeRef` | change-log.sql; attendance-sync.sql:45; reports-roles.sql:65; id-guards.sql:365-366 | Audit, server sanasi, aniq rol, «Кимга» |
| `students_billing`; test va deploy vositalari; `_setClient` | admin.html:2104-2106; test-audit-fixes.sql, predeploy-checks.sql, verify-db.sh; sb/_core.js:8 | Kassada tanlash; testlar; UI soxta mijoz bilan sinov |
| 21 xarajat toifasi; `payroll_lines` | admin.html:9086; payroll-approval.sql | Statiya xaritasi; maosh taqsimoti |

**3.2 Yetishmaydi**
| № | Kamchilik | Dalil |
|---|---|---|
| G1 | Kassa hujjati, raqamlash, KO-3 yo‘q | o‘rganishlar (code-ui, code-db) |
| G2 | Kun boshi/oxiri, sanash, kun qulfi yo‘q; qo‘lda to‘lov 31 kun orqaga; boshqa sanalar erkin | admin.html:11804, 11833-11836, 910-912, 9306, 8890, 9432 |
| G3 | «Jami tushgan» barcha usullarni qo‘shadi; chiqimlarda usul yo‘q | admin.html:11240-11244 |
| G4 | Chiqim 4 jadvalda; oy 1-kuni sanali `payroll__YYYY-MM` hisoblash qatori xarajatlar orasida | admin.html:9350-9420 |
| G5 | Mijoz soati va mijoz yuboradigan «kim» maydonlari | sb/firebase-firestore.js:24, 38-40; admin.html:9074, 11958 |
| G6 | Qo‘lda to‘lov 3 ta alohida so‘rov (yetim «pending») | admin.html:11695-11703 |
| G7 | Qaytarish asl qatorni o‘zgartiradi va tasdiq paytida balansni darhol o‘zgartiradi | refund-rpc.sql:72-84, 125; admin.html:11216-11219 |
| G8 | Statiya va bosh kitob yo‘q; `expenses` — sana, oy, toifa, summa, izoh | expenses-setup.sql:14-23 |
| G9 | Chop etishda raqam, so‘z bilan summa, rekvizit, imzo yo‘q; termal «TO‘LOV CHEKI» to‘lovchiga beriladi | admin.html:12014-12045 |
| G10 | Ortiqcha huquqlar (kassir xarajat/avans yozadi, `add_credit` va `apply_payment` chaqiradi; HR tasdiqlaydi va to‘laydi; g‘aznachi bazada to‘liq moliya; marketing xarajatlarni o‘qiydi; `credit_ledger` o‘chiriladi) | cashier-role.sql:33-37; audit-3.sql:66-93; add-credit.sql:36-42; audit-7.sql:46-49, 121; admin.html:1460, 1411; reports-roles.sql:106-109; credit-ledger.sql:34 |
| G11 | `director_daily` bo‘lingan to‘lov bolalari va `reattr` ni ham sanaydi | telegram.sql:445-458 va admin.html:904-907 |
| G12 | Click/Uzum `createdAt` — yakunlanish emas, tayyorlanish vaqti | payments/index.cjs:323-325, 493-495 |
| G13 | FK yo‘q, summa masshtabsiz, sana matn; `payments` da faqat PK | schema.sql:158-176 |
| G14 | verify-db trigger, cheklov, indeksni solishtirmaydi | verify-db.sh:22-47 |
| G15 | Outbox server tasdig‘idan oldin chek chiqaradi; xarajatni qayta yuborish takrorlaydi | admin.html:11870-11910, 9333 |
| G16 | Fiskal chek integratsiyasi yo‘q | payments/index.cjs sarlavhasi |
| G17 | Maosh darvozasi `payrollApprovalFrom` bo‘sh bo‘lsa o‘chiq; takroriy maosh ID «HR’ga yuborish»ni bloklaydi | payroll-approval.sql:23, 248-256; `SESSIYA-ISHLARI.md`:1218-1219 |
| G18 | `apply_payment` avansni to‘lov bilan birlashtiradi va faqat `{ok, credit, sid}` qaytaradi; bekor qilish tavsiya bonusini bekor qiladi; «to‘lov qabul qilindi» xabari bekor qilingandan keyin ham ketadi | audit-7.sql:80, 119; discount-approval.sql:402-421; telegram.sql:352-368; sms-worker.cjs:363-388 |

**3.3 Platforma cheklovlari**
1. Deploy 88 faylli zanjirni bitta tranzaksiyada qo‘llaydi; yangi fayllar `telegram.sql` va `rls-initplan.sql` orasiga
   (run-all.sql:117-119) `\if :{?iqror_chain}` himoyasi bilan.
2. supabase-grants.sql (zanjirda 32-o‘rin) barcha joriy va kelajakdagi jadvallarga anon/authenticated DML beradi va
   `app.*` ga EXECUTE ni qayta beradi: har yangi jadval o‘z faylida RLS + revoke; ichki yozuvchi yordamchilar EXECUTE ni
   o‘z faylida qaytarib oladi.
3. `postgres` superuser emas: funksiya darajasidagi GUC `SET` xato (2887f4d; 2026-12-14 sinov stendida yana — `fin-class.sql`,
   `fin-guard.sql`) — bayroqlar `set_config(...,true)` yoki ijro roli bo‘yicha (`fin-guard.sql`, reliz 57); FORCE RLS yo‘q.
   Sinov: `migration/test-chain-nosuper.sh` — butun zanjir superuser bo‘lmagan rol bilan (statik tekshiruv: funksiyada maxsus
   parametr bandi yo‘q).
4. Qulflar: `apply_payment` avval `applied_payments` posbonini yozadi, keyin `iqror_pay:<sid>` va qator qulflari
   (audit-7.sql:63-75); `assign_payment` / `split_payment` avval payments qatorini qulflaydi (invoice-guards.sql:222-236;
   split-payment.sql:49, 84). Webhook’lar service_role (`app.is_system()`).
5. Yangi argumentsiz rol yordamchilari `v_fns` ga (rls-initplan.sql:64-66).
6. Imzo yangi faylda o‘zgarsa overload paydo bo‘ladi (reattribute-avans.sql:25-27): `refund_invoice`, `apply_payment`,
   `director_daily`, `student_id_high_water`, `students_billing` o‘z faylida tahrirlanadi.
7. `CREATE OR REPLACE` `proconfig` ni tozalaydi — har yangi SECURITY DEFINER `search_path` ni o‘zi belgilaydi; deploy
   paytida `change_log` yozmaydi (change-log.sql:64) — backfill’lar deploy’dan keyin jurnalga yoziladigan RPC bilan.
8. Shim `id` bo‘yicha upsert qiladi (sb/firebase-firestore.js:139) — yangi jadvallarda `id`; admin.html 12 054 qator;
   deploy.sh `assets/**` ni ko‘chiradi; sw.js `.js` ni avval tarmoqdan oladi; verify-db prod serverida vaqtinchalik baza
   yaratadi (verify-db.sh:68-71), jonli bazaga yozmaydi.

---

## 4. Maqsadli model

### 4.0 Asosiy tanlovlar (ziddiyatlar va ko‘rik topilmalari bo‘yicha)
1. **Ishga tushirish — yanvardagi birinchi kassa kuni** (0 + 1a ≈ 64 dasturchi-kun 14-dekabrgacha sig‘maydi; yil boshidan
   raqamlar 1 dan; yil yakuni sanashi — 30-dekabr kechqurun, egasi qarori 2026-11-16 — 5010 va bosh kitob qoldig‘ini bir yo‘la
   tasdiqlaydi). Zaxira — 1-fevral (FD-01).
2. **KO-2 to‘lovdan oldin 2-ro‘yxat tasdig‘i** (Buxgalteriya hisobi to‘g‘risidagi qonun, 13-modda); > T1 — direktor ham;
   moliya menejeri 1-ro‘yxatga kirmaydi; T1 va L1 ni faqat direktor o‘zgartiradi.
3. **Fiskal chek — darvoza (G1)**: naqd KO-1 da fiskal chek raqami majburiy; termal patta yo‘q; to‘lovchiga QR kodli termal chek — «Fiskal chek emas» yozuvi bilan (**2026-12-27 — egasi**; ilgari berilmasdi);
   oflaynda tizim varaqasi yo‘q (VM 943-qaror, 1-ilova, 4, 30, 31, 33-band; SK 221-modda).
4. **Sanash farqi o‘sha kun sanasi bilan** tizim hujjatiga aylanadi (kamomad Dt 5910, ortiqcha Kt 9390); qarorni
   direktor qiladi (5910 → 4730 yoki 9430) — BHMS 19, 69, 70, 72-band.
5. **O‘quv to‘lovi KO-1:** Kt 4010 — boshlangan davr fakturasiga, Kt 6310 — ortiqcha va kelgusi oy fakturasiga, avansdan
   qoplangan qism — naqdsiz Dt 6310 Kt 4010; `apply_payment` 1a da o‘zgarmaydi.
6. **Kassa qulfi:** har pul hujjati, bekor qilish va yopish kassa bo‘yicha eksklyuziv qulf ostida (manfiy qoldiq yo‘q).
7. **Oflayn / kech kiritish:** hujjat o‘z kuniga (ochiq bo‘lsa), aks holda joriy ochiq kunga sanashdagi «hali
   o‘tkazilmagan» qatori bilan; qog‘oz «Q» — faqat direktor ruxsati bilan.
8. **Qaytarish:** tasdiq (direktor, usul) va to‘lov (kassir, KO-2) ajratilgan; balans KO-2 sanasida.
9. **Bekor qilish:** o‘quv to‘lovi — rolsiz yadro funksiya, faqat keyin pul harakati bo‘lmasa, xabarnoma bekor qilinadi;
   maosh/avans/xarajat — eski qator `sourceSnapshot` ga ko‘chadi.
10. **Buxgalteriya tuzatishlari [BUX]:** soliq kassadan to‘lanmaydi (SK 74-modda); forma — qayta sotish 2910/9020/9120;
    oziq-ovqat 1010 orqali; SK 483-modda imtiyozi — 8840; maosh hisoblash maosh oyi oxiri sanasi bilan; rahbar/ta’sischiga
    berilgan pul 4290 (xodim) / 4890 (ta’sischi).
11. **UI:** alohida, kerak bo‘lganda yuklanadigan `assets/js/fin-*.js`; tasdiq navbatlari admin.html da oldindan
    ro‘yxatga olinadi; yangi CSS yo‘q.
12. **Qurilmaydi (so‘rov bo‘lsa):** yetkazib beruvchi hisob-fakturalari, asosiy vositalar reyestri, byudjet-fakt,
    valyuta kassasi, bir nechta kassa; narxlarni sanaga bog‘lash shart emas (faktura tarkibi saqlanadi, F2.7).

### 4.1 Arxitektura: hujjat → provodka → registr → hisobot
Hujjatlar (KO-1, KO-2, sanash va topshirish-qabul dalolatnomalari, o‘zaro hisob, boshlang‘ich qoldiq, avans hisoboti,
bank satri, qo‘lda jurnal) → har hujjatda saqlanadigan Dt/Kt qatorlari (1a), bosh kitob yozuvlari (4) → registrlar (KO-4,
KO-3, hisobdorlar, o‘quvchi hisob-kitoblari, bank, bosh kitob) → hisobotlar (kunlik hisobot, statiya matritsasi,
Telegram, OSV, 1/2-shakl, pul oqimi). Qoidalar: (1) yagona manba — hujjatlar; (2) raqam, sana va vaqtni server beradi
(`app.fin_today()`); (3) o‘tkazilgan hujjat tahrirlanmaydi — bekor qilish, qayta ochish yoki storno (Nizom 143, 25-band);
(4) KO-4 da faqat 5010; (5) ichki o‘tkazma daromad ham, xarajat ham emas; (6) har KO-2 qatorida statiya, hisobvaraq
o‘tkazishda tasdiqlangan xaritadan yoziladi va keyin o‘zgarmaydi; (7) kassir bajaradi, 2-ro‘yxat tasdiqlaydi va
tekshiradi, direktor katta summaga ruxsat beradi, farq bo‘yicha qaror qiladi va qayta ochadi.

### 4.2 Ishchi hisobvaraqlar rejasi (BHMS 21, 2025; 191-buyruq, ro‘yxat 3593 / 3593-1) [BUX, FD-09]
Turlar: А aktiv, П passiv, КА kontraktiv, Т tranzit (9050 ham — daromadni kamaytiradi), БТ balansdan tashqari; (*) —
namunalarda yo‘q, ixtiyoriy. Ruscha nomlar `gl_accounts.nameRu` da.

| Kod | T | Rasmiy nomi | Ishlatilishi | Anal. |
|---|---|---|---|---|
| 0130 / 0140 / 0150 / 0160* / 0190 | А | Mashina va asbob-uskunalar / Mebel va ofis jihozlari / Kompyuter jihozlari va hisoblash texnikasi / Transport vositalari / Boshqa asosiy vositalar | asosiy vositalar (buxgalter reyestri) | FA |
| 0230–0290 / 0530 | КА | …eskirishi / Dasturiy ta’minotning amortizatsiyasi | qo‘lda jurnal | FA |
| 0430* | А | Dasturiy ta’minot | doimiy litsenziya | FA |
| 0820 / 0830* / 0870 | А | Asosiy vositalarni xarid qilish / Nomoddiy aktivlarni xarid qilish / Operativ ijaraga olingan asosiy vositalarga kapital qo‘yilmalar | kapital qo‘yilma; ijaradagi bino (0870 da qoladi [BUX]) | C |
| 1010 / 1050* / 1080 / 1090 | А | Xom ashyo va materiallar / Qurilish materiallari / Inventar va xo‘jalik jihozlari / Boshqa materiallar | oziq-ovqat zaxirasi, kitob, idish, sarf | A |
| 2010 / 2910* | А | Asosiy ishlab chiqarish / Ombordagi tovarlar | xizmat tannarxi (→ 9130) / sotish uchun forma | A, DEP |
| 3110 / 3120 / 3190 | А | Oldindan to‘langan operativ ijara haqi / …xizmat haqi / Boshqa kelgusi davr xarajatlari | oldindan to‘lov (MC-4) | C |
| **4010** | А | Xaridorlar va buyurtmachilardan olinadigan to‘lovlar | o‘quv haqi («40.11» → 4010 + to‘lovchi turi) | S, M, P |
| 4210 / 4220* / **4230** / 4290 | А | Ish haqi bo‘yicha / Xizmat safarlariga / Umumxo‘jalik xarajatlari uchun / Xodimlarga berilgan boshqa bo‘naklar | avans; safar; zavxoz, oshpaz, karta; xodim-rahbarga berilgan | E |
| 4310 / 4330 | А | TMZ uchun mol yetkazib beruvchilarga / Boshqa berilgan bo‘naklar | oldindan to‘lov | C |
| 4410 / 4520 | А | Byudjetga / Davlat maqsadli jamg‘armalariga bo‘nak to‘lovlari | ortiqcha soliq (qayta tasnif) | TX |
| 4610* / 4720* / 4730 / 4790 / 4890 / 4910 | А / КА | Ta’sischilarning ustav kapitali ulushlari bo‘yicha qarzi / Berilgan qarzlar bo‘yicha xodimlar qarzi / Moddiy zararni qoplash bo‘yicha xodimlar qarzi / Xodimlarning boshqa qarzlari / Boshqa debitorlik qarzlar / Shubhali qarzlar rezervi | ta’sischi; xodim qarzi, tasdiqlangan kamomad; ta’sischiga berilgan pul (4890); rezerv | C, E, S |
| **5010** / 5020* / 5210* | А | Milliy valyutadagi pul mablag‘lari / Chet el valyutasidagi pul mablag‘lari / Mamlakat ichidagi chet el valyutasi hisobvaraqlari | **kassa (KO-4 ning yagona hisobvarag‘i)**; valyuta — faqat zarur bo‘lsa | K, B |
| **5110** / 5530 | А | Hisob-kitob hisobvarag‘i / Boshqa maxsus hisobvaraqlar | bank; korporativ karta (FD-35) | B |
| **5710** | А | Yo‘ldagi pul mablag‘ (o‘tkazma)lari | POS, Click, Uzum, Payme, QR; bankka topshirilgan naqd | CH |
| 5910 | А | Kamomadlar va qiymatliklarning buzilishidan yo‘qotishlar | qarori kutilayotgan kamomad | E |
| 6010 / **6310** / 6390 | П | Mol yetkazib beruvchilar va pudratchilarga to‘lovlar / Xaridorlar va buyurtmachilardan olingan bo‘naklar / Boshqa olingan bo‘naklar | yetkazib beruvchi; o‘quvchi avansi; aniqlanmagan kirim | C, S, P |
| 6410 / 6520 / 6610* | П | Byudjetga to‘lovlar bo‘yicha qarzlar / Davlat maqsadli jamg‘armalariga to‘lovlar / To‘lanadigan dividendlar | JShDS va soliqlar; ijtimoiy soliq, INPS; dividend | TX, C |
| **6710** / 6720 | П | Ish haqi bo‘yicha xodimlar bilan hisob-kitoblar / Deponentlangan ish haqi | ish haqi | E |
| 6810* / 6820 / 7820* | П | Qisqa muddatli kreditlar / Qisqa muddatli qarzlar / Uzoq muddatli qarzlar | qarzlar | C |
| 6910 / 6970 / 6990 | П | To‘lanadigan operativ ijara / Hisobdor shaxslarga bo‘lgan qarzlar / Boshqa majburiyatlar | ijara; ortiqcha sarf; ushlanma, agentlik tushumi | C, E |
| 8330 / 8530 / 8710 / 8720 / 8840 / 8910* | П | Pay va ulushlar / Tekinga olingan mulk / Hisobot davrining taqsimlanmagan foydasi / Jamg‘arilgan foyda / Maqsadli foydalaniladigan soliq imtiyozlari / Kelgusi xarajatlar va to‘lovlar rezervlari | ustav; 8840 → 8530; natija; SK 483-modda maqsadli mablag‘i (FD-40); ta’til rezervi (FD-46) | — |
| 9020* / 9120* / **9030** / **9050** / 9130 | Т | Tovarlarni sotishdan daromadlar / Sotilgan tovarlarning tannarxi / Ishlar bajarish va xizmatlar ko‘rsatishdan daromadlar / Xaridorlar va buyurtmachilarga berilgan chegirmalar / Bajarilgan ish va ko‘rsatilgan xizmatlarning tannarxi | forma; o‘quv haqi; chegirma va grant; tannarx | SV, M, DT |
| 9220* / 9330* / 9360 / 9380* / 9390 | Т | Boshqa aktivlarning chiqib ketishi / Undirilgan jarima, penya va ustamalar / Kreditor va deponent qarzlarni hisobdan chiqarishdan daromadlar / Qaytarilmaydigan moliyaviy yordam / Boshqa operatsion daromadlar | boshqa daromad, kassa ortiqchasi | A |
| **9410 / 9420 / 9430** | Т | Sotish xarajatlari / Ma’muriy xarajatlar / Boshqa operatsion xarajatlar | davr xarajatlari, bank va ekvayring komissiyasi | A |
| 9530* / 9540* / 9610* / 9620* / 9690 / 9810* / 9820* | Т | Foiz daromadlari / Kurs farqidan daromad / Foiz xarajatlari / Kurs farqidan zarar / Moliyaviy faoliyat bo‘yicha boshqa xarajatlar / Foyda solig‘i bo‘yicha xarajatlar / Foydadan boshqa soliq xarajatlari | moliyaviy; 9810/9820 — faqat 8840 tartibida | TX |
| 9910 / 0000 | Т / texnik | Yakuniy moliyaviy natija / (BHMS 21 da yo‘q) | oy oxirida 8710 ga; boshlang‘ich qoldiq texnik hisobi (0 bo‘lishi shart) | — |
| 001 / 006 / 007 / 014 | БТ | Operativ ijaraga olingan asosiy vositalar / Qat’iy hisobdagi blankalar / Hisobdan chiqarilgan to‘lovga qobiliyatsiz debitorlar qarzi / Foydalanishdagi inventar | ijaradagi bino; «Q» va kvitansiya daftarlari; hisobdan chiqarilgan qarz; inventar | — |

013 faqat maqsadli ishlatish talab qilinmaydigan imtiyozlar uchun (BHMS 21, 450-band) — maktab imtiyoziga emas.

### 4.3 Analitika
S o‘quvchi (kanonik `studentId`); P to‘lovchi turi (ota-ona / tashkilot / boshqa); E xodim (`payeeRef`); C kontragent
(`fin_counterparties`); K / B kassa / bank hisobi; CH kanal (pos, click, uzum, payme, qr, cash_in_transit); SV / M xizmat
va oy; DT chegirma turi (aka-uka, xodim farzandi, monitoring 20/100, grant, tavsiya, kontrakt — F2.7); A statiya; DEP
xarajat markazi (ta’lim / ma’muriyat / sotish-qabul, `staff.position`); TX soliq turi; FA asosiy vosita.

### 4.4 Statiyalar katalogi — to‘liq jadval [BUX, FD-10]
Qoidalar: bitta katalog — **IN** 7, **EX** 44, **OP** 24 (OP-23 texnik), jami **75**; statiya har KO-1/KO-2, bank, avans
hisoboti qatori va har foyda-zarar provodkasida majburiy; atributlar — tur, bitta standart hisobvaraq (ikki xarajat
markazi kerak bo‘lsa — ikki statiya), 2- va 4-shakl satri, eski toifa, ruxsat etilgan operatsiyalar, tasdiq, faollik;
ikkinchi tomon hujjatdan (KO-2 → Kt 5010, avans hisoboti → Kt 4230, vedomost → Kt 6710). **KO-2 da hech qachon:** EX-01…
EX-06, EX-44, EX-45, EX-47. EX-49 «Boshqa» izoh bilan, oylik qayta tasnif, maqsad ≤ 2 %. CF: O operatsion, I
investitsiya, F moliyaviy, Tax 4-shakl soliq bo‘limi; raqam — 4-shakl satri; «ichki» — pul hisoblari orasida.

| Kod | Nomi | Standart provodka | 2-shakl · CF |
|---|---|---|---|
| IN-01 | Ta’lim xizmati (oylik to‘lov) | hisoblash Dt 4010 Kt 9030; tushum Dt 5010/5110/5710 Kt 4010/6310 | 010 · O·010 |
| IN-02 | Tayyorlov kursi | IN-01 kabi | 010 · O·010 |
| IN-03 | Qo‘shimcha xizmatlar* | Dt 4010/5010 Kt 9030 | 010 · O·010 |
| IN-04 | Forma va boshqa tovarlar sotuvi | Dt 5010 Kt 9020 + Dt 9120 Kt 2910 (agentlik shartnomasi bo‘lsa Kt 6990) | 010 · O·010 |
| IN-05 | Chegirmalar va grantlar | Dt 9050 Kt 4010 (6310) | 010 (−) · — |
| IN-06 | Boshqa operatsion daromad (kassa ortiqchasi, hisobdan chiqarilgan qarz, jarima, beg‘araz yordam) | Kt 9390 / 9360 / 9330 / 9380 | 090 · O·040 |
| IN-07 | Moliyaviy daromad | Kt 9530 / 9540 | 130/150 · F·110; 221 |

| Kod | Nomi | Dt (Kt) | 2-shakl · CF |
|---|---|---|---|
| EX-01 | O‘qituvchilar ish haqi | 2010 (6710) | 020 · O·030 |
| EX-02 | Xizmat ko‘rsatuvchi xodimlar ish haqi | 2010 (6710) | 020 · O·030 |
| EX-03 | Ma’muriy xodimlar ish haqi | 9420 (6710) | 060 · O·030 |
| EX-04 | Qabul va marketing xodimlari ish haqi | 9410 (6710) | 050 · O·030 |
| EX-05 | Bir martalik mukofot, moddiy yordam | 9430 (6710) | 070 · O·030 |
| EX-06 | Ijtimoiy soliq | ish haqi xarajat hisobvarag‘i (6520) | 020/060/050 · Tax·200 |
| EX-07 | Xodimlar ovqati va ish kiyimi (soliq agenti belgisi) | 2010 (4230/5010) | 020 · O·020 |
| EX-08 | Xodim yollash va malaka oshirish | 9430 (6010/4230) | 070 · O·020 |
| EX-10 | Bino ijarasi | 2010 (6910/5110) | 020 · O·020 |
| EX-11 | Elektr energiyasi | 2010 (5110) | 020 · O·020 |
| EX-12 | Gaz va isitish yoqilg‘isi | 2010 (5110/4230) | 020 · O·020 |
| EX-13 | Suv, kanalizatsiya, chiqindi | 2010 (5110/4230) | 020 · O·020 |
| EX-14 | Internet va telefon | 9420 (5110) | 060 · O·020 |
| EX-15 | Joriy ta’mir va texnik xizmat | 2010 (4230/5110) | 020 · O·020 |
| EX-16 | Xo‘jalik va tozalash vositalari | 2010 (4230/5010) | 020 · O·020 |
| EX-17 | Qo‘riqlash va yong‘in xavfsizligi | 2010 (5110) | 020 · O·020 |
| EX-20 | Oziq-ovqat mahsulotlari | xarid 1010 (4230/5010/5110) → oylik chiqim dalolatnomasi 2010 (1010) [FD-31] | 020 · O·020 |
| EX-21 | Oshxona inventari va idishlar | 1080 → 2010 (+014) | 020 · O·020 |
| EX-22 | O‘quvchilar avtobusi (pudratchilar) | 2010 (5110/5010) | 020 · O·020 |
| EX-23 | Taksi, yetkazib berish, yo‘l kira | 9420 (4230/5010) | 060 · O·020 |
| EX-25 | Darsliklar va kitoblar | 1080 → 2010 (+014) | 020 · O·020 |
| EX-26 | O‘quv qurollari va laboratoriya* | 2010 (4230) | 020 · O·020 |
| EX-27 | Autsors o‘qitish (robototexnika va b.) | 2010 (5110) | 020 · O·020 |
| EX-28 | O‘quvchilar tadbirlari va bayramlar | 2010 (4230/5010) | 020 · O·020 |
| EX-29 | Olimpiada, imtihon, sertifikatlash | 2010 (5110/4230) | 020 · O·020 |
| EX-30 | Tibbiy xarajatlar | 2010 (4230) | 020 · O·020 |
| EX-31 | Elektron jurnal va o‘quv platformalari | 2010; oldindan 3120 (5110) | 020 · O·020 |
| EX-32 | Kanselyariya va chop etish | 9420 (4230/5010) | 060 · O·020 |
| EX-33 | Dasturiy ta’minot, xosting, ERI | 9420; oldindan 3120 (5110) | 060 · O·020 |
| EX-34 | Buxgalteriya xizmati (autsors) | 9420 (5110) | 060 · O·020 |
| EX-35 | Yuridik, audit, konsalting | 9430 (5110) | 070 · O·020 |
| EX-36 | Litsenziya, davlat boji, ruxsatnomalar | 9420 (5110; naqd — 4230 orqali) | 060 · Tax·200 |
| EX-37 | Vakillik va yig‘ilishlar | 9420 (4230) | 060 · O·020 |
| EX-38 | Reklama | 9410 (5110/4230) | 050 · O·020 |
| EX-39 | Marketing xizmatlari | 9410 (5110) | 050 · O·020 |
| EX-40 | Bank komissiyasi | 9430 (5110) | 070 · O·040 |
| EX-41 | Ekvayring va to‘lov tizimlari komissiyasi | 9430 (5710[CH]) | 070 · O·040 |
| EX-42 | Homiylik va xayriya | 9430 (5010/5110) | 070 · O·040 |
| EX-43 | Jarima va penyalar | 9430 (6410/6990) | 070 · O·040 |
| EX-44 | Eskirish va amortizatsiya | 2010/9420 (02xx/0530) | 020/060 · — |
| EX-45 | Umidsiz qarz, kamomad, yo‘qotish (soliq agenti belgisi) | 9430 (4910/4010/5910/4730) | 070 · — |
| EX-46 | Moliyaviy xarajatlar | 9610/9620/9690 | 180/200/210 · F·110; 221 |
| EX-47 | Soliq imtiyozi bo‘yicha hisoblangan soliq (8840 ga) | 9430/9810/9820 (6410) | 070/250/260 · — |
| EX-49 | Boshqa xarajatlar (izoh majburiy) | 9430 | 070 · O·040 |

| Kod | Nomi | Provodka | CF |
|---|---|---|---|
| OP-01 | Bankdan naqd olish | Dt 5010 Kt 5110 (+ EX-40 bank tomonida) | ichki |
| OP-02 | Bankka topshirish | Dt 5710 Kt 5010 → Dt 5110 Kt 5710 | ichki |
| OP-03 | Ekvayring / Click / Uzum hisob-kitobi | Dt 5110 + Dt 9430 (EX-41) Kt 5710 | ichki |
| OP-04 | O‘z hisoblari, kassalar, karta o‘rtasida | Dt 5530/5010 Kt 5110/5010 | ichki |
| OP-05 | Valyuta ayirboshlash | Dt 5010/5110 Kt 5020/5210 | ichki |
| OP-06 | Hisobdor shaxsga avans | Dt 4230/4220/4290 Kt 5010/5110/5530 | O·040 |
| OP-07 | Hisobdor bilan hisob-kitob | Dt 5010 Kt 4230; Dt 6970 Kt 5010 | O·040 |
| OP-08 | Ish haqi avansi | Dt 4210 Kt 5010/5110 | O·030 |
| OP-09 | Ish haqi to‘lovi (naqd, karta, deponent) | Dt 6710/6720 Kt 5010/5110 | O·030 |
| OP-10 | Ushlanmalarni o‘tkazish | Dt 6710 Kt 6990 → Dt 6990 Kt 5110 | O·030 |
| OP-11 | Ish haqi ↔ o‘quv to‘lovi o‘zaro hisobi | Dt 6710 Kt 4010/6310 | — |
| OP-12 | JShDS va INPS (faqat bank) | Dt 6410 / 6520 Kt 5110 | O·030 |
| OP-13 | Ijtimoiy soliq (faqat bank) | Dt 6520 Kt 5110 | Tax·200 |
| OP-14 | Boshqa soliqlar; soliq qaytimi (faqat bank) | Dt 6410 Kt 5110; Dt 5110 Kt 6410/4410 | Tax·200 |
| OP-15 | Ota-onaga qaytarish | Dt 6310/4010 Kt 5010/5110/5710 | O·010 (−) |
| OP-16 | Aniqlanmagan tushum va biriktirish | Dt 5010/5110/5710 Kt 6390 → Dt 6390 Kt 4010/6310 | O·010 |
| OP-17 | Yetkazib beruvchilar bilan hisob-kitob | Dt 4310/4330/6010/6910 Kt 5110/5010 | O·020 |
| OP-18 | Asosiy vosita, nomoddiy aktiv, ijaradagi binoga qo‘yilma | Dt 0820/0830/0870 Kt 5010/5110/4230 | I·060/070 |
| OP-19 | So‘mdagi qarz olish / qaytarish | Dt 5010/5110 Kt 6820/6810/7820 (va teskari) | F·150 |
| OP-20 | Ta’sischi: ustav hissasi; dividend | Dt 5110 Kt 4610; Dt 6610 Kt 5110 | F·130/120 |
| OP-21 | Rahbar yoki ta’sischiga berilgan pul | Dt 4290 (xodim) / 4890 (ta’sischi) Kt 5010 | O·040 |
| OP-22 | Xodimlar bilan boshqa hisob-kitob (qarz, zarar, kamomad) | Dt 4720/4730 Kt 5010 va teskari | I·090 / O·040 |
| OP-23 | Boshlang‘ich qoldiq (texnik) | balans hisobvarag‘i ↔ 0000 | — |
| OP-24 | Sotish uchun tovar xaridi | Dt 2910 Kt 6010/5010/4230 | O·020 |

**Moslik — tizimdagi 21 toifa (admin.html:9086):** Maosh → hisoblash EX-01…EX-04, to‘lov OP-09/OP-08 (`payroll__` —
hisoblash, naqd emas); Soliq → OP-12…14; Bank → EX-40 (topshirish — OP-02); Ijara EX-10; Avtobus EX-22; Oziq-ovqat
EX-20; Kommunal EX-11/12/13; Xo‘jalik tovarlari EX-16; Kanselyariya EX-32; Med chiqim EX-30; Kitoblar EX-25; Hayriya
EX-42; Boshqa → bo‘linadi, qoldig‘i EX-49; Ta‘mir EX-15 (bino yaxshilash OP-18); Inventar EX-21/EX-16 yoki OP-18;
Outsource EX-34; Marketing EX-38/39; Qaytarilgan OP-15; Korporativ karta OP-04/OP-06 (toifa olinadi); Dasturiy ta‘minot
EX-33 (EX-31, OP-18); IT-PARK — buxgalter belgilaydi. **Tracker 13 toifasi:** Oylik OP-09/08/11; Kommunal EX-11…14;
Oziq ovqat EX-20 (+EX-07, EX-37); Transport EX-22/23; Akademik EX-25/26/29; Marketing EX-38/39; Outsource EX-34/27/17;
Ta’minot EX-15/16/21; HR EX-08; Administratsiya EX-32/14/37; Soliqlar OP-12…14; Asosiy vosita OP-18; Boshqa — bo‘linadi
(topshirish OP-02, qaytarish OP-15, forma OP-24, qoldig‘i EX-49). Zavxoz maqsadlari va bankdagi 35 ta to‘lov maqsadi
namunasi uchun taklif qoidalari F2.6 va F3.3 da.

### 4.5 Kassa operatsiyalari katalogi [BUX, FD-11]
| Operatsiya | Shakl | Nomi | Dt | Kt | Statiya | Ruxsat / yaratadi | Bosq. |
|---|---|---|---|---|---|---|---|
| `in_tuition` | KO-1 | O‘quv haqi (naqd) | 5010 | 4010 + 6310 | IN-01/02 | «💵 To‘lov» dan avtomatik; fiskal chek № | 1a |
| `in_bank` | KO-1 | Bankdan naqd | 5010 | 5110 | OP-01 | kassir | 1a |
| `in_acc_return` | KO-1 | Hisobdordan qaytim | 5010 | 4230 | OP-07 | kassir; hisobdordagi hisobot qilinmagan qoldiqdan oshmaydi | 1a |
| `in_staff_return` | KO-1 | Xodim qaytargan pul | 5010 | 6710 / 4210 | OP-09/08 | kassir; oy majburiy: avans (OP-08) — shu oy naqd avans qoldig‘idan, vedomost tasdiqlanmagan; maosh (OP-09) — shu oy naqd berilgan maoshdan; manfiy avans / maosh yozuvi shu tranzaksiyada | 1a |
| `in_damage_repay` | KO-1 | Kamomadni qoplash (xodim) | 5010 | 4730 | OP-22 | kassir; xodim zimmasidagi kamomad (direktor qarori) qoldig‘idan oshmaydi | 1a |
| `in_sale` | KO-1 | Forma va tovarlar | 5010 | 9020 (+ Dt 9120 Kt 2910) | IN-04 | kassir; fiskal chek № | 1a |
| `in_other` | KO-1 | Boshqa kirim | 5010 | 9390 / 6390 (noma’lum) | IN-06 / OP-16 | kassir; izoh majburiy; o‘quvchi yoki boshqa shaxsdan — fiskal chek № (`fiscalParties`; istisno — direktor), kontragent / xodimdan — yo‘q | 1a |
| `in_funding` | KO-1 | Qarz / ta’sischi mablag‘i | 5010 | 6820 / 4610 | OP-19/20 | direktor ruxsati | 1a |
| `in_surplus` | KO-1 | Kassa ortiqchasi | 5010 | 9390 | IN-06 | tizim, kun yopishda | 1a |
| `out_expense` | KO-2 | Xarajat | statiya hisobvarag‘i | 5010 | EX (ruxsat ro‘yxati), OP-17/18/24 | 2-ro‘yxat; > T1 direktor; oluvchi kontragent; asos hujjatisiz ≤ L1, bitta statiya; yuridik shaxsga (kontragent yoki asos hujjati bilan «boshqa» tomon) > orgCashMax — direktor | 1a |
| `out_salary` | KO-2 | Ish haqi | 6710 | 5010 | OP-09 | to‘lovdan avtomatik; tasdiqlangan vedomost va to‘lov qaydnomasi | 1a |
| `out_advance` | KO-2 | Ish haqi avansi | 4210 | 5010 | OP-08 | avans shaklidan; 2-ro‘yxat | 1a |
| `out_accountable` | KO-2 | Hisobdorga avans | 4230 | 5010 | OP-06 | 2-ro‘yxat | 1a |
| `out_refund` | KO-2 | Qaytarish | 6310 / 4010 | 5010 | OP-15 | direktor tasdiqlagan qaytarish; ariza | 1a |
| `out_bank` | KO-2 | Bankka topshirish | 5710 | 5010 | OP-02 | 2-ro‘yxat | 1a |
| `out_handover` | KO-2 | Rahbar / ta’sischiga | 4290 / 4890 | 5010 | OP-21 | direktor; oluvchi turi majburiy; xarajat emas | 1a |
| `out_shortage` | KO-2 | Kassa kamomadi | 5910 | 5010 | OP-22 | tizim, kun yopishda; qaror — direktor | 1a |
| `out_loan_repay` | KO-2 | So‘mdagi qarzni qaytarish | 6820 | 5010 | OP-19 | direktor | 1a |
| `out_overspend` | KO-2 | Ortiqcha sarfni qoplash | 6970 | 5010 | OP-07 | tasdiqlangan avans hisobotidan | 2 |
| `nc_offset` | dalolatnoma | O‘zaro hisob | 6710 | 4010 / 6310 | OP-11 | yozma ariza + direktor; KO-4 da emas | 1a |
| `nc_opening` | dalolatnoma | Boshlang‘ich qoldiq | 5010 | 0000 | OP-23 | komissiya; buxgalter; direktor; hisobdorlar (4230) 30-dekabrgacha nolga yopiladi — boshlang‘ich qoldig‘i yo‘q (egasi, 2026-11-16) | 1a |
| `nc_adv_report` | AO | Avans hisoboti | statiya hisobvaraqlari | 4230 | EX / OP-18 / OP-24 | tasdiqlovchi ≠ yaratuvchi | 2 |

Kassadan soliq to‘lash operatsiyasi yo‘q. Kassa qismi hisobvaraqlari ishga tushirishdan oldin tasdiqlanadi (G2) — «bo‘sh
qoldirib keyin to‘ldirish» yo‘q; xarita o‘zgarsa faqat yangi hujjatlarga ta’sir qiladi.

### 4.6 Provodka qoidalari — to‘liq jadval
Kelishuvlar: yozuv = sarlavha + ≥ 2 qator, Σ Dt = Σ Kt; manba kaliti `(sourceTable, sourceId, kind, version)`; 5010 /
5110 / 5530 / 5710 / 9xxx / 2010 qatorlarida statiya; qulflangan kun yoki oyga yozuv yo‘q; tuzatish — ochiq davrda
storno, qulflangan davrga bugungi sana bilan teskari yozuv [BUX, FD-20]. Hech qachon provodka qilinmaydi:
`payroll__YYYY-MM` qatori; pending / prepared / created / canceled / reversed / refunded to‘lovlar; `reattr` va bo‘lingan
to‘lov bolalari naqd sifatida; fakturadagi `credit` / `cash` provayderi; moliya auditining `fix_` yo‘li. Manba: NEW —
yangi hujjat; AUTO — mavjud hodisa (sverka-provodkachi); BANK — ko‘chirma; MAN — buxgalter jurnali. Bosqich: hujjat /
bosh kitob.

| ID | Hodisa | Dt | Kt | Manba · bosq. |
|---|---|---|---|---|
| PR-01 | O‘quv haqi hisoblash (birinchi hisoblangan kun) | 4010 | 9030 (yalpi; prorata — kamroq daromad) | AUTO · 4 |
| PR-02 | Chegirma turi bo‘yicha (F2.7: `discountParts` — grant, monitoring100, monitoring20, teacher_child, siblings, referral; `other` — buxgalter tasnifi) | 9050 | 4010 | AUTO (F2.7) · 4 |
| PR-03 | 100 % grant | 9050 | 4010 | AUTO · 4 |
| PR-04 | To‘lovdan keyingi chegirma; bemor kuni krediti | 9050; bemor kuni — 9030 storno [FD-32] | 4010 (6310) | AUTO · 4 |
| PR-05 | Boshqa sababli qayta narxlash | 4010 / 9030 | 9030 / 4010 | AUTO · 4 |
| PR-06 | To‘lanmagan faktura bekor / o‘chirildi | PR-01/02 storno | | AUTO · 4 |
| PR-07 | Naqd o‘quv haqi (`in_tuition`) | 5010 | 4010 (boshlangan davr) + 6310 (ortiqcha, kelgusi oy) | NEW · 1a / 4 |
| PR-08 | Avans fakturaga qo‘llandi | 6310 | 4010 | AUTO; KO-1 va o‘zaro hisob dalolatnomasidagi naqdsiz qator (summaga kirmaydi) · 1a / 4 |
| PR-09 | POS to‘lovi | 5710[pos] | 4010 / 6310 | AUTO · 4 |
| PR-10 | Click / Uzum (yakunlangan sana) | 5710[CH] | 4010 / 6310 | AUTO (✅ F3.1 — sana `receivedAt`, kassa kuni `app.pay_rday`) · 4 |
| PR-11 | Ota-onadan bank o‘tkazmasi | 5110 | 4010 / 6310 | BANK · 3 / 4 |
| PR-12 | Ekvayer hisob-kitobi | 5110 (sof) + 9430[EX-41] | 5710 (yalpi) | BANK · 3 / 4 |
| PR-13 | Aniqlanmagan tushum (naqd ham), biriktirish | 5010/5110/5710; 6390 | 6390; 4010/6310 | AUTO / `in_other` · 1a / 4 |
| PR-14 | Ish beruvchi to‘lagan o‘quv haqi | 5110 | 4010/6310 [P = tashkilot] | BANK · 3 / 4 |
| PR-15 | Naqd qaytarish (`out_refund`, to‘lov sanasi) | 4010 / 6310 | 5010 | NEW · 1a / 4 |
| PR-16 | O‘tkazma / karta / provayder qaytarishi | 4010 / 6310 | 5110 / 5710 | AUTO (provayder qaytarishi — qaytarilgan sana bilan, ✅ F3.1 `reversedAt`) · 3 / 4 |
| PR-17 | Talab qilinmagan avans (muddat o‘tgan) | 6310 | 9390 | MAN · 4 |
| PR-18 | Undirib bo‘lmaydigan o‘quv haqi (+007; moddiy naf belgisi) | 9430 / 4910 | 4010 | MAN · 4 |
| PR-19 | Avansni o‘quvchilar o‘rtasida ko‘chirish | 6310[S1] | 6310[S2] | AUTO · 4 |
| PR-20 | `add_credit` / direktor tuzatmasi | — avtomatik emas; sabab bilan MAN | | MAN · 4 |
| PR-21 | Moliya auditi «Qo‘llash» | 6390 / 6310 | 4010 | MAN; hech qachon Dt 5010 · 4 |
| PR-22 | O‘zaro hisob (`nc_offset`) | 6710 | 4010 / 6310 | NEW · 1a / 4 |
| PR-23 | Ortiqcha to‘lov (D9) | 5010/5110/5710 | 6310 | NEW / AUTO · 1a / 4 |
| PR-24 | Maosh hisoblash — maosh oyining oxirgi kuni | 2010 / 9420 / 9410 | 6710 | AUTO (qayta ochilsa storno + versiya) · 4 |
| PR-25 | JShDS (stavka sozlamadan; SK 381; 378-16 ariza va xorijiy o‘qituvchilar chiqariladi) | 6710 | 6410 | FD-38 dan keyin AUTO, aks holda MAN · 4 |
| PR-26 | INPS JShDS ichida (ro‘yxat 3577, 3-band; stavka manbasi tasdiqlanmagan) | 6410 | 6520 | PR-25 kabi · 4 |
| PR-27 | Ijtimoiy soliq (SK 405; xorijiy o‘qituvchilar — 483-modda 68-qism) | PR-24 xarajat hisobvarag‘i | 6520 | PR-25 kabi · 4 |
| PR-28 | Naqd maosh (`out_salary`) | 6710 | 5010 | NEW · 1a / 4 |
| PR-29 | Kartaga maosh | 6710 | 5110 | BANK · 3 / 4 |
| PR-30 | Maosh avansi (`out_advance`); MC-2 da yopiladi | 4210 | 5010 / 5110 | NEW · 1a / 4 |
| PR-31 | 3 ish kunidan keyin olinmagan ish haqi | 6710 | 6720 | MAN · 4 |
| PR-32 | Sud qarori bo‘yicha ushlanma | 6710; 6990 | 6990; 5110 | MAN / BANK · 4 |
| PR-33 | JShDS + INPS, ijtimoiy soliq o‘tkazildi | 6410; 6520 | 5110 | BANK · 3 / 4 |
| PR-34 | Qaytarilmagan hisobdor puli ish haqidan (rozilik bilan) | 6710 | 4230 | MAN · 4 |
| PR-35 | Xarid uchun avans (`out_accountable`) | 4230 / 4220 / 4290 | 5010 | NEW · 1a / 4 |
| PR-36 | Avans hisoboti qatori | 1010/1080/1090/2010/94xx/0820/2910 | 4230 | NEW · 2 / 4 |
| PR-37 | Qaytim (`in_acc_return`) | 5010 | 4230 | NEW · 1a / 4 |
| PR-38 | Ortiqcha sarf; qoplash | xarajat; 6970 | 6970; 5010 | AO / KO-2 · 2 / 4 |
| PR-39 | Korporativ karta: to‘ldirish; sarf | 5530 (4230); 4230 | 5110; 5530 | BANK / AO · 3 / 4 |
| PR-40 | Ijara: hisoblash; to‘lov; oldindan (+001) | 2010; 6910; 3110 | 6910; 5110; 5110 | MAN / BANK · 4 |
| PR-41 | Kommunal va xizmatlar | statiya hisobvarag‘i (6010) | 5110 / 5010 (6010) | BANK / KO-2 / MAN · 1a–4 |
| PR-42 | Oziq-ovqat: xarid; oylik chiqim dalolatnomasi; choraklik inventarizatsiya [FD-31] | 1010; 2010 | 4230/5010/5110; 1010 | AO / KO-2 / MAN · 1a–4 |
| PR-43 | Kitob, kanselyariya, xo‘jalik, kichik inventar | 1080/1090/2010/9420 (+014) | 4230/5010/5110 | AO / KO-2 · 1a–2 |
| PR-44 | Yetkazib beruvchiga oldindan to‘lov va hisob | 4310/4330; 6010 | 5110/5010; 4310/4330 | MAN · 4 |
| PR-45 | Asos hujjatisiz naqd xarid (≤ L1, bitta statiya) | statiya hisobvarag‘i | 5010 | NEW · 1a / 4 |
| PR-46 | QQS yo‘q (SK 243-modda 10-band; 267-modda — tannarxda) | — | — | — |
| PR-47 | Kapital qo‘yilma; topshirish (0870 o‘zida qoladi [BUX]) | 0820/0830/0870; 01xx/0430 | 5010/5110/4230; 0820/0830 | KO-2 / AO / MAN · 1a / 4 |
| PR-48 | Eskirish | 2010 / 9420 | 02xx / 0530 | MAN (MC-3) · 4 |
| PR-49 | Bankdan naqd (`in_bank`) + komissiya | 5010; 9430 | 5110; 5110 | NEW + BANK · 1a / 3 |
| PR-50 | Bankka naqd (`out_bank`), bank kirimi | 5710; 5110 | 5010; 5710 | NEW + BANK · 1a / 3 |
| PR-51 | O‘tkazma komissiyasi | 9430 | 5110 | BANK · 3 |
| PR-52 | Kassadan kassaga (faqat ikkinchi kassa bo‘lsa) | 5010[K2] | 5010[K1] | NEW · — |
| PR-53 | Soliq qaytimi | 5110 | 6410 / 4410 | BANK · 3 |
| PR-54 | So‘mdagi qarz olindi / qaytarildi | 5010/5110 ↔ 6820/6810/7820 | | KO-1 / KO-2 / BANK · 1a |
| PR-55 | Valyutadagi majburiyat va qayta baholash (FD-42) | 5020/6820; 9540/9620 | | MAN · 4 |
| PR-56 | Ustav kapitaliga hissa | 4610; 5110 | 8330; 4610 | MAN / BANK · 4 |
| PR-57 | Dividend: e’lon; JShDS; to‘lov | 8710 (joriy yil) / 8720 (o‘tgan yillar); 6610; 6610 | 6610; 6410; 5110 | MAN · 4 |
| PR-58 | Rahbar / ta’sischiga naqd (`out_handover`) | 4290 / 4890 | 5010 | NEW; shu oyda tasnif; xarajat emas · 1a / 4 |
| PR-59 | Kassa ortiqchasi (kun yopishda) | 5010 | 9390 | NEW · 1a / 4 |
| PR-60 | Kassa kamomadi (kun yopishda); direktor qarori | 5910; qaror: 4730 (yozma rozilik yoki to‘liq moddiy javobgarlik) / 9430 (aybdor yo‘q) | 5010; qaror: 5910 | NEW · 1a / 4 |
| PR-61 | Oziq-ovqat / material kamomadi (inventarizatsiya) | 5910 → 4730 / 9430 | 1010 / 1090 | MAN · 4 |
| PR-62 | Forma: xarid; sotuv; tannarx | 2910; 5010; 9120 | 6010/5010/4230; 9020; 2910 | KO-2 / KO-1 · 1a / 4 |
| PR-63 | SK 483-modda imtiyozi: shartli soliq; 8840; davr tugaganda [FD-40] | 9430/9810/9820; 6410; 8840 | 6410; 8840; 8530 | MAN (MC-12) · 4 |
| PR-64 | Kelgusi davr xarajatlarini hisobdan chiqarish | 2010 / 9420 | 3110/3120/3190 | MAN (MC-4) · 4 |

**Oy yopish (4-bosqich; qayta bajarilsa natija o‘zgarmaydi) [BUX, FD-39]:** MC-1 to‘liqlik (manbalar o‘tkazilgan, ochiq
kun va raqam bo‘shlig‘i yo‘q, manfiy kassa yo‘q, 5710 ≤ T+3 yoki izohlangan, bank satrlari, oylik sanash dalolatnomasi,
vedomost tasdiqlangan yoki vaqtinchalik hisoblash, rahbar/ta’sischiga berilganlar tasniflangan, 5910 qarorlari, muddati
o‘tgan 4230/4290 izohlangan); MC-2 Dt 6710 Kt 4210 (PR-24 dan keyin); MC-3 eskirish; MC-4 kelgusi davr xarajatlari;
MC-5 maosh soliqlari (yo‘q bo‘lsa); MC-6 taqdimot qayta tasnifi (4010 kredit → 6310; 6410/6520 debet → 4410/4520; 6010
debet → 43xx; 1-kuni teskari); MC-7 Dt 9130 Kt 2010; MC-8 Dt 9030 Kt 9050; MC-9 daromadlar → 9910; MC-10 9910 →
xarajatlar; MC-11 9910 → 8710 (yil oxirida 8710 → 8720); MC-12 8840 va maqsadli foydalanish reyestri; MC-13 qulf
(faqat direktor sabab bilan ochadi; kechikkan Click/Uzum qaytarishlari — joriy davrga tuzatma). Sintetik oy modeli
(63 yozuv) barcha tekshiruvlardan o‘tgan (balans, 5710 kanal bo‘yicha, 9xxx = 0, 2-shakl = MC-11, aktiv = passiv +
kapital, KO-4 = sanalgan) va F4.3 da SQL testiga aylanadi.

### 4.7 Kassa jarayoni
**Kun holatlari:** (yo‘q) → ochiq (birinchi hujjat bilan, oldingi harakatli kun yopilgan bo‘lsa) → yopilgan (sanashdan
keyin) → tekshirilgan (2-ro‘yxat). Direktor faqat oxirgi yopilgan, tekshirilmagan kunni, keyin hujjat bo‘lmasa, qayta
ochadi. **Invariantlar (bazada):** I1 bitta ochiq kun; I2 kun faqat oldingi kun yopilgan bo‘lsa ochiladi; I3 kun boshi =
kecha kun oxiri; I4 kun oxiri = boshi + kirim − chiqim; I5 kun oxiri ≥ 0 (kassa qulfi ostida); I6 tekshirilgan kun
o‘zgarmaydi. Harakatsiz kunda varaq yo‘q.

**Kassirning kuni** (faqat mavjud komponentlar: `.page-head`, `.card`, `.tablewrap table`, `.btn`, `.chip`, `#modal`)
| Payt | Ekran | Avtomatik | Kiritiladi |
|---|---|---|---|
| Ertalab | «Kassa» kun kartasi | sana, kun boshi, holat, ogohlantirishlar (kecha ochiq, oflayn yozuvlar, to‘lanadigan qaytarishlar, tasdiq kutayotgan KO-2, limit) | kecha ochiq bo‘lsa — sanab yopish |
| O‘quv to‘lovi | «💵 To‘lov» (mavjud shakl) | KO-1 raqami, sana, Kt taqsimoti, asos; KO-1 + patta chop | o‘quvchi, summa, to‘lovchi, **fiskal chek №** |
| Boshqa kirim | «Kassa» → «+ Kirim» | raqam, Dt/Kt, statiya, shablon | kimdan (tur + tanlash), summa, asos |
| Chiqim | «Kassa» → «+ Chiqim» → so‘rov → tasdiq → to‘lash | Dt/Kt, maosh chegarasi, avans qulfi, manfiy qoldiq rad, tasdiqsiz «To‘lash» faol emas | statiya, oluvchi, summa, asos hujjati |
| Xato | «Bekor» (shu kun) | raqam saqlanadi, «BEKOR QILINGAN», o‘quv to‘lovi taqsimoti teskari, xabarnoma bekor | sabab |
| Kechqurun | «Kunni yopish» | hisobdagi qoldiq, oxirgi raqamlar, navbatdagi yozuvlar, farq → shu kun 5910/9390 hujjati va dalolatnoma; varaqlar muzlatiladi; KO-4 2 nusxa | sanalgan summa yoki nominallar; izoh; komissiya imzosi |
| Tekshiruv | «✅ Tasdiqlash» → «Kassa: tekshirish» | KO-4 dagi tekshiruvchi qatori (sonlar so‘z bilan) | «qog‘oz va ilovalar olindi» |
| Direktor | Telegram + «Kassa: qaror va qayta ochish» | kassa bloki va nazorat qatori | kamomad qarori, qayta ochish, kech kiritish |

**Oflayn va kech kiritish.** (1) Internet uzilsa o‘quv to‘lovi outbox’ga yoziladi; tizim to‘lovchiga varaqa bermaydi —
dalil NKM oflayn cheki (48 soatda operatorga; VM 943, 1-ilova, 31-band); KO-1 sinxronlashdan keyin. (2) Yozuv
`capturedAt` ni saqlaydi (server tekshiradi: ≤ 48 soat). (3) Olingan kun hali ochiq bo‘lsa — o‘sha kunga; yopilgan bo‘lsa —
joriy ochiq kunga, o‘sha kun sanashidagi «hali o‘tkazilmagan yozuvlar (soni, summasi)» qatoriga bog‘lanib (ikki marta
sanash va yarim tunda qotish yo‘q). (4) Boshqa qurilmadan yopilsa — topshirish-qabul dalolatnomasida qayd etiladi. (5)
Server ishlamasa — ichki qog‘oz «Q» blankalari (006; to‘lovchiga berilmaydi), keyin direktor ruxsati bilan kech kiritish;
NKM ishlamasa — faqat soliq organida ro‘yxatdan o‘tgan maxsus kvitansiya daftari (33-band). (6) Bitta kassa, bitta
kompyuter, smenalar; har almashuvda topshirish-qabul sanashi (FD-16).

**Nazoratlar**
| № | Qoida | Bosq. |
|---|---|---|
| CT-01 | Kassa hujjati faqat server sanasi bilan, bugungi ochiq kunga; naqdsiz qo‘lda to‘lov 31 kun, lekin oxirgi yopilgan oydan oldinga emas | 1a |
| CT-02 | Kun boshi = kecha kun oxiri; birinchi kun — sanash dalolatnomasidan | 1a |
| CT-03 | Yopishda sanash majburiy; farq shu kun hujjatlashadi; varaqlar muzlaydi; xesh | 1a |
| CT-04 | Kecha yopilmaguncha bugun hujjat yo‘q (I2) | 1a |
| CT-05 | Tekshiruvchi ≠ o‘tkazuvchilar (RPC) va ≠ yopuvchi (CHECK); tizim hujjatlari hech kimni o‘tkazuvchi qilmaydi | 1a |
| CT-06 | Qayta ochish — faqat direktor, sabab bilan, oxirgi tekshirilmagan kun; qayta chop «АЛМАШТИРИЛДИ», eskisi bekor | 1a |
| CT-07 | KO-2 — to‘lovdan oldin 2-ro‘yxat tasdig‘i (≠ so‘rovchi); > T1, rahbarga berish, qarz — direktor ham; tasdiqlangan vedomost va qaytarish qo‘shimcha talab qilmaydi [BUX]; T1/L1 — faqat direktor | 1a |
| CT-08 | Naqd maoshni faqat kassir (favqulodda — direktor, o‘ziga emas — FD-48) to‘laydi | 1a / 1b |
| CT-09 | Naqd xarajat, maosh, avans faqat kassa RPC lari orqali; to‘g‘ridan-to‘g‘ri yozish yopilguncha har kuni moslik P1/P4/P5/P8 | 1a–2 |
| CT-10 | Raqam hisoblagichi — oxirgi qulf; noyob (kassa, tur, yil, raqam); bo‘shliq tekshiruvi | 1a |
| CT-11 | O‘zgarmaslik: UPDATE faqat RPC bayrog‘i bilan bekor qilish, DELETE yo‘q; yopilgandan keyin storno | 1a |
| CT-12 | Manfiy qoldiqli KO-2 rad etiladi — kassa eksklyuziv qulfi ostida | 1a |
| CT-13 | Limit (hujjat bo‘lmasa 0) — ogohlantirish; maosh puli 3 ish kuni — rasmiy (bank) ish kunlari taqvimi bo‘yicha [BUX] | 1a |
| CT-14 | Farq yopishda shu kun sanasi bilan 5910 / 9390 hujjati; komissiya imzolaydi; qaror — direktor | 1a |
| CT-15 | Oflayn: to‘lovchiga varaqa yo‘q; «hali o‘tkazilmagan» qatori. Kunni yopish va smena topshirish oynasi avval qurilma navbatini yuboradi; yuborilmay qolgan yozuvlar har biri o‘z kaliti bilan «hali o‘tkazilmagan» bo‘lib hisobga olinadi (`pendingRefs`; yopish tugmasi bloklanmaydi — `ishga-tushirish.md` §8), kech kelgan kirim orderi ular bilan bog‘lanadi; bog‘lanmay qolgani — kunni tekshirishda izoh, nazorat ro‘yxati, davr qulfi | 1a |
| CT-16 | `clientRef` noyob (takror yozuv yo‘q) | 1a |
| CT-17 | `postedAt = now()`, `createdBy = app.uid()` | 1a |
| CT-18 | `chlog_attach`; yopish / tekshirish / qayta ochish / bekor qilish faktlari ustunlarda | 1a |
| CT-19 | Oyning oxirgi ish kuni komissiya sanashi (BHMS 19, 5-band); birinchisi 30-dekabr (31-dekabr kassa naqd ishlamaydi — egasi qarori, 2026-11-16); ✅ F2.8 (reliz 18): kunni yopishda «Oylik komissiya inventarizatsiyasi (INV-16)» — komissiya majburiy, INV-16 dalolatnomasi, oy oxiri ro‘yxatida va nazorat ro‘yxatida nazorat | 1a / 2 |
| CT-20 | `sinov` kassa (o‘z hisoblagichlari, hisobotlarga kirmaydi) | 1a |
| CT-21 | Aholidan naqd KO-1 fiskal chek raqamisiz o‘tmaydi (istisno — direktor, jurnal, RP-06) | 1a |
| CT-22 | Har KO-1/KO-2 da tomon majburiy: tur + kalit; erkin matn faqat «boshqa» uchun, belgilanadi | 1a |
| CT-23 | Statiya ruxsat ro‘yxati (EX-01…06, 44, 45, 47 KO-2 da yo‘q) | 1a |
| CT-24 | `out_expense` oluvchisi xodim bo‘lolmaydi; asos hujjatisiz ≤ L1 va bitta statiya | 1a |
| CT-25 | 4230 / 4290 muddati RP-06 / RP-07 va Telegramda; rahbarga berilgan pul oy ichida tasniflanadi | 1a / 2 |
| CT-26 | Tasdiqlangan qaytarish 1 bank kunidan oshsa — ogohlantirish | 1a |
| CT-27 | 31.12 xeshli surati; yopilgan oyga orqaga yozish rad (42501, tizim mustasno); ✅ F2.8 (reliz 19): barcha pul jadvallari uchun oy qulfi — hisob-fakturalar (hisoblanish kuni — oyning 1-kuni; to‘lov qo‘llanishi cheklanmaydi), o‘quvchi avansi harakatlari (sana — server vaqti), qaytarishlar, oylik vedomost (hisoblanish kuni — oyning oxirgi kuni) | 1a / 2 |

### 4.8 Bank va yo‘ldagi pul
5110 — har bank hisobi; 5710 — har kanal (pos, click, uzum, payme, qr, cash_in_transit), har oy kanal bo‘yicha yopiladi.
1a: faqat `in_bank` / `out_bank` va kunlik «kanallar bo‘yicha pul» bloki; bankdan to‘langan xarajatlarni ishga
tushirishdan boshlab moliya menejeri «Buxgalteriya» shaklida usul va statiya bilan kiritadi. 3-bosqich: 2027-01-01 dan
ko‘chirma importi; naqd olish ↔ KO-1 (+komissiya), topshirish ↔ KO-2, o‘quv haqi ↔ payments, ekvayer — sof 5110,
komissiya 9430 (kutilgan stavka tekshiruvi), maosh, soliq, yetkazib beruvchi, karta; qo‘lda kiritilgan bank yozuvlari
bilan takror tekshiruvi.

### 4.9 Hisobdor shaxslar
Berish — KO-2 `out_accountable` (taxminiy maqsad statiyasi); qaytim — KO-1. Avans hisoboti (2-bosqich, «А-»): sana,
hujjat, yetkazib beruvchi, statiya, hisobvaraq, chek surati (yopiq bucket); tasdiqlovchi ≠ yaratuvchi; ortiqcha sarf →
6970 → `out_overspend`. Yanvar hisobotlari qog‘oz shablonda (F1.19), yanvar qulfidan oldin kiritiladi. Muddat ≤ 3 ish kuni,
karta — 10 [BUX, FD-14]; muddati o‘tsa ogohlantirish (bloklash — sozlama). Boshlang‘ich qoldiq — 0: eski pul
30-dekabrgacha yopiladi, F0.7 — 31-dekabr holatiga nol qoldiq ma’lumotnomalari (Sh-7); yanvarda eski pul bo‘yicha avans hisoboti
ham, qaytim ham qabul qilinmaydi (egasi, 2026-11-16). Rahbar/ta’sischiga berilgan pul: xodim — 4290, ta’sischi — 4890; buxgalter shu oyda tasniflaydi:
dividend (qaror + JShDS ushlash, ushlanmasa majburiyat), hisobdan chiqarish (moddiy naf, SK 376-modda) yoki ish haqi;
hech qachon xarajat emas [FD-26].

### 4.10 Maosh
D2 o‘zgarmaydi: moliya menejeri tayyorlaydi → HR tasdiqlaydi → kassir to‘laydi. Shart (G3, F0.18):
`payrollApprovalFrom` (eng kechi 2026-12), takroriy maosh ID tuzatilgan, HR hisobi faol, HR va MM hisoblari vedomost
yuborilishidan oldin xodim kartasiga bog‘langan (aks holda ularning o‘z maosh qatoriga `needsDirector` qo‘yilmaydi; 16-noyabr haftasidagi
yangilanishdan (kod: 2026-11-17) bog‘lanish ikki yo‘nalishdan istalgani bo‘lsa yetarli, kartadagi login havolasini faqat Direktor o‘zgartiradi, avval yuborilgan
oylardagi shunday qatorlar yangilanishda Direktor tasdig‘iga o‘tkaziladi), noyabr vedomosti tizimda sinov
sifatida tasdiqlangan, dekabr vedomosti maosh kunidan oldin tasdiqlangan, FD-44 tasdig‘i. Oylik to‘lov qaydnomasi:
2-ro‘yxat tasdig‘i + direktor imzosi [BUX]; keyin har naqd to‘lov — mavjud darvoza bilan cheklangan har kishilik KO-2.
Darvoza o‘chiq bo‘lsa naqd maosh rad etiladi (istisno — har hujjat bo‘yicha direktor ruxsati, RP-06). Karta to‘lovini
moliya menejeri yozadi (KO yo‘q). O‘zaro hisob (`nc_offset`): yozma ariza + direktor; bitta RPC `salary_payments`
(offset) va `payments` (provider `offset`) yozadi, `apply_payment` ni chaqiradi; KO-4 da emas. Avanslar 4210 da, MC-2 da
hisoblashdan keyin yopiladi. `payroll__YYYY-MM` naqd ko‘rinishlardan chiqariladi (1a — ID filtri; reliz 20 dan — `kind =
'accrual'`: ustunni server o‘zi ID dan yozadi, sahifa yuborgan qiymat e’tiborga olinmaydi; hisoblash qatorida usul va kassa /
xarajat hujjati havolasi bo‘lmaydi — jadval cheklovi), 4-bosqichda xodim bo‘yicha oy oxiri sanali hisoblash bilan almashtiriladi.
Soliqlar — FD-38.

### 4.11 Qaytarishlar
Direktor tasdiqlaydi (refund-rpc.sql:35-39) va usulni tanlaydi (standart — asl kanal); ariza sanasi va asl chek havolasi
yoziladi. Naqd: «To‘lanishi kerak» ro‘yxatida; kassir KO-2 `out_refund` bilan, to‘liq F.I.Sh. va yozma ariza ilova (VM
943, 1-ilova, 35–38-band); balans KO-2 sanasida o‘zgaradi; qaytarish cheki NKM da (6-bosqichgacha qo‘lda); 1 bank kunidan
oshsa ogohlantirish; oldin bankdan naqd olish shartmi — [BUX, FD-25]. Naqdsiz — hozirgidek. Qaytarish debitorlikni
tiklaydi yoki avansni yopadi; ko‘rsatilmagan xizmat — daromad storno; hech qachon xarajat emas. O‘quvchi avansini **naqd**
qaytarish (masalan, ketgan o‘quvchining oldindan to‘lagan puli) — 1a da bor: `kassa_refund_request`, target `credit` (Direktor so‘rovi
= tasdiq; summa joriy avansgacha, butun yoki bir qismi; KO-2 Dt 6310 Kt 5010, OP-15; avans va jurnallar pul berilganda o‘zgaradi).
Naqdsiz avans qaytarish — reliz 20 (F2.11, `fin_refund_credit`): faqat Direktor; usul — bank o‘tkazmasi yoki karta (terminalda
qaytarish), kassa ishga tushmagan bo‘lsa ham; summa joriy avansgacha, sabab va pul kimga qaytarilishi (to‘liq F.I.Sh.) majburiy; avans
darhol kamayadi (avans harakati `refund`, qaytarishlar jurnalida target `credit`, usul va oluvchi), kassa hujjati yo‘q — pul bank
orqali qaytariladi, provodka Dt 6310 Kt 5110 bank ko‘chirmasi bo‘yicha; oyna kaliti bilan takror yozilmaydi (javob yo‘qolsa — «avval
yozilgan»), o‘sha oynadan naqd so‘rov va naqdsiz qaytarish bir-birini rad etadi; pul berilmagan naqd avans so‘rovi bilan jami avansdan
oshsa — rad (`kassa:refund_pending`).

### 4.12 Davrni yopish
Kun: sanash → yopish → tekshirish. Oy (kassa): oxirgi ish kuni komissiya sanashi (INV-16, oxirgi KO raqamlari, «Q» blankalari —
✅ F2.8: «Kunni yopish» → «Oylik komissiya inventarizatsiyasi»), KO-3, statiya matritsasi, nazorat ro‘yxati, oy oxiri ro‘yxati
(✅ F2.8: «Davr» → «Oy oxiri ro‘yxati» → Direktor surat bilan davrni yopadi); barcha pul jadvallari uchun oy qulfi (✅ F2.8, reliz 19: to‘lovlar,
xarajatlar, maosh, xodim avansi, hisob-fakturalar, o‘quvchi avansi harakatlari, qaytarishlar, oylik vedomost). Oy (bosh kitob): MC-1…MC-13 5-ish
kunigacha [BUX] (4-bosqich). Yil: 30-dekabr kechqurun komissiya sanashi (oylik + yillik; 31-dekabr kassa naqd ishlamaydi —
egasi qarori, 2026-11-16) = tizimning boshlang‘ich qoldig‘i; qog‘oz daftarlarni yopish dalolatnomasi (006); «31-dekabr holati»
surati (F1.16) — 4-yanvar ertalab, birinchi kassa kuni ochilishidan oldin, qulf bilan bitta amalda (surat — olingan paytdagi holat,
«kechikib olingan»: kassa qoldig‘i = boshlang‘ich qoldiq, yanvarda surat olinguncha kelgan onlayn / bank to‘lovlari esa suratga
kiradi (o‘quvchilar qarzi, avanslari, biriktirilmagan tushumlar) — buxgalter ularni «To‘lovlar» ro‘yxati bo‘yicha ayiradi;
`ishga-tushirish.md` §4, 8-qadam); hisoblagichlar
1-yanvarda qayta boshlanadi; yillik inventarizatsiya (egasi — buxgalter): asosiy vositalar, materiallar, hisob-kitoblar
(solishtirish dalolatnomalari bilan), blankalar; bosh kitob boshlang‘ich qoldig‘i — sub-registrlar nazorat hisoblari
bilan solishtirilgach (F4.4); KO-4 varaqlari yil oxirida muqova va varaqlar soni guvohnomasi bilan tikiladi (F2.12, reliz 21:
«Kassa» → «Kitob» — yil tanlanadi, kunlar, varaqlar, KO-1 / KO-2 oralig‘i va to‘liqlik ko‘rsatiladi; kitob to‘liq bo‘lmasa — yil tugamagan,
yopilmagan kun yoki varaq raqamlari uzilgan — bosmada «QORALAMA» va sabablar, bunday nusxa tikilmaydi).

### 4.13 Rollar va tasdiqlar
| Imkoniyat | Kassir (G‘aznachi lavozimi; «Kassir» roli) | Moliya menejeri | Buxgalter (1b) | Direktor | HR |
|---|---|---|---|---|---|
| Kassa hujjatlarini ko‘rish | R | R | R | R | — |
| Naqd o‘quv to‘lovi; boshqa KO-1; KO-2 bo‘yicha pul berish; naqd maosh/avans | ✓ | — | — | favqulodda (2-ro‘yxat tasdiqlagan, uchinchi shaxsga; qaytarish va o‘ziga — yo‘q, FD-48) | — |
| Naqdsiz qo‘lda to‘lov | ✓ | ✓ | — | ✓ | — |
| KO-2 so‘rovi | ✓ | ✓ (1b dan) | — | ✓ | — |
| KO-2 tasdig‘i, 2-ro‘yxat (≠ so‘rovchi) | — | ✓ | ✓ | — | — |
| > T1, rahbarga berish, qarz; qaytarish; kamomad qarori; qayta ochish; kech kiritish | — | — | — | A | — |
| Oylik to‘lov qaydnomasi | — | ✓ (2) | ✓ (2) | A (1) | — |
| Karta to‘lovi; o‘zaro hisob | — / tayyorlaydi | ✓ / tayyorlaydi | — | ✓ / A | — |
| Shu kunning o‘zida bekor qilish | o‘zinikini | ✓ | ✓ | ✓ | — |
| Kunni yopish (sanash) | ✓ | o‘rniga, 2 kishilik dalolatnoma | — | o‘rniga, 2 kishilik dalolatnoma | — |
| Kunni tekshirish (≠ o‘tkazuvchi / yopuvchi) | — | ✓ | ✓ | ✓ | — |
| Storno; boshlang‘ich qoldiq; statiya va qoidalar | — | so‘raydi; —; R | ✓ (2-bosqich); tekshiradi (sanash dalolatnomasi bilan); R, o‘zgartirishni so‘raydi | A; kiritadi (komissiya sanashidan, D-1); R | — |
| T1, L1, limit, imzo ro‘yxatlari | — | — | — | ✓ | — |
| XLSX eksport | yo‘q (chop etadi) | ID bilan, ismsiz | ID bilan, ismsiz | to‘liq | — |
| Oylik vedomost (D2) | — | tayyorlaydi | R | ✓ | tasdiqlaydi |

Statiyalar va operatsiya qoidalari (`fin_articles`, `fin_op_rules`) ekrandan o‘zgartirilmaydi: o‘zgartirishni buxgalter so‘raydi va
tasdiqlaydi, dasturchi migratsiya (`fin-seed.sql`) bilan kiritadi (qa-12). Boshlang‘ich hujjat raqamini qo‘yish yo‘q — hisoblagich har
yili 1 dan boshlanadi va faqat bittaga oshadi (`kassa_counter_guard`, FD-05; §4.14 dagi B varianti amalga oshirilmagan).
O‘IBDO‘, marketing (faqat yig‘ma RPC), qabulxona va o‘qituvchilar kassa hujjatlarini ko‘rmaydi. 1b gacha KO-2 so‘rovini
kassir yaratadi, moliya menejeri tasdiqlaydi; moliya menejeri yo‘q kunlar uchun buyruq bilan ikkinchi 2-ro‘yxat shaxsi.
**Imzo ro‘yxatlari [BUX, FD-08]:** 1-ro‘yxat — direktor, buyruqdagi o‘rinbosar (moliya menejeri emas); 2-ro‘yxat — bosh
buxgalter (autsors ham), moliya menejeri; KO-1/pattadagi «Бош бухгалтер» qatorini kassada kim imzolashini buxgalter hal
qiladi; KO-2 — rahbar (1) + bosh buxgalter (2), turli shaxslar; «tasdiqlangan vedomost rahbar imzosi o‘rnini bosadi» —
faqat buxgalter tasdiqlasa. Buxgalter roli faqat asosiy rol, `is_staff` / `is_finance` ga kirmaydi (D6).

| RF | Huquq tuzatmasi | Dalil | Bosq. |
|---|---|---|---|
| RF-01 | Kassir xarajat yozmaydi va o‘chirmaydi | audit-3.sql:66-73; audit-4.sql:268-270 | 0 |
| RF-02 | Kassir `staff_advances` ga to‘g‘ridan-to‘g‘ri yozmaydi | audit-3.sql:87-93 | 0 |
| RF-03 | `add_credit` musbat summa — faqat direktor va server | add-credit.sql:36-42 | 0 |
| RF-04 | Kassir `apply_payment` ni to‘g‘ridan-to‘g‘ri chaqirmaydi: tranzaksiya bayrog‘i `iqror.money_rpc` yoki `apply_payment_core`; F0.15 dan bitta reliz keyin, majburiy qayta yuklash bilan | audit-7.sql:45-49, 121; invoice-guards.sql:219-236; split-payment.sql:84 | 0 |
| RF-05 | O‘IBDO‘ xarajat yozmaydi | audit-3.sql:66-71 | 0 |
| RF-06 | Qaytarish va maoshda `byUid` ni server qo‘yadi | refund-rpc.sql:75; admin.html:9074 | 0 |
| RF-07 | `credit_ledger` faqat qo‘shiladi | credit-ledger.sql:34 | 0 |
| RF-08 | Naqd to‘lov faqat kassa rollarida: UI — ishga tushirishda; RLS — toza haftadan keyin, orqaga qaytarish migratsiyasi bilan | admin.html:1460; audit-3.sql:76, 87-93 | 1a / 1b |
| RF-09 | To‘g‘ridan-to‘g‘ri payments yozuvi detektor haftasidan keyin yopiladi; «Bekor» va qo‘lda qaytarish RPC ga — ✅ F2.9 (reliz 26): detektor `trg_fin_direct` va Direktor qulfi (7 kun 0 yozuvdan keyin); `fin_pay_cancel`, `fin_pay_rev_done` | cashier-role.sql:33-37; admin.html:9861, 11417-11422 | 2 |
| RF-10 | Faktura to‘lov maydonlari faqat bayroq bilan (webhook RPC lari ham; service_role testlari); `student_credit` — direktor — ✅ F2.9 (reliz 26): barcha pul definer funksiyalarida `iqror.fin_rpc` (har deployda avtomatik; reliz 57 dan bayroqsiz — detektor definer funksiyani ijro roli bo‘yicha taniydi, Supabase’da superuser talab qilmaydi), to‘lov maydonlari detektor / qulf ostida (service_role ham); `credit_ledger` qo‘shish — faqat Direktor | discount-approval.sql:480-496; audit-9.sql:22-30 | 2 |
| RF-11 | G‘aznachi = kassa operatori — ✅ F2.9 (reliz 26): `app.is_finance()` — Direktor va Moliya menejeri, `app.is_cashier()` — kassir va g‘aznachi | reports-roles.sql:106-109 | 2 |
| RF-12 | Marketing faqat yig‘ma RPC — ✅ F2.9 (reliz 26): `fin_marketing_spend()` (oylar bo‘yicha); `expenses` qatorlari marketingga yopiq | audit-3.sql:67 | 2 |

### 4.14 Raqamlash [BUX, FD-05]
| Seriya | Boshlanish | Ko‘rinish |
|---|---|---|
| KO1 / KO2 (kassa bo‘yicha, 1-yanvardan qayta) | ishga tushirishda 1 (B varianti — 2026 qog‘oz maksimumi + 1 — amalga oshirilmagan: hisoblagich faqat 1 dan) | «№ 1234»; KO-4 da «К-1234» / «Ч-567» (rus «П-» / «Р-») |
| KO4 varaqlari | 1 | «Варақ N» |
| «Д-» dalolatnomalar; «ЎҲ-» o‘zaro hisob; «А-» avans hisoboti; «JV» jurnal | 1 | til bo‘yicha prefiks (✅ 1b: `cash_docs.series` — ACT / OFS / ADV, har biri o‘z hisoblagichi; lotin «D-», «O‘H-», «A-», rus «А-», «ВЗ-», «АО-»; JV — 4-bosqich) |
| `sinov` kassa | o‘z hisoblagichlari | «СИНОВ», hisobotlarga kirmaydi |

Raqamni server o‘tkazishda oxirgi qulf sifatida beradi; sequence va identity yo‘q; ajratish va yozish orasida
`exception when others` yo‘q; qoralama va so‘rovda raqam yo‘q; bekor qilingan raqamini saqlaydi; yil = ish kuni yili;
bo‘shliq tekshiruvi (`lastNo = count = max(no)`) tekshiruv va oy yopishni bloklaydi.

### 4.15 Chop etish (`printHTML`)
| Shakl | Qog‘oz | Mazmun | Bosq. |
|---|---|---|---|
| KO-1 + «ПАТТА» | A5 albom / A4 ning yuqori yarmi (132 + 6 + 56 mm); termal variant yo‘q | nom, STIR, joy; №, sana; Dt 5010 / Kt (4010 + 6310) analitika bilan; statiya «Мақсадли йўналиш белгиси» da; raqam va so‘z bilan summa; «Олинди», «Асоси», «Иловаси»; to‘lovchi, bosh buxgalter (2), kassir imzolari; **«Фискал чек №»**, pattada «Фискал чек эмас» | 1a |
| KO-2 | A5 kitob / A4 yarmi | qatorlar (Dt / analitika / statiya), Kt 5010; «Берилсин»; asos; ilova; rahbar (1) va bosh buxgalter (2); «Олдим» + so‘z bilan + imzo; shaxs hujjati qatori qo‘lda (saqlanmaydi) | 1a |
| KO-4 | A4, 20 mm tikish chetligi, varaqda qatorlar soni qat’iy | «КАССА {sana} учун», «Варақ N»; 1–5 ustunlar; kun boshi / jami / oxiri; «Шу жумладан»; sanalgan va farq; kassir; tekshiruvchi qatori; 2-nusxa «КАССИР ҲИСОБОТИ»; «АЛМАШТИРИЛДИ» | 1a |
| Sanash va topshirish-qabul dalolatnomalari, kunlik hisobot | A4 | komissiya, oxirgi raqamlar, nominallar, hisobdagi va sanalgan, o‘tkazilmagan yozuvlar, direktor qarori qatori | 1a |
| O‘zaro hisob dalolatnomasi; KO-3; yil muqovasi va guvohnoma (✅ F2.12); avans hisoboti; ota-ona ma’lumotnomasi (QR) | A4 | — | 1b / 2 / 5 |

Sozlamalar (FD-07): o‘zbek kirill (rus bor, lotin — so‘rov bo‘yicha); «2027 йил 4 январь»; «1 234 567=89», nol «–»,
tegishli emas «X»; so‘z bilan — bosh harf, tiyin 2 raqam; belgilar «BEKOR QILINGAN», «NUSXA», «ALMASHTIRILDI», «SINOV»;
pastda hujjat ID, vaqt, foydalanuvchi; to‘lovchi hujjati termal printerda chiqmaydi, ichki termal varaqalarda «Фискал чек
эмас — ички ҳужжат». `sumWords` / `countWords` har tilda ≥ 30 misol bilan sinaladi.

### 4.16 Avtomatlashtirish xaritasi
| Mavjud oqim | Natija | KO-4 | Vazifa |
|---|---|---|---|
| Qo‘lda naqd to‘lov (admin.html:11784-11910) | payments + `apply_payment` + KO-1 bitta tranzaksiyada | ha | F0.15, F1.4 |
| Qo‘lda bank / terminal / Uzum | o‘sha atomar RPC, KO yo‘q | yo‘q | F0.15 |
| Click / Uzum webhook’lari | 1a da tegilmaydi; ✅ F3.1 (reliz 28): yakunlangan vaqt va provayder qaytargan vaqt — baza triggeri (server o‘zgarmaydi) | yo‘q | F3.1 |
| Qaytarish (admin.html:11913-11967) | tasdiq → naqd bo‘lsa KO-2 | naqd | F1.6 |
| Maosh va avans (admin.html:8847-9084, 9423-9479) | naqd → KO-2; karta → yo‘q; o‘zaro hisob → `nc_offset` | naqd | F1.5 |
| Maosh hisoblash qatori (admin.html:9350-9420) | naqd emas; `kind = 'accrual'`; bosh kitob | yo‘q | F1.15, F2.4, F4.7 |
| Buxgalteriya xarajat shakli (admin.html:9305-9343) | naqd — faqat «Kassa» KO-2; naqdsiz — usul + statiya + kontragent (✅ F2.1: hujjat oynasi, statiya qatorlari, server funksiyasi) | naqd | F1.13, F2.1 |
| Zavxoz puli; bankdan / bankka; rahbarga; forma; qarz | `out_accountable` / `in_acc_return`; `in_bank` / `out_bank`; `out_handover`; `in_sale`; `out_loan_repay` | ha | F1.4 |
| Biriktirish, bo‘lish, avans ko‘chirish | kassa hujjati yo‘q (bosh kitobda — 4) | yo‘q | F4.3 |
| Moliya auditi «Qo‘llash»; korporativ karta | naqd emas, provider `fix` (✅ F2.9: «Qo‘llash» → `apply_payment(…, 'fix', …)`); to‘ldirish + avans hisoboti | yo‘q | F2.9, F3.5 |
| Telegram `director_daily`; termal chek | filtr, kassa bloki, nazorat qatori; to‘lovchiga QR kodli chek — «Fiskal chek emas» (2026-12-27 — egasi) | — | F0.12, F1.15, F1.13 |

**Qo‘lda qoladi:** kechki sanash va inventarizatsiya (qonun; tizim dalolatnomani tayyorlaydi); qog‘oz imzolar (ERI —
F6.2); fiskal chek raqamini kiritish (F6.1); bank satrlari va komissiyalar (F3.2–F3.4); bankdan to‘langan xarajatni
kiritish (F3.2 gacha); avans hisobotidagi ortiqcha sarf (F2.6 gacha); soliq provodkalari (F4.7 / F6.3); rahbarga berilganni
tasniflash va statutor hisobot topshirish (buxgalter).

**Statiya bo‘yicha to‘liqlik:** kassa xarajati — ishga tushirishdan; bankdan to‘langan xarajat — ishga tushirishdan
(qo‘lda), F3.2 dan import bilan; hisobdor xaridlari — F2.6 (yanvar qog‘ozda, qulfdan oldin kiritiladi); maosh — RP-09 da
2-bosqichdan (✅ F2.5: `payroll_lines` × lavozim), bosh kitobda 4-bosqichdan; karta va komissiya — 3-bosqich; eskirish va kelgusi
davr — 4-bosqich; 2026-yil noyabr — 2027-yil yanvar eski «Buxgalteriya» yozuvlari — ✅ F2.3 (reliz 27): buxgalter tasnifi va oy
imzosi; imzogacha oy «qisman: N tadan M tasi tasdiqlangan», tasdiqlanmagan yozuv RP-09 da «≈».

### 4.17 Texnik dizayn asoslari
- **Migratsiyalar** (`rls-initplan.sql` dan yuqorida, zanjir himoyasi, qayta bajariladigan, o‘z revoke’lari bilan):
  `fin-prereq.sql` (0), `fin-core.sql` + `kassa.sql` (1a), `fin-rights.sql` (1b / 2; orqaga qaytarish — faylning o‘zida:
  `fin_rights_on = off` va deploy, reliz o‘zgarmaydi: tozalash bo‘limi siyosat va ko‘rinishlarni o‘chiradi, `app.acc_read()` kaliti
  o‘chadi — `students_billing` va sahifadagi buxgalter bo‘limlari ham; ✅ 1b: F1.21 buxgalter o‘qish ro‘yxati), `fin-exp.sql` (2; ✅ F2.1 — xarajatlar reyestri), `fin-cp.sql` (2; ✅ F2.2 — kontragent kartasi, RP-10), `kassa-fix.sql` (2; ✅ F2.13 — qayta tasnif dalolatnomasi; jadvali `cash_doc_fixes` — `kassa.sql`), `fin-class.sql` (2; ✅ F2.3 — noyabr–yanvar eski xarajatlar statiya tasnifi va buxgalter imzosi; zanjirda `fin-matrix.sql` dan oldin), `fin-matrix.sql` (2; ✅ F2.5 — RP-09 statiya matritsasi va maosh taqsimoti), `fin-guard.sql` (2; ✅ F2.9 — to‘g‘ridan-to‘g‘ri yozuv detektori va qulfi, barcha pul funksiyalarida bayroq; zanjirda rls-* fayllaridan oldin — bayroq har deployda qayta qo‘yiladi),
  `fin-bank.sql` (3), `fin-gl.sql` (4). Mavjud
  funksiyalar o‘z faylida tahrirlanadi. Yordamchilar `is_accountant`, `fin_list2`, `kassa_reader`, `kassa_operator` —
  `v_fns` ga (alohida `fin_reader` kerak bo‘lmadi: buxgalter o‘qishi — `is_accountant` siyosatlari va `*_acc` ko‘rinishlari).
- **1a jadvallari:** `gl_accounts`, `fin_articles`, `fin_category_map`, `fin_op_rules`, `fin_org` (sozlamalar;
  T1/L1/limit — direktor), `fin_signatories`, `fin_counterparties` (minimal), `cash_desks`, `doc_counters`, `cash_docs`
  (tur, holat draft/approved/posted/void, kassa, yil, raqam, `businessDay`, `capturedAt`, tomon, asos hujjati,
  `fiscalNo`, `sourceSnapshot`, `reversalOf`, noyob `clientRef`, tasdiqlar), `cash_doc_lines` (statiya, hisobvaraq,
  summa, analitika, xarita versiyasi), `payment_allocations`, `cash_days` (qoldiqlar, sanalgan, farq, o‘tkazilmagan
  yozuvlar, `cashierUid`, xesh, kim yopgan/tekshirgan), `cash_day_events`, `cash_counts`, `cash_handovers` (ikki bosqichli
  smena topshirish: kutilmoqda → qabul qilindi / bekor qilindi), `fin_snapshots`, `cash_doc_fixes` (F2.13: qayta tasnif dalolatnomasi —
  oldingi / yangi holat, «QT-» raqami tasdiqda; kassa hujjatining o‘zi o‘zgarmaydi); hammasida
  `id`. Eski jadvallarga faqat bo‘sh bo‘lishi mumkin bo‘lgan ustunlar (`cashDocId`, `statusAt`, `fiscalNo`,
  `articleId`, `method`, refund `status` va boshqalar).
- **Yozish:** faqat SECURITY DEFINER RPC (`search_path`, aniq rol); yozish siyosatlari yo‘q; eski qator va hujjat bitta
  tranzaksiyada; triggerlar faqat himoya qiladi, provodka qilmaydi; boshlang‘ich ma’lumot `ON CONFLICT DO NOTHING`.
- **Qulflar tartibi:** L0 `iqror_doc:<clientRef>` → L1 `iqror_pay:<kanonik sid>` → L2 maosh triggerlari → L3 biznes
  qatorlari → L4 `iqror_desk:<desk>` (eksklyuziv) → L5 `doc_counters` (oxirgi). Webhook’lar faqat L1–L3.
- **O‘quv KO-1:** L1 ostida surat → `apply_payment` → farq: 4010 / 6310 / naqdsiz 6310→4010; `payment_allocations`.
- **Bekor qilish:** rolsiz `app.tuition_reverse_core` (namuna — `app.reprice_invoice_core`), keyin pul harakati
  bo‘lmasa; `notify_queue` `'pay__<id>'` «skipped»; `kassa_void_replace` tavsiya bonusini yangi to‘lovga o‘tkazadi; maosh
  avansi qulflangan oyda — storno.
- **`createdAt`** (F0.14): tizim bo‘lmaganlar uchun `now()`, UPDATE da eski qiymat; tizim (webhook, Click prepare)
  mustasno. **Webhook’lar:** payments da faqat shu trigger va 2-bosqichda faqat jurnal yozadigan detektor.
- **Bosh kitob (4):** yangi hujjatlar o‘z RPC sida; eski va onlayn manbalar deterministik sverka-provodkachi orqali
  (storno + versiya; qulflangan davr — joriy davrda tuzatma); provodka triggerlari yo‘q.
- **Test soati:** `app.fin_today()` faqat test bazasida saqlangan soatni o‘qiydi. **UI:** `assets/js/fin-kassa.js`,
  `fin-print.js`, `fin-words.js`, `fin-xlsx.js`; ro‘yxatga olish `buildTabs` (admin.html:1809-1842), `NAV_GROUPS`
  (1882), `ROLE_TABS` (1408-1411), `renderTab` (2029-2063); navbat stublari admin.html da; yangi CSS yo‘q; eksport —
  rol tekshiruvli RPC.

### 4.18 Hisobotlar katalogi
| ID | Hisobot | Bosq. |
|---|---|---|
| RP-01 | KO-4 kassa kitobi (kun / davr, 2 nusxa) | 1a |
| RP-02 | Kassirning kunlik hisoboti: kun boshi, KO-1 va KO-2 ro‘yxati, jamlar, kun oxiri, sanash va farq, statiya bo‘yicha, tomon bo‘yicha («kimdan / kimga qancha»), o‘tkazmalar, kanallar (ma’lumot), kutilayotganlar, limit | 1a |
| RP-03 / 04 | KO-3 jurnallari; kassa kitobi XLSX (FD-28) | 1b |
| RP-05 | Telegram kassa bloki + nazorat qatori (moslik, ochiq kunlar, bekor qilishlar, farqlar) | 1a |
| RP-06 | Nazorat ro‘yxati (ochiq / tekshirilmagan kunlar, bekor qilish, qayta ochish, farq va 5910, KO-1 siz naqd, tasdiq kutayotgan KO-2, eski qaytarishlar, oflayn, fiskal istisno, «boshqa» tomonlar, limit, raqamlash, 4230/4290 muddati) | 1a |
| RP-07 | Hisobdor kartochkasi (yosh — 2) | 1a–2 |
| RP-08 / 09 | Oy statiya matritsasi (kassa — ✅ 1b, `kassa_matrix`; F2.13 dan — qayta tasniflangan order amaldagi statiya bilan); barcha usullar bo‘yicha matritsa (o‘quv va kalendar yili, maosh taqsimoti — ✅ 2, F2.5: `fin_matrix`, XLSX) | 1b / 2 |
| RP-10 / 11 / 12 | Kontragent ko‘chirmasi (✅ 2, F2.2 — `fin_cp_statement`: pul harakati; qarz qoldig‘i — bosh kitob bilan, 4-bosqich; F2.13 dan — qayta tasniflangan order amaldagi oluvchida, «QT-n» belgisi bilan); kanallar bo‘yicha pul; bank reyestri va 5710 qoldiqlari | 2 / 3 |
| RP-13…16 | Jurnal, OSV, kartochka va tahlillar; oylik eksport to‘plami E1–E8: kassa qismi E1–E4 (✅ 1b, F1.22 — KO-3, statiya matritsasi, kassa kunlari, hisobdorlar), bosh kitob qismi E5–E8 (jurnal, OSV, kartochkalar, tahlillar) | 4 |
| RP-17…21 | 1/2-shakl (FD-45 bo‘yicha 3/4 ham); BHMS 9 pul oqimi (230 + 220 + 221 = 240); hisoblash asosidagi matritsa; ota-ona ma’lumotnomasi; nazorat hisobotlari | 5 |
| RP-22 | Haftalik KPI (o‘z vaqtida yopilgan kunlar, tekshirilmagan, farqlar, EX-49 ulushi, muddati o‘tgan avanslar) — ✅ 1b, `kassa_kpi` | 1b |
| RP-23 | Kassirning oylik hisoboti (egasi, 2026-12-18): oy boshi / oxiridagi qoldiq, kirim va chiqim (KO-3 bilan bir manba), har kun — holat, qoldiqlar, sanalgan, farq, orderlar soni, Z-hisobot, kassir; statiya va operatsiya bo‘yicha; ogohlantirishlar (yopilmagan kun, kamomad / ortiqcha, qabul qilinmagan smena, tekshirilmagan kun, Z, bog‘lanmagan yozuvlar, qarorsiz kamomad, qoldiqlar mosligi); chop etish (lotin) va XLSX (FD-28) — ✅ reliz 61, `kassa_month_report`. Shu reliz bilan: kun yopilganda «hisobotlar tayyor» oynasi (KO-4, RP-02, INV-16, kun Excel’i), istalgan kunning RP-02 si, Direktorga Telegram — kun yopilganda va oy boshida (`auth/tg-daily.cjs`) | 1b |

---

## 5. Bosqichlar
**Mehnat va kalendar.** Hajm — mehnat, muddat emas. Mehnat: 0 ≈ 11,5 (+ ≈ 6 kun maktab tomonida); 1a ≈ 53; 1b ≈ 7,5;
2 ≈ 33 (buxgalter izohlaridan F2.13–F2.16 qo‘shildi, 2026-11-26); 3 ≈ 16,5; 4 ≈ 26; 5 ≈ 8,5; 6 ≈ 10,5; **jami ≈ 166,5 dasturchi-kun**. 0 + 1a ≈ 64 kun, 9-noyabr – 31-dekabr esa
45 ish kuni (Du–Sh, 8-dekabr va 1-yanvar bayram): bitta dasturchining odatiy tezligida sig‘maydi, reja shu repozitoriyda
kuzatilgan tezlikka tayanadi va darvozalar bilan himoyalanadi. **Yo‘l nazorati — 28-noyabr:** yadro (F1.1–F1.4) lokal
stendda boshidan oxirigacha ishlasa yanvar tasdiqlanadi, aks holda ishga tushirish 1-fevralga suriladi (boshlang‘ich
qoldiq — yanvar oxiridagi sanash).

| Darvoza | Shart | Muddat |
|---|---|---|
| G1 Fiskal | Har naqd va POS to‘lovga ro‘yxatdan o‘tgan NKM / virtual kassa (yozma); bo‘lmasa — ishga tushirishgacha ro‘yxatdan o‘tkazish | 12-dekabr |
| G2 Hisob siyosati | FD-04, 05, 07, 09…14, 20, 21, 26 tasdiqlangan — buxgalter tasdiq varag‘i `docs/moliya/shakllar.md` Sh-8 (B1–B22) | 21-noyabr (vaqtincha) / 12-dekabr |
| G3 Maosh | F0.18; FD-44 yozma; dekabr vedomosti maosh kunidan oldin tasdiqlangan | 19-dekabr / dekabr maosh kunidan oldin (qaysi kun bo‘lmasin — egasi, 2026-11-16) |
| G4 Qabul sinovi | Kassir, moliya menejeri, buxgalter, direktor sinov stendida imzolagan | 26-dekabr |
| G5 Buyruqlar | F0.3 imzolangan | 12-dekabr |
| G6 Yil yakuni | 30-dekabr sanashi (31-dekabr kassa naqd ishlamaydi), qog‘oz daftarlarni yopish, sozlamalar, boshlang‘ich qoldiq; «31-dekabr holati» surati va qulf — 4-yanvar ertalab | 30-dekabr (egasi, 2026-11-16) |

Barcha darvozalar bo‘yicha yakuniy tekshiruv — 26-dekabr (egasi, 2026-11-16); biror shart bajarilmasa — zaxira sana 1-fevral.

### 0-bosqich — Qarorlar, tayyorgarlik, oraliq qoidalar (9–28-noyabr)
Maqsad: 1a uchun qarorlar va siyosat, qarorga bog‘liq bo‘lmagan kod tuzatmalari, oraliq qoidalar, maosh va stend tayyorligi.

**Holat (2026-11-10, A relizi):** F0.1 bajarildi (egasi qarorlarni topshirdi, §6). Kodda bajarildi va lokal sinovdan
o‘tdi: F0.10 (`verify-db.sh` — trigger, cheklov, indeks), F0.11 (sinov to‘plami: `test-fin-prereq.sql`,
`test-fin-race.sh`, `test-fin-parity.cjs`; superuser bo‘lmagan zanjir egasi bilan to‘liq qurish lokalda mumkin emas —
Supabase event trigger’ni supautils orqali ruxsat beradi; deploy bitta tranzaksiyada bo‘lgani uchun xavfsiz. 2026-12-14 dan —
mumkin: `migration/test-chain-nosuper.sh` faqat event trigger buyruqlarini superuser nomidan bajaradi (supautils o‘rnida)), F0.12
(`app.counts_as_receipt`, `app.pay_day`, `app.fin_receipts`; `director_daily` + «kechikib kiritilgan» qatori), F0.13,
F0.14, F0.15 (`record_manual_payment`, admin outbox), F0.16 (RF-01, 02, 03, 05, 06, 07). F0.19 — `docs/moliya/oraliq-qoidalar.md`.
Mustaqil ko‘rikdan keyin: **F0.17 (RF-04) shu relizga kirdi** — `apply_payment` / `apply_to_invoice` musbat summani faqat
payments qatori, ichki RPC bayrog‘i, Direktor yoki server bilan qabul qiladi (eski mijozlar ishlayveradi, majburiy qayta
yuklash kerak emas); NaN / Infinity summalar barcha pul RPC’larida rad etiladi; `student_credit` — faqat RPC’lar orqali.
F0.18 (prod, faqat o‘qish): vedomost tasdig‘i 2026-12 dan yoqilgan; takroriy maosh ID 2 ta — tuzatilishi kerak; noyabr
vedomosti tizimda tayyorlanmagan. F0.3 — `docs/moliya/buyruq-namunalari.md`.

**Egasining javoblari (2026-11-10):** naqd va terminal to‘lovlari uchun ro‘yxatdan o‘tgan onlayn / virtual kassa (fiskal
chek) **bor** — G1 uchun yozma tasdiq (F0.5) qoldi; buxgalter — **maktab xodimi**, rejaning hisob qismini 21‑noyabrgacha
ko‘rib chiqadi (G2); kassa limiti bo‘yicha javob **yo‘q** (F0.4 ochiq — tizimda limit 0, ya’ni faqat ogohlantirish);
sinov nusxasi **yangi domen ochmasdan** — asosiy sayt manzilida, boshqa portda (standart 8443).

**Egasi javoblari — 2026-11-16 (ishga tushirish savollari).** Egasi savollarga javob berdi, qolgan qarorlarni ijrochiga topshirdi;
qarorlar `ishga-tushirish.md`, `buyruq-namunalari.md`, `oraliq-qoidalar.md`, `yoriqnomalar.md`, `shakllar.md` va §6 ga kiritildi.
Buxgalter savollari (B1–B22) — `shakllar.md` Sh-8 tasdiq varag‘ida (21-noyabr — vaqtincha, 12-dekabr — imzo, 19-dekabr — B19).
- 1 · Oraliq qoidalar e’lon qilingan → 16-noyabrdan amalda (F0.19).
- 2 · «Boshlaymiz» → kassa 2027-01-04 da ishga tushadi; 26-dekabr — G1–G6 bo‘yicha yakuniy tekshiruv; shart bajarilmasa — 1-fevral (FD-01).
- 3 · Yashirin o‘rnatish ≈21-dekabr (dushanba), ish vaqtidan keyin → shartlar o‘zgarmagan (1-qabul sinovi, buxgalterning stenddagi ko‘rigi — yozma).
- 4 · Sanash 30-dekabr → komissiya sanashi va ishga tushirish kechasi amallari — 30-dekabr (chorshanba) kechqurun; 31-dekabr kassa naqd ishlamaydi
  (istisno — qog‘oz order, 4-yanvar ertalab qayta sanash); «31-dekabr holati» surati qulf bilan — 4-yanvar ertalab (G6, CT-19, §4.12, §8.4).
- 5 · Kassa du–ju → shanba, yakshanba va 1–3-yanvar yopiq; soatlar — ichki kassa nizomida; Telegram kunlik hisoboti du–ju, kassa yopilgach;
  yanvar bayram / ta’til kunlari ro‘yxatga oldindan.
- 6 · Kassir — G‘aznachi lavozimi → **yangilandi (2026-11-17, pastda):** tizimda «Kassir» roli (kirim, chiqim, kunni ochish va yopish,
  kunlik hisobot — KO-4); o‘rinbosar — buyruq bilan, qo‘shimcha «Kassir» roli (MM va HR emas; sarlavhada «Rol: … ▾» bo‘lsa — undan «Kassir»ni tanlaydi);
  «G‘aznachi» tizim roli kassa xodimlariga berilmaydi, shu roldagi hisob naqd bilan ishlasa — Direktor «Kassir»ga almashtiradi;
  naqdni faqat ikkisi oladi va beradi, Direktor — favqulodda (FD-16, FD-30, 3-buyruq).
- 7 · 1-ro‘yxat o‘rinbosari → buyruq bilan tayinlangan o‘rinbosar, MM emas (FD-08).
- 8 · 2-ro‘yxat → chiqimlarni asosan MM tasdiqlaydi, kunni tekshirish va avans hisobotlari — buxgalter; o‘zaro almashadi, telefondan ham (FD-18).
- 9 · Komissiya → rais — Direktor; a’zolar — bosh buxgalter va MM; kassir (g‘aznachi) va zavxoz sanashda qatnashadi (2-buyruq, CT-19).
- 10 · Har kimning o‘z hisobi (kassir, o‘rinbosar, MM, buxgalter, HR, Direktor) → 30-dekabrgacha xodim kartasiga bog‘langan
  (HR va MM — vedomost yuborilishidan oldin, aks holda o‘z maoshi direktor tasdig‘isiz qoladi; G3), F.I.Sh. to‘liq; «Buxgalter» roli —
  yashirin o‘rnatishdan keyin; HR hisobi faol.
- 11 · Hisobdorlar puli → 30-dekabrgacha yopiladi; Sh-7 — 31-dekabr holatiga nol qoldiq; yanvarda eski pul bo‘yicha hisobot va qaytim yo‘q (F0.7).
- 12 · Moddiy javobgarlik shartnomasi → kassir (g‘aznachi) va o‘rinbosar (kerak bo‘lsa zavxoz); matn — yurist; 12-dekabrgacha (G5).
- 13 · T1 → qo‘yiladi; summa buyruqda va «⚙ Sozlamalar»da bir xil (FD-17).
- 14 · Kassa limiti → bank bilan kelishiladi («⚙ Sozlamalar»dagi tavsiya bilan ariza); inkassatsiya — har juma, kunlar va maydalik
  «⚙ Sozlamalar»da (egasi qarori 2026-11-26 — buxgalter tartibi; FD-22, F0.4).
- 15 · Yuridik shaxsga kassadan naqd → chegara 0, asosiy yo‘l — bank o‘tkazmasi (FD-47).
- 16 · L1 → 0 (FD-14).
- 17 · Boshqa naqd tushum → forma — maktabning o‘z sotuvi; chet el valyutasi qabul qilinmaydi (§4.0, FD-40).
- 18 · Fiskal kassa → yozma tasdiq 12-dekabrgacha (G1, F0.5); chek turi va IKPU kodi — buxgalter (FD-29).
- 19 · Chek — NKM dan → ro‘yxatdan o‘tgan kvitansiya daftari bor; internet uzilganda — apparatning oflayn rejimi (FD-23).
- 20 · Karta terminali shu NKM da → bitta Z-hisobot; aka-uka / opa-singilga alohida chek (FD-29, FD-49).
- 21 · Kassa joyi va qog‘oz zaxira → 30-dekabrdagi sanashgacha; yo‘riqnomalar va shakllar — 14-dekabrgacha; «Q» blankalarini buxgalter raqamlaydi (FD-06).
- 22 · Takroriy maosh ID → 2 tasini Direktor «Yangi noyob ID berish» bilan tuzatadi; noyabr vedomosti maoshdan oldin, HR tasdig‘i (G3, F0.18).
- 23 · Dekabr maoshi → vedomost maosh kunidan oldin tasdiqlanadi, qaysi kun bo‘lmasin (G3).
- 24 · Buyruqlar → 12-dekabrgacha; 1-buyruq 5-bandi — ijroni Direktorning o‘zi nazorat qiladi (G5, F0.3).
- 25 · «MChJ» shakli → guvohnomadagidek, buxgalter tekshiradi; namunalarda bo‘sh joy; «⚙ Sozlamalar»ga 30-dekabr kechqurun (F0.6).
- 26 · Jonli yangilanish → shu hafta; SINOV tozalash va «🔐 Qaytarish PIN» — javob berilmagan, ochiq.
- 27 · Click / Uzum kodi → (a): to‘lov yozuvlarida kod o‘rnida «[kod]», ochilgan kodlar bir marta almashtiriladi, eski kod faqat to‘lovda ishlaydi — kodda bajarildi (kod: 2026-11-17; 16-noyabr haftasidagi yangilanish bilan chiqadi).
- 28 · Ismli fayllar → to‘liq nusxalar Direktorning xavfsiz arxivida, buxgalterga ismsiz; MM fayllari (qarzdorlar CSV, A4 hisobot) — ismsiz (FD-28)
  — kodda bajarildi (kod: 2026-11-17, 16-noyabr haftasidagi yangilanish bilan chiqadi; «Xodimlar davomati» oylik A4 hisoboti ham —
  MM va kassirga ismsiz).
- 29 · 8 ta ma’lum cheklov → qabul qilindi; eski «biriktirilmagan» naqd to‘lovlar 30-dekabrgacha tekshiriladi.
- 30 · Stend va server ishlari → server huquqi bor shaxs (egasi yoki u tayinlagan administrator): stend shu haftadagi yangilanish bilan,
  14-dekabrdan oldin; yashirin o‘rnatish, tekshiruv, orqaga qaytarish va 2 haftalik navbatchilik ham (F0.20, §8.8).
- 31 · O‘qitish → davomiylik qabul qilindi; kun va soat — taklif jadvali (`ishga-tushirish.md` §1, §8.7).
- 32 · Parallel nazorat → MM Click / Uzum kabinetlari va bank hujjatlari bilan solishtiradi; 3 ish kuni farqsiz — Direktor imzolaydi (Sh-6).

**Egasi ko‘rsatmasi — 2026-11-17 (kassir roli).** «Kassir rolini g‘aznachiga berib qo‘yibmiz, kassir roli aslicha qolsin. Kassir
kirim-chiqimlarni ham kirita olsin va kunlik kirim-chiqim hisoboti tayyorlay olsin.» → 6-band yangilandi: kassir — G‘aznachi
lavozimidagi xodim (HR kartasida lavozim «G‘aznachi»), tizimda «Kassir» roli: kirim (KO-1 — «💵 To‘lov», «+ Kirim»), chiqim
(«+ Chiqim so‘rovi» → 2-ro‘yxat / Direktor tasdig‘i → pulni kassir beradi), kunni ochish va yopish, kunlik hisobot
(«🖨 Kunlik hisobot», KO-4) — bularning hammasi «Kassa» bo‘limida shu rolga bor; o‘rinbosarga qo‘shimcha «Kassir» roli; «G‘aznachi»
tizim roli kassa xodimlariga berilmaydi (FD-30). Hujjatlar moslandi (FD-16, FD-30, §4.13, 3-buyruq, `ishga-tushirish.md` 2-bo‘lim,
`yoriqnomalar.md` 1- va 3-bo‘limlar, Sh-3, Sh-5); dastur ham moslanadi (kod: 2026-11-17): rol tanlash ro‘yxatida «Kassir» tavsifi
kirim, chiqim va kunlik hisobotni aytadi, HR lavozimi «G‘aznachi» bo‘lgan xodimga tizim «Kassir» rolini tavsiya qiladi.

**F0.20 tayyor (`sinov/`):** `install.sh` / `update.sh` / `reset.sh` / `remove.sh` — alohida `iqror_sinov` bazasi, ikkinchi
PostgREST (faqat 127.0.0.1, o‘z JWT siri), kirish emulyatsiyasi bilan Node server, alohida nginx bloki; faqat to‘qima
ma’lumot; jonli baza, nginx sayt fayli va xizmatlarga tegmaydi (`--dry-run` bor). Soxta server muhitida (haqiqiy nginx,
Postgres, PostgREST) 107 stsenariy va brauzerda 39 tekshiruv o‘tdi; haqiqiy serverda hali ishga tushirilmagan — egasi
o‘rnatadi (`sinov/README.md`). Qoldi: maktab tomonidagi F0.2, F0.4–F0.8.

| ID | H | kun | Vazifa | Bog‘liq | Qabul mezoni |
|---|---|---|---|---|---|
| F0.1 | S | 0,5 | Qarorlar yig‘ilishi (egasi, MM, buxgalter, kassirlar); [BUX] vaqtincha qabul; kassa modeli | — | 14-noyabrda imzolangan |
| F0.2 | M | 2 | Hisob siyosati to‘plami (repozitoriydan tashqarida), hujjatlar aylanishi grafigi bilan | F0.1 | Kassa qismi 21-noyabr (G2) |
| F0.3 | S | 0,5 | Buyruqlar: imzo ro‘yxatlari; inventarizatsiya komissiyasi; o‘z shakllari; hujjatlar aylanishi grafigi; kassir va o‘rinbosar; to‘liq moddiy javobgarlik shartnomalari; ichki kassa nizomi | F0.1 | 12-dekabr (G5) |
| F0.4 | S | 0,5 | Kassa limiti (yanvarda bankka ma’lumotnoma) | — | Limit ma’lum |
| F0.5 | S | 0,5 | Fiskal holat: NKM / virtual kassa, IKPU, Click/Uzum/QR; VM 943, 4-band bo‘yicha yozma xulosa | — | Yozma javob (G1) |
| F0.6 | S | 0,5 | Ishga tushirish ma’lumotlari (nom, STIR, joy, imzolar, nominallar, printer) | F0.1 | Sozlamaga kiritiladi |
| F0.7 | S | 0,5 | Hisobdorlar qoldig‘i bo‘yicha imzolangan ma’lumotnomalar (31.12 holatiga, nol qoldiq; pul 30-dekabrgacha yopiladi — egasi, 2026-11-16) | — | Imzolangan |
| F0.8 | S | 0,5 | Bank ko‘chirmasi namunasi | — | Olingan |
| F0.9 | S | 0,5 | Noyabr solishtiruvi (faqat o‘qish), ochiq masalalar — yopiq ilovaga | — | Topshirilgan |
| F0.10 | S | 0,5 | verify-db: trigger, cheklov, indeks izlari | — | Farqlar ro‘yxati |
| F0.11 | M | 2 | Lokal test bazasi: superuser bo‘lmagan zanjir egasi, PostgREST, saqlanadigan test soati, `test-kassa.sql`, parallel skript | — | Faqat ROLLBACK |
| F0.12 | S | 0,5 | Yagona kirim ta’rifi; `director_daily` tuzatmasi; JS↔SQL moslik | F0.11 | admin.html bilan bir xil |
| F0.13 | S | 0,5 | Indekslar (payments, staff_advances, expenses) | — | EXPLAIN |
| F0.14 | S | 0,5 | Server vaqtlari (`createdAt`, `statusAt`; tizim mustasno) | F0.11 | payments `npm test` yashil |
| F0.15 | M | 2 | `record_manual_payment` atomar RPC; outbox shu orqali | F0.14 | Yetim «pending» yo‘q; qayta yuborish «dup» |
| F0.16 | S | 0,5 | Huquqlar I: RF-01, 02, 03, 05, 06, 07 | F0.15 | Rol testlari |
| F0.17 | M | 2 | RF-04 (bayroq / core), bitta reliz keyin, majburiy qayta yuklash | F0.16 | Kassir assign/split ishlaydi; direktor yo‘llari ishlaydi |
| F0.18 | S | 0,5 | Maosh tayyorligi (G3): sozlama, ID takrori, HR hisobi (faol; HR va MM hisoblari xodim kartasiga bog‘langan), noyabr vedomosti tizimda | — | Noyabr tasdiqlangan |
| F0.19 | S | 0,5 | Oraliq qoidalar varag‘i (§8.3); Sheet funksiyalari inventari; Drive «faqat ko‘rish» sanasi | F0.1 | Tarqatilgan |
| F0.20 | M | 2 | Sinov va o‘qitish stendi (auth + REST + admin.html, sintetik ma’lumot, alohida kalitlar); UAT stsenariylari | F0.11 | Kassir to‘liq kunni o‘tkazadi; prod o‘qitishga ishlatilmaydi |

Foydalanuvchi: 16-noyabrdan oraliq qoidalar; Telegram jami kassa hisoboti bilan bir xil. Testlar: F0.11 to‘plami,
payments `npm test`, mavjud SQL to‘plamlari, rol testlari.

### 1a-bosqich — Kassa MVP (qurish 16-noyabr – 26-dekabr; jonli — yanvarning birinchi kassa kuni)
Maqsad: Excel kunlik varaqlari, qog‘oz orderlar va tracker kassa reyestri o‘rniga raqamlangan KO-1/KO-2, sanash bilan
yopiladigan kun, KO-4 chop etish, o‘tkazma va naqdsizni ajratish, Telegram.

**Holat (2026-11-10):** server yadrosi, «Kassa» ekranlari, chop etish shakllari va mavjud pul oqimlarining kassaga
ulanishi yozildi va lokal sinovdan o‘tdi — hali **faqat lokal sinov zanjirida** (`run-all.sql` da «--dev \ir»;
`chain.sh --dev`), jonli tizimga chiqmaydi. **2026-12-14 dan — kanonik (jonli) zanjirda** (`ishga-tushirish.md` §3.2, reliz 57). F1.1 `fin-core.sql` + `fin-seed.sql` (92 hisobvaraq, 75 statiya, 21 toifa
mosligi, 20 operatsiya qoidasi); F1.2 `kassa.sql` (jadvallar, I1–I6 va o‘zgarmaslik triggerlari, chop etish jurnali); F1.3
raqamlash va kassa qulfi; F1.4 `kassa-docs.sql` (KO-1, KO-2 so‘rov → tasdiq → to‘lash, bekor qilish, fiskal chek №) va
`kassa-pay.sql` (naqd o‘quv to‘lovi KO-1 bilan bitta tranzaksiyada, taqsimot 4010 / 6310); F1.5 naqd maosh
(`kassa_salary_pay`: maosh to‘lovi + KO-2 bitta tranzaksiyada, vedomost chegarasi; karta — KO siz) va ish haqi avansi
(«+ Chiqim so‘rovi» → tasdiq → pul berilganda avans yoziladi; oy vedomosti qulfi) va o‘zaro hisob (`kassa_offset`: xodimning
yozma arizasi bo‘yicha ish haqidan farzandining o‘quv to‘lovi — maosh to‘lovi, o‘quv to‘lovi va naqdsiz dalolatnoma Dt 6710
Kt 4010 / 6310 bitta tranzaksiyada, faqat Direktor; shu kuni bekor qilish — `kassa_offset_void`; KO-4 da yo‘q); F1.6 qaytarish (Direktor tasdiqlaydi —
balans o‘zgarmaydi; kassir pulni berganda `refund_invoice` shu tranzaksiyada; 1 kundan kechiksa ogohlantirish); F1.7 shu
kunda bekor qilish (o‘quv to‘lovi, maosh, avans, xarajat — bog‘langan yozuv bilan birga); F1.9 va F1.10 `kassa-day.sql`
(boshlang‘ich qoldiq, sanab yopish, farq hujjati, smena topshirish, tekshirish, qayta ochish, kamomad qarori, oflayn / kech
kiritish, o‘qish funksiyalari); F1.12 «Kassa» bo‘limi (`assets/js/fin-kassa.js`); F1.13 mavjud oynalar ulandi («💵 To‘lov»:
fiskal chek №, KO-1; «Maosh berish»: usul; «Xodim avansi» va «Xarajat»: naqd — faqat «Kassa» orqali, naqdsiz — usul +
statiya (toifadan) + kontragent; «Qaytarish»: usul; kassa xarajati «Buxgalteriya»ga o‘zi ko‘chadi; kassa ishga tushgach
naqd yozuvni funksiyani chetlab kiritib bo‘lmaydi — `kassa-links.sql`); F1.14 chop etish (`fin-print.js`: KO-1 + patta,
KO-2, KO-4 2 nusxa, sanash dalolatnomasi — o‘zbek kirill, rus, lotin; «НУСХА» belgisi server jurnaliga tayanadi); F1.15
kunlik hisobot RP-02 (`reportHtml`: kun yakuni, kirim va chiqim orderlari, «kimdan / kimga qancha» — tomon kaliti
bo‘yicha, statiya bo‘yicha, ichki o‘tkazmalar, kanallar, kutilayotganlar, limit; KO-4 bilan bitta server javobidan
tuziladi — jamlari bir xil; ichki hisobot bo‘lgani uchun ilova tilida, chop tili rus bo‘lsa — ruscha), nazorat ro‘yxati
RP-06 («Kassa» sahifasida, 2-ro‘yxat va direktor uchun: 20 tekshiruv, jumladan moslik P1 / P4 / P5 / P8 —
`app.kassa_reconcile`, hisobdorlardagi pul muddati, rahbarga berilgan pul, limit, chop etilmagan KO-4) va Telegram RP-05
(`director_daily` → `app.kassa_daily`: kun jamlari, sanash va farq, bank o‘tkazmalari, nazorat qatori; kassa moduli
bo‘lmasa yoki ishlatilmasa — blok yo‘q); F1.16 `fin-period.sql` — davr surati (`fin_snapshot_take`: o‘quvchilar bo‘yicha
qarz va avanslar, aniqlanmagan tushumlar, kassa qoldig‘i, hisoblagichlar, to‘lanmagan ish haqi, berilmagan qaytarishlar;
o‘zgarmaydi, SHA-256 xeshi qayta hisoblab tekshiriladi; yillik / oylik / qo‘lda, bir kun uchun bir necha versiya) va
davr qulfi (`fin_period_lock`: shu sanagacha to‘lov, xarajat, maosh to‘lovi va avans kiritilmaydi, o‘zgartirilmaydi —
42501; mavjud to‘lovning kuni, summasi yoki kanali o‘zgarsa yoki u bekor qilinsa — eski va yangi kun tekshiriladi;
server (webhook) mustasno; orqaga surish faqat sabab bilan, o‘zgarishlar tarixida; davr faqat shu sanagacha
bo‘lgan kassa kunlari yopilgan bo‘lsa yopiladi, yopilgan davrdagi kassa kuni qayta ochilmaydi); «Kassa» sahifasida «Davr»
oynasi (Direktor — surat va qulf; 2-ro‘yxat — ko‘rish, xeshni tekshirish, JSON yuklab olish — ismsiz, faqat ID bilan:
FD-28, ismli surat jadvalini faqat Direktor o‘qiydi), sana maydonlarida eng erta
sana = qulfdan keyingi kun; F1.11 — kassa ishga tushgach «Maosh berish»ni faqat kassa operatori (naqd) va Moliya
menejeri (karta) ochadi, HR menejer pul bermaydi (server ham rad etadi); F1.18 — `migration/kassa-checks.sql`
(o‘rnatishdan keyingi, faqat o‘qiydigan tekshiruv: 1–10-bandlar tuzilma va huquqlar — `search_path`, ichki `app.*`
funksiyalarning EXECUTE huquqi, RLS va yozish huquqlari, himoya triggerlari, indekslar; 11–22-bandlar ma’lumot
yaxlitligi — kunlar zanjiri, kun jamlari va xeshi, raqamlash, varaqlar, hujjat qatorlari, taqsimot, bog‘lanishlar, moslik
P1 / P4 / P5 / P8, surat xeshlari; chiqishida shaxsiy ma’lumot va summa yo‘q), deploy markeri `app.kassa_version()`
(`fin-version.sql`; sahifa o‘zi kutgan reliz bilan solishtirib «sahifani yangilang» / «server yangilanmagan» deb
ogohlantiradi), `full-deploy.sh` va sinov stendining yakuniy tekshiruviga ulangan; F1.19 — ishga tushirish to‘plami
(`docs/moliya/ishga-tushirish.md` — taqvim, shartlar, texnik tartib, yil yakuni (30-dekabr sanashi, 4-yanvar ertalabki surat va qulf), birinchi kunlar, favqulodda holatlar,
orqaga qaytish; `yoriqnomalar.md` — rol bo‘yicha bir varaqli yo‘riqnomalar; `shakllar.md` — shakllar ro‘yxati va qog‘oz
shablonlari: avans hisoboti, «Q» blankasi va jurnali, sanash va daftarlarni yopish dalolatnomalari, qabul sinovi va
parallel yuritish varaqlari); «⚙ Sozlamalar»da imzo egalari (1- va 2-ro‘yxat) va ruscha nom; «Buxgalter» roli (F1.21 dan
oldinga tortilgan minimal qism: «Tasdiqlash» va «Kassa» — so‘rovni tasdiqlash, kunni tekshirish, nazorat ro‘yxati; pul
amallari yo‘q; rol faqat kassa moduli o‘rnatilgan tizimda beriladi; o‘qish huquqlari — 1b, F1.21 ✅). Kassa hujjatiga bog‘langan
to‘lov qatorini (KO-1, o‘zaro hisob dalolatnomasi) faqat kassa funksiyalari o‘zgartiradi (`trg_kassa_pay_guard`: summa,
kanal, o‘quvchi, holat, kun, havola, fiskal № — boshqa yo‘l bilan rad; bekor qilish — hujjat orqali); biriktirilmagan
to‘lovni qaytarish — Dt 6390 Kt 5010 (OP-16). Avans hisoboti (F2.6 dan oldinga tortilgan minimal qism, buxgalter ko‘rigi
M1/M2): «Kassa» → «Avans hisoboti» — naqdsiz dalolatnoma (`nc_adv_report`), har chek qatori Dt statiya hisobvarag‘i Kt 4230,
xarajat «Buxgalteriya»ga o‘zi ko‘chadi (usul «hisobdor orqali»; qo‘lda bunday xarajat yozilmaydi), hisobdor qoldig‘i =
berilgan − qaytim − hisobotlar; hisobot qoldiqdan oshmaydi (ortiqcha sarf — F2.6); oldingi avansi hisobotsiz xodimga yangi
avans — faqat Direktor tasdig‘i bilan (so‘rovda ham, pul berishda ham tekshiriladi); moslikda P4 «adv». Onlayn kassa
Z-hisoboti (F1.26, buxgalter ko‘rigi M6): kunni yopishda Z raqami va undagi naqd va karta sotuvi kiritiladi, tizim fiskal chekli
KO-1 va terminal to‘lovlari bilan solishtiradi; kiritilmagan, «yo‘q» yoki mos emas — kun qatori, nazorat ro‘yxati, Telegram,
kunni tekshirishda izoh majburiy; keyin kiritish / tuzatish — «Z» tugmasi; kunlik hisobotda Z bo‘limi. Yuridik shaxsga (yetkazib
beruvchi / tashkilot) kassadan naqd xarajat (F1.27, M3): so‘rov oynasida ogohlantirish, Direktor tasdig‘i (chegara — sozlama,
standart 0), nazorat ro‘yxatida oxirgi 30 kun. KO-3 kassa orderlari jurnali (F1.22, M4): oy yoki chorak bo‘yicha, bekor
qilinganlari bilan, qoldiqlar mosligi, chop etish (KO-3 shakli, uch tilda) va XLSX (summa — son, sana — Excel sanasi; FD-28:
kassirda yo‘q, Moliya menejeri va buxgalterga ismsiz — ID bilan, jismoniy shaxs hujjatining asosi va sababisiz; Direktorga
to‘liq). RP-08 oylik statiya matritsasi (`kassa_matrix`): statiya × kun, bank bilan ichki o‘tkazma alohida, kunlik jamlar va
qoldiq — KO-3 va KO-4 bilan o‘zaro tekshiriladi; chop etish haftalar kesimida, Excel — kunlar bo‘yicha. Buxgalter uchun oylik
kassa to‘plami (`kassa_month_pack`, E1–E4): bitta Excel — KO-3, statiyalar, kassa kunlari (KO-4 jamlari, sanash, Z),
hisobdorlar (4230); 2-ro‘yxatga ismsiz (FD-28). Eslatmalar (F1.24): muddati o‘tgan avans hisoboti — «Kassa» sahifasida va
Telegram nazorat qatorida (qolganlari — yopilmagan / tekshirilmagan kun, 5910, eski qaytarish, limit — avvaldan). RP-22 haftalik
KPI (F1.25, `kassa_kpi`): o‘z vaqtida yopilgan kunlar, tekshirilmagan, farqlar, EX-49 ulushi (maqsad ≤ 2 %), muddati o‘tgan
avanslar — «KPI» oynasi (8 hafta) va dushanba kungi Telegram qatori. Raqam seriyalari (4.14): o‘zaro hisob «ЎҲ-» va avans
hisoboti «А-» — dalolatnomalardan («Д-») alohida hisoblagichlar bilan; chop etishda o‘z sarlavhasi («Ўзаро ҳисоб
далолатномаси», «Аванс ҳисоботи»). Modul relizi 12 (kassa moduli mustaqil ko‘rigining yakuniy tuzatishlari; 11 — ko‘rik tuzatishlari,
10 — F1.21 buxgalter roli). Sinov kassasi (CT-20)
hujjatlari «Buxgalteriya» va avans jadvallariga ko‘chmaydi. Bo‘lim faqat serverda kassa funksiyalari bo‘lganda
ko‘rinadi; ishga tushirish kunigacha barcha oynalar avvalgidek ishlaydi. Sinovlar: `test-kassa.sql` 339,
`test-kassa-pay.sql` 195, `test-kassa-links.sql` 163, `test-kassa-report.sql` 169, `test-fin-period.sql` 42,
`test-kassa-checks.sql` 55 (toza holat va har band uchun ataylab buzilgan holat; 23-band — himoya mantig‘i barmoq izlari,
24-band — vazifalar ajratilishi ma’lumotda), `test-fin-rights.sql` 125 (buxgalter o‘qish huquqlari — yopiq ro‘yxat, D6/D7,
orqaga qaytarish), `test-fin-prereq.sql` 95, `test-kassa-race.sh` 59 (8 × 200 parallel, 10 % ROLLBACK; takror kalit, ikki
katta chiqim, ikki tasdiq, hisobdor va maosh qaytimlari, kunni yopish, smena topshirish, fiskal chek takrori, kassani qayta
to‘xtatish, qaytarish oynasi kaliti), `fin-print.test.mjs` 38, `fin-words.test.mjs` 7, `fin-kassa.test.mjs` 42, `tg-daily.test.cjs` 50. Brauzer ssenariylari repo’da — `tests/kassa-e2e` (lokal stend, sintetik
urug‘; ishga tushirish va kutilgan sonlar — o‘sha papkadagi README): o‘n olti kassa ssenariysi (468 tekshiruv) eski va yangi
dizaynda (2026-11-24 dan — faqat yangi dizayn; to‘liq to‘plam 25 o‘tish, 647 tekshiruv — `SESSIYA-ISHLARI.md` §86), 1440 va 390 px; qo‘lda to‘lov va eski oqimlar kassasiz va «kassa o‘rnatilgan, ishga tushmagan» holatda (56
tekshiruv); oxirgi to‘liq o‘tish — 2026-11-15, reliz 12: 36 o‘tish, 992 tekshiruv — hammasi o‘tdi. Yakka chuqur ko‘rik ikki marta o‘tkazildi (topilmalar
va tuzatishlar — `SESSIYA-ISHLARI.md`, 62- va 64-bo‘limlar); buxgalter ko‘zi bilan ko‘rik — 2026-11-12 (Claude Docs
hisoboti, `SESSIYA-ISHLARI.md` 66-bo‘lim): to‘sib qo‘yuvchi topilma yo‘q, 6 ta muhim (M1–M6; M1–M4 va M6 bajarildi —
66–69-bo‘limlar; M5 — bankdan limit xati, maktab), 12 ta hisob siyosati qarori buxgalter imzosini kutadi. Mustaqil (ko‘p
agentli) ko‘rik kassa moduli uchun 2026-11-13…14 da o‘tkazildi (F1.21 uchun avvalroq — `SESSIYA-ISHLARI.md` 76-bo‘lim):
tasdiqlangan topilmalar guruhlab tuzatildi (reliz 11; yakuniy ko‘rik topilmalari — reliz 12), qabul qilingan cheklovlar — `ishga-tushirish.md`, «Ma’lum va qabul
qilingan cheklovlar». Brauzer ssenariylari ko‘rikda o‘zgargan oqimlarga moslandi (2026-11-15; yangi k14–k16). Qoldi: jonli
zanjirga o‘tkazish — yashirin o‘rnatish kunida, qabul sinovi va buxgalter ko‘rigidan keyin (`ishga-tushirish.md`, 3.2-band);
F1.20 (RLS relizi) — 1b-bosqichda.

| ID | H | kun | Vazifa | Bog‘liq | Qabul mezoni |
|---|---|---|---|---|---|
| F1.1 | M | 2,5 | `fin-core.sql`: rol yordamchilari, ma’lumotnoma jadvallari, `fin_org`, `fin_signatories`, `fin_counterparties`, kassalar, hisoblagichlar; RLS + revoke | F0.11; FD-09/10/11 | To‘g‘ridan-to‘g‘ri DML rad; ma’lumotni buxgalter ko‘rgan |
| F1.2 | M | 2 | `kassa.sql`: jadvallar, o‘zgarmaslik, kun va davr qulfi triggerlari, eski ustunlar | F1.1 | I1–I6 testlari |
| F1.3 | M | 2,5 | Raqamlash + kassa qulfi; parallel testlar (8 × 200, 10 % ROLLBACK, yil chegarasi, `apply_payment` bilan; ikki katta KO-2) | F1.2 | 0 bo‘shliq, 0 takror, 0 deadlock; KO-2 dan bittasi o‘tadi |
| F1.4 | L | 5 | O‘tkazish yadrosi: naqd o‘quv KO-1 taqsimoti; `kassa_post` (ruxsat ro‘yxati, tomon, L1, xodimga xarajat yo‘q); fiskal chek № | F1.3, F0.15; FD-12, 14, 29 | P1, P4 = 0; idempotent; har qoidaga test |
| F1.5 | M | 2,5 | Maosh va avans to‘lovi; o‘zaro hisob; darvozasiz naqd rad; to‘lov qaydnomasi | F1.4, F0.18; FD-15, 24 | P5 = 0 |
| F1.6 | M | 2 | Qaytarishni ajratish (`refund_approve` / `kassa_refund_pay`), refund-rpc.sql o‘zida | F1.4; FD-25 | P8 = 0; overload yo‘q |
| F1.7 | M | 2,5 | Bekor qilish: `kassa_void`, `tuition_reverse_core`, `kassa_void_replace`, xabarnoma bekor | F1.4–F1.6; FD-20 | Keyin harakat bo‘lsa rad; xabar ketmaydi |
| F1.8 | M | 2 | Oflayn va kech kiritish (`capturedAt`, «hali o‘tkazilmagan», direktor ruxsati) | F1.4; FD-19, 23 | Yarim tun testi: ikki marta sanash va qotish yo‘q |
| F1.9 | L | 4 | Kun sikli: ochish, yopish (farq → 5910/9390, qat’iy qatorli varaqlar, xesh), topshirish-qabul, tekshirish, qayta ochish, kamomad qarori, o‘qish RPC lari | F1.4–F1.8; FD-18, 21, 22 | Zanjir; 31.12 testi; KO-4 = sanalgan |
| F1.10 | M | 2,5 | KO-2 oldindan tasdiq (2-ro‘yxat, > T1 direktor); navbatlar admin.html da | F1.1, F1.4; FD-08, 17 | Tasdiqsiz KO-2 o‘tmaydi |
| F1.11 | S | 0,5 | RF-08 UI: to‘lovlar faqat RPC orqali, `canPaySalary` toraytiriladi | F1.5 | HR/MM rad |
| F1.12 | L | 6 | «Kassa» bo‘limi: kun kartasi, hujjatlar, shakllar, tomon tanlash, oynalar, sozlamalar | F1.9, F1.10 | yangi dizayn (2026-11-24 gacha v1/v2), 1440/390 px; yangi CSS yo‘q |
| F1.13 | M | 3 | Mavjud oqimlarni ulash (to‘lov shakli fiskal № bilan, maosh/avans usuli, qaytarish, Buxgalteriya: usul + statiya + kontragent; termal chek to‘lovchiga yo‘q edi — 2026-12-27 dan egasi qarori bilan qaytarildi, «Fiskal chek emas» yozuvi bilan) | F1.4–F1.6, F1.12 | RPC ni chetlab o‘tadigan naqd yo‘l yo‘q |
| F1.14 | L | 5 | Chop etish: KO-1 + patta, KO-2, KO-4, dalolatnomalar; `fin-words.js` | F1.9; FD-05, 07, 08 | Matn suratlari; ≥ 30 misol |
| F1.15 | M | 2 | RP-02, RP-06, Telegram bloki va nazorat qatori | F1.9, F0.12 | RP-02 = KO-4; `--dry` = RP-02 |
| F1.16 | M | 2 | 31.12 xeshli surati; orqaga yozishni cheklash | F1.2 | Yopilgan oyga yozuv rad (42501) |
| F1.17 | L | 5 | Testlar: SQL, parallel, JS, statik UI (`_setClient`), stendda Playwright | F1.1–F1.16 | Hammasi yashil |
| F1.18 | S | 1 | `kassa-checks.sql`, predeploy tekshiruvlari (`search_path`, `app.*` EXECUTE), deploy markeri | F1.17 | Faqat o‘qish rejimida |
| F1.19 | S | 1 | Ishga tushirish to‘plami: yo‘riqnoma, shakllar, avans hisoboti shabloni, «Q» (006), yopish va sanash dalolatnomalari, orqaga qaytish yo‘riqnomasi | F1.14 | O‘qitishda ishlatiladi |

**Qabul mezonlari (1a).** AC1.1 raqamlar faqat serverdan, uzluksiz, ROLLBACK raqam yemaydi. AC1.2 naqd o‘quv to‘lovi
— payments, taqsimot va KO-1 bitta tranzaksiyada; qatorlar = taqsimot; server sanasi; fiskal № yoki direktor istisnosi.
AC1.3 P1/P4/P5/P8 har kuni 0; F1.20 dan keyin to‘g‘ridan-to‘g‘ri yozuv rad. AC1.4 kun boshi = kecha oxiri, manfiy qoldiq
qulf ostida rad, kecha ochiq bo‘lsa hujjat yo‘q. AC1.5 yopilgan kun o‘zgarmaydi (faqat direktor qayta ochadi; trigger
testi). AC1.6 farq shu kun 5910/9390 hujjati; KO-4 = sanalgan; 31.12 testi. AC1.7 tekshiruvchi ≠ o‘tkazuvchi/yopuvchi;
KO-4 da tekshiruvchi va sonlar so‘z bilan. AC1.8 KO-1 + patta, KO-2, KO-4, dalolatnoma o‘zbek kirill va rus tilida,
barcha rekvizitlar bilan; varaq raqamlari qayta chop etishda bir xil. AC1.9 o‘tkazmalar kirim/xarajatga kirmaydi.
AC1.10 naqdsiz va o‘zaro hisob KO-4 da yo‘q. AC1.11 rol matritsasi UI va RPC da; anon hech narsa ko‘rmaydi. AC1.12
oflaynda to‘lovchiga varaqa yo‘q, ikki marta sanash va qotish yo‘q, «Q» faqat ruxsat bilan. AC1.13 `director_daily`
to‘g‘ri; prod tekshiruvi `--dry`. AC1.14 har KO-2 2-ro‘yxat tasdig‘idan keyin; T1/L1 — direktor. AC1.15 tomon majburiy,
RP-02 kalit bo‘yicha guruhlaydi. AC1.16 ruxsat ro‘yxati, xodimga `out_expense` yo‘q, L1. AC1.17 yangi dizayn (2026-11-24 gacha — v1 va v2), kompyuter va
telefon, yangi CSS yo‘q. AC1.18 har o‘zgarish `change_log` da, sabablar bilan. AC1.19 parallel yuritishdan chiqish:
3 ish kuni sanash = tizim, har KO qog‘oz manbasi bilan belgilangan, Click/Uzum kabinet = kanal bloki, bank = o‘tkazmalar,
tushuntirilmagan farq yo‘q. AC1.20 webhook’lar tegilmagan (payments `npm test`, service_role testlari). AC1.21 31.12
surati saqlangan, yopilgan oyga orqaga yozish rad.

Foydalanuvchi: «Kassa» bo‘limi; har naqd to‘lovga patta bilan KO-1, har chiqimga tasdiqdan keyin KO-2; kechqurun sanash,
KO-4 (2 nusxa), imzo; MM / buxgalter «Tekshirdim»; direktor Telegramda kassa va nazorat qatori; HR va MM naqd maosh
bermaydi; naqd xarajat «Buxgalteriya»da yozilmaydi. Testlar: F1.17 va har rol uchun UAT imzo varag‘i.

### 1b-bosqich — Parallel yuritish va keyin (4–23-yanvar)
| ID | H | kun | Vazifa | Bog‘liq | Qabul |
|---|---|---|---|---|---|
| F1.20 | S | 0,5 | RF-08 RLS relizi (toza haftadan keyin), orqaga qaytarish migratsiyasi bilan | F1.11; 7 kun P4/P5 = 0 | To‘g‘ridan-to‘g‘ri yozuv rad |
| F1.21 | M | 2,5 | ✅ `accountant` roli (reliz 10): «To‘lovlar», «Buxgalteriya» (+ oylik vedomost) — faqat ko‘rish; «Tasdiqlash», «Kassa» — 2-ro‘yxat nazorati (tasdiqlash / rad etish, kunni tekshirish, hujjatni bekor qilish, avans hisoboti); YOPIQ RO‘YXAT (`fin-rights.sql`): `expenses`, `credit_ledger`, `student_credit`, `staff_advances`, `payroll_runs`, `config` (finance, salary) — `*_acc_sel`; `invoices_acc` (kasallik sanalarisiz), `payments_acc`, `refunds_acc`, `salary_payments_acc`, `payroll_lines_acc` — to‘lovchi matni (ism, «sinf» — maxfiy kod yoki telefon bo‘lishi mumkin), telefon, email, davomat tafsilotisiz ko‘rinishlar; `students_billing` (nurse-sick.sql); `claim_child` buxgalterga yopiq (parent-link-canon.sql); `can_see_salary` o‘zgarmagan (xodim kartochkasi ochilmaydi); qo‘shimcha lavozim yo‘q; kassa javoblari va hujjat suratlarida xodim emaili yo‘q (ism o‘rnida email turgan eski hisoblar ham); A4 hisobot ismsiz (FD-28); sahifadagi buxgalter bo‘limlari — server kaliti (`kassa_state` «accRead» = `app.acc_read()`), reliz raqamiga bog‘liq emas; orqaga qaytarish — `fin_rights_on = off` (reliz 10 qoladi; `students_billing` ham yopiladi) | F1.1; FD-18, 28 | Rol testlari (`test-fin-rights.sql` 125: yopiq ro‘yxat — o‘qish siyosatlari, yozish siyosati yo‘qligi, ko‘rinishlar, RPC’lar matn, chaqiruvlar zanjiri va xatti-harakat bo‘yicha; UPDATE / DELETE / INSERT sinovlari (INSERT — faqat RLS); kod / telefon / email / kasallik sanasi / manzil va sog‘liq belgilari buxgalter o‘qiy oladigan hech bir joyda va kassa javoblarida yo‘q; baholar, davomat, monitoring yopiq; kamomad dalolatnomasi; orqaga qaytarish yo‘li; ataylab buzilgan 19 holat ushlandi); brauzer `e2e-kassa13` |
| F1.22 | M | 2,5 | ✅ KO-3 (kassa orderlari jurnali: chop etish, XLSX; `kassa_journal`, rol tekshiruvli; Excel — FD-28 bo‘yicha `kassa_journal_export`: kassirda yo‘q, 2-ro‘yxatga ismsiz, Direktorga to‘liq) — buxgalter ko‘rigi M4; ✅ RP-08 oylik statiya matritsasi (`kassa_matrix`; chop etish — haftalar, XLSX — kunlar); ✅ oylik kassa to‘plami E1–E4 (`kassa_month_pack`: KO-3, statiyalar, kassa kunlari, hisobdorlar; FD-28) | F1.9 | XLSX raqamli; yanvar to‘plami fevral boshida |
| F1.23 | S | 0,5 | ✅ O‘zaro hisob dalolatnomasi chop etish (o‘z sarlavhasi va «ЎҲ-» seriyasi, uch tilda; xodim «Танишдим, розиман» imzosi); sozlamalar — imzo egalari va chop etish tili «⚙ Sozlamalar»da | F1.5 | — |
| F1.24 | S | 1 | ✅ Eslatmalar (yopilmagan va tekshirilmagan kun, 5910, eski qaytarish, muddati o‘tgan avans, limit) — «Kassa» sahifasida, nazorat ro‘yxatida va Telegram nazorat qatorida | F1.15 | RP-06 va Telegramda |
| F1.25 | S | 0,5 | ✅ RP-22 haftalik KPI (`kassa_kpi`: «KPI» oynasi — 8 hafta; dushanba kungi Telegram qatori) | F1.15 | Direktor ko‘radi |
| F1.26 | S | 1 | ✅ Kunni yopishda onlayn kassa (NKM) Z-hisoboti: naqd va karta sotuvi kiritiladi, fiskal chekli KO-1 va terminal to‘lovlari bilan solishtiriladi; keyin kiritish / tuzatish — «Z» (buxgalter ko‘rigi M6) | F1.9 | Farq nazorat ro‘yxatida va Telegramda; tekshirishda izoh |
| F1.27 | S | 0,5 | ✅ Kontragent-tashkilotga (yetkazib beruvchi / tashkilot) kassadan naqd to‘lovda ogohlantirish va Direktor tasdig‘i; chegara — «⚙ Sozlamalar» (standart 0 — har doim), nazorat ro‘yxatida (M3) | F1.10 | Qoidaga test |

Chiqish: AC1.19; Excel kunlik varag‘i to‘xtagan.

### 2-bosqich — Statiyalar hamma joyda, hisobdorlar, oy qulfi (25-yanvar – 27-fevral)
| ID | H | kun | Vazifa | Bog‘liq | Qabul |
|---|---|---|---|---|---|
| F2.1 | M | 2 | ✅ `expense_save`: naqdsiz reyestr (usul, statiya qatorlari, kontragent, hujjat №, ilova, server muallif; bekor qilish) — reliz 13, `fin-exp.sql`: hujjat `fin_exp_docs`, bazada `fin_exp_save` (tuzatish — `replaces`: eski hujjat / eski yozuv shu tranzaksiyada bekor), `fin_exp_void` (sabab majburiy), `fin_exp_refs`; har statiya qatori «Buxgalteriya»ga alohida yozuv (`expenses."expDocId"`); bank — kontragent va № majburiy; statiya usulga qarab (CT-23); takror — oyna kaliti va «usul + kontragent + № + yil» ogohlantirishi; hujjat qatorlari va hujjat o‘zgarmaydi (triggerlar); sahifa xarajatni faqat shu funksiyalar orqali yozadi (hujjatsiz to‘g‘ridan-to‘g‘ri yozish huquqini olish — F2.9); oyna — `assets/js/fin-exp.js` | F1.1 | Takror yo‘q; har qatorda statiya |
| F2.2 | M | 2 | ✅ Kontragentlar to‘liq (STIR, hisob, MFO, shartnoma); RP-10 — reliz 14. Karta (`fin-core.sql`): bank hisob raqami (20 raqam) va MFO kodi (5 raqam; hisob raqami MFO’siz bo‘lmaydi, MFO yolg‘iz — bank filialida), bank nomi, shartnoma (raqami va sanasi birga, amal qilish muddati — ixtiyoriy), versiya `rev`, kim / qachon o‘zgartirgan; jadval cheklovlari `fin_counterparties_bank_chk` / `_contract_chk`; STIR — 9 raqam (yangi yoki o‘zgargan qiymat — `app.fin_cp_stir_check`; eski kartadagi boshqacha qiymat o‘zgarmaguncha qoladi); jismoniy shaxsning JShShIR’i saqlanmaydi (shaxsiy ma’lumot; YaTT — STIR bilan); o‘zgarishlar jurnalida rekvizitlar va shartnoma ham. `fin-cp.sql`: `fin_cp_save` (karta — yangi yoki mavjud; tur tasdig‘i qoidasi `fin_counterparty_save` bilan bir xil; takror — o‘sha karta, umumiy qulf kaliti bilan; boshqa faol karta nomiga o‘tkazish — `fin:cp_dup`; shu STIR boshqa kartada — ogohlantirish `fin:cp_stir_dup`, bank filiali uchun tasdiqlab yoziladi; bir vaqtda tahrirlash — `fin:cp_changed`), `fin_cp_statement` (RP-10 — pul harakati: kassa orderlari KO-1 / KO-2 — tomon kontragent, bank yoki ta’sischi; «Buxgalteriya» xarajat hujjatlari; hujjatsiz eski yozuvlar; kassadan ko‘chgan qator qayta sanalmaydi; davr boshigacha, davr, davr oxirigacha, yig‘ma sof; qarz qoldig‘i — 4-bosqich bosh kitob bilan; faylda FD-28: jismoniy shaxs / ta’sischi / «boshqa» ko‘chirmasi Direktordan boshqaga ismsiz). «Buxgalteriya» → «🏢 Kontragentlar»: ro‘yxat, karta, ko‘chirma, chop etish (RP-02 kabi ichki hisobot), Excel — Direktor, Moliya menejeri, buxgalter. Keyingi qadam (3-bosqich, FD-36): bank to‘lov reyestri eksportida hisob raqami yaqinda o‘zgargan kontragent — buxgalter tasdig‘igacha ogohlantirish | F1.1 | ✅ Urug‘da kontragent yo‘q; sinov ma’lumoti to‘qima (STIR va hisob raqamlari 0 bilan boshlanadi) |
| F2.3 | S | 0,5 | ✅ (reliz 27; egasi 2026-11-26 da keyinga surgan, 2026-11-28 da bajarildi) Noyabr–yanvar eski xarajatlariga statiya — buxgalter tasnifi va oy imzosi, `fin-class.sql`. **Doira:** «Buxgalteriya»dagi hujjatsiz eski yozuv — xarajat hujjatiga (`expDocId`) va kassa hujjatiga (`cashDocId`) bog‘lanmagan, maosh hisoblash qatori emas (`kind = 'expense'`), oyi 2026-11 … 2027-01 (oy bo‘sh bo‘lsa — sanadan); hujjatli yozuv statiyasi — hujjatda («Tuzatish», F2.1), kassa yozuviniki — qayta tasnif dalolatnomasida (F2.13). **Tasnif** (`fin_exp_classify`, bir so‘rovda 200 tagacha yozuv): yozuvga bitta statiya — `expenses."articleId"` (summa, sana, toifa, izoh, usul o‘zgarmaydi) va jurnal `fin_exp_class` (eski → yangi statiya, izoh, kim, qachon; faqat qo‘shiladi — `trg_fin_class_guard`, to‘g‘ridan-to‘g‘ri yozuv yo‘q); toifadagi statiyani tasdiqlash ham jurnalga yoziladi; statiya — faol, EX / OP, hisobvarag‘i bor; eskirish, umidsiz qarz, imtiyoz hisoblash (EX-44 / 45 / 47) va texnik boshlang‘ich qoldiq (OP-23) — yo‘q; izoh majburiy statiyada («Boshqa», EX-49) — izoh 3+ belgi; yopilgan davr yozuvi — rad (fin:locked; QT kabi — Direktor davrni qayta ochadi); bitta yozuvni bir nechta statiyaga bo‘lish — Moliya menejeri «Tuzatish» bilan (F2.1). **Holat:** «tasdiqlangan» — oxirgi jurnal statiyasi hozirgi statiyaga teng (statiyani keyin boshqa yo‘l bilan o‘zgartirish tasdiqni bekor qiladi), aks holda «taxminiy (toifadan)» yoki «statiyasiz»; oy — «qisman: N tadan M tasi tasdiqlangan» → «buxgalter imzosi kutilmoqda» → «imzolangan — kim, sana». **Imzo** (`fin_exp_class_sign`): faqat buxgalter, oyning barcha yozuvlari tasdiqlangan bo‘lsa; imzo yozuvi — yozuvlar soni, jami, «Boshqa» summasi, oxirgi jurnal raqami; keyin oyning tasnifi, yozuvlar soni yoki jami o‘zgarsa — «imzo eskirgan» (o‘qishda hisoblanadi), qayta imzolanadi. **Huquq:** ko‘rish va tasnif — buxgalter, Moliya menejeri, Direktor; imzo — buxgalter; jadvallar — faqat o‘qish (shu uch rol). **RP-09:** shu oylarda «≈» — statiya bor, lekin tasdiqlanmagan (boshqa oylarda — avvalgidek, statiya toifadan olingan bo‘lsa); javobda `classify` (oy bo‘yicha soni, tasdiqlangan, jami, «Boshqa», imzo), sahifada «Eski xarajatlar statiyasi (noyabr–yanvar)» qatori, XLSX «Nazorat» varag‘ida blok. **Sahifa:** «Buxgalteriya» → «🏷 Statiya tasnifi» (`fin-class.js`): oy tugmalari (tasdiqlangan / jami), oy yig‘masi («Boshqa» ulushi — maqsad ≤ 2 %, statiyalar bo‘yicha), yozuvlar jadvali (statiya, tasnif izohi, holat), belgilanganlarga bitta statiya, «Saqlash», «Imzolash». Sinov: SQL 31/31 (mutatsiya 36/36), RLS matritsasi va huquqlar ro‘yxati, node 7 + 1, brauzer k29 | F1.1; FD-10 | ✅ Buxgalter oy bo‘yicha imzolaydi; imzodan keyingi o‘zgarish — «imzo eskirgan» |
| F2.4 | M | 2 | ✅ (reliz 20) `expenses.kind = 'accrual'` va o‘quvchi kodlar: oddiy ustun (`'expense'` / `'accrual'`), qiymatini birinchi ishlaydigan trigger `trg_fin_exp_0kind` ID dan yozadi (`payroll__YYYY-MM` — hisoblash; sahifa yuborgan qiymat e’tiborga olinmaydi; GENERATED ustun emas — BEFORE triggerlarida u NULL ko‘rinadi va butun qatorni solishtiradigan qo‘riqchilarni buzadi); eski yozuvlar zanjirda to‘ldiriladi; cheklov `expenses_accrual_chk` — hisoblash qatorida usul, kassa va xarajat hujjati havolasi yo‘q (eski zid yozuv bo‘lsa — cheklov NOT VALID qoladi va zanjir ogohlantiradi); o‘quvchi kodlar ID o‘rniga `kind` bo‘yicha: kassa qo‘riqchisi (`kassa_cash_guard`), naqd qatorlar (`kassa_cash_rows`), solishtiruv P4, eski naqd xarajat tekshiruvi, «Buxgalteriya»dagi «Maosh hisobi» belgisi (eski server — ID bo‘yicha), Google Sheets «Xarajatlar» varag‘ida usul — «Hisoblash (naqd emas)». Sinov: SQL (test-kassa-links E3f–E3h, test-fin-exp, test-sheets-sync X1) | — | Naqd ko‘rinishda hisoblash yo‘q |
| F2.5 | M | 2,5 | ✅ (reliz 23) RP-09 — barcha to‘lov usullari bo‘yicha statiya matritsasi va maosh taqsimoti (`fin-matrix.sql`: `fin_matrix(tur, yil)` — o‘quv yoki kalendar yili, 12 oy; o‘quv yili rejimida (reliz 60) — o‘quv yili 2-sentyabr – 30-iyun va yozgi ta’til (iyul–avgust) jamlari alohida ustun (FD-51); Direktor, Moliya menejeri, buxgalter; faqat yig‘ma, ismsiz). Manbalar — har hujjat bir marta (kassa orderiga bog‘langan yozuv kassada sanaladi): o‘tkazilgan KO-1 / KO-2 naqd qatorlari (amaldagi statiya — qayta tasnifdan keyin; sinov kassasisiz), kassa orderisiz o‘quv to‘lovlari (yagona tushum qoidasi; Click / Uzum / Payme — onlayn, terminal — karta, bank, o‘zaro hisob, kassagacha naqd; biriktirilgan — IN-01, biriktirilmagan — OP-16; egasiga qaytarilgan to‘lov — OP-16 kirim va qaytarish — OP-16 chiqim, juft), «Buxgalteriya» xarajatlari (bank, karta, kassagacha naqd, eski yozuv; statiya — yozuvdan, bo‘lmasa eski toifadan «taxminiy»), hisobdor orqali sarf (avans hisoboti — pul OP-06 da chiqqan: alohida ustun, pul jamiga kirmaydi), qaytarishlar (OP-15 / OP-16), maosh (OP-09) va avans (OP-08) to‘lovlari (karta, o‘zaro hisob, kassagacha naqd). Maosh taqsimoti — tasdiqlangan vedomost qatorlari (maosh − ushlanma, 0 dan kam emas, + o‘rinbosarlik — «Maosh» hisoblash qatori qoidasi) xodimning lavozimidan statiyaga (`app.fin_pos_article`: o‘qituvchilar va kurator — EX-01, xizmat ko‘rsatuvchi xodimlar — EX-02, ma’muriy — EX-03, qabul va marketing — EX-04; ro‘yxatda yo‘q lavozim — «aniqlanmagan»); vedomost tasdiqlanmagan oy — «Maosh» qatori taqsimlanmagan; bu — hisoblash, pul jamiga kirmaydi. Ichki o‘tkazma (statiyasi «ichki»: OP-01…OP-05) — belgilanadi, sof oqimga kirmaydi. Sahifa: «Buxgalteriya» → «📊 RP-09 matritsa» (`fin-matrix.js`): davr, ko‘rinish (pul — barcha usullar yoki bitta usul, hisobdor, hisoblangan maosh), jamlar, maosh taqsimoti (oy bo‘yicha «Maosh» qatori bilan solishtirish, lavozimlar), nazorat; XLSX — 4 varaq (Matritsa, Usullar, Maosh taqsimoti, Nazorat). Lavozim → statiya moslamasi — buxgalter tasdig‘iga (Sh-8 qo‘shimcha savoli). | F2.1, F2.3 | ✅ Jami = Σ hujjatlar: har manba bo‘yicha hujjatlar soni va jami = matritsa jami (sinov: o‘quv va kalendar yili, har manba qoidasi; mutatsiya 40/40); kassa — order sarlavhalari bilan, maosh taqsimoti — «Maosh» qatori bilan |
| F2.6 | L | 5 | ✅ (1-qism — reliz 24, 2-qism — reliz 25). Avans hisoboti (АО-1) **ikki bosqichda**: 2-ro‘yxat (Moliya menejeri / buxgalter) yoki Direktor kiritadi — hujjat tasdiq kutadi (raqamsiz, xarajatsiz, hisobdor qoldig‘i o‘zgarmaydi; bitta hisobdorda bitta kutilayotgan hisobot — `kassa:adv_pending`); kirituvchidan boshqa 2-ro‘yxat xodimi yoki Direktor tasdiqlaydi (hisobdorning o‘zi — bog‘langan xodim kartasi — emas): tasdiq bilan o‘tkaziladi («А-» raqami, bugungi kun), har qator «Buxgalteriya»ga xarajat (`app.kassa_adv_approve`); kiritilgandan keyin qoldiq o‘zgargan bo‘lsa (avans berilgan yoki qaytim olingan) — tasdiq rad (`kassa:adv_stale`: bekor qilinib qayta kiritiladi); rad etish / bekor qilish — so‘rovlardagi kabi. **Ortiqcha sarf**: hisobot qoldiqdan katta bo‘lsa — qoldiq qatorlarga tartib bilan (Kt 4230), qolgani Kt 6970 (hisobdorga qarzimiz; chegaradagi qator ikkiga bo‘linadi); 4230 formulalari (qoldiq, nazorat ro‘yxati, oylik to‘plam E4) — faqat 4230 qismi (`app.kassa_acc_part`), qarz — `app.kassa_acc_due`; «Ortiqcha sarfni qoplash» chiqim orderi (KO-2, `out_overspend`: Dt 6970 Kt 5010, OP-07, 2-ro‘yxat tasdig‘i) qarzdan oshmaydi — so‘rovda ham, pul berishda ham (hisobdor qulfi ostida); qoplangan ortiqcha sarfli hisobot bekor qilinmaydi (`kassa:due_used`). **Avans maqsadi**: «Hisobdorga avans»da taxminiy statiya (ixtiyoriy, hujjat suratida) — avans hisoboti oynasida birinchi qator statiyasi eng eski yopilmagan avans maqsadidan taklif qilinadi. **RP-07** — `kassa_acc_card`: hisobdorlar ro‘yxati (qoldiq 4230, qarzimiz 6970, tasdiq kutayotgan hisobot, eng eski yopilmagan avans — FIFO — yoshi ish kunlarida, 3 kundan oshsa muddati o‘tgan) va hisobdor kartochkasi (yopilmagan avanslar maqsadi bilan, hujjatlar — 4230 / 6970 ta’siri va ketma-ket qoldiq; chop etish 3 tilda); nazorat ro‘yxatida «Hisobdorlarga qarzimiz (ortiqcha sarf)»; Direktorning «Tasdiqlash» navbatida avans hisobotlari ham; oy oxiri ro‘yxatida (`kassa_month_check`) 15-band — «Tasdiq kutayotgan avans hisobotlari» (tasdiqlansa xarajat tasdiq kuni bilan yoziladi — oy yopilishidan oldin tasdiqlanadi yoki rad etiladi). Tasdiq va bekor qilish bir vaqtda kelsa o‘zaro qulflanmaydi: hisobdor qulfi hujjat qatori qulfidan oldin (poyga sinovi 18-bo‘lim). Sinov: SQL `test-kassa-adv` (55; mutatsiya 54/54), `test-kassa-report` (moslashtirildi), poyga 18-bo‘lim, node (+5 / +2), brauzer `k7` §2b va yangi `k26`. **2-qism (reliz 25):** **cheklar surati** — yopiq «receipts» saqlash joyi (yuklash va ko‘rish — 2-ro‘yxat va Direktor; JPEG / PNG / PDF, 5 MB gacha), avans hisoboti bilan birga yoki keyin (tasdiq kutayotgan / o‘tkazilgan hisobotga; faqat qo‘shiladi, hujjatda 20 tagacha; `public.cash_doc_files`, `kassa_doc_files`, `kassa_doc_files_add`), tasdiq oynasida fayllar soni, «📎» oynasi — imzolangan havola; **hisobot muddati** — Direktor sozlamasi (1–30 maktab ish kuni, standart 3; `fin_org.extra.advDays`) — nazorat ro‘yxati, eslatmalar, RP-07 shundan; **bloklash** (`extra.advBlock`) — muddati o‘tgan yopilmagan avansi bor xodimga yangi «Hisobdorga avans» so‘rovi ham, pul berish ham rad (`kassa:adv_overdue`), o‘chiq bo‘lsa — avvalgidek ogohlantirish va Direktor tasdig‘i. Sinov: `test-kassa-adv` (72; mutatsiya 37/37), node (+1), brauzer yangi `k27` | F1.4; FD-14, 31 | Qoldiq formulasi (4230 = avanslar − qaytim − hisobotlarning 4230 qismi); yanvar qulfdan oldin |
| F2.7 | M | 2,5 | ✅ (reliz 22) Faktura tarkibi — `invoices."grossAmount"` (yalpi: asosiy narx, qisman oyda ish kunlari ulushi — prorata kamroq daromad, 100 % grantda ham) va `"discountParts"` ({tur: so‘m}: `grant`, `monitoring100`, `monitoring20`, `teacher_child`, `siblings`, `referral`, `sick` — fakturadan haqiqatan ayirilgani; `other` — faqat server tushuntira olmagan eski farq); amount = yalpi − Σ qismlar. Asosiy zanjirda (sahifa ularni har bazaga yozadi): `discounts.sql` ustunlar, `inv-parts.sql` — trigger `trg_invoice_zparts` (faktura qo‘riqchilaridan keyin): sahifa (computeTuition — generatsiya va «↻ Qayta hisoblash» / `reprice_invoice` meta) yuborgan tarkib qoidaga mos bo‘lsa saqlanadi (toifa turi foizga mos, kasal kun ≤ summasi, yig‘indi aniq), aks holda yoki yuborilmasa — server saqlangan maydonlardan aynan admin.html bilan bir xil yaxlitlash bilan chiqaradi (`app.inv_parts_infer`: narx → foiz → izohdagi «a/b ish kuni (prorata)» → kasal kun → «Referral −X»); faktura yozuvi tarkib sababli rad etilmaydi (WARNING); summa / foiz / izoh o‘zgarsa, saqlangan tarkib mos bo‘lmasa — qayta chiqariladi; holat bo‘yicha bekor qilishda tarkib va 100 % turi saqlanadi; huquq — summa / chegirma maydonlari kabi (Direktor yoki qayta hisoblash), yopilgan davrda o‘zgarmaydi (`fin_lock_invoices`), buxgalter — `invoices_acc`; eski fakturalar har deployda to‘ldiriladi (`app.inv_parts_backfill`; tushuntirib bo‘lmagan farq — `other`, 2026-11 dan amaldagilari — deploy chiqishida «OGOHLANTIRISH», `full-deploy.sh` da yig‘ma qator); «To‘lovlar»da chegirma belgisi izohida tarkib. Sinov: SQL `test-inv-parts` (dev 32 / jonli 30; korpus — sahifa hisoblagan 124 faktura, baza ulardan aynan shu tarkibni chiqaradi; mutatsiya 30/30), node `inv-parts.test.mjs` (10), brauzer `k24` (13) | FD-32 | 100 % fakturada mos (±1 so‘m) |
| F2.8 | M | 3 | ✅ 1-qism (reliz 18): oylik sanash dalolatnomasi — kunni yopishda oylik / yillik komissiya inventarizatsiyasi (INV-16: komissiya kamida 2 kishi — rais va a’zo, foydalanilmagan «Q» blankalari — soni va raqamlari; sanash dalolatnomasi turi 'monthly' / 'yearly', farq hujjati asosi «inventarizatsiya qilish dalolatnomasi (INV-16)»); topshirish-qabul — moddiy javobgar shaxs almashganda smena topshirish («molChange»: komissiya majburiy, dalolatnoma INV-16 shaklida); INV-16 bosmasi 3 tilda (kassir tilxati, oxirgi order raqamlari, nominallar, blankalar, natija, rahbar qarori, komissiya imzolari); oy oxiri ro‘yxati — `kassa_month_check` («Davr» oynasi: 14 band — yopilmagan / bog‘lanmagan yozuvli kunlar to‘siq, tekshirilmagan kunlar, INV-16, kamomad, QT, Z, avanslar, limit, biriktirilmagan tushum, qaytarishlar, vedomost, surat, qulf; Direktor — «Oy oxiri surati va davrni yopish»); nazorat ro‘yxatida «Oylik komissiya inventarizatsiyasi» (tugagan oylarning oxirgi kuni). Sinov: SQL 43/43 (mutatsiya 42/42), node 8, brauzer k22. ✅ 2-qism (reliz 19): barcha pul jadvallari uchun oy qulfi (`fin-period.sql`, triggerlar `trg_fin_zlock`; tizim — zanjir, webhook — mustasno): hisob-fakturalar (hisoblanish kuni — oyning 1-kuni: yangi faktura, o‘chirish, summa / chegirma / imtiyoz / kasallik / oy / o‘quvchi / oraliq, bekor qilish — rad; to‘lov qo‘llanishi — eski qarzga to‘lov — cheklanmaydi), o‘quvchi avansi harakatlari (sana — server vaqti; yopilgan davr yozuvi o‘zgarmaydi), qaytarishlar (pul maydonlari), oylik vedomost (hisoblanish kuni — oyning oxirgi kuni: yuborish, tasdiqlash, qaytarish, qayta ochish); oy oxiri ro‘yxatida tasdiqlanmagan vedomost — ogohlantirish; «To‘lovlar» — yopilgan oyda 🔒 izoh, faktura tugmalari o‘chiq. Sinov: SQL 31/31 (mutatsiya 16/16), node +1, brauzer k22 (+1) | F1.9, F1.16 | Qulflangan oyga yozuv rad; webhook’lar ishlaydi |
| F2.9 | L | 5 | ✅ (reliz 26) Huquqlar II (RF-09…12), `fin-guard.sql`. **Bayroq:** (reliz 57 dan yo‘q — detektor definer funksiyani ijro roli bo‘yicha taniydi, `fin-guard.sql` sarlavhasi) pul jadvallariga (payments, invoices, student_credit, credit_ledger, expenses) yozadigan barcha definer funksiyalarga `iqror.fin_rpc` — ro‘yxat qo‘lda yuritilmaydi, har deployda funksiya matnidan topiladi (kutilgan 28 ta — sinovda; reliz 27 dan 29 ta: + `fin_exp_classify`, F2.3). **Detektor** `trg_fin_direct`: bayroqsiz yozuv (sahifa / PostgREST, service_role, bayroqsiz funksiya) — `fin_direct_log` jurnaliga (Direktor ko‘radi); istisno — to‘lov serverining payments qatori, «payroll__» xarajat qatori, toza yangi faktura, to‘lanmagan fakturani o‘chirish, faqat «updatedAt»; deploy va psql kuzatilmaydi. **Qulf (revoke):** Direktor «⚙ Sozlamalar»da (`fin_org.extra.directGuard`) — detektor kamida 7 kun ishlagan va oxirgi 7 kunda 0 yozuv bo‘lsagina (`fin:guard_young` / `fin:guard_dirty`); yoqilganda bayroqsiz yozuv rad (42501, `fin:direct`; xarajatlarda faqat «payroll__» qatori ochiq). Siyosat emas, trigger: aniq xabar, o‘chirish — orqaga qaytarish (deploy kerak emas). «🚫 Bekor» — `fin_pay_cancel`, «✓ Bajarildi» — `fin_pay_rev_done` (RF-09); «Qo‘llash» — provider `fix`; g‘aznachi = kassir (RF-11); marketing — `fin_marketing_spend` yig‘masi (RF-12); `credit_ledger` qo‘shish — faqat Direktor (RF-10). Nazorat ro‘yxatida (RP-06, Direktor) «To‘g‘ridan-to‘g‘ri yozuvlar» qatori, «⚙ Sozlamalar»da detektor hisoboti (30 kun: nima, qayerda, manba, kim) | F1.13 | 7 kun 0 yozuv, keyin revoke |
| F2.10 | M | 2 | ✅ (reliz 26) `test-rls-matrix.sql`: 14 rol (buxgalter, kassir, g‘aznachi bilan) va anon × pul va kassa jadvallari, `*_acc` ko‘rinishlari × SELECT / INSERT / UPDATE / DELETE — REST yo‘li (RLS + GRANT, triggerlarsiz); kutilgan matritsa muzlatilgan — har farq va yangi moliya jadvali FAIL. Qo‘shimcha qoidalar: anon va marketing — hech narsa; g‘aznachi = kassir; yozuv — faqat Direktor, Moliya menejeri, kassir, g‘aznachi, HR (o‘z jadvallarida); ota-ona — faqat o‘z farzandi | F2.9 | Barcha rad etishlar |
| F2.11 | S | 0,5 | ✅ (reliz 20) `refund_credit` — `fin_refund_credit` (§4.11): avansni bank / karta orqali qaytarish (kassa ishga tushmagan bo‘lsa ham), «📋» tarix → «↩ Avansni qaytarish» oynasida usul tanlovi (naqd — kassa ishga tushgan bo‘lsa; bank / karta — server 20+), oyna kaliti bilan takror yo‘q, naqd so‘rov bilan o‘zaro rad, pul berilmagan naqd so‘rov hisobga olinadi. Sinov: SQL RN0–RN4, brauzer k15 (+4) | F1.6 | Avans va jurnallar bitta tranzaksiyada |
| F2.12 | S | 0,5 | ✅ (reliz 21) KO-3 A4 (F1.22 da bajarilgan); yil muqovasi va guvohnoma — `kassa_book_cover` (kassa o‘quvchilari: yil, kassa; kunlar, yopilgan va ochiq kunlar, KO-4 varaqlari — birinchi / oxirgi raqam va soni, uzilishlar — kassa-checks 15-band qoidasi, KO-1 / KO-2 oralig‘i, to‘liq belgisi — yil tugagan, ochiq kun yo‘q, uzilish yo‘q), «Kassa» → «Kitob» oynasi, bosma `coverHtml` — muqova va guvohnoma («Ушбу касса китобида N (so‘z bilan) варақ рақамланган, ип ўтказилган ва муҳр билан маҳкамланган», rahbar va bosh buxgalter, sana, muhr) 3 tilda, to‘liq bo‘lmasa «ҚОРАЛАМА» va sabablar; patta QR — kalit `cash_doc_verify` (KO-1 raqam olganda, 122 bit tasodif; eski orderlarga zanjirda; KO-2 / dalolatnomada yo‘q), pattada QR rasm va «Тўловни текшириш» yozuvi, `verify.html?k=` — `verify_patta` (mehmon ham; faqat holat, raqam, sana, summa, tashkilot, sinov belgisi; to‘lovchi, asos, kassir yo‘q; bekor qilingan order — «bekor qilingan» va sana). Sinov: SQL 26/26 (mutatsiya 14/14), node +5, brauzer k23 (10) | F1.14 | To‘lovchi tekshiradi; kitob guvohnomasi varaqlar soni bilan |
| F2.13 | M | 2 | ✅ Hisobdagi xatoni tuzatish — qayta tasnif dalolatnomasi («ҚТ-», ilovada «QT-n»; Sh-8 B11; F4.8 dan oldinga) — reliz 15. Doira: yopilgan kundagi o‘tkazilgan «Xarajat» chiqim orderi (KO-2): qator statiyasi (debet hisobvarag‘i statiyadan qayta aniqlanadi), oluvchi (kontragent yoki «boshqa»), asos izohi. Kassa hujjatining o‘zi (summa, sana, raqam, qatorlar, imzolar) o‘zgarmaydi (Nizom 143, 25-band; CL-03) — tuzatish alohida jadvalda (`cash_doc_fixes`, kassa.sql): oldingi va yangi holat, sabab (5+ belgi). Buxgalter yoki Moliya menejeri so‘raydi (KO-3 jurnali / yopilgan kun oynasida «QT»), Direktor tasdiqlaydi yoki sabab bilan rad etadi (so‘ragan o‘zi qaror qilmaydi), kutilayotgan so‘rovni so‘ragan yoki Direktor bekor qiladi; bitta orderda bitta kutilayotgan so‘rov; raqam va sana — tasdiqda (seriya 'FIX', kassa bo‘yicha). Ochiq kunda — rad (kassir bekor qilib qayta yozadi), yopilgan davrda — rad (fin:locked), tasdiqda shartlar qayta tekshiriladi (kun qayta ochilgan, davr yopilgan, statiya hisobvarag‘i o‘zgargan — rad). Tasdiqda «Buxgalteriya»dagi ko‘chgan xarajat qatori (statiya, toifa, kontragent, izoh «QT-n») yangilanadi; statiya matritsasi (RP-08) va kontragent ko‘chirmasi (RP-10) amaldagi holatni ko‘rsatadi; KO-3, KO-4, kunlik hisobot, KO-2 bosmasi — asl (ro‘yxatlarda «QT-n» / «QT kutilmoqda» belgisi). Dalolatnoma bosmasi (3 tilda): avval / keyin jadvali, tuzatish yozuvi (Dt yangi — Kt eski), sabab, imzolar (tuzdi — buxgalter, tasdiqladi — Direktor). Nazorat ro‘yxati: qaror kutayotgan so‘rovlar, 30 kunda tasdiqlanganlar; Direktorga — ogohlantirish, «QT (n)» tugmasi va «Tasdiqlash» bo‘limida jadval. Sinov: SQL 98/98 (mutatsiya 43/43), poyga 17a–c, node 7, brauzer k21 | F1.9, F1.16 | Asl hujjat va tarix saqlanadi |
| F2.14 | S | 1 | ✅ (reliz 17; `kassa_pay_sheet`, «Kassa» → «Qaydnoma» va maosh / avans / qaytim orderi yonidagi tugma; bosma — 3 tilda, 12 oy qatori, har to‘lov imzo uchun alohida qatorda; avans va kassaga qaytarilgan pul ham — minus bilan; kassagacha naqd yozuvlar — ma’lumot) Xodimning o‘quv yili ish haqi to‘lov qaydnomasi (Sh-8 B17): naqd maosh — har xodimga bitta varaq (sentyabr–avgust: oy, summa, KO-2 №, sana, imzo), boshqa xodim summalari yo‘q | F1.5 | Varaq jami = shu xodimning naqd maosh KO-2 lari |
| F2.15 | M | 2 | ✅ (reliz 17; oylik to‘plamda «E8 Provodkalar»: 1-qator — ustun nomlari, hujjatlar asl holatda hujjat sanasi bilan, qayta tasnif (QT) — alohida tuzatish yozuvi Dt yangi — Kt eski dalolatnoma sanasi bilan, boshlang‘ich qoldiq dalolatnomasi — yo‘q; Dt / Kt 5010 jamlari va korrespondensiya bo‘yicha aylanma; 2-ro‘yxatga ismsiz; buxgalter bilan sinov yuklashi — kutilmoqda) 1C ga yuklash (Sh-8 B1): oylik kassa to‘plamida provodkalar varag‘i (sana, hujjat №, Dt, Kt, summa, statiya, kontragent / xodim ID, asos) — 1C «Загрузка данных из табличного документа» uchun | F1.22 | Buxgalter bilan sinov yuklashi |
| F2.16 | S | 0,5 | ✅ (reliz 16; qo‘shimcha — E6 xodim farzandi chegirmasi, E7 vedomost va to‘lovlar — Sh-8 B19 / B20, egasi qarori 2026-11-26) O‘zaro hisob ro‘yxati (Sh-8 B20): ish haqidan farzand o‘qishi uchun ushlangan summalar xodim (maosh ID) va oy bo‘yicha — oylik to‘plamda, daromad solig‘i imtiyozi uchun | F1.x (nc_offset) | Jami = o‘zaro hisob dalolatnomalari |

Foydalanuvchi: har xarajatda statiya va kontragent, RP-09, zavxoz avans hisoboti, oylik dalolatnoma, oy qulfi. Testlar:
SQL va REST, oy qulfi + service_role webhook’lar. Chiqish: EX-49 ≤ 2 %, yanvar avanslari kiritilgan, tracker chiqimi yopiq.

### 3-bosqich — Bank, yo‘ldagi pul, onlayn kanallar (1–27-mart)
| ID | H | kun | Vazifa | Bog‘liq | Qabul |
|---|---|---|---|---|---|
| F3.1 | M | 2 | ✅ (reliz 28) To‘lov serveri yakunlangan vaqtni yozadi; sanali qaytarishlar (migratsiya serverdan oldin). Bajarildi: vaqtni **baza triggeri** yozadi (server o‘zgarmaydi — Click complete / Uzum confirm yozuvi kelgan payt): `payments."receivedAt"` (birinchi marta tushumga aylangan payt) va `"reversedAt"` (ilgari tushgan to‘lov provayder qaytargan yoki qaytarib berilgan payt), bir marta, mijoz / server yuborgan qiymat e’tiborsiz; kassa kuni — `app.pay_rday` (yakunlangan payt + qo‘lda to‘lov «Sana»si), `app.pay_was_receipt`; `app.fin_receipts` — provayder qaytargan to‘lov tushgan kunida qoladi, qaytarilgan kunida o‘sha kanalda manfiy qator (yopilgan kun / oy orqaga o‘zgarmaydi; eski qaytarilganlar va «refunded» — avvalgidek). Hammasi bir ta’rifda: «To‘lovlar → Hisobot» (`cashByMethod`, buxgalterda ham — `payments_acc` ga ikki ustun), kassa kun varag‘i kanallari (rev / revAmount, RP-02 izohi), Telegram (`payments.reversed`, ‘since’da qaytarilganlar), RP-09, oy oxiri ro‘yxati, davr surati va qulfi, kassadan qaytarish so‘rovi, Sheets (oylik va «To‘lovlar» — «Provayder qaytargan kun»), REST / naqd himoya triggerlari. Sinov: SQL `test-fin-dates.sql` 41 (dev) / 31 (jonli), JS↔SQL moslik 615 qator + 4 davr, mutatsiya 65/66 (1 — amalda ekvivalent), brauzer `f31` (16) | F0.14 | Yarim tundan o‘tgan to‘lov to‘g‘ri kunda |
| F3.2 | L | 4 | ✅ (reliz 29) Bank jadvallari; 2027-01-01 dan import, xeshli takrorsizlik, qoldiq tekshiruvi, qo‘lda yozuvlar bilan solishtirish. Bajarildi (`fin-bank.sql`): hisoblar `fin_bank_accounts` (20 raqamli so‘m hisobi, MFO, boshlanish sanasi ≥ 2027-01-01, boshlang‘ich qoldiq — ixtiyoriy; `fin_bank_account_save` — Direktor / buxgalter; qatori bor hisobda raqam va sana qulf), yuklashlar `fin_bank_imports` va qatorlar `fin_bank_lines` — faqat `fin_bank_import` orqali (Direktor, Moliya menejeri, buxgalter). Avval **tekshiruv** (`dryRun`): har qator holati (yangi / takror / 2027-01-01 dan oldin), kontragent (hisob raqami, keyin STIR — faqat bitta faol karta mos kelsa), qo‘lda kiritilgan yozuvga o‘xshashi (bank xarajat hujjati, KO-1 / KO-2 bank, bank orqali to‘lov — yo‘nalish va summa teng, ±3 kun, hujjat № ustun; birma-bir), fayl qoldig‘i (boshi + kirim − chiqim = oxiri) va oldingi ko‘chirma bilan uzluksizlik; keyin tasdiqlab **yuklash**. Takror kaliti — sana, yo‘nalish, summa, hujjat №, tomon hisobi / STIR va maqsad (`app.fin_bank_key`; faylda bir xil qatorlar tartib raqami bilan farqlanadi) — fayl qayta yoki boshqa tartibda, ustma-ust davr bilan yuklansa ham takror qo‘shilmaydi. Qoldiq mos kelmasa — sabab yozilmaguncha yuklanmaydi. 5000 qatorgacha, kelajak sana — rad. Oyna `assets/js/fin-bank.js` («Buxgalteriya» → «🏦 Bank ko‘chirmasi»): CSV (UTF-8 / Windows-1251) yoki Excel, ustunlar o‘zbek / rus sarlavhalaridan avtomatik (qo‘lda tanlash ham), boshi / oxiri qoldiq fayldan, kirim-chiqim almashgan bo‘lsa — ogohlantirish. Qatorlarni moslashtirish va tasniflash — F3.3. Sinov: SQL `test-fin-bank.sql` 28, JS `fin-bank.test.mjs` 15. FD-36 / F0.8 (bankning haqiqiy eksport namunasi) — hali ochiq: ustun nomlari namunada tekshiriladi | FD-36 | ✅ Qayta import hech narsa qo‘shmaydi (D-guruh sinovlari) |
| F3.3 | L | 5 | ✅ (reliz 30) Moslashtirish va tasniflash (35 namuna) + qo‘lda moslashtirish ekrani. Bajarildi (`fin-bank.sql`): qoidalar `fin_bank_rules` (iboralar — to‘lov maqsadi yoki tomon nomida, tomon STIR / hisob raqami, kontragent → statiya va ixtiyoriy kontragent; navbat; yoqish / o‘chirish). 35 namunaviy maqsad yopiq ilovada, repozitoriyga kiritilmaydi — shuning uchun zanjirda faqat **31 ta umumiy tizim qoidasi** (komissiya, ekvayring, naqd olish / topshirish, ish haqi, JShDS / INPS, ijtimoiy va boshqa soliqlar, kommunal, ijara, qarz, qaytarish, o‘quv haqi va h.k.; tizim qoidasida faqat navbat va yoqish o‘zgaradi), maktabga xos qoidalar bazada ekrandan qo‘shiladi (buxgalter yoki Direktor; qatorni belgilashda «Qoida qilish»). Qator tasnifi: holat `open` / `auto` (tavsiya) / `done` (tasdiqlangan), statiya, qo‘lda kiritilgan yozuvga bog‘lanish (xarajat hujjati, KO-1, KO-2, bank to‘lovi — har yozuv faqat bitta qatorga), tavsiya manbai (`match` / `rule` / `history` / `manual`), izoh (EX-49 va OP-16 da majburiy). Yuklashdan keyin `app.fin_bank_autorun`: avval yozuvga moslash (±3 kun, hujjat №), keyin maktab qoidalari, shu tomonning oldingi qarori, tizim qoidalari; oldindan ko‘rishda ham tavsiya ko‘rinadi. RPC: `fin_bank_line_set` (qo‘lda belgilash, bekor qilish, qoida yaratish), `fin_bank_confirm` (tavsiyalarni tasdiqlash), `fin_bank_auto` (qayta tasniflash), `fin_bank_candidates`, `fin_bank_rules` / `fin_bank_rule_save`; holatda ochiq / tavsiya / tasdiqlangan soni va avtomatik ulush. Ekran (`fin-bank.js`): «Qatorlar va tasnif» (filtr, ✓, ✏️, ko‘pchilikni tasdiqlash, 🔄) va «⚙ Tasniflash qoidalari». **Faqat tasniflaydi va bog‘laydi** — to‘lov yoki xarajat hujjatini yaratmaydi (5110 bo‘yicha o‘tkazish — F3.4 / F4). ≥ 80 % mezoni haqiqiy ko‘chirma bilan tekshiriladi (ekranda ulush ko‘rsatiladi). Sinov: `test-fin-bank.sql` (H1–H16), `fin-bank.test.mjs` | F3.2; FD-13, 33, 34 | Har satr moslashgan yoki izohlangan; ≥ 80 % avtomatik |
| F3.4 | M | 2,5 | ✅ (reliz 31) 5710 kanal bo‘yicha, komissiya (EX-41), ochiq qoldiqlar. Bajarildi (`fin-transit.sql`): kanallar `fin_channels` — Click, Uzum, Payme, QR, terminal (POS) va bankka topshirilgan naqd (§4.8); har birida to‘lov usullari, bank qatorini tanish (tomon STIR, hisob raqami yoki iboralar), kutilgan komissiya stavkasi (S10: Click / Uzum 1 %, terminal 0,2 yoki 1 %; Payme va QR — noma’lum, sozlamada kiritiladi; naqd — komissiyasiz), bardosh (0,05 foiz punkti), «yo‘lda» kunlari (MC-1: T+3), boshlang‘ich qoldiq (2027-01 boshiga, 0). 5710 debeti — kanal to‘lovlari (provayder qaytarishi — qaytarilgan kuni manfiy) va asosiy kassaning o‘tkazilgan KO-2 (bankka topshirish); krediti — bank qatorining yalpi summasi. Hisob-kitob `fin_ch_settlements`: OP-03 / OP-02 kirim qatoriga kanal, yalpi summa (sof + komissiya), to‘lovlar davri; komissiya bank summadan ushlangan yoki alohida EX-41 qatorida (unda yalpi = sof); stavka bardoshdan chiqsa — izoh majburiy; bir kun ikki yozuvga kirmaydi. Tavsiya (`app.fin_ch_guess`): shu kanalning hali qamralmagan kunlik tushumlari (1–7 ketma-ket kun, 10 kun ichida) va kutilgan stavka; KO-2 bog‘langan topshirish — o‘sha kun; `fin_ch_auto` — mos tavsiyalarni bir bosishda. Oylik yopish `fin_ch_closes` (buxgalter yoki Direktor; oy tugagan, oldingi oy yopilgan, oyning bank kirim qatorlari tasdiqlangan, kanal qatorlari hisob-kitobli; eskirgan yoki manfiy qoldiq — izoh bilan; surat saqlanadi), qayta ochish — faqat Direktor, sabab bilan, keyingi oy ochiq bo‘lsa; yopilgan oyning hisob-kitobi va bank qatori statiyasi o‘zgarmaydi (`trg_fin_ch_line_guard`). Ochiq qoldiqlar — FIFO (eskisidan), qaytarilgan to‘lov o‘z kunini yopadi; eskirgan — «yo‘lda» kunlaridan eski. Ekran `assets/js/fin-transit.js` («🏦 Bank ko‘chirmasi» → «🚚 Yo‘ldagi pul (5710)»): oy holati, bank qatorlari, tafsilot, yopish / qayta ochish, kanallar sozlamasi. **Faqat hisob-kitob va yopish** — provodka F4 da. Sinov: `test-fin-transit.sql` 33, `fin-transit.test.mjs` 9 | F3.3 | ✅ 5710 har oy yopiladi (E-guruh sinovlari) |
| F3.5 | S | 0,5 | ✅ (reliz 32) Korporativ karta (5530 / 4230). Bajarildi (`fin-card.sql` + `fin-bank.sql`): bank hisobiga tur — `bank` yoki `card` (karta egasi — xodim, ro‘yxatdan; ketgan xodim yangi karta ololmaydi; qatori bor kartada raqam, sana, tur va ega qulf). Karta qatori **xarajat emas**: chiqim — OP-06 (hisobot kutilmoqda, 4230), OP-04 (qaytarish) yoki EX-40 (bank komissiyasi), kirim — OP-04 (to‘ldirish) yoki OP-06 (qaytarilgan sarf); boshqa statiya, qoida va bank hisobi qatoriga karta cheki — rad (`fin_bank_line_set` va bazada `trg_fin_card_line_guard`). Avtomatik tasnifda do‘kon nomidan chiqqan EX o‘rniga OP-06. Sarf xodimning karta chekiga (xarajat, to‘lov usuli «Korporativ karta») teng summada, ±30 kun ichida 1:1 bog‘lanadi — xarajat chekdan yoziladi. Hisobot qilinmagan sarf FIFO (qaytarilgan sarf eskisidan kamaytiradi, ortig‘i manfiy qator), yoshi maktab ish kunlarida, muddat `cardDays` (standart 10, 1–30, Direktor). RPC: `fin_card_state`, `fin_card_detail`. Ekran `assets/js/fin-card.js` («🏦 Bank ko‘chirmasi» → «💳 Korporativ karta»): kartalar (qoldiq, to‘ldirildi, sarflandi, komissiya, hisobot kutilmoqda, muddati o‘tgan), tafsilot (chek bog‘lash / bekor qilish, qaytarilganlar, to‘ldirishlar), muddat. Kassa RP-07 ga 4230 karta qoldig‘i qo‘shilmaydi — alohida ekran; provodka F4 da. Sinov: `test-fin-card.sql` 21, `fin-card.test.mjs` 5 | F3.3, F2.6; FD-35 | ✅ Karta xarajat emas (E3 sinovi: karta qatorida EX-40 dan boshqa EX yo‘q, RP-09 o‘zgarmaydi, kassa 4230 ga tegmaydi) |
| F3.6 | M | 2 | ✅ (reliz 33) RP-11; Click/Uzum kabinet bilan kunlik solishtirish. Bajarildi (`fin-recon.sql`): kabinetdan yuklab olingan tranzaksiyalar reyestri (CSV / XLSX) brauzerda o‘qiladi — serverga faqat tranzaksiya ID, kun, summa va holat (muvaffaqiyatli / bekor qilingan) boradi; to‘lovchi ismi, telefoni va karta raqami yuborilmaydi; kabinet API kalitlari kerak emas. Fayl oldindan ko‘riladi (`p.dryRun`), bir fayl qayta yuklanmaydi (xesh), keyingi fayl o‘sha tranzaksiyani yangilaydi (masalan, keyin bekor qilingan). Solishtirish har safar hisoblanadi: tizim to‘lovi kabinet qatori bilan tranzaksiya raqami bo‘yicha (qo‘lda kiritilgan Click / Uzum to‘lovi — o‘sha kun va summa bo‘yicha); farq turlari — tizimda yo‘q, kabinetda yo‘q, summa, kun, holat (biri qaytarilgan / bekor qilingan, ikkinchisi — yo‘q). Har kun: tizim (kassa hisobotlari bilan bir xil tushum ta’rifi), kabinet, farq va holat — mos / farq bor / tushuntirilgan (izoh, kamida 5 belgi, o‘zgarishlar jurnalida) / kabinet ma’lumoti yo‘q. RP-11 (`fin_rp11`): oy bo‘yicha har kanalning kunlik tushumi, Click / Uzum farqi va 5710 bloki. Ekran: «Bank ko‘chirmasi» → «🔁 Click / Uzum solishtirish» (`fin-recon.js`). Kim: Direktor, Moliya menejeri, buxgalter. | F3.4 | Farqlar kunlik — `test-fin-recon.sql` D1–D4 |
| F3.7 | S | 0,5 | ✅ (reliz 34) (ixtiyoriy) barcha kanallar uchun `payment_allocations`. Bajarildi (`fin-alloc.sql`): `apply_payment` (audit-7.sql) va `apply_to_invoice` (audit-5.sql) kassa moduli o‘rnatilgan bazada o‘quvchi navbat qulfi (L1) ostida to‘lovdan oldingi holatni oladi (`app.fin_alloc_snap`) va qo‘llangandan keyin o‘sha tranzaksiyada taqsimotni yozadi (`app.fin_alloc_write`): faktura, puldan / avansdan, 4010 yoki 6310 (kelgusi oy va ortiqcha pul), yangi ustunlar `channel` (click, uzum, bank va b.) va `mode` (exact / fallback); hujjatsiz (`docId` bo‘sh). Qoidalar — `kassa_tuition_alloc` bilan bir xil: eski avans avval, aniq faktura (Click aniq / Uzum) avval puldan; nazorat mos kelmasa — bitta qator (4010, fallback). `paymentId` — payments qatori (webhook kaliti, «_cr» siz kalit yoki «click_» + kalit). Yozilmaydi: summa 0, kalitsiz, `reattr`, `offset` va kassa yo‘lidagi naqd (o‘z yo‘lida yozadi), takroriy callback. Qaytarish taqsimotni o‘zgartirmaydi — to‘lov holati hal qiladi. Eski to‘lovlarga qayta tiklanmaydi (F4 sverka). Kassasiz bazada xatti-harakat o‘zgarmaydi. Ekran o‘zgarmaydi | F1.4 | Webhook testlari — test-fin-alloc.sql A1–A8 |

Foydalanuvchi: ko‘chirma yuklash, avtomatik moslashtirish, komissiyalar; bank varaqlari to‘xtaydi. Testlar: import,
moslashtirish, 5710, webhook’lar.

### 4-bosqich — Bosh kitob 2027-01-01 dan (29-mart – 1-may)
| ID | H | kun | Vazifa | Bog‘liq | Qabul |
|---|---|---|---|---|---|
| F4.1 | M | 2 | ✅ (reliz 35) `fin-gl.sql`: yozuvlar, qatorlar, davrlar; balans va davr himoyasi. Bajarildi: `gl_periods` (oy, ochiq / qulflangan), `gl_entries` (yil bo‘yicha bo‘shliqsiz raqam, tur auto / manual / opening / close / storno / reverse, manba kaliti — takror chaqiruv yangi yozuv yaratmaydi), `gl_lines` (debet yoki kredit, statiya, tahlil). Faqat qo‘shiladi, faqat bosh kitob funksiyalari orqali; balans — kechiktirilgan triggerda (Σ Dt = Σ Kt, ≥ 2 qator, balansdan tashqari 001 / 006 / 007 / 014 kirmaydi). Hisobvaraq faol, 0000 faqat boshlang‘ich qoldiqda (01.01.2027), statiya majburiy 5010 / 5110 / 5530 / 5710 / 2010 / 9xxx, kun 01.01.2027 (glStart) dan bugungacha; yopilgan kun (F1.16) va qulflangan oyga yozuv rad — server uchun ham. Storno: ochiq oyda qizil storno, qulflangan oy yozuviga bugungi teskari yozuv. RPC: `fin_gl_period_state`, `fin_gl_entry_get`, `fin_gl_period_lock` (Direktor; ketma-ket, qayta ochish sabab bilan). Ichki `app.fin_gl_post` / `app.fin_gl_reverse` — F4.2, F4.3, F4.8 uchun. Ekran — F4.6. Sinov: `test-fin-gl.sql` 26 | F1.1 | ✅ Balanssiz / qulflangan yozuv rad (B2, B5, D4, D6 sinovlari) |
| F4.2 | M | 2,5 | ✅ (reliz 36) `fin-gl-docs.sql`: kassa hujjatlaridan provodka va 1-yanvardan orqaga o‘tkazish. Bajarildi: hujjat o‘tkazilganda (KO-1, KO-2, o‘zaro hisob, avans hisoboti — barcha yo‘llar, `cash_docs` holati triggeri orqali) shu tranzaksiyada «auto» yozuv: har hujjat qatori — Dt va Kt qatori, o‘sha statiya; tahlil: 5010 da K = kassa, boshqasida qator tahlili (S, INV, M, PAY, P, T) va hujjat tomoni (S / E / C / F / B, «boshqa» — O); sana — kassa kuni; manba kaliti `cash_doc / id / post`. Bosh kitob yozuvi yozilmasa (statiya yo‘q, qulflangan oy …) — hujjat ham o‘tkazilmaydi. Bekor qilish — storno (ochiq oy) yoki bugungi teskari yozuv (qulflangan oy), hujjatning QT yozuvlari ham; boshlanishdan oldingi hujjat keyin bekor qilinsa — bekor qilingan kunga teskari yozuv. QT tasdig‘i — dalolatnoma sanasiga tuzatish yozuvi (Dt yangi / Kt eski hisobvaraq, statiya va tomon); faqat asos o‘zgarsa — yozuvsiz. `nc_opening` (Dt 5010 Kt 0000) yozilmaydi — kassa qoldig‘i F4.4 boshlang‘ich qoldig‘ida. Hujjatdan avtomatik yozuvda keyin o‘chirilgan statiya / hisobvaraq qabul qilinadi (qo‘lda yozuvda — yo‘q). Orqaga o‘tkazish `app.fin_gl_backpost` — boshlanishdan beri hodisalar xronologik, takror ishga tushirish xavfsiz, xato hodisa ro‘yxatda (qolganlari yoziladi); deployda va Direktor `fin_gl_backpost` bilan; nazorat — `fin_gl_doc_gaps`. Bank (BANK) va mavjud hodisalar (AUTO) — F4.3 | F4.1 | Har hujjatda balansli yozuv |
| F4.3 | L | 5 | ✅ (reliz 37) `fin-gl-sync.sql`: sverka-provodkachi + tungi sverka. Bajarildi: `app.fin_gl_sync` har ishga tushirishda manbalardan kerakli yozuvlarni hisoblaydi va bosh kitobdagi amaldagi versiya bilan solishtiradi (qatorlar kanonik ko‘rinishda): yo‘q — yoziladi; farq — storno + yangi versiya (manba kaliti versiyasi +1; qulflangan davr — bugungi teskari yozuv va joriy davrda yangi versiya, keyingi ishga tushirishlarda o‘zgarish emas); manba yo‘qoldi / bekor — storno; bir xil — hech narsa. Manbalar: faktura (PR-01…06, PR-08: birinchi hisoblangan kun, Dt 4010 Kt 9030 yalpi, F2.7 chegirmalari Dt 9050 [T], bemor kuni — 9030 storno, kelgusi oyga oldindan to‘langan — Dt 6310 Kt 4010; boshlanishdan oldingi faktura keyin bekor qilinsa — teskari yozuv), Click / Uzum / Payme / QR / terminal tushumi (PR-09/10/13: kassa kuni, Dt 5710 [CH] Kt F3.7 taqsimoti bo‘yicha 4010 / 6310, avansdan qo‘llangan qism Dt 6310 Kt 4010, bo‘lingan to‘lov — bolalari taqsimoti, aniqlanmagan — 6390) va qaytarishi (PR-16), pulsiz avans qo‘llash (PR-08), tasdiqlangan bank qatorlari (to‘lovga / xarajat hujjatiga / karta chekiga bog‘langan, OP-03 kanal hisob-kitobi, OP-04 o‘z hisoblari orasida — bir marta, odatiy statiya, bog‘lanmagan o‘quv to‘lovi — 6390; KO-1 ga bog‘langan — yozilmaydi), karta cheki (Dt xarajat Kt 4230 [E]) va orderisiz naqd xarajat (Kt 5010). Muammolar ro‘yxati `gl_sync_problems` (xato / ogohlantirish / ma’lumot; hal bo‘lgani yopiladi), ishga tushirishlar `gl_sync_runs`; har manba alohida (xato — ro‘yxatda). RPC: `fin_gl_sync_run` (Direktor, buxgalter; `dryRun` — hech narsa yozmaydi), `fin_gl_sync_state`. Tungi sverka — `backup.sh` zaxiradan keyin (`app.fin_gl_sync_night`), deployda ham. Maosh (PR-24) — F4.7; ekran — F4.6 | F4.1, F2.7, F3.1; FD-31…34, 40, 41 | Ikki ishga tushirish — 0 o‘zgarish |
| F4.4 | M | 2,5 | ✅ (reliz 38) `fin-gl-opening.sql`: boshlang‘ich qoldiq qoralamasi, solishtiruv va Direktor tasdig‘i. Bajarildi: buxgalter (yoki Direktor) `fin_gl_opening_build` bilan 31.12 suratidan (Direktor olgan, qulflangan, xeshi to‘g‘ri) qoralama tuzadi: tizim qatorlari — 5010 har kassa bo‘yicha (boshlanishdagi kassa kuni ochilishi) [K], 5110 / 5530 bank hisoblarining boshlang‘ich qoldig‘i [B], 4010 o‘quvchi va faktura bo‘yicha qarz [S, INV, M], 6310 avans va kelgusi oyga oldindan to‘langan [S], 6390 aniqlanmagan to‘lovlar [PAY], 6710 maosh qarzi [E, M]; tuzatish qatorlari — 1-yanvardan surat olinguncha kelgan onlayn / bank to‘lovlari «To‘lovlar» taqsimoti bo‘yicha qaytariladi, pulsiz avans qo‘llash, boshlanishdan oldingi faktura yanvarda bekor qilinsa, yanvarda to‘langan dekabr maoshi (bosh kitob yanvar sverkasi bilan ikki marta tushmasin). Buxgalter qolgan hisoblarni (asosiy vosita, kapital va h.k.) va nazorat jamlarini `fin_gl_opening_set` bilan kiritadi (tizim qatori bor hisobda qo‘lda qator — izoh bilan). Tekshiruv: har hisob jami = nazorat jami, xato muammo yo‘q, Dt = Kt (0000 sof nol, sun’iy tenglashtirish yo‘q), surat eng oxirgisi va qulflangan. Direktor `fin_gl_opening_approve` — qayta hisoblab barmoq izini solishtiradi, har hisob uchun bitta «opening» yozuv (Kt/Dt 0000) — 0000 = 0; bekor qilish `fin_gl_opening_void` (sabab bilan, storno). RPC holati `fin_gl_opening_state`. Ekran — F4.6 | F4.1, F1.16; FD-37, 42 | Jamlar mos; 0000 = 0 sun’iy tenglashtirishsiz |
| F4.5 | M | 3 | ✅ (reliz 39) `fin-gl-close.sql`: oy yopish yordamchisi MC-1…MC-13, qulf. Bajarildi: MC-1 to‘liqlik tekshiruvi (sverka shu oy uchun hech narsa o‘zgartirmaydi, sverka xatolari yo‘q, kassa hujjatlari bosh kitobda, har haqiqiy kassa bo‘yicha oy oxiri ro‘yxati, raqam bo‘shlig‘i yo‘q, har faol kanal oyi 5710 yopilgan, bank qatorlari tasdiqlangan, pul jadvallari qulfi — faqat qulf uchun); avtomatik yopish yozuvlari (kind close, oy oxiri sanasi): MC-2 Dt 6710 Kt 4210 (xodim bo‘yicha kichigi), MC-6 qayta tasnif (4010 kredit → 6310, 6410/6520 debet → 4410/4520, 6010 debet → 4330) va keyingi oyning 1-kuni teskarisi, MC-7 2010 → 9130, MC-8 9050 → 9030, MC-9 daromadlar → 9910, MC-10 9910 → xarajatlar, MC-11 9910 → 8710 (dekabrda 8710 → 8720); statiya saqlanadi; qayta bajarilsa o‘zgarmaydi, kechikkan yozuvda storno + yangi versiya; yopish yozuvi kun qulfi ostida ham yoziladi. MC-3/4/5/12 — buxgalter tasdig‘i (jurnal F4.7 / F4.8 / F4.11 da). MC-13: `fin_gl_period_lock` endi faqat yopilgan oyni qulflaydi (9xxx = 0, tasdiqlar, joriy yopish, pul jadvallari qulfi), oylar ketma-ket. Jadval `gl_month_closes`; RPC `fin_gl_close_state`, `_confirm`, `_run` (Direktor, buxgalter; dryRun). 43xx standarti — 4330. Ekran — F4.6 | F4.3; FD-39 | 9xxx = 0; qulf ishlaydi |
| F4.6 | L | 5 | ✅ (reliz 40) `fin-gl-report.sql`: jurnal (`fin_gl_journal`), OSV (`fin_gl_osv` — tahlil / statiya kesimi, balans tengligi), kartochka (`fin_gl_card` — ketma-ket qoldiq, muxbirlar, manba hujjat), hisob tahlili (`fin_gl_analysis`); FD-28 — ism faqat Direktorga, boshqalarga ID va ismsiz asos. Ekran «📒 Bosh kitob» (`assets/js/fin-gl.js`): OSV → kartochka → yozuv, jurnal, tahlil, oy yopish (F4.5 qadamlari, tasdiq, qulf), XLSX. Sinov: `test-fin-gl-report.sql` 27, node 10. Boshlang‘ich qoldiq va sverka ekrani — keyin | F4.2 | ✅ OSV → kartochka → hujjat |
| F4.7 | M | 2,5 | ✅ (reliz 41) `fin-gl-payroll.sql`: maosh bosh kitobda. Bajarildi: tasdiqlangan oy vedomosti sverkada (F4.3) oy oxiri sanasi bilan bitta yozuv — har xodim qatori Dt xarajat hisobvarag‘i (lavozimdan statiya: EX-01 / EX-02 → 2010, EX-03 → 9420, EX-04 → 9410; aniqlanmasa EX-03 va ogohlantirish) / Kt 6710, tahlil E (kassa tomoni kaliti) va M; summa = nominal − ushlanma + o‘rinbosarlik (RP-09 bilan bir xil), nol qator tashlanadi, kartasiz qator — ogohlantirish. Soliqlar alohida yozuv: JShDS Dt 6710 Kt 6410, INPS (JShDS ichida) Dt 6410 Kt 6520, ijtimoiy soliq Dt xarajat (EX-06) Kt 6520 — faqat Direktor stavkalar va «dan» oyini sozlaganda (`fin_gl_payroll_tax_set`; FD-44 dan keyin), ozod xodimlar (JShDS / ijtimoiy soliq). Vedomost qayta ochilsa — storno, qayta tasdiq — yangi versiya; qulflangan oyning soliq yozuvi o‘zgarmaydi. MC-1: tugagan oyda vedomost tasdiqlanmagan (yoki vedomostsiz maosh / avans) — xato. RPC `fin_gl_payroll_state` (o‘qish huquqi; ism — Direktorga); ekran «Bosh kitob» → «Maosh» (holat, xodimlar, sverka, soliq sozlamasi, XLSX). Sinov: `test-fin-gl-payroll.sql` 26 (sintetik yanvar: MC-2 dan keyin 4210 = 0), node 13 | F4.3; FD-38, 44 | ✅ Sintetik G testi; 4210 = 0 |
| F4.8 | M | 2 | ✅ (reliz 42) `fin-gl-manual.sql`: qo‘lda jurnal, storno, qayta tasnif; SK 483 shablonlari. Bajarildi: `fin_gl_manual_post` (Direktor, buxgalter; sabab 10–400 belgi majburiy, so‘rov kaliti — takror bosish yangi yozuv yaratmaydi; F4.1 tekshiruvlari: balans, statiya, kun / oy qulfi, glStart); 21 shablon (PR-17, 18, 21, 25–27, 31, 32, 34, 40, 44, 48, 56, 57, 61, 63 a–c SK 483 — 9430 / 9810 / 9820 → 6410, 6410 → 8840, 8840 → 8530; 64) — shablon qatori faqat ruxsat etilgan hisobvaraqlarga; qo‘lda yozuvda 50xx–57xx pul hisobvaraqlari, 9910 va yopiq (X) hisobvaraqlar rad (pul — kassa / bank orqali); tahlildagi o‘quvchi, xodim, kontragent mavjud bo‘lishi shart. `fin_gl_manual_reverse` — faqat qo‘lda yozuvni (avtomatik yozuv manbasida tuzatiladi): ochiq oyda storno, qulflangan oyda bugungi teskari yozuv. `fin_gl_reclass` — tanlangan qoldiqni (hisobvaraq, statiya, tahlil) boshqa tahlil / statiya / hisobvaraqqa bo‘lib o‘tkazish (masalan 4210 ni xodimlarga), qoldiqdan oshsa rad. `fin_gl_manual_state` — oy yozuvlari, shablonlar, MC-3/4/5/12 bo‘yicha sanoq. Ekran: «📒 Bosh kitob» → «Qo‘lda yozuv» (reliz ≥ 42). Sinov: `test-fin-gl-manual.sql` 29, `fin-gl.test.mjs` 19 | F4.1 | ✅ Sabab majburiy (A, B sinovlari) |
| F4.9 | S | 0,5 | ✅ (reliz 43) `fin-gl-export.sql`: RP-16 eksport E1–E8 (1C shabloni — FD-03 bo‘yicha). Bajarildi: `fin_gl_export({month})` (Direktor, Moliya menejeri, buxgalter; sukut — o‘tgan oy) — oy yozuvlari Dt — Kt juftlariga bo‘linadi (qatorlar tartibida ikki ko‘rsatkich, summa ulushlanmaydi, tiyin yo‘qolmaydi; storno — manfiy juft; aralash ishorali yozuv — tomon bo‘yicha aylantiriladi va belgilanadi), har juftda Dt / Kt tahlili va statiyasi, yozuv sarlavhalari (asos — FD-28 qoidasi bilan), OSV va `check`: har hisobvaraq bo‘yicha juftlar yig‘indisi = OSV aylanmasi. Ekran «📒 Bosh kitob» → «⬇ Oylik to‘plam (1C)» (reliz ≥ 43): bitta XLSX — Mundarija (oy holati, OSV bilan moslik), E5 provodkalar jurnali, E6 OSV, E7 kartochkalar, E8 hisob tahlillari, «1C Provodkalar» (F2.15 dagi E8 ustunlari tartibida + Dt / Kt subkonto 1–3; 1C «Загрузка данных из табличного документа»). E1–E4 — kassa to‘plamida, har kassa bo‘yicha. Sinov: `test-fin-gl-export.sql` 11, `fin-gl.test.mjs` 24 | F4.6 | ✅ OSV ga qayta yig‘iladi (C1, C2 sinovlari) |
| F4.10 | S | 0,5 | ✅ (reliz 44) `fin-gl-recon.sql`: solishtiruvlar 5010 = KO-4; 4010 − 6310; 5710; 4230. Bajarildi: `fin_gl_recon({month})` (Direktor, Moliya menejeri, buxgalter; sukut — o‘tgan oy) — har kalit bo‘yicha bosh kitob va hisob registri: 5010 [K] oy oxiri = kassa kitobi (oy oxirigacha oxirgi kassa kuni: yopilgan — yopilish qoldig‘i, ochiq — joriy qoldiq; sinov kassasi ko‘rsatiladi, sanalmaydi); 5710 [CH] = kanal oyi qoldig‘i (`fin_ch_month`; KO-2 bankka topshirish — «cit»); 4230 [E] = berilgan avanslar − naqd qaytim − avans hisobotining 4230 qismi + korporativ karta sarfi − biriktirilgan karta cheklari; 4010 − 6310 [S] = o‘quvchi kartochkasi (fakturalar sverka qoidasidagi kun bilan: hisoblangani — qarz, kelgusi oyga oldindan to‘langani — avans; avans qoldig‘i) — bugungi holat. Javob: bo‘limlar (kalitlar, farqlilari, jamlar; kassa va kanal — hamma qator, xodim va o‘quvchi — faqat farqlilari, 200 gacha), kassa va kanal nomlari, ismlar — Direktorga (FD-28). MC-1 ga «recon» bandi: farq bo‘lsa xato, oyni qulflab bo‘lmaydi (sabab «recon»; yopish yozuvlariga to‘sqinlik qilmaydi). Ekran «Bosh kitob» → «Solishtiruv» (reliz ≥ 44; XLSX). Sinov: `test-fin-gl-recon.sql` 15, node 3 | F4.3 | ✅ MC-1 talab qiladi (C2: farq — qulf sababi) |
| F4.11 | S | 0,5 | ✅ (reliz 45) `fin-gl-target.sql`: maqsadli foydalanish reyestri (MC-12). Bajarildi: jadval `gl_target_uses` (sana, summa, maqsad, asos hujjat, holat, bosh kitob yozuvi; faqat RPC orqali, o‘chirilmaydi); `fin_gl_target_post` — Dt 8840 Kt 8530 (manba target_use), summa ≤ 8840 qoldig‘i yozuv sanasida va keyin, reqId bilan takror bosish xavfsiz; `fin_gl_target_void` — sabab bilan storno (ochiq oy) yoki bugungi teskari yozuv (qulflangan oy); `fin_gl_target_state({month})` — hisoblangan / ishlatilgan / qoldiq, reyestr qatorlari, oydagi 8840 krediti, moslik. Moslik: reyestrdan tashqari 8840 debeti yo‘q, reyestr = bosh kitob, 8840 ≥ 0; mos bo‘lmasa MC-12 «to‘siq», tasdiqlanmaydi, oy qulflanmaydi (sabab «target»). Qo‘lda jurnal / qayta tasnifda 8840 debeti yo‘q, pr63c olib tashlandi; 8840 yozuvi storno qilinsa qoldiq reyestrdan kam qolmaydi. Ekran — «Bosh kitob» → «Maqsadli reyestr» (forma, bekor qilish, XLSX); «Oy yopish» MC-12 qatorida moslik | F4.8; FD-40 | 8840 bilan mos |

Foydalanuvchi: buxgalterga jurnal, OSV, kartochkalar, oy yopish; yanvar–mart ≈ 1-maygacha yopiladi. Testlar: sintetik
model, sverka o‘zgarmasligi, boshlang‘ich qoldiq. Chiqish: uchta toza yopilish (B rejim asosi).

### 5-bosqich — Hisobotlar (3-may – 5-iyun) va 6-bosqich — muvofiqlik (iyundan yoki FD-29 bo‘yicha oldin)
| ID | H | kun | Vazifa | Bog‘liq | Qabul |
|---|---|---|---|---|---|
| F5.1 | M | 2,5 | ✅ (reliz 46) `fin-gl-forms.sql`: 1/2-shakl qoralamasi. Bajarildi: 1-shakl (buxgalteriya balansi — davr boshi va oxiri) va 2-shakl (moliyaviy natijalar — yil boshidan yig‘ma, o‘tgan yilning shu davri bilan) bosh kitobdan; hisobvaraq → satr xaritasi kod guruhlari bo‘yicha (buxgalter hisob siyosatida tasdiqlaydi), jami satrlar formula bo‘yicha; 9xxx yopilmagan natija 450 ga — balans oy yopilmasa ham teng; 2-shakl oy yopishning natija yozuvlarisiz (MC-8 … MC-11), MC-7 tannarx kiradi. Tekshiruvlar: 400 = 780 (boshi va oxiri), 270 = MC-11 (hamma oy qulflangan bo‘lsa; aks holda «qoralama» va ochiq oylar), 0000 qoldig‘i, xaritasiz hisob, manfiy satrlar. RPC `fin_gl_forms({period})` (o‘qish huquqi). Ekran — «Bosh kitob» → «Hisobot shakllari» (ikki jadval, XLSX ikki varaq). 3/4-shakl — FD-45 (korxona o‘lchami) qaroridan keyin; 4-shakl pul oqimi — F5.2 | F4.5 | 400 = 780; 270 = MC-11 |
| F5.2 | M | 2 | ✅ (reliz 47) `fin-gl-cf.sql`: BHMS 9 pul oqimi statiyalar bo‘yicha. Bajarildi: 4-shakl qoralamasi bosh kitobdan — pul hisoblari 50xx–57xx (1-shakl 320-satri) qatorlari statiyaning CF belgisi bo‘yicha satrlarga (O·010 … Tax·200; qatorda statiya bo‘lmasa — yozuvdagi statiya); ikki variantli belgilar qarshi hisob bo‘yicha (I·060/070 — 04xx/0830 → 070; I·090 / O·040 — 4720 → 090; F·130/120 — 66xx → 120; F·110; 221 va «ichki» — 9540/9620 bo‘lsa → 221); ichki o‘tkazmalar oqimga kirmaydi. Bo‘limlar: operatsion 050, investitsiya 100, moliyaviy 170, soliqlar 210, sof oqim 220, kurs farqi 221, davr boshi 230, oxiri 240; o‘tgan yilning shu davri ustuni; statiyalar bo‘yicha jadval. Tekshiruvlar: 230 + 220 + 221 = 240 (bosh kitobdagi pul), CF belgisi yo‘q pul qatorlari, sof 0 bo‘lmagan ichki yozuvlar; hamma oy qulflangan bo‘lsa «ok». RPC `fin_gl_cf({period})` (o‘qish huquqi). Ekran — «Bosh kitob» → «Pul oqimi» (XLSX: 4-shakl va statiyalar varag‘i). Satr kodlari va nomlari — qoralama, buxgalter tasdiqlaydi | F4.3 | 230 + 220 + 221 = 240 |
| F5.3 | S | 0,5 | ✅ (reliz 48) `fin-gl-accrual.sql`: hisoblash asosidagi matritsa. Bajarildi: bosh kitobning 9xxx hisoblari (2-shakl bilan bir xil filtr — oy yopishning natija yozuvlarisiz) statiya × oy jadvali; daromad Kt − Dt, xarajat Dt − Kt; tannarx (2010) MC-7 dan keyin kiradi; statiyasiz yopish qatorlari alohida qator. Har oy va yil boshidan: natija = 2-shakl 270 (farq bo‘lsa xato, yopilmagan oy bo‘lsa qoralama). RPC `fin_gl_accrual({period})` (o‘qish huquqi). Ekran — «Bosh kitob» → «Hisoblash matritsasi» (XLSX). Kassa asosidagi matritsa (F2.5) o‘z joyida qoladi | F4.5 | = 2-shakl 270 |
| F5.4 | S | 1 | ✅ (reliz 49) `fin-cert.sql`, `fin-cert.js`: ota-ona ma’lumotnomasi (QR) va ish beruvchi dalolatnomasi. Bajarildi: jadval `fin_certs` (jurnal), raqam «ОМ-YYYY/NNNN» / «ИД-YYYY/NNNN»; bir xil ma’lumot bilan qayta chop etilsa o‘sha raqam va QR (nusxa soni oshadi), to‘lovlar o‘zgarsa yangi raqam, eskisi «almashtirilgan» (QR sahifasi yangi raqamni ko‘rsatadi); bekor qilish sabab bilan. Ma’lumotnoma: o‘quvchi to‘lovlari davr bo‘yicha (qaytarish va bekor qilinganlar ayiriladi, ish beruvchi to‘lagani kirmaydi), oylar, jami so‘z bilan; dalolatnoma (FD-34): tashkilot to‘lagan o‘quvchilar, hisoblangan / to‘langan, qoldiq. QR — `verify.html?c=` (`verify_cert`: to‘lovchi va to‘lovlar ro‘yxati ko‘rsatilmaydi). Ekran — «Buxgalteriya» → «📄 Ma’lumotnomalar» (Direktor, MM, buxgalter). Imzo qatorlari bo‘sh (G2/G5 ochiq) | F1.4 | Raqam o‘zgarmaydi; jurnal |
| F5.5 | M | 2 | ✅ (reliz 50) `fin-gl-control.sql`, `fin-gl.js` «Nazorat» varag‘i: nazorat hisobotlari (RP-21). Bajarildi: butunlik — aylanma Dt = Kt (oy va boshidan), 1-shakl (aktiv = passiv, 0000, xaritasiz hisob), 4-shakl (pul qoldig‘i, CF belgisi, ichki o‘tkazmalar), hisoblash matritsasi = 2-shakl 270, 9xxx oy oxirida 0; qoldiqlar (ogohlantirish) — tabiatiga teskari qoldiq, 6390, 5910, 4230 da 30 kundan ortiq harakatsiz qoldiq (ism faqat Direktorga); ko‘rib chiqish — qo‘lda yozuvlar, storno, oy tugaganidan 5 kun keyin kiritilgan yozuvlar, eng katta 10 yozuv. Butunlik xatosi — MC-1 «control» bandi xato va qulf sababi «control» (oy qulflanmaydi); ogohlantirishlar qulfga to‘sqinlik qilmaydi. XLSX | F4.3 | MC-13 dan oldin |
| F5.6 | S | 0,5 | ✅ (reliz 51) `fin-compliance.sql`, `fin-cal.js`: muvofiqlik taqvimi va eslatmalar. Bajarildi: 8 ta davriy ish — bosh kitob oyini yopish (keyingi oyning 5-maktab ish kuni; oy qulflanganda o‘zi bajarilgan), maosh soliqlari va INPS reyestri (15-sana, CL-21), kassa oylik inventarizatsiyasi (oxirgi maktab ish kuni, CL-13), choraklik oziq-ovqat inventarizatsiyasi (CL-15), 30-dekabr sanashi, yillik inventarizatsiya, KO-4 kitobini tikish (15-yanvar, ichki muddat), yillik hisobot (1-mart, CL-25). Holat: muddati o‘tgan / 7 kun ichida / kelgusi / bajarildi / taalluqli emas (sabab bilan); kim va qachon belgilagani saqlanadi. Eslatma — «Buxgalteriya» dagi «📅 Muvofiqlik taqvimi» tugmasida son (Telegram eslatmasi yo‘q: bot sozlanmagan) | — | Direktor va MM ko‘radi |
| F6.1 | L | 5 | ✅ 1-qism ✅ (reliz 52) `fin-fiscal.sql`, `fin-fiscal.js` «🧾 Fiskal qamrov»: oy bo‘yicha naqd KO-1 (chek / Direktor istisnosi / talab qilinmaydi), terminal — NKM Z-hisoboti (yo‘q / farq / mos kunlar), Click / Uzum / Payme — kanal usuli (chekni to‘lov tizimi beradi — asos bilan / qo‘lda chek raqami) va har to‘lovga chek raqami yoki Direktor istisnosi; kanalda chek raqami takrorlanmaydi. Tashqi tizimga hech narsa yuborilmaydi. 2-qism — Click `submit_items` orqali avtomatik yuborish: ✅ kerak emas (egasi, 2026-12-14: «Click o‘zi beradi»; Uzum ham shunday deb olindi — tasdiqlanmagan). Ish: «🧾 Fiskal qamrov»da Click (va Uzum) usuli — «Chekni to‘lov tizimi beradi», asos bilan (Direktor / buxgalter, jonli bazada). Uzum bermasligi ma’lum bo‘lsa — 2-qism Uzum uchun qayta ochiladi | FD-29 | Har naqd/POS fiskal yoki belgilangan |
| F6.2 | M | 2 | KO-4 ni ERI bilan imzolash ✅ (reliz 53) `fin-ko4sign.sql`, `fin-ko4.js` «✍️ KO-4 imzolari» (Kassa ekrani): har yopilgan kun varag‘iga kassir va buxgalter imzosi — qog‘oz belgisi (asl nusxa chop etilgan bo‘lishi shart) yoki ERI PKCS#7 (imzo aynan shu varaq matniga qo‘yilgani va sertifikat muddati tekshiriladi); imzo kun nusxasi va mazmun iziga bog‘lanadi, qayta ochilgan kun qayta imzolanadi; usul qog‘oz / ERI — ERI ga Direktor o‘tkazadi, 3 kun ikkala ERI imzosi bilan sinovdan keyin, shundan so‘ng qog‘oz yetarli emas. E-IMZO domen kaliti va kriptografik tekshiruv (E-IMZO serveri) — maktab ulaganda | FD-43 | Qog‘oz imzosi to‘xtashi mumkin |
| F6.3 | M | 2,5 | Maosh soliqlari moduli + INPS reyestri ✅ (reliz 54) `fin-paytax.sql`, `fin-ptax.js` «🧮 Maosh soliqlari» (Buxgalteriya): oy vedomostidan xodim bo‘yicha JShDS, INPS (JShDS ichida), ijtimoiy soliq; tizim hisobi ↔ bosh kitob soliq yozuvi ↔ topshirilgan hisobot (buxgalter kiritadi) solishtiruvi; muddat — keyingi oyning 15-sanasi, muddatgacha bankdan o‘tkazilgani (6410 / 6520); INPS reyestri CSV, ismlar faqat Direktorga | FD-38 | Hisobot bilan mos |
| F6.4 | S | 0,5 | ESF maydonlari; ish beruvchi dalolatnomalari ✅ (reliz 55) `fin-esf.sql`, `fin-esf.js` «🏢 Ish beruvchi va ESF» (Buxgalteriya): oy bo‘yicha bank orqali to‘lagan tashkilotlar, shu oyni qamragan dalolatnoma (F5.4) bormi; ESF faqat so‘rov bo‘yicha — jurnal (so‘rov → berildi: raqam va sana → bekor, berilganini faqat Direktor), ESF maydonlari (sotuvchi, xaridor, har o‘quvchi uchun oy hisobi, IKPU, o‘lchov birligi, QQSsiz) va CSV; yetishmayotgan maydon berishni to‘xtatadi; hisob o‘zgarsa «o‘zgargan»; o‘quvchi ismi faqat Direktorga | FD-34 | — |
| F6.5 | S | 0,5 | B rejimga o‘tish ro‘yxati ✅ (reliz 56) `fin-regime.sql`, `fin-regime.js` «🔀 Ish rejimi (A / B)» (Buxgalteriya): uch band jonli hisoblanadi — oxirgi 3 qulflangan bosh kitob oyi toza (qulfdan keyin qayta ochilmagan; o‘zgarishlar jurnalidan), shu oylardagi har kassa kuni varag‘i (KO-4) joriy usul bo‘yicha to‘liq imzolangan (F6.2), buxgalterning yozma roziligi qaydi (sana, raqam, kim imzolagan — Direktor yoki buxgalter kiritadi). B ga — faqat Direktor va uchala band bajarilganda; A ga qaytish — sabab bilan; B da band buzilsa rejim o‘zgarmaydi, ekran ogohlantiradi. Rejim belgisi hisobot va eksportni o‘zgartirmaydi. Sinov: `test-fin-regime.sql` 13, `fin-regime.test.mjs` 3 | FD-43 | ✅ 3 toza yopilish + yozma rozilik (B2, C2 sinovlari) |

### 5.9 Haftalik jadval
| Hafta | Sanalar | Dasturchi | Maktab tomoni |
|---|---|---|---|
| W46 | 9–14-noyabr | F0.10–F0.13, F0.11 | **14-noyabr: qarorlar yig‘ilishi**; oraliq qoidalar varag‘i |
| W47 | 16–21-noyabr | F0.14–F0.16 deploy; F1.1–F1.2 | **16-noyabrdan oraliq qoidalar**; **21-noyabr: G2 (vaqtincha)**; F0.18 |
| W48 | 23–28-noyabr | F1.3–F1.4; F0.17; F0.20 | **28-noyabr: namoyish va yo‘l nazorati** |
| W49 | 30-noyabr – 5-dekabr | F1.5–F1.8 | noyabr vedomosti tizimda (to‘lov eski usulda) |
| W50 | 7–12-dekabr | F1.9–F1.11, F1.13 | **12-dekabr: G1, G2 (imzo), G5** |
| W51 | 14–19-dekabr | F1.12, F1.14–F1.17 | UAT 1-raund; o‘qitish; **19-dekabr: FD-44 (G3)** |
| W52 | 21–26-dekabr | tuzatishlar; F1.18–F1.19; **21-dekabr: yashirin deploy** + `sinov` smoke (o‘quv to‘lovisiz) | UAT 2-raund, maosh kuni mashqi (o‘qitish — 14–18-dekabr, §8.7); **26-dekabr: G4** va G1–G6 yakuniy tekshiruv |
| W53 | 28-dekabr – 2-yanvar | qo‘llab-quvvatlash | **30-dekabr: sanash dalolatnomasi, daftarlarni yopish, sozlamalar, boshlang‘ich qoldiq (G6)**; 31-dekabr — kassa naqd ishlamaydi; dekabr vedomosti — maosh kunidan oldin (G3) |
| W01 | 4–9-yanvar | qo‘llab-quvvatlash | **4-yanvar: ertalab «31-dekabr holati» surati va qulf, rasmiy ishga tushirish**; parallel yuritish; birinchi tizim maosh kuni; Excel to‘xtaydi (≈ 9-yanvar) |
| W02–W03 | 11–23-yanvar | 1b | kunlik qo‘ng‘iroq; haftalik ko‘rik |
| W04–W08 | 25-yanvar – 27-fevral | 2 | 29-yanvar (juma, oyning oxirgi ish kuni): oylik sanash; buxgalter 2026 yilni 1-martgacha topshiradi |
| W09–W12 | 1–27-mart | 3 | bank eksporti; 31.12.2026 qoldiqlari |
| W13–W17 | 29-mart – 1-may | 4 | solishtiruv → boshlang‘ich qoldiq; yanvar–mart yopilishi |
| W18–W22 | 3-may – 5-iyun | 5 | B rejimni baholash |
| W23 dan | iyun | 6 | qaror bo‘yicha |

---

## 6. Qarorlar
**2026-11-10 — egasining qarori:** barcha qarorlar ijrochiga topshirildi — quyidagi jadvaldagi **tavsiyalar qabul
qilindi** (FD-01…FD-46; [BUX] bandlar buxgalter ko‘rib chiqquncha vaqtincha amalda). Faqat maktabning o‘zi beradigan
ma’lumotlar ochiq qoladi: fiskal kassa holati (G1), buxgalter va imzo ro‘yxatlari (G2, G5), bank kassa limiti (F0.4),
ishga tushirish rekvizitlari (F0.6), hisobdorlar qoldig‘i (F0.7), bank ko‘chirmasi namunasi (F0.8).

**2026-11-16 — egasining javoblari** (ishga tushirish savollari; §5, 0-bosqich): ta’sir qilgan qatorlarda «2026-11-16» belgisi bilan.
[BUX] bandlar bo‘yicha **buxgalter imzosi kutilmoqda** — `docs/moliya/shakllar.md`, Sh-8 tasdiq varag‘i (B1–B22, har qatorda FD raqami;
21-noyabr — vaqtincha ko‘rik, 12-dekabr — imzo, 19-dekabr — B19); buxgalter tuzatishlari shu varaq orqali dasturchiga keladi.

Dastur tavsiyalar bo‘yicha quriladi; imzolarni faqat ishga tushirish kutadi. Ta’sir: K — kod, D — ma’lumot, S — sozlama,
J — ish jarayoni.

| ID | Qaror | Tavsiya | Kim · muddat · ta’sir |
|---|---|---|---|
| FD-01 | Ishga tushirish sanasi | Yanvarning birinchi kassa kuni (4-yanvar), yil yakuni sanashi bilan; dekabrda yashirin o‘rnatish va UAT; zaxira — 1-fevral; 14-dekabr — tavsiya etilmaydi. **2026-11-16 — egasi:** «Boshlaymiz» — 4-yanvar; sanash — 30-dekabr kechqurun (31-dekabr kassa naqd ishlamaydi); 26-dekabr — G1–G6 yakuniy tekshiruv | Egasi · 14-noyabr · J |
| FD-02 | Dasturchi ustuvorligi | 0–1a yanvargacha birinchi; faqat boshlangan xavfsizlik ishlari va avariyalar aralashadi | Egasi · 14-noyabr · J |
| FD-03 | Ish rejimi | A: tizim hujjatlari + boshqaruv bosh kitobi, statutor registrlar buxgalterda; B — 3 toza yopilish + rozilik + ERI yoki imzolangan nusxalardan keyin **2026-11-26 — buxgalter (Sh-8 B1):** buxgalteriya dasturi — 1C; oylik to‘plam 1C «Загрузка данных из табличного документа» bilan yuklashga moslanadi (F2.15). **2026-11-26:** 1C ga yuklash uchun oylik kassa to‘plamida «E8 Provodkalar» varag‘i (F2.15, modul relizi 17) — buxgalter sinov yuklashida ustunlar moslashtiriladi. | [BUX] · 14-noyabr · J |
| FD-04 | KO-4 tarkibi | Faqat 5010; naqdsiz va o‘zaro hisob — ma’lumot blokida **2026-11-26 — buxgalter (B2):** rozi; naqdsiz — bank hisob raqami 5110 (korporativ karta — 5530), o‘zaro hisob — pulsiz yozuv. | [BUX] · 21-noyabr · K |
| FD-05 | Raqamlash | KO-1/KO-2 alohida, kalendar yili, server, uzluksiz, yanvardan 1 dan; KO-4 varaqlari 1 dan | [BUX] · 21-noyabr · S |
| FD-06 | KO-1 va printer | Har naqd to‘lovga KO-1 + patta (A5 / A4 yarmi); termal patta yo‘q. **2026-11-16 — egasi:** printer, seyf, shtamplar va qog‘oz zaxira — 30-dekabrdagi sanashgacha; «Q» blankalarini buxgalter raqamlaydi | Egasi · 21-noyabr · J |
| FD-07 | Chop etish | O‘zbek kirill (rus bor); «КАССА»; «1 234 567=89»; KO-4 2 nusxa; harakatsiz kunga varaq yo‘q; «юз». **2026-12-18 — egasi:** «barcha hujjatlar lotin harflarida chop etilishi kerak» — reliz 60 dan barcha bosma shakllar faqat o‘zbek lotinida («KASSA», so‘z bilan summa lotinda; ma’lumotnoma raqamlari «OM-» / «ID-»), til tanlovi yo‘q; «1 234 567=89», KO-4 2 nusxa o‘zgarmadi | [BUX] · 21-noyabr · S; egasi · 2026-12-18 |
| FD-08 | Imzo ro‘yxatlari | 1: direktor, o‘rinbosar; 2: bosh buxgalter, MM; KO-2 — 1 + 2 turli shaxslar, to‘lovdan oldin 2-ro‘yxat; rekvizitlar sozlamadan. **2026-11-16 — egasi:** 1-ro‘yxat o‘rinbosari — buyruq bilan tayinlangan o‘rinbosar (MM emas); buxgalter imzosi kutilmoqda (Sh-8, B16 — KO-1 / pattadagi «Bosh buxgalter» qatori bilan) **2026-11-26 — buxgalter (B16):** KO-1 va pattadagi «Bosh buxgalter» qatorini kassir imzolaydi — tizim shu qatorga kassir ismini chop etadi (`fin-print.js`), buyruq namunasi — 1-buyruq 5-band. | Egasi + [BUX] · 12-dekabr · S, J |
| FD-09 | Hujjatdagi hisobvaraqlar | BHMS 21 kodlari + analitika; «40.11» → 4010 + to‘lovchi turi; kassa qismi ishga tushirishdan oldin tasdiqlanadi | [BUX] · 21-noyabr · D |
| FD-10 | Statiyalar | 75 statiya va ikki moslik; «Boshqa» ≤ 2 %; IT-PARK — buxgalter | [BUX] · 21-noyabr · D |
| FD-11 | Operatsiyalar | §4.5 (kassadan soliq yo‘q; `out_loan_repay` 1a da; 4290/4890) **2026-11-26 — buxgalter (B7):** kassadan soliq to‘lanmaydi — rozi; dividend kassadan emas, faqat bank hisob raqamidan. | [BUX] · 21-noyabr · D |
| FD-12 | O‘quv KO-1 krediti | 4010 boshlangan davrga, 6310 ortiqcha va kelgusi oyga; avansdan — naqdsiz 6310→4010 | [BUX] · 21-noyabr · K |
| FD-13 | Bankka / bankdan | Topshirish 5710 orqali; olish Dt 5010 Kt 5110; komissiya bank tomonida **2026-11-26 — buxgalter (B9):** rozi; bankdan naqd olishda bank 1 % xizmat haqi oladi (bank tomonida, EX-40). | [BUX] · 21-noyabr · D |
| FD-14 | Xarid puli | 4230 + avans hisoboti ≤ 3 ish kuni (karta 10); hujjatsiz xarid ≤ L1, bitta statiya; xodimga — faqat hisobdor operatsiyasi. **2026-11-16 — egasi:** L1 = 0 (juda kerak bo‘lsa keyin kichik chegara va bitta statiya); muddat maktab ish kunlari bo‘yicha; buxgalter imzosi kutilmoqda (Sh-8, B10) | [BUX] + Egasi · 21-noyabr · S |
| FD-15 | Naqd maosh | Faqat kassir; har kishiga KO-2 + qaydnoma; karta — MM; o‘zaro hisob — Direktor (yozma ariza bilan; tizimda faqat Direktor) **2026-11-26 — buxgalter (B17):** naqd maosh — vedomost va imzo bilan; bir-birining maoshini ko‘rmasligi uchun har xodimga o‘quv yili davomida bitta to‘lov qaydnomasi (F2.14); karta — bank-mijoz orqali, buxgalter. **2026-11-26:** qaydnoma tizimda — «Kassa» → «Qaydnoma» (F2.14, modul relizi 17): har xodimga o‘quv yili bo‘yicha bitta varaq (oy, to‘lov turi, KO-2 / KO-1 №, sana, summa, imzo), boshqa xodimlar summalarisiz. | Egasi + [BUX] · 21-noyabr · K |
| FD-16 | Naqd qabul va kassa modeli | Kassir, g‘aznachi, direktor; bitta kassa, smenalar, topshirish-qabul sanashi. **2026-11-16 — egasi:** kassir — G‘aznachi lavozimidagi xodim; o‘rinbosar — buyruq bilan (MM va HR emas); naqdni faqat shu ikkisi oladi va beradi, Direktor — favqulodda; kassa du–ju. **2026-11-17 — egasi:** kassir tizimda «Kassir» roli bilan ishlaydi — kirim (KO-1), chiqim (so‘rov → tasdiq → pul berish), kunni ochish va yopish, kunlik hisobot (KO-4); o‘rinbosar — qo‘shimcha «Kassir» roli (sarlavhada «Rol: … ▾» bo‘lsa — undan tanlab); «G‘aznachi» tizim roli kassa xodimlariga berilmaydi (FD-30) | Egasi · 14-noyabr · J |
| FD-17 | KO-2 ruxsati | T1 — direktor belgilaydi; ≤ T1 2-ro‘yxat, > T1 direktor ham; 1a dan oldindan tasdiq. **2026-11-16 — egasi:** T1 qo‘yiladi; summa buyruqda va «⚙ Sozlamalar»da bir xil (Direktor yozadi; 0 qolsa har chiqim Direktor tasdig‘ini kutadi) | Egasi · 21-noyabr · S |
| FD-18 | Tekshiruvchi | 2-ro‘yxat (buxgalter yoki MM, direktor ham), o‘tkazmagan va yopmagan; buxgalter hisobi 1b. **2026-11-16 — egasi:** chiqim so‘rovlarini asosan MM tasdiqlaydi; kunni tekshirish va avans hisobotlari — buxgalter; biri yo‘q kuni ikkinchisi, telefondan ham; ikkalasi yo‘q kuni oddiy chiqim tasdiqlanmaydi; buxgalter roziligi — Sh-8, B1 (5-buyruq) | Egasi + [BUX] · 21-noyabr · K |
| FD-19 | Kun intizomi | Server sanasi; kecha avval yopiladi; boshqa shaxs — 2 kishilik dalolatnoma; kassa uchun orqaga yozish 0; oflayn §4.7 | Egasi · 21-noyabr · K |
| FD-20 | Tuzatishlar | Shu kun bekor qilish; oxirgi tekshirilmagan kunni direktor qayta ochadi; aks holda storno; tahrir yo‘q **2026-11-26 — buxgalter (B11):** 1 kundan keyin tuzatib bo‘lmasa hisobda xato qoladi — Direktor ruxsati bilan tuzatish kerak. Qaror: kassa hujjatining o‘zi (summa, sana, imzo) o‘zgarmaydi (Nizom 143, 25-band; CL-03); hisobdagi xato (statiya, hisobvaraq, tomon, asos izohi) — qayta tasnif dalolatnomasi: buxgalter kiritadi, Direktor tasdiqlaydi, asl hujjat va tarix saqlanadi (F2.13 — F4.8 dan oldinga tortildi); summa xatosi — sanashdagi kamomad / ortiqcha (FD-21). **2026-11-26: F2.13 ✅ (reliz 15)** — «QT» dalolatnomasi (doira: yopilgan kundagi «Xarajat» KO-2). | [BUX] · 21-noyabr · K |
| FD-21 | Sanash farqi | Bardoshsiz; shu kun 5910 / 9390; qaror — direktor: 4730 (yozma rozilik yoki shartnoma) yoki 9430. **2026-11-16 — egasi:** moddiy javobgarlik shartnomasi — kassir (g‘aznachi) va o‘rinbosar (kerak bo‘lsa zavxoz), 12-dekabrgacha; buxgalter imzosi kutilmoqda (Sh-8, B12) | [BUX] · 21-noyabr · K |
| FD-22 | Limit va maosh puli | Bank limiti (hujjatsiz 0), faqat ogohlantirish; 3 ish kuni rasmiy taqvim bo‘yicha. **2026-11-16 — egasi:** bankdan yozma javob kelguncha limit 0 — ortgan naqd pul har kuni bankka; bank — «Bank» turidagi kontragent; buxgalter roziligi — Sh-8, B1 (ichki kassa nizomi) **2026-11-26 — buxgalter (B15):** naqd pul har kuni bankka topshirilmaydi, inkassatsiya — har juma; «limit 0» bilan zid — bank bilan kassa limiti kelishilsa «⚙ Sozlamalar»ga kiritiladi (tizim faqat ogohlantiradi); egasi qarori kutilmoqda. **2026-11-26 — egasi (buxgalter javobini kutmasdan):** buxgalter tartibi qabul qilindi — inkassatsiya har juma (standart jadval; kunlar va kassada qoldiriladigan maydalik — «⚙ Sozlamalar»); jadvaldagi kunda kassirga eslatma, nazorat ro‘yxatida oxirgi 30 kunda o‘tkazib yuborilgan topshirish kunlari; kassa limiti bank bilan kelishiladi — «⚙ Sozlamalar»da bankka ariza uchun tavsiya (92 kundagi o‘rtacha kunlik naqd tushum × topshirish oralig‘i); «limit 0 — har kuni bankka» bekor (modul relizi 16). | Egasi + [BUX] · 21-noyabr · S |
| FD-23 | Oflayn naqd | Qabul qilinadi: NKM oflayn cheki; yozuv serverga o‘tmaguncha tizim varaqa bermaydi; bitta kompyuter. **2026-11-16 — egasi:** fiskal chek — onlayn kassa apparatidan (NKM); apparat buzilganda — soliq organida ro‘yxatdan o‘tgan kvitansiya daftari (bor; «Fiskal cheksiz (istisno)» belgisi bilan); oflayn tartib o‘zgarmaydi | Egasi · 21-noyabr · K |
| FD-24 | O‘zaro hisob, imtiyozlar | Dalolatnoma + yozma ariza + direktor; moddiy naf (SK 376) bo‘yicha buxgalter xulosasi; belgilar **2026-11-26 — buxgalter (B20):** o‘z farzandining o‘qishi uchun ish haqidan to‘langan summa daromad solig‘idan (12 %) ozod — o‘zaro hisob ro‘yxati xodim va oy bo‘yicha oylik to‘plamda (F2.16); chegirma moddiy naf hisoblanadimi — javob kutilmoqda. **2026-11-26 — egasi:** oylik kassa to‘plamida «E5 O‘zaro hisob» (xodim va oy bo‘yicha; F2.16) va «E6 Xodim farzandi» (chegirma bilan hisob-fakturalar — moddiy naf bo‘yicha xulosa uchun ma’lumot) varaqlari; soliq bazasiga kiritish — buxgalter xulosasi bilan, tizim soliq hisoblamaydi (modul relizi 16). | [BUX] + Egasi · 21-noyabr · J |
| FD-25 | Qaytarish | Direktor tasdiqlaydi va usul (asl kanal); kassir KO-2 bilan; balans to‘lov sanasida; 1 bank kuni; bankdan naqd olish shartmi — buxgalter **2026-11-26 — buxgalter (B15):** naqd qaytarish puli — kassadagi tushumdan (bankdan olish — 1 % xizmat haqi va vaqt); inkassatsiya bo‘yicha — FD-22. | Egasi + [BUX] · 21-noyabr · K |
| FD-26 | Rahbar / ta’sischiga pul | 4290 / 4890; shu oyda tasnif; xarajat emas **2026-11-26 — buxgalter (B13):** maqsadi o‘sha joyning o‘zida yozilsin (dividend bo‘lsa pul qaytmaydi) — tizimda «Asos va maqsadi» majburiy, dividend haqida ogohlantirish (`fin-kassa.js`); dividend — faqat bank orqali (B7), kassadan berilgan pul tasnifida dividend yo‘q. | [BUX] + Egasi · 21-noyabr · D |
| FD-27 | Tarix, Sheet, Excel | Sentyabr–oktyabr importsiz; noyabr–dekabr yetishmagan xarajatlar buxgalter imzolagan sinov bilan; oraliq qoidalar; Excel soyasi yo‘q; Sheet ≈ 15-yanvardan faqat ko‘rish | Egasi · 14-noyabr · J |
| FD-28 | Eksport | Ismli XLSX — faqat direktor; MM va buxgalter — ID bilan (D7 saqlanadi; o‘zgartirish faqat egasi imzosi bilan). **2026-11-16 — egasi:** ismli to‘liq fayllar (davr surati, KO-3, oylik to‘plam) — Direktorning xavfsiz arxivida, buxgalterga ismsiz nusxa; MM yuklaydigan qarzdorlar CSV va oylik A4 hisobot ham ismsiz (o‘quvchi — ID, xodim — maosh ID). **Kodda bajarildi (kod: 2026-11-17; 16-noyabr haftasidagi yangilanish bilan chiqadi):** «Moliya» qarzdorlar CSV (MM) — `qarzdorlar-<oy>-ismsiz.csv` (izoh qatori, «O‘quvchi ID»; ustunlar va jamlar bir xil); «Buxgalteriya» A4 (MM, buxgalter) — izoh, «-ismsiz», «Xodim (maosh ID)», muallif va imzo — rol nomi; «Xodimlar davomati» oylik A4 (MM, kassir) — maosh ID va kamera ID, lavozim va ruxsat sababisiz; ismli nusxa — Direktorda (HR’da ham — shaxsiy yozuvlar fayllari); ekrandagi ko‘rinishlar o‘zgarmagan | Egasi · 21-noyabr · K |
| FD-29 | Fiskal chek | G1 darvoza; naqd KO-1 da fiskal № majburiy; to‘lovchiga tizimdan QR kodli chek — faqat «Fiskal chek emas» yozuvi bilan, fiskal chek o‘rniga emas (**2026-12-27 — egasi**; ilgari yo‘q edi); chek turi — buxgalter; integratsiya 6-bosqichda. **2026-11-16 — egasi:** yozma tasdiq 12-dekabrgacha; NKM, karta terminali shu NKM da — bitta Z-hisobot (naqd + karta); chek turi va IKPU kodini buxgalter belgilaydi | Egasi + [BUX] · 12-dekabr · J, K |
| FD-30 | G‘aznachi | Kassir bilan teng; bazadagi moliya huquqlari olinadi. **2026-11-16 — egasi:** kassir — G‘aznachi lavozimidagi xodim; buyruq va moddiy javobgarlik shartnomasi bilan rasmiylashtiriladi. **2026-11-17 — egasi:** kassir tizimda «Kassir» roli bilan ishlaydi (kirim, chiqim, kunlik hisobot — FD-16); «G‘aznachi» tizim roli kassa xodimlariga berilmaydi (unda moliya menejeri darajasidagi huquqlar bor — vazifalar ajratilishi); hozir shu roldagi hisob naqd bilan ishlasa — Direktor uni «Kassir»ga almashtiradi; dasturda — rol tanlash ro‘yxatidagi «Kassir» tavsifi va HR lavozimi «G‘aznachi» → «Kassir» tavsiyasi (kod: 2026-11-17); «G‘aznachi» rolining bazadagi moliya huquqlarini olish — ✅ F2.9 (reliz 26): g‘aznachi = kassir (faktura yaratish, xarajat, avans qo‘shish, qaytarish, faktura bekor qilish — yo‘q) | Egasi · 23-yanvar · K |
| FD-31 | Materiallar | Oziq-ovqat 1010 + oylik chiqim dalolatnomasi + choraklik inventarizatsiya (variant — to‘g‘ridan-to‘g‘ri); kitob va idish 1080 + 014; kapital 0820/0870; asosiy vositalar — buxgalter **2026-11-26 — buxgalter (B14):** oziq-ovqat 1010 ga — rozi; sarf oy yakunida kalkulyatsiya (ishlatilgan mahsulotlar) bo‘yicha, oy keyingi oyning 10-sanasigacha yopiladi. | [BUX] · 23-yanvar · D |
| FD-32 | Daromad | Yalpi 9030, chegirma 9050 turi bo‘yicha; prorata — kamroq daromad; bemor kuni — 9030 storno (variant 9050); tavsiya 9050 (variant 9410) | [BUX] · 23-yanvar · D |
| FD-33 | Aniqlanmagan tushum, komissiya | 6390 (30 kunda ko‘rik); kanallar 5710 orqali; komissiya ko‘chirmadan | [BUX] · 27-fevral · D |
| FD-34 | Ish beruvchi to‘lovi | O‘quvchi bo‘yicha, to‘lovchi — tashkilot; oylik ma’lumotnoma; ESF — so‘rov bo‘yicha | [BUX] · 27-fevral · D |
| FD-35 | Korporativ karta | Alohida karta hisobi bo‘lsa 5530 + 4230; aks holda 4230 ↔ 5110 | [BUX] · 27-fevral · D |
| FD-36 | Bank formati | Bank-mijoz CSV/XLSX (hujjat №, STIR, hisob raqami) | Egasi · 27-fevral · K |
| FD-37 | Bosh kitob boshlanishi | 2027-01-01; buxgalter qoldiqlari + tizimdagi 5010 va o‘quvchilar (31.12 surati — 4-yanvarda olinadi, yanvarda surat olinguncha kelgan onlayn / bank to‘lovlari ayiriladi); avval solishtiruv | [BUX] · 27-mart · D |
| FD-38 | Maosh provodkalari | Xodim bo‘yicha, lavozimdan xarajat markazi, oy oxiri sanasi; stavkalar sozlamada; soliqlar FD-44 dan keyin avtomatik | [BUX] · 27-mart · D, K |
| FD-39 | Oy yopish | 5-ish kunigacha, qulf; faqat direktor ochadi; kechikkanlar — joriy davrga. **2026-11-16:** dekabr — 4-yanvar ertalab «31-dekabr holati» surati bilan bitta amalda (G6) | [BUX] · 23-yanvar · K |
| FD-40 | Soliq holati va imtiyoz | SK 483-modda shartlarini buxgalter tasdiqlaydi; 8840 + reyestr (013 emas); QQS va boshqa soliqlar hisoblanmaydi (tasdiq bilan); forma — qayta sotish. **2026-11-16 — egasi:** forma — maktabning o‘z sotuvi (tizimda shunday); chet el valyutasi qabul qilinmaydi | [BUX] · 27-mart · D |
| FD-41 | Depozit va umidsiz qarz | 6310 da, shartnoma bo‘yicha; direktor buyrug‘i bilan hisobdan chiqarish (007); moddiy naf tekshiruvi | [BUX] · 27-mart · D |
| FD-42 | Boshlang‘ich qoldiq majburiyatlari | Yopiq ilova ro‘yxati bo‘yicha buxgalter (kerak bo‘lsa yurist) tasdiqlaydi; valyutada bo‘lsa qayta baholash bilan | [BUX] + Egasi · 27-mart · D |
| FD-43 | Imzo va B rejim | Hozir KO-4 har kuni chop etilib imzolanadi; ERI keyin; B — 3 toza yopilishdan keyin | Egasi + [BUX] · aprel · J |
| FD-44 | Ish haqi fondi mosligi | Tizim vedomosti buxgalter hisobotidagi fond bilan bir xilligi yozma tasdiqlanadi (yoki tuzatish rejasi). **2026-11-16:** buxgalter imzosi kutilmoqda (Sh-8, B19); 2 ta takroriy maosh ID ni Direktor tuzatadi, noyabr vedomosti maoshdan oldin tasdiqlanadi (G3). **2026-11-26:** solishtirish uchun oylik kassa to‘plamida «E7 Vedomost» varag‘i — har xodim: hisoblangan, ushlanma, o‘rinbosarlik, avans, oldingi qoldiq, to‘lanadigan, to‘langan (naqd, karta, o‘zaro hisob, boshqa) va to‘lanmagan qoldiq (modul relizi 16) | [BUX] · 19-dekabr · J |
| FD-45 | Korxona o‘lchami | Kichik bo‘lsa 1/2-shakl; aks holda 1–4-shakl va izohlar | [BUX] · 27-mart · K |
| FD-46 | Ta’til rezervi | 8910 yuritilmaydi (standart) — buxgalter hal qiladi | [BUX] · 27-mart · D |
| FD-47 | Yuridik shaxsga kassadan naqd to‘lov | Standart — har to‘lov Direktor tasdig‘i bilan (chegara 0); amaldagi qonunchilik bo‘yicha chegara va kontragent turlari («yetkazib beruvchi» / «tashkilot» — yuridik shaxs; YaTT — «jismoniy shaxs») buxgalter tasdiqlaydi, Direktor «⚙ Sozlamalar»ga kiritadi. **2026-11-16 — egasi:** chegara 0, asosiy yo‘l — bank o‘tkazmasi; buxgalter imzosi kutilmoqda (Sh-8, B21 — kontragentlar turi va STIR bilan) **2026-11-26 — buxgalter (B21):** tekshirish joyi so‘raldi — «Buxgalteriya» → «🏢 Kontragentlar» (F2.2: tur va STIR; buxgalter saqlasa — tur tasdiqlanadi) va «Kassa» nazorat ro‘yxati («Kontragent turi»). | [BUX] · 12-dekabr · J |
| FD-48 | Direktorning o‘ziga (bog‘langan xodim kartasiga) beriladigan pul | Direktor bosqichini Direktor o‘zi imzolaydi (1-ro‘yxatdan yuqori imzo yo‘q); 2-ro‘yxat tasdig‘i (Moliya menejeri / buxgalter) o‘zgarishsiz talab qilinadi, pulni kassir beradi. 2-ro‘yxat xodimi o‘ziga beriladigan pulni tasdiqlamaydi — uning 2-ro‘yxat bosqichini boshqa 2-ro‘yxat xodimi yoki Direktor imzolaydi (g5). Tizim tekshiradi (g11): Direktor o‘z kartasiga chiqim orderi bo‘yicha pulni va naqd maoshni bermaydi (`kassa:self_recipient`), o‘zi yolg‘iz tasdiqlagan so‘rov (qaytarish) pulini ham (`kassa:self_pay`) — kassir beradi; kassir o‘ziga boshqa xodim tasdiqlagan avansni o‘zi beradi; buzilish — kassa-checks 24-bandida | Ijrochi (mustaqil ko‘rik) + [BUX] · 12-dekabr · K, J |
| FD-49 | Fiskal chek va aka-uka / opa-singil to‘lovi | Bitta fiskal chek — bitta o‘quvchining bitta naqd to‘lovi: farzandlar uchun alohida chek uriladi va har to‘lov o‘z chek raqami bilan kiritiladi. Bir chek raqami ikkinchi hujjatda rad etiladi (`kassa:fiscal_dup`); raqamga qo‘shimcha belgi qo‘shib kiritish taqiqlanadi (chek raqami NKM dagidek yoziladi). **2026-11-16 — egasi:** tasdiqladi (har o‘quvchiga alohida chek; karta terminali shu NKM da) | Ijrochi (mustaqil ko‘rik) + [BUX] · 12-dekabr · J |
| FD-50 | O‘quv to‘lovi muddati va qarz | Har oy fakturasi shu oyning 10-sanasigacha to‘lanadi; 11-sanadan to‘lanmagan qoldiq — qarz (qarzdorlar ro‘yxati, qarz yoshi, SMS eslatma, haftalik «To‘lov yig‘ilishi», ota-ona kabineti — bitta qoida: `app.kpi_debt_aging`, `kpi_collection`, `sms-remind`, sahifa). **2026-11-30 — egasi:** to‘lov har oyning 10-sanasigacha; masalan dekabr fakturasi 10-dekabrgacha to‘lanmasa — qarz. | Egasi · 2026-11-30 · K, J |
| FD-51 | O‘quv yili va yil yakuni | O‘quv yili — 2-sentyabrdan 30-iyungacha; 1-iyul – 1-sentyabr — yozgi ta’til (tugagan yilga tegishli). Maktab yil yakuni (o‘quv yili prognozi, baholar va sinf yozuvlari, bitiruv sanasi — 30-iyun, davr surati «O‘quv yili yakuni» 30.06, RP-09 o‘quv yili jami) o‘quv yiliga bog‘liq. Buxgalteriya yili (bosh kitob, yilni yopish, 31.12 qoldig‘i, soliq va moliyaviy hisobot, yillik inventarizatsiya) — qonun bo‘yicha kalendar yil, o‘zgarmadi («Moliyaviy yil yakuni» 31.12). Yagona ta’rif: `app.acad_year_start` / `acad_year_key` / `acad_summer` va admin.html ACAD-YEAR bloki. | Egasi · 2026-12-20 · reliz 60 |

---

## 7. Xavflar va nazorat; qonunchilik nazorat ro‘yxati

| ID | Xavf | Chora |
|---|---|---|
| RK-01 | Buxgalter band yoki rad etadi | [BUX] vaqtincha qabul; G2; A rejim; buxgalter roli 1b |
| RK-02 | Dasturchi vaqti boshqa reja bilan raqobat | FD-02; yo‘l nazorati; fevral zaxirasi; yashirin o‘rnatish |
| RK-03 | Vedomost va buxgalter hisoboti nomuvofiq | FD-44 (G3) maosh kunidan oldin; soliqlar FD-38 dan keyin |
| RK-04 | Fiskal chek talablari; patta chek deb tushunilishi | G1; fiskal № majburiy; «Фискал чек эмас» (order pattasida va QR kodli chekda); VM 943, 4-band xulosasi; F6.1 |
| RK-05 | Kassa limiti hujjati | F0.4; ogohlantirish |
| RK-06 | Kitobni chetlab o‘tish | Kunlik P1; detektor → revoke (✅ F2.9, reliz 26: detektor jurnali — «⚙ Sozlamalar» va nazorat ro‘yxati; 7 kun 0 yozuvdan keyin Direktor qulfi, o‘chirish — orqaga qaytarish) |
| RK-07 | Raqamlash buzilishi | Oxirgi qulf; yutuvchi handler yo‘q; parallel testlar |
| RK-08 | Webhook’larga ta’sir | Provodka triggeri yo‘q; L4/L5 webhook’da yo‘q; service_role testlari |
| RK-09 | Yangi jadval ochiq qolishi | RLS + revoke; verify-db; REST testlari; predeploy tekshiruvlari |
| RK-10 | Boshlang‘ich qoldiq sifati | Komissiya sanashi (farq majburlanmaydi); imzolangan ma’lumotnomalar; solishtiruv (F4.4) |
| RK-11 | ERI yo‘q | KO-4 har kuni chop etilib imzolanadi; ERI 6-bosqichda |
| RK-12 | Qat’iy ketma-ketlik noqulayligi | Ertalab tez yopish; dalolatnoma bilan o‘rniga yopish |
| RK-13 | Vazifalar ajratilishiga qarshilik | Buyruq (FD-15); o‘qitish |
| RK-14 | Tekshiruv rasmiyatchilikka aylanishi | Buxgalter ko‘rigi; RP-22 |
| RK-15 | Oflayn chekka holatlar | Bitta kompyuter; «hali o‘tkazilmagan» qatori; direktor ruxsati |
| RK-16 | Chop etish va eksportda shaxsiy ma’lumot | RLS; ismsiz eksport; shaxs hujjati saqlanmaydi |
| RK-17 | Ishga tushirish va maosh kuni bir haftada | Maosh mashqi; G3; direktor istisnosi |
| RK-18 | Qamrov kirib kelishi | 1a / 1b ajratilgan; §4.0 №12 |
| RK-19 | Imtiyoz shartlari va maqsadli foydalanish | FD-40; 8840 reyestri; berilgan pul xarajat emas |
| RK-20 | Faktura chegirmasi aralash (admin.html:10560) | ✅ F2.7 (reliz 22): yalpi va chegirma turlari fakturada (`grossAmount`, `discountParts`) — 4-bosqich provodkalari shundan |
| RK-21 | Bank formati noma’lum | F0.8; qo‘lda kiritish zaxirasi |
| RK-22 | Eski tablar revoke’dan keyin yozishi | Detektor haftasi; majburiy qayta yuklash |
| RK-23 | Superuser bo‘lmagan cheklovlar | `set_config` yoki ijro roli; `migration/test-chain-nosuper.sh` — zanjir shunday egasi bilan (2026-12-14) |
| RK-24 | Prod’da sinov xabarnomasi | Smoke faqat o‘quv to‘lovisiz; `kassa_void` xabarni bekor qiladi |
| RK-25 | Stend yo‘qligi prod’da mashqqa undaydi | F0.20 |
| RK-26 | Sheet parallel yuritilishi | Oraliq qoidalar; inventar; «faqat ko‘rish» sanasi |
| RK-27 | Yagona 2-ro‘yxat tasdiqlovchisi yo‘q kuni | Ikkinchi 2-ro‘yxat shaxsi; telefondan tasdiq |

Ustuvorlik: **M0** — ishga tushirishdan oldin; **M1** — dastlabki oylarda; **K** — keyin.

| № | Talab | Manba | Tizim / jarayon | Ust. |
|---|---|---|---|---|
| CL-01 | O‘z shakllari buyruq bilan, majburiy rekvizitlar (joy, lavozim, ism, imzo) | Qonun 14-modda; Nizom 143, 6, 11-band | F0.3; F1.14 | M0 |
| CL-02 | Ikki imzo ro‘yxati; 2-ro‘yxatsiz hujjat haqiqiy emas | Qonun 13-modda | F0.3; F1.10 | M0 |
| CL-03 | Kassa hujjatida tuzatish yo‘q; buzilgan blanka ilova | Qonun 14; Nizom 143, 25, 50-band | o‘zgarmaslik; storno; hisobdagi tasnif xatosi — qayta tasnif dalolatnomasi (F2.13 ✅, asl hujjat o‘zgarmaydi) | M0 |
| CL-04 | Saqlash ≥ 5 yil | Qonun 29; Nizom 143, 26-band | o‘chirish yo‘q; arxiv | M0 |
| CL-05 | ERI yoki har kuni imzolangan nusxa | Nizom 143, 3–5-band | KO-4 har kuni | M0 |
| CL-06 | Qaytarish: ariza, chek, F.I.Sh. li KO-2, 1 bank kuni, qaytarish cheki | VM 943, 1-ilova, 35–38-band | F1.6; CT-26 | M0 |
| CL-07 | Kassa limiti; maosh puli ≤ 3 ish kuni | MB yo‘riqnomasi (ro‘yxat 3003), 6, 17–24-band | F0.4; CT-13 | M0 |
| CL-08 | Har naqd va POS to‘lovga fiskal chek; ikkilamchi fiskal tizim taqiqi; oflayn 48 soat; maxsus kvitansiya daftari | PF-5813, 5-band; VM 943, 1-ilova, 4, 6, 30, 31, 33-band | G1; CT-21; F6.1 | M0 / K |
| CL-09 | Chekda to‘g‘ri IKPU | SK 223-modda 5-qism | F0.5 | M0 |
| CL-10 | Kvitansiya daftarlari va «Q» — qat’iy hisobdagi blankalar | BHMS 19, 5-band; 006 | yopish dalolatnomasi; oylik inventarizatsiya | M0 |
| CL-11 | Shaxsiy ma’lumotni kamaytirish | D6 / D7 | RLS; ismsiz eksport | M0 |
| CL-12 | Kun / oy qulfi | ichki nazorat | CT-04, CT-27; F2.8 ✅ (reliz 19 — barcha pul jadvallari) | M0 |
| CL-13 | Oylik komissiya inventarizatsiyasi (INV-16); moddiy javobgar almashganda inventarizatsiya | BHMS 19, 5, 8, 60–61-band | 30.12 sanash (31.12 holatiga); F2.8 ✅ (INV-16 — kunni yopishda va moddiy javobgar almashganda smena topshirishda); topshirish-qabul | M1 |
| CL-14 | Natija o‘sha oyda; qaror rahbarda; aybdor bo‘lmasa — xarajat | BHMS 19, 69, 70, 72-band | CT-14; FD-21 | M0 |
| CL-15 | Choraklik oziq-ovqat inventarizatsiyasi | BHMS 19, 5-band | 1010 (FD-31) | M1 |
| CL-16 | Click / Uzum / QR fiskalizatsiyasi | VM 943, 1a-ilova | F0.5; F6.1 | M1 |
| CL-17 | Avans hisoboti muddati siyosatda | VM 424, 22-band (tavsiya) | FD-14 | M1 |
| CL-18 | Soliq bank orqali naqdsiz | SK 74-modda | kassadan soliq yo‘q | M0 |
| CL-19 | Moddiy naf bo‘yicha soliq agenti; o‘zaro hisobga rozilik | SK 376-modda | FD-24, FD-41 | M1 |
| CL-20 | Hujjatlar aylanishi grafigi buyruq bilan | Nizom 143, 52–53-band | F0.3 | M0 |
| CL-21 | Maosh soliqlari va INPS reyestri 15-sanagacha | SK 381, 405; ro‘yxat 3577 | buxgalter; F4.7 | buxgalter |
| CL-22 | Ota-onaning JShDS imtiyozi hujjatlari | SK 378-modda 16-band | patta; F5.4 | K |
| CL-23 | Ilovalarga «Олинди» / «Тўланди»; sana tartibida tikish | Nizom 143, 18–19, 28-band | qog‘oz shtamp | M0 |
| CL-24 | Bank o‘tkazmasi uchun ESF (mansabdor fikri) | normativ hujjat emas | F6.4 | K |
| CL-25 | Yillik hisobot 1-martgacha; kichik bo‘lmasa 1–4-shakl | 181-buyruq, 7, 9–10, 13-band | F5.1; FD-45 | K |

---

## 8. Sinov, ishga tushirish, parallel yuritish, o‘qitish, Excel/Sheet’dan voz kechish
**8.1 Sinov** (faqat lokal stek va sinov stendi, sintetik / SINOV ma’lumot): `test-kassa.sql` (bitta tranzaksiya,
ROLLBACK, test soati; raqamlash, idempotentlik, bekor qilish, I1–I6, triggerlar, 9 rol + anon, oflayn, qaytarish, fiskal
/ tomon / ruxsat / L1, davr qulfi); `test-kassa-race.sh` (8 × 200 ROLLBACK bilan; `apply_payment` bilan 500 aralashuv;
ikki katta KO-2; yopish paytida o‘tkazish; yil chegarasi; yarim tundan keyingi sinxronlash); PostgREST rad etish testlari;
`node --test` (so‘zlar, shablonlar, XLSX); statik UI (`_setClient`); Playwright — repo’dagi `tests/kassa-e2e` (lokal stend,
`run-all.sh`, kutilgan sonlar README’da) va sinov stendida (yangi dizayn, 1440/390: 3 to‘lov —
biri ortiqcha, biri kelgusi oyga; qaytim; T1 dan katta xarajat; topshirish; bekor qilish; farq bilan yopish; tekshirish);
regressiya (payments `npm test`, test-audit-fixes, test-public-close, test-auth-rls). Moslik: P1 KO-1 = naqd to‘lovlar;
P2 KO-4 zanjiri; P3 hisoblagichlar; P4 naqd xarajat = KO-2; P5 maosh/avans = KO-2; P6 bosh kitob 5010 = KO-4; P7 mavjud
P = I + C auditi (admin.html:9910-10019); P8 qaytarish = KO-2.

**8.2 Prod xavfsizligi.** Odatiy bitta tranzaksiyali deploy, ish vaqtidan tashqari; verify-db; `kassa-checks.sql`
faqat o‘qish rejimida. Yashirin o‘rnatish ≈ 21-dekabr (`kassaGoLive` bo‘sh). Prod tekshiruvi — faqat o‘qish yoki `sinov`
kassada o‘quv to‘lovisiz operatsiyalar (`in_other` / `out_expense`, «СИНОВ»); o‘quv to‘lovi smoke yo‘q (ota-onaga xabar
navbatga tushadi), majbur bo‘lsa — telefonsiz SINOV o‘quvchi va `'pay__<id>'` «skipped». `main` kassa testga
ishlatilmaydi. Ommaviy amal yo‘q: backfill — sinov ishga tushirishi, keyin buxgalter RPC si. Xabar faqat `--dry`; SMS
faqat +998 va testda emas. Repozitoriyda sir va rekvizit yo‘q. SINOV kassa hujjatlari belgilangan sinov yozuvi sifatida
qoladi. Orqaga qaytarish: git revert yoki `kassaGoLive` ni tozalash; obyektlar o‘chirilmaydi; RF-08 uchun tiklash
migratsiyasi tayyor.

**8.3 Oraliq qoidalar (16-noyabrdan; kodsiz, bir varaq).** (1) Har xarajat o‘sha kuni «Buxgalteriya»ga, izohda Р/О
raqami va kimga. (2) O‘quv to‘lovi faqat tizimda; tracker tushum to‘ldirilmaydi. (3) Bankka topshirish va bankdan olish
— kirim ham, xarajat ham emas. (4) Har kech kassir va MM sanab, qisqa dalolatnoma imzolaydi. (5) Zavxoz qog‘ozda joriy
qoldiq va chek; qaytim kirim orderi bilan. (6) Kun boshi qo‘lda tuzatilmaydi. (7) Maosh va avans faqat tizimdagi
«Maosh berish» va «Xodim avansi» orqali; noyabr vedomosti tizimda tasdiqlanadi. (8) Qaytarish faqat «↩ Qaytarish»
orqali. (9) Qog‘oz order daftarlari 30-dekabr kechqurun dalolatnoma bilan yopiladi. (10) Sheet faqat tarix uchun. Varaq 2026-11-16
da e’lon qilingan (egasi); yil yakuni qoidasi (30-dekabr — oxirgi naqd kun, 31-dekabr kassa naqd ishlamaydi) varaqqa qo‘shilgan.

**8.4 O‘tish.** 21-dekabr: navbat bo‘shligi, deploy, verify-db, `kassa-checks.sql`, `sinov` smoke, `tg-daily --dry`.
30-dekabr (chorshanba) kechqurun (egasi qarori, 2026-11-16): komissiya sanashi → `kassa_opening` (farq majburlanmaydi, direktor hal
qiladi); buxgalter daftarlarni yopish dalolatnomasini imzolaydi (006); direktor `kassaGoLive`, imzolar, limit, T1, L1 ni
kiritadi; F0.7 — hisobdorlarning nol qoldiq ma’lumotnomalari (Sh-7); to‘lanmagan qaytarishlar ro‘yxati. 31-dekabr: kassa naqd ishlamaydi (istisno — qog‘oz order, 4-yanvar
ertalab qayta sanash va `kassa_opening` qayta). 4-yanvar ertalab, birinchi kassa kuni ochilishidan oldin: «31-dekabr holati»
surati qulf bilan (`fin_snapshot_take`, `lock`; 30–31-dekabrda qulf bilan olinmaydi; surat — olingan paytdagi holat: yanvarda surat
olinguncha kelgan onlayn / bank to‘lovlari kiradi, buxgalter ularni ayiradi), keyin rasmiy boshlanish.

**8.5 Parallel yuritish (≤ 5 ish kuni, AC1.19 bajarilguncha).** MMning kunlik ro‘yxati (≈ 10 daqiqa): sanash = tizim;
har KO qog‘oz manbasi va outbox / «Q» jurnali bilan belgilangan; Click/Uzum kabinet = kanal bloki; bank = `in_bank` /
`out_bank`; raqamlar uzluksiz, bekor qilishlar izohlangan; Telegram = RP-02; P1/P4/P5/P8 = 0. Excel soyasi yuritilmaydi.

**8.6 Orqaga qaytish (ish jarayoni).** «Q» blankalari oxirgi tizim raqamidan davom etadi; Excel oxirgi tizim kun oxiridan
qayta boshlanadi; tizim hujjatlari haqiqiy qoladi; buxgalter oyni birlashtiradi; qayta ishga tushirish yangi sanashdan.

**8.7 O‘qitish** (faqat stendda): kassirlar va o‘rinbosar 2 × 90 daqiqa; MM 60; buxgalter 60; direktor 30; HR 30
(vedomost tasdig‘i — maosh kunidan oldin); hisobdorlar (zavxoz, oshpaz) 20 daqiqa («Олдим», cheklar, qaytim, yanvar
avans hisoboti); keyingi bosqichlar 30–60 daqiqa. Davomiylikni egasi qabul qilgan (2026-11-16); kun va soat — taklif jadvali
(`docs/moliya/ishga-tushirish.md`, §1: 14–18-dekabr — o‘qitish va 1-qabul sinovi, 21–25-dekabr — 2-qabul sinovi va maosh kuni mashqi).

**8.8 Qo‘llab-quvvatlash.** 2 hafta kunlik 15 daqiqalik qo‘ng‘iroq (kassa yopilgach: kassir, MM, navbatchi); kassa soatlarida
navbatchi — server huquqi bor shaxs (egasi yoki u tayinlagan administrator; egasi, 2026-11-16); P1 — o‘sha kuni (aks holda
«Q»), P2 — 2 kun, P3 — keyingi reliz; server ishlamasa — NKM oflayn cheki + outbox yoki «Q» + kech kiritish; NKM ishlamasa
— maxsus kvitansiya daftari; haftalik ko‘rik (RP-22).

**8.9 Voz kechish.**
| Artefakt | O‘rniga | To‘xtaydi |
|---|---|---|
| Excel kunlik varaqlari | KO-4 + RP-02 | parallel yuritish chiqishi (≈ 9-yanvar) |
| Excel kirim orderlari va qog‘oz П/О, Р/О daftarlari | KO-1 + patta, KO-2 | 30-dekabr kechqurun (yopish dalolatnomasi; arxiv ≥ 5 yil) |
| Tracker chiqim | KO-2 + Buxgalteriya reyestri | parallel yuritish chiqishi |
| Tracker tushum va shablonlar | tizim fakturalari va to‘lovlari | 16-noyabrdan to‘ldirilmaydi |
| Tracker Dashboard | RP-02, RP-08/09, Moliya ekranlari, RP-19 | 2-bosqich |
| Zavxoz varag‘i | hisobdor kartochkasi + avans hisoboti | ishga tushirish |
| Bank varaqlari | bank importi | 3-bosqich |
| Buxgalterning Excel KO-1 / KO-4 | tizim chop etishlari | ishga tushirish |

Sheet funksiyalari inventari (F0.19): har varaq — kim, nima uchun, o‘rnini nima bosadi yoki «egasi voz kechdi»; Drive
«faqat ko‘rish» sanasini egasi belgilaydi (tavsiya ≈ 15-yanvar).

---

## 9. Talablar → vazifalar
| Talab | Qayerda |
|---|---|
| REQ-01 «Xuddi 1C kabi» | §1.2, §4; F1.1–F1.16, F2.6, F3.2–F3.4, F4.1–F4.6, F5.1 |
| REQ-02 / 03 Kunlik kirim va chiqim | KO-1 / KO-2 (F1.4, F1.10); RP-02 (F1.15); RP-08 (F1.22) |
| REQ-04 Qoldiq | KO-4 kun oxiri (F1.9); KPI (F1.12); Telegram (F1.15) |
| REQ-05 Hujjat raqami | F1.3; FD-05; chop etish F1.14 |
| REQ-06 / 07 Kun boshi va oxiridagi kassa | I3, sanash dalolatnomasi, farq shu kun (F1.9, FD-21, §8.4) |
| REQ-08 / 09 Kimga / kimdan qancha | KO-2 «Берилсин», KO-1 «Олинди», tomon majburiy (CT-22), RP-02 (F1.15), kontragentlar (F1.1; ✅ F2.2 — karta va RP-10 kontragent ko‘chirmasi) |
| REQ-10 Hammasi avtomatik | §4.16 (avtomatik hujjatlar, qo‘lda qoladigan qadamlar); F3.3, F4.3, F4.5 |
| REQ-11 Har xarajat statiya bo‘yicha | CT-23, F1.4, F1.13, F2.1, F2.6, §4.4, F2.3, RP-08/09, F4.3, F5.1; to‘liqlik jadvali §4.16 |
| REQ-12 Ish rejasi | §5, §5.9, §6 |
| REQ-13 Dizayn to‘xtatilgan | mavjud komponentlar; AC1.17; alohida modul |
| REQ-14 Namunalarni o‘rganish | §2, B-ilova, §4.15 |
| CON-01 Sentyabr–oktyabr Sheet’da | FD-27; §8.3; §8.9 |
| CON-02 Pul hisoblash qoidalari o‘zgarmaydi | bosh kitob faktura summasini oladi; F2.7 summani o‘zgartirmaydi |
| CON-03 D1–D9 | D2 — §4.10; D6/D7 — FD-28; D9 — PR-23 |
| CON-04 Prod xavfsizligi | §8.1–§8.2 |
| CON-05 Ommaviy repozitoriy | belgilar, yopiq ilova, sozlamalar |
| CON-06 Muhandislik qoidalari | §3.3, §4.17, F0.10, F1.18 |

---

## A-ilova. Manbalar
Qonunchilik (lex.uz): Buxgalteriya hisobi to‘g‘risidagi qonun (O‘RQ-404) — https://lex.uz/docs/-2931253 ; Hujjatlar va
hujjatlar aylanishi nizomi (IMV 143, ro‘yxat 3538) — https://lex.uz/docs/-7041901 ; BHMS 21 (191-buyruq, ro‘yxat 3593) —
https://lex.uz/uz/docs/7282737 , https://lex.uz/ru/docs/7282759 (eski 1181: https://lex.uz/ru/docs/417624) ; BHMS 19
(ro‘yxat 3548) — https://lex.uz/docs/-7058433 ; BHMS 9 (ro‘yxat 3592) — https://lex.uz/docs/-7282782 ; Moliyaviy
hisobotlar nizomi (181-buyruq, ro‘yxat 3567) — https://lex.uz/uz/docs/7194594 ; Soliq kodeksi — https://lex.uz/docs/-4674902 ;
MB yo‘riqnomasi (ro‘yxat 3003) — https://lex.uz/ru/docs/3716827 ; MB kassa qoidalari 2687 (2019 dan kuchsiz, namuna) —
https://lex.uz/acts/2683847 , https://lex.uz/docs/-2683844 ; PF-5813 — https://lex.uz/docs/-4502381 ; VM 943 —
https://lex.uz/docs/-4603329 ; PF-246 — https://lex.uz/docs/-7897630 ; PQ-403 — https://lex.uz/docs/7231946 ; VM 424 —
https://lex.uz/docs/-6139421 ; INPS tartibi (ro‘yxat 3577) — https://lex.uz/uz/docs/7231786 .
1C va amaliyot: https://1c.uz/v8/generic_products/uz_accounting.php ; https://1c.uz/v8/accounting2.0-3.0.php ;
https://scloud.ru/ask_question/bank-i-kassa/formirovanie-kassovoy-knigi-ko-4-v-1s-8-3-bukhgalterii-3-0/ ;
https://42clouds.com/ru-ru/manuals/uchet-kassovyh-operaczij-v-1s-buhgalteriya/ ; https://buh.ru/articles/faq/47496/ ;
https://buhexpert8.ru/?p=244283 ; https://buxgalter.uz/publish/doc/text211644_kak_vesti_kassovuyu_knigu111 ;
https://buxgalter.uz/publish/doc/text217782_kak_oformit_prihodnyy_kassovyy_order2 ;
https://buxgalter.uz/publish/doc/text213124_zapolnenie_avansovogo_otcheta_v_uzbekistane_obrazec_i_oformlenie_v_1s ;
https://buxgalter.uz/ru/publish/doc/text211689_provodki_po_zarplate_v_uzbekistane_nachislenie_uderjaniya_vyplata ;
https://docs.click.uz/merchant-api/fiscalization ; https://developer.help.paycom.uz/metody-merchant-api/setfiscaldata/ .
Tasdiqlanmagan: INPS stavkasi manbasi; admin ilovasiga VM 943, 4-band tatbiqi; korxona o‘lchami; SK 483 ning qo‘shimcha
daromadga tatbiqi; QR majburiyatining maktabga tatbiqi.

## B-ilova. Namunaviy varaqlar tuzilmasi (summasiz)
- **Kunlik kassa varag‘i:** A Sana | B Kun boshiga qoldiq | C Tushum | D Jami chiqim | E Kun oxiriga qoldiq (`=B+C−D`) |
  F Click | G Uzum | H Пластик Карта Узкарт | I Банк Х/Р тушган | J П/К.Клик.Узум услуга 1 % | K Банкдан тушган пуллар |
  L прочи тушумлар | M укиш пули; kuniga bitta qator (Du–Sh), hujjat ro‘yxati yo‘q.
- **Kirim orderlari:** oktyabr — B «Сана», D «Кимдан» (boshida `П/О-N`), E «нима учун», F «сумма»; noyabr — A «Сана»,
  B «№» (butun son), C «Кимдан», D «нима учун», E «сумма».
- **Tracker chiqim:** A ID `<prefiks>-EXP-nnnn` (har oy qaytadan), B sana, C oy, D toifa (13), E tavsif (`Р/О-N`, 9+
  yozilish shakli), F tavsif, G kim so‘radi, H tasdiqlovchi, I usul, J summa, K kimga, L chek № (noyabrda Р/О), M holat.
- **Tracker tushum:** A ID, B ism, C sinf, D holat, E kunlar, F–G narx va prorata, H chegirma %, I–N kasal kun, tavsiya,
  mukofot, O tasdiqlovchi, P tuzatish, Q oy boshi qoldig‘i, R kutilgan, S–W to‘langan (Naqd/POS/Click/Uzum/Bank), X jami,
  Y qoldiq, Z sana (matn), AA kvitansiya raqami (noyabr, naqd), AB izoh.
- **Kassir kirim kitoblari:** A sinf / ID, B ism, C Naqd, D Click, E Uzum, F Terminal, G sana, H jami, I izoh; Bank yo‘q.
- **«Jami»:** C–E oylar (boshqa varaqqa qator o‘rni bo‘yicha havola), F jami, J tizim bilan solishtirish izohi, K to‘lov,
  M farq (`F − K`).
- **Bank aylanmasi:** sana | to‘lov maqsadi | kirim | chiqim; hujjat №, kontragent, STIR, hisob raqami yo‘q.
- **Zavxoz hisobi:** Sana | Kun boshiga qoldiq | Maqsadi | Berilgan | Ishlatilgan | Qaytim | Qoldiq | Izoh.
- **KO-1 shabloni (foto):** A–H order, I kesish chizig‘i, J–M «патта»; «Форма КО-1», «сонли ҒАЗНА КИРИМ ОРДЕРИ», sana;
  jadval «Дебет» | «Кредит» (корреспондент / таҳлилий / мақсадли йўналиш) | «Пул миқдори»; «Олинди», «Асоси»,
  «Қиймати ёзув билан», «Иловаси», «Топширди»; patta: «Олинди», «Асоси», «Қиймати сўз билан», «Қабул қилди». Yo‘q: joy,
  lavozim va F.I.Sh., bosh buxgalter va kassir qatorlari.
- **KO-4 sahifasi (foto):** «Касса за {sana}» (qo‘lda), «Лист {N}»; ustunlar 1–5: hujjat raqami (bo‘sh) | kimdan /
  kimga | korrespondent hisob | kirim | chiqim; kun boshi, jami, kun oxiri; format so‘m=tiyin, ajratgichsiz
  (`1234567=89`), nol «-», tegishli emas «X»; kassir va buxgalter imzosi, «… {N} приходных и {M} расходных получил».
- **Yangi formatlar:** «№ 1234»; KO-4 da «К-1234» / «Ч-567»; «Варақ N»; «Д-n», «ЎҲ-n», «А-n», «JV-n»; «2027 йил 4
  январь»; «1 234 567=89»; har seriya 1-yanvardan 1 dan.
