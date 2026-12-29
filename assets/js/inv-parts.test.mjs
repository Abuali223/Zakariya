// inv-parts.test.mjs — moliya ish rejasi F2.7 (qaror FD-32): hisob-faktura TARKIBI. admin.html'dan HAQIQIY kod o'qiladi (nomi bo'yicha
//   yuqori darajadagi funksiyalar) va bazasiz ishga tushiriladi:
//   • computeTuition yalpi summa (gross: asosiy narx, qisman oyda ish kunlari ulushi) va chegirma turlarini (parts) qaytaradi —
//     net = gross − Σ parts AYNAN; toifa turi foizga mos (invPartKind = baza app.inv_parts_kind); kasal kun — haqiqatan ayirilgani;
//     100 % grantda ham qisman oy ulushi izohga va yalpiga yoziladi; tavsiya bonusi (applyReferral / applyReferralUnits) tarkibga;
//   • «↻ Qayta hisoblash» (reconcileInvoice) tarkib farqini o'zgarish deb biladi; generatsiya va reprice meta tarkibni yuboradi;
//   • faktura qatori izohi (invPartsText).
//   KORPUS — migration/test-inv-parts.sql dagi bilan BIR XIL: sahifa shu kirishlardan aynan shu fakturani hisoblashi (shu sinov), baza
//   esa saqlangan maydonlardan (summa, asosiy narx, foiz, bonus ishorasi, izoh, kasal kun summasi) aynan shu tarkibni chiqarishi shart
//   (SQL sinovi, app.inv_parts_infer). computeTuition ATAYLAB o'zgartirilganda korpusni qayta yozish:
//     INV_PARTS_WRITE=1 node --test assets/js/inv-parts.test.mjs
//   node --test assets/js/inv-parts.test.mjs        Ma'lumotlar to'qima («Sinov …»).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const SQL_URL = new URL('../../migration/test-inv-parts.sql', import.meta.url);
// Yuqori darajadagi e'lon (0-ustundan): function / const — bir qatorli yoki tanasi surilgan ko'p qatorli.
function decl(name) {
  const L = ADM.split('\n');
  const i = L.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`) || new RegExp(`^const ${name}\\s*=`).test(l));
  if (i < 0) return '';
  const out = [L[i]];
  for (let j = i + 1; j < L.length; j++) { const l = L[j]; if (l === '' || /^\s/.test(l)) { out.push(l); continue; } if (l.startsWith('}')) out.push(l); break; }
  return out.join('\n');
}
const plain = v => JSON.parse(JSON.stringify(v == null ? null : v));
const BASE = ['SA_WORKDAYS', 'SA_RULES', 'hmToMin', 'personRules', '_saDate', 'saWorkdaysFor', '_pausesOf', 'inPause', 'billingInterval'];
const NAMES = [...BASE, 'trackOf', 'priceKeyOf', 'priceOf', 'pmNum', 'fmtSom', 'INV_PART_LBL', 'invPartKind', 'invPartsNorm', 'invPartsSame',
  'invPartsText', 'computeTuition', 'applyReferral', 'applyReferralUnits', 'reconcileInvoice',
  'roundDue', 'invRoundOf', 'roundTuition'];
const T = (() => {
  const ctx = vm.createContext({ tkDay: d => String(d || '').slice(0, 10) });
  vm.runInContext(NAMES.map(decl).join('\n') + '\n;this.__t = { computeTuition, applyReferral, applyReferralUnits, reconcileInvoice, invPartKind, invPartsNorm, invPartsSame, invPartsText, roundDue, invRoundOf, roundTuition };', ctx);
  return ctx.__t;
})();
const KINDS = ['grant', 'monitoring100', 'monitoring20', 'teacher_child', 'siblings', 'referral', 'sick'];
const CAT_KINDS = ['grant', 'monitoring100', 'monitoring20', 'teacher_child', 'siblings'];
const sum = p => Object.values(p || {}).reduce((a, b) => a + b, 0);

// ---- Korpus kirishlari (2026-11: 1-noyabr yakshanba, 21 ish kuni) ----
const STU = {
  full:   { name: 'Sinov Faol', payStatus: '' },
  join16: { name: 'Sinov Keldi', payStatus: '', activeFrom: '2026-11-16' },                        // 11/21 ish kuni
  left03: { name: 'Sinov Ketgan', payStatus: 'chiqdi', stopFrom: '2026-11-03' },                   // 2/21
  frz20:  { name: 'Sinov Muzlatilgan', payStatus: 'muzlatilgan', stopFrom: '2026-11-20' },         // 15/21
  pause:  { name: 'Sinov Tanaffus', payStatus: '', pauses: [{ from: '2026-11-09', to: '2026-11-13' }] },   // 16/21
};
const GRADES = [[5, 'uz', 'A'], [7, 'uz', 'B'], [9, 'ru', 'A'], [11, 'uz', 'B']];
const PRICES = { 'uz-5': 3000000, 'uz-7': 2950000, 'ru-9': 3333333, 'uz-11': 1999997 };   // 1 999 997 × 50% = 999 998,5 — JS yaxlitlashi (yuqoriga) muhim
const CATS = [   // [nom, maxfiy maydonlar, kontekst qo'shimchasi]
  ['none', {}, {}],
  ['sib', {}, { tenHolders: true }],
  ['mon92', {}, { score: 92 }],
  ['mon100', {}, { score: 100 }],
  ['new95', {}, { score: 95, bonusNewRule: true, full: true }],
  ['new100ok', {}, { score: 100, bonusNewRule: true, full: true, bonus: true }],
  ['new100no', {}, { score: 100, bonusNewRule: true, full: true }],
  ['tchild', { specialCategory: 'teacher_child' }, {}],
  ['olymp', { specialCategory: 'olympiad' }, {}],
  ['contract', { specialCategory: 'contract', contractAmount: 2000000 }, {}],
  ['contractOdd', { specialCategory: 'contract', contractAmount: 1234567.5 }, {}],   // kasrli kontrakt summasi — yaxlitlanmaydi
  ['fallback', {}, { noPrice: true }],
];
const SICK = [   // [nom, kunlar, yangi qoida]
  ['s0', 0, true],
  ['s3', 3, true],
  ['s10', 10, true],
  ['s10old', 10, false],
];
const REF = [   // [nom, jurnaldagi summa, kutilayotgan tavsiyalar soni]
  ['r0', 0, 0],
  ['rEx', 300000, 0],
  ['rNew', 0, 1],
  ['rBoth', 300000, 2],
];
const DAYS = ['2026-10-12', '2026-10-13', '2026-10-14', '2026-10-15', '2026-10-16', '2026-10-19', '2026-10-20', '2026-10-21', '2026-10-22', '2026-10-23'];

function runCase(c) {
  const [g, lang, letter] = GRADES[c.g];
  const st = Object.assign({ _id: c.sid, studentId: c.sid, grade: g, classLetter: letter, lang }, STU[c.stu]);
  const cat = CATS.find(x => x[0] === c.cat), sick = SICK.find(x => x[0] === c.sick), ref = REF.find(x => x[0] === c.ref);
  const o = cat[2];
  const ctx = { month: '2026-11', priceMap: o.noPrice ? {} : PRICES, flatAmount: 2500000, sickRate: 40000, sickNewRule: sick[2],
    sickDaysFn: () => sick[1], sickRefsFn: () => (sick[2] && sick[1] ? { N1: DAYS.slice(0, sick[1]) } : {}),
    monScoreFn: o.score != null ? () => o.score : () => null, bonusNewRule: !!o.bonusNewRule, monFullFn: () => !!o.full,
    bonusFn: () => (o.bonus ? { id: 'B-' + c.sid, decidedAt: '2026-10-05' } : null), tenHolders: new Set(o.tenHolders ? [c.sid] : []) };
  const t = T.computeTuition(st, cat[1], ctx);
  if (t.skip) return { t: plain(t) };
  const pend = Array.from({ length: ref[2] }, (_, k) => `${c.sid}-N${k}`);
  T.applyReferralUnits(t, ref[1], pend, 300000);
  if (c.step) T.roundTuition(t, c.step);
  return { t: plain(t) };
}
// Har talaba holati × har toifa; kasal kun va tavsiya — aniq aylanish bilan (barcha birikmalar yetarlicha qamraladi), narx — sinf bo'yicha.
const CASES = [];
{
  let n = 0;
  for (const stu of Object.keys(STU)) for (const cat of CATS.map(x => x[0])) {
    n++;
    CASES.push({ id: `${stu}.${cat}`, sid: `IQ-${String(1000 + n)}`, stu, cat, g: (n + Math.floor(n / 12)) % 4, sick: SICK[n % 4][0], ref: REF[(n * 3 + Math.floor(n / 4)) % 4][0] });
  }
  // qo'shimcha chegaralar: har kasal kun / tavsiya varianti to'liq oy va 2/21 oyda, oddiy va aka-uka o'quvchida
  for (const stu of ['full', 'left03']) for (const cat of ['none', 'sib']) for (const s of SICK) for (const r of REF) {
    n++;
    CASES.push({ id: `${stu}.${cat}.${s[0]}.${r[0]}`, sid: `IQ-${String(1000 + n)}`, stu, cat, g: 0, sick: s[0], ref: r[0] });
  }
}
// Yaxlitlangan nusxalar (yangi faktura summasi 500 so'mga karrali) — summasi karrali bo'lmagan har holat
for (const c of CASES.slice()) {
  const n = runCase(c).t.net;
  if (n > 0 && n % 500 !== 0) CASES.push(Object.assign({}, c, { id: c.id + '.y', step: 500 }));
}
const ROWS = CASES.map(c => { const { t } = runCase(c); return { c, t }; });
const corpusRow = ({ c, t }) => ({ id: c.id, amount: t.net, base: t.base, pct: t.pct, bonus: t.bonusRef || '', info: t.info, sick: t.sickAmt,
  gross: t.gross, parts: t.parts });

test('admin.html: tarkib funksiyalari topildi', () => {
  for (const n of NAMES) assert.ok(decl(n).length > 0, n);
  assert.equal(ROWS.length, CASES.length);
  assert.ok(ROWS.filter(r => !r.t.skip).length >= 120, 'korpus yetarli (faktura chiqqan holatlar)');
});

test('har faktura: net = yalpi − Σ qismlar AYNAN; qismlar musbat, ma’lum turlar, «other» yo‘q; yalpi ≤ asosiy narx', () => {
  for (const { c, t } of ROWS) {
    if (t.skip) continue;
    assert.equal(t.net, t.gross - sum(t.parts), c.id);
    for (const [k, v] of Object.entries(t.parts)) {
      assert.ok(KINDS.includes(k), `${c.id}: tur ${k}`);
      assert.ok(v > 0 && Number.isFinite(v), `${c.id}: ${k}=${v}`);
    }
    assert.ok(t.gross >= t.net && t.gross <= t.base + Math.max(0, t.roundD || 0), `${c.id}: yalpi ${t.gross}`);
    assert.ok(Number.isInteger(t.gross) || c.cat === 'contractOdd', `${c.id}: yalpi butun so‘m`);
    if (c.step && t.net) assert.equal(t.net % c.step, 0, c.id);
  }
});

test('toifa turi foizga mos (bitta) — baza app.inv_parts_kind qoidasi; kasal kun qismi ≤ kasal kun summasi', () => {
  const seen = new Set();
  for (const { c, t } of ROWS) {
    if (t.skip) continue;
    const cats = Object.keys(t.parts).filter(k => CAT_KINDS.includes(k));
    assert.ok(cats.length <= 1, c.id);
    const want = T.invPartKind(t.pct, t.bonusRef, t.info);
    if (cats.length) { assert.equal(cats[0], want, c.id); seen.add(cats[0]); }
    else assert.ok(!want || t.gross === t.net + (t.parts.sick || 0) + (t.parts.referral || 0), c.id);
    assert.ok((t.parts.sick || 0) <= t.sickAmt, `${c.id}: kasal kun ${t.parts.sick} > ${t.sickAmt}`);
  }
  for (const k of CAT_KINDS) assert.ok(seen.has(k), `korpusda ${k} bor`);
  // kutilgan toifalar
  const by = id => ROWS.find(r => r.c.id === id).t;
  assert.ok(by('full.sib').parts.siblings > 0); assert.ok(by('full.mon92').parts.monitoring20 > 0);
  assert.ok(by('full.mon100').parts.monitoring100 > 0); assert.ok(by('full.new100ok').parts.monitoring100 > 0);
  assert.ok(by('full.new100no').parts.monitoring20 > 0, 'tasdiqlanmagan 100 — 20%'); assert.ok(by('full.tchild').parts.teacher_child > 0);
  assert.ok(by('full.olymp').parts.grant > 0); assert.equal(by('full.contract').parts.grant, undefined);
});

test('qisman oy: yalpi = asosiy narx × ish kunlari ulushi; 100 % grantda ham — izohda ulush, yalpi = grant qismi, summa 0', () => {
  const by = id => ROWS.find(r => r.c.id === id).t;
  const j = by('join16.none');
  const m = /(\d+)\/(\d+) ish kuni \(prorata\)/.exec(j.info); assert.ok(m, j.info);
  assert.equal(j.gross, Math.round(j.base * (Number(m[1]) / Number(m[2]))));
  const g = by('join16.olymp');
  assert.match(g.info, /^100% grant \(olimpiada\/ijtimoiy\) · 11\/21 ish kuni \(prorata\)$/);
  assert.equal(g.net, 0); assert.equal(g.gross, Math.round(g.base * 11 / 21)); assert.deepEqual(g.parts, { grant: g.gross });
  const mo = by('join16.new100ok');
  assert.match(mo.info, /^Monitoring 100 · tasdiqlangan \(2026-10-05\) · 11\/21 ish kuni \(prorata\)/);
  assert.deepEqual(mo.parts, { monitoring100: mo.gross });
  const f = by('full.olymp'); assert.equal(f.gross, f.base); assert.doesNotMatch(f.info, /prorata/);
});

test('kasal kun: yangi qoida — sig‘gan kunlar qismda; eski qoida — faktura 0 gacha, qism = haqiqatan ayirilgani (sickAmount dan kam)', () => {
  const by = id => ROWS.find(r => r.c.id === id).t;
  const a = by('left03.none.s10.r0');   // 3 000 000 × 2/21 = 285 714; 10 kun — 7 tasi sig'adi (280 000)
  assert.equal(a.gross, 285714); assert.deepEqual(a.parts, { sick: 280000 }); assert.equal(a.net, 5714);
  const b = by('left03.none.s10old.r0');   // eski qoida: 400 000 > 285 714 — faktura 0, qism 285 714
  assert.equal(b.net, 0); assert.equal(b.sickAmt, 400000); assert.deepEqual(b.parts, { sick: 285714 });
  const c = by('full.sib.s3.rBoth');      // 3 000 000 − 10% − 120 000 − tavsiya (300 000 jurnaldan + yangi, sig'ganicha)
  assert.equal(c.parts.siblings, 300000); assert.equal(c.parts.sick, 120000);
  assert.equal(c.parts.referral, 300000 + 2 * 300000, 'yangi tavsiyalar to‘liq sig‘adi');
  assert.equal(c.net, 3000000 - 300000 - 120000 - 900000);
});

test('tavsiya: applyReferral ham tarkibga qo‘shadi; net 0 bo‘lsa qo‘llanmaydi', () => {
  const st = { _id: 'IQ-9001', studentId: 'IQ-9001', grade: 5, classLetter: 'A', lang: 'uz', name: 'Sinov Tavsiya', payStatus: '' };
  const ctx = { month: '2026-11', priceMap: PRICES, flatAmount: 0, sickRate: 40000, sickNewRule: true, sickDaysFn: () => 0, sickRefsFn: () => ({}) };
  const t = T.computeTuition(st, {}, ctx);
  assert.equal(T.applyReferral(t, 300000), 300000);
  assert.deepEqual(plain(t.parts), { referral: 300000 }); assert.equal(t.net, t.gross - 300000);
  const g = T.computeTuition(st, { specialCategory: 'olympiad' }, ctx);
  assert.equal(T.applyReferral(g, 300000), 0); assert.deepEqual(plain(g.parts), { grant: 3000000 });
});

test('kasal kun stavkasi: sozlama yo‘q, bo‘sh yoki noto‘g‘ri bo‘lsa — kuniga 40 000 so‘m; sozlamada bo‘lsa — o‘sha', () => {
  const st = { _id: 'IQ-9002', studentId: 'IQ-9002', grade: 5, classLetter: 'A', lang: 'uz', name: 'Sinov Kasal', payStatus: '' };
  const kun3 = rate => { const t = T.computeTuition(st, {}, { month: '2026-11', priceMap: PRICES, flatAmount: 0, sickRate: rate, sickNewRule: true, sickDaysFn: () => 3, sickRefsFn: () => ({}) }); return t.gross - t.net; };
  for (const rate of [undefined, null, 0, -1, NaN, '']) assert.equal(kun3(rate), 120000, `stavka ${String(rate)}`);
  assert.equal(kun3(25000), 75000);
});

test('«↻ Qayta hisoblash»: tarkib farqi — o‘zgarish (summa bir xil bo‘lsa ham); bir xil tarkib — o‘zgarish yo‘q', () => {
  const t = ROWS.find(r => r.c.id === 'full.sib').t;
  const inv = { amount: t.net, paidAmount: 0, status: t.net === 0 ? 'paid' : 'pending', discountInfo: t.info, isGrant: !!t.isGrant, provider: '',
    grossAmount: t.gross, discountParts: Object.assign({}, t.parts) };
  assert.equal(T.reconcileInvoice(inv, t).changed, false, 'bir xil');
  assert.equal(T.reconcileInvoice(Object.assign({}, inv, { discountParts: Object.assign({ referral: 0 }, t.parts) }), t).changed, false, '0 qism — e’tiborsiz');
  assert.equal(T.reconcileInvoice(Object.assign({}, inv, { grossAmount: t.gross + 1 }), t).changed, true, 'yalpi farq');
  assert.equal(T.reconcileInvoice(Object.assign({}, inv, { discountParts: { other: sum(t.parts) } }), t).changed, true, 'tur farq (server taxmini)');
  assert.equal(T.reconcileInvoice(Object.assign({}, inv, { grossAmount: null, discountParts: null }), t).changed, true, 'tarkib yo‘q');
  assert.equal(T.invPartsSame(inv, { gross: null }), true, 'hisoblanmagan tarkib (eski obyekt) — solishtirilmaydi');
});

test('faktura qatori izohi: yalpi va turlar (0 qismlarsiz); tarkibsiz faktura — bo‘sh', () => {
  const s = T.invPartsText({ grossAmount: 3000000, discountParts: { siblings: 300000, sick: 80000, referral: 0 } });
  assert.equal(s.replace(/[\u00a0\u202f]/g, ' '), 'Yalpi 3 000 000 so‘m · aka-uka −300 000 so‘m · kasal kun −80 000 so‘m');
  assert.equal(T.invPartsText({ grossAmount: null }), '');
  assert.equal(T.invPartsText({}), '');
  assert.match(T.invPartsText({ grossAmount: 0, discountParts: { grant: 0 } }), /^Yalpi 0 so‘m$/);
});

test('generatsiya, qayta hisoblash meta va baza: tarkib yuboriladi va saqlanadi', () => {
  assert.match(ADM, /amount:t\.net, baseAmount:t\.base, discount:t\.discount, discountInfo:t\.info, isGrant:!!t\.isGrant,\n\s+grossAmount:t\.gross, discountParts:t\.parts,/);
  assert.match(ADM, /const metaOf=w=>\(\{[^\n]*\n\s+grossAmount:w\.t\.gross, discountParts:w\.t\.parts,/);
  assert.match(ADM, /title="\$\{esc\(\[r\.discountInfo\|\|'', invPartsText\(r\)\]\.filter\(Boolean\)\.join\('\\n'\)\)\}"/);
  const REP = readFileSync(new URL('../../migration/invoice-guards.sql', import.meta.url), 'utf8');
  assert.match(REP, /"grossAmount"\s+= coalesce\(\(v_meta->>'grossAmount'\)::numeric, "grossAmount"\)/);
  assert.match(REP, /"discountParts"\s+= case when jsonb_typeof\(v_meta->'discountParts'\) = 'object' then v_meta->'discountParts' else "discountParts" end/);
  // toifa turi qoidasi — sahifa va bazada bir xil chegaralar
  const IP = readFileSync(new URL('../../migration/inv-parts.sql', import.meta.url), 'utf8');
  assert.match(IP, /when coalesce\(p_pct, 0\) >= 1 then\s+case when coalesce\(p_bonus, ''\) <> '' or coalesce\(p_info, ''\) ilike 'Monitoring 100%' then 'monitoring100' else 'grant' end\s+when p_pct >= 0\.5 then 'teacher_child'\s+when p_pct >= 0\.2 then 'monitoring20'\s+when p_pct > 0 then 'siblings'/);
  assert.equal(T.invPartKind(1, '', '100% grant (olimpiada/ijtimoiy)'), 'grant');
  assert.equal(T.invPartKind(1, 'B1', 'Monitoring 100 · tasdiqlangan (2026-10-05)'), 'monitoring100');
  assert.equal(T.invPartKind(1, '', 'monitoring 100 · 100% (o‘tgan oy)'), 'monitoring100', 'katta-kichik harf farqsiz (ILIKE)');
  assert.equal(T.invPartKind(0.5, '', ''), 'teacher_child'); assert.equal(T.invPartKind(0.2, '', ''), 'monitoring20');
  assert.equal(T.invPartKind(0.1, '', ''), 'siblings'); assert.equal(T.invPartKind(0, '', 'Kontrakt (belgilangan summa)'), '');
});

// ---- Yaxlitlash (yangi faktura summasi naqd pul qadamiga karrali) ----
test('yaxlitlash qoidasi: eng yaqin 500, yarmi — yuqoriga; 0 — 0; musbat summa 0 ga tushmaydi; asosiy narxdan oshmaydi; 0 qadam — avvalgidek', () => {
  const B = 3000000, r = (n, b = B, q = 500) => T.roundDue(n, b, q);
  assert.deepEqual([2266667, 2266749, 2266750, 2266500, 2266249.5, 2266250].map(n => r(n)), [2266500, 2266500, 2267000, 2266500, 2266000, 2266500]);
  assert.deepEqual([0, 1, 249, 250, 499].map(n => r(n)), [0, 500, 500, 500, 500]);
  assert.deepEqual([r(2900300, 2900300), r(2900499, 2900499), r(2900200, 2900200), r(300, 300)], [2900000, 2900000, 2900000, 300], 'to‘liq narxdan yuqoriga chiqmaydi');
  assert.deepEqual([r(2266667, B, 0), r(2266667, B, 1000), r(2266667, B, 100), r(2266667, B, 'x'), r(2266667, B, null)], [2266667, 2267000, 2266700, 2266667, 2266667]);
});
const stuY = { _id: 'IQ-9100', studentId: 'IQ-9100', grade: 5, classLetter: 'A', lang: 'uz', name: 'Sinov Yaxlit', payStatus: '' };
const calc = (o, step, inv) => { const t = T.computeTuition(Object.assign({}, stuY, o.st), o.pv || {}, { month: o.month || '2026-11', priceMap: { 'uz-5': o.price || 3000000 }, flatAmount: 0,
    sickRate: 40000, sickNewRule: true, sickDaysFn: () => o.sick || 0, sickRefsFn: () => (o.sick ? { N1: DAYS.slice(0, o.sick) } : {}), monScoreFn: () => o.score ?? null, tenHolders: new Set(o.sib ? ['IQ-9100'] : []) });
  if (!t.skip) { T.applyReferralUnits(t, o.ref || 0, [], 300000); if (step != null) T.roundTuition(t, step, inv); } return plain(t); };
const invOf = (t, o) => Object.assign({ amount: t.net, paidAmount: 0, status: t.net === 0 ? 'paid' : 'pending', discountInfo: t.info, isGrant: !!t.isGrant, provider: t.isGrant ? 'grant' : '',
  baseAmount: t.base, grossAmount: t.gross, discountParts: t.parts }, o || {});
test('misol: 11/21 ish kuni — 1 571 429 → 1 571 500; farq yalpida va izohda, chegirma turlariga qo‘shilmaydi', () => {
  const o = { st: { activeFrom: '2026-11-16' }, sib: true }, a = calc(o), b = calc(o, 500);
  assert.equal(a.net, 1414286); assert.equal(b.net, 1414500); assert.equal(b.roundD, 214);
  assert.equal(b.info, 'Aka-uka · 10% · 11/21 ish kuni (prorata) · Yaxlitlash +214');
  assert.deepEqual(b.parts, a.parts); assert.equal(b.gross, a.gross + 214); assert.equal(b.discount, b.base - b.net);
  assert.equal(calc({ st: { activeFrom: '2026-11-16' } }, 500).net, 1571500);
  assert.equal(calc({}, 500).info, 'Chegirmasiz', 'karrali summa — izoh va summa avvalgidek');
  const g = calc({ pv: { specialCategory: 'olympiad' }, st: { activeFrom: '2026-11-16' } }, 500); assert.equal(g.net, 0); assert.equal(g.roundD, undefined);
  assert.deepEqual([T.invRoundOf(b.info), T.invRoundOf('x · Yaxlitlash −167'), T.invRoundOf('Chegirmasiz'), T.invRoundOf(null)], [214, -167, 0, 0]);
});
test('tasodifiy taqqoslash: eski va yangi hisob farqi — faqat yaxlitlash, qadamdan kichik; qolgan maydonlar bir xil', () => {
  let seed = 20261229; const rnd = n => (seed = (seed * 1103515245 + 12345) % 2147483648) % n;
  let n = 0, moved = 0, up = 0, down = 0;
  for (let i = 0; i < 6000; i++) {
    const p2 = x => String(x).padStart(2, '0'), mo = 1 + rnd(12), st = {};
    if (rnd(3) === 0) st.activeFrom = `2027-${p2(mo)}-${p2(1 + rnd(28))}`;
    if (rnd(4) === 0) { st.payStatus = ['chiqdi', 'muzlatilgan'][rnd(2)]; st.stopFrom = `2027-${p2(mo)}-${p2(1 + rnd(28))}`; }
    if (rnd(4) === 0) { const f = 1 + rnd(20); st.pauses = [{ from: `2027-${p2(mo)}-${p2(f)}`, to: `2027-${p2(mo)}-${p2(f + rnd(8))}` }]; }
    const cat = rnd(8), price = rnd(3) ? 100000 * (15 + rnd(30)) : 1500000 + rnd(2000000);
    const o = { month: `2027-${p2(mo)}`, st, price, sick: rnd(3) ? 0 : 1 + rnd(10), score: rnd(3) ? null : 85 + rnd(16), sib: !rnd(2), ref: rnd(5) ? 0 : 300000 * (1 + rnd(3)),
      pv: cat === 0 ? { specialCategory: 'teacher_child' } : cat === 1 ? { specialCategory: 'contract', contractAmount: 1000000 + rnd(2000000) } : cat === 2 ? { specialCategory: 'olympiad' } : {} };
    const a = calc(o), step = [500, 500, 500, 1000, 100][rnd(5)], b = calc(o, step), z = calc(o, 0);
    assert.deepEqual(z, a, 'qadam 0 — avvalgidek');
    if (a.skip) { assert.deepEqual(b, a); continue; }
    n++; const d = b.net - a.net, w = JSON.stringify([o, step, a.net, b.net]);
    assert.ok(Math.abs(d) < step, w); assert.equal(b.net % step, 0, w); assert.ok(b.net <= b.base, w); assert.equal(b.net === 0, a.net === 0, w);
    if (a.net >= step && a.net + step / 2 <= a.base) assert.ok(Math.abs(d) <= step / 2, w);
    assert.equal(b.net, b.gross - sum(b.parts), w); assert.equal(b.gross - a.gross, d, w); assert.equal(b.discount, b.base - b.net, w);
    for (const k of Object.keys(a)) if (!['net', 'gross', 'discount', 'info'].includes(k)) assert.deepEqual(b[k], a[k], k + w);
    assert.equal(T.invRoundOf(b.info), d, w);
    if (d) { moved++; if (d > 0) up++; else down++; }
    // eski faktura — qayta hisoblashda o'zgarmaydi; yangisi ham, qadam sozlamasi keyin o'zgarsa ham
    assert.equal(T.reconcileInvoice(invOf(a), calc(o, step, invOf(a))).changed, false, 'eski ' + w);
    for (const s2 of [step, 0, 100, 1000]) assert.equal(T.reconcileInvoice(invOf(b), calc(o, s2, invOf(b))).changed, false, 'yangi ' + w);
  }
  assert.ok(n > 4000 && moved > 1500 && up > 500 && down > 500, [n, moved, up, down].join());
});
test('«↻ Qayta hisoblash»: eski faktura faqat narxi haqiqatan o‘zgarsa yaxlitlanadi; tarkibi yangilansa — summasi o‘sha', () => {
  const o = { st: { activeFrom: '2026-11-16' } }, old = invOf(calc(o), { status: 'partial', paidAmount: 1571000 });
  assert.equal(old.amount, 1571429); assert.equal(T.reconcileInvoice(old, calc(o, 500, old)).changed, false, 'qisman to‘langan eski faktura');
  const cos = T.reconcileInvoice(Object.assign({}, old, { discountParts: { other: 1 } }), calc(o, 500, old));
  assert.equal(cos.changed, true); assert.equal(cos.amount, 1571429, 'faqat tarkib — summa o‘zgarmaydi');
  const disc = T.reconcileInvoice(old, calc(Object.assign({ sib: true }, o), 500, old));
  assert.deepEqual([disc.changed, disc.amount, disc.paidAmount, disc.creditExcess, disc.status], [true, 1414500, 1414500, 156500, 'paid'], 'chegirma berildi — yangi summa yaxlit');
  const stc = Object.assign({}, invOf(calc(o, 500)), { status: 'canceled', discountInfo: '[holat] chiqgan — shu oy hisob-faktura talab qilinmaydi' });
  assert.equal(T.reconcileInvoice(stc, calc(o, 500, stc)).amount, 1571500, 'qayta tiklangan faktura — o‘sha summa');
});
test('sahifa: yaratish va qayta hisoblash yaxlitlashni tavsiyadan KEYIN qo‘llaydi; qadam serverdan; taxminiy summalar ham shu qoida bilan', () => {
  assert.match(ADM, /const rRef=applyReferralUnits\(t, existRef\[sid\]\|\|0, pendingRef\[sid\]\|\|\[\], refUnit\);\n\s+const rawDisc=t\.discount; roundTuition\(t, ctx\.step\);/);
  assert.match(ADM, /roundTuition\(t, ctx\.step, inv\);[^\n]*\n\s+const rc=reconcileInvoice\(inv, t\);/);
  assert.equal((ADM.match(/roundTuition\(t0?, ctx\.step, inv\)/g) || []).length, 3);
  assert.equal((ADM.match(/[^.\w]computeTuition\(s, privOf\(sid\)/g) || []).length, 4, 'yangi hisoblash joyi qo‘shilsa — yaxlitlash ham');
  assert.match(ADM, /const step=await pmInvStep\(\);/); assert.match(ADM, /const ctx=\{ month, step, /);
});

// ---- Korpus: migration/test-inv-parts.sql bilan bir xil ----
const MARK_A = "select $korpus$", MARK_B = "$korpus$::jsonb";
function corpusText(rows) { return '[\n' + rows.map(r => JSON.stringify(r)).join(',\n') + '\n]'; }
test('korpus migration/test-inv-parts.sql dagi bilan BIR XIL (baza shu fakturalardan aynan shu tarkibni chiqaradi)', () => {
  const rows = ROWS.filter(r => !r.t.skip).map(corpusRow);
  const sqlText = readFileSync(SQL_URL, 'utf8');
  const a = sqlText.indexOf(MARK_A), b = sqlText.indexOf(MARK_B);
  assert.ok(a >= 0 && b > a, 'test-inv-parts.sql: korpus bloki topilmadi');
  const want = corpusText(rows);
  if (process.env.INV_PARTS_WRITE === '1') {
    writeFileSync(SQL_URL, sqlText.slice(0, a + MARK_A.length) + want + sqlText.slice(b));
    return;
  }
  const have = sqlText.slice(a + MARK_A.length, b);
  assert.equal(have, want, 'korpus eskirgan: computeTuition ataylab o‘zgargan bo‘lsa — INV_PARTS_WRITE=1 node --test assets/js/inv-parts.test.mjs');
});

// ---- Audit 2026-12-15 (A3-F3): 2 farzandli oilada aka-uka 10% «slot»i — to'langan faktura slotni USHLAYDI ----
//   1-dekabr: A ning noyabr monitoringi hali tasdiqlanmagan (ball yo'q), B — 85 -> slot A ga (past ball), A 2 700 000 to'laydi. Keyin A
//   ning monitoringi 88 bilan tasdiqlanadi -> «↻ Qayta hisoblash» slotni B ga berib, B ning kutilayotgan fakturasini ham 2 700 000 qilardi:
//   A ning to'langan fakturasi tegilmaydi (narx oshsa qarz tiklanmaydi) -> oila ikki marta 10% (~300 000 ortiqcha), ogohlantirishsiz.
const SIB = (() => {
  const ctx = vm.createContext({ tkDay: d => String(d || '').slice(0, 10) });
  const names = [...NAMES, 'pmNormPhone', 'pmValidPhone', 'pmSurnameStems', 'computeSiblingSet', 'sibSlotHeld'];
  vm.runInContext(names.map(decl).join('\n') + '\n;this.__s = { computeTuition, computeSiblingSet, sibSlotHeld: typeof sibSlotHeld === "function" ? sibSlotHeld : null };', ctx);
  return ctx.__s;
})();
const SA = { _id: 'IQ-0911', studentId: 'IQ-0911', name: 'Sinov Karimov Ali', grade: 5, classLetter: 'A', lang: 'uz', payStatus: '' };
const SB = { _id: 'IQ-0912', studentId: 'IQ-0912', name: 'Sinov Karimova Laylo', grade: 5, classLetter: 'B', lang: 'uz', payStatus: '' };
const SC = { _id: 'IQ-0913', studentId: 'IQ-0913', name: 'Sinov Karimov Vali', grade: 5, classLetter: 'A', lang: 'uz', payStatus: 'chiqdi', stopFrom: '2026-11-20' };
const SIB_PRIV = { parentPhone: '+998 00 123 45 67', fatherName: 'Sinov Karimov Bobur' };
const sibPriv = () => SIB_PRIV;
// Qayta hisoblash (pmLoadCtx + recalc) kabi: oy fakturalaridan ushlangan slot -> oila slotlari -> har bolaning yangi narxi.
function sibRecalc(studs, scores, invs) {
  const held = SIB.sibSlotHeld ? SIB.sibSlotHeld(invs) : new Set();
  const canBill = s => !SIB.computeTuition(s, {}, { month: '2026-12', priceMap: { 'uz-5': 3000000 } }).skip;
  const r = SIB.computeSiblingSet(studs, sibPriv, s => (scores[s.studentId] ?? null), canBill, () => 0, held.size ? (sid => held.has(String(sid))) : null);
  const ctx = { month: '2026-12', priceMap: { 'uz-5': 3000000 }, flatAmount: 0, sickRate: 40000, tenHolders: r.tenHolders, monScoreFn: sid => scores[sid] ?? null };
  const net = {}; studs.forEach(s => { const t = SIB.computeTuition(s, SIB_PRIV, ctx); if (!t.skip) net[s.studentId] = t.net; });
  return { holders: [...r.tenHolders].sort(), conflicts: [...r.conflicts], net };
}
const paidSib = (sid, paid) => ({ studentId: sid, status: paid >= 2700000 ? 'paid' : 'partial', amount: 2700000, paidAmount: paid, pctApplied: 0.1, discountInfo: 'Aka-uka · 10%', discountParts: { siblings: 300000 }, provider: 'click' });
const pendFull = sid => ({ studentId: sid, status: 'pending', amount: 3000000, paidAmount: 0, pctApplied: 0, discountInfo: 'Chegirmasiz', discountParts: {}, provider: '' });

test('A3-F3: aka-uka slot yordamchisi (sibSlotHeld) topildi', () => { assert.equal(typeof SIB.sibSlotHeld, 'function'); });
test('A3-F3: 1-dekabr A (ball yo‘q) slotni oladi va 10% bilan TO‘LAYDI; keyin ball 88 — qayta hisoblash slotni B ga KO‘CHIRMAYDI (bitta 10%)', () => {
  const d1 = sibRecalc([SA, SB], { 'IQ-0912': 85 }, []);   // 1-dekabr: avvalgidek — past ball (yo'q) A ga
  assert.deepEqual(d1.holders, ['IQ-0911']);
  assert.deepEqual(plain(d1.net), { 'IQ-0911': 2700000, 'IQ-0912': 3000000 });
  const r = sibRecalc([SA, SB], { 'IQ-0911': 88, 'IQ-0912': 85 }, [paidSib('IQ-0911', 2700000), pendFull('IQ-0912')]);
  assert.deepEqual(r.holders, ['IQ-0911'], 'slot to‘langan fakturada qoladi');
  assert.equal(r.net['IQ-0912'], 3000000, 'B ning kutilayotgan fakturasi 10% olmaydi — oila ikki marta chegirma olmaydi');
});
test('A3-F3: qisman to‘langan (10% bilan) faktura ham slotni ushlaydi; to‘lanmagan (pending) — ushlamaydi (slot ko‘chadi, A qayta narxlanadi)', () => {
  const p = sibRecalc([SA, SB], { 'IQ-0911': 88, 'IQ-0912': 85 }, [paidSib('IQ-0911', 1000000), pendFull('IQ-0912')]);
  assert.deepEqual(p.holders, ['IQ-0911']);
  const q = sibRecalc([SA, SB], { 'IQ-0911': 88, 'IQ-0912': 85 }, [Object.assign(paidSib('IQ-0911', 0), { status: 'pending' }), pendFull('IQ-0912')]);
  assert.deepEqual(q.holders, ['IQ-0912'], 'pul tushmagan — oddiy qoida (past ball)');
  assert.deepEqual(plain(q.net), { 'IQ-0911': 3000000, 'IQ-0912': 2700000 }, 'bitta 10%: A to‘liq narxga qaytadi');
});
test('A3-F3: 3 farzandli oila ikkiga tushdi, ikkalasi 10% bilan to‘lagan — avtomatik tuzatib bo‘lmaydi: bitta slot + ogohlantirish', () => {
  const r = sibRecalc([SA, SB, SC], { 'IQ-0911': 88, 'IQ-0912': 85 }, [paidSib('IQ-0911', 2700000), paidSib('IQ-0912', 2700000)]);
  assert.equal(r.holders.length, 1);
  assert.ok(r.conflicts.some(c => /IQ-0911/.test(c) && /IQ-0912/.test(c) && /qo‘lda tekshiring/.test(c)), 'qo‘lda tekshirish eslatmasi: ' + r.conflicts.join(' | '));
});
test('A3-F3: generatsiya va qayta hisoblash ushlangan slotni pmLoadCtx ga uzatadi', () => {
  assert.equal((ADM.match(/await pmLoadCtx\(month, students, amount, held\)/g) || []).length, 2);
  assert.match(ADM, /^async function pmLoadCtx\(month, students, amount, held\)\{/m);
  assert.match(ADM, /computeSiblingSet\(students, privOf, [^\n]*\(held && held\.size\) \? \(sid=>held\.has\(String\(sid\)\)\) : null\)/);
});
