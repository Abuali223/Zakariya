// sozlama-himoya.test.mjs — admin.html: telefonni almashtirish (joriy parol), qaytarish PIN-kodi (eski PIN), AI kalitini saqlash.
//   node assets/js/sozlama-himoya.test.mjs   — sahifadagi haqiqiy kod, soxta DOM va server bilan.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const R = f => readFileSync(new URL('../../' + f, import.meta.url), 'utf8');
const A = R('admin.html');
const cut = (from, to) => { const a = A.indexOf(from); assert.ok(a > 0, 'topilmadi: ' + from); const b = A.indexOf(to, a); assert.ok(b > a, 'oxiri topilmadi: ' + to); return A.slice(a, b + to.length); };

// ---- telefon almashtirish ----
async function phone(cur, answer) {
  const src = cut("  if(curPhone && $p('pf-ph-start')){", '\n    };\n  }\n');
  const el = {}, said = [], sent = [];
  const $p = id => (el[id] = el[id] || { value: '', disabled: false, textContent: '', innerHTML: '' });
  const AuthAPI = { bindPhoneInput() {}, normPhone: () => '998900000001', currentJwt: async () => 'jwt', requestOtp: async (...a) => { sent.push(a); return answer; } };
  new Function('curPhone', '$p', 'AuthAPI', 'msg', 'INP', 'esc', 'pretty', src)('998900000000', $p, AuthAPI, (t, ok) => said.push([t, !!ok]), '', x => x, x => x);
  $p('pf-ph-start').onclick();
  assert.match(el['pf-ph-area'].innerHTML, /id="pf-ph-cur" type="password" autocomplete="current-password"/);
  $p('pf-ph-cur').value = cur;
  await $p('pf-ph-otp').onclick();
  return { said, sent, el };
}
test('telefon almashtirish: joriy parolsiz so‘rov ketmaydi; parol serverga beriladi; server xabari ko‘rinadi', async () => {
  const a = await phone('', { ok: true });
  assert.equal(a.sent.length, 0); assert.match(a.said[0][0], /Joriy parol/);
  const b = await phone('sinov-parol-1', { ok: true });
  assert.deepEqual(b.sent, [['998900000001', 'change_phone', { jwt: 'jwt', password: 'sinov-parol-1' }]]);
  assert.match(b.el['pf-ph-area'].innerHTML, /pf-ph-confirm/);
  const c = await phone('boshqa', { ok: false, error: 'Joriy parol noto‘g‘ri.' });
  assert.equal(c.said[0][0], 'Joriy parol noto‘g‘ri.'); assert.equal(c.el['pf-ph-otp'].disabled, false);
});

// ---- PIN ----
const pinSetErr = new Function(cut('function pinSetErr(r){', "'PIN saqlanmadi'; }") + '\nreturn pinSetErr;')();
async function pin({ old, neu, answer, hasOld = true }) {
  const src = cut("  $('#sec-form').addEventListener('submit'", "b.textContent='PINni saqlash'; } });");
  let h; const said = [], calls = []; let redraw = 0; const btn = { disabled: false, textContent: '' };
  const $ = q => q === '#sec-form' ? { addEventListener: (_e, f) => { h = f; } } : q === '#sec-pin' ? { value: neu } : q === '#sec-save' ? btn : q === '#sec-pin-old' ? (hasOld ? { value: old } : null) : null;
  new Function('$', 'toast', 'pinRpc', 'rpc', 'pinSetErr', 'setDoc', 'doc', 'db', 'serverTimestamp', 'renderSettings', 'errMsg', src)(
    $, (t, bad) => said.push([t, !!bad]), true, async (f, p) => { calls.push([f, p]); return answer; }, pinSetErr, null, null, null, null, () => { redraw++; }, e => e.message);
  await h({ preventDefault() {} });
  return { said, calls, btn, redraw };
}
test('PIN: eski PIN yozilsa — birga ketadi, yozilmasa — faqat yangisi; serverning har sababiga aniq matn', async () => {
  assert.deepEqual((await pin({ old: '1111', neu: '2222', answer: { ok: true } })).calls, [['refund_pin_set', { p_pin: '2222', p_old: '1111' }]]);
  const first = await pin({ hasOld: false, neu: '2222', answer: { ok: true } });
  assert.deepEqual(first.calls, [['refund_pin_set', { p_pin: '2222' }]]); assert.equal(first.redraw, 1);
  const SQL = R('migration/refund-pin.sql'); const a = SQL.indexOf('function app.refund_pin_try'), b = SQL.indexOf('end $$', SQL.indexOf('function public.refund_pin_set'));
  const rs = [...new Set([...SQL.slice(a, b).matchAll(/'reason', '(\w+)'/g)].map(m => m[1]))];
  assert.deepEqual(rs.slice().sort(), ['locked', 'old_required', 'short', 'wrong']);
  const texts = new Set();
  for (const reason of rs) {
    const x = await pin({ old: '', neu: '2222', answer: { ok: false, reason, left: 3, wait: 61 } });
    assert.equal(x.said[0][1], true); assert.ok(!/undefined|NaN|PIN saqlanmadi/.test(x.said[0][0]), reason);
    assert.equal(x.btn.disabled, false); texts.add(x.said[0][0]);
  }
  assert.equal(texts.size, rs.length);
  assert.match(pinSetErr({ reason: 'old_required' }), /qaytadan kiring va 10 daqiqa/); assert.match(pinSetErr({ reason: 'locked', wait: 61 }), /2 daqiqa/);
});
test('PIN: «Eski PIN» maydoni faqat PIN o‘rnatilgan bo‘lsa chiqadi', () => {
  assert.match(A, /\$\{sec\.refundPin&&pinRpc\?`<div><label>Eski PIN<\/label><input name="old" id="sec-pin-old" type="password"/);
});

// ---- AI kaliti ----
async function ai(key, fail) {
  const src = cut("  $('#ai-form2').addEventListener('submit'", "b.textContent='AI sozlamalarini saqlash'; }\n  });");
  let h; const log = [], said = []; const v = { '#ai-url': { value: 'https://ai.example.org' }, '#ai-key': { value: key }, '#ai-enabled': { value: '1' }, '#ai-save2': {} };
  const $ = q => q === '#ai-form2' ? { addEventListener: (_e, f) => { h = f; } } : v[q];
  new Function('$', 'rpc', 'setDoc', 'doc', 'db', 'serverTimestamp', 'toast', 'renderSettings', 'errMsg', src)(
    $, async (f, p) => { log.push([f, p]); if (fail) throw new Error('rad'); }, async (d, x) => { log.push([d, x]); }, (_d, c, i) => c + '/' + i, {}, () => 'T', (t, bad) => said.push([t, !!bad]), () => {}, e => e.message);
  await h({ preventDefault() {} });
  return { log, said };
}
test('AI kaliti: faqat ai_key_set orqali yoziladi; bo‘sh — kalitga tegilmaydi; rad etilsa «kiritilgan» belgisi qo‘yilmaydi', async () => {
  const cfg = ['config/ai', { url: 'https://ai.example.org', enabled: true, updatedAt: 'T' }];
  assert.deepEqual((await ai('kalit-namuna')).log, [['ai_key_set', { p_key: 'kalit-namuna' }], cfg]);
  assert.deepEqual((await ai('')).log, [cfg]);
  const bad = await ai('x', true); assert.equal(bad.log.length, 1); assert.deepEqual(bad.said, [['Xatolik: rad', true]]);
  assert.ok(!/db,'secrets'/.test(A), 'sahifa maxfiy jadvalga to‘g‘ridan-to‘g‘ri murojaat qilmaydi');
});
