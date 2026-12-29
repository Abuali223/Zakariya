#!/usr/bin/env bash
# =====================================================================
# Iqror — bitta buyruq bilan deploy.
#   Ishlatish:  bash ~/iqror-repo/deploy.sh          (sudo'SIZ — oddiy foydalanuvchi sifatida)
# Bajaradi: kod yangilash (deploy.sh O'ZINI ham) + xizmatlar kodi papkasidagi node paketlari (repo'dagi package-lock.json bo'yicha,
#   `npm ci`) + SQL migratsiya (kanonik run-all.sql, BITTA tranzaksiyada) + frontend (admin.html + sw.js + index.html + /sb shimlar)
#   + xizmatlar + kunlik zaxira skriptining root nusxasi + baza holati tekshiruvi (prod == repo'dagi kanonik holat?).
# config.json (maxfiy kalitlar) va sb/sb-config.js gitignore — TEGILMAYDI.
# XATO BO'LSA — DARHOL to'xtaydi (jim qisman deploy YO'Q). Xizmat kod papkasi (/opt/iqror) yozib bo'lmasa yoki node paketlari
#   o'rnatilmasa — bazaga va saytga TEGISHDAN OLDIN to'xtaydi.
# =====================================================================
set -euo pipefail
BRANCH="claude/iqror-med-school-impl-iqdntl"
REPO="$HOME/iqror-repo"
WEB="/var/www/iqror"
DB_CONT="${DB_CONT:-supabase-db}"
SHIM='s#https://www.gstatic.com/firebasejs/10.12.5#/sb#g'   # Firebase importlari -> /sb shim
# sudo bilan EMAS: `sudo bash deploy.sh` HOME=/root qiladi (repo topilmaydi), `sudo -E` esa butun deploy'ni root qilib, repo'da
#   root egali fayllar qoldiradi. (Serverga to'g'ridan-to'g'ri root bo'lib kirilgan bo'lsa — SUDO_USER yo'q — mumkin.)
if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  echo "❌ deploy.sh'ni sudo'SIZ ishga tushiring: bash ~/iqror-repo/deploy.sh   (kerakli joylarda o'zi sudo so'raydi)"; exit 1
fi
cd "$REPO" 2>/dev/null || { echo "❌ $REPO topilmadi. deploy.sh'ni sudo'SIZ ishga tushiring: bash ~/iqror-repo/deploy.sh"; exit 1; }

echo "==> 1/7 Kod yangilanmoqda (git)..."
git fetch origin "$BRANCH"
# deploy.sh O'ZINI ham yangilaydi: diskdagi nusxa branchdagidan farq qilsa — yangisini olib, QAYTA ishga
#   tushadi. (Eski deploy.sh eski migratsiya ro'yxati bilan ishlab, yangi migratsiyani o'tkazib yuborishining
#   oldini oladi — masalan avvalgi PGRST204 holati.) IQROR_DEPLOY_REEXEC cheksiz aylanishdan saqlaydi.
if [ "${IQROR_DEPLOY_REEXEC:-}" != "1" ] && ! git diff --quiet FETCH_HEAD -- deploy.sh 2>/dev/null; then
  echo "    deploy.sh yangilandi — yangi versiya bilan qayta ishga tushirilmoqda..."
  git checkout FETCH_HEAD -- deploy.sh
  IQROR_DEPLOY_REEXEC=1 exec bash "$REPO/deploy.sh" "$@"
fi
# Server/backend + migratsiya + shim + AUTH kodi (config.json/sb-config.js tegilmaydi — gitignore).
#   auth/ ham: avval ro'yxatda yo'q edi — frontend (index.html, sb/auth-api.js) va umumiy modullar (server/,
#   payments/sms.cjs) yangilanib, auth serveri ESKI kod bilan qolardi. sheets/ — Google Sheets xizmati (iqror-sheets, ixtiyoriy).
git checkout FETCH_HEAD -- ai-assistant payments server migration sb auth sheets
# Vaqtinchalik fayllar — har ishga tushishda YANGI shaxsiy papkada. (Avval qat'iy /tmp/iqror-sql.log edi: avvalgi
#   `sudo` ishga tushirishdan qolgan root egali fayl soxta «migratsiya xato» ko'rsatardi.) Faqat yo'li chiqishda
#   aytilganda (SQL xatosi — KEEP=1) qoldiriladi, aks holda o'chiriladi.
TMPD=$(mktemp -d "${TMPDIR:-/tmp}/iqror-deploy.XXXXXX")
SQL_LOG="$TMPD/sql.log"; KEEP=0
# Kod papkasi egasi nomidan (papka egasi joriy foydalanuvchi bo'lsa — sudo'siz). `cd /` — egasi deploy foydalanuvchisining papkasiga
#   kira olmasligi mumkin.
as_owner(){ local u=$1; shift; if [ "$u" = "$(id -u)" ]; then (cd / && "$@"); else (cd / && sudo -u "#$u" "$@"); fi; }
# 2-bosqichda tayyorlangan, 6-bosqichda joyiga qo'yilmagan (deploy yarim yo'lda to'xtagan) yangi node paketlari papkalari — o'chiriladi.
STAGED=""   # "papka:uid:lockfile-izi" qatorlari
#   (set -e trap ichida ham amal qiladi — funksiya HAR DOIM 0 qaytaradi, aks holda muvaffaqiyatli deploy 1 kodi bilan tugardi.)
stage_cleanup(){ local d u s; while IFS=: read -r d u s; do [ -z "$d" ] || as_owner "$u" rm -rf "$d/.iqror-npm.new" 2>/dev/null || sudo rm -rf "$d/.iqror-npm.new" 2>/dev/null || true; done <<< "$STAGED"; return 0; }
trap 'rc=$?; stage_cleanup || true; [ "$KEEP" = 1 ] || rm -rf "$TMPD"; exit $rc' EXIT

echo "==> 2/7 Oldindan tekshiruv (xizmatlar, kod papkasi, node paketlari, zaxira skripti)..."
# Xizmat YOQILGAN yoki ishlayotgan bo'lsa qayta ishga tushadi (iqror-auth: telefon+parol+OTP — avval deploy uni tashlab
#   ketardi). Ataylab o'chirilgan (disabled va to'xtagan) yoki masklangan xizmat qayta ishga TUSHIRILMAYDI (masalan Eskiz shabloni hali
#   tasdiqlanmagan auth; avval masklangan iqror-ai/iqror-pay deployni soxta «BOSHLANMADI» yoki restart xatosi bilan to'xtatardi).
#   O'chirilgan (masklanmagan) xizmatning KODI va node paketlari esa baribir yangilanadi (audit 2026-12-17, R10-1): zaxiradan
#   tiklashda unit'lar o'chiq holda qo'yiladi — avval ularning kodi umuman yozilmas, keyingi «systemctl enable --now» bo'sh papkada
#   yiqilardi. O'chirilgan xizmatning papkasida muammo bo'lsa — faqat ogohlantirish (deploy to'xtamaydi; yoqilgan xizmatda — to'xtaydi).
#   O'rnatilmagan unit (masalan iqror-ai yo'q) — ogohlantirib o'tkaziladi (avval `systemctl restart` xatosi deployni
#   baza va sayt yangilangandan KEYIN uzib qo'yardi).
#   iqror-sheets (Google Sheets'ga avtomatik yozish) — ixtiyoriy: o'rnatilmagan bo'lsa faqat eslatma (sheets/README.md).
SERVICES=""; CODE_UNITS=""
for s in iqror-ai iqror-pay iqror-auth iqror-sheets; do
  if ! systemctl cat "$s" >/dev/null 2>&1; then
    case "$s" in
      iqror-auth) ;;
      iqror-sheets) echo "ℹ️  iqror-sheets (Google Sheets'ga avtomatik yozish) o'rnatilmagan — ixtiyoriy, o'rnatish: sheets/README.md" ;;
      *) echo "⚠️  $s xizmati o'rnatilmagan — qayta ishga tushirilmaydi" ;;
    esac
    continue
  fi
  if [ "$(systemctl is-enabled "$s" 2>/dev/null || true)" = masked ]; then echo "⚠️  $s xizmati masklangan — tegilmaydi"; continue; fi
  CODE_UNITS="$CODE_UNITS $s"
  if systemctl is-enabled --quiet "$s" 2>/dev/null || systemctl is-active --quiet "$s" 2>/dev/null; then SERVICES="$SERVICES $s"
  else echo "⚠️  $s xizmati o'chirilgan (disabled, ishlamayapti) — qayta ishga tushirilmaydi (kodi va node paketlari baribir yangilanadi; yoqish: sudo systemctl enable --now $s)"; fi
done
SERVICES="${SERVICES# }"; CODE_UNITS="${CODE_UNITS# }"
# Xizmat kodi QAYSI papkadan ishlaydi (systemd WorkingDirectory)? Deploy kodni $REPO da yangilaydi; namuna unit'lar
#   (migration/deploy/*.service) esa /opt/iqror dan ishlaydi. Boshqa papka bo'lsa — server kodi O'SHA papkaga ham
#   yoziladi (6-bosqich; faqat git'dagi fayllar: config.json, backups/, supabase/ va boshqalar TEGILMAYDI; node_modules — pastda,
#   lockfile bo'yicha),
#   aks holda qayta ishga tushirish ESKI kodni ishlatardi. Fayllar papka EGASI nomidan yoziladi: config.json va boshqa
#   git'da yo'q fayllarning egasi/ruxsati, mavjud papkalarning egasi/ruxsati O'ZGARMAYDI (avvalgi `chown -R` maxfiy
#   config.json'ni root'ga o'tkazib, xizmat uni o'qiy olmay qolishi mumkin edi).
#   Hammasi SHU YERDA, bazaga tegishdan OLDIN tekshiriladi (sudo bilan — /opt/iqror 0750 bo'lsa ham ko'radi): egasi
#   yoza olmaydigan papka (masalan qo'lda `sudo cp -r` qilingan root egali server/) bo'lsa yoki papka server kodiga
#   o'xshamasa — deploy BOSHLANMAYDI (avval yarim yo'lda tar xatosi bilan to'xtab, /opt aralash qolardi yoki jim
#   o'tkazib yuborilib, xizmatlar ESKI kod bilan qayta ishga tushardi). O'chirilgan xizmat papkasidagi muammo — faqat ogohlantirish
#   (wd_problem): uning kodi yangilanmaydi, deploy davom etadi.
REPO_REAL=$(realpath -m "$REPO"); SYNC=""; REPO_USED=0   # SYNC: "papka:uid:gid" qatorlari (6-bosqich uchun)
# $1 = xizmat, $2 = 1 (qayta ishga tushiriladigan xizmat: deploy BOSHLANMAYDI) yoki 0 (o'chirilgan: ogohlantirish, o'tkaziladi);
#   qolganlari — xabar qatorlari (o'chirilgan xizmat uchun faqat birinchisi chiqadi).
wd_problem(){
  local svc=$1 strict=$2; shift 2
  if [ "$strict" = 1 ]; then printf '%s\n' "$@"; exit 1; fi
  echo "⚠️  $svc (o'chirilgan xizmat): ${1#❌ } — uning kodi YANGILANMAYDI (yoqilgan bo'lsa deploy shu yerda to'xtardi)"
}
CODE_DIRS=$(git ls-tree -r -t FETCH_HEAD ai-assistant payments server sb auth sheets | awk '$2=="tree"{print $4}')
# WorkingDirectory yo'q unit (masalan ExecStart=/usr/bin/node /srv/x/payments/index.cjs) — kod papkasi ExecStart'dagi
#   absolyut yo'llardan yuqoriga qarab topiladi (payments/, ai-assistant/ yoki auth/ bor papka). Avval jim o'tkazilardi.
exec_code_dir(){
  local a d
  for a in $(systemctl show -p ExecStart --value "$1" 2>/dev/null | sed -n 's/.*argv\[\]=\([^;]*\).*/\1/p;t;p' | head -1); do
    case "$a" in /*) ;; *) continue;; esac
    d=$(dirname "$a")
    while [ "$d" != / ] && [ -n "$d" ]; do
      if sudo test -d "$d/payments" || sudo test -d "$d/ai-assistant" || sudo test -d "$d/auth"; then echo "$d"; return 0; fi
      d=$(dirname "$d")
    done
  done
  return 0
}
for svc in $CODE_UNITS; do
  case " $SERVICES " in *" $svc "*) strict=1;; *) strict=0;; esac
  wd=$(systemctl show -p WorkingDirectory --value "$svc" 2>/dev/null || true)
  # «WorkingDirectory=-/opt/iqror» systemctl show'da «!/opt/iqror», «WorkingDirectory=~» — «~» (unit User'ining uyi).
  wd=${wd#!}
  if [ "$wd" = "~" ]; then wd=$(getent passwd "$(systemctl show -p User --value "$svc" 2>/dev/null || true)" | cut -d: -f6 || true); fi
  case "$wd" in ''|/*) ;; *)
    wd_problem "$svc" "$strict" "❌ $svc: WorkingDirectory=«$wd» — absolyut yo'l emas, kod papkasini aniqlab bo'lmadi. Deploy BOSHLANMADI (baza va sayt o'zgarmadi)." \
      "   Unit'da WorkingDirectory=/opt/iqror bo'lsin (migration/deploy/*.service)."; continue ;;
  esac
  if [ -z "$wd" ]; then
    wd=$(exec_code_dir "$svc")
    if [ -z "$wd" ]; then
      if [ "${IQROR_ALLOW_UNSYNCED:-}" = "1" ]; then echo "⚠️  $svc: WorkingDirectory yo'q, kod papkasi topilmadi — YANGILANMAYDI (IQROR_ALLOW_UNSYNCED=1)"; continue; fi
      wd_problem "$svc" "$strict" "❌ $svc: WorkingDirectory yo'q va ExecStart'dan server kodi papkasi topilmadi — kod qayerdan ishlashi noma'lum." \
        "   Deploy BOSHLANMADI (baza va sayt o'zgarmadi). Unit'ga WorkingDirectory=/opt/iqror qo'shing (migration/deploy/*.service)," \
        "   yoki shu xizmatni eski kod bilan qoldirib davom eting: IQROR_ALLOW_UNSYNCED=1 bash ~/iqror-repo/deploy.sh"; continue
    fi
  fi
  wd=$(realpath -m "$wd")
  case "$wd/" in "$REPO_REAL/"*) REPO_USED=1; continue;; esac   # repo (yoki uning ichi) — git checkout allaqachon yangiladi
  case $'\n'"$SYNC" in *$'\n'"$wd:"*) continue;; esac
  if ! { sudo test -d "$wd/payments" || sudo test -d "$wd/ai-assistant" || sudo test -d "$wd/auth"; }; then
    if [ "${IQROR_ALLOW_UNSYNCED:-}" = "1" ]; then
      echo "⚠️  $svc WorkingDirectory=$wd — server kodi papkasiga o'xshamaydi, YANGILANMAYDI (IQROR_ALLOW_UNSYNCED=1)"; continue
    fi
    wd_problem "$svc" "$strict" "❌ $svc WorkingDirectory=$wd — server kodi papkasiga o'xshamaydi (payments/, ai-assistant/, auth/ yo'q)." \
      "   Deploy BOSHLANMADI (baza va sayt o'zgarmadi). migration/deploy/README.md, «Xizmat papkasi»." \
      "   Shu xizmatni eski kod bilan qoldirib davom etish: IQROR_ALLOW_UNSYNCED=1 bash ~/iqror-repo/deploy.sh"; continue
  fi
  ref="$wd/payments"; sudo test -e "$ref" || ref="$wd"
  own=$(sudo stat -c %u "$ref"); grp=$(sudo stat -c %g "$ref")
  if ! getent passwd "$own" >/dev/null; then
    wd_problem "$svc" "$strict" "❌ $ref egasi (uid $own) tizimda yo'q — deploy BOSHLANMADI. Papka egasini mavjud foydalanuvchiga o'zgartiring: sudo chown -R <user> $wd/{ai-assistant,payments,server,sb,auth,sheets}"; continue
  fi
  oname=$(getent passwd "$own" | cut -d: -f1); gname=$(getent group "$grp" | cut -d: -f1 || true)
  # Mavjud kod papkalari (root ko'radi) — egasi ularga yoza olishi SHART; yo'qlari 6-bosqichda egasi nomiga yaratiladi.
  have=$(cd / && sudo bash -c 'for d; do [ -d "$d" ] && printf "%s\n" "$d"; done; true' _ $(for d in $CODE_DIRS; do printf '%s ' "$wd/$d"; done)) \
    || { wd_problem "$svc" "$strict" "❌ $wd kod papkalarini tekshirib bo'lmadi (sudo) — deploy BOSHLANMADI"; continue; }
  # Egasi nomidan 6-bosqichdagi amal sharti: papkaga kirish (cd — x), kod papkalariga yozish (w+x) va ularning EGASI bo'lish —
  #   `tar --no-overwrite-dir` (2026-07 Ubuntu tuzatmasisiz tar 1.34/1.35) mavjud papkani vaqtincha chmod qiladi: egasi
  #   bo'lmasa (guruh/boshqalarga yozish ruxsati bilan ham) 6-bosqichda baza va sayt yangilangandan keyin yiqilardi.
  nowrite=$(cd / && sudo -u "#$own" bash -c 'cd "$1" 2>/dev/null || { printf "%s\n" "$1"; exit 0; }; shift; for d; do { [ -w "$d" ] && [ -x "$d" ] && [ -O "$d" ]; } || printf "%s\n" "$d"; done; true' _ "$wd" $have) \
    || { wd_problem "$svc" "$strict" "❌ «sudo -u $oname» ishlamadi — kod $oname nomidan yoziladi, sudoers'da (ALL:ALL) ruxsati kerak. Deploy BOSHLANMADI"; continue; }
  if [ -n "$nowrite" ]; then
    if printf '%s\n' "$nowrite" | grep -qx "$wd"; then fix="Tuzatish: sudo chmod o+x $wd   (yoki egasini: sudo chown $oname $wd)"
    else fix="Tuzatish: sudo chown -R $oname${gname:+:$gname} $(printf '%s ' $nowrite) (config.json ruxsati o'zgarmaydi)"; fi
    wd_problem "$svc" "$strict" "❌ Xizmat kodi papkasiga «$oname» (${ref#"$wd"/} egasi) yoza olmaydi yoki uning egasi emas — deploy BOSHLANMADI (baza va sayt o'zgarmadi):" \
      "$(printf '%s\n' "$nowrite" | sed 's/^/     /')" "   $fix"
    echo "   $fix"; continue
  fi
  SYNC="$SYNC$wd:$own:$grp"$'\n'
done

# NODE PAKETLARI (audit 2026-12-15 A10-F6, 2026-12-17 R10-1/R10-2). Xizmatlar paketlarni O'Z kod papkasidagi node_modules'dan yuklaydi:
#   umumiy server/sb-admin.js — @supabase/supabase-js'ni <kod papkasi>/server/node_modules dan (auth, to'lov, AI, Sheets — hammasi shu
#   orqali), auth — auth/node_modules dan, AI — @anthropic-ai/sdk'ni ai-assistant/node_modules dan. (Avval deploy paketlarni faqat
#   ~/iqror-repo ga, xatolarini yashirib o'rnatardi — xizmatlar ularni hech qachon yuklamas, /opt/iqror'dagi paketlar qo'lda va
#   lockfile'siz o'rnatilardi.) Versiyalar repo'dagi package-lock.json'da QOTIRILGAN (sinovdan o'tganlari). Har kod papkasining
#   lockfile'li bo'limida (server/ auth/ payments/ ai-assistant/) `npm ci --omit=dev --ignore-scripts` — papka EGASI nomidan, o'rnatish
#   skriptlarisiz; faqat lockfile o'zgarganda yoki o'rnatilgan paketlar lockfile'dan farq qilganda / yo'q bo'lganda. XAVFSIZ tartib:
#   yangi paketlar SHU YERDA (bazaga tegishdan OLDIN) yonidagi vaqtinchalik papkaga (.iqror-npm.new) o'rnatiladi va tekshiriladi —
#   xato bo'lsa (masalan registry.npmjs.org ga ulanib bo'lmasa) deploy BOSHLANMAYDI, ishlab turgan paketlarga TEGILMAYDI; joyiga
#   qo'yish (rename) — 6-bosqichda, kod yozilgach va xizmatlar qayta ishga tushishidan OLDIN.
NPM_SUBS=$(git ls-tree -r --name-only FETCH_HEAD -- ai-assistant payments server auth sheets | sed -n 's#^\([^/]*\)/package-lock\.json$#\1#p')
NPM_T="$SYNC"; [ "$REPO_USED" = 1 ] && NPM_T="$NPM_T$REPO_REAL:$(id -u):$(id -g)"$'\n'
# Tekshiruv (stdin — FETCH_HEAD'dagi package-lock.json; $1 — papka; $2 — lockfile izi yoki «-»): har to'g'ridan-to'g'ri paketning
#   o'rnatilgan versiyasi = lockfile'dagi; izi berilsa — node_modules/.iqror-lock shu izga teng (shu lockfile bilan o'rnatilgan).
#   Chiqish: «@supabase/supabase-js <versiya>» yoki farqlar ro'yxati (kod 1).
NM_CHECK='const fs=require("fs"),p=require("path");const [d,sha]=process.argv.slice(1);const L=JSON.parse(fs.readFileSync(0,"utf8")),P=L.packages||{};const deps=Object.keys((P[""]||{}).dependencies||{});const bad=[];let sb="";
if(sha!=="-"){let m="";try{m=fs.readFileSync(p.join(d,"node_modules",".iqror-lock"),"utf8").trim()}catch(e){}if(m!==sha)bad.push(m?"lockfile o‘zgargan":"lockfile bo‘yicha o‘rnatilmagan")}
for(const n of deps){const w=(P["node_modules/"+n]||{}).version;let h="";try{h=JSON.parse(fs.readFileSync(p.join(d,"node_modules",n,"package.json"),"utf8")).version}catch(e){}if(n==="@supabase/supabase-js")sb=h;if(h!==w)bad.push(n+" "+(h||"yo‘q")+" (kerak "+w+")")}
if(bad.length){console.log(bad.join("; "));process.exit(1)}console.log(sb?"@supabase/supabase-js "+sb:"ok")'
NODE_BIN=""
for s in $CODE_UNITS; do   # xizmatlar ishlatadigan node (unit ExecStart, odatda /usr/bin/node)
  p=$(systemctl show -p ExecStart --value "$s" 2>/dev/null | sed -n 's/.*path=\([^ ;]*\).*/\1/p' | head -n 1)
  case "$p" in */node|*/nodejs) if [ -x "$p" ]; then NODE_BIN=$p; break; fi;; esac
done
[ -n "$NODE_BIN" ] || NODE_BIN=$(command -v node || true)
if [ -n "$NPM_SUBS" ] && [ -n "$NPM_T" ]; then
  if [ -z "$NODE_BIN" ]; then echo "❌ node topilmadi (xizmatlar uchun Node.js 24 LTS kerak — migration/deploy/RESTORE.md §2). Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1; fi
  NPM_BIN=""; [ -x "$(dirname "$NODE_BIN")/npm" ] && NPM_BIN="$(dirname "$NODE_BIN")/npm"
  [ -n "$NPM_BIN" ] || NPM_BIN=$(command -v npm || true)
  NODE_MAJOR=$("$NODE_BIN" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)
  NPM_ENV=(npm_config_update_notifier=false npm_config_fund=false "PATH=$(dirname "$NODE_BIN"):/usr/local/bin:/usr/bin:/bin")
  for v in HTTPS_PROXY https_proxy HTTP_PROXY http_proxy NO_PROXY no_proxy npm_config_registry NODE_EXTRA_CA_CERTS; do
    [ -n "${!v:-}" ] && NPM_ENV+=("$v=${!v}")
  done
  while IFS=: read -r wd own grp; do
    [ -n "$wd" ] || continue
    for sub in $NPM_SUBS; do
      d="$wd/$sub"; stg="$d/.iqror-npm.new"
      sha=$({ git show "FETCH_HEAD:$sub/package.json" 2>/dev/null || true; git show "FETCH_HEAD:$sub/package-lock.json"; } | sha256sum | cut -c1-64)
      if git show "FETCH_HEAD:$sub/package-lock.json" | as_owner "$own" "$NODE_BIN" -e "$NM_CHECK" "$d" "$sha" > "$TMPD/nmc" 2>&1; then
        echo "    ✓ $d: node paketlari lockfile bo'yicha ($(cat "$TMPD/nmc"))"; continue
      fi
      echo "    $d: node paketlari o'rnatiladi (npm ci, lockfile) — $(head -c 300 "$TMPD/nmc")"
      if [ -z "$NPM_BIN" ]; then echo "❌ npm topilmadi (Node.js bilan birga keladi — RESTORE.md §2). Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1; fi
      if [ "${NODE_MAJOR:-0}" -lt 22 ] 2>/dev/null; then
        if [ "${IQROR_ALLOW_OLD_NODE:-}" != 1 ]; then
          echo "❌ Node $("$NODE_BIN" -v 2>/dev/null) — @supabase/supabase-js $(git show "FETCH_HEAD:$sub/package-lock.json" | "$NODE_BIN" -e 'const L=JSON.parse(require("fs").readFileSync(0,"utf8"));console.log((L.packages["node_modules/@supabase/supabase-js"]||{}).version||"?")') Node 22+ ni talab qiladi."
          echo "   Avval Node'ni yangilang: bash $REPO/migration/deploy/node-upgrade.sh   so'ng deploy'ni qayta ishga tushiring. Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1
        fi
        echo "⚠️  Node $("$NODE_BIN" -v 2>/dev/null) — 22 dan eski (IQROR_ALLOW_OLD_NODE=1): paketlar baribir o'rnatiladi"
      fi
      sudo test -d "$d" || sudo install -d -o "$own" -g "$grp" -m 0755 "$d"
      STAGED="$STAGED$d:$own:$sha"$'\n'
      { as_owner "$own" rm -rf "$stg" && as_owner "$own" mkdir -m 0755 "$stg" \
        && git show "FETCH_HEAD:$sub/package.json" | as_owner "$own" sh -c 'cat > "$1"' _ "$stg/package.json" \
        && git show "FETCH_HEAD:$sub/package-lock.json" | as_owner "$own" sh -c 'cat > "$1"' _ "$stg/package-lock.json"; } \
        || { echo "❌ $stg yaratib bo'lmadi (egasi uid $own) — deploy BOSHLANMADI (baza va sayt o'zgarmadi)"; exit 1; }
      if ! as_owner "$own" env "${NPM_ENV[@]}" "HOME=$stg/.home" "npm_config_cache=$stg/.cache" \
             sh -c 'cd "$1" && exec "$2" ci --omit=dev --ignore-scripts --no-audit --no-fund --loglevel=warn' _ "$stg" "$NPM_BIN" > "$TMPD/npm.log" 2>&1; then
        echo "❌ $d: npm ci xato (lockfile — $sub/package-lock.json). Ishlab turgan paketlar va xizmatlar O'ZGARMADI."
        tail -n 15 "$TMPD/npm.log" | sed 's/^/     | /'
        echo "   Sabab odatda — internet / registry.npmjs.org ga ulanish yoki diskda joy. Tuzatib, deploy'ni qayta ishga tushiring."
        echo "   Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1
      fi
      if ! git show "FETCH_HEAD:$sub/package-lock.json" | as_owner "$own" "$NODE_BIN" -e "$NM_CHECK" "$stg" - > "$TMPD/nmc" 2>&1; then
        echo "❌ $d: o'rnatilgan paketlar lockfile'ga mos emas — $(head -c 300 "$TMPD/nmc"). Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1
      fi
      printf '%s\n' "$sha" | as_owner "$own" sh -c 'cat > "$1"' _ "$stg/node_modules/.iqror-lock" \
        && as_owner "$own" rm -rf "$stg/.home" "$stg/.cache" \
        || { echo "❌ $stg: o'rnatish belgisi yozilmadi — deploy BOSHLANMADI"; exit 1; }
      echo "    ✓ $d: yangi paketlar tayyor — $(cat "$TMPD/nmc") (6-bosqichda joyiga qo'yiladi)"
    done
  done <<< "$NPM_T"
fi
if [ -n "$NODE_BIN" ] && [ "$("$NODE_BIN" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)" -lt 22 ] 2>/dev/null; then
  echo "⚠️  Node $("$NODE_BIN" -v 2>/dev/null) — 22 dan eski: @supabase/supabase-js 2.119+ Node 22+ ni talab qiladi. Yangilash: bash $REPO/migration/deploy/node-upgrade.sh"
fi

# KUNLIK ZAXIRA SKRIPTI — ROOT NUSXASI (audit 2026-12-17, R10-7). Root cron'i repo'dagi migration/deploy/backup.sh'ni ishlatsa — uni
#   oddiy (deploy) foydalanuvchi yoki npm o'rnatish skripti o'zgartirib, kod tunda ROOT bo'lib ishlab ketardi. Endi cron
#   $BKBIN ni (root:root 0755) ishlatadi; u har deploy'da FETCH_HEAD'dagi git obyektidan (ishchi papkadagi fayldan emas) yangilanadi.
#   Root crontab'da eski yo'l bilan FAOL qator bo'lsa — faqat YO'LI almashtiriladi (vaqt, O'ZGARUVCHI=qiymat sozlamalari va log
#   yo'naltirish saqlanadi; izohga olingan qator va boshqa qatorlar tegilmaydi; qayta ishga tushirishda o'zgarmaydi). Xato — faqat
#   ogohlantirish (deploy davom etadi). Cron qatorini o'rnatish (yo'q bo'lsa) — full-deploy.sh 4/4.
BKBIN=/usr/local/sbin/iqror-backup.sh
if git show "FETCH_HEAD:migration/deploy/backup.sh" > "$TMPD/backup.sh" 2>/dev/null && bash -n "$TMPD/backup.sh" 2>/dev/null; then
  if sudo cmp -s "$TMPD/backup.sh" "$BKBIN" && [ "$(sudo stat -c '%u:%g:%a' "$BKBIN" 2>/dev/null)" = "0:0:755" ]; then :
  elif sudo install -D -o root -g root -m 0755 "$TMPD/backup.sh" "$BKBIN"; then echo "    ✓ kunlik zaxira skripti (root nusxa) yangilandi: $BKBIN"
  else echo "⚠️  $BKBIN yangilanmadi — kunlik zaxira eski skript bilan ishlaydi"; fi
  CUR=$(sudo crontab -l 2>/dev/null || true)
  if printf '%s\n' "$CUR" | grep -av '^[[:space:]]*#' | grep -aq 'migration/deploy/backup\.sh' && sudo test -x "$BKBIN"; then
    if printf '%s\n' "$CUR" | awk -v bin="$BKBIN" '/^[[:space:]]*#/ { print; next } { gsub(/[^[:space:]]*migration\/deploy\/backup\.sh/, bin); print }' | sudo crontab - \
       && ! sudo crontab -l 2>/dev/null | grep -av '^[[:space:]]*#' | grep -aq 'migration/deploy/backup\.sh'; then
      echo "    ✓ root cron: kunlik zaxira endi $BKBIN dan ishlaydi (repo'dagi fayldan emas; qatordagi sozlamalar saqlandi)"
    else echo "⚠️  root crontab'dagi zaxira qatorini $BKBIN ga o'tkazib bo'lmadi — qo'lda: migration/deploy/README.md «kunlik zaxira cron»"; fi
  fi
else echo "⚠️  migration/deploy/backup.sh (FETCH_HEAD) o'qilmadi yoki sintaksis xato — $BKBIN yangilanmadi"; fi
# Tashqi nusxa skriptlari — faqat o'rnatilgan bo'lsa (offsite-setup.sh) yangilanadi; o'rnatilmagan serverda hech narsa qo'shilmaydi.
for s in offsite restore; do
  sudo test -f "/usr/local/sbin/iqror-$s.sh" || continue
  if git show "FETCH_HEAD:migration/deploy/$s.sh" > "$TMPD/$s.sh" 2>/dev/null && bash -n "$TMPD/$s.sh" 2>/dev/null; then
    sudo cmp -s "$TMPD/$s.sh" "/usr/local/sbin/iqror-$s.sh" || { sudo install -o root -g root -m 0755 "$TMPD/$s.sh" "/usr/local/sbin/iqror-$s.sh" && echo "    ✓ tashqi nusxa skripti yangilandi: iqror-$s.sh"; } || echo "⚠️  iqror-$s.sh yangilanmadi — eski skript bilan ishlaydi"
  else echo "⚠️  migration/deploy/$s.sh (FETCH_HEAD) o'qilmadi — iqror-$s.sh yangilanmadi"; fi
done

echo "==> 3/7 SQL migratsiyalar (kanonik run-all.sql zanjiri — BITTA tranzaksiyada)..."
# YAGONA MANBA: migration/run-all.sql — toza o'rnatish bilan AYNAN bir xil fayllar va tartib. Avvalgi
#   qo'lda yozilgan ro'yxat run-all.sql'dan uzoqlashib (drift) prod'ni toza o'rnatishdan farqli holatda
#   qoldirardi (masalan price_table RLS har deployда admin-only'ga qaytib qolardi). Endi:
#   - butun zanjir BITTA tranzaksiyada: yo hammasi qo'llanadi, yo HECH NARSA (yarim holat yo'q, oraliq
#     RLS holati hech kimga ko'rinmaydi);
#   - har bir fayl idempotent (qayta ishga tushirishga xavfsiz, ma'lumotni o'zgartirmaydi);
#   - YANGI migratsiya qo'shish: faqat run-all.sql'ga \ir qatori, oxirgi uch fayl (rls-timing.sql, rls-plpgsql.sql, rls-initplan.sql) dan OLDIN
#     (deploy.sh'ni o'zgartirish SHART EMAS; tartib buzilsa chain.sh to'xtatadi).
if sudo docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "$DB_CONT"; then
  # migration/chain.sh — run-all.sql tartibidagi fayllarni bitta tranzaksiyali oqimga ulaydi (\ir stdin'da ishlamaydi).
  if ! bash "$REPO/migration/chain.sh" | sudo docker exec -i "$DB_CONT" psql -U postgres -d postgres -q >"$SQL_LOG" 2>&1; then
    KEEP=1
    echo "❌ SQL migratsiya xato — tranzaksiya BEKOR qilindi, baza O'ZGARMADI."
    last=$(grep -E '^-> ' "$SQL_LOG" | tail -1 | sed 's/^-> //' || true)
    echo "   Fayl: ${last:-(birinchi fayldan oldin — baza ulanishi/konteyner xatosi)}"
    { grep -E 'ERROR|FATAL|could not|connection|Error response' "$SQL_LOG" || tail -n 3 "$SQL_LOG"; } | tail -5 || true
    if grep -q 'lock timeout' "$SQL_LOG"; then
      echo "   Sabab: bazada boshqa ulanish jadvalni 20 soniyadan ko'p band qildi (uzoq tranzaksiya). Baza O'ZGARMADI —"
      echo "   bir ozdan so'ng shu buyruqni qayta ishga tushiring. Kim band qilgan:"
      echo "   sudo docker exec -i $DB_CONT psql -U postgres -d postgres -c \"select pid, state, now()-xact_start as age, left(query,60) from pg_stat_activity where xact_start is not null order by xact_start\""
    fi
    echo "   To'liq log: $SQL_LOG"; exit 1
  fi
  echo "    ✓ $(grep -c '^-> ' "$SQL_LOG") ta migratsiya fayli qo'llandi (bitta tranzaksiyada)"
  # Muhim NOTICE'lar (log ichida yo'qolib ketmasin): to'qnashuv sabab qoldirilgan to'lovlar, tozalanmagan arvoh kodlar.
  grep -E "OGOHLANTIRISH|g'ayrioddiy" "$SQL_LOG" | sed -E 's/^.*NOTICE: +/    ⚠️  /' || true
else
  echo "⚠️ '$DB_CONT' konteyneri topilmadi — SQL migratsiyalarni QO'LDA ishga tushiring, so'ng qayta deploy:"
  echo "   bash $REPO/migration/chain.sh | sudo docker exec -i <baza-konteyneri> psql -U postgres -d postgres -q"
  echo "   (konteyner nomi boshqa bo'lsa: DB_CONT=<nomi> bash ~/iqror-repo/deploy.sh)"
  exit 1
fi

echo "==> 4/7 /sb shimlar joylanmoqda (sb-config.js TEGILMAYDI)..."
# Fayllar ANIQ ruxsat bilan (0644): sudo UMASK 027 bilan yangi faylni 0640 qilib, nginx o'qiy olmasdi (403).
# Kirish kutubxonasi (supabase-js) — /sb/_core.js uni shu yerdan import qiladi: AVVAL u joylanadi (aks holda sahifa bir necha soniya ochilmasdi).
#   Fayl nomida versiya bor; eski fayl o'chirilmaydi (ochiq turgan sahifa va orqaga qaytarish uchun).
SBJS=$(git show FETCH_HEAD:sb/_core.js | sed -n 's#^import .* from "\.\./\(vendor/supabase-js/[A-Za-z0-9._-]*\)";.*#\1#p')
if [ -n "$SBJS" ]; then
  sudo install -d -m 0755 "$WEB/vendor" "$WEB/vendor/supabase-js"
  git show "FETCH_HEAD:$SBJS" > "$TMPD/sbjs" && [ -s "$TMPD/sbjs" ] && sudo install -m 0644 "$TMPD/sbjs" "$WEB/$SBJS" || { echo "❌ $SBJS joylanmadi — /sb yangilanmadi"; exit 1; }
fi
sudo test -d "$WEB/sb" || sudo install -d -m 0755 "$WEB/sb"
for f in _core.js firebase-app.js firebase-auth.js firebase-firestore.js firebase-storage.js firebase-analytics.js auth-api.js name-match.js; do
  git show "FETCH_HEAD:sb/$f" > "$TMPD/sbf" && sudo install -m 0644 "$TMPD/sbf" "$WEB/sb/$f"
done
if ! grep -q "function rpc" "$WEB/sb/firebase-firestore.js"; then echo "❌ /sb shim eski (rpc yo'q)"; exit 1; fi
if ! grep -q "function createDoc" "$WEB/sb/firebase-firestore.js"; then echo "❌ /sb shim eski (createDoc yo'q — admin.html yuklanmaydi)"; exit 1; fi

# Sayt papkasida yashirin fayl/papka (.git, .env, .github …) bo'lmasligi kerak: deploy.sh ularni hech qachon qo'ymaydi, lekin
#   ilgari qo'lda nusxa ko'chirilganda qolgan .git internetdan yuklab olinardi (/.git/HEAD — 2026-12-13 audit). Ular O'CHIRILMAYDI —
#   sayt papkasidan tashqariga (~/iqror-web-hidden-<vaqt>/) ko'chiriladi; kerak bo'lsa qaytarib qo'yish mumkin.
HIDDEN=$(sudo find "$WEB" -mindepth 1 -maxdepth 1 -name '.*' ! -name '.well-known' 2>/dev/null || true)
if [ -n "$HIDDEN" ]; then
  HID_DIR="$HOME/iqror-web-hidden-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$HID_DIR"
  while IFS= read -r h; do [ -n "$h" ] || continue; sudo mv "$h" "$HID_DIR/"; echo "    ⚠️  $h sayt papkasidan $HID_DIR/ ga ko'chirildi (internetga ochiq edi)"; done <<< "$HIDDEN"
  sudo chown -R "$(id -un)": "$HID_DIR" 2>/dev/null || true
fi
# nginx xavfsizlik qo'shimchasi (.git/.env/*.bak — 404, server_tokens off): fayl joylanadi; server{} blokiga «include» bir marta qo'lda
#   qo'shiladi (migration/deploy/nginx-security.conf boshidagi yo'riqnoma). deploy.sh nginx sozlamasini o'zgartirmaydi va qayta yuklamaydi.
if [ -d /etc/nginx ]; then
  sudo install -d -m 0755 /etc/nginx/snippets
  git show "FETCH_HEAD:migration/deploy/nginx-security.conf" > "$TMPD/ngsec" && sudo install -m 0644 "$TMPD/ngsec" /etc/nginx/snippets/iqror-security.conf
  if ! sudo grep -rqs "iqror-security.conf" /etc/nginx/sites-enabled /etc/nginx/conf.d 2>/dev/null; then
    echo "    ⚠️  nginx: «include snippets/iqror-security.conf;» sayt server{} blokida yo'q — .git/.bak himoyasi va server_tokens off ishlamaydi."
    echo "       Yo'riqnoma: $REPO/migration/deploy/nginx-security.conf (boshidagi izoh)"
  fi
fi

echo "==> 5/7 admin.html + sw.js + index.html (shim bilan) joylanmoqda..."
# Zaxira (rollback uchun) *.bak — faqat sahifa HAQIQATAN o'zgarayotganda yangilanadi: qayta ishga tushirish
#   (lock timeout, xizmat xatosidan keyin) deploydan OLDINGI nusxani yangisi bilan almashtirib yubormaydi.
put_page(){   # $1 = fayl, $2 = "shim" (Firebase importlari -> /sb)
  local f=$1 new="$TMPD/page"
  if [ "${2:-}" = shim ]; then git show "FETCH_HEAD:$f" | sed "$SHIM" > "$new"; else git show "FETCH_HEAD:$f" > "$new"; fi
  if sudo test -f "$WEB/$f" && ! sudo cmp -s "$new" "$WEB/$f"; then sudo cp "$WEB/$f" "$WEB/$f.bak"; fi
  sudo install -m 0644 "$new" "$WEB/$f"
}
put_page admin.html shim
put_page sw.js
put_page index.html shim
# Legacy sahifalar ham Supabase shim bilan (Firebase -> /sb): imtihon (o'qituvchi tanlovi),
# verify (hujjat tekshiruvi), oquv-platforma (o'quv platforma cloud-sync).
# ishga-qabul: ishga qabul (HR) — nomzod anketasi va lavozim savollari (hr_* RPC).
for f in imtihon.html verify.html oquv-platforma.html haydovchi.html ishga-qabul.html; do put_page "$f" shim; done
# Eski QR havolalari (/verify?id=...): /verify/ papkasidagi kichik sahifa /verify.html ga yo'naltiradi (nginx o'zgarmaydi).
sudo test -d "$WEB/verify" || sudo install -d -m 0755 "$WEB/verify"
put_page verify/index.html
# /admin -> /admin.html (avval /admin 404 berardi): verify/ bilan bir xil kichik yo'naltiruvchi sahifa.
sudo test -d "$WEB/admin" || sudo install -d -m 0755 "$WEB/admin"
put_page admin/index.html
# Taqdimot sahifalari (Firebase'siz — shim kerak emas). Avval bu ro'yxatda YO'Q edi: saytda iyul (a3009d3/3b30158)
#   versiyasi qolib, keyingi tuzatishlar (eski Firebase havolalari, taqdimotdagi eskirgan da'volar) hech qachon chiqmagan.
put_page taqdimot.html
put_page prezentatsiya.html
# Statik fayllar (vendor/ kutubxonalar — supabase-js, KaTeX, SheetJS, QR; assets/, uploads/, manifest, ikonalar) — repo ro'yxati bo'yicha;
#   faqat O'ZGARGANI yoziladi (keraksiz Last-Modified o'zgarishi va kesh tozalanishi bo'lmasin). Avval deploy qilinmasdi.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  git show "FETCH_HEAD:$f" | sudo cmp -s - "$WEB/$f" 2>/dev/null && continue
  sudo test -d "$WEB/$(dirname "$f")" || sudo install -d -m 0755 "$WEB/$(dirname "$f")"
  put_page "$f"
done < <(git ls-tree -r --name-only FETCH_HEAD -- vendor assets uploads manifest.json icon-192.png icon-512.png)
# Markerlar (deploy landdi-mi?):
grep -q iqror_pay_outbox "$WEB/admin.html" || { echo "❌ admin.html deploy landmadi"; exit 1; }
grep -q "apply_payment"  "$WEB/admin.html" || { echo "❌ admin.html eski (apply_payment yo'q)"; exit 1; }
grep -q kab-subjbars     "$WEB/index.html" || { echo "❌ index.html deploy landmadi"; exit 1; }
grep -q "/sb/firebase-firestore.js" "$WEB/verify.html" || { echo "❌ verify.html shim landmadi"; exit 1; }
grep -q "verify_doc" "$WEB/verify.html" || { echo "❌ verify.html eski (verify_doc — token bilan tekshiruv yo'q)"; exit 1; }
grep -q "child_card" "$WEB/index.html" || { echo "❌ index.html eski (child_card — kabinet o'rni yo'q)"; exit 1; }
# D6: ommaviy o'quvchi ro'yxati (students_public) sahifalarda qolmasin — u bazada endi yo'q (public-close.sql).
if grep -q "students_public" "$WEB/index.html" "$WEB/verify.html"; then echo "❌ index.html/verify.html hali ommaviy o'quvchi ro'yxatini o'qiydi (students_public)"; exit 1; fi
grep -q "verify.html" "$WEB/verify/index.html" || { echo "❌ verify/index.html (eski QR yo'naltirish) landmadi"; exit 1; }
grep -q "update_bus_position" "$WEB/haydovchi.html" || { echo "❌ haydovchi.html deploy landmadi"; exit 1; }
grep -q "/sb/firebase-firestore.js" "$WEB/haydovchi.html" || { echo "❌ haydovchi.html shim landmadi"; exit 1; }
grep -q "getBusRoutes" "$WEB/index.html" || { echo "❌ index.html eski (avtobus yo'q)"; exit 1; }
grep -q "hr_submit" "$WEB/ishga-qabul.html" || { echo "❌ ishga-qabul.html deploy landmadi"; exit 1; }
grep -q "/sb/firebase-firestore.js" "$WEB/ishga-qabul.html" || { echo "❌ ishga-qabul.html shim landmadi"; exit 1; }
grep -q "renderHrRecruit" "$WEB/admin.html" || { echo "❌ admin.html eski (Ishga qabul bo'limi yo'q)"; exit 1; }

echo "==> 6/7 Xizmatlar qayta ishga tushmoqda..."
while IFS=: read -r wd own grp; do
  [ -n "$wd" ] || continue
  echo "    xizmatlar kodi $wd dan ishlaydi — server kodi o'sha yerga ham yozilmoqda (config.json tegilmaydi)"
  # Yo'q yuqori papkalar (birinchi marta: auth/, sb/) — root sifatida, payments/ egasi nomiga yaratiladi (aks holda egasi
  #   root'ga tegishli /opt/iqror ichida papka yarata olmay deploy yarim yo'lda to'xtardi).
  for d in ai-assistant payments server sb auth sheets; do sudo test -d "$wd/$d" || sudo install -d -o "$own" -g "$grp" -m 0755 "$wd/$d"; done
  # Fayl ruxsatlari ARXIVDAGIdek (0644/0755) — tizim umask'iga bog'liq emas (UMASK 027'da 0640 bo'lib, xizmat kodni o'qiy olmasdi).
  #   `tar -C` papkani ochadi (o'qish huquqi kerak) — 0751 root:root /opt/iqror'da 2-bosqich o'tib, shu yerda yiqilardi.
  #   cd bilan faqat kirish (x) kerak — 2-bosqichdagi tekshiruv bilan AYNAN bir xil.
  if ! git -c tar.umask=0022 archive FETCH_HEAD ai-assistant payments server sb auth sheets \
      | sudo -u "#$own" sh -c 'cd "$1" && exec tar -x --no-same-owner --same-permissions --no-overwrite-dir' _ "$wd"; then
    echo "❌ $wd ga kod yozishda xato (yuqoridagi tar xabarlari). Baza va sayt allaqachon YANGI; xizmatlar qayta"
    echo "   ishga tushirilMADI (eski kod ishlab turibdi). Sababni tuzatib, deploy'ni qayta ishga tushiring."; exit 1
  fi
done <<< "$SYNC"
# Node paketlari: 2-bosqichda tayyorlangan yangi node_modules ishlab turganining o'rniga (bitta papka ichida rename — bir zumda),
#   so'ng joyida tekshiriladi (versiyalar = lockfile). Xato bo'lsa — xizmatlar qayta ishga tushirilMAYDI (XIZMATLARDAN OLDIN).
while IFS=: read -r d own sha; do
  [ -n "$d" ] || continue
  as_owner "$own" rm -rf "$d/.iqror-npm.old" 2>/dev/null || sudo rm -rf "$d/.iqror-npm.old"
  if ! as_owner "$own" sh -c 'cd "$1" && { [ ! -e node_modules ] && [ ! -L node_modules ] || mv node_modules .iqror-npm.old; } && mv .iqror-npm.new/node_modules node_modules' _ "$d"; then
    echo "❌ $d: yangi node paketlarini joyiga qo'yib bo'lmadi. Baza va sayt allaqachon YANGI; xizmatlar qayta ishga tushirilMADI —"
    echo "   sababni tuzatib, deploy'ni qayta ishga tushiring."; exit 1
  fi
  as_owner "$own" rm -rf "$d/.iqror-npm.old" "$d/.iqror-npm.new" 2>/dev/null || sudo rm -rf "$d/.iqror-npm.old" "$d/.iqror-npm.new" || true
  if git show "FETCH_HEAD:${d##*/}/package-lock.json" | as_owner "$own" "$NODE_BIN" -e "$NM_CHECK" "$d" "$sha" > "$TMPD/nmc" 2>&1; then
    echo "    ✓ $d/node_modules: $(cat "$TMPD/nmc") — lockfile bo'yicha"
  else echo "❌ $d/node_modules lockfile'ga mos emas: $(head -c 300 "$TMPD/nmc") — xizmatlar qayta ishga tushirilMADI"; exit 1; fi
done <<< "$STAGED"
STAGED=""
bad=0
if [ -n "$SERVICES" ]; then
  sudo systemctl restart $SERVICES || true
  # Holat 2 s'da bir marta emas: 5 s kutiladi va avtomatik qayta ishga tushishlar (NRestarts) sanaladi — ishga
  #   tushib, bir necha soniyadan keyin yiqiladigan xizmat ham ushlanadi.
  declare -A nr0; for svc in $SERVICES; do nr0[$svc]=$(systemctl show -p NRestarts --value "$svc" 2>/dev/null || echo 0); done
  sleep 5
  for svc in $SERVICES; do
    st=$(systemctl is-active "$svc" || true); nr=$(systemctl show -p NRestarts --value "$svc" 2>/dev/null || echo 0)
    [ "${nr:-0}" = "${nr0[$svc]:-0}" ] || st="$st (qayta-qayta yiqilmoqda)"
    echo "    $svc: $st"; [ "$st" = "active" ] || bad=1
  done
fi
if [ "$bad" = "1" ]; then
  echo "❌ Xizmat(lar) ishga tushmadi. Log: sudo journalctl $(for s in $SERVICES; do printf -- '-u %s ' "$s"; done)-n 50 --no-pager"; exit 1
fi
# To'lovchi matnidagi maxfiy kod (migration/payer-code-mask.sql): 3/7 (zanjir) va yuqoridagi qayta ishga tushirish oralig'ida ESKI
#   to'lov serveri yozgan matnda kod yashirilmagan bo'lishi mumkin — yangi server ishlayotganda tuzatish yana bir marta: o'z
#   tranzaksiyasida, zanjir kabi (iqror.migrating — o'zgarishlar tarixiga yozilmaydi; lock_timeout). Bajarilmasa — faqat ogohlantirish
#   (deploy to'xtamaydi; keyingi deploy zanjiri baribir tuzatadi).
PAYFIX_SQL="\\set ON_ERROR_STOP on
set lock_timeout = '20s';
begin;
set local iqror.migrating = '1';
select app.payer_codes_fix_notice();
commit;"
if printf '%s\n' "$PAYFIX_SQL" | sudo docker exec -i "$DB_CONT" psql -U postgres -d postgres -q >"$TMPD/payfix.log" 2>&1; then
  echo "    ✓ to'lovchi matni qayta tekshirildi (eski server oralig'i — app.payer_codes_fix)"
  grep -E "OGOHLANTIRISH" "$TMPD/payfix.log" | sed -E 's/^.*NOTICE: +/    ⚠️  /' || true
else
  echo "⚠️  To'lovchi matnidagi kodlarni qayta tekshirish bajarilmadi (deploy davom etadi): $(grep -E 'ERROR|FATAL|could not' "$TMPD/payfix.log" | tail -1 || true)"
  echo "   Qo'lda: sudo docker exec -i $DB_CONT psql -U postgres -d postgres -c \"begin; set local iqror.migrating = '1'; select app.payer_codes_fix_notice(); commit;\""
fi

echo "==> 7/7 Baza holati tekshiruvi (prod == repo'dagi kanonik holat?)..."
# Vaqtinchalik bazada kanonik holatni quradi va jonli bazaga SOLISHTIRADI (jonli bazaga hech narsa yozmaydi).
#   Farq bo'lsa (masalan repo'da yo'q eski RLS policy) — ogohlantiradi; deployni to'xtatmaydi, lekin yakuniy
#   xabar ✅ emas, ⚠️ bo'ladi (🔴/🟠 qatorlarni qo'lda hal qiling).
vrc=0; DB_CONT="$DB_CONT" bash "$REPO/migration/verify-db.sh" || vrc=$?

echo ""
if [ "$vrc" = 0 ]; then
  echo "✅ Deploy tugadi (SQL + /sb + admin.html + sw.js + index.html + xizmatlar). Saytda Ctrl+Shift+R bilan yangilang."
else
  echo "⚠️ Deploy tugadi (SQL + /sb + sahifalar + xizmatlar), LEKIN 7/7 baza tekshiruvi $([ "$vrc" = 2 ] && echo "FARQ topdi" || echo "bajarilmadi") —"
  echo "   yuqoridagi 🔴/🟠 qatorlarni ko'rib chiqing, so'ng: bash ~/iqror-repo/migration/verify-db.sh"
fi
