#!/usr/bin/env bash
# =====================================================================
# test-kassa-race.sh — KASSA PARALLEL (poyga) sinovi (moliya rejasi F1.3): raqamlash va kassa qulfi.
#   (1) 8 parallel seans × 200 kirim orderi, har 10-chisi ROLLBACK: raqamlar 1…N uzluksiz (bo'shliq yo'q, takror yo'q),
#       bekor qilingan tranzaksiya raqam «yemaydi», deadlock yo'q, qoldiq = hujjatlar yig'indisi;
#   (2) bir xil kalit (clientRef) 8 seansdan — bitta hujjat, qolganlari «takror»;
#   (3) bitta qoldiqqa ikki katta chiqim parallel — faqat BITTASI o'tadi; 8 ta chiqim — qoldiq hech qachon manfiy emas;
#   (4) ikki tasdiq (2-ro'yxat va Direktor) parallel — hujjat «tasdiqlangan» bo'ladi, hech biri yo'qolmaydi;
#   (6) bitta xodimning hisobdor qoldig'i va oy avansiga 8 tadan parallel qaytim — faqat qoldiq yetganlari o'tadi, deadlock yo'q;
#   (7) bitta o'qituvchi va oy: maosh qaytimi (OP-09), naqd maosh va ularni bekor qilish parallel — qulf tartibi bir xil
#       (S → P → L4): deadlock yo'q, berilgan maosh 0 … tasdiqlangan summa oralig'ida, moslik toza;
#   (11) kassaga qaytim yozilgan oyning eski naqd avans / maosh qatorlarini ikki seans parallel o'chiradi — oy sof summasi manfiy
#       bo'lmaydi (g8: tekshiruv xodim / oy navbati ostida, ikkinchisi kassa:staff_returned bilan rad); qaytim orderi va eski qatorni
#       o'chirish parallel — o'chirish o'zbekcha «qayta urining» (kassa:busy) bilan bekor, qaytim o'tadi, deadlock yo'q;
#   (5) kirimlar davom etayotganda kun yopiladi — yopilgandan keyingi kirimlar rad, kun jami = hujjatlar, tekshiruv o'tadi;
#   (9) ikki bosqichli smena topshirish (state-6): qabul kutilayotganda parallel kirimlar — qabulgacha rad (kassa:handover_pending),
#       keyin o'tadi, qabul paytidagi qoldiq topshirish paytidagi bilan bir xil; topshiruvchining kunni yopishi va qabul parallel — yopish
#       o'tmaydi; bekor qilish va qabul parallel — faqat bittasi; deadlock yo'q;
#   (10) kunni oynadagi qoldiq bilan yopish (state-2, expected) va parallel kirimlar: yopish yo o'tadi (farq 0), yo kassa:stale bilan
#       rad etiladi — eski qoldiq bilan soxta kamomad / ortiqcha hujjati yozilmaydi;
#   (8) sozlama qatori (fin_org) o'zgarayotganda pul yozuvi (state-7): davr qulfi va orqa sana bilan to'lov; kassani to'xtatish va
#       qayta ishga tushirish (ishga tushadigan kun) va naqd o'quv to'lovi — yozuvchi o'zgarish tugashini kutib, yangi qiymat bilan
#       tekshiradi; qayta sanash sozlama qatorini kassa qulfidan oldin kutadi (qulf tartibi); davr surati qulf bilan undan oldin
#       boshlangan to'lovni kutib, uni suratga oladi (8-bo'lim test soatini ertangi va indingi kunga suradi — baza nomi sinov bazasiniki
#       bo'lishi kerak: fx_… / …sinov… / …test…).
#   (12) bir xil fiskal chek raqami bilan parallel ikki kirim (kirim orderi va naqd o'quv to'lovi, ikkala tartibda; g11 sql-2): biri o'tadi,
#       ikkinchisi kassa:fiscal_dup (o'tkazishda kassa qulfi ostida tekshiriladi) — undan hujjat ham, raqam ham qolmaydi;
#   (13) tayyorlangan qayta ishga tushirish kunining birinchi hujjati va sanani bo'shatish parallel (g11 sql-1): kassa:busy yoki kassa:paused —
#       kassa ochiq kun bilan to'xtatilgan bo'lib qolmaydi.
#   (14) o'sha qaytarish oynasi kaliti bilan naqdsiz qaytarish va naqd qaytarish so'rovi parallel (g11 live-1b): ikkinchisi qulf ostida
#       rad (kassa:ref_mismatch / ref_mismatch via cash) — bitta qaytarish ikki usulda yozilmaydi; deadlock yo'q.
#   (15) F2.1 «Buxgalteriya» xarajatlari reyestri: o'sha oyna kaliti 8 seansdan — bitta hujjat; o'sha kontragent + hujjat № 8 ta oynadan —
#       bittasi, qolganlari fin:exp_dup; o'sha hujjatni bekor qilish va tuzatish parallel (ikkala tartibda) — faqat bittasi, yetim qator yo'q.
#   (16) F2.2 kontragent kartasi: o'sha tur + nom + STIR 8 seansdan (karta va eski «+ yangi» yo'li aralash) — bitta karta; o'sha STIR,
#       8 xil nom — bittasi, qolganlari fin:cp_stir_dup; o'sha kartani o'sha versiya bilan 8 seans o'zgartiradi — bittasi, qolganlari
#       fin:cp_changed.
#   (17) F2.13 qayta tasnif dalolatnomasi: o'sha hujjatga 8 seans so'rov — bittasi, qolganlari kassa:fix_pending; tasdiq va bekor qilish
#       parallel — faqat bitta o'tish (raqam va «Buxgalteriya» qatori holatga mos); ikki hujjat parallel tasdiqlansa — raqamlar takrorsiz.
#   (18) F2.6 avans hisoboti (ikki bosqich) va ortiqcha sarf: o'sha hisobdorga 8 seans hisobot — bittasi, qolganlari kassa:adv_pending;
#       tasdiq va rad parallel — bitta o'tish; tasdiq va o'sha hisobdordan qaytim parallel — bittasi o'tadi (ikkinchisi kassa:acc_over yoki
#       kassa:adv_stale); qarzdan ko'p «Ortiqcha sarfni qoplash» parallel — sig'gani o'tadi, qarz manfiy emas; hisobotni bekor qilish va
#       qoplash parallel — bittasi (kassa:due_used / kassa:due_over); hech qayerda deadlock yo'q (hisobdor qulfi qator qulfidan oldin).
#   FAQAT bo'sh sinov bazasida («--dev» zanjiri qurilgan). Baza o'zgaradi — tashlab yuboriladigan baza.
#   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" bash migration/test-kassa-race.sh <baza>
#   Natija: har tekshiruv PASS/FAIL; xato bo'lsa chiqish kodi 1.
# =====================================================================
set -uo pipefail
DB="${1:?baza nomi kerak}"
PSQL_CMD="${PSQL_CMD:-psql}"
W="${RACE_WORKERS:-8}"; N="${RACE_DOCS:-200}"
q(){ $PSQL_CMD -X -q -At -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
pass=0; fail=0
chk(){ if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "PASS $1"; else fail=$((fail+1)); echo "FAIL $1  (olindi: $2 ; kutilgan: $3)"; fi; }
[ "$(q -c "select count(*) from public.cash_docs")" = "0" ] || { echo "test-kassa-race.sh: kassa hujjatlari bor — faqat bo'sh sinov bazasida"; exit 1; }

q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles") values
  ('R_KAS','rk@x','kassir','active','[]'), ('R_FM','rf@x','finance_mgr','active','[]'), ('R_DIR','rd@x','director','active','[]'),
  ('R_KAS2','rk2@x','kassir','active','[]')
on conflict (id) do nothing;
insert into public.fin_counterparties (id, kind, name) values ('cp_rbank','bank','Poyga Bank'), ('cp_rsup','supplier','Poyga Yetkazuvchi')
on conflict (id) do nothing;
update public.fin_org set t1 = 100000000000, l1 = 0, extra = extra || '{"orgCashMax": 100000000000}'::jsonb where id = 'main';   -- poyga — qoida emas (F1.27); naqd qadami standart (500 so'm) — summalar unga karrali
SQL
as_sess(){   # $1 uid — seans boshida rolni o'rnatadigan satrlar
  printf "select set_config('request.jwt.claims', '{\"sub\":\"%s\",\"role\":\"authenticated\"}', false);\nset role authenticated;\n" "$1"
}
call_raw(){  # $1 uid, $2 SQL ifoda -> psql'ning to'liq chiqishi (xato bo'lsa ERROR / HINT qatorlari bilan)
  { as_sess "$1"; echo "select ($2)::text;"; } | $PSQL_CMD -X -q -At -d "$DB" 2>&1
}
call_as(){   # $1 uid, $2 SQL ifoda -> faqat natija qatori
  call_raw "$1" "$2" | tail -1
}
TODAY=$(q -c "select app.fin_today()")
chk "0 boshlang'ich qoldiq (0 so'm) kiritildi" "$(call_as R_DIR "public.kassa_opening_set('{\"amount\":0,\"startDay\":\"$TODAY\"}') ->> 'ok'")" "true"

TMP=$(mktemp -d)
# ---------- (1) parallel kirimlar, 10 % ROLLBACK ----------
for w in $(seq 1 "$W"); do
  { as_sess R_KAS
    for i in $(seq 1 "$N"); do
      ref=$(printf 'race-w%d-%04d' "$w" "$i")
      stmt="select 'no=' || (public.kassa_receipt('{\"op\":\"in_bank\",\"amount\":$((500 * (w + 1))),\"partyType\":\"bank\",\"partyId\":\"cp_rbank\",\"basis\":\"Poyga cheki\",\"clientRef\":\"$ref\"}'::jsonb) ->> 'no');"
      if [ $((i % 10)) = 0 ]; then echo "begin;"; echo "$stmt"; echo "rollback;"; else echo "$stmt"; fi
    done
  } > "$TMP/w$w.sql"
done
for w in $(seq 1 "$W"); do ( $PSQL_CMD -X -q -At -d "$DB" < "$TMP/w$w.sql" > "$TMP/w$w.out" 2>&1 ) & done
wait
committed=$(( W * (N - N / 10) ))
sum=0; for w in $(seq 1 "$W"); do sum=$(( sum + (N - N / 10) * 500 * (w + 1) )); done
chk "1a xato va deadlock yo'q" "$(cat "$TMP"/w*.out | grep -ci 'error\|deadlock')" "0"
chk "1b saqlangan hujjatlar soni" "$(q -c "select count(*) from public.cash_docs where form = 'KO1' and status = 'posted'")" "$committed"
chk "1c raqamlar 1…N uzluksiz: hisoblagich = soni = eng kattasi = turli raqamlar soni" \
    "$(q -c "select (select \"lastNo\" from public.doc_counters where desk = 'main' and series = 'KO1') || '/' || count(*) || '/' || max(no) || '/' || count(distinct no) from public.cash_docs where form = 'KO1' and no is not null")" \
    "$committed/$committed/$committed/$committed"
chk "1d ROLLBACK qilingan kirimlar iz qoldirmadi" "$(q -c "select count(*) from public.cash_docs where \"clientRef\" ~ '^race-w[0-9]+-[0-9]*0\$'")" "0"
chk "1e qoldiq = hujjatlar yig'indisi" "$(q -c "select trim_scale(app.kassa_day_balance((select id from public.cash_days where desk = 'main' and status = 'open')))")" "$sum"
chk "1f bo'shliq nazorati toza" "$(q -c "select app.kassa_gap_check('main', extract(year from app.fin_today())::int)")" "[]"

# ---------- (2) bir xil kalit 8 seansdan ----------
for i in $(seq 1 8); do
  ( call_as R_KAS "public.kassa_receipt('{\"op\":\"in_bank\",\"amount\":1000,\"partyType\":\"bank\",\"partyId\":\"cp_rbank\",\"basis\":\"Poyga cheki\",\"clientRef\":\"race-same-0001\"}'::jsonb) ->> 'dup'" > "$TMP/same.$i" ) &
done
wait
chk "2a bir xil kalit: bitta yangi, 7 takror, xato yo'q" "$(cat "$TMP"/same.* | grep -c '^false$')/$(cat "$TMP"/same.* | grep -c '^true$')/$(cat "$TMP"/same.* | grep -vc '^\(true\|false\)$')" "1/7/0"
chk "2b bazada bitta hujjat" "$(q -c "select count(*) from public.cash_docs where \"clientRef\" = 'race-same-0001'")" "1"
sum=$(( sum + 1000 ))

# ---------- (3) bitta qoldiqqa parallel chiqimlar ----------
mkreq(){   # $1 clientRef, $2 summa -> tasdiqlangan chiqim so'rovi id'si
  local id
  id=$(call_as R_KAS "public.kassa_payout_request('{\"op\":\"out_expense\",\"amount\":$2,\"partyType\":\"counterparty\",\"partyId\":\"cp_rsup\",\"articleId\":\"EX-16\",\"basis\":\"Poyga hujjati\",\"clientRef\":\"$1\"}'::jsonb) ->> 'id'")
  call_as R_FM "public.kassa_doc_approve('$id') ->> 'status'" >/dev/null
  echo "$id"
}
big=$(( sum * 6 / 10 / 500 * 500 ))
a=$(mkreq race-big-0001 "$big"); b=$(mkreq race-big-0002 "$big")
( call_raw R_KAS "public.kassa_doc_pay('$a') ->> 'status'" > "$TMP/big.1" ) &
( call_raw R_KAS "public.kassa_doc_pay('$b') ->> 'status'" > "$TMP/big.2" ) &
wait
chk "3a ikki katta chiqimdan faqat bittasi o'tdi" "$(cat "$TMP"/big.* | grep -c '^posted$')/$(cat "$TMP"/big.* | grep -c 'kassa:negative')" "1/1"
sum=$(( sum - big ))
part=$(( sum * 3 / 10 / 500 * 500 ))
ids=""; for i in $(seq 1 8); do ids="$ids $(mkreq "race-part-000$i" "$part")"; done
i=0; for id in $ids; do i=$((i+1)); ( call_raw R_KAS "public.kassa_doc_pay('$id') ->> 'status'" > "$TMP/part.$i" ) & done
wait
chk "3b sakkiz chiqimdan faqat qoldiq yetgani (3 ta) o'tdi" "$(cat "$TMP"/part.* | grep -c '^posted$')/$(cat "$TMP"/part.* | grep -c 'kassa:negative')" "3/5"
sum=$(( sum - 3 * part ))
chk "3c qoldiq manfiy emas va hisobga teng" "$(q -c "select trim_scale(app.kassa_day_balance((select id from public.cash_days where desk = 'main' and status = 'open')))")" "$sum"
chk "3d KO-2 raqamlari uzluksiz (rad etilganlar raqam yemadi)" \
    "$(q -c "select (select \"lastNo\" from public.doc_counters where desk = 'main' and series = 'KO2') || '/' || count(*) || '/' || max(no) from public.cash_docs where form = 'KO2' and no is not null")" "4/4/4"

# ---------- (4) ikki tasdiq parallel ----------
q >/dev/null -c "update public.fin_org set t1 = 0 where id = 'main'"
dids=""; for i in $(seq 1 8); do
  dids="$dids $(call_as R_KAS "public.kassa_payout_request('{\"op\":\"out_expense\",\"amount\":500,\"partyType\":\"counterparty\",\"partyId\":\"cp_rsup\",\"articleId\":\"EX-16\",\"basis\":\"Poyga hujjati\",\"clientRef\":\"race-two-000$i\"}'::jsonb) ->> 'id'")"
done
i=0; for id in $dids; do i=$((i+1))
  ( call_as R_FM "public.kassa_doc_approve('$id') ->> 'ok'" > "$TMP/ap.fm.$i" ) &
  ( call_as R_DIR "public.kassa_doc_approve('$id') ->> 'ok'" > "$TMP/ap.dir.$i" ) &
done
wait
chk "4a parallel ikki tasdiq: 16 tasi ham qabul qilindi" "$(cat "$TMP"/ap.* | grep -c '^true$')" "16"
chk "4b sakkiz hujjat ham «tasdiqlangan» (ikkala imzo joyida)" \
    "$(q -c "select count(*) from public.cash_docs where \"clientRef\" like 'race-two-%' and status = 'approved' and \"approvedBy\" = 'R_FM' and \"dirApprovedBy\" = 'R_DIR'")" "8"

# ---------- (6) xodim qoldig'i: parallel qaytimlar qoldiqdan oshmaydi (acc-3 hisobdor qulfi, acc-1 avans navbati) ----------
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.staff (id, "staffId", name, position) values ('r_st1','IQX-R1','Poyga Xodim','Farrosh') on conflict (id) do nothing;
SQL
mkpaid(){   # $1 operatsiya, $2 clientRef, $3 summa -> xodimga berilgan chiqim hujjati holati (T1 = 0: 2-ro'yxat va Direktor tasdig'i)
  local id
  id=$(call_as R_KAS "public.kassa_payout_request('{\"op\":\"$1\",\"amount\":$3,\"partyType\":\"employee\",\"partyId\":\"staff:r_st1\",\"basis\":\"Poyga avansi\",\"clientRef\":\"$2\"}'::jsonb) ->> 'id'")
  call_as R_FM "public.kassa_doc_approve('$id') ->> 'status'" >/dev/null
  call_as R_DIR "public.kassa_doc_approve('$id') ->> 'status'" >/dev/null
  call_as R_KAS "public.kassa_doc_pay('$id') ->> 'status'"
}
adv=$(( sum / 5 / 5000 * 5000 )); ret=$(( adv * 3 / 10 ))   # 3 ta qaytim sig'adi (90 %), 4-chisi — yo'q
chk "6a hisobdorga avans va ish haqi avansi berildi (qoldiqning 1/5 qismidan)" "$(mkpaid out_accountable race-acc-0001 $adv)/$(mkpaid out_advance race-adv-0001 $adv)" "posted/posted"
sum=$(( sum - 2 * adv ))
for i in $(seq 1 8); do
  ( call_raw R_KAS "public.kassa_receipt('{\"op\":\"in_acc_return\",\"amount\":$ret,\"partyType\":\"employee\",\"partyId\":\"staff:r_st1\",\"basis\":\"Poyga qaytimi\",\"clientRef\":\"race-ret-000$i\"}'::jsonb) ->> 'status'" > "$TMP/ret.$i" ) &
  ( call_raw R_KAS "public.kassa_receipt('{\"op\":\"in_staff_return\",\"amount\":$ret,\"month\":\"${TODAY:0:7}\",\"partyType\":\"employee\",\"partyId\":\"staff:r_st1\",\"articleId\":\"OP-08\",\"basis\":\"Poyga avans qaytimi\",\"clientRef\":\"race-sret-000$i\"}'::jsonb) ->> 'status'" > "$TMP/sret.$i" ) &
done
wait
chk "6b sakkiz parallel hisobdor qaytimidan faqat qoldiq yetgani (3 ta) o'tdi" "$(cat "$TMP"/ret.* | grep -c '^posted$')/$(cat "$TMP"/ret.* | grep -c 'kassa:acc_over')" "3/5"
chk "6c sakkiz parallel avans qaytimidan faqat avans qoldig'i yetgani (3 ta) o'tdi; deadlock yo'q" \
    "$(cat "$TMP"/sret.* | grep -c '^posted$')/$(cat "$TMP"/sret.* | grep -c 'kassa:staff_over')/$(cat "$TMP"/ret.* "$TMP"/sret.* | grep -ci 'deadlock')" "3/5/0"
chk "6d qoldiqlar manfiy emas: hisobdorda va oy avansida — avansning 10 % i (manfiy avans yozuvlari 3 ta)" \
    "$(q -c "select trim_scale(app.kassa_acc_open('staff:r_st1')) || '/' || trim_scale(app.payroll_adv('IQX-R1', '${TODAY:0:7}')) || '/' || (select count(*) from public.staff_advances where amount < 0)")" "$(( adv - 3 * ret ))/$(( adv - 3 * ret ))/3"
sum=$(( sum + 6 * ret ))

# ---------- (7) bitta o'qituvchi va oy: maosh qaytimi (OP-09), naqd maosh va bekor qilish parallel — qulf tartibi S → P → L4 ----------
#   Naqd maosh (kassa_salary_pay) maosh navbatini (S, darvoza trigeri) xodim kaliti navbatidan (P, kalit trigeri) OLDIN oladi;
#   qaytim va uni bekor qilish ham shu tartibda (kassa_link_prelock) — teskari tartib deadlock berardi; maosh orderini bekor qilish —
#   P bilan (undan yozilgan qaytimlar bilan bir navbat). O'tgan oy vedomosti tasdiqlangan: 3 000 000. Natija tartibga bog'liq —
#   tekshiruvlar invariant: har amal yo o'tadi, yo o'z qoidasi bilan rad etiladi; deadlock yo'q; berilgan maosh = o'tganlar yig'indisi,
#   0 … 3 000 000 oralig'ida (manfiy ham, tasdiqlangandan ko'p ham emas); moslik toza; kassa qoldig'i = hisob.
PREV=$(q -c "select to_char(app.fin_today() - interval '1 month', 'YYYY-MM')")
q >/dev/null <<SQL
set session_replication_role = replica;
insert into public.teachers (id, "teacherId", name, pauses) values ('r_t1','IQT-R1','Poyga Oqituvchi','[]') on conflict (id) do nothing;
insert into public.config (id, "payrollApprovalFrom") values ('finance', '$PREV')
  on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom";
insert into public.payroll_runs (id, status, "approvedBy", "approvedAt") values ('$PREV', 'approved', 'R_DIR', now()) on conflict (id) do nothing;
insert into public.payroll_lines (id, "runId", "personType", "personId", "refId", name, gross, payable)
  values ('${PREV}__teacher__IQT-R1', '$PREV', 'teacher', 'IQT-R1', 'r_t1', 'Poyga', 3000000, 3000000) on conflict (id) do nothing;
SQL
salp(){ echo "{\"id\":\"$1\",\"method\":\"cash\",\"teacherId\":\"IQT-R1\",\"payeeRef\":\"teachers:r_t1\",\"teacherName\":\"Poyga\",\"month\":\"$PREV\",\"paid\":$2,\"gross\":3000000,\"advance\":0,\"deduction\":0,\"subBonus\":0,\"net\":3000000,\"carryIn\":0,\"carryOut\":0}"; }
op9(){ echo "{\"op\":\"in_staff_return\",\"amount\":$2,\"month\":\"$PREV\",\"partyType\":\"employee\",\"partyId\":\"teachers:r_t1\",\"articleId\":\"OP-09\",\"basis\":\"Poyga maosh qaytimi\",\"clientRef\":\"$1\"}"; }
state7(){ q -c "select coalesce(trim_scale(sum(paid)), 0) from public.salary_payments where \"teacherId\" = 'IQT-R1' and month = '$PREV'" | tr '\n' '/'
          q -c "select (app.kassa_reconcile(null, null) ->> 'total') || '/' || trim_scale(app.kassa_day_balance((select id from public.cash_days where desk = 'main' and status = 'open')))"; }
in7(){ [ "$net" -ge 0 ] && [ "$net" -le 3000000 ] && echo ichida; }
chk "7a kassa bugundan ishga tushirildi (shu kungi hujjatlar moslikdan o'tdi); kassaga bankdan 20 000 000 kirdi; o'qituvchiga o'tgan oy uchun naqd maosh 1 000 000 berildi" \
    "$(call_as R_DIR "public.fin_org_set('{\"kassaGoLive\":\"$TODAY\"}') ->> 'kassaGoLive'")/$(call_as R_KAS "public.kassa_receipt('{\"op\":\"in_bank\",\"amount\":20000000,\"partyType\":\"bank\",\"partyId\":\"cp_rbank\",\"basis\":\"Poyga cheki\",\"clientRef\":\"race-fund-0001\"}'::jsonb) ->> 'status'")/$(call_as R_KAS "public.kassa_salary_pay('$(salp sp_race_s0000 1000000)'::jsonb) -> 'kassa' ->> 'status'")" "$TODAY/posted/posted"
sum=$(( sum + 20000000 - 1000000 )); net=1000000
# 1-to'lqin: 8 ta qaytim (200 000) va 8 ta maosh (300 000)
for i in $(seq 1 8); do
  ( call_raw R_KAS "public.kassa_receipt('$(op9 race-op9-000$i 200000)'::jsonb) ->> 'status'" > "$TMP/r7.$i" ) &
  ( call_raw R_KAS "public.kassa_salary_pay('$(salp sp_race_s000$i 300000)'::jsonb) -> 'kassa' ->> 'status'" > "$TMP/s7.$i" ) &
done
wait
pr=$(cat "$TMP"/r7.* | grep -c '^posted$'); ps=$(cat "$TMP"/s7.* | grep -c '^posted$')
chk "7b sakkiz qaytim (200 000) va sakkiz maosh (300 000) parallel: o'tdi yoki rad (qaytim — berilgandan katta, maosh — tasdiqlangandan ko'p); deadlock yo'q" \
    "$(( pr + $(cat "$TMP"/r7.* | grep -c 'kassa:staff_over') ))/$(( ps + $(cat "$TMP"/s7.* | grep -c 'tasdiqlangan summadan oshadi') ))/$(cat "$TMP"/r7.* "$TMP"/s7.* | grep -ci 'deadlock')" "8/8/0"
sum=$(( sum + 200000 * pr - 300000 * ps )); net=$(( net + 300000 * ps - 200000 * pr ))
chk "7c berilgan maosh = 1 000 000 + o'tgan maoshlar − o'tgan qaytimlar (0 … 3 000 000); moslik toza; kassa qoldig'i hisobga teng" "$(state7)/$(in7)" "$net/0/$sum/ichida"
# 2-to'lqin: o'tgan qaytimlar bekor qilinadi (darvoza bilan bir navbat — S) va yana 8 ta maosh beriladi
ids7=$(q -c "select string_agg(id, ' ' order by id) from public.cash_docs where \"clientRef\" like 'race-op9-%' and status = 'posted'")
i=0; for id in $ids7; do i=$((i+1)); ( call_raw R_KAS "public.kassa_doc_void('$id', 'Poyga bekor') ->> 'status'" > "$TMP/v7.$i" ) & done
for i in $(seq 1 8); do ( call_raw R_KAS "public.kassa_salary_pay('$(salp sp_race_s001$i 300000)'::jsonb) -> 'kassa' ->> 'status'" > "$TMP/t7.$i" ) & done
wait
pv=$(cat "$TMP"/v7.* | grep -c '^void$'); pt=$(cat "$TMP"/t7.* | grep -c '^posted$')
chk "7d qaytimlarni bekor qilish (qaytgan pul qayta berilgan bo'lsa — rad) va yana 8 ta maosh parallel: o'tdi yoki o'z qoidasi bilan rad; deadlock yo'q" \
    "$(( pv + $(cat "$TMP"/v7.* | grep -c 'kassa:salary_repaid') ))/$(( pt + $(cat "$TMP"/t7.* | grep -c 'tasdiqlangan summadan oshadi') ))/$(cat "$TMP"/v7.* "$TMP"/t7.* | grep -ci 'deadlock')" "$pr/8/0"
sum=$(( sum - 200000 * pv - 300000 * pt )); net=$(( net + 200000 * pv + 300000 * pt ))
chk "7e berilgan maosh tasdiqlangandan oshmadi (0 … 3 000 000) va o'tganlar yig'indisiga teng; moslik toza; kassa qoldig'i hisobga teng" "$(state7)/$(in7)" "$net/0/$sum/ichida"
# 3-to'lqin: 8 ta katta qaytim (2 100 000) va shu payt birinchi maosh orderi (1 000 000) bekor qilinadi — bir navbatda (P): kim oldin
#   o'tsa, ikkinchisi rad etiladi (qaytimdan keyin bekor qilinsa yoki bekor qilingandan keyin qaytim bo'lsa sof berilgan manfiy bo'lardi)
s0=$(q -c "select \"cashDocId\" from public.salary_payments where id = 'sp_race_s0000'")
for i in $(seq 1 8); do ( call_raw R_KAS "public.kassa_receipt('$(op9 race-op9-001$i 2100000)'::jsonb) ->> 'status'" > "$TMP/u7.$i" ) & done
( call_raw R_KAS "public.kassa_doc_void('$s0', 'Poyga bekor') ->> 'status'" > "$TMP/w7.0" ) &
wait
pw=$(grep -c '^void$' "$TMP/w7.0"); pu=$(cat "$TMP"/u7.* | grep -c '^posted$')
chk "7f 8 ta katta qaytim va birinchi maoshni bekor qilish parallel: o'tdi yoki o'z qoidasi bilan rad (qaytim — berilgandan katta, bekor qilish — undan qaytim bor); deadlock yo'q" \
    "$(( pw + $(grep -c 'kassa:staff_returned' "$TMP/w7.0") ))/$(( pu + $(cat "$TMP"/u7.* | grep -c 'kassa:staff_over') ))/$(cat "$TMP"/w7.0 "$TMP"/u7.* | grep -ci 'deadlock')" "1/8/0"
sum=$(( sum + 1000000 * pw + 2100000 * pu )); net=$(( net - 1000000 * pw - 2100000 * pu ))
chk "7g sof berilgan maosh manfiy emas (0 … 3 000 000) va o'tganlar yig'indisiga teng; moslik toza; kassa qoldig'i hisobga teng" "$(state7)/$(in7)" "$net/0/$sum/ichida"

# ---------- (11) g8: kassaga qaytim yozilgan oyning eski naqd avans / maosh qatorlarini parallel o'chirish ----------
#   Eski (kassa hujjatisiz) naqd avans A, B, C — 60 000 dan, kassaga qaytim −100 000 (kassa hujjatiga bog'langan): bittasini o'chirish
#   mumkin (oy sof summasi 20 000), ikkitasini — yo'q (−40 000, kassa:staff_returned). A seansi o'chirib 2 s kutadi, B 0,5 s keyin boshqa
#   qatorni o'chiradi: tekshiruv xodim navbati (P) ostida — B navbat kutib, A natijasini ko'radi va rad etiladi (avval ikkalasi ham o'tardi).
#   Urug' va qoldiq triggerlarsiz (keyingi bo'limlar moslik / qoldiq hisobiga ta'sir qilmasin).
#   O'chiruvchi — Direktor (audit-11 r4, A5-01: xodim avansi va maosh berish yozuvini endi faqat Direktor o'chiradi — audit-11-maosh.sql;
#   bu bo'lim kassa qo'riqchisining navbatini sinaydi, u rolga qaramaydi va Direktor qo'riqchisidan OLDIN ishlaydi).
MON11=${TODAY:0:7}
q >/dev/null <<SQL
set session_replication_role = replica;
insert into public.staff_advances (id, "teacherId", "payeeRef", "teacherName", amount, month, date, "cashDocId") values
  ('adv_r11a', 'IQX-R11', 'staff:r_st11', 'Poyga', 60000, '$MON11', '$TODAY', null), ('adv_r11b', 'IQX-R11', 'staff:r_st11', 'Poyga', 60000, '$MON11', '$TODAY', null),
  ('adv_r11c', 'IQX-R11', 'staff:r_st11', 'Poyga', 60000, '$MON11', '$TODAY', null), ('adv_r11r', 'IQX-R11', 'staff:r_st11', 'Poyga', -100000, '$MON11', '$TODAY', 'cd_race11_ret');
SQL
( { as_sess R_DIR; echo "begin;"; echo "delete from public.staff_advances where id = 'adv_r11a';"
    echo "select 'A|' || count(*) from public.staff_advances where id = 'adv_r11a';"; echo "select pg_sleep(2);"; echo "commit;"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/11.A" 2>&1 ) &
sleep 0.5
{ as_sess R_DIR; echo "delete from public.staff_advances where id = 'adv_r11b';"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/11.B" 2>&1
wait
chk "11a qaytim yozilgan oyning ikki eski naqd avans qatorini parallel o'chirish: biri o'tdi, ikkinchisi navbatda A natijasini ko'rib rad etildi (kassa:staff_returned); oy sof summasi manfiy emas; deadlock yo'q" \
    "$(grep -c '^A|0$' "$TMP/11.A")/$(grep -c 'kassa:staff_returned' "$TMP/11.B")/$(q -c "select trim_scale(sum(amount)) from public.staff_advances where \"teacherId\" = 'IQX-R11'")/$(cat "$TMP/11.A" "$TMP/11.B" | grep -ci 'deadlock')" "1/1/20000/0"
#   (11c) qaytim orderi va eski qatorni o'chirish parallel (g8 tekshiruvchisi): qaytim avval xodim navbatini (P), keyin shu oy qatorlarini
#   (FOR SHARE) oladi, o'chirish esa avval qator qulfini, keyin navbatni — teskari tartib. O'chirish navbatni kutmaydi (so'raydi): navbat
#   bo'shamasa ≈ 5 s dan keyin o'zbekcha «qayta urining» (kassa:busy) bilan bekor bo'ladi va qaytim o'tadi — deadlock (inglizcha xato) yo'q.
#   Qaytimning P navbati sinovda qo'lda oldinroq olinadi (qaytimning o'zi ham shu navbatni birinchi oladi; shu seansda qayta olinadi).
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.staff (id, "staffId", name, position) values ('r_st11','IQX-R11','Poyga Xodim 11','Farrosh') on conflict (id) do nothing;
SQL
( { as_sess R_KAS; echo "begin;"; echo "select pg_advisory_xact_lock(hashtext('iqror:payroll:IQX-R11'));"; echo "select pg_sleep(1);"
    echo "select 'A|' || (public.kassa_receipt('{\"op\":\"in_staff_return\",\"amount\":10000,\"month\":\"$MON11\",\"partyType\":\"employee\",\"partyId\":\"staff:r_st11\",\"articleId\":\"OP-08\",\"basis\":\"Poyga avans qaytimi 11\",\"clientRef\":\"race-sret-11c\"}'::jsonb) ->> 'status');"
    echo "commit;"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/11c.A" 2>&1 ) &
sleep 0.3
{ as_sess R_DIR; echo "delete from public.staff_advances where id = 'adv_r11c';"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/11c.B" 2>&1
wait
chk "11c qaytim orderi (navbat → qatorlar) va eski qatorni o'chirish (qator → navbat) parallel: o'chirish kassa:busy bilan bekor, qaytim o'tdi; oy sof summasi 10 000; deadlock yo'q" \
    "$(grep -c '^A|posted$' "$TMP/11c.A")/$(grep -c 'kassa:busy' "$TMP/11c.B")/$(q -c "select trim_scale(sum(amount)) from public.staff_advances where \"teacherId\" = 'IQX-R11'")/$(cat "$TMP/11c.A" "$TMP/11c.B" | grep -ci 'deadlock')" "1/1/10000/0"
sum=$(( sum + 10000 ))   # qaytim orderi (KO-1) kassa qoldig'iga qo'shildi (kun 5-bo'limda shu summa bilan yopiladi)
#   Xuddi shu maosh bilan (oy bo'yicha maosh navbati — S): eski naqd maosh qatorlari va maosh qaytimi
q >/dev/null <<SQL
set session_replication_role = replica;
insert into public.salary_payments (id, "teacherId", "payeeRef", "teacherName", month, paid, date, "cashDocId") values
  ('sp_r11a', 'IQT-R11', 'teachers:r_t11', 'Poyga', '$MON11', 60000, '$TODAY', null), ('sp_r11b', 'IQT-R11', 'teachers:r_t11', 'Poyga', '$MON11', 60000, '$TODAY', null),
  ('sp_r11c', 'IQT-R11', 'teachers:r_t11', 'Poyga', '$MON11', 60000, '$TODAY', null), ('sp_r11r', 'IQT-R11', 'teachers:r_t11', 'Poyga', '$MON11', -100000, '$TODAY', 'cd_race11_sret');
SQL
( { as_sess R_DIR; echo "begin;"; echo "delete from public.salary_payments where id = 'sp_r11a';"
    echo "select 'A|' || count(*) from public.salary_payments where id = 'sp_r11a';"; echo "select pg_sleep(2);"; echo "commit;"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/11b.A" 2>&1 ) &
sleep 0.5
{ as_sess R_DIR; echo "delete from public.salary_payments where id = 'sp_r11b';"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/11b.B" 2>&1
wait
chk "11b xuddi shunday eski naqd maosh qatorlari (oy bo'yicha maosh navbati): biri o'tdi, ikkinchisi rad (kassa:staff_returned); oy sof summasi manfiy emas; deadlock yo'q" \
    "$(grep -c '^A|0$' "$TMP/11b.A")/$(grep -c 'kassa:staff_returned' "$TMP/11b.B")/$(q -c "select trim_scale(sum(paid)) from public.salary_payments where \"teacherId\" = 'IQT-R11'")/$(cat "$TMP/11b.A" "$TMP/11b.B" | grep -ci 'deadlock')" "1/1/20000/0"
q >/dev/null <<'SQL'
set session_replication_role = replica;
delete from public.staff_advances where id like 'adv\_r11%';
delete from public.salary_payments where id like 'sp\_r11%';
SQL

# ---------- (5) kirimlar davom etayotganda kun yopiladi ----------
for w in 1 2 3 4; do
  { as_sess R_KAS
    for i in $(seq 1 60); do
      echo "select 'r=' || coalesce(public.kassa_receipt('{\"op\":\"in_bank\",\"amount\":500,\"partyType\":\"bank\",\"partyId\":\"cp_rbank\",\"basis\":\"Poyga cheki\",\"clientRef\":\"$(printf 'race-c%d-%04d' "$w" "$i")\"}'::jsonb) ->> 'no', '?');"
    done
  } > "$TMP/c$w.sql"
done
for w in 1 2 3 4; do ( $PSQL_CMD -X -q -At -d "$DB" < "$TMP/c$w.sql" > "$TMP/c$w.out" 2>&1 ) & done
sleep 0.15
call_as R_KAS "public.kassa_day_close('{\"day\":\"$TODAY\",\"counted\":$sum}'::jsonb) ->> 'ok'" > "$TMP/close.out"
wait
chk "5a kun yopildi" "$(cat "$TMP/close.out")" "true"
ok5=$(cat "$TMP"/c*.out | grep -c '^r=[0-9]'); rej5=$(cat "$TMP"/c*.out | grep -c 'kassa kuni yopilgan'); oth5=$(cat "$TMP"/c*.out | grep -ci 'deadlock')
chk "5b har kirim yo o'tdi, yo «kun yopilgan» deb rad etildi; deadlock yo'q" "$((ok5 + rej5))/$oth5" "240/0"
chk "5c yopilgan kunda o'tgan kirimlar soni bazadagi bilan bir xil" "$(q -c "select count(*) from public.cash_docs where \"clientRef\" like 'race-c%' and status = 'posted'")" "$ok5"
chk "5d I4: kun oxiri = kun boshi + kirim − chiqim (hujjatlardan qayta hisoblangan) = sanalgan" \
    "$(q -c "select (d.closing = d.opening + (select coalesce(sum(amount) filter (where form = 'KO1'), 0) - coalesce(sum(amount) filter (where form = 'KO2'), 0) from public.cash_docs c where c.\"dayId\" = d.id and c.status = 'posted'))::text || '/' || (d.counted = d.closing)::text from public.cash_days d where d.desk = 'main' and d.day = '$TODAY'")" "true/true"
chk "5e farq hujjati: yopish paytigacha o'tgan kirimlar summasi" \
    "$(q -c "select (abs(d.diff) = (select coalesce(sum(amount), 0) from public.cash_docs c where c.\"dayId\" = d.id and c.status = 'posted' and c.\"clientRef\" like 'race-c%'))::text from public.cash_days d where d.desk = 'main' and d.day = '$TODAY'")" "true"
chk "5f Moliya menejeri tekshirdi (xesh, jamlar, raqamlar)" "$(call_as R_FM "public.kassa_day_verify('main', '$TODAY', true) -> 'day' ->> 'status'")" "verified"
chk "5g raqamlash yakunda ham uzluksiz" "$(q -c "select app.kassa_gap_check('main', extract(year from app.fin_today())::int)")" "[]"

# ---------- (8) sozlama qatori (fin_org) o'zgarishi va pul yozuvi parallel (state-7) ----------
#   Davr qulfi / ishga tushadigan kun FOR UPDATE bilan o'zgarayotganda yozuvchi qatorni FOR SHARE bilan o'qiydi: o'zgarish tugashini
#   kutadi va YANGI qiymat bilan tekshiradi (avval eski qiymat bilan o'tib ketardi: yopilgan davrga to'lov, KO-1 siz naqd to'lov).
#   A — Direktor tranzaksiyasi (o'zgarish + 2 s kutish + commit), B — 0,5 s keyin boshlangan pul yozuvi.
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values ('r_s1','R-1','Poyga Oquvchi',5,'A','uz','',1,'[]') on conflict (id) do nothing;
SQL
slow_tx(){   # $1 uid, $2 SQL ifoda — tranzaksiya ichida bajariladi, 2 s kutib commit qilinadi; $3 — chiqish fayli
  { as_sess "$1"; echo "begin;"; echo "select 'A|' || ($2)::text;"; echo "select pg_sleep(2);"; echo "commit;"; } | $PSQL_CMD -X -q -At -d "$DB" > "$3" 2>&1
}
PREV_DAY=$(q -c "select app.fin_today() - 1"); NEXT_DAY=$(q -c "select app.fin_today() + 1")
( slow_tx R_DIR "public.fin_period_lock('$PREV_DAY', 'poyga') ->> 'lockedThrough'" "$TMP/8a.A" ) &
sleep 0.5
call_raw R_FM "public.record_manual_payment('man_race8_0001', 'R-1', 100000, 'bank', '$PREV_DAY', '', '', '', null, null) ->> 'ok'" > "$TMP/8a.B"
wait
chk "8a davr qulfi o'rnatilayotganda orqa sana bilan to'lov: qulf tugashini kutdi va yangi qulf bilan rad etildi (yopilgan davrga to'lov tushmadi)" \
    "$(grep -c "^A|$PREV_DAY" "$TMP/8a.A")/$(grep -c 'fin:locked' "$TMP/8a.B")/$(q -c "select count(*) from public.payments where id = 'man_race8_0001'")" "1/1/0"
# Kassani to'xtatish uchun: pul berilmagan so'rovlar bekor qilinadi (Direktor); bugungi kun yopilgan va tekshirilgan (5-bo'lim)
for id in $(q -c "select id from public.cash_docs where desk = 'main' and status in ('draft', 'approved') order by id"); do
  call_as R_DIR "public.kassa_doc_cancel('$id', 'Poyga: to''xtatishdan oldin') ->> 'status'" >/dev/null
done
( slow_tx R_DIR "coalesce(public.fin_org_set('{\"kassaGoLive\":null}') ->> 'kassaGoLive', 'bo''sh')" "$TMP/8b.A" ) &
sleep 0.5
call_raw R_KAS "coalesce(public.record_manual_payment('man_race8_0002', 'R-1', 60000, 'cash', null, '', '', '', null, '{\"fiscalNo\":\"F-R8-2\"}'::jsonb) ->> 'kassa', 'KO-1 siz')" > "$TMP/8b.B"
wait
# (g4r-2: bugun — oxirgi kassa kuni: to'xtatilgan kassada bu sana bilan kassa hujjatisiz naqd to'lov yozilmaydi — yangi qiymat shu; eski
#   qiymat bilan esa kassa hujjatiga urinib, yopilgan kun xatosini olardi — kassa:day_closed)
chk "8b kassa to'xtatilayotganda naqd o'quv to'lovi: to'xtatish tugashini kutdi va yangi holat bilan tekshirildi (to'xtatilgan kassa, oxirgi kassa kuni — kassa:paused_live_day; eskicha «ishlaydi» deb kassa hujjatiga urinmadi)" \
    "$(grep -c '^A|bo.sh' "$TMP/8b.A")/$(grep -c 'kassa:paused_live_day' "$TMP/8b.B")/$(grep -c 'kassa:day_closed' "$TMP/8b.B")/$(q -c "select (\"pausedAt\" is not null)::text from public.cash_desks where id = 'main'")/$(q -c "select count(*) from public.payments where id = 'man_race8_0002'")" "1/1/0/true/0"
# Ertasi kun (test soati — sinov bazasi): to'xtatilgan davr puli — bugungi sana bilan; komissiya sanashi va qayta ishga tushirish — indinga
#   (to'xtatilgan davr yozuvi qayta ishga tushirish kunidan oldin bo'lsin)
DAY2=$(q -c "select app.fin_today() + 2")
q >/dev/null -c "insert into app.fin_clock (id, t) values (1, ('$NEXT_DAY 08:30')::timestamp at time zone 'Asia/Tashkent') on conflict (id) do update set t = excluded.t"
chk "8b2 to'xtatilgan davr sanasi (ertasi kun): naqd o'quv to'lovi KO-1 siz" \
    "$(call_as R_KAS "coalesce(public.record_manual_payment('man_race8_0005', 'R-1', 60000, 'cash', null, '', '', '', null, null) ->> 'kassa', 'KO-1 siz')")" "KO-1 siz"
q >/dev/null -c "insert into app.fin_clock (id, t) values (1, ('$NEXT_DAY 09:00')::timestamp at time zone 'Asia/Tashkent') on conflict (id) do update set t = excluded.t"
X8=$(q -c "select trim_scale(closing) from public.cash_days where desk = 'main' and day = '$TODAY'")
chk "8c qayta ishga tushirish qoldig'i (komissiya: oxirgi kun oxiri + to'xtatilgan davrdagi 60 000) indinga uchun kiritildi" \
    "$(call_as R_DIR "public.kassa_opening_set('{\"amount\":$((X8 + 60000)),\"startDay\":\"$DAY2\"}') ->> 'delta'")" "60000"
# (8c2) qulf tartibi (g4-v1): kassa_opening_set sozlama qatorini kassa qulfi (L4) va kassa qatoridan OLDIN oladi — fin_org shu payt
#   o'zgarayotgan bo'lsa ularni ushlamay kutadi (aksincha: fin_org_set → app.kassa_golive_guard kassa qatorini yangilashda o'zaro qulflanish).
#   A — sozlama qatorini 2 s ushlab turadi; O — 0,5 s keyin qayta sanash; yana 0,5 s keyin tekshiruv: L4 va kassa qatori bo'sh.
T1=$(q -c "select trim_scale(t1) from public.fin_org where id = 'main'")
( slow_tx R_DIR "public.fin_org_set('{\"t1\":$T1}') ->> 't1'" "$TMP/8c2.A" ) &
sleep 0.5
( call_raw R_DIR "public.kassa_opening_set('{\"amount\":$((X8 + 60000)),\"startDay\":\"$DAY2\",\"note\":\"Poyga: qayta sanaldi\"}') ->> 'delta'" > "$TMP/8c2.O" ) &
sleep 0.5
P8=$(q -c "select pg_try_advisory_xact_lock(hashtext('iqror_desk:main'))::text || '/' || (select count(*) from (select 1 from public.cash_desks where id = 'main' for update skip locked) x)")
wait
chk "8c2 qulf tartibi: sozlama qatori o'zgarayotganda qayta sanash kassa qulfini va kassa qatorini ushlamay kutdi, keyin o'tdi" \
    "$P8/$(grep -c '^A|' "$TMP/8c2.A")/$(tail -1 "$TMP/8c2.O")" "true/1/1/60000"
q >/dev/null -c "insert into app.fin_clock (id, t) values (1, ('$DAY2 09:00')::timestamp at time zone 'Asia/Tashkent') on conflict (id) do update set t = excluded.t"
( slow_tx R_DIR "public.fin_org_set('{\"kassaGoLive\":\"$DAY2\"}') ->> 'kassaGoLive'" "$TMP/8d.A" ) &
sleep 0.5
call_raw R_KAS "public.record_manual_payment('man_race8_0003', 'R-1', 40000, 'cash', null, '', '', '', null, '{\"fiscalNo\":\"F-R8-3\"}'::jsonb) #>> '{kassa,day}'" > "$TMP/8d.B"
wait
chk "8d kassa qayta ishga tushirilayotganda naqd o'quv to'lovi: tugashini kutdi va KO-1 bilan yozildi (kun boshi — sanalgan summa); moslik toza" \
    "$(grep -c "^A|$DAY2" "$TMP/8d.A")/$(tail -1 "$TMP/8d.B")/$(q -c "select trim_scale(opening) from public.cash_days where desk = 'main' and day = '$DAY2'")/$(q -c "select app.kassa_reconcile(null, null) ->> 'total'")" \
    "1/$DAY2/$((X8 + 60000))/0"
# (8e) davr surati qulf bilan va undan OLDIN boshlangan orqa sanali to'lov (g4-v1): surat sozlama qatorini mazmundan oldin oladi —
#   to'lov tugashini kutadi va to'lov suratga kiradi (avval mazmun darhol hisoblanib, qulf keyin qo'yilardi: to'lov yopilgan davrda,
#   lekin suratda yo'q). B — 2 s ochiq turadigan to'lov (bugungi kassa kunidan oldingi sana), A — 0,5 s keyin surat + qulf.
( slow_tx R_FM "public.record_manual_payment('man_race8_0004', 'R-1', 70000, 'bank', '$TODAY', '', '', '', null, null) ->> 'ok'" "$TMP/8e.B" ) &
sleep 0.5
call_raw R_DIR "public.fin_snapshot_take('{\"asOf\":\"$TODAY\",\"lock\":true}') ->> 'id'" > "$TMP/8e.A"
wait
SNAP=$(tail -1 "$TMP/8e.A")
chk "8e davr surati (qulf bilan) shu payt yozilayotgan orqa sanali to'lovni kutdi: to'lov qo'llangan, davr yopilgan va to'lov suratda (o'quvchi avansi = hozirgi)" \
    "$(grep -c '^A|true' "$TMP/8e.B")/$(q -c "select (\"lockedThrough\" = '$TODAY')::text from public.fin_org where id = 'main'")/$(q -c "select status from public.payments where id = 'man_race8_0004'")/$(q -c "select (coalesce((select (s ->> 'credit')::numeric from public.fin_snapshots f, jsonb_array_elements(f.payload -> 'students') s where f.id = '$SNAP' and s ->> 'studentId' = 'R-1'), -1) = (select credit from public.student_credit where id = 'R-1'))::text")" \
    "1/true/applied/true"
# ---------- (9) ikki bosqichli smena topshirish (state-6) va kassa yozuvlari / kunni yopish / bekor qilish parallel ----------
#   DAY2 ochiq kun, kassa egasi — R_KAS (8d). Har bo'limda avval topshirish yoziladi (qabul kutiladi), keyin seanslar bir vaqtda.
BAL(){ q -c "select trim_scale(app.kassa_day_balance((select id from public.cash_days where desk = 'main' and status = 'open')))"; }
HID(){ sed -n 's/.*"id": "\(ho_[0-9a-f]*\)".*/\1/p' | head -1; }
# (9a) 8 seans × 15 kirim va 0,3 s keyin qabul: qabulgacha rad, keyin o'tadi; qabul paytida qoldiq o'zgarmagan (dalolatnoma farqi 0)
H9=$(call_as R_KAS "public.kassa_handover('{\"counted\":$(BAL),\"toUid\":\"R_KAS2\"}'::jsonb)" | HID)
for w in $(seq 1 8); do
  { as_sess R_KAS
    for i in $(seq 1 15); do
      echo "select 'r=' || coalesce(public.kassa_receipt('{\"op\":\"in_bank\",\"amount\":500,\"partyType\":\"bank\",\"partyId\":\"cp_rbank\",\"basis\":\"Poyga cheki\",\"clientRef\":\"$(printf 'race-h%d-%04d' "$w" "$i")\"}'::jsonb) ->> 'no', '?');"
      echo "select pg_sleep(0.03);"
    done
  } > "$TMP/h$w.sql"
done
for w in $(seq 1 8); do ( $PSQL_CMD -X -q -At -d "$DB" < "$TMP/h$w.sql" > "$TMP/h$w.out" 2>&1 ) & done
sleep 0.3
call_raw R_KAS2 "public.kassa_handover_accept('$H9') #>> '{handover,status}'" > "$TMP/h9.acc"
wait
ok9=$(cat "$TMP"/h*.out | grep -c '^r=[0-9]'); rej9=$(cat "$TMP"/h*.out | grep -c 'kassa:handover_pending'); oth9=$(cat "$TMP"/h*.out | grep -ci 'deadlock')
chk "9a qabul kutilayotganda parallel kirimlar: har biri yo o'tdi (qabuldan keyin), yo «smena topshirilmoqda» deb rad; qabulgacha birortasi o'tmadi (qabul paytidagi qoldiq = topshirish paytidagi, farq 0); kassa egasi — qabul qiluvchi; deadlock yo'q" \
    "$((ok9 + rej9))/$oth9/$(tail -1 "$TMP/h9.acc")/$(q -c "select (n.expected = h.expected)::text || ':' || trim_scale(n.diff) from public.cash_handovers h join public.cash_counts n on n.id = h.\"countId\" where h.id = '$H9'")/$(q -c "select \"cashierUid\" from public.cash_days where desk = 'main' and status = 'open'")/$(q -c "select (count(*) = $ok9)::text from public.cash_docs where \"clientRef\" like 'race-h%' and status = 'posted'")" \
    "120/0/accepted/true:0/R_KAS2/true"
# (9b) topshiruvchi (kassa egasi R_KAS2) kunni komissiyasiz yopmoqchi va qabul qiluvchi qabul qiladi — bir vaqtda: yopish o'tmaydi
#   (avval — «smena topshirilmoqda», keyin — endi kassa egasi emas, komissiya kerak); qabul o'tadi, kun ochiq qoladi
H9B=$(call_as R_KAS2 "public.kassa_handover('{\"counted\":$(BAL),\"toUid\":\"R_KAS\"}'::jsonb)" | HID)
( call_raw R_KAS2 "public.kassa_day_close('{\"day\":\"$DAY2\",\"counted\":$(BAL)}'::jsonb) ->> 'ok'" > "$TMP/h9b.close" ) &
( call_raw R_KAS "public.kassa_handover_accept('$H9B') #>> '{handover,status}'" > "$TMP/h9b.acc" ) &
wait
chk "9b topshiruvchining kunni yopishi va qabul parallel: yopish rad (kutilmoqda yoki komissiya), qabul o'tdi, kun ochiq, kassa egasi — R_KAS" \
    "$(grep -cE 'kassa:(handover_pending|commission)' "$TMP/h9b.close")/$(tail -1 "$TMP/h9b.acc")/$(q -c "select status || ':' || \"cashierUid\" from public.cash_days where desk = 'main' and day = '$DAY2'")" \
    "1/accepted/open:R_KAS"
# (9c) bekor qilish va qabul parallel — faqat bittasi; natija holatga mos (qabul — dalolatnoma va yangi kassa egasi; bekor — hech biri)
H9C=$(call_as R_KAS "public.kassa_handover('{\"counted\":$(BAL),\"toUid\":\"R_KAS2\"}'::jsonb)" | HID)
( call_raw R_KAS "public.kassa_handover_cancel('$H9C', 'Poyga: bekor') #>> '{handover,status}'" > "$TMP/h9c.can" ) &
( call_raw R_KAS2 "public.kassa_handover_accept('$H9C') #>> '{handover,status}'" > "$TMP/h9c.acc" ) &
wait
st9c=$(q -c "select status from public.cash_handovers where id = '$H9C'")
if [ "$st9c" = accepted ]; then win9=$(tail -1 "$TMP/h9c.acc"); lose9=$(grep -c 'kassa:handover_state' "$TMP/h9c.can"); ho9=R_KAS2; nc9=1
else win9=$(tail -1 "$TMP/h9c.can"); lose9=$(grep -c 'kassa:handover_state' "$TMP/h9c.acc"); ho9=R_KAS; nc9=0; fi
chk "9c bekor qilish va qabul parallel: faqat bittasi o'tdi, ikkinchisi «holati o'zgargan» deb rad; dalolatnoma va kassa egasi holatga mos" \
    "$win9/$lose9/$(q -c "select count(*) from public.cash_counts where \"handoverId\" = '$H9C'")/$(q -c "select \"cashierUid\" from public.cash_days where desk = 'main' and status = 'open'")" \
    "$st9c/1/$nc9/$ho9"
chk "9d qayta: kutilayotgan smena topshirish qolmadi, deadlock yo'q, raqamlash uzluksiz" \
    "$(q -c "select count(*) from public.cash_handovers where status = 'pending'")/$(cat "$TMP"/h9b.* "$TMP"/h9c.* | grep -ci 'deadlock')/$(q -c "select app.kassa_gap_check('main', extract(year from app.fin_today())::int)")" \
    "0/0/[]"
# ---------- (10) state-2: kunni oynadagi qoldiq bilan yopish va parallel kirimlar ----------
#   Kassa egasi oynani ochib qoldiqni ko'radi va sanab yopadi (expected — ko'rgan qoldiq); shu payt boshqa seanslarda kirimlar o'tmoqda
#   (masalan, qurilma navbati o'zi yuborildi). Avval yopish eski qoldiq bilan farq hisoblab, soxta kamomad / ortiqcha hujjati yozardi.
#   Endi yopish yo o'tadi (ko'rgan qoldiq kassa qulfi ostida hamon to'g'ri — farq 0), yo kassa:stale bilan rad etiladi va oyna yangilangan
#   qoldiq bilan qayta yuboradi. Kun yopilgach qolgan kirimlar «kun yopilgan» deb rad etiladi.
HOLD=$(q -c "select \"cashierUid\" from public.cash_days where desk = 'main' and status = 'open'")
for w in 1 2 3 4; do
  { as_sess R_KAS
    for i in $(seq 1 25); do
      echo "select 'r=' || coalesce(public.kassa_receipt('{\"op\":\"in_bank\",\"amount\":500,\"partyType\":\"bank\",\"partyId\":\"cp_rbank\",\"basis\":\"Poyga cheki\",\"clientRef\":\"$(printf 'race-y%d-%04d' "$w" "$i")\"}'::jsonb) ->> 'no', '?');"
      echo "select pg_sleep(0.01);"
    done
  } > "$TMP/s$w.sql"
done
for w in 1 2 3 4; do ( $PSQL_CMD -X -q -At -d "$DB" < "$TMP/s$w.sql" > "$TMP/s$w.out" 2>&1 ) & done
sleep 0.1
stale10=0; ok10=0; other10=0
for a in $(seq 1 300); do
  seen=$(BAL)
  r=$(call_raw "$HOLD" "public.kassa_day_close('{\"day\":\"$DAY2\",\"counted\":$seen,\"expected\":$seen}'::jsonb) ->> 'diff'")
  if echo "$r" | grep -q 'kassa:stale'; then stale10=$((stale10 + 1))
  elif [ "$(echo "$r" | tail -1)" = "0" ]; then ok10=1; break
  else other10=1; echo "$r" > "$TMP/s.close.err"; break; fi
done
wait
okr10=$(cat "$TMP"/s*.out | grep -c '^r=[0-9]'); rej10=$(cat "$TMP"/s*.out | grep -c 'kassa kuni yopilgan'); dl10=$(cat "$TMP"/s*.out | grep -ci 'deadlock')
echo "     (10: oynadagi qoldiq eskirgani uchun rad etilgan urinishlar: $stale10)"
chk "10a kun oynadagi qoldiq bilan yopildi: har urinish yo o'tdi (farq 0), yo kassa:stale bilan rad etildi — boshqa natija yo'q" "$ok10/$other10" "1/0"
chk "10b soxta farq hujjati yo'q: kun farqi 0, farq hujjati bo'sh; I4: kun oxiri = kun boshi + kirim − chiqim = sanalgan" \
    "$(q -c "select trim_scale(d.diff) || ':' || coalesce(d.\"diffDocId\", '-') || ':' || (d.closing = d.opening + (select coalesce(sum(amount) filter (where form = 'KO1'), 0) - coalesce(sum(amount) filter (where form = 'KO2'), 0) from public.cash_docs c where c.\"dayId\" = d.id and c.status = 'posted'))::text || ':' || (d.counted = d.closing)::text from public.cash_days d where d.desk = 'main' and d.day = '$DAY2'")" \
    "0:-:true:true"
chk "10c har kirim yo o'tdi, yo «kun yopilgan» deb rad etildi; o'tganlari bazadagi bilan bir xil; deadlock yo'q; raqamlash uzluksiz" \
    "$((okr10 + rej10))/$(q -c "select (count(*) = $okr10)::text from public.cash_docs where \"clientRef\" like 'race-y%' and status = 'posted'")/$dl10/$(q -c "select app.kassa_gap_check('main', extract(year from app.fin_today())::int)")" \
    "100/true/0/[]"
# ---------- (14) g11 (live-1b): o'sha qaytarish oynasi kaliti bilan naqdsiz qaytarish va naqd qaytarish so'rovi BIR VAQTDA ----------
#   Direktor «Naqdsiz» yubordi (refund_invoice — posbon yozildi, tranzaksiya hali tugamagan), shu payt o'sha kalit bilan «Naqd» so'rovi
#   keldi: so'rov kalit tekshiruvidan o'tadi (posbon hali ko'rinmaydi), o'quvchi navbatini (L1) kutadi va qulf ostida qayta tekshiradi —
#   rad (kassa:ref_mismatch); naqd so'rov yozilmaydi, qaytarish bitta. Teskarisi: naqd so'rov (navbatni ushlab turibdi), o'sha kalit
#   bilan naqdsiz qaytarish navbatni kutib, so'rovni ko'radi — rad (ref_mismatch, via cash). (Oyna buni qilmaydi — usul birinchi
#   yuborishda qulflanadi; server himoyasi.)
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s_r14','T-R14','Poyga Oquvchi',5,'A','uz','',1,'[]') on conflict (id) do nothing;
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status) values
  ('inv_r14a','T-R14','Poyga Oquvchi','2026-10',300000,300000,'paid'), ('inv_r14b','T-R14','Poyga Oquvchi','2026-11',300000,300000,'paid')
on conflict (id) do nothing;
SQL
RQ14='{"target":"invoice","id":"%s","amount":100000,"reason":"Poyga qaytarish","payee":"Poyga Ota Onaevich","clientRef":"%s"}'
( { as_sess R_DIR; echo "begin;"; echo "select 'A|' || (public.refund_invoice('invoice','inv_r14a',100000,'Poyga qaytarish',false,'','rf_r14a_00001') ->> 'ok');"
    echo "select pg_sleep(2);"; echo "commit;"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/14a.A" 2>&1 ) &
sleep 0.5
call_raw R_DIR "public.kassa_refund_request('$(printf "$RQ14" inv_r14a rf_r14a_00001)'::jsonb) ->> 'ok'" > "$TMP/14a.B"
wait
chk "14a naqdsiz qaytarish (tugamagan) va o'sha kalit bilan naqd so'rov parallel: naqdsiz o'tdi, naqd so'rov qulf ostida rad (kassa:ref_mismatch) — naqd hujjat yo'q, qaytarish bitta (100 000), faktura 200 000" \
    "$(grep -c '^A|true' "$TMP/14a.A")/$(grep -c 'kassa:ref_mismatch' "$TMP/14a.B")/$(q -c "select count(*) from public.cash_docs where \"clientRef\" = 'ref_rf_r14a_00001'")/$(q -c "select count(*) || ':' || coalesce(trim_scale(sum(amount))::text, '-') from public.refunds where \"targetId\" = 'inv_r14a'")/$(q -c "select trim_scale(\"paidAmount\") from public.invoices where id = 'inv_r14a'")" \
    "1/1/0/1:100000/200000"
( { as_sess R_DIR; echo "begin;"; echo "select 'B|' || (public.kassa_refund_request('$(printf "$RQ14" inv_r14b rf_r14b_00001)'::jsonb) ->> 'ok');"
    echo "select pg_sleep(2);"; echo "commit;"; } | $PSQL_CMD -X -q -At -d "$DB" > "$TMP/14b.B" 2>&1 ) &
sleep 0.5
call_as R_DIR "(select r ->> 'reason' || ':' || coalesce(r ->> 'via', '-') from (select public.refund_invoice('invoice','inv_r14b',100000,'Poyga qaytarish',false,'','rf_r14b_00001') r) x)" > "$TMP/14b.A"
wait
chk "14b naqd so'rov (tugamagan) va o'sha kalit bilan naqdsiz qaytarish parallel: so'rov yozildi (tasdiqlangan), naqdsiz navbatni kutib rad (ref_mismatch, via cash) — qaytarish yo'q, faktura 300 000, posbon yo'q; deadlock yo'q" \
    "$(grep -c '^B|true' "$TMP/14b.B")/$(tail -1 "$TMP/14b.A")/$(q -c "select status from public.cash_docs where \"clientRef\" = 'ref_rf_r14b_00001'")/$(q -c "select count(*) from public.refunds where \"targetId\" = 'inv_r14b'")/$(q -c "select trim_scale(\"paidAmount\") from public.invoices where id = 'inv_r14b'")/$(q -c "select count(*) from public.applied_payments where id = 'refund:rf_r14b_00001'")/$(cat "$TMP"/14a.* "$TMP"/14b.* | grep -ci 'deadlock')" \
    "1/ref_mismatch:cash/approved/0/300000/0/0"
# keyingi bo'limlar (13 — kassani yana to'xtatish) pul berilmagan so'rovsiz boshlanadi: 14b so'rovi (va 14a xato bo'lsa — uniki ham) bekor qilinadi
for R14 in $(q -c "select id from public.cash_docs where \"clientRef\" in ('ref_rf_r14a_00001', 'ref_rf_r14b_00001') and status in ('draft', 'approved')"); do
  call_as R_DIR "public.kassa_doc_cancel('$R14', 'Poyga sinovi: tozalash') ->> 'ok'" > /dev/null
done
chk "14c poyga so'rovi bekor qilindi — pul berilmagan so'rov qolmadi" "$(q -c "select count(*) from public.cash_docs where status in ('draft', 'approved')")" "0"
# ---------- (12) g11 (sql-2): bitta fiskal chek — bitta kirim, parallel yozuvchilar ----------
#   Kirim orderi hujjatni kassa qulfidan (L4) oldin yozadi: avval ikkinchi yozuvchi birinchisining hali saqlanmagan hujjatini ko'rmay, L4 ni
#   kutib, o'sha fiskal chek raqami bilan o'tib ketardi. Endi raqam o'tkazishda L4 ostida qayta tekshiriladi: biri o'tadi, ikkinchisi
#   kassa:fiscal_dup bilan rad etiladi — undan hujjat (qoralama ham) va raqam qolmaydi; naqd o'quv to'lovi bilan ham (ikkala tartibda).
#   A — 2 s ochiq turadigan tranzaksiya, B — 0,5 s keyin. Yangi kun: DAY2 + 1 (test soati).
clk(){ q >/dev/null -c "insert into app.fin_clock (id, t) values (1, ('$1')::timestamp at time zone 'Asia/Tashkent') on conflict (id) do update set t = excluded.t"; }
DAY3=$(q -c "select '$DAY2'::date + 1"); DAY4=$(q -c "select '$DAY2'::date + 2"); DAY5=$(q -c "select '$DAY2'::date + 3")
clk "$DAY3 09:00"
rc12(){ echo "public.kassa_receipt('{\"op\":\"in_sale\",\"amount\":$2,\"partyType\":\"other\",\"partyName\":\"Poyga Xaridor\",\"basis\":\"Savdo cheki\",\"fiscalNo\":\"$3\",\"clientRef\":\"$1\"}'::jsonb) ->> 'status'"; }
tu12(){ echo "public.record_manual_payment('$1', 'R-1', $2, 'cash', null, '', '', '', null, '{\"fiscalNo\":\"$3\"}'::jsonb) #>> '{kassa,status}'"; }
( slow_tx R_KAS "$(rc12 race-f12-a 20000 F-R12A)" "$TMP/12a.A" ) &
sleep 0.5
call_raw R_KAS2 "$(rc12 race-f12-b 30000 F-R12A)" > "$TMP/12a.B"
wait
chk "12a ikki kirim orderi bir xil fiskal chek raqami bilan parallel: biri o'tdi, ikkinchisi kassa:fiscal_dup (L4 ostida); undan hujjat qolmadi" \
    "$(grep -c '^A|posted$' "$TMP/12a.A")/$(grep -c 'kassa:fiscal_dup' "$TMP/12a.B")/$(q -c "select count(*) from public.cash_docs where \"fiscalNo\" = 'F-R12A' and status = 'posted'")/$(q -c "select count(*) from public.cash_docs where \"clientRef\" = 'race-f12-b'")" \
    "1/1/1/0"
( slow_tx R_KAS "$(tu12 man_race12_b 50000 F-R12B)" "$TMP/12b.A" ) &
sleep 0.5
call_raw R_KAS2 "$(rc12 race-f12-bb 30000 F-R12B)" > "$TMP/12b.B"
wait
chk "12b naqd o'quv to'lovi (A, qulfni ushlab turadi) va kirim orderi (B) bir xil raqam bilan: to'lov o'tdi, kirim orderi kassa:fiscal_dup; undan hujjat qolmadi" \
    "$(grep -c '^A|posted$' "$TMP/12b.A")/$(grep -c 'kassa:fiscal_dup' "$TMP/12b.B")/$(q -c "select string_agg(op, ',') from public.cash_docs where \"fiscalNo\" = 'F-R12B' and status = 'posted'")/$(q -c "select count(*) from public.cash_docs where \"clientRef\" = 'race-f12-bb'")/$(q -c "select status from public.payments where id = 'man_race12_b'")" \
    "1/1/in_tuition/0/applied"
( slow_tx R_KAS "$(rc12 race-f12-c 20000 F-R12C)" "$TMP/12c.A" ) &
sleep 0.5
call_raw R_KAS2 "$(tu12 man_race12_c 40000 F-R12C)" > "$TMP/12c.B"
wait
chk "12c kirim orderi (A) va naqd o'quv to'lovi (B) bir xil raqam bilan: order o'tdi, to'lov kassa:fiscal_dup — to'lov qatori ham, order ham yozilmadi; deadlock yo'q, raqamlash uzluksiz" \
    "$(grep -c '^A|posted$' "$TMP/12c.A")/$(grep -c 'kassa:fiscal_dup' "$TMP/12c.B")/$(q -c "select count(*) from public.payments where id = 'man_race12_c'")/$(q -c "select count(*) from public.cash_docs where \"clientRef\" = 'pay_man_race12_c'")/$(cat "$TMP"/12?.? | grep -ci 'deadlock')/$(q -c "select app.kassa_gap_check('main', extract(year from app.fin_today())::int)")" \
    "1/1/0/0/0/[]"
# ---------- (13) g11 (sql-1): tayyorlangan qayta ishga tushirish kunining birinchi hujjati va sanani bo'shatish (kassani yana to'xtatish) parallel ----------
#   Avval bu yo'lda kassa qulfi ham, to'xtatish shartlari ham yo'q edi: kun ochilayotgan paytda bo'shatilsa — kassa ochiq kun bilan
#   to'xtatilgan bo'lib qolardi. Endi: kirim avval boshlansa — to'xtatish kassa:busy (kassa ishlaydi, kun ochiq); to'xtatish avval
#   boshlansa — kirim kassa:paused, kun ochilmaydi. Har ssenariydan oldin: kun yopiladi, kassa to'xtatiladi, ertasi kun uchun qayta
#   sanaladi, ertasi kuni ishga tushadigan kun shu kunga qo'yiladi (kun hali ochilmagan).
X3=$(BAL)
S13="$(call_as R_KAS "public.kassa_day_close('{\"day\":\"$DAY3\",\"counted\":$X3}'::jsonb) ->> 'ok'")/$(call_as R_DIR "coalesce(public.fin_org_set('{\"kassaGoLive\":null}') ->> 'kassaGoLive', 'bo''sh')")/$(call_as R_DIR "public.kassa_opening_set('{\"amount\":$X3,\"startDay\":\"$DAY4\"}') ->> 'ok'")"
clk "$DAY4 09:00"
S13="$S13/$(call_as R_DIR "public.fin_org_set('{\"kassaGoLive\":\"$DAY4\"}') ->> 'kassaGoLive'")/$(q -c "select coalesce(\"pausedAt\"::text, 'ishlaydi') || ':' || \"restartDay\" || ':' || (select count(*) from public.cash_days d where d.desk = k.id and d.day = '$DAY4') from public.cash_desks k where k.id = 'main'")"
chk "13 tayyorgarlik: kun yopildi, kassa to'xtatildi, ertasi kun uchun qayta sanaldi; ishga tushadigan kun — o'sha kun (kassa kutmoqda, kun ochilmagan)" "$S13" "true/bo'sh/true/$DAY4/ishlaydi:$DAY4:0"
rb13(){ echo "public.kassa_receipt('{\"op\":\"in_bank\",\"amount\":500,\"partyType\":\"bank\",\"partyId\":\"cp_rbank\",\"basis\":\"Poyga cheki\",\"clientRef\":\"$1\"}'::jsonb) ->> 'status'"; }
( slow_tx R_KAS "$(rb13 race-g13-a)" "$TMP/13a.A" ) &
sleep 0.5
call_raw R_DIR "coalesce(public.fin_org_set('{\"kassaGoLive\":null}') ->> 'kassaGoLive', 'bo''sh')" > "$TMP/13a.B"
wait
chk "13a birinchi hujjat kunni ochmoqda (A) — shu payt sanani bo'shatish (B) kassa:busy (bosh kitob yoqilgan, 2027 dan — navbat kutib kassa:rollback_open_day): kassa ishlaydi, kun ochiq, sana joyida" \
    "$(grep -c '^A|posted$' "$TMP/13a.A")/$(grep -cE 'kassa:(busy|rollback_open_day)' "$TMP/13a.B")/$(q -c "select coalesce(\"pausedAt\"::text, 'ishlaydi') from public.cash_desks where id = 'main'")/$(q -c "select status from public.cash_days where desk = 'main' and day = '$DAY4'")/$(q -c "select \"kassaGoLive\" from public.fin_org where id = 'main'")" \
    "1/1/ishlaydi/open/$DAY4"
X4=$(BAL)
S13B="$(call_as R_KAS "public.kassa_day_close('{\"day\":\"$DAY4\",\"counted\":$X4}'::jsonb) ->> 'ok'")/$(call_as R_DIR "coalesce(public.fin_org_set('{\"kassaGoLive\":null}') ->> 'kassaGoLive', 'bo''sh')")/$(call_as R_DIR "public.kassa_opening_set('{\"amount\":$X4,\"startDay\":\"$DAY5\"}') ->> 'ok'")"
clk "$DAY5 09:00"
S13B="$S13B/$(call_as R_DIR "public.fin_org_set('{\"kassaGoLive\":\"$DAY5\"}') ->> 'kassaGoLive'")"
( slow_tx R_DIR "coalesce(public.fin_org_set('{\"kassaGoLive\":null}') ->> 'kassaGoLive', 'bo''sh')" "$TMP/13b.B" ) &
sleep 0.5
call_raw R_KAS "$(rb13 race-g13-b)" > "$TMP/13b.A"
wait
chk "13b sanani bo'shatish (B) avval — birinchi hujjat (A) kassa:paused: kun ochilmadi, hujjat yozilmadi, kassa to'xtatilgan; deadlock yo'q" \
    "$S13B/$(grep -c "^A|bo'sh" "$TMP/13b.B")/$(grep -c 'kassa:paused' "$TMP/13b.A")/$(q -c "select (\"pausedAt\" is not null)::text from public.cash_desks where id = 'main'")/$(q -c "select count(*) from public.cash_days where desk = 'main' and day = '$DAY5'")/$(q -c "select count(*) from public.cash_docs where \"clientRef\" = 'race-g13-b'")/$(cat "$TMP"/13?.? | grep -ci 'deadlock')" \
    "true/bo'sh/true/$DAY5/1/1/true/0/0/0"
# ---------- (15) F2.1: «Buxgalteriya» xarajatlari reyestri (fin_exp_save / fin_exp_void) ----------
#   (a) o'sha oyna kaliti (clientRef) 8 seansdan — bitta hujjat, qolganlari «takror» (dup), xato yo'q (L0 qulfi);
#   (b) 8 ta turli oyna, o'sha kontragent + hujjat № — takror tekshiruvi navbat ostida (usul + kontragent qulfi): faqat bittasi
#       yoziladi, qolganlari fin:exp_dup;
#   (c) o'sha hujjatni bekor qilish (A, 2 s ushlab turadi) va tuzatish (B) parallel — B kutib, «allaqachon bekor qilingan» deb rad;
#       teskari tartibda (tuzatish avval) — bekor qilish «allaqachon bekor qilingan» (dup); yetim qator yo'q, deadlock yo'q.
D15=$(q -c "select app.fin_today()")
fx15(){ echo "public.fin_exp_save('{\"clientRef\":\"$1\",\"method\":\"bank\",\"date\":\"$D15\",\"counterpartyId\":\"cp_rbank\",\"docNo\":\"$2\",${4:-}\"lines\":[{\"articleId\":\"EX-40\",\"amount\":$3}]}'::jsonb)"; }
for i in $(seq 1 8); do ( call_as R_FM "$(fx15 race-x15-same-0001 R15-A 5000) ->> 'dup'" > "$TMP/15a.$i" ) & done
wait
chk "15a o'sha oyna kaliti 8 seansdan: bitta hujjat (dup=false), 7 takror (dup=true), xato yo'q; «Buxgalteriya»da bitta qator" \
    "$(cat "$TMP"/15a.* | grep -c '^false$')/$(cat "$TMP"/15a.* | grep -c '^true$')/$(cat "$TMP"/15a.* | grep -vc '^\(true\|false\)$')/$(q -c "select count(*) from public.fin_exp_docs where \"clientRef\" = 'race-x15-same-0001'")/$(q -c "select count(*) from public.expenses e join public.fin_exp_docs d on d.id = e.\"expDocId\" where d.\"clientRef\" = 'race-x15-same-0001'")" \
    "1/7/0/1/1"
for i in $(seq 1 8); do ( call_raw R_FM "$(fx15 race-x15-b-000$i R15-B 7000) ->> 'dup'" > "$TMP/15b.$i" ) & done
wait
chk "15b 8 ta turli oyna, o'sha kontragent va № R15-B: bittasi yozildi, 7 tasi fin:exp_dup; bazada bitta hujjat; deadlock yo'q" \
    "$(cat "$TMP"/15b.* | grep -c '^false$')/$(cat "$TMP"/15b.* | grep -c 'fin:exp_dup')/$(q -c "select count(*) from public.fin_exp_docs where \"docNo\" = 'R15-B'")/$(cat "$TMP"/15b.* | grep -ci 'deadlock')" \
    "1/7/1/0"
O15=$(q -c "select id from public.fin_exp_docs where \"docNo\" = 'R15-B'")
( slow_tx R_FM "public.fin_exp_void('$O15', 'Poyga: bekor') ->> 'status'" "$TMP/15c.A" ) &
sleep 0.5
call_raw R_DIR "$(fx15 race-x15-c-0001 R15-B 6000 "\"replaces\":\"$O15\",") ->> 'status'" > "$TMP/15c.B"
wait
chk "15c bekor qilish (A) va tuzatish (B) parallel: bekor qilindi, tuzatish kutib rad (fin:exp_replace); yangi hujjat va yetim qator yo'q" \
    "$(grep -c '^A|void$' "$TMP/15c.A")/$(grep -c 'fin:exp_replace' "$TMP/15c.B")/$(q -c "select status from public.fin_exp_docs where id = '$O15'")/$(q -c "select count(*) from public.fin_exp_docs where \"clientRef\" = 'race-x15-c-0001'")/$(q -c "select count(*) from public.expenses e where e.\"expDocId\" is not null and not exists (select 1 from public.fin_exp_docs d where d.id = e.\"expDocId\" and d.status = 'posted')")" \
    "1/1/void/0/0"
P15=$(q -c "select id from public.fin_exp_docs where \"clientRef\" = 'race-x15-same-0001'")
( slow_tx R_DIR "$(fx15 race-x15-d-0001 R15-A 4000 "\"replaces\":\"$P15\",") ->> 'status'" "$TMP/15d.A" ) &
sleep 0.5
call_raw R_FM "public.fin_exp_void('$P15', 'Poyga: bekor') ->> 'dup'" > "$TMP/15d.B"
wait
chk "15d tuzatish (A) avval, bekor qilish (B) kutadi: tuzatildi (yangi hujjat — o'rnida), bekor qilish «allaqachon bekor» (dup); yetim qator yo'q, deadlock yo'q" \
    "$(grep -c '^A|posted$' "$TMP/15d.A")/$(tail -1 "$TMP/15d.B")/$(q -c "select status || ':' || (\"replacedBy\" is not null) from public.fin_exp_docs where id = '$P15'")/$(q -c "select count(*) from public.expenses e where e.\"expDocId\" is not null and not exists (select 1 from public.fin_exp_docs d where d.id = e.\"expDocId\" and d.status = 'posted')")/$(cat "$TMP"/15?.? | grep -ci 'deadlock')" \
    "1/true/void:true/0/0"
# ---------- (16) F2.2: kontragent kartasi (fin_cp_save) va eski «+ yangi» yo'li (fin_counterparty_save) ----------
#   (a) o'sha tur + nom kaliti + STIR: 4 seans — karta (Moliya menejeri), 4 seans — eski yo'l (kassir): bitta karta, hammasi o'shani
#       qaytaradi (umumiy qulf kaliti), xato yo'q;
#   (b) o'sha STIR, 8 xil nom (karta, dupOk'siz): bittasi yoziladi, 7 tasi fin:cp_stir_dup (STIR qulfi), deadlock yo'q;
#   (c) o'sha kartani o'sha versiya (rev 0) bilan 8 seans o'zgartiradi (har biri boshqa izoh): bittasi o'tadi, 7 tasi fin:cp_changed.
fc16(){ echo "public.fin_cp_save('{\"kind\":\"supplier\",\"name\":\"$1\",\"stir\":\"$2\"}'::jsonb)"; }
for i in 1 2 3 4; do
  ( call_as R_FM "$(fc16 'Poyga  MChJ' 000000901) ->> 'id'" > "$TMP/16a.c$i" ) &
  ( call_as R_KAS "public.fin_counterparty_save(null, 'supplier', 'poyga mchj', '000000901') ->> 'id'" > "$TMP/16a.o$i" ) &
done
wait
chk "16a o'sha kontragent 8 seansdan (karta va eski yo'l): bitta karta, hammasi o'sha id, xato yo'q" \
    "$(cat "$TMP"/16a.* | sort -u | grep -c '^cp_')/$(cat "$TMP"/16a.* | grep -vc '^cp_')/$(q -c "select count(*) from public.fin_counterparties where stir = '000000901'")" \
    "1/0/1"
for i in $(seq 1 8); do ( call_raw R_FM "$(fc16 "Poyga filial $i" 000000902) ->> 'dup'" > "$TMP/16b.$i" ) & done
wait
chk "16b o'sha STIR, 8 xil nom: bittasi yozildi, 7 tasi fin:cp_stir_dup; bazada bitta karta; deadlock yo'q" \
    "$(cat "$TMP"/16b.* | grep -c '^false$')/$(cat "$TMP"/16b.* | grep -c 'fin:cp_stir_dup')/$(q -c "select count(*) from public.fin_counterparties where stir = '000000902'")/$(cat "$TMP"/16b.* | grep -ci 'deadlock')" \
    "1/7/1/0"
C16=$(q -c "select id from public.fin_counterparties where stir = '000000901'")
for i in $(seq 1 8); do
  ( call_raw R_FM "public.fin_cp_save(jsonb_build_object('id', '$C16', 'rev', 0, 'kind', 'supplier', 'name', 'Poyga  MChJ', 'stir', '000000901', 'note', 'poyga $i')) ->> 'rev'" > "$TMP/16c.$i" ) &
done
wait
chk "16c o'sha karta, o'sha versiya, 8 seans: bittasi o'tdi (versiya 1), 7 tasi fin:cp_changed; deadlock yo'q" \
    "$(cat "$TMP"/16c.* | grep -c '^1$')/$(cat "$TMP"/16c.* | grep -c 'fin:cp_changed')/$(q -c "select rev from public.fin_counterparties where id = '$C16'")/$(cat "$TMP"/16?.* | grep -ci 'deadlock')" \
    "1/7/1/0"
# ---------- (17) F2.13: qayta tasnif dalolatnomasi (kassa_fix_request / kassa_fix_decide / kassa_fix_cancel) ----------
#   Alohida sinov kassasi (r17), kechagi YOPILGAN kun va unda uchta o'tkazilgan «Xarajat» KO-2 (urug' — triggerlarsiz; davr qulfi olinadi).
#   (a) o'sha hujjat bo'yicha 8 seans (8 xil oyna kaliti) so'rov yozadi: bittasi yoziladi, 7 tasi kassa:fix_pending (hujjat qatori qulfi);
#   (b) o'sha so'rovni Direktor tasdiqlaydi (4 seans) va so'ragan bekor qiladi (4 seans) parallel: faqat bitta o'tish (tasdiq yoki bekor),
#       qolganlari «takror» yoki kassa:bad_status; tasdiq bo'lsa — raqam 1 va «Buxgalteriya» qatori yangilangan, bekor bo'lsa — raqam yo'q;
#   (c) ikki hujjatning so'rovini Direktor parallel tasdiqlaydi (o'sha kassa): raqamlar ketma-ket, takrorsiz (kassa qulfi + hisoblagich).
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.cash_desks (id, name, "isTest") values ('r17', 'Poyga 17', true) on conflict (id) do nothing;
update public.fin_org set "lockedThrough" = null where id = 'main';
insert into public.cash_days (id, desk, day, status, opening, receipts, payouts, closing, counted, hash, "closedBy", "closedAt", "openedAt")
  values ('cd_r17', 'r17', app.fin_today() - 1, 'closed', 900000, 0, 300000, 600000, 600000, 'h17', 'R_KAS', now(), now());
insert into public.cash_docs (id, desk, form, op, status, year, no, "businessDay", "dayId", amount, "partyType", "partyId", "partyName", basis,
                              "clientRef", "postedAt", "postedBy", "createdAt")
  select 'r17d' || i, 'r17', 'KO2', 'out_expense', 'posted', extract(year from app.fin_today() - 1)::int, i, app.fin_today() - 1, 'cd_r17', 100000,
         'counterparty', 'cp_rsup', 'Poyga Yetkazuvchi', 'Poyga xaridi', 'r17-ref-' || i, now(), 'R_KAS', now()
    from generate_series(1, 3) i;
insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash)
  select 'r17l' || i, 'r17d' || i, 1, '9420', '5010', 100000, 'EX-32', true from generate_series(1, 3) i;
insert into public.expenses (id, date, month, category, amount, note, method, "cashDocId", "articleId", "counterpartyId")
  select 'kx_r17d' || i || '_1', to_char(app.fin_today() - 1, 'YYYY-MM-DD'), to_char(app.fin_today() - 1, 'YYYY-MM'), 'Boshqa', 100000,
         'poyga (KO-2 № ' || i || ')', 'cash', 'r17d' || i, 'EX-32', 'cp_rsup' from generate_series(1, 3) i;
SQL
fr17(){ echo "public.kassa_fix_request(jsonb_build_object('docId', '$1', 'clientRef', '$2', 'reason', 'Poyga: statiya xato', 'lines', '[{\"lineNo\":1,\"articleId\":\"EX-16\"}]'::jsonb))"; }
for i in $(seq 1 8); do ( call_raw R_FM "$(fr17 r17d1 "r17a-ref-$i") ->> 'status'" > "$TMP/17a.$i" ) & done
wait
chk "17a o'sha hujjat, 8 seans: bitta so'rov yozildi, 7 tasi kassa:fix_pending; deadlock yo'q" \
    "$(cat "$TMP"/17a.* | grep -c '^pending$')/$(cat "$TMP"/17a.* | grep -c 'kassa:fix_pending')/$(q -c "select count(*) from public.cash_doc_fixes where \"docId\" = 'r17d1'")/$(cat "$TMP"/17a.* | grep -ci 'deadlock')" \
    "1/7/1/0"
F17=$(q -c "select id from public.cash_doc_fixes where \"docId\" = 'r17d1'")
for i in 1 2 3 4; do
  ( call_raw R_DIR "public.kassa_fix_decide('$F17', true, '') ->> 'status'" > "$TMP/17b.d$i" ) &
  ( call_raw R_FM "public.kassa_fix_cancel('$F17', 'Poyga bekor') ->> 'status'" > "$TMP/17b.c$i" ) &
done
wait
ST17=$(q -c "select status from public.cash_doc_fixes where id = '$F17'")
if [ "$ST17" = "approved" ]; then EXP17="approved/4/0/1/EX-16"; else EXP17="cancelled/0/4/0/EX-32"; fi
chk "17b tasdiq (4) va bekor (4) parallel: bitta o'tish, raqam va «Buxgalteriya» qatori holatga mos; deadlock yo'q ($ST17)" \
    "$ST17/$(cat "$TMP"/17b.d* | grep -c '^approved$')/$(cat "$TMP"/17b.c* | grep -c '^cancelled$')/$(q -c "select coalesce(max(\"lastNo\"), 0) from public.doc_counters where desk = 'r17' and series = 'FIX'")/$(q -c "select \"articleId\" from public.expenses where id = 'kx_r17d1_1'")$(cat "$TMP"/17b.* | grep -ci 'deadlock' | sed 's/^0$//')" \
    "$EXP17"
N17=$(q -c "select coalesce(max(\"lastNo\"), 0) from public.doc_counters where desk = 'r17' and series = 'FIX'")
A17=$(call_as R_FM "$(fr17 r17d2 r17c-ref-2) ->> 'id'"); B17=$(call_as R_FM "$(fr17 r17d3 r17c-ref-3) ->> 'id'")
( call_raw R_DIR "public.kassa_fix_decide('$A17', true, '') ->> 'no'" > "$TMP/17c.a" ) &
( call_raw R_DIR "public.kassa_fix_decide('$B17', true, '') ->> 'no'" > "$TMP/17c.b" ) &
wait
chk "17c ikki hujjat, parallel tasdiq: raqamlar ketma-ket va takrorsiz, hisoblagich mos; deadlock yo'q" \
    "$(cat "$TMP"/17c.a "$TMP"/17c.b | grep -E '^[0-9]+$' | sort -n | paste -sd, -)/$(q -c "select \"lastNo\" from public.doc_counters where desk = 'r17' and series = 'FIX'")/$(cat "$TMP"/17c.* | grep -ci 'deadlock')" \
    "$((N17 + 1)),$((N17 + 2))/$((N17 + 2))/0"
# ---------- (18) F2.6: avans hisoboti (ikki bosqich), ortiqcha sarf (6970) va «Ortiqcha sarfni qoplash» ----------
#   Alohida haqiqiy (sinov emas) kassa r18 — pul shu kassadan beriladi va qabul qilinadi; avans hisoboti doim asosiy kassada (dalolatnoma).
#   Hisobdorlar: r_st18 (a–d), r_st19 (e). Kirituvchi — buxgalter (R_ACC), tasdiqlovchi — Moliya menejeri (R_FM), rad etuvchi — Direktor.
q >/dev/null <<'SQL'
set session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles") values ('R_ACC','ra@x','accountant','active','[]') on conflict (id) do nothing;
insert into public.staff (id, "staffId", name, position) values ('r_st18','IQX-R18','Poyga Hisobdor','Zavxoz'), ('r_st19','IQX-R19','Poyga Hisobdor Ikki','Zavxoz')
  on conflict (id) do nothing;
insert into public.cash_desks (id, name, "isTest") values ('r18', 'Poyga 18', false) on conflict (id) do nothing;
update public.fin_org set "kassaGoLive" = least(coalesce("kassaGoLive", app.fin_today()), app.fin_today()) where id = 'main';
SQL
D18=$(q -c "select app.fin_today()")
chk "18 kassa r18 ishga tushdi (boshlang'ich qoldiq 2 000 000)" "$(call_as R_DIR "public.kassa_opening_set('{\"desk\":\"r18\",\"amount\":2000000,\"startDay\":\"$D18\"}') ->> 'ok'")" "true"
req18(){   # $1 op, $2 xodim, $3 clientRef, $4 summa -> so'rov id (r18 kassasi; 2-ro'yxat va Direktor tasdiqlaydi — avvalgi bo'limlar T1 = 0 qilgan)
  local id
  id=$(call_as R_KAS "public.kassa_payout_request('{\"desk\":\"r18\",\"op\":\"$1\",\"amount\":$4,\"partyType\":\"employee\",\"partyId\":\"staff:$2\",\"basis\":\"Poyga\",\"clientRef\":\"$3\"}'::jsonb) ->> 'id'")
  call_as R_FM "public.kassa_doc_approve('$id') ->> 'status'" >/dev/null
  call_as R_DIR "public.kassa_doc_approve('$id') ->> 'status'" >/dev/null
  echo "$id"
}
rep18(){   # $1 uid, $2 xodim, $3 clientRef, $4 summa -> kassa_adv_report chiqishi (holat yoki xato)
  call_raw "$1" "public.kassa_adv_report(jsonb_build_object('clientRef', '$3', 'partyId', 'staff:$2', 'reportDate', '$D18', 'lines', jsonb_build_array(jsonb_build_object('articleId', 'EX-20', 'amount', $4, 'note', 'Poyga cheki')))) ->> 'status'"
}
open18(){ q -c "select trim_scale(app.kassa_acc_open('staff:$1')) || '/' || trim_scale(app.kassa_acc_due('staff:$1'))"; }
A18=$(req18 out_accountable r_st18 r18-adv-0001 300000)
chk "18 hisobdorga avans berildi (300 000)" "$(call_as R_KAS "public.kassa_doc_pay('$A18') ->> 'status'")/$(open18 r_st18)" "posted/300000/0"
# (a) o'sha hisobdorga 8 seans hisobot kiritadi
for i in $(seq 1 8); do ( rep18 R_ACC r_st18 "r18a-ref-$i" 100000 > "$TMP/18a.$i" ) & done
wait
chk "18a o'sha hisobdor, 8 seans: bitta hisobot (tasdiq kutadi), 7 tasi kassa:adv_pending; deadlock yo'q" \
    "$(cat "$TMP"/18a.* | grep -c '^draft$')/$(cat "$TMP"/18a.* | grep -c 'kassa:adv_pending')/$(q -c "select count(*) from public.cash_docs where op = 'nc_adv_report' and \"partyId\" = 'staff:r_st18'")/$(cat "$TMP"/18a.* | grep -ci 'deadlock')" \
    "1/7/1/0"
R18=$(q -c "select id from public.cash_docs where op = 'nc_adv_report' and \"partyId\" = 'staff:r_st18' and status = 'draft'")
# (b) tasdiq (4) va rad (4) parallel
for i in 1 2 3 4; do
  ( call_raw R_FM "public.kassa_doc_approve('$R18') ->> 'status'" > "$TMP/18b.a$i" ) &
  ( call_raw R_DIR "public.kassa_doc_reject('$R18', 'Poyga rad') ->> 'status'" > "$TMP/18b.r$i" ) &
done
wait
ST18=$(q -c "select status from public.cash_docs where id = '$R18'")
if [ "$ST18" = "posted" ]; then EXP18="posted/4/0/1/200000/0"; else EXP18="rejected/0/4/0/300000/0"; fi
chk "18b tasdiq (4) va rad (4) parallel: bitta o'tish; xarajat va qoldiq holatga mos; deadlock yo'q ($ST18)" \
    "$ST18/$(cat "$TMP"/18b.a* | grep -c '^posted$')/$(cat "$TMP"/18b.r* | grep -c '^rejected$')/$(q -c "select count(*) from public.expenses where \"cashDocId\" = '$R18'")/$(open18 r_st18)$(cat "$TMP"/18b.* | grep -ci 'deadlock' | sed 's/^0$//')" \
    "$EXP18"
# (c) ortiqcha sarfli hisobot tasdig'i va o'sha hisobdordan qaytim parallel
O18=$(q -c "select trim_scale(app.kassa_acc_open('staff:r_st18'))")
R18c=$(call_as R_ACC "public.kassa_adv_report(jsonb_build_object('clientRef', 'r18c-ref-1', 'partyId', 'staff:r_st18', 'reportDate', '$D18', 'lines', jsonb_build_array(jsonb_build_object('articleId', 'EX-16', 'amount', $((O18 + 50000)), 'note', 'Poyga cheki')))) ->> 'id'")
( call_raw R_FM "public.kassa_doc_approve('$R18c') ->> 'status'" > "$TMP/18c.a" ) &
( call_raw R_KAS "public.kassa_receipt('{\"desk\":\"r18\",\"op\":\"in_acc_return\",\"amount\":10000,\"partyType\":\"employee\",\"partyId\":\"staff:r_st18\",\"basis\":\"Poyga qaytimi\",\"clientRef\":\"r18c-ret-1\"}'::jsonb) ->> 'status'" > "$TMP/18c.r" ) &
wait
SC18=$(q -c "select status from public.cash_docs where id = '$R18c'")
if [ "$SC18" = "posted" ]; then EXC18="posted/acc_over/0/50000"; else EXC18="draft/posted/$((O18 - 10000))/0"; fi
chk "18c tasdiq va qaytim parallel: bittasi o'tadi (tasdiqdan keyin qaytim — kassa:acc_over, qaytimdan keyin tasdiq — kassa:adv_stale); qoldiq va qarz mos; deadlock yo'q ($SC18)" \
    "$SC18/$(grep -qx posted "$TMP/18c.r" && echo posted || (grep -q 'kassa:acc_over' "$TMP/18c.r" && echo acc_over || echo '?'))/$(open18 r_st18)$( [ "$SC18" = draft ] && ! grep -q 'kassa:adv_stale' "$TMP/18c.a" && echo ' (tasdiq kassa:adv_stale emas)')$(cat "$TMP"/18c.* | grep -ci 'deadlock' | sed 's/^0$//')" \
    "$EXC18"
if [ "$SC18" = "draft" ]; then   # eskirgan hisobot bekor qilinib, yangi qoldiq bilan qayta kiritiladi (qarz 50 000 bo'lsin)
  call_as R_ACC "public.kassa_doc_cancel('$R18c', 'Qoldiq o''zgardi') ->> 'status'" >/dev/null
  O18=$(q -c "select trim_scale(app.kassa_acc_open('staff:r_st18'))")
  R18c=$(call_as R_ACC "public.kassa_adv_report(jsonb_build_object('clientRef', 'r18c-ref-2', 'partyId', 'staff:r_st18', 'reportDate', '$D18', 'lines', jsonb_build_array(jsonb_build_object('articleId', 'EX-16', 'amount', $((O18 + 50000)), 'note', 'Poyga cheki')))) ->> 'id'")
  call_as R_FM "public.kassa_doc_approve('$R18c') ->> 'status'" >/dev/null
fi
chk "18c' ortiqcha sarfli hisobot o'tkazilgan: qoldiq 0, hisobdorga qarzimiz 50 000" "$(q -c "select status from public.cash_docs where id = '$R18c'")/$(open18 r_st18)" "posted/0/50000"
# (d) qarzdan ko'p «Ortiqcha sarfni qoplash» parallel (4 × 20 000, qarz 50 000)
for i in 1 2 3 4; do echo "$(req18 out_overspend r_st18 "r18d-ref-$i" 20000)" > "$TMP/18d.id$i"; done
for i in 1 2 3 4; do ( call_raw R_KAS "public.kassa_doc_pay('$(cat "$TMP/18d.id$i")') ->> 'status'" > "$TMP/18d.p$i" ) & done
wait
chk "18d to'rtta qoplash (20 000) parallel, qarz 50 000: ikkitasi o'tdi, ikkitasi kassa:due_over; qarz 10 000 (manfiy emas); deadlock yo'q" \
    "$(cat "$TMP"/18d.p* | grep -c '^posted$')/$(cat "$TMP"/18d.p* | grep -c 'kassa:due_over')/$(open18 r_st18)/$(cat "$TMP"/18d.p* | grep -ci 'deadlock')" \
    "2/2/0/10000/0"
# (e) ortiqcha sarfli hisobotni bekor qilish va qoplash orderini berish parallel (boshqa hisobdor)
A19=$(req18 out_accountable r_st19 r19-adv-0001 40000); call_as R_KAS "public.kassa_doc_pay('$A19') ->> 'status'" >/dev/null
R19=$(call_as R_ACC "public.kassa_adv_report(jsonb_build_object('clientRef', 'r19-ref-1', 'partyId', 'staff:r_st19', 'reportDate', '$D18', 'lines', jsonb_build_array(jsonb_build_object('articleId', 'EX-20', 'amount', 70000, 'note', 'Poyga cheki')))) ->> 'id'")
call_as R_FM "public.kassa_doc_approve('$R19') ->> 'status'" >/dev/null
P19=$(req18 out_overspend r_st19 r19-ovr-0001 30000)
chk "18e tayyorgarlik: hisobot o'tkazilgan (qarz 30 000), qoplash orderi tasdiqlangan" "$(q -c "select status from public.cash_docs where id = '$R19'")/$(q -c "select status from public.cash_docs where id = '$P19'")/$(open18 r_st19)" "posted/approved/0/30000"
( call_raw R_FM "public.kassa_adv_report_void('$R19', 'Poyga bekor') ->> 'status'" > "$TMP/18e.v" ) &
( call_raw R_KAS "public.kassa_doc_pay('$P19') ->> 'status'" > "$TMP/18e.p" ) &
wait
SV19=$(q -c "select status from public.cash_docs where id = '$R19'"); SP19=$(q -c "select status from public.cash_docs where id = '$P19'")
if [ "$SV19" = "void" ]; then EXE19="void/approved/due_over/40000/0"; else EXE19="posted/posted/due_used/0/0"; fi
chk "18e bekor qilish va qoplash parallel: bittasi o'tadi (bekordan keyin qoplash — kassa:due_over, qoplashdan keyin bekor — kassa:due_used); qarz manfiy emas; deadlock yo'q ($SV19)" \
    "$SV19/$SP19/$(cat "$TMP"/18e.v "$TMP"/18e.p | grep -o 'kassa:due_[a-z]*' | head -1 | sed 's/kassa://')/$(open18 r_st19)$(cat "$TMP"/18e.* | grep -ci 'deadlock' | sed 's/^0$//')" \
    "$EXE19"
rm -rf "$TMP"
echo "JAMI: $pass/$((pass+fail)) o'tdi"
[ "$fail" = 0 ]
