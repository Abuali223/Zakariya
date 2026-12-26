// docs/zaxira/qoriqchi.gs — Google Apps Script qo'riqchisi, soxta Drive bilan: ko'chirish va «.saqlandi» belgisi, server o'chirsa / almashtirsa
//   himoyalangan nusxa qoladi, kechikish, joy kamayishi, saqlash muddati va JAMI JOY hisobi (savat bilan).   node --test tests/zaxira-qoriqchi.test.mjs
import { test } from 'node:test'; import assert from 'node:assert/strict'; import fs from 'node:fs'; import vm from 'node:vm';
const SRC = fs.readFileSync(new URL('../docs/zaxira/qoriqchi.gs', import.meta.url), 'utf8');
const KUN = 864e5, T0 = Date.UTC(2027, 0, 10, 0, 0, 0);
const st = ms => new Date(ms).toISOString().replace(/[-:]/g, '').replace('T', '_').slice(0, 15);
// tur: 'set' | 'kod' | 'fayl:<avlod ms>:<NN>'
const nom = (ms, tur = 'set') => { const [t, g, n] = tur.split(':'); return t === 'fayl' ? `iqror-fayl_${st(+g)}_${st(ms)}_${n || '01'}.tar.age` : `iqror-${t}_${st(ms)}.tar.age`; };
const iter = a => { let i = 0; return { hasNext: () => i < a.length, next: () => a[i++] }; };
function world(kirishBor = true, src = SRC) {
  const W = { joy: null, tola: false, now: T0, mail: [], props: {}, trig: 0, folders: {} };
  const file = (name, size, dir) => { const f = { name, size, dir, trashed: false, getName: () => f.name, getSize: () => f.size, setTrashed: v => { f.trashed = v; f.at = W.now; }, setName: v => { f.name = v; }, makeCopy: (n, d) => { if (W.tola) throw new Error('quota'); const c = file(n, f.size, d.key); W.folders[d.key].push(c); return c; } }; return f; };
  const folder = key => { W.folders[key] ??= []; return { key, getId: () => key, getFiles: () => iter(W.folders[key].filter(f => !f.trashed)) }; };
  W.put = (ms, size = 1000, tur) => { folder('iqror-tashqi'); W.folders['iqror-tashqi'].push(file(nom(ms, tur), size, 'iqror-tashqi')); };
  W.live = k => (W.folders[k] || []).filter(f => !f.trashed).map(f => f.name);
  if (kirishBor) folder('iqror-tashqi');
  class D extends Date { constructor(...a) { super(...(a.length ? a : [W.now])); } static now() { return W.now; } }
  const ctx = vm.createContext({ Date: D, Drive: { About: { get: () => { if (W.joy === null) throw new Error('xizmat yo\'q'); return { storageQuota: { limit: String(15 * 2 ** 30), usage: String(15 * 2 ** 30 - W.joy * 2 ** 20) } }; } } }, DriveApp: { createFolder: folder, getFolderById: folder, getFoldersByName: n => iter(W.folders[n] ? [folder(n)] : []) },
    PropertiesService: { getScriptProperties: () => ({ getProperty: k => W.props[k] ?? null, setProperty: (k, v) => { W.props[k] = v; } }) },
    ScriptApp: { getProjectTriggers: () => [], deleteTrigger() {}, newTrigger: () => ({ timeBased: () => ({ everyHours: () => ({ create: () => { W.trig++; } }) }) }) },
    MailApp: { sendEmail: (to, s, b) => W.mail.push([to, s, b]) }, Session: { getEffectiveUser: () => ({ getEmail: () => 'egasi@example.org' }) }, LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock() {} }) } });
  vm.runInContext(src, ctx); W.g = ctx; return W;
}
const H = 'iqror-himoyalangan-nusxalar', K = 'iqror-tashqi';
test('o\'rnatish: trigger, sinov emaili; yangi nusxa ko\'chiriladi, begona nomli fayl — yo\'q; takror ko\'chirilmaydi', () => {
  const W = world(); W.put(T0 - 3600e3); W.folders[K].push({ getName: () => 'boshqa.zip', getSize: () => 5 });
  W.g.ornatish(); assert.equal(W.trig, 1); assert.equal(W.mail.length, 1); assert.equal(W.mail[0][0], 'egasi@example.org');
  assert.deepEqual(W.live(H), [nom(T0 - 3600e3)]); W.g.tekshir(); assert.equal(W.live(H).length, 1); assert.equal(W.folders[K][0].name, nom(T0 - 3600e3) + '.saqlandi');
});
test('ogohlantirish ikkinchi pochtaga ham boradi (XABAR); ochiq koddagi faylda manzil yo\'q', () => {
  assert.match(SRC, /XABAR: '',/); assert.doesNotMatch(SRC, /@(gmail|mail|yandex)/);
  const W = world(true, SRC.replace("XABAR: ''", "XABAR: ' direktor@example.org '")); W.g.ornatish(); assert.equal(W.mail[0][0], 'egasi@example.org,direktor@example.org');
  const Y = world(true, SRC.replace("XABAR: ''", "XABAR: 'Egasi@example.org'")); Y.g.ornatish(); assert.equal(Y.mail[0][0], 'egasi@example.org');
});
test('hujum: server hamma nusxani o\'chirsa yoki almashtirsa — himoyalangan nusxalar qoladi, email (kuniga bitta)', () => {
  const W = world(); W.g.ornatish(); W.mail.length = 0;
  for (let i = 5; i >= 1; i--) W.put(T0 - i * KUN / 2); W.g.tekshir(); assert.equal(W.live(H).length, 5); assert.equal(W.mail.length, 0);
  W.folders[K][0].name = nom(T0 - 5 * KUN / 2); W.folders[K][0].size = 7; W.g.tekshir(); W.g.tekshir(); assert.equal(W.mail.length, 1); assert.match(W.mail[0][1], /o‘zgartirilgan/); assert.equal(W.folders[H][0].size, 1000);
  W.folders[K].length = 0; W.g.tekshir(); assert.equal(W.live(H).length, 5); assert.equal(W.mail.length, 1);
});
test('joy: kamaysa email (kuniga bitta); ko\'chirib bo\'lmasa — belgi QO\'YILMAYDI, email, joy ochilgach o\'zi ko\'chiradi', () => {
  const W = world(); W.g.ornatish(); W.mail.length = 0; W.joy = 5000; W.g.tekshir(); assert.equal(W.mail.length, 0); W.joy = 1200; W.g.tekshir(); W.g.tekshir(); assert.equal(W.mail.length, 1); assert.match(W.mail[0][1], /kam joy qoldi: 1200 MB/);
  W.now += KUN; W.tola = true; W.put(W.now - 3600e3); W.g.tekshir(); assert.ok(W.mail.some(m => /ko‘chmadi/.test(m[1]))); assert.equal(W.folders[K][0].name, nom(W.now - 3600e3)); assert.equal(W.live(H).length, 0);
  W.tola = false; W.g.tekshir(); assert.equal(W.live(H).length, 1); assert.match(W.folders[K][0].name, /saqlandi$/);
});
test('orqa va kelajak sanali fayl ko\'chirilmaydi (yaxshi nusxaning o\'rnini egallay olmaydi), email', () => {
  const W = world(); W.g.ornatish(); W.mail.length = 0; W.put(T0 - 5 * KUN); W.put(T0 - 3600e3); W.g.tekshir(); W.put(T0 - 5 * KUN + 7200e3, 3); W.put(T0 + 9 * KUN, 3); W.g.tekshir();
  assert.equal(W.live(H).length, 2); assert.equal(W.mail.filter(m => /Shubhali/.test(m[1])).length, 2);
});
test('keskin kichraygan nusxa: ko\'chiriladi, lekin email; eskisi qoladi', () => {
  const W = world(); W.g.ornatish(); W.mail.length = 0; W.put(T0 - 9e6, 1000); W.g.tekshir(); W.put(T0 - 1e6, 300); W.g.tekshir();
  assert.equal(W.live(H).length, 2); assert.match(W.mail[0][1], /kichraydi/);
});
test('nusxa kelmay qolsa: 26 soatdan keyin email, eski nusxalar MUDDATI o\'tsa ham o\'chirilmaydi; umuman kelmasa ham email', () => {
  const W = world(); W.g.ornatish(); W.mail.length = 0; for (let i = 0; i < 40; i++) W.put(T0 - (40 - i) * KUN / 3); W.g.tekshir(); const n = W.live(H).length; assert.equal(n, 40);
  W.now = T0 + 200 * KUN; W.g.tekshir(); assert.equal(W.live(H).length, n); assert.match(W.mail.at(-1)[1], /kelmayapti/);
  const Z = world(false); Z.g.ornatish(); Z.mail.length = 0; Z.now += 20 * 3600e3; Z.g.tekshir(); assert.equal(Z.mail.length, 0); Z.now += 10 * 3600e3; Z.g.tekshir(); assert.match(Z.mail[0][1], /kelmayapti/);
});
// Server va qo'riqchi birga: kuniga 3 to'plam; server belgilangan o'z faylini butunlay o'chiradi; savat 30 kun joy egallaydi. Hajmlar MB.
function yil(kunlar, { set, kod = 5.4, reliz = 3, fayl = () => 0, avlod = [] }) {
  const W = world(); W.g.ornatish(); let max = 0, gen = T0, jami = 0; const bor = [];
  const hisob = () => { let s = 0; for (const k of [H, K]) for (const f of W.folders[k] || []) if (!f.trashed || W.now - f.at < 30 * KUN) s += f.size; max = Math.max(max, s); return s; };
  for (let d = 0; d < kunlar; d++) for (const h of [0, 8, 13]) {
    const t = T0 + d * KUN + h * 3600e3; W.now = t + 1800e3;
    if (h === 0) { if (d % reliz === 0) W.put(t, kod, 'kod'); if (avlod.includes(d)) { gen = t; W.put(t, jami, `fayl:${gen}:01`); } else { const x = d === 0 ? 3.2 : fayl(d); if (x) { W.put(t, x, `fayl:${gen}:01`); jami += x; } } }
    W.put(t, set(d)); W.g.tekshir(); hisob(); W.folders[K] = (W.folders[K] || []).filter(f => !f.name.endsWith('.saqlandi')); for (const k of [H]) W.folders[k] = W.folders[k].filter(f => !f.trashed || W.now - f.at < 30 * KUN);
  }
  bor.push(...W.live(H)); return { W, max, oxir: hisob(), bor };
}
test('saqlash: 400 kun, kuniga 3 nusxa — 14 kun hammasi, 90 kun kunlik, 12 oy oylik; kod oxirgi 10; server papkasi bo\'sh; bugungi hajmda jami ≤ 1,5 GB (savat bilan)', () => {
  const { W, max, bor } = yil(400, { set: () => 5.5, fayl: () => 0.1 }); const s = bor.filter(x => /set/.test(x));
  assert.ok(s.length >= 14 * 3 + 76 + 9 && s.length <= 14 * 3 + 76 + 16, 'nusxalar: ' + s.length); assert.equal(bor.filter(x => /kod/.test(x)).length, 10); assert.equal(bor.filter(x => /fayl/.test(x)).length, 400); assert.equal(W.live(K).length, 0);
  assert.ok(max <= 1536, 'jami MB: ' + Math.round(max)); assert.equal(W.mail.filter(m => !/ishga tushdi/.test(m[1])).length, 0, JSON.stringify(W.mail[1]));
});
test('yangi avlod: eskisi 60 kun qoladi, keyin savatga; oxirgi avlod hech qachon o\'chirilmaydi', () => {
  const o = { set: () => 5.5, fayl: () => 1, avlod: [100] }; let r = yil(155, o); assert.equal(new Set(r.bor.filter(x => /fayl/.test(x)).map(x => x.slice(11, 26))).size, 2);
  r = yil(165, o); assert.deepEqual([...new Set(r.bor.filter(x => /fayl/.test(x)).map(x => x.slice(11, 26)))], [st(T0 + 100 * KUN)]); assert.equal(r.bor.filter(x => /fayl/.test(x)).length, 65);
});
// JOY=1 node --test … — README'dagi jadval uchun raqamlar
if (process.env.JOY) test('joy jadvali', () => {
  const show = (n, o, k = 400) => { const r = yil(k, o); console.log(n, 'eng ko\'p', (r.max / 1024).toFixed(2), 'GB, oxirida', (r.oxir / 1024).toFixed(2)); };
  show('bugun', { set: () => 5.5 }); show('1 yil, baza +0,7 MB/oy', { set: d => 5.5 + d * 0.7 / 30 }); show('baza 15 MB', { set: () => 15 }); show('baza 30 MB', { set: () => 30 }); show('baza +0,7, fayl +5 MB/kun', { set: d => 5.5 + d * 0.7 / 30, fayl: () => 5 });
});
