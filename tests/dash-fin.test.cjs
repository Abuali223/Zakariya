// =====================================================================
// dash-fin.test.cjs — admin.html «Statistika» (Direktor bosh sahifasi) moliya bloklari, HAQIQIY brauzerda (Playwright + Chromium,
//   tests/stub-site.cjs — tarmoqsiz, to'qima ma'lumot). Audit 2026-12-17:
//     R10-8 — bosh sahifa butun faktura va to'lov tarixini yuklamaydi: jamlar serverdagi public.dash_fin_totals RPC'sidan (bitta so'rov);
//             RPC yo'q (eski baza) — avvalgidek to'liq yuklash.
//     R1b-4 — fakturalar o'qilmasa «Moliya» kartasi pastidagi «shu oy to'lanmagan» — «o'qilmadi» (avval «0»).
//   node tests/dash-fin.test.cjs        (Playwright va lokal supabase-js to'plami kerak — bo'lmasa O'TKAZILADI, chiqish kodi 0)
// =====================================================================
'use strict';
const { makeStub, newContext, bundlePath, loadPlaywright } = require('./stub-site.cjs');

let pass = 0, fail = 0;
const ok = (name, cond, extra) => { if (cond) { pass++; console.log('  ✓ ' + name); } else { fail++; console.log('  ✗ FAIL: ' + name + (extra != null ? '  → ' + JSON.stringify(extra) : '')); } };
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function until(fn, ms) { const t0 = Date.now(); let v; while (Date.now() - t0 < (ms || 8000)) { v = await fn(); if (v) return v; await sleep(200); } return v; }

const pw = loadPlaywright(), BUNDLE = bundlePath();
if (!pw || !BUNDLE) { console.log(`O'TKAZILDI: ${!pw ? 'playwright' : 'supabase-js to‘plami (IQROR_SUPABASE_BUNDLE yoki tests/kassa-e2e/local/supabase-js.bundle.mjs)'} topilmadi`); process.exit(0); }
const KEY = 'sb-127-auth-token';
const tk = new Date(Date.now() + 5 * 3600e3).toISOString();
const TODAY = tk.slice(0, 10), CUR = (() => { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`; })();

function world(o) {
  return makeStub({
    users: { 'dir-1': { email: 'direktor.sinov@example.org', meta: { displayName: 'Sinov Direktor' } } },
    tables: Object.assign({
      users: [{ id: 'dir-1', role: 'director', name: 'Sinov Direktor', firstName: 'Sinov', status: 'active' }],
      students: [{ id: 'IQ-9101', studentId: 'IQ-9101', name: 'Sinov Bir', grade: 5, classLetter: 'A', lang: 'uz', payStatus: '', order: 1 }],
      invoices: [{ id: 'IQ-9101__' + CUR, studentId: 'IQ-9101', studentName: 'Sinov Bir', month: CUR, amount: 3000000, paidAmount: 1000000, status: 'partial', createdAt: tk }],
      payments: [{ id: 'click_T1', studentId: 'IQ-9101', provider: 'click', amount: 1000000, status: 'applied', createdAt: new Date().toISOString(), raw: null }],
    }, (o && o.tables) || {}),
    rpc: (o && o.rpc) || {},
    fail: (o && o.fail) || {},
  });
}
const cardText = (p, id) => p.evaluate(i => ((document.getElementById(i) || {}).innerText || '').replace(/\s+/g, ' '), id);
const gets = (S, t) => S.LOG.filter(x => x[0] === 'rest' && x[1] === 'GET' && x[2] === t).length;
async function openDash(browser, S) {
  const ctx = await newContext(browser, BUNDLE);
  const p0 = await ctx.newPage(); await p0.goto(S.ORIGIN + '/manifest.json');
  await p0.evaluate(([k, s]) => localStorage.setItem(k, JSON.stringify(s)), [KEY, S.session('dir-1')]); await p0.close();
  const p = await ctx.newPage(); await p.goto(S.ORIGIN + '/admin.html');
  await until(async () => /Moliya —/.test(await cardText(p, 'dv2-fin')) || /O‘qib bo‘lmadi/.test(await cardText(p, 'dv2-fin')), 15000);
  await sleep(500);
  return { ctx, p };
}

(async () => {
  const browser = await pw.chromium.launch();
  try {
    console.log('\n— A. R10-8: jamlar serverdan (dash_fin_totals), faktura / to‘lov tarixi yuklanmaydi');
    { const T = { coll: { [CUR]: 21900000 }, billed: 30000000, debt: 8100000,
        aging: { m0: { sum: 0, ids: [] }, m1: { sum: 2500000, ids: ['IQ-9101'] }, m2: { sum: 0, ids: [] }, m3: { sum: 0, ids: [] } },
        pm: [['click', 15000000], ['cash', 6900000]], today: 1200000 };
      const calls = [];
      const S = world({ rpc: { dash_fin_totals: (args, uid) => { calls.push([args, uid]); return T; } } }); await S.listen();
      const { ctx, p } = await openDash(browser, S);
      const fin = await cardText(p, 'dv2-fin'), kpay = await cardText(p, 'dv2-k-pay'), debt = await cardText(p, 'dv2-debt');
      ok('RPC bir marta chaqirildi (Direktor nomidan; joriy oy, 6 oy, bugun)', calls.length === 1 && calls[0][1] === 'dir-1' && calls[0][0].p_cur === CUR
        && Array.isArray(calls[0][0].p_months) && calls[0][0].p_months.length === 6 && calls[0][0].p_months[5] === CUR && calls[0][0].p_today === TODAY, calls);
      ok('invoices va payments jadvallari umuman o‘qilmadi (avval butun tarix sahifalab yuklanardi)', gets(S, 'invoices') === 0 && gets(S, 'payments') === 0,
        { invoices: gets(S, 'invoices'), payments: gets(S, 'payments') });
      ok('«Moliya» kartasi RPC jamlarini ko‘rsatadi (Kirim 21,9 mln, shu oy to‘lanmagan 8,1 mln, to‘lov usullari)', /21,9/.test(fin) && /to‘lanmagan[^:]*: 8,1 mln/.test(fin) && /Click/.test(fin), fin);
      ok('«To‘lovlar» KPI: yig‘ilish 73% (21,9 / 30 mln), qoldi 8,1 mln, bugun tushdi 1,2 mln', /73%/.test(kpay) && /qoldi 8,1 mln/.test(kpay) && /bugun tushdi: 1,2 mln/.test(kpay), kpay);
      ok('«Qarzdorlik» kartasi qarz yoshini RPC’dan oldi (1 oy — 2,5 mln, 1 o‘quvchi)', /2,5 mln/.test(debt) && /1 o‘quvchi/.test(debt), debt);
      await ctx.close(); await S.close(); }

    console.log('\n— B. R1b-4: RPC yo‘q (eski baza) va fakturalar o‘qilmadi — «shu oy to‘lanmagan» «0» emas, «o‘qilmadi»');
    { const S = world({ rpc: { dash_fin_totals: () => ({ __status: 404, body: { code: 'PGRST202', message: 'Could not find the function public.dash_fin_totals' } }) },
        fail: { invoices: 500 } }); await S.listen();
      const { ctx, p } = await openDash(browser, S);
      const fin = await cardText(p, 'dv2-fin');
      ok('zaxira yo‘l: RPC bo‘lmaganda fakturalar o‘qishga urinildi (eski baza bilan ishlaydi)', gets(S, 'invoices') >= 1, gets(S, 'invoices'));
      ok('«shu oy to‘lanmagan …: o‘qilmadi» (avval «0»)', /to‘lanmagan[^:]*: o‘qilmadi/.test(fin) && !/to‘lanmagan[^:]*: 0(\s|$)/.test(fin), fin);
      await ctx.close(); await S.close(); }

    console.log('\n— C. RPC yo‘q (eski baza), ma’lumot o‘qildi — avvalgidek to‘liq yuklash bilan hisoblanadi');
    { const S = world({ rpc: { dash_fin_totals: () => ({ __status: 404, body: { code: 'PGRST202', message: 'Could not find the function public.dash_fin_totals' } }) } }); await S.listen();
      const { ctx, p } = await openDash(browser, S);
      const fin = await cardText(p, 'dv2-fin'), kpay = await cardText(p, 'dv2-k-pay');
      ok('zaxira: shu oy to‘lanmagan 2,0 mln (3 mln − 1 mln), yig‘ilish 33%', /to‘lanmagan[^:]*: 2,0 mln/.test(fin) && /33%/.test(kpay), { fin, kpay });
      await ctx.close(); await S.close(); }
  } finally { await browser.close(); }
  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error('TEST CRASH:', e && (e.stack || e.message)); process.exit(2); });
