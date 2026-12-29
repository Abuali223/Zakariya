/**
 * server/lifecycle.cjs — xizmat (auth, AI) jarayonining umri: ushlanmagan xato va tartibli to'xtash.
 *   * ushlanmagan rad (unhandledRejection) — jurnalga yoziladi, xizmat ISHLAYVERADI: avval Node jarayonni yiqitardi, systemd qayta
 *     ko'targanda xotiradagi so'rov chegaralari nolga qaytardi;
 *   * ushlanmagan istisno (uncaughtException) — holat noma'lum: jurnalga yozib, chiqiladi (systemd qayta ko'taradi);
 *   * SIGTERM / SIGINT (o'rnatish, qayta ishga tushirish) — yangi so'rov olinmaydi, boshlangan so'rovlar tugaydi, keyin chiqiladi;
 *     graceMs (standart 10 s) ichida tugamasa — baribir chiqiladi.
 */
'use strict';
const text = e => String((e && (e.stack || e.message)) || e).slice(0, 1500);

function attachLifecycle(server, name, opts) {
  const o = opts || {}, proc = o.process || process, log = o.log || console.error, graceMs = Number(o.graceMs || 10000);
  let stopping = false;
  proc.on('unhandledRejection', e => log(`⚠️ ${name}: ushlanmagan rad (xizmat ishlayapti):`, text(e)));
  proc.on('uncaughtException', e => { log(`❌ ${name}: ushlanmagan xato — xizmat qayta ishga tushadi:`, text(e)); proc.exit(1); });
  const stop = sig => {
    if (stopping) return; stopping = true;
    log(`${name}: ${sig} — boshlangan so‘rovlar tugagach to‘xtaydi`);
    server.close(() => proc.exit(0));
    if (server.closeIdleConnections) server.closeIdleConnections();   // bo'sh turgan (keep-alive) ulanishlar kutilmaydi
    const t = setTimeout(() => proc.exit(0), graceMs); if (t.unref) t.unref();
  };
  for (const sig of ['SIGTERM', 'SIGINT']) proc.on(sig, () => stop(sig));
}
module.exports = { attachLifecycle };
