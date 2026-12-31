// oylik-berildi.test.mjs — tasdiqlangan oyda «berildi» / qolgan summa va vedomost kartasining beshinchi qadami (admin.html: payRunStatus, payChip,
//   prTrack, payrollLinesTable). Egasi (2026-12-31): dekabr oyligi berilgan, sahifa esa berilmagandek ko'rsatardi — beshinchi qadam hech qachon yashil
//   bo'lmasdi, «Oylik (hisob)» davomat bo'yicha hisob edi.      node --test assets/js/oylik-berildi.test.mjs      Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const cut = (a, b) => { const i = ADM.indexOf(a), j = ADM.indexOf(b, i); assert.ok(i >= 0 && j > i, a); return ADM.slice(i, j); };
const U = (() => { const ctx = vm.createContext({});
  vm.runInContext([cut('const esc = ', '\n'), cut('// PAY-CARRY:BEGIN', '// PAY-CARRY:END'), cut('// Xodim yonidagi belgi (x', '// «Xodimlar davomati» → «Oylik hisobot» (HR'), cut('function payrollLinesTable(', 'async function payrollSubmit('),
    'const fmtSom=n=>String(Math.round(Number(n)||0)).replace(/\\B(?=(\\d{3})+(?!\\d))/g," ")+" so‘m", fmtDT=x=>String(x), accRO=()=>false;',
    ';this.u={ payRunStatus, payStatusOf, payChip, payLeftHtml, prTrack, payrollLinesTable, payrollCarryCtx, PAY_MAYDA };'].join('\n'), ctx); return ctx.u; })();
const M = '2026-11', txt = h => h.replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim();
const line = (id, gross, x) => ({ runId: M, personType: 'staff', personId: id, refId: 'r' + id, name: 'Xodim ' + id, gross, deduction: 0, subBonus: 0, advance: 0, payable: gross, pit: 0, ...x });
const pay = (id, paid, month = M) => ({ teacherId: id, month, paid, method: 'cash', date: month + '-28' });
const S = (lines, pays, { advs = [], status = 'approved', from = M, runs, mon = M } = {}) => U.payRunStatus(mon, lines, pays, U.payrollCarryCtx(from, runs || [{ id: M, status }], lines, advs));
const run = { status: 'approved', hrAt: '1', submittedAt: '2', finAt: '3', approvedAt: '4' };
const step5 = p => { const li = U.prTrack(run, {}, p).split('<li ').slice(1)[4]; return { green: li.includes('#1F9982'), t: txt('<' + li) }; };

test('hammasi berilgan — beshinchi qadam yashil; bir qismi — necha kishiga qancha qolgani', () => {
  const L = [line('A', 3000000), line('B', 2000000)];
  const all = S(L, [pay('A', 3000000), pay('B', 1500000), pay('B', 500000)]); assert.equal(all.done, true); assert.deepEqual([step5(all).green, /hammaga berilgan/.test(step5(all).t)], [true, true]);
  const some = S(L, [pay('A', 3000000), pay('B', 1700000)]); assert.equal(some.done, false); assert.equal(some.owedSum, 300000);
  assert.equal(step5(some).green, false); assert.match(step5(some).t, /1 xodimga 300 000 so‘m qoldi/); assert.match(txt(U.payLeftHtml(some)), /Xodim B — 300 000 so‘m/);
});
test('avansi oylikdan ko‘p yoki ortiqcha olgan xodim boshqaning qarzini yopmaydi', () => {
  const s = S([line('A', 1000000, { advance: 9000000, payable: 0 }), line('B', 1000000)], [pay('B', 700000)], { advs: [{ teacherId: 'A', month: M, amount: 9000000 }] });
  assert.equal(s.owedSum, 300000); assert.equal(s.done, false); const a = s.rows[0]; assert.deepEqual([a.st, a.left, a.over], ['zero', 0, 8000000]); assert.match(txt(U.payChip(a)), /beriladigan summa yo‘q/);
});
test(`yaxlitlash qoldig‘i (${U.PAY_MAYDA} so‘mdan kam) — qarz emas, lekin aytiladi; undan boshlab — qarz`, () => {
  const s = S([line('A', 1000999), line('B', 1000000)], [pay('A', 1000000), pay('B', 1000000)]);
  assert.deepEqual([s.done, s.small, s.smallSum, s.rows[0].st], [true, 1, 999, 'small']); assert.match(txt(U.payChip(s.rows[0])), /berildi/); assert.match(txt(U.payLeftHtml(s)), /1 xodimda yaxlitlashdan 999 so‘m qoldi/);
  assert.equal(S([line('A', 1001000)], [pay('A', 1000000)]).done, false);
  assert.doesNotMatch(txt(U.payChip(S([line('A', 640)], []).rows[0])), /berildi/);   // umuman berilmagan — «berildi» deyilmaydi
});
test('ko‘rsatilmaydigan holatlar: tasdiqlanmagan, qoidadan oldingi oy, qoida yo‘q, to‘lovlar o‘qilmagan — qadam avvalgidek', () => {
  const L = [line('A', 1000000)], ctx = U.payrollCarryCtx(M, [{ id: M, status: 'approved' }], L, []);
  for (const x of [S(L, [], { status: 'fin_ok' }), S(L, [], { from: '2026-12' }), S(L, [], { from: '' }), U.payRunStatus(M, L, null, ctx), U.payRunStatus(M, L, [], null)]) assert.equal(x, null);
  assert.deepEqual(step5(null), { green: false, t: step5(undefined).t }); assert.doesNotMatch(step5(null).t, /berilmagan|qoldi|so‘m/); assert.equal(U.payLeftHtml(null), '');
});
test('vedomostda yo‘q xodim — «qarz» emas; karta bo‘yicha, bo‘lmasa maosh ID bo‘yicha topiladi; takroriy ID boshqanikini ko‘rsatmaydi', () => {
  const s = S([line('A', 1000000)], []); assert.match(txt(U.payChip(null)), /^vedomostda yo‘q$/);
  assert.equal(U.payStatusOf(s, 'staff:rA', 'Z').id, 'A'); assert.equal(U.payStatusOf(s, 'staff:yangi', 'A').id, 'A'); assert.equal(U.payStatusOf(s, 'staff:yangi', ''), null); assert.equal(U.payStatusOf(s, 'staff:rB', 'B'), null);
});
test('keyingi oy to‘lovi shu oy qarzini yopgan — yopilgan; Direktor tasdig‘ini kutayotgan qator aytiladi', () => {
  const L = [line('A', 1000000), line('A', 1000000, { runId: '2026-12', payable: 1300000, carryIn: 300000 })], runs = [{ id: M, status: 'approved' }, { id: '2026-12', status: 'approved' }];
  const s = S(L, [pay('A', 700000), pay('A', 1300000, '2026-12')], { runs }); assert.deepEqual([s.done, s.rows.length, s.rows[0].left], [true, 1, 0]);
  assert.match(txt(U.payChip(S([line('A', 1000000, { needsDirector: true })], []).rows[0])), /1 000 000 so‘m qoldi · Direktor tasdig‘i kutilmoqda/);
});
test('«Qatorlar»: «Berilgani» ustuni faqat tasdiqlangan oyda; ism ekranlanadi', () => {
  const L = [line('A', 1000000, { name: '<b>x', cardDue: 400000 })], s = S(L, [pay('A', 400000)]), h = U.payrollLinesTable(L, null, s);
  assert.match(txt(h), /Berilgani/); assert.match(txt(h), /600 000 so‘m qoldi/); assert.ok(!h.includes('<b>x') && !U.payLeftHtml(s).includes('<b>x'));
  const cells = r => (r.match(/<t[dh][ >]/g) || []).length, tr = h.split('<tr'); assert.equal(cells(tr[1]), cells(tr[2])); assert.doesNotMatch(U.payrollLinesTable(L, null), /Berilgani/);
});
