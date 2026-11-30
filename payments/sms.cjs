/**
 * sms.cjs — Eskiz.uz SMS jo'natish moduli (SERVER tomoni, tashqi paketsiz — https).
 * -------------------------------------------------------------------
 * Ikki rejim:
 *   1) email + parol  -> avtomatik token oladi (tavsiya — token eskirsa o'zi yangilaydi)
 *   2) token          -> Eskiz panelidan olingan tayyor tokenni to'g'ridan-to'g'ri ishlatadi
 *
 * Eskiz API: https://notify.eskiz.uz/api
 *   POST /api/auth/login          (email,password)          -> { data:{ token } }
 *   POST /api/message/sms/send    (mobile_phone,message,from) -> { id, status }
 *   GET  /api/user/templates      -> { result:[{ id, template, original_text, status }] }  (tasdiqlangan naqshlar —
 *        SMS shu NAQSH bilan solishtiriladi; payments/eskiz-template.cjs, diagnostika: node eskiz-shablon.cjs)
 *
 * ⚠️ SMS FAQAT O'ZBEKISTON raqamlariga (998XXXXXXXXX) yuboriladi — maktab qoidasi. Chet el raqami (ma'lumot sifatida
 *    to'g'ri bo'lsa ham, server/phone.cjs) -> { ok:false, error:'bad_phone:intl' }, Eskiz'ga so'rov YUBORILMAYDI.
 *
 * ⚠️ Eskiz SMS matnini OLDINDAN moderatsiyadan o'tkazishни talab qiladi —
 *    yuborilayotgan matn tasdiqlangan shablonga mos bo'lishi kerak.
 * ⚠️ Maxfiy: eskizEmail/eskizPassword/token faqat config.json'da (serverda).
 */
const https = require('https');
const PH = require('../server/phone.cjs');

// timeoutMs (ixtiyoriy) — shu so'rov uchun muddat; berilmasa ESKIZ_TIMEOUT_MS yoki 20 s (avvalgidek).
function httpsRequest(opts, body, timeoutMs) {
  return new Promise((resolve, reject) => {
    const T = Number(timeoutMs) > 0 ? Number(timeoutMs) : Number(process.env.ESKIZ_TIMEOUT_MS || 20000);
    // sent: so'rov baytlari Eskiz'ga YETGAN bo'lishi mumkinmi (TLS ulanish o'rnatildi yoki qayta ishlatilgan socket)?
    //   Ungacha bo'lgan har qanday xato (TCP/TLS ulanmadi, ulanish timeout'i) — e.preconnect: SMS ANIQ ketmagan.
    let sent = false, ct = null;
    const done = () => { if (ct) { clearTimeout(ct); ct = null; } };
    const fail = e => { done(); if (e && typeof e === 'object' && !sent) e.preconnect = true; reject(e); };
    const req = https.request(opts, res => {
      sent = true; done();
      let d = ''; res.on('data', c => d += c);
      res.on('end', () => { let j = null; try { j = JSON.parse(d); } catch (_) {} resolve({ status: res.statusCode, json: j, raw: d }); });
      // Javob yarmida uzilsa (sarlavhadan keyin ulanish yopildi) — promis osilib qolmasin (so'rov YUBORILGAN -> noaniq).
      res.on('aborted', () => reject(new Error('eskiz_aborted')));
      res.on('error', reject);
      res.on('close', () => { if (!res.complete) reject(new Error('eskiz_aborted')); });
    });
    req.on('socket', sock => {
      if (req.reusedSocket) { sent = true; done(); return; }
      if (sock && typeof sock.once === 'function') sock.once('secureConnect', () => { sent = true; done(); });
    });
    // Ulanish bosqichi timeout'i (req.setTimeout ulanishni qamramaydi) — Eskiz'ga ulana olmasak, osilib qolmaymiz.
    ct = setTimeout(() => { if (!sent) req.destroy(new Error('eskiz_connect_timeout')); }, T);   // javob/xato/ulanishda tozalanadi
    // Eskiz javob bermasa — cheksiz osilib qolmasin (so'rov xato bilan tugaydi; chaqiruvchi holatni «noaniq» deb oladi).
    req.setTimeout(T, () => req.destroy(new Error('eskiz_timeout')));
    req.on('error', fail);
    if (body) req.write(body);
    req.end();
  });
}

// multipart/form-data qurish (Eskiz /auth/login shu formatni kutadi).
function multipart(fields) {
  const boundary = '----iqror' + Date.now().toString(36);
  let s = '';
  for (const k in fields) s += `--${boundary}\r\nContent-Disposition: form-data; name="${k}"\r\n\r\n${fields[k]}\r\n`;
  s += `--${boundary}--\r\n`;
  return { boundary, body: Buffer.from(s, 'utf8') };
}

// Telefonni Eskiz formatiga keltiradi: 998XXXXXXXXX (12 raqam, + va bo'shliqsiz).
function normMobile(p) {
  let d = String(p || '').replace(/\D/g, '');
  if (d.length === 9) d = '998' + d;          // XXXXXXXXX -> 998XXXXXXXXX
  else if (d.length > 12) d = d.slice(-12);   // ortiqcha old raqamlarni kesamiz
  return d;
}

function makeEskiz(cfg) {
  cfg = cfg || {};
  const HOST = cfg.host || 'notify.eskiz.uz';
  const PORT = Number(cfg.port) > 0 ? Number(cfg.port) : undefined;   // standart 443 (faqat lokal sinov serveri uchun)
  const from = cfg.from || '4546';            // jo'natuvchi (nickname) — Eskiz'da tasdiqlangan bo'lishi kerak
  let token = null;
  // Chaqiruv muddati (ixtiyoriy, ms): shu chaqiruvdagi BARCHA so'rovlar (kerak bo'lsa login + asosiy so'rov) uchun BITTA
  //   umumiy muddat. Berilmasa — har so'rov avvalgidek o'z muddati bilan (left() -> undefined).
  const budget = ms => { const n = Number(ms); if (!(n > 0)) return () => undefined; const end = Date.now() + n; return () => Math.max(1, end - Date.now()); };

  async function login(left) {
    // Faqat token berilgan bo'lsa — o'shani ishlatamiz (avtomatik yangilanmaydi).
    if (!cfg.eskizEmail && !cfg.email && cfg.token) { token = cfg.token; return token; }
    const { boundary, body } = multipart({ email: cfg.eskizEmail || cfg.email || '', password: cfg.eskizPassword || cfg.password || '' });
    const r = await httpsRequest({ host: HOST, port: PORT, path: '/api/auth/login', method: 'POST',
      headers: { 'Content-Type': 'multipart/form-data; boundary=' + boundary, 'Content-Length': body.length } }, body, typeof left === 'function' ? left() : undefined);
    const t = r.json && r.json.data && r.json.data.token;
    if (!t) throw new Error('Eskiz login muvaffaqiyatsiz: ' + (r.raw || ('HTTP ' + r.status)));
    token = t; return token;
  }
  async function ensureToken(left) { if (!token) { if (cfg.token) token = cfg.token; else await login(left); } return token; }
  const stage = (st, fn) => fn().catch(e => { if (e && typeof e === 'object' && !e.stage) e.stage = st; throw e; });

  // Eskiz'dagi SMS matnlari (shablonlar): [{ id, template (moderator naqshi: %w/%d), original (asl matn), status }].
  //   status: service/reklama — tasdiqlangan; moderation/inproccess — kutilmoqda; rejected — rad etilgan.
  //   opts.timeoutMs (ixtiyoriy) — butun chaqiruv uchun umumiy muddat (tizim holati: kalit amal qiladimi — 3 s);
  //   rad javobida httpStatus ham qaytadi (401 — token/parol yaroqsiz). Boshqa chaqiruvlar avvalgidek.
  async function templates(opts) {
    const left = budget(opts && opts.timeoutMs);
    await stage('login', () => ensureToken(left));
    const get = () => stage('send', () => httpsRequest({ host: HOST, port: PORT, path: '/api/user/templates', method: 'GET',
      headers: { 'Authorization': 'Bearer ' + token, 'Accept': 'application/json' } }, null, left()));
    let r = await get();
    if (r.status === 401 && (cfg.eskizEmail || cfg.email)) { await stage('login', () => login(left)); r = await get(); }
    const j = r.json || {};
    const list = Array.isArray(j.result) ? j.result : (Array.isArray(j.data) ? j.data : (Array.isArray(j) ? j : null));
    if (r.status >= 200 && r.status < 300 && list) {
      return { ok: true, list: list.map(t => ({ id: t && t.id, template: String((t && t.template) || ''), original: String((t && t.original_text) || ''), status: String((t && t.status) || '') })) };
    }
    return { ok: false, httpStatus: r.status, error: (typeof j.message === 'string' ? j.message : ('http_' + r.status)) };
  }

  // Eskiz balansi (GET /api/user/get-limit -> { data:{ balance } }) — tizim holati tekshiruvi (auth-server, faqat sozlamada
  //   yoqilganda). Qaytaradi: { ok:true, balance } | { ok:false, error, httpStatus }; tarmoq/login xatosi — istisno (e.stage).
  async function balance(opts) {
    const left = budget(opts && opts.timeoutMs);
    await stage('login', () => ensureToken(left));
    const get = () => stage('send', () => httpsRequest({ host: HOST, port: PORT, path: '/api/user/get-limit', method: 'GET',
      headers: { 'Authorization': 'Bearer ' + token, 'Accept': 'application/json' } }, null, left()));
    let r = await get();
    if (r.status === 401 && (cfg.eskizEmail || cfg.email)) { await stage('login', () => login(left)); r = await get(); }
    const j = r.json || {};
    const d = (j.data && typeof j.data === 'object') ? j.data : j;
    const b = (d.balance === null || d.balance === undefined || d.balance === '') ? NaN : Number(d.balance);
    if (r.status >= 200 && r.status < 300 && Number.isFinite(b)) return { ok: true, balance: b };
    return { ok: false, httpStatus: r.status, error: (typeof j.message === 'string' ? j.message.slice(0, 120) : ('http_' + r.status)) };
  }

  // Bitta SMS jo'natadi. Qaytaradi: { ok:true, id, status } | { ok:false, error }
  //   Kirish — kanonik raqam (998901234567) yoki kiritilgan raqam. Yaroqsiz raqam -> 'bad_phone:…'; chet el raqami ->
  //   'bad_phone:intl' (SMS faqat O'zbekistonga) — ikkalasida ham Eskiz'ga so'rov YUBORILMAYDI.
  //   Istisno (throw) bo'lsa e.stage: 'login' — SMS so'rovi HALI yuborilmagan (aniq ketmagan);
  //   'send' — SMS so'rovi yuborilayotganda uzildi (e.code ECONNREFUSED/ENOTFOUND... bo'lsa ulanish umuman bo'lmagan).
  //   opts.timeoutMs (ixtiyoriy) — butun chaqiruv uchun umumiy muddat (OTP: ~8 s); boshqa chaqiruvlar avvalgidek.
  async function send(phone, message, opts) {
    const canon = PH.canonOf(phone);
    if (!canon) return { ok: false, error: 'bad_phone:' + String(phone == null ? '' : phone).replace(/\D/g, '').slice(0, 20) };
    if (!PH.isUzPhone(canon)) return { ok: false, intl: true, error: 'bad_phone:intl' };
    const mobile = canon;
    const left = budget(opts && opts.timeoutMs);
    await stage('login', () => ensureToken(left));
    const post = () => stage('send', () => {
      const body = new URLSearchParams({ mobile_phone: mobile, message: String(message || ''), from }).toString();
      return httpsRequest({ host: HOST, port: PORT, path: '/api/message/sms/send', method: 'POST',
        headers: { 'Authorization': 'Bearer ' + token, 'Content-Type': 'application/x-www-form-urlencoded', 'Content-Length': Buffer.byteLength(body) } }, body, left());
    });
    let r = await post();
    if (r.status === 401 && (cfg.eskizEmail || cfg.email)) { await stage('login', () => login(left)); r = await post(); }   // token eskirsa — qayta kirib urinamiz
    const j = r.json || {};
    if (r.status >= 200 && r.status < 300 && (j.id || j.status === 'waiting' || j.status === 'success'))
      return { ok: true, id: String(j.id || ''), status: j.status || 'sent' };
    // ANIQ rad = har qanday 4xx (JSON bo'lmasa ham, masalan 429/403 HTML) — so'rov rad etilgan, SMS ketmagan.
    //   5xx / 3xx / 2xx lekin id yo'q — NOANIQ: Eskiz SMS'ni navbatga qo'ygan bo'lishi mumkin (qayta yuborilmasin).
    const ambiguous = !(r.status >= 400 && r.status < 500);
    return { ok: false, error: (typeof j.message === 'string' ? j.message : (j.message ? JSON.stringify(j.message) : ('http_' + r.status))), raw: r.raw, httpStatus: r.status, ambiguous };
  }

  return { login, send, templates, balance, normMobile };
}

// ---- SMS matni yordamchilari (sms-worker.cjs va auth/sms-remind.cjs UMUMIY ishlatadi — matn bir xil bo'lsin) ----
const DEF_NEW  = "Hurmatli ota-ona! {name} uchun {month} oy to'lovi shakllantirildi: {amount} so'm. Batafsil: iqroacademy.uz. IQROR Academy";
const DEF_DEBT = "Eslatma: {name} uchun {month} oy to'lovi hali yopilmagan (qarz: {due} so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
const DEF_OTP  = 'IQROR Academy tasdiqlash kodi: {code}. Hech kimga bermang.';   // auth serveri (auth.otpTemplate bo'lmasa)
const DEBT_DUE_DAY = 10;   // to'lov muddati: har oy fakturasi shu oyning 10-sanasigacha (admin.html PAY_DUE_DAY, auth/sms-remind.cjs bilan bir xil)
// Telegram matnlari (PKG-10) — Eskiz shabloniga bog'liq emas; «Xabarnomalar»dagi Telegram matni (tgText) bo'lmasa shular.
//   Bog'lanish tili (bot: uz/ru) bo'yicha. {name} — o'quvchi ismi (to'liq), {month}, {amount}, {due}, {date}.
const DEF_TG = {
  uz: { new: "IQROR Academy: {name} uchun {month} oy to'lov hisobi tayyor — {amount} so'm. To'lash: kabinetda yoki maktab kassasida.",
        debt: "IQROR Academy eslatmasi: {name} uchun {month} oy to'lovi hali yopilmagan — qarz {due} so'm. Iltimos, to'lovni amalga oshiring.",
        payment: "✅ IQROR Academy: {name} uchun {amount} so'm to'lov qabul qilindi ({date}). Rahmat!" },
  ru: { new: "IQROR Academy: счёт за {month} для {name} — {amount} сум. Оплатить можно в кабинете или в кассе школы.",
        debt: "IQROR Academy напоминает: оплата за {month} для {name} ещё не поступила — долг {due} сум. Пожалуйста, оплатите.",
        payment: "✅ IQROR Academy: получена оплата {amount} сум для {name} ({date}). Спасибо!" },
};
const fmtSom = n => String(Math.round(Number(n) || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
const fmtMonth = m => { const p = String(m || '').split('-'); return p.length === 2 ? `${p[1]}.${p[0]}` : String(m || ''); };
const fillTpl = (t, v) => String(t || '').replace(/\{(\w+)\}/g, (_, k) => (v[k] != null ? String(v[k]) : ''));
// Toshkent (UTC+5, yozgi vaqt yo'q) sanasi 'YYYY-MM-DD' va shu kun boshining UTC ISO vaqti.
const tashkentDay = (ms) => new Date((ms == null ? Date.now() : ms) + 5 * 3600e3).toISOString().slice(0, 10);
const tashkentDayStartISO = (day) => new Date(Date.parse(day + 'T00:00:00Z') - 5 * 3600e3).toISOString();
const tashkentHour = (ms) => new Date((ms == null ? Date.now() : ms) + 5 * 3600e3).getUTCHours();
// Hafta kuni (0=Yak … 6=Shan) — Toshkent sanasi bo'yicha (server soati UTC bo'lsa ham).
const tashkentDow = (ms) => new Date(tashkentDay(ms) + 'T12:00:00Z').getUTCDay();
// TINCH SOATLAR: avtomatik SMS faqat Toshkent vaqti bilan [dan, gacha) soatlarda ketadi (config: sms.sendHours, standart
//   [9, 20] = 09:00–19:59). Oyna tashqarisida worker hech narsa yubormaydi va claim ham qilmaydi — xabarlar keyingi
//   ish vaqtidagi cron'da ketadi. sendHours: false — cheklov o'chiriladi. Noto'g'ri qiymat — standart oyna.
function sendWindow(cfg) {
  const h = cfg && cfg.sendHours;
  if (h === false) return null;
  const a = Array.isArray(h) && h.length === 2 ? h.map(Number) : null;
  return (a && Number.isInteger(a[0]) && Number.isInteger(a[1]) && a[0] >= 0 && a[1] <= 24 && a[0] < a[1]) ? a : [9, 20];
}
function inSendWindow(cfg, ms) { const w = sendWindow(cfg); if (!w) return true; const hr = tashkentHour(ms); return hr >= w[0] && hr < w[1]; }
// Qarz eslatmasi navbati (har nomzod = bitta o'quvchi, barcha qarz oylari bilan). Bir telefonga kuniga BITTA SMS bo'lgani
//   uchun: oxirgi qarz SMS'i ENG ESKI (yoki hech bo'lmagan) o'quvchi birinchi — aka-uka eslatma kunlarida navbatma-navbat
//   oladi (har doim bitta bolaning qarzi takrorlanmaydi); teng bo'lsa — eng eski oy, kattaroq qarz, keyin id.
//   lastSent: { o'quvchi kaliti (c.key) -> ISO vaqt } (ixtiyoriy).
function orderDebtCandidates(list, lastSent) {
  const ls = lastSent || {};
  return (list || []).slice().sort((a, b) => String(ls[a.key] || '').localeCompare(String(ls[b.key] || ''))
    || String(a.month || '').localeCompare(String(b.month || '')) || ((Number(b.due) || 0) - (Number(a.due) || 0)) || String(a.id || '').localeCompare(String(b.id || '')));
}

// Yuborish natijasi holati (sms_log.status): 'sent' | 'failed' (ANIQ ketmagan — qayta urinish mumkin) | 'unknown' (ketgan
//   bo'lishi mumkin — qayta YUBORILMAYDI). Istisno: kirish (login) bosqichi yoki ulanish umuman o'rnatilmagan
//   (ECONNREFUSED/DNS/TLS, ulanish timeout'i — e.preconnect) -> aniq ketmagan; SMS so'rovi paytida uzilish/timeout -> noaniq.
const PRECONN = new Set(['ECONNREFUSED', 'ENOTFOUND', 'EAI_AGAIN', 'EHOSTUNREACH', 'ENETUNREACH']);
function definitelyNotSent(e) {
  if (!e || typeof e !== 'object') return false;
  const c = String(e.code || '');
  return e.stage === 'login' || e.preconnect === true || e.syscall === 'connect' || PRECONN.has(c) || /^(CERT_|ERR_TLS|UNABLE_TO_|DEPTH_ZERO|SELF_SIGNED)/.test(c);
}
// SMS uchun yaroqli raqam: O'zbekiston mobil raqami KANONIK (998XXXXXXXXX; auth/lib.cjs normPhone bilan bir xil qoida —
//   server/phone.cjs) yoki ''. Chet el raqami ('+7 903 …') — ma'lumot sifatida to'g'ri, lekin SMS yuborilmaydi -> ''.
function canonMobile(p) {
  const c = PH.phoneCanon(p);
  return PH.isUzPhone(c) ? c : '';
}
// SMS uchun ism: tipografik apostroflarni oddiyiga (GSM-7 — SMS qismlari ko'paymasin), bo'shliqlarni yig'ish.
const smsName = s => String(s || '').replace(/[ʻʼ‘’`´]/g, "'").replace(/\s+/g, ' ').trim().slice(0, 40);
function sendStatus(r, thrown) {
  if (thrown) return definitelyNotSent(thrown) ? 'failed' : 'unknown';
  if (r && r.ok) return 'sent';
  return (r && r.ambiguous) ? 'unknown' : 'failed';
}
// Taxminiy SMS uzunligi: faqat ASCII -> GSM-7 (160 / qismi 153; ^{}\[]~| — 2 belgi), aks holda UCS-2 (70 / 67) — narx
//   qismlar soniga bog'liq. admin.html «📱 Xabarnomalar» kartasi va eskiz-shablon.cjs bilan bir xil qoida.
function smsParts(s) {
  s = String(s == null ? '' : s);
  const gsm = /^[\n\r\x20-\x7e]*$/.test(s);
  const n = s.length + (gsm ? (s.match(/[\^{}\\[\]~|]/g) || []).length : 0);
  const [one, many] = gsm ? [160, 153] : [70, 67];
  return { n, parts: n <= one ? 1 : Math.ceil(n / many), gsm };
}
// Oyna tekshiruvi: win = [dan, gacha) Toshkent soati yoki null (cheklovsiz).
function inWindow(win, ms) { if (!win) return true; const hr = tashkentHour(ms); return hr >= win[0] && hr < win[1]; }

// ---- XABARNOMA SOZLAMALARI (notify_settings — admin «Sozlamalar → 📱 Xabarnomalar», D3) ----
//   Qatorlar: general (umumiy tinch soat), new_invoice, debt_reminder, manual_remind (migration/notify-settings.sql).
//   Soat oralig'i: turning o'zi -> general -> config.json sms.sendHours. Matn: turning FAOL matni (Eskiz tasdiqlagan) ->
//   config.json sms.templates -> kod ichidagi standart. Kunlar/oyning kuni/necha kun orqaga — turning o'zidan, bo'sh
//   bo'lsa config.json (reminderDays / reminderDayOfMonth / newLookbackDays).
const NOTIFY_IDS = ['general', 'new_invoice', 'debt_reminder', 'manual_remind', 'payment_received', 'announce', 'daily_report'];
function nsWindow(r) {
  const a = r ? Number(r.hourFrom) : NaN, b = r ? Number(r.hourTo) : NaN;
  return (r && r.hourFrom != null && r.hourTo != null && Number.isInteger(a) && Number.isInteger(b) && a >= 0 && b <= 24 && a < b) ? [a, b] : null;
}
// Hafta kunlari: ro'yxat (0=Yak..6=Shan, takrorsiz) yoki def (sozlanmagan). [] — «hech qaysi kun» (haqiqiy tanlov).
function nsDays(r, def) {
  if (!r || !Array.isArray(r.days)) return def;
  return [...new Set(r.days.map(Number).filter(n => Number.isInteger(n) && n >= 0 && n <= 6))].sort();
}
const nsText = r => String((r && r.smsActive) || '').trim();
const nsTg = r => String((r && r.tgText) || '').trim();
const DOW_UZ = ['Yak', 'Dush', 'Sesh', 'Chor', 'Pay', 'Jum', 'Shan'];
// Avtomatik SMS rejasi (sms-worker.cjs auto). rows — notify_settings qatorlari; o'qilmagan bo'lsa (null) -> { ok:false }:
//   worker HECH NARSA yubormaydi. opts.ignoreWindow — sinov (--dry): tinch soat rejani to'xtatmaydi (faqat belgilanadi).
//   -> { ok, error?, new:{ run, reason, window, inWindow, template, tplSource, since, lookbackDays },
//                    debt:{ run, reason, window, inWindow, template, tplSource, days, dayOfMonth, dayOk } }
function resolveAutoPlan(rows, nowMs, smsCfg, opts) {
  if (!Array.isArray(rows)) return { ok: false, error: 'Xabarnoma sozlamalari (notify_settings) o‘qilmadi' };
  const S = smsCfg || {}, o = opts || {};
  const now = nowMs == null ? Date.now() : nowMs;
  const by = {}; rows.forEach(r => { if (r && r.id) by[String(r.id)] = r; });
  const g = by.general || null;
  const baseWin = nsWindow(g) || sendWindow(S);
  const cfgTpl = k => (S.templates && String(S.templates[k] || '').trim()) || '';
  const pickTpl = (r, k, def) => nsText(r) ? { template: nsText(r), tplSource: 'settings' } : (cfgTpl(k) ? { template: cfgTpl(k), tplSource: 'config' } : { template: def, tplSource: 'default' });
  const dow = tashkentDow(now);
  function base(r, key, def) {
    const window = nsWindow(r) || baseWin;
    const inWin = inWindow(window, now);
    const p = Object.assign({ run: false, reason: '', window, inWindow: inWin }, pickTpl(r, key, def));
    if (!r) p.reason = 'sozlama qatori yo‘q';
    else if (r.enabled !== true) p.reason = 'o‘chirilgan';
    else if (!inWin && !o.ignoreWindow) p.reason = window ? `tinch soat (faqat ${window[0]}:00–${window[1]}:00)` : 'tinch soat';
    return p;
  }
  const rn = by.new_invoice || null;
  const pn = base(rn, 'new', DEF_NEW);
  const lb = Number((rn && rn.lookbackDays) || S.newLookbackDays || 14);
  pn.lookbackDays = (Number.isFinite(lb) && lb > 0) ? Math.min(60, Math.floor(lb)) : 14;
  const daysN = nsDays(rn, [0, 1, 2, 3, 4, 5, 6]);
  const en = Date.parse(String((rn && rn.enabledAt) || ''));
  pn.since = null;
  if (!pn.reason) {
    if (!daysN.includes(dow)) pn.reason = daysN.length ? `bugun (${DOW_UZ[dow]}) yuborish kuni emas` : 'hech qaysi kun tanlanmagan';
    else if (!Number.isFinite(en)) pn.reason = 'yoqilgan vaqti noma’lum — Sozlamalarda o‘chirib, qayta yoqing';
    else { pn.since = new Date(Math.max(now - pn.lookbackDays * 864e5, en)).toISOString(); pn.run = true; }
  }
  pn.days = daysN;
  pn.tgTemplate = nsTg(rn);
  const rd = by.debt_reminder || null;
  const pd = base(rd, 'debt', DEF_DEBT);
  pd.days = nsDays(rd, Array.isArray(S.reminderDays) ? S.reminderDays.map(Number) : [1, 4]);
  // To'lov muddati — har oyning 10-sanasi (egasi qarori 2026-11-30): 10-sanagacha to'lanmagan faktura hali qarz emas, shuning uchun
  //   qarz eslatmasi kuni 10 dan oldin bo'lmaydi (sozlamada 1–9 saqlangan bo'lsa ham — 10; kechroq kun, masalan 15 — ruxsat).
  const dm = Number((rd && rd.dayOfMonth) || S.reminderDayOfMonth || DEBT_DUE_DAY);
  pd.dayOfMonth = (Number.isInteger(dm) && dm >= DEBT_DUE_DAY && dm <= 28) ? dm : DEBT_DUE_DAY;
  pd.dayOk = pd.days.includes(dow);
  if (!pd.reason) {
    if (!pd.dayOk) pd.reason = pd.days.length ? `bugun (${DOW_UZ[dow]}) eslatma kuni emas` : 'hech qaysi kun tanlanmagan';
    else pd.run = true;
  }
  pd.tgTemplate = nsTg(rd);
  // PKG-10: «To'lov qabul qilindi» va sinf e'loni (navbatdan) — yoqilgan bo'lsa, soat oralig'ida. To'lov xabari SMS bilan
  //   FAQAT faol (Eskiz tasdiqlagan) matn bo'lsa (standart SMS matni yo'q); e'lon — faqat Telegram.
  const queuePlan = (r) => { const p = base(r, '', ''); p.enabled = !!(r && r.enabled === true); p.run = p.enabled && !p.reason;
    p.smsTemplate = nsText(r); p.tgTemplate = nsTg(r); delete p.template; delete p.tplSource; return p; };
  const pp = queuePlan(by.payment_received || null), pa = queuePlan(by.announce || null);
  return { ok: true, new: pn, debt: pd, payment: pp, announce: pa };
}

module.exports = { makeEskiz, normMobile, canonMobile, smsName, DEF_NEW, DEF_DEBT, DEF_OTP, DEF_TG, fmtSom, fmtMonth, fillTpl, tashkentDay, tashkentDayStartISO, tashkentHour, tashkentDow, sendWindow, inSendWindow, inWindow, orderDebtCandidates, definitelyNotSent, sendStatus,
  smsParts, NOTIFY_IDS, nsWindow, nsDays, resolveAutoPlan };
