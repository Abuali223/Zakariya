// =====================================================================
// oquv-seans.test.cjs — R9-1 (audit 2026-12-17): o'quv platformasi (oquv-platforma.html) shu brauzerdagi kirgan ota-ona / xodim
//   seansini ANONIM seans bilan almashtirmasligi kerak (seans butun originga umumiy — sb/firebase-auth.js shim). HAQIQIY brauzerda
//   (Playwright + Chromium) soxta bir manbali server bilan (tests/stub-site.cjs; tarmoqsiz, to'qima ma'lumot):
//     A. ota-ona kabineti ochiq, boshqa tabda platforma ochiladi — kabinet o'sha ota-ona bilan qoladi (anonim ro'yxat yo'q, rol tanlash
//        oynasi yo'q, farzand ko'rinadi); platforma o'sha hisob bilan sinxronlanadi.
//     B. admin.html (Direktor) ochiq — platforma ochilganda panel chiqib ketmaydi.
//     C. seans yo'q — platforma BITTA anonim hisob ochadi va keyingi tashriflarda o'shani qayta ishlatadi (har ochilishda yangisi emas).
//     D. faqat anonim seans bor — kabinet «kirilmagan» holatda (rol tanlash oynasi va bo'sh nomli chip yo'q).
//     E. kabinet ochiq turganda boshqa tabda BOSHQA hisob kiradi (users qatori yo'q) — avvalgi ota-onaning farzandlari ko'rinmaydi.
//   node tests/oquv-seans.test.cjs        (Playwright va lokal supabase-js to'plami kerak — bo'lmasa O'TKAZILADI, chiqish kodi 0)
// =====================================================================
'use strict';
const { makeStub, newContext, bundlePath, loadPlaywright } = require('./stub-site.cjs');

let pass = 0, fail = 0;
const ok = (name, cond, extra) => { if (cond) { pass++; console.log('  ✓ ' + name); } else { fail++; console.log('  ✗ FAIL: ' + name + (extra != null ? '  → ' + JSON.stringify(extra) : '')); } };
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function until(fn, ms) { const t0 = Date.now(); let v; while (Date.now() - t0 < (ms || 6000)) { v = await fn(); if (v) return v; await sleep(150); } return v; }

const pw = loadPlaywright(), BUNDLE = bundlePath();
if (!pw || !BUNDLE) { console.log(`O'TKAZILDI: ${!pw ? 'playwright' : 'supabase-js to‘plami (IQROR_SUPABASE_BUNDLE yoki tests/kassa-e2e/local/supabase-js.bundle.mjs)'} topilmadi`); process.exit(0); }

const KEY = 'sb-127-auth-token';
function world() {
  return makeStub({
    users: { 'parent-1': { email: 'ota.sinov@example.org', meta: { displayName: 'Sinov Otasi' } },
             'parent-2': { email: 'ota2.sinov@example.org', meta: { displayName: 'Sinov Boshqa' }, password: 'sinov-parol-2' },
             'dir-1': { email: 'direktor.sinov@example.org', meta: { displayName: 'Sinov Direktor' } } },
    tables: {
      users: [{ id: 'parent-1', role: 'parent', name: 'Sinov Otasi', status: 'active', activeChildId: 'IQ-9001' },
              { id: 'dir-1', role: 'director', name: 'Sinov Direktor', firstName: 'Sinov', status: 'active' }],
      child_claims: [{ id: 'parent-1__IQ-9001', uid: 'parent-1', studentId: 'IQ-9001', code: 'X', status: 'active' }],
      students: [{ id: 'S-9001', studentId: 'IQ-9001', name: 'Sinov Bola', grade: 5, classLetter: 'A', lang: 'uz', payStatus: 'faol' }],
    },
    // o'quvchi qatori — faqat bog'langan ota-onaga yoki Direktorga
    rls: (t, rows, uid) => t === 'students' ? (uid === 'parent-1' || uid === 'dir-1' ? rows : []) : null,
  });
}
const tokenUser = p => p.evaluate(k => { try { const s = JSON.parse(localStorage.getItem(k)); return s.user.id + (s.user.is_anonymous ? ' (anonim)' : ''); } catch (e) { return null; } }, KEY);
const kabState = p => p.evaluate(() => ({
  name: (document.getElementById('auth-name') || {}).textContent || '',
  role: (document.getElementById('auth-role') || {}).textContent || '',
  chip: (() => { const e = document.getElementById('auth-chip'); return !!e && getComputedStyle(e).display !== 'none'; })(),
  login: (() => { const e = document.getElementById('auth-login'); return !!e && getComputedStyle(e).display !== 'none'; })(),
  pickRole: (() => { const e = document.getElementById('auth-pickrole'); return !!e && getComputedStyle(e).display !== 'none'; })(),
  roleModal: !!document.getElementById('role-modal'),
  kab: ((document.getElementById('kabinet-body') || {}).innerText || '').replace(/\s+/g, ' ').slice(0, 200),
}));
const signups = S => S.LOG.filter(x => x[0] === 'auth' && x[2].startsWith('/auth/v1/signup')).length;
async function seed(ctx, S, uid) { const p = await ctx.newPage(); await p.goto(S.ORIGIN + '/manifest.json'); await p.evaluate(([k, s]) => localStorage.setItem(k, JSON.stringify(s)), [KEY, S.session(uid)]); await p.close(); }

(async () => {
  const browser = await pw.chromium.launch();
  try {
    // ---------------- A ----------------
    console.log('\n— A. Ota-ona kabineti ochiq, boshqa tabda o‘quv platformasi ochiladi');
    { const S = world(); await S.listen(); const ctx = await newContext(browser, BUNDLE, { width: 390, height: 844 });
      await seed(ctx, S, 'parent-1');
      const kab = await ctx.newPage(); await kab.goto(S.ORIGIN + '/index.html#kabinet');
      const before = await until(async () => { const s = await kabState(kab); return /Sinov Bola/.test(s.kab) ? s : null; }, 10000);
      ok('kabinet ota-ona bilan ochildi (boshlang‘ich holat)', !!before && before.name === 'Sinov Otasi', before || await kabState(kab));
      const pl = await ctx.newPage(); await pl.goto(S.ORIGIN + '/oquv-platforma.html');
      await until(async () => S.LOG.some(x => x[0] === 'rest' && /^progress/.test(x[2])), 8000); await sleep(1500);
      await kab.bringToFront(); await sleep(1200);
      const after = await kabState(kab);
      ok('platforma anonim hisob OCHMADI (/auth/v1/signup yo‘q)', signups(S) === 0, S.LOG.filter(x => x[0] === 'auth'));
      ok('brauzerdagi seans — o‘sha ota-ona (anonim emas)', (await tokenUser(kab)) === 'parent-1', await tokenUser(kab));
      ok('kabinet: ism va rol o‘zgarmadi, rol tanlash oynasi yo‘q', after.name === 'Sinov Otasi' && after.role === 'Ota-ona' && !after.pickRole && !after.roleModal, after);
      ok('kabinet: farzand ko‘rinadi (eski ID «topilmadi» emas)', /Sinov Bola/.test(after.kab) && !/topilmadi/.test(after.kab), after.kab);
      ok('platforma o‘sha hisob bilan sinxronlandi (progress — parent-1)', S.LOG.some(x => x[0] === 'rest' && /^progress/.test(x[2]) && x[3] === 'parent-1')
        && !S.LOG.some(x => x[0] === 'rest' && /^progress/.test(x[2]) && x[3] !== 'parent-1'), S.LOG.filter(x => /^progress/.test(String(x[2]))));
      await ctx.close(); await S.close(); }

    // ---------------- B ----------------
    console.log('\n— B. Admin panel (Direktor) ochiq, boshqa tabda o‘quv platformasi ochiladi');
    { const S = world(); await S.listen(); const ctx = await newContext(browser, BUNDLE);
      await seed(ctx, S, 'dir-1');
      const adm = await ctx.newPage(); await adm.goto(S.ORIGIN + '/admin.html');
      const vis = () => adm.evaluate(() => { const d = id => { const e = document.getElementById(id); return e ? getComputedStyle(e).display : 'yo‘q'; };
        return { login: d('login'), app: d('app'), err: (document.getElementById('login-err') || {}).textContent || '' }; });
      const before = await until(async () => { const v = await vis(); return v.app !== 'none' && v.app !== 'yo‘q' ? v : null; }, 12000);
      ok('admin panel Direktor bilan ochildi (boshlang‘ich holat)', !!before, await vis());
      const pl = await ctx.newPage(); await pl.goto(S.ORIGIN + '/oquv-platforma.html'); await sleep(3000);
      await adm.bringToFront(); await sleep(1500);
      const after = await vis();
      ok('admin panel chiqib ketmadi (kirish oynasi yo‘q, xato yo‘q)', after.app !== 'none' && after.login === 'none' && !after.err, after);
      ok('seans — o‘sha Direktor; anonim ro‘yxat yo‘q', (await tokenUser(adm)) === 'dir-1' && signups(S) === 0, { tok: await tokenUser(adm), signups: signups(S) });
      await ctx.close(); await S.close(); }

    // ---------------- C ----------------
    console.log('\n— C. Seans yo‘q: platforma bitta anonim hisob ochadi va keyingi tashriflarda o‘shani ishlatadi');
    { const S = world(); await S.listen(); const ctx = await newContext(browser, BUNDLE);
      const pl = await ctx.newPage(); await pl.goto(S.ORIGIN + '/oquv-platforma.html');
      const t1 = await until(async () => { const t = await tokenUser(pl); return t && /anonim/.test(t) ? t : null; }, 8000);
      ok('birinchi tashrif: anonim hisob ochildi (bitta /signup)', !!t1 && signups(S) === 1, { t1, n: signups(S) });
      await pl.reload(); await sleep(2500);
      const pl2 = await ctx.newPage(); await pl2.goto(S.ORIGIN + '/oquv-platforma.html'); await sleep(2500);
      ok('qayta ochish va yangi tab — YANGI anonim hisob yo‘q (o‘sha hisob)', signups(S) === 1 && (await tokenUser(pl2)) === t1, { n: signups(S), t: await tokenUser(pl2), t1 });
      ok('progress o‘sha anonim hisob bilan sinxronlanadi', S.LOG.some(x => x[0] === 'rest' && /^progress/.test(x[2]) && t1 && t1.startsWith(x[3])), S.LOG.filter(x => /^progress/.test(String(x[2]))));
      // ---------------- D (o'sha kontekst: faqat anonim seans bor) ----------------
      console.log('\n— D. Faqat platformaning anonim seansi bor — kabinet «kirilmagan» holatda');
      const kab = await ctx.newPage(); await kab.goto(S.ORIGIN + '/index.html#kabinet'); await sleep(3000);
      const st = await kabState(kab);
      ok('kabinet: «Kirish» tugmasi, bo‘sh nomli chip va «Rolni tanlang» yo‘q, rol tanlash oynasi ochilmadi', st.login && !st.chip && !st.pickRole && !st.roleModal, st);
      ok('anonim seans o‘chirilmadi (platforma uchun saqlanadi)', (await tokenUser(kab)) === t1, await tokenUser(kab));
      await ctx.close(); await S.close(); }

    // ---------------- E ----------------
    console.log('\n— E. Kabinet ochiq turganda boshqa tabda boshqa hisob kiradi (users qatori yo‘q)');
    { const S = world(); await S.listen(); const ctx = await newContext(browser, BUNDLE, { width: 390, height: 844 });
      await seed(ctx, S, 'parent-1');
      const kab = await ctx.newPage(); await kab.goto(S.ORIGIN + '/index.html#kabinet');
      await until(async () => /Sinov Bola/.test((await kabState(kab)).kab), 10000);
      const other = await ctx.newPage(); await other.goto(S.ORIGIN + '/manifest.json');
      const r = await other.evaluate(async () => { try { const app = await import('/sb/firebase-app.js'); app.initializeApp({}); const A = await import('/sb/firebase-auth.js');
        const c = await A.signInWithEmailAndPassword(A.getAuth(), 'ota2.sinov@example.org', 'sinov-parol-2'); return c.user.uid; } catch (e) { return 'ERR ' + e.message; } });
      await kab.bringToFront(); await sleep(2500);
      const st = await kabState(kab);
      ok('boshqa tabda boshqa hisob kirdi (sinov sharti)', r === 'parent-2' && (await tokenUser(kab)) === 'parent-2', { r, tok: await tokenUser(kab) });
      ok('kabinet: avvalgi ota-onaning farzandi / ismi ko‘rinmaydi', !/Sinov Bola|IQ-9001/.test(st.kab) && st.name !== 'Sinov Otasi', st);
      await ctx.close(); await S.close(); }
  } finally { await browser.close(); }
  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error('TEST CRASH:', e && (e.stack || e.message)); process.exit(2); });
