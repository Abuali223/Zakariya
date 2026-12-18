#!/usr/bin/env bash
# =====================================================================
# test-audit-12-c1-race.sh HOST PORT USER DB — (audit 2026-12-17, R8-1) poyga sinovi: bir xodimning IKKI OYI maoshi parallel to'lanadi.
#   test-audit-12-c1.sql chaqiradi (natija — bitta qator, «R8» tekshiruvi solishtiradi). Migratsiya EMAS. Faqat sinov bazasida (nomi fx_* /
#   *sinov* / *test*): urug' ataylab COMMIT qilinadi (boshqa seans ko'rishi kerak), oxirida hammasi o'chiriladi va o'tish oyi tiklanadi.
#   Holat: o'qituvchi IQT-981 — 2031-01 (maosh 1 000 000) va 2031-02 (maosh 1 000 000 + oldingi qoldiq 1 000 000 = 2 000 000) tasdiqlangan,
#   jami ishlagani 2 000 000. A seansi yanvarga 1 000 000 yozadi va tranzaksiyani ochiq ushlab turadi; B seansi shu payt fevralga 2 000 000
#   yozadi. Avval navbat xodim+oy bo'yicha edi — B kutmasdan, A'ning yozuvini ko'rmay o'tardi (jami 3 000 000 — ikki baravar). Endi navbat
#   xodim bo'yicha: B A tugashini kutadi va jami qoldiq bilan rad etiladi (berish mumkin: 1 000 000). Ma'lumot to'qima.
# =====================================================================
set -uo pipefail
H=$1; P=$2; U=$3; D=$4
case "$D" in fx_*|*sinov*|*test*) ;; *) echo "RACE: faqat sinov bazasida (fx_* / sinov / test)"; exit 0;; esac
PS=(psql -X -q -At -h "$H" -p "$P" -U "$U" -d "$D")
OLD=$("${PS[@]}" -c "select coalesce((select coalesce(\"payrollApprovalFrom\", '<null>') from public.config where id = 'finance'), '<yo''q>')" 2>&1)
cleanup(){ "${PS[@]}" -v old="$OLD" >/dev/null 2>&1 <<'SQL'
begin;
set local session_replication_role = replica;
delete from public.salary_payments where "teacherId" = 'IQT-981';
delete from public.payroll_lines where "personId" = 'IQT-981';
delete from public.payroll_runs where id in ('2031-01', '2031-02');
delete from public.teachers where id = 't_r8';
delete from public.users where id in ('U_R8A', 'U_R8B');
delete from public.change_log where row_id in ('sp_r8_a', 'sp_r8_b', 't_r8', '2031-01', '2031-02', '2031-01__teacher__IQT-981', '2031-02__teacher__IQT-981');
delete from public.config where id = 'finance' and :'old' = '<yo''q>';
update public.config set "payrollApprovalFrom" = nullif(:'old', '<null>') where id = 'finance' and :'old' <> '<yo''q>';
commit;
SQL
}
trap cleanup EXIT
"${PS[@]}" -v ON_ERROR_STOP=1 >/dev/null 2>&1 <<'SQL' || { echo "RACE: urug' yozilmadi"; exit 0; }
begin;
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, verified, "extraRoles") values
  ('U_R8A', 'r8a@example.org', 'Sinov Poyga A', 'finance_mgr', 'active', true, '[]'),
  ('U_R8B', 'r8b@example.org', 'Sinov Poyga B', 'finance_mgr', 'active', true, '[]');
insert into public.config (id, "payrollApprovalFrom") values ('finance', '2026-09')
  on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into public.teachers (id, "teacherId", name) values ('t_r8', 'IQT-981', 'Sinov Poyga');
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('2031-01', 'approved', 'U_R8A', now()), ('2031-02', 'approved', 'U_R8A', now());
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, "carryIn", payable) values
  ('2031-01__teacher__IQT-981', '2031-01', 'teacher', 'IQT-981', 't_r8', 'Sinov Poyga', 1000000, 0, 1000000),
  ('2031-02__teacher__IQT-981', '2031-02', 'teacher', 'IQT-981', 't_r8', 'Sinov Poyga', 1000000, 1000000, 2000000);
commit;
SQL
ins(){ echo "insert into public.salary_payments (id, \"teacherId\", month, gross, advance, deduction, \"subBonus\", net, paid, date, method) values ('$1', 'IQT-981', '$2', 0, 0, 0, 0, 0, $3, '$4', 'card') returning id;"; }
as_u(){ printf "select set_config('request.jwt.claims', '{\"sub\":\"%s\",\"role\":\"authenticated\"}', false);\nset role authenticated;\n" "$1"; }
TMP=$(mktemp -d)
# A: yanvar — yozadi va tranzaksiyani 2,5 s ochiq ushlab turadi
{ echo "set application_name = 'zz_r8_a';"; as_u U_R8A; echo "begin;"; ins sp_r8_a 2031-01 1000000 2031-02-05; echo "select pg_sleep(2.5);"; echo "commit;"; } \
  | "${PS[@]}" > "$TMP/a" 2>&1 &
PA=$!
# A yozib bo'lib, uxlayotganini kutamiz (pg_stat_activity), keyin B: fevral — 2 000 000
for i in $(seq 1 100); do
  s=$("${PS[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zz_r8_a' and query like '%pg_sleep%' and state = 'active'" 2>/dev/null)
  [ "$s" = "1" ] && break; sleep 0.05
done
{ echo "set application_name = 'zz_r8_b';"; as_u U_R8B; ins sp_r8_b 2031-02 2000000 2031-03-05; } | "${PS[@]}" > "$TMP/b" 2>&1
wait "$PA"
ra=$(grep -E '^sp_r8_a$|ERROR' "$TMP/a" | head -1 | sed -E 's/^.*ERROR: +/ERR /')
rb=$(grep -E '^sp_r8_b$|ERROR' "$TMP/b" | head -1 | sed -E 's/^.*ERROR: +/ERR /')
tot=$("${PS[@]}" -c "select coalesce(sum(paid), 0)::bigint from public.salary_payments where \"teacherId\" = 'IQT-981'" 2>&1)
rm -rf "$TMP"
echo "A=${ra:-?} B=${rb:-?} jami=$tot"
