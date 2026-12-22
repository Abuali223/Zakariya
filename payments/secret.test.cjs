// Xavfsizlik tekshiruvi 2026-12-22 (S1, №10): config.example.json'dagi namuna kalitlari qoldirilsa — Click/Uzum to'lovlari va
//   Hikvision hodisalari RAD etiladi (namuna matni hammaga ma'lum: u bilan imzo yasab hisob-fakturani «to'landi» qilish mumkin edi).
//   node payments/secret.test.cjs
const fs = require('fs'), path = require('path'), crypto = require('crypto'), Module = require('module');
const { makeFake } = require('./_fake-sb.cjs');
const state = { invoices: {}, payments: {}, students: {}, student_credit: {}, applied_payments: {} };
const orig = Module._load;
Module._load = function (req) { if (req === '@supabase/supabase-js') return { createClient: () => makeFake(state) }; return orig.apply(this, arguments); };
const ex = require('./config.example.json');
const CFGFILE = path.join(__dirname, '_secret-config.json');
fs.writeFileSync(CFGFILE, JSON.stringify(Object.assign({}, ex, { supabaseUrl: 'http://x', serviceRoleKey: 'k' })));
process.env.IQROR_CONFIG = '_secret-config.json';
const _err = console.error; const errs = []; console.error = (...a) => errs.push(a.join(' '));
const P = require('./index.cjs');
console.error = _err;
const { isWeakSecret } = require('../server/secret-check.cjs');
let fails = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ FAIL ') + m); if (!c) fails++; };
const md5 = s => crypto.createHash('md5').update(s).digest('hex');
(async () => {
  try {
    const INV = 'IQ-0042__2026-12';
    state.students['IQ-0042'] = { id: 'IQ-0042', studentId: 'IQ-0042', name: 'Test Bola' };
    state.invoices[INV] = { id: INV, amount: 1900000, status: 'unpaid', studentId: 'IQ-0042', month: '2026-12' };
    const SECRET = ex.click.secretKey, SID = ex.click.serviceId;
    const p0 = { click_trans_id: 'FAKE1', service_id: SID, merchant_trans_id: INV, amount: '1', action: '0', sign_time: '2026-12-21 10:00:00' };
    p0.sign_string = md5([p0.click_trans_id, p0.service_id, SECRET, p0.merchant_trans_id, p0.amount, p0.action, p0.sign_time].join(''));
    const r1 = await P.handlePrepare(p0);
    ok(r1.error === -1, 'namuna kaliti bilan yasalgan Click prepare — rad (' + r1.error_note + ')');
    const p1 = { click_trans_id: 'FAKE1', service_id: SID, merchant_trans_id: INV, merchant_prepare_id: 1, amount: '1900000', action: '1', sign_time: '2026-12-21 10:01:00', error: '0' };
    p1.sign_string = md5([p1.click_trans_id, p1.service_id, SECRET, p1.merchant_trans_id, p1.merchant_prepare_id, p1.amount, p1.action, p1.sign_time].join(''));
    const r2 = await P.handleComplete(p1);
    ok(r2.error === -1 && state.invoices[INV].status === 'unpaid', 'Click complete — rad, hisob-faktura to‘lanmagan holida');
    const hdr = { authorization: 'Basic ' + Buffer.from(ex.uzum.login + ':' + ex.uzum.password).toString('base64') };
    ok(P.uzumAuthOK(hdr) === false, 'Uzum: namunadagi login/parol — rad');
    ok(errs.some(l => /click\.secretKey namunadagi/.test(l)) && errs.some(l => /uzum\.login/.test(l)) && errs.some(l => /hik\.secret/.test(l)), 'ishga tushishda jurnalda ogohlantirish (qiymatlarsiz)');
    ok(!errs.some(l => l.includes(ex.click.secretKey) || l.includes(ex.uzum.password)), 'kalit qiymati jurnalga yozilmagan');
    ok(isWeakSecret(ex.hik.secret, 24) && !isWeakSecret('3f9a1c0b7d2e4f6a8b0c1d2e3f4a5b6c', 24) && !isWeakSecret('sinovQiymat7', 6) && isWeakSecret('', 6), 'isWeakSecret: namuna / qisqa / bo‘sh — kuchsiz; tasodifiy — yaxshi');
    const src = fs.readFileSync(path.join(__dirname, 'index.cjs'), 'utf8');
    ok(/HIK_IPS\.size && !HIK_IPS\.has\(clientIp\(req\)\)/.test(src) && /!HIK_OK/.test(src), '/hik/ — kalit kuchsiz bo‘lsa o‘chiq; hik.allowIps berilsa faqat shu IP');
  } finally { fs.unlinkSync(CFGFILE); }
  console.log(fails ? `❌ ${fails} FAILED` : '✅ hammasi o‘tdi');
  process.exit(fails ? 1 : 0);
})();
