/**
 * auth/tg-bot-admin.cjs — Telegram botni ADMIN PANELDAN ulash («Sozlamalar» → «🤖 Telegram bot»). Faqat FAOL direktor.
 * -------------------------------------------------------------------
 *   POST /authapi/tg-bot-status      { jwt }         -> { ok, connected, source, bot, botName, connectedAt, webhook }
 *   POST /authapi/tg-bot-save        { jwt, token }  -> { ok, bot, botName, connectedAt, replaced?, canJoinGroups? }
 *   POST /authapi/tg-bot-disconnect  { jwt }         -> { ok, already?, webhookRemoved, configBot }
 *   HTTP: 401 — JWT yo'q / yaroqsiz; 403 — faol direktor emas; 400 — kalit noto'g'ri ko'rinishda yoki Telegram rad etdi;
 *         502 — Telegram bilan aloqa / webhook o'rnatilmadi; 503 — GoTrue javob bermadi; 500 — baza xatosi.
 *
 * MAXFIYLIK: kalit (botToken) brauzerdan faqat BIR TOMONGA keladi (saqlash). Hech bir javobda, logda, xato matnida kalit yo'q
 *   (server/telegram.cjs xato matnidan kalitni o'zi o'chiradi). Kalit public.tg_bot_config jadvalida — uni faqat service_role
 *   o'qiydi (migration/tg-bot-config.sql: anon / authenticated, Direktor ham, jadvalga kira olmaydi).
 *
 * Saqlash tartibi (yarim holat qolmasin):
 *   1) kalit ko'rinishi (raqam:satr) -> 2) Telegram getMe (kalit ishlaydimi, bu botmi) -> 3) yangi tasodifiy webhook maxfiy satri bilan
 *   setWebhook (config.telegram.publicUrl, standart https://iqroacademy.uz/authapi/tg-webhook) -> 4) bazaga yozish (service_role).
 *   4) bajarilmasa — yangi webhook o'chiriladi (bot hech qayerga ulanmagan holatda qoladi, eski bazaviy holat o'zgarmaydi).
 *   Boshqa bot kaliti bilan almashtirilsa — eski botning webhook'i ham o'chiriladi (eski bot xabarlari endi kelmaydi).
 *   So'ng onChange() — auth-server botni QAYTA ISHGA TUSHIRMASDAN yangilaydi (webhook va havolalar yangi bot bilan ishlaydi).
 *   Cron ishchilari (sms-worker, tg-daily) har ishga tushganda bazadan o'qiydi.
 */
'use strict';
const crypto = require('crypto');
const { readBotRow, looksLikeToken, TABLE, DEFAULT_PUBLIC_URL } = require('../server/tg-config.cjs');

const ALLOWED_UPDATES = ['message', 'callback_query', 'my_chat_member'];

function makeTgBotAdmin(deps) {
  const { sb } = deps;
  const makeTelegram = deps.makeTelegram || require('../server/telegram.cjs').makeTelegram;
  const fileCfg = deps.fileCfg || {};
  const onChange = deps.onChange || (async () => {});
  const nowIso = deps.now ? () => new Date(deps.now()).toISOString() : () => new Date().toISOString();
  const randomSecret = deps.randomSecret || (() => crypto.randomBytes(24).toString('hex'));
  const log = deps.log || ((...a) => console.log(new Date().toISOString(), 'tg-bot:', ...a));
  const verifyUser = deps.verifyUser || (async jwt => { const uid = await deps.verifyJwt(jwt); return uid ? { uid } : { invalid: true }; });
  const fail = (httpStatus, error, extra) => Object.assign({ ok: false, httpStatus, error }, extra || {});
  const isActive = u => { const s = String((u && u.status) || ''); return s === '' || s === 'active'; };
  const tgFor = token => makeTelegram({ token, apiBase: fileCfg.apiBase, timeoutMs: fileCfg.timeoutMs || 10000, maxRetries: 0 });
  const publicUrl = () => String(fileCfg.publicUrl || DEFAULT_PUBLIC_URL);

  async function caller(body) {
    const jwt = String((body && body.jwt) || '');
    if (!jwt) return { err: fail(401, 'Avval tizimga kiring.') };
    const v = await verifyUser(jwt);
    if (v && v.unavailable) return { err: fail(503, 'Kirish tizimi (GoTrue) javob bermayapti — birozdan so‘ng qayta urinib ko‘ring.') };
    if (!v || !v.uid) return { err: fail(401, 'Seans eskirgan — qayta kiring.') };
    const { data, error } = await sb.from('users').select('id,role,status').eq('id', String(v.uid)).limit(1);
    if (error) return { err: fail(500, 'Baza xatosi. Qayta urinib ko‘ring.') };
    const u = (data && data[0]) || null;
    if (!u || u.role !== 'director' || !isActive(u)) return { err: fail(403, 'Ruxsat yo‘q: Telegram botni faqat faol direktor ulaydi.') };
    return { actor: String(v.uid) };
  }
  async function currentRow() {
    const r = await readBotRow(sb);
    if (r.error) {
      const msg = String(r.error.message || '') + ' ' + String(r.error.code || '');
      if (/tg_bot_config|PGRST205|42P01|does not exist|schema cache/i.test(msg)) return { missing: true };
      return { error: true };
    }
    return { row: r.row };
  }
  async function writeRow(prev, patch) {
    const q = prev ? sb.from(TABLE).update(patch).eq('id', 'main') : sb.from(TABLE).insert(Object.assign({ id: 'main' }, patch));
    const { error } = await q;
    return !error;
  }
  const dbMissing = () => fail(500, 'Baza yangilanmagan (tg_bot_config jadvali yo‘q) — avval deploy qiling: bash deploy.sh');

  // ---- Holat (kalitsiz) ----
  async function status(body) {
    const c = await caller(body); if (c.err) return c.err;
    const cur = await currentRow();
    if (cur.error) return fail(500, 'Baza xatosi. Qayta urinib ko‘ring.');
    const row = cur.row;
    let source = null, token = '', out = { bot: '', botName: '', connectedAt: null };
    if (row && row.botToken) { source = 'admin'; token = String(row.botToken); out = { bot: row.botUsername || '', botName: row.botName || '', connectedAt: row.connectedAt || null }; }
    else if (fileCfg.botToken) { source = 'config'; token = String(fileCfg.botToken); out = { bot: fileCfg.botUsername || '', botName: '', connectedAt: null }; }
    let webhook = null;
    if (token) {
      const tg = tgFor(token);
      const wi = await tg.getWebhookInfo().catch(() => ({ ok: false }));
      if (wi && wi.ok) {
        const w = wi.result || {};
        webhook = { set: !!w.url, here: w.url === publicUrl(), pending: Number(w.pending_update_count || 0),
          lastError: w.last_error_message ? String(w.last_error_message).slice(0, 200) : '', lastErrorAt: w.last_error_date ? new Date(w.last_error_date * 1000).toISOString() : null };
      } else webhook = { unknown: true, error: (wi && wi.error) ? String(wi.error).slice(0, 160) : 'Telegram javob bermadi' };
      if (!out.bot && source === 'config') { const me = await tg.getMe().catch(() => null); if (me && me.ok && me.result) out.bot = me.result.username || ''; }
    }
    return Object.assign({ ok: true, connected: !!token, source, webhook, dbReady: !cur.missing }, out);
  }

  // ---- Saqlash va ulash ----
  async function save(body) {
    const c = await caller(body); if (c.err) return c.err;
    const token = String((body && body.token) || '').trim();
    if (!looksLikeToken(token)) return fail(400, 'Kalit noto‘g‘ri ko‘rinishda. @BotFather bergan kalitni to‘liq nusxalang (masalan 123456789:AAH…).');
    const cur = await currentRow();
    if (cur.missing) return dbMissing();
    if (cur.error) return fail(500, 'Baza xatosi — hech narsa o‘zgarmadi. Qayta urinib ko‘ring.');
    const prev = cur.row;
    const url = publicUrl();
    if (!/^https:\/\//.test(url)) return fail(500, 'Server sozlamasi: config.telegram.publicUrl https:// bilan boshlanishi kerak.');
    const tg = tgFor(token);
    const me = await tg.getMe().catch(e => ({ ok: false, error: String((e && e.message) || e) }));
    if (!me || !me.ok || !me.result) {
      const st = Number((me && me.status) || 0);
      if (st === 401 || st === 404) return fail(400, 'Telegram bu kalitni qabul qilmadi (noto‘g‘ri yoki bekor qilingan kalit). @BotFather’dan kalitni qayta nusxalang.');
      return fail(502, 'Telegram bilan aloqa bo‘lmadi — birozdan so‘ng qayta urinib ko‘ring.');
    }
    if (me.result.is_bot === false) return fail(400, 'Bu kalit bot kaliti emas.');
    const secret = randomSecret();
    const wh = await tg.setWebhook(url, secret, ALLOWED_UPDATES).catch(e => ({ ok: false, error: String((e && e.message) || e) }));
    if (!wh || !wh.ok) {
      log('setWebhook xato:', String((wh && wh.error) || '').slice(0, 160));
      return fail(502, 'Bot tekshirildi, lekin Telegram webhook’ni o‘rnatmadi — birozdan so‘ng qayta urinib ko‘ring.');
    }
    const at = nowIso();
    const patch = { botToken: token, webhookSecret: secret, botId: Number(me.result.id) || null, botUsername: String(me.result.username || ''),
      botName: String(me.result.first_name || '').slice(0, 120), connectedAt: at, connectedBy: c.actor, updatedAt: at };
    if (!(await writeRow(prev, patch))) {
      await tg.deleteWebhook().catch(() => {});
      log('bazaga yozilmadi — yangi webhook o‘chirildi');
      return fail(500, 'Baza xatosi — bot ulanmadi (hech narsa o‘zgarmadi). Qayta urinib ko‘ring.');
    }
    const oldToken = (prev && prev.botToken) ? String(prev.botToken) : (fileCfg.botToken ? String(fileCfg.botToken) : '');
    const replaced = !!oldToken && oldToken.split(':')[0] !== token.split(':')[0];
    if (replaced) await tgFor(oldToken).deleteWebhook().catch(() => {});
    try { await onChange(); } catch (e) { log('qayta yuklash xato:', String((e && e.message) || e).slice(0, 160)); }
    log(`ulandi: @${patch.botUsername} (direktor ${c.actor})${replaced ? ' — oldingi bot almashtirildi' : ''}`);
    return { ok: true, bot: patch.botUsername, botName: patch.botName, connectedAt: at, replaced, canJoinGroups: !!me.result.can_join_groups };
  }

  // ---- Uzish ----
  async function disconnect(body) {
    const c = await caller(body); if (c.err) return c.err;
    const cur = await currentRow();
    if (cur.missing) return dbMissing();
    if (cur.error) return fail(500, 'Baza xatosi. Qayta urinib ko‘ring.');
    const prev = cur.row;
    if (!prev || !prev.botToken) return { ok: true, already: true, webhookRemoved: false, configBot: !!fileCfg.botToken };
    const del = await tgFor(String(prev.botToken)).deleteWebhook().catch(() => ({ ok: false }));
    const at = nowIso();
    if (!(await writeRow(prev, { botToken: null, webhookSecret: null, botId: null, botUsername: null, botName: null, connectedAt: null, connectedBy: c.actor, updatedAt: at })))
      return fail(500, 'Baza xatosi — bot uzilmadi. Qayta urinib ko‘ring.');
    try { await onChange(); } catch (e) { log('qayta yuklash xato:', String((e && e.message) || e).slice(0, 160)); }
    log(`uzildi: @${prev.botUsername || '?'} (direktor ${c.actor})`);
    return { ok: true, webhookRemoved: !!(del && del.ok), configBot: !!fileCfg.botToken };
  }

  return { status, save, disconnect };
}

module.exports = { makeTgBotAdmin, ALLOWED_UPDATES };
