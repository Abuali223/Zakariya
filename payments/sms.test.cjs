// =====================================================================
// sms.test.cjs — payments/sms.cjs (Eskiz) birlik testlari: tarmoqsiz, soxta `https` bilan.
//   node sms.test.cjs
//   Tekshiradi: login/send, 401 -> qayta login, xato bosqichi (e.stage: login | send), timeout (osilib qolmaydi),
//   SMS matni yordamchilari (fmtSom/fmtMonth/fillTpl, Toshkent sanasi).
// =====================================================================
const Module = require('module');
const { EventEmitter } = require('events');

let plan = [];           // har https.request uchun navbatdagi xatti-harakat
const calls = [];
const fakeHttps = {
  request(opts, onRes) {
    const step = plan.shift() || { status: 500, body: '{}' };
    const call = { path: opts.path, method: opts.method, auth: (opts.headers || {}).Authorization || '', body: '' };
    calls.push(call);
    const req = new EventEmitter();
    let timer = null, done = false;
    req.write = (b) => { call.body += String(b); };
    req.setTimeout = (ms, cb) => { call.tmo = ms; if (step.hang) timer = setTimeout(cb, Math.min(ms, 50)); };
    req.destroy = (err) => { if (done) return; done = true; if (timer) clearTimeout(timer); setImmediate(() => req.emit('error', err || new Error('destroyed'))); };
    req.end = () => setImmediate(() => {
      // Haqiqiy Node kabi: avval 'socket', keyin TLS 'secureConnect' (preconn* — ulanish o'rnatilmaydi).
      const sock = new EventEmitter(); req.emit('socket', sock);
      if (step.preconnHang) return;                            // TLS hech qachon ulanmaydi -> ulanish timeout'i
      if (step.preconnErr) { done = true; const e = new Error(step.preconnErr); e.code = step.preconnErr; return req.emit('error', e); }
      sock.emit('secureConnect');
      run();
    });
    const run = () => {
      if (step.hang) return;                                   // javob kelmaydi -> setTimeout ishlaydi
      if (step.cut) {                                          // sarlavha keldi, javob yarmida uzildi
        return setImmediate(() => { const res = new EventEmitter(); res.statusCode = 200; res.complete = false; onRes(res);
          res.emit('data', '{"id":'); res.emit('aborted'); res.emit('close'); });
      }
      if (step.error) { done = true; const e = new Error(step.error); e.code = step.error; return setImmediate(() => req.emit('error', e)); }
      setImmediate(() => { done = true; const res = new EventEmitter(); res.statusCode = step.status; res.complete = true; onRes(res); res.emit('data', step.body); res.emit('end'); });
    };
    return req;
  },
};
const origLoad = Module._load;
Module._load = function (request, parent, isMain) { if (request === 'https') return fakeHttps; return origLoad.apply(this, arguments); };
process.env.ESKIZ_TIMEOUT_MS = '30';
const S = require('./sms.cjs');

let pass = 0, fail = 0;
const ok = (n, c, x) => { if (c) pass++; else { fail++; console.log('  ✗ FAIL:', n, x !== undefined ? JSON.stringify(x) : ''); } };
const LOGIN_OK = { status: 200, body: JSON.stringify({ data: { token: 'T1' } }) };
const SEND_OK = { status: 200, body: JSON.stringify({ id: 'abc', status: 'waiting' }) };

(async () => {
  // 1) oddiy: login + send
  plan = [LOGIN_OK, SEND_OK]; calls.length = 0;
  let E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p', from: '4546' });
  let r = await E.send('+998 90 123 45 67', 'Salom');
  ok('yuborildi', r.ok && r.id === 'abc', r);
  ok('kanonik raqam + Bearer token', calls[1].path === '/api/message/sms/send' && calls[1].auth === 'Bearer T1', calls);

  // 2) noto'g'ri raqam — so'rov yuborilmaydi
  plan = []; calls.length = 0;
  r = await E.send('12345', 'x');
  ok('bad_phone', !r.ok && /bad_phone/.test(r.error) && calls.length === 0, r);

  // 3) 401 -> qayta login -> yuborildi
  plan = [{ status: 401, body: '{}' }, { status: 200, body: JSON.stringify({ data: { token: 'T2' } }) }, SEND_OK]; calls.length = 0;
  r = await E.send('901234567', 'x');
  ok('401 -> qayta login -> ok', r.ok && calls.length === 3 && calls[2].auth === 'Bearer T2', calls);

  // 4) login rad etildi -> istisno, stage=login (SMS aniq ketmagan)
  plan = [{ status: 200, body: JSON.stringify({ message: 'Invalid' }) }]; calls.length = 0;
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'bad' });
  let err = null; try { await E.send('901234567', 'x'); } catch (e) { err = e; }
  ok('login xatosi -> stage=login', err && err.stage === 'login' && /login muvaffaqiyatsiz/.test(err.message), err && { stage: err.stage, msg: err.message });

  // 5) yuborish paytida ulanish rad etildi -> stage=send, code=ECONNREFUSED
  plan = [LOGIN_OK, { error: 'ECONNREFUSED' }]; calls.length = 0;
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p' });
  err = null; try { await E.send('901234567', 'x'); } catch (e) { err = e; }
  ok('ECONNREFUSED -> stage=send, code', err && err.stage === 'send' && err.code === 'ECONNREFUSED', err && { stage: err.stage, code: err.code });

  // 6) javob kelmaydi -> timeout (osilib qolmaydi), stage=send
  plan = [LOGIN_OK, { hang: true }]; calls.length = 0;
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p' });
  err = null; const t0 = Date.now(); try { await E.send('901234567', 'x'); } catch (e) { err = e; }
  ok('timeout -> eskiz_timeout, stage=send, tez tugadi', err && /eskiz_timeout/.test(err.message) && err.stage === 'send' && Date.now() - t0 < 2000, err && { msg: err.message, stage: err.stage });

  // 7) Eskiz rad javobi (istisno emas) -> {ok:false, error}, ANIQ (ambiguous=false) -> 'failed'
  plan = [LOGIN_OK, { status: 400, body: JSON.stringify({ message: 'Этот смс текст еще не прошел модерацию' }) }];
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p' });
  r = await E.send('901234567', 'x');
  ok('rad javobi -> ok:false + matn, aniq', !r.ok && /модерац/.test(r.error) && r.ambiguous === false && S.sendStatus(r) === 'failed', r);
  // 7b) gateway 502 HTML -> noaniq ('unknown')
  plan = [LOGIN_OK, { status: 502, body: '<html>Bad Gateway</html>' }];
  r = await E.send('901234567', 'x');
  ok('502 HTML -> ambiguous -> unknown', !r.ok && r.ambiguous === true && S.sendStatus(r) === 'unknown', r);
  // 7c) 200, lekin id/status yo'q -> noaniq
  plan = [LOGIN_OK, { status: 200, body: JSON.stringify({ message: 'ok?' }) }];
  r = await E.send('901234567', 'x');
  ok('200 id yo\'q -> unknown', !r.ok && S.sendStatus(r) === 'unknown', r);
  // 7d) istisno tasnifi
  ok('sendStatus: login istisnosi -> failed; ECONNRESET -> unknown; ok -> sent',
    S.sendStatus(null, Object.assign(new Error('x'), { stage: 'login' })) === 'failed' &&
    S.sendStatus(null, Object.assign(new Error('x'), { code: 'ECONNRESET', stage: 'send' })) === 'unknown' &&
    S.sendStatus(null, Object.assign(new Error('x'), { code: 'ENOTFOUND', stage: 'send' })) === 'failed' &&
    S.sendStatus({ ok: true }) === 'sent');

  // 7e) 429 HTML (JSON emas) — 4xx: aniq rad -> failed
  plan = [{ status: 429, body: '<html>Too Many Requests</html>' }];   // token keshda — login so'rovi yo'q
  r = await E.send('901234567', 'x');
  ok('429 HTML -> aniq rad (failed)', !r.ok && r.ambiguous === false && S.sendStatus(r) === 'failed', r);
  // 7f) javob yarmida uzildi -> osilib qolmaydi, eskiz_aborted (stage=send -> unknown)
  plan = [{ cut: true }];
  err = null; const t1 = Date.now(); try { await E.send('901234567', 'x'); } catch (e) { err = e; }
  ok('javob uzildi -> eskiz_aborted, stage=send, unknown', err && /eskiz_aborted/.test(err.message) && err.stage === 'send' && S.sendStatus(null, err) === 'unknown' && Date.now() - t1 < 2000, err && { msg: err.message, stage: err.stage });

  // 7g) TLS ulanish o'rnatilmasdan xato (masalan ETIMEDOUT) -> preconnect -> ANIQ ketmagan (failed, qayta urinish mumkin)
  plan = [{ preconnErr: 'ETIMEDOUT' }];
  err = null; try { await E.send('901234567', 'x'); } catch (e) { err = e; }
  ok('ulanishgacha xato -> preconnect, definitelyNotSent, failed', err && err.preconnect === true && S.definitelyNotSent(err) && S.sendStatus(null, err) === 'failed', err && { code: err.code, pre: err.preconnect });
  // 7h) TLS umuman ulanmaydi -> ulanish timeout'i (osilib qolmaydi), preconnect
  plan = [{ preconnHang: true }];
  err = null; const t2 = Date.now(); try { await E.send('901234567', 'x'); } catch (e) { err = e; }
  ok('ulanish timeout -> eskiz_connect_timeout, preconnect, tez', err && /eskiz_connect_timeout/.test(err.message) && err.preconnect === true && Date.now() - t2 < 2000, err && { msg: err.message, pre: err.preconnect });
  // 7i) ulangandan keyin uzilish (ECONNRESET) -> preconnect EMAS -> unknown
  plan = [{ error: 'ECONNRESET' }];
  err = null; try { await E.send('901234567', 'x'); } catch (e) { err = e; }
  ok('ulangandan keyin ECONNRESET -> unknown', err && !err.preconnect && S.sendStatus(null, err) === 'unknown', err && { code: err.code, pre: err.preconnect });
  // canonMobile / smsName
  ok('canonMobile: UZ mobil ha, 8-xx/landline/+siz chet el yo\'q', S.canonMobile('+998 70 014 37 77') === '998700143777' && S.canonMobile('901234567') === '998901234567' && S.canonMobile('8 90 123 45 67') === '' && S.canonMobile('998611234567') === '' && S.canonMobile('79161234567') === '');
  ok('canonMobile: chet el raqami (+ bilan, ma\'lumot sifatida to\'g\'ri) — SMS uchun yo\'q', S.canonMobile('+7 916 123 45 67') === '' && S.canonMobile('+48 789 706 619') === '');

  // 7j) SMS FAQAT O'zbekiston raqamlariga: chet el raqami -> bad_phone:intl, Eskiz'ga so'rov YO'Q (kanonik yoki + bilan)
  plan = [SEND_OK]; calls.length = 0;
  r = await E.send('+7 903 157 11 24', 'Salom');
  ok('chet el (+7) -> bad_phone:intl, so\'rov yo\'q', !r.ok && r.error === 'bad_phone:intl' && r.intl === true && calls.length === 0, { r, calls });
  r = await E.send('48789706619', 'Salom');          // bazadagi kanonik (+siz) chet el raqami
  ok('kanonik chet el -> bad_phone:intl, so\'rov yo\'q', !r.ok && r.error === 'bad_phone:intl' && calls.length === 0, { r, calls });
  plan = [SEND_OK]; calls.length = 0;
  r = await E.send('+998 90 123 45 67', 'x');
  { const q = new URLSearchParams(calls[0] && calls[0].body);
    ok('O\'zbekiston: /sms/send + from', r.ok && calls[0].path === '/api/message/sms/send' && q.get('mobile_phone') === '998901234567' && q.get('from') === '4546', calls); }
  plan = []; calls.length = 0;
  r = await E.send('8 903 157 11 24', 'x');
  ok('noaniq (+siz) chet el -> bad_phone, so\'rov yo\'q', !r.ok && /^bad_phone/.test(r.error) && calls.length === 0, r);
  r = await E.send('+7 903 157 11', 'x');
  ok('chala chet el (+, 9 raqam) -> bad_phone (O\'zbekistonga aylanmaydi)', !r.ok && /^bad_phone/.test(r.error) && calls.length === 0, r);
  plan = [{ status: 400, body: JSON.stringify({ message: { mobile_phone: ['invalid'] } }) }]; calls.length = 0;
  r = await E.send('+998 90 123 45 67', 'x');
  ok('rad javobidagi obyekt xabar -> matn (aniq rad)', !r.ok && /mobile_phone/.test(r.error) && r.ambiguous === false, r);
  ok('smsName: GSM-7 apostrof', S.smsName('Oʻgʻiloy  Qobuljonova') === "O'g'iloy Qobuljonova");

  // 7k) templates(): GET /api/user/templates — Eskiz'dagi matnlar (naqsh, asl matn, holat); hech narsa yuborilmaydi
  const TPLS = { success: true, result: [{ id: 5, template: "Eslatma: %w uchun %w oy to'lovi", original_text: "Eslatma: {name} uchun {month} oy to'lovi", status: 'service' },
    { id: 6, template: '', original_text: 'Boshqa {name}', status: 'moderation' }] };
  plan = [LOGIN_OK, { status: 200, body: JSON.stringify(TPLS) }]; calls.length = 0;
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p' });
  r = await E.templates();
  ok('templates: ro\'yxat (id, naqsh, asl matn, holat)', r.ok && r.list.length === 2 && r.list[0].id === 5 && r.list[0].template === TPLS.result[0].template
    && r.list[0].original === TPLS.result[0].original_text && r.list[0].status === 'service' && r.list[1].template === '' && r.list[1].status === 'moderation', r);
  ok('templates: login + GET /api/user/templates (Bearer), SMS so\'rovi YO\'Q', calls.length === 2 && calls[1].path === '/api/user/templates' && calls[1].method === 'GET'
    && calls[1].auth === 'Bearer T1' && !calls.some(c => /sms\/send/.test(c.path)), calls);
  plan = [{ status: 401, body: '{}' }, { status: 200, body: JSON.stringify({ data: { token: 'T9' } }) }, { status: 200, body: JSON.stringify(TPLS) }]; calls.length = 0;
  r = await E.templates();
  ok('templates: 401 -> qayta login -> ro\'yxat', r.ok && r.list.length === 2 && calls.length === 3 && calls[2].auth === 'Bearer T9', calls);
  plan = [{ status: 500, body: '<html>err</html>' }];
  r = await E.templates();
  ok('templates: 500 -> ok:false http_500 (istisno emas)', !r.ok && r.error === 'http_500', r);
  plan = [{ status: 403, body: JSON.stringify({ message: 'Forbidden' }) }];
  r = await E.templates();
  ok('templates: rad xabari matni', !r.ok && r.error === 'Forbidden', r);
  plan = [{ status: 200, body: JSON.stringify({ data: [{ id: 1, template: 'A %w', original_text: 'A {x}', status: 'reklama' }] }) }];
  r = await E.templates();
  ok('templates: {data:[...]} shakli ham', r.ok && r.list.length === 1 && r.list[0].status === 'reklama', r);
  plan = [{ status: 200, body: JSON.stringify({ success: true, result: [null, { id: 2 }] }) }];
  r = await E.templates();
  ok('templates: chala yozuvlar xatosiz (bo\'sh satrlar)', r.ok && r.list.length === 2 && r.list[0].template === '' && r.list[1].status === '', r);
  plan = [{ error: 'ECONNREFUSED' }];
  err = null; try { await E.templates(); } catch (e) { err = e; }
  ok('templates: ulanish xatosi -> istisno (stage=send) — chaqiruvchi ushlaydi', err && err.code === 'ECONNREFUSED' && err.stage === 'send', err && { code: err.code, stage: err.stage });
  plan = [{ status: 200, body: JSON.stringify(TPLS) }]; calls.length = 0;
  r = await S.makeEskiz({ token: 'TOK' }).templates();
  ok('templates: faqat token bilan — login yo\'q', r.ok && calls.length === 1 && calls[0].auth === 'Bearer TOK', calls);
  ok('DEF_OTP ASCII (GSM-7) va {code} bor', /^[\x00-\x7F]*$/.test(S.DEF_OTP) && /\{code\}/.test(S.DEF_OTP));

  // 7l) ixtiyoriy timeoutMs (OTP ~8 s): BITTA umumiy muddat — login + yuborish; berilmasa avvalgidek (ESKIZ_TIMEOUT_MS)
  plan = [LOGIN_OK, SEND_OK]; calls.length = 0;
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p' });
  r = await E.send('901234567', 'x', { timeoutMs: 8000 });
  ok('timeoutMs: login va yuborish so‘rovlari ≤ 8000 ms (umumiy muddat)', r.ok && calls.length === 2 && calls.every(c => c.tmo > 7000 && c.tmo <= 8000) && calls[1].tmo <= calls[0].tmo, calls.map(c => c.tmo));
  plan = [SEND_OK]; calls.length = 0;
  r = await E.send('901234567', 'x');
  ok('timeoutMs berilmasa — avvalgidek (ESKIZ_TIMEOUT_MS=30)', r.ok && calls.length === 1 && calls[0].tmo === 30, calls.map(c => c.tmo));
  plan = [{ hang: true }]; calls.length = 0;
  err = null; const t3 = Date.now(); try { await E.send('901234567', 'x', { timeoutMs: 40 }); } catch (e) { err = e; }
  ok('timeoutMs: javob kelmasa — eskiz_timeout (osilib qolmaydi), stage=send', err && /eskiz_timeout/.test(err.message) && err.stage === 'send' && calls[0].tmo <= 40 && Date.now() - t3 < 2000, err && { msg: err.message, tmo: calls[0] && calls[0].tmo });
  plan = [{ status: 401, body: '{}' }, { status: 200, body: JSON.stringify({ data: { token: 'T3' } }) }, SEND_OK]; calls.length = 0;
  r = await E.send('901234567', 'x', { timeoutMs: 8000 });
  ok('timeoutMs: 401 -> qayta login ham shu muddat ichida', r.ok && calls.length === 3 && calls.every(c => c.tmo <= 8000), calls.map(c => c.tmo));
  plan = [{ status: 200, body: JSON.stringify({ data: [] }) }]; calls.length = 0;
  r = await E.templates();
  ok('templates() muddati o‘zgarmagan (30)', r.ok && calls[0].tmo === 30, calls.map(c => c.tmo));
  // templates({timeoutMs}) — tizim holati (kalit amal qiladimi, 3 s): login + GET bitta umumiy muddat ichida; rad — httpStatus
  plan = [LOGIN_OK, { status: 200, body: JSON.stringify({ data: [] }) }]; calls.length = 0;
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p' });
  r = await E.templates({ timeoutMs: 3000 });
  ok('templates({timeoutMs:3000}): login + GET ≤ 3000 ms (umumiy muddat)', r.ok && calls.length === 2 && calls.every(c => c.tmo > 2000 && c.tmo <= 3000) && calls[1].tmo <= calls[0].tmo, calls.map(c => c.tmo));
  plan = [{ status: 401, body: '{}' }]; calls.length = 0;
  r = await S.makeEskiz({ token: 'ESKI-TOKEN' }).templates({ timeoutMs: 3000 });
  ok('templates: token rejimida 401 -> ok:false + httpStatus 401 (qayta login yo‘q)', !r.ok && r.httpStatus === 401 && calls.length === 1, { r, n: calls.length });
  plan = [{ status: 200, body: JSON.stringify({ message: 'Неверный пароль' }) }]; calls.length = 0;
  err = null; try { await S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'xato' }).templates({ timeoutMs: 3000 }); } catch (e) { err = e; }
  ok('templates: parol xato -> istisno stage=login (SMS so‘rovi yo‘q)', err && err.stage === 'login' && calls.length === 1 && calls[0].path === '/api/auth/login', err && { stage: err.stage, calls });

  // 7m) balance(): GET /api/user/get-limit (tizim holati) — SMS yuborilmaydi
  plan = [LOGIN_OK, { status: 200, body: JSON.stringify({ status: 'success', data: { balance: 125000 } }) }]; calls.length = 0;
  E = S.makeEskiz({ eskizEmail: 'a@b', eskizPassword: 'p' });
  r = await E.balance({ timeoutMs: 3000 });
  ok('balance: {data:{balance}} -> ok, GET get-limit (Bearer), ≤ 3000 ms', r.ok && r.balance === 125000 && calls[1].path === '/api/user/get-limit' && calls[1].method === 'GET' && calls[1].auth === 'Bearer T1' && calls.every(c => c.tmo <= 3000) && !calls.some(c => /sms\/send/.test(c.path)), { r, calls });
  plan = [{ status: 401, body: '{}' }, { status: 200, body: JSON.stringify({ data: { token: 'T4' } }) }, { status: 200, body: JSON.stringify({ data: { balance: 0 } }) }]; calls.length = 0;
  r = await E.balance();
  ok('balance: 401 -> qayta login -> 0 so‘m ham ok', r.ok && r.balance === 0 && calls.length === 3 && calls[2].auth === 'Bearer T4', { r, calls });
  plan = [{ status: 403, body: JSON.stringify({ message: 'Forbidden' }) }];
  r = await E.balance();
  ok('balance: rad -> ok:false + httpStatus', !r.ok && r.httpStatus === 403 && r.error === 'Forbidden', r);
  plan = [{ status: 200, body: JSON.stringify({ data: {} }) }];
  r = await E.balance();
  ok('balance: balans yo‘q javob -> ok:false', !r.ok && r.httpStatus === 200, r);
  plan = [{ error: 'ECONNREFUSED' }];
  err = null; try { await E.balance(); } catch (e) { err = e; }
  ok('balance: ulanish xatosi -> istisno (stage=send)', err && err.code === 'ECONNREFUSED' && err.stage === 'send', err && { code: err.code, stage: err.stage });

  // 8) matn yordamchilari
  ok('fmtSom', S.fmtSom(4510000) === '4 510 000' && S.fmtSom(0) === '0');
  ok('fmtMonth', S.fmtMonth('2026-09') === '09.2026');
  ok('fillTpl', S.fillTpl('A {name} {due} {x}', { name: 'Ali', due: '5' }) === 'A Ali 5 ');
  ok('tashkentDay (UTC 20:30 -> ertasi)', S.tashkentDay(Date.parse('2026-10-15T20:30:00Z')) === '2026-10-16');
  ok('tashkentDayStartISO', S.tashkentDayStartISO('2026-10-16') === '2026-10-15T19:00:00.000Z');
  ok('DEF_DEBT ASCII (GSM-7)', /^[\x00-\x7F]*$/.test(S.DEF_DEBT) && /^[\x00-\x7F]*$/.test(S.DEF_NEW));

  // 9) tinch soatlar va kuniga 1 SMS navbati
  const T = iso => Date.parse(iso);
  ok('tashkentHour (UTC+5)', S.tashkentHour(T('2026-10-30T03:59:00Z')) === 8 && S.tashkentHour(T('2026-10-30T04:00:00Z')) === 9 && S.tashkentHour(T('2026-10-30T19:30:00Z')) === 0);
  ok('tashkentDow: UTC shanba kechasi = Toshkent yakshanba', S.tashkentDow(T('2026-10-31T12:00:00Z')) === 6 && S.tashkentDow(T('2026-10-31T20:00:00Z')) === 0);
  ok('sendWindow: standart [9,20]', JSON.stringify(S.sendWindow({})) === '[9,20]' && JSON.stringify(S.sendWindow(null)) === '[9,20]');
  ok('sendWindow: false -> cheklovsiz (null)', S.sendWindow({ sendHours: false }) === null);
  ok('sendWindow: to\'g\'ri oraliq (satr raqamlar ham)', JSON.stringify(S.sendWindow({ sendHours: [8, 21] })) === '[8,21]' && JSON.stringify(S.sendWindow({ sendHours: ['8', '21'] })) === '[8,21]' && JSON.stringify(S.sendWindow({ sendHours: [0, 24] })) === '[0,24]');
  ok('sendWindow: noto\'g\'ri -> standart', [[20, 9], [9, 9], [-1, 5], [8.5, 20], [9, 25], [9], 'x'].every(h => JSON.stringify(S.sendWindow({ sendHours: h })) === '[9,20]'));
  ok('inSendWindow: 09:00 ichida, 08:59 / 20:00 tashqarida', S.inSendWindow({}, T('2026-10-30T04:00:00Z')) && S.inSendWindow({}, T('2026-10-30T14:59:00Z'))
    && !S.inSendWindow({}, T('2026-10-30T03:59:00Z')) && !S.inSendWindow({}, T('2026-10-30T15:00:00Z')));
  ok('inSendWindow: sendHours=false -> doim ruxsat', S.inSendWindow({ sendHours: false }, T('2026-10-30T22:00:00Z')));
  const cands = [{ id: 'b', month: '2026-10', due: 100 }, { id: 'a', month: '2026-09', due: 50 }, { id: 'c', month: '2026-10', due: 300 }, { id: 'd', month: '2026-10', due: 300 }];
  const ord = S.orderDebtCandidates(cands).map(x => x.id).join('');
  ok('orderDebtCandidates: eng eski oy, keyin katta qarz, keyin id', ord === 'acdb', ord);
  ok('orderDebtCandidates: asl ro\'yxat o\'zgarmaydi', cands.map(x => x.id).join('') === 'bacd' && S.orderDebtCandidates(null).length === 0);
  const sib = [{ key: 'A', id: 'a', month: '2026-09', due: 900 }, { key: 'B', id: 'b', month: '2026-10', due: 100 }];
  ok('orderDebtCandidates: hech yuborilmagan bola birinchi (aka-uka navbati)', S.orderDebtCandidates(sib, { A: '2026-11-02T05:00:00Z' }).map(x => x.key).join('') === 'BA'
    && S.orderDebtCandidates(sib, { A: '2026-11-02T05:00:00Z', B: '2026-11-05T05:00:00Z' }).map(x => x.key).join('') === 'AB'
    && S.orderDebtCandidates(sib, {}).map(x => x.key).join('') === 'AB');

  // ---- PKG-9: notify_settings -> avtomatik SMS rejasi (sms-worker auto) ----
  const NS = extra => [
    { id: 'general', enabled: true, hourFrom: 9, hourTo: 20 },
    { id: 'new_invoice', enabled: false, days: [0, 1, 2, 3, 4, 5, 6], lookbackDays: 14, enabledAt: null },
    { id: 'debt_reminder', enabled: false, days: [1, 4], dayOfMonth: 10 },
    { id: 'manual_remind', enabled: true },
  ].map(r => Object.assign({}, r, (extra || {})[r.id] || {}));
  const MON = T('2026-11-02T06:00:00Z');   // Dushanba, Toshkent 11:00
  { const p = S.resolveAutoPlan(null, MON, {});
    ok('auto: sozlama o‘qilmadi (null) -> ok=false (HECH NARSA yuborilmaydi)', p.ok === false && /o‘qilmadi/.test(p.error)); }
  { const p = S.resolveAutoPlan(NS(), MON, {});
    ok('auto: standart (ikkala tur o‘chiq) -> hech narsa', p.ok && !p.new.run && !p.debt.run && p.new.reason === 'o‘chirilgan' && p.debt.reason === 'o‘chirilgan', p); }
  { const p = S.resolveAutoPlan([], MON, {});
    ok('auto: qatorlar yo‘q -> hech narsa (sabab: qator yo‘q)', p.ok && !p.new.run && !p.debt.run && /qatori yo‘q/.test(p.new.reason), p); }
  { const en = '2026-11-01T10:00:00Z';
    const p = S.resolveAutoPlan(NS({ new_invoice: { enabled: true, enabledAt: en } }), MON, {});
    ok('auto: yangi faktura yoqilgan -> since = max(hozir−14 kun, yoqilgan vaqt) = yoqilgan vaqt', p.new.run && p.new.since === new Date(en).toISOString(), p.new);
    const p2 = S.resolveAutoPlan(NS({ new_invoice: { enabled: true, enabledAt: '2026-09-01T00:00:00Z', lookbackDays: 3 } }), MON, {});
    ok('auto: uzoq vaqt oldin yoqilgan -> since = hozir − 3 kun', p2.new.run && p2.new.since === new Date(MON - 3 * 864e5).toISOString(), p2.new);
    const p3 = S.resolveAutoPlan(NS({ new_invoice: { enabled: true, enabledAt: null } }), MON, {});
    ok('auto: yoqilgan, lekin vaqti yo‘q -> yuborilmaydi (eski fakturalarga xabar ketmasin)', !p3.new.run && /yoqilgan vaqti/.test(p3.new.reason), p3.new);
    const p4 = S.resolveAutoPlan(NS({ new_invoice: { enabled: true, enabledAt: en, days: [2, 3] } }), MON, {});
    ok('auto: yangi faktura faqat Sesh/Chor -> dushanba yo‘q', !p4.new.run && /Dush/.test(p4.new.reason), p4.new);
    const p5 = S.resolveAutoPlan(NS({ new_invoice: { enabled: true, enabledAt: en, days: [] } }), MON, {});
    ok('auto: hech qaysi kun tanlanmagan -> yo‘q', !p5.new.run && /hech qaysi kun/.test(p5.new.reason), p5.new); }
  { const p = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true } }), MON, {});
    ok('auto: qarz eslatmasi Dushanba (1,4) -> HA, 10-sanadan', p.debt.run && p.debt.dayOfMonth === 10 && JSON.stringify(p.debt.days) === '[1,4]', p.debt);
    const tue = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true } }), T('2026-11-03T06:00:00Z'), {});
    ok('auto: seshanba -> qarz eslatmasi kuni emas', !tue.debt.run && /Sesh/.test(tue.debt.reason), tue.debt);
    const dm = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true, dayOfMonth: 15, days: [1] } }), MON, {});
    ok('auto: oyning kuni sozlamadan (15)', dm.debt.run && dm.debt.dayOfMonth === 15, dm.debt);
    // to'lov muddati — 10-sana (egasi qarori 2026-11-30): 10 dan oldingi kun saqlangan bo'lsa ham eslatma 10-sanadan keyin
    const d5 = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true, dayOfMonth: 5, days: [1] } }), MON, {});
    ok('auto: oyning kuni 5 -> 10 (muddatdan oldin «qarz» SMS yo‘q)', d5.debt.run && d5.debt.dayOfMonth === 10, d5.debt);
    const d9 = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true, dayOfMonth: 9, days: [1] } }), MON, {}), d10 = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true, dayOfMonth: 10, days: [1] } }), MON, {});
    ok('auto: oyning kuni 9 -> 10; 10 -> 10', d9.debt.dayOfMonth === 10 && d10.debt.dayOfMonth === 10, [d9.debt.dayOfMonth, d10.debt.dayOfMonth]); }
  { const night = T('2026-11-02T16:30:00Z');   // Toshkent 21:30
    const p = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true } }), night, {});
    ok('auto: tinch soat (umumiy 9–20) -> 21:30 da yo‘q', !p.debt.run && /tinch soat/.test(p.debt.reason) && p.debt.inWindow === false, p.debt);
    const p2 = S.resolveAutoPlan(NS({ general: { hourFrom: 8, hourTo: 22 }, debt_reminder: { enabled: true } }), night, {});
    ok('auto: umumiy soat 8–22 -> 21:30 da HA', p2.debt.run && JSON.stringify(p2.debt.window) === '[8,22]', p2.debt);
    const p3 = S.resolveAutoPlan(NS({ general: { hourFrom: 8, hourTo: 22 }, debt_reminder: { enabled: true, hourFrom: 10, hourTo: 12 } }), night, {});
    ok('auto: turning o‘z soati (10–12) umumiydan ustun', !p3.debt.run && JSON.stringify(p3.debt.window) === '[10,12]', p3.debt);
    const p4 = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true } }), night, {}, { ignoreWindow: true });
    ok('auto: sinov (ignoreWindow) -> tinch soat to‘xtatmaydi, lekin belgilanadi', p4.debt.run && p4.debt.inWindow === false, p4.debt);
    const p5 = S.resolveAutoPlan(NS({ general: { hourFrom: null, hourTo: null }, debt_reminder: { enabled: true } }), night, { sendHours: [8, 23] });
    ok('auto: sozlamada soat yo‘q -> config.json sendHours', p5.debt.run && JSON.stringify(p5.debt.window) === '[8,23]', p5.debt); }
  { const p = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true, smsActive: '  Qarz {name} {due}  ' } }), MON, { templates: { debt: 'CFG {name}' } });
    ok('auto: faol matn Sozlamalardan (bo‘shliqsiz)', p.debt.template === 'Qarz {name} {due}' && p.debt.tplSource === 'settings', p.debt);
    const p2 = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true, smsActive: '' } }), MON, { templates: { debt: 'CFG {name}' } });
    ok('auto: matn bo‘sh -> config.json', p2.debt.template === 'CFG {name}' && p2.debt.tplSource === 'config', p2.debt);
    const p3 = S.resolveAutoPlan(NS({ debt_reminder: { enabled: true } }), MON, {});
    ok('auto: hech qayerda yo‘q -> standart matn', p3.debt.template === S.DEF_DEBT && p3.debt.tplSource === 'default', p3.debt);
    const p4 = S.resolveAutoPlan(NS({ new_invoice: { enabled: true, enabledAt: '2026-11-01T00:00:00Z', smsDraft: 'QORALAMA' } }), MON, {});
    ok('auto: qoralama matn HECH QACHON yuborilmaydi (faqat faol)', p4.new.template === S.DEF_NEW, p4.new); }
  ok('smsParts: 160 GSM = 1, 161 = 2; UCS-2 70 = 1, 71 = 2; ^ — 2 belgi', S.smsParts('a'.repeat(160)).parts === 1 && S.smsParts('a'.repeat(161)).parts === 2
    && S.smsParts('ў'.repeat(70)).parts === 1 && S.smsParts('ў'.repeat(71)).parts === 2 && S.smsParts('^').n === 2);
  ok('nsWindow: noto‘g‘ri soat -> null', S.nsWindow({ hourFrom: 20, hourTo: 9 }) === null && S.nsWindow({ hourFrom: 9 }) === null && JSON.stringify(S.nsWindow({ hourFrom: 0, hourTo: 24 })) === '[0,24]');

  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
