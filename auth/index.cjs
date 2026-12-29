/**
 * Iqror — AUTH serveri (telefon + parol + OTP).  SERVER tomoni, maxfiy kalitlar faqat shu yerda.
 * -------------------------------------------------------------------
 * Identifikator: telefon (+998XXXXXXXXX) -> sintetik email '998XXXXXXXXX@phone.<domen>'.
 *   ⚠️ SMS (OTP kodi) FAQAT O'zbekiston raqamlariga yuboriladi (maktab qoidasi): chet el raqami bilan ro'yxat /
 *   parol tiklash / telefon almashtirish — aniq xabar bilan rad (Email yoki Google bilan kirish mumkin).
 * Parol: Supabase Auth (bcrypt) — biz PAROL SAQLAMAYMIZ. OTP: Eskiz SMS, hash holida otp_codes'da.
 * service_role (RLS chetlab) + anon (login/parol-tekshiruv) mijozlari.
 *
 * ⚠️ Tashqi yo'l: /authapi/*  (nginx). «/auth/» BAND — u Supabase GoTrue (kong:8000)ga ketadi.
 *    Port 8792 (8790=to'lov, 8791=AI band). Server yo'lning OXIRGI bo'lagi bo'yicha marshrutlaydi,
 *    shu sabab /authapi/ yoki / prefiksdan qat'i nazar ishlaydi.
 *
 * Endpointlar (nginx /authapi/* -> 127.0.0.1:8792):
 *   POST /auth/request-otp        { phone, purpose:'register'|'reset'|'change_phone', jwt?, password? }  (change_phone: jwt VA joriy parol)
 *   POST /auth/verify-otp         { phone, purpose, code }                 -> { ok, ticket }
 *   POST /auth/register           { ticket, password, firstName, lastName, role:'staff'|'parent' }  (eski sahifa: 'teacher' = 'staff')
 *   POST /auth/login              { phone, password }                      -> { ok, access_token, refresh_token }
 *   POST /auth/reset-confirm      { ticket, newPassword }
 *   POST /auth/change-phone-confirm { ticket }
 *   POST /auth/sms-remind         { jwt, studentId, preview? }            -> qarzdor ota-onasiga SMS eslatma (sms-remind.cjs)
 *   POST /auth/sms-remind-batch   { jwt, studentIds:[≤50], preview? }    -> «Qarzdorlar»da belgilanganlarga (sms-remind.cjs)
 *   POST /auth/sms-tpl-check      { jwt, texts:{ new_invoice?, debt_reminder?, manual_remind? } } -> Eskiz shabloniga
 *                                 mosligi (faqat Direktor / xabarnoma muharriri; HECH NARSA yubormaydi — sms-tpl-check.cjs)
 *   POST /auth/block-user         { jwt, uid }   POST /auth/unblock-user { jwt, uid }  -> hisobni bloklash (user-admin.cjs)
 *   POST /auth/tg-webhook         Telegram update (X-Telegram-Bot-Api-Secret-Token sarlavhasi — config.telegram.webhookSecret)
 *   POST /auth/tg-link-start      { jwt, kind?:'parent'|'staff' } -> bir martalik havola t.me/<bot>?start=<token> (10 daqiqa)
 *   POST /auth/tg-link-status     { jwt } -> o'z Telegram bog'lanishlari holati      POST /auth/tg-unlink { jwt, linkId? }
 *                                 (telegram-bot.cjs; bot ulanmagan bo'lsa — «Telegram sozlanmagan»)
 *   POST /auth/tg-bot-status      { jwt }        -> bot ulanganmi, @nomi, webhook holati (KALITSIZ; faqat faol direktor)
 *   POST /auth/tg-bot-save        { jwt, token } -> kalitni getMe bilan tekshirib, webhook o'rnatib, bazaga (service_role) yozadi
 *   POST /auth/tg-bot-disconnect  { jwt }        -> webhook o'chiriladi, kalit bazadan o'chiriladi (tg-bot-admin.cjs)
 *   POST /auth/hik-status|hik-enroll|hik-remove   { jwt, … } -> Face ID qurilmasiga xodim qo'shish / o'chirish (Direktor, HR; hik-admin.cjs)
 *   POST /auth/hik-agent-next|hik-agent-done      { agentKey, … } -> maktabdagi agent (hik-agent/agent.cjs) navbatdan vazifa oladi
 *   GET  /auth/health             -> ok   (ommaviy, hech qanday ma'lumotsiz)
 *   GET  /auth/health/deep        Authorization: Bearer <direktor JWT> -> xizmatlar holati (health.cjs)
 *   SMS ANIQ yuborilmasa (Eskiz rad etdi 4xx, ulanib/kirib bo'lmadi) request-otp -> { ok:false, smsFailed:true, error } —
 *   urinish limitga sanalmaydi, «Qayta yuborish» darhol. Natija NOANIQ bo'lsa (Eskiz 5xx, ~8 s javobsiz, so'rov yetgandan
 *   keyin uzilish — SMS kechikib kelishi mumkin) -> { ok:true, smsUncertain:true, warning, resendAfter } — kod faol (kech
 *   kelgan SMS ishlaydi), urinish limitga va 60 s kutishga SANALADI. Ishonchli (maktab) IP'lar — auth.otpTrustedIps (net.cjs).
 *   Bloklangan hisob (users.status='blocked'): login -> { ok:false, status:'blocked' } (urinish sanalmaydi); parolni
 *   tiklash — SMS yuborilmaydi (noma'lum raqam kabi javob); telefon almashtirish — rad.
 *   audit 2026-12-15: telefonga faqat uning sintetik email'li auth hisobi qatori (users.id) egalik qiladi (A10-F1); login lockout —
 *   telefon + IP, telefon bo'yicha umumiy chegara bilan (A10-F2); OTP — butun tizim bo'yicha soatlik / kunlik chegara (A10-F3).
 *
 * Ishga tushirish:  cp config.example.json config.json (to'ldiring) ; node index.cjs
 * Batafsil: README.md
 */
const fs = require('fs');
const http = require('http');
const path = require('path');
const L = require('./lib.cjs');
const N = require('./net.cjs');
const { DEF_OTP, definitelyNotSent } = require('../payments/sms.cjs');

const MAX_BODY = 64e3;   // auth payloadlari kichik — 64 KB yetarli
function readBody(req, limit) {
  const max = Number(limit) > 0 ? Number(limit) : MAX_BODY;
  return new Promise(resolve => {
    const chunks = []; let len = 0, done = false, tooLarge = false;
    const finish = () => { if (done) return; done = true; resolve({ raw: tooLarge ? '' : Buffer.concat(chunks).toString('utf8'), tooLarge }); };
    req.on('data', c => { len += c.length; if (len > max) { tooLarge = true; try { req.destroy(); } catch (_) {} return finish(); } chunks.push(c); });
    req.on('end', finish); req.on('error', finish); req.on('aborted', finish); req.on('close', finish);
  });
}
function parseBody(raw, ctype) {
  if ((ctype || '').includes('application/json')) { try { return JSON.parse(raw || '{}'); } catch (_) { return {}; } }
  return Object.fromEntries(new URLSearchParams(raw || ''));
}
// Logда telefonni qisman yashirish (PII).
const redactPhone = p => { const d = String(p || '').replace(/\D/g, ''); return d.length >= 6 ? d.slice(0, 5) + '***' + d.slice(-2) : '***'; };

// =====================================================================
// SOF-ROQ handlerlar fabrikasi — deps inject qilinadi (test uchun soxta sb/anon/admin/eskiz).
//   sb    : service_role supabase mijozi (.from(...), RLS chetlab)
//   anon  : (ip?) => anon supabase mijozi (signInWithPassword — parol tekshiruvi/login; ip — mijoz IP'si, auth.gotrueUrl'da uzatiladi)
//   admin : service_role mijoz (admin.auth.admin.createUser/updateUserById/deleteUser)
//   eskiz : { send(phone,msg) } yoki null (DRY)
//   verifyJwt(jwt) -> uid|null
// =====================================================================
function makeHandlers(deps) {
  const { sb, anon, admin, eskiz, verifyJwt, cfg } = deps;
  const C = cfg || {};
  const HMAC = C.hmacSecret || '';
  // S1 qo'shimcha himoya: ishga tushirishdagi tekshiruvni chetlab makeHandlers to'g'ridan-to'g'ri chaqirilsa ham, namunadagi
  //   kalit bilan ticket/OTP imzolanmaydi (fail-closed). Qiymat jurnalga yozilmaydi.
  if (require('../server/secret-check.cjs').looksLikePlaceholder(HMAC)) throw new Error('auth: hmacSecret namunadagi matn yoki bo\'sh');
  const DOMAIN = C.phoneEmailDomain || 'phone.iqroacademy.uz';
  const OTP_TTL = Number(C.otpTtlSec || 180);
  const OTP_MAX_ATTEMPTS = Number(C.otpMaxAttempts || 5);
  const OTP_RESEND = Number(C.otpResendSec || 60);
  const OTP_MAX_HOUR = Number(C.otpMaxPerHour || 5);
  const OTP_MAX_IP_HOUR = Number(C.otpMaxPerIpHour || 20);   // bitta IP soatiga qancha OTP so'rovi (SMS flood)
  // Maktab Wi‑Fi'si: ko'p ota-ona/xodim BITTA tashqi IP'dan ro'yxatdan o'tadi — ishonchli IP (otpTrustedIps: aniq IP yoki
  //   CIDR) uchun IP limiti otpMaxPerTrustedIpHour (standart 300). Telefon bo'yicha limit (otpMaxPerHour) O'ZGARMAYDI.
  const OTP_MAX_TRUSTED_IP_HOUR = Number(C.otpMaxPerTrustedIpHour || 300);
  const TRUSTED = N.ipMatcher(C.otpTrustedIps);
  const SMS_TIMEOUT = Number(C.otpSmsTimeoutMs || 8000);   // Eskiz javob bermasa — ~8 s dan keyin «SMS yuborilmadi»
  const SMS_FAILED = 'SMS yuborilmadi. Birozdan so‘ng qayta urinib ko‘ring yoki maktabga murojaat qiling.';
  // Eskiz javobi noaniq (SMS navbatga qo'yilgan bo'lishi mumkin) — kod faol, foydalanuvchi kodni kiritish bosqichiga o'tadi.
  const SMS_UNCERTAIN = `SMS kechikishi mumkin: kod bir necha daqiqada kelmasa, ${OTP_RESEND} soniyadan so‘ng «Qayta yuborish»ni bosing yoki maktabga murojaat qiling.`;
  // Umumiy (butun tizim: barcha raqam va IP) OTP chegarasi — audit 2026-12-15 (A10-F3). Ro'yxatdan o'tish kodi login'siz istalgan
  //   ro'yxatda yo'q 998 raqamga yuboriladi: ko'p IP / ko'p raqamdan SMS «pompalash» (toll fraud) xarajati telefon/IP limitlaridan
  //   tashqari shu bilan ham cheklanadi. Oshsa — aniq rad (SMS yuborilmaydi, kod yozilmaydi) va jurnalda ogohlantirish.
  const OTP_MAX_GLOBAL_HOUR = Number(C.otpMaxGlobalPerHour || 400);
  const OTP_MAX_GLOBAL_DAY = Number(C.otpMaxGlobalPerDay || 2000);
  // Xavfsizlik tekshiruvi 2026-12-22 (№1): ro'yxatdan o'tish kodlari umumiy chegaraning faqat bir qismini (standart 60%) oladi —
  //   begona odam ro'yxat kodlarini «pompalab» parol tiklash va telefon almashtirishni hamma uchun to'xtatib qo'ya olmaydi.
  const OTP_MAX_REG_HOUR = Math.min(OTP_MAX_GLOBAL_HOUR, Number(C.otpMaxRegisterPerHour || Math.floor(OTP_MAX_GLOBAL_HOUR * 0.6)));
  const OTP_MAX_REG_DAY = Math.min(OTP_MAX_GLOBAL_DAY, Number(C.otpMaxRegisterPerDay || Math.floor(OTP_MAX_GLOBAL_DAY * 0.6)));
  // (№2) «Bu telefon ro'yxatdan o'tganmi» tekshiruvi (ro'yxat kodi so'ralganda) — IP (IPv6: /64) bo'yicha soatiga shuncha marta:
  //   raqamlar ro'yxatini cheksiz terib yig'ib bo'lmasin. Odatdagi foydalanuvchi bir-ikki marta so'raydi.
  const REG_CHECK_MAX_IP_HOUR = Number(C.registerCheckMaxPerIpHour || 30);
  const OTP_BUSY = 'SMS kod yuborish vaqtincha to‘xtatildi (juda ko‘p so‘rov). Birozdan so‘ng urinib ko‘ring yoki maktabga murojaat qiling.';
  const BLOCKED_MSG = 'Hisobingiz bloklangan. Administratorga murojaat qiling.';
  const TICKET_TTL = Number(C.ticketTtlSec || 600);
  // Login lockout — audit 2026-12-15 (A10-F2): xatolar TELEFON + IP bo'yicha sanaladi (loginMaxFails, 15 daqiqada 10) — begona
  //   joydan ataylab kiritilgan xato parollar egasini HAMMA joydan bloklab qo'ymaydi (avval faqat telefon bo'yicha edi). Ko'p IP'dan
  //   taqsimlangan parol tanlashga qarshi — telefon bo'yicha UMUMIY chegara (loginMaxFailsPerPhone, standart 50; loginMaxFails'dan kam emas).
  const LOGIN_MAX_FAILS = Number(C.loginMaxFails || 10);
  const LOGIN_MAX_FAILS_PHONE = Math.max(LOGIN_MAX_FAILS, Number(C.loginMaxFailsPerPhone || 50));
  const LOGIN_LOCK_MIN = Number(C.loginLockMin || 15);
  const OTP_TPL = C.otpTemplate || DEF_OTP;
  const DRY = !eskiz;
  // Ro'yxatdagi rol: 'staff' = umumiy xodim (aniq rol — teacher/kassir/qorovul... — admin tasdiqlashda beriladi), 'parent'.
  //   'teacher' — ESKI sahifa (c29e5b5 gacha «O‘qituvchi» tugmasi; brauzerda uzoq ochiq qolgan / keshlangan sahifa) — u ham
  //   XODIM sifatida qabul qilinadi («Noto‘g‘ri rol» bilan ro'yxat yarmida to'xtab qolmasin). Boshqa qiymat (admin,
  //   director...) — rad: mijoz yuqori rolni tanlay olmaydi.
  const ROLE_ALIAS = new Map([['staff', 'staff'], ['teacher', 'staff'], ['parent', 'parent']]);
  const PURPOSES = new Set(['register', 'reset', 'change_phone']);
  const BAD_PHONE = 'Telefon raqam noto‘g‘ri. O‘zbekiston raqamini kiriting: +998 90 123 45 67.';
  // SMS (OTP kodi) FAQAT O'zbekiston raqamlariga — chet el raqami ma'lumot sifatida to'g'ri, lekin kod yuborilmaydi.
  const UZ_ONLY = 'SMS kod faqat O‘zbekiston raqamlariga yuboriladi. O‘zbekistondagi raqamingizni (+998 …) kiriting yoki «Email yoki Google bilan» kiring.';

  const nowISO = () => new Date().toISOString();
  // Xotiradagi siljuvchi oyna (kalit -> vaqt belgilari): IPv6 /64 bo'yicha limitlar uchun (otp_codes.ip ustunida to'liq manzil
  //   saqlanadi — bazadagi IP limiti har yangi IPv6 manzilni alohida sanardi). Xizmat qayta ishga tushsa nolga qaytadi.
  function makeWindow(ms) {
    const m = new Map();
    const live = (k, now) => (m.get(k) || []).filter(t => now - t < ms);
    return {
      count(k) { const a = live(k, Date.now()); if (a.length) m.set(k, a); else m.delete(k); return a.length; },
      add(k) {
        const now = Date.now(), a = live(k, now); a.push(now); m.set(k, a);
        if (m.size > 20000) for (const [kk, v] of m) if (!v.some(t => now - t < ms)) m.delete(kk);
      },
      remove(k) { const a = m.get(k); if (a && a.length) { a.pop(); if (!a.length) m.delete(k); } },
    };
  }
  const OTP_NET = makeWindow(3600e3);     // yuborilgan kodlar — IP kaliti bo'yicha
  const REG_CHECK = makeWindow(3600e3);   // ro'yxat tekshiruvlari — IP kaliti bo'yicha
  // (№8) Ticket BIR MARTALIK: muvaffaqiyatli ishlatilgach shu ticket qayta qabul qilinmaydi (muddati — TICKET_TTL — tugaguncha
  //   xotirada saqlanadi). Avval 10 daqiqa ichida bir ticket bilan parolni qayta-qayta almashtirish mumkin edi.
  const USED_TICKETS = new Map();
  const ticketUsed = tk => {
    const now = Date.now();
    for (const [k, e] of USED_TICKETS) if (e < now) USED_TICKETS.delete(k);
    return USED_TICKETS.has(String(tk || ''));
  };
  const markTicketUsed = tk => USED_TICKETS.set(String(tk || ''), Date.now() + (TICKET_TTL + 60) * 1000);
  async function userByPhone(phone) {
    const { data } = await sb.from('users').select('*').eq('phone', phone).limit(1);
    return (data && data[0]) || null;
  }
  // Qator topilmasa — null; baza xatosida — istisno (o'qilmagan qator «hisob yo'q» deb olinmasin).
  async function userById(uid) {
    const { data, error } = await sb.from('users').select('*').eq('id', String(uid)).limit(1);
    if (error) throw new Error('users o‘qilmadi: ' + String(error.code || error.message || '').slice(0, 80));
    return (data && data[0]) || null;
  }
  // Ogohlantirish jurnali — bir turdagi qator daqiqasiga ko'pi bilan bir marta (hujum paytida jurnal to'lib ketmasin).
  const warnAt = new Map();
  const warnRare = (kind, ...a) => { const t = Date.now(); if (t - (warnAt.get(kind) || 0) < 60e3) return; warnAt.set(kind, t); console.error(...a); };
  // TELEFON EGASI — audit 2026-12-15 (A10-F1). users.phone qatoriga FAQAT shu telefonning SINTETIK email'li auth hisobi
  //   (users.id = auth_uid_by_email(phoneToEmail(phone))) bo'lsa ishoniladi. Avval mijoz o'z qatoriga begona telefonni yozib qo'ya
  //   olardi (users_ins — endi reports-roles.sql'da yopiq): bunday (eski) qator parolni tiklash / ro'yxatdan o'tishda telefon
  //   egasi deb olinmaydi. Natija: { row, trusted, unknown } — unknown: auth bazasini o'qib bo'lmadi (rpc xatosi).
  async function phoneUser(canon) {
    const row = await userByPhone(canon);
    if (!row) return { row: null, trusted: false };
    let uid;
    try {
      const { data, error } = await sb.rpc('auth_uid_by_email', { p_email: L.phoneToEmail(canon, DOMAIN) });
      if (error) { console.error('auth_uid_by_email fail:', error.code || '', error.message || error); return { row, trusted: false, unknown: true }; }
      uid = data ? String(data) : '';
    } catch (e) { console.error('auth_uid_by_email exc:', e && e.message); return { row, trusted: false, unknown: true }; }
    const trusted = !!uid && String(row.id) === uid;
    if (!trusted) console.error('⚠️ telefon boshqa hisob qatorida (sintetik email egasi emas) — ishonilmaydi:', redactPhone(canon), 'users.id=' + String(row.id));
    return { row, trusted };
  }
  const REG_TAKEN = { ok: false, error: 'Bu telefon allaqachon ro‘yxatdan o‘tgan. Kirish sahifasiga o‘ting.', redirect: 'login' };
  // Telefon users'da boshqa (telefon egasi bo'lmagan) hisobga yozilgan — «kirish sahifasiga o'ting» emas (u yerda kira olmaydi).
  const REG_FOREIGN = { ok: false, error: 'Bu telefon raqam tizimda boshqa hisobga yozilgan. Ro‘yxatdan o‘tish uchun maktab ma’muriyatiga murojaat qiling.' };
  // Hisob bloklanganmi (user-block.sql: status='blocked') — uid bo'yicha.
  async function isBlockedUid(uid) {
    const { data } = await sb.from('users').select('id,status').eq('id', String(uid)).limit(1);
    return !!(data && data[0] && String(data[0].status || '') === 'blocked');
  }
  // GoTrue taqig'i (POST /block-user — ban_duration): parol bilan kirishda error.code 'user_banned' («User is banned»).
  const isBanned = e => !!e && (String(e.code || e.error_code || '') === 'user_banned' || /\buser is banned\b/i.test(String(e.message || e.msg || '')));
  // GoTrue javob bera olmadi yoki so'rov chegarasi (audit 2026-12-15, A10-F2): nginx / GoTrue limiti (429), 5xx, tarmoq xatosi, JSON
  //   bo'lmagan javob (supabase-js: AuthRetryableFetchError / AuthUnknownError). Bu «parol noto'g'ri» EMAS — urinish sanalmaydi
  //   (aks holda limit yoki uzilish egasini xato parol deb bloklardi).
  const isAuthUnavailable = e => !!e && (e.name === 'AuthRetryableFetchError' || e.name === 'AuthUnknownError'
    || String(e.code || e.error_code || '') === 'over_request_rate_limit' || Number(e.status) === 429 || Number(e.status) >= 500);
  const AUTH_BUSY = 'Kirish xizmati vaqtincha band. Birozdan so‘ng qayta urinib ko‘ring.';
  // Telefon almashtirish — JORIY PAROL bilan (server talabi). Ochiq qolgan seansning o'zi bilan raqam almashtirib, keyin «Parolni
  //   unutdingizmi?» orqali hisobni olib qo'yib bo'lmasin. Parol shu hisobning kirish emaili bilan tekshiriladi (telefon hisobi —
  //   sintetik email, eski email hisobi — o'z emaili). Xato parol: hisob bo'yicha 15 daqiqada (LOGIN_LOCK_MIN) CHANGE_PW_MAX marta.
  //   Paroli yo'q hisob (faqat Google) — raqamni administrator o'zgartiradi. Natija: null (parol to'g'ri) | tayyor rad javobi.
  const CHANGE_PW_MAX = Number(C.changePhoneMaxFails || 5);
  const PW_TRY = makeWindow(LOGIN_LOCK_MIN * 60e3);
  const CHANGE_CHECK_MAX = Number(C.changePhoneMaxPerHour || 10);   // bitta hisob soatiga nechta raqamni so'rab ko'ra oladi
  const CHANGE_CHECK = makeWindow(3600e3);
  async function checkPassword(uid, password, ip) {
    if (!password) return { ok: false, needPassword: true, error: 'Telefonni almashtirish uchun joriy parolni kiritish kerak. Parol maydoni ko‘rinmasa — sahifani yangilang (Ctrl+F5) va qaytadan urinib ko‘ring.' };
    if (PW_TRY.count(uid) >= CHANGE_PW_MAX) return { ok: false, locked: true, error: `Juda ko‘p urinish. ${LOGIN_LOCK_MIN} daqiqadan so‘ng urinib ko‘ring.` };
    PW_TRY.add(uid);                                     // parallel so'rovlar ham sanaladi (tekshiruvdan OLDIN)
    const back = r => { PW_TRY.remove(uid); return r; };   // parol xatosi bo'lmagan natija — sanalmaydi
    let au = null;
    try {
      const { data, error } = await admin.auth.admin.getUserById(uid);
      if (error || !data || !data.user) { console.error('getUserById fail:', String((error && (error.status || error.code)) || ''), String((error && error.message) || '').slice(0, 120)); return back({ ok: false, error: AUTH_BUSY }); }
      au = data.user;
    } catch (e) { console.error('getUserById exc:', String((e && e.message) || e).slice(0, 120)); return back({ ok: false, error: AUTH_BUSY }); }
    const provs = ((au.app_metadata && au.app_metadata.providers) || []).map(String);
    const NO_PW = { ok: false, error: 'Bu hisobga parol o‘rnatilmagan (Google bilan kiriladi) — telefonni administrator o‘zgartiradi.' };
    if (!au.email) return back(NO_PW);
    const cl = anon(ip);
    const { data, error } = await cl.auth.signInWithPassword({ email: au.email, password: String(password) });
    if (error || !data || !data.session) {
      if (isBanned(error)) return back({ ok: false, status: 'blocked', error: BLOCKED_MSG });
      if (isAuthUnavailable(error)) return back({ ok: false, error: AUTH_BUSY });
      return (provs.length && !provs.includes('email')) ? NO_PW : { ok: false, wrongPassword: true, error: 'Joriy parol noto‘g‘ri.' };
    }
    try { if (cl.auth.signOut) await cl.auth.signOut({ scope: 'local' }); } catch (_) {}   // faqat tekshiruv uchun ochilgan seans yopiladi
    const got = String((data.session.user && data.session.user.id) || (data.user && data.user.id) || '');
    return back(got === String(uid) ? null : { ok: false, error: 'Joriy parol noto‘g‘ri.' });
  }
  async function requestOtp(body) {
    const canon = L.normPhone(body.phone);
    if (!canon) return { ok: false, error: BAD_PHONE };
    const purpose = String(body.purpose || '');
    if (!PURPOSES.has(purpose)) return { ok: false, error: 'Noto‘g‘ri so‘rov.' };
    // Chet el raqami — SMS yuborilmaydi (bazaga qarashdan OLDIN: reset'da enumeration ham yo'q).
    if (canon.slice(0, 3) !== '998') return { ok: false, error: UZ_ONLY };

    // (1) Maqsad bo'yicha TERMINAL tekshiruvlar — anti-abuse chegaralaridan OLDIN, foydalanuvchiga
    //     eng aniq xabar berish uchun (masalan «allaqachon ro'yxatdan o'tgan» — 60s throttle yashirmasin).
    let uid = null;
    const ip = String(body._ip || '').slice(0, 64);
    const ipk = N.ipKey(ip);
    if (purpose === 'register' && ipk) {
      const mx = TRUSTED.has(ip) ? OTP_MAX_TRUSTED_IP_HOUR : REG_CHECK_MAX_IP_HOUR;
      if (REG_CHECK.count(ipk) >= mx) return { ok: false, error: 'Juda ko‘p so‘rov. Keyinroq urinib ko‘ring.' };
      REG_CHECK.add(ipk);
    }
    if (purpose === 'register') {
      // Spec: telefon band bo'lsa ANIQ ayt + login'ga yo'naltir (bu yerda enumeration ATAYLAB). Telefon egasi bo'lmagan hisob
      //   qatoridagi telefon (A10-F1) — «kirish»ga emas, maktabga yo'naltiriladi (u yerda kira olmaydi).
      const pu = await phoneUser(canon);
      if (pu.row) return (pu.trusted || pu.unknown) ? { ...REG_TAKEN } : { ...REG_FOREIGN };
    } else if (purpose === 'reset') {
      // Enumeration'ni oldini olish: user bo'lmasa ham ok (SMS yubormaymiz, otp yozmaymiz). Bloklangan hisob — xuddi shunday:
      //   parolni tiklash uni ochmaydi (pulli SMS behuda ketmasin); kirishga urinsa — «Hisobingiz bloklangan» deyiladi.
      //   Telefon egasi bo'lmagan qator (A10-F1) — topilmagandek: kod yuborilmaydi (begona hisob parolini tiklab bo'lmaydi).
      const pu = await phoneUser(canon);
      const u = pu.trusted ? pu.row : null;
      if (!u || String(u.status || '') === 'blocked') return { ok: true, resendAfter: OTP_RESEND };
    } else if (purpose === 'change_phone') {
      uid = await verifyJwt(body.jwt);
      if (!uid) return { ok: false, error: 'Avval tizimga kiring.' };
      if (await isBlockedUid(uid)) return { ok: false, status: 'blocked', error: BLOCKED_MSG };   // muddati tugamagan JWT bilan ham
      const bad = await checkPassword(uid, body.password, String(body._ip || '').slice(0, 64));
      if (bad) return bad;
      // «Bu telefon band» javobi bilan raqamlar ro'yxatini terib bo'lmasin: har hisobga soatiga cheklangan son (band raqam ham sanaladi).
      if (CHANGE_CHECK.count(uid) >= CHANGE_CHECK_MAX) return { ok: false, error: 'Juda ko‘p so‘rov. Bir soatdan so‘ng urinib ko‘ring.' };
      CHANGE_CHECK.add(uid);
      if (await userByPhone(canon)) return { ok: false, error: 'Bu telefon band.' };
    }

    // (2) Anti-abuse: soatlik limit (telefon + IP), umumiy va ro'yxat chegarasi, 60 s qayta-yuborish — SMS yuboriladigan yo'lda.
    //   Tekshiruv va kod qatorini yozish BITTA tranzaksiyada, qulf ostida (public.otp_reserve — auth-hardening.sql): bir vaqtda
    //   kelgan so'rovlar ketma-ket sanaladi. Avval qatorlar o'qilib, keyin yozilardi — parallel so'rovlar limitdan oshib ketardi.
    const code = L.genCode();
    const codeHash = L.hmacCode(HMAC, canon, purpose, code);
    const expiresAt = new Date(Date.now() + OTP_TTL * 1000).toISOString();
    // Yangi kod avval «yuborilmoqda» holida yoziladi (consumed=true — tekshirib BO'LMAYDI): SMS Eskiz'ga yetib borgandagina
    //   faollashadi. Qator limitlarga va «qayta yuborish» kutishiga SMS yuborilayotgan paytda ham sanaladi (parallel so'rov
    //   ikkinchi SMS yubormasin). SMS ANIQ yuborilmasa — qator O'CHIRILADI: bu urinish soatlik/IP limitiga va 60 s kutishga
    //   SANALMAYDI, oldingi (yetib borgan) kod esa amal qilaveradi. Natija NOANIQ bo'lsa (SMS ketgan bo'lishi mumkin) — kod
    //   yuborilgandek faollashadi va SANALADI: aks holda Eskiz sekinlashganda (yoki 5xx qaytarib baribir yuborsa) har so'rov
    //   limitsiz haqiqiy SMS yuborardi, kech kelgan kod esa hech qachon ishlamasdi.
    // (№1) IPv6 — butun /64 tarmog'i bitta manba sifatida sanaladi (xotirada; joy so'rovdan OLDIN band qilinadi, rad bo'lsa qaytariladi).
    const ipMax = TRUSTED.has(ip) ? OTP_MAX_TRUSTED_IP_HOUR : OTP_MAX_IP_HOUR;
    const IP_FULL = 'Juda ko‘p so‘rov. Keyinroq urinib ko‘ring.';
    if (ipk && OTP_NET.count(ipk) >= ipMax) return { ok: false, error: IP_FULL };
    if (ipk) OTP_NET.add(ipk);
    let rsv = null;
    try {
      const { data, error } = await sb.rpc('otp_reserve', {
        p_phone: canon, p_purpose: purpose, p_hash: codeHash, p_expires: expiresAt, p_uid: uid, p_ip: ip,
        p_lim: { phoneHour: OTP_MAX_HOUR, ipHour: ip ? ipMax : 0, hour: OTP_MAX_GLOBAL_HOUR, day: OTP_MAX_GLOBAL_DAY,
          regHour: OTP_MAX_REG_HOUR, regDay: OTP_MAX_REG_DAY, resend: OTP_RESEND },
      });
      if (error) console.error('OTP reserve fail:', error.code || '', error.message || error, error.details || '', error.hint || '');
      else rsv = data;
    } catch (e) { console.error('OTP reserve exc:', (e && e.message) || e); }
    if (!rsv || !rsv.ok) {
      if (ipk) OTP_NET.remove(ipk);
      const why = String((rsv && rsv.reason) || ''), n = Number(rsv && rsv.n) || 0;
      if (why === 'phone') return { ok: false, error: `Soatiga ${OTP_MAX_HOUR} martadan ortiq kod so‘rab bo‘lmaydi. Keyinroq urinib ko‘ring.` };
      if (why === 'ip') return { ok: false, error: IP_FULL };
      if (why === 'hour' || why === 'day') {
        warnRare('otp-global', `⚠️ OTP UMUMIY LIMIT: ${why === 'hour' ? `soatlik ${n}/${OTP_MAX_GLOBAL_HOUR}` : `kunlik ${n}/${OTP_MAX_GLOBAL_DAY}`}`
          + ' — SMS kodlar vaqtincha yuborilmayapti (SMS «pompalash» bo‘lishi mumkin: otp_codes jadvalida ip / phone bo‘yicha tekshiring;'
          + ' chegara: auth.otpMaxGlobalPerHour / otpMaxGlobalPerDay).', 'maqsad:', purpose);
        return { ok: false, error: OTP_BUSY };
      }
      if (why === 'regHour' || why === 'regDay') {
        warnRare('otp-register', `⚠️ OTP: ro‘yxat kodlari chegarasi (${why === 'regHour' ? `soatlik ${n}/${OTP_MAX_REG_HOUR}` : `kunlik ${n}/${OTP_MAX_REG_DAY}`})`
          + ' — yangi ro‘yxat kodlari vaqtincha to‘xtatildi; parol tiklash ishlayveradi (chegara: auth.otpMaxRegisterPerHour / otpMaxRegisterPerDay).');
        return { ok: false, error: OTP_BUSY };
      }
      if (why === 'resend') { const wait = Math.max(1, Number(rsv.wait) || OTP_RESEND); return { ok: false, error: `Yangi kodni ${wait} soniyadan so‘ng so‘rang.`, resendAfter: wait }; }
      return { ok: false, error: 'Kod yuborishda xatolik. Qayta urinib ko‘ring.' };
    }
    // Shu so'rovning qatori — id bo'yicha (id qaytmasa: telefon + maqsad + kod xeshi bo'yicha).
    const rowId = rsv.id != null ? rsv.id : null;
    const mine = q => (rowId != null ? q.eq('id', rowId) : q.eq('phone', canon).eq('purpose', purpose).eq('codeHash', codeHash));

    const msg = String(OTP_TPL).replace('{code}', code);
    // SMS natijasi: 'sent' | 'failed' — Eskiz'ga ANIQ yetmagan (4xx rad, chet el/yaroqsiz raqam, kirish/ulanish xatosi —
    //   payments/sms.cjs definitelyNotSent) | 'unknown' — yetgan bo'lishi mumkin (5xx / id'siz javob — r.ambiguous; so'rov
    //   yuborilgandan keyingi uzilish yoki muddat; umumiy qat'iy chegara). sms_log'dagi 'failed' / 'unknown' bilan bir xil qoida.
    let outcome = 'sent';
    if (DRY) console.log('[DRY OTP]', redactPhone(canon), purpose, code);
    else {
      try {
        // Umumiy qat'iy chegara: Eskiz javobni juda sekin «tomchilatib» bersa ham foydalanuvchi ~SMS_TIMEOUT (+≤2 s) ichida
        //   javob oladi (sms.cjs muddati — ulanish/sukut bo'yicha). Kech qaytgan natija/xato e'tiborsiz (jurnalga yozilmaydi).
        let cap = null;
        const sendP = Promise.resolve().then(() => eskiz.send(canon, msg, { timeoutMs: SMS_TIMEOUT }));
        sendP.catch(() => {});
        const r = await Promise.race([sendP, new Promise(res => { cap = setTimeout(() => res({ ok: false, error: 'otp_timeout', ambiguous: true }), SMS_TIMEOUT + Math.min(2000, Math.ceil(SMS_TIMEOUT / 4))); })])
          .finally(() => clearTimeout(cap));
        if (!r || !r.ok) { outcome = (r && r.ambiguous) ? 'unknown' : 'failed'; console.error('OTP SMS', outcome === 'unknown' ? 'noaniq' : 'fail', redactPhone(canon), r && r.error, ((r && r.raw) || '').slice(0, 300)); }
      } catch (e) { outcome = definitelyNotSent(e) ? 'failed' : 'unknown'; console.error('OTP SMS exc', outcome === 'unknown' ? '(noaniq)' : '(yuborilmadi)', redactPhone(canon), (e && (e.message || String(e)) || '').slice(0, 300)); }
    }
    if (outcome === 'failed') {
      if (ipk) OTP_NET.remove(ipk);
      const { error: delErr } = await mine(sb.from('otp_codes').delete());
      if (delErr) console.error('OTP cleanup fail:', delErr.code || '', delErr.message || delErr);
      return { ok: false, smsFailed: true, error: SMS_FAILED };
    }
    // Faollashtirish: yangi kod — tekshirishga tayyor; oldingi ishlatilmagan kodlar bekor (faqat oxirgisi amal qilsin).
    const { error: actErr } = await mine(sb.from('otp_codes').update({ consumed: false }));
    if (actErr) { console.error('OTP activate fail:', actErr.code || '', actErr.message || actErr); return { ok: false, error: 'Kod yuborishda xatolik. Qayta urinib ko‘ring.' }; }
    const older = sb.from('otp_codes').update({ consumed: true }).eq('phone', canon).eq('purpose', purpose).eq('consumed', false);
    await (rowId != null ? older.neq('id', rowId) : older.neq('codeHash', codeHash));
    // Noaniq natija: kodni kiritish bosqichiga o'tiladi (SMS kelsa — ishlaydi), «Qayta yuborish» — odatdagi kutish bilan.
    if (outcome === 'unknown') return { ok: true, smsUncertain: true, warning: SMS_UNCERTAIN, resendAfter: OTP_RESEND };
    return { ok: true, resendAfter: OTP_RESEND };
  }

  async function verifyOtp(body) {
    const canon = L.normPhone(body.phone);
    const purpose = String(body.purpose || '');
    if (!canon || !PURPOSES.has(purpose)) return { ok: false, error: 'Noto‘g‘ri so‘rov.' };
    const hash = L.hmacCode(HMAC, canon, purpose, String(body.code || '').trim());
    // ATOMIK tekshiruv (otp_consume FOR UPDATE) — urinish sanog'i poyga (race) orqali chetlab
    //   o'tilmaydi; cap haqiqiy ishlaydi (brute-force yopiq). Hash serverда hisoblanadi.
    const { data, error } = await sb.rpc('otp_consume', { p_phone: canon, p_purpose: purpose, p_hash: hash, p_max: OTP_MAX_ATTEMPTS });
    if (error) return { ok: false, error: 'Server xatosi. Qayta urinib ko‘ring.' };
    const r = data || {};
    if (r.ok) {
      const payload = { phone: canon, purpose };
      if (purpose === 'change_phone') { payload.uid = r.uid; payload.newPhone = canon; }
      return { ok: true, ticket: L.signTicket(HMAC, payload, TICKET_TTL) };
    }
    if (r.nocode) return { ok: false, error: 'Kod topilmadi. «Qayta yuborish»ni bosing.' };
    if (r.expired) return { ok: false, expired: true, error: 'Kod muddati tugagan. «Qayta yuborish»ni bosing.' };
    if (r.locked && r.remaining === undefined) return { ok: false, locked: true, error: 'Juda ko‘p urinish. Kodni qayta yuboring.' };
    const remaining = r.remaining || 0;
    return { ok: false, remaining, locked: !!r.locked, error: 'Kod noto‘g‘ri.' + (remaining ? ` Qolgan urinish: ${remaining}.` : ' Kodni qayta yuboring.') };
  }

  // Xodim hisobini bazadagi staff/teachers yozuviga TELEFON bo'yicha AVTOMATIK bog'laydi.
  //   MOLIYAVIY XAVFSIZLIK: faqat aniq BITTA bo'sh moslik bog'lanadi (konservativ). Noaniqlik/band
  //   -> bog'lanmaydi (admin qo'lда hal qiladi). Maosh/davomat summalariga TEGMAYDI — faqat havola.
  //   service_role bilan ishlaydi (RLS chetlab) — bog'lashni FAQAT server/admin o'rnatadi.
  async function linkStaffAccount(uid, canon) {
    const rows = [];
    // HR yozuvlarini o'qiymiz. supabase-js so'rov XATOSINI (timeout/RLS/schema-cache/reset) THROW
    //   QILMAYDI — {data:null,error} qaytaradi. Shuning uchun .error'ni ANIQ tekshiramiz va xato
    //   bo'lsa FAIL-CLOSED (bog'lamaymiz): qisman ro'yxat ambiguity/taken guardни chetlab,
    //   noto'g'ri (boshqa odamга) bog'lashга olib kelardi — moliyaviy xato.
    const { data: st, error: stErr } = await sb.from('staff').select('*');
    if (stErr) { console.error('staff link fetch fail (staff)', stErr.code || '', (stErr.message || '').slice(0, 120)); return { status: 'fetch_fail' }; }
    (st || []).forEach(r => rows.push({ table: 'staff', id: r.id, code: r.staffId || '', phone: r.phone, name: r.name || '', pos: r.position || '', userUid: r.userUid || '' }));
    const { data: te, error: teErr } = await sb.from('teachers').select('*');
    if (teErr) { console.error('staff link fetch fail (teachers)', teErr.code || '', (teErr.message || '').slice(0, 120)); return { status: 'fetch_fail' }; }
    (te || []).forEach(r => rows.push({ table: 'teacher', id: r.id, code: r.teacherId || '', phone: r.phone, name: r.name || '', pos: 'O‘qituvchi', userUid: r.userUid || '' }));
    const res = L.matchStaffByPhone(canon, rows);
    if (res.status !== 'linked') return { status: res.status };     // none | ambiguous | taken -> bog'lanmaydi
    const m = res.match;
    const tbl = m.table === 'teacher' ? 'teachers' : 'staff';
    // 1) Teskari havola — FAQAT yozuv HALI BO'SH bo'lsa (userUid null yoki ''). Bu SHARTLI yozish
    //    read->write orasida boshqa admin bog'lab qo'ygan bo'lsa clobber qilmaydi (TOCTOU yopiq).
    //    Hech qator o'zgarmasa -> konkurrent band qilibdi -> 'taken' (hech narsa yozilmagan, rollback shart emas).
    const { data: bref, error: be } = await sb.from(tbl).update({ userUid: uid }).eq('id', m.id).or('userUid.is.null,userUid.eq.').select('id');
    if (be) { console.error('staff link backref fail', be.code || '', (be.message || '').slice(0, 120)); return { status: 'backref_fail' }; }
    if (!bref || !bref.length) return { status: 'taken' };
    // 2) To'g'ri havola (users). Xato bo'lsa — teskari havolani ORQAGA qaytaramiz (izchillik).
    const { error: fe } = await sb.from('users').update({ staffRefType: m.table, staffRefId: m.id, staffCode: m.code, linkedAt: nowISO(), linkedVia: 'auto' }).eq('id', uid);
    if (fe) { try { await sb.from(tbl).update({ userUid: null }).eq('id', m.id); } catch (_) {} console.error('staff link fwd fail', fe.code || '', (fe.message || '').slice(0, 120)); return { status: 'fwd_fail' }; }
    return { status: 'linked', table: m.table, id: m.id, code: m.code, name: m.name, pos: m.pos || '' };
  }

  async function register(body) {
    const t = L.verifyTicket(HMAC, body.ticket);
    if (!t || t.purpose !== 'register' || !t.phone || ticketUsed(body.ticket)) return { ok: false, error: 'Tasdiqlash muddati tugagan. Qaytadan boshlang.' };
    const canon = t.phone;
    const role = ROLE_ALIAS.get(String(body.role == null ? '' : body.role).trim().toLowerCase()) || null;
    if (!role) return { ok: false, error: 'Noto‘g‘ri rol. Sahifani yangilang (Ctrl+F5) va «Xodim» yoki «Ota-ona»ni tanlab qaytadan urinib ko‘ring.' };
    const pv = L.validatePassword(body.password);
    if (!pv.ok) return { ok: false, error: pv.errors.join('. ') };
    const firstName = String(body.firstName || '').trim();
    const lastName = String(body.lastName || '').trim();
    if (!firstName || !lastName) return { ok: false, error: 'Ism va familiya majburiy.' };
    const pu = await phoneUser(canon);
    if (pu.row) return (pu.trusted || pu.unknown) ? { ...REG_TAKEN } : { ...REG_FOREIGN };   // A10-F1 (requestOtp bilan bir xil)

    const email = L.phoneToEmail(canon, DOMAIN);
    const displayName = (firstName + ' ' + lastName).trim();
    let cr = await admin.auth.admin.createUser({ email, password: String(body.password), email_confirm: true, user_metadata: { displayName } });
    if (cr.error) {
      // Email band. FAQAT haqiqiy YETIM (public.users qatori YO'Q) auth hisobini o'chirib qayta
      //   yaratamiz. Agar o'sha auth hisobda users qatori BO'LSA — bu TIRIK hisob (telefon
      //   o'zgartirish desync'i va h.k.) — uni O'CHIRMAYMIZ (aks holda hisobni yo'q qilardik).
      let orphanId = null;
      try { const { data } = await sb.rpc('auth_uid_by_email', { p_email: email }); orphanId = data || null; } catch (_) {}
      let orphanHasRow = false;
      if (orphanId) { const { data: ur } = await sb.from('users').select('id').eq('id', orphanId).limit(1); orphanHasRow = !!(ur && ur[0]); }
      if (orphanId && !orphanHasRow) {
        try { await admin.auth.admin.deleteUser(orphanId); } catch (_) {}
        cr = await admin.auth.admin.createUser({ email, password: String(body.password), email_confirm: true, user_metadata: { displayName } });
      }
      if (cr.error) return { ok: false, error: 'Bu telefon allaqachon ro‘yxatdan o‘tgan. Kirish sahifasiga o‘ting.', redirect: 'login' };
    }
    const uid = cr.data.user.id;
    const verified = (role === 'parent');                 // parent darhol faol; xodim admin tasdig'ini kutadi
    const status = (role === 'staff') ? 'pending' : 'active';
    const { error: uErr } = await sb.from('users').insert({
      id: uid, email, phone: canon, role, verified, status,
      firstName, lastName, name: displayName, createdAt: nowISO(), updatedAt: nowISO(),
    });
    if (uErr) { try { await admin.auth.admin.deleteUser(uid); } catch (_) {} return { ok: false, error: 'Ro‘yxatdan o‘tishda xatolik. Qayta urinib ko‘ring.' }; }
    // Xodim ro'yxatdan o'tganда — HR yozuviga telefon bo'yicha avtomatik bog'lash (registratsiyani BUZMAYDI).
    markTicketUsed(body.ticket);
    let linked = null;
    if (role === 'staff') { try { linked = await linkStaffAccount(uid, canon); } catch (e) { console.error('staff link exc', redactPhone(canon), (e && (e.message || String(e)) || '').slice(0, 200)); } }
    const isLinked = !!(linked && linked.status === 'linked');
    // HR maydonlari (kod/lavozim) — admin/HR qo'lda yozadigan matn: xabarga faqat XAVFSIZ matn sifatida (HTML belgilarisiz,
    //   qisqa) qo'shiladi — eski/keshlangan sahifalar xabarni innerHTML bilan ko'rsatadi.
    const plain = s => String(s == null ? '' : s).replace(/[<>&\u0000-\u001f]/g, '').trim().slice(0, 60);
    const lcode = isLinked ? plain(linked.code) : '', lpos = isLinked ? plain(linked.pos) : '';
    return {
      ok: true, role, verified, email, phone: canon, pending: role === 'staff',
      linked: isLinked ? { code: lcode, name: plain(linked.name), pos: lpos } : null,
      message: role === 'staff'
        ? (isLinked
          ? `Ro‘yxatdan o‘tdingiz! Xodimlar ro‘yxatidagi yozuvingiz topildi (${lcode}${lpos ? ' · ' + lpos : ''}). Administrator tasdiqlagach (rolingiz tanlangan holda) tizimga kirasiz.`
          : 'Ro‘yxatdan o‘tdingiz! Hisobingiz administrator tasdig‘ini kutmoqda.')
        : 'Ro‘yxatdan o‘tdingiz! Endi kirishingiz mumkin.',
    };
  }

  async function login(body) {
    const canon = L.normPhone(body.phone);
    if (!canon) return { ok: false, error: 'Telefon yoki parol noto‘g‘ri.' };   // umumiy (qaysi biri — oshkor emas)
    const ip = String(body._ip || '').slice(0, 64);
    const since = new Date(Date.now() - LOGIN_LOCK_MIN * 60e3).toISOString();
    // A10-F2: shu telefon + shu IP'dan LOGIN_MAX_FAILS xato -> shu IP uchun blok; barcha IP'lardan LOGIN_MAX_FAILS_PHONE -> hamma uchun.
    const { data: fails } = await sb.from('auth_login_attempts').select('ip').eq('phone', canon).eq('ok', false).gte('at', since);
    const allFails = fails || [];
    const ipFails = allFails.filter(a => String(a.ip || '') === ip).length;
    if (ipFails >= LOGIN_MAX_FAILS || allFails.length >= LOGIN_MAX_FAILS_PHONE) {
      if (allFails.length >= LOGIN_MAX_FAILS_PHONE) warnRare('login-phone', `⚠️ login: telefon bo‘yicha umumiy limit (${allFails.length} xato / ${LOGIN_LOCK_MIN} daq, ko‘p IP’dan — parol tanlash bo‘lishi mumkin):`, redactPhone(canon));
      return { ok: false, locked: true, error: `Juda ko‘p urinish. ${LOGIN_LOCK_MIN} daqiqadan so‘ng urinib ko‘ring.` };
    }
    const email = L.phoneToEmail(canon, DOMAIN);
    const { data, error } = await anon(ip).auth.signInWithPassword({ email, password: String(body.password || '') });
    if (error || !data || !data.session) {
      // GoTrue taqig'i (hisob bloklangan — POST /block-user): «parol noto'g'ri» DEMAYMIZ (odam «Parolni unutdingizmi?»ga o'tib
      //   behuda urinardi) va urinish sanalmaydi. Yangi ma'lumot ochilmaydi — GoTrue (/auth/v1/token, ommaviy anon kalit bilan)
      //   o'zi «User is banned» deb javob beradi; biz faqat shuni o'zbekchalaymiz.
      if (isBanned(error)) return { ok: false, status: 'blocked', error: BLOCKED_MSG };
      if (isAuthUnavailable(error)) {
        warnRare('login-gotrue', '⚠️ login: GoTrue javob bermadi / so‘rov chegarasi (urinish sanalmadi):', String(error.status || error.name || ''), String(error.message || '').slice(0, 120));
        return { ok: false, error: AUTH_BUSY };
      }
      await sb.from('auth_login_attempts').insert({ phone: canon, ok: false, ip });
      return { ok: false, error: 'Telefon yoki parol noto‘g‘ri.' };
    }
    await sb.from('auth_login_attempts').insert({ phone: canon, ok: true, ip });
    // Holat / rol — KIRGAN hisobning o'z qatoridan (GoTrue seansidagi uid), telefon bo'yicha emas (A10-F1): users.phone boshqa
    //   hisob qatorida bo'lsa (eski self-insert) yoki o'z qatorida telefon yo'q / boshqacha bo'lsa ham to'g'ri qator tekshiriladi.
    const sid = String((data.session.user && data.session.user.id) || (data.user && data.user.id) || '');
    if (!sid) { console.error('login: GoTrue seansida uid yo‘q', redactPhone(canon)); return { ok: false, error: 'Server xatosi. Qayta urinib ko‘ring.' }; }
    let urow;
    try { urow = await userById(sid); }
    catch (e) { console.error('login:', e && e.message); return { ok: false, error: AUTH_BUSY }; }
    // «Foydalanuvchilar»dan o'chirilgan hisob: kirish (GoTrue) yozuvi qoladi, lekin seans BERILMAYDI. Shu raqam bilan qaytadan
    //   ro'yxatdan o'tish ochiq (register eski kirish yozuvini almashtiradi).
    if (!urow) return { ok: false, status: 'deleted', error: 'Bu hisob o‘chirilgan. Qaytadan ro‘yxatdan o‘ting yoki maktabga murojaat qiling.' };
    // Tasdiqlanmagan (pending) / bloklangan hisobga TOKEN BERMAYMIZ (frontend gate'ga qo'shimcha
    //   server himoyasi). RLS ham is_staff()'да status='active' talab qiladi (defence-in-depth).
    const us = String(urow.status || 'active');
    if (us === 'pending' || us === 'blocked') {
      return { ok: false, status: us, error: (us === 'blocked')
        ? BLOCKED_MSG
        : 'Hisobingiz administrator tasdig‘ini kutmoqda. Tasdiqlangach kiring.' };
    }
    return {
      ok: true, access_token: data.session.access_token, refresh_token: data.session.refresh_token,
      role: urow.role || '', verified: !!urow.verified, status: us,
    };
  }

  async function resetConfirm(body) {
    const t = L.verifyTicket(HMAC, body.ticket);
    if (!t || t.purpose !== 'reset' || !t.phone || ticketUsed(body.ticket)) return { ok: false, error: 'Tasdiqlash muddati tugagan. Qaytadan boshlang.' };
    // Parol FAQAT telefon egasi hisobida (sintetik email'li auth hisobi = users qatori) o'zgaradi (A10-F1): avval users.phone
    //   bo'yicha topilgan BEGONA hisobning (o'ziga telefon yozib qo'ygan) paroli o'zgarardi.
    const pu = await phoneUser(t.phone);
    const urow = pu.trusted ? pu.row : null;
    if (!urow) return { ok: false, error: 'Foydalanuvchi topilmadi.' };
    // Bloklangan hisob (kod bloklashdan oldin olingan bo'lsa ham) — parol o'zgartirilmaydi.
    if (String(urow.status || '') === 'blocked') return { ok: false, status: 'blocked', error: BLOCKED_MSG };
    const pv = L.validatePassword(body.newPassword);
    if (!pv.ok) return { ok: false, error: pv.errors.join('. ') };
    // DIQQAT: «yangi parol eskisidan farqli» tekshiruvi BU YERDA QILINMAYDI. Avval eski parol bilan
    //   signInWithPassword(newPassword) sinovi bor edi — u JORIY parolni oshkor qiladigan ORAKUL
    //   edi (ticketli hujumchi nomzod parollarni tekshirib eski parolni bilib olardi). Parol
    //   TIKLASHДА foydalanuvchi eski parolni bilmaydi, shuning uchun bu tekshiruv keraksiz.
    //   «Farqli bo'lsin» qoidasi profil «parolni o'zgartirish»да (foydalanuvchi joriy parolni
    //   kiritadigan joyда) saqlanadi — u xavfsiz.
    const { error } = await admin.auth.admin.updateUserById(urow.id, { password: String(body.newPassword) });
    if (error) return { ok: false, error: 'Parolni yangilashda xatolik.' };
    markTicketUsed(body.ticket);
    return { ok: true, message: 'Parol yangilandi. Endi yangi parol bilan kiring.' };
  }

  async function changePhoneConfirm(body) {
    const t = L.verifyTicket(HMAC, body.ticket);
    if (!t || t.purpose !== 'change_phone' || !t.uid || !t.newPhone || ticketUsed(body.ticket)) return { ok: false, error: 'Tasdiqlash muddati tugagan.' };
    const taken = await userByPhone(t.newPhone);
    if (taken && taken.id !== t.uid) return { ok: false, error: 'Bu telefon band.' };
    const email = L.phoneToEmail(t.newPhone, DOMAIN);
    // Avval public.users (service_role), KEYIN auth email. Auth xato bo'lsa users'ni ORQAGA qaytaramiz
    //   -> auth va profil hech qachon desync bo'lmaydi (register orphan-reclaim xavfi yo'q).
    const { data: cur } = await sb.from('users').select('phone,email,status').eq('id', t.uid).limit(1);
    if (cur && cur[0] && String(cur[0].status || '') === 'blocked') return { ok: false, status: 'blocked', error: BLOCKED_MSG };
    const oldPhone = (cur && cur[0] && cur[0].phone) || null;
    const oldEmail = (cur && cur[0] && cur[0].email) || null;
    const { error: uErr } = await sb.from('users').update({ phone: t.newPhone, email, updatedAt: nowISO() }).eq('id', t.uid);
    if (uErr) return { ok: false, error: 'Telefonni yangilashda xatolik (profil).' };
    const { error: aErr } = await admin.auth.admin.updateUserById(t.uid, { email });
    if (aErr) {
      await sb.from('users').update({ phone: oldPhone, email: oldEmail, updatedAt: nowISO() }).eq('id', t.uid);   // revert
      return { ok: false, error: 'Telefonni yangilashda xatolik.' };
    }
    markTicketUsed(body.ticket);
    return { ok: true, message: 'Telefon raqam yangilandi.' };
  }

  return { requestOtp, verifyOtp, register, login, resetConfirm, changePhoneConfirm };
}

// Authorization: Bearer <jwt> (GET /health/deep — GET so'rovda tana yo'q).
function bearer(req) {
  const m = /^Bearer\s+(\S+)$/i.exec(String((req.headers && req.headers.authorization) || '').trim());
  return m ? m[1] : '';
}

// =====================================================================
// HTTP marshrutlash — SOF (sinovda soxta handlerlar bilan ishga tushiriladi; startServer shuni ishlatadi).
//   o.routes: { 'request-otp': fn(body), ... } (POST, yo'lning OXIRGI bo'lagi bo'yicha);
//   o.deepHealth(jwt) -> { httpStatus, body } (GET .../health/deep); o.corsFor(req) -> sarlavhalar;
//   o.clientIp(req) -> mijoz IP (standart: net.cjs — X-Forwarded-For/X-Real-IP faqat loopback'dan kelganda).
//   Handler javobidagi httpStatus — HTTP kodi sifatida ishlatiladi (javob tanasidan olib tashlanadi).
// =====================================================================
function makeRouter(o) {
  const routes = o.routes || {};
  const corsFor = o.corsFor || (() => ({}));
  const ipOf = o.clientIp || N.clientIp;
  return async (req, res) => {
    const parts = (req.url || '').split('?')[0].replace(/\/+$/, '').split('/');
    const seg = parts[parts.length - 1] || '', prev = parts[parts.length - 2] || '';
    const cors = corsFor(req);
    if (req.method === 'OPTIONS') { res.writeHead(204, cors); return res.end(); }
    // «🩺 Tizim holati» — faqat direktor JWT bilan (ommaviy /health'dan alohida; javob keshlanmaydi).
    if (req.method === 'GET' && seg === 'deep' && prev === 'health') {
      let r;
      try { r = o.deepHealth ? await o.deepHealth(bearer(req)) : { httpStatus: 404, body: { ok: false, error: 'not found' } }; }
      catch (e) { console.error('health/deep xato:', e && e.message); r = { httpStatus: 500, body: { ok: false, error: 'Server xatosi.' } }; }
      res.writeHead(r.httpStatus || 200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...cors });
      return res.end(JSON.stringify(r.body || {}));
    }
    if (req.method === 'GET' && (seg === 'health' || req.url === '/health')) { res.writeHead(200, cors); return res.end('ok'); }
    if (req.method !== 'POST') { res.writeHead(405, cors); return res.end('POST kutiladi'); }
    const fn = Object.prototype.hasOwnProperty.call(routes, seg) ? routes[seg] : null;
    if (!fn) { res.writeHead(404, cors); return res.end('not found'); }
    // Marshrutga xos chegara (masalan hik-enroll — yuz rasmi ≤200 KB base64); qolganlari — 64 KB.
    const lim = o.maxBody && Object.prototype.hasOwnProperty.call(o.maxBody, seg) ? o.maxBody[seg] : 0;
    const { raw, tooLarge } = await readBody(req, lim);
    if (tooLarge) { res.writeHead(413, cors); return res.end('payload too large'); }
    const send = (obj, code) => { res.writeHead(code || 200, { 'Content-Type': 'application/json', ...cors }); res.end(JSON.stringify(obj)); };
    try {
      const body = parseBody(raw, req.headers['content-type']);
      // Mijoz IP: nginx (loopback) qo'ygan X-Real-IP / X-Forwarded-For'ning OXIRGI qiymati; to'g'ridan-to'g'ri ulanishda —
      //   soket manzili (mijoz yozgan sarlavha limitni chetlab o'tmaydi). Batafsil: net.cjs.
      body._ip = ipOf(req);
      // Telegram webhook maxfiy sarlavhasi (setWebhook secret_token) — faqat shu marshrutga.
      if (seg === 'tg-webhook') body._tgSecret = String((req.headers && req.headers['x-telegram-bot-api-secret-token']) || '');
      const out = await fn(body);
      let code = out && out.ok === false && (out.locked ? 429 : 200);
      if (out && out.httpStatus) { code = out.httpStatus; delete out.httpStatus; }
      send(out, code);
    } catch (e) {
      console.error('auth xato:', seg, e && e.message);
      send({ ok: false, error: 'Server xatosi. Keyinroq urinib ko‘ring.' }, 500);
    }
  };
}

// =====================================================================
// HTTP server (faqat `node index.cjs` bilan ishga tushganда).
// =====================================================================
function startServer() {
  const CFG = JSON.parse(fs.readFileSync(path.join(__dirname, process.env.IQROR_CONFIG || 'config.json'), 'utf8'));
  const AUTH = CFG.auth || {};
  if (!AUTH.hmacSecret) { console.error('❌ config.auth.hmacSecret majburiy (uzun tasodifiy satr).'); process.exit(1); }
  // S1 (xavfsizlik tekshiruvi 2026-12-22): namunadagi matn yoki qisqa kalit — hammaga ma'lum, u bilan ticket/OTP imzosini
  //   soxtalashtirib istalgan hisob parolini almashtirish mumkin. Bunday kalit bilan xizmat ISHGA TUSHMAYDI.
  if (require('../server/secret-check.cjs').isWeakSecret(AUTH.hmacSecret, 32)) {
    console.error('❌ config.auth.hmacSecret namunadagi matn yoki 32 belgidan qisqa. Yangisini qo‘ying: openssl rand -hex 32 (qiymat jurnalga yozilmaydi).');
    process.exit(1);
  }
  const { db } = require('../server/backend.js')({ ...CFG, __dir: __dirname });
  const { verifyToken } = require('../server/sb-admin.js');
  const { createClient } = require('@supabase/supabase-js');
  const { makeEskiz } = require('../payments/sms.cjs');
  const sb = db._sb;
  const supaUrl = CFG.supabaseUrl || process.env.SUPABASE_URL;
  const anonKey = CFG.anonKey || AUTH.anonKey || process.env.ANON_KEY;
  if (!anonKey) { console.error('❌ config.anonKey (yoki auth.anonKey) majburiy — login uchun.'); process.exit(1); }
  const SMS = CFG.sms || {};
  const eskiz = (SMS.enabled === false || SMS.dryRun === true) ? null : makeEskiz(SMS);
  // Parol tekshiruvi (login) — GoTrue. auth.gotrueUrl (masalan "http://127.0.0.1:8000" — Kong, nginx'siz) — audit 2026-12-15 (A10-F2):
  //   nginx /auth/v1/token'ni IP bo'yicha cheklaydi; server supabaseUrl (https://api…) orqali kirsa, barcha telefon-loginlar BITTA
  //   (server) IP'dan ko'rinadi (nginx.conf.example'dagi geo istisnosi shart). Kong'ga to'g'ridan-to'g'ri ulanganda mijoz IP'si
  //   X-Forwarded-For bilan uzatiladi — GoTrue limiti (GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For) har mijozga alohida ishlaydi.
  const loginUrl = AUTH.gotrueUrl || supaUrl;
  const fwdIp = ip => (AUTH.gotrueUrl && /^[0-9A-Fa-f:.]{2,64}$/.test(String(ip || ''))) ? { global: { headers: { 'X-Forwarded-For': String(ip) } } } : {};
  const H = makeHandlers({
    sb, admin: sb, eskiz, cfg: AUTH,
    anon: ip => createClient(loginUrl, anonKey, { auth: { persistSession: false, autoRefreshToken: false }, ...fwdIp(ip) }),
    verifyJwt: jwt => verifyToken(db, jwt),
  });
  // «Moliya» → «Qarzdorlar» → «Eslatma» (direktor/moliya menejeri JWT bilan; Eskiz — OTP bilan bir xil sozlama).
  //   Modul yuklanmasa ham auth (login/OTP) ISHLAYVERADI — faqat eslatma xizmati vaqtincha o'chadi.
  let smsRemind, smsRemindBatch, smsTplCheck;
  //   Sinov rejimida (dryRun) yuborilmaydi, lekin Eskiz naqshlari baribir o'qiladi (faqat GET) — sinov matni = haqiqiy matn.
  const tplReader = (!eskiz && SMS.enabled !== false && (SMS.token || /@/.test(String(SMS.eskizEmail || SMS.email || '')))) ? makeEskiz(SMS) : null;
  try { const { makeSmsRemind } = require('./sms-remind.cjs'); smsRemind = makeSmsRemind({ sb, eskiz, tplReader, smsCfg: SMS, verifyJwt: jwt => verifyToken(db, jwt) }); smsRemindBatch = smsRemind.batch; }
  catch (e) { console.error('sms-remind yuklanmadi:', e && e.message); smsRemind = smsRemindBatch = async () => ({ ok: false, error: 'SMS eslatma xizmati vaqtincha ishlamaydi (server jurnalini tekshiring).' }); }
  try { const { makeSmsTplCheck } = require('./sms-tpl-check.cjs'); smsTplCheck = makeSmsTplCheck({ sb, eskiz, tplReader, verifyJwt: jwt => verifyToken(db, jwt) }); }
  catch (e) { console.error('sms-tpl-check yuklanmadi:', e && e.message); smsTplCheck = async () => ({ ok: false, error: 'Shablon tekshiruvi vaqtincha ishlamaydi (server jurnalini tekshiring).' }); }
  // JWT -> { uid } | { invalid } | { unavailable } (GoTrue javob bermasa — «seans eskirgan» deb aytmaymiz).
  const verifyUser = async jwt => {
    try {
      const { data, error } = await sb.auth.getUser(String(jwt || ''));
      if (data && data.user && data.user.id) return { uid: data.user.id };
      const st = Number((error && error.status) || 0);
      return (st >= 400 && st < 500) ? { invalid: true } : { unavailable: true };
    } catch (_) { return { unavailable: true }; }
  };
  const { makeUserAdmin } = require('./user-admin.cjs');
  const UA = makeUserAdmin({ sb, admin: sb, verifyUser });
  const { makeDeepHealth } = require('./health.cjs');
  const DH = makeDeepHealth({ sb, verifyUser, eskiz, smsCfg: SMS, cfg: AUTH, supabaseUrl: supaUrl, anonKey });
  const tm = N.ipMatcher(AUTH.otpTrustedIps);
  if (tm.bad.length) console.error('⚠️ auth.otpTrustedIps: yaroqsiz yoki juda keng yozuv(lar) e’tiborsiz qoldirildi:', tm.bad.join(', '));
  if (tm.size) console.log(`auth: ishonchli (maktab) IP yozuvlari: ${tm.size} ta — IP limiti ${Number(AUTH.otpMaxPerTrustedIpHour || 300)}/soat`);
  // Telegram bot (D4): kalit — admin paneldan ulangan bo'lsa bazada (public.tg_bot_config, faqat service_role o'qiydi), aks holda
  //   config.json → telegram (botToken, webhookSecret, botUsername). Yo'q bo'lsa — bot o'chiq, qolgan auth ishlayveradi.
  //   «Sozlamalar» → «🤖 Telegram bot» (tg-bot-admin.cjs) saqlaganda / uzganda bot QAYTA ISHGA TUSHIRMASDAN almashtiriladi (loadTg).
  const TGC = CFG.telegram || {};
  const { resolveTelegram } = require('../server/tg-config.cjs');
  const TGS = { bot: null, gen: 0 };
  function installTg(T) {
    if (!T || !T.botToken) { TGS.bot = null; return; }
    try {
      const { makeTelegram } = require('../server/telegram.cjs');
      const tg = makeTelegram({ token: T.botToken, apiBase: T.apiBase, timeoutMs: T.timeoutMs });
      const tgCfg = { botUsername: T.botUsername || '', webhookSecret: T.webhookSecret || '', linkTtlSec: T.linkTtlSec, hmacSecret: AUTH.hmacSecret };
      if (!tgCfg.webhookSecret) console.error('⚠️ Telegram webhook maxfiy satri yo‘q — webhook so‘rovlari rad etiladi (401).');
      const { makeTgBot } = require('./telegram-bot.cjs');
      TGS.bot = makeTgBot({ sb, tg, cfg: tgCfg, verifyJwt: jwt => verifyToken(db, jwt) });
      if (!tgCfg.botUsername) tg.getMe().then(r => { if (r && r.ok && r.result && r.result.username) { tgCfg.botUsername = r.result.username; console.log('telegram: bot @' + tgCfg.botUsername); } else console.error('⚠️ telegram getMe:', (r && r.error) || 'javob yo‘q'); });
      console.log(`telegram: yoqilgan (${T.source === 'admin' ? 'admin paneldan ulangan' : 'config.json'}${tgCfg.botUsername ? ', @' + tgCfg.botUsername : ''})`);
    } catch (e) { console.error('telegram-bot yuklanmadi:', e && e.message); TGS.bot = null; }
  }
  async function loadTg() {
    const g = ++TGS.gen;
    const T = await resolveTelegram({ sb, fileCfg: TGC });
    if (g === TGS.gen) installTg(T);   // parallel qayta yuklashda eng oxirgisi qoladi
  }
  if (TGC.botToken) installTg(Object.assign({}, TGC, { source: 'config' }));   // bazani kutmasdan (darhol ishlasin)
  loadTg().catch(e => console.error('telegram sozlamasi o‘qilmadi:', e && e.message));
  const { makeTgBotAdmin } = require('./tg-bot-admin.cjs');
  const TBA = makeTgBotAdmin({ sb, verifyUser, fileCfg: TGC, onChange: loadTg });
  // Face ID qurilmasi (Hikvision): xodimni admin paneldan qo'shish / o'chirish (hik-admin.cjs). auth/config.json → hik
  //   (device YOKI agentSecret; to'lov serverining hik.secret / allowIps — hodisa qabul qilish — alohida). Modul yuklanmasa ham auth ishlayveradi.
  let HIK;
  try { HIK = require('./hik-admin.cjs').makeHikAdmin({ sb, verifyUser, hikCfg: CFG.hik || {} }); if (HIK.mode !== 'off') console.log('hik: Face ID boshqaruvi yoqilgan (' + (HIK.mode === 'direct' ? 'to‘g‘ridan-to‘g‘ri' : 'maktab agenti orqali') + ')'); }
  catch (e) { console.error('hik-admin yuklanmadi:', e && e.message); const off = async () => ({ ok: false, error: 'Face ID xizmati vaqtincha ishlamaydi (server jurnalini tekshiring).' }); HIK = { status: off, enroll: off, remove: off, agentNext: off, agentDone: off }; }
  // «Chat» tozalashi (egasi, 2026-12-24): 30-iyun tugagach chat xabarlari va fayllari o'chadi (chat-cleanup.cjs, baza qoidasi — migration/chat.sql).
  //   Modul yuklanmasa ham auth ishlayveradi. O'chirib turish: config.json → chatCleanup: false.
  if (CFG.chatCleanup !== false) {
    try { require('./chat-cleanup.cjs').makeChatCleanup({ sb }).start(); }
    catch (e) { console.error('chat-cleanup yuklanmadi:', e && e.message); }
  }
  const tgOff = async () => ({ ok: false, error: 'Telegram bot hali ulanmagan (Sozlamalar → Telegram bot).' });
  const tgRoute = (name, off) => body => (TGS.bot ? TGS.bot[name](body) : off(body));
  const ROUTES = {
    'request-otp': H.requestOtp, 'verify-otp': H.verifyOtp, 'register': H.register,
    'login': H.login, 'reset-confirm': H.resetConfirm, 'change-phone-confirm': H.changePhoneConfirm,
    'sms-remind': smsRemind, 'sms-remind-batch': smsRemindBatch, 'sms-tpl-check': smsTplCheck,
    'block-user': UA.blockUser, 'unblock-user': UA.unblockUser,
    'tg-webhook': tgRoute('webhook', async () => ({ ok: false, httpStatus: 404 })),
    'tg-link-start': tgRoute('linkStart', tgOff),
    'tg-link-status': tgRoute('linkStatus', async () => ({ ok: true, configured: false, links: [] })),
    'tg-unlink': tgRoute('unlink', tgOff),
    'tg-bot-status': TBA.status, 'tg-bot-save': TBA.save, 'tg-bot-disconnect': TBA.disconnect,
    'hik-status': HIK.status, 'hik-enroll': HIK.enroll, 'hik-remove': HIK.remove, 'hik-agent-next': HIK.agentNext, 'hik-agent-done': HIK.agentDone,
  };
  // CORS: ruxsat etilgan origin(lar) ro'yxati (vergul bilan yoki massiv). Brauzer api.iqror.uz'ga
  //   cross-origin murojaat qiladi (sayt iqroacademy.uz'да) — shuning uchun mos originни qaytaramiz.
  const CORS_LIST = (Array.isArray(AUTH.corsOrigin) ? AUTH.corsOrigin : String(AUTH.corsOrigin || '').split(','))
    .map(s => String(s).trim()).filter(Boolean);
  const corsFor = req => {
    if (!CORS_LIST.length) return {};
    const origin = req.headers.origin || '';
    const allow = CORS_LIST.includes('*') ? '*' : (CORS_LIST.includes(origin) ? origin : '');
    if (!allow) return {};
    return { 'Access-Control-Allow-Origin': allow, 'Vary': 'Origin', 'Access-Control-Allow-Headers': 'content-type, authorization', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS' };
  };
  const PORT = Number(AUTH.port || CFG.authPort || 8792);   // 8790=to'lov, 8791=AI — band

  const server = http.createServer(makeRouter({ routes: ROUTES, corsFor, deepHealth: DH.handle, maxBody: { 'hik-enroll': 400e3, 'hik-agent-done': 16e3 } }));
  require('../server/lifecycle.cjs').attachLifecycle(server, 'auth');
  server.listen(PORT, '127.0.0.1', () => console.log(`Iqror AUTH serveri 127.0.0.1:${PORT} (nginx: /authapi/{request-otp,verify-otp,register,login,reset-confirm,change-phone-confirm,sms-remind,sms-remind-batch,sms-tpl-check,block-user,unblock-user,tg-webhook,tg-link-start,tg-link-status,tg-unlink,tg-bot-status,tg-bot-save,tg-bot-disconnect,hik-status,hik-enroll,hik-remove,hik-agent-next,hik-agent-done,health,health/deep})`));
}

if (require.main === module) startServer();
module.exports = { makeHandlers, makeRouter, readBody, redactPhone, startServer };
