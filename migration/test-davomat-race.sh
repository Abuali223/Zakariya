#!/usr/bin/env bash
# =====================================================================
# test-davomat-race.sh — bir o'quvchining davomatini 8 seans bir vaqtda, har biri boshqa kunga saqlaydi: hech bir kun yo'qolmaydi
#   (public.attendance_mark_day); oyning birinchi belgisini ikki xodim bir vaqtda qo'ysa, tegilmagan standart belgi haqiqiysini almashtirmaydi.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-davomat-race.sh <bo'sh sinov bazasi>
# =====================================================================
set -uo pipefail
fail=0; DB="${1:?baza nomi kerak}"; PSQL_CMD="${PSQL_CMD:-psql}"
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
[ "$(q -c "select count(*) from public.students")" = "0" ] || { echo "test-davomat-race.sh: faqat bo'sh sinov bazasida"; exit 1; }
q -c "insert into public.users (id, email, role, status) values ('DR_DIR', 'dr@example.org', 'director', 'active'); insert into public.students (id, \"studentId\", name, grade, \"classLetter\", lang) values ('dr1', 'DR-1', 'Sinov A', 4, 'A', 'uz')"
as="set request.jwt.claims = '{\"sub\":\"DR_DIR\",\"role\":\"authenticated\"}'; set role authenticated;"
for d in 1 2 3 4 5 6 7 8; do for r in 1 2 3; do k=$(printf %02d $(( (r-1)*8 + d )));
  echo "$as select public.attendance_mark_day('uz-4-A', '2026-12', '$k', '[{\"sid\":\"DR-1\",\"s\":\"present\",\"was\":\"\",\"touched\":true}]');"; done | q -f - >/dev/null & done; wait
n=$(q -c "select count(*) from public.attendance a, jsonb_object_keys(a.days) where a.id = 'DR-1__2026-12'")
if [ "$n" = 24 ]; then echo "PASS 24 ta parallel saqlash — 24 kun joyida"; else echo "FAIL 24 ta parallel saqlash — $n kun qoldi"; fail=1; fi
# Oyning birinchi belgisi: birinchi xodim «kelmadi» qo'ydi (hali saqlanmoqda), ikkinchisi shu o'quvchiga tegmagan — standart belgisi ustiga yozilmaydi
yoz(){ echo "select public.attendance_mark_day('uz-4-A', '$1', '05', '[{\"sid\":\"DR-1\",\"s\":\"$2\",\"was\":\"\",\"touched\":$3}]')"; }
juft(){ (echo "$as begin; $(yoz "$1" absent true); select pg_sleep(1.2); commit;" | q -f - >/dev/null) & sleep 0.5; echo "$as $(yoz "$1" "$2" "$3");" | q -f - ; wait; }
r=$(juft 2027-01 present false); d=$(q -c "select days ->> '05' from public.attendance where id = 'DR-1__2027-01'")
if [ "$d" = absent ] && [[ "$r" == *'"kept": ["DR-1"]'* ]]; then echo "PASS yangi oy: tegilmagan standart belgi birinchi xodimnikini almashtirmaydi"; else echo "FAIL yangi oy: $d $r"; fail=1; fi
r=$(juft 2027-02 late true); d=$(q -c "select days ->> '05' from public.attendance where id = 'DR-1__2027-02'")
if [ "$d" = late ] && [[ "$r" == *'"saved": ["DR-1"]'* ]]; then echo "PASS yangi oy: ataylab bosilgan belgi yoziladi"; else echo "FAIL yangi oy (bosilgan): $d $r"; fail=1; fi
q -c "delete from public.attendance; delete from public.change_log; delete from public.students; delete from public.users where id = 'DR_DIR'"
exit $fail
