// =====================================================================
// stub-site.cjs — brauzer sinovlari uchun BIR manbali (sayt + Supabase API bitta originda — prod server-1215 dan beri shunday)
//   minimal soxta server. Repo sahifalarini FAQAT O'QIB beradi (gstatic firebase importlari /sb shimiga — deploy.sh kabi),
//   /sb/sb-config.js ni yaratadi, kichik GoTrue (/auth/v1: anonim ro'yxat YOQILGAN — CUTOVER-CHECKLIST 6-band, refresh, parol) va
//   kichik PostgREST (/rest/v1: jadval qatorlari, oddiy eq filtri, RLS taqlidi, RPC ishlovchilari, xato in'eksiyasi).
//   Audit 2026-12-17 r9 stub'i asosida (R9-1, R1b-4, R10-8 sinovlari). Faqat to'qima ma'lumot; tashqariga hech narsa chiqmaydi
//   (brauzer konteksti 127.0.0.1 dan boshqa xostlarni yopadi; esm.sh — lokal supabase-js to'plamidan).
//   makeStub({ users, tables, rls, rpc, fail }) -> { server, listen(), close(), ORIGIN, LOG, session(uid), USERS, T }
// =====================================================================
'use strict';
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const REPO = path.resolve(__dirname, '..');
const b64u = b => Buffer.from(b).toString('base64url');
const now = () => Math.floor(Date.now() / 1000);
const jwt = p => `${b64u(JSON.stringify({ alg: 'HS256', typ: 'JWT' }))}.${b64u(JSON.stringify(p))}.sig`;
const dec = t => { try { return JSON.parse(Buffer.from(String(t).split('.')[1], 'base64url').toString()); } catch (_) { return null; } };
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8', '.json': 'application/json',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.css': 'text/css', '.svg': 'image/svg+xml', '.webmanifest': 'application/manifest+json' };

// Lokal supabase-js to'plami (tests/kassa-e2e/README.md «Talablar»): IQROR_SUPABASE_BUNDLE yoki tests/kassa-e2e/local/supabase-js.bundle.mjs.
function bundlePath() {
  const c = [process.env.IQROR_SUPABASE_BUNDLE, path.join(REPO, 'tests', 'kassa-e2e', 'local', 'supabase-js.bundle.mjs'),
    path.join(REPO, 'vendor', 'supabase-js', 'supabase-js-2.119.2.min.js')].filter(Boolean);
  return c.find(p => { try { return fs.statSync(p).isFile(); } catch (_) { return false; } }) || null;
}
function loadPlaywright() { try { return require('playwright'); } catch (_) { return null; } }

function makeStub(opts) {
  const o = opts || {};
  const PORT = Number(o.port || 0);
  const LOG = [];
  const USERS = Object.assign({}, o.users || {});   // uid -> { email, meta, anon, password }
  const T = o.tables || {};                           // jadval -> qatorlar
  const RPC = o.rpc || {};                            // fn -> (args, uid) => { status, body } | qiymat
  const FAIL = o.fail || {};                          // jadval -> HTTP holat (o'qish xatosi)
  let ORIGIN = '';
  const anonKey = () => jwt({ role: 'anon', iss: 'supabase', iat: now(), exp: now() + 86400 });
  function userObj(uid) {
    const u = USERS[uid] || { email: null, meta: {}, anon: true };
    return { id: uid, aud: 'authenticated', role: 'authenticated', email: u.email || null, phone: '', is_anonymous: !!u.anon,
      app_metadata: { provider: u.anon ? 'anonymous' : 'email', providers: u.anon ? [] : ['email'] }, user_metadata: u.meta || {},
      identities: [], created_at: '2026-12-01T00:00:00Z', updated_at: new Date().toISOString() };
  }
  function session(uid) {
    const exp = now() + 3600;
    return { access_token: jwt({ sub: uid, role: 'authenticated', aud: 'authenticated', exp, iat: now(), is_anonymous: !!(USERS[uid] || { anon: true }).anon }),
      token_type: 'bearer', expires_in: 3600, expires_at: exp, refresh_token: 'rt-' + uid, user: userObj(uid) };
  }
  // RLS taqlidi: standart — users / child_claims / progress faqat o'ziniki; qolganlari — opts.rls(table, rows, uid) bo'lsa o'sha.
  function visible(table, rows, uid) {
    if (typeof o.rls === 'function') { const r = o.rls(table, rows, uid); if (r) return r; }
    if (table === 'users' || table === 'progress') return rows.filter(r => r.id === uid);
    if (table === 'child_claims') return rows.filter(r => r.uid === uid);
    return rows;
  }
  function rest(table, qs, uid) {
    let rows = visible(table, (T[table] || []).slice(), uid);
    for (const [k, v] of qs) {
      if (['select', 'order', 'limit', 'offset'].includes(k)) continue;
      const m = /^eq\.(.*)$/.exec(v); if (m) rows = rows.filter(r => String(r[k]) === m[1]);
    }
    return rows;
  }
  const body = req => new Promise(r => { let d = ''; req.on('data', c => d += c); req.on('end', () => r(d)); });
  const send = (res, code, obj, type) => { res.writeHead(code, { 'Content-Type': type || 'application/json', 'Access-Control-Allow-Origin': '*' });
    res.end(typeof obj === 'string' || Buffer.isBuffer(obj) ? obj : JSON.stringify(obj)); };
  const server = http.createServer(async (req, res) => {
    const u = new URL(req.url, ORIGIN || 'http://127.0.0.1');
    const bearer = String(req.headers.authorization || '').replace(/^Bearer\s+/i, '');
    const uid = (dec(bearer) || {}).sub || null;
    if (u.pathname.startsWith('/auth/v1/')) {
      const b = await body(req); LOG.push(['auth', req.method, u.pathname + u.search]);
      let j = {}; try { j = JSON.parse(b || '{}'); } catch (_) {}
      if (u.pathname === '/auth/v1/signup') {
        if (!j.email && !j.phone) { const id = 'anon-' + crypto.randomBytes(4).toString('hex'); USERS[id] = { email: null, meta: {}, anon: true }; return send(res, 200, session(id)); }
        return send(res, 400, { msg: 'not emulated' });
      }
      if (u.pathname === '/auth/v1/user') return uid ? send(res, 200, userObj(uid)) : send(res, 401, { msg: 'no' });
      if (u.pathname === '/auth/v1/token') {
        if (u.searchParams.get('grant_type') === 'password') {
          const id = Object.keys(USERS).find(k => USERS[k].email && USERS[k].email === j.email && USERS[k].password && USERS[k].password === j.password);
          return id ? send(res, 200, session(id)) : send(res, 400, { error: 'invalid_grant', error_description: 'Invalid login credentials' });
        }
        const id = String(j.refresh_token || '').replace(/^rt-/, ''); return id ? send(res, 200, session(id)) : send(res, 400, {});
      }
      if (u.pathname === '/auth/v1/logout') { res.writeHead(204); return res.end(); }
      return send(res, 200, {});
    }
    if (u.pathname.startsWith('/rest/v1/')) {
      const tail = u.pathname.slice('/rest/v1/'.length);
      if (tail.startsWith('rpc/')) {
        const fn = tail.slice(4), b = await body(req); let args = {}; try { args = JSON.parse(b || '{}'); } catch (_) {}
        LOG.push(['rpc', req.method, fn, uid || 'anon', args]);
        const h = RPC[fn];
        if (!h) return send(res, 200, 'null');
        const r = await h(args, uid);
        if (r && r.__status) return send(res, r.__status, r.body || {});
        return send(res, 200, r === undefined ? null : r);
      }
      LOG.push(['rest', req.method, tail, uid || 'anon']);
      if (FAIL[tail] && (req.method === 'GET' || req.method === 'HEAD')) return send(res, FAIL[tail], { code: 'XX000', message: 'sinov: o‘qish xatosi (' + tail + ')' });
      if (req.method !== 'GET' && req.method !== 'HEAD') { await body(req); return send(res, 201, '[]'); }
      return send(res, 200, rest(tail, [...u.searchParams.entries()], uid));
    }
    if (u.pathname.startsWith('/authapi/')) return send(res, 200, { ok: false });
    if (u.pathname === '/sb/sb-config.js') return send(res, 200, `export const SUPABASE_URL=${JSON.stringify(ORIGIN)};export const SUPABASE_ANON_KEY=${JSON.stringify(anonKey())};export const STORAGE_BUCKET="public";`, MIME['.js']);
    const f = u.pathname === '/' ? '/index.html' : u.pathname;
    const fp = path.join(REPO, path.normalize(decodeURIComponent(f)).replace(/^(\.\.[/\\])+/, ''));
    if (!fp.startsWith(REPO + path.sep) || !fs.existsSync(fp) || fs.statSync(fp).isDirectory()) return send(res, 404, 'nf', 'text/plain');
    let data = fs.readFileSync(fp);
    if (fp.endsWith('.html')) data = Buffer.from(data.toString('utf8').replace(/https:\/\/www\.gstatic\.com\/firebasejs\/10\.12\.5/g, '/sb'));
    send(res, 200, data, MIME[path.extname(fp)] || 'application/octet-stream');
  });
  return {
    server, LOG, USERS, T, session,
    get ORIGIN() { return ORIGIN; },
    listen() { return new Promise(r => server.listen(PORT, '127.0.0.1', () => { ORIGIN = `http://127.0.0.1:${server.address().port}`; r(ORIGIN); })); },
    close() { return new Promise(r => server.close(() => r())); },
  };
}

// Brauzer konteksti: 127.0.0.1 dan boshqa hamma xost yopiq; esm.sh — lokal supabase-js to'plami.
async function newContext(browser, bundle, viewport) {
  // reducedMotion — bosh sahifa raqamlari «sanab chiqish» animatsiyasisiz (o'rtadagi qiymat o'qilmasin); serviceWorkers — sw.js keshi aralashmasin
  const ctx = await browser.newContext({ viewport: viewport || { width: 1280, height: 900 }, serviceWorkers: 'block', reducedMotion: 'reduce' });
  const BUNDLE = fs.readFileSync(bundle);
  await ctx.route(url => { try { return new URL(url).hostname !== '127.0.0.1'; } catch (_) { return false; } }, route => {
    const h = new URL(route.request().url()).hostname;
    if (h === 'esm.sh') return route.fulfill({ status: 200, contentType: 'text/javascript', headers: { 'Access-Control-Allow-Origin': '*' }, body: BUNDLE });
    return route.abort();
  });
  return ctx;
}

module.exports = { makeStub, newContext, bundlePath, loadPlaywright, REPO };
