#!/usr/bin/env bash
# =====================================================================
# Barcha BAZA sinovlari BITTA buyruqda (lokal kompyuter va GitHub Actions). FAQAT sinov klasterida — jonli bazada ISHLAMAYDI (pastdagi
#   tekshiruv: masofaviy xost yoki «postgres» bazasida maktab jadvallari bo'lsa to'xtaydi). Ma'lumot to'qima.
#   bash migration/run-tests.sh                       — hammasi
#   bash migration/run-tests.sh toplam ['test-fin*.sql']  — zanjir (ikki marta: takror qo'llash xatosiz) va test-*.sql to'plamlari
#   bash migration/run-tests.sh poyga                 — parallel sinovlar, superusersiz zanjir, sahifa = baza hisob-kitoblari
#   bash migration/run-tests.sh yuklama               — zanjir ishlab turgan sayt ustida (test-chain-load.cjs; sintetik urug' bilan)
#   Muhit: PGHOST (soket papkasi yoki localhost), PGPORT, PGUSER=postgres (superuser), JOBS (4), SINOV_LOG (loglar papkasi)
#   Har to'plam o'z bazasida (shablon nusxasi) yuradi; bazalar (sinov_t_*, fx_sinov_*) oxirida o'chiriladi.
#   Kod: 0 — hammasi o'tdi, 1 — yiqilgani bor, 2 — boshlab bo'lmadi.
# =====================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
mode=${1:-hammasi} pat=${2:-test-*.sql}
case "$mode" in hammasi|toplam|poyga|yuklama) ;; *) sed -n '5,8p' "$0" >&2; exit 2;; esac
export PGHOST=${PGHOST:-/var/run/postgresql} PGPORT=${PGPORT:-5432} PGUSER=${PGUSER:-postgres}
case "$PGHOST" in /*|localhost|127.0.0.1|::1) ;; *) echo "❌ faqat lokal sinov klasteri (PGHOST=$PGHOST)" >&2; exit 2;; esac
q(){ PGOPTIONS='-c client_min_messages=warning' psql -qXAt -v ON_ERROR_STOP=1 "$@"; }   # faqat xizmat buyruqlari (sinovlar NOTICE'ni ham tekshiradi)
q -d postgres -c 'select 1' >/dev/null || { echo "❌ PostgreSQL'ga ulanib bo'lmadi: $PGHOST:$PGPORT ($PGUSER)" >&2; exit 2; }
[ "$(q -d postgres -c "select to_regclass('public.users') is null and to_regclass('public.payments') is null")" = t ] \
  || { echo "❌ bu klasterda maktab bazasi bor — sinov yurgizilmaydi" >&2; exit 2; }
SINOV_LOG=${SINOV_LOG:-$(mktemp -d)}; mkdir -p "$SINOV_LOG"; SINOV_LOG=$(cd "$SINOV_LOG" && pwd); export SINOV_LOG
TPL=sinov_t_shablon SEEDED=fx_sinov_yuklama bad=0
export PSQL_CMD="psql -h $PGHOST -p $PGPORT -U $PGUSER" TPL
yiq(){ bad=$((bad + 1)); echo "❌ $1"; }
yangi(){ q -d postgres -c "drop database if exists $1" -c "create database $1 template $2 encoding 'UTF8' lc_collate 'C' lc_ctype 'C'" 2>/dev/null; }
tozala(){ local d; for d in $(q -d postgres -c "select datname from pg_database where datname like 'sinov\_t\_%' or datname like 'fx\_sinov\_%'"); do q -d postgres -c "drop database if exists $d" >/dev/null 2>&1; done; }
trap tozala EXIT
export -f q

shablon(){
  q -d postgres -c "do \$\$ declare r text; begin foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if not exists (select 1 from pg_roles where rolname = r) then execute format('create role %I nologin', r); end if; end loop; alter role service_role bypassrls; end \$\$" || return 1
  yangi "$TPL" template0 && q -d "$TPL" -f tests/kassa-e2e/stubs.sql >/dev/null || return 1
  local i; for i in 1 2; do   # 2-marta — qayta deploy: o'sha zanjir xatosiz qo'llanishi shart
    if bash migration/chain.sh --dev --no-lock-timeout | psql -qX -d "$TPL" > "$SINOV_LOG/zanjir-$i.log" 2>&1; then echo "✅ zanjir, $i-marta"
    else echo "❌ zanjir, $i-marta: $(grep -E '^-> ' "$SINOV_LOG/zanjir-$i.log" | tail -1)"; grep -m3 -A2 ERROR "$SINOV_LOG/zanjir-$i.log"; return 1; fi
  done; }

toplam1(){   # natija: kod<TAB>PASS<TAB>FAIL<TAB>nom  (PASS yozmaydigan to'plam «N / N» jamini yozadi — shundan olinadi)
  local f=$1 n d t log rc p; n=$(basename "$f" .sql); d="sinov_t_$(printf %s "$n" | tr -c 'a-z0-9' _)"; log="$SINOV_LOG/$n.log"
  for t in 1 2 3 4 5 6; do q -d postgres -c "drop database if exists $d" -c "create database $d template $TPL" 2>/dev/null && break; sleep 1; done
  timeout 900 psql -X -d "$d" -f "$f" > "$log" 2>&1; rc=$?
  p=$(grep -c PASS "$log"); [ "$p" != 0 ] || p=$(sed -nE 's#^[a-z0-9-]+: ([0-9]+) / \1$#\1#p' "$log" | tail -1)
  printf '%s\t%s\t%s\t%s\n' "$rc" "${p:-0}" "$(grep -v JAMI "$log" | grep -cE '(^|[ |])FAIL( |$|:|\|)|(^|: )ERROR: ')" "$n"
  q -d postgres -c "drop database if exists $d" 2>/dev/null; }
export -f toplam1

toplam(){
  local S; S=$(cd migration && ls $pat 2>/dev/null | sed 's#^#migration/#'); [ -n "$S" ] || { yiq "sinov topilmadi: $pat"; return; }
  printf '%s\n' "$S" | xargs -P "${JOBS:-4}" -I{} bash -c 'toplam1 "$1"' _ {} | sort -t$'\t' -k4 > "$SINOV_LOG/toplam.txt"
  local rc p f n
  while IFS=$'\t' read -r rc p f n; do
    if [ "$rc" != 0 ] || [ "$f" != 0 ] || [ "$p" = 0 ]; then yiq "$n: kod $rc, PASS $p, FAIL $f"; grep -v JAMI "$SINOV_LOG/$n.log" | grep -E '(^|[ |])FAIL( |$|:|\|)|ERROR' | head -5 | cut -c1-300 | sed 's/^/     /'; fi
  done < "$SINOV_LOG/toplam.txt"
  echo "SQL to'plamlari: $(wc -l < "$SINOV_LOG/toplam.txt") / $(printf '%s\n' "$S" | wc -l) ta, PASS $(awk -F'\t' '{s+=$2} END {print s+0}' "$SINOV_LOG/toplam.txt")"
  [ "$(wc -l < "$SINOV_LOG/toplam.txt")" = "$(printf '%s\n' "$S" | wc -l)" ] || yiq "hamma to'plam natija bermadi"; }

bir(){   # nom, buyruq…  — bitta skript, chiqishi logda
  local n=$1 t0=$SECONDS; shift
  if timeout 1500 "$@" > "$SINOV_LOG/$n.log" 2>&1; then echo "✅ $n ($((SECONDS - t0)) s): $(tail -1 "$SINOV_LOG/$n.log" | cut -c1-160)"
  else yiq "$n (kod $?)"; grep -E 'FAIL|ERROR|✗' "$SINOV_LOG/$n.log" | head -8 | cut -c1-300 | sed 's/^/     /'; tail -2 "$SINOV_LOG/$n.log" | cut -c1-300 | sed 's/^/     /'; fi; }

poyga(){
  local s
  for s in kassa-race fin-race qulf-biriktirish-race audit-12-c2-race audit-12-c4-race eski-qatorlar davomat-race baza-race rollback-79; do yangi fx_sinov_poyga "$TPL" && bir "$s" bash "migration/test-$s.sh" fx_sinov_poyga; done
  yangi fx_sinov_poyga "$TPL"; for s in fin-parity dash-totals moliya-yengil; do bir "$s" node "migration/test-$s.cjs" fx_sinov_poyga; done
  bir chain-nosuper env NSC_DB=fx_sinov_nsc bash migration/test-chain-nosuper.sh; }

yuklama(){   # sintetik urug'li baza (brauzer ssenariylariniki) ustida: zanjir va foydalanuvchi amallari parallel
  local L="$SINOV_LOG/stend"; mkdir -p "$L"
  bir urug env E2E_DB="$SEEDED" E2E_LOCAL="$L" E2E_PGHOST="$PGHOST" E2E_PGPORT="$PGPORT" E2E_PGUSER="$PGUSER" bash tests/kassa-e2e/stand.sh build
  [ -s "$L/ids.json" ] && bir chain-load node migration/test-chain-load.cjs "$SEEDED" "${MARTA:-3}" --ids "$L/ids.json" --max-ms "${ENG_KOP_MS:-8000}"; }

shablon || { echo "JAMI: zanjir qo'llanmadi (loglar: $SINOV_LOG)"; exit 1; }
case "$mode" in toplam) toplam;; poyga) poyga;; yuklama) yuklama;; hammasi) toplam; poyga; yuklama;; esac
echo "JAMI: $([ "$bad" = 0 ] && echo "hammasi o'tdi" || echo "$bad ta yiqildi") (loglar: $SINOV_LOG)"
[ "$bad" = 0 ]
