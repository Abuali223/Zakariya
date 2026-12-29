// grades-module.test.mjs — «Baholar» ixtiyoriy moduli (2026-12-18): ota-ona kabineti kartochkasi (index.html renderKabGrades / growthChart)
//   va admin.html dagi ulanishlar. Modul o'chiq (standart) — kartochka bo'sh, menyu avvalgidek; yoqilgan — jadval, o'rtacha, grafik.
//   node --test assets/js/grades-module.test.mjs     Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const IDX = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const fnSrc = (src, head) => { const a = src.indexOf(head); assert.ok(a >= 0, head); const b = src.indexOf('\n}\n', a); return src.slice(a, b + 3); };
const T = { uz: {}, ru: {} };
for (const k of ['kab_gr_title', 'kab_gr_loading', 'kab_gr_none', 'kab_gr_avg', 'kab_gr_subjects', 'kab_gr_quarters', 'kab_gr_subject', 'kab_gr_year', 'kab_gr_dynamics']) {
  const m = [...IDX.matchAll(new RegExp(`${k}:"([^"]*)"`, 'g'))].map(x => x[1]);
  assert.equal(m.length, 2, `${k}: uz va ru`);
  T.uz[k] = m[0]; T.ru[k] = m[1];
}

function kab(on, grades) {
  const box = { innerHTML: 'eski' };
  const ctx = vm.createContext({ T, lang: 'uz', esc: s => String(s).replace(/[&<>"]/g, c => `&#${c.charCodeAt(0)};`), $: sel => (sel === '#kab-grades' ? box : null),
    window: { IqrorFB: { getGradesEnabled: async () => on, getGrades: async () => grades } } });
  vm.runInContext(fnSrc(IDX, 'function growthChart(') + fnSrc(IDX, 'async function renderKabGrades(') + ';this.r=renderKabGrades;', ctx);
  return ctx.r('IQ-0001').then(() => box.innerHTML);
}

test('index.html: idish, chaqiruv, CSS va o‘qish funksiyalari joyida', () => {
  assert.match(IDX, /<div id="kab-att"><\/div><div id="kab-grades"><\/div>/);
  assert.match(IDX, /renderKabAttendance\(s\.id\)\); kabLazy\('kab-grades', \(\)=>renderKabGrades\(s\.id\)\);/);
  assert.match(IDX, /\.gtable\{width:100%/);
  assert.match(IDX, /async getGradesEnabled\(\)\{[\s\S]{0,300}doc\(db,'config','academic'\)[\s\S]{0,120}gradesEnabled===true/);
  assert.match(IDX, /async getGrades\(studentId\)\{[\s\S]{0,200}where\('studentId','==',studentId\)/);
});

test('modul o‘chiq — kartochka bo‘sh (baholar so‘ralmaydi ham)', async () => {
  let asked = false;
  const box = { innerHTML: 'x' };
  const ctx = vm.createContext({ T, lang: 'uz', esc: String, $: () => box,
    window: { IqrorFB: { getGradesEnabled: async () => false, getGrades: async () => { asked = true; return null; } } } });
  vm.runInContext(fnSrc(IDX, 'function growthChart(') + fnSrc(IDX, 'async function renderKabGrades(') + ';this.r=renderKabGrades;', ctx);
  await ctx.r('IQ-0001');
  assert.equal(box.innerHTML, '');
  assert.equal(asked, false);
});

test('modul yoqilgan: jadval, fan o‘rtachasi, umumiy o‘rtacha, choraklar soni va grafik', async () => {
  const html = await kab(true, { year: '2026-2027', subjects: { Matematika: { q1: 5, q2: 4 }, Fizika: { q1: 3, q2: null }, Bo_sh: { q1: null } } });
  assert.match(html, /Baholar · 2026-2027/);
  assert.match(html, /<td class="gsub">Fizika<\/td><td class="gcell g3">3<\/td><td class="gcell ">—<\/td>/);
  assert.match(html, /<td class="gsub">Matematika<\/td>[\s\S]*?<td class="gavg">4\.5<\/td>/);
  assert.doesNotMatch(html, /Bo_sh/, 'bahosiz fan ko‘rsatilmaydi');
  assert.match(html, /<b>4\.0<\/b><span>O‘rtacha<\/span>/, '(5+4+3)/3');
  assert.match(html, /<b>2\/4<\/b>/);
  assert.match(html, /class="gchart"[\s\S]*<path d="M/);
});

test('modul yoqilgan, baho yo‘q — «Hozircha baho kiritilmagan»', async () => {
  assert.match(await kab(true, { year: '', subjects: {} }), /Hozircha baho kiritilmagan/);
});

test('admin.html: Direktor sozlamasi va menyu ulanishi', () => {
  assert.match(ADM, /if\(SESSION\.isAdmin\)\{\n    const acCard=/);
  assert.match(ADM, /SESSION\.gradesOn=on; buildTabs\(\);/);
  assert.match(ADM, /keys:\['attendance','grades','homework',/);
});
