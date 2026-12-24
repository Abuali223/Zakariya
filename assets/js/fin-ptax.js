// =====================================================================
// fin-ptax.js — maosh soliqlari va INPS reyestri (moliya ish rejasi 6-bosqich, F6.3; FD-38, PR-25…27, PR-33, CL-21).
//   admin.html («Buxgalteriya» → «🧮 Maosh soliqlari») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-paytax.sql — fin_ptax_state({month}) (xodim bo'yicha JShDS / INPS / ijtimoiy soliq, bosh kitob va topshirilgan
//   hisobot bilan solishtiruv, 15-sana muddati, to'lov), fin_ptax_report_save (topshirilgan hisobot jami; o'chirish — Direktor).
//   Stavkalar — «Bosh kitob» → «Maosh» varag'ida (Direktor). Ismlar faqat Direktorga (FD-28), boshqalarga — xodim kaliti.
//   INPS reyestri — CSV (xodim, INPS, hisoblangan). JShShIR tizimda saqlanmaydi: soliq kabinetida to'ldiriladi. Tashqi tizimga hech narsa yuborilmaydi.
//   Kirish:  openPtax(ctx, o) — o: { today }
//            Sof funksiyalar (fin-ptax.test.mjs): ptaxSummary, ptaxProblem, ptaxCompare, ptaxPayLine, ptaxCsv, ptaxReportCheck, PTAX_PROB.
// =====================================================================

let C = null, O = {}, S = null, MONTH = '';

export const PTAX_PROB = {
  no_rates: 'Soliq stavkalari kiritilmagan — «Bosh kitob» → «Maosh» varag‘ida Direktor kiritadi',
  no_run: 'Bu oy uchun maosh vedomosti yo‘q',
  run_draft: 'Vedomost hali tasdiqlanmagan',
  gl_missing: 'Bosh kitobda soliq yozuvi yo‘q — sverkani ishga tushiring',
  gl_diff: 'Bosh kitobdagi soliq yozuvi hisobdan farq qiladi — sverkani ishga tushiring',
  report_missing: 'Muddat o‘tdi, topshirilgan hisobot kiritilmagan',
  report_diff: 'Topshirilgan hisobot tizim hisobidan farq qiladi',
  report_late: 'Hisobot muddatdan keyin topshirilgan',
  paid_short: 'Muddatgacha bankdan to‘liq o‘tkazilmagan',
  // audit 2026-12-15 (A2-F2): vedomostda ish haqidan ushlab qolingan JShDS hisobdan farq qiladi (soliq sozlamasi vedomostdan keyin o‘zgargan)
  pit_withheld: 'Vedomostda ish haqidan ushlab qolingan JShDS hisobdan farq qiladi — soliq sozlamasi vedomost yuborilgandan keyin o‘zgargan: Direktor oyni qayta ochsin, kassir vedomostni qayta tayyorlasin',
};
const ERR = {
  'fin:ptax_rights': 'Bu amal uchun huquq yo‘q',
  'fin:ptax_month': 'Oy noto‘g‘ri, kelajakda yoki hali tugamagan',
  'fin:ptax_amount': 'Summa noto‘g‘ri (INPS JShDS dan katta bo‘lmaydi)',
  'fin:ptax_date': 'Topshirilgan sana oy tugagandan keyin va bugundan kech bo‘lmasin',
  'fin:bad_input': 'Ma’lumot noto‘g‘ri',
};
const FLD = 'padding:8px 10px;border:1px solid var(--border);border-radius:10px;font:inherit;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const som = v => String(Math.round(num(v))).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + ' so‘m';
const errText = e => ERR[String((e && e.hint) || '')] || String((e && (e.message || e.code)) || e || 'xato');

// ---------------------------------------------------------------- sof funksiyalar
export function ptaxProblem(p) { return PTAX_PROB[p && p.code] || String((p && p.code) || ''); }
export function ptaxSummary(s) {
  const pr = (s && s.problems) || [];
  if (!pr.length) return { tone: 'ok', text: s && s.report ? 'Hisob, bosh kitob va topshirilgan hisobot mos' : 'Hisob mos; hisobot muddati ' + dmy(s && s.due) };
  const err = pr.filter(p => p.level === 'error').length;
  return { tone: err ? 'bad' : 'warn', text: `${pr.length} ta muammo` + (err ? ` (${err} ta xato)` : '') };
}
// Uch ustunli solishtiruv: hisob / bosh kitob / hisobot
export function ptaxCompare(s) {
  const t = (s && s.totals) || {}, g = s && s.gl, r = s && s.report;
  return ['pit', 'inps', 'social'].map(k => ({ key: k, name: { pit: 'JShDS', inps: 'INPS (JShDS ichida)', social: 'Ijtimoiy soliq' }[k],
    calc: num(t[k]), gl: g ? num(g[k]) : null, rep: r ? num(r[k]) : null,
    ok: (!g || num(g[k]) === num(t[k])) && (!r || num(r[k]) === num(t[k])) }));
}
export function ptaxPayLine(p, acc) {
  p = p || {};
  const need = num(p['need' + acc]), paid = num(p['paid' + acc]);
  return `${acc}: kerak ${som(need)}, muddatgacha o‘tkazilgan ${som(paid)}` + (paid < need ? `, qoldi ${som(need - paid)}` : '');
}
// CSV formula injeksiyasi (audit 2026-12-15, A10-F5): =, +, -, @, tab, CR bilan boshlangan MATN katagi (xodim ismi — HR kartasidan)
//   Excel/Sheets'da formula bo'lib bajarilishi mumkin — oldiga ' qo'yiladi (admin.html csvSafe bilan bir xil qoida). Son (number)
//   katak o'zgarmaydi — formula bo'la olmaydi. CR ham qo'shtirnoq ichiga olinadi.
const csvSafe = v => { const s = String(v == null ? '' : v); return typeof v !== 'number' && /^[=+\-@\t\r]/.test(s) ? "'" + s : s; };
const csvCell = v => { const s = csvSafe(v); return /[";\r\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
export function ptaxCsv(s) {
  const head = ['Xodim', 'Kalit', 'Hisoblangan', 'JShDS', 'INPS', 'Ijtimoiy soliq', 'Qo‘lga'];
  const rows = ((s && s.people) || []).map(p => [p.name || '', p.e || (p.type + ':' + p.pid), num(p.amount), num(p.pit), num(p.inps), num(p.social), num(p.net)]);
  return [head, ...rows].map(r => r.map(csvCell).join(';')).join('\n');
}
// PDF (reliz 68): CSV dagi o'sha ustunlar + jami — varaq ko'rinishida (fin-pdf.js)
export function ptaxSheet(s, month) {
  const P = (s && s.people) || [], K = ['amount', 'pit', 'inps', 'social', 'net'], m = v => ({ t: 'n', v: num(v), z: '#,##0.00' });
  const rows = [['INPS reyestri' + (month ? ' — ' + month : '')], ...(s && s.masked ? [['Ismsiz nusxa (FD-28): xodimlar kalit bilan; ismli nusxa — Direktorda']] : []), []], head = rows.length;
  rows.push(['Xodim', 'Kalit', 'Hisoblangan', 'JShDS', 'INPS', 'Ijtimoiy soliq', 'Qo‘lga']);
  for (const p of P) rows.push([p.name || '', p.e || (p.type + ':' + p.pid), ...K.map(k => m(p[k]))]);
  rows.push(['Jami', '', ...K.map(k => m(P.reduce((a, p) => a + num(p[k]), 0)))]);
  return { name: 'INPS reyestri', head, rows };
}
export function ptaxReportCheck(v, end, today) {
  const n = k => { const s = String(v[k] == null ? '' : v[k]).replace(/\s/g, '').replace(',', '.'); return s === '' ? NaN : Number(s); };
  const pit = n('pit'), inps = n('inps'), social = n('social');
  if ([pit, inps, social].some(x => !Number.isFinite(x) || x < 0)) return { err: 'Uchala summani kiriting (0 yoki musbat)' };
  if (inps > pit) return { err: ERR['fin:ptax_amount'] };
  const d = String(v.filedOn || '');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(d) || d <= String(end || '') || (today && d > today)) return { err: ERR['fin:ptax_date'] };
  return { p: { pit, inps, social, filedOn: d, note: String(v.note || '').trim().slice(0, 300) } };
}

// ---------------------------------------------------------------- oyna
export async function openPtax(ctx, o) {
  C = ctx; O = o || {};
  $('#modal').innerHTML = `<div class="modal-h"><h3>🧮 Maosh soliqlari</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  await load();
}
async function load() {
  try { S = await C.rpc('fin_ptax_state', { p: MONTH ? { month: MONTH } : {} }); }
  catch (e) { $('#modal .modal-b').innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  MONTH = S.month || MONTH;
  draw();
}
function draw() {
  const sum = ptaxSummary(S), cmp = ptaxCompare(S), t = S.totals || {}, r = S.report;
  const tone = sum.tone === 'bad' ? '#991b1b' : sum.tone === 'warn' ? '#92400e' : '#166534';
  const cell = v => v == null ? '<span class="muted">—</span>' : esc(som(v));
  const probs = (S.problems || []).map(p => `<div class="small" style="color:${p.level === 'error' ? '#991b1b' : '#92400e'}">• ${esc(ptaxProblem(p))}</div>`).join('');
  const people = (S.people || []).length ? `<div class="tablewrap"><table><thead><tr><th>Xodim</th><th style="text-align:right">Hisoblangan</th><th style="text-align:right">JShDS</th><th style="text-align:right">INPS</th><th style="text-align:right">Ijtimoiy</th><th style="text-align:right">Qo‘lga</th></tr></thead><tbody>
    ${S.people.map(p => `<tr><td class="small">${esc(p.name || p.e || (p.type + ':' + p.pid))}${p.noPit || p.noSocial ? ' <span class="muted">(ozod)</span>' : ''}</td><td style="text-align:right">${esc(som(p.amount))}</td><td style="text-align:right">${esc(som(p.pit))}</td><td style="text-align:right">${esc(som(p.inps))}</td><td style="text-align:right">${esc(som(p.social))}</td><td style="text-align:right">${esc(som(p.net))}</td></tr>`).join('')}
    </tbody></table></div>` : '<div class="empty">Vedomostda xodim yo‘q</div>';
  const today = String(O.today || S.today || '');
  $('#modal').innerHTML = `<div class="modal-h"><h3>🧮 Maosh soliqlari</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Oy vedomostidan xodim bo‘yicha JShDS, INPS (JShDS ichida) va ijtimoiy soliq. Bosh kitob yozuvi va soliq kabinetiga topshirilgan hisobot bilan solishtiriladi. Hisobot va to‘lov muddati — keyingi oyning 15-sanasi. ${S.masked ? 'Ismlar faqat Direktorga ko‘rinadi.' : ''}</div>
      <div style="display:flex;gap:8px;align-items:center;margin-top:8px"><input id="pt-m" type="month" value="${esc(MONTH)}" style="${FLD}"><button type="button" class="btn ghost2" id="pt-go">Ko‘rsatish</button></div>
      <div style="font-weight:800;color:${tone};margin-top:8px">${esc(sum.text)}</div>${probs}
      <div class="small muted" style="margin-top:4px">${num(t.n)} xodim, hisoblangan ${esc(som(t.amount))}; stavkalar: JShDS ${esc(String((S.rate || {}).pit ?? '—'))}%, INPS ${esc(String((S.rate || {}).inps ?? '—'))}%, ijtimoiy ${esc(String((S.rate || {}).social ?? '—'))}%${S.autoGl ? '' : ' (bosh kitobga avtomatik yozilmaydi)'}</div>
      <div class="tablewrap" style="margin-top:8px"><table><thead><tr><th></th><th style="text-align:right">Hisob</th><th style="text-align:right">Bosh kitob</th><th style="text-align:right">Hisobot</th></tr></thead><tbody>
        ${cmp.map(c => `<tr><td>${esc(c.name)}${c.ok ? '' : ' <b style="color:#991b1b">≠</b>'}</td><td style="text-align:right">${cell(c.calc)}</td><td style="text-align:right">${cell(c.gl)}</td><td style="text-align:right">${cell(c.rep)}</td></tr>`).join('')}
      </tbody></table></div>
      <div class="small" style="margin-top:6px">${esc(ptaxPayLine(S.pay, '6410'))}<br>${esc(ptaxPayLine(S.pay, '6520'))}</div>
      <div class="card" style="padding:10px 12px;margin-top:8px"><div class="small"><b>Topshirilgan hisobot</b>${r ? ` — ${esc(dmy(r.filedOn))}, ${esc(r.byName || '')}${r.note ? ': ' + esc(r.note) : ''}` : ' — kiritilmagan'}</div>
        <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:6px">
          <input id="pt-pit" placeholder="JShDS" inputmode="decimal" value="${r ? esc(String(r.pit)) : ''}" style="${FLD};width:130px">
          <input id="pt-inps" placeholder="INPS" inputmode="decimal" value="${r ? esc(String(r.inps)) : ''}" style="${FLD};width:110px">
          <input id="pt-soc" placeholder="Ijtimoiy soliq" inputmode="decimal" value="${r ? esc(String(r.social)) : ''}" style="${FLD};width:130px">
          <input id="pt-on" type="date" value="${r ? esc(String(r.filedOn)) : ''}" style="${FLD}">
          <input id="pt-note" placeholder="Izoh" maxlength="300" value="${r ? esc(r.note || '') : ''}" style="${FLD};flex:1 1 140px">
          <button type="button" class="btn" id="pt-save">Saqlash</button>${r && S.canClear ? ' <button type="button" class="btn ghost2" id="pt-clear">O‘chirish</button>' : ''}</div></div>
      <div style="display:flex;justify-content:space-between;align-items:center;margin-top:10px"><b>INPS reyestri</b><span style="display:flex;gap:6px"><button type="button" class="btn ghost2" id="pt-csv">CSV</button><button type="button" class="btn ghost2" id="pt-pdf">PDF</button></span></div>
      <div class="small muted">JShShIR tizimda saqlanmaydi — reyestrni soliq kabinetida to‘ldiring.</div>
      <div style="margin-top:6px">${people}</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#pt-go').onclick = () => { MONTH = $('#pt-m').value || MONTH; load(); };
  $('#pt-save').onclick = async () => {
    const c = ptaxReportCheck({ pit: $('#pt-pit').value, inps: $('#pt-inps').value, social: $('#pt-soc').value, filedOn: $('#pt-on').value, note: $('#pt-note').value }, S.end, today);
    if (c.err) { C.toast(c.err); return; }
    try { await C.rpc('fin_ptax_report_save', { p: { month: MONTH, ...c.p } }); C.toast('Saqlandi'); } catch (e) { C.toast(errText(e)); return; }
    load();
  };
  if ($('#pt-clear')) $('#pt-clear').onclick = async () => {
    if (typeof confirm === 'function' && !confirm('Topshirilgan hisobot belgisini o‘chirasizmi?')) return;
    try { await C.rpc('fin_ptax_report_save', { p: { month: MONTH, clear: true } }); C.toast('O‘chirildi'); } catch (e) { C.toast(errText(e)); return; }
    load();
  };
  $('#pt-pdf').onclick = async () => {
    try { await C.savePdf([ptaxSheet(S, MONTH)], `inps-reyestr-${MONTH}.pdf`); C.toast('Saqlandi: INPS reyestri (PDF)'); }
    catch (e) { C.toast('PDF fayl tuzilmadi: ' + String((e && (e.message || e.code)) || e), true); }
  };
  $('#pt-csv').onclick = () => {
    const blob = new Blob(['﻿' + ptaxCsv(S)], { type: 'text/csv;charset=utf-8' });
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = `inps-reyestr-${MONTH}.csv`; a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  };
}
