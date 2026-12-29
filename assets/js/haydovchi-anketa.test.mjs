// haydovchi-anketa.test.mjs — haydovchi.html (avtobus kuzatuvi) va ishga-qabul.html (anketa qoralamasi, oy maydoni): sahifalardagi haqiqiy kod.
//   node --test assets/js/haydovchi-anketa.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const R = f => readFileSync(new URL('../../' + f, import.meta.url), 'utf8');
const HAY = R('haydovchi.html'), ISH = R('ishga-qabul.html'), ADM = R('admin.html');
const tick = () => new Promise(r => setImmediate(r));

function haydovchi(href, store = {}) {
  const src = /<script type="module">([\s\S]*?)<\/script>/.exec(HAY)[1].replace(/^\s*import .*$/gm, '');
  const els = {}, docH = {}, winH = {}, calls = [], timers = [];
  const el = id => els[id] || (els[id] = { id, style: {}, innerHTML: '', value: '', querySelectorAll: () => [] });
  const nav = { wake: 0, locks: [], pos: null };
  const loc = { href, reloads: 0, reload() { this.reloads++; }, get search() { return new URL(this.href).search; }, get hash() { return new URL(this.href).hash; } };
  const clock = { now: 1e12 }; class D extends Date { constructor(...a) { super(...(a.length ? a : [clock.now])); } static now() { return clock.now; } }
  const navigator = {
    wakeLock: { request: async () => { nav.wake++; const l = { released: false, h: null, addEventListener(_e, f) { this.h = f; }, async release() { this.released = true; this.h && this.h(); } }; nav.locks.push(l); return l; } },
    geolocation: { watchPosition: ok => { nav.pos = ok; return 1; }, clearWatch() {} } };
  const document = { visibilityState: 'visible', getElementById: el, addEventListener: (e, f) => { docH[e] = f; } };
  const st = { net: true };
  const env = { document, navigator, location: loc, Date: D, window: { addEventListener: (e, f) => { winH[e] = f; } },
    history: { replaceState: (_a, _b, u) => { loc.href = String(u); } }, alert() {},
    localStorage: { getItem: k => store[k] ?? null, setItem: (k, v) => { store[k] = String(v); }, removeItem: k => { delete store[k]; } },
    setInterval: f => { timers.push(f); return timers.length; }, clearInterval() {},
    initializeApp: () => ({}), getFirestore: () => ({}), doc: () => ({}), getDoc: async () => ({ exists: () => true, data: () => ({ name: 'Sinov' }) }),
    rpc: async (n, a) => { calls.push([n, a]); if (!st.net) throw new Error('net'); return { ok: true }; } };
  new Function(...Object.keys(env), src)(...Object.values(env));
  return { els, el, nav, loc, clock, docH, winH, document, calls, timers, store, st };
}

test('haydovchi: boshqa ilovadan qaytganda ekranni yoniq tutish yana so‘raladi va joylashuv darhol ketadi', async () => {
  const h = haydovchi('https://sinov.uz/haydovchi.html?y=yol&kalit=ESKI'); await tick(); await tick();
  h.el('f-start').onclick(); await tick();
  h.nav.pos({ coords: { latitude: 40, longitude: 72 } }); await tick();
  assert.equal(h.nav.wake, 1);
  await h.nav.locks[0].release(); h.document.visibilityState = 'hidden'; h.docH.visibilitychange(); await tick();
  assert.equal(h.nav.wake, 1, 'yashirin paytda so‘ralmaydi');
  const before = h.calls.length;
  h.document.visibilityState = 'visible'; h.docH.visibilitychange(); await tick();
  assert.equal(h.nav.wake, 2); assert.equal(h.calls.length, before + 1);
});

test('haydovchi: 30 soniyadan beri yuborilmasa ogohlantirish chiqadi, tiklansa yo‘qoladi', async () => {
  const h = haydovchi('https://sinov.uz/haydovchi.html?y=yol&kalit=ESKI'); await tick(); await tick();
  h.el('f-start').onclick(); await tick(); h.nav.pos({ coords: { latitude: 40, longitude: 72 } }); await tick();
  const st = h.el('st'); assert.match(st.innerHTML, /ulashilmoqda/);
  h.st.net = false; h.clock.now += 35000; h.timers[0](); await tick();
  assert.match(st.innerHTML, /35 soniyadan beri yuborilmayapti/); assert.doesNotMatch(st.innerHTML, /ulashilmoqda/);
  h.st.net = true; h.timers[0](); await tick();
  assert.match(st.innerHTML, /ulashilmoqda/); assert.doesNotMatch(st.innerHTML, /yuborilmayapti|Ulanish xatosi/);
});

test('haydovchi: kalit # qismidan o‘qiladi va manzildan olinadi; eski ?kalit= havola ham ishlaydi; paneldagi havola # bilan', async () => {
  for (const u of ['?y=yol#kalit=YANGI', '?y=yol&kalit=YANGI']) {
    const h = haydovchi('https://sinov.uz/haydovchi.html' + u, { iqror_bus_route_key: 'ESKI' }); await tick(); await tick();
    assert.equal(h.store.iqror_bus_route_key, 'YANGI'); assert.equal(h.loc.href, 'https://sinov.uz/haydovchi.html?y=yol');
    h.loc.href += '#kalit=UCHINCHI'; h.winH.hashchange(); assert.equal(h.loc.reloads, 1, 'ochiq sahifada yangi havola');
  }
  assert.match(ADM, /haydovchi\.html\?y=\$\{encodeURIComponent\(r\._id\)\}#kalit=/);
  assert.ok(!/haydovchi\.html\?[^`]*&kalit=/.test(ADM));
});

const cut = (a, b) => { const i = ISH.indexOf(a); assert.ok(i > 0, a); return ISH.slice(i, ISH.indexOf(b, i)); };
test('anketa: qoralama 24 soatdan keyin o‘chadi; vaqti yozilmagan eski qoralamaga vaqt shu paytdan sanaladi', () => {
  const src = cut('  function save(){', '  function loadProfile()');
  const H = 3600e3, clock = { now: 1e12 }, D = { now: () => clock.now };
  const run = store => new Function('S', 'LS_DRAFT', 'localStorage', 'Date', src + '; return {save,loadDraft};')({ v: 1, lang: 'uz' }, 'q',
    { getItem: k => store[k] ?? null, setItem: (k, v) => { store[k] = v; }, removeItem: k => { delete store[k]; } }, D);
  const store = {}, a = run(store); a.save();
  clock.now += 23 * H; assert.equal(a.loadDraft().lang, 'uz');
  clock.now += 2 * H; assert.equal(a.loadDraft(), null); assert.equal(store.q, undefined);
  store.q = JSON.stringify({ v: 1, lang: 'ru' }); assert.equal(a.loadDraft().lang, 'ru');
  clock.now += 25 * H; assert.equal(a.loadDraft(), null); assert.equal(store.q, undefined);
});

test('anketa: oy maydoni qo‘llanmagan brauzerda namuna chiqadi va oddiy yozuvlar o‘qiladi', () => {
  const src = cut('  const MONTH_OK=', '  const fmtMonth=');
  const run = ok => new Function('document', 'inp', 't', 'monthNow', src + '; return {normMonth,monthInp};')(
    { createElement: () => ({ type: 'text', setAttribute(_k, v) { if (ok) this.type = v; } }) }, (p, o) => o, k => k, () => '2026-01');
  const x = run(false);
  for (const v of ['2020-03', '03.2020', '3/2020', ' 03 2020 ', '2020.3']) assert.equal(x.normMonth(v), '2020-03', v);
  for (const v of ['', '13.2020', '2020', 'mart 2020', '00.2020', '03.20']) assert.equal(x.normMonth(v), null, v);
  assert.deepEqual(x.monthInp('a'), { ph: 'monthPh', max: 10 });
  assert.deepEqual(run(true).monthInp('a'), { type: 'month', maxv: '2026-01' });
  assert.equal(ISH.split('monthPh:"').length, 3); assert.equal(ISH.split('monthFmt:"').length, 3);
  assert.match(cut("if(step==='exp'){", "if(step==='ref'){"), /normMonth\(j\[k\]\)/);
});
