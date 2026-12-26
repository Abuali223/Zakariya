#!/usr/bin/env bash
# =====================================================================
# restore.sh — zaxiradan TIKLASH: tashqi (shifrlangan) to'plamni ochish, tekshirish, mashq va yangi serverga tiklash. RESTORE.md bilan birga.
#
#   sudo bash restore.sh open  <iqror-set_….tar.age> <yopiq-kalit-fayli> <papka> [--fayllarsiz]
#        to'plamni ochadi, unga kerakli iqror-fayl_… (rasm va fayllar) va iqror-kod_… to'plamlarini SHU PAPKADAN olib qo'shadi va har
#        faylni sha256 bilan tekshiradi. Yetishmasa — nomlarini aytadi. --fayllarsiz: topilganicha davom etadi (baza muhimroq bo'lsa).
#        Yopiq kalit hech qayerga ko'chirilmaydi.
#   sudo bash restore.sh drill [<papka>]
#        MASHQ: zaxirani (berilmasa — /opt/iqror/backups dagi eng yangisi) VAQTINCHALIK bazaga tiklaydi, har jadvaldagi qatorlar sonini
#        nusxadagi bilan (aynan teng bo'lishi shart) va jonli baza bilan (farq — zaxiradan keyingi ish) solishtiradi. Faqat o'zi yaratgan
#        iqror_drill_… bazasini o'chiradi. Jonli bazaga YOZMAYDI.
#   sudo bash restore.sh data  <papka>
#        TIKLASH: YANGI, BO'SH Supabase bazasiga maktab ma'lumoti, hisoblar va fayllarni qo'yadi. Bazada maktab jadvallari bo'lsa — to'xtaydi.
#   sudo bash restore.sh check <papka>      jonli bazadagi qatorlar sonini nusxadagi bilan solishtiradi (hech narsa yozmaydi)
#   Muhit: DB_CONT (supabase-db), STORAGE_VOL (standart — supabase-storage konteyneridan yoki /opt/iqror/supabase/docker/volumes/storage).
#   Chiqish kodi: 0 — hammasi mos; 1 — xato yoki farq.
# =====================================================================
set -euo pipefail
umask 077
export PATH="${PATH:+$PATH:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
DB_CONT="${DB_CONT:-supabase-db}"; ST_CONT="${ST_CONT:-supabase-storage}"
die(){ echo "❌ $1" >&2; exit 1; }
usage(){ sed -n '5,19p' "$0" | sed 's/^# \{0,3\}//'; exit 2; }
q(){ docker exec -i "$DB_CONT" psql -U postgres -d "$1" -X -At -v ON_ERROR_STOP=1 -c "$2"; }
load(){ docker exec -i "$DB_CONT" psql -U postgres -d "$1" -X -q -1 -v ON_ERROR_STOP=1 >/dev/null; }
# «postgres» Supabase'da superuser emas: sxema egaligi va standart huquqlar qatorlari olib tashlanadi (RESTORE.md §5, §6).
f_public(){ sed -e '/^CREATE SCHEMA public;$/d' -e '/^ALTER SCHEMA public OWNER TO /d' -e '/^COMMENT ON SCHEMA public IS /d' -e '/^ALTER DEFAULT PRIVILEGES /d'; }
f_auth(){ sed -e '/^ALTER .* OWNER TO /d' -e '/^ALTER DEFAULT PRIVILEGES /d'; }
rows(){ gzip -dc "$1" | awk '!c && /^COPY .* FROM stdin;$/ {t=$2; gsub(/"/, "", t); n=0; c=1; next} c && /^\\\.$/ {print t "\t" n; c=0; next} c {n++}' | LC_ALL=C sort; }
# $1 = baza, $2 = «jadval<TAB>son» ro'yxati -> «jadval<TAB>nusxada<TAB>bazada» (jadval yo'q — «yo'q»)
compare(){
  local t n h
  { while IFS=$'\t' read -r t n; do h=${t//\'/}
      printf "select '%s' || E'\\\\t' || '%s' || E'\\\\t' || coalesce((case when to_regclass('%s') is null then null else (xpath('/row/c/text()', query_to_xml('select count(*) as c from %s', false, true, '')))[1]::text end), 'yo''q');\n" "$h" "$n" "$h" "$h"
    done < "$2"; } | docker exec -i "$DB_CONT" psql -U postgres -d "$1" -X -At -v ON_ERROR_STOP=1
}
pick(){ # $1 = papka: DB, STAMP, AU, SM, FULL, INC
  D=$(cd "$1" && pwd) || die "papka yo'q: $1"
  DB=$(find "$D" -maxdepth 1 -type f -regextype posix-extended -regex '.*/db_[0-9]{8}_[0-9]{6}\.sql\.gz' -printf '%f\n' | LC_ALL=C sort | tail -n 1); [ -n "$DB" ] || die "$D ichida db_….sql.gz yo'q"
  STAMP=${DB#db_}; STAMP=${STAMP%.sql.gz}; AU="auth_$STAMP.sql.gz"; SM="storage_meta_$STAMP.sql.gz"; INC="storage_inc_$STAMP.tar.gz"
  FULL=$(find "$D" -maxdepth 1 -type f -name 'storage_full_*.tar.gz' -printf '%f\n' | LC_ALL=C sort | awk -v m="storage_full_$STAMP.tar.gz" '$0 <= m' | tail -n 1)
  gzip -dc "$D/$DB" | tail -n 20 | grep -q 'PostgreSQL database dump complete' || die "$DB chala"
}
need_db(){ docker ps --format '{{.Names}}' | grep -qx "$DB_CONT" || die "'$DB_CONT' konteyneri ishlamayapti"; }

cmd_open(){
  local some=0; [ "${4:-}" != --fayllarsiz ] || some=1
  [ $# = 3 ] || [ "$some" = 1 ] || usage
  local set=$1 key=$2 out=$3 f dir miss=0
  command -v age >/dev/null || die "age o'rnatilmagan: sudo apt install -y age"
  [ -f "$set" ] || die "to'plam yo'q: $set"; [ -f "$key" ] || die "kalit fayli yo'q: $key"
  [ ! -e "$out" ] || [ -z "$(ls -A "$out")" ] || die "$out bo'sh emas — yangi papka nomini bering"
  dir=$(dirname "$set"); mkdir -p "$out"; chmod 700 "$out"
  age -d -i "$key" "$set" | tar -C "$out" -xf - || die "ochilmadi: kalit boshqa yoki fayl buzuq"
  ( cd "$out" && sha256sum --quiet -c SHA256SUMS ) || die "nazorat yig'indisi mos emas — bu to'plamdan tiklamang, oldingisini oling"
  for f in "$out"/*.sql.xz; do [ -f "$f" ] || continue; xz -dc "$f" | gzip > "${f%.xz}.gz" || die "ochilmadi: ${f##*/}"; rm -f -- "${f:?}"; done
  # kerakli boshqa to'plamlar
  while read -r f; do [[ $f =~ ^iqror-(fayl|kod)_[0-9_]+\.tar\.age$ ]] || die "TOPLAMLAR.txt noto'g'ri: $f"
    if [ ! -f "$dir/$f" ]; then case "$f" in iqror-kod_*) echo "⚠️ sayt kodi to'plami yo'q: $f — kodni GitHub'dan oling";; *) echo "❌ yetishmaydi: $f"; miss=$((miss + 1));; esac; fi
  done < "$out/TOPLAMLAR.txt"
  [ "$miss" = 0 ] || [ "$some" = 1 ] || die "$miss ta to'plam yetishmaydi — himoyalangan papkadan shu papkaga ($dir) yuklab oling (yoki oxiriga --fayllarsiz qo'shing)"
  mkdir "$out/fayllar"
  while read -r f; do [ -f "$dir/$f" ] || continue
    case "$f" in iqror-fayl_*) age -d -i "$key" "$dir/$f" | tar --xattrs --xattrs-include='user.*' -C "$out/fayllar" -xf - || die "ochilmadi: $f";;
      *) age -d -i "$key" "$dir/$f" | tar -C "$out" -xf - || die "ochilmadi: $f";; esac
  done < "$out/TOPLAMLAR.txt"
  # ro'yxatda yo'q (keyin o'chirilgan) fayllar olib tashlanadi, qolganlari sha256 bilan tekshiriladi
  command -v python3 >/dev/null || die "python3 kerak"
  python3 -I - "$out" "$some" <<'PY' || die "rasm va fayllar to'liq emas"
import hashlib, os, sys
out, some = os.path.realpath(sys.argv[1]), sys.argv[2] == '1'; root = os.path.join(out, 'fayllar')
want = {}
for ln in open(os.path.join(out, 'fayllar.tsv'), encoding='utf-8', errors='surrogateescape'):
    p, size, sha, _ = ln.rstrip('\n').split('\t'); want[p] = sha
extra = bad = 0; seen = set()
for d, _, fs in os.walk(root):
    for n in fs:
        full = os.path.join(d, n); rel = os.path.relpath(full, root)
        if rel not in want: os.unlink(full); extra += 1; continue
        h = hashlib.sha256()
        with open(full, 'rb') as f:
            for b in iter(lambda: f.read(1 << 20), b''): h.update(b)
        if h.hexdigest() != want[rel]: bad += 1; print('   buzuq:', rel)
        else: seen.add(rel)
miss = len(want) - len(seen) - bad
print(f"   rasm va fayllar: {len(seen)} ta mos, yetishmaydi: {miss}, buzuq: {bad}" + (f", keyin o'chirilgani olinmadi: {extra}" if extra else ''))
sys.exit(1 if bad or (miss and not some) else 0)
PY
  echo "✓ to'plam ochildi va tekshirildi: $out"; ( cd "$out" && find . -maxdepth 1 -type f -printf '   %f  %s bayt\n' | LC_ALL=C sort )
}

TMPD=""; DRILL=""; FILES_BAD=0
cleanup(){
  if [ -n "$DRILL" ] && [[ $DRILL =~ ^iqror_drill_[0-9]{14}_[0-9]+$ ]]; then docker exec "$DB_CONT" dropdb -U postgres --if-exists "$DRILL" >/dev/null 2>&1 && echo "   vaqtinchalik baza o'chirildi: $DRILL" || echo "⚠️ vaqtinchalik baza o'chmadi: $DRILL" >&2; fi
  if [ -n "$TMPD" ]; then rm -rf -- "${TMPD:?}"; fi
}
cmd_drill(){
  local dir=${1:-/opt/iqror/backups} t0 bad n
  pick "$dir"; need_db; t0=$(date +%s)
  local free; free=$(( $(df -Pk "$(docker inspect "$DB_CONT" --format '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql/data"}}{{.Source}}{{end}}{{end}}' 2>/dev/null | grep . || echo /)" 2>/dev/null | awk 'NR == 2 {print $4}') / 1024 ))
  [ "$free" -gt 3072 ] || die "diskda joy kam ($free MB) — mashq boshlanmadi"
  TMPD=$(mktemp -d); trap cleanup EXIT; trap 'exit 1' INT TERM
  echo "MASHQ: $DB -> vaqtinchalik baza (jonli bazaga yozilmaydi)"
  DRILL="iqror_drill_$(date +%Y%m%d%H%M%S)_$$"
  [ -z "$(q postgres "select 1 from pg_database where datname = '$DRILL'")" ] || die "baza allaqachon bor: $DRILL"
  docker exec "$DB_CONT" createdb -U postgres "$DRILL"
  q "$DRILL" 'create schema if not exists extensions; create extension if not exists pgcrypto with schema extensions' >/dev/null
  # avval hisoblar (auth): maktab jadvallarining qoidalari auth.uid() ga tayanadi
  if [ -f "$D/$AU" ]; then gzip -dc "$D/$AU" | f_auth | load "$DRILL" || die "hisoblar (auth) tiklanmadi — yuqoridagi xato"; rows "$D/$AU" > "$TMPD/r"
  else echo "⚠️ $AU yo'q — hisoblar tekshirilmadi"; q "$DRILL" "create schema auth; create function auth.uid() returns uuid language sql as 'select null::uuid'; create function auth.jwt() returns jsonb language sql as 'select null::jsonb'; create function auth.role() returns text language sql as 'select null::text'" >/dev/null; : > "$TMPD/r"; fi
  gzip -dc "$D/$DB" | f_public | load "$DRILL" || die "maktab ma'lumoti tiklanmadi — yuqoridagi xato"
  rows "$D/$DB" >> "$TMPD/r"
  compare "$DRILL" "$TMPD/r" > "$TMPD/c"
  bad=$(awk -F'\t' '$2 != $3' "$TMPD/c"); n=$(wc -l < "$TMPD/c")
  [ -z "$bad" ] || { echo "❌ nusxa va tiklangan baza farq qiladi (jadval, nusxada, tiklanganda):"; printf '%s\n' "$bad"; exit 1; }
  [ "$n" -gt 0 ] || die "nusxada jadval topilmadi"
  echo "✓ $n ta jadval, $(awk -F'\t' '{s += $2} END {print s + 0}' "$TMPD/c") qator — nusxadagi bilan aynan teng"
  compare postgres "$TMPD/r" | awk -F'\t' '$2 != $3 {k++; if (k <= 25) print "   " $1 ": nusxada " $2 ", hozir " $3} END {if (k) print "   jonli bazada " k " ta jadval farq qiladi (zaxiradan keyingi ish — odatiy hol)"; else print "✓ jonli baza bilan ham bir xil"}'
  if [ -d "$D/fayllar" ]; then echo "✓ rasm va fayllar: $(find "$D/fayllar" -type f | wc -l) ta (ochishda tekshirilgan)"; FULL=" "; fi
  for f in "$FULL" "$INC"; do if [ -n "$f" ] && [ -f "$D/$f" ]; then tar -tzf "$D/$f" >/dev/null && echo "✓ fayllar arxivi ochiladi: $f"; fi; done
  [ -n "$FULL" ] || echo "⚠️ rasm va fayllar arxivi yo'q"
  echo "✓ MASHQ O'TDI: $STAMP nusxasi, $(( $(date +%s) - t0 )) soniya"
}

vol(){ local v="${STORAGE_VOL:-}"; [ -n "$v" ] || v=$(docker inspect "$ST_CONT" --format '{{range .Mounts}}{{if eq .Destination "/var/lib/storage"}}{{.Source}}{{end}}{{end}}' 2>/dev/null || true); printf '%s' "${v:-/opt/iqror/supabase/docker/volumes/storage}"; }
# Fayl turi (content-type) Supabase Storage'da faylning kengaytirilgan atributida turadi. 2026-12-26 gacha olingan arxivlarda u yo'q —
#   storage.objects yozuvidan qayta qo'yiladi (bor bo'lsa tegilmaydi). Topilmagan va bazadagi hajmdan farqli fayllar soni ham chiqadi.
fix_types(){
  command -v python3 >/dev/null || die "python3 kerak (fayl turlarini tiklash)"
  q postgres "select coalesce(json_agg(json_build_object('p', bucket_id || '/' || name || '/' || version, 'm', metadata->>'mimetype', 'c', metadata->>'cacheControl', 's', metadata->>'size')), '[]') from storage.objects where version is not null" > "$TMPD/obj.json"
  python3 -I - "$1" "$TMPD/obj.json" <<'PY'
import json, os, sys
root, objs = os.path.realpath(sys.argv[1]), json.load(open(sys.argv[2]))
base = next((d for d, sub, _ in os.walk(root) if objs and os.path.isdir(os.path.join(d, objs[0]['p'].split('/')[0])) and d.count(os.sep) - root.count(os.sep) <= 3), root)
fixed = missing = size = 0
for o in objs:
    f = os.path.realpath(os.path.join(base, o['p']))
    if not f.startswith(base + os.sep) or not os.path.isfile(f):
        missing += 1; continue
    if o['s'] and os.path.getsize(f) != int(o['s']): size += 1
    have = os.listxattr(f)
    for k, v in (('user.supabase.content-type', o['m'] or 'application/octet-stream'), ('user.supabase.cache-control', o['c'] or 'no-cache')):
        if k not in have: os.setxattr(f, k, v.encode()); fixed += 1
print(f"   fayllar: {len(objs)} ta yozuv, topilmadi: {missing}, hajmi boshqa: {size}" + (f", turi qayta qo'yildi: {fixed // 2}" if fixed else ""))
sys.exit(1 if missing or size else 0)
PY
}
cmd_data(){
  [ $# = 1 ] || usage
  pick "$1"; need_db
  [ -f "$D/$AU" ] || die "$AU yo'q — hisoblarsiz tiklanmaydi"; [ -f "$D/$SM" ] || die "$SM yo'q"
  [ "$(q postgres "select count(*) from pg_tables where schemaname = 'public'")" = 0 ] || die "bazada jadvallar bor — bu buyruq faqat YANGI, BO'SH bazaga (ishlab turgan bazaning ustiga yozmaydi)"
  [ "$(q postgres 'select count(*) from auth.users')" = 0 ] || die "auth.users bo'sh emas — bu buyruq faqat yangi bazaga"
  [ "$(q postgres "select (to_regclass('storage.objects') is not null and to_regclass('auth.identities') is not null)::text")" = true ] || die "Supabase hali to'liq ko'tarilmagan (auth / storage jadvallari yo'q) — «docker compose ps» hammasi healthy bo'lgach qayta ishga tushiring"
  local V; V=$(vol); [ -d "$V" ] || die "fayllar papkasi yo'q: $V"
  local TREE=0; if [ -d "$D/fayllar" ]; then TREE=1; fi
  { [ -z "$FULL" ] && [ "$TREE" = 0 ]; } || [ -z "$(find "$V" -mindepth 1 -type f -print -quit)" ] || die "fayllar papkasi bo'sh emas: $V"
  TMPD=$(mktemp -d); trap cleanup EXIT; trap 'exit 1' INT TERM
  echo "1/4 Hisoblar"
  DRILL="iqror_drill_$(date +%Y%m%d%H%M%S)_$$"; docker exec "$DB_CONT" createdb -U postgres "$DRILL"
  q "$DRILL" 'create schema if not exists extensions; create extension if not exists pgcrypto with schema extensions' >/dev/null
  gzip -dc "$D/$AU" | f_auth | load "$DRILL" || die "hisoblar nusxasi o'qilmadi"
  docker exec "$DB_CONT" pg_dump -U postgres -d "$DRILL" --data-only --column-inserts --on-conflict-do-nothing --table=auth.users --table=auth.identities | load postgres || die "hisoblar asosiy bazaga o'tmadi (GoTrue versiyasi boshqa bo'lishi mumkin)"
  echo "2/4 Maktab ma'lumoti"
  gzip -dc "$D/$DB" | f_public | load postgres || die "maktab ma'lumoti tiklanmadi (bitta tranzaksiya: hech narsa yozilmagan). Sababini tuzatib, bazani qaytadan bo'sh ko'taring"
  echo "3/4 Fayllar"
  gzip -dc "$D/$SM" | load postgres || die "fayllar ro'yxati tiklanmadi"
  if [ -n "$FULL" ] || [ "$TREE" = 1 ]; then
    docker stop "$ST_CONT" >/dev/null 2>&1 || true
    local X=(--xattrs --xattrs-include='user.*')
    if [ "$TREE" = 1 ]; then tar "${X[@]}" --numeric-owner -C "$D/fayllar" -cf - . | tar "${X[@]}" --numeric-owner -C "$V" --no-overwrite-dir -xpf -
    else tar "${X[@]}" --listed-incremental=/dev/null -xzf "$D/$FULL" -C "$V"; if [ -f "$D/$INC" ]; then tar "${X[@]}" --listed-incremental=/dev/null -xzf "$D/$INC" -C "$V"; fi; fi
    fix_types "$V" || FILES_BAD=1
    docker start "$ST_CONT" >/dev/null 2>&1 || echo "⚠️ $ST_CONT konteynerini qo'lda ishga tushiring"
  else echo "⚠️ rasm va fayllar arxivi yo'q — tiklanmadi"; fi
  echo "4/4 Solishtirish"; check_rows
  [ "$FILES_BAD" = 0 ] || die "baza tiklandi, lekin ayrim fayllar nusxada yo'q yoki hajmi boshqa (yuqoridagi qator)"
}
check_rows(){
  { rows "$D/$DB"; if [ -f "$D/$AU" ]; then rows "$D/$AU" | grep -E '^auth\.(users|identities)	' || true; fi; } > "$TMPD/r"
  compare postgres "$TMPD/r" > "$TMPD/c"
  local bad; bad=$(awk -F'\t' '$2 != $3' "$TMPD/c")
  if [ -n "$bad" ]; then echo "❌ farq bor (jadval, nusxada, bazada):"; printf '%s\n' "$bad"; exit 1; fi
  echo "✓ $(wc -l < "$TMPD/c") ta jadval, $(awk -F'\t' '{s += $2} END {print s + 0}' "$TMPD/c") qator — nusxadagi bilan aynan teng ($STAMP)"
}
cmd_check(){ [ $# = 1 ] || usage; pick "$1"; need_db; TMPD=$(mktemp -d); trap cleanup EXIT; check_rows; }

c="${1:-}"; [ $# -gt 0 ] && shift
case "$c" in open) cmd_open "$@";; drill) cmd_drill "$@";; data) cmd_data "$@";; check) cmd_check "$@";; *) usage;; esac
