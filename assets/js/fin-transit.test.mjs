// fin-transit.js sinovi (faqat sof qism):  node --test assets/js/fin-transit.test.mjs
//   Yo'ldagi pul (F3.4): stavkalar ro'yxati, komissiya va stavka, stavka mosligi (bardosh), stavkadan yalpi summa, oy hisoblari,
//   qator turiga mos kanallar, hisob-kitob so'rovi, oyni yopish to'siqlari, tavsiya matni. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { parseRates, feeOf, rateOf, rateFits, grossFromRate, monthStart, monthLabel, prevMonth, nextMonth, chOptions, settlePayload,
  closeBlock, guessText, KIND_LABEL } from './fin-transit.js';

test('stavkalar ro\'yxati: «;», vergul, bo\'sh joy; tartib va takror; xato', () => {
  assert.deepEqual(parseRates('1;0.2'), [0.2, 1]);
  assert.deepEqual(parseRates('1,5; 0.2 ;1,5'), [0.2, 1.5]);
  assert.deepEqual(parseRates(''), []);
  assert.deepEqual(parseRates(null), []);
  assert.equal(parseRates('0.2;abc'), null);
});

test('komissiya va stavka', () => {
  assert.equal(feeOf(148500, 150000), 1500);
  assert.equal(rateOf(148500, 150000), 1);
  assert.equal(rateOf(1497000, 1500000), 0.2);
  assert.equal(rateOf(100, 0), null);
  assert.equal(feeOf(0.1, 0.3), 0.2);
});

test('stavka mosligi: bardosh ichida / tashqarida; stavkasiz kanal — null', () => {
  assert.equal(rateFits(1.04, '0.2;1', 0.05), true);
  assert.equal(rateFits(1.06, [0.2, 1], 0.05), false);
  assert.equal(rateFits(0.2, '0.2;1'), true);
  assert.equal(rateFits(3.2, '', 0.05), null);
  assert.equal(rateFits(null, '1', 0.05), null);
});

test('stavkadan yalpi summa', () => {
  assert.equal(grossFromRate(99000, 1), 100000);
  assert.equal(grossFromRate(99000, 0), 99000);
  assert.equal(grossFromRate(1000, 0.2), 1002);
});

test('oy hisoblari va nomi', () => {
  assert.equal(monthStart('2027-01-20'), '2027-01-01');
  assert.equal(monthStart(''), '');
  assert.equal(prevMonth('2027-01-01'), '2026-12-01');
  assert.equal(nextMonth('2027-12-01'), '2028-01-01');
  assert.equal(nextMonth('2027-01-01'), '2027-02-01');
  assert.equal(monthLabel('2027-02-01'), 'fevral 2027');
});

const CHS = [{ id: 'click', name: 'Click', active: true }, { id: 'payme', name: 'Payme', active: false }, { id: 'pos', name: 'Terminal (POS)' },
  { id: 'cit', name: 'Bankka topshirilgan naqd', active: true }];
test('qator turiga mos kanallar: OP-02 — faqat cit; OP-03 — cit siz va faol', () => {
  assert.deepEqual(chOptions(CHS, 'OP-02').map(c => c.id), ['cit']);
  assert.deepEqual(chOptions(CHS, 'OP-03').map(c => c.id), ['click', 'pos']);
});

test('hisob-kitob so\'rovi: yangi, tahrir (rev), alohida komissiya, davr, izoh, olib tashlash, tavsiyadan', () => {
  const L = { id: 'B1', amount: 148500 };
  assert.deepEqual(settlePayload(L, { channel: 'click', gross: '150000', periodFrom: '2027-01-05', periodTo: '2027-01-05', note: '  ' }),
    { lineId: 'B1', channel: 'click', feeMode: 'net', gross: 150000, periodFrom: '2027-01-05', periodTo: '2027-01-05' });
  const E = { id: 'B1', amount: 148500, settlement: { rev: 3 } };
  assert.deepEqual(settlePayload(E, { channel: 'click', feeMode: 'separate', gross: 999999, note: ' aksiya ' }),
    { lineId: 'B1', rev: 3, channel: 'click', feeMode: 'separate', gross: 148500, note: 'aksiya' });
  assert.deepEqual(settlePayload(E, { remove: true }), { lineId: 'B1', rev: 3, remove: true });
  assert.equal(settlePayload(L, { channel: 'click', gross: 150000, src: 'guess' }).src, 'auto');
  assert.equal('periodFrom' in settlePayload(L, { channel: 'click', gross: 150000, periodFrom: '', periodTo: '' }), false);
});

test('oyni yopish to\'siqlari tartibi', () => {
  const st = { canClose: true, monthOver: true, bankOpen: 0, unsettled: 0, unsettledCit: 0 };
  const ch = { id: 'click', calc: {}, close: null, prevClosed: true };
  assert.equal(closeBlock(st, ch), '');
  assert.match(closeBlock({ ...st, canClose: false }, ch), /buxgalter/);
  assert.match(closeBlock(st, { ...ch, calc: { before: true } }), /keyin boshlanadi/);
  assert.equal(closeBlock(st, { ...ch, close: { id: 'x' } }), 'oy yopilgan');
  assert.equal(closeBlock({ ...st, monthOver: false }, ch), 'oy hali tugamagan');
  assert.equal(closeBlock(st, { ...ch, prevClosed: false }), 'oldingi oy yopilmagan');
  assert.match(closeBlock({ ...st, bankOpen: 2 }, ch), /2 ta bank kirim qatori/);
  assert.match(closeBlock({ ...st, unsettled: 3, unsettledCit: 1 }, ch), /^3 ta/);
  assert.match(closeBlock({ ...st, unsettled: 3, unsettledCit: 1 }, { ...ch, id: 'cit' }), /^1 ta/);
  assert.equal(closeBlock({ ...st, unsettled: 3 }, { ...ch, id: 'cit' }), '');
});

test('tavsiya matni', () => {
  assert.equal(guessText(null), 'kanal aniqlanmadi');
  assert.match(guessText({ channel: 'payme' }), /faqat kanal/);
  assert.equal(guessText({ channel: 'click', gross: 150000, how: 'days', periodFrom: '2027-01-05', periodTo: '2027-01-05', rate: 1 }), '05.01 to‘lovlari, 1 %');
  assert.equal(guessText({ channel: 'pos', gross: 1500000, how: 'days', periodFrom: '2027-01-10', periodTo: '2027-01-11', rate: 0.2 }), '10.01–11.01 to‘lovlari, 0,2 %');
  assert.match(guessText({ channel: 'cit', gross: 1, how: 'ko2', periodFrom: '2027-01-07', periodTo: '2027-01-07' }), /KO-2/);
  assert.match(guessText({ channel: 'click', gross: 100000, how: 'rate', rate: 1 }), /davr topilmadi/);
  assert.equal(KIND_LABEL.set, 'Bankdan kelgan (hisob-kitob)');
});

// ---------- audit 2026-12-15 (A6)
test('A6-F6: bankka topshirilgan naqd (cit) komissiyasiz — yalpi doim bank qatori summasi (boshqa kanalda — kiritilgani)', () => {
  const l = { id: 'B4', amount: 2000000 };
  assert.equal(settlePayload(l, { channel: 'cit', gross: 2005000 }).gross, 2000000);
  assert.equal(settlePayload(l, { channel: 'cit', gross: '' }).gross, 2000000);
  assert.equal(settlePayload(l, { channel: 'click', gross: 2020202.02 }).gross, 2020202.02);
});
