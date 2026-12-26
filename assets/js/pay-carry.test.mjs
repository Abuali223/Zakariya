// pay-carry.test.mjs — maosh qoldig'i va vedomost yordamchilari (audit-11, H2): admin.html PAY-CARRY bloki (sof funksiyalar) fayldan o'qib sinaladi.
//   node --test assets/js/pay-carry.test.mjs
//   Qoida (baza app.salary_carry bilan bir xil): o'tish oyidan OLDINGI oylar — eski tartib (oy qarzi eng so'nggi yozuvdan, paid bo'sh — to'liq
//   to'langan); o'tish oyidan boshlab — oy qarzi TASDIQLANGAN vedomost qatoridan (maosh − shu oy avanslari − ushlanma + o'rinbosarlik),
//   berilgani — paid yig'indisi; yozuvdagi gross / ushlanma / avans e'tiborsiz; tasdiqlanmagan oy — hisobga kirmaydi. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// PAY-CARRY:BEGIN'), b = ADM.indexOf('// PAY-CARRY:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const P = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(block + '\n;this.__p = { carryBalance, payrollCarryCtx, payMonthState, prStale, prDirPending, prWho,'
    + ' payOtherPaid: typeof payOtherPaid === "function" ? payOtherPaid : null, payGateCap: typeof payGateCap === "function" ? payGateCap : null,'
    + ' payTotalLeft: typeof payTotalLeft === "function" ? payTotalLeft : null, prKeptDiff: typeof prKeptDiff === "function" ? prKeptDiff : null,'
    + ' prApplyKept: typeof prApplyKept === "function" ? prApplyKept : null, prDiffText: typeof prDiffText === "function" ? prDiffText : null,'
    + ' payCardDue, payLineSplit, payHasSplit, payParts, payLineCap };', ctx);
  return ctx.__p;
})();
const row = (month, paid, gross, extra) => Object.assign({ teacherId: 'IQX-901', month, paid, gross, advance: 0, deduction: 0, subBonus: 0 }, extra || {});

test('blok bitta va yordamchilar bor', () => {
  assert.ok(block.length > 0, 'PAY-CARRY bloki topilmadi');
  assert.equal((ADM.match(/PAY-CARRY:BEGIN/g) || []).length, 1);
  for (const f of ['carryBalance', 'payrollCarryCtx', 'payMonthState', 'prStale', 'prDirPending', 'prWho']) {
    assert.equal((ADM.match(new RegExp('function ' + f + '\\(', 'g')) || []).length, 1, f + ' bitta (blok ichida)');
  }
});

test('eski tartib (vedomost tasdig‘i yo‘q) — o‘zgarmagan', () => {
  // qisman berilgan: 1 000 000 dan 600 000 -> qoldiq 400 000
  assert.equal(P.carryBalance([row('2026-05', 600000, 1000000, { date: '2026-06-01' })], '2026-06'), 400000);
  // paid bo'sh (eski yozuv) — to'liq to'langan
  assert.equal(P.carryBalance([row('2026-05', null, 1000000)], '2026-06'), 0);
  // oy qarzi eng so'nggi sanali yozuvdan (tuzatish), to'lovlar yig'iladi
  assert.equal(P.carryBalance([row('2026-05', 500000, 1000000, { date: '2026-06-01' }), row('2026-05', 0, 800000, { date: '2026-06-10' })], '2026-06'), 300000);
  // beforeMonth va undan keyingi oylar hisobga kirmaydi
  assert.equal(P.carryBalance([row('2026-06', 0, 1000000)], '2026-06'), 0);
  // pr = null (o'tish oyi yo'q) — xuddi shu natija
  assert.equal(P.carryBalance([row('2026-05', 600000, 1000000)], '2026-06', null), 400000);
});

test('payrollCarryCtx: o‘tish oyi yo‘q — null; tasdiqlangan oylar, qatorlar, avanslar (sana bo‘yicha oy, qaytgani manfiy)', () => {
  assert.equal(P.payrollCarryCtx('', [], [], []), null);
  const pr = P.payrollCarryCtx('2026-09',
    [{ id: '2026-09', status: 'approved' }, { _id: '2026-10', status: 'returned' }],
    [{ runId: '2026-09', personId: 'IQX-901', gross: 2000000, deduction: 0, subBonus: 0 }],
    [{ teacherId: 'IQX-901', month: '2026-09', amount: 300000 }, { teacherId: 'IQX-901', date: '2026-09-20', amount: 100000 }, { teacherId: 'IQX-901', month: '2026-09', amount: -50000 }]);
  assert.equal(pr.from, '2026-09');
  assert.deepEqual(Object.keys(pr.approved), ['2026-09']);
  assert.equal(pr.lines['2026-09|IQX-901'].gross, 2000000);
  assert.equal(pr.adv['2026-09|IQX-901'], 350000);
});

test('o‘tish oyidan: soxta gross / manfiy summa qoldiqni oshirmaydi; qarz — tasdiqlangan qatordan (A5-01)', () => {
  const pr = P.payrollCarryCtx('2026-09', [{ id: '2026-09', status: 'approved' }],
    [{ runId: '2026-09', personId: 'IQX-901', gross: 2000000, deduction: 0, subBonus: 0 }], []);
  // kassir 2 000 000 berdi, yozuvga gross 9 000 000 yozdi; keyin 0 so'mlik soxta yozuv — eski qoida 7 000 000 ko'rsatardi
  const pays = [row('2026-09', 2000000, 9000000, { date: '2026-10-01' }), row('2026-09', 0, 9000000, { date: '2026-10-05' })];
  assert.equal(P.carryBalance(pays, '2026-10', pr), 0);
  assert.equal(P.carryBalance(pays, '2026-10'), 7000000, 'eski qoida (pr yo‘q) — farqni ko‘rsatish uchun');
  // qisman berilgan: 1 500 000 -> qoldiq 500 000 (qator qarzi 2 000 000)
  assert.equal(P.carryBalance([row('2026-09', 1500000, 9000000)], '2026-10', pr), 500000);
});

test('qayta ochilib kamroq summa bilan qayta tasdiqlangan oy — ortiqcha keyingi oyga manfiy (A5-02)', () => {
  const pr = P.payrollCarryCtx('2026-09', [{ id: '2026-10', status: 'approved' }],
    [{ runId: '2026-10', personId: 'IQX-901', gross: 2000000, deduction: 500000, subBonus: 0 }], []);
  // to'lov paytidagi yozuvda ushlanma 0 edi (eski versiya), qayta tasdiqlangan qatorda — 500 000
  const pays = [row('2026-10', 2000000, 2000000, { deduction: 0 }), row('2026-10', 0, 2000000, { deduction: 500000, date: '2026-11-20' })];
  assert.equal(P.carryBalance(pays, '2026-11', pr), -500000);
});

test('o‘tish oyidan: avans — shu oy avanslari (hozirgi), o‘rinbosarlik qo‘shiladi; tasdiqlanmagan oy kirmaydi; qatori yo‘q — qarz 0', () => {
  const pr = P.payrollCarryCtx('2026-09', [{ id: '2026-09', status: 'approved' }, { id: '2026-10', status: 'submitted' }],
    [{ runId: '2026-09', personId: 'IQX-901', gross: 2000000, deduction: 100000, subBonus: 80000 }],
    [{ teacherId: 'IQX-901', month: '2026-09', amount: 300000 }]);
  // qarz: 2 000 000 − 300 000 − 100 000 + 80 000 = 1 680 000; berilgan 1 600 000 -> 80 000
  assert.equal(P.carryBalance([row('2026-09', 1600000, 2000000)], '2026-10', pr), 80000);
  // 2026-10 — HR hali tasdiqlamagan (qayta yuborilgan): hisobga kirmaydi
  assert.equal(P.carryBalance([row('2026-09', 1600000, 2000000), row('2026-10', 500000, 2000000)], '2026-11', pr), 80000);
  // tasdiqlangan oyda qatori yo'q xodimga berilgan — butunlay ortiqcha
  const pr2 = P.payrollCarryCtx('2026-09', [{ id: '2026-09', status: 'approved' }], [], []);
  assert.equal(P.carryBalance([row('2026-09', 400000, 400000)], '2026-10', pr2), -400000);
  // o'tish oyidan oldingi oy — eski qoida bilan qo'shiladi
  assert.equal(P.carryBalance([row('2026-08', 600000, 1000000), row('2026-09', 1600000, 2000000)], '2026-10', pr), 400000 + 80000);
});

test('audit 2026-12-15 (A2-F3): tasdiqlangan oy, to‘lanadigan 0 va maosh yozuvi yo‘q — oyning o‘z summasi qoldiqqa kiradi (baza Q01 bilan bir xil)', () => {
  // test-audit-11-maosh.sql Q01: IQX-904 ga o'tish oyidan (2026-09) oldin 300 000 ortiqcha berilgan; 2027-02 vedomostida maosh 100 000,
  //   oldingi qoldiq −300 000, to'lanadigan 0 (maosh yozuvi yo'q). Baza app.salary_carry('IQX-904', '2027-03') = −200 000.
  const pr = P.payrollCarryCtx('2026-09', [{ id: '2027-02', status: 'approved' }],
    [{ runId: '2027-02', personId: 'IQX-904', gross: 100000, deduction: 0, subBonus: 0, carryIn: -300000, payable: 0 }], []);
  const pays = [{ teacherId: 'IQX-904', month: '2026-08', paid: 1300000, gross: 1000000, advance: 0, deduction: 0, subBonus: 0, date: '2026-09-01' }];
  assert.equal(P.carryBalance(pays, '2027-02', pr, 'IQX-904'), -300000, 'vedomostdagi oldingi qoldiq (payroll_submit)');
  assert.equal(P.carryBalance(pays, '2027-03', pr, 'IQX-904'), -200000, 'avval −300 000: 100 000 o‘zlashtirilgani keyingi oyda yana ushlanardi');
  assert.equal(P.carryBalance(pays, '2027-03', pr), -200000, 'kalit berilmasa — yozuvlardan');
  // maosh berish oynasi (mart, maosh 1 000 000): hozirgi qarz = 1 000 000 + qoldiq — tasdiqlangan 800 000 ni beradi (avval 700 000 da to'xtardi)
  assert.equal(1000000 + P.carryBalance(pays, '2027-03', pr, 'IQX-904'), 800000);
  // maosh yozuvi umuman yo'q xodim: avans butun maoshni yopgan (to'lanadigan 0) — ortiqcha avans keyingi oydan ushlanadi (baza bilan bir xil)
  const pr2 = P.payrollCarryCtx('2026-09', [{ id: '2026-10', status: 'approved' }, { id: '2026-11', status: 'submitted' }],
    [{ runId: '2026-10', personId: 'IQX-905', gross: 500000, deduction: 0, subBonus: 0, payable: 0 },
     { runId: '2026-11', personId: 'IQX-905', gross: 500000, deduction: 0, subBonus: 0, payable: 0 }],
    [{ teacherId: 'IQX-905', month: '2026-10', amount: 600000 }]);
  assert.equal(P.carryBalance([], '2026-11', pr2, 'IQX-905'), -100000);
  assert.equal(P.carryBalance([], '2026-12', pr2, 'IQX-905'), -100000, 'tasdiqlanmagan oy (2026-11) — kirmaydi');
  // boshqa xodimning qatori — e'tiborsiz
  const pr3 = P.payrollCarryCtx('2026-09', [{ id: '2026-10', status: 'approved' }],
    [{ runId: '2026-10', personId: 'IQX-906', gross: 500000, deduction: 0, subBonus: 0, payable: 0 }], []);
  assert.equal(P.carryBalance([], '2026-11', pr3, 'IQX-905'), 0);
});

test('audit 2026-12-15 (A2-F5): to‘lanmagan tasdiqlangan oy qoldig‘i ikki marta sanalmaydi — qoldiqqa kiradi, to‘lov jami qoldiq bilan cheklanadi (baza F5 bilan bir xil)', () => {
  assert.ok(P.payOtherPaid && P.payGateCap, 'admin.html: payOtherPaid / payGateCap yo‘q');
  // mart: maosh 1 000 000, 600 000 berilgan; aprel tasdiqlangan (qoldiq 400 000 → 1 400 000), to'lanmagan; may — yuboriladi
  const lines = [{ runId: '2027-03', personId: 'IQX-916', gross: 1000000, deduction: 0, subBonus: 0, payable: 1000000 },
                 { runId: '2027-04', personId: 'IQX-916', gross: 1000000, deduction: 0, subBonus: 0, carryIn: 400000, payable: 1400000 }];
  const runs = [{ id: '2027-03', status: 'approved' }, { id: '2027-04', status: 'approved' }];
  const mar = { teacherId: 'IQX-916', month: '2027-03', paid: 600000, gross: 1000000, advance: 0, deduction: 0, subBonus: 0, date: '2027-04-05' };
  const pr = P.payrollCarryCtx('2026-09', runs, lines, []);
  assert.equal(P.carryBalance([mar], '2027-05', pr, 'IQX-916'), 1400000, 'may qoldig‘i: 400 000 + to‘lanmagan aprel 1 000 000 (avval 400 000 — aprel olgan qoldiq yana sanalardi)');
  // may tasdiqlandi (to'lanadigan 2 400 000) va to'liq berildi — aprelga endi berilmaydi
  const pr2 = P.payrollCarryCtx('2026-09', [...runs, { id: '2027-05', status: 'approved' }],
    [...lines, { runId: '2027-05', personId: 'IQX-916', gross: 1000000, deduction: 0, subBonus: 0, carryIn: 1400000, payable: 2400000 }], []);
  const may = { teacherId: 'IQX-916', month: '2027-05', paid: 2400000, gross: 1000000, advance: 0, deduction: 0, subBonus: 0, date: '2027-06-05' };
  const pays = [mar, may];
  const aprRaw = 1000000 + P.carryBalance(pays, '2027-04', pr2, 'IQX-916');   // aprel hozirgi qarzi: 1 000 000 + 400 000
  assert.equal(aprRaw, 1400000);
  assert.equal(P.payOtherPaid(pays, '2027-04', pr2), 2400000, 'keyingi oy (may) uchun berilgani (xabar uchun)');
  // audit 2026-12-17 (R1a-2): chegara — jami qoldiq (payTotalLeft: barcha tasdiqlangan oylar), keyingi oy to'lovi shu yerda
  assert.equal(P.payTotalLeft(pays, '2027-04', pr2, 'IQX-916'), 0, 'jami qoldiq 0 — may to‘lovi aprelni yopgan');
  assert.equal(P.payGateCap(pr2.lines['2027-04|IQX-916'], aprRaw, 0, P.payTotalLeft(pays, '2027-04', pr2, 'IQX-916')), 0, 'avval 1 400 000 (jami 3 400 000 berilardi)');
  assert.equal(P.carryBalance(pays, '2027-06', pr2, 'IQX-916'), 0, 'jami berilgan 3 000 000 = ishlagani');
  // oddiy tartib: aprel berilgan (1 400 000) — may chegarasi hozirgi qarz 1 000 000 (avvalgidek); oldingi oy to'lovi chegarani kamaytirmaydi
  const apr = { teacherId: 'IQX-916', month: '2027-04', paid: 1400000, gross: 1000000, advance: 0, deduction: 0, subBonus: 0, date: '2027-05-05' };
  const mayRaw = 1000000 + P.carryBalance([mar, apr], '2027-05', pr2, 'IQX-916');
  assert.equal(P.payOtherPaid([mar, apr], '2027-05', pr2), 0);
  assert.equal(P.payGateCap(pr2.lines['2027-05|IQX-916'], mayRaw, 0, P.payTotalLeft([mar, apr], '2027-05', pr2, 'IQX-916')), 1000000);
  // qayta ochilgan (tasdiqlanmagan) oy uchun berilgani — xabarda; o'tish oyidan oldingi oy va shu oy — yo'q
  const pr3 = P.payrollCarryCtx('2026-09', [{ id: '2027-03', status: 'approved' }, { id: '2027-04', status: 'returned' }, { id: '2027-05', status: 'approved' }], lines, []);
  assert.equal(P.payOtherPaid([mar, apr, { teacherId: 'IQX-916', month: '2026-08', paid: 50000 }, { teacherId: 'IQX-916', month: '2027-05', paid: 7 }], '2027-05', pr3), 1400000);
  assert.equal(P.payOtherPaid([apr], '2027-05', null), 0, 'tasdiq tartibi yo‘q — chegara yo‘q');
  assert.equal(P.payTotalLeft([apr], '2027-05', null), Infinity, 'tasdiq tartibi yo‘q — jami chegara yo‘q');
  assert.equal(P.payGateCap({ payable: 900000 }, 1000000, 100000), 800000, 'shu oy berilgani ayiriladi; tasdiqlangan summadan oshmaydi');
  assert.equal(P.payGateCap({ payable: 900000 }, 1000000, 100000, 300000), 300000, 'jami qoldiq chegarasi');
});

test('audit 2026-12-17 (R1a-2): chegara ikki tomonlama — oldingi oy qayta ochilganda keyingi oy, oldingi oyga keyin qo‘shilgan bonus beriladi (baza P1 / P2 / P3 bilan bir xil)', () => {
  const ln = (m, g, extra) => Object.assign({ runId: m, personId: 'IQT-803', gross: g, deduction: 0, subBonus: 0, pit: 0, payable: g }, extra || {});
  const sp = (m, paid) => ({ teacherId: 'IQT-803', month: m, paid, gross: 0, advance: 0, deduction: 0, subBonus: 0 });
  // P1: sentyabr berilgan, oktyabr tasdiqlangan; sentyabr qayta ochildi — oktyabrga 2 000 000 beriladi (avval 0: sentyabrga berilgani ayirilardi)
  const pr = P.payrollCarryCtx('2026-09', [{ id: '2026-09', status: 'returned' }, { id: '2026-10', status: 'approved' }], [ln('2026-09', 2000000), ln('2026-10', 2000000)], []);
  const pays = [sp('2026-09', 2000000)];
  const octRaw = 2000000 + P.carryBalance(pays, '2026-10', pr, 'IQT-803');
  assert.equal(octRaw, 2000000, 'qayta ochilgan sentyabr qoldiqqa kirmaydi');
  assert.equal(P.payGateCap(pr.lines['2026-10|IQT-803'], octRaw, 0, P.payTotalLeft(pays, '2026-10', pr, 'IQT-803')), 2000000);
  // P2: oktyabr va noyabr berilgan, oktyabr bonus bilan (2 500 000) qayta tasdiqlandi — 500 000 beriladi (avval 0)
  const pr2 = P.payrollCarryCtx('2026-09', [{ id: '2026-10', status: 'approved' }, { id: '2026-11', status: 'approved' }],
    [ln('2026-10', 2000000, { subBonus: 500000, payable: 2500000 }), ln('2026-11', 2000000)], []);
  const pays2 = [sp('2026-10', 2000000), sp('2026-11', 2000000)];
  const octRaw2 = 2500000 + P.carryBalance(pays2, '2026-10', pr2, 'IQT-803');
  assert.equal(P.payTotalLeft(pays2, '2026-10', pr2, 'IQT-803'), 500000);
  assert.equal(P.payGateCap(pr2.lines['2026-10|IQT-803'], octRaw2, 2000000, P.payTotalLeft(pays2, '2026-10', pr2, 'IQT-803')), 500000);
  // P3: may (aprel qoldig'i bilan 2 400 000) berilgan va qayta ochilgan — aprelga berilmaydi: may o'z hisobidan (1 000 000) ortiq berilgani ayiriladi
  const L = [ln('2027-03', 1000000), ln('2027-04', 1000000, { carryIn: 400000, payable: 1400000 }), ln('2027-05', 1000000, { carryIn: 1400000, payable: 2400000 })];
  const pr3 = P.payrollCarryCtx('2026-09', [{ id: '2027-03', status: 'approved' }, { id: '2027-04', status: 'approved' }, { id: '2027-05', status: 'returned' }], L, []);
  const pays3 = [sp('2027-03', 600000), sp('2027-05', 2400000)];
  const aprRaw = 1000000 + P.carryBalance(pays3, '2027-04', pr3, 'IQT-803');
  assert.equal(aprRaw, 1400000);
  assert.equal(P.payTotalLeft(pays3, '2027-04', pr3, 'IQT-803'), 0, 'mart 400 000 + aprel 1 000 000 − mayning ortiqchasi 1 400 000');
  assert.equal(P.payGateCap(pr3.lines['2027-04|IQT-803'], aprRaw, 0, P.payTotalLeft(pays3, '2027-04', pr3, 'IQT-803')), 0);
});

test('audit 2026-12-17 (R3-2): qayta ochilgan oy — oxirgi tasdiqlangan → yangi farqi, tuzatilmagan xodim tasdiqlangan qiymatda (baza K1–K3 bilan bir xil)', () => {
  assert.ok(P.prKeptDiff && P.prApplyKept && P.prDiffText, 'admin.html: prKeptDiff / prApplyKept / prDiffText yo‘q');
  const LA = {
    'IQX-901': { personType: 'staff', personId: 'IQX-901', name: 'Sinov Xodim Bir', gross: 3000000, deduction: 0, subBonus: 0, details: { camera: true }, inputs: { salary: 3000000, workDays: '1,2,3,4,5' } },
    'IQX-903': { personType: 'staff', personId: 'IQX-903', name: 'Sinov Uch', gross: 1000000, deduction: 0, subBonus: 0, inputs: { salary: 1000000 } },
    'IQX-904': { personType: 'staff', personId: 'IQX-904', name: 'Sinov To‘rt', gross: 900000, deduction: 0, subBonus: 0, inputs: { salary: 900000 } },
  };
  // bugungi hisob: IQX-901 oyligi noyabrda 3 300 000 ga oshirilgan; IQX-902 — unutilgan (yangi); IQX-903 — o'zgarishsiz; IQX-904 — hisoblanmadi
  const lines = [
    { personType: 'staff', personId: 'IQX-901', name: 'Sinov Xodim Bir', gross: 3300000, deduction: 0, subBonus: 0, advance: 0, carryIn: 0, payable: 3300000, inputs: { salary: 3300000, workDays: '1,2,3,4,5' } },
    { personType: 'staff', personId: 'IQX-902', name: 'Sinov Ikki', gross: 2000000, deduction: 0, subBonus: 0, advance: 0, carryIn: 0, payable: 2000000, inputs: { salary: 2000000 } },
    { personType: 'staff', personId: 'IQX-903', name: 'Sinov Uch', gross: 1000000, deduction: 0, subBonus: 0, advance: 0, carryIn: 0, payable: 1000000, inputs: { salary: 1000000 } },
  ];
  const D = P.prKeptDiff(lines, LA);
  assert.deepEqual(Array.from(D.changed, x => x.personId), ['IQX-901']);
  assert.deepEqual(Array.from(D.changed[0].fields), ['gross']);
  assert.deepEqual(Array.from(D.changed[0].inputs), ['salary']);
  assert.deepEqual(Array.from(D.added, x => x.personId), ['IQX-902']);
  assert.deepEqual(Array.from(D.removed, x => x.personId), ['IQX-904']);
  assert.deepEqual(Array.from(D.same, x => x.personId), ['IQX-903']);
  assert.equal(P.prDiffText(D.changed[0]), 'IQX-901 Sinov Xodim Bir: maosh 3 000 000 → 3 300 000; oylik (karta) 3000000 → 3300000');
  // hech kim tuzatilmadi — IQX-901 tasdiqlangan 3 000 000 da (kept), IQX-902 qo'shiladi, IQX-904 yuborilmaydi (baza o'zi qaytaradi)
  const keep = P.prApplyKept(lines, LA, []);
  assert.deepEqual(Array.from(keep, l => l.personId + ':' + l.gross + ':' + (l.kept ? 'kept' : '') + (l.correct ? 'fix' : '')), ['IQX-901:3000000:kept', 'IQX-902:2000000:', 'IQX-903:1000000:kept']);
  assert.equal(keep[0].payable, 3000000);
  assert.equal(keep[0].inputs.salary, 3000000, 'kiritmalar ham tasdiqlangandagidek');
  // IQX-901 tuzatiladi, IQX-904 olib tashlanadi
  const fix = P.prApplyKept(lines, LA, ['IQX-901', 'IQX-904']);
  assert.deepEqual(Array.from(fix, l => l.personId + ':' + l.gross + ':' + (l.correct ? 'fix' : '') + (l.remove ? 'rm' : '')),
    ['IQX-901:3300000:fix', 'IQX-902:2000000:', 'IQX-903:1000000:', 'IQX-904:undefined:fixrm']);
  // tasdiqlangan nusxa yo'q (birinchi yuborish) — o'zgarishsiz
  assert.equal(P.prApplyKept(lines, null, []).length, 3);
  assert.equal(P.prKeptDiff(lines, null).added.length, 3);
});

test('audit 2026-12-15 (A2-F2): muhrlangan JShDS — oy qarzidan ayiriladi (ushlangan soliq keyingi oyda xodimga qaytmaydi)', () => {
  const pr = P.payrollCarryCtx('2026-09', [{ id: '2027-03', status: 'approved' }],
    [{ runId: '2027-03', personId: 'IQX-917', gross: 2950000, deduction: 0, subBonus: 0, pit: 354000, payable: 2596000 }], []);
  assert.equal(P.carryBalance([{ teacherId: 'IQX-917', month: '2027-03', paid: 2596000, gross: 2950000, date: '2027-04-05' }], '2027-04', pr), 0, 'avval +354 000');
  assert.equal(P.carryBalance([], '2027-04', pr, 'IQX-917'), 2596000, 'to‘lanmagan oy — qo‘lga tegadigan summa');
  // soliqsiz qator (pit yo'q) — avvalgidek
  const pr0 = P.payrollCarryCtx('2026-09', [{ id: '2027-03', status: 'approved' }], [{ runId: '2027-03', personId: 'IQX-918', gross: 1000000, deduction: 0, subBonus: 0, payable: 1000000 }], []);
  assert.equal(P.carryBalance([{ teacherId: 'IQX-918', month: '2027-03', paid: 1000000, gross: 1000000 }], '2027-04', pr0), 0);
});

test('payMonthState: tugagan / joriy / kelgusi oy (A5-03)', () => {
  assert.equal(P.payMonthState('2026-11', '2026-12'), 'past');
  assert.equal(P.payMonthState('2026-12', '2026-12'), 'current');
  assert.equal(P.payMonthState('2027-01', '2026-12'), 'future');
});

test('prStale: oy tugamasdan yuborilgan vedomostni oy tugagach ham HR tasdiqlamaydi — baza payroll_decide \'stale\' bilan bir xil (A5-03, r4)', () => {
  // 2026-12 vedomosti 10-dekabrda yuborilgan — ushlanma o'sha kungacha qotgan: 1-yanvarda ham eskirgan (qayta yuborilmaguncha)
  assert.equal(P.prStale('2026-12', '2026-12-10'), true);
  assert.equal(P.prStale('2026-12', '2026-12-31'), true);
  // oy tugagach (keyingi oyning 1-kunidan) yuborilgan — HR tasdiqlaydi; yil chegarasi (dekabr -> yanvar)
  assert.equal(P.prStale('2026-12', '2027-01-01'), false);
  assert.equal(P.prStale('2026-12', '2027-02-15'), false);
  assert.equal(P.prStale('2026-11', '2026-12-01'), false);
  assert.equal(P.prStale('2026-11', '2026-11-30'), true);
  assert.equal(P.prStale('2026-09', '2026-10-01'), false);
  // yuborilgan kun noma'lum — eskirgan (baza: "submittedAt" bo'sh — 'stale')
  assert.equal(P.prStale('2026-12', ''), true);
  assert.equal(P.prStale('2026-12', null), true);
  // oy noto'g'ri — false (tugma holati boshqa tekshiruvlarga qoladi)
  assert.equal(P.prStale('', '2026-12-10'), false);
  assert.equal(P.prStale('2026-1', '2026-12-10'), false);
});

test('prDirPending: faqat tasdiqlangan oy qatorlari — yangi tartibda Direktor butun vedomostni tasdiqlaydi (A5-07; 2026-12-24)', () => {
  const runs = [{ id: '2026-10', status: 'returned' }, { id: '2026-11', status: 'submitted' }, { _id: '2026-12', status: 'approved' }, { id: '2027-01', status: 'draft' }];
  const lines = [
    { id: 'a', runId: '2026-10', needsDirector: true },
    { id: 'b', runId: '2026-11', needsDirector: true },
    { id: 'c', runId: '2026-12', needsDirector: true },
    { id: 'd', runId: '2026-12', needsDirector: true, directorOkAt: '2026-12-05' },
    { id: 'e', runId: '2027-01', needsDirector: true },
    { id: 'f', runId: '2026-11', needsDirector: false },
  ];
  assert.deepEqual(Array.from(P.prDirPending(lines, runs), l => l.id), ['c']);
  assert.equal(P.prDirPending(null, runs).length, 0);
});

test('prWho: ism, bo‘lmasa rol; topilmasa «—» — ichki ID (UUID) hech qachon chiqmaydi (A5-08)', () => {
  const uid = '3f2a9c1e-0000-4000-8000-000000000001';
  assert.equal(P.prWho(uid, { [uid]: { name: 'Sinov Moliyachi', role: 'Moliya menejeri' } }), 'Sinov Moliyachi');
  assert.equal(P.prWho(uid, { [uid]: { name: '', role: 'Moliya menejeri' } }), 'Moliya menejeri');
  assert.equal(P.prWho(uid, {}), '—');
  assert.equal(P.prWho(uid, null), '—');
  assert.equal(P.prWho('', {}), '—');
});

// ---- karta va naqd qism (egasi, 2026-12-26) — baza: payroll_submit "cardDue" = least(to'lanadigan, kartadagi summa); test-maosh-karta.sql
test('karta qismi: to‘lanadigandan oshmaydi, belgilanmagan — 0; qolgani naqd', () => {
  assert.deepEqual([P.payCardDue(6000000, 10000000), P.payCardDue(6000000, 5000000), P.payCardDue(0, 5000000), P.payCardDue(null, 5000000), P.payCardDue(6000000, 0)], [6000000, 5000000, 0, 0, 0]);
  const x = P.payLineSplit({ payable: 10000000, cardDue: 6000000 }); assert.deepEqual([x.card, x.cash], [6000000, 4000000]);
  const old = P.payLineSplit({ payable: 3000000, cardDue: null }); assert.deepEqual([old.card, old.cash], [0, 3000000]);
  assert.equal(P.payHasSplit([{ payable: 1, cardDue: null }, { payable: 1, cardDue: 0 }]), false); assert.equal(P.payHasSplit([{ cardDue: 5 }]), true);
});
test('maosh berish: usulga mos summa — avval karta, avval naqd, bo‘lib berish, o‘zaro hisob', () => {
  const l = { payable: 10000000, cardDue: 6000000 }, pay = (method, paid) => ({ month: '2026-12', method, paid });
  const g = (pays, cap) => { const x = P.payParts(l, pays, '2026-12', cap); return [x.split, x.cardLeft, x.cashLeft]; };
  assert.deepEqual(g([], 10000000), [true, 6000000, 4000000]);
  assert.deepEqual(g([pay('card', 6000000)], 4000000), [true, 0, 4000000]);
  assert.deepEqual(g([pay('cash', 4000000)], 6000000), [true, 6000000, 0]);
  assert.deepEqual(g([pay('cash', 1500000)], 8500000), [true, 6000000, 2500000]);
  assert.deepEqual(g([pay('card', 2000000)], 8000000), [true, 4000000, 4000000]);
  assert.deepEqual(g([pay('offset', 300000)], 9700000), [true, 6000000, 3700000]);   // o'zaro hisob naqd qismidan
  assert.deepEqual(g([pay('cash', 10000000)], 0), [true, 0, 0]);                       // hammasi naqd berilgan — kartaga qolmaydi
  assert.deepEqual(g([{ month: '2026-11', method: 'card', paid: 6000000 }], 10000000), [true, 6000000, 4000000]);   // boshqa oy to'lovi hisobga kirmaydi
  const n = P.payParts({ payable: 3000000, cardDue: null }, [], '2026-12', 3000000); assert.deepEqual([n.split, n.cardLeft, n.cashLeft], [false, 0, 3000000]);
});
test('karta ro‘yxati chegarasi (payLineCap) — oldingi qoldiq, avans, JShDS va berilgani bilan', () => {
  const line = { runId: '2026-12', personId: 'IQX-901', gross: 10000000, deduction: 200000, subBonus: 100000, pit: 0, payable: 9900000, cardDue: 6000000 };
  const nov = { runId: '2026-11', personId: 'IQX-901', gross: 5000000, payable: 5000000 };
  const pr = P.payrollCarryCtx('2026-11', [{ id: '2026-11', status: 'approved' }, { id: '2026-12', status: 'approved' }], [line, nov], [{ teacherId: 'IQX-901', month: '2026-12', amount: 1000000 }]);
  const p11 = { teacherId: 'IQX-901', month: '2026-11', paid: 4000000 };   // noyabrdan 1 000 000 qolgan
  assert.equal(P.payLineCap(line, [p11], '2026-12', pr), 9900000);
  assert.equal(P.payLineCap(line, [p11, { teacherId: 'IQX-901', month: '2026-12', paid: 6000000, method: 'card' }], '2026-12', pr), 3900000);
  assert.equal(P.payLineCap(line, [Object.assign({}, p11, { paid: 5000000 })], '2026-12', pr), 8900000);   // qoldiq keyin berilgan — chegara ham kamayadi
});
test('qayta ochilgan oy: tasdiqlangan qiymatda qolgan qatorda karta qismi o‘sha summadan', () => {
  const out = P.prApplyKept([{ personId: 'IQX-1', gross: 12000000, deduction: 0, subBonus: 0, advance: 0, carryIn: 0, payable: 12000000, cardPay: 11000000, cardDue: 11000000 }], { 'IQX-1': { gross: 10000000 } }, []);
  assert.deepEqual([out[0].payable, out[0].cardDue], [10000000, 10000000]);
});
