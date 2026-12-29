# Zaxiradan tiklash (RESTORE) — server yo'qolsa yoki buzilsa

Bu hujjat `backup.sh` olgan zaxiradan maktab tizimini **yangi (bo'sh) serverda** qayta qurish tartibi. Buyruqlar Ubuntu
serverda, oddiy foydalanuvchidan (`ubuntu`), kerakli joyda `sudo` bilan. **Avval mashq qiling** (pastda «Har chorak mashq»):
haqiqiy avariya kuni birinchi marta o'qiladigan yo'riqnoma ishlamay qolishi mumkin.

> ⚠️ Zaxira fayllarida shaxsiy ma'lumot (JSHSHIR, telefon, manzil), parol xeshlari va kalitlar bor. Ularni faqat root
> o'qiydigan joyda (600) saqlang, ochiq kanallarga (Telegram, email) yubormang. Tiklash tugagach vaqtinchalik papkalarni o'chiring.

Maqsad (RTO — tizim qancha vaqtda qayta ishlaydi): **4 soat** ichida. Haqiqiy natijani pastdagi jadvalga yozing.

## 0. Tashqi (shifrlangan) to'plamdan tiklash — eng qisqa yo'l
Server yo'qolgan yoki unga ishonib bo'lmasa — shu yo'l. Kerak: oxirgi yaxshi `iqror-set_<vaqt>.tar.age` (baza, hisoblar, sozlamalar, cron ro'yxati), shu
himoyalangan papkadagi hamma `iqror-fayl_…` (rasm va fayllar) va oxirgi `iqror-kod_…` (sayt kodi, GitHub ishlamasa ham), **yopiq kalit** (kalit egasida)
va yangi toza server. Hammasi BITTA papkaga; yetishmasa yoki ortig'i bo'lsa — `open` o'zi aytadi / tashlab ketadi. Rasmlar yuklanishini kutib
bo'lmasa — `open` oxiriga `--fayllarsiz` qo'shing: baza bilan sayt ochiladi, fayllar keyin.
```bash
sudo apt install -y age python3 && sudo install -d -m 700 /root/tiklash      # iqror-*.age fayllar va kalitni shu papkaga qo'ying (600)
# restore.sh — repo'dan (2-band 5-qadam); GitHub bo'lmasa — `iqror-kod_…` ichidagi kod.tar.gz dan
sudo bash ~/iqror-repo/migration/deploy/restore.sh open /root/tiklash/iqror-set_<vaqt>.tar.age /root/tiklash/kalit.txt /root/tiklash/ochiq
sudo rm /root/tiklash/kalit.txt                                              # kalit serverda qolmasin
```
So'ng: **2-band** (server), **3–4-band** (sozlamalar, Supabase; arxiv — `/root/tiklash/ochiq/secrets_….tar.gz`; **hujumdan keyin — 12-band**:
eski kalitlar qo'yilmaydi), keyin 5–7-bandlar o'rniga BITTA buyruq va 8–9-bandlar:
```bash
sudo bash ~/iqror-repo/migration/deploy/restore.sh data /root/tiklash/ochiq  # baza + hisoblar + fayllar; oxirida har jadval nusxa bilan solishtiriladi
```
`data` faqat bo'sh bazaga yozadi (jadval bo'lsa — to'xtaydi). 2026-12-26 da haqiqiy Supabase konteynerlarida (Postgres 15.8, GoTrue, Storage)
sinalgan: 164 jadval aynan teng, eski parol bilan kirish ishladi, fayllar aynan mos ochildi. Jonli serverdagi nusxa bilan — hali sinalmagan (11-band).

## 1. Kerakli fayllar (bir xil vaqt belgisi `<vaqt>`, masalan `20261031_223001`)

| Fayl | Ichida | Kerak bo'ladi |
|---|---|---|
| `db_<vaqt>.sql.gz` | maktab ma'lumoti: `public` + `app` sxemalari (jadvallar, funksiyalar, RLS, ma'lumot) | 5-qadam |
| `auth_<vaqt>.sql.gz` | kirish hisoblari (`auth` sxemasi, parol xeshlari; seans/token ma'lumotisiz) | 6-qadam |
| `storage_meta_<vaqt>.sql.gz` | rasm/video yozuvlari (`storage.buckets`, `storage.objects`) | 7-qadam |
| `storage_full_<F>.tar.gz` | rasm/video fayllarining TO'LIQ nusxasi (haftada bir; `<F>` — `<vaqt>` dan keyin bo'lmagan eng yaqin to'liq nusxa) | 7-qadam |
| `storage_inc_<vaqt>.tar.gz` | `<F>` dan `<vaqt>` gacha O'ZGARGAN fayllar (to'liq nusxa kuni bo'lsa — yo'q, kerak ham emas) | 7-qadam |
| `secrets_<vaqt>.tar.gz` (`.gpg` / `.enc`) | Supabase `.env` va docker compose fayllari (`docker-compose.yml`, `docker-compose.override.yml`, `volumes/api/kong.yml`), `auth`/`payments`/`ai-assistant` `config.json`, `sb-config.js`, nginx sayt sozlamasi, `iqror-*.service` | 3-qadam |

Eski formatdagi zaxirada (2026-12 gacha) storage — bitta fayl: `storage_<vaqt>.tar.gz` (har kecha to'liq nusxa).
Joyi: serverda `/opt/iqror/backups` (root, 700 — fayllarni `sudo` bilan o'qing; server butunlay yo'qolgan bo'lsa — tashqi nusxa:
`RCLONE_REMOTE`, kompyuter/disk). Eng oxirgi to'liq to'plamni tanlang (`backup OK` yozilgan va undan keyin `❌` qatori bo'lmagan kun:
`/var/log/iqror-backup.log`). Butunligini tekshiring (`F` — 7-qadamdagi buyruq bilan topiladi):
```bash
cd /joy/zaxira && for f in db_<vaqt>.sql.gz auth_<vaqt>.sql.gz storage_meta_<vaqt>.sql.gz storage_full_<F>.tar.gz storage_inc_<vaqt>.tar.gz; do sudo test -f "$f" || { echo "YO'Q $f"; continue; }; sudo gzip -t "$f" && echo "OK $f"; done
sudo gzip -dc db_<vaqt>.sql.gz | tail -n 3      # «PostgreSQL database dump complete» bo'lishi shart
```
Shifrlangan sirlar fayli uchun KALIT kerak: `.gpg` — yopiq gpg kaliti (serverda emas — direktor kompyuteri/USB'da saqlanadi),
`.enc` — `BACKUP_PASSFILE`dagi parol (u ham server tashqarisida saqlanishi shart). Kalit yo'qolsa — sirlarni tiklab bo'lmaydi.

## 2. Yangi serverni tayyorlash
1. Ubuntu 22.04/24.04, `docker` (compose v2), `git`, `nginx`, `certbot`, `cron`, GNU `tar`, `gzip` — `../supabase-setup.md` §1.
2. **Node.js 24 LTS** (kamida 22: xizmatlar ishlatadigan `@supabase/supabase-js` 2.119 Node 22+ ni talab qiladi; xizmatlar
   `/usr/bin/node` ni ishlatadi — Ubuntu omboridagi eski `nodejs` EMAS). NodeSource ombori, `npm` shu paket bilan keladi:
   ```bash
   curl -fsSL https://deb.nodesource.com/setup_24.x -o /tmp/nodesource_setup.sh && sudo -E bash /tmp/nodesource_setup.sh && sudo apt-get install -y nodejs
   /usr/bin/node -v && npm -v          # v24.x va npm versiyasi
   ```
   (Ishlab turgan eski serverda Node 20 bo'lsa — `bash ~/iqror-repo/migration/deploy/node-upgrade.sh`.)
3. Domen A-yozuvlarini yangi IP'ga o'tkazing (DNS tarqalishi vaqt oladi — birinchi qilinadigan ish).
4. Xizmat foydalanuvchisi va papkalar — **egasi `iqror`** (deploy kodni va node paketlarini papka egasi nomidan yozadi; root egali
   papkaga yoza olmaydi):
   ```bash
   sudo useradd -r -m -d /opt/iqror -s /usr/sbin/nologin iqror          # bor bo'lsa — o'tkazing
   sudo chown iqror:iqror /opt/iqror && sudo chmod 0750 /opt/iqror
   for d in auth payments ai-assistant server sb sheets; do sudo install -d -o iqror -g iqror -m 0755 /opt/iqror/$d; done
   sudo install -d -m 0700 /opt/iqror/backups && sudo install -d -m 0755 /var/www/iqror
   sudo ls -la /opt/iqror        # auth payments … — iqror iqror; backups — root
   ```
5. Repo — **jonli branch bilan** (`-b` shart: asosiy `main` branch eski, unda `restore.sh` yo'q):
   ```bash
   cd ~ && git clone -b claude/iqror-med-school-impl-iqdntl https://github.com/Abuali223/Zakariya.git iqror-repo
   ls ~/iqror-repo/migration/deploy/restore.sh        # chiqishi shart
   ```

## 3. Sirlar va Supabase sozlamalari
```bash
sudo install -d -m 700 /root/iqror-restore
# shifrlanmagan:
sudo tar -xzf secrets_<vaqt>.tar.gz -C /root/iqror-restore
# gpg bilan shifrlangan (yopiq kalit import qilingan kompyuterda yoki serverda):
gpg --decrypt secrets_<vaqt>.tar.gz.gpg | sudo tar -xzf - -C /root/iqror-restore
# parol fayli bilan (openssl):
sudo sh -c 'openssl enc -d -aes-256-cbc -pbkdf2 -pass file:/root/backup-pass -in secrets_<vaqt>.tar.gz.enc | tar -xzf - -C /root/iqror-restore'
sudo find /root/iqror-restore -type f      # fayllar asl yo'llari bilan: opt/iqror/..., <supabase>/docker/..., etc/nginx/..., etc/systemd/system/...
```
Supabase eski serverdagi papkaga qo'yiladi (masalan `/opt/iqror/supabase/docker` yoki `/home/ubuntu/supabase/docker` — sirlar
arxividagi `.env` yo'li). Shu papkani aniqlab, Supabase'ni o'sha yerga klonlang (imkon bo'lsa eski server bilan bir xil versiya;
zaxiradagi `docker-compose.yml` ham eski image versiyalarini saqlaydi):
```bash
SD=$(sudo find /root/iqror-restore -path '*/docker/.env' | head -n 1 | sed -e 's#^/root/iqror-restore##' -e 's#/\.env$##'); echo "Supabase papkasi: $SD"
sudo git clone --depth 1 https://github.com/supabase/supabase "$(dirname "$SD")"
```
Joy-joyiga qo'ying (BITTA root qobig'ida — `/root/iqror-restore` faqat root'ga ochiq, oddiy foydalanuvchi qobig'idagi `[ -f … ]` va
`*` u yerni ko'rmaydi). `.env`, compose fayllari va `kong.yml` — eski kalitlar bilan (saytdagi `sb-config.js` va xizmatlar `config.json`idagi
kalitlar o'zgarmasdan ishlaydi); `config.json` — `iqror` egaligida (600); unit'lar — qo'yiladi, lekin hali YOQILMAYDI (8-qadamda):
```bash
sudo env SD="$SD" bash <<'EOF'
set -e; R=/root/iqror-restore
install -m 600 "$R$SD/.env" "$SD/.env"
for f in docker-compose.yml docker-compose.override.yml volumes/api/kong.yml; do [ -f "$R$SD/$f" ] && install -D -m 644 "$R$SD/$f" "$SD/$f"; done
for s in auth payments ai-assistant sheets; do for f in config.json google-key.json; do
  [ -f "$R/opt/iqror/$s/$f" ] && install -o iqror -g iqror -m 600 "$R/opt/iqror/$s/$f" "/opt/iqror/$s/$f"; done; done
[ -f "$R/var/www/iqror/sb/sb-config.js" ] && install -D -m 644 "$R/var/www/iqror/sb/sb-config.js" /var/www/iqror/sb/sb-config.js
[ -f "$R/etc/nginx/sites-available/iqror" ] && install -m 644 "$R/etc/nginx/sites-available/iqror" /etc/nginx/sites-available/iqror
install -m 644 "$R"/etc/systemd/system/iqror-*.service /etc/systemd/system/ && systemctl daemon-reload
ls -la /opt/iqror/*/config.json; ls /etc/systemd/system/iqror-*.service
EOF
```
Xizmatlar kodi papkasi boshqa bo'lsa (unit'dagi `WorkingDirectory`, odatda `/opt/iqror`) — `config.json` o'sha papkaga.
Zaxirada «topilmadi» deb yozilgan fayl bo'lsa (`/var/log/iqror-backup.log` — `sirlar: topilmadi`) — o'sha faylni
`config.example.json`dan qo'lda to'ldiring (kalitlarni tegishli kabinetdan: Eskiz, Click/Uzum, Anthropic). `docker-compose.yml`
zaxirada bo'lmasa — klondagisi qoladi; `docker-compose.override.yml` bo'lmasa — `server-1215.sh` uni keyin qayta qo'shadi.

## 4. Supabase'ni ishga tushirish
```bash
sudo sh -c 'cd "$1" && docker compose up -d && docker compose ps' _ "$SD"     # hammasi running/healthy (papka /opt/iqror ichida bo'lsa — faqat root kira oladi)
```

## 5. Baza (maktab ma'lumoti: public + app)
Faqat **yangi, bo'sh** bazaga (unda `public` jadvallari yo'q — deploy.sh hali ishga tushirilmagan). Supabase'da `postgres` rol
superuser EMAS, `public` sxemasi va bazaning o'zi esa boshqa rolniki (`supabase_admin`): zaxiradagi `public` sxemasini yaratish/egasi,
sxema izohi (`COMMENT ON SCHEMA public`) va standart huquqlar (`ALTER DEFAULT PRIVILEGES …`) qatorlarini `postgres` bajara olmaydi —
ular olib tashlanadi (Supabase sxemani o'zi yaratgan; huquqlarni 8-qadamdagi `deploy.sh` zanjiri qayta o'rnatadi). Tiklash BITTA
tranzaksiyada (`-1`): biror qator xato bersa — hech narsa yozilmaydi (yarim tiklangan baza qolmaydi), sababni tuzatib aynan shu
buyruqni qayta ishga tushirish mumkin:
```bash
sudo gzip -dc db_<vaqt>.sql.gz | sed -e '/^CREATE SCHEMA public;$/d' -e '/^ALTER SCHEMA public OWNER TO /d' -e '/^COMMENT ON SCHEMA public IS /d' -e '/^ALTER DEFAULT PRIVILEGES /d' \
  | sudo docker exec -i supabase-db psql -U postgres -d postgres -X -q -1 -v ON_ERROR_STOP=1
sudo docker exec supabase-db psql -U postgres -d postgres -At -c 'select count(*) from public.students' -c 'select count(*) from public.users'
```
Xato chiqsa (`already exists` — baza bo'sh emas; `must be owner` / `permission denied` — yangi Supabase versiyasi boshqa qator
qo'shgan) — TO'XTANG va maslahatlashing (baza o'zgarmagan; 11-band 2-mashq aynan shuni oldindan ushlaydi).
Eslatma: tiklashda Supabase'ning standart huquqlari (anon/authenticated'ga keng GRANT) qaytib qoladi — 8-qadamdagi `deploy.sh`
migratsiya zanjirini qayta qo'llab, ularni asl holiga keltiradi (RLS esa tiklangan zahotiyoq ishlaydi). Shuning uchun 8-qadamni
o'tkazib yubormang.

## 6. Kirish hisoblari (xodim va ota-ona loginlari, parollar)
Yangi Supabase `auth` jadvallarini o'zi yaratgan (bo'sh). Zaxira avval VAQTINCHALIK bazaga yuklanadi, so'ng undan faqat
foydalanuvchilar ma'lumoti asosiy bazaga ko'chiriladi (qayta ishga tushirsa ham takrorlanmaydi). Egalik va boshqa rollarning standart
huquqlari qatorlari (`postgres` ularni o'zgartira olmaydi) olib tashlanadi:
```bash
sudo docker exec supabase-db createdb -U postgres iqror_restore_tmp
sudo gzip -dc auth_<vaqt>.sql.gz | sed -e '/^ALTER .* OWNER TO /d' -e '/^ALTER DEFAULT PRIVILEGES /d' | sudo docker exec -i supabase-db psql -U postgres -d iqror_restore_tmp -X -q -1 -v ON_ERROR_STOP=1
sudo docker exec supabase-db sh -c 'pg_dump -U postgres -d iqror_restore_tmp --data-only --column-inserts --on-conflict-do-nothing --table=auth.users --table=auth.identities | psql -U postgres -d postgres -X -q -1 -v ON_ERROR_STOP=1'
sudo docker exec supabase-db dropdb -U postgres iqror_restore_tmp
sudo docker exec supabase-db psql -U postgres -d postgres -At -c 'select count(*) from auth.users'
sudo sh -c 'cd "$1" && docker compose restart auth' _ "$SD"
```
Seanslar tiklanmaydi (ataylab) — hamma bir marta qayta kiradi. Bloklangan hisoblar bloklangan holicha qoladi (`users.status`).

## 7. Rasm va videolar (storage)
Avval yozuvlar (metama'lumot), keyin fayllar. Fayllar zaxirasi (2026-12 dan): haftada bir **to'liq nusxa** `storage_full_<F>.tar.gz`
va boshqa kunlari **shu to'liq nusxadan beri o'zgarganlar** `storage_inc_<vaqt>.tar.gz` (har biri to'liq nusxaga nisbatan — oraliq
kunlarnikilar kerak EMAS). Tiklash = `<vaqt>` dan keyin bo'lmagan eng yaqin to'liq nusxa + `<vaqt>` kungi o'zgarishlar fayli
(bo'lsa). `--listed-incremental=/dev/null` bilan ochilganda o'chirilgan fayllar ham o'chiriladi — papka zaxira vaqtidagidek bo'ladi
(shuning uchun faqat yangi, bo'sh storage papkasiga):
```bash
sudo gzip -dc storage_meta_<vaqt>.sql.gz | sudo docker exec -i supabase-db psql -U postgres -d postgres -X -q -1 -v ON_ERROR_STOP=1
sudo sh -c 'cd "$1" && docker compose stop storage' _ "$SD"
V="$SD/volumes/storage"      # storage boshqa joyda bo'lsa: sudo docker inspect supabase-storage (Mounts → /var/lib/storage)
cd /joy/zaxira
F=$(sudo ls | grep -E '^storage_full_[0-9]{8}_[0-9]{6}\.tar\.gz$' | sort | awk '$0 <= "storage_full_<vaqt>.tar.gz"' | tail -n 1); echo "to'liq nusxa: $F"
sudo tar --xattrs --xattrs-include='user.*' --listed-incremental=/dev/null -xzf "$F" -C "$V"
sudo test -f storage_inc_<vaqt>.tar.gz && sudo tar --xattrs --xattrs-include='user.*' --listed-incremental=/dev/null -xzf storage_inc_<vaqt>.tar.gz -C "$V"
sudo sh -c 'cd "$1" && docker compose start storage' _ "$SD"
```
⚠️ Supabase Storage har faylning turini faylning kengaytirilgan atributida saqlaydi (`user.supabase.content-type`). 2026-12-26 gacha olingan
arxivlarda u YO'Q: qo'lda ochilgan fayl diskda bor, lekin sayt uni ocholmaydi (HTTP 500). `restore.sh data` buni bazadagi yozuvdan o'zi
tuzatadi — shuning uchun qo'lda emas, shu buyruq bilan tiklang.
Eski formatdagi zaxira (bitta `storage_<vaqt>.tar.gz`): `sudo tar -xzf storage_<vaqt>.tar.gz -C "$V"` (yuqoridagi ikki `tar` o'rniga).

## 8. Server kodi, node paketlari, sayt va xizmatlar
`deploy.sh` unit'lar hali o'chiq (disabled) bo'lsa ham ularning **kodini** `/opt/iqror` ga yozadi va **node paketlarini** repo'dagi
`package-lock.json` bo'yicha (`npm ci`, sinovdan o'tgan aniq versiyalar: `@supabase/supabase-js` 2.119.2 …) `iqror` nomidan
`/opt/iqror/{server,auth,payments,ai-assistant}/node_modules` ga o'rnatadi — xizmatlar shundan keyingina yoqiladi. Chiqishda
«xizmati o'chirilgan … kodi va node paketlari baribir yangilanadi» va har papka uchun «✓ … @supabase/supabase-js 2.119.2» qatorlari bo'ladi.
```bash
cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration
bash deploy.sh        # migratsiyalar (tiklangan bazaga ham xavfsiz), sayt, /sb, server kodi + node paketlari -> /opt/iqror, zaxira skriptining root nusxasi
sudo systemctl enable --now iqror-auth iqror-pay iqror-ai          # iqror-sheets ham tiklangan bo'lsa — uni ham qo'shing
sleep 5 && systemctl is-active iqror-auth iqror-pay iqror-ai        # hammasi: active
sudo ln -sf /etc/nginx/sites-available/iqror /etc/nginx/sites-enabled/iqror && sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d <sayt> -d www.<sayt> -d api.<sayt>      # SSL sertifikatlari zaxirada yo'q — qayta olinadi
bash migration/deploy/full-deploy.sh   # kunlik zaxira (/usr/local/sbin/iqror-backup.sh) va OTP/login tozalash cron'larini o'rnatadi, hammasini tekshiradi
sudo crontab -l | grep -E 'iqror-backup\.sh|iqror-auth-gc'          # ikkala qator bor
```
`deploy.sh` to'xtasa: `❌ Node v… — … Node 22+ ni talab qiladi` — 2-qadamdagi Node 24; `❌ … npm ci xato` — serverdan
`registry.npmjs.org` ga internet (baza va sayt o'zgarmagan, qayta ishga tushiring); `❌ Xizmat kodi papkasiga «…» yoza olmaydi` —
2-qadam 4-banddagi `chown`/`install -d` buyruqlari. `full-deploy.sh` oxirgi qatori `✅` (yoki `⚠️ … «!!»` — `!!` qatorlarini ko'ring).

## 9. Tekshirish ro'yxati (hammasi ✓ bo'lmaguncha «tiklandi» demang)
- ☐ `systemctl is-active iqror-auth iqror-pay iqror-ai` — hammasi `active`; `sudo crontab -l` — `/usr/local/sbin/iqror-backup.sh` (22:30)
  va `iqror-auth-gc` (22:50) qatorlari bor
- ☐ `curl -s https://<sayt>/authapi/health` → `ok`; `curl -s https://api.<sayt>/pay/health` → `ok`; `…/ai/health` → `{"ok":true…}`
- ☐ Admin panel: direktor kiradi; **Sozlamalar → 🩺 Tizim holati** — qizil qator yo'q (zaxira qatori ertasi kungacha qizil bo'lishi mumkin)
- ☐ O'quvchilar, xodimlar soni zaxira vaqtidagi bilan bir xil; oxirgi to'lov va hisob-fakturalar zaxira vaqtiga mos
- ☐ Ota-ona telefon+parol bilan kiradi va farzandini ko'radi; o'qituvchi o'z sinfini ko'radi
- ☐ Rasmlar (o'quvchi surati, sayt rasmlari) ochiladi
- ☐ OTP SMS keladi (o'z raqamingiz bilan «Parolni tiklash»); «Qarzdorlar → Eslatma» ko'rib chiqish oynasi ochiladi
- ☐ Click/Uzum kabinetida webhook manzili yangi serverga ishlayapti (sinov to'lovi yoki provayder tekshiruvi)
- ☐ Ertasi kuni: `sudo tail -n 3 /var/log/iqror-backup.log` — `backup OK` (`storage (to‘liq nusxa…)`), undan keyin `❌` yo'q; tashqi
  kuzatuv (UptimeRobot) yashil
- ☐ `/root/iqror-restore` va vaqtinchalik nusxalar o'chirildi: `sudo rm -rf /root/iqror-restore`

## 10. RTO jurnali (har mashq va har haqiqiy tiklashdan keyin to'ldiring)

| Sana | Kim | Turi (mashq / haqiqiy) | Boshlandi | Tugadi | RTO (daqiqa) | Muammo / izoh |
|---|---|---|---|---|---|---|
| | | | | | | |

## 11. Har chorak mashq (30 daqiqa, ishlayotgan tizimga tegmaydi)
**Tez yo'li:** `sudo bash ~/iqror-repo/migration/deploy/restore.sh drill` — eng yangi zaxirani vaqtinchalik bazaga tiklaydi (hisoblar ham), har
jadvaldagi qatorlar sonini nusxa bilan (aynan teng bo'lishi shart) va jonli baza bilan solishtiradi, faqat o'zi yaratgan `iqror_drill_…`
bazasini o'chiradi. Oxirgi qator `✓ MASHQ O'TDI` bo'lsin — 10-banddagi jadvalga yozing. Tashqi to'plam va yopiq kalitni ham sinang:
kompyuterda `age -d -i kalit.txt iqror-set_….tar.age > sinov.tar` xatosiz ochilsin (so'ng `sinov.tar` ni o'chiring). Qo'lda, batafsil:
1. **Baza zaxirasi o'qiladimi** — ishlayotgan serverda VAQTINCHALIK bazaga yuklab ko'rish (asosiy bazaga tegmaydi). Bu mashq
   fayl butunligini va ma'lumot sonlarini tekshiradi, lekin egalik muammolarini USHLAMAYDI (`iqror_drill`ni `postgres` o'zi yaratadi —
   uning `public` sxemasi ham `postgres`niki); ular uchun — 2-mashq:
```bash
F=$(sudo ls -t /opt/iqror/backups/db_*.sql.gz | head -n 1); echo "$F"
sudo docker exec supabase-db createdb -U postgres iqror_drill
sudo docker exec supabase-db psql -U postgres -d iqror_drill -q -c 'create schema if not exists extensions; create extension if not exists pgcrypto with schema extensions'
sudo gzip -dc "$F" | sed -e '/^CREATE SCHEMA public;$/d' -e '/^ALTER SCHEMA public OWNER TO /d' -e '/^COMMENT ON SCHEMA public IS /d' -e '/^ALTER DEFAULT PRIVILEGES /d' \
  | sudo docker exec -i supabase-db psql -U postgres -d iqror_drill -X -q -1 -v ON_ERROR_STOP=1 && echo "MASHQ: baza zaxirasi OK"
sudo docker exec supabase-db psql -U postgres -d iqror_drill -At -c 'select count(*) from public.students' -c 'select max("createdAt") from public.payments'
sudo docker exec supabase-db psql -U postgres -d postgres -At -c 'select count(*) from public.students'     # jonli baza bilan solishtiring
sudo docker exec supabase-db dropdb -U postgres iqror_drill
```
2. **Haqiqiy nishonga tiklash** (yiliga kamida bir marta va HAR Supabase versiyasi yangilangandan keyin): ALOHIDA vaqtinchalik
   Supabase'da (soatbay to'lanadigan bo'sh VPS yoki Docker'li kompyuter; ishlayotgan serverda EMAS — portlar to'qnashadi) uning
   **haqiqiy `postgres` bazasiga** 5-, 6-, 7-qadam buyruqlarini AYNAN yozilganidek bajaring (`supabase/docker`: `cp .env.example .env`,
   `docker compose up -d`, zaxira fayllarini `scp` bilan). Faqat shu mashq Supabase'dagi egalik/huquq farqlarini (`must be owner`,
   `permission denied`) avariyadan OLDIN ko'rsatadi. Natija: sonlar 1-mashqdagidek, xato yo'q; so'ng vaqtinchalik serverni o'chiring
   (unda shaxsiy ma'lumot bor).
3. **Storage arxivlari ochiladimi** — oxirgi to'liq nusxa va oxirgi kunlik fayl:
   `for f in $(sudo ls -t /opt/iqror/backups | grep -E '^storage_(full|inc)_' | grep -v snar | head -n 2); do sudo tar -tzf /opt/iqror/backups/$f >/dev/null && echo "OK $f"; done`
4. **Sirlar fayli ochiladimi** — kalit/parol haqiqatan qo'lingizdami: `sudo tar -tzf …secrets_<vaqt>.tar.gz` (yoki `gpg --decrypt … | tar -tzf -`,
   `openssl enc -d … | tar -tzf -`) — ro'yxatda `.env`, `docker-compose.yml` va `config.json`lar bo'lishi kerak.
5. **Tashqi nusxa bormi** — `rclone ls <remote>` (yoki kompyuterdagi nusxa) — oxirgi kunlar fayllari va oxirgi `storage_full_`.
6. Yilda bir marta — **to'liq mashq** bo'sh VPS'da (yuqoridagi 2–9-qadamlar; 2-mashqni ham o'z ichiga oladi) va RTO'ni jadvalga yozing.

## 12. Hujumdan keyin (serverga begona kirgan bo'lsa)
Buzilgan serverni «tozalab» ishlatmang va ustiga tiklamang: unda qoldirilgan yashirin kirish yo'li bo'lishi mumkin. Tartib:
1. **Uzish, o'chirmaslik.** Provayder kabinetida serverni tarmoqdan uzing (yoki to'xtating) va diskidan surat (snapshot) oling — iz va dalil.
2. **Tashqi kirishlarni yopish** (toza kompyuterdan): Google hisobi — «Uchinchi tomon ilovalari»dan rclone ruxsatini bekor qilish, parol va
   ikki bosqichli kirish; provayder kabineti, domen, GitHub paroli va kalitlari; Click / Uzum / Eskiz'ga xabar berib, eski kalitlarni to'xtatish.
3. **Qaysi nusxa toza.** Hujum boshlangan paytdan OLDINGI to'plamni tanlang (himoyalangan papkada 14 kun hammasi, 90 kun kunlik, 12 oy oylik).
   Shubhali davrdagi to'lovlar provayder va bank ko'chirmasidan qayta kiritiladi.
4. **Yangi server**, 0-band bo'yicha. Farqi: `secrets_…` arxividan `.env` va `config.json` larni aynan KO'CHIRMANG — tuzilishini oling, quyidagi
   qiymatlarni YANGISIGA almashtiring. `docker-compose*.yml`, `kong.yml`, nginx va unit fayllarini repo / rasmiy namuna bilan solishtiring;
   cron ro'yxatidan faqat tanish qatorlarni qo'ying; kodni GitHub'dagi tekshirilgan commit'dan oling.
5. **Almashtiriladigan kalitlar:** Supabase `.env` — `POSTGRES_PASSWORD`, `JWT_SECRET` va undan chiqadigan `ANON_KEY` / `SERVICE_ROLE_KEY`,
   `DASHBOARD_PASSWORD`, `SECRET_KEY_BASE`, `VAULT_ENC_KEY` (yangi `JWT_SECRET` hamma eski seansni ham bekor qiladi); yangi anon kalit —
   `sb-config.js`; `config.json` lar — `serviceRoleKey`, `hmacSecret`, Click `secretKey`, Uzum `login` / `password`, Eskiz, `anthropicKey`,
   Telegram `botToken` va `webhookSecret` (BotFather → yangi token, so'ng admin paneldan qayta ulash; bazadagi eski qator o'chiriladi),
   Hik `secret` / `agentSecret`, Google Sheets kalit fayli; server SSH kalitlari; tashqi nusxa ruxsati (`offsite-setup.sh --drive`).
   Yopiq nusxa kaliti serverda bo'lmagan — almashtirish shart emas (o'sha paytda serverga qo'yilgan bo'lsa — yangilang).
6. **Hisoblar.** Parol xeshlari o'g'irlangan bo'lishi mumkin: xodimlar (Direktor, moliya, kassir, HR birinchi) parolini almashtiradi; ota-onalarga
   SMS orqali qayta tiklash. `users` jadvalida notanish yoki roli ko'tarilgan hisob yo'qligini, refund PIN'ni tekshiring.
7. **9-band** ro'yxati, so'ng ikki hafta kundalik kuzatuv. Shaxsiy ma'lumot sizgan bo'lishi mumkin bo'lsa — huquqshunos bilan vakolatli organga
   xabar berish muddatini aniqlang (chet elga uzatishda sizish uchun 24 soat belgilangan: VM 415-son, 29.07.2026).
