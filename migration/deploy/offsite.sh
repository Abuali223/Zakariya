#!/usr/bin/env bash
# =====================================================================
# offsite.sh — TASHQI NUSXA: serverdagi zaxiradan (backup.sh) BITTA to'liq to'plam yig'adi, uni serverdan chiqishidan OLDIN
#   shifrlaydi va tashqi joyga yuboradi. Tiklash: restore.sh va RESTORE.md («0. Tashqi to'plamdan tiklash»).
#
#   Uch xil fayl ketadi (joy tejalsin — o'zgarmagan narsa QAYTA yuborilmaydi):
#     iqror-set_<vaqt>.tar.age — har safar: baza (db_), hisoblar (auth_), fayllar yozuvi (storage_meta_), sozlama va kalitlar (secrets_),
#       cron va xizmatlar ro'yxati (server_), har jadvaldagi qatorlar soni (qatorlar.tsv), rasm va fayllar RO'YXATI (fayllar.tsv: yo'l, hajm,
#       sha256, qaysi to'plamda), kerakli boshqa to'plamlar nomi (TOPLAMLAR.txt), nazorat yig'indilari (SHA256SUMS).
#     iqror-fayl_<avlod>_<vaqt>_<NN>.tar.age — FAQAT yangi rasm va fayllar (Supabase faylni o'zgartirmaydi: har yuklash — yangi yo'l), har biri
#       bir marta ketadi. O'chirilgan fayllar ulushi ko'payib ketsa — yangi «avlod» boshlanadi: hozirgi fayllar qaytadan bir marta ketadi,
#       eski avlodni qo'riqchi 60 kundan keyin o'chiradi.
#     iqror-kod_<vaqt>.tar.age — sayt kodi, faqat o'zgarganda.
#   JOY: tashqi joyning bo'sh joyi (Drive'da — pochta va rasmlar bilan birga) har safar so'raladi. OFFSITE_WARN_FREE_MB (1536) dan kam —
#     ogohlantirish; yangi fayllar yuborilgach OFFSITE_MIN_FREE_MB (1024) qolmasa — fayllar yuborilmaydi, baza ketaveradi (ogohlantirish bilan).
#   SHIFRLASH (age, ochiq kalit): serverda faqat OCHIQ kalit turadi — u bilan yopish mumkin, ochish MUMKIN EMAS. Yopiq kalit
#     serverda hech qachon bo'lmaydi (OFFSITE_KEYS ichida yopiq kalit topilsa — skript to'xtaydi). Shuning uchun serverni egallagan
#     odam ham, tashqi joyni ochgan odam ham nusxani o'qiy olmaydi.
#   O'CHIRIB BO'LMASLIK: himoyani TASHQARIDAGI qo'riqchi beradi (docs/zaxira/qoriqchi.gs): yangi faylni server ko'rmaydigan papkaga ko'chiradi,
#     hajmini tekshiradi va server papkasidagisining nomiga «.saqlandi» qo'shadi. Skript FAQAT shunday belgilangan o'z faylini o'chiradi (joy
#     bo'shasin); belgilanmaganiga tegmaydi va ustidan yozmaydi. 26 soatda belgi qo'yilmasa — «qo'riqchi ishlamayapti» ogohlantirishi.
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
STORAGE_VOL="${STORAGE_VOL:-/opt/iqror/supabase/docker/volumes/storage}"
PACK_MB="${OFFSITE_PACK_MB:-400}"                 # bitta fayl to'plamining taxminiy chegarasi
SETTLE_S="${OFFSITE_SETTLE_S:-90}"                # shuncha soniyadan yangi fayl (yuklanayotgan bo'lishi mumkin) keyingi safarga qoladi
WARN_FREE_MB="${OFFSITE_WARN_FREE_MB:-1536}"; MIN_FREE_MB="${OFFSITE_MIN_FREE_MB:-1024}"
GUARD="${OFFSITE_GUARD:-1}"                       # 0 — qo'riqchisiz joy (o'z qulfi bor S3 kabi): «.saqlandi» kutilmaydi, hech narsa o'chirilmaydi
KEEP_LOCAL="${OFFSITE_KEEP_LOCAL:-3}"             # serverda nechta shifrlangan to'plam qoladi
MAX_AGE_H="${OFFSITE_MAX_AGE_H:-26}"              # bundan eski zaxiradan to'plam yig'ilmaydi
DROP_PCT="${OFFSITE_DROP_PCT:-20}"                # muhim jadval shuncha % dan ko'p kamaysa — ogohlantirish
KEY_TABLES="${OFFSITE_KEY_TABLES:-students users payments invoices staff teachers}"
BACKUP_BIN="${BACKUP_BIN:-/usr/local/sbin/iqror-backup.sh}"
BACKUP_LOG="${BACKUP_LOG:-/var/log/iqror-backup.log}"
export RCLONE_CONFIG="${RCLONE_CONFIG:-/etc/iqror/rclone.conf}"
OUT="$STATE_DIR/out"; LOCAL=0; if [ "$MODE" = --local-only ]; then LOCAL=1; OUT="$STATE_DIR/sinov"; fi   # sinov to'plamlari alohida: haqiqiy yuborishga aralashmasin
mkdir -p "$OUT"; chmod 755 "$STATE_DIR"; chmod 700 "$OUT"

WARN=(); STAMP=""; BYTES=0; DATA_AT=""; FREE_R=""
js(){ printf '%s' "$1" | tr -d '\000-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
status(){ # $1 = true|false, $2 = xato matni
  local w="" x t="$STATE_DIR/.status.$$" prev=""
  for x in ${WARN[@]+"${WARN[@]}"}; do w="$w${w:+,}\"$(js "$x")\""; done
  if [ "$1" = true ]; then prev="$(date -u +%FT%TZ)"; else prev="$(sed -n 's/.*"lastOk":"\([^"]*\)".*/\1/p' "$STATE_DIR/status.json" 2>/dev/null || true)"; fi
  printf '{"ok":%s,"at":"%s","lastOk":"%s","dataAt":"%s","set":"%s","bytes":%s,"freeMb":%s,"warn":[%s],"error":"%s"}\n' "$1" "$(date -u +%FT%TZ)" "$prev" "$DATA_AT" "$STAMP" "$BYTES" "${FREE_R:-null}" "$w" "$(js "${2:-}")" > "$t"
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

# ---- 3) Cron va xizmatlar ro'yxati ------------------------------------------------------------------------------------------------
mkdir "$W/server"
{ echo "olingan: $(date -u +%FT%TZ)"
  echo "kod: $(git -c safe.directory='*' -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || echo '?')"
  echo "tizim: $(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null || true)"
  echo "node: $(node -v 2>/dev/null || true)"
  echo "docker:"; docker ps --format '{{.Names}} {{.Image}}' 2>/dev/null || true; } > "$W/server/server.txt"
for u in root ubuntu iqror; do crontab -l -u "$u" > "$W/server/cron-$u.txt" 2>/dev/null || rm -f "$W/server/cron-$u.txt"; done
tar -C "$W" -czf "$S/server_$STAMP.tar.gz" server

# ---- 4) Yuborish vositalari -------------------------------------------------------------------------------------------------------
# oldingi (yuborilmay qolgan yoki sinov) to'plamlari
if [ "$LOCAL" = 1 ]; then find "$OUT" -maxdepth 1 -type f -name 'iqror-*' -delete; else find "$OUT" -maxdepth 1 -type f \( -name 'iqror-fayl_*' -o -name 'iqror-kod_*' \) -delete; fi
disk_ok(){ local fr; fr=$(( $(df -Pk "$OUT" | awk 'NR == 2 {print $4}') / 1024 )); [ $(( fr - $1 )) -ge "${BACKUP_MIN_FREE_MB:-1024}" ] || die "serverda diskda joy yetmaydi (bo'sh $fr MB, kerak ~$1 MB)"; }
seal(){ # stdin (tar) -> $OUT/$1
  age -e -R "$KEYS" > "$OUT/$1.part" || return 1
  head -c 21 "$OUT/$1.part" | grep -q 'age-encryption.org/v1' || return 1
  mv -fT "$OUT/$1.part" "$OUT/$1"
}
remote_same(){ # $1 = shu yerdagi fayl, $2 = tashqi nom: hajm (va xesh, bo'lsa) tengmi
  local j; j=$(timeout 300 rclone lsjson --hash "$REMOTE/$2" 2>/dev/null) || return 1
  grep -q "\"Size\":$(stat -c %s "$OUT/$1")[,}]" <<< "$j" || return 1
  if grep -qi '"md5":"' <<< "$j"; then grep -qi "\"md5\":\"$(md5sum "$OUT/$1" | cut -d' ' -f1)\"" <<< "$j" || return 1; fi
}
send(){ # $1 = fayl nomi: yuboradi va YETIB BORGANINI tekshiradi (hajm va MD5)
  local f=$1 a; [ "$LOCAL" = 0 ] || return 0
  if remote_same "$f" "$f" || remote_same "$f" "$f.saqlandi"; then return 0; fi
  # shu nomli BOSHQA fayl allaqachon bor — ustidan yozilmaydi
  [ -z "$(timeout 300 rclone lsf "$REMOTE/$f" 2>/dev/null)" ] || die "tashqi joyda shu nomli boshqa fayl bor: $f — ustidan yozilmadi (serverga begona kirganini tekshiring)"
  for a in 1 2 3; do timeout 3600 rclone copyto --immutable "$OUT/$f" "$REMOTE/$f" >/dev/null 2>&1 && break; [ "$a" = 3 ] || sleep "${OFFSITE_RETRY_S:-60}"; done
  # qo'riqchi shu orada ko'chirib, «.saqlandi» deb belgilagan bo'lishi mumkin
  remote_same "$f" "$f" || remote_same "$f" "$f.saqlandi" || die "tashqi joyga yetib bormadi: $f (internet, joy yoki kirish huquqini tekshiring)"
}
# Bo'sh joy, MB (Drive: jami − pochta, rasmlar, savat bilan birga band joy). Bilib bo'lmasa — bo'sh qoladi.
room(){ [ "$LOCAL" = 0 ] || return 0; timeout 120 rclone about --json "$REMOTE" 2>/dev/null | tr -d ' \t\n' | sed -n 's/.*"free":\([0-9]\{1,\}\).*/\1/p' | awk '{printf "%d", $1 / 1048576}'; }
FREE_R=$(room || true)
if [ -z "$FREE_R" ] && [ "$LOCAL" = 0 ] && [ "$(awk -v r="[${REMOTE%%:*}]" '$0 == r {on=1; next} /^\[/ {on=0} on && $1 == "type" {print $3}' "$RCLONE_CONFIG" 2>/dev/null)" = drive ]; then warn "tashqi joyda qancha joy qolganini bilib bo'lmadi"; fi

# ---- 5) Rasm va fayllar: faqat yangilari ------------------------------------------------------------------------------------------
if [ ! -d "$STORAGE_VOL" ] && command -v docker >/dev/null 2>&1; then
  sv="$(docker inspect supabase-storage --format '{{range .Mounts}}{{if eq .Destination "/var/lib/storage"}}{{.Source}}{{end}}{{end}}' 2>/dev/null || true)"; if [ -n "$sv" ] && [ -d "$sv" ]; then STORAGE_VOL="$sv"; fi
fi
IDX="$STATE_DIR/fayllar.tsv"      # yuborilganlar: yo'l, hajm, o'zgargan vaqti, sha256, to'plam
GEN=""; if [ -s "$STATE_DIR/avlod" ]; then GEN=$(cat "$STATE_DIR/avlod"); fi
: > "$S/fayllar.tsv"; : > "$S/TOPLAMLAR.txt"
if [ ! -d "$STORAGE_VOL" ]; then warn "rasm va fayllar papkasi topilmadi ($STORAGE_VOL) — ular nusxada yo'q"
else
  touch "$IDX"
  find "$STORAGE_VOL" -type f ! -newermt "-$SETTLE_S seconds" -printf '%P\t%s\t%T@\n' | LC_ALL=C sort > "$W/live"
  LIVE_B=$(awk -F'\t' '{s += $2} END {printf "%d", s}' "$W/live"); SENT_B=$(awk -F'\t' '{s += $2} END {printf "%d", s}' "$IDX")
  fresh(){ awk -F'\t' 'FILENAME == ARGV[1] {k[$1 "\t" $2 "\t" $3] = 1; next} !(($1 "\t" $2 "\t" $3) in k)' "$1" "$W/live"; }
  BASE="$IDX"; NG="$GEN"
  # yangi avlod: birinchi marta yoki yuborilganlarning yarmidan ko'pi endi yo'q (yillik tozalashdan keyin) va bu sezilarli hajm
  if [ -z "$GEN" ] || [ "$SENT_B" -gt $(( LIVE_B * 2 + ${OFFSITE_REBASE_MB:-500} * 1048576 )) ]; then NG=$(date +%Y%m%d_%H%M%S); : > "$W/bosh"; BASE="$W/bosh"; fi
  cp "$BASE" "$W/idx"; fresh "$BASE" > "$W/new"; NEW_B=$(awk -F'\t' '{s += $2} END {printf "%d", s}' "$W/new"); NEW_MB=$(( NEW_B / 1048576 + 1 ))
  # qo'riqchi ko'chirganda fayl bir necha soat ikki nusxada turadi — joy ikki baravar hisoblanadi
  fits(){ [ -z "$FREE_R" ] || [ $(( FREE_R - $1 * (1 + GUARD) )) -ge "$MIN_FREE_MB" ]; }
  if [ -n "$GEN" ] && [ "$NG" != "$GEN" ] && ! fits "$NEW_MB"; then NG="$GEN"; cp "$IDX" "$W/idx"; fresh "$IDX" > "$W/new"; NEW_B=$(awk -F'\t' '{s += $2} END {printf "%d", s}' "$W/new"); NEW_MB=$(( NEW_B / 1048576 + 1 )); fi
  if [ -s "$W/new" ] && ! fits "$NEW_MB"; then warn "tashqi joy to'lib qoldi (bo'sh $FREE_R MB): $(wc -l < "$W/new") ta yangi rasm/fayl ($NEW_MB MB) YUBORILMADI, baza yuborilyapti. Joy bo'shating yoki kattaroq joy oling"
  elif [ -s "$W/new" ]; then
    PS=$(date +%Y%m%d_%H%M%S)
    awk -F'\t' -v m=$(( PACK_MB * 1048576 )) -v d="$W" '{if (n == 0 || (c > 0 && c + $2 > m)) {n++; c = 0} c += $2; print > sprintf("%s/part.%02d", d, n)}' "$W/new"
    for pf in "$W"/part.*; do
      N="iqror-fayl_${NG}_${PS}_${pf##*.}.tar.age"
      disk_ok $(( $(awk -F'\t' '{s += $2} END {printf "%d", s}' "$pf") / 1048576 + 1 ))
      cut -f1 "$pf" | tr '\n' '\0' > "$W/list0"
      ( cd "$STORAGE_VOL" && xargs -0 sha256sum -- < "$W/list0" ) | sed 's/^\\//' | cut -c1-64 > "$W/sha" || die "fayllar o'qilmadi"
      [ "$(wc -l < "$W/sha")" = "$(wc -l < "$pf")" ] || die "fayllar o'qilayotganda o'zgardi — keyingi safar qayta urinadi"
      tar -C "$STORAGE_VOL" --xattrs --xattrs-include='user.*' --numeric-owner --no-recursion --null -T "$W/list0" -cf - | seal "$N" || die "shifrlab bo'lmadi: $N"
      # nusxa olinayotganda o'zgarmaganmi
      ( cd "$STORAGE_VOL" && xargs -0 stat -c '%s' -- < "$W/list0" ) > "$W/sz" && cut -f2 "$pf" | cmp -s - "$W/sz" || die "fayllar nusxa paytida o'zgardi — keyingi safar qayta urinadi"
      send "$N"
      paste "$pf" "$W/sha" | awk -F'\t' -v OFS='\t' -v n="$N" '{print $0, n}' >> "$W/idx"
      if [ "$LOCAL" = 0 ]; then   # faqat yetib borgach yoziladi (yangi avlod ham shu paytda boshlanadi)
        cp "$W/idx" "$IDX.yangi"; mv -fT "$IDX.yangi" "$IDX"; printf '%s\n' "$NG" > "$STATE_DIR/avlod"
        find "$OUT" -maxdepth 1 -type f -name "$N" -delete
      fi
    done
  fi
  awk -F'\t' -v OFS='\t' 'FILENAME == ARGV[1] {k[$1 "\t" $2 "\t" $3] = $4 OFS $5; next} ($1 "\t" $2 "\t" $3) in k {print $1, $2, k[$1 "\t" $2 "\t" $3]}' "$W/idx" "$W/live" > "$S/fayllar.tsv"
  cut -f4 "$S/fayllar.tsv" | LC_ALL=C sort -u > "$S/TOPLAMLAR.txt"
fi

# ---- 6) Sayt kodi: faqat o'zgarganda ----------------------------------------------------------------------------------------------
if [ -d "$REPO_DIR" ]; then
  ktar(){ tar -C "$REPO_DIR" --exclude=./.git --exclude=node_modules --exclude=./tests/kassa-e2e/local --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - .; }
  if KH=$(ktar 2>/dev/null | sha256sum | cut -c1-64); then
    KN=$(awk -v h="$KH" '$1 == h {print $2}' "$STATE_DIR/kod" 2>/dev/null || true)
    if [ -z "$KN" ]; then
      KN="iqror-kod_$(date +%Y%m%d_%H%M%S).tar.age"; mkdir "$W/kod"; ktar 2>/dev/null | gzip > "$W/kod/kod.tar.gz"; tar -C "$W/kod" -cf - kod.tar.gz | seal "$KN" || die "shifrlab bo'lmadi: $KN"; send "$KN"
      if [ "$LOCAL" = 0 ]; then printf '%s %s\n' "$KH" "$KN" > "$STATE_DIR/kod"; find "$OUT" -maxdepth 1 -type f -name "$KN" -delete; fi
    fi
    printf '%s\n' "$KN" >> "$S/TOPLAMLAR.txt"
  else warn "sayt kodi o'qilmadi"; fi
else warn "sayt kodi papkasi topilmadi ($REPO_DIR)"; fi

# ---- 7) Asosiy to'plam ------------------------------------------------------------------------------------------------------------
# Baza va hisoblar xz bilan qayta siqiladi (gzip'dan ~30% kichik) — restore.sh ochganda .sql.gz ga qaytaradi
if command -v xz >/dev/null; then
  for f in "$S"/*.sql.gz; do gzip -dc "$f" | xz -6 -T1 > "${f%.gz}.xz" || die "siqilmadi: ${f##*/}"; rm -f -- "${f:?}"; done
fi
( cd "$S" && sha256sum -- * > "$W/sums" ) && mv "$W/sums" "$S/SHA256SUMS"
SET="iqror-set_$STAMP.tar.age"
# Shu zaxiradan to'plam allaqachon yig'ilgan bo'lsa (qayta urinish) — o'shani yuboradi: qayta shifrlangan fayl tashqaridagidan farq qilardi
if [ ! -f "$OUT/$SET" ] || [ "$KEYS" -nt "$OUT/$SET" ]; then disk_ok $(( $(du -skL "$S" | cut -f1) / 1024 + 1 )); tar -C "$S" -cf - . | seal "$SET" || die "shifrlab bo'lmadi: $SET"; fi
BYTES=$(stat -c %s "$OUT/$SET")
if [ "$LOCAL" = 1 ]; then echo "[$(date)] to'plam tayyor (yuborilmadi): $OUT/$SET ($(( BYTES / 1024 )) KB)"; DONE=1; exit 0; fi
if [ -n "$FREE_R" ] && [ $(( FREE_R - BYTES / 1048576 )) -lt "${OFFSITE_HARD_MIN_MB:-200}" ]; then die "tashqi joy to'lgan (bo'sh $FREE_R MB) — baza ham yuborilmadi. Joy bo'shating"; fi
send "$SET"

# ---- 8) Tozalash: qo'riqchi ko'chirib bo'lgan («.saqlandi») o'z fayllarimiz; belgilanmay qolganlari bo'yicha ogohlantirish -----------
if [ "$GUARD" = 1 ]; then
  timeout 300 rclone lsf --files-only "$REMOTE" 2>/dev/null | grep -E '^iqror-(set|fayl|kod)_[0-9_]+\.tar\.age(\.saqlandi)?$' > "$W/r" || true
  while read -r f; do case "$f" in *.saqlandi) timeout 300 rclone deletefile --drive-use-trash=false "$REMOTE/$f" >/dev/null 2>&1 || true;; esac; done < "$W/r"
  LIM=$(date -d "-${OFFSITE_GUARD_H:-26} hours" +%Y%m%d_%H%M%S)
  OLD=$({ grep -v '\.saqlandi$' "$W/r" || true; } | sed -E 's/^iqror-(set|kod)_([0-9]{8}_[0-9]{6}).*/\2/; s/^iqror-fayl_[0-9]{8}_[0-9]{6}_([0-9]{8}_[0-9]{6}).*/\1/' | LC_ALL=C awk -v l="$LIM" '$0 < l' | wc -l)
  [ "$OLD" = 0 ] || warn "qo'riqchi ishlamayapti: $OLD ta nusxa ${OFFSITE_GUARD_H:-26} soatdan beri himoyalangan papkaga ko'chirilmagan (Google Apps Script'ni tekshiring)"
fi
FREE_R=$(room || true)
if [ -n "$FREE_R" ] && [ "$FREE_R" -lt "$WARN_FREE_MB" ]; then warn "tashqi joyda kam joy qoldi: $FREE_R MB. To'lsa, Google hisobingizga xat ham kelmay qoladi"; fi
cp -f "$S/qatorlar.tsv" "$STATE_DIR/rows.tsv"
status true ""
find "$OUT" -maxdepth 1 -type f -name 'iqror-set_*.tar.age' -printf '%f\n' | LC_ALL=C sort | head -n -"$KEEP_LOCAL" | while read -r f; do find "$OUT" -maxdepth 1 -type f -name "$f" -delete; done
DONE=1
echo "[$(date)] tashqi nusxa OK -> $SET ($(( BYTES / 1024 )) KB, fayllar: $(wc -l < "$S/fayllar.tsv") ta)$([ -z "$FREE_R" ] || echo ", tashqi joyda bo'sh $FREE_R MB")$([ ${#WARN[@]} = 0 ] || echo ", ogohlantirish: ${#WARN[@]} ta")"
