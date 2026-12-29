#!/usr/bin/env bash
# =====================================================================
# Kanonik migratsiya zanjirini (run-all.sql'dagi \ir qatorlari TARTIBIDA) BITTA tranzaksiyali SQL
#   oqimi sifatida stdout'ga chiqaradi. Sabab: `docker exec -i ... psql < run-all.sql` ISHLAMAYDI —
#   \ir konteyner ichida yo'l qidiradi (fayllar u yerda yo'q). Shu sabab fayllar shu yerda ulanadi.
#
#   Ishlatish:  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q
#   (deploy.sh va verify-db.sh ham shuni ishlatadi.)
#
#   Xato bo'lsa (ON_ERROR_STOP) — tranzaksiya BEKOR qilinadi, baza O'ZGARMAYDI; chiqishdagi oxirgi
#   "-> fayl.sql" qatori xato qaysi faylda ekanini ko'rsatadi.
#   --no-lock-timeout : lock_timeout qo'ymaslik (vaqtinchalik bazada — verify-db.sh).
# =====================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Zanjirning OXIRGI uch fayli — rls-timing.sql, rls-plpgsql.sql va rls-initplan.sql (shu tartibda) bo'lishi shart:
#   * rls-timing.sql barcha boshqa migratsiyalardan KEYIN: anon cheklovi faqat o'sha paytda MAVJUD jadvallarga qo'yiladi (keyin
#     yaratilgan jadval anon uchun ochiq qolardi), priv_sel / students_sel policy'lariga o'z darvozasini qo'shadi (keyin qayta
#     yaratilsa — umumiy darvoza, vaqt orqali sizish qaytardi) va student_phones / my_sick_notes / my_nurse_visits ning oxirgi
#     ta'rifini beradi (5-mustaqil tekshiruv);
#   * rls-plpgsql RLS yordamchilarining zanjirdagi oxirgi ta'rifini plpgsql'ga o'giradi (undan keyin qayta ta'riflangan yordamchi SQL
#     bo'lib qolib, vaqt orqali sizish qaytardi — 4-mustaqil tekshiruv);
#   * rls-initplan barcha policy'larni o'raydi (tezlik) va 42P17 halqasini sinaydi — undan keyin qo'shilgan migratsiya policy'lari
#     o'ralmay qolardi yoki yangi halqa profil/kartochka saqlashni buzardi.
# --dev : run-all.sql'dagi «--dev \ir fayl.sql» qatorlari ham (o'z o'rnida) qo'shiladi — hali ishga tushirilmagan, ishlab
#   chiqilayotgan migratsiyalar (moliya / «Kassa» moduli 2026-12-14 dan oddiy zanjirda; hozir «--dev» qatori yo'q — bayroq zararsiz). FAQAT lokal sinov bazalari uchun: deploy.sh va verify-db.sh bu
#   bayroqni ishlatmaydi, shuning uchun prod'ga tayyor bo'lmagan sxema chiqmaydi. Tayyor bo'lganda qatordan «--dev » olinadi.
DEV=0; NOLOCK=0
for a in "$@"; do case "$a" in --dev) DEV=1 ;; --no-lock-timeout) NOLOCK=1 ;; esac; done
chain_files(){
  if [ "$DEV" = 1 ]; then grep -oE '^(--dev )?\\ir [A-Za-z0-9._-]+\.sql' "$HERE/run-all.sql" | sed 's/^--dev //' | awk '{print $2}'
  else grep -oE '^\\ir [A-Za-z0-9._-]+\.sql' "$HERE/run-all.sql" | awk '{print $2}'; fi
}
TAIL=$(chain_files | tail -3 | paste -sd' ' -)
[ "$TAIL" = "rls-timing.sql rls-plpgsql.sql rls-initplan.sql" ] || { echo "chain.sh: run-all.sql'dagi OXIRGI uch fayl «rls-timing.sql rls-plpgsql.sql rls-initplan.sql» bo'lishi shart (hozir: ${TAIL:-topilmadi}) — yangi migratsiyani rls-timing.sql dan OLDIN qo'shing" >&2; exit 1; }
[ "$(chain_files | head -1)" = chain-lock.sql ] || { echo "chain.sh: run-all.sql'dagi BIRINCHI fayl chain-lock.sql bo'lishi shart" >&2; exit 1; }
echo "\\set ON_ERROR_STOP on"
# Zanjir belgisi: har bir fayl boshidagi qo'riqchi (\if :{?iqror_chain}) faylni ALOHIDA ishga tushirishni rad etadi.
echo "\\set iqror_chain 1"
# Jonli bazada ilova so'rovlari qulfini uzoq kutib qolmasin — tez xato beradi (qayta urinish mumkin).
[ "$NOLOCK" = 1 ] || echo "set lock_timeout = '20s';"
echo "begin;"
# Migratsiya paytidagi ma'lumot tuzatishlari o'zgarishlar tarixiga (change_log) yozilmasin — faqat shu tranzaksiyada.
echo "set local iqror.migrating = '1';"
# Birinchi fayl — chain-lock.sql: hamma jadval bir martada qulflanadi (autovacuum va ochiq sahifalar bilan o'zaro qulflanish bo'lmasin).
for f in $(chain_files); do
  [ -f "$HERE/$f" ] || { echo "chain.sh: '$f' topilmadi (run-all.sql'da bor, papkada yo'q)" >&2; exit 1; }
  echo "\\echo '-> $f'"
  cat "$HERE/$f"; echo
done
# Sayt qancha kutgani (qulf olingandan commit'gacha) — deploy chiqishida ko'rinadi.
echo "do \$iqror_lock\$ begin if nullif(current_setting('iqror.lock_at', true), '') is not null then raise notice 'qulf: sahifalar % ms kutdi', round(extract(epoch from clock_timestamp() - current_setting('iqror.lock_at')::timestamptz) * 1000); end if; end \$iqror_lock\$;"
echo "commit;"
echo "\\echo 'ZANJIR-YAKUNLANDI'"   # deploy.sh: commit bo'ldi — bundan keyingi qadam xatosi bazani bekor qilmaydi
# Faqat o'qiydigan sekin ogohlantirishlar — commit'dan KEYIN (jadvallar qulfsiz: sayt ularni kutmaydi).
echo "set lock_timeout = 0; set jit = off;"
sed -n '/^-- >>> COMMITDAN KEYIN/,/^-- <<< COMMITDAN KEYIN/p' "$HERE/run-all.sql"
