// fin-fiscal.js sinovi (faqat sof qism):  node --test assets/js/fin-fiscal.test.mjs
//   F6.1 1-qism: xulosa, naqd / terminal / onlayn qatorlari, to'lovlar ro'yxati tartibi, chek raqami tekshiruvi. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { fiscalSummary, fiscalCashLine, fiscalTermLine, fiscalOnlineLine, fiscalRows, fiscalNoCheck, FISCAL_MODE } from './fin-fiscal.js';

test('xulosa va naqd / terminal qatorlari', () => {
  assert.equal(fiscalSummary({ gaps: 3 }).tone, 'bad');
  assert.match(fiscalSummary({ gaps: 3 }).text, /^3 ta ochiq/);
  assert.equal(fiscalSummary({ gaps: 0 }).tone, 'ok');
  assert.equal(fiscalCashLine({ count: 0 }), 'Naqd KO-1 yo‘q');
  assert.equal(fiscalCashLine({ count: 3, amount: 810000, fiscal: 1, exempt: 1, notRequired: 1 }),
    '3 ta KO-1, 810 000 so‘m: fiskal chek bilan 1, Direktor istisnosi 1, chek talab qilinmaydi 1');
  assert.equal(fiscalTermLine({ days: 3, count: 3, amount: 620000, ok: 1, noZ: 1, diff: 1 }),
    '3 kun, 3 ta to‘lov, 620 000 so‘m: Z bilan mos 1 kun; 1 kunda Z-hisobot yo‘q, 1 kunda Z bilan farq');
  assert.equal(fiscalTermLine({ days: 2, count: 2, amount: 10, ok: 2, noZ: 0, diff: 0 }), '2 kun, 2 ta to‘lov, 10 so‘m: Z bilan mos 2 kun');
  assert.equal(fiscalTermLine({}), 'Terminal to‘lovi yo‘q');
});

test('terminal qatori: Z yo‘q / farqli kun hamma to‘lovi belgilangan (audit 2026-12-15, A8-F8)', () => {
  assert.equal(fiscalTermLine({ days: 4, count: 4, amount: 650000, ok: 1, noZ: 2, diff: 1, marked: 1 }),
    '4 kun, 4 ta to‘lov, 650 000 so‘m: Z bilan mos 1 kun; 2 kunda Z-hisobot yo‘q, 1 kunda Z bilan farq; 1 kunda hamma to‘lov chek № yoki istisno bilan belgilangan');
  assert.equal(fiscalTermLine({ days: 1, count: 1, amount: 5, ok: 1, noZ: 0, diff: 0, marked: 0 }), '1 kun, 1 ta to‘lov, 5 so‘m: Z bilan mos 1 kun');
});

test('onlayn kanal qatori: usulga qarab', () => {
  assert.equal(fiscalOnlineLine('click', { count: 0 }), 'Click: to‘lov yo‘q');
  assert.equal(fiscalOnlineLine('click', { mode: 'provider', count: 2, amount: 300000 }), 'Click: 2 ta, 300 000 so‘m — chekni to‘lov tizimi beradi');
  assert.equal(fiscalOnlineLine('uzum', { mode: 'manual', count: 2, amount: 301000, receipt: 1, exempt: 1, open: 0 }), 'Uzum: 2 ta, 301 000 so‘m — chek raqami bor 1, istisno 1, ochiq 0');
  assert.equal(fiscalOnlineLine('uzum', { mode: '', count: 1, amount: 5, receipt: 0, open: 1 }), 'Uzum: 1 ta, 5 so‘m — chek raqami bor 0, ochiq 1 (usul tanlanmagan)');
  assert.equal(Object.keys(FISCAL_MODE).length, 3);
});

test('ro‘yxat tartibi va chek raqami', () => {
  const r = fiscalRows({ payments: [
    { id: 'b', channel: 'uzum', day: '2027-02-05', amount: 1, kind: 'receipt', receiptNo: 'UZ-1' },
    { id: 'c', channel: 'click', day: '2027-02-07', amount: 2 },
    { id: 'a', channel: 'terminal', day: '2027-02-03', amount: 3, kind: 'exempt', reason: 'Sinov sababi' },
    { id: 'd', channel: 'click', day: '2027-02-04', amount: 4 } ] });
  assert.deepEqual(r.map(x => x.id + ':' + x.state), ['d:open', 'c:open', 'a:exempt', 'b:receipt']);
  assert.equal(r[2].chName, 'Terminal');
  assert.deepEqual(fiscalRows(null), []);
  assert.deepEqual(fiscalNoCheck(' 7001 '), { no: '7001' });
  assert.deepEqual(fiscalNoCheck('UZ-0001/2'), { no: 'UZ-0001/2' });
  assert.ok(fiscalNoCheck('').err); assert.ok(fiscalNoCheck('№ 5').err); assert.ok(fiscalNoCheck('x'.repeat(41)).err);
});

test('reliz 63: Z-hisobot tekshiruvi o‘chirilgan kunlar — «yopilgan» deyilmaydi', () => {
  const r = fiscalSummary({ gaps: 0, terminal: { days: 3, off: 2 } });
  assert.equal(r.tone, 'warn'); assert.match(r.text, /2 kunda terminal tushumi tekshirilmagan/);
  assert.equal(fiscalSummary({ gaps: 1, terminal: { off: 2 } }).tone, 'bad');
  assert.match(fiscalTermLine({ days: 3, count: 3, amount: 10, ok: 1, noZ: 0, diff: 0, off: 2 }), /2 kunda tekshiruv o‘chirilgan/);
});
