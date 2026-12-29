// Hikvision yuz terminali (/hik/<maxfiy>) — xodim skanlarini yozish sinovi (audit 2026-12-15, A2-F6), Supabase backend (soxta, stateful —
//   _fake-sb.cjs) ustida. @supabase paketi Module._load bilan soxta mijozga almashtiriladi -> real paket / VPS kerak emas.
//   H1 — ikki terminal, bir xil serialNo (XML'da qurilma MAC / IP): ikkala skan ham saqlanadi (avval «hik_dev_<serial>» to'qnashib, keyingisi
//        oldingi xodim skani ustiga yozilardi); H2 — o'sha hodisa qayta kelsa — idempotent (yangi yozuv yo'q);
//   H3 — qurilmasiz XML, bir xil serial, boshqa xodim: mavjud yozuv ustiga yozilmaydi — barqaror qo'shimchali id (qayta kelganda o'sha id);
//   H4 — bazaga yozish xatosi: ok:false, failed (HTTP 503 — terminal qayta yuboradi; avval ok:true / 200 qaytib skan jim yo'qolardi);
//        xato o'tgach qayta yuborilgani yoziladi; H5 — /hik/ yo'li ok:false da 503 qaytaradi (manba tekshiruvi);
//   H6 (audit 2026-12-17, R3-3 / R1b-1) — soxta mijoz timestamptz'ni PostgREST kabi (UTC, «+00:00») qaytaradi: o'sha hodisa 5 marta (UTC «Z»
//        bilan ham) — bitta yozuv, hammasi ok (avval vaqt satr sifatida solishtirilib, har safar takror yozuv va 4-chisidan doimiy 503).
//   Ishga tushirish:  node payments/hik.test.cjs        Ma'lumotlar to'qima (Sinov …).
const fs = require('fs'), path = require('path'), Module = require('module');

const { makeFake } = require('./_fake-sb.cjs');
const state = { staff_checkins: {}, staff_checkins_hold: {} };
// state.__failWrite = N -> keyingi N ta staff_checkins yozuvi (insert / upsert) xato qaytaradi (bazaga ulanish uzilishi)
const mkClient = () => { const f = makeFake(state); const from0 = f.from.bind(f);
  f.from = t => { const a = from0(t);
    if (t === 'staff_checkins_hold' && state.__noHold) { const e = { code: 'PGRST205', message: "Could not find the table 'public.staff_checkins_hold' in the schema cache" };
      return { insert: () => Promise.resolve({ error: e }), upsert: () => Promise.resolve({ error: e }), select: () => ({ eq: () => ({ maybeSingle: () => Promise.resolve({ data: null, error: e }) }) }) }; }
    if (t === 'staff_checkins') { const ins = a.insert.bind(a), ups = a.upsert.bind(a);
      const fail = () => (state.__failWrite--, Promise.resolve({ error: { message: 'fake: write failed' } }));
      a.insert = o => (state.__failWrite > 0 ? fail() : ins(o));
      a.upsert = o => (state.__failWrite > 0 ? fail() : ups(o)); }
    return a; };
  return f; };
const orig = Module._load;
Module._load = function (req) { if (req === '@supabase/supabase-js') return { createClient: mkClient }; return orig.apply(this, arguments); };

const CFGFILE = path.join(__dirname, '_hik-config.json');
fs.writeFileSync(CFGFILE, JSON.stringify({ backend: 'supabase', supabaseUrl: 'http://x', serviceRoleKey: 'k', hik: { secret: 'SINOVSIR' } }));
process.env.IQROR_CONFIG = '_hik-config.json';

const { handleHikEvent: handleHik, hikEvents } = require('./index.cjs');
// Hodisa vaqtlari 2026-12-14 — sinov qaysi kuni yurgizilsa ham bir xil natija uchun server soati beriladi (H7 oraliqni tekshiradi).
const T0 = Date.parse('2026-12-14T20:00:00+05:00');
const handleHikEvent = (raw, ctype, now) => handleHik(raw, ctype, now || T0);

let fails = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ FAIL ') + m); if (!c) fails++; };
const xml = o => `<?xml version="1.0" encoding="UTF-8"?><EventNotificationAlert>${o.ip ? `<ipAddress>${o.ip}</ipAddress>` : ''}${o.mac ? `<macAddress>${o.mac}</macAddress>` : ''}`
  + `<dateTime>${o.ts}</dateTime><eventType>AccessControllerEvent</eventType><AccessControllerEvent><employeeNoString>${o.pid}</employeeNoString>`
  + `<name>${o.name}</name><attendanceStatus>${o.st || 'checkIn'}</attendanceStatus><serialNo>${o.serial}</serialNo></AccessControllerEvent></EventNotificationAlert>`;
const rows = () => Object.values(state.staff_checkins);
const byPid = pid => rows().filter(r => r.personId === pid);

(async () => {
  // H1: ikki terminal (MAC turlicha), ikkalasining serialNo'si 41 — ikki xodim
  const A = xml({ mac: 'aa:bb:cc:00:00:01', ip: '192.0.2.11', ts: '2026-12-14T08:01:00+05:00', pid: 'C101', name: 'Sinov Bir', serial: 41 });
  const B = xml({ mac: 'aa:bb:cc:00:00:02', ip: '192.0.2.12', ts: '2026-12-14T08:03:00+05:00', pid: 'C102', name: 'Sinov Ikki', serial: 41 });
  ok(hikEvents(A)[0].device === 'aa:bb:cc:00:00:01', 'XML hodisada qurilma (macAddress) o‘qiladi');
  const r1 = await handleHikEvent(A), r2 = await handleHikEvent(B);
  ok(r1.ok && r2.ok && r1.written === 1 && r2.written === 1, 'ikkala hodisa yozildi (ok, written 1/1)');
  ok(rows().length === 2 && byPid('C101').length === 1 && byPid('C102').length === 1,
    `ikki terminalning bir xil serialNo'li skanlari — alohida yozuv (avval ikkinchisi birinchisi ustiga yozilardi): ${rows().map(r => r.id + '=' + r.personId).join(', ')}`);
  ok(r1.ids[0] !== r2.ids[0] && /aa:bb:cc:00:00:01/.test(r1.ids[0]), 'id qurilma bilan nomlangan: ' + r1.ids.concat(r2.ids).join(' / '));
  ok(byPid('C101')[0].ts === '2026-12-14T08:01:00+05:00' && byPid('C101')[0].status === 'in', 'birinchi xodim skani o‘zgarmagan');

  // H2: terminal o'sha hodisani qayta yuboradi — yangi yozuv yo'q
  const r3 = await handleHikEvent(A);
  ok(r3.ok && r3.written === 0 && r3.dups === 1 && rows().length === 2 && r3.ids[0] === r1.ids[0], 'qayta yuborilgan hodisa — idempotent (dups 1, yozuvlar 2)');

  // H3: qurilma maydonisiz XML (eski proshivka), serial 7 — ikki xodim: ikkinchisi birinchisi ustiga yozilmaydi
  const C = xml({ ts: '2026-12-14T08:10:00+05:00', pid: 'C103', name: 'Sinov Uch', serial: 7 });
  const D = xml({ ts: '2026-12-14T08:12:00+05:00', pid: 'C104', name: 'Sinov To‘rt', serial: 7 });
  const r4 = await handleHikEvent(C), r5 = await handleHikEvent(D);
  ok(r4.ok && r5.ok && byPid('C103').length === 1 && byPid('C104').length === 1 && byPid('C103')[0].ts === '2026-12-14T08:10:00+05:00',
    'qurilmasiz XML, bir xil serial — mavjud skan saqlanadi, yangisi alohida id bilan (avval ustiga yozilardi): ' + r4.ids.concat(r5.ids).join(' / '));
  const r6 = await handleHikEvent(D);
  ok(r6.ok && r6.dups === 1 && r6.ids[0] === r5.ids[0] && byPid('C104').length === 1, 'to‘qnashgan hodisa qayta kelsa — o‘sha (barqaror) id, yangi yozuv yo‘q');

  // H4: bazaga yozish xatosi — ok:false (503), skan yo'qolmaydi: qayta yuborilgani yoziladi
  const E = xml({ mac: 'aa:bb:cc:00:00:01', ts: '2026-12-14T17:05:00+05:00', pid: 'C101', name: 'Sinov Bir', st: 'checkOut', serial: 42 });
  state.__failWrite = 1;
  const r7 = await handleHikEvent(E);
  ok(r7.ok === false && r7.failed === 1 && r7.written === 0, 'yozish xatosi — ok:false, failed 1 (avval ok:true qaytib, terminal qayta yubormasdi)');
  const r8 = await handleHikEvent(E);
  ok(r8.ok && r8.written === 1 && byPid('C101').length === 2, 'qayta yuborilgan hodisa yozildi (chiqish skani saqlandi)');
  // shaxs ID'siz (eshik / notanish yuz) — o'tkaziladi, xato emas
  const r9 = await handleHikEvent(xml({ ts: '2026-12-14T09:00:00+05:00', pid: '', name: '', serial: 99 }));
  ok(r9.ok && r9.skipped === 1 && r9.failed === 0, 'shaxs ID’siz hodisa — o‘tkaziladi (ok)');

  // H6 (audit 2026-12-17, R3-3 / R1b-1): staff_checkins.ts — timestamptz: PostgREST uni UTC'da qaytaradi («…03:20:00+00:00»), yozilgani
  //   «…08:20:00+05:00». Soxta mijoz ham shunday qaytaradi (_fake-sb.cjs TSTZ). O'sha hodisa 5 marta (UTC «Z» bilan ham) — bitta yozuv, hammasi
  //   ok (avval har qayta yuborish yangi alt id bilan takror skan, 4-chisidan doimiy 503).
  const F = xml({ mac: 'aa:bb:cc:00:00:01', ts: '2026-12-14T08:20:00+05:00', pid: 'C105', name: 'Sinov Besh', serial: 43 });
  const FZ = xml({ mac: 'aa:bb:cc:00:00:01', ts: '2026-12-14T03:20:00Z', pid: 'C105', name: 'Sinov Besh', serial: 43 });
  const rf = [];
  for (const body of [F, F, FZ, F, F]) rf.push(await handleHikEvent(body));
  const rd = await makeFake(state).from('staff_checkins').select('*').eq('id', rf[0].ids[0]).maybeSingle();
  ok(rd.data && rd.data.ts === '2026-12-14T03:20:00+00:00', 'soxta mijoz timestamptz’ni PostgREST kabi (UTC, +00:00) qaytaradi: ' + (rd.data && rd.data.ts));
  ok(rf.every(r => r.ok) && rf[0].written === 1 && rf.slice(1).every(r => r.dups === 1 && r.written === 0 && r.ids[0] === rf[0].ids[0]) && byPid('C105').length === 1,
    'o‘sha hodisa 5 marta (bittasi UTC «Z») — bitta yozuv, hammasi ok / dup (avval takror yozuv va 4-chisidan 503): '
    + rf.map(r => (r.ok ? 'ok' : '503') + ':' + r.written + '/' + r.dups).join(' ') + ' | yozuvlar ' + byPid('C105').length);
  // vaqti boshqa (1 daqiqa farq) hodisa o'sha serial bilan — dup emas, alohida yozuv (mazmun boshqa)
  const r10 = await handleHikEvent(xml({ mac: 'aa:bb:cc:00:00:01', ts: '2026-12-14T08:21:00+05:00', pid: 'C105', name: 'Sinov Besh', serial: 43 }));
  ok(r10.ok && r10.written === 1 && r10.ids[0] !== rf[0].ids[0] && byPid('C105').length === 2, 'boshqa vaqtli hodisa (o‘sha serial) — alohida yozuv: ' + r10.ids[0]);

  // H5: HTTP yo'li — ok:false bo'lsa 5xx (terminal qayta yuboradi)
  const src = fs.readFileSync(path.join(__dirname, 'index.cjs'), 'utf8');
  const i = src.indexOf("req.url.startsWith('/hik/')"), route = i >= 0 ? src.slice(i, src.indexOf('else {', i)) : '';
  ok(/const hr = await handleHikEvent\(raw, req\.headers\['content-type'\]\);/.test(route) && /if\(!hr\.ok\)\{ res\.writeHead\(503/.test(route), '/hik/ yo‘li yozilmagan skan bo‘lsa 503 qaytaradi');

  // H7: terminal vaqti server soatidan ancha farq qilsa — davomatga emas, kutish ro'yxatiga (qayta kelsa ham bitta yozuv)
  const hold = () => Object.values(state.staff_checkins_hold), at = (ts, serial, pid) => xml({ mac: 'aa:bb:cc:00:00:01', ts, pid: pid || 'C201', name: 'Sinov', serial });
  const n0 = rows().length, dt = async (ts, s) => { const r = await handleHikEvent(at(ts, s)); return `${r.ok ? 'ok' : '503'}:${r.written}/${r.held}/${r.dups}`; };
  const h7 = [await dt('2025-01-02T08:00:00+05:00', 701), await dt('1970-01-01T00:00:00Z', 702), await dt('2027-06-01T08:00:00+05:00', 703), await dt('2025-01-02T08:00:00+05:00', 701)];
  ok(h7.join(' ') === 'ok:0/1/0 ok:0/1/0 ok:0/1/0 ok:0/0/1' && rows().length === n0 && hold().length === 3, 'eski yil, 1970 va kelajak — kutish ro‘yxatida, davomatga yozilmaydi: ' + h7.join(' '));
  ok(hold().map(x => x.reason).sort().join() === 'future,old,old' && hold().every(x => x.personId === 'C201' && x.day && x.decision == null), 'sababi va kuni yozilgan');
  const h7b = [await dt('2026-12-08T08:00:00+05:00', 704), await dt('2026-12-14T22:00:00+05:00', 705)];
  ok(h7b.join(' ') === 'ok:1/0/0 ok:1/0/0', '6 kun kechikkan (internetsiz turgan terminal) va soati 2 soat oldindagi — avvalgidek yoziladi: ' + h7b.join(' '));

  // H8: multipart — rasm JSON'dan oldin kelsa ham hodisa o'qiladi; o'qib bo'lmasa — jurnalda mazmunsiz qator
  const json = JSON.stringify({ dateTime: '2026-12-14T09:00:00+05:00', macAddress: 'aa:bb:cc:00:00:01', AccessControllerEvent: { employeeNoString: 'C202', name: 'Sinov', attendanceStatus: 'checkIn', serialNo: 801 } });
  const part = (h, b) => `--chegara42\r\n${h}\r\n\r\n${b}\r\n`, img = 'JFIF " { \\ {{ rasm " baytlari }';
  const mp = part('Content-Disposition: form-data; name="Picture"; filename="a.jpg"\r\nContent-Type: image/jpeg', img) + part('Content-Disposition: form-data; name="event_log"\r\nContent-Type: application/json', json) + '--chegara42--\r\n';
  const r80 = await handleHikEvent(mp, 'multipart/form-data; boundary=chegara42'), r81 = await handleHikEvent(mp.replace(/801/, '802'));   // 2-si: sarlavhasiz
  ok(r80.written === 1 && r81.written === 1 && byPid('C202').length === 2, 'rasm birinchi kelgan hodisa yozildi (chegara sarlavhadan ham, tanadan ham): ' + JSON.stringify([r80.written, r81.written]));
  const r82 = await handleHikEvent(part('Content-Type: application/json', json.replace('801', '803')) + part('Content-Type: image/jpeg', img) + '--chegara42--', 'multipart/form-data; boundary="chegara42"');
  ok(r82.written === 1, 'odatdagi tartib (JSON birinchi) — avvalgidek');
  const errs = [], ce = console.error; console.error = (...a) => errs.push(a.join(' '));
  const r83 = await handleHikEvent('zz maxfiy matn zz', 'text/plain'); console.error = ce;
  ok(r83.ok && r83.written === 0 && errs.some(e => /hodisa o‘qilmadi/.test(e)) && !/maxfiy/.test(errs.join()), 'o‘qib bo‘lmagan tana — jurnalda qator bor, mazmuni yo‘q');

  // H9: taqvimda yo'q sana — server vaqti va belgi bilan yoziladi (avval baza rad etib, terminal to'xtovsiz qayta yuborardi)
  const bad = at('2026-02-31T08:00:00+05:00', 901, 'C203'), r90 = await handleHikEvent(bad), r91 = await handleHikEvent(bad, '', T0 + 6e4);
  const c3 = byPid('C203');
  ok(r90.ok && r90.written === 1 && r91.dups === 1 && c3.length === 1 && c3[0].ts === '2026-12-14T20:00:00+05:00' && c3[0].raw.vaqtXato === '2026-02-31T08:00:00+05:00', 'yaroqsiz sana — server vaqti, belgi; qayta kelsa takror yo‘q: ' + JSON.stringify(c3.map(x => [x.ts, x.raw.vaqtXato])));
  // H10: kutish ro'yxati jadvali hali yo'q (server bazadan oldin yangilangan) — skan yo'qolmaydi, avvalgidek yoziladi
  state.__noHold = true;
  const r100 = await handleHikEvent(at('2025-01-03T08:00:00+05:00', 1001, 'C204')); state.__noHold = false;
  ok(r100.ok && r100.written === 1 && byPid('C204').length === 1, 'jadval yo‘q — avvalgidek yoziladi');

  fs.unlinkSync(CFGFILE);
  console.log('\n' + (fails ? ('❌ ' + fails + ' FAILED') : '✅ ALL PASS — terminal skanlari yo‘qolmaydi va bir-birining ustiga yozilmaydi'));
  process.exit(fails ? 1 : 0);
})().catch(e => { try { fs.unlinkSync(CFGFILE); } catch (_) {} console.error('ERR', e.stack || e.message); process.exit(2); });
