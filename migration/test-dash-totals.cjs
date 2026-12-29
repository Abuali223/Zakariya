#!/usr/bin/env node
// =====================================================================
// test-dash-totals.cjs — R10-8 (audit 2026-12-17): Direktor bosh sahifasi («Statistika») jamlari — bazadagi public.dash_fin_totals
//   (migration/dash-totals.sql) va admin.html dagi avvalgi to'liq yuklash hisobi (zaxira yo'l: paidAmt, oylik yig'im, joriy oy hisoblangani va
//   qarzi, cashByMethod, qarz yoshi — debtAgingCalc, dv2DebtAging kabi) BIR XIL natija berishi shart: bosh sahifa raqamlari o'zgarmasin.
//   admin.html dan HAQIQIY dashFinData (va yordamchilari) ajratib olinadi va IKKI rejimda ishlatiladi: (1) server funksiyasi yo'q — invoices /
//   payments to'liq yuklanadi (soxta loadCol bazadagi qatorlarni beradi); (2) rpc bazadagi dash_fin_totals javobini beradi.
//   Ma'lumot: bazadagi mavjud qatorlar (masalan, hajm sinovi — audit3/r10/gen-volume.sql) + ~2500 tasodifiy va chegaraviy faktura va to'lov
//   (eski NOT VALID cheklovlarga to'g'ri kelmaydigan legacy qiymatlar ham: noto'g'ri oy, manfiy to'langan, NULL holat, NaN), vaqtinchalik
//   tranzaksiyada triggerlarsiz qo'yiladi va oxirida ROLLBACK. Bir nechta (joriy oy, bugun) juftligi: 10-sanagacha / keyin, oy oxiri,
//   brauzer oyi Toshkentdan orqada / oldinda.
//   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" node migration/test-dash-totals.cjs <kanonik zanjir qurilgan baza>
//   Bazada hech narsa qolmaydi.
// =====================================================================
'use strict';
const fs = require('fs'), path = require('path'), vm = require('vm'), cp = require('child_process');
const DB = process.argv[2];
if (!DB) { console.error('baza nomi kerak'); process.exit(2); }
const PSQL = (process.env.PSQL_CMD || 'psql').split(/\s+/).filter(Boolean);
const html = fs.readFileSync(path.join(__dirname, '..', 'admin.html'), 'utf8');

// --- admin.html dan funksiyalarni ajratib olish ---
function grab(re, name) { const m = html.match(re); if (!m) { console.error('admin.html: topilmadi — ' + name); process.exit(2); } return m[0]; }
const src = [
  grab(/const CASH_PAY_ST = new Set\([^\n]*\);/, 'CASH_PAY_ST'),
  grab(/function tkDay\(v\)\{[^\n]*\}/, 'tkDay'),
  grab(/function isCashPay\(p\)\{[^\n]*\}/, 'isCashPay'),
  grab(/function payDay\(p\)\{[\s\S]*?return \(r<=c && r>=lo\) \? r : c; \}/, 'payDay'),
  grab(/function isProvRev\(p\)\{[^\n]*\}/, 'isProvRev'),
  grab(/function wasCashPay\(p\)\{[^\n]*\}/, 'wasCashPay'),
  grab(/function cashByMethod\(pays, fromDay, toDay, method\)\{[\s\S]*?return \{ byPm, total, list, rev \};\n\}/, 'cashByMethod'),
  grab(/const monthBounds=M=>\{[^\n]*\};/, 'monthBounds'),
  grab(/\/\/ DEBT-RULE:BEGIN[\s\S]*?\/\/ DEBT-RULE:END/, 'DEBT-RULE bloki'),
  grab(/function dashFinFromRpc\(T\)\{[\s\S]*?\n\}/, 'dashFinFromRpc'),
  grab(/async function dashFinData\(today\)\{[\s\S]*?\n\}\n/, 'dashFinData'),
].join('\n') + '\nthis.dashFinData = dashFinData; this.debtAgingCalc = debtAgingCalc; this.cashByMethod = cashByMethod;';
// har rejim uchun alohida kontekst: soxta loadCol / rpc / curMonth (sahifa muhiti)
function page(cur, rpcImpl, data, calls) {
  const c = { curMonth: () => cur, esc: s => String(s), finOtherIncome: async () => ({ m: {}, err: '' }), rpc: rpcImpl,
    loadCol: async n => { calls.push(n); return (data[n] || []).map(r => Object.assign({}, r)); } };
  vm.createContext(c); vm.runInContext(src, c); return c;
}

// --- sinov qatorlari (deterministik tasodif) ---
let seed = 20261217; const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
const pick = a => a[Math.floor(rnd() * a.length)];
const pad = n => String(n).padStart(2, '0');
const isoDay = ms => { const d = new Date(ms); return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`; };
const SIDS = Array.from({ length: 60 }, (_, i) => 'IQ-' + (8800 + i));
const goodMonth = () => { const t = Date.parse('2025-09-15T00:00:00Z') + Math.floor(rnd() * 17) * 30.4 * 864e5; return isoDay(t).slice(0, 7); };
const inv = [];
for (let i = 0; i < 1300; i++) {
  const k = rnd();
  const month = k < 0.62 ? goodMonth() : k < 0.82 ? pick(['2026-12', '2026-11', '2027-01', '2026-02']) : pick(['2026-1', '2026-13', '2026-00', 'abc', '', '2026-12-05', '2026-11 ', null, '2027-1']);
  const amount = pick([0, 1000000, 2500000, 3100000.5, null, 999.99, 1500000, 2000000, -5000, 'NaN']);
  const a = typeof amount === 'number' ? amount : 0;
  const paid = pick([0, null, a, Math.round(a / 2), a + 1000, -100, 100, 'NaN']);
  inv.push({ id: 'zzd_i' + i + (rnd() < 0.05 ? ':x' : ''), sid: pick([...SIDS, ...SIDS, '', null]), month, status: pick(['paid', 'partial', 'pending', 'canceled', 'reversed', null, '', 'weird', 'paid', 'pending']), amount, paid });
}
const STATUSES = ['applied', 'paid', 'confirmed', 'unmatched', 'split', 'pending', 'canceled', 'reversed', 'refunded', 'failed', '', null];
const PROVS = ['cash', 'click', 'uzum', 'bank', 'terminal', 'reattr', 'credit', 'payme', '', null];
const pay = [];
const base = Date.parse('2027-01-03T00:00:00Z');
for (let i = 0; i < 1300; i++) {
  // Toshkent yarim tuni atrofidagi vaqtlar ham (UTC 18:30–19:30) ko'p bo'lsin; oy chegaralari (noyabr–yanvar)
  const created = base - Math.floor(rnd() * 75) * 864e5 + (rnd() < 0.3 ? (18.5 + rnd()) * 3600e3 : Math.floor(rnd() * 864e5));
  const cDay = isoDay(created + 5 * 3600e3);
  let raw = null; const kk = rnd();
  if (kk < 0.5) {
    const off = Math.floor(rnd() * 70) - 20;
    const dd = isoDay(Date.parse(cDay + 'T00:00:00Z') - off * 864e5);
    raw = { manual: pick([true, true, false, 1]), date: pick([dd, dd, '', 'bad', dd.slice(0, 8) + '31', null]) };
  }
  const kr = rnd();
  const received = kr < 0.5 ? null : new Date(created + (kr < 0.8 ? Math.floor(rnd() * 600e3) : Math.floor(rnd() * 2 * 864e5))).toISOString();
  const reversed = rnd() < 0.25 ? new Date(created + Math.floor(rnd() * 40 * 864e5)).toISOString() : null;
  pay.push({ id: pick(['man_', 'click_', 'uz_', 'pay_']) + 'zzd' + i + (rnd() < 0.12 ? ':s:S' + i : ''), status: pick(STATUSES), provider: pick(PROVS),
    amount: pick([0, -100, 100, 2900000, 1500000.5, null, 700000, 'NaN']), created: new Date(created).toISOString(), raw, received, reversed });
}
// chegaraviy to'lovlar: oy chegarasidagi yarim tun, provayder qaytarishi oy chegarasida, eski qaytarilgan
pay.push({ id: 'zzd_f1', status: 'applied', provider: 'click', amount: 100, created: '2026-11-30T18:59:50Z', raw: null, received: '2026-11-30T19:00:10Z', reversed: null });
pay.push({ id: 'zzd_f2', status: 'reversed', provider: 'uzum', amount: 200, created: '2026-11-30T05:00:00Z', raw: null, received: '2026-11-30T05:00:05Z', reversed: '2026-12-01T04:00:00Z' });
pay.push({ id: 'zzd_f3', status: 'reversed', provider: 'uzum', amount: 300, created: '2026-11-20T05:00:00Z', raw: null, received: null, reversed: null });
pay.push({ id: 'zzd_f4', status: 'applied', provider: 'bank', amount: 700, created: '2026-12-03T06:00:00Z', raw: { manual: true, date: '2026-11-30' }, received: '2026-12-03T06:00:00Z', reversed: null });

// (joriy oy — brauzer curMonth, bugun — Toshkent kuni)
const COMBOS = [['2026-12', '2026-12-05'], ['2026-12', '2026-12-10'], ['2026-12', '2026-12-11'], ['2026-12', '2026-12-31'],
                ['2026-11', '2026-12-01'], ['2027-01', '2026-12-31'], ['2027-01', '2027-01-02'], ['2026-02', '2026-02-28']];
const monthsOf = cur => { const [y, m] = cur.split('-').map(Number); const out = []; for (let i = 5; i >= 0; i--) { const d = new Date(Date.UTC(y, m - 1 - i, 1)); out.push(d.getUTCFullYear() + '-' + pad(d.getUTCMonth() + 1)); } return out; };

const J = x => JSON.stringify(x).replace(/'/g, "''");
const sql = `\\set ON_ERROR_STOP on
begin;
alter table public.invoices drop constraint if exists inv_month_chk;          -- eski (NOT VALID) qatorlar shunday bo'lishi mumkin
alter table public.invoices drop constraint if exists inv_paid_nonneg_chk;
alter table public.invoices drop constraint if exists invoices_amount_chk;
alter table public.invoices drop constraint if exists invoices_status_chk;
drop index if exists public.invoices_student_month_uq;                      -- takror fakturalar (tasodifiy qatorlar) ham
set local session_replication_role = replica;
insert into public.invoices (id, "studentId", month, status, amount, "paidAmount")
  select x.id, x.sid, x.month, x.status, x.amount::numeric, x.paid::numeric
    from jsonb_to_recordset('${J(inv)}'::jsonb) as x(id text, sid text, month text, status text, amount text, paid text);
insert into public.payments (id, status, provider, amount, "createdAt", raw, "receivedAt", "reversedAt")
  select x.id, x.status, x.provider, x.amount::numeric, x.created, x.raw, x.received, x.reversed
    from jsonb_to_recordset('${J(pay)}'::jsonb) as x(id text, status text, provider text, amount text, created timestamptz, raw jsonb, received timestamptz, reversed timestamptz);
insert into public.users (id, email, role, status) values ('zzdash-dir', 'zzdash.dir@example.org', 'director', 'active')
  on conflict (id) do update set role = 'director', status = 'active';
set local session_replication_role = origin;
select 'INV|' || coalesce(json_agg(row_to_json(i) order by i.id), '[]') from public.invoices i;
select 'PAY|' || coalesce(json_agg(row_to_json(p) order by p.id), '[]') from public.payments p;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"zzdash-dir","role":"authenticated"}', true) \\g /dev/null
${COMBOS.map(([c, t]) => `select 'R|${c}|${t}|' || public.dash_fin_totals('${c}', array[${monthsOf(c).map(m => `'${m}'`).join(',')}], '${t}')::text;`).join('\n')}
select 'LI|' || public.fin_rows_lite('invoices')::text;
select 'LP|' || public.fin_rows_lite('payments')::text;
reset role;
rollback;
`;
const out = cp.execFileSync(PSQL[0], [...PSQL.slice(1), '-X', '-q', '-At', '-d', DB], { input: sql, encoding: 'utf8', maxBuffer: 512 << 20 });
const lines = out.split('\n');
const INV = JSON.parse(lines.find(l => l.startsWith('INV|')).slice(4)).map(r => Object.assign({ _id: r.id }, r));
const PAYS = JSON.parse(lines.find(l => l.startsWith('PAY|')).slice(4)).map(r => Object.assign({ _id: r.id }, r));
const R = new Map(lines.filter(l => l.startsWith('R|')).map(l => { const [, c, t] = l.split('|', 3); return [c + '|' + t, JSON.parse(l.slice(l.indexOf('|', l.indexOf('|', 2) + 1) + 1))]; }));

const near = (a, b) => Math.abs((Number(a) || 0) - (Number(b) || 0)) <= 1e-6 * Math.max(1, Math.abs(Number(a) || 0), Math.abs(Number(b) || 0));
const setEq = (a, b) => a.size === b.size && [...a].every(x => b.has(x));
const DATA = { invoices: INV, payments: PAYS, expenses: [], student_credit: [] };
let pass = 0, fail = 0;
(async () => {
  for (const [cur, today] of COMBOS) {
    const T = R.get(cur + '|' + today), cf = [], cs = [];
    const missing = async () => { throw Object.assign(new Error('Could not find the function public.dash_fin_totals'), { code: 'PGRST202' }); };
    const pf = page(cur, missing, DATA, cf), ps = page(cur, async (fn, a) => { if (fn !== 'dash_fin_totals' || a.p_cur !== cur || a.p_today !== today) throw new Error('kutilmagan rpc'); return T; }, DATA, cs);
    const Ff = await pf.dashFinData(today), Fs = await ps.dashFinData(today);
    const AGf = pf.debtAgingCalc(Ff.INV, today, Ff.paidAmt), AGs = Fs.aging;   // zaxira yo'lda plitka shunday hisoblaydi (dv2DebtAging)
    const bad = [];
    if (Ff.src !== 'yuklash' || Fs.src !== 'server') bad.push(`rejim: ${Ff.src} / ${Fs.src}`);
    if (cs.includes('invoices') || cs.includes('payments')) bad.push('server rejimida invoices / payments yuklandi: ' + cs.join(','));
    Ff.flow.forEach((d, i) => { if (!near(d.inc, Fs.flow[i].inc)) bad.push(`oqim ${d.k}: yuklash ${d.inc} / server ${Fs.flow[i].inc}`); });
    for (const f of ['kirimTuition', 'kirim', 'debt', 'billed', 'todayCash', 'pmTotal']) if (!near(Ff[f], Fs[f])) bad.push(`${f}: yuklash ${Ff[f]} / server ${Fs[f]}`);
    if (JSON.stringify(Ff.pmKeys) !== JSON.stringify(Fs.pmKeys) || JSON.stringify(Object.keys(Ff.byPm)) !== JSON.stringify(Object.keys(Fs.byPm)))
      bad.push(`to'lov usullari tartibi: yuklash ${JSON.stringify(Object.keys(Ff.byPm))} / server ${JSON.stringify(Object.keys(Fs.byPm))}`);
    for (const k of Ff.pmKeys) if (!near(Ff.byPm[k], Fs.byPm[k])) bad.push(`usul ${k}: yuklash ${Ff.byPm[k]} / server ${Fs.byPm[k]}`);
    for (const b of ['m0', 'm1', 'm2', 'm3']) {
      if (!near(AGf.b[b].sum, AGs.b[b].sum)) bad.push(`qarz ${b} summa: yuklash ${AGf.b[b].sum} / server ${AGs.b[b].sum}`);
      if (!setEq(AGf.b[b].ids, AGs.b[b].ids)) bad.push(`qarz ${b} o'quvchilar: yuklash ${AGf.b[b].ids.size} / server ${AGs.b[b].ids.size}`);
    }
    for (const f of ['total', 'students', 'old2n', 'old2sum', 'pendSum', 'pendN']) if (!near(AGf[f], AGs[f])) bad.push(`qarz ${f}: yuklash ${AGf[f]} / server ${AGs[f]}`);
    if (bad.length) { fail++; console.log(`FAIL ${cur} / ${today}:`, bad.slice(0, 8).join(' | ')); }
    else { pass++; console.log(`  ${cur} / ${today}: bir xil — yig'im ${Fs.kirimTuition}, hisoblangan ${Fs.billed}, qarz ${Fs.debt}, qarz yoshi m1/m2/m3 ${AGs.b.m1.ids.size}/${AGs.b.m2.ids.size}/${AGs.b.m3.ids.size} (${AGs.total}), m0 ${AGs.b.m0.sum}, usullar ${Fs.pmKeys.length}, bugun ${Fs.todayCash}`); }
  }
  // fin_rows_lite (yengil yuklash) = jadvalning o'zi: ekranlar ishlatadigan har maydon va kassa hisobi (cashByMethod — kun, usul, qaytarish) bir xil
  { const lite = k => { const o = JSON.parse(lines.find(l => l.startsWith(k + '|')).slice(3)); return o.rows.map(a => { const r = {}; o.cols.forEach((c, i) => { r[c] = a[i]; }); r._id = r.id; return r; }); };
    const LI = lite('LI'), LP = lite('LP'), bad = [], pg = page('2026-12', null, DATA, []);
    const cmp = (n, full, li, cols) => { if (full.length !== li.length) bad.push(`${n}: ${full.length} / ${li.length} qator`); full.forEach((r, i) => cols.forEach(c => { if (JSON.stringify(r[c] ?? null) !== JSON.stringify((li[i] || {})[c] ?? null)) bad.push(`${n} ${r.id}.${c}`); })); };
    cmp('faktura', INV, LI, ['id', 'studentId', 'studentName', 'classKey', 'month', 'amount', 'paidAmount', 'status']);
    cmp("to'lov", PAYS, LP, ['id', 'studentId', 'provider', 'amount', 'status', 'createdAt', 'receivedAt', 'reversedAt', 'payerName']);
    for (const [f, t] of [['2026-11-01', '2026-11-30'], ['2026-12-01', '2026-12-31'], ['', '']]) { const A = pg.cashByMethod(PAYS, f, t), B = pg.cashByMethod(LP, f, t);
      const key = x => JSON.stringify([x.byPm, x.total, x.rev, x.list.map(p => [p.id, p.day, p.amount])]); if (key(A) !== key(B)) bad.push(`cashByMethod ${f}`); if (!A.list.length) bad.push('bo‘sh oyna'); }
    if (bad.length) { fail++; console.log('FAIL fin_rows_lite:', bad.slice(0, 8).join(' | ')); } else console.log(`  fin_rows_lite: ${LI.length} faktura, ${LP.length} to'lov — jadval bilan bir xil`); }
  console.log(`dash_fin_totals ↔ to'liq yuklash: ${pass}/${COMBOS.length} juftlik bir xil (fakturalar ${INV.length}, to'lovlar ${PAYS.length})`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error('SINOV XATOSI:', e && (e.stack || e.message)); process.exit(2); });
