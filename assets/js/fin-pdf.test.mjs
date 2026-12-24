// fin-pdf.test.mjs — hisobot va ro'yxatlarni PDF qilib yuklab olish (reliz 68; egasi, 2026-12-24: «Maktab hujjatlarini yuklab olishda
//   PDF shaklida ham yuklab olish imkoni bo'lsin»).
//   node --test assets/js/fin-pdf.test.mjs
//   1) katak -> matn (son, tiyin, sana), fayl nomi; 2) varaq -> bloklar; 3) joylashtirish — hech narsa sahifadan chiqmaydi, keng jadval bo'linadi;
//   4) haqiqiy kutubxona va shrift bilan PDF; 5) ESF va INPS varaqlari; 6) manbada — Excel / CSV tugmasi yonida PDF, huquqi bir xil.
//   Ma'lumotlar to'qima (haqiqiy ism, summa yo'q).
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import * as P from './fin-pdf.js';
import { esfSheet } from './fin-esf.js';
import { ptaxSheet } from './fin-ptax.js';

const require = createRequire(import.meta.url), here = p => new URL(p, import.meta.url);
const src = p => fs.readFileSync(here(p), 'utf8');
const { jsPDF } = require('../../vendor/jspdf/jspdf.umd.min.js');
const font = f => fs.readFileSync(here('../../vendor/dejavu/' + f)).toString('latin1');
const lib = { jsPDF, regular: font('DejaVuSansCondensed.ttf'), bold: font('DejaVuSansCondensed-Bold.ttf') };
const meas = (s, fs2, b) => String(s).length * fs2 * (b ? 0.56 : 0.5);
const A4 = { p: [595.28, 841.89], l: [841.89, 595.28] };
const nb = s => s.replace(/\u00A0/g, ' ');

test('katak -> matn: son, tiyin, manfiy, sana, bo‘sh', () => {
  assert.equal(nb(P.numText(1234567, { group: true })), '1 234 567');
  assert.equal(nb(P.numText(1234.5, { group: true, dec: true })), '1 234,50');
  assert.equal(P.numText(-5), '−5');
  assert.equal(P.numText(0), '0');
  assert.equal(P.cellText(new Date(2026, 11, 5)), '05.12.2026');
  assert.equal(P.cellText({ t: 'n', v: 46361, z: 'dd.mm.yyyy' }), '05.12.2026');
  for (const v of [null, undefined, '', '  ', { v: '' }]) assert.equal(P.cellText(v), '');
  assert.equal(P.isNum({ v: 7 }), true); assert.equal(P.isNum('7'), false);
});

test('fayl nomi: kengaytma almashadi, «-ismsiz» belgisi saqlanadi, .pdf ikki marta yozilmaydi', () => {
  assert.equal(P.pdfName('Kassa_main_2026-12-ismsiz.xlsx'), 'Kassa_main_2026-12-ismsiz.pdf');
  assert.equal(P.pdfName('oquvchilar.csv'), 'oquvchilar.pdf');
  assert.equal(P.pdfName('arxiv_2026-12-25.pdf'), 'arxiv_2026-12-25.pdf');
  assert.equal(P.pdfName('Kun 25.12.2026'), 'Kun 25.12.2026.pdf');
  assert.equal(P.pdfName(''), 'hujjat.pdf');
});

test('varaq -> bloklar: sarlavha matnlari, jadval boshi, jami qatori', () => {
  const s = P.listSheet('R', ['Iqror Academy', 'Ro‘yxat'], ['№', 'Ism', 'Summa'], [[1, 'Sinov A', 100], [2, 'Sinov B', 200], ['', 'Jami', 300]]);
  const b = P.classify(s);
  assert.deepEqual(b.filter(x => x.type === 'text').length, 2);
  const T = b.find(x => x.type === 'table');
  assert.deepEqual(T.head, ['№', 'Ism', 'Summa']);
  assert.equal(T.rows.at(-1).kind, 'total');
  assert.deepEqual(P.classify({ rows: [] }), []);
});

test('joylashtirish: uzun va keng jadvalda ham matn sahifa ichida, sarlavha har sahifada, hamma qator bor', () => {
  const n = 400, long = P.listSheet('U', ['Sinov'], ['№', 'Ism', 'Izoh', 'Summa'], Array.from({ length: n }, (_, i) => [i + 1, 'Sinov ' + i, 'Uzun izoh matni '.repeat(i % 9), i * 1000]));
  const C = 40, wide = P.listSheet('K', ['Sinov'], ['Kod', 'Nomi', ...Array.from({ length: C }, (_, i) => 'Ustun ' + i)], Array.from({ length: 30 }, (_, r) => ['K' + r, 'Nom ' + r, ...Array.from({ length: C }, (_, i) => 1e9 + r * i)]));
  const tall = P.listSheet('B', ['Sinov'], ['№', 'Izoh', 'Summa'], [[1, 'juda uzun izoh '.repeat(2500), 5]]);
  for (const s of [long, wide, tall]) {
    const L = P.layoutSheet(s, meas), [W, H] = A4[L.o];
    assert.ok(L.pages.length > 1, s.name);
    for (const pg of L.pages) for (const o of pg) {
      if (o.k === 't') assert.ok(o.x >= 0 && o.x + meas(o.s, o.fs, o.b) <= W + 0.5 && o.y > 0 && o.y <= H - 20, `${s.name}: ${JSON.stringify(o)}`);
      if (o.k === 'r') assert.ok(o.x + o.w <= W && o.y + o.h <= H, s.name);
    }
  }
  const L = P.layoutSheet(long, meas), txt = L.pages.map(p => p.filter(o => o.k === 't').map(o => o.s));
  assert.ok(txt.every(p => p.includes('Ism')), 'jadval sarlavhasi har sahifada');
  const all = new Set(txt.flat()); for (let i = 0; i < n; i++) assert.ok(all.has('Sinov ' + i), 'qator ' + i);
  const w = new Set(P.layoutSheet(wide, meas).pages.flat().filter(o => o.k === 't').map(o => nb(o.s))); for (let i = 0; i < C; i++) assert.ok(w.has('Ustun ' + i) || w.has('Ustun'), 'ustun ' + i);
  assert.ok([...w].some(s => /qismga bo‘lingan/.test(s)), 'keng jadval bo‘linganini aytadi');
});

test('haqiqiy kutubxona: PDF tuziladi, o‘zbek harflari shriftda bor, matn lotinga o‘giriladi', () => {
  const seen = [], latin = s => { seen.push(s); return s.replace('Жами', 'Jami'); };
  const d = P.buildPdf(lib, [P.listSheet('Varaq', ['Iqror Academy', 'O‘zbek harflari: o‘ g‘ sh ch ʼ ’ № « » — −'], ['№', 'Ism', 'Summa'], [[1, 'G‘ofurjon 😀', 1000], ['', 'Жами', 1000]]), P.listSheet('Ikki', ['x'], ['A', 'B', 'C'], [['1', '2', '3']])], { latin, title: 'sinov' });
  const u = Buffer.from(d.output('arraybuffer'));
  assert.equal(u.subarray(0, 5).toString(), '%PDF-');
  assert.equal(d.getNumberOfPages(), 2);
  assert.ok(seen.includes('Жами'));
  const m = d.getFont('DejaVu', 'normal').metadata;
  for (const ch of 'O‘zG‘gʼ’№«»—−') assert.ok(m.characterToGlyph(ch.codePointAt(0)), 'shriftda yo‘q: ' + ch);
});

test('ESF va INPS varaqlari: CSV dagi maydonlar, jami, ismsiz izohi; bo‘sh maydon «—»', () => {
  const e = esfSheet({ seller: { name: 'SINOV MAKTAB', stir: '000000300' }, buyer: { name: 'Sinov Zavod', stir: '000000301' }, items: [{ no: 1, name: 'Ta’lim xizmati', ikpu: '0', unit: 'xizmat', qty: 1, price: 2000, amount: 2000, vat: 'QQSsiz' }], total: 2000 }, '2026-12');
  assert.equal(e.rows.at(-1).at(-1).v, 2000);
  assert.equal(e.rows[e.head][0], '№');
  assert.ok(e.rows.some(r => r[0] === 'Xaridor hisobi' && r[1] === '—'));
  assert.doesNotThrow(() => P.buildPdf(lib, [esfSheet(null, '')], {}));
  const S = { masked: true, people: [{ e: 'e:1', amount: 100, pit: 12, inps: 1, social: 12, net: 88 }, { e: 'e:2', amount: 50, pit: 6, inps: 0.5, social: 6, net: 44 }] };
  const t = ptaxSheet(S, '2026-12');
  assert.deepEqual(t.rows.at(-1).slice(2).map(c => c.v), [150, 18, 1.5, 18, 132]);
  assert.ok(t.rows.some(r => /Ismsiz nusxa \(FD-28\)/.test(r[0] || '')));
  assert.ok(!ptaxSheet({ ...S, masked: false }, '').rows.some(r => /Ismsiz/.test(r[0] || '')));
});

test('manba: har bir Excel / CSV tugmasi yonida PDF tugmasi — huquqi va bosilishi bir xil joyda', () => {
  const A = src('../../admin.html'), F = f => src('./' + f);
  for (const [t, x, p] of [[A, 'stu-export', 'stu-export-pdf'], [A, 'col-export', 'col-export-pdf'], [A, 'pf-csv', 'pf-pdf'], [A, 'ar-csv', 'ar-pdf'], [A, 'adm-export', 'adm-export-pdf'], [A, 'fin-debt-csv', 'fin-debt-pdf'],
    [F('fin-cp.js'), 'cs-xlsx', 'cs-pdf'], [F('fin-esf.js'), 'es-csv', 'es-pdf'], [F('fin-ptax.js'), 'pt-csv', 'pt-pdf'], [F('fin-matrix.js'), 'mx-xlsx', 'mx-pdf'], [F('fin-gl.js'), 'gl-xlsx', 'gl-pdf'], [F('fin-gl.js'), 'gl-pack', 'gl-pack-pdf'],
    [F('fin-kassa.js'), 'kdr-xlsx', 'kdr-pdf'], [F('fin-kassa.js'), 'kmr-xlsx', 'kmr-pdf'], [F('fin-kassa.js'), 'kj-xlsx', 'kj-pdf'], [F('fin-kassa.js'), 'km-pack', 'km-pdf']]) {
    const i = t.indexOf(`id="${x}"`), j = t.indexOf(`id="${p}"`);
    assert.ok(i > 0 && j > 0, `${x} / ${p}`);
    const [a, b] = i < j ? [i, j] : [j, i];
    assert.ok(!/`:|\$\{[^}]*\?`/.test(t.slice(a, b)), `${p} — ${x} bilan bitta shart ostida`);
    assert.ok(new RegExp(`#${p}['"\`]`).test(t), `${p} — hodisa ulangan`);
  }
  assert.match(F('fin-kassa.js'), /kcd-pdf/);
  assert.match(A, /savePdf:\s*savePdfSheets/);
});
