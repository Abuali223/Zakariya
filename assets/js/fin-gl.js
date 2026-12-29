// =====================================================================
// fin-gl.js — «Bosh kitob» oynasi: OSV, kartochka, jurnal, hisob tahlili, oy yopish, solishtiruv, maosh, qo‘lda yozuv, maqsadli reyestr, hisobot shakllari, pul oqimi va oylik to‘plam (moliya ish rejasi 4–5-bosqich, F4.6–F4.11, F5.1–F5.3; RP-13…19).
//   admin.html («Buxgalteriya» → «📒 Bosh kitob») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-gl-report.sql — fin_gl_osv, fin_gl_card, fin_gl_journal, fin_gl_analysis (Direktor, Moliya menejeri,
//   buxgalter); fin-gl.sql — fin_gl_entry_get, fin_gl_period_lock; fin-gl-close.sql — fin_gl_close_state / _confirm / _run (F4.5);
//   fin-gl-payroll.sql — fin_gl_payroll_state / _tax_set (F4.7, «Maosh» varag'i: server relizi ≥ 41 — o.payroll), fin-gl-sync.sql — fin_gl_sync_run;
//   fin-gl-manual.sql — fin_gl_manual_state / _post / _reverse, fin_gl_reclass (F4.8, «Qo‘lda yozuv» varag'i: relizi ≥ 42 — o.manual).
//   Qabul zanjiri: OSV qatori → kartochka → qator → yozuv (hujjat: manba turi va ID).
//   FD-28: ism faqat Direktorga — server names beradi; boshqalarga ID (masked) va XLSX fayl nomi «-ismsiz».
//   Faqat mavjud komponentlar (.modal-*, .btn, .chip, .tablewrap) — yangi CSS yo'q. XLSX — window.XLSX (sahifada yuklangan).
//   fin-gl-export.sql — fin_gl_export (F4.9, «⬇ Oylik to‘plam (1C)»: E5–E8 va 1C shabloni; relizi ≥ 43 — o.export).
//   fin-gl-recon.sql — fin_gl_recon (F4.10, «Solishtiruv» varag'i: 5010 = KO-4, 5710, 4230, 4010 − 6310; relizi ≥ 44 — o.recon).
//   fin-gl-target.sql — fin_gl_target_state / _post / _void (F4.11, «Maqsadli reyestr» varag'i: 8840 → 8530, MC-12; relizi ≥ 45 — o.target).
//   fin-gl-forms.sql — fin_gl_forms (F5.1, «Hisobot shakllari» varag'i: 1-shakl balans, 2-shakl moliyaviy natijalar — qoralama; relizi ≥ 46 — o.forms).
//   fin-gl-cf.sql — fin_gl_cf (F5.2, «Pul oqimi» varag'i: BHMS 9, 4-shakl statiyalar bo'yicha — qoralama; relizi ≥ 47 — o.cf).
//   fin-gl-accrual.sql — fin_gl_accrual (F5.3, «Hisoblash matritsasi» varag'i: statiya × oy, = 2-shakl 270; relizi ≥ 48 — o.accrual).
//   fin-gl-control.sql — fin_gl_control (F5.5, «Nazorat» varag'i: butunlik, qoldiqlar, ko'rib chiqish; relizi ≥ 50 — o.control).
//   fin-gl-opening.sql — fin_gl_opening_state / _build / _set / _approve / _void (F4.4, «Boshlang‘ich qoldiq» varag'i: suratdan tuzish, buxgalter
//   qatorlari va nazorat raqamlari, Direktor tasdig'i; kim nima qila olishini server aytadi — state.can).
//   Kirish:  openGL(ctx, o) — o: { today, isDir, payroll, manual, export, recon, target, forms, cf, accrual, control }
//            Sof funksiyalar (fin-gl.test.mjs): monthRange, anText, sourceLabel, kindLabel, osvSheet, osvDrill, cardSheet, journalSheet,
//            analysisSheet, fileName, stepLabel, mc1Label, closeSummary, payWho, paySummary, taxPayload, payrollSheet,
//            parseAn, anStr, parseAmt, tplLines, manualPayload, reclassPayload, manualSummary, mcCounts,
//            subconto, regroup, packCheck, onecSheet, packJournalSheet, packCardsSheet, packAnalysisSheet, packCover, packSheets, packFileName,
//            reconKey, reconSummary, reconSheet, targetPayload, targetCheckText, targetSummary, targetSheet,
//            formsProblems, formsSummary, formsSheets, formsFileName, cfProblems, cfSummary, cfSheets, cfFileName,
//            accrualProblems, accrualSummary, accrualSheet, accrualFileName, ctlTitle, ctlDetail, controlSummary, controlSheet, controlFileName.
// =====================================================================

let C = null;
let O = {};
const SEL = { tab: 'osv', from: '', to: '', account: '', by: '', key: '', value: '', article: '', kind: '', q: '', month: '' };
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
  bank_line: 'Bank ko‘chirmasi qatori', exp_doc: 'Xarajat hujjati', gl_close: 'Oy yopish', gl_opening: 'Boshlang‘ich qoldiq', payroll: 'Ish haqi vedomosti',
  target_use: 'Maqsadli foydalanish (8840)' };
const TABS = [['osv', 'OSV'], ['card', 'Kartochka'], ['journal', 'Jurnal'], ['analysis', 'Hisob tahlili'], ['close', 'Oy yopish'], ['recon', 'Solishtiruv'], ['payroll', 'Maosh'], ['manual', 'Qo‘lda yozuv'], ['target', 'Maqsadli reyestr'], ['forms', 'Hisobot shakllari'], ['cf', 'Pul oqimi'], ['accrual', 'Hisoblash matritsasi'], ['control', 'Nazorat'], ['opening', 'Boshlang‘ich qoldiq']];
const tabs = () => TABS.filter(([k]) => (k !== 'payroll' || O.payroll) && (k !== 'manual' || O.manual) && (k !== 'recon' || O.recon) && (k !== 'target' || O.target) && (k !== 'forms' || O.forms) && (k !== 'cf' || O.cf) && (k !== 'accrual' || O.accrual) && (k !== 'control' || O.control));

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
const head = (title, R, org) => [[org || 'Iqror Academy'], [title], [`Davr: ${dmy(R.from)} — ${dmy(R.to)}`],
  [R.masked ? 'Ismsiz nusxa (FD-28): o‘quvchi, xodim va kontragent — ID bilan' : 'To‘liq nusxa (Direktor)'], []];
// audit 2026-12-15 (A8-F5): to'liq OSV da balansdan tashqari (BT) hisobvaraqlar jamiga kirmaydi (server totals ularsiz) — jamidan keyin alohida
const osvOff = (R, x) => !(R && R.account) && !!x && x.kind === 'BT';
// OSV qatoridan kartochkaga: tahlil kesimi — kalit va qiymat; statiya kesimi — statiya filtri («-» — statiyasiz qatorlar, fin_gl_card)
//   audit 2026-12-15 (A8-F11): statiya kesimi qatoridan kartochka shu statiya bilan ochiladi (avval butun hisobvaraq ochilardi)
export function osvDrill(R, x) {
  const by = (R && R.by) || '', art = by === 'article';
  return { account: x.account, key: by && !art ? by : '', value: by && !art ? (x.key || '') : '', article: art ? (x.key || '-') : '' };
}
const artText = a => (a === '-' ? 'statiyasiz' : `statiya ${a}`);
export function osvSheet(R, o = {}) {
  const t = R.totals || {}, rows = [...head('Aylanma-saldo vedomosti (OSV)' + (R.account ? ` — ${R.account}` : ''), R, o.org)];
  rows.push(['Hisobvaraq', 'Nomi', ...(R.by ? [R.by === 'article' ? 'Statiya' : (KEY_LBL[R.by] || R.by)] : []),
             'Boshi Dt', 'Boshi Kt', 'Aylanma Dt', 'Aylanma Kt', 'Oxiri Dt', 'Oxiri Kt']);
  const line = x => [x.account, x.name || '', ...(R.by ? [keyText(R.by, x.key, R.names)] : []),
    r2(x.oDt), r2(x.oKt), r2(x.tDt), r2(x.tKt), r2(x.cDt), r2(x.cKt)];
  for (const x of R.rows || []) if (!osvOff(R, x)) rows.push(line(x));
  rows.push(['Jami', '', ...(R.by ? [''] : []), r2(t.oDt), r2(t.oKt), r2(t.tDt), r2(t.tKt), r2(t.cDt), r2(t.cKt)]);
  const off = (R.rows || []).filter(x => osvOff(R, x));
  if (off.length) { rows.push([], ['Balansdan tashqari hisobvaraqlar (jamiga kirmaydi)']); for (const x of off) rows.push(line(x)); }
  if (R.balanced != null) rows.push([], ['Balans (Σ Dt = Σ Kt)', R.balanced ? 'mos' : 'MOS EMAS']);
  return { name: 'OSV', rows, cols: [10, 40, ...(R.by ? [26] : []), 15, 15, 15, 15, 15, 15].map(w => ({ wch: w })) };
}
export function cardSheet(R, o = {}) {
  const rows = [...head(`Hisobvaraq kartochkasi: ${R.account} ${R.name || ''}` + (R.key ? ` (${KEY_LBL[R.key] || R.key}: ${R.value})` : '')
                             + (R.article ? ` (${artText(R.article)})` : ''), R, o.org)];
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
  payroll: 'Oy maosh vedomosti tasdiqlanmagan (yoki maosh / avans berilgan, vedomost yo‘q)',
  // audit 2026-12-15 (A2-F9): qulfdan keyin vedomost qatori o'zgarmaydi — Direktor tasdig'i qulfdan oldin
  payrollDir: 'HR / Moliya menejerining o‘z maosh qatori Direktor tasdig‘ini kutmoqda — davr qulflangach tasdiqlab (va to‘lab) bo‘lmaydi',
  recon: 'Hisob solishtiruvlarida farq (5010, 5710, 4230, 4010 − 6310) — «Solishtiruv» varag‘i',
  control: 'Nazorat hisobotlarida butunlik xatosi — «Nazorat» varag‘i' };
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
  const rows = [[o.org || 'Iqror Academy'], [`Ish haqi — bosh kitob: ${R.month || ''} (oy oxiri ${dmy(R.day)})`], [`Vedomost: ${runLabel(R.run && R.run.status)}`],
    [R.masked ? 'Ismsiz nusxa (FD-28): xodim — ID bilan' : 'To‘liq nusxa (Direktor)'], [],
    ['Xodim', 'Statiya', 'Hisobvaraq', 'Hisoblangan', 'JShDS', 'shu jumladan INPS', 'Ijtimoiy soliq', 'Belgi']];
  for (const x of R.people || []) rows.push([payWho(x, R.names), x.art || '', x.account || '', r2(x.amount), r2(x.pit), r2(x.inps), r2(x.social),
    [x.guess ? 'lavozim aniqlanmadi' : '', x.noPit ? 'JShDS dan ozod' : '', x.noSocial ? 'ijt. soliqdan ozod' : ''].filter(Boolean).join('; ')]);
  const T = R.totals || {};
  rows.push(['Jami', '', '', r2(T.amount), r2(T.pit), r2(T.inps), r2(T.social), '']);
  return { name: 'Maosh', rows, cols: [34, 10, 10, 16, 14, 14, 14, 30].map(w => ({ wch: w })) };
}

// ---------------------------------------------------------------- solishtiruv (F4.10)
export const RECON_SEC = [['cash', '5010 = KO-4 (kassa kitobi)', 'Kassa', 'Bosh kitob 5010', 'Kassa kitobi'],
  ['ch', '5710 = kanal oyi qoldig‘i', 'Kanal', 'Bosh kitob 5710', 'Kanal oyi'],
  ['acc', '4230 = hisobdorlar (kassa avansi, karta)', 'Xodim', 'Bosh kitob 4230', 'Avans − hisobot'],
  ['st', '4010 − 6310 = o‘quvchi kartochkasi', 'O‘quvchi', 'Bosh kitob 4010 − 6310', 'Kartochka']];
// qator kaliti matni: kassa / kanal — nomi bilan; xodim / o'quvchi — ID (Direktorga ism bilan)
export function reconKey(sec, key, R) {
  const k = String(key == null ? '' : key), n = R || {};
  if (k === '') return '(tahlilsiz)';
  if (sec === 'cash') return n.desks && n.desks[k] ? `${n.desks[k]} (${k})` : k;
  if (sec === 'ch') return n.channels && n.channels[k] ? `${n.channels[k]} (${k})` : k;
  const by = sec === 'st' ? 'S' : 'E';
  return k + (n.names && n.names[by] && n.names[by][k] ? ' — ' + n.names[by][k] : '');
}
export function reconSummary(R) {
  if (!R) return { text: '', tone: 'muted' };
  if (R.ok) return { text: `${R.month} — hamma solishtiruv mos`, tone: 'ok' };
  return { text: `${R.month} — ${num(R.bad)} ta farq, jami ${som(R.sum)}`, tone: 'bad' };
}
export function reconSheet(R, o = {}) {
  const rows = [[o.org || 'Iqror Academy'], [`Hisob solishtiruvlari: ${R.month || ''} (oy oxiri ${dmy(R.to)}; o‘quvchi kartochkasi — ${dmy(R.today)} holati)`],
    [R.ok ? 'Natija: hamma solishtiruv mos' : `Natija: ${num(R.bad)} ta farq, jami ${r2(R.sum)}`],
    [R.masked ? 'Ismsiz nusxa (FD-28): xodim va o‘quvchi — ID bilan' : 'To‘liq nusxa (Direktor)'], [],
    ['Bo‘lim', 'Kalit', 'Bosh kitob', 'Hisob registri', 'Farq', 'Belgi']];
  for (const [k, t] of RECON_SEC) {
    const S = (R.sections || {})[k] || {};
    for (const x of S.rows || []) rows.push([t, reconKey(k, x.key, R), r2(x.gl), r2(x.sub), r2(x.diff), x.test ? 'sinov kassasi (sanalmaydi)' : '']);
    rows.push([t + ' — jami', `${num(S.n)} kalit, farqli ${num(S.bad)}`, r2(S.gl), r2(S.sub), r2(S.diff), '']);
  }
  return { name: 'Solishtiruv', rows, cols: [40, 34, 16, 16, 16, 26].map(w => ({ wch: w })) };
}

// ---- maqsadli foydalanish reyestri (F4.11, 8840 → 8530)
// forma → server parametri. f: { day, amount, purpose, docRef, reqId }; max — 8840 qoldig'i (ma'lum bo'lsa)
export function targetPayload(f, max) {
  const amount = parseAmt(f && f.amount), purpose = String((f && f.purpose) || '').trim(), docRef = String((f && f.docRef) || '').trim();
  if (amount === null || !(amount > 0)) return { err: 'Summa musbat son bo‘lsin (2 xonagacha)' };
  if (max != null && amount > r2(max)) return { err: `8840 qoldig‘i yetmaydi: ${som(max)} dan ko‘p emas` };
  if (purpose.length < 5 || purpose.length > 400) return { err: 'Maqsadni yozing — nimaga ishlatildi (5–400 belgi)' };
  if (docRef.length > 120) return { err: 'Asos hujjat juda uzun (≤ 120)' };
  if (!f || !/^[A-Za-z0-9_-]{8,64}$/.test(String(f.reqId || ''))) return { err: 'So‘rov kaliti yo‘q — formani qayta oching' };
  return { p: { day: String(f.day || '').trim() || null, amount, purpose, docRef, reqId: f.reqId } };
}
const TARGET_RSN = { foreign: 'reyestrdan tashqari 8840 debeti', mismatch: 'reyestr ≠ bosh kitob', negative: '8840 qoldig‘i manfiy' };
export function targetCheckText(k) {
  if (!k) return '';
  if (k.ok) return '8840 bilan mos';
  return 'mos emas: ' + (k.reasons || []).map(x => TARGET_RSN[x] || x).join(', ')
    + (num(k.foreign) ? ` (${num(k.foreign)} yozuv, ${som(k.foreignSum)})` : '');
}
export function targetSummary(S) {
  if (!S || !S.check) return { text: '', tone: 'muted' };
  const k = S.check;
  if (!k.ok) return { text: `${S.month} — ${targetCheckText(k)}`, tone: 'bad' };
  return { text: `${S.month} — mos: 8840 qoldig‘i ${som(k.balance)}, ishlatilgan ${som(k.used)}`, tone: num(k.balance) ? 'ok' : 'muted' };
}
export function targetSheet(S, o = {}) {
  const k = S.check || {};
  const rows = [[o.org || 'Iqror Academy'], [`Maqsadli foydalanish reyestri (8840, SK 483-modda): ${S.month || ''}`],
    [`Holat ${dmy(k.to)}: ${targetCheckText(k)}`],
    ['Hisoblangan (8840 krediti)', r2(k.accrued)], ['Ishlatilgan (reyestr)', r2(k.used)], ['Ishlatilgan (bosh kitob)', r2(k.usedGl)], ['8840 qoldig‘i', r2(k.balance)], [],
    ['Sana', 'Yozuv №', 'Maqsad', 'Asos hujjat', 'Summa', 'Holat', 'Kiritgan']];
  for (const x of S.rows || []) rows.push([dmy(x.day), x.no != null ? `${x.no}/${x.year}` : '', x.purpose || '', x.docRef || '', r2(x.amount),
    x.status === 'void' ? `bekor (${dmy(x.voidDay)}${x.voidReason ? ': ' + x.voidReason : ''})` : 'yozilgan', x.byName || '']);
  if ((S.accruals || []).length) {
    rows.push([], ['Oydagi 8840 krediti (hisoblash)', '', '', '', '', '', '']);
    for (const a of S.accruals) rows.push([dmy(a.day), `${a.no}/${a.year}`, a.basis || '', '', r2(a.amount), kindLabel(a.kind), '']);
  }
  return { name: 'Maqsadli reyestr', rows, cols: [14, 12, 50, 20, 16, 30, 22].map(w => ({ wch: w })) };
}

// ---------------------------------------------------------------- hisobot shakllari (F5.1)
// muammolar ro'yxati (matn): balans farqi, 0000, xaritasiz hisob, 270 ≠ MC-11
export function formsProblems(S) {
  const c = (S && S.checks) || {}, out = [], b = c.balance || {}, r = c.result || {}, t = c.tech0000 || {};
  if (b.ok === false) out.push(`Balans teng emas: aktiv ${som(b.aktiv)}, passiv ${som(b.passiv)} (farq ${som(b.diff)}${num(b.diffStart) ? `; yil boshida ${som(b.diffStart)}` : ''})`);
  if (t.ok === false) out.push(`0000 texnik hisobida qoldiq: ${som(t.end)} — boshlang‘ich qoldiq yozuvini tekshiring`);
  for (const u of c.unmapped || []) out.push(`${u.account} hisobi shakl satriga tushmaydi (${som(u.amount)})`);
  if (r.applicable && r.ok === false) out.push(`Sof foyda (270) ${som(r.f270)} ≠ oy yopish natijasi MC-11 ${som(r.mc11)} — oy yopishni qayta bajaring`);
  return out;
}
export function formsSummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  if (S.notStarted) return { text: `Bosh kitob ${dmy(S.glStart)} dan boshlanadi — hisobot hali yo‘q`, tone: 'muted' };
  const p = formsProblems(S), r = (S.checks && S.checks.result) || {};
  if (S.status === 'error' || p.length) return { text: `${S.period} — xato: ${p.join('; ')}`, tone: 'bad' };
  if (S.status === 'draft') return { text: `${S.period} — qoralama: balans mos (400 = 780), yopilmagan oylar: ${(r.openMonths || []).join(', ')}`, tone: 'warn' };
  return { text: `${S.period} — balans mos (400 = 780), sof natija = MC-11 (${som(r.f270)})`, tone: 'ok' };
}
const formsNote = 'Qoralama: hisobvaraq → satr xaritasi buxgalter tasdig‘idan keyin topshiriladi. 3-shakl — FD-45 qaroridan keyin; 4-shakl (pul oqimi) — «Pul oqimi» varag‘ida.';
export function formsSheets(S, o = {}) {
  const st = formsSummary(S).text, org = o.org || 'Iqror Academy';
  const r1 = [[org], ['1-shakl. Buxgalteriya balansi (qoralama)'], [`Hisobot sanasi: ${dmy(S.to)} · davr boshi: ${dmy(S.yearStart)}`], [st], [],
    ['Ko‘rsatkich', 'Satr kodi', 'Hisobot davri boshiga', 'Hisobot davri oxiriga']];
  for (const x of S.form1 || []) r1.push(x.kind === 'head' ? [x.name, '', '', ''] : [x.name, x.code, x.start == null ? '' : r2(x.start), x.end == null ? '' : r2(x.end)]);
  r1.push([], [formsNote]);
  const r2s = [[org], ['2-shakl. Moliyaviy natijalar to‘g‘risida hisobot (qoralama)'], [`Davr: ${dmy(S.from)} — ${dmy(S.to)}${S.prevFrom ? ` · o‘tgan yil: ${dmy(S.prevFrom)} — ${dmy(S.prevTo)}` : ''}`], [st], [],
    ['Ko‘rsatkich', 'Satr kodi', 'O‘tgan yilning shu davri', 'Hisobot davri']];
  for (const x of S.form2 || []) r2s.push([x.name, x.code, x.prev == null ? '' : r2(x.prev), x.value == null ? '' : r2(x.value)]);
  r2s.push([], ['Natija satrlari (030, 100, 220, 240, 270): manfiy — zarar.'], [formsNote]);
  const cols = [70, 10, 20, 20].map(w => ({ wch: w }));
  return [{ name: '1-shakl Balans', rows: r1, cols }, { name: '2-shakl Moliyaviy natijalar', rows: r2s, cols }];
}
export const formsFileName = S => `bosh-kitob-hisobot-shakllari-${(S && S.period) || ''}.xlsx`;

// ---------------------------------------------------------------- pul oqimi, 4-shakl (F5.2)
// muammolar: 230 + 220 + 221 ≠ 240, CF belgisi yo'q pul qatorlari, sof 0 bo'lmagan ichki o'tkazmalar
export function cfProblems(S) {
  const c = (S && S.checks) || {}, out = [], k = c.cash || {}, it = c.internal || {};
  if (k.ok === false) out.push(`230 + 220 + 221 = ${som(k.f240)}, bosh kitobda pul ${som(k.ledgerEnd)} (farq ${som(k.diff)})`);
  for (const u of c.unmapped || []) out.push(u.articleId ? `«${u.articleId}» ${u.name || ''} statiyasida pul oqimi satri yo‘q (${som(u.amount)}, ${u.count} qator)` : `Statiyasiz pul qatori (${som(u.amount)}, ${u.count} qator)`);
  for (const e of it.entries || []) out.push(`Ichki o‘tkazma № ${e.no}/${e.year} (${dmy(e.day)}) sof nol emas: ${som(e.net)}`);
  return out;
}
export function cfSummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  if (S.notStarted) return { text: `Bosh kitob ${dmy(S.glStart)} dan boshlanadi — hisobot hali yo‘q`, tone: 'muted' };
  const p = cfProblems(S), k = (S.checks && S.checks.cash) || {};
  if (S.status === 'error' || p.length) return { text: `${S.period} — xato: ${p.join('; ')}`, tone: 'bad' };
  if (S.status === 'draft') return { text: `${S.period} — qoralama: 230 + 220 + 221 = 240 (${som(k.f240)}), yopilmagan oylar: ${((S.checks && S.checks.openMonths) || []).join(', ')}`, tone: 'warn' };
  return { text: `${S.period} — pul oqimi mos: 230 + 220 + 221 = 240 (${som(k.f240)})`, tone: 'ok' };
}
const cfNote = 'Qoralama: satrlar statiyalar katalogidagi pul oqimi belgisidan (O·010 … Tax·200) olinadi; buxgalter hisob siyosatida tasdiqlaydi. Kirim +, chiqim −.';
export function cfSheets(S, o = {}) {
  const st = cfSummary(S).text, org = o.org || 'Iqror Academy';
  const r = [[org], ['4-shakl. Pul oqimlari to‘g‘risida hisobot (qoralama)'], [`Davr: ${dmy(S.from)} — ${dmy(S.to)}${S.prevFrom ? ` · o‘tgan yil: ${dmy(S.prevFrom)} — ${dmy(S.prevTo)}` : ''}`], [st], [],
    ['Ko‘rsatkich', 'Satr kodi', 'O‘tgan yilning shu davri', 'Hisobot davri']];
  for (const x of S.form4 || []) r.push(x.kind === 'head' ? [x.name, '', '', ''] : [x.name, x.code, x.prev == null ? '' : r2(x.prev), x.value == null ? '' : r2(x.value)]);
  r.push([], [cfNote]);
  const a = [[org], ['Pul oqimi statiyalar bo‘yicha'], [`Davr: ${dmy(S.from)} — ${dmy(S.to)}`], [], ['Satr', 'Statiya', 'Nomi', 'CF belgisi', 'Summa', 'Qatorlar']];
  for (const x of S.byArticle || []) a.push([x.code === 'ichki' ? 'ichki' : x.code, x.articleId || '', x.name || '', x.cfLine || '', r2(x.amount), num(x.count)]);
  for (const u of (S.checks && S.checks.unmapped) || []) a.push(['—', u.articleId || '', u.name || 'statiyasiz', u.cfLine || '', r2(u.amount), num(u.count)]);
  return [{ name: '4-shakl Pul oqimi', rows: r, cols: [70, 10, 20, 20].map(w => ({ wch: w })) },
          { name: 'Statiyalar bo‘yicha', rows: a, cols: [8, 10, 50, 16, 16, 10].map(w => ({ wch: w })) }];
}
export const cfFileName = S => `bosh-kitob-pul-oqimi-${(S && S.period) || ''}.xlsx`;

// ---------------------------------------------------------------- hisoblash asosidagi matritsa (F5.3)
const MON = ['yan', 'fev', 'mar', 'apr', 'may', 'iyn', 'iyl', 'avg', 'sen', 'okt', 'noy', 'dek'];
export const monLabel = m => { const t = String(m || ''); return /^\d{4}-\d{2}$/.test(t) ? `${MON[+t.slice(5) - 1]} ${t.slice(0, 4)}` : t; };
export function accrualProblems(S) {
  const c = (S && S.checks) || {}, out = [];
  if (c.ok === false && num(c.diff)) out.push(`Matritsa natijasi ${som(c.matrix)} ≠ 2-shakl 270 ${som(c.f270)} (farq ${som(c.diff)})`);
  for (const d of c.monthDiffs || []) out.push(`${monLabel(d.month)}: matritsa ${som(d.matrix)} ≠ 270 ${som(d.f270)}`);
  return out;
}
export function accrualSummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  if (S.notStarted) return { text: `Bosh kitob ${dmy(S.glStart)} dan boshlanadi — hisobot hali yo‘q`, tone: 'muted' };
  const p = accrualProblems(S), c = S.checks || {};
  if (S.status === 'error' || p.length) return { text: `${S.period} — xato: ${p.join('; ')}`, tone: 'bad' };
  if (S.status === 'draft') return { text: `${S.period} — qoralama: natija = 2-shakl 270 (${som(c.f270)}), yopilmagan oylar: ${(c.openMonths || []).join(', ')}`, tone: 'warn' };
  return { text: `${S.period} — natija = 2-shakl 270 (${som(c.f270)})`, tone: 'ok' };
}
export function accrualSheet(S, o = {}) {
  const org = o.org || 'Iqror Academy', ms = S.months || [], T = S.totals || {};
  const mv = (x, m) => r2((x && x.months && x.months[m]) || 0);
  const rows = [[org], ['Hisoblash asosidagi statiya matritsasi'], [`Davr: ${dmy(S.from)} — ${dmy(S.to)} · bosh kitob (9xxx), oy yopishning natija yozuvlarisiz`], [accrualSummary(S).text], [],
    ['Bo‘lim', 'Statiya', 'Nomi', '2-shakl satri', ...ms.map(monLabel), 'Jami']];
  for (const sec of ['inc', 'exp']) {
    for (const x of (S.rows || []).filter(r => r.section === sec)) rows.push([sec === 'inc' ? 'Daromad' : 'Xarajat', x.articleId || '', x.name || '', (x.lines || []).join(', '), ...ms.map(m => mv(x, m)), r2(x.total)]);
    rows.push([sec === 'inc' ? 'Daromadlar, jami' : 'Xarajatlar, jami', '', '', '', ...ms.map(m => mv(T[sec], m)), r2(T[sec] && T[sec].total)]);
  }
  rows.push(['Natija (daromad − xarajat)', '', '', '', ...ms.map(m => mv(T.result, m)), r2(T.result && T.result.total)]);
  rows.push(['2-shakl 270', '', '', '', ...ms.map(m => mv(S.f270, m)), r2(S.f270 && S.f270.total)]);
  rows.push([], ['Hisoblash asosi: daromad va xarajat bosh kitobga tushgan oyda (to‘langan oyda emas). Daromad — Kt − Dt, xarajat — Dt − Kt.']);
  return { name: 'Hisoblash matritsasi', rows, cols: [16, 10, 40, 12, ...ms.map(() => 14), 16].map(w => ({ wch: w })) };
}
export const accrualFileName = S => `bosh-kitob-hisoblash-matritsasi-${(S && S.period) || ''}.xlsx`;

// ---------------------------------------------------------------- nazorat hisobotlari (F5.5)
const CTL_GRP = { integrity: 'Butunlik (xato bo‘lsa oy qulflanmaydi)', balances: 'Qoldiqlar', review: 'Ko‘rib chiqish' };
const CTL_LBL = { tb: 'Aylanma: Dt = Kt (oy va boshidan)', forms: '1-shakl: aktiv = passiv, 0000 qoldig‘i, xaritasiz hisob', cf: '4-shakl: pul qoldig‘i, CF belgisi, ichki o‘tkazmalar',
  accrual: 'Hisoblash matritsasi = 2-shakl 270', nine: '9xxx hisoblari oy oxirida 0', abnormal: 'Tabiatiga teskari qoldiq', acc6390: '6390 — aniqlanmagan to‘lovlar',
  acc5910: '5910 — qarorsiz kamomad', adv4230: '4230 — 30 kundan ortiq harakatsiz hisobdor qoldig‘i', manual: 'Qo‘lda yozuvlar', storno: 'Storno va teskari yozuvlar',
  late: 'Kech kiritilgan yozuvlar (oy tugaganidan 5 kun keyin)', big: 'Eng katta 10 yozuv',
  mrev: 'To‘lov tizimi qaytargan, lekin o‘quvchi hisobi tuzatilmagan to‘lovlar' };
const CTL_LVL = { error: 'xato', warn: 'ogohlantirish', info: 'ma’lumot', ok: 'ok' };
export const ctlTitle = c => CTL_LBL[c] || String(c || '');
// band qisqa izohi (bir qator)
export function ctlDetail(i, names) {
  if (!i) return '';
  const n = num(i.n), nm = k => (names && names.E && names.E[k]) || k;   // names — server: { E: { id: ism } } (faqat Direktorga)
  switch (i.code) {
    case 'tb': return n ? `oy farqi ${som(i.month)}, boshidan ${som(i.total)}` : 'teng';
    case 'forms': return n ? [num(i.diff) ? `aktiv − passiv ${som(i.diff)}` : '', num(i.tech0000) ? `0000 qoldig‘i ${som(i.tech0000)}` : '',
      (i.unmapped || []).length ? `xaritasiz: ${i.unmapped.map(u => u.account).join(', ')}` : ''].filter(Boolean).join('; ') || `${n} ta muammo` : 'mos';
    case 'cf': return n ? [num(i.diff) ? `pul farqi ${som(i.diff)}` : '', num(i.unmapped) ? `CF belgisiz qator: ${num(i.unmapped)}` : '',
      num(i.internalNet) ? `ichki o‘tkazmalar sof ${som(i.internalNet)}` : ''].filter(Boolean).join('; ') || `${n} ta muammo` : 'mos';
    case 'accrual': return n ? `farq ${som(i.diff)}` : 'mos';
    case 'nine': return n ? (i.rows || []).map(r => `${r.account}: ${som(r.balance)}`).join(', ') + (i.level === 'info' ? ' — oy hali yopilmagan' : '') : '0';
    case 'abnormal': return n ? (i.rows || []).map(r => `${r.account}: ${som(r.balance)}`).join(', ') : 'yo‘q';
    case 'acc6390': case 'acc5910': return n ? som(i.sum) : '0';
    case 'adv4230': return n ? `${n} ta, ${som(i.sum)}: ` + (i.rows || []).slice(0, 5).map(r => `${nm(r.key)} — ${som(r.balance)} (${num(r.days)} kun)`).join(', ') : 'yo‘q';
    case 'late': return n ? `${n} ta, ${som(i.sum)} (${dmy(i.after)} dan keyin yozilgan)` : 'yo‘q';
    case 'mrev': return n ? `${n} ta, ${som(i.sum)} — «To‘lovlar» bo‘limida qo‘lda tuzating, aks holda 4010 − 6310 mos kelmaydi` : 'yo‘q';
    case 'manual': case 'storno': return n ? `${n} ta, ${som(i.sum)}` : 'yo‘q';
    case 'big': return n ? (i.rows || []).slice(0, 3).map(r => `№ ${r.no} — ${som(r.amount)}`).join(', ') + (n > 3 ? ' …' : '') : 'yo‘q';
    default: return n ? String(n) : '';
  }
}
export function controlSummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  if (S.notStarted) return { text: `Bosh kitob ${dmy(S.glStart)} dan boshlanadi — hisobot hali yo‘q`, tone: 'muted' };
  if (num(S.errors)) return { text: `${S.period} — ${num(S.errors)} ta butunlik xatosi: oy qulflanmaydi`, tone: 'bad' };
  if (num(S.warns)) return { text: `${S.period} — xato yo‘q, ${num(S.warns)} ta ogohlantirish (qulfga to‘sqinlik qilmaydi)`, tone: 'warn' };
  return { text: `${S.period} — xato va ogohlantirish yo‘q`, tone: 'ok' };
}
export function controlSheet(S, o = {}) {
  const org = o.org || 'Iqror Academy', names = S.names || {};
  const rows = [[org], ['Nazorat hisobotlari (RP-21)'], [`Davr: ${dmy(S.from)} — ${dmy(S.to)}`], [controlSummary(S).text], [], ['Guruh', 'Tekshiruv', 'Daraja', 'Soni', 'Izoh']];
  for (const i of S.items || []) rows.push([CTL_GRP[i.group] || i.group || '', ctlTitle(i.code), CTL_LVL[i.level] || i.level || '', num(i.n), ctlDetail(i, names)]);
  const det = (title, items, head, f) => { if (!(items || []).length) return; rows.push([], [title], head); for (const r of items) rows.push(f(r)); };
  const it = c => (S.items || []).find(i => i.code === c) || {};
  det('4230 — harakatsiz hisobdor qoldiqlari', it('adv4230').rows, ['Hisobdor', 'Qoldiq', 'Oxirgi harakat', 'Kun'], r => [(names.E || {})[r.key] || r.key, r2(r.balance), dmy(r.lastDay), num(r.days)]);
  det('Kech kiritilgan yozuvlar', it('late').rows, ['№', 'Sana', 'Yozilgan', 'Summa', 'Asos'], r => [r.no, dmy(r.day), dmy(r.createdDay), r2(r.amount), r.basis || '']);
  det('Qo‘lda yozuvlar', it('manual').rows, ['№', 'Sana', 'Summa', 'Asos', 'Kim'], r => [r.no, dmy(r.day), r2(r.amount), r.basis || '', r.by || '']);
  det('Storno va teskari yozuvlar', it('storno').rows, ['№', 'Sana', 'Summa', 'Asos', 'Asl yozuv №'], r => [r.no, dmy(r.day), r2(r.amount), r.basis || '', r.of == null ? '' : r.of]);
  det('Qo‘lda tuzatiladigan qaytgan to‘lovlar', it('mrev').rows, ['To‘lov', 'Qaytgan kun', 'Summa'], r => [r.id, dmy(r.day), r2(r.amount)]);
  det('Eng katta yozuvlar', it('big').rows, ['№', 'Sana', 'Summa', 'Asos', 'Tur'], r => [r.no, dmy(r.day), r2(r.amount), r.basis || '', kindLabel(r.kind)]);
  return { name: 'Nazorat', rows, cols: [34, 46, 14, 10, 60].map(w => ({ wch: w })) };
}
export const controlFileName = S => `bosh-kitob-nazorat-${(S && S.period) || ''}${S && S.masked ? '-ismsiz' : ''}.xlsx`;

// ---------------------------------------------------------------- qo'lda yozuv (F4.8)
// tahlil matni «S=st1, E=teachers:t1» → { an } yoki { err }; loose — qiymatsiz kalit («TX=», shablon taklifi) tashlanadi
export function parseAn(text, loose = false) {
  const t = String(text == null ? '' : text).trim(), an = {};
  if (!t) return { an };
  for (const part of t.split(/[;,]/).map(s => s.trim()).filter(Boolean)) {
    const i = part.indexOf('=');
    const k = (i < 0 ? '' : part.slice(0, i)).trim().toUpperCase(), v = (i < 0 ? '' : part.slice(i + 1)).trim();
    if (loose && i > 0 && !v && /^[A-Z]{1,4}$/.test(k)) continue;
    if (!/^[A-Z]{1,4}$/.test(k) || !v || v.length > 120) return { err: `Tahlil «${part}» — KALIT=qiymat ko‘rinishida bo‘lsin (masalan S=st1, E=teachers:t1)` };
    if (k in an) return { err: `Tahlil kaliti ${k} ikki marta` };
    an[k] = v;
  }
  return { an };
}
export const anStr = an => Object.keys(an || {}).sort().map(k => `${k}=${an[k]}`).join(', ');
// summa «1 500 000,50» → 1500000.5; bo'sh → 0; xato → null
export function parseAmt(v) {
  const t = String(v == null ? '' : v).replace(/[\s ]/g, '').replace(',', '.');
  if (!t) return 0;
  if (!/^\d{1,12}(\.\d{1,2})?$/.test(t)) return null;
  return Number(t);
}
// shablon → bo'sh qatorlar (har shablon qatori — birinchi hisobvaraq, taklif statiya, tahlil kalitlari)
export function tplLines(tpl) {
  return ((tpl && tpl.lines) || []).map(l => ({ side: l.side, account: (l.accounts || [])[0] || '', options: l.accounts || [], amount: '',
    articleId: l.article || '', an: (l.keys || []).map(k => `${k}=`).join(', '), note: '' }));
}
// qatorlar formasi → server parametri. f: { day, reason, template, reqId, lines: [{side D|K, account, amount, articleId, an, note}] },
//   bt — balansdan tashqari hisobvaraqlar (Set). Xato — { err }.
export function manualPayload(f, bt = new Set()) {
  const reason = String((f && f.reason) || '').replace(/\s+/g, ' ').trim();
  if (reason.length < 10) return { err: 'Sababni yozing (kamida 10 belgi): nima uchun va qaysi hujjat asosida' };
  if (reason.length > 400) return { err: 'Sabab juda uzun (≤ 400 belgi)' };
  const lines = [], rows = (f && f.lines) || [];
  let dt = 0, kt = 0, on = 0;
  for (let i = 0; i < rows.length; i++) {
    const x = rows[i], acc = String(x.account || '').trim(), a = parseAmt(x.amount), n = i + 1;
    if (!acc && !a) continue;   // bo'sh qator
    if (!acc) return { err: `${n}-qator: hisobvaraqni tanlang` };
    if (a == null || a <= 0) return { err: `${n}-qator: summa musbat son bo‘lsin (ko‘pi bilan 2 xona)` };
    if (!['D', 'K'].includes(x.side)) return { err: `${n}-qator: Dt yoki Kt ni tanlang` };
    const p = parseAn(x.an, true); if (p.err) return { err: `${n}-qator: ${p.err}` };
    const l = { account: acc, debit: x.side === 'D' ? a : 0, credit: x.side === 'K' ? a : 0 };
    if (String(x.articleId || '').trim()) l.articleId = String(x.articleId).trim();
    if (Object.keys(p.an).length) l.analytics = p.an;
    if (String(x.note || '').trim()) l.note = String(x.note).trim().slice(0, 300);
    if (!bt.has(acc)) { on++; if (x.side === 'D') dt += a; else kt += a; }
    lines.push(l);
  }
  if (!lines.length) return { err: 'Kamida ikki qator kiriting (debet va kredit)' };
  if (on === 1) return { err: 'Kamida ikki qator bo‘lsin (debet va kredit)' };
  if (Math.round(dt * 100) !== Math.round(kt * 100)) return { err: `Balanslanmagan: Dt ${som(dt)} ≠ Kt ${som(kt)}` };
  const p = { day: String((f && f.day) || '').trim() || null, reason, reqId: f && f.reqId, lines };
  if (f && f.template) p.template = f.template;
  if (!p.day) delete p.day;
  return { p, total: r2(dt) };
}
// qayta tasnif formasi → server parametri. f: { day, reason, reqId, from: { account, articleId, an, without }, to: [{ account, articleId, an, amount, note }] }
export function reclassPayload(f) {
  const reason = String((f && f.reason) || '').replace(/\s+/g, ' ').trim();
  if (reason.length < 10) return { err: 'Sababni yozing (kamida 10 belgi)' };
  const F = (f && f.from) || {}, acc = String(F.account || '').trim();
  if (!acc) return { err: 'Qaysi hisobvaraqdan — kiriting' };
  const pa = parseAn(F.an, true); if (pa.err) return { err: 'Qayerdan: ' + pa.err };
  const without = String(F.without || '').split(/[\s,;]+/).map(s => s.trim().toUpperCase()).filter(Boolean);
  if (without.some(k => !/^[A-Z]{1,4}$/.test(k) || k in pa.an)) return { err: '«Kalitsiz» — tahlil kalitlari (masalan E), qayerdan tahlilida bo‘lmasin' };
  const from = { account: acc };
  if (String(F.articleId || '').trim()) from.articleId = String(F.articleId).trim();
  if (Object.keys(pa.an).length) from.analytics = pa.an;
  if (without.length) from.without = [...new Set(without)];
  const to = []; let sum = 0;
  for (const [i, x] of ((f && f.to) || []).entries()) {
    const a = parseAmt(x.amount), n = i + 1;
    if (!String(x.account || '').trim() && !String(x.articleId || '').trim() && !String(x.an || '').trim() && !a) continue;
    if (a == null || a <= 0) return { err: `${n}-qator: summa musbat son bo‘lsin` };
    const p = parseAn(x.an, true); if (p.err) return { err: `${n}-qator: ${p.err}` };
    const t = { amount: a };
    if (String(x.account || '').trim()) t.account = String(x.account).trim();
    if (String(x.articleId || '').trim()) t.articleId = String(x.articleId).trim();
    if (Object.keys(p.an).length) t.analytics = p.an;
    if (String(x.note || '').trim()) t.note = String(x.note).trim().slice(0, 300);
    to.push(t); sum += a;
  }
  if (!to.length) return { err: 'Qayerga — kamida bitta qator' };
  const p = { day: String((f && f.day) || '').trim() || null, reason, reqId: f && f.reqId, from, to };
  if (!p.day) delete p.day;
  return { p, total: r2(sum) };
}
export function manualSummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  const E = S.entries || [], rev = E.filter(e => e.reversedBy).length, rc = E.filter(e => e.type === 'reclass').length;
  const lock = S.period === 'locked' ? ' · oy qulflangan (storno — bugungi teskari yozuv)' : '';
  if (!E.length) return { text: `${S.month || ''} — qo‘lda yozuv yo‘q${lock}`, tone: 'muted' };
  return { text: `${S.month || ''} — qo‘lda yozuvlar: ${E.length}${rc ? `, shundan qayta tasnif ${rc}` : ''}${rev ? `, storno qilingan ${rev}` : ''}${lock}`, tone: S.period === 'locked' ? 'muted' : 'ok' };
}
// oy yopish qadamlari uchun: shablon kodi → oy yopish qadami (MC-3 / 4 / 5 / 12) bo'yicha soni
export function mcCounts(S) {
  const out = {}, by = (S && S.byTemplate) || {};
  for (const t of (S && S.templates) || []) if (t.mc && by[t.code]) out[t.mc] = (out[t.mc] || 0) + by[t.code];
  return out;
}
export const newReqId = () => (globalThis.crypto && globalThis.crypto.randomUUID ? globalThis.crypto.randomUUID() : `r${Date.now()}${Math.random().toString(36).slice(2, 10)}`).replace(/[^A-Za-z0-9_-]/g, '');

// ---------------------------------------------------------------- F4.9: oylik to'plam (RP-16, E5–E8) va 1C shabloni (FD-03)
//   X — fin_gl_export() javobi: postings (Dt — Kt juftlari), entries (yozuv sarlavhalari), osv, check, names, masked.
//   E1–E4 (kassa qismi) — «Kassa» → oylik to'plam, har kassa bo'yicha (kassa_month_pack).
export const SUB_ORDER = ['S', 'E', 'C', 'F', 'B', 'K', 'CH', 'INV', 'PAY', 'FA', 'A', 'TX', 'DEP', 'P', 'T', 'SV', 'DT', 'O', 'M'];
// subkontolar: tartiblangan kalitlar, birinchi uchtasi qiymatlari (Direktorga — ism, bo'lmasa ID), ortig'i «+n»
export function subconto(an, names) {
  const ks = Object.keys(an && typeof an === 'object' ? an : {}).sort((a, b) => {
    const x = SUB_ORDER.indexOf(a), y = SUB_ORDER.indexOf(b);
    return (x < 0 ? 99 : x) - (y < 0 ? 99 : y) || a.localeCompare(b);
  });
  const val = k => { const v = String(an[k]); return (names && names[k] && names[k][v]) || v; };
  const top = ks.slice(0, 3);
  return { kinds: top.map(k => KEY_LBL[k] || k).join(', ') + (ks.length > 3 ? ` (+${ks.length - 3})` : ''), vals: [0, 1, 2].map(i => top[i] ? val(top[i]) : '') };
}
const xlDay = d => { const s = String(d || '').slice(0, 10); if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return '';
  return { t: 'n', v: Math.round((Date.UTC(+s.slice(0, 4), +s.slice(5, 7) - 1, +s.slice(8, 10)) - Date.UTC(1899, 11, 30)) / 864e5), z: 'dd\\.mm\\.yyyy' }; };
const xlSum = v => ({ t: 'n', v: r2(v), z: '#,##0.00' });
const entOf = (X, p) => (X.entries || {})[p.e] || {};
const eNo = e => e.no ? `${e.no}/${e.year}` : '';
const accTxt = a => (a == null ? '' : String(a));   // audit 2026-12-15 (A8-F5): bir tomonlama provodkaning bo'sh tomoni — «null» emas, bo'sh
// juftlarni hisobvaraq bo'yicha qayta yig'ish (qabul mezoni — OSV aylanmasi bilan solishtiriladi)
//   audit 2026-12-15 (A8-F5): balansdan tashqari qator — bir tomonlama provodka (d yoki k null): bo'sh tomon yig'ilmaydi
export function regroup(X) {
  const m = new Map(), add = (a, k, v) => { if (a == null || a === '') return; const o = m.get(a) || { dt: 0, kt: 0 }; o[k] = r2(o[k] + num(v)); m.set(a, o); };
  for (const p of X.postings || []) { add(p.d, 'dt', p.amount); add(p.k, 'kt', p.amount); }
  return m;
}
export function packCheck(X) {
  const m = regroup(X), bad = [];
  for (const r of (X.osv && X.osv.rows) || []) {
    const g = m.get(r.account) || { dt: 0, kt: 0 };
    if (r2(r.tDt) !== g.dt || r2(r.tKt) !== g.kt) bad.push(r.account);
    m.delete(r.account);
  }
  for (const [a, g] of m) if (g.dt || g.kt) bad.push(a);
  return { ok: !bad.length, bad };
}
export function onecSheet(X) {
  const rows = [['Sana', 'Hujjat №', 'Dt hisobvaraq', 'Kt hisobvaraq', 'Summa', 'Statiya', 'Dt subkonto turlari', 'Dt subkonto 1', 'Dt subkonto 2', 'Dt subkonto 3',
                 'Kt subkonto turlari', 'Kt subkonto 1', 'Kt subkonto 2', 'Kt subkonto 3', 'Mazmun', 'Yozuv ID']];
  const P = X.postings || [];
  for (const p of P) {
    const e = entOf(X, p), d = subconto(p.dAn, X.names), k = subconto(p.kAn, X.names);
    rows.push([xlDay(e.day), eNo(e), accTxt(p.d), accTxt(p.k), xlSum(p.amount), p.dArt || p.kArt || '', d.kinds, ...d.vals, k.kinds, ...k.vals, e.basis || '', p.e]);
  }
  if (!P.length) rows.push(['Shu oyda provodka yo‘q']);
  rows.push([], ['Jami', '', '', '', xlSum(P.reduce((s, p) => s + num(p.amount), 0))],
    [], ['1C: «Загрузка данных из табличного документа» — 1-qator — ustun nomlari; yuklash oralig‘i — birinchi bo‘sh qatorgacha.'],
    ['Ko‘p qatorli yozuv Dt — Kt juftlariga bo‘lingan (summa ulushlanmaydi); storno — manfiy summa (qizil storno).'],
    ['Balansdan tashqari hisobvaraq (001, 006, 007, 014) qatori — bir tomonlama provodka: faqat Dt yoki faqat Kt (1C dagi kabi).'],
    ['Boshlang‘ich qoldiq yozuvlari (0000 bilan) provodkalarga kirmaydi — 1C da «Ввод начальных остатков» orqali E6 OSV «Boshi» ustunlaridan kiritiladi.'],
    [X.masked ? 'Ismsiz nusxa (FD-28): subkonto — ID; to‘liq nusxa (ismlar bilan) — Direktorda' : 'To‘liq nusxa (Direktor): subkonto — nomi, bo‘lmasa ID']);
  return { name: '1C Provodkalar', rows, cols: [11, 10, 9, 9, 16, 9, 18, 22, 18, 12, 18, 22, 18, 12, 50, 26].map(w => ({ wch: w })) };
}
export function packJournalSheet(X, o = {}) {
  const rows = [...head(`E5 Provodkalar jurnali — ${X.month || ''}`, X, o.org)];
  rows.push(['Sana', 'Yozuv №', 'Tur', 'Dt', 'Dt tahlil', 'Kt', 'Kt tahlil', 'Summa', 'Statiya', 'Asos', 'Hujjat']);
  for (const p of X.postings || []) {
    const e = entOf(X, p);
    rows.push([dmy(e.day), eNo(e), kindLabel(e.kind), accTxt(p.d), anText(p.dAn, X.names), accTxt(p.k), anText(p.kAn, X.names), r2(p.amount), p.dArt || p.kArt || '', e.basis || '', sourceLabel(e)]);
  }
  rows.push([], ['Provodkalar', (X.postings || []).length, '', '', '', '', 'Jami', r2((X.postings || []).reduce((s, p) => s + num(p.amount), 0))]);
  return { name: 'E5 Jurnal', rows, cols: [11, 10, 12, 8, 30, 8, 30, 15, 9, 46, 26].map(w => ({ wch: w })) };
}
export function packCardsSheet(X, o = {}) {
  const rows = [...head(`E7 Hisobvaraq kartochkalari — ${X.month || ''}`, X, o.org)];
  rows.push(['Sana', 'Yozuv №', 'Asos', 'Muxbir', 'Tahlil', 'Dt', 'Kt', 'Qoldiq']);
  for (const r of (X.osv && X.osv.rows) || []) {
    let bal = r2(num(r.oDt) - num(r.oKt));
    rows.push([], [`${r.account} ${r.name || ''}`], ['Davr boshi', '', '', '', '', '', '', bal]);
    for (const p of X.postings || []) {
      const e = entOf(X, p);
      if (p.d === r.account) { bal = r2(bal + num(p.amount)); rows.push([dmy(e.day), eNo(e), e.basis || '', accTxt(p.k), anText(p.dAn, X.names), r2(p.amount), '', bal]); }
      if (p.k === r.account) { bal = r2(bal - num(p.amount)); rows.push([dmy(e.day), eNo(e), e.basis || '', accTxt(p.d), anText(p.kAn, X.names), '', r2(p.amount), bal]); }
    }
    rows.push(['Aylanma', '', '', '', '', r2(r.tDt), r2(r.tKt), ''], ['Davr oxiri', '', '', '', '', '', '', r2(num(r.cDt) - num(r.cKt))]);
  }
  return { name: 'E7 Kartochkalar', rows, cols: [11, 10, 46, 9, 34, 15, 15, 16].map(w => ({ wch: w })) };
}
export function packAnalysisSheet(X, o = {}) {
  const rows = [...head(`E8 Hisob tahlillari — ${X.month || ''}`, X, o.org)];
  const nm = new Map(((X.osv && X.osv.rows) || []).map(r => [r.account, r.name || '']));
  // audit 2026-12-15 (A8-F5): bir tomonlama (balansdan tashqari) provodkaning muxbiri yo'q
  const corr = c => c === '' ? '(muxbirsiz — balansdan tashqari)' : `${c} ${nm.get(c) || ''}`.trim();
  for (const r of (X.osv && X.osv.rows) || []) {
    if (!num(r.tDt) && !num(r.tKt)) continue;
    const dt = new Map(), kt = new Map();
    for (const p of X.postings || []) {
      if (p.d === r.account) dt.set(accTxt(p.k), r2((dt.get(accTxt(p.k)) || 0) + num(p.amount)));
      if (p.k === r.account) kt.set(accTxt(p.d), r2((kt.get(accTxt(p.d)) || 0) + num(p.amount)));
    }
    rows.push([`${r.account} ${r.name || ''}`, 'Dt aylanma — muxbir Kt', '', 'Kt aylanma — muxbir Dt', '']);
    const a = [...dt.entries()].sort(), b = [...kt.entries()].sort();
    for (let i = 0; i < Math.max(a.length, b.length); i++)
      rows.push(['', a[i] ? corr(a[i][0]) : '', a[i] ? a[i][1] : '', b[i] ? corr(b[i][0]) : '', b[i] ? b[i][1] : '']);
    rows.push(['', 'Jami Dt', r2(r.tDt), 'Jami Kt', r2(r.tKt)], []);
  }
  return { name: 'E8 Tahlillar', rows, cols: [34, 36, 16, 36, 16].map(w => ({ wch: w })) };
}
export function packCover(X, o = {}) {
  const c = X.check || {}, own = packCheck(X);
  const per = X.period === 'locked' ? 'qulflangan' : 'ochiq — oy qulflanmaguncha raqamlar o‘zgarishi mumkin';
  const rows = [[o.org || 'Iqror Academy'], [`Bosh kitob — oylik to‘plam (RP-16): ${X.month || ''}`], [`Davr: ${dmy(X.from)} — ${dmy(X.to)} · oy ${per}`],
    [X.masked ? 'Ismsiz nusxa (FD-28): o‘quvchi, xodim va kontragent — ID bilan' : 'To‘liq nusxa (Direktor)'], [],
    ['Varaqlar'], ['E5 Jurnal', 'Provodkalar jurnali (Dt — Kt juftlari)'], ['E6 OSV', 'Aylanma-saldo vedomosti'], ['E7 Kartochkalar', 'Har hisobvaraq: davr boshi, provodkalar, qoldiq'],
    ['E8 Tahlillar', 'Har hisobvaraq: muxbir hisobvaraqlar bo‘yicha aylanma'], ['1C Provodkalar', '1C ga yuklash shabloni (FD-03)'],
    ['E1–E4', '«Kassa» → oylik to‘plam (har kassa bo‘yicha)'], [],
    ['Provodkalar', (X.postings || []).length], ['Jami summa', r2(c.amount)],
    ['OSV ga qayta yig‘ish', c.ok && own.ok ? `mos (${num(c.accounts)} hisobvaraq)` : `MOS EMAS: ${[...new Set([...(c.diffs || []).map(d => d.account), ...own.bad])].join(', ')}`]];
  if (num(c.normalized)) rows.push(['Diqqat', `${num(c.normalized)} ta juft aralash ishorali yozuvdan — tomon bo‘yicha aylantirilgan (*)`]);
  return { name: 'Mundarija', rows, cols: [{ wch: 22 }, { wch: 60 }] };
}
export function packSheets(X, o = {}) {
  return [packCover(X, o), packJournalSheet(X, o), Object.assign(osvSheet(X.osv || {}, o), { name: 'E6 OSV' }), packCardsSheet(X, o), packAnalysisSheet(X, o), onecSheet(X)];
}
export const packFileName = X => `bosh-kitob-toplam-${(X && X.month) || ''}${X && X.masked ? '-ismsiz' : ''}.xlsx`;

// ---------------------------------------------------------------- boshlang'ich qoldiq (F4.4)
const dk = v => (num(v) ? `${som(Math.abs(r2(v)))} ${num(v) > 0 ? 'Dt' : 'Kt'}` : '0');
const OPN_WHY = {
  no_snapshot: d => `${d} holati surati biriktirilmagan — «Suratdan tuzish»ni bosing`,
  snapshot_hash: () => 'Surat ma’lumoti buzilgan (nazorat yig‘indisi mos emas) — Direktor yangi surat oladi',
  snapshot_newer: () => 'Yangiroq surat bor — «Qayta tuzish»ni bosing',
  not_locked: d => `${d} gacha bo‘lgan davr hali yopilmagan — Direktor «Kassa» → «Davr»da suratni davrni yopib oladi`,
  period_locked: () => 'Bosh kitobning birinchi oyi qulflangan — avval Direktor oyni qayta ochadi',
  future: () => 'Bosh kitob boshlanadigan kun hali kelmagan',
  problem_errors: () => 'Pastdagi ro‘yxatda xato (⛔) bor — avval uni hal qiling, keyin qayta tuzing',
  empty: () => 'Hali birorta qator yo‘q',
  unbalanced: () => 'Debet va kredit jami teng emas — yetishmayotgan hisobvaraqlarni (ustav, foyda, asosiy vositalar …) kiriting',
  control_missing: (d, a) => `${a}: buxgalter dasturidagi qoldiq kiritilmagan`,
  control_diff: (d, a) => `${a}: buxgalter raqami bilan farq bor`,
};
export function openWhy(code, asOf) {
  const [k, a] = String(code || '').split(':');
  return Object.prototype.hasOwnProperty.call(OPN_WHY, k) ? OPN_WHY[k](dmy(asOf), a || '') : String(code || '');
}
export function openSummary(S) {
  if (!S) return { text: '', tone: 'muted' };
  const o = S.opening, d = dmy(S.asOf);
  if (!o) return { text: (S.snapshots || []).length ? `${d} holati: hali tuzilmagan` : `${d} holati surati hali olinmagan`, tone: 'muted' };
  if (o.status === 'approved') return { text: `Tasdiqlangan — ${o.approvedByName || ''}, ${dmy(o.approvedAt)}`, tone: 'ok' };
  if (o.status === 'void') return { text: `Bekor qilingan — ${o.voidReason || ''}`, tone: 'muted' };
  const n = ((o.check || {}).reasons || []).length;
  return n ? { text: `Tuzilmoqda — tasdiqlashgacha ${n} ta ish qoldi`, tone: 'warn' } : { text: 'Tayyor — Direktor tasdig‘ini kutmoqda', tone: 'ok' };
}
// tahrir formasi: har hisobvaraq uchun buxgalter raqami (bo'sh — kiritilmagan, 0 — qoldiq yo'q) va buxgalter qatorlari.
//   full — server hamma qatorni berganmi (5000 dan ko'p bo'lsa — yo'q: unda qatorlar tahrirlanmaydi, aks holda ko'rinmagani o'chib ketardi)
export function openForm(S) {
  const o = (S && S.opening) || {}, A = (o.check || {}).accounts || [];
  return { dirty: false, full: (o.lines || []).length >= A.reduce((s, a) => s + num(a.lines), 0), note: o.note || '',
    ctl: A.map(a => ({ account: a.account, fixed: true, side: num(a.control == null ? a.total : a.control) < 0 ? 'K' : 'D', amount: a.control == null ? '' : som(Math.abs(num(a.control))) })),
    lines: (o.lines || []).filter(l => l.origin === 'accountant').map(l => ({ side: num(l.debit) ? 'D' : 'K', account: l.account, amount: som(num(l.debit) || num(l.credit)),
      articleId: l.articleId || '', an: anStr(l.analytics), note: l.note || '' })) };
}
export function openPayload(f, S) {
  const o = (S && S.opening) || {}, sys = new Set(((o.check || {}).accounts || []).filter(a => a.required).map(a => a.account));
  const p = { id: o.id, rev: o.rev, note: String((f && f.note) || '').trim(), controls: [] }, seen = new Set();
  const side = (x, v) => ({ debit: x.side === 'K' ? 0 : v, credit: x.side === 'K' ? v : 0 });
  for (const x of (f && f.ctl) || []) {
    const a = String(x.account || '').trim(), t = String(x.amount == null ? '' : x.amount).trim();
    if (!t) continue;
    if (!a) return { err: 'Nazorat raqami: hisobvaraq yozilmagan' };
    const v = parseAmt(t); if (v == null) return { err: `${a}: nazorat raqami noto‘g‘ri («${t}»)` };
    if (seen.has(a)) return { err: `${a}: nazorat raqami ikki marta kiritilgan` }; seen.add(a);
    p.controls.push({ account: a, ...side(x, v) });
  }
  if (!f || !f.full) return { p };
  p.lines = [];
  for (const [i, x] of (f.lines || []).entries()) {
    const a = String(x.account || '').trim(), n = i + 1;
    if (!a && !String(x.amount || '').trim()) continue;   // bo'sh qator
    if (!a) return { err: `${n}-qator: hisobvaraq yozilmagan` };
    const v = parseAmt(x.amount); if (!v) return { err: `${n}-qator (${a}): summa noto‘g‘ri` };
    const an = parseAn(x.an, true); if (an.err) return { err: `${n}-qator (${a}): ${an.err}` };
    const note = String(x.note || '').trim();
    if (sys.has(a) && note.length < 3) return { err: `${n}-qator: ${a} ni dastur o‘zi hisoblagan — qo‘shimcha qatorga izoh yozing (farq sababi)` };
    p.lines.push({ account: a, ...side(x, v), articleId: String(x.articleId || '').trim().toUpperCase() || null, analytics: an.an, note });
  }
  return { p };
}
export function openSheet(S, o = {}) {
  const x = S.opening || {}, c = x.check || {};
  const rows = [[o.org || 'Iqror Academy'], [`Bosh kitobning boshlang‘ich qoldig‘i — ${dmy(S.asOf)} holatiga`], [openSummary(S).text], [],
    ['Hisobvaraq', 'Nomi', 'Dastur hisobi', 'Tuzatish (yanvar)', 'Buxgalter qatorlari', 'Jami (Dt +, Kt −)', 'Buxgalter raqami', 'Farq']];
  for (const a of c.accounts || []) rows.push([a.account, a.name || '', r2(a.system), r2(a.adjust), r2(a.accountant), r2(a.total), a.control == null ? '' : r2(a.control), a.diff == null ? '' : r2(a.diff)]);
  rows.push([], ['Debet jami', '', '', '', '', r2(c.debit)], ['Kredit jami', '', '', '', '', r2(c.credit)], ['Farq (0000)', '', '', '', '', r2(num(c.credit) - num(c.debit))]);
  if ((x.problems || []).length) { rows.push([], ['Muammo va ogohlantirishlar'], ['Daraja', 'Matn', 'Summa']); for (const p of x.problems) rows.push([CTL_LVL[p.level] || p.level, p.message, p.amount == null ? '' : r2(p.amount)]); }
  if ((c.reasons || []).length) { rows.push([], ['Tasdiqlash uchun qolgan ishlar']); for (const k of c.reasons) rows.push([openWhy(k, S.asOf)]); }
  return { name: 'Boshlangich qoldiq', rows, cols: [12, 40, 18, 18, 18, 18, 18, 16].map(w => ({ wch: w })) };
}
export const openFileName = S => `bosh-kitob-boshlangich-qoldiq-${(S && S.asOf) || ''}.xlsx`;

// ---------------------------------------------------------------- oyna
export async function openGL(ctx, o) {
  C = ctx; O = o || {};
  if ((SEL.tab === 'payroll' && !O.payroll) || (SEL.tab === 'manual' && !O.manual) || (SEL.tab === 'recon' && !O.recon) || (SEL.tab === 'target' && !O.target) || (SEL.tab === 'forms' && !O.forms) || (SEL.tab === 'cf' && !O.cf) || (SEL.tab === 'accrual' && !O.accrual) || (SEL.tab === 'control' && !O.control)) SEL.tab = 'osv';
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
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button>${O.export ? '<button type="button" class="btn ghost2" id="gl-pack" title="E5–E8 va 1C shabloni — tanlangan oy (yoki «Boshi» sanasi oyi)">⬇ Oylik to‘plam (1C)</button><button type="button" class="btn ghost2" id="gl-pack-pdf" title="O‘sha to‘plam — PDF">⬇ To‘plam PDF</button>' : ''}<button type="button" class="btn ghost2" id="gl-pdf" disabled>⬇ PDF</button><button type="button" class="btn gold" id="gl-xlsx" disabled>⬇ Excel (XLSX)</button></div>`;
  C.openModal('wide'); $('#m-x').onclick = $('#m-cancel').onclick = () => { if (keepOpen()) C.closeModal(); };
  $('#gl-tabs').onclick = ev => { const b = ev.target.closest('[data-tab]'); if (!b || !keepOpen()) return; SEL.tab = b.dataset.tab; openGL(C, O); };
  filters(today);
  $('#gl-load').onclick = () => { if (!keepOpen()) return; readFilters(); load(); };
  $('#gl-xlsx').onclick = () => exportX(); $('#gl-pdf').onclick = () => exportX('pdf');
  if (O.export) { $('#gl-pack').onclick = () => { readFilters(); exportPack(); }; $('#gl-pack-pdf').onclick = () => { readFilters(); exportPack('pdf'); }; }
  load();
}

function filters(today) {
  const t = SEL.tab, F = $('#gl-flt');
  const per = lbl('Boshi', `<input type="date" id="gl-from" value="${esc(SEL.from)}" style="${FLD}">`) + lbl('Oxiri', `<input type="date" id="gl-to" value="${esc(SEL.to)}" style="${FLD}">`);
  const acc = need => lbl('Hisobvaraq' + (need ? '' : ' (ixtiyoriy)'), `<input id="gl-acc" value="${esc(SEL.account)}" placeholder="masalan 4010" maxlength="8" style="${FLD}">`);
  if (t === 'osv') F.innerHTML = per + acc(false) + lbl('Kesim (hisobvaraq bilan)', `<select id="gl-by" style="${FLD}">${opt('', '— yo‘q —', SEL.by)}${opt('article', 'Statiya', SEL.by)}${
    Object.keys(KEY_LBL).map(k => opt(k, KEY_LBL[k], SEL.by)).join('')}</select>`);
  else if (t === 'card') F.innerHTML = per + acc(true) + lbl('Tahlil kaliti (ixtiyoriy)', `<select id="gl-key" style="${FLD}">${opt('', '— hammasi —', SEL.key)}${
    Object.keys(KEY_LBL).map(k => opt(k, KEY_LBL[k], SEL.key)).join('')}</select>`) + lbl('Qiymati (ID)', `<input id="gl-val" value="${esc(SEL.value)}" style="${FLD}">`)
    + lbl('Statiya (ixtiyoriy; «-» — statiyasiz)', `<input id="gl-art" value="${esc(SEL.article)}" maxlength="12" placeholder="masalan EX-10" style="${FLD}">`);
  else if (t === 'journal') F.innerHTML = per + acc(false) + lbl('Tur', `<select id="gl-kind" style="${FLD}">${opt('', '— hammasi —', SEL.kind)}${
    Object.keys(KIND_LBL).map(k => opt(k, KIND_LBL[k], SEL.kind)).join('')}</select>`) + lbl('Yozuv № yoki hujjat ID', `<input id="gl-q" value="${esc(SEL.q)}" style="${FLD}">`);
  else if (t === 'analysis') F.innerHTML = per + acc(true);
  else if (t === 'opening') F.innerHTML = '';
  else F.innerHTML = lbl('Oy', `<input type="month" id="gl-month" value="${esc(SEL.month || '')}" style="${FLD}">`)
    + `<div class="small muted" style="align-self:end;padding-bottom:10px">${t === 'payroll' ? 'Bo‘sh — oxirgi tasdiqlangan tugagan oy' : t === 'manual' || t === 'target' ? 'Bo‘sh — joriy oy' : t === 'recon' || t === 'forms' || t === 'cf' || t === 'accrual' || t === 'control' ? 'Bo‘sh — o‘tgan oy' : 'Bo‘sh — oxirgi tugagan oy'}</div>`;
  void today;
}
function readFilters() {
  const v = id => { const el = $('#' + id); return el ? String(el.value || '').trim() : null; };
  for (const [k, id] of [['from', 'gl-from'], ['to', 'gl-to'], ['account', 'gl-acc'], ['by', 'gl-by'], ['key', 'gl-key'], ['value', 'gl-val'],
                         ['article', 'gl-art'], ['kind', 'gl-kind'], ['q', 'gl-q'], ['month', 'gl-month']]) { const x = v(id); if (x !== null) SEL[k] = x; }
}

let R = null, busy = false;
async function call(limit) {
  const p = { from: SEL.from, to: SEL.to };
  if (SEL.tab === 'osv') return C.rpc('fin_gl_osv', { p: { ...p, account: SEL.account || null, by: SEL.account ? (SEL.by || null) : null } });
  if (SEL.tab === 'card') return C.rpc('fin_gl_card', { p: { ...p, account: SEL.account, key: SEL.key || null, value: SEL.key ? SEL.value : null, article: SEL.article || null, limit } });
  if (SEL.tab === 'journal') return C.rpc('fin_gl_journal', { p: { ...p, account: SEL.account || null, kind: SEL.kind || null, q: SEL.q || null, limit } });
  if (SEL.tab === 'analysis') return C.rpc('fin_gl_analysis', { p: { ...p, account: SEL.account } });
  if (SEL.tab === 'payroll') return C.rpc('fin_gl_payroll_state', { p: SEL.month ? { month: SEL.month } : {} });
  if (SEL.tab === 'manual') return C.rpc('fin_gl_manual_state', { p: SEL.month ? { month: SEL.month } : {} });
  if (SEL.tab === 'recon') return C.rpc('fin_gl_recon', { p: SEL.month ? { month: SEL.month } : {} });
  if (SEL.tab === 'target') return C.rpc('fin_gl_target_state', { p: SEL.month ? { month: SEL.month } : {} });
  if (SEL.tab === 'forms') return C.rpc('fin_gl_forms', { p: SEL.month ? { period: SEL.month } : {} });
  if (SEL.tab === 'cf') return C.rpc('fin_gl_cf', { p: SEL.month ? { period: SEL.month } : {} });
  if (SEL.tab === 'accrual') return C.rpc('fin_gl_accrual', { p: SEL.month ? { period: SEL.month } : {} });
  if (SEL.tab === 'opening') return C.rpc('fin_gl_opening_state', {});
  if (SEL.tab === 'control') return C.rpc('fin_gl_control', { p: SEL.month ? { period: SEL.month } : {} });
  return C.rpc('fin_gl_close_state', { p_period: SEL.month || null });
}
async function load() {
  if (busy) return;
  if (['card', 'analysis'].includes(SEL.tab) && !SEL.account) { $('#gl-body').innerHTML = '<div class="empty">Hisobvaraqni kiriting (masalan, 4010) yoki OSV qatorini bosing.</div>'; return; }
  busy = true; R = null; $('#gl-xlsx').disabled = $('#gl-pdf').disabled = true; $('#gl-doc').innerHTML = '';
  $('#gl-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
  try { R = await call(500); draw(); $('#gl-xlsx').disabled = $('#gl-pdf').disabled = ['close', 'manual'].includes(SEL.tab) || (['forms', 'cf', 'accrual', 'control'].includes(SEL.tab) && !!R.notStarted) || (SEL.tab === 'opening' && !R.opening); }
  catch (e) { $('#gl-body').innerHTML = ''; C.toast(errText(e), true); }
  finally { busy = false; }
}
// Bitta manba — ikki format (Excel va PDF, reliz 68): { sheets, file, msg }; PDF — o'sha varaqlardan (fin-pdf.js, C.savePdf)
async function exportData() {
  const o = { org: O.org || '' };
  if (SEL.tab === 'forms') return { sheets: formsSheets(R, o), file: formsFileName(R), msg: '1-shakl va 2-shakl (qoralama)' };
  if (SEL.tab === 'cf') return { sheets: cfSheets(R, o), file: cfFileName(R), msg: '4-shakl pul oqimi (qoralama)' };
  if (SEL.tab === 'accrual') { const sh = accrualSheet(R, o); return { sheets: [sh], file: accrualFileName(R), msg: sh.name }; }
  if (SEL.tab === 'opening') return { sheets: [openSheet(R, o)], file: openFileName(R), msg: 'boshlang‘ich qoldiq' };
  if (SEL.tab === 'control') { const sh = controlSheet(R, o); return { sheets: [sh], file: controlFileName(R), msg: sh.name + (R.masked ? ' (ismsiz)' : '') }; }
  const D = ['card', 'journal'].includes(SEL.tab) && R.truncated ? await call(5000) : R;   // eksport — 5000 qatorgacha
  const sh = { osv: osvSheet, card: cardSheet, journal: journalSheet, analysis: analysisSheet, payroll: payrollSheet, recon: reconSheet, target: targetSheet }[SEL.tab](D, o);
  return { sheets: [sh], msg: sh.name + (D.masked ? ' (ismsiz)' : ''),
    file: ['payroll', 'recon', 'target'].includes(SEL.tab) ? `bosh-kitob-${{ recon: 'solishtiruv', target: 'maqsadli-reyestr' }[SEL.tab] || 'maosh'}-${D.month || ''}${D.masked ? '-ismsiz' : ''}.xlsx` : fileName(SEL.tab, D) };
}
const xlsxOk = () => { const X = window.XLSX; if (X && X.utils && X.writeFile) return true; C.toast('Excel kutubxonasi hali yuklanmadi — sahifani yangilab qayta urining', true); return false; };
async function writeFile(fmt, sheets, file) {
  if (fmt === 'pdf') return C.savePdf(sheets, file);
  const X = window.XLSX, wb = X.utils.book_new();
  for (const sh of sheets) { const ws = X.utils.aoa_to_sheet(sh.rows); ws['!cols'] = sh.cols; X.utils.book_append_sheet(wb, ws, sh.name); }
  X.writeFile(wb, file);
}
async function exportX(fmt) {
  if (!R || (fmt !== 'pdf' && !xlsxOk())) return;
  const b = fmt === 'pdf' ? $('#gl-pdf') : null; if (b) b.disabled = true;
  try { const F = await exportData(); await writeFile(fmt, F.sheets, F.file); C.toast('Saqlandi: ' + F.msg); }
  catch (e) { C.toast((fmt === 'pdf' ? 'PDF' : 'Excel') + ' fayl tuzilmadi: ' + errText(e), true); }
  finally { if (b && !busy) b.disabled = $('#gl-xlsx').disabled; }
}
async function exportPack(fmt) {
  if (fmt !== 'pdf' && !xlsxOk()) return;
  const month = (['close', 'payroll', 'manual', 'recon', 'target', 'forms', 'cf', 'accrual', 'control'].includes(SEL.tab) ? SEL.month : String(SEL.from || '').slice(0, 7)) || '';
  const bs = ['#gl-pack', '#gl-pack-pdf'].map(x => $(x)).filter(Boolean); bs.forEach(b => { b.disabled = true; });
  try {
    const D = await C.rpc('fin_gl_export', { p: month ? { month } : {} });
    await writeFile(fmt, packSheets(D, { org: O.org || '' }), packFileName(D));
    const ok = D.check && D.check.ok && packCheck(D).ok;
    C.toast(`Saqlandi: oylik to‘plam ${D.month} — ${(D.postings || []).length} provodka` + (ok ? '' : ' · DIQQAT: OSV bilan mos emas (Mundarija varag‘i)') + (D.masked ? ' (ismsiz)' : ''), !ok);
  } catch (e) { C.toast('To‘plam tuzilmadi: ' + errText(e), true); }
  finally { bs.forEach(b => { b.disabled = false; }); }
}
const osvTr = (x, i, by) => `<tr data-i="${i}" style="cursor:pointer"><td data-label="Hisob"><b>${esc(x.account)}</b></td><td data-label="Nomi">${esc(x.name || '')}</td>${by ? `<td data-label="Kesim">${esc(keyText(by, x.key, R.names))}</td>` : ''}
          ${td(x.oDt)}${td(x.oKt)}${td(x.tDt)}${td(x.tKt)}${td(x.cDt, 1)}${td(x.cKt, 1)}</tr>`;
const goCard = d => { Object.assign(SEL, { tab: 'card', account: d.account, key: d.key || '', value: d.value || '', article: d.article || '' }); openGL(C, O); };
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
        ${R.rows.map((x, i) => osvOff(R, x) ? '' : osvTr(x, i, by)).join('')}
        <tr><td><b>Jami</b></td><td></td>${by ? '<td></td>' : ''}${td(T.oDt, 1)}${td(T.oKt, 1)}${td(T.tDt, 1)}${td(T.tKt, 1)}${td(T.cDt, 1)}${td(T.cKt, 1)}</tr>
        ${R.rows.some(x => osvOff(R, x)) ? `<tr><td colspan="${by ? 9 : 8}" class="small muted">Balansdan tashqari hisobvaraqlar (jamiga kirmaydi)</td></tr>${R.rows.map((x, i) => osvOff(R, x) ? osvTr(x, i, by) : '').join('')}` : ''}</tbody></table></div>`
      : '<div class="empty" style="margin-top:8px">Bu davrda harakat va qoldiq yo‘q.</div>'}`;
    const tb = $('#gl-osv'); if (tb) tb.onclick = ev => { const tr = ev.target.closest('tr[data-i]'); if (!tr) return; const x = R.rows[+tr.dataset.i];
      goCard(osvDrill(R, x)); };
  } else if (t === 'card') {
    B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>${esc(R.account)} ${esc(R.name || '')}</b>${R.key ? ` · ${esc(KEY_LBL[R.key] || R.key)}: ${esc(keyText(R.key, R.value || '', R.names))}` : ''}${R.article ? ` · ${esc(artText(R.article))}` : ''}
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
      <div class="small muted" style="margin-top:6px">Ko‘p qatorli yozuv Dt — Kt juftlariga bo‘lingan (1C eksporti bilan bir xil; summa ulushlanmaydi).</div>`;
  } else if (t === 'payroll') drawPayroll();
  else if (t === 'recon') drawRecon();
  else if (t === 'target') drawTarget();
  else if (t === 'forms') drawForms();
  else if (t === 'cf') drawCf();
  else if (t === 'accrual') drawAccrual();
  else if (t === 'control') drawControl();
  else if (t === 'opening') drawOpening();
  else if (t === 'manual') drawManual();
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
      ${(S.steps || []).map(s => `<tr><td data-label="Qadam">${esc(stepLabel(s.code))}${s.info && s.info.target ? `<div class="small ${s.info.target.ok ? 'muted' : ''}" style="${s.info.target.ok ? '' : 'color:#B42318'}">Maqsadli reyestr: ${esc(targetCheckText(s.info.target))}</div>` : ''}${s.confirm ? `<div class="small muted">${esc(s.confirm.byName || '')}${s.confirm.note ? ' — ' + esc(s.confirm.note) : ''}</div>` : ''}</td>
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
function drawRecon() {
  const B = $('#gl-body'), sm = reconSummary(R), tn = TONE[sm.tone];
  const sec = ([k, title, kl, gl, sub]) => { const S = (R.sections || {})[k] || {}, rows = S.rows || [];
    return `<h4 style="margin:12px 0 6px">${esc(title)} ${num(S.bad) ? chip(`${num(S.bad)} farq`, '#B42318', '#FDECEC') : chip('✓ mos', '#027A48', '#ECFDF3')}
        <span class="small muted">${esc(dmy(S.asOf))} holati · kalitlar ${num(S.n)} · bosh kitob ${esc(som(S.gl))} · registr ${esc(som(S.sub))}</span></h4>
      ${rows.length ? `<div class="tablewrap" style="max-height:300px;overflow:auto"><table><thead><tr><th>${esc(kl)}</th><th style="text-align:right">${esc(gl)}</th><th style="text-align:right">${esc(sub)}</th><th style="text-align:right">Farq</th></tr></thead><tbody>
        ${rows.map(x => `<tr${x.test ? ' style="opacity:.6"' : ''}><td data-label="${esc(kl)}">${esc(reconKey(k, x.key, R))}${x.test ? ' ' + chip('sinov — sanalmaydi', '#344054', '#F2F4F7') : ''}</td>
          ${td(x.gl)}${td(x.sub)}<td style="text-align:right;white-space:nowrap">${num(x.diff) ? `<b style="color:#B42318">${esc(som(x.diff))}</b>` : '✓'}</td></tr>`).join('')}</tbody></table></div>`
      : `<div class="small muted">${k === 'acc' || k === 'st' ? (num(S.n) ? 'Farqli qator yo‘q.' : 'Qoldiq yo‘q.') : 'Qoldiq yo‘q.'}</div>`}`; };
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">Oy oxiri: ${esc(dmy(R.to))} · davr: ${esc(R.period === 'locked' ? 'qulflangan' : 'ochiq')} · o‘quvchi kartochkasi bugungi (${esc(dmy(R.today))}) holat bilan solishtiriladi</div>
      <div class="small muted">Farq bo‘lsa oyni qulflab bo‘lmaydi (MC-1). Bosh kitob qatorlari — «Kartochka» varag‘ida (hisobvaraq va tahlil kaliti bilan).</div>${maskNote()}</div>
    ${RECON_SEC.map(sec).join('')}`;
}
function drawForms() {
  const S = R, B = $('#gl-body'), sm = formsSummary(S), tn = TONE[sm.tone];
  if (S.notStarted) { B.innerHTML = `<div class="empty">${esc(sm.text)}</div>`; return; }
  const p = formsProblems(S), neg = (S.checks && S.checks.negative) || [];
  const v = (x, b) => `<td style="text-align:right;white-space:nowrap">${x == null ? '—' : b ? `<b>${esc(som(x))}</b>` : esc(som(x))}</td>`;
  const f1 = (S.form1 || []).map(x => x.kind === 'head'
    ? `<tr><td colspan="4" style="background:#F2F4F7"><b>${esc(x.name)}</b></td></tr>`
    : `<tr><td data-label="Satr">${esc(x.code)}</td><td data-label="Ko‘rsatkich">${x.total ? `<b>${esc(x.name)}</b>` : esc(x.name)}</td>${v(x.start, x.total)}${v(x.end, x.total)}</tr>`).join('');
  const f2 = (S.form2 || []).map(x => `<tr><td data-label="Satr">${esc(x.code)}</td><td data-label="Ko‘rsatkich">${x.total || x.kind === 'res' ? `<b>${esc(x.name)}</b>` : esc(x.name)}${
      x.kind === 'res' && num(x.value) < 0 ? ' ' + chip('zarar', '#B42318', '#FDECEC') : ''}</td>${v(x.prev, x.total)}${v(x.value, x.total || x.kind === 'res')}</tr>`).join('');
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">Balans: ${esc(dmy(S.to))} holati (davr boshi — ${esc(dmy(S.yearStart))}) · natijalar: ${esc(dmy(S.from))} — ${esc(dmy(S.to))} (yil boshidan yig‘ma)</div>
      <div class="small muted">${esc(formsNote)} Hammasi bosh kitobdan hisoblanadi; oy yopilmagan bo‘lsa natija 450-satrda (taqsimlanmagan foyda) ko‘rinadi.</div></div>
    ${p.length ? `<div class="small" style="margin-top:8px;color:#B42318"><b>Tuzatish kerak</b><ul style="margin:4px 0 0 18px">${p.map(x => `<li>${esc(x)}</li>`).join('')}</ul></div>` : ''}
    ${neg.length ? `<div class="small muted" style="margin-top:6px">Manfiy qoldiq (tekshirib ko‘ring): ${neg.map(x => esc(`${x.code}: ${som(x.value)}`)).join(', ')}</div>` : ''}
    <h4 style="margin:12px 0 6px">1-shakl. Buxgalteriya balansi</h4>
    <div class="tablewrap" style="max-height:420px;overflow:auto"><table><thead><tr><th>Satr</th><th>Ko‘rsatkich</th><th style="text-align:right">Davr boshiga</th><th style="text-align:right">Davr oxiriga</th></tr></thead><tbody>${f1}</tbody></table></div>
    <h4 style="margin:12px 0 6px">2-shakl. Moliyaviy natijalar to‘g‘risida hisobot</h4>
    <div class="tablewrap" style="max-height:420px;overflow:auto"><table><thead><tr><th>Satr</th><th>Ko‘rsatkich</th><th style="text-align:right">O‘tgan yil shu davri</th><th style="text-align:right">Hisobot davri</th></tr></thead><tbody>${f2}</tbody></table></div>`;
}
function drawAccrual() {
  const S = R, B = $('#gl-body'), sm = accrualSummary(S), tn = TONE[sm.tone];
  if (S.notStarted) { B.innerHTML = `<div class="empty">${esc(sm.text)}</div>`; return; }
  const p = accrualProblems(S), ms = S.months || [], T = S.totals || {};
  const cell = (x, m, b) => td((x && x.months && x.months[m]) || 0, b);
  const line = (lbl, x, b) => `<tr><td colspan="2">${b ? `<b>${esc(lbl)}</b>` : esc(lbl)}</td>${ms.map(m => cell(x, m, b)).join('')}${td(x && x.total, true)}</tr>`;
  const sec = k => (S.rows || []).filter(r => r.section === k).map(x => `<tr><td data-label="Statiya"><b>${esc(x.articleId || '—')}</b></td><td data-label="Nomi">${esc(x.name || '')}
      <span class="small muted">${esc((x.lines || []).join(', '))}</span></td>${ms.map(m => cell(x, m)).join('')}${td(x.total, true)}</tr>`).join('');
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">Davr: ${esc(dmy(S.from))} — ${esc(dmy(S.to))} · daromad va xarajat bosh kitobga tushgan oyda (to‘langan oyda emas)</div>
      <div class="small muted">Manba — 9xxx hisoblari, 2-shakl bilan bir xil (oy yopishning natija yozuvlarisiz). Tannarx (2010) oy yopilganda (MC-7) kiradi. Kassa asosidagi matritsa — «Buxgalteriya» → «Statiya matritsasi».</div></div>
    ${p.length ? `<div class="small" style="margin-top:8px;color:#B42318"><b>Tuzatish kerak</b><ul style="margin:4px 0 0 18px">${p.map(x => `<li>${esc(x)}</li>`).join('')}</ul></div>` : ''}
    <div class="tablewrap" style="max-height:520px;overflow:auto;margin-top:8px"><table><thead><tr><th>Statiya</th><th>Nomi</th>${ms.map(m => `<th style="text-align:right">${esc(monLabel(m))}</th>`).join('')}<th style="text-align:right">Jami</th></tr></thead><tbody>
      <tr><td colspan="${ms.length + 3}" style="background:#F2F4F7"><b>Daromadlar</b></td></tr>${sec('inc')}${line('Daromadlar, jami', T.inc, true)}
      <tr><td colspan="${ms.length + 3}" style="background:#F2F4F7"><b>Xarajatlar</b></td></tr>${sec('exp')}${line('Xarajatlar, jami', T.exp, true)}
      ${line('Natija (daromad − xarajat)', T.result, true)}${line('2-shakl 270', S.f270)}</tbody></table></div>`;
}
function drawControl() {
  const S = R, B = $('#gl-body'), sm = controlSummary(S), tn = TONE[sm.tone], names = S.names || {};
  if (S.notStarted) { B.innerHTML = `<div class="empty">${esc(sm.text)}</div>`; return; }
  const LT = { error: TONE.bad, warn: TONE.warn, info: TONE.muted, ok: TONE.ok };
  const grp = g => (S.items || []).filter(i => i.group === g).map(i => `<tr><td data-label="Tekshiruv">${esc(ctlTitle(i.code))}</td>
      <td data-label="Daraja">${chip(CTL_LVL[i.level] || i.level, (LT[i.level] || TONE.muted)[0], (LT[i.level] || TONE.muted)[1])}</td>
      <td data-label="Izoh" class="small">${esc(ctlDetail(i, names))}</td></tr>`).join('');
  const it = c => (S.items || []).find(i => i.code === c) || {};
  const list = (title, rows, f) => (rows || []).length ? `<h4 style="margin:12px 0 6px">${esc(title)}</h4><div class="small">${rows.map(r => esc(f(r))).join('<br>')}</div>` : '';
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">Davr: ${esc(dmy(S.from))} — ${esc(dmy(S.to))} · holat: ${esc(S.status || '')}</div>
      <div class="small muted">Butunlik xatosi bo‘lsa oy yopishda MC-1 «control» bandi xato beradi va oy qulflanmaydi. Ogohlantirishlar faqat ko‘rib chiqish uchun.${S.masked ? ' Ismlar faqat Direktorga ko‘rinadi.' : ''}</div></div>
    ${['integrity', 'balances', 'review'].map(g => `<h4 style="margin:12px 0 6px">${esc(CTL_GRP[g])}</h4><div class="tablewrap"><table class="tbl-checks"><thead><tr><th>Tekshiruv</th><th>Daraja</th><th>Izoh</th></tr></thead><tbody>${grp(g)}</tbody></table></div>`).join('')}
    ${list('Kech kiritilgan yozuvlar', it('late').rows, r => `№ ${r.no} · ${dmy(r.day)} · yozilgan ${dmy(r.createdDay)} · ${som(r.amount)} — ${r.basis || ''}`)}
    ${list('Storno va teskari yozuvlar', it('storno').rows, r => `№ ${r.no} · ${dmy(r.day)} · ${som(r.amount)}${r.of != null ? ` · asl № ${r.of}` : ''} — ${r.basis || ''}`)}`;
}
// Boshlang'ich qoldiq: hisob-kitob va tekshiruvlar serverda; bu yerda faqat ko'rsatish, buxgalter raqamlari va tugmalar.
let OF = null;
const keepOpen = () => { if (SEL.tab !== 'opening' || !OF || !OF.dirty || window.confirm('Boshlang‘ich qoldiqdagi o‘zgarishlar saqlanmagan. Tashlab ketilsinmi?')) { OF = null; return true; } return false; };
function drawOpening() {
  const S = R, B = $('#gl-body'), o = S.opening, sm = openSummary(S), tn = TONE[sm.tone], c = (o && o.check) || {}, can = S.can || { edit: true, approve: true };
  const draft = !!o && o.status === 'draft', live = !!o && o.status !== 'void', ed = draft && can.edit, snaps = S.snapshots || [], sn = snaps[0];
  if (draft && (!OF || OF.id !== o.id || OF.rev !== o.rev)) OF = Object.assign(openForm(S), { id: o.id, rev: o.rev });
  const F = draft ? OF : null, probs = live ? o.problems || [] : [], ic = { error: '⛔', warn: '⚠️' };
  const inp = (attr, v, ph, w) => `<input ${attr} value="${esc(v)}" placeholder="${esc(ph || '')}" style="${FLD};padding:7px 9px;min-width:${w || 110}px">`;
  const sel = (attr, v) => `<select ${attr} style="${FLD};padding:7px 6px;width:auto">${opt('D', 'Dt', v)}${opt('K', 'Kt', v)}</select>`;
  const accs = live ? c.accounts || [] : [];
  const ctlCell = (a, i) => ed ? `<div style="display:flex;gap:4px">${inp(`data-oc="${i}" data-f="amount" inputmode="decimal" aria-label="${esc(a.account)} — buxgalter raqami"`, F.ctl[i].amount, a.required ? 'majburiy' : '', 120)}${sel(`data-oc="${i}" data-f="side"`, F.ctl[i].side)}</div>` : a.control == null ? '—' : esc(dk(a.control));
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">Bosh kitob <b>${esc(dmy(S.start))}</b> dan boshlanadi. Bu yerda har hisobvaraqning <b>${esc(dmy(S.asOf))}</b> oxiridagi qoldig‘i tuziladi va tasdiqlanadi.</div>
      <div class="small muted">Tartib: 1) Direktor «Kassa» → «Davr»da ${esc(dmy(S.asOf))} holati suratini oladi; 2) buxgalter suratdan tuzadi va o‘z dasturidagi qoldiqlarni kiritadi; 3) hammasi mos bo‘lgach Direktor tasdiqlaydi. Dt — debet, Kt — kredit.</div>
      <div class="small" style="margin-top:4px">${sn ? `Oxirgi surat: ${num(sn.version)}-versiya, olingan ${esc(dmy(sn.takenAt))}${sn.early ? ' · <b style="color:#B42318">kun tugamasdan olingan</b>' : ''}${sn.hashOk === false ? ' · <b style="color:#B42318">buzilgan</b>' : ''}${sn.locked ? ' · davr yopilgan' : ' · davr yopilmagan'}` : '<b style="color:#B54708">Surat hali yo‘q — tuzib bo‘lmaydi.</b>'}${o && o.builtAt && live ? ` · tuzilgan ${esc(dmy(o.builtAt))}, ${esc(o.builtByName || '')}` : ''}</div></div>
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px">
      ${can.edit && sn && (!live || draft) ? `<button type="button" class="btn ${draft ? 'ghost2' : 'gold'}" id="gl-obuild">${draft ? '↻ Qayta tuzish' : 'Suratdan tuzish'}</button>` : ''}
      ${ed ? '<button type="button" class="btn gold" id="gl-osave">Saqlash</button>' : ''}
      ${draft && can.approve ? `<button type="button" class="btn gold" id="gl-oappr"${c.ready && !F.dirty ? '' : ' disabled'} title="Hamma ish tugagach ochiladi">✓ Tasdiqlash</button>` : ''}
      ${live && can.approve ? '<button type="button" class="btn ghost2" id="gl-ovoid">Bekor qilish</button>' : ''}</div>
    <div id="gl-odirty" class="small" style="margin-top:6px;color:#B54708${ed && F.dirty ? '' : ';display:none'}">Saqlanmagan o‘zgarish bor — avval «Saqlash»ni bosing.</div>
    ${draft && (c.reasons || []).length ? `<div class="small" style="margin-top:8px"><b>Tasdiqlashgacha qolgan ishlar</b><ul style="margin:4px 0 0 18px">${c.reasons.map(k => `<li>${esc(openWhy(k, S.asOf))}</li>`).join('')}</ul></div>` : ''}
    ${probs.length ? `<div class="small" style="margin-top:8px"><b>Dastur topgan holatlar</b><ul style="margin:4px 0 0 18px">${probs.slice(0, 100).map(p => `<li>${ic[p.level] || 'ℹ️'} ${esc(p.message)}${num(p.amount) ? ` — ${esc(som(p.amount))} so‘m` : ''}</li>`).join('')}</ul>${probs.length > 100 ? `<div class="muted">… yana ${probs.length - 100} ta (Excelda to‘liq)</div>` : ''}</div>` : ''}
    ${live ? `<h4 style="margin:12px 0 6px">Hisobvaraqlar bo‘yicha qoldiq</h4>
    ${accs.length ? `<div class="tablewrap"><table id="gl-oacc"><thead><tr><th>Hisob</th><th style="text-align:right">Dastur hisobi</th><th style="text-align:right">Buxgalter qo‘shgan</th><th style="text-align:right">Jami</th><th>Buxgalter dasturidagi qoldiq</th><th style="text-align:right">Farq</th></tr></thead><tbody>
      ${accs.map((a, i) => `<tr><td data-label="Hisob"><b>${esc(a.account)}</b> ${esc(a.name || '')}${num(a.lines) ? ` <button type="button" class="btn sm ghost2" data-ol-show="${esc(a.account)}">${num(a.lines)} qator</button>` : ''}</td>
        <td data-label="Dastur hisobi" style="text-align:right;white-space:nowrap">${esc(dk(num(a.system) + num(a.adjust)))}${num(a.adjust) ? `<div class="small muted">shundan yanvar tuzatishi ${esc(dk(a.adjust))}</div>` : ''}</td>
        <td data-label="Buxgalter qo‘shgan" style="text-align:right;white-space:nowrap">${esc(num(a.accountant) ? dk(a.accountant) : '')}</td><td data-label="Jami" style="text-align:right;white-space:nowrap"><b>${esc(dk(a.total))}</b></td>
        <td data-label="Buxgalter dasturidagi qoldiq">${ctlCell(a, i)}</td><td data-label="Farq" style="text-align:right;white-space:nowrap;${a.ok ? '' : 'color:#B42318'}">${a.diff == null ? (a.required ? 'kiritilmagan' : '') : num(a.diff) ? esc(dk(a.diff)) : '✓ mos'}</td></tr>`).join('')}
      <tr><td><b>Jami</b></td><td colspan="5"><b>Debet ${esc(som(c.debit))} · Kredit ${esc(som(c.credit))}</b> ${num(c.debit) === num(c.credit) ? chip('✓ teng', '#027A48', '#ECFDF3') : chip(`farq ${som(Math.abs(num(c.credit) - num(c.debit)))}`, '#B42318', '#FDECEC')}</td></tr></tbody></table></div>`
      : '<div class="empty">Hali qator yo‘q.</div>'}` : ''}
    ${ed ? `<h4 style="margin:12px 0 6px">Buxgalter qatorlari</h4><div class="small muted">Dastur bilmaydigan qoldiqlar: asosiy vositalar, materiallar, soliqlar, ustav, taqsimlanmagan foyda va boshqalar. Dastur hisoblagan hisobvaraqqa qo‘shilsa — izoh majburiy.</div>
      ${F.full ? `<div class="tablewrap" style="margin-top:6px"><table id="gl-oln"><thead><tr><th>Hisob</th><th>Tomon</th><th>Summa</th><th>Statiya</th><th>Tahlil</th><th>Izoh</th><th></th></tr></thead><tbody>
        ${F.lines.map((l, i) => { const f = (k, ph, w) => inp(`data-ol="${i}" data-f="${k}" aria-label="${i + 1}-qator"`, l[k], ph, w);
          return `<tr><td data-label="Hisob">${f('account', '0130', 70)}</td><td data-label="Tomon">${sel(`data-ol="${i}" data-f="side"`, l.side)}</td><td data-label="Summa">${f('amount', '1 000 000', 120)}</td><td data-label="Statiya">${f('articleId', 'ixtiyoriy', 80)}</td>
            <td data-label="Tahlil">${f('an', 'S=…, E=…', 110)}</td><td data-label="Izoh">${f('note', '', 140)}</td><td><button type="button" class="btn sm ghost2" data-odel="${i}" title="Qatorni o‘chirish">×</button></td></tr>`; }).join('')}</tbody></table></div>
        <div style="margin-top:6px"><button type="button" class="btn ghost2" id="gl-oadd">+ Qator</button></div>` : '<div class="small" style="color:#B54708;margin-top:6px">Qatorlar juda ko‘p — ekranda hammasi ko‘rinmaydi, shuning uchun bu yerda faqat buxgalter raqamlari kiritiladi.</div>'}
      ${lbl('Umumiy izoh (ixtiyoriy)', `<input id="gl-onote" value="${esc(F.note)}" maxlength="500" style="${FLD}">`)}` : live && o.note ? `<div class="small" style="margin-top:8px">Izoh: ${esc(o.note)}</div>` : ''}`;
  const dirty = () => { F.dirty = true; const d = $('#gl-odirty'), a = $('#gl-oappr'); if (d) d.style.display = ''; if (a) a.disabled = true; };
  B.oninput = B.onchange = ev => { const t = ev.target, d = (t && t.dataset) || {}; if (!F) return;
    if (d.oc != null) { F.ctl[+d.oc][d.f] = t.value; dirty(); } else if (d.ol != null) { F.lines[+d.ol][d.f] = t.value; dirty(); } else if (t && t.id === 'gl-onote') { F.note = t.value; dirty(); } };
  B.onclick = ev => { const s = ev.target.closest('[data-ol-show]'), x = ev.target.closest('[data-odel]');
    if (x && F) { F.lines.splice(+x.dataset.odel, 1); F.dirty = true; drawOpening(); }
    if (s) { const a = s.dataset.olShow, L = (o.lines || []).filter(l => l.account === a), or = { system: 'dastur', adjust: 'yanvar tuzatishi', accountant: 'buxgalter' };
      $('#gl-doc').innerHTML = `<div class="card" style="padding:12px 14px"><b>${esc(a)} — qatorlar</b>${L.length > 300 ? ` <span class="small muted">(birinchi 300 tasi)</span>` : ''}<div class="tablewrap" style="margin-top:6px"><table><thead><tr><th>Manba</th><th>Tahlil</th><th>Izoh</th><th style="text-align:right">Dt</th><th style="text-align:right">Kt</th></tr></thead><tbody>
        ${L.slice(0, 300).map(l => `<tr><td data-label="Manba">${esc(or[l.origin] || l.origin)}</td><td data-label="Tahlil">${esc(anText(l.analytics))}</td><td data-label="Izoh" class="small">${esc(l.note || '')}</td>${td(l.debit)}${td(l.credit)}</tr>`).join('')}</tbody></table></div></div>`; } };
  const act = (id, fn) => { const b = $(id); if (b) b.onclick = async () => { b.disabled = true; try { if (await fn() !== false) { OF = null; await load(); } } catch (e) { C.toast(errText(e), true); } finally { b.disabled = false; } }; };
  if ($('#gl-oadd')) $('#gl-oadd').onclick = () => { F.lines.push({ side: 'D', account: '', amount: '', articleId: '', an: '', note: '' }); F.dirty = true; drawOpening(); };
  act('#gl-obuild', async () => { if (F && F.dirty) { C.toast('Avval o‘zgarishlarni saqlang — keyin qayta tuzing', true); return false; }
    await C.rpc('fin_gl_opening_build', { p: {} }); C.toast('Suratdan tuzildi'); });
  act('#gl-osave', async () => { const x = openPayload(F, S); if (x.err) { C.toast(x.err, true); return false; } await C.rpc('fin_gl_opening_set', { p: x.p }); C.toast('Saqlandi'); });
  act('#gl-oappr', async () => { const w = probs.filter(p => p.level === 'warn').length;
    if (F.dirty || !window.confirm(`${dmy(S.asOf)} holatiga boshlang‘ich qoldiq tasdiqlansinmi?\n\nHisobvaraqlar: ${accs.length} ta\nDebet: ${som(c.debit)}\nKredit: ${som(c.credit)}${w ? `\nOgohlantirishlar: ${w} ta — ko‘rib chiqilgan bo‘lsin` : ''}\n\nTasdiqlangach qoldiqlar bosh kitobga yoziladi va o‘zgarmaydi (xato chiqsa — bekor qilib, qayta tuziladi).`)) return false;
    await C.rpc('fin_gl_opening_approve', { p: { id: o.id, rev: o.rev } }); C.toast('Boshlang‘ich qoldiq tasdiqlandi'); });
  act('#gl-ovoid', async () => { const t = window.prompt(o.status === 'approved' ? 'Tasdiqlangan boshlang‘ich qoldiq bekor qilinadi, bosh kitobdagi yozuvlari storno bo‘ladi. Sababi (kamida 5 belgi):' : 'Tuzilayotgan boshlang‘ich qoldiq bekor qilinadi (buxgalter kiritgan qatorlar ham). Sababi (kamida 5 belgi):');
    if (t == null) return false; const reason = t.trim(); if (reason.length < 5) { C.toast('Sabab kamida 5 belgi bo‘lsin', true); return false; }
    await C.rpc('fin_gl_opening_void', { p: { id: o.id, reason } }); C.toast('Bekor qilindi'); });
}
function drawCf() {
  const S = R, B = $('#gl-body'), sm = cfSummary(S), tn = TONE[sm.tone];
  if (S.notStarted) { B.innerHTML = `<div class="empty">${esc(sm.text)}</div>`; return; }
  const p = cfProblems(S);
  const v = (x, b) => `<td style="text-align:right;white-space:nowrap">${x == null ? '—' : b ? `<b>${esc(som(x))}</b>` : esc(som(x))}</td>`;
  const f4 = (S.form4 || []).map(x => x.kind === 'head'
    ? `<tr><td colspan="4" style="background:#F2F4F7"><b>${esc(x.name)}</b></td></tr>`
    : `<tr><td data-label="Satr">${esc(x.code)}</td><td data-label="Ko‘rsatkich">${x.kind === 'total' ? `<b>${esc(x.name)}</b>` : esc(x.name)}</td>${v(x.prev, x.kind === 'total')}${v(x.value, x.kind === 'total')}</tr>`).join('');
  const ba = (S.byArticle || []).map(x => `<tr><td data-label="Satr">${esc(x.code)}</td><td data-label="Statiya"><b>${esc(x.articleId || '')}</b> ${esc(x.name || '')}</td>
      <td data-label="CF" class="small muted">${esc(x.cfLine || '')}</td>${td(x.amount)}<td data-label="Qatorlar" style="text-align:right">${esc(x.count)}</td></tr>`).join('');
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">Davr: ${esc(dmy(S.from))} — ${esc(dmy(S.to))} (yil boshidan yig‘ma) · pul hisoblari 5010–5710 (1-shakl 320-satri)</div>
      <div class="small muted">${esc(cfNote)} Ikki variantli statiyalar qarshi hisob bo‘yicha ajratiladi (0820/0830, 4720, 6610, 9540/9620); ichki o‘tkazmalar oqimga kirmaydi.</div></div>
    ${p.length ? `<div class="small" style="margin-top:8px;color:#B42318"><b>Tuzatish kerak</b><ul style="margin:4px 0 0 18px">${p.map(x => `<li>${esc(x)}</li>`).join('')}</ul></div>` : ''}
    <h4 style="margin:12px 0 6px">4-shakl. Pul oqimlari to‘g‘risida hisobot</h4>
    <div class="tablewrap" style="max-height:440px;overflow:auto"><table><thead><tr><th>Satr</th><th>Ko‘rsatkich</th><th style="text-align:right">O‘tgan yil shu davri</th><th style="text-align:right">Hisobot davri</th></tr></thead><tbody>${f4}</tbody></table></div>
    ${ba ? `<h4 style="margin:12px 0 6px">Statiyalar bo‘yicha</h4><div class="tablewrap" style="max-height:360px;overflow:auto"><table><thead><tr><th>Satr</th><th>Statiya</th><th>CF</th><th style="text-align:right">Summa</th><th style="text-align:right">Qatorlar</th></tr></thead><tbody>${ba}</tbody></table></div>` : ''}`;
}
let TF = null;
function drawTarget() {
  const S = R, B = $('#gl-body'), sm = targetSummary(S), tn = TONE[sm.tone], k = S.check || {};
  const can = S.canPost && S.openDay;
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      <div style="margin-top:4px">${esc(dmy(k.to))} holati: hisoblangan ${esc(som(k.accrued))} · ishlatilgan ${esc(som(k.used))} (bosh kitob ${esc(som(k.usedGl))}) · qoldiq <b>${esc(som(k.balance))}</b> · bugungi qoldiq ${esc(som(S.balanceNow))}</div>
      <div class="small muted">SK 483-modda imtiyozi: Dt 6410 Kt 8840 — «Qo‘lda yozuv» (PR-63b shabloni); maqsadga ishlatilgani — shu yerda (Dt 8840 Kt 8530). Reyestr 8840 bilan mos bo‘lmasa MC-12 tasdiqlanmaydi va oy qulflanmaydi.</div></div>
    ${(k.foreignList || []).length ? `<div class="small" style="margin-top:8px;color:#B42318"><b>Reyestrdan tashqari 8840 debeti</b> — qo‘lda storno qiling yoki manbani tuzating:<ul style="margin:4px 0 0 18px">${k.foreignList.map(f => `<li>№ ${esc(f.no)}/${esc(f.year)} · ${esc(dmy(f.day))} · ${esc(som(f.amount))} — ${esc(f.basis || '')}</li>`).join('')}</ul></div>` : ''}
    ${can ? '<div style="margin-top:8px"><button type="button" class="btn gold" id="gl-tnew">➕ Ishlatilganini yozish</button></div>' : ''}
    <div id="gl-tf"></div>
    ${(S.rows || []).length ? `<div class="tablewrap" style="max-height:400px;overflow:auto;margin-top:8px"><table id="gl-tlist"><thead><tr><th>Sana</th><th>№</th><th>Maqsad</th><th style="text-align:right">Summa</th><th>Holat</th><th></th></tr></thead><tbody>
      ${S.rows.map((x, i) => `<tr${x.status === 'void' ? ' style="opacity:.6"' : ''}><td data-label="Sana" style="white-space:nowrap">${esc(dmy(x.day))}</td><td data-label="№">${x.no != null ? esc(x.no + '/' + x.year) : ''}</td>
        <td data-label="Maqsad">${esc(x.purpose || '')}<div class="small muted">${x.docRef ? 'Asos: ' + esc(x.docRef) + ' · ' : ''}${esc(x.byName || '')}</div></td>${td(x.amount)}
        <td data-label="Holat">${x.status === 'void' ? chip('bekor', '#344054', '#F2F4F7', x.voidReason || '') + `<div class="small muted">${esc(dmy(x.voidDay))}${x.voidNo != null ? ` · № ${esc(x.voidNo)}` : ''}</div>` : chip('yozilgan', '#027A48', '#ECFDF3')}</td>
        <td>${x.canVoid ? `<button type="button" class="btn ghost2" data-tv="${i}">Bekor qilish</button>` : ''}</td></tr>`).join('')}</tbody></table></div>`
      : '<div class="empty" style="margin-top:8px">Bu oyda reyestr yozuvi yo‘q.</div>'}
    ${(S.accruals || []).length ? `<h4 style="margin:12px 0 6px">Oydagi 8840 krediti (hisoblash)</h4><div class="small">${S.accruals.map(a => esc(`№ ${a.no}/${a.year} · ${dmy(a.day)} · ${som(a.amount)} — ${a.basis || ''}`)).join('<br>')}</div>` : ''}`;
  if ($('#gl-tnew')) $('#gl-tnew').onclick = () => { TF = { day: String(S.today || '').slice(0, 10), amount: '', purpose: '', docRef: '', reqId: newReqId() }; tgForm(S); };
  const tb = $('#gl-tlist'); if (tb) tb.onclick = async ev => { const b = ev.target.closest('[data-tv]'); if (!b) return;
    const x = S.rows[+b.dataset.tv];
    const reason = (window.prompt(`«${x.purpose}» (${som(x.amount)}) yozuvini bekor qilish sababi (kamida 5 belgi)`) || '').trim(); if (!reason) return;
    if (reason.length < 5) { C.toast('Sabab kamida 5 belgi bo‘lsin', true); return; }
    try { const v = await C.rpc('fin_gl_target_void', { p: { id: x.id, reason } });
      C.toast(`Bekor qilindi: ${v.kind === 'reverse' ? 'teskari yozuv (bugungi sana)' : 'storno'}`); load(); }
    catch (e) { C.toast(errText(e), true); } };
}
function tgForm(S) {
  const F = $('#gl-tf'); if (!F || !TF) return;
  F.innerHTML = `<div class="card" style="padding:12px 14px;margin-top:8px"><b>Maqsadga ishlatilgan imtiyoz (Dt 8840 Kt 8530)</b>
    <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:0 10px">
      ${lbl('Sana', `<input type="date" id="tf-day" value="${esc(TF.day)}" min="${esc(S.glStart || '')}" max="${esc(S.today || '')}" style="${FLD}">`)}
      ${lbl(`Summa (qoldiq ${esc(som(S.balanceNow))})`, `<input id="tf-amt" inputmode="decimal" value="${esc(TF.amount)}" style="${FLD}">`)}
      ${lbl('Asos hujjat (ixtiyoriy)', `<input id="tf-doc" value="${esc(TF.docRef)}" maxlength="120" placeholder="shartnoma, dalolatnoma №" style="${FLD}">`)}</div>
    ${lbl('Maqsad: nimaga ishlatildi', `<textarea id="tf-pur" rows="2" maxlength="400" style="${FLD}">${esc(TF.purpose)}</textarea>`)}
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px"><button type="button" class="btn ghost" id="tf-cancel">Bekor</button><button type="button" class="btn gold" id="tf-save">Yozish</button></div></div>`;
  $('#tf-cancel').onclick = () => { TF = null; F.innerHTML = ''; };
  $('#tf-save').onclick = async () => {
    const v = id => ($('#' + id) || {}).value || '';
    Object.assign(TF, { day: v('tf-day'), amount: v('tf-amt'), docRef: v('tf-doc'), purpose: v('tf-pur') });
    const r = targetPayload(TF, S.balanceNow);
    if (r.err) { C.toast(r.err, true); return; }
    try { const x = await C.rpc('fin_gl_target_post', { p: r.p }); C.toast(`${x.duplicate ? 'Avval yozilgan' : 'Yozildi'}: ${som(x.amount)}`); TF = null; load(); }
    catch (e) { C.toast(errText(e), true); }
  };
}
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

// ---------------------------------------------------------------- «Qo‘lda yozuv» varag'i (F4.8)
let MF = null, RF = null;
const accList = S => `<datalist id="gl-accl">${(S.accounts || []).filter(a => a.allowed).map(a => `<option value="${esc(a.code)}">${esc(a.code + ' ' + a.name)}</option>`).join('')}</datalist>`;
const artSel = (S, v, attr) => `<select ${attr} style="${FLD}">${opt('', '— statiyasiz —', v)}${(S.articles || []).map(a => opt(a.id, `${a.id} ${a.name}`, v)).join('')}</select>`;
function drawManual() {
  const S = R, B = $('#gl-body'), sm = manualSummary(S), tn = TONE[sm.tone], mc = mcCounts(S);
  const open = S.canPost;
  B.innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${chip(sm.text, tn[0], tn[1])}
      ${Object.keys(mc).length ? `<div style="margin-top:4px">Oy yopish uchun: ${Object.keys(mc).sort().map(k => `${esc(k)} — ${num(mc[k])} yozuv`).join(' · ')}</div>` : ''}
      <div class="small muted">Sabab majburiy. Pul hisobvaraqlari (kassa, bank, yo‘ldagi pul) — faqat hujjat orqali. Storno — faqat qo‘lda yozuvga; avtomatik yozuv hujjatni tuzatish bilan o‘zgaradi.</div>${maskNote()}</div>
    ${open ? `<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px"><button type="button" class="btn gold" id="gl-mnew">➕ Yangi yozuv</button><button type="button" class="btn ghost2" id="gl-mrc">↔ Qayta tasnif</button></div>` : ''}
    <div id="gl-manf"></div>
    ${(S.entries || []).length ? `<div class="tablewrap" style="max-height:440px;overflow:auto;margin-top:8px"><table id="gl-mlist"><thead><tr><th>Sana</th><th>№</th><th>Turi</th><th>Asos / qatorlar</th><th style="text-align:right">Summa</th><th></th></tr></thead><tbody>
      ${S.entries.map((e, i) => { const t = (S.templates || []).find(x => x.code === e.template);
        return `<tr><td data-label="Sana" style="white-space:nowrap">${esc(dmy(e.day))}</td><td data-label="№">${esc(e.no)}</td>
          <td data-label="Turi">${e.type === 'reclass' ? 'qayta tasnif' : t ? esc(t.pr) : 'erkin'}</td>
          <td data-label="Asos">${esc(e.basis || '')}<div class="small muted">${esc(e.createdByName || '')}${e.reversedBy ? ` · ${e.reversedBy.kind === 'reverse' ? 'teskari yozuv' : 'storno'} № ${esc(e.reversedBy.no)} (${esc(dmy(e.reversedBy.day))})` : ''}</div>
            <div class="small">${(e.lines || []).map(l => esc(`${l.account}${l.articleId ? ':' + l.articleId : ''} ${num(l.debit) ? 'Dt ' + som(l.debit) : 'Kt ' + som(l.credit)}${l.analytics && Object.keys(l.analytics).length ? ' [' + anText(l.analytics, S.names) + ']' : ''}`)).join(' · ')}</div></td>
          ${td(e.amount)}<td>${open && !e.reversedBy ? `<button type="button" class="btn ghost2" data-rev="${i}">Storno</button>` : ''}</td></tr>`; }).join('')}</tbody></table></div>`
      : '<div class="empty" style="margin-top:8px">Bu oyda qo‘lda yozuv yo‘q.</div>'}`;
  if ($('#gl-mnew')) $('#gl-mnew').onclick = () => { MF = { template: '', day: String(S.today || '').slice(0, 10), reason: '', reqId: newReqId(),
    lines: [{ side: 'D', account: '', amount: '', articleId: '', an: '', note: '' }, { side: 'K', account: '', amount: '', articleId: '', an: '', note: '' }] }; RF = null; manForm(S); };
  if ($('#gl-mrc')) $('#gl-mrc').onclick = () => { RF = { day: String(S.today || '').slice(0, 10), reason: '', reqId: newReqId(), from: { account: '', articleId: '', an: '', without: '' },
    to: [{ account: '', articleId: '', an: '', amount: '', note: '' }] }; MF = null; rcForm(S); };
  const tb = $('#gl-mlist'); if (tb) tb.onclick = async ev => { const b = ev.target.closest('[data-rev]'); if (!b) return;
    const e = S.entries[+b.dataset.rev];
    const reason = (window.prompt(`Yozuv № ${e.no} ni storno qilish sababi (kamida 10 belgi)`) || '').trim(); if (!reason) return;
    if (reason.length < 10) { C.toast('Sabab kamida 10 belgi bo‘lsin', true); return; }
    try { const x = await C.rpc('fin_gl_manual_reverse', { p: { id: e.id, reason } });
      C.toast(`${x.kind === 'reverse' ? 'Teskari yozuv (bugungi sana)' : 'Storno'} № ${x.no} yozildi`); load(); }
    catch (err) { C.toast(errText(err), true); } };
}
function manRead() {
  const F = $('#gl-manf'); if (!F || !MF) return;
  MF.template = ($('#mf-tpl') || {}).value || ''; MF.day = ($('#mf-day') || {}).value || ''; MF.reason = ($('#mf-rsn') || {}).value || '';
  MF.lines = MF.lines.map((l, i) => { const g = k => { const el = F.querySelector(`[data-l="${i}"][data-k="${k}"]`); return el ? el.value : l[k]; };
    return { ...l, side: g('side'), account: g('account').trim(), amount: g('amount'), articleId: g('articleId'), an: g('an'), note: g('note') }; });
}
function manForm(S) {
  const F = $('#gl-manf'), bt = new Set((S.accounts || []).filter(a => a.kind === 'BT').map(a => a.code));
  const tpl = (S.templates || []).find(t => t.code === MF.template);
  const chk = manualPayload(MF, bt);
  F.innerHTML = `<div class="card" style="padding:12px 14px;margin-top:8px"><b>Yangi qo‘lda yozuv</b>${accList(S)}
    <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:0 10px">
      ${lbl('Shablon (ixtiyoriy)', `<select id="mf-tpl" style="${FLD}">${opt('', '— shablonsiz —', MF.template)}${(S.templates || []).map(t => opt(t.code, `${t.pr}${t.mc ? ' (' + t.mc + ')' : ''} — ${t.name}`, MF.template)).join('')}</select>`)}
      ${lbl('Sana', `<input type="date" id="mf-day" value="${esc(MF.day)}" min="${esc(S.glStart || '')}" max="${esc(S.today || '')}" style="${FLD}">`)}</div>
    ${tpl ? `<div class="small muted" style="margin-top:4px">${esc(tpl.pr)}: ${tpl.lines.map(l => `${l.side === 'D' ? 'Dt' : 'Kt'} ${l.accounts.join(' / ')}`).join(' — ')}</div>` : ''}
    ${lbl('Sabab (majburiy): nima uchun, qaysi hujjat asosida', `<textarea id="mf-rsn" rows="2" maxlength="400" style="${FLD}">${esc(MF.reason)}</textarea>`)}
    <div class="tablewrap" style="margin-top:8px"><table><thead><tr><th>Dt/Kt</th><th>Hisobvaraq</th><th>Summa</th><th>Statiya</th><th>Tahlil (S=…, E=…, C=…)</th><th>Izoh</th><th></th></tr></thead><tbody id="mf-lines">
      ${MF.lines.map((l, i) => `<tr><td><select data-l="${i}" data-k="side" style="${FLD}">${opt('D', 'Dt', l.side)}${opt('K', 'Kt', l.side)}</select></td>
        <td><input data-l="${i}" data-k="account" list="gl-accl" value="${esc(l.account)}" maxlength="8" style="${FLD};min-width:90px"></td>
        <td><input data-l="${i}" data-k="amount" inputmode="decimal" value="${esc(l.amount)}" style="${FLD};min-width:110px"></td>
        <td>${artSel(S, l.articleId, `data-l="${i}" data-k="articleId"`)}</td>
        <td><input data-l="${i}" data-k="an" value="${esc(l.an)}" style="${FLD};min-width:150px"></td>
        <td><input data-l="${i}" data-k="note" value="${esc(l.note)}" maxlength="300" style="${FLD}"></td>
        <td><button type="button" class="btn ghost2" data-del="${i}">✕</button></td></tr>`).join('')}</tbody></table></div>
    <div class="small" style="margin-top:6px">${chk.err ? esc(chk.err) : `Balans: Dt = Kt = ${esc(som(chk.total))}`}</div>
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px"><button type="button" class="btn ghost2" id="mf-add">+ Qator</button>
      <button type="button" class="btn ghost" id="mf-cancel">Bekor</button><button type="button" class="btn gold" id="mf-save">Yozish</button></div></div>`;
  $('#mf-tpl').onchange = () => { manRead(); const t = (S.templates || []).find(x => x.code === MF.template); if (t) MF.lines = tplLines(t); manForm(S); };
  $('#mf-lines').onchange = () => { manRead(); manForm(S); };
  $('#mf-lines').onclick = ev => { const b = ev.target.closest('[data-del]'); if (!b) return; manRead(); MF.lines.splice(+b.dataset.del, 1); manForm(S); };
  $('#mf-add').onclick = () => { manRead(); MF.lines.push({ side: 'D', account: '', amount: '', articleId: '', an: '', note: '' }); manForm(S); };
  $('#mf-cancel').onclick = () => { MF = null; F.innerHTML = ''; };
  $('#mf-save').onclick = async () => {
    manRead(); const r = manualPayload(MF, bt);
    if (r.err) { C.toast(r.err, true); manForm(S); return; }
    try { const x = await C.rpc('fin_gl_manual_post', { p: r.p }); C.toast(`${x.duplicate ? 'Avval yozilgan' : 'Yozildi'}: № ${x.no}/${x.year}`); MF = null; load(); }
    catch (e) { C.toast(errText(e), true); }
  };
}
function rcRead() {
  const F = $('#gl-manf'); if (!F || !RF) return;
  const v = id => ($('#' + id) || {}).value || '';
  RF.day = v('rf-day'); RF.reason = v('rf-rsn');
  RF.from = { account: v('rf-acc').trim(), articleId: v('rf-art'), an: v('rf-an'), without: v('rf-wo') };
  RF.to = RF.to.map((l, i) => { const g = k => { const el = F.querySelector(`[data-t="${i}"][data-k="${k}"]`); return el ? el.value : l[k]; };
    return { account: g('account').trim(), articleId: g('articleId'), an: g('an'), amount: g('amount'), note: g('note') }; });
}
function rcForm(S) {
  const F = $('#gl-manf'), chk = reclassPayload(RF);
  F.innerHTML = `<div class="card" style="padding:12px 14px;margin-top:8px"><b>Qayta tasnif</b>${accList(S)}
    <div class="small muted">Qoldiqning bir qismini boshqa statiya, tahlil yoki hisobvaraqqa o‘tkazish: masalan, karta orqali bitta bank qatori bilan berilgan avansni (4210, «kalitsiz» E) xodimlarga bo‘lish,
      xarajatni boshqa statiyaga, avansni boshqa o‘quvchiga. Summa tanlangan sanadagi qoldiqdan oshmaydi.</div>
    <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:0 10px">
      ${lbl('Sana', `<input type="date" id="rf-day" value="${esc(RF.day)}" min="${esc(S.glStart || '')}" max="${esc(S.today || '')}" style="${FLD}">`)}
      ${lbl('Qayerdan: hisobvaraq', `<input id="rf-acc" list="gl-accl" value="${esc(RF.from.account)}" maxlength="8" style="${FLD}">`)}
      ${lbl('statiya (ixtiyoriy)', artSel(S, RF.from.articleId, 'id="rf-art"'))}
      ${lbl('tahlil (ixtiyoriy)', `<input id="rf-an" value="${esc(RF.from.an)}" placeholder="S=st1" style="${FLD}">`)}
      ${lbl('kalitsiz (masalan E)', `<input id="rf-wo" value="${esc(RF.from.without)}" style="${FLD}">`)}</div>
    ${lbl('Sabab (majburiy)', `<textarea id="rf-rsn" rows="2" maxlength="400" style="${FLD}">${esc(RF.reason)}</textarea>`)}
    <div class="tablewrap" style="margin-top:8px"><table><thead><tr><th>Qayerga: hisobvaraq (bo‘sh — o‘sha)</th><th>Statiya</th><th>Tahlil</th><th>Summa</th><th>Izoh</th><th></th></tr></thead><tbody id="rf-to">
      ${RF.to.map((l, i) => `<tr><td><input data-t="${i}" data-k="account" list="gl-accl" value="${esc(l.account)}" maxlength="8" style="${FLD};min-width:90px"></td>
        <td>${artSel(S, l.articleId, `data-t="${i}" data-k="articleId"`)}</td>
        <td><input data-t="${i}" data-k="an" value="${esc(l.an)}" placeholder="E=teachers:…" style="${FLD};min-width:150px"></td>
        <td><input data-t="${i}" data-k="amount" inputmode="decimal" value="${esc(l.amount)}" style="${FLD};min-width:110px"></td>
        <td><input data-t="${i}" data-k="note" value="${esc(l.note)}" maxlength="300" style="${FLD}"></td>
        <td><button type="button" class="btn ghost2" data-del="${i}">✕</button></td></tr>`).join('')}</tbody></table></div>
    <div class="small" style="margin-top:6px">${chk.err ? esc(chk.err) : `O‘tkaziladi: ${esc(som(chk.total))}`}</div>
    <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px"><button type="button" class="btn ghost2" id="rf-add">+ Qator</button>
      <button type="button" class="btn ghost" id="rf-cancel">Bekor</button><button type="button" class="btn gold" id="rf-save">Yozish</button></div></div>`;
  $('#rf-to').onchange = () => { rcRead(); rcForm(S); };
  $('#rf-to').onclick = ev => { const b = ev.target.closest('[data-del]'); if (!b) return; rcRead(); RF.to.splice(+b.dataset.del, 1); rcForm(S); };
  $('#rf-add').onclick = () => { rcRead(); RF.to.push({ account: '', articleId: '', an: '', amount: '', note: '' }); rcForm(S); };
  $('#rf-cancel').onclick = () => { RF = null; F.innerHTML = ''; };
  $('#rf-save').onclick = async () => {
    rcRead(); const r = reclassPayload(RF);
    if (r.err) { C.toast(r.err, true); rcForm(S); return; }
    try { const x = await C.rpc('fin_gl_reclass', { p: r.p });
      C.toast(x.duplicate ? `Avval yozilgan: № ${x.no}/${x.year}` : `Yozildi: № ${x.no}/${x.year}; tilimda qoldi ${som(x.left)}`); RF = null; load(); }
    catch (e) { C.toast(errText(e), true); }
  };
}
