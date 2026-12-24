// fin-ptax.js sinovi (faqat sof qism):  node --test assets/js/fin-ptax.test.mjs
//   F6.3: xulosa, uch ustunli solishtiruv, to'lov qatori, INPS reyestri CSV, hisobot kiritish tekshiruvi. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { ptaxSummary, ptaxProblem, ptaxCompare, ptaxPayLine, ptaxCsv, ptaxReportCheck, PTAX_PROB } from './fin-ptax.js';

test('xulosa va muammo matni', () => {
  assert.equal(ptaxSummary({ problems: [], report: { pit: 1 } }).text, 'Hisob, bosh kitob va topshirilgan hisobot mos');
  assert.equal(ptaxSummary({ problems: [], due: '2027-02-15' }).text, 'Hisob mos; hisobot muddati 15.02.2027');
  const s = ptaxSummary({ problems: [{ code: 'report_diff', level: 'error' }, { code: 'paid_short', level: 'warn' }] });
  assert.equal(s.tone, 'bad'); assert.equal(s.text, '2 ta muammo (1 ta xato)');
  assert.equal(ptaxSummary({ problems: [{ code: 'report_late', level: 'warn' }] }).tone, 'warn');
  assert.equal(ptaxProblem({ code: 'no_rates' }), PTAX_PROB.no_rates);
  assert.equal(ptaxProblem({ code: 'yangi' }), 'yangi');
  // audit 2026-12-15 (A2-F2): vedomostda ushlangan JShDS hisobdan farq qiladi — tushunarli matn (kod emas), nima qilish kerakligi bilan
  assert.match(ptaxProblem({ code: 'pit_withheld' }), /ushlab qolingan JShDS hisobdan farq qiladi.*qayta ochsin, kassir vedomostni qayta tayyorlasin/);
});

test('solishtiruv va to‘lov', () => {
  const c = ptaxCompare({ totals: { pit: 690000, inps: 5750, social: 690000 }, gl: { pit: 690000, inps: 5750, social: 862500 }, report: null });
  assert.deepEqual(c.map(x => x.ok), [true, true, false]);
  assert.equal(c[0].rep, null);
  assert.equal(ptaxCompare({ totals: { pit: 1 } })[0].gl, null);
  assert.equal(ptaxPayLine({ need6410: 684250, paid6410: 0 }, '6410'), '6410: kerak 684 250 so‘m, muddatgacha o‘tkazilgan 0 so‘m, qoldi 684 250 so‘m');
  assert.equal(ptaxPayLine({ need6520: 10, paid6520: 10 }, '6520'), '6520: kerak 10 so‘m, muddatgacha o‘tkazilgan 10 so‘m');
});

test('INPS reyestri CSV va hisobot tekshiruvi', () => {
  const csv = ptaxCsv({ people: [{ name: 'Sinov "Bir"', e: 'teachers:t1', amount: 100, pit: 12, inps: 1, social: 12, net: 88 }, { type: 'staff', pid: 'S9', amount: 5, pit: 0, inps: 0, social: 0, net: 5 }] }).split('\n');
  assert.equal(csv[0], 'Xodim;Kalit;Hisoblangan;JShDS;INPS;Ijtimoiy soliq;Qo‘lga');
  assert.equal(csv[1], '"Sinov ""Bir""";teachers:t1;100;12;1;12;88');
  assert.equal(csv[2], ';staff:S9;5;0;0;0;5');
  assert.deepEqual(ptaxReportCheck({ pit: '690 000', inps: '5750', social: '690000', filedOn: '2027-02-01', note: ' ok ' }, '2027-01-31', '2027-02-02').p,
    { pit: 690000, inps: 5750, social: 690000, filedOn: '2027-02-01', note: 'ok' });
  assert.match(ptaxReportCheck({ pit: '', inps: 0, social: 0, filedOn: '2027-02-01' }, '2027-01-31').err, /Uchala/);
  assert.match(ptaxReportCheck({ pit: 1, inps: 2, social: 0, filedOn: '2027-02-01' }, '2027-01-31').err, /INPS/);
  assert.match(ptaxReportCheck({ pit: 1, inps: 0, social: 0, filedOn: '2027-01-31' }, '2027-01-31').err, /sana/);
  assert.match(ptaxReportCheck({ pit: 1, inps: 0, social: 0, filedOn: '2027-02-05' }, '2027-01-31', '2027-02-02').err, /sana/);
});

test('INPS reyestri CSV: formula injeksiyasi neytrallanadi (audit 2026-12-15, A10-F5)', () => {
  const csv = ptaxCsv({ people: [
    { name: '=cmd|\' /C calc\'!A0', e: '@teachers:t1', amount: 100, pit: 12, inps: 1, social: 12, net: 88 },
    { name: '+Sinov', e: '-staff:S1', amount: 5, pit: 0, inps: 0, social: 0, net: -3 },
    { name: '\tSinov "Tab"', e: '\rstaff:S2', amount: 1, pit: 0, inps: 0, social: 0, net: 1 },
    { name: 'Sinov Uch', e: 'staff:S3', amount: 1, pit: 0, inps: 0, social: 0, net: 1 },
  ] }).split('\n');
  assert.equal(csv[1], "'=cmd|' /C calc'!A0;'@teachers:t1;100;12;1;12;88");
  assert.equal(csv[2], "'+Sinov;'-staff:S1;5;0;0;0;-3", 'manfiy SON (qo‘lga) — son bo‘lib qoladi');
  assert.equal(csv[3], `"'\tSinov ""Tab""";"'\rstaff:S2";1;0;0;0;1`);
  assert.equal(csv[4], 'Sinov Uch;staff:S3;1;0;0;0;1', 'oddiy matn — o‘zgarmaydi');
});
