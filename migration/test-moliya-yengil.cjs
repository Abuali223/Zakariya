#!/usr/bin/env node
// =====================================================================
// test-moliya-yengil.cjs — Moliya, Buxgalteriya (chop etiladigan hisoboti bilan), Arxiv va «Moliya tekshiruvi» ekranlari faktura / to'lovlarni
//   public.fin_rows_lite orqali (yengil) olganda ham, avvalgidek butun jadvalni o'qiganda ham AYNAN bir xil chizilishi shart — har raqam va har
//   qator (HTML to'liq solishtiriladi). admin.html moduli o'zgartirilmasdan ishlaydi (tests/panel-stend.mjs); qatorlar — bazadan, har rolning O'Z
//   huquqi bilan (RLS; buxgalter — *_acc ko'rinishlari), vaqtlar — sb/ qatlamidagi kabi o'ralgan. Ma'lumot: ~900 faktura, ~1100 to'lov va
//   ularga mos avans, qaytarish, xarajat, maosh — tasodifiy va chegaraviy (noto'g'ri oy, NULL holat, NaN, o'chirilgan o'quvchi, matnli belgi).
//   Ishlatish:  PSQL_CMD="psql -h <host> -U postgres" node migration/test-moliya-yengil.cjs <kanonik zanjir qurilgan baza>
//   Hammasi bitta tranzaksiyada, oxirida ROLLBACK — bazada hech narsa qolmaydi.
// =====================================================================
'use strict';
const fs = require('fs'), path = require('path'), cp = require('child_process'), DB = process.argv[2];
if (!DB) { console.error('baza nomi kerak'); process.exit(2); }
const PSQL = (process.env.PSQL_CMD || 'psql').split(/\s+/).filter(Boolean), N = Number(process.env.KOP || 1);   // KOP=20 — hajm o'lchovi uchun
let seed = 20261229; const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648, pick = a => a[Math.floor(rnd() * a.length)], I = n => Math.floor(rnd() * n);
const iso = t => new Date(t).toISOString(), now = Date.now(), DAY = 864e5, tk = t => iso(t + 5 * 36e5), mon = k => { const d = new Date(tk(now).slice(0, 7) + '-01T00:00:00Z'); d.setUTCMonth(d.getUTCMonth() - k); return d.toISOString().slice(0, 7); };
const S = Array.from({ length: 80 }, (_, i) => ({ id: i % 9 ? 'ML-' + (8000 + i) : 'mldoc' + i, studentId: 'ML-' + (8000 + i), name: i % 13 ? 'Sinov ' + i : 'Sinov <b>' + i, grade: i % 12, classLetter: pick(['A', 'B', 'IT']), lang: pick(['uz', 'ru']),
  payStatus: i % 4 ? 'faol' : 'chiqdi', exitReason: i % 4 ? null : pick(['bitirdi', 'kochdi']), exitAt: i % 4 ? null : tk(now - I(200) * DAY).slice(0, 10), order: i }));
const sid = () => { const s = pick(S); return rnd() < 0.05 ? 'ML-YOQ' + I(5) : (rnd() < 0.04 ? null : (rnd() < 0.05 ? s.id : s.studentId)); };
const inv = Array.from({ length: 900 * N }, (_, i) => { const a = pick([0, 1000000, 2500000, 2900000.5, 1500000, null, 3100000]); return { id: 'ml_i' + i, studentId: sid(), studentName: pick(['Eski ism', null, 'Sinov & <i>']), classKey: pick(['uz-4-A', 'ru-7-B', '', null]),
  month: rnd() < 0.93 ? mon(I(12) - 1) : pick(['2026-1', 'abc', '', null, '2025-99']), amount: a, paidAmount: pick([0, null, a, a, a && a / 2, 100, 'NaN']), status: pick(['paid', 'paid', 'partial', 'pending', 'canceled', 'reversed', null, '', 'boshqa']) }; });
const pay = Array.from({ length: 1100 * N }, (_, i) => { const c = now - I(150) * DAY - I(864e5), d = tk(c).slice(0, 10); return { id: pick(['man_', 'click_']) + 'ml' + i + (rnd() < 0.08 ? ':s:x' : ''), studentId: rnd() < 0.08 ? null : sid(),
  provider: pick(['cash', 'cash', 'click', 'uzum', 'bank', 'terminal', 'reattr', 'offset', 'payme', '', null]), amount: pick([0, 100, 700000, 2900000, 1500000.5, null, 'NaN']), status: pick(['applied', 'applied', 'paid', 'confirmed', 'unmatched', 'split', 'pending', 'canceled', 'reversed', 'refunded', 'failed', null]),
  payerName: pick([null, 'To‘lovchi <u>', 'ism']), createdAt: iso(c), receivedAt: rnd() < 0.5 ? null : iso(c + I(2 * DAY)), reversedAt: rnd() < 0.25 ? iso(c + I(40 * DAY)) : null,
  raw: rnd() < 0.4 ? null : pick([{ manual: true, date: tk(c - I(45) * DAY).slice(0, 10) }, { manual: true, date: 'xato' }, { manual: false, date: d }, { manual: 1, date: 5 }, { date: d, x: 'y'.repeat(300) }, 'matn', []]) }; });
const cr = S.filter((_, i) => i % 5 === 0).map(s => ({ id: s.studentId, studentId: s.studentId, credit: pick([0, 80000, 500000]) }));
const exp = Array.from({ length: 60 }, (_, i) => ({ id: 'ml_e' + i, date: tk(now - I(150) * DAY).slice(0, 10), category: pick(['Maosh', 'Bank', 'Ijara', 'Boshqa']), amount: 1000 * I(5000), note: 'n' }));
const ref = Array.from({ length: 25 }, (_, i) => ({ id: 'ml_r' + i, target: pick(['invoice', 'credit', 'payment']), studentId: sid(), amount: 1000 * (1 + I(900)), month: mon(I(5)), createdAt: iso(now - I(100) * DAY) }));
const sal = Array.from({ length: 30 }, (_, i) => ({ id: 'ml_s' + i, teacherId: 'MT-' + (i % 8), teacherName: 'Ustoz ' + (i % 8), month: mon(I(4)), gross: 5000000, net: 4000000, paid: pick([null, 2000000]), method: pick([null, 'card', 'offset']), date: tk(now).slice(0, 10) }));
const T0 = { students: S, invoices: inv, payments: pay, student_credit: cr, expenses: exp, refunds: ref, salary_payments: sal };
const ROLES = [['director', 'ml-dir'], ['finance_mgr', 'ml-mm'], ['accountant', 'ml-bux'], ['zavuch', 'ml-zav'], ['reception', 'ml-qab']];
const READ = ['invoices', 'payments', 'refunds', 'salary_payments', 'student_credit', 'expenses', 'staff_advances', 'credit_ledger', 'applied_payments', 'students', 'fin_exp_docs', 'users', 'teachers', 'staff'], ACC = { invoices: 1, payments: 1, refunds: 1, salary_payments: 1 };
const q = s => s.replace(/'/g, "''"), put = (t, rows) => `insert into public.${t} (${Object.keys(rows[0]).map(k => `"${k}"`).join(', ')}) select ${Object.keys(rows[0]).map(k => `x."${k}"`).join(', ')} from jsonb_populate_recordset(null::public.${t}, '${q(JSON.stringify(rows))}'::jsonb) x;`;
const sql = `\\set ON_ERROR_STOP on
begin;
set local client_min_messages = warning;
set local iqror.migrating = '1';
do $$ declare r record; begin   -- tasodifiy qatorlar yangi cheklovlardan oldingi (eski) ma'lumotni ham taqlid qiladi
  for r in select conrelid::regclass::text t, conname from pg_constraint where contype = 'c' and conrelid in ('public.invoices'::regclass, 'public.payments'::regclass, 'public.expenses'::regclass, 'public.refunds'::regclass, 'public.salary_payments'::regclass) loop
    execute format('alter table %s drop constraint %I', r.t, r.conname); end loop; end $$;
drop index if exists public.invoices_student_month_uq;
set local session_replication_role = replica;
${Object.entries(T0).map(([t, r]) => put(t, r)).join('\n')}
${ROLES.map(([r, u]) => `insert into public.users (id, email, role, status) values ('${u}', '${u}@example.org', '${r}', 'active') on conflict (id) do nothing;`).join('\n')}
set local session_replication_role = origin;
set local time zone 'UTC';
${ROLES.map(([r, u]) => `set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"${u}","role":"authenticated"}', true) \\g /dev/null
${READ.concat(['students_billing']).map(t => { const v = r === 'accountant' && ACC[t] ? t + '_acc' : t; return `savepoint a; \\set ON_ERROR_STOP off
select 'T|${r}|${v}|' || coalesce(json_agg(row_to_json(x) order by x.id), '[]') from public.${v} x;
rollback to a; \\set ON_ERROR_STOP on`; }).join('\n')}
${['invoices', 'payments'].map(t => `savepoint a; \\set ON_ERROR_STOP off
select 'L|${r}|${t}|' || public.fin_rows_lite('${t}')::text;
rollback to a; \\set ON_ERROR_STOP on`).join('\n')}
reset role;`).join('\n')}
rollback;
`;
const out = cp.spawnSync(PSQL[0], [...PSQL.slice(1), '-X', '-q', '-At', '-d', DB], { input: sql, encoding: 'utf8', maxBuffer: 1 << 30 });
if (out.status) { console.error('FAIL sinov ma’lumoti qo‘yilmadi:\n' + out.stderr.slice(-1500)); process.exit(2); }
const D = {}, L = {}, B = {}; for (const l of out.stdout.split('\n')) { const m = /^([TL])\|(\w+)\|(\w+)\|/.exec(l); if (!m) continue; const j = l.slice(m[0].length); ((m[1] === 'T' ? D : L)[m[2]] ||= {})[m[3]] = j; (B[m[2]] ||= {})[m[1] + m[3]] = Buffer.byteLength(j); }
const W = new Function(/function wrapVal\(v\) \{[\s\S]*?\n\}\nfunction wrapRow\(row\) \{[^\n]*\}/.exec(fs.readFileSync(path.join(__dirname, '../sb/firebase-firestore.js'), 'utf8'))[0] + 'return wrapRow;')();
let pass = 0, fail = 0; const ok = (n, c, x) => { c ? pass++ : fail++; console.log((c ? '  ' : 'FAIL ') + n + (c ? '' : ' → ' + x)); };
(async () => {
  const { boot, sleep } = await import('../tests/panel-stend.mjs');
  const MONTHS = [mon(0), mon(1), mon(4)];
  const SCREENS = {
    Moliya: async (P, m) => { await P.ev('renderFinance')(); P.$('#fin-month').value = m; await P.$('#fin-month').fire('change'); return P.$('#fin-body').innerHTML; },
    Buxgalteriya: async (P, m) => { P.ev('window').__h = []; P.ev('printHTML=h=>{ window.__h.push(h); }'); await P.ev('renderAccounting')(); P.$('#ac-month').value = m; await P.$('#ac-month').fire('change'); const b = P.$('#ac-print') || P.$('#ac-report'); if (b) await b.fire('click'); return P.$('#ac-body').innerHTML + '\n=====\n' + P.ev('window').__h.join('\n'); },
    Arxiv: async P => { await P.ev('renderArchive')({}); await sleep(30); return P.$('#ar-sum').innerHTML + P.$('#ar-list').innerHTML; },
    'Moliya tekshiruvi': async P => { P.$('#modal'); await P.ev('openFinanceAudit')(); return P.$('#fa-body').innerHTML; } };
  const WHO = { Moliya: ['director', 'finance_mgr'], Buxgalteriya: ['director', 'finance_mgr', 'accountant'], Arxiv: ['director', 'zavuch', 'reception'], 'Moliya tekshiruvi': ['director'] };
  for (const [scr, draw] of Object.entries(SCREENS)) for (const role of WHO[scr]) for (const m of /^(Moliya|Buxgalteriya)$/.test(scr) ? MONTHS : ['']) {
    const T = {}; for (const [t, j] of Object.entries(D[role] || {})) T[t] = JSON.parse(j).map(W);
    const lite = { fin_rows_lite: async p => { if (!(L[role] || {})[p.p_table]) throw Object.assign(new Error('Ruxsat yo‘q'), { code: '42501' }); return JSON.parse(L[role][p.p_table]); } };
    const P1 = boot({ T, role }), P2 = boot({ T, role, rpc: lite }), h1 = await draw(P1, m), h2 = await draw(P2, m), big = P => P.log.filter(l => /^(invoices|payments)(_acc)?$/.test(l.t || '')).length;
    let i = 0; while (i < h1.length && h1[i] === h2[i]) i++;
    ok(`${scr} · ${role}${m ? ' · ' + m : ''}: bir xil (${h1.length} belgi)`, h1 === h2 && h1.length > 400 && big(P1) > 0 && big(P2) === 0 && !/Xatolik|o'qib bo'lmadi|o‘qilmadi/.test(h2), `${i}-belgida farq: «${h1.slice(Math.max(0, i - 60), i + 80)}» ↔ «${h2.slice(Math.max(0, i - 60), i + 80)}»; jadval o'qishi ${big(P1)} / ${big(P2)}`);
  }
  const b = B.director, kb = x => Math.round(x / 1024) + ' KB', pg = t => Math.floor(JSON.parse(D.director[t]).length / 1000) + 1;
  console.log(`  hajm (Direktor, faktura + to'lov): avval ${kb(b.Tinvoices + b.Tpayments)}, ${pg('invoices') + pg('payments')} so'rov → hozir ${kb(b.Linvoices + b.Lpayments)}, 2 so'rov`);
  ok('yengil javob kichikroq', b.Linvoices + b.Lpayments < (b.Tinvoices + b.Tpayments) / 2, '');
  console.log(`fin_rows_lite ↔ butun jadval: ${pass} / ${pass + fail}`); process.exit(fail ? 1 : 0);
})().catch(e => { console.error('SINOV XATOSI:', e && (e.stack || e.message)); process.exit(2); });
