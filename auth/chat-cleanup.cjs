// =====================================================================
// chat-cleanup.cjs — «Chat» bo'limining avtomatik tozalashi (egasi, 2026-12-24): har o'quv yili yakunida — 30-iyun kuni tugagach —
//   chat xabarlari va fayllari o'chadi. Baza qoidasi — migration/chat.sql (chat_purge_paths / chat_purge_commit); bu yerda faqat tartib:
//     1) bazadan muddati kelgan fayl yo'llari olinadi; 2) fayllar Storage API orqali o'chiriladi (yopiq «chat» bucket'i, boshqasi EMAS);
//     3) baza fayli rostdan yo'qolgan qatorlarni o'chiradi. Fayl o'chmasa — qatori ham qoladi, keyingi safar qayta uriniladi.
//   Alohida cron KERAK EMAS: auth xizmati ichida har soatda ishlaydi. Chegara — «oxirgi o'tgan 1-iyul 00:00» (Toshkent), shuning uchun
//   server 30-iyunda o'chiq bo'lsa ham, yoqilgan zahoti eski yil o'chadi; yangi yil xabarlariga tegilmaydi.
//   Shu yo'l bilan yana: yuklanib yuborilmay qolgan fayl (24 soat) va yashirilgan xabar fayli (30 kun).
//   Qo'lda ko'rish (hech narsa o'chirmaydi):  node chat-cleanup.cjs --dry
// =====================================================================
'use strict';
const BUCKET = 'chat', BATCH = 100, MAX_ROUNDS = 1000;

function makeChatCleanup({ sb, log = console.log, warn = console.error }) {
  let busy = false;
  const rpc = async (fn, p) => {
    const { data, error } = await sb.rpc(fn, p || {});
    if (error) { const e = new Error(fn + ': ' + (error.message || error.code || 'xato')); e.code = error.code; throw e; }
    return data || {};
  };
  // Muddati kelganlar soni (o'chirmaydi).
  async function dry() {
    const r = await rpc('chat_purge_paths', { p_limit: 1000 });
    return { cutoff: r.cutoff, files: (r.paths || []).length };
  }
  // Bir martalik tozalash. { ok, files, messages, bytes, left, removed } yoki { ok:false, … }
  async function run() {
    if (busy) return { ok: true, skipped: true };
    busy = true;
    const sum = { ok: true, removed: 0, files: 0, messages: 0, bytes: 0, left: 0 };
    try {
      let prev = '';
      for (let i = 0; i < MAX_ROUNDS; i++) {
        const paths = ((await rpc('chat_purge_paths', { p_limit: BATCH })).paths || []).filter(p => typeof p === 'string' && p);
        if (!paths.length) break;
        const key = paths.join('\n');
        if (key === prev) { sum.ok = false; sum.error = 'fayllar o‘chmayapti: ' + paths.length + ' ta'; break; }   // Storage «ok» dedi, fayl esa joyida — cheksiz aylanmaymiz
        prev = key;
        const { error } = await sb.storage.from(BUCKET).remove(paths);
        if (error) { sum.ok = false; sum.error = 'storage: ' + (error.message || 'xato'); break; }
        sum.removed += paths.length;
      }
      // Fayllarning bir qismi o'chmagan bo'lsa ham chaqiriladi: baza faqat fayli yo'qlarining qatorini o'chiradi.
      const c = await rpc('chat_purge_commit');
      sum.files = Number(c.files || 0); sum.messages = Number(c.messages || 0); sum.bytes = Number(c.bytes || 0); sum.left = Number(c.left || 0);
    } catch (e) { sum.ok = false; sum.error = e.message; sum.code = e.code; }
    finally { busy = false; }
    // Jurnalda faqat sonlar (xabar matni, fayl nomi va yo'li yozilmaydi).
    if (!sum.ok) warn('chat tozalash: XATO — ' + sum.error + (sum.left ? ' (qoldi: ' + sum.left + ' xabar)' : ''));
    else if (sum.files || sum.messages) log('chat tozalash: ' + sum.messages + ' xabar, ' + sum.files + ' fayl (' + (sum.bytes / 1048576).toFixed(1) + ' MB) o‘chirildi');
    return sum;
  }
  // Xizmat ichida: ishga tushgach 1 daqiqada, keyin har soatda.
  function start({ firstMs = 60e3, everyMs = 3600e3 } = {}) {
    const a = setTimeout(run, firstMs), b = setInterval(run, everyMs);
    if (a.unref) a.unref(); if (b.unref) b.unref();
    return () => { clearTimeout(a); clearInterval(b); };
  }
  return { run, dry, start };
}
module.exports = { makeChatCleanup };

if (require.main === module) {
  if (!process.argv.includes('--dry')) { console.error('Faqat ko‘rish: node chat-cleanup.cjs --dry (tozalashni auth xizmati o‘zi bajaradi).'); process.exit(2); }
  const fs = require('fs'), path = require('path');
  const CFG = JSON.parse(fs.readFileSync(path.join(__dirname, process.env.IQROR_CONFIG || 'config.json'), 'utf8'));
  const { db } = require('../server/backend.js')({ ...CFG, __dir: __dirname });
  makeChatCleanup({ sb: db._sb }).dry()
    .then(r => { console.log(`chat: chegara ${r.cutoff} dan oldingi va muddati kelgan fayllar: ${r.files} ta (hech narsa o‘chirilmadi)`); process.exit(0); })
    .catch(e => { console.error('XATO: ' + e.message); process.exit(1); });
}
