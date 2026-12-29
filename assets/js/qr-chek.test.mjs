// qr-chek.test.mjs — to'lovchiga QR kodli «TO'LOV CHEKI» kassa ishga tushgach ham chiqadi (egasi, 2026-12-27; reliz 74; SESSIYA §158):
//   to'lov paytida va keyin, naqd / bank / terminal / Click; «Fiskal chek emas» yozuvi; naqdda kirim orderi ham qoladi; navbatdagi
//   (serverga o'tmagan) to'lovga chek berilmaydi. admin.html dagi HAQIQIY funksiyalar ishlaydi.   node --test assets/js/qr-chek.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const cut = (a, b) => { const i = ADM.indexOf(a), j = ADM.indexOf(b, i + 1); assert.ok(i >= 0 && j > i, 'topilmadi: ' + a); return ADM.slice(i, j); };
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const som = v => String(Math.round(Number(v) || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + ' so‘m';
const tick = async () => { for (let i = 0; i < 5; i++) await new Promise(r => setImmediate(r)); };   // chop etish kutilmaydi (fonda)
const LBL = cut('const PROV_LBL = {', '\n'), DAYS = cut('function tkDay(v){', '\nfunction isCashPay'), PDAY = cut('function payDay(p){', '\n// F3.1');
const LAT = cut('/* PRINT-LATIN:BEGIN', '/* PRINT-LATIN:END');

// Chek tanlash oynasi va chop etish: soxta modal (tugmalar data-… bo'yicha), soxta popup, soxta to'lov yozuvlari
function picker({ live = true, pays = [], readFail = false } = {}) {
  const out = [], toasts = [], ko1 = [], btns = {};
  const modal = { innerHTML: '', querySelectorAll(sel) { const at = sel.slice(1, -1); return btns[at] = [...modal.innerHTML.matchAll(new RegExp(at + '="(\\d+)"', 'g'))].map(m => ({ dataset: { [at.slice(5)]: m[1] } })); } };
  const state = { opened: 0, closed: 0 }, ctl = {};
  const c = vm.createContext({ KASSA: { live, on: live, ver: 73 }, console, Date, esc, fmtSom: som, db: {}, collection: () => 0, query: () => 0, where: () => 0,
    getDocs: async () => { if (readFail) throw new Error('tarmoq'); return { docs: pays.map((p, i) => ({ id: p._id || 'p' + i, data: () => p })) }; },
    loadReceiptCfg: async () => ({ width: 80, socialUrl: 'https://misol.test/x' }), qrDataUrl: async t => 'data:image/gif;base64,QR_' + t,
    toast: (m, bad) => toasts.push((bad ? '!' : '') + m), window: { open: () => ({ document: { write: h => out.push(h), close() {} }, focus() {}, print() {} }) }, setTimeout: () => 0,
    finMod: async () => ({ printDocById: async (_, id) => ko1.push(id) }), finCtx: () => ({}), rpc: async () => { throw new Error('chaqirilmasin'); }, errMsg: String,
    $: s => s === '#modal' ? modal : (ctl[s] || (ctl[s] = {})), openModal: () => { state.opened++; }, closeModal() { state.closed++; } });
  vm.runInContext(LAT.slice(LAT.indexOf('\n')) + '\n' + LBL + '\n' + DAYS + '\n' + PDAY + '\n' + cut('async function openReceiptPicker(rr, who, opts){', '\n/* ---- Modal utils ---- */') + '\n;this.open_ = openReceiptPicker; this.print_ = printReceipt;', c);
  return { out, toasts, ko1, btns, modal, state, ctl, stu: async o => { await c.open_({ studentId: 'IQ-9001' }, 'Sinov O‘quvchi', o); await tick(); }, open: async () => { await c.open_({ studentId: 'IQ-9001', month: '2026-12', status: 'paid', amount: 900000, provider: 'cash' }, 'Sinov O‘quvchi'); await tick(); }, print: c.print_ };
}
const pay = (provider, amount, day, x) => Object.assign({ studentId: 'IQ-9001', provider, amount, status: 'applied', createdAt: day + 'T07:00:00Z', raw: { manual: true, date: day } }, x);
const chekOk = (h, sum, usul, day) => { for (const s of ['TO‘LOV CHEKI', 'Sinov O‘quvchi', som(sum), `>${usul}<`, day, 'QR_https://misol.test/x', '>Fiskal chek emas<']) assert.ok(h.includes(s), s + '\n' + h.slice(-900)); assert.ok(!h.includes('NUSXA')); };

test('keyin: naqdsiz yagona to‘lov (bank, terminal, Click) — chek darhol chiqadi', async () => {
  for (const [pv, usul] of [['bank', 'Bank'], ['terminal', 'Terminal'], ['click', 'Click']]) {
    const s = picker({ pays: [pay(pv, 700000, '2026-12-24')] }); await s.open();
    assert.equal(s.out.length, 1, pv); chekOk(s.out[0], 700000, usul, '2026-12-24'); assert.deepEqual([s.toasts, s.state.opened], [[], 0]);
  }
});
test('keyin: naqd to‘lov (kassa orderi bor) — bitta bo‘lsa ham ikkala qog‘oz taklif qilinadi', async () => {
  const s = picker({ pays: [pay('cash', 900000, '2026-12-25', { cashDocId: 'doc1' })] }); await s.open();
  assert.equal(s.state.opened, 1); assert.equal(s.out.length, 0); assert.ok(s.modal.innerHTML.includes('Kirim orderi') && s.modal.innerHTML.includes('🧾 Chek<'));
  s.btns['data-rcpt'][0].onclick(); await tick(); chekOk(s.out[0], 900000, 'Naqd', '2026-12-25'); assert.deepEqual(s.ko1, []);
  await s.btns['data-ko1'][0].onclick(); assert.deepEqual(s.ko1, ['doc1']); assert.equal(s.out.length, 1);
});
test('keyin: bir necha to‘lov — har biriga o‘z cheki; bekor / qaytarilgan / avans ko‘chirish ro‘yxatda yo‘q; o‘zaro hisobda faqat dalolatnoma', async () => {
  const s = picker({ pays: [pay('cash', 500000, '2026-12-25', { cashDocId: 'doc2' }), pay('bank', 300000, '2026-12-20'), pay('offset', 200000, '2026-12-18', { cashDocId: 'doc3' }),
    pay('cash', 111000, '2026-12-19', { status: 'canceled', cashDocId: 'x1' }), pay('cash', 222000, '2026-12-19', { status: 'refunded' }), pay('click', 333000, '2026-12-19', { status: 'reversed' }), pay('reattr', 444000, '2026-12-19')] });
  await s.open();
  assert.deepEqual([s.btns['data-rcpt'].map(b => b.dataset.rcpt), s.btns['data-ko1'].map(b => b.dataset.ko1)], [['0', '1'], ['0', '2']]);
  for (const no of ['111 000', '222 000', '333 000', '444 000', 'chek berilmaydi']) assert.ok(!s.modal.innerHTML.includes(no), no);
  assert.ok(s.modal.innerHTML.includes('Dalolatnoma'));
  s.btns['data-rcpt'][1].onclick(); await tick(); chekOk(s.out[0], 300000, 'Bank', '2026-12-20');
});
test('keyin: eski sanali tushum — o‘z kuni va oyi bilan', async () => {
  const s = picker({ pays: [pay('cash', 400000, '2026-09-10', { createdAt: '2026-12-24T10:00:00Z', receivedAt: '2026-09-10T07:00:00Z', raw: { manual: true, date: '2026-09-10', forPeriod: '2026-09' } })] }); await s.open();
  chekOk(s.out[0], 400000, 'Naqd', '2026-09-10'); assert.ok(s.out[0].includes('Sentabr 2026'));
});
test('keyin: to‘lovlar o‘qilmasa yoki alohida yozuv bo‘lmasa — umumiy summa va bugungi sana bilan chek chiqmaydi', async () => {
  for (const o of [{ readFail: true }, { readFail: true, live: false }, { pays: [] }]) { const s = picker(o); await s.open(); assert.equal(s.out.length, 0); assert.equal(s.toasts.length, 1); assert.ok(s.toasts[0][0] === '!'); }
});
test('kassa ishga tushmagan — avvalgidek: yagona naqd to‘lov cheki darhol; to‘lov yozuvi yo‘q bo‘lsa — eski zaxira', async () => {
  let s = picker({ live: false, pays: [pay('cash', 900000, '2026-12-01')] }); await s.open(); chekOk(s.out[0], 900000, 'Naqd', '2026-12-01');
  s = picker({ live: false }); await s.open(); assert.equal(s.out.length, 1);
});
test('xarajat varaqasi — «Fiskal chek emas — ichki hujjat», o‘zgarmagan', async () => {
  const s = picker(); await s.print({ kind: 'expense', who: 'Sinov Xodim', amount: 5000, date: '2026-12-25' });
  assert.ok(s.out[0].includes('XARAJAT CHEKI') && s.out[0].includes('Fiskal chek emas — ichki hujjat'));
});

// To'lov paytidagi natija oynasi: finishUI va matnlar — admin.html dan
function done({ kLive = true, preLive = false, method = 'cash', kassa = null, view }) {
  const els = {}, printed = [], ko1 = [];
  const $ = s => { if (s === '#modal') return els.modal || (els.modal = { innerHTML: '' }); const id = s.slice(1); return els.modal && els.modal.innerHTML.includes(`id="${id}"`) ? (els[id] || (els[id] = {})) : null; };
  const c = vm.createContext({ kLive, preLive, method, nm: 'Sinov O‘quvchi', amount: 900000, period: '', receiptPeriod: 'Dekabr 2026', date: '2026-12-27', methLbl: ({ cash: 'Naqd', bank: 'Bank o‘tkazmasi', terminal: 'Terminal' })[method],
    item: { payId: 'man_1', ts: Date.parse('2026-12-27T08:00:00Z') }, _obResults: new Map(kassa ? [['man_1', { day: '2026-12-27', kassa }]] : [['man_1', { day: '2026-12-27' }]]), esc, fmtSom: som, $, rpDone() {}, toast() {}, navigator: { onLine: false }, own: () => true, phase: 2,
    printReceipt: r => printed.push(r), finMod: async () => ({ printDocById: async (_, id) => ko1.push(id) }), finCtx: () => ({}), Date });
  vm.runInContext(DAYS + '\n' + PDAY + '\n' + cut('    const doReceipt=()=>{', "    // 1) AVVAL outbox'ga durdmli yozamiz. obAdd=false") + `\n;(${view})(finishUI, okBody, queuedBody);`, c);
  return { html: els.modal.innerHTML, els, printed, ko1 };
}
const OK = '(f, ok) => f("ok", ok)', QUEUED = cut("finishUI('⏳ To‘lov navbatga qo‘yildi'", '; }').replace(/^finishUI/, 'f').replace('queuedBody', 'q');
test('to‘lov paytida: naqd — kirim orderi VA chek; bank / terminal — chek', async () => {
  let s = done({ kassa: { docId: 'd9', no: 7, day: '2026-12-27' }, view: OK });
  assert.ok(s.els['rp-print'] && s.els['rp-ko1'] && s.html.includes('fiskal cheki') && s.html.includes('Kassa kirim orderi № 7'));
  s.els['rp-print'].onclick(); await s.els['rp-ko1'].onclick();
  assert.equal(JSON.stringify(s.printed), JSON.stringify([{ kind: 'income', who: 'Sinov O‘quvchi', amount: 900000, reason: 'To‘lov', period: 'Dekabr 2026', method: 'Naqd', date: '2026-12-27' }])); assert.deepEqual(s.ko1, ['d9']);
  for (const m of ['bank', 'terminal']) { s = done({ method: m, view: OK }); assert.ok(s.els['rp-print'] && !s.els['rp-ko1'] && s.html.includes('QR kodli chek'), m); s.els['rp-print'].onclick(); assert.equal(s.printed.length, 1); }
  s = done({ preLive: true, view: OK }); assert.ok(s.els['rp-print'] && !s.els['rp-ko1']);
});
test('to‘lov paytida: navbatda (serverga o‘tmagan) — kassa ishlayotganda chek yo‘q va keyin qayerdan chiqishi yozilgan; kassasiz — avvalgidek', () => {
  const v = `(f, ok, q) => ${QUEUED}`;
  let s = done({ view: v }); assert.ok(!s.els['rp-print'] && s.html.includes('NKM') && s.html.includes('QR kodli chek yozuv o‘tgach'), s.html);
  s = done({ kLive: false, view: v }); assert.ok(s.els['rp-print'] && s.html.includes('Chekni hozir ham chiqarishingiz mumkin'));
  assert.ok(/finishUI\('⚠️ To‘lov o‘tkazilmadi — navbatda',[^\n]*, !kLive\); \}/.test(ADM), 'server qabul qilmagan yozuvga ham chek yo‘q');
});

// «O'quvchilar» bo'limi (egasi, 2026-12-27; reliz 75; SESSIYA §159): faqat { studentId } bilan, hisob-faktura qatorisiz
test('o‘quvchi bo‘limidan: chek o‘sha yozuvdan; oy faqat to‘lovda yozilgani; yozuv yo‘q bo‘lsa (kassasiz ham) nol summali chek chiqmaydi', async () => {
  let s = picker({ pays: [pay('bank', 700000, '2026-12-24', { raw: { manual: true, date: '2026-12-24', forPeriod: '2026-12' } })] }); await s.stu(); chekOk(s.out[0], 700000, 'Bank', '2026-12-24'); assert.ok(s.out[0].includes('Dekabr 2026'));
  s = picker({ pays: [pay('click', 700000, '2026-12-24')] }); await s.stu(); chekOk(s.out[0], 700000, 'Click', '2026-12-24'); assert.ok(!s.out[0].includes('<td>Oy</td>') && !s.out[0].includes('undefined'));
  for (const live of [true, false]) { s = picker({ live }); await s.stu(); assert.deepEqual([s.out.length, s.toasts.length], [0, 1]); }
});
test('ma’lumotnomadan: tanlash oynasi yopilganda (× va «Yopish») o‘quvchi kartasi qayta ochiladi; «To‘lovlar»dan — faqat yopiladi', async () => {
  const s = picker({ pays: [pay('cash', 900000, '2026-12-25', { cashDocId: 'doc1' })] }); let back = 0;
  await s.stu({ onDone: () => back++ }); s.ctl['#m-x'].onclick(); s.ctl['#m-cancel'].onclick(); assert.deepEqual([back, s.state.closed], [2, 2]);
  await s.open(); s.ctl['#m-x'].onclick(); assert.deepEqual([back, s.state.closed], [2, 3]);
});
test('chek tugmasi faqat «To‘lovlar»da chek chiqara oladigan rollarda (qabulxona, O‘IBDO‘, buxgalter — yo‘q); ro‘yxat va ma’lumotnomaga ulangan', () => {
  const src = cut('function canPayRole(){', '\n'), can = (role, isAdmin) => vm.runInNewContext(src + ';canPayRole()', { SESSION: { role, isAdmin: !!isAdmin } });
  assert.deepEqual(['kassir', 'finance_mgr', 'treasurer'].map(r => can(r)), [true, true, true]); assert.equal(can('director', true), true);
  assert.deepEqual(['reception', 'zavuch', 'accountant', 'teacher', 'kurator', 'marketing_mgr', 'nurse', 'hr', ''].map(r => can(r)), Array(9).fill(false));
  const tabs = vm.runInNewContext(cut('const ROLE_TABS = {', '\n// PKG-11') + ';ROLE_TABS', {});
  assert.deepEqual(Object.keys(tabs).filter(r => tabs[r].includes('payments')).sort(), ['finance_mgr', 'kassir', 'treasurer'], '«To‘lovlar» bo‘limi bor rollar o‘zgarsa — canPayRole ham');
  // tugma va uning ishlovchisi: ro'yxat qatori (haqiqiy ifodalar), ma'lumotnoma pastki qatori
  const row = canChek => vm.runInNewContext('`' + cut("${canChek?`<button class=\"btn sm ghost2\" data-stuchek", '${canNote?') + '`', { canChek, r: { _id: 'st"1' }, esc });
  assert.ok(row(true).includes('data-stuchek="st&quot;1"') && row(true).includes('🧾')); assert.equal(row(false), '');
  assert.ok(ADM.includes('const canChek = canPayRole();') && ADM.includes('const canPay = canPayRole();'));
  assert.ok(/querySelectorAll\('\[data-stuchek\]'\)[^\n]*openReceiptPicker\(\{ studentId:String\(r\.studentId\|\|r\._id\) \}, r\.name\|\|''\)/.test(ADM));
  assert.ok(/\$\{canPay\?`<button[^\n]*id="rep-pay"[^`]*id="rep-chek"[^`]*`:/.test(ADM) && /\$\('#rep-chek'\)\.onclick=\(\)=>openReceiptPicker\([^\n]*onDone:\(\)=>openStudentReport\(sid, row\)/.test(ADM));
});
