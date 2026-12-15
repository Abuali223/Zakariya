// fin-esf.js sinovi (faqat sof qism):  node --test assets/js/fin-esf.test.mjs
//   F6.4: ESF holati matni, yetishmayotgan maydonlar, oy xulosasi, ESF maydonlari CSV, raqam va sana tekshiruvi. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { esfStatus, esfMissing, esfSummary, esfCsv, esfNoCheck, ESF_MISS } from './fin-esf.js';

test('holat va yetishmayotgan maydonlar', () => {
  assert.equal(esfStatus(null), 'ESF so‘ralmagan');
  assert.equal(esfStatus({ status: 'requested', requestedOn: '2027-03-10', note: 'Xat' }), 'ESF so‘ralgan 10.03.2027 (Xat)');
  assert.equal(esfStatus({ status: 'issued', esfNo: 'ESF-1', esfDate: '2027-02-28', amount: 800000 }), 'ESF № ESF-1, 28.02.2027, 800 000 so‘m');
  assert.match(esfStatus({ status: 'issued', esfNo: '1', esfDate: '2027-02-28', amount: 1, changed: true }), /hisob o‘zgargan/);
  assert.equal(esfStatus({ status: 'canceled', cancelReason: 'Summa o‘zgardi' }), 'ESF bekor qilingan: Summa o‘zgardi');
  assert.equal(esfMissing([]), '');
  assert.equal(esfMissing(['ikpu', 'unit']), 'Yetishmaydi: IKPU (MXIK) kodi, o‘lchov birligi kodi');
  assert.equal(Object.keys(ESF_MISS).length, 8);
});

test('oy xulosasi', () => {
  assert.equal(esfSummary({ summary: { orgs: 0 } }), 'Bu oyda tashkilot to‘lovi yo‘q');
  assert.equal(esfSummary({ summary: { orgs: 2, noAct: 1, requested: 1, changed: 0 } }), '2 ta tashkilot; 1 tasiga dalolatnoma berilmagan; 1 ta ESF so‘rovi kutmoqda');
  assert.equal(esfSummary({ summary: { orgs: 1, noAct: 0 } }), '1 ta tashkilot; dalolatnomalar berilgan');
});

test('CSV va tekshiruv', () => {
  const csv = esfCsv({ seller: { name: 'Sinov maktabi', stir: '000000999', account: '1', mfo: '2' }, buyer: { name: 'Sinov; MChJ', stir: '000000201', contractNo: '12/27', contractDate: '2027-01-05' },
    items: [{ no: 1, name: 'Ta’lim xizmati', ikpu: '10901001001000000', unit: '1', qty: 1, price: 500000, vat: 'QQSsiz', amount: 500000 }], total: 500000 }).split('\n');
  assert.equal(csv[1], 'Xaridor;"Sinov; MChJ";STIR;000000201;Hisob;;MFO;');
  assert.equal(csv[5], '1;Ta’lim xizmati;10901001001000000;1;1;500000;QQSsiz;500000');
  assert.equal(csv[6], ';Jami;;;;;;500000');
  assert.deepEqual(esfNoCheck(' ESF-1 ', '2027-02-28', '2027-02-01', '2027-03-20'), { esfNo: 'ESF-1', esfDate: '2027-02-28' });
  assert.ok(esfNoCheck('№ 1', '2027-02-28', '2027-02-01').err);
  assert.ok(esfNoCheck('1', '2027-01-31', '2027-02-01').err);
  assert.ok(esfNoCheck('1', '2027-03-21', '2027-02-01', '2027-03-20').err);
});

test('CSV: formula injeksiyasi neytrallanadi (audit 2026-12-15, A10-F5) — matn katagi ' + "'" + ' bilan, son o‘zgarmaydi', () => {
  const csv = esfCsv({ seller: { name: '=HYPERLINK("http://example.org","Sinov")', stir: '+998', account: '-1+2', mfo: '@SUM(A1)' },
    buyer: { name: '\tSinov MChJ', stir: '\r=1', contractNo: 'Sinov-1', contractDate: '' },
    items: [{ no: 1, name: '-Sinov xizmat', ikpu: '10901001001000000', unit: '1', qty: 1, price: -5000, vat: 'QQSsiz', amount: -5000 }], total: -5000 }).split('\n');
  assert.equal(csv[0], `Sotuvchi;"'=HYPERLINK(""http://example.org"",""Sinov"")";STIR;'+998;Hisob;'-1+2;MFO;'@SUM(A1)`);
  assert.equal(csv[1].split(';')[1], "'\tSinov MChJ");
  assert.equal(csv[1].split(';')[3], `"'\r=1"`, 'CR bilan boshlangan — neytrallangan va qo‘shtirnoqda');
  assert.equal(csv[2], 'Shartnoma;Sinov-1;Sana;', 'o‘rtadagi «-» — tegilmaydi');
  assert.equal(csv[5], "1;'-Sinov xizmat;10901001001000000;1;1;-5000;QQSsiz;-5000", 'manfiy SON — son bo‘lib qoladi, matn — neytrallangan');
  assert.equal(csv[6], ';Jami;;;;;;-5000');
});
