// brand-latin.test.mjs — egasi, 2026-12-21 (reliz 62): hujjat va xabarlarda maktab nomi bitta — «Iqror Academy»; kassa ekranida kirill
//   qolmasin — server ishlamagan paytdagi qo'lda to'ldiriladigan zaxira blankalar belgisi lotin «Q» (avval kirillcha «Қ»).
//   Fayllar matn sifatida o'qib sinaladi (sahifa va server xabarlari); bazadagi funksiyalar — migration/test-print-latin.sql, D-bo'lim.
//   node --test assets/js/brand-latin.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';

const read = p => readFileSync(new URL(p, import.meta.url), 'utf8');
const KQ = String.fromCharCode(0x49A);   // kirillcha «Қ»
const CYR = /[\u0400-\u04FF]/;

// Foydalanuvchi ko'radigan sahifalar, xizmatlar va brauzer modullari (sinov fayllari emas).
const listJs = dir => readdirSync(new URL(dir, import.meta.url)).filter(f => /\.(js|cjs|mjs)$/.test(f) && !/\.test\./.test(f) && !f.startsWith('_')).map(f => dir + f);
const PAGES = ['../../admin.html', '../../index.html', '../../ishga-qabul.html', '../../verify.html', '../../oquv-platforma.html', '../../sw.js'];
const FILES = [...PAGES, ...listJs('./'), ...listJs('../../auth/'), ...listJs('../../payments/')];

test('maktab nomi: hech qayerda «IQRO Academy» / «Iqro Academy» yo‘q (domen iqroacademy.uz — o‘zgarmaydi)', () => {
  const bad = [];
  for (const f of FILES) {
    const t = read(f);
    for (const m of t.matchAll(/\b(?:Iqro|IQRO)\s*(?:Academy|ACADEMY|akademiya)/g)) bad.push(`${f}: ${m[0]}`);
  }
  assert.deepEqual(bad, []);
});

test('HR xabarlari, manzil va nomzod anketasi — «Iqror Academy»', () => {
  const ADM = read('../../admin.html'), FORM = read('../../ishga-qabul.html');
  const a = ADM.indexOf('const HR_ADDR'), b = ADM.indexOf('Sizga omad tilaymiz', a);
  assert.ok(a >= 0 && b > a, 'HR shablonlari topildi');
  const hr = ADM.slice(a, b);
  assert.equal((hr.match(/\(Iqror Academy\)/g) || []).length, 2, 'manzil (2 til)');
  assert.equal((hr.match(/Iqror Academy/g) || []).length, 8, 'manzil (2 til) va taklif / qabul / rad xabarlari (2 tildan)');
  assert.match(ADM, /<h1>Iqror Academy · \$\{esc\(r\.app_no/, 'HR anketasi bosmasi sarlavhasi');
  assert.match(FORM, /<title>Iqror Academy: ishga qabul anketasi<\/title>/);
  assert.match(FORM, /<\/span>IQROR ACADEMY<\/span>/, 'sahifa logotipi');
  assert.equal((FORM.match(/Iqror Academy/g) || []).length, 4, 'sarlavha, rozilik matni (2 til), bosma sarlavhasi');
});

test('Bosh kitob Excel eksporti: tashkilot nomi bo‘sh bo‘lsa — «Iqror Academy»', () => {
  const GL = read('./fin-gl.js');
  assert.equal((GL.match(/o(?:rg|\.org) \|\| 'Iqror Academy'/g) || []).length, 10);
});

test('kassa ekrani: kirill harf faqat izohlarda; «Q» blankalari', () => {
  const KAS = read('./fin-kassa.js');
  KAS.split('\n').forEach((l, i) => {
    const m = l.search(CYR); if (m < 0) return;
    const c = l.indexOf('//');
    assert.ok(c >= 0 && c < m, `fin-kassa.js:${i + 1} — kod / matnda kirill harf: ${l.trim().slice(0, 100)}`);
  });
  assert.ok(!KAS.includes('«' + KQ + '»') && !new RegExp(KQ + '-\\d').test(KAS));
  assert.ok((KAS.match(/«Q» blankalari/g) || []).length >= 15);
  assert.match(KAS, /placeholder="masalan: Q-0012, Q-0013"/);
});

test('server xabarlari va hisobvaraqlar rejasi: «Қ» o‘rniga «Q»', () => {
  for (const f of ['kassa-day.sql', 'fin-period.sql', 'kassa.sql', 'kassa-docs.sql', 'kassa-month.sql', 'kassa-pay.sql']) {
    const t = read('../../migration/' + f);
    assert.ok(!t.includes('«' + KQ + '»') && !new RegExp(KQ + '-\\d').test(t), f);
  }
  const DAY = read('../../migration/kassa-day.sql');
  assert.match(DAY, /raise exception '«Q» blankalari: soni, summasi va raqamlari birga kiritiladi'/);
  const SEED = read('../../migration/fin-seed.sql');
  assert.match(SEED, /\('006', 'Qat’iy hisobdagi blankalar', 'Бланки строгой отчетности', 'BT', '\{\}', '«Q» va kvitansiya daftarlari', 900\)/);
  assert.ok(SEED.includes(`update public.gl_accounts set note = '«Q» va kvitansiya daftarlari' where code = '006' and note = '«${KQ}» va kvitansiya daftarlari';`),
    'mavjud bazada eski seed izohi yangilanadi (foydalanuvchi izohiga tegilmaydi)');
});

test('bosma lug‘atlari: blanka belgisi har tilda «Q»', async () => {
  const P = read('./fin-print.js');
  assert.ok(!P.includes('«' + KQ + '»'), 'fin-print.js');
  assert.equal((P.match(/pendPaper: \(n, nos\) => `(?:«Q» бланкалари|«Q» blankalari|бланки «Q»)/g) || []).length, 3);
});

test('xodimlar uchun hujjatlar (shakllar, yo‘riqnomalar, ishga tushirish): «Q» blankalari, lotin belgilar', () => {
  for (const f of ['shakllar.md', 'yoriqnomalar.md', 'ishga-tushirish.md']) {
    const t = read('../../docs/moliya/' + f);
    assert.ok(!t.includes('«' + KQ + '»') && !new RegExp(KQ + '-\\d').test(t), f + ': «Қ»');
    for (const w of ['«НУСХА»', '«СИНОВ»', '«ҚОРАЛАМА»', '«БЕКОР ҚИЛИНГАН»', '«Д-»']) assert.ok(!t.includes(w), `${f}: ${w}`);
  }
  assert.match(read('../../docs/moliya/shakllar.md'), /## Sh-2\. «Q» blankasi \(ichki vaqtinchalik kvitansiya\) va jurnali/);
});
