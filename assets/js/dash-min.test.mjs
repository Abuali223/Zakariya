// dash-min.test.mjs — bosh sahifa: minimal ma'lumot chegaralari (Direktor tekshiruvi F1) va «maosh hali yozilmagan» belgisi (A8).
//   node --test assets/js/dash-min.test.mjs
//   admin.html DASH-MIN bloki va FIN-RPT blokidagi finSalaryMissing fayldan o'qib sinaladi.
//   F1: jonli saytda davomat / baholar deyarli kiritilmagan paytda bosh sahifa «Davomat — bu oy 66,7 %», «O'rtacha ball 7 / 100»
//       ko'rsatardi va bitta baho / bir necha kunlik davomatdan o'quvchini «xavf ostida» deb belgilardi.
//   A8: oy maoshi hali yozilmagan bo'lsa (shu oy xarajatlarida «Maosh» yo'q) — foyda oshirib ko'rinadi, ogohlantirish kerak.
//   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// DASH-MIN:BEGIN'), b = ADM.indexOf('// DASH-MIN:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const salFn = (ADM.match(/^function finSalaryMissing\(mExp\)\{.*\}$/m) || [''])[0];
const M = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(block + '\n' + salFn + '\n;this.__m = { DASH_MIN, dashEnough, dashAttCoverage, dashRisky, finSalaryMissing };', ctx);
  return ctx.__m;
})();

test('bloklar bitta; bosh sahifa chegaralardan foydalanadi', () => {
  assert.ok(block.length > 0 && salFn.length > 0);
  assert.equal((ADM.match(/DASH-MIN:BEGIN/g) || []).length, 1);
  for (const n of ['dashEnough', 'dashAttCoverage', 'dashRisky', 'finSalaryMissing']) assert.equal((ADM.match(new RegExp(`function ${n}\\(`, 'g')) || []).length, 1, n);
  assert.deepEqual(JSON.parse(JSON.stringify(M.DASH_MIN)), { scoreShare: 0.2, scoreMin: 5, attCoverage: 0.3, attMarks: 5 });
  assert.match(ADM, /const scoreOk=dashEnough\(sc\.length, C\.n, DASH_MIN\.scoreShare, DASH_MIN\.scoreMin\);/);
  assert.match(ADM, /const RK=dashRisky\(roster, \{ attOk, scoreOk, markN, RISK_ATT:C\.RISK_ATT, RISK_SCORE:C\.RISK_SCORE \}\);/);
  assert.doesNotMatch(ADM, /const risky=students\.map/, 'eski chegarasiz xavf ro‘yxati qolmagan');
  assert.match(ADM, /const salMiss=finSalaryMissing\(mExp\);/);
});

test('dashEnough: o‘rtacha ball — kamida 20 % va kamida 5 o‘quvchi', () => {
  assert.equal(M.dashEnough(1, 331, 0.2, 5), false, 'jonli holat: 331 dan 1 tasi');
  assert.equal(M.dashEnough(66, 331, 0.2, 5), false, '66 < ceil(66,2)=67');
  assert.equal(M.dashEnough(67, 331, 0.2, 5), true);
  assert.equal(M.dashEnough(4, 10, 0.2, 5), false, 'kichik maktab: kamida 5');
  assert.equal(M.dashEnough(5, 10, 0.2, 5), true);
  assert.equal(M.dashEnough(0, 0, 0.2, 5), false);
});

test('dashAttCoverage: qo‘yilgan belgilar / (o‘qiyotganlar × dars kunlari)', () => {
  assert.equal(M.dashAttCoverage(15, 331, 20), 15 / 6620);
  assert.ok(M.dashAttCoverage(15, 331, 20) < M.DASH_MIN.attCoverage, 'jonli holat: bir necha belgi — yetarli emas');
  assert.ok(M.dashAttCoverage(2100, 331, 20) >= M.DASH_MIN.attCoverage);
  assert.equal(M.dashAttCoverage(10, 0, 20), null);
  assert.equal(M.dashAttCoverage(10, 30, 0), null, '1-sana, hali dars kuni yo‘q');
});

const ST = [
  { _id: 'a', studentId: 'A', name: 'A', attendance: 40, score: 7 },     // bitta bahodan 7, bir necha kunlik davomatdan 40 %
  { _id: 'b', studentId: 'B', name: 'B', attendance: 70, score: 90 },
  { _id: 'c', studentId: 'C', name: 'C', attendance: 95, score: 50 },
  { _id: 'd', studentId: 'D', name: 'D', attendance: 0, score: 0 },       // ma'lumot yo'q — belgilanmaydi
];

test('dashRisky: ma’lumot yetarli bo‘lmasa hech kim belgilanmaydi', () => {
  assert.equal(M.dashRisky(ST, { attOk: false, scoreOk: false, markN: { A: 20, B: 20 } }).length, 0);
});

test('dashRisky: davomat sababi — maktab qamrovi yetarli va o‘quvchida shu oy ≥ 5 kun belgi', () => {
  const r = M.dashRisky(ST, { attOk: true, scoreOk: false, markN: { A: 3, B: 5 } });
  assert.deepEqual(r.map(x => x.s.studentId), ['B'], 'A — 3 kun (yetarli emas), B — 5 kun');
  assert.equal(r[0].rs.join('|'), 'davomat 70%');
});

test('dashRisky: ball sababi — baholar yetarli bo‘lsa; tartib — eng past ball birinchi', () => {
  const r = M.dashRisky(ST, { attOk: true, scoreOk: true, markN: { A: 10, B: 10, C: 10 } });
  assert.deepEqual(r.map(x => x.s.studentId), ['A', 'C', 'B']);
  assert.equal(r[0].rs.join('|'), 'davomat 40%|ball 7');
  assert.equal(r[1].rs.join('|'), 'ball 50');
});

test('finSalaryMissing: «Maosh» xarajati yo‘q yoki 0 — true', () => {
  assert.equal(M.finSalaryMissing([]), true);
  assert.equal(M.finSalaryMissing([{ category: 'Ijara', amount: 500 }]), true);
  assert.equal(M.finSalaryMissing([{ category: 'Maosh', amount: 0 }]), true);
  assert.equal(M.finSalaryMissing([{ category: 'Maosh ', amount: 1000 }]), false, 'bo‘sh joy e’tiborsiz');
  assert.equal(M.finSalaryMissing([{ category: 'Ijara', amount: 500 }, { category: 'Maosh', amount: 1 }]), false);
  assert.equal(M.finSalaryMissing(null), true);
});
