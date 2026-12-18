// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): UY VAZIFASI BAJARILISHI (egasi 2026-11-30:
//   «Maktabda baho qo'yilmaydi, faqat uy vazifa bajargani yoki bajarmagani nazorat qilinadi. Baho faqat monitoringda bal qo'yiladi.
//   Kunlik baholash rejimi kerak emas»).
//   1) O'qituvchi (urug'da: 4-«A», 4-«B», 5-«A» sinflari, fani — Matematika): menyuda «Baholar» yo'q, «Uy vazifalari» bor; sinf tanlovida
//      faqat o'z sinflari; sinf tanlanmagan — «Sinflaringiz — oxirgi 14 kun»; vazifa qo'shish (fan — faqat o'z fani, sana — bugun);
//      «Belgilash»: ro'yxat — topshirish sanasida o'qiyotganlar (muzlatilgan IQ-0016 yo'q), «✓ Hammasi bajardi», «Bajarmadi», belgini
//      qayta bosish — bekor; saqlash (bazada kalit / sinf / kim — server qo'yadi), kartadagi son yangilanadi; shu orada boshqa xodim
//      o'zgartirgan belgi ustiga yozilmaydi; Direktor qo'shgan vazifani o'chira olmaydi (tugma yo'q), o'zinikini — o'chiradi.
//   2) Direktor: «Baholar» yo'q; «Uy vazifalari» — maktab bo'yicha umumiy ko'rinish (vazifalar, belgilangan / kutilgan, bajardi /
//      bajarmadi, foiz, «Vazifa berilmagan sinflar»); sinf nomi — sinf ro'yxatini ochadi; bosh sahifa «O‘rtacha ball» → «Monitoring»;
//      📄 ma'lumotnoma — «Uy vazifalari (bajarilishi)» (fan, bajardi, bajarmadi, foiz), «Baholar» bo'limi yo'q.
//   3) Ota-ona kabineti: «Baholar» bo'limi yo'q; «Uy vazifalari» — har vazifa holati (✓ Bajardi / Tekshirilmagan) va «Bajarilish» foizi.
//   4) Sahifa xatolari yo'q.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-uyvazifa.cjs
const E = require('../lib/common.cjs'); const fs = require('fs');
const OUT = E.OUT;
const { session, ids } = E;
const UI = 'v2';
const q = E.q;
const res = []; const ok = (n, c, x) => { res.push({ n, ok: !!c }); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
fs.mkdirSync(OUT, { recursive: true });
const allErrs = [];
const nb = s => String(s || '').replace(/\s+/g, ' ').trim();
const TODAY = q(`select to_char((now() at time zone 'Asia/Tashkent')::date, 'YYYY-MM-DD')`);
const CK = 'uz-4-A';
(async () => {
  const b = await E.launch();
  async function login(uid, page) {
    const email = q(`select email from public.users where id='${uid}'`);
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v, ui]) => { try { localStorage.setItem(k, v); localStorage.setItem('iqror_ui', ui); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, email, { displayName: 'SINOV' })), UI]);
    const pg = await ctx.newPage();
    const dialogs = [];
    pg.on('pageerror', e => allErrs.push(String(e.stack || e.message).split('\n').slice(0, 3).join(' <- ').slice(0, 400)));
    pg.on('dialog', d => { dialogs.push(d.message()); d.accept().catch(() => {}); });
    await pg.goto(E.BASE + (page || '/admin.html'));
    if (!page) {
      await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 });
      await pg.waitForTimeout(600);
    }
    const tab = async (k, ready) => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click());
      if (ready) await pg.waitForSelector(ready, { timeout: 30000 }).catch(() => {});
      await pg.waitForFunction(() => { const v = document.getElementById('view'); return v && !v.querySelector('.loading'); }, null, { timeout: 30000 }).catch(() => {}); await pg.waitForTimeout(500); };
    const txt = async sel => nb(await pg.$eval(sel, e => e.innerText).catch(() => ''));
    const toasts = async () => nb(await pg.$$eval('#toasts .toast', a => a.map(x => x.innerText).join(' | ')).catch(() => ''));
    const tabs = async () => pg.$$eval('#tabs button[data-tab]', a => a.map(x => x.dataset.tab));
    return { ctx, pg, dialogs, tab, txt, toasts, tabs };
  }
  const waitIdle = async pg => { await pg.waitForFunction(() => { const v = document.getElementById('hw-body'); return v && !v.querySelector('.loading'); }, null, { timeout: 30000 }).catch(() => {}); await pg.waitForTimeout(400); };
  // Vazifa kartasi (sarlavha matni bo'yicha) — { id, cnt: data-hwcnt, del: o'chirish tugmasi bormi }
  const card = (pg, text) => pg.evaluate(t => { const w = [...document.querySelectorAll('#hw-list .hw-wrap')].find(x => (x.querySelector('.hw-text') || {}).innerText === t);
    if (!w) return null; const c = w.querySelector('.hw-cnt'); return { id: w.dataset.hw, cnt: c ? c.dataset.hwcnt : '', del: !!w.querySelector('[data-del]'), due: (w.querySelector('.hw-due') || {}).innerText || '' }; }, text);
  const panelRows = (pg, hid) => pg.evaluate(h => { const w = document.querySelector(`.hw-wrap[data-hw="${h}"]`), p = w && w.querySelector('.hw-mark');
    if (!p || p.hidden) return null; return [...p.querySelectorAll('.att-row')].map(r => ({ sid: r.dataset.sid, on: ((r.querySelector('.att-b.on') || {}).dataset || {}).st || '', nm: (r.querySelector('.att-nm') || {}).innerText || '' })); }, hid);
  const press = (pg, hid, sid, st) => pg.evaluate(([h, s, v]) => { const r = [...document.querySelectorAll(`.hw-wrap[data-hw="${h}"] .att-row`)].find(x => x.dataset.sid === s); r.querySelector(`.att-b[data-st="${v}"]`).click(); }, [hid, sid, st]);
  const marksDb = hid => q(`select coalesce(string_agg("studentId" || ':' || status, ',' order by "studentId"), '') from public.homework_marks where "homeworkId" = '${hid}'`);

  // ===================== 1) O'QITUVCHI =====================
  const T = await login(ids.R_TCH); const tp = T.pg;
  const tTabs = await T.tabs();
  ok('o‘qituvchi: menyuda «Baholar» yo‘q, «Uy vazifalari» va «Monitoring» bor', !tTabs.includes('grades') && tTabs.includes('homework') && tTabs.includes('monitoring'), tTabs);
  await T.tab('homework', '#hw-class'); await waitIdle(tp);
  const opts = await tp.$$eval('#hw-class option', a => a.map(o => o.value).filter(Boolean));
  ok('o‘qituvchi: sinf tanlovida faqat o‘z sinflari (4-«A», 4-«B», 5-«A»)', JSON.stringify(opts.slice().sort()) === JSON.stringify(['uz-4-A', 'uz-4-B', 'uz-5-A']), opts);
  const ovH = await T.txt('#hw-ov h3'), hint = await T.txt('#hw-hint');
  ok('o‘qituvchi: sinf tanlanmagan — «Sinflaringiz — oxirgi 14 kun»; izoh: baho qo‘yilmaydi, ball — faqat «Monitoring»da',
    /^Sinflaringiz — oxirgi 14 kun/.test(ovH) && /baho qo‘yilmaydi/.test(hint) && /faqat «Monitoring»da/.test(hint), [ovH, hint]);
  await tp.selectOption('#hw-class', CK); await waitIdle(tp);
  const subjOpts = await tp.$$eval('#hw-subject option', a => a.map(o => o.value));
  const due0 = await tp.inputValue('#hw-due');
  ok('o‘qituvchi: fan — faqat o‘ziga biriktirilgani (Matematika); topshirish sanasi — bugun', JSON.stringify(subjOpts) === '["Matematika"]' && due0 === TODAY, [subjOpts, due0]);
  await tp.fill('#hw-text', 'E2E: 12-mashq');
  await tp.click('#hw-add'); await waitIdle(tp);
  await tp.waitForFunction(() => [...document.querySelectorAll('#hw-list .hw-text')].some(x => x.innerText === 'E2E: 12-mashq'), null, { timeout: 15000 }).catch(() => {});
  const c1 = await card(tp, 'E2E: 12-mashq');
  const hw1 = c1 && c1.id;
  const row1 = hw1 ? q(`select "classKey" || '|' || subject || '|' || "dueDate" || '|' || coalesce("createdBy", '-') from public.homework where id = '${hw1}'`) : '';
  ok('o‘qituvchi: vazifa qo‘shildi — bazada sinf, fan, sana, muallif (o‘zi); kartada «✓ 0 · ✗ 0 · — 3 belgilanmagan»',
    !!c1 && row1 === `${CK}|Matematika|${TODAY}|${ids.R_TCH}` && c1.cnt === '0/0/3' && c1.del, [c1, row1]);
  // Belgilash: ro'yxat — bugun o'qiyotganlar (muzlatilgan IQ-0016 yo'q)
  await tp.click(`.hw-wrap[data-hw="${hw1}"] [data-mark]`);
  await tp.waitForSelector(`.hw-wrap[data-hw="${hw1}"] .hw-mark .att-row`, { timeout: 10000 }).catch(() => {});
  const r0 = await panelRows(tp, hw1) || [];
  ok('belgilash ro‘yxati: IQ-0001, IQ-0002, IQ-0003 (muzlatilgan IQ-0016 yo‘q); hammasi belgilanmagan',
    JSON.stringify(r0.map(r => r.sid).sort()) === '["IQ-0001","IQ-0002","IQ-0003"]' && r0.every(r => !r.on), r0);
  await tp.click(`.hw-wrap[data-hw="${hw1}"] [data-hw-all]`);
  await press(tp, hw1, 'IQ-0002', 'not_done');
  await press(tp, hw1, 'IQ-0003', 'done');   // «Bajardi» qayta bosildi — belgi bekor
  const r1 = await panelRows(tp, hw1) || [];
  const st1 = Object.fromEntries(r1.map(r => [r.sid, r.on]));
  ok('«✓ Hammasi bajardi», so‘ng IQ-0002 «Bajarmadi», IQ-0003 «Bajardi» qayta bosildi — bekor', st1['IQ-0001'] === 'done' && st1['IQ-0002'] === 'not_done' && st1['IQ-0003'] === '', st1);
  await tp.click(`.hw-wrap[data-hw="${hw1}"] [data-hw-save]`); await tp.waitForTimeout(1500);
  const tst1 = await T.toasts(), c2 = await card(tp, 'E2E: 12-mashq');
  const by1 = q(`select coalesce(string_agg(distinct "markedBy" || '/' || "classKey", ','), '') from public.homework_marks where "homeworkId" = '${hw1}'`);
  ok('saqlash: bazada IQ-0001 — done, IQ-0002 — not_done (IQ-0003 yozilmadi); kim / sinf — server; kartada «1/1/1»; «Saqlandi ✓ (2 ta)»',
    marksDb(hw1) === 'IQ-0001:done,IQ-0002:not_done' && by1 === `${ids.R_TCH}/${CK}` && c2 && c2.cnt === '1/1/1' && /Saqlandi ✓ \(2 ta\)/.test(tst1), [marksDb(hw1), by1, c2, tst1]);
  // Shu orada boshqa xodim IQ-0001 ni «Bajarmadi» qildi; o'qituvchi IQ-0001 belgisini bekor qilib, IQ-0003 ga «Bajardi» qo'yadi
  q(`update public.homework_marks set status = 'not_done' where id = '${hw1}__IQ-0001'`);
  await press(tp, hw1, 'IQ-0001', 'done');    // bekor (ekranda — belgisiz)
  await press(tp, hw1, 'IQ-0003', 'done');
  await tp.click(`.hw-wrap[data-hw="${hw1}"] [data-hw-save]`); await tp.waitForTimeout(1500);
  const tst2 = await T.toasts(), r2 = await panelRows(tp, hw1) || [];
  const st2 = Object.fromEntries(r2.map(r => [r.sid, r.on]));
  ok('shu orada boshqa xodim o‘zgartirgan belgi ustiga yozilmaydi (IQ-0001 — bazadagi «Bajarmadi» ko‘rsatildi); IQ-0003 — saqlandi; ogohlantirish',
    marksDb(hw1) === 'IQ-0001:not_done,IQ-0002:not_done,IQ-0003:done' && st2['IQ-0001'] === 'not_done' && /1 o‘quvchining belgisini shu orada boshqa xodim o‘zgartirgan/.test(tst2), [marksDb(hw1), st2, tst2]);
  // O'qituvchi IQ-0001 ni qayta «Bajardi» qiladi (endi bazadagi holatdan)
  await press(tp, hw1, 'IQ-0001', 'done');
  await tp.click(`.hw-wrap[data-hw="${hw1}"] [data-hw-save]`); await tp.waitForTimeout(1500);
  const c3 = await card(tp, 'E2E: 12-mashq');
  ok('qayta belgilash: IQ-0001 — done; kartada «2/1/0»', marksDb(hw1) === 'IQ-0001:done,IQ-0002:not_done,IQ-0003:done' && c3 && c3.cnt === '2/1/0', [marksDb(hw1), c3]);
  await (await tp.$(`.hw-wrap[data-hw="${hw1}"]`)).screenshot({ path: `${OUT}/uyvazifa-belgilash.png` }).catch(() => {});
  // Direktor qo'shgan vazifa (shu sinf) — o'qituvchida «O‘chir» tugmasi yo'q; o'zinikini o'chiradi
  q(`insert into public.homework (id, "classKey", subject, text, "dueDate", "createdBy") values ('e2e-hw-dir', '${CK}', 'Ona tili', 'E2E: direktor vazifasi', '${TODAY}', '${ids.R_DIR}')`);
  await tp.fill('#hw-text', 'E2E: o‘chiriladigan'); await tp.click('#hw-add'); await waitIdle(tp);
  await tp.waitForFunction(() => [...document.querySelectorAll('#hw-list .hw-text')].some(x => x.innerText === 'E2E: o‘chiriladigan'), null, { timeout: 15000 }).catch(() => {});
  const cd = await card(tp, 'E2E: direktor vazifasi'), cx = await card(tp, 'E2E: o‘chiriladigan');
  ok('o‘qituvchi: Direktor qo‘shgan vazifada «O‘chir» yo‘q; o‘zi qo‘shganida — bor', !!cd && !cd.del && !!cx && cx.del, [cd, cx]);
  await tp.click(`.hw-wrap[data-hw="${cx.id}"] [data-del]`); await tp.waitForTimeout(1500); await waitIdle(tp);
  ok('o‘qituvchi: o‘z vazifasini o‘chirdi (tasdiq so‘raldi)', !(await card(tp, 'E2E: o‘chiriladigan')) && q(`select count(*) from public.homework where id = '${cx.id}'`) === '0'
    && T.dialogs.some(m => /belgilari o‘chirilsinmi/.test(m)), T.dialogs);
  await T.ctx.close();

  // ===================== 2) DIREKTOR =====================
  const D = await login(ids.R_DIR); const dp = D.pg;
  const dTabs = await D.tabs();
  ok('Direktor: menyuda «Baholar» yo‘q, «Uy vazifalari» bor', !dTabs.includes('grades') && dTabs.includes('homework'), dTabs);
  await D.tab('homework', '#hw-class'); await dp.waitForSelector('#hw-ov', { timeout: 20000 }).catch(() => {});
  const ov = await dp.evaluate(k => { const bt = document.querySelector(`#hw-ov [data-ov-ck="${k}"]`), tr = bt && bt.closest('tr'); const cell = l => { const c = tr && tr.querySelector(`td[data-label="${l}"]`); return c ? c.innerText.trim() : ''; };
    return { st: tr ? tr.dataset.ov : null, hw: cell('Vazifalar'), bel: cell('Belgilandi'), d: cell('Bajardi'), n: cell('Bajarmadi'), p: cell('Bajarilish'),
      h: ((document.querySelector('#hw-ov h3') || {}).innerText || ''), tot: ((document.getElementById('hw-ov-tot') || {}).innerText || ''), nohw: ((document.getElementById('hw-ov-nohw') || {}).innerText || ''),
      s5: ((document.querySelector('#hw-ov [data-ov-ck="uz-5-A"]') || { closest: () => null }).closest('tr') || { dataset: {} }).dataset.ov }; }, CK);
  // 4-«A»: 2 vazifa (o'qituvchi — 3 belgi: 2 bajardi, 1 bajarmadi; Direktor — belgisiz), kutilgan 3 + 3 = 6
  ok('Direktor: «Maktab bo‘yicha — oxirgi 14 kun»; 4-«A» — 2 vazifa, 3 / 6 belgi, bajardi 2, bajarmadi 1, 67 %, «Qisman»; 5-«A» — «Vazifa yo‘q»',
    /^Maktab bo‘yicha — oxirgi 14 kun/.test(ov.h) && ov.st === 'part' && ov.hw === '2' && ov.bel === '3 / 6' && ov.d === '2' && ov.n === '1' && ov.p === '67%' && ov.s5 === 'nohw'
      && /^2 vazifa · 3 \/ \d+ belgi · bajarilish 67%/.test(ov.tot) && /Vazifa berilmagan sinflar/.test(ov.nohw), ov);
  await (await dp.$('#hw-ov')).screenshot({ path: `${OUT}/uyvazifa-umumiy.png` }).catch(() => {});
  await dp.$eval(`#hw-ov [data-ov-ck="${CK}"]`, x => x.click()); await waitIdle(dp);
  await dp.waitForSelector('#hw-list', { timeout: 20000 }).catch(() => {});
  const dv = await dp.evaluate(() => ({ v: document.getElementById('hw-class').value, n: [...document.querySelectorAll('#hw-list .hw-wrap')].length, del: [...document.querySelectorAll('#hw-list [data-del]')].length }));
  ok('Direktor: sinf nomini bosish — 4-«A» vazifalari (2 ta), hammasida «O‘chir» bor', dv.v === CK && dv.n === 2 && dv.del === 2, dv);
  // bosh sahifa: «O‘rtacha ball» havolasi — «Monitoring»
  await D.tab('dashboard', '#dv2-kpis'); await dp.waitForTimeout(800);
  const goT = await dp.$$eval('#dv2-kpis [data-dv2-tab]', a => a.map(x => x.dataset.dv2Tab));
  ok('bosh sahifa: «O‘rtacha ball» kartasidan «Monitoring»ga (Baholar emas)', goT.includes('monitoring') && !goT.includes('grades'), goT);
  // 📄 ichki ma'lumotnoma: «Uy vazifalari (bajarilishi)»
  await D.tab('students', '#cls-groups table');
  await dp.click('#cls-groups [data-report="IQ-0002"]'); await dp.waitForSelector('#rep-inner', { timeout: 20000 }).catch(() => {});
  await dp.waitForTimeout(800);
  const sec = await dp.evaluate(() => { const o = {}; document.querySelectorAll('#rep-inner h4.rep-h').forEach(h => { let t = '', n = h.nextElementSibling;
    while (n && n.tagName !== 'H4') { t += ' ' + n.innerText; n = n.nextElementSibling; } o[h.textContent.trim()] = t.replace(/\s+/g, ' ').trim(); }); return o; });
  const hwSec = sec['Uy vazifalari (bajarilishi)'] || '';
  ok('📄 ma’lumotnoma (IQ-0002): «Uy vazifalari (bajarilishi)» — Matematika: bajardi 0, bajarmadi 1, 0 %; «Baholar» bo‘limi yo‘q',
    /Matematika ?0 ?1 ?0%/.test(hwSec) && /Jami ?0 ?1 ?0%/.test(hwSec) && !Object.keys(sec).some(k => /^Baholar/.test(k)), sec);
  await dp.click('#m-x').catch(() => {});
  await D.ctx.close();

  // ===================== 3) OTA-ONA KABINETI (IQ-0001) =====================
  const P = await login(ids.R_PAR1, '/index.html#kabinet'); const pp = P.pg;
  await pp.waitForSelector('#kab-homework .khw-item', { timeout: 30000 }).catch(() => {});
  await pp.waitForTimeout(800);
  const kab = await pp.evaluate(() => ({ grades: !!((document.getElementById('kab-grades') || {}).innerHTML || '').trim(),   // modul o'chiq — idish bo'sh
    items: [...document.querySelectorAll('#kab-homework .khw-item')].map(x => ({ st: x.dataset.khw, t: (x.querySelector('.khw-text') || {}).innerText || '', b: ((x.querySelector('.khw-st') || {}).innerText || '').trim(), d: ((x.querySelector('.khw-due') || {}).textContent || '').trim() })),
    m: [...document.querySelectorAll('#kab-hw-metrics .m')].map(x => ((x.querySelector('b') || {}).textContent || '') + '|' + ((x.querySelector('span') || {}).textContent || '')) }));
  const it = t => kab.items.find(x => x.t === t) || {};
  ok('kabinet: «Baholar» bo‘limi yo‘q; «Uy vazifalari»: 12-mashq — «✓ Bajardi», Direktor vazifasi — «Tekshirilmagan»; «Bajarilish» 100 % (1 / 0); sana — KK.OO.YYYY',
    !kab.grades && it('E2E: 12-mashq').st === 'done' && /✓ Bajardi/.test(it('E2E: 12-mashq').b) && it('E2E: direktor vazifasi').st === 'none' && /Tekshirilmagan/.test(it('E2E: direktor vazifasi').b)
      && JSON.stringify(kab.m) === '["100%|Bajarilish","1|Bajardi","0|Bajarmadi"]' && it('E2E: 12-mashq').d === `📅 ${TODAY.slice(8, 10)}.${TODAY.slice(5, 7)}.${TODAY.slice(0, 4)}`, kab);
  await pp.$eval('#kab-homework', e => e.scrollIntoView()).catch(() => {});
  await (await pp.$('#kab-homework')).screenshot({ path: `${OUT}/uyvazifa-kabinet.png` }).catch(() => {});
  await P.ctx.close();

  ok('sahifa xatolari yo‘q', allErrs.length === 0, allErrs);
  q(`delete from public.homework where id = 'e2e-hw-dir'${hw1 ? ` or id = '${hw1}'` : ''}`);
  await b.close();
  const f = res.filter(r => !r.ok).length;
  console.log(`JAMI (v2): ${res.length - f}/${res.length}`);
  process.exit(f ? 1 : 0);
})().catch(e => { console.error('XATO', e && e.stack || e); process.exit(2); });
