#!/usr/bin/env bash
# =====================================================================
# test-otp-reserve-race.sh — SMS kod chegaralari parallel so'rovlarda (public.otp_reserve): 8 seans bir vaqtda.
#   (1) bitta raqamga 200 so'rov — 1 ta kod; (2) bitta IP dan 200 xil raqam — 20 ta; (3) umumiy chegara 30 — 30 tadan oshmaydi.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-otp-reserve-race.sh <bo'sh sinov bazasi>
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"; PSQL_CMD="${PSQL_CMD:-psql}"; fail=0
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
[ "$(q -c "select count(*) from public.otp_codes")" = "0" ] || { echo "test-otp-reserve-race.sh: otp_codes bo'sh emas — faqat bo'sh sinov bazasida"; exit 1; }
run(){ # nom, kutilgan son, raqam ifodasi, ip ifodasi, qo'shimcha chegara
  local w; q -c "delete from public.otp_codes"
  for w in 0 1 2 3 4 5 6 7; do
    for i in $(seq 1 25); do echo "select (public.otp_reserve($3, 'reset', 'x', now() + interval '3 min', null, $4, '{\"phoneHour\":5,\"ipHour\":20,\"hour\":400,\"day\":2000,\"regHour\":240,\"regDay\":1200,\"resend\":60}'::jsonb || '$5'))->>'ok';" | sed "s/#/$((w*25+i+100))/g"; done | q -f - >/dev/null &
  done; wait
  local n; n=$(q -c "select count(*) from public.otp_codes")
  if [ "$n" = "$2" ]; then echo "PASS $1"; else echo "FAIL $1 (olindi: $n ; kutilgan: $2)"; fail=1; fi
}
run "bitta raqamga 200 parallel so'rov — 1 ta kod" 1 "'998900001000'" "'198.51.100.#'" '{}'
run "bitta IP dan 200 xil raqam — 20 ta kod" 20 "'998900001#'" "'198.51.100.1'" '{}'
run "umumiy chegara 30 — 30 ta kod" 30 "'998900001#'" "'10.0.0.#'" '{"hour":30}'
q -c "delete from public.otp_codes"
exit $fail
