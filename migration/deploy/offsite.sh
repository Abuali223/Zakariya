#!/usr/bin/env bash
# =====================================================================
# offsite.sh — TASHQI NUSXA: serverdagi zaxiradan (backup.sh) BITTA to'liq to'plam yig'adi, uni serverdan chiqishidan OLDIN
#   shifrlaydi va tashqi joyga yuboradi. Tiklash: restore.sh va RESTORE.md («0. Tashqi to'plamdan tiklash»).
#
#   To'plam (iqror-set_<vaqt>.tar.age) ichida: baza (db_), kirish hisoblari (auth_), rasm va fayllar (storage_full_ / storage_inc_ /
#     storage_meta_), server sozlamalari va kalitlari (secrets_), sayt kodi (kod_), cron va xizmatlar ro'yxati (server_), har
#     jadvaldagi qatorlar soni (qatorlar.tsv) va nazorat yig'indilari (SHA256SUMS). Fayllar ko'payib ketsa (OFFSITE_FILES_MAX_MB) —
#     haftalik storage_full_ alohida iqror-files_<F>.tar.age bo'lib bir marta yuboriladi.
#   SHIFRLASH (age, ochiq kalit): serverda faqat OCHIQ kalit turadi — u bilan yopish mumkin, ochish MUMKIN EMAS. Yopiq kalit
#     serverda hech qachon bo'lmaydi (OFFSITE_KEYS ichida yopiq kalit topilsa — skript to'xtaydi). Shuning uchun serverni egallagan
#     odam ham, tashqi joyni ochgan odam ham nusxani o'qiy olmaydi.
#   O'CHIRIB BO'LMASLIK: skript tashqi joyda hech narsani o'chirmaydi va ustidan yozmaydi. Lekin serverdagi kirish huquqi bilan
#     buzg'unchi yuborilgan faylni o'chira olishi mumkin — himoyani TASHQARIDAGI qo'riqchi beradi (docs/zaxira/qoriqchi.gs: yangi
#     to'plamni server ko'rmaydigan papkaga ko'chiradi, kelmay qolsa email yuboradi).
#
#   Buyruqlar (root):
#     iqror-offsite.sh                 eng yangi tungi zaxiradan to'plam yig'ib yuboradi (cron 22:50 UTC = Toshkent 03:50)
#     iqror-offsite.sh --with-backup   avval yangi zaxira oladi, so'ng yuboradi (cron 08:00 va 13:00 UTC = Toshkent 13:00 va 18:00)
#     iqror-offsite.sh --local-only    yig'adi va shifrlaydi, YUBORMAYDI (sinov)
#   Sozlama: /etc/iqror/offsite.conf (root, 600) — o'rnatish: offsite-setup.sh. Fayl yo'q bo'lsa — hech narsa qilmaydi (kod 0).
#   Natija: /var/lib/iqror-offsite/status.json (sirsiz) — admin «🩺 Tizim holati» va Telegram ogohlantirish shuni o'qiydi.
#   Chiqish kodi: 0 — yuborildi va qayta tekshirildi (ogohlantirish bo'lishi mumkin); 1 — tashqi nusxa OLINMADI.
# =====================================================================
set -euo pipefail
umask 077
export PATH="${PATH:+$PATH:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
CONF="${OFFSITE_CONF:-/etc/iqror/offsite.conf}"
MODE="${1:-}"
case "$MODE" in ''|--with-backup|--local-only) ;; *) echo "ishlatish: iqror-offsite.sh [--with-backup | --local-only]" >&2; exit 2;; esac
[ -f "$CONF" ] || { echo "[$(date)] tashqi nusxa sozlanmagan ($CONF yo'q) — hech narsa qilinmadi"; exit 0; }
# Sozlama root nomidan bajariladi — faqat egasi yoza oladigan fayl qabul qilinadi.
[ "$(stat -c %u "$CONF")" = "$(id -u)" ] && [ -z "$(find "$CONF" -perm /022)" ] || { echo "❌ [$(date)] $CONF egasi yoki ruxsati noto'g'ri (egasi $(id -un), 600 bo'lsin)"; exit 1; }
# shellcheck disable=SC1090
. "$CONF"
BACKUP_DIR="${BACKUP_DIR:-/opt/iqror/backups}"
STATE_DIR="${OFFSITE_STATE:-/var/lib/iqror-offsite}"
KEYS="${OFFSITE_KEYS:-/etc/iqror/offsite-keys.txt}"
REMOTE="${OFFSITE_REMOTE:-}"
REPO_DIR="${REPO_DIR:-/home/ubuntu/iqror-repo}"
FILES_MAX_MB="${OFFSITE_FILES_MAX_MB:-200}"
KEEP_LOCAL="${OFFSITE_KEEP_LOCAL:-3}"             # serverda nechta shifrlangan to'plam qoladi
MAX_AGE_H="${OFFSITE_MAX_AGE_H:-26}"              # bundan eski zaxiradan to'plam yig'ilmaydi
DROP_PCT="${OFFSITE_DROP_PCT:-20}"                # muhim jadval shuncha % dan ko'p kamaysa — ogohlantirish
KEY_TABLES="${OFFSITE_KEY_TABLES:-students users payments invoices staff teachers}"
BACKUP_BIN="${BACKUP_BIN:-/usr/local/sbin/iqror-backup.sh}"
BACKUP_LOG="${BACKUP_LOG:-/var/log/iqror-backup.log}"
export RCLONE_CONFIG="${RCLONE_CONFIG:-/etc/iqror/rclone.conf}"
OUT="$STATE_DIR/out"
mkdir -p "$OUT"; chmod 755 "$STATE_DIR"; chmod 700 "$OUT"

WARN=(); STAMP=""; BYTES=0; DATA_AT=""
js(){ printf '%s' "$1" | tr -d '\000-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
status(){ # $1 = true|false, $2 = xato matni
  local w="" x t="$STATE_DIR/.status.$$" prev=""
  for x in ${WARN[@]+"${WARN[@]}"}; do w="$w${w:+,}\"$(js "$x")\""; done
  if [ "$1" = true ]; then prev="$(date -u +%FT%TZ)"; else prev="$(sed -n 's/.*"lastOk":"\([^"]*\)".*/\1/p' "$STATE_DIR/status.json" 2>/dev/null || true)"; fi
  printf '{"ok":%s,"at":"%s","lastOk":"%s","dataAt":"%s","set":"%s","bytes":%s,"warn":[%s],"error":"%s"}\n' "$1" "$(date -u +%FT%TZ)" "$prev" "$DATA_AT" "$STAMP" "$BYTES" "$w" "$(js "${2:-}")" > "$t"
  chmod 644 "$t"; mv -fT "$t" "$STATE_DIR/status.json"
}
DONE=0; W=""
die(){ echo "❌ [$(date)] TASHQI NUSXA OLINMADI: $1"; [ "$MODE" = --local-only ] || status false "$1"; DONE=1; exit 1; }
warn(){ echo "⚠️ [$(date)] $1"; WARN+=("$1"); }
finish(){ local rc=$?; if [ -n "$W" ]; then rm -rf -- "${W:?}"; fi; find "$OUT" -maxdepth 1 -type f -name 'iqror-*.part' -delete 2>/dev/null || true
  if [ "$rc" != 0 ] && [ "$DONE" = 0 ]; then echo "❌ [$(date)] TASHQI NUSXA OLINMADI: kutilmagan xato (kod $rc)"; [ "$MODE" = --local-only ] || status false "kutilmagan xato (kod $rc)"; fi; }
exec 8>"$STATE_DIR/.lock"; flock -w 1200 8 || die "boshqa nusxa hali ishlayapti"
trap finish EXIT   # qulf olingandan keyin: boshqa jarayonning chala fayliga tegmaydi

command -v age >/dev/null || die "age o'rnatilmagan (apt install age)"
[ -s "$KEYS" ] || die "ochiq kalit fayli yo'q: $KEYS"
! grep -qi 'AGE-SECRET-KEY' "$KEYS" || die "$KEYS ichida YOPIQ kalit bor — uni serverdan darhol o'chiring va yangi kalit yarating"
grep -qE '^age1[0-9a-z]{50,}$' "$KEYS" || die "$KEYS ichida ochiq kalit (age1…) topilmadi"
if [ "$MODE" != --local-only ]; then
  [ -n "$REMOTE" ] || die "OFFSITE_REMOTE berilmagan ($CONF)"
  command -v rclone >/dev/null || die "rclone o'rnatilmagan"
fi

if [ "$MODE" = --with-backup ]; then
  # 8-deskriptor (qulf) zaxira jarayoniga o'tmasin
  BACKUP_DIR="$BACKUP_DIR" "$BACKUP_BIN" >> "$BACKUP_LOG" 2>&1 8>&- || die "yangi zaxira olinmadi ($BACKUP_LOG)"
fi

# ---- 1) Eng yangi zaxira va uning to'liqligi --------------------------------------------------------------------------------------
newest(){ find "$BACKUP_DIR" -maxdepth 1 -type f -regextype posix-extended -regex ".*/$1" -printf '%f\n' | LC_ALL=C sort | tail -n 1; }
DB=$(newest 'db_[0-9]{8}_[0-9]{6}\.sql\.gz'); [ -n "$DB" ] || die "$BACKUP_DIR ichida baza zaxirasi yo'q"
STAMP=${DB#db_}; STAMP=${STAMP%.sql.gz}
DATA_AT=$(date -u -d "@$(stat -c %Y "$BACKUP_DIR/$DB")" +%FT%TZ)
AGE_S=$(( $(date +%s) - $(stat -c %Y "$BACKUP_DIR/$DB") ))
[ "$AGE_S" -lt $(( MAX_AGE_H * 3600 )) ] || die "eng yangi zaxira $(( AGE_S / 3600 )) soat oldingi ($DB) — tungi zaxira ishlamayapti"
W=$(mktemp -d "$STATE_DIR/.set.XXXXXX"); S="$W/set"; mkdir "$S"
take(){ ln "$BACKUP_DIR/$1" "$S/$1" 2>/dev/null || cp "$BACKUP_DIR/$1" "$S/$1"; }
take "$DB"
if [ -f "$BACKUP_DIR/auth_$STAMP.sql.gz" ]; then take "auth_$STAMP.sql.gz"; else warn "kirish hisoblari (auth) nusxasi yo'q"; fi
if [ -f "$BACKUP_DIR/storage_meta_$STAMP.sql.gz" ]; then take "storage_meta_$STAMP.sql.gz"; else warn "fayllar ro'yxati (storage_meta) nusxasi yo'q"; fi
SEC=""; for e in "" .gpg .enc; do if [ -f "$BACKUP_DIR/secrets_$STAMP.tar.gz$e" ]; then SEC="secrets_$STAMP.tar.gz$e"; fi; done
if [ -n "$SEC" ]; then take "$SEC"; else warn "server sozlamalari (secrets) nusxasi yo'q"; fi
if [ "$SEC" = "secrets_$STAMP.tar.gz" ]; then
  L=$(tar -tzf "$S/$SEC") || die "sozlamalar arxivi o'qilmadi"
  for f in '/\.env$' 'auth/config\.json$' 'payments/config\.json$' 'docker-compose\.ya?ml$'; do
    grep -qE "$f" <<< "$L" || warn "sozlamalar nusxasida yetishmaydi: $(tr -d '\\$?' <<< "$f")"; done
fi
# Fayllar: shu vaqtdan keyin bo'lmagan eng yaqin to'liq nusxa + shu vaqtdagi o'zgarishlar
FULL=$(find "$BACKUP_DIR" -maxdepth 1 -type f -name 'storage_full_*.tar.gz' -printf '%f\n' | LC_ALL=C sort | awk -v m="storage_full_$STAMP.tar.gz" '$0 <= m' | tail -n 1)
SEP=""
if [ -z "$FULL" ]; then warn "rasm va fayllar (storage) nusxasi yo'q"
else
  if [ "$FULL" != "storage_full_$STAMP.tar.gz" ]; then
    if [ -f "$BACKUP_DIR/storage_inc_$STAMP.tar.gz" ]; then take "storage_inc_$STAMP.tar.gz"; else warn "shu kungi yangi fayllar (storage_inc) nusxasi yo'q"; fi
  fi
  if [ "$(stat -c %s "$BACKUP_DIR/$FULL")" -gt $(( FILES_MAX_MB * 1048576 )) ]; then SEP="$FULL"; else take "$FULL"; fi
fi
for f in "$S"/*.gz; do gzip -t "$f" || die "buzuq arxiv: ${f##*/}"; done

# ---- 2) Jadvallardagi qatorlar soni (dump'ning o'zidan — tiklangach aynan shu bilan solishtiriladi) ------------------------------
rows(){ gzip -dc "$1" | awk '!c && /^COPY .* FROM stdin;$/ {t=$2; gsub(/"/, "", t); n=0; c=1; next} c && /^\\\.$/ {print t "\t" n; c=0; next} c {n++}'; }
{ rows "$S/$DB"; if [ -f "$S/auth_$STAMP.sql.gz" ]; then rows "$S/auth_$STAMP.sql.gz"; fi; } | LC_ALL=C sort > "$S/qatorlar.tsv"
cnt(){ [ ! -f "$1" ] || awk -F'\t' -v t="$2" '$1 == t {print $2}' "$1"; }
for t in $KEY_TABLES; do
  n=$(cnt "$S/qatorlar.tsv" "public.$t"); p=$(cnt "$STATE_DIR/rows.tsv" "public.$t")
  if [ -z "$n" ]; then warn "nusxada «$t» jadvali yo'q"; continue; fi
  if [ -n "$p" ] && [ "$p" -gt 0 ] && [ $(( n * 100 )) -lt $(( p * (100 - DROP_PCT) )) ]; then warn "«$t» jadvali keskin kamaydi: $p → $n (ma'lumot o'chirilgan bo'lishi mumkin)"; fi
done
if [ -f "$S/auth_$STAMP.sql.gz" ] && [ "$(cnt "$S/qatorlar.tsv" auth.users)" = 0 ]; then warn "nusxada kirish hisoblari bo'sh"; fi

# ---- 3) Kod, cron va xizmatlar ro'yxati -------------------------------------------------------------------------------------------
if [ -d "$REPO_DIR" ]; then
  tar -C "$REPO_DIR" --exclude=./.git --exclude=node_modules --exclude=./tests/kassa-e2e/local -czf "$S/kod_$STAMP.tar.gz" . 2>/dev/null || warn "sayt kodi nusxasi to'liq emas"
else warn "sayt kodi papkasi topilmadi ($REPO_DIR)"; fi
mkdir "$W/server"
{ echo "olingan: $(date -u +%FT%TZ)"
  echo "kod: $(git -c safe.directory='*' -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || echo '?')"
  echo "tizim: $(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null || true)"
  echo "node: $(node -v 2>/dev/null || true)"
  echo "docker:"; docker ps --format '{{.Names}} {{.Image}}' 2>/dev/null || true; } > "$W/server/server.txt"
for u in root ubuntu iqror; do crontab -l -u "$u" > "$W/server/cron-$u.txt" 2>/dev/null || rm -f "$W/server/cron-$u.txt"; done
tar -C "$W" -czf "$S/server_$STAMP.tar.gz" server
( cd "$S" && sha256sum -- * > "$W/sums" ) && mv "$W/sums" "$S/SHA256SUMS"
[ -z "$SEP" ] || printf '%s\n' "$SEP" > "$S/FAYLLAR-ALOHIDA.txt"

# ---- 4) Shifrlash -----------------------------------------------------------------------------------------------------------------
FREE=$(( $(df -Pk "$OUT" | awk 'NR == 2 {print $4}') / 1024 )); NEED=$(( $(du -skL "$S" | cut -f1) / 1024 + 1 )); [ -z "$SEP" ] || NEED=$(( NEED + $(stat -c %s "$BACKUP_DIR/$SEP") / 1048576 ))
[ $(( FREE - NEED )) -ge "${BACKUP_MIN_FREE_MB:-1024}" ] || die "diskda joy yetmaydi (bo'sh $FREE MB, kerak ~$NEED MB)"
seal(){ # $1 = papka, $2 = ro'yxat (. yoki fayl), $3 = nom
  tar -C "$1" -cf - -- "$2" | age -e -R "$KEYS" > "$OUT/$3.part" || die "shifrlab bo'lmadi: $3"
  head -c 21 "$OUT/$3.part" | grep -q 'age-encryption.org/v1' || die "shifrlangan fayl noto'g'ri: $3"
  mv -fT "$OUT/$3.part" "$OUT/$3"
}
SET="iqror-set_$STAMP.tar.age"
# Shu zaxiradan to'plam allaqachon yig'ilgan bo'lsa (qayta urinish) — o'shani yuboradi: qayta shifrlangan fayl tashqaridagidan farq qilardi
if [ ! -f "$OUT/$SET" ] || [ "$KEYS" -nt "$OUT/$SET" ]; then seal "$S" . "$SET"; fi
BYTES=$(stat -c %s "$OUT/$SET")
SENT=("$SET")
if [ -n "$SEP" ]; then FF="iqror-files_${SEP#storage_full_}"; FF="${FF%.tar.gz}.tar.age"; [ -f "$OUT/$FF" ] || seal "$BACKUP_DIR" "$SEP" "$FF"; SENT=("$FF" "$SET"); fi
if [ "$MODE" = --local-only ]; then echo "[$(date)] to'plam tayyor (yuborilmadi): $OUT/$SET ($(( BYTES / 1024 )) KB)"; DONE=1; exit 0; fi

# ---- 5) Yuborish va YETIB BORGANINI tekshirish (hajm va MD5) ----------------------------------------------------------------------
remote_ok(){ # $1 = fayl nomi: tashqi joydagi hajm (va xesh, bo'lsa) shu yerdagiga tengmi
  local j; j=$(timeout 300 rclone lsjson --hash "$REMOTE/$1" 2>/dev/null) || return 1
  grep -q "\"Size\":$(stat -c %s "$OUT/$1")[,}]" <<< "$j" || return 1
  if grep -qi '"md5":"' <<< "$j"; then grep -qi "\"md5\":\"$(md5sum "$OUT/$1" | cut -d' ' -f1)\"" <<< "$j" || return 1; fi
}
for f in "${SENT[@]}"; do
  remote_ok "$f" && continue
  # shu nomli BOSHQA fayl allaqachon bor — ustidan yozilmaydi
  [ -z "$(timeout 300 rclone lsf "$REMOTE/$f" 2>/dev/null)" ] || die "tashqi joyda shu nomli boshqa fayl bor: $f — ustidan yozilmadi (serverga begona kirganini tekshiring)"
  for a in 1 2 3; do timeout 3600 rclone copyto --immutable "$OUT/$f" "$REMOTE/$f" >/dev/null 2>&1 && break; [ "$a" = 3 ] || sleep "${OFFSITE_RETRY_S:-60}"; done
  remote_ok "$f" || die "tashqi joyga yetib bormadi: $f (internet, joy yoki kirish huquqini tekshiring)"
done
cp -f "$S/qatorlar.tsv" "$STATE_DIR/rows.tsv"
status true ""
prune(){ find "$OUT" -maxdepth 1 -type f -name "$1" -printf '%f\n' | LC_ALL=C sort | head -n -"$2" | while read -r f; do find "$OUT" -maxdepth 1 -type f -name "$f" -delete; done; }
prune 'iqror-set_*.tar.age' "$KEEP_LOCAL"; prune 'iqror-files_*.tar.age' 1
DONE=1
echo "[$(date)] tashqi nusxa OK -> $SET ($(( BYTES / 1024 )) KB)$([ ${#WARN[@]} = 0 ] || echo ", ogohlantirish: ${#WARN[@]} ta")"
