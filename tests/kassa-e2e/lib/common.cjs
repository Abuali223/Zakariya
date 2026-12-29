// «Kassa» brauzer ssenariylari uchun umumiy yordamchi (LOKAL stend; tests/kassa-e2e/README.md).
//   Ssenariy boshida:  const E = require('../lib/common.cjs');  →  E.q(sql), E.session(uid, email, meta), E.ids, E.BASE, E.OUT,
//   E.launch() (chromium; tashqi xostlar yopiq, supabase-js — lokal to'plamdan), E.PSQL / E.DB (psql ni o'zi chaqiradigan joylar uchun),
//   E.closeDone(pg, ...tugmalar) — kun yopilgach «hisobotlar tayyor» oynasi (reliz 61).
//   Sozlamalar — env.sh dagi bilan bir xil standartlar; local.env (git'ga kirmaydi) va muhit o'zgaruvchilari ustun.
'use strict';
const fs = require('fs');
const path = require('path');
const cp = require('child_process');

const DIR = path.resolve(__dirname, '..');
// local.env: KALIT=qiymat qatorlari (env.sh dagi kabi); muhitda berilgani ustun
try {
  for (const line of fs.readFileSync(path.join(DIR, 'local.env'), 'utf8').split('\n')) {
    const m = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$/);
    if (m && process.env[m[1]] === undefined) process.env[m[1]] = m[2].replace(/^["']|["']$/g, '');
  }
} catch (_) { /* local.env ixtiyoriy */ }
const env = (k, d) => (process.env[k] === undefined || process.env[k] === '' ? d : process.env[k]);
const REPO = path.resolve(DIR, '..', '..');
const LOCAL = env('E2E_LOCAL', path.join(DIR, 'local'));
const DB = env('E2E_DB', 'fx_e2e');
if (!/^fx_[a-z0-9_]+$/.test(DB)) throw new Error(`E2E_DB fx_* ko'rinishida bo'lishi kerak (hozir: ${DB})`);
const PGHOST = env('E2E_PGHOST', '/var/run/postgresql'), PGPORT = env('E2E_PGPORT', '5432'), PGUSER = env('E2E_PGUSER', 'postgres');
const WEB_PORT = Number(env('E2E_WEB_PORT', '59183')), PGRST_PORT = Number(env('E2E_PGRST_PORT', '59182'));
// server.cjs shu qiymatlarni o'qiydi (ssenariy undan session() ni oladi — bir xil JWT siri)
Object.assign(process.env, { E2E_LOCAL: LOCAL, E2E_DB: DB, E2E_PGHOST: PGHOST, E2E_PGPORT: PGPORT, E2E_PGUSER: PGUSER,
  E2E_WEB_PORT: String(WEB_PORT), E2E_PGRST_PORT: String(PGRST_PORT) });

const PSQL = ['psql', '-h', PGHOST, '-p', PGPORT, '-U', PGUSER, '-X'];
// Bazada so'rov (postgres nomidan, tizim sifatida) — natija matni (bir nechta qator bo'lsa — qatorlar)
const q = sql => cp.execFileSync(PSQL[0], [...PSQL.slice(1), '-q', '-At', '-d', DB, '-c', sql], { encoding: 'utf8' }).trim();

const { session } = require(path.join(DIR, 'server.cjs'));
let ids;
try { ids = JSON.parse(fs.readFileSync(path.join(LOCAL, 'ids.json'), 'utf8')); }
catch (_) { throw new Error(`${path.join(LOCAL, 'ids.json')} topilmadi — avval: bash tests/kassa-e2e/stand.sh reset dev`); }

let chromium;
try { ({ chromium } = require('playwright')); }
catch (_) { ({ chromium } = require(path.join(LOCAL, 'npm', 'node_modules', 'playwright'))); }

const BASE = `http://127.0.0.1:${WEB_PORT}`;
const OUT = env('E2E_OUT', path.join(LOCAL, 'out', 'shots'));
const BUNDLE = env('E2E_SUPABASE_BUNDLE', path.join(LOCAL, 'supabase-js.bundle.mjs'));

// Brauzer konteksti: faqat lokal stend; supabase-js — stendning o'zidan (/vendor); esm.sh yo'li faqat eski sahifalar uchun qoldirilgan; boshqa tashqi xost yopiq.
async function guard(ctx) {
  const bundle = fs.existsSync(BUNDLE) ? fs.readFileSync(BUNDLE) : null;
  await ctx.route(u => { try { const h = new URL(u).hostname; return h !== '127.0.0.1' && h !== 'localhost'; } catch (_) { return false; } }, route => {
    const u = new URL(route.request().url());
    if (u.hostname === 'esm.sh' && /@supabase\/supabase-js/.test(u.pathname)) {
      if (bundle) return route.fulfill({ status: 200, contentType: 'text/javascript; charset=utf-8', headers: { 'Access-Control-Allow-Origin': '*' }, body: bundle });
      return route.continue();   // to'plam yo'q: esm.sh dan (oflayn ishlash uchun to'plam — README, «Talablar»)
    }
    return route.abort();        // shriftlar, CDN, to'lov va Telegram xostlari — lokal sinovda kerak emas
  });
}
async function launch(opts) {
  const b = await chromium.launch(Object.assign({ headless: true }, opts || {}));
  const newContext = b.newContext.bind(b);
  b.newContext = async o => { const c = await newContext(o); await guard(c); return c; };
  return b;
}

// Kun yopilgach «✅ Kun yopildi — hisobotlar tayyor» oynasi (moliya reliz 61; fin-kassa.js openCloseDone): «Sanab yopish» bosilgandan keyin
//   chaqiriladi — oynani kutadi, berilgan tugmalarni ('#kcd-inv', '#kcd-ko4', '#kcd-rp02') navbat bilan bosadi (har biri yangi chop etish
//   iframe'ini kutadi) va oynani yopadi. Avvalgi oqimdagi savollar («INV-16 / KO-4 chop etilsinmi?» — ssenariylarda avtomatik «ha») o'rniga
//   shu tugmalar bosiladi. Server 61-relizdan eski bo'lsa (oyna yo'q, savollar o'zi chop etadi) — hech narsa qilmaydi.
//   -> oynaning matni (oyna bo'lmasa — '')
async function closeDone(pg, ...btns) {
  if (!(Number(q('select app.kassa_version()')) >= 61)) return '';
  await pg.waitForSelector('#kcd-close', { timeout: 20000 });
  const txt = await pg.$eval('#modal', e => e.innerText.replace(/\s+/g, ' ')).catch(() => '');
  for (const b of btns) {
    const n0 = await pg.evaluate(() => document.querySelectorAll('iframe').length);
    await pg.click(b);
    await pg.waitForFunction(n => document.querySelectorAll('iframe').length > n, n0, { timeout: 15000 }).catch(() => {});
    await pg.waitForTimeout(500);
  }
  await pg.click('#kcd-close');
  await pg.waitForFunction(() => !document.querySelector('#modal-bg').classList.contains('show'), null, { timeout: 15000 });
  return txt || ' ';
}

// Hujjatni «eskirtirish» (reliz 66: 3 kundan keyin «NUSXA»): chiqarilgan vaqti n kun orqaga suriladi (triggersiz, faqat lokal stend), fn() dan keyin
//   aynan avvalgi qiymat qaytariladi — kassa qoldig'i va kunlariga tegmaydi. what: 'doc' (cash_docs) | 'book' (cash_days) | 'payroll' (payroll_runs)
async function aged(what, id, days, fn) {
  const [t, c] = { doc: ['cash_docs', 'postedAt'], book: ['cash_days', 'closedAt'], payroll: ['payroll_runs', 'submittedAt'] }[what];
  const was = q(`select "${c}"::text from public.${t} where id = '${id}'`);
  const put = v => q(`begin; set local session_replication_role = replica; update public.${t} set "${c}" = ${v} where id = '${id}'; commit`);
  put(`'${was}'::timestamptz - interval '${Number(days)} days'`);
  try { return await fn(); } finally { put(`'${was}'::timestamptz`); }
}

module.exports = { aged, REPO, DIR, LOCAL, DB, PSQL, q, session, ids, chromium, launch, BASE, OUT, closeDone };
