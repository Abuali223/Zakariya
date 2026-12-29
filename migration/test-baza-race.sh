#!/usr/bin/env bash
# =====================================================================
# test-baza-race.sh — ikki xodim bir ishni BIR VAQTDA qilsa ham qoida buzilmaydi (har juftlikda birinchi amal tugallanmagan paytda ikkinchisi boshlanadi):
#   (A) sinfga ikki xil rahbar tayinlash (class_supervisor_set) — bitta rahbar qoladi.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-baza-race.sh <bo'sh sinov bazasi>
#   Ma'lumot to'qima. Natija: PASS / FAIL, xato bo'lsa chiqish kodi 1.
# =====================================================================
set -uo pipefail
fail=0; DB="${1:?baza nomi kerak}"; PSQL_CMD="${PSQL_CMD:-psql}"
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@" 2>&1; }
chk(){ if [[ "$2" =~ $3 ]]; then echo "PASS $1"; else echo "FAIL $1 (olindi: $2 ; kutilgan: $3)"; fail=1; fi; }
as(){ echo "set request.jwt.claims = '{\"sub\":\"$1\",\"role\":\"authenticated\"}'; set role authenticated;"; }
juft(){ (echo "$(as "$1") begin; select $2; select pg_sleep(1.2); commit;" | q -f - >/dev/null) & sleep 0.5; echo "$(as "$3") select $4;" | q -f -; wait; }   # ikkinchisining javobi
[ "$(q -c "select count(*) from public.students")" = "0" ] || { echo "test-baza-race.sh: faqat bo'sh sinov bazasida"; exit 1; }
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.users (id, email, name, role, status, "homeroomClasses", "assignedClasses", "extraRoles") values
  ('BR_DIR', 'bd@example.org', 'Sinov Direktor', 'director', 'active', '[]', '[]', '[]'), ('BR_K1', 'b1@example.org', 'Sinov Rahbar', 'teacher', 'active', '["uz-5-A"]', '[]', '[]'),
  ('BR_K2', 'b2@example.org', 'Sinov Kurator', 'kurator', 'active', '[]', '[]', '[]'), ('BR_K3', 'b3@example.org', 'Sinov Ustoz', 'teacher', 'active', '[]', '[]', '[]');
SQL

# ---------- A) sinf rahbari ----------
r=$(juft BR_DIR "public.class_supervisor_set('uz-7-A', null, 'BR_K2')" BR_DIR "public.class_supervisor_set('uz-7-A', null, 'BR_K3')")
chk "A1 ikki oynadan ikki xil rahbar — bittasi (oxirgisi) qoladi" "$(q -c "select string_agg(id, ',' order by id) from public.users where \"homeroomClasses\" ? 'uz-7-A'") $r" '^BR_K3 .*"changed": 2'

echo "JAMI: $([ $fail = 0 ] && echo "hammasi o'tdi" || echo 'XATO bor')"; exit $fail
