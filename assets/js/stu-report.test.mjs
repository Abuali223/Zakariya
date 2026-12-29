// stu-report.test.mjs — o'quvchi ma'lumotnomasi oynasi va «🖨 Ichki hisobot» (admin.html openStudentReport), audit A3-04 qoldig'i
//   (mustaqil tekshiruv 3-raund): qabulxona davomat / monitoring / baho / xarakteristika / oylik xulosa jadvallarini RLS bilan o'qiy
//   olmaydi (D6) — oyna va ichki hisobot bu bo'limlarni «Ma'lumot yo'q», «Umumiy davomat —» deb chiqarardi (go'yo yozuv yo'qdek).
//   Endi ular 📨 ma'lumotnoma / 🎓 rasmiy profil bilan bir xil yig'madan (student_certificate); yig'mada yo'q bo'lim (oylik xulosa) yoki
//   yig'ma olinmasa — «qabulxona uchun ko'rsatilmaydi». Direktor / O'IBDO' — avvalgidek o'zi o'qigan jadvallardan (yig'ma chaqirilmaydi).
//   «Baholar» bo'limi o'rniga — «Uy vazifalari (bajarilishi)» (egasi 2026-11-30: maktabda baho qo'yilmaydi): fan bo'yicha «Bajardi /
//   Bajarmadi» va foiz; belgilarni bazada ko'ra olmaydigan lavozimlarga (qabulxona, kassir) — «ko'rsatilmaydi», jadval o'qilmaydi.
//   Funksiya admin.html'dan nomi bo'yicha o'qiladi; baza (RLS natijasi) va DOM — soxta. Ma'lumotlar to'qima («Sinov …», 99800… raqam).
//   node --test assets/js/stu-report.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const AL = ADM.split('\n');
// Yuqori darajadagi funksiya (0-ustundan): bir qatorli yoki tanasi surilgan va «}» bilan yopiladigan ko'p qatorli.
function fn(name) {
  const i = AL.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`));
  if (i < 0) return '';
  const out = [AL[i]];
  for (let j = i + 1; j < AL.length; j++) { const l = AL[j]; if (l === '' || /^\s/.test(l)) { out.push(l); continue; } if (l.startsWith('}')) out.push(l); break; }
  return out.join('\n');
}
const topConst = name => AL.find(l => new RegExp(`^const ${name}\\s*=`).test(l)) || '';
const STUDOCS = ADM.slice(ADM.indexOf('// STU-DOCS:BEGIN'), ADM.indexOf('// STU-DOCS:END'));   // hujjat raqamlari: kim ko'radi (privRead)
const SRC = [STUDOCS, topConst('esc'), topConst('QUARTERS'), topConst('PROV_LBL'), topConst('maskPh'), topConst('SITE_HOST'), ...['tkDay', 'todayStr', 'fmtSom', 'fmtWhen', 'gradeName', 'classKeyOf', 'supervisedClasses', 'canPayRole', 'stuHwHtml', 'openStudentReport'].map(fn)].join('\n');

const ROW = { _id: 'IQ-0701', studentId: 'IQ-0701', name: 'Sinov Yetti', grade: 7, classLetter: 'B', lang: 'uz', score: 88 };
const PRIV = { birthDate: '2015-03-04', pinfl: '12345678901234', parentPhone: '998001112233', address: 'Sinov ko‘chasi 1' };
const INV = [{ id: 'inv1', studentId: 'IQ-0701', month: '2026-10', amount: 1900000, status: 'paid', provider: 'cash', paidAt: '2026-10-05' }];
// student_certificate javobi (student-archive.sql): eski baholar (endi ko'rsatilmaydi), davomat soni, tasdiqlangan monitoring o'rtachasi,
//   xarakteristikalar, fan izohlari
const CERT = {
  sid: 'IQ-0701',
  grades: [{ year: '2026-2027', subjects: { Matematika: { q1: 5, q2: 4 } } }],
  att: { present: 15, late: 3, absent: 2, sick: 4, total: 20 },
  mon: [{ subject: 'Fizika', avg: 88 }, { subject: 'Matematika', avg: 92 }],
  char: { term: '2026-2027-q1', text: 'Sinov: faol o‘quvchi' },
  chars: [{ term: '2026-2027-q1', text: 'Sinov: faol o‘quvchi', by: 'Sinov Kurator', at: '2026-10-20T10:00:00+05:00' }],
  notes: [{ term: '2026-2027-q1', subject: 'Fizika', text: 'Sinov: tajribalarda faol', by: 'Sinov Ustoz', at: '2026-10-21T10:00:00+05:00' }],
  ach: [],
};

function env({ role = 'reception', isAdmin = false, cert = CERT, certErr = null, rows = { invoices: INV }, roles = null, homeroom = [], assigned = [] } = {}) {
  const els = {}, calls = { rpc: [], reads: [], printed: [], writes: [], pay: [], chek: [] };
  // innerHTML / appendChild bilan qo'shilgan id'lar $('#id') bilan topiladi (haqiqiy DOM kabi).
  const reg = h => { const re = /id="([^"]+)"/g; let m; while ((m = re.exec(h))) els['#' + m[1]] = mk(); };
  function mk() {
    const e = { style: {}, onclick: null, disabled: false, value: '', checked: true, children: [], _h: '' };
    Object.defineProperty(e, 'innerHTML', { get: () => e._h, set: h => { e._h = String(h); reg(e._h); } });
    e.appendChild = c => { e.children.push(c); reg(c.innerHTML || ''); return c; };
    return e;
  }
  for (const k of ['#modal', '#modal .modal-b', '#modal .modal-f']) els[k] = mk();
  const ctx = vm.createContext({
    SESSION: { role, isAdmin, roles: roles || [role], homeroomClasses: homeroom, assignedClasses: assigned },
    $: s => els[s] || null, document: { createElement: () => mk() }, openModal: () => {}, closeModal: () => {}, renderMath: () => {},
    db: {}, doc: (_d, c, id) => ({ c, id }), collection: (_d, c) => c, where: (f, op, v) => ({ f, op, v }), query: (c, w) => ({ c, w }),
    getDoc: async ref => { calls.reads.push(ref.c); return ref.c === 'student_private' ? { exists: () => true, data: () => ({ ...PRIV }) }
      : ref.c === 'student_private_open' ? { exists: () => true, data: () => ({ ...PRIV, pinfl: undefined, hasPinfl: true, hasMetrika: false, hasHealth: false }) } : { exists: () => false, data: () => ({}) }; },
    getDocs: async q => { calls.reads.push(q.c); return { docs: (rows[q.c] || []).map((d, i) => ({ id: d.id || q.c + i, data: () => ({ ...d }) })) }; },
    rpc: async (name, args) => { calls.rpc.push([name, { ...args }]); if (certErr) throw certErr; return cert; },
    printHTML: h => calls.printed.push(h), toast: () => {}, cache: {}, renderStudents: () => {}, openRecordPayment: (list, re, o) => calls.pay.push(o), openReceiptPicker: (rr, who, o) => calls.chek.push([rr, who, o]),
    setDoc: async ref => { calls.writes.push('set:' + ref.id); }, deleteDoc: async ref => { calls.writes.push('del:' + ref.id); },
    serverTimestamp: () => 'TS', auth: { currentUser: { uid: 'U_T', displayName: 'Sinov Ustoz' } }, errMsg: e => String((e && e.message) || e),
  });
  vm.runInContext(SRC + '\n;this.__open = openStudentReport;', ctx);
  return { open: () => ctx.__open(ROW._id, { ...ROW }), els, calls, body: () => els['#modal .modal-b'].innerHTML };
}
const section = (html, title) => { const a = html.indexOf(`<h4 class="rep-h">${title}`); const b = html.indexOf('<h4 class="rep-h">', a + 10); return a < 0 ? '' : html.slice(a, b < 0 ? undefined : b); };

test('openStudentReport va yordamchilari topildi', () => {
  for (const n of ['openStudentReport', 'stuHwHtml', 'fmtWhen', 'fmtSom']) assert.ok(fn(n).length > 0, n);
  assert.equal(fn('stuGradesHtml'), '', 'choraklik baholar jadvali olib tashlangan');
  assert.ok(topConst('QUARTERS') && topConst('PROV_LBL') && topConst('esc'));
});

test('A3-04 qoldig‘i: qabulxona — davomat, monitoring, xarakteristika student_certificate yig‘masidan (oynada ham, ichki hisobotda ham)', async () => {
  const E = env();
  await E.open();
  const h = E.body();
  assert.deepEqual(E.calls.rpc, [['student_certificate', { p_sid: 'IQ-0701' }]], 'yig‘ma bir marta, hujjat id bilan');
  assert.match(section(h, 'Davomat'), /Umumiy davomat<\/td><td><b>90%<\/b>/, 'avval: «Umumiy davomat —»');
  assert.match(section(h, 'Davomat'), /15 \/ 3 \/ 2 \(jami 20 kun\)/);
  assert.match(h, /Davomat<\/td><td><b>90%<\/b>/, 'yuqoridagi jadvaldagi «Davomat» qatori ham');
  assert.match(section(h, 'Monitoring'), /<td>Fizika<\/td><td style="text-align:center">88<\/td>.*<td>Matematika<\/td><td style="text-align:center">92<\/td>/s);
  assert.match(section(h, 'Uy vazifalari'), /Qabulxona uchun ko‘rsatilmaydi\./, 'uy vazifasi belgilari qabulxonaga ochiq emas');
  assert.doesNotMatch(h, /<h4 class="rep-h">Baholar|o‘quv yili/, 'yig‘madagi eski baholar ko‘rsatilmaydi');
  assert.ok(!E.calls.reads.includes('homework_marks') && !E.calls.reads.includes('grades'), JSON.stringify(E.calls.reads));
  assert.match(section(h, 'Xarakteristika'), /Sinov: faol o‘quvchi[\s\S]*Sinov Kurator[\s\S]*Fizika[\s\S]*Sinov: tajribalarda faol/);
  assert.match(section(h, 'O‘qituvchi xulosasi'), /Qabulxona uchun ko‘rsatilmaydi\./, 'oylik xulosa yig‘mada yo‘q — «ko‘rsatilmaydi», «Yozuv yo‘q» emas');
  for (const t of ['Davomat', 'Monitoring', 'Uy vazifalari', 'Xarakteristika', 'O‘qituvchi xulosasi']) {
    assert.doesNotMatch(section(h, t), /Ma’lumot yo‘q|Yozuv yo‘q/, `${t}: bo‘sh deb ko‘rsatilmaydi`);
  }
  // To'lovlar bo'limi o'zgarmagan (qabulxona fakturalarni RLS bilan o'qiydi); sog'liq / tibbiy jadvallar o'qilmaydi.
  assert.match(section(h, 'To‘lovlar'), /2026-10[\s\S]*To‘landi/);
  assert.ok(!E.calls.reads.some(c => /health|nurse|sick/.test(c)), JSON.stringify(E.calls.reads));
  // «🖨 Ichki hisobot» — oynadagi bilan bir xil bo'limlar
  E.els['#rep-print'].onclick();
  const p = E.calls.printed[0] || '';
  assert.match(p, /Umumiy davomat<\/td><td><b>90%<\/b>/);
  assert.match(p, /<td>Fizika<\/td><td style="text-align:center">88<\/td>/);
  assert.match(p, /Sinov: tajribalarda faol/);
  assert.match(section(p, 'O‘qituvchi xulosasi'), /Qabulxona uchun ko‘rsatilmaydi\./);
  assert.doesNotMatch(section(p, 'Monitoring') + section(p, 'Uy vazifalari'), /Ma’lumot yo‘q/);
});

test('qabulxona, yig‘ma olinmadi (eski baza / tarmoq) — bo‘limlar «ko‘rsatilmaydi», «Ma’lumot yo‘q» / «Umumiy davomat —» emas', async () => {
  const E = env({ certErr: Object.assign(new Error('Could not find the function public.student_certificate'), { code: 'PGRST202' }) });
  await E.open();
  const h = E.body();
  for (const t of ['Davomat', 'Monitoring', 'Xarakteristika', 'O‘qituvchi xulosasi']) {
    assert.match(section(h, t), /Qabulxona uchun ko‘rsatilmaydi \(ma’lumot olinmadi\)\./, t);
    assert.doesNotMatch(section(h, t), /Ma’lumot yo‘q|Yozuv yo‘q|Umumiy davomat/, t);
  }
  assert.match(section(h, 'Uy vazifalari'), /Qabulxona uchun ko‘rsatilmaydi\./);
  assert.doesNotMatch(section(h, 'Uy vazifalari'), /Ma’lumot yo‘q/);
  assert.match(h, /Davomat<\/td><td><b>qabulxona uchun ko‘rsatilmaydi<\/b>/);
});

test('Direktor — avvalgidek o‘zi o‘qigan jadvallardan (yig‘ma chaqirilmaydi); bo‘sh bo‘lim — «Ma’lumot yo‘q» / «Yozuv yo‘q»', async () => {
  const E = env({ role: 'director', isAdmin: true, rows: {
    invoices: INV,
    homework_marks: [{ homeworkId: 'hw1', studentId: 'IQ-0701', status: 'done' }, { homeworkId: 'hw2', studentId: 'IQ-0701', status: 'not_done' },
      { homeworkId: 'hw3', studentId: 'IQ-0701', status: 'done' }, { homeworkId: 'hw4', studentId: 'IQ-0701', status: 'done' }],
    homework: [{ id: 'hw1', subject: 'Matematika' }, { id: 'hw2', subject: 'Matematika' }, { id: 'hw3', subject: 'Matematika' }, { id: 'hw4', subject: 'Fizika' }],
    attendance: [{ studentId: 'IQ-0701', month: '2026-10', days: { '01': 'present', '02': 'late', '03': 'absent', '06': 'sick', '07': 'present' } }],
    monitoring: [{ studentId: 'IQ-0701', subject: 'Fizika', score: 81, status: 'approved' }, { studentId: 'IQ-0701', subject: 'Fizika', score: 99, status: 'pending' }],
  } });
  await E.open();
  const h = E.body();
  assert.deepEqual(E.calls.rpc, [], 'Direktor uchun yig‘ma chaqirilmaydi');
  assert.match(section(h, 'Davomat'), /Umumiy davomat<\/td><td><b>75%<\/b>[\s\S]*2 \/ 1 \/ 1 \(jami 4 kun\)/);
  assert.match(section(h, 'Monitoring'), /<td>Fizika<\/td><td style="text-align:center">81<\/td>/);
  const hw = section(h, 'Uy vazifalari');
  assert.match(hw, /<td>Fizika<\/td><td style="text-align:center">1<\/td><td style="text-align:center">0<\/td><td style="text-align:center">100%<\/td>[\s\S]*<td>Matematika<\/td><td style="text-align:center">2<\/td><td style="text-align:center">1<\/td><td style="text-align:center">67%<\/td>/);
  assert.match(hw, /<b>Jami<\/b>[\s\S]*<b>3<\/b>[\s\S]*<b>1<\/b>[\s\S]*<b>75%<\/b>/);
  assert.ok(E.calls.reads.includes('homework_marks') && E.calls.reads.includes('homework'));
  assert.match(section(h, 'O‘qituvchi xulosasi'), /Yozuv yo‘q\./);
  assert.doesNotMatch(h, /ko‘rsatilmaydi/);
});

test('uy vazifalari: belgisi yo‘q — «Ma’lumot yo‘q»; kassir (belgilarni ko‘ra olmaydi) — «ko‘rsatilmaydi», jadval o‘qilmaydi; sinf o‘qituvchisi — o‘qiydi', async () => {
  const D = env({ role: 'director', isAdmin: true });
  await D.open();
  assert.match(section(D.body(), 'Uy vazifalari'), /Ma’lumot yo‘q\./);
  const K = env({ role: 'kassir', rows: { invoices: INV, homework_marks: [{ homeworkId: 'hw1', studentId: 'IQ-0701', status: 'done' }] } });
  await K.open();
  assert.match(section(K.body(), 'Uy vazifalari'), /Bu lavozim uchun ko‘rsatilmaydi\./);
  assert.ok(!K.calls.reads.includes('homework_marks'), JSON.stringify(K.calls.reads));
  const T = env({ role: 'teacher', assigned: ['uz-7-B'], rows: { invoices: INV, homework_marks: [{ homeworkId: 'hw1', studentId: 'IQ-0701', status: 'not_done' }], homework: [{ id: 'hw1', subject: 'Tarix' }] } });
  await T.open();
  assert.match(section(T.body(), 'Uy vazifalari'), /<td>Tarix<\/td><td style="text-align:center">0<\/td><td style="text-align:center">1<\/td><td style="text-align:center">0%<\/td>/);
  const T2 = env({ role: 'teacher', assigned: ['uz-5-A'], rows: { invoices: INV, homework_marks: [{ homeworkId: 'hw1', studentId: 'IQ-0701', status: 'done' }] } });
  await T2.open();
  assert.match(section(T2.body(), 'Uy vazifalari'), /Bu lavozim uchun ko‘rsatilmaydi\./, 'boshqa sinf o‘qituvchisi');
});

test('stuHwHtml: fan bo‘yicha, alifbo tartibida; noma’lum holat sanalmaydi; fani topilmagan vazifa — «—»; bo‘sh — ""', () => {
  const ctx = vm.createContext({});
  vm.runInContext([topConst('esc'), fn('stuHwHtml')].join('\n') + '\n;this.__f = stuHwHtml;', ctx);
  const f = ctx.__f;
  assert.equal(f([], {}), '');
  assert.equal(f([{ homeworkId: 'a', status: 'partial' }], { a: { subject: 'X' } }), '');
  const h = f([{ homeworkId: 'a', status: 'done' }, { homeworkId: 'b', status: 'not_done' }, { homeworkId: 'z', status: 'done' }, null],
    { a: { subject: 'Ona tili' }, b: { subject: 'Ona tili' } });
  assert.match(h, /<td>—<\/td><td style="text-align:center">1<\/td><td style="text-align:center">0<\/td><td style="text-align:center">100%<\/td>[\s\S]*<td>Ona tili<\/td><td style="text-align:center">1<\/td><td style="text-align:center">1<\/td><td style="text-align:center">50%<\/td>/);
  assert.match(h, /<b>Jami<\/b><\/td><td style="text-align:center"><b>2<\/b><\/td><td style="text-align:center"><b>1<\/b><\/td><td style="text-align:center"><b>67%<\/b>/);
  assert.match(f([{ homeworkId: 'a', status: 'done' }], { a: { subject: '<b>x</b>' } }), /&lt;b&gt;x&lt;\/b&gt;/, 'fan nomi ekranlanadi');
});

test('3-raund: qo‘shimcha «Qabulxona» rolidagi sinf rahbari (faol rol — reception) — o‘zi o‘qiy oladigan oylik xulosa ko‘rsatiladi', async () => {
  const SUM = [{ id: 'IQ-0701__2026-10', studentId: 'IQ-0701', month: '2026-10', text: 'Sinov: oktyabr xulosasi' }];
  const E = env({ roles: ['teacher', 'reception'], homeroom: ['uz-7-B'], rows: { invoices: INV, student_summaries: SUM } });
  await E.open();
  const h = E.body();
  assert.match(section(h, 'O‘qituvchi xulosasi'), /2026-10[\s\S]*Sinov: oktyabr xulosasi/, 'avval «Qabulxona uchun ko‘rsatilmaydi.» derdi');
  assert.doesNotMatch(section(h, 'O‘qituvchi xulosasi'), /ko‘rsatilmaydi/);
  assert.match(section(h, 'Davomat'), /Umumiy davomat<\/td><td><b>90%<\/b>/, 'qolgan bo‘limlar — yig‘madan, avvalgidek');
});

test('3-raund: shu foydalanuvchi, yig‘ma olinmadi — o‘qilgan davomat va xarakteristika ko‘rsatiladi; o‘qilmagani — «ko‘rsatilmaydi»', async () => {
  const E = env({ roles: ['teacher', 'reception'], homeroom: ['uz-7-B'], certErr: new Error('tarmoq'), rows: {
    invoices: INV,
    attendance: [{ studentId: 'IQ-0701', month: '2026-10', days: { '01': 'present', '02': 'late', '03': 'absent', '06': 'sick', '07': 'present' } }],
    characteristics: [{ studentId: 'IQ-0701', term: '2026-2027-q1', text: 'Sinov: kurator yozgan tavsif', byName: 'Sinov Kurator' }],
  } });
  await E.open();
  const h = E.body();
  assert.match(section(h, 'Davomat'), /Umumiy davomat<\/td><td><b>75%<\/b>[\s\S]*2 \/ 1 \/ 1 \(jami 4 kun\)/, 'avval «ko‘rsatilmaydi» derdi');
  assert.match(h, /Davomat<\/td><td><b>75%<\/b>/, 'yuqoridagi «Davomat» qatori ham');
  assert.match(section(h, 'Xarakteristika'), /Sinov: kurator yozgan tavsif/);
  assert.match(section(h, 'Monitoring'), /Qabulxona uchun ko‘rsatilmaydi \(ma’lumot olinmadi\)\./, 'o‘qilmagan bo‘lim — «Ma’lumot yo‘q» emas');
  assert.match(section(h, 'O‘qituvchi xulosasi'), /Qabulxona uchun ko‘rsatilmaydi \(ma’lumot olinmadi\)\./);
});

test('4-raund: shu foydalanuvchi, yig‘ma olinmadi, davomat satri o‘qildi, lekin faqat «Bemor» / «Sababli» — jadval (0 / 0 / 0), «ko‘rsatilmaydi» emas', async () => {
  const E = env({ roles: ['teacher', 'reception'], homeroom: ['uz-7-B'], certErr: new Error('tarmoq'), rows: {
    invoices: INV, attendance: [{ studentId: 'IQ-0701', month: '2026-10', days: { '06': 'sick', '07': 'excused' } }] } });
  await E.open();
  const h = E.body();
  assert.match(section(h, 'Davomat'), /Umumiy davomat<\/td><td><b>—<\/b>[\s\S]*0 \/ 0 \/ 0 \(jami 0 kun\)/, 'avval «ko‘rsatilmaydi (ma’lumot olinmadi)»');
  assert.match(h, /Davomat<\/td><td><b>—<\/b>/);
  assert.doesNotMatch(section(h, 'Davomat'), /ko‘rsatilmaydi/);
});

test('4-raund: shu foydalanuvchi 📝 bilan xulosa yozib, keyin o‘chirsa — «Yozuv yo‘q.» (o‘qiy oladi), «ko‘rsatilmaydi» emas', async () => {
  const E = env({ roles: ['teacher', 'reception'], homeroom: ['uz-7-B'] });
  await E.open();
  assert.match(section(E.body(), 'O‘qituvchi xulosasi'), /Qabulxona uchun ko‘rsatilmaydi\./, 'boshida — o‘qilgan xulosa yo‘q');
  E.els['#ts-month'].value = '2026-11'; E.els['#ts-text'].value = 'Sinov: noyabr xulosasi';
  await E.els['#ts-save'].onclick();
  assert.match(E.els['#rep-ts-body'].innerHTML, /2026-11[\s\S]*Sinov: noyabr xulosasi/);
  E.els['#ts-text'].value = '';
  await E.els['#ts-save'].onclick();
  assert.match(E.els['#rep-ts-body'].innerHTML, /Yozuv yo‘q\./, 'avval «Qabulxona uchun ko‘rsatilmaydi (ma’lumot olinmadi)»');
  assert.deepEqual(E.calls.writes, ['set:IQ-0701__2026-11', 'del:IQ-0701__2026-11']);
});

// ===== audit 2026-12-15 =====
test('audit 12-15: QAYTARILGAN (reversed, eski yo‘l) faktura qarz emas — «Qarz (kutilmoqda)» va «💵 To‘lov qilish» summasi 0, holati «Qaytarilgan (bekor)»', async () => {
  const INV2 = [INV[0], { id: 'inv2', studentId: 'IQ-0701', month: '2026-11', amount: 1900000, paidAmount: 1900000, status: 'reversed', provider: 'click' },
    { id: 'inv3', studentId: 'IQ-0701', month: '2026-12', amount: 1900000, status: 'canceled' }];
  const E = env({ role: 'kassir', rows: { invoices: INV2 } });
  await E.open();
  const t = section(E.body(), 'To‘lovlar');
  assert.match(t, /2026-11<\/td><td style="text-align:right">[^<]+<\/td><td>Qaytarilgan \(bekor\)<\/td>/);
  assert.match(t, /<b>Qarz \(kutilmoqda\):<\/b> 0\b/, 'avval 1 900 000 qarz ko‘rsatardi');
  E.els['#rep-pay'].onclick();
  assert.equal(E.calls.pay.length, 1);
  assert.equal(E.calls.pay[0].amount, 0, 'to‘lov oynasiga qarz summasi');
  // kutilayotgan faktura qarz bo'lib qoladi (qoida buzilmagan)
  const E2 = env({ role: 'kassir', rows: { invoices: [{ id: 'inv4', studentId: 'IQ-0701', month: '2026-11', amount: 1900000, paidAmount: 400000, status: 'partial' }] } });
  await E2.open();
  E2.els['#rep-pay'].onclick();
  assert.equal(E2.calls.pay[0].amount, 1500000);
});

test('audit 12-15 (D7): ota-ona raqami — direktordan boshqasiga oynada ham, «🖨 Ichki hisobot»da ham niqobli; direktorga to‘liq', async () => {
  for (const role of ['reception', 'zavuch', 'kassir']) {
    const E = env({ role, cert: role === 'reception' ? CERT : null });
    await E.open();
    const h = E.body();
    assert.match(h, /Telefon \(ota\)<\/td><td><b>\+998 00 \*\*\* \*\* 33<\/b>/, role + ': niqobli');
    assert.match(h, /Telefon \(ona\)<\/td><td><b>—<\/b>/, role + ': bo‘sh raqam — «—»');
    assert.doesNotMatch(h, /998001112233|111 ?22 ?33/, role + ': to‘liq raqam yo‘q');
    E.els['#rep-print'].onclick();
    assert.doesNotMatch(E.calls.printed[0] || '', /998001112233/, role + ': chop etishda ham');
  }
  const D = env({ role: 'director', isAdmin: true });
  await D.open();
  assert.match(D.body(), /Telefon \(ota\)<\/td><td><b>998001112233<\/b>/, 'direktor — to‘liq (o‘zgarmagan)');
});

test('audit 12-15 (D7): 🎓 rasmiy profil — direktordan boshqasida telefon qatorlari umuman yo‘q (niqobli raqam ham emas); sog‘liq — hech kimda', async () => {
  const R = env({ role: 'reception' });
  await R.open();
  await R.els['#rep-prof'].onclick();
  const p = R.calls.printed[0] || '';
  assert.match(p, /O‘QUVCHI PROFILI — RASMIY MA’LUMOTNOMA/);
  assert.doesNotMatch(p, /Telefon \(|998001112233|\*\*\*/, 'qabulxona profili — raqamsiz');
  assert.doesNotMatch(p, /Sog‘liq holati/);
  assert.match(p, /JSHSHIR<\/td><td><b>_{10,}<\/b>/, 'JSHSHIR qatori qoladi (D8), qabulxonada — qo‘lda yozish uchun chiziq');
  assert.match(p, /Metrika seriyasi<\/td><td><b>_{10,}<\/b>/);
  assert.match(R.body(), /JSHSHIR<\/td><td><b>kiritilgan ✓/); assert.match(R.body(), /Metrika seriyasi<\/td><td><b>kiritilmagan/); assert.doesNotMatch(R.body() + p, /12345678901234/);
  assert.ok(!R.calls.reads.includes('student_private'), 'qabulxona to‘liq jadvalni so‘ramaydi');
  const D = env({ role: 'director', isAdmin: true });
  await D.open();
  await D.els['#rep-prof'].onclick();
  const q = D.calls.printed[0] || '';
  assert.match(q, /Telefon \(ota\)<\/td><td><b>998001112233<\/b>/, 'direktor chop etganda — avvalgidek');
  assert.match(q, /JSHSHIR<\/td><td><b>12345678901234<\/b>/, 'Direktor — raqam bilan');
  assert.doesNotMatch(q, /Sog‘liq holati/);
});

test('reliz 75: «🧾 To‘lov cheki» — kassir / Direktorda bor (shu o‘quvchi, yopilganda karta qaytadi); qabulxona, O‘IBDO‘ da yo‘q', async () => {
  for (const o of [{ role: 'kassir' }, { role: 'director', isAdmin: true }]) {
    const E = env(o); await E.open(); E.els['#rep-chek'].onclick();
    assert.equal(JSON.stringify(E.calls.chek[0].slice(0, 2)), JSON.stringify([{ studentId: 'IQ-0701' }, 'Sinov Yetti']));
    const n = E.calls.reads.length; await E.calls.chek[0][2].onDone(); assert.ok(E.calls.reads.length > n && /Sinov Yetti/.test(E.body()), 'karta qayta ochildi');
  }
  for (const role of ['reception', 'zavuch']) { const E = env({ role }); await E.open(); assert.equal(E.els['#rep-chek'], undefined, role); }
});
