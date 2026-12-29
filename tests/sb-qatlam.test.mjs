// sb-qatlam.test.mjs — sahifalar bazaga boradigan qatlam (sb/firebase-firestore.js, sb/firebase-storage.js, sb/auth-api.js login/JWT) soxta mijoz bilan:
//   filtr, tartib, chegara va sahifalash; setDoc/addDoc/createDoc/updateDoc farqi; batch tartibi; xato kodi yo'qolmasligi; onSnapshot obunasi.
//   Tarmoqsiz, ma'lumotlar to'qima.  Ishga tushirish: node --test tests/sb-qatlam.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { register } from 'node:module';
import fs from 'node:fs';
register('data:text/javascript,' + encodeURIComponent(`export async function resolve(spec, ctx, next) {
  if (spec.includes('/vendor/supabase-js/')) return { url: 'data:text/javascript,' + encodeURIComponent('export function createClient(){ return {}; }'), shortCircuit: true };
  if (spec.endsWith('/sb-config.js')) return { url: 'data:text/javascript,' + encodeURIComponent('export const SUPABASE_URL="https://baza.example/x"; export const SUPABASE_ANON_KEY="k"; export const STORAGE_BUCKET="ommaviy";'), shortCircuit: true };
  return next(spec, ctx);
}`));
const U = p => new URL('../' + p, import.meta.url);
const { _setClient } = await import(U('sb/_core.js').href);
const F = await import(U('sb/firebase-firestore.js').href);

// Soxta PostgREST: jadval -> qatorlar; server bitta javobda ko'pi bilan MAX qator beradi (haqiqiysi ham shunday).
const MAX = 1000;
function mijoz(tables, opt = {}) {
  const log = [], chans = [];
  const cmp = { eq: (a, b) => String(a) === String(b), neq: (a, b) => a !== b, gt: (a, b) => a > b, gte: (a, b) => a >= b, lt: (a, b) => a < b, lte: (a, b) => a <= b,
    is: (a, b) => b === null ? a == null : a === b, ilike: (a, b) => new RegExp('^' + b.replace(/\*/g, '.*') + '$', 'i').test(a) };
  const from = t => {
    const s = { t, op: 'select', f: [], ord: [], body: null, lim: null, rng: null, ret: false, one: false };
    const q = {
      select() { if (s.op === 'select') s.sel = true; else s.ret = true; return q; },
      insert(b) { s.op = 'insert'; s.body = b; return q; }, upsert(b, o) { s.op = 'upsert'; s.body = b; s.conflict = o && o.onConflict; return q; },
      update(b) { s.op = 'update'; s.body = b; return q; }, delete() { s.op = 'delete'; return q; },
      in(c, v) { s.f.push(['in', c, v]); return q; }, contains(c, v) { s.f.push(['cs', c, v]); return q; },
      order(c, o) { s.ord.push([c, !o || o.ascending !== false]); return q; }, limit(n) { s.lim = n; return q; }, range(a, b) { s.rng = [a, b]; return q; },
      maybeSingle() { s.one = true; return q; },
      then(ok, no) { return Promise.resolve(run()).then(ok, no); },
    };
    for (const k of Object.keys(cmp)) q[k] = (c, v) => { s.f.push([k, c, v]); return q; };
    const hit = r => s.f.every(([k, c, v]) => k === 'in' ? v.includes(r[c]) : k === 'cs' ? JSON.parse(v).every(x => (r[c] || []).includes(x)) : cmp[k](r[c], v));
    const run = () => {
      log.push(s);
      const err = opt.err && opt.err(s, log.length); if (err) return { data: null, error: err };
      const T = tables[t] || (tables[t] = []), b = s.body && JSON.parse(JSON.stringify(s.body));   // simdagidek JSON
      if (s.op === 'select') {
        let rows = T.filter(hit);
        if (s.ord.length) rows = [...rows].sort((x, y) => { for (const [c, asc] of s.ord) if (x[c] !== y[c]) return (x[c] < y[c] ? -1 : 1) * (asc ? 1 : -1); return 0; });
        if (s.rng) rows = rows.slice(s.rng[0], s.rng[1] + 1);
        rows = rows.slice(0, Math.min(s.lim ?? MAX, MAX));
        return s.one ? { data: rows[0] || null, error: null } : { data: rows, error: null };
      }
      if (s.op === 'insert') { if (T.some(r => r.id === b.id)) return { data: null, error: { code: '23505', message: 'takror kalit' } }; T.push(b); return { data: null, error: null }; }
      if (s.op === 'upsert') { const r = T.find(x => x.id === b.id); if (r) Object.assign(r, b); else T.push(b); return { data: null, error: null }; }
      const rows = T.filter(hit);
      if (s.op === 'update') rows.forEach(r => Object.assign(r, b)); else tables[t] = T.filter(r => !rows.includes(r));
      return { data: s.ret ? rows.map(r => ({ id: r.id })) : null, error: null };
    };
    return q;
  };
  const c = { log, chans, tables, from, async rpc(fn, p) { log.push({ rpc: fn, p }); return opt.rpc ? opt.rpc(fn, p) : { data: null, error: null }; },
    channel(name) { const ch = { name, on(ev, f, cb) { ch.f = f; ch.cb = cb; return ch; }, subscribe() { chans.push(ch); return ch; } }; return ch; }, removeChannel(ch) { chans.splice(chans.indexOf(ch), 1); } };
  _setClient(c); return c;
}
const db = F.getFirestore(), ids = s => s.docs.map(d => d.id);
const Q = (t, ...c) => F.getDocs(F.query(F.collection(db, t), ...c));

test('filtr, tartib va chegara', async () => {
  const c = mijoz({ s: [{ id: 'a', n: 3, k: 'x', t: ['p'] }, { id: 'b', n: 1, k: 'Xy', t: ['q'] }, { id: 'c', n: 2, k: 'z', t: ['p', 'q'] }] });
  for (const [op, v, want] of [['==', 1, 'b'], ['!=', 1, 'a,c'], ['>', 1, 'a,c'], ['>=', 2, 'a,c'], ['<', 3, 'b,c'], ['<=', 1, 'b'], ['in', [1, 3], 'a,b']])
    assert.equal(ids(await Q('s', F.where('n', op, v))).join(), want, 'n ' + op);
  assert.equal(ids(await Q('s', F.where('t', 'array-contains', 'q'))).join(), 'b,c');
  assert.equal(ids(await Q('s', F.where('k', 'ilike', 'x*'))).join(), 'a,b');
  assert.equal(ids(await Q('s', F.where('n', '>', 1), F.where('k', '==', 'z'))).join(), 'c', 'ikki filtr — VA');
  assert.equal(ids(await Q('s', F.orderBy('n', 'desc'))).join(), 'a,c,b');
  assert.equal(ids(await Q('s', F.orderBy('n'), F.limit(2))).join(), 'b,c');
  assert.equal(c.log.at(-1).lim, 2); assert.equal(c.log.at(-1).rng, null, 'chegarali so‘rov sahifalanmaydi');
  c.tables.s[1].n2 = 5; assert.equal(ids(await Q('s', F.where('n2', 'is', null))).join(), 'a,c'); assert.deepEqual(c.log.at(-1).f, [['is', 'n2', null]], 'bo‘sh qiymat — IS NULL (== emas)');
  const e = await Q('s', F.where('n', '==', 99)); assert.ok(e.empty && e.size === 0);
});

test('1000 dan ortiq qator: hammasi, takrorsiz; sahifa o‘rtasidagi xato yutilmaydi', async () => {
  const rows = Array.from({ length: 2300 }, (_, i) => ({ id: 'r' + String(i).padStart(5, '0'), k: 1 }));
  let c = mijoz({ s: rows });
  const got = ids(await F.getDocs(F.collection(db, 's')));
  assert.equal(got.length, 2300); assert.equal(new Set(got).size, 2300);
  // Tartib so'ralmagan — kalit bo'yicha davom etadi (oxirgi olingan id dan keyingisi): sahifalar orasida qator qo'shilsa / o'chsa ham butun
  assert.deepEqual(c.log.map(s => [s.rng, s.lim, s.f]), [[null, 1000, []], [null, 1000, [['gt', 'id', 'r00999']]], [null, 1000, [['gt', 'id', 'r01999']]]]);
  assert.ok(c.log.every(s => s.ord.at(-1)[0] === 'id'), 'oxirgi tartib kaliti — id');
  const o = structuredClone(rows); c = mijoz({ s: o }, { err: (s, n) => { if (n === 2) o.splice(0, 1); return null; } });   // birinchi sahifadan keyin bitta qator o'chdi
  const g2 = ids(await F.getDocs(F.collection(db, 's'))); assert.ok(g2.includes('r01000') && new Set(g2).size === 2300, 'o‘rtada o‘chgan qator boshqasini tushirib qoldirmaydi');
  // Tartib so'ralgan — oraliq (offset), oxirgi kalit baribir id
  c = mijoz({ s: rows }); assert.equal(ids(await Q('s', F.orderBy('k'))).length, 2300);
  assert.deepEqual(c.log.map(s => s.rng), [[0, 999], [1000, 1999], [2000, 2999]]); assert.ok(c.log.every(s => s.ord.at(-1)[0] === 'id'));
  c = mijoz({ s: rows }); assert.equal(ids(await Q('s', F.limit(1500))).length, 1500); assert.deepEqual(c.log.map(s => s.lim), [1000, 500]);
  mijoz({ s: rows }, { err: (s, n) => n === 2 ? { code: '57014', message: 'vaqt tugadi' } : null });
  await assert.rejects(F.getDocs(F.collection(db, 's')), e => e.code === '57014');
});

test('getDoc: bor / yo‘q / yaroqsiz kalit / xato', async () => {
  const c = mijoz({ s: [{ id: 'a', v: 1, at: '2026-12-01T10:00:00+00:00' }] });
  const d = await F.getDoc(F.doc(db, 's', 'a')); assert.ok(d.exists()); assert.equal(d.data().v, 1);
  assert.equal(d.data().at.toDate().getTime(), Date.UTC(2026, 11, 1, 10)); assert.equal(String(d.data().at), '2026-12-01T10:00:00+00:00');
  assert.equal((await F.getDoc(F.doc(F.collection(db, 's'), 'yo‘q'))).exists(), false);
  const n = c.log.length; for (const k of [undefined, null, '', ' ', 'undefined', 'null']) assert.equal((await F.getDoc(F.doc(db, 's', k))).exists(), false);
  assert.equal(c.log.length, n, 'yaroqsiz kalit bilan so‘rov yuborilmaydi');
  mijoz({}, { err: () => ({ code: '42501', message: 'ruxsat yo‘q' }) });
  await assert.rejects(F.getDoc(F.doc(db, 's', 'a')), e => e.code === '42501');
});

test('setDoc: faqat berilgan ustunlar, kalit — faqat ref’dan', async () => {
  const c = mijoz({ s: [{ id: 'a', x: 1, y: 2 }, { id: 'b', x: 9 }] });
  await F.setDoc(F.doc(db, 's', 'a'), { x: 5 }, { merge: true }); assert.deepEqual(c.tables.s[0], { id: 'a', x: 5, y: 2 });
  await F.setDoc(F.doc(db, 's', 'a'), { id: 'b', x: 6 }); assert.deepEqual(c.tables.s, [{ id: 'a', x: 6, y: 2 }, { id: 'b', x: 9 }]);
  await F.setDoc(F.doc(db, 's', 'yangi'), { x: 1 }); assert.equal(c.tables.s.length, 3); assert.equal(c.log.at(-1).conflict, 'id');
  const n = c.log.length; for (const k of [undefined, null, '', 'undefined']) await assert.rejects(F.setDoc(F.doc(db, 's', k), { x: 1 }), e => e.code === 'invalid-argument');
  assert.equal(c.log.length, n);
});

test('vaqt, bo‘shatish va o‘qilgan vaqtni qayta yozish', async () => {
  const c = mijoz({ s: [{ id: 'a', at: '2026-12-01T10:00:00.123456+00:00', z: 1 }] });
  const d = (await F.getDoc(F.doc(db, 's', 'a'))).data();
  await F.setDoc(F.doc(db, 's', 'a'), { ...d, up: F.serverTimestamp(), z: F.deleteField() });
  const r = c.tables.s[0]; assert.equal(r.at, '2026-12-01T10:00:00.123456+00:00'); assert.equal(r.z, null); assert.match(r.up, /^\d{4}-\d\d-\d\dT.*Z$/);
});

test('addDoc yangi kalit beradi; createDoc ustiga yozmaydi', async () => {
  const c = mijoz({ s: [{ id: 'a', x: 1 }] });
  const r1 = await F.addDoc(F.collection(db, 's'), { x: 2 }), r2 = await F.addDoc(F.collection(db, 's'), { x: 2 });
  assert.ok(r1.id && r1.id !== r2.id); assert.equal(c.tables.s.length, 3);
  await assert.rejects(F.createDoc(F.doc(db, 's', 'a'), { x: 7 }), e => e.code === '23505'); assert.equal(c.tables.s[0].x, 1);
});

test('updateDoc: qator yaratmaydi; mustExist — topilmasa xato', async () => {
  const c = mijoz({ s: [{ id: 'a', x: 1 }] }), yoq = F.doc(db, 's', 'yo‘q');
  await F.updateDoc(F.doc(db, 's', 'a'), { id: 'zz', x: 2, y: undefined }); assert.deepEqual(c.tables.s, [{ id: 'a', x: 2 }]);
  assert.deepEqual(Object.keys(c.log.at(-1).body), ['x']);
  await F.updateDoc(yoq, { x: 3 }); assert.equal(c.tables.s.length, 1);
  await assert.rejects(F.updateDoc(yoq, { x: 3 }, { mustExist: true }), e => e.code === 'not-found');
  await assert.rejects(F.updateDoc(yoq, {}, { mustExist: true }), e => e.code === 'not-found');
  await F.updateDoc(F.doc(db, 's', 'a'), {}, { mustExist: true });
  await F.deleteDoc(F.doc(db, 's', 'a')); assert.equal(c.tables.s.length, 0);
  await assert.rejects(F.deleteDoc(F.doc(db, 's', '')), e => e.code === 'invalid-argument');
});

test('batch: navbat bilan; yaroqsiz kalit commit’dan oldin; xatoda to‘xtaydi (atomik emas)', async () => {
  let c = mijoz({ s: [{ id: 'a', x: 1 }, { id: 'b' }] });
  await F.writeBatch(db).set(F.doc(db, 's', 'c'), { x: 3 }).update(F.doc(db, 's', 'a'), { x: 2 }).delete(F.doc(db, 's', 'b')).commit();
  assert.deepEqual(c.log.map(s => s.op), ['upsert', 'update', 'delete']); assert.deepEqual(c.tables.s, [{ id: 'a', x: 2 }, { x: 3, id: 'c' }]);
  const b = F.writeBatch(db).set(F.doc(db, 's', 'd'), {}); assert.throws(() => b.update(F.doc(db, 's', undefined), {}), e => e.code === 'invalid-argument');
  assert.equal(c.log.length, 3, 'commit’gacha hech narsa yozilmaydi');
  c = mijoz({ s: [] }, { err: (s, n) => n === 2 ? { code: '23514', message: 'cheklov' } : null });
  await assert.rejects(F.writeBatch(db).set(F.doc(db, 's', '1'), {}).set(F.doc(db, 's', '2'), {}).set(F.doc(db, 's', '3'), {}).commit(), e => e.code === '23514');
  // Hujjatlangan cheklov: birinchisi yozilib qoladi, uchinchisi yuborilmaydi — hammasi yoki hech narsa kerak bo'lsa, baza funksiyasi (rpc) ishlatiladi.
  assert.deepEqual(c.tables.s.map(r => r.id), ['1']); assert.equal(c.log.length, 2);
});

test('rpc: javob va xato (kod, hint, details) o‘zgarmay yetadi', async () => {
  const c = mijoz({}, { rpc: async fn => fn === 'ok' ? { data: { n: 1 }, error: null } : { data: null, error: { code: '42501', hint: 'fin:x', details: '3', message: 'yo‘q' } } });
  assert.deepEqual(await F.rpc('ok'), { n: 1 }); assert.deepEqual(c.log[0].p, {});
  await assert.rejects(F.rpc('no', { a: 1 }), e => e.code === '42501' && e.hint === 'fin:x' && e.details === '3');
});

test('onSnapshot: boshlang‘ich o‘qish, hodisada qayta o‘qish (yig‘ilib, bitta), bekor qilish', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] }); const kut = async () => { for (let i = 0; i < 20; i++) await new Promise(r => setImmediate(r)); };
  const c = mijoz({ s: [{ id: 'a' }] }), got = [], errs = []; let xato = false;
  const off = F.onSnapshot(F.collection(db, 's'), s => got.push(s.size), e => errs.push(e.code)); await kut();
  assert.equal(c.chans[0].f.table, 's'); assert.deepEqual(got, [1]);
  const n = c.log.length; for (const id of ['b', 'c', 'd']) { c.tables.s.push({ id }); c.chans[0].cb(); }
  await kut(); assert.equal(c.log.length, n, 'hodisalar yig‘iladi — darhol o‘qilmaydi'); t.mock.timers.tick(1200); await kut();
  assert.deepEqual(got, [1, 4]); assert.equal(c.log.length, n + 1, 'uch hodisaga bitta o‘qish');
  const from = c.from; c.from = tb => { if (xato) throw Object.assign(new Error('net'), { code: 'net' }); return from(tb); };
  xato = true; c.chans[0].cb(); t.mock.timers.tick(1200); await kut(); assert.deepEqual([got, errs], [[1, 4], ['net']]);
  xato = false; c.chans[0].cb(); t.mock.timers.tick(1200); await kut(); assert.deepEqual(got, [1, 4, 4], 'xatodan keyin yana o‘qiydi');
  const ch = c.chans[0]; ch.cb(); off(); assert.equal(c.chans.length, 0); ch.cb(); t.mock.timers.tick(5000); await kut(); assert.deepEqual(got, [1, 4, 4]);
});

test('onTableChange: sekin o‘qish va uzluksiz hodisa — bir vaqtda bitta o‘qish, javoblar yetib boradi, oxirgisi yangi; bekor qilinsa to‘xtaydi', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] }); const kut = async () => { for (let i = 0; i < 20; i++) await new Promise(r => setImmediate(r)); };
  const c = mijoz({ s: [] }), got = [], errs = []; let holat = 0, ochiq = 0, eng = 0, soni = 0, xato = false;
  const read = () => { ochiq++; soni++; eng = Math.max(eng, ochiq); const v = holat, x = xato;
    return new Promise((ok, no) => setTimeout(() => { ochiq--; x ? no(Object.assign(new Error('net'), { code: 'net' })) : ok(v); }, 2000)); };
  const off = F.onTableChange(F.collection(db, 's'), read, v => got.push(v), e => errs.push(e.code)), ch = c.chans[0];
  const yur = async (ms, hodisa) => { for (let i = 0; i < ms; i += 300) { if (hodisa) { holat++; ch.cb(); } t.mock.timers.tick(300); await kut(); } };
  await yur(12000, true);
  assert.equal(eng, 1, 'bir vaqtda bitta o‘qish'); assert.ok(got.length >= 3, 'hodisalar to‘xtamasa ham yangilanadi: ' + got); assert.deepEqual(got, [...got].sort((a, b) => a - b));
  await yur(6000, false); assert.equal(got.at(-1), holat, 'to‘xtagach — oxirgi holat'); const n = soni; await yur(6000, false); assert.equal(soni, n, 'hodisasiz o‘qilmaydi');
  xato = true; ch.cb(); await yur(1500, false); xato = false; holat++; ch.cb(); await yur(6000, false);
  assert.deepEqual(errs, ['net']); assert.equal(got.at(-1), holat, 'xato paytida kelgan hodisa ham o‘qiladi');
  ch.cb(); await yur(1500, false); ch.cb(); const m = soni, g = got.length; off(); await yur(9000, false);
  assert.equal(soni, m, 'bekor qilingach yangi o‘qish yo‘q'); assert.equal(got.length, g, 'bekor qilingach javob berilmaydi'); assert.equal(c.chans.length, 0);
});

test('fayl ombori: ommaviy va yopiq bucket', async () => {
  const S = await import(U('sb/firebase-storage.js').href), log = [];
  _setClient({ storage: { from: b => ({ async upload(p, f, o) { log.push([b, p, o.upsert, o.contentType]); return { error: p.includes('bor') && !o.upsert ? { statusCode: '409', message: 'bor' } : null }; },
    async createSignedUrl(p, s) { log.push([b, p, s]); return { data: { signedUrl: 'u' }, error: null }; }, getPublicUrl: p => ({ data: { publicUrl: b + '/' + p } }), async remove(a) { log.push([b, a]); return { error: null }; } }) } });
  await S.uploadBytes(S.ref(S.getStorage(), 'images/a.png'), { type: 'image/png' }); assert.deepEqual(log[0], ['ommaviy', 'images/a.png', true, 'image/png']);
  const m = S.getStorage(null, 'yopiq'); await assert.rejects(S.uploadBytesNoOverwrite(S.ref(m, 'bor.pdf'), {}, { contentType: 'application/pdf' }), e => e.statusCode === '409');
  for (const [s, w] of [[5, 60], [120, 120], [9999, 300], [undefined, 120]]) { await S.getSignedURL(S.ref(m, 'x'), s); assert.equal(log.at(-1)[2], w); }
  assert.equal(await S.getDownloadURL(S.ref(S.getStorage(), 'images/a.png')), 'ommaviy/images/a.png');
});

test('repodagi har .js / .mjs / .cjs fayl sintaksis jihatdan to‘g‘ri', async () => {
  const { spawnSync } = await import('node:child_process'), { fileURLToPath } = await import('node:url'), vm = await import('node:vm');
  const root = fileURLToPath(U('')), F2 = [];
  (function yur(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { if (/^(\.git|node_modules|vendor)$/.test(e.name)) continue; const p = d + e.name; if (e.isDirectory()) yur(p + '/'); else if (/\.(js|mjs|cjs)$/.test(e.name)) F2.push(p); } })(root);
  assert.ok(F2.length > 80);
  // Klassik fayl — shu jarayonda (tez); modul (import/export) bo'lsa — node --check, .js uchun stdin orqali modul sifatida.
  for (const p of F2) { const src = fs.readFileSync(p, 'utf8');
    if (!p.endsWith('.mjs') && !/^\s*(import|export)\b/m.test(src)) { assert.doesNotThrow(() => new vm.Script('(function(){' + src.replace(/^#!.*/, '') + '\n})', { filename: p }), p); continue; }
    const r = spawnSync(process.execPath, ['--input-type=module', '--check', '-'], { input: src }); assert.equal(r.status, 0, p + ': ' + r.stderr); }
});
