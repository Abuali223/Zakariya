// migration/test-chain-load.cjs — migratsiya zanjiri OCHIQ sahifalar ustidan qo'llanganda (har deploy) foydalanuvchi amali uzilmasligi.
//   Parallel seanslar (to'lov, onlayn to'lov, davomat, chat, kabinet, bosh sahifa, uzoq tranzaksiya) to'xtovsiz ishlab turganda zanjir
//   (chain.sh oqimi) bir necha marta qo'llanadi. Kutilgani: birorta foydalanuvchi tranzaksiyasi xato bilan tugamaydi (faqat kutadi),
//   zanjir o'zi ham o'tadi, yozilgan to'lovlar soni = muvaffaqiyatli javoblar soni. Eng uzun kutish chiqariladi.
//   FAQAT lokal sinov bazasi (urug'li: tests/kassa-e2e/stand.sh build):
//     PGHOST=… PGPORT=… PGUSER=postgres node migration/test-chain-load.cjs <baza> [necha marta=3] [--ids <ids.json>] [--sql <tayyor zanjir>] [--max-ms N] [--gap 0.1 — og'irroq yuklama]
//   Chiqish kodi: 0 — hammasi joyida; 1 — FAIL bor.
'use strict';
const { spawn, spawnSync } = require('child_process');
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const A = process.argv.slice(2), opt = (n, d) => { const i = A.indexOf(n); return i < 0 ? d : A.splice(i, 2)[1]; };
const IDS = opt('--ids', path.join(__dirname, '../tests/kassa-e2e/local/ids.json')), SQLF = opt('--sql', ''), MAXMS = Number(opt('--max-ms', 8000)), GAP = Number(opt('--gap', 1));
const DB = A[0], RUNS = Number(A[1] || 3);
if (!/^(fx_|test_)[a-z0-9_]+$/.test(DB || '')) { console.error('baza nomi fx_* yoki test_* bo\'lishi shart (jonli bazada ishlatilmaydi)'); process.exit(2); }
const ids = JSON.parse(fs.readFileSync(IDS, 'utf8'));
const P = ['-X', '-q', '-At', '-d', DB];
const one = q => { const r = spawnSync('psql', [...P, '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8' }); if (r.status !== 0) throw new Error(r.stderr); return r.stdout.trim(); };
const chain = SQLF ? fs.readFileSync(SQLF) : spawnSync('bash', [path.join(__dirname, 'chain.sh')], { maxBuffer: 1 << 28 }).stdout;
const TAG = 'cl' + process.pid;
const sids = one('select string_agg("studentId", \',\' order by "studentId") from (select "studentId" from students where coalesce("studentId", \'\') <> \'\' limit 300) x').split(',');
const month = one("select to_char(now() at time zone 'Asia/Tashkent', 'YYYY-MM')");
const par = ids.R_PAR1, dir = ids.R_DIR, tch = ids.R_TCH;
const [ck, subj] = one(`select ("assignedClasses"->>0) || '|' || ("assignedSubjects"->>0) from users where id = '${tch}'`).split('|');
const pick = a => a[Math.floor(Math.random() * a.length)];
const as = (u, q) => `begin; select set_config('request.jwt.claims', json_build_object('sub','${u}','role','authenticated')::text, true), set_config('request.jwt.claim.sub','${u}',true) \\g /dev/null\nset local role authenticated; ${q} commit;`;
let n = 0;
const JOBS = {
  tolov: () => as(dir, `select record_manual_payment('man_${TAG}_${++n}','${pick(sids)}',1000,'terminal',null,'','','x') \\g /dev/null\n`),
  onlayn: () => `begin; select set_config('request.jwt.claims', '{"role":"service_role"}', true) \\g /dev/null\nset local role service_role; select apply_payment('${pick(sids)}',1000,'click','${TAG}_${++n}') \\g /dev/null\ncommit;`,
  davomat: () => { const s = pick(sids); return as(dir, `insert into attendance(id,"studentId","classKey",month,days) select '${s}__${month}','${s}',lang || '-' || grade || '-' || "classLetter",'${month}','{"01":"present"}' from students where "studentId" = '${s}' on conflict (id) do update set days = attendance.days || '{"02":"present"}'; update students set score = 70 where "studentId" = '${s}';`); },
  chat: () => as(tch, `select chat_send('${crypto.randomUUID()}','${ck}','${subj}',null,'salom ${++n}') \\g /dev/null\nselect chat_rooms() \\g /dev/null\n`),
  kabinet: () => as(par, 'select count(*) from invoices \\g /dev/null\nselect count(*) from attendance \\g /dev/null\nselect count(*) from student_private \\g /dev/null\nselect count(*) from students \\g /dev/null\n'),
  bosh: () => as(dir, 'select director_daily() \\g /dev/null\nselect count(*) from payments \\g /dev/null\n'),
  uzoq: () => as(dir, `update students set score = 70 where "studentId" = '${pick(sids)}'; select pg_sleep(1.2) \\g /dev/null\nselect count(*) from invoices \\g /dev/null\nselect count(*) from sms_log \\g /dev/null\n`),
};
// [ish, seanslar soni, amallar orasidagi tanaffus ms] — jami ~100 amal/s (jonli saytdagidan ancha ko'p)
const PLAN = [['tolov', 3, 60], ['onlayn', 2, 60], ['davomat', 4, 60], ['chat', 2, 1000], ['kabinet', 4, 60], ['bosh', 1, 3000], ['uzoq', 1, 4000]];
const sleep = ms => new Promise(r => setTimeout(r, ms));
let stop = false; const res = [];
function session() {   // bitta doimiy ulanish (PostgREST hovuzidagi kabi)
  const p = spawn('psql', [...P], { stdio: ['pipe', 'pipe', 'pipe'] }); let out = '', err = '', wait = null, k = 0;
  p.stdout.on('data', d => { out += d; const m = `#T${k}#`; if (wait && out.includes(m)) { const w = wait; wait = null; out = ''; const e = err; err = ''; w(e); } });
  p.stderr.on('data', d => { err += d; });
  return { run: q => new Promise(r => { k++; wait = r; p.stdin.write(`${q}\nrollback;\n\\echo #T${k}#\n`); }), end: () => p.stdin.end() };
}
async function worker(name, gap) {
  const s = session(); await s.run("set client_min_messages = error; set statement_timeout = '60s';");
  while (!stop) {
    const t = Date.now(); const e = await s.run(JOBS[name]());
    await sleep(3);   // stderr stdout'dan keyin kelishi mumkin
    res.push({ t, name, ms: Date.now() - t - 3, err: (e.match(/ERROR:.*/) || [''])[0] });
    await sleep(gap * GAP * (0.5 + Math.random()));
  }
  s.end();
}
function applyChain() {
  return new Promise(r => {
    const p = spawn('psql', ['-X', '-q', '-d', DB], { stdio: ['pipe', 'pipe', 'pipe'] }); let o = ''; const t = Date.now();
    p.stdout.on('data', d => { o += d; }); p.stderr.on('data', d => { o += d; });
    p.on('close', code => r({ code, ms: Date.now() - t, err: (o.match(/ERROR:.*/) || [''])[0], last: (o.match(/^-> .*/gm) || []).pop(), lock: (o.match(/^.*qulf:.*/gm) || []).pop() || '' }));
    p.stdin.on('error', () => {}); p.stdin.end(chain);
  });
}
(async () => {
  let fail = 0; const chk = (ok, what) => { console.log((ok ? 'PASS ' : 'FAIL ') + what); if (!ok) fail++; };
  const ws = PLAN.flatMap(([w, c, g]) => Array.from({ length: c }, () => worker(w, g)));
  await sleep(800); let worst = 0; const errs = {};
  for (let i = 1; i <= RUNS; i++) {
    const from = Date.now() - 200, c = await applyChain(); await sleep(1200);
    const x = res.filter(r => r.t + r.ms >= from), mx = {};
    for (const r of x) { if (r.name !== 'uzoq') mx[r.name] = Math.max(mx[r.name] || 0, r.ms); if (r.err) errs[r.err] = (errs[r.err] || 0) + 1; }
    worst = Math.max(worst, ...Object.values(mx));
    console.log(`  ${i}-qo'llash: zanjir ${c.ms} ms, kod ${c.code}${c.err ? ' ' + c.err + ' (' + c.last + ')' : ''}; amallar ${x.length}; eng uzun kutish (ms): ${Object.entries(mx).map(([k, v]) => k + ' ' + v).join(', ')}${c.lock ? '\n    ' + c.lock.trim() : ''}`);
    if (c.code !== 0) chk(false, `${i}-qo'llash: zanjir o'tishi kerak`);
  }
  stop = true; await Promise.all(ws);
  const bad = res.filter(r => r.err), ok = res.filter(r => (r.name === 'tolov' || r.name === 'onlayn') && !r.err).length;
  chk(bad.length === 0, `birorta foydalanuvchi amali uzilmadi (jami ${res.length}, xato ${bad.length}${bad.length ? ': ' + [...new Set(bad.map(b => b.name + ' ' + b.err))].slice(0, 4).join(' | ') : ''})`);
  chk(Number(one(`select (select count(*) from payments where id like 'man\\_${TAG}\\_%') + (select count(*) from applied_payments where id like '${TAG}\\_%')`)) === ok, `muvaffaqiyatli javob olgan ${ok} ta to'lovning hammasi bazada`);
  chk(worst <= MAXMS, `eng uzun kutish ${worst} ms (chegara ${MAXMS} ms)`);
  console.log(fail ? `JAMI: FAIL ${fail}` : 'JAMI: hammasi o\'tdi'); process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
