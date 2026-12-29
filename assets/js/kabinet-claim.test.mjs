// kabinet-claim.test.mjs — ota-ona kabineti (index.html), audit 2026-11-18 mustaqil tekshiruv 2-raund (A7-01, A7-09):
//   1) Direktor tasdig'ini kutayotgan farzand bog'lanishi (kod ko'radigan xodim hisobi) kabinetda «⏳ Direktor tasdig'ini kutmoqda»
//      belgisi bilan ko'rinadi va × bilan bekor qilinadi — avval jim yo'qolar, kabinet «Farzandlaringiz 0» deb turardi. Farzand
//      ma'lumoti ochilmaydi (tugma o'chirilgan).
//   2) Telegram «Uzish» faqat kartada ko'rsatilgan bog'lanishni uzadi (linkId) — bitta oila hisobida ikki ota-onaning Telegrami bo'lsa,
//      ikkinchisi jim uzilmasin.
//   3) Ish hisobi (sotuvchi, buxgalter — sales-role.sql, claim_child rad etadi): kabinetda kod kiritish shakli o'rniga eslatma.
//   Funksiyalar index.html'dan o'qiladi (renderKabinet, renderKabTelegram), DOM — soxta. Ma'lumotlar to'qima.
//   node --test assets/js/kabinet-claim.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const IDX = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
// Yuqori darajadagi funksiya: «function nom(» / «async function nom(» qatoridan 0-ustundagi «}» gacha.
function fnSrc(name) {
  const L = IDX.split('\n'), i = L.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`));
  if (i < 0) return '';
  const out = [L[i]];
  for (let j = i + 1; j < L.length; j++) { out.push(L[j]); if (L[j].startsWith('}')) break; }
  return out.join('\n');
}
const KAB = fnSrc('renderKabinet'), TG = fnSrc('renderKabTelegram');

// Soxta element: innerHTML dagi data-* tugmalari querySelectorAll bilan topiladi (onclick'ni sinov chaqiradi).
function el() {
  const e = { innerHTML: '', style: {}, value: '', disabled: false, onclick: null, _btn: {} };
  e.querySelectorAll = sel => {
    const m = /^\[data-([a-z]+)\]$/.exec(sel); if (!m) return [];
    const key = m[1], re = new RegExp(`data-${key}="([^"]*)"`, 'g'), out = [];
    let x; while ((x = re.exec(e.innerHTML))) { const b = { dataset: { [key]: x[1] }, onclick: null }; out.push(b); (e._btn[key] = e._btn[key] || []).push(b); }
    return out;
  };
  return e;
}
function ctxFor({ childIds = [], pending = [], curator = [], rejected = [], add = { ok: false }, links = [], role = 'parent', phone } = {}) {
  const els = { '#kabinet-body': el(), '#kab-tg': el(), '#kab-tg-off': el(), '#kab-tg-out': el(), '#kab-msg': el(), '#kab-input': Object.assign(el(), { addEventListener() {} }), '#kab-code': el(), '#kab-add-btn': el() };
  const calls = { removed: [], tg: [] };
  const T = { uz: new Proxy({}, { get: (o, k) => (typeof k === 'string' ? k : undefined) }) };   // matn o'rniga kalit nomi
  const ctx = vm.createContext({
    T, lang: 'uz', esc: s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])),
    $: s => els[s] || null, confirm: () => true, findStudent: () => null, studentCardHTML: () => '', renderKabBus: () => {},
    window: {
      IqrorAuth: {
        getUser: () => ({ uid: 'U_SINOV' }), getRole: () => role, getChildIds: () => childIds.slice(), getActiveChild: () => childIds[0] || '',
        getPendingChildIds: () => pending.slice(), async removeChild(id) { calls.removed.push(id); pending = pending.filter(x => x !== id); },
        async setActiveChild() {}, async addChild() { return add; }, getCuratorChildIds: () => curator.slice(), getRejectedChildIds: () => rejected.slice(),
        ...(phone == null ? {} : { hasPhone: () => phone }),
      },
      IqrorFB: { async tgCall(name, body) { calls.tg.push([name, body]); return name === 'tg-link-status' ? { ok: true, configured: true, links } : { ok: true }; } },
    },
  });
  vm.runInContext(KAB + '\n' + TG + '\n;this.__k = renderKabinet; this.__t = renderKabTelegram;', ctx);
  return { ctx, els, calls };
}

test('index.html: renderKabinet / renderKabTelegram topildi, tarjimalar bor', () => {
  assert.ok(KAB.length > 0 && TG.length > 0);
  assert.ok(IDX.includes('kab_pending_chip:"Direktor tasdig‘ini kutmoqda"'), 'o‘zbekcha');
  assert.ok(IDX.includes('kab_pending_chip:"Ожидает подтверждения директора"'), 'ruscha');
  assert.ok(IDX.includes("getPendingChildIds: ()=>pendingChildIds.filter(x=>!childIds.includes(x)),"), 'IqrorAuth');
  assert.ok(IDX.includes("pend=rows.filter(x=>String(x.status||'')==='pending')"), 'loadChildIds kutilayotganlarni ham o‘qiydi');
  for (const k of ['kab_pending_cur', 'kab_pending_cur_chip', 'kab_pending_nocur', 'kab_rejected', 'kab_rejected_chip', 'kab_pending_cur_nop', 'kab_pending_nocur_nop', 'kab_rejected_nop']) assert.equal(IDX.split(k + ':"').length, 3, k + ': ikki tilda');
});

test('A7-01: faol farzandsiz, bitta kutilayotgan — belgi ko‘rinadi, ochilmaydi; × bekor qiladi', async () => {
  const { ctx, els, calls } = ctxFor({ pending: ['IQ-0009'] });
  ctx.__k();
  const h = els['#kabinet-body'].innerHTML;
  assert.match(h, /<b>IQ-0009<\/b><span>⏳ kab_pending_chip<\/span>/);
  assert.match(h, /<button class="kab-chip-main" type="button" disabled/, 'farzand ma’lumoti ochilmaydi');
  assert.match(h, /data-rm="IQ-0009"/);
  assert.ok(!/data-sel="IQ-0009"/.test(h), 'tanlab bo‘lmaydi');
  const rm = els['#kabinet-body']._btn.rm[0];
  await rm.onclick({ stopPropagation() {} });
  assert.deepEqual(calls.removed, ['IQ-0009']);
});

test('A7-01: faol farzand + kutilayotgan — ikkalasi bir qatorda, faoli tanlanadi, kutilayotgani o‘chirilgan', () => {
  const { ctx, els } = ctxFor({ childIds: ['IQ-0001'], pending: ['IQ-0009'] });
  ctx.__k();
  const h = els['#kabinet-body'].innerHTML;
  assert.match(h, /data-sel="IQ-0001"/);
  assert.match(h, /<b>IQ-0009<\/b><span>⏳ kab_pending_chip<\/span>/);
  assert.match(h, /<span class="kab-cnt">1<\/span>/, 'son — faol farzandlar');
});

test('Ish hisobi (sotuvchi, buxgalter): farzand qo‘shish shakli o‘rniga eslatma; ota-ona va rolsiz — shakl avvalgidek', () => {
  assert.ok(IDX.includes('kab_noclaim:"Bu ish hisobi — farzand biriktirilmaydi. Farzandingiz bo‘lsa, alohida ota-ona hisobidan foydalaning."'), 'o‘zbekcha');
  assert.ok(IDX.includes('kab_noclaim:"Это рабочая учётная запись — ребёнка привязать нельзя. Используйте отдельную родительскую учётную запись."'), 'ruscha');
  for (const role of ['sales', 'accountant']) {
    const { ctx, els } = ctxFor({ role });
    ctx.__k();
    const h = els['#kabinet-body'].innerHTML;
    assert.match(h, /kab_noclaim/, role + ': eslatma');
    assert.doesNotMatch(h, /id="kab-input"|id="kab-code"|id="kab-add-btn"/, role + ': kod kiritish shakli yo‘q');
  }
  for (const role of ['parent', null]) {
    const { ctx, els } = ctxFor({ role });
    ctx.__k();
    const h = els['#kabinet-body'].innerHTML;
    assert.match(h, /id="kab-input"/, String(role) + ': shakl bor');
    assert.doesNotMatch(h, /kab_noclaim/);
  }
});

test('A7-09: «Uzish» faqat kartadagi bog‘lanishni uzadi (linkId)', async () => {
  const links = [
    { id: 'L_OTA', kind: 'parent', status: 'active', students: ['IQ-0001'] },
    { id: 'L_ONA', kind: 'parent', status: 'active', students: ['IQ-0001'] },
    { id: 'L_STAFF', kind: 'staff', status: 'active' },
  ];
  const { ctx, els, calls } = ctxFor({ childIds: ['IQ-0001'], links });
  await ctx.__t();
  assert.match(els['#kab-tg'].innerHTML, /id="kab-tg-off"/);
  await els['#kab-tg-off'].onclick();
  const un = calls.tg.filter(c => c[0] === 'tg-unlink');
  assert.equal(un.length, 1);
  assert.deepEqual(JSON.parse(JSON.stringify(un[0][1])), { linkId: 'L_OTA' });
});

test('telefoni kartaga mos kelmagan hisob: sinf rahbari kutilayotgani va rad etilgani aniq aytiladi', async () => {
  const { ctx, els } = ctxFor({ pending: ['IQ-0007', 'IQ-0009'], curator: ['IQ-0007'], rejected: ['IQ-0008'] });
  ctx.__k();
  const h = els['#kabinet-body'].innerHTML;
  assert.match(h, /<b>IQ-0007<\/b><span>⏳ kab_pending_cur_chip<\/span>/);
  assert.match(h, /<b>IQ-0009<\/b><span>⏳ kab_pending_chip<\/span>/, 'Direktordagi so‘rov — avvalgidek');
  assert.match(h, /<b>IQ-0008<\/b><span[^>]*>✖ kab_rejected_chip<\/span>/); assert.match(h, /kab_rejected</); assert.match(h, /data-rm="IQ-0008"/);
  for (const [by, key] of [['curator', 'kab_pending_cur'], ['nocurator', 'kab_pending_nocur'], ['', 'kab_pending']]) {
    const A = ctxFor({ add: { ok: false, err: 'pending', by } }); A.ctx.__k();
    A.els['#kab-input'].value = 'IQ-0007'; A.els['#kab-code'].value = 'KOD'; await A.els['#kab-add-btn'].onclick();
    assert.equal(A.els['#kab-msg'].textContent, key, by || 'direktor');
  }
});

test('telefonsiz hisob (Google / email): «raqam mos kelmadi» emas, o‘z matni; telefonli hisobda — avvalgidek', async () => {
  for (const [phone, s] of [[false, '_nop'], [true, '']]) {
    const R = ctxFor({ rejected: ['IQ-0008'], phone }); R.ctx.__k();
    assert.ok(R.els['#kabinet-body'].innerHTML.includes(`>kab_rejected${s}</div>`), 'rad etilgan: ' + phone);
    for (const [by, key] of [['curator', 'kab_pending_cur' + s], ['nocurator', 'kab_pending_nocur' + s], ['', 'kab_pending']]) {
      const A = ctxFor({ add: { ok: false, err: 'pending', by }, phone }); A.ctx.__k();
      A.els['#kab-input'].value = 'IQ-0007'; A.els['#kab-code'].value = 'KOD'; await A.els['#kab-add-btn'].onclick();
      assert.equal(A.els['#kab-msg'].textContent, key, by + phone);
    }
  }
  const src = /hasPhone: \(\)=>(.+?),   \/\//.exec(IDX)[1], has = email => vm.runInNewContext(src, { currentUser: email === undefined ? null : { email } });
  assert.deepEqual(['998901234567@phone.iqroacademy.uz', 'ota@example.org', '998901234567@example.org', null, undefined].map(has), [true, false, false, false, false]);
});
