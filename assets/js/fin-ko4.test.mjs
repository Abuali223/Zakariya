// fin-ko4.js sinovi (faqat sof qism):  node --test assets/js/fin-ko4.test.mjs
//   F6.2: xulosa, imzo qatori, kunlar tartibi, imzolash imkoni va ERI sinov davri qatori. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { ko4StateLabel, ko4Summary, ko4SignLine, ko4Rows, ko4Can, ko4PilotLine, KO4_MODE } from './fin-ko4.js';

test('xulosa va imzo qatori', () => {
  assert.equal(ko4Summary({ summary: { days: 0 } }).text, 'Bu oyda yopilgan kun yo‘q');
  assert.deepEqual(ko4Summary({ summary: { days: 5, done: 3, partial: 1, none: 1, stale: 0 } }), { tone: 'bad', text: '5 kundan 3 tasi to‘liq imzolangan, 2 tasi kutmoqda' });
  assert.equal(ko4Summary({ summary: { days: 2, done: 2, stale: 1 } }).text, '2 kunning hammasi imzolangan; 1 ta imzo eskirgan (varaq o‘zgargan)');
  assert.equal(ko4SignLine('cashier', null), 'Kassir: imzo yo‘q');
  assert.equal(ko4SignLine('accountant', { method: 'paper', byName: 'Sinov Buxgalter' }), 'Buxgalter: qog‘ozda, Sinov Buxgalter');
  assert.equal(ko4SignLine('cashier', { method: 'eri', certName: 'SINOV SHAXS', byName: 'Sinov Kassir', stale: true }), 'Kassir: ERI (SINOV SHAXS), Sinov Kassir — eskirgan');
  assert.equal(ko4StateLabel('partial'), 'qisman');
  assert.ok(KO4_MODE.paper && KO4_MODE.eri);
});

test('kunlar tartibi: imzosiz, qisman, to‘liq; keyin sana', () => {
  const r = ko4Rows({ days: [
    { dayId: 'a', day: '2027-02-08', desk: 'main', state: 'done' },
    { dayId: 'b', day: '2027-02-10', desk: 'main', state: 'none' },
    { dayId: 'c', day: '2027-02-09', desk: 'main', state: 'partial', replaced: 2 },
    { dayId: 'd', day: '2027-02-07', desk: 'main', state: 'none' }] });
  assert.deepEqual(r.map(x => x.dayId), ['d', 'b', 'c', 'a']);
  assert.equal(r[2].replaced, 2);
});

test('imzolash imkoni va ERI sinov davri', () => {
  const row = { printed: false, signs: {} };
  assert.deepEqual(ko4Can({ canCashier: false }, row, 'cashier', true), { ok: false, why: 'huquq yo‘q' });
  assert.equal(ko4Can({ canCashier: true }, row, 'cashier', false).ok, false);
  assert.deepEqual(ko4Can({ canCashier: true }, row, 'cashier', true), { ok: true, paper: false, eri: true, why: '' });
  assert.equal(ko4Can({ canAcct: true }, { printed: true, signs: {} }, 'accountant', false).paper, true);
  assert.equal(ko4Can({ canAcct: true }, { printed: true, signs: { accountant: {} } }, 'accountant', true).why, 'imzolangan');
  assert.equal(ko4PilotLine({ mode: 'paper', eriDays: 1, eriNeed: 3 }), 'ERI sinovi: 1 / 3 kun ikkala ERI imzosi bilan.');
  assert.match(ko4PilotLine({ mode: 'paper', eriDays: 3, eriNeed: 3 }), /^ERI sinovi tugadi/);
  assert.match(ko4PilotLine({ mode: 'eri' }), /^ERI usulida/);
});
