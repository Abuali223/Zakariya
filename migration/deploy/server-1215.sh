#!/usr/bin/env bash
# =====================================================================
# server-1215.sh — audit 2026-12-15 (moliya relizi 58) deploy'idan KEYINGI server qadamlari, AVTOMATIK va XAVFSIZ:
#   1) auth-server config.json → "auth": {"gotrueUrl": "http://127.0.0.1:8000"} — telefon+parol tekshiruvi Kong'ga to'g'ridan-to'g'ri
#      (nginx'siz), mijoz IP'si X-Forwarded-For bilan uzatiladi; iqror-auth qayta ishga tushadi;
#   2) nginx: GoTrue (/auth/v1/token, signup/recover/otp/magiclink/resend/verify) uchun IP bo'yicha so'rov chegarasi — API sayt
#      fayliga (nginx.conf.example: 0b bo'limi va ikki «location»; server-1215-nginx.py);
#   3) Supabase GoTrue: GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For (docker-compose.override.yml; bor bo'lsa — mavjudiga bitta qator,
#      «docker compose config» bilan tekshirib; server-1215-compose.py) — faqat auth konteyneri qayta yaratiladi. FAQAT 1-qadam amalda bo'lsa (aks holda GoTrue barcha telefon-loginlarni bitta server IP'si deb cheklardi);
#   4) begona telefon yozilgan users qatorlarini TOPISH (faqat o'qiydi; tozalash — Direktor qarori bilan, qo'lda);
#   5) Node: 22 dan eski bo'lsa — 24 LTS ga yangilaydi (node-upgrade.sh: NodeSource, eski paket zaxirasi, xizmatlar tekshiruvi,
#      xato bo'lsa — qaytarish); xizmatlar holati.
#   Har qadam: avval tekshiradi → o'zgartirishdan oldin ZAXIRA → keyin tekshiradi; xato bo'lsa — o'sha qadam ORQAGA qaytariladi
#   (boshqa qadamlarga ta'sir qilmaydi). Qayta ishga tushirish xavfsiz: bajarilgan qadam «allaqachon» deb o'tkaziladi.
#   Maxfiy qiymatlar ekranga chiqmaydi: config.json'dan faqat kerakli maydonlar o'qiladi; anon kalit — 0600 vaqtinchalik faylda.
#
#   Ishlatish (deploy'dan KEYIN, sudo'SIZ — kerakli joyda o'zi sudo so'raydi):
#     bash ~/iqror-repo/migration/deploy/server-1215.sh --check   # faqat tekshiradi (hech narsa o'zgarmaydi)
#     bash ~/iqror-repo/migration/deploy/server-1215.sh           # tekshiradi, rejani ko'rsatadi, «ha» deyilsa bajaradi
#     bash ~/iqror-repo/migration/deploy/server-1215.sh --yes     # tasdiqsiz bajaradi
#   Muhit: DB_CONT (standart supabase-db), AUTH_CONT (supabase-auth), KONG_URL (http://127.0.0.1:8000), AUTH_UNIT (iqror-auth),
#   NGX_ETC (/etc/nginx), NODE_BIN (/usr/bin/node).
# =====================================================================
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE=apply; YES=0
for a in "$@"; do case "$a" in --check) MODE=check;; --yes|-y) YES=1;; -h|--help) sed -n '3,/^# ====/p' "$0" | sed '$d'; exit 0;; *) echo "Noma'lum parametr: $a (--check | --yes)"; exit 2;; esac; done
DB_CONT="${DB_CONT:-supabase-db}"; AUTH_CONT="${AUTH_CONT:-supabase-auth}"; KONG_URL="${KONG_URL:-http://127.0.0.1:8000}"; AUTH_UNIT="${AUTH_UNIT:-iqror-auth}"
NGX_ETC="${NGX_ETC:-/etc/nginx}"; NGX_C=(); [ "$NGX_ETC" = /etc/nginx ] || NGX_C=(-c "$NGX_ETC/nginx.conf")
TS="$(date +%Y%m%d-%H%M%S)"
OK=(); WARN=(); FAIL=()
ok(){ echo "   ✅ $*"; OK+=("$*"); }
warn(){ echo "   ⚠️  $*"; WARN+=("$*"); }
fail(){ echo "   ❌ $*"; FAIL+=("$*"); }
# HTTP javob kodi (000 — ulanib bo'lmadi):  http URL [METOD] [VAQT_S] [SARLAVHA_FAYLI]
http(){ local c; c=$(curl -s -o /dev/null -w '%{http_code}' --max-time "${3:-8}" ${2:+-X "$2"} ${4:+-H "@$4"} "$1" 2>/dev/null); echo "${c:-000}"; }
# gotrueUrl shu serverning o'zidagi Kong'gami (nginx'siz — mijoz IP'si X-Forwarded-For'da saqlanadi)
is_direct(){ printf '%s' "$1" | grep -qE '^https?://(127\.0\.0\.1|localhost|\[::1\])(:[0-9]+)?/?$'; }

if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  echo "❌ sudo'SIZ ishga tushiring: bash $0  (kerakli joyda o'zi sudo so'raydi)"; exit 1
fi
command -v python3 >/dev/null || { echo "❌ python3 topilmadi"; exit 1; }
command -v curl >/dev/null || { echo "❌ curl topilmadi"; exit 1; }
for f in server-1215-nginx.py server-1215-compose.py node-upgrade.sh; do [ -f "$HERE/$f" ] || { echo "❌ $HERE/$f topilmadi (repo to'liq yangilanganmi? avval: bash ~/iqror-repo/deploy.sh)"; exit 1; }; done
echo "==> sudo huquqi (nginx, systemd, docker uchun)..."; sudo -v || { echo "❌ sudo kerak"; exit 1; }
TMPW=$(mktemp -d); chmod 700 "$TMPW"
cleanup(){ rm -f "$TMPW"/* 2>/dev/null; rmdir "$TMPW" 2>/dev/null; }
trap cleanup EXIT
HDR="$TMPW/apikey.hdr"; : > "$HDR"; chmod 600 "$HDR"

# ---------- 0) Deploy qilinganmi (moliya relizi 58 yoki yangiroq) ----------
#   Reliz 58 dan keyingi har reliz ham (masalan 59) — skript qadamlari keyingi relizlarda ham kerak bo'lishi mumkin (avval faqat aynan
#   58 qabul qilinardi: 59 deploy qilingach skript «kerak: 58» deb to'xtardi).
echo "==> 0/5 Deploy holati"
if ! sudo docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "$DB_CONT"; then echo "❌ Baza konteyneri «$DB_CONT» ishlamayapti (DB_CONT=… bilan bering)"; exit 1; fi
VER=$(sudo docker exec "$DB_CONT" psql -U postgres -d postgres -XAtc "select app.kassa_version()" 2>/dev/null | tr -d '[:space:]')
case "$VER" in ''|*[!0-9]*) VER_OK=0;; *) if [ "$VER" -ge 58 ]; then VER_OK=1; else VER_OK=0; fi;; esac
if [ "$VER_OK" != 1 ]; then
  echo "❌ Bazadagi moliya relizi: ${VER:-noma‘lum} (kerak: 58 yoki yangiroq). Avval deploy:  bash ~/iqror-repo/deploy.sh  — so'ng shu skriptni qayta ishga tushiring."
  exit 1
fi
ok "baza relizi $VER (deploy qilingan)"

# ---------- Rejani yig'ish (faqat o'qish) ----------
# auth config.json: iqror-auth unit'ining ishchi papkasi (deploy.sh bilan bir xil qoida) + auth/config.json
AUTH_WD=""; CFG=""
if systemctl cat "$AUTH_UNIT" >/dev/null 2>&1; then
  AUTH_WD=$(systemctl show -p WorkingDirectory --value "$AUTH_UNIT" 2>/dev/null | sed 's/^[-!@+:]*//')
  [ "$AUTH_WD" = "~" ] && AUTH_WD=$(getent passwd "$(systemctl show -p User --value "$AUTH_UNIT")" | cut -d: -f6)
  [ -n "$AUTH_WD" ] || AUTH_WD=/opt/iqror
  for c in "$AUTH_WD/auth/config.json" "$AUTH_WD/config.json"; do sudo test -f "$c" && { CFG="$c"; break; }; done
fi
cfg_get(){ # config.json'dan BITTA maydon (yo'l: auth.gotrueUrl, supabaseUrl, authPort, auth.phoneEmailDomain, anonKey)
  sudo python3 - "$CFG" "$1" <<'PY'
import json, sys
c = json.load(open(sys.argv[1], encoding='utf-8'))
for k in sys.argv[2].split('.'):
    c = c.get(k) if isinstance(c, dict) else None
print('' if c is None else c)
PY
}
GOTRUE_NOW=""; SUPA_URL=""; AUTH_PORT=8792; PHONE_DOM=""
if [ -n "$CFG" ]; then
  GOTRUE_NOW=$(cfg_get auth.gotrueUrl 2>/dev/null); SUPA_URL=$(cfg_get supabaseUrl 2>/dev/null)
  AUTH_PORT=$(cfg_get authPort 2>/dev/null); AUTH_PORT=${AUTH_PORT:-8792}; PHONE_DOM=$(cfg_get auth.phoneEmailDomain 2>/dev/null)
  # anon (ommaviy) kalit — sarlavha faylida: Kong key-auth'dan o'tib GoTrue'ning o'zi javob beradi (200)
  printf 'apikey: %s\n' "$(cfg_get anonKey 2>/dev/null)" > "$HDR"
fi
API_HOST=$(printf '%s' "$SUPA_URL" | sed -E 's#^[a-zA-Z]+://##; s#[/:].*$##' | tr 'A-Z' 'a-z')
kong_ok(){ local k i n="${1:-1}"; for i in $(seq 1 "$n"); do k=$(http "$KONG_URL/auth/v1/health" "" 4 "$HDR"); [ "$k" = 200 ] && return 0; [ "$i" -lt "$n" ] && sleep 1; done; return 1; }
KONG_CODE=$(http "$KONG_URL/auth/v1/health" "" 4 "$HDR")

echo
echo "==> Reja (har qadam o'zgartirishdan oldin yana tekshiriladi)"
echo "   1) auth-server gotrueUrl: hozir «${GOTRUE_NOW:-yo‘q}» → «$KONG_URL» (Kong javobi: $KONG_CODE; config: ${CFG:-topilmadi})"
echo "   2) nginx: API «${API_HOST:-noma‘lum}» — GoTrue so'rov chegarasi (zaxira, nginx -t, javoblar oldin/keyin solishtiriladi)"
echo "   3) GoTrue «$AUTH_CONT»: GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For (faqat 1-qadam amalda bo'lsa; konteyner ~10–30 s qayta yaratiladi)"
echo "   4) begona telefon qatorlari — faqat tekshiruv"
echo "   5) Node: 22 dan eski bo'lsa → 24 LTS (node-upgrade.sh; xizmatlar qayta ishga tushadi, xato bo'lsa — qaytariladi); xizmatlar holati"
if [ "$MODE" = apply ] && [ "$YES" != 1 ]; then
  read -r -p "Bajarilsinmi? (ha/yo'q): " ans; case "$ans" in ha|Ha|HA|h|y|yes) ;; *) echo "To'xtatildi — hech narsa o'zgarmadi."; exit 0;; esac
fi

# ---------- 1) auth.gotrueUrl ----------
echo; echo "==> 1/5 auth-server: gotrueUrl"
GOTRUE_EFF="$GOTRUE_NOW"
if [ -z "$CFG" ]; then warn "iqror-auth xizmati yoki uning config.json topilmadi — o'tkazildi (qo'lda: auth/DEPLOY.md)"
elif is_direct "$GOTRUE_NOW"; then ok "gotrueUrl allaqachon «$GOTRUE_NOW» (Kong, nginx'siz)"
elif [ -n "$GOTRUE_NOW" ]; then warn "gotrueUrl boshqa qiymatda («$GOTRUE_NOW») — tegilmadi (tavsiya: $KONG_URL; auth/DEPLOY.md)"
elif [ "$KONG_CODE" != 200 ]; then warn "Kong orqali GoTrue ($KONG_URL) javob bermadi ($KONG_CODE) — gotrueUrl qo'yilmadi (nginx qadamida server IP'si istisnoga yoziladi)"
elif [ "$MODE" = check ]; then echo "   (tekshiruv) qo'yiladi: $KONG_URL va $AUTH_UNIT qayta ishga tushadi"; GOTRUE_EFF="$KONG_URL"
else
  BAK="$CFG.bak-1215-$TS"
  if ! sudo cp -p "$CFG" "$BAK"; then fail "config.json zaxirasi olinmadi — o'zgarmadi"
  elif ! sudo python3 - "$CFG" "$KONG_URL" <<'PY'
import json, sys
p, url = sys.argv[1], sys.argv[2]
c = json.load(open(p, encoding='utf-8'))
c.setdefault('auth', {})['gotrueUrl'] = url
s = json.dumps(c, ensure_ascii=False, indent=2) + '\n'
json.loads(s)
open(p, 'w', encoding='utf-8').write(s)   # o'sha fayl (egasi va ruxsati saqlanadi)
PY
  then sudo cp -p "$BAK" "$CFG"; fail "config.json yozilmadi — zaxiradan qaytarildi"
  else
    sudo systemctl restart "$AUTH_UNIT"; h=""
    for i in $(seq 1 15); do sleep 1; h=$(curl -s --max-time 2 "http://127.0.0.1:$AUTH_PORT/health" 2>/dev/null); [ "$h" = ok ] && systemctl is-active --quiet "$AUTH_UNIT" && break; systemctl is-failed --quiet "$AUTH_UNIT" && break; done
    if [ "$h" = ok ] && systemctl is-active --quiet "$AUTH_UNIT"; then GOTRUE_EFF="$KONG_URL"; ok "gotrueUrl = $KONG_URL; $AUTH_UNIT ishlayapti (zaxira: $BAK)"
    else
      sudo cp -p "$BAK" "$CFG"; sudo systemctl restart "$AUTH_UNIT"
      fail "$AUTH_UNIT yangi sozlama bilan ishga tushmadi — config.json qaytarildi ($BAK). Jurnal: journalctl -u $AUTH_UNIT -n 50"
    fi
  fi
fi

# ---------- 2) nginx: GoTrue chegarasi ----------
echo; echo "==> 2/5 nginx: GoTrue so'rov chegarasi"
NGX_BIN=$(command -v nginx 2>/dev/null || echo /usr/sbin/nginx)
if ! sudo test -x "$NGX_BIN"; then warn "nginx topilmadi — o'tkazildi"
elif [ -z "$API_HOST" ]; then warn "API xosti (config.json supabaseUrl) aniqlanmadi — o'tkazildi"
elif ! sudo "$NGX_BIN" -T ${NGX_C[@]+"${NGX_C[@]}"} > "$TMPW/ngx.dump" 2>"$TMPW/ngx.err"; then
  warn "joriy nginx sozlamasi tekshiruvdan o'tmadi (nginx -T) — o'tkazildi: $(tail -1 "$TMPW/ngx.err")"
else
  SITES=""; ZONE=""; DONE=0; TODO=0; OTHER=0; BAD=""; WHY=""; DIAG=""
  eval "$(python3 "$HERE/server-1215-nginx.py" scan --dump "$TMPW/ngx.dump" --host "$API_HOST")"
  NS=$(printf '%s\n' $SITES | grep -c .)
  if [ "$TODO" = 0 ] && [ "$DONE" -gt 0 ] && [ -n "$ZONE" ]; then ok "nginx: GoTrue chegarasi allaqachon bor"
  elif [ "$NS" = 0 ]; then warn "nginx'da «server_name … $API_HOST» bloki topilmadi — o'tkazildi${BAD:+ (tanilmagan fayl: $BAD)}"
  elif [ "$NS" -gt 1 ]; then warn "«$API_HOST» bir nechta faylda ($SITES) — avtomatik tahrirlanmaydi; qo'lda: migration/deploy/nginx.conf.example (0b)"
  elif [ "$TODO" = 0 ]; then warn "«$API_HOST» blokida GoTrue joyi tanilmadi (${WHY:-?}) — o'tkazildi; qo'lda: nginx.conf.example (0b). Joylar: ${DIAG:-?}"
  else
    SITE=$(sudo readlink -f "$SITES")
    # Istisno (geo) — serverning o'z manzillari va API xostining DNS manzillari (NAT ortidagi VPS server o'ziga ommaviy IP orqali kiradi).
    RIPS=$(getent ahosts "$API_HOST" 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ')
    LIPS=" $(hostname -I 2>/dev/null) "
    BASE=""; for sch in https http; do [ "$(http "$sch://$API_HOST/rest/v1/")" != 000 ] && { BASE="$sch://$API_HOST"; break; }; done
    # CDN / tashqi proksi ortidami: unda $remote_addr — CDN'ning bir necha IP'si, IP chegarasi hamma foydalanuvchini birga cheklardi.
    #   Kong o'zi «Via: kong/…» qo'shadi — bu CDN emas. DNS shu serverning o'z IP'siga qarasa — CDN yo'q.
    CDN=0
    if [ -n "$BASE" ]; then
      HD=$(curl -sI --max-time 8 "$BASE/rest/v1/" 2>/dev/null | tr -d '\r' | tr 'A-Z' 'a-z')
      printf '%s\n' "$HD" | grep -qE '^(cf-ray|x-amz-cf-id|x-amz-cf-pop|x-served-by|x-cache|x-sucuri-id|x-cdn|akamai-grn):|^server: *(cloudflare|cloudfront|akamaighost|ddos-guard)' && CDN=1
      printf '%s\n' "$HD" | grep -E '^via:' | grep -qv 'kong' && CDN=1
      for ip in $RIPS; do case "$LIPS" in *" $ip "*) CDN=0;; esac; done
    fi
    probe(){ echo "$(http "$BASE/auth/v1/health" "" 8 "$HDR"):$(http "$BASE/auth/v1/token?grant_type=refresh_token" POST 8 "$HDR"):$(http "$BASE/auth/v1/token?grant_type=password" POST 8 "$HDR"):$(http "$BASE/auth/v1/signup" OPTIONS 8 "$HDR"):$(http "$BASE/rest/v1/" "" 8 "$HDR")"; }
    NOHTTP=(); [ -n "$ZONE" ] && NOHTTP=(--no-http)
    if [ -z "$BASE" ]; then warn "«$API_HOST» API manzili serverning o'zidan javob bermadi — o'tkazildi"
    elif [ "$CDN" = 1 ]; then warn "«$API_HOST» CDN / tashqi proksi ortida — IP chegarasi hamma foydalanuvchini birga cheklashi mumkin; o'tkazildi (qo'lda qaror: nginx.conf.example 0b)"
    else
      sudo cat "$SITE" > "$TMPW/site.orig"
      python3 "$HERE/server-1215-nginx.py" patch --file "$TMPW/site.orig" --host "$API_HOST" --ips "$LIPS $RIPS" ${NOHTTP[@]+"${NOHTTP[@]}"} --out "$TMPW/site.new" >"$TMPW/patch.out"; rc=$?
      H0=$(http "$BASE/auth/v1/health" "" 8 "$HDR")
      if [ $rc = 3 ]; then ok "nginx: sayt faylida chegara allaqachon bor"
      elif [ $rc != 0 ]; then warn "nginx sayt fayli ($SITE) tanilmadi — o'tkazildi: $(cat "$TMPW/patch.out"); qo'lda: nginx.conf.example (0b)"
      elif [ "$H0" != 200 ]; then warn "API ($BASE/auth/v1/health) serverning o'zidan $H0 javob berdi (200 emas) — natijani tekshirib bo'lmaydi; o'tkazildi"
      elif [ "$MODE" = check ]; then echo "   (tekshiruv) $SITE ga GoTrue chegarasi qo'shiladi; istisno (server) IP'lari: $(printf '%s' "127.0.0.1 ::1 $LIPS $RIPS" | tr -s ' ')"
      else
        BEFORE=$(probe)
        ZD="$NGX_ETC/iqror-zaxira-1215"; ZF="$ZD/$(basename "$SITE").$TS"
        if ! { sudo install -d -m 0755 "$ZD" && sudo cp -p "$SITE" "$ZF"; }; then fail "nginx sayt fayli zaxirasi olinmadi — o'zgarmadi"
        else
          undo_ngx(){ sudo cp -p "$ZF" "$SITE"; }
          if ! sudo tee "$SITE" < "$TMPW/site.new" >/dev/null; then undo_ngx; fail "nginx sayt fayli yozilmadi — zaxiradan qaytarildi"
          elif ! sudo "$NGX_BIN" -t ${NGX_C[@]+"${NGX_C[@]}"} >/dev/null 2>"$TMPW/t.err"; then
            undo_ngx; fail "nginx -t xato — o'zgarish qaytarildi: $(tail -2 "$TMPW/t.err" | tr '\n' ' ')"
          elif ! sudo systemctl reload nginx; then
            undo_ngx; sudo systemctl reload nginx; fail "nginx qayta yuklanmadi — o'zgarish qaytarildi (systemctl status nginx)"
          else
            sleep 2; AFTER=$(probe)
            # yo'naltirish o'zgarmagan bo'lishi shart: javoblar oldingisi bilan aynan bir xil (server o'zi — istisno, 429 yo'q)
            if [ "$AFTER" = "$BEFORE" ]; then ok "nginx: GoTrue chegarasi qo'shildi ($SITE; zaxira: $ZF); javoblar o'zgarmadi ($AFTER)"
            else undo_ngx; sudo "$NGX_BIN" -t ${NGX_C[@]+"${NGX_C[@]}"} >/dev/null 2>&1 && sudo systemctl reload nginx; fail "nginx'dan keyin API javoblari o'zgardi ($BEFORE → $AFTER) — o'zgarish qaytarildi"; fi
          fi
        fi
      fi
    fi
  fi
fi

# ---------- 3) GoTrue: GOTRUE_RATE_LIMIT_HEADER ----------
# docker-compose.override.yml ga (bor bo'lsa — mavjudiga bitta qator) qo'shiladi; «docker compose config --format json» bilan
#   tekshiriladi: natija joriy holatdan FAQAT shu kalit bilan farq qilishi shart (server-1215-compose.py). So'ng FAQAT auth
#   konteyneri qayta yaratiladi; ishlamasa — override avvalgi holatiga qaytariladi va konteyner avvalgidek qayta yaratiladi.
echo; echo "==> 3/5 GoTrue: GOTRUE_RATE_LIMIT_HEADER"
cur_hdr(){ sudo docker inspect "$AUTH_CONT" --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null | sed -n 's/^GOTRUE_RATE_LIMIT_HEADER=//p' | head -1; }
lbl(){ sudo docker inspect "$AUTH_CONT" --format "{{ index .Config.Labels \"$1\" }}" 2>/dev/null; }
if ! sudo docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "$AUTH_CONT"; then warn "GoTrue konteyneri «$AUTH_CONT» topilmadi — o'tkazildi (AUTH_CONT=…)"
else
  HNOW=$(cur_hdr)
  if [ "$HNOW" = X-Forwarded-For ]; then ok "GOTRUE_RATE_LIMIT_HEADER allaqachon X-Forwarded-For"
  elif [ -n "$HNOW" ]; then warn "GOTRUE_RATE_LIMIT_HEADER boshqa qiymatda («$HNOW») — tegilmadi"
  elif ! is_direct "$GOTRUE_EFF"; then warn "1-qadam (auth gotrueUrl → Kong) amalda emas — GoTrue limiti barcha telefon-loginlarni bitta (server) IP deb cheklardi; o'tkazildi"
  else
    PROJ=$(lbl com.docker.compose.project); WD=$(lbl com.docker.compose.project.working_dir); FILES=$(lbl com.docker.compose.project.config_files); SVC=$(lbl com.docker.compose.service)
    PULL=(); DC=()
    if sudo docker compose version >/dev/null 2>&1; then DC=(docker compose); sudo docker compose up --help 2>/dev/null | grep -q -- '--pull' && PULL=(--pull never); fi
    # compose buyrug'i loyiha papkasida (root sifatida — papka faqat root'ga ochiq bo'lishi mumkin)
    dc(){ sudo sh -c 'cd "$1" || exit 97; shift; exec "$@"' sh "$WD" "${DC[@]}" "$@"; }
    cj(){ dc -p "$PROJ" "$@" config --format json 2>/dev/null; }
    OVR="$WD/docker-compose.override.yml"; OVX=""; HAS_OVR=0
    for f in docker-compose.override.yaml compose.override.yml compose.override.yaml; do sudo test -e "$WD/$f" && OVX="$WD/$f"; done
    sudo test -e "$OVR" && HAS_OVR=1
    FB=(-f "$WD/docker-compose.yml")
    if [ -z "$PROJ" ] || [ -z "$WD" ] || [ -z "$SVC" ] || [ ${#DC[@]} = 0 ]; then warn "docker compose (v2) ma'lumoti topilmadi — o'tkazildi (qo'lda: auth/DEPLOY.md)"
    elif [ "$FILES" != "$WD/docker-compose.yml" ]; then warn "compose fayllari standart emas («$FILES») — avtomatik o'zgartirilmaydi; qo'lda: auth/DEPLOY.md"
    elif [ -n "$OVX" ]; then warn "$OVX — nostandart nomli override; avtomatik tahrirlanmaydi; unga «$SVC» xizmati muhitiga GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For qo'shing"
    elif ! cj "${FB[@]}" > "$TMPW/c0.json" || [ ! -s "$TMPW/c0.json" ]; then warn "«docker compose config --format json» ishlamadi — o'tkazildi (qo'lda: auth/DEPLOY.md)"
    else
      IRC=0
      if [ "$HAS_OVR" = 1 ]; then
        sudo cat "$OVR" > "$TMPW/ovr.orig"; cj "${FB[@]}" -f "$OVR" > "$TMPW/c1.json"
        python3 "$HERE/server-1215-compose.py" insert --file "$TMPW/ovr.orig" --service "$SVC" --out "$TMPW/ovr.new" > "$TMPW/ins.out"; IRC=$?
        [ "$IRC" = 3 ] && cp "$TMPW/ovr.orig" "$TMPW/ovr.new"
      else
        printf '%s\n' "# server-1215.sh (audit 2026-12-15, A10-F2): GoTrue IP chegarasi — nginx / Kong bergan X-Forwarded-For bo'yicha." \
          "services:" "  $SVC:" "    environment:" "      GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For" > "$TMPW/ovr.new"
        cp "$TMPW/c0.json" "$TMPW/c1.json"
      fi
      if [ "$IRC" != 0 ] && [ "$IRC" != 3 ]; then warn "$OVR tuzilmasi tanilmadi ($(cat "$TMPW/ins.out")) — o'tkazildi; unga «$SVC» xizmati muhitiga GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For qo'shing"
      elif ! cj "${FB[@]}" -f "$TMPW/ovr.new" > "$TMPW/c2.json" || ! python3 "$HERE/server-1215-compose.py" verify --c0 "$TMPW/c0.json" --c1 "$TMPW/c1.json" --c2 "$TMPW/c2.json" --service "$SVC" > "$TMPW/ver.out"; then
        warn "compose tekshiruvi o'tmadi ($(head -c 400 "$TMPW/ver.out" 2>/dev/null)) — o'zgartirilmadi; qo'lda: auth/DEPLOY.md"
      else
        PENDING=""; eval "$(grep -E '^PENDING=' "$TMPW/ver.out")"
        WANT=$(python3 -c 'import json, sys; print(((json.load(open(sys.argv[1])).get("services") or {}).get(sys.argv[2]) or {}).get("image", ""))' "$TMPW/c2.json" "$SVC")
        HAVE=$(sudo docker inspect -f '{{.Config.Image}}' "$AUTH_CONT" 2>/dev/null)
        CHG=1; [ "$HAS_OVR" = 1 ] && cmp -s "$TMPW/ovr.orig" "$TMPW/ovr.new" && CHG=0
        if [ -z "$WANT" ] || [ "$WANT" != "$HAVE" ]; then warn "compose'dagi GoTrue obrazi («${WANT:-?}») ishlayotganidan («$HAVE») farq qiladi — qayta yaratilmaydi (versiya almashmasin); qo'lda: auth/DEPLOY.md"
        elif [ "$MODE" = check ]; then
          if [ "$HAS_OVR" = 0 ]; then echo "   (tekshiruv) $OVR yaratiladi va «$SVC» qayta yaratiladi (~10–30 s)"
          elif [ "$CHG" = 1 ]; then echo "   (tekshiruv) mavjud $OVR ga bitta qator qo'shiladi (zaxira bilan) va «$SVC» qayta yaratiladi (~10–30 s)"
          else echo "   (tekshiruv) $OVR da sarlavha bor — «$SVC» shu fayl bilan qayta yaratiladi (~10–30 s)"; fi
        else
          OWN=$(sudo stat -c '%U:%G' "$WD")
          up(){ dc -p "$PROJ" "$@" up -d --no-deps ${PULL[@]+"${PULL[@]}"} "$SVC" >>"$TMPW/up.log" 2>&1; }
          wait_ok(){ local i st; for i in $(seq 1 60); do st=$(sudo docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$AUTH_CONT" 2>/dev/null); { [ "$st" = healthy ] || { [ "$st" = running ] && [ "$i" -ge 10 ]; }; } && return 0; case "$st" in exited|dead) return 1;; esac; sleep 1; done; return 1; }
          # Kong GoTrue manzilini DNS keshida saqlaydi: konteyner IP'si o'zgarsa (yoki Kong GoTrue'ga ulana olmasa) — Kong qayta
          #   ishga tushiriladi (bir necha soniya API javob bermaydi)
          cip(){ sudo docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$AUTH_CONT" 2>/dev/null | xargs; }
          kong_restart(){ local k; k=$(sudo docker ps --filter "label=com.docker.compose.project=$PROJ" --filter "label=com.docker.compose.service=kong" --format '{{.Names}}' 2>/dev/null | head -1); [ -n "$k" ] && sudo docker restart "$k" >/dev/null 2>&1; }
          kong_back(){
            if [ -n "$OLDIP" ] && [ "$(cip)" != "$OLDIP" ]; then kong_restart && KR=" (GoTrue IP'si o'zgardi — Kong qayta ishga tushirildi)"; kong_ok 45; return; fi
            kong_ok 15 && return 0; kong_restart && KR=" (Kong qayta ishga tushirildi)"; kong_ok 45; }
          OBAK=""
          ovr_back(){ if [ -n "$OBAK" ]; then sudo cp -p "$OBAK" "$OVR"; elif [ "$HAS_OVR" = 0 ]; then sudo rm -f "$OVR"; fi; }
          rollback(){ ovr_back; up "${FB[@]}"; wait_ok; kong_back; }
          KR=""; OLDIP=$(cip); WOK=1
          if [ "$CHG" = 1 ]; then
            if [ "$HAS_OVR" = 1 ]; then OBAK="$OVR.bak-1215-$TS"; sudo cp -p "$OVR" "$OBAK" || { OBAK=""; WOK=0; }; fi
            if [ "$WOK" = 1 ] && ! { sudo tee "$OVR" < "$TMPW/ovr.new" >/dev/null && { [ "$HAS_OVR" = 1 ] || { sudo chown "$OWN" "$OVR" && sudo chmod 0644 "$OVR"; }; }; }; then ovr_back; WOK=0; fi
          fi
          if [ "$WOK" != 1 ]; then fail "$OVR yozilmadi (yoki zaxirasi olinmadi) — o'zgarmadi"
          elif up "${FB[@]}" -f "$OVR" && wait_ok && [ "$(cur_hdr)" = X-Forwarded-For ]; then
            if kong_back; then ok "GoTrue qayta yaratildi: GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For ($OVR${OBAK:+; zaxira: $OBAK})$KR"
            else rollback; fail "Kong yangi GoTrue'ga ulana olmadi — override avvalgi holatiga qaytarildi, GoTrue avvalgidek qayta yaratildi (docker logs $AUTH_CONT)"; fi
          else
            rollback
            fail "GoTrue yangi muhit bilan ishga tushmadi — override avvalgi holatiga qaytarildi, GoTrue avvalgidek qayta yaratildi (docker logs $AUTH_CONT)"
          fi
        fi
        [ -n "$PENDING" ] && warn "eslatma: $OVR boshqa xizmatlarni ham o'zgartiradi ($PENDING) — ular hali bu fayl bilan ishga tushirilmagan; keyingi «docker compose up -d» da qo'llanadi (oldindan tekshirib qo'ying)"
      fi
    fi
  fi
fi

# ---------- 4) begona telefon qatorlari (faqat o'qiydi) ----------
# auth-server mantiqi (phoneUser): users.phone (kanonik 998XXXXXXXXX) faqat shu telefonning SINTETIK email'li auth hisobi
#   (users.id = auth_uid_by_email(telefon@domen)) bo'lsa ishoniladi; boshqa qator telefon egasining ro'yxatdan o'tishi va parol
#   tiklashini to'sadi («boshqa hisobga yozilgan»). Bu yerda ular SANALADI; ro'yxat — faqat sizga o'qiladigan faylga.
echo; echo "==> 4/5 begona telefon yozilgan users qatorlari (faqat tekshiruv)"
[ -n "$PHONE_DOM" ] || PHONE_DOM=phone.iqroacademy.uz
OUTF="$HOME/iqror-telefon-tekshiruv-$TS.txt"
if ! printf '%s' "$PHONE_DOM" | grep -qE '^[A-Za-z0-9.-]+$'; then warn "auth.phoneEmailDomain g'ayrioddiy («$PHONE_DOM») — tekshiruv o'tkazildi"
else
  W="coalesce(u.phone, '') ~ '^998[0-9]{9}\$' and coalesce(public.auth_uid_by_email(u.phone || '@$PHONE_DOM'), '') <> u.id::text"
  N=$(sudo docker exec "$DB_CONT" psql -U postgres -d postgres -XAtc "select count(*) from public.users u where $W" 2>/dev/null | tr -d '[:space:]')
  if [ -z "$N" ]; then warn "tekshiruv so'rovi bajarilmadi"
  elif [ "$N" = 0 ]; then ok "begona telefon qatori yo'q"
  elif [ "$MODE" = check ]; then warn "$N ta qatorda telefon boshqa hisobniki — ro'yxat bajarishda faylga yoziladi (faqat sizga o'qiladi)"
  else
    ( umask 077; sudo docker exec "$DB_CONT" psql -U postgres -d postgres -X -c "select u.id, u.name, u.role, u.status, u.phone, coalesce(a.email, '') as hisob_emaili, coalesce(public.auth_uid_by_email(u.phone || '@$PHONE_DOM'), '') as telefon_egasi_id from public.users u left join auth.users a on a.id::text = u.id::text where $W order by u.role, u.name" > "$OUTF" 2>&1 )
    warn "$N ta qatorda telefon boshqa hisobniki — ro'yxat: $OUTF (faqat sizga o'qiladi; chatga yubormang). Direktor ko'rib chiqsin; noto'g'ri yozilgani: update public.users set phone = null where id = '<id>';"
  fi
fi

# ---------- 5) Node va xizmatlar ----------
echo; echo "==> 5/5 Node va xizmatlar"
NODE_BIN="${NODE_BIN:-/usr/bin/node}"; export NODE_BIN
NODEV=$("$NODE_BIN" -v 2>/dev/null || node -v 2>/dev/null); MAJ=$(printf '%s' "$NODEV" | sed -E 's/^v([0-9]+).*/\1/')
if [ -z "$NODEV" ]; then warn "node topilmadi"
elif [ "${MAJ:-0}" -ge 22 ] 2>/dev/null; then ok "Node $NODEV"
else
  # supabase-js 2.119 Node 22+ ni talab qiladi; Node 20 — 2026-04-30 dan buyon xavfsizlik yangilanishi olmaydi
  if [ "$MODE" = check ]; then NUA=(--check); else NUA=(--yes); fi
  bash "$HERE/node-upgrade.sh" "${NUA[@]}" 2>&1 | sed 's/^/   │ /'; NRC=${PIPESTATUS[0]}
  NODEV2=$("$NODE_BIN" -v 2>/dev/null)
  if [ "$MODE" = check ]; then echo "   (tekshiruv) Node $NODEV → 24 LTS (node-upgrade.sh, reja yuqorida)"
  elif [ "$NRC" = 0 ] && [ -n "$NODEV2" ] && [ "$NODEV2" != "$NODEV" ]; then ok "Node $NODEV → $NODEV2 (node-upgrade.sh)"
  elif [ "$NRC" = 0 ]; then warn "Node $NODEV — avtomatik yangilanmadi (sababi yuqorida, node-upgrade.sh); supabase-js 2.119 Node 22+ ni talab qiladi"
  else fail "Node yangilanmadi — avvalgi holatga qaytarildi (batafsil yuqorida, node-upgrade.sh)"; fi
fi
for s in iqror-auth iqror-pay iqror-ai iqror-sheets; do
  systemctl cat "$s" >/dev/null 2>&1 || continue
  st=$(systemctl is-active "$s" 2>/dev/null); en=$(systemctl is-enabled "$s" 2>/dev/null)
  if [ "$st" = active ]; then ok "$s — ishlayapti"; elif [ "$en" = disabled ] || [ "$en" = masked ]; then echo "   · $s — o'chirilgan ($en)"; else fail "$s — $st (journalctl -u $s -n 50)"; fi
done

echo; echo "================ XULOSA ================"
echo "✅ ${#OK[@]}   ⚠️  ${#WARN[@]}   ❌ ${#FAIL[@]}   (rejim: $MODE)"
for x in ${WARN[@]+"${WARN[@]}"}; do echo "⚠️  $x"; done
for x in ${FAIL[@]+"${FAIL[@]}"}; do echo "❌ $x"; done
[ "$MODE" = check ] && echo "Bajarish uchun: bash $0"
[ ${#FAIL[@]} = 0 ]
