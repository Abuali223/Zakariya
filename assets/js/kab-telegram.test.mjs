// kab-telegram.test.mjs — R9-2 (audit 2026-12-17): kabinetdagi Telegram kartasi (index.html renderKabTelegram — fayldan o'qib, soxta DOM bilan).
//   node --test assets/js/kab-telegram.test.mjs
//   Server holati (telegram.sql app.tg_status_of): har bog'lanishda 'students' (hozir qamralgan farzandlar), 'mismatch' (kartadagi raqami
//   o'zgargan), 'uncovered' (hisobning Telegram xabari HECH QAYSI bog'lanish orqali bormaydigan farzandlari). Avval keyin qo'shilgan,
//   kartasida boshqa raqam turgan farzand bo'yicha ham karta «✅ Ulangan» ko'rsatardi va «Qaytadan ulash» taklif qilinmasdi.
//   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const IDX = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
const SRC = (() => { const a = IDX.indexOf('async function renderKabTelegram(){'); const b = a >= 0 ? IDX.indexOf('\n}\n', a) : -1; return a >= 0 && b > a ? IDX.slice(a, b + 2) : ''; })();
async function render(links, lang) {
  const box = { innerHTML: '' }, els = { '#kab-tg': box };
  const ctx = vm.createContext({
    lang: lang || 'uz', esc: s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])),
    $: s => { if (s === '#kab-tg') return box; if (!els[s] && box.innerHTML.includes(`id="${s.slice(1)}"`)) els[s] = { onclick: null, disabled: false, innerHTML: '' }; return els[s] || null; },
    window: { IqrorFB: { tgCall: async () => ({ ok: true, configured: true, links }) } }, confirm: () => false,
  });
  vm.runInContext(SRC + '\n;this.__r = renderKabTelegram;', ctx);
  await ctx.__r();
  return box.innerHTML.replace(/\s+/g, ' ');
}
const L = (o) => Object.assign({ id: 'L1', kind: 'parent', status: 'active', verifiedAt: '2026-09-01T00:00:00Z', students: [], mismatch: [], uncovered: [] }, o);

test('renderKabTelegram topildi (bitta)', () => {
  assert.ok(SRC.length > 0);
  assert.equal((IDX.match(/async function renderKabTelegram\(/g) || []).length, 1);
});

test('R9-2: kartasida boshqa raqam turgan farzand — «Telegram xabarlari kelmaydi» va «Qaytadan ulash»', async () => {
  const h = await render([L({ students: ['Aka', 'Uka'], uncovered: ['Singil'] })]);
  assert.match(h, /✅ Ulangan: <b>Aka, Uka<\/b>/);
  assert.match(h, /Telegram xabarlari kelmaydi: <b>Singil<\/b>/, 'qamralmagan farzand ko‘rsatildi');
  assert.match(h, /id="kab-tg-go"[^>]*>Qaytadan ulash</, '«Qaytadan ulash» tugmasi');
  assert.match(h, /id="kab-tg-off"/);
});

test('hamma farzand qamralgan — ogohlantirish va «Qaytadan ulash» yo‘q (avvalgidek)', async () => {
  const h = await render([L({ students: ['Aka', 'Uka'] })]);
  assert.doesNotMatch(h, /kelmaydi/);
  assert.doesNotMatch(h, /kab-tg-go/);
  assert.match(h, /id="kab-tg-off"/);
});

test('kartadagi raqami o‘zgargan farzand — eski qator; qamralmaganlar ro‘yxatida takrorlanmaydi', async () => {
  const h = await render([L({ students: ['Uka'], mismatch: ['Aka'], uncovered: ['Aka', 'Singil'] })]);
  assert.match(h, /Kartadagi raqami o‘zgargan: Aka/);
  assert.match(h, /Telegram xabarlari kelmaydi: <b>Singil<\/b>/);
  assert.doesNotMatch(h, /kelmaydi: <b>Aka/);
  assert.equal((h.match(/id="kab-tg-go"/g) || []).length, 1);
});

test('rus tilida ham', async () => {
  const h = await render([L({ students: ['Aka'], uncovered: ['Singil'] })], 'ru');
  assert.match(h, /Сообщения в Telegram не приходят по: <b>Singil<\/b>/);
  assert.match(h, /Подключить заново/);
});
