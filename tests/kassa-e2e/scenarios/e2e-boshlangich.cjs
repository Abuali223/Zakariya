// LOCAL ONLY (lokal stend — tests/kassa-e2e/README.md; sintetik ma'lumot, «--dev» zanjiri): «Bosh kitob» → «Boshlang‘ich qoldiq» varag'i (F4.4).
//   Moliya menejeri faqat ko'radi; buxgalter suratdan tuzadi, qator va nazorat raqamlarini kiritadi (xato kiritilsa — tushunarli xabar), tasdiqlay
//   olmaydi; Direktor tasdiqlaydi va bekor qiladi. Bosh kitob yozuvlari va 0000 = 0 bazada tekshiriladi. Telefon (390 px) — varaq ochiladi.
//   Yangi stend bilan (bash stand.sh reset dev):  node scenarios/e2e-boshlangich.cjs
const E = require('../lib/common.cjs'); const { session, ids, OUT, q } = E; const fs = require('fs'); fs.mkdirSync(OUT, { recursive: true });
const asUser = (uid, sql) => q(`begin; select set_config('request.jwt.claims', '{"sub":"${uid}","role":"authenticated"}', true); set local role authenticated; ${sql}; commit;`).split('\n').pop();
const res = []; const ok = (n, c, x) => { res.push(!!c); console.log((c ? 'PASS ' : 'FAIL ') + n + (c ? '' : '  ' + JSON.stringify(x === undefined ? null : x).slice(0, 900))); };
const errs = [], sp = s => String(s).replace(/[\s\u00a0\u202f]+/g, ' '), BUX = 'u_bux_op';
const clock = t => q(`insert into app.fin_clock (id, t) values (1, '${t}') on conflict (id) do update set t = excluded.t`);
(async () => {
  const b = await E.launch();
  try {
  clock('2027-01-04 08:30+05');
  q(`insert into public.users (id, email, name, role, status, verified, "extraRoles") values ('${BUX}', 'bux.op@example.org', 'Sinov Buxgalter', 'accountant', 'active', true, '[]') on conflict (id) do nothing`);
  asUser(ids.R_DIR, `select public.fin_org_set('{"nameUz":"SINOV MAKTAB","kassaGoLive":"2027-01-04"}'::jsonb)::text`);
  asUser(ids.R_DIR, `select public.kassa_opening_set('{"amount":1000000,"startDay":"2027-01-04"}'::jsonb)::text`);
  const st = () => JSON.parse(asUser(ids.R_DIR, 'select public.fin_gl_opening_state()::text'));
  async function login(uid, vp) {
    const ctx = await b.newContext({ timezoneId: 'Asia/Tashkent', viewport: vp || { width: 1440, height: 900 }, acceptDownloads: true });
    await ctx.addInitScript(([k, v]) => { try { if (!localStorage.getItem(k)) localStorage.setItem(k, v); localStorage.setItem('iqror_ui', 'v2'); localStorage.setItem('iqror-enroll-seen', String(Date.now() + 864e5 * 365)); } catch (e) {} },
      ['sb-127-auth-token', JSON.stringify(session(uid, q(`select email from public.users where id='${uid}'`), { displayName: 'SINOV' }))]);
    const pg = await ctx.newPage(), dialogs = [], answers = [];
    pg.on('pageerror', e => errs.push(String(e.stack || e.message).slice(0, 300)));
    pg.on('dialog', d => { dialogs.push(d.type() + ': ' + d.message()); d.accept(d.type() === 'prompt' ? (answers.shift() || '') : undefined).catch(() => {}); });
    await pg.goto(E.BASE + '/admin.html');
    await pg.waitForFunction(() => document.querySelectorAll('#tabs button[data-tab]').length > 0, null, { timeout: 30000 }); await pg.waitForTimeout(500);
    const idle = async () => { await pg.waitForFunction(() => document.querySelector('#gl-body') && !document.querySelector('#gl-body .loading') && document.querySelector('#gl-body').children.length > 0, null, { timeout: 15000 }); await pg.waitForTimeout(200); };
    await pg.$eval('#tabs button[data-tab="accounting"]', x => x.click()); await pg.waitForSelector('#ac-gl', { timeout: 15000 }); await pg.click('#ac-gl'); await pg.waitForSelector('#gl-tabs');
    await idle(); await pg.click('#gl-tabs [data-tab="opening"]'); await idle();
    const body = async () => sp(await pg.$eval('#gl-body', e => e.innerText)), has = async s => !!(await pg.$(s));
    const set = (sel, v) => pg.$eval(sel, (e, v) => { e.value = v; e.dispatchEvent(new Event('input', { bubbles: true })); }, v);
    const toast = async () => sp((await pg.$$eval('.toast', a => a.map(x => x.textContent))).join(' | '));
    const press = async sel => { await pg.click(sel); await pg.waitForTimeout(700); await idle(); };
    return { ctx, pg, dialogs, answers, idle, body, has, set, toast, press };
  }
  const bx = await login(BUX);
  let t = await bx.body();
  ok('surat yo‘q: tushunarli yozuv, «tuzish» tugmasi yo‘q', /surati hali olinmagan/.test(t) && /31\.12\.2026/.test(t) && !(await bx.has('#gl-obuild')), t);
  const snap = asUser(ids.R_DIR, `select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true,"note":"Sinov: boshlangich qoldiq"}') ->> 'lockedThrough'`);
  ok('Direktor suratni davrni yopib oldi', snap === '2026-12-31', snap);
  await bx.press('#gl-load'); await bx.press('#gl-obuild'); t = await bx.body();
  ok('buxgalter suratdan tuzdi: hisobvaraqlar, qolgan ishlar; tasdiqlash tugmasi yo‘q', /5010/.test(t) && /buxgalter dasturidagi qoldiq kiritilmagan/.test(t) && !(await bx.has('#gl-oappr')) && !(await bx.has('#gl-ovoid')), t.slice(0, 700));
  ok('muammo matnlari kodsiz, o‘zbekcha', !/control_missing|not_locked|unbalanced/.test(t), t.slice(0, 700));
  // nazorat raqamlari = dastur hisobi; ustav — buxgalter qatori (yetishmayotgan tomon)
  const fill = async k => { const c = st().opening.check; const rows = c.accounts; for (let i = 0; i < rows.length; i++) { const v = Number(rows[i].total);
      await k.set(`[data-oc="${i}"][data-f="amount"]`, String(Math.abs(v))); await k.set(`select[data-oc="${i}"][data-f="side"]`, v < 0 ? 'K' : 'D'); } return Number(c.debit) - Number(c.credit); };
  await bx.set('[data-oc="0"][data-f="amount"]', '12abc'); await bx.pg.click('#gl-osave'); await bx.pg.waitForTimeout(300);
  ok('noto‘g‘ri summa — xabar, bazaga yozilmadi', /nazorat raqami noto‘g‘ri/.test(await bx.toast()) && st().opening.rev === 1, await bx.toast());
  const diff = await fill(bx);
  await bx.pg.click('#gl-oadd'); await bx.pg.waitForTimeout(150);
  await bx.set('[data-ol="0"][data-f="account"]', '8330'); await bx.set('[data-ol="0"][data-f="amount"]', String(Math.abs(diff))); await bx.set('select[data-ol="0"][data-f="side"]', diff > 0 ? 'K' : 'D'); await bx.set('[data-ol="0"][data-f="note"]', 'Ustav — sinov');
  ok('saqlanmagan o‘zgarish ogohlantirishi ko‘rinadi', await bx.pg.$eval('#gl-odirty', e => e.style.display !== 'none'));
  await bx.press('#gl-osave'); t = await bx.body();
  const c1 = st().opening.check;
  ok('saqlandi: nazorat mos, debet = kredit', c1.accounts.filter(a => a.required).every(a => a.ok) && Number(c1.debit) === Number(c1.credit) && /✓ teng/.test(t), c1.reasons);
  ok('tayyor — Direktor tasdig‘ini kutmoqda', c1.ready && /Tayyor — Direktor tasdig‘ini kutmoqda/.test(t), [c1.reasons, st().opening.problems.filter(p => p.level === 'error')]);
  // Moliya menejeri: ko'radi, tugma yo'q
  const fm = await login(ids.R_MOL); t = await fm.body();
  ok('Moliya menejeri: jadval ko‘rinadi, tuzish / saqlash / tasdiqlash / bekor qilish yo‘q', /8330/.test(t) && !(await fm.has('#gl-obuild')) && !(await fm.has('#gl-osave')) && !(await fm.has('#gl-oappr')) && !(await fm.has('#gl-ovoid')) && !(await fm.has('[data-oc]')), t.slice(0, 500));
  await fm.ctx.close();
  // Direktor
  const d = await login(ids.R_DIR);
  await d.pg.click('[data-ol-show="5010"]'); await d.pg.waitForTimeout(200);
  ok('hisobvaraq qatorlari ochiladi (manbasi bilan)', /5010 — qatorlar/.test(sp(await d.pg.$eval('#gl-doc', e => e.innerText))) && /dastur/.test(await d.pg.$eval('#gl-doc', e => e.innerText)));
  await d.set('#gl-onote', 'x'); ok('saqlanmagan o‘zgarish bilan tasdiqlab bo‘lmaydi', await d.pg.$eval('#gl-oappr', e => e.disabled));
  d.dialogs.length = 0; await d.pg.click('#gl-tabs [data-tab="osv"]'); await d.pg.waitForTimeout(300);
  ok('varaqdan chiqishda saqlanmagan o‘zgarish so‘raladi', d.dialogs.some(x => /saqlanmagan/.test(x)), d.dialogs);
  await d.idle(); await d.pg.click('#gl-tabs [data-tab="opening"]'); await d.idle(); d.dialogs.length = 0;
  await d.press('#gl-oappr'); t = await d.body();
  const bk = () => q(`select coalesce(sum(debit - credit) filter (where account = '0000'), 0) || '/' || count(distinct "entryId") filter (where account = '5010') from public.gl_lines`).split('/').map(Number);
  ok('Direktor tasdiqladi: so‘rovda summalar bor, holat «Tasdiqlangan», bosh kitobda yozuv, 0000 = 0', d.dialogs.some(x => /tasdiqlansinmi/.test(x) && /Debet:/.test(x)) && /Tasdiqlangan — /.test(t) && st().opening.status === 'approved' && bk()[0] === 0 && bk()[1] === 1, [d.dialogs, t.slice(0, 200), bk()]);
  ok('tasdiqlangach tahrir yo‘q', !(await d.has('#gl-obuild')) && !(await d.has('#gl-osave')) && !(await d.has('[data-oc]')));
  d.answers.push('xa'); await d.pg.click('#gl-ovoid'); await d.pg.waitForTimeout(300);
  ok('qisqa sabab — rad', st().opening.status === 'approved' && /kamida 5 belgi/.test(await d.toast()), await d.toast());
  d.answers.push('Sinov: bank qoldig‘i xato'); await d.press('#gl-ovoid'); t = await d.body();
  ok('bekor qilindi: storno yozildi, sabab ko‘rinadi, qaytadan tuzish mumkin', st().opening.status === 'void' && /Bekor qilingan — Sinov: bank/.test(t) && await d.has('#gl-obuild') && bk()[1] === 2, [t.slice(0, 300), bk()]);
  await d.ctx.close(); await bx.ctx.close();
  const ph = await login(BUX, { width: 390, height: 844 }); await ph.press('#gl-obuild');
  ok('telefon: varaq ochiladi va tuziladi', /Tuzilmoqda/.test(await ph.body()) && await ph.has('#gl-osave')); await ph.pg.screenshot({ path: `${OUT}/op-390.png` }).catch(() => {});
  ok('sahifa xatolari yo‘q', errs.length === 0, errs);
  } finally { q(`delete from app.fin_clock where id = 1`); }
  await b.close(); console.log(`JAMI: ${res.filter(Boolean).length}/${res.length} o'tdi`); process.exit(res.every(Boolean) ? 0 : 1);
})().catch(e => { try { q(`delete from app.fin_clock where id = 1`); } catch (_) {} console.error('XATO', e); process.exit(1); });
