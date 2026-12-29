#!/usr/bin/env bash
# =====================================================================
# backup.sh — zaxira: PostgreSQL (maktab ma'lumotlari: public + app sxemalari) + kirish hisoblari (auth) + Supabase Storage
#   fayllari va ularning metama'lumoti (storage.buckets/objects) + SIRLAR (kalit/parollar saqlangan sozlama fayllari).
#   Tiklash: migration/deploy/RESTORE.md.
#   Bir martalik (zaxira ~/iqror-backups ga):   bash ~/iqror-repo/migration/deploy/backup.sh
#   Har kuni — root crontab ROOT EGALI NUSXANI ishlatadi (audit 2026-12-17, R10-7: repo'dagi faylni oddiy foydalanuvchi o'zgartira
#     oladi — root cron uni ishlatsa, o'sha o'zgarish root bo'lib ishlab ketardi). Nusxani deploy.sh har safar yangilaydi
#     (/usr/local/sbin/iqror-backup.sh, root:root 0755), cron qatorini full-deploy.sh o'rnatadi (zaxira /opt/iqror/backups ga;
#     server UTC'da — 22:30 = Toshkent 03:30):
#     30 22 * * * /usr/local/sbin/iqror-backup.sh >> /var/log/iqror-backup.log 2>&1
#   Baza Supabase docker konteyneri ichidagi pg_dump bilan olinadi (DB_CONT, standart supabase-db) — parol
#   kerak emas. Tashqi baza bo'lsa: PGURL=postgresql://... (unda host'da pg_dump bo'lishi kerak).
#   Zaxira fayllari faqat egasiga o'qiladi (600): ichida shaxsiy ma'lumot (JSHSHIR, telefon, manzil) va kalitlar bor.
#   Fayl to'liq yozilmasa (dump uzilsa) — saqlanmaydi, xato bilan tugaydi.
#
#   DISK TO'LMASIN (audit 2026-12-17, R10-3): tartib — 1) AVVAL eski zaxiralar tozalanadi; 2) diskdagi bo'sh joy tekshiriladi
#     (yozishdan keyin kamida BACKUP_MIN_FREE_MB qolishi kerak, standart 1024): baza uchun joy yetmasa — «❌ … diskda joy yetmaydi»
#     qatori, zaxira OLINMAYDI (chiqish kodi 1); faqat storage uchun yetmasa (yoki storage arxivi yozilmasa) — baza, auth, sirlar
#     saqlanadi, «backup OK … (storage YO‘Q)» dan KEYIN «❌ … storage …» qatori chiqadi (admin «Tizim holati» va full-deploy uni
#     xato deb ko'rsatadi). Avval: eski zaxiralar faqat hamma yozuvdan KEYIN o'chirilardi — disk to'lgan kechada tozalash ham
#     bajarilmay, disk to'la qolardi.
#   Saqlash: db_/auth_/storage_meta_/secrets_ — KEEP_DAYS (standart 60 kun); har oilaning ENG YANGI fayli muddatidan qat'i nazar
#     qoladi (uzoq to'xtab qolgan zaxiradan keyin yagona nusxa yangisi yozilmasdan o'chib ketmasin; yangisi yozilgach — oxiridagi
#     ikkinchi tozalash uni o'chiradi). Faqat shu skript yaratgan fayllar o'chiriladi. Storage to'liq nusxasi ham shunday: yangi
#     to'liq nusxa yozilmaguncha oxirgi muvaffaqiyatli to'liq nusxa saqlanadi; yangi to'liq nusxa sig'masa — oldingisidan beri
#     o'zgarganlar olinadi va ❌ ogohlantirish chiqadi.
#   STORAGE (rasm/video) — har kecha to'liq nusxa EMAS: haftada bir TO'LIQ nusxa (storage_full_<vaqt>.tar.gz + .snar, GNU tar
#     --listed-incremental) va boshqa kunlari shu to'liq nusxadan beri O'ZGARGAN fayllar (storage_inc_<vaqt>.tar.gz). Tiklash =
#     eng yaqin to'liq nusxa + o'sha kungi storage_inc (ikkita fayl; RESTORE.md §7). Sozlash: STORAGE_FULL_DAYS (standart 7 —
#     to'liq nusxa oralig'i, kun), STORAGE_KEEP_FULLS (standart 2 — nechta to'liq nusxa o'z kunlik fayllari bilan saqlanadi;
#     eskisi o'chiriladi — KEEP_DAYS storage'ga qo'llanmaydi), STORAGE_FULL=1 — shu safar to'liq nusxa. Eski formatdagi
#     storage_<vaqt>.tar.gz (har kecha to'liq) — to'liq nusxa hisoblanadi va shu son bo'yicha tozalanadi. GNU tar bo'lmasa — har
#     safar to'liq nusxa.
#
#   SIRLAR (secrets_<vaqt>.tar.gz, 600): Supabase .env, auth/payments/ai-assistant config.json, sb/sb-config.js (bor bo'lsa),
#     sheets/config.json va sheets/google-key.json (Google Sheets xizmati o'rnatilgan bo'lsa), Supabase docker compose fayllari
#     (.env yonidagi docker-compose*.yml, shu jumladan server-1215.sh o'zgartiradigan docker-compose.override.yml) va
#     volumes/api/kong.yml (bor bo'lsa), nginx sayt sozlamasi, iqror-*.service. Topilmagan fayl JIM o'tkazilmaydi — NOMI logga
#     yoziladi (ichidagi qiymatlar hech qachon logga chiqmaydi). Yo'llar o'zgaruvchi bilan (standartlari — server tuzilishi,
#     migration/deploy/README.md):
#       SUPA_ENV=/opt/iqror/supabase/docker/.env  SRV_DIR=/opt/iqror  WEB_DIR=/var/www/iqror
#       NGINX_SITE=/etc/nginx/sites-available/iqror  UNIT_DIR=/etc/systemd/system  SECRETS_EXTRA="yo'l1 yo'l2" (qo'shimcha)
#     SRV_DIR / SUPA_ENV berilmasa va standart joyda fayl bo'lmasa — avto-aniqlanadi: xizmat unit'ining WorkingDirectory'si
#       (iqror-auth / iqror-pay / iqror-ai) va supabase-db konteynerining docker compose papkasidagi .env.
#     Ixtiyoriy shifrlash (faqat sirlar fayli): BACKUP_GPG_RECIPIENT=<gpg kalit id/email> -> secrets_*.tar.gz.gpg
#       yoki BACKUP_PASSFILE=<parol fayli, 600> -> secrets_*.tar.gz.enc (openssl aes-256-cbc, pbkdf2). Shifrlash xato bo'lsa —
#       sirlar fayli ochiq holda SAQLANMAYDI (ogohlantirish; asosiy zaxira saqlanadi).
#   Ixtiyoriy TASHQI nusxa: RCLONE_REMOTE=<remote:papka> (rclone crypt remote tavsiya etiladi) — shu safargi fayllar
#     `rclone copy` bilan; xato bo'lsa — ogohlantirish, lokal zaxira saqlanadi. RCLONE_FLAGS — qo'shimcha bayroqlar.
#   Zaxiradan keyin — TUNGI SVERKA (F4.3, bosh kitob; app.fin_gl_sync_night): natija bitta qator, xato — faqat ogohlantirish.
# =====================================================================
set -euo pipefail
umask 077
# cron'da PATH faqat /usr/bin:/bin — docker (snap'da /snap/bin) va boshqa buyruqlar shunda ham topilsin (oxiriga: mavjud tartib o'zgarmaydi).
export PATH="${PATH:+$PATH:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"

if [ "$(id -u)" = 0 ]; then BACKUP_DIR="${BACKUP_DIR:-/opt/iqror/backups}"; else BACKUP_DIR="${BACKUP_DIR:-$HOME/iqror-backups}"; fi
DB_CONT="${DB_CONT:-supabase-db}"
PGURL="${PGURL:-}"
STORAGE_VOL="${STORAGE_VOL:-/opt/iqror/supabase/docker/volumes/storage}"  # Supabase storage hajmi (bo'lmasa o'tkaziladi)
KEEP_DAYS="${KEEP_DAYS:-60}"
STORAGE_FULL_DAYS="${STORAGE_FULL_DAYS:-7}"
STORAGE_KEEP_FULLS="${STORAGE_KEEP_FULLS:-2}"
BACKUP_MIN_FREE_MB="${BACKUP_MIN_FREE_MB:-1024}"
for v in KEEP_DAYS STORAGE_FULL_DAYS STORAGE_KEEP_FULLS BACKUP_MIN_FREE_MB; do
  case "${!v}" in ''|*[!0-9]*) echo "❌ [$(date)] $v butun son bo'lishi kerak (hozir: '${!v}') — zaxira olinmadi"; exit 1;; esac
done
[ "$STORAGE_FULL_DAYS" -ge 1 ] || STORAGE_FULL_DAYS=1
[ "$STORAGE_KEEP_FULLS" -ge 1 ] || STORAGE_KEEP_FULLS=1
SUPA_ENV_GIVEN="${SUPA_ENV:-}"; SRV_DIR_GIVEN="${SRV_DIR:-}"   # aniq berilganmi (berilmagan bo'lsa — pastda avto-aniqlash)
SUPA_ENV="${SUPA_ENV:-/opt/iqror/supabase/docker/.env}"
SRV_DIR="${SRV_DIR:-/opt/iqror}"
WEB_DIR="${WEB_DIR:-/var/www/iqror}"
NGINX_SITE="${NGINX_SITE:-/etc/nginx/sites-available/iqror}"
UNIT_DIR="${UNIT_DIR:-/etc/systemd/system}"
SECRETS_EXTRA="${SECRETS_EXTRA:-}"
BACKUP_GPG_RECIPIENT="${BACKUP_GPG_RECIPIENT:-}"
BACKUP_PASSFILE="${BACKUP_PASSFILE:-}"
RCLONE_REMOTE="${RCLONE_REMOTE:-}"
DOCKER="docker"; if [ "$(id -u)" != 0 ] && ! docker ps >/dev/null 2>&1; then DOCKER="sudo docker"; fi
# Sirlar joyini avto-aniqlash (yo'l aniq berilmagan va standart joyda fayl yo'q bo'lsa): xizmatlar boshqa papkadan ishlasa
#   (masalan WorkingDirectory=/home/ubuntu/iqror-repo) config.json fayllari va Supabase .env zaxiraga TUSHMASDI.
#   Server kodi papkasi — iqror-auth / iqror-pay / iqror-ai unit'ining WorkingDirectory'si; .env — supabase-db konteynerining
#   docker compose papkasi (com.docker.compose.project.working_dir).
if [ -z "$SRV_DIR_GIVEN" ] && [ ! -f "$SRV_DIR/auth/config.json" ] && command -v systemctl >/dev/null 2>&1; then
  for s in iqror-auth iqror-pay iqror-ai; do
    wd="$(systemctl show -p WorkingDirectory --value "$s" 2>/dev/null || true)"; wd="${wd#!}"; wd="${wd#-}"
    if [ -n "$wd" ] && [ -d "$wd" ] && { [ -f "$wd/auth/config.json" ] || [ -f "$wd/payments/config.json" ] || [ -f "$wd/ai-assistant/config.json" ]; }; then SRV_DIR="$wd"; break; fi
  done
fi
if [ -z "$SUPA_ENV_GIVEN" ] && [ ! -f "$SUPA_ENV" ] && [ -z "$PGURL" ] && command -v docker >/dev/null 2>&1; then
  cwd="$($DOCKER inspect "$DB_CONT" --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' 2>/dev/null || true)"
  if [ -n "$cwd" ] && [ -f "$cwd/.env" ]; then SUPA_ENV="$cwd/.env"; fi
fi

STAMP="$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR"; [ -L "$BACKUP_DIR" ] || chmod 700 "$BACKUP_DIR" 2>/dev/null || true   # symlink bo'lsa nishoni o'zgartirilmaydi
# BIR VAQTDA FAQAT BITTA zaxira (masalan tungi cron + deploy, yoki ikki cron qatori): ikkinchisi kutadi (15 daqiqagacha).
LOCKED=0
if command -v flock >/dev/null 2>&1; then exec 9<"$BACKUP_DIR"; flock -w 900 9 || { echo "❌ [$(date)] boshqa zaxira hali ishlayapti — bu safar olinmadi"; exit 1; }; LOCKED=1; fi
OUT="$BACKUP_DIR/db_$STAMP.sql.gz"; AU="$BACKUP_DIR/auth_$STAMP.sql.gz"
SM="$BACKUP_DIR/storage_meta_$STAMP.sql.gz"; SE="$BACKUP_DIR/secrets_$STAMP.tar.gz"
STF="$BACKUP_DIR/storage_full_$STAMP.tar.gz"; SNAR="$BACKUP_DIR/storage_full_$STAMP.snar"; STI="$BACKUP_DIR/storage_inc_$STAMP.tar.gz"
if [ -n "$BACKUP_GPG_RECIPIENT" ]; then SE="$SE.gpg"; elif [ -n "$BACKUP_PASSFILE" ]; then SE="$SE.enc"; fi
# Yangi fayllar noclobber (O_EXCL) bilan: oldindan qo'yilgan symlink orqali root boshqa faylni ustidan yozmaydi
#   (zaxira papkasi xizmat foydalanuvchisi egaligidagi /opt/iqror ichida). Tayyor fayl mv -T bilan (symlink kuzatilmaydi).
#   Vaqtinchalik nomlar jarayon raqami bilan ($$) — boshqa nusxaning chala faylini o'chirib yubormaydi.
P=".$$.part"
PARTS=("$OUT$P" "$AU$P" "$SM$P" "$SE$P" "$STF$P" "$SNAR$P" "$STI$P" "$STI.snar$P")
rm -f "${PARTS[@]}"; set -C
trap 'rm -f "${PARTS[@]}"' EXIT

# ---- 0) TOZALASH — HAMMA YOZUVDAN OLDIN (R10-3) ----------------------------------------------------------------------------------
# 0a) Uzilib qolgan (o'chirilgan jarayon) chala fayllar: qulf ushlangan — boshqa zaxira ishlamayapti; qulfsiz bo'lsa faqat 6 soatdan eskisi.
find "$BACKUP_DIR" -maxdepth 1 -type f \( -name 'db_*.part' -o -name 'auth_*.part' -o -name 'storage_*.part' -o -name 'secrets_*.part' \) \
     $([ "$LOCKED" = 1 ] || printf '%s' '-mmin +360') -print -delete | sed 's/^/   o‘chirildi (chala qolgan): /'
# 0b) Storage arxivlari: «<vaqt> <tur> <fayl>» (tur: full — storage_full_*, legacy — eski har kungi storage_<vaqt>.tar.gz, inc —
#   storage_inc_*), vaqt bo'yicha. Kunlik fayl (inc) — o'zidan oldingi eng yaqin to'liq nusxaga (.snar fayli bor) nisbatan.
st_list(){
  local f b
  for f in "$BACKUP_DIR"/storage_*.tar.gz; do
    [ -f "$f" ] || continue; b=${f##*/}
    if [[ $b =~ ^storage_full_([0-9]{8}_[0-9]{6})\.tar\.gz$ ]]; then echo "${BASH_REMATCH[1]} full $b"
    elif [[ $b =~ ^storage_inc_([0-9]{8}_[0-9]{6})\.tar\.gz$ ]]; then echo "${BASH_REMATCH[1]} inc $b"
    elif [[ $b =~ ^storage_([0-9]{8}_[0-9]{6})\.tar\.gz$ ]]; then echo "${BASH_REMATCH[1]} legacy $b"; fi
  done | LC_ALL=C sort
}
# $1 = saqlanadigan to'liq nusxalar soni (eng yangilari, eski formatdagilar ham): undan eski to'liq nusxa, uning .snar fayli va
#   kunlik fayllari o'chiriladi.
st_prune(){
  local keep=$1 cut s k f
  cut=$(st_list | awk '$2 != "inc" {print $1}' | tail -n "$keep" | head -n 1)
  if [ -n "$cut" ]; then
    while read -r s k f; do
      [ -n "$s" ] && [[ "$s" < "$cut" ]] || continue
      rm -f "$BACKUP_DIR/$f" && echo "   o‘chirildi (eski storage; oxirgi $STORAGE_KEEP_FULLS ta to‘liq nusxa saqlanadi): $BACKUP_DIR/$f"
      [ "$k" != full ] || rm -f "$BACKUP_DIR/storage_full_$s.snar"
    done < <(st_list)
  fi
  for f in "$BACKUP_DIR"/storage_full_*.snar; do [ -f "$f" ] && [ ! -f "${f%.snar}.tar.gz" ] && rm -f "$f"; done
  return 0
}
TAR_GNU=0; tar --version 2>/dev/null | head -n 1 | grep -q 'GNU tar' && TAR_GNU=1
# Storage papkasi standart joyda bo'lmasa — Supabase storage konteyneridan topiladi; umuman topilmasa JIM o'tkazilmaydi: ogohlantirish
#   yoziladi va xulosada «storage YO'Q» chiqadi (rasm/videolar zaxiralanmayapti).
if [ ! -d "$STORAGE_VOL" ] && [ -z "$PGURL" ] && command -v docker >/dev/null 2>&1; then
  sv="$($DOCKER inspect supabase-storage --format '{{range .Mounts}}{{if eq .Destination "/var/lib/storage"}}{{.Source}}{{end}}{{end}}' 2>/dev/null || true)"
  [ -n "$sv" ] && [ -d "$sv" ] && STORAGE_VOL="$sv"
fi
# Bugun to'liq nusxa kerakmi: GNU tar yo'q, to'liq nusxa (.snar bilan) yo'q, eng yangisi STORAGE_FULL_DAYS kundan eski yoki STORAGE_FULL=1.
ST_BASE=$(st_list | awk '$2 == "full" {print $1}' | while read -r s; do [ -s "$BACKUP_DIR/storage_full_$s.snar" ] && echo "$s"; done | tail -n 1 || true)
ST_FULL=0
if [ "$TAR_GNU" != 1 ] || [ -z "$ST_BASE" ] || [ "${STORAGE_FULL:-}" = 1 ]; then ST_FULL=1
else
  be=$(date -d "$(printf '%s' "$ST_BASE" | sed -E 's/^(....)(..)(..)_(..)(..)(..)$/\1-\2-\3 \4:\5:\6/')" +%s 2>/dev/null || echo 0)
  [ $(( $(date +%s) - be )) -lt $(( STORAGE_FULL_DAYS * 86400 - 3600 )) ] || ST_FULL=1
fi
# To'liq nusxa kerak bo'lsa — yangisi yozilishidan OLDIN bittasi kam qoldiriladi (yozilgach yana STORAGE_KEEP_FULLS ta bo'ladi;
#   eng yangi eski nusxa yangisi muvaffaqiyatli yozilguncha qoladi).
if [ -d "$STORAGE_VOL" ] && [ "$ST_FULL" = 1 ] && [ "$STORAGE_KEEP_FULLS" -gt 1 ]; then st_prune $(( STORAGE_KEEP_FULLS - 1 )); else st_prune "$STORAGE_KEEP_FULLS"; fi
# 0c) Kichik fayllar: KEEP_DAYS kundan eski — har oilaning ENG YANGI fayli bundan mustasno. Qo'lda qo'yilgan boshqa fayllar (masalan
#   cutover oldidan olingan dump) va ichki papkalar TEGILMAYDI.
prune_days(){
  local newest
  newest=$(find "$BACKUP_DIR" -maxdepth 1 -type f \( "$@" \) -printf '%f\n' | LC_ALL=C sort | tail -n 1)
  find "$BACKUP_DIR" -maxdepth 1 -type f \( "$@" \) -mtime +"$KEEP_DAYS" ! -name "${newest:-/}" -print -delete | sed 's/^/   o‘chirildi (eski): /'
}
prune_days -name 'db_*.sql.gz'
prune_days -name 'auth_*.sql.gz'
prune_days -name 'storage_meta_*.sql.gz'
prune_days -name 'secrets_*.tar.gz' -o -name 'secrets_*.tar.gz.gpg' -o -name 'secrets_*.tar.gz.enc'

# ---- 0d) DISKDA JOY: yozishdan keyin kamida BACKUP_MIN_FREE_MB qolishi kerak -------------------------------------------------------
free_kb(){ local a; a=$(df -Pk "$BACKUP_DIR" 2>/dev/null | awk 'NR == 2 {print $4}'); case "$a" in ''|*[!0-9]*) echo -1;; *) echo "$a";; esac; }
last_kb(){ local f; f=$(find "$BACKUP_DIR" -maxdepth 1 -type f -name "$1" -printf '%f\n' | LC_ALL=C sort | tail -n 1); if [ -n "$f" ]; then du -k "$BACKUP_DIR/$f" 2>/dev/null | cut -f1; else echo 0; fi; }
MIN_KB=$(( BACKUP_MIN_FREE_MB * 1024 ))
EST_KB=$(( ( $(last_kb 'db_*.sql.gz') + $(last_kb 'auth_*.sql.gz') + $(last_kb 'storage_meta_*.sql.gz') ) * 2 ))   # avvalgisidan 2 barobar
[ "$EST_KB" -gt 0 ] || EST_KB=$(( 256 * 1024 ))
AVAIL=$(free_kb)
if [ "$AVAIL" -ge 0 ] && [ $(( AVAIL - EST_KB )) -lt "$MIN_KB" ]; then
  echo "❌ [$(date)] DISKDA JOY YETMAYDI: $BACKUP_DIR — bo'sh $(( AVAIL / 1024 )) MB, zaxiraga ~$(( EST_KB / 1024 )) MB + kamida $BACKUP_MIN_FREE_MB MB bo'sh qolishi kerak — zaxira OLINMADI. Eski zaxiralar tozalandi; joy bo'shating (zaxiralarni serverdan tashqariga ko'chiring) yoki KEEP_DAYS / STORAGE_KEEP_FULLS ni kamaytiring"
  exit 1
fi

# 1) Baza (maktab jadvallari va funksiyalari)
if [ -n "$PGURL" ]; then
  pg_dump "$PGURL" -n public -n app | gzip > "$OUT$P"
elif ! command -v docker >/dev/null 2>&1; then
  echo "❌ [$(date)] docker buyrug'i topilmadi (PATH=$PATH) — zaxira olinmadi"; exit 1
elif $DOCKER ps --format '{{.Names}}' 2>/dev/null | grep -qx "$DB_CONT"; then
  $DOCKER exec "$DB_CONT" pg_dump -U postgres -d postgres -n public -n app | gzip > "$OUT$P"
else
  echo "❌ [$(date)] baza topilmadi: '$DB_CONT' konteyneri ishlamayapti va PGURL berilmagan"; exit 1
fi
# To'liq yozilganini tekshiramiz (pg_dump oxirida «dump complete» yozadi) — chala fayl zaxira bo'lib qolmasin.
gzip -dc "$OUT$P" | tail -n 20 | grep -q 'PostgreSQL database dump complete' \
  || { echo "❌ [$(date)] baza zaxirasi chala chiqdi — saqlanmadi"; exit 1; }
mv -fT "$OUT$P" "$OUT"

# 1b) Kirish hisoblari (auth sxemasi: xodim va ota-ona hisoblari, parol xeshlari). Ilgari faqat deploy olardi va 14 kundan
#   keyin o'chib ketardi — server yo'qolsa hamma qayta ro'yxatdan o'tishi kerak bo'lardi. Olinmasa — OGOHLANTIRISH
#   (asosiy zaxira saqlangan; cron log'ida ko'rinadi). Fayl ham 600: ichida parol xeshlari bor.
#   Sessiya/token jadvallarining MA'LUMOTI olinmaydi (tuzilishi olinadi): refresh token — tayyor kirish kaliti; zaxira nusxasi
#   kimning qo'liga tushsa, hisobga parolsiz kirardi. Tiklashda ular kerak emas — foydalanuvchilar qayta kiradi.
AUX="--exclude-table-data=auth.refresh_tokens --exclude-table-data=auth.sessions --exclude-table-data=auth.flow_state --exclude-table-data=auth.one_time_tokens --exclude-table-data=auth.mfa_challenges --exclude-table-data=auth.mfa_amr_claims --exclude-table-data=auth.audit_log_entries"
AUOK=0; AUSAVED=0
if [ -n "$PGURL" ]; then
  if pg_dump "$PGURL" -n auth $AUX 2>/dev/null | gzip > "$AU$P"; then AUOK=1; fi
elif $DOCKER exec "$DB_CONT" pg_dump -U postgres -d postgres -n auth $AUX 2>/dev/null | gzip > "$AU$P"; then AUOK=1; fi
if [ "$AUOK" = 1 ] && gzip -dc "$AU$P" | tail -n 20 | grep -q 'PostgreSQL database dump complete'; then mv -fT "$AU$P" "$AU"; AUSAVED=1
else rm -f "$AU$P"; echo "⚠️ [$(date)] kirish hisoblari (auth) zaxirasi olinmadi — asosiy zaxira saqlandi"; fi

# 2) Storage fayllar (rasm/video): to'liq nusxa yoki to'liq nusxadan beri o'zgarganlar (yuqorida, 0b). Diskda joy yetmasa yoki yozib
#   bo'lmasa — bazaga va sirlarga ta'sir qilmaydi; xulosadan keyin «❌ … storage …» qatori. tar chiqish kodi 1 («fayl o'qilayotganda
#   o'zgardi» — zaxira paytida yuklangan fayl) — arxiv yaroqli, ogohlantirish; 2+ — xato.
STSAVED=0; STKIND=""; STERR=""; STALERT=""
need_inc(){ find "$STORAGE_VOL" -type f -newer "$BACKUP_DIR/storage_full_$ST_BASE.snar" -printf '%s\n' 2>/dev/null | awk '{s += $1} END {printf "%d", s / 1024}'; }
st_tar(){ # $1 = .snar (shu yerda yangilanadi), $2 = arxiv
  local rc=0
  # --xattrs: Supabase Storage har faylning turini (content-type) faylning kengaytirilgan atributida saqlaydi — ularsiz tiklangan
  #   fayl diskda bor, lekin sayt uni ocholmaydi (HTTP 500; tiklash mashqida topilgan, 2026-12-26). Eski arxivlar — restore.sh tuzatadi.
  tar --xattrs --xattrs-include='user.*' --listed-incremental="$1" -czf - -C "$STORAGE_VOL" . > "$2" || rc=$?
  [ "$rc" = 1 ] && echo "⚠️ [$(date)] storage: zaxira paytida ayrim fayllar o'zgardi (tar kodi 1) — arxiv saqlandi, o'zgargani keyingi zaxirada"
  [ "$rc" -le 1 ]
}
if [ -d "$STORAGE_VOL" ]; then
  if [ "$ST_FULL" = 1 ]; then NEED=$(du -sk "$STORAGE_VOL" 2>/dev/null | cut -f1); else NEED=$(need_inc); fi
  case "$NEED" in ''|*[!0-9]*) NEED=0;; esac
  AVAIL=$(free_kb)
  # Navbatdagi TO'LIQ nusxa sig'masa, lekin oldingi to'liq nusxa (.snar bilan) bor bo'lsa — undan beri o'zgarganlar olinadi (tiklash
  #   mumkin bo'lib qoladi), xulosadan keyin ❌ ogohlantirish (joy bo'shatish kerak).
  if [ "$AVAIL" -ge 0 ] && [ $(( AVAIL - NEED )) -lt "$MIN_KB" ] && [ "$ST_FULL" = 1 ] && [ -n "$ST_BASE" ] && [ "$TAR_GNU" = 1 ]; then
    NI=$(need_inc); case "$NI" in ''|*[!0-9]*) NI=0;; esac
    if [ $(( AVAIL - NI )) -ge "$MIN_KB" ]; then
      STALERT="storage TO'LIQ nusxasi uchun diskda joy yetmaydi (bo'sh $(( AVAIL / 1024 )) MB, kerak ~$(( NEED / 1024 )) MB + kamida $BACKUP_MIN_FREE_MB MB bo'sh) — o'rniga $ST_BASE to'liq nusxasidan beri o'zgarganlar olindi (tiklash mumkin). Joy bo'shating"
      ST_FULL=0; NEED=$NI
    fi
  fi
  if [ "$AVAIL" -ge 0 ] && [ $(( AVAIL - NEED )) -lt "$MIN_KB" ]; then
    STERR="diskda joy yetmaydi (bo'sh $(( AVAIL / 1024 )) MB, storage $([ "$ST_FULL" = 1 ] && echo "to'liq nusxasi" || echo "o'zgarishlari") ~$(( NEED / 1024 )) MB + kamida $BACKUP_MIN_FREE_MB MB bo'sh qolishi kerak)"
  elif [ "$ST_FULL" = 1 ]; then
    if [ "$TAR_GNU" = 1 ]; then
      : > "$SNAR$P"   # O_EXCL (noclobber); bo'sh .snar — tar to'liq (0-daraja) nusxa oladi va uni to'ldiradi
      if st_tar "$SNAR$P" "$STF$P"; then mv -fT "$SNAR$P" "$SNAR"; mv -fT "$STF$P" "$STF"; STSAVED=1; STKIND=full
      else rm -f "$STF$P" "$SNAR$P"; STERR="to'liq nusxa yozilmadi (tar xatosi — yuqorida; disk to'lgan bo'lishi mumkin)"; fi
    elif tar czf - -C "$STORAGE_VOL" . > "$STF$P"; then mv -fT "$STF$P" "$STF"; STSAVED=1; STKIND=full
    else rm -f "$STF$P"; STERR="to'liq nusxa yozilmadi (tar xatosi — yuqorida; disk to'lgan bo'lishi mumkin)"; fi
    # yangi to'liq nusxa yozildi — endi STORAGE_KEEP_FULLS tadan ortiqchasi (eng eski sikl) o'chiriladi
    [ "$STSAVED" != 1 ] || st_prune "$STORAGE_KEEP_FULLS"
  else
    cat "$BACKUP_DIR/storage_full_$ST_BASE.snar" > "$STI.snar$P"   # nusxa (O_EXCL): to'liq nusxaning .snar fayli o'zgarmaydi
    if st_tar "$STI.snar$P" "$STI$P"; then mv -fT "$STI$P" "$STI"; STSAVED=1; STKIND="inc:$ST_BASE"
    else rm -f "$STI$P"; STERR="kunlik o'zgarishlar arxivi yozilmadi (tar xatosi — yuqorida; disk to'lgan bo'lishi mumkin)"; fi
    rm -f "$STI.snar$P"
  fi
  [ -z "$STERR" ] || echo "⚠️ [$(date)] storage (rasm/video) zaxirasi OLINMADI: $STERR — baza zaxirasi davom etadi"
else
  echo "⚠️ [$(date)] storage papkasi topilmadi ($STORAGE_VOL) — rasm/video fayllar ZAXIRALANMADI (STORAGE_VOL=... bilan to'g'ri yo'lni bering)"
fi
# 2b) Storage METAMA'LUMOTI (storage.buckets / storage.objects jadvallari — qaysi fayl qaysi bucket/yo'l/versiyada). Bu
#   jadvallarsiz diskdagi fayllarni tiklab bo'lmaydi (Supabase faylni shu yozuv orqali topadi). Faqat MA'LUMOT (tuzilishini
#   Supabase o'zi yaratadi; INSERT … ON CONFLICT DO NOTHING — qayta yuklasa ham takrorlanmaydi) — tiklash: RESTORE.md.
#   Olinmasa — ogohlantirish.
SMOK=0; SMSAVED=0
SMARGS="--data-only --column-inserts --on-conflict-do-nothing --table=storage.buckets --table=storage.objects"   # qayta yuklash xavfsiz
if [ -n "$PGURL" ]; then
  if pg_dump "$PGURL" $SMARGS 2>/dev/null | gzip > "$SM$P"; then SMOK=1; fi
elif $DOCKER exec "$DB_CONT" pg_dump -U postgres -d postgres $SMARGS 2>/dev/null | gzip > "$SM$P"; then SMOK=1; fi
if [ "$SMOK" = 1 ] && gzip -dc "$SM$P" | tail -n 20 | grep -q 'PostgreSQL database dump complete'; then mv -fT "$SM$P" "$SM"; SMSAVED=1
else rm -f "$SM$P"; echo "⚠️ [$(date)] storage metama'lumoti (buckets/objects) olinmadi — asosiy zaxira saqlandi"; fi

# 3) SIRLAR — server qayta qurilganda kerak bo'ladigan kalit va sozlamalar (baza zaxirasida yo'q). Majburiy ro'yxatdagi
#   topilmagan fayl — logda «YO'Q» deb nomi bilan yoziladi; sb-config.js — bor bo'lsa (u /var/www/iqror/sb da yoki repo'da).
#   Supabase docker compose fayllari (R10-6) — .env yonidagi docker-compose*.yml / compose*.yml (override bilan: GoTrue sozlamasi,
#   portlar; image versiyalari — eski server bilan bir xil versiyani qayta ko'tarish uchun) va volumes/api/kong.yml (bor bo'lsa).
#   Fayl NOMLARI logga yoziladi, ICHIDAGI qiymatlar hech qachon chiqarilmaydi.
REPO_DIR=""   # repo ichidan ishga tushirilganda (root nusxasi /usr/local/sbin'dan — repo yo'q)
case "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)" in */migration/deploy) REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)";; esac
SEC_REQ=("$SUPA_ENV" "$SRV_DIR/auth/config.json" "$SRV_DIR/payments/config.json" "$SRV_DIR/ai-assistant/config.json" "$NGINX_SITE")
SEC_OPT=("$WEB_DIR/sb/sb-config.js" "$SRV_DIR/sb/sb-config.js" "$SRV_DIR/sheets/config.json" "$SRV_DIR/sheets/google-key.json")
[ -n "$REPO_DIR" ] && SEC_OPT+=("$REPO_DIR/sb/sb-config.js")
for f in $SECRETS_EXTRA; do SEC_REQ+=("$f"); done
SEC_HAVE=(); SEC_MISS=()
for f in "${SEC_REQ[@]}"; do if [ -f "$f" ]; then SEC_HAVE+=("$f"); else SEC_MISS+=("$f"); fi; done
for f in "${SEC_OPT[@]}"; do [ -f "$f" ] && SEC_HAVE+=("$f"); done
SUPA_DIR="$(dirname "$SUPA_ENV")"
if [ -d "$SUPA_DIR" ]; then
  NCOMP=0
  for f in "$SUPA_DIR"/docker-compose*.yml "$SUPA_DIR"/docker-compose*.yaml "$SUPA_DIR"/compose*.yml "$SUPA_DIR"/compose*.yaml; do
    [ -f "$f" ] || continue; SEC_HAVE+=("$f"); case "${f##*/}" in *override*) ;; *) NCOMP=$((NCOMP + 1));; esac
  done
  [ "$NCOMP" -gt 0 ] || SEC_MISS+=("$SUPA_DIR/docker-compose.yml")
  [ -f "$SUPA_DIR/volumes/api/kong.yml" ] && SEC_HAVE+=("$SUPA_DIR/volumes/api/kong.yml")
fi
UNITS=0
for f in "$UNIT_DIR"/iqror-*.service; do [ -f "$f" ] && { SEC_HAVE+=("$f"); UNITS=$((UNITS + 1)); }; done
[ "$UNITS" -gt 0 ] || SEC_MISS+=("$UNIT_DIR/iqror-*.service")
# Takrorlarsiz (masalan SRV_DIR va repo'dagi sb-config.js — bir xil fayl bo'lsa) va tar uchun «/» siz nisbiy yo'l.
SEC_REL=(); declare -A SEEN=()
for f in "${SEC_HAVE[@]}"; do r="$(realpath -m "$f")"; [ -n "${SEEN[$r]:-}" ] && continue; SEEN[$r]=1; SEC_REL+=("${r#/}"); done
SESAVED=0; SENOTE=""
if [ "${#SEC_REL[@]}" -gt 0 ]; then
  echo "   sirlar: ${#SEC_REL[@]} ta fayl — $(printf '/%s ' "${SEC_REL[@]}")"
  sec_ok=0
  if [ -n "$BACKUP_GPG_RECIPIENT" ]; then
    if command -v gpg >/dev/null 2>&1 && tar -C / -czf - "${SEC_REL[@]}" | gpg --batch --quiet --trust-model always --recipient "$BACKUP_GPG_RECIPIENT" --encrypt > "$SE$P" 2>/dev/null && [ -s "$SE$P" ]; then
      sec_ok=1; SENOTE=" (gpg bilan shifrlangan)"
    else echo "⚠️ [$(date)] sirlar faylini gpg bilan shifrlab bo'lmadi (gpg yo'q yoki '$BACKUP_GPG_RECIPIENT' kaliti topilmadi) — sirlar fayli SAQLANMADI"; fi
  elif [ -n "$BACKUP_PASSFILE" ]; then
    if [ -s "$BACKUP_PASSFILE" ] && command -v openssl >/dev/null 2>&1 \
       && tar -C / -czf - "${SEC_REL[@]}" | openssl enc -aes-256-cbc -pbkdf2 -salt -pass "file:$BACKUP_PASSFILE" > "$SE$P" 2>/dev/null \
       && openssl enc -d -aes-256-cbc -pbkdf2 -pass "file:$BACKUP_PASSFILE" -in "$SE$P" 2>/dev/null | tar -tzf - >/dev/null 2>&1; then
      sec_ok=1; SENOTE=" (openssl bilan shifrlangan)"
    else echo "⚠️ [$(date)] sirlar faylini parol fayli bilan shifrlab bo'lmadi (BACKUP_PASSFILE bo'sh/yo'q yoki openssl yo'q) — sirlar fayli SAQLANMADI"; fi
  elif tar -C / -czf - "${SEC_REL[@]}" > "$SE$P" && tar -tzf "$SE$P" >/dev/null 2>&1; then
    sec_ok=1
  else echo "⚠️ [$(date)] sirlar arxivi yozilmadi — sirlar fayli SAQLANMADI"; fi
  if [ "$sec_ok" = 1 ]; then mv -fT "$SE$P" "$SE"; SESAVED=1; else rm -f "$SE$P"; fi
else
  echo "⚠️ [$(date)] sirlar: hech bir fayl topilmadi — sirlar ZAXIRALANMADI (SUPA_ENV / SRV_DIR / NGINX_SITE yo'llarini tekshiring)"
fi
[ "${#SEC_MISS[@]}" -eq 0 ] || echo "⚠️ [$(date)] sirlar: topilmadi (zaxirada YO'Q) — $(printf '%s ' "${SEC_MISS[@]}")"

# 4) Ixtiyoriy tashqi nusxa (rclone): faqat SHU safargi fayllar (storage — to'liq nusxa haftada bir, boshqa kunlari faqat
#   o'zgarishlar; .snar — tiklash uchun kerak emas, yuborilmaydi). Xato — ogohlantirish (lokal zaxira saqlanadi).
RCNOTE=""
if [ -n "$RCLONE_REMOTE" ]; then
  if ! command -v rclone >/dev/null 2>&1; then
    echo "⚠️ [$(date)] RCLONE_REMOTE berilgan, lekin rclone o'rnatilmagan — tashqi nusxa OLINMADI (lokal zaxira saqlandi)"; RCNOTE=" (tashqi nusxa YO‘Q)"
  elif timeout 3600 rclone copy "$BACKUP_DIR" "$RCLONE_REMOTE" --max-depth 1 --filter "- *.snar" --filter "- *.part" --filter "+ *_${STAMP}.*" --filter "- *" ${RCLONE_FLAGS:-} >/dev/null 2>&1; then
    RCNOTE=" + tashqi nusxa ($RCLONE_REMOTE)"
  else
    echo "⚠️ [$(date)] tashqi nusxa (rclone -> $RCLONE_REMOTE) muvaffaqiyatsiz — lokal zaxira saqlandi"; RCNOTE=" (tashqi nusxa XATO)"
  fi
fi

# Tozalashning ikkinchi o'tishi: endi har oilaning eng yangi fayli — shu safargisi, demak muddati o'tgan oldingi «yagona» nusxa ham o'chadi.
prune_days -name 'db_*.sql.gz'
prune_days -name 'auth_*.sql.gz'
prune_days -name 'storage_meta_*.sql.gz'
prune_days -name 'secrets_*.tar.gz' -o -name 'secrets_*.tar.gz.gpg' -o -name 'secrets_*.tar.gz.enc'

case "$STKIND" in
  full) STNOTE=" + storage (to‘liq nusxa, $(du -h "$STF" | cut -f1))";;
  inc:*) STNOTE=" + storage (${STKIND#inc:} to‘liq nusxasidan beri o‘zgarganlar, $(du -h "$STI" | cut -f1))";;
  *) STNOTE=" (storage YO‘Q$([ -n "$STERR" ] && echo ' — xato, pastda'))";;
esac
echo "[$(date)] backup OK -> $OUT ($(du -h "$OUT" | cut -f1))$([ "$AUSAVED" = 1 ] && echo ' + auth' || echo ' (auth YO‘Q)')${STNOTE}$([ "$SMSAVED" = 1 ] && echo ' + storage metama’lumoti' || echo ' (storage metama’lumoti YO‘Q)')$([ "$SESAVED" = 1 ] && echo " + sirlar (${#SEC_REL[@]} fayl${SENOTE}$([ "${#SEC_MISS[@]}" -eq 0 ] || echo ", ${#SEC_MISS[@]} tasi yo‘q"))" || echo ' (sirlar YO‘Q)')${RCNOTE}; eski >$KEEP_DAYS kun (storage: oxirgi $STORAGE_KEEP_FULLS to‘liq nusxa) o'chirildi; bo'sh joy $(( $(free_kb) / 1024 )) MB"
# Kirish hisoblari, storage yozuvlari yoki sirlar olinmagan bo'lsa — zaxira chala: tiklashda parollar yoki kalitlar bo'lmaydi. Baza saqlangan
#   (chiqish kodi 0), lekin oxirida ❌ — «Tizim holati», ogohlantirish va full-deploy ko'radi.
CHALA=""
[ "$AUSAVED" = 1 ] || CHALA="$CHALA, kirish hisoblari (auth)"
[ "$SMSAVED" = 1 ] || CHALA="$CHALA, storage metama'lumoti"
[ "$SESAVED" = 1 ] || CHALA="$CHALA, sirlar (kalit va sozlamalar)"
[ -z "$CHALA" ] || echo "❌ [$(date)] ZAXIRA CHALA — olinmadi: ${CHALA#, }. Baza saqlandi; sababi yuqoridagi ⚠️ qatorlarda"
# Storage olinmagan bo'lsa — OXIRGI qatorlardan biri ❌ (admin «Tizim holati» va full-deploy log oxirini o'qiydi).
[ -z "$STERR" ] || echo "❌ [$(date)] storage (rasm/video) zaxirasi OLINMADI: $STERR — baza, auth va sirlar saqlandi. Disk: df -h $BACKUP_DIR"
[ -z "$STALERT" ] || echo "❌ [$(date)] $STALERT. Disk: df -h $BACKUP_DIR"

# 5) Moliya rejasi F4.3: TUNGI SVERKA — fakturalar, kanal to'lovlari, bank va xarajat hujjatlaridan bosh kitobga provodka
#   (app.fin_gl_sync_night; zaxiradan KEYIN — sverka nima qilgan bo'lsa ham, bugungi zaxira undan oldingi holat).
#   Funksiya yo'q (eski baza) yoki xato — faqat ogohlantirish: zaxira natijasiga ta'sir qilmaydi. Natija — bitta qator.
GLQ="select case when to_regprocedure('app.fin_gl_sync_night()') is null then 'funksiya yo''q (F4.3 o''rnatilmagan)' else app.fin_gl_sync_night() end"
if [ -n "$PGURL" ]; then
  GLR="$(timeout 900 psql "$PGURL" -X -At -v ON_ERROR_STOP=1 -c "$GLQ" 2>&1 | tail -n 1)" && GLOK=1 || GLOK=0
else
  GLR="$(timeout 900 $DOCKER exec "$DB_CONT" psql -U postgres -d postgres -X -At -v ON_ERROR_STOP=1 -c "$GLQ" 2>&1 | tail -n 1)" && GLOK=1 || GLOK=0
fi
if [ "$GLOK" = 1 ]; then echo "   tungi sverka (bosh kitob): $GLR"
else echo "⚠️ [$(date)] tungi sverka (bosh kitob) bajarilmadi: ${GLR:0:300} — zaxira saqlangan; keyingi tunda yoki deploy da qayta ishlaydi"; fi
exit 0
