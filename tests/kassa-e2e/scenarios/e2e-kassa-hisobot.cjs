// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): kassir hisobotlari (moliya reliz 61; egasi,
//   2026-12-18: «Kassir kunlik oylik xisobotlarni tayorlay olsin. Kun yopilganda öşa kungi xisobot tayyor bölsin. Barça işlarni
//   avtomatlaştirib ber.»).
//   1) Kassir kunni yopadi → «✅ Kun yopildi — hisobotlar tayyor (DD.MM.YYYY)» oynasi: kun yakuni (server hisoblagan farq), KO-4 / RP-02 /
//      Excel tugmalari, Direktorga Telegram qatori; «🖨 Kunlik hisobot (RP-02)» — lotinda (kirill yo'q), qoralamasiz, sanalgan summa;
//      «⬇ Excel (kun)» — ismsiz fayl (FD-28); «🖨 Kassa kitobi varag‘i (KO-4)» — asl nusxa (chop etish jurnalida — kassir).
//   2) «📄 Kunlik hisobot» — istalgan kun: bugungi (yopilgan) kun, kassa kuni yo'q kun (oldingi kun) — xabar va tugmalar o'chiq, qaytish,
//      RP-02 chop etish.
//   3) «📅 Oylik hisobot» (RP-23) — sukut oyi (oyning 1–5 kunlari — o'tgan oy), joriy oy: jamlar, kunlar jadvali, ogohlantirish
//      (tekshirilmagan kun), «🖨 Chop etish» — RP-23 lotinda, «QORALAMA» (oy tugamagan), Excel — kassirga ismsiz.
//   4) Moliya menejeri (2-ro'yxat) — tugmalar bor, Excel ismsiz; Direktor — Excel ismli (kassir ustuni).
//   Excel fayllari yuklab olinmaydi: sahifadagi XLSX.writeFile ushlanib, fayl nomi va varaqlari tekshiriladi.
//   Server 61-relizdan eski bo'lsa (app.kassa_version() < 61) — tugma va oyna yo'q: ssenariy o'tkazib yuboriladi (JAMI 0/0).
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-kassa-hisobot.cjs
const E = require('../lib/common.cjs'); const fs = require('fs');
const OUT = E.OUT;
const { session, ids } = E;
const UI = 'v2';
const q = E.q;
const asUser = (uid, sql) => q(`begin; select set_config('request.jwt.claims', '{"sub":"${uid}","role":"authenticated"}', true); set local role authenticated; ${sql}; commit;`).split('\n').pop();
const res = []; const ok = (n, c, x) => { res.push({ n, ok: !!c }); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
fs.mkdirSync(OUT, { recursive: true });
const allErrs = [];
const CYR = /[\u0400-\u04FF]/;
const dmy = d => String(d).slice(8, 10) + '.' + String(d).slice(5, 7) + '.' + String(d).slice(0, 4);
// fin-kassa.js reportMonthDefault bilan bir xil qoida: oyning 1–5 kunlari — o'tgan oy
const monthDefault = d => { let y = +d.slice(0, 4), m = +d.slice(5, 7); if (+d.slice(8, 10) <= 5 && --m < 1) { m = 12; y--; } return `${y}-${String(m).padStart(2, '0')}`; };
const zFill = async pg => { if (!(await pg.$('#kz-no'))) return false; const t = q(`select coalesce(app.kassa_z_state(id), '{}')::text from public.cash_days where desk='main' and status='open'`); const z = t ? JSON.parse(t) : {};
  if (!z.needed) return false; await pg.fill('#kz-no', 'Z-' + String(z.nCash || 0) + String(z.nCard || 0)); await pg.fill('#kz-cash', String(Math.round(Number(z.expCash) || 0))); await pg.fill('#kz-card', String(Math.round(Number(z.expCard) || 0))); return true; };
(async () => {
  const ver = Number(q('select app.kassa_version()'));
  if (!(ver >= 61)) { console.log(`O‘TKAZIB YUBORILDI: server relizi ${ver} < 61 (kassir hisobotlari — reliz 61)`); console.log(`JAMI (${UI}): 0/0`); process.exit(0); }
  const b = await E.launch();
  const today = q('select app.fin_today()'), month = today.slice(0, 7), yday = q(`select (app.fin_today() - 1)::text`);
  // tayyorgarlik (e2e-kassa18 dagi kabi): kassa bugun ishga tushgan, kun boshi 1 000 000; kassir — kirim 180 000 (fiskal chek bilan) va
  //   chiqim 45 000 (MM tasdig'i, pulni kassir beradi). Bu amallarning ekran oqimi — e2e-kassa.cjs (k1).
  asUser(ids.R_DIR, `select public.fin_org_set('{"nameUz":"«SINOV MAKTAB» MChJ","t1":1000000,"l1":200000,"orgCashMax":1000000000,"kassaGoLive":"${today}"}'::jsonb)::text`);
  asUser(ids.R_DIR, `select public.kassa_opening_set('{"amount":1000000,"startDay":"${today}"}'::jsonb)::text`);
  q(`insert into public.fin_counterparties (id, kind, name, stir, active) values ('cp_ekh', 'supplier', 'Sinov Taminot KH MChJ', '', true) on conflict (id) do nothing`);
  const r1 = JSON.parse(asUser(ids.R_KAS, `select public.kassa_receipt('{"op":"in_other","amount":180000,"partyType":"other","partyName":"Sinov Mehmon KH","articleId":"IN-06","basis":"Tilxat KH","note":"Sinov","fiscalNo":"FS-EKH-0001","clientRef":"ekh-r1-0001"}'::jsonb)::text`));
  const c1 = JSON.parse(asUser(ids.R_KAS, `select public.kassa_payout_request('{"op":"out_expense","amount":45000,"partyType":"counterparty","partyId":"cp_ekh","basis":"Hisob-faktura № KH","clientRef":"ekh-c1-0001","lines":[{"articleId":"EX-32","amount":45000}]}'::jsonb)::text`));
  asUser(ids.R_MOL, `select public.kassa_doc_approve('${c1.id}')::text`); asUser(ids.R_KAS, `select public.kassa_doc_pay('${c1.id}')::text`);
  ok(`tayyorlov: server relizi ${ver}; kirim K-1 180 000 va chiqim Ch-1 45 000 o‘tkazildi`, !!r1.id
    && q(`select string_agg(form || ':' || no || ':' || status || ':' || amount::bigint, ',' order by form) from public.cash_docs where form in ('KO1', 'KO2')`) === 'KO1:1:posted:180000,KO2:1:posted:45000',
    q(`select string_agg(form || ':' || status, ',') from public.cash_docs`));

  async function login(uid) {
    const email = q(`select email from public.users where id='${uid}'`);
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v, ui]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', ui); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, email, { displayName: 'SINOV' })), UI]);
    const pg = await ctx.newPage(); const dialogs = [];
    pg.on('pageerror', e => allErrs.push(String(e.stack || e.message).split('\n').slice(0, 3).join(' <- ').slice(0, 400)));
    pg.on('dialog', d => { dialogs.push(d.message()); d.accept().catch(() => {}); });   // «Kun yopilsinmi?» — ha
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 });
    await pg.waitForTimeout(700);
    const tab = async k => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 20000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); };
    const kassaReady = async () => { await tab('kassa'); await pg.waitForSelector('#ks-body', { timeout: 15000 }); await pg.waitForFunction(() => !document.querySelector('#ks-body .loading'), null, { timeout: 15000 }); await pg.waitForTimeout(300); };
    const modalGone = async () => pg.waitForFunction(() => !document.querySelector('#modal-bg').classList.contains('show'), null, { timeout: 15000 });
    const modalTxt = async () => pg.$eval('#modal', e => e.innerText.replace(/\s+/g, ' ')).catch(() => '');
    const txt = async sel => pg.$eval(sel, e => e.innerText.replace(/\s+/g, ' ')).catch(() => '');
    // chop etish (printHTML — har safar yangi yashirin iframe): bosilgandan keyin paydo bo'lgan oxirgi iframe matni
    const printOf = async sel => { const n0 = await pg.evaluate(() => document.querySelectorAll('iframe').length); await pg.click(sel);
      await pg.waitForFunction(n => document.querySelectorAll('iframe').length > n, n0, { timeout: 15000 }); await pg.waitForTimeout(700);
      return pg.evaluate(() => { const f = [...document.querySelectorAll('iframe')].pop(); try { return f.contentDocument.body.innerText.replace(/\s+/g, ' '); } catch (e) { return ''; } }); };
    // Excel: XLSX.writeFile ushlanadi — fayl nomi, varaqlar, 1-varaq qatorlari (yuklab olinmaydi)
    const xlCatch = async () => pg.evaluate(() => { window.__xl = []; const X = window.XLSX;
      X.writeFile = (wb, name) => { window.__xl.push({ name, sheets: wb.SheetNames.slice(), rows: X.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { header: 1, defval: '' }) }); }; });
    const xlGot = async () => { await pg.waitForFunction(() => (window.__xl || []).length > 0, null, { timeout: 15000 }).catch(() => {}); return pg.evaluate(() => (window.__xl || []).pop() || null); };
    return { ctx, pg, dialogs, tab, kassaReady, modalGone, modalTxt, txt, printOf, xlCatch, xlGot };
  }
  const prints = () => q(`select coalesce(string_agg(mode || '/' || ("byUid" = '${ids.R_KAS}'), ',' order by at), '-') from public.cash_prints where kind = 'book'`);

  // ---------------- 1) Kassir: kunni yopish → «hisobotlar tayyor» oynasi
  {
    const k = await login(ids.R_KAS); await k.kassaReady();
    ok('kassir: «📄 Kunlik hisobot» va «📅 Oylik hisobot» tugmalari bor', !!(await k.pg.$('#ks-dayrep')) && !!(await k.pg.$('#ks-monrep')));
    await k.pg.click('#ks-close'); await k.pg.waitForSelector('#kc-counted');
    await k.pg.fill('#kc-counted', '1 135 000'); await zFill(k.pg);
    await k.pg.click('#kc-save');
    await k.pg.waitForSelector('#kcd-close', { timeout: 20000 });
    const mt = await k.modalTxt();
    ok('kun yopildi va darhol «✅ Kun yopildi — hisobotlar tayyor (DD.MM.YYYY)» oynasi: kun yakuni (farq yo‘q), KO-4 / RP-02 / Excel tugmalari, INV-16 yo‘q, Direktorga Telegram qatori',
      q(`select status || ':' || trim_scale(closing) || ':' || trim_scale(diff) from public.cash_days where desk = 'main' and day = '${today}'`) === 'closed:1135000:0'
        && mt.includes(`✅ Kun yopildi — hisobotlar tayyor (${dmy(today)})`) && mt.includes('Kun boshi 1 000 000 so‘m · kirim 180 000 so‘m · chiqim 45 000 so‘m · kun oxiri 1 135 000 so‘m · sanalgan 1 135 000 so‘m · farq yo‘q')
        && !!(await k.pg.$('#kcd-ko4')) && !!(await k.pg.$('#kcd-rp02')) && !!(await k.pg.$('#kcd-xlsx')) && !(await k.pg.$('#kcd-inv'))
        && mt.includes('📨 Direktorga kun yakuni (kirim, chiqim, qoldiq, farq, kassir) Telegram orqali avtomatik yuboriladi')
        && !k.dialogs.some(m => /chop etilsinmi/.test(m)), [mt.slice(0, 700), k.dialogs]);
    await k.pg.screenshot({ path: `${OUT}/kh-closedone-${UI}-1440.png`, fullPage: true });
    const rp = await k.printOf('#kcd-rp02');
    ok('«🖨 Kunlik hisobot (RP-02)» — lotinda (kirill yo‘q), qoralamasiz: «kun yopilgan», sanalgan summa, farq, kirim / chiqim / qoldiq',
      !CYR.test(rp) && /KASSIRNING KUNLIK HISOBOTI/.test(rp) && !/QORALAMA/.test(rp) && /kun yopilgan/.test(rp) && /Sanab chiqilgan naqd pul 1 135 000=00/.test(rp) && /Farq yo‘q/.test(rp)
        && /Kirim \(1 ta order\) 180 000=00/.test(rp) && /Chiqim \(1 ta order\) 45 000=00/.test(rp) && /Kun oxiriga qoldiq 1 135 000=00/.test(rp), rp.slice(0, 700));
    await k.xlCatch(); await k.pg.click('#kcd-xlsx'); const xd = await k.xlGot();
    ok('«⬇ Excel (kun)» — kassirga ismsiz fayl (FD-28): nom «-ismsiz», varaqlar, izoh qatori, to‘lovchi ismi yo‘q, lotin',
      !!xd && xd.name === `Kassa-kuni_main_${today}-ismsiz.xlsx` && JSON.stringify(xd.sheets) === JSON.stringify([`Kun ${dmy(today)}`, 'Statiyalar'])
        && /^Ismsiz nusxa \(FD-28\)/.test(String((xd.rows[3] || [])[0])) && !JSON.stringify(xd.rows).includes('Sinov Mehmon KH') && !CYR.test(JSON.stringify(xd.rows)), xd && { name: xd.name, sheets: xd.sheets, r: xd.rows.slice(0, 6) });
    const bk = await k.printOf('#kcd-ko4');
    ok('«🖨 Kassa kitobi varag‘i (KO-4)» — oynadan, asl nusxa (chop etish jurnalida — kassir), lotinda', /KASSA DAFTARI VARAG‘I/.test(bk) && /KASSIR HISOBOTI/.test(bk) && !CYR.test(bk) && prints() === 'original/true', [bk.slice(0, 300), prints()]);
    await k.pg.click('#kcd-close'); await k.modalGone();
    ok('«Yopish» — oyna yopildi, sahifada kun «Yopilgan»', /Yopilgan/.test(await k.txt('#ks-body')) && !(await k.pg.$('#kcd-close')));

    // ---------------- 2) «📄 Kunlik hisobot» — istalgan kun
    await k.pg.click('#ks-dayrep'); await k.pg.waitForSelector('#kdr-sum', { timeout: 15000 });
    ok('«📄 Kunlik hisobot»: sukut — oxirgi kun (bugun, yopilgan), kun yakuni, tugmalar yoqilgan',
      (await k.pg.$eval('#kdr-day', e => e.value)) === today && /Yopilgan Kun boshi 1 000 000 so‘m · kirim 180 000 so‘m \(1 ta\) · chiqim 45 000 so‘m \(1 ta\) · kun oxiri 1 135 000 so‘m · sanalgan 1 135 000 so‘m · farq yo‘q/.test(await k.txt('#kdr-sum'))
        && !(await k.pg.$eval('#kdr-print', e => e.disabled)) && !(await k.pg.$eval('#kdr-ko4', e => e.disabled)), await k.txt('#kdr-sum'));
    await k.pg.click('#kdr-prev'); await k.pg.waitForSelector('#kdr-none', { timeout: 15000 });
    ok('oldingi kun (kassa ishlamagan): «kassa kuni yo‘q» xabari, tugmalar o‘chiq',
      (await k.pg.$eval('#kdr-day', e => e.value)) === yday && (await k.txt('#kdr-none')).includes(`${dmy(yday)} — kassa kuni yo‘q`) && (await k.pg.$eval('#kdr-print', e => e.disabled)), await k.txt('#kdr-body'));
    await k.pg.click('#kdr-next'); await k.pg.waitForSelector('#kdr-sum', { timeout: 15000 });
    const rp2 = await k.printOf('#kdr-print');
    ok('«›» — bugunga qaytdi; «🖨 Kunlik hisobot» — RP-02 lotinda, yakuniy', (await k.pg.$eval('#kdr-day', e => e.value)) === today && /KASSIRNING KUNLIK HISOBOTI/.test(rp2) && !CYR.test(rp2) && !/QORALAMA/.test(rp2), rp2.slice(0, 300));
    await k.pg.click('#m-cancel'); await k.modalGone();

    // ---------------- 3) «📅 Oylik hisobot» (RP-23)
    await k.pg.click('#ks-monrep'); await k.pg.waitForSelector('#kmr-month', { timeout: 15000 });
    const m0 = await k.pg.$eval('#kmr-month', e => e.value);
    ok('«📅 Oylik hisobot»: sukut oyi — oyning 1–5 kunlari o‘tgan oy, keyin joriy oy', m0 === monthDefault(today), [m0, today]);
    if (m0 !== month) { await k.pg.selectOption('#kmr-month', month); }
    await k.pg.waitForFunction(() => /Oy boshi/.test((document.querySelector('#kmr-sum') || {}).textContent || '') && !document.querySelector('#kmr-body .loading'), null, { timeout: 15000 }).catch(() => {});
    await k.pg.waitForFunction(m => !!document.querySelector(`#kmr-tbl [data-mrday^="${m}"]`), month, { timeout: 15000 }).catch(() => {});
    const ms = await k.txt('#kmr-sum');
    ok('joriy oy: oy boshi + kirim − chiqim = oy oxiri, kassa kunlari, «oraliq hisobot»; kunlar jadvalida bugungi kun; ogohlantirish — tekshirilmagan kun',
      ms.includes('Oy boshi 1 000 000 so‘m · kirim 180 000 so‘m (1 ta) · chiqim 45 000 so‘m (1 ta) · oy oxiri 1 135 000 so‘m') && ms.includes('Kassa kunlari: 1 ta (tekshirilgan 0, yopilgan 1, ochiq 0)')
        && ms.includes('oraliq hisobot') && !!(await k.pg.$(`#kmr-tbl [data-mrday="${today}"]`)) && (await k.txt('[data-mrw="unverified"]')).includes(`Tekshirilmagan kunlar: ${dmy(today)}`), [ms, await k.txt('#kmr-warn')]);
    const mr = await k.printOf('#kmr-print');
    ok('«🖨 Chop etish» — RP-23 lotinda (kirill yo‘q): sarlavha, «QORALAMA», oy yakuni, kunlar, ogohlantirish, imzolar',
      !CYR.test(mr) && /KASSIRNING OYLIK HISOBOTI \(RP-23\)/.test(mr) && /QORALAMA/.test(mr) && /Oy boshiga qoldiq 1 000 000=00/.test(mr) && /Kirim \(1 ta order\) 180 000=00/.test(mr)
        && /Chiqim \(1 ta order\) 45 000=00/.test(mr) && /Oy oxiriga qoldiq 1 135 000=00/.test(mr) && mr.includes(`${dmy(today)} yopilgan 1 000 000=00 180 000=00 45 000=00 1 135 000=00`)
        && /Tekshirilmagan kunlar:/.test(mr) && /Tekshirdi: bosh buxgalter/.test(mr), mr.slice(0, 900));
    await k.xlCatch(); await k.pg.click('#kmr-xlsx'); const xm = await k.xlGot();
    ok('oylik Excel — kassirga ismsiz (FD-28): nom «-ismsiz», izoh qatori, kassir ustuni yo‘q', !!xm && xm.name === `Kassa-oylik_main_${month}-ismsiz.xlsx`
      && JSON.stringify(xm.sheets) === JSON.stringify(['RP-23 Oylik hisobot', 'Statiyalar']) && /^Ismsiz nusxa \(FD-28\)/.test(String((xm.rows[3] || [])[0]))
      && !xm.rows.some(r => r[0] === 'Sana' && r.includes('Kassir')), xm && { name: xm.name, r: xm.rows.slice(0, 5) });
    await k.pg.click('#m-cancel'); await k.modalGone();
    await k.pg.setViewportSize({ width: 390, height: 844 }); await k.kassaReady();
    await k.pg.click('#ks-monrep'); await k.pg.waitForSelector('#kmr-month', { timeout: 15000 }); await k.pg.waitForTimeout(800);
    const wide = await k.pg.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    ok('telefon (390 px): oylik hisobot oynasi gorizontal siljimaydi', wide <= 1, wide);
    await k.pg.screenshot({ path: `${OUT}/kh-month-${UI}-390.png`, fullPage: true });
    await k.ctx.close();
  }

  // ---------------- 4) Moliya menejeri (2-ro'yxat) va Direktor
  {
    const m = await login(ids.R_MOL); await m.kassaReady();
    ok('Moliya menejeri: «📄 Kunlik hisobot» va «📅 Oylik hisobot» tugmalari bor', !!(await m.pg.$('#ks-dayrep')) && !!(await m.pg.$('#ks-monrep')));
    await m.pg.click('#ks-monrep'); await m.pg.waitForSelector('#kmr-month', { timeout: 15000 });
    if ((await m.pg.$eval('#kmr-month', e => e.value)) !== month) await m.pg.selectOption('#kmr-month', month);
    await m.pg.waitForFunction(() => !!document.querySelector('#kmr-sum') && !document.querySelector('#kmr-xlsx').disabled, null, { timeout: 15000 }).catch(() => {});
    await m.xlCatch(); await m.pg.click('#kmr-xlsx'); const xm = await m.xlGot();
    ok('Moliya menejeri: oylik Excel ismsiz', !!xm && xm.name === `Kassa-oylik_main_${month}-ismsiz.xlsx`, xm && xm.name);
    await m.ctx.close();
    const d = await login(ids.R_DIR); await d.kassaReady();
    await d.pg.click('#ks-monrep'); await d.pg.waitForSelector('#kmr-month', { timeout: 15000 });
    if ((await d.pg.$eval('#kmr-month', e => e.value)) !== month) await d.pg.selectOption('#kmr-month', month);
    await d.pg.waitForFunction(() => !!document.querySelector('#kmr-sum') && !document.querySelector('#kmr-xlsx').disabled, null, { timeout: 15000 }).catch(() => {});
    await d.xlCatch(); await d.pg.click('#kmr-xlsx'); const xd = await d.xlGot();
    const hdr = xd ? (xd.rows.find(r => r[0] === 'Sana') || []) : [];
    ok('Direktor: oylik Excel ismli — «-ismsiz»siz, izoh qatorisiz, «Kassir» / «Yopdi» / «Tekshirdi» ustunlari', !!xd && xd.name === `Kassa-oylik_main_${month}.xlsx`
      && !String((xd.rows[3] || [])[0] || '').startsWith('Ismsiz') && hdr.slice(-3).join('|') === 'Kassir|Yopdi|Tekshirdi', xd && { name: xd.name, hdr });
    await d.ctx.close();
  }

  ok('sahifa xatosi yo‘q', allErrs.length === 0, allErrs.slice(0, 3));
  console.log(`JAMI (${UI}): ${res.filter(r => r.ok).length}/${res.length}`);
  await b.close();
  process.exit(res.every(r => r.ok) ? 0 : 1);
})().catch(e => { console.error('XATO', e); process.exit(2); });
