// shim-oqish.test.mjs — sb/firebase-firestore.js va sb/firebase-auth.js: 1000 tadan ko'p qator, sahifalash paytidagi o'zgarish, jonli son,
//   kirish xatolari kodi, seanssiz ro'yxatdan o'tish.   node --test assets/js/shim-oqish.test.mjs   (soxta PostgREST: bitta javobda 1000 qator)
import test from 'node:test';
import assert from 'node:assert/strict';
import { _setClient } from '../../sb/_core.js';
import * as F from '../../sb/firebase-firestore.js';
import * as A from '../../sb/firebase-auth.js';

const X = { DB: [], reads: 0, rows: 0, heads: 0, subs: [], onPage: null, fail: false, delay: () => 0 };
const reset = o => Object.assign(X, { DB: [], reads: 0, rows: 0, heads: 0, subs: [], onPage: null, fail: false, delay: () => 0 }, o);
function from() {
  const f = [], ord = []; let rng = null, lim = Infinity, head = false;
  const q = { select(_c, o) { head = !!(o && o.head); return q; }, order(c, o) { ord.push([c, o.ascending]); return q; }, limit(n) { lim = n; return q; }, range(a, b) { rng = [a, b]; return q; },
    then(res, rej) { return (async () => { X.reads++; const d = X.delay(); if (X.fail) return { data: null, error: { message: 'Failed to fetch' } };
      let r = X.DB.filter(x => f.every(t => t(x))); const count = r.length; if (head) { X.heads++; if (d) await new Promise(z => setTimeout(z, d)); return { data: null, count, error: null }; }
      r.sort((a, b) => { for (const [c, up] of ord) { const v = a[c] < b[c] ? -1 : a[c] > b[c] ? 1 : 0; if (v) return up ? v : -v; } return 0; });
      r = rng ? r.slice(rng[0], Math.min(rng[1] + 1, rng[0] + 1000)) : r.slice(0, Math.min(lim, 1000)); X.rows += r.length; r = r.map(x => ({ ...x }));
      if (d) await new Promise(z => setTimeout(z, d)); if (X.onPage) X.onPage(); return { data: r, error: null }; })().then(res, rej); } };
  for (const [n, t] of Object.entries({ eq: (a, b) => a === b, neq: (a, b) => a !== b, gt: (a, b) => a > b, gte: (a, b) => a >= b, lt: (a, b) => a < b, lte: (a, b) => a <= b })) q[n] = (c, v) => { f.push(x => t(x[c], v)); return q; };
  return q;
}
const auth = {};
_setClient({ from, channel() { const c = { on(_a, _b, cb) { X.subs.push(cb); return c; }, subscribe() { return c; } }; return c; }, removeChannel() {}, auth });
const rows = n => Array.from({ length: n }, (_, i) => ({ id: String(i).padStart(5, '0'), at: n - i, status: i % 4 ? 'yangi' : 'graded' }));
const C = F.collection({}, 't'), ids = s => s.docs.map(d => d.id), sleep = ms => new Promise(r => setTimeout(r, ms));

test('limit(3000): serverning 1000 talik javobi bilan ham hammasi keladi, tartib va chegara saqlanadi', async () => {
  reset({ DB: rows(2600) }); let s = await F.getDocs(F.query(C, F.orderBy('at', 'desc'), F.limit(3000))); assert.equal(s.size, 2600); assert.equal(s.docs[0].id, '00000'); assert.equal(X.reads, 3);
  s = await F.getDocs(F.query(C, F.orderBy('at', 'desc'), F.limit(1500))); assert.equal(s.size, 1500); assert.equal(new Set(ids(s)).size, 1500);
  X.reads = 0; s = await F.getDocs(F.query(C, F.orderBy('at'), F.limit(5))); assert.deepEqual([s.size, s.docs[0].id, X.reads], [5, '02599', 1]);
  s = await F.getDocs(F.query(C, F.limit(2000))); assert.equal(s.size, 2000); assert.equal((await F.getDocs(F.query(C, F.where('status', '==', 'graded')))).size, 650);
});
test('sahifalab o‘qish paytida qator qo‘shilsa yoki o‘chirilsa — takror ham, tushib qolgan qator ham yo‘q', async () => {
  let n = 0; reset({ DB: rows(2600), onPage: () => { if (n++ === 0) X.DB.push({ id: '00000a', at: 1 }); } });
  let s = await F.getDocs(C); assert.equal(s.size, 2600); assert.equal(new Set(ids(s)).size, 2600);
  n = 0; reset({ DB: rows(2600), onPage: () => { if (n++ === 0) X.DB.shift(); } }); s = await F.getDocs(C); const got = new Set(ids(s)); assert.deepEqual(X.DB.filter(r => !got.has(r.id)), []);
  n = 0; reset({ DB: rows(2600), onPage: () => { if (n++ === 0) X.DB.push({ id: 'zz', at: 99999 }); } }); s = await F.getDocs(F.query(C, F.orderBy('at', 'desc'))); assert.equal(new Set(ids(s)).size, s.size, 'tartibli — takrorsiz');
});
test('jonli son: 50 ta ketma-ket hodisa — bitta qayta so‘rov, qator yuklanmaydi; kech kelgan eski javob tashlanadi; xato aytiladi', async t => {
  reset({ DB: rows(5000) }); const seen = [], cnt = q => F.getCountFromServer(q).then(x => x.data().count);
  const off = F.onTableChange(C, () => cnt(F.query(C, F.where('status', '==', 'graded'))), n => seen.push(n)); await sleep(10); assert.deepEqual(seen, [1250]); X.reads = 0; X.rows = 0;
  X.DB.push({ id: 'x', status: 'graded' }); for (let i = 0; i < 50; i++) X.subs[0]({}); await sleep(1300); assert.deepEqual([X.reads, X.rows, seen.at(-1)], [1, 0, 1251]); off(); X.subs[0]({}); await sleep(1300); assert.equal(X.reads, 1, 'uzilgan');
  const S = [], ds = [1400, 0]; reset({ DB: rows(1), delay: () => ds.shift() ?? 0 }); F.onSnapshot(C, s => S.push(s.size)); X.DB = rows(2); X.subs[0]({}); await sleep(1700); assert.deepEqual(S, [2]);
  let bad = 0; reset({ fail: true }); F.onSnapshot(C, () => {}, () => bad++); await sleep(10); assert.equal(bad, 1);
});
const signIn = async er => { auth.signInWithPassword = async () => ({ data: {}, error: er }); try { await A.signInWithEmailAndPassword({}, 'a', 'b'); } catch (e) { return e; } };
test('kirish xatosi: server kodi sahifa kutadigan kodga o‘giriladi; noma’lum kod o‘zgarishsiz', async () => {
  for (const [code, want, message = 'x'] of [['invalid_credentials', 'auth/invalid-credential'], ['user_already_exists', 'auth/email-already-in-use'], ['email_exists', 'auth/email-already-in-use'], ['weak_password', 'auth/weak-password'],
    ['email_address_invalid', 'auth/invalid-email'], ['over_request_rate_limit', 'auth/too-many-requests'], ['over_email_send_rate_limit', 'auth/too-many-requests'], ['email_not_confirmed', 'auth/email-not-confirmed'], ['user_banned', 'auth/user-banned'],
    ['validation_failed', 'auth/invalid-email', 'Unable to validate email address'], ['yangi_kod', 'yangi_kod'], [undefined, 'auth/invalid-credential', 'Invalid login credentials'], [undefined, 'auth/network-request-failed', 'Failed to fetch']])
    assert.equal((await signIn({ code, message, status: 400 })).code, want, String(code));
});
test('ro‘yxatdan o‘tish: seans kelmasa — needsConfirm; band email (identities bo‘sh) — «allaqachon bor»', async () => {
  const up = (user, session) => { auth.signUp = async () => ({ data: { user, session }, error: null }); return A.createUserWithEmailAndPassword({}, 'a@example.org', 'x'); };
  assert.equal((await up({ id: 'u', identities: [{}] }, null)).needsConfirm, true); assert.equal((await up({ id: 'u', identities: [{}] }, { access_token: 't' })).needsConfirm, false);
  await assert.rejects(up({ id: 'u', identities: [] }, null), e => e.code === 'auth/email-already-in-use');
});
