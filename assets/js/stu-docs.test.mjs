// stu-docs.test.mjs — bolaning hujjat raqamlari va sog'liq izohi: sahifa qaysi yo'l bilan o'qiydi / yozadi, qiymat kimga chiqadi.
//   admin.html'dagi haqiqiy kod (tests/panel-stend.mjs — DOM va baza soxta). Rollar va «saqlash o'chirmaydi» — haqiqiy bazada:
//   migration/test-student-docs.sql va tests/kassa-e2e/scenarios/e2e-hujjat.cjs.   node --test assets/js/stu-docs.test.mjs   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { boot, until } from '../../tests/panel-stend.mjs';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const plain = v => JSON.parse(JSON.stringify(v));
const PN = '10000000000001', FULL = { id: 's1', pinfl: PN, metrika: 'ZZ-MET', health: 'ZZSOG', parentPhone: '+998000000001', address: 'Sinov manzil' };
const OPEN = { id: 's1', parentPhone: '+998000000001', address: 'Sinov manzil', hasPinfl: true, hasMetrika: true, hasHealth: false };
const T = () => ({ students: [{ id: 's1', studentId: 'T-1', name: 'Sinov 1', grade: 4, classLetter: 'A', lang: 'uz' }], student_private: [{ ...FULL }], student_private_open: [{ ...OPEN }] });
const noView = t => { if (t === 'student_private_open') throw Object.assign(new Error("Could not find the table 'public.student_private_open' in the schema cache"), { code: 'PGRST205' }); };
const reads = S => S.log.filter(l => l.t && /^student_private/.test(l.t)).map(l => l.t);

test('o‘qish: Direktor — jadval; boshqa rollar — ochiq ko‘rinish; ko‘rinish yo‘q (eski baza) — avvalgi yo‘l; boshqa xato yashirilmaydi', async () => {
  const rd = "privRead(c=>getDoc(doc(db,c,'s1'))).then(d=>d.data())";
  const D = boot({ T: T() }); assert.equal((await D.ev(rd)).pinfl, PN); assert.deepEqual(reads(D), ['student_private']);
  for (const role of ['reception', 'zavuch', 'kassir']) { const R = boot({ T: T(), role }); assert.equal((await R.ev(rd)).pinfl, undefined); assert.deepEqual(reads(R), ['student_private_open'], role); }
  const O = boot({ T: T(), role: 'reception', net: noView }); assert.equal((await O.ev(rd)).address, 'Sinov manzil'); await O.ev(rd); assert.deepEqual(reads(O), ['student_private_open', 'student_private', 'student_private'], 'bir marta tekshiriladi');
  const E = boot({ T: T(), role: 'reception', net: () => { throw new Error('Failed to fetch'); } }); await assert.rejects(E.ev(rd), /Failed to fetch/); assert.deepEqual(reads(E), ['student_private_open'], 'tarmoq xatosida to‘liq jadval so‘ralmaydi');
});

test('yozish: Direktor — jadval; qabulxona — RPC; RPC yo‘q (eski baza) — avvalgi yo‘l; rad etilsa — xato chiqadi', async () => {
  const wr = "privWrite('s1',{address:'Yangi'})";
  const D = boot({ T: T() }); await D.ev(wr); assert.deepEqual(plain(D.log), [{ set: 'student_private', id: 's1', d: { address: 'Yangi' } }]);
  const R = boot({ T: T(), role: 'reception', rpc: { student_private_put: async () => ({ ok: true }) } }); await R.ev(wr);
  assert.deepEqual(plain(R.log), [{ rpc: 'student_private_put', p: { p_id: 's1', p_patch: { address: 'Yangi' } } }]);
  const O = boot({ T: T(), role: 'reception' }); await O.ev(wr); assert.ok(O.log.some(l => l.set === 'student_private'));
  const E = boot({ T: T(), role: 'reception', rpc: { student_private_put: async () => { throw Object.assign(new Error('ruxsat yo‘q'), { code: '42501' }); } } }); await assert.rejects(E.ev(wr), /ruxsat/); assert.ok(!E.log.some(l => l.set));
});

test('forma: qabulxonada qiymat yo‘q, «kiritilgan ✓» (eski bazadan qiymat kelsa ham); Direktorda — qiymat; yangi o‘quvchida — oddiy maydon', async () => {
  const form = async (S, row) => { S.$('#modal'); S.ev('openForm')('students', row); await until(() => /name="pinfl"/.test(S.$('#modal').innerHTML)); return S.$('#modal').innerHTML; };
  const row = () => ({ _id: 's1', studentId: 'T-1', name: 'Sinov 1', grade: 4, classLetter: 'A', lang: 'uz' });
  for (const net of [undefined, noView]) { const h = await form(boot({ T: T(), role: 'reception', net }), row());
    assert.doesNotMatch(h, /10000000000001|ZZ-MET|ZZSOG/); assert.match(h, /data-dochas="pinfl">kiritilgan ✓/); assert.match(h, /data-dochas="metrika"/); assert.match(h, /name="pinfl" type="text" value=""/); assert.match(h, /Sinov manzil/);
    assert.equal(/data-dochas="health"/.test(h), net === noView); }
  const d = await form(boot({ T: T() }), row()); assert.match(d, /name="pinfl"[^>]*value="10000000000001"/); assert.doesNotMatch(d, /data-dochas/);
  const n = await form(boot({ T: T(), role: 'reception' }), null); assert.match(n, /name="pinfl"/); assert.doesNotMatch(n, /data-dochas|Bo‘sh qoldirsangiz/);
});

test('saqlash: ko‘rsatilmagan maydon bo‘sh bo‘lsa patch’ga kirmaydi; maxfiy qator boshqa yo‘l bilan yozilmaydi', () => {
  assert.match(ADM, /s\.privateFields\.forEach\(k=>\{ if\(stuDocHidden\(k\) && String\(privData\[k\]==null\?'':privData\[k\]\)\.trim\(\)===''\) return;/);
  assert.doesNotMatch(ADM, /setDoc\(doc\(db,s\.privateCol/);
  // to'g'ridan-to'g'ri jadval: faqat Direktor bo'limlari (import, o'chirish, faktura yaratish, bog'lanish tasdig'i) va privRead / privWrite ichida
  const direct = ADM.split('\n').filter(l => /(getDoc|getDocs|loadCol)\([^\n]*'student_private'/.test(l) && !/privRead/.test(l)).map(l => l.trim().slice(0, 40));
  assert.equal(direct.length, 3, direct.join('\n'));
});

test('hamshira kartasi: hujjat raqamlari ko‘rinadi; ko‘rinish yo‘q — kartaning o‘zi ishlayveradi; o‘qilmasa — aytiladi', async () => {
  const open = async net => { const S = boot({ T: { ...T(), student_docs: [{ id: 's1', pinfl: PN, metrika: 'ZZ-MET', health: '' }], student_health: [] }, role: 'nurse', net }); S.$('#modal');
    S.ctx.__s = [{ _id: 's1', studentId: 'T-1', name: 'Sinov 1', grade: 4, classLetter: 'A', lang: 'uz' }]; S.ev('stuFromPicker=()=>globalThis.__s[0]'); S.ev('openHealthCard')(S.ctx.__s); await S.$('#hc-stu').fire('change'); return S.$('#hc-body').innerHTML; };
  let h = await open(); assert.match(h, /JSHSHIR: <b>10000000000001<\/b>/); assert.match(h, /Metrika: <b>ZZ-MET<\/b>/); assert.match(h, /sog‘liq izohi: <b>kiritilmagan<\/b>/); assert.match(h, /id="hc-al"/);
  h = await open(t => { if (t === 'student_docs') throw Object.assign(new Error('Could not find the table'), { code: 'PGRST205' }); }); assert.doesNotMatch(h, /hc-docs|o‘qilmadi/); assert.match(h, /id="hc-al"/);
  h = await open(t => { if (t === 'student_docs') throw new Error('Failed to fetch'); }); assert.match(h, /Hujjat raqamlari o‘qilmadi/); assert.match(h, /id="hc-al"/);
});
