// tests/offsite.test.mjs — migration/deploy/offsite.sh, restore.sh (open), offsite-setup.sh: haqiqiy age va rclone (mahalliy papka «tashqi joy»
//   o'rnida), soxta zaxira fayllari; tarmoqqa va tizim papkalariga TEGMAYDI. Haqiqiy Supabase bazasiga tiklash — qo'lda (docs/zaxira/README.md).
//   node --test tests/offsite.test.mjs   (age va rclone bo'lmasa — o'tkaziladi)
import { test } from 'node:test'; import assert from 'node:assert/strict'; import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path';
import crypto from 'node:crypto'; import zlib from 'node:zlib'; import { spawnSync } from 'node:child_process'; import { fileURLToPath } from 'node:url';
const D = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../migration/deploy');
const has = b => spawnSync('sh', ['-c', 'command -v ' + b]).status === 0;
const skip = !(process.platform === 'linux' && has('age') && has('rclone')) && 'linux + age + rclone kerak';
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'iqror-off-')); process.on('exit', () => process.env.KEEP || fs.rmSync(TMP, { recursive: true, force: true }));
const REAL = spawnSync('sh', ['-c', 'command -v rclone'], { encoding: 'utf8' }).stdout.trim();
const stamp = h => { const t = new Date(Date.now() - h * 3600e3); return t.toISOString().slice(0, 19).replace(/[-:]/g, '').replace('T', '_'); };
const dump = o => zlib.gzipSync(Object.entries(o).map(([t, n]) => `COPY ${t} (id) FROM stdin;\n${'x\n'.repeat(n)}\\.\n`).join('\n') + '\n-- PostgreSQL database dump complete\n--\n');
const FULL = { 'public.students': 100, 'public.users': 20, 'public.payments': 50, 'public.invoices': 60, 'public.staff': 9, 'public.teachers': 8 };
const xa = (op, f) => spawnSync('python3', ['-c', op === 'set' ? 'import os,sys; os.setxattr(sys.argv[1], "user.supabase.content-type", b"application/pdf")' : 'import os,sys; print(os.getxattr(sys.argv[1], "user.supabase.content-type").decode())', f], { encoding: 'utf8' }).stdout.trim();
let n = 0;
function world(conf = '') {
  const R = path.join(TMP, 'w' + ++n), p = (...a) => path.join(R, ...a);
  for (const d of ['b', 'conf', 'remote', 'repo', 'sec/docker', 'sec/auth', 'sec/payments', 'files', 'vol/stub/stub/hujjat/a.pdf', 'bin']) fs.mkdirSync(p(d), { recursive: true });
  fs.writeFileSync(p('repo/index.html'), 'sayt');
  for (const f of ['docker/.env', 'docker/docker-compose.yml', 'auth/config.json', 'payments/config.json']) fs.writeFileSync(p('sec', f), 'SIR-QIYMAT');
  const key = p('kalit.txt'); spawnSync('age-keygen', ['-o', key]); const pub = fs.readFileSync(key, 'utf8').match(/age1[0-9a-z]+/)[0];
  fs.writeFileSync(p('conf/keys'), pub + '\n'); fs.writeFileSync(p('conf/rclone.conf'), '[t]\ntype = local\n');
  fs.writeFileSync(p('conf/c'), `OFFSITE_REMOTE=t:${p('remote')}\nOFFSITE_KEYS=${p('conf/keys')}\nOFFSITE_STATE=${p('state')}\nBACKUP_DIR=${p('b')}\nREPO_DIR=${p('repo')}\nSTORAGE_VOL=${p('vol')}\nOFFSITE_SETTLE_S=0\nRCLONE_CONFIG=${p('conf/rclone.conf')}\nOFFSITE_RETRY_S=0\nBACKUP_MIN_FREE_MB=1\n${conf}`, { mode: 0o600 });
  // rclone o'ramasi: faqat «about» (bo'sh joy) soxta — qolgani haqiqiy
  fs.writeFileSync(p('bin/rclone'), `#!/bin/bash\nif [ "$1" = about ]; then [ -f ${p('joy')} ] && echo "{\\"total\\": 1, \\"free\\": $(( $(cat ${p('joy')}) * 1048576 ))}"; exit 0; fi\nexec ${REAL} "$@"\n`, { mode: 0o755 });
  const W = { p, key };
  W.file = (rel, body) => { const f = p('vol', rel); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, body); const t = Date.now() / 1000 - 3600; fs.utimesSync(f, t, t); };
  W.file('stub/stub/hujjat/a.pdf/v1', 'PDF-BIR'); W.file('stub/stub/rasm/b c.png/v1', crypto.randomBytes(3000)); xa('set', p('vol/stub/stub/hujjat/a.pdf/v1'));
  W.guard = () => { for (const f of W.remote()) if (!f.endsWith('.saqlandi')) { fs.mkdirSync(p('himoya'), { recursive: true }); fs.copyFileSync(p('remote', f), p('himoya', f)); fs.renameSync(p('remote', f), p('remote', f + '.saqlandi')); } };
  W.kinds = (d = 'remote') => { const c = {}; for (const f of fs.readdirSync(p(d))) { const k = f.match(/^iqror-([a-z]+)_/)?.[1]; c[k] = (c[k] || 0) + 1; } return c; };
  W.set = (d = 'remote') => fs.readdirSync(p(d)).filter(f => f.startsWith('iqror-set_')).sort().pop();
  W.backup = (h, rows = FULL, o = {}) => {
    const s = stamp(h), w = (f, b) => { fs.writeFileSync(p('b', f), b); const t = Date.now() / 1000 - h * 3600; fs.utimesSync(p('b', f), t, t); };
    w(`db_${s}.sql.gz`, dump(rows)); if (o.auth !== false) w(`auth_${s}.sql.gz`, dump({ 'auth.users': 20 })); w(`storage_meta_${s}.sql.gz`, dump({}));
    spawnSync('tar', ['-C', p('sec'), '-czf', p('b', `secrets_${s}.tar.gz`), '.']);
    return s;
  };
  W.run = (args = [], env = {}) => { const r = spawnSync('bash', [path.join(D, 'offsite.sh'), ...args], { encoding: 'utf8', env: { ...process.env, PATH: p('bin') + ':' + process.env.PATH, OFFSITE_CONF: p('conf/c'), ...env } }); return { code: r.status, out: r.stdout + r.stderr }; };
  W.status = () => JSON.parse(fs.readFileSync(p('state/status.json'), 'utf8')); W.remote = () => fs.readdirSync(p('remote')).sort();
  W.open = (set, k = key, { dir = 'remote', args = [] } = {}) => { const out = 'o' + Math.random(), r = spawnSync('bash', [path.join(D, 'restore.sh'), 'open', p(dir, set), k, p(out), ...args], { encoding: 'utf8' }); return { code: r.status, out: r.stdout + r.stderr, dir: p(out) }; };
  return W;
}
test('to\'liq yo\'l: yig\'ish → shifrlash → yuborish → tekshirish → ochish; tashqi faylda ochiq ma\'lumot yo\'q; qayta ishga tushirish — o\'sha fayl', { skip }, () => {
  const W = world(), s = W.backup(1); let r = W.run(); assert.equal(r.code, 0, r.out);
  assert.deepEqual(W.kinds(), { fayl: 1, kod: 1, set: 1 }); const S1 = `iqror-set_${s}.tar.age`, st = W.status(); assert.ok(st.ok && st.warn.length === 0 && st.dataAt, JSON.stringify(st) + r.out);
  assert.equal(fs.statSync(W.p('state/status.json')).mode & 0o777, 0o644); assert.ok(!fs.readFileSync(W.p('remote', S1)).includes('SIR-QIYMAT')); assert.doesNotMatch(r.out + JSON.stringify(st), /SIR-QIYMAT/);
  const h = fs.readFileSync(W.p('remote', S1)); r = W.run(); assert.equal(r.code, 0, r.out); assert.ok(h.equals(fs.readFileSync(W.p('remote', S1)))); assert.deepEqual(W.kinds(), { fayl: 1, kod: 1, set: 1 });
  const o = W.open(S1); assert.equal(o.code, 0, o.out); const ls = fs.readdirSync(o.dir);
  for (const f of ['db_', 'auth_', 'storage_meta_', 'secrets_', 'kod.tar.gz', 'server_']) assert.ok(ls.some(x => x.startsWith(f)), f + ' yo\'q: ' + ls);
  assert.ok(ls.includes(`db_${s}.sql.gz`) && !ls.some(x => x.endsWith('.xz')), 'baza odatdagi .gz ko\'rinishida'); assert.equal(fs.readFileSync(path.join(o.dir, 'fayllar/stub/stub/hujjat/a.pdf/v1'), 'utf8'), 'PDF-BIR');
  assert.equal(xa('get', path.join(o.dir, 'fayllar/stub/stub/hujjat/a.pdf/v1')), xa('get', W.p('vol/stub/stub/hujjat/a.pdf/v1')), 'fayl turi (content-type) saqlangan');
  assert.match(fs.readFileSync(path.join(o.dir, 'qatorlar.tsv'), 'utf8'), /public\.students\t100/); assert.equal(fs.statSync(o.dir).mode & 0o777, 0o700);
  assert.deepEqual(fs.readdirSync(W.p('state')).filter(x => x.startsWith('.set')), [], 'vaqtinchalik ochiq nusxa qolmasin');
});
test('begona kalit yoki buzilgan fayl — ochilmaydi', { skip }, () => {
  const W = world(); W.backup(1); W.run(); const f = W.set(), k2 = W.p('k2'); spawnSync('age-keygen', ['-o', k2]);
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
  const w = W.status().warn.join('|'); assert.match(w, /payments.* 50 → 5/); assert.match(w, /auth/); assert.equal(W.kinds().set, 2);
});
test('joy: o\'zgarmagan rasm va kod QAYTA ketmaydi; yangi fayl — alohida kichik to\'plam; hammasidan tiklanadi; o\'chirilgani olinmaydi', { skip }, () => {
  const W = world(); W.backup(5); assert.equal(W.run().code, 0); W.backup(4); assert.equal(W.run().code, 0); assert.deepEqual(W.kinds(), { fayl: 1, kod: 1, set: 2 });
  W.file('stub/stub/chat/video.mp4/v1', 'VIDEO'); W.file('stub/stub/hujjat/a.pdf/v2', 'PDF-IKKI'); fs.rmSync(W.p('vol/stub/stub/hujjat/a.pdf/v1')); fs.writeFileSync(W.p('repo/index.html'), 'yangi kod');
  W.backup(3); let r = W.run(); assert.equal(r.code, 0, r.out); assert.deepEqual(W.kinds(), { fayl: 2, kod: 2, set: 3 });
  const o = W.open(W.set()); assert.equal(o.code, 0, o.out); assert.match(o.out, /3 ta mos, yetishmaydi: 0, buzuq: 0, keyin o'chirilgani olinmadi: 1/); assert.equal(fs.readFileSync(path.join(o.dir, 'fayllar/stub/stub/hujjat/a.pdf/v2'), 'utf8'), 'PDF-IKKI'); assert.ok(!fs.existsSync(path.join(o.dir, 'fayllar/stub/stub/hujjat/a.pdf/v1')));
  // birinchi to'plamda esa eski fayl bor
  const eski = W.open(fs.readdirSync(W.p('remote')).filter(f => f.startsWith('iqror-set_')).sort()[0]); assert.equal(eski.code, 0, eski.out); assert.ok(fs.existsSync(path.join(eski.dir, 'fayllar/stub/stub/hujjat/a.pdf/v1')));
  // to'plam yetishmasa — nomi aytiladi; --fayllarsiz bilan baza baribir ochiladi
  const f1 = W.remote().find(f => f.startsWith('iqror-fayl_')); fs.renameSync(W.p('remote', f1), W.p('chetda')); r = W.open(W.set()); assert.equal(r.code, 1); assert.ok(r.out.includes(f1), r.out); r = W.open(W.set(), W.key, { args: ['--fayllarsiz'] }); assert.equal(r.code, 0, r.out); assert.ok(fs.readdirSync(r.dir).some(x => x.startsWith('db_')));
});
test('katta fayllar bo\'laklanadi; yarmidan ko\'pi o\'chirilsa — yangi avlod', { skip }, () => {
  const W = world('OFFSITE_PACK_MB=1\nOFFSITE_REBASE_MB=1\n'); for (let i = 0; i < 4; i++) W.file(`stub/stub/chat/v${i}/v1`, crypto.randomBytes(700 * 1024)); W.backup(5); let r = W.run(); assert.equal(r.code, 0, r.out);
  assert.ok(W.kinds().fayl >= 3, JSON.stringify(W.kinds())); assert.equal(W.open(W.set()).code, 0); const gen = f => f.match(/^iqror-fayl_(\d{8}_\d{6})/)?.[1], g1 = new Set(W.remote().map(gen).filter(Boolean)); assert.equal(g1.size, 1);
  for (let i = 0; i < 4; i++) fs.rmSync(W.p(`vol/stub/stub/chat/v${i}/v1`)); spawnSync('sleep', ['1.1']); W.backup(4); r = W.run(); assert.equal(r.code, 0, r.out);
  const g2 = [...new Set(W.remote().map(gen).filter(Boolean))].sort(); assert.equal(g2.length, 2);
  // eski avlodsiz ham tiklanadi
  for (const f of W.remote()) if (gen(f) === g2[0]) fs.rmSync(W.p('remote', f)); r = W.open(W.set()); assert.equal(r.code, 0, r.out); assert.match(r.out, /2 ta mos, yetishmaydi: 0/);
});
test('qo\'riqchi belgilagan o\'z fayli o\'chiriladi, begona fayl — yo\'q; qayta yuborilmaydi; belgilanmasa — ogohlantirish', { skip }, () => {
  const W = world('OFFSITE_GUARD=1\n'); W.backup(5); assert.equal(W.run().code, 0); fs.writeFileSync(W.p('remote/boshqa.zip.saqlandi'), 'x'); W.guard();
  W.backup(4); let r = W.run(); assert.equal(r.code, 0, r.out); assert.deepEqual(W.remote().map(f => f.replace(/_\d.*/, '')), ['boshqa.zip.saqlandi', 'iqror-set'], r.out);
  W.guard(); assert.deepEqual(W.kinds('himoya'), { fayl: 1, kod: 1, set: 2 }); assert.equal(W.open(W.set('himoya'), W.key, { dir: 'himoya' }).code, 0);
  r = W.run(); assert.equal(r.code, 0, r.out); assert.equal(W.kinds('himoya').set, 2); assert.equal(W.remote().filter(f => f.startsWith('iqror-')).length, 0, 'ko\'chirilgani qayta yuborilmadi va tozalandi');
  const Y = world(); Y.backup(1); fs.writeFileSync(Y.p('remote', `iqror-set_${stamp(30)}.tar.age`), 'eski'); r = Y.run(); assert.equal(r.code, 0, r.out); assert.match(Y.status().warn.join('|'), /qo'riqchi ishlamayapti: 1 ta/);
  const Z = world('OFFSITE_GUARD=0\n'); Z.backup(1); fs.writeFileSync(Z.p('remote', `iqror-set_${stamp(30)}.tar.age.saqlandi`), 'eski'); r = Z.run(); assert.equal(Z.status().warn.length, 0); assert.ok(Z.remote().some(f => f.endsWith('.saqlandi')));
});
test('joy kamaysa: ogohlantirish; tugasa — fayllar to\'xtaydi, baza ketaveradi; umuman qolmasa — xato', { skip }, () => {
  const W = world(); fs.writeFileSync(W.p('joy'), '1400'); W.backup(5); let r = W.run(); assert.equal(r.code, 0, r.out); assert.match(W.status().warn.join('|'), /kam joy qoldi: 1400 MB/); assert.equal(W.status().freeMb, 1400); assert.equal(W.kinds().fayl, 1);
  W.file('stub/stub/chat/yangi/v1', 'YANGI'); fs.writeFileSync(W.p('joy'), '900'); W.backup(4); r = W.run(); assert.equal(r.code, 0, r.out); assert.match(W.status().warn.join('|'), /1 ta yangi rasm\/fayl \(1 MB\) YUBORILMADI/); assert.deepEqual(W.kinds(), { fayl: 1, kod: 1, set: 2 }); assert.equal(W.open(W.set()).code, 0);
  fs.writeFileSync(W.p('joy'), '9000'); W.backup(3); r = W.run(); assert.equal(r.code, 0, r.out); assert.equal(W.kinds().fayl, 2); assert.equal(W.status().warn.length, 0); assert.match(W.open(W.set()).out, /3 ta mos/);
  fs.writeFileSync(W.p('joy'), '100'); W.backup(2); r = W.run(); assert.equal(r.code, 1); assert.match(W.status().error, /tashqi joy to'lgan/);
});
test('offsite-setup.sh: yopiq kalit va keng Drive ruxsati rad etiladi; o\'rnatish cron\'ni takrorlamaydi', { skip: skip || (process.getuid() !== 0 && 'root kerak') }, () => {
  const W = world(), bin = W.p('bin2'), st = W.p('cron'); fs.mkdirSync(bin); fs.mkdirSync(st); fs.writeFileSync(path.join(st, 'root'), '30 22 * * * boshqa-qator\n');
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
  const c = fs.readFileSync(path.join(st, 'root'), 'utf8').trim().split('\n'); assert.equal(c.length, 3, c.join('\n')); assert.match(fs.readFileSync(path.join(etc, 'offsite.conf'), 'utf8'), /^OFFSITE_GUARD=0$/m); assert.equal(c[0], '30 22 * * * boshqa-qator');
  r = run('--remove'); assert.equal(fs.readFileSync(path.join(st, 'root'), 'utf8').trim(), '30 22 * * * boshqa-qator');
});
