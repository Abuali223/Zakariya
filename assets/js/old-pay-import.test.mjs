// old-pay-import.test.mjs — Google Sheets'dan eski tushum importi: o'qish, moslash, solishtirish. Ismlar va summalar TO'QIMA.
import test from 'node:test'; import assert from 'node:assert/strict'; import fs from 'node:fs'; import vm from 'node:vm';
import * as M from './old-pay-import.js';
const ctx = {}; ctx.window = ctx; ctx.self = ctx; vm.createContext(ctx); vm.runInContext(fs.readFileSync(new URL('../../vendor/xlsx/xlsx.mini.min.js', import.meta.url), 'utf8'), ctx);
const X = ctx.XLSX, CFG = { from: '2026-07-01', to: '2026-12-23' };
const HEAD = [' Student ID', 'Student Name', 'Class / Grade', 'Paid - Cash', 'Paid - POS', 'Paid - Click', 'Paid - Uzum', 'Paid - Bank Transfer', 'Total Paid', 'Payment Date', 'Receipt No / Notes'];
// qator: [id, ism, sinf, naqd, pos, click, uzum, bank, sana, izoh]; summa {f:'1+2'} — formula. Kitob haqiqiy .xlsx baytlari orqali o'tkaziladi.
function book(sheets) {
  const wb = X.utils.book_new();
  for (const [name, rows] of Object.entries(sheets)) {
    const ws = X.utils.aoa_to_sheet([['Hisobot'], HEAD, ...rows.map(r => [...r.slice(0, 8).map(v => (v && v.f ? null : v)), null, r[8], r[9]])]);
    rows.forEach((r, i) => r.forEach((v, c) => { if (v && v.f) ws[X.utils.encode_cell({ r: i + 2, c })] = { t: 'n', f: v.f, v: v.v == null ? v.f.split('+').reduce((a, b) => a + Number(b), 0) : v.v }; }));
    X.utils.book_append_sheet(wb, ws, name);
  }
  return X.read(new Uint8Array(X.write(wb, { type: 'array', bookType: 'xlsx' })), { type: 'array' });
}
const row = (id, name, pay, date, note) => [id, name, '3A', pay.cash, pay.pos, pay.click, pay.uzum, pay.bank, date, note];
const STU = [{ studentId: 'IQ-9001', name: 'Testov Sardor Akmal o‘g‘li', grade: 3, classLetter: 'A' }, { studentId: 'IQ-9002', name: 'Namunayeva Lola', grade: 3, classLetter: 'A' },
  { studentId: 'IQ-9003', name: 'Sinovchi Hasan', grade: 5, classLetter: 'B' }, { studentId: 'IQ-9004', name: 'Sinovchi Husan', grade: 5, classLetter: 'B' }];
const IDX = M.studentIndex(STU);
const site = (pays, x) => Object.assign({ from: CFG.from, to: CFG.to, pays, voided: [], debts: Object.fromEntries(STU.map(s => [s.studentId, [9e7, 0]])), kassaDays: [] }, x);
const rec = (rows, pays, x, ch) => M.reconcile(M.parseBook(book({ 'Oktyabr tushum': rows }), CFG).items, site(pays || [], x), IDX, ch);
const A = (c, d, n) => row('IQ-9001', 'Testov Sardor', c, d, n);

test('varaqlar: oy nomi, sarlavha, boshqa varaqlar tashlanadi', () => {
  const b = M.parseBook(book({ 'Sentyabr tushum': [A({ cash: 1000000 }, '05.09.2026')], 'Октябрь приход': [A({ pos: 500000 }, '06.10.2026')], 'Dekabr xarajat': [A({ cash: 7 }, '01.12.2026')], 'Yanvar tushum': [A({ cash: 7 }, '01.01.2027')] }), CFG);
  assert.deepEqual(b.sheets.map(s => [s.month, s.n, s.sum]), [[9, 1, 1000000], [10, 1, 500000]]); assert.deepEqual(b.problems, []);
  assert.deepEqual(b.items.map(i => [i.id, i.method, i.date, i.dateSure, i.r]), [['IQ-9001', 'cash', '2026-09-05', true, 3], ['IQ-9001', 'terminal', '2026-10-06', true, 3]]);
});
test('ustunsiz varaq va boshqa yil jadvali o‘qilmaydi', () => {
  const wb = X.utils.book_new(); X.utils.book_append_sheet(wb, X.utils.aoa_to_sheet([['a', 'b'], [1, 2]]), 'Oktyabr tushum');
  assert.match(M.parseBook(wb, CFG).problems[0], /ustunlar topilmadi/);
  const b = M.parseBook(book({ 'Oktyabr tushum': [A({ cash: 1 }, '05.10.2024'), A({ cash: 2 }, '06.10.2024')] }), CFG); assert.equal(b.items.length, 0); assert.match(b.problems[0], /boshqa yil/);
  assert.match(M.parseBook(book({ Boshqa: [] }), CFG).problems[0], /topilmadi/);
});
test('iyul va avgustda oldindan to‘langanlar: sentyabr varag‘ida ham, o‘tgan yil jadvalining o‘z varag‘ida ham', () => {
  const b = rows => M.parseBook(book(rows), CFG), it = x => x.items.map(i => [i.m, i.date, i.dateSure]);
  assert.deepEqual(it(b({ 'Sentyabr tushum': [A({ cash: 1 }, '16.07.2026'), A({ cash: 2 }, '14.08.26'), A({ pos: { f: '3+4' } }, '21.07.2026, 04.08.26')] })), [[9, '2026-07-16', true], [9, '2026-08-14', true], [9, '2026-07-21', true], [9, '2026-08-04', true]]);
  const P = [A({ cash: 9 }, '05.03.2026')], old = b({ 'Mart tushum': P, 'Iyul tushum': [A({ cash: 1 }, '16.07.2026')], 'Avgust tushum': [A({ cash: 2 }, '14.08')], 'Sentyabr tushum': [A({ cash: 3 }, '05.09')] });
  assert.deepEqual(it(old), [[7, '2026-07-16', true], [8, '2026-08-14', true]]); assert.equal(old.items[0].ym, '2026-07'); assert.match(old.problems[0], /«Sentyabr tushum»: fayl o‘tgan o‘quv yili/);
  assert.equal(b({ 'Mart tushum': P, 'Sentyabr tushum': [A({ cash: 3 }, '05.09.2025')] }).items.length, 0, 'yili yozilgan o‘tgan yil varag‘i');
  assert.equal(b({ 'Mart tushum': P, 'Sentyabr tushum': [A({ cash: 3 }, '05.09.2026')] }).items.length, 1, 'bitta faylda butun kalendar yili');
  assert.equal(b({ 'Yanvar tushum': P, 'Sentyabr tushum': [A({ cash: 3 }, '05.09')] }).items.length, 1, 'yanvar boshida shu yil jadvali');
  assert.equal(b({ 'Iyun tushum': [A({ cash: 1 }, '16.06.2026')] }).items.length, 0, 'iyun — oraliqdan oldin');
});
test('summa kataklari', () => {
  const p = c => M.cellParts(c);
  assert.deepEqual(p({ t: 'n', v: 2900000, f: '960000+1940000' }).parts, [960000, 1940000]); assert.deepEqual(p({ t: 's', v: '1 200 000 so‘m' }).parts, [1200000]);
  assert.deepEqual(p({ t: 's', v: '1.200.000' }).parts, [1200000]); assert.deepEqual(p({ t: 'n', v: -5 }), { parts: [], minus: true }); assert.equal(p({ t: 's', v: '12 ta' }).bad, true);
  assert.deepEqual(p({ t: 'n', v: 9, f: 'SUM(A1:A3)' }).parts, []); assert.deepEqual(p(undefined).parts, []); assert.deepEqual(p({ t: 'n', v: 500, f: 'B2*2' }).parts, [500]);
  assert.deepEqual(p({ t: 'n', v: 300, f: '100+100' }), { parts: [300], bad: true });
});
test('sana matnlari', () => {
  const d = (v, m) => { const x = M.parseDates({ t: typeof v === 'number' ? 'n' : 's', v }, m || 10, 2026); return x.list.map(q => q.d.slice(5) + (q.sure ? '' : '?')).join(' '); };
  assert.equal(d('05.10.2026'), '10-05'); assert.equal(d('5/10/26'), '10-05'); assert.equal(d('05.10'), '10-05'); assert.equal(d('05.10.2026, 20.10.26'), '10-05 10-20'); assert.equal(d('05.10.26.12.10.26'), '10-05 10-12');
  assert.equal(d('05.10.2025'), '10-05?'); assert.equal(d('05.03.2026'), '03-05?'); assert.equal(d('31.02.2026'), ''); assert.equal(d('keldi'), ''); assert.equal(d(29.0926, 9), '09-29'); assert.equal(d(8, 9), '');
  const serial = iso => Math.round(Date.parse(iso) / 864e5) + 25569;
  assert.equal(d(serial('2026-10-05')), '10-05'); assert.equal(d(serial('2026-07-12'), 12), '12-07?');
  assert.equal(d(serial('2026-09-07'), 9), '09-07?', '07.09 yoki 09.07 (iyul) — odam tasdiqlaydi'); assert.equal(d(serial('2026-09-17'), 9), '09-17'); assert.equal(d('16.07.2026', 9), '07-16');
  assert.equal(M.parseDates({ t: 's', v: '05.10.26 va 7' }, 10, 2026).list[0].sure, false);
});
test('qismlar va sanalar', () => {
  const it = r => M.parseBook(book({ 'Oktyabr tushum': [r] }), CFG).items.map(i => [i.method, i.amount, i.date.slice(5), i.dateSure, i.cand.length]);
  assert.deepEqual(it(A({ pos: { f: '900000+1100000' } }, '05.10.26 20.10.26')), [['terminal', 900000, '10-05', true, 1], ['terminal', 1100000, '10-20', true, 1]]);
  assert.deepEqual(it(A({ cash: 100, bank: 200 }, '05.10.2026')).map(x => x.slice(2, 4)), [['10-05', true], ['10-05', true]]);
  assert.deepEqual(it(A({ cash: 100, bank: 200 }, '05.10.26, 06.10.26')).map(x => x.slice(2)), [['', false, 2], ['', false, 2]], 'qaysi usul qaysi sanada — odam tanlaydi');
  assert.deepEqual(it(A({ pos: { f: '100+200' } }, '05.10.2026')).map(x => x.slice(2, 4)), [['10-05', false], ['10-05', false]]);
});
test('ismlar: kirill/lotin, tartib, imlo; aniq bo‘lmasa odam tanlaydi', () => {
  const m = (id, name) => M.matchStudent({ id, name }, IDX);
  assert.equal(m('IQ-9001', 'Сардор Тестов').sid, 'IQ-9001'); assert.equal(m('iq-9002', 'NAMUNAEVA Lola').sid, 'IQ-9002');
  const no = m('', 'Testov Sardor'); assert.equal(no.sid, ''); assert.equal(no.cand[0].sid, 'IQ-9001'); assert.match(no.why, /ID yo‘q/);
  const other = m('IQ-9002', 'Testov Sardor'); assert.equal(other.sid, ''); assert.deepEqual(other.cand.map(s => s.sid), ['IQ-9001', 'IQ-9002']); assert.match(other.why, /boshqa ism/);
  assert.equal(m('IQ-7777', 'Begona Odam').sid, ''); assert.equal(m('IQ-9001', 'Sardor').sid, '', 'bitta so‘z yetarli emas');
  assert.equal(M.studentIndex([STU[0], STU[0]]).byId.get('IQ-9001'), null, 'takror ID ishonilmaydi');
});
test('saytda bor — qayta yozilmaydi', () => {
  const one = [A({ pos: 1000000 }, '05.10.2026')], st = p => rec(one, [p])[0].st;
  assert.equal(st(['a', 'IQ-9001', '2026-10-05', 1000000, 'terminal', false]), 'have'); assert.equal(st(['a', 'IQ-9001', '2026-10-12', 1000000, 'cash', false]), 'have');
  assert.equal(st(['a', 'IQ-9001', '2026-11-10', 1000000, 'terminal', false]), 'ask', 'boshqa sana — tekshiriladi'); assert.equal(st(['a', 'IQ-9001', '2026-10-06', 700000, 'cash', false]), 'ask', 'jadvalda yo‘q to‘lov yonida');
  assert.equal(st(['a', '', '2026-10-05', 1000000, 'terminal', false]), 'ask', 'biriktirilmagan'); assert.equal(st(['a', 'IQ-9002', '2026-10-05', 1000000, 'terminal', false]), 'ask'); assert.equal(st(['a', 'IQ-9002', '2026-10-20', 1000000, 'terminal', false]), 'new');
  assert.equal(rec(one, [])[0].st, 'new');
});
test('bitta sayt to‘lovi bitta qatorga; bo‘lib/birga yozilganlar', () => {
  const two = [A({ pos: { f: '1000000+1000000' } }, '05.10.26 15.10.26')];
  assert.deepEqual(rec(two, [['a', 'IQ-9001', '2026-10-15', 1000000, 'terminal', false]]).map(r => r.st), ['new', 'have']);
  assert.deepEqual(rec(two, [['a', 'IQ-9001', '2026-10-15', 2000000, 'terminal', false]]).map(r => r.st), ['have', 'have']);
  assert.equal(rec([A({ bank: 3000000 }, '05.10.2026')], [['a', 'IQ-9001', '2026-10-05', 1000000, 'bank', false], ['b', 'IQ-9001', '2026-10-07', 2000000, 'bank', false]])[0].st, 'have');
});
test('sana, oraliq, qarz, kassa kuni, takror qator', () => {
  const r = rec([A({ cash: 100 }, '')])[0]; assert.equal(r.st, 'ask'); assert.equal(r.block, true);
  const h = r.it.h, c = rec([A({ cash: 100 }, '')], [], {}, new Map([[h, { date: '2026-10-09' }]]))[0]; assert.equal(c.st, 'new'); assert.equal(c.date, '2026-10-09');
  assert.equal(rec([A({ cash: 100 }, '15.08.2026')])[0].st, 'new', 'avgust ham ochiq'); assert.equal(rec([A({ cash: 100 }, '15.08.2026')], [], { from: '2026-09-01' })[0].st, 'out', 'davr qulfi keyinroq bo‘lsa');
  assert.equal(rec([A({ cash: 100 }, '24.12.2026')])[0].st, 'out');
  const o = rec([A({ cash: 100 }, '05.10.2026')], [], { debts: { 'IQ-9001': [50, 0] } })[0]; assert.equal(o.st, 'ask'); assert.equal(o.block, false); assert.match(o.why[0], /avans/);
  assert.match(rec([A({ cash: 100 }, '05.10.2026')], [], { kassaDays: ['2026-10-05'] })[0].why[0], /kassa/i);
  assert.deepEqual(rec([A({ cash: 100 }, '05.10.2026'), A({ cash: 100 }, '05.10.2026')]).map(x => x.st), ['new', 'ask']);
});
test('avval import qilingan va bekor qilingan qator; iz barqaror', () => {
  const R = [A({ cash: 100 }, '05.10.2026'), A({ cash: 100 }, '25.10.2026')], a = rec(R), h = a.map(x => x.it.h);
  assert.ok(h.every(x => /^[a-z0-9]{22}$/.test(x)) && h[0] !== h[1]); assert.equal(rec([A({ cash: 100 }, '06.10.2026')])[0].it.h, h[0], 'sana tuzatilsa ham o‘sha qator');
  const z = rec(R, [['man_old_i' + h[0], 'IQ-9001', '2026-12-01', 100, 'cash', true]]); assert.deepEqual(z.map(x => x.st), ['have', 'new']);
  assert.equal(rec(R, [['man_old_i' + h[0] + '_2', 'IQ-9001', '2026-12-01', 100, 'cash', true]])[0].st, 'have');
  assert.match(rec(R, [], { voided: ['man_old_i' + h[1]] })[1].why[0], /bekor qilingan/);
});
test('serverga ketadigan qator', () => {
  const p = M.toPayload(rec([A({ click: 100 }, '05.10.2026', 'KV-1')])[0]); assert.deepEqual(Object.keys(p).sort(), ['amount', 'date', 'h', 'imp', 'known', 'method', 'note', 'sid']);
  assert.equal(p.note, 'Google Sheets, Oktabr, 3-qator: KV-1'); assert.deepEqual(p.imp, { m: '2026-10', r: '3', id: 'IQ-9001' }); assert.deepEqual(M.chunks([1, 2, 3], 2), [[1, 2], [3]]);
});
