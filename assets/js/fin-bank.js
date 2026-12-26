// =====================================================================
// fin-bank.js — bank ko'chirmasini yuklash (moliya ish rejasi 3-bosqich, F3.2): hisob raqamlari, fayl (CSV / XLSX) o'qish, ustunlarni
//   aniqlash, oldindan ko'rish (yangi / takror / 2027 gacha qatorlar, qoldiq va zanjir tekshiruvi, qo'lda kiritilgan yozuvlar bilan
//   solishtirish, tavsiya etilgan statiya) va yuklash; F3.3 — qatorlarni moslashtirish va tasniflash ekrani (tavsiyani tasdiqlash,
//   qo'lda belgilash: statiya, kontragent, qo'lda kiritilgan yozuv, izoh; qatordan qoida) va tasniflash qoidalari.
//   admin.html («Buxgalteriya» → «🏦 Bank ko'chirmasi») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-bank.sql — fin_bank_state, fin_bank_account_save, fin_bank_import (p.dryRun — oldindan ko'rish), fin_bank_lines;
//           F3.3: fin_bank_line_set, fin_bank_confirm, fin_bank_auto, fin_bank_candidates, fin_bank_rules, fin_bank_rule_save.
//   Format — FD-36: bank-mijoz CSV / XLSX (hujjat №, STIR, hisob raqami). Bankning aniq formati hali yo'q (F0.8 namunasi), shuning uchun
//   sarlavha qatori o'zbekcha / ruscha nomlar bo'yicha topiladi, topilmasa yoki xato bo'lsa — ustunlarni qo'lda tanlash (RK-21).
//   Fayl faqat brauzerda o'qiladi; serverga tayyor qatorlar va fayl xeshi (SHA-256) boradi — fayl o'zi saqlanmaydi.
//   Faqat mavjud komponentlar (.modal-*, .btn, .chip, .tablewrap) — yangi CSS yo'q.
//   F3.4: «🚚 Yo'ldagi pul (5710)» tugmasi (o.transit — server relizi 31+) assets/js/fin-transit.js ni ochadi.
//   F3.5: hisob turi — bank hisobi yoki korporativ karta (5530 / 4230, karta egasi — xodim); karta qatoriga faqat OP-06 / OP-04 / EX-40
//   (kirimda OP-04 / OP-06) beriladi va undan qoida qilinmaydi; «💳 Korporativ karta» tugmasi (o.card — server relizi 32+)
//   assets/js/fin-card.js ni ochadi.
//   F3.6: «🔁 Click / Uzum solishtirish» tugmasi (o.recon — server relizi 33+) assets/js/fin-recon.js ni ochadi; readFile eksport qilinadi.
//   Kirish:  openBank(ctx, o) — o: { today, transit, card, recon }
//            Sof funksiyalar (fin-bank.test.mjs): decodeBytes, splitCsv, parseNum, parseDay, normHead, detectHeader, findBalances,
//            findAccount, buildLines, checkBalance, bankPayload, fmtAcc, BANK_FIELDS; F3.3: artFits, noteMissing, lineStats, filterLines,
//            confirmable, canMakeRule, normText, splitWords, ruleCond, rulePayload, linePayload, SRC_LABEL, STATE_LABEL;
//            F3.5: CARD_ARTS, cardArtOk, accountPayload, KIND_LABEL.
//            Audit 2026-12-15 (A6): numAmbiguous, accountWarn, confirmPayload, linkArticle. F1 — oldindan ko'rishda «bu fayl yuklangan»
//            va «ehtimol takror» qatorlar (yuklash faqat ongli belgi bilan), «Oxirgi yuklashlar»da «↩ Bekor qilish» (fin_bank_import_undo);
//            F2 — debet / kredit ustunlari qo'shimchali nomlari bilan, ikki ma'noli summa ustuni — «Ustunlar» ochiladi; F5 — yozuv
//            tanlansa statiya yozuvdan; F9 — hisob raqami aniq topilmasa ogohlantirish; F10 — summa ko'rinishlari, storno, ikki ma'noli
//            summa belgisi; F11 — tasdiqlash versiya bilan.
//            Sinov 2026-12-15 (haqiqiy bank-mijoz eksporti): unExcel — Excel matn o'rami «="01.12.2026"» olib tashlanadi; ikki tomonli
//            ko'chirma (Счет ДТ / Счет КТ, Отправитель / Получатель, bitta «Сумма») — yo'nalish va tomon qatorda o'z hisob raqamimiz
//            qaysi tomonda turganidan aniqlanadi (ownAccount); «Номер» — hujjat №; fayl ichida aynan bir xil qatorlar — twin belgisi
//            (oldindan ko'rishda ogohlantirish, sukut bo'yicha yuklanmaydi).
//            Qayta audit 2026-12-17: R1b-2 — ikki tomonli ko'chirma lotincha «Dt / Kt» («debet / kredit») sarlavhalari bilan ham; bitta
//            ishorasiz summa ustuni va tomon ustunlari yo'q bo'lsa yo'nalish taxmin qilinmaydi (unsignedAmount — foydalanuvchi tanlaydi;
//            oldin hammasi «kirim» bo'lib yuklanardi); tomon hisob raqami tanlangan hisobning o'zi — qator belgilanadi (selfParty);
//            R1b-3 — summa oldidagi «+»; R5-4 — qator «↩ Qaytarish» yozuviga bog'lanadi (refund); R5-5 — bank hisobi qatoriga OP-06 / OP-07
//            (hisobdor) tanlanmaydi (ACC_ARTS, lineArtOk).
// =====================================================================

let C = null;
let O = {};
let ST = null;                                   // fin_bank_state javobi
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;width:100%;background:#fff';
const CHK = 'width:auto;flex:none;padding:0;margin:2px 0 0';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const errText = e => String((e && (e.message || e.code)) || e || 'xato');
const hint = e => String((e && e.hint) || '');
const som = v => { const n = Math.round(num(v) * 100) / 100, a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : '') + ' so‘m'; };
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const isDay = s => /^\d{4}-\d{2}-\d{2}$/.test(String(s || ''));
const lbl = (t, inner, extra) => `<label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;margin-top:8px${extra || ''}">${t}${inner}</label>`;
const opt = (v, t, sel) => `<option value="${esc(v)}"${String(v) === String(sel) ? ' selected' : ''}>${esc(t)}</option>`;
const chip = (t, fg, bg) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(t)}</span>`;
const tkd = ts => { try { return ts ? new Date(ts).toLocaleString('ru-RU', { timeZone: 'Asia/Tashkent', dateStyle: 'short', timeStyle: 'short' }) : ''; } catch (_) { return ''; } };
const digits = s => String(s == null ? '' : s).replace(/\D+/g, '');

// ---------------------------------------------------------------- sof funksiyalar
export const fmtAcc = s => { const d = digits(s); return /^\d{20}$/.test(d) ? d.replace(/^(\d{5})(\d{3})(\d)(\d{8})(\d{3})$/, '$1 $2 $3 $4 $5') : String(s || ''); };

// Fayl baytlari → matn: UTF-8 (BOM bilan ham), bo'lmasa Windows-1251 (eski bank-mijoz eksportlari).
export function decodeBytes(u8) {
  const b = u8 instanceof Uint8Array ? u8 : new Uint8Array(u8 || []);
  try { return new TextDecoder('utf-8', { fatal: true }).decode(b).replace(/^﻿/, ''); }
  catch (_) { return new TextDecoder('windows-1251').decode(b); }
}

// CSV → qatorlar. Ajratgich — birinchi qatorlarda eng ko'p uchragani (; , tab); qo'shtirnoq ichidagi ajratgich va yangi qator — matn.
export function splitCsv(text) {
  const t = String(text || '').replace(/^﻿/, '');
  const head = t.split(/\r?\n/).slice(0, 30).join('\n');
  const cnt = ch => head.split(ch).length - 1;
  const d = [';', '\t', ','].reduce((a, c) => (cnt(c) > cnt(a) ? c : a), ';');
  const rows = []; let row = [], cell = '', q = false;
  for (let i = 0; i < t.length; i++) {
    const ch = t[i];
    if (q) {
      if (ch === '"') { if (t[i + 1] === '"') { cell += '"'; i++; } else q = false; }
      else cell += ch;
    } else if (ch === '"' && cell === '') q = true;
    else if (ch === d) { row.push(cell); cell = ''; }
    else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && t[i + 1] === '\n') i++;
      row.push(cell); rows.push(row); row = []; cell = '';
    } else cell += ch;
  }
  if (cell !== '' || row.length) { row.push(cell); rows.push(row); }
  return rows.map(r => r.map(unExcel)).filter(r => r.some(c => String(c).trim() !== ''));
}
// Excel matn o'rami: bank-mijoz har katakni «="01.12.2026"» ko'rinishida yozadi (Excel sanani / uzun raqamni o'zgartirmasligi uchun).
//   CSV qo'shtirnog'i ochilgandan keyin qolgan «="…"» → ichidagi matn (ichki «""» → «"»); boshqa katak o'zgarmaydi.
export const unExcel = s => { const m = /^\s*="([\s\S]*)"\s*$/.exec(String(s == null ? '' : s)); return m ? m[1].replace(/""/g, '"') : s; };

// Summa: «1 234 567,89», «1,234,567.89», «1.234.567,89», «1.234.567», «1234567.89», «(100)», «-100», «5 000-», bo'linmas bo'shliq.
//   Bo'sh / «-» → null. Audit 2026-12-15 (F10): nuqta ham minglik ajratgich («1.234.567» oldin null — qator «summa yo'q» bo'lib tushardi);
//   oxiridagi minus (storno); bitta ajratgich va 3 raqam («1,234» / «1.234») — pulda 3 xonali tiyin yo'q, shuning uchun minglik (1234;
//   oldin «1,234» → 1,23 edi), lekin ikki ma'noli — numAmbiguous oldindan ko'rishda belgilaydi.
export function parseNum(v) {
  if (typeof v === 'number') return Number.isFinite(v) ? Math.round(v * 100) / 100 : null;
  let s = String(v == null ? '' : v).replace(/[\s  ']/g, '').replace(/(so['‘’]?m|сум|uzs)$/i, '');
  if (s === '' || s === '-' || s === '—' || s === '−') return null;
  let neg = false;
  if (/^\(.*\)$/.test(s)) { neg = true; s = s.slice(1, -1); }
  if (/^\+/.test(s)) s = s.slice(1);                        // audit 2026-12-17 (R1b-3): «+1 500 000,00» — kirim (oldin null edi)
  else if (/^[-−]/.test(s)) { neg = true; s = s.slice(1); }
  else if (/\d[-−]$/.test(s)) { neg = true; s = s.slice(0, -1); }
  const lc = s.lastIndexOf(','), ld = s.lastIndexOf('.');
  if (lc >= 0 && ld >= 0) s = lc > ld ? s.replace(/\./g, '').replace(',', '.') : s.replace(/,/g, '');
  else if (lc >= 0) s = /^[1-9]\d{0,2}(,\d{3})+$/.test(s) ? s.replace(/,/g, '') : s.replace(',', '.');
  else if (ld >= 0 && /^[1-9]\d{0,2}(\.\d{3})+$/.test(s)) s = s.replace(/\./g, '');
  if (!/^\d+(\.\d+)?$/.test(s)) return null;
  const n = Math.round(parseFloat(s) * 100) / 100;
  return neg ? -n : n;
}
// Audit 2026-12-15 (F10): summa matni ikki ma'nolimi — bitta ajratgichdan keyin 3 va undan ko'p raqam («1,234», «1.234», «1234.567»):
//   minglikmi yoki kasrmi aniq emas (yoki 3 xonali tiyin) — oldindan ko'rishda ogohlantiriladi, jim taxmin qilinmaydi.
export function numAmbiguous(v) {
  if (typeof v === 'number') return false;
  const s = String(v == null ? '' : v).replace(/[\s  ']/g, '').replace(/(so['‘’]?m|сум|uzs)$/i, '')
    .replace(/^\((.*)\)$/, '$1').replace(/^[-−+]|[-−]$/g, '');   // R1b-3: «+» ham
  return /^\d+[.,]\d{3,}$/.test(s);
}

// Sana: «31.01.2027», «31.01.27», «31/01/2027», «2027-01-31», «31.01.2027 10:15», Excel seriya raqami, Date. Noto'g'ri → ''.
export function parseDay(v) {
  const iso = (y, m, d) => { const dt = new Date(Date.UTC(y, m - 1, d));
    return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d ? dt.toISOString().slice(0, 10) : ''; };
  if (v instanceof Date && !isNaN(v)) return iso(v.getFullYear(), v.getMonth() + 1, v.getDate());
  if (typeof v === 'number') { if (v > 20000 && v < 80000) { const dt = new Date(Date.UTC(1899, 11, 30) + Math.floor(v) * 864e5); return dt.toISOString().slice(0, 10); } return ''; }
  const s = String(v == null ? '' : v).trim();
  let m = s.match(/^(\d{4})-(\d{2})-(\d{2})(?:[T\s].*)?$/);
  if (m) return iso(+m[1], +m[2], +m[3]);
  m = s.match(/^(\d{1,2})[./-](\d{1,2})[./-](\d{2}|\d{4})(?:\s.*)?$/);
  if (m) { const y = m[3].length === 2 ? 2000 + +m[3] : +m[3]; return iso(y, +m[2], +m[1]); }
  return '';
}

// Sarlavha matnini solishtirish uchun: kichik harf, apostrof turlari, ё → е, bo'shliqlar bitta, nuqta va ikki nuqta olib tashlanadi.
export const normHead = s => String(s == null ? '' : s).toLowerCase().replace(/[‘’ʻʼ`´]/g, "'").replace(/ё/g, 'е')
  .replace(/[.:]/g, ' ').replace(/\s+/g, ' ').trim();

// Ko'chirma ustunlari va ularning nomlari (o'zbekcha, ruscha). Tartib muhim: aniqrog'i oldin («наименование банка» — tomon nomi emas).
export const BANK_FIELDS = [
  { k: 'day', t: 'Sana', req: true, syn: ['дата документа', 'дата операции', 'дата проводки', 'дата', 'sana', 'date'] },
  { k: 'docNo', t: 'Hujjat №', ex: ['номер', 'raqam'], syn: ['номер документа', '№ документа', '№ док', 'номер док', 'док №', 'n док', 'hujjat raqami', 'hujjat №', 'hujjat', '№'] },
  { k: 'partyMfo', t: 'Tomon MFO', syn: ['мфо банка корреспондента', 'мфо корреспондента', 'мфо', 'mfo'] },
  { k: 'partyStir', t: 'Tomon STIR', syn: ['инн корреспондента', 'инн', 'stir', 'inn'] },
  { k: 'partyAccount', t: 'Tomon hisob raqami', syn: ['счет корреспондента', 'расчетный счет', 'счет', 'р/с', 'hisob raqami', 'hisob'] },
  { k: 'partyName', t: 'Tomon nomi', syn: ['наименование корреспондента', 'корреспондент', 'получатель / плательщик', 'плательщик / получатель', 'наименование',
      'получатель', 'плательщик', 'kontragent', "qabul qiluvchi", "to'lovchi", 'nomi', 'tomon'] },
  // Ikki tomonli ko'chirma (to'lovchi — Дт, oluvchi — Кт): nomlar bilan emas, detectHeader dagi sideKey bilan topiladi va faqat ikkala
  //   tomonning hisob raqami ustuni bo'lsa ishlatiladi (bitta «Получатель» ustuni — oddiy tomon nomi bo'lib qoladi).
  { k: 'payerAccount', t: 'To‘lovchi hisob raqami (Дт)', side: true, syn: [] },
  { k: 'payerMfo', t: 'To‘lovchi MFO (Дт)', side: true, syn: [] },
  { k: 'payerStir', t: 'To‘lovchi STIR (Дт)', side: true, syn: [] },
  { k: 'payerName', t: 'To‘lovchi nomi (Дт)', side: true, syn: [] },
  { k: 'payeeAccount', t: 'Oluvchi hisob raqami (Кт)', side: true, syn: [] },
  { k: 'payeeMfo', t: 'Oluvchi MFO (Кт)', side: true, syn: [] },
  { k: 'payeeStir', t: 'Oluvchi STIR (Кт)', side: true, syn: [] },
  { k: 'payeeName', t: 'Oluvchi nomi (Кт)', side: true, syn: [] },
  // audit 2026-12-15 (F2): tok — sarlavhaning alohida so'zi shu bo'lsa ham (qo'shimchali / qisqa shakllar: «Сумма по дебету», «Summa (debet)»,
  //   «Оборот Дт»); hisob / STIR / bank ustuni («Счет Дт») — summa emas
  { k: 'debit', t: 'Chiqim (debet)', syn: ['оборот по дебету', 'оборот дебет', 'дебет', 'расход', 'списано', 'debet', 'chiqim'],
    tok: ['дебет', 'дебету', 'дебета', 'дт', 'debet', 'debit', 'chiqim', 'расход', 'списано', 'списание'] },
  { k: 'credit', t: 'Kirim (kredit)', syn: ['оборот по кредиту', 'оборот кредит', 'кредит', 'приход', 'зачислено', 'kredit', 'kirim'],
    tok: ['кредит', 'кредиту', 'кредита', 'кт', 'kredit', 'credit', 'kirim', 'приход', 'зачислено', 'зачисление'] },
  { k: 'amount', t: 'Summa (bitta ustun, chiqim — minus)', syn: ['сумма', 'summa'] },
  { k: 'purpose', t: 'To‘lov maqsadi', syn: ['назначение платежа', 'назначение', 'детали платежа', "to'lov maqsadi", 'maqsad', 'izoh'] },
];
const SKIP_HEAD = /банк[аеу]? (получател|плательщик|корреспондент)|наименование банка|bank nomi|остаток|qoldiq/;
const NOT_SUM_TOK = ['счет', 'счета', 'hisob', 'raqami', 'инн', 'мфо', 'mfo', 'stir', 'inn', 'банк', 'bank', 'наименование', 'nomi'];
const headToks = h => h.split(/[^0-9a-zа-яўқғҳ']+/).filter(Boolean);
const headHit = (f, h, toks) => (!!f.ex && f.ex.includes(h)) || f.syn.some(s => h === s || (s.length > 2 && (h.startsWith(s + ' ') || h.endsWith(' ' + s) || h.includes(' ' + s + ' '))))
  || (!!f.tok && toks.some(t => f.tok.includes(t)) && !toks.some(t => NOT_SUM_TOK.includes(t)) && !/р\/с/.test(h));
const SUM_KEYS = ['debit', 'credit', 'amount'];
// Ikki tomonli ko'chirma ustuni: tomon (to'lovchi — «Дт», «отправитель», «плательщик»; oluvchi — «Кт», «получатель») va tur (hisob, MFO,
//   STIR, nom). «Сумма по дебету» kabi summa ustuni — tur yo'q, tomon ustuni emas. Natija: 'payerAccount' … 'payeeName' yoki ''.
// audit 2026-12-17 (R1b-2): lotincha «Dt / Kt», «debet / kredit» ham («Hisob raqami Dt», «Nomi Kt») — oldin faqat kirillcha edi: bunday
//   ko'chirma bir tomonli deb o'qilib, ishorasiz «Summa» bo'yicha hamma qator kirim bo'lib yuklanardi
const SIDE_P = ['дт', 'дебет', 'дебета', 'отправитель', 'отправителя', 'плательщик', 'плательщика', "to'lovchi", "jo'natuvchi", 'dt', 'debet', 'debit'];
const SIDE_R = ['кт', 'кредит', 'кредита', 'получатель', 'получателя', 'oluvchi', 'qabul', 'kt', 'kredit', 'credit'];
const SIDE_NAME = ['отправитель', 'отправителя', 'плательщик', 'плательщика', 'получатель', 'получателя', "to'lovchi", "jo'natuvchi", 'oluvchi',
  'qabul', 'наименование', 'nomi'];
function sideKey(h, toks) {
  const p = toks.some(t => SIDE_P.includes(t)), r = toks.some(t => SIDE_R.includes(t));
  if (p === r) return '';
  const kind = /счет|счёт|hisob|р\/с/.test(h) ? 'Account' : toks.some(t => t === 'мфо' || t === 'mfo') ? 'Mfo'
    : toks.some(t => ['инн', 'stir', 'inn'].includes(t)) ? 'Stir' : toks.some(t => SIDE_NAME.includes(t)) ? 'Name' : '';
  return kind ? (p ? 'payer' : 'payee') + kind : '';
}

// Sarlavha qatorini topish (birinchi 40 qator): eng ko'p ustun nomi mos kelgan qator. Natija: { row, map: {maydon: ustun}, score, ambiguous }.
//   Audit 2026-12-15 (F2): «Сумма по дебету / Сумма по кредиту» oldin bitta summa ustuni bo'lib o'qilardi (debet — kirim, kredit qatorlari
//   «summa yo'q»). Endi debet / kredit so'zi qo'shimchali va qisqa shaklda ham tanilinadi; summa ustuni bo'la oladigan sarlavha
//   ikkita bo'lsa (yoki bitta ustunda ham debet, ham kredit — «Сумма Дт/Кт») — o'sha maydon avtomatik tanlanmaydi, ambiguous da
//   qaytadi va oyna «Ustunlar»ni ochib, qo'lda tanlashni so'raydi.
export function detectHeader(rows) {
  let best = { row: -1, map: {}, score: 0, ambiguous: [] };
  const lim = Math.min((rows || []).length, 40);
  const fd = BANK_FIELDS.find(f => f.k === 'debit'), fc = BANK_FIELDS.find(f => f.k === 'credit');
  for (let r = 0; r < lim; r++) {
    const map = {}, amb = new Set(); let score = 0;
    // ikki tomonli ko'chirma: ikkala tomonning hisob raqami ustuni bo'lsagina tomon ustunlari ishlatiladi
    const sideCol = new Map(), sides = {};
    (rows[r] || []).forEach((cell, c) => { const h = normHead(cell); if (!h || h.length > 60 || SKIP_HEAD.test(h)) return;
      const k = sideKey(h, headToks(h)); if (k && sides[k] == null) { sides[k] = c; sideCol.set(c, k); } });
    const useSides = sides.payerAccount != null && sides.payeeAccount != null;
    (rows[r] || []).forEach((cell, c) => {
      const h = normHead(cell);
      if (!h || h.length > 60 || SKIP_HEAD.test(h)) return;
      if (useSides && sideCol.has(c)) { map[sideCol.get(c)] = c; score++; return; }
      const toks = headToks(h);
      if (headHit(fd, h, toks) && headHit(fc, h, toks)) { amb.add('debit'); amb.add('credit'); score++; return; }
      for (const f of BANK_FIELDS) {
        if (map[f.k] != null) { if (SUM_KEYS.includes(f.k) && headHit(f, h, toks)) amb.add(f.k); continue; }
        if (headHit(f, h, toks)) { map[f.k] = c; score++; break; }
      }
    });
    const sum = SUM_KEYS.some(k => map[k] != null || amb.has(k));
    amb.forEach(k => { delete map[k]; });
    if (map.day != null && sum && score > best.score) best = { row: r, map, score, ambiguous: [...amb] };
  }
  return best;
}

// Kirish / chiqish qoldig'i: kalit so'z bor katakdan o'ngdagi birinchi son (yoki pastdagi katak).
const OPEN_RE = /входящ\S* (остаток|сальдо)|(остаток|сальдо) (на начало|входящ)|kirish qoldig|boshlang'ich qoldiq|davr boshidagi qoldiq|qoldiq \(boshi\)/;
const CLOSE_RE = /исходящ\S* (остаток|сальдо)|(остаток|сальдо) (на конец|исходящ)|chiqish qoldig|yakuniy qoldiq|davr oxiridagi qoldiq|qoldiq \(oxiri\)/;
export function findBalances(rows) {
  const out = { opening: null, closing: null };
  const look = (r, c) => {
    const row = rows[r] || [];
    for (let j = c + 1; j < row.length; j++) { const n = parseNum(row[j]); if (n != null && String(row[j]).trim() !== '') return n; }
    const inCell = String(row[c] || '').match(/[-−]?\d[\d\s .,]*\d|\d/g);
    if (inCell) { const n = parseNum(inCell[inCell.length - 1]); if (n != null) return n; }
    const below = rows[r + 1] && rows[r + 1][c]; const n = parseNum(below);
    return n;
  };
  (rows || []).forEach((row, r) => (row || []).forEach((cell, c) => {
    const h = normHead(cell);
    if (out.opening == null && OPEN_RE.test(h)) out.opening = look(r, c);
    else if (out.closing == null && CLOSE_RE.test(h)) out.closing = look(r, c);
  }));
  return out;
}

// Fayldagi hisob raqami: sarlavha qatoridan oldingi qismdagi 20 raqamli son. Tanlangan hisob bor bo'lsa — o'sha; bitta bo'lsa — o'sha.
//   Audit 2026-12-15 (F9): oldin katakdagi HAMMA bo'shliq olib tashlanardi — «00208000000000000001 01.01.2027» 22 raqamga qo'shilib,
//   hisob topilmas, server esa bo'sh hisob raqamida tekshiruvni o'tkazib yuborardi (boshqa hisobning ko'chirmasi qabul qilinardi).
//   Endi hisob — yaxlit 20 raqam yoki 5-3-1-8-3 guruhlab yozilgani, oldi-keyini boshqa raqamga yopishmagan; aniq topilmasa —
//   accountWarn ogohlantiradi.
const ACC_RE = /(^|\D)(\d{5})[ \u00a0\u202f]?(\d{3})[ \u00a0\u202f]?(\d)[ \u00a0\u202f]?(\d{8})[ \u00a0\u202f]?(\d{3})(?!\d)/g;
const accSet = (rows, headerRow) => {
  const set = new Set();
  (rows || []).slice(0, headerRow >= 0 ? headerRow : 15).forEach(row => (row || []).forEach(cell => {
    const t = String(cell == null ? '' : cell); let m;
    ACC_RE.lastIndex = 0;
    while ((m = ACC_RE.exec(t))) set.add(m.slice(2, 7).join(''));
  }));
  return set;
};
export function findAccount(rows, headerRow, want) {
  const set = accSet(rows, headerRow);
  if (want && set.has(want)) return want;
  return set.size === 1 ? [...set][0] : '';
}
// Audit 2026-12-15 (F9): sarlavhada hisob raqamiga o'xshash son bor-u, tanlangan hisob aniqlanmadi — ogohlantirish matni (bo'sh — hammasi joyida).
export function accountWarn(rows, headerRow, want) {
  const set = accSet(rows, headerRow);
  if (want && set.has(want)) return '';
  if (set.size > 1) return 'Faylda bir nechta hisob raqami bor, tanlangan hisob raqami ular orasida yo‘q — fayl shu hisobniki ekanini tekshiring';
  if (set.size === 1) return '';
  const long = (rows || []).slice(0, headerRow >= 0 ? headerRow : 15)
    .some(row => (row || []).some(cell => /\d{16,}/.test(String(cell == null ? '' : cell).replace(/[\s\u00a0\u202f]/g, ''))));
  return long ? 'Fayl sarlavhasida hisob raqamiga o‘xshash son bor, lekin 20 raqamli hisob aniqlanmadi — fayl shu hisobniki ekanini tekshiring' : '';
}

// Qatorlar → server so'rovi qatorlari. Sanasi yo'q qator (jami, bo'sh, izoh) — o'tkazib yuboriladi va sanaladi.
// Ikki tomonli ko'chirmada o'z hisob raqamimiz: sanali har qatorda (to'lovchi yoki oluvchi tomonida) uchraydigan yagona 20 raqamli hisob.
//   Topilmasa yoki bir nechta bo'lsa — ''.
export function ownAccount(rows, headerRow, map) {
  if (!map || map.payerAccount == null || map.payeeAccount == null) return '';
  let cand = null, n = 0;
  for (let r = headerRow + 1; r < (rows || []).length; r++) {
    const row = rows[r] || [];
    if (!parseDay(map.day == null ? '' : row[map.day])) continue;
    const here = new Set([digits(row[map.payerAccount]), digits(row[map.payeeAccount])].filter(a => /^\d{20}$/.test(a)));
    cand = cand == null ? here : new Set([...cand].filter(a => here.has(a))); n++;
  }
  return n && cand && cand.size === 1 ? [...cand][0] : '';
}

// Audit 2026-12-17 (R1b-2): bitta summa ustuni (debet / kredit va ikki tomon ustunlari yo'q) va sanali qatorlarning birortasida ham ishora
//   yo'q (minus, «+», qavs, oxiridagi minus) — kirim yoki chiqim ekanini aniqlab bo'lmaydi. Oldin hammasi kirim deb olinardi (ikki qatorli
//   sarlavha yoki tanilmagan «Dt / Kt» tomon ustunlari bilan ham) — endi buildLines bunday qatorlarni o'tkazib yuboradi, oyna esa ustunlarni
//   yoki yo'nalishni tanlashni so'raydi (o.unsigned: 'in' | 'out').
const signedCell = v => typeof v === 'number' ? v < 0
  : /^[+\-−(]|[-−)]$/.test(String(v == null ? '' : v).replace(/[\s\u00a0\u202f']/g, '').replace(/(so['‘’]?m|сум|uzs)$/i, ''));
export function unsignedAmount(rows, headerRow, map) {
  if (!map || map.amount == null || map.amount === '' || map.debit != null || map.credit != null) return false;
  if (map.payerAccount != null && map.payeeAccount != null) return false;
  for (let r = headerRow + 1; r < (rows || []).length; r++) {
    const row = rows[r] || [];
    if (!parseDay(map.day == null ? '' : row[map.day])) continue;
    if (signedCell(row[map.amount])) return false;
  }
  return true;
}

// o: { swap, account, unsigned } — account: tanlangan hisob raqami (ikki tomonli ko'chirmada yo'nalish shu hisob qaysi tomonda turganidan;
//   berilmasa ownAccount). Sinov 2026-12-15: fayl ichida aynan bir xil qator (sana, yo'nalish, summa, hujjat №, tomon, maqsad) — twin
//   (birinchisining qator raqami); server ularni alohida yozadi, qoldiq yo'q faylda takror sezilmaydi. unsigned — ishorasiz bitta summa
//   ustunida foydalanuvchi tanlagan yo'nalish ('in' | 'out'; audit 2026-12-17, R1b-2 — tanlanmasa qatorlar o'tkazib yuboriladi).
//   selfParty — qatordagi tomon hisob raqami tanlangan hisobning o'zi (ustunlar xato tanilgan bo'lishi mumkin — oldindan ko'rishda belgi).
export function buildLines(rows, headerRow, map, o) {
  const swap = !!(o && o.swap), lines = [], skipped = [], seen = new Map();
  const cell = (row, k) => (map[k] == null || map[k] === '' ? '' : row[map[k]]);
  const txt = (row, k) => String(cell(row, k) == null ? '' : cell(row, k)).replace(/\s+/g, ' ').trim();
  const sides = map.payerAccount != null && map.payeeAccount != null;
  const sel = digits(o && o.account), unsigned = unsignedAmount(rows, headerRow, map);
  const udir = o && (o.unsigned === 'in' || o.unsigned === 'out') ? o.unsigned : '';
  let own = sel;
  if (sides && !/^\d{20}$/.test(own)) own = ownAccount(rows, headerRow, map);
  for (let r = headerRow + 1; r < (rows || []).length; r++) {
    const row = rows[r] || [];
    const day = parseDay(cell(row, 'day'));
    if (!day) { if (row.some(c => String(c).trim() !== '')) skipped.push({ row: r + 1, why: 'sana yo‘q' }); continue; }
    let side = '';
    if (sides) {
      const pa = digits(cell(row, 'payerAccount')), ra = digits(cell(row, 'payeeAccount'));
      if (own && pa === own && ra !== own) side = 'payer';
      else if (own && ra === own && pa !== own) side = 'payee';
      else { skipped.push({ row: r + 1, why: !own ? 'hisob raqami aniqlanmadi' : pa === own ? 'ikkala tomonda ham shu hisob' : 'shu hisob raqami qatorda yo‘q' }); continue; }
    }
    let dir = '', amount = null, src = null, neg = false;
    const de = parseNum(cell(row, 'debit')), cr = parseNum(cell(row, 'credit')), am = parseNum(cell(row, 'amount'));
    if (map.debit != null || map.credit != null) {
      if (de && cr) { skipped.push({ row: r + 1, why: 'debet va kredit ikkalasi to‘ldirilgan' }); continue; }
      // audit 2026-12-15 (F10): debet ustunidagi manfiy summa (storno) — kirim, kredit ustunidagi manfiy — chiqim (oldin Math.abs bilan
      //   ustun yo'nalishida qolardi)
      if (de) { dir = de < 0 ? 'in' : 'out'; amount = Math.abs(de); src = 'debit'; neg = de < 0; }
      else if (cr) { dir = cr < 0 ? 'out' : 'in'; amount = Math.abs(cr); src = 'credit'; neg = cr < 0; }
    } else if (am && side) {   // ikki tomonli: biz to'lovchi — chiqim, oluvchi — kirim; manfiy summa — teskari (storno)
      dir = (side === 'payer') === (am > 0) ? 'out' : 'in'; amount = Math.abs(am); src = 'amount'; neg = am < 0;
    } else if (am && unsigned) {   // R1b-2: ishorasiz bitta summa — yo'nalish faqat foydalanuvchi tanlovi bilan
      if (!udir) { skipped.push({ row: r + 1, why: 'yo‘nalish aniqlanmadi' }); continue; }
      dir = udir; amount = Math.abs(am); src = 'amount';
    } else if (am) { dir = am < 0 ? 'out' : 'in'; amount = Math.abs(am); src = 'amount'; }
    if (!dir || !amount) { skipped.push({ row: r + 1, why: 'summa yo‘q' }); continue; }
    if (swap) dir = dir === 'in' ? 'out' : 'in';
    const pk = side ? (side === 'payer' ? 'payee' : 'payer') : 'party';   // tomon — qarama-qarshi tomon
    const stir = digits(cell(row, pk + 'Stir')), acc = digits(cell(row, pk + 'Account')), mfo = digits(cell(row, pk + 'Mfo'));
    const ln = { row: r + 1, day, dir, amount, docNo: txt(row, 'docNo').slice(0, 60), partyName: txt(row, pk + 'Name').slice(0, 300),
      partyStir: /^(\d{9}|\d{14})$/.test(stir) ? stir : '', partyAccount: /^\d{20}$/.test(acc) ? acc : '', partyMfo: /^\d{5}$/.test(mfo) ? mfo : '',
      purpose: txt(row, 'purpose').slice(0, 1000) };
    if (numAmbiguous(cell(row, src))) ln.amb = String(cell(row, src)).trim();   // F10: ikki ma'noli summa — oldindan ko'rishda belgi
    if (neg) ln.storno = true;                                                // F10: manfiy debet / kredit — teskari yo'nalish
    if (/^\d{20}$/.test(sel) && ln.partyAccount === sel) ln.selfParty = true;   // R1b-2: tomon — tanlangan hisobning o'zi
    const key = [day, ln.dir, amount, ln.docNo, ln.partyName, ln.partyStir, ln.partyAccount, ln.purpose].join('\u0001');
    if (seen.has(key)) ln.twin = seen.get(key); else seen.set(key, ln.row);   // fayl ichida aynan bir xil qator
    lines.push(ln);
  }
  return { lines, skipped };
}

// Qoldiq tekshiruvi (server bilan bir xil): kirish + kirim − chiqim = chiqish. Mos kelmasa va kirim/chiqim almashtirilsa mos kelsa — swapFits.
export function checkBalance(lines, opening, closing) {
  const c = v => Math.round(v * 100);
  let inS = 0, outS = 0; (lines || []).forEach(l => { if (l.dir === 'in') inS += c(l.amount); else outS += c(l.amount); });
  const r = { inSum: inS / 100, outSum: outS / 100, check: 'none', calc: null, diff: null, swapFits: false };
  if (opening == null || closing == null || !Number.isFinite(opening) || !Number.isFinite(closing)) return r;
  r.calc = (c(opening) + inS - outS) / 100; r.diff = (c(closing) - c(opening) - inS + outS) / 100;
  r.check = r.diff === 0 ? 'ok' : 'mismatch';
  r.swapFits = r.check === 'mismatch' && c(opening) + outS - inS === c(closing);
  return r;
}

// Server so'rovi: fin_bank_import(p).
export function bankPayload(f) {
  const days = (f.lines || []).map(l => l.day).sort();
  const p = { accountId: f.accountId, fileName: String(f.fileName || '').slice(0, 255), fileHash: f.fileHash || '', fileAccount: f.fileAccount || '',
    periodFrom: isDay(f.periodFrom) ? f.periodFrom : days[0] || '', periodTo: isDay(f.periodTo) ? f.periodTo : days[days.length - 1] || '',
    opening: Number.isFinite(f.opening) ? f.opening : null, closing: Number.isFinite(f.closing) ? f.closing : null,
    lines: (f.lines || []).map(l => ({ day: l.day, dir: l.dir, amount: l.amount, docNo: l.docNo, partyName: l.partyName, partyStir: l.partyStir,
      partyAccount: l.partyAccount, partyMfo: l.partyMfo, purpose: l.purpose })) };
  if (f.dryRun) p.dryRun = true;
  if (f.ignoreBalance) { p.ignoreBalance = true; p.note = String(f.note || '').trim(); }
  // audit 2026-12-15 (F1): o'sha fayl yuklangan bo'lsa ham baribir (sameFile) va «ehtimol takror» qatorlar tekshirilgan (confirmDup) — faqat ongli belgi bilan
  if (f.sameFile) p.sameFile = true;
  if (f.confirmDup) p.confirmDup = true;
  return p;
}

// ---------------------------------------------------------------- F3.3: tasniflash (sof funksiyalar)
export const SRC_LABEL = { match: 'qo‘lda kiritilgan yozuvga mos', rule: 'qoida', history: 'oldingi qaror', manual: 'qo‘lda' };
export const STATE_LABEL = { open: 'ochiq', auto: 'tavsiya', done: 'tasdiqlangan' };
// Statiya turi qator yo'nalishiga mosmi (serverdagi app.fin_bank_art_fits bilan bir xil): kirim — IN / OP, chiqim — EX / OP, ikkalasi — OP.
export const artFits = (kind, dir) => dir === 'in' ? kind === 'IN' || kind === 'OP' : dir === 'out' ? kind === 'EX' || kind === 'OP' : kind === 'OP';
export const noteMissing = l => !!(l && l.needsNote) && String((l && l.note) || '').trim().length < 5;
// Qatorlar holati: ochiq / tavsiya / tasdiqlangan; avtomatik ulush — tasdiqlanganlardan qo'lda belgilanmaganlari (%).
export function lineStats(lines) {
  const r = { total: 0, open: 0, auto: 0, done: 0, manual: 0, noteMissing: 0, autoRate: null };
  (lines || []).forEach(l => {
    r.total++;
    if (l.state === 'done') { r.done++; if (l.classSrc === 'manual') r.manual++; }
    else if (l.state === 'auto') { r.auto++; if (noteMissing(l)) r.noteMissing++; }
    else r.open++;
  });
  if (r.done) r.autoRate = Math.round(100 * (r.done - r.manual) / r.done);
  return r;
}
export const filterLines = (lines, f) => (lines || []).filter(l => !f || f === 'all' || (l.state || 'open') === f);
// Bir bosishda tasdiqlanadiganlar: tavsiya bor va izoh majburiy bo'lsa — izoh yozilgan.
export const confirmable = lines => (lines || []).filter(l => l.state === 'auto' && !noteMissing(l)).map(l => l.id);
// Audit 2026-12-15 (F11): fin_bank_confirm so'rovi — qator va foydalanuvchi ko'rgan versiyasi (shu orada boshqa foydalanuvchi yoki «🔄»
//   o'zgartirgan tavsiya tasdiqlanmaydi, javobda changed).
export const confirmPayload = lines => ({ items: (lines || []).map(l => ({ id: l.id, rev: num(l.rev) })) });
// Audit 2026-12-15 (F5): qo'lda kiritilgan yozuv tanlansa statiya — o'sha yozuvniki (karta cheki — OP-06; bir nechta statiyali xarajat
//   hujjati — bo'sh: statiya hujjatdagilardan biri bo'lishi mumkin, server tekshiradi).
export const linkArticle = (c, card) => card ? 'OP-06' : String((c && c.articleId) || '');
export const canMakeRule = l => !!(l && (l.counterpartyId || l.partyAccount || l.partyStir));
// Iboralar: kichik harf, tutuq belgilari bitta ('), bo'shliqlar bitta; ';' yoki yangi qator bilan ajratiladi; takrorsiz.
export const normText = s => String(s == null ? '' : s).replace(/[ʻʼ’‘`´]/g, "'").toLowerCase().replace(/\s+/g, ' ').trim();
export function splitWords(s) {
  const out = [];
  String(s == null ? '' : s).split(/[;\n\r]+/).map(normText).forEach(w => { if (w && !out.includes(w)) out.push(w); });
  return out;
}
export function ruleCond(r, cpName) {
  const p = [], w = splitWords(r && r.words);
  if (w.length) p.push('«' + w.slice(0, 4).join('», «') + '»' + (w.length > 4 ? ` va yana ${w.length - 4} ta` : ''));
  if (r && r.partyStir) p.push('STIR ' + r.partyStir);
  if (r && r.partyAccount) p.push('hisob ' + fmtAcc(r.partyAccount));
  if (r && r.counterpartyId) p.push('kontragent ' + (cpName || r.counterpartyName || r.counterpartyId));
  return p.join(' · ');
}
// Server so'rovi: fin_bank_rule_save(p).
export function rulePayload(f) {
  const p = { name: String(f.name || '').trim(), dir: f.dir || 'any', words: splitWords(f.words).join(';'), partyStir: digits(f.partyStir),
    partyAccount: digits(f.partyAccount), counterpartyId: f.counterpartyId || null, articleId: f.articleId || '',
    setCounterpartyId: f.setCounterpartyId || null, priority: Math.max(1, Math.min(999, parseInt(f.priority, 10) || 100)), active: f.active !== false };
  if (f.id) { p.id = f.id; p.rev = num(f.rev); }
  return p;
}
// Server so'rovi: fin_bank_line_set(p). f: { articleId, counterpartyId, link: 'src:id' | '', note, makeRule }.
export function linePayload(l, f) {
  const p = { id: l.id, rev: num(l.rev), articleId: f.articleId || null, counterpartyId: f.counterpartyId || null,
    note: String(f.note || '').replace(/\s+/g, ' ').trim() };
  const m = /^(exp|ko1|ko2|pay|refund):(.+)$/.exec(String(f.link || ''));   // refund — audit 2026-12-17 (R5-4)
  if (m) { p.linkSrc = m[1]; p.linkId = m[2]; }
  if (f.makeRule) p.makeRule = true;
  return p;
}

// ---------------------------------------------------------------- F3.5: korporativ karta (sof funksiyalar)
export const KIND_LABEL = { bank: 'Bank hisobi', card: 'Korporativ karta' };
// Karta qatoriga ruxsat etilgan statiyalar (serverdagi app.fin_card_art_ok bilan bir xil): karta sarfi xarajat emas — hisobot kutilmoqda (OP-06).
export const CARD_ARTS = { out: ['OP-06', 'OP-04', 'EX-40'], in: ['OP-04', 'OP-06'] };
export const cardArtOk = (art, dir) => (CARD_ARTS[dir] || []).includes(art);
// Audit 2026-12-17 (R5-5): hisobdor avansi / hisob-kitobi (4230 [E hisobdor]) — faqat kassa va korporativ karta orqali; bank hisobi
//   qatoriga (va qoidaga) tanlanmaydi — server ham rad etadi (fin_bank_line_set: fin:bank_accountable). a: { id, kind }.
export const ACC_ARTS = ['OP-06', 'OP-07'];
export const lineArtOk = (a, dir, card) => card ? cardArtOk(a && a.id, dir) : artFits(a && a.kind, dir) && !ACC_ARTS.includes(a && a.id);
// Server so'rovi: fin_bank_account_save(p). f: { id, rev, name, account, mfo, bankName, startDate, openingBalance, kind, holder, active }.
export function accountPayload(f) {
  const kind = f.kind === 'card' ? 'card' : 'bank';
  const p = { name: String(f.name || '').trim(), account: digits(f.account), mfo: digits(f.mfo), bankName: String(f.bankName || '').trim(),
    startDate: isDay(f.startDate) ? f.startDate : '2027-01-01', openingBalance: f.openingBalance == null ? null : f.openingBalance };
  if (f.withKind) { p.kind = kind; p.holder = kind === 'card' ? (f.holder || null) : null; }
  if (f.id) { p.id = f.id; p.rev = num(f.rev); p.active = f.active !== false; }
  return p;
}

// ---------------------------------------------------------------- oyna
export async function openBank(ctx, o) {
  C = ctx; O = o || {};
  $('#modal').innerHTML = `<div class="modal-h"><h3>🏦 Bank ko‘chirmasi</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  try { await reload(); } catch (e) { $('#modal').querySelector('.modal-b').innerHTML = `<div class="empty">Ma’lumot yuklanmadi: ${esc(errText(e))}</div>`; return; }
  drawHome();
}
async function reload() { ST = await C.rpc('fin_bank_state', {}); }
const accById = id => ((ST && ST.accounts) || []).find(a => a.id === id);

function drawHome() {
  const A = ST.accounts || [], I = ST.imports || [];
  const rows = A.map(a => `<tr><td data-label="Hisob"><b>${esc(a.name)}</b>${a.kind === 'card' ? ' ' + chip('💳 karta', '#175CD3', '#EFF8FF') : ''}${a.active ? '' : ' ' + chip('nofaol', '#667085', '#F2F4F7')}<div class="small muted">${esc(fmtAcc(a.account))} · MFO ${esc(a.mfo)}${a.bankName ? ' · ' + esc(a.bankName) : ''}</div>${a.kind === 'card' ? `<div class="small muted">Karta egasi: ${esc(a.holderName || a.holder || '')}</div>` : ''}</td>
      <td data-label="Qatorlar">${esc(String(num(a.lineCount)))}${a.lastDay ? `<div class="small muted">oxirgi: ${esc(dmy(a.lastDay))}</div>` : ''}${num(a.open) + num(a.auto) ? `<div class="small" style="color:#B54708">${num(a.open) ? esc(String(a.open)) + ' ochiq' : ''}${num(a.open) && num(a.auto) ? ' · ' : ''}${num(a.auto) ? esc(String(a.auto)) + ' tavsiya' : ''}</div>` : ''}${a.autoRate != null ? `<div class="small muted">avtomatik: ${esc(String(a.autoRate))} %</div>` : ''}</td>
      <td data-label="Qoldiq" style="text-align:right;white-space:nowrap">${a.balance == null ? '<span class="small muted">boshlang‘ich qoldiq kiritilmagan</span>' : esc(som(a.balance))}</td>
      <td data-label="" style="white-space:nowrap;text-align:right">${a.active ? `<button class="btn gold" data-up="${esc(a.id)}">⬆ Yuklash</button> ` : ''}<button class="btn ghost2" data-ln="${esc(a.id)}">Qatorlar va tasnif</button>${ST.canEditAccounts ? ` <button class="btn ghost2" data-ed="${esc(a.id)}">Tahrirlash</button>` : ''}</td></tr>`).join('');
  const imps = I.slice(0, 15).map(i => { const a = accById(i.accountId);
    return `<tr><td data-label="Yuklandi" style="white-space:nowrap">${esc(tkd(i.createdAt))}<div class="small muted">${esc(i.createdByName || '')}</div></td>
      <td data-label="Hisob / fayl">${esc(a ? a.name : i.accountId)}<div class="small muted">${esc(i.fileName || '')}</div></td>
      <td data-label="Davr" style="white-space:nowrap">${esc(dmy(i.periodFrom))} — ${esc(dmy(i.periodTo))}</td>
      <td data-label="Qatorlar">${esc(String(i.linesNew))} yangi${i.linesDup ? ` · ${esc(String(i.linesDup))} takror` : ''}${i.linesEarly ? ` · ${esc(String(i.linesEarly))} 2027 gacha` : ''}</td>
      <td data-label="Tekshiruv">${i.balanceCheck === 'ok' ? chip('qoldiq ✓', '#067647', '#ECFDF3') : i.balanceCheck === 'mismatch' ? chip('qoldiq farqi ' + som(i.balanceDiff), '#B42318', '#FEF3F2') : chip('qoldiqsiz', '#667085', '#F2F4F7')}
        ${i.chainCheck === 'gap' ? chip('uzilish ' + som(i.chainDiff), '#B54708', '#FEF3E2') : ''}${i.note ? `<div class="small muted">${esc(i.note)}</div>` : ''}
        ${i.undoneAt ? `<div style="margin-top:4px">${chip('bekor qilingan', '#B42318', '#FEF3F2')} <span class="small muted">${esc(tkd(i.undoneAt))} · ${esc(i.undoneByName || '')}: ${esc(i.undoReason || '')}</span></div>` : ''}
        ${!i.undoneAt && i.canUndo && ST.canEditAccounts ? `<div style="margin-top:4px"><button class="btn ghost2" data-undo="${esc(i.id)}" title="Qatorlari o‘chiriladi (tasdiqlangan qatori bo‘lmasa)">↩ Bekor qilish</button></div>` : ''}</td></tr>`; }).join('');
  $('#modal').innerHTML = `<div class="modal-h"><h3>🏦 Bank ko‘chirmasi</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Bank-mijoz tizimidan olingan ko‘chirma fayli (CSV yoki Excel) yuklanadi: avval tekshiriladi (takror qatorlar, qoldiq, qo‘lda kiritilgan yozuvlar), keyin tasdiqlansa yoziladi. Bir fayl qayta yuklansa hech narsa qo‘shilmaydi. Ko‘chirma 2027-01-01 dan boshlab yuritiladi.</div>
      ${A.length ? `<div class="tablewrap" style="margin-top:10px"><table><thead><tr><th>Hisob</th><th>Qatorlar</th><th style="text-align:right">Hisoblangan qoldiq</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>`
        : `<div class="empty" style="margin-top:10px">Bank hisob raqami hali kiritilmagan.${ST.canEditAccounts ? '' : ' Uni buxgalter yoki Direktor kiritadi.'}</div>`}
      <div style="margin-top:8px;display:flex;gap:6px;flex-wrap:wrap">${ST.canEditAccounts ? '<button class="btn ghost2" id="bk-add">＋ Hisob raqami qo‘shish</button>' : ''}${'canEditRules' in ST ? '<button class="btn ghost2" id="bk-rules">⚙ Tasniflash qoidalari</button>' : ''}${O.transit ? '<button class="btn ghost2" id="bk-transit">🚚 Yo‘ldagi pul (5710)</button>' : ''}${O.card ? '<button class="btn ghost2" id="bk-card">💳 Korporativ karta</button>' : ''}${O.recon ? '<button class="btn ghost2" id="bk-recon">🔁 Click / Uzum solishtirish</button>' : ''}</div>
      ${imps ? `<div class="small" style="font-weight:700;margin-top:14px">Oxirgi yuklashlar</div><div class="tablewrap" style="margin-top:6px;max-height:300px;overflow:auto"><table><thead><tr><th>Yuklandi</th><th>Hisob / fayl</th><th>Davr</th><th>Qatorlar</th><th>Tekshiruv</th></tr></thead><tbody>${imps}</tbody></table></div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="bk-close">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#bk-close').onclick = C.closeModal;
  const add = $('#bk-add'); if (add) add.onclick = () => openAccount(null);
  const rl = $('#bk-rules'); if (rl) rl.onclick = openRules;
  const tr = $('#bk-transit'); if (tr) tr.onclick = () => import('./fin-transit.js').then(m => m.openTransit(C, { today: O.today, back: () => openBank(C, O) }))
    .catch(e => C.toast('Yuklanmadi: ' + errText(e), true));
  const cd = $('#bk-card'); if (cd) cd.onclick = () => import('./fin-card.js').then(m => m.openCard(C, { today: O.today, back: () => openBank(C, O) }))
    .catch(e => C.toast('Yuklanmadi: ' + errText(e), true));
  const rc = $('#bk-recon'); if (rc) rc.onclick = () => import('./fin-recon.js').then(m => m.openRecon(C, { today: O.today, back: () => openBank(C, O) }))
    .catch(e => C.toast('Yuklanmadi: ' + errText(e), true));
  $('#modal').querySelectorAll('[data-ed]').forEach(b => b.onclick = () => openAccount(accById(b.dataset.ed)));
  $('#modal').querySelectorAll('[data-up]').forEach(b => b.onclick = () => openUpload(accById(b.dataset.up)));
  $('#modal').querySelectorAll('[data-ln]').forEach(b => b.onclick = () => openLines(accById(b.dataset.ln)));
  $('#modal').querySelectorAll('[data-undo]').forEach(b => b.onclick = () => openUndo(I.find(i => i.id === b.dataset.undo)));
}

// ---------------------------------------------------------------- yuklashni bekor qilish (audit 2026-12-15, F1)
// Noto'g'ri yuklangan ko'chirma (ustunlar xato, kirim / chiqim almashgan, o'sha fayl boshqa formatda): qatorlari o'chiriladi, yuklash
//   yozuvi «bekor qilingan» bo'lib qoladi. Server: fin_bank_import_undo (Direktor / buxgalter; tasdiqlangan yoki 5710 ga kirgan qator
//   bo'lsa, davr yopilgan bo'lsa — rad).
function openUndo(i) {
  if (!i) return;
  const a = accById(i.accountId);
  $('#modal').innerHTML = `<div class="modal-h"><h3>↩ Yuklashni bekor qilish</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>${esc(a ? a.name : i.accountId)}</b> · ${esc(i.fileName || '')}<br>
        ${esc(dmy(i.periodFrom))} — ${esc(dmy(i.periodTo))} · ${esc(String(i.linesNew))} ta qator · ${esc(tkd(i.createdAt))} ${esc(i.createdByName || '')}</div>
      <div class="small" style="margin-top:8px;color:#B42318">Shu yuklashning ${esc(String(i.linesNew))} ta qatori o‘chiriladi (tavsiyalar ham). Tasdiqlangan yoki 5710 hisob-kitobiga kiritilgan qatori bo‘lsa — bekor qilinmaydi. Keyin to‘g‘ri ustunlar bilan qayta yuklash mumkin.</div>
      ${lbl('Sabab <span class="muted" style="font-weight:500">— kamida 5 belgi, yuklash tarixida qoladi</span>', `<input id="bx-reason" type="text" maxlength="500" placeholder="Masalan: kirim va chiqim almashgan holda yuklangan" style="${FLD}">`)}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="bx-back">← Orqaga</button><button type="button" class="btn gold" id="bx-go">Bekor qilish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#bx-back').onclick = drawHome;
  let busy = false;
  $('#bx-go').onclick = async () => {
    if (busy) return;
    const reason = $('#bx-reason').value.trim();
    if (reason.length < 5) { C.toast('Sababini yozing (kamida 5 belgi)', true); return; }
    busy = true; const b = $('#bx-go'); b.disabled = true;
    try { const r = await C.rpc('fin_bank_import_undo', { p: { importId: i.id, reason } }); C.toast(`Yuklash bekor qilindi ✓ ${num(r.deleted)} ta qator o‘chirildi`); await reload(); drawHome(); }
    catch (e) { busy = false; if (b.isConnected) b.disabled = false; C.toast('Xatolik: ' + errText(e), true); }
  };
}

// ---------------------------------------------------------------- hisob raqami
function openAccount(a) {
  const isNew = !a, locked = !!a && num(a.lineCount) > 0, withKind = !!O.card, kind0 = (a && a.kind) || 'bank';
  const people = ((ST && ST.people) || []).slice();
  if (a && a.holder && !people.some(x => x.id === a.holder)) people.unshift({ id: a.holder, name: (a.holderName || a.holder) + ' (ketgan)' });
  $('#modal').innerHTML = `<div class="modal-h"><h3>${isNew ? 'Yangi hisob' : (a.kind === 'card' ? 'Korporativ karta' : 'Bank hisobi')}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      ${withKind ? lbl('Turi', `<select id="ba-kind" style="${FLD}"${locked ? ' disabled' : ''}>${opt('bank', KIND_LABEL.bank, kind0)}${opt('card', KIND_LABEL.card + ' (5530 / 4230)', kind0)}</select>`) : ''}
      ${withKind ? `<div id="ba-holder-w"${kind0 === 'card' ? '' : ' hidden'}>${lbl('Karta egasi <span class="muted" style="font-weight:500">— kartadan sarflagan xodim; sarf cheki bilan hisobot beradi</span>', `<select id="ba-holder" style="${FLD}"${locked ? ' disabled' : ''}>${opt('', '— tanlang —', (a && a.holder) || '')}${people.map(x => opt(x.id, x.name, (a && a.holder) || '')).join('')}</select>`)}
        <div class="small muted" style="margin-top:6px">Karta sarfi xarajat bo‘lmaydi: u «hisobot kutilmoqda» (4230) bo‘lib turadi va xodim sarf chekini topshirganda yopiladi.</div></div>` : ''}
      ${lbl('Nomi <span class="muted" style="font-weight:500">— masalan: «Asosiy hisob»</span>', `<input id="ba-name" type="text" maxlength="100" value="${esc(a ? a.name : '')}" style="${FLD}">`)}
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
        ${lbl('Hisob raqami <span class="muted" style="font-weight:500">— 20 raqam, faqat so‘m</span>', `<input id="ba-acc" type="text" inputmode="numeric" maxlength="26" value="${esc(a ? fmtAcc(a.account) : '')}" style="${FLD}"${locked ? ' disabled' : ''}>`)}
        ${lbl('Bank MFO kodi <span class="muted" style="font-weight:500">— 5 raqam</span>', `<input id="ba-mfo" type="text" inputmode="numeric" maxlength="7" value="${esc(a ? a.mfo : '')}" style="${FLD}">`)}
      </div>
      ${lbl('Bank nomi', `<input id="ba-bank" type="text" maxlength="200" value="${esc(a ? a.bankName : '')}" style="${FLD}">`)}
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
        ${lbl('Ko‘chirma qaysi kundan', `<input id="ba-start" type="date" min="2027-01-01" value="${esc(a ? a.startDate : '2027-01-01')}" style="${FLD}"${locked ? ' disabled' : ''}>`)}
        ${lbl('Shu kun boshidagi qoldiq <span class="muted" style="font-weight:500">— ixtiyoriy</span>', `<input id="ba-open" type="text" inputmode="decimal" value="${a && a.openingBalance != null ? esc(String(a.openingBalance)) : ''}" placeholder="masalan: 12 500 000,00" style="${FLD}">`)}
      </div>
      <div class="small muted" style="margin-top:6px">Boshlang‘ich qoldiq kiritilsa, har yangi ko‘chirmaning kirish qoldig‘i oldingi qatorlar bilan solishtiriladi (yetishmayotgan ko‘chirma bo‘lsa — ogohlantiradi).${locked ? (withKind ? ' Ko‘chirma yuklangani uchun hisob raqami, boshlanish sanasi, turi va karta egasi o‘zgarmaydi.' : ' Ko‘chirma yuklangani uchun hisob raqami va boshlanish sanasi o‘zgarmaydi.') : ''}</div>
      ${isNew ? '' : `<label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:10px"><input type="checkbox" id="ba-act" style="${CHK}"${a.active ? ' checked' : ''}><span><b>Faol</b> — nofaol hisobga ko‘chirma yuklanmaydi</span></label>`}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="ba-back">← Orqaga</button><button type="button" class="btn gold" id="ba-save">Saqlash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#ba-back').onclick = drawHome;
  const kd = $('#ba-kind'); if (kd) kd.onchange = () => { $('#ba-holder-w').hidden = kd.value !== 'card'; };
  let busy = false;
  $('#ba-save').onclick = async () => {
    if (busy) return;
    const ob = $('#ba-open').value.trim(), on = ob === '' ? null : parseNum(ob);
    if (ob !== '' && on == null) { C.toast('Boshlang‘ich qoldiqni son bilan yozing', true); return; }
    const p = accountPayload({ id: a && a.id, rev: a && a.rev, name: $('#ba-name').value, account: $('#ba-acc').value, mfo: $('#ba-mfo').value,
      bankName: $('#ba-bank').value, startDate: $('#ba-start').value, openingBalance: on, active: isNew ? true : $('#ba-act').checked,
      withKind, kind: kd ? kd.value : 'bank', holder: $('#ba-holder') ? $('#ba-holder').value : null });
    if (!/^\d{20}$/.test(p.account)) { C.toast('Hisob raqami — 20 ta raqam', true); return; }
    if (p.kind === 'card' && !p.holder) { C.toast('Karta egasini tanlang', true); return; }
    busy = true; const b = $('#ba-save'); b.disabled = true;
    try { await C.rpc('fin_bank_account_save', { p }); C.toast('Saqlandi ✓'); await reload(); drawHome(); }
    catch (e) {
      busy = false; if (b.isConnected) b.disabled = false;
      if (hint(e) === 'fin:bank_acc_changed') { C.toast('Hisob shu orada o‘zgartirilgan — qayta ochildi', true); try { await reload(); } catch (_) { /* eski */ } const f = accById(a.id); if (f) openAccount(f); else drawHome(); return; }
      C.toast('Xatolik: ' + errText(e), true);
    }
  };
}

// ---------------------------------------------------------------- yuklash
// Fayl → { rows, hash }: XLSX (window.XLSX, eng uzun varaq) yoki CSV; SHA-256 xesh (fin-recon.js ham ishlatadi).
export async function readFile(file) {
  const buf = await file.arrayBuffer();
  let hash = '';
  try { const h = await crypto.subtle.digest('SHA-256', buf); hash = [...new Uint8Array(h)].map(x => x.toString(16).padStart(2, '0')).join(''); } catch (_) { hash = ''; }
  let rows;
  if (/\.(xlsx|xlsm|xls)$/i.test(file.name)) {
    const X = window.XLSX;
    if (!X || !X.read) throw new Error('Excel o‘quvchi hali yuklanmadi — sahifani yangilab qayta urining');
    let wb; try { wb = X.read(new Uint8Array(buf), { type: 'array' }); } catch (_) { throw new Error('Excel faylni o‘qib bo‘lmadi — bank-mijozdan XLSX yoki CSV qilib qayta saqlang'); }
    const sheets = wb.SheetNames.map(n => X.utils.sheet_to_json(wb.Sheets[n], { header: 1, raw: true, defval: '' }));
    rows = sheets.reduce((a, s) => (s.length > a.length ? s : a), []);
  } else rows = splitCsv(decodeBytes(new Uint8Array(buf)));
  return { rows, hash };
}

function openUpload(acc) {
  if (!acc) return;
  const S = { file: null, rows: null, hash: '', head: null, map: {}, swap: false, opening: null, closing: null, fileAccount: '', res: null,
    ambiguous: [], accWarn: '', dropTwins: true, unsigned: '' };
  const warnBox = (t, red) => `<div class="small" style="margin-top:8px;background:${red ? '#FEF3F2' : '#FEF3E2'};color:${red ? '#B42318' : '#B54708'};border-radius:10px;padding:10px 12px">${t}</div>`;
  $('#modal').innerHTML = `<div class="modal-h"><h3>⬆ Ko‘chirma yuklash</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div><b>${esc(acc.name)}</b> <span class="small muted">${esc(fmtAcc(acc.account))}</span></div>
      ${lbl('Fayl <span class="muted" style="font-weight:500">— bank-mijozdan: CSV yoki Excel (XLSX)</span>', `<input id="bu-file" type="file" accept=".csv,.txt,.xlsx,.xls,.xlsm" style="${FLD}">`)}
      <div id="bu-map"></div>
      <div id="bu-res" style="margin-top:10px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="bu-back">← Orqaga</button><button type="button" class="btn ghost2" id="bu-check" disabled>Tekshirish</button><button type="button" class="btn gold" id="bu-go" disabled>Yuklash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#bu-back').onclick = drawHome;
  // fayl ichidagi aynan bir xil qatorlar (twin) — sukut bo'yicha yuklanmaydi (S.dropTwins), soni oldindan ko'rishda ko'rsatiladi
  const parsed = () => { const P = buildLines(S.rows, S.head, S.map, { swap: S.swap, account: acc.account, unsigned: S.unsigned });
    P.twins = P.lines.filter(l => l.twin).length; if (S.dropTwins) P.lines = P.lines.filter(l => !l.twin); return P; };
  const sideMode = () => S.map.payerAccount != null && S.map.payeeAccount != null;
  // ikki tomonli ko'chirmada sarlavhada hisob raqami yo'q — o'qilgan har qatorda tanlangan hisob turibdi (buildLines boshqasini o'tkazib yuboradi)
  const fileAcc = P => S.fileAccount || (sideMode() && P.lines.length ? digits(acc.account) : '');
  const whyText = P => { const m = new Map(); P.skipped.forEach(x => m.set(x.why, (m.get(x.why) || 0) + 1));
    return [...m].map(([w, n]) => `${w}: ${n}`).join(', '); };
  const drawMap = () => {
    const P = parsed(), bal = checkBalance(P.lines, S.opening, S.closing), U = unsignedAmount(S.rows, S.head, S.map);
    const selfN = P.lines.filter(l => l.selfParty).length;
    const cols = (S.rows[S.head] || []).map((h, i) => ({ i, t: `${i + 1}: ${String(h).slice(0, 40) || '(bo‘sh)'}` }));
    $('#bu-map').innerHTML = `<div class="small" style="margin-top:10px;background:#eef3f1;border-radius:10px;padding:10px 12px">
        Sarlavha qatori: <b>${S.head + 1}</b> · o‘qilgan qatorlar: <b>${P.lines.length}</b>${P.skipped.length ? ` · o‘tkazib yuborilgan: ${P.skipped.length} (${esc(whyText(P))})` : ''}
        · kirim <b>${esc(som(bal.inSum))}</b> · chiqim <b>${esc(som(bal.outSum))}</b>${fileAcc(P) ? ` · fayldagi hisob: ${esc(fmtAcc(fileAcc(P)))}` : ''}${sideMode() ? ' · ikki tomonli ko‘chirma (yo‘nalish hisob raqami turgan tomondan)' : ''}</div>
      ${sideMode() && P.skipped.some(x => x.why === 'shu hisob raqami qatorda yo‘q' || x.why === 'hisob raqami aniqlanmadi') ? warnBox(`Fayldagi ${P.skipped.filter(x => x.why === 'shu hisob raqami qatorda yo‘q' || x.why === 'hisob raqami aniqlanmadi').length} ta qatorda tanlangan hisob raqami (${esc(fmtAcc(acc.account))}) yo‘q — boshqa hisobning ko‘chirmasi bo‘lishi mumkin. Bu qatorlar yuklanmaydi.`, true) : ''}
      ${P.twins ? warnBox(`Faylda aynan bir xil qatorlar bor: <b>${esc(String(P.twins))}</b> ta (sana, summa, hujjat raqami, tomon va maqsadi bir xil) — bank eksporti qatorni takrorlagan bo‘lishi mumkin.${S.dropTwins ? ' Ular yuklanmaydi.' : ''}<label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:6px"><input type="checkbox" id="bu-twin" style="${CHK}"${S.dropTwins ? ' checked' : ''}><span>Takror qatorlarni yuklamaslik (bir kunda aynan bir xil ikki to‘lov bo‘lsa, belgini oling)</span></label>`, true) : ''}
      ${S.ambiguous.length ? warnBox(`Summa ustuni aniq emas (${esc(S.ambiguous.map(k => (BANK_FIELDS.find(f => f.k === k) || {}).t || k).join(', '))}): bir nechta ustun mos keldi yoki bitta ustunda ham debet, ham kredit. Avtomatik tanlanmadi — «Ustunlar»da to‘g‘risini tanlang.`, true) : ''}
      ${S.accWarn ? warnBox(esc(S.accWarn), true) : ''}
      ${U ? warnBox(`Summa ustunida ishora (+ / −) yo‘q va to‘lovchi / oluvchi (Дт / Кт) ustunlari topilmadi — qator kirimmi yoki chiqimmi, aniqlab bo‘lmaydi (ikki tomonli yoki ikki qatorli sarlavhali ko‘chirma bo‘lishi mumkin). «Ustunlar»da debet / kredit yoki to‘lovchi va oluvchi hisob raqami ustunlarini tanlang${S.unsigned ? '' : ' yoki barcha qatorlar yo‘nalishini belgilang'}:
        <select id="bu-udir" style="${FLD};margin-top:6px">${opt('', '— yo‘nalish tanlanmagan (qatorlar yuklanmaydi) —', S.unsigned)}${opt('in', 'Hammasi kirim (faylda faqat tushumlar)', S.unsigned)}${opt('out', 'Hammasi chiqim (faylda faqat to‘lovlar)', S.unsigned)}</select>`, true) : ''}
      ${selfN ? warnBox(`${selfN} ta qatorda tomon hisob raqami — tanlangan hisobning o‘zi (${esc(fmtAcc(acc.account))}): ustunlar xato tanilgan bo‘lishi mumkin (ikki tomonli ko‘chirmada to‘lovchi va oluvchi ustunlari) — «Ustunlar»ni tekshiring.`, true) : ''}
      ${P.lines.some(l => l.amb) ? warnBox(`Summasi ikki ma’noli qatorlar (${P.lines.filter(l => l.amb).length}): masalan «${esc(P.lines.find(l => l.amb).amb)}» — ${esc(som(P.lines.find(l => l.amb).amount))} deb o‘qildi. Fayldagi summa ko‘rinishini tekshiring (pastdagi jadvalda belgilangan).`) : ''}
      ${P.lines.some(l => l.storno) ? warnBox(`Manfiy summali qatorlar (storno) — teskari yo‘nalishda o‘qildi: ${P.lines.filter(l => l.storno).length} ta.`) : ''}
      <details style="margin-top:8px"${S.headScore < 3 || S.ambiguous.length || (U && !S.unsigned) || selfN ? ' open' : ''}><summary class="small" style="cursor:pointer;font-weight:700">Ustunlar (avtomatik aniqlandi — xato bo‘lsa shu yerda tanlang)</summary>
        <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
          ${lbl('Sarlavha qatori raqami', `<input id="bu-head" type="number" min="1" max="${S.rows.length}" value="${S.head + 1}" style="${FLD}">`)}
          ${BANK_FIELDS.map(f => lbl(esc(f.t), `<select data-fld="${f.k}" style="${FLD}">${opt('', '— yo‘q —', S.map[f.k] == null ? '' : S.map[f.k])}${cols.map(c => opt(c.i, c.t, S.map[f.k] == null ? '' : S.map[f.k])).join('')}</select>`)).join('')}
        </div>
        <label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:10px"><input type="checkbox" id="bu-swap" style="${CHK}"${S.swap ? ' checked' : ''}><span>Kirim va chiqimni almashtirish (bank «debet»ni kirim deb yozgan bo‘lsa)</span></label>
      </details>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
        ${lbl('Kirish qoldig‘i <span class="muted" style="font-weight:500">— fayldan</span>', `<input id="bu-open" type="text" inputmode="decimal" value="${S.opening == null ? '' : esc(String(S.opening))}" style="${FLD}">`)}
        ${lbl('Chiqish qoldig‘i <span class="muted" style="font-weight:500">— fayldan</span>', `<input id="bu-close" type="text" inputmode="decimal" value="${S.closing == null ? '' : esc(String(S.closing))}" style="${FLD}">`)}
      </div>
      ${bal.swapFits ? '<div class="small" style="margin-top:8px;background:#FEF3E2;color:#B54708;border-radius:10px;padding:10px 12px">Qoldiq kirim va chiqim almashtirilsa mos keladi — «Ustunlar» ichidagi belgini qo‘ying.</div>' : ''}`;
    $('#bu-map').querySelectorAll('[data-fld]').forEach(s => s.onchange = () => { S.map[s.dataset.fld] = s.value === '' ? null : +s.value;
      if (['debit', 'credit', 'amount'].includes(s.dataset.fld)) { S.ambiguous = []; S.unsigned = ''; }   // F2: foydalanuvchi o'zi tanladi
      S.res = null; drawMap(); drawRes(); });
    $('#bu-head').onchange = () => { const h = Math.max(1, Math.min(S.rows.length, parseInt($('#bu-head').value, 10) || 1)) - 1; S.head = h; S.res = null; drawMap(); drawRes(); };
    $('#bu-swap').onchange = () => { S.swap = $('#bu-swap').checked; S.res = null; drawMap(); drawRes(); };
    if ($('#bu-twin')) $('#bu-twin').onchange = () => { S.dropTwins = $('#bu-twin').checked; S.res = null; drawMap(); drawRes(); };
    if ($('#bu-udir')) $('#bu-udir').onchange = () => { S.unsigned = $('#bu-udir').value; S.res = null; drawMap(); drawRes(); };   // R1b-2
    const money = (id, k) => { $(id).onchange = () => { const v = $(id).value.trim(); S[k] = v === '' ? null : parseNum(v); S.res = null; drawMap(); drawRes(); }; };
    money('#bu-open', 'opening'); money('#bu-close', 'closing');
    $('#bu-check').disabled = !P.lines.length;
  };
  const drawRes = () => {
    const R = S.res, go = $('#bu-go');
    if (!R) { $('#bu-res').innerHTML = ''; go.disabled = true; go.textContent = 'Yuklash'; return; }
    const lines = parsed().lines, cn = R.counts || {}, b = R.balance || {}, ch = R.chain || {};
    const stc = { new: chip('yangi', '#067647', '#ECFDF3'), dup: chip('takror', '#667085', '#F2F4F7'), early: chip('2027 gacha', '#667085', '#F2F4F7') };
    const tr = (R.lines || []).map(x => { const l = lines[x.n - 1] || {};
      return `<tr><td data-label="Sana" style="white-space:nowrap">${esc(dmy(l.day))}</td><td data-label="Hujjat">${esc(l.docNo || '')}</td>
        <td data-label="Tomon / maqsad">${esc(l.partyName || '')}${x.counterpartyName ? ` <span class="small" style="color:#175CD3">→ ${esc(x.counterpartyName)}</span>` : ''}<div class="small muted">${esc(l.purpose || '')}</div></td>
        <td data-label="Kirim" style="text-align:right;white-space:nowrap">${l.dir === 'in' ? esc(som(l.amount)) : ''}</td><td data-label="Chiqim" style="text-align:right;white-space:nowrap">${l.dir === 'out' ? esc(som(l.amount)) : ''}</td>
        <td data-label="Holat">${stc[x.status] || esc(x.status)}${x.maybeDup ? `<div class="small" style="color:#B42318">ehtimol takror: ${esc(dmy(x.maybeDup.day))}${x.maybeDup.docNo ? ' № ' + esc(x.maybeDup.docNo) : ''} — ${esc(x.maybeDup.partyName || '')} ${esc(x.maybeDup.purpose || '')}</div>` : ''}${l.amb ? `<div class="small" style="color:#B54708">summa ikki ma’noli: «${esc(l.amb)}»</div>` : ''}${l.storno ? '<div class="small" style="color:#B54708">manfiy summa (storno) — teskari yo‘nalish</div>' : ''}${l.selfParty ? '<div class="small" style="color:#B42318">tomon hisob raqami — shu hisobning o‘zi (ustunlarni tekshiring)</div>' : ''}${x.manual ? `<div class="small" style="color:#B54708">qo‘lda kiritilgan bo‘lishi mumkin: ${esc(x.manual.label)} (${esc(dmy(x.manual.day))})</div>` : ''}${x.suggest ? `<div class="small" style="color:#175CD3">tavsiya: ${esc(x.suggest.articleId)} ${esc(x.suggest.articleName || '')}</div>` : ''}</td></tr>`; }).join('');
    const sf = R.sameFile, md = num(cn.maybeDup);
    const mism = b.check === 'mismatch';
    $('#bu-res').innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">
        <b>${esc(String(cn.new))}</b> ta yangi qator${cn.dup ? `, <b>${esc(String(cn.dup))}</b> ta oldin yuklangan (takror — qo‘shilmaydi)` : ''}${cn.early ? `, <b>${esc(String(cn.early))}</b> ta hisob boshlanishidan oldingi (o‘tkazib yuboriladi)` : ''}.
        ${cn.manual ? `<br><b>${esc(String(cn.manual))}</b> ta qator qo‘lda kiritilgan yozuvga o‘xshaydi (xarajat hujjati, kassa orderi yoki to‘lov) — ikki marta hisoblanmasligi uchun belgilab qo‘yiladi.` : ''}</div>
      ${sf ? warnBox(`<b>Bu fayl shu hisobga ${esc(tkd(sf.createdAt))} da yuklangan</b> (${esc(sf.createdByName || '')}, ${esc(String(sf.linesNew))} ta qator). Ustunlar boshqacha tanlansa qatorlar ikki marta yoziladi — noto‘g‘ri yuklangan bo‘lsa, avval «Oxirgi yuklashlar»da o‘sha yuklashni bekor qiling.${num(cn.new) ? `<label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:6px"><input type="checkbox" id="bu-same" style="${CHK}"><span>Baribir yuklash — oldin o‘qilmagan qatorlar (masalan, ilgari tanlanmagan ustun)</span></label>` : ''}`, true) : ''}
      ${md ? warnBox(`<b>${esc(String(md))} ta yangi qator hisobdagi qatorga o‘xshaydi</b> (sana, yo‘nalish va summa bir xil) — o‘sha ko‘chirma boshqa formatda yoki boshqa ustunlar bilan qayta yuklanayotgan bo‘lishi mumkin. Jadvalda «ehtimol takror» deb belgilangan.<label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:6px"><input type="checkbox" id="bu-dup" style="${CHK}"><span>Tekshirdim — bu qatorlar takror emas, yuklansin</span></label>`, true) : ''}
      <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px">
        ${b.check === 'ok' ? chip('Qoldiq mos ✓', '#067647', '#ECFDF3') : mism ? chip(`Qoldiq mos emas: hisoblangan ${som(b.calc)}, faylda ${som(b.closing)} (farq ${som(b.diff)})`, '#B42318', '#FEF3F2') : chip('Faylda qoldiq yo‘q — tekshirilmadi', '#667085', '#F2F4F7')}
        ${ch.check === 'ok' ? chip('Oldingi ko‘chirma bilan uzluksiz ✓', '#067647', '#ECFDF3') : ch.check === 'gap' ? chip(`Oldingi ko‘chirmadan uzilish: ${som(ch.diff)} (kutilgan kirish qoldig‘i ${som(ch.expected)})`, '#B54708', '#FEF3E2') : ''}
      </div>
      ${mism ? `<div style="margin-top:8px"><label class="small" style="display:flex;gap:8px;align-items:flex-start"><input type="checkbox" id="bu-ign" style="${CHK}"><span>Qoldiq mos kelmasa ham yuklash (sababini yozing — yuklash tarixida qoladi)</span></label>
        <input id="bu-note" type="text" maxlength="500" placeholder="Sabab, masalan: bank chiqish qoldig‘ini xato ko‘rsatgan" style="${FLD};margin-top:6px"></div>` : ''}
      ${tr ? `<div class="tablewrap" style="max-height:360px;overflow:auto;margin-top:8px"><table><thead><tr><th>Sana</th><th>Hujjat</th><th>Tomon / maqsad</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th><th>Holat</th></tr></thead><tbody>${tr}</tbody></table></div>` : ''}`;
    go.disabled = !num(cn.new); go.textContent = num(cn.new) ? `Yuklash (${cn.new} ta yangi qator)` : 'Yangi qator yo‘q';
  };
  const send = async dry => {
    const P = parsed();
    const ign = !dry && $('#bu-ign') && $('#bu-ign').checked, note = $('#bu-note') ? $('#bu-note').value : '';
    if (ign && note.trim().length < 5) { C.toast('Qoldiq farqining sababini yozing (kamida 5 belgi)', true); return null; }
    const same = !dry && $('#bu-same') && $('#bu-same').checked, dup = !dry && $('#bu-dup') && $('#bu-dup').checked;
    const p = bankPayload({ accountId: acc.id, fileName: S.file.name, fileHash: S.hash, fileAccount: fileAcc(P), opening: S.opening, closing: S.closing,
      lines: P.lines, dryRun: dry, ignoreBalance: ign, note, sameFile: same, confirmDup: dup });
    return C.rpc('fin_bank_import', { p });
  };
  $('#bu-file').onchange = async () => {
    const f = $('#bu-file').files && $('#bu-file').files[0]; S.res = null; drawRes(); $('#bu-map').innerHTML = '';
    if (!f) return;
    if (f.size > 15 * 1024 * 1024) { C.toast('Fayl juda katta (15 MB dan oshmasin) — davrni bo‘lib yuklang', true); return; }
    $('#bu-map').innerHTML = '<div class="loading">O‘qilmoqda…</div>';
    try { const r = await readFile(f); S.file = f; S.rows = r.rows; S.hash = r.hash; }
    catch (e) { $('#bu-map').innerHTML = ''; C.toast(errText(e), true); return; }
    const H = detectHeader(S.rows);
    if (H.row < 0) { S.head = 0; S.map = {}; S.headScore = 0; S.ambiguous = []; C.toast('Sarlavha qatori topilmadi — ustunlarni qo‘lda tanlang', true); }
    else { S.head = H.row; S.map = H.map; S.headScore = H.score; S.ambiguous = H.ambiguous || []; }
    const B = findBalances(S.rows); S.opening = B.opening; S.closing = B.closing;
    S.fileAccount = findAccount(S.rows, S.head, acc.account); S.accWarn = sideMode() ? '' : accountWarn(S.rows, S.head, acc.account); S.swap = false;
    S.dropTwins = true; S.unsigned = '';
    drawMap();
  };
  $('#bu-check').onclick = async () => {
    if (!S.rows) return; const b = $('#bu-check'); b.disabled = true;
    try { S.res = await send(true); drawRes(); }
    catch (e) { S.res = null; drawRes(); C.toast(errText(e), true); }
    finally { if (b.isConnected) b.disabled = false; }
  };
  $('#bu-go').onclick = async () => {
    if (!S.res) return; const b = $('#bu-go'); b.disabled = true;
    let r = null;
    try { r = await send(false); }
    catch (e) {
      b.disabled = false;
      const h = hint(e);
      C.toast(h === 'fin:bank_balance' ? errText(e) + ' — sababini yozib, «baribir yuklash» belgisini qo‘ying'
        : h === 'fin:bank_file_dup' || h === 'fin:bank_maybe_dup' ? errText(e) + ' (oldindan ko‘rishdagi belgini tekshiring)' : 'Xatolik: ' + errText(e), true);
      return;
    }
    if (!r) { b.disabled = false; return; }
    C.toast(r.importId ? `Yuklandi ✓ ${r.counts.new} ta yangi qator${r.counts.auto != null ? `, ${r.counts.auto} tasiga tavsiya berildi` : ''}` : 'Yangi qator yo‘q — hech narsa qo‘shilmadi');
    try { await reload(); } catch (_) { /* eski holat */ }
    drawHome();
  };
}

// ---------------------------------------------------------------- qatorlar: moslashtirish va tasniflash (F3.3)
const STATE_CHIP = { open: ['ochiq', '#B42318', '#FEF3F2'], auto: ['tavsiya', '#B54708', '#FEF3E2'], done: ['tasdiqlangan', '#067647', '#ECFDF3'] };
const stChip = st => { const c = STATE_CHIP[st] || STATE_CHIP.open; return chip(c[0], c[1], c[2]); };
const DIR_LABEL = { in: 'kirim', out: 'chiqim', any: 'kirim va chiqim' };
async function loadMeta() { try { return await C.rpc('fin_bank_rules', {}); } catch (_) { return null; } }
const artOpts = (meta, dir, sel, card) => {
  const A = ((meta && meta.articles) || []).filter(a => lineArtOk(a, dir, card));
  if (sel && !A.some(a => a.id === sel)) A.unshift({ id: sel, kind: '', nameUz: sel });
  return opt('', '— tanlang —', sel || '') + A.map(a => opt(a.id, a.id + ' — ' + a.nameUz, sel)).join('');
};
const cpOpts = (meta, sel, selName) => {
  const L = ((meta && meta.counterparties) || []).slice();
  if (sel && !L.some(c => c.id === sel)) L.unshift({ id: sel, name: selName || sel });
  return opt('', '— yo‘q —', sel || '') + L.map(c => opt(c.id, c.name + (c.stir ? ' · ' + c.stir : ''), sel)).join('');
};

function openLines(acc, keep) {
  if (!acc) return;
  const today = O.today || ST.today || '';
  const from0 = acc.lastDay ? acc.lastDay.slice(0, 8) + '01' : (today ? today.slice(0, 8) + '01' : '2027-01-01'), to0 = acc.lastDay || today || '2027-01-31';
  const V = { acc, from: (keep && keep.from) || (from0 < '2027-01-01' ? '2027-01-01' : from0), to: (keep && keep.to) || (to0 < '2027-01-01' ? '2027-01-31' : to0),
    filter: (keep && keep.filter) || 'all', L: [], meta: keep && keep.meta };
  $('#modal').innerHTML = `<div class="modal-h"><h3>Ko‘chirma qatorlari va tasnif</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div><b>${esc(acc.name)}</b> <span class="small muted">${esc(fmtAcc(acc.account))}</span></div>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:0 10px">
        ${lbl('Davr boshi', `<input id="bl-from" type="date" min="2027-01-01" value="${esc(V.from)}" style="${FLD}">`)}
        ${lbl('Davr oxiri', `<input id="bl-to" type="date" min="2027-01-01" value="${esc(V.to)}" style="${FLD}">`)}
      </div>
      <div style="margin-top:8px;display:flex;gap:6px;flex-wrap:wrap"><button type="button" class="btn ghost2" id="bl-load">Ko‘rsatish</button>
        <button type="button" class="btn ghost2" id="bl-auto" title="Tasdiqlanmagan qatorlarni qoidalar va qo‘lda kiritilgan yozuvlar bo‘yicha qayta tasniflash">🔄 Qayta tasniflash</button></div>
      <div id="bl-body" style="margin-top:10px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="bl-back">← Orqaga</button></div>`;
  $('#m-x').onclick = C.closeModal;
  $('#bl-back').onclick = async () => { try { await reload(); } catch (_) { /* eski holat */ } drawHome(); };
  const draw = () => {
    const S = lineStats(V.L), vis = filterLines(V.L, V.filter), okIds = confirmable(vis), ok = vis.filter(l => okIds.includes(l.id));
    let inS = 0, outS = 0; V.L.forEach(l => { if (l.dir === 'in') inS += num(l.amount); else outS += num(l.amount); });
    const tr = vis.map(l => {
      const cls = l.articleId ? `<b>${esc(l.articleId)}</b> ${esc(l.articleName || '')}` : '<span class="muted">tasniflanmagan</span>';
      const why = [l.classSrc ? SRC_LABEL[l.classSrc] + (l.classSrc === 'rule' && l.ruleName ? ': ' + l.ruleName : '') : '', l.linkLabel ? '↔ ' + l.linkLabel : ''].filter(Boolean).join(' · ');
      return `<tr><td data-label="Sana" style="white-space:nowrap">${esc(dmy(l.day))}<div class="small muted">${esc(l.docNo || '')}</div></td>
        <td data-label="Tomon / maqsad">${esc(l.partyName || '')}${l.counterpartyName ? ` <span class="small" style="color:#175CD3">→ ${esc(l.counterpartyName)}</span>` : ''}${l.partyStir ? `<div class="small muted">STIR ${esc(l.partyStir)}</div>` : ''}<div class="small muted">${esc(l.purpose || '')}</div></td>
        <td data-label="Kirim" style="text-align:right;white-space:nowrap">${l.dir === 'in' ? esc(som(l.amount)) : ''}</td><td data-label="Chiqim" style="text-align:right;white-space:nowrap">${l.dir === 'out' ? esc(som(l.amount)) : ''}</td>
        <td data-label="Tasnif">${stChip(l.state)} ${cls}${why ? `<div class="small muted">${esc(why)}</div>` : ''}${l.note ? `<div class="small">${esc(l.note)}</div>` : ''}${noteMissing(l) ? '<div class="small" style="color:#B42318">izoh kerak</div>' : ''}</td>
        <td data-label="" style="white-space:nowrap;text-align:right">${l.state === 'auto' && !noteMissing(l) ? `<button class="btn ghost2" data-ok="${esc(l.id)}" title="Tavsiyani tasdiqlash">✓</button> ` : ''}${V.meta ? `<button class="btn ghost2" data-edit="${esc(l.id)}" title="Qo‘lda belgilash">✏️</button>` : ''}</td></tr>`; }).join('');
    const fchip = (k, t) => `<button type="button" class="btn ${V.filter === k ? 'gold' : 'ghost2'}" data-f="${k}">${esc(t)}</button>`;
    $('#bl-body').innerHTML = V.L.length ? `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${esc(String(S.total))} ta qator · kirim <b>${esc(som(inS))}</b> · chiqim <b>${esc(som(outS))}</b><br>
        Tasdiqlangan <b>${esc(String(S.done))}</b>, tavsiya <b>${esc(String(S.auto))}</b>, ochiq <b>${esc(String(S.open))}</b>${S.autoRate == null ? '' : ` · avtomatik: <b>${esc(String(S.autoRate))} %</b> (maqsad — kamida 80 %)`}</div>
      <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px">${fchip('all', 'Hammasi')}${fchip('open', `Ochiq (${S.open})`)}${fchip('auto', `Tavsiya (${S.auto})`)}${fchip('done', `Tasdiqlangan (${S.done})`)}
        ${ok.length ? `<button type="button" class="btn gold" id="bl-okall" style="margin-left:auto">✓ Ko‘rinayotgan tavsiyalarni tasdiqlash (${ok.length})</button>` : ''}</div>
      ${!V.meta ? '<div class="small muted" style="margin-top:6px">Tasniflash ekrani serverning yangi versiyasi bilan ishlaydi.</div>' : ''}
      ${tr ? `<div class="tablewrap" style="max-height:440px;overflow:auto;margin-top:8px"><table><thead><tr><th>Sana</th><th>Tomon / maqsad</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th><th>Tasnif</th><th></th></tr></thead><tbody>${tr}</tbody></table></div>`
        : '<div class="empty" style="margin-top:8px">Bu filtrda qator yo‘q.</div>'}`
      : '<div class="empty">Bu davrda qator yo‘q.</div>';
    $('#bl-body').querySelectorAll('[data-f]').forEach(b => b.onclick = () => { V.filter = b.dataset.f; draw(); });
    $('#bl-body').querySelectorAll('[data-edit]').forEach(b => b.onclick = () => { const l = V.L.find(x => x.id === b.dataset.edit); if (l) openLineEdit(V, l); });
    $('#bl-body').querySelectorAll('[data-ok]').forEach(b => b.onclick = () => doConfirm(V.L.filter(l => l.id === b.dataset.ok), b));
    const all = $('#bl-okall'); if (all) all.onclick = () => doConfirm(ok, all);
  };
  // audit 2026-12-15 (F11): qator va ko'rilgan versiya yuboriladi — shu orada o'zgargan tavsiya tasdiqlanmaydi (changed), ro'yxat yangilanadi
  const doConfirm = async (lines, btn) => {
    if (!lines.length) return; btn.disabled = true;
    try {
      const r = await C.rpc('fin_bank_confirm', { p: confirmPayload(lines) });
      C.toast(`Tasdiqlandi ✓ ${r.confirmed} ta${r.skipped ? ` (${r.skipped} tasi o‘tkazib yuborildi${num(r.changed) ? `, ${r.changed} tasi shu orada o‘zgargan — qayta ko‘ring` : ''})` : ''}`, num(r.changed) > 0);
      await load();
    }
    catch (e) { if (btn.isConnected) btn.disabled = false; C.toast('Xatolik: ' + errText(e), true); }
  };
  const load = async () => {
    const from = $('#bl-from').value, to = $('#bl-to').value;
    if (!isDay(from) || !isDay(to) || from > to) { C.toast('Davrni to‘g‘ri tanlang', true); return; }
    V.from = from; V.to = to;
    $('#bl-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
    try { const [L, meta] = await Promise.all([C.rpc('fin_bank_lines', { p_account: acc.id, p_from: from, p_to: to }), V.meta ? V.meta : loadMeta()]); V.L = L || []; V.meta = meta; }
    catch (e) { $('#bl-body').innerHTML = ''; C.toast(errText(e), true); return; }
    draw();
  };
  $('#bl-load').onclick = load;
  $('#bl-auto').onclick = async () => {
    const b = $('#bl-auto'); b.disabled = true;
    try { const r = await C.rpc('fin_bank_auto', { p: { accountId: acc.id } }); C.toast(`Qayta tasniflandi: ${r.counts.auto} ta tavsiya, ${r.counts.open} ta ochiq`); await load(); }
    catch (e) { C.toast('Xatolik: ' + errText(e), true); }
    finally { if (b.isConnected) b.disabled = false; }
  };
  load();
}

// Bitta qatorni qo'lda belgilash: statiya, kontragent, qo'lda kiritilgan yozuv, izoh; ixtiyoriy — shu tomon uchun qoida.
function openLineEdit(V, l) {
  const meta = V.meta || {}, card = V.acc.kind === 'card';
  const back = () => openLines(V.acc, { from: V.from, to: V.to, filter: V.filter, meta: V.meta });
  $('#modal').innerHTML = `<div class="modal-h"><h3>Qatorni belgilash</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>${esc(dmy(l.day))}</b> · ${l.dir === 'in' ? 'kirim' : 'chiqim'} <b>${esc(som(l.amount))}</b>${l.docNo ? ' · № ' + esc(l.docNo) : ''}<br>
        ${esc(l.partyName || '')}${l.partyStir ? ' · STIR ' + esc(l.partyStir) : ''}${l.partyAccount ? ' · ' + esc(fmtAcc(l.partyAccount)) : ''}<br><span class="muted">${esc(l.purpose || '')}</span>
        ${l.state !== 'open' ? `<div style="margin-top:6px">${stChip(l.state)} ${l.classSrc ? esc(SRC_LABEL[l.classSrc] || '') : ''}${l.decidedByName ? ' · ' + esc(l.decidedByName) + ' ' + esc(tkd(l.decidedAt)) : ''}</div>` : ''}</div>
      ${lbl('Statiya <span class="muted" style="font-weight:500">— ' + (card ? (l.dir === 'in' ? 'karta kirimi: OP-04 to‘ldirish yoki OP-06 qaytarilgan sarf' : 'karta chiqimi: OP-06 sarf (hisobot kutilmoqda), OP-04 qaytarish yoki EX-40 bank komissiyasi') : l.dir === 'in' ? 'kirim: IN yoki OP' : 'chiqim: EX yoki OP') + '</span>', `<select id="be-art" style="${FLD}">${artOpts(meta, l.dir, l.articleId, card)}</select>`)}
      ${lbl('Kontragent', `<select id="be-cp" style="${FLD}">${cpOpts(meta, l.counterpartyId, l.counterpartyName)}</select>`)}
      <div class="small" style="font-weight:700;margin-top:10px">Qo‘lda kiritilgan yozuv <span class="muted" style="font-weight:500">— shu summa va yo‘nalish, ±30 kun</span></div>
      <div id="be-cand" style="margin-top:6px"><div class="loading">Yuklanmoqda…</div></div>
      ${lbl('Izoh <span class="muted" style="font-weight:500" id="be-nh"></span>', `<input id="be-note" type="text" maxlength="500" value="${esc(l.note || '')}" style="${FLD}">`)}
      ${meta.canEdit && canMakeRule(l) && !card ? `<label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:10px"><input type="checkbox" id="be-rule" style="${CHK}"><span><b>Qoida qilish</b> — keyingi safar shu tomonning ${l.dir === 'in' ? 'kirimlari' : 'chiqimlari'} ham shu statiyaga tavsiya qilinadi</span></label>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="be-back">← Orqaga</button>${l.state !== 'open' ? '<button type="button" class="btn ghost2" id="be-reset">Qarorni bekor qilish</button>' : ''}<button type="button" class="btn gold" id="be-save">Saqlash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#be-back').onclick = back;
  const needNote = () => { const a = ((meta.articles) || []).find(x => x.id === $('#be-art').value); return !!(a && a.needsNote); };
  const nh = () => { $('#be-nh').textContent = needNote() ? '— bu statiyada majburiy (kamida 5 belgi)' : '— ixtiyoriy'; };
  let cands = [];
  // audit 2026-12-15 (F5): tanlangan yozuvning statiyasidan boshqasi tanlansa — bog'lanish olib tashlanadi (zid «statiya + yozuv» saqlanmaydi)
  $('#be-art').onchange = () => {
    nh();
    const sel = $('#be-cand').querySelector('input[name="be-link"]:checked'), c = sel && cands.find(x => x.src + ':' + x.id === sel.value), a = c ? linkArticle(c, card) : '';
    if (a && $('#be-art').value !== a) { const none = $('#be-cand').querySelector('input[name="be-link"][value=""]'); if (none) none.checked = true; C.toast('Statiya yozuvnikidan boshqa — bog‘lanish olib tashlandi'); }
  };
  nh();
  (async () => {
    try { cands = await C.rpc('fin_bank_candidates', { p_line: l.id }) || []; } catch (e) { $('#be-cand').innerHTML = `<div class="small muted">${esc(errText(e))}</div>`; return; }
    const cur = l.linkSrc ? l.linkSrc + ':' + l.linkId : '';
    const rad = (v, t, dis, sel) => `<label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:4px${dis ? ';opacity:.55' : ''}"><input type="radio" name="be-link" value="${esc(v)}" style="${CHK}"${sel ? ' checked' : ''}${dis ? ' disabled' : ''}><span>${t}</span></label>`;
    $('#be-cand').innerHTML = rad('', 'Bog‘lamaslik', false, !cur) + cands.map(c => rad(c.src + ':' + c.id,
      `${esc(c.label)} · ${esc(dmy(c.day))}${num(c.amount) !== num(l.amount) ? ` · <b>${esc(som(c.amount))}</b> <span class="muted">(farq ${esc(som(Math.abs(num(c.amount) - num(l.amount))))})</span>` : ''}${c.articleId ? ' · ' + esc(c.articleId) : ''}${c.usedBy ? ` <span style="color:#B42318">— ${esc(dmy(c.usedBy.day))} dagi boshqa qatorga bog‘langan</span>` : ''}`,
      !!c.usedBy, cur === c.src + ':' + c.id)).join('') + (cands.length ? '' : '<div class="small muted" style="margin-top:4px">Mos yozuv topilmadi.</div>');
    // audit 2026-12-15 (F5): yozuv tanlansa statiya doim o'sha yozuvdan (oldin faqat statiya bo'sh bo'lsa — IN-06 + KO-2 kabi zid juftlik qolardi)
    $('#be-cand').querySelectorAll('input[name="be-link"]').forEach(r => r.onchange = () => {
      const c = cands.find(x => x.src + ':' + x.id === r.value);
      if (!c) return;
      const s = $('#be-art'), a = linkArticle(c, card);
      if (!a) { s.value = ''; nh(); return; }
      if (![...s.options].some(o => o.value === a)) s.insertAdjacentHTML('beforeend', opt(a, a, a));
      s.value = a; nh();
    });
  })();
  let busy = false;
  const send = async (p, btn) => {
    if (busy) return; busy = true; btn.disabled = true;
    try { await C.rpc('fin_bank_line_set', { p }); C.toast(p.reset ? 'Qaror bekor qilindi — qator qayta tasniflandi' : 'Saqlandi ✓'); back(); }
    catch (e) {
      busy = false; if (btn.isConnected) btn.disabled = false;
      if (hint(e) === 'fin:bank_line_changed') { C.toast('Qator shu orada o‘zgartirilgan — ro‘yxat yangilandi', true); back(); return; }
      C.toast('Xatolik: ' + errText(e), true);
    }
  };
  $('#be-save').onclick = () => {
    const sel = $('#be-cand').querySelector('input[name="be-link"]:checked');
    const link = sel ? sel.value : (l.linkSrc ? l.linkSrc + ':' + l.linkId : ''), c = cands.find(x => x.src + ':' + x.id === link);
    const f = { articleId: (c && linkArticle(c, card)) || $('#be-art').value, counterpartyId: $('#be-cp').value, link,
      note: $('#be-note').value, makeRule: !!($('#be-rule') && $('#be-rule').checked) };
    if (card && f.link) f.articleId = 'OP-06';
    if (!f.articleId && !f.link) { C.toast('Statiyani yoki qo‘lda kiritilgan yozuvni tanlang', true); return; }
    if (needNote() && f.note.trim().length < 5) { C.toast('Bu statiya uchun izoh yozing (kamida 5 belgi)', true); return; }
    if (f.makeRule && !f.articleId) { C.toast('Qoida uchun statiyani tanlang', true); return; }
    send(linePayload(l, f), $('#be-save'));
  };
  const rs = $('#be-reset'); if (rs) rs.onclick = () => send({ id: l.id, rev: num(l.rev), reset: true }, rs);
}

// ---------------------------------------------------------------- qoidalar
async function openRules() {
  $('#modal').innerHTML = `<div class="modal-h"><h3>Tasniflash qoidalari</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  $('#m-x').onclick = C.closeModal;
  let M; try { M = await C.rpc('fin_bank_rules', {}); } catch (e) { $('#modal').querySelector('.modal-b').innerHTML = `<div class="empty">Ma’lumot yuklanmadi: ${esc(errText(e))}</div>`; return; }
  const R = M.rules || [];
  const row = r => `<tr${r.active ? '' : ' style="opacity:.55"'}><td data-label="Qoida"><b>${esc(r.name)}</b>${r.system ? ' ' + chip('tizim', '#667085', '#F2F4F7') : ''}${r.active ? '' : ' ' + chip('o‘chirilgan', '#667085', '#F2F4F7')}<div class="small muted">${esc(DIR_LABEL[r.dir] || r.dir)} · ${esc(ruleCond(r))}</div></td>
      <td data-label="Statiya"><b>${esc(r.articleId)}</b> ${esc(r.articleName || '')}${r.setCounterpartyName ? `<div class="small muted">→ ${esc(r.setCounterpartyName)}</div>` : ''}</td>
      <td data-label="Navbat">${esc(String(r.priority))}</td><td data-label="Qo‘llangan">${esc(String(num(r.hits)))}</td>
      <td data-label="" style="text-align:right">${M.canEdit ? `<button class="btn ghost2" data-re="${esc(r.id)}">Tahrirlash</button>` : ''}</td></tr>`;
  const own = R.filter(r => !r.system), sys = R.filter(r => r.system);
  const tbl = list => `<div class="tablewrap" style="margin-top:6px;max-height:320px;overflow:auto"><table><thead><tr><th>Qoida</th><th>Statiya</th><th>Navbat</th><th>Qo‘llangan</th><th></th></tr></thead><tbody>${list.map(row).join('')}</tbody></table></div>`;
  $('#modal').innerHTML = `<div class="modal-h"><h3>Tasniflash qoidalari</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Yangi ko‘chirma yuklanganda har qator tartib bilan tekshiriladi: avval qo‘lda kiritilgan yozuvga moslash (xarajat hujjati, kassa orderi, to‘lov), keyin maktab qoidalari, keyin shu tomonning oldingi qarori, oxirida umumiy (tizim) qoidalar. Natija — tavsiya; u tasdiqlangandan keyin hisobga olinadi.${M.canEdit ? '' : ' Qoidalarni buxgalter yoki Direktor o‘zgartiradi.'}</div>
      <div class="small" style="font-weight:700;margin-top:12px">Maktab qoidalari (${own.length})</div>
      ${own.length ? tbl(own) : '<div class="empty" style="margin-top:6px">Hali yo‘q. Qatorni qo‘lda belgilashda «Qoida qilish» belgisi yoki «＋ Qoida» tugmasi bilan qo‘shiladi.</div>'}
      ${M.canEdit ? '<div style="margin-top:8px"><button class="btn ghost2" id="br-add">＋ Qoida</button></div>' : ''}
      <details style="margin-top:12px"><summary class="small" style="font-weight:700;cursor:pointer">Umumiy (tizim) qoidalar (${sys.length}) — faqat yoqish / o‘chirish va navbat</summary>${tbl(sys)}</details>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="br-back">← Orqaga</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#br-back').onclick = drawHome;
  const add = $('#br-add'); if (add) add.onclick = () => openRuleEdit(M, null);
  $('#modal').querySelectorAll('[data-re]').forEach(b => b.onclick = () => openRuleEdit(M, R.find(r => r.id === b.dataset.re)));
}

function openRuleEdit(M, r) {
  const sys = !!(r && r.system), dis = sys ? ' disabled' : '';
  const v = r || { name: '', dir: 'out', words: '', partyStir: '', partyAccount: '', counterpartyId: null, articleId: '', setCounterpartyId: null, priority: 100, active: true };
  $('#modal').innerHTML = `<div class="modal-h"><h3>${r ? 'Qoida' : 'Yangi qoida'}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      ${sys ? '<div class="small" style="background:#F2F4F7;border-radius:10px;padding:10px 12px">Umumiy (tizim) qoida: faqat yoqish / o‘chirish va navbat o‘zgaradi.</div>' : ''}
      ${lbl('Nomi', `<input id="rr-name" type="text" maxlength="100" value="${esc(v.name)}" style="${FLD}"${dis}>`)}
      ${lbl('Yo‘nalish', `<select id="rr-dir" style="${FLD}"${dis}>${opt('out', 'Chiqim', v.dir)}${opt('in', 'Kirim', v.dir)}${opt('any', 'Kirim va chiqim (faqat OP statiyalar)', v.dir)}</select>`)}
      ${lbl('To‘lov maqsadi yoki tomon nomidagi iboralar <span class="muted" style="font-weight:500">— har biri yangi qatorda; birortasi uchrasa yetadi</span>', `<textarea id="rr-words" rows="3" style="${FLD}"${dis}>${esc(splitWords(v.words).join('\n'))}</textarea>`)}
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
        ${lbl('Tomon STIR / JShShIR', `<input id="rr-stir" type="text" inputmode="numeric" maxlength="14" value="${esc(v.partyStir || '')}" style="${FLD}"${dis}>`)}
        ${lbl('Tomon hisob raqami', `<input id="rr-acc" type="text" inputmode="numeric" maxlength="26" value="${esc(fmtAcc(v.partyAccount || ''))}" style="${FLD}"${dis}>`)}
      </div>
      ${lbl('Kontragent sharti', `<select id="rr-cp" style="${FLD}"${dis}>${cpOpts(M, v.counterpartyId, v.counterpartyName)}</select>`)}
      ${lbl('Statiya', `<select id="rr-art" style="${FLD}"${dis}>${artOpts(M, v.dir, v.articleId)}</select>`)}
      ${lbl('Qatorga kontragent qo‘yish <span class="muted" style="font-weight:500">— ixtiyoriy</span>', `<select id="rr-scp" style="${FLD}"${dis}>${cpOpts(M, v.setCounterpartyId, v.setCounterpartyName)}</select>`)}
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:0 10px">
        ${lbl('Navbat <span class="muted" style="font-weight:500">— kichigi oldin, 1–999</span>', `<input id="rr-pri" type="number" min="1" max="999" value="${esc(String(v.priority))}" style="${FLD}">`)}
      </div>
      <label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:10px"><input type="checkbox" id="rr-act" style="${CHK}"${v.active ? ' checked' : ''}><span><b>Yoqilgan</b></span></label>
      <div class="small muted" style="margin-top:6px">Kamida bitta shart kerak: ibora, STIR, hisob raqami yoki kontragent. Saqlangandan keyin qatorlar ekranidagi «🔄 Qayta tasniflash» tasdiqlanmagan qatorlarga qo‘llaydi.</div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="rr-back">← Orqaga</button><button type="button" class="btn gold" id="rr-save">Saqlash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#rr-back').onclick = openRules;
  $('#rr-dir').onchange = () => { const cur = $('#rr-art').value; $('#rr-art').innerHTML = artOpts(M, $('#rr-dir').value, ''); if ([...$('#rr-art').options].some(o => o.value === cur)) $('#rr-art').value = cur; };
  let busy = false;
  $('#rr-save').onclick = async () => {
    if (busy) return;
    const p = sys ? { id: r.id, rev: num(r.rev), priority: Math.max(1, Math.min(999, parseInt($('#rr-pri').value, 10) || 100)), active: $('#rr-act').checked }
      : rulePayload({ id: r && r.id, rev: r && r.rev, name: $('#rr-name').value, dir: $('#rr-dir').value, words: $('#rr-words').value, partyStir: $('#rr-stir').value,
          partyAccount: $('#rr-acc').value, counterpartyId: $('#rr-cp').value, articleId: $('#rr-art').value, setCounterpartyId: $('#rr-scp').value,
          priority: $('#rr-pri').value, active: $('#rr-act').checked });
    if (!sys && !p.articleId) { C.toast('Statiyani tanlang', true); return; }
    busy = true; const b = $('#rr-save'); b.disabled = true;
    try { await C.rpc('fin_bank_rule_save', { p }); C.toast('Saqlandi ✓'); openRules(); }
    catch (e) { busy = false; if (b.isConnected) b.disabled = false; C.toast(hint(e) === 'fin:bank_rule_changed' ? 'Qoida shu orada o‘zgartirilgan — ro‘yxatni qayta oching' : 'Xatolik: ' + errText(e), true); }
  };
}
