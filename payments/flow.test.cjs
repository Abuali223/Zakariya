// To'lov oqimi (Click prepare -> complete) uchdan-uchgacha sinovi, Supabase
// backend (soxta, stateful) ustida. @supabase paketini Module._load bilan
// soxta mijozga almashtiramiz -> real paket/VPS kerak emas.
// Ishga tushirish:  node payments/flow.test.cjs
const fs = require('fs'), path = require('path'), crypto = require('crypto'), Module = require('module');

// ---- soxta, stateful Supabase mijozi (pul RPC'lari bilan — _fake-sb.cjs) ----
const { makeFake } = require('./_fake-sb.cjs');
const state = { invoices: {}, payments: {}, students: {}, student_credit: {}, applied_payments: {} };
// @supabase/supabase-js ni intercept qilamiz (index.cjs require'idan OLDIN)
const orig = Module._load;
// state.__failRev = N -> keyingi N ta reverse_payment chaqiruvi vaqtinchalik xato beradi (40P01 kabi) — qayta urinish sinovi.
// Poyga sinovlari (audit 2026-12-17, R8-2 / R8-3) uchun ilgaklar (uzum.test.cjs M3 dagi kabi):
//   state.__beforeApply — keyingi apply_to_invoice / apply_payment RPC'si bajarilishidan OLDIN (sekin RPC hali commit bo'lmagan);
//   state.__afterApply  — RPC bajarilgandan KEYIN, natija chaqiruvchiga qaytishidan oldin (RPC commit bo'lgan, holat hali yozilmagan);
//   state.__afterGuardReads = [n, fn] — applied_payments n marta o'qilgandan keyin (bekor posbonni o'qib bo'lgach, yozishdan oldin);
//   state.__failGuard = N — keyingi N ta applied_payments o'qishi xato beradi (baza bir lahza javob bermadi);
//   state.__beforeInsert — keyingi payments INSERT'idan oldin (parallel prepare: birinchisi qatorni shu orada yaratadi).
const mkClient = () => { const f = makeFake(state); const r0 = f.rpc.bind(f), from0 = f.from.bind(f);
  f.rpc = async (fn, p) => {
    if (fn === 'reverse_payment' && state.__failRev > 0) { state.__failRev--; return { data: null, error: { code: '40P01', message: 'deadlock detected' } }; }
    const ap = fn === 'apply_to_invoice' || fn === 'apply_payment';
    if (ap && state.__beforeApply) { const h = state.__beforeApply; state.__beforeApply = null; await h(); }
    const r = await r0(fn, p);
    if (ap && state.__afterApply) { const h = state.__afterApply; state.__afterApply = null; await h(); }
    return r; };
  f.from = t => { const api = from0(t);
    if (t === 'applied_payments') { const ms = api.maybeSingle;
      api.maybeSingle = async () => { if (state.__failGuard > 0) { state.__failGuard--; return { data: null, error: { code: '57014', message: 'canceling statement due to statement timeout' } }; } const r = await ms(); const g = state.__afterGuardReads; if (g && --g[0] === 0) { state.__afterGuardReads = null; await g[1](); } return r; }; }
    if (t === 'payments') { const ins = api.insert;
      api.insert = async o => { if (state.__beforeInsert) { const h = state.__beforeInsert; state.__beforeInsert = null; await h(); } return ins(o); }; }
    return api; };
  return f; };
Module._load = function (req) { if (req === '@supabase/supabase-js') return { createClient: mkClient }; return orig.apply(this, arguments); };

// ---- vaqtinchalik config (payments/ ichida, backend=supabase) ----
const CFGFILE = path.join(__dirname, '_flow-config.json');
const SECRET = 'TESTSECRET123';
fs.writeFileSync(CFGFILE, JSON.stringify({ backend: 'supabase', supabaseUrl: 'http://x', serviceRoleKey: 'k', click: { serviceId: '111', secretKey: SECRET } }));
process.env.IQROR_CONFIG = '_flow-config.json';

const { handlePrepare, handleComplete, md5, clickOldSign, gracefulServer } = require('./index.cjs');

let fails = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ FAIL ') + m); if (!c) fails++; };
function sign(p, isComplete) {
  const parts = [p.click_trans_id, p.service_id, SECRET, p.merchant_trans_id];
  if (isComplete) parts.push(p.merchant_prepare_id);
  parts.push(p.amount, p.action, p.sign_time);
  return md5(parts.join(''));
}

(async () => {
  // seed: o'quvchi + aniq (precise) invoice ID '{sid}__{oy}' — "Click" tugmasi shu ko'rinishda yuboradi.
  //   (Balans modeli: invoice ANIQ ID orqali topiladi; summa aynan mos kelishi shart emas.)
  const INV = 'S1__2026-08';
  state.students['S1'] = { id: 'S1', studentId: 'S1', name: 'Ali' };
  state.invoices[INV] = { id: INV, amount: 500000, status: 'unpaid', studentId: 'S1', month: '2026-08' };

  // 1) PREPARE (to'g'ri imzo)
  const p0 = { click_trans_id: 'CT9', service_id: '111', merchant_trans_id: INV, amount: '500000', action: '0', sign_time: '2026-01-01 10:00:00' };
  p0.sign_string = sign(p0, false);
  const r1 = await handlePrepare(p0);
  ok(r1.error === 0, 'PREPARE muvaffaqiyat (error=0)');
  ok(!!r1.merchant_prepare_id, 'prepare_id qaytdi');
  ok(state.payments['click_CT9'] && state.payments['click_CT9'].status === 'prepared', 'payments doc "prepared" yozildi');

  // 2) PREPARE yaroqsiz imzo -> rad
  const bad = Object.assign({}, p0, { sign_string: 'deadbeef' });
  const rBad = await handlePrepare(bad);
  ok(rBad.error === -1, 'yaroqsiz imzo -> error=-1 (SIGN FAILED)');

  // 3) COMPLETE (to'g'ri imzo) -> invoice paid (apply_to_invoice RPC orqali)
  const p1 = { click_trans_id: 'CT9', service_id: '111', merchant_trans_id: INV, merchant_prepare_id: r1.merchant_prepare_id, amount: '500000', action: '1', sign_time: '2026-01-01 10:05:00', error: '0' };
  p1.sign_string = sign(p1, true);
  const r2 = await handleComplete(p1);
  ok(r2.error === 0, 'COMPLETE muvaffaqiyat (error=0)');
  ok(state.invoices[INV].status === 'paid', 'INVOICE "paid" bo\'ldi ★ (apply_to_invoice)');
  ok(state.invoices[INV].provider === 'click' && !!state.invoices[INV].paidAt, 'provider=click + paidAt yozildi');
  ok(state.payments['click_CT9'].status === 'paid', 'payments doc "paid"');

  // 4) summa <= 0 -> rad (-2). (Balans modelida musbat summa HAR DOIM qabul qilinadi — qisman/avans;
  //    faqat <=0 rad etiladi. Ilgari "aynan mos emas" rad etilardi, endi yo'q.)
  const pz = { click_trans_id: 'CTZ', service_id: '111', merchant_trans_id: 'S2__2026-08', amount: '0', action: '0', sign_time: 't' };
  pz.sign_string = sign(pz, false);
  const rz = await handlePrepare(pz);
  ok(rz.error === -2, 'summa <=0 -> error=-2');

  // 5) BALANS modeli: ortiqcha to'lov -> invoice "paid" + ortig'i o'quvchi AVANSIga (student_credit).
  const INV5 = 'S5__2026-08';
  state.students['S5'] = { id: 'S5', studentId: 'S5', name: 'Vali' };
  state.invoices[INV5] = { id: INV5, amount: 300000, status: 'unpaid', studentId: 'S5', month: '2026-08' };
  const pp0 = { click_trans_id: 'CT5', service_id: '111', merchant_trans_id: INV5, amount: '500000', action: '0', sign_time: 't5' };
  pp0.sign_string = sign(pp0, false);
  const pr5 = await handlePrepare(pp0);
  const pp1 = { click_trans_id: 'CT5', service_id: '111', merchant_trans_id: INV5, merchant_prepare_id: pr5.merchant_prepare_id, amount: '500000', action: '1', sign_time: 't5b', error: '0' };
  pp1.sign_string = sign(pp1, true);
  await handleComplete(pp1);
  ok(state.invoices[INV5].status === 'paid', 'ortiqcha to\'lov -> invoice "paid"');
  ok(state.student_credit['S5'] && state.student_credit['S5'].credit === 200000, 'ortig\'i (200000) o\'quvchi avansiga yozildi ★');

  // 6) YO'QOLGAN STATUS YOZUVI (masalan deploy restart): COMPLETE'da pul qo'llandi (posbon bor), lekin payments
  //    'prepared' qolib ketdi. Click qayta urinadi -> «Allaqachon to'langan» (-4) EMAS, MUVAFFAQIYAT bo'lishi
  //    shart (aks holda Click to'lovni bekor qilib pulni qaytaradi, faktura esa to'langan bo'lib qoladi).
  const INV6 = 'S6__2026-08';
  state.students['S6'] = { id: 'S6', studentId: 'S6', name: 'Gani' };
  state.invoices[INV6] = { id: INV6, amount: 400000, status: 'unpaid', studentId: 'S6', month: '2026-08' };
  const q0 = { click_trans_id: 'CT6', service_id: '111', merchant_trans_id: INV6, amount: '400000', action: '0', sign_time: 't6' };
  q0.sign_string = sign(q0, false);
  const qr = await handlePrepare(q0);
  const q1 = { click_trans_id: 'CT6', service_id: '111', merchant_trans_id: INV6, merchant_prepare_id: qr.merchant_prepare_id, amount: '400000', action: '1', sign_time: 't6b', error: '0' };
  q1.sign_string = sign(q1, true);
  await handleComplete(q1);
  state.payments['click_CT6'].status = 'prepared';           // status yozuvi yo'qolgan holatni taqlid qilamiz
  const q2 = await handleComplete(q1);                        // Click retry
  ok(q2.error === 0, 'retry (pul allaqachon qo\'llangan) -> error=0, «allaqachon to\'langan» EMAS ★');
  ok(state.payments['click_CT6'].status === 'paid', 'retry holatni yakunladi (paid)');
  ok(Number(state.invoices[INV6].paidAmount) === 400000, 'pul IKKI marta qo\'llanmadi');

  // 7) Bekor qilingan faktura (prepare'dan keyin) -> pul o'quvchi balansiga; status yozuvi PGRST204 bermasin
  //    (avval `note` ustuni yo'q bo'lgani uchun BUTUN yozuv rad etilib 500 qaytardi).
  const INV7 = 'S7__2026-08';
  state.students['S7'] = { id: 'S7', studentId: 'S7', name: 'Soli' };
  state.invoices[INV7] = { id: INV7, amount: 300000, status: 'unpaid', studentId: 'S7', month: '2026-08' };
  const w0 = { click_trans_id: 'CT7', service_id: '111', merchant_trans_id: INV7, amount: '300000', action: '0', sign_time: 't7' };
  w0.sign_string = sign(w0, false);
  const wr = await handlePrepare(w0);
  state.invoices[INV7].status = 'canceled';                   // admin «Bekor» bosdi
  const w1 = { click_trans_id: 'CT7', service_id: '111', merchant_trans_id: INV7, merchant_prepare_id: wr.merchant_prepare_id, amount: '300000', action: '1', sign_time: 't7b', error: '0' };
  w1.sign_string = sign(w1, true);
  const w2 = await handleComplete(w1);
  ok(w2.error === 0 && state.payments['click_CT7'].status === 'applied', 'bekor faktura -> balansga qo\'llandi, status «applied» (PGRST204 yo\'q)');
  ok(state.student_credit['S7'] && state.student_credit['S7'].credit === 300000, 'pul o\'quvchi avansida (yo\'qolmadi)');
  ok(state.payments['click_CT7'].raw && state.payments['click_CT7'].raw.note, 'izoh raw ichida saqlandi');

  // 8) BEKOR (error<0) pul ALLAQACHON qo'llangandan keyin: complete #1 fakturani yopdi, status yozuvi yo'qoldi
  //    ('prepared'), so'ng Click shu tranzaksiyani bekor qildi -> faktura qaytariladi (to'langan bo'lib qolmaydi).
  const INV8 = 'S8__2026-08';
  state.students['S8'] = { id: 'S8', studentId: 'S8', name: 'Nodir' };
  state.invoices[INV8] = { id: INV8, amount: 350000, status: 'unpaid', studentId: 'S8', month: '2026-08' };
  const e0 = { click_trans_id: 'CT8', service_id: '111', merchant_trans_id: INV8, amount: '350000', action: '0', sign_time: 't8' };
  e0.sign_string = sign(e0, false);
  const er = await handlePrepare(e0);
  const e1 = { click_trans_id: 'CT8', service_id: '111', merchant_trans_id: INV8, merchant_prepare_id: er.merchant_prepare_id, amount: '350000', action: '1', sign_time: 't8b', error: '0' };
  e1.sign_string = sign(e1, true);
  await handleComplete(e1);
  ok(state.invoices[INV8].status === 'paid', 'complete #1 -> faktura paid');
  state.payments['click_CT8'].status = 'prepared';             // status yozuvi yo'qolgan
  const e2 = Object.assign({}, e1, { error: '-1', sign_time: 't8c' }); e2.sign_string = sign(e2, true);
  const e3 = await handleComplete(e2);
  ok(e3.error === -9, 'bekor -> -9 (Transaction cancelled)');
  ok(state.invoices[INV8].status === 'pending' && Number(state.invoices[INV8].paidAmount) === 0, 'qo\'llangan pul QAYTARILDI: faktura yana «pending» ★');
  ok(state.payments['click_CT8'].status === 'canceled' && state.payments['click_CT8'].raw && state.payments['click_CT8'].raw.reversedApplied === true && !state.payments['click_CT8'].raw.needsManualReverse, 'to\'lov «canceled», avtomatik qaytarildi (qo\'lda navbat YO\'Q)');
  const e4 = await handleComplete(e2);                          // bekor qayta kelsa — ikki marta qaytarilmaydi
  ok(e4.error === -9 && state.invoices[INV8].status === 'pending' && Number(state.invoices[INV8].paidAmount) === 0, 'bekor qayta kelsa — idempotent');

  // 9) BEKOR, pul BALANSGA qo'llangan edi (CT7: faktura bekor -> '_cr') -> avtomatik EMAS, «qo'lda qaytarish» navbati.
  const cred7 = state.student_credit['S7'].credit;
  state.payments['click_CT7'].status = 'prepared';
  const w3 = Object.assign({}, w1, { error: '-1', sign_time: 't7c' }); w3.sign_string = sign(w3, true);
  const w4 = await handleComplete(w3);
  ok(w4.error === -9 && state.payments['click_CT7'].status === 'canceled' && state.payments['click_CT7'].raw.needsManualReverse === true, 'balansga qo\'llangan -> needsManualReverse (admin navbatida)');
  ok(state.student_credit['S7'].credit === cred7, 'balans avtomatik o\'zgartirilmadi (qo\'lda tuzatiladi)');

  // 10) BEKOR, ortiqcha qism avansga o'tgan va avans ALLAQACHON sarflangan (CT5: 500 000 -> 300 000 faktura + 200 000 avans)
  //     -> faktura qaytariladi, olinmagan 200 000 «qo'lda qaytarish» navbatiga (jim yo'qolmaydi).
  state.student_credit['S5'].credit = 0;                       // avans boshqa oyga sarflangan
  state.payments['click_CT5'].status = 'prepared';
  const pp2 = Object.assign({}, pp1, { error: '-1', sign_time: 't5c' }); pp2.sign_string = sign(pp2, true);
  const pr6 = await handleComplete(pp2);
  ok(pr6.error === -9 && state.invoices[INV5].status === 'pending', 'faktura qaytarildi («pending»)');
  ok(state.payments['click_CT5'].raw.needsManualReverse === true && /200000/.test(String(state.payments['click_CT5'].raw.reverseNote||'')), 'avansdan olinmagan 200 000 -> qo\'lda navbat (izohda summa) ★');
  // 10b) Shu bekor QAYTA kelsa (javob yo'qolgan): reverse {dup} + BIRINCHI natija (unrecovered) -> belgi saqlanadi
  const pr7 = await handleComplete(pp2);
  ok(pr7.error === -9 && state.payments['click_CT5'].raw.needsManualReverse === true && /200000/.test(String(state.payments['click_CT5'].raw.reverseNote||'')), 'qayta bekor -> qo\'lda navbat belgisi YO\'QOLMADI (dup birinchi natijani qaytaradi)');
  ok(state.invoices[INV5].status === 'pending' && Number(state.invoices[INV5].paidAmount) === 0, 'faktura ikki marta ayirilmadi');

  // 11) Birinchi qaytarish VAQTINCHALIK xato (40P01) -> qo'lda navbat; Click qayta yuboradi -> avtomatik qaytadi, eski belgi tozalanadi
  const INV9 = 'S9__2026-08';
  state.students['S9'] = { id: 'S9', studentId: 'S9', name: 'Rustam' };
  state.invoices[INV9] = { id: INV9, amount: 250000, status: 'unpaid', studentId: 'S9', month: '2026-08' };
  const g0 = { click_trans_id: 'CT10', service_id: '111', merchant_trans_id: INV9, amount: '250000', action: '0', sign_time: 't10' };
  g0.sign_string = sign(g0, false);
  const gr = await handlePrepare(g0);
  const g1 = { click_trans_id: 'CT10', service_id: '111', merchant_trans_id: INV9, merchant_prepare_id: gr.merchant_prepare_id, amount: '250000', action: '1', sign_time: 't10b', error: '0' };
  g1.sign_string = sign(g1, true);
  await handleComplete(g1);
  state.payments['click_CT10'].status = 'prepared';
  const g2 = Object.assign({}, g1, { error: '-1', sign_time: 't10c' }); g2.sign_string = sign(g2, true);
  state.__failRev = 1;
  const g3 = await handleComplete(g2);
  ok(g3.error === -9 && state.payments['click_CT10'].raw.needsManualReverse === true && state.invoices[INV9].status === 'paid', 'vaqtinchalik xato -> qo\'lda navbat, faktura hali to\'langan');
  const g4 = await handleComplete(g2);
  ok(g4.error === -9 && state.invoices[INV9].status === 'pending' && Number(state.invoices[INV9].paidAmount) === 0, 'qayta bekor -> avtomatik qaytarildi');
  ok(state.payments['click_CT10'].raw.reversedApplied === true && state.payments['click_CT10'].raw.needsManualReverse === false && !state.payments['click_CT10'].raw.reverseNote, 'eski «qo\'lda qaytarish» belgisi tozalandi ★');

  // 12) Audit 2026-12-15 (M1): erkin (biriktirilmagan) Click to'lovi -> 'unmatched'; Click javobimizni olmadi. Shu orada kassir pulni
  //     aka-ukalarga bo'ldi ('split', bolalari click_<ct>:s:<sid>) / to'lovchiga qaytardi ('refunded') / Direktor «Bekor» qildi ('canceled').
  //     Click AYNAN o'sha complete'ni qayta yuboradi -> holat 'unmatched'ga QAYTMASLIGI shart (aks holda «Biriktirish» butun summani
  //     click_<ct> bilan yana qo'llardi / ikkinchi marta qaytarilardi). split / refunded — o'zgarishsiz muvaffaqiyat; canceled — -9.
  for (const [ct, fin] of [['CT12S', 'split'], ['CT12R', 'refunded'], ['CT12C', 'canceled']]) {
    const f0 = { click_trans_id: ct, service_id: '111', merchant_trans_id: 'Sinov Nomalum Ota', amount: '900000', action: '0', sign_time: 't12' };
    f0.sign_string = sign(f0, false);
    const fr = await handlePrepare(f0);
    const f1 = { click_trans_id: ct, service_id: '111', merchant_trans_id: 'Sinov Nomalum Ota', merchant_prepare_id: fr.merchant_prepare_id, amount: '900000', action: '1', sign_time: 't12b', error: '0' };
    f1.sign_string = sign(f1, true);
    const fa = await handleComplete(f1);
    ok(fa.error === 0 && state.payments['click_' + ct].status === 'unmatched', `${fin}: complete #1 -> «unmatched» (biriktirilmagan)`);
    state.payments['click_' + ct].status = fin; if (fin === 'split') state.payments['click_' + ct].matched = true;   // kassir / Direktor amali
    const fb = await handleComplete(f1);                                                                         // Click retry (javob yo'qolgan)
    ok(state.payments['click_' + ct].status === fin, `${fin}: qayta kelgan complete holatni «unmatched»ga QAYTARMADI ★`);
    ok(fin === 'canceled' ? fb.error === -9 : fb.error === 0, `${fin}: javob ${fin === 'canceled' ? '-9 (Transaction cancelled)' : 'muvaffaqiyat (pul allaqachon qabul qilingan — Click qaytarmasin)'}`);
    ok(!Object.keys(state.applied_payments).some(k => k.startsWith(ct)), `${fin}: hech narsa qo'llanmadi (posbon yo'q)`);
  }
  // 12b) Kech kelgan BEKOR (error<0) bo'lingan to'lovni 'canceled' qilmaydi (paid / applied / unmatched kabi) — pul o'quvchilarga qo'llangan.
  const s12 = state.payments['click_CT12S'];
  const f2 = { click_trans_id: 'CT12S', service_id: '111', merchant_trans_id: 'Sinov Nomalum Ota', merchant_prepare_id: s12.merchant_prepare_id, amount: '900000', action: '1', sign_time: 't12c', error: '-1' };
  f2.sign_string = sign(f2, true);
  const fc = await handleComplete(f2);
  ok(fc.error === -4 && state.payments['click_CT12S'].status === 'split', 'split: kech kelgan bekor holatni o\'zgartirmadi, javob -4 (avval tasdiqlangan)');

  // ---- yordamchilar: prepare / complete / bekor so'rovlari (imzoli) ----
  const prep = (ct, mti, amount, t) => { const q = { click_trans_id: ct, service_id: '111', merchant_trans_id: mti, amount: String(amount), action: '0', sign_time: t || 'tp' }; q.sign_string = sign(q, false); return q; };
  const comp = (ct, mti, amount, pid, err, t) => { const q = { click_trans_id: ct, service_id: '111', merchant_trans_id: mti, merchant_prepare_id: pid, amount: String(amount), action: '1', sign_time: t || 'tc', error: String(err == null ? 0 : err) }; q.sign_string = sign(q, true); return q; };
  const seed = (sid, inv, amount) => { state.students[sid] = { id: sid, studentId: sid, name: 'Sinov ' + sid }; state.invoices[inv] = { id: inv, amount, paidAmount: 0, status: 'pending', studentId: sid, month: inv.split('__')[1] }; };

  // 13) Audit 2026-12-17 (R8-3): prepare IDEMPOTENT — takror prepare (Click qayta yuborgan) merchant_prepare_id ni ALMASHTIRMAYDI (Click
  //     birinchi javobdagi id bilan complete yuboradi — avval -6 olardi); complete'dan KEYIN kelgan kech prepare qo'llangan to'lovni
  //     'prepared' ga qaytarmaydi (avval 'paid' / 'applied' -> 'prepared', raw qayta yozilardi, Click'ning complete qayta urinishi -6).
  seed('S13', 'S13__2026-12', 500000);
  const a1 = await handlePrepare(prep('CT13', 'S13__2026-12', 500000, 't13a'));
  await new Promise(r => setTimeout(r, 5));
  const a2 = await handlePrepare(prep('CT13', 'S13__2026-12', 500000, 't13b'));
  ok(a1.error === 0 && a2.error === 0 && String(a2.merchant_prepare_id) === String(a1.merchant_prepare_id) && String(state.payments['click_CT13'].merchant_prepare_id) === String(a1.merchant_prepare_id),
     `R8-3 takror prepare -> o'sha merchant_prepare_id (${a1.merchant_prepare_id} / ${a2.merchant_prepare_id}), qator o'zgarmadi ★`);
  const a3 = await handleComplete(comp('CT13', 'S13__2026-12', 500000, a1.merchant_prepare_id, 0, 't13c'));
  ok(a3.error === 0 && state.invoices['S13__2026-12'].status === 'paid' && state.payments['click_CT13'].status === 'paid', 'R8-3 complete birinchi prepare id si bilan -> muvaffaqiyat, faktura «paid»');
  // kech prepare — qisman (aniq faktura) va erkin (kod bo'yicha) to'lovlar
  seed('S14', 'S14__2026-12', 500000);
  const b1 = await handlePrepare(prep('CT14', 'S14__2026-12', 200000, 't14a'));
  await handleComplete(comp('CT14', 'S14__2026-12', 200000, b1.merchant_prepare_id, 0, 't14b'));
  seed('IQ-0015', 'IQ-0015__2026-12', 500000); state.student_codes = state.student_codes || {}; state.student_codes['IQ-0015'] = { id: 'IQ-0015', code: '3FA9C21B7D0E' };
  const c1 = await handlePrepare(prep('CT15', 'IQ-0015 3FA9C21B7D0E', 500000, 't15a'));
  await handleComplete(comp('CT15', 'IQ-0015 3FA9C21B7D0E', 500000, c1.merchant_prepare_id, 0, 't15b'));
  const st14 = JSON.stringify(state.payments['click_CT14']), st15 = JSON.stringify(state.payments['click_CT15']);
  await new Promise(r => setTimeout(r, 5));
  const b2 = await handlePrepare(prep('CT14', 'S14__2026-12', 200000, 't14c')); await handlePrepare(prep('CT15', 'IQ-0015 3FA9C21B7D0E', 500000, 't15c'));
  ok(state.payments['click_CT14'].status === 'paid' && JSON.stringify(state.payments['click_CT14']) === st14 && String(b2.merchant_prepare_id) === String(b1.merchant_prepare_id),
     `R8-3 kech prepare (qisman to'langan aniq faktura) -> qator o'zgarmadi (holat ${state.payments['click_CT14'].status}) ★`);
  ok(state.payments['click_CT15'].status === 'applied' && state.payments['click_CT15'].matched === true && JSON.stringify(state.payments['click_CT15']) === st15,
     `R8-3 kech prepare (erkin, kod bo'yicha) -> «applied» qoldi, qator (raw ham) o'zgarmadi (holat ${state.payments['click_CT15'].status}) ★`);
  const b3 = await handleComplete(comp('CT14', 'S14__2026-12', 200000, b1.merchant_prepare_id, 0, 't14d'));
  ok(b3.error === 0 && Number(state.invoices['S14__2026-12'].paidAmount) === 200000, 'R8-3 Click complete qayta urinishi (asl prepare id) -> muvaffaqiyat, pul bir marta');
  // parallel ikki prepare: ikkalasi «qator yo'q» ni ko'rdi — biri yaratadi, ikkinchisi saqlangan id ni qaytaradi (ustiga yozmaydi)
  seed('S16', 'S16__2026-12', 300000);
  let d1 = null;
  state.__beforeInsert = async () => { d1 = await handlePrepare(prep('CT16', 'S16__2026-12', 300000, 't16a')); };
  const d2 = await handlePrepare(prep('CT16', 'S16__2026-12', 300000, 't16b'));
  ok(d1 && d1.error === 0 && d2.error === 0 && String(d2.merchant_prepare_id) === String(d1.merchant_prepare_id) && String(state.payments['click_CT16'].merchant_prepare_id) === String(d1.merchant_prepare_id),
     'R8-3 parallel prepare -> ikkalasi bitta merchant_prepare_id (INSERT, ustiga yozilmadi)');
  // bekor qilingan tranzaksiyaga prepare -> -9 (qator o'zgarmaydi)
  state.payments['click_CT16'].status = 'canceled';
  const d3 = await handlePrepare(prep('CT16', 'S16__2026-12', 300000, 't16c'));
  ok(d3.error === -9 && state.payments['click_CT16'].status === 'canceled', 'R8-3 bekor qilingan tranzaksiyaga takror prepare -> -9, qator o\'zgarmadi');

  // 14) Audit 2026-12-17 (R8-2): complete(error=0) va complete(error<0) POYGASI — har holat yozuvi SHARTLI (compare-and-set).
  //   (a) bekor muvaffaqiyatli complete'ning RPC'si paytida keldi (RPC hali commit bo'lmagan): avval 'canceled' + -9, keyin 'paid' bilan bosilib
  //       faktura pulsiz to'langan qolardi. Endi kechikkan complete 'canceled' ni ko'rib qo'llagan pulni qaytaradi (aniq faktura) yoki «qo'lda
  //       qaytarish» navbatiga qo'yadi (erkin / balans) va -9 qaytaradi.
  for (const [lbl, ct, sid, free] of [['aniq faktura', 'CT20', 'S20', false], ['erkin (biriktirilgan)', 'CT21', 'S21', true]]) {
    const INV = sid + '__2026-12'; seed(sid, INV, 500000);
    const pr = await handlePrepare(prep(ct, INV, 500000, 't20a'));
    if (free) Object.assign(state.payments['click_' + ct], { raw: { mode: 'freeform', via: 'phone' }, matched: true, studentId: sid });
    let rc = null;
    state.__beforeApply = async () => { rc = await handleComplete(comp(ct, INV, 500000, pr.merchant_prepare_id, -5017, 't20c')); };
    const rs = await handleComplete(comp(ct, INV, 500000, pr.merchant_prepare_id, 0, 't20b'));
    const pay = state.payments['click_' + ct], inv = state.invoices[INV];
    ok(rc && rc.error === -9 && rs.error === -9, `R8-2a [${lbl}] bekor -> -9; kechikkan muvaffaqiyatli complete ham -9 (Success EMAS) (javob: ${rs.error})`);
    ok(pay.status === 'canceled', `R8-2a [${lbl}] to'lov «canceled» qoldi ('paid'/'applied' bilan bosilmadi) ★ (holat ${pay.status})`);
    if (!free) ok(inv.status === 'pending' && Number(inv.paidAmount) === 0 && pay.raw.reversedApplied === true, `R8-2a [${lbl}] qo'llangan pul qaytarildi — faktura «pending» ★ (${inv.status}/${inv.paidAmount})`);
    else ok(pay.raw.needsManualReverse === true, `R8-2a [${lbl}] balansga qo'llangan pul — «qo'lda qaytarish» navbatida ★`);
    const rc2 = await handleComplete(comp(ct, INV, 500000, pr.merchant_prepare_id, -5017, 't20d'));
    ok(rc2.error === -9 && state.payments['click_' + ct].status === 'canceled' && (free || Number(state.invoices[INV].paidAmount) === 0),
       `R8-2a [${lbl}] bekor qayta kelsa — -9, ikki marta ayirilmaydi`);
  }
  //   (b) muvaffaqiyatli complete RPC'si commit bo'ldi, holat hali yozilmagan — shu orada bekor pulni qaytarib 'canceled' yozdi. Avval complete
  //       keyin 'paid' yozardi (tushum bor, pul qaytarilgan). Endi shartli yozuv o'tmaydi -> -9, holat 'canceled', faktura qaytarilgan.
  { seed('S22', 'S22__2026-12', 500000);
    const pr = await handlePrepare(prep('CT22', 'S22__2026-12', 500000, 't22a'));
    let rc = null;
    state.__afterApply = async () => { rc = await handleComplete(comp('CT22', 'S22__2026-12', 500000, pr.merchant_prepare_id, -5017, 't22c')); };
    const rs = await handleComplete(comp('CT22', 'S22__2026-12', 500000, pr.merchant_prepare_id, 0, 't22b'));
    const pay = state.payments['click_CT22'], inv = state.invoices['S22__2026-12'];
    ok(rc && rc.error === -9 && rs.error === -9 && pay.status === 'canceled', `R8-2b bekor (RPC commit bo'lgach) -> to'lov «canceled» qoldi, complete -9 ★ (holat ${pay.status}, javob ${rs.error})`);
    ok(inv.status === 'pending' && Number(inv.paidAmount) === 0 && pay.raw.reversedApplied === true && !pay.raw.needsManualReverse,
       `R8-2b faktura qaytarilgan, bir marta (${inv.status}/${inv.paidAmount})`); }
  //   (c) bekor posbonni o'qidi (pul hali yo'q), shu orada muvaffaqiyatli complete oxirigacha o'tdi ('paid'), keyin bekor yozdi — avval
  //       shartsiz 'canceled': faktura to'langan, to'lov bekor, belgi yo'q. Endi bekor holat o'zgarganini ko'rib, qo'llangan pulni qaytaradi.
  { seed('S23', 'S23__2026-12', 500000);
    const pr = await handlePrepare(prep('CT23', 'S23__2026-12', 500000, 't23a'));
    let rs = null;
    state.__afterGuardReads = [2, async () => { rs = await handleComplete(comp('CT23', 'S23__2026-12', 500000, pr.merchant_prepare_id, 0, 't23b')); }];
    const rc = await handleComplete(comp('CT23', 'S23__2026-12', 500000, pr.merchant_prepare_id, -5017, 't23c'));
    const pay = state.payments['click_CT23'], inv = state.invoices['S23__2026-12'];
    ok(rs && rs.error === 0 && rc.error === -9, `R8-2c muvaffaqiyatli complete (bekor o'qigandan keyin) -> 0; bekor -> -9`);
    ok(pay.status === 'canceled' && inv.status === 'pending' && Number(inv.paidAmount) === 0 && pay.raw.reversedApplied === true,
       `R8-2c bekor yakunlangan to'lovning pulini ham qaytardi — faktura to'langan qolmadi ★ (to'lov ${pay.status}, faktura ${inv.status}/${inv.paidAmount})`); }
  //   (d) ikki parallel muvaffaqiyatli complete (Click qayta yuborgan): pul bir marta, ikkalasi muvaffaqiyat, holat «paid».
  { seed('S24', 'S24__2026-12', 500000);
    const pr = await handlePrepare(prep('CT24', 'S24__2026-12', 500000, 't24a'));
    let r2 = null;
    state.__beforeApply = async () => { r2 = await handleComplete(comp('CT24', 'S24__2026-12', 500000, pr.merchant_prepare_id, 0, 't24c')); };
    const r1 = await handleComplete(comp('CT24', 'S24__2026-12', 500000, pr.merchant_prepare_id, 0, 't24b'));
    ok(r1.error === 0 && r2 && r2.error === 0 && state.payments['click_CT24'].status === 'paid' && Number(state.invoices['S24__2026-12'].paidAmount) === 500000
       && !(state.student_credit['S24'] && Number(state.student_credit['S24'].credit) > 0),
       'R8-2d ikki parallel muvaffaqiyatli complete -> ikkalasi 0, pul bir marta, «paid»'); }

  // 15) Bitta fakturaga ikki Click to'lovi prepare'dan o'tgan (yoki shu orada kassada to'langan): ikkinchisining puli ham yechilgan —
  //     complete rad etilmaydi (-4 emas), pul o'quvchi balansiga tushadi va ko'rinadi. To'langan fakturaning o'zi o'zgarmaydi.
  { seed('S25', 'S25__2026-12', 500000);
    const p1 = await handlePrepare(prep('CT25A', 'S25__2026-12', 500000)), p2 = await handlePrepare(prep('CT25B', 'S25__2026-12', 500000));
    const c1 = await handleComplete(comp('CT25A', 'S25__2026-12', 500000, p1.merchant_prepare_id));
    const inv0 = JSON.stringify(state.invoices['S25__2026-12']);
    const c2 = await handleComplete(comp('CT25B', 'S25__2026-12', 500000, p2.merchant_prepare_id));
    const row = state.payments['click_CT25B'], cr = () => Number((state.student_credit['S25'] || {}).credit) || 0;
    ok(c1.error === 0 && c2.error === 0, `15a ikkinchi to'lov complete -> 0, -4 EMAS ★ (${c1.error} / ${c2.error})`);
    ok(row.status === 'applied' && row.studentId === 'S25' && Number(row.amount) === 500000 && !!row.raw.note, `15a qator «applied», izohi bor (${row.status})`);
    ok(cr() === 500000 && JSON.stringify(state.invoices['S25__2026-12']) === inv0, `15a pul avansda (${cr()}), to'langan faktura o'zgarmadi`);
    const c3 = await handleComplete(comp('CT25B', 'S25__2026-12', 500000, p2.merchant_prepare_id));
    ok(c3.error === 0 && cr() === 500000, '15b takror complete -> 0, avans ikki marta qo\'shilmadi');
    row.status = 'prepared'; const c4 = await handleComplete(comp('CT25B', 'S25__2026-12', 500000, p2.merchant_prepare_id));
    ok(c4.error === 0 && cr() === 500000 && row.status === 'applied', `15c holat yozuvi yo'qolgach qayta urinish -> pul bir marta, «applied» (${row.status}, ${cr()})`); }
  { // boshqa oyning qarzi bor — avval o'sha yopiladi
    seed('S26', 'S26__2026-11', 300000); seed('S26', 'S26__2026-12', 500000);
    const pr = await handlePrepare(prep('CT26', 'S26__2026-12', 500000));
    Object.assign(state.invoices['S26__2026-12'], { status: 'paid', paidAmount: 500000, provider: 'cash', paidAt: '2026-12-20T09:00:00+05:00' });   // kassada
    const c = await handleComplete(comp('CT26', 'S26__2026-12', 500000, pr.merchant_prepare_id)), i = state.invoices['S26__2026-12'];
    ok(c.error === 0 && state.invoices['S26__2026-11'].status === 'paid' && Number(state.student_credit['S26'].credit) === 200000, '15d kassada to\'langan: pul boshqa oy qarziga, qolgani avansga');
    ok(i.provider === 'cash' && i.paidAt === '2026-12-20T09:00:00+05:00', '15d kassa to\'lovining kanali va sanasi saqlandi'); 
    const late = await handlePrepare(prep('CT26B', 'S26__2026-12', 500000));
    ok(late.error === -4 && !state.payments['click_CT26B'], '15e prepare to\'langan fakturaga -> -4 (pul hali yechilmagan, avvalgidek)'); }
  { // bekor poygasi: pul balansga o'tgan, holat yozilmasidan bekor keldi — birinchi to'lov yopgan faktura ochilib ketmaydi, qo'lda navbat
    seed('S27', 'S27__2026-12', 500000);
    const p1 = await handlePrepare(prep('CT27A', 'S27__2026-12', 500000)), p2 = await handlePrepare(prep('CT27B', 'S27__2026-12', 500000));
    await handleComplete(comp('CT27A', 'S27__2026-12', 500000, p1.merchant_prepare_id));
    let rc = null; state.__afterApply = async () => { rc = await handleComplete(comp('CT27B', 'S27__2026-12', 500000, p2.merchant_prepare_id, -5017)); };
    const rs = await handleComplete(comp('CT27B', 'S27__2026-12', 500000, p2.merchant_prepare_id));
    const row = state.payments['click_CT27B'];
    ok(rc.error === -9 && rs.error === -9 && row.status === 'canceled' && row.raw.needsManualReverse === true && state.invoices['S27__2026-12'].status === 'paid',
       `15f bekor poygasi -> «qo'lda qaytarish», birinchi to'lovning fakturasi to'langan qoldi (${row.status}, ${state.invoices['S27__2026-12'].status})`); }

  // 16) complete himoyasi: noto'g'ri imzo (-1) va begona merchant_prepare_id (-6) — pul qo'llanmaydi.
  { seed('S28', 'S28__2026-12', 500000);
    const pr = await handlePrepare(prep('CT28', 'S28__2026-12', 500000));
    const bad = comp('CT28', 'S28__2026-12', 500000, pr.merchant_prepare_id); bad.sign_string = '0'.repeat(32);
    ok((await handleComplete(bad)).error === -1, '16 complete noto\'g\'ri imzo -> -1');
    ok((await handleComplete(comp('CT28', 'S28__2026-12', 500000, '12345'))).error === -6, '16 complete begona prepare_id -> -6');
    ok(state.invoices['S28__2026-12'].status === 'pending' && state.payments['click_CT28'].status === 'prepared' && !state.applied_payments['CT28'], '16 pul qo\'llanmadi, qator o\'zgarmadi'); }

  // 17) Bekor so'rovi paytida posbon o'qilmadi (baza xatosi): «pul qo'llanmagan» deb taxmin qilinmaydi — xato (HTTP 500), hech narsa
  //     yozilmaydi; Click qayta yuborganda pul qaytariladi. Muvaffaqiyatli complete'da ham xuddi shunday (pul ikki marta qo'llanmasin).
  { seed('S30', 'S30__2026-12', 500000);
    const pr = await handlePrepare(prep('CT30', 'S30__2026-12', 500000));
    await handleComplete(comp('CT30', 'S30__2026-12', 500000, pr.merchant_prepare_id));
    const row = state.payments['click_CT30'], inv = state.invoices['S30__2026-12']; row.status = 'prepared';   // holat yozuvi yo'qolgan
    for (const [err, lbl] of [[-5017, 'bekor'], [0, 'complete']]) {
      state.__failGuard = 1; let thrown = null;
      try { await handleComplete(comp('CT30', 'S30__2026-12', 500000, pr.merchant_prepare_id, err)); } catch (e) { thrown = e; }
      ok(!!thrown && row.status === 'prepared' && inv.status === 'paid', `17 ${lbl}: posbon o'qilmadi -> xato, qator o'zgarmadi ★ (${row.status})`); }
    const c = await handleComplete(comp('CT30', 'S30__2026-12', 500000, pr.merchant_prepare_id, -5017));
    ok(c.error === -9 && row.status === 'canceled' && row.raw.reversedApplied === true && inv.status === 'pending' && Number(inv.paidAmount) === 0, '17 qayta kelgan bekor -> pul qaytarildi'); }

  // 18) Yakunlangan to'lovga kech bekor: javob -4, pul va holat o'zgarmaydi, qatorda belgi (birinchi vaqt saqlanadi). Qaytarilgan — -9.
  { seed('S31', 'S31__2026-12', 500000);
    const pr = await handlePrepare(prep('CT31', 'S31__2026-12', 500000)), row = state.payments['click_CT31'], inv = state.invoices['S31__2026-12'];
    await handleComplete(comp('CT31', 'S31__2026-12', 500000, pr.merchant_prepare_id));
    const inv0 = JSON.stringify(inv), ap0 = Object.keys(state.applied_payments).length;
    const c = await handleComplete(comp('CT31', 'S31__2026-12', 500000, pr.merchant_prepare_id, -5017)), at = row.raw.lateCancelAt;
    ok(c.error === -4 && row.status === 'paid' && !!at && row.raw.lateCancelError === -5017 && row.raw.mode === 'precise', `18 kech bekor -> -4, belgi yozildi ★ (${c.error}, ${at})`);
    ok(JSON.stringify(inv) === inv0 && Object.keys(state.applied_payments).length === ap0 && !row.raw.needsManualReverse, '18 pul avtomatik qaytarilmadi');
    await new Promise(r => setTimeout(r, 5));
    const c2 = await handleComplete(comp('CT31', 'S31__2026-12', 500000, pr.merchant_prepare_id, -5017));
    ok(c2.error === -4 && row.raw.lateCancelAt === at, '18 takror bekor -> -4, birinchi vaqt saqlandi');
    const c3 = await handleComplete(comp('CT31', 'S31__2026-12', 500000, pr.merchant_prepare_id));
    ok(c3.error === 0 && row.status === 'paid', '18 takror muvaffaqiyatli complete -> avvalgidek 0');
    row.status = 'reversed'; ok((await handleComplete(comp('CT31', 'S31__2026-12', 500000, pr.merchant_prepare_id, -5017))).error === -9, '18 qaytarilgan to\'lovga bekor -> -9'); }

  // 19) Complete summasi prepare'dagidan boshqa — -2, pul qo'llanmaydi, belgi; to'g'ri summa bilan qayta kelsa — odatdagidek.
  for (const [ct, sid, mti] of [['CT32', 'S32', 'S32__2026-12'], ['CT33', '', 'Sinov Nomalum Ota']]) {
    if (sid) seed(sid, mti, 3200000);
    const pr = await handlePrepare(prep(ct, mti, 100000)), row = state.payments['click_' + ct];
    const c = await handleComplete(comp(ct, mti, 3200000, pr.merchant_prepare_id));
    ok(c.error === -2 && row.status === 'prepared' && row.raw.amountMismatch.prepare === 100000 && row.raw.amountMismatch.complete === 3200000 && !state.applied_payments[ct], `19 summa boshqa (${ct}) -> -2, pul qo'llanmadi ★ (${c.error})`);
    const c2 = await handleComplete(comp(ct, mti, '100000.00', pr.merchant_prepare_id));
    ok(c2.error === 0 && row.status === (sid ? 'paid' : 'unmatched') && Number(row.amount) === 100000, `19 «100000.00» — o'sha summa -> 0 (${ct}, ${row.status})`); }

  // 20) So'rov turi (action) mos emas -> -3, hech narsa yozilmaydi; eski sign_time — faqat jurnal, rad etilmaydi.
  { seed('S34', 'S34__2026-12', 500000);
    const a = prep('CT34', 'S34__2026-12', 500000); a.action = '1'; a.sign_string = sign(a, false);
    ok((await handlePrepare(a)).error === -3 && !state.payments['click_CT34'], '20 prepare action=1 -> -3, qator yaratilmadi');
    const pr = await handlePrepare(prep('CT34', 'S34__2026-12', 500000, '2019-01-01 10:00:00'));
    ok(pr.error === 0, '20 eski sign_time -> qabul qilindi');
    const b = comp('CT34', 'S34__2026-12', 500000, pr.merchant_prepare_id); b.action = '0'; b.sign_string = sign(b, true);
    ok((await handleComplete(b)).error === -3 && state.payments['click_CT34'].status === 'prepared', '20 complete action=0 -> -3, qator o\'zgarmadi');
    const now = Date.parse('2026-12-29T12:00:00+05:00');
    ok(clickOldSign({ sign_time: '2026-12-29 11:59:00' }, now) === false && clickOldSign({ sign_time: '2026-12-27 11:59:00' }, now) === true && clickOldSign({ sign_time: 'x' }, now) === false, '20 sign_time: bir sutkadan eski — jurnalga'); }

  // 21) Tartibli to'xtash: signal kelganda boshlangan so'rov oxirigacha bajariladi va javob oladi, yangi ulanish yo'q, keyin chiqiladi (0).
  { let exitCode = null, finish = null, ended = false;
    const g = gracefulServer(async (req, res) => { await new Promise(r => { finish = r; }); ended = true; res.end('tayyor'); }, 5000, c => { exitCode = c; });
    await new Promise(r => g.server.listen(0, '127.0.0.1', r));
    const http = require('http'), port = g.server.address().port, wait = async f => { for (let i = 0; i < 200 && !f(); i++) await new Promise(r => setTimeout(r, 5)); };
    let body = null; http.get({ port, host: '127.0.0.1', agent: false }, r => { body = ''; r.on('data', d => { body += d; }); });
    await wait(() => finish); g.stop('SIGTERM');
    let refused = false; http.get({ port, host: '127.0.0.1', agent: false }, () => {}).on('error', () => { refused = true; });
    await wait(() => refused); ok(refused && exitCode === null && !ended, '21 to\'xtash signali: yangi ulanish yo\'q, boshlangan so\'rov kutiladi');
    finish(); await wait(() => exitCode !== null && body === 'tayyor');
    ok(ended && body === 'tayyor' && exitCode === 0, `21 boshlangan so'rov tugadi, javob ketdi, keyin chiqildi ★ (${exitCode})`);
    // mijoz ulanishni uzgan bo'lsa ham ish oxirigacha bajariladi
    exitCode = null; finish = null; ended = false;
    const g2 = gracefulServer(async (req, res) => { await new Promise(r => { finish = r; }); ended = true; res.end('x'); }, 5000, c => { exitCode = c; });
    await new Promise(r => g2.server.listen(0, '127.0.0.1', r));
    const rq = http.get({ port: g2.server.address().port, host: '127.0.0.1', agent: false }, () => {}); rq.on('error', () => {});
    await wait(() => finish); rq.destroy(); g2.stop('SIGTERM'); await new Promise(r => setTimeout(r, 50));
    ok(exitCode === null, '21 mijoz uzilgan — ish tugashi kutiladi'); finish(); await wait(() => exitCode !== null); ok(ended && exitCode === 0, '21 ish tugagach chiqildi');
    const src = fs.readFileSync(path.join(__dirname, 'index.cjs'), 'utf8');
    ok(/process\.on\('SIGTERM', \(\) => stop\('SIGTERM'\)\)/.test(src), '21 SIGTERM ulangan'); }

  fs.unlinkSync(CFGFILE);
  console.log('\n' + (fails ? ('❌ ' + fails + ' FAILED') : '✅ ALL PASS — to\'lov oqimi Supabase backend ustida ishlaydi'));
  process.exit(fails ? 1 : 0);
})().catch(e => { try { fs.unlinkSync(CFGFILE); } catch (_) {} console.error('ERR', e.stack || e.message); process.exit(2); });
