// debt-rule.test.mjs — to'lov muddati va qarz qoidasi (egasi qarori 2026-11-30): admin.html DEBT-RULE bloki fayldan o'qib sinaladi.
//   node --test assets/js/debt-rule.test.mjs
//   Qoida: har oy fakturasi SHU oyning 10-sanasigacha to'lanadi. 10-sanagacha — «kutilmoqda» (muddati kelmagan), 11-sanadan —
//   qarz. Masalan: dekabr fakturasi 10-dekabrgacha; 11-dekabrdan qarz. Server app.kpi_debt_aging, sms-worker, sms-remind bilan bir xil.
//   Bosh sahifa «Qarzdorlik» kartasi — har o'quvchining muddati o'tgan oylari soni (1 / 2 / 3+), har o'quvchi bitta guruhda.
//   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// DEBT-RULE:BEGIN'), b = ADM.indexOf('// DEBT-RULE:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const D = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(block + '\n;this.__d = { PAY_DUE_DAY, payDueDay, payDueShort, invOverdue, debtAgingCalc };', ctx);
  return ctx.__d;
})();
// admin.html dagi paidAmt bilan bir xil: 'paid' — to'liq summa; bekor / qaytarilgan — 0; aks holda paidAmount
const paidAmt = i => i.status === 'paid' ? (Number(i.amount) || 0) : ((i.status === 'reversed' || i.status === 'canceled') ? 0 : (Number(i.paidAmount) || 0));

test('blok bitta, yordamchilar bitta joyda; eski «o‘tgan oylar» qoidasi qolmagan', () => {
  assert.ok(block.length > 0);
  assert.equal((ADM.match(/DEBT-RULE:BEGIN/g) || []).length, 1);
  for (const n of ['invOverdue', 'payDueDay', 'payDueShort', 'debtAgingCalc']) assert.equal((ADM.match(new RegExp(`function ${n}\\(`, 'g')) || []).length, 1, n);
  assert.equal(D.PAY_DUE_DAY, 10);
  // bosh sahifa kartasi umumiy qoidadan foydalanadi (avval: joriy oy — «m0», o'tgan oylar — muddati o'tgan)
  assert.match(ADM, /function dv2DebtAging\(F\)\{ return debtAgingCalc\(F\.INV, tkDay\(new Date\(\)\), F\.paidAmt\); \}/);
  assert.doesNotMatch(ADM, /Muddati o‘tgan — o‘tgan oylar fakturalari bo‘yicha/);
  // «Moliya → Qarzdorlar» — faqat muddati o'tgan qoldiq
  assert.match(ADM, /INV\.filter\(i=>i\.month && i\.month<=M && invOverdue\(i\.month, TODAY\) && debtAmt\(i\)>0\)/);
});

test('payDueDay / payDueShort: shu oyning 10-sanasi', () => {
  assert.equal(D.payDueDay('2026-12'), '2026-12-10');
  assert.equal(D.payDueDay('2026-12-25'), '2026-12-10');   // sana berilsa ham oyi olinadi
  assert.equal(D.payDueShort('2027-01'), '10.01');
  assert.equal(D.payDueDay('2026-13'), '');
  assert.equal(D.payDueDay(''), '');
  assert.equal(D.payDueDay(null), '');
  assert.equal(D.payDueShort('xato'), '');
});

test('invOverdue: dekabr fakturasi 10-dekabrgacha qarz emas, 11-dekabrdan qarz (egasi misoli)', () => {
  assert.equal(D.invOverdue('2026-12', '2026-12-01'), false);
  assert.equal(D.invOverdue('2026-12', '2026-12-09'), false);
  assert.equal(D.invOverdue('2026-12', '2026-12-10'), false, '10-sana — muddat kuni, hali qarz emas');
  assert.equal(D.invOverdue('2026-12', '2026-12-11'), true, '11-sanadan qarz');
  assert.equal(D.invOverdue('2026-12', '2026-12-31'), true);
  assert.equal(D.invOverdue('2026-11', '2026-12-01'), true, 'o‘tgan oy — doim muddati o‘tgan');
  assert.equal(D.invOverdue('2025-12', '2026-01-05'), true, 'yil almashuvi');
  assert.equal(D.invOverdue('2027-01', '2026-12-20'), false, 'kelgusi oy — qarz emas');
  assert.equal(D.invOverdue('2026-12', '2026-12-11T00:30:00'), true, 'vaqt qo‘shilgan sana');
  assert.equal(D.invOverdue('', '2026-12-20'), false);
  assert.equal(D.invOverdue('2026-12', ''), false);
  assert.equal(D.invOverdue('2026-00', '2026-12-20'), false);
});

const INV = [
  // A: oktabr + noyabr to'lanmagan, dekabr — joriy (muddat kelmagan / o'tgan — kunga qarab)
  { _id: 'a10', studentId: 'A', month: '2026-10', amount: 1000, paidAmount: 0, status: 'pending' },
  { _id: 'a11', studentId: 'A', month: '2026-11', amount: 1000, paidAmount: 400, status: 'partial' },
  { _id: 'a12', studentId: 'A', month: '2026-12', amount: 1000, paidAmount: 0, status: 'pending' },
  // B: faqat dekabr
  { _id: 'b12', studentId: 'B', month: '2026-12', amount: 2000, paidAmount: 0, status: 'pending' },
  // C: 3 oy qarz (sentabr–noyabr)
  { _id: 'c09', studentId: 'C', month: '2026-09', amount: 500, paidAmount: 0, status: 'pending' },
  { _id: 'c10', studentId: 'C', month: '2026-10', amount: 500, paidAmount: 0, status: 'pending' },
  { _id: 'c11', studentId: 'C', month: '2026-11', amount: 500, paidAmount: 0, status: 'pending' },
  // D: to'langan / bekor / qaytarilgan / kelgusi oy — hisobga kirmaydi
  { _id: 'd11', studentId: 'D', month: '2026-11', amount: 900, paidAmount: 0, status: 'paid' },
  { _id: 'd10', studentId: 'D', month: '2026-10', amount: 900, paidAmount: 0, status: 'canceled' },
  { _id: 'd09', studentId: 'D', month: '2026-09', amount: 900, paidAmount: 0, status: 'reversed' },
  { _id: 'd01', studentId: 'D', month: '2027-01', amount: 900, paidAmount: 0, status: 'pending' },
];

test('debtAgingCalc (5-dekabr): dekabr — muddati kelmagan (m0), qarz yoshi o‘quvchi bo‘yicha oylar soni', () => {
  const r = D.debtAgingCalc(INV, '2026-12-05', paidAmt);
  assert.deepEqual([...r.b.m0.ids].sort(), ['A', 'B']);
  assert.equal(r.b.m0.sum, 3000);
  assert.deepEqual([...r.b.m1.ids], [], '1 oy qarzli o‘quvchi yo‘q');
  assert.deepEqual([...r.b.m2.ids], ['A'], 'A: oktabr + noyabr — 2 oy');
  assert.equal(r.b.m2.sum, 1000 + 600);
  assert.deepEqual([...r.b.m3.ids], ['C']);
  assert.equal(r.b.m3.sum, 1500);
  assert.equal(r.total, 3100, 'muddati o‘tgan jami (m0 kirmaydi)');
  assert.equal(r.students, 2);
  assert.equal(r.old2n, 2);
  assert.equal(r.old2sum, 3100);
  assert.equal(r.pendSum, 3000);
  assert.equal(r.pendN, 2);
});

test('debtAgingCalc (11-dekabr): dekabr ham muddati o‘tgan — A 3 oy, B 1 oy, m0 bo‘sh', () => {
  const r = D.debtAgingCalc(INV, '2026-12-11', paidAmt);
  assert.equal(r.b.m0.sum, 0);
  assert.deepEqual([...r.b.m1.ids], ['B']);
  assert.equal(r.b.m1.sum, 2000);
  assert.deepEqual([...r.b.m2.ids], []);
  assert.deepEqual([...r.b.m3.ids].sort(), ['A', 'C']);
  assert.equal(r.b.m3.sum, 1000 + 600 + 1000 + 1500);
  assert.equal(r.total, 6100);
  assert.equal(r.students, 3);
  // har o'quvchi bitta guruhda: guruhlar kesishmaydi
  const all = [...r.b.m1.ids, ...r.b.m2.ids, ...r.b.m3.ids];
  assert.equal(new Set(all).size, all.length);
});

test('debtAgingCalc: bir oyda ikki faktura — bitta oy sanaladi; noto‘g‘ri / bo‘sh yozuvlar e’tiborsiz', () => {
  const r = D.debtAgingCalc([
    { _id: 'x1', studentId: 'X', month: '2026-11', amount: 300, paidAmount: 0, status: 'pending' },
    { _id: 'x2', studentId: 'X', month: '2026-11', amount: 200, paidAmount: 0, status: 'pending' },
    null, { studentId: 'Y', amount: 100 }, { _id: 'z', studentId: 'Z', month: '2026-11', amount: 100, paidAmount: 100, status: 'partial' },
  ], '2026-12-20', paidAmt);
  assert.deepEqual([...r.b.m1.ids], ['X']);
  assert.equal(r.b.m1.sum, 500);
  assert.equal(r.students, 1);
});
