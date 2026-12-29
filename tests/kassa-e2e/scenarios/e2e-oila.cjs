// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): egasining ikki qarori (2026-12-29) sahifalardan
//   (migration/oila-qoidalar.sql) — haqiqiy PostgREST va RLS orqali: telefoni kartaga mos kelmagan ota-ona kabinetda kod kiritadi -> sinf rahbari
//   panelda tasdiqlaydi / rad etadi -> ota-ona natijani ko'radi; rahbarsiz sinf — Direktor; avans faqat aka-ukaga, Moliya menejeri ko'chiradi.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-oila.cjs
const E = require('../lib/common.cjs'); const { session, ids, OUT, q } = E; const fs = require('fs'); fs.mkdirSync(OUT, { recursive: true });
const res = []; const ok = (n, c, x) => { res.push(!!c); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
const errs = [], sp = s => String(s).replace(/[\s\u00a0\u202f]+/g, ' '), PAR = 'u_par_oq';
(async () => {
  const b = await E.launch();
  try {
  q(`insert into public.users (id, email, name, role, status, verified, "extraRoles") values ('${PAR}', 'google.ota@example.org', 'Sinov Google Ota', 'parent', 'active', false, '[]')`);
  const code = sid => q(`select code from public.student_codes where id='${sid}'`), credit = sid => Number(q(`select coalesce((select credit from public.student_credit where id='${sid}'), 0)`));
  async function login(uid, url = '/admin.html') {
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', 'v2'); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, q(`select email from public.users where id='${uid}'`), { displayName: 'SINOV' }))]);
    const pg = await ctx.newPage(), dialogs = [];
    pg.on('pageerror', e => errs.push(String(e.stack || e.message).slice(0, 300)));
    pg.on('dialog', d => { dialogs.push(d.message()); d.accept().catch(() => {}); });
    await pg.goto(E.BASE + url);
    if (url === '/admin.html') { await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 }); await pg.waitForTimeout(700); }
    const tab = async (k, wait) => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); if (wait) await pg.waitForSelector(wait, { timeout: 20000 }); await pg.waitForTimeout(700); };
    const txt = async s => sp(await pg.$eval(s, e => e.innerText).catch(() => '')), toast = async () => sp((await pg.$$eval('.toast', a => a.map(x => x.textContent))).join(' | '));
    return { ctx, pg, dialogs, tab, txt, toast };
  }
  const claim = async (P, sid) => { await P.pg.waitForSelector('#kab-input', { timeout: 20000 }); await P.pg.fill('#kab-input', sid); await P.pg.fill('#kab-code', code(sid)); await P.pg.click('#kab-add-btn'); await P.pg.waitForTimeout(900); };

  // ---- ota-ona: telefon mos emas
  const P = await login(PAR, '/index.html#kabinet');
  await claim(P, 'IQ-0006'); let t = await P.txt('#kabinet-body');
  ok('kabinet: so‘rov sinf rahbariga yuborilgani aytiladi', /Hisobingizda telefon raqami yo‘q .*so‘rov sinf rahbariga yuborildi/.test(t) && /IQ-0006 ⏳ Sinf rahbari \(kurator\) tasdig‘i kutilmoqda/.test(t), t);
  ok('bazada: kutilmoqda, bola ma’lumoti ochilmagan', q(`select status || '/' || review from public.child_claims where uid='${PAR}'`) === 'pending/curator' && !/Sinov O‘quvchi 0006/.test(t));
  await claim(P, 'IQ-0007'); await claim(P, 'IQ-0009'); t = await P.txt('#kabinet-body');
  ok('rahbari yo‘q sinf — Direktorga yuborilgani aytiladi', /so‘rov Direktorga yuborildi/.test(t) && /IQ-0009 ⏳ Direktor tasdig‘ini kutmoqda/.test(t), t);

  // ---- sinf rahbari (5-A kuratori)
  const K = await login(ids.R_KUR), k = K.pg;
  ok('kurator: menyuda soni, birinchi ochilgan bo‘lim — o‘z ishi', sp(await k.$eval('#tabs button[data-tab="approvals"] .tab-badge', e => e.textContent).catch(() => '')) === '2' && !(await k.$('#apq-list')), await K.txt('#tabs'));
  await K.tab('approvals', '[data-cur-card]'); t = await K.txt('#apq-list');
  ok('kurator: ism, telefon yo‘qligi, bola, sabab', /So‘ragan: Sinov Google Ota/.test(t) && /Telefoni: —/.test(t) && /Sinov O‘quvchi 0006 · 5-sinf «A»/.test(t) && /Hisobda telefon raqami yo‘q/.test(t), t);
  ok('kurator: boshqa sinf so‘rovi va kartadagi raqam yo‘q', !/0009/.test(t) && !/99800010/.test(t.replace(/\D/g, '')), t);
  await k.click(`[data-curok="${PAR}__IQ-0006"]`); await k.waitForTimeout(900);
  ok('tasdiqlandi: kim tasdiqlagani yozilgan, navbatda bittasi qoldi', q(`select status || '/' || "approvedBy" from public.child_claims where id='${PAR}__IQ-0006'`) === 'active/' + ids.R_KUR && (await k.$$('[data-cur-card]')).length === 1 && /ishonchingiz komilmi/.test(K.dialogs.join('\n')), [K.dialogs, await K.toast()]);
  await k.click(`[data-curno="${PAR}__IQ-0007"]`); await k.waitForTimeout(900);
  ok('rad etildi, navbat bo‘sh, belgi olindi', q(`select status from public.child_claims where id='${PAR}__IQ-0007'`) === 'rejected' && /so‘rov yo‘q/.test(await K.txt('#apq-list')) && !(await k.$('#tabs button[data-tab="approvals"] .tab-badge')), await K.txt('#apq-list'));
  const H = await login(ids.R_TCH); await H.tab('approvals', '#apq-list'); ok('boshqa sinf rahbarida so‘rov yo‘q', /so‘rov yo‘q/.test(await H.txt('#apq-list')), await H.txt('#apq-list'));

  // ---- ota-ona natijani ko'radi
  await P.pg.reload(); await P.pg.waitForSelector('[data-sel="IQ-0006"]', { timeout: 20000 }).catch(() => {}); await P.pg.waitForTimeout(700); t = await P.txt('#kabinet-body');
  ok('kabinet: tasdiqlangan farzand ochildi; rad etilgani va nima qilish kerakligi yozilgan', /Sinov O‘quvchi 0006/.test(t) && /IQ-0007 ✖ Maktab tasdiqlamadi/.test(t) && /telefon raqamingiz bilan ro‘yxatdan o‘tib/.test(t), t.slice(0, 700));
  // karta to'g'rilangach: telefoni mos hisob — darhol
  q(`update public.users set phone='998000000009', email='998000000009@phone.example.org' where id='${ids.R_PAR1}'`); q(`update public.student_private set "parentPhone2"='+998 00 000 00 09 (otasi)' where id='IQ-0002'`);
  const P1 = await login(ids.R_PAR1, '/index.html#kabinet'); await claim(P1, 'IQ-0002'); await P1.pg.waitForTimeout(500);
  ok('telefoni kartaga mos hisob — avvalgidek darhol', q(`select status from public.child_claims where uid='${ids.R_PAR1}' and "studentId"='IQ-0002'`) === 'active' && !!(await P1.pg.$('[data-sel="IQ-0002"]')), await P1.txt('#kab-msg'));

  // ---- Direktor
  const D = await login(ids.R_DIR); await D.tab('approvals', '[data-cl-card]'); t = await D.txt('[data-apq="childlink"]');
  ok('Direktor: rahbarsiz sinf so‘rovi — «siz tasdiqlaysiz»', /rahbar yo‘q — siz tasdiqlaysiz/.test(t) && /IQ-0009/.test(t), t);
  await D.pg.click(`[data-clok="${PAR}__IQ-0009"]`); await D.pg.waitForTimeout(900); ok('Direktor tasdiqladi', q(`select status from public.child_claims where id='${PAR}__IQ-0009'`) === 'active');

  // ---- avans: aka-uka
  q(`update public.student_credit set credit = 300000 where id='IQ-0003'`);
  const hist = async (S, sid) => { await S.pg.evaluate(() => { const m = document.querySelector('#m-x'); if (m) m.click(); }); await S.tab('payments', '#pm-body [data-hist]');
    await S.pg.evaluate(x => { [...document.querySelectorAll('#pm-body [data-hist]')].find(e => e.dataset.hist === x).click(); }, sid); await S.pg.waitForSelector('#ph-sib', { timeout: 20000 }); await S.pg.click('#ph-sib'); await S.pg.waitForTimeout(700); };
  const F = await login(ids.R_MOL), f = F.pg; await hist(F, 'IQ-0003'); t = await F.txt('#ph-sib-box');
  ok('begona bolalar taklif qilinmaydi, sabab va yo‘l aytiladi', /Ko‘chirib bo‘lmaydi/.test(t) && /bir xil telefon va ota-ona F\.I\.Sh/.test(t) && !(await f.$('#ph-sib-go')), t);
  q(`update public.student_private set "fatherName"='Sinov Karimov Ota', "parentPhone"='998000109003' where id in ('IQ-0003','IQ-0004')`);
  await hist(D, 'IQ-0003'); t = await D.txt('#ph-sib-box'); ok('Direktorga: aka-ukasi bor, lekin Moliya menejeri ko‘chiradi', /Sinov O‘quvchi 0004/.test(t) && /Moliya menejeri ko‘chiradi/.test(t) && !(await D.pg.$('#ph-sib-go')), t);
  await hist(F, 'IQ-0003'); const was = credit('IQ-0003') + '/' + q(`select count(*) from public.payments where provider='reattr'`);
  await f.fill('#ph-sib-amt', '100 000'); await f.click('#ph-sib-go'); await f.waitForTimeout(400); ok('izohsiz ko‘chmaydi', was === credit('IQ-0003') + '/' + q(`select count(*) from public.payments where provider='reattr'`) && /Izoh yozing/.test(await F.toast()), await F.toast());
  await f.fill('#ph-sib-note', 'ukasining qarziga'); await f.click('#ph-sib-go'); await f.waitForTimeout(1500); t = await F.txt('#ph-body');
  ok('Moliya menejeri aka-ukaga ko‘chirdi: avans kamaydi, tarixda kim va nega', credit('IQ-0003') === 200000 && /Avans ko‘chirildi → IQ-0004 \(ukasining qarziga\) · aka-ukaga; /.test(t) && q(`select string_agg("studentId" || ':' || trim_scale(amount), ',' order by amount) from public.payments where provider='reattr'`) === 'IQ-0003:-100000,IQ-0004:100000', [credit('IQ-0003'), t.slice(-600), await F.toast()]);
  } catch (e) { ok('ssenariy oxirigacha yetdi', false, String(e.stack || e)); }
  ok('sahifa xatosi yo‘q', !errs.length, errs);
  await b.close(); console.log(`JAMI: ${res.filter(Boolean).length}/${res.length}`); process.exit(res.every(Boolean) ? 0 : 1);
})();
