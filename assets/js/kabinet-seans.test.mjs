// kabinet-seans.test.mjs — R9-1 (audit 2026-12-17): seans almashuvi va anonim seans.
//   node --test assets/js/kabinet-seans.test.mjs
//   HAQIQIY kod fayldan o'qiladi (index.html kirish ishlovchisi va getRedirectResult bloki, oquv-platforma.html bulut kirishi) va HAQIQIY shim
//   (sb/firebase-auth.js) bilan ishlatiladi; supabase-js mijozi, baza va DOM — soxta (tarmoqsiz). Ma'lumotlar to'qima.
//   1) index.html: anonim seans (o'quv platformasi) kabinet uchun «kirilmagan»: rol tanlash oynasi chiqmaydi, oldingi farzandlar qolmaydi.
//   2) index.html: foydalanuvchi almashganda barcha shaxsiy holat tozalanadi (users qatori o'qilmasa / yo'q bo'lsa ham eskisi qolmaydi).
//   3) index.html: «endi kirdi» belgisi (justLoggedIn) birinchi almashuvda bir marta ishlatiladi; getRedirectResult har ochilishda emas —
//      faqat shu tabda Google tugmasi bosilib qaytilganda rol so'raydi.
//   4) oquv-platforma.html: anonim kirish FAQAT seans umuman yo'q bo'lsa (boshlang'ich holat aniqlangandan keyin) — mavjud (haqiqiy yoki
//      anonim) seans almashtirilmaydi, anonim hisob har tashrifda yangidan ochilmaydi.
import test from 'node:test';
import assert from 'node:assert/strict';
import { register } from 'node:module';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

register('data:text/javascript,' + encodeURIComponent(`export async function resolve(spec, ctx, next) {
  if (spec.includes('/vendor/supabase-js/')) return { url: 'data:text/javascript,' + encodeURIComponent('export function createClient(){ return {}; }'), shortCircuit: true };
  return next(spec, ctx);
}`));
const { _setClient } = await import(new URL('../../sb/_core.js', import.meta.url).href);

const tick = () => new Promise(r => setTimeout(r, 0));
const settle = () => new Promise(r => setTimeout(r, 30));
const S = (id, user) => ({ access_token: 'at.' + id, user: Object.assign({ id, email: id.toLowerCase() + '@example.org', user_metadata: { displayName: 'Sinov ' + id } }, user || {}) });
const ANON = id => S(id, { email: null, is_anonymous: true, user_metadata: {} });
// Soxta supabase-js auth: getSession / INITIAL_SESSION haqiqiydagidek bir necha taktdan keyin (opt.getSessionTicks); anonim kirish sanaladi.
function fakeClient(initial, opt) {
  const o = opt || {}, subs = new Set(), calls = { anon: 0, signOut: 0 };
  let session = initial || null;
  const client = {
    calls,
    auth: {
      async getSession() { for (let i = 0; i < (o.getSessionTicks || 1); i++) await tick(); return { data: { session } }; },
      onAuthStateChange(cb) { subs.add(cb); (async () => { for (let i = 0; i < (o.eventTicks || 2); i++) await tick(); if (subs.has(cb)) cb('INITIAL_SESSION', session); })();
        return { data: { subscription: { unsubscribe() { subs.delete(cb); } } } }; },
      async signInAnonymously() { calls.anon++; await tick(); session = ANON('anon-' + calls.anon); for (const cb of [...subs]) cb('SIGNED_IN', session); return { data: { user: session.user, session }, error: null }; },
      async signOut() { calls.signOut++; session = null; for (const cb of [...subs]) cb('SIGNED_OUT', null); return { error: null }; },
    },
    fire(ev, s) { session = s; for (const cb of [...subs]) cb(ev, s); },
  };
  return client;
}
let seq = 0;
async function fresh(initial, opt) {
  const client = fakeClient(initial, opt);
  _setClient(client);
  const A = await import(new URL('../../sb/firebase-auth.js?t=' + (++seq), import.meta.url).href);
  return { A, client, auth: A.getAuth() };
}

// ---------------- index.html ----------------
const IDX = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
const cut = (src, a, b, incl) => { const i = src.indexOf(a); const j = i >= 0 ? src.indexOf(b, i) : -1; return i >= 0 && j > i ? src.slice(i, j + (incl ? b.length : 0)) : ''; };
const REDIR_SRC = cut(IDX, 'getRedirectResult(auth).then(', '}).catch(()=>{});', true);
const HANDLER_SRC = cut(IDX, 'let kabUid;', '\n      function buildAuthUI(){', false);
const GOOGLE_SRC = cut(IDX, 'async function googleSignIn(){', '\n      }\n', true);
// users qatorlari: uid -> qator | 'throw' (o'qish xatosi); farzandlar: uid -> [studentId]
function kabinet(A, auth, usersRows, kids, opt) {
  const o = opt || {};
  const ui = { authUI: [], askRole: [], children: [], refresh: 0 };
  const store = new Map(Object.entries(o.session || {}));
  const ctx = vm.createContext({
    onAuthStateChanged: A.onAuthStateChanged, getRedirectResult: A.getRedirectResult, auth, db: {},
    doc: (_d, c, id) => ({ c, id }),
    getDoc: async ref => { const r = usersRows[ref.id]; if (r === 'throw') throw Object.assign(new Error('tarmoq'), { code: 'unavailable' });
      return { exists: () => !!r, data: () => (r ? { ...r } : undefined) }; },
    loadChildIds: async uid => (kids[uid] || []).slice(),
    loadChildren: async ids => { ui.children.push([...ids]); },
    setAuthUI: u => ui.authUI.push(u ? { ...u } : null),
    askRole: u => ui.askRole.push(u && u.uid),
    kabRefresh: () => { ui.refresh++; },
    window: { IqrorPublic: { setChildren: m => ui.children.push(Object.keys(m || {})) } },
    document: { getElementById: () => null },
    sessionStorage: { getItem: k => (store.has(k) ? store.get(k) : null), setItem: (k, v) => store.set(k, String(v)), removeItem: k => store.delete(k) },
    signInWithRedirect: async () => 'redirect', signInWithPopup: async () => 'popup', GoogleAuthProvider: function () {},
    navigator: { userAgent: 'Mozilla/5.0 (X11; Linux x86_64) Chrome/120', platform: 'Linux x86_64', maxTouchPoints: 0 },
    Date,
  });
  vm.runInContext(`var justLoggedIn=${o.justLoggedIn ? 'true' : 'false'}, currentUser=null, childIds=[], activeChild='', userRole=null, pendingChildIds=[];\n`
    + (o.withGoogle ? GOOGLE_SRC + '\n' : '') + REDIR_SRC + '\n' + HANDLER_SRC + '\n;this.__st = () => ({ justLoggedIn, currentUser: currentUser && currentUser.uid, childIds: childIds.slice(), activeChild, userRole, pendingChildIds: pendingChildIds.slice() });'
    + (o.withGoogle ? 'this.__google = googleSignIn;' : ''), ctx);
  // vm ichidagi massivlar boshqa «realm»da — solishtirish uchun shu realmga ko'chiriladi
  ui.st = () => { const s = ctx.__st(); return Object.assign({}, s, { childIds: [...s.childIds], pendingChildIds: [...s.pendingChildIds] }); };
  ui.ctx = ctx; ui.store = store;
  return ui;
}
const PARENT = { role: 'parent', name: 'Sinov Ota', activeChildId: 'IQ-9001' };

test('index.html: kirish ishlovchisi va getRedirectResult bloki topildi (bittadan)', () => {
  assert.ok(REDIR_SRC.length > 0, 'getRedirectResult bloki topilmadi');
  assert.ok(HANDLER_SRC.includes('onAuthStateChanged(auth, async (user)=>{'), 'kirish ishlovchisi topilmadi');
  assert.equal((IDX.match(/getRedirectResult\(auth\)\.then\(/g) || []).length, 1);
  assert.equal((IDX.match(/onAuthStateChanged\(auth, async \(user\)=>\{/g) || []).length, 1);
});

test('index.html: ota-ona kirgan, keyin boshqa tabda anonim seans (o‘quv platformasi) — kabinet «kirilmagan», rol so‘ralmaydi, farzandlar tozalanadi', async () => {
  const { A, client, auth } = await fresh(S('P1'));
  const ui = kabinet(A, auth, { P1: PARENT }, { P1: ['IQ-9001'] });
  await settle();
  assert.deepEqual(ui.st().childIds, ['IQ-9001']);
  assert.equal(ui.st().userRole, 'parent');
  assert.deepEqual(ui.askRole, [], 'rolli ota-onadan rol so‘ralmaydi');
  client.fire('SIGNED_IN', ANON('anon-x'));
  await settle();
  const st = ui.st();
  assert.deepEqual(ui.askRole, [], 'anonim seans uchun rol tanlash oynasi ochilmaydi (avval har ochilishda justLoggedIn=true bo‘lib ochilardi)');
  assert.equal(st.currentUser, null, 'anonim seans kabinet uchun «kirilmagan»');
  assert.deepEqual(st.childIds, [], 'oldingi ota-onaning farzandlari qolmadi');
  assert.equal(st.activeChild, '');
  assert.equal(st.userRole, null);
  assert.equal(ui.authUI.at(-1), null, 'sarlavha — «Kirish» (bo‘sh nomli chip emas)');
});

test('index.html: foydalanuvchi almashdi, yangisining users qatori o‘qilmadi — eski farzandlar / rol qolmaydi', async () => {
  const { A, client, auth } = await fresh(S('P1'));
  const ui = kabinet(A, auth, { P1: PARENT, P2: 'throw' }, { P1: ['IQ-9001'], P2: ['IQ-9002'] });
  await settle();
  client.fire('SIGNED_IN', S('P2'));
  await settle();
  const st = ui.st();
  assert.equal(st.currentUser, 'P2');
  assert.deepEqual(st.childIds, [], 'P1 farzandi P2 ga ko‘rinmaydi');
  assert.equal(st.activeChild, '');
  assert.equal(st.userRole, null, 'P1 roli P2 ga o‘tmadi');
  assert.deepEqual(ui.children.at(-1), [], 'kabinet bo‘sh farzandlar bilan chizildi');
});

test('index.html: «endi kirdi» belgisi bir marta ishlatiladi — keyingi almashuvda rol so‘ralmaydi', async () => {
  const { A, client, auth } = await fresh(null);
  const ui = kabinet(A, auth, { R1: PARENT, N1: null, N2: null }, {});
  await settle();
  ui.ctx.justLoggedIn = true;            // email bilan kirish tugmasi bosildi
  client.fire('SIGNED_IN', S('R1'));     // rolli hisob
  await settle();
  assert.equal(ui.st().justLoggedIn, false, 'belgi birinchi almashuvda ishlatildi (rol bor — so‘ralmadi)');
  assert.deepEqual(ui.askRole, []);
  client.fire('SIGNED_IN', S('N1'));     // boshqa tabda boshqa (rolsiz) hisob — bu tabda «kirish» bo'lmagan
  await settle();
  assert.deepEqual(ui.askRole, [], 'eskirgan belgi bilan boshqa foydalanuvchidan rol so‘ralmadi');
  ui.ctx.justLoggedIn = true;            // shu tabda yangi kirish
  client.fire('SIGNED_IN', S('N2'));
  await settle();
  assert.deepEqual(ui.askRole, ['N2'], 'shu tabda yangi kirgan rolsiz hisobdan rol so‘raldi (bir marta)');
});

test('index.html: getRedirectResult — har ochilishda emas; faqat Google’dan qaytganda (shu tab belgisi) rolsiz hisobdan rol so‘raydi', async () => {
  { const { A, auth } = await fresh(S('N1'));                    // oddiy ochilish: saqlangan seans, rolsiz hisob, belgi yo'q
    const ui = kabinet(A, auth, { N1: null }, {});
    await settle();
    assert.deepEqual(ui.askRole, [], 'sahifa ochilishida rol tanlash oynasi o‘zi chiqmaydi');
    assert.equal(ui.st().justLoggedIn, false); }
  { const { A, auth } = await fresh(ANON('anon-1'));              // anonim seans bilan ochilish
    const ui = kabinet(A, auth, {}, {});
    await settle();
    assert.deepEqual(ui.askRole, [], 'anonim seans — rol so‘ralmaydi'); }
  { const { A, auth } = await fresh(null);                        // Google tugmasi belgi qo'yadi
    const ui = kabinet(A, auth, {}, {}, { withGoogle: true });
    await settle();
    await ui.ctx.__google();
    assert.ok([...ui.store.keys()].some(k => /oauth/i.test(k)), 'Google’ga yo‘naltirishdan oldin shu tabga belgi qo‘yildi'); }
  { const { A, auth } = await fresh(S('N3'));                     // Google'dan qaytildi (belgi bor), rolsiz hisob
    const ui = kabinet(A, auth, { N3: null }, {}, { session: { iqror_oauth: String(Date.now()) } });
    await settle();
    assert.deepEqual(ui.askRole, ['N3'], 'Google’dan qaytgan rolsiz hisobdan rol so‘raldi');
    assert.equal(ui.store.has('iqror_oauth'), false, 'belgi ishlatildi (o‘chirildi)'); }
  { const { A, auth } = await fresh(S('R3'));                     // Google'dan qaytildi, rolli hisob
    const ui = kabinet(A, auth, { R3: PARENT }, {}, { session: { iqror_oauth: String(Date.now()) } });
    await settle();
    assert.deepEqual(ui.askRole, []); }
});

// ---------------- oquv-platforma.html ----------------
const OQ = readFileSync(new URL('../../oquv-platforma.html', import.meta.url), 'utf8');
const OQ_SRC = cut(OQ, 'onAuthStateChanged(auth, async (user) => {', '\n      } catch (e) {', false);
function platform(A, auth) {
  const ui = { status: [], pulls: [], pushes: [] };
  const ctx = vm.createContext({ onAuthStateChanged: A.onAuthStateChanged, signInAnonymously: A.signInAnonymously, auth,
    setStatus: (s, t) => ui.status.push(s + ':' + t), pullMerge: async () => { ui.pulls.push(ctx.uid); }, pushNow: async () => { ui.pushes.push(ctx.uid); }, String });
  vm.runInContext('var uid=null, ready=false;\n' + OQ_SRC, ctx);
  ui.ctx = ctx;
  return ui;
}

test('oquv-platforma.html: bulut kirishi bloki topildi', () => {
  assert.ok(OQ_SRC.includes('signInAnonymously(auth)'), 'blok topilmadi');
});

test('oquv-platforma.html: haqiqiy seans bor (getSession kech keladi, avval «kirilmagan» yetkaziladi) — anonim kirish YO‘Q, o‘sha hisob bilan sinxron', async () => {
  const { A, client, auth } = await fresh(S('P1'), { getSessionTicks: 8, eventTicks: 10 });
  const ui = platform(A, auth);
  await settle(); await settle();
  assert.equal(client.calls.anon, 0, 'kirgan ota-ona seansi anonim bilan almashtirilmadi');
  assert.equal(auth.currentUser && auth.currentUser.uid, 'P1');
  assert.ok(ui.pulls.includes('P1') && ui.pushes.includes('P1'), 'progress — P1 hisobida');
});

test('oquv-platforma.html: anonim seans bor — yangi anonim hisob ochilmaydi (o‘sha hisob qayta ishlatiladi)', async () => {
  const { A, client, auth } = await fresh(ANON('anon-old'), { getSessionTicks: 6 });
  const ui = platform(A, auth);
  await settle(); await settle();
  assert.equal(client.calls.anon, 0);
  assert.ok(ui.pulls.includes('anon-old'));
});

test('oquv-platforma.html: seans umuman yo‘q — bitta anonim kirish', async () => {
  const { A, client, auth } = await fresh(null, { getSessionTicks: 4 });
  const ui = platform(A, auth);
  await settle(); await settle();
  assert.equal(client.calls.anon, 1, 'anonim kirish — bir marta');
  assert.ok(ui.pulls.includes('anon-1'), 'anonim hisob bilan sinxron');
});
