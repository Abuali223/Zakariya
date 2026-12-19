#!/usr/bin/env bash
# =====================================================================
# test-chain-nosuper.sh — kanonik zanjirni SUPERUSER BO'LMAGAN rol bilan qo'llash sinovi (Supabase'ga yaqin muhit).
#   Sabab: Supabase'da migratsiya roli `postgres` superuser EMAS (NOSUPERUSER, CREATEROLE, CREATEDB, BYPASSRLS) va maxsus
#   (placeholder) parametrga «SET ON PARAMETER» ruxsati yo'q. Shuning uchun funksiya / rol / baza darajasidagi
#   «SET iqror.x = …» bandi («create function … set iqror.x», «alter function … set iqror.x») deployni to'xtatadi:
#     ERROR:  permission denied to set parameter "iqror.…"
#   (2026-11-06 invoice-guards.sql, 2026-12-14 fin-class.sql / fin-guard.sql — sinov stendi). Lokal sinovlar superuser bilan
#   bo'lgani uchun bu ko'rinmagan edi. Bu skript lokal PostgreSQL'da shunday rolni yaratib, zanjirni U BILAN qo'llaydi.
#
#   Muhit (superuser ulanishi bilan bir marta yaratiladi, klaster bo'yicha; mavjud bo'lsa tegilmaydi):
#     * iqror_supa — NOSUPERUSER CREATEROLE CREATEDB BYPASSRLS INHERIT (Supabase'dagi `postgres` kabi); anon, authenticated,
#       service_role (BYPASSRLS), authenticator a'zoligi; supabase_auth_admin / supabase_storage_admin — auth va storage egalari;
#     * sinov bazasi (NSC_DB, faqat fx_* nomi) egasi — iqror_supa; extensions.pgcrypto, auth.users, auth.uid(), storage.* va
#       supabase_realtime nashri — superuser yaratadi (Supabase'da ham shunday);
#     * zanjir oqimi «set session authorization iqror_supa» bilan qo'llanadi — har tekshiruv (GUC, egalik, huquq) superuser
#       bo'lmagan rol nomidan. YAGONA istisno — audit-4.sql dagi event trigger (drop / create event trigger): Supabase'da uni
#       supautils kengaytmasi `postgres` ga ruxsat beradi; lokal PostgreSQL'da bunday kengaytma yo'q, shu sabab faqat shu ikki buyruq
#       superuser nomidan bajariladi (chiqishda «supautils o'rnida» deb sanaladi).
#
#   Rejimlar:
#     bash migration/test-chain-nosuper.sh
#         joriy ishchi nusxa: toza o'rnatish (superuser emas) → 0 xato; ikkinchi marta qo'llash → 0 xato; statik tekshiruv
#         (funksiyalarda iqror.* kabi maxsus parametr bandi yo'q; baza / rol sozlamalari yo'q; event trigger — faqat ma'lum bittasi;
#         public / app funksiyalari va jadvallari egasi — zanjir roli).
#     bash migration/test-chain-nosuper.sh --ref 91557f8 --dev --expect-error 'permission denied to set parameter "iqror\.'
#         boshqa git holatining zanjiri; --expect-error REGEX — zanjir SHU xato bilan to'xtashi kutiladi (eski xatoni qayta ko'rsatish).
#     bash migration/test-chain-nosuper.sh --upgrade-from 91557f8 [--seed fayl.sql]
#         prod yangilash mashqi: avval REF zanjiri («--dev» qatorlarisiz — bugungi prod) superuser bo'lmagan rol bilan, ixtiyoriy urug'
#         (o'sha rol nomidan; masalan sinov/seed.cjs — NSC_DB=sinov_t_* bilan), so'ng JORIY zanjir deploy.sh kabi (bitta tranzaksiya, lock_timeout 20s, psql -q) — ikki marta;
#         oxirida kassa-checks.sql (o'sha rol nomidan) — «!!» qatori bo'lmasligi kerak.
#     --suite fayl.sql  (takrorlanadi) — qurilgan bazada qo'shimcha SQL sinovi (superuser; PASS/FAIL; FAIL yoki ERROR — xato).
#     --dev             — chain.sh ga «--dev» (eski holatlarda «--dev \ir» qatorlari ham).
#     --keep            — bazani o'chirmaslik.
#   Sozlamalar: PSQL_CMD (superuser ulanishi; standart «psql -X»), NSC_DB (standart fx_nosuper; fx_* yoki sinov_t_*),
#     NSC_ROLE (standart iqror_supa). Misol (prod yangilash mashqi, stend urug'i bilan):
#       node sinov/seed.cjs > /tmp/seed.sql && NSC_DB=sinov_t_nsc bash migration/test-chain-nosuper.sh --upgrade-from 91557f8 --seed /tmp/seed.sql
#   FAQAT lokal sinov klasteri: jonli bazaga ulanmaydi. Natija: «PASS …» / «FAIL …», oxirida JAMI; xato bo'lsa chiqish kodi 1.
# =====================================================================
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
PSQL_CMD="${PSQL_CMD:-psql -X}"
DB="${NSC_DB:-fx_nosuper}"
ROLE="${NSC_ROLE:-iqror_supa}"
REF=""; UPFROM=""; SEED=""; DEV=""; KEEP=0; EXPECT=""; SUITES=()
while [ $# -gt 0 ]; do
  case "$1" in
    --ref) REF="$2"; shift 2 ;;
    --upgrade-from) UPFROM="$2"; shift 2 ;;
    --seed) SEED="$2"; shift 2 ;;
    --suite) SUITES+=("$2"); shift 2 ;;
    --expect-error) EXPECT="$2"; shift 2 ;;
    --dev) DEV="--dev"; shift ;;
    --keep) KEEP=1; shift ;;
    *) echo "test-chain-nosuper: noma'lum argument: $1" >&2; exit 2 ;;
  esac
done
[[ "$DB" =~ ^(fx|sinov_t)_[a-z0-9_]+$ ]] || { echo "test-chain-nosuper: NSC_DB fx_* yoki sinov_t_* ko'rinishida bo'lishi kerak (hozir: $DB)" >&2; exit 2; }
[[ "$ROLE" =~ ^[a-z_][a-z0-9_]*$ ]] || { echo "test-chain-nosuper: NSC_ROLE noto'g'ri" >&2; exit 2; }
q(){ $PSQL_CMD -v ON_ERROR_STOP=1 -q -At "$@"; }
pass=0; fail=0
ok(){ pass=$((pass+1)); echo "PASS $1"; }
bad(){ fail=$((fail+1)); echo "FAIL $1"; }
TMPD=$(mktemp -d "${TMPDIR:-/tmp}/iqror-nsc.XXXXXX")
cleanup(){ [ "$KEEP" = 1 ] || q -d postgres -c "drop database if exists $DB" >/dev/null 2>&1 || true; rm -rf "$TMPD"; }
trap cleanup EXIT

# Git holatining migration/ papkasi (REF bo'sh — joriy ishchi nusxa).
mig_dir(){
  local ref="$1" out="$TMPD/ref-$2"
  if [ -z "$ref" ]; then echo "$HERE"; return; fi
  mkdir -p "$out"; git -C "$REPO" archive "$ref" migration | tar -x -C "$out" || { echo "test-chain-nosuper: git holati topilmadi: $ref" >&2; exit 2; }
  echo "$out/migration"
}

# Zanjir oqimi superuser bo'lmagan rol nomidan; faqat event trigger buyruqlari superuser nomidan (supautils o'rnida).
as_role_stream(){
  echo "set session authorization $ROLE;"
  awk -v r="$ROLE" '
    /^[[:space:]]*(drop|create)[[:space:]]+event[[:space:]]+trigger/ { print "reset session authorization;"; ev=1; n++ }
    { print }
    ev && /;[[:space:]]*$/ { print "set session authorization " r ";"; ev=0 }
    END { if (n) print "\\echo nsc-supautils: " n > "/dev/stderr" }'
}

# 1) Klaster rollari (Supabase'ga yaqin) — superuser
q -d postgres >/dev/null 2>&1 <<SQL || { echo "test-chain-nosuper: rollarni yaratib bo'lmadi (PSQL_CMD superuser bo'lishi kerak)" >&2; exit 2; }
do \$r\$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin noinherit bypassrls; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then create role supabase_auth_admin nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = 'supabase_storage_admin') then create role supabase_storage_admin nologin noinherit; end if;
  if not exists (select 1 from pg_roles where rolname = '$ROLE') then
    create role $ROLE nologin nosuperuser createrole createdb bypassrls inherit;
  end if;
end \$r\$;
alter role $ROLE nosuperuser createrole createdb bypassrls inherit;
grant anon, authenticated, service_role to authenticator;
grant anon, authenticated, service_role, supabase_auth_admin, supabase_storage_admin to $ROLE;
SQL
[ "$(q -d postgres -c "select rolsuper::text from pg_roles where rolname = '$ROLE'")" = "false" ] && ok "0 zanjir roli $ROLE superuser emas" || bad "0 zanjir roli $ROLE superuser"

new_db(){
  q -d postgres -c "set client_min_messages to warning" -c "drop database if exists $DB" \
    -c "create database $DB owner $ROLE encoding 'UTF8' template template0 lc_collate 'C' lc_ctype 'C'" >/dev/null || exit 2
  q -d "$DB" >/dev/null <<SQL || exit 2
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
grant usage on schema extensions to public;
create schema if not exists auth authorization supabase_auth_admin;
create table if not exists auth.users (id uuid primary key default gen_random_uuid(), email text, phone text, raw_user_meta_data jsonb, created_at timestamptz default now());
alter table auth.users owner to supabase_auth_admin;
create or replace function auth.uid() returns uuid language sql stable as \$\$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid \$\$;
alter function auth.uid() owner to supabase_auth_admin;
grant usage on schema auth to $ROLE, anon, authenticated, service_role;
grant select on auth.users to $ROLE;
grant execute on function auth.uid() to public;
create schema if not exists storage authorization supabase_storage_admin;
create table if not exists storage.buckets (id text primary key, name text, public boolean);
create table if not exists storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text, owner uuid, metadata jsonb, created_at timestamptz default now());
alter table storage.buckets owner to supabase_storage_admin;
alter table storage.objects owner to supabase_storage_admin;
alter table storage.objects enable row level security;
grant usage on schema storage to $ROLE, anon, authenticated, service_role;
grant all on storage.buckets, storage.objects to $ROLE;
set client_min_messages to error;
create publication supabase_realtime;
SQL
}

# apply DIR LOG [chain.sh argumentlari…] — zanjirni rol nomidan qo'llaydi; 0 — muvaffaqiyat
apply_chain(){
  local dir="$1" log="$2"; shift 2
  bash "$dir/chain.sh" "$@" > "$TMPD/stream.sql" || return 3
  as_role_stream < "$TMPD/stream.sql" 2>"$TMPD/awk.err" | $PSQL_CMD -q -d "$DB" > "$log" 2>&1
  local rc=$?
  cat "$TMPD/awk.err" >> "$log"
  if [ $rc -ne 0 ] || grep -q 'ERROR' "$log"; then return 1; fi
  return 0
}
last_file(){ grep -E '^-> ' "$1" | tail -1 | sed 's/^-> //'; }
first_err(){ grep -m1 'ERROR' "$1"; }
errs(){ grep -c 'ERROR' "$1"; }

static_checks(){
  local x
  x=$(q -d "$DB" -c "select string_agg(p.oid::regprocedure::text || ' [' || c || ']', ', ') from pg_proc p cross join lateral unnest(p.proconfig) c
                       where split_part(c, '=', 1) like '%.%'")
  [ -z "$x" ] && ok "S1 funksiyalarda maxsus (placeholder) parametr bandi yo'q (SET iqror.x — Supabase'da ruxsat yo'q)" || bad "S1 funksiyada maxsus parametr bandi: $x"
  x=$(q -d "$DB" -c "select count(*) from pg_db_role_setting s where s.setdatabase in (0, (select oid from pg_database where datname = current_database()))")
  [ "$x" = "0" ] && ok "S2 baza / rol darajasidagi sozlama (ALTER DATABASE / ROLE … SET) yo'q" || bad "S2 baza / rol sozlamalari: $x ta"
  x=$(q -d "$DB" -c "select coalesce(string_agg(evtname, ',' order by evtname), '-') from pg_event_trigger")
  [ "$x" = "trg_revoke_view_dml" ] && ok "S3 event trigger — faqat trg_revoke_view_dml (audit-4.sql; Supabase'da supautils ruxsat beradi)" || bad "S3 event triggerlar: $x"
  x=$(q -d "$DB" -c "select coalesce(string_agg(p.oid::regprocedure::text || '=' || pg_get_userbyid(p.proowner), ', '), '') from pg_proc p
                       where p.pronamespace in ('public'::regnamespace, 'app'::regnamespace) and pg_get_userbyid(p.proowner) <> '$ROLE'")
  [ -z "$x" ] && ok "S4 public / app funksiyalari egasi — zanjir roli ($ROLE)" || bad "S4 boshqa egali funksiyalar: $x"
  x=$(q -d "$DB" -c "select coalesce(string_agg(c.oid::regclass::text || '=' || pg_get_userbyid(c.relowner), ', '), '') from pg_class c
                       where c.relnamespace in ('public'::regnamespace, 'app'::regnamespace) and c.relkind in ('r', 'v', 'm', 'p') and pg_get_userbyid(c.relowner) <> '$ROLE'")
  [ -z "$x" ] && ok "S5 public / app jadvallari va ko'rinishlari egasi — zanjir roli" || bad "S5 boshqa egali jadvallar: $x"
  x=$(q -d "$DB" -c "select coalesce(string_agg(p.oid::regprocedure::text, ', '), '') from pg_proc p
                       where p.pronamespace in ('public'::regnamespace, 'app'::regnamespace) and p.prosecdef
                         and pg_get_userbyid(p.proowner) in ('anon', 'authenticated', 'service_role', 'authenticator')")
  [ -z "$x" ] && ok "S6 mijoz rollari (anon / authenticated / service_role) egasi bo'lgan SECURITY DEFINER funksiya yo'q" || bad "S6 mijoz egali definer: $x"
}

run_suites(){
  local f out
  for f in "${SUITES[@]+"${SUITES[@]}"}"; do
    out=$($PSQL_CMD -d "$DB" -f "$f" 2>&1)
    local np nf ne
    np=$(grep -c '^PASS' <<< "$out"); nf=$(grep -c '^FAIL' <<< "$out"); ne=$(grep -c 'ERROR' <<< "$out")
    if [ "$nf" = 0 ] && [ "$ne" = 0 ] && [ "$np" -gt 0 ]; then ok "T $(basename "$f") — $np PASS (superuser bo'lmagan rol qurgan bazada)"
    else bad "T $(basename "$f") — PASS $np, FAIL $nf, ERROR $ne"; grep -E '^FAIL|ERROR' <<< "$out" | head -5; fi
  done
}

CUR=$(mig_dir "$REF" cur)
if [ -n "$UPFROM" ]; then
  # ---------- prod yangilash mashqi ----------
  BASE=$(mig_dir "$UPFROM" base)
  new_db
  if apply_chain "$BASE" "$TMPD/base.log" --no-lock-timeout; then ok "U1 asos ($UPFROM, «--dev» qatorlarisiz — bugungi prod) superuser bo'lmagan rol bilan qurildi ($(grep -c '^-> ' "$TMPD/base.log") fayl)"
  else bad "U1 asos qurilmadi: $(last_file "$TMPD/base.log") — $(first_err "$TMPD/base.log")"; fi
  # 2026-12-15 dan (reliz 58 deploy'i) prod'da moliya moduli yashirin o'rnatilgan — asos ikki xil bo'lishi mumkin; ikkalasi ham to'g'ri.
  if [ "$(q -d "$DB" -c "select to_regprocedure('app.kassa_version()') is null")" = "t" ]; then ok "U2 asosda moliya moduli yo'q (app.kassa_version yo'q)"
  else ok "U2 asosda moliya moduli bor — yashirin o'rnatilgan prod (reliz $(q -d "$DB" -c "select app.kassa_version()"))"; fi
  if [ -n "$SEED" ]; then
    if { echo "set session authorization $ROLE;"; cat "$SEED"; } | $PSQL_CMD -v ON_ERROR_STOP=1 -q -d "$DB" > "$TMPD/seed.log" 2>&1 && ! grep -q ERROR "$TMPD/seed.log"; then
      ok "U3 urug' yuklandi ($ROLE nomidan; $(basename "$SEED"): $(q -d "$DB" -c "select count(*) || ' o''quvchi, ' || (select count(*) from public.invoices) || ' faktura, ' || (select count(*) from public.payments) || ' to''lov' from public.students"))"
    else bad "U3 urug' yuklanmadi: $(first_err "$TMPD/seed.log")"; fi
  fi
  for i in 1 2; do
    if apply_chain "$CUR" "$TMPD/up$i.log" $DEV; then ok "U4.$i yangi zanjir deploy.sh kabi (bitta tranzaksiya, lock_timeout 20s) — $(grep -c '^-> ' "$TMPD/up$i.log") fayl, 0 xato"
    else bad "U4.$i yangi zanjir qo'llanmadi: $(last_file "$TMPD/up$i.log") — $(first_err "$TMPD/up$i.log")"; fi
  done
  # U6: yashirin holat yangilashdan keyin ham saqlanadi — zanjir kassaGoLive'ga tegmaydi, asosiy kassada hujjat paydo bo'lmaydi.
  u6=$(q -d "$DB" -c "select coalesce((select \"kassaGoLive\"::text from public.fin_org where id = 'main'), 'bo''sh') || '|' ||
         (select count(*) from public.cash_docs c join public.cash_desks k on k.id = c.desk where not k.\"isTest\")")
  [ "$u6" = "bo'sh|0" ] && ok "U6 yashirin holat saqlandi: kassaGoLive bo'sh, asosiy kassada hujjat yo'q" || bad "U6 yashirin holat buzildi: $u6"
  { echo "set session authorization $ROLE;"; cat "$HERE/kassa-checks.sql"; } | $PSQL_CMD -d "$DB" -P pager=off > "$TMPD/kc.log" 2>&1
  nbad=$(grep -c '^!!' "$TMPD/kc.log")
  if [ "$nbad" = 0 ] && grep -q 'muammo topilmadi' "$TMPD/kc.log"; then ok "U5 kassa-checks.sql ($ROLE nomidan): «!!» qatori yo'q — $(grep -E 'Kassa tekshiruvi' "$TMPD/kc.log" | tail -1)"
  else bad "U5 kassa-checks.sql: $nbad ta «!!» qatori"; grep -E '^!!|ERROR|^==' "$TMPD/kc.log" | grep -B1 -E '^!!|ERROR' | head -20; fi
  static_checks
  run_suites
else
  # ---------- toza o'rnatish ----------
  new_db
  if [ -n "$EXPECT" ]; then
    if apply_chain "$CUR" "$TMPD/c1.log" $DEV --no-lock-timeout; then bad "E1 zanjir xatosiz qo'llandi — kutilgan xato ($EXPECT) chiqmadi"
    elif grep -qE "$EXPECT" "$TMPD/c1.log"; then ok "E1 zanjir kutilgan xato bilan to'xtadi: $(last_file "$TMPD/c1.log") — $(first_err "$TMPD/c1.log")"
    else bad "E1 boshqa xato: $(last_file "$TMPD/c1.log") — $(first_err "$TMPD/c1.log")"; fi
    [ "$(q -d "$DB" -c "select count(*) from pg_namespace where nspname = 'app'")" = "0" ] && ok "E2 tranzaksiya bekor — baza o'zgarmadi (app sxemasi yo'q)" || bad "E2 baza o'zgarib qolgan"
  else
    for i in 1 2; do
      if apply_chain "$CUR" "$TMPD/c$i.log" $DEV --no-lock-timeout; then ok "C$i zanjir superuser bo'lmagan rol bilan qo'llandi — $(grep -c '^-> ' "$TMPD/c$i.log") fayl, 0 xato ($(grep -o 'nsc-supautils: [0-9]*' "$TMPD/c$i.log" | sed 's/nsc-supautils: //') event trigger buyrug'i supautils o'rnida)"
      else bad "C$i zanjir qo'llanmadi ($(errs "$TMPD/c$i.log") xato): $(last_file "$TMPD/c$i.log") — $(first_err "$TMPD/c$i.log")"; fi
    done
    static_checks
    run_suites
  fi
fi
echo "JAMI: PASS $pass, FAIL $fail"
[ "$fail" = 0 ]
