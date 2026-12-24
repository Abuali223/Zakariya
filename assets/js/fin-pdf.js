// =====================================================================
// PDF yuklab olish (egasi, 2026-12-25: «Maktab hujjatlarini yuklab olishda PDF shaklida ham yuklab olish imkoni bo'lsin»).
//   Excel / CSV beradigan har bir joyda yonida «⬇ PDF»: AYNAN o'sha varaqlar ({ name, rows, cols }) — o'sha ma'lumot, o'sha huquq va
//   FD-28 niqobi — A4 PDF faylga aylantiriladi va saqlanadi (chop etish oynasi emas, fayl). Serverga yangi so'rov turi yo'q.
//   Kutubxona: vendor/jspdf (jsPDF 4.2.1, MIT) + vendor/dejavu (DejaVu Sans Condensed, qisqartirilgan) — faqat tugma bosilganda yuklanadi.
//   Matn — faqat lotin harflarida (latinPrint, egasi 2026-12-18). Raqam bo'linmaydi; sig'magan keng jadval ustunlar bo'yicha bo'lib chiqadi.
// Eksport: savePdf(C, sheets, fileName, opts), listSheet, buildPdf, layoutSheet, classify, cellText, pdfName.
// =====================================================================

const MM = 72 / 25.4;                             // jsPDF birligi — pt
const PAGE = { p: [595.28, 841.89], l: [841.89, 595.28] };
const M = { x: 10 * MM, top: 10 * MM, bottom: 13 * MM };
const PADX = 2.6, PADY = 2.2, LH = 1.22;
const FONT = 'DejaVu';
const TOTAL = /^(jami|umumiy|sof pul|sof natija|natija|balans|aylanma|davr (boshi|oxiri))|jami$|, jami/i;

export const pdfName = f => String(f || 'hujjat').replace(/\.(xlsx|xls|csv|pdf)$/i, '') + '.pdf';

// ---------------------------------------------------------------- katak -> matn
const isObj = c => !!c && typeof c === 'object' && !(c instanceof Date);
const raw = c => (isObj(c) ? c.v : c);
export const isNum = c => { const v = raw(c); return typeof v === 'number' && Number.isFinite(v) && !isDate(c); };
const isDate = c => c instanceof Date || (isObj(c) && typeof c.v === 'number' && /yy/i.test(String(c.z || '')));
const isEmpty = c => { const v = raw(c); return v == null || (typeof v !== 'number' && !(v instanceof Date) && String(v).trim() === ''); };
const pad2 = n => String(n).padStart(2, '0');
const isMoney = c => isObj(c) && /0\.00/.test(String(c.z || ''));
// fmt: { group — minglik ajratgich, dec — tiyin ikki xonada }
export function numText(v, fmt) {
  const f = fmt || {}, neg = v < 0, a = Math.round(Math.abs(v) * 100) / 100, w = Math.floor(a + 1e-9), t = Math.round((a - w) * 100);
  let s = String(w); if (f.group) s = s.replace(/\B(?=(\d{3})+(?!\d))/g, '\u00A0');
  if (f.dec) s += ',' + pad2(t); else if (t) s += ',' + (t % 10 ? pad2(t) : String(t / 10));
  return (neg && a ? '−' : '') + s;
}
export function cellText(c, fmt) {
  if (isEmpty(c)) return '';
  if (c instanceof Date) return `${pad2(c.getDate())}.${pad2(c.getMonth() + 1)}.${c.getFullYear()}`;
  if (isDate(c)) { const d = new Date(Date.UTC(1899, 11, 30) + Math.round(c.v) * 864e5); return `${pad2(d.getUTCDate())}.${pad2(d.getUTCMonth() + 1)}.${d.getUTCFullYear()}`; }
  if (isNum(c)) return numText(raw(c), fmt);
  return String(raw(c)).replace(/\r\n?/g, '\n').replace(/\t/g, ' ').trim();
}

// ---------------------------------------------------------------- varaq -> bloklar
// text — jadvaldan tashqari qator (sarlavha, izoh); gap — bo'sh qator; table — { head | null, rows:[{ cells, kind:'row'|'total'|'section'|'text'|'gap' }] }
//   Sarlavha qatori: varaqda ko'rsatilgan (sheet.head — qator raqami) yoki bo'sh qator / matndan keyingi, hammasi matn bo'lgan 3+ ustunli qator.
export function classify(sheet) {
  const rows = ((sheet && sheet.rows) || []).map(r => r || []), out = [];
  const hint = sheet && Number.isInteger(sheet.head) ? sheet.head : -1;
  let cur = null, prev = 'start';
  const filled = r => r.filter(c => !isEmpty(c)).length;
  const isHead = (r, i) => {
    if (hint >= 0) return i === hint;
    if (prev !== 'start' && prev !== 'gap' && prev !== 'text' && !(prev === 'row' && cur && !cur.head && r.length >= 5)) return false;   // kartochka: «Davr boshi qoldig'i» sarlavhadan oldin
    if (r.length < 3 || filled(r) < 2 || r.some(c => !isEmpty(c) && (isNum(c) || isDate(c)))) return false;
    const nx = rows.slice(i + 1).find(x => filled(x) > 1); return !!nx;
  };
  rows.forEach((r, i) => {
    const n = filled(r);
    if (!n) { if (cur) cur.rows.push({ kind: 'gap' }); else if (out.length) out.push({ type: 'gap' }); prev = 'gap'; return; }
    if (isHead(r, i)) { cur = { type: 'table', head: r, rows: [] }; out.push(cur); prev = 'head'; return; }
    if (n === 1) {
      const at = r.findIndex(c => !isEmpty(c));
      if (r.length === 1 || !isNum(r[at])) {
        const cell = r[at];
        if (cur && cur.head) cur.rows.push(r.length === 1 ? { kind: 'text', text: cell } : { kind: 'section', text: cell });
        else { cur = null; out.push({ type: 'text', text: cell }); }
        prev = 'text'; return;
      }
    }
    if (!cur) { cur = { type: 'table', head: null, rows: [] }; out.push(cur); }
    const first = r.find(c => !isEmpty(c));
    cur.rows.push({ kind: typeof raw(first) === 'string' && TOTAL.test(raw(first).trim()) ? 'total' : 'row', cells: r }); prev = 'row';
  });
  // jadval oxiridagi bo'sh qatorlar kerak emas
  out.forEach(b => { if (b.type === 'table') while (b.rows.length && b.rows[b.rows.length - 1].kind === 'gap') b.rows.pop(); });
  return out;
}

// ---------------------------------------------------------------- matnni qatorlarga bo'lish
export function wrap(text, width, meas) {
  const out = [];
  for (const para of String(text).split('\n')) {
    let line = '';
    for (const w0 of para.split(/ +/)) {
      let w = w0; const tryLine = line ? line + ' ' + w : w;
      if (meas(tryLine) <= width) { line = tryLine; continue; }
      if (line) { out.push(line); line = ''; }
      while (w && meas(w) > width) {                // juda uzun so'z (havola, kalit) — belgilab bo'linadi
        let k = w.length; while (k > 1 && meas(w.slice(0, k)) > width) k--;
        out.push(w.slice(0, k)); w = w.slice(k);
      }
      line = w;
    }
    out.push(line);
  }
  return out.length ? out : [''];
}

// ---------------------------------------------------------------- jadval o'lchamlari
function prepTable(b, tx) {
  if (!b.head) {                                     // sarlavhasiz (kalit — qiymat) jadval: butunlay bo'sh ustunlar chiqmaydi
    const used = new Set(); b.rows.forEach(r => (r.cells || []).forEach((c, i) => { if (!isEmpty(c)) used.add(i); }));
    b = { head: null, rows: b.rows.map(r => (r.cells ? { kind: r.kind, cells: [...used].sort((x, y) => x - y).map(i => r.cells[i]) } : r)) };
  }
  const nCol = Math.max(b.head ? b.head.length : 0, ...b.rows.filter(r => r.cells).map(r => r.cells.length), 1);
  const cols = [];
  for (let c = 0; c < nCol; c++) {
    const cells = b.rows.filter(r => r.cells).map(r => r.cells[c]).filter(x => !isEmpty(x)), nums = cells.filter(isNum);
    cols.push({ num: nums.length > 0 && nums.length >= cells.length / 2,
      group: nums.some(x => isMoney(x) || Math.abs(raw(x)) >= 10000), dec: nums.some(x => isMoney(x) && Math.abs(raw(x) * 100 % 100) > 0.001) });
  }
  const head = b.head ? cols.map((_, c) => tx(cellText(b.head[c]))) : null;
  const rows = b.rows.map(r => (r.cells ? { kind: r.kind, t: cols.map((k, c) => tx(cellText(r.cells[c], k))), right: cols.map((k, c) => isNum(r.cells[c])) }
    : r.kind === 'gap' ? r : { kind: r.kind, text: tx(cellText(r.text)) }));
  return { cols, head, rows };
}
function widths(T, fs, meas) {
  const maxW = (list, f) => list.reduce((m, x) => Math.max(m, f(x)), 0);
  const words = (s, bold) => maxW(String(s).split(/[\s\n]+/), w => meas(w, fs, bold));
  const lines = (s, bold) => maxW(String(s).split('\n'), w => meas(w, fs, bold));
  return T.cols.map((k, c) => {
    let nat = 6, min = 6;
    if (T.head) { nat = lines(T.head[c], true); min = words(T.head[c], true); }
    for (const r of T.rows) if (r.t && r.t[c]) {
      const b = r.kind === 'total', l = lines(r.t[c], b); nat = Math.max(nat, l);
      min = Math.max(min, r.right[c] ? l : Math.min(words(r.t[c], b), 24 * MM));
    }
    nat += 2 * PADX; min += 2 * PADX; min = Math.min(min, nat);
    return { nat, min, comfort: Math.min(nat, Math.max(min, 38 * MM)) };
  });
}
const tot = (a, k) => a.reduce((s, x) => s + x[k], 0);
// ustun kengliklari W ga: tabiiy sig'sa — ortiqchasi matn ustunlariga; sig'masa — min dan tabiiygacha ulush bilan
function fit(ws, W, stretch) {
  const nat = tot(ws, 'nat'), min = tot(ws, 'min');
  if (nat <= W) return stretch ? ws.map(x => x.nat * W / nat) : ws.map(x => x.nat);
  const base = tot(ws, 'comfort') <= W ? 'comfort' : 'min', b = tot(ws, base), room = W - b, want = nat - b;
  if (b <= W) return ws.map(x => x[base] + (want > 0 ? room * (x.nat - x[base]) / want : 0));
  return ws.map(x => x.min * W / min);
}
const PLAN = [['p', 8.5, 'comfort'], ['l', 8.5, 'comfort'], ['l', 7.5, 'comfort'], ['l', 7.5, 'min'], ['l', 6.5, 'min']];
export function choose(tables, meas) {
  for (const [o, fs, key] of PLAN) {
    const W = PAGE[o][0] - 2 * M.x;
    if (tables.every(T => tot(widths(T, fs, meas), key) <= W + 0.01)) return { o, fs };
  }
  return { o: 'l', fs: 7 };
}
// sig'magan jadval: birinchi (1–2) matn ustunlari har bo'lakda takrorlanadi, qolganlari bo'laklarga bo'linadi
export function bands(T, ws, W) {
  if (tot(ws, 'min') <= W + 0.01) return [ws.map((_, i) => i)];
  const keys = [];
  for (let i = 0; i < 2 && i < ws.length - 1; i++) { if (T.cols[i].num || tot([...keys.map(k => ws[k]), ws[i]], 'comfort') > W * 0.4) break; keys.push(i); }
  const kw = tot(keys.map(k => ws[k]), 'comfort'), out = []; let cur = [], w = kw;
  for (let i = keys.length; i < ws.length; i++) {
    if (cur.length && w + ws[i].min > W) { out.push(cur); cur = []; w = kw; }
    cur.push(i); w += ws[i].min;
  }
  if (cur.length) out.push(cur);
  return out.map(c => [...keys, ...c]);
}

// ---------------------------------------------------------------- joylashtirish: amallar ro'yxati (chizish — buildPdf)
// natija: { o, fs, pages:[ [op] ] }, op: { k:'t', x, y, s, fs, b, c } | { k:'r', x, y, w, h, f } | { k:'l', x1, y1, x2, y2 }
export function layoutSheet(sheet, meas, tx) {
  tx = tx || (s => s);
  const blocks = classify(sheet).map(b => (b.type === 'table' ? Object.assign({ type: 'table' }, prepTable(b, tx)) : b.type === 'text' ? { type: 'text', text: tx(cellText(b.text)) } : b));
  const { o, fs } = choose(blocks.filter(b => b.type === 'table'), meas), [PW, PH] = PAGE[o], W = PW - 2 * M.x, end = PH - M.bottom;
  const pages = [[]]; let y = M.top;
  const ops = () => pages[pages.length - 1];
  const newPage = () => { pages.push([]); y = M.top; };
  const text = (s, x, size, bold, color) => ops().push({ k: 't', x, y: y + size * 0.93, s, fs: size, b: !!bold, c: color || 0 });
  const para = (s, size, bold, color) => { for (const l of wrap(s, W, t => meas(t, size, bold))) { if (y + size * LH > end) newPage(); text(l, M.x, size, bold, color); y += size * LH; } y += 1.5; };
  let top = 0;                                      // sarlavha qatorlari (jadvalgacha): tashkilot, hujjat nomi (katta), davr …; 2-qator uzun bo'lsa — nom birinchisida
  if (blocks.length > 1 && blocks[0].type === 'text' && blocks[1].type === 'text' && blocks[1].text.length > 70) blocks[0].text2 = blocks[1].text2 = true;
  for (const b of blocks) {
    if (b.type === 'gap') { y += fs * 0.8; if (top) top = 9; continue; }
    if (b.type === 'text') { top++; const long2 = top <= 2 && !!b.text2, t = top === 1 ? [long2 ? 11 : 9.5, true] : top === 2 && !long2 ? [11, true] : b.text.length <= 60 && top > 8 ? [fs + 0.5, true] : [8.5, false, top > 2 ? 70 : 0]; para(b.text, ...t); continue; }
    top = 9; y += 3;
    const ws = widths(b, fs, meas), bs = bands(b, ws, W);
    bs.forEach((idx, bi) => {
      if (bi) newPage();
      if (bs.length > 1) para(`Jadval ustunlari ${bs.length} qismga bo‘lingan: ${bi + 1}-qism`, 7.5, false, 90);
      const cw = fit(idx.map(i => ws[i]), W, !!b.head), xs = []; cw.reduce((x, w, i) => { xs[i] = x; return x + w; }, M.x); const TW = cw.reduce((s, w) => s + w, 0);
      const cellLines = (arr, bold) => idx.map((c, i) => (arr[c] ? wrap(arr[c], cw[i] - 2 * PADX + 0.05, t => meas(t, fs, bold)) : []));
      const lh = fs * LH;
      const drawRow = (lines, from, to, o2) => {    // lines[ustun][qator]; from..to — sahifaga sig'adigan qatorlar
        const h = (to - from) * lh + 2 * PADY;
        if (o2.fill != null) ops().push({ k: 'r', x: M.x, y, w: TW, h, f: o2.fill });
        lines.forEach((ls, i) => ls.slice(from, to).forEach((s, j) => { if (!s) return;
          const w = meas(s, fs, o2.b), x = o2.right[i] ? xs[i] + cw[i] - PADX - w : xs[i] + PADX;
          ops().push({ k: 't', x, y: y + PADY + j * lh + fs * 0.93, s, fs, b: o2.b, c: 0 }); }));
        for (let i = 0; i <= cw.length; i++) { const x = i < cw.length ? xs[i] : M.x + TW; ops().push({ k: 'l', x1: x, y1: y, x2: x, y2: y + h }); }
        ops().push({ k: 'l', x1: M.x, y1: y, x2: M.x + TW, y2: y }, { k: 'l', x1: M.x, y1: y + h, x2: M.x + TW, y2: y + h });
        y += h;
      };
      const hl = b.head ? cellLines(b.head, true) : null, hn = hl ? Math.max(1, ...hl.map(l => l.length)) : 0;
      const head = () => { if (hl) drawRow(hl, 0, hn, { fill: 228, b: true, right: idx.map(c => b.cols[c].num) }); };
      const hh = hl ? hn * lh + 2 * PADY : 0, one = lh + 2 * PADY;
      if (y + hh + one > end) newPage();
      head();
      b.rows.forEach((r, ri) => {
        if (r.kind === 'gap') { y += fs * 0.6; return; }
        if (r.kind === 'text' || r.kind === 'section') {
          const nx = b.rows.slice(ri + 1).find(x => x.kind !== 'gap'), bold = r.kind === 'section' || r.text.length <= 40 || !!(nx && nx.t && r.text.length <= 120), ls = wrap(r.text, TW - 2 * PADX, t => meas(t, fs, bold)), h = ls.length * lh + 2 * PADY;
          if (y + h + (ri < b.rows.length - 1 ? one : 0) > end) { newPage(); if (ri < b.rows.length - 1) head(); }
          if (r.kind === 'section') { ops().push({ k: 'r', x: M.x, y, w: TW, h, f: 241 }); }
          ls.forEach((s, j) => ops().push({ k: 't', x: M.x + PADX, y: y + PADY + j * lh + fs * 0.93, s, fs, b: bold, c: 0 })); y += h; return;
        }
        const bold = r.kind === 'total', ls = cellLines(r.t, bold), n = Math.max(1, ...ls.map(l => l.length)), st = { fill: bold ? 241 : null, b: bold, right: idx.map(c => r.right[c]) };
        const room = () => Math.floor((end - y - 2 * PADY + 0.01) / lh), full = Math.floor((end - M.top - hh - 2 * PADY) / lh);
        let from = 0;
        if (n > room() && n <= full) { newPage(); head(); }
        while (from < n) {                          // sahifadan uzun qator — bo'linib davom etadi
          let k = room(); if (k < 1) { newPage(); head(); k = Math.max(1, room()); }
          const to = Math.min(n, from + k); drawRow(ls, from, to, st); from = to;
          if (from < n) { newPage(); head(); }
        }
      });
      y += 4;
    });
  }
  return { o, fs, pages };
}

// ---------------------------------------------------------------- PDF tuzish
// lib: { jsPDF, regular, bold } — shriftlar binar satr (addFileToVFS)
export function buildPdf(lib, sheets, opts) {
  const o = opts || {}, list = (sheets || []).filter(s => s && s.rows);
  const doc = new lib.jsPDF({ unit: 'pt', format: 'a4', compress: true, putOnlyUsedFonts: true });
  doc.addFileToVFS('r.ttf', lib.regular); doc.addFont('r.ttf', FONT, 'normal');
  doc.addFileToVFS('b.ttf', lib.bold); doc.addFont('b.ttf', FONT, 'bold');
  const md = {}; for (const k of ['normal', 'bold']) { doc.setFont(FONT, k); md[k] = doc.getFont(FONT, k).metadata; }
  const cw = { normal: new Map(), bold: new Map() };
  const charW = (ch, st) => { const m = cw[st]; let w = m.get(ch); if (w == null) { const g = md[st].characterToGlyph(ch.codePointAt(0)); w = g ? md[st].widthOfGlyph(g) / 1000 : 0; m.set(ch, w); } return w; };
  const meas = (s, fs, b) => { let w = 0; const st = b ? 'bold' : 'normal'; for (const ch of String(s)) w += charW(ch, st); return w * fs; };
  // shriftda yo'q belgilar (emoji) — tushib qoladi; notanish harf — «?»
  const clean = s => { let r = ''; for (const ch of s) { if (ch === '\n') r += ch; else if (md.normal.characterToGlyph(ch.codePointAt(0))) r += ch; else if (/\s/.test(ch)) r += ' '; else if (/\p{L}|\p{N}/u.test(ch)) r += '?'; } return r.replace(/ {2,}/g, ' ').trim(); };
  const tx = s => clean((o.latin || (x => x))(String(s)));
  let first = true; const marks = [];
  for (const sh of list) {
    const L = layoutSheet(sh, meas, tx);
    for (const ops of L.pages) {
      if (!first) doc.addPage('a4', L.o); else { first = false; if (L.o === 'l') { doc.addPage('a4', 'l'); doc.deletePage(1); } }
      marks.push({ n: doc.getNumberOfPages(), o: L.o, name: tx(sh.name || '') });
      doc.setLineWidth(0.35); doc.setDrawColor(150);
      for (const p of ops) if (p.k === 'r') { doc.setFillColor(p.f); doc.rect(p.x, p.y, p.w, p.h, 'F'); }
      for (const p of ops) if (p.k === 'l') doc.line(p.x1, p.y1, p.x2, p.y2);
      for (const p of ops) if (p.k === 't') { doc.setFont(FONT, p.b ? 'bold' : 'normal'); doc.setFontSize(p.fs); doc.setTextColor(p.c); doc.text(p.s, p.x, p.y); }
    }
  }
  const N = marks.length;
  marks.forEach((m, i) => { const [PW, PH] = PAGE[m.o]; doc.setPage(i + 1); doc.setFont(FONT, 'normal'); doc.setFontSize(7); doc.setTextColor(110);
    const r = `${i + 1} / ${N}`; doc.text(m.name, M.x, PH - 6.5 * MM); doc.text(r, PW - M.x - meas(r, 7), PH - 6.5 * MM); });
  doc.setProperties({ title: tx(o.title || ''), creator: 'Iqror Academy' });
  return doc;
}

// ---------------------------------------------------------------- brauzer: kutubxona (bir marta), saqlash
let LIB = null;
const url = p => new URL('../../vendor/' + p, import.meta.url).href;
const script = src => new Promise((ok, no) => { const s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = () => { s.remove(); no(new Error('yuklanmadi')); }; document.head.appendChild(s); });
const font = async f => { const r = await fetch(url('dejavu/' + f)); if (!r.ok) throw new Error('HTTP ' + r.status); const b = new Uint8Array(await r.arrayBuffer()); let s = ''; for (let i = 0; i < b.length; i += 8192) s += String.fromCharCode.apply(null, b.subarray(i, i + 8192)); return s; };
export function loadLib() {
  if (!LIB) LIB = Promise.all([font('DejaVuSansCondensed.ttf'), font('DejaVuSansCondensed-Bold.ttf'), window.jspdf ? null : script(url('jspdf/jspdf.umd.min.js'))])
    .then(([regular, bold]) => ({ jsPDF: window.jspdf.jsPDF, regular, bold }))
    .catch(() => { LIB = null; throw new Error('PDF kutubxonasi yuklanmadi — internetni tekshirib, qayta urining'); });
  return LIB;
}
// Ro'yxat (CSV beradigan joylar): sarlavha satrlari + ustun nomlari + qatorlar -> varaq
export const listSheet = (name, lines, head, rows) => { const top = (lines || []).filter(Boolean).map(x => [x]); return { name, head: top.length + 1, rows: [...top, [], head, ...rows] }; };
// sheets — Excel varaqlari (yoki bittasi); fileName — Excel / CSV fayl nomi (kengaytmasi .pdf ga almashadi, «-ismsiz» qoladi)
export async function savePdf(C, sheets, fileName) {
  const lib = await loadLib(), name = pdfName(fileName);
  await new Promise(r => setTimeout(r, 0));
  const doc = buildPdf(lib, Array.isArray(sheets) ? sheets : [sheets], { latin: C && C.latinPrint, title: name.replace(/\.pdf$/, '') });
  const a = document.createElement('a'); a.href = URL.createObjectURL(doc.output('blob')); a.download = name; document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 60000);
  return name;
}
