// tt-clash.test.mjs — dars jadvali to'qnashuvlari (2026-12-18): admin.html TT-CLASH bloki fayldan o'qib sinaladi.
//   node --test assets/js/tt-clash.test.mjs     Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// TT-CLASH:BEGIN'), b = ADM.indexOf('// TT-CLASH:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const O = (() => { const ctx = vm.createContext({}); vm.runInContext(block + ';this.o={ ttNorm, ttClashes };', ctx); return ctx.o; })();
const kinds = r => JSON.stringify([...r].map(c => `${c.day} ${c.kind} ${c.who} ${c.idx} ${c.other}`));

test('blok bitta; jadval saqlashda chaqiriladi; maydonlar', () => {
  assert.ok(block.length > 0);
  assert.equal((ADM.match(/TT-CLASH:BEGIN/g) || []).length, 1);
  assert.match(ADM, /const cl=ttClashes\(ck, out, others, tLabel\);/);
  assert.match(ADM, /if\(te\) o\.teacher=te; if\(ro\) o\.room=ro;/, 'bo‘sh o‘qituvchi / xona yozilmaydi (eski jadval shakli saqlanadi)');
  assert.match(ADM, /name="tt_teacher" list="tt-teachers"/);
});

test('ttNorm: bo‘shliq, tire turi, nuqta, boshlang‘ich nol, katta-kichik harf', () => {
  for (const v of ['08:30-09:15', ' 8:30 – 09:15 ', '08.30 - 09.15', '8:30—9:15']) assert.equal(O.ttNorm(v), O.ttNorm('8:30-9:15'), v);
  assert.equal(O.ttNorm('  Ali   VALIYEV '), 'ali valiyev');
  assert.equal(O.ttNorm(null), '');
});

test('o‘qituvchi va xona boshqa sinfda shu vaqtda — to‘qnashuv; boshqa kun / vaqt / o‘qituvchi — yo‘q', () => {
  const mine = { mon: [{ time: '08:30', subject: 'Matematika', teacher: 'Ali Valiyev', room: '204' }, { time: '09:30', subject: 'Fizika', teacher: 'Olim', room: '101' }],
    tue: [{ time: '08:30', subject: 'Tarix', teacher: 'Ali Valiyev' }] };
  const others = [
    { classKey: 'uz-5-B', days: { mon: [{ time: '8:30', subject: 'Matematika', teacher: 'ali  valiyev', room: '301' }], tue: [{ time: '10:00', subject: 'X', teacher: 'Ali Valiyev' }] } },
    { classKey: 'uz-6-A', days: { mon: [{ time: '09:30', subject: 'Kimyo', teacher: 'Boshqa', room: '101' }], wed: [{ time: '08:30', teacher: 'Ali Valiyev', subject: 'Y' }] } },
    { classKey: 'uz-5-A', days: { mon: [{ time: '08:30', subject: 'Eski', teacher: 'Ali Valiyev', room: '204' }] } },   // o'zi (bazadagi eski holati) — hisobga olinmaydi
  ];
  const r = O.ttClashes('uz-5-A', mine, others, k => ({ 'uz-5-B': '5-B', 'uz-6-A': '6-A' })[k]);
  assert.equal(kinds(r), JSON.stringify(['mon teacher Ali Valiyev 0 uz-5-B', 'mon room 101 1 uz-6-A']));
});

test('bir sinfda bir vaqtda ikki dars; vaqtsiz va fansiz qatorlar tekshirilmaydi; bo‘sh kirish', () => {
  const r = O.ttClashes('k', { fri: [{ time: '10:00', subject: 'A' }, { time: '', subject: 'B' }, { time: '', subject: 'C' }, { time: '10:00', subject: '' }, { time: '10.00', subject: 'D' }] }, [], null);
  assert.equal(kinds(r), JSON.stringify(['fri class k 3 k']));   // idx — fanli qatorlar ichidagi o'rni (saqlash ham shu ro'yxat bilan belgilaydi)
  assert.equal(O.ttClashes('k', null, null).length, 0);
  assert.equal(O.ttClashes('k', { mon: 'xato' }, [null, { classKey: 'z' }]).length, 0);
});

test('ota-ona kabineti: o‘qituvchi va xona dars ostida (bo‘lsa); uz / ru matni', () => {
  const IDX = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
  assert.match(IDX, /\(r\.teacher\|\|r\.room\)\?`<span class="ktt-meta">/);
  assert.equal((IDX.match(/kab_tt_room:"/g) || []).length, 2);
});
