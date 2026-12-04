// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): moliya rejasi F3.1 — YAKUNLANGAN SANA va SANALI
//   QAYTARISH sahifada va kassa kunlik hisobotida. To'lov qatorlari server yozuvi kabi (JWT'siz, triggerlar bilan) qo'yiladi: "receivedAt" /
//   "reversedAt" ni faqat baza triggeri yozadi (vaqt — sinov soati app.fin_clock, oxirida o'chiriladi).
//   Urug': kecha 23:59:50 da boshlanib (prepare) bugun 00:00:10 da yakunlangan Click; kecha tushgan va bugun provayder qaytargan Uzum; bugungi
//   kassa (kirim orderi — kun ochiladi).
//   Tekshiradi: Direktor — «To‘lovlar → Hisobot» (kassa asosida): kecha — Uzum +, Click yo'q; bugun — Click (yakunlangan kuni), Uzum qatorida
//   «qaytarilgan 1 ta, −X» va sof summa, «Jami tushgan» — soni faqat tushganlar, «provayder qaytargani ayirilgan» izohi; ikki kunlik oraliq —
//   sof (Uzum +X −X = 0); Buxgalter (payments_acc) — xuddi shu raqamlar, xatosiz; kassir — kunlik hisobot (RP-02) kanallari: Click, Uzum
//   «shu kuni provayder qaytargan» izohi va «Summa — sof» eslatmasi; telefon (390 px) — gorizontal siljish yo'q; sahifa xatolari yo'q.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-f31.cjs
const E = require('../lib/common.cjs'); const fs = require('fs');
const OUT = E.OUT;
const { session, ids } = E;
const UI = 'v2';
const q = E.q;
const asUser = (uid, sql) => q(`begin; select set_config('request.jwt.claims', '{"sub":"${uid}","role":"authenticated"}', true); set local role authenticated; ${sql}; commit;`).split('\n').pop();
const res = []; const ok = (n, c, x) => { res.push({ n, ok: !!c }); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
fs.mkdirSync(OUT, { recursive: true });
const allErrs = [];
const clock = t => q(`insert into app.fin_clock (id, t) values (1, '${t}') on conflict (id) do update set t = excluded.t`);
(async () => {
  const b = await E.launch();
  const today = q(`select to_char((now() at time zone 'Asia/Tashkent')::date, 'YYYY-MM-DD')`);
  const yday = q(`select to_char((now() at time zone 'Asia/Tashkent')::date - 1, 'YYYY-MM-DD')`);
  const ACC = 'u_acc_f31';
  q(`insert into public.users (id, email, name, role, status, verified, "extraRoles") values ('${ACC}', 'buxgalter-f31@e2e.test', 'Sinov Buxgalter', 'accountant', 'active', true, '[]') on conflict (id) do update set role = excluded.role, status = excluded.status, "extraRoles" = '[]'`);
  // stend urug'idagi to'lovlar (bazaviy qiymat): kanal -> { n — tushganlar soni, s — sof summa } (app.fin_receipts; sahifa bilan bir xil ta'rif)
  const base = (f, t) => { const m = { _n: 0, _s: 0 };
    q(`select r.provider || '|' || count(*) filter (where r.amount > 0) || '|' || coalesce(sum(r.amount), 0)::bigint from app.fin_receipts('${f}', '${t}') r group by r.provider`)
      .split('\n').filter(Boolean).forEach(l => { const [pv, n, sm] = l.split('|'); m[pv] = { n: Number(n), s: Number(sm) }; m._n += Number(n); m._s += Number(sm); });
    return m; };
  const B1 = base(yday, yday), B0 = base(today, today), B2 = base(yday, today);
  const pv = (m, k) => m[k] || { n: 0, s: 0 };
  const som = v => (v < 0 ? '-' : '') + String(Math.abs(v)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + ' so‘m';
  // ---- urug' (server yozuvi — triggerlar ishlaydi; vaqt — sinov soati)
  try {
    clock(`${yday} 10:00:00+05`);
    q(`insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values ('f31-uz', 'IQ-0004', 'uzum', 210000, 'created', '{}', true, '${yday} 10:00:00+05')`);
    clock(`${yday} 10:00:05+05`);
    q(`update public.payments set status = 'confirmed' where id = 'f31-uz'`);
    clock(`${yday} 23:59:50+05`);
    q(`insert into public.payments (id, "studentId", provider, amount, status, raw, matched, "createdAt") values ('f31-cl', 'IQ-0005', 'click', 130000, 'prepared', '{}', true, '${yday} 23:59:50+05')`);
    clock(`${today} 00:00:10+05`);
    q(`update public.payments set status = 'applied' where id = 'f31-cl'`);
  } finally { q(`delete from app.fin_clock where id = 1`); }
  q(`update public.payments set status = 'reversed' where id = 'f31-uz'`);   // bugun (haqiqiy soat) — Uzum qaytardi
  const tsOf = (id, c) => q(`select coalesce(to_char("${c}" at time zone 'Asia/Tashkent', 'YYYY-MM-DD HH24:MI:SS'), 'NULL') from public.payments where id = '${id}'`);
  ok('urug‘: Click — yaratilgan kecha 23:59:50, tushgan bugun 00:00:10; Uzum — tushgan kecha, qaytarilgan bugun (trigger yozdi)',
    tsOf('f31-cl', 'createdAt') === `${yday} 23:59:50` && tsOf('f31-cl', 'receivedAt') === `${today} 00:00:10` && tsOf('f31-uz', 'receivedAt') === `${yday} 10:00:05`
    && tsOf('f31-uz', 'reversedAt').startsWith(today) && tsOf('f31-cl', 'reversedAt') === 'NULL',
    [tsOf('f31-cl', 'createdAt'), tsOf('f31-cl', 'receivedAt'), tsOf('f31-uz', 'receivedAt'), tsOf('f31-uz', 'reversedAt')]);
  // kassa: bugundan (kunlik hisobot kanallari uchun) — Direktor sozlamasi va boshlang'ich qoldiq, kassir kirim orderi (kun ochiladi)
  asUser(ids.R_DIR, `select public.fin_org_set('{"nameUz":"«SINOV MAKTAB» МЧЖ","kassaGoLive":"${today}","t1":1000000,"l1":200000,"cashLimit":5000000,"orgCashMax":1000000000}')::text`);
  asUser(ids.R_DIR, `select public.kassa_opening_set('{"amount":1000000,"startDay":"${today}"}')::text`);
  const kr = asUser(ids.R_KAS, `select public.kassa_receipt('{"op":"in_other","amount":50000,"partyType":"other","partyName":"Sinov Shaxs","articleId":"IN-06","basis":"Tilxat","note":"Sinov","fiscalNo":"FD-3101","clientRef":"e2e-f31-0001"}')::text`);
  ok('kassa: bugungi kirim orderi yozildi (kun ochiq)', /"ok": ?true/.test(kr), kr);

  async function login(uid, vp) {
    const email = q(`select email from public.users where id='${uid}'`);
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: vp || { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v, ui]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', ui); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, email, { displayName: 'SINOV' })), UI]);
    const pg = await ctx.newPage(); const reqs = [];
    pg.on('pageerror', e => allErrs.push(String(e.stack || e.message).split('\n').slice(0, 3).join(' <- ').slice(0, 400)));
    pg.on('dialog', d => d.accept().catch(() => {}));
    pg.on('request', r => { const u = r.url(); if (/\/rest\/v1\//.test(u)) reqs.push(r.method() + ' ' + decodeURIComponent(u.replace(/^.*\/rest\/v1\//, ''))); });
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 });
    await pg.waitForTimeout(700);
    const tab = async k => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); };
    const settle = async () => { await pg.waitForFunction(() => document.querySelector('#pm-body') && !document.querySelector('#pm-body .loading'), null, { timeout: 30000 }); await pg.waitForTimeout(900); };
    const payments = async () => { await tab('payments'); await settle(); };
    // sana oralig'i (kassa hisoboti) — filtr maydonlari, «change» hodisasi sahifani qayta yuklaydi
    const range = async (from, to) => {
      await pg.$eval('#pm-from', (e, v) => { e.value = v; e.dispatchEvent(new Event('change', { bubbles: true })); }, from); await settle();
      await pg.$eval('#pm-to', (e, v) => { e.value = v; e.dispatchEvent(new Event('change', { bubbles: true })); }, to); await settle();
    };
    // «Hisobot» kartasi: [{ usul (matn), soni, summa }]
    const report = async () => pg.evaluate(() => {
      const card = [...document.querySelectorAll('#pm-body .card')].find(c => /^Hisobot/.test(((c.querySelector('h3') || {}).textContent || '').trim()));
      if (!card) return null;
      return [...card.querySelectorAll('tbody tr')].map(tr => [...tr.querySelectorAll('td')].map(td => td.textContent.replace(/\s+/g, ' ').trim()));
    });
    const printed = async () => pg.evaluate(() => [...document.querySelectorAll('iframe')].map(f => { try { return f.contentDocument.body.innerText.replace(/\s+/g, ' '); } catch (e) { return ''; } }));
    return { ctx, pg, reqs, tab, payments, range, report, printed };
  }
  const norm = s => String(s || '').replace(/[\u00a0\u202f]/g, ' ');   // bo'linmas bo'shliqlar (toLocaleString) — oddiy bo'shliq
  const row = (rep, re) => (rep || []).find(r => re.test(norm(r[0]))) || null;

  // ---------------- 1) Direktor: «To‘lovlar → Hisobot» — yakunlangan kun va sanali qaytarish
  {
    const d = await login(ids.R_DIR);
    await d.payments();
    await d.range(yday, yday);
    let rep = await d.report();
    let uz = row(rep, /^Uzum/), cl = row(rep, /^Click/), tot = row(rep, /^Jami tushgan/);
    const clOk = (r, m) => m.n ? (r && r[1] === `${m.n} ta` && norm(r[2]) === som(m.s)) : !r;   // urug'da yo'q kanal — qator ham yo'q
    ok('Direktor, kecha: Uzum +210 000 (tushgan kuni; keyin qaytarilgani kechagi hisobotni o‘zgartirmaydi), Click — urug‘dagicha (kecha faqat boshlangan)',
      uz && norm(uz[0]) === 'Uzum' && uz[1] === `${pv(B1, 'uzum').n + 1} ta` && norm(uz[2]) === som(pv(B1, 'uzum').s + 210000) && clOk(cl, pv(B1, 'click'))
      && tot && tot[1] === `${B1._n + 1} ta` && norm(tot[2]) === som(B1._s + 210000), { rep, B1 });
    await d.range(today, today);
    rep = await d.report();
    uz = row(rep, /^Uzum/); cl = row(rep, /^Click/); tot = row(rep, /^Jami tushgan/);
    ok('Direktor, bugun: Click +130 000 — yakunlangan kuni (00:00:10)', cl && norm(cl[0]) === 'Click' && cl[1] === `${pv(B0, 'click').n + 1} ta` && norm(cl[2]) === som(pv(B0, 'click').s + 130000), { rep, B0 });
    ok('Direktor, bugun: Uzum qatori — «qaytarilgan 1 ta, −210 000», soni urug‘dagicha, summa −210 000 ga kam',
      uz && /^Uzum · qaytarilgan 1 ta, −210 000 so‘m$/.test(norm(uz[0])) && uz[1] === `${pv(B0, 'uzum').n} ta` && norm(uz[2]) === som(pv(B0, 'uzum').s - 210000), uz);
    ok('Direktor, bugun: «Jami tushgan» — soni faqat tushganlar (+1), sof (+130 000 − 210 000), «provayder qaytargani ayirilgan: −210 000»',
      tot && /provayder qaytargani ayirilgan: −210 000 so‘m/.test(norm(tot[0])) && tot[1] === `${B0._n + 1} ta` && norm(tot[2]) === som(B0._s - 80000), tot);
    const tip = await d.pg.$eval('#pm-body .pm-rev', e => e.getAttribute('title')).catch(() => '');
    ok('Direktor: qaytarish izohi ustida tushuntirish (qaytarilgan kunida ayiriladi, tushgan kunining hisoboti o‘zgarmaydi)', /qaytarilgan kunida ayiriladi/.test(tip) && /o‘zgarmaydi/.test(tip), tip);
    await d.range(yday, today);
    rep = await d.report();
    uz = row(rep, /^Uzum/); tot = row(rep, /^Jami tushgan/);
    ok('Direktor, ikki kun: Uzum — +210 000 − 210 000 (soni +1, sof urug‘dagicha), izoh bilan; jami — +130 000, soni +2',
      uz && /^Uzum · qaytarilgan 1 ta, −210 000 so‘m$/.test(norm(uz[0])) && uz[1] === `${pv(B2, 'uzum').n + 1} ta` && norm(uz[2]) === som(pv(B2, 'uzum').s)
      && tot && tot[1] === `${B2._n + 2} ta` && norm(tot[2]) === som(B2._s + 130000), { rep, B2 });
    ok('tarmoq: to‘lovlar yakunlangan va qaytarilgan payt bo‘yicha ham so‘raladi', d.reqs.some(r => /^GET payments\?.*receivedAt=gte\./.test(r)) && d.reqs.some(r => /^GET payments\?.*reversedAt=gte\./.test(r)),
      d.reqs.filter(r => /^GET payments\?/.test(r)).slice(-4));
    await d.range(today, today);
    await d.pg.screenshot({ path: `${OUT}/f31-pay-dir-${UI}-1440.png` });
    await d.ctx.close();
  }
  // ---------------- 2) Buxgalter (payments_acc): xuddi shu raqamlar, xatosiz
  {
    const a = await login(ACC);
    await a.payments();
    await a.range(today, today);
    const v = await a.pg.$eval('#pm-body', e => e.innerText);
    const rep = await a.report();
    const uz = row(rep, /^Uzum/), cl = row(rep, /^Click/), tot = row(rep, /^Jami tushgan/);
    ok('Buxgalter, bugun: kassa hisoboti xatosiz, Direktornikidek (Click +130 000; Uzum −210 000 izohi bilan; jami +1 ta, sof −80 000)',
      !/To‘lov yozuvlari o‘qilmadi/.test(v) && cl && norm(cl[2]) === som(pv(B0, 'click').s + 130000) && uz && /qaytarilgan 1 ta, −210 000/.test(norm(uz[0]))
      && tot && tot[1] === `${B0._n + 1} ta` && norm(tot[2]) === som(B0._s - 80000), rep);
    ok('tarmoq: buxgalter payments_acc dan (yakunlangan / qaytarilgan payt bilan), xom payments so‘rovi yo‘q',
      a.reqs.some(r => /^GET payments_acc\?.*reversedAt=gte\./.test(r)) && !a.reqs.some(r => /^GET payments\?/.test(r)), a.reqs.filter(r => /payments/.test(r)).slice(-4));
    await a.ctx.close();
  }
  // ---------------- 3) Kassir: kunlik hisobot (RP-02) — kanallar
  {
    const k = await login(ids.R_KAS);
    await k.tab('kassa'); await k.pg.waitForSelector('#ks-body', { timeout: 15000 }); await k.pg.waitForFunction(() => !document.querySelector('#ks-body .loading'), null, { timeout: 15000 });
    await k.pg.waitForSelector(`[data-report="${today}"]`, { timeout: 15000 });
    const before = (await k.printed()).length;
    await k.pg.click(`[data-report="${today}"]`); await k.pg.waitForTimeout(1500);
    const rp = (await k.printed()).slice(before).find(t => /KASSIRNING KUNLIK HISOBOTI/.test(t)) || '';
    const mf = v => v === 0 ? '–' : (v < 0 ? '-' : '') + String(Math.abs(v)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + '=00';   // fin-words fmtMoney (butun so'm)
    const c0 = pv(B0, 'click'), u0 = pv(B0, 'uzum');
    ok('kunlik hisobot: Click +1 ta, +130 000 (yakunlangan kuni)', /Tushumlar kanallar bo‘yicha/.test(rp) && rp.includes(`Click ${c0.n + 1} ${mf(c0.s + 130000)}`), [B0, rp.slice(-1200)]);
    ok('kunlik hisobot: Uzum — «shu kuni provayder qaytargan: 1 ta, −210 000=00», soni urug‘dagicha, sof −210 000 ga kam; jami: +1 ta, sof −80 000 ga o‘zgargan',
      rp.includes(`Uzum (shu kuni provayder qaytargan: 1 ta, −210 000=00) ${u0.n} ${mf(u0.s - 210000)}`) && rp.includes(`Jami ${B0._n + 1} ${mf(B0._s - 80000)}`), [B0, rp.slice(-1200)]);
    ok('kunlik hisobot: «Summa — sof» eslatmasi', /Summa — sof: shu kuni tushgan pul minus shu kuni provayder qaytargani/.test(rp), rp.slice(-900));
    await k.ctx.close();
  }
  // ---------------- 4) telefon (390 px): hisobot kartasi gorizontal siljimaydi
  {
    const m = await login(ids.R_DIR, { width: 390, height: 844 });
    await m.payments();
    await m.range(today, today);
    const ov = await m.pg.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    const rep = await m.report();
    ok('telefon (390 px): hisobot ko‘rinadi (Uzum qaytarish izohi bilan), gorizontal siljish yo‘q', ov <= 1 && !!row(rep, /^Uzum · qaytarilgan/), { ov, rep });
    await m.pg.evaluate(() => { const c = [...document.querySelectorAll('#pm-body .card')].find(x => /^Hisobot/.test(((x.querySelector('h3') || {}).textContent || '').trim())); if (c) c.scrollIntoView(); });
    await m.pg.waitForTimeout(300);
    await m.pg.screenshot({ path: `${OUT}/f31-pay-dir-${UI}-390.png`, fullPage: false });
    await m.ctx.close();
  }
  ok('sahifa xatolari yo‘q (pageerror)', allErrs.length === 0, allErrs.slice(0, 5));
  await b.close();
  const pass = res.filter(r => r.ok).length;
  console.log(`\nJAMI: ${pass}/${res.length} o'tdi${pass === res.length ? ' — HAMMASI O‘TDI' : ''}`);
  process.exit(pass === res.length ? 0 : 1);
})().catch(e => { try { q(`delete from app.fin_clock where id = 1`); } catch (_) {} console.error('XATO', e); process.exit(1); });
