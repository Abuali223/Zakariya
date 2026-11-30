// money-fmt.test.mjs — pul maydoni xonalar ajratgichi (Direktor tekshiruvi C: maosh maydonida «3000000» o'qish qiyin):
//   admin.html MONEY-FMT bloki va salaryNum fayldan o'qib sinaladi.  node --test assets/js/money-fmt.test.mjs
//   Forma qiymati ajratgich bilan ko'rsatiladi; saqlash va maosh hisobi salaryNum bilan o'qiydi — raqamlar o'zgarmasligi shart.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// MONEY-FMT:BEGIN'), b = ADM.indexOf('// MONEY-FMT:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const sal = (ADM.match(/^function salaryNum\(v\)\{.*?\}/m) || [''])[0];
const M = (() => { const ctx = vm.createContext({}); vm.runInContext(sal + '\n' + block + '\n;this.__m = { salaryNum, moneyFmt, moneyRefmt };', ctx); return ctx.__m; })();

test('blok bitta; maosh maydonlari ajratgich bilan, o‘zgarish son bo‘yicha aniqlanadi', () => {
  assert.ok(block.length > 0 && sal.length > 0);
  assert.equal((ADM.match(/MONEY-FMT:BEGIN/g) || []).length, 1);
  assert.match(ADM, /\{k:'baseSalary',l:'Asosiy oylik \(so‘m\)',t:'text',inputmode:'numeric',money:true,/);
  assert.match(ADM, /\{k:'salary',l:'Oylik maosh \(so‘m\)',t:'text',inputmode:'numeric',money:true,/);
  assert.match(ADM, /value="\$\{esc\(f\.money\?moneyFmt\(v\):v\)\}"/);
  assert.match(ADM, /if\(_money\.has\(k\)\)\{ const t=String\(v==null\?'':v\)\.trim\(\); return t==='' \? '' : String\(salaryNum\(t\)\); \}/);
  assert.match(ADM, /wireWeekdays\(\); wireMoneyInputs\(\);/);
});

test('moneyFmt: xonalar ajratgichi; bo‘sh / nol / boshlang‘ich nollar', () => {
  assert.equal(M.moneyFmt('3000000'), '3 000 000');
  assert.equal(M.moneyFmt(4500000), '4 500 000');
  assert.equal(M.moneyFmt('999'), '999');
  assert.equal(M.moneyFmt('1000'), '1 000');
  assert.equal(M.moneyFmt('12 345 678'), '12 345 678', 'idempotent');
  assert.equal(M.moneyFmt(''), '');
  assert.equal(M.moneyFmt(null), '');
  assert.equal(M.moneyFmt('0'), '0');
  assert.equal(M.moneyFmt('007'), '7');
  assert.equal(M.moneyFmt('3 000 000 so‘m'), '3 000 000');
});

test('salaryNum(moneyFmt(x)) = salaryNum(x) — saqlash va maosh hisobi o‘zgarmaydi', () => {
  for (const x of ['3000000', '4 500 000', 6000000, '0', '', '12 345 678', '007', '1 000,50']) assert.equal(M.salaryNum(M.moneyFmt(x)), M.salaryNum(x), String(x));
});

test('moneyRefmt: kursor yozilgan raqamdan keyin qoladi', () => {
  assert.deepEqual(JSON.parse(JSON.stringify(M.moneyRefmt('30000', 5))), { value: '30 000', caret: 6 }, 'oxirida yozish — oxirida');
  assert.deepEqual(JSON.parse(JSON.stringify(M.moneyRefmt('3 0000', 3))), { value: '30 000', caret: 2 }, '«3 0|000» → «30| 000»');
  assert.deepEqual(JSON.parse(JSON.stringify(M.moneyRefmt('1 2345', 1))), { value: '12 345', caret: 1 });
  assert.deepEqual(JSON.parse(JSON.stringify(M.moneyRefmt('0005', 4))), { value: '5', caret: 1 }, 'boshlang‘ich nollar hisobga olinadi');
  assert.deepEqual(JSON.parse(JSON.stringify(M.moneyRefmt('', 0))), { value: '', caret: 0 });
  assert.equal(M.moneyRefmt('4500000', null).caret, '4 500 000'.length, 'kursor noma’lum — oxirida');
});
