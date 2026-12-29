// fin-kassa.js sinovi (faqat sof qism):  node --test assets/js/fin-kassa.test.mjs
//   controlRows(checks) — nazorat ro'yxati (RP-06): server faktlaridan (kassa_checks) qator, daraja va matn tuzadi.
//   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { controlRows, zText, zOffText, monthCheckRows, kpiRows, advArticles, goLiveConfirm, restartStaleTxt, cpIsOrg, cpLabel, cpUnconfirmed, canApproveList2, canPayDoc,
  deskHolder, needCommission, handoverRole, diffText, countedAtHandover, canVoidDoc, shortageWhy, outboxRefs, paperRead, countResultText,
  pendingText, handoverRefs, fiscalReq, orgCashParty, amtRead, amtShow, AMT_ERR, AMT_TIYIN, outboxDeclare, deskOutbox, bookCoverWhy, verifyLink,
  canApproveAdv, canApproveDoc, advSplit, advSuggest, advOver, advApproveText, accCardRows,
  RECEIPT_MAX, receiptCheck, uuid4, receiptPath, canAddAdvFiles, guardHtml } from './fin-kassa.js';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const clean = () => ({ ok: true, today: '2027-01-08', isTest: false, gaps: [], staleOpenDay: null, unverifiedDays: [], undecidedShortages: [], diffs30: [], voids30: 0, reopens30: 0,
  waitingApproval: 0, approvedUnpaid: 0, fiscalExempt30: 0, otherParties30: 0, late30: 0, reissues30: 0, staleRefunds: 0, salaryGateOff30: 0, unprintedBooks30: [], pendingDays30: 0,
  limit: { cashLimit: 3000000, set: true, balance: 1200000, exceeded: false, days30: 0 },
  reconcile: { live: true, total: 0, p1: { pay: 0, paySum: 0, doc: 0 }, p4: { row: 0, doc: 0 }, p5: { row: 0, doc: 0 }, p8: { row: 0, doc: 0 } },
  accountable: [], damage: [], handover: { monthCount: 0, monthSum: 0, earlierCount: 0, earlierSum: 0 }, zreport: [], orgCash30: { count: 0, sum: 0 },
  zChanged30: [], cpKinds30: [], cpUnconfirmed: [] });
const by = rows => Object.fromEntries(rows.map(r => [r.key, r]));

test('nazorat ro‘yxati: toza holat — 30 tekshiruvning hammasi «joyida»', () => {
  const rows = controlRows(clean());
  assert.equal(rows.length, 30);   // +1: xodim kartasiga bog'lanmagan kassa hisoblari (sec-4); +1: hali kelmagan «hali o'tkazilmagan» yozuvlar (state-2, crit-3); +1: qabul qilinmagan smena topshirish (g9)
  assert.deepEqual(rows.map(r => r.key), ['gaps', 'staleOpenDay', 'staleHandover', 'unverified', 'shortages', 'diffs', 'voids', 'reopens', 'waiting', 'unpaid', 'staleRefunds', 'fiscal', 'zreport', 'zChanged', 'orgCash', 'cpKinds', 'other',
    'late', 'pending', 'reissues', 'gateOff', 'unprinted', 'limit', 'reconcile', 'accountable', 'damage', 'unlinked', 'handover', 'preLive', 'restart']);
  assert.ok(rows.every(r => r.level === 'ok'), JSON.stringify(rows.filter(r => r.level !== 'ok')));
  const r = by(rows);
  assert.equal(r.gaps.value, 'uzluksiz'); assert.equal(r.reconcile.value, 'hammasi mos'); assert.equal(r.limit.value, 'limit 3 000 000 so‘m — oshmagan');
  assert.ok(rows.every(x => x.label && x.value), 'har qatorda nom va natija');
});

test('nazorat ro‘yxati: muammolar — daraja va matn', () => {
  const c = clean();
  Object.assign(c, {
    gaps: [{ year: 2027, problems: [{ series: 'KO1', lastNo: 5, count: 4, max: 5 }] }], staleOpenDay: '2027-01-06',
    unverifiedDays: ['2027-01-04', '2027-01-05'], undecidedShortages: [{ id: 'x', no: 9, day: '2027-01-04', amount: 5000 }, { id: 'y', no: 12, day: '2027-01-05', amount: 2500.5 }],
    diffs30: [{ day: '2027-01-04', diff: -5000 }, { day: '2027-01-05', diff: 1200 }], voids30: 3, reopens30: 1, waitingApproval: 2, approvedUnpaid: 1, staleRefunds: 1,
    fiscalExempt30: 2, otherParties30: 4, late30: 1, pendingDays30: 2, reissues30: 1, salaryGateOff30: 1, unprintedBooks30: ['2027-01-05'],
    limit: { cashLimit: 3000000, set: true, balance: 4525000, exceeded: true, days30: 1 },
    reconcile: { live: true, total: 11, p1: { pay: 1, paySum: 111000, doc: 1 }, p4: { row: 1, doc: 1 }, p5: { row: 2, doc: 1, ofs: 1, ret: 1 }, p8: { row: 1, doc: 1 } },
    accountable: [{ partyId: 'staff:st1', name: 'Sinov Zavxoz', given: 400000, returned: 150000, balance: 250000, since: '2027-01-04', workDays: 4, overdue: true }],
    handover: { monthCount: 1, monthSum: 500000, earlierCount: 2, earlierSum: 900000 },
    zreport: [{ day: '2027-01-05', recorded: true, missing: false, diffCash: -10000, diffCard: 0 }, { day: '2027-01-06', recorded: false, missing: false },
              { day: '2027-01-07', recorded: true, missing: true }, { day: '2027-01-07', recorded: true, missing: false, diffCash: 0, diffCard: 2500 }],
    orgCash30: { count: 2, sum: 450000 } });
  const r = by(controlRows(c));
  const lv = k => r[k].level;
  assert.deepEqual(['gaps', 'staleOpenDay', 'shortages', 'staleRefunds', 'reconcile', 'zreport'].map(lv), ['bad', 'bad', 'bad', 'bad', 'bad', 'bad']);
  assert.equal(r.zreport.value, '05.01.2027: farq: naqd −10 000 so‘m; 06.01.2027: kiritilmagan; 07.01.2027: yo‘q; 07.01.2027: farq: karta +2 500 so‘m');
  assert.deepEqual(['unverified', 'diffs', 'reopens', 'fiscal', 'orgCash', 'reissues', 'gateOff', 'unprinted', 'limit', 'accountable', 'handover'].map(lv), Array(11).fill('warn'));
  assert.equal(r.orgCash.value, '2 ta · 450 000 so‘m');
  assert.deepEqual(['voids', 'waiting', 'unpaid', 'other', 'late'].map(lv), Array(5).fill('info'));
  assert.equal(r.gaps.value, '2027: kirim orderlari — bo‘shliq yoki takror');
  assert.equal(r.staleOpenDay.value, '06.01.2027');
  assert.equal(r.unverified.value, '2 ta: 04.01.2027, 05.01.2027');
  assert.equal(r.shortages.value, '2 ta · 7 500,50 so‘m');
  assert.equal(r.diffs.value, '04.01.2027: −5 000 so‘m; 05.01.2027: +1 200 so‘m');
  assert.equal(r.late.value, 'kech yozilgan hujjat: 1 ta; oflayn yozuv bilan yopilgan kun: 2 ta');
  assert.equal(r.limit.value, 'qoldiq 4 525 000 so‘m — limit 3 000 000 so‘mdan oshgan');
  assert.equal(r.reconcile.value, 'kirim orderisiz naqd o‘quv to‘lovi: 1 ta (111 000 so‘m); to‘lov yozuvisiz kirim orderi: 1 ta; chiqim orderisiz naqd xarajat: 1 ta; '
    + '«Buxgalteriya»ga ko‘chmagan xarajat orderi: 1 ta; chiqim orderisiz naqd maosh / avans: 2 ta; yozuvsiz maosh / avans orderi: 1 ta; '
    + 'o‘zaro hisob (dalolatnoma ↔ maosh ↔ o‘quv to‘lovi) mos emas: 1 ta; xodim qaytargan pul (kirim orderi ↔ avans / maosh yozuvi) mos emas: 1 ta; '
    + 'chiqim orderisiz naqd qaytarish: 1 ta; yozuvsiz qaytarish orderi: 1 ta');
  assert.equal(r.accountable.value, 'Sinov Zavxoz: 250 000 so‘m (04.01.2027 dan, 4 ish kuni — muddati o‘tgan)');
  assert.equal(r.handover.value, 'shu oyda: 1 ta · 500 000 so‘m; oldingi oylarda: 2 ta · 900 000 so‘m — tasniflanganini tekshiring');
});

test('nazorat ro‘yxati: oraliq holatlar — limit belgilanmagan, kassa ishga tushmagan, sinov kassasi, bo‘sh javob', () => {
  let c = clean(); c.limit = { cashLimit: 0, set: false, balance: 100, exceeded: false, days30: 0 }; c.reconcile = { live: false, total: 0 };
  c.unverifiedDays = ['2027-01-01', '2027-01-02', '2027-01-03', '2027-01-04', '2027-01-05', '2027-01-06', '2027-01-07'];
  c.accountable = [{ partyId: 'staff:st1', name: 'Sinov Zavxoz', balance: 100000, since: '2027-01-07', workDays: 1, overdue: false }];
  c.handover = { monthCount: 1, monthSum: 500000, earlierCount: 0, earlierSum: 0 };
  let r = by(controlRows(c));
  assert.deepEqual([r.limit.level, r.limit.value], ['info', 'belgilanmagan']);
  assert.deepEqual([r.reconcile.level, r.reconcile.value], ['info', 'kassa hali ishga tushirilmagan']);
  assert.deepEqual([r.unverified.level, r.unverified.value], ['bad', '7 ta: 01.01.2027, 02.01.2027, 03.01.2027, 04.01.2027, 05.01.2027, 06.01.2027 …']);
  assert.deepEqual([r.accountable.level, r.handover.level], ['info', 'info']);
  c = clean(); c.limit.days30 = 2;
  assert.deepEqual([by(controlRows(c)).limit.level, by(controlRows(c)).limit.value], ['info', 'limit 3 000 000 so‘m · 2 kun limitdan oshib yopilgan']);
  c = clean(); c.isTest = true; c.reconcile = { live: false, total: 0 };
  assert.ok(!controlRows(c).some(x => ['reconcile', 'zreport', 'zChanged', 'preLive', 'restart'].includes(x.key)), 'sinov kassasida moslik, Z-hisobot, ishga tushish chegarasi qatorlari yo‘q');
  assert.equal(controlRows(c).length, 25);   // (sinov kassasida ham bog'lanmagan hisoblar, hali kelmagan yozuvlar va qabul qilinmagan smena qatori — sinov kunlari ham navbat bilan yopiladi)
  const empty = controlRows(null);
  assert.ok(empty.length === 30 && empty.filter(x => x.level === 'ok').length === 28, 'bo‘sh javob: xatosiz, limit va moslik — ma’lumot');
});

test('nazorat ro‘yxati: manfiy hisobdor qoldig‘i — qizil, birinchi; xodimlar zimmasidagi kamomad (4730)', () => {
  const c = clean();
  c.accountable = [{ partyId: 'staff:st1', name: 'Sinov Zavxoz', balance: 250000, since: '2027-01-04', workDays: 4, overdue: true },
    { partyId: 'teachers:tch1', name: 'Sinov O‘qituvchi', balance: -20000, since: null, workDays: 0, overdue: false, negative: true }];
  c.damage = [{ partyId: 'teachers:tch1', name: 'Sinov O‘qituvchi', charged: 10000, repaid: 4000, balance: 6000, since: '2027-01-07', linked: true },
    { partyId: null, name: 'Sinov Kassir', charged: 2000, repaid: 0, balance: 2000, since: '2027-01-05', linked: false }];
  let r = by(controlRows(c));
  assert.equal(r.accountable.level, 'bad');
  assert.equal(r.accountable.value, 'Sinov O‘qituvchi: −20 000 so‘m — manfiy qoldiq (qaytim yoki hisobot berilgan avansdan ko‘p), tekshiring; '
    + 'Sinov Zavxoz: 250 000 so‘m (04.01.2027 dan, 4 ish kuni — muddati o‘tgan)');
  assert.equal(r.damage.level, 'info');
  assert.equal(r.damage.value, 'Sinov O‘qituvchi: 6 000 so‘m (07.01.2027 dan, qoplangan 4 000 so‘m); Sinov Kassir: 2 000 so‘m (05.01.2027 dan) — xodim kartasiga bog‘lanmagan');
  c.damage = [{ partyId: 'staff:st1', name: 'Sinov Xodim', charged: 1000, repaid: 1500, balance: -500, since: '2027-01-05', linked: true }];
  r = by(controlRows(c));
  assert.deepEqual([r.damage.level, r.damage.value], ['bad', 'Sinov Xodim: −500 so‘m — qoplangani qarordan ko‘p, tekshiring']);
  c.accountable = []; c.damage = [];
  r = by(controlRows(c));
  assert.deepEqual([r.accountable.level, r.accountable.value, r.damage.level, r.damage.value], ['ok', 'yo‘q', 'ok', 'yo‘q']);
});

test('Z-hisobot holati matni (kun javobidagi «z»)', () => {
  assert.equal(zText(null), ''); assert.equal(zText({ applies: false }), '');
  assert.equal(zText({ applies: true, needed: false, recorded: false, ok: true }), '', 'kerak bo‘lmagan va kiritilmagan — ko‘rsatilmaydi');
  assert.equal(zText({ applies: true, needed: true, recorded: false, ok: false }), 'kiritilmagan');
  assert.equal(zText({ applies: true, recorded: true, missing: true, reason: 'Apparat buzilgan', ok: false }), 'yo‘q (Apparat buzilgan)');
  assert.equal(zText({ applies: true, recorded: true, missing: false, ok: false, diffCash: 5000, diffCard: -1200 }), 'farq: naqd +5 000 so‘m, karta −1 200 so‘m');
  assert.equal(zText({ applies: true, recorded: true, missing: false, ok: true, diffCash: 0, diffCard: 0 }), 'mos');
  assert.equal(zText({ applies: true, recorded: true, missing: false, no: 'Z-1', cash: 1, card: 0 }), 'kiritilgan', 'ochiq kun: solishtirish yo‘q');
});

test('RP-22 haftalik KPI qatorlari: darajalar va matn (EX-49 maqsadi ≤ 2 %)', () => {
  const ok0 = kpiRows({ days: 5, closed: 5, onTime: 5, verified: 5, unverified: 0, diffDays: 0, shortage: 0, surplus: 0, ex49Share: 1.5, ex49: 15000, exTotal: 1000000, accOverdue: { n: 0, sum: 0 }, reopened: 0, voids: 0 });
  assert.deepEqual(ok0.map(x => x.key), ['days', 'onTime', 'unverified', 'diffs', 'ex49', 'accOverdue', 'reopened', 'voids']);
  assert.ok(ok0.every(x => x.level === 'ok'), JSON.stringify(ok0));
  assert.equal(ok0.find(x => x.key === 'ex49').value, '1,5% (15 000 so‘m / 1 000 000 so‘m; maqsad ≤ 2%)');
  const bad = kpiRows({ days: 6, closed: 5, onTime: 3, unverified: 2, diffDays: 2, shortage: 5000, surplus: 1200, ex49Share: 25, ex49: 50000, exTotal: 200000, accOverdue: { n: 1, sum: 150000 }, reopened: 1, voids: 2 });
  const L = Object.fromEntries(bad.map(x => [x.key, x]));
  assert.deepEqual([L.onTime.level, L.onTime.value, L.unverified.level, L.diffs.value, L.ex49.level, L.accOverdue.value, L.reopened.level, L.voids.level],
    ['warn', '3 / 5', 'warn', '2 ta · kamomad 5 000 so‘m · ortiqcha 1 200 so‘m', 'warn', '1 ta · 150 000 so‘m', 'warn', 'info']);
  const empty = Object.fromEntries(kpiRows({}).map(x => [x.key, x]));
  assert.deepEqual([empty.days.value, empty.onTime.value, empty.ex49.value, empty.ex49.level], ['yo‘q', '–', 'naqd xarajat yo‘q', 'info']);
});

test('avans hisoboti statiyalari: server bergan «advReport» belgisi bo‘yicha (EX, OP-18, OP-24) — OP-17 va ish haqi yo‘q (acc-5)', () => {
  const refs = { articles: [
    { id: 'EX-01', kind: 'EX', nameUz: 'Ish haqi', accountCode: '9410', cashOutAllowed: false, advReport: false },
    { id: 'EX-20', kind: 'EX', nameUz: 'Oziq-ovqat', accountCode: '1010', cashOutAllowed: true, advReport: true },
    { id: 'OP-17', kind: 'OP', nameUz: 'Yetkazib beruvchilar bilan hisob-kitob', accountCode: '6010', cashOutAllowed: true, advReport: false },
    { id: 'OP-18', kind: 'OP', nameUz: 'Asosiy vosita', accountCode: '0820', cashOutAllowed: true, advReport: true },
    { id: 'OP-24', kind: 'OP', nameUz: 'Sotish uchun tovar xaridi', accountCode: '2910', cashOutAllowed: true, advReport: true },
    { id: 'EX-21', kind: 'EX', nameUz: 'Oshxona inventari', accountCode: '1080', cashOutAllowed: true } ] };   // eski javob (belgisiz) — ro‘yxatga kirmaydi
  assert.deepEqual(advArticles(refs).map(a => a.id), ['EX-20', 'OP-18', 'OP-24']);
  assert.deepEqual(advArticles(null), []); assert.deepEqual(advArticles({}), []);
});

test('nazorat ro‘yxati: kassa ishga tushishidan oldingi naqd yozuvlar (crit-1) va kassani to‘xtatish / qayta ishga tushirish (§9)', () => {
  const c = clean();
  c.preLive = { goLive: '2027-01-04', n: 3, in: 500000, out: 120000, items: [{ kind: 'tuition', n: 2, sum: 500000 }, { kind: 'expense', n: 1, sum: 120000 }] };
  let r = by(controlRows(c));
  assert.deepEqual([r.preLive.level, r.preLive.value], ['info', 'o‘quv to‘lovi: 2 ta · 500 000 so‘m; xarajat: 1 ta · 120 000 so‘m']);
  assert.match(r.preLive.hint, /04\.01\.2027/);
  c.paused = { day: '2027-02-01', lastDay: '2027-02-01' };
  r = by(controlRows(c));
  assert.deepEqual([r.restart.level, r.restart.value], ['warn', 'kassa to‘xtatilgan: 01.02.2027 dan (oxirgi kassa kuni 01.02.2027) — naqd pul kassa hujjatisiz yozilmoqda']);
  c.paused = null;
  c.restarts = [{ startDay: '2027-02-03', prevDay: '2027-02-01', prevClosing: 4725000, counted: 4760000, delta: 35000, docNo: 2, started: true,
                  rows: { n: 2, in: 60000, out: 25000, items: [] } }];
  r = by(controlRows(c));
  assert.equal(r.restart.level, 'info');
  assert.equal(r.restart.value, '03.02.2027 dan qayta ishga tushirildi: tizimda 4 725 000 so‘m, sanaldi 4 760 000 so‘m, farq +35 000 so‘m (D-2); '
    + 'to‘xtatilgan davrdagi kassa hujjatisiz naqd: kirim 60 000 so‘m, chiqim 25 000 so‘m (2 ta)');
  c.restarts[0].delta = -1000; c.restarts[0].started = false; c.restarts[0].docNo = null;
  assert.match(by(controlRows(c)).restart.value, /\(hali boshlanmagan\).*farq −1 000 so‘m;/);
  c.restarts[0].delta = 0;   // g9 (g4 qoldig'i): farq 0 — «−0 so‘m» emas
  assert.match(by(controlRows(c)).restart.value, /farq 0 so‘m;/); assert.doesNotMatch(by(controlRows(c)).restart.value, /[−+]0 so‘m/);
  // g4-v1: shu davrda orqa sana bilan kiritilgan yozuvlar alohida; izohlanmagan farq (farq − (kirim − chiqim)) — sariq
  c.restarts = [{ startDay: '2027-01-07', prevDay: '2027-01-05', prevClosing: 1150000, counted: 1230000, delta: 80000, docNo: 2, started: true,
                  rows: { n: 3, in: 100000, out: 20000 }, backdated: { n: 1, in: 0, out: 33000 }, unexplained: 33000 }];
  r = by(controlRows(c));
  assert.equal(r.restart.level, 'warn');
  assert.match(r.restart.value, /kirim 100 000 so‘m, chiqim 20 000 so‘m \(3 ta\); shu davrda orqa sana bilan kiritilgan: kirim 0 so‘m, chiqim 33 000 so‘m \(1 ta\); izohlanmagan farq \+33 000 so‘m — «Q» jurnali bilan tekshiring$/);
  c.restarts[0].unexplained = 0; c.restarts[0].backdated = { n: 0, in: 0, out: 0 };
  r = by(controlRows(c));
  assert.equal(r.restart.level, 'info'); assert.doesNotMatch(r.restart.value, /orqa sana|izohlanmagan/);
  // g4v-3: «ishga tushishdan oldingi» ro'yxat chegarasi — kassa BIRINCHI ishga tushgan kun (qayta ishga tushirilgandan keyin ham);
  //   to'xtatish bo'lgan bo'lsa — to'xtatilgan davr sanalari qaysi qatorda ekani izohda aytiladi
  c.preLive = { goLive: '2027-01-04', to: '2027-01-03', n: 0, in: 0, out: 0, items: [] };
  assert.match(by(controlRows(c)).preLive.hint, /^Sanasi kassa birinchi ishga tushgan kundan \(04\.01\.2027\) oldin,.*; to‘xtatilgan davr sanalari — «Kassani to‘xtatish va qayta ishga tushirish» qatorida$/);
  c.restarts = [];
  assert.doesNotMatch(by(controlRows(c)).preLive.hint, /to‘xtatilgan davr/);
});

test('eskirgan qayta ishga tushirish sanashi (g4v-2): sanashdan keyin kiritilgan naqd yozuvlar — qayta sanash kerak', () => {
  const rs = { day: '2027-01-07', amount: 1100000, prevClosing: 1100000, delta: 0, countedAt: '2027-01-06T04:00:00Z', stale: { n: 1, in: 7000, out: 0 } };
  let t = restartStaleTxt(rs, true, '2027-01-06', false);
  assert.match(t, /^Qayta ishga tushirish sanashidan \(06\.01\.2027 09:00\) keyin kassa hujjatisiz 1 ta naqd yozuv kiritilgan \(kirim 7 000 so‘m, chiqim 0 so‘m\) — ular komissiya sanagan summaga kirmagan\. Birinchi kassa kuni ochilmaydi: /);
  assert.match(t, /«Qayta ishga tushirish» qoldig‘ini qayta kiriting \(avvalgi dalolatnoma bekor bo‘ladi\)\.$/);
  // qayta ishga tushirish kuni o'tgan (kassa ishga tushadigan kunda, birinchi kun ochilmagan) — avval sanani bo'shatish kerak
  assert.match(restartStaleTxt(rs, true, '2027-01-08', false), /kuni o‘tgan — avval «⚙ Sozlamalar»da ishga tushadigan kunni bo‘shating/);
  assert.doesNotMatch(restartStaleTxt(rs, true, '2027-01-08', true), /bo‘shating/);   // to'xtatilgan kassada — to'g'ridan-to'g'ri qayta sanash
  assert.match(restartStaleTxt(rs, false, '2027-01-06', false), /Direktor komissiya bilan pulni qayta sanab, qoldiqni qayta kiritadi\.$/);
});

test('ishga tushadigan kun o‘zgarishi (ui-5): to‘xtatish, qayta ishga tushirish, ishga tushirish — har biri o‘z tasdig‘i bilan', () => {
  const live = { started: true, pausedAt: null, restart: null };
  assert.equal(goLiveConfirm('2027-01-04', '2027-01-04', '2027-01-10', live).kind, 'none');
  // ishlagan kassa: sanani bo'shatish yoki surish — to'xtatish (oqibatlari yozilgan, ishga tushirish tasdig'idan boshqa matn)
  let g = goLiveConfirm('2027-01-04', null, '2027-01-10', live);
  assert.equal(g.kind, 'stop');
  assert.match(g.text, /KASSANI TO‘XTATISH/); assert.match(g.text, /kirim orderisiz va fiskal chek raqamisiz/); assert.match(g.text, /«Q» blankalari/);
  assert.match(g.text, /komissiya sanashi/); assert.match(g.text, /ishga-tushirish §9/); assert.doesNotMatch(g.text, /ishga tushsinmi/);
  g = goLiveConfirm('2027-01-04', '2027-02-01', '2027-01-10', live);
  assert.equal(g.kind, 'stop'); assert.match(g.text, /keyinga surish/); assert.match(g.text, /01\.02\.2027 — faqat rejalashtirilgan kun/);
  // hali kelmagan sana yoki kassa ishlamagan — oddiy ishga tushirish; bo'shatish — tasdiqsiz
  assert.equal(goLiveConfirm('2027-01-20', '2027-01-25', '2027-01-10', live).kind, 'launch');
  // g4-v1 (a): kelgan sana, kassa kuni hali ochilmagan — ishga tushirish tasdig'i emas, o'z «to'xtatish» uslubidagi tasdig'i
  g = goLiveConfirm('2027-01-04', '2027-02-01', '2027-01-10', { started: false });
  assert.equal(g.kind, 'stop'); assert.match(g.text, /KASSANI ISHGA TUSHIRISH SURILADI/); assert.match(g.text, /01\.02\.2027 gacha/);
  assert.match(g.text, /kirim orderisiz va fiskal chek raqamisiz/); assert.match(g.text, /«Boshlang‘ich qoldiq» yangi kun bilan qayta kiritiladi/);
  assert.doesNotMatch(g.text, /ishga tushsinmi/);
  g = goLiveConfirm('2027-01-04', null, '2027-01-10', { started: false });
  assert.equal(g.kind, 'stop'); assert.match(g.text, /BEKOR QILINADI/); assert.match(g.text, /Ishga tushirish bekor qilinsinmi\?$/);
  assert.equal(goLiveConfirm('2027-01-10', '2027-01-08', '2027-01-10', { started: false }).kind, 'launch');   // oldinga surish — ishga tushirish
  assert.equal(goLiveConfirm('2027-01-20', null, '2027-01-10', live).kind, 'none');
  assert.match(goLiveConfirm(null, '2027-01-04', '2027-01-03', {}).text, /^Kassa 04\.01\.2027 dan ishga tushsinmi\?/);
  // to'xtatilgan kassa: avval qayta ishga tushirish qoldig'i; sana — faqat o'sha kun
  const paused = { started: true, pausedAt: '2027-02-01T05:00:00Z', restart: null };
  assert.equal(goLiveConfirm(null, '2027-02-03', '2027-02-02', paused).kind, 'block');
  assert.equal(goLiveConfirm(null, null, '2027-02-02', paused).kind, 'none');
  const ready = Object.assign({}, paused, { restart: { day: '2027-02-03', amount: 4760000, prevClosing: 4725000, delta: 35000, docNo: 2 } });
  assert.deepEqual([goLiveConfirm(null, '2027-02-04', '2027-02-02', ready).kind, goLiveConfirm(null, '2027-02-04', '2027-02-02', ready).text.slice(0, 40)],
    ['block', 'Qayta ishga tushirish kuni — 03.02.2027:']);
  g = goLiveConfirm(null, '2027-02-03', '2027-02-02', ready);
  assert.equal(g.kind, 'relaunch'); assert.match(g.text, /QAYTA ishga tushsinmi/); assert.match(g.text, /4 760 000 so‘m.*farq \+35 000 so‘m — dalolatnoma D-2/);
  // g9 (g4 qoldig'i): komissiya tizimdagi qoldiqni sanagan (farq 0, dalolatnoma yo'q) — «farq 0 so‘m», «−0» emas
  g = goLiveConfirm(null, '2027-02-03', '2027-02-02', Object.assign({}, paused, { restart: { day: '2027-02-03', amount: 4725000, prevClosing: 4725000, delta: 0, docNo: null } }));
  assert.match(g.text, /farq 0 so‘m\)/); assert.doesNotMatch(g.text, /−0/);
  // tayyorlangan (hali boshlanmagan) qayta ishga tushirishni bekor qilish — kassa to'xtatilgan holatga qaytadi
  const pending = { started: true, pausedAt: null, restart: ready.restart };
  assert.equal(goLiveConfirm('2027-02-03', null, '2027-02-02', pending).kind, 'stop');
  assert.equal(goLiveConfirm('2027-02-03', '2027-02-05', '2027-02-02', pending).kind, 'block');
  // (b): ishga tushadigan kun allaqachon qayta ishga tushirish kunida — boshqa kun uchun avval sanani bo'shatish kerakligi aytiladi;
  //   to'xtatilgan kassada esa — to'g'ridan-to'g'ri qayta sanash
  assert.match(goLiveConfirm('2027-02-03', '2027-02-05', '2027-02-02', pending).text, /avval ishga tushadigan kunni bo‘shating \(kassa yana to‘xtatiladi\), keyin «Qayta ishga tushirish»/);
  assert.doesNotMatch(goLiveConfirm(null, '2027-02-04', '2027-02-02', ready).text, /bo‘shating/);
  // g4b-v1 (ishga-tushirish §9 (1)): oxirgi yopilgan kun qurilma navbatidagi hali o'tkazilmagan yozuvlar bilan — to'xtatish tasdig'i emas,
  //   tushuntirish bilan to'siq (server ham rad etadi — kassa:rollback_pending); navbat yuborilib kun qayta yopilgach — oddiy to'xtatish
  const lastPend = { day: '2027-01-09', status: 'closed', pendingCount: 1, pendingSum: 5000 };
  g = goLiveConfirm('2027-01-04', null, '2027-01-10', live, lastPend);
  assert.equal(g.kind, 'block');
  assert.match(g.text, /^Kassani to‘xtatib bo‘lmaydi: oxirgi kassa kuni \(09\.01\.2027\) qurilma navbatidagi hali o‘tkazilmagan 1 ta yozuv \(5 000 so‘m\) bilan yopilgan — /);
  assert.match(g.text, /kunni qayta oching, qurilmalar navbati o‘tgach kunni qayta sanab yoping.*keyin kassani to‘xtating \(ishga-tushirish §9\)\.$/);
  assert.equal(goLiveConfirm('2027-01-04', '2027-02-01', '2027-01-10', live, lastPend).kind, 'block');   // surish ham — to'xtatish
  g = goLiveConfirm('2027-01-04', null, '2027-01-10', live, Object.assign({}, lastPend, { pendingCount: 0, pendingSum: 0 }));
  assert.equal(g.kind, 'stop'); assert.match(g.text, /qurilma navbatida qolgan \(«hali o‘tkazilmagan»\) yozuvlar bilan yopilgan oxirgi kun/);
  // (hali boshlanmagan qayta ishga tushirishni bekor qilish va kelmagan sana — bu to'siq yo'q)
  assert.equal(goLiveConfirm('2027-02-03', null, '2027-02-02', pending, lastPend).kind, 'stop');
  assert.equal(goLiveConfirm('2027-01-20', '2027-01-25', '2027-01-10', live, lastPend).kind, 'launch');
});

test('vazifalar ajratilishi — RP-06: Z yopilgandan keyin o‘zgartirilgan kunlar (crit-4), kontragent turi o‘zgarishlari va tasdiqlash tugmalari (sec-3)', () => {
  const c = clean();
  c.zChanged30 = [{ day: '2027-01-05', status: 'closed', n: 2, at: '2027-01-06T04:00:00Z', byName: 'Sinov Moliyachi' }, { day: '2027-01-04', status: 'verified', n: 1, byName: 'Sinov Kassir' }];
  c.cpKinds30 = [{ id: 'cp1', name: 'Alfa Qurilish MChJ', from: 'supplier', to: 'person', byName: 'Sinov Moliyachi', at: '2027-01-05T20:30:00Z', confirmed: false },
                 { id: 'cp2', name: 'Beta Savdo', from: null, to: 'other', byName: 'Sinov Kassir', at: '2027-01-06T05:00:00Z', confirmed: true, confirmedByName: 'Sinov Buxgalter', confirmedAt: '2027-01-06T06:00:00Z' },
                 { id: 'cp3', name: 'Gamma MChJ', from: 'person', to: 'org', byName: null, at: '2027-01-06T05:00:00Z', confirmed: false }];
  c.cpUnconfirmed = [{ id: 'cp1', name: 'Alfa Qurilish MChJ', kind: 'person', stir: '301234567' }];
  const r = by(controlRows(c));
  assert.deepEqual([r.zChanged.level, r.zChanged.value], ['warn', '05.01.2027: 2 marta, oxirgisi — Sinov Moliyachi; 04.01.2027: 1 marta, oxirgisi — Sinov Kassir (tekshirilgan)']);
  assert.match(r.zChanged.hint, /Z ni o‘zgartirgan xodim tekshira olmaydi/);
  assert.equal(r.cpKinds.level, 'info');
  // vaqt — Toshkent bo'yicha (20:30 UTC = ertasi kun 01:30)
  assert.equal(r.cpKinds.value, 'Alfa Qurilish MChJ: Yetkazib beruvchi → Jismoniy shaxs (Sinov Moliyachi, 06.01.2027, tasdiqlanmagan); '
    + 'Beta Savdo: yangi → Boshqa (Sinov Kassir, 06.01.2027, tasdiqladi: Sinov Buxgalter); Gamma MChJ: Jismoniy shaxs → Tashkilot (tizim, 06.01.2027); turi tasdiqlanmagan: 1 ta — Alfa Qurilish MChJ');
  assert.deepEqual(r.cpKinds.acts, [{ id: 'cp1', kind: 'person', name: 'Alfa Qurilish MChJ' }]);
  assert.ok(controlRows(clean()).every(x => !(x.acts || []).length), 'toza holatda tasdiqlash tugmasi yo‘q');
  c.isTest = true; c.reconcile = { live: false, total: 0 };
  const t = by(controlRows(c));
  assert.ok(!t.zChanged && t.cpKinds, 'sinov kassasida Z qatori yo‘q, kontragent turi (umumiy ma’lumotnoma) — bor');
});

test('kontragent turi (sec-3): yuridik shaxs belgisi server qoidasidan, tasdiqlanmagan «jismoniy shaxs» / «boshqa» — yuridik shaxs', () => {
  assert.equal(cpIsOrg({ kind: 'person', confirmed: false, org: true }), true);
  assert.equal(cpIsOrg({ kind: 'person', confirmed: true, org: false }), false);
  assert.equal(cpIsOrg({ kind: 'supplier', org: true }), true);
  // eski javob («org» yo'q) — tur bo'yicha: tasdiqlanmagan jismoniy shaxs ham yuridik shaxs; bank / ta'sischi — yo'q
  assert.deepEqual([{ kind: 'org' }, { kind: 'other', confirmed: false }, { kind: 'person' }, { kind: 'bank' }, { kind: 'founder', confirmed: false }].map(cpIsOrg), [true, true, false, false, false]);
  assert.equal(cpIsOrg(null), false);
  assert.deepEqual([cpUnconfirmed({ kind: 'person', confirmed: false }), cpUnconfirmed({ kind: 'supplier', confirmed: false }), cpUnconfirmed({ kind: 'other', confirmed: true })], [true, false, false]);
  assert.equal(cpLabel({ name: 'Beta Qurilish MChJ', stir: '309876543', kind: 'person', confirmed: false }), 'Beta Qurilish MChJ · STIR 309876543 · turi tasdiqlanmagan');
  assert.equal(cpLabel({ name: 'Sinov Bank', kind: 'bank', confirmed: false }), 'Sinov Bank');
  assert.equal(cpLabel({ name: 'Sinov YaTT', kind: 'person', confirmed: true }), 'Sinov YaTT');
});

test('vazifalar ajratilishi (sec-1, sec-5): tasdiqlash va pul berish tugmalari — o‘zi so‘ragan, o‘z kartasiga, o‘zi tasdiqlagan', () => {
  const fm = { uid: 'U_FM', list2: true, cards: ['staff:st2', 'teachers:tch5'] }, acc = { uid: 'U_ACC', list2: true, cards: [] };
  const d = { status: 'draft', needsList2: true, approvedBy: null, requestedBy: 'U_KAS', partyType: 'employee', partyId: 'staff:st2' };
  assert.deepEqual([canApproveList2(d, fm), canApproveList2(d, acc)], [false, true], 'o‘z kartasiga — boshqa 2-ro‘yxat xodimi tasdiqlaydi');
  assert.equal(canApproveList2(Object.assign({}, d, { partyId: 'teachers:tch5' }), fm), false, 'ikkinchi lavozim kartasi ham o‘ziniki');
  assert.equal(canApproveList2(Object.assign({}, d, { partyId: 'staff:st9' }), fm), true);
  assert.equal(canApproveList2(Object.assign({}, d, { requestedBy: 'U_ACC' }), acc), false, 'o‘zi so‘ragan (CT-07)');
  assert.equal(canApproveList2(Object.assign({}, d, { partyType: 'counterparty', partyId: 'staff:st2' }), fm), true, 'faqat xodim tomoni (kontragent kaliti — karta emas)');
  assert.equal(canApproveList2(Object.assign({}, d, { approvedBy: 'U_ACC' }), fm), false);
  // Direktor 2-ro'yxat bosqichini faqat 2-ro'yxat xodimiga beriladigan pulda imzolaydi (me.l2Cards)
  const dir = { uid: 'U_DIR', director: true, l2Cards: ['staff:st2', 'staff:st3'] };
  assert.equal(canApproveList2(d, { uid: 'U_DIR', director: true }), false, 'Direktor — o‘z bosqichida');
  assert.deepEqual([canApproveList2(d, dir), canApproveList2(Object.assign({}, d, { partyId: 'staff:st1' }), dir)], [true, false], 'pul oluvchi 2-ro‘yxat xodimi — Direktor imzolaydi');
  assert.equal(canApproveList2(Object.assign({}, d, { requestedBy: 'U_DIR' }), dir), false, 'Direktor o‘zi so‘ragan (CT-07)');
  assert.equal(canApproveList2(Object.assign({}, d, { partyType: 'counterparty' }), dir), false);
  // So'rovni 2-ro'yxatdagi yagona faol xodim yozgan (me.l2Solo) — tasdiqlaydigan boshqasi yo'q: Direktor; o'zi — yo'q, Direktor kartasiga — yo'q
  const solo = { uid: 'U_DIR', director: true, cards: ['staff:st7'], l2Cards: [], l2Solo: 'U_FM' }, sd = Object.assign({}, d, { requestedBy: 'U_FM', partyType: 'counterparty', partyId: 'cp1' });
  assert.deepEqual([canApproveList2(sd, solo), canApproveDoc(sd, solo), canApproveList2(sd, fm)], [true, true, false]);
  assert.equal(canApproveList2(sd, Object.assign({}, solo, { l2Solo: null })), false, 'boshqa 2-ro‘yxat xodimi bor (yoki eski server) — avvalgidek');
  assert.equal(canApproveList2(Object.assign({}, sd, { requestedBy: 'U_KAS' }), solo), false, 'kassir so‘rovi — Moliya menejeri tasdiqlaydi');
  assert.equal(canApproveList2(Object.assign({}, sd, { partyType: 'employee', partyId: 'staff:st7' }), solo), false, 'Direktorning o‘z kartasiga');
  const fmk = { uid: 'U_FMK', list2: true, operator: true }, kas = { uid: 'U_KAS', operator: true };
  const a = { status: 'approved', approvedBy: 'U_FMK', op: 'out_expense', sourceTable: null };
  assert.deepEqual([canPayDoc(a, fmk), canPayDoc(a, kas), canPayDoc(a, { uid: 'U_DIR', director: true })], [false, true, true]);
  assert.equal(canPayDoc(Object.assign({}, a, { status: 'draft' }), kas), false);
  assert.equal(canPayDoc(Object.assign({}, a, { sourceTable: 'salary_payments', op: 'out_salary' }), kas), false, 'boshqa bo‘limdan yozilgan');
  assert.equal(canPayDoc(Object.assign({}, a, { sourceTable: 'refunds', op: 'out_refund' }), kas), true, 'tasdiqlangan qaytarish');
});

test('g11 (sec-1): pul berish tugmasi — yolg‘iz tasdiqlagan (qaytarish, ta’sischi mablag‘i) va Direktorning o‘z kartasi; kassir o‘z avansini beradi', () => {
  const dir = { uid: 'U_DIR', director: true, cards: ['staff:st_dir'] }, kas = { uid: 'U_KAS', operator: true, cards: ['staff:st_kas'] };
  const ref = { status: 'approved', op: 'out_refund', form: 'KO2', sourceTable: 'refunds', approvedBy: null, dirApprovedBy: 'U_DIR', partyType: 'student', partyId: 'T-1' };
  assert.deepEqual([canPayDoc(ref, dir), canPayDoc(ref, kas)], [false, true], 'qaytarishni so‘ragan (= tasdiqlagan) Direktor bermaydi — kassir beradi');
  const fund = { status: 'approved', op: 'in_funding', form: 'KO1', sourceTable: null, approvedBy: null, dirApprovedBy: 'U_DIR', partyType: 'founder', partyId: 'cp_fnd' };
  assert.deepEqual([canPayDoc(fund, dir), canPayDoc(fund, kas)], [false, true], 'yolg‘iz tasdiqlagan kirim — kassir qabul qiladi');
  assert.equal(canPayDoc(Object.assign({}, ref, { dirApprovedBy: 'U_DIR2' }), dir), true, 'boshqa Direktor tasdiqlagan — favqulodda beradi');
  const own = { status: 'approved', op: 'out_handover', form: 'KO2', sourceTable: null, approvedBy: 'U_FM', dirApprovedBy: 'U_DIR', partyType: 'employee', partyId: 'staff:st_dir' };
  assert.deepEqual([canPayDoc(own, dir), canPayDoc(own, kas)], [false, true], 'Direktorning o‘z kartasiga (FD-48) — kassir beradi');
  assert.equal(canPayDoc(Object.assign({}, own, { op: 'out_accountable', dirApprovedBy: null }), dir), false, 'o‘ziga hisobdorga avans ham');
  assert.equal(canPayDoc(Object.assign({}, own, { partyId: 'staff:st9' }), dir), true, 'uchinchi shaxsga 2-ro‘yxat tasdiqlagan — Direktor favqulodda beradi');
  assert.equal(canPayDoc(Object.assign({}, own, { partyType: 'founder', partyId: 'staff:st_dir' }), dir), true, 'faqat xodim tomoni (kalit tasodifan bir xil)');
  assert.equal(canPayDoc(Object.assign({}, own, { form: 'KO1', op: 'in_acc_return' }), dir), true, 'xodimdan kirim (KO-1) — qoida faqat chiqimga');
  assert.equal(canPayDoc(own, { uid: 'U_DIR', director: true }), true, 'eski server (me.cards yo‘q) — server baribir rad etadi');
  const adv = { status: 'approved', op: 'out_advance', form: 'KO2', sourceTable: null, approvedBy: 'U_FM', partyType: 'employee', partyId: 'staff:st_kas' };
  assert.equal(canPayDoc(adv, kas), true, 'kassir o‘ziga boshqa xodim tasdiqlagan avansni o‘zi beradi (2-ro‘yxat tasdig‘i, kunni boshqa xodim tekshiradi)');
  assert.equal(canPayDoc(Object.assign({}, adv, { approvedBy: 'U_KAS' }), kas), false, 'o‘zi tasdiqlagan — yo‘q (sec-5)');
});

// ---------------------------------------------------------------- ko'rik 6-guruhi (sec-2, state-6, sec-4, acc-6)
test('kassa egasi va komissiya (sec-2): egasi bo‘lmagan kassir, Direktor, Moliya menejeri — kassir o‘rniga', () => {
  const kas = { uid: 'u_kas', operator: true }, kas2 = { uid: 'u_kas2', operator: true }, dir = { uid: 'u_dir', director: true }, fm = { uid: 'u_fm', list2: true };
  assert.deepEqual([deskHolder({ cashierUid: 'u_kas' }, kas2), deskHolder({ cashierUid: null }, kas), deskHolder({ cashierUid: null }, dir), deskHolder(null, kas)],
    ['u_kas', 'u_kas', null, 'u_kas'], 'egasi aniqlanmagan kunda kassa operatori — o‘zi');
  assert.deepEqual([needCommission({ cashierUid: 'u_kas' }, kas), needCommission({ cashierUid: 'u_kas' }, kas2), needCommission({ cashierUid: null }, kas2),
    needCommission({ cashierUid: 'u_kas' }, dir), needCommission({ cashierUid: null }, fm), needCommission({}, null)],
    [false, true, false, true, true, true]);
});

test('kutilayotgan smena topshirish (state-6): qabul qiluvchi qabul qiladi / rad etadi, topshiruvchi va Direktor bekor qiladi', () => {
  const h = { id: 'ho_1', status: 'pending', fromUid: 'u_kas', toUid: 'u_kas2', byUid: 'u_kas' };
  assert.deepEqual(handoverRole(h, { uid: 'u_kas2', operator: true }), { receiver: true, giver: false, canAccept: true, canCancel: true });
  assert.deepEqual(handoverRole(h, { uid: 'u_kas', operator: true }), { receiver: false, giver: true, canAccept: false, canCancel: true });
  assert.deepEqual(handoverRole(h, { uid: 'u_dir', director: true }), { receiver: false, giver: false, canAccept: false, canCancel: true });
  assert.deepEqual(handoverRole(h, { uid: 'u_tre', operator: true }), { receiver: false, giver: false, canAccept: false, canCancel: false }, 'ishtirok etmagan kassir — hech narsa');
  // kassir o'rniga (komissiya bilan) yozilgan: yozgan xodim ham bekor qila oladi
  assert.equal(handoverRole(Object.assign({}, h, { byUid: 'u_tre' }), { uid: 'u_tre', operator: true }).canCancel, true);
  assert.deepEqual(handoverRole(Object.assign({}, h, { status: 'accepted' }), { uid: 'u_kas2', operator: true }), { receiver: false, canAccept: false, canCancel: false });
  assert.deepEqual(handoverRole(null, { uid: 'u_kas2' }), { receiver: false, canAccept: false, canCancel: false });
});

test('kun farqi (acc-6): smena topshirishdagi farqlar yopish farqi yonida; nazorat ro‘yxati va KPI', () => {
  assert.equal(diffText(-5000, []), '−5 000 so‘m', 'smena farqi yo‘q — avvalgidek');
  assert.equal(diffText(1200), '+1 200 so‘m');
  assert.equal(diffText(-2000, [5000, 0]), 'yopishda −2 000 so‘m, smenada +5 000 so‘m');
  assert.equal(diffText(0, [-7000]), 'smenada −7 000 so‘m', 'ochiq yoki farqsiz yopilgan kunda — faqat smena farqi');
  const c = clean();
  c.diffs30 = [{ day: '2027-01-04', diff: -5000, handover: [] }, { day: '2027-01-06', diff: -2000, handover: [5000] }, { day: '2027-01-07', diff: 0, handover: [-7000] }];
  const r = by(controlRows(c));
  assert.deepEqual([r.diffs.level, r.diffs.value], ['warn', '04.01.2027: −5 000 so‘m; 06.01.2027: yopishda −2 000 so‘m, smenada +5 000 so‘m; 07.01.2027: smenada −7 000 so‘m']);
  assert.match(r.diffs.hint, /smena topshirish/);
  const k = Object.fromEntries(kpiRows({ days: 2, closed: 2, onTime: 2, diffDays: 2, shortage: 2000, surplus: 5000, handoverDiffs: 1 }).map(x => [x.key, x]));
  assert.equal(k.diffs.value, '2 ta · kamomad 2 000 so‘m · ortiqcha 5 000 so‘m (smena topshirishda: 1 ta)');
});

test('nazorat ro‘yxati (sec-4): xodim kartasiga bog‘lanmagan kassa hisoblari — «diqqat», ism va lavozim', () => {
  const c = clean();
  c.unlinkedUsers = [{ uid: 'U_HRK', name: 'Sinov HR', role: 'hr', kassir: true }, { uid: 'U_TRE', name: 'U_TRE', role: 'treasurer', kassir: false }];
  const r = by(controlRows(c));
  assert.deepEqual([r.unlinked.level, r.unlinked.value], ['warn', 'Sinov HR (hr + kassir), U_TRE (g‘aznachi)']);
  assert.match(r.unlinked.hint, /Foydalanuvchilar/);
  assert.equal(by(controlRows(clean())).unlinked.value, 'yo‘q');
});

// ---------------------------------------------------------------- ko'rik 6b-guruhi (g6v-1, g6v-2, g6v-3)
test('smena topshirishda sanalgan order (g6v-2): kassir bekor qilmaydi, 2-ro‘yxat va Direktor — bekor qiladi; boshqa qoidalar avvalgidek', () => {
  const od = { id: 'cd_main_2028-01-13', status: 'open', countedKo1: 7, countedKo2: 3 };
  const kas = { uid: 'u_kas', operator: true }, fm = { uid: 'u_fm', list2: true }, dir = { uid: 'u_dir', director: true };
  const k1 = no => ({ id: 'd' + no, form: 'KO1', no, status: 'posted', postedBy: 'u_kas', isSystem: false, sourceTable: null, op: 'in_bank' });
  assert.deepEqual([countedAtHandover(k1(7), od), countedAtHandover(k1(8), od), countedAtHandover(Object.assign(k1(3), { form: 'KO2' }), od),
    countedAtHandover(Object.assign(k1(4), { form: 'KO2' }), od)], [true, false, true, false], 'raqam — topshirish yozilgan paytdagi eng katta raqamgacha');
  assert.equal(countedAtHandover(k1(1), { id: 'x', countedKo1: null, countedKo2: null }), false, 'qabul qilingan topshirish yo‘q');
  assert.equal(countedAtHandover(k1(5), null), false);
  assert.deepEqual([canVoidDoc(k1(7), kas, od), canVoidDoc(k1(8), kas, od)], [false, true], 'kassir: sanalgani — yo‘q, keyingisi — o‘zi o‘tkazgan bo‘lsa, bor');
  assert.deepEqual([canVoidDoc(k1(7), fm, od), canVoidDoc(k1(7), dir, od)], [true, true], '2-ro‘yxat va Direktor — sanalganini ham');
  assert.equal(canVoidDoc(Object.assign(k1(8), { postedBy: 'u_kas2' }), kas, od), false, 'kassir boshqa kassir orderini bekor qilmaydi');
  assert.equal(canVoidDoc(Object.assign(k1(8), { isSystem: true }), dir, od), false, 'tizim hujjati (sanash farqi) — hech kim');
  assert.equal(canVoidDoc(Object.assign(k1(8), { sourceTable: 'refunds', op: 'out_refund' }), dir, od), false, 'qaytarish orderi — yo‘q');
  assert.equal(canVoidDoc(Object.assign(k1(8), { sourceTable: 'payments', op: 'in_tuition' }), kas, od), true, 'naqd o‘quv to‘lovi — bor');
  assert.deepEqual([canVoidDoc(Object.assign(k1(8), { status: 'void' }), dir, od), canVoidDoc(k1(8), kas, null)], [false, false], 'bekor qilingan / ochiq kun yo‘q');
  assert.equal(canVoidDoc(k1(7), kas, { id: 'x' }), true, 'eski server (countedKo1 yo‘q) — avvalgidek, server baribir tekshiradi');
});

test('kamomad qarori (g6v-3): nega standart javobgar yo‘q — server matni (defaultWhy), eski serverda — avvalgi matn', () => {
  assert.equal(shortageWhy({ defaultParty: 'staff:st1', defaultWhy: null }), '', 'standart javobgar bor — matn yo‘q');
  assert.equal(shortageWhy({ cashierUid: 'u_kas', countedBy: 'u_kas', defaultParty: null,
    defaultWhy: 'Shu kuni kassa egasidan boshqa xodim ham kassa orderini o\'tkazgan yoki bekor qilgan: Sinov Direktor' }),
    'Shu kuni kassa egasidan boshqa xodim ham kassa orderini o\'tkazgan yoki bekor qilgan: Sinov Direktor');
  assert.equal(shortageWhy({ cashierUid: 'u_kas', defaultParty: null, defaultWhy: 'Eski hujjat: pulni kim sanagani yozilmagan' }), 'Eski hujjat: pulni kim sanagani yozilmagan');
  // eski server (defaultWhy yo'q) — sahifaning avvalgi matni
  assert.equal(shortageWhy({ cashierUid: null, countedBy: 'u_dir' }), 'Kassa egasi (kun kassiri) aniqlanmagan');
  assert.equal(shortageWhy({ cashierUid: 'u_kas', countedBy: 'u_kas2' }), 'Pulni kassa egasining o‘zi sanamagan (kassir o‘rniga sanalgan)');
  assert.equal(shortageWhy({ cashierUid: 'u_kas', countedBy: 'u_kas' }), 'Kassir hisobi xodim kartasiga bog‘lanmagan');
  assert.equal(shortageWhy(null), '');
});

// ---------------------------------------------------------------- ko'rik 7-guruhi (state-2, state-3, state-8, crit-3)
test('kunni yopish / smena (state-2): qurilma navbati yozuvlari kaliti va summasi bilan; noto‘g‘ri / takror kalit tashlanadi; eski sahifa belgisi', () => {
  const ob = { count: 4, sum: 95000, refs: [{ ref: 'man_1731000000000_ab3de', amount: 50000 }, { ref: 'man_1731000000001_xx', amount: 30000.5 },
    { ref: 'man_1731000000000_ab3de', amount: 50000 }, { ref: 'ks-abc', amount: 1000 }, { ref: 'man_1731000000002_zz', amount: 0 }] };
  assert.deepEqual(outboxRefs(ob), { refs: [{ ref: 'man_1731000000000_ab3de', amount: 50000 }, { ref: 'man_1731000000001_xx', amount: 30000.5 }], count: 2, sum: 80000.5, old: false });
  assert.deepEqual(outboxRefs({ count: 0, sum: 0, refs: [] }), { refs: [], count: 0, sum: 0, old: false });
  assert.equal(outboxRefs({ count: 2, sum: 7000 }).old, true, 'eski admin.html (kalitlarsiz) — sahifani yangilash');
  assert.deepEqual(outboxRefs(null), { refs: [], count: 0, sum: 0, old: false });
});

test('«Q» blankalari (crit-3): soni, summasi va raqamlari birga; hammasi bo‘sh — yo‘q', () => {
  assert.deepEqual(paperRead('', '', ''), {});
  assert.deepEqual(paperRead(null, undefined, '  '), {});
  assert.deepEqual(paperRead('1', '700 000', 'Q-0012'), { paper: { count: 1, sum: 700000, nos: 'Q-0012' } });
  for (const [c, s, n] of [['1', '700 000', ''], ['', '700000', 'Q-0012'], ['2', '', 'Q-1, Q-2'], ['0', '5000', 'Q-3']]) {
    assert.deepEqual(paperRead(c, s, n), { err: '«Q» blankalari: soni, summasi va raqamlari birga kiritiladi' }, `${c}/${s}/${n}`);
  }
});

test('yopish / smena natijasi (state-2): server hisoblagan farq va ayirilmagan (allaqachon o‘tgan) navbat yozuvlari', () => {
  assert.equal(countResultText({ diff: 0, ignoredRefs: [] }), 'farq yo‘q');
  assert.equal(countResultText({ diff: -50000, ignoredRefs: ['man_1_abc'] }), 'KAMOMAD 50 000 so‘m · navbatdagi 1 ta yozuv allaqachon o‘tgan edi — ayirilmadi');
  assert.equal(countResultText({ diff: 1200.5 }), 'ORTIQCHA 1 200,50 so‘m');
  assert.equal(countResultText({ dup: true, day: { diff: -700 } }), 'KAMOMAD 700 so‘m', 'takror javobda — kun farqi');
  assert.equal(countResultText(null), 'farq yo‘q');
});

test('hali bog‘lanmagan yozuvlar (state-2, crit-3): kun javobidagi pendingOpen matni', () => {
  assert.equal(pendingText({ n: 1, sum: 30000, paperCount: 0, paperSum: 0, paperNos: '' }), 'qurilma navbatidagi 1 ta yozuvning (30 000 so‘m) kirim orderi hali kelmagan');
  assert.equal(pendingText({ n: 0, sum: 0, paperCount: 1, paperSum: 700000, paperNos: 'Q-0012' }), '«Q» blankalari — 1 ta, 700 000 so‘m (№: Q-0012)');
  assert.equal(pendingText({ n: 2, sum: 5000, paperCount: 1, paperSum: 100, paperNos: '' }),
    'qurilma navbatidagi 2 ta yozuvning (5 000 so‘m) kirim orderi hali kelmagan; «Q» blankalari — 1 ta, 100 so‘m');
  assert.equal(pendingText({ n: 0, sum: 0, paperCount: 0 }), '');
  assert.equal(pendingText(null), '');
});

test('nazorat ro‘yxati (state-2, crit-3): hali kelmagan yozuvlar — «diqqat», kun bo‘yicha (tekshirilgan kun belgisi bilan)', () => {
  const c = clean();
  c.pendingOpen = [{ day: '2027-03-03', status: 'verified', n: 1, sum: 30000, refs: [{ ref: 'man_x_1', amount: 30000 }], paperCount: 0, paperSum: 0, paperNos: '' },
    { day: '2027-04-05', status: 'closed', n: 0, sum: 0, refs: [], paperCount: 1, paperSum: 700000, paperNos: 'Q-0012' }];
  const r = by(controlRows(c));
  assert.equal(r.pending.level, 'warn');
  assert.equal(r.pending.value, '03.03.2027 (tekshirilgan): qurilma navbatidagi 1 ta yozuvning (30 000 so‘m) kirim orderi hali kelmagan; 05.04.2027: «Q» blankalari — 1 ta, 700 000 so‘m (№: Q-0012)');
  assert.match(r.pending.hint, /48 soat/);
  assert.deepEqual([by(controlRows(clean())).pending.level, by(controlRows(clean())).pending.value], ['ok', 'yo‘q']);
});

test('kassani to‘xtatish (state-2, crit-3): oxirgi kun kech kirim orderi hali kelmagan navbat yozuvlari yoki «Q» blankalari bilan — to‘siq; kelganidan keyin — to‘xtatish', () => {
  const live = { started: true };
  const day = po => ({ day: '2027-01-09', status: 'closed', pendingCount: 2, pendingSum: 9000, pendingOpen: po });
  let g = goLiveConfirm('2027-01-04', null, '2027-01-10', live, day({ n: 1, sum: 5000, paperCount: 0, paperSum: 0 }));
  assert.equal(g.kind, 'block');
  assert.match(g.text, /^Kassani to‘xtatib bo‘lmaydi: oxirgi kassa kuni \(09\.01\.2027\) qurilma navbatidagi hali o‘tkazilmagan 1 ta yozuv \(5 000 so‘m\) bilan yopilgan — /);
  g = goLiveConfirm('2027-01-04', null, '2027-01-10', live, day({ n: 1, sum: 5000, paperCount: 1, paperSum: 4000 }));
  assert.match(g.text, /1 ta yozuv \(5 000 so‘m\) va hali kiritilmagan «Q» blankalari \(1 ta, 4 000 so‘m\) bilan yopilgan/);
  g = goLiveConfirm('2027-01-04', null, '2027-01-10', live, day({ n: 0, sum: 0, paperCount: 2, paperSum: 9000 }));
  assert.equal(g.kind, 'block');
  assert.match(g.text, /server ishlamagan paytdagi hali kiritilmagan «Q» blankalari \(2 ta, 9 000 so‘m\).*Avval «Q» yozuvlarini kiriting/);
  // navbat yozuvlari kelgan (bog'langan) — pendingCount saqlansa ham to'xtatish mumkin
  assert.equal(goLiveConfirm('2027-01-04', null, '2027-01-10', live, day({ n: 0, sum: 0, paperCount: 0, paperSum: 0 })).kind, 'stop');
});

// admin.html qurilma navbati (to'lov outbox'i) — OUTBOX-CLASS bloki (sof funksiyalar) faylning o'zidan olinadi
const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const obBlock = (() => { const a = ADM.indexOf('// OUTBOX-CLASS:BEGIN'), b = ADM.indexOf('// OUTBOX-CLASS:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const OB = (() => { const ctx = vm.createContext({}); vm.runInContext(obBlock + '\n;this.__ob = { obErrClass, obWaitMs, obItemState, obApplyErr, obResendAll, OB_WAIT, obDeclarable, obDue, obCashSplit, obSupersede };', ctx); return ctx.__ob; })();

test('qurilma navbati (admin.html): rad etish turlari — kassa holatini kutish, Direktor hal qiladi, qattiq, qayta urinish', () => {
  assert.ok(obBlock.length > 0 && (ADM.match(/OUTBOX-CLASS:BEGIN/g) || []).length === 1, 'blok bitta');
  const E = (hint, code) => ({ hint, code: code || 'P0001', message: 'x' });
  for (const h of ['kassa:day_closed', 'kassa:prev_open', 'kassa:not_started', 'kassa:restart_recount', 'kassa:handover_pending']) assert.equal(OB.obErrClass(E(h)), 'wait', h);
  assert.equal(OB.obErrClass(E('kassa:paused_live_day', '42501')), 'final');
  assert.equal(OB.obErrClass(E('kassa:live_day', '42501')), 'final');
  assert.equal(OB.obErrClass(E('fin:locked', '42501')), 'perm', 'yopilgan davr — qattiq');
  assert.equal(OB.obErrClass(E('kassa:fiscal', '22023')), 'perm');
  assert.equal(OB.obErrClass({ code: '23505', message: 'dup' }), 'perm');
  assert.equal(OB.obErrClass({ code: 'mismatch', permanent: true }), 'perm');
  assert.equal(OB.obErrClass(E('kassa:late_limit')), 'retry');
  assert.equal(OB.obErrClass({ code: 'P0001' }), 'retry', 'kassasiz server — avvalgi tartib');
  assert.equal(OB.OB_WAIT['kassa:handover_pending'], 'Smena topshirilmoqda — qabul qilinishini kuting');
  assert.deepEqual([1, 2, 3, 4, 5, 6, 9].map(OB.obWaitMs), [30000, 60000, 120000, 240000, 480000, 600000, 600000]);
});

test('qurilma navbati (admin.html): kassani kutayotgan yozuv «Yuborilmadi» bo‘lmaydi; Direktor hal qiladigani «Hammasini qayta yuborish»da qayta yuborilmaydi', () => {
  const x = { payId: 'man_1_a', amount: 5000 };
  for (let i = 0; i < 10; i++) OB.obApplyErr(x, { hint: 'kassa:day_closed', code: 'P0001', message: 'Bugungi kassa kuni yopilgan' }, 1000);
  assert.deepEqual([x.status, x.attempts, x.waits, x.waitUntil, OB.obItemState(x)], [undefined, undefined, 10, 1000 + 600000, 'wait'], 'urinishlar soniga kirmaydi');
  assert.equal(x.waitWhy, 'Bugungi kassa kuni yopilgan — keyingi kassa kunida, sahifa ishlatilayotganda «kech» bo‘lib o‘tadi');   // g7v-4
  const y = OB.obApplyErr({ payId: 'man_1_b' }, { hint: 'kassa:paused_live_day', code: '42501', message: 'To‘lov sanasi … qayta yubormang — Direktor hal qiladi' }, 0);
  assert.deepEqual([y.status, y.final, y.attempts, OB.obItemState(y)], ['failed', true, 3, 'final']);
  const z = OB.obApplyErr({ payId: 'man_1_c' }, { code: 'P0001', message: 'boshqa' }, 0);
  assert.deepEqual([z.status, z.attempts, OB.obItemState(z)], [undefined, 1, 'pending']);
  OB.obApplyErr(z, { code: 'P0001' }, 0); OB.obApplyErr(z, { code: 'P0001' }, 0);
  assert.deepEqual([z.status, z.attempts, OB.obItemState(z)], ['failed', 3, 'failed'], '3-urinishda «Yuborilmadi»');
  const w = OB.obApplyErr({ payId: 'man_1_d', waits: 2, waitUntil: 5, waitWhy: 'x' }, { code: '22023', hint: 'kassa:fiscal' }, 0);
  assert.deepEqual([w.waitUntil, w.waitWhy, w.status], [undefined, undefined, 'failed'], 'kutish belgisi tozalanadi');
  // bulk resend: 'final' o'zgarmaydi, «Yuborilmadi» va kutayotgan — darhol qayta urinadi
  const out = OB.obResendAll([y, z, x, { payId: 'man_1_e' }]);
  assert.equal(out[0], y, 'Direktor hal qiladi — o‘sha yozuv, o‘zgarmagan');
  assert.deepEqual([out[0].status, out[0].final], ['failed', true]);
  assert.deepEqual([out[1].status, out[1].attempts, out[1].lastError], [undefined, 0, undefined]);
  assert.deepEqual([out[2].waitUntil, out[2].waits, OB.obItemState(out[2])], [undefined, 10, 'wait']);
  assert.equal(x.waitUntil, 1000 + 600000, 'asl ro‘yxat o‘zgarmaydi');
  assert.equal(JSON.stringify(out[3]), '{"payId":"man_1_e"}');   // (vm konteksti — boshqa «realm», shuning uchun JSON bilan)
});

// ---------------------------------------------------------------- ko'rik 7b-guruhi (g7v-2, g7v-3, g7v-4)
test('qurilma navbati (admin.html, g7v-2): kunni yopishda e’lon qilinadigan yozuvlar — pul kassaga tegishli emas deb rad etilgani yo‘q, qolgan naqd yozuvlar — bor', () => {
  const E = (hint, code) => ({ hint, code: code || 'P0001', message: 'x' });
  const failed = (hint, code) => OB.obApplyErr({ payId: 'man_1_' + hint.replace(/\W/g, ''), method: 'cash', amount: 1000 }, E(hint, code), 0);
  for (const [h, c] of [['kassa:pre_live', '42501'], ['kassa:pre_live_old', '22023'], ['fin:locked', '42501']]) {
    const x = failed(h, c);
    assert.deepEqual([x.status, x.lastHint, OB.obDeclarable(x)], ['failed', h, false], h);
  }
  const ll = { payId: 'man_1_ll', method: 'cash', amount: 2000 };   // 48 soatdan eski — 3 urinishdan keyin «Yuborilmadi», pul kassada
  for (let i = 0; i < 3; i++) OB.obApplyErr(ll, E('kassa:late_limit'), 0);
  assert.deepEqual([ll.status, ll.lastHint, OB.obDeclarable(ll)], ['failed', 'kassa:late_limit', true]);
  assert.equal(OB.obDeclarable(failed('kassa:fiscal', '22023')), true, 'noto‘g‘ri ma’lumot — pul kassada');
  assert.equal(OB.obDeclarable({ payId: 'man_1_p', method: 'cash', amount: 5 }), true, 'navbatda');
  const w = OB.obApplyErr({ payId: 'man_1_w', method: 'cash', amount: 5 }, E('kassa:day_closed'), 0);
  assert.deepEqual([OB.obItemState(w), w.lastHint, OB.obDeclarable(w)], ['wait', 'kassa:day_closed', true], 'kassani kutayotgan');
  const f = OB.obApplyErr({ payId: 'man_1_f', method: 'cash', amount: 5 }, E('kassa:paused_live_day', '42501'), 0);
  assert.deepEqual([OB.obItemState(f), OB.obDeclarable(f)], ['final', false], 'Direktor hal qiladi');
  assert.equal(OB.obDeclarable({ payId: 'man_1_b', method: 'bank', amount: 5 }), false, 'naqd emas');
  assert.equal(OB.obDeclarable(null), false);
  // «Hammasini qayta yuborish» — yozuv yana navbatda (HINT tozalanadi): server yana rad etguncha e'lon qilinadi
  const r = OB.obResendAll([failed('kassa:pre_live', '42501')])[0];
  assert.deepEqual([r.status, r.lastHint, OB.obDeclarable(r)], [undefined, undefined, true]);
  // HINTsiz xato (kassasiz server) — eski HINT qolmaydi
  assert.equal(OB.obApplyErr({ payId: 'man_1_n', method: 'cash', lastHint: 'kassa:pre_live' }, { code: 'P0001', message: 'x' }, 0).lastHint, undefined);
});

test('qurilma navbati (admin.html, g7v-4): keyingi kassa kunini kutayotgan yozuv faqat sahifa ishlatilayotganda yuboriladi; majburiy — darhol', () => {
  const E = hint => ({ hint, code: 'P0001', message: 'x' });
  const now = 10 * 3600e3, min = 60e3;
  const nextDay = hint => OB.obApplyErr({ payId: 'man_1_' + hint.slice(6), method: 'cash' }, E(hint), now - 20 * min);   // kutish vaqti o'tgan
  const dc = nextDay('kassa:day_closed');
  assert.deepEqual([dc.waitHint, dc.waitUntil < now], ['kassa:day_closed', true]);
  assert.equal(OB.obDue(dc, now, now - 31 * min, false), false, 'sahifa 31 daqiqa ishlatilmagan — yo‘q (kassa kuni o‘zi ochilmasin)');
  assert.equal(OB.obDue(dc, now, now - 30 * min, false), true, '30 daqiqa ichida ishlatilgan — ha');
  assert.equal(OB.obDue(dc, now, now - 5 * min, false), true);
  assert.equal(OB.obDue(dc, now, 0, true), true, 'majburiy (kunni yopish / smena oynasi) — ha');
  assert.equal(OB.obDue(nextDay('kassa:not_started'), now, now - 2 * 3600e3, false), false, 'kassa hali ochilmagan — ham');
  // kutish vaqti kelmagan — yo'q (sahifa ishlatilayotgan bo'lsa ham); majburiy — ha
  const soon = OB.obApplyErr({ payId: 'man_1_s' }, E('kassa:day_closed'), now);
  assert.deepEqual([OB.obDue(soon, now + 5e3, now + 5e3, false), OB.obDue(soon, now + 5e3, 0, true)], [false, true]);
  // kecha yopilmagan (odam harakati bilan o'zgaradi) — kutish vaqti o'tgach, sahifa ishlatilmasa ham
  const po = OB.obApplyErr({ payId: 'man_1_po' }, E('kassa:prev_open'), now);   // kutish 30 s
  assert.deepEqual([po.waitHint, OB.obDue(po, now + 10e3, now + 10e3, false), OB.obDue(po, now + 31e3, 0, false)], ['kassa:prev_open', false, true]);
  assert.equal(OB.obDue({ payId: 'man_1_x' }, now, 0, false), true, 'oddiy navbat yozuvi — har doim');
  const z = OB.obApplyErr(nextDay('kassa:day_closed'), { code: 'P0001', message: 'boshqa' }, now);
  assert.deepEqual([z.waitHint, OB.obDue(z, now, 0, false)], [undefined, true], 'boshqa xatoga o‘tgach — keyingi kun belgisi tozalanadi');
  // «Hammasini qayta yuborish»: kutish vaqti yo'q, keyingi kun belgisi qoladi — bosish sahifani ishlatish (admin.html obRetryFailed)
  const rs = OB.obResendAll([soon])[0];
  assert.deepEqual([rs.waitUntil, rs.waitHint, OB.obDue(rs, now + 5e3, now + 5e3, false), OB.obDue(rs, now + 5e3, now - 40 * min, false)], [undefined, 'kassa:day_closed', true, false]);
  assert.equal(OB.OB_WAIT['kassa:not_started'], 'Kassa hali ochilmagan — kassa ishga tushgach, sahifa ishlatilayotganda o‘tadi');
});

test('kunni yopish / smena (g7v-3): smena topshirishda e’lon qilingan, hali kelmagan yozuvlar — shu qurilma navbatidagilaridan tashqari (server ham shunday qo‘shadi)', () => {
  const po = { n: 3, sum: 47000, refs: [{ ref: 'man_1_a', amount: 20000, kind: 'handover' }, { ref: 'man_1_b', amount: 15000, kind: 'handover' },
    { ref: 'man_1_c', amount: 12000, kind: 'close' }, { ref: 'man_1_a', amount: 20000, kind: 'handover' }, { ref: '', amount: 5, kind: 'handover' },
    { ref: 'man_1_d', amount: 0, kind: 'handover' }] };
  assert.deepEqual(handoverRefs(po, []), { refs: [{ ref: 'man_1_a', amount: 20000 }, { ref: 'man_1_b', amount: 15000 }], count: 2, sum: 35000, left: 0, leftSum: 0 });
  const own = outboxRefs({ count: 1, sum: 15000, refs: [{ ref: 'man_1_b', amount: 15000 }] }).refs;
  assert.deepEqual(handoverRefs(po, own), { refs: [{ ref: 'man_1_a', amount: 20000 }], count: 1, sum: 20000, left: 0, leftSum: 0 }, 'qurilma navbatida ham bor — bir marta');
  assert.deepEqual(handoverRefs(null, own), { refs: [], count: 0, sum: 0, left: 0, leftSum: 0 });
  assert.deepEqual(handoverRefs({ n: 0, refs: [] }, null), { refs: [], count: 0, sum: 0, left: 0, leftSum: 0 });
});

test('kunni yopish / smena (g7b-v1): smena yozuvlari sanalgan pulga sig‘ganicha — kichigidan boshlab (server — app.kassa_pending_merge), sig‘magani ayirilmaydi', () => {
  const R = (ref, amount) => ({ ref, amount });
  // eski kalit (to'lov yangi kalit bilan qayta kiritilgan, pul bankka topshirilgan): kassada 140 000 = hisobdagi 100 000 + hali kelmagan 40 000
  const h = handoverRefs({ refs: [{ ref: 'man_1_g', amount: 2000000, kind: 'handover' }, { ref: 'man_1_r', amount: 40000, kind: 'handover' }] }, [], 140000);
  assert.deepEqual(h, { refs: [R('man_1_r', 40000)], count: 1, sum: 40000, left: 1, leftSum: 2000000 });
  assert.equal(140000 - 100000 - 0 - h.sum - 0, 0, 'oyna farqi (sanalgan − hisobdagi − navbat − smena yozuvlari − «Q») = 0, server kabi');
  const po = { refs: [{ ref: 'man_1_g', amount: 2000000, kind: 'handover' }, { ref: 'man_1_s', amount: 40000, kind: 'handover' }, { ref: 'man_1_r', amount: 40000, kind: 'handover' }] };
  assert.deepEqual(handoverRefs(po, [], 80000), { refs: [R('man_1_r', 40000), R('man_1_s', 40000)], count: 2, sum: 80000, left: 1, leftSum: 2000000 }, 'teng summa — sig‘adi');
  assert.deepEqual(handoverRefs(po, [], 79999), { refs: [R('man_1_r', 40000)], count: 1, sum: 40000, left: 2, leftSum: 2040000 }, 'teng summalar — kaliti bo‘yicha');
  assert.deepEqual([handoverRefs(po, [], 0).count, handoverRefs(po, [], -5).count, handoverRefs(po, [], -5).leftSum], [0, 0, 2080000], 'joy yo‘q (navbat va «Q» sanalgandan ko‘p)');
  assert.deepEqual(handoverRefs(po, [], 2080000).count, 3);
  assert.deepEqual(handoverRefs(po, [R('man_1_r', 40000)], 50000).refs, [R('man_1_s', 40000)], 'shu qurilma navbatidagisi — chiqarib tashlanadi');
  assert.deepEqual(handoverRefs(po, [], null).refs.map(r => r.ref), ['man_1_g', 'man_1_s', 'man_1_r'], 'joy berilmagan (oyna ochilganda) — hammasi, asl tartibda');
});

test('g8: fiskal chek — operatsiya qoidasi yoki tomon turi bo‘yicha («Boshqa kirim»: o‘quvchi / boshqa shaxsdan — majburiy, kontragent / xodimdan — yo‘q)', () => {
  const inOther = { op: 'in_other', fiscalRequired: false, fiscalParties: ['student', 'other'] };
  assert.deepEqual(['student', 'other', 'counterparty', 'employee', null].map(t => fiscalReq(inOther, t)), [true, true, false, false, false]);
  assert.equal(fiscalReq({ op: 'in_sale', fiscalRequired: true, fiscalParties: [] }, 'counterparty'), true, 'qoida majburiy — tomondan qat’i nazar');
  assert.equal(fiscalReq({ op: 'in_tuition', fiscalRequired: false }, 'student'), false, 'eski javob (fiscalParties yo‘q) — avvalgidek');
  assert.equal(fiscalReq(null, 'student'), false);
});

test('g8: yuridik shaxsga naqd «Xarajat» — kontragent (server belgisi) va asos hujjati bilan «boshqa» tomon; asossiz «boshqa» va boshqa operatsiyalar — yo‘q', () => {
  assert.equal(orgCashParty('out_expense', 'counterparty', { kind: 'supplier', org: true }, false), true);
  assert.equal(orgCashParty('out_expense', 'counterparty', { kind: 'person', confirmed: true, org: false }, false), false);
  assert.equal(orgCashParty('out_expense', 'counterparty', { kind: 'org', org: true }, true), true, 'kontragent — asossiz belgisi ahamiyatsiz (server kabi)');
  assert.equal(orgCashParty('out_expense', 'other', null, false), true, 'asos hujjati bor «boshqa» tomon — tashkilot hisoblanadi');
  assert.equal(orgCashParty('out_expense', 'other', null, true), false, 'bozordan asossiz xarid — yo‘q');
  assert.deepEqual([orgCashParty('out_bank', 'other', null, false), orgCashParty('in_other', 'other', null, false), orgCashParty('out_expense', 'employee', null, false)], [false, false, false]);
});

test('g9 (g6 qoldig‘i): RP-06 — qabul qilinmay qolgan smena topshirish: «diqqat», ismlar, sanalgan summa, qachondan (Toshkent vaqti) va kassa kuni', () => {
  const c = clean();
  c.staleHandover = { id: 'ho_1', day: '2027-01-07', createdAt: '2027-01-07T12:40:00Z', counted: 1250000, fromName: 'Sinov Kassir', toName: 'Sinov Kassir Ikki' };
  const r = by(controlRows(c));
  assert.equal(r.staleHandover.level, 'warn');
  assert.equal(r.staleHandover.value, 'Sinov Kassir → Sinov Kassir Ikki, sanalgan 1 250 000 so‘m; 07.01.2027 17:40 dan kutilmoqda (kassa kuni 07.01.2027)');
  assert.match(r.staleHandover.hint, /kassada hujjat yozilmaydi va kun yopilmaydi/);
  c.staleHandover.fromName = null;   // kassa egasi aniqlanmagan kunda (Direktor topshirgan)
  assert.match(by(controlRows(c)).staleHandover.value, /^— → Sinov Kassir Ikki/);
  assert.equal(by(controlRows(clean())).staleHandover.value, 'yo‘q');
});

test('g9 (ui-6): pul maydoni — bo‘sh joy mingliklar, butun so‘m (oxiridagi «,00» mumkin, tiyin — rad); boshqa ajratkich jim tashlanmaydi — rad', () => {
  for (const [x, v] of [['1 000 000,00', 1000000], ['1250000.00', 1250000], ['1000,0', 1000], ['0', 0], ['007', 7], [' 2 900 000 ', 2900000], ['2\u00a0900\u202f000', 2900000]]) {
    assert.deepEqual(amtRead(x), { v }, x);
  }
  // rahbar qarori (g9): nolsiz tiyin — alohida xabar bilan rad (naqd pulda tiyin yo'q — deyarli doim yozuv xatosi)
  for (const x of ['1000.50', '12,5', '1 000 000,01', '0,5']) assert.deepEqual(amtRead(x), { err: AMT_TIYIN }, x);
  for (const x of ['1.000.000', '1,000,000', '1,500', '1000.505', '12a', '-500', ',5', '1 000 000,0,0', '1e6', '1000,', '1 000 000 000 000']) assert.deepEqual(amtRead(x), { err: AMT_ERR }, x);
  assert.deepEqual(amtRead(''), {}); assert.deepEqual(amtRead('   '), {}); assert.deepEqual(amtRead(null), {});
  assert.match(AMT_ERR, /mingliklar ajratkichi sifatida qabul qilinmaydi/); assert.match(AMT_TIYIN, /butun so‘mda/);
  // yozish paytidagi ko'rinish: mingliklar bo'sh joy bilan, ajratkich va tiyin saqlanadi; noto'g'ri yozuv o'zgartirilmaydi (xatosi — saqlashda)
  assert.equal(amtShow('1000000'), '1 000 000'); assert.equal(amtShow('1000000,'), '1 000 000,'); assert.equal(amtShow('1000000,5'), '1 000 000,5');
  assert.equal(amtShow('1 000 000.50'), '1 000 000.50'); assert.equal(amtShow('1.000.000'), '1.000.000'); assert.equal(amtShow('12a'), '12a'); assert.equal(amtShow(''), '');
  // avvalgi xato: «1 000 000,00» ajratkichi o'chirilib 100 000 000 bo'lardi
  assert.notEqual(amtRead(amtShow('1 000 000,00')).v, 100000000);
  // «Q» blankalari summasi ham shu qoida bilan; soni — butun son
  assert.deepEqual(paperRead('2', '1 500 000,00', 'Q-1, Q-2'), { paper: { count: 2, sum: 1500000, nos: 'Q-1, Q-2' } });
  assert.deepEqual(paperRead('2', '1 500,50', 'Q-1, Q-2'), { err: '«Q» blankalari summasi: ' + AMT_TIYIN });
  assert.deepEqual(paperRead('2', '1.500.000', 'Q-1'), { err: '«Q» blankalari summasi: ' + AMT_ERR });
  assert.deepEqual(paperRead('1,5', '5000', 'Q-1'), { err: '«Q» blankalari soni — butun son (dona)' });
});

// admin.html UI-MSG bloki (g9): rad etish xabari va «To'lov qabul qilish» summasi — sof funksiyalar faylning o'zidan olinadi
const umBlock = (() => { const a = ADM.indexOf('// UI-MSG:BEGIN'), b = ADM.indexOf('// UI-MSG:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const UM = (() => { const ctx = vm.createContext({}); vm.runInContext(umBlock + '\n;this.__um = { errMsg, pmAmtRead, pmAmtShow, PM_AMT_ERR, PM_AMT_TIYIN, fmtSom };', ctx); return ctx.__um; })();

test('g9 (g8 qoldig‘i, ui-6): admin.html — rad etishda o‘zbekcha sabab (hint bilan), «To‘lov» summasi fin-kassa.js bilan bir qoida', () => {
  assert.ok(umBlock.length > 0 && (ADM.match(/UI-MSG:BEGIN/g) || []).length === 1, 'blok bitta');
  // himoyamiz (kassa:* / fin:* — hint bilan) — xabar matni; hint yo'q — avvalgidek: kod, bo'lmasa xabar
  assert.equal(UM.errMsg({ code: '42501', hint: 'kassa:paused', message: 'Kassa to‘xtatilgan' }), 'Kassa to‘xtatilgan');
  assert.equal(UM.errMsg({ code: '42501', message: 'new row violates row-level security policy' }), '42501');
  assert.equal(UM.errMsg({ message: 'Failed to fetch' }), 'Failed to fetch');
  assert.equal(UM.errMsg({ code: 'P0001', hint: 'kassa:x', message: '' }), 'P0001');
  assert.equal(UM.errMsg('oddiy matn'), 'oddiy matn'); assert.equal(UM.errMsg(null), ''); assert.equal(UM.errMsg(undefined), '');
  // «Xatolik: '+(e.code||e.message)» qolmagan (hammasi errMsg orqali)
  assert.equal((ADM.match(/'Xatolik: '\+\(e\.code\|\|e\.message\)/g) || []).length, 0);
  assert.ok((ADM.match(/'Xatolik: '\+errMsg\((e|err)\)/g) || []).length >= 60);
  // summa: fin-kassa.js amtRead / amtShow bilan bir xil natija (xato matni — har birida o'ziniki)
  const norm = r => JSON.stringify(r.err ? { err: 1 } : r);
  for (const x of ['1 000 000,00', '1250000.00', '1000.50', '12,5', '0', ' 2 900 000 ', '2 900 000', '1.000.000', '1,000,000', '1,500',
    '1000.505', '12a', '-500', ',5', '1 000 000,0,0', '1e6', '', '   ', null]) assert.equal(norm(UM.pmAmtRead(x)), norm(amtRead(x)), String(x));
  assert.equal(UM.pmAmtRead('2.900.000').err, UM.PM_AMT_ERR);
  assert.equal(UM.pmAmtRead('2 900 000,00').v, 2900000); assert.equal(UM.pmAmtRead('2 900 000,50').err, UM.PM_AMT_TIYIN);   // butun so'm (g9 rahbar qarori)
  assert.match(UM.PM_AMT_ERR, /masalan: 2 900 000/); assert.match(UM.PM_AMT_TIYIN, /butun so‘mda/);
  for (const x of ['1000000', '1000000,', '1000000,5', '1 000 000.50', '1.000.000', '12a', '']) assert.equal(UM.pmAmtShow(x), amtShow(x), x);
  // pul maydonlari faqat shu qoida bilan o'qiladi (avvalgi /\D/g — ajratkichni jim tashlardi): «To'lov», «Buxgalteriya» xarajat va xodim
  //   avansi (yozish paytida ham — pmAmtShow), «Maosh berish» (berilayotgan summa va davomat ushlanmasi: dbad — saqlashdan oldin rad)
  assert.ok(/amtR=pmAmtRead\(\$\('#rp-amt'\)\.value\)/.test(ADM) && (ADM.match(/if\(amtR\.err\)\{ toast\(amtR\.err,true\)/g) || []).length >= 3);
  for (const id of ['e-amt', 'av-amt']) {
    assert.ok(ADM.includes(`amtR=pmAmtRead($('#${id}').value)`), id);
    assert.ok(new RegExp(`const amt=\\$\\('#${id}'\\); if\\(amt\\) amt\\.addEventListener\\('input',\\(\\)=>\\{ const v=pmAmtShow\\(amt\\.value\\)`).test(ADM), id + ' input');
    assert.ok(!new RegExp(`\\$\\('#${id}'\\)\\.value\\|\\|''\\)\\.replace\\(/\\\\D/g`).test(ADM), id + ': /\\D/g qolmagan');
  }
  assert.ok(/const dnum=v=>Number\(pmAmtRead\(v\)\.v\)\|\|0, dbad=/.test(ADM) && (ADM.match(/const bad=dbad\(\); if\(bad\)/g) || []).length === 2);
  // fmtSom: butun summa — avvalgidek (ru-RU guruhlash), tiyinli — «,NN» bilan (avval vergul bo'sh joyga aylanib «2 900 000 5 so‘m» chiqardi)
  const sp = s => String(s).replace(/[  ]/g, ' ');
  assert.equal(sp(UM.fmtSom(2900000)), '2 900 000 so‘m'); assert.equal(sp(UM.fmtSom(0)), '0 so‘m'); assert.equal(sp(UM.fmtSom(-150000)), '-150 000 so‘m');
  assert.equal(sp(UM.fmtSom('2900000')), '2 900 000 so‘m'); assert.equal(sp(UM.fmtSom(null)), '0 so‘m'); assert.equal(sp(UM.fmtSom('x')), '0 so‘m');
  assert.equal(sp(UM.fmtSom(2900000.5)), '2 900 000,50 so‘m'); assert.equal(sp(UM.fmtSom(1000.05)), '1 000,05 so‘m');
  assert.equal(sp(UM.fmtSom(-1000.05)), '-1 000,05 so‘m'); assert.equal(sp(UM.fmtSom(0.004)), '0 so‘m'); assert.equal(sp(UM.fmtSom(2.999)), '3 so‘m');
  for (const n of [1, 12, 1234, 1234567, 999999999, -7, -1234567]) assert.equal(UM.fmtSom(n), n.toLocaleString('ru-RU').replace(/,/g, ' ') + ' so‘m', String(n));   // butun — o'zgarishsiz
  assert.equal((ADM.match(/function fmtSom\(/g) || []).length, 1, 'fmtSom bitta (UI-MSG blokida)');
});

test('g9 (ui-10): chop etilgan hujjatdagi «chop etdi» — kassa_state.me nomi, e-mail emas', () => {
  const src = readFileSync(new URL('./fin-kassa.js', import.meta.url), 'utf8');
  const i = src.indexOf('const printCtx = '), pc = i >= 0 ? src.slice(i, src.indexOf('\n', src.indexOf('printedAt', i))) : '';
  assert.ok(pc.length > 100 && /printedBy: \(mk && mk\.byName\) \|\| me\(\)\.name \|\| ''/.test(pc), pc.slice(0, 400));
  assert.ok(!/email/i.test(pc));
});

// ---------------------------------------------------------------- yakuniy ko'rik (g11b): js-1, js-3
const J = v => JSON.parse(JSON.stringify(v));   // vm konteksti (boshqa «realm») obyektlari — oddiy obyektga
test('js-1 (admin.html): yopish / smena uchun navbat — «Yuborilmadi» yozuvlari alohida (server xatosi bilan); navbatdagi va kassani kutayotganlari — avvalgidek', () => {
  const E = (hint, code, message) => ({ hint, code: code || 'P0001', message: message || 'x' });
  const fd = OB.obApplyErr({ payId: 'man_1800000000000_aaaaa', sid: 'T-2', nm: 'Sinov B', method: 'cash', amount: 2900000 },
    E('kassa:fiscal_dup', '22023', 'Bu fiskal chek raqami boshqa hujjatda ishlatilgan (F-1)'), 0);
  assert.deepEqual([fd.status, OB.obDeclarable(fd)], ['failed', true], 'rad etilgan, lekin pul kassada bo‘lishi mumkin');
  const pre = OB.obApplyErr({ payId: 'man_1_pre', method: 'cash', amount: 10000 }, E('kassa:pre_live', '42501'), 0);
  const fin = OB.obApplyErr({ payId: 'man_1_fin', method: 'cash', amount: 7000 }, E('kassa:paused_live_day', '42501'), 0);
  const wait = OB.obApplyErr({ payId: 'man_1_wait', method: 'cash', amount: 20000 }, E('kassa:day_closed'), 0);
  const items = [{ payId: 'man_1_p', method: 'cash', amount: 50000 }, wait, fd, pre, fin, { payId: 'man_1_bank', method: 'bank', amount: 9 }];
  const fdRow = { ref: 'man_1800000000000_aaaaa', amount: 2900000, nm: 'Sinov B', err: 'Bu fiskal chek raqami boshqa hujjatda ishlatilgan (F-1)' };
  assert.deepEqual(J(OB.obCashSplit(items)), { count: 2, sum: 70000, refs: [{ ref: 'man_1_p', amount: 50000 }, { ref: 'man_1_wait', amount: 20000 }], skipped: 1, failed: [fdRow] });
  // ko'rik ssenariysi: rad etilgan yozuv qolgan, tuzatilgani o'tib navbatdan chiqqan — avval «hali yuborilmagan: 1 ta» (soxta kamomad), endi — alohida, tanlov bilan
  assert.deepEqual(J(OB.obCashSplit([fd])), { count: 0, sum: 0, refs: [], skipped: 0, failed: [fdRow] });
  assert.deepEqual(J(OB.obCashSplit(null)), { count: 0, sum: 0, refs: [], skipped: 0, failed: [] });
  assert.equal(OB.obCashSplit([{ payId: 'man_1_x', sid: 'T-7', method: 'cash', amount: 5, status: 'failed' }]).failed[0].nm, 'T-7', 'ismsiz — o‘quvchi kodi');
  // admin.html: yopish / smena oynasi navbati shu funksiyadan; «navbatdan o'chirilsin» deganlari — kun yopilgach (obRemove)
  assert.ok(ADM.includes('outboxCash:()=>obCashSplit(obLoad().filter(obMine))') && ADM.includes('outboxRemove:(payId)=>obRemove(payId)'));
});

test('js-1 (admin.html): «Qabul qilish» oynasida rad etilgan yozuv o‘sha o‘quvchi uchun tuzatilib qayta kiritilsa — eskisi navbatdan olinadi (faqat hali «Yuborilmadi», Direktor hal qilmaydigani va shu o‘quvchiniki)', () => {
  const fd = OB.obApplyErr({ payId: 'man_1_a', sid: 'T-1', method: 'cash', amount: 2900000 }, { code: '22023', hint: 'kassa:fiscal_dup', message: 'x' }, 0);
  const fin = OB.obApplyErr({ payId: 'man_1_f', sid: 'T-1', method: 'cash', amount: 5 }, { code: '42501', hint: 'kassa:paused_live_day', message: 'x' }, 0);
  const re = OB.obResendAll([OB.obApplyErr({ payId: 'man_1_r', sid: 'T-1', method: 'cash', amount: 5 }, { code: '22023', message: 'x' }, 0)])[0];   // qayta yuborilgan — navbatda
  const other = OB.obApplyErr({ payId: 'man_1_o', sid: 'T-1', method: 'cash', amount: 7 }, { code: '22023', message: 'x' }, 0);   // boshqa oynada rad etilgan
  const b = OB.obApplyErr({ payId: 'man_1_b', sid: 'T-2', method: 'cash', amount: 9 }, { code: '22023', hint: 'kassa:fiscal_dup', message: 'x' }, 0);   // shu oynada, boshqa o'quvchi
  const list = [fd, fin, re, other, b, { payId: 'man_1_new', sid: 'T-1', method: 'cash', amount: 2900000 }];
  const out = OB.obSupersede(list, ['man_1_a', 'man_1_f', 'man_1_r', 'man_1_b'], 'T-1');
  assert.deepEqual(J(out.map(x => x.payId)), ['man_1_f', 'man_1_r', 'man_1_o', 'man_1_b', 'man_1_new'], 'faqat shu oynaning shu o‘quvchiga tegishli hali «Yuborilmadi» yozuvi olindi');
  assert.equal(list.length, 6, 'asl ro‘yxat o‘zgarmaydi');
  assert.deepEqual(J(OB.obSupersede(list, []).map(x => x.payId)), list.map(x => x.payId));
  assert.deepEqual(J(OB.obSupersede(list, ['man_1_a']).map(x => x.payId)), list.map(x => x.payId), 'o‘quvchi berilmasa — hech narsa olinmaydi');
  assert.deepEqual(J(OB.obSupersede(list, ['man_1_a'], 'T-2').map(x => x.payId)), list.map(x => x.payId), 'boshqa o‘quvchi kiritilsa — rad etilgani qoladi');
  assert.deepEqual(J(OB.obSupersede(null, ['man_1_a'], 'T-1')), []);
  assert.deepEqual(J(OB.obCashSplit(out).failed.map(x => x.ref)), ['man_1_o', 'man_1_b'], 'yopish oynasida boshqa oynaniki va boshqa o‘quvchiniki qoldi (tanlov bilan)');
  // admin.html: rad etilganda yozuv qoladi (pul kassada bo'lishi mumkin) va kaliti eslab qolinadi; yangi yozuv navbatga saqlangach — almashtiriladi
  const i = ADM.indexOf('const saved=obAdd(item);'), j = ADM.indexOf('if(failedIds.length){ obSave(obSupersede(obLoad(), failedIds, item.sid)); failedIds.length=0; obBadge(); }');
  assert.ok(i > 0 && j > i && ADM.includes("if(!cur.final) failedIds.push(item.payId);"), 'tartib: avval saqlash, keyin almashtirish; Direktor hal qiladigani eslab qolinmaydi');
  assert.ok(/shu o‘quvchining rad etilgan yozuvi almashtiriladi\) yoki «⏳ navbat»da o‘chiring/.test(ADM));
});

test('js-1: yopish / smena oynasi — «Yuborilmadi» yozuviga tanlov: «pul kassada» — e’lon qilinadi, «qayta kiritilgan» — yo‘q (kun yopilgach navbatdan olinadi); tanlanmagani — saqlash rad', () => {
  const ob = { count: 1, sum: 50000, refs: [{ ref: 'man_1_p', amount: 50000 }], skipped: 0,
    failed: [{ ref: 'man_1_f', amount: 290000, nm: 'Sinov B', err: 'x' }, { ref: 'man_1_g', amount: 10000, nm: 'Sinov C', err: 'y' }, { ref: 'bad', amount: 5 }] };
  assert.deepEqual(outboxDeclare(ob, {}), { refs: [{ ref: 'man_1_p', amount: 50000 }], count: 1, sum: 50000, old: false, failed: 2, cash: 0, drop: [], missing: 2 }, 'tanlanmagan — e’lon qilinmaydi, saqlash rad');
  assert.deepEqual(outboxDeclare(ob, { man_1_f: 'drop', man_1_g: 'cash' }),
    { refs: [{ ref: 'man_1_p', amount: 50000 }, { ref: 'man_1_g', amount: 10000 }], count: 2, sum: 60000, old: false, failed: 2, cash: 1, drop: ['man_1_f'], missing: 0 });
  assert.deepEqual(outboxDeclare(ob, { man_1_f: 'cash', man_1_g: 'cash', man_1_p: 'drop', bad: 'cash' }).refs.map(r => r.ref), ['man_1_p', 'man_1_f', 'man_1_g'],
    'navbatdagi yozuv tanlovsiz e’lon qilinadi; noto‘g‘ri kalit — e’tiborsiz');
  assert.equal(outboxDeclare(ob, { man_1_f: 'cash', man_1_g: 'x' }).missing, 1, 'noma’lum tanlov — tanlanmagan');
  assert.deepEqual(outboxDeclare(null, null), { refs: [], count: 0, sum: 0, old: false, failed: 0, cash: 0, drop: [], missing: 0 });
  assert.equal(outboxDeclare({ count: 2, sum: 7000 }, {}).old, true, 'eski admin.html — sahifani yangilash belgisi saqlanadi');
  // ko'rik ssenariysi: rad etilgan 2 900 000 qayta kiritilgan — «qayta kiritilgan» bilan e'lon qilinmaydi (server farqi 0, test-kassa-pay JS1)
  const fd = { count: 0, sum: 0, refs: [], failed: [{ ref: 'man_1800000000000_aaaaa', amount: 2900000 }] };
  assert.deepEqual([outboxDeclare(fd, { man_1800000000000_aaaaa: 'drop' }).sum, outboxDeclare(fd, { man_1800000000000_aaaaa: 'cash' }).sum], [0, 2900000]);
  // fin-kassa.js: yopish va smena oynasi tanlovsiz saqlamaydi
  const src = readFileSync(new URL('./fin-kassa.js', import.meta.url), 'utf8');
  assert.equal((src.match(/if \(v\.failedMissing\) \{ C\.toast\(failedAsk, true\); return; \}/g) || []).length, 2);
  // «navbatdan o'chirilsin» deganlari — faqat kun yopilgach / smena topshirilgach (act() muvaffaqiyatida — after; rad / xatoda qoladi)
  assert.ok(src.includes("r => { dropOutbox(v.drop); zToast(r && r.day && r.day.z);"), 'kunni yopish: muvaffaqiyatdan keyin');
  assert.ok(src.includes("() => dropOutbox(v.drop), staleReopen(openHandoverForm));"), 'smena topshirish: muvaffaqiyatdan keyin');
  assert.equal((src.match(/dropOutbox\(/g) || []).length, 2, 'boshqa joyda chaqirilmaydi');
  assert.match(src, /async function act\(fn, args, okMsg, after, onErr\) \{\n  try \{\n    const r = await call\(fn, args\);\n    if \(r && r\.ok === false\) \{[^\n]*return null; \}\n[^\n]*if \(after\) after\(r\);/,
    'act(): after — faqat server qabul qilgach');
  // smena yozuvi qatori (#kc-ho) tanlovga qarab yangilanadi
  assert.ok(src.includes("el.addEventListener('change', () => { o = outboxDeclare(ob, choice()); hoUpd(); upd(); })"));
});

test('js-3: sinov kassasi — qurilma navbati (o‘quv to‘lovlari asosiy kassaga tushadi) ko‘rsatilmaydi va e’lon qilinmaydi', () => {
  const ob = { count: 1, sum: 500000, refs: [{ ref: 'man_1_c', amount: 500000 }], skipped: 1, failed: [{ ref: 'man_1_f', amount: 5 }] };
  assert.equal(deskOutbox('main', ob), ob);
  assert.deepEqual(deskOutbox('main', null), { count: 0, sum: 0, refs: [], skipped: 0, failed: [] }, 'eski admin.html (outboxCash yo‘q) — bo‘sh navbat');
  assert.equal(deskOutbox('sinov', ob), null);
  assert.deepEqual(outboxDeclare(deskOutbox('sinov', ob), {}), { refs: [], count: 0, sum: 0, old: false, failed: 0, cash: 0, drop: [], missing: 0 }, 'sinov kassasida pendingRefs bo‘sh, tanlov ham yo‘q');
  const src = readFileSync(new URL('./fin-kassa.js', import.meta.url), 'utf8');
  assert.equal((src.match(/const ob = deskOutbox\(ST\.desk, C\.outboxCash \? C\.outboxCash\(\) : null\);/g) || []).length, 2, 'yopish va smena oynasi');
});

// ---------------------------------------------------------------- F2.12: kassa kitobi muqovasi va patta tekshiruv havolasi
test('F2.12 bookCoverWhy: to‘liq kitob — sabab yo‘q; yil tugamagan, ochiq kunlar, uzilish, yopilgan kun yo‘q — har biri o‘z matni bilan', () => {
  assert.deepEqual(bookCoverWhy({ yearEnded: true, openDays: [], gaps: [], closedDays: 240 }), []);
  assert.deepEqual(bookCoverWhy({ yearEnded: false, openDays: ['2026-12-30', '2026-12-31'], gaps: ['2026-11-03'], closedDays: 3 }),
    ['yil hali tugamagan', 'yopilmagan kunlar: 30.12.2026, 31.12.2026', 'varaq raqamlari uzluksiz emas: 03.11.2026']);
  assert.deepEqual(bookCoverWhy({ yearEnded: true, closedDays: 0 }), ['yopilgan kassa kuni yo‘q']);
  assert.deepEqual(bookCoverWhy(null), ['yil hali tugamagan', 'yopilgan kassa kuni yo‘q']);
});
test('F2.12 verifyLink: verify.html?k=<kalit> — sayt manzili bilan, kalit kodlanadi', () => {
  assert.equal(verifyLink('0123456789abcdef0123456789abcdef', 'https://misol.test'), 'https://misol.test/verify.html?k=0123456789abcdef0123456789abcdef');
  assert.equal(verifyLink('a b&c', 'https://misol.test'), 'https://misol.test/verify.html?k=a%20b%26c');
  assert.equal(verifyLink(null, 'https://misol.test'), 'https://misol.test/verify.html?k=');
});

// ---------------------------------------------------------------- F2.6: avans hisoboti (ikki bosqich, ortiqcha sarf), RP-07
test('F2.6 canApproveAdv / canApproveDoc: avans hisobotini kirituvchidan boshqa 2-ro‘yxat xodimi yoki Direktor tasdiqlaydi — hisobdor emas; boshqa so‘rovlar — avvalgi qoida', () => {
  const d = { id: 'r1', op: 'nc_adv_report', form: 'ACT', status: 'draft', needsList2: true, requestedBy: 'u_mm', partyType: 'employee', partyId: 'staff:st1' };
  const l2 = { uid: 'u_acc', list2: true, cards: [] }, dir = { uid: 'u_dir', director: true, cards: [], l2Cards: [] };
  assert.equal(canApproveAdv(d, l2), true); assert.equal(canApproveAdv(d, dir), true, 'Direktor — har qanday hisobot (avvalgi qoidada faqat 2-ro‘yxat xodimiga beriladigan pul)');
  assert.equal(canApproveAdv(d, { uid: 'u_mm', list2: true, cards: [] }), false, 'kirituvchi');
  assert.equal(canApproveAdv(d, { uid: 'u_x', list2: true, cards: ['staff:st1'] }), false, 'hisobdorning o‘zi (bog‘langan karta)');
  assert.equal(canApproveAdv(d, { uid: 'u_dir', director: true, cards: ['staff:st1'] }), false, 'Direktor ham — o‘z kartasi bo‘lsa');
  assert.equal(canApproveAdv(d, { uid: 'u_kas', operator: true, cards: [] }), false, 'kassir');
  assert.equal(canApproveAdv(Object.assign({}, d, { status: 'posted' }), l2), false);
  assert.equal(canApproveDoc(d, dir), true);
  const ko2 = { id: 'c1', op: 'out_expense', form: 'KO2', status: 'draft', needsList2: true, requestedBy: 'u_kas', partyType: 'counterparty', partyId: 'cp1' };
  assert.equal(canApproveDoc(ko2, l2), true); assert.equal(canApproveDoc(ko2, dir), false, 'Direktor — 2-ro‘yxat bosqichini emas (avvalgidek)');
  assert.equal(canApproveDoc(Object.assign({}, ko2, { needsDirector: true }), dir), true);
  assert.equal(canApproveDoc(null, l2), false);
});
test('F2.6 advSplit: qoldiq qatorlarga tartib bilan (Kt 4230), qolgani — ortiqcha sarf (Kt 6970); chegaradagi qator bo‘linadi (server qoidasi)', () => {
  assert.deepEqual(advSplit(30000, [{ amount: 20000 }, { amount: 50000 }]), { acc: 30000, over: 40000, parts: [{ acc: 20000, over: 0 }, { acc: 10000, over: 40000 }] });
  assert.deepEqual(advSplit(300000, [{ amount: 120000 }, { amount: 80000 }]), { acc: 200000, over: 0, parts: [{ acc: 120000, over: 0 }, { acc: 80000, over: 0 }] });
  assert.deepEqual(advSplit(10000, [{ amount: 10000 }, { amount: 5000 }]), { acc: 10000, over: 5000, parts: [{ acc: 10000, over: 0 }, { acc: 0, over: 5000 }] });
  assert.deepEqual(advSplit(0, [{ amount: 7000 }]).over, 7000, 'qoldiq yo‘q (server rad etadi — kassa:acc_none)');
  assert.deepEqual(advSplit(-5, [{ amount: 'x' }, null]), { acc: 0, over: 0, parts: [{ acc: 0, over: 0 }, { acc: 0, over: 0 }] });
});
test('F2.6 advSuggest / advOver / advApproveText: eng eski yopilmagan avans maqsadi; hujjat suratidagi ortiqcha sarf; tasdiq oynasi matni', () => {
  assert.equal(advSuggest({ aging: [{ day: '2027-02-01', remaining: 0, purposeArticle: 'EX-20' }, { day: '2027-02-01', remaining: 5, purposeArticle: '' }, { day: '2027-02-02', remaining: 10, purposeArticle: 'EX-32' }] }), 'EX-32');
  assert.equal(advSuggest({ aging: [] }), ''); assert.equal(advSuggest(null), '');
  assert.equal(advOver({ sourceSnapshot: { overspend: 40000 } }), 40000); assert.equal(advOver({}), 0);
  const t = advApproveText({ partyName: 'Sinov Zavxoz', amount: 70000, sourceSnapshot: { overspend: 40000 } });
  assert.ok(t.includes('Sinov Zavxoz — 70 000 so‘m') && t.includes('Ortiqcha sarf 40 000 so‘m — hisobdorga qarzimiz') && t.includes('«Buxgalteriya»ga ko‘chadi'), t);
  assert.ok(!advApproveText({ partyName: 'X', amount: 1000 }).includes('Ortiqcha sarf'));
});
test('F2.6 accCardRows: avans +4230; qaytim va hisobotning 4230 qismi −4230; ortiqcha sarf +6970; qoplash −6970; ketma-ket qoldiq = kartochka jami', () => {
  const card = { open: 35000, due: 0, items: [
    { id: 'a1', day: '2027-02-01', form: 'KO2', op: 'out_accountable', no: 5, amount: 50000, acc: 50000, due: 0, purposeArticle: 'EX-20', basis: 'Xarid' },
    { id: 'r1', day: '2027-02-01', form: 'ACT', op: 'nc_adv_report', no: 1, amount: 70000, acc: 50000, due: 20000 },
    { id: 'o1', day: '2027-02-02', form: 'KO2', op: 'out_overspend', no: 6, amount: 20000, acc: 0, due: 20000 },
    { id: 'a2', day: '2027-02-02', form: 'KO2', op: 'out_accountable', no: 7, amount: 40000, acc: 40000, due: 0 },
    { id: 'k1', day: '2027-02-03', form: 'KO1', op: 'in_acc_return', no: 3, amount: 5000, acc: 5000, due: 0 } ] };
  const r = accCardRows(card);
  assert.deepEqual(r.map(x => [x.no, x.d4230, x.d6970, x.bal4230, x.bal6970]),
    [['Ch-5', 50000, 0, 50000, 0], ['A-1', -50000, 20000, 0, 20000], ['Ch-6', 0, -20000, 0, 0], ['Ch-7', 40000, 0, 40000, 0], ['K-3', -5000, 0, 35000, 0]]);
  assert.equal(r[r.length - 1].bal4230, card.open); assert.equal(r[r.length - 1].bal6970, card.due);
  assert.equal(r[0].purposeArticle, 'EX-20'); assert.equal(r[0].basis, 'Xarid');
  assert.deepEqual(accCardRows(null), []);
});
test('F2.6 nazorat ro‘yxati: «hisobdorlarga qarzimiz (ortiqcha sarf)» — qarz bor — diqqat; manfiy — muhim; eski server (accDue yo‘q) — qator yo‘q', () => {
  assert.equal(by(controlRows(clean())).accDue, undefined, 'eski javob — qator qo‘shilmaydi');
  let r = by(controlRows(Object.assign(clean(), { accDue: [] }))).accDue;
  assert.equal(r.level, 'ok'); assert.equal(r.value, 'yo‘q');
  r = by(controlRows(Object.assign(clean(), { accDue: [{ partyId: 'staff:st1', name: 'Sinov Zavxoz', due: 40000 }] }))).accDue;
  assert.equal(r.level, 'warn'); assert.equal(r.value, 'Sinov Zavxoz: 40 000 so‘m');
  r = by(controlRows(Object.assign(clean(), { accDue: [{ partyId: 'staff:st1', name: 'Sinov Zavxoz', due: -1000 }] }))).accDue;
  assert.equal(r.level, 'bad'); assert.ok(r.value.includes('tekshiring'), r.value);
});

test('F2.6b cheklar surati: tur va hajm tekshiruvi, UUID va saqlash yo‘li (server qolipi), qo‘shish huquqi, tasdiq oynasida fayllar soni', () => {
  assert.equal(receiptCheck({ name: 'chek.jpg', type: 'image/jpeg', size: 1000 }), null);
  assert.equal(receiptCheck({ name: 'chek.png', type: 'image/png', size: RECEIPT_MAX }), null);
  assert.equal(receiptCheck({ name: 'hisob.pdf', type: 'application/pdf', size: 20 }), null);
  assert.match(receiptCheck({ name: 'a.heic', type: 'image/heic', size: 10 }), /faqat rasm \(JPEG, PNG\) yoki PDF/);
  assert.match(receiptCheck({ name: 'a.exe', type: '', size: 10 }), /«a\.exe»/);
  assert.match(receiptCheck({ name: 'b.jpg', type: 'image/jpeg', size: 0 }), /bo‘sh/);
  assert.match(receiptCheck({ name: 'c.jpg', type: 'image/jpeg', size: RECEIPT_MAX + 1 }), /5 MB dan katta/);
  assert.match(receiptCheck(null), /tanlanmagan/);
  const u = uuid4(new Uint8Array(16).fill(255));
  assert.equal(u, 'ffffffff-ffff-4fff-bfff-ffffffffffff');
  assert.equal(uuid4(new Uint8Array(16)), '00000000-0000-4000-8000-000000000000');
  const re = /^adv\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|jpeg|png|pdf)$/;   // kassa.sql: cash_doc_files.path / bucket siyosati
  for (const t of ['image/jpeg', 'image/png', 'application/pdf']) assert.match(receiptPath(t, uuid4()), re);
  assert.equal(receiptPath('image/png', u), 'adv/ffffffff-ffff-4fff-bfff-ffffffffffff.png');
  assert.notEqual(uuid4(), uuid4());
  const d = { op: 'nc_adv_report', status: 'draft', partyId: 'staff:st2' };
  assert.equal(canAddAdvFiles(d, { list2: true, cards: [] }), true);
  assert.equal(canAddAdvFiles({ ...d, status: 'posted' }, { director: true }), true);
  assert.equal(canAddAdvFiles(d, { list2: true, cards: ['staff:st2'] }), false);   // hisobdorning o'zi
  assert.equal(canAddAdvFiles({ ...d, status: 'void' }, { list2: true }), false);
  assert.equal(canAddAdvFiles({ ...d, status: 'rejected' }, { director: true }), false);
  assert.equal(canAddAdvFiles(d, { operator: true }), false);   // kassir
  assert.equal(canAddAdvFiles({ ...d, op: 'out_accountable' }, { list2: true }), false);
  assert.match(advApproveText({ partyName: 'X', amount: 1000, filesN: 2 }), /Cheklar surati: 2 ta/);
  assert.match(advApproveText({ partyName: 'X', amount: 1000, filesN: 0 }), /Cheklar surati: biriktirilmagan/);
  assert.ok(!advApproveText({ partyName: 'X', amount: 1000 }).includes('Cheklar surati'));   // eski server (filesN yo'q)
});

test('F2.9 to‘g‘ridan-to‘g‘ri yozuvlar: nazorat qatori (faqat Direktorga — c.direct), sozlamalardagi detektor matni (ekranlangan)', () => {
  assert.equal(by(controlRows(clean())).direct, undefined);   // Direktor emas — server direct bermaydi
  let r = by(controlRows({ ...clean(), direct: { mode: 'detect', since: '2027-01-02', n7: 0, canEnforce: false } })).direct;
  assert.equal(r.level, 'ok'); assert.match(r.value, /^oxirgi 7 kunda yo‘q · detektor 02\.01\.2027 dan$/);   // detektor yangi — joyida
  r = by(controlRows({ ...clean(), direct: { mode: 'detect', since: '2027-01-02', n7: 0, canEnforce: true } })).direct;
  assert.equal(r.level, 'info'); assert.match(r.value, /yo‘q · detektor 02\.01\.2027 dan — «⚙ Sozlamalar»da yopish mumkin$/);
  r = by(controlRows({ ...clean(), direct: { mode: 'detect', since: '2027-01-02', n7: 2, canEnforce: true } })).direct;   // eski javob aralash bo'lsa ham — yozuv ustun
  assert.equal(r.level, 'warn'); assert.doesNotMatch(r.value, /yopish mumkin/);
  r = by(controlRows({ ...clean(), direct: { mode: 'detect', since: '2027-01-02', n7: 3 } })).direct;
  assert.equal(r.level, 'warn'); assert.match(r.value, /3 ta — ro‘yxati «⚙ Sozlamalar»da/);
  r = by(controlRows({ ...clean(), direct: { mode: 'enforce', since: '2027-01-02', n7: 0 } })).direct;
  assert.equal(r.level, 'ok'); assert.match(r.value, /yopilgan/);
  assert.equal(guardHtml(null), '');
  assert.match(guardHtml({ mode: 'enforce' }), /^Yopilgan:/);
  let h = guardHtml({ mode: 'detect', since: '2027-01-02', n7: 0, canEnforce: true, recent: [] });
  assert.match(h, /02\.01\.2027 dan ishlayapti; oxirgi 7 kunda — yozuv yo‘q\. Yopish mumkin \(7 kun yozuvsiz\)\./);
  h = guardHtml({ mode: 'detect', since: '2027-01-02', n7: 0, canEnforce: false, enforceFrom: '2027-01-09', recent: [] });
  assert.match(h, /Yopish mumkin: 09\.01\.2027 dan\./);
  h = guardHtml({ mode: 'detect', since: '2027-01-02', n7: 1, canEnforce: false, enforceFrom: '2027-01-09',
    recent: [{ at: '2027-01-05T09:30:00Z', grp: 'invoices', op: 'UPDATE', tbl: 'invoices', rowId: 'S1__2027-01', via: 'rest', actorName: '<b>X</b>', actorRole: 'director' }] });
  assert.match(h, /<b>1 ta yozuv<\/b>/); assert.match(h, /manbalarni aniqlang/);
  assert.match(h, /<li>05\.01\.2027 14:30 — faktura to‘lovi o‘zgardi \(invoices · S1__2027-01\) · sahifa · &lt;b&gt;X&lt;\/b&gt;<\/li>/);
});

test('reliz 63: Z-hisobot tekshiruvi vaqtincha o‘chirilgan — «joyida» / «mos» deyilmaydi, holat ko‘rinib turadi', () => {
  assert.equal(zOffText(null), ''); assert.equal(zOffText({ on: true }), ''); assert.equal(zOffText({ on: false, from: '2027-01-05' }), 'vaqtincha o‘chirilgan (05.01.2027 kunidan)');
  assert.equal(zText({ applies: false, off: true, recorded: true, no: 'Z-2', cash: 5, card: 0 }), '', 'o‘chirilgan kun — farq ham, «mos» ham emas');
  const c = Object.assign(clean(), { zCheck: { on: false, from: '2027-01-05' } }), z = by(controlRows(c)).zreport;
  assert.equal(z.level, 'info'); assert.match(z.value, /o‘chirilgan \(05\.01\.2027 kunidan\)/); assert.ok(!/mos|joyida/.test(z.value), z.value);
  assert.equal(by(controlRows(Object.assign(clean(), { zCheck: { on: true } }))).zreport.level, 'ok');
  const mc = it => monthCheckRows({ items: [Object.assign({ code: 'z' }, it)] }).find(r => r.code === 'z' || r.key === 'z').value;
  assert.equal(mc({ level: 'ok', n: 0, days: [], off: 0 }), 'mos');
  assert.equal(mc({ level: 'info', n: 0, days: [], off: 2 }), 'tekshiruv o‘chirilgan: 2 ta kun');
  assert.match(mc({ level: 'warn', n: 1, days: ['2027-01-07'], off: 2 }), /^1 ta kun: .*; tekshiruv o‘chirilgan: 2 ta kun$/);
});
