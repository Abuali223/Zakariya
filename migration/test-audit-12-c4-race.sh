#!/usr/bin/env bash
# =====================================================================
# test-audit-12-c4-race.sh — qayta audit 2026-12-17, R8-6: 5710 kanal oyini yopish (fin_ch_close — qulf iqror_ch:<kanal>) va hisob-kitob
#   yozuvini o'zgartirish (fin_ch_settle — oldin faqat iqror_bank:<hisob>; bank qatori o'zgarsa — trg_fin_ch_line_guard) PARALLEL
#   (poyga) sinovi. Oldin «yopilganmi?» tekshiruvi kanal qulfi ostida emas edi: hisob-kitob yopilayotgan oydan o'chirilib, oy baribir
#   yopilardi (yopilgan oyda hisob-kitobsiz OP-03 qatori, saqlangan suratdagi kredit qayta hisoblanganidan farq qiladi).
#   Har urinishda ikki seans: (1) hisob-kitobni olib tashlash (fin_ch_settle remove) yoki bank qatori statiyasini o'zgartirish
#   (fin_bank_line_set → trg_fin_ch_line_guard kaskadi), tranzaksiya biroz ushlab turiladi; (2) shu orada kanal oyini yopish.
#   Kutilgan: amallar ketma-ket bajariladi — yopilgan oyning surati (kredit, chiqish qoldig'i) keyin qayta hisoblangani bilan bir xil,
#   yopilgan oyda hisob-kitobi yo'q OP-03 qatori QOLMAYDI (olib tashlash yopishdan oldin tugasa — yopish rad etiladi; keyin — olib
#   tashlash rad etiladi).
#   FAQAT bo'sh sinov bazasida (kanonik zanjir qurilgan, bank hisoblari jadvali bo'sh). Baza o'zgaradi — tashlab yuboriladigan baza.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-audit-12-c4-race.sh <baza> [urinishlar soni, standart 6]
#   Natija: har tekshiruv PASS/FAIL; xato bo'lsa chiqish kodi 1.
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"
RUNS="${2:-6}"
PSQL_CMD="${PSQL_CMD:-psql}"
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
pass=0; fail=0
chk(){ if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "PASS $1"; else fail=$((fail+1)); echo "FAIL $1  (olindi: $2 ; kutilgan: $3)"; fi; }

[ "$(q -c "select count(*) from public.fin_bank_accounts")" = "0" ] || { echo "test-audit-12-c4-race.sh: bank hisoblari jadvali bo'sh emas — faqat bo'sh sinov bazasida"; exit 1; }
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('RC_FM','rcf@x','Sinov Moliya','finance_mgr','active','[]'), ('RC_ACC','rca@x','Sinov Buxgalter','accountant','active','[]')
  on conflict (id) do update set role = excluded.role, status = excluded.status;
insert into app.fin_clock (id, t) values (1, '2027-02-10 10:00+05') on conflict (id) do update set t = excluded.t;
SQL

# seans: SQL (stdin) foydalanuvchi nomidan (jwt sub), natija faylga
as_user(){ { printf "select set_config('request.jwt.claims', '{\"sub\":\"%s\",\"role\":\"authenticated\"}', false);\nset role authenticated;\n" "$1"; cat; } \
  | $PSQL_CMD -X -q -At -d "$DB" > "$2" 2>&1; }
TMP=$(mktemp -d)
badsnap=0; badline=0
for i in $(seq 1 "$RUNS"); do
  A="rc_acc_$i"; L="rc_line_$i"; M=2027-01-01
  # har urinish — yangi hisob va bitta OP-03 qatori (yanvar), Click hisob-kitobi bilan; Click oyining avvalgi yopilishi o'chiriladi
  q >/dev/null <<SQL
set session_replication_role = replica;
delete from public.fin_ch_closes where channel = 'click';
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name) values ('$A', lpad('$i', 20, '0'), '00101', 'Sinov bank', 'Poyga hisobi $i');
insert into public.fin_bank_imports (id, "accountId", "periodFrom", "periodTo", "linesTotal", "linesNew", "linesDup", "linesEarly", "balanceCheck", "chainCheck")
  values ('imp_$L', '$A', '$M', '2027-01-10', 1, 1, 0, 0, 'none', 'none');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", purpose, hash, state, "articleId", "classSrc", "decidedAt")
  values ('$L', '$A', 'imp_$L', '2027-01-10', 'in', 100000, '$i', 'Sinov to''lov tizimi', 'CLICK hisob-kitobi', md5('$L') || md5('x$L'), 'done', 'OP-03', 'rule', now());
insert into public.fin_ch_settlements (id, "lineId", channel, net, gross, fee, "feeMode", rate, "rateOk", src, note, "createdBy", "createdByName")
  values ('set_$L', '$L', 'click', 100000, 101000, 1000, 'net', 0.99, true, 'manual', '', 'RC_FM', 'Sinov Moliya');
-- oldingi urinishlarning qatorlari bu oyni yopishga xalaqit bermasin: ularning hisob-kitobi joyida (yoki qatori boshqa statiyada)
SQL
  # (1) toq urinish — hisob-kitobni olib tashlash; juft — bank qatori statiyasini o'zgartirish (trigger kaskadi). Tranzaksiya 1 s ushlanadi.
  if [ $((i % 2)) = 1 ]; then
    echo "begin; select (public.fin_ch_settle('{\"lineId\":\"$L\",\"remove\":true}'::jsonb) ->> 'ok'); select pg_sleep(1); commit;" | as_user RC_FM "$TMP/w.$i" &
  else
    echo "begin; select (public.fin_bank_line_set('{\"id\":\"$L\",\"articleId\":\"IN-06\",\"note\":\"Poyga sinovi uchun\"}'::jsonb) ->> 'ok'); select pg_sleep(1); commit;" | as_user RC_ACC "$TMP/w.$i" &
  fi
  sleep 0.3
  # (2) shu orada kanal oyini yopish
  echo "select (public.fin_ch_close('{\"channel\":\"click\",\"month\":\"$M\",\"note\":\"Poyga sinovi yopish\"}'::jsonb) ->> 'ok');" | as_user RC_ACC "$TMP/c.$i" &
  wait
  closed=$(q -c "select count(*) from public.fin_ch_closes where channel = 'click' and month = '$M' and \"reopenedAt\" is null")
  unset_lines=$(q -c "select count(*) from public.fin_bank_lines l where l.\"articleId\" = 'OP-03' and l.day between '$M' and '2027-01-31'
                       and not exists (select 1 from public.fin_ch_settlements s where s.\"lineId\" = l.id)")
  # yopilgan oy surati (saqlangan kredit va chiqish qoldig'i) hozir qayta hisoblangani bilan bir xilmi
  snap=$(q -c "select coalesce((select (x.credit = (app.fin_ch_month('click', '$M'::date) ->> 'credit')::numeric
                                         and x.closing = (app.fin_ch_month('click', '$M'::date) ->> 'closing')::numeric)::text
                                  from public.fin_ch_closes x where x.channel = 'click' and x.month = '$M' and x.\"reopenedAt\" is null), 'none')")
  wres=$(grep -cE '^(t|true)$' "$TMP/w.$i"); cres=$(grep -cE '^(t|true)$' "$TMP/c.$i")
  echo "  urinish $i ($( [ $((i % 2)) = 1 ] && echo 'hisob-kitobni olib tashlash' || echo 'qator statiyasini o‘zgartirish' )): o'zgartirish=$( [ "$wres" = 1 ] && echo ok || echo rad ) yopish=$( [ "$cres" = 1 ] && echo ok || echo rad ) → yopilgan: $closed, surat mos: $snap, hisob-kitobsiz OP-03: $unset_lines"
  if [ "$snap" = "false" ]; then badsnap=$((badsnap+1)); fi
  if [ "$closed" = "1" ] && [ "$unset_lines" != "0" ]; then badline=$((badline+1)); fi
  # keyingi urinish uchun: shu qatorni yopishga xalaqit bermaydigan holatga keltirish (hisob-kitob yo'q bo'lsa — qator OP-03 dan chiqariladi)
  q >/dev/null <<SQL
set session_replication_role = replica;
update public.fin_bank_lines set "articleId" = 'IN-06' where id = '$L' and not exists (select 1 from public.fin_ch_settlements s where s."lineId" = '$L');
SQL
done
chk "1 yopilgan oy surati (kredit, chiqish qoldig'i) qayta hisoblangani bilan bir xil ($RUNS urinish)" "$badsnap" "0"
chk "2 yopilgan oyda hisob-kitobi yo'q OP-03 qatori qolmaydi ($RUNS urinish)" "$badline" "0"
q >/dev/null -c "delete from app.fin_clock where id = 1"
rm -rf "$TMP"
echo "JAMI: $pass/$((pass+fail)) o'tdi"
[ "$fail" = 0 ]
