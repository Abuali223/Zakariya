// backup-alert.cjs — zaxira ogohlantirishi: muammo kuniga bir marta, tunda yo'q, tuzalganda bir marta «joyida», faqat faol Direktor
//   («kunlik hisobot»ni o'chirgan Direktorga ham), sozlanmagan (null) — xabarsiz, yetkazilmasa — qayta urinish.
const { makeFake } = require('./_fake.cjs');
const { runAlert } = require('./backup-alert.cjs');
let pass = 0, fail = 0;
const ok = (n, c, x) => { if (c) pass++; else { fail++; console.log('  ✗ FAIL:', n, x != null ? '→ ' + JSON.stringify(x) : ''); } };
const at = (d, h) => Date.parse(`2026-11-0${d}T${String(h - 5).padStart(2, '0')}:20:00Z`);
function world(links) {
  const state = { sms_log: [], users: [{ id: 'D1', role: 'director', status: 'active' }, { id: 'D2', role: 'director', status: 'active' }, { id: 'T1', role: 'teacher', status: 'active' }, { id: 'DB', role: 'director', status: 'blocked' }],
    telegram_links: links || [{ id: 'L1', uid: 'D1', kind: 'staff', chatId: 1, prefs: {}, status: 'active' }, { id: 'L2', uid: 'D2', kind: 'staff', chatId: 2, prefs: { daily: false }, status: 'active' },
      { id: 'L3', uid: 'T1', kind: 'staff', chatId: 3, prefs: {}, status: 'active' }, { id: 'L4', uid: 'DB', kind: 'staff', chatId: 4, prefs: {}, status: 'active' }] };
  const W = { state, sent: [], logs: [], res: { ok: true, id: 1 }, checks: [] };
  W.run = (d, h, x) => runAlert(Object.assign({ sb: { from: makeFake(state).from, rpc: async () => ({ data: null, error: null }) }, tg: { sendMessage: async (c, t) => { W.sent.push([c, t]); return W.res; } },
    health: { runChecks: async () => W.checks }, now: () => at(d, h), log: (...a) => W.logs.push(a.join(' ')) }, x || {}));
  return W;
}
const B = (k, o, i) => ({ key: k, name: k, ok: o, info: i || '', at: '2026-11-01T22:50:00Z' });
(async () => {
  let W = world(); W.checks = [B('backup', true), B('offsite', false, 'olinmadi: internet yo‘q'), B('db', false, 'boshqa muammo')];
  await W.run(2, 5); ok('tunda (05:20) — yuborilmaydi', W.sent.length === 0);
  await W.run(2, 9);
  ok('ikki faol Direktorga (biri kunlik hisobotni o‘chirgan), o‘qituvchi va bloklanganga yo‘q', W.sent.map(s => s[0]).join() === '1,2', W.sent);
  ok('matn: sabab va oxirgi yaxshi nusxa vaqti (Toshkent)', /tashqaridagi nusxa: muammo/.test(W.sent[0][1]) && /internet/.test(W.sent[0][1]) && /02\.11\.2026 03:50/.test(W.sent[0][1]), W.sent[0]);
  ok('boshqa xizmat muammosi bu yerda yo‘q', !W.sent.some(s => /boshqa muammo/.test(s[1])));
  await W.run(2, 10); ok('shu kuni takror yo‘q', W.sent.length === 2);
  await W.run(3, 9); ok('ertasi kuni ham muammo — yana bir marta', W.sent.length === 4);
  W.checks = [B('backup', true), B('offsite', true)];
  await W.run(3, 11); ok('tuzaldi — «yana joyida»', W.sent.length === 6 && /yana joyida/.test(W.sent[5][1]), W.sent.slice(4));
  await W.run(3, 12); await W.run(4, 9); ok('«joyida» takrorlanmaydi', W.sent.length === 6);
  W = world(); W.checks = [B('backup', true), B('offsite', null, 'sozlanmagan')]; await W.run(2, 9); ok('hammasi joyida / sozlanmagan — xabarsiz', W.sent.length === 0);
  W = world([]); W.checks = [B('backup', false, 'x')]; const r = await W.run(2, 9); ok('ulangan Direktor yo‘q — log', r.reason === 'norecipients' && W.logs.some(l => /ulangan Direktor yo‘q/.test(l)));
  W = world(); W.checks = [B('backup', false, 'x')]; W.res = { ok: false, error: 'network: ENOTFOUND', timeout: false }; await W.run(2, 9); W.res = { ok: true }; await W.run(2, 10);
  ok('yetkazilmagan — keyingi soatda qayta', W.sent.length === 4 && W.state.sms_log.every(x => x.status === 'sent'), W.state.sms_log);
  W = world(); W.checks = [B('backup', false, 'x')]; const d = await W.run(2, 9, { dry: true }); ok('--dry — yubormaydi, yozmaydi', d.texts.length === 1 && !W.sent.length && !W.state.sms_log.length);
  console.log(`backup-alert: ${pass} o‘tdi, ${fail} yiqildi`); process.exit(fail ? 1 : 0);
})();
