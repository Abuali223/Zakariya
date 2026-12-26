// fin-docs.test.mjs — «Hujjatlar» bo'limi (fin-docs.js) va oylik vedomost qog'ozi (fin-print.js payrollHtml): asl nusxa / «NUSXA» / qoralama,
//   tasdiq qadamlari va imzo qatorlari, belgini faqat server berishi (doc_print_info — ko'rish, doc_print_mark — chop etish).
//   node --test assets/js/fin-docs.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { docTitle, docState, docWho, receiptOf, defaultRange, viewDoc, printDocKind, renderDocs } from './fin-docs.js';
import { payrollHtml, payrollSigns, fixActHtml } from './fin-print.js';
import { certHtml } from './fin-cert.js';
import * as W from './fin-words.js';

const text = h => h.replace(/<style>[\s\S]*?<\/style>/g, '').replace(/<[^>]+>/g, ' ').replace(/&#39;/g, "'").replace(/\s+/g, ' ');
const S = (step, byName, at) => ({ step, byName, at });
const STEPS = [S('hr_send', 'Sinov HR', '2026-12-31T05:00:00Z'), S('submit', 'Sinov Kassir', '2026-12-31T06:00:00Z'), S('fin_ok', 'Sinov Moliyachi', '2026-12-31T07:00:00Z'), S('approve', 'Sinov Direktor', '2026-12-31T08:30:00Z')];
const LINES = [{ personId: 'IQX-2', name: 'Sinov B', gross: 2000000, deduction: 50000, subBonus: 0, advance: 0, carryIn: 0, payable: 1950000 },
  { personId: 'IQX-1', name: 'Sinov A', gross: 3000000, deduction: 0, subBonus: 100000, advance: 500000, carryIn: 0, payable: 2600000 }];
const RUN = { id: '2026-12', status: 'approved', version: 1, submittedAt: '2026-12-31T06:00:00Z' };
const ctx = o => Object.assign({ org: { nameUz: 'Sinov maktabi' }, signatories: [{ list: 2, fullName: 'Sinov Buxgalter', active: true }], steps: STEPS }, o);

test('vedomost: qatorlar ism bo‘yicha, jami, so‘z bilan, beshta imzo qatori va tizimdagi tasdiqlar', () => {
  const t = text(payrollHtml(RUN, LINES, ctx({ mark: { mode: 'original', validUntil: '2027-01-04' } }), W));
  assert.ok(t.indexOf('Sinov A') < t.indexOf('Sinov B'));
  assert.ok(t.includes('Jami: 2 xodim') && t.includes(W.fmtMoney(4550000)) && t.includes(W.sumWords(4550000, 'uz-latn')));
  for (const x of ['HR menejer', 'Tuzdi: kassir', 'Sinov Buxgalter', 'Moliya menejeri', 'Direktor', 'Sinov HR', 'Sinov Kassir']) assert.ok(t.includes(x), x);
  assert.ok(t.includes('tizimda tasdiqlagan: Sinov Moliyachi, 31.12.2026 12:00') && t.includes('tizimda tasdiqlagan: Sinov Direktor, 31.12.2026 13:30'), t);
  assert.ok(!/NUSXA|QORALAMA/.test(t) && t.includes('Asl nusxa 04.01.2027 gacha') && !t.includes('JShDS'));
});
test('vedomost: muddati o‘tgan — «NUSXA» (har sahifa boshida ham), tayyorlanmagan — «QORALAMA»; JShDS ustuni faqat bor bo‘lsa', () => {
  const c = payrollHtml(RUN, LINES, ctx({ mark: { mode: 'copy', validUntil: '2027-01-04' } }), W);
  assert.equal(text(c).split('NUSXA').length - 1, 2); assert.match(c, /<thead><tr><th class="rep"[^>]*>[^<]*NUSXA/);
  const d = text(payrollHtml(RUN, LINES.map(l => Object.assign({ pit: 1000 }, l)), ctx({ mark: { draft: true } }), W));
  assert.ok(d.includes('QORALAMA') && d.includes('imzolanmaydi') && d.includes('JShDS'));
});
test('vedomost: karta qismi bor bo‘lsa — «Kartaga» va «Naqd» ustunlari va jami (egasi, 2026-12-26); yo‘q bo‘lsa — avvalgi ko‘rinish', () => {
  const L = [{ personId: 'IQX-1', name: 'Sinov A', gross: 10000000, payable: 10000000, cardDue: 6000000 }, { personId: 'IQX-2', name: 'Sinov B', gross: 3000000, payable: 3000000, cardDue: 0 }];
  const h = payrollHtml(RUN, L, ctx({ mark: { mode: 'original' } }), W), t = text(h);
  assert.ok(t.includes('To‘lanadigan Kartaga Naqd Imzo'), t);
  assert.ok(t.includes(`${W.fmtMoney(10000000)} ${W.fmtMoney(6000000)} ${W.fmtMoney(4000000)}`) && t.includes(`${W.fmtMoney(13000000)} ${W.fmtMoney(6000000)} ${W.fmtMoney(7000000)}`), t);
  assert.ok(/Shundan:? kartaga 6 000 000=00 so‘m \(bank orqali\), naqd 7 000 000=00 so‘m \(kassadan\)/.test(t.replace(/\u00a0/g, ' ')), t);
  const th = h.match(/<thead>[\s\S]*?<\/thead>/)[0].split('<tr>')[2].match(/<th>/g).length, td = h.match(/<tr class="tot">[\s\S]*?<\/tr>/)[0].match(/<td/g).length;
  assert.equal(th, td); assert.equal(th, (h.match(/<col[ >]/g) || []).length);
  assert.ok(!/Kartaga|Shundan/.test(text(payrollHtml(RUN, LINES, ctx({ mark: { mode: 'original' } }), W))));
});
test('payrollSigns: faqat shu versiya tasdiqlari; qaytarilgandan keyingi vedomostda eski tasdiq chiqmaydi', () => {
  const ret = [...STEPS.slice(0, 3), S('return', 'Sinov Direktor', 'x')];
  assert.deepEqual([payrollSigns(ret).fin, payrollSigns(ret).director, payrollSigns(ret).cashier], [null, null, null]);
  const again = [...ret, S('submit', 'Kassir 2', 'y')];
  assert.equal(payrollSigns(again).cashier.byName, 'Kassir 2'); assert.equal(payrollSigns(again).fin, null); assert.equal(payrollSigns(again).hr.byName, 'Sinov HR');
  assert.deepEqual(payrollSigns([]), { hr: null, cashier: null, fin: null, director: null });
});
test('xodim ismidagi HTML zararsiz', () => assert.ok(!payrollHtml(RUN, [{ name: '<img src=x>', personId: '1', payable: 1 }], ctx({}), W).includes('<img')));

test('ro‘yxat matnlari: nom, holat, varaqa, davr', () => {
  assert.equal(docTitle({ kind: 'payroll', id: '2026-12' }), 'Oylik maosh vedomosti — dekabr 2026');
  assert.equal(docTitle({ kind: 'doc', sub: 'KO1', series: 'KO1', no: '15' }), 'Kirim orderi K-15');
  assert.equal(docTitle({ kind: 'doc', sub: 'ACT', series: 'ADV', no: '3' }), 'Avans hisoboti A-3');
  assert.equal(docTitle({ kind: 'fix', no: '2' }), 'Qayta tasnif dalolatnomasi QT-2');
  assert.deepEqual(docState({ mode: 'original', validUntil: '2026-12-26' }), { copy: false, label: 'Asl nusxa', hint: '26.12.2026 gacha' });
  assert.equal(docState({ mode: 'copy', validUntil: '2026-12-26' }).copy, true);
  assert.equal(docWho({ who: 'A', note: 'A' }), 'A');
  const r = receiptOf({ kind: 'salary', id: 'sp_1', who: 'Sinov A', amount: 5, day: '2026-12-24' });
  assert.deepEqual([r.docKind, r.docId, r.who, r.amount, r.period], ['salary', 'sp_1', 'Sinov A', 5, '2026-12']);
  assert.deepEqual(defaultRange('2026-12-31'), { from: '2026-12-01', to: '2026-12-31' });
});
test('belgi boshqa shakllarda ham: qayta tasnif va ma’lumotnoma', () => {
  const fx = m => text(fixActHtml({ id: 'f', no: 1, status: 'approved', before: {}, after: {} }, { org: {}, mark: { mode: m } }, W));
  assert.ok(fx('copy').includes('NUSXA') && !fx('original').includes('NUSXA'));
  const ct = m => text(certHtml({ kind: 'parent', status: 'active', data: { months: {} }, org: { nameUz: 'S' } }, { W, mode: m }));
  assert.ok(ct('copy').includes('NUSXA') && !ct('original').includes('NUSXA'));
});

// Soxta sahifa: element — tugma va oyna uchun yetarli minimal obyekt
function fake(rpc) {
  const els = {}, log = [], out = { printed: [], receipts: [], toasts: [] };
  const mods = { 'fin-print': import('./fin-print.js'), 'fin-words': import('./fin-words.js') };
  const C = { $: s => (els[s] = els[s] || { isConnected: true, innerHTML: '', value: '' }), esc: s => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;'),
    rpc: async (fn, a) => { log.push(fn); return rpc(fn, a); }, finMod: n => mods[n], latinPrint: h => h, printHTML: h => out.printed.push(h), printReceipt: async r => out.receipts.push(r),
    payrollInfo: async () => ({ run: RUN, lines: LINES }), openModal() {}, closeModal() {}, toast: m => out.toasts.push(m) };
  return { C, els, log, out };
}
const srv = (info, refs) => async fn => { if (fn === 'payroll_flow') return { ok: true, steps: STEPS }; if (fn === 'kassa_refs') { if (refs === false) throw new Error('Ruxsat yo‘q'); return { org: { nameUz: 'Sinov maktabi' }, signatories: [] }; }
  if (fn === 'doc_print_info' || fn === 'doc_print_mark') return info; throw new Error(fn); };
test('ko‘rish jurnalga yozilmaydi; chop etish — doc_print_mark; HR (kassa ma’lumotnomasi yopiq) — sukut maktab nomi', async () => {
  const v = fake(srv({ ok: true, mode: 'copy', validUntil: '2027-01-04' }, false));
  await viewDoc(v.C, 'payroll', '2026-12');
  assert.ok(!v.log.includes('doc_print_mark') && v.els['#fd-frame'].srcdoc.includes('NUSXA') && v.els['#fd-frame'].srcdoc.includes('Iqror Academy'));
  assert.match(v.els['#modal'].innerHTML, /sandbox=""/);
  await printDocKind(v.C, 'payroll', '2026-12');
  assert.ok(v.log.includes('doc_print_mark') && v.out.printed[0].includes('NUSXA'));
});
test('tayyorlanmagan / qaytarilgan vedomost — qoralama, chop etish jurnaliga yozilmaydi', async () => {
  const v = fake(srv({ ok: false, reason: 'not_issued' }));
  await printDocKind(v.C, 'payroll', '2026-12');
  assert.ok(!v.log.includes('doc_print_mark') && v.out.printed[0].includes('QORALAMA'));
});
test('varaqa (maosh, avans, xarajat) — chek chop etish yo‘li, hujjat raqami bilan', async () => {
  const v = fake(srv({}));
  await printDocKind(v.C, 'advance', 'adv_1', { who: 'Sinov', amount: 10 });
  assert.deepEqual([v.out.receipts[0].docKind, v.out.receipts[0].docId], ['advance', 'adv_1']);
});
test('bo‘lim: ro‘yxat, zararsiz matn, «nechtadan nechtasi»; xato — bo‘limda', async () => {
  const v = fake(async () => ({ ok: true, total: 5, kinds: ['doc'], rows: [{ kind: 'doc', id: 'd1', sub: 'KO2', series: 'KO2', no: '7', who: '<b>x', amount: 1000, mode: 'copy', validUntil: '2026-12-20', issuedOn: '2026-12-18', prints: 2 }] }));
  await renderDocs(v.C);
  const h = v.els['#fd-out'].innerHTML;
  assert.ok(h.includes('Chiqim orderi Ch-7') && h.includes('Nusxasi beriladi') && h.includes('&lt;b>x') && h.includes('5 ta hujjatdan 1 tasi') && h.includes('2 marta chop etilgan'));
  const w = fake(async () => { throw new Error('Ruxsat yo‘q'); }); await renderDocs(w.C); assert.ok(w.els['#fd-out'].innerHTML.includes('Ruxsat yo‘q'));
});
test('admin.html: varaqa belgisi serverdan, «Hujjatlar» faqat 66-relizdan', () => {
  const A = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
  assert.match(A, /rpc\('doc_print_mark',\{ p_kind:r\.docKind, p_id:String\(r\.docId\) \}\)/);
  assert.match(A, /function docsTabOk\(\)\{ return !!KASSA\.on && Number\(KASSA\.ver\)>=66/);
  for (const k of ['salary', 'expense', 'advance']) assert.ok(A.includes(`docKind:'${k}'`), k);
});
