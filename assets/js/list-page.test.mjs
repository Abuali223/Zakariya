// list-page.test.mjs — katta ro'yxatlarni bo'lib ko'rsatish (Direktor tekshiruvi F2): admin.html LIST-PAGE bloki fayldan o'qib sinaladi.
//   node --test assets/js/list-page.test.mjs
//   «O'quvchilar» (331 qator, ~2 000 tugma) va «To'lovlar» (395 qator) — dastlab LIST_PAGE qator, sinf guruhi bo'linmaydi;
//   «Ko'proq ko'rsatish» / «Hammasini». Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const block = (() => { const a = ADM.indexOf('// LIST-PAGE:BEGIN'), b = ADM.indexOf('// LIST-PAGE:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const P = (() => { const ctx = vm.createContext({}); vm.runInContext(block + '\n;this.__p = { LIST_PAGE, listPageCut };', ctx); return ctx.__p; })();
const cut = (s, l) => { const r = P.listPageCut(s, l); return [r.groups, r.shown, r.rest].join('/'); };

test('blok bitta; «O‘quvchilar» va «To‘lovlar» shu chegaradan foydalanadi', () => {
  assert.ok(block.length > 0);
  assert.equal((ADM.match(/LIST-PAGE:BEGIN/g) || []).length, 1);
  assert.equal((ADM.match(/function listPageCut\(/g) || []).length, 1);
  assert.equal(P.LIST_PAGE, 120);
  assert.match(ADM, /let stuLimit=LIST_PAGE, stuSig=null;/);
  assert.match(ADM, /cut=listPageCut\(gkeys\.map\(k=>groups\[k\]\.list\.length\), stuLimit\);/);
  assert.match(ADM, /\$\('#cls-groups'\)\.innerHTML = payNote \+ archNote \+ gkeys\.slice\(0, cut\.groups\)\.map\(/);
  assert.match(ADM, /let pmLimit=LIST_PAGE, pmSig=null;/);
  assert.match(ADM, /const pmCut=listPageCut\(pmKeys\.map\(k=>byCls\[k\]\.rows\.length\), pmLimit\);/);
  assert.match(ADM, /const pmHide=gi=>gi>=pmCut\.groups\?` data-pmg="\$\{gi\}" style="display:none"`/, 'chegaradan keyingi guruhlar yashirin');
});

test('listPageCut: butun guruhlar chegaraga yetguncha; birinchi guruh har doim', () => {
  assert.equal(cut([30, 30, 30, 25, 20, 40], 120), '5/135/40', '115 < 120 — 5-guruh ham to‘liq olinadi');
  assert.equal(cut([30, 30, 30, 30, 20], 120), '4/120/20', 'aniq 120 — keyingi guruh olinmaydi');
  assert.equal(cut([200, 10], 120), '1/200/10', 'katta birinchi guruh bo‘linmaydi');
  assert.equal(cut([10, 10], 120), '2/20/0', 'hammasi sig‘adi — qolgan yo‘q');
  assert.equal(cut([30, 30, 30, 30, 20], 240), '5/140/0', '«Ko‘proq» — chegara ikki baravar');
});

test('listPageCut: «Hammasini» (Infinity), bo‘sh / noto‘g‘ri kirish', () => {
  assert.equal(cut([50, 60, 70], Infinity), '3/180/0');
  assert.equal(cut([50, 60, 70], null), '3/180/0', 'chegara yo‘q — hammasi');
  assert.equal(cut([], 120), '0/0/0');
  assert.equal(cut(null, 120), '0/0/0');
  assert.equal(cut([5, -3, 'x', 7, 4], 6), '4/12/4', 'manfiy / son emas — 0 qatorli guruh (chegaraga yetmaguncha olinadi)');
  assert.equal(cut(Array(395).fill(1), 120), '120/120/275', 'tekis ro‘yxat');
});
