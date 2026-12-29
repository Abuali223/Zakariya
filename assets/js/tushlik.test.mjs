// tushlik.test.mjs — «yarim kun ishlagan xodimdan tushlik ushlanmaydi» (2027-01 dan) va oldingi oylar so'migacha o'zgarmasligi.
//   admin.html'dagi HAQIQIY attMetrics mustaqil model bilan solishtiriladi: model formuladan emas, smenaning har daqiqasini birma-bir
//   sanab chiqadi (ishda / kelmagan / tushlik / tanaffus).      node --test assets/js/tushlik.test.mjs        Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
function decl(name) {
  const L = ADM.split('\n');
  const i = L.findIndex(l => l.startsWith(`function ${name}(`) || new RegExp(`^(const|let) ${name}\\s*=`).test(l));
  if (i < 0) return '';
  const out = [L[i]];
  for (let j = i + 1; j < L.length; j++) { const l = L[j]; if (l === '' || /^\s/.test(l)) { out.push(l); continue; } if (l.startsWith('}')) out.push(l); break; }
  return out.join('\n');
}
const P = (() => {
  const ctx = vm.createContext({ todayStr: () => '2027-12-31', tkDay: d => String(d || '').slice(0, 10) });
  const names = ['SA_WORKDAYS', 'SA_RULES', 'SA_LUNCH_FROM', 'saLunchCut', 'saLunchNote', 'hmToMin', 'personRules', '_saDate', 'saWorkdaysFor', '_pausesOf', 'inPause', 'billingInterval',
    'scanBreakMin', 'SA_NOT_ARRIVAL', 'saArrival', 'tzHMParts', 'saMin', 'saWallMs', 'saShiftScans', 'attMetrics'];
  vm.runInContext('let SA_HOLIDAYS=new Map();\n' + names.map(decl).join('\n') + '\n;this.__p={ attMetrics, SA_RULES, SA_LUNCH_FROM, saLunchNote };', ctx);
  return ctx.__p;
})();
const plain = v => JSON.parse(JSON.stringify(v));
const p2 = n => String(n).padStart(2, '0');
const hm = m => `${p2(Math.floor(m / 60))}:${p2(m % 60)}`;
const day = (d, list) => list.map(([status, t], i) => ({ day: d, status, ts: `${d}T${hm(t)}:${p2(i)}+05:00` }));
const T = s => { const [h, m] = s.split(':').map(Number); return h * 60 + m; };

// ---- Mustaqil model: bitta kun uchun ushlanadigan daqiqa. lunch — yangi qoida.
//   Har daqiqa: smena ichidami, tushlikmi (smenaning o'rtadagi `brk` daqiqasi), xodim keldimi / ketdimi / tanaffusdami.
function modelDay({ start, end, brk, came, left, pauses, lunch }) {
  const span = end - start, norm = Math.max(0, span - brk), b = Math.min(brk, span), l0 = start + Math.floor((span - b) / 2);
  let late = 0, early = 0, eaten = 0, out = 0;
  for (let m = start; m < end; m++) {
    const isLunch = lunch && m >= l0 && m < l0 + b;
    if (came != null && m < came) { if (isLunch) eaten++; else late++; }
    else if (left != null && m >= left) { if (isLunch) eaten++; else early++; }
    else if (pauses.some(([a, c]) => m >= a && m < c)) out++;
  }
  if (left != null && left < start) early += start - left;   // smena boshlanmasdan ketgan — soat bo'yicha (avvalgidek)
  const miss = Math.max(0, late - 10) + Math.max(0, early - 10) + Math.max(0, out - (brk - eaten));
  return { miss: Math.min(norm, miss), norm };
}
const rnd = seed => () => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; };

test('tasodifiy kunlar: 2027-01 dan — tushliksiz model, 2026-12 va oldin — eski model (so‘migacha); yangi ushlanma eskisidan oshmaydi', () => {
  const r = rnd(20271), ri = (a, b) => a + Math.floor(r() * (b - a + 1));
  let less = 0;
  for (let k = 0; k < 6000; k++) {
    const start = ri(6, 11) * 60 + ri(0, 3) * 15, end = start + ri(8, 40) * 15, brk = [0, 30, 45, 60, 60, 60, 75, 90][ri(0, 7)];
    const salary = ri(20, 120) * 100000, came = ri(start - 20, end - 1);
    const left = r() < 0.15 ? null : ri(came + 1, end + 30);
    const pauses = []; const stop = left == null ? end : Math.min(left, end);
    if (r() < 0.5 && stop - came > 20) { const a = ri(came + 1, stop - 10), c = ri(a + 1, stop - 1); if (a >= start) pauses.push([a, c]); }
    const list = [['in', came], ...pauses.flatMap(([a, c]) => [['out', a], ['in', c]]), ...(left == null ? [] : [['out', left]])];
    P.SA_RULES.allowedBreakMin = brk;
    const who = { workStart: hm(start), workEnd: hm(end), workDays: '3' };   // faqat chorshanba: bitta kun skanli, qolganlari yo'qlama
    const got = {};
    for (const [mon, d, lunch] of [['2026-11', '2026-11-04', false], ['2026-12', '2026-12-09', false], ['2027-01', '2027-01-06', true], ['2027-02', '2027-02-10', true]]) {
      const dm = plain(P.attMetrics({ [d]: day(d, list) }, null, mon, salary, who, null, null, null));
      const { miss, norm } = modelDay({ start, end, brk, came: came > start ? came : null, left: left != null && left < end ? left : null, pauses, lunch });
      const ctxt = JSON.stringify({ mon, start: hm(start), end: hm(end), brk, list: list.map(x => [x[0], hm(x[1])]) });
      const wd = dm.fullWD, perMin = norm > 0 ? salary / (wd * norm) : 0;
      assert.equal(dm.partialAmt, Math.round(miss * perMin), ctxt);
      assert.equal(dm.total, Math.round((wd - 1) * Math.round(salary / wd)) + Math.round(miss * perMin), ctxt);
      assert.ok(dm.partialAmt <= dm.dailyRate + 1, 'bir kunlik haqdan oshmaydi ' + ctxt);
      if (!lunch) assert.equal(dm.lunchMin, 0);
      got[mon] = { miss, dm };
    }
    assert.ok(got['2027-01'].miss <= got['2026-12'].miss); if (got['2027-01'].miss < got['2026-12'].miss) less++;
  }
  P.SA_RULES.allowedBreakMin = 60;
  assert.ok(less > 1000, 'tushlik qoplangan kunlar yetarlicha: ' + less);
});

// Ish 08:00–17:00, tushlik 60 daqiqa, kunlik haq 200 000 (oy = 21 yoki 23 ish kuni × 200 000). [skanlar, eski ushlanma, yangi ushlanma]
const EX = [
  ['12:00 da ketdi (tushlikkacha ishladi)', [['in', '08:00'], ['out', '12:00']], 120833, 95833],
  ['13:00 da keldi (tushlikdan keyin ishladi)', [['in', '13:00'], ['out', '17:00']], 120833, 95833],
  ['12:30 da ketdi (roppa-rosa yarim smena)', [['in', '08:00'], ['out', '12:30']], 108333, 95833],
  ['10:00 da keldi (tushlik ichida emas)', [['in', '10:00'], ['out', '17:00']], 45833, 45833],
  ['tushlikka 11:00–12:00 chiqdi, 12:00 da ketdi (tushlik bir marta)', [['in', '08:00'], ['out', '11:00'], ['in', '12:00'], ['out', '12:01']], 120417, 120417],
];
test('namunalar so‘mda: yarim kun ≈ kunlik haqning yarmi, dekabr — avvalgidek', () => {
  P.SA_RULES.allowedBreakMin = 60;
  for (const [name, scans, old, neu] of EX) {
    for (const [mon, d, want] of [['2026-12', '2026-12-09', old], ['2027-01', '2027-01-06', neu]]) {
      const wd = mon === '2026-12' ? 23 : 21;
      const dm = plain(P.attMetrics({ [d]: day(d, scans.map(([s, t]) => [s, T(t)])) }, null, mon, wd * 200000, {}, null, null, null));
      assert.equal(dm.fullWD, wd); assert.equal(dm.dailyRate, 200000); assert.equal(dm.partialAmt, want, `${mon}: ${name}`);
    }
  }
});

test('o‘zgarmaydi: tungi smena, erkin ish soati, «O‘z hisobidan» daqiqasi, «Sababli», kamera ishlamagan kun, skansiz kun', () => {
  P.SA_RULES.allowedBreakMin = 60;
  const run = (mon, d, byDay, who, bm, cam) => { const x = plain(P.attMetrics(byDay, null, mon, 4400000, who, bm, cam, null)); return [x.lateMin, x.earlyMin, x.breakMin, x.lunchMin, x.workedMin % 1]; };
  const both = (list, who, bm, camOn, nextList) => [['2026-12', '2026-12-09', '2026-12-10'], ['2027-01', '2027-01-06', '2027-01-07']].map(([mon, d, n]) =>
    run(mon, d, { [d]: day(d, list), ...(nextList ? { [n]: day(n, nextList) } : {}) }, { workDays: '3', ...who }, bm ? { [d]: bm } : null, camOn ? new Set([d]) : null));
  let [a, b] = both([['in', T('20:00')]], { workStart: '20:00', workEnd: '08:00' }, null, false, [['out', T('02:00')]]);
  assert.deepEqual(a, [0, 350, 0, 0, 0]); assert.deepEqual(b, a, 'tungi smena');
  [a, b] = both([['in', T('08:00')], ['out', T('12:00')]], { flexibleHours: '1' }); assert.deepEqual(a, [0, 0, 0, 0, 0]); assert.deepEqual(b, a, 'erkin ish soati');
  [a, b] = both([['in', T('08:00')], ['out', T('12:00')]], {}, null, true); assert.deepEqual(a, [0, 0, 0, 0, 0]); assert.deepEqual(b, a, 'kamera ishlamagan kun');
  [a, b] = both([], {}, { type: 'personal', awayMin: 300 }); assert.deepEqual(a, [0, 0, 300, 0, 0]); assert.deepEqual(b, a, 'skansiz kun, «O‘z hisobidan»');
  [a, b] = both([['in', T('08:00')], ['out', T('17:00')]], {}, { type: 'personal', awayMin: 90 }); assert.deepEqual(a, [0, 0, 90, 0, 0]); assert.deepEqual(b, a, '«O‘z hisobidan»');
  [a, b] = both([['in', T('08:00')], ['out', T('10:00')], ['in', T('13:00')], ['out', T('17:00')]], {}, { type: 'excused' }); assert.deepEqual(a, [0, 0, 0, 0, 0]); assert.deepEqual(b, a, '«Sababli»');
});

test('izoh: hisobot ostidagi qator faqat 2027-01 dan', () => {
  assert.equal(P.SA_LUNCH_FROM, '2027-01'); assert.equal(P.saLunchNote('2026-12'), ''); assert.match(P.saLunchNote('2027-01'), /tushlik ushlanmaydi/);
  assert.equal((ADM.match(/\$\{saLunchNote\(mon\)\}/g) || []).length, 2, 'ekran va PDF izohida');
  assert.equal((ADM.match(/tushlik \$\{(o\.)?dm\.lunchMin\}d ushlanmadi/g) || []).length, 2, 'hisobot katagi va maosh oynasida');
});
