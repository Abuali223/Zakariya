// fin-gl.js («Bosh kitob», F4.6–F4.7) sinovi (faqat sof qism):  node --test assets/js/fin-gl.test.mjs
//   Oy oralig'i, tahlil matni (ism faqat names bo'lsa — FD-28), manba yorlig'i, XLSX varaqlari (OSV, kartochka, jurnal, tahlil),
//   fayl nomi («-ismsiz»), oy yopish qadamlari va MC-1 matnlari, xulosa; maosh (F4.7): xodim matni, holat, soliq formasi, XLSX;
//   qo'lda yozuv (F4.8): tahlil matni, summa, shablon qatorlari, yozuv va qayta tasnif formasi, xulosa; solishtiruv (F4.10): kalit matni,
//   xulosa, XLSX; maqsadli reyestr (F4.11): forma, moslik matni, xulosa, XLSX; hisobot shakllari (F5.1): muammolar, xulosa, ikki varaqli XLSX;
//   pul oqimi (F5.2): muammolar, xulosa, 4-shakl va statiyalar varag'i; nazorat (F5.5): band izohi, xulosa, XLSX, fayl nomi.
//   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { monthRange, anText, sourceLabel, kindLabel, osvSheet, osvDrill, cardSheet, journalSheet, analysisSheet, fileName, stepLabel, mc1Label, closeSummary, som, payWho, paySummary, taxPayload, payrollSheet, runLabel,
  parseAn, anStr, parseAmt, tplLines, manualPayload, reclassPayload, manualSummary, mcCounts, newReqId,
  subconto, regroup, packCheck, onecSheet, packJournalSheet, packCardsSheet, packAnalysisSheet, packCover, packSheets, packFileName,
  reconKey, reconSummary, reconSheet, RECON_SEC, targetPayload, targetCheckText, targetSummary, targetSheet,
  formsProblems, formsSummary, formsSheets, formsFileName, cfProblems, cfSummary, cfSheets, cfFileName,
  accrualProblems, accrualSummary, accrualSheet, accrualFileName, monLabel,
  ctlTitle, ctlDetail, controlSummary, controlSheet, controlFileName,
  openWhy, openSummary, openForm, openPayload, openSheet, openFileName } from './fin-gl.js';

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

test('osvSheet: balansdan tashqari (BT) qatorlar jamidan keyin, alohida; bitta hisobvaraq — oddiy (audit 2026-12-15, A8-F5)', () => {
  const bt = { account: '007', name: 'Hisobdan chiqarilgan qarz', kind: 'BT', key: '', oDt: 0, oKt: 0, tDt: 150000, tKt: 0, cDt: 150000, cKt: 0 };
  const R = { ...OSV, rows: [...OSV.rows, bt], offBalance: { oDt: 0, oKt: 0, tDt: 150000, tKt: 0, cDt: 150000, cKt: 0 } };
  const sh = osvSheet(R), j = sh.rows.findIndex(r => r[0] === 'Jami'), b = sh.rows.findIndex(r => r[0] === '007');
  assert.ok(b > j, 'BT qatori jamidan keyin');
  assert.match(sh.rows[b - 1][0], /Balansdan tashqari/);
  assert.deepEqual(sh.rows[j], ['Jami', '', 0, 0, 1500000, 2600000, 400000, 1500000]);
  assert.deepEqual(sh.rows.at(-1), ['Balans (Σ Dt = Σ Kt)', 'mos']);
  const one = osvSheet({ ...R, account: '007', balanced: null, rows: [bt], totals: { tDt: 150000, cDt: 150000 } });
  assert.ok(one.rows.findIndex(r => r[0] === '007') < one.rows.findIndex(r => r[0] === 'Jami'));
  assert.ok(!one.rows.some(r => /Balansdan tashqari/.test(r[0] || '')));
});

test('osvDrill: statiya kesimi qatoridan kartochka shu statiya bilan («-» — statiyasiz); tahlil kesimi — kalit (audit 2026-12-15, A8-F11)', () => {
  assert.deepEqual(osvDrill({ by: 'article', account: '5110' }, { account: '5110', key: 'EX-10' }), { account: '5110', key: '', value: '', article: 'EX-10' });
  assert.deepEqual(osvDrill({ by: 'article', account: '5110' }, { account: '5110', key: '' }), { account: '5110', key: '', value: '', article: '-' });
  assert.deepEqual(osvDrill({ by: 'S', account: '4010' }, { account: '4010', key: 'st1' }), { account: '4010', key: 'S', value: 'st1', article: '' });
  assert.deepEqual(osvDrill({ by: null }, { account: '9030', key: '' }), { account: '9030', key: '', value: '', article: '' });
  assert.match(cardSheet({ from: '2027-01-01', to: '2027-01-31', account: '5110', name: 'Bank', article: '-', lines: [] }).rows[1][0], /\(statiyasiz\)$/);
  assert.match(cardSheet({ from: '2027-01-01', to: '2027-01-31', account: '5110', name: 'Bank', article: 'EX-10', lines: [] }).rows[1][0], /\(statiya EX-10\)$/);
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

// ---------- F4.8: qo'lda yozuv ----------
test('parseAn / anStr: KALIT=qiymat, xatolar', () => {
  assert.deepEqual(parseAn('S=st1, e=teachers:t1'), { an: { S: 'st1', E: 'teachers:t1' } });
  assert.deepEqual(parseAn(''), { an: {} });
  assert.match(parseAn('S st1').err, /KALIT=qiymat/);
  assert.match(parseAn('S=a; S=b').err, /ikki marta/);
  assert.match(parseAn('S1=a').err, /KALIT/);
  assert.match(parseAn('TX=').err, /KALIT/);
  assert.deepEqual(parseAn('TX=, S=st1', true), { an: { S: 'st1' } });
  assert.equal(anStr({ S: 'st1', E: 'teachers:t1' }), 'E=teachers:t1, S=st1');
});

test('parseAmt: bo‘shliq va vergul, xato', () => {
  assert.equal(parseAmt('1 500 000,50'), 1500000.5);
  assert.equal(parseAmt(''), 0);
  assert.equal(parseAmt('1.234'), null);
  assert.equal(parseAmt('-5'), null);
  assert.equal(parseAmt('abc'), null);
});

const TPL = { code: 'pr63a', pr: 'PR-63', mc: 'MC-12', name: 'SK 483', lines: [{ side: 'D', accounts: ['9430', '9810'], article: 'EX-47' }, { side: 'K', accounts: ['6410'], keys: ['TX'] }] };
test('tplLines: shablondan qatorlar (birinchi hisobvaraq, statiya, kalitlar)', () => {
  const L = tplLines(TPL);
  assert.equal(L.length, 2);
  assert.deepEqual([L[0].side, L[0].account, L[0].articleId, L[0].an], ['D', '9430', 'EX-47', '']);
  assert.deepEqual([L[1].side, L[1].account, L[1].an], ['K', '6410', 'TX=']);
  assert.deepEqual(tplLines(null), []);
});

test('manualPayload: sabab majburiy, balans, bo‘sh kalit tashlanadi, BT balansdan tashqari', () => {
  const base = { day: '2027-01-19', reason: 'Sinov: buxgalter ma‘lumotnomasi', template: 'pr63a', reqId: 'abcdefgh1' };
  const L = tplLines(TPL); L[0].amount = '1 000 000'; L[1].amount = '1000000';
  const r = manualPayload({ ...base, lines: L });
  assert.equal(r.err, undefined);
  assert.equal(r.total, 1000000);
  assert.deepEqual(r.p.lines, [{ account: '9430', debit: 1000000, credit: 0, articleId: 'EX-47' }, { account: '6410', debit: 0, credit: 1000000 }]);
  assert.equal(r.p.template, 'pr63a');
  assert.match(manualPayload({ ...base, reason: 'qisqa', lines: L }).err, /Sabab/);
  const U = tplLines(TPL); U[0].amount = '5'; U[1].amount = '4';
  assert.match(manualPayload({ ...base, lines: U }).err, /Balanslanmagan/);
  const one = [{ side: 'D', account: '9430', amount: '5', articleId: 'EX-45', an: 'S=st1' }, { side: 'K', account: '4010', amount: '5', an: 'S=st1, M=2027-01' },
               { side: 'D', account: '007', amount: '5', an: 'S=st1' }];
  const b = manualPayload({ ...base, template: '', lines: one }, new Set(['007']));
  assert.equal(b.err, undefined); assert.equal(b.p.template, undefined); assert.equal(b.p.lines[2].account, '007');
  assert.match(manualPayload({ ...base, lines: [{ side: 'D', account: '', amount: '5' }] }).err, /hisobvaraq/);
  assert.match(manualPayload({ ...base, lines: [{ side: 'D', account: '6710', amount: '0' }, { side: 'K', account: '6720', amount: '5' }] }).err, /musbat/);
  assert.match(manualPayload({ ...base, lines: [] }).err, /ikki qator/);
});

test('reclassPayload: qayerdan / qayerga, kalitsiz, xatolar', () => {
  const f = { day: '2027-01-18', reason: 'Sinov: avans ro‘yxati bo‘yicha', reqId: 'abcdefgh2', from: { account: '4210', articleId: '', an: '', without: 'e' },
    to: [{ an: 'E=teachers:t1', amount: '1 000 000' }, { an: 'E=teachers:t2', amount: '500000' }, { account: '', articleId: '', an: '', amount: '' }] };
  const r = reclassPayload(f);
  assert.equal(r.err, undefined); assert.equal(r.total, 1500000);
  assert.deepEqual(r.p.from, { account: '4210', without: ['E'] });
  assert.deepEqual(r.p.to, [{ amount: 1000000, analytics: { E: 'teachers:t1' } }, { amount: 500000, analytics: { E: 'teachers:t2' } }]);
  assert.match(reclassPayload({ ...f, reason: '' }).err, /Sabab/);
  assert.match(reclassPayload({ ...f, from: { account: '' } }).err, /hisobvaraq/);
  assert.match(reclassPayload({ ...f, from: { account: '4210', an: 'E=x', without: 'E' } }).err, /Kalitsiz/);
  assert.match(reclassPayload({ ...f, to: [{ an: 'E=x', amount: 'x' }] }).err, /musbat/);
  assert.match(reclassPayload({ ...f, to: [] }).err, /kamida bitta/);
});

test('manualSummary va mcCounts; newReqId server talabiga mos', () => {
  const S = { month: '2027-01', period: 'open', templates: [TPL, { code: 'pr48', mc: 'MC-3' }, { code: 'pr17' }],
    byTemplate: { pr63a: 1, pr48: 2, pr17: 1 }, entries: [{ type: 'manual' }, { type: 'reclass', reversedBy: { no: 9 } }] };
  assert.deepEqual(manualSummary(S), { text: '2027-01 — qo‘lda yozuvlar: 2, shundan qayta tasnif 1, storno qilingan 1', tone: 'ok' });
  assert.match(manualSummary({ month: '2027-01', period: 'locked', entries: [] }).text, /yo‘q · oy qulflangan/);
  assert.deepEqual(mcCounts(S), { 'MC-12': 1, 'MC-3': 2 });
  assert.match(newReqId(), /^[A-Za-z0-9_-]{8,64}$/);
});

// ---------- F4.9: oylik to'plam va 1C shabloni ----------
const PX = () => ({
  month: '2027-01', from: '2027-01-01', to: '2027-01-31', period: 'open', masked: true, names: null,
  entries: { e1: { no: 1, year: 2027, day: '2027-01-12', kind: 'auto', basis: 'To‘lov (p1) [ismsiz]', sourceType: 'payment', sourceId: 'p1' },
             e2: { no: 2, year: 2027, day: '2027-01-15', kind: 'storno', basis: 'Storno №1', reversalOf: 'e0' } },
  postings: [
    { e: 'e1', n: 1, d: '4010', dAn: { S: 'st1', M: '2027-01' }, k: '9390', kAn: {}, kArt: 'IN-06', amount: 700000 },
    { e: 'e1', n: 2, d: '4010', dAn: { S: 'st1', M: '2027-01' }, k: '6310', kAn: { S: 'st2' }, amount: 300000 },
    { e: 'e2', n: 1, d: '6310', dAn: { S: 'st1' }, k: '9390', kAn: {}, kArt: 'IN-06', amount: -50000 }],
  osv: { from: '2027-01-01', to: '2027-01-31', masked: true, balanced: true, totals: {}, rows: [
    { account: '4010', name: 'O‘quvchilar', oDt: 100, oKt: 0, tDt: 1000000, tKt: 0, cDt: 1000100, cKt: 0 },
    { account: '6310', name: 'Avanslar', oDt: 0, oKt: 0, tDt: -50000, tKt: 300000, cDt: 0, cKt: 350000 },
    { account: '9390', name: 'Boshqa daromad', oDt: 0, oKt: 0, tDt: 0, tKt: 650000, cDt: 0, cKt: 650000 }] },
  check: { ok: true, accounts: 3, pairs: 3, normalized: 0, diffs: [], amount: 950000 } });

test('subconto: tartib S, …, M; ortig‘i «+n»; ism faqat names bo‘lsa', () => {
  assert.deepEqual(subconto({ M: '2027-01', S: 'st1' }), { kinds: 'O‘quvchi, Oy', vals: ['st1', '2027-01', ''] });
  assert.deepEqual(subconto({ M: 'm', S: 's', E: 'e', C: 'c' }, { S: { s: 'Ali' } }), { kinds: 'O‘quvchi, Xodim, Kontragent (+1)', vals: ['Ali', 'e', 'c'] });
  assert.deepEqual(subconto(null), { kinds: '', vals: ['', '', ''] });
});
test('regroup / packCheck: juftlar OSV aylanmasiga qayta yig‘iladi; farq — hisobvaraq nomi bilan', () => {
  const X = PX();
  assert.deepEqual(Object.fromEntries(regroup(X)), { 4010: { dt: 1000000, kt: 0 }, 9390: { dt: 0, kt: 650000 }, 6310: { dt: -50000, kt: 300000 } });
  assert.deepEqual(packCheck(X), { ok: true, bad: [] });
  X.postings[1].amount = 299999;
  assert.deepEqual(packCheck(X), { ok: false, bad: ['4010', '6310'] });
  X.postings.push({ e: 'e1', d: '5110', k: '4010', amount: 0.5 });
  assert.ok(packCheck(X).bad.includes('5110'));
});
test('onecSheet: 1-qator ustunlar; sana — Excel soni, hisobvaraq — matn, summa — son; storno manfiy; statiya; jami', () => {
  const sh = onecSheet(PX());
  assert.equal(sh.name, '1C Provodkalar');
  assert.equal(sh.rows[0][0], 'Sana'); assert.equal(sh.rows[0].length, 16);
  const r = sh.rows[1];
  assert.deepEqual(r[0], { t: 'n', v: 46399, z: 'dd\\.mm\\.yyyy' });
  assert.deepEqual([r[1], r[2], r[3], r[4].v, r[5], r[6], r[7], r[8], r[14], r[15]], ['1/2027', '4010', '9390', 700000, 'IN-06', 'O‘quvchi, Oy', 'st1', '2027-01', 'To‘lov (p1) [ismsiz]', 'e1']);
  assert.equal(sh.rows[3][4].v, -50000);
  assert.equal(sh.rows[4].length, 0);                                    // bo'sh qator — yuklash oralig'i chegarasi
  assert.equal(sh.rows[5][4].v, 950000);
  assert.ok(sh.rows.some(x => /Ismsiz nusxa/.test(x[0] || '')));
  assert.equal(onecSheet({ postings: [] }).rows[1][0], 'Shu oyda provodka yo‘q');
});
test('packCardsSheet: davr boshi, ketma-ket qoldiq, muxbir, davr oxiri', () => {
  const rows = packCardsSheet(PX()).rows;
  const i = rows.findIndex(x => x[0] === '6310 Avanslar');
  assert.deepEqual(rows[i + 1].slice(-1), [0]);
  assert.deepEqual([rows[i + 2][3], rows[i + 2][6], rows[i + 2][7]], ['4010', 300000, -300000]);
  assert.deepEqual([rows[i + 3][3], rows[i + 3][5], rows[i + 3][7]], ['9390', -50000, -350000]);
  assert.deepEqual(rows[i + 5].slice(-1), [-350000]);
});
test('packAnalysisSheet / packJournalSheet / packCover / packSheets: varaqlar va jami', () => {
  const X = PX();
  const an = packAnalysisSheet(X).rows, k = an.findIndex(x => x[0] === '4010 O‘quvchilar');
  assert.deepEqual([an[k + 1][1], an[k + 1][2], an[k + 2][1], an[k + 2][2]], ['6310 Avanslar', 300000, '9390 Boshqa daromad', 700000]);
  const j = packJournalSheet(X).rows; assert.deepEqual(j[j.length - 1].slice(0, 2), ['Provodkalar', 3]);
  const cv = packCover(X).rows; assert.equal(cv.find(x => x[0] === 'OSV ga qayta yig‘ish')[1], 'mos (3 hisobvaraq)');
  X.check = { ok: false, diffs: [{ account: '2010' }], normalized: 2, amount: 1 };
  const cv2 = packCover(X).rows;
  assert.equal(cv2.find(x => x[0] === 'OSV ga qayta yig‘ish')[1], 'MOS EMAS: 2010');
  assert.ok(cv2.some(x => x[0] === 'Diqqat'));
  assert.deepEqual(packSheets(PX()).map(s => s.name), ['Mundarija', 'E5 Jurnal', 'E6 OSV', 'E7 Kartochkalar', 'E8 Tahlillar', '1C Provodkalar']);
  assert.equal(packFileName(PX()), 'bosh-kitob-toplam-2027-01-ismsiz.xlsx');
  assert.ok(packSheets(PX()).every(s => s.name.length <= 31 && !/[\\/?*:[\]]/.test(s.name)));
});
test('oylik to‘plam: balansdan tashqari qator — bir tomonlama provodka (Kt bo‘sh), OSV ga qayta yig‘iladi (audit 2026-12-15, A8-F5)', () => {
  const X = PX();
  X.postings.push({ e: 'e3', n: 1, d: '007', dAn: { S: 'st2' }, dArt: null, k: null, kAn: null, kArt: null, amount: 150000 });
  X.entries.e3 = { no: 3, year: 2027, day: '2027-01-20', kind: 'manual', basis: 'Sinov PR-18' };
  X.osv.rows.push({ account: '007', name: 'Hisobdan chiqarilgan qarz', kind: 'BT', oDt: 0, oKt: 0, tDt: 150000, tKt: 0, cDt: 150000, cKt: 0 });
  assert.deepEqual(regroup(X).get('007'), { dt: 150000, kt: 0 });
  assert.ok(!regroup(X).has(null));
  assert.deepEqual(packCheck(X), { ok: true, bad: [] });
  const r = onecSheet(X).rows[4];
  assert.deepEqual([r[2], r[3], r[4].v, r[6], r[7], r[10]], ['007', '', 150000, 'O‘quvchi', 'st2', '']);
  assert.ok(onecSheet(X).rows.some(x => /bir tomonlama/.test(x[0] || '')));
  assert.ok(onecSheet(X).rows.some(x => /provodkalarga kirmaydi/.test(x[0] || '')));
  assert.equal(packJournalSheet(X).rows.find(x => x[3] === '007')[5], '');
  const cs = packCardsSheet(X).rows, i = cs.findIndex(x => x[0] === '007 Hisobdan chiqarilgan qarz');
  assert.deepEqual([cs[i + 2][3], cs[i + 2][5], cs[i + 2][7]], ['', 150000, 150000]);
  const an = packAnalysisSheet(X).rows, k = an.findIndex(x => x[0] === '007 Hisobdan chiqarilgan qarz');
  assert.deepEqual([an[k + 1][1], an[k + 1][2]], ['(muxbirsiz — balansdan tashqari)', 150000]);
});

// ---------------------------------------------------------------- solishtiruv (F4.10)
const RC = () => ({ month: '2027-01', from: '2027-01-01', to: '2027-01-31', today: '2027-02-03', period: 'open', ok: false, bad: 2, sum: 70000, masked: false,
  desks: { main: 'Asosiy kassa', sinov: 'Sinov kassasi' }, channels: { click: 'Click' }, names: { S: { st1: 'Sinov Bola Bir' }, E: {} },
  sections: {
    cash: { asOf: '2027-01-31', n: 2, bad: 1, gl: 380000, sub: 400000, diff: -20000, rows: [{ key: 'main', gl: 380000, sub: 400000, diff: -20000 }, { key: 'sinov', gl: 7000, sub: 0, diff: 7000, test: true }] },
    ch: { asOf: '2027-01-31', n: 1, bad: 0, gl: 450000, sub: 450000, diff: 0, rows: [{ key: 'click', gl: 450000, sub: 450000, diff: 0 }] },
    acc: { asOf: '2027-01-31', n: 1, bad: 0, gl: 90000, sub: 90000, diff: 0, rows: [] },
    st: { asOf: '2027-02-03', n: 3, bad: 1, gl: 350000, sub: 300000, diff: 50000, rows: [{ key: 'st1', gl: 700000, sub: 650000, diff: 50000 }] } } });
test('reconKey: kassa va kanal nomi bilan, o‘quvchi ismi faqat names bo‘lsa, bo‘sh kalit', () => {
  const R = RC();
  assert.equal(reconKey('cash', 'main', R), 'Asosiy kassa (main)');
  assert.equal(reconKey('ch', 'cit', R), 'cit');
  assert.equal(reconKey('st', 'st1', R), 'st1 — Sinov Bola Bir');
  assert.equal(reconKey('st', 'st1', { ...R, names: null }), 'st1');
  assert.equal(reconKey('acc', 'teachers:t1', R), 'teachers:t1');
  assert.equal(reconKey('acc', '', R), '(tahlilsiz)');
});
test('reconSummary: mos / farq, MC-1 matni', () => {
  assert.deepEqual(reconSummary(RC()), { text: '2027-01 — 2 ta farq, jami 70 000', tone: 'bad' });
  assert.equal(reconSummary({ ...RC(), ok: true }).tone, 'ok');
  assert.equal(reconSummary(null).text, '');
  assert.match(mc1Label({ code: 'recon', n: 2 }), /^Hisob solishtiruvlarida farq .* — 2$/);
  // audit 2026-12-15 (A2-F9): Direktor tasdig'ini kutayotgan HR / MM o'z maosh qatori — tushunarli matn (kod emas)
  assert.match(mc1Label({ code: 'payrollDir', n: 1 }), /^HR \/ Moliya menejerining o‘z maosh qatori Direktor tasdig‘ini kutmoqda .* — 1$/);
});
test('reconSheet: bo‘limlar, sinov kassasi belgisi, jami qatorlari', () => {
  const sh = reconSheet(RC(), { org: 'Sinov' });
  assert.equal(sh.name, 'Solishtiruv');
  const r = sh.rows;
  assert.deepEqual(r.find(x => x[1] === 'Asosiy kassa (main)').slice(2, 5), [380000, 400000, -20000]);
  assert.equal(r.find(x => x[1] === 'Sinov kassasi (sinov)')[5], 'sinov kassasi (sanalmaydi)');
  assert.equal(r.filter(x => String(x[0]).endsWith('— jami')).length, RECON_SEC.length);
  assert.deepEqual(r.find(x => x[0] === RECON_SEC[3][1] + ' — jami').slice(1, 5), ['3 kalit, farqli 1', 350000, 300000, 50000]);
  assert.match(r[3][0], /To‘liq nusxa/);
  assert.match(reconSheet({ ...RC(), masked: true }).rows[3][0], /Ismsiz/);
});

test('targetPayload: summa, qoldiq, maqsad, asos, kalit', () => {
  const f = { day: '2027-01-20', amount: '300 000,50', purpose: '  Sinov: o‘quv jihozlari ', docRef: 'Sinov-1', reqId: 'abcdef12' };
  assert.deepEqual(targetPayload(f, 1000000).p, { day: '2027-01-20', amount: 300000.5, purpose: 'Sinov: o‘quv jihozlari', docRef: 'Sinov-1', reqId: 'abcdef12' });
  assert.match(targetPayload({ ...f, amount: '0' }).err, /musbat/);
  assert.match(targetPayload({ ...f, amount: '1,234' }).err, /musbat/);
  assert.match(targetPayload(f, 1000).err, /qoldig‘i yetmaydi: 1 000/);
  assert.match(targetPayload({ ...f, purpose: 'abc' }).err, /Maqsadni/);
  assert.match(targetPayload({ ...f, docRef: 'x'.repeat(121) }).err, /uzun/);
  assert.match(targetPayload({ ...f, reqId: '' }).err, /kaliti/);
  assert.equal(targetPayload({ ...f, day: '' }).p.day, null);
  assert.ok(targetPayload(f).p, 'qoldiq noma’lum — tekshirilmaydi');
});
test('targetCheckText va targetSummary: mos / mos emas sabablari', () => {
  assert.equal(targetCheckText({ ok: true }), '8840 bilan mos');
  assert.equal(targetCheckText({ ok: false, reasons: ['foreign', 'negative'], foreign: 1, foreignSum: 100 }),
    'mos emas: reyestrdan tashqari 8840 debeti, 8840 qoldig‘i manfiy (1 yozuv, 100)');
  assert.deepEqual(targetSummary({ month: '2027-01', check: { ok: true, balance: 700000, used: 300000 } }),
    { text: '2027-01 — mos: 8840 qoldig‘i 700 000, ishlatilgan 300 000', tone: 'ok' });
  assert.equal(targetSummary({ month: '2027-01', check: { ok: true, balance: 0, used: 0 } }).tone, 'muted');
  assert.equal(targetSummary({ month: '2027-01', check: { ok: false, reasons: ['mismatch'] } }).tone, 'bad');
  assert.equal(targetSummary(null).text, '');
});
test('targetSheet: holat, yig‘ma, reyestr qatorlari (bekor — sana va sabab), hisoblanish', () => {
  const S = { month: '2027-01', check: { ok: true, to: '2027-01-31', accrued: 1000000, used: 300000, usedGl: 300000, balance: 700000 },
    rows: [{ day: '2027-01-20', no: 3, year: 2027, purpose: 'Sinov jihozlar', docRef: 'S-1', amount: 300000, status: 'posted', byName: 'Sinov Buxgalter' },
           { day: '2027-01-21', no: 4, year: 2027, purpose: 'Sinov kitoblar', docRef: '', amount: 50000, status: 'void', voidDay: '2027-02-05', voidReason: 'Sinov xato', byName: 'B' }],
    accruals: [{ day: '2027-01-19', no: 2, year: 2027, basis: 'PR-63 · Sinov', amount: 1000000, kind: 'manual' }] };
  const sh = targetSheet(S, { org: 'Sinov' });
  assert.equal(sh.name, 'Maqsadli reyestr');
  assert.deepEqual(sh.rows[2], ['Holat 31.01.2027: 8840 bilan mos']);
  assert.deepEqual(sh.rows[6], ['8840 qoldig‘i', 700000]);
  assert.deepEqual(sh.rows[9], ['20.01.2027', '3/2027', 'Sinov jihozlar', 'S-1', 300000, 'yozilgan', 'Sinov Buxgalter']);
  assert.equal(sh.rows[10][5], 'bekor (05.02.2027: Sinov xato)');
  assert.deepEqual(sh.rows.at(-1), ['19.01.2027', '2/2027', 'PR-63 · Sinov', '', 1000000, 'qo‘lda', '']);
});

const FS = (over = {}) => ({ period: '2027-01', from: '2027-01-01', to: '2027-01-31', yearStart: '2027-01-01', glStart: '2027-01-01', prevFrom: null, prevTo: null,
  status: 'ok',
  checks: { balance: { ok: true, aktiv: 5400000, passiv: 5400000, diff: 0, aktivStart: 4000000, passivStart: 4000000, diffStart: 0 },
            result: { applicable: true, ok: true, f270: 900000, mc11: 900000, diff: 0, openMonths: [] }, tech0000: { ok: true, end: 0, start: 0 }, unmapped: [], negative: [] },
  form1: [{ code: 'A', name: 'AKTIV', kind: 'head' }, { code: '010', name: 'Asosiy vositalar', kind: 'item', total: false, start: 5000000, end: 5000000 },
          { code: '400', name: 'Balans aktivi bo‘yicha jami', kind: 'total', total: true, start: 4000000, end: 5400000 }],
  form2: [{ code: '010', name: 'Sof tushum', kind: 'inc', total: false, value: 1400000, prev: null },
          { code: '270', name: 'Sof foyda (zarar)', kind: 'res', total: true, value: -50000, prev: 900000 }], ...over });
test('formsProblems / formsSummary: ok, qoralama, xato, boshlanmagan', () => {
  assert.deepEqual(formsProblems(FS()), []);
  assert.deepEqual(formsSummary(FS()), { text: '2027-01 — balans mos (400 = 780), sof natija = MC-11 (900 000)', tone: 'ok' });
  const d = FS({ status: 'draft' }); d.checks.result = { applicable: false, ok: false, f270: 900000, mc11: 0, openMonths: ['2027-01'] };
  assert.deepEqual(formsSummary(d), { text: '2027-01 — qoralama: balans mos (400 = 780), yopilmagan oylar: 2027-01', tone: 'warn' });
  const e = FS({ status: 'error' });
  e.checks.balance = { ok: false, aktiv: 5700100, passiv: 5700000, diff: 100, diffStart: 100 };
  e.checks.tech0000 = { ok: false, end: -100 };
  e.checks.unmapped = [{ account: '9910', amount: -10 }];
  e.checks.result = { applicable: true, ok: false, f270: 850000, mc11: 900000 };
  assert.deepEqual(formsProblems(e), ['Balans teng emas: aktiv 5 700 100, passiv 5 700 000 (farq 100; yil boshida 100)',
    '0000 texnik hisobida qoldiq: −100 — boshlang‘ich qoldiq yozuvini tekshiring', '9910 hisobi shakl satriga tushmaydi (−10)',
    'Sof foyda (270) 850 000 ≠ oy yopish natijasi MC-11 900 000 — oy yopishni qayta bajaring']);
  assert.equal(formsSummary(e).tone, 'bad');
  assert.match(formsSummary(e).text, /^2027-01 — xato: Balans teng emas/);
  assert.deepEqual(formsSummary({ notStarted: true, glStart: '2027-01-01' }), { text: 'Bosh kitob 01.01.2027 dan boshlanadi — hisobot hali yo‘q', tone: 'muted' });
  assert.equal(formsSummary(null).text, '');
});
test('formsSheets: ikki varaq, sarlavha qatori, o‘tgan yil bo‘sh, fayl nomi', () => {
  const [a, b] = formsSheets(FS({ prevFrom: '2026-01-01', prevTo: '2026-01-31' }), { org: 'Sinov' });
  assert.equal(a.name, '1-shakl Balans');
  assert.equal(b.name, '2-shakl Moliyaviy natijalar');
  assert.ok(b.name.length <= 31);
  assert.deepEqual(a.rows[1], ['1-shakl. Buxgalteriya balansi (qoralama)']);
  assert.deepEqual(a.rows[5], ['Ko‘rsatkich', 'Satr kodi', 'Hisobot davri boshiga', 'Hisobot davri oxiriga']);
  assert.deepEqual(a.rows[6], ['AKTIV', '', '', '']);
  assert.deepEqual(a.rows[8], ['Balans aktivi bo‘yicha jami', '400', 4000000, 5400000]);
  assert.match(a.rows.at(-1)[0], /^Qoralama/);
  assert.deepEqual(b.rows[2], ['Davr: 01.01.2027 — 31.01.2027 · o‘tgan yil: 01.01.2026 — 31.01.2026']);
  assert.deepEqual(b.rows[6], ['Sof tushum', '010', '', 1400000]);
  assert.deepEqual(b.rows[7], ['Sof foyda (zarar)', '270', 900000, -50000]);
  assert.equal(formsFileName(FS()), 'bosh-kitob-hisobot-shakllari-2027-01.xlsx');
});

const CF = (over = {}) => ({ period: '2027-01', from: '2027-01-01', to: '2027-01-31', yearStart: '2027-01-01', glStart: '2027-01-01', prevFrom: null, prevTo: null,
  status: 'ok',
  checks: { cash: { ok: true, f230: 1100000, f220: 1665000, f221: 40000, f240: 2805000, ledgerEnd: 2805000, diff: 0 }, unmapped: [],
            internal: { net: 0, entries: [] }, openMonths: [] },
  form4: [{ code: 'O', name: 'Operatsion faoliyat', kind: 'head' }, { code: '010', name: 'Sotishdan tushgan pul', kind: 'item', value: 1750000, prev: null },
          { code: '240', name: 'Davr oxiridagi pul', kind: 'total', value: 2805000, prev: null }],
  byArticle: [{ code: '010', articleId: 'IN-01', name: 'Ta’lim xizmati', cfLine: 'O·010', amount: 1500000, count: 1 },
              { code: 'ichki', articleId: 'OP-02', name: 'Bankka topshirish', cfLine: 'ichki', amount: 0, count: 2 }], ...over });
test('cfProblems / cfSummary: ok, qoralama, xato, boshlanmagan', () => {
  assert.deepEqual(cfProblems(CF()), []);
  assert.deepEqual(cfSummary(CF()), { text: '2027-01 — pul oqimi mos: 230 + 220 + 221 = 240 (2 805 000)', tone: 'ok' });
  const d = CF({ status: 'draft' }); d.checks.openMonths = ['2027-01'];
  assert.deepEqual(cfSummary(d), { text: '2027-01 — qoralama: 230 + 220 + 221 = 240 (2 805 000), yopilmagan oylar: 2027-01', tone: 'warn' });
  const e = CF({ status: 'error' });
  e.checks.cash = { ok: false, f240: 2805000, ledgerEnd: 2793000, diff: 12000 };
  e.checks.unmapped = [{ articleId: 'EX-44', name: 'Eskirish', cfLine: '', amount: -5000, count: 1 }, { articleId: null, amount: -14000, count: 2 }];
  e.checks.internal = { net: 7000, entries: [{ no: 19, year: 2027, day: '2027-01-17', net: 7000 }] };
  assert.deepEqual(cfProblems(e), ['230 + 220 + 221 = 2 805 000, bosh kitobda pul 2 793 000 (farq 12 000)',
    '«EX-44» Eskirish statiyasida pul oqimi satri yo‘q (−5 000, 1 qator)', 'Statiyasiz pul qatori (−14 000, 2 qator)',
    'Ichki o‘tkazma № 19/2027 (17.01.2027) sof nol emas: 7 000']);
  assert.equal(cfSummary(e).tone, 'bad');
  assert.match(cfSummary(e).text, /^2027-01 — xato: 230 \+ 220 \+ 221/);
  assert.deepEqual(cfSummary({ notStarted: true, glStart: '2027-01-01' }), { text: 'Bosh kitob 01.01.2027 dan boshlanadi — hisobot hali yo‘q', tone: 'muted' });
  assert.equal(cfSummary(null).text, '');
});
test('cfSheets: 4-shakl va statiyalar varag‘i, xaritasiz qatorlar oxirida, fayl nomi', () => {
  const e = CF({ prevFrom: '2026-01-01', prevTo: '2026-01-31' }); e.checks.unmapped = [{ articleId: 'EX-44', name: 'Eskirish', cfLine: '', amount: -5000, count: 1 }];
  const [a, b] = cfSheets(e, { org: 'Sinov' });
  assert.equal(a.name, '4-shakl Pul oqimi');
  assert.ok(b.name.length <= 31);
  assert.deepEqual(a.rows[1], ['4-shakl. Pul oqimlari to‘g‘risida hisobot (qoralama)']);
  assert.deepEqual(a.rows[2], ['Davr: 01.01.2027 — 31.01.2027 · o‘tgan yil: 01.01.2026 — 31.01.2026']);
  assert.deepEqual(a.rows[6], ['Operatsion faoliyat', '', '', '']);
  assert.deepEqual(a.rows[7], ['Sotishdan tushgan pul', '010', '', 1750000]);
  assert.match(a.rows.at(-1)[0], /^Qoralama/);
  assert.deepEqual(b.rows[4], ['Satr', 'Statiya', 'Nomi', 'CF belgisi', 'Summa', 'Qatorlar']);
  assert.deepEqual(b.rows[5], ['010', 'IN-01', 'Ta’lim xizmati', 'O·010', 1500000, 1]);
  assert.deepEqual(b.rows[6], ['ichki', 'OP-02', 'Bankka topshirish', 'ichki', 0, 2]);
  assert.deepEqual(b.rows[7], ['—', 'EX-44', 'Eskirish', '', -5000, 1]);
  assert.equal(cfFileName(CF()), 'bosh-kitob-pul-oqimi-2027-01.xlsx');
});

const AC = () => ({ period: '2027-02', from: '2027-01-01', to: '2027-02-28', months: ['2027-01', '2027-02'], status: 'ok',
  rows: [{ section: 'inc', articleId: 'IN-01', name: 'O‘qish to‘lovi', lines: ['010'], months: { '2027-01': 1500000, '2027-02': 0 }, total: 1500000 },
    { section: 'exp', articleId: 'EX-01', name: 'Oziq-ovqat', lines: ['020'], months: { '2027-01': 300000, '2027-02': 0 }, total: 300000 }],
  totals: { inc: { months: { '2027-01': 1500000, '2027-02': 0 }, total: 1500000 }, exp: { months: { '2027-01': 300000, '2027-02': 0 }, total: 300000 },
    result: { months: { '2027-01': 1200000, '2027-02': 0 }, total: 1200000 } },
  f270: { months: { '2027-01': 1200000, '2027-02': 0 }, total: 1200000 },
  checks: { ok: true, matrix: 1200000, f270: 1200000, diff: 0, monthDiffs: [], noArticle: 0, openMonths: [] } });

test('accrualProblems / accrualSummary: ok, qoralama, xato, boshlanmagan', () => {
  assert.equal(monLabel('2027-02'), 'fev 2027');
  assert.deepEqual(accrualProblems(AC()), []);
  assert.deepEqual(accrualSummary(AC()), { text: '2027-02 — natija = 2-shakl 270 (1 200 000)', tone: 'ok' });
  const d = { ...AC(), status: 'draft', checks: { ...AC().checks, openMonths: ['2027-02'] } };
  assert.equal(accrualSummary(d).tone, 'warn');
  assert.match(accrualSummary(d).text, /yopilmagan oylar: 2027-02$/);
  const e = { ...AC(), status: 'error', checks: { ...AC().checks, ok: false, matrix: 1200000, f270: 1150000, diff: 50000,
    monthDiffs: [{ month: '2027-01', matrix: 1200000, f270: 1150000, diff: 50000 }] } };
  assert.equal(accrualProblems(e).length, 2);
  assert.equal(accrualSummary(e).tone, 'bad');
  assert.match(accrualProblems(e)[1], /^yan 2027: matritsa 1 200 000/);
  assert.equal(accrualSummary({ notStarted: true, glStart: '2027-01-01' }).tone, 'muted');
});

test('accrualSheet / accrualFileName: ustunlar oylar, jami va 270 qatorlari', () => {
  const sh = accrualSheet(AC(), { org: 'Sinov' });
  assert.equal(sh.name, 'Hisoblash matritsasi');
  assert.deepEqual(sh.rows[5], ['Bo‘lim', 'Statiya', 'Nomi', '2-shakl satri', 'yan 2027', 'fev 2027', 'Jami']);
  assert.deepEqual(sh.rows[6], ['Daromad', 'IN-01', 'O‘qish to‘lovi', '010', 1500000, 0, 1500000]);
  const res = sh.rows.find(r => r[0] === 'Natija (daromad − xarajat)'), f = sh.rows.find(r => r[0] === '2-shakl 270');
  assert.deepEqual(res.slice(4), [1200000, 0, 1200000]);
  assert.deepEqual(f.slice(4), res.slice(4));
  assert.equal(sh.cols.length, 7);
  assert.equal(accrualFileName(AC()), 'bosh-kitob-hisoblash-matritsasi-2027-02.xlsx');
});

const CT = () => ({ period: '2027-02', from: '2027-02-01', to: '2027-02-28', status: 'open', errors: 0, warns: 2, level: 'warn', masked: true, names: null, items: [
  { code: 'tb', group: 'integrity', level: 'ok', n: 0, month: 0, total: 0 },
  { code: 'nine', group: 'integrity', level: 'info', n: 1, rows: [{ account: '9030', balance: -1500000 }] },
  { code: 'abnormal', group: 'balances', level: 'warn', n: 1, rows: [{ account: '6410', kind: 'P', balance: 30000 }] },
  { code: 'adv4230', group: 'balances', level: 'warn', n: 1, sum: 60000, rows: [{ key: 'staff:s1', balance: 60000, lastDay: '2027-01-02', days: 57 }] },
  { code: 'late', group: 'review', level: 'ok', n: 0, sum: 0, rows: [], after: '2027-03-05' },
  { code: 'manual', group: 'review', level: 'info', n: 2, sum: 130000, rows: [{ no: 3, day: '2027-02-05', amount: 100000, basis: 'Sinov', by: 'Sinov Buxgalter' }, { no: 4, day: '2027-02-06', amount: 30000, basis: 'Sinov 2', by: 'Sinov Buxgalter' }] },
  { code: 'big', group: 'review', level: 'info', n: 2, rows: [{ no: 3, day: '2027-02-05', amount: 100000, basis: 'Sinov', kind: 'manual' }, { no: 4, day: '2027-02-06', amount: 30000, basis: 'Sinov 2', kind: 'manual' }] }] });

test('ctlTitle / ctlDetail: band nomi va qisqa izohi; ism faqat names bo‘lsa (FD-28)', () => {
  const S = CT(), it = c => S.items.find(i => i.code === c);
  assert.equal(ctlTitle('tb'), 'Aylanma: Dt = Kt (oy va boshidan)');
  assert.equal(ctlTitle('xyz'), 'xyz');
  assert.equal(ctlDetail(it('tb')), 'teng');
  assert.equal(ctlDetail({ code: 'tb', n: 2, month: 10, total: 10 }), 'oy farqi 10, boshidan 10');
  assert.equal(ctlDetail(it('nine')), '9030: −1 500 000 — oy hali yopilmagan');
  assert.equal(ctlDetail(it('abnormal')), '6410: 30 000');
  assert.equal(ctlDetail(it('adv4230')), '1 ta, 60 000: staff:s1 — 60 000 (57 kun)');
  assert.equal(ctlDetail(it('adv4230'), { E: { 'staff:s1': 'Sinov Hisobdor' } }), '1 ta, 60 000: Sinov Hisobdor — 60 000 (57 kun)');
  assert.equal(ctlDetail(it('manual')), '2 ta, 130 000');
  assert.equal(ctlDetail(it('late')), 'yo‘q');
  assert.match(ctlDetail({ code: 'mrev', n: 1, sum: 700000 }), /^1 ta, 700 000 — «To‘lovlar» bo‘limida qo‘lda tuzating/); assert.equal(ctlDetail({ code: 'mrev', n: 0 }), 'yo‘q');
  assert.notEqual(ctlTitle('mrev'), 'mrev');
  assert.ok(controlSheet({ ...S, items: [{ code: 'mrev', group: 'review', level: 'warn', n: 1, sum: 5, rows: [{ id: 'p1', day: '2027-01-10', amount: 5 }] }] }).rows.some(r => r[0] === 'p1' && r[1] === '10.01.2027' && r[2] === 5));
  assert.equal(ctlDetail({ code: 'forms', n: 1, diff: 100, tech0000: 0, unmapped: [] }), 'aktiv − passiv 100');
});

test('controlSummary: xato — oy qulflanmaydi; ogohlantirish — to‘sqinlik qilmaydi; toza; boshlanmagan', () => {
  assert.equal(controlSummary(CT()).tone, 'warn');
  assert.match(controlSummary(CT()).text, /^2027-02 — xato yo‘q, 2 ta ogohlantirish/);
  assert.equal(controlSummary({ ...CT(), errors: 1 }).tone, 'bad');
  assert.match(controlSummary({ ...CT(), errors: 1 }).text, /oy qulflanmaydi$/);
  assert.equal(controlSummary({ ...CT(), warns: 0 }).tone, 'ok');
  assert.equal(controlSummary({ notStarted: true, glStart: '2027-01-01' }).tone, 'muted');
});

test('controlSheet / controlFileName: bandlar jadvali, tafsilot bo‘limlari, «-ismsiz»', () => {
  const sh = controlSheet(CT(), { org: 'Sinov' });
  assert.equal(sh.name, 'Nazorat');
  assert.deepEqual(sh.rows[5], ['Guruh', 'Tekshiruv', 'Daraja', 'Soni', 'Izoh']);
  assert.deepEqual(sh.rows[6], ['Butunlik (xato bo‘lsa oy qulflanmaydi)', 'Aylanma: Dt = Kt (oy va boshidan)', 'ok', 0, 'teng']);
  const h = sh.rows.findIndex(r => r[0] === '4230 — harakatsiz hisobdor qoldiqlari');
  assert.deepEqual(sh.rows[h + 2], ['staff:s1', 60000, '02.01.2027', 57]);
  assert.ok(sh.rows.some(r => r[0] === 'Qo‘lda yozuvlar'));
  assert.ok(!sh.rows.some(r => r[0] === 'Kech kiritilgan yozuvlar'));
  const d = controlSheet({ ...CT(), masked: false, names: { E: { 'staff:s1': 'Sinov Hisobdor' } } });
  assert.equal(d.rows[d.rows.findIndex(r => r[0] === '4230 — harakatsiz hisobdor qoldiqlari') + 2][0], 'Sinov Hisobdor');
  assert.equal(controlFileName(CT()), 'bosh-kitob-nazorat-2027-02-ismsiz.xlsx');
  assert.equal(controlFileName({ ...CT(), masked: false }), 'bosh-kitob-nazorat-2027-02.xlsx');
});

// ---------- boshlang'ich qoldiq (F4.4) ----------
const OP = (x = {}) => ({ start: '2027-01-01', asOf: '2026-12-31', snapshots: [{ id: 's1', version: 1 }], opening: { id: 'gop_1', rev: 3, status: 'draft', note: '', problems: [{ level: 'warn', message: 'Sinov ogohlantirishi', amount: 5000 }],
  check: { ready: false, reasons: ['control_missing:6310'], debit: 1000, credit: 1000, accounts: [
    { account: '4010', name: 'Xaridorlar', system: 900, adjust: 100, accountant: 0, total: 1000, lines: 2, required: true, control: 1000, diff: 0, ok: true },
    { account: '6310', name: 'Avanslar', system: -700, adjust: 0, accountant: 0, total: -700, lines: 1, required: true, control: null, diff: null, ok: false },
    { account: '8330', name: 'Ustav', system: 0, adjust: 0, accountant: -300, total: -300, lines: 1, required: false, control: null, diff: null, ok: true }] },
  lines: [{ account: '4010', debit: 900, credit: 0, origin: 'system' }, { account: '4010', debit: 100, credit: 0, origin: 'adjust' }, { account: '6310', debit: 0, credit: 700, origin: 'system' },
    { account: '8330', debit: 0, credit: 300, origin: 'accountant', articleId: null, analytics: { F: 'cp1' }, note: 'Ustav' }] }, ...x });

test('openWhy: serverdagi har sabab kodi uchun oddiy matn bor', () => {
  const sql = readFileSync(new URL('../../migration/fin-gl-opening.sql', import.meta.url), 'utf8');
  const codes = [...new Set([...sql.matchAll(/v_reasons := v_reasons \|\| \(?'([a-z_]+):?'/g)].map(m => m[1]))];
  assert.ok(codes.length >= 11, codes.join());
  for (const c of codes) assert.notEqual(openWhy(c + ':4010', '2026-12-31'), c + ':4010', c);
  assert.equal(openWhy('control_diff:6310'), '6310: buxgalter raqami bilan farq bor');
  assert.equal(openWhy('constructor'), 'constructor');
});

test('openSummary: surat yo‘q / tuzilmagan / ish qoldi / tayyor / tasdiqlangan / bekor', () => {
  assert.match(openSummary(OP({ opening: null, snapshots: [] })).text, /surati hali olinmagan/);
  assert.match(openSummary(OP({ opening: null })).text, /hali tuzilmagan/);
  assert.match(openSummary(OP()).text, /1 ta ish qoldi/);
  const o = OP().opening;
  assert.equal(openSummary(OP({ opening: { ...o, check: { reasons: [] } } })).tone, 'ok');
  assert.match(openSummary(OP({ opening: { ...o, status: 'approved', approvedByName: 'Sinov', approvedAt: '2027-01-05T09:00' } })).text, /^Tasdiqlangan — Sinov, 05\.01\.2027$/);
  assert.match(openSummary(OP({ opening: { ...o, status: 'void', voidReason: 'xato' } })).text, /^Bekor qilingan — xato$/);
});

test('openForm → openPayload: tomonlar, bo‘sh nazorat yuborilmaydi, 0 yuboriladi, qatorlar aynan qaytadi', () => {
  const S = OP(), f = openForm(S);
  assert.equal(f.full, true);
  assert.deepEqual(f.ctl.map(c => [c.account, c.side, c.amount]), [['4010', 'D', '1 000'], ['6310', 'K', ''], ['8330', 'K', '']]);
  let r = openPayload(f, S);
  assert.deepEqual(r.p, { id: 'gop_1', rev: 3, note: '', controls: [{ account: '4010', debit: 1000, credit: 0 }], lines: [{ account: '8330', debit: 0, credit: 300, articleId: null, analytics: { F: 'cp1' }, note: 'Ustav' }] });
  f.ctl[1].amount = '700,50'; f.ctl[2].amount = '0'; f.lines.push({ side: 'D', account: '', amount: '' });
  r = openPayload(f, S);
  assert.deepEqual(r.p.controls.slice(1), [{ account: '6310', debit: 0, credit: 700.5 }, { account: '8330', debit: 0, credit: 0 }]);
  assert.equal(r.p.lines.length, 1, 'bo‘sh qator tashlanadi');
});

test('openPayload: xatolar tushunarli; dastur hisoblagan hisobvaraqqa izohsiz qator — yo‘q', () => {
  const S = OP(), bad = (m, re) => { const f = openForm(S); m(f); assert.match(openPayload(f, S).err || '', re); };
  bad(f => { f.ctl[0].amount = '12abc'; }, /^4010: nazorat raqami noto‘g‘ri/);
  bad(f => { f.lines[0].amount = '0'; }, /^1-qator \(8330\): summa/);
  bad(f => { f.lines[0].account = ''; }, /^1-qator: hisobvaraq/);
  bad(f => { f.lines[0].an = 'xato'; }, /^1-qator \(8330\): Tahlil/);
  bad(f => { f.lines.push({ side: 'K', account: '6310', amount: '10', note: '' }); }, /^2-qator: 6310 .*izoh/);
});

test('openForm: server hamma qatorni bermagan bo‘lsa — qatorlar yuborilmaydi (ko‘rinmagani o‘chib ketmasin)', () => {
  const S = OP(); S.opening.check.accounts[0].lines = 9000;
  const f = openForm(S); assert.equal(f.full, false);
  assert.equal('lines' in openPayload(f, S).p, false);
});

test('openSheet: jamlar, muammo va qolgan ishlar; fayl nomi', () => {
  const sh = openSheet(OP(), { org: 'Sinov maktabi' });
  assert.deepEqual(sh.rows.find(r => r[0] === '4010'), ['4010', 'Xaridorlar', 900, 100, 0, 1000, 1000, 0]);
  assert.deepEqual(sh.rows.find(r => r[0] === '6310').slice(5), [-700, '', '']);
  assert.ok(sh.rows.some(r => r[1] === 'Sinov ogohlantirishi' && r[2] === 5000) && sh.rows.some(r => /^6310: buxgalter dasturidagi/.test(r[0])));
  assert.equal(openFileName(OP()), 'bosh-kitob-boshlangich-qoldiq-2026-12-31.xlsx');
});
