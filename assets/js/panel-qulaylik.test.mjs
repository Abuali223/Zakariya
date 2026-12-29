// panel-qulaylik.test.mjs — admin.html: Toshkent kuni, oynalarda fokus, o'zgarishlar tarixi yorlig'i, rasm kichraytirish, fakturalarni parallel yaratish.
//   node --test assets/js/panel-qulaylik.test.mjs   — sahifadagi haqiqiy kod, soxta DOM / baza bilan.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const IDX = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
const cut = (a, b) => { const i = ADM.indexOf(a); assert.ok(i > 0, a); const j = ADM.indexOf(b, i + a.length); assert.ok(j > i, b); return ADM.slice(i, j); };
const line = a => cut(a, '\n');

test('bugun va joriy oy — Toshkent kuni (qurilma soat mintaqasi qanday bo‘lsa ham)', () => {
  const src = line('function tkDay(') + '\n' + line('function todayStr(') + '\n' + line('function curMonth(') + '\nreturn [todayStr(),curMonth()];';
  const at = iso => { class D extends Date { constructor(...a) { super(...(a.length ? a : [iso])); } } return new Function('Date', src)(D); };
  const tz = process.env.TZ;
  try { for (const z of ['America/New_York', 'Asia/Tashkent', 'UTC']) { process.env.TZ = z;
    assert.deepEqual(at('2026-12-31T20:30:00Z'), ['2027-01-01', '2027-01'], z);
    assert.deepEqual(at('2026-12-31T18:30:00Z'), ['2026-12-31', '2026-12'], z); } }
  finally { if (tz === undefined) delete process.env.TZ; else process.env.TZ = tz; }
  assert.doesNotMatch(ADM, /const (?:today|curMonth) ?= ?\(\(\)=>\{ const \w=new Date\(\); return \w\.getFullYear/, 'qo‘lda yozilgan mahalliy sana qolmasin');
});

function modal() {
  const doc = { body: { id: 'body' }, activeElement: null }; doc.activeElement = doc.body;
  const mk = (id, extra) => Object.assign({ id, isConnected: true, tabIndex: 0, attrs: {}, focus() { doc.activeElement = this; }, getClientRects: () => [1], setAttribute(k, v) { this.attrs[k] = v; }, removeAttribute(k) { delete this.attrs[k]; } }, extra);
  const cls = () => { const s = new Set(); return { add: x => s.add(x), remove: x => s.delete(x), toggle: (x, f) => (f ? s.add(x) : s.delete(x)), contains: x => s.has(x) }; };
  let kids = [], title = null;
  const m = mk('modal', { classList: cls(), dataset: {}, querySelectorAll: () => kids, querySelector: () => title, contains: x => x === m || kids.includes(x) });
  Object.defineProperty(m, 'innerHTML', { set() { if (kids.includes(doc.activeElement)) doc.activeElement = doc.body; kids = []; } });
  const bg = mk('bg', { classList: cls() }), later = [];
  const f = new Function('$', 'document', 'setTimeout', 'addEventListener', 'let MODAL_HOLD=null;\n' + cut('function openModal(', "$('#modal-bg').addEventListener") + '\nreturn {openModal,closeModal,modalTab};')(
    q => (q === '#modal' ? m : bg), doc, fn => later.push(fn), () => {});
  const tab = shift => { let stop = false; f.modalTab({ key: 'Tab', shiftKey: !!shift, preventDefault() { stop = true; } }); return stop; };
  return { ...f, doc, m, bg, mk, tab, flush: () => { while (later.length) later.shift()(); }, set: (k, t) => { kids = k; title = t; } };
}
test('oyna: fokus unga o‘tadi, Tab orqa sahifaga chiqmaydi, yopilganda ochgan tugmaga qaytadi', () => {
  const x = modal(), opener = x.mk('ochgan'), a = x.mk('a'), b = x.mk('b'), off = x.mk('off', { disabled: true });
  opener.focus(); x.set([a, off, b], { textContent: 'To‘lov ×' }); x.openModal(); x.flush();
  assert.equal(x.doc.activeElement, x.m); assert.equal(x.m.attrs['aria-label'], 'To‘lov');
  assert.equal(x.tab(true), true); assert.equal(x.doc.activeElement, b, 'Shift+Tab — oxirgisi');
  assert.equal(x.tab(), true); assert.equal(x.doc.activeElement, a, 'oxiridan boshiga');
  assert.equal(x.tab(), false, 'oradagilarda brauzer o‘zi yuradi');
  x.closeModal(); assert.equal(x.doc.activeElement, opener);
  x.set([a, b], null); x.openModal(); b.focus(); x.flush(); assert.equal(x.doc.activeElement, b, 'oyna o‘zi qo‘ygan fokusga tegilmaydi');
  const other = x.mk('boshqa'); other.focus(); assert.equal(x.tab(), false, 'ustidan ochilgan boshqa oyna'); x.closeModal(); assert.equal(x.doc.activeElement, other);
  assert.match(ADM, /id="modal" role="dialog" aria-modal="true" tabindex="-1"/); assert.match(ADM, /id="toasts" role="status" aria-live="polite"/);
});

test('o‘zgarishlar tarixi: «paid» ta’tilda — haqli belgisi, maoshda — to‘landi; yorliqlar takrorlanmaydi', () => {
  const obj = cut('const CHLOG_FLD_T=', 'const CHLOG_OP=');
  const { F, T } = new Function(obj + '; return {F:CHLOG_FLD,T:CHLOG_FLD_T};')();
  const lbl = (tbl, k) => (T[tbl] || {})[k] || F[k];
  assert.equal(lbl('staff_leaves', 'paid'), 'Haqli (ta’til)'); assert.equal(lbl('salary_payments', 'paid'), 'To‘landi');
  assert.match(ADM, /\(CHLOG_FLD_T\[r\.tbl\]\|\|\{\}\)\[k\]\|\|CHLOG_FLD\[k\]\|\|k/);
  const keys = [...obj.slice(obj.indexOf('const CHLOG_FLD={')).matchAll(/(?:^|[{,])\s*(\w+):'/gm)].map(m => m[1]);
  assert.ok(keys.length > 100); assert.deepEqual(keys.filter((k, i) => keys.indexOf(k) !== i), []);
});

test('rasm: katta surat kichraytiriladi; GIF, kichik va o‘qilmagan rasm — asl holida; turi saqlanadi', async () => {
  const src = cut('async function shrinkImage(', 'async function uploadImage(');
  const run = (file, type, max, o = {}) => { const seen = {}; const f = new Function('URL', 'Image', 'document', src + 'return shrinkImage;')(
    { createObjectURL: () => 'blob:1', revokeObjectURL: () => { seen.freed = true; } },
    class { constructor() { this.naturalWidth = o.w || 0; this.naturalHeight = o.h || 0; } set src(_v) { setImmediate(() => (o.bad ? this.onerror() : this.onload())); } },
    { createElement: () => ({ getContext: () => ({ drawImage: (_i, _x, _y, w, h) => { seen.dim = [w, h]; } }), toBlob: (cb, t) => cb({ type: o.out || t, size: o.size ?? 100 }) }) });
    return f(file, type, max).then(r => ({ r, seen })); };
  const F = { size: 4e6 };
  let x = await run(F, 'image/jpeg', 800, { w: 4000, h: 3000 }); assert.deepEqual(x.seen, { dim: [800, 600], freed: true }); assert.equal(x.r.type, 'image/jpeg');
  assert.equal((await run(F, 'image/png', 1600, { w: 3200, h: 100 })).r.type, 'image/png');
  for (const [t, o] of [['image/gif', { w: 4000, h: 3000 }], ['image/jpeg', { w: 600, h: 500 }], ['image/jpeg', { bad: true }], ['image/webp', { w: 4000, h: 1, out: 'image/png' }], ['image/jpeg', { w: 4000, h: 1, size: 5e6 }]])
    assert.equal((await run(F, t, 800, o)).r, F, t + JSON.stringify(o));
  assert.match(IDX, /class="avatar photo"><img [^>]*loading="lazy"/);
});

function gen(todo, create, yopiq) {   // yopiq — amal davomida «To'lovlar» bo'limi yopilgan
  const src = cut('      let next=0, doneN=0, failed=null;', '      // Yetishmayotgan ledger qatorlarini'), fail = line('    }catch(e){ pmGenFail(btn, month, e, todo.length'), yord = cut('let PM_MSG=', 'function pmReload(');
  const btn = { isConnected: !yopiq, log: [], toast: '', set textContent(v) { this.log.push(v); } }, msg = { innerHTML: '' }, refs = []; let loads = 0;
  const run = new Function('todo', 'btn', 'pmCreateInvoice', 'setDoc', 'doc', 'db', 'refUnit', 'month', 'serverTimestamp', '$', 'esc', 'errMsg', 'pmReload', 'toast',
    `${yord}; return (async()=>{ let created=0, raced=0, discounted=0, referrals=0; try{ ${src} ${fail} return {created,raced,discounted,referrals,keyin:PM_MSG}; })()`);
  return { btn, msg, refs, loads: () => loads, p: run(todo, btn, create, async r => { refs.push(r); }, (_d, _t, id) => id, {}, 1, '2026-12', () => 0, () => (yopiq ? null : msg), String, e => e.message, () => { loads++; }, t => { btn.toast = t; }) };
}
const T = n => Array.from({ length: n }, (_, i) => ({ id: 'S' + i, sid: 'S' + i, inv: {}, disc: i % 2 === 0, refs: i === 3 ? ['r1'] : [] }));
test('fakturalar: 8 tadan parallel, har biri bir marta, ko‘rsatkich bilan; boshqa oynada yaratilgani takrorlanmaydi', async () => {
  const seen = {}; let now = 0, peak = 0;
  const g = gen(T(50), async id => { seen[id] = (seen[id] || 0) + 1; peak = Math.max(peak, ++now); await new Promise(r => setTimeout(r, 1)); now--; return id !== 'S7'; });
  assert.deepEqual(await g.p, { created: 49, raced: 1, discounted: 25, referrals: 1, keyin: '' });
  assert.equal(peak, 8); assert.equal(Object.keys(seen).length, 50); assert.ok(Object.values(seen).every(n => n === 1));
  assert.deepEqual(g.refs, ['r1']); assert.ok(g.btn.log.includes('Yaratilmoqda… 50 / 50'));
});
test('fakturalar: xatoda yangisi boshlanmaydi, yaratilganlar soni aytiladi, qayta bosish qolganini yaratadi', async () => {
  const have = new Set(); let broken = true;
  const create = async id => { await new Promise(r => setTimeout(r, 1)); if (broken && id === 'S10') throw new Error('uzildi'); if (have.has(id)) return false; have.add(id); return true; };
  const g = gen(T(100), create); await g.p;
  assert.ok(have.size < 30, String(have.size)); const sabab = n => `Xatolik: uzildi (2026-12: ${n} / 100 ta hisob-faktura yaratildi)`;
  assert.equal(g.btn.toast, sabab(have.size)); assert.ok(g.msg.innerHTML.includes(sabab(have.size)) && /qolganlari yaratiladi/.test(g.msg.innerHTML)); assert.equal(g.loads(), 1);
  const n0 = have.size; have.clear(); const y = gen(T(100), create, true), ry = await y.p;   // bo'lim yopiq: sabab va soni — bildirishnomada va keyingi ochilishda
  assert.equal(y.btn.toast, sabab(have.size)); assert.ok(ry.keyin.startsWith('<b>2026-12:</b>') && ry.keyin.includes(sabab(have.size))); assert.equal(y.msg.innerHTML, ''); assert.ok(n0 > 0);
  broken = false; const before = have.size, r = await gen(T(100), create).p;
  assert.equal(have.size, 100); assert.equal(r.created, 100 - before); assert.equal(r.raced, before);
});
