/**
 * backup-alert.cjs — ZAXIRA OGOHLANTIRISHI: tungi zaxira yoki tashqi nusxa olinmasa, eskirsa yoki to'liq bo'lmasa — Direktorga Telegram.
 *   CRON bilan har soatda (o'rnatish — migration/deploy/offsite-setup.sh). Holat — «🩺 Tizim holati» bilan bir manba (health.cjs: backup, offsite).
 *   «Kunlik hisobot» o'chiq bo'lsa ham ishlaydi: bu ogohlantirish, hisobot emas.
 *   - 08:00–21:59 (Toshkent) oralig'ida; har muammo uchun kuniga BIR MARTA (sms_log 'zaxira__<kun>__<tekshiruv>__<bog'lanish>');
 *   - tuzalganda — bir marta «yana joyida» (oxirgi 7 kunda ogohlantirish ketgan bo'lsa);
 *   - ulangan Direktor bo'lmasa — faqat log'ga yozadi. Server butunlay o'chsa bu xabar KETMAYDI — buni tashqi qo'riqchi aytadi
 *     (docs/zaxira/qoriqchi.gs — email).
 *   cd /opt/iqror/auth && node backup-alert.cjs [--dry]
 */
'use strict';
const { directorLinks, deliver, tkDay, tkHour } = require('./tg-daily.cjs');
const KEYS = ['backup', 'offsite'];
const TITLE = { backup: 'Serverdagi zaxira', offsite: 'Serverdan tashqaridagi nusxa' };
const when = s => { const t = Date.parse(String(s || '')); if (!Number.isFinite(t)) return ''; const d = new Date(t + 5 * 3600e3).toISOString(); return `${d.slice(8, 10)}.${d.slice(5, 7)}.${d.slice(0, 4)} ${d.slice(11, 16)}`; };
function badText(c) {
  return [`🔴 ${TITLE[c.key] || c.name}: muammo`, String(c.info || 'sababi noma’lum'), when(c.at) ? `Oxirgi yaxshi nusxa: ${when(c.at)}` : 'Yaxshi nusxa vaqti noma’lum',
    '', 'Sayt ishlayveradi, lekin shu tuzalmaguncha yangi ma’lumot himoyasiz. Texnik mas’ulga ayting: admin «Sozlamalar» → «Tizim holati».'].join('\n');
}
const okText = c => `🟢 ${TITLE[c.key] || c.name}: yana joyida${when(c.at) ? ` (${when(c.at)})` : ''}`;

async function runAlert({ sb, tg, health, dry, now, log }) {
  log = log || ((...a) => console.log(new Date().toISOString(), ...a));
  const t = now ? now() : Date.now(), out = { sent: 0, skipped: 0, problems: 0 };
  const checks = (await health.runChecks()).filter(c => c && KEYS.includes(c.key));
  const bad = checks.filter(c => c.ok === false);
  out.problems = bad.length;
  if (bad.length) log('⚠️ zaxira:', bad.map(c => `${c.key}: ${c.info}`).join(' | '));
  if (dry) return Object.assign(out, { texts: bad.map(badText) });
  if (tkHour(t) < 8 || tkHour(t) > 21) return Object.assign(out, { reason: 'tun' });
  const rr = await directorLinks(sb, { all: true });
  if (rr.error) { log(`❌ ${rr.table} o‘qilmadi:`, rr.message); return Object.assign(out, { reason: rr.error, exit: 1 }); }
  if (!rr.rcpt.length) { if (bad.length) log('❌ ogohlantirish yuborilmadi: Telegram ulangan Direktor yo‘q'); return Object.assign(out, { reason: 'norecipients' }); }
  for (const l of rr.rcpt) for (const c of checks) {
    let id, text;
    if (c.ok === false) { id = `zaxira__${tkDay(t)}__${c.key}__${l.id}`; text = badText(c); }
    else if (c.ok === true) {
      // oxirgi 7 kunda shu bog'lanishga shu tekshiruv bo'yicha ogohlantirish ketganmi (eng oxirgisi) — har ogohlantirishga bitta «joyida»
      const days = Array.from({ length: 7 }, (_, i) => `zaxira__${tkDay(t - i * 864e5)}__${c.key}__${l.id}`);
      const { data, error } = await sb.from('sms_log').select('id,status').in('id', days);
      if (error) { log('❌ sms_log o‘qilmadi:', error.message); continue; }
      const last = days.find(d => (data || []).some(r => r.id === d && r.status === 'sent'));
      if (!last) continue;
      id = `zaxira_ok__${last}`; text = okText(c);
    } else continue;
    const r = await deliver({ sb, tg, log, label: 'Zaxira ogohlantirishi', id, chatId: l.chatId, text, when: 'bugun',
      rec: { type: 'zaxira', status: 'sending', attempts: 1, message: text.slice(0, 1000), channel: 'telegram', phone: '' } });
    if (r.sent) out.sent++; else if (r.skipped) out.skipped++;
  }
  if (out.sent) log(`Zaxira ogohlantirishi: ${out.sent} ta yuborildi`);
  return out;
}
module.exports = { runAlert, badText, okText };

if (require.main === module) {
  (async () => {
    const fs = require('fs'), path = require('path');
    const CFG = JSON.parse(fs.readFileSync(path.join(__dirname, process.env.IQROR_CONFIG || 'config.json'), 'utf8'));
    const { db } = require('../server/backend.js')({ ...CFG, __dir: __dirname });
    const TGC = (await require('../server/tg-config.cjs').resolveTelegram({ sb: db._sb, fileCfg: CFG.telegram || {} })) || CFG.telegram || {};
    const dry = process.argv.includes('--dry');
    const tg = require('../server/telegram.cjs').makeTelegram({ token: TGC.botToken || '', apiBase: TGC.apiBase, timeoutMs: TGC.timeoutMs });
    const health = require('./health.cjs').makeDeepHealth({ sb: db._sb, verifyUser: async () => ({ invalid: true }), smsCfg: { enabled: false }, cfg: { health: Object.assign({}, (CFG.auth || {}).health, { payPort: 0, aiPort: 0 }) } });
    const r = await runAlert({ sb: db._sb, tg, health, dry });
    if (dry) console.log(r.texts.length ? r.texts.join('\n\n') : 'zaxira joyida — xabar yo‘q');
    process.exit(r.exit || 0);
  })().catch(e => { console.error(new Date().toISOString(), '❌ backup-alert:', String((e && e.message) || e).slice(0, 200)); process.exit(1); });
}
