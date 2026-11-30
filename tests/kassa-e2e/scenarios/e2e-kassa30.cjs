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
//      (telefon — gorizontal siljish yo'q). B1: sinf tanlanmaganda «Davomat» (maktab bo'yicha holat; sinov kunida sinf «Kiritilmagan» →
//      saqlangach «Kiritilgan ✓»), «Imtihon jadvali» (yaqin 14 kun), «Uy vazifalari» (oxirgi 14 kun bajarilishi; «Baholar» bo'limi
//      2026-11-30 da olib tashlandi — menyuda yo'q); B5 keng oyna (RP-09), B6
//      xabarnomalar (o'chiq tur xira), B11 bosh sahifa (tasdiq soni bir joyda), B12 monitoring → tasdiqlash havolasi.
//   5) F2: vaqtincha 130 sintetik o'quvchi va shu oy fakturalari (triggerlarsiz; oxirida o'chiriladi) — «O'quvchilar» va «To'lovlar»da
//      sahifalash («Ko'proq ko'rsatish» / «Hammasini», qidiruv butun ro'yxat bo'yicha), telefon kartochkasida bo'sh kataklar yo'q.
//   6) Sahifa xatolari yo'q.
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
  // A3: chorak — brauzer sanasi bo'yicha joriy chorak («Baholar» olib tashlangan — chorak tanlovi «Xarakteristika»da)
  const yTabs = await Y.pg.$$eval('#tabs button[data-tab]', a => a.map(x => x.dataset.tab));
  ok('menyuda «Baholar» yo‘q (egasi 2026-11-30: baho qo‘yilmaydi), «Uy vazifalari» bor', !yTabs.includes('grades') && yTabs.includes('homework'), yTabs);
  await Y.tab('profile', '#pf-quarter');
  const qv = await Y.pg.$eval('#pf-quarter', e => e.value).catch(() => null);
  ok(`Xarakteristika: «Chorak» joriy chorak bilan ochiladi (${qKey(Number(MM))})`, qv === qKey(Number(MM)), qv);
  await Y.ctx.close();

  // ---- 3) Direktor tekshiruvi tuzatishlari (kompyuter, 1440 px)
  const D = await login(ids.R_DIR);
  const dName = q(`select coalesce(nullif(name,''), '') from public.users where id='${ids.R_DIR}'`);
  const who = await D.txt('#who'), whoT = await D.pg.$eval('#who', e => e.title).catch(() => '');
  ok('sarlavhada e-mail emas, ism (e-mail — sichqoncha ustida)', !!dName && who.startsWith(dName) && !who.includes('@') && whoT.includes('@'), [who, dName]);
  // B11: tasdiq kutayotgan so'rovlar soni — tepadagi tugma va «Tasdiqlash kutmoqda» kartasida (salomlashuv va «Bugun e’tibor»da takrorlanmaydi)
  await D.pg.waitForFunction(() => { const h = document.getElementById('dv2-hero'), t = document.getElementById('dv2-todo'); return h && t && !h.querySelector('.v2-skel') && !t.querySelector('.v2-skel'); }, null, { timeout: 30000 }).catch(() => {});
  const hero = await D.txt('#dv2-hero'), todo = await D.txt('#dv2-todo');
  ok('bosh sahifa: tasdiq soni salomlashuvda va «Bugun e’tibor» ro‘yxatida takrorlanmaydi', !!hero && !/tasdig‘ingizni kutmoqda/.test(hero) && !/so‘rov tasdiqlashni kutmoqda/.test(todo), [hero.slice(0, 200), todo.slice(0, 200)]);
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
  // C: pul maydoni — maosh ajratgich bilan («4 500 000»), yozilayotganda ham; saqlanmaydi (oyna yopiladi)
  await D.tab('staff', '#col-card [data-edit]');
  await D.pg.$eval('#col-card [data-edit]', x => x.click()); await D.pg.waitForSelector('#m-form input[name="salary"]', { timeout: 10000 }).catch(() => {});
  const sal0 = await D.pg.$eval('#m-form input[name="salary"]', e => e.value).catch(() => null);
  await D.pg.fill('#m-form input[name="salary"]', '1234567');
  const sal1 = await D.pg.$eval('#m-form input[name="salary"]', e => e.value).catch(() => null);
  await D.pg.click('#m-cancel').catch(() => {}); await D.pg.waitForTimeout(300);
  ok('Xodim formasi: «Oylik maosh» xonalar ajratgichi bilan («4 500 000»), yozilayotganda ham («1 234 567»)', /^\d{1,3}( \d{3})+$/.test(sal0 || '') && sal1 === '1 234 567', [sal0, sal1]);
  // B1 + B3: davomat — sinf tanlanmagan: maktab bo'yicha holat; sinov kunida sinf «Kiritilmagan» → «Saqlash»dan keyin «Kiritilgan ✓»
  await D.tab('attendance', '#att-class');
  await D.pg.waitForSelector('#att-ov', { timeout: 20000 }).catch(() => {});
  const ovNow = () => D.pg.evaluate(() => { const g = id => ((document.getElementById(id) || {}).innerText || '').trim(); const rows = [...document.querySelectorAll('#att-ov tbody tr')];
    const num = r => { const c = r.querySelector('td[data-label="Belgilandi"]'); return c ? Number(c.innerText.split('/')[0]) || 0 : 0; };
    return { t: g('att-ov-tot'), h: ((document.querySelector('#att-ov h3') || {}).innerText || ''), n: rows.length, ent: rows.filter(r => r.dataset.ov !== 'none').length,
      marked: rows.reduce((a, r) => a + num(r), 0), miss: g('att-ov-miss'),
      rows: rows.map(r => { const b = r.querySelector('[data-ov-ck]'); return { k: b ? b.dataset.ovCk : '', l: b ? b.innerText.trim() : '', st: r.dataset.ov }; }) }; });
  const ov0 = await ovNow(), m0 = ov0.t.match(/^(\d+) \/ (\d+) sinf kiritdi · (\d+) \/ (\d+) o‘quvchi belgilandi$/);
  ok('Davomat (sinf tanlanmagan): «Maktab bo‘yicha» bugungi holat — jami / kiritdi / belgilangan soni jadval bilan mos',
    !!m0 && /^Maktab bo‘yicha/.test(ov0.h) && ov0.n > 0 && Number(m0[2]) === ov0.n && Number(m0[1]) === ov0.ent && Number(m0[3]) === ov0.marked, { t: ov0.t, h: ov0.h, n: ov0.n, ent: ov0.ent, marked: ov0.marked });
  const ck = await D.pg.evaluate(() => { const s = document.getElementById('att-class'); const o = [...s.options].find(x => x.value); return o ? o.value : null; });
  const today = q(`select to_char(now() at time zone 'Asia/Tashkent', 'YYYY-MM-DD')`);
  let day = null, sidCk = null;
  for (let d = Number(today.slice(8, 10)); d >= 1 && !day; d--) { const ds = `${P}-${String(d).padStart(2, '0')}`; const w = new Date(ds + 'T12:00:00Z').getUTCDay(); if (w === 0 || w === 6) continue;
    if (q(`select count(*) from public.attendance where "classKey" = '${ck}' and month = '${P}' and days ? '${ds.slice(8, 10)}'`) === '0') day = ds; }
  if (ck && day) {
    const dayUz = `${day.slice(8, 10)}.${day.slice(5, 7)}.${day.slice(0, 4)}`;
    const ovDay = async () => { await D.pg.waitForFunction(d => ((document.querySelector('#att-ov h3') || {}).innerText || '').includes(d), dayUz, { timeout: 20000 }).catch(() => {}); return ovNow(); };
    await D.pg.fill('#att-date', day); await D.pg.$eval('#att-date', e => e.dispatchEvent(new Event('change', { bubbles: true })));
    const ovA = await ovDay(), rA = ovA.rows.find(r => r.k === ck) || {};
    await D.pg.selectOption('#att-class', ck);
    await D.pg.waitForSelector('#att-saved-st', { timeout: 20000 }).catch(() => {});
    const s0 = await D.pg.$eval('#att-saved-st', e => e.dataset.st).catch(() => null), s0t = await D.txt('#att-saved-st');
    sidCk = await D.pg.$eval('#att-list .att-row', e => e.dataset.sid).catch(() => null);
    await D.pg.click('#att-save'); await D.pg.waitForTimeout(1500);
    const s1 = await D.pg.$eval('#att-saved-st', e => e.dataset.st).catch(() => null);
    ok(`Davomat: kiritilmagan kunda «hali saqlanmagan» belgisi (${day}), «Saqlash»dan keyin — «saqlangan»`, s0 === 'none' && /saqlanmagan/.test(s0t) && s1 === 'all', [s0, s1, s0t.slice(0, 120)]);
    await D.pg.selectOption('#att-class', '');
    const ovB = await ovDay(), rB = ovB.rows.find(r => r.k === ck) || {};
    ok(`Davomat umumiy ko‘rinishi (${day}): ${ck} saqlashdan oldin «Kiritilmagan» (kiritmagan sinflar ro‘yxatida), keyin «Kiritilgan ✓»; «kiritdi» soni +1`,
      rA.st === 'none' && !!rA.l && ovA.miss.includes(rA.l) && rB.st === 'all' && ovB.ent === ovA.ent + 1 && !ovB.miss.includes(rA.l), { a: [ovA.t, rA, ovA.miss.slice(0, 120)], b: [ovB.t, rB] });
    await D.pg.$eval(`#att-ov [data-ov-ck="${ck}"]`, x => x.click()).catch(() => {});
    await D.pg.waitForSelector('#att-saved-st', { timeout: 20000 }).catch(() => {});
    const back = await D.pg.evaluate(() => { const e = document.getElementById('att-saved-st'); return { v: document.getElementById('att-class').value, st: e ? e.dataset.st : null }; });
    ok('Davomat umumiy ko‘rinishi: sinf nomini bosish — o‘sha sinf ro‘yxati ochiladi (saqlangan)', back.v === ck && back.st === 'all', back);
  } else ok('Davomat: sinov kuni topildi', false, [ck, day]);
  // B1: imtihon jadvali — sinf tanlanmagan: yaqin 14 kun imtihonlari (barcha sinflar)
  if (ck) {
    const exDay = q(`select to_char((now() at time zone 'Asia/Tashkent')::date + 2, 'YYYY-MM-DD')`), exTo = q(`select to_char((now() at time zone 'Asia/Tashkent')::date + 14, 'YYYY-MM-DD')`);
    q(`insert into public.exams (id, "classKey", subject, date, "time", room, note) values ('e30-exam', '${ck}', 'E30 Sinov fani', '${exDay}', '09:00', '204', 'yozma') on conflict (id) do update set "classKey" = excluded."classKey", date = excluded.date`);
    const exN = Number(q(`select count(*) from public.exams where date >= '${today}' and date < '${exTo}'`));
    await D.tab('exams', '#ex-class'); await D.pg.waitForSelector('#ex-ov', { timeout: 20000 }).catch(() => {});
    const ex = await D.pg.evaluate(() => ({ n: ((document.getElementById('ex-ov-n') || {}).innerText || ''), t: ((document.getElementById('ex-ov') || {}).innerText || '') }));
    ok(`Imtihon jadvali (sinf tanlanmagan): yaqin 14 kun imtihonlari (${exN} ta) — fan, vaqt, xona ko‘rinadi`, exN >= 1 && ex.n.startsWith(`${exN} ta`) && ex.t.includes('E30 Sinov fani') && ex.t.includes('09:00 · 204-xona'), ex);
    await D.pg.$eval(`#ex-ov [data-ex-ck="${ck}"]`, x => x.click()).catch(() => {});
    await D.pg.waitForSelector('#ex-list', { timeout: 20000 }).catch(() => {});
    const exc = await D.pg.evaluate(() => ({ v: document.getElementById('ex-class').value, l: ((document.getElementById('ex-list') || {}).innerText || '') }));
    ok('Imtihon jadvali: sinf nomini bosish — o‘sha sinf imtihonlari (qo‘shish / o‘chirish) ochiladi', exc.v === ck && exc.l.includes('E30 Sinov fani'), exc);
    q(`delete from public.exams where id = 'e30-exam'`);
  }
  // B1: uy vazifalari — sinf tanlanmagan: oxirgi 14 kun bajarilishi (sinov vazifasi va belgisi — vaqtincha)
  if (ck && sidCk) {
    const hwDay = q(`select to_char((now() at time zone 'Asia/Tashkent')::date, 'YYYY-MM-DD')`);
    q(`insert into public.homework (id, "classKey", subject, text, "dueDate") values ('e30-hw', '${ck}', 'E30 fan', 'E30 vazifa', '${hwDay}') on conflict (id) do update set "classKey" = excluded."classKey", "dueDate" = excluded."dueDate"`);
    q(`insert into public.homework_marks (id, "homeworkId", "studentId", status) values ('e30-hw__${sidCk}', 'e30-hw', '${sidCk}', 'done') on conflict (id) do update set status = 'done'`);
    await D.tab('homework', '#hw-class'); await D.pg.waitForSelector('#hw-ov', { timeout: 20000 }).catch(() => {});
    const hv = await D.pg.evaluate(k => { const bt = document.querySelector(`#hw-ov [data-ov-ck="${k}"]`), tr = bt && bt.closest('tr'), c = l => { const x = tr && tr.querySelector(`td[data-label="${l}"]`); return x ? x.innerText.trim() : ''; };
      return { st: tr ? tr.dataset.ov : null, hw: c('Vazifalar'), d: c('Bajardi'), p: c('Bajarilish'), tot: ((document.getElementById('hw-ov-tot') || {}).innerText || ''), h: ((document.querySelector('#hw-ov h3') || {}).innerText || '') }; }, ck);
    ok(`Uy vazifalari (sinf tanlanmagan): «Maktab bo‘yicha — oxirgi 14 kun» — ${ck}: 1 vazifa, bajardi 1, 100 %`,
      /^Maktab bo‘yicha — oxirgi 14 kun/.test(hv.h) && (hv.st === 'part' || hv.st === 'all') && hv.hw === '1' && hv.d === '1' && hv.p === '100%' && /vazifa/.test(hv.tot), hv);
    q(`delete from public.homework where id = 'e30-hw'`);
  } else ok('Uy vazifalari: sinov o‘quvchisi topildi', false, [ck, sidCk]);
  // B12: monitoring — qoidalar oddiy yozuvda, tasdiqlash navbatiga havola
  await D.tab('monitoring', '#mon-class');
  const monHint = await D.txt('#mon-hint'), hasAppr = !!(await D.pg.$('#mon-go-appr'));
  if (hasAppr) { await D.pg.click('#mon-go-appr'); await D.pg.waitForTimeout(1500); }
  const apprH = await D.txt('#view .page-head h2');
  ok('Monitoring: qoidalar katta harflarsiz; «✅ Tasdiqlash navbati (100 ball) →» — «Tasdiqlash» bo‘limini ochadi', !!monHint && !/HAR OY|TASDIQLANGAN|KEYINGI/.test(monHint) && hasAppr && apprH === 'Tasdiqlash', [monHint.slice(0, 120), hasAppr, apprH]);
  // B6: xabarnomalar — o'chiq tur xira va izohli; belgilansa (saqlanmaguncha) izoh yo'qoladi
  await D.tab('notify', '#ntf-set .ntf-type');
  const nt = await D.pg.evaluate(() => [...document.querySelectorAll('#ntf-set .ntf-type')].map(b => { const n = b.querySelector('.ntf-offnote'), e = b.querySelector('[data-f="enabled"]');
    return { id: b.dataset.ntf, off: b.classList.contains('ntf-off'), en: !!(e && e.checked), note: !!n && getComputedStyle(n).display !== 'none' }; }));
  const nt0 = nt.find(x => !x.en); let ntTog = null;
  if (nt0) { await D.pg.$eval(`#ntf-set .ntf-type[data-ntf="${nt0.id}"] [data-f="enabled"]`, e => { e.checked = true; e.dispatchEvent(new Event('change', { bubbles: true })); });
    ntTog = await D.pg.$eval(`#ntf-set .ntf-type[data-ntf="${nt0.id}"]`, b => ({ off: b.classList.contains('ntf-off'), note: getComputedStyle(b.querySelector('.ntf-offnote')).display !== 'none' })); }
  ok('Xabarnomalar: o‘chiq tur — «O‘chiq — … SMS yuborilmaydi» izohi, jadval xira; yoqilganda izoh yo‘qoladi', nt.length > 0 && nt.every(x => x.off === !x.en && x.note === !x.en) && (!nt0 || (ntTog && !ntTog.off && !ntTog.note)), { nt, ntTog });
  // B5: keng hisobot oynasi (RP-09 matritsa)
  await D.tab('accounting', '#ac-report');
  if (await D.pg.$('#ac-rp09')) {
    await D.pg.click('#ac-rp09'); await D.pg.waitForSelector('#modal-bg.show #mx-body', { timeout: 20000 }).catch(() => {});
    const mw = await D.pg.evaluate(() => { const m = document.getElementById('modal'); return { wide: m.classList.contains('wide'), w: Math.round(m.getBoundingClientRect().width) }; });
    await D.pg.click('#m-cancel').catch(() => {}); await D.pg.waitForTimeout(300);
    const mw2 = await D.pg.evaluate(() => document.getElementById('modal').classList.contains('wide'));
    ok('RP-09 matritsa — keng oyna (1440 px ekranda ≥ 1000 px); yopilgach oddiy kenglik', mw.wide && mw.w >= 1000 && !mw2, [mw, mw2]);
  } else ok('Buxgalteriya: «RP-09» tugmasi bor', false, null);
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

  // ---- 5) F2: sahifalash — vaqtincha 130 sintetik o'quvchi (2 sinf × 65) va shu oy fakturalari (triggerlarsiz; oxirida o'chiriladi)
  const SYN = Array.from({ length: 130 }, (_, i) => { const n = String(i + 1).padStart(3, '0'), g = i < 65 ? 2 : 3, l = i < 65 ? 'Y' : 'Z'; return { id: `E30S${n}`, name: `Sinov Sahifa ${n}`, g, l }; });
  q(`set session_replication_role = replica;
     insert into public.students(id,"studentId",name,grade,"classLetter",lang,track,"order","payStatus","activeFrom") values ${SYN.map((x, i) => `('${x.id}','${x.id}','${x.name}',${x.g},'${x.l}','uz','',${900 + i},'','2025-09-01')`).join(',')};
     insert into public.invoices(id,"studentId","studentName","classKey",month,amount,"paidAmount",status) values ${SYN.map(x => `('${x.id}__${P}','${x.id}','${x.name}','uz-${x.g}-${x.l}','${P}',1000000,0,'pending')`).join(',')};`);
  try {
    const F = await login(ids.R_DIR);
    await F.tab('students', '#cls-groups table'); await F.pg.waitForSelector('#stu-more', { timeout: 20000 }).catch(() => {});
    const sp = () => F.pg.evaluate(() => ({ rows: document.querySelectorAll('#cls-groups tbody tr').length, more: !!document.getElementById('stu-more'),
      t: ((document.getElementById('stu-more') || {}).innerText || ''), tot: ((document.getElementById('stu-total') || {}).innerText || '') }));
    const sp0 = await sp(), tot = Number((sp0.tot.match(/Jami: (\d+)/) || [])[1]);
    ok(`O‘quvchilar (${tot} ta): dastlab butun sinflar bilan ≥ 120 qator, «Ko‘rsatildi: N / ${tot}» va «Ko‘proq ko‘rsatish»`, sp0.more && sp0.rows >= 120 && sp0.rows < tot && sp0.t.includes(`Ko‘rsatildi: ${sp0.rows} / ${tot}`), sp0);
    const hid = q(`select "studentId" from public.students where grade = 9 and coalesce(nullif("classLetter", ''), track) = 'IT' and coalesce("payStatus", '') in ('', 'faol') order by "studentId" limit 1`);
    const seen = sid => F.pg.evaluate(x => [...document.querySelectorAll('#cls-groups td[data-label="ID"]')].some(td => td.innerText.trim() === x), sid);
    const vis0 = await seen(hid);
    await F.pg.fill('#stu-search', hid); await F.pg.waitForTimeout(600); const found = await seen(hid);
    await F.pg.fill('#stu-search', ''); await F.pg.waitForTimeout(600);
    ok('O‘quvchilar: qidiruv butun ro‘yxat bo‘yicha — yashirin sinfdagi o‘quvchi ham topiladi', !!hid && !vis0 && found, [hid, vis0, found]);
    await F.pg.click('#stu-more-btn'); await F.pg.waitForTimeout(600);
    const sp1 = await sp();
    ok('O‘quvchilar: «Ko‘proq ko‘rsatish» — qolgan sinflar ham ko‘rinadi, karta yo‘qoladi', !sp1.more && sp1.rows === tot, sp1);
    await F.tab('payments', '#pm-body tr[data-pmg]'); await F.pg.waitForSelector('#pm-more', { timeout: 30000 }).catch(() => {});
    const pp = () => F.pg.evaluate(() => { const trs = [...document.querySelectorAll('#pm-body tr[data-pmg]')];
      return { all: trs.length, hidden: trs.filter(t => t.style.display === 'none').length, more: !!document.getElementById('pm-more'), t: ((document.getElementById('pm-more-st') || {}).innerText || ''),
        clr: ((document.getElementById('pm-clear') || {}).className || '') }; });
    const pp0 = await pp();
    ok('To‘lovlar: keyingi sinflar yashirin, «Ko‘rsatildi: N / M» va «Ko‘proq ko‘rsatish»; «🗑 To‘lanmaganlarni tozalash» — xavfli (qizil) tugma',
      pp0.more && pp0.hidden > 0 && pp0.hidden < pp0.all && /^Ko‘rsatildi: \d+ \/ \d+$/.test(pp0.t) && /\bdanger\b/.test(pp0.clr), pp0);
    await F.pg.click('#pm-all-btn'); await F.pg.waitForTimeout(300);
    const pp1 = await pp();
    ok('To‘lovlar: «Hammasini» — barcha qatorlar ko‘rinadi, karta yo‘qoladi', pp1.hidden === 0 && !pp1.more && pp1.all === pp0.all, pp1);
    await F.ctx.close();
    const T2 = await login(ids.R_DIR, { vp: { width: 390, height: 844 } });
    await T2.tab('students', '#cls-groups table');
    const pc = await T2.pg.evaluate(() => { const td = [...document.querySelectorAll('#cls-groups td[data-label="ID"]')].find(x => x.innerText.trim() === 'E30S001'), tr = td && td.closest('tr');
      if (!tr) return null; const disp = l => { const c = tr.querySelector(`td[data-label="${l}"]`); return c ? getComputedStyle(c).display : 'yo‘q'; };
      return { tel: disp('Ota-ona tel.'), kod: disp('Kod (ota-onaga)'), ball: disp('Ball'), att: disp('Davomat %'), id: disp('ID'), h: Math.round(tr.getBoundingClientRect().height), page: document.documentElement.scrollWidth - innerWidth }; });
    await T2.pg.screenshot({ path: `${OUT}/k30-telefon-oquvchilar.png` }).catch(() => {});
    ok('telefon: o‘quvchi kartasida bo‘sh kataklar (telefon, kod, ball, davomat) ko‘rsatilmaydi; gorizontal siljish yo‘q',
      !!pc && pc.tel === 'none' && pc.kod === 'none' && pc.ball === 'none' && pc.att === 'none' && pc.id !== 'none' && pc.page <= 1, pc);
    await T2.ctx.close();
  } finally {
    q(`set session_replication_role = replica; delete from public.invoices where id like 'E30S%'; delete from public.students where id like 'E30S%';`);
  }

  ok('sahifa xatolari yo‘q', allErrs.length === 0, allErrs);
  q(`delete from public.bus_routes where id = 'e30-bus'`);
  await b.close();
  const f = res.filter(r => !r.ok).length;
  console.log(`JAMI (v2): ${res.length - f}/${res.length}`);
  process.exit(f ? 1 : 0);
})().catch(e => { console.error('XATO', e && e.stack || e); process.exit(2); });
