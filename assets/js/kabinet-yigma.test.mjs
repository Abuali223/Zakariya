// kabinet-yigma.test.mjs — ota-ona kabineti (index.html, reliz 70):
//   1) «To'lovlar» va «Ustozlarga baho» yopiq turadi, bitta bosishda ochiladi; qayta chizilganda ochig'i yopilib qolmaydi.
//   2) Yopiq «To'lovlar» qatori (kabPaySum) to'lanmagan oyni hech qachon yashirmaydi: joriy oy holati va qarz, kartalar bilan bir xil hisobda.
//   3) Chat kartasi farzandlar ostida, doim ko'rinadi; yuklanmasa — sababi va «Qayta urinish».
//   4) Kabinet serverga «oila ko'rinishi» (p_family) bilan boradi, panel — usiz; xona bo'lmasa — rost sababi.
//   Ma'lumotlar to'qima.   node --test assets/js/kabinet-yigma.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const IDX = readFileSync(new URL('../../index.html', import.meta.url), 'utf8'), C = readFileSync(new URL('./chat.js', import.meta.url), 'utf8');
const SQL = readFileSync(new URL('../../migration/chat.sql', import.meta.url), 'utf8');
function fnSrc(name) {
  const L = IDX.split('\n'), i = L.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`));
  assert.ok(i >= 0, name + ' topilmadi'); const out = [L[i]];
  if (/\}\s*$/.test(L[i]) && !/\{\s*$/.test(L[i])) return L[i];
  for (let j = i + 1; j < L.length; j++) { out.push(L[j]); if (L[j].startsWith('}')) break; }
  return out.join('\n');
}
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const MO = ['', 'Yanvar', 'Fevral', 'Mart', 'Aprel', 'May', 'Iyun', 'Iyul', 'Avgust', 'Sentabr', 'Oktabr', 'Noyabr', 'Dekabr'];
const opt = (tday, isRu = false) => ({ isRu, tday, som: 'so‘m', fmt: n => String(n), moLabel: m => `${MO[Number(String(m).slice(5, 7))]} ${String(m).slice(0, 4)}` });
const pay = vm.runInNewContext(fnSrc('kabPaySum') + ';kabPaySum', { esc });
const txt = h => h.replace(/<\/span><span[^>]*>/g, ' | ').replace(/<[^>]+>/g, '');
const inv = (month, status, amount = 100, paidAmount = status === 'paid' ? amount : 0) => ({ month, status, amount, paidAmount });

test('yopiq to‘lov qatori: joriy oy — to‘landi / to‘lanadi / qisman / muddati o‘tgan / hisob yo‘q', () => {
  assert.equal(txt(pay([inv('2030-03', 'paid')], 0, opt('2030-03-20'))), 'Mart 2030: ✓ to‘landi');
  assert.equal(txt(pay([inv('2030-03', 'pending')], 0, opt('2030-03-10'))), 'Mart 2030: 100 so‘m to‘lanadi, 10.03 gacha');
  assert.equal(txt(pay([inv('2030-03', 'partial', 100, 30)], 0, opt('2030-03-05'))), 'Mart 2030: 70 so‘m qoldi, 10.03 gacha');
  const late = pay([inv('2030-03', 'partial', 100, 30)], 0, opt('2030-03-11'));
  assert.equal(txt(late), 'Mart 2030: 70 so‘m qoldi, muddati o‘tgan'); assert.match(late, /class="kp bad"/);
  assert.equal(txt(pay([inv('2030-02', 'paid')], 0, opt('2030-03-20'))), 'Mart 2030: hisob hali yo‘q');
});
test('yopiq to‘lov qatori: eski oylar qarzi va noma’lum oy yashirinmaydi; avans ko‘rinadi', () => {
  const h = pay([inv('2030-03', 'paid'), inv('2030-02', 'pending'), inv('2030-01', 'partial', 100, 40)], 25, opt('2030-03-05'));
  assert.equal(txt(h), 'Mart 2030: ✓ to‘landi | Qarz: 2 oy, 160 so‘m | Avans: 25 so‘m'); assert.match(h, /class="kp bad">Qarz/);
  assert.match(txt(pay([inv('2030-01', 'pending')], 0, opt('2030-03-05'))), /Qarz: Yanvar 2030, 100 so‘m/);
  assert.match(txt(pay([inv('', 'pending')], 0, opt('2030-03-05'))), /To‘lov kutilmoqda: 1 oy, 100 so‘m/);
  assert.match(txt(pay([inv('2030-04', 'pending')], 0, opt('2030-03-05'))), /To‘lov kutilmoqda: Aprel 2030, 100 so‘m/);
  assert.match(txt(pay([inv('2030-03', 'pending'), inv('2030-02', 'pending')], 0, opt('2030-03-15', true))), /осталось 100 so‘m, срок прошёл \| Долг: Fevral 2030, 100/);
});
test('yopiq qator: holat bilan muddat qoidasi kartadagi bilan bir xil (10-sana), hech bir ochiq faktura tushib qolmaydi', () => {
  const R = fnSrc('renderKabInvoices');
  assert.match(R, /overdue=okMo && !paid && \(mo<tday\.slice\(0,7\) \|\| \(mo===tday\.slice\(0,7\) && Number\(tday\.slice\(8,10\)\)>10\)\)/);
  assert.match(R, /rem=Math\.max\(0,amt-paidA\)/);
  const nums = h => (txt(h).match(/(\d+) so‘m/g) || []).reduce((a, x) => a + parseInt(x, 10), 0);
  let seed = 7; const rnd = n => (seed = (seed * 1103515245 + 12345) % 2147483648) % n;
  for (let k = 0; k < 300; k++) {
    const list = Array.from({ length: 1 + rnd(7) }, () => { const st = ['paid', 'pending', 'partial'][rnd(3)], a = 10 + rnd(90); return inv(rnd(9) ? `2030-0${1 + rnd(6)}` : '', st, a, st === 'paid' ? a : st === 'partial' ? 1 + rnd(9) : 0); });
    const tday = `2030-03-${10 + rnd(2)}`, h = pay(list, 0, opt(tday)), open = list.filter(i => i.status !== 'paid');
    assert.equal(nums(h), open.reduce((s, i) => s + i.amount - i.paidAmount, 0));
    const over = open.some(i => i.month && (i.month < '2030-03' || (i.month === '2030-03' && tday > '2030-03-10')));
    assert.equal(/kp bad/.test(h), over);
  }
});
function foldCtx() {
  let uid = 'U1', click = null;
  const ctx = vm.createContext({ esc, _chatUI: null, document: { addEventListener: (n, f) => { click = f; } }, window: { IqrorAuth: { getUser: () => (uid ? { uid } : null) } } });
  vm.runInContext(`let _kabOpen={ who:'' };\n${['kabOpen', 'kabFold', 'kabFoldToggle'].map(fnSrc).join('\n')}\nthis.f=kabFold; this.t=kabFoldToggle;`, ctx);
  const btn = key => { const on = /aria-expanded="true"/.test(ctx.f(key, '', '', '')); const body = { hidden: !on }, card = { dataset: { fold: key }, querySelector: () => body };
    const a = { 'aria-expanded': String(on) }; return { body, closest: () => card, getAttribute: k => a[k], setAttribute: (k, v) => { a[k] = v; } }; };
  return { ctx, btn, as: x => { uid = x; }, open: k => /aria-expanded="true"/.test(ctx.f(k, '', '', 'B')) && !/ hidden>/.test(ctx.f(k, '', '', 'B')) };
}
test('yig‘iladigan bo‘lim: boshida yopiq, bir bosishda ochiladi, qayta chizilganda ochiq qoladi, boshqa hisobda yopiq', () => {
  const x = foldCtx(); for (const k of ['pay', 'rate', 'chat']) assert.equal(x.open(k), false);
  const b = x.btn('pay'); x.ctx.t(b); assert.equal(b.body.hidden, false); assert.equal(b.getAttribute('aria-expanded'), 'true');
  assert.equal(x.open('pay'), true); assert.equal(x.open('rate'), false);
  x.as('U2'); assert.equal(x.open('pay'), false); x.as('U1'); assert.equal(x.open('pay'), false);
});
test('to‘lov o‘qilmasa — yig‘ilmaydi, xato ochiq turadi («qarz yo‘q» deyilmaydi)', () => {
  const R = fnSrc('renderKabInvoices'), e = R.slice(R.indexOf('if(invs===null)')).split('\n')[0];
  assert.match(e, /yuklab bo‘lmadi/); assert.doesNotMatch(e, /kabFold/); assert.match(R, /kabFold\('pay'/); assert.match(fnSrc('renderKabRating'), /kabFold\('rate'/);
});
test('chat kartasi farzandlar ostida, avtobus va batafsil bo‘limdan oldin; xatoda «Qayta urinish»', () => {
  const K = fnSrc('renderKabinet'), a = K.indexOf('<div id="kab-chat">'); assert.equal(K.split('id="kab-chat"').length, 2);
  assert.ok(a > 0 && a < K.indexOf('id="kab-bus"') && a < K.indexOf('id="kab-detail"'));
  const R = fnSrc('renderKabChat'); assert.match(R, /t\.kab_chat_retry/); assert.match(R, /_chatTry\+\+; renderKabChat\(s\)/); assert.match(R, /if\(i\.err\) return fail\(i\.err\)/);
});
test('matnlar ikkala tilda bor', () => {
  for (const k of ['kab_chat_title', 'kab_chat_sub', 'kab_chat_new', 'kab_chat_load', 'kab_chat_bad', 'kab_chat_bad2', 'kab_chat_retry', 'rate_sum', 'rate_sum0'])
    assert.equal(IDX.match(new RegExp(`\\b${k}:["']`, "g")).length, 2, k);
  for (const k of ['noRoomsK', 'noKid', 'parOff', 'offlineLoad']) assert.equal(C.split(` ${k}: '`).length - 1, 2, k);
});
test('kabinet serverga oila ko‘rinishi bilan boradi, panel — usiz; baza — bitta nusxa, rol o‘rniga farzand', () => {
  assert.match(C, /const famP = fam \? \{ p_family: true \} : \{\}/);
  assert.match(C, /ctx\.rpc\('chat_rooms', \{ \.\.\.famP \}\)/); assert.match(C, /p_student: c\.studentId \|\| null, \.\.\.famP/);
  for (const f of ['chat_hide', 'chat_report']) assert.match(C, new RegExp(`ctx\\.rpc\\('${f}', \\{[^}]*\\.\\.\\.famP`), f);
  for (const f of ['chat_rooms', 'chat_list', 'chat_send', 'chat_hide', 'chat_report', 'chat_upload']) {
    assert.match(SQL, new RegExp(`create or replace function public\\.${f}\\([^)]*p_family boolean default false`), f);
    assert.match(SQL, new RegExp(`drop function if exists public\\.${f}\\(`), f); }
});
