// acad-ov.test.mjs — sinf tanlanmagandagi maktab bo'yicha umumiy ko'rinish (Direktor tekshiruvi B1): admin.html ACAD-OV bloki fayldan o'qib sinaladi.
//   node --test assets/js/acad-ov.test.mjs
//   «Davomat» — tanlangan sana bo'yicha har sinf holati (kiritilmagan / qisman / kiritilgan), «Imtihon jadvali» — yaqin 14 kun imtihonlari,
//   «Baholar» — chorak bo'yicha baho qo'yilgan o'quvchilar ulushi. Avval uchala bo'lim bo'sh «— tanlang —» bilan ochilardi.
//   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// ACAD-OV:BEGIN'), b = ADM.indexOf('// ACAD-OV:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const O = (() => {
  const ctx = vm.createContext({});
  vm.runInContext(block + '\n;this.__o = { ACAD_OV_DAYS, attOverview, examsAhead, gradesOverview, acadOvChip };', ctx);
  return ctx.__o;
})();
const ids = a => JSON.stringify([...a].map(r => r.k));

test('blok bitta; uchala bo‘lim sinf tanlanmaganda umumiy ko‘rinishni chizadi', () => {
  assert.ok(block.length > 0);
  assert.equal((ADM.match(/ACAD-OV:BEGIN/g) || []).length, 1);
  for (const n of ['attOverview', 'examsAhead', 'gradesOverview', 'acadOvChip']) assert.equal((ADM.match(new RegExp(`function ${n}\\(`, 'g')) || []).length, 1, n);
  assert.equal(O.ACAD_OV_DAYS, 14);
  // Davomat: sinf tanlanmagan — overview(); sahifa ochilganda load() chaqiriladi
  assert.match(ADM, /if\(!ck\)\{ \+\+attGen; overview\(\); return; \}/);
  assert.match(ADM, /const \{rows, tot\}=attOverview\(groups, marks\);/);
  assert.match(ADM, /if\(!SESSION\.isAdmin && visKeys\.length===1\) \$\('#att-class'\)\.value=visKeys\[0\];\n  load\(\);/);
  // Imtihonlar va baholar
  assert.match(ADM, /const ck=\$\('#ex-class'\)\.value; if\(!ck\)\{ overview\(\); return; \}/);
  assert.match(ADM, /const list=examsAhead\(items, from, to\)/);
  assert.match(ADM, /const rows=gradesOverview\(gvisKeys\.map\(/);
  assert.doesNotMatch(ADM, /Sinf, fan va chorakni tanlang\./, 'eski bo‘sh xabar qolmagan');
  // sinf ro'yxati va umumiy ko'rinish bir xil «shu sanada o'qiyotgan» qoidasidan foydalanadi
  assert.match(ADM, /const enrolledOn=s=>enrolledOnDate\(s, date\);/);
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

test('acadOvChip: holat rangi va belgisi', () => {
  assert.match(O.acadOvChip('none', 'Kiritilmagan'), /data-ovst="none".*#B42318.*>Kiritilmagan</);
  assert.match(O.acadOvChip('part', 'Qisman'), /data-ovst="part".*#B45309/);
  assert.match(O.acadOvChip('all', 'Kiritilgan ✓'), /data-ovst="all".*#1F7A4D/);
});
