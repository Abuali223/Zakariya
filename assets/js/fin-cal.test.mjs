// fin-cal.js sinovi (faqat sof qism):  node --test assets/js/fin-cal.test.mjs
//   F5.6: holat va davr nomlari, qatorlar (filtr, tartib, muddat matni), xulosa, tugma belgisi. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { calStatusLabel, calPeriodLabel, calRows, calSummary, calBadge, CAL_STATUS } from './fin-cal.js';

const S = { today: '2027-03-10', soonDays: 7, overdue: 2, soon: 1, items: [
  { code: 'gl_close', title: 'Oy yopish', rule: '5-ish kuni', source: 'Reja §4.12', legal: false, auto: true, occ: [
    { period: '2027-02', due: '2027-03-05', status: 'overdue', auto: false, canMark: false },
    { period: '2027-01', due: '2027-02-05', status: 'done', auto: true, canMark: false } ] },
  { code: 'payroll_tax', title: 'Maosh soliqlari', rule: '15-sana', source: 'CL-21', legal: true, auto: false, occ: [
    { period: '2027-03', due: '2027-04-15', status: 'upcoming', canMark: true },
    { period: '2027-02', due: '2027-03-15', status: 'soon', canMark: true },
    { period: '2027-01', due: '2027-02-15', status: 'skip', note: 'Sinov sababi', by: 'Sinov Buxgalter', at: '2027-03-01T10:00:00+05:00', canMark: true } ] },
  { code: 'kassa_inv', title: 'Kassa inventarizatsiyasi', rule: 'oxirgi ish kuni', source: 'CL-13', legal: true, auto: false, occ: [
    { period: '2027-01', due: '2027-01-29', status: 'overdue', canMark: true } ] } ] };

test('holat va davr nomlari', () => {
  assert.equal(calStatusLabel('overdue'), CAL_STATUS.overdue);
  assert.equal(calStatusLabel('x'), 'x');
  assert.equal(calPeriodLabel('2027-02'), 'fevral 2027');
  assert.equal(calPeriodLabel('2027-Q1'), '2027, 1-chorak');
  assert.equal(calPeriodLabel('2027'), '2027-yil');
  assert.equal(calPeriodLabel('xyz'), 'xyz');
});

test('qatorlar: ochiqlar standart, muddati o‘tganlar oldin (eski muddat birinchi), muddat matni', () => {
  const r = calRows(S);
  assert.deepEqual(r.map(x => x.code + ':' + x.period), ['kassa_inv:2027-01', 'gl_close:2027-02', 'payroll_tax:2027-02', 'payroll_tax:2027-03']);
  assert.equal(r[0].dueText, '40 kun o‘tdi');
  assert.equal(r[2].dueText, '5 kun qoldi');
  assert.equal(r[1].auto, true);
  assert.deepEqual(calRows(S, 'overdue').map(x => x.code), ['kassa_inv', 'gl_close']);
  const all = calRows(S, 'all');
  assert.equal(all.length, 6);
  assert.deepEqual(all.slice(4).map(x => x.status + ':' + x.code), ['done:gl_close', 'skip:payroll_tax']);
  const sk = all.find(x => x.status === 'skip');
  assert.equal(sk.note, 'Sinov sababi'); assert.equal(sk.dueText, ''); assert.equal(sk.by, 'Sinov Buxgalter');
  assert.equal(all.find(x => x.status === 'done').autoDone, true);
  assert.deepEqual(calRows(null), []);
});

test('xulosa va tugma belgisi', () => {
  assert.deepEqual(calSummary(S), { tone: 'bad', text: '2 ta ishning muddati o‘tgan, 1 ta ishning muddati 7 kun ichida' });
  assert.equal(calSummary({ overdue: 0, soon: 2, soonDays: 7 }).tone, 'warn');
  assert.equal(calSummary({ overdue: 0, soon: 0 }).tone, 'ok');
  assert.deepEqual(calBadge({ overdue: 3, soon: 1 }), { n: 3, tone: 'bad', title: '3 ta muddati o‘tgan, 1 ta yaqin' });
  assert.deepEqual(calBadge({ overdue: 0, soon: 2 }), { n: 2, tone: 'warn', title: '2 ta muddati yaqin' });
  assert.equal(calBadge({ overdue: 0, soon: 0 }), null);
  assert.equal(calBadge(null), null);
});
