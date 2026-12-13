// =====================================================================
// fin-gl.js — «Bosh kitob» oynasi: OSV, kartochka, jurnal, hisob tahlili, oy yopish va maosh (moliya ish rejasi 4-bosqich, F4.6–F4.7; RP-13…16).
//   admin.html («Buxgalteriya» → «📒 Bosh kitob») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-gl-report.sql — fin_gl_osv, fin_gl_card, fin_gl_journal, fin_gl_analysis (Direktor, Moliya menejeri,
//   buxgalter); fin-gl.sql — fin_gl_entry_get, fin_gl_period_lock; fin-gl-close.sql — fin_gl_close_state / _confirm / _run (F4.5);
//   fin-gl-payroll.sql — fin_gl_payroll_state / _tax_set (F4.7, «Maosh» varag'i: server relizi ≥ 41 — o.payroll), fin-gl-sync.sql — fin_gl_sync_run.
//   Qabul zanjiri: OSV qatori → kartochka → qator → yozuv (hujjat: manba turi va ID).
//   FD-28: ism faqat Direktorga — server names beradi; boshqalarga ID (masked) va XLSX fayl nomi «-ismsiz».
//   Faqat mavjud komponentlar (.modal-*, .btn, .chip, .tablewrap) — yangi CSS yo'q. XLSX — window.XLSX (sahifada yuklangan).
//   Kirish:  openGL(ctx, o) — o: { today, isDir, payroll }
//            Sof funksiyalar (fin-gl.test.mjs): monthRange, anText, sourceLabel, kindLabel, osvSheet, cardSheet, journalSheet,
//            analysisSheet, fileName, stepLabel, mc1Label, closeSummary, payWho, paySummary, taxPayload, payrollSheet.
// =====================================================================

let C = null;
let O = {};
const SEL = { tab: 'osv', from: '', to: '', account: '', by: '', key: '', value: '', kind: '', q: '', month: '' };
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;width:100%;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const r2 = v => Math.round(num(v) * 100) / 100;
const errText = e => String((e && (e.message || e.code)) || e || 'xato');
export const som = v => { const n = r2(v), a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : ''); };
const dmy = v => { const t = String(v || ''); return /^\d{4}-\d{2}-\d{2}/.test(t) ? `${t.slice(8, 10)}.${t.slice(5, 7)}.${t.slice(0, 4)}` : t; };
const lbl = (t, inner) => `<label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;margin-top:8px">${t}${inner}</label>`;
const opt = (v, t, sel) => `<option value="${esc(v)}"${String(v) === String(sel) ? ' selected' : ''}>${esc(t)}</option>`;
const chip = (t, fg, bg, title) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent"${title ? ` title="${esc(title)}"` : ''}>${esc(t)}</span>`;
const td = (v, b) => `<td style="text-align:right;white-space:nowrap">${num(v) ? (b ? `<b>${esc(som(v))}</b>` : esc(som(v))) : ''}</td>`;

export const KEY_LBL = { S: 'O‘quvchi', E: 'Xodim', C: 'Kontragent', F: 'Ta’sischi', B: 'Bank hisobi', K: 'Kassa', CH: 'Kanal', O: 'Boshqa shaxs',
  INV: 'Faktura', PAY: 'To‘lov', M: 'Oy', P: 'Tomon', T: 'Tur', FA: 'Asosiy vosita', A: 'Material', DEP: 'Bo‘lim', TX: 'Soliq turi' };
const KIND_LBL = { auto: 'avto', manual: 'qo‘lda', opening: 'boshl. qoldiq', close: 'oy yopish', storno: 'storno', reverse: 'teskari' };
const SRC_LBL = { cash_doc: 'Kassa hujjati', cash_fix: 'Qayta tasnif (kassa)', invoice: 'Faktura', payment: 'To‘lov', credit: 'Avans (kredit)',
  bank_line: 'Bank ko‘chirmasi qatori', exp_doc: 'Xarajat hujjati', gl_close: 'Oy yopish', gl_opening: 'Boshlang‘ich qoldiq', payroll: 'Ish haqi vedomosti' };
const TABS = [['osv', 'OSV'], ['card', 'Kartochka'], ['journal', 'Jurnal'], ['analysis', 'Hisob tahlili'], ['close', 'Oy yopish'], ['payroll', 'Maosh']];
const tabs = () => TABS.filter(([k]) => k !== 'payroll' || O.payroll);

// ---------------------------------------------------------------- sof funksiyalar
export function monthRange(ym) {
  const m = /^(\d{4})-(\d{2})$/.exec(String(ym || '')); if (!m) return null;
  const y = +m[1], mo = +m[2], last = new Date(Date.UTC(y, mo, 0)).getUTCDate();
  return { from: `${m[1]}-${m[2]}-01`, to: `${m[1]}-${m[2]}-${String(last).padStart(2, '0')}` };
}
export const kindLabel = k => KIND_LBL[k] || String(k || '');
export function sourceLabel(e) {
  if (!e || !e.sourceType) return e && e.reversalOf ? 'Storno' : '—';
  return (SRC_LBL[e.sourceType] || e.sourceType) + (e.sourceId ? ' · ' + e.sourceId : '');
}
// tahlil matni: «O‘quvchi: st1 (Ism)» — ism faqat names bo'lsa (Direktor)
export function anText(an, names) {
  if (!an || typeof an !== 'object') return '';
  return Object.keys(an).sort().map(k => {
    const v = String(an[k]); const n = names && names[k] && names[k][v];
    return `${KEY_LBL[k] || k}: ${v}${n ? ' (' + n + ')' : ''}`;
  }).join('; ');
}
const keyText = (by, key, names) => !by ? '' : by === 'article' ? (key || '(statiyasiz)') : key === '' ? '(tahlilsiz)'
  : key + (names && names[by] && names[by][key] ? ' — ' + names[by][key] : '');
const head = (title, R, org) => [[org || 'Iqro Academy'], [title], [`Davr: ${dmy(R.from)} — ${dmy(R.to)}`],
  [R.masked ? 'Ismsiz nusxa (FD-28): o‘quvchi, xodim va kontragent — ID bilan' : 'To‘liq nusxa (Direktor)'], []];
export function osvSheet(R, o = {}) {
  const t = R.totals || {}, rows = [...head('Aylanma-saldo vedomosti (OSV)' + (R.account ? ` — ${R.account}` : ''), R, o.org)];
  rows.push(['Hisobvaraq', 'Nomi', ...(R.by ? [R.by === 'article' ? 'Statiya' : (KEY_LBL[R.by] || R.by)] : []),
             'Boshi Dt', 'Boshi Kt', 'Aylanma Dt', 'Aylanma Kt', 'Oxiri Dt', 'Oxiri Kt']);
  for (const x of R.rows || []) rows.push([x.account, x.name || '', ...(R.by ? [keyText(R.by, x.key, R.names)] : []),
    r2(x.oDt), r2(x.oKt), r2(x.tDt), r2(x.tKt), r2(x.cDt), r2(x.cKt)]);
  rows.push(['Jami', '', ...(R.by ? [''] : []), r2(t.oDt), r2(t.oKt), r2(t.tDt), r2(t.tKt), r2(t.cDt), r2(t.cKt)]);
  if (R.balanced != null) rows.push([], ['Balans (Σ Dt = Σ Kt)', R.balanced ? 'mos' : 'MOS EMAS']);
  return { name: 'OSV', rows, cols: [10, 40, ...(R.by ? [26] : []), 15, 15, 15, 15, 15, 15].map(w => ({ wch: w })) };
}
export function cardSheet(R, o = {}) {
  const rows = [...head(`Hisobvaraq kartochkasi: ${R.account} ${R.name || ''}` + (R.key ? ` (${KEY_LBL[R.key] || R.key}: ${R.value})` : '')
                             + (R.article ? ` (statiya ${R.article})` : ''), R, o.org)];
  rows.push(['Davr boshi qoldig‘i', '', '', '', '', '', '', r2(R.opening)]);
  rows.push(['Sana', 'Yozuv №', 'Asos', 'Hujjat', 'Muxbir', 'Dt', 'Kt', 'Qoldiq', 'Statiya', 'Tahlil', 'Izoh']);
  for (const x of R.lines || []) rows.push([dmy(x.day), `${x.no}/${x.year}`, x.basis || '', sourceLabel(x), (x.corr || []).join(', '),
    r2(x.debit), r2(x.credit), r2(x.balance), x.articleId || '', anText(x.analytics, R.names), x.note || '']);
  rows.push(['Aylanma', '', '', '', '', r2(R.tDt), r2(R.tKt), ''], ['Davr oxiri qoldig‘i', '', '', '', '', '', '', r2(R.closing)]);
  if (R.truncated) rows.push([], [`Faylda ${(R.lines || []).length} ta qator — jami ${R.count}; davrni qisqartiring`]);
  return { name: 'Kartochka', rows, cols: [11, 10, 46, 26, 14, 14, 14, 15, 9, 40, 24].map(w => ({ wch: w })) };
}
export function journalSheet(R, o = {}) {
  const rows = [...head('Yozuvlar jurnali', R, o.org)];
  rows.push(['Sana', 'Yozuv №', 'Tur', 'Asos', 'Hujjat', 'Qator', 'Hisobvaraq', 'Dt', 'Kt', 'Statiya', 'Tahlil', 'Izoh']);
  for (const e of R.entries || []) for (const l of e.lines || [])
    rows.push([dmy(e.day), `${e.no}/${e.year}`, kindLabel(e.kind), e.basis || '', sourceLabel(e), l.lineNo, l.account,
               r2(l.debit), r2(l.credit), l.articleId || '', anText(l.analytics, R.names), l.note || '']);
  rows.push([], ['Yozuvlar', R.count, '', 'Jami summa', r2(R.amount)]);
  if (R.truncated) rows.push([`Faylda ${(R.entries || []).length} ta yozuv — jami ${R.count}; davrni qisqartiring`]);
  return { name: 'Jurnal', rows, cols: [11, 10, 12, 46, 26, 6, 10, 14, 14, 9, 40, 24].map(w => ({ wch: w })) };
}
export function analysisSheet(R, o = {}) {
  const rows = [...head(`Hisob tahlili: ${R.account} ${R.name || ''}`, R, o.org)];
  const ob = num(R.opening), cb = num(R.closing);
  rows.push(['Davr boshi', ob > 0 ? r2(ob) : '', ob < 0 ? r2(-ob) : ''], [], ['Dt aylanma — muxbir Kt hisobvaraqlar', '', 'Summa']);
  for (const x of R.debit || []) rows.push([x.account, x.name || '', r2(x.amount)]);
  rows.push(['Jami Dt aylanma', '', r2(R.tDt)], [], ['Kt aylanma — muxbir Dt hisobvaraqlar', '', 'Summa']);
  for (const x of R.credit || []) rows.push([x.account, x.name || '', r2(x.amount)]);
  rows.push(['Jami Kt aylanma', '', r2(R.tKt)], [], ['Davr oxiri', cb > 0 ? r2(cb) : '', cb < 0 ? r2(-cb) : '']);
  return { name: 'Tahlil', rows, cols: [36, 40, 16].map(w => ({ wch: w })) };
}
export function fileName(tab, R) {
  const acc = R && R.account ? '-' + R.account : '';
  return `bosh-kitob-${tab}${acc}-${(R && R.from) || ''}_${(R && R.to) || ''}${R && R.masked ? '-ismsiz' : ''}.xlsx`;
}
const STEP_LBL = { 'MC-1': 'To‘liqlik tekshiruvi', 'MC-2': 'Ish haqi avanslarini hisobga olish', 'MC-3': 'Eskirish (qo‘lda)', 'MC-4': 'Kelgusi davr xarajatlari (qo‘lda)',
  'MC-5': 'Maosh soliqlari (qo‘lda)', 'MC-6': 'Taqdimot uchun qayta tasnif', 'MC-7': 'Xizmat tannarxi', 'MC-8': 'Chegirmalar daromaddan',
  'MC-9': 'Daromadlar → 9910', 'MC-10': 'Xarajatlar → 9910', 'MC-11': 'Natija → taqsimlanmagan foyda', 'MC-12': '8840 va maqsadli reyestr (qo‘lda)', 'MC-13': 'Oy qulfi (Direktor)' };
const MC1_LBL = { sync: 'Bosh kitobga yozilmagan hodisalar (sverka)', syncProblems: 'Sverka xatolari', docs: 'Kassa hujjatlari bosh kitobga yozilmagan',
  gaps: 'Kassa hujjatlari raqamida bo‘shliq', ch5710: '5710: kanal oyi yopilmagan', bank: 'Bank qatorlari tasdiqlanmagan', daylock: 'Pul jadvallari oy oxirigacha qulflanmagan',
  payroll: 'Oy maosh vedomosti tasdiqlanmagan (yoki maosh / avans berilgan, vedomost yo‘q)' };
// MC-1 topilmasi matni: «Kassa (main): ochiq kun — 2»
export function mc1Label(i) {
  if (!i) return '';
  const c = String(i.code || ''), k = c.startsWith('kassa_') ? 'Kassa oy oxiri ro‘yxati: ' + c.slice(6) : (MC1_LBL[c] || c);
  return k + (i.desk ? ` (${i.desk})` : '') + (num(i.n) ? ` — ${num(i.n)}` : '') + (Array.isArray(i.channels) && i.channels.length ? ': ' + i.channels.join(', ') : '');
}
export const stepLabel = code => `${code}. ${STEP_LBL[code] || ''}`.trim();
export function closeSummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  if (S.status === 'locked') return { text: `${S.period} — qulflangan`, tone: 'ok' };
  if (!S.ended) return { text: `${S.period} — oy hali tugamagan`, tone: 'muted' };
  if (S.ready) return { text: `${S.period} — qulflashga tayyor (Direktor)`, tone: 'ok' };
  const n = (S.steps || []).filter(s => s.status === 'blocked').length;
  return { text: `${S.period} — ${n ? n + ' ta qadam to‘sib turibdi' : 'qadamlar tugallanmagan'}`, tone: n ? 'bad' : 'warn' };
}

// maosh: xodim matni — «teachers:t1 (Ism)»; kartasiz qator — vedomost ID
export function payWho(x, names) {
  if (!x) return '';
  if (!x.e) return `${x.pid || '—'} (kartasiz)`;
  const n = names && names[x.e]; return x.e + (n ? ` (${n})` : '');
}
const RUN_LBL = { draft: 'qoralama', submitted: 'tasdiqqa yuborilgan', approved: 'tasdiqlangan', returned: 'qaytarilgan' };
export const runLabel = s => RUN_LBL[s] || (s ? String(s) : 'vedomost yo‘q');
export function paySummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  const m = S.month || '';
  if (!S.inGl) return { text: `${m} — bosh kitob boshlanishidan oldin`, tone: 'muted' };
  if (!S.run) return { text: `${m} — vedomost yo‘q`, tone: S.ended ? 'warn' : 'muted' };
  if (S.run.status !== 'approved') return { text: `${m} — vedomost ${runLabel(S.run.status)}: bosh kitobga yozilmaydi`, tone: S.ended ? 'bad' : 'warn' };
  if (!S.ended) return { text: `${m} — oy tugagach yoziladi`, tone: 'muted' };
  const sy = S.synced || {};
  if (sy.accr === false || sy.tax === false) return { text: `${m} — bosh kitob vedomostdan farq qiladi (sverkani ishga tushiring)`, tone: 'warn' };
  return { text: `${m} — bosh kitobda${S.locked ? ', oy qulflangan' : ''}`, tone: 'ok' };
}
// soliq formasi → server parametri; xato — { err }
export function taxPayload(f) {
  const t = v => String(v == null ? '' : v).trim();
  const from = t(f && f.from), to = t(f && f.to), re = /^\d{4}-(0[1-9]|1[0-2])$/;
  if ((from && !re.test(from)) || (to && !re.test(to))) return { err: 'Oy YYYY-MM ko‘rinishida bo‘lsin' };
  if (to && (!from || to < from)) return { err: '«Gacha» oyi «dan» oyidan oldin bo‘lmasin' };
  const p = { from: from || null, to: to || null, noPit: [...new Set((f && f.noPit) || [])].sort(), noSocial: [...new Set((f && f.noSocial) || [])].sort() };
  for (const k of ['pit', 'inps', 'social']) {
    const raw = t(f && f[k]).replace(',', '.');
    if (raw === '') { if (from) return { err: 'Soliqlar yoqilganda barcha stavkalar kerak' }; p[k] = null; continue; }
    const n = Number(raw);
    if (!Number.isFinite(n) || n < 0 || n > 100 || Math.round(n * 100) !== n * 100) return { err: 'Stavka 0 dan 100 gacha, ko‘pi bilan 2 xona' };
    p[k] = n;
  }
  if (p.inps != null && p.pit != null && p.inps > p.pit) return { err: 'INPS JShDS ichida — JShDS stavkasidan katta bo‘lmaydi' };
  return { p };
}
export function payrollSheet(R, o = {}) {
  const rows = [[o.org || 'Iqro Academy'], [`Ish haqi — bosh kitob: ${R.month || ''} (oy oxiri ${dmy(R.day)})`], [`Vedomost: ${runLabel(R.run && R.run.status)}`],
    [R.masked ? 'Ismsiz nusxa (FD-28): xodim — ID bilan' : 'To‘liq nusxa (Direktor)'], [],
    ['Xodim', 'Statiya', 'Hisobvaraq', 'Hisoblangan', 'JShDS', 'shu jumladan INPS', 'Ijtimoiy soliq', 'Belgi']];
  for (const x of R.people || []) rows.push([payWho(x, R.names), x.art || '', x.account || '', r2(x.amount), r2(x.pit), r2(x.inps), r2(x.social),
    [x.guess ? 'lavozim aniqlanmadi' : '', x.noPit ? 'JShDS dan ozod' : '', x.noSocial ? 'ijt. soliqdan ozod' : ''].filter(Boolean).join('; ')]);
  const T = R.totals || {};
  rows.push(['Jami', '', '', r2(T.amount), r2(T.pit), r2(T.inps), r2(T.social), '']);
  return { name: 'Maosh', rows, cols: [34, 10, 10, 16, 14, 14, 14, 30].map(w => ({ wch: w })) };
}

// ---------------------------------------------------------------- oyna
export async function openGL(ctx, o) {
  C = ctx; O = o || {};
  if (SEL.tab === 'payroll' && !O.payroll) SEL.tab = 'osv';
  const today = String(O.today || '').slice(0, 10);
  if (!SEL.from) { const r = monthRange(today.slice(0, 7)) || { from: '', to: '' }; SEL.from = r.from; SEL.to = r.to; }
  $('#modal').innerHTML = `<div class="modal-h"><h3>📒 Bosh kitob — OSV, kartochka, jurnal</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div style="display:flex;gap:6px;flex-wrap:wrap" id="gl-tabs">${tabs().map(([k, t]) => `<button type="button" class="btn ${k === SEL.tab ? 'gold' : 'ghost2'}" data-tab="${k}">${t}</button>`).join('')}</div>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:0 10px" id="gl-flt"></div>
      <div style="margin-top:8px"><button type="button" class="btn ghost2" id="gl-load">Ko‘rsatish</button></div>
      <div id="gl-body" style="margin-top:10px"></div>
      <div id="gl-doc" style="margin-top:10px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button><button type="button" class="btn gold" id="gl-xlsx" disabled>⬇ Excel (XLSX)</button></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#gl-tabs').onclick = ev => { const b = ev.target.closest('[data-tab]'); if (!b) return; SEL.tab = b.dataset.tab; openGL(C, O); };
  filters(today);
  $('#gl-load').onclick = () => { readFilters(); load(); };
  $('#gl-xlsx').onclick = exportX;
  load();
}

function filters(today) {
  const t = SEL.tab, F = $('#gl-flt');
  const per = lbl('Boshi', `<input type="date" id="gl-from" value="${esc(SEL.from)}" style="${FLD}">`) + lbl('Oxiri', `<input type="date" id="gl-to" value="${esc(SEL.to)}" style="${FLD}">`);
  const acc = need => lbl('Hisobvaraq' + (need ? '' : ' (ixtiyoriy)'), `<input id="gl-acc" value="${esc(SEL.account)}" placeholder="masalan 4010" maxlength="8" style="${FLD}">`);
  if (t === 'osv') F.innerHTML = per + acc(false) + lbl('Kesim (hisobvaraq bilan)', `<select id="gl-by" style="${FLD}">${opt('', '— yo‘q —', SEL.by)}${opt('article', 'Statiya', SEL.by)}${
    Object.keys(KEY_LBL).map(k => opt(k, KEY_LBL[k], SEL.by)).join('')}</select>`);
  else if (t === 'card') F.innerHTML = per + acc(true) + lbl('Tahlil kaliti (ixtiyoriy)', `<select id="gl-key" style="${FLD}">${opt('', '— hammasi —', SEL.key)}${
    Object.keys(KEY_LBL).map(k => opt(k, KEY_LBL[k], SEL.key)).join('')}</select>`) + lbl('Qiymati (ID)', `<input id="gl-val" value="${esc(SEL.value)}" style="${FLD}">`);
  else if (t === 'journal') F.innerHTML = per + acc(false) + lbl('Tur', `<select id="gl-kind" style="${FLD}">${opt('', '— hammasi —', SEL.kind)}${
    Object.keys(KIND_LBL).map(k => opt(k, KIND_LBL[k], SEL.kind)).join('')}</select>`) + lbl('Yozuv № yoki hujjat ID', `<input id="gl-q" value="${esc(SEL.q)}" style="${FLD}">`);
  else if (t === 'analysis') F.innerHTML = per + acc(true);
  else F.innerHTML = lbl('Oy', `<input type="month" id="gl-month" value="${esc(SEL.month || '')}" style="${FLD}">`)
    + `<div class="small muted" style="align-self:end;padding-bottom:10px">${t === 'payroll' ? 'Bo‘sh — oxirgi tasdiqlangan tugagan oy' : 'Bo‘sh — oxirgi tugagan oy'}</div>`;
  void today;
}
function readFilters() {
  const v = id => { const el = $('#' + id); return el ? String(el.value || '').trim() : null; };
  for (const [k, id] of [['from', 'gl-from'], ['to', 'gl-to'], ['account', 'gl-acc'], ['by', 'gl-by'], ['key', 'gl-key'], ['value', 'gl-val'],
                         ['kind', 'gl-kind'], ['q', 'gl-q'], ['month', 'gl-month']]) { const x = v(id); if (x !== null) SEL[k] = x; }
}

let R = null, busy = false;
async function call(limit) {
  const p = { from: SEL.from, to: SEL.to };
  if (SEL.tab === 'osv') return C.rpc('fin_gl_osv', { p: { ...p, account: SEL.account || null, by: SEL.account ? (SEL.by || null) : null } });
  if (SEL.tab === 'card') return C.rpc('fin_gl_card', { p: { ...p, account: SEL.account, key: SEL.key || null, value: SEL.key ? SEL.value : null, limit } });
  if (SEL.tab === 'journal') return C.rpc('fin_gl_journal', { p: { ...p, account: SEL.account || null, kind: SEL.kind || null, q: SEL.q || null, limit } });
  if (SEL.tab === 'analysis') return C.rpc('fin_gl_analysis', { p: { ...p, account: SEL.account } });
  if (SEL.tab === 'payroll') return C.rpc('fin_gl_payroll_state', { p: SEL.month ? { month: SEL.month } : {} });
  return C.rpc('fin_gl_close_state', { p_period: SEL.month || null });
}
async function load() {
  if (busy) return;
  if (['card', 'analysis'].includes(SEL.tab) && !SEL.account) { $('#gl-body').innerHTML = '<div class="empty">Hisobvaraqni kiriting (masalan, 4010) yoki OSV qatorini bosing.</div>'; return; }
  busy = true; R = null; $('#gl-xlsx').disabled = true; $('#gl-doc').innerHTML = '';
  $('#gl-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
  try { R = await call(500); draw(); $('#gl-xlsx').disabled = SEL.tab === 'close'; }
  catch (e) { $('#gl-body').innerHTML = ''; C.toast(errText(e), true); }
  finally { busy = false; }
}
async function exportX() {
  if (!R) return;
  const X = window.XLSX;
  if (!X || !X.utils || !X.writeFile) { C.toast('Excel kutubxonasi hali yuklanmadi — sahifani yangilab qayta urining', true); return; }
  try {
    const D = ['card', 'journal'].includes(SEL.tab) && R.truncated ? await call(5000) : R;   // eksport — 5000 qatorgacha
    const sh = { osv: osvSheet, card: cardSheet, journal: journalSheet, analysis: analysisSheet, payroll: payrollSheet }[SEL.tab](D, { org: O.org || '' });
    const wb = X.utils.book_new(), ws = X.utils.aoa_to_sheet(sh.rows); ws['!cols'] = sh.cols; X.utils.book_append_sheet(wb, ws, sh.name);
    X.writeFile(wb, SEL.tab === 'payroll' ? `bosh-kitob-maosh-${D.month || ''}${D.masked ? '-ismsiz' : ''}.xlsx` : fileName(SEL.tab, D)); C.toast('Saqlandi: ' + sh.name + (D.masked ? ' (ismsiz)' : ''));
  } catch (e) { C.toast('Excel fayl tuzilmadi: ' + errText(e), true); }
}
const goCard = (acc, key, value) => { Object.assign(SEL, { tab: 'card', account: acc, key: key || '', value: value || '' }); openGL(C, O); };
const maskNote = () => R && R.masked ? `<div class="small muted" style="margin-top:4px">Ismsiz ko‘rinish (FD-28): o‘quvchi, xodim va kontragent — ID bilan; ismlar faqat Direktorda.</div>` : '';

function draw() {
  const B = $('#gl-body'), t = SEL.tab;
  if (t === 'osv') {
    const T = R.totals || {}, by = R.by;
    B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>OSV ${esc(dmy(R.from))} — ${esc(dmy(R.to))}</b>${R.account ? ` · hisobvaraq ${esc(R.account)}` : ''}
        ${R.balanced == null ? '' : R.balanced ? chip('✓ Σ Dt = Σ Kt', '#027A48', '#ECFDF3') : chip('✗ balans mos emas', '#B42318', '#FDECEC')}${maskNote()}
        <div class="small muted">Qatorni bosing — kartochka.</div></div>
      ${(R.rows || []).length ? `<div class="tablewrap" style="max-height:440px;overflow:auto;margin-top:8px"><table id="gl-osv"><thead><tr><th>Hisob</th><th>Nomi</th>${by ? '<th>Kesim</th>' : ''}
        <th style="text-align:right">Boshi Dt</th><th style="text-align:right">Boshi Kt</th><th style="text-align:right">Aylanma Dt</th><th style="text-align:right">Aylanma Kt</th><th style="text-align:right">Oxiri Dt</th><th style="text-align:right">Oxiri Kt</th></tr></thead><tbody>
        ${R.rows.map((x, i) => `<tr data-i="${i}" style="cursor:pointer"><td data-label="Hisob"><b>${esc(x.account)}</b></td><td data-label="Nomi">${esc(x.name || '')}</td>${by ? `<td data-label="Kesim">${esc(keyText(by, x.key, R.names))}</td>` : ''}
          ${td(x.oDt)}${td(x.oKt)}${td(x.tDt)}${td(x.tKt)}${td(x.cDt, 1)}${td(x.cKt, 1)}</tr>`).join('')}
        <tr><td><b>Jami</b></td><td></td>${by ? '<td></td>' : ''}${td(T.oDt, 1)}${td(T.oKt, 1)}${td(T.tDt, 1)}${td(T.tKt, 1)}${td(T.cDt, 1)}${td(T.cKt, 1)}</tr></tbody></table></div>`
      : '<div class="empty" style="margin-top:8px">Bu davrda harakat va qoldiq yo‘q.</div>'}`;
    const tb = $('#gl-osv'); if (tb) tb.onclick = ev => { const tr = ev.target.closest('tr[data-i]'); if (!tr) return; const x = R.rows[+tr.dataset.i];
      goCard(x.account, by && by !== 'article' ? by : '', by && by !== 'article' ? x.key : ''); };
  } else if (t === 'card') {
    B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>${esc(R.account)} ${esc(R.name || '')}</b>${R.key ? ` · ${esc(KEY_LBL[R.key] || R.key)}: ${esc(keyText(R.key, R.value || '', R.names))}` : ''}
        <br>Davr boshi: <b>${esc(som(R.opening))}</b> · aylanma Dt ${esc(som(R.tDt))}, Kt ${esc(som(R.tKt))} · davr oxiri: <b>${esc(som(R.closing))}</b> · qatorlar: ${num(R.count)}${R.truncated ? ` (ekranda ${(R.lines || []).length})` : ''}
        ${maskNote()}<div class="small muted">Qatorni bosing — yozuv (hujjat).</div></div>
      ${(R.lines || []).length ? `<div class="tablewrap" style="max-height:440px;overflow:auto;margin-top:8px"><table id="gl-card"><thead><tr><th>Sana</th><th>№</th><th>Asos</th><th>Muxbir</th>
        <th style="text-align:right">Dt</th><th style="text-align:right">Kt</th><th style="text-align:right">Qoldiq</th></tr></thead><tbody>
        ${R.lines.map((x, i) => `<tr data-i="${i}" style="cursor:pointer"><td data-label="Sana" style="white-space:nowrap">${esc(dmy(x.day))}</td><td data-label="№">${esc(x.no)}</td>
          <td data-label="Asos">${esc(x.basis || '')}<div class="small muted">${esc(sourceLabel(x))}${x.analytics && Object.keys(x.analytics).length ? ' · ' + esc(anText(x.analytics, R.names)) : ''}</div></td>
          <td data-label="Muxbir">${esc((x.corr || []).join(', '))}</td>${td(x.debit)}${td(x.credit)}<td style="text-align:right;white-space:nowrap">${esc(som(x.balance))}</td></tr>`).join('')}</tbody></table></div>`
      : '<div class="empty" style="margin-top:8px">Bu davrda qator yo‘q.</div>'}`;
    const tb = $('#gl-card'); if (tb) tb.onclick = ev => { const tr = ev.target.closest('tr[data-i]'); if (tr) showEntry(R.lines[+tr.dataset.i].entryId); };
  } else if (t === 'journal') {
    B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>Jurnal ${esc(dmy(R.from))} — ${esc(dmy(R.to))}</b> · yozuvlar: ${num(R.count)}${R.truncated ? ` (ekranda ${(R.entries || []).length})` : ''} · jami ${esc(som(R.amount))}${maskNote()}</div>
      ${(R.entries || []).length ? `<div class="tablewrap" style="max-height:460px;overflow:auto;margin-top:8px"><table id="gl-jr"><thead><tr><th>Sana</th><th>№</th><th>Tur</th><th>Asos / qatorlar</th><th style="text-align:right">Summa</th></tr></thead><tbody>
        ${R.entries.map((e, i) => `<tr data-i="${i}" style="cursor:pointer"><td data-label="Sana" style="white-space:nowrap">${esc(dmy(e.day))}</td><td data-label="№">${esc(e.no)}</td><td data-label="Tur">${esc(kindLabel(e.kind))}</td>
          <td data-label="Asos">${esc(e.basis || '')}<div class="small muted">${esc(sourceLabel(e))}</div><div class="small">${(e.lines || []).map(l => esc(`${l.account} ${num(l.debit) ? 'Dt ' + som(l.debit) : 'Kt ' + som(l.credit)}`)).join(' · ')}</div></td>
          ${td(e.amount)}</tr>`).join('')}</tbody></table></div>` : '<div class="empty" style="margin-top:8px">Yozuv yo‘q.</div>'}`;
    const tb = $('#gl-jr'); if (tb) tb.onclick = ev => { const tr = ev.target.closest('tr[data-i]'); if (tr) showEntry(R.entries[+tr.dataset.i].id); };
  } else if (t === 'analysis') {
    const rows = (a, side) => (a || []).map(x => `<tr><td data-label="Muxbir"><b>${esc(x.account)}</b> ${esc(x.name || '')}</td>${td(x.amount)}</tr>`).join('') + `<tr><td><b>Jami ${side}</b></td>${td(side === 'Dt' ? R.tDt : R.tKt, 1)}</tr>`;
    B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>${esc(R.account)} ${esc(R.name || '')}</b> · davr boshi ${esc(som(R.opening))} · davr oxiri ${esc(som(R.closing))}</div>
      <h4 style="margin:12px 0 6px">Dt aylanma (muxbir Kt hisobvaraqlar)</h4><div class="tablewrap"><table><tbody>${rows(R.debit, 'Dt')}</tbody></table></div>
      <h4 style="margin:12px 0 6px">Kt aylanma (muxbir Dt hisobvaraqlar)</h4><div class="tablewrap"><table><tbody>${rows(R.credit, 'Kt')}</tbody></table></div>
      <div class="small muted" style="margin-top:6px">Ko‘p qatorli yozuvda summa qarama-qarshi tomon qatorlari ulushida taqsimlanadi.</div>`;
  } else if (t === 'payroll') drawPayroll();
  else drawClose();
}

async function showEntry(id) {
  const D = $('#gl-doc'); D.innerHTML = '<div class="loading">Yuklanmoqda…</div>';
  try {
    const e = await C.rpc('fin_gl_entry_get', { p_id: id });
    const masked = R && R.masked;   // FD-28: ismsiz rejimda asos — hisobotdagidek (serverdan), tahlil — ID
    const own = (R && (R.lines || R.entries || []).find(x => (x.entryId || x.id) === id)) || {};
    D.innerHTML = `<div class="card" style="padding:12px 14px"><b>Yozuv № ${esc(e.no)}/${esc(e.year)} · ${esc(dmy(e.day))} · ${esc(kindLabel(e.kind))}</b>
      <div>${esc(masked ? (own.basis || '') : e.basis)}</div><div class="small muted">Hujjat: ${esc(sourceLabel(e))}${e.reversedBy ? ' · storno qilingan' : ''}${e.reversalOf ? ' · storno yozuvi' : ''} · kiritgan: ${esc(e.createdByName || '—')}</div>
      <div class="tablewrap" style="margin-top:6px"><table><thead><tr><th>Hisob</th><th style="text-align:right">Dt</th><th style="text-align:right">Kt</th><th>Statiya</th><th>Tahlil</th></tr></thead><tbody>
      ${(e.lines || []).map(l => `<tr><td data-label="Hisob"><b>${esc(l.account)}</b> ${esc(l.accountName || '')}</td>${td(l.debit)}${td(l.credit)}<td data-label="Statiya">${esc(l.articleId || '')}</td>
        <td data-label="Tahlil">${esc(anText(masked && l.analytics && l.analytics.O ? { ...l.analytics, O: '—' } : l.analytics, R && R.names))}</td></tr>`).join('')}</tbody></table></div></div>`;
  } catch (err) { D.innerHTML = ''; C.toast(errText(err), true); }
}

function drawClose() {
  const S = R, B = $('#gl-body'), sm = closeSummary(S);
  const tone = { ok: ['#027A48', '#ECFDF3'], warn: ['#B54708', '#FEF3E2'], bad: ['#B42318', '#FDECEC'], muted: ['#344054', '#F2F4F7'] }[sm.tone];
  const st = s => s.status === 'done' ? chip('✓ bajarildi', '#027A48', '#ECFDF3') : s.status === 'blocked' ? chip('to‘sib turibdi', '#B42318', '#FDECEC')
    : s.status === 'warn' ? chip('ogohlantirish', '#B54708', '#FEF3E2') : chip('kutilmoqda', '#344054', '#F2F4F7');
  const mc1 = (S.mc1 || []).filter(i => ['error', 'warn'].includes(i.level));
  const manual = s => s.mode === 'manual' || s.code === 'MC-1';
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tone[0], tone[1])}
      <div style="margin-top:4px">Davr: ${esc(dmy(S.from))} — ${esc(dmy(S.to))}${S.result != null ? ` · yakuniy natija (MC-11): <b>${esc(som(S.result))}</b>` : ''}</div>
      ${(S.reasons || []).length && S.status !== 'locked' ? `<div class="small muted">Qulf uchun: ${esc((S.reasons || []).join(', '))}</div>` : ''}</div>
    ${mc1.length ? `<div class="small" style="margin-top:8px"><b>MC-1 topilmalari</b><ul style="margin:4px 0 0 18px">${mc1.map(i => `<li>${i.level === 'error' ? '⛔' : '⚠️'} ${esc(mc1Label(i))}</li>`).join('')}</ul></div>` : ''}
    <div class="tablewrap" style="margin-top:8px"><table id="gl-steps"><thead><tr><th>Qadam</th><th>Holat</th><th></th></tr></thead><tbody>
      ${(S.steps || []).map(s => `<tr><td data-label="Qadam">${esc(stepLabel(s.code))}${s.confirm ? `<div class="small muted">${esc(s.confirm.byName || '')}${s.confirm.note ? ' — ' + esc(s.confirm.note) : ''}</div>` : ''}</td>
        <td data-label="Holat">${st(s)}${s.mode === 'auto' && s.entries != null ? ` <span class="small muted">${esc(s.entries)} yozuv</span>` : ''}</td>
        <td>${manual(s) && S.status !== 'locked' && S.ended ? `<button type="button" class="btn ghost2" data-cf="${esc(s.code)}" data-ok="${s.confirm ? 0 : 1}">${s.confirm ? 'Bekor qilish' : 'Tasdiqlash'}</button>` : ''}</td></tr>`).join('')}</tbody></table></div>
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px">
      ${S.canRun ? '<button type="button" class="btn ghost2" id="gl-dry">Hisoblab ko‘rish</button><button type="button" class="btn gold" id="gl-run">Yopish yozuvlarini yozish</button>' : ''}
      ${S.canLock ? '<button type="button" class="btn gold" id="gl-lock">🔒 Oyni qulflash</button>' : ''}
    </div>${!S.canRun && (S.runReasons || []).length && S.status !== 'locked' ? `<div class="small muted" style="margin-top:4px">Yopish hozircha mumkin emas: ${esc(S.runReasons.join(', '))}</div>` : ''}`;
  const run = async dry => { try { const x = await C.rpc('fin_gl_close_run', { p: { period: S.period, dryRun: dry } });
      C.toast(`${dry ? 'Hisob' : 'Yozildi'}: yangi ${num(x.posted)}, storno ${num(x.reversed)}, o‘zgarmagan ${num(x.unchanged)}`); if (!dry) load(); }
    catch (e) { C.toast(errText(e), true); } };
  if ($('#gl-dry')) $('#gl-dry').onclick = () => run(true);
  if ($('#gl-run')) $('#gl-run').onclick = () => run(false);
  if ($('#gl-lock')) $('#gl-lock').onclick = async () => { try { await C.rpc('fin_gl_period_lock', { p_period: S.period, p_lock: true, p_note: '' }); C.toast('Oy qulflandi'); load(); }
    catch (e) { C.toast(errText(e), true); } };
  $('#gl-steps').onclick = async ev => { const b = ev.target.closest('[data-cf]'); if (!b) return;
    const ok = b.dataset.ok === '1', step = 'mc' + b.dataset.cf.slice(3).padStart(2, '0');
    let note = '';
    if (ok && step === 'mc01' && mc1.some(i => i.level === 'warn')) { note = (window.prompt('MC-1: ogohlantirishlar bor — izoh yozing (kamida 5 belgi)') || '').trim(); if (note.length < 5) return; }
    try { await C.rpc('fin_gl_close_confirm', { p: { period: S.period, step, ok, note, rev: S.rev } }); load(); } catch (e) { C.toast(errText(e), true); } };
}

const TONE = { ok: ['#027A48', '#ECFDF3'], warn: ['#B54708', '#FEF3E2'], bad: ['#B42318', '#FDECEC'], muted: ['#344054', '#F2F4F7'] };
function drawPayroll() {
  const S = R, B = $('#gl-body'), sm = paySummary(S), tn = TONE[sm.tone], T = S.totals || {}, X = S.tax || {}, E = S.entries || {};
  const ent = (k, t) => E[k] ? `${t}: yozuv № ${esc(E[k].no)}/${esc(E[k].year)} (v${esc(E[k].ver)}, ${esc(som(E[k].amount))})`
    + (S.synced && S.synced[k] === false ? ' ' + chip('farq bor', '#B54708', '#FEF3E2') : '') : `${t}: yozuv yo‘q`;
  const taxTxt = X.on ? `Soliqlar avtomatik: ${esc(X.from)}${X.to ? ' — ' + esc(X.to) : ' dan'} · JShDS ${esc(X.pit)}%, shu jumladan INPS ${esc(X.inps)}%, ijtimoiy soliq ${esc(X.social)}%`
    : 'Soliqlar avtomatik yozilmaydi (Direktor sozlamaguncha; oy yopishda MC-5 — qo‘lda)';
  const probs = S.problems || [];
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">Vedomost: <b>${esc(runLabel(S.run && S.run.status))}</b> · xodimlar: ${num(T.n)} · hisoblangan: <b>${esc(som(T.amount))}</b>
        · JShDS ${esc(som(T.pit))} (INPS ${esc(som(T.inps))}) · ijtimoiy soliq ${esc(som(T.social))}</div>
      <div>${ent('accr', 'Hisoblash')} · ${ent('tax', 'Soliqlar')}</div><div class="small muted">${taxTxt}</div>${maskNote()}</div>
    ${probs.length ? `<div class="small" style="margin-top:8px"><b>Ogohlantirishlar</b><ul style="margin:4px 0 0 18px">${probs.map(p => `<li>${p.level === 'error' ? '⛔' : '⚠️'} ${esc(p.sourceId || '')}: ${esc(p.message || p.kind)}</li>`).join('')}</ul></div>` : ''}
    ${(S.byArticle || []).length ? `<div class="tablewrap" style="margin-top:8px"><table><thead><tr><th>Statiya</th><th>Hisobvaraq</th><th style="text-align:right">Xodim</th><th style="text-align:right">Hisoblangan</th><th style="text-align:right">Ijtimoiy soliq</th></tr></thead><tbody>
      ${S.byArticle.map(a => `<tr><td data-label="Statiya"><b>${esc(a.art)}</b> ${esc(a.name || '')}</td><td data-label="Hisobvaraq">${esc(a.account || '—')}</td><td style="text-align:right">${num(a.n)}</td>${td(a.amount)}${td(a.social)}</tr>`).join('')}</tbody></table></div>` : ''}
    ${(S.people || []).length ? `<div class="tablewrap" style="max-height:380px;overflow:auto;margin-top:8px"><table><thead><tr><th>Xodim</th><th>Statiya</th><th style="text-align:right">Hisoblangan</th><th style="text-align:right">JShDS</th><th style="text-align:right">Ijt. soliq</th></tr></thead><tbody>
      ${S.people.map(x => `<tr><td data-label="Xodim">${esc(payWho(x, S.names))}${x.guess ? ' ' + chip('lavozim?', '#B54708', '#FEF3E2', 'Lavozimdan statiya aniqlanmadi — EX-03 deb yozildi') : ''}${x.noPit ? ' ' + chip('JShDS ozod', '#344054', '#F2F4F7') : ''}${x.noSocial ? ' ' + chip('ijt. ozod', '#344054', '#F2F4F7') : ''}</td>
        <td data-label="Statiya">${esc(x.art || '')}</td>${td(x.amount)}${td(x.pit)}${td(x.social)}</tr>`).join('')}</tbody></table></div>` : '<div class="empty" style="margin-top:8px">Bu oy uchun vedomost qatori yo‘q.</div>'}
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px">${S.canSync ? '<button type="button" class="btn ghost2" id="gl-psync">Sverkani ishga tushirish</button>' : ''}
      ${S.canSet ? '<button type="button" class="btn ghost2" id="gl-ptax">Soliq sozlamasi</button>' : ''}</div><div id="gl-ptaxf"></div>`;
  if ($('#gl-psync')) $('#gl-psync').onclick = async () => { try { const x = await C.rpc('fin_gl_sync_run', { p: {} });
      C.toast(`Sverka: yangi ${num(x.posted)}, storno ${num(x.reversed)}, o‘zgarmagan ${num(x.unchanged)}${num(x.failed) ? ', xato ' + num(x.failed) : ''}`); load(); }
    catch (e) { C.toast(errText(e), true); } };
  if ($('#gl-ptax')) $('#gl-ptax').onclick = () => taxForm(S);
}
function taxForm(S) {
  const X = S.tax || {}, ppl = (S.people || []).filter(x => x.e), np = new Set(X.noPit || []), ns = new Set(X.noSocial || []);
  const v = x => x == null ? '' : esc(x);
  $('#gl-ptaxf').innerHTML = `<div class="card" style="padding:12px 14px;margin-top:8px"><b>Maosh soliqlari (faqat Direktor)</b>
    <div class="small muted">«dan» oyi bo‘sh — soliqlar bosh kitobga avtomatik yozilmaydi. Stavkalarni buxgalter bilan kelishib kiriting (FD-44). Qulflangan oyning yozuvi o‘zgarmaydi.</div>
    <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:0 10px">
      ${lbl('dan (oy)', `<input type="month" id="tx-from" value="${v(X.from)}" style="${FLD}">`)}${lbl('gacha (ixtiyoriy)', `<input type="month" id="tx-to" value="${v(X.to)}" style="${FLD}">`)}
      ${lbl('JShDS, %', `<input id="tx-pit" inputmode="decimal" value="${v(X.pit)}" style="${FLD}">`)}${lbl('shu jumladan INPS, %', `<input id="tx-inps" inputmode="decimal" value="${v(X.inps)}" style="${FLD}">`)}
      ${lbl('Ijtimoiy soliq, %', `<input id="tx-soc" inputmode="decimal" value="${v(X.social)}" style="${FLD}">`)}</div>
    ${ppl.length ? `<div class="tablewrap" style="max-height:240px;overflow:auto;margin-top:8px"><table><thead><tr><th>Xodim (shu oy vedomostidan)</th><th>JShDS dan ozod</th><th>Ijt. soliqdan ozod</th></tr></thead><tbody>
      ${ppl.map(x => `<tr><td data-label="Xodim">${esc(payWho(x, S.names))}</td><td><input type="checkbox" data-np="${esc(x.e)}"${np.has(x.e) ? ' checked' : ''}></td><td><input type="checkbox" data-ns="${esc(x.e)}"${ns.has(x.e) ? ' checked' : ''}></td></tr>`).join('')}</tbody></table></div>` : ''}
    <div style="margin-top:8px"><button type="button" class="btn gold" id="tx-save">Saqlash</button></div></div>`;
  $('#tx-save').onclick = async () => {
    const box = a => [...C.$('#gl-ptaxf').querySelectorAll(`[data-${a}]`)];
    // shu oyda ko'rinmaydigan avvalgi ozod xodimlar saqlanadi
    const keep = (set, a) => [...set].filter(e => !ppl.some(x => x.e === e)).concat(box(a).filter(c => c.checked).map(c => c.dataset[a]));
    const r = taxPayload({ from: $('#tx-from').value, to: $('#tx-to').value, pit: $('#tx-pit').value, inps: $('#tx-inps').value, social: $('#tx-soc').value,
      noPit: keep(np, 'np'), noSocial: keep(ns, 'ns') });
    if (r.err) { C.toast(r.err, true); return; }
    try { await C.rpc('fin_gl_payroll_tax_set', { p: r.p }); C.toast('Saqlandi — keyingi sverkada bosh kitob yangilanadi'); load(); }
    catch (e) { C.toast(errText(e), true); }
  };
}
