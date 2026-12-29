// pay-warn.test.mjs — vedomostdan oldingi tekshiruv ro'yxati va maosh ulushi. admin.html'dagi HAQIQIY funksiyalar (payrollComputeMonth,
//   payrollBuildLines, PAY-WARN bloki) soxta baza bilan ishga tushiriladi.  node --test assets/js/pay-warn.test.mjs
//   Ma'lumotlar to'qima («Sinov …»).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
function decl(name) {
  const L = ADM.split('\n');
  const i = L.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`) || new RegExp(`^(const|let) ${name}\\s*=`).test(l));
  if (i < 0) return '';
  const out = [L[i]];
  for (let j = i + 1; j < L.length; j++) { const l = L[j]; if (l === '' || /^\s/.test(l)) { out.push(l); continue; } if (l.startsWith('}')) out.push(l); break; }
  return out.join('\n');
}
const between = (a, b) => { const i = ADM.indexOf(a), j = ADM.indexOf(b); return i >= 0 && j > i ? ADM.slice(i, j) : ''; };
const plain = v => JSON.parse(JSON.stringify(v == null ? null : v));

// Soxta baza: T — {jadval: [qator]}, today — «bugun», days — camera_days javobi (Error bo'lsa — o'qilmadi).
function mk(T, today, days) {
  const q = (c, ...w) => ({ t: c.t, w });
  const ctx = vm.createContext({ db: {}, cache: {}, todayStr: () => today, _stableJson: JSON.stringify, LANG_KEYS: [], LANG_LABELS: {}, esc: s => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;'),
    collection: (_d, t) => ({ t }), doc: (_d, t, i) => ({ t, i }), where: (f, o, v) => ({ f, o, v }), query: q,
    getDoc: async d => { const r = (T[d.t] || []).find(x => x._id === d.i); return { exists: () => !!r, data: () => r, id: d.i }; },
    getDocs: async c => ({ docs: (T[c.t] || []).filter(r => (c.w || []).every(w => (w.o === '==' ? r[w.f] === w.v : w.o === '>=' ? r[w.f] >= w.v : r[w.f] <= w.v))).map(r => ({ id: r._id, data: () => ({ ...r }) })) }),
    loadCol: async t => (T[t] || []).map(r => ({ ...r })),
    rpc: async (fn, a) => { ctx.__rpc.push([fn, plain(a)]); if (days instanceof Error) throw days; return { days: days || {} }; } });
  ctx.__rpc = [];
  const names = ['fmtSom', 'tkDay', 'addDaysStr', 'SA_WORKDAYS', 'SA_RULES', 'SA_RULES_DEFAULTS', 'hmToMin', 'personRules', '_saDate', 'saWorkdaysFor', '_pausesOf', 'inPause', 'billingInterval', 'payFraction',
    'SALARY_DEFAULTS', 'salaryNum', 'computeSalary', 'loadPayees', 'PID_INVIS', 'pidCanon', 'pidKey', 'scanBreakMin', 'SA_NOT_ARRIVAL', 'saArrival', 'tzHMParts', 'saMin', 'saWallMs', 'saShiftScans', 'SA_LUNCH_FROM', 'saLunchCut', 'attMetrics',
    'leavePaidOf', 'leaveDayMap', 'dailyRateFor', 'dailyWorkMinFor', 'SUB_LESSON_RATE_DEFAULT', 'subCredit', 'CAMDOWN_MIN_RATIO', 'camDownDays', 'saAgg', 'saPresent', 'saBuildRoster', 'saExpandDays',
    'payrollComputeMonth', 'payrollCarryLoad', 'payrollBuildLines', 'payrollBuildAll', 'payPrevSeen', 'payrollWarnings'];
  vm.runInContext('let SA_HOLIDAYS=new Map(), SA_HOLIDAYS_OK=true, SALARY_RATES_OK=true, SALARY_RATES=null, SA_RATES_OK=true; async function loadSalaryRates(){} async function loadSaRates(){ return true; }\n'
    + names.map(decl).join('\n') + between('// PAY-CARRY:BEGIN', '// PAY-CARRY:END') + between('// PAY-WARN:BEGIN', '// PAY-WARN:END')
    + '\n;this.__p = { payrollComputeMonth, payrollBuildLines, billingInterval, payFraction: typeof payFraction === "function" ? payFraction : null,'
    + ' payrollWarnings: typeof payrollWarnings === "function" ? payrollWarnings : null, payWarnText: typeof payWarnText === "function" ? payWarnText : null,'
    + ' payWarnHtml: typeof payWarnHtml === "function" ? payWarnHtml : null, payLateDiff: typeof payLateDiff === "function" ? payLateDiff : null, payLateHtml: typeof payLateHtml === "function" ? payLateHtml : null };', ctx);
  return Object.assign(ctx.__p, { rpcs: ctx.__rpc });
}
const st = (n, o) => Object.assign({ _id: 's' + n, staffId: 'IQX-9' + n, name: 'Sinov ' + n, salary: '4 600 000', cameraId: '', createdAt: '2026-09-01T05:00:00Z' }, o);
const CFG = [{ _id: 'finance', payrollApprovalFrom: '2026-12' }];
const D = n => '2026-12-' + String(n).padStart(2, '0');
const wd = n => { const w = new Date(2026, 11, n).getDay(); return w >= 1 && w <= 5; };
const scans = (cam, from, to) => { const r = []; for (let n = from; n <= to; n++) if (wd(n)) r.push({ _id: cam + n + 'a', personId: cam, day: D(n), ts: D(n) + 'T07:55:00+05:00', status: 'in' }, { _id: cam + n + 'b', personId: cam, day: D(n), ts: D(n) + 'T17:05:00+05:00', status: 'out' }); return r; };
const linesOf = async (T, mon, today) => { const X = mk(T, today, {}); const C = await X.payrollComputeMonth(mon); assert.equal(C.ok, true); assert.deepEqual(plain(C.readFail), []); return { X, C, L: plain(await X.payrollBuildLines(C)) }; };
const byId = (L, id) => L.find(l => l.personId === id);

test('oy chetidagi dam olish kuni: birorta ish kuni yo‘q — maosh 0 (vedomostga kirmaydi), bitta ish kuni — bir kunlik', async () => {
  const jan = [st('A', { activeFrom: '2027-01-30' }), st('B', { activeFrom: '2027-01-31', cameraId: '5' }), st('C', { activeFrom: '2027-01-29' })];
  let r = await linesOf({ staff: jan, config: CFG }, '2027-01', '2027-02-02');
  assert.equal(byId(r.L, 'IQX-9A'), undefined); assert.equal(byId(r.L, 'IQX-9B'), undefined);
  assert.equal(byId(r.L, 'IQX-9C').gross, Math.round(4600000 / 21));
  assert.equal(r.C.bodyRows[0].gross, 0, 'oylik hisobotda ham 0');
  const may = [st('D', { payStatus: 'chiqdi', stopFrom: '2027-05-01' }), st('E', { payStatus: 'chiqdi', stopFrom: '2027-05-02' }), st('F', { payStatus: 'chiqdi', stopFrom: '2027-05-03' })];
  r = await linesOf({ staff: may, config: CFG }, '2027-05', '2027-06-02');
  assert.deepEqual(r.L.map(l => [l.personId, l.gross]), [['IQX-9F', Math.round(4600000 / 21)]]);
  const dec = [st('G', { payStatus: 'chiqdi', stopFrom: D(1), workDays: '1,3,5' }), st('H', { activeFrom: D(31), workDays: '1,3,5' })];
  r = await linesOf({ staff: dec, config: CFG }, '2026-12', '2026-12-29');
  assert.deepEqual(r.L, []);
});

test('0 maoshli xodimda avans bo‘lsa — qator bor, to‘lanadigan 0 (manfiy emas), karta qismi 0', async () => {
  const r = await linesOf({ staff: [st('A', { activeFrom: '2027-01-30', cardPay: 1000000 })], config: CFG, staff_advances: [{ _id: 'a1', teacherId: 'IQX-9A', month: '2027-01', amount: 300000 }] }, '2027-01', '2027-02-02');
  assert.equal(r.L.length, 1); const l = r.L[0];
  assert.deepEqual([l.gross, l.deduction, l.advance, l.payable, l.cardDue], [0, 0, 300000, 0, 0]);
});

test('payFraction: ulush yo‘q (eski yozuv, oraliq ma’lumotisiz) — to‘liq; to‘xtatilgan — 0; 0 — 0', () => {
  const X = mk({}, '2026-12-29');
  assert.ok(X.payFraction, 'payFraction yo‘q');
  for (const [bi, want] of [[null, 1], [undefined, 1], [{}, 1], [{ skip: false }, 1], [{ skip: true, fraction: 1 }, 0], [{ skip: false, fraction: 0 }, 0], [{ skip: false, fraction: 0.5 }, 0.5], [{ skip: false, fraction: 1 }, 1]]) assert.equal(X.payFraction(bi), want, JSON.stringify(bi));
  assert.equal(X.payFraction(X.billingInterval({ salary: 1 }, '2026-12')), 1, 'sanalari umuman yo‘q eski xodim — to‘liq oylik');
});

test('yalpi maosh hamma joyda bitta funksiyadan: «|| 1» qolmagan, to‘rt chaqiruvchi payFraction ishlatadi', () => {
  assert.equal((ADM.match(/fraction\)\s*\|\|\s*1/g) || []).length, 0);
  assert.equal((ADM.match(/\*payFraction\(bi\)\)/g) || []).length, 4);
});

// Dekabr: 1..5 — butun oy ishlagan (kun «kamera ishlamagan» bo'lib qolmasin); 6 — terminalda 16-dan; 7 — skani umuman yo'q; 8 — noyabrda skani bor,
//   dekabrda 10-dan (haqiqiy yo'qlama bo'lishi mumkin — ro'yxatga kirmaydi)
const crew = () => { const staff = [], ck = []; for (let i = 1; i <= 5; i++) { staff.push(st(i, { cameraId: '10' + i })); ck.push(...scans('10' + i, 1, 28)); }
  staff.push(st(6, { cameraId: '106' }), st(7, { cameraId: '107', activeFrom: '2026-10-01' }), st(8, { cameraId: '108' })); ck.push(...scans('106', 16, 28), ...scans('108', 10, 28));
  return { staff, teachers: [], staff_checkins: ck, config: CFG }; };
const SEEN = { '2026-11-20': ['101', '102', '103', '104', '105', '108'] };
const warn = async (T, days, mon = '2026-12', today = '2026-12-29') => { const X = mk(T, today, days); const C = await X.payrollComputeMonth(mon); const W = await X.payrollWarnings(C); return { X, C, W: plain(W), raw: W }; };

test('ogohlantirish: birinchi skanidan oldingi kunlari ushlangan va skani yo‘q xodimlar — kun va summasi bilan; hisob o‘zgarmaydi', async () => {
  const { X, C, W, raw } = await warn(crew(), SEEN);
  assert.deepEqual(W.late.map(x => [x.id, x.first, x.days, x.amt, x.noDate]), [['IQX-96', D(16), 11, 2200000, true]]);
  assert.deepEqual(W.none.map(x => [x.id, x.days, x.amt, x.prev, x.noDate]), [['IQX-97', 20, 4000000, '', false]]);
  assert.deepEqual([W.undated, W.undatedT, W.missing], [[], [], []]);
  assert.deepEqual(X.rpcs, [['camera_days', { p_from: '2026-10-01', p_to: '2026-11-30' }]], 'bitta arzon o‘qish, 62 kundan oshmaydi');
  // maktab qoidasi o'zgarmagan: yo'qlama ushlanmasi avvalgidek
  const L = plain(await X.payrollBuildLines(C));
  assert.deepEqual([byId(L, 'IQX-96').deduction, byId(L, 'IQX-96').details.absent, byId(L, 'IQX-91').deduction], [2200000, 11, 0]);
  assert.ok(!('absDays' in byId(L, 'IQX-96').details));
  const t = X.payWarnText(raw).replace(/[\u00a0\u202f]/g, ' ');
  assert.match(t, /Sinov 6 \(IQX-96\): birinchi skani 16\.12, undan oldin 11 kun — 2 200 000 so‘m ushlangan · ishga kirgan sanasi yozilmagan/);
  assert.match(t, /Sinov 7 \(IQX-97\): 20 kun yo‘qlama/); assert.ok(!/Sinov 8/.test(t));
  assert.match(X.payWarnHtml(raw), /«Sababli» belgilang/);
});

test('ogohlantirish: «Sababli» belgilangan yoki ishga kirgan sanasi yozilgan — ro‘yxatdan chiqadi va ushlanmaydi', async () => {
  const T = crew(); T.staff[5].activeFrom = D(16);
  T.staff_break_marks = []; for (let n = 1; n <= 28; n++) if (wd(n)) T.staff_break_marks.push({ _id: 'b' + n, refType: 'staff', refId: 's7', day: D(n), type: 'excused' });
  const { W, X, raw } = await warn(T, SEEN);
  assert.deepEqual([W.late, W.none], [[], []]); assert.equal(X.payWarnText(raw), ''); assert.match(X.payWarnHtml(raw), /topilmadi/);
});

test('oldingi skanlar o‘qilmasa — jim o‘tilmaydi: aytiladi, shu oy bo‘yicha hamma nomzod ko‘rsatiladi; ro‘yxat tuzilmasa ham xabar', async () => {
  const { X, W, raw } = await warn(crew(), new Error('tarmoq'));
  assert.equal(W.seenOk, false); assert.deepEqual(W.late.map(x => x.id), ['IQX-96', 'IQX-98']);
  assert.match(X.payWarnText(raw), /o‘qib bo‘lmadi/); assert.match(X.payWarnHtml(raw), /o‘qib bo‘lmadi/);
  assert.match(X.payWarnText(null), /tuzib bo‘lmadi/); assert.match(X.payWarnHtml(null), /tuzib bo‘lmadi/);
});

test('ishga kirgan sanasi bo‘sh yangilar: shu oy yaratilgan karta; o‘qituvchi (yaratilgan kuni yo‘q) — oldingi skani / maoshi bo‘lmasa', async () => {
  const T = crew();
  T.staff.push(st('N', { createdAt: '2026-12-20T20:00:00Z' }), st('M', { createdAt: '2026-12-20T20:00:00Z', activeFrom: D(21) }), st('O', {}));
  T.teachers = [{ _id: 't1', teacherId: 'IQT-91', name: 'Sinov U1', baseSalary: 3000000 }, { _id: 't2', teacherId: 'IQT-92', name: 'Sinov U2', baseSalary: 3000000 }, { _id: 't3', teacherId: 'IQT-93', name: 'Sinov U3', baseSalary: 3000000, activeFrom: '2026-09-02' }];
  T.salary_payments = [{ _id: 'p1', teacherId: 'IQT-92', month: '2026-11', paid: 3000000 }];
  const { W } = await warn(T, SEEN);
  assert.deepEqual(W.undated.map(x => [x.id, x.created, x.gross]), [['IQX-9N', D(21), 4600000]], 'Toshkent kuni bilan');
  assert.deepEqual(W.undatedT.map(x => x.id), ['IQT-91']);
});

test('vedomostga kirmaganlar sababi bilan: oyligi yozilmagan, sinov, sanasiz to‘xtatilgan, ish kuni yo‘q; ketgan va hali boshlamagan — yo‘q', async () => {
  const T = { config: CFG, teachers: [], staff: [st('A', { activeFrom: D(1), salary: '' }), st('B', { activeFrom: D(1), payStatus: 'sinov' }), st('C', { payStatus: 'muzlatilgan', cameraId: '103' }), st('D', { activeFrom: D(31), workDays: '1,3,5' }),
    st('E', { payStatus: 'chiqdi', stopFrom: '2026-11-10' }), st('F', { activeFrom: '2027-01-05' }), st('G', { payStatus: 'chiqdi' }), st('H', { activeFrom: D(1) })], staff_checkins: scans('103', 1, 28) };
  const { W, X, raw, C } = await warn(T, SEEN);
  assert.deepEqual(W.missing.map(x => [x.id, x.why]), [['IQX-9A', 'salary'], ['IQX-9B', 'trial'], ['IQX-9C', 'nodate'], ['IQX-9D', 'zero']]);
  assert.match(X.payWarnText(raw), /Vedomostga kirmaydi — 4 ta/);
  assert.deepEqual(plain(await X.payrollBuildLines(C)).map(l => l.personId), ['IQX-9H'], '1-sanadan boshlagan, oyligi yozilgan faol xodim — vedomostda');
});

test('matn: har bo‘limda 5 tagacha, qolgani soni bilan; qayta ochilgan oyda qoldirilgan xodimlar ko‘rsatilmaydi', async () => {
  const T = crew(); for (let i = 10; i < 17; i++) T.staff.push(st(i, { cameraId: '2' + i, activeFrom: '2026-10-01' }));
  const { X, raw } = await warn(T, SEEN);
  assert.match(X.payWarnText(raw), /… yana 3 ta/);
  assert.ok(!/IQX-96/.test(X.payWarnText(raw, ['IQX-96'])));
});

test('tasdiqlangan oy tugagach: ushlanma farqi — faqat davomatdan; kartasi o‘zgargan xodim solishtirilmaydi', async () => {
  const T = crew(); const before = await linesOf(T, '2026-12', '2026-12-28');
  // 5 — 28..31-dekabrda kelmagan
  T.staff_checkins = T.staff_checkins.filter(x => !(x.personId === '105' && x.day === D(28)));
  for (const c of ['101', '102', '103', '104', '106', '107', '108']) T.staff_checkins.push(...scans(c, 29, 31));
  T.staff[1].salary = '5 000 000'; T.staff_checkins = T.staff_checkins.filter(x => !(x.personId === '102' && x.day === D(28)));
  const X = mk(T, '2027-01-02', SEEN), C = await X.payrollComputeMonth('2026-12'), diff = X.payLateDiff(C.bodyRows, before.L);
  assert.deepEqual(plain(diff.rows).map(x => [x.id, x.was, x.cur]), [['IQX-95', 0, 800000], ['IQX-97', 3800000, 4000000]]); assert.equal(diff.skipped, 1);
  assert.ok(!plain(diff.rows).some(x => x.id === 'IQX-92'), 'oyligi o‘zgargan — solishtirilmaydi');
  assert.match(X.payLateHtml(diff).replace(/[\u00a0\u202f]/g, ' '), /tasdiqlangan 0 so‘m → hozir 800 000 so‘m/);
  assert.equal(X.payLateHtml(X.payLateDiff(before.C.bodyRows, before.L)), '', 'farq yo‘q — hech narsa ko‘rinmaydi');
});

test('ulanishi: yuborish / tayyorlash oynalari va karta; yuborishni to‘xtatmaydi; yangi kartaga bugungi sana faqat yangi yozuvda', () => {
  const hr = decl('payrollHrSend'), sub = decl('payrollSubmit'), card = decl('renderPayrollCard'), form = decl('openFormNow');
  assert.match(hr, /payrollWarnings\(C\)[\s\S]*confirm\([\s\S]*\$\{payWarnText\(W\)\}/);
  assert.match(sub, /payrollWarnings\(C, B\)[\s\S]*confirm\([\s\S]*\$\{payWarnText\(W, keptIds\)\}/);
  for (const f of [hr, sub]) assert.ok(!/if\([^)]*\bW\b[^)]*\)\s*\{?\s*(return|toast)/.test(f), 'ro‘yxat yuborishni bloklamaydi');
  assert.match(card, /payrollWarnings\(C\)\.then\(W=>\{ wb\.innerHTML=payWarnHtml\(W\); \}\)/);
  assert.match(card, /mst==='past'[\s\S]{0,160}payLateHtml\(payLateDiff\(C\.bodyRows, I\.lines\)\)/);
  assert.ok(form.includes("if((name==='staff' || name==='teachers') && !isEdit) prefill=newStudentPrefill(prefill, tkDay(new Date()));"));
});

// ---- pul maydonlari ----
test('avans tuzatish: tiyinli summa ko‘paymaydi; ajratkichli noaniq yozuv rad', () => {
  const ctx = vm.createContext({}); vm.runInContext(decl('amtTiyinRead') + '\n;this.f = typeof amtTiyinRead === "function" ? amtTiyinRead : null;', ctx);
  assert.ok(ctx.f, 'amtTiyinRead yo‘q');
  for (const [v, w] of [['45370.34', 45370.34], ['45 370,34', 45370.34], ['2266666.5', 2266666.5], ['2 900 000', 2900000], ['2900000', 2900000], ['1 500 000,00', 1500000], ['0', 0]]) assert.equal(ctx.f(v), w, v);
  for (const v of ['', '-0.4', '2.900.000', '2,900,000', '2.900', 'abc', '10 so‘m']) assert.ok(Number.isNaN(ctx.f(v)), v);
  assert.ok(!/const nv=Number\(String\(v\)\.replace\(\/\\D\/g/.test(ADM));
  assert.match(ADM, /if\(String\(v\)\.trim\(\)===String\(credit\)\)\{ toast\('O‘zgarish yo‘q'\); return; \}/);
});
test('qo‘yilgan (paste) summadagi «,00» nollari qo‘shilmaydi; qo‘lda yozishga tegilmaydi', () => {
  const ctx = vm.createContext({}); vm.runInContext(between('// MONEY-FMT:BEGIN', '// MONEY-FMT:END') + '\n;this.f = typeof moneyPasted === "function" ? moneyPasted : null; this.r = moneyRefmt;', ctx);
  assert.ok(ctx.f, 'moneyPasted yo‘q'); const P = { inputType: 'insertFromPaste' };
  assert.equal(ctx.r(ctx.f('1 500 000,00', P), 12).value, '1 500 000'); assert.equal(ctx.r(ctx.f('1,500,000.00', P), 12).value, '1 500 000');
  assert.equal(ctx.f('1 500 000', P), '1 500 000'); assert.equal(ctx.f('1.500.000', P), '1.500.000');
  assert.equal(ctx.f('1 5.00', { inputType: 'insertText' }), '1 5.00'); assert.equal(ctx.f('1 500,00'), '1 500,00');
});
