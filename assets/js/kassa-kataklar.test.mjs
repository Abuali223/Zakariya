// «Kassa» — Kirim / Chiqim kataklari va kun almashishi (egasi, 2026-12-26):  node --test assets/js/kassa-kataklar.test.mjs
//   Kun yopilgach kataklarda shu kunning kirim va chiqimi (sanasi bilan) turadi; Toshkent vaqti bilan 00:00 dan keyin sahifa o'zi yangi kunga o'tadi.
//   Ma'lumotlar to'qima; DOM — kichik o'rinbosar, vaqt — node:test soati.
import test from 'node:test';
import assert from 'node:assert/strict';
import { flowTiles, tkDayAt, renderKassa } from './fin-kassa.js';

const D = (day, o) => ({ id: 'cd_' + day, day, status: 'closed', opening: 1000000, receipts: 15030003, payouts: 4995000, receiptsLive: 15030003, payoutsLive: 4995000, closing: 11035003, docs: 12, voids: 1, diff: 0, ...o });
const T = '2027-01-08', sum = f => [f.rec, f.pay, f.recNote, f.payNote];

test('kataklar: ochiq kun — avvalgidek; kecha ochilib yopilmagan kun — «bugungi» deyilmaydi', () => {
  const od = D(T, { status: 'open', receipts: null, payouts: null, receiptsLive: 500000, payoutsLive: 200000, docs: 3, voids: 0 });
  assert.deepEqual(sum(flowTiles(od, D('2027-01-07'), T)), [500000, 200000, 'bugungi ochiq kun', '3 ta hujjat']);
  assert.deepEqual(sum(flowTiles({ ...od, docs: 3, voids: 1 }, null, '2027-01-09')), [500000, 200000, 'ochiq kun: 08.01.2027', '3 ta hujjat, 1 tasi bekor']);
  assert.deepEqual(sum(flowTiles({ ...od, receiptsLive: 0, payoutsLive: 0, docs: 0 }, D('2027-01-07'), T)), [0, 0, 'bugungi ochiq kun', '0 ta hujjat']);
});
test('kataklar: bugungi kun yopilgan / tekshirilgan — shu kunning jamlari sanasi bilan', () => {
  assert.deepEqual(sum(flowTiles(null, D(T), T)), [15030003, 4995000, '08.01.2027 · Yopilgan', '08.01.2027 · 12 ta hujjat, 1 tasi bekor']);
  assert.equal(flowTiles(null, D(T, { status: 'verified' }), T).recNote, '08.01.2027 · Tekshirilgan');
});
test('kataklar: kun almashgan, hali hujjat yo‘q / birorta kun yo‘q / to‘xtatilgan kassa — 0 va bugungi sana', () => {
  const zero = [0, 0, '09.01.2027 · ochiq kun yo‘q', '09.01.2027 · ochiq kun yo‘q'];
  assert.deepEqual(sum(flowTiles(null, D(T), '2027-01-09')), zero);
  assert.deepEqual(sum(flowTiles(null, null, '2027-01-09')), zero);
});
test('Toshkent sanasi 00:00 da almashadi (UTC 19:00)', () => {
  assert.equal(tkDayAt(Date.parse('2027-01-08T18:59:59.999Z')), '2027-01-08');
  assert.equal(tkDayAt(Date.parse('2027-01-08T19:00:00Z')), '2027-01-09');
  assert.equal(tkDayAt(Date.parse('2027-12-31T19:00:00Z')), '2028-01-01');
});

// ---------------------------------------------------------------- ochiq turgan sahifa
const ON = {};   // tinglovchilar modulda bir marta ulanadi — hamma sinovga umumiy
const settle = async () => { for (let i = 0; i < 12; i++) await Promise.resolve(); };
//   skew — server soati qurilma soatidan qancha oldinda (ms); stateFor — server holati (sana → {openDay, lastDay, …})
async function page(t, { at, skew = 0, stateFor }) {
  t.mock.timers.enable({ apis: ['setInterval', 'setTimeout', 'Date'], now: Date.parse(at) - skew });
  const el = () => { const cls = new Set(); return { innerHTML: '', dataset: {}, querySelectorAll: () => [], querySelector: () => null, classList: { add: c => cls.add(c), remove: c => cls.delete(c), contains: c => cls.has(c) } }; };
  const els = { '#view': el(), '#ks-actions': el(), '#ks-body': el(), '#modal-bg': el() }, S = { calls: 0, fail: false, hold: null, els };
  globalThis.document = { hidden: false, addEventListener: (k, f) => { ON[k] = f; }, querySelectorAll: () => [] }; globalThis.window = { addEventListener: (k, f) => { ON[k] = f; } };
  const state = () => { const ms = Date.now() + skew, today = tkDayAt(ms);
    return { today, now: new Date(ms).toISOString(), version: 71, kassaGoLive: today, balance: 11035003, openDay: null, lastDay: null, blockReason: null, t1: 1, pending: {}, cashStep: 500,
      desk: { id: 'main', started: true, startDay: '2027-01-01', openingAmount: 0 }, me: { uid: 'u1', operator: true }, ...stateFor(today) }; };
  const ctx = { $: s => els[s] || null, esc: s => String(s == null ? '' : s), toast: () => {}, SESSION: { role: 'cashier' },
    rpc: async fn => { if (fn === 'kassa_refs') return { desks: [{ id: 'main', name: 'Asosiy' }], rules: [], articles: [] };
      S.calls++; const st = state(); if (S.hold) await S.hold; if (S.fail) throw new Error('Failed to fetch'); return { ok: true, state: st, docs: [], days: [], requests: [], names: {} }; } };
  await renderKassa(ctx); await settle();
  S.tiles = () => [...els['#ks-body'].innerHTML.matchAll(/k-l">([^<]*)<\/div><div class="k-v">([^<]*)<\/div><div class="k-d">([^<]*)</g)].map(m => m.slice(1, 4).join(' | '));
  S.go = async ms => { t.mock.timers.tick(ms); await settle(); };
  S.end = async () => { delete els['#ks-body']; await S.go(15000); t.mock.timers.reset(); };   // bo'limdan chiqish — tekshiruv to'xtaydi
  return S;
}
const closed08 = today => ({ lastDay: D('2027-01-08'), blockReason: today === '2027-01-08' ? 'day_closed' : null });
const WAS = ['Oxirgi qoldiq | 11 035 003 so‘m | 08.01.2027 · Yopilgan', 'Kirim | 15 030 003 so‘m | 08.01.2027 · Yopilgan', 'Chiqim | 4 995 000 so‘m | 08.01.2027 · 12 ta hujjat, 1 tasi bekor', 'Kassadagi qoldiq | 11 035 003 so‘m | &nbsp;'];
const NOW = [WAS[0], 'Kirim | 0 so‘m | 09.01.2027 · ochiq kun yo‘q', 'Chiqim | 0 so‘m | 09.01.2027 · ochiq kun yo‘q', WAS[3]];

test('ochiq turgan sahifa: 00:00 gacha so‘rov yo‘q, keyin o‘zi yangi kunga o‘tadi; qoldiq kataklari o‘zgarmaydi', async t => {
  const p = await page(t, { at: '2027-01-08T23:58:00+05:00', stateFor: closed08 });
  assert.deepEqual(p.tiles(), WAS); assert.equal(p.calls, 1);
  await p.go(105000); assert.deepEqual(p.tiles(), WAS); assert.equal(p.calls, 1);
  await p.go(30000); assert.deepEqual(p.tiles(), NOW); assert.equal(p.calls, 2);
  assert.doesNotMatch(p.els['#ks-body'].innerHTML, /Bugungi kun yopilgan/);
  await p.go(600000); assert.equal(p.calls, 2, 'keyin yana so‘rov yubormaydi'); await p.end();
});
test('qurilma soati xato (3 soat orqada / 2 kun oldinda) — server vaqti hal qiladi', async t => {
  for (const skew of [3 * 3600e3, -48 * 3600e3]) {
    const p = await page(t, { at: '2027-01-08T23:59:00+05:00', skew, stateFor: closed08 });
    assert.deepEqual(p.tiles(), WAS); await p.go(45000); assert.equal(p.calls, 1); await p.go(30000); assert.deepEqual(p.tiles(), NOW); assert.equal(p.calls, 2);
    await p.end();
  }
});
test('uxlagan telefon: ochilgan zahoti yangilanadi; shu orada ochilgan yangi kun ham ko‘rinadi', async t => {
  const p = await page(t, { at: '2027-01-08T20:00:00+05:00', stateFor: d => d === '2027-01-08' ? closed08(d) : { lastDay: D('2027-01-08'), openDay: D(d, { status: 'open', opening: 11035003, receiptsLive: 700000, payoutsLive: 0, docs: 1, voids: 0 }) } });
  t.mock.timers.setTime(Date.parse('2027-01-09T09:00:00+05:00')); await settle();
  ON.visibilitychange(); await settle();
  assert.deepEqual(p.tiles().slice(0, 3), ['Kun boshi | 11 035 003 so‘m | 09.01.2027 · Ochiq', 'Kirim | 700 000 so‘m | bugungi ochiq kun', 'Chiqim | 0 so‘m | 1 ta hujjat']); await p.end();
});
test('internet yo‘q — eski ko‘rinish sanasi bilan turadi, ulangach yangilanadi', async t => {
  const p = await page(t, { at: '2027-01-08T23:59:50+05:00', stateFor: closed08 });
  p.fail = true; await p.go(60000); assert.deepEqual(p.tiles(), WAS); assert.ok(p.calls > 1);
  p.fail = false; await p.go(15000); assert.deepEqual(p.tiles(), NOW); await p.end();
});
test('oyna ochiq (summa kiritilyapti) — tegilmaydi, yopilgach yangilanadi; so‘rov ketayotganda ochilgan oyna ham', async t => {
  const p = await page(t, { at: '2027-01-08T23:59:50+05:00', stateFor: closed08 }), mb = p.els['#modal-bg'].classList;
  mb.add('show'); await p.go(60000); assert.equal(p.calls, 1); assert.deepEqual(p.tiles(), WAS);
  mb.remove('show'); let free; p.hold = new Promise(r => { free = r; }); await p.go(15000); assert.equal(p.calls, 2);
  await p.go(60000); assert.equal(p.calls, 2, 'javob kutilayotganda ikkinchi so‘rov yo‘q');
  mb.add('show'); free(); p.hold = null; await settle(); assert.deepEqual(p.tiles(), WAS);
  mb.remove('show'); await p.go(15000); assert.deepEqual(p.tiles(), NOW); await p.end();
});
test('boshqa bo‘limga o‘tilgan — tekshiruv to‘xtaydi', async t => {
  const p = await page(t, { at: '2027-01-08T23:59:50+05:00', stateFor: closed08 });
  delete p.els['#ks-body']; await p.go(60000); assert.equal(p.calls, 1); await p.end();
});
