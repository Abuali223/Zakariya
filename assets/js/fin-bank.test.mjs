// fin-bank.js sinovi (faqat sof qism):  node --test assets/js/fin-bank.test.mjs
//   Bank ko'chirmasini yuklash (F3.2): fayl kodlash (UTF-8 / Windows-1251), CSV ajratgichi va qo'shtirnoq, summa va sana ko'rinishlari,
//   sarlavha qatorini topish (ruscha va o'zbekcha nomlar), kirish / chiqish qoldig'i, fayldagi hisob raqami, qatorlar (debet / kredit
//   yoki bitta summa ustuni, almashtirish, jami qatorlari), qoldiq tekshiruvi va server so'rovi; F3.3 — tasnif: statiya turi va
//   yo'nalish, holat statistikasi, filtr, tasdiqlanadiganlar, iboralar, qoida va qator so'rovlari. Ma'lumotlar to'qima (STIR, hisob
//   raqamlari 0 bilan — haqiqiy emas).
import test from 'node:test';
import assert from 'node:assert/strict';
import { decodeBytes, splitCsv, parseNum, parseDay, normHead, detectHeader, findBalances, findAccount, buildLines, checkBalance, bankPayload, fmtAcc, BANK_FIELDS,
  unExcel, ownAccount,
  artFits, noteMissing, lineStats, filterLines, confirmable, canMakeRule, normText, splitWords, ruleCond, rulePayload, linePayload, SRC_LABEL } from './fin-bank.js';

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

// ---------- F3.3: tasniflash
const LN = [
  { id: 'a', state: 'done', classSrc: 'match', dir: 'out' },
  { id: 'b', state: 'done', classSrc: 'manual', dir: 'out' },
  { id: 'c', state: 'done', classSrc: 'rule', dir: 'in' },
  { id: 'd', state: 'auto', classSrc: 'rule', dir: 'out' },
  { id: 'e', state: 'auto', classSrc: 'rule', dir: 'out', needsNote: true, note: 'abc' },
  { id: 'f', state: 'auto', classSrc: 'history', dir: 'in', needsNote: true, note: 'Aniqlanmoqda' },
  { id: 'g', state: 'open', dir: 'in' },
];
test('statiya turi qator yo‘nalishiga mosligi (server bilan bir xil)', () => {
  assert.equal(artFits('IN', 'in'), true); assert.equal(artFits('OP', 'in'), true); assert.equal(artFits('EX', 'in'), false);
  assert.equal(artFits('EX', 'out'), true); assert.equal(artFits('IN', 'out'), false);
  assert.equal(artFits('OP', 'any'), true); assert.equal(artFits('IN', 'any'), false); assert.equal(artFits('EX', 'any'), false);
});
test('holat statistikasi, avtomatik ulush, filtr va tasdiqlanadiganlar', () => {
  assert.deepEqual(lineStats(LN), { total: 7, open: 1, auto: 3, done: 3, manual: 1, noteMissing: 1, autoRate: 67 });
  assert.equal(lineStats([]).autoRate, null);
  assert.deepEqual(filterLines(LN, 'auto').map(l => l.id), ['d', 'e', 'f']);
  assert.equal(filterLines(LN, 'all').length, 7); assert.equal(filterLines(LN).length, 7);
  assert.deepEqual(filterLines([{ id: 'x' }], 'open').map(l => l.id), ['x']);
  assert.equal(noteMissing(LN[4]), true); assert.equal(noteMissing(LN[5]), false); assert.equal(noteMissing(LN[3]), false);
  assert.deepEqual(confirmable(LN), ['d', 'f']);
  assert.equal(canMakeRule({ partyStir: '000000101' }), true); assert.equal(canMakeRule({ counterpartyId: 'cp1' }), true);
  assert.equal(canMakeRule({ partyName: 'Sinov' }), false);
  assert.equal(SRC_LABEL.history, 'oldingi qaror');
});
test('iboralar: kichik harf, tutuq belgisi, bo‘shliqlar, takrorsiz', () => {
  assert.equal(normText('  To‘lov   UCHUN '), "to'lov uchun");
  assert.deepEqual(splitWords('Komissiya; KOMISSIYA \n\n hisob  xizmati;;'), ['komissiya', 'hisob xizmati']);
  assert.deepEqual(splitWords(''), []); assert.deepEqual(splitWords(null), []);
  assert.equal(ruleCond({ words: 'a1;b2;c3;d4;e5', partyStir: '000000101' }), '«a1», «b2», «c3», «d4» va yana 1 ta · STIR 000000101');
  assert.equal(ruleCond({ counterpartyId: 'cp1', counterpartyName: 'Sinov MChJ', partyAccount: '00000000000000000101' }),
    'hisob 00000 000 0 00000000 101 · kontragent Sinov MChJ');
});
test('qoida va qator so‘rovlari', () => {
  const r = rulePayload({ name: ' Homiylik ', dir: 'in', words: 'Homiylik\nyordam puli', partyStir: '000 000 101', partyAccount: '', counterpartyId: '',
    articleId: 'IN-06', setCounterpartyId: '', priority: '5000', active: true });
  assert.deepEqual(r, { name: 'Homiylik', dir: 'in', words: 'homiylik;yordam puli', partyStir: '000000101', partyAccount: '', counterpartyId: null,
    articleId: 'IN-06', setCounterpartyId: null, priority: 999, active: true });
  assert.equal(rulePayload({ id: 'br_1', rev: '2', name: 'x', articleId: 'EX-40', priority: 'abc' }).rev, 2);
  assert.equal(rulePayload({ name: 'x', articleId: 'EX-40', priority: 'abc' }).priority, 100);
  assert.equal('id' in rulePayload({ name: 'x' }), false);
  const l = { id: 'bl_1', rev: 3 };
  assert.deepEqual(linePayload(l, { articleId: 'EX-32', counterpartyId: '', link: '', note: '  bir   ikki ' }),
    { id: 'bl_1', rev: 3, articleId: 'EX-32', counterpartyId: null, note: 'bir ikki' });
  assert.deepEqual(linePayload(l, { articleId: '', counterpartyId: 'cp1', link: 'exp:x_1', note: '', makeRule: true }),
    { id: 'bl_1', rev: 3, articleId: null, counterpartyId: 'cp1', note: '', linkSrc: 'exp', linkId: 'x_1', makeRule: true });
  assert.equal('linkSrc' in linePayload(l, { link: 'boshqa:1' }), false);
});

test('F3.5: karta qatori statiyalari (serverdagi app.fin_card_art_ok bilan bir xil)', async () => {
  const { cardArtOk, CARD_ARTS } = await import('./fin-bank.js');
  assert.deepEqual(CARD_ARTS, { out: ['OP-06', 'OP-04', 'EX-40'], in: ['OP-04', 'OP-06'] });
  for (const a of ['OP-06', 'OP-04', 'EX-40']) assert.equal(cardArtOk(a, 'out'), true, a);
  for (const a of ['EX-01', 'EX-41', 'OP-01', 'IN-01', '', null]) assert.equal(cardArtOk(a, 'out'), false, String(a));
  assert.equal(cardArtOk('EX-40', 'in'), false); assert.equal(cardArtOk('OP-06', 'in'), true); assert.equal(cardArtOk('OP-04', 'any'), false);
});

test('F3.5: hisob so\'rovi — turi va karta egasi faqat yangi serverda', async () => {
  const { accountPayload } = await import('./fin-bank.js');
  const base = { name: ' Karta ', account: '22618 000 0 00000000 011', mfo: '0 0 0 1 4', bankName: 'Bank', startDate: '2027-01-01', openingBalance: 0 };
  assert.deepEqual(accountPayload({ ...base, withKind: true, kind: 'card', holder: 'staff:st1' }),
    { name: 'Karta', account: '22618000000000000011', mfo: '00014', bankName: 'Bank', startDate: '2027-01-01', openingBalance: 0, kind: 'card', holder: 'staff:st1' });
  assert.deepEqual(accountPayload({ ...base, withKind: true, kind: 'bank', holder: 'staff:st1' }).holder, null);
  assert.equal('kind' in accountPayload({ ...base, kind: 'card' }), false);
  const e = accountPayload({ ...base, id: 'ba_1', rev: '4', active: false, startDate: '' });
  assert.deepEqual([e.id, e.rev, e.active, e.startDate, e.openingBalance], ['ba_1', 4, false, '2027-01-01', 0]);
  assert.equal(accountPayload({ ...base, openingBalance: null }).openingBalance, null);
});

// ---------- audit 2026-12-15 (A6)
test('A6-F2: «Сумма по дебету / по кредиту», «Summa (debet)», «Оборот Дт» — debet / kredit; ikki summa ustuni yoki «Дт/Кт» bitta ustunda — avtomatik tanlanmaydi', () => {
  const r = [['Дата', '№ док', 'Наименование корреспондента', 'ИНН', 'Сумма по дебету', 'Сумма по кредиту', 'Назначение платежа'],
    ['08.01.2027', '1', 'Sinov MChJ', '000000101', '1 500 000,00', '', 'Ijara'],
    ['09.01.2027', '2', 'Sinov To‘lovchi', '000000303', '', '300 000,00', 'O‘qish to‘lovi']];
  const H = detectHeader(r);
  assert.deepEqual(H.map, { day: 0, docNo: 1, partyName: 2, partyStir: 3, debit: 4, credit: 5, purpose: 6 });
  assert.deepEqual(H.ambiguous, []);
  const P = buildLines(r, H.row, H.map);
  assert.deepEqual(P.lines.map(l => l.dir + ':' + l.amount), ['out:1500000', 'in:300000']);
  assert.deepEqual(P.skipped, []);
  assert.deepEqual(detectHeader([['Sana', 'Summa (debet)', 'Summa (kredit)', 'Maqsad']]).map, { day: 0, debit: 1, credit: 2, purpose: 3 });
  assert.deepEqual(detectHeader([['Дата', 'Оборот Дт', 'Оборот Кт']]).map, { day: 0, debit: 1, credit: 2 });
  const two = detectHeader([['Дата', 'Сумма', 'Сумма НДС', 'Назначение']]);
  assert.deepEqual([two.row, two.map.amount, two.ambiguous], [0, undefined, ['amount']]);
  const dk = detectHeader([['Дата', 'Сумма Дт/Кт', 'Назначение']]);
  assert.deepEqual([dk.row, dk.map.debit, dk.map.credit, dk.map.amount, [...dk.ambiguous].sort()], [0, undefined, undefined, undefined, ['credit', 'debit']]);
  // hisob ustuni — summa emas; 2026-12-15 dan «Счет Дт» + «Счет Кт» — ikki tomonli ko'chirma (to'lovchi / oluvchi hisobi)
  assert.deepEqual(detectHeader([['Дата', 'Счет Дт', 'Счет Кт', 'Сумма']]).map, { day: 0, payerAccount: 1, payeeAccount: 2, amount: 3 });
  assert.deepEqual(detectHeader([['Дата', 'Счет Дт', 'Сумма']]).map, { day: 0, partyAccount: 1, amount: 2 });
});
test('A6-F9: hisob raqami sanaga yopishgan bo‘lsa ham topiladi; aniqlanmasa yoki boshqa hisob bo‘lsa — ogohlantirish', async () => {
  const { accountWarn } = await import('./fin-bank.js');
  assert.equal(findAccount([['Выписка по счету 00208000000000000001 01.01.2027']], 1, '00208000000000000009'), '00208000000000000001');
  assert.equal(findAccount([['Hisob: 00208 000 0 00000000 003, 01.01.2027']], 1, ''), '00208000000000000003');
  assert.equal(findAccount([['0020800000000000000101.01.2027']], 1, ''), '');
  assert.match(accountWarn([['Счет 0020800000000000000101.01.2027']], 1, '00208000000000000001'), /hisob raqamiga o‘xshash/);
  assert.match(accountWarn([['00208000000000000001 / 00208000000000000002']], 1, '00208000000000000009'), /bir nechta hisob/);
  assert.equal(accountWarn([['Выписка по счету 00208000000000000001']], 1, '00208000000000000001'), '');
  assert.equal(accountWarn([['Выписка за январь']], 1, '00208000000000000001'), '');
});
test('A6-F10: summa — nuqtali minglik, oxiridagi minus, «1,234» (ikki ma’noli — belgilanadi); manfiy debet — kirim, manfiy kredit — chiqim', async () => {
  const { numAmbiguous } = await import('./fin-bank.js');
  assert.equal(parseNum('1.234.567'), 1234567);
  assert.equal(parseNum('1.234.567,5'), 1234567.5);
  assert.equal(parseNum('5 000-'), -5000);
  assert.equal(parseNum('1,234'), 1234);
  assert.equal(parseNum('1.234'), 1234);
  assert.equal(parseNum('1,5'), 1.5);
  assert.equal(parseNum('12.50'), 12.5);
  assert.equal(numAmbiguous('1,234'), true); assert.equal(numAmbiguous('1.234'), true); assert.equal(numAmbiguous('1234,567'), true);
  assert.equal(numAmbiguous('1 234,00'), false); assert.equal(numAmbiguous('1,234,567.89'), false); assert.equal(numAmbiguous(1234), false);
  const r = [['Дата', 'Дебет', 'Кредит', 'Назначение'], ['01.02.2027', '-5 000,00', '', 'Storno'], ['02.02.2027', '', '-700', 'Qaytarish'],
    ['03.02.2027', '1,234', '', 'Ikki ma’noli'], ['04.02.2027', '1.234.567', '', 'Nuqtali minglik']];
  const P = buildLines(r, 0, detectHeader(r).map);
  assert.deepEqual(P.lines.map(l => l.dir + ':' + l.amount + (l.storno ? ':storno' : '') + (l.amb ? ':amb=' + l.amb : '')),
    ['in:5000:storno', 'out:700:storno', 'out:1234:amb=1,234', 'out:1234567']);
  assert.deepEqual(P.skipped, []);
});
test('A6-F1/F5/F11: «baribir» belgilari faqat ongli; tasdiqlash — qator va versiya; yozuv tanlansa statiya — yozuvniki', async () => {
  const { confirmPayload, linkArticle } = await import('./fin-bank.js');
  const L = [{ day: '2027-01-08', dir: 'in', amount: 1, docNo: '', partyName: '', partyStir: '', partyAccount: '', partyMfo: '', purpose: '' }];
  const p = bankPayload({ accountId: 'ba_1', lines: L, sameFile: true, confirmDup: true });
  assert.deepEqual([p.sameFile, p.confirmDup], [true, true]);
  const q = bankPayload({ accountId: 'ba_1', lines: L, sameFile: false });
  assert.deepEqual(['sameFile' in q, 'confirmDup' in q], [false, false]);
  assert.deepEqual(confirmPayload([{ id: 'a', rev: 3, state: 'auto' }, { id: 'b', rev: '0' }]), { items: [{ id: 'a', rev: 3 }, { id: 'b', rev: 0 }] });
  assert.equal(linkArticle({ src: 'ko2', articleId: 'OP-02' }, false), 'OP-02');
  assert.equal(linkArticle({ src: 'exp', articleId: null }, false), '');
  assert.equal(linkArticle({ src: 'exp', articleId: 'EX-20' }, true), 'OP-06');
});

// ---------------------------------------------------------------- Sinov 2026-12-15: ikki tomonli bank-mijoz eksporti (to'qima ma'lumot)
//   Har katak Excel matn o'ramida («="…"»), to'lovchi (Дт) va oluvchi (Кт) ustunlari, bitta «Сумма», hujjat № — «Номер».
const OWN = '00208000000000000001';
const W = a => a.map(x => '"=""' + x + '"""').join(';');
const TWO_ROWS = [
  ['Дата', 'Номер', 'МФО ДТ', 'Счет ДТ', 'Отправитель', 'ИНН ДТ', 'МФО КТ', 'Счет КТ', 'Получатель', 'ИНН КТ', 'Сумма', 'Назначение платежа', 'Тип'],
  ['02.01.2027', '101', '00001', '00000000000000000101', 'Sinov Ota-ona', '000000101', '00002', OWN, 'Sinov Maktab', '000000001', '1500000.00', "O'quv to'lovi", '06'],
  ['03.01.2027', '102', '00002', OWN, 'Sinov Maktab', '000000001', '00003', '00000000000000000202', 'Sinov Ijara', '000000202', '12000000.00', 'Ijara', '01'],
  ['03.01.2027', '103', '00002', OWN, 'Sinov Maktab', '000000001', '00002', '00000000000000000303', 'Sinov Bank', '000000303', '12000.00', 'Komissiya', '03'],
  ['02.01.2027', '101', '00001', '00000000000000000101', 'Sinov Ota-ona', '000000101', '00002', OWN, 'Sinov Maktab', '000000001', '1500000.00', "O'quv to'lovi", '06'],
];
const OTHER = ['04.01.2027', '104', '00004', '00000000000000000404', 'Begona', '000000404', '00005', '00000000000000000505', 'Begona 2', '000000505', '500.00', 'Begona', '01'];
const TWO = [...TWO_ROWS, OTHER].map(W).join('\r\n');

test('Excel matn o‘rami: «="…"» olib tashlanadi, boshqa katak o‘zgarmaydi', () => {
  assert.equal(unExcel('="01.12.2026"'), '01.12.2026');
  assert.equal(unExcel('="a""b"'), 'a"b');
  assert.equal(unExcel('=""'), '');
  assert.equal(unExcel('abc'), 'abc');
  assert.equal(unExcel('=SUM(A1)'), '=SUM(A1)');
  const rows = splitCsv(TWO);
  assert.equal(rows.length, 6);
  assert.equal(rows[1][0], '02.01.2027');
  assert.equal(rows[1][3], '00000000000000000101');
  assert.equal(rows[1][11], "O'quv to'lovi");
});

test('ikki tomonli ko‘chirma: sarlavha — to‘lovchi / oluvchi ustunlari, «Номер» — hujjat №', () => {
  const H = detectHeader(splitCsv(TWO));
  assert.equal(H.row, 0);
  assert.deepEqual(H.map, { day: 0, docNo: 1, payerMfo: 2, payerAccount: 3, payerName: 4, payerStir: 5, payeeMfo: 6, payeeAccount: 7,
    payeeName: 8, payeeStir: 9, amount: 10, purpose: 11 });
  assert.deepEqual(H.ambiguous, []);
  assert.ok(BANK_FIELDS.some(f => f.k === 'payeeAccount'));
});

test('ikki tomonli ko‘chirma: yo‘nalish va tomon — o‘z hisob raqamimiz turgan tomondan; fayl ichidagi takror — twin', () => {
  const rows = splitCsv(TWO), H = detectHeader(rows);
  const { lines, skipped } = buildLines(rows, H.row, H.map, { account: OWN });
  assert.equal(lines.length, 4);
  assert.deepEqual(skipped, [{ row: 6, why: 'shu hisob raqami qatorda yo‘q' }]);
  const [inn, rent, fee, twin] = lines;
  assert.equal(inn.dir, 'in'); assert.equal(inn.amount, 1500000); assert.equal(inn.docNo, '101');
  assert.equal(inn.partyName, 'Sinov Ota-ona'); assert.equal(inn.partyStir, '000000101');
  assert.equal(inn.partyAccount, '00000000000000000101'); assert.equal(inn.partyMfo, '00001');
  assert.equal(rent.dir, 'out'); assert.equal(rent.partyName, 'Sinov Ijara'); assert.equal(rent.partyStir, '000000202');
  assert.equal(fee.dir, 'out'); assert.equal(fee.amount, 12000); assert.equal(fee.purpose, 'Komissiya');
  assert.equal(inn.twin, undefined); assert.equal(rent.twin, undefined);
  assert.equal(twin.twin, inn.row);
  const b = checkBalance(lines.filter(l => !l.twin), null, null);
  assert.equal(b.inSum, 1500000); assert.equal(b.outSum, 12012000);
  assert.equal(buildLines(rows, H.row, H.map, { account: OWN, swap: true }).lines[0].dir, 'out');   // almashtirish ham ishlaydi
  // oddiy (bir tomonli) ko'chirmada ham aynan bir xil qator belgilanadi
  const r = [['Дата', 'Дебет', 'Кредит', 'Назначение'], ['08.01.2027', '', '100', 'A'], ['08.01.2027', '', '100', 'A'], ['08.01.2027', '', '100', 'B']];
  assert.deepEqual(buildLines(r, 0, detectHeader(r).map).lines.map(l => l.twin || 0), [0, 2, 0]);
});

test('ikki tomonli ko‘chirma: hisob tanlanmasa — har qatordagi yagona hisob; aniqlanmasa qatorlar o‘tkazib yuboriladi', () => {
  const rows = splitCsv(TWO_ROWS.map(W).join('\n')), H = detectHeader(rows);
  assert.equal(ownAccount(rows, H.row, H.map), OWN);
  assert.equal(buildLines(rows, H.row, H.map).lines.length, 4);
  const all = splitCsv(TWO), H2 = detectHeader(all);
  assert.equal(ownAccount(all, H2.row, H2.map), '');
  const P = buildLines(all, H2.row, H2.map);
  assert.equal(P.lines.length, 0);
  assert.ok(P.skipped.every(x => x.why === 'hisob raqami aniqlanmadi'));
  assert.equal(buildLines(all, H2.row, H2.map, { account: '00208000000000000999' }).lines.length, 0);   // boshqa hisob
});

test('ikki tomonli ko‘chirma: manfiy summa — teskari yo‘nalish (storno)', () => {
  const r = TWO_ROWS[2].slice(); r[10] = '-12000000.00';
  const rows = splitCsv([TWO_ROWS[0], r].map(W).join('\n')), H = detectHeader(rows);
  const [l] = buildLines(rows, H.row, H.map, { account: OWN }).lines;
  assert.equal(l.dir, 'in'); assert.equal(l.amount, 12000000); assert.equal(l.storno, true);
});

test('bitta «Получатель» ustuni (oluvchi hisobi yo‘q) — oddiy tomon nomi bo‘lib qoladi', () => {
  const H = detectHeader(splitCsv('Дата;Получатель;Счет;Сумма\n08.01.2027;Sinov;00000000000000000101;100'));
  assert.equal(H.map.partyName, 1); assert.equal(H.map.partyAccount, 2); assert.equal(H.map.payeeName, undefined);
});

// ---------------------------------------------------------------- qayta audit 2026-12-17 (C4): R1b-2, R1b-3, R5-4, R5-5 (to'qima ma'lumot)
const OWN2 = '20208000900000000001', PA = '20208000900000000101', PB = '20208000900000000202';
test('R1b-3: summa oldidagi «+» ishorasi — son (oldin null: kirim «summa yo‘q» bo‘lib tushardi)', async () => {
  const { numAmbiguous } = await import('./fin-bank.js');
  assert.equal(parseNum('+1 500 000,00'), 1500000);
  assert.equal(parseNum('+5'), 5);
  assert.equal(parseNum('+12 500 so‘m'), 12500);
  assert.equal(parseNum('+-5'), null);
  assert.equal(numAmbiguous('+1,234'), true);
  assert.equal(numAmbiguous('+1 234,00'), false);
  const r = [['Дата', 'Сумма', 'Назначение'], ['02.01.2027', '+1 500 000,00', 'Kirim'], ['03.01.2027', '-12 000 000,00', 'Chiqim']];
  assert.deepEqual(buildLines(r, 0, detectHeader(r).map).lines.map(l => l.dir + ':' + l.amount), ['in:1500000', 'out:12000000']);
});
test('R1b-2: ikki tomonli ko‘chirma lotincha «Dt / Kt» (va «debet / kredit») sarlavhalari bilan — to‘lovchi / oluvchi ustunlari', () => {
  const rows = [['Sana', 'Raqam', 'Hisob raqami Dt', 'Nomi Dt', 'Hisob raqami Kt', 'Nomi Kt', 'Summa', "To'lov maqsadi"],
    ['02.01.2027', '101', PA, 'Sinov Ota-ona', OWN2, 'Sinov Maktab', '1500000.00', "O'quv to'lovi"],
    ['03.01.2027', '102', OWN2, 'Sinov Maktab', PB, 'Sinov Ijara', '12000000.00', 'Ijara']];
  const H = detectHeader(rows);
  assert.deepEqual(H.map, { day: 0, docNo: 1, payerAccount: 2, payerName: 3, payeeAccount: 4, payeeName: 5, amount: 6, purpose: 7 });
  const P = buildLines(rows, H.row, H.map, { account: OWN2 });
  assert.deepEqual(P.lines.map(l => l.dir + ':' + l.amount + ':' + l.partyName + ':' + l.partyAccount),
    ['in:1500000:Sinov Ota-ona:' + PA, 'out:12000000:Sinov Ijara:' + PB]);
  assert.deepEqual(detectHeader([['Sana', 'Hisob debet', 'Hisob kredit', 'Summa']]).map, { day: 0, payerAccount: 1, payeeAccount: 2, amount: 3 });
  // «Summa (debet) / (kredit)» — hali ham summa ustunlari (tomon emas)
  assert.deepEqual(detectHeader([['Sana', 'Summa (debet)', 'Summa (kredit)', 'Maqsad']]).map, { day: 0, debit: 1, credit: 2, purpose: 3 });
});
test('R1b-2: bitta ishorasiz summa ustuni, tomon ustunlari yo‘q — yo‘nalish taxmin qilinmaydi (hammasi kirim emas); foydalanuvchi tanlasa — o‘sha', async () => {
  const { unsignedAmount } = await import('./fin-bank.js');
  const r = [['Sana', 'Kontragent', 'Summa', 'Maqsad'], ['02.01.2027', 'Sinov Ota-ona', '1500000.00', "O'quv to'lovi"], ['03.01.2027', 'Sinov Ijara', '12000000.00', 'Ijara']];
  const H = detectHeader(r);
  assert.equal(unsignedAmount(r, H.row, H.map), true);
  const P = buildLines(r, H.row, H.map, { account: OWN2 });
  assert.deepEqual(P.lines, []);
  assert.deepEqual(P.skipped.map(s => s.row + ':' + s.why), ['2:yo‘nalish aniqlanmadi', '3:yo‘nalish aniqlanmadi']);
  assert.deepEqual(buildLines(r, H.row, H.map, { account: OWN2, unsigned: 'in' }).lines.map(l => l.dir), ['in', 'in']);
  assert.deepEqual(buildLines(r, H.row, H.map, { account: OWN2, unsigned: 'out' }).lines.map(l => l.dir), ['out', 'out']);
  // ishorali ustun (manfiy yoki «+» bor) — avvalgidek: minus — chiqim
  const s = [['Sana', 'Summa'], ['02.01.2027', '1 000'], ['03.01.2027', '-2 000']];
  assert.equal(unsignedAmount(s, 0, detectHeader(s).map), false);
  assert.deepEqual(buildLines(s, 0, detectHeader(s).map).lines.map(l => l.dir + ':' + l.amount), ['in:1000', 'out:2000']);
  // debet / kredit yoki ikki tomonli — bu qoida qo'llanmaydi
  const dc = [['Дата', 'Дебет', 'Кредит'], ['01.02.2027', '', '5']];
  assert.equal(unsignedAmount(dc, 0, detectHeader(dc).map), false);
  // ikki qatorli (birlashgan) sarlavha: tomon ustunlari tanilmadi — qatorlar kirim deb o'qilmaydi
  const two = [['Дата', 'Номер', 'Плательщик', '', '', 'Получатель', '', '', 'Сумма', 'Назначение платежа'],
    ['', '', 'Счет', 'ИНН', 'Наименование', 'Счет', 'ИНН', 'Наименование', '', ''],
    ['02.01.2027', '101', PA, '000000101', 'Sinov Ota-ona', OWN2, '000000001', 'Sinov Maktab', '1500000.00', "O'quv to'lovi"],
    ['03.01.2027', '102', OWN2, '000000001', 'Sinov Maktab', PB, '000000202', 'Sinov Ijara', '12000000.00', 'Ijara']];
  const H2 = detectHeader(two), P2 = buildLines(two, H2.row, H2.map, { account: OWN2 });
  assert.equal(P2.lines.filter(l => l.dir === 'in').length, 0);
  assert.equal(P2.skipped.filter(s => s.why === 'yo‘nalish aniqlanmadi').length, 2);
});
test('R1b-2: tomon hisob raqami — tanlangan hisobning o‘zi (ustunlar xato tanilgan) — qator belgilanadi', () => {
  const r = [['Sana', 'Hisob raqami', 'Debet', 'Kredit', 'Maqsad'], ['02.01.2027', OWN2, '', '100', 'A'], ['03.01.2027', PA, '200', '', 'B']];
  const L = buildLines(r, 0, detectHeader(r).map, { account: OWN2 }).lines;
  assert.deepEqual(L.map(l => !!l.selfParty), [true, false]);
  assert.equal(buildLines(r, 0, detectHeader(r).map).lines.some(l => l.selfParty), false);   // hisob tanlanmagan — belgi yo'q
});
test('R5-4 / R5-5: qator so‘rovida qaytarish yozuvi (refund); bank hisobi qatoriga OP-06 / OP-07 tanlanmaydi, karta qatoriga — OP-06', async () => {
  const { lineArtOk, ACC_ARTS } = await import('./fin-bank.js');
  assert.deepEqual(linePayload({ id: 'bl_1', rev: 1 }, { articleId: 'OP-15', link: 'refund:rf_1' }),
    { id: 'bl_1', rev: 1, articleId: 'OP-15', counterpartyId: null, note: '', linkSrc: 'refund', linkId: 'rf_1' });
  assert.deepEqual(ACC_ARTS, ['OP-06', 'OP-07']);
  assert.equal(lineArtOk({ id: 'OP-06', kind: 'OP' }, 'out', false), false);
  assert.equal(lineArtOk({ id: 'OP-07', kind: 'OP' }, 'in', false), false);
  assert.equal(lineArtOk({ id: 'OP-17', kind: 'OP' }, 'out', false), true);
  assert.equal(lineArtOk({ id: 'EX-10', kind: 'EX' }, 'out', false), true);
  assert.equal(lineArtOk({ id: 'EX-10', kind: 'EX' }, 'in', false), false);
  assert.equal(lineArtOk({ id: 'OP-06', kind: 'OP' }, 'out', true), true);
  assert.equal(lineArtOk({ id: 'EX-10', kind: 'EX' }, 'out', true), false);
});
