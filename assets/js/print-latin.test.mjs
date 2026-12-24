// print-latin.test.mjs — egasi, 2026-12-18: «Xujjatlar chop etilishda kirillcha yozilyabdi, barchasi lotin harflarida chop etilishi kerak».
//   node --test assets/js/print-latin.test.mjs
//   1) latinPrint — admin.html, index.html va ishga-qabul.html dagi PRINT-LATIN bloki (fayldan o'qiladi): o'zbek kirill → lotin (so'z
//      boshida «ye» / «s», ikki harfli tovushning katta-kichikligi, ў / ғ / ъ, aralash matn, lotin matn o'zgarmaydi, HTML belgilash
//      tegmaydi); uchala nusxa AYNAN bir xil matn va bir xil natija (korpus + tasodifiy satrlar).
//   2) Chop etish yo'llari: admin.html printHTML(), termal chek (printReceipt) va HR anketasi — doim lotin; index.html printDoc() va
//      ishga-qabul.html (yuborilgan anketa nusxasi) — o'zbekcha bo'lsa lotin, ruscha bo'lsa — o'z holicha. Chop etish «chiqish»lari
//      ro'yxati (document.write / srcdoc / print()) — yangi yo'l latinPrint'siz qo'shilsa, sinov yiqiladi.
//   3) fin-print.js BARCHA HTML shakllari (eksport qilingan *Html) va fin-cert.js certHtml: chop etish tili 'uz-latn' va lotin ma'lumot —
//      natijada birorta kirill harfi yo'q; kirill ma'lumot (tashkilot nomi «… МЧЖ», joy, ism, izoh, «Қ» blanka raqamlari) bilan —
//      latinPrint(natija) da kirill yo'q. Oylik to'plam XLSX varaqlari ham lotin (1C menyusi nomi — ataylab ruscha, u 1C dagi yozuv).
//   4) Standart til: fin-print / fin-cert / fin-words — til ko'rsatilmasa yoki noma'lum bo'lsa — o'zbek lotin; «⚙ Sozlamalar»da tanlov yo'q.
//   Ma'lumotlar to'qima.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as W from './fin-words.js';
import * as P from './fin-print.js';
import { certHtml } from './fin-cert.js';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const ADM = read('admin.html'), IDX = read('index.html'), QAB = read('ishga-qabul.html'), KAS = read('assets/js/fin-kassa.js');
const CYR = /[\u0400-\u04FF]/;
const blockOf = src => { const m = src.match(/\/\* PRINT-LATIN:BEGIN[\s\S]*?\/\* PRINT-LATIN:END \*\//); return m ? m[0] : ''; };
const BA = blockOf(ADM), BI = blockOf(IDX), BQ = blockOf(QAB);
const load = blk => { const c = vm.createContext({}); vm.runInContext(blk + '\n;this.__lp = latinPrint;', c); return c.__lp; };
const LA = BA ? load(BA) : null, LI = BI ? load(BI) : null, LQ = BQ ? load(BQ) : null;
const lp = s => LA(s);
// birinchi kirill harfi atrofidagi matn (xato xabari uchun)
const cyrAt = s => { const m = CYR.exec(s); return m ? JSON.stringify(s.slice(Math.max(0, m.index - 60), m.index + 40)) : ''; };
// HTML -> ko'rinadigan matn (teglar olib tashlanadi, bo'shliqlar bittaga keltiriladi)
const text = h => h.replace(/<style[\s\S]*?<\/style>/g, ' ').replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();

// ---------------------------------------------------------------- 1) latinPrint
test('PRINT-LATIN bloki: admin.html, index.html va ishga-qabul.html da bittadan, matni AYNAN bir xil', () => {
  assert.ok(BA, 'admin.html da PRINT-LATIN bloki yo‘q');
  assert.ok(BI, 'index.html da PRINT-LATIN bloki yo‘q');
  assert.ok(BQ, 'ishga-qabul.html da PRINT-LATIN bloki yo‘q');
  for (const src of [ADM, IDX, QAB]) assert.equal((src.match(/PRINT-LATIN:BEGIN/g) || []).length, 1);
  assert.equal(BI, BA, 'index.html nusxasi admin.html dagisi bilan bir xil bo‘lsin');
  assert.equal(BQ, BA, 'ishga-qabul.html nusxasi admin.html dagisi bilan bir xil bo‘lsin');
  assert.equal(typeof LA, 'function'); assert.equal(typeof LI, 'function'); assert.equal(typeof LQ, 'function');
});

const CASES = [
  // so'z boshida, unli / ъ / ь dan keyin «ye»; undosh dan keyin «e»
  ['Ер', 'Yer'], ['ер', 'yer'], ['ЕР', 'YER'], ['келди', 'keldi'], ['поезд', 'poyezd'], ['съезд', 's’yezd'], ['пьеса', 'pyesa'], ['ПЬЕСА', 'PYESA'],
  ['Евгений', 'Yevgeniy'], ['Чориев Ч.Ч.', 'Choriyev Ch.Ch.'], ['Тошкент ш.', 'Toshkent sh.'], ['Тошкент ш., Юнусобод т.', 'Toshkent sh., Yunusobod t.'],
  // ц: so'z boshida «s», aks holda «ts»
  ['Цирк', 'Sirk'], ['ЦИРК', 'SIRK'], ['акция', 'aktsiya'],
  // ikki harfli tovush: butun so'z katta harflarda — hammasi katta, aks holda faqat birinchisi; bitta harfli so'z (bosh harf) — «Ch.»
  ['Шаҳноза', 'Shahnoza'], ['ШАҲНОЗА', 'SHAHNOZA'], ['шаҳноза', 'shahnoza'], ['ШАРТНОМА', 'SHARTNOMA'], ['МЧЖ', 'MCHJ'], ['Ч-10', 'Ch-10'], ['Щука', 'Shuka'],
  ['Ёзма ариза', 'Yozma ariza'], ['ЁЗМА', 'YOZMA'], ['юз', 'yuz'], ['Юз', 'Yuz'], ['ЮЗ', 'YUZ'], ['Яна', 'Yana'], ['ЯНА', 'YANA'],
  // o‘ / g‘ (U+2018) va tutuq belgisi ’ (U+2019); ь tushib qoladi
  ['Ўқувчи', 'O‘quvchi'], ['ЎҚУВЧИ', 'O‘QUVCHI'], ['ғалаба', 'g‘alaba'], ['Ғалаба', 'G‘alaba'], ['маъмур', 'ma’mur'], ['МАЪМУР', 'MA’MUR'], ['Қатъий', 'Qat’iy'],
  ['ЎЗБЕКИСТОН РЕСПУБЛИКАСИ', 'O‘ZBEKISTON RESPUBLIKASI'], ['Миллий', 'Milliy'], ['ҳисоб', 'hisob'], ['Ҳ', 'H'], ['Хасан', 'Xasan'], ['Эсон', 'Eson'],
  ['мы', 'mi'], ['Іса', 'Isa'], ['ЎҲ-3', 'O‘H-3'], ['ҚТ-1', 'QT-1'], ['ИНВ-16', 'INV-16'], ['КО-4', 'KO-4'], ['М.Ў.', 'M.O‘.'],
  // aralash (lotin + kirill) va belgilar
  ['«SINOV MAKTAB» МЧЖ', '«SINOV MAKTAB» MCHJ'], ['Sinovчи', 'Sinovchi'], ['SINOV-Ч 12', 'SINOV-Ch 12'], ['КО-4 (1-nusxa)', 'KO-4 (1-nusxa)'],
  // HTML belgilash (teg, atribut, ob'ekt) tegmaydi
  ['<div class="ttl" title="Касса">КАССА &amp; Ч-1</div>', '<div class="ttl" title="Kassa">KASSA &amp; Ch-1</div>'], ['<b>Ер</b>&nbsp;Ёзма', '<b>Yer</b>&nbsp;Yozma'],
  // lotin matn — o'zgarishsiz
  ['O‘quvchi Ma’lumot «SINOV» 1 234=00 — № 7', 'O‘quvchi Ma’lumot «SINOV» 1 234=00 — № 7'], ['', ''],
];
test('latinPrint: o‘zbek kirill → lotin qoidalari (ye / s, katta-kichik harf, ў ғ ъ, aralash matn, belgilash)', () => {
  for (const [a, b] of CASES) { assert.equal(lp(a), b, a); assert.equal(LI(a), b, 'index.html: ' + a); assert.equal(LQ(a), b, 'ishga-qabul.html: ' + a); }
  assert.equal(lp(null), ''); assert.equal(lp(undefined), ''); assert.equal(lp(12), '12');
});

// tasodifiy satrlar: o'zbek va rus alifbosi (katta-kichik), lotin, raqam, belgilar va HTML belgilari
const ALPH = [...'абвгғдеёжзийкқлмнопрстуўфхҳцчшщъыьэюяі', ...'АБВГҒДЕЁЖЗИЙКҚЛМНОПРСТУЎФХҲЦЧШЩЪЫЬЭЮЯІ', ...'abcxyzABCXYZ0123456789', ...' .,;:-—«»<>/="&#№()\n\t'];
let seed = 20261218;
const rnd = n => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n; };
const randStr = () => Array.from({ length: 1 + rnd(40) }, () => ALPH[rnd(ALPH.length)]).join('');
test('latinPrint: uchala nusxa bir xil natija; kirill qolmaydi; boshqa belgilar o‘z joyida; qayta o‘girish — o‘sha natija (2000 tasodifiy satr)', () => {
  const strip = s => s.replace(/[A-Za-z\u0400-\u04FF‘’]/g, '');
  for (let i = 0; i < 2000; i++) {
    const s = randStr(), a = lp(s);
    assert.equal(LI(s), a, JSON.stringify(s));
    assert.equal(LQ(s), a, 'ishga-qabul.html: ' + JSON.stringify(s));
    assert.ok(!CYR.test(a), JSON.stringify([s, a]));
    assert.equal(strip(a), strip(s), JSON.stringify([s, a]));
    assert.equal(lp(a), a, 'idempotent: ' + JSON.stringify(s));
  }
});

// ---------------------------------------------------------------- 2) chop etish yo'llari
const sliceBetween = (src, a, b) => { const i = src.indexOf(a), j = src.indexOf(b, i + 1); assert.ok(i >= 0 && j > i, 'topilmadi: ' + a); return src.slice(i, j); };
test('admin.html printHTML(): hujjat iframe’ga lotin harflarida yoziladi', () => {
  const src = sliceBetween(ADM, 'function printHTML(html){', '\nfunction exportStudentsPDF(');
  const out = [];
  const doc = { createElement: () => ({ style: {}, remove() {}, contentWindow: { focus() {}, print() {}, document: { open() {}, write(h) { out.push(h); }, close() {} } } }), body: { appendChild() {} } };
  const c = vm.createContext({ document: doc, setTimeout: () => 0 });
  vm.runInContext(BA + '\n' + src + '\n;this.__p = printHTML;', c);
  c.__p('<!DOCTYPE html><html lang="uz"><head><title>КАССА КИТОБИ</title></head><body><b>«SINOV MAKTAB» МЧЖ</b> Тошкент ш. · Ёзма ариза</body></html>');
  assert.equal(out.length, 1);
  assert.equal(out[0], '<!DOCTYPE html><html lang="uz"><head><title>KASSA KITOBI</title></head><body><b>«SINOV MAKTAB» MCHJ</b> Toshkent sh. · Yozma ariza</body></html>');
});
test('admin.html termal chek (printReceipt): oynaga lotin harflarida yoziladi (kirillda yozilgan o‘quvchi ismi ham)', async () => {
  const src = sliceBetween(ADM, 'async function printReceipt(r){', '\n/* ---- Modal utils ---- */');
  const out = [];
  const win = { document: { write(h) { out.push(h); }, close() {} }, focus() {}, print() {} };
  const c = vm.createContext({ KASSA: { live: false }, loadReceiptCfg: async () => ({ width: 80, socialUrl: 'https://misol.test' }), qrDataUrl: async () => '',
    fmtSom: v => String(v) + ' so‘m', esc: s => String(s == null ? '' : s), tkDay: () => '2026-12-18', toast: () => {}, window: { open: () => win }, setTimeout: () => 0 });
  vm.runInContext(BA + '\n' + src + '\n;this.__r = printReceipt;', c);
  await c.__r({ kind: 'income', who: 'Синов Ўқувчи', amount: 100000, reason: 'To‘lov', period: '2026-12', method: 'Нақд', date: '2026-12-18' });
  assert.equal(out.length, 1);
  assert.ok(out[0].includes('Sinov O‘quvchi') && out[0].includes('Naqd') && out[0].includes('TO‘LOV CHEKI'), out[0].slice(0, 600));
  assert.ok(!CYR.test(out[0]), cyrAt(out[0]));
});
test('index.html printDoc(): o‘zbekcha kabinet — lotin; ruscha kabinet — o‘z holicha', () => {
  const src = sliceBetween(IDX, 'function printDoc(html){', '\n// Ota-ona kabinetidan RASMIY PROFILNI');
  const run = (lang, html) => {
    const out = [];
    const win = { document: { open() {}, write(h) { out.push(h); }, close() {} }, focus() {}, print() {} };
    const c = vm.createContext({ window: { open: () => win }, document: {}, setTimeout: () => 0, lang });
    vm.runInContext(BI + '\n' + src + '\n;this.__d = printDoc;', c);
    c.__d(html); return out[0];
  };
  const h = '<html><body>Синов Ўқувчи — 5-«А» синф</body></html>';
  assert.equal(run('uz', h), '<html><body>Sinov O‘quvchi — 5-«A» sinf</body></html>');
  assert.equal(run('ru', '<html><body>Справка — Синов</body></html>'), '<html><body>Справка — Синов</body></html>');
});
test('admin.html HR anketasi («Chop etish / PDF»): oynaga lotin harflarida yoziladi — nomzod kirillda / ruscha yozgan javoblar ham', () => {
  const app = sliceBetween(ADM, 'function hrAppHtml(r, forPrint){', '\nfunction hrTemplate(');
  const src = sliceBetween(ADM, "$('#hr-print').onclick=()=>{", "\n  $('#hr-save').onclick=");
  const out = [], btn = {};
  const win = { document: { write(h) { out.push(h); }, close() {} }, focus() {}, print() {} };
  const r = { _id: 'a1', app_no: 'HR-2026-0007', full_name: 'Sinov Nomzod', position_name: 'Kassir', department_name: 'Moliya bo‘limi', created_at: '2026-12-18T05:00:00Z', lang: 'ru',
    data: { personal: { full_name: 'Синов Номзод', dob: '1990-01-02', age: 36, address: 'Тошкент ш.' }, no_experience: true, references: [],
      education: [{ institution: 'Синов университети', level: 'Бакалавр', major: 'Иқтисод', year: '2012', status: 'тугатган' }],
      languages: [{ lang: 'Рус тили', level: 'Аъло' }], expect: { salary: '5 000 000', start: '2027-01-10', emp_status: 'Ишсиз' } },
    answers: [{ qid: 'Q_1', type: 'text', text: 'Работали ли вы в 1С?', answer: 'Да, три года', points_max: 2, points_manual: 1 }] };
  const c = vm.createContext({ window: { open: () => win }, toast: () => {}, setTimeout: () => 0, hrDT: () => '18.12.2026 10:00', pct: 75, r, $: () => btn,
    esc: s => String(s == null ? '' : s).replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch])) });
  vm.runInContext(BA + '\n' + app + '\n' + src, c);
  assert.equal(typeof btn.onclick, 'function'); btn.onclick();
  assert.equal(out.length, 1);
  const t = text(out[0]);
  assert.ok(!CYR.test(out[0]), cyrAt(out[0]));
  for (const s of ['Iqror Academy · HR-2026-0007', 'Sinov Nomzod', 'Toshkent sh.', '1. Sinov universiteti', 'Bakalavr, Iqtisod, 2012 (tugatgan)', 'Rus tili A’lo', 'Rabotali li vi v 1S?', 'Da, tri goda', 'Anketa tili Rus'])
    assert.ok(t.includes(s), s + '\n' + t);
});
test('ishga-qabul.html: yuborilgan anketa nusxasi chop etilganda (o‘zbekcha) — lotin, keyin ekran asl holiga qaytadi; ruscha — o‘z holicha', () => {
  const m = QAB.match(/\/\* ANKETA-PRINT:BEGIN \*\/[\s\S]*?\/\* ANKETA-PRINT:END \*\//);
  assert.ok(m, 'ANKETA-PRINT bloki yo‘q');
  assert.ok(/if\(act==='print'\)\{ window\.print\(\); return; \}/.test(QAB), '«Chop etish» tugmasi window.print() — beforeprint orqali');
  const H = '<div class="card"><div class="appno">HR-2026-0007</div><b>Манзил</b>: Тошкент ш., Юнусобод т. · Javob: Ҳа, 3 йил</div>';
  const run = (step, lang) => {
    const ev = {}, view = { innerHTML: H };
    const c = vm.createContext({ window: { addEventListener: (k, f) => { ev[k] = f; } }, view, S: { step, lang } });
    vm.runInContext(BQ + '\n' + m[0], c);
    ev.beforeprint(); const during = view.innerHTML; ev.beforeprint(); const twice = view.innerHTML; ev.afterprint();
    return { during, twice, after: view.innerHTML };
  };
  const uz = run('done', 'uz');
  assert.equal(uz.during, '<div class="card"><div class="appno">HR-2026-0007</div><b>Manzil</b>: Toshkent sh., Yunusobod t. · Javob: Ha, 3 yil</div>');
  assert.equal(uz.twice, uz.during, 'ikkinchi beforeprint — qayta o‘girmaydi');
  assert.equal(uz.after, H, 'afterprint — ekran asl holida');
  for (const [step, lang] of [['done', 'ru'], ['qs', 'uz'], ['review', 'uz']]) {
    const x = run(step, lang); assert.equal(x.during, H, step + '/' + lang); assert.equal(x.after, H, step + '/' + lang);
  }
});
test('chop etish chiqishlari ro‘yxati: har biri latinPrint orqali (yangi yo‘l qo‘shilsa — shu yerga va latinPrint’ga)', () => {
  const sinks = src => (src.match(/\.write\(|\.srcdoc\s*=|\.print\(\)/g) || []).length;
  // admin.html: printHTML (iframe: write + print), termal chek (write + print), HR anketasi (write + print)
  assert.equal(sinks(ADM), 6, 'admin.html: yangi chop etish chiqishi?');
  const ph = sliceBetween(ADM, 'function printHTML(html){', '\nfunction exportStudentsPDF(');
  assert.ok(/^function printHTML\(html\)\{\n  html=latinPrint\(html\);/.test(ph) && ph.includes('d.write(html)') && ph.includes('f.contentWindow.print()'));
  assert.equal((ADM.match(/w\.document\.write\(latinPrint\(/g) || []).length, 2, 'chek va HR anketasi — latinPrint(...)');
  // index.html: printDoc (oyna yoki iframe: write, srcdoc, 2 × print) — boshida o'zbekcha kabinet uchun latinPrint
  assert.equal(sinks(IDX), 4, 'index.html: yangi chop etish chiqishi?');
  const pd = sliceBetween(IDX, 'function printDoc(html){', '\n// Ota-ona kabinetidan RASMIY PROFILNI');
  assert.ok(pd.includes("if(lang!=='ru') html=latinPrint(html);") && pd.includes('w.document.write(html)') && pd.includes('f.srcdoc=html'));
  assert.ok(pd.indexOf("html=latinPrint(html)") < pd.indexOf('window.open('), 'latinPrint — oyna ochilishidan oldin');
  // ishga-qabul.html: faqat «Chop etish» tugmasi (window.print) — beforeprint / afterprint (ANKETA-PRINT)
  assert.equal(sinks(QAB), 1, 'ishga-qabul.html: yangi chop etish chiqishi?');
  // boshqa sahifa va modullarda chop etish chiqishi yo'q (hujjatlar admin.html printHTML orqali chop etiladi)
  for (const f of ['verify.html', 'haydovchi.html', 'assets/js/fin-kassa.js', 'assets/js/fin-print.js', 'assets/js/fin-cert.js'])
    assert.equal(sinks(read(f)), 0, f);
});

// ---------------------------------------------------------------- 3) shakllar: lotin va kirill ma'lumot bilan
const QR = 'data:image/gif;base64,R0lGODlhAQABAAAAACw=';
const DL = {   // lotin ma'lumot
  org: '«SINOV MAKTAB» MChJ', place: 'Toshkent sh.', dir: 'Sinov D.D.', acc: 'Sinov B.B.', dirT: 'Direktor', accT: 'Bosh buxgalter', kas: 'Sinov Kassir', kas2: 'Sinov Kassir Ikki',
  payer: 'Sinov Ota Onaevich', sup: 'Sinov Ta’minot MChJ', emp: 'Sinov O‘qituvchi', stu: 'Sinov Bola', basis: 'Hisob-faktura № 15', note: 'Izoh: sinov',
  reason: 'Xato summa', desk: 'Asosiy kassa', art: 'Ta’lim xizmati', comm: 'Direktor o‘rinbosari', paper: 'Q-0012, Q-0013', blanks: '0048–0050', pos: 'Zavxoz',
  cp: 'Sinov Zavod MChJ', bank: 'Sinov bank', rule: 'O‘quv haqi (naqd)',
};
const DC = {   // kirill ma'lumot (xodim kirillda yozgan)
  org: '«SINOV MAKTAB» МЧЖ', place: 'Тошкент ш.', dir: 'Синов Д.Д.', acc: 'Синов Б.Б.', dirT: 'Директор', accT: 'Бош бухгалтер', kas: 'Синов Кассир', kas2: 'Синов Кассир Икки',
  payer: 'Синов Ота Онаевич', sup: 'Синов Таъминот МЧЖ', emp: 'Синов Ўқитувчи', stu: 'Синов Бола', basis: 'Ҳисоб-фактура № 15', note: 'Изоҳ: синов',
  reason: 'Хато сумма', desk: 'Асосий касса', art: 'Таълим хизмати', comm: 'Директор ўринбосари', paper: 'Қ-0012, Қ-0013', blanks: '0048–0050', pos: 'Завхоз',
  cp: 'Синов Завод МЧЖ', bank: 'Синов банк', rule: 'Ўқув ҳақи (нақд)',
};
for (const [k, v] of Object.entries(DL)) assert.ok(!CYR.test(v), 'DL.' + k);

// Har shakl — barcha tarmoqlari (belgilar, bekor qilingan, kutilayotganlar, «Q» blankalari, qayta ishga tushirish farqi, INV-16 …) bilan
function render(D) {
  const org = { nameUz: D.org, nameRu: '', stir: '123456789', place: D.place, printLang: 'uz-latn', extra: {} };
  const signatories = [{ id: 's1', list: 1, uid: 'u_dir', title: D.dirT, fullName: D.dir, active: true }, { id: 's2', list: 2, uid: 'u_acc', title: D.accT, fullName: D.acc, active: true }];
  const names = { u_kas: D.kas, u_kas2: D.kas2, u_dir: D.dir, u_acc: D.acc, u_mm: D.acc };
  const rules = [{ op: 'in_tuition', nameUz: D.rule }, { op: 'in_bank', nameUz: D.rule }, { op: 'out_expense', nameUz: D.rule }, { op: 'out_bank', nameUz: D.rule }];
  const articles = [{ id: 'EX-32', nameUz: D.art }, { id: 'OP-18', nameUz: D.art }];
  const ctx = over => Object.assign({ org, signatories, names, rules, articles, isTest: false, mark: { mode: 'original' }, printedBy: D.kas, printedAt: '2027-01-04T05:11:00Z' }, over || {});
  const L = (debit, credit, amount, articleId, extra) => Object.assign({ debit, credit, amount, articleId, cash: true, analytics: {} }, extra || {});
  const ko1 = { id: 'cd_1', form: 'KO1', op: 'in_tuition', status: 'posted', no: 12, businessDay: '2027-01-04', amount: 2350000, partyType: 'student', partyId: 'IQS-0042',
    partyName: D.payer, basis: '', attachment: D.note, fiscalNo: '000123456789', late: true, capturedAt: '2027-01-03T11:30:00Z', postedBy: 'u_kas', postedAt: '2027-01-04T05:10:00Z',
    lines: [L('5010', '4010', 2000000, 'IN-01', { analytics: { studentId: 'IQS-0042', month: '2027-01' } }),
            L('6310', '4010', 150000, 'IN-01', { cash: false, analytics: { studentId: 'IQS-0042', month: '2027-01', kind: 'credit_applied' } }),
            L('5010', '6310', 350000, 'IN-01', { analytics: { studentId: 'IQS-0042', kind: 'overpay' } })] };
  const ko2 = { id: 'cd_2', form: 'KO2', op: 'out_expense', status: 'posted', no: 7, businessDay: '2027-01-04', amount: 1234567.89, partyType: 'counterparty', partyId: 'cp_1',
    partyName: D.sup, basis: D.basis, attachment: D.note, requestedBy: 'u_kas', approvedBy: 'u_acc', dirApprovedBy: 'u_dir', postedBy: 'u_kas', postedByName: D.kas, postedAt: '2027-01-04T07:00:00Z',
    lines: [L('9420', '5010', 1000000, 'EX-32'), L('9430', '5010', 234567.89, 'EX-20')] };
  const voidOf = d => Object.assign({}, d, { status: 'void', voidReason: D.reason, voidedBy: 'u_dir', voidedAt: '2027-01-04T09:00:00Z' });
  const marked = ctx({ isTest: true, mark: { mode: 'copy', replaced: true, draft: true } });
  const sys = (form, op, no) => ({ id: 'dx' + no, form, op, status: 'posted', no, businessDay: '2027-01-04', amount: 5000, isSystem: true, partyName: 'Kassa kamomadi',
    basis: 'Kassani sanash dalolatnomasi, 04.01.2027', postedAt: '2027-01-04T13:00:00Z', lines: [L(form === 'KO1' ? '5010' : '5910', form === 'KO1' ? '9390' : '5010', 5000, 'OP-22')] });
  const ofs = { id: 'kd_ofs', form: 'ACT', op: 'nc_offset', status: 'posted', no: 3, businessDay: '2027-01-04', amount: 100000, partyType: 'employee', partyId: 'teachers:t1',
    partyName: D.emp, attachment: 'Yozma ariza', note: D.note, basis: '', dirApprovedBy: 'u_dir', postedBy: 'u_dir',
    sourceSnapshot: { month: '2026-12', studentId: 'T-4', studentName: D.stu, requestDate: '2027-01-03' },
    lines: [L('6710', '4010', 50000, 'IN-01', { cash: false, analytics: { studentId: 'T-4', month: '2027-01' } }),
            L('6310', '4010', 50000, 'IN-01', { cash: false, analytics: { studentId: 'T-4', month: '2027-01', kind: 'credit_applied' } }),
            L('6710', '6310', 50000, 'IN-01', { cash: false, analytics: { studentId: 'T-4', kind: 'overpay' } })] };
  const adv = { id: 'kd_adv', form: 'ACT', op: 'nc_adv_report', status: 'posted', no: 5, businessDay: '2027-01-11', amount: 260000, partyType: 'employee', partyId: 'staff:s1',
    partyName: D.emp, attachment: 'Cheklar va hujjatlar: 2 ta', note: '', basis: 'Avans hisoboti 10.01.2027; ' + D.note, requestedBy: 'u_mm', approvedBy: 'u_acc', postedBy: 'u_acc',
    sourceSnapshot: { reportDate: '2027-01-10', openBefore: 250000, openAfter: 0, overspend: 10000 },
    lines: [L('1010', '4230', 250000, 'EX-20', { cash: false, note: D.note }), L('2010', '6970', 10000, 'EX-16', { cash: false, note: D.note, analytics: { kind: 'overspend' } })] };
  const dec = over => Object.assign({ id: 'kd_dec', form: 'ACT', op: 'nc_shortage_dec', status: 'posted', no: 2, businessDay: '2027-01-05', amount: 5000, partyType: 'employee',
    partyId: 'staff:s1', partyName: D.kas, basis: D.basis, note: D.note, decidedBy: 'u_dir', lines: [L('4730', '5910', 5000, 'OP-22', { cash: false })] }, over || {});
  const opn = over => Object.assign({ id: 'kd_op', form: 'ACT', op: 'nc_opening', status: 'posted', no: 1, businessDay: '2027-01-04', amount: 2000000, partyName: 'Boshlang‘ich qoldiq',
    basis: 'Kassani sanash dalolatnomasi (boshlang‘ich qoldiq)', lines: [L('5010', '0000', 2000000, 'OP-23')],
    commission: [{ title: D.comm, name: D.dir }, { title: '', name: D.acc }] }, over || {});
  const docs = [
    P.docHtml(ko1, ctx({ qr: QR }), W), P.docHtml(voidOf(ko1), marked, W), P.docHtml(Object.assign({}, ko1, { fiscalNo: null, fiscalExempt: true, late: false }), ctx(), W),
    P.docHtml(ko2, ctx(), W), P.docHtml(voidOf(ko2), marked, W), P.docHtml(Object.assign({}, ko2, { basis: '', noBasis: true, approvedBy: null }), ctx({ signatories: [] }), W),
    P.docHtml(Object.assign({}, ko2, { op: 'out_salary', partyType: 'employee', partyName: D.emp, sourceSnapshot: { month: '2026-12' } }), ctx(), W),
    P.docHtml(Object.assign({}, ko2, { op: 'out_refund', partyType: 'student', partyId: 'T-6', partyName: D.payer, basis: 'Qaytarish: o‘quvchi avansi — ' + D.reason + '; ariza 05.01.2027', attachment: 'Yozma ariza' }), ctx(), W),
    P.docHtml(Object.assign({}, ko1, { op: 'in_staff_return', partyType: 'employee', partyName: D.emp, basis: D.basis, sourceSnapshot: { month: '2026-12' } }), ctx(), W),
    P.docHtml(sys('KO2', 'out_shortage', 10), ctx(), W), P.docHtml(sys('KO1', 'in_surplus', 11), ctx(), W),
    P.docHtml(ofs, ctx(), W), P.docHtml(voidOf(ofs), marked, W), P.docHtml(adv, ctx(), W),
    P.docHtml(dec(), ctx(), W), P.docHtml(dec({ partyType: 'other', partyName: D.kas, lines: [L('9430', '5910', 5000, 'EX-45', { cash: false })] }), ctx(), W),
    P.docHtml(opn(), ctx(), W), P.docHtml(opn({ no: 4, sourceSnapshot: { kind: 'restart', prevDay: '2027-02-01' } }), ctx(), W),
  ];
  const journal = over => Object.assign({ ok: true, from: '2027-01-01', to: '2027-01-31', desk: { id: 'main', name: D.desk, isTest: true }, opening: 1000000, closing: 2150432.11,
    balanced: false, restartAdj: 35000, totals: { in: 2350000, nIn: 1, out: 1234567.89, nOut: 1, voids: 1, firstKo1: 12, lastKo1: 13, firstKo2: 7, lastKo2: 7 },
    docs: [ko1, Object.assign(voidOf(ko1), { id: 'cd_3', no: 13 }), ko2] }, over || {});
  const arr = (n, o) => Array.from({ length: n }, (_, i) => o[i + 1] || 0);
  const matrix = over => Object.assign({ ok: true, month: '2027-01', nDays: 31, desk: { id: 'main', name: D.desk, isTest: true }, opening: 1000000, closing: 1685000, balanced: false,
    restartAdj: 35000, in: 3100000, out: 2450000, transferIn: 2000000, transferOut: 1500000,
    rows: [{ form: 'KO1', articleId: 'IN-01', nameUz: D.art, transfer: false, byDay: arr(31, { 4: 600000 }), total: 600000 },
           { form: 'KO1', articleId: 'OP-01', nameUz: D.art, transfer: true, byDay: arr(31, { 8: 2000000 }), total: 2000000 },
           { form: 'KO2', articleId: null, nameUz: '', transfer: false, byDay: arr(31, { 4: 450000 }), total: 450000 }],
    dayIn: arr(31, { 4: 600000, 8: 2000000 }), dayOut: arr(31, { 4: 450000 }), dayBal: arr(31, { 4: 1150000 }), days: [{ day: '2027-01-04' }] }, over || {});
  // kassa kuni: 32 hujjat (2 varaq), kamomad, smena topshirishdagi ortiqcha, kutilayotgan yozuvlar va «Q» blankalari
  const bookDocs = [];
  for (let i = 1; i <= 24; i++) bookDocs.push(Object.assign({}, ko1, { id: 'k' + i, op: 'in_other', no: i, amount: 10000 * i, partyName: D.payer + ' ' + i, status: i === 5 ? 'void' : 'posted', voidReason: D.reason,
    postedAt: '2027-01-04T03:' + String(i).padStart(2, '0') + ':00Z', lines: [L('5010', '9390', 10000 * i, 'IN-06')] }));
  for (let i = 1; i <= 7; i++) bookDocs.push(Object.assign({}, ko2, { id: 'c' + i, no: i, amount: 5000 * i, partyName: D.sup + ' ' + i, postedAt: '2027-01-04T06:' + String(i).padStart(2, '0') + ':00Z', lines: [L('9420', '5010', 5000 * i, 'EX-32')] }));
  bookDocs.push(sys('KO2', 'out_shortage', 8), Object.assign(sys('KO1', 'in_surplus', 25), { id: 'dh', amount: 3000 }));
  const day = { id: 'cd_main_2027-01-04', desk: 'main', day: '2027-01-04', status: 'closed', opening: 1500000, receipts: 2950000, payouts: 145000, closing: 4305000, counted: 4300000,
    diff: -5000, diffDocId: 'dx8', pendingCount: 3, pendingSum: 715000, pendingRefs: [{ ref: 'a', amount: 10000 }, { ref: 'b', amount: 5000 }], paperCount: 2, paperSum: 700000,
    paperNos: D.paper, sheetFrom: 3, sheetTo: 4, sheetRows: 30, hash: 'ab12cd34ef567890aa', cashierUid: 'u_kas', cashierName: D.kas, closedBy: 'u_kas', verifiedBy: 'u_acc', verifiedByName: D.acc,
    z: { applies: true, needed: true, recorded: true, missing: false, no: 'Z-0104', cash: 990000, card: 150000, expCash: 1000000, nCash: 2, expCard: 150000, nCard: 1, ok: false, diffCash: -10000, diffCard: 0 } };
  const counts = [{ id: 'cc_1', kind: 'close', day: '2027-01-04', expected: 4305000, counted: 4300000, pendingSum: 715000, pendingRefs: day.pendingRefs, paperCount: 2, paperSum: 700000, paperNos: D.paper,
      diff: -5000, diffDocId: 'dx8', denoms: { 100000: 43 }, commission: [{ title: D.comm, name: D.dir }, { title: '', name: D.acc }], byUid: 'u_mm', cashierUid: 'u_kas', at: '2027-01-04T13:00:00Z',
      note: D.note, names: { u_kas: D.kas, u_mm: D.acc } },
    { id: 'cc_h', kind: 'handover', day: '2027-01-04', expected: 1000000, counted: 1003000, pendingSum: 0, diff: 3000, diffDocId: 'dh', fromUid: 'u_kas', toUid: 'u_kas2', byUid: 'u_kas',
      handoverId: 'ho_1', molChange: true, blanks: { count: 3, nos: D.blanks }, commission: [{ title: D.comm, name: D.dir }, { title: '', name: D.acc }], at: '2027-01-04T09:00:00Z' }];
  const book = { day, docs: bookDocs, counts, handovers: [{ id: 'ho_1', status: 'accepted', createdAt: '2027-01-04T08:45:00Z', acceptedAt: '2027-01-04T09:00:00Z' }],
    byParty: [{ form: 'KO1', partyType: 'student', partyId: 'IQS-0042', name: D.payer, ops: ['in_tuition'], count: 2, amount: 1000000 },
              { form: 'KO2', partyType: 'system', name: '', ops: ['out_shortage', 'in_surplus', 'out_expense'], count: 1, amount: 5000 },
              { form: 'KO2', partyType: 'counterparty', partyId: 'cp_1', name: D.sup, ops: ['out_expense'], count: 1, amount: 300000 }],
    byArticle: [{ form: 'KO1', articleId: 'IN-01', nameUz: D.art, debit: '5010', credit: '4010', amount: 1000000, transfer: false },
                { form: 'KO2', articleId: 'OP-02', nameUz: D.art, debit: '5710', credit: '5010', amount: 1500000, transfer: true }],
    transfers: { inCount: 1, inAmount: 1000000, outCount: 1, outAmount: 1500000 },
    channels: [{ provider: 'cash', count: 2, amount: 600000 }, { provider: 'uzum', count: 3, amount: 700000, rev: 1, revAmount: -200000 }],
    pending: { waiting: 1, waitingSum: 70000, toPay: 2, toPaySum: 150000 }, limit: { cashLimit: 3000000, set: true, exceeded: true } };
  const openDay = Object.assign({}, day, { status: 'open', receiptsLive: 2950000, payoutsLive: 145000, balance: 4305000, counted: null, diff: null, verifiedBy: null, sheetFrom: null,
    z: { applies: true, needed: true, recorded: true, missing: false, no: 'Z-1', cash: 500000, card: 0 } });
  const books = [P.bookHtml(book, ctx(), W), P.bookHtml(Object.assign({}, book, { day: openDay }), ctx({ isTest: true, mark: { mode: 'copy', replaced: true } }), W)];
  const cnt = [P.countHtml(counts[0], book, ctx(), W), P.countHtml(counts[1], book, ctx(), W),
    P.countHtml(Object.assign({}, counts[0], { id: 'cc_m', kind: 'monthly', diff: 0, diffDocId: null, blanks: { count: 0, nos: '' } }), book, ctx(), W),
    P.countHtml(Object.assign({}, counts[0], { id: 'cc_y', kind: 'yearly', blanks: { count: 3, nos: D.blanks } }), book, ctx({ isTest: true }), W),
    P.countHtml(Object.assign({}, counts[0], { id: 'cc_o', kind: 'opening', diff: 0 }), book, ctx(), W),
    P.countHtml(Object.assign({}, counts[0], { id: 'cc_s', kind: 'surprise', diff: 2000, diffDocId: 'dh' }), book, ctx(), W)];
  const reports = [P.reportHtml(book, ctx(), W), P.reportHtml(Object.assign({}, book, { day: openDay }), ctx({ isTest: true }), W),
    P.reportHtml(Object.assign({}, book, { day: Object.assign({}, day, { z: { applies: true, needed: true, recorded: true, missing: true, reason: D.reason, expCash: 1, nCash: 1, expCard: 0, nCard: 0 } }),
      limit: { set: false }, channels: [{ provider: 'cash', count: 1, amount: 1 }] }), ctx(), W),
    P.reportHtml(Object.assign({}, book, { day: Object.assign({}, day, { z: { applies: true, needed: true, recorded: false, expCash: 1, nCash: 1, expCard: 0, nCard: 0 } }), limit: { cashLimit: 9e9, set: true, exceeded: false } }), ctx(), W)];
  const st = over => Object.assign({ cp: { id: 'cp_1', kind: 'supplier', name: D.cp, stir: '000000101', account: '00000000000000000201', mfo: '00201', bankName: D.bank,
      contractNo: '7', contractDate: '2027-01-15', contractUntil: '2027-12-31', active: false }, chief: D.acc, from: '2027-01-01', to: '2027-01-31', masked: false,
    opening: { in: 0, out: 300000 }, totals: { in: 100000, out: 2000000, n: 3 }, closing: { in: 100000, out: 2300000 },
    rows: [{ day: '2027-01-05', src: 'cash', doc: 'KO-2 № 3', method: 'cash', op: 'out_expense', opName: D.rule, arts: ['EX-32'], text: D.note, in: 0, out: 500000 },
           { day: '2027-01-06', src: 'legacy', doc: '', method: 'bank', op: 'in_other', opName: D.rule, arts: ['IN-06'], text: '', in: 100000, out: 0 },
           { day: '2027-01-08', src: 'exp', doc: '№ 145', method: 'card', op: 'expense', opName: D.rule, arts: ['EX-11'], text: D.basis, in: 0, out: 1500000 }],
    articles: { 'EX-32': { uz: D.art }, 'IN-06': { uz: D.art }, 'EX-11': { uz: D.art } } }, over || {});
  const cps = [P.cpStatementHtml(st(), ctx({ isTest: true }), W), P.cpStatementHtml(st({ masked: true, cp: { id: 'cp_3', kind: 'person', contractNo: '', active: true }, rows: [] }), ctx(), W)];
  const fix = over => Object.assign({ id: 'fx_1', no: 1, year: 2027, actDay: '2027-02-10', status: 'approved', reason: D.reason, decisionNote: D.note, requestedByName: D.acc, decidedByName: D.dir,
    before: { partyType: 'counterparty', partyId: 'cp_1', partyName: D.sup, basis: D.basis, lines: [{ lineNo: 1, articleId: 'EX-32', debit: '9420', amount: 200000 }, { lineNo: 2, articleId: 'EX-32', debit: '9420', amount: 1 }] },
    after: { partyType: 'counterparty', partyId: 'cp_2', partyName: D.cp, basis: D.note, lines: [{ lineNo: 1, articleId: 'OP-18', debit: '0820', amount: 200000 }, { lineNo: 2, articleId: 'OP-18', debit: '9420', amount: 1 }] },
    doc: { no: 7, businessDay: '2027-01-04', amount: 200001, postedByName: D.kas } }, over || {});
  const fixes = [P.fixActHtml(fix(), ctx(), W), P.fixActHtml(fix({ status: 'pending', decisionNote: '', after: Object.assign({}, fix().before) }), ctx({ isTest: true }), W)];
  const card = { ok: true, today: '2027-02-05', party: { id: 'staff:s1', name: D.emp, left: true }, open: 35000, due: 20000,
    aging: [{ docId: 'a2', day: '2027-02-02', no: 7, amount: 40000, remaining: 35000, purposeArticle: 'EX-32', workDays: 5, overdue: true }],
    pending: { id: 'p1', amount: 30000, requestedBy: 'u_mm', requestedByName: D.acc },
    items: [{ id: 'a1', day: '2027-02-01', form: 'KO2', op: 'out_accountable', series: 'KO2', no: 5, amount: 50000, acc: 50000, due: 0, purposeArticle: 'EX-20' },
            { id: 'r1', day: '2027-02-01', form: 'ACT', op: 'nc_adv_report', series: 'ADV', no: 1, amount: 70000, acc: 50000, due: 20000 },
            { id: 'k1', day: '2027-02-03', form: 'KO1', op: 'in_acc_return', series: 'KO1', no: 3, amount: 5000, acc: 5000, due: 0 },
            { id: 'o1', day: '2027-02-04', form: 'KO2', op: 'out_overspend', series: 'KO2', no: 9, amount: 20000, acc: 0, due: 20000 }] };
  const cards = [P.accCardHtml(card, ctx(), W), P.accCardHtml({ today: '2027-02-05', party: { id: 'staff:s9', name: D.emp }, open: 0, due: 0, aging: [], items: [] }, ctx(), W)];
  const sheet = { ok: true, year: 2026, party: { id: 'staff:s1', code: 'IQX-1', name: D.emp, kind: 'staff', position: D.pos },
    rows: [{ id: 'pa', series: 'KO2', no: 1, day: '2026-09-15', month: '2026-09', kind: 'advance', amount: 500000 }, { id: 'pe', series: 'KO1', no: 1, day: '2026-09-20', month: '2026-09', kind: 'advanceReturn', amount: 50000 },
           { id: 'pb', series: 'KO2', no: 2, day: '2026-10-05', month: '2026-09', kind: 'salary', amount: 2000000 }, { id: 'pd', series: 'KO1', no: 2, day: '2026-10-07', month: '2026-09', kind: 'salaryReturn', amount: 100000 }],
    totals: { paid: 2500000, returned: 150000, net: 2350000 }, legacy: { n: 3, sum: 900000 } };
  const prLines = [{ personId: 'IQX-1', name: D.emp, gross: 3000000, deduction: 100000, subBonus: 0, advance: 500000, carryIn: 0, pit: 288000, payable: 2112000 }];
  const prSteps = [{ step: 'hr_send', byName: D.emp, at: '2027-01-04T05:00:00Z' }, { step: 'submit', byName: D.emp, at: '2027-01-04T06:00:00Z' }, { step: 'fin_ok', byName: D.emp, at: '2027-01-04T07:00:00Z' }, { step: 'approve', byName: D.emp, at: '2027-01-04T08:00:00Z' }];
  const prRun = { id: '2026-12', status: 'approved', version: 2, submittedAt: '2027-01-04T06:00:00Z' };
  const payrolls = [P.payrollHtml(prRun, prLines, Object.assign(ctx(), { steps: prSteps, mark: { mode: 'copy', validUntil: '2027-01-06' } }), W), P.payrollHtml(Object.assign({}, prRun, { status: 'returned' }), prLines, Object.assign(ctx(), { steps: prSteps.slice(0, 1), mark: { draft: true } }), W)];
  const sheets = [P.paySheetHtml(sheet, ctx(), W), P.paySheetHtml(Object.assign({}, sheet, { party: { id: 'teachers:t1', code: 'IQT-1', name: D.emp, kind: 'teacher' }, legacy: { n: 0 } }), ctx(), W)];
  const cover = over => Object.assign({ ok: true, desk: 'main', deskName: D.desk, isTest: false, year: 2026, yearEnded: true, firstDay: '2026-01-05', lastDay: '2026-12-30', days: 240, closedDays: 240,
    openDays: [], sheetFrom: 1, sheetTo: 252, sheets: 252, gaps: [], ko1: { first: 1, last: 3150, count: 3150 }, ko2: { first: 1, last: 812, count: 812 }, complete: true }, over || {});
  const covers = [P.coverHtml(cover(), ctx(), W), P.coverHtml(cover({ isTest: true, yearEnded: false, complete: false, openDays: ['2026-12-30'], gaps: ['2026-11-03'], closedDays: 0, sheets: 0, ko1: null, ko2: null }), ctx(), W)];
  return {
    docHtml: docs,
    journalHtml: [P.journalHtml(journal(), ctx(), W), P.journalHtml(journal({ docs: [], balanced: true, restartAdj: 0, desk: { id: 'main', name: D.desk }, totals: { in: 0, nIn: 0, out: 0, nOut: 0, voids: 0 } }), ctx(), W)],
    matrixHtml: [P.matrixHtml(matrix(), ctx(), W), P.matrixHtml(matrix({ rows: [], restartAdj: 0, balanced: true }), ctx(), W)],
    bookHtml: books, countHtml: cnt, reportHtml: reports, cpStatementHtml: cps, fixActHtml: fixes, accCardHtml: cards, paySheetHtml: sheets, payrollHtml: payrolls, coverHtml: covers,
    certHtml: certs(D),
    monthReportHtml: monthReports(D),
  };
}
// RP-23 (reliz 61): kassirning oylik hisoboti — barcha tarmoqlar (ogohlantirishlarning har turi, Z holatlari, ochiq kun, sinov, bo'sh oy)
function monthReports(D) {
  const org = { nameUz: D.org, nameRu: '', stir: '123456789', place: D.place, printLang: 'uz-latn' };
  const ctx = { org, signatories: [{ id: 's2', list: 2, fullName: D.acc, active: true }], printedBy: D.kas, printedAt: '2027-02-01T05:00:00Z' };
  const day = (d, st, o) => Object.assign({ id: 'cd_main_' + d, day: d, status: st, opening: 1000000, in: 500000, out: 200000, closing: 1300000, counted: 1300000, diff: 0, handoverDiff: 0,
    handoverDiffs: [], nIn: 2, nOut: 1, voids: 0, cashierName: D.kas, closedByName: D.kas, verifiedByName: D.acc, z: { applies: true, needed: true, recorded: true, ok: true, no: 'Z-1' } }, o || {});
  const days = [day('2027-01-04', 'verified', { diff: -5000, voids: 1 }), day('2027-01-05', 'closed', { handoverDiff: 3000, handoverDiffs: [3000], z: { applies: true, needed: true, recorded: true, ok: false, no: 'Z-2' } }),
    day('2027-01-06', 'closed', { z: { applies: true, needed: true, recorded: true, missing: true, reason: D.reason } }), day('2027-01-07', 'closed', { z: { applies: true, needed: true, recorded: false } }),
    day('2027-01-08', 'open', { counted: null, diff: null, z: { applies: false } })];
  const rep = over => Object.assign({ ok: true, month: '2027-01', from: '2027-01-01', to: '2027-01-31', ended: false, hasOpen: true, desk: { id: 'main', name: D.desk, isTest: true }, masked: false,
    opening: 1000000, closing: 2535000, restartAdj: 35000, balanced: false,
    totals: { in: 2500000, nIn: 10, out: 1000000, nOut: 5, voids: 1, firstKo1: 1, lastKo1: 11, firstKo2: 1, lastKo2: 5, transferIn: 1000000, transferOut: 500000, days: 5, closedDays: 3, verifiedDays: 1, openDays: 1, shortage: 5000, surplus: 3000 },
    days,
    byArticle: [{ form: 'KO1', articleId: 'IN-01', nameUz: D.art, transfer: false, count: 8, amount: 1500000 }, { form: 'KO1', articleId: 'OP-01', nameUz: D.art, transfer: true, count: 2, amount: 1000000 },
                { form: 'KO2', articleId: null, nameUz: '', transfer: false, count: 5, amount: 1000000 }],
    byOp: [{ form: 'KO1', op: 'in_tuition', nameUz: D.rule, count: 10, amount: 2500000 }, { form: 'KO2', op: 'out_expense', nameUz: D.rule, count: 5, amount: 1000000 }],
    warnings: [{ code: 'unclosed', level: 'bad', n: 1, days: ['2027-01-08'] }, { code: 'shortage', level: 'bad', n: 1, items: [{ day: '2027-01-04', kind: 'close', amount: 5000 }], sum: 5000 },
               { code: 'surplus', level: 'warn', n: 1, items: [{ day: '2027-01-05', kind: 'handover', amount: 3000 }], sum: 3000 }, { code: 'handover', level: 'bad', n: 1, days: ['2027-01-08'] },
               { code: 'unverified', level: 'warn', n: 3, days: ['2027-01-05', '2027-01-06', '2027-01-07'] }, { code: 'z', level: 'warn', n: 3, days: ['2027-01-05', '2027-01-06', '2027-01-07'] },
               { code: 'pending', level: 'warn', n: 1, days: ['2027-01-06'] }, { code: 'undecided', level: 'warn', n: 1, sum: 5000 }, { code: 'unbalanced', level: 'bad', n: 1 }, { code: 'future_code', level: 'warn', n: 2 }] }, over || {});
  return [P.monthReportHtml(rep(), ctx, W),
    P.monthReportHtml(rep({ ended: true, hasOpen: false, desk: { id: 'main', name: D.desk, isTest: false }, restartAdj: 0, balanced: true, warnings: [], byArticle: [], byOp: [], days: [],
      totals: { in: 0, nIn: 0, out: 0, nOut: 0, voids: 0 } }), Object.assign({}, ctx, { signatories: [] }), W),
    P.monthReportHtml(rep({ days: [days[0], day('2027-01-11', 'verified', { cashierName: D.kas2 })] }), ctx, W)];
}
function certs(D) {
  const org = { nameUz: D.org, nameRu: '', stir: '000000001', place: D.place, printLang: 'uz-latn' };
  const parent = o => Object.assign({ id: 'ct_1', kind: 'parent', no: 'OM-2027/0001', status: 'active', prints: 3, issuedDay: '2027-03-20', token: 'a'.repeat(32), org,
    data: { kind: 'parent', from: '2026-01-01', to: '2026-12-31', payer: D.payer, total: 550000, student: { name: D.stu, grade: 5, letter: 'A' },
      months: { '2026-09': 300000, '2026-10': 250000 }, rows: [{ kind: 'pay', amount: 300000 }, { kind: 'refund', amount: -50000 }, { kind: 'reattr', amount: 300000 }],
      orgPaid: { count: 1, amount: 400000 } } }, o || {});
  const emp = (d, o) => Object.assign({ id: 'ct_2', kind: 'employer', no: 'ID-2027/0001', status: 'active', prints: 1, issuedDay: '2027-03-20', token: 'b'.repeat(32), org,
    data: Object.assign({ kind: 'employer', from: '2027-01-01', to: '2027-02-28', party: { id: 'cpo', name: D.cp, stir: '000000201', contractNo: '7', contractDate: '2027-01-10' },
      students: [{ sid: 'st1', name: D.stu, grade: 5, letter: 'A', charged: 800000, paid: 700000, debt: 100000 }], charged: 800000, paid: 700000, total: 700000, diff: 100000, debt: 100000 }, d || {}) }, o || {});
  return [certHtml(parent(), { qr: QR, W }), certHtml(parent({ status: 'revoked' }), { W }), certHtml(parent({ status: 'replaced' }), { W }), certHtml(parent(), { W, isTest: true }),
    certHtml(emp(), { W, qr: QR }), certHtml(emp({ debt: 0 }), { W }), certHtml(emp({ debt: null, diff: 100000 }), { W }), certHtml(emp({ debt: null, diff: -20000 }), { W }),
    certHtml(emp({ debt: null, diff: 0 }), { W, isTest: true })];
}
const RL = render(DL), RC = render(DC);

test('fin-print.js: har eksport qilingan HTML shakli sinovda bor (yangi shakl qo‘shilsa — shu ro‘yxatga ham)', () => {
  const html = Object.keys(P).filter(k => /Html$/.test(k)).sort();
  assert.deepEqual(html, Object.keys(RL).filter(k => k !== 'certHtml').sort());
});
test('chop etish tili «uz-latn» va lotin ma’lumot: BARCHA shakllarda (fin-print, fin-cert) birorta kirill harfi yo‘q', () => {
  let n = 0;
  for (const [fn, list] of Object.entries(RL)) list.forEach((h, i) => { n++; assert.ok(h.length > 200, fn); assert.ok(!CYR.test(h), `${fn} #${i}: ${cyrAt(h)}`); });
  assert.ok(n >= 50, 'variantlar soni: ' + n);
  assert.equal(lp(RL.docHtml[0]), RL.docHtml[0], 'lotin hujjat latinPrint dan o‘zgarmay o‘tadi');
});
test('lotin shakllarda «Q» blankalari, «D-» texnik dalolatnoma, belgilar va seriyalar — lotin', () => {
  const cnt = text(RL.countHtml[0]), inv = text(RL.countHtml[1]), jr = text(RL.journalHtml[0]), k1v = text(RL.docHtml[1]);
  assert.ok(cnt.includes('«Q» blankalari — 2 ta (№ Q-0012, Q-0013)'), cnt);
  assert.ok(inv.includes('Qat’iy hisobdagi blankalar («Q» kvitansiyalari), foydalanilmagan: 3 ta (№ 0048–0050).'), inv);
  assert.ok(jr.includes('Qayta ishga tushirish farqi (texnik dalolatnoma «D-»): +35 000=00'), jr);
  for (const m of ['NUSXA', 'SINOV', 'ALMASHTIRILDI', 'QORALAMA', 'BEKOR QILINGAN', 'KIRIM KASSA ORDERI', 'PATTA']) assert.ok(k1v.includes(m), m);
});
test('kirill ma’lumot bilan: chop etish oqimi (latinPrint) natijasida kirill qolmaydi; ma’lumot lotinda chiqadi', () => {
  let n = 0;
  for (const [fn, list] of Object.entries(RC)) list.forEach((h, i) => {
    n++; const out = lp(h);
    assert.ok(!CYR.test(out), `${fn} #${i}: ${cyrAt(out)}`);
    assert.equal(LI(h), out, 'index.html nusxasi ham shunday');
  });
  assert.ok(n >= 50);
  assert.ok(RC.docHtml.every(h => CYR.test(h)), 'kirill ma’lumot haqiqatan bor (latinPrint gacha)');
  const k1 = text(lp(RC.docHtml[0]));
  for (const s of ['«SINOV MAKTAB» MCHJ', 'STIR: 123456789 · Toshkent sh.', 'Olindi: Sinov Ota Onayevich (o‘quvchi: IQS-0042)', 'Izoh: sinov']) assert.ok(k1.includes(s), s + '\n' + k1);
  const cnt = text(lp(RC.countHtml[0]));
  assert.ok(cnt.includes('Komissiya: Direktor o‘rinbosari — Sinov D.D.; Sinov B.B.') && cnt.includes('«Q» blankalari — 2 ta (№ Q-0012, Q-0013)'), cnt);
  const ko2 = text(lp(RC.docHtml[3]));
  assert.ok(ko2.includes('Berilsin: Sinov Ta’minot MCHJ') && ko2.includes('Rahbar Sinov D.D.') && ko2.includes('Asosi: Hisob-faktura № 15'), ko2);
});
test('oylik to‘plam XLSX varaqlari (uz): kirill yo‘q — faqat 1C menyusining asl (ruscha) nomi', () => {
  const pack = { month: '2027-01', from: '2027-01-01', to: '2027-01-31', masked: true, desk: { id: 'main', name: DL.desk },
    journal: { from: '2027-01-01', to: '2027-01-31', masked: true, restartAdj: 1000, balanced: false, totals: {}, docs: [{ form: 'KO1', no: 1, businessDay: '2027-01-04', op: 'in_other', amount: 1, status: 'void', partyType: 'student', partyId: 'T-1' }] },
    matrix: { month: '2027-01', nDays: 31, restartAdj: 1000, balanced: false, rows: [{ form: 'KO1', articleId: 'IN-01', nameUz: DL.art, transfer: true, byDay: [], total: 1 }] },
    days: [{ day: '2027-01-04', status: 'closed', z: { missing: true, reason: DL.reason } }], advances: [{ code: 'IQX-1', closing: -1 }],
    offsets: [{ day: '2027-01-04', no: 1, month: '2026-12', code: 'IQX-1', studentId: 'T-1', amount: 1 }], staffDiscounts: [{ employee: '', studentId: 'T-1', status: 'paid', base: 2, discount: 1, amount: 1 }],
    payroll: { status: 'approved', approvedAt: '2027-01-31T10:00:00Z', lines: [{ code: 'IQX-1', type: 'staff', payable: 1, paidCash: 2 }] },
    postings: [{ day: '2027-01-04', series: 'FIX', no: 1, op: 'fix', srcSeries: 'KO2', srcNo: 7, srcDay: '2027-01-04', debit: '0820', credit: '9420', amount: 1, partyType: 'counterparty' }] };
  const ONE_C = '«Загрузка данных из табличного документа»';
  for (const sh of P.packSheets(pack, { org: { nameUz: DL.org, printLang: 'uz-latn' } })) {
    const s = JSON.stringify(sh.rows).split(ONE_C).join('');
    assert.ok(!CYR.test(s), `${sh.name}: ${cyrAt(s)}`);
  }
});

// ---------------------------------------------------------------- 4) standart til va sozlamalar
test('standart til — o‘zbek lotin: til ko‘rsatilmasa yoki noma’lum bo‘lsa (fin-print, fin-cert, fin-words)', () => {
  const doc = { form: 'KO1', op: 'in_other', status: 'posted', no: 1, businessDay: '2027-01-04', amount: 5, partyName: 'Sinov', lines: [] };
  for (const org of [{}, { printLang: '' }, { printLang: 'xx' }]) {
    const h = P.docHtml(doc, { org }, W);
    assert.ok(h.includes('KIRIM KASSA ORDERI') && h.includes('Besh so‘m 00 tiyin') && h.includes('2027-yil 4-yanvar') && !CYR.test(h), cyrAt(h));
  }
  assert.ok(P.docHtml(doc, { lang: 'xx', org: {} }, W).includes('KIRIM KASSA ORDERI'));
  assert.equal(P.fixNo({ no: 3 }, {}), 'QT-3');
  const c = certHtml({ kind: 'parent', no: 'OM-2027/0001', org: { nameUz: 'Sinov maktabi' }, data: { kind: 'parent', from: '2026-01-01', to: '2026-12-31', total: 5, months: { '2026-01': 5 }, student: { name: 'Sinov' } } }, { W });
  assert.ok(c.includes('MA’LUMOTNOMA') && !CYR.test(c), cyrAt(c));
  assert.equal(W.sumWords(5), 'Besh so‘m 00 tiyin'); assert.equal(W.sumWords(5, 'en'), 'Besh so‘m 00 tiyin');
  assert.equal(W.countWords(12), 'o‘n ikki'); assert.equal(W.fmtDateLong('2027-01-04'), '2027-yil 4-yanvar');
  // boshqa tillar yo'li saqlanadi (eski hujjat nusxalari, sinovlar)
  assert.ok(P.docHtml(doc, { org: { printLang: 'uz-cyrl' } }, W).includes('КИРИМ КАССА ОРДЕРИ'));
  assert.ok(P.docHtml(doc, { org: { printLang: 'ru' } }, W).includes('ПРИХОДНЫЙ КАССОВЫЙ ОРДЕР'));
});
test('«⚙ Sozlamalar»: chop etish tili tanlanmaydi — o‘zbek lotin, saqlashda «uz-latn»; ekrandagi bosma belgilari lotinda', () => {
  assert.ok(!/id="kx-lang"[^>]*>\s*<option|<select id="kx-lang"/.test(KAS), 'til tanlovi olib tashlangan');
  assert.ok(KAS.includes('Chop etish tili:</b> O‘zbek (lotin) — barcha hujjatlar'));
  assert.match(KAS, /call\('fin_org_set', \{ p: \{[^}]*printLang: 'uz-latn',/);
  assert.ok(KAS.includes("'doc_print_info' : 'doc_print_mark'") && !KAS.includes('askReprint') && KAS.includes('«QORALAMA» belgisi bilan (tikilmaydi)'));
  assert.ok(!KAS.includes('«НУСХА» chop etish') && !KAS.includes('«ҚОРАЛАМА» belgisi bilan (tikilmaydi)'));
  assert.ok(ADM.includes('xodim «Oldim» qatoriga imzo qo‘yadi') && !ADM.includes('«Олдим»'));
});
