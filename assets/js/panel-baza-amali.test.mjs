// panel-baza-amali.test.mjs — admin panel bazadagi «bitta amal» funksiyalarini ishlatadi; funksiya yo'q (eski baza) — avvalgi yo'l; xato — ko'rinadi:
//   davomat kuni, sinf rahbari, narx jadvali, yengil moliya qatorlari, o'chirishdagi qarz, qaytgan to'lov eslatmasi, vaqti shubhali skanlar,
//   «O'chirilganlar» (ko'rish) va o'zgarishlar tarixi yorliqlari.   node --test assets/js/panel-baza-amali.test.mjs
//   admin.html moduli to'liq ishlaydi (tests/panel-stend.mjs), DOM va baza — soxta. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { boot, sleep, until } from '../../tests/panel-stend.mjs';

const stu = (n, g, o) => ({ id: 's' + n, studentId: 'T-' + n, name: 'Sinov ' + n, grade: g, classLetter: 'A', lang: 'uz', payStatus: 'faol', order: n, ...o });
const CLS = () => [stu(1, 4), stu(2, 4), stu(3, 4), stu(4, 5)];
const err = (code, message, o) => Object.assign(new Error(message), { code }, o);
const pick = async (S, id, v) => { S.$(id).value = v; await S.$(id).fire('change'); await sleep(5); };
const rpcs = (S, f) => S.log.filter(l => l.rpc === f), last = S => S.toasts.at(-1);
const att = async o => { const S = boot({ T: { students: CLS(), attendance: [{ id: 'T-2__2026-11', studentId: 'T-2', month: '2026-11', classKey: 'uz-4-A', days: { '09': 'late', 10: 'sick' } }] }, ...o });
  await S.ev('renderAttendance')(); S.$('#att-date').value = '2026-11-10'; await pick(S, '#att-class', 'uz-4-A'); return S; };

test('Davomat: bitta so‘rov, faqat shu kun; boshqa xodim o‘zgartirgani va yozilmagani aytiladi', async () => {
  let ans; const S = await att({ rpc: { attendance_mark_day: async () => ans } });
  ans = { saved: ['T-1', 'T-2', 'T-3'], kept: [], failed: [] }; const n = S.log.length; await S.$('#att-save').fire('click');
  const c = rpcs(S, 'attendance_mark_day'); assert.equal(c.length, 1); assert.ok(!S.log.slice(n).some(l => l.set || l.t === 'attendance'), 'oy qayta o‘qilmaydi va qator yozilmaydi');
  assert.deepEqual(JSON.parse(JSON.stringify(c[0].p)), { p_class: 'uz-4-A', p_month: '2026-11', p_day: '10', p_marks: [{ sid: 'T-1', s: 'present', was: '', touched: false }, { sid: 'T-2', s: 'sick', was: 'sick', touched: false }, { sid: 'T-3', s: 'present', was: '', touched: false }] });
  assert.equal(S.$('#att-saved-st').dataset.st, 'all'); assert.match(last(S), /^Davomat saqlandi ✓$/);
  ans = { saved: ['T-1'], kept: ['T-2'], failed: [{ sid: 'T-3', err: '42501' }] }; await S.$('#att-save').fire('click');
  assert.equal(rpcs(S, 'attendance_mark_day')[1].p.p_marks[0].was, 'present', 'saqlangan belgi — keyingi saqlash asosi');
  assert.match(last(S), /^!Saqlandi: 1 ta\. SAQLANMADI 1 ta: Sinov 3 \(ruxsat yo‘q\)/);
  ans = { saved: ['T-1', 'T-3'], kept: ['T-2'], failed: [] }; await S.$('#att-save').fire('click'); assert.match(last(S), /1 o‘quvchining belgisini shu orada boshqa xodim/);
});
test('Davomat: funksiya yo‘q — avvalgi yo‘l (oydagi boshqa kunlar saqlanadi); baza rad etsa yoki internet uzilsa — «SAQLANMADI»', async () => {
  const O = await att(); await O.$('#att-save').fire('click'); assert.equal(O.T.attendance.length, 3); assert.deepEqual({ ...O.T.attendance[0].days }, { '09': 'late', 10: 'sick' }); assert.match(last(O), /^Davomat saqlandi/);
  for (const e of [err('22023', 'Davomat: sinf noto‘g‘ri'), new Error('Failed to fetch')]) {
    const S = await att({ rpc: { attendance_mark_day: async () => { throw e; } } }); await S.$('#att-save').fire('click');
    assert.match(last(S), /^!Davomat SAQLANMADI: /); assert.ok(last(S).includes(e.message)); assert.equal(S.T.attendance.length, 1, 'eski yo‘lga jim o‘tilmaydi'); assert.equal(S.$('#att-saved-st').dataset.st, 'partial'); assert.equal(S.$('#att-save').disabled, false); }
});
test('Sinf rahbari: bitta amal; funksiya yo‘q — avvalgi yo‘l; rad etilsa — sababi chaqiruvchiga', async () => {
  const users = () => [{ id: 'a', role: 'kurator', homeroomClasses: ['uz-4-A'], assignedClasses: [] }, { id: 'b', role: 'teacher', homeroomClasses: [], assignedClasses: ['uz-4-A'] }];
  const S = boot({ T: { users: users() }, rpc: { class_supervisor_set: async () => ({ ok: true, changed: 2 }) } });
  assert.equal(await S.ev('reconcileSupervisor')('uz-4-A', null, 'b'), 2); assert.deepEqual({ ...rpcs(S, 'class_supervisor_set')[0].p }, { p_key: 'uz-4-A', p_old: null, p_uid: 'b' });
  assert.ok(!S.log.some(l => l.t === 'users'), 'hamma foydalanuvchi yuklanmaydi');
  const O = boot({ T: { users: users() } }), w = []; O.ctx.writeBatch = () => ({ set: (r, d) => w.push([r.id, JSON.parse(JSON.stringify(d))]), commit: async () => {} });
  assert.equal(await O.ev('reconcileSupervisor')('uz-4-A', null, 'b'), 2); assert.deepEqual(w, [['a', { homeroomClasses: [] }], ['b', { homeroomClasses: ['uz-4-A'] }]]);
  const E = boot({ T: { users: users() }, rpc: { class_supervisor_set: async () => { throw err('P0002', 'Tanlangan xodim hisobi topilmadi'); } } });
  await assert.rejects(E.ev('reconcileSupervisor')('uz-4-A', null, 'x'), /topilmadi/); assert.ok(!E.log.some(l => l.set));
});
test('Narx jadvali: o‘zgarganlari birga yoziladi; rad etilsa — hech biri va stavkalar ham; stavka yozilmasa — aniq aytiladi', async () => {
  const T = () => ({ students: CLS(), price_table: [{ id: 'uz-4', grade: 4, lang: 'uz', track: '', amount: 1000000 }], config: [{ id: 'finance', sickRate: 45000, lessonRate: 55000, allowedBreakMin: 30, latePenalty: 0, earlyPenalty: 0, breakPenaltyPerHour: 0 }] });
  const open = async rpc => { const S = boot({ T: T(), rpc }); await S.ev('renderPriceTable')(); S.$('#pt-body').querySelectorAll('.pt-amt').forEach(e => { e.value = e.dataset.key === 'uz-4' ? '1 100 000' : '2 000 000'; }); S.$('#pt-lesson').value = '60 000'; return S; };
  const S = await open({ price_table_save: async () => ({ ok: true, n: 2 }) }); await S.$('#pt-save').fire('click');
  const c = rpcs(S, 'price_table_save'); assert.equal(c.length, 1); assert.deepEqual(JSON.parse(JSON.stringify(c[0].p.p_rows)), [{ id: 'uz-4', grade: 4, track: '', lang: 'uz', amount: 1100000, order: 0 }, { id: 'uz-5', grade: 5, track: '', lang: 'uz', amount: 2000000, order: 1 }]);
  assert.ok(!S.log.some(l => l.set === 'price_table')); assert.equal(S.T.config[0].lessonRate, 60000); assert.match(S.$('#pt-msg').textContent, /2 ta narx o‘zgardi/);
  await S.$('#pt-save').fire('click'); assert.equal(rpcs(S, 'price_table_save').length, 1, 'o‘zgarish yo‘q — so‘rov yo‘q');
  const E = await open({ price_table_save: async () => { throw err('22023', 'Narx jadvali: «uz-5» narxi noto‘g‘ri — hech narsa saqlanmadi'); } }); await E.$('#pt-save').fire('click');
  assert.match(last(E), /^!SAQLANMADI: .*hech narsa saqlanmadi/); assert.equal(E.T.config[0].lessonRate, 55000); assert.equal(E.T.price_table[0].amount, 1000000);
  const C = await open({ price_table_save: async () => ({ ok: true, n: 2 }) }); C.netW = t => { if (t === 'config') throw new Error('Failed to fetch'); }; await C.$('#pt-save').fire('click'); assert.match(last(C), /^!2 ta narx saqlandi, qolgani SAQLANMADI/);
  const O = await open({}); await O.$('#pt-save').fire('click'); assert.deepEqual(O.T.price_table.map(r => r.amount), [1100000, 2000000]);
});
test('Yengil moliya qatorlari: shakli jadvaldagidek; funksiya yo‘q — butun jadval; boshqa xato — ko‘rinadi, eski yo‘lga jim o‘tilmaydi', async () => {
  const cols = ['id', 'studentId', 'amount'], S = boot({ T: { invoices: [{ id: 'z', amount: 9 }] }, rpc: { fin_rows_lite: async p => ({ cols, rows: [['a', 'T-1', 5], ['b', 'T-2', null]] }) } });
  assert.deepEqual(JSON.parse(JSON.stringify(await S.ev('finRows')('invoices'))), [{ id: 'a', studentId: 'T-1', amount: 5, _id: 'a' }, { id: 'b', studentId: 'T-2', amount: null, _id: 'b' }]); assert.ok(!S.log.some(l => l.t));
  const O = boot({ T: { invoices: [{ id: 'z', amount: 9 }] } }); assert.deepEqual(JSON.parse(JSON.stringify(await O.ev('finRows')('invoices'))), [{ _id: 'z', id: 'z', amount: 9 }]);
  for (const [fn, sel] of [['renderFinance', '#fin-body'], ['renderAccounting', '#ac-body'], ['openFinanceAudit', '#fa-body']]) { const E = boot({ T: { invoices: [{ id: 'z' }] }, rpc: { fin_rows_lite: async () => { throw err('57014', 'vaqt tugadi'); } } }); E.$('#modal');
    await E.ev(fn)(); assert.match(E.$(sel).innerHTML, /Xatolik: 57014|o'qib bo'lmadi \(57014\)/, fn); assert.ok(!E.log.some(l => l.t === 'invoices')); }
});
test('O‘quvchini o‘chirish: to‘lanmagan qarz summasi aytiladi; tarixi o‘qilmasa — alohida ogohlantirish, «yo‘q» deyilsa o‘chirilmaydi', async () => {
  const H = { invoices: 2, paid: 1, payments: 1, credit: 0, attendance: 0, grades: 0, claims: 0, medical: 0, debt: 1500000 };
  const S = boot({ T: { students: CLS() }, rpc: { student_history: async () => H }, }); S.fn.cache.students = CLS().map(x => ({ ...x, _id: x.id })); S.ok = m => !/TARIX bor/.test(m);
  await S.ev('delDoc')('students', 's1', 'Sinov 1'); assert.match(S.confirms.at(-1), /TO‘LANMAGAN QARZ 1\s500\s000 so‘m, 2 hisob-faktura/); assert.match(S.confirms.at(-1), /qarzni undirish/); assert.ok(!S.log.some(l => l.del));
  const E = boot({ T: { students: CLS() }, rpc: { student_history: async () => { throw new Error('Failed to fetch'); } } }); E.fn.cache.students = CLS().map(x => ({ ...x, _id: x.id })); E.ok = m => !/O‘QILMADI/.test(m);
  await E.ev('delDoc')('students', 's1', 'Sinov 1'); assert.match(E.confirms.at(-1), /tarixi .*O‘QILMADI: Failed to fetch/); assert.ok(!E.log.some(l => l.del));
  E.ok = true; await E.ev('delDoc')('students', 's1', 'Sinov 1'); assert.ok(E.log.some(l => l.del === 'students' && l.id === 's1'), 'Direktor baribir desa — o‘chiriladi');
});
test('Bir nechta o‘quvchini o‘chirish: jami qarz va tarixi o‘qilmaganlar aytiladi', async () => {
  const H = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8'), i = H.indexOf('      { const withHist=[], noRead=[];'), src = H.slice(i, H.indexOf("      const btn=$('#stu-buldel')", i)); assert.ok(i > 0);
  const run = (hist, yes) => { const S = boot({ T: {}, rpc: { student_history: async p => hist(p.p_sid) } }); S.fn.cache.students = CLS().map(x => ({ ...x, _id: x.id })); S.ok = yes; return S.ev(`(async ids=>{ ${src} return 'otdi'; })`)(['s1', 's2', 's3']).then(r => [r, S.confirms]); };
  let [r, c] = await run(async sid => ({ invoices: 1, debt: sid === 'T-3' ? 0 : 700000 }), true); assert.equal(r, 'otdi'); assert.equal(c.length, 1); assert.match(c[0], /TO‘LANMAGAN QARZ: 2 ta o‘quvchida, jami 1\s400\s000/);
  [r, c] = await run(async sid => { if (sid === 'T-2') throw new Error('Failed to fetch'); return {}; }, m => !/O‘QILMADI/.test(m)); assert.equal(r, undefined); assert.match(c[0], /1 ta o‘quvchining tarixi O‘QILMADI \(Failed to fetch\):\nSinov 2/);
  [r, c] = await run(async () => ({ debt: 0 }), true); assert.deepEqual([r, c.length], ['otdi', 0]);
});
test('Bosh sahifa: hali tuzatilmagan qaytgan to‘lovlar soni server jamidan', async () => {
  const T = { coll: {}, aging: {}, pm: [], billed: 1, debt: 0, today: 0 }, f = boot({}).ev('dashFinFromRpc');
  assert.deepEqual({ ...f({ ...T, mrev: { n: 2, sum: 300000 } }).mrev }, { n: 2, sum: 300000 }); assert.deepEqual({ ...f(T).mrev }, { n: 0, sum: 0 }, 'eski funksiya — eslatma yo‘q');
  const H = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8'); assert.match(H, /F\.mrev&&F\.mrev\.n\?`<div class="dv2-foot" id="dv2-mrev"/);
});
const HOLD = () => [{ id: 'h1', personId: '77', name: 'T', status: 'in', ts: '2026-12-01T03:05:00+00:00', createdAt: '2026-12-20T05:00:00+00:00', day: '2026-12-01', reason: 'old', decision: null }, { id: 'h2', personId: '99', name: 'Noma <b>', status: 'out', ts: '2030-01-01T03:05:00+00:00', createdAt: '2026-12-21T05:00:00+00:00', day: '2030-01-01', reason: 'future' }, { id: 'h3', personId: '77', ts: '2026-11-01T03:05:00+00:00', decision: 'rejected' }];
test('Vaqti shubhali skanlar: Direktor ko‘radi va qaror beradi; HR faqat ko‘radi; jadval yo‘q yoki ro‘yxat bo‘sh — hech narsa; xato — qayta urinish', async () => {
  const run = async (o, role = 'director') => { const S = boot({ role, T: { staff_checkins_hold: HOLD(), staff: [{ id: 'x1', name: 'Sinov Xodim', cameraId: '77', position: 'Oshpaz' }], ...(o && o.T) }, ...o, ...(o && o.T ? { T: { staff_checkins_hold: [], ...o.T } } : {}) }); S.$('#view').innerHTML = '<div id="sa-hold"></div>'; let done = 0; await S.ev('saHoldBox')(S.$('#sa-hold'), () => done++); return { S, h: () => S.$('#sa-hold').innerHTML, done: () => done }; };
  const ids = []; const A = await run({ rpc: { checkin_hold_decide: async p => { ids.push([[...p.p_ids], p.p_accept]); A.S.T.staff_checkins_hold.forEach(r => { if (p.p_ids.includes(r.id)) r.decision = 'x'; }); return { ok: true, n: p.p_ids.length }; } } });
  assert.match(A.h(), /2 ta — qaror kutmoqda/); assert.match(A.h(), /Sinov Xodim<div[^>]*>Oshpaz · Kamera ID 77/); assert.match(A.h(), /01\.12\.2026 08:05/); assert.match(A.h(), /20\.12\.2026 10:00/); assert.match(A.h(), /juda eski/); assert.match(A.h(), /kelajakda/); assert.match(A.h(), /Noma &lt;b&gt;/);
  A.S.ok = false; await A.S.$('#sa-hold').querySelectorAll('[data-hold-ok]')[1].onclick(); assert.equal(ids.length, 0, 'tasdiqsiz yozilmaydi'); assert.match(A.S.confirms[0], /«Sinov Xodim», terminal vaqti 01\.12\.2026 08:05 — davomatga yozilsinmi\?/);
  A.S.ok = true; await A.S.$('#sa-hold').querySelectorAll('[data-hold-ok]')[1].onclick(); assert.deepEqual(ids, [[['h1'], true]]); assert.equal(A.done(), 1); await until(() => /1 ta — qaror/.test(A.h())); assert.match(last(A.S), /1 ta skan davomatga yozildi/);
  await A.S.$('#sa-hold').querySelectorAll('[data-hold-no]')[0].onclick(); assert.deepEqual(ids[1], [['h2'], false]); assert.equal(A.done(), 1); await until(() => A.h() === ''); assert.equal(A.h(), '');
  const R = await run({}, 'hr'); assert.match(R.h(), /Direktor ko‘rib chiqadi/); assert.doesNotMatch(R.h(), /data-hold|sa-hold-all/);
  const B = await run({ rpc: { checkin_hold_decide: async () => { throw err('42501', 'Shubhali skanlarni faqat Direktor ko‘rib chiqadi'); } } }); await B.S.$('#sa-hold-allok').onclick(); assert.match(last(B.S), /^!Xatolik: 42501 — Shubhali/); assert.match(B.S.confirms[0], /^2 ta skan/);
  assert.equal((await run({ T: {} })).h(), ''); assert.equal((await run({ net: t => { if (t === 'staff_checkins_hold') throw err('PGRST205', 'Could not find the table'); } })).h(), '');
  const N = await run({ net: t => { if (t === 'staff_checkins_hold') throw new Error('Failed to fetch'); } }); assert.match(N.h(), /o‘qilmadi \(Failed to fetch\)/); N.S.net = () => {}; N.S.$('#sa-hold').querySelector('[data-retry]').onclick(); await until(() => /qaror kutmoqda/.test(N.h())); assert.match(N.h(), /qaror kutmoqda/);
});
test('«O‘chirilganlar»: xodim, faktura, maosh… nusxalari — faqat ko‘rish; o‘qilmasa — xato va qayta urinish', async () => {
  const rec = (tbl, row, n) => ({ id: 'd' + tbl + n, tbl, rowId: 'r', row, deletedAt: '2026-12-20T20:00:00+00:00', deletedBy: 'u1' });
  const T = { users: [{ id: 'u1', name: 'Sinov Direktor' }], students: CLS(), deleted_records: [rec('students', { name: 'Ketgan', grade: 4 }, 1), rec('invoices', { studentId: 'T-1', month: '2026-12', amount: 2000000, paidAmount: 500000 }, 1), rec('staff', { name: 'Xodim <i>', staffId: 'X-1', position: 'Oshpaz' }, 1),
    rec('salary_payments', { payeeRef: 'teacher:t1', month: '2026-11', paid: 3000000, method: 'card' }, 1), rec('expenses', { category: 'Bank', amount: 1000, date: '2026-12-02', note: 'x' }, 1)], teachers: [{ id: 't1', name: 'Sinov Ustoz' }] };
  const S = boot({ T }); S.$('#modal'); await S.ev('openDeletedStudents')(); await until(() => /Ketgan/.test(S.$('#ds-list').innerHTML)); assert.match(S.$('#ds-list').innerHTML, /data-dsres/); const note = S.$('#ds-note').innerHTML;
  const show = async t => { await pick(S, '#ds-tbl', t); await sleep(5); return S.$('#ds-list').innerHTML; };
  let h = await show('invoices'); assert.match(h, /Sinov 1.*T-1 · 2026-12 · 2 000 000 so‘m · to‘langan 500 000 so‘m.*21\.12\.2026.*Sinov Direktor/s); assert.doesNotMatch(h, /data-dsres/); assert.match(S.$('#ds-note').innerHTML, /Faqat ko‘rish/);
  assert.match(await show('staff'), /Xodim &lt;i&gt;.*X-1 · Oshpaz/s); assert.match(await show('salary_payments'), /Sinov Ustoz.*2026-11 oyi uchun · 3 000 000 so‘m · Karta \/ bank/s); assert.match(await show('expenses'), /Bank.*2026-12-02 · 1 000 so‘m · x/s); assert.match(await show('olympiads'), /o‘chirilgan yozuv yo‘q/);
  h = await show('students'); assert.match(h, /Ketgan/); assert.equal(S.$('#ds-note').innerHTML, note);
  S.net = t => { if (t === 'deleted_records') throw new Error('Failed to fetch'); }; assert.match(await show('monitoring'), /O‘qilmadi: Failed to fetch/); assert.ok(S.$('#ds-list').querySelector('[data-retry]'));
});
test('O‘zgarishlar tarixi: pul yozuvlarining kuzatiladigan har bir maydoni o‘zbekcha nomlangan', () => {
  const rd = f => readFileSync(new URL('../../migration/' + f, import.meta.url), 'utf8'), A = {}, D = boot({}).ev('({CHLOG_FLD,CHLOG_TBL,CHLOG_FLD_T,DEL_TBL,CHLOG_PM})');
  for (const m of rd('run-all.sql').matchAll(/^\\ir (\S+\.sql)/gm)) for (const c of rd(m[1]).matchAll(/chlog_attach\('(\w+)',\s*'([^']*)'/g)) A[c[1]] = c[2].split(',').map(x => x.trim().replace('!', ''));
  for (const t of ['payments', 'refunds', 'expenses', 'salary_payments', 'staff_advances', 'invoices', 'students', 'student_private']) { assert.ok(A[t] && A[t].length > 2, t); assert.ok(D.CHLOG_TBL[t]); assert.deepEqual(A[t].filter(k => !(D.CHLOG_FLD_T[t] || {})[k] && !D.CHLOG_FLD[k]), [], t); }
  assert.equal(D.CHLOG_PM.cash, 'Naqd');
  const arx = /foreach t in array array\[([^\]]*)\] loop\s+if to_regclass[^\n]*\n[^\n]*trg_archive_deleted/.exec(rd('admission-crm.sql'))[1].match(/\w+/g); assert.ok(arx.length >= 8); assert.deepEqual(arx.filter(t => !D.DEL_TBL[t]), [], 'nusxasi saqlanadigan har jadval «O‘chirilganlar»da ko‘rinadi');
});
