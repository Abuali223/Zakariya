// =====================================================================
// tg-bot-admin.test.cjs — admin paneldan Telegram bot ulash (auth/tg-bot-admin.cjs) va
//   server/tg-config.cjs (kalitni qayerdan olish) testlari. TARMOQSIZ: soxta Supabase (_fake.cjs, qat'iy ustunlar) va soxta Telegram.
//   Asosiy talab: bot kaliti HECH BIR javobda (status / save / disconnect, xatolar ham) chiqmasin.
//   Ishga tushirish: node tg-bot-admin.test.cjs
// =====================================================================
'use strict';
const { makeFake } = require('./_fake.cjs');
const { makeTgBotAdmin, ALLOWED_UPDATES } = require('./tg-bot-admin.cjs');
const { resolveTelegram, looksLikeToken, DEFAULT_PUBLIC_URL } = require('../server/tg-config.cjs');

let pass = 0, fail = 0;
function ok(name, cond) { if (cond) { pass++; } else { fail++; console.log('  ✗', name); } }

const TOKEN_A = '111111111:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';   // sinov kalitlari (haqiqiy emas)
const TOKEN_B = '222222222:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB';
const TOKEN_CFG = '333333333:CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC';
const SECRET_PART = t => t.split(':')[1];
const leaks = (obj, ...tokens) => { const s = JSON.stringify(obj); return tokens.some(t => s.includes(SECRET_PART(t)) || s.includes(t)); };

// Soxta Telegram: har kalit uchun xatti-harakat; chaqiruvlar jurnali.
function fakeTg(behave) {
  const calls = [];
  const make = ({ token }) => {
    const b = behave[token] || {};
    const id = Number(token.split(':')[0]);
    return {
      getMe: async () => { calls.push(['getMe', token]); return b.getMe || { ok: true, result: { id, is_bot: true, username: 'bot' + id, first_name: 'Bot ' + id, can_join_groups: true } }; },
      setWebhook: async (url, secret, allowed) => { calls.push(['setWebhook', token, url, secret, allowed]); return b.setWebhook || { ok: true, result: true }; },
      deleteWebhook: async () => { calls.push(['deleteWebhook', token]); return b.deleteWebhook || { ok: true, result: true }; },
      getWebhookInfo: async () => { calls.push(['getWebhookInfo', token]); return b.getWebhookInfo || { ok: true, result: { url: DEFAULT_PUBLIC_URL, pending_update_count: 0 } }; },
    };
  };
  return { make, calls };
}

function setup(opts) {
  opts = opts || {};
  const state = { users: [
    { id: 'u-dir', role: 'director', status: 'active' },
    { id: 'u-dir-off', role: 'director', status: 'blocked' },
    { id: 'u-acc', role: 'accountant', status: 'active' },
  ], tg_bot_config: opts.rows || [] };
  const sb = makeFake(state);
  const tg = fakeTg(opts.behave || {});
  let changes = 0;
  const A = makeTgBotAdmin({
    sb, fileCfg: opts.fileCfg || {}, makeTelegram: tg.make, onChange: async () => { changes++; },
    verifyUser: async jwt => (jwt === 'down' ? { unavailable: true } : jwt.startsWith('jwt-') ? { uid: jwt.slice(4) } : { invalid: true }),
    now: () => Date.parse('2026-12-21T10:00:00Z'), randomSecret: () => 'f'.repeat(48), log: () => {},
  });
  return { A, state, tg, changes: () => changes };
}

(async () => {
  // ---------- tg-config ----------
  {
    ok('looksLikeToken: to‘g‘ri kalit', looksLikeToken(TOKEN_A));
    ok('looksLikeToken: bo‘sh/yaroqsiz', !looksLikeToken('') && !looksLikeToken('abc:def') && !looksLikeToken('123:short'));
    const s1 = makeFake({ tg_bot_config: [{ id: 'main', botToken: TOKEN_A, webhookSecret: 'sA', botUsername: 'botA' }] });
    const r1 = await resolveTelegram({ sb: s1, fileCfg: { botToken: TOKEN_CFG, webhookSecret: 'sC', perSecond: 5 } });
    ok('resolve: bazadagi bot ustun', r1 && r1.source === 'admin' && r1.botToken === TOKEN_A && r1.webhookSecret === 'sA' && r1.botUsername === 'botA');
    ok('resolve: qolgan sozlama config’dan', r1.perSecond === 5 && r1.publicUrl === DEFAULT_PUBLIC_URL);
    const s2 = makeFake({ tg_bot_config: [{ id: 'main', botToken: null }] });
    const r2 = await resolveTelegram({ sb: s2, fileCfg: { botToken: TOKEN_CFG, webhookSecret: 'sC' } });
    ok('resolve: baza bo‘sh -> config (juft maxfiy satr bilan)', r2 && r2.source === 'config' && r2.botToken === TOKEN_CFG && r2.webhookSecret === 'sC');
    const st3 = { __failSelect: { tg_bot_config: true }, tg_bot_config: [{ id: 'main', botToken: TOKEN_A }] };
    const r3 = await resolveTelegram({ sb: makeFake(st3), fileCfg: { botToken: TOKEN_CFG } });
    ok('resolve: baza xatosi -> jim config', r3 && r3.source === 'config');
    ok('resolve: hech narsa yo‘q -> null', (await resolveTelegram({ sb: makeFake({}), fileCfg: {} })) === null);
    ok('resolve: sb yo‘q -> config', (await resolveTelegram({ fileCfg: { botToken: TOKEN_CFG } })).source === 'config');
  }

  // ---------- ruxsat ----------
  {
    const { A, tg } = setup();
    ok('jwt yo‘q -> 401', (await A.save({ token: TOKEN_A })).httpStatus === 401);
    ok('yaroqsiz jwt -> 401', (await A.status({ jwt: 'bad' })).httpStatus === 401);
    ok('GoTrue ishlamayapti -> 503', (await A.save({ jwt: 'down', token: TOKEN_A })).httpStatus === 503);
    ok('buxgalter -> 403', (await A.save({ jwt: 'jwt-u-acc', token: TOKEN_A })).httpStatus === 403);
    ok('bloklangan direktor -> 403', (await A.save({ jwt: 'jwt-u-dir-off', token: TOKEN_A })).httpStatus === 403);
    ok('noma’lum foydalanuvchi -> 403', (await A.disconnect({ jwt: 'jwt-nobody' })).httpStatus === 403);
    ok('ruxsatsiz so‘rovda Telegram chaqirilmaydi', tg.calls.length === 0);
  }

  // ---------- saqlash: muvaffaqiyat ----------
  {
    const { A, state, tg, changes } = setup();
    const r = await A.save({ jwt: 'jwt-u-dir', token: '  ' + TOKEN_A + '  ' });
    ok('save: ok', r.ok === true && r.bot === 'bot111111111' && r.botName === 'Bot 111111111' && r.replaced === false && r.canJoinGroups === true);
    ok('save: javobda kalit YO‘Q', !leaks(r, TOKEN_A));
    const row = state.tg_bot_config[0] || {};
    ok('save: bazaga yozildi', row.id === 'main' && row.botToken === TOKEN_A && row.webhookSecret === 'f'.repeat(48) && row.botId === 111111111 && row.connectedBy === 'u-dir');
    const sw = tg.calls.find(c => c[0] === 'setWebhook');
    ok('save: webhook to‘g‘ri manzil, maxfiy satr, update turlari bilan', sw && sw[2] === DEFAULT_PUBLIC_URL && sw[3] === 'f'.repeat(48) && JSON.stringify(sw[4]) === JSON.stringify(ALLOWED_UPDATES));
    ok('save: onChange chaqirildi', changes() === 1);
    const s = await A.status({ jwt: 'jwt-u-dir' });
    ok('status: ulangan (admin)', s.ok && s.connected && s.source === 'admin' && s.bot === 'bot111111111' && s.webhook && s.webhook.here === true && s.dbReady === true);
    ok('status: javobda kalit va maxfiy satr YO‘Q', !leaks(s, TOKEN_A) && !JSON.stringify(s).includes('f'.repeat(48)));

    // Xuddi shu bot kaliti qayta saqlansa — almashtirish emas, eski webhook o‘chirilmaydi
    tg.calls.length = 0;
    const r2 = await A.save({ jwt: 'jwt-u-dir', token: TOKEN_A });
    ok('save qayta: replaced=false, deleteWebhook yo‘q', r2.ok && r2.replaced === false && !tg.calls.some(c => c[0] === 'deleteWebhook'));
    ok('save qayta: bitta qator qoladi', state.tg_bot_config.length === 1);

    // Boshqa bot bilan almashtirish — eski botning webhook'i o‘chiriladi
    tg.calls.length = 0;
    const r3 = await A.save({ jwt: 'jwt-u-dir', token: TOKEN_B });
    ok('almashtirish: replaced=true', r3.ok && r3.replaced === true && r3.bot === 'bot222222222');
    ok('almashtirish: eski bot webhook o‘chirildi', tg.calls.some(c => c[0] === 'deleteWebhook' && c[1] === TOKEN_A));
    ok('almashtirish: bazada yangi kalit', state.tg_bot_config[0].botToken === TOKEN_B && state.tg_bot_config.length === 1);
    ok('almashtirish: javobda ikkala kalit ham yo‘q', !leaks(r3, TOKEN_A, TOKEN_B));

    // Uzish
    tg.calls.length = 0;
    const d = await A.disconnect({ jwt: 'jwt-u-dir' });
    ok('disconnect: ok', d.ok && d.webhookRemoved === true && d.configBot === false);
    ok('disconnect: webhook o‘chirildi', tg.calls.some(c => c[0] === 'deleteWebhook' && c[1] === TOKEN_B));
    const row2 = state.tg_bot_config[0];
    ok('disconnect: bazada kalit tozalandi', row2.botToken === null && row2.webhookSecret === null && row2.botUsername === null);
    ok('disconnect: onChange', changes() === 4);
    const d2 = await A.disconnect({ jwt: 'jwt-u-dir' });
    ok('disconnect qayta: already', d2.ok && d2.already === true);
    const s2 = await A.status({ jwt: 'jwt-u-dir' });
    ok('status: ulanmagan', s2.ok && s2.connected === false && s2.source === null && s2.webhook === null);
  }

  // ---------- saqlash: xatolar ----------
  {
    const { A, state, tg, changes } = setup();
    const bad = await A.save({ jwt: 'jwt-u-dir', token: 'salom' });
    ok('noto‘g‘ri ko‘rinish -> 400, Telegram chaqirilmaydi', bad.httpStatus === 400 && tg.calls.length === 0);
  }
  {
    const { A, state } = setup({ behave: { [TOKEN_A]: { getMe: { ok: false, status: 401, error: 'Unauthorized' } } } });
    const r = await A.save({ jwt: 'jwt-u-dir', token: TOKEN_A });
    ok('getMe 401 -> 400, bazaga yozilmaydi', r.httpStatus === 400 && state.tg_bot_config.length === 0 && !leaks(r, TOKEN_A));
  }
  {
    const { A, state } = setup({ behave: { [TOKEN_A]: { getMe: { ok: false, status: 0, error: 'timeout' } } } });
    const r = await A.save({ jwt: 'jwt-u-dir', token: TOKEN_A });
    ok('getMe tarmoq xatosi -> 502', r.httpStatus === 502 && state.tg_bot_config.length === 0);
  }
  {
    const { A, state } = setup({ behave: { [TOKEN_A]: { getMe: { ok: true, result: { id: 111111111, is_bot: false } } } } });
    ok('bot emas -> 400', (await A.save({ jwt: 'jwt-u-dir', token: TOKEN_A })).httpStatus === 400 && state.tg_bot_config.length === 0);
  }
  {
    const { A, state, changes } = setup({ behave: { [TOKEN_A]: { setWebhook: { ok: false, error: 'bad webhook' } } } });
    const r = await A.save({ jwt: 'jwt-u-dir', token: TOKEN_A });
    ok('setWebhook xato -> 502, bazaga yozilmaydi, onChange yo‘q', r.httpStatus === 502 && state.tg_bot_config.length === 0 && changes() === 0);
  }
  {
    const { A, tg } = setup();
    // jadval o‘qilmasa (masalan baza xatosi) — hech narsa o‘zgarmaydi
    const sb = makeFake({ users: [{ id: 'u-dir', role: 'director', status: 'active' }], __failSelect: { tg_bot_config: true } });
    const A2 = makeTgBotAdmin({ sb, makeTelegram: tg.make, verifyUser: async () => ({ uid: 'u-dir' }), log: () => {} });
    const r = await A2.save({ jwt: 'x', token: TOKEN_A });
    ok('baza o‘qilmasa -> 500, Telegram chaqirilmaydi', r.httpStatus === 500 && tg.calls.length === 0);
  }
  {
    // jadval hali yo‘q (deploy qilinmagan): select PGRST205 qaytaradi
    const users = [{ id: 'u-dir', role: 'director', status: 'active' }];
    const sb = { from: t => t === 'users' ? makeFake({ users }).from('users')
      : { select() { return this; }, eq() { return this; }, limit() { return Promise.resolve({ data: null, error: { code: 'PGRST205', message: "Could not find the table 'public.tg_bot_config' in the schema cache" } }); } } };
    const tg = fakeTg({});
    const A3 = makeTgBotAdmin({ sb, makeTelegram: tg.make, verifyUser: async () => ({ uid: 'u-dir' }), log: () => {} });
    const r = await A3.save({ jwt: 'x', token: TOKEN_A });
    ok('jadval yo‘q -> 500 “deploy qiling”', r.httpStatus === 500 && /deploy/.test(r.error) && tg.calls.length === 0);
    const s = await A3.status({ jwt: 'x' });
    ok('jadval yo‘q -> status dbReady=false', s.ok && s.dbReady === false && s.connected === false);
  }
  {
    // bazaga yozish xatosi -> yangi webhook qaytarib o‘chiriladi
    const users = [{ id: 'u-dir', role: 'director', status: 'active' }];
    const base = makeFake({ users, tg_bot_config: [] });
    const sb = { from: t => {
      const q = base.from(t);
      if (t !== 'tg_bot_config') return q;
      q.insert = () => ({ then: r => r({ data: null, error: { message: 'injected' } }) });
      return q;
    } };
    const tg = fakeTg({});
    let ch = 0;
    const A4 = makeTgBotAdmin({ sb, makeTelegram: tg.make, onChange: async () => { ch++; }, verifyUser: async () => ({ uid: 'u-dir' }), log: () => {} });
    const r = await A4.save({ jwt: 'x', token: TOKEN_A });
    ok('yozish xatosi -> 500', r.httpStatus === 500 && !leaks(r, TOKEN_A));
    ok('yozish xatosi -> yangi webhook o‘chirildi, onChange yo‘q', tg.calls.some(c => c[0] === 'deleteWebhook' && c[1] === TOKEN_A) && ch === 0);
  }

  // ---------- config'dagi bot ----------
  {
    const { A, state, tg } = setup({ fileCfg: { botToken: TOKEN_CFG, webhookSecret: 'sC', publicUrl: 'https://example.uz/authapi/tg-webhook' } });
    const s = await A.status({ jwt: 'jwt-u-dir' });
    ok('status: config bot', s.ok && s.connected && s.source === 'config' && s.bot === 'bot333333333' && !leaks(s, TOKEN_CFG));
    ok('status: webhook boshqa manzilda -> here=false', s.webhook && s.webhook.set === true && s.webhook.here === false);
    const d = await A.disconnect({ jwt: 'jwt-u-dir' });
    ok('disconnect: config botga tegilmaydi', d.ok && d.already && d.configBot === true && !tg.calls.some(c => c[0] === 'deleteWebhook'));
    tg.calls.length = 0;
    const r = await A.save({ jwt: 'jwt-u-dir', token: TOKEN_A });
    ok('save: config’dagi manzil ishlatiladi', tg.calls.some(c => c[0] === 'setWebhook' && c[2] === 'https://example.uz/authapi/tg-webhook'));
    ok('save: config botining webhook’i o‘chiriladi (boshqa bot)', r.replaced === true && tg.calls.some(c => c[0] === 'deleteWebhook' && c[1] === TOKEN_CFG));
  }
  {
    const { A, state, tg } = setup({ fileCfg: { publicUrl: 'http://insecure/tg' } });
    const r = await A.save({ jwt: 'jwt-u-dir', token: TOKEN_A });
    ok('publicUrl https emas -> 500, Telegram chaqirilmaydi', r.httpStatus === 500 && tg.calls.length === 0);
  }

  console.log(`tg-bot-admin: ${pass} o‘tdi, ${fail} xato`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
