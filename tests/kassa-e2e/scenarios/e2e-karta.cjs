// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): maoshning karta va naqd qismi (egasi, 2026-12-26;
//   reliz 72). Xodim kartasida «Kartaga» summasi → vedomostda ikki ustun → Direktor tasdig'idan keyin karta qismi ro'yxat bilan (kassadan pul
//   chiqmaydi), naqd qismi kassa orderi bilan. Maosh — bitta: vedomost, soliq va hisobda to'liq summa.  Yangi stend bilan (bash stand.sh reset dev):
//   node scenarios/e2e-karta.cjs
const E = require('../lib/common.cjs'); const { session, ids, OUT, q } = E; const fs = require('fs');
const asUser = (uid, sql) => q(`begin; select set_config('request.jwt.claims', '{"sub":"${uid}","role":"authenticated"}', true); set local role authenticated; ${sql}; commit;`).split('\n').pop();
const res = []; const ok = (n, c, x) => { res.push(!!c); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
fs.mkdirSync(OUT, { recursive: true });
const errs = [], HR = 'u_hr_kt', sp = s => String(s).replace(/[\s\u00a0\u202f]+/g, ' ');
(async () => {
  const b = await E.launch();
  const today = q('select app.fin_today()'), M = q(`select to_char(date '${today.slice(0, 7)}-01' - 1, 'YYYY-MM')`);   // o'tgan (tugagan) oy
  q(`insert into public.users (id, email, name, role, status, verified, "extraRoles") values ('${HR}', 'hr.kt@example.org', 'Sinov Kadrlar', 'hr', 'active', true, '[]')`);
  asUser(ids.R_DIR, `select public.fin_org_set('{"nameUz":"«SINOV MAKTAB» МЧЖ","t1":1000000,"l1":200000,"orgCashMax":1000000000,"kassaGoLive":"${today}"}'::jsonb)::text`);
  asUser(ids.R_DIR, `select public.kassa_opening_set('{"amount":50000000,"startDay":"${today}"}'::jsonb)::text`);
  q(`insert into public.config (id, "payrollApprovalFrom") values ('finance', '${M}') on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom"`);
  q(`update public.staff set "cameraId" = ''`); q(`update public.staff set salary = '10000000' where "staffId" = 'IQX-002'`);   // kamerasiz — davomat ushlanmasi yo'q
  q(`update public.fin_org set extra = extra || '{"cashStep": 500}'::jsonb where id = 'main'`);   // standart qiymat; boshqa ssenariy o'zgartirgan bo'lsa ham shu
  // avans naqd qismni kamaytiradi va uni 500 so'mga karrali bo'lmagan songa keltiradi (6 000 000 − 1 500 333 − karta 2 000 000 = 2 499 667)
  q(`begin; set local session_replication_role = replica; insert into public.staff_advances (id, "teacherId", "teacherName", month, amount, date, method) values ('adv_kt', 'IQT-001', 'Sinov', '${M}', 1500333, '${M}-10', 'card'); commit`);
  const bal = () => q(`select trim_scale(app.kassa_day_balance(id)) from public.cash_days where desk='main' and status='open'`);
  const pays = id => q(`select coalesce(string_agg(method || ':' || trim_scale(paid), ',' order by "createdAt", id), '-') from public.salary_payments where month='${M}' and "teacherId"='${id}'`);
  async function login(uid, vp) {
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: vp || { width: 1440, height: 900 }, acceptDownloads: true });
    await ctx.addInitScript(([k, v]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', 'v2'); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, q(`select email from public.users where id='${uid}'`), { displayName: 'SINOV' }))]);
    const pg = await ctx.newPage(), dialogs = [], answers = [];
    pg.on('pageerror', e => errs.push(String(e.stack || e.message).slice(0, 300)));
    pg.on('dialog', d => { dialogs.push(d.type() + ': ' + d.message()); d.accept(d.type() === 'prompt' ? (answers.shift() || '') : undefined).catch(() => {}); });
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 1, null, { timeout: 30000 }); await pg.waitForTimeout(500);
    const tab = async k => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); };
    const card = async () => { await tab('staffatt'); await pg.waitForSelector('#sa-mode', { timeout: 15000 }); await pg.selectOption('#sa-mode', 'month'); await pg.fill('#sa-month', M); await pg.dispatchEvent('#sa-month', 'change');
      await pg.waitForFunction(m => (document.querySelector('#pr-card') || {}).textContent?.includes('Oylik vedomost — ' + m), M, { timeout: 20000 }); await pg.waitForTimeout(300); };
    const txt = async s => sp(await pg.$eval(s, e => e.innerText).catch(() => ''));
    const status = async s => { const r = () => q(`select status from public.payroll_runs where id='${M}'`); for (let i = 0; i < 60 && r() !== s; i++) await pg.waitForTimeout(150); await pg.waitForTimeout(300); return r(); };
    const shot = n => pg.screenshot({ path: `${OUT}/kt-${n}.png` });
    return { ctx, pg, dialogs, answers, tab, card, txt, status, shot };
  }
  const d = await login(ids.R_DIR), hr = await login(HR), k = await login(ids.R_KAS), m = await login(ids.R_MOL);

  // ---------------- 1) xodim va o'qituvchi kartasida «Kartaga» summasi
  const setCard = async (col, code, v) => { await d.tab(col); await d.pg.waitForSelector(`#col-search-${col}`, { timeout: 15000 }); await d.pg.fill(`#col-search-${col}`, code); await d.pg.waitForTimeout(200);
    await d.pg.click('#col-card [data-edit]'); await d.pg.waitForSelector('#modal [name="cardPay"]', { timeout: 15000 }); await d.pg.waitForTimeout(500); await d.pg.fill('#modal [name="cardPay"]', v);
    await d.shot('forma-' + col); await d.pg.click('#modal button[type="submit"], #modal #f-save'); await d.pg.waitForFunction(() => !document.querySelector('#modal-bg').classList.contains('show'), null, { timeout: 15000 }).catch(() => {}); await d.pg.waitForTimeout(500); };
  await setCard('staff', 'IQX-002', '6 000 000'); await setCard('teachers', 'IQT-001', '2000000'); await setCard('staff', 'IQX-001', '99 000 000');
  ok('kartaga summa xodim va o‘qituvchi formasidan saqlandi (ajratkichli yozuv ham)', q(`select string_agg(trim_scale("cardPay")::text, ',' order by "staffId") from public.staff where "staffId" in ('IQX-001','IQX-002')`) === '99000000,6000000' && q(`select trim_scale("cardPay") from public.teachers where "teacherId"='IQT-001'`) === '2000000', [d.dialogs]);
  await d.pg.fill('#col-search-staff', 'IQX-002').catch(() => {}); ok('ro‘yxatda «Kartaga» ustuni', /Kartaga/i.test(await d.txt('#col-card')), await d.txt('#col-card'));

  // ---------------- 2) HR → kassir → Moliya menejeri → Direktor (tartib avvalgidek)
  await hr.card(); await hr.pg.click('#pr-hr'); await hr.status('hr_sent');
  await k.card(); await k.pg.click('#pr-submit'); await k.status('submitted');
  const line = id => q(`select trim_scale(payable) || '|' || trim_scale("cardDue") from public.payroll_lines where "runId"='${M}' and "personId"='${id}'`);
  ok('vedomost qatorlarida karta qismi muhrlandi: 10 mln = 6 karta + 4 naqd; avans naqddan ayirildi; hammasi kartaga', line('IQX-002') === '10000000|6000000' && line('IQT-001') === '4499667|2000000' && line('IQX-001') === '4500000|4500000' && line('IQT-002') === '5500000|0', ['IQX-002', 'IQT-001', 'IQX-001', 'IQT-002'].map(line));
  ok('kassirga necha xodimda karta summasi yozilmagani aytildi', k.dialogs.some(x => /karta/i.test(x)), k.dialogs);
  await m.tab('approvals'); await m.pg.waitForSelector(`[data-prok="${M}"]`, { timeout: 20000 }); const mq = await m.txt('#view'); await m.shot('moliya');
  ok('Moliya menejeri navbatida Kartaga / Naqd ko‘rinadi, qayta hisob bilan farq yo‘q', /Kartaga/i.test(mq) && /Naqd/i.test(mq) && /12 500 000/.test(mq) && /Qayta hisob bilan farq yo‘q/.test(mq), mq.slice(0, 900));
  await m.pg.click(`[data-prok="${M}"]`); await m.status('fin_ok');
  await k.card(); ok('Direktor tasdiqlamaguncha «Kartaga o‘tkazish» ham, «Oylik tarqatish» ham yo‘q', !(await k.pg.$('#pr-card-list')) && !(await k.pg.$('#pr-pay')));
  await d.tab('approvals'); await d.pg.waitForSelector(`[data-prok="${M}"]`, { timeout: 20000 }); await d.pg.click(`[data-prok="${M}"]`); await d.status('approved');

  // ---------------- 3) naqd qism: oynada usul va summa o'zi tanlanadi, 500 so'mga karrali
  const open = async (g, id) => { await g.card(); await g.pg.click('#pr-pay'); await g.pg.waitForSelector('#sp-t', { timeout: 20000 }); await g.pg.selectOption('#sp-t', id); await g.pg.waitForTimeout(300); await g.pg.waitForFunction(() => { const x = document.querySelector('#sp-do'); return x && !x.disabled; }, null, { timeout: 20000 }); await g.pg.waitForTimeout(200); };
  const val = async g => [await g.pg.$eval('#sp-method', e => e.value), (await g.pg.$eval('#sp-paid', e => e.value)).replace(/\D/g, '')];
  const give = async g => { await g.pg.click('#sp-do'); await g.pg.waitForFunction(() => /berildi|yozildi|kazildi/i.test((document.querySelector('#modal .modal-h h3') || {}).textContent || ''), null, { timeout: 20000 }).catch(() => {}); await g.pg.waitForTimeout(400); return g.txt('#modal'); };
  await open(k, 'IQX-002'); let v = await val(k), i1 = await k.txt('#sp-info'), c1 = await k.txt('#sp-carry'); await k.shot('naqd');
  ok('10 mln xodim: oyna naqd 4 000 000 ni taklif qiladi, karta qismi 6 000 000 alohida ko‘rinadi', v.join() === 'cash,4000000' && /Kartaga 6 000 000/.test(i1) && /yana qoladi: .*karta qismi 6 000 000/.test(c1), [v, i1, c1]);
  await k.pg.selectOption('#sp-method', 'card'); await k.pg.waitForTimeout(300); v = await val(k); ok('usul «karta» qilinsa — summa 6 000 000 ga almashadi', v.join() === 'card,6000000', v);
  await k.pg.selectOption('#sp-method', 'cash'); await k.pg.waitForTimeout(300); let n = k.dialogs.length, done = await give(k);
  ok('naqd qismi berildi: kassa 4 mln ga kamaydi, ogohlantirish chiqmadi, karta qismi qolgani aytildi', pays('IQX-002') === 'cash:4000000' && +bal() === 46000000 && !k.dialogs.slice(n).some(x => /ALLAQACHON|ortiq/i.test(x)) && /karta qismi 6 000 000/.test(done), [pays('IQX-002'), bal(), k.dialogs.slice(n), done]);
  await k.pg.click('#sp-close').catch(() => {});
  await open(k, 'IQT-001'); v = await val(k); c1 = await k.txt('#sp-carry');
  ok('naqd qismi 2 499 667 — taklif 2 499 500, qolgan 167 so‘m keyingi oyga o‘tishi yozilgan', v.join() === 'cash,2499500' && /karta qismi 2 000 000/.test(c1) && /Keyingi oyga qoldiq: 167/.test(c1), [v, c1]);
  await give(k); await k.pg.click('#sp-close').catch(() => {});
  await open(k, 'IQT-001'); v = await val(k); ok('naqd qismi berilgach (167 so‘m qoldiq bilan) oyna karta qismini taklif qiladi', v.join() === 'card,2000000', v); await k.pg.click('#modal .x');
  await open(k, 'IQT-002'); v = await val(k); ok('karta summasi yozilmagan xodim — avvalgidek hammasi naqd', v.join() === 'cash,5500000', v); await k.pg.click('#modal .x');

  // ---------------- 4) karta qismi: ro'yxat bilan
  await k.card(); await k.pg.click('#pr-card-list'); await k.pg.waitForSelector('#pcl', { timeout: 15000 }); let l1 = await k.txt('#modal'); await k.shot('royxat');
  ok('ro‘yxatda uch xodim, jami karta qismi 12 500 000', /Jami: 3 xodim 12 500 000/.test(l1) && !/Sinov Ona tili/.test(l1), l1);
  const dl = k.pg.waitForEvent('download', { timeout: 15000 }); await k.pg.click('#pcl-csv'); const csv = sp(fs.readFileSync(await (await dl).path(), 'utf8'));
  ok('bank uchun ro‘yxat Excel’ga tushadi (karta raqamisiz)', /IQX-002.{0,5}6000000/.test(csv) && /IQT-001.{0,5}2000000/.test(csv) && !/\d{16}/.test(csv), csv);
  for (const w of [390, 1440]) { await k.pg.setViewportSize({ width: w, height: 900 }); await k.pg.waitForTimeout(300); await k.shot('royxat-' + w); if (w === 390) { const x = await k.pg.$eval('#pcl-do', e => { const r = e.getBoundingClientRect(), t = document.querySelector('#pcl').closest('.tablewrap'); return [Math.round(r.left), Math.round(r.right), innerWidth, t.scrollWidth - t.clientWidth, document.documentElement.scrollWidth - innerWidth]; });
      ok('telefonda (390) ro‘yxat va tugma ekranga sig‘adi', x[0] >= 0 && x[1] <= x[2] && x[3] <= 1 && x[4] <= 1, x); } }
  const b0 = bal(); await k.pg.click('#pcl-do'); for (let i = 0; i < 60 && !/karta qismi yozildi/.test(await k.pg.evaluate(() => document.body.innerText)); i++) await k.pg.waitForTimeout(150);
  l1 = await k.txt('#pcl'); ok('yozilgach ro‘yxatdagi sonlar shu zahoti yangilandi', /Jami: 3 xodim 12 500 000 so‘m 12 500 000 so‘m 0/.test(l1), l1);
  ok('«O‘tkazildi deb yozish»: uch xodimga karta to‘lovi yozildi, kassadan pul chiqmadi', pays('IQX-002') === 'cash:4000000,card:6000000' && pays('IQT-001') === 'cash:2499500,card:2000000' && pays('IQX-001') === 'card:4500000' && bal() === b0, [pays('IQX-002'), pays('IQT-001'), pays('IQX-001'), b0, bal(), (await k.txt('#modal')).slice(0, 600)]);
  await k.pg.click('#m-cancel'); await k.card(); await k.pg.click('#pr-card-list'); await k.pg.waitForSelector('#pcl', { timeout: 15000 }); l1 = await k.txt('#pcl');
  ok('qayta ochilganda qoldiq 0, tugma yo‘q (ikki marta yozilmaydi)', /Jami: 3 xodim 12 500 000 so‘m 12 500 000 so‘m 0/.test(l1) && !(await k.pg.$('#pcl-do')), l1);
  await k.pg.click('#m-cancel');
  // ---------------- 5) telefonda berish oynasi va hisob
  await k.pg.setViewportSize({ width: 390, height: 844 }); await open(k, 'IQT-002'); await k.shot('oyna-390');
  ok('telefonda berish oynasi yon tomonga chiqmaydi', await k.pg.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1)); await k.pg.click('#modal .x');
  ok('maosh bitta: jami hisoblangan va soliq bazasi to‘liq summa (karta + naqd = to‘lanadigan)', q(`select trim_scale(gross) from public.payroll_lines where "runId"='${M}' and "personId"='IQX-002'`) === '10000000' && q(`select trim_scale(sum(paid)) from public.salary_payments where month='${M}' and "teacherId"='IQX-002'`) === '10000000');
  ok('sahifada JS xatosi yo‘q', !errs.length, errs);
  console.log(`JAMI (v2): ${res.filter(x => x).length}/${res.length}`);
  await b.close(); process.exit(res.every(x => x) ? 0 : 1);
})().catch(e => { console.log('XATO ' + String(e.stack || e).slice(0, 900)); process.exit(2); });
