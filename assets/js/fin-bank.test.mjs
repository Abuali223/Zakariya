// fin-bank.js sinovi (faqat sof qism):  node --test assets/js/fin-bank.test.mjs
//   Bank ko'chirmasini yuklash (F3.2): fayl kodlash (UTF-8 / Windows-1251), CSV ajratgichi va qo'shtirnoq, summa va sana ko'rinishlari,
//   sarlavha qatorini topish (ruscha va o'zbekcha nomlar), kirish / chiqish qoldig'i, fayldagi hisob raqami, qatorlar (debet / kredit
//   yoki bitta summa ustuni, almashtirish, jami qatorlari), qoldiq tekshiruvi va server so'rovi. Ma'lumotlar to'qima (STIR, hisob
//   raqamlari 0 bilan — haqiqiy emas).
import test from 'node:test';
import assert from 'node:assert/strict';
import { decodeBytes, splitCsv, parseNum, parseDay, normHead, detectHeader, findBalances, findAccount, buildLines, checkBalance, bankPayload, fmtAcc, BANK_FIELDS } from './fin-bank.js';

const NB = String.fromCharCode(160);
// Ruscha bank-mijoz eksportiga o'xshash (to'qima) CSV
const RU = [
  'Выписка по счету 00208000000000000001;;;;;;;',
  'за период с 01.01.2027 по 31.01.2027;;;;;;;',
  'Входящий остаток;;;;;10 000 000,00;;',
  'Дата;№ док.;Наименование корреспондента;ИНН;Счет корреспондента;Дебет;Кредит;Назначение платежа',
  '08.01.2027;n1;Sinov Bank;000000102;;;2 000 000,00;Naqd tushum',
  '08.01.2027;145;"Sinov Ta\'minotchi; MChJ";000000101;00000000000000000101;1 500 000,00;;"Kommunal ""yanvar"""',
  '10.01.2027;;Sinov Bank;;;5 000,00;;Komissiya',
  'Итого обороты;;;;;1 505 000,00;2 000 000,00;',
  'Исходящий остаток;;;;;10 495 000,00;;',
].join('\r\n');

test('kodlash: UTF-8 (BOM bilan) va Windows-1251', () => {
  assert.equal(decodeBytes(new TextEncoder().encode('﻿Дата;Сумма')), 'Дата;Сумма');
  const cp1251 = new Uint8Array([0xC4, 0xE0, 0xF2, 0xE0]);   // «Дата» Windows-1251 da
  assert.equal(decodeBytes(cp1251), 'Дата');
});
test('CSV: ajratgich (; , tab), qo‘shtirnoq ichida ajratgich va ikki qo‘shtirnoq, bo‘sh qatorlar tashlanadi', () => {
  const r = splitCsv(RU);
  assert.equal(r.length, 9);
  assert.equal(r[5][2], "Sinov Ta'minotchi; MChJ");
  assert.equal(r[5][7], 'Kommunal "yanvar"');
  assert.deepEqual(splitCsv('a,b\n1,"2,5"\n\n'), [['a', 'b'], ['1', '2,5']]);
  assert.deepEqual(splitCsv('a\tb\n1\t2'), [['a', 'b'], ['1', '2']]);
  assert.deepEqual(splitCsv('a;"x\ny";c'), [['a', 'x\ny', 'c']]);
});
test('summa: bo‘shliqli, vergulli, nuqtali, qavsli, minusli, so‘m belgisi bilan; noto‘g‘ri — null', () => {
  assert.equal(parseNum('1 234 567,89'), 1234567.89);
  assert.equal(parseNum('1' + NB + '234' + NB + '567,8'), 1234567.8);
  assert.equal(parseNum('1,234,567.89'), 1234567.89);
  assert.equal(parseNum('1.234.567,89'), 1234567.89);
  assert.equal(parseNum('1234567.89'), 1234567.89);
  assert.equal(parseNum('1,234,567'), 1234567);
  assert.equal(parseNum('(5 000,00)'), -5000);
  assert.equal(parseNum('-5000'), -5000);
  assert.equal(parseNum('12 500 so‘m'), 12500);
  assert.equal(parseNum(1500000.004), 1500000);
  assert.equal(parseNum(''), null);
  assert.equal(parseNum('-'), null);
  assert.equal(parseNum('01.01.2027'), null);
  assert.equal(parseNum('abc'), null);
});
test('sana: dd.mm.yyyy, dd.mm.yy, dd/mm/yyyy, ISO, vaqt bilan, Excel seriya raqami; mavjud bo‘lmagan sana — bo‘sh', () => {
  assert.equal(parseDay('08.01.2027'), '2027-01-08');
  assert.equal(parseDay('8.1.27'), '2027-01-08');
  assert.equal(parseDay('08/01/2027'), '2027-01-08');
  assert.equal(parseDay('2027-01-08'), '2027-01-08');
  assert.equal(parseDay('08.01.2027 10:15:00'), '2027-01-08');
  assert.equal(parseDay(46395), '2027-01-08');
  assert.equal(parseDay('30.02.2027'), '');
  assert.equal(parseDay('Итого'), '');
  assert.equal(parseDay(5), '');
});
test('sarlavha matni: kichik harf, ё → е, apostroflar, nuqta', () => {
  assert.equal(normHead('  № Док. '), '№ док');
  assert.equal(normHead('Счёт'), 'счет');
  assert.equal(normHead("TO‘LOV  maqsadi"), "to'lov maqsadi");
});
test('sarlavha qatori (ruscha): ustunlar avtomatik topiladi', () => {
  const r = splitCsv(RU), H = detectHeader(r);
  assert.equal(H.row, 3);
  assert.deepEqual(H.map, { day: 0, docNo: 1, partyName: 2, partyStir: 3, partyAccount: 4, debit: 5, credit: 6, purpose: 7 });
});
test('sarlavha qatori (o‘zbekcha, bitta summa ustuni); «Bank nomi» tomon nomi deb olinmaydi', () => {
  const r = [['Sana', 'Hujjat raqami', 'Bank nomi', 'Kontragent', 'STIR', 'Hisob raqami', 'MFO', 'Summa', "To‘lov maqsadi"]];
  assert.deepEqual(detectHeader(r).map, { day: 0, docNo: 1, partyName: 3, partyStir: 4, partyAccount: 5, partyMfo: 6, amount: 7, purpose: 8 });
});
test('sarlavha topilmasa — row −1 (ustunlar qo‘lda)', () => {
  assert.equal(detectHeader([['a', 'b'], ['1', '2']]).row, -1);
  assert.equal(detectHeader([]).row, -1);
});
test('qoldiqlar: o‘ngdagi katak, bitta katak ichida, ruscha va o‘zbekcha', () => {
  assert.deepEqual(findBalances(splitCsv(RU)), { opening: 10000000, closing: 10495000 });
  assert.deepEqual(findBalances([["Kirish qoldig‘i: 1 000,50"], ['Chiqish qoldig‘i', '', '2 000']]), { opening: 1000.5, closing: 2000 });
  assert.deepEqual(findBalances([['Дата', 'Сумма']]), { opening: null, closing: null });
});
test('fayldagi hisob raqami: tanlangani bo‘lsa — o‘sha; bitta bo‘lsa — o‘sha; bir nechta va tanlangani yo‘q — bo‘sh', () => {
  const r = splitCsv(RU);
  assert.equal(findAccount(r, 3, '00208000000000000001'), '00208000000000000001');
  assert.equal(findAccount(r, 3, ''), '00208000000000000001');
  assert.equal(findAccount([['00208000000000000001 / 00208000000000000002']], 1, '00208000000000000009'), '');
  assert.equal(findAccount([['Hisob: 00208 000 0 00000000 003']], 1, ''), '00208000000000000003');
});
test('qatorlar: debet → chiqim, kredit → kirim; jami va qoldiq qatorlari o‘tkazib yuboriladi; raqamli rekvizitlar tekshiriladi', () => {
  const r = splitCsv(RU), H = detectHeader(r), P = buildLines(r, H.row, H.map);
  assert.equal(P.lines.length, 3);
  assert.deepEqual(P.lines[1], { row: 6, day: '2027-01-08', dir: 'out', amount: 1500000, docNo: '145', partyName: "Sinov Ta'minotchi; MChJ", partyStir: '000000101',
    partyAccount: '00000000000000000101', partyMfo: '', purpose: 'Kommunal "yanvar"' });
  assert.equal(P.lines[0].dir, 'in');
  assert.equal(P.lines[2].partyStir, '');
  assert.deepEqual(P.skipped.map(s => s.row), [8, 9]);
  assert.equal(buildLines(r, H.row, H.map, { swap: true }).lines[0].dir, 'out');
});
test('qatorlar: bitta summa ustuni (minus — chiqim), noto‘g‘ri STIR / hisob raqami tashlanadi, debet va kredit ikkalasi — o‘tkazib yuboriladi', () => {
  const r = [['Sana', 'Summa', 'STIR', 'Hisob raqami'], ['01.02.2027', '-1 000', '12345', '123'], ['02.02.2027', '2 000', '00000000000014', '00000000000000000202'], ['03.02.2027', '', '', '']];
  const P = buildLines(r, 0, detectHeader(r).map);
  assert.deepEqual(P.lines.map(l => l.dir + ':' + l.amount + ':' + l.partyStir + ':' + l.partyAccount), ['out:1000::', 'in:2000:00000000000014:00000000000000000202']);
  assert.deepEqual(P.skipped, [{ row: 4, why: 'summa yo‘q' }]);
  const r2 = [['Дата', 'Дебет', 'Кредит'], ['01.02.2027', '5', '6']];
  assert.equal(buildLines(r2, 0, detectHeader(r2).map).skipped[0].why, 'debet va kredit ikkalasi to‘ldirilgan');
});
test('qoldiq tekshiruvi: mos / mos emas / qoldiqsiz; kirim-chiqim almashtirilsa mos kelishi', () => {
  const r = splitCsv(RU), H = detectHeader(r), L = buildLines(r, H.row, H.map).lines;
  assert.deepEqual(checkBalance(L, 10000000, 10495000), { inSum: 2000000, outSum: 1505000, check: 'ok', calc: 10495000, diff: 0, swapFits: false });
  const m = checkBalance(L, 10000000, 10490000);
  assert.equal(m.check, 'mismatch'); assert.equal(m.diff, -5000); assert.equal(m.swapFits, false);
  assert.equal(checkBalance(L, 10000000, 9505000).swapFits, true);
  assert.equal(checkBalance(L, null, 1).check, 'none');
  assert.equal(checkBalance([{ dir: 'in', amount: 0.1 }, { dir: 'in', amount: 0.2 }], 0, 0.3).check, 'ok');
});
test('server so‘rovi: davr qatorlardan, qoldiq son yoki null, «baribir yuklash» sababi bilan; satr raqami yuborilmaydi', () => {
  const r = splitCsv(RU), H = detectHeader(r), L = buildLines(r, H.row, H.map).lines;
  const p = bankPayload({ accountId: 'ba_1', fileName: 'v.csv', fileHash: 'a'.repeat(64), fileAccount: '00208000000000000001', opening: 10000000, closing: null, lines: L, dryRun: true });
  assert.equal(p.periodFrom, '2027-01-08'); assert.equal(p.periodTo, '2027-01-10');
  assert.equal(p.closing, null); assert.equal(p.dryRun, true); assert.equal('ignoreBalance' in p, false);
  assert.equal('row' in p.lines[0], false); assert.equal(p.lines.length, 3);
  const q = bankPayload({ accountId: 'ba_1', lines: L, ignoreBalance: true, note: '  Bank xatosi ' });
  assert.equal(q.ignoreBalance, true); assert.equal(q.note, 'Bank xatosi'); assert.equal(q.opening, null); assert.equal('dryRun' in q, false);
});
test('hisob raqami ko‘rinishi va maydonlar ro‘yxati', () => {
  assert.equal(fmtAcc('00208000000000000001'), '00208 000 0 00000000 001');
  assert.equal(fmtAcc('123'), '123');
  assert.deepEqual(BANK_FIELDS.filter(f => f.req).map(f => f.k), ['day']);
});
