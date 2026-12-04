#!/usr/bin/env node
// =====================================================================
// test-fin-parity.cjs — YAGONA «tushgan pul» ta'rifi (moliya rejasi F0.12, F3.1): admin.html dagi isCashPay() / wasCashPay() / payDay() /
//   cashByMethod() va bazadagi app.counts_as_receipt() / app.pay_was_receipt() / app.pay_rday() / app.fin_receipts() BIR XIL natija berishi
//   shart (Telegram kunlik hisobot = «To‘lovlar → Hisobot» = kassa kun varag'i kanallari).
//   admin.html dan HAQIQIY funksiyalar ajratib olinadi (nusxa emas) va ~600 ta tasodifiy + chegaraviy to'lov qatorida solishtiriladi:
//   (1) har qator — tushummi, tushgan edimi (F3.1: provayder qaytargani), kassa kuni (yakunlangan payt bo'yicha);
//   (2) davr — fin_receipts qatorlari (tushum o'z kunida, provayder qaytarishi qaytarilgan kunida manfiy) = cashByMethod ro'yxati:
//       qatorlar vaqtinchalik tranzaksiyada payments jadvaliga triggerlarsiz qo'yiladi va oxirida ROLLBACK.
//   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" node migration/test-fin-parity.cjs <kanonik zanjir qurilgan baza>
//   Bazada hech narsa qolmaydi (o'qish va ROLLBACK qilinadigan tranzaksiya).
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
].join('\n') + '\nthis.isCashPay = isCashPay; this.payDay = payDay; this.wasCashPay = wasCashPay; this.cashByMethod = cashByMethod;';
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);

// --- sinov qatorlari (deterministik tasodif) ---
let seed = 20261110; const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
const pick = a => a[Math.floor(rnd() * a.length)];
const pad = n => String(n).padStart(2, '0');
const isoDay = ms => { const d = new Date(ms); return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`; };
const STATUSES = ['applied', 'paid', 'confirmed', 'unmatched', 'split', 'pending', 'canceled', 'reversed', 'refunded', 'failed', '', null];
const PROVS = ['cash', 'click', 'uzum', 'bank', 'terminal', 'reattr', 'credit', '', null];
const rows = [];
const base = Date.parse('2026-11-10T00:00:00Z');
for (let i = 0; i < 600; i++) {
  // Toshkent yarim tuni atrofidagi vaqtlar ham (UTC 18:30–19:30) ko'p bo'lsin
  const created = base - Math.floor(rnd() * 90) * 864e5 + (rnd() < 0.3 ? (18.5 + rnd()) * 3600e3 : Math.floor(rnd() * 864e5));
  const cDay = isoDay(created + 5 * 3600e3);
  let raw = null;
  const k = rnd();
  if (k < 0.55) {
    const off = Math.floor(rnd() * 70) - 20;   // -20 (kelajak) … +49 kun orqaga
    const dd = isoDay(Date.parse(cDay + 'T00:00:00Z') - off * 864e5);
    const bad = dd.slice(0, 8) + pick(['30', '31', '29', '00', '32']);   // ba'zan yaroqsiz kalendar sanasi (2026-02-30, 2026-04-31 …)
    raw = { manual: pick([true, true, true, false, 1, 'yes']), date: pick([dd, dd, dd, '', 'bad', dd.replace(/-/g, '.'), bad, [dd], 20261101, null]) };
  } else if (k < 0.7) raw = { date: isoDay(created) };
  const id = pick(['man_', 'click_', 'uz_', 'pay_']) + i + (rnd() < 0.15 ? ':s:S' + i : '');
  // F3.1: yakunlangan payt — yarmida bo'sh (eski qator); qolganida yaratilgandan keyin (soniyalar … 2 kun, yarim tundan o'tganlari ham);
  //   qaytarilgan payt — ba'zi qatorlarda (holatidan qat'i nazar: funksiyalar holatni o'zi tekshiradi)
  const kr = rnd();
  const received = kr < 0.5 ? null : new Date(created + (kr < 0.8 ? Math.floor(rnd() * 600e3) : Math.floor(rnd() * 2 * 864e5))).toISOString();
  const reversed = rnd() < 0.3 ? new Date(created + Math.floor(rnd() * 40 * 864e5)).toISOString() : null;
  rows.push({ id, status: pick(STATUSES), provider: pick(PROVS), amount: pick([0, -100, 100, 2900000, 1500000.5, null]), created: new Date(created).toISOString(), raw, received, reversed });
}
// chegaraviy holatlar
rows.push({ id: 'b1', status: 'applied', provider: 'cash', amount: 1, created: '2026-11-09T18:59:59Z', raw: null });          // 23:59:59 Toshkent
rows.push({ id: 'b2', status: 'applied', provider: 'cash', amount: 1, created: '2026-11-09T19:00:00Z', raw: null });          // 00:00 ertasi
rows.push({ id: 'b3', status: 'applied', provider: 'bank', amount: 1, created: '2026-11-10T06:00:00Z', raw: { manual: true, date: '2026-10-10' } });   // aynan 31 kun
rows.push({ id: 'b4', status: 'applied', provider: 'bank', amount: 1, created: '2026-11-10T06:00:00Z', raw: { manual: true, date: '2026-10-09' } });   // 32 kun
rows.push({ id: 'b5', status: 'split', provider: 'click', amount: 5, created: '2026-11-10T06:00:00Z', raw: null });
rows.push({ id: 'b6', status: 'applied', provider: 'cash', amount: 1, created: '2026-03-05T06:00:00Z', raw: { manual: true, date: '2026-02-30' } });   // yaroqsiz sana
rows.push({ id: 'b7', status: 'applied', provider: 'cash', amount: 1, created: '2026-11-10T06:00:00Z', raw: { manual: true, date: ['2026-11-01'] } });  // satr emas
rows.push({ id: 'b8', status: 'applied', provider: 'cash', amount: 1, created: '2028-03-05T06:00:00Z', raw: { manual: true, date: '2028-02-29' } });   // kabisa yili — yaroqli
// F3.1 chegaraviy: yarim tundan o'tgan Click (23:59:50 / 00:00:10 Toshkent), provayder qaytargan (oy chegarasida), eski qaytarilgan, refunded
rows.push({ id: 'f1', status: 'applied', provider: 'click', amount: 100, created: '2026-10-31T18:59:50Z', raw: null, received: '2026-10-31T19:00:10Z' });
rows.push({ id: 'f2', status: 'reversed', provider: 'uzum', amount: 200, created: '2026-10-31T05:00:00Z', raw: null, received: '2026-10-31T05:00:05Z', reversed: '2026-11-01T04:00:00Z' });
rows.push({ id: 'f3', status: 'reversed', provider: 'uzum', amount: 300, created: '2026-10-20T05:00:00Z', raw: null });
rows.push({ id: 'f4', status: 'refunded', provider: 'click', amount: 400, created: '2026-10-20T05:00:00Z', raw: null, received: '2026-10-20T05:00:00Z', reversed: '2026-10-25T05:00:00Z' });
rows.push({ id: 'f5', status: 'reversed', provider: 'reattr', amount: 500, created: '2026-10-20T05:00:00Z', raw: null, reversed: '2026-10-25T05:00:00Z' });
rows.push({ id: 'f6', status: 'reversed', provider: 'uzum', amount: 600, created: '2026-10-20T05:00:00Z', raw: null, reversed: '2026-10-31T18:59:59Z' });   // 23:59:59 Toshkent
rows.push({ id: 'f7', status: 'applied', provider: 'bank', amount: 700, created: '2026-11-03T06:00:00Z', raw: { manual: true, date: '2026-10-31' }, received: '2026-11-03T06:00:00Z' });

// --- JS natija ---
const asPay = r => ({ id: r.id, _id: r.id, status: r.status, provider: r.provider, amount: r.amount, createdAt: r.created, raw: r.raw,
                      receivedAt: r.received || null, reversedAt: r.reversed || null });
const js = rows.map(r => { const p = asPay(r); return { id: r.id, rc: !!ctx.isCashPay(p), was: !!ctx.wasCashPay(p), day: ctx.payDay(p) }; });

// --- SQL natija (1): har qator ---
const payload = JSON.stringify(rows).replace(/'/g, "''");
const REC = `jsonb_to_recordset('${payload}'::jsonb) as x(id text, status text, provider text, amount numeric, created timestamptz, raw jsonb, received timestamptz, reversed timestamptz)`;
const psql = sql => cp.execFileSync(PSQL[0], [...PSQL.slice(1), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', DB], { input: sql, encoding: 'utf8', maxBuffer: 64 << 20 });
const out = psql(`select x.id || '|' || app.counts_as_receipt(x.id, x.status, x.provider, x.amount)::text
    || '|' || app.pay_was_receipt(x.id, x.status, x.provider, x.amount, x.reversed)::text || '|' || coalesce(app.pay_rday(x.created, x.received, x.raw)::text, '')
  from ${REC}`);
const sqlRes = new Map(out.trim().split('\n').map(l => { const [id, rc, was, day] = l.split('|'); return [id, { rc: rc === 'true', was: was === 'true', day }]; }));

let pass = 0, fail = 0;
for (const j of js) {
  const s = sqlRes.get(j.id);
  if (s && s.rc === j.rc && s.was === j.was && s.day === j.day) pass++;
  else { fail++; if (fail <= 10) console.log('FAIL', j.id, 'js=', j.rc, j.was, j.day, 'sql=', s && s.rc, s && s.was, s && s.day, JSON.stringify(rows.find(r => r.id === j.id))); }
}
const rc = js.filter(j => j.rc).length, was = js.filter(j => j.was).length;
console.log(`JS↔SQL moslik: ${pass}/${js.length} qator bir xil (tushgan deb hisoblangan: ${rc}; F3.1 — tushgan edi: ${was})`);

// --- SQL natija (2): davr — fin_receipts = cashByMethod (vaqtinchalik tranzaksiya, triggerlarsiz, ROLLBACK) ---
const PFX = 'zzpar_';
const RANGES = [['2026-08-01', '2026-11-30'], ['2026-10-01', '2026-10-31'], ['2026-10-31', '2026-11-01'], ['2026-11-01', '2026-11-01']];
const sql2 = `begin;
set local session_replication_role = replica;
insert into public.payments (id, status, provider, amount, "createdAt", raw, "receivedAt", "reversedAt")
  select '${PFX}' || x.id, x.status, x.provider, x.amount, x.created, x.raw, x.received, x.reversed from ${REC};
${RANGES.map(([f, t]) => `select '${f}~${t}|' || r.id || '|' || r.day || '|' || trim_scale(r.amount) from app.fin_receipts('${f}', '${t}') r where r.id like '${PFX}%';`).join('\n')}
rollback;`;
const out2 = psql(sql2).trim().split('\n').filter(Boolean);
let rp = 0, rf = 0;
for (const [f, t] of RANGES) {
  const sqlRows = out2.filter(l => l.startsWith(`${f}~${t}|`)).map(l => l.slice(`${f}~${t}|`.length).replace(PFX, '')).sort();
  const cb = ctx.cashByMethod(rows.map(asPay), f, t);
  // qator: id | kun | summa | R (qaytarish qatori: JS — rev belgisi, SQL — manfiy summa)
  const jsRows = cb.list.map(p => `${p.id}|${p.day}|${Number(p.amount)}|${p.rev ? 'R' : ''}`).sort();
  const sqlNorm = sqlRows.map(l => { const [id, d, a] = l.split('|'); return `${id}|${d}|${Number(a)}|${Number(a) < 0 ? 'R' : ''}`; }).sort();
  const sqlNeg = sqlNorm.map(l => Number(l.split('|')[2])).filter(a => a < 0);
  const same = JSON.stringify(jsRows) === JSON.stringify(sqlNorm)
    && cb.rev.count === sqlNeg.length && Math.round(cb.rev.sum * 100) === Math.round(sqlNeg.reduce((a, b) => a + b, 0) * 100);
  const jsTot = Math.round(cb.total * 100), sqlTot = Math.round(sqlNorm.reduce((s, l) => s + Number(l.split('|')[2]), 0) * 100);
  if (same && jsTot === sqlTot) rp++;
  else { rf++; const a = new Set(jsRows), b = new Set(sqlNorm);
    console.log('FAIL davr', f, t, 'faqat JS:', jsRows.filter(x => !b.has(x)).slice(0, 5), 'faqat SQL:', sqlNorm.filter(x => !a.has(x)).slice(0, 5),
      'rev JS:', cb.rev.count, cb.rev.sum, 'SQL:', sqlNeg.length); }
  if (!same || jsTot !== sqlTot) continue;
  console.log(`  davr ${f}…${t}: ${jsRows.length} qator (shu jumladan qaytarish ${cb.rev.count}), sof ${cb.total}`);
}
console.log(`fin_receipts ↔ cashByMethod: ${rp}/${RANGES.length} davr bir xil`);
process.exit(fail || rf ? 1 : 0);
