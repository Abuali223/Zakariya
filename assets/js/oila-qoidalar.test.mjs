// oila-qoidalar.test.mjs — egasining ikki qarori (2026-12-29) admin panelda: avans faqat aka-ukaga (Moliya menejeri), telefoni kartaga mos kelmagan
//   ota-ona hisobini sinf rahbari tasdiqlaydi.   node --test assets/js/oila-qoidalar.test.mjs
//   admin.html moduli to'liq ishlaydi (tests/panel-stend.mjs), DOM va baza — soxta. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { boot, El, sleep } from '../../tests/panel-stend.mjs';

const plain = x => JSON.parse(JSON.stringify(x)), calls = (S, f) => S.log.filter(l => l.rpc === f).map(l => plain(l.p || {})), last = S => S.toasts.at(-1) || '';
const err = (code, message) => Object.assign(new Error(message), { code });

test('familiya o‘zaklari bazadagi qoida bilan bir xil (umumiy ro‘yxat)', () => {
  const SQL = readFileSync(new URL('../../migration/test-oila-qoidalar.sql', import.meta.url), 'utf8').split('/*stems*/')[1], S = boot({});
  const rows = [...SQL.matchAll(/\('((?:[^']|'')*)', '([^']*)', '([^']*)'\)/g)]; assert.ok(rows.length >= 8);
  for (const [, x, a, b] of rows) { const n = x.replace(/''/g, "'"); assert.equal(S.ev('pmSurnameStems')(n).join(','), a, n); assert.equal(S.ev('pmSurnameStems')(n, true).join(','), b, n + ' (familiya)'); }
});

const Q = [{ id: 'P__1', name: 'Sinov <Ota>', phone: '998000005099', role: 'parent', child: 'Sinov Bola', grade: 5, letter: 'A', lang: 'uz', at: '2026-12-29T10:00:00Z', why: 'other' }, { id: 'P__2', name: '', phone: '', role: 'parent', child: 'Sinov Uka', grade: 5, letter: 'A', lang: 'uz', at: null, why: 'no_phone' }];
const as = (S, o) => { S.ctx.__role({ role: 'teacher', roles: ['teacher'], isAdmin: false, assignedClasses: [], assignedSubjects: [], homeroomClasses: [], ...o }); return S; };

test('«Tasdiqlash» — faqat sinf rahbari / kuratorga; kirganda birinchi ochiladigan bo‘lim o‘zgarmaydi', () => {
  const S = boot({}), tabs = o => plain(as(S, o).ev('allowedTabs')());
  assert.ok(!tabs({}).includes('approvals'), 'sinfsiz o‘qituvchi'); assert.ok(!tabs({ assignedClasses: ['uz-5-A'] }).includes('approvals'), 'faqat fan o‘qituvchisi');
  const t = tabs({ homeroomClasses: ['uz-5-A'] }); assert.ok(t.includes('approvals')); assert.notEqual(t[0], 'approvals');
  assert.ok(tabs({ role: 'kurator', roles: ['kurator'], assignedClasses: ['uz-6-B'] }).includes('approvals'), 'eski biriktiruvli kurator');
  as(S, { role: 'hr', roles: ['hr'], homeroomClasses: ['uz-5-A'] }); assert.equal(S.ev('curLinkOk')(), false, 'sobiq rahbar (bazada ham ruxsat yo‘q)');
  assert.equal(tabs({ role: 'finance_mgr', roles: ['finance_mgr'] })[0], 'approvals', 'avvalgi tasdiqlovchida navbat birinchi');
});

test('sinf rahbari navbati: ism, telefon, bola, sabab; tasdiq va rad; Direktorga o‘tgani va ruxsat yo‘qligi aytiladi', async () => {
  let ans = { ok: true, status: 'active' }; const S = as(boot({ rpc: { child_claim_queue: async () => Q, child_claim_decide: async () => { if (ans instanceof Error) throw ans; return ans; } } }), { homeroomClasses: ['uz-5-A'] });
  const box = new El(), draw = async () => { await S.ev('renderCurLinkQueue')(box); return box.innerHTML.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' '); };
  const t = await draw(); assert.match(t, /Sinov &lt;Ota&gt;/); assert.match(t, /\+998000005099/); assert.match(t, /Sinov Bola/); assert.match(t, /mos kelmadi/); assert.match(t, /Hisobda telefon raqami yo‘q/);
  assert.ok(!S.log.some(l => l.t), 'jadvallar o‘qilmaydi');
  await box.querySelectorAll('[data-curok]')[0].fire('click'); await sleep(5); assert.deepEqual(calls(S, 'child_claim_decide'), [{ p_id: 'P__1', p_approve: true }]); assert.match(last(S), /Tasdiqlandi/);
  await draw(); await box.querySelectorAll('[data-curno]')[1].fire('click'); await sleep(5); assert.deepEqual(calls(S, 'child_claim_decide')[1], { p_id: 'P__2', p_approve: false });
  for (const [a, re] of [[{ ok: false, reason: 'director' }, /Direktorga o‘tdi/], [{ ok: false, reason: 'not_pending' }, /allaqachon ko‘rib chiqilgan/], [err('42501', 'x'), /siz tasdiqlay olmaysiz/], [new Error('Failed to fetch'), /Xatolik/]]) {
    ans = a; await draw(); await box.querySelectorAll('[data-curok]')[0].fire('click'); await sleep(5); assert.match(last(S), re); }
  const O = as(boot({}), { homeroomClasses: ['uz-5-A'] }), b2 = new El(); await O.ev('renderCurLinkQueue')(b2); assert.match(b2.innerHTML, /so‘rov yo‘q/, 'funksiya yo‘q (eski baza) — bo‘sh navbat');
});

test('Direktor: sanoqda faqat o‘zini kutayotganlari; rahbar ko‘rayotgani va rahbarsiz sinf belgilanadi', async () => {
  const cl = (n, review) => ({ id: 'U' + n + '__T-1', uid: 'U' + n, studentId: 'T-1', status: 'pending', review, created: '2026-12-2' + n });
  const S = boot({ T: { child_claims: [cl(1, 'curator'), cl(2, 'nocurator'), cl(3, null)], students: [{ id: 'T-1', studentId: 'T-1', name: 'Sinov Bola', grade: 5, classLetter: 'A', lang: 'uz' }], users: [{ id: 'U1', name: 'Bir', role: 'parent' }, { id: 'U2', name: 'Ikki', role: 'parent' }, { id: 'U3', name: 'Uch', role: 'parent' }], student_private: [] },
    rpc: { child_claim_queue: async () => [{ id: 'U1__T-1', curators: ['Sinov Rahbar'] }] } });
  const q = S.ctx.__T.APPROVAL_QUEUES.find(x => x.key === 'childlink'); assert.equal(await q.count(), 2);
  const box = new El(); await q.render(box); const cards = box.innerHTML.split('data-cl-card=').slice(1); assert.equal(cards.length, 3);
  assert.match(cards[2], /Sinf rahbari tasdiqlaydi: <b>Sinov Rahbar<\/b>/, 'rahbarniki — oxirida'); assert.match(cards[0], /rahbar yo‘q — siz tasdiqlaysiz/); assert.doesNotMatch(cards[1], /[Rr]ahbar/);
});

const move = async (r, o = {}, role = { role: 'finance_mgr', roles: ['finance_mgr'] }) => { const S = as(boot({ rpc: { credit_move_kids: async () => r, ...o } }), role), box = new El(), btn = new El(); S.$$ = box;
  const g = S.ctx.document.getElementById, q = S.ctx.document.querySelector; S.ctx.document.querySelector = s => { const m = /^#(ph-sib[\w-]*)$/.exec(s); return m ? box.byId(m[1]) : q.call(S.ctx.document, s); }; void g;
  await S.ev('creditMoveBox')(box, 'T-1', 'Sinov Aka', 500000, btn); return { S, box }; };
const KIDS = [{ sid: 'T-2', name: 'Sinov Uka', grade: 3, letter: 'A' }];

test('avans ko‘chirish oynasi: begona bola yo‘q, sabab aytiladi; Direktorga — kim ko‘chirishi', async () => {
  const N = await move({ ok: true, can: true, kids: [], hint: 'Ikkala bola kartasida bir xil ota-ona telefoni yo‘q.' }); assert.match(N.box.innerHTML, /Ko‘chirib bo‘lmaydi.*bir xil ota-ona telefoni yo‘q/s); assert.equal(N.box.byId('ph-sib-go'), null);
  const D = await move({ ok: true, can: false, kids: KIDS }, {}, { role: 'director', roles: ['director'], isAdmin: true }); assert.match(D.box.innerHTML, /Moliya menejeri<\/b> ko‘chiradi/); assert.equal(D.box.byId('ph-sib-go'), null);
});
test('avans ko‘chirish: izoh va summa tekshiriladi; bitta kalit — qayta bosilsa takror ko‘chmaydi; server radi ko‘rinadi', async () => {
  let ans = { ok: false, reason: 'not-siblings', error: 'Avans faqat aka-uka o‘rtasida' }; const { S, box } = await move({ ok: true, can: true, kids: KIDS }, { reattribute_avans: async () => ans });
  const go = box.byId('ph-sib-go'), n = () => calls(S, 'reattribute_avans'); box.byId('ph-sib-to').value = 'T-2';
  await go.onclick(); assert.match(last(S), /Izoh yozing/); box.byId('ph-sib-note').value = 'ukasiga'; box.byId('ph-sib-amt').value = '600 000'; await go.onclick(); assert.match(last(S), /oshmasin/); assert.equal(n().length, 0);
  box.byId('ph-sib-amt').value = '200 000'; await go.onclick(); assert.match(last(S), /faqat aka-uka/); assert.equal(go.disabled, false);
  ans = { dup: true }; await go.onclick(); assert.match(last(S), /ko‘chirildi/); const [a, b] = n(); assert.equal(a.p_ref, b.p_ref); assert.deepEqual({ ...a, p_ref: 0 }, { p_from: 'T-1', p_to: 'T-2', p_amount: 200000, p_note: 'ukasiga', p_ref: 0 });
});
