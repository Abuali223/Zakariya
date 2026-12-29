// panel-stend.mjs — admin.html modulini brauzersiz ishlatish uchun umumiy yordamchi (sinovlar uchun; saytga joylanmaydi).
//   Modul TO'LIQ va o'zgartirilmasdan ishlaydi; DOM va baza — soxta (tarmoq yo'q). Asli — assets/js/tolov-ekran.test.mjs dagi stend; farqi:
//   yozuvlar (setDoc / updateDoc / createDoc) soxta bazaga tushadi, S.ev('ifoda') — modul ichidagi istalgan nomni o'qiydi yoki chaqiradi.
//     boot({ T: {jadval: [qatorlar]}, role, net(jadval, shartlar), netW(jadval, id, qator), rpc: {nom: fn} })
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const HTML = readFileSync(new URL('../admin.html', import.meta.url), 'utf8');
const MOD = [...HTML.matchAll(/<script type="module">([\s\S]*?)<\/script>/g)].map(m => m[1]).sort((a, b) => b.length - a.length)[0];
const CODE = MOD.replace(/^import \{[\s\S]*?\} from "[^"]+";.*$/gm, '').replace(/^\s*import\s+[^(][^\n]*$/gm, '').replace(/\bimport\(/g, '__imp(')
  + '\n;globalThis.__T={cache,SALARY_RATES_PREV,APPROVAL_QUEUES};'
  + 'globalThis.__role=s=>{ SESSION=s; }; globalThis.__view=()=>{ VIEW_GEN++; }; globalThis.__ev=s=>eval(s);';
const SCRIPT = new vm.Script(CODE, { filename: 'admin.html' });
const BODY = HTML.slice(HTML.indexOf('<body'), HTML.indexOf('<script type="module">'));
const unesc = s => String(s).replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
const camel = s => s.replace(/-([a-z])/g, (_, c) => c.toUpperCase());

// Soxta element: innerHTML ichidagi id / data-… lar topiladi (qayta yozilsa — yangi elementlar), qolgan DOM amallari — bo'sh.
export class El {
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
    const tag = /^[a-z]+$/.exec(sel); if (tag) out = [...this._h.matchAll(new RegExp('<' + sel + '((?:\\s[^<>]*)?)>', 'gi'))].map(m => new El(m[1]));
    const d = /^\[data-([a-z0-9-]+)\]$/.exec(sel), c = /^\.([\w-]+)(:checked)?$/.exec(sel);
    if (d) out = [...this._h.matchAll(new RegExp('<[a-z0-9]+([^<>]*\\sdata-' + d[1] + '(?![\\w-])[^<>]*)>', 'gi'))].map(m => new El(m[1]));
    else if (c) { if (c[2]) return this.querySelectorAll('.' + c[1]).filter(e => e.checked); out = [...this._h.matchAll(new RegExp('<[a-z0-9]+([^<>]*class="[^"]*\\b' + c[1] + '\\b[^<>]*)>', 'gi'))].map(m => new El(m[1])); }
    this._sel.set(sel, out); return out;
  }
  querySelector(sel) { return this.querySelectorAll(sel)[0] || null; }
  addEventListener(t, f) { (this._on[t] = this._on[t] || []).push(f); }
  async fire(t, ev) { const e = Object.assign({ target: this, preventDefault() {}, stopPropagation() {} }, ev); for (const f of this._on[t] || []) await f(e); if (this['on' + t]) await this['on' + t](e); }
}
for (const n of ['removeEventListener', 'appendChild', 'remove', 'focus', 'click', 'scrollIntoView', 'setAttribute', 'removeAttribute', 'insertAdjacentHTML', 'insertAdjacentElement', 'after', 'before', 'append', 'prepend', 'select', 'contains']) El.prototype[n] = function () {};
El.prototype.getAttribute = function (a) { return a.startsWith('data-') ? (this.dataset[camel(a.slice(5))] ?? null) : null; };
El.prototype.closest = () => null; El.prototype.getContext = () => null;

const OPS = { '==': (a, b) => a === b, '>=': (a, b) => a >= b, '<=': (a, b) => a <= b, '<': (a, b) => a < b, '>': (a, b) => a > b, in: (a, b) => b.includes(a) };
const get = (r, f) => f.startsWith('raw->>') ? (r.raw || {})[f.slice(6)] : r[f];
// boot: T — {jadval: [{id, …}]}; net(jadval, shartlar) — kechiktirish (Promise) yoki xato (throw); rpc — {nom: fn}.
export function boot({ T = {}, role = 'director', net = () => {}, netW = () => {}, rpc = {}, online = true } = {}) {
  const root = new El(); root.innerHTML = BODY; const log = [], toasts = [], store = new Map(), wl = {}, S = { T, net, netW, rpc, log, toasts, confirms: [], ok: true };
  const rows = async (t, c) => { log.push({ t, c }); await S.net(t, c); return (S.T[t] || []).filter(r => c.every(w => !w.f || (w.o === 'is' ? get(r, w.f) == null : get(r, w.f) != null && OPS[w.o](get(r, w.f), w.v)))); };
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
    getDocs: async x => snap(await rows(x.t, x.c)), getDoc: async r => { const d = (await rows(r.t, [{ f: 'id', o: '==', v: r.id }]))[0]; return { id: r.id, exists: () => !!d, data: () => d && ({ ...d }) }; },
    deleteDoc: async r => { log.push({ del: r.t, id: r.id }); if (S.delErr) S.delErr(r); }, setDoc: async (r, d) => { await S.netW(r.t, r.id, d); log.push({ set: r.t, id: r.id, d }); const a = S.T[r.t] = S.T[r.t] || [], x = a.find(y => y.id === r.id); if (x) Object.assign(x, d); else a.push({ ...d, id: r.id }); },
    updateDoc: async (r, d, o) => { await S.netW(r.t, r.id, d); log.push({ upd: r.t, id: r.id, d, o }); const x = (S.T[r.t] || []).find(y => y.id === r.id); if (x) Object.assign(x, d); else if (o && o.mustExist) throw Object.assign(new Error('topilmadi'), { code: 'not-found' }); },
    addDoc: async (c, d) => { log.push({ add: c.t, d }); }, createDoc: async (r, d) => { await S.netW(r.t, r.id, d); log.push({ create: r.t, id: r.id, d }); (S.T[r.t] = S.T[r.t] || []).push({ ...d, id: r.id }); }, deleteField() {}, serverTimestamp() {}, onSnapshot: () => () => {},
    writeBatch: () => ({ set() {}, update() {}, commit: async () => {} }), rpc: async (f, p) => { log.push({ rpc: f, p }); if (!S.rpc[f]) { const e = new Error('missing'); e.code = 'PGRST202'; throw e; } return S.rpc[f](p); } };
  ctx.window = ctx; ctx.globalThis = ctx; ctx.self = ctx; vm.createContext(ctx); SCRIPT.runInContext(ctx);
  for (const e of [ctx.document.head, ctx.document.body]) e.appendChild = c => { if (c.onerror) setTimeout(() => c.onerror(new Error('net')), 0); };   // tashqi skript yuklanmaydi
  q('#toasts').appendChild = t => { toasts.push((/ err/.test(t.className) ? '!' : '') + t.textContent); };
  ctx.__role({ role, primaryRole: role, roles: [role], isAdmin: role === 'director', email: 'x', assignedClasses: [], assignedSubjects: [], homeroomClasses: [] });
  return Object.assign(S, { $: q, fn: ctx.__T, ev: ctx.__ev, wl, ctx, store });
}
export const sleep = ms => new Promise(r => setTimeout(r, ms));
export const until = async (f, ms = 3000) => { for (let t = 0; t < ms; t += 5) { if (f()) return true; await sleep(5); } return false; };
