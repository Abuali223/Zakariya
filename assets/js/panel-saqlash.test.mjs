// panel-saqlash.test.mjs — admin panel: o'qilmagan ma'lumot ustiga «Saqlash» bosilmasin, faqat o'zgargan maydon yozilsin, natija boshqa
//   sinf ekraniga tushmasin.   node --test assets/js/panel-saqlash.test.mjs
//   admin.html moduli to'liq ishlaydi (tests/panel-stend.mjs), DOM va baza — soxta. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { boot, sleep, until } from '../../tests/panel-stend.mjs';

const stu = (n, g, o) => ({ id: 's' + n, studentId: 'T-' + n, name: 'Sinov ' + n, grade: g, classLetter: 'A', lang: 'uz', payStatus: 'faol', order: n, ...o });
const CLS = () => [stu(1, 4), stu(2, 4), stu(3, 4), stu(4, 5), stu(5, 5)];
const net1 = (...bad) => (t, c) => { const id = (c.find(w => w.f === 'id' && w.o === '==') || {}).v; if (bad.some(b => b === t || b === t + '/' + id)) throw new Error('Failed to fetch'); };
const view = S => S.$('#view').innerHTML;
const pick = async (S, id, v) => { S.$(id).value = v; await S.$(id).fire('change'); await sleep(5); };

test('Narx jadvali: stavka va tasdiq sozlamalari o‘qilmasa — shakl va «Saqlash» yo‘q, qayta urinish bor', async () => {
  const T = { students: CLS(), price_table: [{ id: 'uz-4', grade: 4, lang: 'uz', track: '', amount: 1000000 }], config: [{ id: 'finance', sickRate: 45000, lessonRate: 55000, allowedBreakMin: 30 }] };
  for (const bad of ['config/finance', 'config/monitoring', 'price_table']) {
    const S = boot({ T: structuredClone(T), net: net1(bad) }); await S.ev('renderPriceTable')();
    assert.equal(S.$('#pt-save'), null, bad); assert.match(S.$('#pt-body').innerHTML, /o‘qilmadi|o‘qib bo‘lmadi/);
  }
  const S = boot({ T: structuredClone(T), net: net1('config/finance') }); await S.ev('renderPriceTable')();
  S.net = () => {}; S.$('#pt-body').querySelector('[data-retry]').onclick(); await until(() => S.$('#pt-save'));
  assert.equal(S.$('#pt-sick').value.replace(/\D/g, ''), '45000');
});
test('Narx jadvali: faqat o‘zgargan narx va stavka yoziladi; yo‘q qator va hali yozilmagan stavka — yoziladi', async () => {
  const S = boot({ T: { students: CLS(), price_table: [{ id: 'uz-4', grade: 4, lang: 'uz', track: '', amount: 1000000 }, { id: 'uz-5', grade: 5, lang: 'uz', track: '', amount: 2000000 }],
    config: [{ id: 'finance', sickRate: 45000, lessonRate: 55000, allowedBreakMin: 30, latePenalty: 0, earlyPenalty: 0, breakPenaltyPerHour: 0 }] } });
  await S.ev('renderPriceTable')(); const rows = S.$('#pt-body').querySelectorAll('.pt-amt'); assert.equal(rows.length, 2);
  S.T.price_table[1].amount = 2500000; S.T.config[0].sickRate = 48000;   // shu orada boshqa Direktor o'zgartirdi
  rows.find(r => r.dataset.key === 'uz-4').value = '1 100 000'; S.$('#pt-lesson').value = '60 000'; await S.$('#pt-save').fire('click');
  assert.deepEqual(S.T.price_table.map(r => r.amount), [1100000, 2500000]);
  assert.deepEqual([S.T.config[0].sickRate, S.T.config[0].lessonRate, S.T.config[0].allowedBreakMin], [48000, 60000, 30]);
  const n = S.log.filter(l => l.set).length; await S.$('#pt-save').fire('click'); assert.equal(S.log.filter(l => l.set).length, n, 'o‘zgarish yo‘q — yozuv yo‘q');
  const E = boot({ T: { students: CLS() } }); await E.ev('renderPriceTable')(); await E.$('#pt-save').fire('click');
  assert.deepEqual([E.T.config[0].sickRate, E.T.config[0].lessonRate, E.T.config[0].allowedBreakMin, E.T.config[0].latePenalty], [40000, 40000, 60, 0]); assert.equal(E.T.price_table.length, 2);
});
test('Hisob-faktura: stavka va tasdiq sozlamalari o‘qilmasa — hisoblash to‘xtaydi (standart qiymat olinmaydi)', async () => {
  const S = boot({ T: { students: CLS(), config: [{ id: 'finance', sickRate: 45000 }] }, net: net1('config/finance') });
  await assert.rejects(S.ev('pmLoadCtx')('2026-11', S.T.students, 0), /sozlamalari o‘qilmadi/);
});
test('Dars jadvali, imtihonlar, to‘lov eslatmasi, imtihon savollari, AI: o‘qilmasa — bo‘sh shakl va «Saqlash» chiqmaydi', async () => {
  const S = boot({ T: { students: CLS(), timetable: [{ id: 'uz-4-A', classKey: 'uz-4-A', days: { mon: [{ time: '08:00', subject: 'Fizika' }] } }] }, net: net1('timetable') });
  await S.ev('renderTimetable')(); await pick(S, '#tt-class', 'uz-4-A'); assert.equal(S.$('#tt-save'), null); assert.match(S.$('#tt-body').innerHTML, /Dars jadvali o‘qilmadi/);
  S.net = () => {}; S.$('#tt-body').querySelector('[data-retry]').onclick(); await until(() => S.$('#tt-save')); assert.match(S.$('#tt-body').innerHTML, /Fizika/);
  const N = boot({ T: { pay_notes: [{ id: 'T-1', note: 'eski' }] }, net: net1('pay_notes') }); N.$('#modal'); await N.ev('openPayNote')('T-1', 'Sinov');
  assert.equal(N.$('#pn-txt'), null); assert.equal(N.$('#pn-save').onclick, undefined); assert.match(N.$('#pn-body').innerHTML, /Eslatma o‘qilmadi/);
  const Q = boot({ T: { exam_questions: [{ id: 'x', questions: [{ text: 'a' }] }] }, net: net1('exam_questions') }); const mb = new Map(), q0 = Q.ctx.document.querySelector;
  Q.ctx.document.querySelector = s => /^#modal \./.test(s) ? (mb.get(s) || mb.set(s, new (Q.$('#modal').constructor)()).get(s)) : q0(s);
  await Q.ev('openExamQuestions')('Matematika'); assert.match(mb.get('#modal .modal-b').innerHTML, /savollari o‘qilmadi/); assert.equal(Q.$('#eq-save'), null); assert.ok(!mb.has('#modal .modal-f'));
  const E = boot({ T: { students: CLS() }, net: net1('exams') }); await E.ev('renderExams')(); await pick(E, '#ex-class', 'uz-4-A'); assert.match(E.$('#ex-body').innerHTML, /Imtihonlar o‘qilmadi/);
  const A = boot({ T: { config: [{ id: 'ai', url: 'https://ai.example.org', enabled: false, keySet: true }] }, net: net1('config/ai') }), made = [], El = A.$('#view').constructor;
  A.ctx.document.createElement = () => { const e = new El(); made.push(e); return e; }; const H = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8'), i = H.indexOf('  let ai={}');
  await A.ev(`(async()=>{ const healthCard=null; ${H.slice(i, H.indexOf('  if(healthCard && healthCard.isConnected)', i))} })`)();
  assert.match(made[0].innerHTML, /AI sozlamalari o‘qilmadi/); assert.doesNotMatch(made[0].innerHTML, /ai-form2/);
});
test('Davomat / monitoring / baholar: sinf bitta so‘rovda o‘qiladi; o‘qilmasa — «Saqlash» yo‘q', async () => {
  const T = { students: CLS(), attendance: [{ id: 'T-2__2026-11', studentId: 'T-2', month: '2026-11', classKey: 'uz-4-A', days: { 10: 'sick' } }],
    monitoring: [{ id: 'T-1__2026-11__matematika', studentId: 'T-1', score: 77, status: 'approved' }], grades: [] };
  const S = boot({ T }); await S.ev('renderAttendance')(); S.$('#att-date').value = '2026-11-10'; const n = S.log.length; await pick(S, '#att-class', 'uz-4-A');
  assert.equal(S.log.slice(n).filter(l => l.t === 'attendance').length, 1); assert.match(S.$('#att-saved-st').innerHTML || view(S) + S.$('#att-body').innerHTML, /1<\/b> \/ 3/);
  S.net = net1('attendance'); await pick(S, '#att-class', 'uz-4-A'); assert.equal(S.$('#att-save'), null); assert.match(S.$('#att-body').innerHTML, /Davomat o‘qilmadi/);
  const M = boot({ T: structuredClone(T) }); await M.ev('renderMonitoring')(); M.$('#mon-subject').value = 'Matematika'; M.$('#mon-period').value = '2026-11'; const k = M.log.length;
  await pick(M, '#mon-class', 'uz-4-A'); assert.equal(M.log.slice(k).filter(l => l.t === 'monitoring' && l.c.some(w => w.o === 'in' && w.v.length === 3)).length, 1);
  assert.ok(!M.log.slice(k).some(l => l.t === 'monitoring' && l.c.some(w => w.f === 'id' && w.o === '=='))); assert.match(M.$('#mon-body').innerHTML, /value="77"/);
  M.net = net1('monitoring'); await pick(M, '#mon-class', 'uz-4-A'); assert.equal(M.$('#mon-save'), null); assert.match(M.$('#mon-body').innerHTML, /o‘qilmadi/);
});
test('Davomat: saqlash paytida sinf almashtirilsa — yangi sinfda «saqlangan» chiqmaydi, xabarda qaysi sinf ekani yoziladi', async () => {
  const S = boot({ T: { students: CLS(), attendance: [] } }); await S.ev('renderAttendance')(); S.$('#att-date').value = '2026-11-10'; await pick(S, '#att-class', 'uz-4-A');
  let go; const gate = new Promise(r => { go = r; }); S.netW = () => gate; const done = S.$('#att-save').fire('click'); await sleep(5);
  await pick(S, '#att-class', 'uz-5-A'); const st = S.$('#att-saved-st'); assert.equal(st.dataset.st, 'none'); go(); await done;
  assert.equal(S.$('#att-saved-st').dataset.st, 'none'); assert.doesNotMatch(st.innerHTML, /saqlangan \(/); assert.equal(S.T.attendance.length, 3);
  assert.ok(S.toasts.some(t => /4-sinf.*2026-11-10: Davomat saqlandi/.test(t)), S.toasts.join('|'));
  S.netW = () => {}; await S.$('#att-save').fire('click'); assert.equal(S.$('#att-saved-st').dataset.st, 'all'); assert.ok(S.toasts.some(t => /^Davomat saqlandi/.test(t)));
});
test('Foydalanuvchi: faqat o‘zgargan maydon yoziladi; shu orada rol / sinf almashgan yoki holat o‘qilmasa — saqlanmaydi', async () => {
  const base = { id: 'u5', role: 'teacher', status: 'active', verified: true, firstName: 'Ali', lastName: 'Sinov', name: 'Ali Sinov', assignedClasses: [], assignedSubjects: [], homeroomClasses: ['uz-4-A'] };
  const open = async (row, o = {}) => { const S = boot({ T: { users: [structuredClone(row)], students: CLS() }, ...o }); const D = S.ctx.document, El = S.$('#view').constructor; let ov = null;
    D.createElement = () => { const e = new El(); if (!ov) { ov = e; e.querySelector = s => e.byId(s.slice(1)); } return e; };
    S.ctx.structuredClone = structuredClone; S.fn.cache.users = [];
    S.ev('openUserEditor')({ ...structuredClone(row), _id: row.id }, { keys: [], classes: {} }, [['teacher', 'T'], ['kassir', 'K'], ['zavuch', 'Z']], {});
    ov.byId('u-role').value = row.role; return { S, el: id => ov.byId(id) }; };
  const upd = S => S.log.filter(l => l.upd === 'users');
  const A = await open(base); A.el('u-first').value = 'Vali'; await A.el('u-save').onclick();
  assert.equal(upd(A.S).length, 1); assert.deepEqual(Object.keys(upd(A.S)[0].d).sort(), ['firstName', 'homeroomClasses', 'lastName', 'name', 'updatedAt']);
  assert.deepEqual([A.S.T.users[0].name, A.S.T.users[0].role, A.S.T.users[0].homeroomClasses], ['Vali Sinov', 'teacher', ['uz-4-A']]);
  for (const chg of [{ role: 'zavuch' }, { assignedClasses: ['uz-9-A'] }, { verified: false }, { extraRoles: ['kassir'] }]) {
    const B = await open(base); Object.assign(B.S.T.users[0], chg); B.el('u-first').value = 'Vali'; await B.el('u-save').onclick();
    assert.equal(upd(B.S).length, 0, JSON.stringify(chg)); assert.ok(B.S.toasts.some(t => /^ALERT .*shu orada/.test(t))); }
  const C = await open(base, { net: net1('users') }); C.el('u-first').value = 'Vali'; await C.el('u-save').onclick(); assert.equal(upd(C.S).length, 0); assert.equal(C.el('u-save').disabled, false);
  const R = await open(base); R.el('u-role').value = 'kassir'; await R.el('u-save').onclick(); assert.equal(R.S.T.users[0].role, 'kassir'); assert.ok(!('verified' in upd(R.S)[0].d));
  const P = await open({ ...base, status: 'pending', verified: false }); P.el('u-ver').checked = true; await P.el('u-save').onclick(); assert.deepEqual([P.S.T.users[0].status, P.S.T.users[0].verified], ['active', true]);
});
test('«Tasdiqlash» ochiq turganda kassa navbati kech paydo bo‘lsa — o‘zi qo‘shiladi, boshqa kartalar qayta chizilmaydi', async () => {
  const S = boot({}); S.ev('currentTab="approvals"'); const draws = [];
  S.ev('APPROVAL_QUEUES.splice(0)'); S.fn.APPROVAL_QUEUES.push({ key: 'a', title: 'Birinchi', roles: ['director'], count: async () => 1, render: async el => { draws.push('a'); el.innerHTML = 'A'; } });
  await S.ev('renderApprovals')(); assert.doesNotMatch(view(S), /Kassa: chiqim/);
  const box = S.$('#apq-list'), adds = []; box.insertAdjacentHTML = (w, h) => adds.push(h); S.ev('kassaQueue()'); await sleep(5);
  assert.equal(adds.length, 1); assert.match(adds[0], /Kassa: chiqim va kirim so‘rovlari/); assert.match(adds[0], /id="apq-1"/); assert.deepEqual(draws, ['a']);
  S.ev('kassaQueue()'); assert.equal(adds.length, 1);
  const O = boot({}); O.ev('APPROVAL_QUEUES.splice(0)'); await O.ev('renderApprovals')(); const b2 = O.$('#apq-list'); let n = 0; b2.insertAdjacentHTML = () => n++; O.ev('kassaQueue()'); assert.equal(n, 0, 'bo‘lim ochiq emas');
});
