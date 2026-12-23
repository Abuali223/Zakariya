// bulk-remind.test.mjs — «Moliya → Qarzdorlar» → ommaviy eslatma: admin.html BULK-REMIND bloki fayldan o'qib sinaladi.
//   node --test assets/js/bulk-remind.test.mjs
//   Server bir so'rovda ≤50 ta qabul qiladi; 330 ta belgilansa 50 tadan navbatma-navbat. Umumiy to'siq yoki butun guruh xato
//   bo'lsa qolgan guruhlar serverga yuborilmaydi. Server soxta (haqiqiy SMS yo'q), ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// BULK-REMIND:BEGIN'), b = ADM.indexOf('// BULK-REMIND:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const B = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(block + '\n;this.__b = { BULK_REMIND_CHUNK, BULK_REMIND_STOP, bulkRemindChunks, bulkRemindRun, bulkRemindReasons, bulkRemindConfirmText };', ctx);
  return ctx.__b;
})();
const ids = n => Array.from({ length: n }, (_, i) => 'IQ-' + String(i + 1).padStart(4, '0'));
const plain = o => JSON.parse(JSON.stringify(o));

// Soxta server: har so'rovni yozib boradi; har o'quvchi uchun javobni fn(sid, preview, callNo) beradi.
function fakeServer(fn, extra) {
  const calls = [];
  const post = async (path, body) => {
    calls.push({ path, n: body.studentIds.length, preview: !!body.preview, ids: body.studentIds.slice() });
    if (body.studentIds.length > 50) return { ok: false, error: 'Bir martada ko‘pi bilan 50 ta o‘quvchiga eslatma yuboriladi.' };
    const hook = extra && extra(calls.length, body); if (hook) return hook;
    const results = body.studentIds.map(sid => Object.assign({ studentId: sid, name: 'N' + sid, phone: '+998 90 *** ** 11', due: 100 }, fn(sid, !!body.preview, calls.length)));
    const out = { ok: true, preview: !!body.preview, dry: false, results };
    if (body.preview) out.limits = { perHour: 60, perDay: 500, usedHour: 0, usedDay: 0, left: 60 };
    return out;
  };
  return { post, calls };
}

test('blok bitta; server chegarasi 50 bilan bir xil', () => {
  assert.ok(block.length > 0);
  assert.equal((ADM.match(/BULK-REMIND:BEGIN/g) || []).length, 1);
  assert.equal(B.BULK_REMIND_CHUNK, 50);
  const srv = readFileSync(new URL('../../auth/sms-remind.cjs', import.meta.url), 'utf8');
  assert.match(srv, /const BATCH_MAX = 50;/);
  for (const c of ['auth', 'forbidden', 'off', 'disabled', 'quiet', 'limit']) assert.ok(B.BULK_REMIND_STOP.has(c), c);
});

test('bulkRemindChunks: 330 -> 7 guruh (6×50 + 30)', () => {
  const ch = B.bulkRemindChunks(ids(330), 50);
  assert.equal(ch.length, 7);
  assert.deepEqual(plain(ch.map(c => c.length)), [50, 50, 50, 50, 50, 50, 30]);
  assert.deepEqual(plain(B.bulkRemindChunks([], 50)), []);
});

test('ko‘rib chiqish: 330 ta -> 7 so‘rov (har biri ≤50, preview), takrorlar olib tashlanadi, progress, limits', async () => {
  const s = fakeServer(sid => (sid.endsWith('7') ? { status: 'skipped', code: 'nophone', error: 'Ota-ona telefoni kiritilmagan' } : { status: 'ready', message: 'Hurmatli ota-ona…' }));
  const prog = [];
  const list = ids(330).concat(['IQ-0001', ' IQ-0002 ', '', null]);
  const p = await B.bulkRemindRun(list, s.post, { preview: true, onProgress: (d, t) => prog.push([d, t]) });
  assert.equal(p.ok, true);
  assert.equal(s.calls.length, 7);
  assert.ok(s.calls.every(c => c.preview && c.n <= 50 && c.path === 'sms-remind-batch'));
  assert.equal(new Set(s.calls.flatMap(c => c.ids)).size, 330);
  assert.equal(p.results.length, 330);
  assert.equal(p.summary.skipped, 33); assert.equal(p.summary.ready, 297);
  assert.deepEqual(prog.at(-1), [330, 330]);
  assert.equal(p.limits.left, 60);
});

test('yuborish: preview bayrog‘i yo‘q; yig‘ma to‘g‘ri', async () => {
  const s = fakeServer(() => ({ status: 'sent' }));
  const r = await B.bulkRemindRun(ids(120), s.post, {});
  assert.equal(s.calls.length, 3);
  assert.ok(s.calls.every(c => !c.preview));
  assert.equal(r.summary.sent, 120); assert.equal(r.stopped, null);
});

test('limit (2-guruh o‘rtasida) -> qolgan guruhlar serverga YUBORILMAYDI, o‘sha sabab bilan o‘tkaziladi', async () => {
  let sentN = 0;
  const s = fakeServer(() => (++sentN <= 60 ? { status: 'sent' } : { status: 'skipped', code: 'limit', error: 'Soatiga 60 tadan ortiq eslatma yuborib bo‘lmaydi.' }));
  const r = await B.bulkRemindRun(ids(330), s.post, {});
  assert.equal(s.calls.length, 2);                 // 3–7 guruhlar so'ralmadi
  assert.equal(r.summary.sent, 60);
  assert.equal(r.summary.skipped, 270);
  assert.equal(r.results.length, 330);
  assert.equal(r.stopped.code, 'limit');
  assert.ok(r.results.slice(100).every(x => x.status === 'skipped' && x.code === 'limit'));
});

test('tinch soat ko‘rib chiqishda -> 1 ta so‘rovdan keyin to‘xtaydi', async () => {
  const s = fakeServer(() => ({ status: 'skipped', code: 'quiet', error: 'Tinch soat' }));
  const p = await B.bulkRemindRun(ids(200), s.post, { preview: true });
  assert.equal(s.calls.length, 1);
  assert.equal(p.summary.ready, 0); assert.equal(p.results.length, 200);
  assert.ok(p.results.every(x => x.code === 'quiet'));
});

test('butun guruh xato (masalan Eskiz kaliti yo‘q) -> qolganlari yuborilmaydi', async () => {
  const s = fakeServer((sid) => (sid === 'IQ-0003' ? { status: 'skipped', code: 'nophone', error: 'tel yo‘q' } : { status: 'failed', code: 'eskiz', error: 'Eskiz: kirish xatosi' }));
  const r = await B.bulkRemindRun(ids(330), s.post, {});
  assert.equal(s.calls.length, 1);
  assert.equal(r.summary.sent, 0); assert.equal(r.summary.failed, 49);
  assert.equal(r.stopped.code, 'allfail');
  assert.equal(r.results.length, 330);
});

test('qisman xato (bir nechtasi ketdi) -> davom etadi', async () => {
  const s = fakeServer(sid => (sid.endsWith('0') ? { status: 'failed', code: 'eskiz', error: 'rad' } : { status: 'sent' }));
  const r = await B.bulkRemindRun(ids(100), s.post, {});
  assert.equal(s.calls.length, 2); assert.equal(r.summary.failed, 10); assert.equal(r.summary.sent, 90); assert.equal(r.stopped, null);
});

test('birinchi so‘rov rad / aloqa yo‘q -> ok:false (hech narsa bo‘lmagan)', async () => {
  const s1 = fakeServer(() => ({}), () => ({ ok: false, code: 'forbidden', error: 'Ruxsat yo‘q' }));
  const r1 = await B.bulkRemindRun(ids(80), s1.post, {});
  assert.equal(r1.ok, false); assert.match(r1.error, /Ruxsat/); assert.equal(s1.calls.length, 1);
  const s2 = fakeServer(() => ({}), () => ({ ok: false, net: true, error: 'aloqa yo‘q' }));
  const r2 = await B.bulkRemindRun(ids(80), s2.post, {});
  assert.equal(r2.ok, false); assert.equal(r2.net, true);
  const r3 = await B.bulkRemindRun(ids(3), async () => { throw new Error('boom'); }, {});
  assert.equal(r3.ok, false); assert.equal(r3.net, true);
});

test('o‘rtada aloqa uzildi (yuborishda) -> shu guruh «noaniq» xato, qolganlari yuborilmaydi', async () => {
  const s = fakeServer(() => ({ status: 'sent' }), n => (n === 2 ? { ok: false, net: true, error: 'aloqa' } : null));
  const r = await B.bulkRemindRun(ids(150), s.post, {});
  assert.equal(r.ok, true);
  assert.equal(s.calls.length, 2);
  assert.equal(r.summary.sent, 50);
  assert.equal(r.results.slice(50, 100).filter(x => x.status === 'failed' && x.code === 'uncertain').length, 50);
  assert.ok(r.results.slice(100).every(x => x.status === 'skipped'));
  assert.equal(r.results.length, 150);
});

test('SINOV rejimi (dry) yuqoriga uzatiladi', async () => {
  const s = fakeServer(() => ({ status: 'sent', dry: true }), (n, body) => null);
  const post = async (p, b) => Object.assign(await s.post(p, b), { dry: true });
  const r = await B.bulkRemindRun(ids(10), post, {});
  assert.equal(r.dry, true);
});

test('bulkRemindReasons: sabab bo‘yicha guruhlaydi, ko‘pi birinchi', () => {
  const g = B.bulkRemindReasons([{ error: 'A' }, { error: 'B' }, { error: 'A' }, { code: 'nodebt' }, {}]);
  assert.deepEqual(plain(g[0]), { reason: 'A', n: 2 });
  assert.equal(g.length, 4);
});

test('tasdiq matni: soni, jami qarz, namuna ≤8, o‘tkazilganlar guruhlab, limit ogohlantirishi', () => {
  const ready = ids(100).map(sid => ({ studentId: sid, name: 'Ism ' + sid, due: 1000, phone: '+998 90 *** ** 11', message: 'Hurmatli ota-ona' }));
  const skip = [{ studentId: 'X1', error: 'Telefon yo‘q' }, { studentId: 'X2', error: 'Telefon yo‘q' }, { studentId: 'X3', error: 'Bugun yuborilgan' }];
  const t = B.bulkRemindConfirmText({ ready, skip, limits: { perHour: 60, perDay: 500, usedHour: 10, usedDay: 10, left: 50 }, dry: false }, x => x.name, n => n + ' so‘m');
  assert.match(t, /100 ta ota-onaga SMS eslatma yuborilsinmi/);
  assert.match(t, /Jami qarz: 100000 so‘m/);
  assert.equal((t.match(/^• Ism /gm) || []).length, 8);
  assert.match(t, /… yana 92 ta/);
  assert.match(t, /O‘tkaziladi \(3\):\n• 2 ta — Telefon yo‘q\n• 1 ta — Bugun yuborilgan/);
  assert.match(t, /Hozir ko‘pi bilan 50 tasi ketadi, qolgan 50 tasi «limit»/);
  assert.match(t, /Namuna matn:\n«Hurmatli ota-ona»/);
  const t2 = B.bulkRemindConfirmText({ ready: ready.slice(0, 5), skip: [], limits: { perHour: 60, perDay: 500, usedHour: 0, usedDay: 0, left: 60 }, dry: true }, x => x.name, String);
  assert.doesNotMatch(t2, /Server limiti/);
  assert.match(t2, /SINOV rejimi/);
});

test('UI: «Hammasini belgilash» butun ro‘yxatni oladi (50 lik cheklov yo‘q); tugma jadval ustida', () => {
  assert.doesNotMatch(ADM, /Ko‘rinayotganlardan birinchi 50 tasi belgilandi/);
  assert.doesNotMatch(ADM, /c\.checked && boxes\(\)\.filter\(x=>x\.checked\)\.length>50/);
  assert.match(ADM, /id="fin-rsel-btn"[^>]*>☑ Hammasini belgilash \(\$\{debtors\.length\}\)/);
  const card = ADM.slice(ADM.indexOf('const debtCard='), ADM.indexOf('// ---- Sinf (daraja) bo'));
  assert.ok(card.indexOf('id="fin-remind-bulk"') > 0 && card.indexOf('id="fin-remind-bulk"') < card.indexOf('<div class="tablewrap">'), 'tugma jadvaldan oldin');
  assert.equal((ADM.match(/id="fin-remind-bulk"/g) || []).length, 1);
  assert.match(ADM, /bulkRemindRun\(ids, ntfAuthPost, \{ preview:true/);
});
