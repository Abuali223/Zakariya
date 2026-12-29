#!/usr/bin/env bash
# =====================================================================
# Barcha node sinovlari BITTA buyruqda. Ro'yxat yozilmaydi: repodagi har *.test.mjs / *.test.cjs o'zi topiladi —
#   yangi sinov unutilib qolmaydi. Tarmoq, baza va kalit kerak emas (npm paketlari kerak bo'lgan sinovlar o'zi o'tkazib yuboradi).
#   bash tests/run-node.sh              — hammasi, joylash sinovlaridan tashqari (~1 daqiqa)
#   bash tests/run-node.sh joylash      — faqat joylash sinovlari (deploy, zaxira, tiklash; sekin, root kerak)
#   bash tests/run-node.sh hammasi      — ikkalasi
#   Muhit: JOBS (nechta parallel, 4), SINOV_LOG (loglar papkasi)
#   Natija: yiqilgan va O'TKAZIB YUBORILGAN sinovlar alohida sanaladi («yashil» — hammasi tekshirildi degani emas).
#   Kod: 0 — hammasi o'tdi, 1 — yiqilgani bor.
# =====================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
mode=${1:-tez}
case "$mode" in tez|joylash|hammasi) ;; *) echo "ishlatish: bash tests/run-node.sh [tez|joylash|hammasi]" >&2; exit 2;; esac
SINOV_LOG=${SINOV_LOG:-$(mktemp -d)}; mkdir -p "$SINOV_LOG"; SINOV_LOG=$(cd "$SINOV_LOG" && pwd); export SINOV_LOG
export TZ=${TZ:-Asia/Tashkent}
JOY='^tests/(deploy-restore|server-1215|offsite|zaxira-qoriqchi)[^/]*$'
mapfile -t F < <(find . -name node_modules -prune -o -name .git -prune -o -type f \( -name '*.test.mjs' -o -name '*.test.cjs' \) -print | sed 's#^\./##' | sort \
  | case "$mode" in tez) grep -vE "$JOY";; joylash) grep -E "$JOY";; *) cat;; esac)
[ "${#F[@]}" -gt 0 ] || { echo "sinov topilmadi" >&2; exit 1; }
bitta(){   # har fayl o'z papkasidan yurgiziladi (nisbiy yo'llar); natija: kod<TAB>o'tkazib yuborilgan<TAB>fayl
  local f=$1 log rc skip
  log="$SINOV_LOG/${f//\//_}.log"
  (cd "$(dirname "$f")" && timeout "${SINOV_SEK:-600}" node "$(basename "$f")") > "$log" 2>&1; rc=$?
  skip=$(awk '/^# skipped [0-9]+/ {n+=$3} /O.TKAZILDI|O.TKAZIB YUBORILDI/ {m++} END {print n+0+m}' "$log")
  printf '%s\t%s\t%s\n' "$rc" "$skip" "$f"
}
export -f bitta
printf '%s\n' "${F[@]}" | xargs -P "${JOBS:-4}" -I{} bash -c 'bitta "$1"' _ {} | sort -k3 > "$SINOV_LOG/natija.txt"
while IFS=$'\t' read -r rc skip f; do
  if [ "$rc" != 0 ]; then
    echo "❌ $f (kod $rc)"; grep -nE '^not ok|✗|FAIL|Error' "$SINOV_LOG/${f//\//_}.log" | head -8 | cut -c1-240 | sed 's/^/     /'
  elif [ "$skip" != 0 ]; then echo "⏭  $f — $skip ta sinov o'tkazib yuborildi"; fi
done < "$SINOV_LOG/natija.txt"
bad=$(awk -F'\t' '$1!=0' "$SINOV_LOG/natija.txt" | wc -l); got=$(wc -l < "$SINOV_LOG/natija.txt")
echo "JAMI: ${#F[@]} ta fayl, $((got - bad)) tasi o'tdi, $bad tasi yiqildi; o'tkazib yuborilgan sinovlar: $(awk -F'\t' '{s+=$2} END {print s+0}' "$SINOV_LOG/natija.txt") (loglar: $SINOV_LOG)"
[ "$bad" = 0 ] && [ "$got" = "${#F[@]}" ]
