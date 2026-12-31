#!/usr/bin/env bash
# =====================================================================
# test-qulf-biriktirish-race.sh — yopilgan davrdagi to'lovni biriktirish PARALLEL (poyga) sinovi (reliz 77).
#   (1) bitta to'lovni 8 ta seans bir vaqtda ikki xil o'quvchiga biriktiradi yoki bo'ladi — pul FAQAT bir marta qo'llanadi;
#   (2) biriktirish tugamasdan davr yopilsa — qulf kutadi, to'lov «qulfdan oldin» biriktirilgan (belgisiz);
#   (3) davr yopilayotganda biriktirish boshlansa — biriktirish kutadi va belgi bilan o'tadi; deadlock yo'q.
#   FAQAT bo'sh sinov bazasida (kanonik zanjir qurilgan). Baza o'zgaradi — tashlab yuboriladigan baza.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-qulf-biriktirish-race.sh <baza>
#   Natija: har tekshiruv PASS/FAIL; xato bo'lsa chiqish kodi 1.
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"; PSQL_CMD="${PSQL_CMD:-psql}"
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
pass=0; fail=0
chk(){ if [[ "$2" =~ $3 ]]; then pass=$((pass+1)); echo "PASS $1"; else fail=$((fail+1)); echo "FAIL $1  (olindi: $2 ; kutilgan: $3)"; fi; }
[ "$(q -c "select count(*) from public.students")" = "0" ] || { echo "$0: o'quvchilar jadvali bo'sh emas — faqat bo'sh sinov bazasida"; exit 1; }
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles") values ('R_KAS','rk@x','kassir','active','[]'), ('R_DIR','rd@x','director','active','[]');
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('rs1','R-1','Poyga A',5,'A','uz','',1,'[]'), ('rs2','R-2','Poyga B',5,'A','uz','',2,'[]');
insert into public.payments (id, "studentId", provider, amount, status, matched, raw, "createdAt", "receivedAt")
  select 'click_r' || g, '', 'click', 100000, 'unmatched', false, '{}', current_date - 40, current_date - 40 from generate_series(1, 3) g;
SQL
sess(){   # $1 uid, $2 SQL ifoda, $3 commit oldidan kutish (s)
  $PSQL_CMD -X -q -At -d "$DB" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','$1','role','authenticated')::text, true); set local role authenticated; select ($2)::text; select pg_sleep(${3:-0}); commit;" 2>&1 | grep -E 'ok|dup|ERROR' | tail -1; }

# (2) avval: biriktirish ochiq tranzaksiyada, qulf kutadi
sess R_KAS "public.assign_payment('click_r1', 'R-1')" 1.5 > /tmp/qbr1.$$ & sleep 0.5
b=$(sess R_DIR "public.fin_period_lock(current_date - 10, 'poyga; biriktirilmagan: 2 ta')"); wait
chk "2 biriktirish tugaguncha qulf kutdi: to'lov belgisiz, davr yopildi" "$(q -c "select status || ':' || coalesce(\"lateMatchDay\"::text, '-') from public.payments where id = 'click_r1'") $b" '^applied:- .*"ok": true'
# (3) davr ochiladi; qulf ochiq tranzaksiyada, biriktirish kutadi
q -c "update public.fin_org set \"lockedThrough\" = null where id = 'main'" >/dev/null
sess R_DIR "public.fin_period_lock(current_date - 10, 'poyga; biriktirilmagan: 2 ta')" 1.5 > /tmp/qbr2.$$ & sleep 0.5
a=$(sess R_KAS "public.assign_payment('click_r2', 'R-1')"); wait
chk "3 qulf tugaguncha biriktirish kutdi va belgi bilan o'tdi" "$(q -c "select status || ':' || (\"lateMatchDay\" is not null) from public.payments where id = 'click_r2'") $a" '^applied:true .*"late"'
# (1) bitta to'lov — 8 seans
for i in 1 2 3 4; do
  sess R_KAS "public.assign_payment('click_r3', 'R-$((i % 2 + 1))')" 0.1 > /tmp/qbr3.$$.$i &
  sess R_KAS "public.split_payment('click_r3', 'click', '[{\"sid\":\"R-1\",\"amount\":50000},{\"sid\":\"R-2\",\"amount\":50000}]')" 0.1 > /tmp/qbr4.$$.$i &
done; wait
chk "1 pul bir marta qo'llandi, belgi bor" "$(q -c "select (select sum(credit)::int from public.student_credit) || ':' || (select sum(\"fromCash\")::int from public.payment_allocations where split_part(\"paymentId\", ':s:', 1) = 'click_r3') || ':' || (select status from public.payments where id = 'click_r3' and \"lateMatchDay\" is not null)")" '^300000:100000:(applied|split)$'
chk "1b faqat bitta seans bajardi, deadlock yo'q" "$(cat /tmp/qbr3.$$.* /tmp/qbr4.$$.* | grep -c '"ok": true') $(cat /tmp/qbr3.$$.* /tmp/qbr4.$$.* | grep -c ERROR)" '^1 0$'
rm -f /tmp/qbr[1-4].$$ /tmp/qbr[34].$$.*
echo "JAMI: $pass PASS / $fail FAIL"; [ "$fail" = 0 ]
