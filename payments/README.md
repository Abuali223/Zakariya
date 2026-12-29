# Iqror — To'lov serveri (Click + Uzum)

Ota-ona kabinetdagi **oylik to'lov** hisob-fakturasini Click yoki Uzum orqali
to'laganda, to'lov tizimi shu serverga chaqiruv (callback) yuboradi. Server
imzoni tekshirib, `invoices/<id>` hujjatini **«paid»** qiladi. Admin panelda va
kabinetda darhol «To'landi» ko'rinadi.

> ⚠️ **Pul bilan ishlaydi.** Maxfiy kalitlar faqat shu serverda saqlanadi
> (saytga/gitga tushmaydi). Serverni **HTTPS** orqasida, ishonchli joyda
> ishlating (statik IP yoki domen kerak — to'lov tizimi shu manzilga murojaat qiladi).

## 1. Tayyorgarlik
1. Node.js 18+.
2. Firebase **xizmat hisobi kaliti** → `service-account.json` (shu papkaga). Git'ga qo'ymang.
3. **Merchant kalitlari:** Click va Uzum merchant kabinetlaridan.

## 2. Sozlash
```bash
cd payments
npm ci                                    # package-lock.json dagi aniq versiyalar (serverda — deploy.sh o'zi o'rnatadi)
cp config.example.json config.json
```
`config.json`:
| Maydon | Ma'nosi |
|---|---|
| `serviceAccount` | Firebase xizmat hisobi yo'li |
| `port` | Server porti (masalan 8790) |
| `uzum.serviceId` | Uzum kabinetidagi **xizmat ID** (serviceId) |
| `uzum.login` / `uzum.password` | Uzum callback'lari uchun **Basic-auth** login/parol (kabinetdan) — parol **MAXFIY** |
| `uzum.accountField` | Uzum `params` ichidagi hisob-faktura maydoni nomi (kabinetda belgilaysiz, masalan `invoice`) |
| `uzum.amountUnit` | `tiyin` (default — Uzum so'm×100 yuboradi) yoki `som` |
| `click.serviceId` / `click.merchantId` | (Ixtiyoriy) Click merchant kabinetidan (maxfiy emas) |
| `click.secretKey` | (Ixtiyoriy) Click **maxfiy** kaliti (SECRET_KEY) — imzo tekshiruvi uchun |

## 3. Ishga tushirish
```bash
node index.cjs
# Iqror to'lov serveri tinglayapti :8790  (/click/prepare, /click/complete, /uzum)
```
Doimiy ishlashi uchun `pm2`/`systemd`. Tashqi HTTPS manzil kerak (masalan `nginx` reverse-proxy + domen).

## 4. Click merchant kabinetida URL sozlash
Click **SHOP-API** (Merchant API) uchun ikki manzilni kiriting:
- **Prepare URL:** `https://<domeningiz>/click/prepare`
- **Complete URL:** `https://<domeningiz>/click/complete`

Click ikki bosqichda chaqiradi (Prepare → Complete). Imzo:
`md5(click_trans_id + service_id + SECRET_KEY + merchant_trans_id [+ merchant_prepare_id] + amount + action + sign_time)`.
Bu server imzoni tekshiradi, summani hisob-faktura bilan solishtiradi, ikki marta
to'lashning oldini oladi va faqat to'g'ri to'lovda «paid» qiladi.

### 4.1 ID'siz (erkin) Click to'lovi — o'quvchini aniqlash va «Sabab»
Ota-ona Click'da hisob-faktura raqamisiz to'lasa (`merchant_trans_id` — o'zi yozgan matn, `param2` — sinf, `param3` — telefon), server
o'quvchini quyidagi tartibda qidiradi (`attributeStudent`, `findStudentByPhone`):
1. **ID + kod / faqat kod** (pastda, «Xavfsizlik» — kod qoidalari).
2. **Telefon (+ ism / sinf).** Telefon nomzodlari: o'quvchi kartasidagi ota-ona telefoni (`student_private.parentPhone` /
   `parentPhone2`, oxirgi 9 raqam) **va** shu telefondan oxirgi 730 kunda biriktirilgan (`applied` / `paid`) Click to'lovlari egalari —
   xodim to'lovni bir marta qo'lda biriktirsa, shu telefondan keyingi to'lov (ism mos bo'lsa) o'zi biriktiriladi, kartaga telefon
   yozilmagan bo'lsa ham. Ism `sb/name-match.js` bilan solishtiriladi (admin oynasidagi «Ehtimol shu o'quvchi» bilan bir xil ball:
   kiril / lotin, x↔h, o↔u, qo'sh harf, «-xon»):
   - yozilgan ism telefon egasiga **≥ 75%** mos — biriktiriladi; kuchsiz moslik — o'quvchining **familiyasi** (ota-onaning o'z ismi) yoki
     faqat **ismi** yozilgan bo'lsa, yozilgan sinf raqami zid bo'lmasa. «qizi», «o'g'li», izoh so'zlari va yolg'iz otasining ismi moslik emas;
     boshqa otasining ismi, boshqa familiya yoki to'liq boshqa ism yozilgan bo'lsa — qo'lda (`weakName`);
   - bir telefonli aka-uka: to'liq ism → eng mosi (≥ 75% va ikkinchisidan **≥ 15%** yuqori) → yagona familiya / ism mosligi → sinf (matnda boshqa bolaning ismi yozilmagan bo'lsa);
   - yozilgan ism telefoni mos BO'LMAGAN boshqa o'quvchiga (masalan kartasida telefon yo'q aka-uka) **> 5%** ko'proq mos — biriktirilmaydi;
     kuchsiz moslikda 60% dan boshlab ko'riladi;
   - ism yozilmagan — biriktirilmaydi (bir xil / xato terilgan telefon boshqa oilaniki bo'lishi mumkin).
3. **Kod egasi / faktura ID** (kiril yoki guruhlab yozilgan kod, «IQ-0050__2026-08»).

Topilmasa to'lov «Biriktirilmagan to'lovlar»ga tushadi. `payments.raw` — sabab (shaxsiy ma'lumotsiz): `via` — `nophone` (telefon
yozilmagan), `notfound` (telefon hech bir kartada va biriktirilgan to'lovda yo'q), `ambiguous`, `code_conflict`, `error`; `why` — aniq sabab
(`nophone` / `phone` / `noname` / `name` — ism telefon egasiga mos emas / `other` — ism boshqa o'quvchiga ko'proq mos / `siblings` — aka-ukani
ajratib bo'lmadi / `error`), `cands` — telefoni mos o'quvchilar soni; topilganda `via: 'phone'`, `how` (`name` / `overlap` / `class`) va
`src` (`card` / `history`). Admin panel: «Biriktirilmagan to'lovlar»da **«Sabab»** ustuni (buxgalterdan tashqari), «Biriktirish» oynasida
sabab qatori va telefon bo'yicha takliflar — 📞 kartasida shu telefon bor o'quvchi, 🕘 shu telefondan avval to'lagan o'quvchi, 📵 telefon
hech qayerda yo'q. Eng ko'p sabab — to'lovchi telefoni kartada yo'q: biriktirgandan keyin keyingi to'lovlar o'zi biriktiriladi, doimiy
yechim — telefonni o'quvchi kartasiga yozish. Sinov: `node payments/attr.test.cjs`.

> Server jadvallarni o'qishda sahifalaydi (`server/sb-admin.js`: id tartibida 1000 tadan) — PostgREST `max-rows` (1000) chegarasi
> katta maktabda 1000-dan keyingi o'quvchilarni jim kesib, ularning to'lovlari telefon bo'yicha topilmay qolardi.

> Kaliti `id` bo'lmagan jadval (`student_code_prev` — `code`) `KEY_COL` ro'yxatida: tartib va hujjat id'si shu ustun bo'yicha. Sinov mijozi
> (`_fake-sb.cjs`) jadvalda yo'q ustun bo'yicha o'qishni haqiqiy baza kabi rad etadi.

**Faktura prepare'dan keyin boshqa to'lov bilan yopilgan bo'lsa** (ikki kishi to'lagan, ikki marta bosilgan, kassada to'langan): complete
rad etilmaydi — pul o'quvchining boshqa qarziga, qolgani avansiga o'tadi, qator `applied` (`raw.toBalance`, `raw.note`). `-4` faqat prepare'da
(pul hali yechilmagan) qaytadi.

### 4.2 To'lov kuni (yakunlangan vaqt) va provayder qaytarishi — baza yozadi (F3.1, reliz 28)
Server bu yerda hech narsa yubormaydi: to'lov qatori **tushumga aylangan payt** (Click complete — `applied` / `unmatched`, Uzum confirm —
`confirmed`) `payments."receivedAt"` ga, ilgari tushgan to'lov **provayder qaytargan** (`reversed`, Uzum reverse) yoki qaytarib berilgan
(`refunded`) payt — `"reversedAt"` ga baza triggeri yozadi (bir marta; server yoki sahifa yuborgan qiymat e'tiborsiz). Hisobotlarda kassa
kuni — yakunlangan kun (23:59:50 da prepare, 00:00:10 da complete — ertasi kun), provayder qaytargan to'lov tushgan kunida qoladi va
qaytarilgan kunida o'sha kanalda minus bilan ayiriladi (`app.fin_receipts`: «To'lovlar → Hisobot», kassa kunlik hisoboti, Telegram, RP-09,
Google Sheets). Yangilanishdan oldin qaytarilgan to'lovlar (`reversedAt` bo'sh) — avvalgidek hisobga kirmaydi. Sinov:
`migration/test-fin-dates.sql`, `migration/test-fin-parity.cjs`.

## 5. Saytda to'lov havolasi (config/payments)
Kabinet «Click» tugmasini `config/payments` hujjatidagi ochiq IDlardan tuzadi.
Admin panel orqali yoki qo'lda Firestore'da quyidagini yozing:
```
config/payments = {
  clickServiceId: "<service_id>",
  clickMerchantId: "<merchant_id>",
  uzumUrlTemplate: "https://checkout.uzum.uz/pay?amount={amount}&order={invoice}"   // Uzum tayyor bo'lganda
}
```
`clickServiceId`/`clickMerchantId` — maxfiy EMAS (to'lov havolasida ko'rinadi).
**`secretKey` bu yerga YOZILMAYDI** — u faqat shu serverdagi `config.json` da.

## 6. Uzum Merchant API (asosiy usul) — TO'LIQ
Uzum **5 ta endpoint** ni chaqiradi (server-to-server, har birida **Basic auth**
`login:password`). Server so'rovni tekshirib, `invoices/<id>` ni boshqaradi:

| Endpoint | Vazifa | Natija |
|---|---|---|
| `POST /uzum/check`   | hisob-faktura bor/to'lanmaganini tekshirish | `status:OK` |
| `POST /uzum/create`  | tranzaksiya yaratish (rezerv) | `status:CREATED` |
| `POST /uzum/confirm` | to'lov tasdiqlandi → invoice **«paid»** ★ | `status:CONFIRMED` |
| `POST /uzum/reverse` | qaytarish (refund): shu tranzaksiya summasi fakturadan (ortig'i avansdan) ayiriladi → faktura qarzi tiriladi (**«pending»/«partial»**; bekor qilingan faktura bekorligicha qoladi). Avtomatik to'liq ayirib bo'lmasa (balansga qo'llangan / avans sarflangan) — admin «↩️ Qo'lda qaytarilishi kerak» navbatida | `status:REVERSED` |
| `POST /uzum/status`  | tranzaksiya holati | joriy status |

Xato javobi: `{ serviceId, timestamp, status:"FAILED", errorCode }`. Kodlar:
`10001` auth, `10005` params yetarli emas, `10006` serviceId noto'g'ri,
`10007` allaqachon to'langan, `10008` topilmadi, `99999` summa/tekshiruv xatosi.

**Xavfsizlik:** har chaqiruvda `serviceId` va Basic-auth login/parol tekshiriladi;
summa hisob-faktura bilan solishtiriladi (default **tiyin** = so'm×100); ikki marta
to'lash/tasdiqlash oldi olinadi (idempotent).

### Uzum kabinetida sozlash
1. **Callback (webhook) manzili** sifatida quyidagini kiriting:
   `https://<domeningiz>/pay/uzum` — Uzum unga `/check`, `/create`, `/confirm`,
   `/reverse`, `/status` qo'shib chaqiradi (masalan `https://iqroacademy.uz/pay/uzum/check`).
2. **Basic-auth** login va parolni belgilang → `config.json` dagi `uzum.login`/`uzum.password`.
3. **Hisob (account) parametri** nomini belgilang (masalan `invoice`) →
   `config.json` dagi `uzum.accountField`. Uzum bu maydonda hisob-faktura `id` sini yuboradi.
4. **serviceId** ni `config.json` ga yozing.

> ⚠️ **Summa birligi** (tiyin/so'm) va `params` maydon nomi kabinet sozlamasiga
> bog'liq — jonli rejimga o'tishdan oldin **kichik test to'lov** bilan tekshiring.

Sinov:  `node payments/uzum.test.cjs`  (soxta Supabase ustida to'liq oqim).

## 7. SMS xabarnomalari (Eskiz.uz) — faktura + qarzdorlik eslatmasi

`sms-worker.cjs` **cron** bilan ishlaydigan alohida jarayon. **Qachon, qaysi kunlari, soat nechadan nechagacha va qaysi matn
bilan** ketishini Direktor (va u tayinlagan muharrirlar) admin panelning **«Xabarnomalar»** bo'limida boshqaradi (D3,
`notify_settings` jadvali): har tur alohida yoqiladi/o'chiriladi, «faol» matn (Eskiz tasdiqlagan — shu yuboriladi) va
«qoralama» (moderatsiyaga — hech qachon yuborilmaydi), «🔍 Eskiz shabloniga mosligini tekshirish», SMS jurnali (niqoblangan
raqamlar). Yangi o'rnatishda avtomatik turlar **o'chiq** — yoqilmaguncha hech narsa ketmaydi; birinchi yoqishda undan oldingi
fakturalarga «yangi faktura» xabari yuborilmaydi. Cron — **bitta qator**, `sms-worker.cjs auto` (§7.4). Ikki vazifa:
1. **Yangi faktura:** oxirgi `newLookbackDays` (default 14) kunda yaratilgan,
   to'lanmagan (`amount>0`) fakturalar uchun ota-ona telefoniga bir marta SMS.
2. **Qarzdorlik:** oyning **10-sanasidan keyin** (`reminderDayOfMonth`) to'lanmagan
   fakturalar uchun **haftada 2 marta** (`reminderDays`, default Dushanba+Payshanba) eslatma.

Takror ketmasligi uchun har SMS `sms_log` jadvaliga yoziladi
(id: `<invoiceId>__new` yoki `<invoiceId>__debt__<sana>`). Telefon
`student_private.parentPhone` (bo'lmasa `parentPhone2`) dan olinadi.

**Ota-onani bezovta qilmaslik qoidalari:**
- **Tinch soatlar:** SMS faqat Toshkent vaqti bilan `sendHours` oralig'ida ketadi (standart `[9, 20]` = 09:00–19:59).
  Yangi faktura xabari tunda «band» qilinmaydi — ertalabki birinchi run'da ketadi. **Qarz eslatmasi** esa faqat eslatma
  kunidagi run'larda ketadi (id'da sana bor): qarz cron'ini `sendHours` ICHIGA qo'ying (server UTC bo'lsa 04:00–15:00 UTC).
  `debt` rejimi tinch soatda ishga tushsa — ogohlantirish yozadi va 2 kodi bilan chiqadi; run o'rtasida 20:00 bo'lib qolsa —
  qolgan o'quvchilar keyingi eslatma kunida oladi (log'da soni yoziladi). `"sendHours": false` — cheklovni o'chiradi (tavsiya etilmaydi).
  Qo'lda «Eslatma» ham tinch soatda rad etiladi — u **auth serveri** sozlamasidan (`auth/config.json` → `sms.sendHours`)
  o'qiydi: ikkala faylda bir xil qo'ying.
- **Bir telefonga kuniga bitta avtomatik SMS:** yangi faktura va qarz eslatmasi birga sanaladi (shu kuni qo'lda «Eslatma»
  ketgan raqam ham). Qarz eslatmasi — har o'quvchi uchun BITTA SMS: barcha qarz oylari va jami qarz bilan (qo'lda «Eslatma»
  bilan bir xil matn). Aka-uka bitta telefonda bo'lsa — eslatma kunlarida navbatma-navbat (oxirgi eslatmasi eng eski bola
  birinchi). Yangi faktura xabari keyingi run'larda (`newLookbackDays` ichida) ketadi.
- Qo'lda «Eslatma» tugmasi bu cheklov bilan **bloklanmaydi** (admin qarori), lekin bugun shu raqamga SMS ketgan bo'lsa
  tasdiq oynasida ogohlantiradi.
- Kun va hafta kuni — Toshkent sanasi bo'yicha (server soati UTC bo'lsa ham).

**Qo'lda eslatma** («Moliya» → «Qarzdorlar» → «Eslatma») — cron EMAS, admin tugmasi: auth-server
`/authapi/sms-remind` orqali darhol yuboriladi (o'sha Eskiz sozlamasi; batafsil — `auth/README.md`).
Shu kuni qo'lda eslatma olgan o'quvchiga `sms-worker` avtomatik qarz SMS'ini **yubormaydi** (ota-onaga 2 ta ketmasin).

### 7.1 Sozlash (`config.json` → `sms`)
| Maydon | Ma'nosi |
|---|---|
| `enabled` | `true`/`false` — SMS'ni yoqish/o'chirish |
| `dryRun` | `true` bo'lsa **yubormaydi**, faqat log qiladi (sinov uchun) |
| `eskizEmail` / `eskizPassword` | Eskiz kabinet emaili/paroli — **MAXFIY** (token o'zi yangilanadi) |
| `token` | (Muqobil) Eskiz panelidan olingan tayyor token — email/parol o'rniga |
| `from` | Jo'natuvchi nomi (nickname). Eskiz'da tasdiqlangan bo'lishi shart (test: `4546`) |
| `newLookbackDays` | Yangi faktura xabarlari uchun necha kun orqaga qaraladi (default 14) |
| `reminderDayOfMonth` | Shu sanadan **keyin** qarzdorlik eslatiladi (default 10) |
| `reminderDays` | Hafta kunlari (0=Yak … 6=Shan). Default `[1,4]` = Dush+Pay |
| `sendHours` | SMS yuboriladigan soatlar, Toshkent vaqti `[dan, gacha)`. Default `[9, 20]`; `false` — cheklovsiz |
| `templates.new` / `templates.debt` | SMS matni. O'rinbosarlar: `{name} {month} {amount} {due}` |

> ⚠️ **SMS faqat O'zbekiston raqamlariga** (998XXXXXXXXX) yuboriladi. Ota-ona telefoni chet el raqami bo'lsa (`+7 …`,
> `+48 …` — ma'lumot sifatida to'g'ri), SMS ikkinchi (O'zbekiston) raqamga ketadi; O'zbekiston raqami umuman bo'lmasa —
> o'sha oilaga SMS yuborilmaydi («⚠️ Sifat» → «🌍 Faqat chet el raqami» ro'yxati).

> ⚠️ **Eskiz moderatsiyasi:** Eskiz ixtiyoriy matn yubormaydi — SMS matni
> Eskiz panelida **oldindan tasdiqlangan shablonga** mos bo'lishi kerak.
> `templates.new`/`templates.debt` matnini Eskiz'da tasdiqlang (yoki tasdiqlangan
> matnni shu yerga qo'ying). `from` (nickname) ham tasdiqlangan bo'lsin.
> Eskiz SMS'ni moderator yozgan **naqsh** bilan solishtiradi (`{name}` → `%w` = 1 so'z, `{amount}` → `%d` = 1 son …):
> shuning uchun SMS'da summa `5800000`, oy `10.2026` (bitta «so'z»), ism esa Eskiz'dagi naqshga sig'adigan shaklda
> yoziladi (worker run boshida naqshlarni o'qiydi — `eskiz-template.cjs`). Batafsil — `auth/README.md` «Eskiz SMS shabloni».

### 7.2 Sinov (hech narsa yubormaydi)
```bash
cd payments
sudo $(which node) eskiz-shablon.cjs   # Eskiz'dagi matnlar holati + har SMS turi naqshga mosmi (sababi bilan);
                                       #   «Eslatma»/OTP — /opt/iqror/auth/config.json'dan (sudo — u faqat egasiga o'qilsa)
node sms-worker.cjs --dry            # kimga qanday SMS ketishini ko'rsatadi (matn — Eskiz naqshiga moslangan)
```

### 7.3 Ishga tushirish
```bash
node sms-worker.cjs auto             # TAVSIYA: hammasi «Xabarnomalar» sozlamasidan (sozlamani o'qiy olmasa — hech narsa, kod 3)
node sms-worker.cjs auto --dry       # sinov: kimga qanday SMS ketishini ko'rsatadi, hech narsa yubormaydi
# eski rejimlar (config.json bo'yicha; Sozlamalarga BO'YSUNMAYDI — faqat favqulodda qo'lda):
node sms-worker.cjs                  # ikkalasi (qarzdorlik faqat reminderDays kunlari)
node sms-worker.cjs new              # faqat yangi faktura xabarlari
node sms-worker.cjs debt             # faqat qarzdorlik (kun tekshiruvisiz, majburiy)
```
`auto` rejimida yoqish/o'chirish, hafta kunlari, soatlar (tur bo'yicha yoki umumiy), qarz uchun oyning kuni, yangi faktura uchun
necha kun orqaga va faol matn — `notify_settings`dan; `config.json` → `sms` dan faqat Eskiz ulanishi (`eskizEmail`/`token`,
`from`), `maxRetries`, `maxConsecutiveFailures` olinadi; Sozlamadagi matn bo'sh bo'lsa — `templates.*`, u ham bo'lmasa standart.

### 7.4 CRON — bitta qator (tavsiya)
```bash
bash ~/iqror-repo/payments/install-sms-cron.sh            # o'rnatish / yangilash (IDEMPOTENT)
bash ~/iqror-repo/payments/install-sms-cron.sh --remove   # olib tashlash
```
Skript `iqror-pay` xizmatining kod papkasidan (config.json va node_modules o'sha yerda) va o'sha xizmat foydalanuvchisi nomidan
har 15 daqiqada `flock -n /tmp/iqror-sms.lock node sms-worker.cjs auto` qatorini qo'yadi (log: `/var/log/iqror-sms.log`);
eski `sms-worker.cjs new/debt` qatorlarini izohga oladi (ular Sozlamalarga bo'ysunmaydi). `full-deploy.sh` har deployda cron
holatini ko'rsatadi (✓ / ⚠️ eski / ℹ️ yo'q). Qo'lda o'rnatmoqchi bo'lsangiz — quyidagi eski yo'riqnoma (faqat ma'lumot uchun).

#### Eski usul (ikki qator, config.json bo'yicha)
Avval bir marta: log fayli sizga (cron'ni o'rnatadigan foydalanuvchiga) yoziladigan bo'lsin — aks holda `>> /var/log/…` yozolmay,
cron buyrug'i UMUMAN ishlamaydi; va `node`ning to'liq yo'lini bilib oling (cron'da PATH faqat `/usr/bin:/bin`):
```bash
sudo touch /var/log/iqror-sms.log && sudo chown "$USER": /var/log/iqror-sms.log
command -v node        # masalan /usr/bin/node — pastdagi qatorlarda shu yo'l turishi kerak
```
`crontab -e` (yo'llarni o'zingizniki bilan almashtiring; ustma-ust tushmasin — `flock`):
```
# Yangi faktura xabarlari — har 2 soatda
0 */2 * * *  cd /home/ubuntu/iqror-repo/payments && flock -n /tmp/iqror-sms.lock /usr/bin/node sms-worker.cjs new  >> /var/log/iqror-sms.log 2>&1
# Qarzdorlik eslatmasi — Dush va Pay, 10:20 (10-sanadan keyingilar avtomat filtrlanadi).
#   «new» bilan bir vaqtga to'g'ri kelmasin: 20 daqiqa keyin + `flock -w` (qulf bo'shashini 30 daq kutadi) —
#   `-n` bo'lsa, o'sha paytda «new» ishlab tursa, kunlik qarz eslatmasi jim o'tkazib yuborilardi.
20 10 * * 1,4 cd /home/ubuntu/iqror-repo/payments && flock -w 1800 /tmp/iqror-sms.lock /usr/bin/node sms-worker.cjs debt >> /var/log/iqror-sms.log 2>&1
```
> Run «TO'XTATILDI» bilan tugasa (Eskiz'ga ulanib bo'lmadi yoki ketma-ket 5 ta Eskiz xatosi — `maxConsecutiveFailures`),
> claim qilinmagan xabarlar keyingi cron'da yuboriladi; Eskiz aniq rad etganlari (`rejected:`) `maxRetries` gacha qayta
> urinadi. Noto'g'ri ota-ona telefoni bo'lgan o'quvchi o'tkaziladi (Eskiz xatosi sanalmaydi) — kartada telefonni to'g'rilang.
> `reminderDays` `config.json`da ham bor — cron kuni bilan mos bo'lsin (yoki `debt`
> rejimи kun tekshiruvisiz majburiy ishlaydi, cron kunini o'zi belgilaydi).

### 7.4.1 Telegram (PKG-10) — avval Telegram, keyin SMS
Ota-ona botga ulangan va raqami kartadagi raqam bilan tasdiqlangan bo‘lsa (`auth/README.md` → «Telegram bot»), `auto` rejimi
xabarni AVVAL Telegram orqali yuboradi; ANIQ yetkazilmasa (bot bloklangan, xato) — odatdagi SMS qoidalari bilan SMS. Telegram javobi
noaniq bo'lsa (javob muddati / ulanish uzildi — xabar yetgan bo'lishi mumkin) — SMS ham, qayta urinish ham yo'q (`sms_log` holati `unknown`;
audit 2026-12-15). Bir o'quvchiga kuniga bitta qarz eslatmasi — kanalidan qat'i nazar (kun ichida eng eski qarz oyi to'lansa ham). `sms_log` —
bitta xabar uchun bitta qator (`channel`: `telegram` | `sms`; urinishlar ikki kanal bo‘yicha birga sanaladi). Navbat
(`notify_queue`): «To‘lov qabul qilindi» (Telegram; SMS — faqat «Xabarnomalar»da faol SMS matni bo‘lsa) va sinf e’lonlari
(faqat Telegram). Bot kaliti: shu `config.json`dagi `telegram` bloki yoki `../auth/config.json`dagisi; yo‘q bo‘lsa — faqat SMS.
Telegram matnlari Eskiz shabloniga bog‘liq emas («Xabarnomalar» → «📨 Telegram»; bo‘sh — standart).

### 7.5 Migratsiya
`sms_log` jadvali kerak — u kanonik zanjirda (`migration/run-all.sql` → `sms-log.sql`), `bash deploy.sh` o'zi qo'llaydi.
Migratsiya fayllari ALOHIDA ishga tushirilmaydi (har fayl boshidagi qo'riqchi rad etadi); qo'lda kerak bo'lsa — butun zanjir:
```bash
bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q
```

## 8. Xodimlar davomati — Hikvision yuz terminali (`/hik`)

Xodimlar **keldi-ketdi va tanaffus**ni Hikvision **yuz terminali** qayd qiladi.
Terminal (internetga ulangan) hodisani **to'g'ridan-to'g'ri** shu serverga yuboradi
(ko'prik kompyuter KERAK EMAS) → `/hik/<secret>` → `staff_checkins` jadvaliga yoziladi.
Admin panel → **«Xodimlar davomati»** bo'limi `personId`↔`cameraId` bo'yicha xodimга
bog'lab kelgan/ketgan/tanaffus/ish vaqtini hisoblaydi.

> Yuz orqali tanish — kartaga bog'liq emas: terminalda har bir odamга **shaxs ID**
> (employeeNo) biriktiriladi, yuz tanilganda hodisada aynan shu ID keladi.

### 8.1 Sozlash (`config.json` → `hik`)
| Maydon | Ma'nosi |
|---|---|
| `secret` | URL yo'lidagi **maxfiy kalit**. Terminal `https://<domen>/pay/hik/<secret>` ga yuboradi. Uzun tasodifiy satr qo'ying. Bo'sh/yo'q bo'lsa endpoint **o'chiq** (404) |
| `debug` | `true` bo'lsa har kelgan XOM hodisa logга yoziladi (`journalctl -u iqror-pay`) — birinchi sinovda format moslash uchun. Moslangach `false` qiling |

`config.json` ga qo'shib, serverni qayta ishga tushiring:
```bash
sudo systemctl restart iqror-pay
```

### 8.2 Terminalda sozlash (HTTP Listening / Event → HTTP host)
Hikvision veb-interfeysi → *Configuration → Network → Advanced → HTTP Listening*
(yoki *Event → Basic Event → … → Linkage → Upload to HTTP*):
- **Destination URL:** `https://<domeningiz>/pay/hik/<secret>`
  (masalan `https://iqroacademy.uz/pay/hik/67b6…`)
- **Method:** POST, **Format:** JSON (bo'lsa).

> nginx `/pay/` ni shu serverga uzatadi (Uzum/Click kabi). Terminal **404** olsa —
> nginx'да `location /pay/ { proxy_pass http://127.0.0.1:8790/; }` borligини tekshiring.

### 8.3 Har bir xodim «Kamera ID»si
Admin panel → **Xodimlar** (va **O'qituvchilar**) → har kishiga terminaldagi
**shaxs ID / Employee No** ni «Kamera ID» maydonига yozing. Davomat shu ID orqali
bog'lanadi.

### 8.4 Birinchi sinov
1. Bitta xodim terminalда yuzini ko'rsatsin.
2. Serverда: `sudo journalctl -u iqror-pay -n 50 --no-pager` — `[hik]` XOM hodisани
   ko'ring (`debug:true` bo'lsa). ID/status qaysi maydonda kelganini tekshiring.
3. Admin → **Xodimlar davomati** → o'sha sanа → yozuv chiqishi kerak.
4. Format boshqacha bo'lsa — logни yuboring, parser (`hikParse`/`hikMapStatus`) moslanadi.

### 8.5 Xodimni qurilmaga SAYTDAN qo'shish / o'chirish (2026-12-23)
Admin panel → **Xodimlar** yoki **O'qituvchilar** → **Tahrirlash** → pastdagi **«📷 Face ID qurilmasi»** paneli
(faqat **Direktor** va **HR**): yuz rasmini tanlang yoki kameradan oling → **«Qurilmaga yuborish»**. Xodim ketganda —
**«Qurilmadan o'chirish»** (holati «Chiqib ketgan» qilib saqlanganda sayt o'zi taklif qiladi). Kamera ID bo'sh bo'lsa —
sayt bo'sh raqam beradi va qurilma qabul qilgach kartaga yozadi; qurilmada shu raqamli boshqa odam bo'lsa — uning
ustiga yozilmaydi. Rasm brauzerda ≤180 KB JPEG ga kichraytiriladi, bazada faqat vazifa bajarilguncha turadi.

Bu qism **auth-server**da (`auth/hik-admin.cjs`), sozlamasi **`auth/config.json` → `hik`** (to'lov serverining
`hik.secret`idan alohida). Ikki usuldan **bittasi**:

| Usul | Qachon | `auth/config.json` → `hik` |
|---|---|---|
| **To'g'ridan-to'g'ri** | server qurilmaga yeta oladi (VPN yoki routerda port ochilgan, qurilma HTTPS bo'lsa yaxshi) | `"device": { "url": "http://<qurilma>", "user": "admin", "password": "…" }` |
| **Maktab agenti** | qurilma faqat maktab ichki tarmog'ida (hozirgi holat) | `"agentSecret": "<openssl rand -hex 24>"`, ixtiyoriy `"agentAllowIps": ["<maktab tashqi IP>"]` |

Agent — maktabdagi doim yoqiq kompyuterda (Node.js 18+) ishlaydigan kichik dastur: `hik-agent/README.md`.
U serverga o'zi ulanadi (port ochish shart emas), qurilma paroli o'sha kompyuterda qoladi.
Migratsiya: `migration/hik-enroll.sql` (deploy zanjirida). Sozlagach: `sudo systemctl restart iqror-auth`.
Kameradan olish tugmasi uchun nginx'da `Permissions-Policy: camera=(self)` (`migration/deploy/nginx-security.conf`);
usiz ham **«Rasm tanlash»** ishlaydi (telefonda kamerani o'zi ochadi).

## Xavfsizlik
- `service-account.json`, `click.secretKey`, `uzum.secret`, `hik.secret` — maxfiy. `.gitignore` bor.
- «paid» statusини faqat shu server yozadi (Firestore qoidalari mijozga taqiqlaydi).
- Har bir to'lov `payments` kolleksiyasida jurnalga yoziladi.
- **To'lovchi matnidagi maxfiy kod** (ota-ona Click / Uzum'da yozgan «ID KOD» / «KOD») `payments`ga «[kod]» bo'lib yoziladi:
  `merchant_trans_id`, `payerName`, `payerClass`, `payerPhone`, Uzum `raw` (va `debugClick` / `debugPay` loglari). Biriktirish asl
  matn bilan, Click / Uzum javobi provayderning asl qiymatlari bilan. Kodi almashtirilgan o'quvchining ESKI kodi (`student_code_prev`)
  to'lovda ishlayveradi (farzand ulashda — yo'q). Kod guruhlab (bo'laklar orasida 1–2 ta bo'sh joy / tab / «.» / «,» / «-» / «_» /
  «/» yoki 3 tagacha bo'sh joy belgisi, yangi qator ham: «3FA9 C21B 7D0E», «3FA9_C21B_7D0E», «3FA9, C21B, 7D0E») yoki kiril / «O»
  harfi bilan yozilsa ham yashiriladi; «[kod]» kodga yondosh hex bo'laklarni ham qoplaydi (yaqin nusxa ochiq qolmasin), so'zlar va
  IQ-ID raqami qoladi — pastda (a) da sanalgan har yozilishi, boshqa o'quvchiniki ham (Direktor qaysi ID yozilganini ko'radi):
  «IQ-0042 3FA9 C21B 7D0E» → «IQ-0042 [kod]», «IQ+0043 3FA9 C21B 7D0E» → «IQ+0043 [kod]», «ИҚ-0043 …» → «ИҚ-0043 [kod]». Bunday to'lov
  (odatdagi qoidalar — ID + kod, faqat kod, telefon — o'quvchi topmaganda) matndagi kod(lar)ning YAGONA egasiga biriktiriladi
  (`raw.via = 'code_norm'`, Uzum'da ham — `raw` ichida).
  Quyidagi hollarda kod bo'yicha biriktirilmaydi (kod egasi qoidasi ham, ID + kod / faqat kod qoidalari ham) — to'lov qo'lda
  biriktiriladi: (a) matnda (merchant_trans_id, sinf, telefon; Uzum account) BOSHQA o'quvchining doc id'si yoki IQ-ID'si bor (bazada
  yo'q IQ-raqam ham). IQ-ID deb olinadi: «IQ» + «-» / «_» + raqam matnning istalgan joyida («IQ-0043-KOD», «IQ-0043_KOD»,
  «(IQ-0043)KOD», «5AIQ-0043»); so'z boshidagi (oldida harf yo'q) «IQ» yoki kiril harfli «ИҚ», «ИК», «ІQ», «IҚ», «ІҚ» — raqam bilan
  orasida 3 tagacha boshqa belgi bo'lsa ham («IQ0043KOD», «IQ 0043», «IQ,0043», «IQ(0043)», «IQ'0043», «IQ  -  0043», «ИҚ-0043»).
  IQ-raqam qiymat bo'yicha solishtiriladi: egasining «IQ-0042» ID'si «IQ-42» / «IQ-042» deb yozilsa ham — o'ziniki (boshqa o'quvchi emas).
  Harfga yopishgan va «-» / «_» siz yozilgan ID («AliIQ0043», «5AIQ0043») TANILMAYDI: ism oxiridagi «…iq» («Rafiq 3FA9…»,
  «Sodiq 0043 …») ID deb olinmasin — bunday yozilgan boshqa o'quvchi ID'si bilan kelgan to'lov kod egasiga biriktirilishi mumkin
  (qabul qilingan qoldiq xavf); (b) matnda ikki o'quvchining (joriy yoki eski) kodi bor — aniq «ID KOD» / «KOD» qoidalarida ham;
  (c) telefon (+ ism / sinf) bir o'quvchini, matndagi kod yoki ID boshqasini ko'rsatadi (aka-uka bir telefonda: «Bobur <akasining
  kodi>», «IQ-0050 <kod>» yoki «IQ_0050» + akasining sinfi; ism solishtirilganda kod matndan olib tashlanadi) yoki matnni tekshirib
  bo'lmadi — telefon qoidasi ham ishlamaydi, `raw.via = 'code_conflict'`. Click'da aniq faktura ID («IQ-0050__2026-08») bilan kelgan,
  lekin shu fakturasi yo'q to'lov o'sha o'quvchiga (`raw.via = 'invoice-id'`) faqat (c) bo'lmaganda, matndagi barcha kodlar shu
  o'quvchiniki va matnda boshqa o'quvchi tilga olinmagan bo'lsa biriktiriladi: «IQ-0050__2026-08 <boshqa o'quvchining kodi>» — qo'lda
  (Uzum'da faktura ID — faqat aniq faktura, o'zgarmagan). Kod jadvallarini o'qib bo'lmasa (yoki matnda kalit juda ko'p) — kod
  bo'yicha biriktirilmaydi; telefon (+ ism) va faktura ID qoidalari esa faqat matn maydonlarida (merchant_trans_id, sinf) 12 belgili
  0-9/A-F bo'lak yoki guruh (faqat raqamli eski kod ham — masalan matnga yozilgan telefon) va telefon maydonida harfli shunday bo'lak
  bo'lmasa ishlaydi: telefon maydonidagi raqam (telefonning o'zi) va ism so'zlari to'sqinlik qilmaydi («Sinov Komil» + telefon —
  biriktiriladi, «Sinov Komil <kod>» + telefon — qo'lda). O'qilmagan kalitlarga shakl qoidasi: 12 belgili 0-9/A-F (harfli) bo'lak
  yoki guruh yashiriladi (telefon / sana / summa / sinf / ID, sinfdan keyin bo'sh joy bilan yozilgan telefon / sana / summa —
  «5A 998 90 123 45 67», «5-A 998 …», «5 A 998 …», «A5 998 …» — tegilmaydi). Eski yozuvlar va qoida (SQL tomoni):
  `migration/payer-code-mask.sql`; sinov: `node mask.test.cjs`.
