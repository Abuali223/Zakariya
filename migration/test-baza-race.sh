#!/usr/bin/env bash
# =====================================================================
# test-baza-race.sh — ikki xodim bir ishni BIR VAQTDA qilsa ham qoida buzilmaydi (har juftlikda birinchi amal tugallanmagan paytda ikkinchisi boshlanadi):
#   (A) sinfga ikki xil rahbar tayinlash (class_supervisor_set) — bitta rahbar qoladi;
#   (B) shubhali skanni «rad» va «qabul» qilish (checkin_hold_decide) — birinchi qaror qoladi, rad etilgani davomatga tushmaydi.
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

# ---------- B) shubhali skan ----------
q -c "insert into public.staff_checkins_hold (id, \"personId\", ts, day) values ('br1', '77', now(), '2031-01-05'), ('br2', '77', now(), '2031-01-06')"
r=$(juft BR_DIR "public.checkin_hold_decide(array['br1'], false)" BR_DIR "public.checkin_hold_decide(array['br1'], true)")
chk "B1 avval rad etilgan skan davomatga yozilmaydi" "$(q -c "select decision || '/' || (select count(*) from public.staff_checkins where id = 'br1') from public.staff_checkins_hold where id = 'br1'") $r" '^rejected/0 .*"n": 0'
r=$(juft BR_DIR "public.checkin_hold_decide(array['br2'], true)" BR_DIR "public.checkin_hold_decide(array['br2'], false)")
chk "B2 avval qabul qilingani — yoziladi, keyingi «rad» o'tmaydi" "$(q -c "select decision || '/' || (select count(*) from public.staff_checkins where id = 'br2') from public.staff_checkins_hold where id = 'br2'") $r" '^accepted/1 .*"n": 0'

echo "JAMI: $([ $fail = 0 ] && echo "hammasi o'tdi" || echo 'XATO bor')"; exit $fail
