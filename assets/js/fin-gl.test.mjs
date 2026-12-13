// fin-gl.js («Bosh kitob», F4.6–F4.7) sinovi (faqat sof qism):  node --test assets/js/fin-gl.test.mjs
//   Oy oralig'i, tahlil matni (ism faqat names bo'lsa — FD-28), manba yorlig'i, XLSX varaqlari (OSV, kartochka, jurnal, tahlil),
//   fayl nomi («-ismsiz»), oy yopish qadamlari va MC-1 matnlari, xulosa; maosh (F4.7): xodim matni, holat, soliq formasi, XLSX. Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { monthRange, anText, sourceLabel, kindLabel, osvSheet, cardSheet, journalSheet, analysisSheet, fileName, stepLabel, mc1Label, closeSummary, som, payWho, paySummary, taxPayload, payrollSheet, runLabel } from './fin-gl.js';

const OSV = { from: '2027-01-01', to: '2027-01-31', account: null, by: null, masked: true, balanced: true,
  rows: [{ account: '4010', name: 'Xaridorlar', key: '', oDt: 0, oKt: 0, tDt: 1500000, tKt: 1100000, cDt: 400000, cKt: 0 },
         { account: '9030', name: 'Daromad', key: '', oDt: 0, oKt: 0, tDt: 0, tKt: 1500000, cDt: 0, cKt: 1500000 }],
  totals: { oDt: 0, oKt: 0, tDt: 1500000, tKt: 2600000, cDt: 400000, cKt: 1500000 } };

test('monthRange: oy boshi va oxiri (fevral, kabisa yili)', () => {
  assert.deepEqual(monthRange('2027-02'), { from: '2027-02-01', to: '2027-02-28' });
  assert.deepEqual(monthRange('2028-02'), { from: '2028-02-01', to: '2028-02-29' });
  assert.deepEqual(monthRange('2027-12'), { from: '2027-12-01', to: '2027-12-31' });
  assert.equal(monthRange('x'), null);
});

test('anText: ism faqat names bo‘lsa (FD-28)', () => {
  const an = { S: 'st1', INV: 'inv1' };
  assert.equal(anText(an, null), 'Faktura: inv1; O‘quvchi: st1');
  assert.equal(anText(an, { S: { st1: 'Sinov Bola' } }), 'Faktura: inv1; O‘quvchi: st1 (Sinov Bola)');
  assert.equal(anText(null), '');
});

test('sourceLabel va kindLabel', () => {
  assert.equal(sourceLabel({ sourceType: 'invoice', sourceId: 'inv1' }), 'Faktura · inv1');
  assert.equal(sourceLabel({ sourceType: null, reversalOf: 'e1' }), 'Storno');
  assert.equal(sourceLabel({}), '—');
  assert.equal(kindLabel('close'), 'oy yopish');
});

test('osvSheet: sarlavha (ismsiz), qatorlar, jami, balans', () => {
  const sh = osvSheet(OSV, { org: 'Sinov maktabi' });
  assert.equal(sh.name, 'OSV');
  assert.equal(sh.rows[0][0], 'Sinov maktabi');
  assert.match(sh.rows[3][0], /Ismsiz/);
  const h = sh.rows.findIndex(r => r[0] === 'Hisobvaraq');
  assert.deepEqual(sh.rows[h + 1], ['4010', 'Xaridorlar', 0, 0, 1500000, 1100000, 400000, 0]);
  assert.deepEqual(sh.rows.find(r => r[0] === 'Jami'), ['Jami', '', 0, 0, 1500000, 2600000, 400000, 1500000]);
  assert.deepEqual(sh.rows.at(-1), ['Balans (Σ Dt = Σ Kt)', 'mos']);
  assert.equal(typeof sh.rows[h + 1][4], 'number');   // summa — son
});

test('osvSheet: kesim ustuni va Direktor ismi', () => {
  const R = { ...OSV, account: '4010', by: 'S', masked: false, balanced: null, names: { S: { st1: 'Sinov Bola' } },
    rows: [{ account: '4010', name: 'Xaridorlar', key: 'st1', oDt: 0, oKt: 0, tDt: 10, tKt: 0, cDt: 10, cKt: 0 },
           { account: '4010', name: 'Xaridorlar', key: '', oDt: 0, oKt: 0, tDt: 0, tKt: 5, cDt: 0, cKt: 5 }] };
  const sh = osvSheet(R);
  const h = sh.rows.findIndex(r => r[0] === 'Hisobvaraq');
  assert.equal(sh.rows[h][2], 'O‘quvchi');
  assert.equal(sh.rows[h + 1][2], 'st1 — Sinov Bola');
  assert.equal(sh.rows[h + 2][2], '(tahlilsiz)');
  assert.match(sh.rows[3][0], /To‘liq/);
  assert.ok(!sh.rows.some(r => r[0] === 'Balans (Σ Dt = Σ Kt)'));
});

test('cardSheet: davr boshi, qatorlar (muxbir, qoldiq), oxiri, truncated', () => {
  const R = { from: '2027-01-01', to: '2027-01-31', account: '4010', name: 'Xaridorlar', opening: 100, tDt: 50, tKt: 20, closing: 130, count: 3, truncated: true, masked: true,
    lines: [{ day: '2027-01-05', no: 1, year: 2027, basis: 'Sinov', sourceType: 'invoice', sourceId: 'inv1', corr: ['9030'], debit: 50, credit: 0, balance: 150, articleId: null, analytics: { S: 'st1' }, note: '' },
            { day: '2027-01-06', no: 2, year: 2027, basis: 'Sinov 2', sourceType: null, corr: ['5010', '5110'], debit: 0, credit: 20, balance: 130, articleId: 'IN-01', analytics: {}, note: 'x' }] };
  const sh = cardSheet(R);
  const h = sh.rows.findIndex(r => r[0] === 'Sana');
  assert.deepEqual(sh.rows[h - 1], ['Davr boshi qoldig‘i', '', '', '', '', '', '', 100]);
  assert.deepEqual(sh.rows[h + 1].slice(0, 8), ['05.01.2027', '1/2027', 'Sinov', 'Faktura · inv1', '9030', 50, 0, 150]);
  assert.equal(sh.rows[h + 2][4], '5010, 5110');
  assert.ok(sh.rows.some(r => r[0] === 'Davr oxiri qoldig‘i' && r[7] === 130));
  assert.match(sh.rows.at(-1)[0], /jami 3/);
});

test('journalSheet: har qator alohida, jami', () => {
  const R = { from: '2027-01-01', to: '2027-01-31', count: 1, amount: 300, masked: false, names: { S: { st1: 'Sinov Bola' } },
    entries: [{ day: '2027-01-20', no: 5, year: 2027, kind: 'manual', basis: 'Sinov', sourceType: null, amount: 300,
      lines: [{ lineNo: 1, account: '5010', debit: 300, credit: 0, articleId: 'IN-01', analytics: { K: 'main' }, note: '' },
              { lineNo: 2, account: '4010', debit: 0, credit: 300, articleId: null, analytics: { S: 'st1' }, note: '' }] }] };
  const sh = journalSheet(R);
  const h = sh.rows.findIndex(r => r[0] === 'Sana');
  assert.equal(sh.rows[h + 1][2], 'qo‘lda');
  assert.equal(sh.rows[h + 2][10], 'O‘quvchi: st1 (Sinov Bola)');
  assert.deepEqual(sh.rows.at(-1), ['Yozuvlar', 1, '', 'Jami summa', 300]);
});

test('analysisSheet: Dt / Kt muxbirlar va jami', () => {
  const R = { from: '2027-01-01', to: '2027-01-31', account: '4010', name: 'X', opening: -5, closing: 25, tDt: 50, tKt: 20,
    debit: [{ account: '9030', name: 'Daromad', amount: 50 }], credit: [{ account: '5010', name: 'Kassa', amount: 20 }] };
  const sh = analysisSheet(R);
  assert.deepEqual(sh.rows.find(r => r[0] === 'Davr boshi'), ['Davr boshi', '', 5]);
  assert.deepEqual(sh.rows.find(r => r[0] === '9030'), ['9030', 'Daromad', 50]);
  assert.deepEqual(sh.rows.find(r => r[0] === 'Jami Kt aylanma'), ['Jami Kt aylanma', '', 20]);
  assert.deepEqual(sh.rows.at(-1), ['Davr oxiri', 25, '']);
});

test('fileName: hisobvaraq, davr, «-ismsiz» (FD-28)', () => {
  assert.equal(fileName('osv', OSV), 'bosh-kitob-osv-2027-01-01_2027-01-31-ismsiz.xlsx');
  assert.equal(fileName('card', { ...OSV, account: '4010', masked: false }), 'bosh-kitob-card-4010-2027-01-01_2027-01-31.xlsx');
});

test('oy yopish: qadam va MC-1 matni, xulosa', () => {
  assert.equal(stepLabel('MC-13'), 'MC-13. Oy qulfi (Direktor)');
  assert.equal(mc1Label({ code: 'ch5710', n: 2, channels: ['click', 'uzum'] }), '5710: kanal oyi yopilmagan — 2: click, uzum');
  assert.equal(mc1Label({ code: 'kassa_open_day', desk: 'main', n: 1 }), 'Kassa oy oxiri ro‘yxati: open_day (main) — 1');
  assert.deepEqual(closeSummary({ period: '2027-01', status: 'locked' }), { text: '2027-01 — qulflangan', tone: 'ok' });
  assert.equal(closeSummary({ period: '2027-02', ended: false }).tone, 'muted');
  assert.equal(closeSummary({ period: '2027-01', ended: true, ready: true }).tone, 'ok');
  assert.deepEqual(closeSummary({ period: '2027-01', ended: true, ready: false, steps: [{ status: 'blocked' }, { status: 'todo' }] }),
    { text: '2027-01 — 1 ta qadam to‘sib turibdi', tone: 'bad' });
  assert.equal(som(-1234567.5), '−1 234 567,50');
});

test('maosh: xodim matni (ism faqat names bo‘lsa), vedomost holati', () => {
  assert.equal(payWho({ e: 'teachers:t1', pid: 'T001' }, null), 'teachers:t1');
  assert.equal(payWho({ e: 'teachers:t1', pid: 'T001' }, { 'teachers:t1': 'Sinov Ustoz' }), 'teachers:t1 (Sinov Ustoz)');
  assert.equal(payWho({ e: null, pid: 'S009' }), 'S009 (kartasiz)');
  assert.equal(runLabel('returned'), 'qaytarilgan');
  assert.equal(runLabel(undefined), 'vedomost yo‘q');
  assert.equal(paySummary({ month: '2026-12', inGl: false }).tone, 'muted');
  assert.deepEqual(paySummary({ month: '2027-01', inGl: true, ended: true, run: null }), { text: '2027-01 — vedomost yo‘q', tone: 'warn' });
  assert.equal(paySummary({ month: '2027-01', inGl: true, ended: true, run: { status: 'returned' } }).tone, 'bad');
  assert.equal(paySummary({ month: '2027-02', inGl: true, ended: false, run: { status: 'approved' } }).tone, 'muted');
  assert.equal(paySummary({ month: '2027-01', inGl: true, ended: true, run: { status: 'approved' }, synced: { accr: true, tax: false } }).tone, 'warn');
  assert.deepEqual(paySummary({ month: '2027-01', inGl: true, ended: true, locked: true, run: { status: 'approved' }, synced: { accr: true, tax: null } }),
    { text: '2027-01 — bosh kitobda, oy qulflangan', tone: 'ok' });
});

test('maosh: soliq formasi — tekshiruv va parametr', () => {
  assert.deepEqual(taxPayload({ from: '2027-01', pit: '12', inps: '0,1', social: '12', noPit: ['teachers:t2', 'teachers:t2'] }),
    { p: { from: '2027-01', to: null, noPit: ['teachers:t2'], noSocial: [], pit: 12, inps: 0.1, social: 12 } });
  assert.deepEqual(taxPayload({}), { p: { from: null, to: null, noPit: [], noSocial: [], pit: null, inps: null, social: null } });
  assert.ok(taxPayload({ from: '2027-01', pit: '12', inps: '', social: '12' }).err);
  assert.ok(taxPayload({ from: '2027-13', pit: 1, inps: 0, social: 1 }).err);
  assert.ok(taxPayload({ from: '2027-03', to: '2027-02', pit: 1, inps: 0, social: 1 }).err);
  assert.ok(taxPayload({ from: '2027-01', pit: '120', inps: 0, social: 1 }).err);
  assert.ok(taxPayload({ from: '2027-01', pit: '1.234', inps: 0, social: 1 }).err);
  assert.ok(taxPayload({ from: '2027-01', pit: '1', inps: '2', social: 1 }).err);
});

test('maosh: XLSX varag‘i (ismsiz — ID, kartasiz qator, jami)', () => {
  const R = { month: '2027-01', day: '2027-01-31', run: { status: 'approved' }, masked: true, names: null,
    people: [{ e: 'teachers:t1', pid: 'T001', art: 'EX-01', account: '2010', amount: 2950000, pit: 354000, inps: 2950, social: 354000 },
             { e: null, pid: 'S009', art: 'EX-03', account: '9420', amount: 500000, pit: 0, inps: 0, social: 0, guess: true }],
    totals: { n: 2, amount: 3450000, pit: 354000, inps: 2950, social: 354000 } };
  const sh = payrollSheet(R, { org: 'Sinov maktab' });
  assert.equal(sh.name, 'Maosh');
  assert.deepEqual(sh.rows[0], ['Sinov maktab']);
  assert.match(sh.rows[3][0], /Ismsiz/);
  assert.deepEqual(sh.rows[6], ['teachers:t1', 'EX-01', '2010', 2950000, 354000, 2950, 354000, '']);
  assert.deepEqual(sh.rows[7], ['S009 (kartasiz)', 'EX-03', '9420', 500000, 0, 0, 0, 'lavozim aniqlanmadi']);
  assert.deepEqual(sh.rows.at(-1), ['Jami', '', '', 3450000, 354000, 2950, 354000, '']);
});
