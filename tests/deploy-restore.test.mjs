// tests/deploy-restore.test.mjs — deploy.sh / full-deploy.sh / backup.sh / RESTORE.md sinovlari (audit 2026-12-17, R10-1 … R10-7).
//   Skriptlarning NUSXALARI soxta sudo / systemctl / docker / npm / crontab / df / date bilan vaqtinchalik papkada ishlaydi: skriptdagi
//   barcha tizim yo'llari (/opt/iqror, /var/www, /etc/nginx, /etc/systemd/system, /var/log, /var/spool, /usr/local/sbin/iqror…)
//   sinov papkasiga ko'chiriladi, soxta sudo haqiqiy tizim yo'lini ko'rsa — to'xtaydi. Haqiqiy tizimga, tarmoqqa (npm) va bazaga
//   TEGMAYDI. Root bo'lsa, «sudo -u <papka egasi>» haqiqatan nobody foydalanuvchisiga o'tadi (setpriv) — egalik va ruxsatlar sinaladi.
//   1) R10-1/R10-2: o'chirilgan unit'lar — kod va node paketlari (lockfile, npm ci, papka EGASI nomidan), «enable --now» dan keyin
//      xizmatlar ishlaydi; qayta deploy — npm chaqirilmaydi; qo'lda o'zgartirilgan versiya / boshqa lockfile izi — qayta o'rnatiladi;
//      npm xatosi — baza va ishlab turgan paketlarga TEGMASDAN to'xtaydi.
//   2) R10-1 oxirigacha: RESTORE.md §8 tartibi — deploy.sh → enable --now → full-deploy.sh: xizmatlar active, ikkala cron o'rnatilgan.
//   3) R10-7: zaxira skriptining root nusxasi; eski cron qatori faqat YO'LI bilan almashtiriladi, takrorlanmaydi.
//   4) R10-3: backup.sh — avval tozalash, disk tekshiruvi (❌), storage: to'liq nusxa / kunlik o'zgarishlar / tiklash / saqlash soni;
//      to'liq nusxa sig'masa — o'zgarganlar + ❌; storage umuman sig'masa — baza saqlanadi + ❌.
//   5) R10-6: sirlar arxivida docker compose fayllari va kong.yml. 6) R10-2: lockfile'lar. 7) R10-4 / R10-5: RESTORE §5 filtri, pkcs7 cheklovi.
//   Ishga tushirish: node --test tests/deploy-restore.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import crypto from 'node:crypto';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const BRANCH = 'claude/iqror-med-school-impl-iqdntl';
const which = b => { const r = spawnSync('sh', ['-c', 'command -v ' + b], { encoding: 'utf8' }); return r.status === 0 ? r.stdout.trim() : ''; };
const IS_ROOT = typeof process.getuid === 'function' && process.getuid() === 0;
const SETPRIV = which('setpriv');
const GIT = which('git');
const REAL_DATE = which('date');
const REAL_DF = which('df');
const GNU_TAR = spawnSync('tar', ['--version'], { encoding: 'utf8' }).stdout.startsWith('tar (GNU tar)');
const NOBODY = (() => { const r = spawnSync('id', ['-u', 'nobody'], { encoding: 'utf8' }); return r.status === 0 ? Number(r.stdout.trim()) : null; })();
const NOGROUP = (() => { const r = spawnSync('id', ['-g', 'nobody'], { encoding: 'utf8' }); return r.status === 0 ? Number(r.stdout.trim()) : null; })();
const E2E_SKIP = (process.platform !== 'linux' || !IS_ROOT || !SETPRIV || !GIT || NOBODY == null || !GNU_TAR) && 'linux + root + setpriv + git + nobody + GNU tar kerak';
const BK_SKIP = (process.platform !== 'linux' || !GNU_TAR || !REAL_DATE || !REAL_DF) && 'linux + GNU tar kerak';

const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'iqror-c8-'));
fs.chmodSync(TMP, 0o755);   // nobody (xizmat va papka egasi o'rnida) ichkariga kira olsin
process.on('exit', () => { try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (_) {} });
const S = path.join(TMP, 'r');          // deploy sinovlari papkasi (har sinovda qaytadan; soxta origin shu yo'lni o'z ichiga oladi)
const ORIGIN = path.join(TMP, 'origin');
const HMAC = crypto.randomBytes(32).toString('hex');
let seq = 0;

// ---------------------------------------------------------------- sandbox: tizim yo'llari -> sinov papkasi
const SYS = ['/var/www', '/etc/nginx', '/etc/systemd/system', '/opt/iqror', '/var/log/', '/var/spool/', '/usr/local/sbin/iqror'];
const SYS_RX = /(^|[^A-Za-z0-9_.-])(\/var\/www|\/etc\/nginx|\/etc\/systemd|\/opt\/iqror|\/var\/log\/|\/var\/spool\/|\/usr\/local\/sbin\/iqror)/;
function sandboxText(t, root) {
  for (const p of SYS) t = t.split(p).join(root + p);   // root'da bu prefikslar yo'q — qayta almashmaydi
  const m = SYS_RX.exec(t);
  assert.ok(!m, 'nusxada haqiqiy tizim yo\'li qoldi: ' + (m && t.slice(Math.max(0, m.index - 40), m.index + 60)));
  return t;
}
const sh = (cmd, opt = {}) => spawnSync('bash', ['-c', cmd], { encoding: 'utf8', ...opt });

// ---------------------------------------------------------------- soxta buyruqlar ($root/bin; yo'llar ichiga yozilgan)
function makeFakes(root, { svcUid = null, svcGid = null } = {}) {
  const B = path.join(root, 'bin'), ST = path.join(root, 'state');
  fs.mkdirSync(B, { recursive: true }); fs.mkdirSync(ST, { recursive: true });
  fs.chmodSync(root, 0o755); fs.chmodSync(B, 0o755); fs.chmodSync(ST, 0o755);
  fs.writeFileSync(path.join(ST, 'npm.log'), ''); fs.chmodSync(path.join(ST, 'npm.log'), 0o666);
  const files = {
    sudo: `#!/bin/bash
# soxta sudo: parametrlar tashlanadi; -u <uid|nom> — root bo'lsa haqiqatan o'sha foydalanuvchi (setpriv, muhit tozalanadi — sudo kabi)
ST=${ST}; BIN=${B}
u=""; while [ $# -gt 0 ]; do case "$1" in -v) exit 0;; -n|-E|-H|-k|-S) shift;; -u) u=$2; shift 2;; -g) shift 2;; --) shift; break;; -*) shift;; *) break;; esac; done
[ $# -eq 0 ] && exit 0
for a in "$@"; do
  if printf '%s' "$a" | grep -qE "(^|[[:space:]'\\"=:;>])(/etc/|/var/www|/opt/iqror|/var/log/|/var/spool/|/usr/local/sbin/|/var/backups/|/root/)"; then
    echo "SOXTA SUDO: haqiqiy tizim yo'li rad etildi: $a" >&2; printf '%s\\n' "$a" >> "$ST/guard.log"; exit 99
  fi
done
printf '%s\\t%s\\n' "\${u:-root}" "$*" >> "$ST/sudo.log"
if [ -n "$u" ]; then
  uid=\${u#\\#}; case "$uid" in *[!0-9]*) uid=$(id -u "$uid") || exit 1;; esac
  if [ "$uid" != "$(id -u)" ]; then
    gid=$(getent passwd "$uid" | cut -d: -f4)
    exec setpriv --reuid="$uid" --regid="\${gid:-$uid}" --clear-groups env -i PATH="$BIN:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" HOME=/nonexistent "$@"
  fi
fi
exec "$@"
`,
    systemctl: `#!/bin/bash
# soxta systemctl: unit holati — ${ST}/<unit>.{installed,enabled,active}; «start» — kod bormi va node modullari xizmat foydalanuvchisi
#   nomidan (setpriv) haqiqiy require() bilan topiladimi
ST=${ST}; WD=${root}/opt/iqror; NODE=${B}/node; SVC_UID=${svcUid ?? ''}; SVC_GID=${svcGid ?? ''}
q=0; args=(); for a in "$@"; do case "$a" in --quiet|-q) q=1;; --value|--no-pager) ;; *) args+=("$a");; esac; done
set -- "\${args[@]}"
entry(){ case "$1" in iqror-auth) echo auth/index.cjs;; iqror-pay) echo payments/index.cjs;; iqror-ai) echo ai-assistant/index.cjs;; iqror-sheets) echo sheets/index.cjs;; esac; }
svc(){ if [ -n "$SVC_UID" ]; then setpriv --reuid="$SVC_UID" --regid="$SVC_GID" --clear-groups env -i PATH=/usr/bin:/bin "$@"; else "$@"; fi; }
start(){
  local u=$1 e; e=$(entry "$u"); echo "start $u" >> "$ST/systemctl.log"
  if [ -f "$WD/$e" ] && svc "$NODE" -e '
      const path = require("path"), wd = process.argv[1], u = process.argv[2];
      require(path.join(wd, "server/sb-admin.js")).makeDb({ supabaseUrl: "http://127.0.0.1:9", serviceRoleKey: "x" });
      const R = (dir, m) => require.resolve(m, { paths: [path.join(wd, dir)] });
      if (u === "iqror-auth") R("auth", "@supabase/supabase-js");
      if (u === "iqror-ai") R("ai-assistant", "@anthropic-ai/sdk");' "$WD" "$u" >> "$ST/$u.log" 2>&1; then echo active > "$ST/$u.active"
  else echo failed > "$ST/$u.active"; fi
}
cmd=\${1:-}; shift || true
case "$cmd" in
  cat) [ -f "$ST/$1.installed" ];;
  is-enabled) if [ -f "$ST/$1.enabled" ]; then [ $q = 1 ] || echo enabled; exit 0; elif [ -f "$ST/$1.installed" ]; then [ $q = 1 ] || echo disabled; exit 1; else [ $q = 1 ] || echo not-found; exit 1; fi;;
  is-active) rc=0; for u in "$@"; do s=$(cat "$ST/$u.active" 2>/dev/null || echo inactive); [ $q = 1 ] || echo "$s"; [ "$s" = active ] || rc=3; done; exit $rc;;
  is-failed) s=$(cat "$ST/$1.active" 2>/dev/null || echo inactive); [ "$s" = failed ];;
  show) p=""; u=""; while [ $# -gt 0 ]; do case "$1" in -p) p=$2; shift 2;; *) u=$1; shift;; esac; done
        case "$p" in WorkingDirectory) echo "$WD";; NRestarts) echo 0;; User) echo iqror;; ExecStart) echo "{ path=$NODE ; argv[]=$NODE $(entry "$u") ; }";; *) echo;; esac;;
  restart|start) for u in "$@"; do echo "restart $u" >> "$ST/systemctl.log"; start "$u"; done;;
  enable) now=0; for u in "$@"; do [ "$u" = --now ] && now=1; done
          for u in "$@"; do [ "$u" = --now ] && continue; touch "$ST/$u.enabled"; [ $now = 1 ] && start "$u"; done; true;;
  daemon-reload|reload|stop) true;;
  *) echo "soxta systemctl: $cmd yo'q" >&2; exit 1;;
esac
`,
    docker: `#!/bin/bash
# soxta docker: ps / exec [-i] supabase-db pg_dump|psql (chaqiruvlar — docker.log; baza yo'q, stdin o'qib tashlanadi)
ST=${ST}
case "\${1:-}" in
  ps) echo supabase-db; exit 0;;
  inspect|compose) exit 0;;
  exec) shift; i=0; [ "\${1:-}" = -i ] && { i=1; shift; }; c=$1; shift; tool=$1; shift
        [ "$c" = supabase-db ] || exit 1
        printf '%s\\t%s\\t%s\\n' "$tool" "$i" "$*" >> "$ST/docker.log"
        [ "$i" = 1 ] && cat > /dev/null
        case "$tool" in
          pg_dump) case "$*" in *"-n auth"*) [ ! -f "$ST/auth-fail" ] || exit 1;; esac
                   printf -- '--\\n-- PostgreSQL database dump (soxta: %s)\\n--\\nSELECT 1;\\n\\n--\\n-- PostgreSQL database dump complete\\n--\\n' "$*";;
          psql) if [ "$*" = "-U postgres -d postgres -q" ] && [ "$(cat "$ST/sql-fail" 2>/dev/null || echo 0)" -gt 0 ]; then
                  echo $(( $(cat "$ST/sql-fail") - 1 )) > "$ST/sql-fail"; echo "-> rls.sql"; echo "ERROR:  deadlock detected"; exit 3; fi
                case "$*" in *fin_gl_sync_night*) echo "soxta sverka";; esac;;
        esac
        exit 0;;
esac
exit 1
`,
    crontab: `#!/bin/bash
ST=${ST}; u=root
while [ $# -gt 0 ]; do case "$1" in
  -u) u=$2; shift 2;;
  -l) f="$ST/crontab.$u"; [ ! -f "$ST/crontab-broken" ] || { echo "crontab: cannot open: Input/output error" >&2; exit 1; }; [ -s "$f" ] || { echo "no crontab for $u" >&2; exit 1; }; cat "$f"; exit 0;;
  -) cat > "$ST/crontab.$u"; exit 0;;
  *) shift;; esac; done
`,
    pgrep: '#!/bin/sh\nexit 0\n',
    // soxta curl: /health — standart portdagi xizmat active bo'lsa «ok», aks holda ulanish xatosi
    curl: `#!/bin/bash
ST=${ST}; u=""
for a; do case "$a" in http://127.0.0.1:8790/health) u=iqror-pay;; http://127.0.0.1:8791/health) u=iqror-ai;; http://127.0.0.1:8792/health) u=iqror-auth;; esac; done
[ -n "$u" ] && [ "$(cat "$ST/$u.active" 2>/dev/null)" = active ] || exit 7
case " $* " in *" -o /dev/null "*) ;; *) echo ok;; esac
`,
    node: `#!/bin/sh\nexec ${process.execPath} "$@"\n`,
    // soxta npm: faqat «ci» — package-lock.json dagi har paket uchun node_modules/<nom>/package.json (versiya bilan) va kichik index.js;
    //   state/npm-fail bo'lsa — tarmoq xatosi. Har chaqiruv — npm.log (papka, uid, parametrlar).
    npm: `#!/usr/bin/env node
const fs = require('fs'), path = require('path'), ST = ${JSON.stringify(ST)};
const args = process.argv.slice(2);
fs.appendFileSync(path.join(ST, 'npm.log'), JSON.stringify({ cwd: process.cwd(), uid: process.getuid(), args }) + '\\n');
if (args[0] !== 'ci') { console.error('soxta npm: ' + args[0] + ' yo\\'q'); process.exit(1); }
if (fs.existsSync(path.join(ST, 'npm-fail'))) { console.error('npm ERR! code ECONNREFUSED\\nnpm ERR! request to https://registry.npmjs.org/@supabase%2fsupabase-js failed'); process.exit(1); }
const lock = JSON.parse(fs.readFileSync('package-lock.json', 'utf8'));
fs.rmSync('node_modules', { recursive: true, force: true });
for (const [k, v] of Object.entries(lock.packages || {})) {
  if (!k) continue;
  const d = path.join(process.cwd(), k), name = k.replace(/^.*node_modules\\//, '');
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'package.json'), JSON.stringify({ name, version: v.version, main: 'index.js' }));
  fs.writeFileSync(path.join(d, 'index.js'), name === '@supabase/supabase-js' ? 'exports.createClient = () => ({ from() { return this; }, rpc() {} });'
    : name === '@anthropic-ai/sdk' ? 'module.exports = class Anthropic {}; module.exports.default = module.exports;' : 'module.exports = {};');
}
fs.writeFileSync(path.join('node_modules', '.package-lock.json'), '{}');
console.log('added ' + (Object.keys(lock.packages || {}).length - 1) + ' packages');
`,
    df: `#!/bin/bash
f=${ST}/df-free
if [ -f "$f" ]; then echo "Filesystem 1024-blocks Used Available Capacity Mounted on"; echo "/dev/sinov 100000000 1 $(cat "$f") 1% /"; exit 0; fi
exec ${REAL_DF} "$@"
`,
    date: `#!/bin/bash
f=${ST}/date-offset
for a; do case "$a" in -d|-d*|--date|--date=*) exec ${REAL_DATE} "$@";; esac; done
if [ -f "$f" ]; then exec ${REAL_DATE} -d "@$(( $(${REAL_DATE} +%s) + $(cat "$f") ))" "$@"; fi
exec ${REAL_DATE} "$@"
`,
  };
  for (const [n, c] of Object.entries(files)) fs.writeFileSync(path.join(B, n), c, { mode: 0o755 });
  return { B, ST };
}

// ---------------------------------------------------------------- soxta origin (ishchi daraxt holati; uchta skript — sinov papkasiga)
let originBuilt = false;
function buildOrigin() {
  if (originBuilt) return;
  const ls = spawnSync('git', ['ls-files', '-co', '--exclude-standard', '-z'], { cwd: ROOT, encoding: 'utf8' });
  assert.equal(ls.status, 0, ls.stderr);
  for (const f of ls.stdout.split('\0').filter(Boolean)) {
    const src = path.join(ROOT, f);
    if (!fs.existsSync(src) || !fs.statSync(src).isFile()) continue;
    const dst = path.join(ORIGIN, f);
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(src, dst); fs.chmodSync(dst, fs.statSync(src).mode & 0o777);
  }
  for (const f of ['deploy.sh', 'migration/deploy/full-deploy.sh', 'migration/deploy/backup.sh', 'migration/deploy/lib.sh', 'migration/deploy/rollback.sh']) {
    fs.writeFileSync(path.join(ORIGIN, f), sandboxText(fs.readFileSync(path.join(ROOT, f), 'utf8'), S));
  }
  fs.rmSync(path.join(ORIGIN, 'payments/eskiz-shablon.cjs'), { force: true });   // full-deploy 4/4 Eskiz tekshiruvi tarmoqqa chiqardi
  const g = (...a) => { const r = spawnSync('git', ['-c', 'user.email=sinov@local', '-c', 'user.name=sinov', ...a], { cwd: ORIGIN, encoding: 'utf8' }); assert.equal(r.status, 0, r.stderr); };
  g('init', '-q'); g('checkout', '-q', '-b', BRANCH); g('add', '-A'); g('commit', '-q', '-m', 'sinov origin');
  originBuilt = true;
}

// ---------------------------------------------------------------- deploy sinovi papkasi
const UNITS = ['iqror-auth', 'iqror-pay', 'iqror-ai'];
function sandbox({ enabled = false, crontab = null, oldModules = null } = {}) {
  buildOrigin();
  fs.rmSync(S, { recursive: true, force: true });
  for (const d of ['home', 'tmp', 'var/www/iqror', 'etc/nginx/sites-available', 'etc/systemd/system', 'var/log', 'var/spool/cron/crontabs', 'usr/local/sbin', 'opt']) {
    fs.mkdirSync(path.join(S, d), { recursive: true });
  }
  const { ST } = makeFakes(S, { svcUid: NOBODY, svcGid: NOGROUP });
  // RESTORE.md §2.4: /opt/iqror — iqror'niki (0750), kod papkalari — iqror'niki; Supabase — root'niki
  const OPT = path.join(S, 'opt/iqror');
  fs.mkdirSync(OPT, { mode: 0o750 }); fs.chownSync(OPT, NOBODY, NOGROUP); fs.chmodSync(OPT, 0o750);
  for (const d of ['auth', 'payments', 'ai-assistant', 'server', 'sb', 'sheets']) {
    fs.mkdirSync(path.join(OPT, d), { mode: 0o755 }); fs.chownSync(path.join(OPT, d), NOBODY, NOGROUP);
  }
  for (const d of ['auth', 'payments', 'ai-assistant']) {
    const f = path.join(OPT, d, 'config.json');
    fs.writeFileSync(f, JSON.stringify({ backend: 'supabase', supabaseUrl: 'http://127.0.0.1:9', serviceRoleKey: 'sinov', anonKey: 'sinov', auth: { hmacSecret: HMAC } }), { mode: 0o600 });
    fs.chownSync(f, NOBODY, NOGROUP);
  }
  const SD = path.join(OPT, 'supabase/docker');
  fs.mkdirSync(path.join(SD, 'volumes/storage/stub'), { recursive: true });
  fs.writeFileSync(path.join(SD, '.env'), 'JWT_SECRET=sinov\n'); fs.writeFileSync(path.join(SD, 'docker-compose.yml'), 'name: supabase\n');
  fs.writeFileSync(path.join(SD, 'volumes/storage/stub/rasm.jpg'), 'jpg');
  for (const u of UNITS) {
    fs.writeFileSync(path.join(ST, u + '.installed'), '');
    if (enabled) { fs.writeFileSync(path.join(ST, u + '.enabled'), ''); fs.writeFileSync(path.join(ST, u + '.active'), 'active\n'); }
    fs.copyFileSync(path.join(ROOT, 'migration/deploy', u + '.service'), path.join(S, 'etc/systemd/system', u + '.service'));
  }
  if (crontab != null) fs.writeFileSync(path.join(ST, 'crontab.root'), crontab);
  if (oldModules) {   // qo'lda (lockfile'siz) o'rnatilgan eski paketlar — prod holati
    for (const [sub, ver] of Object.entries(oldModules)) {
      const d = path.join(OPT, sub, 'node_modules/@supabase/supabase-js');
      fs.mkdirSync(d, { recursive: true });
      fs.writeFileSync(path.join(d, 'package.json'), JSON.stringify({ name: '@supabase/supabase-js', version: ver }));
      fs.writeFileSync(path.join(d, 'index.js'), 'exports.createClient = () => ({});');
      sh(`chown -R ${NOBODY}:${NOGROUP} '${path.join(OPT, sub, 'node_modules')}'`);
    }
  }
  const REPO = path.join(S, 'home/iqror-repo');
  const c = spawnSync('git', ['clone', '-q', ORIGIN, REPO], { encoding: 'utf8' }); assert.equal(c.status, 0, c.stderr);
  const env = { ...process.env, PATH: path.join(S, 'bin') + ':' + process.env.PATH, HOME: path.join(S, 'home'), TMPDIR: path.join(S, 'tmp'), DB_CONT: 'supabase-db' };
  delete env.SUDO_USER; delete env.IQROR_DEPLOY_REEXEC;
  // sinov tarmoqqa chiqmaydi: proksi / sertifikat / npm sozlamalari kerak emas (deploy ularni npm'ga uzatadi — /root/… yo'llari soxta sudo'da rad etiladi)
  for (const k of Object.keys(env)) if (/^(https?_proxy|no_proxy|NODE_EXTRA_CA_CERTS|npm_config_|NPM_CONFIG_)/i.test(k)) delete env[k];
  const run = (script, args = []) => new Promise(resolve => {
    const p = spawn('bash', [path.join(REPO, script), ...args], { cwd: REPO, env, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    p.stdout.on('data', d => { out += d; }); p.stderr.on('data', d => { out += d; });
    const t = setTimeout(() => p.kill('SIGTERM'), 300000);
    p.on('close', code => { clearTimeout(t); resolve({ code, out }); });
  });
  const cmd = (c2) => spawnSync('bash', ['-c', c2], { cwd: REPO, env, encoding: 'utf8' });
  const read = f => { try { return fs.readFileSync(path.join(ST, f), 'utf8'); } catch (_) { return ''; } };
  const npmCalls = () => read('npm.log').split('\n').filter(Boolean).map(l => JSON.parse(l));
  const ver = (sub, pkg = '@supabase/supabase-js') => { try { return JSON.parse(fs.readFileSync(path.join(OPT, sub, 'node_modules', pkg, 'package.json'), 'utf8')).version; } catch (_) { return null; } };
  return { S, ST, OPT, SD, REPO, env, run, cmd, read, npmCalls, ver };
}
const lockVer = (sub, pkg = '@supabase/supabase-js') => JSON.parse(fs.readFileSync(path.join(ROOT, sub, 'package-lock.json'), 'utf8')).packages['node_modules/' + pkg].version;
const NPM_SUBS = ['server', 'auth', 'payments', 'ai-assistant'];
const count = (s, sub) => s.split(sub).length - 1;

// ================================================================ R10-1 / R10-2: deploy.sh va node paketlari
test('deploy.sh (R10-1/R10-2): o\'chiq unit\'lar — kod va node paketlari papka EGASI nomidan (npm ci, lockfile); xizmatlar ishga tushirilmaydi; «enable --now» — ishlaydi; qayta deploy — npm chaqirilmaydi; o\'zgartirilgan versiya / boshqa lockfile izi — qayta o\'rnatiladi', { skip: E2E_SKIP, timeout: 600000 }, async () => {
  const sb = sandbox({ enabled: false });
  let r = await sb.run('deploy.sh');
  assert.equal(r.code, 0, r.out.slice(-3000));
  assert.equal(sb.read('guard.log'), '', 'haqiqiy tizim yo\'liga urinish bo\'lmasligi kerak');
  assert.equal(count(r.out, 'kodi va node paketlari baribir yangilanadi'), 3, r.out);
  // kod — /opt/iqror ga, egasi nobody (iqror o'rnida)
  for (const f of ['auth/index.cjs', 'payments/index.cjs', 'ai-assistant/index.cjs', 'server/sb-admin.js', 'server/package-lock.json']) {
    const st = fs.statSync(path.join(sb.OPT, f));
    assert.equal(st.uid, NOBODY, f + ' egasi');
  }
  // node paketlari: lockfile versiyalari, egasi nobody, belgi bor, vaqtinchalik papka qolmagan
  for (const sub of NPM_SUBS) {
    assert.equal(sb.ver(sub), lockVer(sub), sub + ' supabase-js');
    assert.equal(fs.statSync(path.join(sb.OPT, sub, 'node_modules')).uid, NOBODY, sub + '/node_modules egasi');
    assert.ok(fs.existsSync(path.join(sb.OPT, sub, 'node_modules/.iqror-lock')), sub + ' belgi');
    assert.deepEqual(fs.readdirSync(path.join(sb.OPT, sub)).filter(x => x.startsWith('.iqror-npm')), [], sub + ' vaqtinchalik papka qoldi');
  }
  assert.equal(sb.ver('ai-assistant', '@anthropic-ai/sdk'), lockVer('ai-assistant', '@anthropic-ai/sdk'));
  let calls = sb.npmCalls();
  assert.equal(calls.length, 4, JSON.stringify(calls));
  for (const c of calls) {
    assert.equal(c.uid, NOBODY, 'npm papka egasi nomidan');
    assert.deepEqual(c.args.slice(0, 4), ['ci', '--omit=dev', '--ignore-scripts', '--no-audit']);
    assert.match(c.cwd, /\/\.iqror-npm\.new$/);
  }
  assert.match(r.out, /@supabase\/supabase-js 2\.119\.2 — lockfile bo'yicha/);
  // o'chiq xizmatlar ishga tushirilmagan; RESTORE §8: enable --now — kod va paketlar bilan ishlaydi (nobody nomidan require)
  assert.equal(sb.read('systemctl.log'), '');
  const en = sb.cmd('sudo systemctl enable --now iqror-auth iqror-pay iqror-ai && systemctl is-active iqror-auth iqror-pay iqror-ai');
  assert.equal(en.stdout.trim().split('\n').join(','), 'active,active,active', en.stdout + en.stderr + sb.read('iqror-auth.log'));
  // ikkinchi deploy: paketlar o'zgarmagan — npm chaqirilmaydi; endi yoqilgan xizmatlar qayta ishga tushadi
  r = await sb.run('deploy.sh');
  assert.equal(r.code, 0, r.out.slice(-3000));
  assert.equal(sb.npmCalls().length, 4);
  assert.equal(count(r.out, "node paketlari lockfile bo'yicha"), 4, r.out);
  assert.match(r.out, /iqror-auth: active/);
  // qo'lda o'zgartirilgan versiya (masalan kimdir npm install qilgan) — faqat o'sha papka qayta o'rnatiladi
  fs.writeFileSync(path.join(sb.OPT, 'auth/node_modules/@supabase/supabase-js/package.json'), JSON.stringify({ name: '@supabase/supabase-js', version: '2.120.1' }));
  // boshqa lockfile bilan o'rnatilgan (belgi izi boshqa)
  fs.writeFileSync(path.join(sb.OPT, 'payments/node_modules/.iqror-lock'), 'deadbeef\n');
  r = await sb.run('deploy.sh');
  assert.equal(r.code, 0, r.out.slice(-3000));
  calls = sb.npmCalls();
  assert.equal(calls.length, 6, JSON.stringify(calls));
  assert.ok(calls.slice(4).some(c => c.cwd.includes('/auth/')) && calls.slice(4).some(c => c.cwd.includes('/payments/')));
  assert.match(r.out, /@supabase\/supabase-js 2\.120\.1 \(kerak 2\.119\.2\)/);
  assert.match(r.out, /lockfile o‘zgargan/);
  assert.equal(sb.ver('auth'), lockVer('auth'));
});

test('deploy.sh (R10-2): npm xatosi — bazaga va saytga TEGMASDAN to\'xtaydi, ishlab turgan node_modules va xizmatlar o\'zgarmaydi', { skip: E2E_SKIP, timeout: 300000 }, async () => {
  const sb = sandbox({ enabled: true, oldModules: { server: '2.50.0' } });
  fs.writeFileSync(path.join(sb.ST, 'npm-fail'), '');
  const r = await sb.run('deploy.sh');
  assert.equal(r.code, 1, r.out.slice(-3000));
  assert.match(r.out, /npm ci xato/);
  assert.match(r.out, /Deploy BOSHLANMADI \(baza va sayt o'zgarmadi\)/);
  assert.match(r.out, /registry\.npmjs\.org/);
  assert.doesNotMatch(r.out, /==> 3\/7/);
  assert.equal(sb.read('docker.log'), '', 'bazaga murojaat bo\'lmasligi kerak');
  assert.equal(sb.read('systemctl.log'), '', 'xizmatlar qayta ishga tushirilmasligi kerak');
  assert.equal(sb.ver('server'), '2.50.0', 'ishlab turgan paketlar o\'zgarmasligi kerak');
  assert.ok(!fs.existsSync(path.join(sb.OPT, 'server/.iqror-npm.new')), 'vaqtinchalik papka tozalanadi');
  assert.ok(!fs.existsSync(path.join(sb.S, 'var/www/iqror/admin.html')), 'sayt o\'zgarmasligi kerak');
});

// ================================================================ R10-7: zaxira skriptining root nusxasi va cron
test('deploy.sh (R10-7): backup.sh root nusxasi (root:root 0755, FETCH_HEAD dan); eski cron qatori faqat YO\'LI bilan almashtiriladi — sozlamalar, izohlangan va boshqa qatorlar saqlanadi; qayta deploy — o\'zgarmaydi', { skip: E2E_SKIP, timeout: 300000 }, async () => {
  const old = '30 22 * * * RCLONE_REMOTE=iqrorcrypt:zaxira KEEP_DAYS=30 bash /home/ubuntu/iqror-repo/migration/deploy/backup.sh >> /var/log/iqror-backup.log 2>&1';
  const cron = ['MAILTO=""', '# 30 22 * * * bash /home/ubuntu/eski/migration/deploy/backup.sh', old, '15 3 * * 0 /usr/bin/true # boshqa ish', ''].join('\n');
  const sb = sandbox({ enabled: true, crontab: cron });
  let r = await sb.run('deploy.sh');
  assert.equal(r.code, 0, r.out.slice(-3000));
  const BKBIN = path.join(sb.S, 'usr/local/sbin/iqror-backup.sh');
  const st = fs.statSync(BKBIN);
  assert.equal(st.uid, 0); assert.equal(st.mode & 0o7777, 0o755);
  assert.equal(fs.readFileSync(BKBIN, 'utf8'), fs.readFileSync(path.join(ORIGIN, 'migration/deploy/backup.sh'), 'utf8'));
  const after = sb.read('crontab.root');
  assert.equal(after, cron.replace('bash /home/ubuntu/iqror-repo/migration/deploy/backup.sh', 'bash ' + BKBIN));
  assert.match(r.out, /root cron: kunlik zaxira endi .*iqror-backup\.sh dan ishlaydi/);
  // repo'dagi fayl o'zgartirilsa — cron ishlatadigan nusxa o'zgarmaydi
  fs.appendFileSync(path.join(sb.REPO, 'migration/deploy/backup.sh'), '\necho BEGONA\n');
  assert.ok(!fs.readFileSync(BKBIN, 'utf8').includes('BEGONA'));
  r = await sb.run('deploy.sh');
  assert.equal(r.code, 0, r.out.slice(-3000));
  assert.equal(sb.read('crontab.root'), after, 'qayta deploy cron\'ni o\'zgartirmasligi kerak');
  assert.ok(!fs.readFileSync(BKBIN, 'utf8').includes('BEGONA'), 'nusxa FETCH_HEAD dan, ishchi papkadan emas');
  assert.doesNotMatch(r.out, /root cron: kunlik zaxira endi/);
});

// ================================================================ R10-1 oxirigacha: RESTORE.md §8
test('RESTORE.md §8 tartibi (R10-1): o\'chiq unit\'lar → deploy.sh → enable --now → full-deploy.sh — xizmatlar active, zaxira (root nusxadan) va OTP/login cron\'lari o\'rnatilgan', { skip: E2E_SKIP, timeout: 600000 }, async () => {
  const sb = sandbox({ enabled: false, crontab: '' });
  let r = await sb.run('deploy.sh');
  assert.equal(r.code, 0, r.out.slice(-3000));
  const en = sb.cmd('sudo systemctl enable --now iqror-auth iqror-pay iqror-ai && systemctl is-active iqror-auth iqror-pay iqror-ai');
  assert.equal(en.stdout.trim().split('\n').join(','), 'active,active,active', en.stdout + en.stderr);
  r = await sb.run('migration/deploy/full-deploy.sh');
  assert.ok(r.code === 0 || r.code === 2, 'full-deploy kodi ' + r.code + '\n' + r.out.slice(-4000));   // 2 — soxta bazaning «!!» qatorlari
  assert.match(r.out, /######## 4\/4/);
  assert.equal(sb.read('guard.log'), '');
  const BKBIN = path.join(sb.S, 'usr/local/sbin/iqror-backup.sh');
  const cron = sb.read('crontab.root');
  assert.match(cron, new RegExp('^30 22 \\* \\* \\* ' + BKBIN.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&') + ' >> .*iqror-backup\\.log 2>&1$', 'm'), cron);
  assert.match(cron, /# iqror-auth-gc/);
  assert.doesNotMatch(cron, /migration\/deploy\/backup\.sh/);
  assert.ok(sb.read('sudo.log').split('\n').some(l => l.includes('bash ' + BKBIN)), '1/4 zaxira root nusxadan ishlashi kerak');
  const bk = fs.readdirSync(path.join(sb.OPT, 'backups'));
  assert.ok(bk.some(f => /^db_\d{8}_\d{6}\.sql\.gz$/.test(f)) && bk.some(f => /^storage_full_\d{8}_\d{6}\.tar\.gz$/.test(f)), bk.join(' '));
  for (const u of UNITS) assert.equal(sb.read(u + '.active').trim(), 'active');
  assert.match(r.out, /iqror-auth: active/);
});

// ================================================================ Yangilash tartibi: aniq versiya, qulf, sinov, qaytarish
//   Har sinov uchun ORIGIN'ga qo'shimcha commit qo'shiladi va oxirida branch joyiga qaytariladi (withOrigin).
const og = (...a) => { const r = spawnSync('git', ['-c', 'user.email=sinov@local', '-c', 'user.name=sinov', ...a], { cwd: ORIGIN, encoding: 'utf8' }); assert.equal(r.status, 0, r.stderr); return r.stdout.trim(); };
async function withOrigin(fn) { buildOrigin(); const base = og('rev-parse', 'HEAD'); try { return await fn(base); } finally { og('reset', '-q', '--hard', base); } }
const commit = (edits, msg) => { for (const [f, fn] of Object.entries(edits)) { const p = path.join(ORIGIN, f); fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, fn(fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '')); } og('add', '-A'); og('commit', '-q', '-m', msg); return og('rev-parse', 'HEAD'); };
const LIVE_CMD = `cd "$HOME/iqror-repo" && git fetch -q origin ${BRANCH} && git checkout FETCH_HEAD -- deploy.sh migration && bash migration/deploy/full-deploy.sh`;   // serverda qo'lda bajariladigan buyruq
const sync = sb => { const r = sb.cmd(`git fetch -q origin ${BRANCH} && git checkout -q FETCH_HEAD -- deploy.sh migration`); assert.equal(r.status, 0, r.stderr); };
const live = (sb, f) => fs.readFileSync(path.join(sb.S, 'var/www/iqror', f), 'utf8');
const srv = (sb, f) => fs.readFileSync(path.join(sb.OPT, f), 'utf8');
const shell = (sb, cmd) => new Promise(resolve => { const p = spawn('bash', ['-c', cmd], { cwd: sb.S, env: sb.env, stdio: ['ignore', 'pipe', 'pipe'] }); let out = ''; p.stdout.on('data', d => { out += d; }); p.stderr.on('data', d => { out += d; }); p.on('close', code => resolve({ code, out })); });
const EOPT = { skip: E2E_SKIP, timeout: 600000 };

test('full-deploy: eski checkout ustida odatdagi buyruq ishlaydi; deploy paytida push qilingan commit JOYLANMAYDI; saytga sinov fayllari chiqmaydi', EOPT, () => withOrigin(async base => {
  // serverdagi eski holat: lib.sh va rollback.sh hali yo'q, server kodi eski
  const sb = sandbox({ enabled: true, crontab: '' });
  const old = spawnSync('git', ['-c', 'user.email=s@l', '-c', 'user.name=s', 'rm', '-q', 'migration/deploy/lib.sh', 'migration/deploy/rollback.sh', 'migration/deploy/sinov-ishga.cjs', 'migration/chain-lock.sql'], { cwd: sb.REPO, encoding: 'utf8' });
  assert.equal(old.status, 0, old.stderr);
  fs.writeFileSync(path.join(sb.REPO, 'deploy.sh'), '#!/bin/bash\necho eski deploy.sh\n'); fs.writeFileSync(path.join(sb.REPO, 'payments/index.cjs'), '// eski kod\n');
  // qo'lda qo'yilgan va avval chiqib qolgan fayllar
  const A = path.join(sb.S, 'var/www/iqror/assets/js'); fs.mkdirSync(A, { recursive: true });
  const T1 = fs.readdirSync(path.join(ROOT, 'assets/js')).find(f => /\.test\.mjs$/.test(f));
  fs.writeFileSync(path.join(A, T1), 'eski sinov fayli'); fs.writeFileSync(path.join(A, 'qolda.js'), "qo'lda qo'yilgan");
  // zaxira bosqichida (pg_dump) origin'ga boshqa commit tushadi
  const d = path.join(sb.S, 'bin/docker'), hook = path.join(TMP, 'push.sh');
  fs.writeFileSync(hook, `cd '${ORIGIN}' && printf '\\n// KEYINGI-COMMIT\\n' >> payments/index.cjs && git -c user.email=b@l -c user.name=b commit -qam 'keyin push qilingan'\n`);
  fs.writeFileSync(d, fs.readFileSync(d, 'utf8').replace('case "$tool" in', `[ "$tool" != pg_dump ] || [ -f ${sb.ST}/pushed ] || { touch ${sb.ST}/pushed; bash ${hook}; }\n        case "$tool" in`));
  const r = await shell(sb, LIVE_CMD);
  assert.ok(r.code === 0 || r.code === 2, r.code + r.out.slice(-3000));
  assert.notEqual(og('rev-parse', 'HEAD'), base, 'sinov: push bo\'lishi kerak edi');
  assert.match(r.out, new RegExp('yangi versiya: ' + base)); assert.match(r.out, new RegExp('versiya: ' + base));
  assert.ok(!srv(sb, 'payments/index.cjs').includes('KEYINGI-COMMIT'), 'keyin push qilingan kod joylanmasligi kerak');
  assert.equal(srv(sb, 'payments/index.cjs'), spawnSync('git', ['show', base + ':payments/index.cjs'], { cwd: ORIGIN, encoding: 'utf8' }).stdout);
  assert.ok(!/ !! .*yangilanmagan/.test(r.out), r.out.match(/.*yangilanmagan.*/g)?.slice(0, 5).join('\n'));
  // sayt tarkibi: sinov fayli va vaqtinchalik nom yo'q; olingani uy papkasida; qo'lda qo'yilgani joyida
  const all = sh(`cd '${path.join(sb.S, 'var/www/iqror')}' && find . -type f`).stdout;
  assert.ok(!/\.test\.|iqror-yangi/.test(all), all.match(/.*(\.test\.|iqror-yangi).*/g)?.join(' '));
  assert.ok(fs.existsSync(path.join(A, 'qolda.js')));
  const eski = fs.readdirSync(path.join(sb.S, 'home')).find(f => f.startsWith('iqror-web-eski-'));
  assert.equal(fs.readFileSync(path.join(sb.S, 'home', eski, 'assets/js', T1), 'utf8'), 'eski sinov fayli');
  // server kodi arxivida sheets/ ham bor
  const bk = path.join(sb.OPT, 'backups'), arx = fs.readdirSync(bk).find(f => f.startsWith('srv_'));
  assert.match(sh(`tar -tzf '${path.join(bk, arx)}' | cut -d/ -f1 | sort -u | tr '\\n' ' '`).stdout, /sheets/);
  assert.match(r.out, /rollback\.sh \d{8}_\d{6}/);
  assert.equal(sb.read('guard.log'), '');
}));

test('aniq commit: so\'ralgan versiya joylanadi (branch\'dagi yangirog\'i emas); noma\'lum, qisqa yoki boshqa branch commit\'i — BOSHLANMAYDI', EOPT, () => withOrigin(async base => {
  const sb = sandbox({ enabled: true });
  const next = commit({ 'admin.html': t => t + '\n<!-- KEYINGI -->\n' }, 'keyingi');
  og('checkout', '-q', '-b', 'boshqa', base); const alien = commit({ 'admin.html': t => t + '\n<!-- BOSHQA -->\n' }, 'boshqa branch'); og('checkout', '-q', BRANCH);
  sync(sb); sb.cmd('git fetch -q origin boshqa:boshqa; git fetch -q origin ' + BRANCH);
  for (const [sha, rx] of [['f'.repeat(40), /Commit topilmadi/], [next.slice(0, 10), /to'liq \(40 belgi\)/], [alien, /tarixida yo'q/]]) {
    for (const s of ['migration/deploy/full-deploy.sh', 'deploy.sh']) { const r = await sb.run(s, [sha]); assert.equal(r.code, 1, s + r.out.slice(-800)); assert.match(r.out, rx); }
  }
  assert.equal(sb.read('docker.log'), ''); assert.ok(!fs.existsSync(path.join(sb.S, 'var/www/iqror/admin.html')));
  const r = await sb.run('migration/deploy/full-deploy.sh', [base]);
  assert.ok(r.code === 0 || r.code === 2, r.out.slice(-3000));
  assert.match(r.out, /yangiroq 1 ta commit bor — ular JOYLANMAYDI/);
  assert.ok(!live(sb, 'admin.html').includes('<!-- KEYINGI -->'));
  og('branch', '-q', '-D', 'boshqa');
}));

test('yangi server kodi: sintaksis xato yoki ishga tushmaslik — bazaga tegishdan OLDIN to\'xtaydi', EOPT, () => withOrigin(async base => {
  const sb = sandbox({ enabled: true });
  let r = await sb.run('deploy.sh'); assert.equal(r.code, 0, r.out.slice(-3000));
  for (const u of UNITS) assert.match(r.out, new RegExp(u + ': yangi kod sinov portida ishga tushdi'));
  for (const [edit, rx] of [[{ 'auth/net.cjs': t => t + '\nconst (;\n' }, /sintaksis xato — deploy BOSHLANMADI[\s\S]*net\.cjs/], [{ 'server/sb-admin.js': t => t + "\nthrow new Error('ishga tushmaydi');\n" }, /yangi versiya ishga tushmaydi — deploy BOSHLANMADI[\s\S]*ishga tushmaydi/]]) {
    og('reset', '-q', '--hard', base); commit({ ...edit, 'admin.html': t => t + '\n<!-- YANGI -->\n' }, 'xatoli reliz');
    fs.writeFileSync(path.join(sb.ST, 'docker.log'), ''); fs.writeFileSync(path.join(sb.ST, 'systemctl.log'), '');
    r = await sb.run('deploy.sh');
    assert.equal(r.code, 1); assert.match(r.out, rx);
    assert.equal(sb.read('docker.log'), '', 'bazaga tegilmasligi kerak'); assert.equal(sb.read('systemctl.log'), '');
    assert.ok(!live(sb, 'admin.html').includes('<!-- YANGI -->')); for (const u of UNITS) assert.equal(sb.read(u + '.active').trim(), 'active');
  }
}));

test('restart\'dan keyin xizmat yiqilsa: server kodi va node paketlari O\'ZI qaytadi, kalitlar tegilmaydi, bitta qaytarish buyrug\'i chiqadi; rollback.sh saytni ham qaytaradi', EOPT, () => withOrigin(async () => {
  const sb = sandbox({ enabled: true });
  let r = await sb.run('deploy.sh'); assert.equal(r.code, 0, r.out.slice(-3000));
  const old = srv(sb, 'server/sb-admin.js'), oldPage = live(sb, 'admin.html');
  // sinovdan o'tadi, lekin haqiqiy ishga tushishda yiqiladi; shu relizda auth paketlari ham almashadi
  commit({ 'server/sb-admin.js': t => t + "\nif (!process.execArgv.join(' ').includes('sinov-ishga')) throw new Error('faqat jonlida yiqiladi');\n", 'admin.html': t => t + '\n<!-- YANGI -->\n', 'sheets/yangi.cjs': () => '// yangi\n',
    'auth/package-lock.json': t => t + '\n' }, 'jonlida yiqiladigan reliz');
  fs.writeFileSync(path.join(sb.OPT, 'auth/node_modules/ESKI-PAKET'), '');
  const cfg = path.join(sb.OPT, 'payments/config.json'); fs.writeFileSync(cfg, fs.readFileSync(cfg, 'utf8').replace('"serviceRoleKey":"sinov"', '"serviceRoleKey":"yangi-kalit"'));
  sync(sb); r = await sb.run('migration/deploy/full-deploy.sh');
  assert.equal(r.code, 1, r.out.slice(-3000));
  assert.match(r.out, /sog'lom emas[\s\S]*OLDINGI versiyaga o'zi qaytarilmoqda[\s\S]*Xizmatlar OLDINGI kod bilan ishlayapti/);
  const m = r.out.match(/rollback\.sh (\d{8}_\d{6})/); assert.ok(m, 'qaytarish buyrug\'i xatoda ham chiqishi kerak');
  assert.equal(srv(sb, 'server/sb-admin.js'), old); for (const u of UNITS) assert.equal(sb.read(u + '.active').trim(), 'active', u);
  assert.ok(fs.existsSync(path.join(sb.OPT, 'auth/node_modules/ESKI-PAKET')), 'oldingi node paketlari qaytishi kerak');
  assert.match(fs.readFileSync(cfg, 'utf8'), /yangi-kalit/, 'kalitlar arxivdagisiga almashmasligi kerak');
  assert.ok(live(sb, 'admin.html').includes('<!-- YANGI -->'), 'sayt avtomatik qaytarilmaydi (baza yangi)');
  r = await sb.run('migration/deploy/rollback.sh', ['--royxat']); assert.ok(r.out.includes(m[1]), r.out);
  r = await sb.run('migration/deploy/rollback.sh', [m[1]]);
  assert.equal(r.code, 0, r.out); assert.equal(live(sb, 'admin.html'), oldPage); assert.match(fs.readFileSync(cfg, 'utf8'), /yangi-kalit/);
  assert.equal((await sb.run('migration/deploy/rollback.sh', ['20200101_000000'])).code, 1); assert.equal((await sb.run('migration/deploy/rollback.sh', [])).code, 2);
  assert.doesNotMatch(r.out, /rollback-78/, 'yangi sahifaga qaytishda baza buyrug\'i chiqmaydi');
  // 78-relizdan oldingi sahifa arxivi: qabulxona uchun bitta tayyor baza buyrug'i chiqadi, skriptning o'zi bazaga tegmaydi
  const E = path.join(TMP, 'eski-web'); fs.mkdirSync(path.join(E, 'iqror'), { recursive: true }); fs.writeFileSync(path.join(E, 'iqror/admin.html'), '<!-- eski sahifa -->');
  assert.equal(sh(`tar -czf '${path.join(sb.OPT, 'backups/web_20260101_000000.tgz')}' -C '${E}' iqror`).status, 0);
  const dl = sb.read('docker.log');
  r = await sb.run('migration/deploy/rollback.sh', ['20260101_000000', 'sayt']); assert.equal(r.code, 0, r.out);
  const cmd = r.out.match(/sudo docker exec -i supabase-db psql [^\n]* < (\S+rollback-78-student-private\.sql)/); assert.ok(cmd, r.out);
  assert.ok(fs.existsSync(cmd[1]), cmd[1]); assert.equal(sb.read('docker.log'), dl, 'bazaga tegilmasligi kerak');
}));

test('bitta qulf: ikkinchi deploy yoki qaytarish darhol rad etiladi, birinchisi oxirigacha boradi; sayt band bo\'lsa zanjir o\'zi qayta uriniladi', EOPT, () => withOrigin(async () => {
  const sb = sandbox({ enabled: true }); sync(sb); sb.env.IQROR_RETRY_SEC = '0';
  fs.writeFileSync(path.join(sb.ST, 'sql-fail'), '2');
  const p1 = sb.run('deploy.sh'); await new Promise(r => setTimeout(r, 1500));
  const [b, c, d] = await Promise.all([sb.run('deploy.sh'), sb.run('migration/deploy/full-deploy.sh'), sb.run('migration/deploy/rollback.sh', ['20260101_000000'])]);
  for (const x of [b, c, d]) { assert.equal(x.code, 1); assert.match(x.out, /Boshqa deploy .*BOSHLANMADI/); }
  const a = await p1; assert.equal(a.code, 0, a.out.slice(-3000));
  assert.equal(count(a.out, 'sayt hozir band (deadlock detected)'), 2, a.out);
  assert.match(a.out, /migratsiya fayli qo'llandi/);
  for (const sub of NPM_SUBS) assert.equal(sb.ver(sub), lockVer(sub));
  // uch marta ham band — baza o'zgarmaydi, sayt va xizmatlarga tegilmaydi
  fs.writeFileSync(path.join(sb.ST, 'sql-fail'), '9'); fs.writeFileSync(path.join(sb.ST, 'systemctl.log'), '');
  const e = await sb.run('deploy.sh'); assert.equal(e.code, 1); assert.match(e.out, /baza O'ZGARMADI[\s\S]*3 marta urinildi/); assert.equal(sb.read('systemctl.log'), '');
}));

test('root crontab o\'qilmasa — hech narsa yozilmaydi; o\'qilsa — yozishdan oldin nusxasi saqlanadi', EOPT, () => withOrigin(async () => {
  const cron = '15 3 * * 0 /usr/bin/true # boshqa ish\n';
  const sb = sandbox({ enabled: true, crontab: cron }); sync(sb);
  fs.writeFileSync(path.join(sb.ST, 'crontab-broken'), '');
  let r = await sb.run('migration/deploy/full-deploy.sh');
  assert.equal(r.code, 2, r.out.slice(-2000)); assert.match(r.out, /root crontab o'qilmadi — unga TEGILMADI/);
  assert.equal(sb.read('crontab.root'), cron, 'crontab o\'zgarmasligi kerak');
  fs.rmSync(path.join(sb.ST, 'crontab-broken'));
  r = await sb.run('migration/deploy/full-deploy.sh');
  const now = sb.read('crontab.root'); assert.ok(now.startsWith(cron) && /iqror-backup\.sh/.test(now) && /iqror-auth-gc/.test(now), now);
  const bk = path.join(sb.OPT, 'backups'), saved = fs.readdirSync(bk).filter(f => /^crontab_\d{8}_\d{6}_\d+\.txt$/.test(f)).sort();
  assert.ok(saved.length >= 1); assert.equal(fs.statSync(path.join(bk, saved[0])).mode & 0o777, 0o600);
  assert.equal(fs.readFileSync(path.join(bk, saved[0]), 'utf8'), cron);
}));

test('sinov-ishga.cjs: haqiqiy portni band qilmaydi, tashqariga ulanmaydi, jarayon ochmaydi, faylga yozmaydi; /health bo\'lmasa — xato', () => {
  const D = path.join(TMP, 'sinov'); fs.mkdirSync(D, { recursive: true });
  const app = (n, body) => { fs.writeFileSync(path.join(D, n), body); return spawnSync(process.execPath, ['-r', path.join(ROOT, 'migration/deploy/sinov-ishga.cjs'), path.join(D, n)], { encoding: 'utf8', env: { ...process.env, IQROR_SINOV_MS: '3000' }, timeout: 20000 }); };
  const srvJs = pre => `const http=require('http'),net=require('net'),fs=require('fs'),cp=require('child_process');const R=[];${pre}
http.createServer((q,s)=>{s.writeHead(q.url==='/health'?200:404);s.end('ok')}).listen(8790,'127.0.0.1',function(){console.log('PORT',this.address().port)});`;
  let r = app('ok.cjs', srvJs(`net.connect(9,'127.0.0.1').on('error',e=>console.log('NET',e.message));fetch('http://127.0.0.1:9/').catch(()=>console.log('FETCH rad'));try{cp.execSync('true')}catch(e){console.log('CP',e.message)}try{fs.writeFileSync('${D}/yozildi','x')}catch(e){console.log('FS',e.message)}`));
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /CP sinov: yangi jarayon taqiqlangan/); assert.match(r.stdout, /FS sinov: faylga yozish taqiqlangan/); assert.match(r.stdout, /NET sinov: tashqi ulanish taqiqlangan/);
  assert.ok(!/PORT 8790/.test(r.stdout)); assert.ok(!fs.existsSync(path.join(D, 'yozildi')));
  assert.notEqual(app('404.cjs', "require('http').createServer((q,s)=>{s.writeHead(500);s.end()}).listen(8790)").status, 0);
  assert.notEqual(app('yiqildi.cjs', "throw new Error('x')").status, 0);
  assert.notEqual(app('portsiz.cjs', 'setInterval(()=>{},1000)').status, 0, 'port ochilmasa — xato');
});

// ================================================================ R10-3 / R10-6: backup.sh
function bkEnv() {
  const root = path.join(TMP, 'bk' + (++seq));
  fs.mkdirSync(root, { recursive: true });
  const { ST } = makeFakes(root);
  const W = { root, ST, B: path.join(root, 'backups'), V: path.join(root, 'vol'), SD: path.join(root, 'supabase/docker'), SRV: path.join(root, 'srv') };
  for (const d of [W.B, W.V, path.join(W.SD, 'volumes/api'), path.join(W.SRV, 'auth'), path.join(W.SRV, 'payments'), path.join(W.SRV, 'ai-assistant'), path.join(root, 'units')]) fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(W.SD, '.env'), 'JWT_SECRET=sinov\n');
  for (const s of ['auth', 'payments', 'ai-assistant']) fs.writeFileSync(path.join(W.SRV, s, 'config.json'), '{}');
  fs.writeFileSync(path.join(root, 'units/iqror-auth.service'), '[Unit]\n');
  fs.writeFileSync(path.join(root, 'nginx-site'), 'server {}\n');
  W.env = { ...process.env, PATH: path.join(root, 'bin') + ':' + process.env.PATH, BACKUP_DIR: W.B, STORAGE_VOL: W.V, SUPA_ENV: path.join(W.SD, '.env'), SRV_DIR: W.SRV,
    WEB_DIR: path.join(root, 'www'), NGINX_SITE: path.join(root, 'nginx-site'), UNIT_DIR: path.join(root, 'units'), BACKUP_MIN_FREE_MB: '0' };
  W.run = (extra = {}, { dayOffset = 0, freeKb = null, ulimitKb = null } = {}) => {
    fs.writeFileSync(path.join(ST, 'date-offset'), String(dayOffset * 86400));
    if (freeKb == null) fs.rmSync(path.join(ST, 'df-free'), { force: true }); else fs.writeFileSync(path.join(ST, 'df-free'), String(freeKb));
    const cmd = (ulimitKb ? `ulimit -f ${ulimitKb}; ` : '') + `exec bash ${JSON.stringify(path.join(ROOT, 'migration/deploy/backup.sh'))} 2>&1`;   // tartib — cron log'idagidek
    const r = spawnSync('bash', ['-c', cmd], { env: { ...W.env, ...extra }, encoding: 'utf8' });
    return { code: r.status, out: (r.stdout || '') + (r.stderr || '') };
  };
  W.ls = () => fs.readdirSync(W.B).sort();
  W.old = (name, days) => { const f = path.join(W.B, name); fs.writeFileSync(f, 'eski ' + name + '\n'); sh(`touch -d '${days} days ago' '${f}'`); };
  return W;
}
const lastLines = (out, n) => out.trim().split('\n').slice(-n);

test('backup.sh (R10-3): AVVAL tozalash, keyin disk tekshiruvi — baza uchun joy yetmasa «❌ DISKDA JOY YETMAYDI», yangi fayl yozilmaydi, eski zaxiralar (har oilaning eng yangisidan tashqari) o\'chirilgan', { skip: BK_SKIP, timeout: 120000 }, () => {
  const W = bkEnv();
  W.old('db_20260801_223001.sql.gz', 101); W.old('db_20260802_223001.sql.gz', 100); W.old('secrets_20260802_223001.tar.gz', 100);
  W.old('storage_20260801_223001.tar.gz', 101); W.old('storage_20260802_223001.tar.gz', 100); W.old('storage_20260803_223001.tar.gz', 99);
  fs.writeFileSync(path.join(W.V, 'rasm.jpg'), 'x'.repeat(5000));
  const r = W.run({}, { freeKb: 1 });
  assert.equal(r.code, 1, r.out);
  assert.match(r.out, /❌ .*DISKDA JOY YETMAYDI.*zaxira OLINMADI/);
  // tozalash yozuvdan OLDIN bajarilgan: eskilar o'chgan, har oilaning eng yangisi va eng yangi eski storage nusxasi qolgan
  assert.deepEqual(W.ls(), ['db_20260802_223001.sql.gz', 'secrets_20260802_223001.tar.gz', 'storage_20260803_223001.tar.gz']);
  assert.ok(r.out.indexOf('o‘chirildi') < r.out.indexOf('DISKDA JOY YETMAYDI'), 'tozalash avval');
});

test('backup.sh (R10-3): storage — 1-kecha to\'liq nusxa, keyingi kecha o\'zgarganlar; to\'liq + kunlik fayl papkani aynan tiklaydi (o\'chirilganlar ham); STORAGE_FULL_DAYS dan keyin yangi to\'liq nusxa; STORAGE_KEEP_FULLS dan eski sikl o\'chiriladi', { skip: BK_SKIP, timeout: 120000 }, () => {
  const W = bkEnv();
  fs.mkdirSync(path.join(W.V, 'a/b'), { recursive: true });
  fs.writeFileSync(path.join(W.V, 'a/1.txt'), 'bir'); fs.writeFileSync(path.join(W.V, 'a/b/2.txt'), 'ikki'); fs.writeFileSync(path.join(W.V, 'qoladi.txt'), 'q');
  fs.writeFileSync(path.join(W.V, 'katta.bin'), Buffer.alloc(100000, 7));
  let r = W.run({}, { dayOffset: 0 });
  assert.equal(r.code, 0, r.out);
  const full1 = W.ls().filter(f => /^storage_full_.*\.tar\.gz$/.test(f));
  assert.equal(full1.length, 1, W.ls().join(' '));
  assert.ok(W.ls().includes(full1[0].replace('.tar.gz', '.snar')));
  assert.match(r.out, /backup OK .* \+ storage \(to‘liq nusxa/);
  // o'zgarishlar: o'chirildi, o'zgardi, qo'shildi
  fs.rmSync(path.join(W.V, 'a/1.txt')); fs.writeFileSync(path.join(W.V, 'a/b/2.txt'), 'IKKI'); fs.mkdirSync(path.join(W.V, 'c')); fs.writeFileSync(path.join(W.V, 'c/3.txt'), 'uch');
  r = W.run({}, { dayOffset: 1 });
  assert.equal(r.code, 0, r.out);
  const inc = W.ls().filter(f => /^storage_inc_.*\.tar\.gz$/.test(f));
  assert.equal(inc.length, 1, W.ls().join(' '));
  assert.match(r.out, /\+ storage \(\d{8}_\d{6} to‘liq nusxasidan beri o‘zgarganlar/);
  assert.ok(!W.ls().some(f => f.endsWith('.part') || /^storage_inc_.*snar/.test(f)), W.ls().join(' '));
  const listed = sh(`tar -tzf '${path.join(W.B, inc[0])}'`).stdout;
  assert.ok(listed.includes('./c/3.txt') && listed.includes('./a/b/2.txt') && !listed.includes('katta.bin'), listed);
  // tiklash: to'liq + kunlik (RESTORE.md §7) — bo'sh papkaga
  const R = path.join(W.root, 'tiklash'); fs.mkdirSync(R);
  for (const f of [full1[0], inc[0]]) assert.equal(sh(`tar --listed-incremental=/dev/null -xzf '${path.join(W.B, f)}' -C '${R}'`).status, 0);
  assert.equal(sh(`diff -r '${W.V}' '${R}'`).status, 0, sh(`diff -r '${W.V}' '${R}'`).stdout);
  // 9 kundan keyin — yangi to'liq nusxa; ikkala sikl saqlanadi (STORAGE_KEEP_FULLS=2)
  r = W.run({}, { dayOffset: 9 });
  assert.equal(r.code, 0, r.out);
  assert.equal(W.ls().filter(f => /^storage_full_.*\.tar\.gz$/.test(f)).length, 2, W.ls().join(' '));
  assert.equal(W.ls().filter(f => /^storage_inc_/.test(f)).length, 1);
  // 18 kundan keyin — yana to'liq nusxa; eng eski sikl (to'liq + kunlik + .snar) o'chiriladi
  r = W.run({}, { dayOffset: 18 });
  assert.equal(r.code, 0, r.out);
  const fulls = W.ls().filter(f => /^storage_full_.*\.tar\.gz$/.test(f));
  assert.equal(fulls.length, 2, W.ls().join(' '));
  assert.ok(!fulls.includes(full1[0]) && !W.ls().includes(inc[0]) && !W.ls().includes(full1[0].replace('.tar.gz', '.snar')), W.ls().join(' '));
  assert.equal(W.ls().filter(f => f.endsWith('.snar')).length, 2);
  assert.match(r.out, /o‘chirildi \(eski storage; oxirgi 2 ta to‘liq nusxa saqlanadi\)/);
});

test('backup.sh (R10-3): to\'liq nusxa sig\'masa — oldingi to\'liq nusxadan beri o\'zgarganlar olinadi va oxirida ❌; storage umuman sig\'masa — baza, auth, sirlar saqlanadi, «backup OK … (storage YO‘Q …)» dan keyin ❌', { skip: BK_SKIP, timeout: 120000 }, () => {
  const W = bkEnv();
  fs.writeFileSync(path.join(W.V, 'video.bin'), Buffer.alloc(2000000, 1));
  let r = W.run({}, { dayOffset: 0 });
  assert.equal(r.code, 0, r.out);
  fs.writeFileSync(path.join(W.V, 'yangi.jpg'), Buffer.alloc(10000, 2));
  r = W.run({}, { dayOffset: 8, freeKb: 500 });   // to'liq nusxa (~2 MB) sig'maydi, o'zgarganlar (~10 KB) sig'adi
  assert.equal(r.code, 0, r.out);
  assert.equal(W.ls().filter(f => /^storage_full_.*\.tar\.gz$/.test(f)).length, 1, W.ls().join(' '));
  assert.equal(W.ls().filter(f => /^storage_inc_/.test(f)).length, 1, W.ls().join(' '));
  const L = lastLines(r.out, 3);
  assert.match(L[0], /backup OK .*to‘liq nusxasidan beri o‘zgarganlar/);
  assert.match(L[1], /^❌ .*storage TO'LIQ nusxasi uchun diskda joy yetmaydi/);
  // storage umuman sig'masa (to'liq nusxa yo'q — o'zgarishlar olib bo'lmaydi)
  const W2 = bkEnv();
  fs.writeFileSync(path.join(W2.V, 'video.bin'), Buffer.alloc(2000000, 1));
  fs.writeFileSync(path.join(W2.B, 'db_20261201_223001.sql.gz'), 'kichik');   // avvalgi kichik zaxira — baza uchun hisob
  r = W2.run({}, { freeKb: 500 });
  assert.equal(r.code, 0, r.out);
  assert.ok(W2.ls().filter(f => /^db_/.test(f)).length === 2 && W2.ls().some(f => /^secrets_/.test(f)) && W2.ls().some(f => /^auth_/.test(f)), W2.ls().join(' '));
  assert.ok(!W2.ls().some(f => /^storage_(full|inc)_/.test(f)), W2.ls().join(' '));
  const L2 = lastLines(r.out, 3);
  assert.match(L2[0], /backup OK .*\(storage YO‘Q — xato, pastda\)/);
  assert.match(L2[1], /^❌ .*storage \(rasm\/video\) zaxirasi OLINMADI: diskda joy yetmaydi/);
  // yozish xatosi (disk to'ldi — fayl hajmi chegarasi): chala fayl qolmaydi, baza saqlanadi, ❌ oxirida, eski fayllar avval tozalangan
  const W3 = bkEnv();
  fs.writeFileSync(path.join(W3.V, 'video.bin'), crypto.randomBytes(3000000));   // siqilmaydi — arxiv chegaradan oshadi
  W3.old('db_20260801_223001.sql.gz', 100); W3.old('secrets_20260801_223001.tar.gz', 100);
  r = W3.run({}, { ulimitKb: 1000 });
  assert.equal(r.code, 0, r.out);
  assert.ok(!W3.ls().some(f => f.includes('20260801') || f.endsWith('.part') || /^storage_full_/.test(f)), W3.ls().join(' '));
  assert.match(lastLines(r.out, 3)[1], /^❌ .*storage \(rasm\/video\) zaxirasi OLINMADI: to'liq nusxa yozilmadi/);
});

test('backup.sh (R10-6): sirlar arxivida Supabase docker compose fayllari (override bilan) va volumes/api/kong.yml; server-1215 zaxira nusxasi (.bak-1215-…) — yo\'q', { skip: BK_SKIP, timeout: 120000 }, () => {
  const W = bkEnv();
  fs.writeFileSync(path.join(W.SD, 'docker-compose.yml'), 'name: supabase\n');
  fs.writeFileSync(path.join(W.SD, 'docker-compose.override.yml'), 'services:\n  auth:\n    environment:\n      GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For\n');
  fs.writeFileSync(path.join(W.SD, 'docker-compose.override.yml.bak-1215-20261216'), 'eski\n');
  fs.writeFileSync(path.join(W.SD, 'volumes/api/kong.yml'), '_format_version: "2.1"\n');
  const r = W.run();
  assert.equal(r.code, 0, r.out);
  const sec = W.ls().find(f => /^secrets_.*\.tar\.gz$/.test(f));
  const list = sh(`tar -tzf '${path.join(W.B, sec)}'`).stdout.split('\n').map(x => '/' + x);
  for (const f of ['.env', 'docker-compose.yml', 'docker-compose.override.yml', 'volumes/api/kong.yml']) assert.ok(list.includes(path.join(W.SD, f)), f + '\n' + list.join('\n'));
  assert.ok(!list.some(x => x.includes('bak-1215')));
  assert.match(r.out, /\+ sirlar \(9 fayl\)/);
  // compose fayli yo'q bo'lsa — nomi «topilmadi» ro'yxatida
  fs.rmSync(path.join(W.SD, 'docker-compose.yml')); fs.rmSync(path.join(W.SD, 'docker-compose.override.yml'));
  const r2 = W.run({}, { dayOffset: 1 });
  assert.match(r2.out, /sirlar: topilmadi .*docker-compose\.yml/);
});

test('backup.sh: kirish hisoblari olinmasa — baza saqlanadi (kod 0), lekin oxirida ❌ «ZAXIRA CHALA» (yashil ko\'rinib qolmaydi)', { skip: BK_SKIP, timeout: 120000 }, () => {
  const W = bkEnv(); fs.writeFileSync(path.join(W.V, 'a.txt'), 'x');
  let r = W.run(); assert.equal(r.code, 0, r.out); assert.doesNotMatch(r.out, /ZAXIRA CHALA/);
  fs.writeFileSync(path.join(W.ST, 'auth-fail'), '');
  r = W.run({}, { dayOffset: 1 });
  assert.equal(r.code, 0, r.out); assert.match(r.out, /backup OK .*\(auth YO‘Q\)[\s\S]*❌ .*ZAXIRA CHALA — olinmadi: kirish hisoblari \(auth\)/);
  assert.ok(lastLines(r.out, 3).some(l => l.startsWith('❌')), r.out);
});

test('install-alert-cron.sh: bitta qator, takrorlanmaydi, boshqa qatorlar saqlanadi; crontab o\'qilmasa — yozilmaydi; --remove', { skip: E2E_SKIP, timeout: 120000 }, () => {
  const sb = sandbox({ enabled: true });
  fs.writeFileSync(path.join(sb.OPT, 'auth/backup-alert.cjs'), '');
  const f = path.join(sb.S, 'install-alert.sh'); fs.writeFileSync(f, sandboxText(fs.readFileSync(path.join(ROOT, 'migration/deploy/install-alert-cron.sh'), 'utf8'), sb.S));
  // soxta chown — «iqror» foydalanuvchisi sinov mashinasida yo'q
  fs.writeFileSync(path.join(sb.S, 'bin/chown'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  const other = '*/15 * * * * boshqa # ish\n'; fs.writeFileSync(path.join(sb.ST, 'crontab.iqror'), other);
  fs.writeFileSync(path.join(sb.ST, 'crontab-broken'), ''); assert.equal(sb.cmd(`bash '${f}'`).status, 1); assert.equal(sb.read('crontab.iqror'), other);
  fs.rmSync(path.join(sb.ST, 'crontab-broken'));
  for (let i = 0; i < 2; i++) { const r = sb.cmd(`bash '${f}'`); assert.equal(r.status, 0, r.stdout + r.stderr); }
  const c = sb.read('crontab.iqror'); assert.ok(c.startsWith(other)); assert.equal(count(c, '# iqror-backup-alert'), 1, c); assert.match(c, /20 \* \* \* \* cd .*\/auth && .*node backup-alert\.cjs/);
  assert.equal(sb.cmd(`bash '${f}' --remove`).status, 0); assert.equal(sb.read('crontab.iqror'), other);
});

test('predeploy-checks.sql: chiqishda ism yo\'q (log va terminalda qoladi) — faqat ID va sonlar', () => {
  const t = fs.readFileSync(path.join(ROOT, 'migration/deploy/predeploy-checks.sql'), 'utf8');
  assert.doesNotMatch(t, /coalesce\((t\.)?name\b|s\.name\b|select [^;]*\bid, name\b/);
});

test('RESTORE.md §2: repo jonli branch bilan olinadi (asosiy branch eski)', () => {
  assert.match(fs.readFileSync(path.join(ROOT, 'migration/deploy/RESTORE.md'), 'utf8'), new RegExp('git clone -b ' + BRANCH.replace('/', '\\/') + ' '));
});

// ================================================================ R10-2: lockfile'lar
test('lockfile\'lar (R10-2): server/ auth/ payments/ ai-assistant/ — package-lock.json (v3) package.json bilan mos, aniq versiyalar (supabase-js = sb/_core.js), o\'rnatish skriptisiz, registry.npmjs.org; gitignore ularni chiqarib tashlamaydi', () => {
  const core = fs.readFileSync(path.join(ROOT, 'sb/_core.js'), 'utf8').match(/vendor\/supabase-js\/supabase-js-([0-9.]+)\.min\.js/)[1];
  for (const sub of NPM_SUBS) {
    const pj = JSON.parse(fs.readFileSync(path.join(ROOT, sub, 'package.json'), 'utf8'));
    const lock = JSON.parse(fs.readFileSync(path.join(ROOT, sub, 'package-lock.json'), 'utf8'));
    assert.equal(lock.lockfileVersion, 3, sub);
    assert.deepEqual(lock.packages[''].dependencies, pj.dependencies, sub + ': lockfile package.json bilan mos emas (npm ci rad etadi)');
    for (const [n, v] of Object.entries(pj.dependencies)) {
      assert.match(v, /^\d+\.\d+\.\d+$/, sub + ' ' + n + ': aniq versiya kerak');
      assert.equal(lock.packages['node_modules/' + n].version, v, sub + ' ' + n);
    }
    assert.equal(lock.packages['node_modules/@supabase/supabase-js'].version, core, sub + ': sb/_core.js bilan bir xil versiya');
    for (const [k, p] of Object.entries(lock.packages)) {
      if (!k) continue;
      assert.ok(!p.hasInstallScript, sub + ' ' + k + ': o\'rnatish skripti');
      assert.match(p.resolved || '', /^https:\/\/registry\.npmjs\.org\//, sub + ' ' + k);
      assert.match(p.integrity || '', /^sha512-/, sub + ' ' + k);
    }
    if (GIT) assert.equal(spawnSync('git', ['check-ignore', '-q', sub + '/package-lock.json'], { cwd: ROOT }).status, 1, sub + '/package-lock.json gitignore\'da');
  }
  assert.equal(JSON.parse(fs.readFileSync(path.join(ROOT, 'ai-assistant/package-lock.json'), 'utf8')).packages['node_modules/@anthropic-ai/sdk'].version, '0.68.0');
  assert.doesNotMatch(fs.readFileSync(path.join(ROOT, 'deploy.sh'), 'utf8'), /npm install --no-save|>\/dev\/null 2>&1 \|\| echo "   \(npm/, 'deploy.sh npm xatosini yashirmasligi kerak');
});

// ================================================================ R10-4 / R10-5 / R10-1: RESTORE.md va migratsiya (statik)
function restoreBlocks(sec) {
  const t = fs.readFileSync(path.join(ROOT, 'migration/deploy/RESTORE.md'), 'utf8');
  const parts = t.split(/^## (\d+)\./m);
  const body = parts[parts.indexOf(String(sec)) + 1];
  return [...body.matchAll(/^ *```bash\n([\s\S]*?)^ *```/gm)].map(m => m[1]);
}
test('RESTORE.md (R10-4): §5 va §11 mashqi Supabase egalik qatorlarini olib tashlaydi va BITTA tranzaksiyada (-1) tiklaydi; filtr boshqa qatorlarga tegmaydi', () => {
  const b5 = restoreBlocks(5)[0];
  const sedCmd = b5.match(/sed (-e '[^']*' ?)+/)[0];
  assert.match(b5, /psql -U postgres -d postgres -X -q -1 -v ON_ERROR_STOP=1/);
  const dump = ['CREATE SCHEMA app;', 'ALTER SCHEMA app OWNER TO postgres;', 'CREATE SCHEMA public;', 'ALTER SCHEMA public OWNER TO pg_database_owner;',
    "COMMENT ON SCHEMA public IS 'standard public schema';", 'CREATE TABLE public.t (id int);', 'ALTER TABLE public.t OWNER TO postgres;',
    'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO postgres;',
    'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO service_role;', 'GRANT USAGE ON SCHEMA public TO anon;', ''].join('\n');
  const out = spawnSync('bash', ['-c', sedCmd], { input: dump, encoding: 'utf8' }).stdout;
  assert.equal(out, ['CREATE SCHEMA app;', 'ALTER SCHEMA app OWNER TO postgres;', 'CREATE TABLE public.t (id int);', 'ALTER TABLE public.t OWNER TO postgres;', 'GRANT USAGE ON SCHEMA public TO anon;', ''].join('\n'));
  const b11 = restoreBlocks(11)[0];
  assert.ok(b11.includes(sedCmd.replace(/\s+$/, '')), '§11 mashqi §5 bilan bir xil filtrni ishlatishi kerak');
  assert.match(b11, /-1 -v ON_ERROR_STOP=1/);
  assert.match(fs.readFileSync(path.join(ROOT, 'migration/deploy/RESTORE.md'), 'utf8'), /haqiqiy `postgres` bazasiga/);
});

test('RESTORE.md (R10-1): Node 24 talabi; §8 — deploy.sh (kod + paketlar) → enable --now → full-deploy.sh; qo\'lda npm install yo\'q; root\'ga ochiq papkalar root qobig\'ida', () => {
  const t = fs.readFileSync(path.join(ROOT, 'migration/deploy/RESTORE.md'), 'utf8');
  assert.match(restoreBlocks(2)[0], /setup_24\.x/);
  assert.match(restoreBlocks(2)[1], /install -d -o iqror -g iqror -m 0755 \/opt\/iqror\/\$d/);
  const b8 = restoreBlocks(8)[0];
  const iDeploy = b8.indexOf('bash deploy.sh'), iEnable = b8.indexOf('systemctl enable --now'), iFull = b8.indexOf('full-deploy.sh');
  assert.ok(iDeploy >= 0 && iDeploy < iEnable && iEnable < iFull, b8);
  assert.doesNotMatch(b8, /npm install/);
  assert.doesNotMatch(t, /\[ -f \$R\//, '/root/iqror-restore oddiy foydalanuvchi qobig\'ida tekshirilmasin');
  assert.match(restoreBlocks(3)[2], /^sudo env SD="\$SD" bash <<'EOF'/);
});

test('fin-ko4sign.sql (R10-5): pkcs7 cheklovi PostgreSQL kanonik ko\'rinishida (between yo\'q — pg_dump/tiklashdan keyin o\'zgarmaydi) va zanjir uni qayta yaratadi', () => {
  const t = fs.readFileSync(path.join(ROOT, 'migration/fin-ko4sign.sql'), 'utf8');
  const col = t.split('\n').find(l => /^\s+pkcs7\s+text check/.test(l));
  assert.ok(col && !/between/i.test(col), col);
  assert.match(t, /alter table public\.fin_ko4_signs drop constraint if exists fin_ko4_signs_pkcs7_check;\nalter table public\.fin_ko4_signs add constraint fin_ko4_signs_pkcs7_check\n  check \(pkcs7 is null or \(length\(pkcs7\) >= 100 and length\(pkcs7\) <= 65536 and pkcs7 ~ /);
});

test('bash -n: deploy.sh, full-deploy.sh, backup.sh, lib.sh, rollback.sh', () => {
  for (const f of ['deploy.sh', 'migration/deploy/full-deploy.sh', 'migration/deploy/backup.sh', 'migration/deploy/lib.sh', 'migration/deploy/rollback.sh', 'migration/deploy/install-alert-cron.sh', 'migration/chain.sh']) {
    const r = spawnSync('bash', ['-n', path.join(ROOT, f)], { encoding: 'utf8' });
    assert.equal(r.status, 0, f + ': ' + r.stderr);
  }
});
