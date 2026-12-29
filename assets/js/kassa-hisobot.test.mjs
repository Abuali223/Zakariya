// kassa-hisobot.test.mjs — kassir hisobotlari (moliya reliz 61; egasi, 2026-12-18: «Kassir kunlik oylik xisobotlarni tayorlay olsin. Kun
//   yopilganda öşa kungi xisobot tayyor bölsin. Barça işlarni avtomatlaştirib ber.»).
//   node --test assets/js/kassa-hisobot.test.mjs
//   1) fin-print.js RP-23 (monthReportHtml): faqat lotin, raqamlar formati, oy yakuni (oy boshi + kirim − chiqim = oy oxiri), kunlar jadvali va
//      jami qatori, statiya / operatsiya jamlari, belgilar (QORALAMA, SINOV), ogohlantirishlar, imzo; monthWarnings — har tur matni.
//   2) monthReportSheets (XLSX): ismsiz nusxa (FD-28 — kassir ustunlarisiz, izoh qatori) va ismli (Direktor), Excel'ga yozib o'qilganda
//      summa — son, sana — Excel sanasi; daySheets — kunlik hisobot Excel'i (ismsiz: shaxs turi va o'quvchi ID, asos va sababsiz).
//   3) fin-kassa.js: reliz 61 kaliti (reportsOn), oylik hisobotning sukut oyi (1–5 kunlari — o'tgan oy), oy tanlovi, fayl nomi,
//      «✅ Kun yopildi — hisobotlar tayyor» oynasi (closeDoneHtml); manbada — yopishdan keyingi oqim (reliz 61 — oyna, eski serverda —
//      avvalgi savollar), tugmalar va server chaqiruvi.
//   4) admin.html PM-PRINT bloki: «To‘lovlar» → «Hisobot» kartasini chop etish (pmReportHtml) — lotin, jamlar, xato qatori, ekranlash.
//   Ma'lumotlar to'qima (haqiqiy ism, summa yo'q).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import * as W from './fin-words.js';
import { monthReportHtml, monthReportSheets, monthWarnings, daySheets } from './fin-print.js';
import { REPORTS_VER, reportsOn, reportMonthDefault, reportMonths, reportFile, closeDoneHtml } from './fin-kassa.js';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const KAS = read('assets/js/fin-kassa.js'), ADM = read('admin.html');
const CYR = /[\u0400-\u04FF]/;
const text = h => h.replace(/<style[\s\S]*?<\/style>/g, ' ').replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
  .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/\s+/g, ' ').trim();
const X = createRequire(import.meta.url)('../../vendor/xlsx/xlsx.mini.min.js');
const roundtrip = sheets => { const wb = X.utils.book_new(); sheets.forEach(sh => { const ws = X.utils.aoa_to_sheet(sh.rows); ws['!cols'] = sh.cols; X.utils.book_append_sheet(wb, ws, sh.name); });
  const back = X.read(X.write(wb, { type: 'buffer', bookType: 'xlsx' }), { type: 'buffer' });
  return Object.fromEntries(back.SheetNames.map(n => [n, X.utils.sheet_to_json(back.Sheets[n], { header: 1, raw: true, defval: '' })])); };

// ---------------------------------------------------------------- to'qima: SQL sinovidagi oy (migration/test-kassa-month-report.sql) bilan bir xil raqamlar
const org = { nameUz: '«SINOV MAKTAB» MChJ', stir: '123456789', place: 'Toshkent sh.', printLang: 'uz-latn' };
const ctx = over => Object.assign({ org, signatories: [{ id: 's2', list: 2, fullName: 'Sinov B.B.', active: true }], printedBy: 'Sinov Kassir', printedAt: '2027-01-07T05:00:00Z' }, over || {});
const zOk = { applies: true, needed: true, recorded: true, missing: false, no: 'Z-0104', ok: true };
const REP = over => Object.assign({
  ok: true, month: '2027-01', from: '2027-01-01', to: '2027-01-31', nDays: 31, ended: false, hasOpen: true, masked: true,
  desk: { id: 'main', name: 'Asosiy kassa', isTest: false }, opening: 2000000, closing: 1948000, restartAdj: 0, balanced: true,
  totals: { in: 2153000, nIn: 6, out: 2205000, nOut: 4, voids: 1, firstKo1: 1, lastKo1: 6, firstKo2: 1, lastKo2: 5, transferIn: 1000000, transferOut: 1500000,
            days: 3, closedDays: 1, verifiedDays: 1, openDays: 1, shortage: 5000, surplus: 3000 },
  days: [
    { id: 'cd_main_2027-01-04', day: '2027-01-04', status: 'verified', opening: 2000000, in: 2000000, out: 1805000, closing: 2195000, counted: 2195000, diff: -5000, handoverDiff: 0,
      handoverDiffs: [], nIn: 3, nOut: 3, voids: 1, cashierName: 'Sinov Kassir', closedByName: 'Sinov Kassir', verifiedByName: 'Sinov Moliya', z: zOk },
    { id: 'cd_main_2027-01-05', day: '2027-01-05', status: 'closed', opening: 2195000, in: 53000, out: 400000, closing: 1848000, counted: 1848000, diff: 0, handoverDiff: 3000,
      handoverDiffs: [3000], nIn: 2, nOut: 1, voids: 0, cashierName: 'Sinov Kassir', closedByName: 'Sinov Kassir Ikki', z: { applies: true, needed: true, recorded: false } },
    { id: 'cd_main_2027-01-06', day: '2027-01-06', status: 'open', opening: 1848000, in: 100000, out: 0, closing: 1948000, counted: null, diff: null, handoverDiff: 0,
      handoverDiffs: [], nIn: 1, nOut: 0, voids: 0, cashierName: 'Sinov Kassir', z: { applies: true, needed: true, recorded: false } }],
  byArticle: [{ form: 'KO1', articleId: 'IN-01', nameUz: 'Ta’lim xizmati', transfer: false, count: 3, amount: 1100000 }, { form: 'KO1', articleId: 'OP-01', nameUz: 'Bankdan naqd pul', transfer: true, count: 1, amount: 1000000 },
              { form: 'KO1', articleId: 'IN-06', nameUz: 'Boshqa daromad', transfer: false, count: 2, amount: 53000 }, { form: 'KO2', articleId: 'OP-02', nameUz: 'Bankka topshirildi', transfer: true, count: 1, amount: 1500000 },
              { form: 'KO2', articleId: 'EX-32', nameUz: 'Xo‘jalik xarajati', transfer: false, count: 2, amount: 705000 }],
  byOp: [{ form: 'KO1', op: 'in_tuition', nameUz: 'O‘quv haqi (naqd)', count: 3, amount: 1100000 }, { form: 'KO1', op: 'in_bank', nameUz: 'Bankdan naqd', count: 1, amount: 1000000 },
         { form: 'KO1', op: 'in_other', nameUz: 'Boshqa kirim', count: 2, amount: 53000 }, { form: 'KO2', op: 'out_bank', nameUz: 'Bankka topshirish', count: 1, amount: 1500000 },
         { form: 'KO2', op: 'out_expense', nameUz: 'Xarajat', count: 3, amount: 705000 }],
  warnings: [{ code: 'unclosed', level: 'bad', n: 1, days: ['2027-01-06'] }, { code: 'shortage', level: 'bad', n: 1, items: [{ day: '2027-01-04', kind: 'close', amount: 5000 }], sum: 5000 },
             { code: 'surplus', level: 'warn', n: 1, items: [{ day: '2027-01-05', kind: 'handover', amount: 3000 }], sum: 3000 }, { code: 'handover', level: 'bad', n: 1, days: ['2027-01-06'] },
             { code: 'unverified', level: 'warn', n: 1, days: ['2027-01-05'] }, { code: 'z', level: 'warn', n: 1, days: ['2027-01-05'] }, { code: 'undecided', level: 'warn', n: 1, sum: 5000 }],
}, over || {});

// ---------------------------------------------------------------- 1) RP-23 chop etish shakli
test('RP-23: faqat lotin (kirill harfi yo‘q), sarlavha, shakl kodi, davr, tashkilot', () => {
  const h = monthReportHtml(REP(), ctx(), W), t = text(h);
  assert.ok(!CYR.test(h), h.slice(0, 300));
  assert.ok(h.startsWith('<!DOCTYPE html><html lang="uz">'));
  for (const s of ['KASSIRNING OYLIK HISOBOTI (RP-23)', '2027-yil yanvar · Asosiy kassa', '«SINOV MAKTAB» MChJ', 'STIR: 123456789 · Toshkent sh.']) assert.ok(t.includes(s), s + '\n' + t.slice(0, 400));
  assert.ok(h.includes('size:A4 landscape'), 'kunlar jadvali keng — albom varaq');
});
test('RP-23: oy yakuni — oy boshi + kirim − chiqim = oy oxiri, orderlar soni va raqamlari, kunlar, farqlar, ichki o‘tkazmalar (pul formati «=00»)', () => {
  const t = text(monthReportHtml(REP(), ctx(), W));
  for (const s of ['Oy boshiga qoldiq 2 000 000=00', 'Kirim (6 ta order) 2 153 000=00', 'Chiqim (4 ta order) 2 205 000=00', 'Oy oxiriga qoldiq 1 948 000=00',
    'Kassa kunlari 3 ta: tekshirilgan 1, yopilgan (tekshirilmagan) 1, ochiq 1', 'Sanash farqlari (kunni yopishda va smena topshirishda) kamomad 5 000=00; ortiqcha 3 000=00',
    'Bekor qilingan orderlar 1 ta', 'Order raqamlari kirim 1–6, chiqim 1–5', 'Ichki o‘tkazmalar (daromad ham, xarajat ham emas) bankdan olindi 1 000 000=00, bankka topshirildi 1 500 000=00'])
    assert.ok(t.includes(s), s + '\n' + t);
  assert.equal(2000000 + 2153000 - 2205000, 1948000, 'to‘qima mos (SQL sinovi bilan bir xil)');
  assert.ok(!t.includes('Qayta ishga tushirish farqi') && !t.includes('DIQQAT'), 'farq yo‘q va qoldiqlar mos — qatorlar yo‘q');
  const t2 = text(monthReportHtml(REP({ restartAdj: -2000, balanced: false }), ctx(), W));
  assert.ok(t2.includes('Qayta ishga tushirish farqi (texnik dalolatnoma «D-») −2 000=00') && t2.includes('DIQQAT: oy boshi + kirim − chiqim oy oxiriga teng emas'), t2);
});
test('RP-23, reliz 63: Z-hisobot tekshiruvi o‘chirilgan kun — «tekshirilmagan», «mos» emas', () => {
  const r = REP(); r.days[0].z = { applies: false, off: true, needed: false, recorded: true, no: 'Z-0104' }; r.days[1].z = { applies: false, off: true, needed: false, recorded: false };
  const t = text(monthReportHtml(r, ctx(), W));
  assert.ok(/3 \/ 3 \/ 1 tekshirilmagan Sinov Kassir/.test(t) && /2 \/ 1 \/ 0 tekshirilmagan Sinov Kassir/.test(t) && !t.includes('— mos'), t);
});

test('RP-23: kunlar jadvali — har kun qatori (holat, qoldiqlar, sanalgan, farq, smenadagi farq, orderlar, Z, kassir) va jami', () => {
  const t = text(monthReportHtml(REP(), ctx(), W));
  assert.ok(t.includes('Sana Holat Kun boshi Kirim Chiqim Kun oxiri Sanalgan Farq Orderlar K / Ch / bekor Z-hisobot Kassir'), t);
  assert.ok(t.includes('04.01.2027 tekshirilgan 2 000 000=00 2 000 000=00 1 805 000=00 2 195 000=00 2 195 000=00 −5 000=00 3 / 3 / 1 № Z-0104 — mos Sinov Kassir'), t);
  assert.ok(t.includes('05.01.2027 yopilgan 2 195 000=00 53 000=00 400 000=00 1 848 000=00 1 848 000=00 – smenada: +3 000=00 2 / 1 / 0 kiritilmagan Sinov Kassir'), t);
  assert.ok(t.includes('06.01.2027 ochiq 1 848 000=00 100 000=00 – 1 948 000=00 1 / 0 / 0 – Sinov Kassir'), 'ochiq kun — sanash va farqsiz, Z «–»\n' + t);
  assert.ok(t.includes('Jami 2 153 000=00 2 205 000=00 −2 000=00 6 / 4 / 1'), 'jami: kirim, chiqim, farqlar yig‘indisi (−5 000 + 3 000), orderlar\n' + t);
  const days = REP().days;
  assert.equal(days.reduce((s, d) => s + d.in, 0), 2153000); assert.equal(days.reduce((s, d) => s + d.out, 0), 2205000);
  assert.ok(text(monthReportHtml(REP({ days: [] }), ctx(), W)).includes('Bu oyda kassa kuni yo‘q.'));
});
test('RP-23: statiya va operatsiya bo‘yicha — ichki o‘tkazma belgisi, jami kirim / chiqim = oy jamlari', () => {
  const t = text(monthReportHtml(REP(), ctx(), W));
  assert.ok(t.includes('3. Statiya bo‘yicha Kod Statiya Hujjat Kirim Chiqim IN-01 Ta’lim xizmati 3 1 100 000=00 OP-01 Bankdan naqd pul (ichki o‘tkazma) 1 1 000 000=00'), t);
  assert.ok(t.includes('EX-32 Xo‘jalik xarajati 2 705 000=00 Jami 2 153 000=00 2 205 000=00'), t);
  assert.ok(t.includes('4. Operatsiya bo‘yicha Operatsiya Soni Kirim Chiqim O‘quv haqi (naqd) 3 1 100 000=00') && t.includes('Xarajat 3 705 000=00 Jami 10 2 153 000=00 2 205 000=00'), t);
  const t2 = text(monthReportHtml(REP({ byArticle: [{ form: 'KO2', articleId: null, nameUz: '', count: 1, amount: 5 }], byOp: [] }), ctx(), W));
  assert.ok(t2.includes('— (statiyasiz) 1') && !t2.includes('Operatsiya bo‘yicha'), 'statiyasiz qator; operatsiya bo‘limi bo‘sh bo‘lsa — yo‘q');
});
test('RP-23: belgilar — oy tugamagan / ochiq kun — QORALAMA, sinov kassasi — SINOV, yakuniy hisobotda — belgisiz', () => {
  const marks = h => (h.match(/<span class="mark">([^<]+)<\/span>/g) || []).map(x => x.replace(/<[^>]+>/g, ''));
  assert.deepEqual(marks(monthReportHtml(REP(), ctx(), W)), ['QORALAMA']);
  assert.deepEqual(marks(monthReportHtml(REP({ ended: true, hasOpen: true }), ctx(), W)), ['QORALAMA'], 'oy tugagan, lekin yopilmagan kun bor');
  assert.deepEqual(marks(monthReportHtml(REP({ ended: true, hasOpen: false, desk: { id: 'sinov', name: 'Sinov kassasi', isTest: true } }), ctx(), W)), ['SINOV']);
  assert.deepEqual(marks(monthReportHtml(REP({ ended: true, hasOpen: false }), ctx(), W)), []);
});
test('RP-23: ogohlantirishlar bo‘limi, manba izohi, imzolar (yagona kassir; bosh buxgalter — 2-ro‘yxatdan), pastki qator', () => {
  const h = monthReportHtml(REP(), ctx(), W), t = text(h);
  assert.ok(t.includes('5. Ogohlantirishlar • Yopilmagan kunlar: 06.01.2027 — pulni sanab, kunni yoping • Kamomad: 04.01.2027 — 5 000=00 (kunni yopishda); jami 5 000=00'), t);
  assert.ok(t.includes('• Ortiqcha: 05.01.2027 — 3 000=00 (smena topshirishda); jami 3 000=00 • Qabul qilinmagan smena topshirish: 06.01.2027'), t);
  assert.ok((h.match(/<p class="warn">/g) || []).length === 3, 'muhim (bad) ogohlantirishlar ajratilgan: yopilmagan, kamomad, smena');
  assert.ok(t.includes('Manba — kassa kunlari (KO-4 jamlari) va o‘tkazilgan kirim / chiqim orderlari (KO-3 bilan bir manba)'), t);
  assert.ok(t.includes('Kassir Sinov Kassir Tekshirdi: bosh buxgalter Sinov B.B.'), t);
  assert.ok(t.includes('Hisobot: main 2027-01 · chop etildi: 07.01.2027 10:00, Sinov Kassir'), t);
  const two = REP({ days: [REP().days[0], Object.assign({}, REP().days[1], { cashierName: 'Sinov Kassir Ikki' })] });
  assert.ok(text(monthReportHtml(two, ctx({ signatories: [] }), W)).includes('Kassir Tekshirdi: bosh buxgalter Hisobot:'), 'bir nechta kassir / imzochi yo‘q — qo‘lda yoziladi');
  assert.ok(text(monthReportHtml(REP({ warnings: [] }), ctx(), W)).includes('5. Ogohlantirishlar Ogohlantirish yo‘q.'));
});
test('monthWarnings: har tur matni (lotin), daraja, pul formati (fmt), noma’lum kod', () => {
  const all = [{ code: 'unclosed', level: 'bad', days: ['2027-01-06', '2027-01-07'] }, { code: 'shortage', level: 'bad', items: [{ day: '2027-01-04', kind: 'close', amount: 5000 }, { day: '2027-01-05', kind: 'handover', amount: 2000 }], sum: 7000 },
    { code: 'surplus', level: 'warn', items: [{ day: '2027-01-05', kind: 'handover', amount: 3000 }], sum: 3000 }, { code: 'handover', level: 'bad', days: ['2027-01-06'] },
    { code: 'unverified', level: 'warn', days: ['2027-01-05'] }, { code: 'z', level: 'warn', days: ['2027-01-05'] }, { code: 'pending', level: 'warn', days: ['2027-01-06'] },
    { code: 'undecided', level: 'warn', n: 2, sum: 7000 }, { code: 'unbalanced', level: 'bad', n: 1 }, { code: 'yangi_tur', level: 'xx', n: 4 }, null, {}];
  const ws = monthWarnings({ warnings: all });
  assert.deepEqual(ws.map(w => w.code + ':' + w.level), ['unclosed:bad', 'shortage:bad', 'surplus:warn', 'handover:bad', 'unverified:warn', 'z:warn', 'pending:warn', 'undecided:warn', 'unbalanced:bad', 'yangi_tur:warn']);
  assert.deepEqual(ws.map(w => w.text), [
    'Yopilmagan kunlar: 06.01.2027, 07.01.2027 — pulni sanab, kunni yoping',
    'Kamomad: 04.01.2027 — 5 000 so‘m (kunni yopishda); 05.01.2027 — 2 000 so‘m (smena topshirishda); jami 7 000 so‘m',
    'Ortiqcha: 05.01.2027 — 3 000 so‘m (smena topshirishda); jami 3 000 so‘m',
    'Qabul qilinmagan smena topshirish: 06.01.2027',
    'Tekshirilmagan kunlar: 05.01.2027',
    'Z-hisobot kiritilmagan yoki tizim bilan mos emas: 05.01.2027',
    'Hali bog‘lanmagan yozuvlar bilan yopilgan kunlar (qurilma navbati, «Q» blankalari): 06.01.2027',
    'Qarori kutilayotgan kamomad: 2 ta, 7 000 so‘m (Direktor qarori)',
    'Qoldiqlar mos emas: oy boshi + kirim − chiqim oy oxiriga teng emas — Direktorga xabar bering',
    'yangi_tur: 4']);
  assert.ok(ws.every(w => !CYR.test(w.text)));
  assert.equal(monthWarnings({ warnings: [all[7]] }, v => `[${v}]`)[0].text, 'Qarori kutilayotgan kamomad: 2 ta, [7000] (Direktor qarori)');
  const sm = monthWarnings({ warnings: [{ code: 'small', level: 'info', n: 1, step: 500, sum: -3, items: [{ day: '2027-01-04', kind: 'close', amount: -3 }] }] })[0];   // reliz 71
  assert.deepEqual([sm.level, sm.text], ['info', 'Mayda farq (500 so‘mdan kam, qo‘lda bo‘lmaydigan pul): 04.01.2027 — −3 so‘m (kunni yopishda)']);
  assert.deepEqual(monthWarnings(null), []); assert.deepEqual(monthWarnings({}), []);
});

// ---------------------------------------------------------------- 2) Excel
test('RP-23 XLSX ismsiz nusxa (FD-28): kassir ustunlarisiz, izoh qatori; summa — son, sana — Excel sanasi; jamlar; lotin', () => {
  const sh = monthReportSheets(REP(), ctx());
  assert.deepEqual(sh.map(s => s.name), ['RP-23 Oylik hisobot', 'Statiyalar']);
  const r = sh[0].rows;
  assert.equal(r[1][0], 'KASSIRNING OYLIK HISOBOTI (RP-23)');
  assert.equal(r[2][0], '2027-yil yanvar · Asosiy kassa · oraliq hisobot (QORALAMA)');
  assert.match(r[3][0], /^Ismsiz nusxa \(FD-28\): kassir ismlari chiqmaydi/);
  const H = r.find(x => x[0] === 'Sana');
  assert.ok(H && !H.includes('Kassir') && H.length === 13, JSON.stringify(H));
  assert.ok(!JSON.stringify(sh).includes('Sinov Kassir'), 'ismsiz nusxada kassir ismi yo‘q');
  assert.ok(!CYR.test(JSON.stringify(sh)));
  const back = roundtrip(sh), rows = back['RP-23 Oylik hisobot'];
  const find = k => rows.find(x => x[0] === k);
  assert.deepEqual([find('Oy boshiga qoldiq')[1], find('Kirim')[1], find('Chiqim')[1], find('Oy oxiriga qoldiq')[1]], [2000000, 2153000, 2205000, 1948000], 'son bo‘lib qoladi');
  const d1 = rows.find(x => x[0] === 46391);   // 04.01.2027 — Excel sanasi
  assert.ok(d1 && d1[1] === 'tekshirilgan' && d1[3] === 2000000 && d1[7] === -5000 && d1[12] === '№ Z-0104 — mos', JSON.stringify(d1));
  assert.equal(X.SSF.format('dd\\.mm\\.yyyy', 46391), '04.01.2027');
  const tot = find('Jami');
  assert.deepEqual([tot[3], tot[4], tot[7], tot[8], tot[9], tot[10], tot[11]], [2153000, 2205000, -5000, 3000, 6, 4, 1], 'jami: kirim, chiqim, farqlar alohida, orderlar');
  assert.ok(rows.some(x => /^Yopilmagan kunlar: 06\.01\.2027/.test(x[0])), 'ogohlantirishlar ham faylda');
  const st = back['Statiyalar'];
  assert.ok(st.some(x => x[1] === 'OP-01' && x[4] === 1000000 && x[6] === 'ha') && st.some(x => x[0] === 'Jami' && x[4] === 2153000 && x[5] === 2205000), JSON.stringify(st));
});
test('RP-23 XLSX ismli nusxa (Direktor — masked: false): kassir, yopgan, tekshirgan ustunlari; izoh qatori bo‘sh', () => {
  const sh = monthReportSheets(REP({ masked: false }), ctx());
  const r = sh[0].rows, H = r.find(x => x[0] === 'Sana');
  assert.deepEqual(r[3], []);
  assert.deepEqual(H.slice(-3), ['Kassir', 'Yopdi', 'Tekshirdi']);
  const d1 = r[r.indexOf(H) + 1];
  assert.deepEqual(d1.slice(-3), ['Sinov Kassir', 'Sinov Kassir', 'Sinov Moliya']);
  assert.equal(sh[0].cols.length, H.length);
});
const Lx = (debit, credit, amount, articleId, extra) => Object.assign({ debit, credit, amount, articleId, cash: true, analytics: {} }, extra || {});
const BOOK = {
  isTest: false, names: { u_kas: 'Sinov Kassir' },
  day: { id: 'cd_main_2027-01-04', day: '2027-01-04', status: 'closed', opening: 2000000, receipts: 600000, payouts: 305000, closing: 2295000, counted: 2290000, diff: -5000, handoverDiff: 3000 },
  docs: [
    { id: 'a1', form: 'KO1', op: 'in_tuition', status: 'posted', no: 1, businessDay: '2027-01-04', amount: 600000, partyType: 'student', partyId: 'T-1', partyName: 'Sinov Ota', postedAt: '2027-01-04T04:10:00Z',
      lines: [Lx('5010', '4010', 600000, 'IN-01', { analytics: { studentId: 'T-1', month: '2027-01' } })] },
    { id: 'a2', form: 'KO1', op: 'in_other', status: 'void', no: 2, businessDay: '2027-01-04', amount: 50000, partyType: 'other', partyName: 'Sinov Mehmon', basis: 'Tilxat 7', voidReason: 'Xato summa',
      postedAt: '2027-01-04T05:00:00Z', lines: [Lx('5010', '9390', 50000, 'IN-06')] },
    { id: 'a3', form: 'KO2', op: 'out_expense', status: 'posted', no: 1, businessDay: '2027-01-04', amount: 300000, partyType: 'counterparty', partyId: 'cp_1', partyName: 'Sinov Ta’minot MChJ',
      basis: 'Hisob-faktura № 5', postedAt: '2027-01-04T06:00:00Z', lines: [Lx('9420', '5010', 300000, 'EX-32')] },
    { id: 'a4', form: 'KO2', op: 'out_shortage', status: 'posted', no: 2, businessDay: '2027-01-04', amount: 5000, isSystem: true, partyName: 'Kassa kamomadi', postedAt: '2027-01-04T13:00:00Z',
      lines: [Lx('5910', '5010', 5000, 'OP-22')] }],
  byArticle: [{ form: 'KO1', articleId: 'IN-01', nameUz: 'Ta’lim xizmati', debit: '5010', credit: '4010', amount: 600000, transfer: false },
              { form: 'KO2', articleId: 'EX-32', nameUz: 'Xo‘jalik xarajati', debit: '9420', credit: '5010', amount: 300000, transfer: false },
              { form: 'KO2', articleId: 'OP-22', nameUz: 'Kamomad', debit: '5910', credit: '5010', amount: 5000, transfer: false }],
};
const RULES = [{ op: 'in_tuition', nameUz: 'O‘quv haqi (naqd)' }, { op: 'in_other', nameUz: 'Boshqa kirim' }, { op: 'out_expense', nameUz: 'Xarajat' }, { op: 'out_shortage', nameUz: 'Kassa kamomadi' }];
test('Kunlik hisobot Excel ismsiz (FD-28; Direktordan boshqa): shaxs turi va o‘quvchi ID, asos va bekor qilish sababi yo‘q; jamlar', () => {
  const sh = daySheets(BOOK, ctx({ rules: RULES }));
  assert.deepEqual(sh.map(s => s.name), ['Kun 04.01.2027', 'Statiyalar']);
  const r = sh[0].rows;
  assert.equal(r[1][0], 'KASSIRNING KUNLIK HISOBOTI — 04.01.2027 (RP-02)');
  assert.equal(r[2][0], 'kun yopilgan');
  assert.match(r[3][0], /^Ismsiz nusxa \(FD-28\)/);
  const H = r.find(x => x[0] === '№'), i = r.indexOf(H);
  assert.ok(!H.includes('Asos'));
  assert.deepEqual(r.slice(i + 1, i + 5).map(x => [x[2], x[3], x[4], x[5], x[8]]), [
    ['K-1', 'O‘quv haqi (naqd)', 'o‘quvchi T-1', 'IN-01', 'o‘tkazilgan'], ['K-2', 'Boshqa kirim', 'boshqa shaxs', 'IN-06', 'bekor qilingan (50 000 so‘m)'],
    ['Ch-1', 'Xarajat', 'kontragent', 'EX-32', 'o‘tkazilgan'], ['Ch-2', 'Kassa kamomadi', 'Kassa kamomadi', 'OP-22', 'o‘tkazilgan']]);
  const s = JSON.stringify(sh);
  for (const x of ['Sinov Ota', 'Sinov Mehmon', 'Tilxat 7', 'Xato summa', 'Hisob-faktura № 5']) assert.ok(!s.includes(x), x);
  assert.equal(r[i + 1][1], '09:10', 'vaqt — Toshkent');
  const back = roundtrip(sh), rows = back['Kun 04.01.2027'];
  const v = k => (rows.find(x => x[0] === k) || [])[1];
  assert.deepEqual([v('Kun boshiga qoldiq'), v('Kirim'), v('Chiqim'), v('Kun oxiriga qoldiq'), v('Sanab chiqilgan naqd pul'), v('Farq (kunni yopishda)'), v('Farq (smena topshirishda)')],
    [2000000, 600000, 305000, 2295000, 2290000, -5000, 3000]);
  assert.equal(2000000 + 600000 - 305000, 2295000);
  const tot = rows.find(x => x[5] === 'Jami');
  assert.deepEqual([tot[6], tot[7]], [600000, 305000], 'bekor qilingan order jamiga kirmaydi');
  const st = back['Statiyalar'];
  assert.ok(st.some(x => x[0] === 'Jami' && x[3] === 600000 && x[4] === 305000), JSON.stringify(st));
  assert.ok(!CYR.test(s));
});
test('Kunlik hisobot Excel ismli (Direktor): ismlar, asos, bekor qilish sababi; ochiq kun — sanash qatorlarisiz, joriy qoldiq', () => {
  const sh = daySheets(BOOK, ctx({ rules: RULES, named: true }));
  const r = sh[0].rows, H = r.find(x => x[0] === '№'), i = r.indexOf(H);
  assert.deepEqual(r[3], []);
  assert.equal(H[9], 'Asos');
  assert.deepEqual(r.slice(i + 1, i + 4).map(x => [x[4], x[8], x[9]]), [['Sinov Ota (o‘quvchi: T-1)', 'o‘tkazilgan', 'O‘quv to‘lovi: 01.2027'],
    ['Sinov Mehmon', 'bekor qilingan: Xato summa (50 000 so‘m)', 'Tilxat 7'], ['Sinov Ta’minot MChJ', 'o‘tkazilgan', 'Hisob-faktura № 5']]);
  const open = Object.assign({}, BOOK, { isTest: true, day: { day: '2027-01-06', status: 'open', opening: 1000, receiptsLive: 500, payoutsLive: 200, balance: 1300 }, docs: [], byArticle: [] });
  const o = daySheets(open, ctx({ rules: RULES })), or = o[0].rows;
  assert.equal(or[2][0], 'kun ochiq · SINOV');
  assert.ok(!or.some(x => x[0] === 'Sanab chiqilgan naqd pul'));
  assert.deepEqual(or.find(x => x[0] === 'Kun oxiriga qoldiq')[1], { t: 'n', v: 1300, z: '#,##0.00' });
  assert.ok(or.some(x => x[0] === 'Hujjat yo‘q'));
});

// ---------------------------------------------------------------- 3) fin-kassa.js: reliz kaliti, oy, oyna
test('reportsOn: server 61-relizdan — kassir hisobotlari (yopish oynasi, oylik hisobot); eski serverda — yo‘q', () => {
  assert.equal(REPORTS_VER, 61);
  assert.deepEqual([reportsOn({ version: 59 }), reportsOn({ version: 60 }), reportsOn({ version: 61 }), reportsOn({ version: '61' }), reportsOn({ version: 70 }), reportsOn({}), reportsOn(null)],
    [false, false, true, true, true, false, false]);
});
test('reportMonthDefault: oyning 1–5 kunlari — o‘tgan oy (oy yakuni), 6-kundan — joriy oy; yanvarda — o‘tgan yil dekabri', () => {
  assert.deepEqual(['2027-03-01', '2027-03-05', '2027-03-06', '2027-03-31', '2027-01-03', '2027-01-06', '2027-12-05'].map(reportMonthDefault),
    ['2027-02', '2027-02', '2027-03', '2027-03', '2026-12', '2027-01', '2027-11']);
  assert.equal(reportMonthDefault(''), ''); assert.equal(reportMonthDefault('xx'), ''); assert.equal(reportMonthDefault(null), '');
});
test('reportMonths: joriy oydan orqaga (yil chegarasi), sukut — 24 ta; reportFile: ismsiz — «-ismsiz»', () => {
  assert.deepEqual(reportMonths('2027-02-10', 4), ['2027-02', '2027-01', '2026-12', '2026-11']);
  assert.equal(reportMonths('2027-02-10').length, 24);
  assert.deepEqual(reportMonths('', 3), []);
  // sukut oyi ro'yxatda bor (oyning 1–5 kunida o'tgan oy ham)
  assert.ok(reportMonths('2027-01-03', 24).includes(reportMonthDefault('2027-01-03')));
  assert.equal(reportFile('kun', 'main', '2027-01-04', false), 'Kassa-kuni_main_2027-01-04-ismsiz.xlsx');
  assert.equal(reportFile('kun', 'main', '2027-01-04', true), 'Kassa-kuni_main_2027-01-04.xlsx');
  assert.equal(reportFile('oy', 'main', '2027-01', false), 'Kassa-oylik_main_2027-01-ismsiz.xlsx');
  assert.equal(reportFile('oy', '', '2027-01', true), 'Kassa-oylik_kassa_2027-01.xlsx');
});
const R_CLOSE = { ok: true, dup: false, diff: -5000, day: { id: 'cd_main_2027-01-04', day: '2027-01-04', status: 'closed', opening: 2000000, receipts: 2000000, payouts: 1805000, closing: 2195000,
  counted: 2190000, diff: -5000, z: { applies: true, needed: true, recorded: true, ok: true, no: 'Z-1' }, pendingOpen: null } };
test('closeDoneHtml: «✅ Kun yopildi — hisobotlar tayyor (DD.MM.YYYY)», kun yakuni (server farqi), KO-4 / RP-02 / Excel tugmalari, Telegram qatori', () => {
  const h = closeDoneHtml('2027-01-04', R_CLOSE, { inv: false, isTest: false, named: false }), t = text(h);
  assert.ok(h.includes('<h3>✅ Kun yopildi — hisobotlar tayyor (04.01.2027)</h3>'), h.slice(0, 200));
  for (const id of ['m-x', 'kcd-sum', 'kcd-ko4', 'kcd-rp02', 'kcd-xlsx', 'kcd-tg', 'kcd-close']) assert.ok(h.includes(`id="${id}"`), id);
  assert.ok(!h.includes('id="kcd-inv"'), 'inventarizatsiya bo‘lmagan kunda INV-16 tugmasi yo‘q');
  assert.ok(/class="btn gold" id="kcd-ko4"/.test(h), 'asosiy amal — KO-4 (2 nusxada imzolanadi)');
  for (const s of ['Kun boshi 2 000 000 so‘m · kirim 2 000 000 so‘m · chiqim 1 805 000 so‘m · kun oxiri 2 195 000 so‘m · sanalgan 2 190 000 so‘m · KAMOMAD 5 000 so‘m · Z-hisobot: mos',
    '🖨 Kassa kitobi varag‘i (KO-4)', '🖨 Kunlik hisobot (RP-02)', '⬇ Excel (kun)', 'ismsiz nusxa (FD-28: ismli nusxa — Direktorda)',
    '📨 Direktorga kun yakuni (kirim, chiqim, qoldiq, farq, kassir) Telegram orqali avtomatik yuboriladi — 15 daqiqa ichida, Telegram ulangan bo‘lsa.']) assert.ok(t.includes(s), s + '\n' + t);
  assert.ok(!/undefined|null|NaN/.test(t), t);
});
test('closeDoneHtml: INV-16 tugmasi, sinov kassasi (Telegram xabari yo‘q), Direktor — ismli Excel, hali o‘tkazilmagan yozuvlar, farq yo‘q', () => {
  const r = Object.assign({}, R_CLOSE, { diff: 0, day: Object.assign({}, R_CLOSE.day, { counted: 2195000, diff: 0, z: { applies: false }, pendingOpen: { n: 2, sum: 30000, paperCount: 0 } }) });
  const h = closeDoneHtml('2027-01-31', r, { inv: true, isTest: true, named: true }), t = text(h);
  assert.ok(h.includes('id="kcd-inv"') && t.includes('🖨 Inventarizatsiya dalolatnomasi (INV-16)'));
  assert.ok(t.includes('Sinov kassasi — Direktorga Telegram xabari yuborilmaydi; hisobotlarda «SINOV» belgisi.') && !t.includes('📨'));
  assert.ok(t.includes('ismli nusxa (Direktor)') && t.includes('farq yo‘q') && !t.includes('Z-hisobot:'));
  assert.ok(t.includes('Hali o‘tkazilmagan: qurilma navbatidagi 2 ta yozuvning (30 000 so‘m) kirim orderi hali kelmagan'), t);
  assert.ok(h.includes('<h3>✅ Kun yopildi — hisobotlar tayyor (31.01.2027)</h3>'));
  const e = text(closeDoneHtml('2027-01-04', null, null));
  assert.ok(e.includes('Kun yopildi — hisobotlar tayyor (04.01.2027)') && e.includes('farq yo‘q') && !/undefined|NaN/.test(e), 'bo‘sh javobda ham buzilmaydi');
});
test('fin-kassa.js manbasi: kun yopilgach reliz 61 — hisobotlar oynasi, eski serverda — avvalgi INV-16 / KO-4 savollari; tugmalar va chaqiruvlar', () => {
  const cb = KAS.slice(KAS.indexOf("await act('kassa_day_close'"), KAS.indexOf('staleReopen(openCloseForm));'));
  assert.ok(cb.length > 0 && cb.length < 900, 'yopish chaqiruvi topildi');
  assert.match(cb, /if \(reportsOn\(ST\.ov && ST\.ov\.state\)\) \{ openCloseDone\(od\.day, r, iv\.on\); return; \}/);
  assert.ok(cb.indexOf('openCloseDone') < cb.indexOf("confirm('Kassa kitobi varag‘i (KO-4) chop etilsinmi?')") && cb.includes("confirm('Inventarizatsiya dalolatnomasi (INV-16) chop etilsinmi?')"),
    'eski server uchun savollar saqlangan (oynadan keyin, return bilan ajratilgan)');
  assert.match(KAS, /function openCloseDone\(day, r, invOn\) \{[\s\S]{0,700}\$\('#kcd-ko4'\)\.onclick = \(\) => printBook\(day\);[\s\S]{0,200}\$\('#kcd-rp02'\)\.onclick = \(\) => printReport\(day\);/);
  assert.match(KAS, /d\.invKind === 'monthly' \|\| d\.invKind === 'yearly'/, 'INV-16 — yopishda belgilangan yoki kun javobidagi oylik / yillik inventarizatsiya');
  // tugmalar: «📄 Kunlik hisobot» — reliz kalitisiz (kassa_day_book bor), «📅 Oylik hisobot» — faqat reliz 61+; kassir, 2-ro'yxat, Direktor
  assert.match(KAS, /if \(started && \(m\.director \|\| m\.list2 \|\| m\.operator\)\) acts\.push\(`<button class="btn ghost2" id="ks-dayrep"/);
  assert.match(KAS, /if \(started && \(m\.director \|\| m\.list2 \|\| m\.operator\) && reportsOn\(s\)\) acts\.push\(`<button class="btn ghost2" id="ks-monrep"/);
  assert.ok(KAS.includes("on('#ks-dayrep', () => openDayReport());") && KAS.includes("on('#ks-monrep', () => openMonthReport());"));
  assert.ok(KAS.includes("call('kassa_month_report', { p_desk: ST.desk, p_month: month })") && KAS.includes("call('kassa_day_book', { p_desk: ST.desk, p_day: day })"));
  assert.ok(KAS.includes('pm.monthReportHtml(R, printCtx({}, R.desk && R.desk.isTest, null), wm)') && KAS.includes('pm.monthReportSheets(R, printCtx({}, false, null))'));
  assert.ok(KAS.includes("reportFile('oy', (R.desk && R.desk.id) || ST.desk, R.month, named)") && KAS.includes('named = R.masked === false'), 'oylik Excel: ismli — faqat server ruxsat bersa');
  assert.match(KAS, /async function dayXlsx\(day, bookOrNull, fmt\) \{[\s\S]{0,700}const named = !!me\(\)\.director;[\s\S]{0,300}reportFile\('kun', ST\.desk, String\(book\.day\.day \|\| day\), named\)/, 'kun Excel’i / PDF’i: ismli — faqat Direktor (FD-28)');
  // sahifa kutadigan reliz = bazaga qo'yiladigan reliz (raqam qo'lda takrorlanmaydi — har relizda bu sinov eskirib qolardi)
  const ver = (re, t) => Number((re.exec(t) || [])[1]), pageVer = ver(/const SERVER_VER = (\d+);/, KAS);
  const dbVer = ver(/function app\.kassa_version\(\)[\s\S]{0,200}?select (\d+)/, read('migration/fin-version.sql'));
  assert.ok(pageVer >= 71 && pageVer === dbVer, `sahifa kutgan reliz (${pageVer}) = migration/fin-version.sql dagi reliz (${dbVer})`);
});

// ---------------------------------------------------------------- 4) admin.html: «To‘lovlar» → «Hisobot» kartasini chop etish
const PMB = (() => { const a = ADM.indexOf('// PM-PRINT:BEGIN'), b = ADM.indexOf('// PM-PRINT:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const pmReportHtml = (() => { const c = vm.createContext({}); vm.runInContext(PMB + '\n;this.__f = pmReportHtml;', c); return c.__f; })();
const PMR = over => Object.assign({ month: '2027-01', filter: '', period: 'shu oy', err: '',
  rows: [{ label: 'Click', n: 3, sum: 750000, rn: 0, rs: 0 }, { label: 'Naqd', n: 5, sum: 2000000, rn: 0, rs: 0 }, { label: 'Uzum', n: 2, sum: 150000, rn: 1, rs: -150000 }],
  total: 2900000, count: 10, revCount: 1, revSum: -150000, refund: 120000, refundCredit: 20000, debtLabel: 'Qarzdorlik', debtNote: '2027-01 fakturalari', debtCount: 4, debt: 3500000,
  invCount: 40, invLabel: 'hisob-faktura', collected: 2700000, orphColl: 0, orphDebt: 0, at: '20.01.2027', who: 'Moliya menejeri' }, over || {});
test('PM-PRINT: blok bitta, «🖨 Chop etish» tugmasi «Hisobot» kartasida va printHTML ga ulangan', () => {
  assert.ok(PMB.length > 0 && typeof pmReportHtml === 'function');
  assert.equal((ADM.match(/PM-PRINT:BEGIN/g) || []).length, 1);
  assert.match(ADM, /<h3>Hisobot · \$\{esc\(month\)\}\$\{esc\(filterLbl\)\}<\/h3><span class="cls-count">[^\n]*<\/span><button class="btn sm ghost2" id="pm-rep-print"[^>]*>🖨 Chop etish<\/button><\/div>/);
  assert.ok(ADM.includes("{ const pb=$('#pm-rep-print'); if(pb) pb.addEventListener('click',()=>printHTML(pmReportHtml(pmRep, fmtSom))); }"));
  assert.match(ADM, /who:fd28Named\(\)\?\(\(auth\.currentUser&&auth\.currentUser\.displayName\)\|\|''\):\(ROLE_LABEL\[SESSION\.role\]\|\|''\)/, 'tuzgan: Direktorda ismi, boshqalarda lavozimi (email emas)');
  assert.ok(ADM.includes("kassa_close:'Kassa: kun yopildi', kassa_month:'Kassa: oylik hisobot'"), 'SMS / Telegram jurnalida yangi turlar nomi');
});
test('PM-PRINT: hisobot shakli — lotin, usullar, jami, qaytarilgan, qarzdorlik, yig‘ildi; xato va bo‘sh davr; ekranlash', () => {
  const h = pmReportHtml(PMR(), v => String(v) + ' so‘m'), t = text(h);
  assert.ok(!CYR.test(h));
  for (const s of ['IQROR ACADEMY', 'To‘lovlar hisoboti — to‘lov usullari bo‘yicha (kassa asosida) · 2027-01 · tuzildi: 20.01.2027 · Moliya menejeri',
    '40 hisob-faktura · yig‘ildi (shu oy fakturalari): 2700000 so‘m · qarzdorlik: 3500000 so‘m', 'Click 3 ta 750000 so‘m', 'Naqd 5 ta 2000000 so‘m',
    'Uzum · qaytarilgan 1 ta, −150000 so‘m 2 ta 150000 so‘m', 'Jami tushgan (shu oy) · provayder qaytargani ayirilgan: −150000 so‘m 10 ta 2900000 so‘m',
    'Qaytarilgan (shu davrda) · shu jumladan avans qaytarish 20000 so‘m −120000 so‘m', 'Qarzdorlik (2027-01 fakturalari) 4 ta 3500000 so‘m', 'Tuzdi: __________________ (imzo) Sana: 20.01.2027'])
    assert.ok(t.includes(s), s + '\n' + t);
  const d = text(pmReportHtml(PMR({ rows: [], total: 0, count: 0, revCount: 0, refund: 0, err: 'permission-denied', filter: 'filtr (sinf / til / qidiruv)', orphColl: 5000, orphDebt: 7000, who: '' })));
  assert.ok(d.includes('To‘lov yozuvlari o‘qilmadi (permission-denied)') && d.includes('· filtr (sinf / til / qidiruv) ·') && d.includes('shu jumladan o‘quvchisi topilmagan: 5 000 so‘m / 7 000 so‘m'), d);
  assert.ok(!d.includes('Qaytarilgan (shu davrda)') && !d.includes('Bu davrda to‘lov yo‘q.'), 'xato bo‘lsa — «to‘lov yo‘q» deyilmaydi');
  assert.ok(text(pmReportHtml(PMR({ rows: [], total: 0, count: 0, revCount: 0 }))).includes('Bu davrda to‘lov yo‘q.'));
  const x = pmReportHtml(PMR({ rows: [{ label: '<b>X</b>', n: 1, sum: 1 }], who: 'A&B' }));
  assert.ok(x.includes('&lt;b&gt;X&lt;/b&gt;') && x.includes('A&amp;B') && !x.includes('<b>X</b>'), 'matn ekranlanadi');
  assert.ok(text(pmReportHtml(PMR({ debtLabel: 'To‘lanmagan', debtNote: '2027-01 fakturalari · muddat 10.01 gacha — hali qarz emas' }))).includes('To‘lanmagan (2027-01 fakturalari · muddat 10.01 gacha — hali qarz emas)'));
});
