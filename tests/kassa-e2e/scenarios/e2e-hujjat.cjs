// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): bolaning HUJJAT RAQAMLARI va SOG'LIQ IZOHI
//   (egasi, 2026-12-29; migration/student-docs.sql) — haqiqiy PostgREST va RLS orqali. Qabulxona: «kiritilgan ✓», qiymat hech qayerda yo'q;
//   boshqa maydonni tahrirlash hujjatni o'chirmaydi, almashtirish va yangi o'quvchiga kiritish ishlaydi; ma'lumotnomada chiziq.
//   O'IBDO': arxivda belgi. Hamshira: sog'liq kartasida qiymat. Direktor: avvalgidek ko'radi, tahrirlaydi, chop etadi.
//   ESKI=1 — sahifa yangilanishdan OLDINGI admin.html bo'lganda (baza yangi): qabulxona hech narsa o'chirmaydi, Direktor avvalgidek.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-hujjat.cjs
const E = require('../lib/common.cjs'); const { session, ids, OUT, q } = E; const fs = require('fs'); fs.mkdirSync(OUT, { recursive: true });
const OLD = process.env.ESKI === '1';
const res = []; const ok = (n, c, x) => { res.push(!!c); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
const errs = [], sp = s => String(s).replace(/[\s\u00a0\u202f]+/g, ' ');
const PN = '10000000000001', MT = 'ZZ-MET 77', HL = 'ZZSOG izoh', SECRET = new RegExp(`${PN}|${MT}|${HL}`);
const row = id => q(`select concat_ws('|', coalesce(pinfl,'-'), coalesce(metrika,'-'), coalesce(health,'-'), coalesce("parentPhone",'-'), coalesce(address,'-')) from public.student_private where id='${id}'`);
(async () => {
  const b = await E.launch();
  try {
  q(`update public.student_private set pinfl='${PN}', metrika='${MT}', health='${HL}' where id in ('IQ-0001','IQ-0017')`);
  const start = row('IQ-0001'), [, , , ph0, ad0] = start.split('|');
  async function login(uid) {
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', 'v2'); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, q(`select email from public.users where id='${uid}'`), { displayName: 'SINOV' }))]);
    const pg = await ctx.newPage(), reqs = [];
    pg.on('pageerror', e => errs.push(String(e.stack || e.message).slice(0, 300)));
    pg.on('request', r => { const m = /\/rest\/v1\/([\w/]+)/.exec(r.url()); if (m) reqs.push(r.method() + ' ' + m[1]); });
    pg.on('dialog', d => d.accept().catch(() => {}));
    await pg.goto(E.BASE + '/admin.html'); await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 }); await pg.waitForTimeout(500);
    const tab = async (k, w) => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); await pg.waitForSelector(w, { timeout: 20000 }); await pg.waitForTimeout(700); };
    const edit = async id => { await tab('students', `#cls-groups [data-edit="${id}"]`); await pg.click(`#cls-groups [data-edit="${id}"]`); await pg.waitForSelector('#m-form [name="pinfl"]', { timeout: 15000 }); await pg.waitForTimeout(300); };
    const save = async () => { reqs.length = 0; await pg.click('#m-form button[type="submit"], #modal button[type="submit"]'); await pg.waitForTimeout(1200); };
    const printOf = async sel => { const n0 = await pg.evaluate(() => document.querySelectorAll('iframe').length); await pg.click(sel);
      await pg.waitForFunction(n => document.querySelectorAll('iframe').length > n, n0, { timeout: 15000 }); await pg.waitForTimeout(600);
      return pg.evaluate(() => { const f = [...document.querySelectorAll('iframe')].pop(); return f.contentDocument.body.innerText.replace(/\s+/g, ' '); }); };
    const html = () => pg.evaluate(() => document.body.innerHTML + [...document.querySelectorAll('input,textarea')].map(x => x.value).join(' '));
    const toast = async () => sp((await pg.$$eval('.toast', a => a.map(x => x.textContent))).join(' | '));
    return { pg, reqs, tab, edit, save, printOf, html, toast, n: x => reqs.filter(r => r === x).length, v: k => pg.inputValue(`#m-form [name="${k}"]`) };
  }
  const R = await login(ids.R_REC), r = R.pg;

  if (OLD) {
    await R.edit('IQ-0001'); ok('eski sahifa, qabulxona: forma bo‘sh ochiladi, qiymat ko‘rinmaydi', (await R.v('pinfl')) === '' && !SECRET.test(await R.html()));
    await R.save(); ok('… o‘zgarishsiz «Saqlash» hech narsani o‘chirmaydi', row('IQ-0001') === start, row('IQ-0001'));
    await R.edit('IQ-0001'); await r.fill('#m-form [name="address"]', 'Yangi manzil'); await R.save();
    ok('… maydon yozilsa — baza rad etadi, xato ko‘rinadi, oyna yopilmaydi, qator o‘zgarmaydi', row('IQ-0001') === start && /SAQLANMADI/.test(await R.toast()) && !!(await r.$('#m-form')), [row('IQ-0001'), await R.toast()]);
    const D = await login(ids.R_DIR); await D.edit('IQ-0001'); ok('eski sahifa, Direktor: avvalgidek ko‘radi', (await D.v('pinfl')) === PN && (await D.v('health')) === HL);
    await D.pg.fill('#m-form [name="address"]', 'Direktor manzili'); await D.save(); ok('… va tahrirlaydi', row('IQ-0001') === [PN, MT, HL, ph0, 'Direktor manzili'].join('|'), row('IQ-0001'));
    ok('sahifa xatosi yo‘q', !errs.length, errs); return;
  }

  // ---------------- Qabulxona
  await R.tab('students', '#cls-groups [data-edit="IQ-0001"]');
  ok('qabulxona: ro‘yxatda ota-ona telefoni avvalgidek; jadvalning o‘zi so‘ralmaydi', /tel:/.test(await R.html()) && R.n('GET student_private') === 0 && R.n('GET student_private_open') > 0, R.reqs);
  await R.edit('IQ-0001');
  ok('forma: uch maydon bo‘sh, «kiritilgan ✓»; qolgan maydonlar to‘ldirilgan; qiymat sahifada yo‘q', (await R.v('pinfl')) === '' && (await R.v('metrika')) === '' && (await R.v('health')) === '' && (await r.$$('#m-form [data-dochas]')).length === 3
    && (await R.v('address')) === ad0 && !SECRET.test(await R.html()), [await R.v('address'), (await r.$$('#m-form [data-dochas]')).length]);
  await R.save(); ok('o‘zgarishsiz «Saqlash» — hech narsa yozilmaydi', row('IQ-0001') === start && R.n('POST rpc/student_private_put') === 0 && R.n('POST student_private') === 0, [row('IQ-0001'), R.reqs]);
  await R.edit('IQ-0001'); await r.fill('#m-form [name="address"]', 'Yangi manzil'); await R.save();
  ok('faqat manzil o‘zgardi — hujjat raqamlari va izoh joyida', row('IQ-0001') === [PN, MT, HL, ph0, 'Yangi manzil'].join('|') && R.n('POST rpc/student_private_put') === 1, [row('IQ-0001'), R.reqs, await R.toast()]);
  await R.edit('IQ-0001'); await r.fill('#m-form [name="metrika"]', 'ZZ-MET 88'); await R.save();
  ok('metrikani almashtirdi — faqat u o‘zgardi, tarixda «o‘zgardi» (qiymatsiz)', row('IQ-0001') === [PN, 'ZZ-MET 88', HL, ph0, 'Yangi manzil'].join('|')
    && q(`select count(*) from public.change_log where tbl='student_private' and row_id='IQ-0001' and actor_uid='${ids.R_REC}' and changes ? 'metrika' and changes::text not like '%ZZ-MET%'`) === '1', row('IQ-0001'));
  await R.edit('IQ-0002'); ok('kiritilmagan bola: belgi yo‘q', !(await r.$('#m-form [data-dochas]')));
  await r.fill('#m-form [name="pinfl"]', '20000000000002'); await R.save(); ok('… kiritildi', row('IQ-0002').startsWith('20000000000002|'), row('IQ-0002'));
  await R.edit('IQ-0002'); ok('… qayta ochilganda qiymat yo‘q, faqat belgi', (await R.v('pinfl')) === '' && (await r.$$('#m-form [data-dochas="pinfl"]')).length === 1);
  await r.click('#m-x'); await r.click('#add'); await r.waitForSelector('#m-form [name="name"]'); await r.waitForTimeout(900);
  await r.fill('#m-form [name="name"]', 'Sinov Yangi Bola'); await r.fill('#m-form [name="pinfl"]', '30000000000003'); await r.fill('#m-form [name="parentPhone"]', '+998 00 000 77 77'); await r.selectOption('#m-form [name="grade"]', '4'); await r.fill('#m-form [name="classLetter"]', 'A'); await R.save();
  const nid = q(`select id from public.students where name='Sinov Yangi Bola'`); ok('yangi o‘quvchi hujjat raqami bilan qo‘shildi', !!nid && row(nid).startsWith('30000000000003|'), [nid, nid && row(nid), await R.toast()]);
  await R.tab('students', '#cls-groups [data-report="IQ-0001"]'); await r.click('#cls-groups [data-report="IQ-0001"]'); await r.waitForSelector('#rep-inner', { timeout: 15000 }); await r.waitForTimeout(600);
  const rep = sp(await r.$eval('#rep-inner', e => e.innerText)); ok('📄 oyna: «kiritilgan ✓», qiymatsiz', (rep.match(/kiritilgan ✓/g) || []).length === 3 && !SECRET.test(rep), rep.slice(0, 700));
  const prof = await R.printOf('#rep-prof'); ok('🎓 rasmiy profil: JSHSHIR va metrika o‘rnida chiziq; qo‘lda yozish haqida xabar', /JSHSHIR ?_{10,}/.test(prof) && !SECRET.test(prof) && !/Sog‘liq holati/.test(prof) && /qo‘lda yozing/.test(await R.toast()), [prof.slice(0, 700), await R.toast()]);

  // ---------------- O'IBDO' (arxiv)
  const Z = await login(ids.R_ZAV); await Z.tab('archive', '#ar-list [data-arcert="IQ-0017"]'); await Z.pg.click('#ar-list [data-arcert="IQ-0017"]'); await Z.pg.waitForSelector('#tr-print', { state: 'visible', timeout: 20000 }); await Z.pg.waitForTimeout(400);
  const zt = await Z.html(), zp = await Z.printOf('#tr-print'); ok('O‘IBDO‘ arxivda: belgi bor, qiymat yo‘q; ma’lumotnoma chiqadi, raqamlar o‘rnida chiziq', /kiritilgan ✓/.test(zt) && !SECRET.test(zt) && /O‘QUVCHI HAQIDA MA’LUMOTNOMA/.test(zp) && /JSHSHIR ?_{10,}/.test(zp) && !SECRET.test(zp), zp.slice(0, 700));

  // ---------------- Hamshira
  const N = await login(ids.R_NUR), n = N.pg; await N.tab('medical', '#md-health'); await n.click('#md-health'); await n.waitForSelector('#hc-stu'); const nm = q(`select name from public.students where id='IQ-0001'`);
  const opt = await n.evaluate(x => { const o = [...document.querySelectorAll('#modal option')].find(e => e.value.includes(x) || e.value.includes('IQ-0001')); return o ? o.value : ''; }, nm); await n.fill('#hc-stu', opt); await n.dispatchEvent('#hc-stu', 'change'); await n.waitForSelector('#hc-docs', { timeout: 10000 }).catch(() => {});
  const nd = sp(await n.$eval('#hc-docs', e => e.innerText).catch(() => '')); ok('hamshira: sog‘liq kartasida hujjat raqamlari va qabuldagi izoh', nd.includes(PN) && nd.includes('ZZ-MET 88') && nd.includes(HL), [opt, nd]);

  // ---------------- Direktor
  const D = await login(ids.R_DIR), d = D.pg; await D.edit('IQ-0001'); ok('Direktor: formada qiymatlar avvalgidek', (await D.v('pinfl')) === PN && (await D.v('metrika')) === 'ZZ-MET 88' && (await D.v('health')) === HL && !(await d.$('#m-form [data-dochas]')));
  await d.fill('#m-form [name="health"]', ''); await D.save(); ok('… ataylab bo‘shatsa — o‘chadi, boshqasi joyida', row('IQ-0001') === [PN, 'ZZ-MET 88', '', ph0, 'Yangi manzil'].join('|'), row('IQ-0001'));
  await D.tab('students', '#cls-groups [data-report="IQ-0001"]'); await d.click('#cls-groups [data-report="IQ-0001"]'); await d.waitForSelector('#rep-prof', { timeout: 15000 }); await d.waitForTimeout(500);
  const dp = await D.printOf('#rep-prof'); ok('Direktor rasmiy profili: raqamlar bilan', dp.includes(PN) && dp.includes('ZZ-MET 88') && !/_{10,}/.test(dp), dp.slice(0, 500));
  ok('sahifa xatosi yo‘q', !errs.length, errs);
  } catch (e) { res.push(false); console.log('XATO ' + (e.stack || e)); } finally { await b.close(); console.log(`JAMI: ${res.filter(Boolean).length} / ${res.length}`); process.exit(res.every(Boolean) ? 0 : 1); }
})();
