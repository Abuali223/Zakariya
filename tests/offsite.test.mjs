// tests/offsite.test.mjs — migration/deploy/offsite.sh, restore.sh (open), offsite-setup.sh: haqiqiy age va rclone (mahalliy papka «tashqi joy»
//   o'rnida), soxta zaxira fayllari; tarmoqqa va tizim papkalariga TEGMAYDI. Haqiqiy Supabase bazasiga tiklash — qo'lda (docs/zaxira/README.md).
//   node --test tests/offsite.test.mjs   (age va rclone bo'lmasa — o'tkaziladi)
import { test } from 'node:test'; import assert from 'node:assert/strict'; import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path';
import crypto from 'node:crypto'; import zlib from 'node:zlib'; import { spawnSync } from 'node:child_process'; import { fileURLToPath } from 'node:url';
const D = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../migration/deploy');
const has = b => spawnSync('sh', ['-c', 'command -v ' + b]).status === 0;
const skip = !(process.platform === 'linux' && has('age') && has('rclone')) && 'linux + age + rclone kerak';
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'iqror-off-')); process.on('exit', () => fs.rmSync(TMP, { recursive: true, force: true }));
const stamp = h => { const t = new Date(Date.now() - h * 3600e3); return t.toISOString().slice(0, 19).replace(/[-:]/g, '').replace('T', '_'); };
const dump = o => zlib.gzipSync(Object.entries(o).map(([t, n]) => `COPY ${t} (id) FROM stdin;\n${'x\n'.repeat(n)}\\.\n`).join('\n') + '\n-- PostgreSQL database dump complete\n--\n');
const FULL = { 'public.students': 100, 'public.users': 20, 'public.payments': 50, 'public.invoices': 60, 'public.staff': 9, 'public.teachers': 8 };
let n = 0;
function world(conf = '') {
  const R = path.join(TMP, 'w' + ++n), p = (...a) => path.join(R, ...a);
  for (const d of ['b', 'conf', 'remote', 'repo', 'sec/docker', 'sec/auth', 'sec/payments', 'files']) fs.mkdirSync(p(d), { recursive: true });
  fs.writeFileSync(p('repo/index.html'), 'sayt');
  for (const f of ['docker/.env', 'docker/docker-compose.yml', 'auth/config.json', 'payments/config.json']) fs.writeFileSync(p('sec', f), 'SIR-QIYMAT');
  const key = p('kalit.txt'); spawnSync('age-keygen', ['-o', key]); const pub = fs.readFileSync(key, 'utf8').match(/age1[0-9a-z]+/)[0];
  fs.writeFileSync(p('conf/keys'), pub + '\n'); fs.writeFileSync(p('conf/rclone.conf'), '[t]\ntype = local\n');
  fs.writeFileSync(p('conf/c'), `OFFSITE_REMOTE=t:${p('remote')}\nOFFSITE_KEYS=${p('conf/keys')}\nOFFSITE_STATE=${p('state')}\nBACKUP_DIR=${p('b')}\nREPO_DIR=${p('repo')}\nRCLONE_CONFIG=${p('conf/rclone.conf')}\nOFFSITE_RETRY_S=0\nBACKUP_MIN_FREE_MB=1\n${conf}`, { mode: 0o600 });
  const W = { p, key };
  W.backup = (h, rows = FULL, o = {}) => {
    const s = stamp(h), w = (f, b) => { fs.writeFileSync(p('b', f), b); const t = Date.now() / 1000 - h * 3600; fs.utimesSync(p('b', f), t, t); };
    w(`db_${s}.sql.gz`, dump(rows)); if (o.auth !== false) w(`auth_${s}.sql.gz`, dump({ 'auth.users': 20 })); w(`storage_meta_${s}.sql.gz`, dump({}));
    spawnSync('tar', ['-C', p('sec'), '-czf', p('b', `secrets_${s}.tar.gz`), '.']);
    fs.writeFileSync(p('files/rasm.bin'), crypto.randomBytes(o.filesKb ? o.filesKb * 1024 : 2000)); spawnSync('tar', ['-C', p('files'), '-czf', p('b', `storage_full_${s}.tar.gz`), '.']); return s;
  };
  W.run = (args = [], env = {}) => { const r = spawnSync('bash', [path.join(D, 'offsite.sh'), ...args], { encoding: 'utf8', env: { ...process.env, OFFSITE_CONF: p('conf/c'), ...env } }); return { code: r.status, out: r.stdout + r.stderr }; };
  W.status = () => JSON.parse(fs.readFileSync(p('state/status.json'), 'utf8')); W.remote = () => fs.readdirSync(p('remote')).sort();
  W.open = (set, k = key, out = 'o' + Math.random()) => { const r = spawnSync('bash', [path.join(D, 'restore.sh'), 'open', p('remote', set), k, p(out)], { encoding: 'utf8' }); return { code: r.status, out: r.stdout + r.stderr, dir: p(out) }; };
  return W;
}
test('to\'liq yo\'l: yig\'ish → shifrlash → yuborish → tekshirish → ochish; tashqi faylda ochiq ma\'lumot yo\'q; qayta ishga tushirish — o\'sha fayl', { skip }, () => {
  const W = world(), s = W.backup(1); let r = W.run(); assert.equal(r.code, 0, r.out);
  assert.deepEqual(W.remote(), [`iqror-set_${s}.tar.age`]); const st = W.status(); assert.ok(st.ok && st.warn.length === 0 && st.dataAt, JSON.stringify(st) + r.out);
  assert.equal(fs.statSync(W.p('state/status.json')).mode & 0o777, 0o644); assert.ok(!fs.readFileSync(W.p('remote', W.remote()[0])).includes('SIR-QIYMAT')); assert.doesNotMatch(r.out + JSON.stringify(st), /SIR-QIYMAT/);
  const h = crypto.createHash('md5').update(fs.readFileSync(W.p('remote', W.remote()[0]))).digest('hex'); r = W.run(); assert.equal(r.code, 0, r.out);
  assert.equal(crypto.createHash('md5').update(fs.readFileSync(W.p('remote', W.remote()[0]))).digest('hex'), h);
  const o = W.open(W.remote()[0]); assert.equal(o.code, 0, o.out); const ls = fs.readdirSync(o.dir);
  for (const f of ['db', 'auth', 'storage_meta', 'secrets', 'storage_full', 'kod', 'server']) assert.ok(ls.some(x => x.startsWith(f + '_')), f + ' yo\'q: ' + ls);
  assert.match(fs.readFileSync(path.join(o.dir, 'qatorlar.tsv'), 'utf8'), /public\.students\t100/); assert.equal(fs.statSync(o.dir).mode & 0o777, 0o700);
  assert.deepEqual(fs.readdirSync(W.p('state')).filter(x => x.startsWith('.set')), [], 'vaqtinchalik ochiq nusxa qolmasin');
});
test('begona kalit yoki buzilgan fayl — ochilmaydi', { skip }, () => {
  const W = world(); W.backup(1); W.run(); const f = W.remote()[0], k2 = W.p('k2'); spawnSync('age-keygen', ['-o', k2]);
  assert.equal(W.open(f, k2).code, 1); const b = fs.readFileSync(W.p('remote', f)); b[b.length - 50] ^= 1; fs.writeFileSync(W.p('remote', f), b); const r = W.open(f); assert.equal(r.code, 1); assert.match(r.out, /ochilmadi/);
});
test('yopiq kalit serverda — rad; sozlama yo\'q — jim; begona yozadigan sozlama — rad', { skip }, () => {
  const W = world(); W.backup(1); fs.appendFileSync(W.p('conf/keys'), fs.readFileSync(W.key)); let r = W.run(); assert.equal(r.code, 1); assert.match(r.out, /YOPIQ kalit/); assert.equal(W.status().ok, false); assert.deepEqual(W.remote(), []);
  r = W.run([], { OFFSITE_CONF: W.p('yoq') }); assert.equal(r.code, 0); assert.match(r.out, /sozlanmagan/);
  fs.chmodSync(W.p('conf/c'), 0o666); assert.equal(W.run().code, 1);
});
test('eskirgan zaxira va yetib bormagan nusxa — xato, oxirgi yaxshi vaqt saqlanadi; tashqaridagi boshqa fayl ustidan yozilmaydi', { skip }, () => {
  const W = world(); W.backup(3); assert.equal(W.run().code, 0); const good = W.status().lastOk;
  const s = W.backup(1); fs.writeFileSync(W.p('remote', `iqror-set_${s}.tar.age`), 'begona'); let r = W.run(); assert.equal(r.code, 1, r.out); assert.match(W.status().error, /boshqa fayl bor/); assert.equal(W.status().lastOk, good);
  assert.equal(fs.readFileSync(W.p('remote', `iqror-set_${s}.tar.age`), 'utf8'), 'begona');
  const Y = world(); Y.backup(1); fs.writeFileSync(Y.p('conf/rclone.conf'), ''); r = Y.run(); assert.equal(r.code, 1); assert.match(Y.status().error, /yetib bormadi/);
  const Z = world(); Z.backup(40); r = Z.run(); assert.equal(r.code, 1); assert.match(Z.status().error, /soat oldingi/);
});
test('jadval keskin kamaysa yoki hisoblar yo\'q bo\'lsa — yuboriladi, lekin ogohlantirish', { skip }, () => {
  const W = world(); W.backup(3); W.run(); W.backup(1, { ...FULL, 'public.payments': 5 }, { auth: false }); const r = W.run(); assert.equal(r.code, 0, r.out);
  const w = W.status().warn.join('|'); assert.match(w, /payments.* 50 → 5/); assert.match(w, /auth/); assert.equal(W.remote().length, 2);
});
test('ko\'p fayl: alohida to\'plam bir marta ketadi; ochish uni ham talab qiladi', { skip }, () => {
  const W = world('OFFSITE_FILES_MAX_MB=1\n'); const s = W.backup(1, FULL, { filesKb: 1500 }); let r = W.run(); assert.equal(r.code, 0, r.out);
  assert.deepEqual(W.remote(), [`iqror-files_${s}.tar.age`, `iqror-set_${s}.tar.age`]); const o = W.open(W.remote()[1]); assert.equal(o.code, 0, o.out); assert.ok(fs.existsSync(path.join(o.dir, `storage_full_${s}.tar.gz`)));
  fs.renameSync(W.p('remote', W.remote()[0]), W.p('chetda')); r = W.open(`iqror-set_${s}.tar.age`); assert.equal(r.code, 1); assert.match(r.out, /alohida to'plamda/);
});
test('offsite-setup.sh: yopiq kalit va keng Drive ruxsati rad etiladi; o\'rnatish cron\'ni takrorlamaydi', { skip: skip || (process.getuid() !== 0 && 'root kerak') }, () => {
  const W = world(), bin = W.p('bin'), st = W.p('cron'); fs.mkdirSync(bin); fs.mkdirSync(st); fs.writeFileSync(path.join(st, 'root'), '30 22 * * * boshqa-qator\n');
  fs.writeFileSync(path.join(bin, 'crontab'), `#!/bin/bash\nu=root; l=0; while [ $# -gt 0 ]; do case "$1" in -u) u=$2; shift 2;; -l) l=1; shift;; -) shift;; esac; done\nif [ $l = 1 ]; then cat ${st}/$u 2>/dev/null; else cat > ${st}/$u; fi\n`, { mode: 0o755 });
  fs.writeFileSync(path.join(bin, 'systemctl'), '#!/bin/bash\nexit 0\n', { mode: 0o755 });
  const etc = W.p('etc'), sb = W.p('sbin'); fs.mkdirSync(etc); fs.mkdirSync(sb);
  const run = (...a) => { const r = spawnSync('bash', [path.join(D, 'offsite-setup.sh'), ...a], { encoding: 'utf8', env: { ...process.env, PATH: bin + ':' + process.env.PATH, IQROR_ETC: etc, IQROR_SBIN: sb, IQROR_LOGD: W.p(), OFFSITE_CONF: W.p('conf/c'), BACKUP_BIN: '/bin/true' } }); return { code: r.status, out: r.stdout + r.stderr }; };
  const pub = fs.readFileSync(W.key, 'utf8').match(/age1[0-9a-z]+/)[0]; let r = run('--key', 'AGE-SECRET-KEY-1XXXX'); assert.equal(r.code, 1); assert.match(r.out, /YOPIQ/);
  fs.writeFileSync(path.join(etc, 'rclone.conf'), '[iqror-tashqi]\ntype = drive\nscope = drive\ntoken = {"access_token":"MAXFIY"}\n'); r = run('--key', pub); assert.equal(r.code, 1); assert.match(r.out, /juda keng/); assert.doesNotMatch(r.out, /MAXFIY/);
  fs.writeFileSync(path.join(etc, 'rclone.conf'), '[iqror-tashqi]\ntype = drive\nscope = drive.file\ntoken = {"access_token":"MAXFIY"}\n'); assert.match(run('--key', pub).out, /client_id/);
  // --drive: javoblar stdin'dan; buyruqdagi sozlama — drive.file; noto'g'ri ruxsat qatori rad etiladi, eski sozlama o'zgarmaydi
  const dr = spawnSync('bash', [path.join(D, 'offsite-setup.sh'), '--drive'], { encoding: 'utf8', input: 'sinov-1.apps.googleusercontent.com\nGOCSPX-sinov_sir\nnotogri\n', env: { ...process.env, PATH: bin + ':' + process.env.PATH, IQROR_ETC: etc, IQROR_SBIN: sb, IQROR_LOGD: W.p() } });
  assert.equal(dr.status, 1); assert.deepEqual(JSON.parse(Buffer.from(dr.stdout.match(/rclone authorize drive (\S+)/)[1], 'base64')), { client_id: 'sinov-1.apps.googleusercontent.com', client_secret: 'GOCSPX-sinov_sir', scope: 'drive.file' }); assert.match(dr.stderr, /ruxsat qatori emas/); assert.match(fs.readFileSync(path.join(etc, 'rclone.conf'), 'utf8'), /MAXFIY/);
  fs.writeFileSync(path.join(etc, 'rclone.conf'), '[t]\ntype = local\n'); W.backup(1);
  for (let i = 0; i < 2; i++) { r = run('--key', pub, '--remote', 't:' + W.p('remote')); assert.equal(r.code, 0, r.out); }
  const c = fs.readFileSync(path.join(st, 'root'), 'utf8').trim().split('\n'); assert.equal(c.length, 3, c.join('\n')); assert.equal(c[0], '30 22 * * * boshqa-qator');
  r = run('--remove'); assert.equal(fs.readFileSync(path.join(st, 'root'), 'utf8').trim(), '30 22 * * * boshqa-qator');
});
