#!/usr/bin/env bash
# =====================================================================
# test-baza-race.sh — ikki xodim bir ishni BIR VAQTDA qilsa ham qoida buzilmaydi (har juftlikda birinchi amal tugallanmagan paytda ikkinchisi boshlanadi):
#   (A) sinfga ikki xil rahbar tayinlash (class_supervisor_set) — bitta rahbar qoladi;
#   (B) shubhali skanni «rad» va «qabul» qilish (checkin_hold_decide) — birinchi qaror qoladi, rad etilgani davomatga tushmaydi;
#   (C) bir bolaga ikki hisobni bog'lash (child_claim_decide, claim_child) — bittasi faol, ikkinchisi Direktor tasdig'ini kutadi.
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
insert into public.users (id, email, name, role, status, phone) values ('BR_P1', 'p1@example.org', 'Sinov Ota', 'parent', 'active', null), ('BR_P2', 'p2@example.org', 'Sinov Ona', 'parent', 'active', null),
  ('BR_P3', '998000006001@phone.example.org', 'Sinov Ota 2', 'parent', 'active', '998000006001'), ('BR_P4', '998000006002@phone.example.org', 'Sinov Ona 2', 'parent', 'active', '998000006002'), ('BR_P5', 'p5@example.org', 'Sinov Amaki', 'parent', 'active', null);
insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('br_s1', 'BR-1', 'Sinov Bola', 5, 'A', 'uz'), ('br_s2', 'BR-2', 'Sinov Bola 2', 5, 'A', 'uz'), ('br_s3', 'BR-3', 'Sinov Bola 3', 5, 'A', 'uz');
insert into public.student_private (id, "parentPhone", "parentPhone2") values ('br_s2', '998000006001', '998000006002'), ('br_s3', '998000006001', null);
insert into public.student_codes (id, code) values ('br_s1', 'AAAAAAAAAAA1'), ('br_s2', 'AAAAAAAAAAA2'), ('br_s3', 'AAAAAAAAAAA3') on conflict (id) do update set code = excluded.code;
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

# ---------- C) farzand bog'lash ----------
hol(){ q -c "select string_agg(uid || '=' || status || coalesce('/' || review, ''), ' ' order by uid) from public.child_claims where \"studentId\" = '$1'"; }
for u in BR_P1 BR_P2; do q -c "$(as $u) select public.claim_child('BR-1', 'AAAAAAAAAAA1')" >/dev/null; done
r=$(juft BR_K1 "public.child_claim_decide('BR_P1__BR-1', true)" BR_K1 "public.child_claim_decide('BR_P2__BR-1', true)")
chk "C1 rahbar ikki so'rovni bir vaqtda tasdiqlasa — bittasi faol, ikkinchisi Direktorga o'tadi" "$(hol BR-1) $r" '^BR_P1=active/curator BR_P2=pending .*"director"'
r=$(juft BR_P3 "public.claim_child('BR-2', 'AAAAAAAAAAA2')" BR_P4 "public.claim_child('BR-2', 'AAAAAAAAAAA2')")
chk "C2 telefoni mos ikki hisob bir vaqtda ulansa — ikkinchisi Direktorni kutadi" "$(hol BR-2) $r" '^BR_P3=active BR_P4=pending .*"linked"'
q -c "$(as BR_P5) select public.claim_child('BR-3', 'AAAAAAAAAAA3')" >/dev/null
r=$(juft BR_K1 "public.child_claim_decide('BR_P5__BR-3', true)" BR_P3 "public.claim_child('BR-3', 'AAAAAAAAAAA3')")
chk "C3 rahbar tasdig'i va yangi ulanish bir vaqtda — ikkinchisi Direktorni kutadi" "$(hol BR-3) $r" '^BR_P3=pending BR_P5=active/curator .*"linked"'

echo "JAMI: $([ $fail = 0 ] && echo "hammasi o'tdi" || echo 'XATO bor')"; exit $fail
