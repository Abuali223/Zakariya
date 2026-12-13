// fin-recon.js sof funksiyalari sinovi (F3.6). Ishga tushirish: node --test assets/js/*.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { detectRcHeader, stateOf, normTrans, buildRcRows, rcPeriod, rcPayload, noteOk, monthRange, dayTotals, ISSUE_LABEL, STATUS_LABEL } from './fin-recon.js';

test('detectRcHeader: Click (ruscha) va Uzum (o‘zbekcha) sarlavhalari; Merchant Trans ID va telefon tashlab ketiladi', () => {
  const click = [['Отчет по платежам'], [''], ['Click ID', 'Merchant Trans ID', 'Дата оплаты', 'Сумма', 'Комиссия', 'Телефон', 'Статус'], ['0123', 'inv1', '05.01.2027 10:00', '100 000', '1000', '0901234567', 'Успешно']];
  assert.deepEqual(detectRcHeader(click), { row: 2, map: { transId: 0, day: 2, amount: 3, state: 6 }, score: 4 });
  const uzum = [['Tranzaksiya ID', 'Sana', "To'lov summasi", 'Holati'], ['U1', '2027-01-06', 300000, 'Muvaffaqiyatli']];
  assert.equal(detectRcHeader(uzum).row, 0);
  assert.deepEqual(detectRcHeader(uzum).map, { transId: 0, day: 1, amount: 2, state: 3 });
  assert.equal(detectRcHeader([['Sana', 'Summa']]).row, -1);
});

test('stateOf: muvaffaqiyatli, bekor qilingan, kutilayotgan; holat ustuni yo‘q — muvaffaqiyatli', () => {
  assert.equal(stateOf(null), 'ok');
  for (const s of ['Успешно', 'Оплачен', 'SUCCESS', 'paid', 'Muvaffaqiyatli', "To‘langan"]) assert.equal(stateOf(s), 'ok', s);
  for (const s of ['Отменен', 'Отменён', 'Возврат', 'Reversed', 'cancelled', 'Bekor qilingan', 'Qaytarilgan']) assert.equal(stateOf(s), 'cancel', s);
  for (const s of ['В обработке', 'Ошибка', 'pending', 'failed', '', 'Отклонен']) assert.equal(stateOf(s), 'skip', s);
});

test('normTrans: bo‘shliq olib tashlanadi, Excel butun soni, noto‘g‘ri belgilar — bo‘sh', () => {
  assert.equal(normTrans(' 0123 456 '), '0123456');
  assert.equal(normTrans(1234567890), '1234567890');
  assert.equal(normTrans('1234567890.0'), '1234567890');
  assert.equal(normTrans(12.5), '');
  assert.equal(normTrans('ab/cd'), '');
  assert.equal(normTrans(''), '');
});

test('buildRcRows: qatorlar, o‘tkazib yuborilganlar, bir raqamli to‘lov va bekor qilish birlashadi, manfiy summa — bekor', () => {
  const rows = [['ID', 'Дата', 'Сумма', 'Статус'],
    ['01', '05.01.2027', '100 000,00', 'Успешно'],
    ['02', '05.01.2027', '50000', 'В обработке'],
    ['03', 'xato', '1', 'Успешно'],
    ['04', '06.01.2027', '70000', 'Успешно'],
    ['04', '07.01.2027', '-70000', 'Возврат'],
    ['', '', '', ''],
    ['Итого', '', '220000', '']];
  const P = buildRcRows(rows, 0, { transId: 0, day: 1, amount: 2, state: 3 });
  assert.deepEqual(P.rows, [{ transId: '01', day: '2027-01-05', amount: 100000, state: 'ok' }, { transId: '04', day: '2027-01-06', amount: 70000, state: 'cancel' }]);
  assert.equal(P.merged, 1);
  assert.deepEqual(P.skipped.map(s => s.n), [3, 4, 8]);
  const N = buildRcRows([['ID', 'Sana', 'Summa'], ['9', '2027-01-08', -5000]], 0, { transId: 0, day: 1, amount: 2 });
  assert.equal(N.rows[0].state, 'cancel');
});

test('rcPeriod, rcPayload, noteOk, monthRange', () => {
  assert.deepEqual(rcPeriod([{ day: '2027-01-07' }, { day: '2027-01-05' }]), { from: '2027-01-05', to: '2027-01-07' });
  assert.deepEqual(rcPeriod([]), { from: '', to: '' });
  const p = rcPayload({ channel: 'click', fileName: 'a.csv', fileHash: 'f'.repeat(64), periodFrom: '2027-01-05', periodTo: '', rows: [{ transId: '1', day: '2027-01-05', amount: 5, state: 'ok', extra: 1 }], dryRun: 1 });
  assert.deepEqual(p, { channel: 'click', fileName: 'a.csv', fileHash: 'f'.repeat(64), periodFrom: '2027-01-05', periodTo: null, rows: [{ transId: '1', day: '2027-01-05', amount: 5, state: 'ok' }], dryRun: true });
  assert.equal(noteOk(''), true); assert.equal(noteOk('  abc  '), false); assert.equal(noteOk('Kabinet kechikdi'), true); assert.equal(noteOk('x'.repeat(501)), false);
  assert.deepEqual(monthRange('2027-01', '2027-01-20'), { from: '2027-01-01', to: '2027-01-20' });
  assert.deepEqual(monthRange('2026-12', '2027-01-20'), { from: '2026-12-01', to: '2026-12-31' });
  assert.deepEqual(monthRange('2027-02', '2027-03-01'), { from: '2027-02-01', to: '2027-02-28' });
  assert.equal(monthRange('2027-02', '2027-01-20'), null);
  assert.equal(monthRange('2027-1', '2027-01-20'), null);
});

test('dayTotals va yorliqlar: bugungi kun «ma’lumot yo‘q» deb sanalmaydi', () => {
  const T = dayTotals([{ day: '2027-01-05', status: 'ok', sys: 10, cab: 10, covered: true }, { day: '2027-01-06', status: 'diff', sys: 5, cab: 0, covered: true },
    { day: '2027-01-07', status: 'nodata', sys: 3, cab: 0, covered: false }, { day: '2027-01-08', status: 'nodata', sys: 1, cab: 0, covered: false }], '2027-01-08');
  assert.deepEqual(T, { ok: 1, diff: 1, explained: 0, nodata: 1, sys: 19, cab: 10 });
  assert.ok(ISSUE_LABEL.missing_sys && ISSUE_LABEL.manual && STATUS_LABEL.explained);
});
