/**
 * tg-config.cjs — Telegram bot sozlamasini (kalit, webhook maxfiy satri, bot nomi) BITTA joydan aniqlash (server tomoni).
 * -------------------------------------------------------------------
 *   const { resolveTelegram, readBotRow } = require('../server/tg-config.cjs');
 *   const T = await resolveTelegram({ sb, fileCfg: CFG.telegram });   // -> null | { botToken, webhookSecret, botUsername, …, source }
 *
 * Tartib:
 *   1) public.tg_bot_config (id 'main') — admin paneldan ulangan bot («Sozlamalar» → «🤖 Telegram bot»; auth/tg-bot-admin.cjs).
 *      Jadvalni faqat service_role o'qiydi (migration/tg-bot-config.sql) — brauzerga hech qachon chiqmaydi.
 *   2) config.json → «telegram» bloki (avvalgi usul: qo'lda yozilgan botToken / webhookSecret).
 *   Kalit va maxfiy satr JUFT olinadi (bazadagi kalit + bazadagi maxfiy satr; config'dagi kalit + config'dagi satr) — aralashmaydi.
 *   Qolgan sozlamalar (apiBase, timeoutMs, perSecond, linkTtlSec, publicUrl, enabled) — doim config'dan.
 *   Baza o'qilmasa (jadval hali yo'q — deploy qilinmagan, tarmoq) — jim holda config'ga qaytiladi (xizmat to'xtamaydi).
 * Bu modul kalitni HECH QAYERGA chiqarmaydi (log ham yo'q).
 */
'use strict';
const TABLE = 'tg_bot_config';
const COLS = 'id,botToken,webhookSecret,botId,botUsername,botName,connectedAt,connectedBy,updatedAt';
const DEFAULT_PUBLIC_URL = 'https://iqroacademy.uz/authapi/tg-webhook';

// Bazadagi qator (yoki null). Xato -> { error } (chaqiruvchi o'zi hal qiladi).
async function readBotRow(sb) {
  if (!sb || typeof sb.from !== 'function') return { row: null };
  try {
    const { data, error } = await sb.from(TABLE).select(COLS).eq('id', 'main').limit(1);
    if (error) return { row: null, error };
    return { row: (Array.isArray(data) ? data[0] : data) || null };
  } catch (e) { return { row: null, error: { message: String((e && e.message) || e) } }; }
}

// Bot API kaliti ko'rinishi: <raqamli bot id>:<35 belgi atrofida [A-Za-z0-9_-]>.
const TOKEN_RE = /^(\d{5,15}):([A-Za-z0-9_-]{30,60})$/;
const looksLikeToken = t => TOKEN_RE.test(String(t || ''));

async function resolveTelegram(o) {
  o = o || {};
  const file = o.fileCfg || {};
  const base = {
    apiBase: file.apiBase, timeoutMs: file.timeoutMs, perSecond: file.perSecond, linkTtlSec: file.linkTtlSec,
    publicUrl: file.publicUrl || DEFAULT_PUBLIC_URL, enabled: file.enabled,
  };
  const { row } = await readBotRow(o.sb);
  if (row && row.botToken) {
    return Object.assign(base, { botToken: String(row.botToken), webhookSecret: String(row.webhookSecret || ''),
      botUsername: String(row.botUsername || ''), source: 'admin' });
  }
  if (file.botToken) {
    return Object.assign(base, { botToken: String(file.botToken), webhookSecret: String(file.webhookSecret || ''),
      botUsername: String(file.botUsername || ''), source: 'config' });
  }
  return null;
}

module.exports = { resolveTelegram, readBotRow, looksLikeToken, TABLE, DEFAULT_PUBLIC_URL };
