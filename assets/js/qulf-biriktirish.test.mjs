// Yopilgan davrda tushgan to'lovni biriktirish (reliz 77): sahifa server javobidagi «late» ni aytadi; davrni yopish ogohlantirishi va reliz raqami.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const read = p => readFileSync(new URL(p, import.meta.url), 'utf8');
const ADM = read('../../admin.html'), SQL = read('../../migration/fin-period.sql');
const pick = re => { const m = ADM.match(re); assert.ok(m, String(re)); return m[0]; };

test('lateNote: yopilgan davr to‘lovi — biriktirilgan sana bilan; oddiy to‘lov va javobsiz holat — bo‘sh', () => {
  const ctx = vm.createContext({});
  vm.runInContext(pick(/function fmtDayUz\(d\)\{.*\}/) + '\n' + pick(/const lateNote=.*;/) + '\n;globalThis.f=lateNote;', ctx);
  assert.equal(ctx.f({ ok: true, late: '2027-01-12' }), ' (12.01.2027 sanasi bilan; yopilgan oy hisoboti o‘zgarmadi)');
  for (const r of [{ ok: true }, { dup: true }, null, undefined]) assert.equal(ctx.f(r), '');
});

test('biriktirish va bo‘lish xabarlari shu izoh bilan', () => {
  assert.ok(ADM.includes("toast('To‘lov biriktirildi ✓'+lateNote(r))"));
  assert.ok(ADM.includes("'To‘lov bo‘lib biriktirildi ✓'+lateNote(res))"));
});

test('davrni yopish ogohlantirishi: biriktirish keyin ham mumkin, tasdiq oynasi ajratadigan qism joyida', () => {
  const m = SQL.match(/raise exception '(O''quvchiga biriktirilmagan to''lovlar bor:[^\n]*)',\n/); assert.ok(m);
  const t = m[1].replaceAll("''", "'"), head = t.split(' Baribir yopish uchun')[0];
  assert.notEqual(head, t); assert.match(head, /davr yopilgandan keyin ham .*biriktirish mumkin, lekin qaytarib bo'lmaydi/); assert.doesNotMatch(t, /biriktirib ham/);
});
