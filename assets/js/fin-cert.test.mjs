// fin-cert.js sinovi (faqat sof qism):  node --test assets/js/fin-cert.test.mjs
//   F5.4: davr va so'rov (shakl → server), oldindan ko'rish yig'masi (qayta chop / almashtirish / bo'sh), QR havolasi, A4 shakli
//   (ota-ona ma'lumotnomasi va ish beruvchi dalolatnomasi, uch til, holat belgisi, HTML qochirish). Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import * as W from './fin-words.js';
import { certPeriod, certPayload, certSummary, certVerifyLink, certHtml, certFileName, CERT_KIND } from './fin-cert.js';

const T = '2027-03-20';
const parent = (o = {}) => ({ id: 'ct_1', kind: 'parent', no: 'OM-2027/0001', status: 'active', prints: 1, issuedDay: '2027-03-20', token: 'a'.repeat(32),
  org: { nameUz: 'Sinov maktabi', nameRu: 'Тестовая школа', stir: '000000001', place: 'Toshkent', printLang: 'uz-cyrl' },
  data: { kind: 'parent', from: '2026-01-01', to: '2026-12-31', payer: 'Karimov Anvar', total: 550000,
    student: { doc: 'd1', sid: 'st1', name: 'Karimova Aziza', short: 'Aziza K.', grade: 5, letter: 'A' },
    months: { '2026-09': 300000, '2026-10': 250000 }, rows: [{ day: '2026-09-02', channel: 'cash', amount: 300000, kind: 'pay' }, { day: '2026-10-01', channel: 'click', amount: 300000, kind: 'pay' }, { day: '2026-10-05', channel: 'cash', amount: -50000, kind: 'refund' }],
    orgPaid: { count: 1, amount: 400000 } }, ...o });
const employer = (o = {}) => ({ id: 'ct_2', kind: 'employer', no: 'ID-2027/0001', status: 'active', prints: 1, issuedDay: '2027-03-20', token: 'b'.repeat(32),
  org: { nameUz: 'Sinov maktabi', printLang: 'uz-cyrl' },
  data: { kind: 'employer', from: '2027-01-01', to: '2027-02-28', party: { id: 'cpo', name: 'Sinov MChJ', stir: '000000201', contractNo: '7', contractDate: '2027-01-10' },
    students: [{ sid: 'st1', name: 'Karimova Aziza', grade: 5, letter: 'A', charged: 800000, paid: 700000 }], charged: 800000, paid: 700000, total: 700000, diff: 100000 }, ...o });

test('davr: yil (bo‘sh — server standarti), oy, ixtiyoriy kunlar; kelajak va noto‘g‘ri qiymat rad etiladi', () => {
  assert.deepEqual(certPeriod({ mode: 'year' }, T), {});
  assert.deepEqual(certPeriod({ mode: 'year', year: '2026' }, T), { year: 2026 });
  assert.ok(certPeriod({ mode: 'year', year: '2028' }, T).err);
  assert.ok(certPeriod({ mode: 'year', year: '26' }, T).err);
  assert.deepEqual(certPeriod({ mode: 'month', month: '2027-02' }, T), { month: '2027-02' });
  assert.ok(certPeriod({ mode: 'month', month: '2027-04' }, T).err);
  assert.ok(certPeriod({ mode: 'month', month: '' }, T).err);
  assert.deepEqual(certPeriod({ mode: 'range', from: '2027-01-01', to: '2027-03-31' }, T), { from: '2027-01-01', to: '2027-03-31' });
  assert.ok(certPeriod({ mode: 'range', from: '2027-02-01', to: '2027-01-01' }, T).err);
  assert.ok(certPeriod({ mode: 'range', from: '2027-04-01', to: '2027-04-30' }, T).err);
});
test('so‘rov: ota-ona (o‘quvchi majburiy, to‘lovchi tozalanadi), ish beruvchi (tashkilot majburiy)', () => {
  assert.deepEqual(certPayload({ kind: 'parent', sid: 'd1', payer: '  Karimov   Anvar ', mode: 'year', year: '2026' }, T).p,
    { kind: 'parent', sid: 'd1', payer: 'Karimov Anvar', year: 2026 });
  assert.ok(certPayload({ kind: 'parent', sid: '', mode: 'year' }, T).err);
  assert.ok(certPayload({ kind: 'parent', sid: 'd1', payer: 'x'.repeat(121), mode: 'year' }, T).err);
  assert.deepEqual(certPayload({ kind: 'employer', cp: 'cpo', mode: 'month', month: '2027-02' }, T).p, { kind: 'employer', counterpartyId: 'cpo', month: '2027-02' });
  assert.ok(certPayload({ kind: 'employer', cp: '', mode: 'year' }, T).err);
  assert.ok(certPayload({ kind: 'x', mode: 'year' }, T).err);
  assert.equal(CERT_KIND.parent, 'Ota-ona ma’lumotnomasi');
});
test('ko‘rish yig‘masi: yangi raqam, qayta chop (o‘sha raqam), almashtirish, bo‘sh davr', () => {
  const p = parent().data;
  let s = certSummary({ data: p, current: null });
  assert.equal(s.canIssue, true); assert.equal(s.total, 550000); assert.match(s.action, /Yangi raqam/);
  assert.ok(s.lines.some(l => /qaytarish \/ bekor: 1 ta/.test(l))); assert.ok(s.lines.some(l => /ma’lumotnomaga kirmaydi/.test(l)));
  s = certSummary({ data: p, current: { no: 'OM-2027/0001', same: true } }); assert.match(s.action, /raqam o‘zgarmaydi/);
  s = certSummary({ data: p, current: { no: 'OM-2027/0001', same: false } }); assert.match(s.action, /almashtirilgan/);
  s = certSummary({ data: { ...p, total: 0, rows: [], orgPaid: {} }, current: null }); assert.equal(s.canIssue, false); assert.match(s.action, /berilmaydi/);
  s = certSummary({ data: employer().data, current: null }); assert.equal(s.canIssue, true); assert.ok(s.lines.some(l => /To‘lanmagan qoldiq/.test(l)));
  s = certSummary({ data: { ...employer().data, students: [], diff: -5 }, current: null }); assert.equal(s.canIssue, false);
});
test('QR havolasi va fayl nomi (raqam prefiksi lotinda — egasi, 2026-12-18)', () => {
  assert.equal(certVerifyLink('ab12', 'https://x.uz'), 'https://x.uz/verify.html?c=ab12');
  assert.equal(certFileName({ no: 'OM-2027/0001' }), 'OM-2027_0001.html');
});
test('ota-ona ma’lumotnomasi (kirill): raqam, oylar, jami so‘z bilan, tashkilot to‘lovi izohi, QR, bo‘sh imzo qatorlari', () => {
  const h = certHtml(parent(), { qr: 'data:image/png;base64,AAA', W });
  assert.match(h, /МАЪЛУМОТНОМА/); assert.match(h, /OM-2027\/0001/); assert.match(h, /Karimova Aziza \(5-A-синф ўқувчиси\)/);
  assert.match(h, /сентябрь 2026/); assert.match(h, /550 000=00/); assert.match(h, /Беш юз эллик минг сўм 00 тийин/);
  assert.match(h, /Тўловчи: <b>Karimov Anvar<\/b>/); assert.match(h, /ушбу суммага кирмайди/); assert.match(h, /айириб ҳисобланган/);
  assert.match(h, /<img src="data:image\/png;base64,AAA"/); assert.match(h, /Директор:<span><\/span>/);
  assert.doesNotMatch(h, /БЕКОР|АЛМАШТИРИЛГАН/);
});
test('ma’lumotnoma: rus va lotin tili, holat belgisi, nusxa soni, HTML qochiriladi', () => {
  const ru = certHtml(parent({ prints: 3 }), { lang: 'ru', qr: 'q', W });
  assert.match(ru, /СПРАВКА/); assert.match(ru, /Тестовая школа/); assert.match(ru, /экз\.: 3/); assert.match(ru, /lang="ru"/);
  const la = certHtml(parent({ status: 'revoked' }), { lang: 'uz-latn', W });
  assert.match(la, /MA’LUMOTNOMA/); assert.match(la, /BEKOR QILINGAN/); assert.doesNotMatch(la, /<img/);
  const x = certHtml(parent({ data: { ...parent().data, payer: '<b>x</b>' } }), { W });
  assert.match(x, /&lt;b&gt;x&lt;\/b&gt;/);
});
test('ish beruvchi dalolatnomasi: tashkilot, shartnoma, o‘quvchilar jadvali, qoldiq, ikki tomon imzosi', () => {
  const h = certHtml(employer(), { W });
  assert.match(h, /ДАЛОЛАТНОМА/); assert.match(h, /ID-2027\/0001/); assert.match(h, /Sinov MChJ<\/b>, СТИР 000000201; Шартнома № 7 \(10\.01\.2027\)/);
  assert.match(h, /800 000=00/); assert.match(h, /Тўланмаган қолдиқ: 100 000=00/);
  assert.equal((h.match(/Бош бухгалтер:/g) || []).length, 2);
  assert.match(certHtml(employer({ data: { ...employer().data, diff: 0 } }), { W }), /Ҳисоб-китоблар тўлиқ/);
  assert.match(certHtml(employer({ data: { ...employer().data, diff: -20000 } }), { W }), /Ортиқча тўлов \(аванс\): 20 000=00/);
});
// audit 2026-12-15: avans ko'chirmasi ('reattr') qatori — qaytarish emas; dalolatnoma qoldig'i — davr oylari fakturalari bo'yicha (server: debt)
test('avans ko‘chirmasi (reattr): alohida sanaladi va o‘z izohi bilan, «qaytarilgan» izohi chiqmaydi', () => {
  const d = { ...parent().data, rows: [{ day: '2026-05-10', channel: 'click', amount: 1000000, kind: 'pay' }, { day: '2026-06-01', channel: 'reattr', amount: -400000, kind: 'reattr' }],
    months: { '2026-05': 1000000, '2026-06': -400000 }, total: 600000, orgPaid: {} };
  const s = certSummary({ data: d, current: null });
  assert.ok(s.lines.includes('To‘lovlar: 1 ta, avans ko‘chirish: 1 ta'), s.lines.join(' | '));
  const h = certHtml(parent({ data: d }), { W });
  assert.match(h, /кўчирилган аванс ҳисобга олинган/); assert.doesNotMatch(h, /айириб ҳисобланган/);
  assert.match(certHtml(parent({ data: d }), { lang: 'uz-latn', W }), /ko‘chirilgan avans hisobga olingan/);
  assert.match(certHtml(parent({ data: d }), { lang: 'ru', W }), /перенесённый со счёта или на счёт другого ученика/);
  const r = { ...d, rows: [...d.rows, { day: '2026-07-01', channel: 'boshqa', amount: -100000, kind: 'refund' }] };
  assert.ok(certSummary({ data: r, current: null }).lines.includes('To‘lovlar: 1 ta, qaytarish / bekor: 1 ta, avans ko‘chirish: 1 ta'));
  assert.match(certHtml(parent({ data: r }), { W }), /айириб ҳисобланган/);
});
test('dalolatnoma qoldig‘i: davr oylari fakturalari bo‘yicha hali to‘lanmagani (hujjat kuni holatiga), «hisoblangan − to‘langan» emas', () => {
  const d = { ...employer().data, charged: 4000000, paid: 600000, total: 600000, diff: 3400000, debt: 400000,
    students: [{ sid: 'st9', name: 'Sinov To‘qqiz', grade: 8, letter: 'A', charged: 3000000, paid: 0, debt: 0 },
               { sid: 'st11', name: 'Sinov O‘n bir', grade: 10, letter: 'A', charged: 1000000, paid: 600000, debt: 400000 }] };
  let s = certSummary({ data: d, current: null });
  assert.ok(s.lines.includes('O‘quvchilar: 2 ta; hisoblangan 4 000 000 so‘m, tashkilot to‘lagani 600 000 so‘m'), s.lines.join(' | '));
  assert.ok(s.lines.includes('To‘lanmagan qoldiq (davr oylari fakturalari, bugungi holat): 400 000 so‘m'), s.lines.join(' | '));
  assert.ok(!s.lines.some(l => /3 400 000/.test(l)));
  s = certSummary({ data: { ...d, debt: 0, diff: -2000000 }, current: null });
  assert.ok(s.lines.includes('Davr oylari fakturalari to‘liq to‘langan')); assert.ok(!s.lines.some(l => /Ortiqcha|To‘lanmagan/.test(l)));
  const h = certHtml(employer({ data: d }), { W });
  assert.match(h, /<th style="width:28mm">Қолдиқ<\/th>/); assert.match(h, /<td class="r">400 000=00<\/td><\/tr>/);
  assert.match(h, /Тўланмаган қолдиқ \(20\.03\.2027 ҳолатига\): 400 000=00/); assert.match(h, /жумладан ота-оналар тўловлари/);
  assert.doesNotMatch(h, /3 400 000/);
  const z = certHtml(employer({ data: { ...d, debt: 0, diff: -2000000 } }), { W });
  assert.match(z, /Тўланмаган қолдиқ йўқ \(20\.03\.2027 ҳолатига\)/); assert.doesNotMatch(z, /Ортиқча/);
  assert.match(certHtml(employer({ data: d }), { lang: 'ru', W }), /Неоплаченный остаток \(на 20\.03\.2027\): 400 000=00/);
  assert.match(certHtml(employer({ data: d }), { lang: 'uz-latn', W }), /To‘lanmagan qoldiq \(20\.03\.2027 holatiga\): 400 000=00/);
});
