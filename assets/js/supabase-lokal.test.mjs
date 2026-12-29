// supabase-lokal.test.mjs — kirish kutubxonasining mahalliy nusxasi (vendor/supabase-js) va u bilan sb/ shimlari.
//   node assets/js/supabase-lokal.test.mjs — HAQIQIY kutubxona, soxta server (fetch) va brauzer xotirasi; tarmoq yo'q.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
const url = f => new URL('../../' + f, import.meta.url), R = f => readFileSync(url(f), 'utf8');

test('mahalliy nusxa: _core.js uni import qiladi, sha256 va versiya README / package-lock bilan bir xil, begona CDN yo‘q', () => {
  const f = /from "\.\.\/(vendor\/supabase-js\/supabase-js-([\d.]+)\.min\.js)"/.exec(R('sb/_core.js'));
  assert.ok(f, '_core.js mahalliy fayldan'); const [, file, ver] = f, doc = R('vendor/supabase-js/README.md');
  assert.ok(doc.includes('`' + createHash('sha256').update(readFileSync(url(file))).digest('hex') + '`'), 'sha256 README dagidek');
  assert.ok(doc.includes(`**${ver}**`));
  for (const d of ['server', 'auth']) assert.equal(JSON.parse(R(d + '/package-lock.json')).packages['node_modules/@supabase/supabase-js'].version, ver, d);
  for (const n of readdirSync(url('sb/')).filter(x => x.endsWith('.js'))) assert.ok(!/(from|import\()\s*["']https?:/.test(R('sb/' + n)), n + ': tashqi import yo‘q');
  for (const n of readdirSync(url('.')).filter(x => x.endsWith('.html'))) assert.ok(!/esm\.sh/.test(R(n)), n);
  assert.ok(R('migration/shim-selftest.html').includes('"/' + file + '"'));
  assert.ok(!/esm\.sh/.test(R('migration/deploy/nginx-security.conf')));
  const lib = R('migration/deploy/lib.sh'), list = lib.slice(lib.indexOf('web_files(){'));
  assert.ok(list.indexOf('vendor assets') > 0 && list.indexOf('vendor assets') < list.indexOf('echo "sb/$f|"') && list.indexOf('echo "sb/$f|"') < list.indexOf('echo "admin.html|shim"'), 'deploy: kutubxona /sb dan, /sb sahifalardan oldin joylanadi');
});

// ---- soxta brauzer va server ----
const store = new Map();
globalThis.localStorage = { getItem: k => store.has(k) ? store.get(k) : null, setItem: (k, v) => { store.set(k, String(v)); }, removeItem: k => { store.delete(k); }, key: i => [...store.keys()][i] ?? null, get length() { return store.size; } };
// Object.keys(localStorage) brauzerda kalitlarni beradi
globalThis.localStorage = new Proxy(globalThis.localStorage, { ownKeys: () => [...store.keys()], getOwnPropertyDescriptor: (_t, k) => store.has(k) ? { enumerable: true, configurable: true, value: store.get(k) } : undefined });
globalThis.window = { addEventListener() {}, removeEventListener() {}, location: { href: 'https://sayt.example.org/', origin: 'https://sayt.example.org' } };
globalThis.document = { addEventListener() {}, visibilityState: 'visible' };
delete globalThis.BroadcastChannel;
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url');
const jwt = (sub, ttl) => [b64({ alg: 'HS256', typ: 'JWT' }), b64({ sub, exp: Math.floor(Date.now() / 1000) + ttl }), 'imzo'].join('.');
let net = 'ok'; const reqs = [];
const json = (code, body) => new Response(body === undefined ? null : JSON.stringify(body), { status: code, headers: { 'content-type': 'application/json' } });
globalThis.fetch = async (u, o = {}) => {
  const p = new URL(String(u)).pathname; reqs.push([o.method || 'GET', p, o.body]);
  if (net === 'off') throw new TypeError('Failed to fetch');
  if (net === '5xx' && p.endsWith('/logout')) return json(503, { message: 'x' });
  if (p.endsWith('/authapi/login')) return json(200, { ok: true, access_token: jwt('U1', 3600), refresh_token: 'r1', role: 'parent' });
  if (p.endsWith('/auth/v1/user')) return net === 'badjwt' ? json(401, { code: 'bad_jwt', message: 'invalid JWT' }) : json(200, { id: 'U1', email: 'a@example.org', user_metadata: {} });
  if (p.endsWith('/auth/v1/logout')) return json(204);
  if (p.startsWith('/rest/v1/')) return json(201, []);
  return json(200, {});
};
const core = await import(url('sb/_core.js').href);
let loader = readFileSync(url('sb/auth-api.js'), 'utf8').replace('"./_core.js"', JSON.stringify(url('sb/_core.js').href)).replace('import { SUPABASE_URL } from "./sb-config.js";', 'const SUPABASE_URL = "https://api.example.org";');
const API = await import('data:text/javascript,' + encodeURIComponent(loader));
const FA = await import(url('sb/firebase-auth.js').href), FS = await import(url('sb/firebase-firestore.js').href);
const sb = core.initSupabase('https://api.example.org', 'anon-kalit'); await sb.auth.stopAutoRefresh();
const token = () => [...store.keys()].filter(k => /^sb-.*-auth-token$/.test(k)).length;
const settle = () => new Promise(r => setTimeout(r, 30));
const auth = FA.getAuth(), seen = []; FA.onAuthStateChanged(auth, u => seen.push(u ? u.uid : null)); await settle();

test('kirish: seans o‘rnatiladi; o‘rnatilmasa — ok:false va xabar (oyna «kirdingiz» deb yopilmaydi)', async () => {
  net = 'badjwt'; let r = await API.login('+998900000001', 'Passw0rd');
  assert.equal(r.ok, false); assert.match(r.error, /Seans o‘rnatilmadi/); assert.equal(token(), 0);
  net = 'ok'; r = await API.login('+998900000001', 'Passw0rd'); await settle();
  assert.equal(r.ok, true); assert.equal(token(), 1); assert.equal(auth.currentUser.uid, 'U1');
});
test('chiqish: internet yo‘q / server xatosida ham seans shu brauzerdan o‘chadi, xato tashlanmaydi', async () => {
  for (const mode of ['off', '5xx', 'ok']) {
    net = 'ok'; await API.login('+998900000001', 'Passw0rd'); await settle(); assert.equal(token(), 1);
    net = mode; await FA.signOut(auth); await settle();
    assert.equal(token(), 0, mode); assert.equal(auth.currentUser, null, mode); assert.equal(seen.at(-1), null, mode);
  }
  net = 'ok';
});
test('begona kod hamma obyektga maydon qo‘shib yuborsa ham saqlash va o‘qish buzilmaydi', async () => {
  Object.prototype.c = [{ a: 'x' }];
  try {
    reqs.length = 0; await FS.setDoc(FS.doc({}, 'monitoring', 'm1'), { score: 90, at: FS.serverTimestamp(), x: FS.deleteField() });
    const body = JSON.parse(reqs.find(q => q[1] === '/rest/v1/monitoring')[2]);
    assert.deepEqual(Object.keys(body).sort(), ['at', 'id', 'score', 'x']); assert.equal(body.x, null);
  } finally { delete Object.prototype.c; }
});
