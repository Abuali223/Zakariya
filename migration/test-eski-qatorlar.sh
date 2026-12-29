#!/usr/bin/env bash
# =====================================================================
# test-eski-qatorlar.sh — bazada cheklovlardan oldin yozilgan buzuq va takror qatorlar bo'lsa ham o'rnatish to'xtamaydi, qatorlar o'zgarmaydi,
#   takror tuzatilgach noyob indeks keyingi o'rnatishda o'zi quriladi (baza-cheklov.sql, chain-lock.sql).
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-eski-qatorlar.sh <bo'sh sinov bazasi (fx_*, zanjir qo'llangan)>
#   Ma'lumot to'qima. Natija: PASS / FAIL, xato bo'lsa chiqish kodi 1.
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"; PSQL_CMD="${PSQL_CMD:-psql}"; HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; fail=0
[[ "$DB" =~ ^(fx|sinov_t)_[a-z0-9_]+$ ]] || { echo "test-eski-qatorlar.sh: baza nomi fx_* yoki sinov_t_* bo'lsin" >&2; exit 2; }
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
chk(){ if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (olindi: $2 ; kutilgan: $3)"; fail=1; fi; }
[ "$(q -c "select count(*) from public.students")" = "0" ] || { echo "test-eski-qatorlar.sh: faqat bo'sh sinov bazasida"; exit 1; }
q >/dev/null <<'SQL'
set session_replication_role = replica;
drop index if exists public.students_studentid_uq; drop index if exists public.invoices_student_month_uq;
do $$ declare r record; begin for r in select conrelid::regclass::text t, conname from pg_constraint where obj_description(oid, 'pg_constraint') = 'baza-cheklov.sql' loop
  execute format('alter table %s drop constraint %I', r.t, r.conname); end loop; end $$;
insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('e1', 'ES-1', 'Sinov A', 4, 'A', 'uz'), ('e2', 'ES-1', 'Sinov B', 4, 'A', 'uz');
insert into public.invoices (id, "studentId", month, amount, status) values ('i1', 'ES-2', '2026-12', 100, 'pending'), ('i2', 'ES-2', '2026-12', 100, 'pending'),
  ('i3', 'YOQ', '2026-13', 5, 'pending'), ('i4', 'ES-3', '2025-01', 'NaN', 'pending'), ('i5', 'ES-3', '2025-02', 5, 'zzz');
insert into public.expenses (id, date, month, category, amount) values ('x1', '2027-1-9', '2027-01', 'x', 'NaN'), ('x2', 'xx', 'zzz', 'x', -5);
insert into public.refunds (id, target, "targetId", "studentId", amount, reason) values ('r1', 'credit', 'ES-1', 'ES-1', -5, 'x');
SQL
iz(){ q -c "select md5(string_agg(t, '|' order by t)) from (select row(id, \"studentId\", month, amount, status)::text t from public.invoices union all select row(id, date, month, amount)::text from public.expenses union all select row(id, amount)::text from public.refunds union all select row(id, \"studentId\")::text from public.students) x"; }
a=$(iz); L=$(mktemp); trap 'rm -f "$L"' EXIT
for i in 1 2; do bash "$HERE/chain.sh" --no-lock-timeout | $PSQL_CMD -X -q -v ON_ERROR_STOP=1 -d "$DB" > "$L" 2>&1; chk "buzuq qatorlar ustida o'rnatish, $i-marta" "$?" 0; grep -m2 ERROR "$L"; done
chk "eski qatorlar o'zgarmadi" "$(iz)" "$a"
chk "har cheklov va takror haqida ogohlantirish chiqdi" "$(grep -c 'OGOHLANTIRISH.*\(cheklovidan\|noyoblik\)' "$L")" 9
chk "takror bor — noyob indeks yo'q" "$(q -c "select count(*) from pg_indexes where indexname in ('students_studentid_uq', 'invoices_student_month_uq')")" 0
chk "yangi buzuq qator baribir rad" "$($PSQL_CMD -X -q -At -d "$DB" -c "insert into public.expenses (id, amount) values ('x3', -1)" 2>&1 | grep -c expenses_amount_chk)" 1
q -c "update public.students set \"studentId\" = 'ES-9' where id = 'e2'; update public.invoices set status = 'canceled' where id = 'i2'"
bash "$HERE/chain.sh" --no-lock-timeout | $PSQL_CMD -X -q -v ON_ERROR_STOP=1 -d "$DB" > "$L" 2>&1
chk "takror tuzatilgach noyob indekslar qurildi" "$(q -c "select count(*) from pg_indexes where indexname in ('students_studentid_uq', 'invoices_student_month_uq')")" 2
echo "JAMI: $([ $fail = 0 ] && echo "hammasi o'tdi" || echo 'XATO bor')"; exit $fail
