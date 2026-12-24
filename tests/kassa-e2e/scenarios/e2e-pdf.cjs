// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): «⬇ PDF» tugmalari (reliz 68; egasi, 2026-12-25:
//   «Maktab hujjatlarni yuklab olishda pdf shaklida ham yuklab olish imkoni bo'lsin. Hozir faqat excel yuklab olish imkoni bor»).
//   Excel / CSV beradigan HAR BIR joyda yonidagi «⬇ PDF» bosiladi va brauzer yuklab olgan fayl tekshiriladi: %PDF, nomi Excel / CSV nomi bilan
//   bir xil (faqat kengaytma .pdf), matnida kirill yo'q, kerakli so'zlar bor. FD-28: kassir va Moliya menejerida — «-ismsiz», ism yo'q.
//   Joylar: kassa (kun yopilgach oyna, kunlik, oylik RP-23, KO-3, oylik to'plam), «Bosh kitob» (barcha bo'limlari va 1C to'plami), RP-09,
//   kontragent ko'chirmasi, ESF maydonlari va INPS reyestri (server javobi — to'qima), o'quvchilar, o'qituvchilar, xodimlar, arxiv, qabul,
//   «Reja va tushum», qarzdorlar. Telefon (390 px): fayl yuklanadi, oyna gorizontal siljimaydi.
//   PDF matni — pdftotext (poppler-utils) bo'lsa; bo'lmasa faqat fayl nomi va turi tekshiriladi.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-pdf.cjs
const E = require('../lib/common.cjs'); const fs = require('fs'); const cp = require('child_process'); const path = require('path');
const { session, ids, q } = E; const OUT = path.join(E.OUT, 'pdf'); fs.mkdirSync(OUT, { recursive: true });
const asUser = (uid, sql) => q(`begin; select set_config('request.jwt.claims', '{"sub":"${uid}","role":"authenticated"}', true); set local role authenticated; ${sql}; commit;`).split('\n').pop();
const res = []; const ok = (n, c, x) => { res.push(!!c); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
const CYR = /[\u0400-\u04FF]/, errs = [];
const HAS_TXT = cp.spawnSync('pdftotext', ['-v']).status === 0;
const text = f => (HAS_TXT ? cp.execFileSync('pdftotext', ['-layout', f, '-'], { encoding: 'utf8' }).replace(/[\s\u00A0]+/g, ' ') : '');
(async () => {
  const b = await E.launch(), today = q('select app.fin_today()'), month = today.slice(0, 7);
  asUser(ids.R_DIR, `select public.fin_org_set('{"nameUz":"«SINOV MAKTAB» MChJ","t1":1000000,"l1":200000,"orgCashMax":1000000000,"kassaGoLive":"${today}"}'::jsonb)::text`);
  asUser(ids.R_DIR, `select public.kassa_opening_set('{"amount":1000000,"startDay":"${today}"}'::jsonb)::text`);
  asUser(ids.R_KAS, `select public.kassa_receipt('{"op":"in_other","amount":180000,"partyType":"other","partyName":"Sinov Mehmon KH","articleId":"IN-06","basis":"Tilxat KH","note":"Sinov","fiscalNo":"000123","clientRef":"pdf-k1-0001"}'::jsonb)::text`);
  q(`insert into public.fin_counterparties (id, kind, name, stir, active) values ('cp_pdf', 'supplier', 'Sinov Taminot PDF MChJ', '', true) on conflict (id) do nothing`);
  q(`insert into public.enrollments (id, name, phone, grade, direction, status, source, "parentName", created) values ('en_pdf', 'Sinov Nomzod', '998000000077', '4', 'uz', 'new', 'sayt', 'Sinov Ota', now()) on conflict (id) do nothing`);

  async function login(uid, vp) {
    const email = q(`select email from public.users where id='${uid}'`);
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: vp || { width: 1440, height: 900 }, acceptDownloads: true });
    await ctx.addInitScript(([k, v]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', 'v2'); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, email, { displayName: 'SINOV' }))]);
    const pg = await ctx.newPage(); pg.on('pageerror', e => errs.push(String(e.stack || e.message).slice(0, 300))); pg.on('dialog', d => d.accept().catch(() => {}));
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 }); await pg.waitForTimeout(600);
    const tab = async k => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); await pg.waitForTimeout(500); };
    const on = sel => pg.waitForFunction(s => { const e = document.querySelector(s); return e && !e.disabled; }, sel, { timeout: 15000 });
    const take = async sel => { await on(sel); const [dl] = await Promise.all([pg.waitForEvent('download', { timeout: 20000 }), pg.$eval(sel, e => e.click())]); return { name: dl.suggestedFilename(), file: await dl.path() }; };
    // Excel / CSV va PDF ketma-ket: nomlari bir xil bo'lishi kerak (kengaytmasiz)
    const pair = async (title, xSel, pSel, want, no) => {
      let x = null, p = null, t = '', why = '';
      try { x = await take(xSel); p = await take(pSel); fs.copyFileSync(p.file, path.join(OUT, p.name)); t = text(p.file); } catch (e) { why = String(e.message).slice(0, 200) + ' | ' + await pg.$$eval('.toast', a => a.map(z => z.textContent).join(' / ')).catch(() => ''); }
      const buf = p ? fs.readFileSync(p.file) : Buffer.alloc(0);
      ok(`${title}: PDF yuklandi, nomi Excel / CSV bilan bir xil${no ? ', ismsiz' : ''}`, !!p && buf.slice(0, 5).toString() === '%PDF-' && p.name === x.name.replace(/\.(xlsx|csv)$/, '') + '.pdf'
        && (!HAS_TXT || (!CYR.test(t) && (want || []).every(w => t.includes(w)) && !(no || []).some(w => t.includes(w)))), { why, x: x && x.name, p: p && p.name, miss: (want || []).filter(w => !t.includes(w)), t: t.slice(0, 400) });
      return p;
    };
    const side = async () => pg.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    return { ctx, pg, tab, on, take, pair, side };
  }
  const NAME = 'Sinov Mehmon KH';

  // ---------------- 1) kassir: kun yopilishi va kassa hisobotlari — ismsiz
  {
    const k = await login(ids.R_KAS); await k.tab('kassa'); await k.pg.waitForSelector('#ks-close', { timeout: 15000 });
    await k.pg.click('#ks-close'); await k.pg.waitForSelector('#kc-counted'); await k.pg.fill('#kc-counted', '1 180 000');
    if (await k.pg.$('#kz-no')) { await k.pg.fill('#kz-no', 'Z-1'); await k.pg.fill('#kz-cash', '180000'); await k.pg.fill('#kz-card', '0'); }
    await k.pg.click('#kc-save'); await k.pg.waitForSelector('#kcd-close', { timeout: 20000 });
    await k.pair('kassir, kun yopilgach oyna', '#kcd-xlsx', '#kcd-pdf', ['180 000'], [NAME]);
    await k.pg.click('#kcd-close'); await k.pg.click('#ks-dayrep'); await k.pair('kassir, «Kunlik hisobot»', '#kdr-xlsx', '#kdr-pdf', ['180 000', 'Statiya'], [NAME]);
    await k.pg.click('#m-cancel'); await k.pg.click('#ks-monrep'); await k.pg.waitForSelector('#kmr-month'); await k.on('#kmr-pdf'); await k.pg.selectOption('#kmr-month', month); await k.pg.waitForTimeout(900);
    await k.pair('kassir, «Oylik hisobot» (RP-23)', '#kmr-xlsx', '#kmr-pdf', ['180 000'], [NAME]);
    await k.pg.click('#m-cancel'); await k.pg.click('#ks-ko3'); await k.pg.waitForSelector('#kj-print');
    ok('kassir: KO-3 oynasida Excel ham, PDF ham yo‘q (FD-28)', !(await k.pg.$('#kj-xlsx')) && !(await k.pg.$('#kj-pdf')));
    await k.ctx.close();
  }
  // ---------------- 2) Moliya menejeri — ismsiz; Direktor — ismli
  for (const [who, uid, named] of [['Moliya menejeri', ids.R_MOL, false], ['Direktor', ids.R_DIR, true]]) {
    const m = await login(uid); const hide = named ? null : [NAME];
    await m.tab('kassa'); await m.pg.waitForSelector('#ks-ko3', { timeout: 15000 });
    await m.pg.click('#ks-ko3'); await m.pair(`${who}, KO-3 jurnal`, '#kj-xlsx', '#kj-pdf', named ? [NAME] : ['180 000'], hide);
    await m.pg.click('#m-cancel'); await m.pg.click('#ks-mx'); await m.pair(`${who}, kassa oylik to‘plami`, '#km-pack', '#km-pdf', ['180 000'], hide);
    await m.pg.click('#m-cancel');
    await m.tab('finance'); await m.pg.waitForSelector('#fin-debt-csv', { timeout: 15000 }).catch(() => {});
    if (await m.pg.$('#fin-debt-csv')) await m.pair(`${who}, qarzdorlar`, '#fin-debt-csv', '#fin-debt-pdf', ['Qarzdorlar']);
    else ok(`${who}: qarzdorlar ro‘yxati ochildi`, false);
    if (named) await m.pg.screenshot({ path: path.join(OUT, 'moliya-1440.png') });
    await m.tab('accounting'); await m.pg.waitForSelector('#ac-gl', { timeout: 15000 });
    await m.pg.click('#ac-rp09'); await m.pair(`${who}, RP-09 matritsa`, '#mx-xlsx', '#mx-pdf', ['Matritsa']); await m.pg.click('#m-cancel');
    await m.pg.click('#ac-gl'); await m.pg.waitForSelector('#gl-tabs');
    for (const t of await m.pg.$$eval('#gl-tabs [data-tab]', a => a.map(x => x.dataset.tab))) {
      await m.pg.click(`#gl-tabs [data-tab="${t}"]`); await m.pg.waitForFunction(() => !document.querySelector('#gl-body .loading'), null, { timeout: 15000 });
      if (['card', 'analysis'].includes(t)) { await m.pg.fill('#gl-acc', '5010'); await m.pg.click('#gl-load'); }
      await m.pg.waitForTimeout(700);
      const st = await m.pg.evaluate(() => [document.querySelector('#gl-xlsx').disabled, document.querySelector('#gl-pdf').disabled]);
      if (st[0]) ok(`${who}, «Bosh kitob» ${t}: Excel o‘chiq bo‘lsa PDF ham o‘chiq`, st[1]); else await m.pair(`${who}, «Bosh kitob» ${t}`, '#gl-xlsx', '#gl-pdf', [], hide);
    }
    await m.pair(`${who}, «Bosh kitob» oylik to‘plam (1C)`, '#gl-pack', '#gl-pack-pdf', [], hide);
    if (named) await m.pg.screenshot({ path: path.join(OUT, 'gl-1440.png') });
    await m.pg.click('#m-cancel');
    await m.pg.click('#ac-cp'); await m.pg.waitForSelector('[data-stmt="cp_pdf"]', { timeout: 15000 }); await m.pg.click('[data-stmt="cp_pdf"]');
    await m.pair(`${who}, kontragent ko‘chirmasi`, '#cs-xlsx', '#cs-pdf', ['Sinov Taminot PDF']); await m.pg.keyboard.press('Escape');
    if (named) {   // ESF va INPS reyestri: server javobi — to'qima (stendda maosh va tashkilot to'lovi yo'q)
      const J = o => r => r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(o) });
      await m.ctx.route('**/rpc/fin_esf_state', J({ month, from: month + '-01', rows: [{ id: 'cpo', name: 'Sinov Zavod AJ', stir: '000000301', students: 1, charged: 2000000, paid: 2000000, missing: [] }], accounts: [], cfg: {} }));
      await m.ctx.route('**/rpc/fin_esf_fields', J({ seller: { name: 'SINOV MAKTAB', stir: '000000300', account: '20208000000000000001', mfo: '00201' }, buyer: { name: 'Sinov Zavod AJ', stir: '000000301', contractNo: '15', contractDate: '2026-09-01' }, items: [{ no: 1, name: 'Ta’lim xizmati', ikpu: '00000000000000000', unit: 'xizmat', qty: 1, price: 2000000, amount: 2000000, vat: 'QQSsiz' }], total: 2000000 }));
      await m.ctx.route('**/rpc/fin_ptax_state', J({ month, people: [{ type: 'staff', pid: 's1', e: 'E-1', name: 'Sinov Xodim', amount: 5000000, pit: 600000, inps: 5000, social: 600000, net: 4400000 }], totals: { n: 1, amount: 5000000 }, rate: {}, problems: [], pay: [] }));
      await m.tab('accounting'); await m.pg.waitForSelector('#ac-esf', { timeout: 15000 });
      await m.pg.click('#ac-esf'); await m.pg.click('[data-a="fields"]'); await m.pair('ESF maydonlari', '#es-csv', '#es-pdf', ['Sinov Zavod AJ', '01.09.2026', '2 000 000', '00000000000000000']); await m.pg.click('#m-cancel');
      await m.pg.click('#ac-ptax'); await m.pair('INPS reyestri', '#pt-csv', '#pt-pdf', ['Sinov Xodim', '4 400 000', 'Jami']); await m.pg.click('#m-cancel');
    }
    await m.ctx.close();
  }
  // ---------------- 3) Direktor: ro'yxatlar; boshqa rollarda tugma Excel / CSV bilan birga yo'q
  {
    const d = await login(ids.R_DIR);
    await d.tab('students'); await d.pg.waitForSelector('#stu-export'); await d.pg.waitForTimeout(1200); await d.pair('o‘quvchilar', '#stu-export', '#stu-export-pdf', ['O‘quvchilar ro‘yxati', '998']);
    await d.pg.screenshot({ path: path.join(OUT, 'oquvchilar-1440.png') });
    for (const [t, n] of [['teachers', 'o‘qituvchilar'], ['staff', 'xodimlar']]) { await d.tab(t); await d.pg.waitForSelector('#col-export'); await d.pg.waitForTimeout(900); await d.pair(n, '#col-export', '#col-export-pdf', ['Sinov']); }
    await d.tab('archive'); await d.pg.waitForSelector('#ar-csv'); await d.pg.waitForTimeout(900); await d.pair('arxiv', '#ar-csv', '#ar-pdf', ['Arxiv']);
    await d.tab('enrollments'); await d.pg.waitForSelector('#adm-export'); await d.pg.waitForTimeout(900); await d.pair('qabul', '#adm-export', '#adm-export-pdf', ['Sinov Nomzod', '998000000077']);
    await d.tab('planfact'); await d.pg.waitForSelector('#pf-csv'); await d.pg.waitForTimeout(1200); await d.pair('«Reja va tushum»', '#pf-csv', '#pf-pdf', ['Reja va tushum']);
    await d.ctx.close();
    const r = await login(ids.R_REC); const seen = [];
    for (const t of ['students', 'enrollments', 'archive']) if (await r.pg.$(`#tabs button[data-tab="${t}"]`)) { await r.tab(t); await r.pg.waitForTimeout(700);
      seen.push(...await r.pg.$$eval('#stu-export,#stu-export-pdf,#adm-export,#adm-export-pdf,#ar-csv,#ar-pdf', a => a.map(x => x.id))); }
    ok('qabulxona: ro‘yxat eksporti ham, PDF ham yo‘q', !seen.length, seen); await r.ctx.close();
  }
  // ---------------- 4) telefon: 390 px
  {
    const d = await login(ids.R_DIR, { width: 390, height: 844 });
    for (const [t, s] of [['students', '#stu-export-pdf'], ['enrollments', '#adm-export-pdf'], ['archive', '#ar-pdf'], ['planfact', '#pf-pdf'], ['finance', '#fin-debt-pdf']]) { await d.tab(t); await d.pg.waitForSelector(s, { timeout: 15000 }); await d.pg.waitForTimeout(900);
      const w = await d.side(), bx = await d.pg.$eval(s, e => { const r = e.getBoundingClientRect(); return [r.left, r.right, r.height]; });
      await d.pg.$eval(s, e => e.scrollIntoView({ block: 'center' })); await d.pg.screenshot({ path: path.join(OUT, `tel-${t}.png`) });
      ok(`telefon, ${t}: PDF tugmasi ekranda, sahifa siljimaydi`, w <= 1 && bx[0] >= 0 && bx[1] <= 390, [w, bx]); }
    const p = await d.take('#fin-debt-pdf'); ok('telefon: PDF fayl yuklandi', /^qarzdorlar-.*\.pdf$/.test(p.name), p.name);
    await d.tab('accounting'); await d.pg.waitForSelector('#ac-gl'); await d.pg.click('#ac-gl'); await d.on('#gl-pdf');
    const o = await d.pg.$$eval('.modal-f .btn', a => a.map(x => { const r = x.getBoundingClientRect(); return [x.id, Math.round(r.left), Math.round(r.right)]; }));
    ok('telefon, «Bosh kitob»: pastki tugmalar ekranga sig‘adi', o.every(x => x[1] >= 0 && x[2] <= 390) && (await d.side()) <= 1, o);
    await d.pg.screenshot({ path: path.join(OUT, 'tel-gl.png') }); await d.ctx.close();
  }
  ok('sahifada JS xatosi yo‘q', !errs.length, errs);
  await b.close(); console.log(`JAMI (v2): ${res.filter(Boolean).length}/${res.length}`); process.exit(res.every(Boolean) ? 0 : 1);
})().catch(e => { console.log('XATO', e.stack || e); process.exit(2); });
