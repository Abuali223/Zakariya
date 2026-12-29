// kabinet-xato.test.mjs — index.html: o'qish xatosi «ma'lumot yo'q» bo'lib ko'rinmasin, kabinet ikki marta so'ramasin, to'qima aloqa chiqmasin.
//   node --test assets/js/kabinet-xato.test.mjs   — sahifadagi haqiqiy kod, soxta DOM va server. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import { El, sleep } from '../../tests/panel-stend.mjs';
const H = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
const SRC = [...H.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]).sort((a, b) => b.length - a.length)[0], BODY = H.slice(H.indexOf('<body'), H.indexOf(SRC));
const txt = h => h.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();

function site({ ans = null, auth = {}, host = 'sinov.example.org', hash = '#kabinet', search = '', io = null } = {}) {
  const root = new El(); root.innerHTML = BODY; const calls = {}, alerts = [], q = s => { const m = /^#([\w-]+)$/.exec(s); return m ? root.byId(m[1]) : new El(); };
  const ctx = { console, setTimeout: () => 0, clearTimeout() {}, setInterval: () => 0, clearInterval() {}, localStorage: { getItem: () => null, setItem() {} }, location: { hash, protocol: 'https:', search, host, hostname: host, origin: 'https://' + host }, navigator: { userAgent: 'x' },
    addEventListener() {}, scrollTo() {}, getComputedStyle: () => ({}), alert: m => alerts.push(m), confirm: () => true, URL, Intl, Date,
    document: { querySelector: q, querySelectorAll: () => [], getElementById: i => root.byId(i), createElement: () => new El(), addEventListener() {}, body: new El(), head: new El(), documentElement: new El(), hidden: false } };
  if (io) ctx.IntersectionObserver = io;
  ctx.window = ctx; vm.createContext(ctx); vm.runInContext(SRC, ctx);
  const FB = {}; for (const n of ['getAttendance', 'getMonitoring', 'getAnnouncements', 'getCanteen', 'getSickNotes', 'getNurseVisits', 'getHealth', 'getInvoices', 'getPayConfig', 'getStudentSummaries', 'getCharacteristics', 'getSubjectNotes', 'getChildCard', 'getTimetable',
    'getHomework', 'getHomeworkMarks', 'getExams', 'getGrades', 'getOlympiads', 'getStudentPrivate']) FB[n] = async () => { calls[n] = (calls[n] || 0) + 1; return typeof ans === 'function' ? ans(n) : ans; };
  Object.assign(FB, { getMyFeedback: async () => { calls.fb = (calls.fb || 0) + 1; return []; }, getBusRoutes: async () => [], getCredit: async () => 0, getMyRatings: async () => { calls.rat = (calls.rat || 0) + 1; return {}; }, getGradesEnabled: async () => true, submitFeedback: async () => true, submitRating: async () => true, tgCall: async () => ({ ok: false }), issueDocToken: async () => 'a'.repeat(32) });
  ctx.IqrorFB = FB; ctx.IqrorAuth = { getUser: () => ({ uid: 'u' }), getRole: () => 'parent', getChildIds: () => ['IQ-1'], getActiveChild: () => 'IQ-1', ...auth };
  ctx.IqrorPublic.setChildren({ 'IQ-1': { id: 'IQ-1', name: 'Sinov', g: 5, cls: 'A', lng: 'uz', subjects: [] } });
  return { ctx, $: q, calls, alerts, show: async () => { ctx.IqrorPublic.renderKabinet(); await sleep(10); } };
}
const BOXES = ['#kab-att', '#kab-monitoring', '#kab-homework', '#kab-timetable', '#kab-exams', '#kab-health', '#kab-ann', '#kab-menu', '#kab-profile', '#kab-tsummary', '#kab-grades'];

test('kabinet: o‘qish xatosi — har bo‘limda «yuklanmadi» va qayta urinish; bo‘sh ma’lumot — avvalgidek', async () => {
  const S = site({ ans: null }); await S.show();
  for (const b of BOXES) { const h = S.$(b).innerHTML; assert.match(h, /kab-fail/, b); assert.match(txt(h), /Yuklanmadi — internetni tekshirib/, b); assert.doesNotMatch(h, /kiritilmagan|yo‘q\b.*kiritilmagan/, b); }
  assert.match(txt(S.$('#kab-invoices').innerHTML), /yuklab bo‘lmadi/); assert.match(txt(S.$('#kab-subjbars').innerHTML), /Yuklanmadi/);
  const E = site({ ans: n => n === 'getHealth' || n === 'getTimetable' ? {} : n === 'getGrades' ? { subjects: {} } : n === 'getAttendance' ? { present: 0, absent: 0, late: 0, total: 0, recent: [] } : [] }); await E.show();
  for (const b of BOXES) assert.doesNotMatch(E.$(b).innerHTML, /kab-fail/, b); assert.equal(E.$('#kab-health').innerHTML, ''); assert.match(txt(E.$('#kab-att').innerHTML), /kiritilmagan/);
});
test('kabinet: «Qayta urinish» faqat shu bo‘limni qayta yuklaydi', async () => {
  let bad = true; const S = site({ ans: n => n === 'getExams' ? (bad ? null : [{ subject: 'Fizika', date: '2026-12-30' }]) : [] }); await S.show(); const n = { ...S.calls }; bad = false;
  const box = S.$('#kab-exams'), b = new El(); box.querySelector = () => b; vm.runInContext('0', S.ctx); S.ctx.__b = box; vm.runInContext("kabFail(__b,'x',()=>renderKabExams({lng:'uz',g:5,cls:'A'}))", S.ctx); b.onclick(); await sleep(5);
  assert.match(S.$('#kab-exams').innerHTML, /Fizika/); assert.equal(S.calls.getExams, n.getExams + 1); assert.equal(S.calls.getAttendance, n.getAttendance);
});
test('kabinet: farzandlar ro‘yxati o‘qilmasa — «ID va kod kiriting» emas, qayta urinish; × xato bersa — aytiladi va farzand qoladi', async () => {
  let ok = false, kids = []; const S = site({ ans: [], auth: { getChildIds: () => kids, getActiveChild: () => kids[0] || '', loadFailed: () => !ok, reload: async () => { ok = true; kids = ['IQ-1']; } } }); await S.show();
  assert.equal(S.$('#kab-input'), null); assert.match(txt(S.$('#kabinet-body').innerHTML), /Farzandlar ro‘yxati yuklanmadi/); await S.$('#kab-kids-retry').onclick(); await sleep(5); assert.match(S.$('#kabinet-body').innerHTML, /Sinov/);
  let r = { ok: false }, drawn = 0; const X = site({ ans: [], auth: { removeChild: async () => r } }); await X.show(); const rm = X.$('#kabinet-body').querySelectorAll('[data-rm]')[0];
  const before = X.$('#kabinet-body').innerHTML; await rm.onclick({ stopPropagation() {} }); assert.match(X.alerts[0], /Olib tashlanmadi/); assert.equal(X.$('#kabinet-body').innerHTML, before); assert.equal(drawn, 0);
});
test('kabinet: ommaviy ma’lumot kelganda kabinet qayta so‘ralmaydi, faqat o‘qituvchilar ro‘yxati yangilanadi', async () => {
  const S = site({ ans: [] }); await S.show(); const once = { ...S.calls }; for (const [k, v] of Object.entries(once)) assert.equal(v, 1, k);
  S.ctx.IqrorPublic.apply({ teachers: [{ id: 't1', name: 'Sinov Ustoz', suz: 'Fizika', sru: 'Физика' }] }); await sleep(10);
  assert.deepEqual({ ...S.calls, rat: 0 }, { ...once, rat: 0 }); assert.match(S.$('#kab-rating').innerHTML, /Sinov Ustoz/);
});
test('kabinet: pastdagi bo‘limlar ekranga yaqinlashganda yuklanadi; avtobus yashirin sahifada so‘ralmaydi', async () => {
  const seen = []; class IO { constructor(cb) { this.cb = cb; } observe(el) { seen.push([el, this.cb]); } disconnect() {} }
  const S = site({ ans: [], io: IO }); await S.show(); for (const k of ['getAttendance', 'getHomework', 'getExams', 'getTimetable', 'fb']) assert.equal(S.calls[k], undefined, k); assert.equal(S.calls.getInvoices, 1);
  seen.forEach(([el, cb]) => cb([{ target: el, isIntersecting: true }])); await sleep(5); for (const k of ['getAttendance', 'getHomework', 'getExams', 'getTimetable', 'fb']) assert.equal(S.calls[k], 1, k);
  assert.match(SRC, /const tick=async\(\)=>\{\s*if\(\$\("#bus-map"\)!==mapEl\)[^\n]*\n\s*if\(document\.hidden\) return;/);
});
test('rasmiy profil: biror bo‘lim o‘qilmasa hujjat chiqmaydi', async () => {
  const S = site({ ans: n => n === 'getMonitoring' ? null : n === 'getStudentPrivate' ? {} : n === 'getAttendance' ? { total: 0, recent: [] } : [] }); S.ctx.printed = 0; vm.runInContext("printDoc=()=>{ printed++; }", S.ctx);
  await vm.runInContext("downloadParentProfile({id:'IQ-1',name:'S',g:5,lng:'uz'}, null)", S.ctx); assert.equal(S.ctx.printed, 0); assert.match(S.alerts[0], /hujjat tayyorlanmadi/);
});
test('aloqa: sozlama o‘qilmaguncha «—» (to‘qima raqam yo‘q, ?demo=1 saytda ishlamaydi); kelgach — haqiqiysi va havolasi', () => {
  for (const search of ['', '?demo=1']) { const S = site({ hash: '', search }); for (const i of ['#c-address', '#c-phone', '#c-telegram', '#c-hours']) assert.equal(S.$(i).textContent, '—', i); assert.equal(S.$('#c-phone').href, undefined);
    S.ctx.IqrorPublic.apply({ contact: { phone: '+998 00 111 22 33', telegram: '@sinov', address_uz: 'Sinov manzil', hours_uz: '' } });
    assert.deepEqual([S.$('#c-phone').textContent, S.$('#c-phone').href, S.$('#c-telegram').href, S.$('#c-address').textContent, S.$('#c-hours').textContent], ['+998 00 111 22 33', 'tel:+998001112233', 'https://t.me/sinov', 'Sinov manzil', '—']); }
  assert.match(H, /<input name="phone" type="tel" inputmode="tel" autocomplete="tel" required/);
});

// ---- ikkinchi modul: farzandlar (haqiqiy kod bo'lagi) ----
const M = (a, b) => { const i = H.indexOf(a), j = H.indexOf(b, i); assert.ok(i > 0 && j > i, a); return H.slice(i, j); };
function kids({ claims = [{ id: 'c1', uid: 'U', studentId: 'IQ-1', status: 'active' }], role = 'parent' } = {}) {
  const S = { claims, bad: '', asked: 0, ui: [], students: 0 }, DB = { child_claims: () => S.claims, students: () => [{ id: 'IQ-1', studentId: 'IQ-1', name: 'Sinov', grade: 5 }] };
  const ctx = vm.createContext({ console, S, Date, db: {}, doc: (_d, t, id) => ({ t, id }), collection: (_d, t) => t, where: (f, _o, v) => ({ f, v }), query: (t, w) => ({ t, w }), window: { IqrorPublic: { setChildren: m => { S.map = m; }, text: k => k } }, document: { getElementById: () => null },
    getDocs: async q => { if (S.bad.includes(q.t)) throw new Error('Failed to fetch'); return { docs: DB[q.t]().filter(r => r[q.w.f] === q.w.v).map(r => ({ id: r.id, data: () => ({ ...r }) })) }; },
    getDoc: async r => { if (S.bad.includes(r.t)) throw new Error('Failed to fetch'); return { id: r.id, exists: () => r.t === 'users', data: () => ({ role }) }; },
    deleteDoc: async r => { if (S.bad.includes('delete')) throw new Error('Failed to fetch'); if (!S.bad.includes('rls')) S.claims = S.claims.filter(c => c.id !== r.id); }, updateDoc: async () => {}, fsMod: { rpc: async () => ({ ok: true, studentId: 'IQ-1' }) },
    setAuthUI: u => S.ui.push(u), askRole: () => { S.asked++; }, kabRefresh: () => {}, onAuthStateChanged: (_a, cb) => { S.cb = cb; }, auth: {} });
  vm.runInContext('let justLoggedIn=true, currentUser=null, childIds=[], activeChild="", userRole=null, loadErr=false, pendingChildIds=[]; const kabTxt=k=>k;' + M('      async function persistChildren(){', '      buildAuthUI();') + M('let kabUid;', '\n      function buildAuthUI(){') + ';this.A=window.IqrorAuth;', ctx);
  return { S, A: ctx.A, login: () => S.cb({ uid: 'U', email: 'x', getIdTokenResult: async () => null }) };
}
test('farzandlar: ro‘yxat, hisob yoki karta o‘qilmasa — loadFailed; rol so‘ralmaydi; reload tiklaydi', async () => {
  for (const bad of ['child_claims', 'users', 'students']) { const K = kids(); K.S.bad = bad; await K.login(); assert.equal(K.A.loadFailed(), true, bad); assert.equal(K.S.asked, 0, bad); K.S.bad = ''; await K.A.reload(); assert.equal(K.A.loadFailed(), false); assert.deepEqual([...K.A.getChildIds()], ['IQ-1']); assert.equal(K.S.map['IQ-1'].name, 'Sinov'); }
  const N = kids({ role: '' }); await N.login(); assert.equal(N.S.asked, 1, 'roli haqiqatan yo‘q — so‘raladi');
});
test('farzandni olib tashlash: xato yoki baza o‘chirmagan bo‘lsa — ok:false va farzand qoladi; bog‘lash: ro‘yxat o‘qilmasa «kod noto‘g‘ri» emas', async () => {
  for (const bad of ['delete', 'rls', 'child_claims']) { const K = kids(); await K.login(); K.S.bad = bad; assert.equal((await K.A.removeChild('IQ-1')).ok, false, bad); assert.deepEqual([...K.A.getChildIds()], ['IQ-1']); }
  const K = kids(); await K.login(); assert.equal((await K.A.removeChild('IQ-1')).ok, true); assert.deepEqual([...K.A.getChildIds()], []);
  K.S.bad = 'child_claims'; const r = await K.A.addChild('IQ-1', 'X'); assert.deepEqual([r.ok, r.err, r.msg], [false, 'net', 'kab_claimed_bad']);
});
test('farzandlar: sinf rahbaridagi va rad etilgan so‘rov alohida o‘qiladi, farzand bo‘lib ko‘rinmaydi; rad etilgani × bilan olinadi', async () => {
  const c = (id, status, review) => ({ id: 'c' + id, uid: 'U', studentId: 'IQ-' + id, status, review });
  const K = kids({ claims: [c(1, 'active'), c(2, 'pending', 'curator'), c(3, 'pending', 'nocurator'), c(4, 'pending', null), c(5, 'rejected', 'curator')] }); await K.login();
  assert.deepEqual([[...K.A.getChildIds()], [...K.A.getPendingChildIds()], [...K.A.getCuratorChildIds()], [...K.A.getRejectedChildIds()]], [['IQ-1'], ['IQ-2', 'IQ-3', 'IQ-4'], ['IQ-2'], ['IQ-5']]);
  assert.equal((await K.A.removeChild('IQ-5')).ok, true); assert.deepEqual([...K.A.getRejectedChildIds()], []);
});
