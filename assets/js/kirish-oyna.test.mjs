// kirish-oyna.test.mjs — index.html kirish oynalari: Enter bilan yuborish, klaviatura yetadigan tugmalar, xato matnlari, tasdiqlanmagan email,
//   ruscha matn, parolni tiklash belgisi.   node --test assets/js/kirish-oyna.test.mjs   — haqiqiy kod, soxta DOM va server.
import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import { El, sleep } from '../../tests/panel-stend.mjs';
const H = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
const M = (a, b) => { const i = H.indexOf(a), j = H.indexOf(b, i); assert.ok(i > 0 && j > i, a); return H.slice(i, j); };
const SRC = M("      const L=(uz,ru)=>document.documentElement.lang", '      const kabTxt=k=>') + M('      function openPhoneAuth(startMode){', '      function askRole(user){') + 'this.X={openPhoneAuth,openAuthModal,checkPasswordRecovery,authErrText,get j(){return justLoggedIn}};';

function page({ lang = 'uz', api = {}, auth = {} } = {}) {
  const top = [], log = [], alerts = []; El.prototype.setSelectionRange = () => {};
  const document = { documentElement: { lang }, body: { appendChild: e => { e.parentNode = 1; e.remove = () => { e.parentNode = null; top.splice(top.indexOf(e), 1); }; top.push(e); } }, createElement: () => { const e = new El(); e.style = { cssText: '' }; return e; }, activeElement: null, addEventListener() {}, removeEventListener() {},
    getElementById: i => { for (const e of top) { if (e.id === i) return e; const r = e.byId(i); if (r) return r; } return null; } };
  const AuthAPI = { normPhone: v => { const d = v.replace(/\D/g, ''); return d.length === 12 ? d : ''; }, maskPhone: v => v, validatePassword: p => ({ ok: p.length > 7, errors: p.length > 7 ? [] : ['Parol qisqa'], checks: {} }), prettyPhone: p => '+' + p,
    login: async (...a) => { log.push(['login', ...a]); return { ok: false, error: 'x' }; }, requestOtp: async (...a) => { log.push(['otp', ...a]); return { ok: true }; }, verifyOtp: async (...a) => { log.push(['verify', ...a]); return { ok: true, ticket: 't' }; }, register: async (...a) => { log.push(['register', ...a]); return { ok: true, pending: true }; }, ...api };
  const ctx = vm.createContext({ console, document, AuthAPI, window: { IQ_RECOVERY: true }, setTimeout: f => { f(); return 0; }, setInterval: () => 1, clearInterval() {}, alert: m => alerts.push(m), history: { replaceState() {} }, location: { pathname: '/' }, auth: {}, currentUser: null, userRole: null, setAuthUI() {}, googleSignIn: async () => {},
    signInWithEmailAndPassword: async (_a, ...x) => { log.push(['in', ...x]); }, createUserWithEmailAndPassword: async (_a, ...x) => { log.push(['up', ...x]); return { user: {}, needsConfirm: true }; }, updateProfile: async () => { log.push(['profile']); }, sendPasswordResetEmail: async (_a, e) => { log.push(['reset', e]); }, updatePassword: async (_a, p) => { log.push(['newpass', p]); }, ...auth });
  vm.runInContext('let justLoggedIn=false;' + SRC, ctx);
  const $ = i => document.getElementById(i), enter = async f => { await $(f).onsubmit({ preventDefault() {} }); await sleep(2); };
  return { ctx, $, log, alerts, top, enter, X: ctx.X, html: () => top.map(e => { const w = x => { let h = x._h; for (const k of x._kids.values()) h += w(k); return h; }; return w(e); }).join('') };
}
test('telefon oynasi: har qadam Enter bilan yuboriladi, ikki marta ketmaydi; parol menejeri uchun belgilar bor', async () => {
  let go; const P = page({ api: { login: async (...a) => { P.log.push(['login', ...a]); await new Promise(r => { go = r; }); return { ok: false, error: 'x' }; } } }); P.X.openPhoneAuth('login');
  assert.match(P.html(), /<form id="ph-body"/); assert.match(P.html(), /id="ph-phone"[^>]*autocomplete="username" aria-label="Telefon raqami"/); assert.match(P.html(), /id="ph-pass"[^>]*autocomplete="current-password" aria-label="Parol"/); assert.match(P.html(), /<button type="submit" id="ph-go"/);
  P.$('ph-phone').value = '+998 00 111 22 33'; P.$('ph-pass').value = 'sir'; P.enter('ph-body'); P.enter('ph-body'); assert.deepEqual(P.log, [['login', '998001112233', 'sir']]); go();
  const R = page(); R.X.openPhoneAuth('register'); R.top[0].querySelectorAll('[data-role]'); R.$('ph-tologin').onclick(); R.$('ph-forgot').onclick(); R.$('ph-phone').value = '+998 00 111 22 33'; await R.enter('ph-body'); assert.deepEqual(R.log, [['otp', '998001112233', 'reset']]);
  R.$('ph-code').value = '123456'; await R.enter('ph-body'); assert.deepEqual(R.log[1], ['verify', '998001112233', 'reset', '123456']); assert.ok(R.$('ph-pass2'));
});
test('kirish oynalarida href’siz <a> yo‘q — hamma amal <button>', () => {
  const s = M('      function openPhoneAuth(startMode){', '      function askRole(user){'); assert.doesNotMatch(s, /<a\s/); assert.doesNotMatch(s, /<button (?!type=)/);
});
test('email oynasi: ro‘yxatdan o‘tishda seans kelmasa — oyna yopilmaydi, nima qilish aytiladi; xato matnlari tushunarli', async () => {
  const P = page(); P.X.openAuthModal(); P.$('am-toggle').onclick(); P.$('am-email').value = 'a@example.org'; P.$('am-pass').value = 'Sinov1234'; await P.enter('am-form');
  assert.deepEqual(P.log, [['up', 'a@example.org', 'Sinov1234']]); assert.equal(P.top.length, 1, 'oyna ochiq'); assert.match(P.$('am-err').textContent, /email tasdiqlanmaguncha kirib bo‘lmaydi.*telefon raqamingiz/); assert.equal(P.$('am-submit').style.display, 'none'); assert.equal(P.X.j, false);
  await P.enter('am-form'); assert.equal(P.log.length, 1); P.$('am-toggle').onclick(); assert.equal(P.$('am-submit').style.display, ''); await P.enter('am-form'); assert.equal(P.log[1][0], 'in'); assert.equal(P.top.length, 0, 'kirdi — yopildi');
  const E = c => P.X.authErrText({ code: c, message: 'x' });
  for (const [c, re] of [['auth/invalid-credential', /Email yoki parol noto‘g‘ri/], ['auth/email-already-in-use', /allaqachon/], ['auth/weak-password', /kuchsiz/], ['auth/invalid-email', /formati/], ['auth/too-many-requests', /Juda ko‘p/], ['auth/email-not-confirmed', /tasdiqlanmaguncha/], ['auth/user-banned', /bloklangan/], ['auth/network-request-failed', /Internet/]]) assert.match(E(c), re);
});
test('ruscha sayt: kirish oynalarining barcha qadamlari ruscha', async () => {
  const uz = /Kirish|Parol|Telefon raq|Ro‘yxat|Hisobingiz|Orqaga|Tasdiq|yuborish|Yopish|Familiya|Yakunlash|belgi|harf|Raqam/; const P = page({ lang: 'ru' });
  const see = () => assert.doesNotMatch(P.html().replace(/id="[^"]*"/g, ''), uz);
  P.X.openPhoneAuth('login'); see(); assert.equal(P.$('ph-title').textContent, 'Вход'); P.$('ph-toreg').onclick(); see(); P.$('ph-tologin').onclick(); P.$('ph-forgot').onclick(); see(); P.$('ph-phone').value = '+998001112233'; await P.enter('ph-body'); see(); P.$('ph-code').value = '123456'; await P.enter('ph-body'); see();
  P.$('ph-x').onclick(); P.X.openAuthModal(); see(); P.$('am-forgot').onclick(); assert.equal(P.$('am-title').textContent, 'Восстановление пароля'); assert.match(P.X.authErrText({ code: 'auth/invalid-credential' }), /Неверный/);
  for (const k of ['auth_login', 'auth_cab', 'auth_pick', 'auth_out', 'role_parent']) assert.equal(H.split(' ').join('\n').split(/[,\s]/).filter(x => x.startsWith(k + ':"')).length, 2, k); assert.match(H, /'Автобус сейчас не в пути\.'/);
});
test('parolni tiklash: belgi sahifa boshida eslab qolinadi — manzil keyin tozalansa ham yangi parol oynasi chiqadi', async () => {
  const s = H.indexOf('window.IQ_RECOVERY ='), line = H.slice(s, H.indexOf('\n', s)); assert.ok(s < H.indexOf('<script type="module">'));
  for (const [hash, want] of [['#access_token=x&type=recovery', true], ['#kabinet', false]]) { const w = {}; vm.runInNewContext(line, { window: w, location: { hash, search: '' } }); assert.equal(w.IQ_RECOVERY, want); }
  const P = page(); P.X.checkPasswordRecovery(); assert.ok(P.$('pw-form')); P.$('pw-new').value = P.$('pw-new2').value = 'Yangi1234'; await P.enter('pw-form'); assert.deepEqual(P.log, [['newpass', 'Yangi1234']]); P.X.checkPasswordRecovery(); assert.equal(P.top.length, 0, 'faqat bir marta');
});
