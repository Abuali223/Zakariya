// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): Direktor tekshiruvi (2026-11-30) tuzatishlari
//   va to'lov muddati qoidasi (egasi: «Tölov har oyni 10-sanasigaça bölişi kerak» — dekabr fakturasi 10-dekabrgacha, 11-dekabrdan qarz).
//   Brauzer soati ataylab shu oyning 5- va 20-sanasiga qo'yiladi (natija ishga tushirilgan kunga bog'liq emas; seans 40 kunlik).
//   1) 20-sana (muddat o'tgan): «Moliya» — qarzdorlar = shu oy to'lanmaganlar (bazadagi qoida bilan bir xil son), KPI nomlari
//      («Qarzdorlar (muddati o‘tgan)», «Yig‘im foizi (summa bo‘yicha)»); «O'quvchilar» — «Qarz» belgisi; bosh sahifa «Qarzdorlik» kartasi.
//   2) 5-sana (muddat kelmagan): qarzdorlar 0, «Kutilmoqda — muddat 10.MM gacha»; «O'quvchilar» — «To‘lanmagan · muddat 10.MM»,
//      «Faqat qarzdorlar» filtri bo'sh, «To‘lanmaganlar» filtri — o'sha o'quvchi; bosh sahifa — «Muddati kelmagan (10.MM gacha)».
//   3) Direktor tekshiruvi A/B/C: avtobus (yoqish / kalit — 23502 yo'q), «➕ Lavozim» katakchalari, joriy chorak, Xarakteristika (tur
//      almashganda sinf saqlanadi), «Foydalanuvchilar» kartasi (satrlar yig'indisi = jami), jadval amallari ustuni (yopishqoq), qisqa
//      rol nomlari, Sinflar «Til» ustuni, sarlavhada ism, davomat «saqlanmagan» belgisi, yangilik sanasi formati, ma'lumotnoma oynasi
//      (telefon — gorizontal siljish yo'q). 4) Sahifa xatolari yo'q.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-kassa30.cjs
const E = require('../lib/common.cjs'); const fs = require('fs');
const OUT = E.OUT;
const { session, ids } = E;
const UI = 'v2';
const q = E.q;
const res = []; const ok = (n, c, x) => { res.push({ n, ok: !!c }); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
fs.mkdirSync(OUT, { recursive: true });
const allErrs = [];
const nb = s => String(s || '').replace(/\s+/g, ' ').trim();
const P = q(`select to_char(now() at time zone 'Asia/Tashkent', 'YYYY-MM')`);          // urug'dagi «joriy oy» (gen-seed.cjs)
const MM = P.slice(5, 7), DUE = `10.${MM}`;
const qKey = m => (m === 9 || m === 10) ? 'q1' : (m >= 11 ? 'q2' : (m <= 3 ? 'q3' : 'q4'));
(async () => {
  const b = await E.launch();
  // tayyorgarlik: avtobus yo'nalishi (urug'da yo'q)
  q(`insert into public.bus_routes (id, name, driver_key, active) values ('e30-bus', 'Sinov yo‘nalishi', 'k30old', true) on conflict (id) do update set active = true, driver_key = 'k30old'`);
  // qarz qoidasi bazada (app.kpi_debt_aging bilan bir xil): muddati o'tgan to'lanmagan qoldig'i bor o'quvchilar soni
  const overdueN = at => q(`select count(distinct "studentId") from public.invoices i where coalesce(i.status,'') not in ('canceled','reversed','paid')
      and coalesce(i.amount,0) - coalesce(i."paidAmount",0) > 0 and (i.month < '${at.slice(0, 7)}' or (i.month = '${at.slice(0, 7)}' and ${Number(at.slice(8, 10))} > 10))`);
  const pendSid = q(`select "studentId" from public.invoices where month = '${P}' and status = 'pending' order by "studentId" limit 1`);

  async function login(uid, o) {
    o = o || {};
    const email = q(`select email from public.users where id='${uid}'`);
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: o.vp || { width: 1440, height: 900 } });
    if (o.day) await ctx.clock.setFixedTime(new Date(`${P}-${o.day}T12:00:00+05:00`));
    await ctx.addInitScript(([k, v, ui]) => { try { localStorage.setItem(k, v); localStorage.setItem('iqror_ui', ui); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, email, { displayName: 'SINOV' }, 40 * 86400)), UI]);
    const pg = await ctx.newPage();
    const dialogs = [];
    pg.on('pageerror', e => allErrs.push(String(e.stack || e.message).split('\n').slice(0, 3).join(' <- ').slice(0, 400)));
    pg.on('dialog', d => { dialogs.push(d.message()); d.accept().catch(() => {}); });
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 });
    await pg.waitForTimeout(600);
    const tab = async (k, ready) => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click());
      if (ready) await pg.waitForSelector(ready, { timeout: 30000 }).catch(() => {});
      await pg.waitForFunction(() => { const v = document.getElementById('view'); return v && !v.querySelector('.loading'); }, null, { timeout: 30000 }).catch(() => {}); await pg.waitForTimeout(500); };
    const txt = async sel => nb(await pg.$eval(sel, e => e.innerText).catch(() => ''));
    const toasts = async () => nb(await pg.$$eval('#toasts .toast', a => a.map(x => x.innerText).join(' | ')).catch(() => ''));
    return { ctx, pg, dialogs, tab, txt, toasts };
  }
  // textContent: KPI yorliqlari CSS bilan katta harfda (innerText ularni katta harf bilan qaytaradi)
  const finDebtors = async u => { await u.tab('finance', '.fin-kpis'); const k = nb(await u.pg.$eval('.fin-kpis', e => e.textContent).catch(() => '')); const n = Number((k.match(/Qarzdorlar \(muddati o‘tgan\)\s*(\d+)/) || [])[1]); return { k, n }; };
  const stuChip = async (u, sid) => { await u.tab('students', '#cls-groups table');
    await u.pg.waitForFunction(s => [...document.querySelectorAll('#cls-groups tbody tr')].some(tr => tr.children[1] && tr.children[1].innerText.trim() === s && /Qarz|To‘lanmagan|To‘landi|Qisman/.test(tr.innerText)), sid, { timeout: 20000 }).catch(() => {});
    return u.pg.evaluate(s => { const tr = [...document.querySelectorAll('#cls-groups tbody tr')].find(t => t.children[1] && t.children[1].innerText.trim() === s); const td = tr && tr.querySelector('td[data-label="To‘langan"]'); return td ? td.innerText.replace(/\s+/g, ' ').trim() : null; }, sid); };

  // ---- 1) 20-sana: muddat o'tgan
  const L = await login(ids.R_DIR, { day: '20' });
  const f20 = await finDebtors(L);
  ok(`20-sana: «Moliya» qarzdorlar = shu oy to‘lanmaganlar (${overdueN(P + '-20')}), KPI nomlari aniq`,
    f20.n === Number(overdueN(P + '-20')) && f20.n > 0 && /Yig‘im foizi \(summa bo‘yicha\)/.test(f20.k) && /to‘liq to‘langan: \d+ \/ \d+ faktura/.test(f20.k) && /muddati o‘tgan/.test(f20.k), f20);
  const c20 = await stuChip(L, pendSid);
  ok(`20-sana: «O‘quvchilar» — to‘lanmagan o‘quvchida (${pendSid}) qizil «Qarz» belgisi`, /^Qarz \d/.test(c20 || '') && !/muddat/.test(c20 || ''), c20);
  await L.tab('dashboard', '#dv2-debt .dv2-sub');
  await L.pg.waitForFunction(() => !document.querySelector('#dv2-debt .v2-skel'), null, { timeout: 30000 }).catch(() => {});
  const d20 = await L.txt('#dv2-debt');
  ok('20-sana: bosh sahifa «Qarzdorlik» — «to‘lov har oyning 10-sanasigacha», muddati kelmagan qism yo‘q', /10-sanasigacha/.test(d20) && !/Muddati kelmagan/.test(d20) && /1 oy/.test(d20), d20.slice(0, 400));
  await L.ctx.close();

  // ---- 2) 5-sana: muddat kelmagan
  const Y = await login(ids.R_DIR, { day: '05' });
  const f05 = await finDebtors(Y);
  ok(`5-sana: qarzdorlar 0 (o‘tgan oy to‘langan; shu oy — muddat ${DUE} gacha), «Kutilmoqda — muddat ${DUE} gacha»`,
    f05.n === 0 && Number(overdueN(P + '-05')) === 0 && new RegExp(`Kutilmoqda — muddat ${DUE.replace('.', '\\.')} gacha`).test(f05.k), f05);
  const c05 = await stuChip(Y, pendSid);
  ok(`5-sana: «O‘quvchilar» — «To‘lanmagan · muddat ${DUE}» (qarz emas)`, (c05 || '').includes(`To‘lanmagan · muddat ${DUE}`) && !/^Qarz/.test(c05 || ''), c05);
  await Y.pg.selectOption('#stu-fdebt', 'debt'); await Y.pg.waitForTimeout(500);
  const fdDebt = await Y.txt('#cls-groups');
  await Y.pg.selectOption('#stu-fdebt', 'unpaid'); await Y.pg.waitForTimeout(500);
  const fdUnp = await Y.pg.evaluate(s => [...document.querySelectorAll('#cls-groups tbody tr')].some(t => t.children[1] && t.children[1].innerText.trim() === s), pendSid);
  ok('5-sana: «Faqat qarzdorlar (muddati o‘tgan)» — bo‘sh; «To‘lanmaganlar (muddati kelmaganlar ham)» — o‘sha o‘quvchi bor', /qarzdor topilmadi/.test(fdDebt) && fdUnp, [fdDebt.slice(0, 160), fdUnp]);
  await Y.pg.selectOption('#stu-fdebt', '');
  await Y.tab('dashboard', '#dv2-debt .dv2-sub');
  await Y.pg.waitForFunction(() => !document.querySelector('#dv2-debt .v2-skel'), null, { timeout: 30000 }).catch(() => {});
  const d05 = await Y.txt('#dv2-debt');
  ok(`5-sana: bosh sahifa — «Muddati kelmagan (${DUE} gacha)», muddati o‘tgan jami 0`, d05.includes(`Muddati kelmagan (${DUE} gacha)`) && /muddati o‘tgan jami: 0/.test(d05), d05.slice(0, 400));
  // A3: chorak — brauzer sanasi bo'yicha joriy chorak
  await Y.tab('grades', '#gr-quarter');
  const qv = await Y.pg.$eval('#gr-quarter', e => e.value).catch(() => null);
  ok(`Baholar: «Chorak» joriy chorak bilan ochiladi (${qKey(Number(MM))})`, qv === qKey(Number(MM)), qv);
  await Y.ctx.close();

  // ---- 3) Direktor tekshiruvi tuzatishlari (kompyuter, 1440 px)
  const D = await login(ids.R_DIR);
  const dName = q(`select coalesce(nullif(name,''), '') from public.users where id='${ids.R_DIR}'`);
  const who = await D.txt('#who'), whoT = await D.pg.$eval('#who', e => e.title).catch(() => '');
  ok('sarlavhada e-mail emas, ism (e-mail — sichqoncha ustida)', !!dName && who.startsWith(dName) && !who.includes('@') && whoT.includes('@'), [who, dName]);
  // A6: «Foydalanuvchilar» kartasi
  await D.pg.waitForFunction(() => document.querySelector('#dv2-users .dv2-gbars'), null, { timeout: 30000 }).catch(() => {});
  const uc = await D.pg.evaluate(() => { const c = document.querySelector('#dv2-users'); const tot = Number((c.querySelector('.dv2-chip') || {}).innerText.replace(/\D/g, '')); const rows = [...c.querySelectorAll('.dv2-gbar b')].map(x => Number(x.innerText.replace(/\D/g, '')) || 0); return { tot, rows }; });
  const nUsers = Number(q('select count(*) from public.users'));
  ok(`bosh sahifa «Foydalanuvchilar»: satrlar yig‘indisi = jami (${nUsers})`, uc.tot === nUsers && uc.rows.reduce((a, x) => a + x, 0) === uc.tot && uc.rows.length >= 5, uc);
  // A7: «Foydalanuvchilar» jadvali — amallar ustuni yopishqoq, rollar qisqa
  await D.tab('users', '#usr-card table');
  const ut = await D.pg.evaluate(() => { const w = document.querySelector('#usr-card .tablewrap'); const td = w.querySelector('tbody tr td.td-actions:last-child'); const btn = td && td.querySelector('[data-edu]');
    const wr = w.getBoundingClientRect(), br = btn ? btn.getBoundingClientRect() : null;
    return { sticky: td ? getComputedStyle(td).position : null, inView: !!br && br.left >= wr.left - 1 && br.right <= wr.right + 1, over: w.scrollWidth - w.clientWidth, text: w.innerText }; });
  ok('«Foydalanuvchilar»: amallar ustuni yopishqoq — «Tahrirlash» ko‘rinadi; rol nomlari qisqa (izoh — title)', ut.sticky === 'sticky' && ut.inView && !/superuser|faqat ota-onalar ismi/.test(ut.text), { sticky: ut.sticky, inView: ut.inView, over: ut.over });
  // A2: «➕ Lavozim» katakchalari
  const xb = await D.pg.$('[data-xru]');
  if (xb) { await xb.click(); await D.pg.waitForSelector('#modal-bg.show [data-xr]', { timeout: 10000 }).catch(() => {});
    const cw = await D.pg.$$eval('#modal [data-xr]', a => a.map(x => Math.round(x.getBoundingClientRect().width)));
    ok('«➕ Lavozim»: belgilash katakchalari kichik (≤ 24 px), yozuv yonida', cw.length > 0 && cw.every(w => w > 0 && w <= 24), cw);
    await D.pg.click('#m-cancel').catch(() => {}); await D.pg.waitForTimeout(300); }
  else ok('«➕ Lavozim» tugmasi bor (o‘qituvchi / xodim hisobi)', false, 'data-xru yo‘q');
  // A1: avtobus
  await D.tab('bus', '#bus-body [data-toggle="e30-bus"]');
  await D.pg.click('#bus-body [data-toggle="e30-bus"]'); await D.pg.waitForTimeout(900);
  const t1 = await D.toasts(), act = q(`select active from public.bus_routes where id='e30-bus'`);
  await D.pg.click('#bus-body [data-regen="e30-bus"]'); await D.pg.waitForTimeout(900);
  const t2 = await D.toasts(), key = q(`select driver_key from public.bus_routes where id='e30-bus'`);
  ok('Avtobus: «Vaqtincha o‘chirish» va «🔑 Kalitni yangilash» ishlaydi (23502 yo‘q), bazada yangilandi', act === 'f' && key !== 'k30old' && !/Xatolik|23502/.test(t1 + t2), [act, key, t1, t2]);
  // A4: Xarakteristika — tur almashganda sinf saqlanadi
  await D.tab('profile', '#pf-class');
  const pv = await D.pg.evaluate(() => { const s = document.getElementById('pf-class'); const o = [...s.options].find(x => x.value); if (!o) return null; s.value = o.value; s.dispatchEvent(new Event('change', { bubbles: true })); return o.value; });
  await D.pg.waitForTimeout(500);
  const hasType = !!(await D.pg.$('#pf-type'));
  if (hasType) { await D.pg.selectOption('#pf-type', 'summary'); await D.pg.waitForTimeout(600); }
  const pv2 = await D.pg.$eval('#pf-class', e => e.value).catch(() => null);
  ok('Xarakteristika: «Tur» almashganda tanlangan sinf saqlanadi', !!pv && hasType && pv2 === pv, [pv, pv2, hasType]);
  // Sinflar: «Til» ustuni — yorliq bilan
  await D.tab('classes', '#col-card table');
  const langs = await D.pg.$$eval('#col-card td[data-label="Til"]', a => a.map(x => x.innerText.trim()));
  ok('Sinflar: «Til» ustunida «O‘zbek» / «Rus» (xom «uz / ru» emas)', langs.length > 0 && langs.every(x => x === 'O‘zbek' || x === 'Rus'), langs.slice(0, 6));
  // B3: davomat — saqlanmagan kunda belgi, saqlangach — «saqlangan»
  await D.tab('attendance', '#att-class');
  const ck = await D.pg.evaluate(() => { const s = document.getElementById('att-class'); const o = [...s.options].find(x => x.value); return o ? o.value : null; });
  const today = q(`select to_char(now() at time zone 'Asia/Tashkent', 'YYYY-MM-DD')`);
  let day = null;
  for (let d = Number(today.slice(8, 10)); d >= 1 && !day; d--) { const ds = `${P}-${String(d).padStart(2, '0')}`; const w = new Date(ds + 'T12:00:00Z').getUTCDay(); if (w === 0 || w === 6) continue;
    if (q(`select count(*) from public.attendance where "classKey" = '${ck}' and month = '${P}' and days ? '${ds.slice(8, 10)}'`) === '0') day = ds; }
  if (ck && day) {
    await D.pg.selectOption('#att-class', ck); await D.pg.fill('#att-date', day); await D.pg.$eval('#att-date', e => e.dispatchEvent(new Event('change', { bubbles: true })));
    await D.pg.waitForSelector('#att-saved-st', { timeout: 20000 }).catch(() => {});
    const s0 = await D.pg.$eval('#att-saved-st', e => e.dataset.st).catch(() => null), s0t = await D.txt('#att-saved-st');
    await D.pg.click('#att-save'); await D.pg.waitForTimeout(1500);
    const s1 = await D.pg.$eval('#att-saved-st', e => e.dataset.st).catch(() => null);
    ok(`Davomat: kiritilmagan kunda «hali saqlanmagan» belgisi (${day}), «Saqlash»dan keyin — «saqlangan»`, s0 === 'none' && /saqlanmagan/.test(s0t) && s1 === 'all', [s0, s1, s0t.slice(0, 120)]);
  } else ok('Davomat: sinov kuni topildi', false, [ck, day]);
  // D: yangilik sanasi — faqat kk.oo.yyyy
  await D.tab('news', '#add'); await D.pg.click('#add'); await D.pg.waitForSelector('#m-form input[name="date"]', { timeout: 10000 });
  await D.pg.fill('#m-form input[name="date"]', 'Maktab yangi binosi ochildi');
  const bad = await D.pg.$eval('#m-form input[name="date"]', e => e.validity.patternMismatch);
  await D.pg.fill('#m-form input[name="date"]', '12.06.2026');
  const good = await D.pg.$eval('#m-form input[name="date"]', e => e.validity.valid);
  const star = await D.pg.$$eval('#m-form .req-star', a => a.length);
  ok('Yangilik: «Sana»ga matn yozib bo‘lmaydi (kk.oo.yyyy), majburiy maydonlarda «*»', bad === true && good === true && star >= 2, [bad, good, star]);
  await D.pg.click('#m-cancel').catch(() => {}); await D.pg.waitForTimeout(300);
  await D.pg.screenshot({ path: `${OUT}/k30-desk.png` }).catch(() => {});
  await D.ctx.close();

  // ---- telefon: ma'lumotnoma oynasi
  const T = await login(ids.R_DIR, { vp: { width: 390, height: 844 } });
  await T.tab('students', '#cls-groups [data-report]');
  await T.pg.$eval('#cls-groups [data-report]', x => x.click());
  await T.pg.waitForSelector('#modal-bg.show #rep-inner', { timeout: 20000 }).catch(() => {});
  await T.pg.waitForTimeout(800);
  const mf = await T.pg.evaluate(() => { const m = document.getElementById('modal'); const bs = [...m.querySelectorAll('.modal-f .btn')];
    return { n: bs.length, maxH: Math.max(0, ...bs.map(x => x.getBoundingClientRect().height)), over: m.scrollWidth - m.clientWidth, page: document.documentElement.scrollWidth - innerWidth }; });
  await T.pg.screenshot({ path: `${OUT}/k30-telefon-malumotnoma.png` }).catch(() => {});
  ok('telefon: ma’lumotnoma oynasi — tugmalar bir qatorli (siqilmaydi), gorizontal siljish yo‘q', mf.n >= 3 && mf.maxH <= 48 && mf.over <= 1 && mf.page <= 1, mf);
  await T.ctx.close();

  ok('sahifa xatolari yo‘q', allErrs.length === 0, allErrs);
  q(`delete from public.bus_routes where id = 'e30-bus'`);
  await b.close();
  const f = res.filter(r => !r.ok).length;
  console.log(`JAMI (v2): ${res.length - f}/${res.length}`);
  process.exit(f ? 1 : 0);
})().catch(e => { console.error('XATO', e && e.stack || e); process.exit(2); });
