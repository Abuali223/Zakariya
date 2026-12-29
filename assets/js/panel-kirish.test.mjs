// panel-kirish.test.mjs — admin.html: kirishda tarmoq uzilsa seans o'chmasin; sekin internetda ishlamaydigan kirish oynasi chiqmasin.
//   node --test assets/js/panel-kirish.test.mjs   — sahifadagi haqiqiy kod, soxta DOM / baza. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
const R = f => readFileSync(new URL('../../' + f, import.meta.url), 'utf8');
const A = R('admin.html');
const el = () => ({ style: {}, textContent: '', attrs: {}, setAttribute(k, v) { this.attrs[k] = v; }, getAttribute(k) { return this.attrs[k] ?? null; } });

function boot({ fail = 0, role = 'kassir', order = [], slow = 0 } = {}) {
  const a = A.indexOf('let bootUid=null;'), b = A.indexOf('\n});\nfunction show(which)', a), ui = {}, rec = { out: 0, shown: [], reads: 0, waits: [] };
  const $ = s => (ui[s] = ui[s] || el());
  const ctx = vm.createContext({ $, db: {}, auth: {}, doc: (_d, c, id) => ({ c, id }), setTimeout: (f, ms) => { rec.waits.push(ms); setImmediate(f); }, VIEW_GEN: 0, currentTab: '', SESSION: {},
    getDoc: async r => { order.push(r.c); if (r.c === 'users') { rec.reads++; if (slow) await new Promise(r2 => setTimeout(r2, slow)); if (rec.reads <= fail) throw new Error('Failed to fetch'); return { exists: () => true, data: () => ({ role, status: 'active' }) }; } return { exists: () => false, data: () => undefined }; },
    onAuthStateChanged: (_a, cb) => { ctx.__cb = cb; }, signOut: async () => { rec.out++; }, show: w => rec.shown.push(w), loginAttempted: true, localStorage: { getItem: () => null }, ROLE_LABEL: {}, EXTRA_ROLES_OK: [],
    kassaInit() {}, buildTabs() {}, setupRoleSwitch() {}, openTab() {}, watchBadges() {}, startOutboxSync() {}, kassaProbe() {}, allowedTabs: () => ['payments'] });
  vm.runInContext(A.slice(a, b + 4), ctx);
  return { ctx, ui, rec, go: (uid = 'U1') => ctx.__cb({ uid, email: 'x@example.org', getIdTokenResult: async () => null }) };
}
test('kirish: hisob ikki marta o‘qilmasa — o‘zi qayta urinadi va panel ochiladi, seans joyida', async () => {
  const B = boot({ fail: 2 }); await B.go(); assert.equal(B.rec.reads, 3); assert.equal(B.rec.out, 0); assert.deepEqual(B.rec.shown, ['app']); assert.equal(B.ctx.SESSION.role, 'kassir');
});
test('kirish: hisob umuman o‘qilmasa — chiqarib yuborilmaydi, «huquqi yo‘q» deyilmaydi; qayta urinish va chiqish tugmasi', async () => {
  const B = boot({ fail: 99 }); await B.go(); assert.equal(B.rec.out, 0); assert.deepEqual(B.rec.shown, []); assert.equal(B.ui['#login-err'], undefined);
  assert.match(B.ui['#boot-msg'].textContent, /internetni tekshirib/); assert.equal(B.ui['#boot-act'].style.display, 'flex'); assert.equal(B.ui['#boot'].style.display, 'grid'); assert.equal(B.ui['#login'].style.display, 'none');
});
test('kirish: roli yo‘q hisob — avvalgidek chiqariladi; muharrir va modul sozlamasi hisob bilan birdan so‘raladi', async () => {
  const B = boot({ role: 'parent' }); await B.go(); assert.equal(B.rec.out, 1); assert.deepEqual(B.rec.shown, ['login']); assert.match(B.ui['#login-err'].textContent, /huquqiga ega emas/);
  const order = [], C = boot({ order, slow: 20 }); const p = C.go(); await new Promise(r => setTimeout(r, 5)); assert.deepEqual(order.slice().sort(), ['config', 'notify_settings', 'users']); await p;
});
test('sekin internet: 9 soniyada kod kelmagan bo‘lsa — kirish oynasi emas, tushuntirish; kod tayyor bo‘lsa — kirish oynasi', () => {
  const s = A.indexOf('setTimeout(function(){ var b=document.getElementById(\'boot\')'), src = A.slice(s, A.indexOf('</script>', s));
  const run = st => { const E = { boot: el(), app: el(), login: el(), 'boot-msg': el() }; if (st) E.boot.attrs['data-st'] = st; let f, ms; vm.runInNewContext(src, { document: { getElementById: i => E[i] }, setTimeout: (a, b) => { f = a; ms = b; } }); assert.equal(ms, 9000); f(); return E; };
  for (const st of ['', 'user']) { const E = run(st); assert.equal(E.login.style.display, undefined); assert.match(E['boot-msg'].textContent, /Internet sekin/); }
  const E = run('ready'); assert.equal(E.login.style.display, 'grid'); assert.equal(E.boot.style.display, 'none');
  assert.match(A, /<form [^>]*id="login-form" onsubmit="return false">/); assert.match(A, /id="login-btn"[^>]* disabled>/); assert.match(A, /id="google-btn"[^>]* disabled>/);
  assert.match(A, /\$\('#login-btn'\)\.disabled=false; \$\('#login-btn'\)\.textContent='Kirish'; \$\('#google-btn'\)\.disabled=false;/);
});
test('oldindan yuklash manzillari importlar bilan bir xil; eski Firebase ulanishlari yo‘q', () => {
  const core = R('sb/_core.js').match(/from "\.\.(\/vendor\/[^"]+)"/)[1];
  for (const [f, n] of [['admin.html', 5], ['index.html', 0]]) { const H = R(f), pre = [...H.matchAll(/<link rel="modulepreload" href="([^"]+)">/g)].map(m => m[1]); assert.equal(pre.length, n, f);
    const imp = new Set([...H.matchAll(/^import .* from "([^"]+)";/gm)].map(m => m[1])); for (const u of pre) assert.ok(imp.has(u) || u === '/sb/_core.js' || u === core, f + ' ' + u);
    assert.doesNotMatch(H, /preconnect" href="https:\/\/(www\.gstatic|firestore\.googleapis)|identitytoolkit\.googleapis/, f); }
});
