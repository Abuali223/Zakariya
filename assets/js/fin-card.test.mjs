// fin-card.js sinovi (faqat sof qism):  node --test assets/js/fin-card.test.mjs
//   Korporativ karta (F3.5): hisobot muddati, sarf yoshi matni, sarf chekini tanlash (summa, ±30 kun, eng yaqin sana), bog'lash va
//   bog'lashni bekor qilish so'rovlari, kartalar bo'yicha jami. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { cardDaysOk, ageText, docMatches, linkPayload, unlinkPayload, cardTotals } from './fin-card.js';

test('hisobot muddati: 1–30 ish kuni, butun son', () => {
  assert.equal(cardDaysOk('10'), true); assert.equal(cardDaysOk(1), true); assert.equal(cardDaysOk(30), true);
  for (const v of ['0', '31', '', '2.5', '-1', 'abc', null, '100']) assert.equal(cardDaysOk(v), false, String(v));
});

test('sarf yoshi: bugun, ish kunlari, muddatdan o\'tgani', () => {
  assert.equal(ageText(null, 10), '');
  assert.equal(ageText(0, 10), 'bugun');
  assert.equal(ageText(4, 10), '4 ish kuni');
  assert.equal(ageText(10, 10), '10 ish kuni');
  assert.equal(ageText(12, 10), '12 ish kuni · muddatdan 2 kun o‘tgan');
  assert.equal(ageText(12, 0), '12 ish kuni');
});

test('sarf cheki: summa bir xil, ±30 kun, eng yaqini birinchi', () => {
  const line = { lineId: 'bl_1', day: '2027-01-20', amount: 150000, rev: 2 };
  const docs = [
    { id: 'x_far', day: '2026-12-15', amount: 150000 },        // 36 kun — yo'q
    { id: 'x_b', day: '2027-01-25', amount: 150000 },          // 5 kun
    { id: 'x_a', day: '2027-01-19', amount: '150000.00' },     // 1 kun
    { id: 'x_sum', day: '2027-01-20', amount: 150000.01 },     // summa boshqa
    { id: 'x_edge', day: '2027-02-19', amount: 150000 }];      // roppa-rosa 30 kun
  assert.deepEqual(docMatches(line, docs).map(d => d.id), ['x_a', 'x_b', 'x_edge']);
  assert.deepEqual(docMatches({ lineId: null, rest: -5000 }, docs), []);
  assert.deepEqual(docMatches(line, null), []);
});

test('bog\'lash va bekor qilish so\'rovlari — statiya OP-06', () => {
  const l = { lineId: 'bl_1', rev: '3', amount: 1 };
  assert.deepEqual(linkPayload(l, 'x_1'), { id: 'bl_1', rev: 3, articleId: 'OP-06', linkSrc: 'exp', linkId: 'x_1' });
  assert.deepEqual(unlinkPayload(l), { id: 'bl_1', rev: 3, articleId: 'OP-06' });
});

test('kartalar bo\'yicha jami: manfiy (ortiqcha qaytarilgan) qoldiq hisobga olinmaydi', () => {
  assert.deepEqual(cardTotals([
    { unreported: 217000, unreportedN: 3, overdueN: 2, overdueSum: 177000 },
    { unreported: -52000, unreportedN: 0, overdueN: 0, overdueSum: 0 },
    { unreported: 0.1, unreportedN: 1, overdueN: 0, overdueSum: 0 },
    { unreported: 0.2, unreportedN: 1, overdueN: 1, overdueSum: 0.2 }]),
  { unreported: 217000.3, unreportedN: 5, overdueN: 3, overdueSum: 177000.2 });
  assert.deepEqual(cardTotals(), { unreported: 0, unreportedN: 0, overdueN: 0, overdueSum: 0 });
});
