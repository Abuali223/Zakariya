// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): oylik vedomostining yangi tartibi (egasi, 2026-12-24;
//   reliz 66) — har qadam O'Z roli bilan brauzerda: HR yuboradi → kassir hisoblab vedomost tayyorlaydi → Moliya menejeri tasdiqlaydi →
//   Direktor imzo va tasdiq → kassir oylik tarqatadi. Direktor tasdig'isiz to'lov yo'q (oyna ham, baza ham); tuzatishga qaytarish;
//   «Hujjatlar» bo'limi: qayta ko'rish, chop etish, muddatdan keyin «NUSXA».  Yangi stend bilan (bash stand.sh reset dev):
//   node scenarios/e2e-vedomost.cjs
const E = require('../lib/common.cjs'); const { session, ids, OUT, q } = E; const fs = require('fs');
const raw = (uid, sql) => `begin; select set_config('request.jwt.claims', '{"sub":"${uid}","role":"authenticated"}', true); set local role authenticated; ${sql}; commit;`;
const asUser = (uid, sql) => q(raw(uid, sql)).split('\n').pop();
const denied = (uid, sql) => { try { return 'O‘TDI: ' + asUser(uid, sql); } catch (e) { return String(e.stderr || e.message); } };
const res = []; const ok = (n, c, x) => { res.push(!!c); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
fs.mkdirSync(OUT, { recursive: true });
const errs = [], HR = 'u_hr_vd', ACC = 'u_acc_vd';
(async () => {
  const b = await E.launch();
  const today = q('select app.fin_today()'), cur = today.slice(0, 7);
  const M = q(`select to_char(date '${cur}-01' - 1, 'YYYY-MM')`);   // o'tgan (tugagan) oy
  q(`insert into public.users (id, email, name, role, status, verified, "extraRoles") values
      ('${HR}', 'hr.vd@example.org', 'Sinov Kadrlar', 'hr', 'active', true, '[]'), ('${ACC}', 'buxgalter.vd@example.org', 'Sinov Buxgalter', 'accountant', 'active', true, '[]')`);
  asUser(ids.R_DIR, `select public.fin_org_set('{"nameUz":"«SINOV MAKTAB» МЧЖ","t1":1000000,"l1":200000,"orgCashMax":1000000000,"kassaGoLive":"${today}"}'::jsonb)::text`);
  asUser(ids.R_DIR, `select public.kassa_opening_set('{"amount":50000000,"startDay":"${today}"}'::jsonb)::text`);
  q(`insert into public.config (id, "payrollApprovalFrom") values ('finance', '${M}') on conflict (id) do update set "payrollApprovalFrom" = excluded."payrollApprovalFrom"`);
  const run = c => q(`select coalesce((select ${c} from public.payroll_runs where id = '${M}'), '-')`);
  let nPay = 0; const PAY = (tid, sum, meth) => `select public.kassa_salary_pay(jsonb_build_object('id', 'sp_vd_${++nPay}', 'method', '${meth}', 'teacherId', '${tid}', 'payeeRef', 'teachers:' || (select id from public.teachers where "teacherId" = '${tid}'), 'month', '${M}', 'gross', ${sum}, 'advance', 0, 'net', ${sum}, 'paid', ${sum}, 'date', '${today}'))::text`;
  const bal = () => q(`select trim_scale(app.kassa_day_balance(id)) from public.cash_days where desk='main' and status='open'`);

  async function login(uid) {
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', 'v2'); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {}
      window.__pr = []; new MutationObserver(ms => ms.forEach(m => m.addedNodes.forEach(n => { if (n.tagName === 'IFRAME') setTimeout(() => { try { window.__pr.push(n.contentDocument.documentElement.outerHTML); } catch (e) {} }, 500); }))).observe(document, { childList: true, subtree: true }); },
      ['sb-127-auth-token', JSON.stringify(session(uid, q(`select email from public.users where id='${uid}'`), { displayName: 'SINOV' }))]);
    const pg = await ctx.newPage(), dialogs = [], answers = [];
    pg.on('pageerror', e => errs.push(String(e.stack || e.message).slice(0, 300)));
    pg.on('dialog', d => { dialogs.push(d.type() + ': ' + d.message()); d.accept(d.type() === 'prompt' ? (answers.shift() || '') : undefined).catch(() => {}); });
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 1, null, { timeout: 30000 }); await pg.waitForTimeout(700);
    const tab = async k => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); };
    // «Xodimlar davomati» → «Oylik hisobot» → vedomost kartasi
    const card = async () => { await tab('staffatt'); await pg.waitForSelector('#sa-mode', { timeout: 15000 }); await pg.selectOption('#sa-mode', 'month'); await pg.fill('#sa-month', M); await pg.dispatchEvent('#sa-month', 'change');
      await pg.waitForFunction(m => (document.querySelector('#pr-card') || {}).textContent?.includes('Oylik vedomost — ' + m), M, { timeout: 20000 }); await pg.waitForTimeout(300); };
    const cardTxt = () => pg.$eval('#pr-card', e => e.innerText.replace(/\s+/g, ' '));
    const btns = async () => pg.$$eval('#pr-card button[id]', a => a.map(x => x.id).join(','));
    const queue = async () => { await tab('approvals'); await pg.waitForTimeout(1500); };
    const status = async s => { for (let i = 0; i < 60 && run('status') !== s; i++) await pg.waitForTimeout(150); await pg.waitForTimeout(500); return run('status'); };
    const printed = async (n0) => { await pg.waitForFunction(n => window.__pr.length > n, n0 || 0, { timeout: 15000 }).catch(() => {}); return pg.evaluate(() => window.__pr[window.__pr.length - 1] || ''); };
    const nPr = () => pg.evaluate(() => window.__pr.length);
    const toasts = () => pg.evaluate(() => [...document.querySelectorAll('.toast')].map(e => e.textContent).join(' | '));
    return { ctx, pg, dialogs, answers, tab, card, cardTxt, btns, queue, status, printed, nPr, toasts };
  }
  const txt = h => h.replace(/<style[\s\S]*?<\/style>/g, ' ').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ');
  const hr = await login(HR), k = await login(ids.R_KAS), m = await login(ids.R_MOL), d = await login(ids.R_DIR), a = await login(ACC);

  // ---------------- 1) HR'dan oldin: kassir tayyorlay olmaydi, hech kim pul bera olmaydi
  await k.card();
  ok('HR yubormaguncha kassirda «Vedomost tayyorlash» tugmasi yo‘q, sababi yozilgan', !/pr-submit/.test(await k.btns()) && /HR hali oy ma’lumotini yubormagan/.test(await k.cardTxt()), [await k.btns(), await k.cardTxt()]);
  await m.card(); ok('Moliya menejerida vedomost tuzish va yuborish tugmalari yo‘q', !/pr-submit|pr-hr/.test(await m.btns()), await m.btns());
  // ---------------- 2) HR yuboradi
  await hr.card();
  ok('HR kartasi: «Buxgalter va kassirga yuborish» bor, tasdiqlash / tayyorlash yo‘q', /pr-hr/.test(await hr.btns()) && !/pr-go|pr-submit/.test(await hr.btns()), await hr.btns());
  hr.answers.push('Davomat tekshirildi'); await hr.pg.click('#pr-hr');
  ok('HR yubordi: holat, kim va qachon yozildi', await hr.status('hr_sent') === 'hr_sent' && run(`"hrBy" || '|' || ("hrAt" is not null) || '|' || "hrNote"`) === `${HR}|true|Davomat tekshirildi`, [run('status'), hr.dialogs, await hr.toasts()]);
  await a.queue(); ok('buxgalter «Tasdiqlash»da HR yuborganini ko‘radi', (await a.pg.$eval('#view', e => e.innerText)).includes(M) && !!(await a.pg.$('[data-prmon]')), (await a.pg.$eval('#view', e => e.innerText)).slice(0, 400));
  // ---------------- 3) kassir hisoblab tayyorlaydi
  await k.queue(); await k.pg.waitForSelector(`[data-prmon="${M}"]`, { timeout: 15000 }).catch(() => {});
  ok('kassir «Tasdiqlash»da shu oyni navbatda ko‘radi', !!(await k.pg.$(`[data-prmon="${M}"]`)));
  await k.card(); await k.pg.click('#pr-submit');
  ok('kassir vedomostni hisoblab, Moliya menejeriga yubordi (qatorlar bilan)', await k.status('submitted') === 'submitted' && run('"preparedBy"') === ids.R_KAS && +q(`select count(*) from public.payroll_lines where "runId"='${M}'`) >= 3, [run('status'), k.dialogs, await k.toasts()]);
  const payT = q(`select trim_scale(payable) from public.payroll_lines where "runId"='${M}' and "personId"='IQT-001'`);
  // ---------------- 4) Direktor Moliya menejeridan oldin tasdiqlay olmaydi; kassir pul bera olmaydi
  const payTry = () => denied(ids.R_KAS, PAY('IQT-001', 100000, 'cash'));
  await d.queue(); ok('Moliya menejeri tasdiqlamaguncha Direktorda «Tasdiqlash» tugmasi chiqmaydi', !(await d.pg.$('[data-prok]')));
  const early = denied(ids.R_DIR, `select public.payroll_decide('${M}', true, null)::text`);
  ok('baza: Direktor bosqichni chetlab o‘ta olmaydi', run('status') === 'submitted' && /finance_mgr|stage/.test(early), early);
  // ---------------- 5) Moliya menejeri tuzatishga qaytaradi → kassir qayta tayyorlaydi → tasdiqlaydi
  await m.queue(); await m.pg.waitForSelector(`[data-prno="${M}"]`, { timeout: 20000 });
  m.answers.push('Avans tekshirilsin'); await m.pg.click(`[data-prno="${M}"]`);
  ok('Moliya menejeri sabab bilan tuzatishga qaytardi', await m.status('returned') === 'returned' && run('"returnNote"') === 'Avans tekshirilsin', [run('status'), await m.toasts()]);
  await k.card(); ok('kassir qaytarish sababini ko‘radi va qayta tayyorlay oladi', /Avans tekshirilsin/.test(await k.cardTxt()) && /pr-submit/.test(await k.btns()), await k.cardTxt());
  await k.pg.click('#pr-submit'); await k.status('submitted');
  await m.queue(); await m.pg.waitForSelector(`[data-prok="${M}"]`, { timeout: 20000 });
  ok('Moliya menejeri ekranida qayta hisob bilan farq yo‘q', /Qayta hisob bilan farq yo‘q/.test(await m.pg.$eval('#view', e => e.innerText)), (await m.pg.$eval('#view', e => e.innerText)).slice(0, 700));
  await m.pg.click(`[data-prok="${M}"]`);
  ok('Moliya menejeri tasdiqladi — Direktorga o‘tdi', await m.status('fin_ok') === 'fin_ok' && run('"finBy"') === ids.R_MOL, [run('status'), await m.toasts()]);
  // ---------------- 6) Direktor hali tasdiqlamagan: to'lov yo'q
  const p1 = payTry();
  ok('baza: Direktor tasdiqlamaguncha kassir oylik bera olmaydi', /tasdiqla/i.test(p1) && !/O‘TDI/.test(p1) && q(`select count(*) from public.salary_payments where month='${M}'`) === '0', p1);
  await k.card();
  ok('kartada «Oylik tarqatish» tugmasi hali yo‘q', !/pr-pay/.test(await k.btns()), await k.btns());
  // oyna qo'lda ochilsa ham (masalan, boshqa oydan shu oyga o'tkazilsa) — yopiq
  await k.pg.evaluate(M => { window.__m = M; }, M); await k.pg.waitForSelector('[data-paysal]', { timeout: 5000 }).catch(() => {});
  const other = await k.pg.$('[data-paysal]');
  if (other) { await other.click(); await k.pg.waitForSelector('#sp-t', { timeout: 15000 }); await k.pg.selectOption('#sp-t', 'IQT-001'); await k.pg.waitForTimeout(2500); }
  const blk = !other ? null : await k.pg.$eval('#modal', e => [e.innerText.replace(/\s+/g, ' '), document.querySelector('#sp-do') ? document.querySelector('#sp-do').disabled : null]);
  ok('kassir oynasida: vedomost tasdiqlanmagani yozilgan, «Berish» tugmasi yopiq', !blk || (blk[1] === true && /hali tasdiqlamagan/i.test(blk[0])), blk);
  await k.pg.screenshot({ path: OUT + '/vd-kassir-yopiq.png' }); await k.pg.click('#modal .x').catch(() => {}); 
  // ---------------- 7) Direktor: imzo uchun chop etadi va tizimda tasdiqlaydi
  await d.queue(); await d.pg.waitForSelector(`[data-prpaper="${M}"]`, { timeout: 20000 });
  let n = await d.nPr(); await d.pg.click(`[data-prpaper="${M}"]`); const h1 = await d.printed(n), t1 = txt(h1);
  ok('vedomost qog‘ozi: xodimlar, jami, imzo joylari; asl nusxa (NUSXA belgisisiz), lotinda', /VEDOMOST/i.test(t1) && /Sinov Ona tili/.test(t1) && /imzo/i.test(t1) && /Direktor/.test(t1) && !/NUSXA(?!SI)/.test(t1) && !/[\u0400-\u04FF]/.test(t1), t1.slice(0, 900));
  fs.writeFileSync(OUT + '/vd-asl.html', h1);
  await d.pg.screenshot({ path: OUT + '/vd-direktor.png', fullPage: true });
  await d.pg.waitForSelector(`[data-prok="${M}"]`); await d.pg.click(`[data-prok="${M}"]`);
  ok('Direktor tizimda tasdiqladi', await d.status('approved') === 'approved' && run('"approvedBy"') === ids.R_DIR, [run('status'), await d.toasts()]);
  // ---------------- 8) endi kassir tarqatadi — faqat vedomost summasidan oshmasdan
  await k.card(); ok('kartada to‘rt qadam ham bajarilgan (kim va qachon)', ((await k.cardTxt()).match(/✓/g) || []).length >= 4 && /Sinov Kadrlar/.test(await k.cardTxt()) && /Sinov Moliyachi/.test(await k.cardTxt()), await k.cardTxt());
  await k.pg.screenshot({ path: OUT + '/vd-kassir-karta.png' });
  // o'sha tasdiqlangan oy, o'sha karta: kassirda tugma bor, HR'da yo'q
  await hr.card(); ok('«Oylik tarqatish»: kassirda bor, HR’da yo‘q', /pr-pay/.test(await k.btns()) && !/pr-pay/.test(await hr.btns()), [await k.btns(), await hr.btns()]);
  await k.pg.click('#pr-pay'); await k.pg.waitForSelector('#sp-t', { timeout: 20000 }); await k.pg.selectOption('#sp-t', 'IQT-001'); await k.pg.waitForFunction(() => { const x = document.querySelector('#sp-do'); return x && !x.disabled; }, null, { timeout: 20000 });
  await k.pg.fill('#sp-paid', '1 000 000'); await k.pg.click('#sp-do');
  await k.pg.waitForFunction(() => /Maosh berildi/.test((document.querySelector('#modal .modal-h h3') || {}).textContent || ''), null, { timeout: 20000 }).catch(() => {});
  await k.pg.waitForTimeout(500);
  ok('kassir oylik berdi: chiqim orderi yozildi, kassa qoldig‘i 1 000 000 ga kamaydi', q(`select count(*) || '|' || trim_scale(sum(paid)) from public.salary_payments where month='${M}' and "teacherId"='IQT-001'`) === '1|1000000' && +bal() === 49000000, [bal(), await k.toasts()]);
  const over = denied(ids.R_KAS, PAY('IQT-001', +payT, 'cash'));
  ok('baza: vedomostdagi summadan ortiq berilmaydi', !/O‘TDI/.test(over) || /"ok": false/.test(over), over);
  await k.pg.click('#sp-close').catch(() => {});
  // ---------------- 9) kim nima qila olmaydi (baza)
  const no = [['HR tasdiqlay olmaydi', HR, `select public.payroll_decide('${M}', true, null)::text`], ['HR oylik bera olmaydi', HR, PAY('IQT-002', 1000, 'cash')],
    ['Moliya menejeri oylik bera olmaydi', ids.R_MOL, PAY('IQT-002', 1000, 'card')], ['buxgalter tasdiqlay olmaydi', ACC, `select public.payroll_decide('${M}', false, 'x')::text`],
    ['Moliya menejeri vedomost tuza olmaydi', ids.R_MOL, `select public.payroll_submit('${M}', '[]'::jsonb, null)::text`]].map(x => [x[0], denied(x[1], x[2])]);
  ok('baza: ' + no.map(x => x[0]).join('; '), no.every(x => !/O‘TDI/.test(x[1])), no);
  // ---------------- 10) «Hujjatlar»: ko'rish, qayta chop etish, muddatdan keyin NUSXA
  const row = kind => k.pg.evaluate(t => { const tr = [...document.querySelectorAll('#fd-out tbody tr')].find(x => x.innerText.includes(t)); return tr ? [tr.innerText.replace(/\s+/g, ' '), tr.querySelector('[data-fdv]').dataset.fdv] : null; }, kind);
  const openDocs = async () => { await k.tab('docs'); await k.pg.waitForSelector('#fd-out table', { timeout: 15000 }); };
  await openDocs(); let r = await row('Oylik maosh vedomosti'), o = await row('Chiqim orderi');
  ok('«Hujjatlar»: vedomost va maosh orderi ro‘yxatda, «Asl nusxa»', !!r && /Asl nusxa/.test(r[0]) && !!o && /Asl nusxa/.test(o[0]), [r, o]);
  await k.pg.waitForTimeout(600);
  const vis = async w => { await k.pg.setViewportSize({ width: w, height: 900 }); await k.pg.waitForTimeout(400); await k.pg.screenshot({ path: `${OUT}/vd-hujjatlar-${w}.png` });
    return k.pg.$eval('[data-fdp="0"]', e => { e.scrollIntoView({ block: 'center' }); const r = e.getBoundingClientRect(); return r.width > 0 && r.right <= innerWidth && document.documentElement.scrollWidth <= innerWidth + 1; }); };
  const v390 = await vis(390), v1024 = await vis(1024), v1440 = await vis(1440);
  ok('«Hujjatlar»: «Chop etish» tugmasi telefonda (390), planshetda (1024) va kompyuterda (1440) ko‘rinib turadi', v390 && v1024 && v1440, [v390, v1024, v1440]);
  await k.pg.click(`[data-fdv="${r[1]}"]`); await k.pg.waitForSelector('#fd-frame', { timeout: 15000 });
  const v1 = txt(await k.pg.$eval('#fd-frame', e => e.srcdoc)); ok('vedomost qayta ochildi: oynada to‘liq qog‘oz, asl', /VEDOMOST/i.test(v1) && !/NUSXA(?!SI)/.test(v1), v1.slice(0, 400));
  n = await k.nPr(); await k.pg.click('#fd-print'); const h2 = txt(await k.printed(n)); ok('oynadan chop etildi — hali asl (nechta chop etilsa ham)', /VEDOMOST/i.test(h2) && !/NUSXA(?!SI)/.test(h2), h2.slice(0, 400));
  await k.pg.click('#fd-close');
  await E.aged('payroll', M, 7, async () => { await openDocs(); const x = await row('Oylik maosh vedomosti'); n = await k.nPr(); await k.pg.click(`[data-fdp="${x[1]}"]`); const h = await k.printed(n);
    fs.writeFileSync(OUT + '/vd-nusxa.html', h); ok('3 ish kunidan keyin: ro‘yxatda «Nusxasi beriladi», qog‘ozda «NUSXA»', /Nusxasi beriladi/.test(x[0]) && /NUSXA(?!SI)/.test(txt(h)), [x, txt(h).slice(0, 400)]); });
  const did = q(`select "cashDocId" from public.salary_payments where month='${M}' and "teacherId"='IQT-001'`);
  await E.aged('doc', did, 3, async () => { await openDocs(); const x = await row('Chiqim orderi'); n = await k.nPr(); await k.pg.click(`[data-fdp="${x[1]}"]`); const h = txt(await k.printed(n));
    ok('chiqim orderi 3 kundan keyin — «NUSXA»', /Nusxasi beriladi/.test(x[0]) && /NUSXA(?!SI)/.test(h), [x, h.slice(0, 400)]); });
  await a.tab('docs'); await a.pg.waitForSelector('#fd-out table', { timeout: 15000 }); ok('buxgalter ham «Hujjatlar»da vedomostni ko‘radi', /Oylik maosh vedomosti/.test(await a.pg.$eval('#fd-out', e => e.innerText)));
  await hr.card(); n = await hr.nPr(); await hr.pg.click('#pr-print'); const h3 = txt(await hr.printed(n));
  ok('HR: «Hujjatlar» bo‘limi (kassa hujjatlari) yo‘q, vedomostni o‘z kartasidan ko‘radi va chop etadi', !(await hr.pg.$('#tabs button[data-tab="docs"]')) && /VEDOMOST/i.test(h3), h3.slice(0, 300));
  // ---------------- 11) tarix: har qadam — kim, qachon
  const st = JSON.parse(asUser(ids.R_DIR, `select public.payroll_flow('${M}')::text`)).steps.map(x => x.step).join(',');
  ok('tarixda barcha qadamlar tartib bilan', st === 'hr_send,submit,return,submit,fin_ok,approve', st);
  // qog'oz rasmi (ko'z bilan tekshirish uchun)
  const pp = await b.newPage({ viewport: { width: 1123, height: 794 } });
  for (const f of ['vd-asl', 'vd-nusxa']) { await pp.setContent(fs.readFileSync(`${OUT}/${f}.html`, 'utf8').replace(/<script[\s\S]*?<\/script>/g, '')); await pp.emulateMedia({ media: 'print' }); await pp.screenshot({ path: `${OUT}/${f}.png`, fullPage: true }); await pp.pdf({ path: `${OUT}/${f}.pdf`, preferCSSPageSize: true }).catch(() => {}); }
  ok('sahifada JS xatosi yo‘q', !errs.length, errs);
  console.log(`JAMI (v2): ${res.filter(x => x).length}/${res.length}`);
  await b.close(); process.exit(res.every(x => x) ? 0 : 1);
})().catch(e => { console.log('XATO ' + String(e.stack || e).slice(0, 900)); process.exit(2); });
