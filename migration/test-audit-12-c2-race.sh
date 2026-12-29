#!/usr/bin/env bash
# =====================================================================
# test-audit-12-c2-race.sh — qayta audit 2026-12-17, R8-7: reattribute_avans va split_payment PARALLEL (poyga) sinovi.
#   Avval reattribute_avans manba o'quvchini qulflab, qabul qiluvchi qulfini keyinroq (apply_payment ichida) olardi, split_payment esa
#   o'quvchilarni jsonb kalit tartibida qulflardi: bir vaqtda B->A ko'chirish va A/B bo'lish (yoki A->B va B->A ko'chirish) bir-birini kutib
#   qolib, PostgreSQL ulardan birini «deadlock detected» (40P01) bilan bekor qilardi. Endi ikkalasi ham barcha o'quvchilar qulfini OLDINDAN,
#   bitta kanonik tartibda (hashtext) oladi.
#   (1) B->A ko'chirish va A/B bo'lish — RUNS marta bir vaqtda (to'siq bilan): o'zaro qulflanish yo'q, ikkalasi ham bajariladi, pul to'g'ri;
#   (2) A->B va B->A ko'chirish bir vaqtda — xuddi shunday.
#   FAQAT bo'sh sinov bazasida (kanonik zanjir qurilgan, o'quvchilar jadvali bo'sh). Baza o'zgaradi — tashlab yuboriladigan baza.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-audit-12-c2-race.sh <baza> [RUNS]
#   Natija: har tekshiruv PASS/FAIL + JAMI; xato bo'lsa chiqish kodi 1. Ma'lumot to'qima («Sinov …»).
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"
RUNS="${2:-6}"
PSQL_CMD="${PSQL_CMD:-psql}"
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
pass=0; fail=0
chk(){ if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "PASS $1"; else fail=$((fail+1)); echo "FAIL $1  (olindi: $2 ; kutilgan: $3)"; fi; }

[ "$(q -c "select count(*) from public.students")" = "0" ] || { echo "test-audit-12-c2-race.sh: o'quvchilar jadvali bo'sh emas — faqat bo'sh sinov bazasida"; exit 1; }
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles") values ('C2_DIR','c2d@x','director','active','[]'), ('C2_FM','c2f@x','finance_mgr','active','[]');
SQL

# to'siq: boshqaruvchi K qulfini ushlab turadi, ishchilar avval pg_advisory_lock_shared(K) ni kutadi — keyin bir vaqtda boshlaydi
K=771207
TMP=$(mktemp -d)
barrier(){ ( $PSQL_CMD -X -q -At -d "$DB" -c "select pg_advisory_lock($K)" -c "select pg_sleep(0.5)" -c "select pg_advisory_unlock($K)" >/dev/null ) & sleep 0.15; }
# $1 uid, $2 SQL ifoda, $3 natija fayli — to'siqdan keyin bitta tranzaksiyada
worker(){ { echo "select pg_advisory_lock_shared($K); select pg_advisory_unlock_shared($K);"
            echo "begin; select set_config('request.jwt.claims', json_build_object('sub','$1','role','authenticated')::text, true); set local role authenticated;"
            echo "select ($2)::text; commit;"; } | $PSQL_CMD -X -q -At -d "$DB" > "$3" 2>&1; }

# (1) B->A ko'chirish va A/B bo'lish
dl=0; okr=0; oks=0; money=0
for i in $(seq 1 "$RUNS"); do
  A="c2ra_${i}"; B="c2rb_${i}"; P="click_c2sp_${i}"
  q >/dev/null <<SQL
set session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
 ('$A','$A','Sinov Aka $i',5,'A','uz','',1,'[]'), ('$B','$B','Sinov Uka $i',3,'A','uz','',2,'[]');
insert into public.student_private (id, "fatherName", "parentPhone") values ('$A','Sinov Karim',998001220000 + $i), ('$B','Sinov Karim',998001220000 + $i);
insert into public.student_credit (id, "studentId", credit) values ('$A','$A',1000000), ('$B','$B',1000000);
insert into public.payments (id, "studentId", provider, amount, status, matched, click_trans_id) values ('$P','','click',600000,'unmatched',false,'c2sp_${i}');
SQL
  barrier
  worker C2_FM "public.reattribute_avans('$B','$A',100000,'poyga','c2ref_$i') ->> 'ok'" "$TMP/r.$i" &
  worker C2_FM "public.split_payment('$P','click','[{\"sid\":\"$A\",\"amount\":300000},{\"sid\":\"$B\",\"amount\":300000}]'::jsonb) ->> 'ok'" "$TMP/s.$i" &
  wait
  grep -qi deadlock "$TMP/r.$i" "$TMP/s.$i" && dl=$((dl+1))
  [ "$(grep -c '^true$' "$TMP/r.$i")" = 1 ] && okr=$((okr+1))
  [ "$(grep -c '^true$' "$TMP/s.$i")" = 1 ] && oks=$((oks+1))
  [ "$(q -c "select string_agg(trim_scale(credit)::text, '/' order by id) from public.student_credit where id in ('$A','$B')")" = "1400000/1200000" ] && money=$((money+1))
done
chk "1a B->A ko'chirish va A/B bo'lish bir vaqtda — o'zaro qulflanish (40P01) yo'q ($RUNS marta)" "$dl" "0"
chk "1b ko'chirish har safar bajarildi" "$okr" "$RUNS"
chk "1c bo'lish har safar bajarildi" "$oks" "$RUNS"
chk "1d avans to'g'ri: A 1 400 000, B 1 200 000 (har safar)" "$money" "$RUNS"

# (2) A->B va B->A ko'chirish bir vaqtda
dl=0; ok2=0; money=0
for i in $(seq 1 "$RUNS"); do
  A="c2xa_${i}"; B="c2xb_${i}"
  q >/dev/null <<SQL
set session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
 ('$A','$A','Sinov Opa $i',5,'A','uz','',1,'[]'), ('$B','$B','Sinov Singil $i',3,'A','uz','',2,'[]');
insert into public.student_private (id, "fatherName", "parentPhone") values ('$A','Sinov Karim',998001330000 + $i), ('$B','Sinov Karim',998001330000 + $i);
insert into public.student_credit (id, "studentId", credit) values ('$A','$A',1000000), ('$B','$B',1000000);
SQL
  barrier
  worker C2_FM "public.reattribute_avans('$A','$B',200000,'poyga','c2x1_$i') ->> 'ok'" "$TMP/x1.$i" &
  worker C2_FM "public.reattribute_avans('$B','$A',50000,'poyga','c2x2_$i') ->> 'ok'" "$TMP/x2.$i" &
  wait
  grep -qi deadlock "$TMP/x1.$i" "$TMP/x2.$i" && dl=$((dl+1))
  [ "$(cat "$TMP/x1.$i" "$TMP/x2.$i" | grep -c '^true$')" = 2 ] && ok2=$((ok2+1))
  [ "$(q -c "select string_agg(trim_scale(credit)::text, '/' order by id) from public.student_credit where id in ('$A','$B')")" = "850000/1150000" ] && money=$((money+1))
done
chk "2a A->B va B->A ko'chirish bir vaqtda — o'zaro qulflanish yo'q ($RUNS marta)" "$dl" "0"
chk "2b ikkala ko'chirish har safar bajarildi" "$ok2" "$RUNS"
chk "2c avans to'g'ri: A 850 000, B 1 150 000 (har safar)" "$money" "$RUNS"
rm -rf "$TMP"
echo "JAMI: $pass/$((pass+fail)) o'tdi"
[ "$fail" = 0 ]
