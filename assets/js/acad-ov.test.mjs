// acad-ov.test.mjs — sinf tanlanmagandagi maktab bo'yicha umumiy ko'rinish (Direktor tekshiruvi B1): admin.html ACAD-OV bloki fayldan o'qib sinaladi.
//   node --test assets/js/acad-ov.test.mjs
//   «Davomat» — tanlangan sana bo'yicha har sinf holati (kiritilmagan / qisman / kiritilgan), «Imtihon jadvali» — yaqin 14 kun imtihonlari,
//   «Uy vazifalari» — oxirgi 14 kun: vazifalar, «Bajardi / Bajarmadi» belgilari va bajarilish foizi (egasi 2026-11-30: maktabda baho
//   qo'yilmaydi), «Baholar» — ixtiyoriy modul yoqilganda chorak bo'yicha baho to'liqligi. Avval bo'limlar bo'sh «— tanlang —» bilan ochilardi. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// ACAD-OV:BEGIN'), b = ADM.indexOf('// ACAD-OV:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const O = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(block + '\n;this.__o = { ACAD_OV_DAYS, attOverview, examsAhead, hwCounts, homeworkOverview, gradesOverview, acadOvChip };', ctx);
  return ctx.__o;
})();
const ids = a => JSON.stringify([...a].map(r => r.k));

test('blok bitta; uchala bo‘lim sinf tanlanmaganda umumiy ko‘rinishni chizadi', () => {
  assert.ok(block.length > 0);
  assert.equal((ADM.match(/ACAD-OV:BEGIN/g) || []).length, 1);
  for (const n of ['attOverview', 'examsAhead', 'hwCounts', 'homeworkOverview', 'gradesOverview', 'acadOvChip']) assert.equal((ADM.match(new RegExp(`function ${n}\\(`, 'g')) || []).length, 1, n);
  assert.equal(O.ACAD_OV_DAYS, 14);
  // Davomat: sinf tanlanmagan — overview(); sahifa ochilganda load() chaqiriladi
  assert.match(ADM, /if\(!ck\)\{ \+\+attGen; overview\(\); return; \}/);
  assert.match(ADM, /const \{rows, tot\}=attOverview\(groups, marks\);/);
  assert.match(ADM, /if\(!SESSION\.isAdmin && visKeys\.length===1\) \$\('#att-class'\)\.value=visKeys\[0\];\n  load\(\);/);
  // Imtihonlar va uy vazifalari
  assert.match(ADM, /const ck=\$\('#ex-class'\)\.value; if\(!ck\)\{ overview\(\); return; \}/);
  assert.match(ADM, /const list=examsAhead\(items, from, to\)/);
  assert.match(ADM, /if\(!ck\)\{ \+\+clsGen; overview\(\); return; \}/);
  assert.match(ADM, /const \{rows, tot\}=homeworkOverview\(groups, hws, marks\);/);
  assert.match(ADM, /where\('dueDate','>=',from\), where\('dueDate','<=',to\)/, 'oxirgi 14 kun — topshirish sanasi bo‘yicha');
  // «Baholar» — IXTIYORIY modul (2026-12-18; 2026-11-30 da olib tashlangan edi): config/academic.gradesEnabled — SESSION.gradesOn.
  //   O'chiq (standart) — menyuda yo'q, rollar avvalgidek, eski manzil «Uy vazifalari»ga; yoqilgan — o'qituvchi / O'IBDO' «Uy vazifalari»dan oldin.
  assert.equal((ADM.match(/function (renderGrades|gradesOverview)\(/g) || []).length, 2);
  assert.match(ADM, /\.\.\.\(SESSION\.gradesOn\?\[\{k:'grades'/, 'menyu bandi faqat modul yoqilganda');
  assert.match(ADM, /teacher:\['homework','chat','monitoring','profile'\], zavuch:\['homework','monitoring',/, 'ROLE_TABS o‘zgarmagan');
  assert.match(ADM, /if\(SESSION\.gradesOn && \['teacher','zavuch'\]\.includes\(SESSION\.role\) && !base\.includes\('grades'\)\)/);
  assert.match(ADM, /if\(tab==='grades'\) return SESSION\.gradesOn \? renderGrades\(\) : renderHomework\(\);/, 'o‘chiq — eski manzil «Uy vazifalari»ga');
  assert.match(ADM, /acP = .*'config','academic'.*\(d\.data\(\)\|\|\{\}\)\.gradesEnabled===true\), \(\)=>false\);[\s\S]*const gradesOn = await acP;/, 'faqat aniq true yoqadi');
  assert.match(ADM, /setDoc\(doc\(db,'config','academic'\), \{ gradesEnabled:on \}, \{merge:true\}\)/, 'Direktor Sozlamalarda yoqadi');
  assert.match(ADM, /const rows=gradesOverview\(gvisKeys\.map\(/);
  assert.doesNotMatch(ADM, /go\('grades'/);
  // sinf ro'yxati, umumiy ko'rinish va uy vazifasi ro'yxati bir xil «shu sanada o'qiyotgan» qoidasidan foydalanadi
  assert.match(ADM, /const enrolledOnDate=stuEnrolledOn;/);
  assert.match(ADM, /const enrolledOn=s=>enrolledOnDate\(s, date\);/);
  assert.match(ADM, /return cls\.list\.filter\(s=>stuEnrolledOn\(s, d\) \|\| M\[sidOf\(s\)\]\)/);
  assert.match(ADM, /ids:classes\[k\]\.list\.filter\(s=>stuEnrolledOn\(s, to\)\)\.map\(sidOf\)/);
});

const G = [
  { k: 'uz-5-A', label: '5-A', ids: ['A1', 'A2', 'A3'] },
  { k: 'uz-5-B', label: '5-B', ids: ['B1', 'B2'] },
  { k: 'uz-6-A', label: '6-A', ids: ['C1', 'C2'] },
  { k: 'uz-7-A', label: '7-A', ids: [] },          // shu sanada o'qiyotgan yo'q — ko'rsatilmaydi
];

test('attOverview: kiritilmagan / qisman / kiritilgan; yo‘q, kech, bemor, sababli sanaladi', () => {
  const { rows, tot } = O.attOverview(G, { A1: 'present', A2: 'absent', A3: 'late', B1: 'sick', C9: 'present' });
  assert.equal(ids(rows), '["uz-5-A","uz-5-B","uz-6-A"]', 'bo‘sh sinf tashlanadi');
  const [a, b, c] = rows;
  assert.deepEqual([a.st, a.marked, a.n, a.absent, a.late, a.sick], ['all', 3, 3, 1, 1, 0]);
  assert.deepEqual([b.st, b.marked, b.n, b.sick], ['part', 1, 2, 1]);
  assert.deepEqual([c.st, c.marked], ['none', 0], 'boshqa sinf o‘quvchisining belgisi hisobga kirmaydi');
  assert.deepEqual([tot.classes, tot.entered, tot.full, tot.n, tot.marked], [3, 2, 1, 7, 4]);
  assert.equal(ids(tot.missing), '["uz-6-A"]');
});

test('attOverview: sababli belgi va bo‘sh / noto‘g‘ri kirish', () => {
  const { rows } = O.attOverview([{ k: 'x', label: 'X', ids: ['1', 2] }], { 1: 'excused', 2: '' });
  assert.deepEqual([rows[0].excused, rows[0].marked, rows[0].st], [1, 1, 'part'], 'ID son bo‘lsa ham satrga keltiriladi');
  const e = O.attOverview(null, null);
  assert.deepEqual([e.rows.length, e.tot.classes, e.tot.missing.length], [0, 0, 0]);
});

test('examsAhead: [from, to) oralig‘i, sana → vaqt (vaqtsizi oxirida) → sinf tartibi', () => {
  const X = [
    { _id: 'e1', classKey: 'uz-6-A', subject: 'Fizika', date: '2026-12-02', time: '' },
    { _id: 'e2', classKey: 'uz-5-A', subject: 'Matematika', date: '2026-12-02', time: '09:00' },
    { _id: 'e3', classKey: 'uz-5-B', subject: 'Ona tili', date: '2026-11-30', time: '10:00' },
    { _id: 'e4', classKey: 'uz-5-A', subject: 'Tarix', date: '2026-11-29' },               // o'tgan — yo'q
    { _id: 'e5', classKey: 'uz-5-A', subject: 'Kimyo', date: '2026-12-14' },               // to (chegara) — yo'q
    { _id: 'e6', classKey: 'uz-5-A', subject: 'Xato', date: '30.11.2026' },                 // noto'g'ri sana — yo'q
    { _id: 'e7', classKey: 'uz-5-B', subject: 'Biologiya', date: '2026-12-02', time: '09:00' },
    null,
  ];
  const r = O.examsAhead(X, '2026-11-30', '2026-12-14');
  assert.equal(r.map(x => x._id).join(','), 'e3,e2,e7,e1');
  assert.equal(O.examsAhead(null, '2026-11-30', '2026-12-14').length, 0);
});

test('hwCounts: bajardi / bajarmadi — barcha belgilar; belgilanmagan — ro‘yxatdagi belgisizlar; noma’lum holat sanalmaydi', () => {
  assert.deepEqual({ ...O.hwCounts(['A1', 'A2', 'A3'], { A1: 'done', A2: 'not_done' }) }, { done: 1, notDone: 1, unmarked: 1, n: 3 });
  assert.deepEqual({ ...O.hwCounts(['A1'], { A1: 'done', Z9: 'not_done' }) }, { done: 1, notDone: 1, unmarked: 0, n: 2 }, 'ro‘yxatdan chiqqan, lekin belgilangan o‘quvchi ham sanaladi');
  assert.deepEqual({ ...O.hwCounts(['A1', 'A2'], { A1: 'partial', A2: '' }) }, { done: 0, notDone: 0, unmarked: 2, n: 2 });
  assert.deepEqual({ ...O.hwCounts([1, '1'], null) }, { done: 0, notDone: 0, unmarked: 1, n: 1 }, 'ID son / satr — bitta o‘quvchi');
  assert.deepEqual({ ...O.hwCounts(null, undefined) }, { done: 0, notDone: 0, unmarked: 0, n: 0 });
});

test('homeworkOverview: vazifalar, belgilangan / kutilgan, bajardi / bajarmadi, foiz; holat nohw / none / part / all', () => {
  const H = [
    { _id: 'h1', classKey: 'uz-5-A' }, { _id: 'h2', classKey: 'uz-5-A' },
    { _id: 'h3', classKey: 'uz-5-B' },
    { _id: 'h4', classKey: 'uz-6-A' },
    { _id: 'h5', classKey: 'uz-9-Z' },                 // ro'yxatda yo'q sinf — e'tiborsiz
    { _id: 'h6' }, null,                                // sinfsiz / bo'sh — e'tiborsiz
  ];
  const M = [
    { homeworkId: 'h1', studentId: 'A1', status: 'done' }, { homeworkId: 'h1', studentId: 'A2', status: 'done' }, { homeworkId: 'h1', studentId: 'A3', status: 'not_done' },
    { homeworkId: 'h2', studentId: 'A1', status: 'done' }, { homeworkId: 'h2', studentId: 'X9', status: 'not_done' },   // X9 — sinfdan chiqqan, lekin belgilangan
    { homeworkId: 'h3', studentId: 'B1', status: 'done' }, { homeworkId: 'h3', studentId: 'B2', status: 'done' },
    { homeworkId: 'h4', studentId: 'C1', status: 'partial' },                                                              // noma'lum holat — belgi emas
    { homeworkId: 'h1', status: 'done' }, null,
  ];
  const { rows, tot } = O.homeworkOverview(G, H, M);
  assert.equal(ids(rows), '["uz-5-A","uz-5-B","uz-6-A"]', 'o‘quvchisi yo‘q sinf (uz-7-A) tashlanadi');
  const [a, b, c] = rows;
  assert.deepEqual([a.hw, a.slots, a.marked, a.done, a.notDone, a.pct, a.unmarkedHw, a.st], [2, 7, 5, 3, 2, 60, 0, 'part'], 'h1: 3/3, h2: 2 belgi (biri ro‘yxatdan tashqari) / 4 kutilgan');
  assert.deepEqual([b.hw, b.slots, b.marked, b.pct, b.st], [1, 2, 2, 100, 'all']);
  assert.deepEqual([c.hw, c.marked, c.pct, c.unmarkedHw, c.st], [1, 0, null, 1, 'none']);
  assert.deepEqual([tot.classes, tot.hw, tot.slots, tot.marked, tot.done, tot.notDone, tot.pct, tot.nohw.length], [3, 4, 11, 7, 5, 2, 71, 0]);
  const e = O.homeworkOverview([{ k: 'uz-7-A', label: '7-A', ids: ['D1'] }], H, M);
  assert.deepEqual([e.rows[0].st, e.rows[0].hw, e.rows[0].pct, ids(e.tot.nohw), e.tot.pct], ['nohw', 0, null, '["uz-7-A"]', null], 'vazifa berilmagan sinf');
  const z = O.homeworkOverview(null, null, null);
  assert.deepEqual([z.rows.length, z.tot.classes, z.tot.hw, z.tot.pct], [0, 0, 0, null]);
});

test('acadOvChip: holat rangi va belgisi', () => {
  assert.match(O.acadOvChip('none', 'Kiritilmagan'), /data-ovst="none".*#B42318.*>Kiritilmagan</);
  assert.match(O.acadOvChip('part', 'Qisman'), /data-ovst="part".*#B45309/);
  assert.match(O.acadOvChip('nohw', 'Vazifa yo‘q'), /data-ovst="nohw".*#5F6B66.*>Vazifa yo‘q</);
  assert.match(O.acadOvChip('all', 'Kiritilgan ✓'), /data-ovst="all".*#1F7A4D/);
});

test('gradesOverview: chorak bo‘yicha baho qo‘yilgan o‘quvchilar, fanlar, baholar; bo‘shatilgan katak kirmaydi', () => {
  const D = [
    { studentId: 'A1', subjects: { Matematika: { q1: 5, q2: 4 }, Fizika: { q2: 3 } } },
    { studentId: 'A2', subjects: { Matematika: { q2: null }, Tarix: { q1: 5 } } },     // q2 — bo'shatilgan
    { studentId: 'B1', subjects: { Matematika: { q2: '5' } } },
    { studentId: 'B2', subjects: { Matematika: { q2: ' ' } } },                          // bo'sh joy — baho emas
    { studentId: 'C1', subjects: { math: [2, 3] } },                                     // eski massiv shakli — chorak yo'q
    { studentId: 'ZZ', subjects: { Matematika: { q2: 5 } } },                            // ro'yxatda yo'q o'quvchi
    null, { subjects: { a: { q2: 5 } } },
  ];
  const r = O.gradesOverview(G, D, 'q2');
  assert.equal(ids(r), '["uz-5-A","uz-5-B","uz-6-A"]');
  const [a, b, c] = r;
  assert.deepEqual([a.graded, a.n, a.cells, a.subjects, a.pct, a.st], [1, 3, 2, 2, 33, 'part']);
  assert.deepEqual([b.graded, b.n, b.cells, b.subjects, b.pct, b.st], [1, 2, 1, 1, 50, 'part']);
  assert.deepEqual([c.graded, c.st], [0, 'none']);
  const q1 = O.gradesOverview([{ k: 'k', label: 'K', ids: ['A1', 'A2'] }], D, 'q1');
  assert.deepEqual([q1[0].graded, q1[0].cells, q1[0].subjects, q1[0].st, q1[0].pct], [2, 2, 2, 'all', 100]);
});
