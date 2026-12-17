#!/usr/bin/env bash
# =====================================================================
# node-upgrade.sh — iqror-auth / iqror-pay / iqror-ai / iqror-sheets xizmatlari ishlatadigan tizim Node.js'ini (/usr/bin/node)
#   NodeSource apt omboridan 24 LTS ga yangilaydi (supabase-js 2.119+ Node 22+ ni talab qiladi; Node 20 — 2026-04-30 dan buyon
#   xavfsizlik yangilanishi olmaydi). Barcha xizmat sinovlari Node 24 da o'tgan (tests/server-1215.test.mjs bilan birga).
#   XAVFSIZ:
#     * eski paket zaxiraga yuklab olinadi va NodeSource ombor fayli nusxalanadi — /var/backups/iqror-node-<vaqt>/;
#     * yangilangach har ishlab turgan xizmat birma-bir qayta ishga tushirilib tekshiriladi (auth / pay / ai — /health;
#       sheets — qayta-qayta yiqilmayaptimi);
#     * biror qadam yoki xizmat ishlamasa — eski Node paketi qaytariladi (dpkg -i), ombor fayli tiklanadi, xizmatlar qayta
#       ishga tushiriladi.
#   Faqat NodeSource orqali o'rnatilgan Node'ni yangilaydi (nvm, snap, qo'lda o'rnatilgan — «qo'lda» deydi, tegmaydi).
#   Node allaqachon 22+ bo'lsa — hech narsa qilmaydi.
#
#   Ishlatish (sudo'SIZ — kerakli joyda o'zi sudo so'raydi; server-1215.sh 5-qadami ham shuni chaqiradi):
#     bash ~/iqror-repo/migration/deploy/node-upgrade.sh --check   # faqat tekshiradi
#     bash ~/iqror-repo/migration/deploy/node-upgrade.sh           # rejani ko'rsatadi, «ha» deyilsa bajaradi
#     bash ~/iqror-repo/migration/deploy/node-upgrade.sh --yes     # tasdiqsiz
#   Muhit: NODE_TARGET (standart 24).
# =====================================================================
set -uo pipefail
MODE=apply; YES=0
for a in "$@"; do case "$a" in --check) MODE=check;; --yes|-y) YES=1;; -h|--help) sed -n '3,/^# ====/p' "$0" | sed '$d'; exit 0;; *) echo "Noma'lum parametr: $a (--check | --yes)"; exit 2;; esac; done
TARGET="${NODE_TARGET:-24}"
NODE_BIN="${NODE_BIN:-/usr/bin/node}"; APT_SRC="${APT_SRC:-/etc/apt/sources.list.d}"; BK_ROOT="${BK_ROOT:-/var/backups}"
TS="$(date +%Y%m%d-%H%M%S)"
OK=(); WARN=(); FAIL=()
ok(){ echo "   ✅ $*"; OK+=("$*"); }
warn(){ echo "   ⚠️  $*"; WARN+=("$*"); }
fail(){ echo "   ❌ $*"; FAIL+=("$*"); }
summary(){
  echo; echo "================ XULOSA (Node) ================"
  echo "✅ ${#OK[@]}   ⚠️  ${#WARN[@]}   ❌ ${#FAIL[@]}   (rejim: $MODE)"
  for x in ${WARN[@]+"${WARN[@]}"}; do echo "⚠️  $x"; done
  for x in ${FAIL[@]+"${FAIL[@]}"}; do echo "❌ $x"; done
  [ ${#FAIL[@]} = 0 ]
}
if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  echo "❌ sudo'SIZ ishga tushiring: bash $0  (kerakli joyda o'zi sudo so'raydi)"; exit 1
fi
command -v python3 >/dev/null || { echo "❌ python3 topilmadi"; exit 1; }
command -v curl >/dev/null || { echo "❌ curl topilmadi"; exit 1; }
sudo -v || { echo "❌ sudo kerak"; exit 1; }
LOG=$(mktemp); trap 'rm -f "$LOG"' EXIT

maj(){ "$NODE_BIN" -v 2>/dev/null | sed -E 's/^v([0-9]+).*/\1/'; }
CURV=$("$NODE_BIN" -v 2>/dev/null); CURM=$(maj)
echo "==> Node.js: ${CURV:-topilmadi} ($NODE_BIN)"
if [ -z "$CURV" ]; then warn "$NODE_BIN topilmadi — o'tkazildi"; summary; exit
fi
if [ "${CURM:-0}" -ge 22 ] 2>/dev/null; then ok "Node $CURV — talab (22+) bajarilgan, yangilash shart emas"; summary; exit
fi
PKG=$(dpkg -S "$(readlink -f "$NODE_BIN")" 2>/dev/null | head -1 | cut -d: -f1)
OLDVER=$(dpkg-query -W -f='${Version}' nodejs 2>/dev/null)
SRC=$(grep -lE 'deb\.nodesource\.com/node_[0-9]+\.x' "$APT_SRC"/*.list "$APT_SRC"/*.sources 2>/dev/null | head -1)
if [ "$PKG" != nodejs ] || [ -z "$OLDVER" ]; then
  warn "Node «nodejs» apt paketidan emas (${PKG:-noma‘lum}: nvm / snap / qo'lda o'rnatilgan) — avtomatik yangilanmaydi; qo'lda Node 24 LTS o'rnating va xizmatlarni qayta ishga tushiring"
  summary; exit
fi
if [ -z "$SRC" ]; then
  warn "NodeSource ombori ($APT_SRC) topilmadi — avtomatik yangilanmaydi; qo'lda: https://github.com/nodesource/distributions (node_$TARGET.x)"
  summary; exit
fi
FROM=$(grep -oE 'deb\.nodesource\.com/node_[0-9]+\.x' "$SRC" | head -1 | sed -E 's#.*node_([0-9]+)\.x#\1#')

# ishlab turgan xizmatlar va ularning /health portlari (har xizmatning o'z config.json'idan; maxfiy maydonlar o'qilmaydi)
svc_port(){ # unit papka kalit standart
  local wd c v
  wd=$(systemctl show -p WorkingDirectory --value "$1" 2>/dev/null | sed 's/^[-!@+:]*//'); [ -n "$wd" ] && [ "$wd" != "~" ] || wd=/opt/iqror
  c="$wd/$2/config.json"; v=""
  sudo test -f "$c" && v=$(sudo python3 -c 'import json, sys
v = json.load(open(sys.argv[1], encoding="utf-8")).get(sys.argv[2])
print(v if isinstance(v, int) or (isinstance(v, str) and v.isdigit()) else "")' "$c" "$3" 2>/dev/null)
  echo "${v:-$4}"
}
ACTIVE=""
for s in iqror-auth iqror-pay iqror-ai iqror-sheets; do systemctl is-active --quiet "$s" 2>/dev/null && ACTIVE="$ACTIVE $s"; done
ACTIVE="${ACTIVE# }"
AUTH_PORT=$(svc_port iqror-auth auth authPort 8792); PAY_PORT=$(svc_port iqror-pay payments port 8790); AI_PORT=$(svc_port iqror-ai ai-assistant port 8791)
svc_ok(){ # xizmat qayta ishga tushgach 20 s ichida sog'lommi
  local s=$1 i r0 h
  r0=$(systemctl show -p NRestarts --value "$s" 2>/dev/null)
  for i in $(seq 1 20); do
    sleep 1
    systemctl is-active --quiet "$s" || continue
    case "$s" in
      iqror-auth) h=$(curl -s --max-time 2 "http://127.0.0.1:$AUTH_PORT/health" 2>/dev/null); [ "$h" = ok ] && return 0;;
      iqror-pay)  h=$(curl -s --max-time 2 "http://127.0.0.1:$PAY_PORT/health" 2>/dev/null); [ "$h" = ok ] && return 0;;
      iqror-ai)   h=$(curl -s -o /dev/null -w '%{http_code}' --max-time 2 "http://127.0.0.1:$AI_PORT/health" 2>/dev/null); [ "$h" = 200 ] && return 0;;
      *)          [ "$i" -ge 6 ] && [ "$(systemctl show -p NRestarts --value "$s" 2>/dev/null)" = "$r0" ] && return 0;;
    esac
  done
  return 1
}

echo
echo "==> Reja: Node $CURV → $TARGET LTS (NodeSource: $(basename "$SRC") — node_${FROM}.x → node_${TARGET}.x)"
echo "   zaxira: eski paket (nodejs $OLDVER) va ombor fayli → $BK_ROOT/iqror-node-$TS/"
echo "   so'ng qayta ishga tushirilib tekshiriladi: ${ACTIVE:-(ishlab turgan iqror xizmati yo‘q)}; xato bo'lsa — Node $CURV ga qaytariladi"
if [ "$MODE" = check ]; then echo "   (tekshiruv) hech narsa o'zgarmadi"; ok "reja tayyor: Node $CURV → $TARGET"; summary; exit; fi
if [ "$YES" != 1 ]; then
  read -r -p "Bajarilsinmi? (ha/yo'q): " ans; case "$ans" in ha|Ha|HA|h|y|yes) ;; *) echo "To'xtatildi — hech narsa o'zgarmadi."; exit 0;; esac
fi

BK="$BK_ROOT/iqror-node-$TS"
APTO=(-o DPkg::Lock::Timeout=120)
# 1) zaxira: ombor fayli va ESKI paket (.deb) — qaytarish internetga / omborga bog'liq bo'lmasin
if ! { sudo install -d -m 0755 "$BK" && sudo cp -p "$SRC" "$BK/"; }; then fail "zaxira papkasi yaratilmadi — o'zgarmadi"; summary; exit; fi
sudo sh -c 'cd "$1" && apt-get download "nodejs=$2"' sh "$BK" "$OLDVER" >>"$LOG" 2>&1
DEB=$(ls "$BK"/nodejs_*.deb 2>/dev/null | head -1)
if [ -z "$DEB" ]; then fail "eski paket (nodejs $OLDVER) zaxiraga yuklab olinmadi — qaytarish imkoni bo'lmagani uchun yangilanmadi ($(tail -1 "$LOG"))"; summary; exit; fi
restore_src(){ sudo cp -p "$BK/$(basename "$SRC")" "$SRC"; sudo apt-get "${APTO[@]}" update >>"$LOG" 2>&1; }
rollback(){ # eski Node + ombor + xizmatlar
  sudo dpkg -i "$DEB" >>"$LOG" 2>&1; restore_src
  local s bad=""
  for s in $ACTIVE; do sudo systemctl restart "$s"; svc_ok "$s" || bad="$bad $s"; done
  RB_BAD="${bad# }"
}
# 2) ombor → node_TARGET.x, yangi versiya bormi
sudo sed -i -E "s#(deb\.nodesource\.com/node_)[0-9]+(\.x)#\1${TARGET}\2#g" "$SRC"
sudo apt-get "${APTO[@]}" update >>"$LOG" 2>&1
CAND=$(apt-cache policy nodejs 2>/dev/null | sed -n 's/^ *Candidate: *//p' | head -1)
if [ "${CAND%%.*}" != "$TARGET" ]; then
  restore_src; fail "NodeSource'da node_${TARGET}.x paketi topilmadi (Candidate: ${CAND:-yo‘q}) — ombor qaytarildi, Node o'zgarmadi"; summary; exit
fi
# 3) o'rnatish
if ! sudo env DEBIAN_FRONTEND=noninteractive apt-get "${APTO[@]}" install -y -o Dpkg::Options::=--force-confold nodejs >>"$LOG" 2>&1 || [ "$(maj)" != "$TARGET" ]; then
  RB_BAD=""; rollback
  fail "Node $TARGET o'rnatilmadi ($(tail -1 "$LOG")) — Node $("$NODE_BIN" -v 2>/dev/null) ga qaytarildi${RB_BAD:+; DIQQAT: qaytarishdan keyin ishlamayotgan xizmat: $RB_BAD}"
  sudo cp "$LOG" "$BK/upgrade.log" 2>/dev/null; summary; exit
fi
NEWV=$("$NODE_BIN" -v 2>/dev/null)
# 4) xizmatlar birma-bir
BAD=""
for s in $ACTIVE; do
  sudo systemctl restart "$s"
  if svc_ok "$s"; then echo "   · $s — Node $NEWV bilan ishlayapti"; else BAD="$BAD $s"; break; fi
done
BAD="${BAD# }"
if [ -n "$BAD" ]; then
  RB_BAD=""; rollback
  fail "$BAD Node $NEWV bilan ishlamadi — Node $("$NODE_BIN" -v 2>/dev/null) ga qaytarildi (journalctl -u $BAD -n 50)${RB_BAD:+; DIQQAT: qaytarishdan keyin ham ishlamayotgan xizmat: $RB_BAD}"
else
  ok "Node $CURV → $NEWV; xizmatlar ishlayapti: ${ACTIVE:-—} (zaxira: $BK)"
fi
sudo cp "$LOG" "$BK/upgrade.log" 2>/dev/null
summary
