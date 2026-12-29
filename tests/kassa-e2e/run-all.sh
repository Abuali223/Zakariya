#!/usr/bin/env bash
# =====================================================================
# «Kassa» brauzer ssenariylari — hammasi ketma-ket, har biri YANGI stend bilan (LOKAL; ishga-tushirish.md §3.2, 3-qadam).
#   bash run-all.sh                     — to'liq to'plam: kassa 1–30 + to'lov va eski oqimlar (dev va prod zanjir) + arxiv, sotuvchi, uy vazifasi,
#                                          to'lov biriktirish sababi, F3.1 sanalar, dizayn
#   bash run-all.sh k5 k3 pay:dev ui     — tanlanganlari (kN, kh — kassir hisobotlari, op — bosh kitob boshlang'ich qoldig'i, ba — bazadagi bitta amallar, oq — oila qoidalari, hj — bolaning hujjat raqamlari, pdf — PDF yuklash, pay:dev|prod, legacy:dev|prod, ar — o'quvchilar arxivi, sl — «Sotuvchi» roli, hw — uy vazifasi,
#                                          pb — biriktirilmagan to'lov sababi va telefon takliflari, f31 — yakunlangan sana va provayder qaytarishi,
#                                          vd — oylik vedomosti tartibi va hujjatlar, kt — maoshning karta / naqd qismi, ui — yagona dizayn). Dizayn bitta — yangi (v2); eski dizayn (v1) 2026-11-24 da olib tashlangan,
#                                          «kN:v2» kabi eski yozuv ham qabul qilinadi, «:v1» — rad.
#   Natija: local/out/<vaqt>/summary.txt (har qator: rc, JAMI, fail soni; dev zanjirda direct — detektor jurnali, F2.9) va har ssenariy chiqishi; oxirida xulosa.
#   Kutilgan sonlar — README.md («Kutilgan natija»). Hamma qatorda fail=0 va rc=0 bo'lishi kerak.
# =====================================================================
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/env.sh"
OUT="$E2E_LOCAL/out/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$OUT"; SUM="$OUT/summary.txt"; : > "$SUM"
export E2E_OUT="$OUT/shots"
fresh(){ timeout 600 bash "$E2E_DIR/stand.sh" reset "$1" > "$OUT/reset.out" 2>&1 < /dev/null || { echo "$2: STEND QURILMADI (reset.out)" >> "$SUM"; return 1; }; }
one(){
  local tag=$1 file=$2 arg=${3:-}
  timeout 600 node "$E2E_DIR/scenarios/$file" $arg > "$OUT/$tag.out" 2>&1 < /dev/null; local rc=$?
  # F2.9: ssenariy davomida pul jadvallariga to'g'ridan-to'g'ri yozuvlar (detektor jurnali; faqat dev zanjirda) — 0 bo'lishi kerak:
  #   sahifaning birorta amali to'lov, faktura to'lovi, avans yoki hujjatsiz xarajatni tizim funksiyasini chetlab yozmasin
  local dn=""
  if [ "$(e2e_psql -q -At -d "$E2E_DB" -c "select to_regclass('public.fin_direct_log') is not null" 2>/dev/null)" = t ]; then
    dn=" | direct=$(e2e_psql -q -At -d "$E2E_DB" -c 'select count(*) from public.fin_direct_log' 2>/dev/null)"; fi
  echo "$tag: rc=$rc | $(grep -E 'JAMI' "$OUT/$tag.out" | tail -1) | fail=$(grep -cE '^FAIL|XATO' "$OUT/$tag.out")$dn" >> "$SUM"
}
run(){   # kN | pay:dev|prod | legacy:dev|prod | ar | sl | hw | pb | f31 | vd | ui
  local spec=$1 name=${1%%:*} var=${1##*:}
  [ "$var" = "$spec" ] && var=v2   # variant yozilmagan — yagona dizayn
  case "$name:$var" in *:v1) echo "$spec: eski dizayn (v1) olib tashlangan — faqat v2" >> "$SUM"; return ;; esac
  case "$name" in
    k1) fresh dev "$spec" && one "$name.$var" e2e-kassa.cjs "$var" ;;
    k[0-9]|k[1-3][0-9]) fresh dev "$spec" && one "$name.$var" "e2e-kassa${name#k}.cjs" "$var" ;;
    kh) fresh dev "$spec" && one "$name" e2e-kassa-hisobot.cjs ;;   # kassir hisobotlari (reliz 61): kun yopilganda hisobotlar oynasi, kunlik / oylik hisobot
    pay|legacy) fresh "$var" "$spec" && one "$name.$var" "e2e-$name.cjs" ;;
    ar) fresh dev "$spec" && one "$name.$var" e2e-arxiv.cjs "$var" ;;   # o'quvchilar arxivi (egasi 2026-11-18)
    sl) fresh dev "$spec" && one "$name.$var" e2e-sales.cjs "$var" ;;   # «Sotuvchi» roli (egasi 2026-11-19)
    hw) fresh dev "$spec" && one "$name.$var" e2e-uyvazifa.cjs "$var" ;;   # uy vazifasi bajarilishi (egasi 2026-11-30: baho qo'yilmaydi)
    pb) fresh dev "$spec" && one "$name.$var" e2e-biriktirish.cjs "$var" ;;   # biriktirilmagan to'lov sababi, telefon takliflari (egasi 2026-12-03)
    f31) fresh dev "$spec" && one "$name.$var" e2e-f31.cjs "$var" ;;   # moliya rejasi F3.1: yakunlangan sana, provayder qaytarishi
    vd) fresh dev "$spec" && one "$name.$var" e2e-vedomost.cjs "$var" ;;   # oylik vedomosti tartibi, hujjatlarni qayta chop etish (egasi 2026-12-24)
    kt) fresh dev "$spec" && one "$name" e2e-karta.cjs ;;   # maoshning karta va naqd qismi (reliz 72; egasi 2026-12-26)
    op) fresh dev "$spec" && one "$name" e2e-boshlangich.cjs ;;   # bosh kitobning boshlang'ich qoldig'i varag'i (2026-12-29)
    ba) fresh dev "$spec" && one "$name" e2e-amallar.cjs ;;   # bazadagi bitta amallar: davomat, sinf rahbari, narxlar, shubhali skanlar (reliz 78)
    oq) fresh dev "$spec" && one "$name" e2e-oila.cjs ;;   # avans faqat aka-ukaga; telefoni mos kelmagan ota-ona — sinf rahbari tasdig'i (egasi 2026-12-29)
    hj) fresh dev "$spec" && one "$name" e2e-hujjat.cjs ;;   # bolaning hujjat raqamlari va sog'liq izohi: kim ko'radi, kim kiritadi (egasi 2026-12-29)
    pdf) fresh dev "$spec" && one "$name" e2e-pdf.cjs ;;   # hisobot va ro'yxatlar PDF da (reliz 68; egasi 2026-12-24)
    ui) fresh dev "$spec" && one "$name" e2e-ui.cjs ;;   # yagona dizayn (egasi 2026-11-24)
    *) echo "$spec: noma'lum ssenariy" >> "$SUM" ;;
  esac
}
if [ $# -gt 0 ]; then SPECS=("$@"); else
  SPECS=(); for n in 5 3 1 2 4 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do SPECS+=("k$n"); done
  SPECS+=(kh vd kt op ba oq hj pdf pay:dev legacy:dev pay:prod legacy:prod ar sl hw pb f31 ui)
fi
for s in "${SPECS[@]}"; do run "$s"; done
bash "$E2E_DIR/stand.sh" down >/dev/null 2>&1 || true
cat "$SUM"
bad=$(grep -cvE 'rc=0 \| .*JAMI.* \| fail=0( \| direct=0)?$' "$SUM" || true)
echo "----"; [ "$bad" = 0 ] && echo "NATIJA: ${#SPECS[@]} ta o'tish — hammasi o'tdi ($OUT)" || echo "NATIJA: $bad ta qatorda muammo — $OUT"
[ "$bad" = 0 ]
