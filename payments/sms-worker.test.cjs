// =====================================================================
// sms-worker.test.cjs — sms-worker.cjs «auto» rejimi HAQIQIY (--dry emas) yuborish oqimi: soxta Supabase (auth/_fake.cjs — PK takrori 23505,
//   shartli UPDATE … .select(), _schema-columns.json bo'yicha qat'iy ustunlar), soxta Telegram va soxta Eskiz bilan. TARMOQSIZ: haqiqiy SMS /
//   Telegram YO'Q (server/telegram.cjs va Eskiz mijozi Module._load orqali almashtiriladi; global fetch — xato beradi).
//   node payments/sms-worker.test.cjs
//   Har «run» — worker modulining yangi nusxasi (alohida cron run kabi); holat (sms_log, notify_queue) run'lar orasida saqlanadi.
//   Tekshiradi (audit 2026-12-15):
//     A9-F1 — Telegram natijasi NOANIQ (timeout:true — javob muddati, ulanishdan keyin uzilish): SMS'ga o'tilmaydi, qator 'unknown' (REJ'siz),
//             keyingi run Telegram'ni ham qayta yubormaydi (qarz, yangi faktura, «to'lov qabul qilindi»); ANIQ rad (5xx / bloklagan) — avvalgidek SMS.
//     A9-F2 — kun ichida eng eski qarz fakturasi to'langach ham o'sha o'quvchiga bugun ikkinchi qarz eslatmasi ketmaydi (Telegram ham, SMS ham);
//             bugungi urinish ANIQ yetkazilmagan bo'lsa — eslatma ketadi.
//     A9-F3 — avans ko'chirmasi ('reattr') navbatda bo'lsa ham «to'lov qabul qilindi» ketmaydi.
//     A9-F4 — muddati o'tgan sinf e'loni Telegram'da yuborilmaydi (muddati o'tmagan va muddatsiz — yuboriladi).
//   Ma'lumot to'qima (Sinov ismlar; telefonlar — boshqa SMS sinovlaridagi kabi takroriy raqamlar, soxta Eskiz'dan tashqariga chiqmaydi).
// =====================================================================
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), Module = require('module');
const { makeFake } = require('../auth/_fake.cjs');
const { tashkentDay } = require('./sms.cjs');

const origLog = console.log, origErr = console.error;
let pass = 0, fail = 0;
const J = x => (typeof x === 'string' ? x : JSON.stringify(x));
const ok = (name, cond, extra) => { if (cond) { pass++; origLog('  ✓ ' + name); } else { fail++; origLog('  ✗ FAIL: ' + name + (extra != null ? '  → ' + J(extra) : '')); } };
const sec = s => origLog('\n— ' + s);

// ---- tarmoq to'ri: hech qanday so'rov chiqmasin (chiqsa — sanaladi va xato) ----
const FETCHED = [];
globalThis.fetch = async u => { FETCHED.push(String(u)); throw new Error('sinov: tarmoq taqiqlangan'); };

// ---- soxta Telegram: chat bo'yicha natija (ok | timeout | reset | blocked | fail5xx) ----
const TG_SENT = [], SMS_SENT = [], RPC = [];
let TGRES = {};
const FAKE_TG = {
  async sendMessage(chat, text) {
    TG_SENT.push({ chat, text });
    const m = TGRES[chat] || 'ok';
    if (m === 'ok') return { ok: true, id: TG_SENT.length };
    if (m === 'timeout') return { ok: false, status: 0, timeout: true, error: 'timeout' };                       // javob muddati — noaniq
    if (m === 'reset') return { ok: false, status: 0, timeout: true, error: 'network: ECONNRESET' };            // ulanishdan keyin uzilish — noaniq
    if (m === 'blocked') return { ok: false, status: 403, blocked: true, error: 'blocked: Forbidden: bot was blocked by the user' };
    return { ok: false, status: 500, error: 'Internal Server Error' };                                           // aniq yetkazilmagan
  },
};
// ---- soxta Eskiz: yuborilganini yozadi (tashqariga hech narsa ketmaydi) ----
const FAKE_ESKIZ = {
  async send(phone, msg) { SMS_SENT.push({ phone, msg }); return { ok: true, id: 'sinov-' + SMS_SENT.length }; },
  async templates() { return { ok: false, error: 'sinov' }; },
};
// ---- soxta Supabase: auth/_fake.cjs + maybeSingle (sb-admin.js doc().get()) + worker chaqiradigan RPC'lar ----
let STATE = null;
function client() {
  const fk = makeFake(STATE);
  return {
    from(t) {
      const q = fk.from(t);
      q.maybeSingle = () => new Promise(res => q.then(r => res({ data: (r.data || [])[0] || null, error: r.error || null })));
      return q;
    },
    async rpc(fn, args) {
      RPC.push([fn, args]);
      if (fn === 'tg_recipients_bulk') return { data: STATE.__tg || [], error: null };
      if (fn === 'tg_blocked') return { data: 1, error: null };
      if (fn === 'tg_announce_recipients') return { data: STATE.__ann || [], error: null };
      return { data: null, error: { message: 'sinov: noma’lum rpc ' + fn } };
    },
    auth: { getUser: async () => ({ data: null, error: null }) },
  };
}
const orig = Module._load;
Module._load = function (req, parent) {
  if (req === '@supabase/supabase-js') return { createClient: () => client() };
  if (/(^|\/)server\/telegram\.cjs$/.test(req)) return { makeTelegram: () => FAKE_TG };
  if (req === './sms.cjs' && parent && /sms-worker\.cjs$/.test(parent.filename || '')) return Object.assign({}, orig.apply(this, arguments), { makeEskiz: () => FAKE_ESKIZ });
  return orig.apply(this, arguments);
};

// ---- vaqtinchalik config — worktree'dan TASHQARIDA (sms-worker IQROR_CONFIG'ni o'z papkasiga nisbatan o'qiydi) ----
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'iqror-smsw-test-'));
const CFGF = path.join(TMP, 'config.json');
process.on('exit', () => { try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (_) {} });
fs.writeFileSync(CFGF, JSON.stringify({ backend: 'supabase', supabaseUrl: 'http://x.invalid', serviceRoleKey: 'k',
  sms: { eskizEmail: 'sinov@example.org', eskizPassword: 'sinov', maxRetries: 3 }, telegram: { botToken: 'sinov-token' } }));
process.env.IQROR_CONFIG = path.relative(__dirname, CFGF);

// Bitta cron run: worker modulining yangi nusxasi (modul darajasidagi holat — SENT_TODAY, TGMAP, STOP … — har run'da yangi).
async function runWorker(state) {
  STATE = state;
  delete require.cache[require.resolve('./sms-worker.cjs')];
  process.argv = [process.argv[0], path.join(__dirname, 'sms-worker.cjs'), 'auto'];
  const lines = [];
  console.log = (...a) => { lines.push(a.map(String).join(' ')); };
  console.error = (...a) => { lines.push('ERR ' + a.map(String).join(' ')); };
  const end = () => lines.some(l => /Tugadi|TO'XTATILDI|TINCH SOAT|HECH NARSA|sms-worker xato|^ERR /.test(l));
  try { require('./sms-worker.cjs'); for (let i = 0; i < 600 && !end(); i++) await new Promise(r => setTimeout(r, 5)); }
  finally { console.log = origLog; console.error = origErr; }
  const code = process.exitCode; process.exitCode = 0;
  return { lines, code, done: end() && !lines.some(l => /sms-worker xato|^ERR /.test(l)) };
}

// ---- dunyo (sinov ma'lumoti) ----
const TODAY = tashkentDay();
const monthAgo = n => { const d = new Date(TODAY.slice(0, 7) + '-15T12:00:00Z'); d.setUTCMonth(d.getUTCMonth() - n); return d.toISOString().slice(0, 7); };
const M2 = monthAgo(2), M1 = monthAgo(1), M0 = TODAY.slice(0, 7);
const ISO = ms => new Date(ms).toISOString();
function world(o) {
  o = o || {};
  const st = {
    notify_settings: [
      { id: 'general', enabled: true, hourFrom: 0, hourTo: 24 },
      Object.assign({ id: 'new_invoice', enabled: false, hourFrom: 0, hourTo: 24 }, o.newInvoice || {}),
      Object.assign({ id: 'debt_reminder', enabled: true, days: [0, 1, 2, 3, 4, 5, 6], hourFrom: 0, hourTo: 24, dayOfMonth: 10 }, o.debt || {}),
      { id: 'payment_received', enabled: true, hourFrom: 0, hourTo: 24, smsActive: "IQROR: {name} uchun {amount} so'm to'lov qabul qilindi ({date})." },
      { id: 'announce', enabled: true, hourFrom: 0, hourTo: 24 },
    ],
    students: [], student_private: [], invoices: [], sms_log: [], notify_queue: [], __tg: [], __ann: [],
  };
  return st;
}
// o'quvchi + (ixtiyoriy) tasdiqlangan Telegram chatlari
function stu(st, sid, name, phone, chats) {
  st.students.push({ id: sid, studentId: sid, name });
  st.student_private.push({ id: sid, parentPhone: phone || '' });
  (chats || []).forEach((c, i) => st.__tg.push({ student_doc: sid, student_key: sid, link_id: 'L_' + sid + '_' + i, chat_id: c, prefs: {}, lang: 'uz' }));
}
function inv(st, id, sid, month, amount, extra) {
  const s = st.students.find(x => x.studentId === sid) || {};
  st.invoices.push(Object.assign({ id, studentId: sid, studentName: s.name || '', month, amount, paidAmount: 0, status: 'pending', createdAt: ISO(Date.now() - 20 * 864e5) }, extra || {}));
}
const payInv = (st, id) => { const i = st.invoices.find(x => x.id === id); i.status = 'paid'; i.paidAmount = i.amount; i.paidAt = new Date().toISOString(); };
const row = (st, id) => st.sms_log.find(r => r.id === id) || null;
const tgTo = chat => TG_SENT.filter(x => x.chat === chat);
const smsTo = digits => SMS_SENT.filter(x => String(x.phone) === digits);
const REJ = 'rejected: ';

(async () => {
  // ===================================================================
  sec('A. Qarz eslatmasi (runDebt): noaniq Telegram natijasi (A9-F1) va kun ichida qisman to‘lov (A9-F2)');
  {
    const A = world();
    TGRES = { 7001: 'timeout', 7002: 'reset', 7003: 'fail5xx', 7004: 'timeout', 7014: 'blocked', 7005: 'ok', 7006: 'fail5xx', 7008: 'ok' };
    stu(A, 'IQ-1101', 'Sinov Bir', '+998 90 000 00 01', [7001]);          // noaniq (timeout), O'zbekiston raqami bor
    stu(A, 'IQ-1102', 'Sinov Ikki', '+7 900 000 00 02', [7002]);          // noaniq (ECONNRESET), +998 raqami yo'q
    stu(A, 'IQ-1103', 'Sinov Uch', '+998 90 000 00 03', [7003]);          // ANIQ yetkazilmagan (5xx) — SMS (avvalgidek)
    stu(A, 'IQ-1104', 'Sinov Tort', '+998 90 000 00 04', [7004, 7014]);   // bir chat noaniq, ikkinchisi bloklagan
    stu(A, 'IQ-1105', 'Sinov Besh', '+998 90 000 00 05', [7005]);         // Telegram yetdi; keyin eng eski oy to'landi
    stu(A, 'IQ-1106', 'Sinov Olti', '', [7006]);                          // bugungi Telegram ANIQ yetmagan; keyin eng eski oy to'landi
    stu(A, 'IQ-1107', 'Sinov Yetti', '+998 90 000 00 07');                // faqat SMS; keyin eng eski oy to'landi
    stu(A, 'IQ-1108', 'Sinov Sakkiz', '+998 90 000 00 08', [7008]);       // Telegram yetdi; keyin eng eski oy to'landi, Telegram buzildi
    inv(A, 'A1', 'IQ-1101', M2, 1000000); inv(A, 'A2', 'IQ-1101', M1, 1000000);
    inv(A, 'B1', 'IQ-1102', M1, 1000000);
    inv(A, 'C1', 'IQ-1103', M1, 1000000);
    inv(A, 'D1', 'IQ-1104', M1, 1000000);
    inv(A, 'E1', 'IQ-1105', M2, 1000000); inv(A, 'E2', 'IQ-1105', M1, 1000000);
    inv(A, 'F1', 'IQ-1106', M2, 1000000); inv(A, 'F2', 'IQ-1106', M1, 1000000);
    inv(A, 'G1', 'IQ-1107', M2, 1000000); inv(A, 'G2', 'IQ-1107', M1, 1000000);
    inv(A, 'H1', 'IQ-1108', M2, 1000000); inv(A, 'H2', 'IQ-1108', M1, 1000000);

    const r1 = await runWorker(A);
    ok('1-run xatosiz tugadi', r1.done, r1.lines.slice(-6));
    const a1 = row(A, `A1__debt__${TODAY}`);
    ok('F1: Telegram javob muddati (timeout) — SMS YUBORILMADI (Telegram yetgan bo‘lishi mumkin)', smsTo('998900000001').length === 0, SMS_SENT);
    ok('F1: qator «unknown», xato REJ prefikssiz (qayta claim qilinmaydi), kanal telegram', !!a1 && a1.status === 'unknown' && String(a1.error || '').indexOf(REJ) !== 0 && a1.channel === 'telegram', a1);
    const b1 = row(A, `B1__debt__${TODAY}`);
    ok('F1: ulanishdan keyin uzilish (ECONNRESET, timeout:true) — ham «unknown»', !!b1 && b1.status === 'unknown' && String(b1.error || '').indexOf(REJ) !== 0, b1);
    const c1 = row(A, `C1__debt__${TODAY}`);
    ok('F1: ANIQ yetkazilmagan (5xx) — avvalgidek SMS’ga o‘tdi (bitta SMS, qator «sent», kanal sms, urinish 2)',
      smsTo('998900000003').length === 1 && !!c1 && c1.status === 'sent' && c1.channel === 'sms' && Number(c1.attempts) === 2, { c1, sms: smsTo('998900000003') });
    const d1 = row(A, `D1__debt__${TODAY}`);
    ok('F1: bir chat noaniq + ikkinchisi bloklagan — SMS yo‘q, «unknown»; bloklangan chat tg_blocked’ga yozildi',
      smsTo('998900000004').length === 0 && !!d1 && d1.status === 'unknown' && RPC.some(([f, a]) => f === 'tg_blocked' && a && a.p_chat === 7014), { d1, sms: smsTo('998900000004') });
    ok('Telegram yetgan eslatma — «sent» (id — eng eski qarz oyi E1)', (row(A, `E1__debt__${TODAY}`) || {}).status === 'sent' && tgTo(7005).length === 1, row(A, `E1__debt__${TODAY}`));
    ok('faqat SMS — bitta SMS (G1)', smsTo('998900000007').length === 1, SMS_SENT);
    ok('Telegram ANIQ yetmagan, +998 raqami yo‘q — «failed» + REJ (keyingi run qayta urinadi)', (row(A, `F1__debt__${TODAY}`) || {}).status === 'failed' && String((row(A, `F1__debt__${TODAY}`) || {}).error || '').indexOf(REJ) === 0, row(A, `F1__debt__${TODAY}`));

    // kun ichida: eng eski qarz oylari to'landi (qisman to'lov), F1 bir chat endi ishlaydi; 2-run (15 daqiqadan keyin)
    payInv(A, 'E1'); payInv(A, 'F1'); payInv(A, 'G1'); payInv(A, 'H1');
    TGRES[7006] = 'ok'; TGRES[7008] = 'fail5xx';
    const smsBefore = SMS_SENT.length;
    const r2 = await runWorker(A);
    ok('2-run xatosiz tugadi', r2.done, r2.lines.slice(-6));
    ok('F1: noaniq natijadan keyin keyingi run Telegram’ni QAYTA yubormaydi (timeout / ECONNRESET / aralash)', tgTo(7001).length === 1 && tgTo(7002).length === 1 && tgTo(7004).length === 1 && tgTo(7014).length === 1,
      { 7001: tgTo(7001).length, 7002: tgTo(7002).length, 7004: tgTo(7004).length, 7014: tgTo(7014).length });
    ok('F1: keyingi run SMS ham yubormaydi', smsTo('998900000001').length === 0 && smsTo('998900000004').length === 0, SMS_SENT);
    ok('F2: eng eski oy to‘langach (yangi «eng eski» faktura — boshqa id) bugun ikkinchi Telegram eslatmasi YO‘Q', tgTo(7005).length === 1 && !row(A, `E2__debt__${TODAY}`), { tg: tgTo(7005).length, e2: row(A, `E2__debt__${TODAY}`) });
    ok('F2: ikkinchi eslatma Telegram buzilganda SMS bilan ham ketmaydi (bugun Telegram’da yetgan)', smsTo('998900000008').length === 0 && tgTo(7008).length === 1, { sms: smsTo('998900000008'), tg: tgTo(7008).length });
    ok('F2: bugungi urinish ANIQ yetkazilmagan bo‘lsa — eslatma ketadi (F2 — «sent»)', (row(A, `F2__debt__${TODAY}`) || {}).status === 'sent' && tgTo(7006).length === 2, { f2: row(A, `F2__debt__${TODAY}`), tg: tgTo(7006).length });
    ok('faqat SMS: bugun shu raqamga SMS ketgan — ikkinchisi yo‘q (avvalgidek)', smsTo('998900000007').length === 1, SMS_SENT);
    ok('2-run’da hech qanday yangi SMS yo‘q', SMS_SENT.length === smsBefore, SMS_SENT.slice(smsBefore));
  }

  // ===================================================================
  sec('B. Navbat (runQueue): «to‘lov qabul qilindi» — noaniq Telegram (A9-F1), avans ko‘chirmasi (A9-F3); sinf e’loni muddati (A9-F4)');
  {
    TG_SENT.length = 0; SMS_SENT.length = 0; RPC.length = 0;
    const B = world({ debt: { enabled: false } });
    TGRES = { 7101: 'timeout', 7102: 'ok', 7103: 'ok', 7201: 'ok', 7202: 'ok' };
    stu(B, 'IQ-1201', 'Sinov Toʻlov Bir', '+998 90 000 00 11', [7101]);
    stu(B, 'IQ-1202', 'Sinov Toʻlov Ikki', '+998 90 000 00 12', [7102]);
    stu(B, 'IQ-1203', 'Sinov Toʻlov Uch', '+998 90 000 00 13', [7103]);
    B.__ann = [{ chat_id: 7201, link_id: 'LA1', prefs: {}, lang: 'uz' }, { chat_id: 7202, link_id: 'LA2', prefs: {}, lang: 'uz' }];
    const at = ISO(Date.now() - 60e3);
    const pgTs = ms => ISO(ms).replace('Z', '123+00:00');   // jsonb'dagi timestamptz ko'rinishi (telegram.sql: "…T07:06:15.662123+00:00")
    B.notify_queue.push(
      { id: 'pay__R1', type: 'payment', ref: 'R1', status: 'pending', attempts: 0, createdAt: at, payload: { studentId: 'IQ-1201', amount: 500000, provider: 'click', at } },
      { id: 'pay__reattr:mv1:in', type: 'payment', ref: 'reattr:mv1:in', status: 'pending', attempts: 0, createdAt: at, payload: { studentId: 'IQ-1202', amount: 700000, provider: 'reattr', at } },
      { id: 'pay__R3', type: 'payment', ref: 'R3', status: 'pending', attempts: 0, createdAt: at, payload: { studentId: 'IQ-1203', amount: 300000, provider: 'cash', at } },
      { id: 'ann__X1', type: 'announce', ref: 'X1', status: 'pending', attempts: 0, createdAt: at, payload: { classKeys: ['all'], title: 'Sinov eskirgan', body: 'Ertaga maktab yopiq', expiresAt: pgTs(Date.now() - 3600e3) } },
      { id: 'ann__X2', type: 'announce', ref: 'X2', status: 'pending', attempts: 0, createdAt: at, payload: { classKeys: ['all'], title: 'Sinov amaldagi', body: 'Majlis', expiresAt: pgTs(Date.now() + 864e5) } },
      { id: 'ann__X3', type: 'announce', ref: 'X3', status: 'pending', attempts: 0, createdAt: at, payload: { classKeys: ['all'], title: 'Sinov muddatsiz', body: 'Eslatma', expiresAt: null } });
    const q = id => B.notify_queue.find(x => x.id === id) || {};
    const r1 = await runWorker(B);
    ok('1-run xatosiz tugadi', r1.done, r1.lines.slice(-6));
    ok('F1: to‘lov xabari — Telegram noaniq: SMS YUBORILMADI (faol SMS matni bo‘lsa ham)', smsTo('998900000011').length === 0, SMS_SENT);
    ok('F1: sms_log «unknown» (REJ’siz); navbat yozuvi «done» — izohda «noaniq»',
      (row(B, 'pay__R1') || {}).status === 'unknown' && String((row(B, 'pay__R1') || {}).error || '').indexOf(REJ) !== 0 && q('pay__R1').status === 'done' && /noaniq/.test(q('pay__R1').error || ''),
      { log: row(B, 'pay__R1'), q: q('pay__R1') });
    ok('F3: avans ko‘chirmasi (provider reattr) — «to‘lov qabul qilindi» YUBORILMADI (Telegram ham, SMS ham)', tgTo(7102).length === 0 && smsTo('998900000012').length === 0, { tg: tgTo(7102), sms: smsTo('998900000012') });
    ok('F3: navbat yozuvi «skipped», sms_log yozuvi yo‘q', q('pay__reattr:mv1:in').status === 'skipped' && !row(B, 'pay__reattr:mv1:in'), { q: q('pay__reattr:mv1:in'), log: row(B, 'pay__reattr:mv1:in') });
    ok('oddiy to‘lov — Telegram’da ketdi (avvalgidek)', tgTo(7103).length === 1 && /300 000/.test(tgTo(7103)[0].text) && q('pay__R3').status === 'done', { tg: tgTo(7103), q: q('pay__R3') });
    const annT = t => TG_SENT.filter(x => x.text.includes(t)).length;
    ok('F4: muddati o‘tgan e’lon — Telegram’da YUBORILMADI, navbat yozuvi «skipped»', annT('Sinov eskirgan') === 0 && q('ann__X1').status === 'skipped', { n: annT('Sinov eskirgan'), q: q('ann__X1') });
    ok('F4: muddati o‘tmagan va muddatsiz e’lonlar — ikkala chatga ketdi', annT('Sinov amaldagi') === 2 && annT('Sinov muddatsiz') === 2 && q('ann__X2').status === 'done' && q('ann__X3').status === 'done',
      { x2: annT('Sinov amaldagi'), x3: annT('Sinov muddatsiz') });
    const r2 = await runWorker(B);
    ok('2-run: navbatdan hech narsa qayta yuborilmadi', r2.done && tgTo(7101).length === 1 && smsTo('998900000011').length === 0, { tg: tgTo(7101).length, sms: SMS_SENT });
  }

  // ===================================================================
  sec('C. Yangi faktura xabari (runNew): noaniq Telegram natijasi (A9-F1)');
  {
    TG_SENT.length = 0; SMS_SENT.length = 0; RPC.length = 0;
    const C = world({ debt: { enabled: false }, newInvoice: { enabled: true, days: [0, 1, 2, 3, 4, 5, 6], enabledAt: ISO(Date.now() - 864e5), lookbackDays: 14 } });
    TGRES = { 7301: 'timeout', 7302: 'fail5xx' };
    stu(C, 'IQ-1301', 'Sinov Yangi Bir', '+998 90 000 00 21', [7301]);
    stu(C, 'IQ-1302', 'Sinov Yangi Ikki', '+998 90 000 00 22', [7302]);
    inv(C, 'N1', 'IQ-1301', M0, 1500000, { createdAt: ISO(Date.now() - 3600e3) });
    inv(C, 'N2', 'IQ-1302', M0, 1500000, { createdAt: ISO(Date.now() - 3600e3) });
    const r1 = await runWorker(C);
    ok('1-run xatosiz tugadi', r1.done, r1.lines.slice(-6));
    ok('F1: yangi faktura — Telegram noaniq: SMS yo‘q, qator «unknown»', smsTo('998900000021').length === 0 && (row(C, 'N1__new') || {}).status === 'unknown', { sms: SMS_SENT, log: row(C, 'N1__new') });
    ok('yangi faktura — Telegram ANIQ yetmagan: SMS ketdi (avvalgidek)', smsTo('998900000022').length === 1 && (row(C, 'N2__new') || {}).status === 'sent', { sms: SMS_SENT, log: row(C, 'N2__new') });
    const r2 = await runWorker(C);
    ok('F1: keyingi run yangi faktura xabarini Telegram’da qayta yubormaydi, SMS ham yo‘q', r2.done && tgTo(7301).length === 1 && smsTo('998900000021').length === 0, { tg: tgTo(7301).length, sms: SMS_SENT });
  }

  ok('hech qanday tarmoq so‘rovi chiqmadi (fetch chaqirilmadi)', FETCHED.length === 0, FETCHED);
  origLog(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.log = origLog; console.error = origErr; origErr('TEST CRASH:', e && (e.stack || e.message)); process.exit(2); });
