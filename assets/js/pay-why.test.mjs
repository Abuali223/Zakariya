// pay-why.test.mjs — «Biriktirilmagan to'lovlar»dagi «Sabab» ustuni va «Biriktirish» oynasidagi telefon takliflari yordamchilari:
//   admin.html PAY-WHY bloki (sof funksiyalar) fayldan o'qib sinaladi. Server bilan moslik ham tekshiriladi: payments/index.cjs
//   yozadigan har bir sabab kodi (raw.why) va holat (raw.via) uchun aniq matn bor, telefon kaliti normPhone bilan bir xil.
//   node --test assets/js/pay-why.test.mjs
//   Ma'lumotlar to'qima (telefonlar +998 00 …).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const SRV = readFileSync(new URL('../../payments/index.cjs', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// PAY-WHY:BEGIN'), b = ADM.indexOf('// PAY-WHY:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const P = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(block + '\n;this.__p = { payWhy, phoneKey, phoneCands, histCands };', ctx);
  // vm kontekstidagi massiv boshqa «olam» prototipida — deepEqual uchun shu olamga ko'chiramiz
  const own = f => (...a) => Array.from(f(...a));
  return { payWhy: ctx.__p.payWhy, phoneKey: ctx.__p.phoneKey, phoneCands: own(ctx.__p.phoneCands), histCands: own(ctx.__p.histCands) };
})();
const why = (via, w, cands, extra) => P.payWhy({ status: 'unmatched', raw: Object.assign({ mode: 'freeform', via }, w === undefined ? {} : { why: w }, cands === undefined ? {} : { cands }, extra || {}) });

test('blok bitta va yordamchilar bor', () => {
  assert.ok(block.length > 0, 'PAY-WHY bloki topilmadi');
  assert.equal((ADM.match(/PAY-WHY:BEGIN/g) || []).length, 1);
  for (const f of ['payWhy', 'phoneKey', 'phoneCands', 'histCands']) {
    assert.equal((ADM.match(new RegExp('function ' + f + '\\(', 'g')) || []).length, 1, f + ' bitta (blok ichida)');
  }
});

test('payWhy — har bir sabab uchun qisqa matn va batafsil izoh', () => {
  const cases = [
    [why('nophone', 'nophone', 0), 'Telefon yozilmagan'],
    [why('notfound', 'phone', 0), 'Telefon kartalarda yo‘q'],
    [why('ambiguous', 'noname', 1), 'Ism yozilmagan'],
    [why('ambiguous', 'name', 1), 'Ism mos emas'],
    [why('ambiguous', 'other', 1), 'Ism boshqa o‘quvchiga mos'],
    [why('ambiguous', 'siblings', 3), 'Telefon 3 ta o‘quvchida'],
    [why('code_conflict'), 'Kod / ID boshqa o‘quvchiniki'],
    [why('error', 'error', 0), 'Server xatosi'],
  ];
  for (const [r, t] of cases) { assert.equal(r.t, t); assert.ok(r.h.length > 20, t + ': izoh bor'); }
  // eski qatorlar (sabab kodi yozilmagan): holat bo'yicha umumiy matn
  assert.equal(why('notfound').t, 'Telefon kartalarda yo‘q');
  assert.equal(why('nophone').t, 'Telefon yozilmagan');
  assert.equal(why('ambiguous').t, 'Aniqlab bo‘lmadi');
  assert.equal(why('ambiguous', 'boshqa-kod', 1).t, 'Aniqlab bo‘lmadi');
});

test('payWhy — nomzodlar soni matnda', () => {
  assert.equal(why('ambiguous', 'siblings', 2).t, 'Telefon 2 ta o‘quvchida');
  assert.equal(why('ambiguous', 'siblings', '4').t, 'Telefon 4 ta o‘quvchida');
  assert.equal(why('ambiguous', 'siblings', 1).t, 'Aka-uka — aniqlanmadi');
  assert.equal(why('ambiguous', 'siblings').t, 'Aka-uka — aniqlanmadi');
  assert.equal(why('ambiguous', 'siblings', -2).t, 'Aka-uka — aniqlanmadi');
  assert.equal(why('ambiguous', 'siblings', 2.7).t, 'Telefon 2 ta o‘quvchida');
  assert.match(why('ambiguous', 'noname', 2).h, /^Telefon 2 ta o‘quvchiga mos/);
  assert.match(why('ambiguous', 'noname', 1).h, /^Telefon o‘quvchiga mos/);
  assert.match(why('ambiguous', 'noname', 0).h, /^Telefon o‘quvchiga mos/);
});

test('payWhy — faktura bo‘yicha (precise) to‘lov, noma’lum va bo‘sh qator', () => {
  assert.equal(P.payWhy({ status: 'unmatched', raw: { mode: 'precise' } }).t, 'Faktura topilmadi');
  assert.equal(P.payWhy({ status: 'unmatched', raw: { mode: 'precise', via: 'notfound' } }).t, 'Faktura topilmadi');
  for (const p of [{}, { raw: null }, { raw: {} }, { raw: { via: 'code' } }, { raw: { via: 'phone' } }, null, undefined]) {
    const r = P.payWhy(p); assert.equal(r.t, '—'); assert.equal(r.h, '');
  }
});

test('server bilan moslik: findStudentByPhone / attributeStudent yozadigan har bir kod uchun aniq matn', () => {
  const fsp = SRV.slice(SRV.indexOf('async function findStudentByPhone('), SRV.indexOf('// KANONIK o\'quvchi kaliti'));
  assert.ok(fsp.length > 200, 'findStudentByPhone topildi');
  const whys = [...new Set([...fsp.matchAll(/why:'([a-z_]+)'/g)].map(m => m[1]))].sort();
  assert.deepEqual(whys, ['error', 'name', 'noname', 'nophone', 'other', 'phone', 'siblings']);
  const statuses = [...new Set([...fsp.matchAll(/status:'([a-z_]+)'/g)].map(m => m[1]))].filter(x => x !== 'ok').sort();
  assert.deepEqual(statuses, ['ambiguous', 'error', 'nophone', 'notfound']);
  // har bir kod o'z holatida aniq matn beradi (umumiy «Aniqlab bo'lmadi» / «—» emas)
  const viaOf = { nophone: 'nophone', phone: 'notfound', error: 'error' };
  for (const w of whys) {
    const t = why(viaOf[w] || 'ambiguous', w, 2).t;
    assert.ok(t !== '—' && t !== 'Aniqlab bo‘lmadi', w + ' -> ' + t);
  }
  for (const v of [...statuses, 'code_conflict']) assert.notEqual(why(v).t, '—', v);
  // code_conflict server matnida haqiqatan bor (raw.via)
  assert.match(SRV, /via: 'code_conflict'/);
});

test('phoneKey — server normPhone bilan bir xil', () => {
  const m = SRV.match(/const normPhone = (p => [^\n]+);/);
  assert.ok(m, 'normPhone topildi');
  const normPhone = vm.runInNewContext(m[1]);
  const samples = ['+998 00 111-00-01', '998001110001', '00 111 00 01', '001110001', '+998(00)1110001', '', null, undefined, 12345, '+44 7700 900123', 'abc', '0011100012345'];
  for (const x of samples) assert.equal(P.phoneKey(x), normPhone(x), String(x));
  assert.equal(P.phoneKey('+998 00 111-00-01'), '001110001');
  assert.equal(P.phoneKey(null), '');
});

test('phoneCands — kartadagi ota-ona telefoni (1- yoki 2-raqam), takrorsiz', () => {
  const rows = [
    { _id: 'd1', parentPhone: '+998 00 111 00 01', parentPhone2: '' },
    { _id: 'd2', parentPhone: '', parentPhone2: '001110001' },
    { _id: 'd1', parentPhone: '+998001110001', parentPhone2: '' },     // ikkala ilike so'rovidan bir xil qator
    { _id: 'd3', parentPhone: '+998 00 111 00 02', parentPhone2: null },
    { id: 'd4', parentPhone: '998001110001' },                          // id maydoni bilan
    null,
  ];
  assert.deepEqual(P.phoneCands(rows, '+998 (00) 111-00-01'), ['d1', 'd2', 'd4']);
  assert.deepEqual(P.phoneCands(rows, '001110002'), ['d3']);
  assert.deepEqual(P.phoneCands(rows, '001119999'), []);
  // oxirgi 7 raqam mos, lekin 9 raqam boshqa (ilike nomzodi) — mos emas
  assert.deepEqual(P.phoneCands([{ _id: 'd5', parentPhone: '011110001' }], '001110001'), []);
  // juda qisqa raqam (< 7) — nomzod yo'q (bo'sh telefonlar «mos» bo'lib qolmasin)
  assert.deepEqual(P.phoneCands([{ _id: 'd6', parentPhone: '' }, { _id: 'd7', parentPhone: '12345' }], '12345'), []);
  assert.deepEqual(P.phoneCands([{ _id: 'd6', parentPhone: '' }], ''), []);
  assert.deepEqual(P.phoneCands(null, '001110001'), []);
});

test('histCands — faqat biriktirilgan (applied / paid) Click to‘lovlari, kanonik ID, takrorsiz', () => {
  const pay = (studentId, payerPhone, extra) => Object.assign({ provider: 'click', matched: true, status: 'applied', studentId, payerPhone }, extra || {});
  const pays = [
    pay('IQ-7001', '+998 00 111 00 03'),
    pay('IQ-7001', '001110003'),                                   // takror
    pay('IQ-7002', '998001110003', { status: 'paid' }),
    pay('IQ-7003', '001110003', { status: 'reversed' }),
    pay('IQ-7004', '001110003', { status: 'unmatched', matched: false }),
    pay('IQ-7005', '001110003', { matched: false }),
    pay('IQ-7006', '001110003', { provider: 'uzum' }),
    pay('IQ-7007', '001110003', { status: 'prepared' }),
    pay('', '001110003'),
    pay('  ', '001110003'),
    pay(' IQ-7008 ', '001110003'),
    pay('IQ-7009', '011110003'),                                   // 9 raqam boshqa
    null,
  ];
  assert.deepEqual(P.histCands(pays, '+998 00 111 00 03'), ['IQ-7001', 'IQ-7002', 'IQ-7008']);
  assert.deepEqual(P.histCands(pays, '001110099'), []);
  assert.deepEqual(P.histCands(pays, '123'), []);
  assert.deepEqual(P.histCands(null, '001110003'), []);
  // matched rost (true) bo'lishi shart — «true» satri emas
  assert.deepEqual(P.histCands([pay('IQ-7010', '001110003', { matched: 'true' })], '001110003'), []);
  // juda qisqa raqam (< 7) — bir xil qisqa raqamli to'lov ham nomzod bo'lmaydi
  assert.deepEqual(P.histCands([pay('IQ-7011', '123'), pay('IQ-7012', '')], '123'), []);
  assert.deepEqual(P.histCands([pay('IQ-7012', '')], ''), []);
});

test('admin.html: «Sabab» ustuni va oynadagi telefon takliflari ulangan', () => {
  // Buxgalter (faqat ko'radi, telefon / to'lovchi matnisiz) — ustun va izoh yo'q: u biriktirmaydi, sabab matnlari telefon / ismga oid
  assert.match(ADM, /<th>Summa<\/th>\$\{accRO\(\)\?'':'<th>Sabab<\/th>'\}<th><\/th>/, 'ustun sarlavhasi (buxgalterdan tashqari)');
  assert.match(ADM, /const w=payWhy\(u\);/, 'har qatorda payWhy');
  assert.match(ADM, /\$\{accRO\(\)\?'':`<td data-label="Sabab" class="small pay-why"/, 'mobil yorliq (buxgalterdan tashqari)');
  assert.match(ADM, /\$\{accRO\(\)\?'':`<div class="small muted" id="pm-unm-note"/, 'izoh (buxgalterdan tashqari)');
  assert.match(ADM, /const loadPhone=async\(\)=>/, 'oynada telefon qidiruvi');
  assert.match(ADM, /phoneCands\(\[\.\.\.a,\.\.\.b\], k\)/, 'kartadagi telefon');
  assert.match(ADM, /histCands\(h, k\)/, 'to‘lov tarixi');
  assert.match(ADM, /id="as-why"/, 'oynada sabab qatori');
});
