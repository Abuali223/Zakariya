// docs/zaxira/qoriqchi.gs — Google Apps Script qo'riqchisi, soxta Drive bilan: ko'chirish, server o'chirsa / almashtirsa himoyalangan nusxa
//   qoladi va email ketadi, kechikish, saqlash muddati, nusxa kelmay qolsa hech narsa o'chirilmaydi.   node --test tests/zaxira-qoriqchi.test.mjs
import { test } from 'node:test'; import assert from 'node:assert/strict'; import fs from 'node:fs'; import vm from 'node:vm';
const SRC = fs.readFileSync(new URL('../docs/zaxira/qoriqchi.gs', import.meta.url), 'utf8');
const KUN = 864e5, T0 = Date.UTC(2027, 0, 10, 0, 0, 0);
const nom = (ms, tur = 'set') => `iqror-${tur}_${new Date(ms).toISOString().replace(/[-:]/g, '').replace('T', '_').slice(0, 15)}.tar.age`;
const iter = a => { let i = 0; return { hasNext: () => i < a.length, next: () => a[i++] }; };
function world(kirishBor = true) {
  const W = { now: T0, mail: [], props: {}, trig: 0, folders: {} };
  const file = (name, size, dir) => { const f = { name, size, dir, trashed: false, getName: () => f.name, getSize: () => f.size, setTrashed: v => { f.trashed = v; }, makeCopy: (n, d) => { const c = file(n, f.size, d.key); W.folders[d.key].push(c); return c; } }; return f; };
  const folder = key => { W.folders[key] ??= []; return { key, getId: () => key, getFiles: () => iter(W.folders[key].filter(f => !f.trashed)) }; };
  W.put = (ms, size = 1000, tur) => { folder('iqror-tashqi'); W.folders['iqror-tashqi'].push(file(nom(ms, tur), size, 'iqror-tashqi')); };
  W.live = k => (W.folders[k] || []).filter(f => !f.trashed).map(f => f.name);
  if (kirishBor) folder('iqror-tashqi');
  class D extends Date { constructor(...a) { super(...(a.length ? a : [W.now])); } static now() { return W.now; } }
  const ctx = vm.createContext({ Date: D, DriveApp: { createFolder: folder, getFolderById: folder, getFoldersByName: n => iter(W.folders[n] ? [folder(n)] : []) },
    PropertiesService: { getScriptProperties: () => ({ getProperty: k => W.props[k] ?? null, setProperty: (k, v) => { W.props[k] = v; } }) },
    ScriptApp: { getProjectTriggers: () => [], deleteTrigger() {}, newTrigger: () => ({ timeBased: () => ({ everyHours: () => ({ create: () => { W.trig++; } }) }) }) },
    MailApp: { sendEmail: (to, s, b) => W.mail.push([to, s, b]) }, Session: { getEffectiveUser: () => ({ getEmail: () => 'egasi@example.org' }) }, LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock() {} }) } });
  vm.runInContext(SRC, ctx); W.g = ctx; return W;
}
const H = 'iqror-himoyalangan-nusxalar', K = 'iqror-tashqi';
test('o\'rnatish: trigger, sinov emaili; yangi nusxa ko\'chiriladi, begona nomli fayl — yo\'q; takror ko\'chirilmaydi', () => {
  const W = world(); W.put(T0 - 3600e3); W.folders[K].push({ getName: () => 'boshqa.zip', getSize: () => 5 });
  W.g.ornatish(); assert.equal(W.trig, 1); assert.equal(W.mail.length, 1); assert.equal(W.mail[0][0], 'egasi@example.org');
  assert.deepEqual(W.live(H), [nom(T0 - 3600e3)]); W.g.tekshir(); assert.equal(W.live(H).length, 1);
});
test('hujum: server papkadagi hamma nusxani o\'chirsa yoki almashtirsa — himoyalangan nusxalar qoladi, email ketadi (kuniga bitta)', () => {
  const W = world(); W.g.ornatish(); W.mail.length = 0;
  for (let i = 5; i >= 1; i--) W.put(T0 - i * KUN / 2); W.g.tekshir(); assert.equal(W.live(H).length, 5); assert.equal(W.mail.length, 0);
  W.folders[K][0].size = 7; W.g.tekshir(); assert.match(W.mail[0][1], /o‘zgartirilgan/); assert.equal(W.folders[H][0].size, 1000);
  W.folders[K].length = 0; W.g.tekshir(); W.g.tekshir(); assert.equal(W.mail.length, 2); assert.match(W.mail[1][1], /o‘chirilgan/); assert.equal(W.live(H).length, 5);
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
test('saqlash: 400 kun, kuniga 3 nusxa — 14 kun hammasi, 90 kun kunlik, 12 oy oylik; katta fayllar to\'plami tayanadigan nusxa bor ekan qoladi', () => {
  const W = world(); W.g.ornatish();
  for (let d = 0; d < 400; d++) { W.now = T0 + d * KUN + 14 * 3600e3; if (d % 7 === 0) W.put(T0 + d * KUN - 60e3, 9000, 'files'); for (const h of [0, 8, 13]) W.put(T0 + d * KUN + h * 3600e3); W.g.tekshir(); }
  const s = W.live(H).filter(x => /set/.test(x)), f = W.live(H).filter(x => /files/.test(x));
  assert.ok(s.length >= 14 * 3 + 76 + 9 && s.length <= 14 * 3 + 76 + 16, 'nusxalar: ' + s.length);
  for (const x of s) assert.ok(f.some(y => y.slice(12) <= x.slice(10)), x + ' uchun fayllar to\'plami yo\'q');
  assert.ok(f.length < 30, String(f.length)); assert.ok(W.live(K).filter(x => /set/.test(x)).length <= 15 * 3);
  assert.equal(W.mail.filter(m => !/ishga tushdi/.test(m[1])).length, 0, JSON.stringify(W.mail[1]));
});
