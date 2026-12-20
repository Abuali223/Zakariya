// acad-year.test.mjs — o'quv yili chegarasi (egasi, 2026-12-20): «Sentyabr 2-sanasidan iyun 30-sanasiga qadar o'quv yili hisoblanadi;
//   maktab yil yakuni o'quv yiliga bog'liq». admin.html ACAD-YEAR bloki fayldan o'qib sinaladi; bazadagi app.acad_year_start /
//   app.acad_summer (migration/attendance-sync.sql) bilan bir xil chegara — matn bo'yicha solishtiriladi (SQL sinovi: test-acad-year.sql).
//   node --test assets/js/acad-year.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const read = p => readFileSync(new URL(p, import.meta.url), 'utf8');
const ADM = read('../../admin.html');
const SYNC = read('../../migration/attendance-sync.sql');
const TALIM = read('../../migration/audit-11-talim.sql');
const PERIOD = read('../../migration/fin-period.sql');
const KASSA = read('./fin-kassa.js');
const block = (() => { const a = ADM.indexOf('// ACAD-YEAR:BEGIN'), b = ADM.indexOf('// ACAD-YEAR:END'); return a >= 0 && b > a ? ADM.slice(a, b) : ''; })();
const load = today => {
  const ctx = vm.createContext({ tkDay: () => today });
  vm.runInContext(block + '\n;this.__a = { ACAD_FROM, ACAD_TO, ACAD_MONTHS, acadStartYear, acadSummer, academicYear, acadYearStartOf, acadYearEndOf, acadYearStart, acadYearLabel, gradDefaultDay };', ctx);
  return ctx.__a;
};
const A = load('2026-12-20');

test('blok bitta; chegaralar: 2-sentyabr – 30-iyun, 10 o‘quv oyi', () => {
  assert.ok(block.length > 0);
  assert.equal((ADM.match(/ACAD-YEAR:BEGIN/g) || []).length, 1);
  for (const n of ['academicYear', 'acadYearStart', 'acadStartYear', 'acadSummer', 'acadYearStartOf', 'acadYearEndOf', 'acadYearLabel', 'gradDefaultDay'])
    assert.equal((ADM.match(new RegExp(`function ${n}\\(`, 'g')) || []).length, 1, n);
  assert.equal(A.ACAD_FROM, '09-02'); assert.equal(A.ACAD_TO, '06-30'); assert.equal(A.ACAD_MONTHS, 10);
});

test('o‘quv yili: 1-sentyabr — hali yozgi ta’til (tugagan yil), 2-sentyabrdan yangi yil; 30-iyun — yil ichida', () => {
  const cases = [['2026-09-01', 2025], ['2026-09-02', 2026], ['2026-12-20', 2026], ['2027-01-15', 2026], ['2027-06-30', 2026],
    ['2027-07-01', 2026], ['2027-08-31', 2026], ['2027-09-01', 2026], ['2027-09-02', 2027]];
  for (const [d, y] of cases) assert.equal(A.acadStartYear(d), y, d);
  assert.ok(Number.isNaN(A.acadStartYear('')) && Number.isNaN(A.acadStartYear('2026-13')) && Number.isNaN(A.acadStartYear('x')));
  assert.equal(A.academicYear('2026-09-01'), '2025-2026');
  assert.equal(A.academicYear('2026-09-02'), '2026-2027');
  assert.equal(A.academicYear('2027-08-15'), '2026-2027', 'yozda — hozirgina tugagan yil (yakuniy baholar, bitiruv)');
  assert.equal(A.academicYear(), '2026-2027', 'sana berilmasa — Toshkent bugungi kuni (tkDay)');
  assert.equal(load('2027-09-01').academicYear(), '2026-2027');
  assert.equal(load('2027-09-02').academicYear(), '2027-2028');
});

test('yozgi ta’til: 1-iyul – 1-sentyabr', () => {
  for (const [d, v] of [['2027-06-30', false], ['2027-07-01', true], ['2027-08-31', true], ['2027-09-01', true], ['2027-09-02', false], ['2026-12-20', false], ['', false]])
    assert.equal(A.acadSummer(d), v, d || '(bo‘sh)');
});

test('yil boshi / oxiri, yorliq va bitiruvning standart sanasi', () => {
  assert.equal(A.acadYearStartOf('2026-2027'), '2026-09-02');
  assert.equal(A.acadYearEndOf('2026-2027'), '2027-06-30');
  assert.equal(A.acadYearStart(), '2026-09-02');
  assert.equal(A.acadYearLabel('2026-2027'), '2026–2027 o‘quv yili');
  assert.equal(A.acadYearLabel('2026-2027', true), '2026–2027 o‘quv yili (02.09.2026 – 30.06.2027)');
  assert.equal(A.gradDefaultDay('2026-12-20'), '2027-06-30', 'yil ichida — shu yilning 30-iyuni');
  assert.equal(A.gradDefaultDay('2027-06-30'), '2027-06-30');
  assert.equal(A.gradDefaultDay('2027-07-10'), '2027-06-30', 'yozda — hozirgina tugagan yilning 30-iyuni');
  assert.equal(A.gradDefaultDay('2027-09-05'), '2028-06-30');
});

test('foydalanish joylari: eski 1-sentyabr chegarasi qolmagan; bitiruv, baholar, xarakteristika, marketing', () => {
  assert.equal(/slice\(0,4\)\+'-09-01'/.test(ADM), false, "o'quv yili boshi '-09-01' qolmagan");
  assert.equal(/m>=9\?`\$\{y\}-\$\{y\+1\}`/.test(ADM), false, 'eski academicYear (1-sentyabr) yo‘q');
  assert.match(ADM, /const yStart=acadYearStartOf\(year\);/);
  assert.match(ADM, /const from = type==='summary' \? month\+'-01' : acadYearStartOf\(year\);/);
  assert.match(ADM, /const GD=gradDefaultDay\(TD\);/);
  assert.match(ADM, /<input type="date" id="gr-dt" value="\$\{GD\}"/);
  assert.match(ADM, /placeholder="masalan: \$\{esc\(acadYearLabel\(academicYear\(TD\)\)\)\} bitiruvchisi"/);
  assert.match(ADM, /const yearVal=avgFee\*ACAD_MONTHS;/);
  assert.match(ADM, /<div class="gr-year"[^>]*>\$\{esc\(acadYearLabel\(year, true\)\)\}<\/div>/);
});

test('baza bilan bir xil chegara: app.acad_year_start (902), app.acad_summer (701–901); class_rec_open — 2-sentyabr', () => {
  assert.match(SYNC, /create or replace function app\.acad_year_start\(p_day date\) returns int language sql immutable/);
  assert.match(SYNC, /extract\(month from p_day\)::int \* 100 \+ extract\(day from p_day\)::int >= 902 then 0 else 1/);
  assert.match(SYNC, /extract\(month from p_day\)::int \* 100 \+ extract\(day from p_day\)::int between 701 and 901/);
  assert.equal(Number(A.ACAD_FROM.replace('-', '')), 902, 'JS ACAD_FROM = SQL 902');
  assert.match(SYNC, /v_ay   text := app\.acad_year_key\(v_now::date\);/);
  assert.match(SYNC, /if not app\.acad_summer\(v_now::date\) then/);
  assert.equal(/extract\(month from v_now\) (>= 9|not in \(7, 8\))/.test(SYNC + TALIM), false, 'eski oy chegaralari qolmagan');
  assert.match(TALIM, /v_from := left\(p_period, 4\) \|\| '-09-02';/);
  assert.match(TALIM, /if v_py < app\.acad_year_start\(v_now::date\) then return false; end if;/);
  assert.match(TALIM, /v_ay  text := app\.acad_year_key\(v_now::date\);/);
  assert.match(TALIM, /v_yr  boolean := not app\.acad_summer\(v_now::date\);/);
});

test('davr surati: 30.06 — «O‘quv yili yakuni», 31.12 — «Moliyaviy yil yakuni»', () => {
  assert.match(PERIOD, /when to_char\(v_as, 'MM-DD'\) = '06-30' then 'school_year_end'/);
  assert.match(PERIOD, /v_kind := case when to_char\(v_as, 'MM-DD'\) = '12-31' then 'year_end'/);
  assert.match(KASSA, /const SNAP_KIND = \{ year_end: 'Moliyaviy yil yakuni \(31\.12\)', school_year_end: 'O‘quv yili yakuni \(30\.06\)', month_end: 'Oy yakuni', manual: 'Qo‘lda' \};/);
});
