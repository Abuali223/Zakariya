// tolov-ekran.test.mjs — «O'quvchilar», «To'lovlar», to'lov tarixi, «To'lov qabul qilish» oynasi va qurilma navbati: o'qish xatosi «qarz yo'q»
//   bo'lib ko'rinmasin, oy tez almashtirilsa eski oy chizilmasin, yozish paytida oyna yopilmasin.   node --test assets/js/tolov-ekran.test.mjs
//   admin.html moduli TO'LIQ, o'zgartirilmasdan ishlaydi; DOM va baza — soxta (tarmoq yo'q). Ma'lumotlar to'qima («Sinov …»).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const HTML = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const MOD = [...HTML.matchAll(/<script type="module">([\s\S]*?)<\/script>/g)].map(m => m[1]).sort((a, b) => b.length - a.length)[0];
const CODE = MOD.replace(/^import \{[\s\S]*?\} from "[^"]+";.*$/gm, '').replace(/^\s*import\s+[^(][^\n]*$/gm, '').replace(/\bimport\(/g, '__imp(')
  + '\n;globalThis.__T={renderStudents,renderPayments,openPayHistory,openRecordPayment,openRefund,closeModal,obIsNetErr,_obFlushCore,obLoad,obSave,clkCheckRows,openReceiptPicker,cache};'
  + 'globalThis.__role=s=>{ SESSION=s; }; globalThis.__view=()=>{ VIEW_GEN++; };';
const SCRIPT = new vm.Script(CODE, { filename: 'admin.html' });
const BODY = HTML.slice(HTML.indexOf('<body'), HTML.indexOf('<script type="module">'));
const unesc = s => String(s).replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
const camel = s => s.replace(/-([a-z])/g, (_, c) => c.toUpperCase());

// Soxta element: innerHTML ichidagi id / data-… lar topiladi (qayta yozilsa — yangi elementlar), qolgan DOM amallari — bo'sh.
class El {
  constructor(attrs = '') {
    this._h = ''; this._kids = new Map(); this._sel = new Map(); this._on = {}; this.dataset = {}; this.checked = /\schecked/.test(attrs); this.disabled = /\sdisabled/.test(attrs);
    this.style = {}; this.files = []; this.textContent = ''; const v = /\svalue="([^"]*)"/.exec(attrs); this.value = v ? unesc(v[1]) : '';
    for (const m of attrs.matchAll(/\sdata-([a-z0-9-]+)="([^"]*)"/g)) this.dataset[camel(m[1])] = unesc(m[2]);
    const cls = new Set(); this.classList = { add: c => cls.add(c), remove: c => cls.delete(c), contains: c => cls.has(c), toggle: (c, f) => { const on = f === undefined ? !cls.has(c) : f; on ? cls.add(c) : cls.delete(c); return on; } };
  }
  get innerHTML() { return this._h; }
  set innerHTML(v) { this._h = String(v).replace(/[\u00a0\u202f]/g, ' '); this._kids = new Map(); this._sel = new Map(); }
  byId(id) {
    if (this._kids.has(id)) return this._kids.get(id);
    for (const k of this._kids.values()) { const r = k.byId(id); if (r) return r; }
    const m = new RegExp('<[a-z0-9]+((?:\\s[^<>]*)?\\sid="' + id.replace(/[^\w-]/g, '\\$&') + '"[^<>]*)>', 'i').exec(this._h); if (!m) return null;
    const e = new El(' ' + m[1]); this._kids.set(id, e); return e;
  }
  querySelectorAll(sel) {
    if (this._sel.has(sel)) return this._sel.get(sel); let out = [];
    const d = /^\[data-([a-z0-9-]+)\]$/.exec(sel), c = /^\.([\w-]+)(:checked)?$/.exec(sel);
    if (d) out = [...this._h.matchAll(new RegExp('<[a-z0-9]+([^<>]*\\sdata-' + d[1] + '="[^<>]*)>', 'gi'))].map(m => new El(m[1]));
    else if (c) { if (c[2]) return this.querySelectorAll('.' + c[1]).filter(e => e.checked); out = [...this._h.matchAll(new RegExp('<[a-z0-9]+([^<>]*class="[^"]*\\b' + c[1] + '\\b[^<>]*)>', 'gi'))].map(m => new El(m[1])); }
    this._sel.set(sel, out); return out;
  }
  querySelector(sel) { return this.querySelectorAll(sel)[0] || null; }
  addEventListener(t, f) { (this._on[t] = this._on[t] || []).push(f); }
  async fire(t, ev) { const e = Object.assign({ target: this, preventDefault() {}, stopPropagation() {} }, ev); for (const f of this._on[t] || []) await f(e); if (this['on' + t]) await this['on' + t](e); }
}
for (const n of ['removeEventListener', 'appendChild', 'remove', 'focus', 'click', 'scrollIntoView', 'setAttribute', 'removeAttribute', 'insertAdjacentHTML', 'insertAdjacentElement', 'after', 'before', 'append', 'prepend', 'select']) El.prototype[n] = function () {};
El.prototype.getAttribute = function (a) { return a.startsWith('data-') ? (this.dataset[camel(a.slice(5))] ?? null) : null; };
El.prototype.closest = s => s === 'label' ? new El() : null; El.prototype.getContext = () => null;

const OPS = { '==': (a, b) => a === b, '>=': (a, b) => a >= b, '<=': (a, b) => a <= b, '<': (a, b) => a < b, '>': (a, b) => a > b, in: (a, b) => b.includes(a) };
const get = (r, f) => f.startsWith('raw->>') ? (r.raw || {})[f.slice(6)] : r[f];
// boot: T — {jadval: [{id, …}]}; net(jadval, shartlar) — kechiktirish (Promise) yoki xato (throw); rpc — {nom: fn}.
function boot({ T = {}, role = 'director', net = () => {}, rpc = {}, online = true } = {}) {
  const root = new El(); root.innerHTML = BODY; const log = [], toasts = [], store = new Map(), wl = {}, S = { T, net, rpc, log, toasts, confirms: [], ok: true };
  const rows = async (t, c) => { log.push({ t, c }); await S.net(t, c); return (S.T[t] || []).filter(r => c.every(w => !w.f || (get(r, w.f) != null && OPS[w.o](get(r, w.f), w.v)))); };
  const snap = a => { const docs = a.map(r => ({ id: r.id, exists: () => true, data: () => ({ ...r }) })); return { docs, size: docs.length, empty: !docs.length, forEach: f => docs.forEach(f) }; };
  const q = s => { const m = /^#([\w-]+)$/.exec(s); return m ? root.byId(m[1]) : new El(); };
  const nav = { userAgent: 'node', get onLine() { return online; } }; S.setOnline = v => { online = v; };
  const ctx = { console: { log() {}, warn() {}, error() {}, info() {} }, setTimeout: (f, ms, ...a) => { const t = setTimeout(f, ms, ...a); if (ms >= 5000) t.unref(); return t; }, clearTimeout, setInterval: () => 0, clearInterval() {}, queueMicrotask, URL, Blob, TextEncoder, TextDecoder, AbortController, crypto: globalThis.crypto, performance,
    fetch: async () => { throw new Error('net'); }, localStorage: { getItem: k => store.has(k) ? store.get(k) : null, setItem: (k, v) => { store.set(k, String(v)); }, removeItem: k => { store.delete(k); } },
    sessionStorage: { getItem: () => null, setItem() {}, removeItem() {} }, navigator: nav, location: { href: 'http://x/', search: '', hash: '', pathname: '/', origin: 'http://x' }, history: { replaceState() {}, pushState() {} },
    requestAnimationFrame: () => 0, MutationObserver: class { observe() {} disconnect() {} }, IntersectionObserver: class { observe() {} disconnect() {} }, matchMedia: () => ({ matches: false, addEventListener() {} }), getComputedStyle: () => ({}),
    confirm: m => { S.confirms.push(m); return typeof S.ok === 'function' ? S.ok(m) : S.ok; }, prompt: () => null, alert: m => toasts.push('ALERT ' + m), __imp: async () => ({}), scrollTo() {}, innerHeight: 800, innerWidth: 1200, open: () => null,
    addEventListener: (t, f) => { (wl[t] = wl[t] || []).push(f); }, removeEventListener() {},
    document: { querySelector: q, querySelectorAll: () => [], getElementById: i => root.byId(i), createElement: () => new El(), addEventListener() {}, removeEventListener() {}, body: new El(), head: new El(), documentElement: new El(), visibilityState: 'visible', title: '', hidden: false },
    initializeApp: () => ({}), getAuth: () => ({ currentUser: { uid: 'u1', email: 'd@x' } }), setPersistence: async () => {}, browserLocalPersistence: {}, onAuthStateChanged() {}, signOut: async () => {}, GoogleAuthProvider: class {}, getRedirectResult: async () => null,
    signInWithEmailAndPassword() {}, updatePassword() {}, updateProfile() {}, signInWithPopup() {}, signInWithRedirect() {}, getFirestore: () => ({}), initializeFirestore: () => ({}), persistentLocalCache: () => ({}), persistentMultipleTabManager: () => ({}),
    fsCollection: (_d, t) => ({ t, c: [] }), collection: (_d, t) => ({ t, c: [] }), query: (c, ...w) => ({ t: c.t, c: w }), where: (f, o, v) => ({ f, o, v }), orderBy: () => ({}), limit: () => ({}), doc: (_d, t, id) => ({ t, id }),
    getDocs: async x => snap(await rows(x.t, x.c)), getDoc: async r => { const d = (await rows(r.t, [{ f: 'id', o: '==', v: r.id }]))[0]; return { id: r.id, exists: () => !!d, data: () => d }; },
    deleteDoc: async r => { log.push({ del: r.t, id: r.id }); if (S.delErr) S.delErr(r); }, setDoc: async () => {}, updateDoc: async (r, d, o) => { log.push({ upd: r.t, id: r.id, o }); }, addDoc: async () => {}, createDoc: async () => {}, deleteField() {}, serverTimestamp() {}, onSnapshot: () => () => {},
    writeBatch: () => ({ set() {}, update() {}, commit: async () => {} }), rpc: async (f, p) => { log.push({ rpc: f, p }); if (!S.rpc[f]) { const e = new Error('missing'); e.code = 'PGRST202'; throw e; } return S.rpc[f](p); } };
  ctx.window = ctx; ctx.globalThis = ctx; ctx.self = ctx; vm.createContext(ctx); SCRIPT.runInContext(ctx);
  for (const e of [ctx.document.head, ctx.document.body]) e.appendChild = c => { if (c.onerror) setTimeout(() => c.onerror(new Error('net')), 0); };   // tashqi skript yuklanmaydi
  q('#toasts').appendChild = t => { toasts.push((/ err/.test(t.className) ? '!' : '') + t.textContent); };
  ctx.__role({ role, primaryRole: role, roles: [role], isAdmin: role === 'director', email: 'x', assignedClasses: [], assignedSubjects: [], homeroomClasses: [] });
  return Object.assign(S, { $: q, fn: ctx.__T, wl, ctx, store });
}
const sleep = ms => new Promise(r => setTimeout(r, ms));
const until = async (f, ms = 3000) => { for (let t = 0; t < ms; t += 5) { if (f()) return true; await sleep(5); } return false; };
const stu = (n, o) => Object.assign({ id: 's' + n, studentId: 'T-' + n, name: 'Sinov ' + n, grade: 5, classLetter: 'A', lang: 'uz', payStatus: 'faol', order: n }, o);
const inv = (n, month, paid, o) => Object.assign({ id: `T-${n}__${month}`, studentId: 'T-' + n, month, amount: 1000000, paidAmount: paid, status: paid >= 1000000 ? 'paid' : paid > 0 ? 'partial' : 'pending' }, o);
const month = (c, f = 'month') => (c.find(w => w.f === f && w.o === '==') || {}).v;
const failOn = (...ts) => t => { if (ts.includes(t)) throw Object.assign(new Error('tarmoq'), { code: '' }); };

// ---------- «O'quvchilar» ----------
const stuT = () => ({ students: [stu(1), stu(2)], invoices: [inv(1, '2026-10', 0), inv(1, '2026-11', 1000000), inv(2, '2026-10', 1000000), inv(2, '2026-11', 1000000)] });
const rowOf = (S, n) => { const h = S.$('#cls-groups').innerHTML, i = h.indexOf(`Sinov ${n}<`); return i < 0 ? '' : h.slice(i, h.indexOf('</tr>', i)); };
async function openStu(S, m = '2026-11') { await S.fn.renderStudents(); await until(() => S.log.some(l => l.t === 'invoices')); S.$('#stu-fmonth').value = m; await S.$('#stu-fmonth').fire('change'); await sleep(10); }

test('O‘quvchilar: eski oy qarzi faqat to‘lanmagan fakturalardan so‘raladi va ko‘rinadi', async () => {
  const S = boot({ T: stuT() }); await openStu(S);
  assert.match(rowOf(S, 1), /To‘landi[\s\S]*eski qarz 1 000 000/); assert.match(rowOf(S, 2), /To‘landi/); assert.doesNotMatch(rowOf(S, 2), /eski qarz/);
  const prior = S.log.filter(l => l.t === 'invoices' && l.c.some(w => w.f === 'month' && w.o === '<'));
  assert.ok(prior.length && prior.every(l => JSON.stringify((l.c.find(w => w.f === 'status') || {}).v) === '["pending","partial"]'));
  S.$('#stu-fdebt').value = 'debt'; await S.$('#stu-fdebt').fire('change'); assert.ok(rowOf(S, 1)); assert.equal(rowOf(S, 2), '');
});
test('O‘quvchilar: fakturalar o‘qilmasa — «qarzdor topilmadi» emas, «yuklanmadi» va qayta urinish; filtr o‘chadi, tiklangach tanlov qaytadi', async () => {
  const S = boot({ T: stuT() }); await openStu(S); S.$('#stu-fdebt').value = 'debt'; await S.$('#stu-fdebt').fire('change');
  S.net = failOn('invoices'); await S.$('#stu-fmonth').fire('change'); await sleep(10);
  let h = S.$('#cls-groups').innerHTML; assert.doesNotMatch(h, /qarzdor topilmadi/); assert.match(h, /To‘lov holati \(2026-11\) yuklanmadi/); assert.match(rowOf(S, 2), /yuklanmadi/); assert.doesNotMatch(rowOf(S, 2), /To‘landi|Qarz /);
  assert.equal(S.$('#stu-fdebt').disabled, true); S.net = () => {}; await S.$('#stu-pay-retry').onclick(); await sleep(10);
  assert.deepEqual([S.$('#stu-fdebt').disabled, S.$('#stu-fdebt').value], [false, 'debt']); assert.ok(rowOf(S, 1)); assert.equal(rowOf(S, 2), ''); assert.equal(S.$('#stu-pay-err'), null);
});
test('O‘quvchilar: faqat eski oylar o‘qilmasa — tanlangan oy ko‘rinadi, ogohlantirish bor; kechikayotgan bo‘lsa — yuklanmoqda', async () => {
  const S = boot({ T: stuT(), net: (t, c) => { if (t === 'invoices' && c.some(w => w.o === '<')) throw new Error('uzildi'); } }); await openStu(S);
  assert.match(S.$('#cls-groups').innerHTML, /Oldingi oylar qarzi yuklanmadi/); assert.match(rowOf(S, 1), /To‘landi/); assert.equal(S.$('#stu-fdebt').disabled, true);
  const L = boot({ T: stuT() }); await openStu(L); L.$('#stu-fdebt').value = 'debt'; let go; L.net = t => t === 'invoices' ? new Promise(r => { go = r; }) : null;
  L.$('#stu-fmonth').fire('change'); await sleep(5); assert.match(L.$('#cls-groups').innerHTML, /To‘lov holati yuklanmoqda/); go && go();
});
test('O‘quvchilar: oy tez almashtirilsa kech kelgan eski oy javobi qo‘yilmaydi (to‘lagan bola qarzdor ko‘rinmaydi)', async () => {
  const S = boot({ T: stuT() }); await openStu(S); S.net = (t, c) => t === 'invoices' && month(c) === '2026-10' ? sleep(80) : null;
  S.$('#stu-fmonth').value = '2026-10'; S.$('#stu-fmonth').fire('change'); await sleep(5); S.$('#stu-fmonth').value = '2026-11'; S.$('#stu-fmonth').fire('change'); await sleep(140);
  assert.match(rowOf(S, 1), /✓ To‘landi/); assert.match(S.$('#cls-groups').innerHTML, /\(2026-11\)/); assert.doesNotMatch(S.$('#cls-groups').innerHTML, /\(2026-10\)/);
});
test('O‘quvchilar: ommaviy o‘chirishda o‘chmaganlari soni va sababi aytiladi', async () => {
  const S = boot({ T: stuT(), rpc: { student_history: () => ({}) } }); await openStu(S);
  S.$('#cls-groups').querySelectorAll('.stu-sel').forEach(c => { c.checked = true; });
  S.delErr = r => { if (r.t === 'students') throw Object.assign(new Error('bog‘langan yozuv'), { code: '23503' }); };
  await S.$('#stu-buldel').fire('click'); assert.ok(S.toasts.some(t => /^!2 ta o‘quvchi O‘CHIRILMADI: 23503/.test(t)), S.toasts.join('|')); assert.ok(!S.toasts.some(t => /o‘chirildi ✓/.test(t)));
});

// ---------- «To'lovlar» ----------
const payT = () => ({ ...stuT(), payments: [{ id: 'man_1', studentId: 'T-2', provider: 'cash', amount: 1000000, status: 'applied', createdAt: '2026-11-05T07:00:00.000Z', receivedAt: '2026-11-05T07:00:00.000Z', raw: { manual: true, date: '2026-11-05' } }], student_credit: [{ id: 'T-9', credit: 70000 }] });
async function openPay(S, m = '2026-11') { S.fn.renderPayments(); await sleep(10); S.$('#pm-month').value = m; await S.$('#pm-month').fire('change'); await sleep(10); }
const ttl = S => (/<h3>Hisobot · ([^< ]*)/.exec(S.$('#pm-body').innerHTML) || [])[1];

test('To‘lovlar: oy tez almashtirilsa ekranda tanlangan oy qoladi', async () => {
  const S = boot({ T: payT() }); await openPay(S); assert.equal(ttl(S), '2026-11');
  S.net = (t, c) => t === 'invoices' && month(c) === '2026-10' ? sleep(80) : null;
  S.$('#pm-month').value = '2026-10'; S.$('#pm-month').fire('change'); await sleep(5); S.$('#pm-month').value = '2026-11'; S.$('#pm-month').fire('change'); await sleep(140);
  assert.equal(ttl(S), '2026-11'); S.net = () => {}; S.$('#pm-month').value = '2026-10'; await S.$('#pm-month').fire('change'); assert.equal(ttl(S), '2026-10');
});
test('To‘lovlar: qidiruv, sinf, holat va usul filtri so‘rov yubormaydi va to‘g‘ri filtrlaydi; sana filtri qayta o‘qiydi', async () => {
  const S = boot({ T: payT() }); await openPay(S); const n = S.log.length, body = () => S.$('#pm-body').innerHTML;
  for (const q of ['s', 'si', 'sinov 2']) { S.$('#pm-search').value = q; await S.$('#pm-search').fire('input'); } await sleep(260);
  assert.equal(S.log.length, n, 'so‘rov yuborilmadi'); assert.ok(body().includes('Sinov 2<') && !body().includes('Sinov 1<')); assert.match(body(), /1 hisob ·/);
  S.$('#pm-search').value = ''; await S.$('#pm-search').fire('input'); await sleep(260); S.$('#pm-fstatus').value = 'debt'; await S.$('#pm-fstatus').fire('change'); assert.match(body(), /Qarzdor yo‘q/);
  S.$('#pm-fstatus').value = ''; S.$('#pm-fmethod').value = 'bank'; await S.$('#pm-fmethod').fire('change'); assert.match(body(), /Jami tushgan[\s\S]*?<b>0 so‘m/); assert.equal(S.log.length, n);
  S.$('#pm-fmethod').value = ''; S.$('#pm-from').value = '2026-11-05'; await S.$('#pm-from').fire('change'); assert.ok(S.log.length > n); assert.match(body(), /Jami tushgan \(2026-11-05–2026-11-30\)[\s\S]*?<b>1 000 000 so‘m/);
});
test('To‘lovlar: o‘qilmagan manba nol / bo‘sh ko‘rinmaydi — nomi aytiladi, qayta urinish bor', async () => {
  const S = boot({ T: payT(), net: failOn('invoices') }); await openPay(S); let h = S.$('#pm-body').innerHTML; assert.match(h, /Hisob-fakturalar \(2026-11\) yuklanmadi/); assert.doesNotMatch(h, /hisob-faktura yo‘q/);
  S.net = failOn('refunds', 'student_credit'); S.$('#pm-retry').onclick(); await sleep(10); h = S.$('#pm-body').innerHTML; assert.match(h, /Yuklanmadi: (qaytarishlar, avanslar|avanslar, qaytarishlar)/); assert.match(h, /Qaytarishlar o‘qilmadi/);
  S.net = (t, c) => { if (t === 'payments' && month(c, 'status') === 'unmatched') throw new Error('x'); }; S.$('#pm-retry').onclick(); await sleep(10); assert.match(S.$('#pm-body').innerHTML, /Yuklanmadi: biriktirilmagan to‘lovlar/);
  S.net = () => {}; S.$('#pm-retry').onclick(); await sleep(10); assert.doesNotMatch(S.$('#pm-body').innerHTML, /[Yy]uklanmadi/); assert.match(S.$('#pm-body').innerHTML, /T-9/);
});
const ago = h => new Date(Date.now() - h * 36e5).toISOString();
const clkRows = () => [ { id: 'click_1', click_trans_id: '1', provider: 'click', studentId: 'T-1', amount: 111000, status: 'prepared', createdAt: ago(3), raw: { mode: 'precise' } },
  { id: 'click_2', click_trans_id: '2', provider: 'click', studentId: 'T-1', amount: 222000, status: 'prepared', createdAt: ago(0.5), raw: {} },
  { id: 'click_3', click_trans_id: '3', provider: 'click', studentId: 'T-2', amount: 333000, status: 'paid', createdAt: ago(50), raw: { lateCancelAt: ago(5) } },
  { id: 'click_4', click_trans_id: '4', provider: 'click', studentId: 'T-2', amount: 444000, status: 'prepared', createdAt: ago(0.1), raw: { amountMismatch: { prepare: 444000, complete: 555000, at: ago(0.1) } } },
  { id: 'click_5', click_trans_id: '5', provider: 'click', studentId: 'T-1', amount: 666000, status: 'prepared', createdAt: ago(30), raw: { checkedAt: ago(1) } },
  { id: 'click_6', click_trans_id: '6', provider: 'click', studentId: 'T-1', amount: 777000, status: 'paid', createdAt: ago(90), raw: { checkedAt: ago(10), lateCancelAt: ago(2) } },
  { id: 'click_7', click_trans_id: '7', provider: 'click', studentId: 'T-1', amount: 888000, status: 'prepared', createdAt: ago(8), raw: {} } ];
test('Click kabineti bilan solishtirish ro‘yxati: uzoq yakunlanmagan, kech bekor va summa farqi; belgi, rollar; pul o‘zgarmaydi', async () => {
  const S = boot({ T: { ...payT(), payments: clkRows(), applied_payments: [{ id: '7_cr' }] }, rpc: { fin_pay_checked: () => ({ ok: true }) } });
  assert.deepEqual([...S.fn.clkCheckRows(clkRows(), Date.now())].map(x => x.p.id + ':' + x.kind).sort(), ['click_1:stuck', 'click_3:late', 'click_4:amount', 'click_6:late', 'click_7:stuck']);
  await openPay(S); const card = () => { const h = S.$('#pm-body').innerHTML, i = h.indexOf('id="pm-clk"'); return i < 0 ? '' : h.slice(i, h.indexOf('</table>', i)); };
  assert.match(card(), /Click kabineti bilan solishtiring/); assert.match(card(), /pul kelganini bildirmaydi/); assert.match(card(), /Pul kelgani noma’lum/); assert.match(card(), /444 000 so‘m → 555 000 so‘m/); assert.match(card(), /bekor so‘rovini yuborgan/);
  assert.match(card().slice(card().indexOf('888 000')), /yozuvi yakunlanmagan — tushumda ko‘rinmaydi/); for (const no of ['222 000', '666 000']) assert.ok(!card().includes(no), no);
  const w0 = S.log.length, b = S.$('#pm-body').querySelectorAll('[data-clkok]').find(x => x.dataset.clkok === 'click_1'); await b.fire('click');
  assert.deepEqual(S.log.slice(w0).filter(l => l.rpc || l.upd || l.del).map(l => [l.rpc, l.p && l.p.p_id]), [['fin_pay_checked', 'click_1']]);
  const M = boot({ role: 'finance_mgr', T: { ...payT(), payments: clkRows() } }); await openPay(M); assert.ok(M.$('#pm-clk') && !M.$('#pm-body').innerHTML.includes('data-clkok'));
  const K = boot({ role: 'kassir', T: { ...payT(), payments: clkRows() } }); await openPay(K); assert.equal(K.$('#pm-clk'), null);
  const J = boot({ T: { students: [stu(1)], invoices: [], payments: clkRows() } }); await openPay(J, '2027-01'); assert.ok(J.$('#pm-clk'), 'fakturasiz oyda ham'); assert.match(J.$('#pm-body').innerHTML, /hisob-faktura yo‘q/);
});

// ---------- To'lov tarixi, qaytarish, chek ----------
test('To‘lov tarixi: biror qismi o‘qilmasa — nollar emas, ogohlantirish; tiklangach to‘liq', async () => {
  for (const t of ['invoices', 'payments', 'credit_ledger', 'student_credit']) {
    const S = boot({ T: payT(), net: failOn(t) }); await S.fn.openPayHistory('T-2', 'Sinov 2'); let h = S.$('#ph-body').innerHTML;
    assert.match(h, /to‘liq yuklanmadi/, t); assert.doesNotMatch(h, /joriy avans|Onlayn to‘lov yo‘q|Hisob-faktura yo‘q/, t); assert.equal(S.$('#ph-fix'), null);
    S.net = () => {}; await S.$('#ph-retry').onclick(); h = S.$('#ph-body').innerHTML; assert.match(h, /joriy avans/); assert.match(h, /1 000 000 so‘m/); }
});
test('Qaytarish oynasi: avans o‘qilmasa — ochilmaydi (0 deb olinmaydi)', async () => {
  const S = boot({ T: payT(), rpc: { refund_pin_status: () => true }, net: failOn('student_credit') });
  await S.fn.openRefund({ type: 'invoice', invoice: { studentId: 'T-2', _id: 'x' }, paid: 1000 }); assert.ok(S.toasts.some(t => /^!.*avansini o‘qib bo‘lmadi/.test(t))); assert.ok(!S.$('#modal-bg').classList.contains('show'));
});
test('Qaytarish oynasi: tasdiqlashda avans qayta o‘qilmasa — sababi aytiladi, hech narsa yuborilmaydi', async () => {
  const S = boot({ T: payT(), rpc: { refund_pin_status: () => false, kassa_refund_request: () => ({ ok: true }) } }); vm.runInContext('KASSA.live=true', S.ctx); S.T.student_credit = [{ id: 'T-2', credit: 70000 }];
  await S.fn.openRefund({ type: 'invoice', invoice: { studentId: 'T-2', _id: 'x' }, paid: 1000000, name: 'Sinov 2' });
  S.$('#rf-method').value = 'cash'; S.$('#rf-reason').value = 'sinov'; S.$('#rf-payee').value = 'Sinov Ota-ona'; S.$('#rf-clawback').checked = true; S.net = failOn('student_credit');
  await S.$('#rf-do').onclick(); assert.ok(S.toasts.some(t => /^!.*avansini o‘qib bo‘lmadi/.test(t))); assert.ok(!S.log.some(l => l.rpc === 'kassa_refund_request'));
  S.net = () => {}; await S.$('#rf-do').onclick(); assert.ok(S.log.some(l => l.rpc === 'kassa_refund_request' && l.p.p.clawback === true));
});
test('Chek: onlayn to‘lovda oy — pul tushgan faktura oyi; topilmasa oy yozilmaydi (ochilgan qator oyi emas)', async () => {
  const P = o => Object.assign({ id: 'click_9', click_trans_id: '9', studentId: 'T-1', provider: 'click', amount: 500000, status: 'paid', createdAt: '2026-10-05T07:00:00.000Z' }, o), al = (m, c = 1) => ({ id: 'a' + m + c, paymentId: 'click_9', month: m, fromCash: c });
  const oy = async (pay, alc) => { const out = [], S = boot({ T: { payments: [pay], payment_allocations: alc } }); S.ctx.open = () => ({ document: { write: h => out.push(h), close() {} }, focus() {}, print() {} });
    await S.fn.openReceiptPicker({ studentId: 'T-1', month: '2026-12', status: 'paid', amount: 1 }, 'Sinov'); await until(() => out.length); return (/<td>Oy<\/td><td class="r">([^<]*)/.exec(out[0]) || [])[1] || null; };
  assert.equal(await oy(P(), [al('2026-10'), al('2026-11', 0)]), 'Oktabr 2026'); assert.match(await oy(P(), [al('2026-11'), al('2026-10')]), /^Okt\S* 2026, Noy\S* 2026$/i); assert.equal(await oy(P(), []), null);
  assert.equal(await oy(P({ raw: { forPeriod: '2026-09' } }), [al('2026-10')]), 'Sentabr 2026');
});

// ---------- Qurilma navbati ----------
test('Navbat: server vaqtincha javob bermasa (502 sahifasi, shlyuz xabari, baza to‘xtagan) — urinish sanalmaydi; aniq rad etish — avvalgidek', async () => {
  const S = boot(), net = [{ message: '<html>\r\n<head><title>502 Bad Gateway</title></head>' }, { message: '<!DOCTYPE html><html>x' }, { message: 'An invalid response was received from the upstream server' }, { message: 'name resolution failed' }, { message: 'The upstream server is timing out' },
    { message: 'Service Temporarily Unavailable' }, { message: 'TypeError: Failed to fetch', code: '' }, { code: 'PGRST002', message: 'x' }, { code: 'PGRST003', message: 'x' }, { code: '57P01', message: 'terminating connection' }, { code: '57P03', message: 'starting up' }, { code: '08006', message: 'x' }];
  for (const e of net) assert.equal(S.fn.obIsNetErr(e), true, JSON.stringify(e));
  for (const e of [{ code: '42501', message: 'connection' }, { code: 'PGRST202', message: 'x' }, { code: 'PGRST301', message: 'x' }, { code: '22023', message: 'x' }, { code: 'P0001', message: 'timeout' }, { code: 'mismatch', message: 'x' }, new Error('x is not a function')]) assert.equal(S.fn.obIsNetErr(e), false, JSON.stringify(e));
  const it = { payId: 'man_1', sid: 'T-1', amount: 5000, method: 'bank', ts: 1, uid: 'u1' }; S.fn.obSave([it]); let e = net[0]; S.rpc.record_manual_payment = () => { if (e) throw e; return { ok: true }; };
  for (let i = 0; i < 5; i++) await S.fn._obFlushCore(true); assert.deepEqual([S.fn.obLoad()[0].status, S.fn.obLoad()[0].attempts], [undefined, undefined]);
  e = null; assert.equal(await S.fn._obFlushCore(false), 1); assert.equal(S.fn.obLoad().length, 0);
  S.fn.obSave([it]); e = { code: '42501', message: 'x' }; await S.fn._obFlushCore(true); assert.equal(S.fn.obLoad()[0].status, 'failed');
});

// ---------- «To'lov qabul qilish» oynasi ----------
async function payWin(o = {}) {
  const S = boot({ T: { students: [stu(1)], invoices: [inv(1, '2026-12', 0)] }, ...o }); let done, fail; S.calls = 0;
  S.rpc.record_manual_payment = () => { S.calls++; return new Promise((r, j) => { done = r; fail = j; }); }; S.done = () => done({ ok: true, day: '2026-12-29' }); S.fail = e => fail(e);
  await S.fn.openRecordPayment([{ ...stu(1), _id: 's1' }], () => {}, { sid: 'T-1', name: 'Sinov 1', amount: 1000000 }); S.$('#rp-m').value = 'bank'; S.shown = () => S.$('#modal-bg').classList.contains('show');
  S.esc = () => S.wl.keydown.forEach(f => f({ key: 'Escape' })); S.bg = () => S.$('#modal-bg').fire('click', { target: S.$('#modal-bg') }); return S;
}
test('To‘lov oynasi: yozish boshlangach «Bekor», ×, Esc va fon yopmaydi; tugagach natija chiqadi va yopiladi', async () => {
  const S = await payWin(); S.$('#rp-save').onclick(); assert.ok(await until(() => S.calls === 1));
  S.esc(); await S.bg(); S.$('#m-x').onclick(); S.$('#m-cancel').onclick(); assert.ok(S.shown(), 'oyna ochiq'); assert.equal(S.$('#m-cancel').disabled, true); assert.ok(S.toasts.some(t => /bekor qilib bo‘lmaydi/.test(t)));
  S.done(); assert.ok(await until(() => /To‘lov qabul qilindi/.test(S.$('#modal').innerHTML))); S.esc(); assert.ok(!S.shown()); assert.equal(S.calls, 1);
});
test('To‘lov oynasi: tekshiruv paytida yopilsa — hech narsa yozilmaydi', async () => {
  let go; const S = await payWin({ net: (t, c) => t === 'payments' ? new Promise(r => { go = r; }) : null }); const p = S.$('#rp-save').onclick(); await until(() => go);
  S.$('#m-cancel').onclick(); assert.ok(!S.shown()); go(); await p; await sleep(20); assert.equal(S.calls, 0); assert.equal(S.fn.obLoad().length, 0); assert.ok(S.toasts.some(t => /To‘lov yozilmadi/.test(t)));
});
test('To‘lov oynasi: server uzoq javob bermasa — navbatda qoldirib yopiladi, natija boshqa oyna ustiga chizilmaydi', async () => {
  const S = await payWin(); S.$('#rp-save').onclick(); await until(() => S.calls === 1); const real = Date.now; vm.runInContext('Date.now=(f=>()=>f()+16000)(Date.now)', S.ctx);
  S.$('#m-x').onclick(); assert.ok(!S.shown()); assert.ok(S.toasts.some(t => /navbatda — fonda/.test(t))); assert.equal(S.fn.obLoad().length, 1); assert.equal(Date.now, real);
  await S.fn.openRecordPayment([{ ...stu(2), _id: 's2' }], () => {}, { sid: 'T-2', name: 'Sinov 2', amount: 777000 }); S.done(); assert.ok(await until(() => S.toasts.some(t => /To‘lov qabul qilindi/.test(t))));
  assert.match(S.$('#modal').innerHTML, /Sinov 2/); assert.ok(S.$('#rp-save'), 'ikkinchi oyna o‘zgarmadi'); S.esc(); assert.ok(!S.shown(), 'yangi oyna oddiy yopiladi');
});
test('To‘lov oynasi: server rad etsa — oyna ochiq, qayta kiritish va yopish mumkin', async () => {
  const S = await payWin(); S.$('#rp-save').onclick(); await until(() => S.calls === 1); S.fail({ code: '22023', message: 'noto‘g‘ri' });
  assert.ok(await until(() => S.$('#rp-save').disabled === false)); assert.equal(S.$('#m-cancel').disabled, false); assert.ok(S.toasts.some(t => /^!Xatolik/.test(t))); S.$('#m-cancel').onclick(); assert.ok(!S.shown());
});

// ---------- Holat o'zgartirish: 0 qator yangilansa — «saqlandi» emas ----------
test('sinf ko‘chirish, biriktiruv, ariza va fikr holati — mavjud qator talab qilinadi (mustExist)', () => {
  for (const s of ["doc(db,'students',s._id), { grade:", "doc(db,'users',d.id), { assignedClasses:next }", "doc(db,'enrollments',id),{status:val", "doc(db,'feedback',sid),Object.assign("]) {
    const i = MOD.indexOf('updateDoc(' + s); assert.ok(i > 0, s); assert.match(MOD.slice(i, MOD.indexOf(';', i)), /\{mustExist:true\}\)$/, s); }
});
