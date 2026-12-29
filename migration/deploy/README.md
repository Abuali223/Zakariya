# deploy/ — VPS ops fayllari (nginx, systemd, backup) + VPS spetsifikatsiyasi

Bu papka VPS bosqichini "kalit burab ishga tushadigan" qiladi. Barcha fayllar tayyor;
VPS'da nusxalab ishga tushirasiz.

## aHost VPS spetsifikatsiyasi (buyurtma uchun)

| Daraja | vCPU | RAM | SSD | Kimga |
|---|---|---|---|---|
| Minimal | 2 | **4 GB** | 60 GB | Bitta maktab (hozirgi holat) — ishlaydi |
| **Tavsiya** | 4 | **8 GB** | 80–100 GB | Zaxira + AI xizmati + o'sish uchun havotirsiz |

- **OS:** Ubuntu 22.04 LTS (yoki 24.04). Root/sudo.
- **Domen:** `iqror.uz` + `api.iqror.uz` (A-yozuv VPS IP'ga), SSL bepul (certbot).
- **Sabab:** Supabase to'liq to'plami (Postgres + Kong + Auth + Storage + Realtime +
  Studio) Docker'da ~4 GB RAM oladi; 8 GB — qulay zaxira.

## Fayllar
| Fayl | Vazifasi | Qayerga |
|---|---|---|
| `nginx.conf.example` | iqror.uz (statik) + api.iqror.uz (Supabase+AI+to'lov) reverse-proxy | `/etc/nginx/sites-available/iqror` |
| `iqror-ai.service` | AI yordamchi doimiy (systemd) | `/etc/systemd/system/` |
| `iqror-pay.service` | To'lov serveri doimiy (systemd) | `/etc/systemd/system/` |
| `iqror-sheets.service` | Google Sheets'ga avtomatik yozish (ixtiyoriy; o'rnatish — `sheets/README.md`) | `/etc/systemd/system/` |
| `backup.sh` | Zaxira: maktab ma'lumotlari (`public` + `app`, Supabase konteyneridagi pg_dump — parol kerak emas) + kirish hisoblari (`auth`) + Storage fayllari (haftada bir to'liq nusxa + har kuni o'zgarganlar) va metama'lumoti + **sirlar** (`.env`, docker compose fayllari, `config.json`'lar, nginx, unit'lar); avval eski zaxiralar tozalanadi va diskdagi joy tekshiriladi; 60 kun saqlanadi | bir martalik: `bash ~/iqror-repo/migration/deploy/backup.sh` (→ `~/iqror-backups`); har kuni — root cron **root egali nusxani** ishlatadi: `30 22 * * * /usr/local/sbin/iqror-backup.sh >> /var/log/iqror-backup.log 2>&1` (→ `/opt/iqror/backups`; server UTC'da 22:30 = Toshkent 03:30). Nusxani `deploy.sh` har safar yangilaydi, qatorni `full-deploy.sh` o'rnatadi (pastda «Zaxira …») |
| `server-1215.sh` (+ `server-1215-nginx.py`, `server-1215-compose.py`, `node-upgrade.sh`) | Reliz 58 (audit 2026-12-15) deploy'idan KEYINGI server qadamlari — avtomatik: auth `gotrueUrl`, nginx GoTrue chegarasi, `GOTRUE_RATE_LIMIT_HEADER`, begona telefon qatorlari (faqat tekshiruv), Node 20 → 24 LTS, xizmatlar holati. Har qadamda zaxira, tekshiruv, xato bo'lsa — o'zi qaytaradi | deploy'dan keyin: `bash ~/iqror-repo/migration/deploy/server-1215.sh --check`, so'ng `bash ~/iqror-repo/migration/deploy/server-1215.sh` (pastda) |
| `lib.sh`, `rollback.sh`, `rollback-78-student-private.sql`, `sinov-ishga.cjs` | Deploy'ning umumiy qismlari; sayt va server kodini deploy'dan oldingi holatga qaytarish; yangi server kodini jonli xizmatga tegmasdan sinab ko'rish | serverda, repo'dan |
| `install-alert-cron.sh` | Zaxira olinmasa Direktorga Telegram ogohlantirishi (har soatda tekshiradi) — bitta cron qatori | serverda bir marta |
| `RESTORE.md` | Zaxiradan tiklash (yangi serverda): sirlar, baza, auth, storage, xizmatlar, tekshirish ro'yxati, RTO jurnali, har chorak mashq | — |

## Tartib (qisqacha)
1. Supabase o'rnatish + schema/rls/import — `../supabase-setup.md`.
2. Frontend'ni `/var/www/iqror` ga, server kodni `/opt/iqror` ga qo'ying.
3. `switch-backend.cjs supabase` + `sb/sb-config.js` to'ldiring.
4. Server config'lar (`ai-assistant/config.json`, `payments/config.json`) — `backend:"supabase"`.
5. systemd: `iqror-ai`, `iqror-pay` — enable --now.
6. nginx + certbot (SSL).
7. Kunlik zaxira cron'i — `full-deploy.sh` o'zi o'rnatadi (`/usr/local/sbin/iqror-backup.sh` — root egali nusxa; yuqoridagi qator).
   Zaxira fayllari faqat egasiga o'qiladi (600); ularni serverdan TASHQARIGA ham ko'chiring (`RCLONE_REMOTE`, pastda «Zaxira: 60 kun,
   sirlar, tashqi nusxa»). `backup.sh` fayllari (`db_*`, `auth_*`, `storage_meta_*`, `secrets_*`) — 60 kundan (`KEEP_DAYS`), storage —
   oxirgi 2 ta to'liq nusxa o'z kunlik fayllari bilan (`STORAGE_KEEP_FULLS`), deploy arxivlari (`web_*`, `srv_*`) — 14 kundan eskisi
   o'chiriladi, faqat papkaning o'zida; qo'lda qo'yilgan boshqa fayllar va ichki papkalar tegilmaydi. Tiklash — `RESTORE.md`.
8. `../CUTOVER-CHECKLIST.md` bo'yicha to'liq sinov → cutover.

## To'liq deploy — tavsiya etilgan BITTA buyruq (`full-deploy.sh`)
Serverda oddiy foydalanuvchi sifatida (**sudo'siz**; parol so'ralsa — o'zingizniki), tinch paytda (tungi 03:30 zaxira vaqtida emas):
```bash
cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash migration/deploy/full-deploy.sh
```
**Aniq versiya (tavsiya).** Buyruq oxiriga tekshirilgan commit'ning to'liq (40 belgi) raqamini qo'shing —
`… && bash migration/deploy/full-deploy.sh <commit>` (yoki `DEPLOY_SHA=<commit>`): aynan shu versiya joylanadi; jonli branch tarixida
bo'lmagan commit rad etiladi. Raqamsiz — `git fetch` olgan oxirgi commit. Ikkala holda ham versiya boshida bir marta aniqlanadi: zaxira
olinayotganda branch'ga tushgan yangi commit joylanmaydi. Ikki deploy bir vaqtda ishlamaydi (ikkinchisi darhol rad etiladi).

Avval yangi `deploy.sh` va `migration/` olinadi — shuning uchun juda eski serverda ham (o'z-o'zini yangilay olmaydigan eski
`deploy.sh`) ishlaydi. `full-deploy.sh` tartibi:
1. **Oldindan tekshiruv (faqat o'qiydi):** baza konteyneri, xizmatlar (papka / yoqilgan / holat), diskdagi joy, uzoq
   tranzaksiyalar (60 s gacha kutadi), `predeploy-checks.sql` (to'qnashuvchi o'quvchi kalitlari, chetida bo'sh joyli kalitlar,
   takroriy maosh kalitlari, arvoh kodlar, ota-ona bog'lanishi holati, deploy qayta yozadigan qatorlar soni).
2. **Zaxiralar** → `/opt/iqror/backups` (root, 600): `backup.sh` (FETCH_HEAD'dagi versiyasi avval `/usr/local/sbin/iqror-backup.sh`
   ga — root egali nusxaga — o'rnatiladi va shu ishga tushiriladi) — `db_*` (public+app) + `auth_*` (hisoblar va parol xeshlari;
   sessiya/token jadvallarining ma'lumotisiz; olinmasa faqat ogohlantiradi) + `storage_full_*` / `storage_inc_*` (rasm/video — papka
   topilmasa `⚠️ storage papkasi topilmadi` va xulosada «storage YO'Q»), `web_*` (`/var/www/iqror`), `srv_*` (xizmatlar kodi papkasi,
   `config.json`'lar bilan, `node_modules`'siz). Zaxira olinmasa (masalan diskda joy yetmasa) — deploy **boshlanmaydi**.
3. **`deploy.sh`** (pastda). 4. **Keyingi tekshiruvlar:** sayt fayllari va server kodi fayl-ma-fayl shu versiya bilan solishtiriladi,
   bazadagi yangi obyektlar (har qatordagi «kutilgan N» bilan solishtiring: funksiyalar, ID qo'riqchilari, `change_log`
   triggerlari — 39, `camera_days` — 1), 7/7 «BIR XIL», xizmatlar va `/health`, Eskiz shablonlari (hech narsa yubormaydi),
   SMS cron, Telegram bot kaliti bormi (qiymati chiqarilmaydi) va kunlik hisobot cron'i, kunlik zaxira cron (yo'q bo'lsa o'zi
   o'rnatadi — `/usr/local/sbin/iqror-backup.sh`; eski `…/migration/deploy/backup.sh` qatori bo'lsa — faqat yo'lini almashtiradi,
   qatordagi sozlamalar saqlanadi; cron xizmati va oxirgi tungi zaxira log'i tekshiriladi).

Natija: oxirgi qator `✅ TO'LIQ DEPLOY MUVAFFAQIYATLI` (chiqish kodi 0). `⚠️ … «!!» qatorlari bor` (kod 2) — deploy bajarilgan,
lekin `!!` bilan boshlangan qatorlarni ko'rib chiqing. `❌` (kod 1 yoki boshqa) — xabarni o'qing. Butun chiqish `~/iqror-deploy-<vaqt>.log`
da (600). **Deploy'dan keyin:** barcha kompyuter/telefonlardagi ochiq admin oynalarini yangilang (Ctrl+Shift+R) — eski ochiq oyna
ayrim kartalarni saqlay olmaydi (yangi ID qo'riqchilari).

Xato bo'lsa:
| Xabar | Nima bo'lgan | Nima qilish |
|---|---|---|
| `❌ … deploy BOSHLANMADI` | Oldindan tekshiruv to'xtatdi — baza, sayt, server kodi **o'zgarmagan** | Xabardagi «Tuzatish:» buyrug'ini bajaring, so'ng shu buyruqni qayta |
| `❌ Boshqa deploy … hozir ishlayapti` | Ikkinchi deploy — **boshlanmagan** | Birinchisi tugashini kuting |
| `❌ … yangi versiya ishga tushmaydi — deploy BOSHLANMADI` | Yangi server kodi sinov portida ko'tarilmadi — hech narsa **o'zgarmagan** | Xabardagi xatoni dasturchiga yuboring |
| `⏳ sayt hozir band … qayta uriniladi` | Jadvallar band edi — baza o'zgarmagan, skript o'zi 3 martagacha urinadi | Kuting |
| `❌ SQL migratsiya xato … Sabab: sayt juda band` | 3 urinishda ham jadvallar qulflanmadi — baza **o'zgarmagan** | Tinchroq paytda qayta ishga tushiring (xabardagi so'rov kim band qilganini ko'rsatadi) |
| `❌ SQL migratsiya xato` (boshqa sabab) | Tranzaksiya bekor — baza **o'zgarmagan** | Xabardagi fayl/ERROR va «To'liq log» yo'lini yuboring |
| `❌ Yangi versiyada xizmat(lar) sog'lom emas` … `↩️ Xizmatlar OLDINGI kod bilan ishlayapti` | Server kodi o'zi qaytarildi (kirish va to'lov ishlayapti); baza va sayt yangi | `sudo journalctl -u <xizmat> -n 50 --no-pager` — sababni tuzatib qayta deploy; saytni ham qaytarish — `rollback.sh <vaqt>` |
| `⚠️ … 7/7 baza tekshiruvi FARQ topdi` | Deploy bajarilgan; prod'da repo'da yo'q obyekt bor | 🔴 qatorlar (ortiqcha RLS policy) — albatta hal qiling |

Deploy paytida sayt: hamma jadval bir martada qulflanadi (`qulf: …` qatorlari — necha urinishda va sahifalar necha ms kutgani); shu
1–3 soniyada kassir yoki ota-onaning amali xato bermaydi, faqat kutib turadi. Uzoq hisobot ishlab turgan bo'lsa — tugashi kutiladi.

Orqaga qaytarish — avval faqat KOD (yangi baza eski sahifalarni ham qabul qiladi), bitta buyruq (`<vaqt>` — deploy chiqishining oxirida):
`bash ~/iqror-repo/migration/deploy/rollback.sh <vaqt>` — sayt va server kodi (node paketlari bilan) o'sha deploy'dan oldingi holatga
qaytadi, xizmatlar qayta ishga tushadi va `/health` tekshiriladi; `config.json` (kalitlar) va baza o'zgarmaydi. Faqat server yoki faqat
sayt: oxiriga `server` / `sayt`; mavjud arxivlar: `--royxat` (14 kun).
**78-relizdan oldingi sahifaga qaytilsa** qabulxona o'quvchi kartasini o'qiy olmaydi va saqlay olmaydi (yangi baza bu huquqni toraytirgan):
`rollback.sh` oxirida bitta tayyor buyruq chiqaradi (`rollback-78-student-private.sql` — faqat qoidalarni qaytaradi). Keyingi deploy yangi
qoidalarni o'zi tiklaydi.
Bazani zaxiradan tiklash oddiy emas (sxemalarni o'chirib tiklash, storage policy'larini qayta yaratish, deploy'dan keyingi yozuvlar
yo'qoladi) — faqat maslahatlashib.

### Bu versiyadan keyin BIR MARTA (PKG-1 … PKG-12: tasdiqlar, xabarnomalar, Telegram, hisobotlar)
Hammasi xavfsiz tartibda: belgilanmaguncha yoki yoqilmaguncha eski tartib ishlaydi / hech narsa yuborilmaydi.
1. Barcha ochiq admin oynalarini yangilang (Ctrl+Shift+R).
2. **«Narx jadvali» → «Tasdiq qoidalari» — o'tish oylari** (shu oy fakturasidan boshlab yangi qoida; eski oylar qayta
   hisoblanmaydi): «Bemor» kuni ma'lumotnoma bilan; 100 ball — Direktor tasdig'i bilan; Chegirma va grant — Direktor + Moliya
   menejeri tasdig'i bilan (tavsiya bonusi ham); Maosh — Moliya menejeri tayyorlaydi, HR tasdiqlaydi — masalan keyingi oy.
   So'ng «✅ Tasdiqlash» → «Chegirma va grant so'rovlari» → «Avvaldan bor (meros) chegirmalar»ni bir marta ko'rib chiqing.
3. **Avtomatik SMS:** `bash ~/iqror-repo/payments/install-sms-cron.sh` (bitta cron qatori, har 15 daqiqada) → admin
   «Xabarnomalar»da kerakli turni yoqing (faol matn Eskiz tasdiqlagan bo'lsin — «🔍 Eskiz shabloniga mosligini tekshirish»).
4. **Telegram (ixtiyoriy):** `auth/README.md` → «Telegram bot»: @BotFather'da bot (`/setjoingroups` → Disable), kalitni FAQAT
   serverdagi `auth/config.json` → `telegram` blokiga yozing (hech kimga yubormang), `sudo systemctl restart iqror-auth`,
   `cd /opt/iqror/auth && sudo -u $(stat -c %U config.json) node tg-setup.cjs --set` (papka boshqa bo'lsa — o'sha xizmat papkasi),
   `bash ~/iqror-repo/auth/install-tg-cron.sh` → «Xabarnomalar» → «📨 Telegram»da turlarni yoqing.
5. **Ixtiyoriy:** «Foydalanuvchilar» → «➕ Lavozim» (xodimga ikkinchi lavozim), «Oshxona menyusi», «Haftalik hisobot».

### To'lovchi matnidagi maxfiy kod (`payer-code-mask.sql`, egasi qarori (a), 2026-11-16)
Ota-ona Click / Uzum'da yozgan «ID KOD» endi to'lov yozuvlarida «[kod]» bo'lib saqlanadi (moliya menejeri, g'aznachi va kassir
ko'radigan `payments` qatorlarida kod qolmaydi — kod bilan begona hisobdan farzandni ulab bo'lmaydi).
1. **`iqror-pay` zanjirdan KEYIN qayta ishga tushadi** (yashirish `payments/index.cjs`da). `deploy.sh` buni o'zi qiladi (6/7-bosqich)
   va xizmatlar ishga tushgach tuzatishni YANA bir marta ishlatadi (o'z tranzaksiyasida): 3/7 va 6/7 oralig'ida eski server
   yashirmay yozgan matn ham shu deployning o'zida yashiriladi, ochilgan kod almashtiriladi (chiqishda `✓ to'lovchi matni qayta
   tekshirildi`, biror narsa o'zgargan bo'lsa — 2-banddagi `⚠️ OGOHLANTIRISH` qatori). Bu qadam bajarilmasa — `⚠️` va qo'lda buyruq
   chiqadi, deploy to'xtamaydi. Zanjir qo'lda ishlatilsa — server kodi yangilangach `sudo systemctl restart iqror-pay`, so'ng:
   `sudo docker exec -i supabase-db psql -U postgres -d postgres -c "begin; set local iqror.migrating = '1'; select app.payer_codes_fix_notice(); commit;"`
2. **Migratsiya nima qiladi:** `payments` matn maydonlari (`merchant_trans_id`, `payerName`, `payerClass`, `payerPhone`, `raw`) va
   biriktirilmagan to'lov qaytarilganda ko'chirilgan `refunds."studentName"`da JORIY kodi uchragan o'quvchiga YANGI kod beradi (eski
   kod `student_code_prev`ga — faqat server o'qiydi), so'ng shu matnlardagi har joriy / eski kodni (kodga yondosh hex bo'laklar bilan)
   «[kod]» qiladi — kod guruhlab («3FA9 C21B 7D0E», «_», «/», «, » bilan, ikki bo'sh joy yoki qatorma-qator) yoki kiril / «O» harfi
   bilan yozilgan bo'lsa ham. Pul, holat, o'quvchi, sana ustunlariga tegmaydi; qayta ishga tushirilsa hech narsa o'zgarmaydi. Natija —
   bitta qator, faqat sonlar:
   `payer-code-mask: … N ta o'quvchi kodi almashtirildi, M ta to'lov va K ta qaytarish yozuvida «[kod]» bilan yashirildi; ochilgan kod bilan ulangan faol bog'lanish: B ta (shundan ota-ona bo'lmagan hisobda: X ta)`
   (biror narsa o'zgargan bo'lsa — `⚠️ OGOHLANTIRISH: …` deploy chiqishida ko'rinadi; bo'lmasa faqat SQL logida, hammasi 0).
   `student_code_prev`dagi qisqa (hech kimga berilmagan) yozuvlar tozalansa — alohida qator, faqat SQL logida (hech narsa qilish shart emas).
3. **Ota-onaga nima deyiladi:** farzandni ulashda «Bu kod almashtirilgan — yangi kodni maktabdan oling» chiqsa — kodi almashtirilgan.
   Qabulxona yoki Direktor «O'quvchilar» → «Kod (ota-onaga)» ustunidan YANGI kodni beradi (ilgari ulangan ota-onalar uzilmaydi).
   Kimga beriladi: telefonda — faqat o'quvchining «Ota-ona tel.» raqamidan qo'ng'iroq qilgan kishiga (yoki maktab o'sha raqamga
   o'zi qayta qo'ng'iroq qilib); boshqa hollarda — faqat shaxsan, shaxsini tasdiqlovchi hujjat bilan.
   Eski kod Click / Uzum to'lovida ishlayveradi (saqlangan to'lov shablonini o'zgartirish shart emas, pul o'quvchiga tushadi).
   O'chirilgan o'quvchi tiklanganda ham kod almashishi mumkin: o'quvchi yo'q paytda kelgan to'lovda kod ochiq qolgan bo'lsa, tiklash
   darhol yangi kod beradi (eskisi to'lovda ishlayveradi; ota-onaga yangi kod — xuddi shu qoida bilan).
4. **B > 0 (ochilgan kod bilan ulangan bog'lanish):** kod to'lov yozuvidan o'qilib, begona hisobdan ulangan bo'lishi mumkin. Bog'lanishga
   tegilmaydi — Direktor ko'rib chiqadi (ayniqsa X > 0: ota-ona bo'lmagan, ya'ni xodim hisobi). Eski (almashtirilgan) kod bilan ulangan
   faol bog'lanishlar ro'yxati:
   `sudo docker exec -i supabase-db psql -U postgres -d postgres -c "select cc.uid, u.role, cc.\"studentId\" from public.child_claims cc left join public.users u on u.id = cc.uid where coalesce(nullif(cc.status, ''), 'active') = 'active' and upper(cc.code) in (select code from public.student_code_prev) order by u.role, cc.\"studentId\""`

### Deploy'dan keyingi ⚠️ / ℹ️ qatorlar — nima qilish
Buyruqlar oddiy foydalanuvchidan (ubuntu); `sudo` o'zi kerakli joyda. Kod bloklarini GitHub sahifasidan yoki shu fayldan nusxalang.

**`⚠️ kunlik zaxira cron yo'q`** — eng muhimi (zaxirasiz kun = yo'qolishi mumkin bo'lgan kun):
   *Endi `full-deploy.sh` cron yo'q bo'lsa uni O'ZI o'rnatadi* («✓ kunlik zaxira cron (root) O'RNATILDI»; `DB_CONT` /
   `BACKUP_DIR` standart bo'lmasa — qatorga yoziladi). Izohga olingan (`#`) qator — atayin o'chirilgan deb olinadi va qayta
   yoqilmaydi; umuman o'rnatmaslik: `IQROR_NO_BACKUP_CRON=1 bash migration/deploy/full-deploy.sh`. Kunlik zaxiraga kirish
   hisoblari (`auth_*.sql.gz` — xodim/ota-ona hisoblari, parol xeshlari; kirish tokenlari OLINMAYDI) ham kiradi.
   **Cron root egali nusxani ishlatadi** (audit 2026-12-17, R10-7): `/usr/local/sbin/iqror-backup.sh` (root:root 0755). Avvalgi qator
   (`bash /home/ubuntu/iqror-repo/migration/deploy/backup.sh`) oddiy foydalanuvchi o'zgartira oladigan faylni ROOT sifatida ishga
   tushirardi — repo'dagi faylga yozilgan har narsa tunda root bo'lib bajarilardi. `deploy.sh` har safar nusxani FETCH_HEAD'dagi
   (git obyekti) versiya bilan yangilaydi va eski yo'lli faol qatorni topsa — faqat YO'LINI almashtiradi (vaqt, `KEEP_DAYS=…`,
   `RCLONE_REMOTE=…` kabi sozlamalar va log yo'naltirish saqlanadi; qayta ishga tushirishda hech narsa o'zgarmaydi). Repo'dagi
   `backup.sh`ni o'zgartirish tungi zaxiraga ta'sir qilmaydi — keyingi deploy'gacha. Quyidagi qo'lda yo'l — faqat deploy o'rnata
   olmagan bo'lsa (`!! … o'rnatib bo'lmadi`; `cron o'rnatilmagan` bo'lsa avval `sudo apt install -y cron && sudo systemctl enable --now cron`):
1. Bir marta, `sudo` bilan: root nusxa (repo'dagi git versiyasidan) va cron qatori (root crontab'ning boshqa qatorlari saqlanadi; qayta
   ishlatsa ham takrorlanmaydi):
```bash
cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git show FETCH_HEAD:migration/deploy/backup.sh > /tmp/iqror-backup.sh && sudo install -D -o root -g root -m 0755 /tmp/iqror-backup.sh /usr/local/sbin/iqror-backup.sh && rm -f /tmp/iqror-backup.sh
sudo sh -c '{ crontab -l 2>/dev/null | grep -avE "migration/deploy/backup\.sh|iqror-backup\.sh"; echo "30 22 * * * /usr/local/sbin/iqror-backup.sh >> /var/log/iqror-backup.log 2>&1"; } | crontab - && crontab -l'
```
2. Cron muhitida (tor PATH bilan) hozir sinash — `backup OK` qatori bo'lishi va undan keyin `❌` bo'lmasligi kerak:
```bash
sudo env -i PATH=/usr/bin:/bin HOME=/root /usr/local/sbin/iqror-backup.sh
```
   `docker buyrug'i topilmadi` / `baza topilmadi` chiqsa — nusxa eski (cron PATH tuzatmasidan oldingi): 1-banddagi birinchi buyruqni
   qayta bajaring. `❌ … DISKDA JOY YETMAYDI` — pastdagi «Zaxira …» bo'limi.
3. `systemctl is-active cron` — `active`; `date` — UTC (22:30 UTC = Toshkent 03:30; server Toshkent vaqtida bo'lsa — `30 3 * * *`).
   Ertasi kuni: `tail -n 3 /var/log/iqror-backup.log` — bugungi sana va `backup OK`. Zaxiralarni vaqti-vaqti bilan serverdan TASHQARIGA ham ko'chiring.

**O'qituvchi/xodim ID'si — PASPORT kabi.** ID'ni tizim beradi (`IQT-…` o'qituvchi, `IQX-…` xodim; yangi kartada maydon qulf,
qiymat «Saqlash»da bazadan qayta hisoblanadi), keyin u o'zgarmaydi — tahrirda ham, eski oyna / to'g'ridan API orqali ham (baza:
42501). Har berilgan ID `payroll_ids` reyestriga yoziladi va HECH QACHON qayta berilmaydi: o'qituvchi/xodim o'chirilsa (yoki
ishdan chiqsa, o'rniga boshqa odam kelsa) ham, yangi odam doim yangi raqam oladi (o'chirilganlarning maosh/avans tarixi, «xodim
farzandi» bog'lanishi va xodimga bog'langan login yorlig'idagi raqamlar ham hisobga olinadi). ID'lar katta-kichik harf va chetidagi
bo'shliqlardan (tab, NBSP ham) va ko'rinmas belgilardan (zero-width, bidi — nusxa-ko'chirishda qo'shiladi) qat'i nazar
solishtiriladi: «IQX-001» va «iqx-001 » — bitta ID (takroriy). Deploy reyestrni har
safar joriy ro'yxat + tarix bilan to'ldiradi (chiqishda «ID reyestri (payroll_ids): N ta ID …», «reyestrda yo'q joriy ID: 0»).
O'qituvchi xodimga aylansa (yoki aksincha) — yangi kartochka (yangi ID) ochiladi, eskisi «⏯️ Holat → Ishdan chiqqan» qilinadi;
eski ID unda qoladi va boshqa hech kimga berilmaydi.

**Oldindan tekshiruv 9-band — abadiy band bo'ladigan ID'lar.** Ro'yxatdagi raqamlar deploy'da reyestrga yoziladi va keyingi yangi
ID shulardan katta bo'ladi. G'alati (juda katta, masalan `IQT-999999999`) raqam chiqsa — deploy'dan OLDIN manbasini tuzating
(«qayerdan» ustuni): aks holda u yangi ID chegarasini abadiy ko'taradi (9 xonadan oshsa yangi ID berib bo'lmaydi). Reyestrga
allaqachon tushgan bo'lsa (faqat hech kimga BERILMAGAN, egasi ham, maosh/avans tarixi ham yo'q xato raqam uchun) — bitta
tranzaksiyada manba va reyestr yozuvi (raqamni o'zingiznikiga almashtiring):
```bash
sudo docker exec supabase-db psql -U postgres -d postgres -X -1 -v ON_ERROR_STOP=1 -c "update public.users set \"staffCode\" = null where \"staffCode\" = 'IQT-999999999'" -c "update public.student_private set \"teacherId\" = null where \"teacherId\" = 'IQT-999999999'" -c "delete from public.payroll_ids where id = 'IQT-999999999' and released_at is not null and row_id is null"
```

**Oldindan tekshiruv 3-band — takroriy o'qituvchi/xodim ID'lari** (ikki kishida bir xil ID; deploy chiqishida
`OGOHLANTIRISH: takroriy o'qituvchi/xodim ID «…»`): bu odamlarga maosh va avans berish BLOKLANGAN («Xodimlar davomati → Oylik»da
qizil «⛔ Takroriy ID» kartasi) — birinchi oylikdan OLDIN tuzating. Bu — BIR MARTALIK tuzatish (faqat bo'sh yoki takroriy ID
uchun; keyin yangi ID ham pasport kabi o'zgarmaydi). Admin panelda (deploy'dan keyin Ctrl+Shift+R), direktor yoki HR:
1. Juftlikdagi kartani «Tahrir» bilan oching: ID maydoni ostida qizil izoh va **«Yangi noyob ID berish»** tugmasi chiqadi → bosing
   (hech qachon berilmagan keyingi ID qo'yiladi; «Bekor» — qaytarish) → «Saqlash» → tasdiq oynasi «Bir martalik ID tuzatish:
   «IQX-001» → «IQX-0…» … Eski ID boshqa xodimda ham bor (takroriy) … o'sha ID'da qoladi» → OK.
2. O'qituvchi + xodim juftligida tugma prefiksi jadvaliga mos KELMAYDIGAN kartada chiqadi: `IQT-…` ikkalasida (masalan IQT-016)
   — xodim kartasida («Xodimlar» bo'limi), `IQX-…` ikkalasida — o'qituvchi kartasida. Prefiksi mos karta (IQT- — o'qituvchi, IQX- —
   xodim) ID'ni SAQLAYDI, unda sariq izoh shuni aytadi. Ikki xodim (yoki ikki o'qituvchi) juftligida (IQX-001) tugma ikkalasida
   bor — BIRINI tuzating, ikkinchisining kartasi o'zidan toza bo'ladi (ID'si qoladi).
3. Kimdir shu paytda shu ID'ni olgan bo'lsa — «… avval berilgan» xabari va yangi taklif qo'yiladi: yana «Saqlash».
4. Qayta tekshirish (faqat o'qiydi) — chiqishdagi «== 3)» jadvali bo'sh bo'lishi kerak (yoki «Oylik»dagi qizil karta yo'qoladi):
```bash
sudo docker exec -i supabase-db psql -U postgres -d postgres -X -P pager=off < ~/iqror-repo/migration/deploy/predeploy-checks.sql
```

**`⚠️ student_codes: N ta o'quvchisiz kod … avtomatik tozalanmadi` («Arvoh kodlar»)** — o'chirilgan o'quvchilardan qolgan ota-ona
kodlari, kaliti hech qaysi tirik o'quvchining id'si ham, studentId'si ham emas: zararsiz (to'lov serveri va ota-ona bog'lanishi
ularni ishlatmaydi; kaliti tirik o'quvchining studentId'siga teng kodlar — import dublikatlari — arvoh hisoblanmaydi va
TEGILMAYDI: to'lov serveri ular bilan to'lovni tirik bolaga biriktiradi). Hech narsa qilish shart emas. O'quvchilar ataylab
o'chirilgan bo'lsa (zaxiradan tiklash rejalashtirilmagan) va ⚠️ qatori chiqmasin desangiz — shu README bilan kelgan deploy'dan
KEYIN (`student_id_high_water` himoyasi kengaytirilgan: o'chirilgan bolaning ID'si yangi bolaga berilmaydi), bitta tranzaksiyada:
```bash
sudo docker exec supabase-db psql -U postgres -d postgres -X -1 -v ON_ERROR_STOP=1 -c 'select count(*) as "arvoh kodlar (oldin)" from public.student_codes sc where not exists (select 1 from public.students s where s.id = sc.id or s."studentId" = sc.id)' -c 'delete from public.student_codes sc where not exists (select 1 from public.students s where s.id = sc.id or s."studentId" = sc.id) and cardinality(app.student_code_refs(sc.id)) = 0' -c 'select count(*) as "arvoh kodlar (keyin)" from public.student_codes sc where not exists (select 1 from public.students s where s.id = sc.id or s."studentId" = sc.id)'
```

**`⚠️ OGOHLANTIRISH: student_codes — N ta o'quvchisiz kod O'CHIRILMADI`** — o'quvchisi o'chirilgan, lekin shu ID'da faktura, to'lov,
avans, qaytarish, kassa hujjati, chegirma / tavsiya so'rovi, qarz izohi yoki ota-ona bog'lanishi qolgan (qavsda — jadvallar). Deploy
bunday kodni hech qachon o'zi o'chirmaydi, qatorlar soni qancha bo'lmasin: buxgalter avval pul yozuvlarini ko'rib chiqsin (to'lov boshqa
bolaniki bo'lsa — biriktirish, xato faktura — bekor qilish). Zararsiz, deployni to'xtatmaydi. Yozuvlar qolmagach keyingi deploy kodni
o'zi tozalaydi. Yuqoridagi qo'lda tozalash buyrug'i ham bunday kodlarga tegmaydi («keyin» soni shularniki). Ro'yxat: `app.student_code_refs` (`migration/student-ids.sql`); sinovi: `migration/test-student-codes.sql`.

**SMS: `payments / sms-worker` sozlamasida Eskiz kaliti yo'q** — faqat avtomatik qarz / yangi faktura SMS'lari (sms-worker cron)
uchun kerak; «Eslatma» tugmasi va OTP auth serveri sozlamasidan ketadi. Kerak bo'lsa: `payments/config.json` nusxasini oling
(`sudo cp … config.json.bak`), `sms.eskizEmail`/`sms.eskizPassword` ni auth sozlamasidagi qiymatlar bilan yozing, diagnostika
ko'rsatgan JSON tekshiruvidan o'tkazing va cron qo'ying (`payments/README.md` §7.4). Kalit va parollarni hech kimga yubormang.

Faqat deploy (zaxira va tekshiruvlarsiz): `bash ~/iqror-repo/deploy.sh` — kod (o'zini ham) + oldindan tekshiruv (xizmat kodi papkasi,
node paketlari — bazaga tegishdan OLDIN; pastda «Node paketlari») + zaxira skriptining root nusxasi + SQL (bitta tranzaksiya) + `/sb`
+ sahifalar + server kodi + xizmatlar + 7/7 baza tekshiruvi.

**`Kassa tekshiruvi` qatori (`migration/kassa-checks.sql`)** — «Kassa» / moliya modulining o'rnatishdan keyingi tekshiruvi; bazaga
hech narsa YOZMAYDI, chiqishida ism, telefon va pul summalari yo'q (ko'chirib yuborish xavfsiz). Deploy uni o'zi ishga tushiradi:
- `✓ Kassa tekshiruvi: muammo topilmadi (kassa moduli o'rnatilmagan)` — modul hali jonli zanjirda emas; bu kutilgan holat.
- `✓ … (modul relizi N)` — modul o'rnatilgan, tuzilma, huquqlar va ma'lumot yaxlitligi joyida.
- `⚠️ …` (modul o'rnatilmagan bazada) — umumiy band topilmasi: `search_path` belgilanmagan SECURITY DEFINER funksiya (nomi ostida
  chiqadi). Odatda repo'da yo'q eski funksiya — «7/7 baza tekshiruvi» ham uni ko'rsatadi.
- `!! «Kassa» moduli tekshiruvida muammo bor` — to'liq chiqish yuqorida; «!!» bilan boshlangan qatorlarni yuboring. Bandlar:
  1–10 — tuzilma va huquqlar (reliz, funksiya va jadval huquqlari, himoya triggerlari, indekslar); 11–22 — ma'lumot (kunlar
  zanjiri, kun jamlari va izi, raqamlash, hujjat qatorlari, taqsimot, bog'lanishlar, moslik P1/P4/P5/P8, davr suratlari); 23 — himoya
  mantig'i izi (funksiya matni, himoya triggeri, o'qish siyosati yoki cheklov shu relizning toza zanjiridagidan farq qiladi: qo'lda
  «tuzatilgan» yoki yarim o'rnatilgan baza — qaysi obyektligini `bash ~/iqror-repo/migration/verify-db.sh` to'liq ko'rsatadi; «eskirgan»
  qatori — repo'dagi izlar boshqa reliz uchun: dasturchi `bash migration/kassa-fingerprints.sh` bilan yangilaydi); 24 — vazifalar
  ajratilishi (tasdiqsiz o'tgan hujjat, o'zi tasdiqlagan / pul bergan / tekshirgan xodim). Relizi 11 dan oldingi ma'lumotli sinov
  stendida 24-band qatorlari eski sinov yozuvlaridan (o'sha paytda ruxsat berilgan) yoki keyin qilingan xodim kartasi bog'lanishidan
  chiqishi mumkin (band hozirgi rollar va bog'lanishlar bo'yicha tekshiradi): stend ma'lumoti qayta yuklanadi yoki qatorlar qabul
  sinovidan oldin izohlanadi (`docs/moliya/ishga-tushirish.md` 3.1).
Istalgan payt qo'lda (masalan har oy oxirida, davrni yopishdan oldin):
```bash
sudo docker exec -i supabase-db psql -U postgres -d postgres -X -P pager=off < ~/iqror-repo/migration/kassa-checks.sql
```

## Kalitlar ruxsati
Deploy `⚠️ … kalitli sozlama fayli boshqa foydalanuvchilarga ochiq` desa — `config.json` ni faqat xizmat foydalanuvchisi o'qisin (ichida bazaning
to'liq huquqli kaliti bor). Avval egasi xizmat foydalanuvchisi (`systemctl show -p User --value iqror-auth`, odatda `iqror`) ekanini tekshiring —
boshqa bo'lsa xizmat faylni o'qiy olmay qoladi:
```bash
sudo stat -c '%a %U:%G %n' /opt/iqror/*/config.json*
sudo chown iqror:iqror /opt/iqror/{auth,payments,ai-assistant}/config.json && sudo chmod 600 /opt/iqror/{auth,payments,ai-assistant}/config.json
sudo systemctl restart iqror-auth && sleep 3 && curl -s http://127.0.0.1:8792/health     # ok
```

## Zaxira: 60 kun, sirlar, shifrlash, tashqi nusxa (`backup.sh`)
Har tungi zaxira (`/opt/iqror/backups`, root, 600): `db_*` (public+app), `auth_*` (hisoblar, parol xeshlari; seans/token
ma'lumotisiz), `storage_full_*` / `storage_inc_*` (rasm/video fayllari — pastda), `storage_meta_*` (fayllar yozuvi — busiz rasmlarni
tiklab bo'lmaydi), `secrets_*` (Supabase `/opt/iqror/supabase/docker/.env` va shu papkadagi docker compose fayllari —
`docker-compose.yml`, `server-1215.sh` o'zgartiradigan `docker-compose.override.yml`, `volumes/api/kong.yml`;
`/opt/iqror/{auth,payments,ai-assistant}/config.json`, `sb-config.js`, `/etc/nginx/sites-available/iqror`,
`/etc/systemd/system/iqror-*.service`). Topilmagan fayl NOMI logga yoziladi (`sirlar: topilmadi …`) — ichidagi qiymatlar hech
qachon logga chiqmaydi. Oxirgi qator: `backup OK -> … + auth + storage (…) + storage metama’lumoti + sirlar (N fayl…)`.

**Disk to'lmasin (audit 2026-12-17, R10-3).** Tartib: avval eski zaxiralar tozalanadi, so'ng diskdagi bo'sh joy tekshiriladi
(yozishdan keyin kamida `BACKUP_MIN_FREE_MB` qolishi kerak). Baza uchun joy yetmasa — `❌ … DISKDA JOY YETMAYDI … zaxira OLINMADI`
(chiqish kodi 1; `full-deploy.sh` bunda deploy'ni boshlamaydi). Faqat storage sig'masa yoki uni yozib bo'lmasa — baza, auth, sirlar
saqlanadi, `backup OK … (storage YO‘Q …)` dan KEYIN `❌ … storage …` qatori chiqadi: admin «🩺 Tizim holati» zaxirani qizil
ko'rsatadi, `full-deploy.sh` — `!! oxirgi tungi zaxira XATO`. Bunday kunda: `df -h /opt/iqror/backups`, eski zaxiralarni serverdan
tashqariga ko'chiring yoki `KEEP_DAYS` / `STORAGE_KEEP_FULLS` ni kamaytiring. Har oilaning eng yangi fayli (va oxirgi muvaffaqiyatli
storage to'liq nusxasi) yangisi yozilmaguncha o'chirilmaydi.

**Storage — haftada bir to'liq nusxa, boshqa kunlari o'zgarganlar** (avval har kecha butun papka arxivlanardi — 60 ta to'liq nusxa
diskni to'ldirardi). `storage_full_<vaqt>.tar.gz` (+ `.snar` — GNU tar ro'yxati, tiklashda kerak emas) — to'liq nusxa;
`storage_inc_<vaqt>.tar.gz` — shu to'liq nusxadan beri o'zgargan fayllar. Tiklash: eng yaqin to'liq nusxa + o'sha kungi `storage_inc`
(`RESTORE.md` §7). Saqlanadi: oxirgi `STORAGE_KEEP_FULLS` ta to'liq nusxa o'z kunlik fayllari bilan (standart 2 — taxminan 2 hafta);
eski formatdagi `storage_<vaqt>.tar.gz` (har kecha to'liq) ham to'liq nusxa hisoblanadi — yangi format bilan birinchi to'liq nusxa
olinishidan OLDIN ulardan faqat eng oxirgisi qoldiriladi (bo'shagan joy — bir necha o'n GB bo'lishi mumkin). Uzoqroq rasm/video
tarixi kerak bo'lsa — `STORAGE_KEEP_FULLS` ni oshiring yoki tashqi nusxada (`RCLONE_REMOTE`) saqlang.

Sozlash — cron qatorida `O'ZGARUVCHI=qiymat` ko'rinishida (`30 22 * * * KEEP_DAYS=30 RCLONE_REMOTE=… /usr/local/sbin/iqror-backup.sh >> …`;
`deploy.sh` / `full-deploy.sh` qatorni yangilaganda bu sozlamalar saqlanadi):

| O'zgaruvchi | Standart | Nima |
|---|---|---|
| `KEEP_DAYS` | `60` | `db_*`, `auth_*`, `storage_meta_*`, `secrets_*` necha kun saqlanadi |
| `STORAGE_FULL_DAYS` | `7` | storage to'liq nusxasi necha kunda bir olinadi (oradagi kunlar — faqat o'zgarganlar) |
| `STORAGE_KEEP_FULLS` | `2` | nechta storage to'liq nusxasi (o'z kunlik fayllari bilan) saqlanadi |
| `STORAGE_FULL` | — | `1` — shu safar storage to'liq nusxasi (masalan katta tozalashdan keyin) |
| `BACKUP_MIN_FREE_MB` | `1024` | zaxiradan keyin diskda kamida shuncha MB bo'sh qolishi kerak (aks holda — `❌`) |
| `SUPA_ENV` / `SRV_DIR` / `WEB_DIR` / `NGINX_SITE` / `UNIT_DIR` | `/opt/iqror/supabase/docker/.env` / `/opt/iqror` / `/var/www/iqror` / `/etc/nginx/sites-available/iqror` / `/etc/systemd/system` | sirlar yo'llari (server tuzilishi boshqacha bo'lsa) |
| `SECRETS_EXTRA` | — | qo'shimcha fayllar (bo'shliq bilan) |
| `BACKUP_GPG_RECIPIENT` | — | sirlar faylini gpg ochiq kaliti bilan shifrlash (`secrets_*.tar.gz.gpg`; yopiq kalit serverda EMAS — direktor kompyuterida) |
| `BACKUP_PASSFILE` | — | yoki parol fayli (600) bilan openssl aes-256 (`secrets_*.tar.gz.enc`; parolni server tashqarisida ham saqlang) |
| `RCLONE_REMOTE` | — | tashqi nusxa: `rclone copy` (shifrlangan «crypt» remote tavsiya etiladi; xato bo'lsa — ogohlantirish, lokal zaxira saqlanadi) |

Shifrlash so'ralgan-u, bajarilmasa (kalit/parol fayli yo'q) — sirlar fayli ochiq holda SAQLANMAYDI (ogohlantirish). Tashqi nusxa
sozlash: `sudo apt install -y rclone && sudo rclone config` (masalan Google Drive yoki S3 + ustidan «crypt»), so'ng cron qatorida
`RCLONE_REMOTE=iqrorcrypt:zaxira` (har kecha faqat shu kungi fayllar ketadi: storage — haftada bir to'liq nusxa, boshqa kunlari
o'zgarganlar). Har chorak tiklash mashqi — `RESTORE.md` §11 (haqiqiy Supabase'ga tiklash mashqi — §11.2).

## Serverdan tashqaridagi shifrlangan nusxa (`offsite.sh`, `restore.sh`, `offsite-setup.sh`)
Kuniga 3 marta (Toshkent 03:50, 13:00, 18:00) baza, hisoblar, sozlamalar; rasm-fayllar va kod esa faqat yangisi — serverda ochib
bo'lmaydigan qilib shifrlanadi, yuboriladi va yetib borgani hajm + MD5 bilan tekshiriladi. Bepul 15 GB li Google hisobiga mo'ljallangan (hajm jadvali — README'da). O'rnatish, himoya va mashq: `docs/zaxira/README.md`; tiklash: `RESTORE.md` §0;
hujumdan keyin: §12. Holat — admin «🩺 Tizim holati» («Tashqi nusxa»), Telegram (`auth/backup-alert.cjs`) va email (`docs/zaxira/qoriqchi.gs`).
Yuqoridagi `RCLONE_REMOTE` (ochiq holda yuboradi) buning o'rnini bosmaydi — yoqmang.

## Node paketlari (lockfile) — `deploy.sh` (audit 2026-12-15 A10-F6, 2026-12-17 R10-1/R10-2)
Xizmatlar paketlarni o'z kod papkasidan yuklaydi: umumiy `server/sb-admin.js` — `@supabase/supabase-js`'ni `/opt/iqror/server/node_modules`
dan (auth, to'lov, AI, Sheets — hammasi shu orqali), auth — `auth/node_modules`, AI — `@anthropic-ai/sdk`'ni `ai-assistant/node_modules`
dan. Versiyalar repo'dagi `server/`, `auth/`, `payments/`, `ai-assistant/` papkalaridagi `package-lock.json`'da QOTIRILGAN (sinovdan
o'tganlari: `@supabase/supabase-js` 2.119.2, `ws` 8.23.0, `@anthropic-ai/sdk` 0.68.0; `package.json`'da ham aniq versiya).
`deploy.sh` (2/7) har kod papkasida lockfile o'zgargan yoki o'rnatilgan paketlar lockfile'dan farq qilgan / yo'q bo'lsa
`npm ci --omit=dev --ignore-scripts` ni papka EGASI (`iqror`) nomidan, yonidagi vaqtinchalik papkaga (`.iqror-npm.new`) bajaradi va
versiyalarni tekshiradi — bazaga tegishdan OLDIN; yangi paketlar 6/7 da, xizmatlar qayta ishga tushishidan oldin bir zumda joyiga
qo'yiladi. Chiqishda har papka uchun `✓ … @supabase/supabase-js 2.119.2`. O'zgarmagan bo'lsa — hech narsa o'rnatilmaydi.
- `❌ … npm ci xato` — odatda serverdan `registry.npmjs.org` ga ulanish (yoki disk): baza, sayt, ishlab turgan paketlar O'ZGARMAGAN;
  tuzatib qayta ishga tushiring. `❌ Node v20 …` — `bash ~/iqror-repo/migration/deploy/node-upgrade.sh` (Node 24 LTS), so'ng deploy.
- Bir marta (birinchi shunday deploy'da) qo'lda o'rnatilgan eski `/opt/iqror/*/node_modules` (lockfile'siz, `^2.45.0` dan) lockfile'dagi
  aniq versiyalarga almashtiriladi — internet kerak. Repo'dagi `~/iqror-repo/node_modules` endi ishlatilmaydi (o'chirish mumkin).
- Dasturchi uchun — versiyani yangilash: papkadagi `package.json`'da aniq versiyani o'zgartiring, o'sha papkada
  `npm install --package-lock-only --ignore-scripts`, sinovlar, ikkala faylni commit qiling (`sb/_core.js`dagi brauzer versiyasi bilan bir xil).
Sinov: `node --test tests/deploy-restore.test.mjs` — soxta sudo / systemctl / docker / npm / crontab bilan: o'chirilgan xizmatlar kodi va
paketlari, `npm` xatosida baza o'zgarmasligi, paketlarni qayta o'rnatmaslik, root zaxira nusxasi va cron qatorini almashtirish,
`backup.sh` (avval tozalash, disk tekshiruvi, storage to'liq / kunlik nusxa va tiklash, sirlar ro'yxati).

## Sinovlar: deploy'dan oldin

- `bash tests/run-node.sh` — sahifa va server kodi (~10 s); `bash tests/run-node.sh joylash` — joylash, zaxira, tiklash skriptlari
  (~6 daqiqa, root); `bash migration/run-tests.sh` — baza zanjiri va SQL sinovlari (~2 daqiqa; faqat lokal PostgreSQL 16 da, jonli
  bazada o'zi rad etadi). Uchalasi ham o'tkazib yuborilgan sinovlarni sanab ko'rsatadi.
- GitHub'da har push'dan keyin shularning o'zi yuradi: repo sahifasi → **Actions** → «Sinovlar» (`.github/workflows/sinov.yml`; kalitsiz,
  joylamaydi). Deploy buyrug'i natijani KUTMAYDI: avval shu yerda commit yonidagi yashil belgini ko'ring, keyin buyruqni bering.

## Tashqi kuzatuv (UptimeRobot) va Telegram ogohlantirish
Server o'zini o'zi kuzatolmaydi (o'chib qolsa — xabar ham yubormaydi). Bepul tashqi xizmat (UptimeRobot yoki shunga o'xshash —
Better Stack, Freshping) har 5 daqiqada 4 manzilni tekshiradi:

| Manzil | Kutilgan javob |
|---|---|
| `https://<sayt>/` | 200 (sahifa) |
| `https://<sayt>/authapi/health` | 200 `ok` (kirish, SMS kod) |
| `https://api.<sayt>/pay/health` | 200 `ok` (Click/Uzum to'lovlari) |
| `https://api.<sayt>/ai/health` | 200 `{"ok":true…}` (AI yordamchi; o'rnatilmagan bo'lsa — qo'shmang) |

1. uptimerobot.com'da hisob oching (maktab emaili bilan) → «Add New Monitor» → turi **HTTP(s)**, manzil, interval **5 daqiqa**;
   ikkinchi manzil uchun «Keyword» turi (`ok` so'zi) ham mumkin. To'rtala manzilni qo'shing.
2. **Telegram — ikki kishiga** (masalan direktor va texnik xodim): kuzatuv xizmatining «Alert contacts / Integrations» bo'limida
   Telegram'ni tanlang — u bot havolasini beradi; HAR BIR odam o'z Telegram'ida shu havolani ochib «Start» bosadi (har biri alohida
   kontakt bo'lib qo'shiladi). Har monitorga ikkala kontaktni biriktiring. Sinov: monitorni bir daqiqaga «Pause»/noto'g'ri manzil
   qilib xabar kelishini tekshiring, so'ng qaytaring.
3. Xabar kelsa: admin panel → Sozlamalar → **🩺 Tizim holati** (qaysi xizmat qizil), serverda `systemctl status iqror-auth iqror-pay iqror-ai`,
   `sudo journalctl -u <xizmat> -n 50 --no-pager`. Ommaviy `/health` faqat «ok» qaytaradi — hech qanday ma'lumot ochilmaydi.

## Tozalash ishlari (OTP / login urinishlari) va jurnal (journald) hajmi
- `otp_codes` va `auth_login_attempts` jadvallari har ro'yxat/kirishda o'sadi; `app.otp_gc()` va `app.login_attempts_gc()` (bazada bor)
  1 kundan eski yozuvlarni o'chiradi. `full-deploy.sh` root crontab'ga kunlik qatorni O'ZI qo'shadi (22:50 server vaqti; marker
  `# iqror-auth-gc` — bor bo'lsa, izohga olingan bo'lsa ham, qayta qo'shilmaydi; o'rnatmaslik: `IQROR_NO_GC_CRON=1`). Qo'lda:
```bash
sudo sh -c '{ crontab -l 2>/dev/null | grep -av "iqror-auth-gc"; echo "50 22 * * * PATH=/usr/local/bin:/usr/bin:/bin:/snap/bin docker exec supabase-db psql -U postgres -d postgres -X -q -c '"'"'select app.otp_gc()'"'"' -c '"'"'select app.login_attempts_gc()'"'"' >/dev/null 2>&1 # iqror-auth-gc (OTP/login tozalash — full-deploy.sh)"; } | crontab - && crontab -l | grep iqror-auth-gc'
```
  Hozir bir marta tekshirish: `sudo docker exec supabase-db psql -U postgres -d postgres -c 'select app.otp_gc()' -c 'select app.login_attempts_gc()'`.
- **journald** (xizmatlar jurnali) diskni to'ldirmasin — 500 MB chegara:
```bash
sudo mkdir -p /etc/systemd/journald.conf.d && printf '[Journal]
SystemMaxUse=500M
' | sudo tee /etc/systemd/journald.conf.d/iqror.conf
sudo systemctl restart systemd-journald && journalctl --disk-usage
```
  Zaxira log'i (`/var/log/iqror-backup.log`) kichik — kuniga bir necha qator.

## nginx: mijoz IP'si, /authapi/ so'rov chegarasi, gzip (`nginx.conf.example`)
- `/authapi/`, `/pay/`, `/ai/` uchun `proxy_set_header X-Real-IP $remote_addr;` (va `X-Forwarded-For $remote_addr`) — auth-server
  OTP limitini HAQIQIY mijoz IP'si bo'yicha hisoblaydi (maktab IP'si — `auth/README.md`, `otpTrustedIps`).
- `limit_req_zone … zone=iqror_authapi rate=10r/s` (fayl boshida, http darajasi) + `/authapi/` ichida `limit_req … burst=20 nodelay` —
  OTP/login «bombardimon»ini tarmoq darajasida sekinlashtiradi (oshsa 429).
- GoTrue (audit 2026-12-15): fayl boshidagi `geo $iqror_gotrue_internal`, ikki `map` va `limit_req_zone iqror_gotrue_token` /
  `iqror_gotrue_mail` + api server{} ichidagi `location = /auth/v1/token` va `location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$`
  — sintetik email bilan GoTrue’ga to‘g‘ridan-to‘g‘ri parol tanlash va xat yuborishni IP bo‘yicha cheklaydi (daqiqasiga 6; navbat
  20 / 10; token yangilash va OPTIONS — cheklanmaydi). Server o‘zi (127.0.0.1, ::1) — istisno; auth-server `supabaseUrl` orqali
  (`https://api…`) kirsa — `geo` ga serverning TASHQI IP’sini yozing yoki `auth.gotrueUrl: "http://127.0.0.1:8000"` (auth/DEPLOY.md).
  GoTrue’ning o‘z limiti — Supabase docker-compose `auth` xizmatiga `GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For`.
- `gzip on` (server{} ichida — Ubuntu nginx.conf'idagi `gzip on;` bilan «duplicate» xatosi bermaydi): HTML, CSS, JS, JSON, SVG.
- Sayt `/authapi/` ga O'Z domenidan murojaat qiladi — `location /authapi/` sayt server{} blokida ham bo'lishi kerak (namunada bor).
- Qo'llash: namunadan kerakli qatorlarni `/etc/nginx/sites-available/iqror` ga ko'chiring → `sudo nginx -t && sudo systemctl reload nginx`.
  GoTrue bandlarini (0b va ikki joy) `server-1215.sh` o'zi qo'shadi (pastdagi bo'lim).

## Deploy'dan keyingi server qadamlari — `server-1215.sh` (reliz 58, audit 2026-12-15)
```bash
bash ~/iqror-repo/deploy.sh                                   # avval deploy (baza relizi 58 yoki yangiroq)
bash ~/iqror-repo/migration/deploy/server-1215.sh --check     # faqat tekshiradi — hech narsa o'zgarmaydi
bash ~/iqror-repo/migration/deploy/server-1215.sh             # rejani ko'rsatadi, «ha» deyilsa bajaradi
```
sudo'SIZ ishga tushiriladi (kerakli joyda o'zi `sudo` so'raydi). Qadamlar (har biri mustaqil; qayta ishga tushirish xavfsiz —
bajarilgani «allaqachon» deb o'tkaziladi):
1. **auth `gotrueUrl`** — `config.json` → `"auth": {"gotrueUrl": "http://127.0.0.1:8000"}` (faqat Kong javob bersa), zaxira
   `config.json.bak-1215-<vaqt>`, `iqror-auth` qayta ishga tushadi; `/health` javob bermasa — config qaytariladi.
2. **nginx** — `nginx -T` (yuklangan sozlama) dan API (`supabaseUrl` xosti; sayt bilan bir domen bo'lishi ham mumkin) server{}
   bloki topiladi. nginx'ning o'z joy tanlash qoidasi bo'yicha `/auth/v1/token` va `/auth/v1/signup` HOZIR qaysi joyga tushishi
   aniqlanadi — o'sha joy shablon: `location /auth/`, `/auth/v1/`, `^~ /auth/` (bunda regex tekshirilmaydi — xat yo'llari olti ANIQ
   joy), regex (`location ~ ^/auth/v1/(.*)$` — Supabase hujjati ko'rinishi; yangi joylar undan OLDIN), eski `location /`. Proksi
   sozlamalari aynan ko'chiriladi (`include` ham; `proxy_pass http://h:p/auth/` kabi aynan bir xil URI — URI'siz). Sayt fayli
   boshiga 0b bo'limi (`geo` — 127.0.0.1, ::1, `hostname -I` va API xostining DNS manzillari — istisno). Zaxira —
   `/etc/nginx/iqror-zaxira-1215/`; `nginx -t` → reload → API javoblari (health, token, OPTIONS, rest) o'zgarishdan oldingisi bilan
   solishtiriladi — farq bo'lsa fayl qaytariladi. CDN / tashqi proksi ortida yoki joy tanilmasa (URI'li / o'zgaruvchili
   `proxy_pass`, ichki blok, bir nechta fayl …) — o'zgartirmaydi; ogohlantirishda SABAB va server{} dagi joylar ro'yxati (maxfiy
   qiymatsiz) — shuni yuborsangiz, moslab beriladi.
3. **GoTrue** — faqat 1-band amalda bo'lsa: `docker-compose.override.yml` ga (bor bo'lsa — MAVJUDIGA bitta qator, izohlar va
   tartib saqlanadi; zaxira `…override.yml.bak-1215-<vaqt>`) `GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For`. Yozishdan OLDIN
   `docker compose config --format json` bilan tekshiriladi: natija joriy holatdan FAQAT shu kalit bilan farq qilishi, mavjud
   override auth'ni boshqa jihatdan o'zgartirmasligi shart (aks holda — tegmaydi, farqli kalit NOMLARINI aytadi). So'ng FAQAT
   auth konteyneri qayta yaratiladi (`up -d --no-deps --pull never`); obraz versiyasi o'zgarmasligi tekshiriladi; IP o'zgarsa Kong
   qayta ishga tushiriladi (DNS keshi); GoTrue ishlamasa — override avvalgi holatiga qaytarilib, konteyner avvalgidek qayta
   yaratiladi. Override boshqa xizmatlarni ham o'zgartirsa (hali qo'llanmagan) — eslatma beradi.
4. **Begona telefon qatorlari** — faqat o'qiydi (auth-server qoidasi: kanonik telefon faqat sintetik email egasiga); ro'yxat
   `~/iqror-telefon-tekshiruv-<vaqt>.txt` (0600; `--check` faqat sanaydi, fayl yaratmaydi) — chatga yubormang; tozalash —
   Direktor qarori bilan (`auth/README.md`).
5. **Node** — 22 dan eski bo'lsa `node-upgrade.sh` (alohida ham ishga tushiriladi, `--check` / `--yes`): faqat NodeSource apt
   orqali o'rnatilgan bo'lsa; eski paket (`apt-get download`) va ombor fayli — `/var/backups/iqror-node-<vaqt>/`; ombor
   `node_24.x` → `apt-get install nodejs` → ishlab turgan `iqror-*` xizmatlari birma-bir qayta ishga tushirilib tekshiriladi
   (auth / pay / ai — `/health`, sheets — qayta-qayta yiqilmayaptimi); biror narsa ishlamasa — eski paket (`dpkg -i`) va ombor
   qaytariladi, xizmatlar qayta ishga tushiriladi. Node 24 LTS — 2028-04 gacha qo'llab-quvvatlanadi; barcha Node sinovlari
   Node 24 da o'tgan. Keyin `iqror-*` holati.

Maxfiy qiymatlar ekranga chiqmaydi (anon kalit — 0600 vaqtinchalik faylda; compose natijasidan faqat kalit nomlari).
Sinov: `node --test tests/server-1215.test.mjs` — 37 ta (nginx yordamchisi va turli `/auth/` ko'rinishlari, `nginx -t`, jonli
chegara, override qo'shish va tekshiruvi, `node-upgrade.sh`, skript oxirigacha — soxta sudo/systemctl/docker/apt bilan; orqaga
qaytarish holatlari).

## Xizmat papkasi (WorkingDirectory) — deploy yangi server kodini ishga tushirishi uchun
`deploy.sh` kodni **`~/iqror-repo`** da yangilaydi (git). Namuna unit'lar (`iqror-*.service`) esa
`WorkingDirectory=/opt/iqror` dan ishlaydi. Shuning uchun `deploy.sh` (6-bosqich) har xizmatning
`WorkingDirectory`'sini tekshiradi: u repo bo'lmasa va server kodi papkasiga o'xshasa (`payments/`, `ai-assistant/`
yoki `auth/` bor) — **server kodini o'sha papkaga ham yozadi** (faqat git'dagi fayllar: `ai-assistant payments server sb auth`).
`config.json`, `backups/`, `supabase/` va boshqa fayllar **tegilmaydi** (`node_modules` — lockfile bo'yicha, yuqoridagi «Node paketlari»; egasi va ruxsatlari ham — maxfiy
`config.json`'ni 0600 qilib qo'ygan bo'lsangiz, shunday qoladi); yangi/yangilangan kod fayllari `payments/` papkasi egasi nomidan
yoziladi (ruxsatlari 0644/0755 — tizim umask'iga bog'liq emas), mavjud papkalarning egasi/ruxsati o'zgarmaydi; yo'q papkalar
(birinchi marta `auth/`, `sb/`) shu egasi nomiga yaratiladi. Bularning hammasi **bazaga tegishdan OLDIN** (2-bosqichda, `sudo`
bilan — `/opt/iqror` 0750 bo'lsa ham) tekshiriladi: egasi yoza olmaydigan kod papkasi (masalan qo'lda `sudo cp -r` qilingan root
egali `server/`) yoki server kodiga o'xshamaydigan `WorkingDirectory` bo'lsa — deploy **boshlanmaydi** va tuzatish buyrug'ini
ko'rsatadi (`sudo chown -R iqror:iqror …` yoki `sudo chmod o+x /opt/iqror`). Hech narsa qilish shart emas — deploy chiqishida
«… kodi /opt/iqror dan ishlaydi — server kodi o'sha yerga ham yozilmoqda» qatorini ko'rasiz.

O'chirilgan (disabled, masklanmagan) xizmatning kodi va paketlari ham yangilanadi, lekin u qayta ishga TUSHIRILMAYDI (zaxiradan
tiklashda unit'lar avval o'chiq holda qo'yiladi — `RESTORE.md` §8); uning papkasidagi muammo faqat ogohlantirish beradi.

Tekshirish (ixtiyoriy): `systemctl show -p WorkingDirectory iqror-pay` va deploy'dan keyin
`sudo journalctl -u iqror-pay -n 20 --no-pager` (xatosiz ishga tushganini ko'rish).

> ⚠️ Unit'larni `WorkingDirectory=/home/<siz>/iqror-repo` ga o'zgartirmang va `/opt/iqror` ni ko'chirmang/symlink
> qilmang: `User=iqror` uy papkangizni o'qiy olmaydi (Ubuntu'da 0750) — xizmatlar ishga tushmay qoladi; `/opt/iqror`
> ichida esa zaxiralar (`backup.sh`) va Supabase fayllari bo'lishi mumkin.
