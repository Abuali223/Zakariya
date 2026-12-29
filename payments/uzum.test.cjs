// Uzum Merchant API oqimi (check → create → confirm → status → reverse)
// uchdan-uchgacha sinovi, Supabase backend (soxta, stateful) ustida.
// @supabase paketini Module._load bilan soxta mijozga almashtiramiz.
// Ishga tushirish:  node payments/uzum.test.cjs
const fs = require('fs'), path = require('path'), Module = require('module');

// ---- soxta, stateful Supabase mijozi (pul RPC'lari bilan — _fake-sb.cjs) ----
const { makeFake } = require('./_fake-sb.cjs');
const state = { invoices: {}, payments: {}, students: {}, student_credit: {}, applied_payments: {} };
const orig = Module._load;
// Poyga sinovlari (audit 2026-12-15, M3) uchun ilgaklar:
//   state.__beforeApply — keyingi apply_to_invoice RPC'si bajarilishidan OLDIN shu async funksiya ishlaydi (sekin RPC hali commit bo'lmagan:
//     posbon va faktura o'zgarishi boshqa so'rovga ko'rinmaydi);
//   state.__afterGuardReads = [n, fn] — applied_payments n marta o'qilgandan keyin fn ishlaydi (reverse posbonni o'qib bo'lgach, yozishdan oldin).
const mkClient = () => { const f = makeFake(state); const r0 = f.rpc.bind(f), from0 = f.from.bind(f);
  f.rpc = async (fn, p) => { if (fn === 'apply_to_invoice' && state.__beforeApply) { const h = state.__beforeApply; state.__beforeApply = null; await h(); } return r0(fn, p); };
  f.from = t => { const api = from0(t); if (t !== 'applied_payments') return api; const ms = api.maybeSingle;
    api.maybeSingle = async () => { const r = await ms(); const g = state.__afterGuardReads; if (g && --g[0] === 0) { state.__afterGuardReads = null; await g[1](); } return r; };
    return api; };
  return f; };
Module._load = function (req) { if (req === '@supabase/supabase-js') return { createClient: mkClient }; return orig.apply(this, arguments); };

// ---- vaqtinchalik config (backend=supabase, uzum kalitlari) ----
const CFGFILE = path.join(__dirname, '_uzum-config.json');
const SID = 'SVC-1', LOGIN = 'iqror', PASS = 'p@ss-sinov';
fs.writeFileSync(CFGFILE, JSON.stringify({ backend: 'supabase', supabaseUrl: 'http://x', serviceRoleKey: 'k',
  uzum: { serviceId: SID, login: LOGIN, password: PASS, accountField: 'invoice', amountUnit: 'tiyin' } }));
process.env.IQROR_CONFIG = '_uzum-config.json';

const { handleUzum, uzumAuthOK } = require('./index.cjs');

let fails = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ FAIL ') + m); if (!c) fails++; };
const basic = (l, p) => ({ authorization: 'Basic ' + Buffer.from(l + ':' + p).toString('base64') });

(async () => {
  // seed: o'quvchi + aniq (precise) invoice ID '{sid}__{oy}' — Uzum "account" shu ko'rinishda keladi.
  //   500 000 so'm  (Uzum tiyinda: 50 000 000)
  const INV = 'S1__2026-09';
  state.students['S1'] = { id: 'S1', studentId: 'S1', name: 'Ali' };
  state.invoices[INV] = { id: INV, amount: 500000, status: 'unpaid', studentId: 'S1', studentName: 'Ali', month: '2026-09' };
  const AMT = 50000000; // tiyin

  // 0) Basic auth
  ok(uzumAuthOK(basic(LOGIN, PASS)) === true, 'to\'g\'ri login/parol -> auth OK');
  ok(uzumAuthOK(basic(LOGIN, 'wrong')) === false, 'noto\'g\'ri parol -> auth rad');
  ok(uzumAuthOK({}) === false, 'authorization yo\'q -> rad');

  // 1) CHECK — mavjud, to'lanmagan
  const c = await handleUzum('check', { serviceId: SID, params: { invoice: INV }, amount: AMT });
  ok(c.status === 'OK', 'CHECK -> OK');
  ok(c.data && c.data.account && c.data.account.invoice === INV, 'CHECK account.invoice qaytdi');

  // 1b) CHECK — noto'g'ri serviceId
  const cBad = await handleUzum('check', { serviceId: 'X', params: { invoice: INV } });
  ok(cBad.status === 'FAILED' && cBad.errorCode === 10006, 'noto\'g\'ri serviceId -> 10006');

  // 1c) CHECK — invoice topilmadi
  const cNF = await handleUzum('check', { serviceId: SID, params: { invoice: 'YOQ' } });
  ok(cNF.errorCode === 10008, 'invoice yo\'q -> 10008');

  // 1d) CHECK — javobda o'quvchining TO'LIQ ismi yo'q (audit 2026-12-15, A10-F4): faktura ID taxmin qilinadi va kodsiz topiladi —
  //     faqat qisqa ism (app.short_name qoidasi: familiya oldin bo'lsa ham ism + familiya bosh harfi).
  state.invoices['S7__2026-09'] = { id: 'S7__2026-09', amount: 100000, status: 'unpaid', studentId: 'S7', studentName: 'Sinovova Aziza Bahodirovna', month: '2026-09' };
  state.invoices['S8__2026-09'] = { id: 'S8__2026-09', amount: 100000, status: 'unpaid', studentId: 'S8', studentName: '  Aziza   Sinovova ', month: '2026-09' };
  const cN1 = await handleUzum('check', { serviceId: SID, params: { invoice: 'S7__2026-09' } });
  const cN2 = await handleUzum('check', { serviceId: SID, params: { invoice: 'S8__2026-09' } });
  ok(cN1.status === 'OK' && cN1.data.account.student === 'Aziza S.' && !/Sinovova|Bahodirovna/.test(JSON.stringify(cN1)), 'CHECK: familiya oldin — faqat qisqa ism «Aziza S.» (to\'liq ism javobda yo\'q)');
  ok(cN2.status === 'OK' && cN2.data.account.student === 'Aziza S.' && !/Sinovova/.test(JSON.stringify(cN2)), 'CHECK: ism oldin (ortiqcha bo\'sh joy bilan) — «Aziza S.»');
  ok(c.data.account.student === 'Ali', 'CHECK: bitta so\'zli ism — o\'zgarmaydi');

  // 2) CREATE
  const cr = await handleUzum('create', { serviceId: SID, params: { invoice: INV }, transId: 'TX1', amount: AMT });
  ok(cr.status === 'CREATED' && cr.transId === 'TX1', 'CREATE -> CREATED');
  ok(state.payments['uzum_TX1'] && state.payments['uzum_TX1'].status === 'created', 'payments "created" yozildi');

  // 2b) CREATE — noto'g'ri summa
  const crAmt = await handleUzum('create', { serviceId: SID, params: { invoice: INV }, transId: 'TXbad', amount: 999 });
  ok(crAmt.errorCode === 99999, 'noto\'g\'ri summa -> 99999');

  // 3) CONFIRM -> invoice PAID
  const cf = await handleUzum('confirm', { serviceId: SID, transId: 'TX1' });
  ok(cf.status === 'CONFIRMED', 'CONFIRM -> CONFIRMED');
  ok(state.invoices[INV].status === 'paid', 'INVOICE "paid" bo\'ldi ★');
  ok(state.invoices[INV].provider === 'uzum' && !!state.invoices[INV].paidAt, 'provider=uzum + paidAt');
  ok(state.payments['uzum_TX1'].status === 'confirmed', 'payments "confirmed"');

  // 3b) CONFIRM idempotent
  const cf2 = await handleUzum('confirm', { serviceId: SID, transId: 'TX1' });
  ok(cf2.status === 'CONFIRMED', 'CONFIRM qayta -> CONFIRMED (idempotent)');

  // 4) STATUS
  const st = await handleUzum('status', { serviceId: SID, transId: 'TX1' });
  ok(st.status === 'CONFIRMED', 'STATUS -> CONFIRMED');

  // 5) REVERSE -> invoice "reversed"
  const rv = await handleUzum('reverse', { serviceId: SID, transId: 'TX1' });
  ok(rv.status === 'REVERSED', 'REVERSE -> REVERSED');
  ok(state.invoices[INV].status === 'pending', 'INVOICE «pending» bo\'ldi (to\'liq qaytarildi — qarz tiriladi, haqiqiy SQL kabi)');
  ok(state.payments['uzum_TX1'].status === 'reversed', 'payments "reversed"');

  // 5b) CONFIRM qayta urinish: avvalgi urinishda pul QO'LLANGAN, lekin 'confirmed' yozuvi yo'qolgan; oraliqda faktura
  //     bekor qilingan -> ikkinchi urinish pulni o'quvchi balansiga YANA qo'shmasligi kerak (applied guard).
  state.invoices['IQ-0001__2026-12'] = { id:'IQ-0001__2026-12', studentId:'IQ-0001', month:'2026-12', amount: 2900000, paidAmount: 0, status:'pending' };
  await handleUzum('create', { serviceId: SID, transId: 'TX2', amount: 2900000*100, params: { invoice: 'IQ-0001__2026-12' } });
  const cfA = await handleUzum('confirm', { serviceId: SID, transId: 'TX2' });
  const credBefore = Number((state.student_credit && state.student_credit['IQ-0001'] && state.student_credit['IQ-0001'].credit) || 0);
  state.payments['uzum_TX2'].status = 'created';                 // javob/holat yozuvi yo'qolgan
  state.invoices['IQ-0001__2026-12'].status = 'canceled';        // oraliqda bekor qilingan
  const cfB = await handleUzum('confirm', { serviceId: SID, transId: 'TX2' });
  const credAfter = Number((state.student_credit && state.student_credit['IQ-0001'] && state.student_credit['IQ-0001'].credit) || 0);
  ok(cfA.status === 'CONFIRMED' && cfB.status === 'CONFIRMED' && credAfter === credBefore && state.payments['uzum_TX2'].status === 'confirmed',
     `CONFIRM qayta urinish (pul allaqachon qo'llangan) -> ikkinchi marta qo'llanmaydi (avans ${credBefore} -> ${credAfter})`);

  // 5c) REVERSE pul QO'LLANGANDAN keyin, lekin 'confirmed' yozuvi yo'qolgan (status 'created' qolgan) -> faktura
  //     baribir qaytariladi (avval faqat 'confirmed'da qaytarilardi: faktura «to'langan» qolib, pul esa qaytib ketardi).
  state.students['S3'] = { id: 'S3', studentId: 'S3', name: 'Sami' };
  state.invoices['S3__2026-09'] = { id: 'S3__2026-09', amount: 400000, status: 'unpaid', studentId: 'S3', month: '2026-09' };
  await handleUzum('create', { serviceId: SID, params: { invoice: 'S3__2026-09' }, transId: 'TX3', amount: 40000000 });
  await handleUzum('confirm', { serviceId: SID, transId: 'TX3' });
  ok(state.invoices['S3__2026-09'].status === 'paid', 'TX3 confirm -> paid');
  state.payments['uzum_TX3'].status = 'created';               // holat yozuvi yo'qolgan
  const rv3 = await handleUzum('reverse', { serviceId: SID, transId: 'TX3' });
  ok(rv3.status === 'REVERSED' && state.invoices['S3__2026-09'].status === 'pending' && Number(state.invoices['S3__2026-09'].paidAmount) === 0,
     'REVERSE (status yo\'qolgan, pul qo\'llangan) -> faktura qaytarildi ★');
  ok(state.payments['uzum_TX3'].status === 'reversed' && !(state.payments['uzum_TX3'].raw && state.payments['uzum_TX3'].raw.needsManualReverse), 'avtomatik — qo\'lda navbat yo\'q');
  const rv3b = await handleUzum('reverse', { serviceId: SID, transId: 'TX3' });
  ok(rv3b.status === 'REVERSED' && state.invoices['S3__2026-09'].status === 'pending', 'REVERSE qayta -> idempotent');

  // 5d) REVERSE qo'llanmagan (confirm bo'lmagan) tranzaksiya -> faktura/avansga tegmaydi.
  state.invoices['S3__2026-10'] = { id: 'S3__2026-10', amount: 400000, status: 'unpaid', studentId: 'S3', month: '2026-10' };
  await handleUzum('create', { serviceId: SID, params: { invoice: 'S3__2026-10' }, transId: 'TX4', amount: 40000000 });
  const rv4 = await handleUzum('reverse', { serviceId: SID, transId: 'TX4' });
  ok(rv4.status === 'REVERSED' && state.invoices['S3__2026-10'].status === 'unpaid' && !state.invoices['S3__2026-10'].reversedAt, 'qo\'llanmagan tranzaksiya REVERSE -> faktura o\'zgarmadi');

  // 5e) Audit 2026-12-15 (M3): confirm RPC'si sekin (hali commit bo'lmagan), Uzum vaqt chegarasidan keyin REVERSE yubordi: reverse 'created'ni
  //     ko'rib (posbon hali ko'rinmaydi) 'reversed' yozib REVERSED javob berardi (to'lovchiga pul qaytadi), so'ng confirm commit bo'lib
  //     'confirmed' yozardi — faktura to'langan qolardi. Endi: confirm holatni shartli yozadi, bo'lmasa qo'llangan pulni o'zi qaytaradi.
  state.students['S5'] = { id: 'S5', studentId: 'S5', name: 'Sinov Besh' };
  state.invoices['S5__2026-12'] = { id: 'S5__2026-12', amount: 500000, paidAmount: 0, status: 'pending', studentId: 'S5', month: '2026-12' };
  await handleUzum('create', { serviceId: SID, params: { invoice: 'S5__2026-12' }, transId: 'TX5', amount: AMT });
  let rv5 = null;
  state.__beforeApply = async () => { rv5 = await handleUzum('reverse', { serviceId: SID, transId: 'TX5' }); };
  const cf5 = await handleUzum('confirm', { serviceId: SID, transId: 'TX5' });
  ok(rv5 && rv5.status === 'REVERSED', 'poyga 1: reverse (confirm RPC paytida) -> REVERSED (to\'lovchiga pul qaytadi)');
  ok(cf5.status === 'FAILED' && cf5.errorCode === 10009, 'poyga 1: kechikkan confirm -> CANCELLED (10009), CONFIRMED emas');
  ok(state.payments['uzum_TX5'].status === 'reversed', 'poyga 1: to\'lov «reversed» qoldi (confirmed bilan bosilmadi) ★');
  ok(state.invoices['S5__2026-12'].status === 'pending' && Number(state.invoices['S5__2026-12'].paidAmount) === 0, 'poyga 1: qo\'llangan pul qaytarildi — faktura yana «pending» ★');
  const rv5b = await handleUzum('reverse', { serviceId: SID, transId: 'TX5' });
  ok(rv5b.status === 'REVERSED' && Number(state.invoices['S5__2026-12'].paidAmount) === 0, 'poyga 1: reverse qayta kelsa — ikki marta ayirilmaydi');

  // 5f) Teskari tartib: reverse posbonni o'qidi (pul hali qo'llanmagan), shu orada confirm to'liq o'tdi ('confirmed'), keyin reverse yozadi —
  //     avval shartsiz 'reversed' yozilib, faktura to'langan qolardi. Endi reverse holat o'zgarganini ko'rib, qo'llangan pulni qaytaradi.
  state.students['S6'] = { id: 'S6', studentId: 'S6', name: 'Sinov Olti' };
  state.invoices['S6__2026-12'] = { id: 'S6__2026-12', amount: 500000, paidAmount: 0, status: 'pending', studentId: 'S6', month: '2026-12' };
  await handleUzum('create', { serviceId: SID, params: { invoice: 'S6__2026-12' }, transId: 'TX6', amount: AMT });
  let cf6 = null;
  state.__afterGuardReads = [2, async () => { cf6 = await handleUzum('confirm', { serviceId: SID, transId: 'TX6' }); }];
  const rv6 = await handleUzum('reverse', { serviceId: SID, transId: 'TX6' });
  ok(cf6 && cf6.status === 'CONFIRMED', 'poyga 2: confirm (reverse o\'qigandan keyin) -> CONFIRMED');
  ok(rv6.status === 'REVERSED' && state.payments['uzum_TX6'].status === 'reversed', 'poyga 2: reverse -> REVERSED, to\'lov «reversed»');
  ok(state.invoices['S6__2026-12'].status === 'pending' && Number(state.invoices['S6__2026-12'].paidAmount) === 0, 'poyga 2: confirm qo\'llagan pul qaytarildi — faktura to\'langan qolmadi ★');

  // 5h) majburiy maydonlar: transId (hamma amalda) va summa (create) yo'q — 10005, yozuv yaratilmaydi
  const n5 = Object.keys(state.payments).length, miss = [];
  for (const [op, b] of [['create', { params: { invoice: INV }, amount: AMT }], ['create', { params: { invoice: INV }, amount: AMT, transId: ' ' }], ['create', { params: { invoice: INV }, transId: 'TXn' }], ['confirm', {}], ['reverse', {}], ['status', {}]])
    miss.push((await handleUzum(op, Object.assign({ serviceId: SID }, b))).errorCode);
  ok(miss.every(c => c === 10005) && Object.keys(state.payments).length === n5 && !state.payments.uzum_undefined, 'transId / summa yo\'q -> 10005, yozuv yo\'q: ' + miss.join(','));

  // 6) noma'lum operatsiya
  const un = await handleUzum('foo', { serviceId: SID });
  ok(un.errorCode === 10003, 'noma\'lum op -> 10003');

  fs.unlinkSync(CFGFILE);
  console.log('\n' + (fails ? ('❌ ' + fails + ' FAILED') : '✅ ALL PASS — Uzum Merchant API oqimi Supabase backend ustida ishlaydi'));
  process.exit(fails ? 1 : 0);
})().catch(e => { try { fs.unlinkSync(CFGFILE); } catch (_) {} console.error('ERR', e.stack || e.message); process.exit(2); });
