// =====================================================================
// fin-bank.js — bank ko'chirmasini yuklash (moliya ish rejasi 3-bosqich, F3.2): hisob raqamlari, fayl (CSV / XLSX) o'qish, ustunlarni
//   aniqlash, oldindan ko'rish (yangi / takror / 2027 gacha qatorlar, qoldiq va zanjir tekshiruvi, qo'lda kiritilgan yozuvlar bilan
//   solishtirish) va yuklash; yuklangan qatorlar ro'yxati.
//   admin.html («Buxgalteriya» → «🏦 Bank ko'chirmasi») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-bank.sql — fin_bank_state, fin_bank_account_save, fin_bank_import (p.dryRun — oldindan ko'rish), fin_bank_lines.
//   Format — FD-36: bank-mijoz CSV / XLSX (hujjat №, STIR, hisob raqami). Bankning aniq formati hali yo'q (F0.8 namunasi), shuning uchun
//   sarlavha qatori o'zbekcha / ruscha nomlar bo'yicha topiladi, topilmasa yoki xato bo'lsa — ustunlarni qo'lda tanlash (RK-21).
//   Fayl faqat brauzerda o'qiladi; serverga tayyor qatorlar va fayl xeshi (SHA-256) boradi — fayl o'zi saqlanmaydi.
//   Faqat mavjud komponentlar (.modal-*, .btn, .chip, .tablewrap) — yangi CSS yo'q.
//   Kirish:  openBank(ctx, o) — o: { today }
//            Sof funksiyalar (fin-bank.test.mjs): decodeBytes, splitCsv, parseNum, parseDay, normHead, detectHeader, findBalances,
//            findAccount, buildLines, checkBalance, bankPayload, fmtAcc, BANK_FIELDS.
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
  return rows.filter(r => r.some(c => String(c).trim() !== ''));
}

// Summa: «1 234 567,89», «1,234,567.89», «1234567.89», «(100)», «-100», bo'linmas bo'shliq. Bo'sh / «-» → null.
export function parseNum(v) {
  if (typeof v === 'number') return Number.isFinite(v) ? Math.round(v * 100) / 100 : null;
  let s = String(v == null ? '' : v).replace(/[\s  ']/g, '').replace(/(so['‘’]?m|сум|uzs)$/i, '');
  if (s === '' || s === '-' || s === '—') return null;
  let neg = false;
  if (/^\(.*\)$/.test(s)) { neg = true; s = s.slice(1, -1); }
  if (/^[-−]/.test(s)) { neg = true; s = s.slice(1); }
  const lc = s.lastIndexOf(','), ld = s.lastIndexOf('.');
  if (lc >= 0 && ld >= 0) s = lc > ld ? s.replace(/\./g, '').replace(',', '.') : s.replace(/,/g, '');
  else if (lc >= 0) s = /,\d{3}$/.test(s) && (s.match(/,/g) || []).length > 1 ? s.replace(/,/g, '') : s.replace(',', '.');
  if (!/^\d+(\.\d+)?$/.test(s)) return null;
  const n = Math.round(parseFloat(s) * 100) / 100;
  return neg ? -n : n;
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
  { k: 'docNo', t: 'Hujjat №', syn: ['номер документа', '№ документа', '№ док', 'номер док', 'док №', 'n док', 'hujjat raqami', 'hujjat №', 'hujjat', '№'] },
  { k: 'partyMfo', t: 'Tomon MFO', syn: ['мфо банка корреспондента', 'мфо корреспондента', 'мфо', 'mfo'] },
  { k: 'partyStir', t: 'Tomon STIR', syn: ['инн корреспондента', 'инн', 'stir', 'inn'] },
  { k: 'partyAccount', t: 'Tomon hisob raqami', syn: ['счет корреспондента', 'расчетный счет', 'счет', 'р/с', 'hisob raqami', 'hisob'] },
  { k: 'partyName', t: 'Tomon nomi', syn: ['наименование корреспондента', 'корреспондент', 'получатель / плательщик', 'плательщик / получатель', 'наименование',
      'получатель', 'плательщик', 'kontragent', "qabul qiluvchi", "to'lovchi", 'nomi', 'tomon'] },
  { k: 'debit', t: 'Chiqim (debet)', syn: ['оборот по дебету', 'оборот дебет', 'дебет', 'расход', 'списано', 'debet', 'chiqim'] },
  { k: 'credit', t: 'Kirim (kredit)', syn: ['оборот по кредиту', 'оборот кредит', 'кредит', 'приход', 'зачислено', 'kredit', 'kirim'] },
  { k: 'amount', t: 'Summa (bitta ustun, chiqim — minus)', syn: ['сумма', 'summa'] },
  { k: 'purpose', t: 'To‘lov maqsadi', syn: ['назначение платежа', 'назначение', 'детали платежа', "to'lov maqsadi", 'maqsad', 'izoh'] },
];
const SKIP_HEAD = /банк[аеу]? (получател|плательщик|корреспондент)|наименование банка|bank nomi|остаток|qoldiq/;

// Sarlavha qatorini topish (birinchi 40 qator): eng ko'p ustun nomi mos kelgan qator. Natija: { row, map: {maydon: ustun}, score }.
export function detectHeader(rows) {
  let best = { row: -1, map: {}, score: 0 };
  const lim = Math.min((rows || []).length, 40);
  for (let r = 0; r < lim; r++) {
    const map = {}; let score = 0;
    (rows[r] || []).forEach((cell, c) => {
      const h = normHead(cell);
      if (!h || h.length > 60 || SKIP_HEAD.test(h)) return;
      for (const f of BANK_FIELDS) {
        if (map[f.k] != null) continue;
        if (f.syn.some(s => h === s || (s.length > 2 && (h.startsWith(s + ' ') || h.endsWith(' ' + s) || h.includes(' ' + s + ' '))))) { map[f.k] = c; score++; break; }
      }
    });
    const ok = map.day != null && (map.amount != null || map.debit != null || map.credit != null);
    if (ok && score > best.score) best = { row: r, map, score };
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
export function findAccount(rows, headerRow, want) {
  const set = new Set();
  (rows || []).slice(0, headerRow >= 0 ? headerRow : 15).forEach(row => (row || []).forEach(cell => {
    (String(cell == null ? '' : cell).replace(/[\s ]/g, '').match(/\d{20,}/g) || []).forEach(m => { if (m.length === 20) set.add(m); });
  }));
  if (want && set.has(want)) return want;
  return set.size === 1 ? [...set][0] : '';
}

// Qatorlar → server so'rovi qatorlari. Sanasi yo'q qator (jami, bo'sh, izoh) — o'tkazib yuboriladi va sanaladi.
export function buildLines(rows, headerRow, map, o) {
  const swap = !!(o && o.swap), lines = [], skipped = [];
  const cell = (row, k) => (map[k] == null || map[k] === '' ? '' : row[map[k]]);
  const txt = (row, k) => String(cell(row, k) == null ? '' : cell(row, k)).replace(/\s+/g, ' ').trim();
  for (let r = headerRow + 1; r < (rows || []).length; r++) {
    const row = rows[r] || [];
    const day = parseDay(cell(row, 'day'));
    if (!day) { if (row.some(c => String(c).trim() !== '')) skipped.push({ row: r + 1, why: 'sana yo‘q' }); continue; }
    let dir = '', amount = null;
    const de = parseNum(cell(row, 'debit')), cr = parseNum(cell(row, 'credit')), am = parseNum(cell(row, 'amount'));
    if (map.debit != null || map.credit != null) {
      if (de && cr) { skipped.push({ row: r + 1, why: 'debet va kredit ikkalasi to‘ldirilgan' }); continue; }
      if (de) { dir = 'out'; amount = Math.abs(de); } else if (cr) { dir = 'in'; amount = Math.abs(cr); }
    } else if (am) { dir = am < 0 ? 'out' : 'in'; amount = Math.abs(am); }
    if (!dir || !amount) { skipped.push({ row: r + 1, why: 'summa yo‘q' }); continue; }
    if (swap) dir = dir === 'in' ? 'out' : 'in';
    const stir = digits(cell(row, 'partyStir')), acc = digits(cell(row, 'partyAccount')), mfo = digits(cell(row, 'partyMfo'));
    lines.push({ row: r + 1, day, dir, amount, docNo: txt(row, 'docNo').slice(0, 60), partyName: txt(row, 'partyName').slice(0, 300),
      partyStir: /^(\d{9}|\d{14})$/.test(stir) ? stir : '', partyAccount: /^\d{20}$/.test(acc) ? acc : '', partyMfo: /^\d{5}$/.test(mfo) ? mfo : '',
      purpose: txt(row, 'purpose').slice(0, 1000) });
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
  const rows = A.map(a => `<tr><td data-label="Hisob"><b>${esc(a.name)}</b>${a.active ? '' : ' ' + chip('nofaol', '#667085', '#F2F4F7')}<div class="small muted">${esc(fmtAcc(a.account))} · MFO ${esc(a.mfo)}${a.bankName ? ' · ' + esc(a.bankName) : ''}</div></td>
      <td data-label="Qatorlar">${esc(String(num(a.lineCount)))}${a.lastDay ? `<div class="small muted">oxirgi: ${esc(dmy(a.lastDay))}</div>` : ''}</td>
      <td data-label="Qoldiq" style="text-align:right;white-space:nowrap">${a.balance == null ? '<span class="small muted">boshlang‘ich qoldiq kiritilmagan</span>' : esc(som(a.balance))}</td>
      <td data-label="" style="white-space:nowrap;text-align:right">${a.active ? `<button class="btn gold" data-up="${esc(a.id)}">⬆ Yuklash</button> ` : ''}<button class="btn ghost2" data-ln="${esc(a.id)}">Qatorlar</button>${ST.canEditAccounts ? ` <button class="btn ghost2" data-ed="${esc(a.id)}">Tahrirlash</button>` : ''}</td></tr>`).join('');
  const imps = I.slice(0, 15).map(i => { const a = accById(i.accountId);
    return `<tr><td data-label="Yuklandi" style="white-space:nowrap">${esc(tkd(i.createdAt))}<div class="small muted">${esc(i.createdByName || '')}</div></td>
      <td data-label="Hisob / fayl">${esc(a ? a.name : i.accountId)}<div class="small muted">${esc(i.fileName || '')}</div></td>
      <td data-label="Davr" style="white-space:nowrap">${esc(dmy(i.periodFrom))} — ${esc(dmy(i.periodTo))}</td>
      <td data-label="Qatorlar">${esc(String(i.linesNew))} yangi${i.linesDup ? ` · ${esc(String(i.linesDup))} takror` : ''}${i.linesEarly ? ` · ${esc(String(i.linesEarly))} 2027 gacha` : ''}</td>
      <td data-label="Tekshiruv">${i.balanceCheck === 'ok' ? chip('qoldiq ✓', '#067647', '#ECFDF3') : i.balanceCheck === 'mismatch' ? chip('qoldiq farqi ' + som(i.balanceDiff), '#B42318', '#FEF3F2') : chip('qoldiqsiz', '#667085', '#F2F4F7')}
        ${i.chainCheck === 'gap' ? chip('uzilish ' + som(i.chainDiff), '#B54708', '#FEF3E2') : ''}${i.note ? `<div class="small muted">${esc(i.note)}</div>` : ''}</td></tr>`; }).join('');
  $('#modal').innerHTML = `<div class="modal-h"><h3>🏦 Bank ko‘chirmasi</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Bank-mijoz tizimidan olingan ko‘chirma fayli (CSV yoki Excel) yuklanadi: avval tekshiriladi (takror qatorlar, qoldiq, qo‘lda kiritilgan yozuvlar), keyin tasdiqlansa yoziladi. Bir fayl qayta yuklansa hech narsa qo‘shilmaydi. Ko‘chirma 2027-01-01 dan boshlab yuritiladi.</div>
      ${A.length ? `<div class="tablewrap" style="margin-top:10px"><table><thead><tr><th>Hisob</th><th>Qatorlar</th><th style="text-align:right">Hisoblangan qoldiq</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>`
        : `<div class="empty" style="margin-top:10px">Bank hisob raqami hali kiritilmagan.${ST.canEditAccounts ? '' : ' Uni buxgalter yoki Direktor kiritadi.'}</div>`}
      ${ST.canEditAccounts ? '<div style="margin-top:8px"><button class="btn ghost2" id="bk-add">＋ Hisob raqami qo‘shish</button></div>' : ''}
      ${imps ? `<div class="small" style="font-weight:700;margin-top:14px">Oxirgi yuklashlar</div><div class="tablewrap" style="margin-top:6px;max-height:300px;overflow:auto"><table><thead><tr><th>Yuklandi</th><th>Hisob / fayl</th><th>Davr</th><th>Qatorlar</th><th>Tekshiruv</th></tr></thead><tbody>${imps}</tbody></table></div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="bk-close">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#bk-close').onclick = C.closeModal;
  const add = $('#bk-add'); if (add) add.onclick = () => openAccount(null);
  $('#modal').querySelectorAll('[data-ed]').forEach(b => b.onclick = () => openAccount(accById(b.dataset.ed)));
  $('#modal').querySelectorAll('[data-up]').forEach(b => b.onclick = () => openUpload(accById(b.dataset.up)));
  $('#modal').querySelectorAll('[data-ln]').forEach(b => b.onclick = () => openLines(accById(b.dataset.ln)));
}

// ---------------------------------------------------------------- hisob raqami
function openAccount(a) {
  const isNew = !a, locked = !!a && num(a.lineCount) > 0;
  $('#modal').innerHTML = `<div class="modal-h"><h3>${isNew ? 'Yangi bank hisobi' : 'Bank hisobi'}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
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
      <div class="small muted" style="margin-top:6px">Boshlang‘ich qoldiq kiritilsa, har yangi ko‘chirmaning kirish qoldig‘i oldingi qatorlar bilan solishtiriladi (yetishmayotgan ko‘chirma bo‘lsa — ogohlantiradi).${locked ? ' Ko‘chirma yuklangani uchun hisob raqami va boshlanish sanasi o‘zgarmaydi.' : ''}</div>
      ${isNew ? '' : `<label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:10px"><input type="checkbox" id="ba-act" style="${CHK}"${a.active ? ' checked' : ''}><span><b>Faol</b> — nofaol hisobga ko‘chirma yuklanmaydi</span></label>`}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="ba-back">← Orqaga</button><button type="button" class="btn gold" id="ba-save">Saqlash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#ba-back').onclick = drawHome;
  let busy = false;
  $('#ba-save').onclick = async () => {
    if (busy) return;
    const ob = $('#ba-open').value.trim(), on = ob === '' ? null : parseNum(ob);
    if (ob !== '' && on == null) { C.toast('Boshlang‘ich qoldiqni son bilan yozing', true); return; }
    const p = { name: $('#ba-name').value.trim(), account: digits($('#ba-acc').value), mfo: digits($('#ba-mfo').value), bankName: $('#ba-bank').value.trim(),
      startDate: $('#ba-start').value || '2027-01-01', openingBalance: on };
    if (!isNew) { p.id = a.id; p.rev = num(a.rev); p.active = $('#ba-act').checked; }
    if (!/^\d{20}$/.test(p.account)) { C.toast('Hisob raqami — 20 ta raqam', true); return; }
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
async function readFile(file) {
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
  const S = { file: null, rows: null, hash: '', head: null, map: {}, swap: false, opening: null, closing: null, fileAccount: '', res: null };
  $('#modal').innerHTML = `<div class="modal-h"><h3>⬆ Ko‘chirma yuklash</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div><b>${esc(acc.name)}</b> <span class="small muted">${esc(fmtAcc(acc.account))}</span></div>
      ${lbl('Fayl <span class="muted" style="font-weight:500">— bank-mijozdan: CSV yoki Excel (XLSX)</span>', `<input id="bu-file" type="file" accept=".csv,.txt,.xlsx,.xls,.xlsm" style="${FLD}">`)}
      <div id="bu-map"></div>
      <div id="bu-res" style="margin-top:10px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="bu-back">← Orqaga</button><button type="button" class="btn ghost2" id="bu-check" disabled>Tekshirish</button><button type="button" class="btn gold" id="bu-go" disabled>Yuklash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#bu-back').onclick = drawHome;
  const parsed = () => buildLines(S.rows, S.head, S.map, { swap: S.swap });
  const drawMap = () => {
    const P = parsed(), bal = checkBalance(P.lines, S.opening, S.closing);
    const cols = (S.rows[S.head] || []).map((h, i) => ({ i, t: `${i + 1}: ${String(h).slice(0, 40) || '(bo‘sh)'}` }));
    $('#bu-map').innerHTML = `<div class="small" style="margin-top:10px;background:#eef3f1;border-radius:10px;padding:10px 12px">
        Sarlavha qatori: <b>${S.head + 1}</b> · o‘qilgan qatorlar: <b>${P.lines.length}</b>${P.skipped.length ? ` · o‘tkazib yuborilgan: ${P.skipped.length} (jami, bo‘sh yoki summasiz qatorlar)` : ''}
        · kirim <b>${esc(som(bal.inSum))}</b> · chiqim <b>${esc(som(bal.outSum))}</b>${S.fileAccount ? ` · fayldagi hisob: ${esc(fmtAcc(S.fileAccount))}` : ''}</div>
      <details style="margin-top:8px"${S.headScore < 3 ? ' open' : ''}><summary class="small" style="cursor:pointer;font-weight:700">Ustunlar (avtomatik aniqlandi — xato bo‘lsa shu yerda tanlang)</summary>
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
    $('#bu-map').querySelectorAll('[data-fld]').forEach(s => s.onchange = () => { S.map[s.dataset.fld] = s.value === '' ? null : +s.value; S.res = null; drawMap(); drawRes(); });
    $('#bu-head').onchange = () => { const h = Math.max(1, Math.min(S.rows.length, parseInt($('#bu-head').value, 10) || 1)) - 1; S.head = h; S.res = null; drawMap(); drawRes(); };
    $('#bu-swap').onchange = () => { S.swap = $('#bu-swap').checked; S.res = null; drawMap(); drawRes(); };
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
        <td data-label="Holat">${stc[x.status] || esc(x.status)}${x.manual ? `<div class="small" style="color:#B54708">qo‘lda kiritilgan bo‘lishi mumkin: ${esc(x.manual.label)} (${esc(dmy(x.manual.day))})</div>` : ''}</td></tr>`; }).join('');
    const mism = b.check === 'mismatch';
    $('#bu-res').innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">
        <b>${esc(String(cn.new))}</b> ta yangi qator${cn.dup ? `, <b>${esc(String(cn.dup))}</b> ta oldin yuklangan (takror — qo‘shilmaydi)` : ''}${cn.early ? `, <b>${esc(String(cn.early))}</b> ta hisob boshlanishidan oldingi (o‘tkazib yuboriladi)` : ''}.
        ${cn.manual ? `<br><b>${esc(String(cn.manual))}</b> ta qator qo‘lda kiritilgan yozuvga o‘xshaydi (xarajat hujjati, kassa orderi yoki to‘lov) — ikki marta hisoblanmasligi uchun belgilab qo‘yiladi.` : ''}</div>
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
    const p = bankPayload({ accountId: acc.id, fileName: S.file.name, fileHash: S.hash, fileAccount: S.fileAccount, opening: S.opening, closing: S.closing,
      lines: P.lines, dryRun: dry, ignoreBalance: ign, note });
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
    if (H.row < 0) { S.head = 0; S.map = {}; S.headScore = 0; C.toast('Sarlavha qatori topilmadi — ustunlarni qo‘lda tanlang', true); }
    else { S.head = H.row; S.map = H.map; S.headScore = H.score; }
    const B = findBalances(S.rows); S.opening = B.opening; S.closing = B.closing;
    S.fileAccount = findAccount(S.rows, S.head, acc.account); S.swap = false;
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
    catch (e) { b.disabled = false; C.toast(hint(e) === 'fin:bank_balance' ? errText(e) + ' — sababini yozib, «baribir yuklash» belgisini qo‘ying' : 'Xatolik: ' + errText(e), true); return; }
    if (!r) { b.disabled = false; return; }
    C.toast(r.importId ? `Yuklandi ✓ ${r.counts.new} ta yangi qator` : 'Yangi qator yo‘q — hech narsa qo‘shilmadi');
    try { await reload(); } catch (_) { /* eski holat */ }
    drawHome();
  };
}

// ---------------------------------------------------------------- qatorlar
function openLines(acc) {
  if (!acc) return;
  const today = O.today || ST.today || '';
  const from0 = acc.lastDay ? acc.lastDay.slice(0, 8) + '01' : (today ? today.slice(0, 8) + '01' : '2027-01-01'), to0 = acc.lastDay || today || '2027-01-31';
  $('#modal').innerHTML = `<div class="modal-h"><h3>Ko‘chirma qatorlari</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div><b>${esc(acc.name)}</b> <span class="small muted">${esc(fmtAcc(acc.account))}</span></div>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:0 10px">
        ${lbl('Davr boshi', `<input id="bl-from" type="date" min="2027-01-01" value="${esc(from0 < '2027-01-01' ? '2027-01-01' : from0)}" style="${FLD}">`)}
        ${lbl('Davr oxiri', `<input id="bl-to" type="date" min="2027-01-01" value="${esc(to0 < '2027-01-01' ? '2027-01-31' : to0)}" style="${FLD}">`)}
      </div>
      <div style="margin-top:8px"><button type="button" class="btn ghost2" id="bl-load">Ko‘rsatish</button></div>
      <div id="bl-body" style="margin-top:10px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="bl-back">← Orqaga</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#bl-back').onclick = drawHome;
  const load = async () => {
    const from = $('#bl-from').value, to = $('#bl-to').value;
    if (!isDay(from) || !isDay(to) || from > to) { C.toast('Davrni to‘g‘ri tanlang', true); return; }
    $('#bl-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
    let L; try { L = await C.rpc('fin_bank_lines', { p_account: acc.id, p_from: from, p_to: to }); }
    catch (e) { $('#bl-body').innerHTML = ''; C.toast(errText(e), true); return; }
    let inS = 0, outS = 0;
    const tr = (L || []).map(l => { if (l.dir === 'in') inS += num(l.amount); else outS += num(l.amount);
      return `<tr><td data-label="Sana" style="white-space:nowrap">${esc(dmy(l.day))}</td><td data-label="Hujjat">${esc(l.docNo || '')}</td>
        <td data-label="Tomon / maqsad">${esc(l.partyName || '')}${l.counterpartyName ? ` <span class="small" style="color:#175CD3">→ ${esc(l.counterpartyName)}</span>` : ''}${l.partyStir ? `<div class="small muted">STIR ${esc(l.partyStir)}</div>` : ''}<div class="small muted">${esc(l.purpose || '')}</div></td>
        <td data-label="Kirim" style="text-align:right;white-space:nowrap">${l.dir === 'in' ? esc(som(l.amount)) : ''}</td><td data-label="Chiqim" style="text-align:right;white-space:nowrap">${l.dir === 'out' ? esc(som(l.amount)) : ''}</td>
        <td data-label="Izoh">${l.manualRef ? `<span class="small" style="color:#B54708">qo‘lda: ${esc(l.manualRef.label || '')}</span>` : ''}</td></tr>`; }).join('');
    $('#bl-body').innerHTML = tr ? `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${esc(String(L.length))} ta qator · kirim <b>${esc(som(inS))}</b> · chiqim <b>${esc(som(outS))}</b></div>
      <div class="tablewrap" style="max-height:420px;overflow:auto;margin-top:8px"><table><thead><tr><th>Sana</th><th>Hujjat</th><th>Tomon / maqsad</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th><th></th></tr></thead><tbody>${tr}</tbody></table></div>`
      : '<div class="empty">Bu davrda qator yo‘q.</div>';
  };
  $('#bl-load').onclick = load;
  load();
}
