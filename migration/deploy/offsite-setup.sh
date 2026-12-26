#!/usr/bin/env bash
# =====================================================================
# offsite-setup.sh — tashqi nusxani serverga o'rnatish (offsite.sh, restore.sh, ogohlantirish cron'i). Qayta ishga tushirish xavfsiz.
#
#   sudo bash offsite-setup.sh --check                        faqat tekshiradi, hech narsa o'zgarmaydi
#   sudo bash offsite-setup.sh --drive                        Google Drive ruxsati (javoblar ekranda ko'rinmaydi, chatga YOZILMAYDI):
#        o'z Google «Client ID» va «secret»ingizni so'raydi (docs/zaxira/README.md, 2-qadam), kompyuterda bajariladigan buyruqni beradi,
#        so'ng undan chiqqan {"access_token":…} qatorini. Ruxsat — drive.file: server faqat O'ZI yaratgan fayllarni ko'radi
#   sudo bash offsite-setup.sh --key age1… [--key age1…]      o'rnatadi: OCHIQ kalit(lar), skriptlar, cron; birinchi nusxani yuboradi
#   sudo bash offsite-setup.sh --remove                       cron qatorlarini olib tashlaydi (nusxalar va sozlama qoladi)
#   Ixtiyoriy: --remote <nom:papka> (standart iqror-tashqi:iqror-tashqi).
#   YOPIQ kalit (AGE-SECRET-KEY-…) bu serverga HECH QACHON kiritilmaydi — skript uni rad etadi.
# =====================================================================
set -euo pipefail
umask 077
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
E="${IQROR_ETC:-/etc/iqror}"; SB="${IQROR_SBIN:-/usr/local/sbin}"; LOGD="${IQROR_LOGD:-/var/log}"
RC="$E/rclone.conf"; CONF="$E/offsite.conf"; KF="$E/offsite-keys.txt"; MARK='# iqror-offsite'; AMARK='# iqror-backup-alert'
die(){ echo "❌ $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "sudo bilan ishga tushiring"
MODE=""; KEYS=(); REMOTE="iqror-tashqi:iqror-tashqi"
while [ $# -gt 0 ]; do case "$1" in
  --check|--drive|--remove) MODE="$1"; shift;;
  --key) MODE=install; [ $# -ge 2 ] || die "--key dan keyin ochiq kalit (age1…) yozing"; case "$2" in AGE-SECRET-KEY*) die "bu YOPIQ kalit! U serverga kiritilmaydi. Ochiq kalit «age1…» bilan boshlanadi. Bu kalit endi oshkor bo'ldi deb hisoblang va yangisini yarating.";; esac
    [[ $2 =~ ^age1[0-9a-z]{50,}$ ]] || die "ochiq kalit noto'g'ri (age1… bo'lishi kerak)"; KEYS+=("$2"); shift 2;;
  --remote) [ $# -ge 2 ] || die "--remote <nom:papka>"; REMOTE="$2"; shift 2;;
  *) sed -n '5,12p' "$0" | sed 's/^# \{0,3\}//'; exit 2;; esac; done
[ -n "$MODE" ] || { sed -n '5,12p' "$0" | sed 's/^# \{0,3\}//'; exit 2; }
[[ $REMOTE =~ ^[A-Za-z0-9_-]+:[A-Za-z0-9_./-]+$ ]] || die "--remote ko'rinishi: nom:papka"
RN="${REMOTE%%:*}"
opt(){ awk -v r="[$RN]" -v k="$1" '$0 == r {on=1; next} /^\[/ {on=0} on && $1 == k {print $3}' "$RC" 2>/dev/null; }   # faqat type / scope o'qiladi — token emas
drive_ok(){ [ -f "$RC" ] || return 1; [ -n "$(opt type)" ] || return 1; [ "$(opt type)" != drive ] || { [ "$(opt scope)" = drive.file ] && [ -n "$(opt client_id)" ]; }; }
# iqror-auth xizmatining papkasi, foydalanuvchisi va node'i (ogohlantirish shu yerdan ishlaydi)
svc(){ systemctl show -p "$1" --value iqror-auth 2>/dev/null || true; }
WD=$(svc WorkingDirectory); WD=${WD#!}; AD=""; for d in "$WD" "$WD/auth"; do [ -n "$d" ] && [ -f "$d/backup-alert.cjs" ] && AD="$d" && break; done
AU=$(svc User); ND=$(svc ExecStart | sed -n 's/.*path=\([^ ;]*\).*/\1/p' | head -n 1)
croncut(){ crontab -u "$1" -l 2>/dev/null | { grep -avF -- "$2" || true; }; }   # $2 belgili qatorlarsiz

if [ "$MODE" = --check ]; then
  s(){ if [ "$1" = 0 ]; then echo "✓ $2"; else echo "— $2: yo'q"; fi; }
  { command -v age >/dev/null && s 0 "age (shifrlash)"; } || s 1 "age (shifrlash)"
  { command -v rclone >/dev/null && s 0 "rclone"; } || s 1 "rclone"
  { drive_ok && s 0 "tashqi joy ruxsati ($RN, $(opt type) $(opt scope))"; } || s 1 "tashqi joy ruxsati ($RN, faqat drive.file)"
  { [ -s "$KF" ] && s 0 "ochiq kalit: $(grep -c '^age1' "$KF") ta"; } || s 1 "ochiq kalit"
  { crontab -l 2>/dev/null | grep -aqF -- "$MARK" && s 0 "cron"; } || s 1 "cron"
  { [ -n "$AD" ] && s 0 "ogohlantirish skripti ($AD)"; } || s 1 "ogohlantirish skripti (avval saytni yangilang)"
  [ -f /var/lib/iqror-offsite/status.json ] && cat /var/lib/iqror-offsite/status.json
  exit 0
fi
if [ "$MODE" = --remove ]; then
  C=$(croncut root "$MARK"); printf '%s\n' "$C" | crontab -u root -
  if [ -n "$AU" ]; then C=$(croncut "$AU" "$AMARK"); printf '%s\n' "$C" | crontab -u "$AU" -; fi
  echo "✓ cron qatorlari olib tashlandi. Nusxalar, sozlama va kalitlar joyida."; exit 0
fi
install -d -m 700 "$E"
if [ "$MODE" = --drive ]; then
  printf 'Client ID: '; IFS= read -r CI; [[ $CI =~ ^[A-Za-z0-9._-]+\.apps\.googleusercontent\.com$ ]] || die "Client ID «….apps.googleusercontent.com» bilan tugashi kerak"
  printf "Client secret (ko'rinmaydi): "; IFS= read -rs CS; echo; [[ $CS =~ ^[A-Za-z0-9_-]{10,}$ ]] || die "Client secret noto'g'ri"
  echo "Endi brauzeri bor kompyuteringizda (rclone o'rnatilgan) shu buyruqni bajaring va Google'da ruxsat bering:"
  echo "  rclone authorize drive $(printf '{"client_id":"%s","client_secret":"%s","scope":"drive.file"}' "$CI" "$CS" | base64 -w0 | tr -d '=')"
  printf '%s' "Chiqqan {\"access_token\":…} qatorini qo'ying (ko'rinmaydi) va Enter bosing: "; IFS= read -rs T; echo
  [[ $T == '{'*'"refresh_token"'*'}' ]] || die "bu ruxsat qatori emas — {\"access_token\":… bilan boshlanib, } bilan tugashi kerak"
  { [ ! -f "$RC" ] || awk -v r="[$RN]" '$0 == r {skip=1; next} /^\[/ {skip=0} !skip' "$RC"; printf '[%s]\ntype = drive\nclient_id = %s\nclient_secret = %s\nscope = drive.file\ntoken = %s\n' "$RN" "$CI" "$CS" "$T"; } > "$RC.new"
  T=""; CS=""; mv -f "$RC.new" "$RC"; chmod 600 "$RC"
  rclone --config "$RC" mkdir "$REMOTE" 2>/dev/null && rclone --config "$RC" lsf "$REMOTE" >/dev/null 2>&1 || die "ruxsat ishlamadi — qaytadan oling"
  echo "✓ ruxsat ishlayapti: server Drive'da faqat o'zi yaratgan fayllarni ko'radi. Keyingi qadam: --key age1…"; exit 0
fi

# ---- o'rnatish ----
command -v rclone >/dev/null || die "rclone o'rnatilmagan: sudo apt install -y rclone"
drive_ok || die "tashqi joy ruxsati yo'q yoki juda keng ($RC, [$RN]: Drive uchun scope = drive.file va o'z client_id'ingiz shart) — avval: sudo bash $0 --drive"
command -v age >/dev/null || { echo "age o'rnatilyapti…"; apt-get install -y -q age >/dev/null || die "age o'rnatilmadi: sudo apt update && sudo apt install -y age"; }
for f in offsite.sh restore.sh; do bash -n "$HERE/$f"; done
install -o root -g root -m 755 "$HERE/offsite.sh" "$SB/iqror-offsite.sh"; install -o root -g root -m 755 "$HERE/restore.sh" "$SB/iqror-restore.sh"
printf '%s\n' "${KEYS[@]}" > "$KF"; chmod 600 "$KF"
if [ ! -f "$CONF" ]; then RD=$(cd "$HERE/../.." && pwd); printf 'OFFSITE_REMOTE=%s\nREPO_DIR=%q\n' "$REMOTE" "$RD" > "$CONF"; else sed -i "s|^OFFSITE_REMOTE=.*|OFFSITE_REMOTE=$REMOTE|" "$CONF"; fi; chmod 600 "$CONF"
# qo'riqchi skript faqat Google Drive uchun: boshqa joyda (o'z qulfi bor S3, sftp) «.saqlandi» belgisi kutilmaydi
sed -i '/^OFFSITE_GUARD=/d' "$CONF"; if [ "$(opt type)" = drive ]; then echo OFFSITE_GUARD=1 >> "$CONF"; else echo OFFSITE_GUARD=0 >> "$CONF"; fi
echo "Birinchi nusxa olinyapti…"; "$SB/iqror-offsite.sh" --with-backup || die "birinchi nusxa ketmadi — cron O'RNATILMADI (yuqoridagi sabab)"
C=$(croncut root "$MARK")   # avval o'qib olinadi, keyin yoziladi
{ [ -z "$C" ] || printf '%s\n' "$C"; echo "50 22 * * * $SB/iqror-offsite.sh >> $LOGD/iqror-offsite.log 2>&1 $MARK"; echo "0 8,13 * * * $SB/iqror-offsite.sh --with-backup >> $LOGD/iqror-offsite.log 2>&1 $MARK"; } | crontab -u root -
if [ -n "$AD" ] && [ -n "$AU" ] && [ -n "$ND" ]; then
  touch "$LOGD/iqror-backup-alert.log"; chown "$AU" "$LOGD/iqror-backup-alert.log"
  C=$(croncut "$AU" "$AMARK")
  { [ -z "$C" ] || printf '%s\n' "$C"; echo "20 * * * * cd $AD && $ND backup-alert.cjs >> $LOGD/iqror-backup-alert.log 2>&1 $AMARK"; } | crontab -u "$AU" -
  echo "✓ Telegram ogohlantirish har soatda tekshiradi"
else echo "⚠️ ogohlantirish o'rnatilmadi: iqror-auth papkasida backup-alert.cjs yo'q — saytni yangilab, qayta ishga tushiring"; fi
echo "✓ o'rnatildi: har kuni 3 marta (Toshkent 03:50, 13:00, 18:00) shifrlangan to'liq nusxa ketadi."
echo "  ENDI SINANG: nusxani kompyuterga yuklab, yopiq kalit bilan oching (docs/zaxira/README.md, 4-qadam). Ochilmaguncha eski nusxalashni o'chirmang."
