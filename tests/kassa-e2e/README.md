# «Kassa» brauzer ssenariylari (lokal stend)

Playwright ssenariylari `admin.html` dagi «Kassa» va unga bog‘langan ekranlarni (to‘lovlar, maosh, avans, qaytarish,
«Buxgalteriya», hisobotlar, chop etish) haqiqiy brauzerda bosib chiqadi. Server tomoni — repo zanjiridan noldan
qurilgan lokal baza + PostgREST; ma’lumotlar — sintetik urug‘. Har reliz oldidan ishga tushiriladi
(`docs/moliya/ishga-tushirish.md`, §3.2, 3-qadam).

## Xavfsizlik (majburiy)

* **Faqat lokal.** Stend jonli saytga, Supabase bulutiga, Telegram, Eskiz va to‘lov tizimlariga ulanmaydi. Brauzer
  kontekstida `127.0.0.1` / `localhost` dan boshqa barcha xostlar yopiq (`lib/common.cjs`, `launch()`);
  supabase-js moduli ham repo’dagi `vendor/supabase-js/` dan (stendning o‘zi beradi).
* **`E2E_PGHOST` faqat lokal sinov klasteriga qaraydi.** `stand.sh reset` `E2E_DB` bazasini o‘chirib, qaytadan quradi va
  `anon` / `authenticated` / `service_role` rollarini yaratadi. Baza nomi faqat `fx_*` (boshqa nomni `env.sh` va
  `lib/common.cjs` rad etadi; sinov soati `app.fin_clock` ham faqat shunday nomli bazada ishlaydi).
* **Repo’da sir yo‘q.** JWT siri `bash stand.sh setup` bilan `local/jwt-secret.txt` ga tasodifiy yaratiladi (600).
  `local/`, `local.env`, `*.local.json` git’ga kirmaydi (`.gitignore`). Bu papkaga parol, kalit, token, haqiqiy shaxsning
  e-mail’i yoki telefoni yozilmaydi.
* **Hisoblar paroldan foydalanmaydi.** Ssenariylar seansni o‘zi imzolaydi (`server.cjs` → `session()`) va brauzer
  xotirasiga qo‘yadi. Qo‘lda parol bilan kirish kerak bo‘lsa — ixtiyoriy `local/accounts.local.json`
  (`{ "<email>": { "uid", "salt", "hash", "displayName" } }`, scrypt; git’ga kirmaydi).
* **Ma’lumot faqat sintetik** (`seed/gen-seed.cjs`): «Sinov …» ismlar, `example.org` / `*.test` e-mail’lar, mavjud
  bo‘lmagan `998 00 …` telefonlar, nol identifikatorlar; qaytarish PIN kodi har urug‘da tasodifiy. Jonli baza nusxasi yoki
  haqiqiy maktab summalari ishlatilmaydi — yangi ssenariyda ham shunday.

## Talablar

| Nima | Izoh |
|---|---|
| PostgreSQL 16 (server + `psql`) | Superuser bilan ulanish (lokal sinov klasteri). Ulanish — `local.env` («Sozlamalar»). |
| PostgREST 12.2.x | Statik bajariluvchi fayl → `local/bin/postgrest` (yoki `E2E_POSTGREST_BIN`). Rasmiy relizlardan (GitHub, PostgREST v12.2.3) qo‘lda yuklab olinadi. |
| Node.js 18+ | `stand.sh`, `server.cjs`, urug‘ generatori, ssenariylar. |
| Playwright + Chromium | Global o‘rnatilgan bo‘lsa — o‘sha; bo‘lmasa `local/npm` ga (pastda). |
| supabase-js | Alohida kerak emas: sahifalar repo’dagi `vendor/supabase-js/` nusxasini yuklaydi. `local/supabase-js.bundle.mjs` — faqat eski (esm.sh dan yuklaydigan) sahifani sinash uchun. |

Playwright va to‘plam (bir marta, internet kerak bo‘lgan yagona qadam; stend o‘zi tashqariga chiqmaydi):

```bash
cd tests/kassa-e2e
mkdir -p local/npm && cd local/npm && npm init -y >/dev/null
npm install playwright @supabase/supabase-js@2 esbuild
npx playwright install chromium
echo "export * from '@supabase/supabase-js';" > entry.mjs
npx esbuild entry.mjs --bundle --format=esm --platform=browser --outfile=../supabase-js.bundle.mjs
```

## Sozlamalar (`local.env`)

Standartlar `env.sh` da (`lib/common.cjs` da ham xuddi shu). O‘zgartirish — shu papkada `local.env` (git’ga kirmaydi):

| O‘zgaruvchi | Standart | Ma’nosi |
|---|---|---|
| `E2E_PGHOST` | `/var/run/postgresql` | PostgreSQL soketi papkasi yoki xost (faqat lokal) |
| `E2E_PGPORT` | `5432` | port |
| `E2E_PGUSER` | `postgres` | superuser |
| `E2E_DB` | `fx_e2e` | stend bazasi (faqat `fx_*`) |
| `E2E_PGRST_PORT` | `59182` | PostgREST (127.0.0.1) |
| `E2E_WEB_PORT` | `59183` | sahifalar + `/rest`, `/auth`, `/storage` emulyatsiyasi (127.0.0.1) |
| `E2E_LOCAL` | `./local` | git’ga kirmaydigan holat: sir, `postgrest.conf`, urug‘, id’lar, loglar, natijalar |
| `E2E_POSTGREST_BIN` | `local/bin/postgrest` | PostgREST fayli |
| `E2E_OUT` | `local/out/shots` | skrinshotlar (`run-all.sh` har ishga tushirishda — `local/out/<vaqt>/shots`) |
| `E2E_SUPABASE_BUNDLE` | `local/supabase-js.bundle.mjs` | supabase-js to‘plami |

Namuna (`local.env`):

```bash
E2E_PGHOST=/var/run/postgresql
E2E_PGPORT=5432
E2E_DB=fx_e2e
```

## Ishga tushirish

```bash
cd tests/kassa-e2e
bash stand.sh setup          # bir marta: local/, JWT siri, dasturlar tekshiruvi → «tayyor: …»
bash run-all.sh              # to‘liq to‘plam (42 o‘tish, ≈ 14 daqiqa) — reliz oldidan shu buyruq
```

`run-all.sh` har o‘tishdan oldin stendni noldan quradi (ssenariylar kunlarni yopadi, hujjat o‘tkazadi — holat
qayta ishlatilmaydi), oxirida stendni to‘xtatadi. Natija: `local/out/<vaqt>/summary.txt` (har qator:
`k5.v2: rc=0 | JAMI (v2): 22/22 | fail=0 | direct=0`), har ssenariy chiqishi `local/out/<vaqt>/<teg>.out`, skrinshotlar
`local/out/<vaqt>/shots/`. Oxirgi qator: `NATIJA: 39 ta o'tish — hammasi o'tdi (…)` — aks holda muammoli qatorlar soni
(chiqish kodi ≠ 0). `direct=N` (dev zanjir — moliya rejasi F2.9 detektori, `fin_direct_log`) — ssenariy davomida pul jadvallariga
tizim funksiyasini chetlab (sahifa / REST orqali to‘g‘ridan-to‘g‘ri) yozilgan yozuvlar soni; ssenariylarning o‘z psql urug‘i
kuzatilmaydi. 0 dan katta bo‘lsa — qator muammoli: sahifaning biror amali pul funksiyasini chetlab yozgan (ro‘yxat — o‘sha
bazada `select * from public.fin_direct_log`).

Tanlab ishga tushirish: `bash run-all.sh k5 k3 pay:prod legacy:dev ui` (`kN`, `pay:dev|prod`, `legacy:dev|prod`, `ar`, `sl`, `hw`, `pb`, `f31`, `ui`).
Dizayn bitta — yangi (v2): eski dizayn (v1) egasining qarori bilan 2026-11-24 da olib tashlangan; «k5:v2» kabi eski yozuv ham
qabul qilinadi, «:v1» — rad (qator muammo deb sanaladi).

Bitta ssenariyni qo‘lda (tuzatish paytida):

```bash
bash stand.sh reset dev                  # baza noldan (dev zanjir — kassa moduli bilan) + urug‘ + xizmatlar
node scenarios/e2e-kassa5.cjs            # yagona — yangi dizayn (v2)
bash stand.sh reset prod                 # jonli zanjir (kassasiz) — to‘lov va eski oqimlar uchun
node scenarios/e2e-pay.cjs
bash stand.sh down                       # xizmatlarni to‘xtatish
bash stand.sh psql -c "select app.fin_today()"   # stend bazasiga psql
```

`dev` — `migration/chain.sh --dev` (kassa moduli o‘rnatilgan); `prod` — jonli zanjir: kassa o‘rnatilmagan holatda eski
oqimlar o‘zgarmaganini tekshiradi. 2026-12-14 dan (`ishga-tushirish.md` §3.2) moliya moduli jonli zanjirda ham bor — ikkala rejim bir xil
bazani quradi; `prod` o‘tishlari endi «kassa o‘rnatilgan, ishga tushmagan» holatni (yashirin o‘rnatish, §3.3) tekshiradi.

## Kutilgan natija

Hamma qatorda `rc=0` va `fail=0` (dev zanjir qatorlarida — `direct=0` ham); tekshiruvlar soni — quyidagicha (ssenariyga tekshiruv qo‘shilsa yoki olib tashlansa —
shu jadval ham yangilanadi):

| Teg | Fayl | Nimani tekshiradi | Tekshiruvlar |
|---|---|---|---|
| k1 | `e2e-kassa.cjs` | to‘liq kun sikli: boshlang‘ich qoldiq, sozlamalar, kirim, chiqim so‘rovi → tasdiq → pul berish, naqd o‘quv to‘lovi, bekor qilish, kunni yopish va tekshirish, qayta chop etish | 39 |
| k2 | `e2e-kassa2.cjs` | limit, asos hujjatisiz xarid, 2-ro‘yxat + Direktor, rad etish, ikki bosqichli smena topshirish, navbatdagi to‘lov, kamomad / ortiqcha, qayta ochish | 40 |
| k3 | `e2e-kassa3.cjs` | naqd va karta orqali maosh, ish haqi avansi, qaytarish (Direktor tasdig‘i), xarajat «Buxgalteriya»ga (bank xarajati — F2.1 hujjat oynasi); to‘xtatilgan kassada usul tanlovi; xodimning o‘quv yili to‘lov qaydnomasi (F2.14: order yonidagi tugma va «Qaydnoma» oynasi) | 30 |
| k4 | `e2e-kassa4.cjs` | kunlik hisobot (RP-02), nazorat ro‘yxati (RP-06: eskirgan smena topshirish), dalolatnomalar va «NUSXA», kutilayotgan smena kartasi; «⚙ Sozlamalar»da bankka topshirish (inkassatsiya) kunlari va maydalik, kassirga topshirish kuni eslatmasi (Sh-8 B15) | 38 |
| k5 | `e2e-kassa5.cjs` | o‘zaro hisob (maosh hisobidan farzand to‘lovi), dalolatnoma, bekor qilish | 22 |
| k6 | `e2e-kassa6.cjs` | davr surati va qulfi, maosh berish huquqi | 31 |
| k7 | `e2e-kassa7.cjs` | Buxgalter (2-ro‘yxat): tasdiq, kunni tekshirish (qayta ochilishidan oldin yopgan xodim — yo‘q), chop etish faqat «NUSXA», nazorat ro‘yxati, «Davr»; avans hisoboti ikki bosqichda (F2.6): buxgalter kiritadi — tasdiq kutadi (raqamsiz, xarajatsiz), kirituvchida «Tasdiqlash» yo‘q, Moliya menejeri tasdiqlaydi — o‘tkaziladi, «Buxgalteriya»da xarajat, so‘ng bekor qilish | 35 |
| k8 | `e2e-kassa8.cjs` | onlayn kassa Z-hisoboti bilan solishtirish; kech kirim — NKM smenasi kuniga, Z tuzatilgani nazoratda | 35 |
| k9 | `e2e-kassa9.cjs` | yuridik shaxsga naqd to‘lov: ogohlantirish, Direktor tasdig‘i, chegara; kontragent turini tasdiqlash, ikki marta bosish | 18 |
| k10 | `e2e-kassa10.cjs` | KO-3 jurnali, chop etish, Excel (FD-28) | 17 |
| k11 | `e2e-kassa11.cjs` | RP-08 statiya matritsasi, oylik kassa to‘plami (Excel; E1–E8 — Sh-8: o‘zaro hisob, xodim farzandi, vedomost; F2.15: provodkalar — 1C; ismsiz nusxada ism ustunlari yo‘q) | 19 |
| k12 | `e2e-kassa12.cjs` | eslatmalar (muddati o‘tgan avans), RP-22 KPI | 13 |
| k13 | `e2e-kassa13.cjs` | to‘liq Buxgalter roli: faqat ko‘rish, telefon yo‘q, ismsiz hisobotlar, «Profil»; «To‘lovlar» kassa hisoboti xatosiz (F3.1 — `payments_acc` da yakunlangan / qaytarilgan payt) | 40 |
| k14 | `e2e-kassa14.cjs` | ikki bosqichli smena topshirish («Qabul qildim», «Rad etish», komissiya), yopish / topshirishdan oldin navbat yuborilishi va kassa:stale, «Yuborilmadi» yozuvlari uchun tanlov, sinov kassasi navbatsiz, «Q» blankalari, #kc-ho / #kc-skip, kamomad qarori (javobgar kartasi) | 41 |
| k15 | `e2e-kassa15.cjs` | qaytarish oynasi kaliti (kassa ishga tushgan: usul qulfi, naqd ↔ naqdsiz rad), o‘quvchi avansini naqdsiz qaytarish (F2.11: usul tanlovi, javob yo‘qolganda takror yozilmaydi, tarix), Direktor o‘ziga pul bermasligi (FD-48), «To‘lov» oynasida rad etilgan yozuvni almashtirish, pul maydonlari, to‘xtatilgan kassa usul tanlovi | 33 |
| k16 | `e2e-kassa16.cjs` | T1 (katta kirim qayta so‘raladi; chiqim — 2-ro‘yxat + Direktor), server rad etsa «Tasdiqlash» qayta yoqiladi, ishdan ketgan xodim, asosiy ↔ sinov kassa (sinov kassasida navbat yo‘q) | 31 |
| k17 | `e2e-kassa17.cjs` | FD-28 fayllari: qarzdorlar CSV («Moliya»), «Buxgalteriya» A4 hisoboti, xodimlar davomati oylik hisoboti — Direktorga (davomatda HR’ga ham) ismli; Moliya menejeri, buxgalter va kassirga ismsiz (o‘quvchi ID, xodim maosh ID’si — «Kamera ID»siz xodimning ruhsati ham, «-ismsiz», izoh), qolgan ustunlar qatorma-qator va jamlar bir xil; ekrandagi ro‘yxat ism bilan | 27 |
| k18 | `e2e-kassa18.cjs` | «Kassir» roli (egasi, 2026-11-17): asosiy rol «Kassir» — ochiq kunda kassa kitobi varag‘i (qoralama), kunni yopish, yopilgan kunning yakuniy kunlik hisoboti va kassa kitobi varag‘i («NUSXA»); Direktor: rol tanlovida yangi «Kassir» / «G‘aznachi» yozuvlari, «G‘aznachi» lavozimli kartaga bog‘langan yangi xodimga «Kassir» oldindan tanlanadi (kirim, chiqim so‘rovi, pul berish — k1; ochiq kun hisoboti — k4) | 10 |
| k19 | `e2e-kassa19.cjs` | F2.1 «Buxgalteriya» xarajatlari reyestri: Moliya menejeri bank hujjati (yangi kontragent shu oynadan, hujjat №, ilova, ikki statiya qatori, jami), statiyalar usulga qarab, takror to‘lov ogohlantirishi, «Hujjat», «Bekor» (sabab), «Tuzatish» (eski hujjat bekor — yangisi yoziladi), eski yozuvni tuzatish va bekor qilish, oylik maosh hisobi qatori; telefon (390 px); buxgalter — faqat ko‘radi | 22 |
| k20 | `e2e-kassa20.cjs` | F2.2 kontragentlar va RP-10: «🏢 Kontragentlar» ro‘yxati (qidiruv, tur va holat filtri), yangi karta (STIR, hisob raqami, MFO, bank, shartnoma) — oynaning o‘z tekshiruvlari, shu STIR ogohlantirishi, bir vaqtda tahrirlash (karta yangi ma’lumot bilan qayta ochiladi), eski noto‘g‘ri STIR’li karta; ko‘chirma (KO-2 + bank hujjati, jamlar, yig‘ma sof), chop etish, Excel; jismoniy shaxs ko‘chirmasi — Moliya menejeriga ismsiz fayl, Direktorga to‘liq; buxgalter kartani yuritadi (turini tasdiqlaydi); telefon (390 px) | 26 |
| k21 | `e2e-kassa21.cjs` | F2.13 qayta tasnif dalolatnomasi (QT): yopilgan kundagi ikki statiyali «Xarajat» KO-2 — buxgalter KO-3 jurnalidan «QT» → tuzatish oynasi (o‘zgarishsiz / sababsiz — yuborilmaydi) → 1-qator statiyasi, oluvchi va asos bilan so‘rov; Direktor — ogohlantirish, «QT (1)», «Tasdiqlash» bo‘limidagi QT jadvali, ro‘yxatdan tasdiq; «Buxgalteriya» qatori va statiya matritsasi tuzatilgan, asl order o‘zgarmagan; dalolatnoma bosmasi (QT-1, tuzatish yozuvi, imzolar); KO-3 da «QT-1» belgisi; ikkinchi so‘rov — hujjat oynasidan sabab bilan rad; kassirda «QT» yo‘q; telefon (390 px) | 20 |
| k22 | `e2e-kassa22.cjs` | F2.8 komissiya inventarizatsiyasi (INV-16) va oy oxiri ro‘yxati: kassir «Smena topshirish» → «Moddiy javobgar shaxs almashadi» (komissiya bloki va lavozimlar taklifi; komissiyasiz va blanka raqamisiz — rad; bazada belgi, «Q» blankalari); ikkinchi kassir qabul qiladi — INV-16 dalolatnomasi (sarlavha, sabab, tilxat, blankalar, rahbar qarori); kunni yopish — «Oylik / Yillik komissiya inventarizatsiyasi» (oldindan belgilanmagan), komissiya uch kishi, blankalar; INV-16 va KO-4 bosmasi; kunlar ro‘yxatida «INV-16» belgisi; Direktor «Davr» → «Oy oxiri ro‘yxati» — joriy oy (oldindan ko‘rish), o‘tgan oy — «Oy oxiri surati va davrni yopish» (bazada surat va qulf); moliya menejeri — telefon (390 px), yopish tugmasi yo‘q; F2.8 2-qism (reliz 19): Direktor «To‘lovlar» — joriy oy ochiq, yopilgan o‘tgan oy — 🔒 izoh, faktura yaratish / qayta hisoblash / tozalash o‘chiq | 15 |
| k23 | `e2e-kassa23.cjs` | F2.12 patta QR va kassa kitobi: kassir — kirim orderi bosmasida pattada QR rasm va «To‘lovni tekshirish» yozuvi (orderning o‘zida rasm yo‘q); mehmon (tizimga kirmagan, telefon 390 px) — `verify.html?k=…`: haqiqiy order (tashkilot, raqam, sana, summa, holat; to‘lovchi va asos yo‘q), ruscha, noto‘g‘ri / noma‘lum kod, bekor qilingan order (sana bilan); Direktor — «Kitob» oynasi (kunlar, varaqlar, orderlar, «to‘liq emas» sabablari), muqova va guvohnoma bosmasi («QORALAMA»), kun yopilgach varaqlar soni | 10 |
| k24 | `e2e-kassa24.cjs` | F2.7 faktura tarkibi: Direktor — «To‘lovlar» → «Hisob-fakturalar yaratish» (joriy oy, eski qoidalar): xodim farzandi 50 %, olimpiada granti oy o‘rtasida kelgan (izohda ish kunlari ulushi, yalpi = narx × ulush, summa 0), kontrakt + tavsiya bonusi (jurnal), o‘tgan oy davomatidagi «Bemor» kunlari, chegirmasiz; sahifa har fakturaga yalpi va tarkibni yuborgan (so‘rov tanasi) va baza aynan shuni saqlagan, summa = yalpi − Σ qismlar; qator izohida tarkib; toifa o‘zgargach «↻ Qayta hisoblash» — `reprice_invoice` meta da tarkib, o‘zgarmagan fakturalar qayta yozilmagan | 13 |
| k25 | `e2e-kassa25.cjs` | F2.5 RP-09 statiya matritsasi: tayyorgarlik — kassa ishga tushiriladi, ikki statiyali «Xarajat» KO-2, bank xarajati, tasdiqlangan vedomost (o‘qituvchi, Kassir, Qorovul, «HR menejer») va «Maosh» qatori; kassir — server rad etadi, tugma yo‘q; Direktor — «Buxgalteriya» → «📊 RP-09 matritsa»: o‘quv yili jamlari server javobi bilan bir xil, nazorat belgilari (Jami = Σ hujjatlar, kassa orderlari), ko‘rinish «Hisoblangan maosh» (EX-01 / EX-02 / EX-03) va «Naqd», maosh taqsimoti («mos», lavozimlar statiyasi), nazorat jadvali, XLSX (4 varaq, jamlar), kalendar yili; Moliya menejeri va buxgalter — oyna ochiladi; telefon (390 px) — gorizontal siljish yo‘q | 15 |
| k26 | `e2e-kassa26.cjs` | F2.6 avans hisoboti to‘liq: kassir — «Hisobdorga avans»da maqsad (statiya) tanlanadi, so‘rov suratida maqsad; buxgalter — «Avans hisoboti»: hisobdor tanlanganda yopilmagan avans va maqsadi, birinchi qator statiyasi taklifi, qoldiqdan katta summa — ortiqcha sarf ogohlantirishi, «Tasdiqqa yuborish» (qatorlar 4230 / 6970 bo‘lingan), kirituvchida «Tasdiqlash» yo‘q, RP-07 ro‘yxatida «tasdiq kutmoqda»; Direktor — «Tasdiqlash»: o‘tkaziladi, qarzimiz 30 000, AO-1 bosmasida ortiqcha sarf qatori, nazorat ro‘yxatida «Hisobdorlarga qarzimiz»; kassir — «Ortiqcha sarfni qoplash» (qarz ko‘rinadi, summa to‘ldiriladi; qarzdan katta — rad, oyna ochiq qoladi), tasdiq va pul berish — qarz 0; Moliya menejeri — RP-07 kartochkasi (yopilmagan avans maqsadi bilan, hujjatlar 4230 / 6970 ta’siri), chop etish; telefon (390 px) | 21 |
| k27 | `e2e-kassa27.cjs` | F2.6 2-qism (reliz 25) — cheklar surati va hisobot muddati: Moliya menejeri — «Avans hisoboti»da «Cheklar surati» (PNG va PDF; matn fayli — rad, ro‘yxatga qo‘shilmaydi), «Tasdiqqa yuborish» — fayllar yopiq «receipts» saqlash joyiga yuklanadi va hujjatga biriktiriladi (bazada asl nomi va kim yuklagani); Direktor — so‘rovlar jadvalida «📎 2», fayllar oynasi, «Ochish» (imzolangan havola, yangi oynada rasm), keyin qo‘shish (3 ta), «Tasdiqlash» bo‘limida ham «📎 3», tasdiq oynasida «Cheklar surati: 3 ta», dalolatnomalar ro‘yxatida «📎 3»; kassir — tugma yo‘q, REST ro‘yxati va imzolangan havola rad; «⚙ Sozlamalar» — muddat (standart 3; 31 — rad) → 2, bloklash (bazada); server soati +5 kun — kassir «Hisobdorga avans» rad (muddati o‘tgan avans), RP-07 — muddat 2 ish kuni, «muddati o‘tgan»; telefon (390 px) — fayllar oynasi | 21 |
| k28 | `e2e-kassa28.cjs` | F2.9 «Huquqlar II» (reliz 26): Direktor — to‘lov tarixida qo‘llanmagan yozuvga «🚫 Bekor» (server funksiyasi, kim — server), «↩️ Qo‘lda qaytarilishi kerak» → «✓ Bajarildi» (kim — uid), «🔍 Moliya tekshiruvi» → «🔧 Qo‘llash» (kanal `fix`, naqd emas); g‘aznachi — fakturani bekor qilish tugmasi yo‘q, bazada moliya huquqi yo‘q; marketing — xarajat yig‘ma funksiyadan (`expenses` so‘ralmaydi); «⚙ Sozlamalar» — detektor bloki: 7 kun to‘lmaguncha yopish belgisi o‘chiq (sanasi bilan), 7 kun toza — «Yopish mumkin», yopish (tasdiq oynasi) → nazorat ro‘yxatida «yopilgan», qulf ostida «Bekor» ishlaydi, to‘g‘ridan-to‘g‘ri yozuv — rad (`fin:direct`); ochish (orqaga qaytarish); yozuv bo‘lsa — ro‘yxat (nima, qayerda, manba, kim), belgi o‘chiq, nazoratda «diqqat»; telefon 390 px; oxirida detektor jurnali bo‘sh | 22 |
| k29 | `e2e-kassa29.cjs` | F2.3 (reliz 27) — noyabr–yanvar eski xarajatlari statiyasi: kassir — «🏷 Statiya tasnifi» tugmasi yo‘q, server funksiyasi rad; buxgalter — oyna (oy tugmalari tasdiqlangan / jami bilan, oy yig‘masi, «qisman: N tadan M tasi tasdiqlangan»), statiyani o‘zgartirish, «Boshqa» izohsiz — rad xabari, izoh bilan — «✓ tasdiqlangan», statiyasiz yozuvlarga «Hammasini belgilash» → bitta statiya → «Saqlash», «Imzolash» (tasdiq oynasi) → «imzolangan — kim» (bazada imzo); dekabr tugmasi; Moliya menejeri statiyani o‘zgartirsa — «imzo eskirgan»; RP-09 — tasdiqlangan yozuvda «≈» yo‘q, «Eski xarajatlar statiyasi» qatori; telefon (390 px) — gorizontal siljish yo‘q; sahifa xatolari yo‘q, detektor jurnali bo‘sh | 16 |
| k30 | `e2e-kassa30.cjs` | Direktor tekshiruvi (2026-11-30) va to‘lov muddati — shu oyning 10-sanasi: brauzer soati 20- va 5-sanaga qo‘yiladi — «Moliya» qarzdorlari soni bazadagi qoida bilan bir xil, KPI nomlari, «O‘quvchilar» belgisi («Qarz» / «To‘lanmagan · muddat 10.MM») va filtrlar, bosh sahifa «Qarzdorlik» (muddati kelmagan qism alohida); menyuda «Baholar» yo‘q, joriy chorak («Xarakteristika»da); sarlavhada ism; bosh sahifada tasdiq soni bir joyda; «Foydalanuvchilar» kartasi (satrlar yig‘indisi = jami), yopishqoq amallar ustuni, «➕ Lavozim» katakchalari; avtobus (23502 yo‘q); Xarakteristika sinfi; Sinflar «Til»; xodim formasida maosh ajratgich bilan; sinf tanlanmaganda «Davomat» (maktab bo‘yicha: sinov kunida «Kiritilmagan» → saqlangach «Kiritilgan ✓», sinfni bosish), «Imtihon jadvali» (yaqin 14 kun), «Uy vazifalari» (oxirgi 14 kun bajarilishi); davomat «saqlanmagan» belgisi; monitoring → «Tasdiqlash»; xabarnomalar (o‘chiq tur xira); RP-09 keng oyna; yangilik sanasi va «*»; telefon — ma’lumotnoma oynasi; vaqtincha 130 sintetik o‘quvchi bilan «O‘quvchilar» va «To‘lovlar» sahifalashi, telefon kartochkasida bo‘sh kataklar yo‘q; sahifa xatolari yo‘q | 37 |
| kh | `e2e-kassa-hisobot.cjs` | kassir hisobotlari (reliz 61; egasi, 2026-12-18): kassir kunni yopadi → «✅ Kun yopildi — hisobotlar tayyor (KK.OO.YYYY)» oynasi (kun yakuni, KO-4 / RP-02 / Excel, Direktorga Telegram qatori); RP-02 — lotinda, yakuniy; kun Excel’i — ismsiz (FD-28; `XLSX.writeFile` ushlanadi); KO-4 — asl nusxa; «📄 Kunlik hisobot» — istalgan kun (kassa kuni yo‘q kun — xabar); «📅 Oylik hisobot» (RP-23) — sukut oyi, jamlar, kunlar, ogohlantirish, chop etish lotinda («QORALAMA»), Excel ismsiz; Moliya menejeri — ismsiz, Direktor — ismli Excel; telefon (390 px). Server relizi 61 dan past bo‘lsa — o‘tkazib yuboriladi (JAMI 0/0) | 19 |
| vd | `e2e-vedomost.cjs` | oylik vedomosti tartibi (egasi, 2026-12-24; reliz 66): HR ma’lumotni yuboradi → kassir hisoblaydi va tayyorlaydi → Moliya menejeri tasdiqlaydi (yoki izoh bilan qaytaradi) → Direktor tizimda tasdiqlaydi → shundan keyingina kassir tarqatadi; har rolda ortiqcha tugma yo‘q, baza ham rad etadi (tasdiqsiz to‘lov, begona bosqich, o‘zini tasdiqlash); vedomost qog‘ozi, «Hujjatlar» bo‘limi (ko‘rish, qayta chop etish; 390 / 1024 / 1440 px), 3 kun / 3 ish kunidan keyin «NUSXA»; buxgalter va HR ko‘rinishi; tarix — kim, qachon | 32 |
| kt | `e2e-karta.cjs` | maoshning karta va naqd qismi (egasi, 2026-12-26; reliz 72): xodim formasida «Kartaga» → vedomostda ikki ustun → Direktordan keyin karta qismi ro‘yxat bilan (kassasiz), naqd qismi 500 so‘mga karrali KO-2 bilan; telefon (390) | 21 |
| op | `e2e-boshlangich.cjs` | «Bosh kitob» → «Boshlang‘ich qoldiq» varag‘i (2026-12-29): surat yo‘q holati; buxgalter suratdan tuzadi, nazorat raqamlari va qatorlarni kiritadi, tasdiqlay olmaydi; Moliya menejeri faqat ko‘radi; Direktor tasdiqlaydi (bosh kitobda yozuv, 0000 = 0) va sabab bilan bekor qiladi; saqlanmagan o‘zgarish ogohlantirishi; telefon (390) | 18 |
| ba | `e2e-amallar.cjs` | bazadagi «bitta amal» funksiyalari sahifadan (2026-12-29, reliz 79): davomat — ekran ochiq turganda boshqa xodim belgilagan boshqa kun yo‘qolmaydi, bitta so‘rov; narxlar birga; sinf rahbari almashishi; vaqti shubhali skanlar — Direktor qabul / rad qiladi, HR faqat ko‘radi; Moliya, Buxgalteriya, Arxiv butun faktura / to‘lov jadvalini o‘qimaydi; qaytgan to‘lov eslatmasi; o‘chirishda qarz summasi; «O‘chirilganlar» — ko‘rish | 18 |
| oq | `e2e-oila.cjs` | egasining ikki qarori (2026-12-29): telefoni kartaga mos kelmagan ota-ona kabinetda kod kiritadi — sinf rahbari panelda tasdiqlaydi / rad etadi, ota-ona natijani ko‘radi, rahbarsiz sinf — Direktor, telefoni mos hisob — darhol; avans faqat aka-ukaga: begona bola uchun sabab va yo‘l, Direktorga — «Moliya menejeri ko‘chiradi», izoh majburiy, tarixda kim va nega | 18 |
| hj | `e2e-hujjat.cjs` | bolaning JSHSHIR, metrika va sog‘liq izohi (2026-12-29): qabulxona faqat kiritadi — «kiritilgan ✓», boshqa maydonni saqlash ularni o‘chirmaydi, almashtirish, yangi o‘quvchi; ma’lumotnoma va profilda chiziq; O‘IBDO‘ — belgi; hamshira — sog‘liq kartasida qiymat; Direktor — avvalgidek. `ESKI=1` — yangilanishdan oldin ochilgan sahifa bilan | 17 |
| pdf | `e2e-pdf.cjs` | hisobot va ro‘yxatlarni PDF qilib yuklash (egasi, 2026-12-24; reliz 68): har bir Excel / CSV tugmasi yonidagi «⬇ PDF» bosiladi, fayl tekshiriladi (%PDF, nomi, matni, kirill yo‘q); FD-28 — Direktorda ismli, buxgalter va Moliya menejerida ismsiz; kassirda KO-3 da Excel ham, PDF ham yo‘q; 390 px telefon ko‘rinishi | dev 59 |
| pay | `e2e-pay.cjs` | kassirning qo‘lda to‘lovi (onlayn va oflayn navbat) | dev 12, prod 12 |
| legacy | `e2e-legacy.cjs` | kassa ishga tushmagan / o‘rnatilmagan holatda eski oqimlar (kassa moduli bor bo‘lsa xarajat — F2.1 hujjat oynasi, naqd — orderisiz); qaytarish oynasi (oddiy yo‘l): javob yo‘qolgach o‘zgartirilgan qayta yuborish rad | dev 16, prod 16 |
| ar | `e2e-arxiv.cjs` | o‘quvchilar arxivi (egasi, 2026-11-18): chiqarilgan / bitirgan o‘quvchi faol sondan chiqadi (jami, sinf kartasi, bosh sahifa, kassir ro‘yxati), qidiruvda arxivga havola, kelajak sana bilan chiqarish, «🗄 Arxiv» va filtrlar, 📨 ma’lumotnoma (QR, telefon / to‘lovsiz), 🎓 bitiruv, uy vazifasi (ro‘yxat — topshirish sanasida o‘qiganlar, chiqqan — «Chiqdi» belgisi bilan) va monitoring jurnallari, menyuda «Baholar» yo‘q, ↩️ qaytarish, qabulxona ⏹️, uning ma’lumotnomasi (davomat — student_certificate; baholar yo‘q), O‘IBDO‘ menyusida Arxiv, kassir qidiruvi; qabulxona ichki ma’lumotnomasi (oyna va «🖨 Ichki hisobot») — davomat, xarakteristika yig‘madan, uy vazifalari va oylik xulosa «ko‘rsatilmaydi» | 31 |
| sl | `e2e-sales.cjs` | «Sotuvchi» roli (egasi, 2026-11-19): menyuda yagona «Ota-onalar bilan aloqa» bo‘limi, faol oilalar (arxivdagisiz) niqoblangan raqam bilan, «📞 Raqamni ko‘rsatish» → tel: havolasi va jurnal yozuvi, hisoblagich, ota-ona ismi bo‘yicha qidiruv; 🔍 qidiruv, to‘lov navbati, tahrir / eksport tugmasi yo‘q; kirishda konsol xatosi va RLS rad etgan so‘rov yo‘q; REST (sotuvchi seansi): o‘quvchi, shaxsiy karta, faktura — bo‘sh, jurnal va Direktor jurnali — rad, o‘zini Direktor qila olmaydi; Direktor: bo‘lim «O‘quvchilar» guruhida, «Sotuvchilar jurnali», «Foydalanuvchilar»dagi rol tanlovi, «Tahrirlash» oynasida sotuvchi ism-familiyasini o‘zgartirish (rol va holat o‘zgarmaydi) | 15 |
| hw | `e2e-uyvazifa.cjs` | uy vazifasi bajarilishi (egasi, 2026-11-30: maktabda baho qo‘yilmaydi, ball — faqat monitoringda): o‘qituvchi — menyuda «Baholar» yo‘q, faqat o‘z sinflari, «Sinflaringiz — oxirgi 14 kun», vazifa qo‘shish (fan — o‘ziga biriktirilgani, sana — bugun; bazada muallif), «Belgilash» (ro‘yxat — topshirish sanasida o‘qiyotganlar, muzlatilgan yo‘q; «✓ Hammasi bajardi», «Bajarmadi», qayta bosish — bekor), saqlash (kalit / sinf / kim — server, kartadagi son), shu orada boshqa xodim o‘zgartirgan belgi ustiga yozilmaydi, Direktor vazifasida «O‘chir» yo‘q, o‘zinikini o‘chiradi; Direktor — maktab bo‘yicha umumiy ko‘rinish (vazifalar, belgilangan / kutilgan, bajardi / bajarmadi, foiz, «Vazifa yo‘q»), sinfni bosish, bosh sahifa «O‘rtacha ball» → «Monitoring», 📄 ma’lumotnomada «Uy vazifalari (bajarilishi)»; ota-ona kabineti — «Baholar» yo‘q, vazifa holati (✓ Bajardi / Tekshirilmagan), «Bajarilish» foizi, sana KK.OO.YYYY; sahifa xatolari yo‘q | 19 |
| pb | `e2e-biriktirish.cjs` | biriktirilmagan to‘lov sababi va telefon takliflari (egasi, 2026-12-03: «Nega to‘lovlar birikmayabdi?»; server biriktirish mantiqi — `payments/attr.test.cjs`): Direktor — «Biriktirilmagan to‘lovlar» jadvalida «Sabab» ustuni (ism yozilmagan, ism mos emas, telefon kartalarda yo‘q, aka-uka, boshqa o‘quvchiga mos, faktura topilmadi; eski qator «—»), batafsil izoh (title) va jadval ustidagi izoh; Moliya menejeri — «Biriktirish» oynasida sabab qatori, to‘lovchi qatorida ortiqcha «·» yo‘q, kartasida shu telefon bor o‘quvchi (📞) — bir bosishda biriktirish (bazada applied + o‘quvchi, ro‘yxatdan chiqadi), shu telefondan avval biriktirilgan to‘lov egasi (🕘), telefon hozir hech qayerda yo‘q — 📵 izoh (sabab o‘zi shu bo‘lsa — takrorlanmaydi), ism taklifi telefon belgisi bilan (takrorlanmaydi), qidiruv — student_phones va payments (ilike); telefon (390 px) — gorizontal siljish yo‘q; Buxgalter — ustun va izoh yo‘q; sahifa xatolari yo‘q | 18 |
| f31 | `e2e-f31.cjs` | moliya rejasi F3.1 — yakunlangan sana va sanali qaytarish (vaqtni baza triggeri yozadi; urug‘: kecha 23:59:50 da boshlanib bugun 00:00:10 da yakunlangan Click, kecha tushib bugun qaytarilgan Uzum, bugungi kassa): Direktor — «To‘lovlar → Hisobot» kecha / bugun / ikki kun (Click — yakunlangan kuni; Uzum — tushgan kunida +, qaytarilgan kunida «qaytarilgan 1 ta, −X» va sof summa; «Jami tushgan» — soni faqat tushganlar, «provayder qaytargani ayirilgan»; raqamlar stend urug‘iga nisbatan), so‘rovlar yakunlangan / qaytarilgan payt bo‘yicha ham; Buxgalter (`payments_acc`) — xuddi shu raqamlar, xatosiz; kassir — kunlik hisobot kanallari («shu kuni provayder qaytargan», «Summa — sof»); telefon (390 px) — gorizontal siljish yo‘q; sahifa xatolari yo‘q | 16 |
| ui | `e2e-ui.cjs` | yagona dizayn (egasi, 2026-11-24): qurilmada eski tanlov (`iqror_ui = 'v1'`) va manzilda `?ui=v1` bo‘lsa ham yangi dizayn ochiladi, eski tanlov o‘chiriladi; kompyuterda ikonali panel, telefonda pastki menyu; Direktor bosh sahifasi yangi (klassik bloklar yo‘q); «Profil»da dizayn almashtirgichi yo‘q; sahifa xatolari yo‘q — 5 rol × 1440 / 390 | 42 |

Jami: 42 o‘tish, 1005 tekshiruv (kassa 757, oylik vedomosti 32, kassir hisobotlari 19, to‘lov 24, eski oqimlar 32, arxiv 31, sotuvchi 15, uy vazifasi 19, to‘lov biriktirish 18, F3.1 sanalar 16, yagona dizayn 42).

**Holat (2026-12-24, reliz 66 — oylik vedomosti tartibi, «Hujjatlar»).** Oxirgi to‘liq o‘tish — 2026-12-24: 42 o‘tish, 1005 tekshiruv — hammasi o‘tdi. To‘liq o‘tishda `k15`, `k19` va `legacy` ssenariylarining kutish joylari eskirgan edi (mahsulot kodi emas) — tuzatilib, qayta o‘tkazildi. Kod — `SESSIYA-ISHLARI.md` §149: yangi `vd`; maosh beradigan ssenariylar (`k3`, `k5`, `k7`, `k13`, `k18` va b.) yangi tartibga moslangan: vedomostni kassir tayyorlaydi, Moliya menejeri maosh bermaydi.

**Oldingi holat (2026-12-21, reliz 62 — «Q» blankalari, maktab nomi).** Oxirgi to‘liq o‘tish — 2026-12-21: 41 o‘tish, 972 tekshiruv — hammasi o‘tdi, barcha dev qatorlarda `direct=0`. Kod — `SESSIYA-ISHLARI.md` §144: `k14` va `k22` da server ishlamagan paytdagi zaxira blankalar belgisi lotin «Q» («Q» blankalari, «Q-0012, Q-0013»; tekshiruvlar soni o‘zgarmadi). Reliz 61 (§143): yangi `kh` (`e2e-kassa-hisobot.cjs`, 19) — kun yopilgach «hisobotlar tayyor» oynasi, RP-02 va RP-23 lotinda; kunni sahifadan yopadigan `k1`, `k2`, `k4`, `k8`, `k14`, `k18`, `k22` yangi oynaga moslangan (`E.closeDone`).

**Oldingi holat (2026-12-20, reliz 60 — lotin chop etish va o‘quv yili).** Oxirgi to‘liq o‘tish — 2026-12-20: 40 o‘tish, 953 tekshiruv — hammasi o‘tdi, barcha dev qatorlarda `direct=0` (`k25` sarlavha tasdig‘i harf katta-kichikligi tufayli bir marta yiqildi — tuzatilib `k25` 15/15 va `k6` 31/31 qayta o‘tdi). Kod — `SESSIYA-ISHLARI.md` §142: chop etiladigan har hujjat faqat o‘zbek lotinida (kirill tasdiqlari lotinga o‘tkazildi va har chop etishda kirill yo‘qligi tekshiriladi); `k25` — RP-09 o‘quv yili rejimida «O‘quv yili jami» va «Yozgi ta’til jami» ustunlari (16 ustun); `k6` — davr surati turi (31.12 — «Moliyaviy yil yakuni», 30.06 — «O‘quv yili yakuni»). Eski oqimlar 32 tekshiruv (avvalgi o‘zgarish; jami 952 → 953).

**Oldingi holat (2026-12-04, F3.1 — yakunlangan sana va sanali qaytarish).** Oxirgi to‘liq o‘tish — 2026-12-04: 40 o‘tish, 952 tekshiruv — hammasi o‘tdi, barcha dev qatorlarda `direct=0`. Kod — moliya rejasi F3.1 (`SESSIYA-ISHLARI.md` §107; modul relizi 28): yangi `f31` (`e2e-f31.cjs`, 16), `k13` +1 (buxgalterning kassa hisoboti xatosiz — `payments_acc` da yakunlangan / qaytarilgan payt ustunlari); versiya tekshiruvi (`k6`) — sahifa va baza relizi 28. Oldingi holat (2026-12-03): `pb` qo‘shilgan, `k4` / `k17` sanaga bog‘liqligi tuzatilgan.

**Oldingi holat (2026-11-30, uy vazifasi).** Oxirgi to‘liq o‘tish — 2026-11-30: 38 o‘tish, 917 tekshiruv — hammasi o‘tdi, barcha dev qatorlarda `direct=0`. Kod — «Baholar» bo‘limi o‘rniga uy vazifasi bajarilishi (egasi: maktabda baho qo‘yilmaydi, ball — faqat monitoringda; `SESSIYA-ISHLARI.md` §105; modul relizi o‘zgarmagan — 27): yangi `hw` (`e2e-uyvazifa.cjs`, 19 tekshiruv — o‘qituvchi, Direktor va ota-ona kabineti); `k30` — chorak tanlovi «Xarakteristika»da, uy vazifalari umumiy ko‘rinishi, menyuda «Baholar» yo‘q (37); `ar` — uy vazifasi ro‘yxatida chiqqan o‘quvchi «Chiqdi» belgisi bilan, ma’lumotnomalarda baholar yo‘q (31). Belgilashni saqlash mantiqidagi kichik tuzatishdan keyin `hw` yakuniy kodda qayta o‘tkazildi (19/19).

**Oldingi holat (2026-11-30, to‘lov muddati).** Oxirgi to‘liq o‘tish — 2026-11-30: 37 o‘tish, 896 tekshiruv — hammasi o‘tdi, barcha dev qatorlarda `direct=0`. Kod — to‘lov muddati (har oy fakturasi shu oyning 10-sanasigacha, 11-sanadan qarz) va Direktor tekshiruvi topilmalari (`SESSIYA-ISHLARI.md` §104; modul relizi o‘zgarmagan — 27): yangi `k30` (36 tekshiruv — brauzer soati 5- va 20-sanaga qo‘yiladi: qarzdorlar soni bazadagi qoida bilan bir xil; sinf tanlanmagandagi davomat / imtihon / baho umumiy ko‘rinishi; keng oyna; xabarnomalar; maosh maydoni; vaqtincha 130 sintetik o‘quvchi bilan sahifalash va telefon kartochkasi); `k17` moslandi (ma’lumotnoma bo‘limi «Oydagi ruxsat», A4 sarlavhasi «Qarzdorlar / To‘lanmaganlar»). Shu kodning oldingi holatidagi (9198c32) to‘liq o‘tishda `k17` da 2 tekshiruv yiqilgan edi (A4 hisobotdagi «maosh yozilmagan» ogohlantirishi «ismsiz nusxa» izohi sinfida) — ogohlantirish o‘z sinfiga o‘tkazildi, `k17` 27/27.

**Oldingi holat (2026-11-28, reliz 27).** Oxirgi to‘liq o‘tish — 2026-11-28: 36 o‘tish, 860 tekshiruv — hammasi o‘tdi, barcha dev qatorlarda `direct=0`. Kod — noyabr–yanvar eski xarajatlariga statiya: buxgalter tasnifi va oy imzosi, RP-09 da «qisman» belgisi (`SESSIYA-ISHLARI.md` §103; modul relizi 27): yangi `k29` (16 tekshiruv — kassirga yo‘q, tasnif, «Boshqa» izohi, belgilab bitta statiya, imzo, imzo eskirishi, RP-09, telefon); qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-28, reliz 26).** Oxirgi to‘liq o‘tish — 2026-11-28: 35 o‘tish, 844 tekshiruv — 34 tasi o‘tdi, `k4` da bitta kutilma eskirgan edi (nazorat ro‘yxatida yangi 35-qator «To‘g‘ridan-to‘g‘ri yozuvlar» — ssenariy tuzatildi); shundan keyin shu qator darajasi aniqlashtirildi (detektor yangi yoki qulf yoqiq — «joyida», 7 kun yozuvsiz — «ma’lumot: yopish mumkin») va `k4`, `k28` yakuniy kod bilan qayta o‘tkazildi (38/38, 22/22); barcha dev qatorlarda `direct=0`. Kod — pul jadvallariga to‘g‘ridan-to‘g‘ri yozuv detektori va qulfi, «Bekor» / «Bajarildi» server funksiyasi orqali, «Qo‘llash» — kanal `fix`, g‘aznachi = kassir, marketing — yig‘ma (`SESSIYA-ISHLARI.md` §102; modul relizi 26): yangi `k28` (22 tekshiruv); `k4` — nazorat ro‘yxati 35 qator; `run-all.sh` — har dev qatorida `direct=N`; qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-28, reliz 25).** Oxirgi to‘liq o‘tish — 2026-11-27: 34 o‘tish — hammasi o‘tdi; shundan keyin «Tasdiqlash» bo‘limiga «📎» tugmasi qo‘shildi va `k26`, `k27` qayta o‘tkazildi (21/21, 21/21): jami 34 o‘tish, 822 tekshiruv. Kod — avans hisoboti cheklari surati (yopiq «receipts» saqlash joyi), hisobot muddati sozlamasi va yangi avansni bloklash (`SESSIYA-ISHLARI.md` §101; modul relizi 25): yangi `k27` (21 tekshiruv — yuklash, ochish imzolangan havola bilan, keyin qo‘shish, rollar, sozlama, soat surilganda bloklash, telefon); qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-27, reliz 24).** Oxirgi to‘liq o‘tish — 2026-11-27: 33 o‘tish, 801 tekshiruv — hammasi o‘tdi (to‘liq o‘tishda `k4` va `k26` dagi ikki kutilma eskirgan edi: nazorat ro‘yxatida yangi 34-qator «Hisobdorlarga qarzimiz» va CSS bilan bosh harfda ko‘rinadigan yorliq — ssenariylar tuzatilib, ikkalasi qayta o‘tkazildi: 38/38, 21/21). Kod — avans hisoboti to‘liq: ikki bosqichli tasdiq, ortiqcha sarf (6970) va «Ortiqcha sarfni qoplash», RP-07 hisobdor kartochkasi (`SESSIYA-ISHLARI.md` §100; modul relizi 24): yangi `k26` (21 tekshiruv), `k7` §2b ikki bosqichga moslandi (35), `k22` — oy oxiri ro‘yxatida 15 band; qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-27, reliz 23).** Oxirgi to‘liq o‘tish — 2026-11-27: 32 o‘tish, 777 tekshiruv — hammasi o‘tdi. Kod — RP-09: barcha to‘lov usullari bo‘yicha statiya matritsasi va maosh taqsimoti (`SESSIYA-ISHLARI.md` §99; modul relizi 23): yangi `k25` (15 tekshiruv — «Buxgalteriya» → «📊 RP-09 matritsa»: jamlar server javobi bilan bir xil, nazorat belgilari, ko‘rinishlar, maosh taqsimoti, XLSX, rollar, telefon ekrani); qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-27, reliz 22).** Oxirgi to‘liq o‘tish — 2026-11-27: 31 o‘tish, 762 tekshiruv — hammasi o‘tdi. Kod — faktura tarkibi: yalpi summa va chegirma turlari (`SESSIYA-ISHLARI.md` §98; modul relizi 22): yangi `k24` (13 tekshiruv — «Hisob-fakturalar yaratish» va «↻ Qayta hisoblash» haqiqiy tugmalar bilan, sahifa yuborgan tarkib bazada aynan saqlangani, qator izohi); qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-27, reliz 21).** Oxirgi to‘liq o‘tish — 2026-11-27: 30 o‘tish, 749 tekshiruv — hammasi o‘tdi. Kod — patta QR va tekshirish sahifasi, kassa kitobi yil muqovasi va varaqlar guvohnomasi (`SESSIYA-ISHLARI.md` §97; modul relizi 21): yangi `k23` (10 tekshiruv — bosmadagi QR, mehmon tekshirish sahifasi telefon ekranida, «Kassa» → «Kitob» oynasi va bosmasi); qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-27, reliz 20).** Oxirgi to‘liq o‘tish — 2026-11-27: 29 o‘tish, 739 tekshiruv — hammasi o‘tdi (to‘liq o‘tishda `k15`
ning yangi tarix tekshiruvi sinov kutilmasi tufayli yiqilgan — server izohi oddiy apostrof bilan; kutilma tuzatilgach `k15` yakuniy kod
bilan alohida o‘tkazildi: 33/33). Kod — maosh hisoblash qatori `expenses.kind` bilan va o‘quvchi avansini naqdsiz qaytarish
(`SESSIYA-ISHLARI.md` §96; modul relizi 20): `k15` — «📋» → «↩ Avansni qaytarish», bank usuli (+4 tekshiruv); `k19` urug‘ida maosh
hisoblash qatoriga `kind`; qolgan ssenariylar o‘zgarishsiz o‘tdi.

**Oldingi holat (2026-11-27, F2.8 2-qism).** To‘liq o‘tish — 29 o‘tish, 735 tekshiruv — hammasi o‘tdi. Kod — davr qulfi
barcha pul jadvallariga (`SESSIYA-ISHLARI.md` §95; modul relizi 19): `k22` — «To‘lovlar»da yopilgan oy (🔒 izoh, faktura tugmalari
o‘chiq; 15 tekshiruv); qolgan ssenariylar o‘zgarishsiz o‘tdi (qulf matnlari, oy oxiri ro‘yxati).

**Oldingi holat (2026-11-27, F2.8 1-qism).** To‘liq o‘tish — 29 o‘tish, 734 tekshiruv — hammasi o‘tdi. Kod — oylik komissiya
inventarizatsiyasi (INV-16), moddiy javobgar almashganda smena topshirish va oy oxiri ro‘yxati (`SESSIYA-ISHLARI.md` §94; modul relizi 18):
yangi `k22` (14 tekshiruv); `k4` — nazorat ro‘yxati 33 qator («Oylik komissiya inventarizatsiyasi» — kamchilik yo‘q).

**Oldingi holat (2026-11-26, F2.14 / F2.15).** To‘liq o‘tish — 28 o‘tish, 720 tekshiruv — hammasi o‘tdi. Kod — xodimning
o‘quv yili ish haqi to‘lov qaydnomasi va oylik to‘plamda «E8 Provodkalar» (`SESSIYA-ISHLARI.md` §93; modul relizi 17). `k3` — maosh
orderi yonidagi «Qaydnoma» va «Qaydnoma» oynasi (30 tekshiruv); `k11` — oylik to‘plam 8 varaq, E8 sarlavhasi va Dt / Kt 5010 jamlari
KO-3 bilan, Direktorga nomlar ustuni (19).

**Oldingi holat (2026-11-26, Sh-8 qarorlari).** To‘liq o‘tish — 28 o‘tish, 717 tekshiruv — hammasi o‘tdi. Kod — buxgalter
javobini kutmasdan egasi qarori (`SESSIYA-ISHLARI.md` §92; modul relizi 16): bankka topshirish (inkassatsiya) jadvali va oylik
to‘plamda E5–E7. `k4` — «⚙ Sozlamalar»da jadval va maydalik, kassirga topshirish kuni eslatmasi, nazorat ro‘yxati 31 → 32 qator
(38 tekshiruv); `k11` — oylik to‘plam 7 varaq (18). Stend urug‘ida jadval bo‘sh (`gen-seed.cjs`): ssenariylar hafta kuniga bog‘liq
emas — jadvalni `k4` bugungi kunga qo‘yib sinaydi.

**Oldingi holat (2026-11-26, F2.13).** To‘liq o‘tish — 28 o‘tish, 714 tekshiruv — hammasi o‘tdi (k4 dagi nazorat ro‘yxati
qatorlari soni 30 → 31 — yangi «QT so‘rovlari» qatori; kutilgan o‘zgarish, ssenariy yangilanib qayta o‘tkazildi — 36/36). Kod — F2.13
qayta tasnif dalolatnomasi (`SESSIYA-ISHLARI.md` §91; modul relizi 15): yangi `k21`; `k4` — nazorat ro‘yxati qatorlari soni.

**Oldingi holat (2026-11-26, F2.2).** To‘liq yashil o‘tish: 27 o‘tish, 694 tekshiruv. Kod — F2.2
kontragentlar va RP-10 kontragent ko‘chirmasi (`SESSIYA-ISHLARI.md` §89; modul relizi 14): yangi `k20`; qolgan ssenariylar o‘zgarishsiz.

**Oldingi holat (2026-11-26, F2.1).** To‘liq yashil o‘tish: 26 o‘tish, 668 tekshiruv. Kod — F2.1 «Buxgalteriya» xarajatlari reyestri
(`SESSIYA-ISHLARI.md` §88; modul relizi 13): yangi `k19`, xarajat oynasi o‘zgargan `k3`, `k6`, `k7`, `k15` va eski oqim (dev) moslashtirilgan.

**Oldingi holat (2026-11-24).** To‘liq yashil o‘tish — 2026-11-24 (faqat yangi dizayn): 25 o‘tish, 647 tekshiruv — hammasi o‘tdi
(≈ 10 daqiqa). Kod — eski dizayn (v1) olib tashlangandan keyingi holat (`SESSIYA-ISHLARI.md` §86; «Sotuvchi» oilalari — §85, 14-raund
tuzatishlari): kassa, to‘lov, eski oqimlar, arxiv va sotuvchi ssenariylari faqat yangi dizaynda; yangi `ui` — eski tanlov va `?ui=v1`
bilan ham yangi dizayn ochilishi.

**Oldingi holat (2026-11-20).** To‘liq yashil o‘tish — 2026-11-20: har ssenariy ikkala dizaynda (v1 va v2), 44 o‘tish, 1154 tekshiruv
(oxirgi ikki dizaynli to‘liq o‘tish — 2026-11-24, 735cae3: `SESSIYA-ISHLARI.md` §85, 13- va 14-mustaqil tekshiruv).
Kod — «Sotuvchi» roli va uning uch raund mustaqil tekshiruvi tuzatishlari hamda RLS orqali vaqt bo‘yicha sizishni yopish (anon
yopiq ro‘yxati, RLS yordamchilari plpgsql, policy darvozalari — `SESSIYA-ISHLARI.md` §85): kassa (k1–k18), qo‘lda to‘lov (pay),
eski oqimlar (legacy) va arxiv (ar) shu o‘zgarishlardan keyin ham o‘tadi; `sl` — Direktor «Foydalanuvchilar» → «Tahrirlash»
oynasida sotuvchi ism-familiyasini o‘zgartiradi (rol va holat o‘zgarmaydi, bazada tekshiriladi; 3-tekshiruvdan oldingi admin.html
da bu maydonlar yo‘q — tekshiruv yiqiladi).

**Oldingi holat (2026-11-19).** To‘liq yashil o‘tish — 2026-11-19: 42 o‘tish, 1124 tekshiruv — hammasi o‘tdi (≈ 16 daqiqa).
Kod — platformaning to‘liq auditi tuzatishlaridan keyingi holat (8 yo‘nalish, 66 topilma, uch raund mustaqil tekshiruv —
`SESSIYA-ISHLARI.md` §84): to‘lov yozuvi faqat ishonchli yo‘ldan, moliya rollari fakturani «to‘landi» qila olmaydi, avans darhol
ochiq qarzga, avans va maosh yozuvini o‘chirish / kamaytirish faqat Direktor — kassa (k1–k18), qo‘lda to‘lov (pay) va eski oqimlar
(legacy) shu o‘zgarishlardan keyin ham o‘tadi; arxiv ssenariysi (ar) qabulxona ichki ma’lumotnomasi (oyna va «🖨 Ichki hisobot»)
davomat, baho va xarakteristikani `student_certificate` yig‘masidan ko‘rsatishini ham tekshiradi (30 tekshiruv; audit tuzatishidan
oldingi admin.html da 28/30).

**Oldingi holat (2026-11-16).** To‘liq yashil o‘tish — 2026-11-16: 38 o‘tish, 1046 tekshiruv — hammasi o‘tdi (≈ 14 daqiqa).
Kod — modul relizi 12 va FD-28 fayllari (qarzdorlar CSV, «Buxgalteriya» A4 hisoboti, xodimlar davomati oylik hisoboti —
Direktordan boshqalarga ismsiz nusxa): ularni yangi k17 tekshiradi — ismsiz nusxa Direktor nusxasi bilan qatorma-qator va
jamlari bo‘yicha solishtiriladi; k17 tekshiruvlari mahsulot kodini vaqtincha buzib (FD-28 o‘zgarishini qaytarib yoki ismsiz
nusxadagi qiymatni o‘zgartirib) yiqilishi ko‘rsatilgan. Oldingi to‘liq o‘tish — 2026-11-15 (reliz 12: kassa moduli mustaqil
ko‘rigi va yakuniy ko‘rik tuzatishlaridan keyingi kod; 36 o‘tish, 992 tekshiruv). O‘sha ko‘rikda o‘zgargan oqimlar (ikki bosqichli
smena topshirish, yopish va topshirishdan oldin navbat yuborilishi va kassa:stale, «Yuborilmadi» yozuvlari uchun tanlov, sinov
kassasi, qaytarish oynasi kaliti, Direktor o‘ziga pul bermasligi, chop etish belgilari, T1, ishdan ketgan xodim) k14–k16 va
yangilangan k1–k13, pay, legacy da tekshiriladi; har yangi tekshiruv mahsulot kodini vaqtincha eski holatiga qaytarib yiqilishi
ko‘rsatilgan.

## Ssenariy yozish va tahrirlash

Har ssenariy — mustaqil Node skripti; umumiy qismi `lib/common.cjs` da:

```js
const E = require('../lib/common.cjs');
const { session, ids, q } = E;                 // q(sql) — stend bazasida postgres nomidan so‘rov (natija — matn)
const b = await E.launch();                    // chromium; tashqi xostlar yopiq
const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent' });
await ctx.addInitScript(([k, v]) => localStorage.setItem(k, v),
  ['sb-127-auth-token', JSON.stringify(session(ids.R_KAS, 'kassir@example.org', { displayName: 'SINOV' }))]);
const pg = await ctx.newPage();
await pg.goto(E.BASE + '/admin.html');
```

* Rollar: `ids.R_DIR` (Direktor), `ids.R_MOL` (moliya menejeri), `ids.R_KAS` (kassir), `ids.R_REC`, `ids.R_TCH` va
  boshqalar — `local/ids.json` (urug‘ generatori yaratadi, keyingi qurishlarda o‘sha id’lar).
* Tekshiruv: `ok(nom, shart, tafsilot)` → `PASS …` / `FAIL …` qatori; oxirida `JAMI (v2): o‘tgan/jami` va chiqish kodi
  (0 — faqat hammasi o‘tsa). `run-all.sh` oxirgi `JAMI` qatorini va `FAIL` / `XATO` qatorlar sonini yig‘adi.
* Sana: ilova `app.fin_today()` ga tayanadi; kunni surish — `app.fin_clock` (`k2`, `k8`, `k12` dagi kabi), oxirida
  albatta o‘chiriladi.
* Urug‘ga bog‘liq qiymatlar (ism, summa) — bazadan o‘qiladi (`q(...)`), ssenariyga yozib qo‘yilmaydi.
* Yangi ssenariy `run-all.sh` dagi `run()` ga (teg bilan) va shu README jadvaliga qo‘shiladi.

## Muammolar

| Belgi | Nima qilish kerak |
|---|---|
| `JWT siri yo'q` | `bash stand.sh setup` |
| `zanjir XATO` | `local/logs/chain.log` — birinchi `ERROR` va undan oldingi `-> fayl` qatori |
| `xizmatlar ko'tarilmadi` | `local/logs/postgrest.log`, `local/logs/server.log`; port band bo‘lsa — `local.env` da boshqa port |
| `STEND QURILMADI` (summary) | `local/out/<vaqt>/reset.out` |
| ssenariy yarim yo‘lda to‘xtadi | baza holati o‘zgargan — qayta ishga tushirishdan oldin `bash stand.sh reset dev` |
