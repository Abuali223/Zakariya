// fin-regime.js sinovi (faqat sof qism):  node --test assets/js/fin-regime.test.mjs
//   F6.5: ro'yxat bandlari matni, xulosa qatori, rozilik formasi tekshiruvi, tarix qatori. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { regimeItem, regimeHeadline, regimeConsentCheck, regimeHist, REGIME_ITEM } from './fin-regime.js';

test('bandlar matni', () => {
  assert.equal(Object.keys(REGIME_ITEM).length, 3);
  assert.equal(regimeItem({ code: 'clean3', ok: true, n: 4, months: ['2027-04', '2027-03', '2027-02'] }), 'Bajarildi: 2027-04, 2027-03, 2027-02');
  assert.match(regimeItem({ code: 'clean3', ok: false, n: 1, months: ['2027-04'] }), /^1 \/ 3 toza oy \(2027-04\)/);
  assert.equal(regimeItem({ code: 'signs', checked: false }), '3 toza oy bo‘lgach tekshiriladi');
  assert.equal(regimeItem({ code: 'signs', checked: true, ok: false, n: 2, ko4Mode: 'paper' }), '2 ta kun varag‘i to‘liq imzolanmagan (qog‘ozdagi ikki imzo)');
  assert.equal(regimeItem({ code: 'signs', checked: true, ok: true, n: 0, ko4Mode: 'eri' }), 'Bajarildi (ikki ERI imzosi)');
  assert.equal(regimeItem({ code: 'consent', ok: false }), 'Hujjat sanasi, raqami va kim imzolagani kiritilmagan');
});

test('xulosa qatori', () => {
  assert.equal(regimeHeadline({ mode: 'A', missing: ['signs', 'consent'] }), 'A rejim: B ga o‘tish uchun 2 ta band qoldi');
  assert.equal(regimeHeadline({ mode: 'A', missing: [] }), 'A rejim: ro‘yxat bajarildi, Direktor B ga o‘tkazishi mumkin');
  assert.equal(regimeHeadline({ mode: 'B', broken: false }), 'B rejim: hamma shart bajarilgan');
  assert.match(regimeHeadline({ mode: 'B', broken: true }), /shart endi bajarilmayapti/);
});

test('rozilik formasi va tarix', () => {
  assert.deepEqual(regimeConsentCheck({ consentOn: '2027-05-10', consentDoc: ' Ariza 12 ', consentBy: 'Sinov Buxgalter' }, '2027-05-20'),
    { consentOn: '2027-05-10', consentDoc: 'Ariza 12', consentBy: 'Sinov Buxgalter', note: '' });
  assert.ok(regimeConsentCheck({ consentOn: '2027-06-01', consentDoc: 'Ariza', consentBy: 'Sinov' }, '2027-05-20').err);
  assert.ok(regimeConsentCheck({ consentOn: '2027-05-10', consentDoc: 'A', consentBy: 'Sinov' }, '2027-05-20').err);
  assert.equal(regimeHist({ at: '2027-05-20T05:00:00Z', byName: 'Sinov Direktor', changes: { mode: ['A', 'B'], modeNote: ['', '3 oy toza'] } }),
    '20.05.2027 Sinov Direktor: rejim A → B; sabab: 3 oy toza');
  assert.equal(regimeHist({ at: '2027-05-21', byName: 'Sinov Direktor', changes: { consentOn: ['2027-05-10', null] } }), '21.05.2027 Sinov Direktor: rozilik olib tashlandi');
});
