// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): admin panel bazadagi «bitta amal» funksiyalari bilan
//   (migration/bir-amalda.sql, staff-attendance.sql, dash-totals.sql) — haqiqiy PostgREST va RLS orqali: davomat kuni, sinf rahbari, narx jadvali,
//   vaqti shubhali skanlar (Direktor / HR), yengil moliya qatorlari, qaytgan to'lov eslatmasi, o'chirishdagi qarz, «O'chirilganlar».
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-amallar.cjs
const E = require('../lib/common.cjs'); const { session, ids, OUT, q } = E; const fs = require('fs'); fs.mkdirSync(OUT, { recursive: true });
const asUser = (uid, sql) => q(`begin; select set_config('request.jwt.claims', '{"sub":"${uid}","role":"authenticated"}', true); set local role authenticated; ${sql}; commit;`).split('\n').pop();
const res = []; const ok = (n, c, x) => { res.push(!!c); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
const errs = [], sp = s => String(s).replace(/[\s\u00a0\u202f]+/g, ' '), HR = 'u_hr_ba';
(async () => {
  const b = await E.launch();
  try {
  const today = q('select app.fin_today()'), ym = today.slice(0, 7), dd = today.slice(8, 10), other = dd === '03' ? '04' : '03';
  q(`insert into public.users (id, email, name, role, status, verified, "extraRoles") values ('${HR}', 'hr.ba@example.org', 'Sinov Kadrlar', 'hr', 'active', true, '[]')`);
  const cam = q(`update public.staff set "cameraId" = '7701' where id = (select id from public.staff order by id limit 1) returning name`).split('\n')[0];
  q(`insert into public.staff_checkins_hold (id, "personId", name, status, ts, day, reason) values ('h_a', '7701', 'T', 'in', '2026-01-05T08:02:00+05:00', '2026-01-05', 'old'), ('h_b', '9909', 'Notanish', 'in', '2031-01-05T08:02:00+05:00', '2031-01-05', 'future')`);
  q(`begin; set local session_replication_role = replica; insert into public.payments (id, "studentId", provider, amount, status, "createdAt", "reversedAt", raw) values ('click_ba', 'X', 'click', 450000, 'reversed', now(), now(), '{"needsManualReverse":true}'); commit`);
  async function login(uid) {
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: { width: 1440, height: 900 } });
    await ctx.addInitScript(([k, v]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', 'v2'); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, q(`select email from public.users where id='${uid}'`), { displayName: 'SINOV' }))]);
    const pg = await ctx.newPage(), dialogs = [], reqs = [], S = { yes: () => true };
    pg.on('pageerror', e => errs.push(String(e.stack || e.message).slice(0, 300)));
    pg.on('request', r => { const m = /\/rest\/v1\/([\w/]+)/.exec(r.url()); if (m) reqs.push(r.method() + ' ' + m[1]); });
    pg.on('dialog', d => { dialogs.push(d.message()); (S.yes(d.message()) ? d.accept() : d.dismiss()).catch(() => {}); });
    await pg.goto(E.BASE + '/admin.html'); await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 }); await pg.waitForTimeout(500);
    const tab = async (k, wait) => { await pg.waitForSelector(`#tabs button[data-tab="${k}"]`, { state: 'attached', timeout: 15000 }); reqs.length = 0; await pg.$eval(`#tabs button[data-tab="${k}"]`, x => x.click()); if (wait) await pg.waitForSelector(wait, { timeout: 20000 }); await pg.waitForTimeout(400); };
    const txt = async s => sp(await pg.$eval(s, e => e.innerText).catch(() => '')), toast = async () => sp((await pg.$$eval('.toast', a => a.map(x => x.textContent))).join(' | '));
    return Object.assign(S, { ctx, pg, dialogs, reqs, tab, txt, toast, n: x => reqs.filter(r => r === x).length });
  }
  const d = await login(ids.R_DIR), p = d.pg;

  // ---- bosh sahifa: qaytgan to'lov eslatmasi
  await p.waitForSelector('#dv2-mrev', { timeout: 20000 }).catch(() => {});
  ok('bosh sahifa: tuzatilmagan qaytgan to‘lov eslatmasi', /qaytargan 1 ta to‘lov \(450 000 so‘m\)/.test(await d.txt('#dv2-mrev')), await d.txt('#dv2-k-pay'));

  // ---- davomat: ekran ochiq turganda boshqa xodim boshqa kunni belgiladi — yo'qolmaydi
  await d.tab('attendance', '#att-class'); await p.fill('#att-date', today); await p.dispatchEvent('#att-date', 'change'); await p.selectOption('#att-class', 'uz-4-A'); await p.waitForSelector('#att-save', { timeout: 15000 });
  const rows = await p.$$eval('#att-list .att-row', a => a.map(x => x.dataset.sid)), one = rows[0];
  asUser(ids.R_TCH, `select public.attendance_mark_day('uz-4-A', '${ym}', '${other}', '[{"sid":"${one}","s":"late","touched":true}]')::text`);
  await p.$eval(`#att-list .att-row[data-sid="${one}"] [data-s="absent"]`, x => x.click()); d.reqs.length = 0; await p.click('#att-save'); await p.waitForTimeout(900);
  const days = JSON.parse(q(`select days from public.attendance where id='${one}__${ym}'`) || '{}');
  ok('davomat bitta amalda saqlandi, boshqa xodimning kuni joyida', days[dd] === 'absent' && days[other] === 'late', days);
  ok('butun sinf saqlandi: bitta so‘rov, jadvalga alohida yozuv yo‘q', q(`select count(*) from public.attendance where month='${ym}' and days ? '${dd}' and "studentId" in (${rows.map(r => `'${r}'`)})`) === String(rows.length) && d.n('POST rpc/attendance_mark_day') === 1 && d.n('POST attendance') === 0, d.reqs);
  ok('ekranda: saqlangan', await p.$eval('#att-saved-st', e => e.dataset.st) === 'all' && /Davomat saqlandi/.test(await d.toast()), await d.toast());

  // ---- narx jadvali
  await d.tab('pricetable', '#pt-save'); const keys = await p.$$eval('.pt-amt', a => a.map(x => x.dataset.key)); ok('narx jadvalida qatorlar bor', keys.length > 1, keys);
  for (const [i, v] of [[0, '3 100 000'], [1, '3 200 000']]) await p.fill(`.pt-amt[data-key="${keys[i]}"]`, v);
  d.reqs.length = 0; await p.click('#pt-save'); await p.waitForTimeout(900);
  ok('narxlar bitta amalda yozildi', q(`select string_agg(trim_scale(amount)::text, ',' order by amount) from public.price_table where id in ('${keys[0]}','${keys[1]}')`) === '3100000,3200000' && d.n('POST rpc/price_table_save') === 1 && d.n('POST price_table') === 0, [d.reqs, await d.toast()]);

  // ---- sinf rahbari
  if (q(`select count(*) from public.classes`) === '0') q(`insert into public.classes (id, grade, letter, lang, "order") values ('ba4a', 4, 'A', 'uz', 1)`);
  const r = asUser(ids.R_DIR, `select public.class_supervisor_set('uz-4-A', null, '${ids.R_TCH}')::text`);
  const sup = () => q(`select coalesce(string_agg(id, ',' order by id), '') from public.users where "homeroomClasses" ? 'uz-4-A'`); ok('boshlang‘ich rahbar — o‘qituvchi', sup() === ids.R_TCH, [r, sup()]);
  await d.tab('classes', '#col-card [data-edit]'); const cid = q(`select id from public.classes where grade=4 and letter='A' and lang='uz' limit 1`);
  await p.click(`#col-card [data-edit="${cid}"]`); await p.waitForSelector('#modal [name="supervisorUid"]', { timeout: 15000 }); await p.waitForFunction(u => [...document.querySelectorAll('#modal [name="supervisorUid"] option')].some(o => o.value === u), ids.R_KUR, { timeout: 15000 });
  await p.selectOption('#modal [name="supervisorUid"]', ids.R_KUR); d.reqs.length = 0; await p.click('#modal button[type="submit"], #modal #m-save'); await p.waitForTimeout(1200);
  ok('sinf rahbari almashdi: bitta amal, eski rahbardan olindi', sup() === ids.R_KUR && d.n('POST rpc/class_supervisor_set') === 1 && d.n('POST users') === 0, [sup(), d.reqs, await d.toast()]);

  // ---- vaqti shubhali skanlar
  await d.tab('staffatt', '#sa-hold-card'); let t = await d.txt('#sa-hold-card');
  ok('shubhali skanlar: kim, terminal vaqti, serverga kelgan vaqt, sabab', t.includes(cam) && /05\.01\.2026 08:02/.test(t) && /juda eski/.test(t) && /Notanish/.test(t) && /kelajakda/.test(t) && t.includes(today.split('-').reverse().join('.')), t);
  const hr = await login(HR); await hr.tab('staffatt', '#sa-hold-card'); ok('HR ro‘yxatni ko‘radi, qaror tugmasi yo‘q', /Direktor ko‘rib chiqadi/.test(await hr.txt('#sa-hold-card')) && !(await hr.pg.$('[data-hold-ok]')) && !(await hr.pg.$('#sa-hold-allok')), await hr.txt('#sa-hold-card')); await hr.ctx.close();
  await p.click('[data-hold-ok="h_a"]'); await p.waitForTimeout(900);
  ok('qabul qilindi — davomatga yozildi', q(`select day || ' ' || "personId" from public.staff_checkins where id='h_a'`) === '2026-01-05 7701' && /davomatga yozilsinmi/.test(d.dialogs.join('\n')), d.dialogs);
  await p.click('[data-hold-no="h_b"]'); await p.waitForTimeout(900);
  ok('rad etildi — yozilmadi, ro‘yxat bo‘shadi', q(`select decision from public.staff_checkins_hold where id='h_b'`) === 'rejected' && q(`select count(*) from public.staff_checkins where id='h_b'`) === '0' && !(await p.$('#sa-hold-card')), await d.txt('#sa-hold'));

  // ---- moliya ekranlari: yengil qatorlar, butun jadval o'qilmaydi
  const lite = (n, nm) => ok(`${nm}: yengil qatorlar (${n} so‘rov), butun faktura / to‘lov jadvali o‘qilmaydi`, d.n('POST rpc/fin_rows_lite') === n && d.n('GET invoices') === 0 && (nm !== 'Moliya' || d.n('GET payments') === 0), d.reqs);
  await d.tab('finance', '.fin-kpis'); lite(2, 'Moliya'); await d.tab('accounting', '.acc-kpis'); lite(2, 'Buxgalteriya'); await d.tab('archive', '#ar-list'); await p.waitForTimeout(500); lite(1, 'Arxiv');

  // ---- o'chirish: qarz aytiladi; «O'chirilganlar» — faqat ko'rish
  const sid = q(`select "studentId" from public.students where id = "studentId" and coalesce("payStatus", '') in ('', 'faol') order by id limit 1`);
  q(`begin; set local session_replication_role = replica; delete from public.invoices where "studentId" = '${sid}'; insert into public.invoices (id, "studentId", month, amount, "paidAmount", status) values ('${sid}__2026-01', '${sid}', '2026-01', 2000000, 750000, 'partial'); commit`);
  d.dialogs.length = 0; d.yes = m => !/TARIX bor/.test(m); await d.tab('students', '#cls-groups [data-del]'); await p.evaluate(x => { [...document.querySelectorAll('#cls-groups [data-del]')].find(e => e.dataset.del === x).click(); }, sid); await p.waitForTimeout(900);
  ok('o‘quvchini o‘chirish: to‘lanmagan qarz summasi aytiladi; «Yo‘q» — o‘chirilmadi', d.dialogs.some(m => sp(m).includes('TO‘LANMAGAN QARZ 1 250 000 so‘m')) && q(`select count(*) from public.students where "studentId"='${sid}'`) === '1', [sid, d.dialogs]); d.yes = () => true;
  q(`insert into public.olympiads (id, "studentName", name, subject) values ('ba_o', 'Sinov Bola', 'Tuman', 'Matematika')`); asUser(ids.R_DIR, `delete from public.olympiads where id='ba_o'`);
  await d.tab('students', '#stu-trash'); await p.click('#stu-trash'); await p.waitForSelector('#ds-tbl'); await p.selectOption('#ds-tbl', 'olympiads'); await p.waitForTimeout(700); t = await d.txt('#ds-list');
  ok('«O‘chirilganlar»: olimpiada yozuvi ko‘rinadi, tiklash tugmasi yo‘q', /Sinov Bola/.test(t) && /Tuman · Matematika/.test(t) && /Sinov Direktor/.test(t) && !(await p.$('[data-dsres]')), t);
  ok('sahifa xatosi yo‘q', !errs.length, errs);
  } catch (e) { res.push(false); console.log('XATO ' + (e.stack || e)); } finally { await b.close(); }
  console.log(`JAMI: ${res.filter(Boolean).length} / ${res.length}`); process.exit(res.every(Boolean) ? 0 : 1);
})();
