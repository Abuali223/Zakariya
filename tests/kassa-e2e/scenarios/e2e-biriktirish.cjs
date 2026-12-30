// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): biriktirilmagan to'lovlar SABABI va «Biriktirish»
//   oynasidagi telefon takliflari (egasi 2026-12-03: «Nega to'lovlar birikmayabdi?»). To'lov serveri (payments/index.cjs) har to'lovga raw.via
//   (+ raw.why, raw.cands) yozadi — bu yerda shunday qatorlar urug' sifatida qo'yiladi (server biriktirish mantiqi — payments/attr.test.cjs).
//   Tekshiradi: Direktor — «Sabab» ustuni (har sabab matni, batafsil izoh, eski qator «—», faktura bo'yicha to'lov); Moliya menejeri —
//   oynada sabab qatori, kartadagi telefon bo'yicha taklif (📞) va bir bosishda biriktirish (assign_payment: bazada applied + o'quvchi),
//   to'lov tarixi bo'yicha taklif (🕘), telefon hozir hech qayerda yo'q — izoh (📵; sabab o'zi shu bo'lsa — «Sabab» qatori, izoh
//   takrorlanmaydi), to'lovchi qatorida ortiqcha «·» yo'q, ism taklifi telefon belgisi bilan (takrorlanmaydi), telefon
//   (390 px) — gorizontal siljish yo'q; Buxgalter — ustun va izoh yo'q (telefon / ismga oid matn ko'rsatilmaydi); sahifa xatolari yo'q.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-biriktirish.cjs
const E = require('../lib/common.cjs'); const fs = require('fs');
const OUT = E.OUT;
const { session, ids } = E;
const UI = 'v2';
const q = E.q;
const res = []; const ok = (n, c, x) => { res.push({ n, ok: !!c }); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
fs.mkdirSync(OUT, { recursive: true });
const allErrs = [];
// To'qima telefonlar (+998 00 … — mavjud bo'lmagan kod). IQ-0003 kartasida 998000100003 (urug'), IQ-0010 — 998000100010.
//   PH_GONE — to'lov kelganda kartada bo'lgan (sabab «ism mos emas»), hozir hech qayerda yo'q.
const PH_CARD = '+998 00 010 00 03', PH_HIST = '+998 00 777 00 01', PH_NONE = '+998 00 777 00 99', PH_NAME = '+998 (00) 010-00-10', PH_GONE = '+998 00 777 00 98';
(async () => {
  const b = await E.launch();
  const ACC = 'u_acc_pb';
  q(`insert into public.users (id, email, name, role, status, verified, "extraRoles") values ('${ACC}', 'buxgalter-pb@e2e.test', 'Sinov Buxgalter', 'accountant', 'active', true, '[]') on conflict (id) do update set role = excluded.role, status = excluded.status, "extraRoles" = '[]'`);
  const sq = v => String(v).replace(/'/g, "''"), raw = o => sq(JSON.stringify(o));
  const pay = (id, amount, r, name, phone, extra) => `insert into public.payments (id, "studentId", provider, amount, status, raw, "payerName", "payerPhone", "payerClass", matched, "createdAt")
       values ('${id}', '${(extra && extra.sid) || ''}', 'click', ${amount}, '${(extra && extra.status) || 'unmatched'}', '${raw(r)}'::jsonb, '${sq(name)}', '${sq(phone)}', '', ${extra && extra.matched ? 'true' : 'false'}, now() - interval '${(extra && extra.days) || 0} days') on conflict (id) do nothing;`;
  // Sintetik ma'lumot (triggerlarsiz): har xil sababli biriktirilmagan to'lovlar; shu telefondan avval biriktirilgan to'lov (tarix);
  //   bitta o'quvchiga ajralib turadigan ism (ism taklifi uchun — urug' ismlari faqat raqam bilan farq qiladi).
  q(`set session_replication_role = replica;
     ${pay('pb-a', 410000, { mode: 'freeform', via: 'ambiguous', why: 'noname', cands: 1 }, '', PH_CARD)}
     ${pay('pb-b', 420000, { mode: 'freeform', via: 'ambiguous', why: 'name', cands: 1 }, 'Sinov Otaxon', PH_HIST)}
     ${pay('pb-h', 300000, { mode: 'freeform', via: 'phone', how: 'name', src: 'card' }, 'Sinov Ota 0006', '998007770001', { sid: 'IQ-0006', status: 'applied', matched: true, days: 20 })}
     ${pay('pb-c', 430000, { mode: 'freeform', via: 'notfound', why: 'phone', cands: 0 }, 'Sinov Begona', PH_NONE)}
     ${pay('pb-d', 440000, { mode: 'freeform', via: 'ambiguous', why: 'siblings', cands: 2 }, 'Sinov Oila', '+998 00 010 00 01')}
     ${pay('pb-e', 450000, { src: 'click' }, 'Sinov Eski', '')}
     ${pay('pb-f', 460000, { mode: 'precise' }, 'Sinov Faktura', '')}
     ${pay('pb-g', 470000, { mode: 'freeform', via: 'ambiguous', why: 'other', cands: 1 }, 'Sinovova Malika', PH_NAME)}
     ${pay('pb-i', 480000, { mode: 'freeform', via: 'ambiguous', why: 'name', cands: 1 }, 'Sinov Kimdir', PH_GONE)}
     update public.students set name = 'Sinovova Malika' where id = 'IQ-0010';
     set session_replication_role = origin;`);
  const row = id => q(`select status || '|' || coalesce("studentId",'') || '|' || matched::text from public.payments where id = '${id}'`);

  async function login(uid, vp) {
    const email = q(`select email from public.users where id='${uid}'`);
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: vp || { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v, ui]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', ui); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, email, { displayName: 'SINOV' })), UI]);
    const pg = await ctx.newPage(); const reqs = []; const dialogs = [];
    pg.on('pageerror', e => allErrs.push(String(e.stack || e.message).split('\n').slice(0, 3).join(' <- ').slice(0, 400)));
    pg.on('dialog', d => { dialogs.push(d.message()); d.accept().catch(() => {}); });
    pg.on('request', r => { const u = r.url(); if (/\/rest\/v1\//.test(u)) reqs.push(r.method() + ' ' + decodeURIComponent(u.replace(/^.*\/rest\/v1\//, ''))); });
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 });
    await pg.waitForTimeout(700);
    const tab = async k => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); };
    const payments = async () => { await tab('payments'); await pg.waitForFunction(() => document.querySelector('#pm-body') && !document.querySelector('#pm-body .loading'), null, { timeout: 30000 }); await pg.waitForTimeout(700); };
    // «Biriktirilmagan to'lovlar» jadvali: qator -> { sabab matni, izoh }
    const whyCells = async () => pg.$$eval('#pm-body [data-assign]', bs => bs.map(x => { const tr = x.closest('tr'), td = tr && tr.querySelector('td.pay-why');
      return { id: x.dataset.assign, t: td ? td.textContent.trim() : null, h: td ? (td.getAttribute('title') || '') : null, lbl: td ? td.dataset.label : null }; }));
    const openAssign = async id => { await pg.click(`#pm-body [data-assign="${id}"]`); await pg.waitForSelector('#as-search', { timeout: 15000 });
      await pg.waitForFunction(() => !/aniqlanmoqda/.test((document.querySelector('#as-list') || {}).textContent || ''), null, { timeout: 15000 }); await pg.waitForTimeout(300); };
    const closeModal = async () => { await pg.click('#m-x').catch(() => {}); await pg.waitForTimeout(300); };
    return { ctx, pg, reqs, dialogs, tab, payments, whyCells, openAssign, closeModal };
  }

  // ---------------- 1) Direktor: «Sabab» ustuni
  {
    const d = await login(ids.R_DIR);
    await d.payments();
    // textContent (innerText CSS bilan katta harfga o'tgan bo'lishi mumkin)
    const head = await d.pg.$$eval('#pm-body table thead tr', trs => trs.map(t => [...t.querySelectorAll('th')].map(th => th.textContent.trim()).join('|')).find(x => x.includes('To‘lovchi') && x.includes('Sabab')) || '');
    ok('Direktor: «Biriktirilmagan to‘lovlar» jadvalida «Sana» va «Sabab» ustunlari (Sana · To‘lovchi · Telefon · Sinf · Summa · Sabab)', head === 'Sana|To‘lovchi|Telefon|Sinf|Summa|Sabab|', head);
    const c = Object.fromEntries((await d.whyCells()).map(x => [x.id, x]));
    const want = { 'pb-a': 'Ism yozilmagan', 'pb-b': 'Ism mos emas', 'pb-c': 'Telefon kartalarda yo‘q', 'pb-d': 'Telefon 2 ta o‘quvchida', 'pb-e': '—', 'pb-f': 'Faktura topilmadi', 'pb-g': 'Ism boshqa o‘quvchiga mos', 'pb-i': 'Ism mos emas' };
    const bad = Object.keys(want).filter(k => !c[k] || c[k].t !== want[k]);
    ok('Direktor: har qatorda sabab matni (ism yozilmagan, ism mos emas, telefon kartalarda yo‘q, aka-uka, eski qator «—», faktura, boshqa o‘quvchi)', bad.length === 0, { bad, c });
    ok('Direktor: sabab ustida batafsil izoh (title), eski qatorda izoh yo‘q', /hech bir o‘quvchi kartasida/.test((c['pb-c'] || {}).h || '') && /ism yozmagan/.test((c['pb-a'] || {}).h || '') && (c['pb-e'] || {}).h === '', [c['pb-c'], c['pb-e']]);
    // Tushgan oyi (egasi 2026-12-30): har qatorda sana, tepada oy tugmalari (soni va jami); bosilsa shu oy qoladi, «Hammasi» qaytaradi
    const oy = async () => d.pg.evaluate(() => { const rows = [...document.querySelectorAll('#pm-body tr[data-um]')], vis = rows.filter(t => getComputedStyle(t).display !== 'none');
      return { n: rows.length, vis: vis.length, m: [...new Set(vis.map(t => t.dataset.um))], noDate: rows.filter(t => !/^\d{2}\.\d{2}\.\d{4}$/.test(t.cells[0].textContent.trim())).length,
        chips: [...document.querySelectorAll('#pm-unm-oy [data-unm-m]')].map(x => ({ m: x.dataset.unmM, t: x.textContent.trim(), on: x.getAttribute('aria-pressed') })) }; });
    const o0 = await oy(), last = o0.chips[o0.chips.length - 1] || {};
    ok('Direktor: har qatorda tushgan sana, tepada oy tugmalari (soni va jami bilan)', o0.n >= 8 && o0.noDate === 0 && o0.vis === o0.n && o0.chips.length >= 1 && o0.chips.every(x => / · \d+ ta · [\d\s]+so‘m$/.test(x.t)), o0);
    await d.pg.click(`#pm-unm-oy [data-unm-m="${last.m}"]`); const o1 = await oy();
    ok('Direktor: oy bosilsa — faqat shu oy qatorlari', o1.vis > 0 && o1.m.length === 1 && o1.m[0] === last.m && o1.chips.find(x => x.m === last.m).on === 'true', o1);
    if (o0.chips[0].m === '') { await d.pg.click('#pm-unm-oy [data-unm-m=""]'); const o2 = await oy(); ok('Direktor: «Hammasi» — barcha qatorlar', o2.vis === o2.n, o2); }
    const note = await d.pg.$eval('#pm-unm-note', e => e.innerText).catch(() => '');
    ok('Direktor: jadval ustida «Sabab» izohi (eng ko‘p sabab — telefon kartada yo‘q, keyingi to‘lovlar o‘zi biriktiriladi)', /Sabab/.test(note) && /o‘zi biriktiriladi/.test(note), note);
    await d.pg.$eval('#pm-unm-note', e => e.closest('.card').scrollIntoView()).catch(() => {}); await d.pg.waitForTimeout(300);
    await d.pg.screenshot({ path: `${OUT}/pb-1-direktor-sabab.png`, fullPage: false }).catch(() => {});
    await d.ctx.close();
  }
  // ---------------- 2) Moliya menejeri: oynadagi takliflar va biriktirish
  {
    const m = await login(ids.R_MOL);
    await m.payments();
    // 2a) kartadagi telefon bo'yicha taklif -> biriktirish
    await m.openAssign('pb-a');
    const why = await m.pg.$eval('#as-why', e => e.innerText).catch(() => '');
    ok('oyna: sabab qatori («Sabab: Ism yozilmagan — …»)', /^Sabab: Ism yozilmagan — /.test(why), why);
    const who = await m.pg.$eval('#modal .modal-b .small.muted', e => e.textContent).catch(() => '');
    ok('oyna: to‘lovchi qatorida bo‘sh maydon uchun ortiqcha «·» yo‘q (ism yo‘q — «—», telefon, summa)', /^To‘lovchi: — · \+998 00 010 00 03 · summa 410\s?000/.test(who) && / · tushgan kuni \d{2}\.\d{2}\.\d{4}$/.test(who) && !/·\s*·/.test(who), who);
    const cardRow = await m.pg.$eval('#as-sug [data-sug="IQ-0003"]', e => ({ ph: e.dataset.ph, t: e.innerText.replace(/\s+/g, ' ') })).catch(() => null);
    ok('oyna: kartasida shu telefon bor o‘quvchi taklif qilinadi («📞 kartadagi telefon mos», ism va sinf bilan)', !!cardRow && cardRow.ph === 'card' && /Sinov O‘quvchi 0003/.test(cardRow.t) && /📞 kartadagi telefon mos/.test(cardRow.t), cardRow);
    ok('oyna: telefon bo‘yicha qidiruv student_phones (ilike, ikkala ustun) va to‘lov tarixi (payments, payerPhone ilike) orqali',
      m.reqs.some(r => /^GET student_phones\?.*parentPhone=ilike\./.test(r)) && m.reqs.some(r => /^GET student_phones\?.*parentPhone2=ilike\./.test(r)) && m.reqs.some(r => /^GET payments\?.*payerPhone=ilike\./.test(r) && /matched=eq\.true/.test(r)),
      m.reqs.filter(r => /student_phones|payerPhone/.test(r)).slice(0, 4));
    const before = row('pb-a');
    await m.pg.click('#as-sug [data-sug="IQ-0003"]');
    await m.pg.waitForFunction(() => /To‘lov biriktirildi/.test(document.body.innerText), null, { timeout: 20000 }).catch(() => {});
    await m.pg.waitForTimeout(900);
    const after = row('pb-a');
    ok('biriktirish: tasdiqlash oynasida o‘quvchi va summa, bazada to‘lov applied va IQ-0003 ga yozildi (assign_payment)',
      before === 'unmatched||false' && after === 'applied|IQ-0003|true' && m.dialogs.some(x => /Sinov O‘quvchi 0003 \(IQ-0003\)/.test(x) && /410\s?000/.test(x)), { before, after, dialogs: m.dialogs.slice(-2) });
    ok('biriktirish: ro‘yxat yangilandi — biriktirilgan to‘lov «Biriktirilmagan» jadvalidan chiqdi', !(await m.pg.$('#pm-body [data-assign="pb-a"]')) && !!(await m.pg.$('#pm-body [data-assign="pb-b"]')));
    // 2b) to'lov tarixi bo'yicha taklif
    await m.openAssign('pb-b');
    const hist = await m.pg.$eval('#as-sug [data-sug="IQ-0006"]', e => ({ ph: e.dataset.ph, t: e.innerText.replace(/\s+/g, ' ') })).catch(() => null);
    ok('oyna: shu telefondan avval biriktirilgan to‘lov egasi taklif qilinadi («🕘 avval shu telefondan to‘langan»), 📵 izoh yo‘q',
      !!hist && hist.ph === 'history' && /Sinov O‘quvchi 0006/.test(hist.t) && /🕘 avval shu telefondan to‘langan/.test(hist.t) && !(await m.pg.$('#as-ph-note')), hist);
    await m.closeModal();
    // 2c) telefon hech qayerda yo'q: to'lov kelgandagi sabab ham shu — «Sabab» qatori yetarli, 📵 izoh takrorlanmaydi
    await m.openAssign('pb-c');
    const whyC = await m.pg.$eval('#as-why', e => e.innerText).catch(() => '');
    ok('oyna: sabab «Telefon kartalarda yo‘q» (keyingi to‘lovlar o‘zi biriktirilishi aytilgan), 📵 izoh takrorlanmaydi, telefon taklifi yo‘q',
      /^Sabab: Telefon kartalarda yo‘q — /.test(whyC) && /o‘zi biriktiriladi/.test(whyC) && !(await m.pg.$('#as-ph-note')) && !(await m.pg.$('#as-sug [data-ph]')), whyC);
    await m.closeModal();
    // 2c') to'lov kelganda telefon kartada bo'lgan (sabab — ism mos emas), hozir hech qayerda yo'q -> 📵 izoh (hozirgi holat)
    await m.openAssign('pb-i');
    const note = await m.pg.$eval('#as-ph-note', e => e.innerText).catch(() => '');
    ok('oyna: telefon hozir hech bir kartada va to‘lov tarixida yo‘q — 📵 izoh (keyingi to‘lovlar o‘zi biriktirilishi), telefon taklifi yo‘q',
      /^📵 Bu telefon hech bir o‘quvchi kartasida yo‘q/.test(note) && /o‘zi biriktiriladi/.test(note) && !(await m.pg.$('#as-sug [data-ph]')), note);
    await m.closeModal();
    // 2d) ism taklifi + telefon belgisi (bitta qator, takrorlanmaydi)
    await m.openAssign('pb-g');
    const g = await m.pg.$$eval('#as-sug [data-sug="IQ-0010"]', es => es.map(e => ({ ph: e.dataset.ph || '', t: e.innerText.replace(/\s+/g, ' ') })));
    ok('oyna: ism bo‘yicha taklif («% mos») shu qatorda telefon belgisi bilan, alohida telefon qatori takrorlanmaydi',
      g.length === 1 && g[0].ph === '' && /Sinovova Malika/.test(g[0].t) && /\d+% mos/.test(g[0].t) && /📞 kartadagi telefon mos/.test(g[0].t), g);
    await m.pg.screenshot({ path: `${OUT}/pb-2-oyna-takliflar.png`, fullPage: false }).catch(() => {});
    await m.closeModal();
    await m.ctx.close();
  }
  // ---------------- 3) Moliya menejeri, telefon (390 px)
  {
    const p = await login(ids.R_MOL, { width: 390, height: 844 });
    await p.payments();
    const c = await p.whyCells();
    const sw = await p.pg.evaluate(() => [document.documentElement.scrollWidth, window.innerWidth]);
    ok('telefon (390 px): sabab katakchasi «Sabab» yorlig‘i bilan, gorizontal siljish yo‘q', c.length >= 6 && c.every(x => x.lbl === 'Sabab') && sw[0] <= sw[1] + 1, { n: c.length, sw, lbl: c.map(x => x.lbl) });
    await p.openAssign('pb-i');
    const sw2 = await p.pg.evaluate(() => [document.documentElement.scrollWidth, window.innerWidth]);
    ok('telefon (390 px): «Biriktirish» oynasi 📵 izoh bilan, gorizontal siljish yo‘q', !!(await p.pg.$('#as-ph-note')) && sw2[0] <= sw2[1] + 1, sw2);
    await p.pg.screenshot({ path: `${OUT}/pb-3-telefon.png`, fullPage: false }).catch(() => {});
    await p.ctx.close();
  }
  // ---------------- 4) Buxgalter: ustun va izoh yo'q
  {
    const a = await login(ACC);
    await a.payments();
    const body = await a.pg.$eval('#pm-body', e => e.innerText).catch(() => '');
    ok('buxgalter: biriktirilmagan to‘lovlar kartochkasi bor, «Sabab» ustuni, izohi va katakchasi yo‘q',
      /Biriktirilmagan to‘lovlar/.test(body) && !/Sabab/.test(body) && !(await a.pg.$('#pm-unm-note')) && !(await a.pg.$('#pm-body td.pay-why')), body.slice(0, 500));
    await a.ctx.close();
  }
  ok('sahifa xatosi yo‘q', allErrs.length === 0, allErrs.slice(0, 3));
  console.log(`JAMI (${UI}): ${res.filter(r => r.ok).length}/${res.length}`);
  await b.close();
  process.exit(res.every(r => r.ok) ? 0 : 1);
})().catch(e => { console.error('XATO', e); process.exit(2); });
