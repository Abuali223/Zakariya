// tests/sw.test.cjs — sw.js (Service Worker) keshi: maxfiy fayllar keshlanmaydi (audit 2026-12-17, R7-5 / R9-4).
//   API sayt bilan bitta domenda (prod): eski sw.js har bir navigatsiyani — imzolangan /storage/v1/object/sign/... tibbiy ma'lumotnoma
//   va chek fayllarini ham — Cache Storage'ga yozib, chiqish va havola muddati tugagandan keyin ham oflaynda qaytarardi.
//   Sinov sw.js ni vm ichida soxta caches / fetch bilan ishga tushiradi (brauzersiz):
//     1) imzolangan tibbiy fayl (navigatsiya) — SW tegmaydi, keshga yozilmaydi, oflaynda qaytmaydi;
//     2) API yo'llari (/storage, /rest, /auth*, /authapi, /ai, /pay, /realtime, /functions …) va token= li har qanday so'rov — tegilmaydi;
//     3) ilova sahifalari keshlanadi va oflaynda qaytadi; sahifa kaliti so'rov satrisiz (verify.html?id=… dagi kod keshga yozilmaydi);
//     4) statik fayllar (/sb, /vendor, /assets, manifest, ikonlar) — keshlanadi; ro'yxatda yo'q yo'l — tegilmaydi;
//     5) activate: eski keshlar (iqror-v4 — maxfiy fayl qolgan bo'lishi mumkin) o'chiriladi, kesh nomi yangi;
//     6) chiqish (index.html «Chiqish», admin.html «btn-logout») — avval iqror-* keshlar o'chiriladi, keyin signOut.
//     7) kod fayllari «no-cache» bilan so'raladi (o'zgarmagan fayl qayta yuklanmaydi, yangisi darhol keladi);
//     8) yangi sahifa kelgach internet uzilsa — eski reliz moduli berilmaydi; 9) keshda yo'q sahifa — «Internet yo'q», bosh sahifa emas.
//   Ishga tushirish: node --test tests/sw.test.cjs
'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const vm = require('vm');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const SRC = fs.readFileSync(path.join(ROOT, 'sw.js'), 'utf8');
const ORIGIN = 'https://iqror.example';
const SIGNED = ORIGIN + '/storage/v1/object/sign/medical/notes/IQ-9001/0f8fad5b-d9cb-469f-a165-70867728950e.jpg?token=eyJ.sinov.120s';

function harness(pre) {
  const stores = new Map();   // kesh nomi -> Map(url -> javob)
  for (const [name, entries] of Object.entries(pre || {})) stores.set(name, new Map(entries));
  const listeners = {};
  let online = true;
  const keyOf = r => (typeof r === 'string' ? new URL(r, ORIGIN).href : r.url);
  let ver = 1; const inits = [];
  const Resp = (status, body, url, tag) => ({ status, body, url, redirected: false, headers: { get: h => (h === 'etag' ? tag || null : null) }, clone() { return Resp(status, body, url, tag); } });
  const caches = {
    keys: async () => [...stores.keys()],
    delete: async n => stores.delete(n),
    open: async n => {
      if (!stores.has(n)) stores.set(n, new Map());
      const m = stores.get(n);
      return { put: async (rq, rs) => { m.set(keyOf(rq), rs); }, match: async rq => m.get(keyOf(rq)),
        keys: async () => [...m.keys()].map(url => ({ url })), delete: async rq => m.delete(keyOf(rq)) };
    },
    match: async rq => { const k = keyOf(rq); for (const m of stores.values()) if (m.has(k)) return m.get(k); return undefined; },
  };
  const ctx = {
    URL, console, caches, Response: class { constructor(body, o) { this.body = body; this.status = o.status; } },
    self: { location: { origin: ORIGIN }, addEventListener: (t, f) => { listeners[t] = f; }, skipWaiting() {}, clients: { claim: async () => {} } },
    fetch: async (rq, init) => { inits.push([new URL(rq.url).pathname, init && init.cache]); if (!online) throw new TypeError('offline'); const u = new URL(rq.url); return Resp(200, (ver > 1 ? 'V' + ver + ' ' : '') + 'BODY ' + u.pathname, rq.url, '"' + ver + '"'); },
  };
  vm.createContext(ctx);
  vm.runInContext(SRC, ctx);
  async function go(url, mode, method) {
    let p = null;
    listeners.fetch({ request: { method: method || 'GET', url: new URL(url, ORIGIN).href, mode: mode || 'no-cors' }, respondWith: x => { p = x; } });
    if (!p) return { handled: false };
    try { return { handled: true, resp: await p }; } catch (e) { return { handled: true, error: e }; }
  }
  async function activate() { let w; listeners.activate({ waitUntil: x => { w = x; } }); await w; }
  return { go, activate, stores, inits, deploy: () => { ver++; }, setOnline: v => { online = v; }, allKeys: () => [...stores.values()].flatMap(m => [...m.keys()]) };
}

test('1) imzolangan tibbiy fayl (navigatsiya): SW tegmaydi, keshga yozilmaydi, oflaynda qaytarilmaydi', async () => {
  const H = harness();
  const r1 = await H.go(SIGNED, 'navigate');
  assert.equal(r1.handled, false, 'SW imzolangan /storage/ havolasiga javob bermasligi kerak');
  assert.deepEqual(H.allKeys(), [], 'Cache Storage bo\'sh qolishi kerak');
  H.setOnline(false);
  const r2 = await H.go(SIGNED, 'navigate');
  assert.equal(r2.handled, false, 'oflaynda ham keshdan qaytarilmaydi');
});

test('2) API yo\'llari va token= li so\'rovlar — SW tegmaydi (navigatsiya va oddiy so\'rov)', async () => {
  const H = harness();
  const urls = [
    '/storage/v1/object/public/public/images/teachers/1734000000000_a.jpg', '/storage/v1/object/sign/receipts/adv/x.jpg?token=abc',
    '/storage/v1/object/authenticated/medical/notes/x.pdf', '/rest/v1/students?select=*', '/rest/v1/rpc/child_card', '/auth/v1/user',
    '/authapi/tg-status', '/ai/chat', '/pay/click/prepare', '/realtime/v1/websocket', '/functions/v1/x', '/graphql/v1', '/pg/tables',
    '/sb/_core.js?token=abc', '/index.html?access_token=abc', '/admin.html?token=x#y',
  ];
  for (const u of urls) for (const mode of ['navigate', 'no-cors', 'cors']) {
    const r = await H.go(u, mode);
    assert.equal(r.handled, false, `${mode} ${u} — SW tegmasligi kerak`);
  }
  assert.deepEqual(H.allKeys(), []);
});

test('3) ilova sahifalari keshlanadi va oflaynda qaytadi; sahifa kaliti so\'rov satrisiz', async () => {
  const H = harness();
  for (const u of ['/', '/index.html', '/admin.html', '/verify.html?id=0123456789abcdef0123456789abcdef', '/admin/', '/oquv-platforma.html']) {
    const r = await H.go(u, 'navigate');
    assert.equal(r.handled, true, u);
    assert.equal(r.resp.status, 200, u);
  }
  const keys = H.allKeys();
  assert.ok(keys.includes(ORIGIN + '/verify.html'), 'verify.html so\'rov satrisiz kalit bilan: ' + keys.join(', '));
  assert.ok(!keys.some(k => /[?#]/.test(k) && !/\?v=/.test(k)), 'sahifa kaliti so\'rov satrisiz bo\'lishi kerak: ' + keys.join(', '));
  H.setOnline(false);
  const off = await H.go('/verify.html?id=boshqa', 'navigate');
  assert.equal(off.handled, true);
  assert.equal(off.resp && off.resp.body, 'BODY /verify.html', 'oflaynda keshdagi sahifa');
  const adm = await H.go('/admin.html', 'navigate');
  assert.equal(adm.resp && adm.resp.body, 'BODY /admin.html');
});

test('7) kod har safar serverdan so\'raladi, lekin o\'zgarmagani qayta yuklanmaydi (no-cache); deploy darhol ko\'rinadi', async () => {
  const H = harness();
  for (const u of ['/admin.html', '/assets/js/chat.js', '/vendor/qr/qrcode.js', '/manifest.json']) await H.go(u, 'navigate');
  await H.go('/assets/iqror-logo.jpg', 'no-cors');
  assert.deepEqual(H.inits.map(x => x[1]), ['no-cache', 'no-cache', 'no-cache', 'no-cache', undefined]);
  H.deploy();
  assert.equal((await H.go('/admin.html', 'navigate')).resp.body, 'V2 BODY /admin.html');
});

test('8) yangi sahifa + uzilgan internet: avvalgi reliz moduli berilmaydi; o\'zgarmagan relizda kesh ishlaydi', async () => {
  const H = harness();
  for (const u of ['/index.html', '/assets/js/chat.js', '/assets/iqror-logo.jpg']) await H.go(u, 'no-cors');
  await H.go('/index.html', 'navigate'); H.setOnline(false);
  assert.equal((await H.go('/assets/js/chat.js', 'cors')).resp.body, 'BODY /assets/js/chat.js');
  H.setOnline(true); H.deploy(); await H.go('/index.html', 'navigate'); H.setOnline(false);
  const r = await H.go('/assets/js/chat.js', 'cors');
  assert.ok(r.error, 'eski modul o\'rniga xato');
  assert.equal((await H.go('/index.html', 'navigate')).resp.body, 'V2 BODY /index.html');
  assert.ok((await H.go('/assets/iqror-logo.jpg', 'no-cors')).resp, 'rasm keshda qoladi');
});

test('9) oflaynda keshda yo\'q sahifa — «Internet yo\'q»; «/» va /index.html — bitta sahifa', async () => {
  const H = harness();
  await H.go('/', 'navigate'); H.setOnline(false);
  for (const u of ['/verify.html?id=1', '/haydovchi.html', '/admin.html']) {
    const r = await H.go(u, 'navigate');
    assert.equal(r.resp.status, 503, u); assert.match(r.resp.body, /Internet yo/);
  }
  assert.equal((await H.go('/index.html', 'navigate')).resp.body, 'BODY /');
});

test('4) statik fayllar keshlanadi; ro\'yxatda yo\'q yo\'l va boshqa origin / POST — tegilmaydi', async () => {
  const H = harness();
  for (const u of ['/sb/_core.js?v=3', '/vendor/qr/qrcode.js', '/assets/iqror-logo.jpg', '/manifest.json', '/icon-192.png']) {
    const r = await H.go(u, 'no-cors');
    assert.equal(r.handled, true, u);
  }
  assert.equal(H.allKeys().length, 5, H.allKeys().join(', '));
  for (const u of ['/some/other/path', '/api/x.json', '/uploads', '/sw.js', '/storage', 'https://boshqa.example/index.html']) {
    const r = await H.go(u, 'navigate');
    assert.equal(r.handled, false, u);
  }
  const post = await H.go('/index.html', 'navigate', 'POST');
  assert.equal(post.handled, false);
});

test('5) activate: eski keshlar (iqror-v4) o\'chiriladi, kesh nomi yangilangan', async () => {
  const old = new Map([[SIGNED, { status: 200, body: 'FICTIONAL-MEDICAL-NOTE-SCAN' }]]);
  const H = harness({ 'iqror-v4': [...old] });
  await H.activate();
  assert.ok(!H.stores.has('iqror-v4'), 'iqror-v4 o\'chirilishi kerak');
  await H.go('/index.html', 'navigate');
  const names = [...H.stores.keys()];
  assert.equal(names.length, 1);
  assert.notEqual(names[0], 'iqror-v4', 'kesh nomi oshirilishi kerak');
  H.setOnline(false);
  const r = await H.go(SIGNED, 'navigate');
  assert.equal(r.handled, false, 'eski keshdagi maxfiy fayl qaytmaydi');
});

test('6) chiqish: index.html va admin.html — avval iqror-* keshlar o\'chiriladi, keyin signOut', () => {
  const idx = fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8');
  const adm = fs.readFileSync(path.join(ROOT, 'admin.html'), 'utf8');
  const out = (idx.match(/getElementById\('auth-out'\)\.onclick=[\s\S]{0,400}?signOut\(auth\)/) || [''])[0];
  assert.match(out, /caches\.delete/, 'index.html «Chiqish» keshlarni o\'chirishi kerak');
  assert.match(out, /\/\^iqror-\//, 'faqat iqror-* keshlar');
  const lo = (adm.match(/\$\('#btn-logout'\)\.addEventListener\('click',[^\n]*/) || [''])[0];
  assert.match(lo, /swCachesClear\(\)\.then\(\(\)=>signOut\(auth\)\)/, 'admin.html btn-logout avval keshni tozalashi kerak');
  assert.match(adm, /function swCachesClear\(\)\{[^\n]*caches\.delete/, 'swCachesClear iqror-* keshlarni o\'chiradi');
});
