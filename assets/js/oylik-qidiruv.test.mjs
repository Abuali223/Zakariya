// oylik-qidiruv.test.mjs — «Xodimlar → Oylik hisobot» jadvali va «Maosh berish» oynasidagi qidiruv / filtr (admin.html SA-QIDIRUV bloki).
//   Egasi (2026-12-31): xodim «Familiya Ism» bilan qidirilganda bazada chiqmadi (kartada «Ism Familiya»); «bu bo'limga ham qidiruv va filtr qo'yib ber».
//   node --test assets/js/oylik-qidiruv.test.mjs      Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const cut = (a, b) => { const i = ADM.indexOf(a), j = ADM.indexOf(b, i); assert.ok(i >= 0 && j > i, a); return ADM.slice(i, j); };
const BLOCK = cut('// SA-QIDIRUV:BEGIN', '// SA-QIDIRUV:END');
const U = (() => { const ctx = vm.createContext({});
  vm.runInContext([cut('function translitLat(', '\n'), cut('const esc = ', '\n'), BLOCK, ';this.u = { saQKey, saQParse, saQHit, saNoCam, saFilterBar, SA_FST };'].join('\n'), ctx); return ctx.u; })();
const own = x => JSON.parse(JSON.stringify(x));
const hit = (p, q) => U.saQHit(U.saQKey(p), U.saQParse(q));
const P = { name: 'Dilnoza Karimova', pos: 'O‘qituvchi', cam: '51', id: 'IQT-012' };

test('ism so‘zlari istalgan tartibda, qisman ham; ortiqcha bo‘shliq va harf kattaligi farqsiz', () => {
  for (const q of ['Dilnoza Karimova', 'Karimova Dilnoza', '  karimova   DILNOZA ', 'kar dil', 'noza', 'karimova', '', '   ', '—']) assert.ok(hit(P, q), q);
  for (const q of ['Karimova Zuhra', 'dilnozaa', 'x dilnoza y']) assert.ok(!hit(P, q), q);
});

test('apostrofning har xil turi, kirill yozuvi va x / h', () => {
  const g = { name: 'G‘aniyeva O‘g‘iloy', pos: 'Xodim', cam: '', id: 'IQX-003' };
  for (const a of ['‘', '’', "'", '`', 'ʻ', 'ʼ', '´', '′', '']) assert.ok(hit(g, `o${a}g${a}iloy g${a}aniyeva`), 'apostrof: ' + a);
  assert.ok(hit(P, 'Каримова Дилноза')); assert.ok(hit({ ...P, name: 'Мадина Ғаниева' }, 'ganieva madina'));
  assert.ok(hit({ ...P, name: 'Abduraxmonova Zuhra' }, 'zuxra abdurahmonova'));
});

test('ID: jadvalda ko‘rinadigan Kamera ID boshidan; maosh ID — harfi bilan', () => {
  for (const q of ['51', '5', 'ID 51', 'id51', 'IQT-012', 'iqt012', 'karimova 51']) assert.ok(hit(P, q), q);
  for (const q of ['1', '12', '012', '511', 'IQX-012', 'karimova 7']) assert.ok(!hit(P, q), q);   // 12 — jadvalda ko'rinmaydigan maosh ID raqami: chalg'itmasin
  const w = { ...P, payNum: true }; for (const q of ['12', '012', '51', 'IQT-012']) assert.ok(hit(w, q), 'maosh ID ko‘rinadigan ro‘yxat: ' + q);
  assert.ok(!hit({ ...P, cam: '', payNum: true }, '51'));
});

test('lavozim bo‘yicha ham topiladi; «id» so‘zi raqamsiz — oddiy matn', () => {
  assert.ok(hit(P, 'o‘qituvchi')); assert.ok(hit(P, 'karimova oqit')); assert.ok(!hit(P, 'tuvchi')); assert.ok(hit({ ...P, name: 'Saida Olimova' }, 'id')); assert.ok(!hit(P, 'id'));
});

test('Kamera ID’si yo‘q xodimlar ro‘yxati — jadvalga kirmaganlarning o‘zi', () => {
  const staff = [{ _id: 'a', staffId: 'IQX-001', name: 'Botir Aliyev', position: 'Haydovchi', cameraId: ' ' }, { _id: 'b', staffId: 'IQX-002', name: 'Anvar', cameraId: '7' }, { _id: 'c', name: 'Aziz', payStatus: 'chiqdi' }];
  const r = own(U.saNoCam(staff, [{ _id: 't', teacherId: 'IQT-001', name: 'Davron Tohirov' }]));
  assert.deepEqual(r.map(x => [x.refType, x.refId, x.id, x.name, x.pos, x.gone]), [['staff', 'c', 'c', 'Aziz', 'Xodim', true], ['staff', 'a', 'IQX-001', 'Botir Aliyev', 'Haydovchi', false], ['teacher', 't', 'IQT-001', 'Davron Tohirov', 'O‘qituvchi', false]]);
  assert.deepEqual(own(U.saNoCam(null, undefined)), []);
  const roster = cut('const saBuildRoster=', '\n  r.sort('); assert.equal((roster.match(/String\([st]\.cameraId\|\|''\)\.trim\(\); if\(cam\)/g) || []).length, 2, 'jadval sharti o‘sha: Kamera ID bor');
});

const row = (name, pos, o) => Object.assign({ r: { name, pos }, absent: 0, ruhsat: 0, kasallik: 0, mehnat: 0 }, o, { dm: Object.assign({ late: 0, early: 0, total: 0 }, o && o.dm) });
test('filtrlar: lavozimlar soni bilan, bir xil lavozim bitta; davomat shartlari', () => {
  const R = [row('A', 'O‘qituvchi', { absent: 2, dm: { total: 9 } }), row('B', "O'qituvchi", { dm: { late: 1 } }), row('C', 'Oshpaz <b>', { mehnat: 3 }), row('D', '', { dm: { early: 1, total: 5 } })];
  const h = U.saFilterBar(R); assert.match(h, /<option value="oqituvchi">O‘qituvchi \(2\)<\/option>/); assert.match(h, /Oshpaz &lt;b&gt; \(1\)/); assert.equal((h.match(/<option/g) || []).length, 3 + 1 + U.SA_FST.length);
  const n = k => R.filter(U.SA_FST.find(x => x[0] === k)[2]).map(o => o.r.name).join('');
  assert.deepEqual(['abs', 'late', 'early', 'leave', 'ded', 'noded'].map(n), ['A', 'B', 'D', 'C', 'AD', 'BC']);
});

test('admin.html: faqat ko‘rinish — hisob, PDF va saqlash filtrga bog‘lanmagan', () => {
  assert.doesNotMatch(BLOCK, /setDoc|updateDoc|deleteDoc|addDoc|rpc\(|payrollCompute/, 'blok hech narsa yozmaydi va hisoblamaydi');
  assert.match(ADM, /printMonthReport\(mon, bodyRows, roster, workSet,/, 'PDF — to‘liq ro‘yxatdan');
  assert.match(ADM, /renderPayrollCard\(document\.getElementById\('pr-card'\), mon, C, loadMonth\)/);
  assert.match(ADM, /\$\{roster\.length\?saFilterBar\(bodyRows\):''\}/); assert.match(ADM, /<tr data-sai="\$\{i\}">/);
  const pay = cut('async function openSalaryPayout(', "$('#sp-do').onclick"); assert.match(pay, /spSearchWire\(payees\);\n  \$\('#sp-t'\)\.onchange=/); assert.match(pay, /<select id="sp-t"[^]*payees\.map/);
  assert.match(BLOCK, /sel\.selectedIndex=i; sel\.dispatchEvent\(new Event\('change'\)\)/, 'tanlash — ro‘yxatning o‘z hodisasi orqali');
});
