#!/usr/bin/env bash
# =====================================================================
# Iqror — bitta buyruq bilan deploy.
#   Ishlatish:  bash ~/iqror-repo/deploy.sh                    (sudo'SIZ — oddiy foydalanuvchi sifatida)
#               bash ~/iqror-repo/deploy.sh <40 belgili commit>  yoki  DEPLOY_SHA=<commit> bash …  — AYNAN shu versiya
#   Berilmasa — branch'ning ishga tushirilgan paytdagi oxirgi commit'i; deploy tugaguncha o'zgarmaydi (keyin push qilingani joylanmaydi).
# Bajaradi: kod yangilash (deploy.sh O'ZINI ham) + xizmatlar kodi papkasidagi node paketlari (repo'dagi package-lock.json bo'yicha,
#   `npm ci`) + SQL migratsiya (kanonik run-all.sql, BITTA tranzaksiyada) + frontend (admin.html + sw.js + index.html + /sb shimlar)
#   + xizmatlar + kunlik zaxira skriptining root nusxasi + baza holati tekshiruvi (prod == repo'dagi kanonik holat?).
# config.json (maxfiy kalitlar) va sb/sb-config.js gitignore — TEGILMAYDI.
# XATO BO'LSA — DARHOL to'xtaydi (jim qisman deploy YO'Q). Xizmat kod papkasi (/opt/iqror) yozib bo'lmasa yoki node paketlari
#   o'rnatilmasa, yangi kod sinov portida ishga tushmasa — bazaga va saytga TEGISHDAN OLDIN to'xtaydi. Yangi xizmat baribir sog'lom
#   bo'lmasa — server kodi O'ZI oldingi versiyaga qaytariladi (baza hech qachon o'zi qaytarilmaydi). Qo'lda qaytarish: migration/deploy/rollback.sh.
# =====================================================================
set -euo pipefail
BRANCH="claude/iqror-med-school-impl-iqdntl"
REPO="$HOME/iqror-repo"
WEB="/var/www/iqror"
DB_CONT="${DB_CONT:-supabase-db}"
# sudo bilan EMAS: `sudo bash deploy.sh` HOME=/root qiladi (repo topilmaydi), `sudo -E` esa butun deploy'ni root qilib, repo'da
#   root egali fayllar qoldiradi. (Serverga to'g'ridan-to'g'ri root bo'lib kirilgan bo'lsa — SUDO_USER yo'q — mumkin.)
if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  echo "❌ deploy.sh'ni sudo'SIZ ishga tushiring: bash ~/iqror-repo/deploy.sh   (kerakli joylarda o'zi sudo so'raydi)"; exit 1
fi
cd "$REPO" 2>/dev/null || { echo "❌ $REPO topilmadi. deploy.sh'ni sudo'SIZ ishga tushiring: bash ~/iqror-repo/deploy.sh"; exit 1; }

echo "==> 1/7 Kod yangilanmoqda (git)..."
# Joylanadigan versiya BIR MARTA aniqlanadi (REL — to'liq commit raqami) va hamma bosqich shu bilan ishlaydi. full-deploy.sh uni
#   IQROR_REL bilan beradi (oldindan tekshirilgan va zaxirasi olingan versiya) — qayta «git fetch» yo'q.
WANT="${DEPLOY_SHA:-${1:-}}"; REL="${IQROR_REL:-}"
if [ -n "$REL" ]; then REL=$(git rev-parse --verify -q "$REL^{commit}") || { echo "❌ IQROR_REL commit'i topilmadi — deploy BOSHLANMADI"; exit 1; }
else
  git fetch origin "$BRANCH"
  # lib.sh hali eski bo'lishi mumkin (faqat deploy.sh yangilangan) — jonli branch'dagi nusxadan o'qiladi.
  . <(git show FETCH_HEAD:migration/deploy/lib.sh)
  release_pin "$WANT" "$BRANCH" || exit 1
fi
git log -1 --format='    versiya: %H %s' "$REL"
. <(git show "$REL:migration/deploy/lib.sh")
deploy_lock || exit 1
# deploy.sh O'ZINI ham yangilaydi: diskdagi nusxa shu versiyadagidan farq qilsa — yangisini olib, QAYTA ishga
#   tushadi. (Eski deploy.sh eski migratsiya ro'yxati bilan ishlab, yangi migratsiyani o'tkazib yuborishining
#   oldini oladi — masalan avvalgi PGRST204 holati.) IQROR_DEPLOY_REEXEC cheksiz aylanishdan saqlaydi.
if [ "${IQROR_DEPLOY_REEXEC:-}" != "1" ] && ! git diff --quiet "$REL" -- deploy.sh 2>/dev/null; then
  echo "    deploy.sh yangilandi — yangi versiya bilan qayta ishga tushirilmoqda..."
  git checkout "$REL" -- deploy.sh
  IQROR_REL="$REL" IQROR_DEPLOY_REEXEC=1 exec bash "$REPO/deploy.sh"
fi
# Migratsiya va deploy skriptlari — hozir; server kodi (ai-assistant, payments, server, sb, auth, sheets) — 6-bosqichda, sinovdan
#   o'tgach: xizmat repo'ning o'zidan ishlasa ham, deploy to'xtagan holda diskda eski kod qoladi. config.json/sb-config.js tegilmaydi (gitignore).
git checkout "$REL" -- migration
# Vaqtinchalik fayllar — har ishga tushishda YANGI shaxsiy papkada. (Avval qat'iy /tmp/iqror-sql.log edi: avvalgi
#   `sudo` ishga tushirishdan qolgan root egali fayl soxta «migratsiya xato» ko'rsatardi.) Faqat yo'li chiqishda
#   aytilganda (SQL xatosi — KEEP=1) qoldiriladi, aks holda o'chiriladi.
TMPD=$(mktemp -d "${TMPDIR:-/tmp}/iqror-deploy.XXXXXX")
SQL_LOG="$TMPD/sql.log"; KEEP=0; mkdir "$TMPD/web"
SINOVD=$(mktemp -d "${TMPDIR:-/tmp}/iqror-sinov.XXXXXX"); chmod 755 "$SINOVD"   # yangi server kodini sinash uchun (sirsiz; xizmat foydalanuvchisi o'qiydi)
# 2-bosqichda tayyorlangan, 6-bosqichda joyiga qo'yilmagan (deploy yarim yo'lda to'xtagan) yangi node paketlari papkalari — o'chiriladi.
STAGED=""   # "papka:uid:lockfile-izi" qatorlari
#   (set -e trap ichida ham amal qiladi — funksiya HAR DOIM 0 qaytaradi, aks holda muvaffaqiyatli deploy 1 kodi bilan tugardi.)
stage_cleanup(){ local d u s; while IFS=: read -r d u s; do [ -z "$d" ] || as_owner "$u" rm -rf "$d/.iqror-npm.new" 2>/dev/null || sudo rm -rf "$d/.iqror-npm.new" 2>/dev/null || true; done <<< "$STAGED"; return 0; }
# RB_T — deploy'dan oldingi arxivlar vaqti; PUB=1 — sayt yoki server kodi almashtirila boshlagan: xatoda bitta qaytarish buyrug'i chiqadi.
RB_T="${IQROR_RB_T:-}"; PUB=0
rb_hint(){ [ "$1" = 0 ] || [ "$PUB" = 0 ] || printf '%s\n' "   Sayt va server kodini deploy'dan OLDINGI holatga qaytarish (baza o'zgarmaydi):" "     bash $REPO/migration/deploy/rollback.sh $RB_T"; }
trap 'rc=$?; stage_cleanup || true; rb_hint "$rc"; rm -rf "${SINOVD:?}"; [ "$KEEP" = 1 ] || rm -rf "$TMPD"; exit $rc' EXIT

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
CODE_DIRS=$(git ls-tree -r -t "$REL" ai-assistant payments server sb auth sheets | awk '$2=="tree"{print $4}')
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
NPM_SUBS=$(git ls-tree -r --name-only "$REL" -- ai-assistant payments server auth sheets | sed -n 's#^\([^/]*\)/package-lock\.json$#\1#p')
NPM_T="$SYNC"; [ "$REPO_USED" = 1 ] && NPM_T="$NPM_T$REPO_REAL:$(id -u):$(id -g)"$'\n'
# Tekshiruv (stdin — $REL'dagi package-lock.json; $1 — papka; $2 — lockfile izi yoki «-»): har to'g'ridan-to'g'ri paketning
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
      sha=$({ git show "$REL:$sub/package.json" 2>/dev/null || true; git show "$REL:$sub/package-lock.json"; } | sha256sum | cut -c1-64)
      if git show "$REL:$sub/package-lock.json" | as_owner "$own" "$NODE_BIN" -e "$NM_CHECK" "$d" "$sha" > "$TMPD/nmc" 2>&1; then
        echo "    ✓ $d: node paketlari lockfile bo'yicha ($(cat "$TMPD/nmc"))"; continue
      fi
      echo "    $d: node paketlari o'rnatiladi (npm ci, lockfile) — $(head -c 300 "$TMPD/nmc")"
      if [ -z "$NPM_BIN" ]; then echo "❌ npm topilmadi (Node.js bilan birga keladi — RESTORE.md §2). Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1; fi
      if [ "${NODE_MAJOR:-0}" -lt 22 ] 2>/dev/null; then
        if [ "${IQROR_ALLOW_OLD_NODE:-}" != 1 ]; then
          echo "❌ Node $("$NODE_BIN" -v 2>/dev/null) — @supabase/supabase-js $(git show "$REL:$sub/package-lock.json" | "$NODE_BIN" -e 'const L=JSON.parse(require("fs").readFileSync(0,"utf8"));console.log((L.packages["node_modules/@supabase/supabase-js"]||{}).version||"?")') Node 22+ ni talab qiladi."
          echo "   Avval Node'ni yangilang: bash $REPO/migration/deploy/node-upgrade.sh   so'ng deploy'ni qayta ishga tushiring. Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1
        fi
        echo "⚠️  Node $("$NODE_BIN" -v 2>/dev/null) — 22 dan eski (IQROR_ALLOW_OLD_NODE=1): paketlar baribir o'rnatiladi"
      fi
      sudo test -d "$d" || sudo install -d -o "$own" -g "$grp" -m 0755 "$d"
      STAGED="$STAGED$d:$own:$sha"$'\n'
      { as_owner "$own" rm -rf "$stg" && as_owner "$own" mkdir -m 0755 "$stg" \
        && git show "$REL:$sub/package.json" | as_owner "$own" sh -c 'cat > "$1"' _ "$stg/package.json" \
        && git show "$REL:$sub/package-lock.json" | as_owner "$own" sh -c 'cat > "$1"' _ "$stg/package-lock.json"; } \
        || { echo "❌ $stg yaratib bo'lmadi (egasi uid $own) — deploy BOSHLANMADI (baza va sayt o'zgarmadi)"; exit 1; }
      if ! as_owner "$own" env "${NPM_ENV[@]}" "HOME=$stg/.home" "npm_config_cache=$stg/.cache" \
             sh -c 'cd "$1" && exec "$2" ci --omit=dev --ignore-scripts --no-audit --no-fund --loglevel=warn' _ "$stg" "$NPM_BIN" > "$TMPD/npm.log" 2>&1; then
        echo "❌ $d: npm ci xato (lockfile — $sub/package-lock.json). Ishlab turgan paketlar va xizmatlar O'ZGARMADI."
        tail -n 15 "$TMPD/npm.log" | sed 's/^/     | /'
        echo "   Sabab odatda — internet / registry.npmjs.org ga ulanish yoki diskda joy. Tuzatib, deploy'ni qayta ishga tushiring."
        echo "   Deploy BOSHLANMADI (baza va sayt o'zgarmadi)."; exit 1
      fi
      if ! git show "$REL:$sub/package-lock.json" | as_owner "$own" "$NODE_BIN" -e "$NM_CHECK" "$stg" - > "$TMPD/nmc" 2>&1; then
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

# YANGI SERVER KODI — BAZAGA TEGISHDAN OLDIN SINALADI: (1) node --check hamma faylda; (2) har yoqilgan xizmat vaqtinchalik papkada, HAQIQIY
#   config.json va yangi node paketlari bilan, o'z foydalanuvchisi nomidan ishga tushiriladi va /health javobi kutiladi. Sinov tashqariga
#   ulana olmaydi, faylga yozmaydi va jonli portni band qilmaydi (migration/deploy/sinov-ishga.cjs). Yiqilsa — deploy BOSHLANMAYDI: ilgari
#   bunday xato baza va sayt yangilangandan KEYIN bilinib, kirish va to'lov to'xtab qolardi. O'tkazib yuborish (faqat zarurat): IQROR_SINOVSIZ=1.
if [ "${IQROR_SINOVSIZ:-}" = 1 ]; then echo "⚠️  yangi server kodi sinalmadi (IQROR_SINOVSIZ=1)"
elif [ -n "$NODE_BIN" ] && [ -n "$NPM_T" ]; then
  n=0
  while IFS=: read -r wd own grp; do
    [ -n "$wd" ] || continue
    n=$((n + 1)); SD="$SINOVD/$n"; mkdir -m 755 "$SD"
    git -c tar.umask=0022 archive "$REL" $SRV_SUBS migration/deploy/sinov-ishga.cjs | tar -x -C "$SD"
    synerr=$(cd "$SD" && find ai-assistant payments server auth sheets -type f \( -name '*.cjs' -o -name '*.js' \) ! -name '*.test.*' -print0 | xargs -0 -r -n 1 -P 4 sh -c '"$0" --check "$1" 2>&1 || echo "SINTAKSIS: $1"' "$NODE_BIN" | tail -n 12)
    case "$synerr" in *SINTAKSIS:*)
      echo "❌ Yangi server kodida sintaksis xato — deploy BOSHLANMADI (baza, sayt va xizmatlar o'zgarmadi):"; printf '%s\n' "$synerr" | sed 's/^/     | /'; exit 1;; esac
    for sub in $SRV_SUBS; do   # yangi paketlar tayyorlangan bo'lsa — ular, aks holda o'rnatilgani; sozlama — haqiqiysi (faqat havola)
      if sudo test -d "$wd/$sub/.iqror-npm.new/node_modules"; then ln -s "$wd/$sub/.iqror-npm.new/node_modules" "$SD/$sub/node_modules"
      elif sudo test -d "$wd/$sub/node_modules"; then ln -s "$wd/$sub/node_modules" "$SD/$sub/node_modules"; fi
      if sudo test -e "$wd/$sub/config.json"; then ln -s "$wd/$sub/config.json" "$SD/$sub/config.json"; fi
    done
    for svc in $SERVICES; do
      case " $(code_dir_of "$svc") " in *" $wd "*) ;; *) continue;; esac
      case "$svc" in iqror-auth) run="auth/index.cjs";; iqror-pay) run="payments/index.cjs";; iqror-ai) run="ai-assistant/index.cjs serve";; *) continue;; esac
      if as_owner "$own" timeout 40 "$NODE_BIN" -r "$SD/migration/deploy/sinov-ishga.cjs" "$SD/"$run > "$TMPD/sinov.log" 2>&1; then echo "    ✓ $svc: yangi kod sinov portida ishga tushdi (/health)"
      elif [ -n "$(systemctl show -p Environment --value "$svc" 2>/dev/null || true)$(systemctl show -p EnvironmentFiles --value "$svc" 2>/dev/null || true)" ]; then
        echo "⚠️  $svc: sinov portida ishga tushmadi, lekin unit'da Environment= bor (sinovda u berilmaydi) — davom etiladi: $(tail -n 2 "$TMPD/sinov.log" | cut -c1-200 | tr '\n' ' ')"
      else
        echo "❌ $svc: yangi versiya ishga tushmaydi — deploy BOSHLANMADI (baza, sayt va xizmatlar o'zgarmadi):"
        { grep -m 2 -E 'Error|❌' "$TMPD/sinov.log" || true; tail -n 6 "$TMPD/sinov.log"; } | cut -c1-300 | sed 's/^/     | /'; exit 1
      fi
    done
  done <<< "$NPM_T"
fi

# YANGI SAHIFALAR — bazaga tegishdan OLDIN to'liq tayyorlanadi va belgilari tekshiriladi (joylash — 4–5-bosqichda, bir zumda).
N="$TMPD/web"; WEB_LIST=$(web_files)
while IFS='|' read -r f k; do [ -n "$f" ] || continue; mkdir -p "$N/$(dirname "$f")"; web_file "$f" "$k" > "$N/$f"; done <<< "$WEB_LIST"
marker(){ grep -q -- "$2" "$N/$1" || { echo "❌ $1: $3 — deploy BOSHLANMADI (baza va sayt o'zgarmadi)"; exit 1; }; }
marker sb/firebase-firestore.js "function rpc" "/sb shim eski (rpc yo'q)"
marker sb/firebase-firestore.js "function createDoc" "/sb shim eski (createDoc yo'q — admin.html yuklanmaydi)"
marker admin.html iqror_pay_outbox "eski versiya"
marker admin.html apply_payment "eski (apply_payment yo'q)"
marker admin.html renderHrRecruit "eski (Ishga qabul bo'limi yo'q)"
marker index.html kab-subjbars "eski versiya"
marker index.html child_card "eski (child_card — kabinet o'rni yo'q)"
marker index.html getBusRoutes "eski (avtobus yo'q)"
marker verify.html verify_doc "eski (verify_doc — token bilan tekshiruv yo'q)"
marker verify/index.html verify.html "eski QR yo'naltirish yo'q"
marker haydovchi.html update_bus_position "eski versiya"
marker ishga-qabul.html hr_submit "eski versiya"
for f in verify.html haydovchi.html ishga-qabul.html; do marker "$f" "/sb/firebase-firestore.js" "/sb shim qo'yilmagan"; done
# D6: ommaviy o'quvchi ro'yxati (students_public) sahifalarda qolmasin — u bazada endi yo'q (public-close.sql).
if grep -q "students_public" "$N/index.html" "$N/verify.html"; then echo "❌ index.html/verify.html hali ommaviy o'quvchi ro'yxatini o'qiydi (students_public) — deploy BOSHLANMADI"; exit 1; fi
# /sb/_core.js saytdagi kutubxonani (../vendor/…) import qilsa — u ham shu versiyada bo'lishi shart.
while IFS= read -r f; do [ -s "$N/$f" ] || { echo "❌ sb/_core.js import qiladigan $f bu versiyada yo'q — deploy BOSHLANMADI"; exit 1; }; done < <(sed -n 's#^import .* from ["'"'"']\.\./\(vendor/[A-Za-z0-9._/-]*\)["'"'"'].*#\1#p' "$N/sb/_core.js")
echo "    ✓ sahifalar tayyor ($(printf '%s\n' "$WEB_LIST" | wc -l) fayl)"

# KUNLIK ZAXIRA SKRIPTI — ROOT NUSXASI (audit 2026-12-17, R10-7). Root cron'i repo'dagi migration/deploy/backup.sh'ni ishlatsa — uni
#   oddiy (deploy) foydalanuvchi yoki npm o'rnatish skripti o'zgartirib, kod tunda ROOT bo'lib ishlab ketardi. Endi cron
#   $BKBIN ni (root:root 0755) ishlatadi; u har deploy'da $REL'dagi git obyektidan (ishchi papkadagi fayldan emas) yangilanadi.
#   Root crontab'da eski yo'l bilan FAOL qator bo'lsa — faqat YO'LI almashtiriladi (vaqt, O'ZGARUVCHI=qiymat sozlamalari va log
#   yo'naltirish saqlanadi; izohga olingan qator va boshqa qatorlar tegilmaydi; qayta ishga tushirishda o'zgarmaydi). Xato — faqat
#   ogohlantirish (deploy davom etadi). Cron qatorini o'rnatish (yo'q bo'lsa) — full-deploy.sh 4/4.
BKBIN=/usr/local/sbin/iqror-backup.sh
if git show "$REL:migration/deploy/backup.sh" > "$TMPD/backup.sh" 2>/dev/null && bash -n "$TMPD/backup.sh" 2>/dev/null; then
  if sudo cmp -s "$TMPD/backup.sh" "$BKBIN" && [ "$(sudo stat -c '%u:%g:%a' "$BKBIN" 2>/dev/null)" = "0:0:755" ]; then :
  elif sudo install -D -o root -g root -m 0755 "$TMPD/backup.sh" "$BKBIN"; then echo "    ✓ kunlik zaxira skripti (root nusxa) yangilandi: $BKBIN"
  else echo "⚠️  $BKBIN yangilanmadi — kunlik zaxira eski skript bilan ishlaydi"; fi
  if ! root_cron_read; then echo "⚠️  root crontab o'qilmadi — unga TEGILMADI (qatorlar yo'qolmasin); tekshiring: sudo crontab -l"
  elif printf '%s\n' "$CUR" | grep -av '^[[:space:]]*#' | grep -aq 'migration/deploy/backup\.sh' && sudo test -x "$BKBIN"; then
    if root_cron_write "$(printf '%s\n' "$CUR" | awk -v bin="$BKBIN" '/^[[:space:]]*#/ { print; next } { gsub(/[^[:space:]]*migration\/deploy\/backup\.sh/, bin); print }')" \
       && ! printf '%s\n' "$CUR" | grep -av '^[[:space:]]*#' | grep -aq 'migration/deploy/backup\.sh'; then
      echo "    ✓ root cron: kunlik zaxira endi $BKBIN dan ishlaydi (repo'dagi fayldan emas; qatordagi sozlamalar saqlandi)"
    else echo "⚠️  root crontab'dagi zaxira qatorini $BKBIN ga o'tkazib bo'lmadi — qo'lda: migration/deploy/README.md «kunlik zaxira cron»"; fi
  fi
else echo "⚠️  migration/deploy/backup.sh ($REL) o'qilmadi yoki sintaksis xato — $BKBIN yangilanmadi"; fi
# Tashqi nusxa skriptlari — faqat o'rnatilgan bo'lsa (offsite-setup.sh) yangilanadi; o'rnatilmagan serverda hech narsa qo'shilmaydi.
for s in offsite restore; do
  sudo test -f "/usr/local/sbin/iqror-$s.sh" || continue
  if git show "$REL:migration/deploy/$s.sh" > "$TMPD/$s.sh" 2>/dev/null && bash -n "$TMPD/$s.sh" 2>/dev/null; then
    sudo cmp -s "$TMPD/$s.sh" "/usr/local/sbin/iqror-$s.sh" || { sudo install -o root -g root -m 0755 "$TMPD/$s.sh" "/usr/local/sbin/iqror-$s.sh" && echo "    ✓ tashqi nusxa skripti yangilandi: iqror-$s.sh"; } || echo "⚠️  iqror-$s.sh yangilanmadi — eski skript bilan ishlaydi"
  else echo "⚠️  migration/deploy/$s.sh ($REL) o'qilmadi — iqror-$s.sh yangilanmadi"; fi
done

# Orqaga qaytarish arxivlari (sayt va server kodi): full-deploy.sh olgan bo'lsa — o'sha, aks holda shu yerda.
if [ -z "$RB_T" ]; then RB_T=$(date +%Y%m%d_%H%M%S); rb_snapshot "$RB_T" || exit 1; echo "    ✓ deploy'dan oldingi sayt va server kodi arxivi: $BK (*$RB_T*)"; fi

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
  # migration/chain.sh — run-all.sql tartibidagi fayllarni bitta tranzaksiyali oqimga ulaydi (\ir stdin'da ishlamaydi). Avval faylga:
  #   jadvallar qulflangan paytda skript yig'ilishini kutib turilmasin.
  bash "$REPO/migration/chain.sh" > "$TMPD/chain.sql" || { echo "❌ migratsiya zanjiri yig'ilmadi — baza O'ZGARMADI."; exit 1; }
  # Sayt band bo'lsa (qulf olinmadi yoki «deadlock») — tranzaksiya bekor bo'ladi, baza o'zgarmaydi: o'zi yana urinadi.
  for try in 1 2 3; do
    sqlrc=0; sudo docker exec -i "$DB_CONT" psql -U postgres -d postgres -q < "$TMPD/chain.sql" >"$SQL_LOG" 2>&1 || sqlrc=$?
    [ "$sqlrc" = 0 ] && break
    if grep -c '^ZANJIR-YAKUNLANDI' "$SQL_LOG" >/dev/null; then echo "⚠️  zanjir qo'llandi, lekin undan keyingi (faqat o'qiydigan) tekshiruv uzildi"; sqlrc=0; break; fi
    { [ "$try" -lt 3 ] && grep -cE 'lock timeout|deadlock detected' "$SQL_LOG" >/dev/null; } || break
    echo "    ⏳ sayt hozir band ($(grep -oE 'lock timeout|deadlock detected' "$SQL_LOG" | tail -n 1)) — baza o'zgarmadi, qayta uriniladi ($try/3)"; sleep "${IQROR_RETRY_SEC:-10}"
  done
  if [ "$sqlrc" != 0 ]; then
    KEEP=1
    echo "❌ SQL migratsiya xato — tranzaksiya BEKOR qilindi, baza O'ZGARMADI."
    last=$(grep -E '^-> ' "$SQL_LOG" | tail -1 | sed 's/^-> //' || true)
    echo "   Fayl: ${last:-(birinchi fayldan oldin — baza ulanishi/konteyner xatosi)}"
    { grep -E 'ERROR|FATAL|could not|connection|Error response' "$SQL_LOG" || tail -n 3 "$SQL_LOG"; } | tail -5 || true
    if grep -qE 'lock timeout|deadlock detected' "$SQL_LOG"; then
      echo "   Sabab: sayt juda band yoki boshqa ulanish jadvalni uzoq ushlab turibdi (3 marta urinildi). Baza O'ZGARMADI —"
      echo "   tinchroq paytda shu buyruqni qayta ishga tushiring. Kim band qilgan:"
      echo "   sudo docker exec -i $DB_CONT psql -U postgres -d postgres -c \"select pid, state, now()-xact_start as age, left(query,60) from pg_stat_activity where xact_start is not null order by xact_start\""
    fi
    echo "   To'liq log: $SQL_LOG"; exit 1
  fi
  echo "    ✓ $(grep -c '^-> ' "$SQL_LOG") ta migratsiya fayli qo'llandi (bitta tranzaksiyada)"
  grep -E 'NOTICE: +qulf: ' "$SQL_LOG" | sed -E 's/^.*NOTICE: +qulf: /    qulf: /' || true   # necha urinishda qulflandi va sahifalar qancha kutdi
  # Muhim NOTICE'lar (log ichida yo'qolib ketmasin): to'qnashuv sabab qoldirilgan to'lovlar, tozalanmagan arvoh kodlar.
  grep -E "OGOHLANTIRISH|g'ayrioddiy" "$SQL_LOG" | sed -E 's/^.*NOTICE: +/    ⚠️  /' || true
else
  echo "⚠️ '$DB_CONT' konteyneri topilmadi — SQL migratsiyalarni QO'LDA ishga tushiring, so'ng qayta deploy:"
  echo "   bash $REPO/migration/chain.sh | sudo docker exec -i <baza-konteyneri> psql -U postgres -d postgres -q"
  echo "   (konteyner nomi boshqa bo'lsa: DB_CONT=<nomi> bash ~/iqror-repo/deploy.sh)"
  exit 1
fi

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
  git show "$REL:migration/deploy/nginx-security.conf" > "$TMPD/ngsec" && sudo install -m 0644 "$TMPD/ngsec" /etc/nginx/snippets/iqror-security.conf
  if ! sudo grep -rqs "iqror-security.conf" /etc/nginx/sites-enabled /etc/nginx/conf.d 2>/dev/null; then
    echo "    ⚠️  nginx: «include snippets/iqror-security.conf;» sayt server{} blokida yo'q — .git/.bak himoyasi va server_tokens off ishlamaydi."
    echo "       Yo'riqnoma: $REPO/migration/deploy/nginx-security.conf (boshidagi izoh)"
  fi
fi

echo "==> 4/7 Sayt fayllari yoniga nusxalanmoqda (sb-config.js TEGILMAYDI)..."
# 1) O'zgargan fayllar saytning o'zida vaqtinchalik nom bilan (.iqror-yangi-…) tayyorlanadi — jonli fayllarga tegilmaydi. Ruxsat ANIQ 0644:
#    sudo UMASK 027 bilan yangi faylni 0640 qilib, nginx o'qiy olmasdi (403). Faqat O'ZGARGANI (keraksiz Last-Modified va kesh tozalanishi bo'lmasin).
# 2) So'ng hammasi ketma-ket mv (rename) bilan almashtiriladi: yarim yozilgan fayl hech qachon ko'rinmaydi; tartib — avval kutubxona va
#    modullar, keyin /sb, oxirida ularni ishlatadigan sahifalar (yangi sahifa eski modul bilan ochilib qolmasin).
CHG=()
while IFS='|' read -r f k; do
  [ -n "$f" ] || continue
  sudo cmp -s "$N/$f" "$WEB/$f" 2>/dev/null || CHG+=("$f")
done <<< "$WEB_LIST"
YN=".iqror-yangi-$RB_T"
if [ "${#CHG[@]}" -gt 0 ]; then
  sudo bash -c 'set -e; n=$1 w=$2 t=$3; shift 3; for f; do d=$(dirname "$w/$f"); [ -d "$d" ] || install -d -m 0755 "$d"; install -m 0644 "$n/$f" "$d/$t-${f##*/}"; done' _ "$N" "$WEB" "$YN" "${CHG[@]}" \
    || { echo "❌ yangi sayt fayllari yozilmadi (disk?) — baza YANGI, sayt va xizmatlar ESKI (ishlayapti); sababni tuzatib, qayta ishga tushiring"; exit 1; }
fi
echo "==> 5/7 Sayt yangilanmoqda (${#CHG[@]} ta fayl o'zgargan)..."
PUB=1
# *.bak — oldingi sahifa nusxasi; faqat sahifa HAQIQATAN o'zgarayotganda yangilanadi (qayta ishga tushirish uni yangisi bilan almashtirmaydi).
if [ "${#CHG[@]}" -gt 0 ]; then
  sudo bash -c 'set -e; w=$1 t=$2; shift 2; for f; do case "$f" in *.html|sw.js) [ ! -f "$w/$f" ] || cp -f "$w/$f" "$w/$f.bak";; esac; done; for f; do mv -fT "$(dirname "$w/$f")/$t-${f##*/}" "$w/$f"; done' _ "$WEB" "$YN" "${CHG[@]}"
fi
# Repo'dan o'chirilgan modullar, avval chiqib qolgan sinov fayllari va uzilgan deploy'dan qolgan vaqtinchalik nusxalar saytdan OLINADI —
#   o'chirilmaydi, ~/iqror-web-eski-<vaqt>/ ga ko'chiriladi. Faqat assets/ da va faqat git tarixida bo'lgan nomlar (qo'lda qo'yilgan faylga
#   tegilmaydi); vendor/ — ochiq turgan sahifalar uchun qoldiriladi.
OLD_WEB=$({ git log --diff-filter=D --name-only --format= "$REL" -- assets; git ls-tree -r --name-only "$REL" -- assets | grep -E '\.test\.[cm]?js$' || true; } | sort -u | grep -vxFf <(printf '%s\n' "$WEB_LIST" | cut -d'|' -f1) || true)
ESKI="$HOME/iqror-web-eski-$RB_T"; no=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  sudo test -f "$WEB/$f" || continue
  mkdir -p "$ESKI/$(dirname "$f")"; sudo mv -fT "$WEB/$f" "$ESKI/$f" && no=$((no + 1))
done < <(printf '%s\n' "$OLD_WEB"; cd "$WEB" 2>/dev/null && sudo find . -type f -name '.iqror-yangi-*' -printf '%P\n')
if [ "$no" != 0 ]; then sudo chown -R "$(id -un)": "$ESKI" 2>/dev/null || true; echo "    ✓ saytdan $no ta keraksiz fayl olindi (repo'da yo'q yoki sinov fayli) — nusxasi $ESKI"; fi
{ sudo cmp -s "$N/admin.html" "$WEB/admin.html" && sudo cmp -s "$N/index.html" "$WEB/index.html"; } || { echo "❌ sahifalar joyiga tushmadi"; exit 1; }

echo "==> 6/7 Xizmatlar qayta ishga tushmoqda..."
git checkout "$REL" -- $SRV_SUBS   # repo'dagi server kodi (cron skriptlari yoki xizmat repo'dan ishlasa)
while IFS=: read -r wd own grp; do
  [ -n "$wd" ] || continue
  echo "    xizmatlar kodi $wd dan ishlaydi — server kodi o'sha yerga ham yozilmoqda (config.json tegilmaydi)"
  # Yo'q yuqori papkalar (birinchi marta: auth/, sb/) — root sifatida, payments/ egasi nomiga yaratiladi (aks holda egasi
  #   root'ga tegishli /opt/iqror ichida papka yarata olmay deploy yarim yo'lda to'xtardi).
  for d in ai-assistant payments server sb auth sheets; do sudo test -d "$wd/$d" || sudo install -d -o "$own" -g "$grp" -m 0755 "$wd/$d"; done
  # Fayl ruxsatlari ARXIVDAGIdek (0644/0755) — tizim umask'iga bog'liq emas (UMASK 027'da 0640 bo'lib, xizmat kodni o'qiy olmasdi).
  #   `tar -C` papkani ochadi (o'qish huquqi kerak) — 0751 root:root /opt/iqror'da 2-bosqich o'tib, shu yerda yiqilardi.
  #   cd bilan faqat kirish (x) kerak — 2-bosqichdagi tekshiruv bilan AYNAN bir xil.
  if ! git -c tar.umask=0022 archive "$REL" ai-assistant payments server sb auth sheets \
      | sudo -u "#$own" sh -c 'cd "$1" && exec tar -x --no-same-owner --same-permissions --no-overwrite-dir' _ "$wd"; then
    echo "❌ $wd ga kod yozishda xato (yuqoridagi tar xabarlari). Baza va sayt allaqachon YANGI; xizmatlar qayta"
    echo "   ishga tushirilMADI (eski kod ishlab turibdi). Sababni tuzatib, deploy'ni qayta ishga tushiring."; exit 1
  fi
done <<< "$SYNC"
# Node paketlari: 2-bosqichda tayyorlangan yangi node_modules ishlab turganining o'rniga (bitta papka ichida rename — bir zumda),
#   so'ng joyida tekshiriladi (versiyalar = lockfile). Xato bo'lsa — xizmatlar qayta ishga tushirilMAYDI (XIZMATLARDAN OLDIN).
while IFS=: read -r d own sha; do
  [ -n "$d" ] || continue
  as_owner "$own" rm -rf "$d/.iqror-npm.prev" 2>/dev/null || sudo rm -rf "$d/.iqror-npm.prev"
  # Oldingi paketlar .iqror-npm.prev da qoladi (keyingi almashtirishgacha) — server kodi qaytarilsa ular ham qaytadi (lib.sh, rb_restore_server).
  if ! as_owner "$own" sh -c 'cd "$1" && { [ ! -e node_modules ] && [ ! -L node_modules ] || { mv node_modules .iqror-npm.prev && { printf "%s\n" "$2" > .iqror-npm.prev/.iqror-qaytarish || true; }; }; } && mv .iqror-npm.new/node_modules node_modules' _ "$d" "$RB_T"; then
    echo "❌ $d: yangi node paketlarini joyiga qo'yib bo'lmadi. Baza va sayt allaqachon YANGI; xizmatlar qayta ishga tushirilMADI —"
    echo "   sababni tuzatib, deploy'ni qayta ishga tushiring."; exit 1
  fi
  as_owner "$own" rm -rf "$d/.iqror-npm.new" 2>/dev/null || sudo rm -rf "$d/.iqror-npm.new" || true
  if git show "$REL:${d##*/}/package-lock.json" | as_owner "$own" "$NODE_BIN" -e "$NM_CHECK" "$d" "$sha" > "$TMPD/nmc" 2>&1; then
    echo "    ✓ $d/node_modules: $(cat "$TMPD/nmc") — lockfile bo'yicha"
  else echo "❌ $d/node_modules lockfile'ga mos emas: $(head -c 300 "$TMPD/nmc") — xizmatlar qayta ishga tushirilMADI"; exit 1; fi
done <<< "$STAGED"
STAGED=""
if [ -n "$SERVICES" ]; then
  # Sog'lom = active, qayta-qayta yiqilmayapti va o'z portida /health javob beradi (~25 s gacha kutiladi).
  #   Hozir (eski kod bilan) ishlab turib /health'ga javob bermayotgan xizmatda (masalan port unit muhitidan) — faqat systemd holati.
  SVC_PORTS=""
  for svc in $SERVICES; do
    port=$(svc_port "$svc" "$(code_dir_of "$svc")" "${NODE_BIN:-node}")
    if [ "$port" != 0 ] && systemctl is-active --quiet "$svc" 2>/dev/null && ! curl -fsS -o /dev/null -m 4 "http://127.0.0.1:$port/health" 2>/dev/null; then echo "    ℹ️ $svc: /health ($port) hozir ham javob bermayapti — faqat systemd holati tekshiriladi"; port=0; fi
    SVC_PORTS="$SVC_PORTS $svc:$port"
  done
  sudo systemctl restart $SERVICES || true
  if ! svc_wait "$SVC_PORTS"; then
    echo "❌ Yangi versiyada xizmat(lar) sog'lom emas. Log: sudo journalctl $(for s in $SERVICES; do printf -- '-u %s ' "$s"; done)-n 50 --no-pager"
    echo "   Server kodi OLDINGI versiyaga o'zi qaytarilmoqda ($RB_T)..."
    if rb_restore_server "$RB_T" && { sudo systemctl restart $SERVICES || true; svc_wait "$SVC_PORTS"; }; then
      echo "↩️  Xizmatlar OLDINGI kod bilan ishlayapti (kirish, SMS kod va to'lov qabul qilish tiklandi). Baza va sayt — YANGI versiyada."
      echo "   Sababni tuzatib, deploy'ni qayta ishga tushiring."
    else echo "❌ Qaytarilgandan keyin ham xizmat(lar) sog'lom emas — sabab kodda bo'lmasligi mumkin (sozlama, baza, disk). Log: yuqoridagi journalctl buyrug'i"; fi
    exit 1
  fi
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
  echo "✅ Deploy tugadi — $(git log -1 --format='%h' "$REL") (SQL + /sb + admin.html + sw.js + index.html + xizmatlar). Saytda Ctrl+Shift+R bilan yangilang."
else
  echo "⚠️ Deploy tugadi (SQL + /sb + sahifalar + xizmatlar), LEKIN 7/7 baza tekshiruvi $([ "$vrc" = 2 ] && echo "FARQ topdi" || echo "bajarilmadi") —"
  echo "   yuqoridagi 🔴/🟠 qatorlarni ko'rib chiqing, so'ng: bash ~/iqror-repo/migration/verify-db.sh"
fi
