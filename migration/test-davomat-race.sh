#!/usr/bin/env bash
# =====================================================================
# test-davomat-race.sh — bir o'quvchining davomatini 8 seans bir vaqtda, har biri boshqa kunga saqlaydi: hech bir kun yo'qolmaydi
#   (public.attendance_mark_day).
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-davomat-race.sh <bo'sh sinov bazasi>
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"; PSQL_CMD="${PSQL_CMD:-psql}"
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
[ "$(q -c "select count(*) from public.students")" = "0" ] || { echo "test-davomat-race.sh: faqat bo'sh sinov bazasida"; exit 1; }
q -c "insert into public.users (id, email, role, status) values ('DR_DIR', 'dr@example.org', 'director', 'active'); insert into public.students (id, \"studentId\", name, grade, \"classLetter\", lang) values ('dr1', 'DR-1', 'Sinov A', 4, 'A', 'uz')"
as="set request.jwt.claims = '{\"sub\":\"DR_DIR\",\"role\":\"authenticated\"}'; set role authenticated;"
for d in 1 2 3 4 5 6 7 8; do for r in 1 2 3; do k=$(printf %02d $(( (r-1)*8 + d )));
  echo "$as select public.attendance_mark_day('uz-4-A', '2026-12', '$k', '[{\"sid\":\"DR-1\",\"s\":\"present\",\"was\":\"\",\"touched\":true}]');"; done | q -f - >/dev/null & done; wait
n=$(q -c "select count(*) from public.attendance a, jsonb_object_keys(a.days) where a.id = 'DR-1__2026-12'")
q -c "delete from public.attendance; delete from public.change_log; delete from public.students; delete from public.users where id = 'DR_DIR'"
if [ "$n" = 24 ]; then echo "PASS 24 ta parallel saqlash — 24 kun joyida"; else echo "FAIL 24 ta parallel saqlash — $n kun qoldi"; exit 1; fi
