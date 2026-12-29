#!/usr/bin/env bash
# =====================================================================
# install-alert-cron.sh — «zaxira olinmadi / eskirdi / chala» ogohlantirishi (auth/backup-alert.cjs) uchun BITTA cron qatori: har soatda.
#   Tashqi nusxadan (offsite-setup.sh) MUSTAQIL — serverdagi tungi zaxirani hozirdan kuzatadi. offsite-setup.sh ham aynan shu qatorni
#   (belgi: iqror-backup-alert) qo'yadi — takrorlanmaydi. Xabar: Telegram ulangan Direktorga, 08:00–21:59, har muammo uchun kuniga bir marta.
#     bash ~/iqror-repo/migration/deploy/install-alert-cron.sh            o'rnatish / yangilash
#     bash ~/iqror-repo/migration/deploy/install-alert-cron.sh --remove   olib tashlash
#   Sinov (hech narsa yubormaydi) — oxirida chiqadigan --dry buyrug'i. Boshqa cron qatorlari o'zgarmaydi.
# =====================================================================
set -euo pipefail
MARK='# iqror-backup-alert'; LOG=/var/log/iqror-backup-alert.log
SUDO=""; [ "$(id -u)" = 0 ] || SUDO=sudo
svc(){ systemctl show -p "$1" --value iqror-auth 2>/dev/null || true; }
WD=$(svc WorkingDirectory); WD=${WD#!}; AD=""
for d in "$WD" "$WD/auth"; do if [ -n "$d" ] && $SUDO test -f "$d/backup-alert.cjs"; then AD="$d"; break; fi; done
AU=$(svc User); ND=$(svc ExecStart | sed -n 's/.*path=\([^ ;]*\).*/\1/p' | head -n 1)
if [ -z "$AD" ] || [ -z "$AU" ] || [ -z "$ND" ]; then echo "❌ iqror-auth xizmati papkasida backup-alert.cjs topilmadi — avval saytni yangilang (deploy)"; exit 1; fi
# «crontab yo'q» va «o'qib bo'lmadi» farqlanadi: o'qilmasa — hech narsa yozilmaydi.
EF=$(mktemp); trap 'rm -f "$EF"' EXIT; rc=0
CUR=$(LC_ALL=C $SUDO crontab -u "$AU" -l 2>"$EF") || rc=$?
if [ "$rc" != 0 ] && ! grep -q 'no crontab for' "$EF"; then echo "❌ $AU crontab'i o'qilmadi — tegilmadi"; exit 1; fi
NEW=$(printf '%s\n' "$CUR" | { grep -avF -- "$MARK" || true; } | sed '/^$/d')
if [ "${1:-}" != --remove ]; then
  $SUDO touch "$LOG"; $SUDO chown "$AU" "$LOG"
  NEW="$NEW"$'\n'"20 * * * * cd $AD && $ND backup-alert.cjs >> $LOG 2>&1 $MARK"
fi
printf '%s\n' "$NEW" | sed '/^$/d' | $SUDO crontab -u "$AU" -
if [ "${1:-}" = --remove ]; then echo "✓ ogohlantirish cron'i olib tashlandi ($AU)"; exit 0; fi
echo "✓ zaxira ogohlantirishi har soatda tekshiradi ($AU). Sinov (yubormaydi): cd $AD && sudo -u $AU $ND backup-alert.cjs --dry"
