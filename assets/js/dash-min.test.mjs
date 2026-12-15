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

// ---- KX-3 (audit 2026-12-15): bosh sahifa — hisob-faktura / xarajat / avans o'qilmasa «0 · kiritilmagan» EMAS, xato ko'rsatiladi
//   (to'lovlar kabi). Haqiqiy dashFinData (soxta loadCol bilan) va plitkalar matni.
function declFn(name) {
  const L = ADM.split('\n');
  const i = L.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`));
  if (i < 0) return '';
  const out = [L[i]];
  for (let j = i + 1; j < L.length; j++) { const l = L[j]; if (l === '' || /^\s/.test(l)) { out.push(l); continue; } if (l.startsWith('}')) out.push(l); break; }
  return out.join('\n');
}
const DF = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(declFn('dashFinData') + '\n;this.__d = { dashFinData, set: o => Object.assign(this, o) };', ctx);
  return ctx.__d;
})();
async function finData(fail) {
  const rows = { invoices: [{ studentId: 'A', month: '2026-12', amount: 1000, paidAmount: 0, status: 'pending' }], expenses: [{ month: '2026-12', amount: 300, category: 'Boshqa' }],
    student_credit: [{ studentId: 'A', credit: 50 }], payments: [] };
  DF.set({ loadCol: async n => { if (fail.includes(n)) { const e = new Error('o‘qilmadi'); e.code = 'PGRST000'; throw e; } return rows[n] || []; },
    finOtherIncome: async () => ({ m: {}, err: '' }), curMonth: () => '2026-12', esc: s => String(s), monthBounds: () => [0, 1], cashByMethod: () => ({ byPm: {}, total: 0 }) });
  return DF.dashFinData();
}
test('KX-3: dashFinData — hisob-faktura / xarajat / avans o‘qilmasa xato qaytaradi (jim bo‘sh ro‘yxat emas)', async () => {
  const ok = await finData([]);
  assert.equal(ok.INVERR, ''); assert.equal(ok.EXPERR, ''); assert.equal(ok.CREDERR, '');
  assert.equal(ok.chiqim, 300); assert.equal(ok.avans, 50);
  const bad = await finData(['invoices', 'expenses', 'student_credit']);
  assert.equal(bad.INVERR, 'PGRST000'); assert.equal(bad.EXPERR, 'PGRST000'); assert.equal(bad.CREDERR, 'PGRST000');
  assert.equal(bad.PAYERR, '', 'to‘lovlar o‘qilgan');
});
test('KX-3: plitkalar — xato bo‘lsa «0 · kiritilmagan» o‘rniga ogohlantirish', () => {
  assert.match(ADM, /<div><span>Chiqim<\/span>\$\{F\.EXPERR\?/, 'Chiqim: xarajatlar o‘qilmasa');
  assert.match(ADM, /F\.EXPERR\?`<div class="dv2-err">Xarajatlar o‘qilmadi/, 'xarajat taqsimoti');
  assert.match(ADM, /else if\(F\.INVERR\) body=dv2Err\('To‘lovlar'/, 'To‘lovlar plitkasi');
  assert.match(ADM, /else if\(F\.INVERR\) body=dv2Err\('Qarzdorlik'/, 'Qarzdorlik plitkasi');
  assert.match(ADM, /if\(!fin\.ok \|\| F\.INVERR \|\| F\.EXPERR\) put\('dv2-flow'/, 'Moliyaviy oqim');
  assert.match(ADM, /F\.CREDERR\?'o‘qilmadi'/, 'avans o‘qilmasa');
});
