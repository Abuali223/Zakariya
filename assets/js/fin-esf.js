// =====================================================================
// fin-esf.js — ish beruvchi to'lovlari: oylik dalolatnoma va ESF (moliya ish rejasi 6-bosqich, F6.4; FD-34, CL-24).
//   admin.html («Buxgalteriya» → «🏢 Ish beruvchi va ESF») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-esf.sql — fin_esf_state({month}) (tashkilotlar, dalolatnoma, ESF holati), fin_esf_fields (ESF maydonlari),
//   fin_esf_save (so'rov / berildi / bekor), fin_esf_cfg_save (xizmat nomi, IKPU, o'lchov birligi, sotuvchi hisobi).
//   Dalolatnomaning o'zi — «📄 Ma'lumotnomalar» oynasida (F5.4). ESF operator kabinetida yaratiladi; tizim tashqariga hech narsa yubormaydi.
//   Kirish:  openEsf(ctx, o) — o: { today }
//            Sof funksiyalar (fin-esf.test.mjs): esfStatus, esfMissing, esfSummary, esfCsv, esfNoCheck, ESF_MISS.
// =====================================================================

let C = null, O = {}, S = null, MONTH = '';

export const ESF_MISS = {
  seller_stir: 'maktab STIR i', seller_account: 'maktab bank hisobi', buyer_stir: 'tashkilot STIR i', buyer_account: 'tashkilot hisob raqami',
  contract: 'shartnoma', ikpu: 'IKPU (MXIK) kodi', unit: 'o‘lchov birligi kodi', no_items: 'oy uchun hisoblangan summa yo‘q',
};
const ERR = {
  'fin:esf_rights': 'Bu amal uchun huquq yo‘q',
  'fin:esf_month': 'Oy noto‘g‘ri yoki hali tugamagan',
  'fin:esf_party': 'Tashkilot topilmadi',
  'fin:esf_dup': 'Bu oy uchun ESF yozuvi bor',
  'fin:esf_no': 'ESF raqami: harf, raqam, «/» yoki «-», 60 belgigacha',
  'fin:esf_no_dup': 'Bu ESF raqami boshqa yozuvda',
  'fin:esf_date': 'Sana noto‘g‘ri',
  'fin:esf_missing': 'ESF maydonlari to‘liq emas',
  'fin:esf_reason': 'Sabab 5–300 belgi',
  'fin:esf_none': 'ESF yozuvi yo‘q',
  'fin:esf_cfg': 'Sozlama noto‘g‘ri (IKPU — 17 raqam)',
  'fin:bad_input': 'Ma’lumot noto‘g‘ri',
};
const FLD = 'padding:8px 10px;border:1px solid var(--border);border-radius:10px;font:inherit;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const som = v => String(Math.round(num(v))).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + ' so‘m';
const errText = e => ERR[String((e && e.hint) || '')] || String((e && (e.message || e.code)) || e || 'xato');
const ask = (q, d) => (typeof prompt === 'function') ? prompt(q, d || '') : null;

// ---------------------------------------------------------------- sof funksiyalar
export function esfStatus(e) {
  if (!e || e.status === 'canceled') return e ? `ESF bekor qilingan: ${e.cancelReason || ''}`.trim() : 'ESF so‘ralmagan';
  if (e.status === 'requested') return `ESF so‘ralgan ${dmy(e.requestedOn)}` + (e.note ? ` (${e.note})` : '');
  return `ESF № ${e.esfNo}, ${dmy(e.esfDate)}, ${som(e.amount)}` + (e.changed ? ' — hisob o‘zgargan, qayta ko‘ring' : '');
}
export function esfMissing(list) {
  const m = (list || []).map(k => ESF_MISS[k] || k);
  return m.length ? 'Yetishmaydi: ' + m.join(', ') : '';
}
export function esfSummary(s) {
  const x = (s && s.summary) || {};
  if (!num(x.orgs)) return 'Bu oyda tashkilot to‘lovi yo‘q';
  return [`${num(x.orgs)} ta tashkilot`, num(x.noAct) ? `${num(x.noAct)} tasiga dalolatnoma berilmagan` : 'dalolatnomalar berilgan',
    num(x.requested) ? `${num(x.requested)} ta ESF so‘rovi kutmoqda` : '', num(x.changed) ? `${num(x.changed)} ta ESF dan keyin hisob o‘zgargan` : ''].filter(Boolean).join('; ');
}
// CSV formula injeksiyasi (audit 2026-12-15, A10-F5): =, +, -, @, tab, CR bilan boshlangan MATN katagi (tashkilot / shartnoma nomi —
//   qo'lda kiritiladi) Excel/Sheets'da formula bo'lib bajarilishi mumkin — oldiga ' qo'yiladi (admin.html csvSafe bilan bir xil qoida).
//   Son (number) katak o'zgarmaydi — formula bo'la olmaydi (manfiy summa son bo'lib qoladi). CR ham qo'shtirnoq ichiga olinadi.
const csvSafe = v => { const s = String(v == null ? '' : v); return typeof v !== 'number' && /^[=+\-@\t\r]/.test(s) ? "'" + s : s; };
const csvCell = v => { const s = csvSafe(v); return /[";\r\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
export function esfCsv(f) {
  f = f || {}; const se = f.seller || {}, bu = f.buyer || {};
  const lines = [['Sotuvchi', se.name, 'STIR', se.stir, 'Hisob', se.account, 'MFO', se.mfo], ['Xaridor', bu.name, 'STIR', bu.stir, 'Hisob', bu.account, 'MFO', bu.mfo],
    ['Shartnoma', bu.contractNo, 'Sana', bu.contractDate || ''], [], ['№', 'Nomi', 'IKPU', 'O‘lchov birligi', 'Miqdor', 'Narx', 'QQS', 'Summa']];
  for (const i of f.items || []) lines.push([i.no, i.name, i.ikpu, i.unit, i.qty, num(i.price), i.vat, num(i.amount)]);
  lines.push(['', 'Jami', '', '', '', '', '', num(f.total)]);
  return lines.map(r => r.map(csvCell).join(';')).join('\n');
}
// PDF (reliz 68): CSV dagi o'sha maydonlar — varaq ko'rinishida (fin-pdf.js)
export function esfSheet(f, month) {
  f = f || {}; const se = f.seller || {}, bu = f.buyer || {}, acc = x => [x.account || '', x.mfo ? 'MFO ' + x.mfo : ''].filter(Boolean).join(' · ');
  const rows = [['ESF ma’lumotlari' + (month ? ' — ' + month : '')], [], ['Sotuvchi', se.name || '—'], ['Sotuvchi STIR', String(se.stir || '—')], ['Sotuvchi hisobi', acc(se) || '—'],
    ['Xaridor', bu.name || '—'], ['Xaridor STIR', String(bu.stir || '—')], ['Xaridor hisobi', acc(bu) || '—'], ['Shartnoma', [bu.contractNo, bu.contractDate ? dmy(bu.contractDate) : ''].filter(Boolean).join(' · ') || '—'], []];
  const head = rows.length, m = v => ({ t: 'n', v: num(v), z: '#,##0.00' });
  rows.push(['№', 'Nomi', 'IKPU', 'O‘lchov birligi', 'Miqdor', 'Narx', 'QQS', 'Summa']);
  for (const i of f.items || []) rows.push([String(i.no), i.name || '', String(i.ikpu || ''), String(i.unit || ''), i.qty, m(i.price), String(i.vat == null ? '' : i.vat), m(i.amount)]);
  rows.push(['', 'Jami', '', '', '', '', '', m(f.total)]);
  return { name: 'ESF', head, rows };
}
export function esfNoCheck(no, date, from, today) {
  const n = String(no == null ? '' : no).trim(), d = String(date || '');
  if (!/^[0-9A-Za-z/-]{1,60}$/.test(n)) return { err: ERR['fin:esf_no'] };
  if (!/^\d{4}-\d{2}-\d{2}$/.test(d) || d < String(from || '') || (today && d > today)) return { err: 'ESF sanasi oy boshidan bugungacha' };
  return { esfNo: n, esfDate: d };
}

// ---------------------------------------------------------------- oyna
export async function openEsf(ctx, o) {
  C = ctx; O = o || {};
  $('#modal').innerHTML = `<div class="modal-h"><h3>🏢 Ish beruvchi va ESF</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  await load();
}
async function load() {
  try { S = await C.rpc('fin_esf_state', { p: MONTH ? { month: MONTH } : {} }); }
  catch (e) { $('#modal .modal-b').innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  MONTH = S.month || MONTH;
  draw();
}
function draw() {
  const cfg = S.cfg || {}, today = String(O.today || '');
  const rows = (S.rows || []).map(r => {
    const e = r.esf, live = e && e.status !== 'canceled';
    const btns = [!live ? `<button type="button" class="btn ghost2" data-a="request" data-id="${esc(r.id)}">So‘rov</button>` : '',
      !live || e.status === 'requested' ? `<button type="button" class="btn ghost2" data-a="issue" data-id="${esc(r.id)}">Berildi</button>` : '',
      live && (e.status === 'requested' || S.canCancelIssued) ? `<button type="button" class="btn ghost2" data-a="cancel" data-id="${esc(r.id)}">Bekor</button>` : '',
      `<button type="button" class="btn ghost2" data-a="fields" data-id="${esc(r.id)}">Maydonlar</button>`].filter(Boolean).join(' ');
    const miss = esfMissing(r.missing);
    return `<div class="card" style="padding:10px 12px;margin-top:8px"><div style="display:flex;gap:8px;flex-wrap:wrap;justify-content:space-between">
      <div><b>${esc(r.name)}</b> <span class="small muted">STIR ${esc(r.stir || '—')}</span></div><div class="small">${num(r.students)} o‘quvchi; hisoblangan ${esc(som(r.charged))}, to‘langan ${esc(som(r.paid))}</div></div>
      <div class="small" style="margin-top:4px">Dalolatnoma: ${r.act ? `${esc(r.act.no)} (${esc(dmy(r.act.from))}–${esc(dmy(r.act.to))})` : '<b style="color:#92400e">berilmagan</b> — «📄 Ma’lumotnomalar» oynasida bering'}</div>
      <div class="small" style="margin-top:2px;${e && e.changed ? 'color:#991b1b' : ''}">${esc(esfStatus(e))}</div>
      ${miss ? `<div class="small muted">${esc(miss)}</div>` : ''}
      <div style="margin-top:6px;display:flex;gap:6px;flex-wrap:wrap">${btns}</div></div>`;
  }).join('');
  $('#modal').innerHTML = `<div class="modal-h"><h3>🏢 Ish beruvchi va ESF</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">O‘quvchi uchun bank orqali to‘lagan tashkilotlar: oylik dalolatnoma va ESF (FD-34: ESF faqat tashkilot so‘raganda). ESF ni operator kabinetida yaratasiz, bu yerda maydonlarni olasiz va raqamini yozasiz.</div>
      <div style="display:flex;gap:8px;align-items:center;margin-top:8px"><input id="es-m" type="month" value="${esc(MONTH)}" style="${FLD}"><button type="button" class="btn ghost2" id="es-go">Ko‘rsatish</button></div>
      <div style="font-weight:800;margin-top:8px">${esc(esfSummary(S))}</div>
      <details style="margin-top:8px"><summary class="small"><b>ESF sozlamasi</b>${cfg.ikpu ? '' : ' <span style="color:#92400e">— IKPU kiritilmagan</span>'}</summary>
        <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:6px">
          <input id="es-svc" placeholder="Xizmat nomi (Ta’lim xizmati)" maxlength="120" value="${esc(cfg.serviceName || '')}" style="${FLD};flex:1 1 200px">
          <input id="es-ikpu" placeholder="IKPU (17 raqam)" inputmode="numeric" maxlength="17" value="${esc(cfg.ikpu || '')}" style="${FLD};width:170px">
          <input id="es-unit" placeholder="O‘lchov birligi kodi" maxlength="20" value="${esc(cfg.unit || '')}" style="${FLD};width:150px">
          <select id="es-acc" style="${FLD}"><option value="">Hisob: birinchi faol</option>${(S.accounts || []).map(a => `<option value="${esc(a.id)}"${a.id === cfg.accountId ? ' selected' : ''}>${esc(a.name)} · ${esc(a.account)}</option>`).join('')}</select>
          <button type="button" class="btn ghost2" id="es-cfg">Saqlash</button></div></details>
      <div id="es-out">${rows || '<div class="empty">Bu oyda tashkilot to‘lovi yo‘q</div>'}</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#es-go').onclick = () => { MONTH = $('#es-m').value || MONTH; load(); };
  $('#es-cfg').onclick = async () => {
    try { await C.rpc('fin_esf_cfg_save', { p: { serviceName: $('#es-svc').value, ikpu: $('#es-ikpu').value, unit: $('#es-unit').value, accountId: $('#es-acc').value } }); C.toast('Saqlandi'); }
    catch (e) { C.toast(errText(e)); return; }
    load();
  };
  $('#es-out').onclick = async ev => {
    const b = ev.target.closest('[data-a]'); if (!b) return;
    const id = b.dataset.id, a = b.dataset.a; let p = { counterpartyId: id, month: MONTH, action: a };
    if (a === 'fields') { showFields(id); return; }
    if (a === 'request') { const n = ask('So‘rov izohi (masalan, xat raqami):'); if (n == null) return; p.note = n.trim(); }
    if (a === 'issue') {
      const no = ask('ESF raqami:'); if (no == null) return;
      const d = ask('ESF sanasi (YYYY-MM-DD):', today); if (d == null) return;
      const c = esfNoCheck(no, d, S.from, today); if (c.err) { C.toast(c.err); return; } Object.assign(p, c);
    }
    if (a === 'cancel') { const r = ask('Bekor qilish sababi (5–300 belgi):'); if (r == null) return; p.reason = r.trim(); }
    try { S = await C.rpc('fin_esf_save', { p }); C.toast('Saqlandi'); } catch (e) { C.toast(errText(e)); return; }
    draw();
  };
}
async function showFields(id) {
  let f; try { f = await C.rpc('fin_esf_fields', { p: { counterpartyId: id, month: MONTH } }); } catch (e) { C.toast(errText(e)); return; }
  const se = f.seller || {}, bu = f.buyer || {}, miss = esfMissing(f.missing);
  $('#es-out').innerHTML = `<div class="card" style="padding:10px 12px;margin-top:8px">
    <div class="small"><b>Sotuvchi:</b> ${esc(se.name)}, STIR ${esc(se.stir || '—')}, ${esc(se.address || '')}; hisob ${esc(se.account || '—')}, MFO ${esc(se.mfo || '—')}; ${esc(se.vat)}</div>
    <div class="small"><b>Xaridor:</b> ${esc(bu.name)}, STIR ${esc(bu.stir || '—')}; hisob ${esc(bu.account || '—')}, MFO ${esc(bu.mfo || '—')}; shartnoma ${esc(bu.contractNo || '—')} ${esc(dmy(bu.contractDate))}</div>
    ${miss ? `<div class="small" style="color:#92400e">${esc(miss)}</div>` : ''}
    <div class="tablewrap" style="margin-top:6px"><table><thead><tr><th>№</th><th>Nomi</th><th>IKPU</th><th>Birlik</th><th>Miqdor</th><th style="text-align:right">Summa</th><th>QQS</th></tr></thead><tbody>
      ${(f.items || []).map(i => `<tr><td>${esc(String(i.no))}</td><td class="small">${esc(i.name)}</td><td class="small">${esc(i.ikpu || '—')}</td><td>${esc(i.unit || '—')}</td><td>${esc(String(i.qty))}</td><td style="text-align:right">${esc(som(i.amount))}</td><td class="small">${esc(i.vat)}</td></tr>`).join('')}
      <tr><td></td><td><b>Jami</b></td><td></td><td></td><td></td><td style="text-align:right"><b>${esc(som(f.total))}</b></td><td></td></tr></tbody></table></div>
    <div style="margin-top:6px;display:flex;gap:6px"><button type="button" class="btn ghost2" id="es-csv">CSV</button><button type="button" class="btn ghost2" id="es-pdf">PDF</button><button type="button" class="btn ghost2" id="es-back">Orqaga</button></div></div>`;
  $('#es-back').onclick = () => draw();
  $('#es-pdf').onclick = async () => {
    try { await C.savePdf([esfSheet(f, MONTH)], `esf-${id}-${MONTH}.pdf`); C.toast('Saqlandi: ESF maydonlari (PDF)'); }
    catch (e) { C.toast('PDF fayl tuzilmadi: ' + String((e && (e.message || e.code)) || e), true); }
  };
  $('#es-csv').onclick = () => {
    const blob = new Blob(['﻿' + esfCsv(f)], { type: 'text/csv;charset=utf-8' });
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = `esf-${id}-${MONTH}.csv`; a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  };
}
