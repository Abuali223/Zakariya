#!/usr/bin/env bash
# =====================================================================
# rollback.sh — sayt va server kodini deploy'dan OLDINGI holatga qaytarish (bazaga TEGMAYDI, kalitlar — config.json — o'zgarmaydi).
#   bash ~/iqror-repo/migration/deploy/rollback.sh --royxat          mavjud arxivlar (vaqtlari)
#   bash ~/iqror-repo/migration/deploy/rollback.sh <vaqt>            sayt + server kodi, so'ng xizmatlar qayta ishga tushadi
#   bash ~/iqror-repo/migration/deploy/rollback.sh <vaqt> server     faqat server kodi     (… sayt — faqat sahifalar)
#   <vaqt> — deploy chiqishining oxirida ham yoziladi. Arxivlar 14 kun saqlanadi. Yangi baza eski sahifa va eski server kodi bilan ishlaydi.
#   Oldinga qaytish — oddiy deploy.
# =====================================================================
set -euo pipefail
REPO="$HOME/iqror-repo"; WEB=/var/www/iqror
if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then echo "❌ sudo'SIZ ishga tushiring"; exit 1; fi
cd "$REPO" 2>/dev/null || { echo "❌ $REPO topilmadi"; exit 1; }
. "$REPO/migration/deploy/lib.sh"
T="${1:-}"; NIMA="${2:-hammasi}"
if [ "$T" = --royxat ]; then
  sudo find "$BK" -maxdepth 1 -type f -name 'web_*.tgz' -printf '%f\n' | sed -n 's/^web_\([0-9]\{8\}_[0-9]\{6\}\)\.tgz$/\1/p' | sort -r | head -n 20; exit 0
fi
[[ $T =~ ^[0-9]{8}_[0-9]{6}$ ]] || { sed -n '4,7p' "$0" | sed 's/^# \{0,3\}//'; exit 2; }
case "$NIMA" in hammasi|server|sayt) ;; *) echo "❌ «$NIMA» — hammasi, server yoki sayt bo'lsin"; exit 2;; esac
deploy_lock || exit 1
sudo test -f "$BK/web_$T.tgz" || { echo "❌ $T arxivi yo'q. Mavjudlari: bash $0 --royxat"; exit 1; }
rc=0
if [ "$NIMA" != server ]; then rb_restore_web "$T" || { echo "❌ sayt qaytarilmadi"; rc=1; }; fi
if [ "$NIMA" != sayt ]; then
  rb_restore_server "$T" || rc=1
  L=""; NODE_BIN=$(command -v node || true)
  for s in iqror-pay iqror-ai iqror-auth iqror-sheets; do
    systemctl cat "$s" >/dev/null 2>&1 || continue
    if systemctl is-enabled --quiet "$s" 2>/dev/null || systemctl is-active --quiet "$s" 2>/dev/null; then L="$L $s:$(svc_port "$s" "$(code_dir_of "$s")" "${NODE_BIN:-node}")"; fi
  done
  if [ -n "$L" ]; then
    sudo systemctl restart $(for x in $L; do printf '%s ' "${x%%:*}"; done) || true
    svc_wait "$L" || rc=1
  fi
fi
if [ "$rc" = 0 ]; then echo "✅ $T dagi holatga qaytarildi ($NIMA). Baza o'zgarmadi. Ochiq sahifalarni yangilang (Ctrl+Shift+R)."
else echo "❌ To'liq qaytarilmadi — yuqoridagi qatorlarni o'qing. Log: sudo journalctl -u iqror-auth -u iqror-pay -u iqror-ai -n 50 --no-pager"; fi
exit "$rc"
