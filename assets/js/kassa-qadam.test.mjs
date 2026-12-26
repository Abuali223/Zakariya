// kassa-qadam.test.mjs — naqd pul qadami, 500 so'm (egasi, 2026-12-26; reliz 71; SESSIYA §154): eng yaqin karrali summalar, xabar, mayda farq,
//   nazorat ro'yxati / KPI / oy ro'yxati darajalari; admin.html (pmStep*) fin-kassa.js bilan bir qoida; tekshiruv oynalarga ulangan.
//   Server tomoni — migration/test-kassa-step.sql.   node --test assets/js/kassa-qadam.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import { CASH_STEP, stepOf, stepNear, stepErr, isSmallDiff, countResultText, controlRows, kpiRows, monthCheckRows } from './fin-kassa.js';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8'), KAS = readFileSync(new URL('./fin-kassa.js', import.meta.url), 'utf8');
const TG = readFileSync(new URL('../../auth/tg-daily.cjs', import.meta.url), 'utf8');
const sp = s => String(s).replace(/[\u00a0\u202f]/g, ' ');
const by = rows => Object.fromEntries(rows.map(r => [r.key || r.code, r]));

test('qadam: standart 500; server sozlamasi ustun; 0 — tekshirilmaydi; buzuq qiymat — 500', () => {
  assert.equal(CASH_STEP, 500);
  assert.deepEqual([stepOf(null), stepOf({}), stepOf({ cashStep: 1000 }), stepOf({ cashStep: 0 }), stepOf({ cashStep: 'x' }), stepOf({ cashStep: -5 })], [500, 500, 1000, 0, 500, 500]);
});
test('eng yaqin karrali summalar va xabar: 12 345 003 → 12 345 000 yoki 12 345 500', () => {
  assert.deepEqual(stepNear(12345003, 500), [12345000, 12345500]);
  assert.deepEqual([stepNear(12345000, 500), stepNear(3, 500), stepNear(0, 500), stepNear(123, 0)], [[], [500], [], []]);
  assert.equal(sp(stepErr(12345003, 500)), 'Naqd summa 500 so‘mga karrali bo‘lsin: 12 345 003 so‘m emas — 12 345 000 so‘m yoki 12 345 500 so‘m');
  assert.equal(stepErr(12345000, 500), '');
});
test('admin.html pmStepNear / pmStepErr — fin-kassa.js bilan aynan bir xil', () => {
  const a = ADM.indexOf('// UI-MSG:BEGIN'), b = ADM.indexOf('// UI-MSG:END'), ctx = vm.createContext({});
  vm.runInContext(ADM.slice(a, b) + '\n;this.u = { pmStepNear, pmStepErr };', ctx);
  for (const v of [0, 1, 3, 499, 500, 501, 1833333, 12345003, 12345000, 12345678]) for (const s of [0, 100, 500, 1000]) {
    assert.equal(JSON.stringify(ctx.u.pmStepNear(v, s)), JSON.stringify(stepNear(v, s)), v + '/' + s);
    assert.equal(sp(ctx.u.pmStepErr(v, s)), sp(stepErr(v, s)), v + '/' + s);
  }
});
test('mayda farq: 500 so‘mdan kam — kamomad deyilmaydi; aynan 500 va kattasi — kamomad; qadam berilmasa — avvalgidek', () => {
  assert.deepEqual([isSmallDiff(-3, 500), isSmallDiff(499, 500), isSmallDiff(-500, 500), isSmallDiff(0, 500), isSmallDiff(-3, 0)], [true, true, false, false, false]);
  assert.equal(sp(countResultText({ diff: -3 }, 500)), 'mayda farq −3 so‘m (500 so‘mdan kam)');
  assert.equal(sp(countResultText({ diff: -500 }, 500)), 'KAMOMAD 500 so‘m');
  assert.equal(sp(countResultText({ diff: -3 })), 'KAMOMAD 3 so‘m');
});
test('nazorat ro‘yxati: mayda kamomad — ma’lumot, haqiqiysi — muhim, mayda bo‘laklar yig‘ilsa — muhim', () => {
  const S = (...a) => a.map((amount, i) => ({ id: 'd' + i, amount })), row = (c, k) => by(controlRows(Object.assign({ cashStep: 500 }, c)))[k];
  let r = row({ undecidedShortages: S(3) }, 'shortages');
  assert.deepEqual([r.level, sp(r.value)], ['info', 'mayda (500 so‘mdan kam): 1 ta · 3 so‘m']);
  r = row({ undecidedShortages: S(3, 500) }, 'shortages');
  assert.deepEqual([r.level, sp(r.value)], ['bad', '1 ta · 500 so‘m; mayda (500 so‘mdan kam): 1 ta · 3 so‘m']);
  r = row({ undecidedShortages: S(300, 250) }, 'shortages');
  assert.deepEqual([r.level, sp(r.value)], ['bad', '2 ta · 550 so‘m']);
  assert.equal(row({ undecidedShortages: S(3), cashStep: undefined }, 'shortages').level, 'bad', 'eski server — avvalgidek');
  assert.equal(row({ diffs30: [{ day: '2027-01-04', diff: -3, handover: [] }] }, 'diffs').level, 'info');
  assert.equal(row({ diffs30: [{ day: '2027-01-04', diff: -3, handover: [-1000] }] }, 'diffs').level, 'warn');
});
test('haftalik ko‘rsatkich va oy ro‘yxati', () => {
  const k = (w, s) => by(kpiRows(Object.assign({ days: 1, closed: 1, diffDays: 1 }, w), s)).diffs.level;
  assert.deepEqual([k({ shortage: 3 }, 500), k({ shortage: 500 }, 500), k({ shortage: 3 })], ['info', 'warn', 'warn']);
  const m = it => sp(monthCheckRows({ items: [Object.assign({ code: 'shortages', level: 'ok', n: 0, sum: 0 }, it)] })[0].value);
  assert.deepEqual([m({}), m({ small: 1, smallSum: 3 }), m({ n: 1, sum: 700, small: 1, smallSum: 3 })], ['yo‘q', 'mayda farq: 1 ta · 3 so‘m', '1 ta · 700 so‘m; mayda farq: 1 ta · 3 so‘m']);
});
test('tekshiruv oynalarga ulangan: to‘lov, maosh, qaytarish, kirim / chiqim, sanash, boshlang‘ich qoldiq; naqdsiz va eski sanali — yo‘q', () => {
  assert.ok(ADM.includes("if(method==='cash' && !kPreLive(method, date)){ const e=pmStepErr(amount, kassaStep())"));
  assert.ok(ADM.indexOf("const e=pmStepErr(amount, kassaStep())") < ADM.indexOf('const saved=obAdd(item);'), 'karrali bo‘lmagan summa navbatga ham tushmaydi');
  assert.ok(ADM.includes("spCash=()=>(($('#sp-method')&&$('#sp-method').value)==='cash')") && ADM.includes('if(spCash()){ const e=pmStepErr(paid, kassaStep())'));
  assert.ok(ADM.includes('const e=rfStepErr(amount); if(e)') && ADM.includes("function kassaStep(){ if(!KASSA.live) return 0;"));
  assert.ok(KAS.includes('if (!whole(p.amount)) { const e = stepErr(p.amount, step());') && KAS.includes("(a.v == null ? '' : stepBad(c))"));
  assert.equal((KAS.match(/const e = stepErr\(a, stepOf\(s\)\); if \(e\)/g) || []).length, 2, 'boshlang‘ich qoldiq va qayta ishga tushirish');
  assert.ok(TG.includes('mayda farq'));
});
