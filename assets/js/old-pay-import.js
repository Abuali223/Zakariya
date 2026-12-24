// =====================================================================
// old-pay-import.js — «Eski sanali tushum» → GOOGLE SHEETS'DAN IMPORT (egasi, 2026-12-24). admin.html kerak bo'lganda import() bilan yuklaydi.
//   Jadval yopiq (sahifada Google ruxsati yo'q) — foydalanuvchi uni .xlsx qilib yuklab oladi va shu oynada tanlaydi. Fayl FAQAT brauzerda
//   o'qiladi; serverga faqat odam belgilagan qatorlar ketadi (migration/old-pay.sql: fin_old_pay_site / _import / _batch_void).
//   Bosqichlar (sof funksiyalar, sinovi — old-pay-import.test.mjs, ma'lumotlar to'qima):
//     parseBook(wb, cfg)      — «<oy> tushum» varaqlari → to'lovlar: bir katakdagi «=960000+1940000» — ikki to'lov; sanalar matnidan ajratiladi;
//     matchStudent(it, idx)   — ID topildi VA ism o'xshash — aniq; qolgani — odam tanlaydi (taxmin qilinmaydi);
//     reconcile(items, …)     — saytdagi tushumlar bilan birma-bir solishtirish. Natija: have (saytda bor), new (yo'q, kiritsa bo'ladi),
//                               ask (odam qarori kerak — sababi bilan), out (sana oralig'idan tashqari).
//   Faqat «new» qatorlar oldindan belgilanadi; yozishdan oldin soni va jami so'raladi. Kassa qoldig'i o'zgarmaydi.
//   Qator izi (h) — oy + ID + ism + usul + summa + tartib: o'sha faylni qayta import qilish takror yozmaydi (server ham tekshiradi).
// =====================================================================
export const METHOD_LBL = { cash: 'Naqd', terminal: 'Terminal', click: 'Click', uzum: 'Uzum', bank: 'Bank o‘tkazmasi' };
const MONTHS = [['yanvar', 'январ'], ['fevral', 'феврал'], ['mart', 'март'], ['aprel', 'апрел'], ['may', 'май'], ['iyun', 'июн'], ['iyul', 'июл'],
  ['avgust', 'август'], ['sentyabr', 'sentabr', 'сентябр', 'сентабр'], ['oktyabr', 'oktabr', 'октябр', 'октабр'], ['noyabr', 'ноябр'], ['dekabr', 'декабр']];
export const MONTH_UZ = ['Yanvar', 'Fevral', 'Mart', 'Aprel', 'May', 'Iyun', 'Iyul', 'Avgust', 'Sentabr', 'Oktabr', 'Noyabr', 'Dekabr'];
const p2 = n => String(n).padStart(2, '0');
const DAY = 864e5, ms = d => Date.parse(d + 'T00:00:00Z');
export const dayDiff = (a, b) => Math.round((ms(a) - ms(b)) / DAY);
const isoOk = (y, m, d) => { const t = new Date(Date.UTC(y, m - 1, d)); return t.getUTCFullYear() === y && t.getUTCMonth() === m - 1 && t.getUTCDate() === d ? `${y}-${p2(m)}-${p2(d)}` : ''; };
const dmy = d => String(d || '').split('-').reverse().join('.');
const monIdx = s => Number(s.slice(0, 4)) * 12 + Number(s.slice(5, 7));
// Jadval yili: iyul–dekabr — boshlangan yil (iyul va avgustda yangi o'quv yiliga oldindan to'lanadi), yanvar–iyun — keyingi yil
const yearOf = (m, y0) => (m >= 7 ? y0 : y0 + 1);

// ---------- Ism ----------
const CYR = { а: 'a', б: 'b', в: 'v', г: 'g', ғ: 'g', д: 'd', е: 'e', ё: 'yo', ж: 'j', з: 'z', и: 'i', й: 'y', к: 'k', қ: 'q', л: 'l', м: 'm', н: 'n', о: 'o', ў: 'o', п: 'p', р: 'r',
  с: 's', т: 't', у: 'u', ф: 'f', х: 'x', ҳ: 'h', ц: 'ts', ч: 'ch', ш: 'sh', щ: 'sh', ъ: '', ы: 'i', ь: '', э: 'e', ю: 'yu', я: 'ya' };
export function nameTokens(s) {
  return String(s == null ? '' : s).toLowerCase().replace(/[ʻʼ'‘’`´ʹ′‛]/g, '').replace(/[а-яёғқҳў]/g, c => (c in CYR ? CYR[c] : c))
    .replace(/x/g, 'h').replace(/q/g, 'k').replace(/[^a-z]+/g, ' ').trim().split(' ').filter(t => t.length > 1 && !/^(ogli|ugli|kizi|kiz)$/.test(t));
}
export function lev(a, b) {
  let prev = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) { const cur = [i];
    for (let j = 1; j <= b.length; j++) cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    prev = cur; }
  return prev[b.length];
}
const tokScore = (a, b) => { if (a === b) return 1; const n = Math.min(a.length, b.length); if (n < 4) return 0; const d = lev(a, b);
  return d <= 1 ? 0.9 : (d === 2 && n >= 7 ? 0.8 : 0); };
// 0…1: qisqaroq ismning nechta so'zi ikkinchisida topildi (tartibi farqsiz). Bitta so'zli ism — hech qachon 0.5 dan oshmaydi.
export function nameScore(A, B) {
  if (!A.length || !B.length) return 0;
  const [s, l] = A.length <= B.length ? [A, B] : [B, A], used = new Set(); let sum = 0;
  for (const t of s) { let best = 0, at = -1; l.forEach((u, i) => { if (!used.has(i)) { const q = tokScore(t, u); if (q > best) { best = q; at = i; } } }); if (at >= 0) { used.add(at); sum += best; } }
  const r = sum / s.length; return s.length < 2 ? r * 0.5 : r;
}

// ---------- Summa ----------
// Katak → to'lovlar: { parts: [summa…], bad } . Faqat «+» li formula bo'linadi; boshqa formula — bitta qiymat; SUM(…) — total: true.
export function cellParts(cell) {
  if (!cell) return { parts: [] };
  const f = String(cell.f == null ? '' : cell.f).replace(/\s/g, '').replace(/^=/, ''), v = cell.v;
  if (/^\+?\d+(\.\d+)?(\+\d+(\.\d+)?)+$/.test(f)) {
    const parts = f.replace(/^\+/, '').split('+').map(Number).filter(x => x > 0), sum = parts.reduce((a, b) => a + b, 0);
    if (typeof v !== 'number' || Math.abs(sum - v) < 0.5) return { parts };
    return { parts: v > 0 ? [v] : [], bad: true };
  }
  if (/[a-z]+\(/i.test(f) && /^(sum|sumif|sumifs|subtotal)\(/i.test(f)) return { parts: [], total: true };
  if (typeof v === 'number') return v > 0 ? { parts: [v] } : { parts: [], minus: v < 0 };
  const t = String(v == null ? '' : v).replace(/[\s\u00a0\u202f]/g, '').replace(/(so.?m|сум|uzs)\.?$/i, '');
  if (!t) return { parts: [] };
  if (/^\d+(\+\d+)*$/.test(t)) return { parts: t.split('+').map(Number).filter(x => x > 0) };
  if (/^\d{1,3}([.,]\d{3})+$/.test(t)) return { parts: [Number(t.replace(/[.,]/g, ''))] };
  return { parts: [], bad: /\d/.test(t) };
}

// ---------- Sana ----------
// «Payment Date» katagi → { list: [{ d: 'YYYY-MM-DD', sure }], rest } ; month — varaq oyi (1…12), y0 — o'quv yili boshlangan yil.
//   sure = yozilgani shubhasiz: kun va oy bor, yil o'quv yiliga mos (yoki yozilmagan), varaq oyidan 2 oydan uzoq emas.
export function parseDates(cell, month, y0) {
  if (!cell || cell.v == null || cell.v === '') return { list: [], rest: '' };
  const base = `${yearOf(month, y0)}-${p2(month)}`, near = (d, n) => Math.abs(monIdx(d) - monIdx(base)) <= n;
  const isDate = cell.t === 'd' || (cell.t === 'n' && cell.v > 40000 && cell.v < 60000);
  if (isDate) {   // haqiqiy sana katagi: Google AQSh tartibida o'qigan bo'lishi mumkin («07.12» → 12-iyul)
    const t = cell.t === 'd' ? new Date(cell.v) : new Date(Date.UTC(1899, 11, 30) + Math.floor(cell.v) * DAY);
    const d = t.toISOString().slice(0, 10), m = Number(d.slice(5, 7)), k = Number(d.slice(8, 10)), sw = k <= 12 && k !== m ? isoOk(yearOf(k, y0), k, m) : '';
    const a = near(d, 1), b = !!sw && near(sw, k === 7 || k === 8 ? 2 : 1);   // iyul–avgust — oldindan to'lov bo'lishi mumkin: ikkalasi ham ehtimol — odam tasdiqlaydi
    if (a && !b) return { list: [{ d, sure: true }], rest: '' };
    if (b && !a) return { list: [{ d: sw, sure: false }], rest: '' };
    return { list: a || near(d, 2) ? [{ d, sure: !b && near(d, 2) }] : [], rest: a ? '' : d };
  }
  let s = String(cell.v).trim(); const list = [];
  const push = (k, m, y) => { k = Number(k); m = Number(m); if (!(m >= 1 && m <= 12 && k >= 1 && k <= 31)) return false;
    const yy = yearOf(m, y0), d = isoOk(yy, m, k); if (!d) return false;
    const given = y == null || y === '' ? yy : (String(y).length === 2 ? 2000 + Number(y) : Number(y));
    list.push({ d, sure: given === yy && near(d, 2) }); return true; };
  s = s.replace(/(^|[^\d.])(\d{1,2})\.(\d{2})(\d{2})(?![\d.])/g, (q, a, k, m, y) => (push(k, m, y) ? a + ' ' : q));   // 29.0926
  s = s.replace(/(^|[^\d])(\d{1,2})([./,\-])(\d{1,2})(?:\3(\d{4,5}|2\d)(?!\d))?(?=[^\d]|$)/g, (q, a, k, x, m, y) => (push(k, m, y) ? a + ' ' : q));
  const rest = /\d/.test(s) ? s.replace(/\s+/g, ' ').trim() : '';
  if (rest) list.forEach(x => { x.sure = false; });
  return { list, rest };
}

// ---------- Varaqlar ----------
const txt = c => String(c && c.v != null ? c.v : '').replace(/\s+/g, ' ').trim();
export function sheetMonth(name) {
  const n = String(name || '').toLowerCase().replace(/[ʻʼ'‘’`]/g, ''); if (!/tushum|тушум|kirim|кирим|приход|поступл/.test(n)) return 0;
  const i = MONTHS.findIndex(a => a.some(w => n.includes(w))); return i + 1;
}
const COLS = [['id', /student\s*id|o.?quvchi\s*id|^id$/], ['name', /student\s*name|^(ism|f\.?i\.?|фио|исм|ф\.?и)/], ['cls', /class|grade|sinf|синф|класс/], ['date', /payment\s*date|to.?lov\s*sana|^sana|^дата|^сана/],
  ['note', /receipt|note|izoh|изоҳ|примеч/], ['cash', /paid.*cash|^naqd|^налич/], ['terminal', /paid.*pos|terminal|терминал/], ['click', /paid.*click|^click|^клик/], ['uzum', /paid.*uzum|^uzum|^узум/], ['bank', /paid.*(bank|transfer)|^bank|^банк|перечис/]];
export function headerCols(cells) {
  const c = {}; cells.forEach((h, i) => { const t = String(h || '').trim().toLowerCase(); if (!t) return; const k = COLS.find(([key, re]) => c[key] == null && re.test(t)); if (k) c[k[0]] = i; });
  return c;
}
const PAYCOLS = ['cash', 'terminal', 'click', 'uzum', 'bank'];
export const cleanId = v => String(v == null ? '' : v).toUpperCase().replace(/\s+/g, '');
// 22 belgili iz: ikki mustaqil 53-bitli xesh (faqat takrorni tanish uchun — sir emas)
export function rowHash(s) {
  const one = seed => { let a = 0xdeadbeef ^ seed, b = 0x41c6ce57 ^ seed;
    for (let i = 0; i < s.length; i++) { const c = s.charCodeAt(i); a = Math.imul(a ^ c, 2654435761); b = Math.imul(b ^ c, 1597334677); }
    a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909); b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
    return (4294967296 * (2097151 & b) + (a >>> 0)).toString(36).padStart(11, '0'); };
  return one(1) + one(7919);
}
const colL = i => { let s = ''; for (i++; i > 0; i = Math.floor((i - 1) / 26)) s = String.fromCharCode(65 + (i - 1) % 26) + s; return s; };

// wb — SheetJS kitobi; cfg: { from, to } (saytdagi oraliq). → { items, sheets: [{ name, month, n, sum }], problems: [matn] }
export function parseBook(wb, cfg) {
  const items = [], sheets = [], problems = [], seen = new Map(), y0 = Number(String(cfg.from).slice(0, 4));
  const mFrom = monIdx(cfg.from), mTo = monIdx(cfg.to), names = (wb && wb.SheetNames) || [];
  const open = name => { const ws = wb.Sheets[name], ref = /^[A-Z]+\d+:([A-Z]+)(\d+)$/.exec((ws && ws['!ref']) || ''); if (!ref) return null;
    const nCol = [...ref[1]].reduce((a, ch) => a * 26 + ch.charCodeAt(0) - 64, 0), nRow = Number(ref[2]), at = (i, r) => (i == null ? undefined : ws[colL(i) + r]);
    for (let r = 1; r <= Math.min(nRow, 10); r++) { const c = headerCols(Array.from({ length: nCol }, (_, i) => txt(at(i, r)))); if (c.name != null && PAYCOLS.some(k => c[k] != null)) return { hr: r, c, nRow, at }; }
    return { hr: 0, c: {}, nRow, at }; };
  // O'tgan o'quv yili jadvali (iyul – avgust shu yilniki, sentyabr – dekabr esa o'tgan yilniki): fevral–iyun varaqlari to'lgan bo'ladi —
  //   shu yil jadvalida ular hali bo'sh. Bunday faylda yili yozilmagan sentyabr–dekabr varag'i shu yilniki deb olinmaydi.
  const lastYear = names.some(n => { const m = sheetMonth(n), S = m >= 2 && m <= 6 ? open(n) : null; if (!S || !S.hr) return false;
    for (let r = S.hr + 1; r <= S.nRow; r++) if (txt(S.at(S.c.name, r)) && PAYCOLS.some(k => cellParts(S.at(S.c[k], r)).parts.length)) return true; return false; });
  for (const name of names) {
    const month = sheetMonth(name); if (!month) continue;
    const mi = monIdx(`${yearOf(month, y0)}-${p2(month)}`); if (mi < mFrom || mi > mTo) continue;
    const S = open(name); if (!S) continue;
    const { hr, c, nRow, at } = S;
    if (!hr) { problems.push(`«${name}» varag‘ida ustunlar topilmadi (Student Name, Paid - Cash …) — o‘qilmadi`); continue; }
    const miss = PAYCOLS.filter(k => c[k] == null); if (miss.length) problems.push(`«${name}»: ${miss.map(k => METHOD_LBL[k]).join(', ')} ustuni topilmadi`);
    if (c.date == null) problems.push(`«${name}»: «Payment Date» ustuni topilmadi — sanalarni o‘zingiz kiritasiz`);
    const own = [], years = { ok: 0, bad: 0 }; let minus = 0, bad = 0;
    for (let r = hr + 1; r <= nRow; r++) {
      const pays = [], id = cleanId(txt(at(c.id, r))), nm = txt(at(c.name, r)); let odd = false;
      for (const k of PAYCOLS) { const q = cellParts(at(c[k], r)); if (q.minus) minus++; if (q.bad) { odd = true; if (!q.parts.length) bad++; } q.parts.forEach(a => pays.push({ method: k, amount: Math.round(a * 100) / 100, k: q.parts.length })); }
      if (!pays.length) continue;
      const dc = at(c.date, r), D = parseDates(dc, month, y0), raw = dc && dc.v != null ? (typeof dc.v === 'number' && dc.v > 40000 ? dmy(new Date(Date.UTC(1899, 11, 30) + Math.floor(dc.v) * DAY).toISOString().slice(0, 10)) : txt(dc)) : '';
      (raw.match(/20\d\d(?!\d)/g) || []).forEach(y => { const n = Number(y); if (n === y0 || n === y0 + 1) years.ok++; else years.bad++; });
      const L = D.list, same = L.length > 0 && L.every(x => x.d === L[0].d), single = new Set(pays.map(p => p.method)).size === 1;
      pays.forEach((p, i) => {
        let d = '', sure = false, cand = [...new Set(L.map(x => x.d))];
        if (same && (pays.length === 1 || !single || L.length === pays.length)) { d = L[0].d; sure = L.every(x => x.sure); }   // bitta to'lov; yoki bir kunda bir necha usul
        else if (single && L.length === pays.length) { d = L[i].d; sure = L.every(x => x.sure); cand = [d]; }   // qismlar va sanalar soni teng — tartibi bilan
        else if (cand.length === 1) d = cand[0];
        own.push({ m: month, r, id, name: nm, cls: txt(at(c.cls, r)), method: p.method, amount: p.amount, date: d, dateSure: sure && !odd, cand, dateText: raw, note: txt(at(c.note, r)).slice(0, 120), part: pays.length > 1 ? `${i + 1}/${pays.length}` : '' });
      });
    }
    if (years.bad > years.ok) { problems.push(`«${name}»: sanalar boshqa yilniki (${y0} emas) — varaq o‘qilmadi. Shu o‘quv yili jadvalini tanlang`); continue; }
    if (lastYear && month >= 9 && own.length && !years.ok) { problems.push(`«${name}»: fayl o‘tgan o‘quv yilinikiga o‘xshaydi va sanalarda yil yozilmagan — varaq o‘qilmadi`); continue; }
    if (minus) problems.push(`«${name}»: ${minus} ta minus summa (qaytarish) import qilinmaydi`);
    if (bad) problems.push(`«${name}»: ${bad} ta katakdagi summa o‘qilmadi — ularni qo‘lda kiriting`);
    for (const it of own) {
      const key = [mi, it.id, nameTokens(it.name).join(' '), it.method, it.amount].join('|'), n = (seen.get(key) || 0) + 1; seen.set(key, n);
      it.h = rowHash(key + '|' + n); it.ym = `${yearOf(month, y0)}-${p2(month)}`; items.push(it);
    }
    sheets.push({ name, month, n: own.length, sum: own.reduce((a, x) => a + x.amount, 0) });
  }
  if (!sheets.length && !problems.length) problems.push('Faylda «Iyul tushum», «Sentyabr tushum» kabi varaqlar topilmadi');
  return { items, sheets, problems };
}

// ---------- O'quvchi ----------
export function studentIndex(students) {
  const list = (students || []).map(s => ({ sid: String(s.studentId || s._id || s.id), name: String(s.name || ''), t: nameTokens(s.name), cls: `${Number(s.grade) || 0}${s.classLetter || s.track || ''}` }));
  const byId = new Map(); list.forEach(s => { const k = cleanId(s.sid); byId.set(k, byId.has(k) ? null : s); });   // bir xil ID ikki marta — ishonilmaydi
  return { list, byId };
}
// → { sid, cand: [o'quvchi…], why }: sid faqat ID topilib, ism ham o'xshaganda; aks holda cand — tanlash uchun taklif.
export function matchStudent(it, idx) {
  const t = nameTokens(it.name), hit = it.id ? idx.byId.get(cleanId(it.id)) : undefined;
  if (hit && nameScore(t, hit.t) >= 0.85) return { sid: hit.sid, cand: [], why: '' };
  const cand = idx.list.map(s => [nameScore(t, s.t), s]).filter(x => x[0] >= 0.6).sort((a, b) => b[0] - a[0]).slice(0, 4).map(x => x[1]);
  if (hit && !cand.includes(hit)) cand.push(hit);
  return { sid: '', cand, why: !it.name ? 'jadvalda ism yo‘q' : hit ? `${it.id} saytda boshqa ism bilan: ${hit.name}` : it.id ? `${it.id} saytda topilmadi` : 'jadvalda ID yo‘q' };
}

// ---------- Solishtirish ----------
// site — fin_old_pay_site javobi; choice: Map h → { sid, date } (odam tanlagani). Natija elementlari: { it, st, sid, date, why: [matn], block, pays: [mos to'lovlar], known }
//   block — o'quvchi yoki sana tanlanmaguncha belgilab bo'lmaydi.
export function reconcile(items, site, idx, choice) {
  const P = (site.pays || []).map(a => ({ id: a[0], sid: a[1], day: a[2], amount: Number(a[3]), method: a[4], old: !!a[5], used: null }));
  const byId = new Map(P.map(p => [p.id, p])), bySid = new Map(); P.forEach(p => { if (!bySid.has(p.sid)) bySid.set(p.sid, []); bySid.get(p.sid).push(p); });
  const voided = new Set((site.voided || []).map(x => String(x).replace(/_\d+$/, ''))), kassa = new Set(site.kassaDays || []);
  const imported = new Map(); P.forEach(p => { if (p.id.startsWith('man_old_i')) imported.set(p.id.slice(9, 31), p); });
  const rows = items.map(it => { const ch = (choice && choice.get(it.h)) || {}, m = ch.sid ? { sid: ch.sid, cand: [], why: '' } : matchStudent(it, idx);
    return { it, st: '', sid: m.sid, cand: m.cand, picked: !!ch.sid, date: ch.date || it.date, dateSure: !!ch.date || it.dateSure, why: m.why ? ['O‘quvchini tanlang: ' + m.why] : [], block: !m.sid, pays: [], known: [] }; });
  const take = (row, ps, why) => { row.st = 'have'; row.pays = ps; if (why) row.why = [why]; ps.forEach(p => { p.used = row; }); };
  rows.forEach(r => { const p = imported.get(r.it.h); if (p && byId.has(p.id)) { r.sid = p.sid; r.block = false; take(r, [p], 'Avval shu jadvaldan import qilingan'); } });
  // qator sanasi bilan to'lov kuni orasidagi kunlar (sana noaniq — eng yaqini; sana yo'q — varaq oyidan tashqaridagi kunlar)
  const dist = (r, p) => { const L = r.date ? [r.date] : r.it.cand; if (L.length) return Math.min(...L.map(d => Math.abs(dayDiff(d, p.day))));
    const a = r.it.ym + '-01', b = new Date(ms(a) + 31 * DAY).toISOString().slice(0, 8) + '01'; return p.day < a ? dayDiff(a, p.day) : p.day >= b ? dayDiff(p.day, b) + 1 : 0; };
  const groups = new Map(); rows.forEach(r => { if (r.sid && !r.st) { if (!groups.has(r.sid)) groups.set(r.sid, []); groups.get(r.sid).push(r); } });
  for (const [sid, R] of groups) {
    const S = bySid.get(sid) || [], free = () => S.filter(p => !p.used), open = () => R.filter(r => !r.st);
    const pass = (lim, sameM) => { const E = []; open().forEach(r => free().forEach(p => { if (Math.abs(p.amount - r.it.amount) < 0.5 && (!sameM || p.method === r.it.method)) { const d = dist(r, p); if (d <= lim) E.push([d + (p.method === r.it.method ? 0 : 0.5), r, p]); } }));
      E.sort((a, b) => a[0] - b[0]).forEach(([, r, p]) => { if (!r.st && !p.used) take(r, [p]); }); };
    pass(3, true); pass(3, false); pass(10, false);
    // bitta sayt to'lovi = shu qatordagi bir necha qism (yoki aksi): yig'indisi teng va sanasi yaqin
    const byRow = new Map(); open().forEach(r => { const k = r.it.m + ':' + r.it.r; byRow.set(k, (byRow.get(k) || []).concat(r)); });
    for (const G of byRow.values()) if (G.length > 1) { const sum = G.reduce((a, r) => a + r.it.amount, 0), p = free().find(x => Math.abs(x.amount - sum) < 0.5 && G.some(r => dist(r, x) <= 10));
      if (p) G.forEach(r => take(r, [p], 'Saytda bitta to‘lov bo‘lib yozilgan')); }
    for (const r of open()) { const F = free().filter(p => dist(r, p) <= 10); let hit = null;
      for (let i = 0; i < F.length && !hit; i++) for (let j = i + 1; j < F.length && !hit; j++) { const s = F[i].amount + F[j].amount; if (Math.abs(s - r.it.amount) < 0.5) hit = [F[i], F[j]]; else for (let k = j + 1; k < F.length && !hit; k++) if (Math.abs(s + F[k].amount - r.it.amount) < 0.5) hit = [F[i], F[j], F[k]]; }
      if (hit) take(r, hit, 'Saytda bo‘lib-bo‘lib yozilgan'); }
    for (const r of open()) { r.known = S.filter(p => Math.abs(p.amount - r.it.amount) < 0.5).map(p => p.id);
      const near = free().filter(p => dist(r, p) <= 45), eq = near.filter(p => Math.abs(p.amount - r.it.amount) < 0.5);
      if (eq.length) { r.pays = eq; r.why.push('Saytda shu summa boshqa sanada bor: shu to‘lov emasligini tekshiring'); }
      else if (near.length) { r.pays = near; r.why.push('Saytda jadvalga mos kelmagan to‘lovi bor: o‘sha to‘lov emasligini tekshiring'); } }
  }
  for (const r of rows) { if (r.st) continue;
    if (r.sid) {
      const eq = p => !p.used && p.sid !== r.sid && Math.abs(p.amount - r.it.amount) < 0.5, a = P.filter(p => eq(p) && !p.sid && p.method === r.it.method && dist(r, p) <= 5), b = a.length ? [] : P.filter(p => eq(p) && p.sid && p.method === r.it.method && r.it.method !== 'cash' && dist(r, p) <= 1);
      if (a.length) { r.pays = r.pays.concat(a); r.why.push('Saytda shu summadagi biriktirilmagan to‘lov bor: avval «To‘lovlar»da uni o‘quvchiga biriktiring'); }
      else if (b.length) { r.pays = r.pays.concat(b); r.why.push('Shu kuni shu summa boshqa o‘quvchiga yozilgan bo‘lishi mumkin'); }
    }
    if (!r.date) { r.block = true; r.why.push(r.it.cand.length > 1 ? 'Sanani tanlang: jadvalda bir nechta sana bor' : 'Sanani kiriting: jadvalda aniq emas'); }
    else if (!r.dateSure) { r.block = true; r.why.push('Sanani tasdiqlang: jadvalda aniq emas'); }
    else if (r.date < site.from || r.date > site.to) { r.st = 'out'; r.block = true; r.why = [r.date < site.from ? `Sana ${dmy(site.from)} dan oldin: bu oyna qabul qilmaydi` : 'Sana hali ochiq emas: bugungi va keyingi to‘lovlar oddiy «To‘lov» orqali kiritiladi']; continue; }
    if (r.date && kassa.has(r.date) && r.it.method === 'cash') r.why.push('Naqd va kassa ishlagan kun: pul kassada tursa, uni oddiy «To‘lov» orqali kiriting');
    if (voided.has('man_old_i' + r.it.h)) r.why.push('Avval import qilinib, bekor qilingan');
    r.st = r.why.length ? 'ask' : 'new';
  }
  // Jadvalda bir to'lov ikki qatorda (yoki ikki varaqda) turgan bo'lishi mumkin: o'quvchi, summa, usul va sana bir xil
  const twin = new Map(); rows.forEach(r => { if (!r.sid || !r.date || r.st === 'out') return; const k = [r.sid, r.it.amount, r.it.method, r.date].join('|'), w = twin.get(k);
    if (!w) twin.set(k, r); else if ((w.it.r !== r.it.r || w.it.m !== r.it.m) && r.st !== 'have') { r.st = 'ask'; r.why.push(`Jadvalda xuddi shu to‘lov yana bor: ${MONTH_UZ[w.it.m - 1]}, ${w.it.r}-qator`); } });
  // Qarzidan ortiq: shu o'quvchining kiritiladigan to'lovlari joriy qarzidan oshsa — ortig'i avans bo'ladi, odam ko'rsin
  const bySidNew = new Map(); rows.forEach(r => { if (r.st === 'new') bySidNew.set(r.sid, (bySidNew.get(r.sid) || []).concat(r)); });
  for (const [sid, R] of bySidNew) { const d = (site.debts || {})[sid] || [0, 0], debt = Math.max(0, Number(d[0]) - Number(d[1])), sum = R.reduce((a, r) => a + r.it.amount, 0);
    if (sum > debt + 0.5) R.forEach(r => { r.st = 'ask'; r.over = true; r.why.push(`Qarzidan ortiq (qarzi ${fmt(debt)}): ortig‘i avans bo‘ladi`); }); }
  return rows;
}
export const fmt = v => String(Math.round(Number(v) || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
export const chunks = (a, n) => { const o = []; for (let i = 0; i < a.length; i += n) o.push(a.slice(i, i + n)); return o; };
export const toPayload = r => ({ h: r.it.h, sid: r.sid, amount: r.it.amount, method: r.it.method, date: r.date, known: r.known,
  note: `Google Sheets, ${MONTH_UZ[r.it.m - 1]}, ${r.it.r}-qator${r.it.part ? ` (${r.it.part})` : ''}${r.it.note ? `: ${r.it.note}` : ''}`, imp: { m: r.it.ym, r: String(r.it.r), id: r.it.id } });

// ---------- Oyna ----------
// o: { students, min (yopilgan oylardan keyingi birinchi kun), onDone() } — onDone oyna yopilganda, biror narsa yozilgan / bekor qilingan bo'lsa.
const TABS = [['new', 'Kiritishga tayyor'], ['ask', 'Tekshirish kerak'], ['have', 'Saytda bor'], ['out', 'Oraliqdan tashqari']];
const PAGE = 100, CHUNK = 20;
export async function openOldPayImport(ctx, o) {
  const { $, esc, toast, rpc, openModal, closeModal, SESSION } = ctx, som = v => fmt(v) + ' so‘m', idx = studentIndex(o.students), nameOf = new Map(idx.list.map(s => [s.sid, s]));
  const errTxt = e => { const t = String((e && (e.message || e.code)) || e || 'xato'); return /PGRST202|could not find the function/i.test(t + ((e && e.code) || '')) ? 'server hali yangilanmagan: import funksiyasi yo‘q' : t; };
  let SITE = null, BOOK = null, fileName = '', ROWS = [], tab = 'new', shown = PAGE, busy = false, changed = false, batch = '', gen = 0; const choice = new Map(), tick = new Map(), errs = new Map();
  const sum = a => a.reduce((x, r) => x + r.it.amount, 0), of = st => ROWS.filter(r => r.st === st), can = r => (r.st === 'new' || r.st === 'ask') && !r.block;
  const on = r => can(r) && (tick.has(r.it.h) ? tick.get(r.it.h) : r.st === 'new'), picked = () => ROWS.filter(on);
  $('#modal').innerHTML = `<div class="modal-h"><h3>Eski tushumlarni Google Sheets’dan import qilish</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" style="background:#E8F1FD;color:#175CD3;border-radius:10px;padding:10px 12px"><b>Kassaga ta’sir qilmaydi.</b> Google Sheets’da jadvalni oching → «Файл» (Fayl) → «Скачать» (Yuklab olish) → «Microsoft Excel (.xlsx)». Yuklangan faylni shu yerda tanlang. Avval nima saytda bor, nima yo‘qligi ko‘rsatiladi; siz tasdiqlamaguncha hech narsa yozilmaydi.</div>
      <div style="margin-top:10px"><input type="file" id="oi-file" accept=".xlsx,.xls" disabled></div>
      <div id="oi-prev" style="margin-top:8px"></div>
      <div id="oi-body" style="margin-top:10px"><div class="small muted">Saytdagi tushumlar o‘qilmoqda…</div></div>
      <datalist id="oi-dl">${idx.list.map(s => `<option value="${esc(`${s.name} · ${s.cls} · ${s.sid}`)}"></option>`).join('')}</datalist>
    </div>
    <div class="modal-f"><span class="small" id="oi-tot" style="margin-right:auto"></span><button type="button" class="btn ghost" id="m-cancel">Yopish</button><button type="button" class="btn gold" id="oi-go" disabled>Kiritish</button></div>`;
  const done = () => { if (busy) { toast('Yozish tugashini kuting', true); return; } gen++; closeModal(); if (changed && o.onDone) o.onDone(); };
  openModal('wide'); $('#m-x').onclick = done; $('#m-cancel').onclick = done;
  const alive = g => g === gen && !!$('#oi-body');

  const loadSite = async () => { const x = await rpc('fin_old_pay_site', {}); if (!x || !x.ok) throw new Error('saytdagi tushumlar o‘qilmadi'); if (o.min && o.min > x.from) x.from = o.min; SITE = x; };
  const drawPrev = () => { const el = $('#oi-prev'), B = (SITE && SITE.batches) || []; if (!el) return;
    el.innerHTML = B.length ? `<details><summary class="small" style="font-weight:700;cursor:pointer">Avvalgi importlar (${B.length})</summary>${B.map(b => `<div class="small" style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:4px 0;border-top:1px solid var(--border-2)"><span>${esc(new Date(b.at).toLocaleString('ru-RU', { timeZone: 'Asia/Tashkent', dateStyle: 'short', timeStyle: 'short' }))} · <b>${b.n} ta · ${som(b.sum)}</b>${b.by ? ` · ${esc(b.by)}` : ''}</span>${SESSION.isAdmin ? `<button type="button" class="btn sm ghost2" data-oiv="${esc(b.batch)}">Importni bekor qilish</button>` : ''}</div>`).join('')}${SESSION.isAdmin ? '' : '<div class="small muted">Importni Direktor bekor qiladi.</div>'}</details>` : '';
    el.querySelectorAll('[data-oiv]').forEach(b => { b.onclick = () => voidBatch(B.find(x => x.batch === b.dataset.oiv)); }); };
  const calc = () => { ROWS = BOOK && SITE ? reconcile(BOOK.items, SITE, idx, choice) : []; };

  const stuCell = r => { const s = r.sid && nameOf.get(r.sid), back = r.picked || choice.get(r.it.h) ? ` <button type="button" class="btn sm ghost2" data-oir="${esc(r.it.h)}">O‘zgartirish</button>` : '';
    if (r.sid) return `<b>${esc(s ? s.name : r.sid)}</b> <span class="muted">${esc(s ? s.cls + ' · ' : '')}${esc(r.sid)}</span>${back}`;
    return `${r.cand.map(c => `<button type="button" class="btn sm ghost2" style="margin:0 4px 4px 0" data-ois="${esc(r.it.h)}" data-sid="${esc(c.sid)}">${esc(c.name)} · ${esc(c.cls)} · ${esc(c.sid)}</button>`).join('')}<input type="text" list="oi-dl" data-oiq="${esc(r.it.h)}" placeholder="Boshqa: ism yoki ID…" style="padding:6px 8px;border:1px solid var(--border);border-radius:8px;font:inherit;width:100%">`; };
  const dateCell = r => { if (r.st === 'have') return esc(r.pays.map(p => dmy(p.day)).join(', '));
    if (r.st !== 'ask' || (r.date && r.dateSure)) return esc(dmy(r.date));
    return `${r.it.cand.map(d => `<button type="button" class="btn sm ghost2" style="margin:0 4px 4px 0" data-oid="${esc(r.it.h)}" data-d="${esc(d)}">${esc(dmy(d))}</button>`).join('')}<input type="date" data-oix="${esc(r.it.h)}" min="${esc(SITE.from)}" max="${esc(SITE.to)}" value="" style="padding:6px 8px;border:1px solid var(--border);border-radius:8px;font:inherit">${r.it.dateText ? `<div class="muted">jadvalda: ${esc(r.it.dateText)}</div>` : ''}`; };
  const whyCell = r => { const e = errs.get(r.it.h); return `${e ? `<div style="color:#B42318">Yozilmadi: ${esc(e)}</div>` : ''}${r.why.map(w => `<div>${esc(w)}</div>`).join('')}${r.st !== 'have' && r.pays.length ? `<div class="muted">Saytda: ${r.pays.slice(0, 4).map(p => esc(`${dmy(p.day)} · ${METHOD_LBL[p.method] || p.method} · ${fmt(p.amount)}${p.sid && p.sid !== r.sid ? ` · ${(nameOf.get(p.sid) || {}).name || p.sid}` : ''}`)).join('; ')}</div>` : ''}`; };
  const foot = () => { const p = picked(), b = $('#oi-go'); if (!b) return; $('#oi-tot').innerHTML = p.length ? `Belgilangan: <b>${p.length} ta · ${som(sum(p))}</b>` : ''; b.textContent = p.length ? `Kiritish (${p.length} ta)` : 'Kiritish'; b.disabled = busy || !p.length || !!(SITE && SITE.closed); };
  const draw = () => { const el = $('#oi-body'); if (!el) return; drawPrev();
    if (SITE && SITE.closed) { el.innerHTML = '<div class="small" style="color:#B42318">31.12 holati tasdiqlangan — eski sanali tushum endi kiritilmaydi.</div>'; foot(); return; }
    if (!BOOK) { el.innerHTML = '<div class="small muted">Faylni tanlang.</div>'; foot(); return; }
    calc(); const L = of(tab), noStu = of('ask').filter(r => !r.sid).length, noDate = of('ask').filter(r => r.sid && r.block).length;
    el.innerHTML = `<div class="small"><b>${esc(fileName)}</b>: ${BOOK.sheets.map(s => `${esc(MONTH_UZ[s.month - 1])} — ${s.n} ta, ${som(s.sum)}`).join('; ')}</div>
      ${BOOK.problems.map(p => `<div class="small" style="color:#B54708">${esc(p)}</div>`).join('')}
      <div style="display:flex;flex-wrap:wrap;gap:6px;margin:10px 0">${TABS.map(([k, t]) => { const a = of(k); return `<button type="button" class="btn sm ${tab === k ? 'gold' : 'ghost2'}" data-oit="${k}">${t}: ${a.length} ta · ${som(sum(a))}</button>`; }).join('')}</div>
      ${tab === 'ask' && L.length ? `<div class="small muted" style="margin-bottom:6px">Bu yerda oldindan hech narsa belgilanmagan.${noStu ? ` O‘quvchisi tanlanadigan: ${noStu} ta.` : ''}${noDate ? ` Sanasi tanlanadigan: ${noDate} ta.` : ''} Saytda yo‘qligiga ishonsangiz, qatorni belgilang.</div>` : ''}
      ${tab === 'have' && L.length ? '<div class="small muted" style="margin-bottom:6px">Bu to‘lovlar saytda topildi va qayta yozilmaydi.</div>' : ''}
      ${tab === 'out' && L.length ? `<div class="small muted" style="margin-bottom:6px">Oyna ${esc(dmy(SITE.from))} – ${esc(dmy(SITE.to))} sanalarini qabul qiladi. Bu qatorlar yozilmaydi.</div>` : ''}
      ${L.length ? `<div class="tablewrap" style="max-height:52vh;overflow:auto"><table class="small"><thead><tr><th>${tab === 'new' ? `<input type="checkbox" id="oi-all" title="Hammasi" ${L.every(on) ? 'checked' : ''}>` : ''}</th><th>Jadvalda</th><th>Saytdagi o‘quvchi</th><th>${tab === 'have' ? 'Saytdagi sana' : 'Sana'}</th><th>Usul</th><th style="text-align:right">Summa</th><th>Izoh</th></tr></thead><tbody>
        ${L.slice(0, shown).map(r => `<tr><td>${r.st === 'new' || r.st === 'ask' ? `<input type="checkbox" data-oic="${esc(r.it.h)}" ${on(r) ? 'checked' : ''} ${can(r) ? '' : 'disabled'}>` : ''}</td><td>${esc(r.it.name || '—')} <span class="muted">${esc(r.it.cls)} ${esc(r.it.id)}<br>${esc(MONTH_UZ[r.it.m - 1])}, ${r.it.r}-qator${r.it.part ? ` (${esc(r.it.part)})` : ''}</span></td><td>${stuCell(r)}</td><td>${dateCell(r)}</td><td>${esc(METHOD_LBL[r.it.method])}</td><td style="text-align:right;white-space:nowrap"><b>${fmt(r.it.amount)}</b></td><td>${whyCell(r)}</td></tr>`).join('')}</tbody></table></div>
        ${L.length > shown ? `<button type="button" class="btn sm ghost2" id="oi-more" style="margin-top:6px">Yana ${Math.min(PAGE, L.length - shown)} ta (jami ${L.length})</button>` : ''}` : '<div class="small muted">Bu guruhda qator yo‘q.</div>'}`;
    const each = (q, f) => el.querySelectorAll(q).forEach(f), put = (h, x) => { if (busy) return; choice.set(h, Object.assign({}, choice.get(h), x)); redraw(); };
    each('[data-oit]', b => { b.onclick = () => { tab = b.dataset.oit; shown = PAGE; draw(); }; });
    each('[data-oic]', b => { b.onchange = () => { tick.set(b.dataset.oic, b.checked); foot(); }; });
    each('[data-ois]', b => { b.onclick = () => put(b.dataset.ois, { sid: b.dataset.sid }); });
    each('[data-oid]', b => { b.onclick = () => put(b.dataset.oid, { date: b.dataset.d }); });
    each('[data-oix]', b => { b.onblur = () => { const d = b.value; if (!d) return; if (d < SITE.from || d > SITE.to) { toast(`Sana ${dmy(SITE.from)} – ${dmy(SITE.to)} oralig‘ida bo‘lsin`, true); return; } put(b.dataset.oix, { date: d }); }; });
    each('[data-oiq]', b => { b.onchange = () => { const id = b.value.split(' · ').pop().trim(), s = nameOf.get(id) || idx.byId.get(cleanId(id)); if (s) put(b.dataset.oiq, { sid: s.sid }); else toast('O‘quvchini ro‘yxatdan tanlang', true); }; });
    each('[data-oir]', b => { b.onclick = () => { if (busy) return; choice.delete(b.dataset.oir); tick.delete(b.dataset.oir); redraw(); }; });
    if ($('#oi-all')) $('#oi-all').onchange = e => { L.forEach(r => tick.set(r.it.h, e.target.checked)); draw(); };
    if ($('#oi-more')) $('#oi-more').onclick = () => { shown += PAGE; redraw(); };
    foot(); };
  const redraw = () => { const w = $('#oi-body .tablewrap'), y = w ? w.scrollTop : 0; draw(); const n = $('#oi-body .tablewrap'); if (n) n.scrollTop = y; };

  $('#oi-file').onchange = async e => { const f = e.target.files && e.target.files[0]; if (!f || busy) return; const g = gen;
    if (!globalThis.XLSX) { toast('Excel o‘qigich hali yuklanmadi — sahifani yangilang', true); return; }
    if (f.size > 15e6) { toast('Fayl juda katta (15 MB dan oshmasin)', true); return; }
    $('#oi-body').innerHTML = '<div class="small muted">Fayl o‘qilmoqda…</div>'; BOOK = null; choice.clear(); tick.clear(); errs.clear(); batch = '';
    try { const wb = globalThis.XLSX.read(new Uint8Array(await f.arrayBuffer()), { type: 'array' }); if (!alive(g)) return; BOOK = parseBook(wb, { from: SITE.from, to: SITE.to }); fileName = f.name; tab = 'new'; shown = PAGE; draw(); if (!of('new').length && of('ask').length) { tab = 'ask'; draw(); } }
    catch (x) { if (alive(g)) $('#oi-body').innerHTML = `<div class="small" style="color:#B42318">Fayl o‘qilmadi: ${esc(errTxt(x))}. Google Sheets’dan .xlsx qilib yuklab oling.</div>`; } };

  $('#oi-go').onclick = async () => { if (busy) return; const P = picked(); if (!P.length) return;
    if (!globalThis.navigator.onLine) { toast('Internet yo‘q', true); return; }
    const by = Object.keys(METHOD_LBL).map(k => [k, P.filter(r => r.it.method === k)]).filter(x => x[1].length).map(([k, a]) => `• ${METHOD_LBL[k]}: ${a.length} ta · ${som(sum(a))}`).join('\n');
    if (!globalThis.confirm(`${P.length} ta to‘lov, jami ${som(sum(P))} saytga yoziladi.\n\n${by}\n\nKassa qoldig‘i o‘zgarmaydi. Ota-onalarga xabar ketmaydi. Davom etasizmi?`)) return;
    busy = true; foot(); $('#oi-file').disabled = true; errs.clear(); if (!batch) batch = 'imp_' + Date.now().toString(36) + Math.random().toString(36).slice(2, 10).padEnd(8, '0');
    let ok = 0, bad = 0, stop = ''; const g = gen;
    try { for (const part of chunks(P, CHUNK)) { $('#oi-tot').textContent = `Yozilmoqda: ${ok + bad} / ${P.length}. Oynani yopmang.`;
      const x = await rpc('fin_old_pay_import', { p: { batch, rows: part.map(toPayload) } }), seen = new Set(((x && x.rows) || []).map(q => q.h));
      for (const q of (x && x.rows) || []) { if (q.ok) { ok++; changed = true; } else { bad++; errs.set(q.h, q.reason === 'dup' ? 'shu summa yaqin sanada saytda paydo bo‘lgan' : (q.msg || q.reason || 'server rad etdi')); tick.set(q.h, false); } }
      part.forEach(r => { if (!seen.has(r.it.h)) { bad++; errs.set(r.it.h, 'javob kelmadi'); } }); } }
    catch (e) { stop = errTxt(e); changed = true; }
    try { await loadSite(); } catch (e) { stop = stop || errTxt(e); SITE = null; }
    busy = false; if (!stop) batch = ''; if (!alive(g)) return;
    if (!SITE) { BOOK = null; $('#oi-body').innerHTML = '<div class="small" style="color:#B42318">Natijani o‘qib bo‘lmadi. Oynani yopib, qaytadan oching va faylni yana tanlang: yozilganlari «Saytda bor» bo‘lib chiqadi.</div>'; foot(); return; }
    $('#oi-file').disabled = false; if (bad) tab = P.some(r => errs.has(r.it.h) && r.st === 'new') ? 'new' : 'ask'; draw();
    toast(stop ? `To‘xtadi: ${stop}. Yozilganlari «Saytda bor»da — «Kiritish»ni qayta bosing, takror yozilmaydi` : `Yozildi: ${ok} ta${bad ? `, yozilmadi: ${bad} ta (sababi qatorda)` : ' ✓'}`, !!(stop || bad)); };

  const voidBatch = async b => { if (!b || busy) return; const why = globalThis.prompt(`Import bekor qilinadi: ${b.n} ta · ${som(b.sum)}.\nSababi:`); if (why == null) return; if (why.trim().length < 3) { toast('Sababni yozing', true); return; }
    busy = true; foot(); const skip = [], g = gen; let n = 0, stop = '', first = '';
    try { for (;;) { $('#oi-tot').textContent = `Bekor qilinmoqda: ${n} / ${b.n}. Oynani yopmang.`; const x = await rpc('fin_old_pay_batch_void', { p: { batch: b.batch, reason: why.trim(), skip } }); n += x.done; changed = true; (x.failed || []).forEach(f => { skip.push(f.id); first = first || f.msg; }); if (!x.left || (!x.done && !(x.failed || []).length)) break; } }
    catch (e) { stop = errTxt(e); }
    try { await loadSite(); } catch (e) { stop = stop || errTxt(e); }
    busy = false; if (!alive(g)) return; draw();
    toast(stop ? `To‘xtadi: ${stop}. ${n} ta bekor qilindi — qayta bosing` : skip.length ? `${n} ta bekor qilindi, ${skip.length} tasi bo‘lmadi: ${first}` : `${n} ta bekor qilindi ✓`, !!(stop || skip.length)); };

  const g0 = gen;
  try { await loadSite(); if (!alive(g0)) return; $('#oi-file').disabled = !!SITE.closed; draw(); }
  catch (e) { if (alive(g0)) $('#oi-body').innerHTML = `<div class="small" style="color:#B42318">Import ochilmadi: ${esc(errTxt(e))}</div>`; }
}
