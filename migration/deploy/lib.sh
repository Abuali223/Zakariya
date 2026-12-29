# shellcheck shell=bash
# =====================================================================
# lib.sh — deploy.sh, full-deploy.sh va rollback.sh uchun umumiy funksiyalar (ALOHIDA ishga tushirilmaydi; `.` bilan ulanadi).
#   Chaqiruvchi beradi: REPO, WEB; REL — joylanadigan ANIQ commit (faqat web_files uchun).
# =====================================================================
BK="${BACKUP_DIR:-/opt/iqror/backups}"
SRV_SUBS="ai-assistant payments server sb auth sheets"   # server kodi bo'limlari — deploy, zaxira, tekshiruv va qaytarish uchun BITTA ro'yxat

# ---------- Bitta qulf: ikki deploy (yoki deploy va qaytarish) bir vaqtda ishlamasin ----------
# Sayt papkasining o'zi qulflanadi — qaysi foydalanuvchi ishga tushirsa ham bitta qulf. full-deploy.sh → deploy.sh: fd 9 meros o'tadi.
deploy_lock(){
  command -v flock >/dev/null 2>&1 || { echo "⚠️  flock topilmadi (util-linux) — parallel deploy'dan himoya yo'q"; return 0; }
  if [ "${IQROR_LOCK_FD:-}" = 9 ] && flock -n 9 2>/dev/null; then return 0; fi
  if [ -d "$WEB" ] && [ -r "$WEB" ]; then exec 9<"$WEB"; else exec 9>"$HOME/.iqror-deploy.lock"; fi
  if ! flock -n 9; then
    echo "❌ Boshqa deploy (yoki qaytarish) hozir ishlayapti — bu safargisi BOSHLANMADI, hech narsa o'zgarmadi. U tugagach qayta ishga tushiring."
    return 1
  fi
  export IQROR_LOCK_FD=9
}

# ---------- Aniq commit ----------
# $1 — so'ralgan commit (bo'sh bo'lsa — FETCH_HEAD), $2 — jonli branch. Natija: REL (40 belgi). Bir marta aniqlanadi va oxirigacha
#   o'zgarmaydi: deploy davomida branch'ga yangi commit tushsa ham u joylanmaydi.
release_pin(){
  local want=${1:-} head
  head=$(git rev-parse --verify -q 'FETCH_HEAD^{commit}') || { echo "❌ FETCH_HEAD yo'q — avval: git fetch origin $2"; return 1; }
  if [ -z "$want" ]; then REL=$head; return 0; fi
  [[ $want =~ ^[0-9a-fA-F]{40}$ ]] || { echo "❌ Commit raqami to'liq (40 belgi) bo'lishi kerak: «$want» — deploy BOSHLANMADI"; return 1; }
  REL=$(git rev-parse --verify -q "$want^{commit}") || { echo "❌ Commit topilmadi: $want — u jonli branch'da ($2) yo'q. Deploy BOSHLANMADI"; return 1; }
  if ! git merge-base --is-ancestor "$REL" "$head"; then echo "❌ Commit $want jonli branch ($2) tarixida yo'q — deploy BOSHLANMADI"; return 1; fi
  if ! git show "$REL:deploy.sh" 2>/dev/null | grep -c IQROR_REL >/dev/null; then echo "❌ Bu eski versiya aniq commit bilan joylanmaydi. Eski kodga qaytish: bash ~/iqror-repo/migration/deploy/rollback.sh --royxat"; return 1; fi
  [ "$REL" = "$head" ] || echo "    ℹ️ branch'da bundan yangiroq $(git rev-list --count "$REL..$head") ta commit bor — ular JOYLANMAYDI"
}

# ---------- Xizmat kodi papkalari ----------
# Kod papkasi egasi nomidan (papka egasi joriy foydalanuvchi bo'lsa — sudo'siz). `cd /` — egasi deploy foydalanuvchisining papkasiga
#   kira olmasligi mumkin.
as_owner(){ local u=$1; shift; if [ "$u" = "$(id -u)" ]; then (cd / && "$@"); else (cd / && sudo -u "#$u" "$@"); fi; }
# WorkingDirectory yo'q unit (masalan ExecStart=/usr/bin/node /srv/x/payments/index.cjs) — kod papkasi ExecStart'dagi absolyut
#   yo'llardan yuqoriga qarab topiladi (payments/, ai-assistant/ yoki auth/ bor papka).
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
# Xizmat ($1) kodi papkasi — absolyut yo'l; xizmat repo'ning o'zidan ishlasa — repo papkasi. Aniqlanmasa — bo'sh.
code_dir_of(){
  local wd
  wd=$(systemctl show -p WorkingDirectory --value "$1" 2>/dev/null || true); wd=${wd#!}
  if [ "$wd" = "~" ]; then wd=$(getent passwd "$(systemctl show -p User --value "$1" 2>/dev/null)" | cut -d: -f6); fi
  [ -n "$wd" ] || wd=$(exec_code_dir "$1")
  case "$wd" in /*) ;; *) return 0;; esac
  wd=$(realpath -m "$wd")
  case "$wd/" in "$(realpath -m "$REPO")/"*) wd=$(realpath -m "$REPO");; esac
  if sudo test -d "$wd/payments" || sudo test -d "$wd/ai-assistant" || sudo test -d "$wd/auth"; then echo "$wd"; fi
  return 0
}
# Xizmatlar ishlaydigan papkalar ro'yxati (takrorsiz); $1 = repo — xizmat repo'ning o'zidan ishlasa u ham chiqadi.
code_dirs(){
  local s wd seen=" "
  for s in iqror-ai iqror-pay iqror-auth iqror-sheets; do
    systemctl cat "$s" >/dev/null 2>&1 || continue
    [ "$(systemctl is-enabled "$s" 2>/dev/null || true)" = masked ] && continue
    wd=$(code_dir_of "$s"); [ -n "$wd" ] || continue
    if [ "$wd" = "$(realpath -m "$REPO")" ] && [ "${1:-}" != repo ]; then continue; fi
    case "$seen" in *" $wd "*) continue;; esac
    seen="$seen$wd "; echo "$wd"
  done
  return 0
}

# ---------- Deploy'dan oldingi arxivlar va qaytarish ----------
# Zaxira fayllari: noclobber (O_EXCL) bilan YANGI fayl, so'ng mv — oldindan qo'yilgan symlink orqali root boshqa faylni ustidan yozib
#   yubormaydi (zaxira papkasi xizmat foydalanuvchisi egaligidagi /opt/iqror ichida).
bk_write(){   # $1 = nishon fayl, $2 = stdout'ga arxiv chiqaradigan buyruq (root sifatida)
  sudo rm -f "$1.part"   # avvalgi uzilgan urinish qoldig'i (symlink bo'lsa — faqat o'zi o'chadi, nishoni emas)
  if sudo sh -c "set -C; umask 077; $2 > '$1.part'" && sudo mv -fT "$1.part" "$1"; then return 0; fi
  sudo rm -f "$1.part"; return 1
}
srv_arxiv(){ echo "$BK/srv_$(echo "${2#/}" | tr '/' '_')_$1.tgz"; }   # $1 = vaqt, $2 = kod papkasi
rb_snapshot(){   # $1 = vaqt: web_<vaqt>.tgz va har kod papkasi uchun srv_…_<vaqt>.tgz
  local wd dirs f d
  sudo mkdir -p "$BK"
  bk_write "$BK/web_$1.tgz" "tar -czf - -C $(dirname "$WEB") $(basename "$WEB")" || { echo "❌ Sayt zaxirasi olinmadi — deploy BOSHLANMADI."; return 1; }
  for wd in $(code_dirs repo); do
    dirs=$(for d in $SRV_SUBS; do sudo test -d "$wd/$d" && printf '%s ' "$d"; done; true)
    [ -n "$dirs" ] || continue
    f=$(srv_arxiv "$1" "$wd")
    bk_write "$f" "tar -czf - -C '$wd' --exclude=node_modules --exclude='.iqror-npm.*' $dirs" || { echo "❌ $wd zaxirasi olinmadi — deploy BOSHLANMADI."; return 1; }
  done
  # Eski web_/srv_ arxivlari (backup.sh faqat *.gz ni tozalaydi), 90 kundan eski crontab nusxalari:
  sudo find "$BK" -maxdepth 1 -type f \( -name 'web_*.tgz' -o -name 'srv_*.tgz' \) -mtime +14 -delete 2>/dev/null || true
  sudo find "$BK" -maxdepth 1 -type f -name 'crontab_*.txt' -mtime +90 -delete 2>/dev/null || true
}
# Server kodini <vaqt> arxividan qaytarish. config.json (kalitlar) QAYTARILMAYDI — deploy'dan keyin o'zgartirilgani saqlanadi. Node paketlari
#   shu deploy'da almashgan bo'lsa — oldingilari ham (yonidagi .iqror-npm.prev) joyiga qo'yiladi; yangilari o'chirilmaydi, yoniga suriladi.
rb_restore_server(){
  local t=$1 wd f d n=0 bad=0
  for wd in $(code_dirs repo); do
    f=$(srv_arxiv "$t" "$wd")
    sudo test -f "$f" || { echo "    ⚠️  $wd uchun arxiv yo'q ($f) — tegilmadi"; continue; }
    if ! sudo tar -xzf "$f" -C "$wd" --no-overwrite-dir --exclude=config.json --exclude=google-key.json; then echo "    ❌ $wd qaytarilmadi (tar xatosi)"; bad=1; continue; fi
    n=$((n + 1))
    for d in $SRV_SUBS; do
      [ "$(sudo cat "$wd/$d/.iqror-npm.prev/.iqror-qaytarish" 2>/dev/null || true)" = "$t" ] || continue
      if sudo sh -c 'cd "$1" && mv node_modules ".iqror-npm.bad-$2" && mv .iqror-npm.prev node_modules' _ "$wd/$d" "$(date +%Y%m%d%H%M%S)"; then echo "    ✓ $wd/$d: oldingi node paketlari qaytarildi"
      else echo "    ❌ $wd/$d: oldingi node paketlari qaytarilmadi"; bad=1; fi
    done
    echo "    ✓ $wd: server kodi $t dagi holatga qaytarildi (config.json tegilmadi)"
  done
  [ "$n" -gt 0 ] && [ "$bad" = 0 ]
}
rb_restore_web(){ sudo test -f "$BK/web_$1.tgz" && sudo tar -xzf "$BK/web_$1.tgz" -C "$(dirname "$WEB")" && echo "    ✓ sayt $1 dagi holatga qaytarildi"; }

# ---------- Xizmat holati ----------
svc_sub(){ case "$1" in iqror-auth) echo auth;; iqror-pay) echo payments;; iqror-ai) echo ai-assistant;; iqror-sheets) echo sheets;; esac; }
# /health porti — xizmatning config.json'idan (yo'q bo'lsa standart). $1 = xizmat, $2 = kod papkasi, $3 = node
svc_port(){
  local def
  case "$1" in iqror-auth) def=8792;; iqror-pay) def=8790;; iqror-ai) def=8791;; *) echo 0; return 0;; esac
  sudo cat "$2/$(svc_sub "$1")/config.json" 2>/dev/null | "$3" -e 'let c={};try{c=JSON.parse(require("fs").readFileSync(0,"utf8"))}catch(e){}const a=c.auth||{};const p=Number(process.argv[1]==="iqror-auth"?(a.port||c.authPort):c.port);console.log(p>0&&p<65536?p:process.argv[2])' "$1" "$def" 2>/dev/null || echo "$def"
}
svc_nr(){ local n; n=$(systemctl show -p NRestarts --value "$1" 2>/dev/null || echo 0); case "$n" in ''|*[!0-9]*) n=0;; esac; echo "$n"; }
# Qayta ishga tushirilgandan keyin: active, o'zi qayta-qayta yiqilmayapti va /health javob beradi (~25 s gacha kutadi).
#   $1 — «xizmat:port» ro'yxati (port 0 — HTTP'siz xizmat). systemd qo'lda restart'da NRestarts'ni 0 qiladi. Chiqish: 0 — hammasi sog'lom.
svc_wait(){
  local list=$1 x s p i bad="" h crash
  for i in $(seq 1 "${IQROR_HEALTH_TRIES:-10}"); do
    if [ "$i" = 1 ]; then sleep 5; else sleep 2; fi
    bad=""; crash=0
    for x in $list; do
      s=${x%%:*}; p=${x##*:}; h=1
      if [ "$p" != 0 ] && command -v curl >/dev/null 2>&1; then curl -fsS -o /dev/null -m 4 "http://127.0.0.1:$p/health" 2>/dev/null || h=0; fi
      if [ "$(systemctl is-active "$s" 2>/dev/null || true)" != active ] || [ "$(svc_nr "$s")" -gt 0 ] || [ "$h" = 0 ]; then bad="$bad $s"; fi
      if [ "$(svc_nr "$s")" -ge 2 ]; then crash=1; fi   # yiqilib-yiqilib turibdi — kutish foydasiz
    done
    if [ -z "$bad" ] || [ "$crash" = 1 ]; then break; fi
  done
  for x in $list; do
    s=${x%%:*}
    case " $bad " in *" $s "*) echo "    $s: $(systemctl is-active "$s" 2>/dev/null || true) — sog'lom emas (/health javob bermadi yoki qayta-qayta yiqilmoqda)";; *) echo "    $s: active";; esac
  done
  [ -z "$bad" ]
}

# ---------- Root crontab: «yo'q» va «o'qib bo'lmadi» farqlanadi ----------
# Natija: CUR — mazmuni; qaytadi 0 — o'qildi (yoki crontab haqiqatan yo'q), 1 — o'qib bo'lmadi: hech narsa YOZILMASIN (aks holda
#   boshqa hamma root cron qatorlari o'chib ketardi).
root_cron_read(){
  local out ef err rc=0
  ef=$(mktemp "${TMPDIR:-/tmp}/iqror-cron.XXXXXX") || return 1
  out=$(LC_ALL=C sudo crontab -l 2>"$ef") || rc=$?
  err=$(cat "$ef"); rm -f "$ef"
  if [ "$rc" = 0 ]; then CUR=$out; return 0; fi
  CUR=""
  case "$err" in *"no crontab for"*) return 0;; esac
  return 1
}
# $1 — yangi mazmun (to'liq). Avvalgi crontab $BK/crontab_<vaqt>.txt ga saqlanadi (root, 600). Yozilgach CUR qayta o'qiladi — natijani
#   chaqiruvchi CUR dan tekshiradi. (Quvur bilan emas: CUR shu qobiqda yangilanishi kerak.)
root_cron_write(){
  if [ -n "$CUR" ]; then
    printf '%s\n' "$CUR" | sudo sh -c 'umask 077; mkdir -p "$1" && cat > "$2.part" && mv -fT "$2.part" "$2"' _ "$BK" "$BK/crontab_$(date +%Y%m%d_%H%M%S_%N).txt" || return 1
  fi
  printf '%s\n' "$1" | sudo crontab - 2>/dev/null || return 1
  root_cron_read
}

# ---------- Saytga chiqadigan fayllar ----------
SHIM='s#https://www.gstatic.com/firebasejs/10.12.5#/sb#g'   # Firebase importlari -> /sb shim
# «yo'l|shim» yoki «yo'l|» — deploy.sh shu tartibda joylaydi: avval kutubxona va modullar, keyin /sb, oxirida ularni ishlatadigan sahifalar.
#   Sinov fayllari (*.test.*) saytga chiqmaydi. full-deploy.sh ham shu ro'yxatni tekshiradi.
web_files(){
  local f
  git ls-tree -r --name-only "$REL" -- vendor assets uploads manifest.json icon-192.png icon-512.png | grep -vE '\.test\.[cm]?js$' | sed 's/$/|/'
  for f in _core.js firebase-app.js firebase-auth.js firebase-firestore.js firebase-storage.js firebase-analytics.js auth-api.js name-match.js; do echo "sb/$f|"; done
  # imtihon (o'qituvchi tanlovi), verify (hujjat tekshiruvi), oquv-platforma, haydovchi, ishga-qabul (HR anketasi) — /sb shim bilan
  for f in imtihon.html verify.html oquv-platforma.html haydovchi.html ishga-qabul.html; do echo "$f|shim"; done
  # verify/ va admin/ — kichik yo'naltiruvchi sahifalar (eski QR havolalari /verify?id=…, /admin); taqdimotlar — Firebase'siz
  for f in verify/index.html admin/index.html taqdimot.html prezentatsiya.html; do echo "$f|"; done
  echo "sw.js|"; echo "index.html|shim"; echo "admin.html|shim"
}
web_file(){ if [ "$2" = shim ]; then git show "$REL:$1" | sed "$SHIM"; else git show "$REL:$1"; fi; }   # $1 = yo'l, $2 = shim | bo'sh
