// =====================================================================
// auth.test.cjs — auth lib + server handlerlari birlik testlari (tashqi paketsiz).
//   node auth.test.cjs
// =====================================================================
const assert = require('assert');
const L = require('./lib.cjs');
const { makeFake } = require('./_fake.cjs');
const { makeHandlers } = require('./index.cjs');

let pass = 0, fail = 0;
const ok = (name, cond, extra) => { if (cond) { pass++; } else { fail++; console.log('  ✗ FAIL:', name, extra != null ? '→ ' + extra : ''); } };
const sec = s => console.log('\n— ' + s);

// Handlerlarni toza state + kod-ushlovchi (soxta eskiz) bilan quramiz.
function setup(cfgOverride, opt) {
  opt = opt || {};
  const state = Object.assign({}, opt.state || {});
  const sb = makeFake(state);
  const captured = [];
  const eskiz = { send: async (phone, msg, sopts) => { captured.push({ phone, msg, opts: sopts }); if (opt.sendImpl) return opt.sendImpl(phone, msg, sopts); return { ok: true, id: 'x' }; } };
  const cfg = Object.assign({
    hmacSecret: 'testsecret', phoneEmailDomain: 'phone.test', otpTtlSec: 180, otpMaxAttempts: 5,
    otpResendSec: 60, otpMaxPerHour: 5, ticketTtlSec: 600, loginMaxFails: 10, loginLockMin: 15,
    otpTemplate: 'Iqror kod: {code}',
  }, cfgOverride || {});
  const H = makeHandlers({
    sb, admin: sb, eskiz, cfg, anon: () => sb, smsCfg: opt.smsCfg,
    verifyJwt: async jwt => (jwt && String(jwt).startsWith('uid_')) ? jwt : null,
  });
  const lastCode = () => { const m = captured[captured.length - 1]; const mm = m && m.msg.match(/(\d{6})/); return mm ? mm[1] : null; };
  return { state, sb, H, captured, lastCode, cfg };
}
const otpOf = (state, phone, purpose) => state.otp_codes.filter(o => o.phone === phone && o.purpose === purpose).slice(-1)[0];

(async () => {
  // ---------------- lib ----------------
  sec('lib: normPhone');
  ok('local 9-digit -> 998', L.normPhone('901234567') === '998901234567');
  ok('+998 formatted', L.normPhone('+998 90 123 45 67') === '998901234567');
  ok('already canonical', L.normPhone('998901234567') === '998901234567');
  ok('reject non-UZ country', L.normPhone('79161234567') === null, L.normPhone('79161234567'));
  ok('reject too short', L.normPhone('12345') === null);
  ok('reject landline-ish op 1', L.normPhone('998101234567') === null, L.normPhone('998101234567'));
  // Chet el raqami — FAQAT '+' bilan (server/phone.cjs; batafsil: phone.test.cjs).
  ok('intl +7 accepted', L.normPhone('+7 903 157 11 24') === '79031571124');
  ok('intl +48 accepted', L.normPhone('+48 789 706 619') === '48789706619');
  ok('intl without + rejected (ambiguous)', L.normPhone('48789706619') === null);
  ok('partial intl not turned into UZ', L.normPhone('+7 903 157 11') === null);

  sec('lib: validatePassword');
  ok('ok strong', L.validatePassword('Passw0rd').ok === true);
  ok('reject short', L.validatePassword('Pa0').ok === false);
  ok('reject no-upper', L.validatePassword('passw0rd').ok === false);
  ok('reject no-digit', L.validatePassword('Password').ok === false);
  ok('reject no-lower', L.validatePassword('PASSW0RD').ok === false);

  sec('lib: phoneToEmail + ticket');
  ok('synthetic email', L.phoneToEmail('998901234567', 'phone.test') === '998901234567@phone.test');
  const tk = L.signTicket('s', { phone: '998901112233', purpose: 'register' }, 600);
  ok('ticket verifies', (L.verifyTicket('s', tk) || {}).phone === '998901112233');
  ok('ticket wrong secret', L.verifyTicket('other', tk) === null);
  ok('ticket tampered', L.verifyTicket('s', tk.slice(0, -2) + 'xy') === null);
  ok('ticket expired', L.verifyTicket('s', L.signTicket('s', { purpose: 'register' }, -1)) === null);
  ok('genCode 6 digits', /^\d{6}$/.test(L.genCode()));

  // ---------------- teacher registration (admin approval) ----------------
  sec('flow: teacher registration -> verified=false, pending');
  {
    const { H, state, lastCode } = setup();
    const ph = '+998901112233';
    let r = await H.requestOtp({ phone: ph, purpose: 'register' }); ok('request ok', r.ok === true, JSON.stringify(r));
    const code = lastCode(); ok('sms had 6-digit code', /^\d{6}$/.test(code || ''));
    // wrong code first
    let bad = '000000'; if (bad === code) bad = '111111';
    r = await H.verifyOtp({ phone: ph, purpose: 'register', code: bad }); ok('wrong code rejected', r.ok === false && r.remaining === 4, JSON.stringify(r));
    r = await H.verifyOtp({ phone: ph, purpose: 'register', code }); ok('correct code -> ticket', r.ok === true && !!r.ticket, JSON.stringify(r));
    const ticket = r.ticket;
    r = await H.register({ ticket, password: 'Passw0rd', firstName: 'Ali', lastName: 'Valiyev', role: 'staff' });
    ok('register ok', r.ok === true, JSON.stringify(r));
    ok('staff (xodim) verified=false', r.verified === false && r.pending === true);
    const u = state.users.find(x => x.phone === '998901112233');
    // c29e5b5: ro'yxatdan o'tishda rol — umumiy «staff» (Xodim); aniq rolni (teacher/kassir…) admin tasdiqlashda beradi.
    ok('users row: role=staff, status=pending', u && u.role === 'staff' && u.verified === false && u.status === 'pending', JSON.stringify(u));
    ok('auth user created (synthetic email)', state.authUsers.some(a => a.email === '998901112233@phone.test'));
    ok('name composed', u && u.name === 'Ali Valiyev' && u.firstName === 'Ali' && u.lastName === 'Valiyev');
  }

  // ---------------- parent registration (instant active) ----------------
  sec('flow: parent registration -> verified=true, active');
  {
    const { H, state, lastCode } = setup();
    const ph = '998907776655';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'Parol123', firstName: 'Ona', lastName: 'Xonim', role: 'parent' });
    ok('parent register ok', r.ok === true && r.verified === true && r.pending === false, JSON.stringify(r));
    const u = state.users.find(x => x.phone === ph);
    ok('parent row active', u && u.role === 'parent' && u.verified === true && u.status === 'active');
  }

  // ---------------- role is forced server-side ----------------
  sec('security: client cannot pick admin/director role');
  {
    const { H, lastCode } = setup();
    const ph = '998901234501';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'X', lastName: 'Y', role: 'admin' });
    ok('role=admin rejected', r.ok === false, JSON.stringify(r));
    const r2 = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'X', lastName: 'Y', role: 'director' });
    ok('role=director rejected', r2.ok === false);
  }

  // ---------------- password rules enforced server-side ----------------
  sec('security: weak password rejected at register');
  {
    const { H, lastCode } = setup();
    const ph = '998901234502';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'weak', firstName: 'X', lastName: 'Y', role: 'staff' });
    ok('weak pw rejected', r.ok === false && /8 ta belgi|katta harf/.test(r.error || ''), JSON.stringify(r));
  }

  // ---------------- duplicate phone -> redirect login ----------------
  sec('flow: existing phone register -> redirect login');
  {
    const { H, lastCode } = setup();
    const ph = '998903334455';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'A', lastName: 'B', role: 'parent' });
    const r = await H.requestOtp({ phone: ph, purpose: 'register' });
    ok('existing -> redirect login', r.ok === false && r.redirect === 'login', JSON.stringify(r));
  }

  // ---------------- resend throttle (60s) ----------------
  sec('flow: resend within 60s blocked');
  {
    const { H } = setup();
    const ph = '998901230000';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r = await H.requestOtp({ phone: ph, purpose: 'register' });
    ok('2nd immediate blocked', r.ok === false && r.resendAfter > 0, JSON.stringify(r));
  }

  // ---------------- hourly limit ----------------
  sec('flow: >5 codes/hour blocked');
  {
    const { H, state } = setup();
    const ph = '998901230001';
    // 5 ta yaqinda yuborilgan kodни to'g'ridan-to'g'ri qo'yamiz (resend throttle'ni chetlab)
    for (let i = 0; i < 5; i++) state.otp_codes.push({ id: ++state.__otpSeq, phone: ph, purpose: 'register', codeHash: 'x', expiresAt: new Date(Date.now() + 1e5).toISOString(), attempts: 0, consumed: true, createdAt: new Date(Date.now() - (i + 2) * 1000).toISOString() });
    const r = await H.requestOtp({ phone: ph, purpose: 'register' });
    ok('hourly limit hit', r.ok === false && /Soatiga/.test(r.error || ''), JSON.stringify(r));
  }

  // ---------------- OTP expiry ----------------
  sec('flow: OTP expired');
  {
    const { H, state, lastCode } = setup();
    const ph = '998901230002';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const code = lastCode();
    otpOf(state, ph, 'register').expiresAt = new Date(Date.now() - 1000).toISOString();   // o'tgan
    const r = await H.verifyOtp({ phone: ph, purpose: 'register', code });
    ok('expired rejected', r.ok === false && r.expired === true, JSON.stringify(r));
  }

  // ---------------- OTP attempt lockout ----------------
  sec('flow: 5 wrong codes -> locked');
  {
    const { H, lastCode } = setup();
    const ph = '998901230003';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const code = lastCode(); let bad = '000001'; if (bad === code) bad = '222222';
    let r;
    for (let i = 0; i < 5; i++) r = await H.verifyOtp({ phone: ph, purpose: 'register', code: bad });
    ok('locked after 5', r.ok === false && r.locked === true, JSON.stringify(r));
    // even correct code now rejected (attempts cap)
    r = await H.verifyOtp({ phone: ph, purpose: 'register', code });
    ok('correct after lock still blocked', r.ok === false && r.locked === true, JSON.stringify(r));
  }

  // sozlamada chegara yozilmagan (yoki bo'sh) bo'lsa ham 5 ta xato urinish — cheksiz emas
  sec('flow: OTP urinish chegarasi — standart qiymat');
  for (const max of [undefined, null, '', 0]) {
    const { H, lastCode } = setup({ otpMaxAttempts: max });
    const ph = '998901230033';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const code = lastCode(), bad = code === '000001' ? '222222' : '000001';
    const seen = [];
    for (let i = 0; i < 5; i++) seen.push((await H.verifyOtp({ phone: ph, purpose: 'register', code: bad })).locked === true);
    const r = await H.verifyOtp({ phone: ph, purpose: 'register', code });
    ok(`otpMaxAttempts=${JSON.stringify(max)}: 5-xatoda qulflanadi, 4-da hali yo‘q`, seen.join() === 'false,false,false,false,true' && r.ok === false && r.locked === true, JSON.stringify([seen, r]));
  }

  // ---------------- login success + wrong + lockout ----------------
  sec('flow: login');
  {
    const { H, state, lastCode } = setup();
    const ph = '998901239999';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'Log', lastName: 'In', role: 'parent' });
    let r = await H.login({ phone: ph, password: 'Passw0rd' });
    ok('login ok -> tokens', r.ok === true && !!r.access_token && r.role === 'parent', JSON.stringify(r));
    r = await H.login({ phone: ph, password: 'WrongPass9' });
    ok('wrong pw generic error', r.ok === false && /noto‘g‘ri/.test(r.error || ''), JSON.stringify(r));
    ok('failed attempt logged', state.auth_login_attempts.some(a => a.phone === ph && a.ok === false));
    // lockout: seed 10 recent fails
    for (let i = 0; i < 10; i++) state.auth_login_attempts.push({ id: ++state.__attSeq, phone: ph, ok: false, at: new Date().toISOString() });
    r = await H.login({ phone: ph, password: 'Passw0rd' });
    ok('locked after many fails', r.ok === false && r.locked === true, JSON.stringify(r));
  }

  // ---------------- pending teacher cannot log in (no tokens) ----------------
  sec('security: pending teacher login refused (no tokens)');
  {
    const { H, lastCode } = setup();
    const ph = '998901237777';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: r1.ticket, password: 'Teach0rd', firstName: 'O', lastName: 'Q', role: 'staff' });
    const r = await H.login({ phone: ph, password: 'Teach0rd' });
    ok('pending teacher refused', r.ok === false && r.status === 'pending' && !r.access_token, JSON.stringify(r));
  }

  // ---------------- password reset ----------------
  sec('flow: password reset (new must differ)');
  {
    const { H, state, lastCode } = setup();
    const ph = '998901238888';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    let r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: r1.ticket, password: 'OldPass01', firstName: 'R', lastName: 'P', role: 'parent' });
    // reset otp
    let r = await H.requestOtp({ phone: ph, purpose: 'reset' }); ok('reset otp ok', r.ok === true);
    r1 = await H.verifyOtp({ phone: ph, purpose: 'reset', code: lastCode() }); ok('reset verify -> ticket', r1.ok === true && !!r1.ticket);
    // Xavfsizlik: «yangi≠eski» orakuli olib tashlangan — reset parol o'rnatadi (eski parolni oshkor qilmaydi).
    r = await H.resetConfirm({ ticket: r1.ticket, newPassword: 'NewPass02' });
    ok('reset ok', r.ok === true, JSON.stringify(r));
    // login old fails, new works
    ok('old pw now fails', (await H.login({ phone: ph, password: 'OldPass01' })).ok === false);
    ok('new pw works', (await H.login({ phone: ph, password: 'NewPass02' })).ok === true);
  }

  // ---------------- reset for unknown phone: no enumeration ----------------
  sec('security: reset unknown phone -> ok, no SMS, no otp row');
  {
    const { H, state, captured } = setup();
    const r = await H.requestOtp({ phone: '998909990011', purpose: 'reset' });
    ok('reset unknown returns ok', r.ok === true, JSON.stringify(r));
    ok('no SMS sent', captured.length === 0);
    ok('no otp row', !state.otp_codes.some(o => o.phone === '998909990011'));
  }

  // ---------------- bloklangan hisob (GoTrue taqig'i + users.status='blocked') ----------------
  sec('bloklangan hisob: login — «Hisobingiz bloklangan» (urinish sanalmaydi); reset — SMS yo‘q; telefon almashtirish — rad');
  {
    const BLK = 'Hisobingiz bloklangan. Administratorga murojaat qiling.';
    const { H, state, lastCode, captured } = setup();
    const ph = '998901236666';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    let t = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: t.ticket, password: 'Blok0123', firstName: 'B', lastName: 'L', role: 'parent' });
    const uid = state.users.find(u => u.phone === ph).id;
    // Bloklashdan OLDIN olingan reset kodi (keyin tasdiqlanadi) — parol baribir o'zgarmasligi kerak.
    state.otp_codes.forEach(o => { o.createdAt = new Date(Date.now() - 61e3).toISOString(); });
    await H.requestOtp({ phone: ph, purpose: 'reset' });
    const preTicket = (await H.verifyOtp({ phone: ph, purpose: 'reset', code: lastCode() })).ticket;
    // auth-server bloklashi (user-admin.cjs): GoTrue ban + users.status='blocked', rol olinadi
    const au = state.authUsers.find(a => a.id === uid); au.banned = true;
    Object.assign(state.users.find(u => u.id === uid), { status: 'blocked', role: null, blockedRole: 'parent' });
    const fails0 = state.auth_login_attempts.filter(a => a.phone === ph && !a.ok).length;
    let r = await H.login({ phone: ph, password: 'Blok0123' });
    ok('login (to‘g‘ri parol): status blocked + aniq matn, token yo‘q', r.ok === false && r.status === 'blocked' && r.error === BLK && !r.access_token, JSON.stringify(r));
    r = await H.login({ phone: ph, password: 'Notog1ri9' });
    ok('login (noto‘g‘ri parol): GoTrue «banned» — xuddi shu matn', r.ok === false && r.status === 'blocked' && r.error === BLK, JSON.stringify(r));
    ok('bloklangan hisob urinishlari sanalmaydi (lockout yo‘q)', state.auth_login_attempts.filter(a => a.phone === ph && !a.ok).length === fails0, JSON.stringify(state.auth_login_attempts));
    const n0 = captured.length, rows0 = state.otp_codes.length;
    state.otp_codes.forEach(o => { o.createdAt = new Date(Date.now() - 61e3).toISOString(); });
    r = await H.requestOtp({ phone: ph, purpose: 'reset' });
    ok('reset: noma’lum raqam kabi javob (ok), SMS YUBORILMAYDI, kod yozilmaydi', r.ok === true && captured.length === n0 && state.otp_codes.length === rows0, JSON.stringify(r));
    r = await H.resetConfirm({ ticket: preTicket, newPassword: 'Yangi0123' });
    ok('reset-confirm (bloklashdan oldingi ticket) — rad, parol o‘zgarmadi', r.ok === false && r.status === 'blocked' && au.password === 'Blok0123', JSON.stringify(r));
    r = await H.requestOtp({ phone: '998901236667', purpose: 'change_phone', jwt: uid });
    ok('change_phone (muddati tugamagan JWT bilan) — rad, SMS yo‘q', r.ok === false && r.status === 'blocked' && r.error === BLK && captured.length === n0, JSON.stringify(r));
    // Eski usulda bloklangan (GoTrue taqig'isiz, status='blocked') — to'g'ri parol bilan ham token berilmaydi (avvalgidek).
    au.banned = false;
    r = await H.login({ phone: ph, password: 'Blok0123' });
    ok('taqiqsiz, status blocked — token yo‘q, aniq matn', r.ok === false && r.status === 'blocked' && r.error === BLK && !r.access_token, JSON.stringify(r));
  }

  // ---------------- orphan (squat) reclaim ----------------
  sec('security: orphan auth account reclaimed on register');
  {
    const { H, state, lastCode } = setup();
    const ph = '998905556677';
    // squat: auth user bor, users qatori YO'Q
    state.authUsers.push({ id: 'orphan1', email: '998905556677@phone.test', password: 'squatter' });
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'Real', lastName: 'Owner', role: 'parent' });
    ok('register reclaims orphan', r.ok === true, JSON.stringify(r));
    ok('orphan deleted', !state.authUsers.some(a => a.id === 'orphan1'));
    ok('new auth user exists', state.authUsers.some(a => a.email === ph + '@phone.test' && a.password === 'Passw0rd'));
    ok('users row created', state.users.some(u => u.phone === ph));
  }

  // ---------------- change phone (authed) ----------------
  sec('flow: change phone (authed via OTP to new number)');
  {
    const { H, state, lastCode } = setup();
    const ph = '998901112200';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    let r1 = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'C', lastName: 'P', role: 'staff' });
    const uid = state.users.find(u => u.phone === ph).id;
    const newPh = '998901112299';
    // auth majburiy: jwt'siz -> rad
    let r = await H.requestOtp({ phone: newPh, purpose: 'change_phone' });
    ok('change_phone requires auth', r.ok === false && /kiring/.test(r.error || ''), JSON.stringify(r));
    // authed -> OTP yuboriladi (lastCode captured'ning oxirgisi = shu SMS)
    r = await H.requestOtp({ phone: newPh, purpose: 'change_phone', jwt: uid, password: 'Passw0rd' });
    ok('change_phone otp ok (authed)', r.ok === true, JSON.stringify(r));
    r1 = await H.verifyOtp({ phone: newPh, purpose: 'change_phone', code: lastCode() });
    ok('change_phone verify -> ticket', r1.ok === true && !!r1.ticket, JSON.stringify(r1));
    r = await H.changePhoneConfirm({ ticket: r1.ticket });
    ok('phone updated', r.ok === true, JSON.stringify(r));
    const u = state.users.find(x => x.id === uid);
    ok('users.phone is new', u && u.phone === newPh, JSON.stringify(u));
    ok('auth email updated', state.authUsers.some(a => a.id === uid && a.email === newPh + '@phone.test'));
  }


  // ---------------- ESKI sahifa: role 'teacher' -> xodim (pending) ----------------
  sec('compat: old cached page sends role=teacher -> staff/pending (not "Noto‘g‘ri rol")');
  {
    const { H, state, lastCode } = setup();
    const ph = '998936301111';
    await H.requestOtp({ phone: '+998 93 630 11 11', purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: '+998936301111', purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'MuhammadAmin', lastName: 'Sobirov', role: 'teacher' });
    ok('teacher -> ok', r.ok === true && r.role === 'staff' && r.pending === true, JSON.stringify(r));
    const u = state.users.find(x => x.phone === ph);
    ok('users row role=staff pending', u && u.role === 'staff' && u.status === 'pending' && u.verified === false, JSON.stringify(u));
  }
  {
    const { H, lastCode } = setup();
    await H.requestOtp({ phone: '998901230100', purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: '998901230100', purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'A', lastName: 'B', role: ' Staff ' });
    ok('role case/space-insensitive', r.ok === true && r.role === 'staff', JSON.stringify(r));
  }
  {
    const { H, lastCode } = setup();
    await H.requestOtp({ phone: '998901230101', purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: '998901230101', purpose: 'register', code: lastCode() });
    for (const bad of ['admin', 'director', 'finance_mgr', 'constructor', '__proto__', 'toString', '', undefined, null, 'student']) {
      const r = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'X', lastName: 'Y', role: bad });
      ok(`role=${JSON.stringify(bad)} rejected with refresh hint`, r.ok === false && /Sahifani yangilang/.test(r.error || ''), JSON.stringify(r));
    }
  }

  // ---------------- xodim: HR yozuviga bog'lanish + xabarда kod/lavozim ----------------
  sec('staff registration links to HR record (message shows code + position)');
  {
    const { H, state, lastCode } = setup(null, { state: { staff: [{ id: 'st1', staffId: 'IQX-001', name: 'Sobirov MuhammadAmin', position: 'Moliya Menejeri', phone: '+998936301111', userUid: '' }], teachers: [] } });
    await H.requestOtp({ phone: '+998 93 630 11 11', purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: '+998936301111', purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'MuhammadAmin', lastName: 'Sobirov', role: 'staff' });
    ok('linked returned', r.ok === true && r.linked && r.linked.code === 'IQX-001' && r.linked.pos === 'Moliya Menejeri', JSON.stringify(r));
    ok('message mentions code + position', /IQX-001/.test(r.message) && /Moliya Menejeri/.test(r.message), r.message);
    const u = state.users.find(x => x.phone === '998936301111');
    ok('users forward link', u && u.staffRefType === 'staff' && u.staffRefId === 'st1' && u.staffCode === 'IQX-001', JSON.stringify(u));
    ok('staff back link', state.staff[0].userUid === u.id, JSON.stringify(state.staff[0]));
  }
  {
    // HR maydonlarida HTML (admin/HR qo'lda yozadi) — xabarga faqat zararsiz matn (eski sahifalar innerHTML ishlatadi).
    const { H, lastCode } = setup(null, { state: { staff: [{ id: 'sx', staffId: 'IQX-<b>7</b>', name: 'X', position: 'Kassir<img src=x onerror=alert(1)>', phone: '+998901239000', userUid: '' }], teachers: [] } });
    await H.requestOtp({ phone: '998901239000', purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: '+998901239000', purpose: 'register', code: lastCode() });
    const r = await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'X', lastName: 'Y', role: 'staff' });
    ok('HR HTML stripped from message/linked', r.ok === true && !/[<>&]/.test(r.message) && !/[<>&]/.test(JSON.stringify(r.linked)) && /Kassir/.test(r.message), JSON.stringify(r));
  }
  sec('lib: staff match by stored canonical foreign phone (data rule)');
  ok('matchStaffByPhone canonical foreign -> linked', L.matchStaffByPhone('79031571124', [{ table: 'staff', id: 's9', code: 'IQX-009', phone: '+7 903 157 11 24', userUid: '' }]).status === 'linked');

  // ---------------- SMS faqat O'zbekiston raqamlariga ----------------
  sec('UZ-only SMS: foreign number -> OTP refused for every purpose (no SMS, no otp row, no enumeration)');
  {
    const SP = { student_private: [{ id: 'S380', parentPhone: '+48789706619' }], staff: [{ id: 's9', staffId: 'IQX-009', phone: '+7 903 157 11 24', userUid: '' }], teachers: [] };
    const { H, state, captured, lastCode } = setup(null, { state: SP });
    let r = await H.requestOtp({ phone: '+48 789 706 619', purpose: 'register', _ip: '1.2.3.4' });
    ok('register foreign (even in school records) -> UZ-only message', r.ok === false && /faqat O‘zbekiston/.test(r.error || '') && /Email yoki Google/.test(r.error || ''), JSON.stringify(r));
    r = await H.requestOtp({ phone: '+7 903 157 11 24', purpose: 'register' });
    ok('register foreign staff phone -> refused', r.ok === false && /faqat O‘zbekiston/.test(r.error || ''), JSON.stringify(r));
    r = await H.requestOtp({ phone: '+7 916 123 45 67', purpose: 'reset' });
    ok('reset foreign (unknown) -> same UZ-only message (no enumeration)', r.ok === false && /faqat O‘zbekiston/.test(r.error || ''), JSON.stringify(r));
    ok('no SMS, no otp rows for foreign', captured.length === 0 && state.otp_codes.length === 0, JSON.stringify({ captured, otp: state.otp_codes }));
    // change_phone (authed) — ham rad
    await H.requestOtp({ phone: '998901112201', purpose: 'register' });
    const r1 = await H.verifyOtp({ phone: '998901112201', purpose: 'register', code: lastCode() });
    await H.register({ ticket: r1.ticket, password: 'Passw0rd', firstName: 'C', lastName: 'P', role: 'parent' });
    const uid = state.users.find(u => u.phone === '998901112201').id;
    const n0 = captured.length;
    r = await H.requestOtp({ phone: '+7 903 157 11 24', purpose: 'change_phone', jwt: uid });
    ok('change_phone to foreign -> refused, no SMS', r.ok === false && /faqat O‘zbekiston/.test(r.error || '') && captured.length === n0, JSON.stringify(r));
    // verify for foreign (no code ever issued) -> no ticket
    r = await H.verifyOtp({ phone: '+48789706619', purpose: 'register', code: '123456' });
    ok('verify foreign -> no ticket', r.ok === false && !r.ticket, JSON.stringify(r));
    // login with foreign number (no such account) -> generic error
    r = await H.login({ phone: '+48 789 706 619', password: 'Parol123' });
    ok('login foreign (no account) -> generic error', r.ok === false && /noto‘g‘ri/.test(r.error || ''), JSON.stringify(r));
  }
  sec('UZ-only SMS: malformed inputs');
  {
    const { H, captured } = setup();
    let r = await H.requestOtp({ phone: '+90 123 45 67', purpose: 'register' });
    ok('+ with 9 digits (partial foreign) -> bad phone, no SMS', r.ok === false && /noto‘g‘ri/.test(r.error || '') && captured.length === 0, JSON.stringify(r));
    r = await H.requestOtp({ phone: '79161234567', purpose: 'register' });
    ok('foreign without + -> bad phone (UZ hint)', r.ok === false && /\+998/.test(r.error || ''), JSON.stringify(r));
    r = await H.requestOtp({ phone: '+998 90 123 45 67 8', purpose: 'register' });
    ok('UZ with extra digit (mask shows it) -> bad phone', r.ok === false && /noto‘g‘ri/.test(r.error || ''), JSON.stringify(r));
  }
  {
    // Avval Eskiz rad etsa ham {ok:true} qaytardi (kelmaydigan kodni kutish). Endi — aniq xato (pastda batafsil).
    const s4 = setup(null, { sendImpl: async () => ({ ok: false, error: 'x', httpStatus: 400, ambiguous: false }) });
    const r = await s4.H.requestOtp({ phone: '998901230555', purpose: 'register' });
    ok('UZ: Eskiz rad etdi -> ok:false, smsFailed (endi «ok» emas)', r.ok === false && r.smsFailed === true, JSON.stringify(r));
  }

  // ---------------- OTP yetib bormasa — aniq xato, limitga sanalmaydi ----------------
  const SMS_FAILED = 'SMS yuborilmadi. Birozdan so‘ng qayta urinib ko‘ring yoki maktabga murojaat qiling.';
  sec('OTP: Eskiz xatosi -> {ok:false, smsFailed, aniq matn}; qator o‘chadi; qayta yuborish DARHOL');
  {
    let failNow = true;
    const s = setup(null, { sendImpl: async () => failNow ? { ok: false, error: 'Этот смс текст еще не прошел модерацию', httpStatus: 400, ambiguous: false } : { ok: true, id: 'y' } });
    const ph = '998901230777';
    let r = await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '5.5.5.5' });
    ok('ok:false + smsFailed + spec matni', r.ok === false && r.smsFailed === true && r.error === SMS_FAILED && r.resendAfter === undefined, JSON.stringify(r));
    ok('yaratilgan otp_codes qatori o‘chirildi', !s.state.otp_codes.some(o => o.phone === ph), JSON.stringify(s.state.otp_codes));
    failNow = false;
    r = await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '5.5.5.5' });
    ok('darhol qayta urinish — 60 s kutish YO‘Q, SMS ketdi', r.ok === true && s.captured.length === 2, JSON.stringify(r));
    const v = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    ok('ikkinchi (yetib borgan) kod ishlaydi', v.ok === true && !!v.ticket, JSON.stringify(v));
  }
  {
    // ANIQ yuborilmagan istisnolar (payments/sms.cjs definitelyNotSent): kirish (login) bosqichi, ulanish o'rnatilmagan.
    const sL = setup(null, { sendImpl: async () => { const e = new Error('Eskiz login muvaffaqiyatsiz'); e.stage = 'login'; throw e; } });
    let r = await sL.H.requestOtp({ phone: '998901230776', purpose: 'register' });
    ok('istisno: Eskiz login xato -> smsFailed, qator yo‘q', r.ok === false && r.smsFailed === true && r.error === SMS_FAILED && sL.state.otp_codes.length === 0, JSON.stringify(r));
    ok('Eskiz so‘roviga ~8 s muddat uzatiladi (timeoutMs=8000)', sL.captured[0] && sL.captured[0].opts && sL.captured[0].opts.timeoutMs === 8000, JSON.stringify(sL.captured[0]));
    const sC = setup(null, { sendImpl: async () => { const e = new Error('connect ECONNREFUSED'); e.code = 'ECONNREFUSED'; e.preconnect = true; e.stage = 'send'; throw e; } });
    r = await sC.H.requestOtp({ phone: '998901230777', purpose: 'register' });
    ok('istisno: ulanib bo‘lmadi (preconnect) -> smsFailed, qator yo‘q', r.ok === false && r.smsFailed === true && sC.state.otp_codes.length === 0, JSON.stringify(r));
    const s2 = setup({ otpSmsTimeoutMs: 5000 });
    await s2.H.requestOtp({ phone: '998901230779', purpose: 'register' });
    ok('otpSmsTimeoutMs sozlamasi ishlaydi', s2.captured[0].opts.timeoutMs === 5000, JSON.stringify(s2.captured[0]));
  }
  sec('OTP: NOANIQ natija (SMS ketgan bo‘lishi mumkin) -> kod faol, kodni kiritish bosqichi, urinish SANALADI');
  const SMS_UNCERTAIN = 'SMS kechikishi mumkin: kod bir necha daqiqada kelmasa, 60 soniyadan so‘ng «Qayta yuborish»ni bosing yoki maktabga murojaat qiling.';
  {
    // So'rov Eskiz'ga yetgandan keyin uzilish/muddat (stage 'send', preconnect yo'q) — SMS ketgan bo'lishi mumkin.
    const s = setup(null, { sendImpl: async () => { const e = new Error('eskiz_timeout'); e.stage = 'send'; throw e; } });
    const ph = '998901230778';
    const r = await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '7.7.7.1' });
    ok('istisno (yuborilgandan keyingi timeout) -> ok:true, smsUncertain, ogohlantirish, resendAfter 60', r.ok === true && r.smsUncertain === true && r.warning === SMS_UNCERTAIN && r.resendAfter === 60 && !r.smsFailed, JSON.stringify(r));
    const row = otpOf(s.state, ph, 'register');
    ok('qator faol (consumed=false) — kech kelgan SMS kodi ishlaydi', row && row.consumed === false, JSON.stringify(row));
    const r2 = await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '7.7.7.1' });
    ok('darhol qayta so‘rov — 60 s kutish (sanaladi)', r2.ok === false && r2.resendAfter > 0 && !r2.smsFailed && s.captured.length === 1, JSON.stringify(r2));
    const v = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    ok('kech kelgan kod tasdiqlanadi', v.ok === true && !!v.ticket, JSON.stringify(v));
  }
  {
    // Eskiz umuman javob bermaydi (sms.cjs muddati ishlamagan holat) — qat'iy chegara: muddat + ≤2 s ichida javob (noaniq).
    const s3 = setup({ otpSmsTimeoutMs: 200 }, { sendImpl: () => new Promise(() => {}) });
    const t0 = Date.now();
    const r3 = await s3.H.requestOtp({ phone: '998901230780', purpose: 'register' });
    const ms = Date.now() - t0;
    const row = otpOf(s3.state, '998901230780', 'register');
    ok('osilib qolgan Eskiz -> ~200+50 ms da noaniq javob, kod faol', r3.ok === true && r3.smsUncertain === true && ms >= 200 && ms < 1500 && row && row.consumed === false, JSON.stringify({ r3, ms, row }));
  }
  {
    // Eskiz SMS'ni yuboradi, lekin javob muddatdan KEYIN keladi — foydalanuvchiga kelgan kod ishlashi shart (avval o'chirilardi).
    const s2 = setup({ otpSmsTimeoutMs: 40 }, { sendImpl: () => new Promise(res => setTimeout(() => res({ ok: true, id: 'late' }), 150)) });
    const ph = '998901230784';
    const r2 = await s2.H.requestOtp({ phone: ph, purpose: 'register', _ip: '7.7.7.2' });
    await new Promise(res => setTimeout(res, 200));
    const v = await s2.H.verifyOtp({ phone: ph, purpose: 'register', code: s2.lastCode() });
    ok('javob muddatdan keyin: noaniq, kech yetib borgan SMS kodi tasdiqlanadi', r2.ok === true && r2.smsUncertain === true && v.ok === true, JSON.stringify({ r2, v }));
  }
  sec('OTP: ANIQ xato limitga SANALMAYDI; NOANIQ xato (5xx) — SANALADI (SMS-bombing / ortiqcha xarajat yo‘q)');
  {
    // Aniq rad (4xx): 8 marta ketma-ket — hech biri limitga sanalmaydi; Eskiz tiklangach darhol yuboriladi.
    let failNow = true;
    const s = setup({ otpMaxPerIpHour: 3 }, { sendImpl: async () => failNow ? { ok: false, error: 'x', httpStatus: 400, ambiguous: false } : { ok: true } });
    const ph = '998901230785';
    let all = true;
    for (let i = 0; i < 8; i++) { const r = await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '6.6.6.6' }); if (!(r.ok === false && r.smsFailed === true)) all = false; }
    ok('4xx: 8 marta ketma-ket — hech biri «Soatiga…» / «…soniyadan so‘ng» / «Juda ko‘p so‘rov» emas', all);
    for (let i = 0; i < 5; i++) await s.H.requestOtp({ phone: '99890123079' + i, purpose: 'register', _ip: '6.6.6.6' });
    ok('4xx: IP bo‘yicha ham sanalmadi (5 boshqa raqam, limit 3)', s.state.otp_codes.length === 0, s.state.otp_codes.length);
    failNow = false;
    const r = await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '6.6.6.6' });
    ok('Eskiz tiklangach — darhol yuboriladi', r.ok === true && !r.smsUncertain, JSON.stringify(r));
  }
  {
    // Noaniq (5xx — Eskiz SMS'ni navbatga qo'ygan bo'lishi mumkin): har urinish sanaladi — telefon, IP va 60 s kutish ishlaydi.
    const s = setup({ otpMaxPerIpHour: 3 }, { sendImpl: async () => ({ ok: false, error: 'http_500', httpStatus: 500, ambiguous: true }) });
    const res = [];
    for (let i = 0; i < 10; i++) { const r = await s.H.requestOtp({ phone: '9989012308' + String(10 + i), purpose: 'register', _ip: '6.6.6.7' }); res.push(r.ok ? (r.smsUncertain ? 'uncertain' : 'ok') : (r.smsFailed ? 'smsFailed' : 'refused')); }
    ok('5xx: bitta IP — 3 tasi noaniq, qolgan 7 tasi IP limiti bilan rad', JSON.stringify(res) === JSON.stringify(['uncertain', 'uncertain', 'uncertain'].concat(Array(7).fill('refused'))), JSON.stringify(res));
    ok('5xx: Eskiz’ga faqat 3 marta murojaat (limitsiz SMS yo‘q)', s.captured.length === 3, s.captured.length);
    const same = [];
    for (let i = 0; i < 8; i++) { const r = await s.H.requestOtp({ phone: '998901230830', purpose: 'register', _ip: '198.51.100.' + i }); same.push(r.ok ? 'uncertain' : 'refused'); }
    ok('5xx: bitta telefon x8 (har xil IP) — 1 noaniq, 7 tasi 60 s kutish bilan rad', JSON.stringify(same) === JSON.stringify(['uncertain'].concat(Array(7).fill('refused'))) && s.captured.length === 4, JSON.stringify({ same, calls: s.captured.length }));
  }
  sec('OTP: aniq xatoda avvalgi (yetib borgan) kod amal qilaveradi');
  {
    // Muvaffaqiyatli kod (1) -> 60 s o'tdi -> qayta yuborish xato -> (1)-kod hali amal qiladi (bekor qilinmadi).
    let failNow = false;
    const s = setup(null, { sendImpl: async () => failNow ? { ok: false, error: 'x', httpStatus: 400 } : { ok: true } });
    const ph = '998901230781';
    await s.H.requestOtp({ phone: ph, purpose: 'register' });
    const code1 = s.lastCode();
    s.state.otp_codes.forEach(o => { o.createdAt = new Date(Date.now() - 61e3).toISOString(); });
    failNow = true;
    const r = await s.H.requestOtp({ phone: ph, purpose: 'register' });
    ok('qayta yuborish xato -> smsFailed', r.ok === false && r.smsFailed === true, JSON.stringify(r));
    const v = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: code1 });
    ok('avvalgi (yetib borgan) kod amal qilaveradi', v.ok === true, JSON.stringify(v));
  }
  {
    // Kamyob holat: yangi kod tasodifan oldingisi bilan BIR XIL (xesh bir xil). SMS yuborilmasa — faqat yangi qator
    //   (id bo'yicha) o'chadi, oldingi faol kod qoladi; yuborilsa — eski qator bekor, yangisi faol.
    const realGen = L.genCode;
    let failNow = false;
    const s = setup(null, { sendImpl: async () => failNow ? { ok: false, error: 'x' } : { ok: true } });
    const ph = '998901230783';
    try {
      L.genCode = () => '424242';
      await s.H.requestOtp({ phone: ph, purpose: 'register' });
      s.state.otp_codes.forEach(o => { o.createdAt = new Date(Date.now() - 61e3).toISOString(); });
      failNow = true;
      const r = await s.H.requestOtp({ phone: ph, purpose: 'register' });
      const rows = s.state.otp_codes.filter(o => o.phone === ph);
      ok('bir xil kod + SMS xato: faqat yangi qator o‘chdi, oldingisi faol', r.smsFailed === true && rows.length === 1 && rows[0].consumed === false, JSON.stringify(rows));
      s.state.otp_codes.forEach(o => { o.createdAt = new Date(Date.now() - 61e3).toISOString(); });
      failNow = false;
      const r2 = await s.H.requestOtp({ phone: ph, purpose: 'register' });
      const rows2 = s.state.otp_codes.filter(o => o.phone === ph).sort((a, b) => a.id - b.id);
      ok('bir xil kod + SMS yuborildi: eski bekor, yangisi faol (bitta faol qator)', r2.ok === true && rows2.length === 2 && rows2[0].consumed === true && rows2[1].consumed === false, JSON.stringify(rows2));
      const v = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: '424242' });
      ok('kod tasdiqlanadi', v.ok === true, JSON.stringify(v));
    } finally { L.genCode = realGen; }
  }
  {
    // SMS yuborilayotganda: yangi kod hali tekshirilmaydi; parallel ikkinchi so'rov ikkinchi SMS yubormaydi.
    let release; const gate = new Promise(res => { release = res; });
    const s = setup(null, { sendImpl: async () => { await gate; return { ok: true }; } });
    const ph = '998901230782';
    const p1 = s.H.requestOtp({ phone: ph, purpose: 'register' });
    await new Promise(res => setTimeout(res, 20));
    const pending = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    ok('yuborilayotgan kod hali tekshirilmaydi (nocode)', pending.ok === false && /topilmadi/.test(pending.error || ''), JSON.stringify(pending));
    const r2 = await s.H.requestOtp({ phone: ph, purpose: 'register' });
    ok('parallel so‘rov — 60 s kutish (ikkinchi SMS yo‘q)', r2.ok === false && r2.resendAfter > 0 && s.captured.length === 1, JSON.stringify(r2));
    release();
    const r1 = await p1;
    ok('birinchi so‘rov — ok', r1.ok === true, JSON.stringify(r1));
    const v = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    ok('yetib borgan kod — ishlaydi', v.ok === true, JSON.stringify(v));
  }
  {
    // DRY (sinov) rejimi: o'zgarmagan — SMS yo'q, ok:true, kod tekshiriladi.
    const state = {};
    const sb = makeFake(state);
    const H = makeHandlers({ sb, admin: sb, eskiz: null, cfg: { hmacSecret: 's', otpResendSec: 60 }, anon: () => sb, verifyJwt: async () => null });
    const logs = []; const ol = console.log; console.log = (...a) => logs.push(a.join(' '));
    let r; try { r = await H.requestOtp({ phone: '998901230783', purpose: 'register' }); } finally { console.log = ol; }
    const m = (logs.find(l => l.includes('[DRY OTP]')) || '').match(/(\d{6})\s*$/);
    ok('DRY: ok:true, resendAfter=60', r.ok === true && r.resendAfter === 60, JSON.stringify(r));
    const v = await H.verifyOtp({ phone: '998901230783', purpose: 'register', code: m && m[1] });
    ok('DRY: kod faol (tekshiriladi)', v.ok === true, JSON.stringify(v));
  }
  sec('OTP: ishonchli (maktab) IP — IP limiti otpMaxPerTrustedIpHour; telefon limiti o‘zgarmaydi');
  {
    const seedIp = (state, ip, n) => { for (let i = 0; i < n; i++) state.otp_codes.push({ id: ++state.__otpSeq, phone: '9989' + String(10000000 + i), purpose: 'register', codeHash: 'h' + i, expiresAt: new Date(Date.now() + 1e5).toISOString(), attempts: 0, consumed: true, ip, createdAt: new Date(Date.now() - 5000).toISOString() }); };
    const s = setup({ otpTrustedIps: ['203.0.113.0/28', '198.51.100.7'], otpMaxPerTrustedIpHour: 30 });
    seedIp(s.state, '203.0.113.5', 25);
    let r = await s.H.requestOtp({ phone: '998901230790', purpose: 'register', _ip: '203.0.113.5' });
    ok('maktab IP (CIDR): 25 ta so‘rovdan keyin ham ok (limit 30)', r.ok === true, JSON.stringify(r));
    seedIp(s.state, '203.0.113.99', 25);
    r = await s.H.requestOtp({ phone: '998901230791', purpose: 'register', _ip: '203.0.113.99' });
    ok('CIDR tashqarisidagi IP — oddiy limit (20) -> rad', r.ok === false && /Juda ko‘p/.test(r.error || ''), JSON.stringify(r));
    seedIp(s.state, '198.51.100.7', 29);
    r = await s.H.requestOtp({ phone: '998901230792', purpose: 'register', _ip: '198.51.100.7' });
    ok('aniq IP: 29 dan keyin ok', r.ok === true, JSON.stringify(r));
    r = await s.H.requestOtp({ phone: '998901230793', purpose: 'register', _ip: '198.51.100.7' });
    ok('aniq IP: 30 ga yetganda — rad', r.ok === false && /Juda ko‘p/.test(r.error || ''), JSON.stringify(r));
    const ph = '998901230794';
    for (let i = 0; i < 5; i++) s.state.otp_codes.push({ id: ++s.state.__otpSeq, phone: ph, purpose: 'register', codeHash: 'p' + i, expiresAt: new Date(Date.now() + 1e5).toISOString(), attempts: 0, consumed: true, ip: '203.0.113.1', createdAt: new Date(Date.now() - (i + 2) * 1000).toISOString() });
    r = await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '203.0.113.1' });
    ok('maktab IP’da ham telefon limiti (5/soat) o‘zgarmaydi', r.ok === false && /Soatiga 5/.test(r.error || ''), JSON.stringify(r));
    const s2 = setup({ otpTrustedIps: '192.0.2.10', otpMaxRegisterPerHour: 400 });   // ro'yxat ulushi (2026-12-22) bu yerda tekshirilmaydi
    seedIp(s2.state, '192.0.2.10', 299);
    r = await s2.H.requestOtp({ phone: '998901230795', purpose: 'register', _ip: '192.0.2.10' });
    ok('standart ishonchli limit — 300 (299 dan keyin ok)', r.ok === true, JSON.stringify(r));
    r = await s2.H.requestOtp({ phone: '998901230796', purpose: 'register', _ip: '192.0.2.10' });
    ok('standart ishonchli limit — 300 ga yetganda rad', r.ok === false && /Juda ko‘p/.test(r.error || ''), JSON.stringify(r));
    const s3 = setup({ otpTrustedIps: ['0.0.0.0/0'] });
    seedIp(s3.state, '7.7.7.7', 20);
    r = await s3.H.requestOtp({ phone: '998901230797', purpose: 'register', _ip: '7.7.7.7' });
    ok('juda keng tarmoq (0.0.0.0/0) qabul qilinmaydi — oddiy limit', r.ok === false && /Juda ko‘p/.test(r.error || ''), JSON.stringify(r));
  }

  // console.error'ni vaqtincha ushlaydi (jurnal qatorlari tekshiruvi uchun).
  const captureErr = async fn => { const errs = [], oe = console.error; console.error = (...a) => errs.push(a.join(' ')); try { return { out: await fn(), errs }; } finally { console.error = oe; } };

  // ---------------- audit 2026-12-15 (A10-F1): o'ziga begona telefon yozgan hisob — telefon egasi EMAS ----------------
  sec('A10-F1: users.phone boshqa hisob qatorida (eski self-insert) — ro‘yxat / parol tiklash / reset-confirm uni egasi deb olmaydi');
  {
    const { H, state, captured, cfg } = setup();
    const ph = '998900000571';
    // Hujumchi: o'z email hisobi (auth) + o'z users qatoriga qurbonning telefoni (users_ins tuzatishidan oldin mumkin edi).
    state.authUsers.push({ id: 'att1', email: 'sinov.hujumchi@example.org', password: 'Att4ckPw1' });
    state.users.push({ id: 'att1', role: 'parent', verified: false, status: 'active', phone: ph, name: 'Sinov Xodim' });
    const tk = purpose => L.signTicket(cfg.hmacSecret, { phone: ph, purpose }, 600);   // telefon egasi OTP'ni to'g'ri kiritgan
    const { out: [r, rr, rc, rg], errs } = await captureErr(async () => [
      await H.requestOtp({ phone: ph, purpose: 'register' }),
      await H.requestOtp({ phone: ph, purpose: 'reset' }),
      await H.resetConfirm({ ticket: tk('reset'), newPassword: 'Yangi0123' }),
      await H.register({ ticket: tk('register'), password: 'Passw0rd', firstName: 'Sinov', lastName: 'Egasi', role: 'parent' }),
    ]);
    ok('register request-otp: «kirish sahifasiga» EMAS — maktabga murojaat (redirect yo‘q), SMS yo‘q', r.ok === false && !r.redirect && /maktab/.test(r.error || '') && captured.length === 0, JSON.stringify(r));
    ok('reset request-otp: noma’lum raqam kabi (ok), SMS YUBORILMAYDI, kod yozilmaydi', rr.ok === true && captured.length === 0 && state.otp_codes.length === 0, JSON.stringify(rr));
    ok('reset-confirm (OTP ticket bilan): rad, hujumchi hisobining paroli O‘ZGARMADI', rc.ok === false && state.authUsers.find(a => a.id === 'att1').password === 'Att4ckPw1', JSON.stringify(rc));
    ok('register (ticket bilan): rad — maktabga murojaat, auth hisob yaratilmadi', rg.ok === false && /maktab/.test(rg.error || '') && !state.authUsers.some(a => a.email === ph + '@phone.test'), JSON.stringify(rg));
    ok('jurnal: begona telefon qatori haqida ogohlantirish (users.id bilan, telefon niqoblangan)', errs.some(l => /boshqa hisob qatorida/.test(l) && /users\.id=att1/.test(l)) && !errs.some(l => l.includes(ph)), JSON.stringify(errs));
  }
  {
    // Telefon egasining O'Z qatori (sintetik email'li hisob) — avvalgidek: tiklash kodi yuboriladi, parol o'zgaradi.
    const { H, state, captured, lastCode } = setup();
    const ph = '998900000574';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const t = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Ona', role: 'parent' });
    state.otp_codes.forEach(o => { o.createdAt = new Date(Date.now() - 61e3).toISOString(); });
    const n0 = captured.length;
    const rr = await H.requestOtp({ phone: ph, purpose: 'reset' });
    const v = await H.verifyOtp({ phone: ph, purpose: 'reset', code: lastCode() });
    const rc = await H.resetConfirm({ ticket: v.ticket, newPassword: 'Yangi0123' });
    ok('egasining o‘z hisobi: tiklash SMS ketdi, parol yangilandi', rr.ok === true && captured.length === n0 + 1 && rc.ok === true && state.authUsers.find(a => a.email === ph + '@phone.test').password === 'Yangi0123', JSON.stringify({ rr, rc }));
  }
  sec('A10-F1: login holat / rolni KIRGAN hisob qatoridan oladi (telefon bo‘yicha emas)');
  {
    const { H, state, lastCode } = setup();
    const ph = '998900000572';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const t = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Xodim', role: 'staff' });
    const me = state.users.find(u => u.phone === ph);
    me.phone = null;   // o'z qatorida telefon yo'q — avval «qator topilmadi» => 'active' => kutilayotgan xodimga token berilardi
    let r = await H.login({ phone: ph, password: 'Passw0rd' });
    ok('kutilayotgan xodim (qatorida telefon yo‘q) — token YO‘Q, status pending', r.ok === false && r.status === 'pending' && !r.access_token, JSON.stringify(r));
    Object.assign(me, { status: 'active', role: 'teacher', verified: true });
    state.users.push({ id: 'att2', role: 'parent', verified: false, status: 'blocked', phone: ph });   // begona qatordagi shu telefon
    r = await H.login({ phone: ph, password: 'Passw0rd' });
    ok('rol / holat o‘z qatoridan (begona qatordagi telefon e’tiborsiz)', r.ok === true && r.role === 'teacher' && r.status === 'active' && !!r.access_token, JSON.stringify(r));
  }

  // ---------------- audit 2026-12-15 (A10-F2): login lockout — telefon + IP, telefon bo'yicha umumiy chegara ----------------
  sec('A10-F2: login lockout telefon + IP bo‘yicha (begona IP egasini hamma joydan bloklamaydi); umumiy chegara — standart 50');
  {
    const { H, state, lastCode } = setup();
    const ph = '998900000573';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const t = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Ota', role: 'parent' });
    const A = '198.51.100.10', B = '203.0.113.20';
    for (let i = 0; i < 10; i++) await H.login({ phone: ph, password: 'Xato0000' + i, _ip: A });
    ok('xato urinishlar IP bilan yoziladi', state.auth_login_attempts.filter(a => a.phone === ph && a.ok === false && a.ip === A).length === 10, JSON.stringify(state.auth_login_attempts));
    let r = await H.login({ phone: ph, password: 'Passw0rd', _ip: A });
    ok('shu IP’dan 10 xatodan keyin — blok (to‘g‘ri parol bilan ham)', r.ok === false && r.locked === true, JSON.stringify(r));
    r = await H.login({ phone: ph, password: 'Passw0rd', _ip: B });
    ok('boshqa IP’dan egasi kira oladi', r.ok === true && !!r.access_token, JSON.stringify(r));
    // Taqsimlangan: 49 xato (7 IP x 7) — blok yo'q; 50-chisi — hamma IP uchun blok + jurnalda ogohlantirish.
    state.auth_login_attempts.length = 0;
    const now = new Date().toISOString();
    for (let k = 1; k <= 7; k++) for (let i = 0; i < 7; i++) state.auth_login_attempts.push({ id: ++state.__attSeq, phone: ph, ok: false, ip: '192.0.2.' + k, at: now });
    r = await H.login({ phone: ph, password: 'Passw0rd', _ip: '192.0.2.99' });
    ok('49 ta taqsimlangan xato (har IP’da 7) — blok yo‘q', r.ok === true, JSON.stringify(r));
    state.auth_login_attempts.push({ id: ++state.__attSeq, phone: ph, ok: false, ip: '192.0.2.50', at: now });
    const { out: r50, errs } = await captureErr(() => H.login({ phone: ph, password: 'Passw0rd', _ip: '192.0.2.98' }));
    ok('50 ta (umumiy chegara) — yangi IP’dan ham blok; jurnalda ogohlantirish (telefon niqoblangan)', r50.ok === false && r50.locked === true && errs.some(l => /umumiy limit/.test(l)) && !errs.some(l => l.includes(ph)), JSON.stringify({ r50, errs }));
  }
  {
    // Sozlama: loginMaxFails (telefon + IP) va loginMaxFailsPerPhone (umumiy; loginMaxFails'dan kam bo'lmaydi).
    const { H, state, lastCode } = setup({ loginMaxFails: 3, loginMaxFailsPerPhone: 5 });
    const ph = '998900000575';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const t = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Opa', role: 'parent' });
    for (let i = 0; i < 3; i++) await H.login({ phone: ph, password: 'Xato0000' + i, _ip: '198.51.100.1' });
    const rA = await H.login({ phone: ph, password: 'Passw0rd', _ip: '198.51.100.1' });
    const rB = await H.login({ phone: ph, password: 'Passw0rd', _ip: '198.51.100.2' });
    for (let i = 0; i < 2; i++) await H.login({ phone: ph, password: 'Xato0000' + i, _ip: '198.51.100.3' });
    const rC = await H.login({ phone: ph, password: 'Passw0rd', _ip: '198.51.100.4' });
    ok('sozlama: 3 xato — shu IP blok, boshqa IP kiradi; jami 5 — hamma IP blok', rA.locked === true && rB.ok === true && rC.locked === true, JSON.stringify({ rA, rB, rC }));
    const s2 = setup({ loginMaxFails: 4, loginMaxFailsPerPhone: 2 });
    for (let i = 0; i < 3; i++) s2.state.auth_login_attempts.push({ id: ++s2.state.__attSeq, phone: '998900000576', ok: false, ip: '192.0.2.' + i, at: new Date().toISOString() });
    const r = await s2.H.login({ phone: '998900000576', password: 'Passw0rd', _ip: '192.0.2.9' });
    ok('umumiy chegara loginMaxFails’dan kichik bo‘lmaydi (2 < 4 -> 4): 3 xatoda blok yo‘q', r.locked !== true, JSON.stringify(r));
  }
  {
    // GoTrue chegarasi / uzilishi (nginx 429 HTML -> AuthUnknownError, GoTrue 429 -> AuthApiError, 5xx / tarmoq -> AuthRetryableFetchError):
    //   «parol noto'g'ri» EMAS va urinish sanalmaydi — aks holda yangi limitlar egasini xato parol deb bloklardi.
    const { H, state, sb, lastCode } = setup();
    const ph = '998900000577';
    await H.requestOtp({ phone: ph, purpose: 'register' });
    const t = await H.verifyOtp({ phone: ph, purpose: 'register', code: lastCode() });
    await H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Uka', role: 'parent' });
    const real = sb.auth.signInWithPassword;
    const errsOf = [
      Object.assign(new Error('Unexpected token < in JSON'), { name: 'AuthUnknownError' }),
      Object.assign(new Error('Request rate limit reached'), { name: 'AuthApiError', status: 429, code: 'over_request_rate_limit' }),
      Object.assign(new Error('HTTP 502'), { name: 'AuthRetryableFetchError', status: 502 }),
      Object.assign(new Error('fetch failed'), { name: 'AuthRetryableFetchError', status: 0 }),
    ];
    const res = [];
    const { errs } = await captureErr(async () => {
      for (const e of errsOf) { sb.auth.signInWithPassword = async () => ({ data: { user: null, session: null }, error: e }); res.push(await H.login({ phone: ph, password: 'Passw0rd', _ip: '198.51.100.7' })); }
    });
    sb.auth.signInWithPassword = real;
    ok('GoTrue band / javobsiz — «xizmat band» (parol noto‘g‘ri emas), token yo‘q', res.every(x => x.ok === false && /vaqtincha band/.test(x.error || '') && !x.access_token), JSON.stringify(res));
    ok('… urinish SANALMAYDI (xato yozuvi yo‘q); jurnalda bir ogohlantirish', !state.auth_login_attempts.some(a => a.phone === ph && a.ok === false) && errs.filter(l => /GoTrue javob bermadi/.test(l)).length === 1, JSON.stringify({ att: state.auth_login_attempts, errs }));
    const r = await H.login({ phone: ph, password: 'Xato00001', _ip: '198.51.100.7' });
    ok('haqiqiy xato parol — avvalgidek: umumiy xabar, urinish sanaladi', r.ok === false && /noto‘g‘ri/.test(r.error || '') && state.auth_login_attempts.filter(a => a.phone === ph && a.ok === false).length === 1, JSON.stringify(r));
  }

  // ---------------- audit 2026-12-15 (A10-F3): OTP — butun tizim bo'yicha soatlik / kunlik chegara ----------------
  sec('A10-F3: OTP umumiy chegarasi (barcha raqam va IP) — soatlik va kunlik; aniq rad, SMS yo‘q, jurnalda ogohlantirish');
  {
    // Turli raqam va IP'lardan (har IP'da ko'pi bilan 2 ta) — telefon / IP limitlariga tegmaydi.
    const seed = (state, n, agoMs, purp) => { for (let i = 0; i < n; i++) state.otp_codes.push({ id: ++state.__otpSeq, phone: '99800' + String(1000000 + i), purpose: purp || (i % 3 ? 'register' : 'reset'), codeHash: 'g' + i, expiresAt: new Date(Date.now() + 1e5).toISOString(), attempts: 0, consumed: true, ip: '192.0.2.' + (i % 250), createdAt: new Date(Date.now() - agoMs).toISOString() }); };
    const s = setup({ otpMaxGlobalPerHour: 30, otpMaxGlobalPerDay: 50 });
    seed(s.state, 29, 5000, 'reset');
    let r = await s.H.requestOtp({ phone: '998900000581', purpose: 'register', _ip: '198.51.100.31' });
    ok('29 ta (soatlik chegara 30) — hali yuboriladi', r.ok === true && s.captured.length === 1, JSON.stringify(r));
    const { out: r2, errs } = await captureErr(() => s.H.requestOtp({ phone: '998900000582', purpose: 'register', _ip: '198.51.100.32' }));
    ok('30 ga yetganda — aniq rad, SMS yo‘q, kod yozilmadi', r2.ok === false && /vaqtincha to‘xtatildi/.test(r2.error || '') && s.captured.length === 1 && !s.state.otp_codes.some(o => o.phone === '998900000582'), JSON.stringify(r2));
    ok('jurnalda ogohlantirish (soatlik 30/30)', errs.some(l => /OTP UMUMIY LIMIT/.test(l) && /soatlik 30\/30/.test(l)), JSON.stringify(errs));
    const s2 = setup({ otpMaxGlobalPerHour: 30, otpMaxGlobalPerDay: 50 });
    seed(s2.state, 50, 3 * 3600e3);   // 3 soat oldin: soatlikka kirmaydi, kunlikka kiradi
    const { out: r3, errs: e3 } = await captureErr(() => s2.H.requestOtp({ phone: '998900000583', purpose: 'register', _ip: '198.51.100.33' }));
    ok('kunlik chegara (50) — soatlik bo‘sh bo‘lsa ham rad; jurnalda «kunlik 50/50»', r3.ok === false && /vaqtincha/.test(r3.error || '') && s2.captured.length === 0 && e3.some(l => /kunlik 50\/50/.test(l)), JSON.stringify({ r3, e3 }));
    const s3 = setup({ otpMaxGlobalPerHour: 30, otpMaxGlobalPerDay: 50 });
    seed(s3.state, 60, 25 * 3600e3);  // 25 soat oldin — kunlikka ham kirmaydi
    r = await s3.H.requestOtp({ phone: '998900000584', purpose: 'register', _ip: '198.51.100.34' });
    ok('24 soatdan eski kodlar sanalmaydi', r.ok === true && s3.captured.length === 1, JSON.stringify(r));
    // Parol tiklash ham (har SMS pulli) — ro'yxatdagi raqamga ham chegarada yuborilmaydi.
    const s4 = setup({ otpMaxGlobalPerHour: 30, otpMaxGlobalPerDay: 50 });
    const ph = '998900000585';
    await s4.H.requestOtp({ phone: ph, purpose: 'register' });
    const t = await s4.H.verifyOtp({ phone: ph, purpose: 'register', code: s4.lastCode() });
    await s4.H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Aka', role: 'parent' });
    seed(s4.state, 30, 5000);
    const n0 = s4.captured.length;
    const { out: r4 } = await captureErr(() => s4.H.requestOtp({ phone: ph, purpose: 'reset', _ip: '198.51.100.35' }));
    ok('parol tiklash ham chegarada — rad, SMS yo‘q', r4.ok === false && /vaqtincha/.test(r4.error || '') && s4.captured.length === n0, JSON.stringify(r4));
    // Standart chegaralar: 400 / soat, 2000 / kun.
    const s5 = setup();
    seed(s5.state, 399, 5000, 'reset');
    r = await s5.H.requestOtp({ phone: '998900000586', purpose: 'register', _ip: '198.51.100.36' });
    const { out: r6 } = await captureErr(() => s5.H.requestOtp({ phone: '998900000587', purpose: 'register', _ip: '198.51.100.37' }));
    ok('standart soatlik chegara — 400 (399 dan keyin ok, 400 da rad)', r.ok === true && r6.ok === false && /vaqtincha/.test(r6.error || ''), JSON.stringify({ r, r6 }));
  }

  // ---------------- xavfsizlik tekshiruvi 2026-12-22 ----------------
  sec('2026-12-22 №1: ro‘yxat kodlari umumiy chegaraning 60% i; parol tiklash shundan keyin ham ishlaydi');
  {
    const s = setup({ otpMaxGlobalPerHour: 30, otpMaxGlobalPerDay: 50 });   // ro'yxat ulushi: 18 / soat
    const seed = (n, purp) => { for (let i = 0; i < n; i++) s.state.otp_codes.push({ id: ++s.state.__otpSeq, phone: '99801' + String(1000000 + i) + purp.length, purpose: purp, codeHash: 'q' + purp + i, expiresAt: new Date(Date.now() + 1e5).toISOString(), attempts: 0, consumed: true, ip: '192.0.2.' + (i % 250), createdAt: new Date(Date.now() - 5000).toISOString() }); };
    const ph = '998900000602';
    await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '198.51.100.60' });
    const t0 = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    await s.H.register({ ticket: t0.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Aka', role: 'parent' });
    seed(18, 'register');
    const { out: r1 } = await captureErr(() => s.H.requestOtp({ phone: '998900000601', purpose: 'register', _ip: '198.51.100.61' }));
    ok('ro‘yxat ulushi (18) to‘lganda — yangi ro‘yxat kodi rad', r1.ok === false && /vaqtincha/.test(r1.error || ''), JSON.stringify(r1));
    const n0 = s.captured.length;
    const r2 = await s.H.requestOtp({ phone: ph, purpose: 'reset', _ip: '198.51.100.62' });
    ok('shu paytda parol tiklash kodi yuboriladi', r2.ok === true && s.captured.length === n0 + 1, JSON.stringify({ r2, n: s.captured.length }));
  }
  sec('2026-12-22 №1: IPv6 — butun /64 tarmog‘i bitta manba (har so‘rovni yangi manzildan yuborib limitni chetlab bo‘lmaydi)');
  {
    const s = setup({ otpMaxPerIpHour: 3 });
    let last = null;
    for (let i = 0; i < 5; i++) last = await s.H.requestOtp({ phone: '99890000061' + i, purpose: 'register', _ip: '2001:db8:5:6:' + (i + 1).toString(16) + '::1' });
    ok('bir /64 dan 5 ta turli manzil — 3 tadan keyin rad', s.captured.length === 3 && last.ok === false && /Juda ko‘p/.test(last.error || ''), JSON.stringify({ n: s.captured.length, last }));
    const r = await s.H.requestOtp({ phone: '998900000619', purpose: 'register', _ip: '2001:db8:5:7::1' });
    ok('boshqa /64 — alohida sanaladi', r.ok === true, JSON.stringify(r));
  }
  sec('2026-12-22 №2: «ro‘yxatdan o‘tganmi» tekshiruvi IP bo‘yicha cheklangan');
  {
    const s = setup({ registerCheckMaxPerIpHour: 5 });
    const ph = '998900000620';
    await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '198.51.100.90' });
    const t = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    await s.H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Aka', role: 'parent' });
    const outs = [];
    for (let i = 0; i < 6; i++) outs.push(await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '198.51.100.91' }));
    ok('5 marta — aniq «ro‘yxatdan o‘tgan» javobi', outs.slice(0, 5).every(o => o.ok === false && !/Juda ko‘p/.test(o.error || '')), JSON.stringify(outs.slice(0, 5)));
    ok('6-marta — «Juda ko‘p so‘rov» (raqam holati ochilmaydi)', /Juda ko‘p/.test(outs[5].error || ''), JSON.stringify(outs[5]));
  }
  sec('2026-12-22 №8: ticket bir martalik');
  {
    const s = setup();
    const ph = '998900000630';
    await s.H.requestOtp({ phone: ph, purpose: 'register', _ip: '198.51.100.95' });
    const t = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    const r1 = await s.H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Aka', role: 'parent' });
    await s.H.requestOtp({ phone: ph, purpose: 'reset', _ip: '198.51.100.96' });
    const rt = await s.H.verifyOtp({ phone: ph, purpose: 'reset', code: s.lastCode() });
    const a = await s.H.resetConfirm({ ticket: rt.ticket, newPassword: 'NewPassw0rd1' });
    const b = await s.H.resetConfirm({ ticket: rt.ticket, newPassword: 'Hijack3dPass' });
    ok('ro‘yxat ticketi ishladi', r1.ok === true, JSON.stringify(r1));
    ok('parol tiklash: birinchi marta — ok', a.ok === true, JSON.stringify(a));
    ok('parol tiklash: o‘sha ticket qayta — rad', b.ok === false && /muddati/.test(b.error || ''), JSON.stringify(b));
  }

  // ---------------- telefon almashtirish: joriy parol, raqam tekshiruvi chegarasi ----------------
  sec('telefon almashtirish: seansning o‘zi yetmaydi — joriy parol server talabi; rollar bo‘yicha hech kim qulflanib qolmaydi');
  {
    const reg = async (s, ph, role) => {
      await s.H.requestOtp({ phone: ph, purpose: 'register' });
      const t = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
      await s.H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Aka', role });
      return s.state.users.find(u => u.phone === ph);
    };
    const s = setup();
    const u = await reg(s, '998900000701', 'parent');
    const n0 = s.captured.length;
    let r = await s.H.requestOtp({ phone: '998900000702', purpose: 'change_phone', jwt: u.id });
    ok('parolsiz (eski ochiq sahifa) — aniq xabar, SMS yo‘q', r.ok === false && r.needPassword === true && /joriy parol/.test(r.error) && /yangilang/.test(r.error) && s.captured.length === n0, JSON.stringify(r));
    r = await s.H.requestOtp({ phone: '998900000702', purpose: 'change_phone', jwt: u.id, password: 'Xato0000' });
    ok('xato parol — rad, SMS yo‘q', r.ok === false && /Joriy parol noto‘g‘ri/.test(r.error) && s.captured.length === n0, JSON.stringify(r));
    ok('o‘z kirishi buzilmadi (telefon + parol)', (await s.H.login({ phone: '998900000701', password: 'Passw0rd' })).ok === true);
    // Har rol: telefon hisobi (Direktor, kassir, ota-ona) va eski email hisobi — to'g'ri parol bilan almashtiradi va yangi raqam bilan kiradi
    const roles = [['director', '998900000711'], ['kassir', '998900000712'], ['parent', '998900000713']];
    for (const [role, ph] of roles) {
      const x = await reg(s, ph, 'parent'); x.role = role; x.status = role === 'director' ? '' : 'active';
      const nw = ph.slice(0, 11) + String(4 + Number(ph.slice(-1)));
      r = await s.H.requestOtp({ phone: nw, purpose: 'change_phone', jwt: x.id, password: 'Passw0rd' });
      const v = await s.H.verifyOtp({ phone: nw, purpose: 'change_phone', code: s.lastCode() });
      const c = await s.H.changePhoneConfirm({ ticket: v.ticket });
      const l = await s.H.login({ phone: nw, password: 'Passw0rd' });
      ok(role + ': to‘g‘ri parol bilan almashtirdi va yangi raqam bilan kirdi', r.ok && c.ok && l.ok === true && l.role === role, JSON.stringify({ r, c, l }));
    }
    s.state.authUsers.push({ id: 'uid_mail', email: 'xodim@maktab.test', password: 'Email0ne' });
    s.state.users.push({ id: 'uid_mail', email: 'xodim@maktab.test', role: 'zavuch', status: null });
    r = await s.H.requestOtp({ phone: '998900000721', purpose: 'change_phone', jwt: 'uid_mail', password: 'Email0ne' });
    ok('eski email hisobi — o‘z emaili paroli bilan tekshiriladi', r.ok === true, JSON.stringify(r));
    s.state.authUsers.push({ id: 'uid_goog', email: 'ona@gmail.test', password: null, providers: ['google'] });
    s.state.users.push({ id: 'uid_goog', email: 'ona@gmail.test', role: 'parent', status: 'active' });
    r = await s.H.requestOtp({ phone: '998900000722', purpose: 'change_phone', jwt: 'uid_goog', password: 'Nimadir1' });
    ok('paroli yo‘q (Google) hisob — administratorga yo‘naltiriladi', r.ok === false && /administrator/.test(r.error), JSON.stringify(r));
  }
  {
    // Parol tanlash: bitta hisobga 5 ta xato (parallel ham), keyin to'g'ri parol ham kutadi; kirish (login) bundan ta'sirlanmaydi
    const s = setup();
    s.state.authUsers.push({ id: 'uid_p', email: '998900000731@phone.test', password: 'Passw0rd' });
    s.state.users.push({ id: 'uid_p', phone: '998900000731', email: '998900000731@phone.test', role: 'parent', status: 'active' });
    const rs = await Promise.all(Array.from({ length: 12 }, (_, i) => s.H.requestOtp({ phone: '998900000732', purpose: 'change_phone', jwt: 'uid_p', password: 'Xato000' + i })));
    ok('12 parallel xato parol — faqat 5 tasi tekshirildi', rs.filter(x => x.wrongPassword).length === 5 && rs.filter(x => x.locked).length === 7, JSON.stringify(rs.map(x => x.error)));
    ok('login ta’sirlanmadi', (await s.H.login({ phone: '998900000731', password: 'Passw0rd' })).ok === true);
    // Baza / GoTrue uzilishi urinish deb sanalmaydi
    const s2 = setup();
    s2.state.authUsers.push({ id: 'uid_p', email: '998900000731@phone.test', password: 'Passw0rd' });
    s2.state.users.push({ id: 'uid_p', phone: '998900000731', role: 'parent', status: 'active' });
    s2.state.__failGetUser = true;
    const { out: dn } = await captureErr(async () => { const a = []; for (let i = 0; i < 7; i++) a.push(await s2.H.requestOtp({ phone: '998900000732', purpose: 'change_phone', jwt: 'uid_p', password: 'Passw0rd' })); return a; });
    s2.state.__failGetUser = false;
    const up = await s2.H.requestOtp({ phone: '998900000732', purpose: 'change_phone', jwt: 'uid_p', password: 'Passw0rd' });
    ok('kirish xizmati uzilsa — «vaqtincha band», keyin to‘g‘ri parol ishlaydi', dn.every(x => /vaqtincha band/.test(x.error)) && up.ok === true, JSON.stringify({ dn: dn[6], up }));
  }
  {
    // «Bu telefon band» — bitta hisob soatiga 10 ta raqamdan ortig'ini so'rab ko'ra olmaydi
    const s = setup({ otpMaxPerIpHour: 1000 });
    s.state.authUsers.push({ id: 'uid_p', email: '998900000731@phone.test', password: 'Passw0rd' });
    s.state.users.push({ id: 'uid_p', phone: '998900000731', role: 'parent', status: 'active' });
    for (let i = 0; i < 40; i++) s.state.users.push({ id: 'x' + i, phone: '9989100000' + String(10 + i), role: 'parent', status: 'active' });
    const rs = [];
    for (let i = 0; i < 40; i++) rs.push(await s.H.requestOtp({ phone: '9989100000' + String(10 + i), purpose: 'change_phone', jwt: 'uid_p', password: 'Passw0rd' }));
    ok('40 ta raqamdan 10 tasiga javob, qolgani «Juda ko‘p so‘rov»', rs.filter(x => /telefon band/.test(x.error || '')).length === 10 && rs.filter(x => /Juda ko‘p so‘rov/.test(x.error || '')).length === 30, JSON.stringify(rs.map(x => x.error).slice(0, 14)));
  }

  // ---------------- SMS chegaralari parallel so'rovda ham ----------------
  sec('SMS chegaralari bir vaqtda kelgan so‘rovlarda ham ushlanadi (raqam, IP, umumiy, ro‘yxat ulushi)');
  {
    const s = setup();
    const a = await Promise.all(Array.from({ length: 21 }, () => s.H.requestOtp({ phone: '998900000801', purpose: 'register', _ip: '198.51.100.81' })));
    ok('bitta raqamga 21 parallel — 1 ta SMS', s.captured.length === 1 && a.filter(x => x.ok).length === 1, s.captured.length);
    const s2 = setup();
    await Promise.all(Array.from({ length: 28 }, (_, i) => s2.H.requestOtp({ phone: '9989000008' + String(10 + i), purpose: 'register', _ip: '198.51.100.82' })));
    ok('bitta IP dan 28 raqam parallel — 20 ta SMS (IP chegarasi)', s2.captured.length === 20, s2.captured.length);
    const s3 = setup({ otpMaxGlobalPerHour: 30 });
    await captureErr(() => Promise.all(Array.from({ length: 60 }, (_, i) => s3.H.requestOtp({ phone: '9989000009' + String(10 + i), purpose: 'register', _ip: '203.0.113.' + i }))));
    ok('60 ta turli IP va raqam parallel — ro‘yxat ulushi (18) dan oshmaydi', s3.captured.length === 18, s3.captured.length);
  }

  // ---------------- o'chirilgan hisob ----------------
  sec('«Foydalanuvchilar»dan o‘chirilgan hisob — seans berilmaydi; qayta ro‘yxatdan o‘tish ochiq; baza xatosi «o‘chirilgan» emas');
  {
    const s = setup();
    const ph = '998900000901';
    await s.H.requestOtp({ phone: ph, purpose: 'register' });
    let t = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    await s.H.register({ ticket: t.ticket, password: 'Passw0rd', firstName: 'Sinov', lastName: 'Aka', role: 'parent' });
    s.state.__failSelect = { users: true };
    const { out: d } = await captureErr(() => s.H.login({ phone: ph, password: 'Passw0rd' }));
    ok('users o‘qilmadi — «vaqtincha band» (token ham yo‘q)', d.ok === false && /vaqtincha band/.test(d.error) && !d.access_token, JSON.stringify(d));
    s.state.__failSelect = null;
    s.state.users = s.state.users.filter(u => u.phone !== ph); s.state.otp_codes.length = 0;
    await new Promise(res => setTimeout(res, 1100));   // yangi ticket boshqa soniyada imzolansin
    const r = await s.H.login({ phone: ph, password: 'Passw0rd' });
    ok('qator yo‘q — token berilmaydi, aniq xabar', r.ok === false && !r.access_token && !r.refresh_token && /o‘chirilgan/.test(r.error), JSON.stringify(r));
    await s.H.requestOtp({ phone: ph, purpose: 'register' });
    t = await s.H.verifyOtp({ phone: ph, purpose: 'register', code: s.lastCode() });
    const g = await s.H.register({ ticket: t.ticket, password: 'Yangi0ne', firstName: 'Sinov', lastName: 'Aka', role: 'parent' });
    ok('qaytadan ro‘yxatdan o‘tib kira oladi', g.ok === true && (await s.H.login({ phone: ph, password: 'Yangi0ne' })).ok === true, JSON.stringify(g));
  }

  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error('TEST CRASH:', e); process.exit(1); });
