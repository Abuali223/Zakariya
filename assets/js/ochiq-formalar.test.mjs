// ochiq-formalar.test.mjs — index.html (qabul arizasi) va imtihon.html (o'qituvchilar tanlovi): serverdagi tekshiruv orqali yuborish.
//   node assets/js/ochiq-formalar.test.mjs   — sahifalardagi haqiqiy kod, soxta server bilan.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const R = f => readFileSync(new URL('../../' + f, import.meta.url), 'utf8');
const IDX = R('index.html'), IMT = R('imtihon.html'), SQL = R('migration/public-forms.sql');
const reasons = fn => { const a = SQL.indexOf('function public.' + fn); const b = SQL.slice(a, SQL.indexOf('end $$', a)); return [...new Set([...b.matchAll(/'reason', '(\w+)'/g)].map(m => m[1]).concat('busy', 'phone_limit'))]; };

// index.html: forma ishlovchisi — soxta DOM bilan
async function send(answer, lang = 'uz') {
  const a = IDX.indexOf('$("#enroll-form").addEventListener("submit"'); const src = IDX.slice(a, IDX.indexOf('\n});', a) + 4);
  let h = null; const btn = { disabled: false }, th = { hidden: true, style: {}, textContent: '' }; let sent = null;
  const f = { elements: { name: { value: ' Sinov ' }, phone: { value: '+998 90 000 00 01' }, grade: { value: '5' }, direction: { value: 'IT' } }, querySelector: () => btn, reset() {}, addEventListener: (_e, fn) => { h = fn; } };
  const $ = q => q === '#enroll-form' ? f : th;
  const window = { IqrorFB: { submitEnrollment: async d => { sent = d; if (answer instanceof Error) throw answer; return answer; } } };
  new Function('$', 'window', 'T', 'lang', 'setTimeout', 'renderDirs', 'renderGradeSelect', src)($, window, { uz: { f_thanks: 'RAHMAT' }, ru: { f_thanks: 'СПАСИБО' } }, lang, () => {}, () => {}, () => {});
  await h({ preventDefault() {}, currentTarget: f });
  return { th, btn, sent };
}
test('qabul arizasi: ok — rahmat; har rad sababiga aniq matn (uz, ru); xato va eski javob — «telefon qiling»', async () => {
  assert.equal((await send({ ok: true })).th.textContent, 'RAHMAT');
  const seen = new Set();
  for (const r of reasons('site_enroll')) for (const l of ['uz', 'ru']) {
    const x = await send({ ok: false, reason: r }, l);
    assert.ok(x.th.hidden === false && x.th.textContent.length > 15 && x.btn.disabled === false, r + ' ' + l);
    assert.ok(!/undefined|Yuborishda xatolik|Ошибка отправки/.test(x.th.textContent), 'sababi aytilsin: ' + r);
    seen.add(x.th.textContent);
  }
  assert.equal(seen.size, reasons('site_enroll').length * 2);
  for (const bad of [null, false, { ok: false }, new Error('x')]) assert.match((await send(bad)).th.textContent, /telefon qilib/);
});
test('qabul arizasi RPC orqali ketadi, jadvalga to‘g‘ridan-to‘g‘ri emas', async () => {
  const m = /async submitEnrollment\(data\)\{.*\},/.exec(IDX)[0];
  assert.ok(!/addDoc\(fsMod\.collection\(db,'enrollments'\)/.test(IDX));
  const calls = []; const mk = rpc => new Function('db', 'fsMod', 'return ({' + m + '})')({}, { rpc });
  assert.deepEqual(await mk(async (fn, p) => { calls.push([fn, p]); return { ok: true }; }).submitEnrollment({ name: 'a' }), { ok: true });
  assert.deepEqual(calls, [['site_enroll', { p: { name: 'a' } }]]);
  assert.deepEqual(await mk(async () => { throw new Error('tarmoq'); }).submitEnrollment({}), { ok: false });
});
test('imtihon: telefon qoidasi imtihondan oldin tekshiriladi; server rad sabablarining hammasiga matn bor; javoblar joyida qoladi', () => {
  const pick = re => re.exec(IMT)[0];
  const { EXAM_ERR, phoneOk } = new Function(pick(/const EXAM_ERR = [\s\S]*?\};/) + pick(/const phoneOk = .*;/) + 'return { EXAM_ERR, phoneOk };')();
  for (const r of reasons('exam_submit')) assert.ok(EXAM_ERR[r] && EXAM_ERR[r].length > 10, r);
  for (const v of ['', '+998 90 123 45 67', '901234567', '(74) 222-33-44', '+7 903 157 11 24']) assert.equal(phoneOk(v), true, v);
  for (const v of ['12345', 'bilmayman', '9012345678901234', 'tel 901234567']) assert.equal(phoneOk(v), false, v);
  assert.ok(IMT.indexOf('if(!phoneOk(phone))') < IMT.indexOf("getDoc(doc(db,'exam_questions'"), 'savollar ochilishidan oldin');
  assert.ok(IMT.includes("rpc('exam_submit', { p:{ name, phone, specialty:spec, answers } })") && !/addDoc/.test(IMT));
  assert.ok(/catch\(err\)\{[\s\S]{0,300}err\.say \|\|[\s\S]{0,200}btn\.disabled=false/.test(IMT));
});
