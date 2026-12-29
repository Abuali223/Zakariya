#!/usr/bin/env bash
# =====================================================================
# test-rollback-78.sh — sayt 78-relizdan oldingi sahifaga qaytarilganda ishlatiladigan migration/deploy/rollback-78-student-private.sql sinovi:
#   yangi bazada eski sahifa yo'li (jadvalga to'g'ridan-to'g'ri) yopiq; fayldan keyin 77-relizdagidek ochiq; zanjir qayta qo'llansa — yana yangi qoida.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-rollback-78.sh <bo'sh sinov bazasi (fx_*, zanjir qo'llangan)>
#   Ma'lumot to'qima. Natija: PASS / FAIL, xato bo'lsa chiqish kodi 1.
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"; PSQL_CMD="${PSQL_CMD:-psql}"; HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; fail=0
[[ "$DB" =~ ^(fx|sinov_t)_[a-z0-9_]+$ ]] || { echo "test-rollback-78.sh: baza nomi fx_* yoki sinov_t_* bo'lsin" >&2; exit 2; }
q(){ $PSQL_CMD -X -q -At -d "$DB" "$@" 2>&1; }
chk(){ if [[ "$2" =~ $3 ]]; then echo "PASS $1"; else echo "FAIL $1 (olindi: $2 ; kutilgan: $3)"; fail=1; fi; }
[ "$(q -c "select count(*) from public.students")" = "0" ] || { echo "test-rollback-78.sh: faqat bo'sh sinov bazasida"; exit 1; }
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.users (id, email, name, role, status) values ('RB_DIR', 'a@example.org', 'Sinov Direktor', 'director', 'active'), ('RB_REC', 'b@example.org', 'Sinov Qabul', 'reception', 'active'),
  ('RB_ZAV', 'c@example.org', 'Sinov Zavuch', 'zavuch', 'active'), ('RB_TCH', 'd@example.org', 'Sinov Ustoz', 'teacher', 'active'), ('RB_OTA', 'e@example.org', 'Sinov Ota', 'parent', 'active');
insert into public.students (id, "studentId", name, grade, "classLetter", lang) values ('rb1', 'RB-1', 'Sinov Bola', 5, 'A', 'uz'), ('rb2', 'RB-2', 'Sinov Bola 2', 5, 'A', 'uz');
insert into public.student_private (id, pinfl, "parentPhone") values ('rb1', 'ZZ-1', '998000007001'), ('rb2', 'ZZ-2', '998000007002');
insert into public.child_claims (id, uid, "studentId", code, status) values ('RB_OTA__RB-1', 'RB_OTA', 'RB-1', null, 'active');
SQL
as(){ q -c "set request.jwt.claims = '{\"sub\":\"$1\",\"role\":\"authenticated\"}'; set role authenticated; $2" | tr '\n' ' '; }
siyosat(){ q -c "select string_agg(concat_ws('~', polname, polcmd, polroles::text, pg_get_expr(polqual, polrelid), pg_get_expr(polwithcheck, polrelid)), '|' order by polname) from pg_policy where polrelid = 'public.student_private'::regclass"; }
oqish(){ for u in RB_DIR RB_REC RB_ZAV RB_TCH RB_OTA; do printf '%s=%s ' "$u" "$(as $u 'select count(*) from public.student_private' | tr -d ' ')"; done; }
saqla="insert into public.student_private (id, \"parentPhone\") values ('rb2', '1') on conflict (id) do update set \"parentPhone\" = excluded.\"parentPhone\" returning 'saqlandi'"
fayl(){ q -v ON_ERROR_STOP=1 -f "$HERE/deploy/rollback-78-student-private.sql" > /dev/null; echo $?; }
P78=$(siyosat)
chk "yangi baza: eski sahifa yo'li qabulxona va O'IBDO'ga yopiq" "$(oqish)" '^RB_DIR=2 RB_REC=0 RB_ZAV=0 RB_TCH=0 RB_OTA=1 $'
chk "… saqlash ham" "$(as RB_REC "$saqla")" 'row-level security'
chk "fayl ikki marta xatosiz o'tadi" "$(fayl)$(fayl)" '^00$'
chk "eski qoidalar qaytdi: qabulxona va O'IBDO' o'qiydi, o'qituvchi — yo'q, ota-ona — o'z farzandi" "$(oqish)" '^RB_DIR=2 RB_REC=2 RB_ZAV=2 RB_TCH=0 RB_OTA=1 $'
chk "… qabulxona saqlaydi" "$(as RB_REC "$saqla")" 'saqlandi'
chk "… O'IBDO', o'qituvchi va ota-ona yoza olmaydi, qabulxona o'chira olmaydi" "$(for u in RB_ZAV RB_TCH RB_OTA; do as $u "$saqla" | grep -c 'row-level security'; done | tr -d '\n')$(as RB_REC "with d as (delete from public.student_private returning 1) select count(*) from d")" '^1110 $'
chk "… boshqa maydonlar joyida" "$(q -c "select string_agg(pinfl || '/' || \"parentPhone\", ' ' order by id) from public.student_private")" '^ZZ-1/998000007001 ZZ-2/1$'
bash "$HERE/chain.sh" --no-lock-timeout | $PSQL_CMD -X -q -v ON_ERROR_STOP=1 -d "$DB" >/dev/null 2>&1; chk "keyingi deploy (zanjir) xatosiz" "$?" '^0$'
[ "$(siyosat)" = "$P78" ]; chk "… yangi qoidalar aynan tiklandi" "$? $(oqish)" '^0 RB_DIR=2 RB_REC=0 RB_ZAV=0 RB_TCH=0 RB_OTA=1 $'
echo "JAMI: $([ $fail = 0 ] && echo "hammasi o'tdi" || echo 'XATO bor')"; exit $fail
