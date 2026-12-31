// unm-oy.test.mjs — «Biriktirilmagan to'lovlar»: tushgan kuni va oyi (admin.html UNM-OY bloki, haqiqiy payDay / tkDay bilan).
//   Egasi (2026-12-30): «Briktirilmay qolgan to'lovlar qaysi oyda tushganini ko'rinadigan qilsak bo'ladimi?»
//   node --test assets/js/unm-oy.test.mjs      Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const cut = (a, b) => { const i = ADM.indexOf(a), j = ADM.indexOf(b, i); assert.ok(i >= 0 && j > i, a); return ADM.slice(i, j); };
const line = s => cut(s, '\n');
const U = (() => {
  const ctx = vm.createContext({});
  vm.runInContext([line('function tkDay('), cut('function payDay(', '// F3.1 «sanali qaytarish»'), line('function fmtDayUz('), line('const UZ_MONTHS='), line('function fmtMonthUz('),
    cut('// UNM-OY:BEGIN', '// UNM-OY:END'), ';this.__u = { unmDay, unmDayText, unmSorted, unmMonths };'].join('\n'), ctx);
  const own = x => JSON.parse(JSON.stringify(x));   // vm «olami»dan shu olamga (deepEqual uchun)
  return { day: ctx.__u.unmDay, text: ctx.__u.unmDayText, sorted: l => own(ctx.__u.unmSorted(l)), months: l => own(ctx.__u.unmMonths(l)) };
})();
const P = (_id, createdAt, amount, extra) => Object.assign({ _id, provider: 'click', status: 'unmatched', createdAt, amount }, extra || {});

test('tushgan kuni — Toshkent vaqti bilan, oy chegarasida ham', () => {
  assert.equal(U.day(P('a', '2026-08-31T18:59:59Z', 1)), '2026-08-31');   // 23:59:59
  assert.equal(U.day(P('a', '2026-08-31T19:00:00Z', 1)), '2026-09-01');   // 00:00
  assert.equal(U.day(P('a', '2026-12-31T19:30:00+00:00', 1)), '2027-01-01');
  assert.equal(U.text(P('a', '2026-08-27T06:00:00Z', 1)), '27.08.2026');
});

test('pul tushgan payt (receivedAt) boshlangan paytdan ustun — kassa va davr qulfi bilan bir xil kun', () => {
  assert.equal(U.day(P('a', '2026-08-31T18:59:50Z', 1, { receivedAt: '2026-08-31T19:00:10Z' })), '2026-09-01');
  assert.equal(U.day(P('a', '2026-09-01T05:00:00Z', 1, { receivedAt: null })), '2026-09-01');
});

test('sanasi yo‘q yoki buzuq qator xato bermaydi', () => {
  for (const c of [undefined, null, '', 'abc', '2026-13-40']) { assert.equal(U.day(P('x', c, 1)), '', String(c)); assert.equal(U.text(P('x', c, 1)), '—', String(c)); }
  assert.deepEqual(U.months([]), []); assert.deepEqual(U.months(null), []);
});

test('oylar bo‘yicha soni va jami, eskisidan yangisiga; yil almashganda ham', () => {
  const list = [P('1', '2026-12-05T05:00:00Z', 500000), P('2', '2026-08-27T05:00:00Z', '100000'), P('3', '2027-01-02T05:00:00Z', 7), P('4', '2026-08-31T18:00:00Z', 200000.5), P('5', null, 9)];
  const before = JSON.stringify(list), m = U.months(list);
  assert.deepEqual(m, [
    { m: '2026-08', label: 'Avgust 2026', n: 2, sum: 300000.5 }, { m: '2026-12', label: 'Dekabr 2026', n: 1, sum: 500000 },
    { m: '2027-01', label: 'Yanvar 2027', n: 1, sum: 7 }, { m: 'yoq', label: 'Sanasi yo‘q', n: 1, sum: 9 }]);
  assert.equal(m.reduce((a, x) => a + x.n, 0), list.length, 'hech bir to‘lov tushib qolmaydi');
  assert.deepEqual(U.sorted(list).map(x => x._id), ['2', '4', '1', '3', '5']);
  assert.equal(JSON.stringify(list), before, 'berilgan ro‘yxat o‘zgarmaydi');
});

test('admin.html: sana hamma rolga, oy tugmalari va oynadagi kun ulangan; o‘qish so‘rovi va biriktirish o‘zgarmagan', () => {
  const card = cut('const unmatchedCard =', "</tbody></table></div></div>` : '';");
  assert.match(card, /<thead><tr><th>Sana<\/th>\$\{accRO\(\)\?/, 'sarlavha — roldan qat’i nazar');
  assert.match(card, /<td data-label="Sana"[^>]*>\$\{esc\(unmDayText\(u\)\)\}<\/td>\$\{accRO\(\)\?/, 'katak — roldan qat’i nazar');
  assert.match(card, /\$\{unmBar\}/);
  assert.match(ADM, /  let unmM='';[^\n]*\n  \/\/ F2 [\s\S]{0,900}?\n  const load=async/, 'tanlangan oy qayta yuklashda saqlanadi');
  assert.match(cut('async function openAssign(', 'openModal();'), /id="as-day">\$\{esc\(unmDayText\(payment\)\)\}/);
  assert.match(ADM, /rpc\('assign_payment',\{ p_pay_id:String\(payment\._id\), p_sid:String\(sid\) \}\)/);
});
