// =====================================================================
// fin-fiscal.js — fiskal qamrov (moliya ish rejasi 6-bosqich, F6.1 1-qism; FD-29, FD-49, CL-08, CL-16).
//   admin.html («Buxgalteriya» → «🧾 Fiskal qamrov») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-fiscal.sql — fin_fiscal_state({month}) (naqd KO-1, terminal Z-hisoboti, Click / Uzum / Payme), fin_fiscal_cfg_save
//   (kanal usuli: chekni to'lov tizimi beradi / qo'lda raqam; Direktor, MM), fin_fiscal_mark (chek raqami; istisno — Direktor; olib tashlash).
//   Tashqi tizimga hech narsa yuborilmaydi. Yangi CSS yo'q (oynada).
//   Kirish:  openFiscal(ctx, o) — o: { today }
//            Sof funksiyalar (fin-fiscal.test.mjs): fiscalSummary, fiscalCashLine, fiscalTermLine, fiscalOnlineLine, fiscalRows, fiscalNoCheck,
//            FISCAL_MODE, FISCAL_CH.
// =====================================================================

let C = null, O = {}, S = null, MONTH = '';

export const FISCAL_CH = { click: 'Click', uzum: 'Uzum', payme: 'Payme', terminal: 'Terminal' };
export const FISCAL_MODE = { '': 'Sozlanmagan', provider: 'Chekni to‘lov tizimi beradi', manual: 'Chek raqami qo‘lda kiritiladi' };
const ERR = {
  'fin:fiscal_rights': 'Bu amal uchun huquq yo‘q',
  'fin:fiscal_month': 'Bu oy uchun ma’lumot yo‘q (kelajak yoki bosh kitobdan oldin)',
  'fin:fiscal_note': 'Asosni yozing (masalan, shartnoma yoki kabinet sozlamasi)',
  'fin:fiscal_payment': 'To‘lov topilmadi',
  'fin:fiscal_no': 'Chek raqami: harf, raqam, «/» yoki «-», 40 belgigacha',
  'fin:fiscal_dup': 'Bu chek raqami boshqa to‘lovga yozilgan',
  'fin:fiscal_reason': 'Istisno sababi 5–300 belgi',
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
export function fiscalSummary(s) {
  const g = num(s && s.gaps);
  const off = num(((s && s.terminal) || {}).off);   // reliz 63: Z-hisobot tekshiruvi vaqtincha o'chirilgan kunlar — «yopilgan» deyilmaydi
  if (off) return { tone: g ? 'bad' : 'warn', text: `${g ? `${g} ta ochiq holat: chek raqami yoki Z-hisobot kerak` : 'Ochiq holat yo‘q'}; ${off} kunda terminal tushumi tekshirilmagan (Z-hisobot tekshiruvi vaqtincha o‘chirilgan)` };
  return g ? { tone: 'bad', text: `${g} ta ochiq holat: chek raqami yoki Z-hisobot kerak` } : { tone: 'ok', text: 'Hamma terminal va onlayn tushum fiskal chek bilan yopilgan yoki belgilangan' };
}
export function fiscalCashLine(c) {
  c = c || {};
  if (!num(c.count)) return 'Naqd KO-1 yo‘q';
  return `${num(c.count)} ta KO-1, ${som(c.amount)}: fiskal chek bilan ${num(c.fiscal)}, Direktor istisnosi ${num(c.exempt)}, chek talab qilinmaydi ${num(c.notRequired)}`;
}
export function fiscalTermLine(t) {
  t = t || {};
  if (!num(t.days)) return 'Terminal to‘lovi yo‘q';
  const bad = [num(t.noZ) ? `${num(t.noZ)} kunda Z-hisobot yo‘q` : '', num(t.diff) ? `${num(t.diff)} kunda Z bilan farq` : '', num(t.off) ? `${num(t.off)} kunda tekshiruv o‘chirilgan` : ''].filter(Boolean);
  // audit 2026-12-15 (A8-F8): Z yo'q / farqli kun hamma to'lovi chek № yoki istisno bilan belgilangan bo'lsa — yopilgan
  return `${num(t.days)} kun, ${num(t.count)} ta to‘lov, ${som(t.amount)}: Z bilan mos ${num(t.ok)} kun` + (bad.length ? `; ${bad.join(', ')}` : '')
    + (num(t.marked) ? `; ${num(t.marked)} kunda hamma to‘lov chek № yoki istisno bilan belgilangan` : '');
}
export function fiscalOnlineLine(ch, o) {
  o = o || {};
  const name = FISCAL_CH[ch] || ch;
  if (!num(o.count)) return `${name}: to‘lov yo‘q`;
  if (o.mode === 'provider') return `${name}: ${num(o.count)} ta, ${som(o.amount)} — chekni to‘lov tizimi beradi`;
  const parts = [`chek raqami bor ${num(o.receipt)}`, num(o.exempt) ? `istisno ${num(o.exempt)}` : '', `ochiq ${num(o.open)}`].filter(Boolean);
  return `${name}: ${num(o.count)} ta, ${som(o.amount)} — ${parts.join(', ')}${o.mode ? '' : ' (usul tanlanmagan)'}`;
}
// To'lovlar ro'yxati: ochiqlari birinchi, keyin sana bo'yicha.
export function fiscalRows(s) {
  const rows = ((s && s.payments) || []).map(p => ({ id: p.id, channel: p.channel, chName: FISCAL_CH[p.channel] || p.channel, day: p.day, amount: num(p.amount),
    student: p.student || '', state: p.kind || 'open', receiptNo: p.receiptNo || '', reason: p.reason || '', by: p.by || '' }));
  return rows.sort((a, b) => (a.state === 'open' ? 0 : 1) - (b.state === 'open' ? 0 : 1) || String(a.day).localeCompare(String(b.day)) || a.id.localeCompare(b.id));
}
export function fiscalNoCheck(v) {
  const s = String(v == null ? '' : v).trim();
  if (!s) return { err: 'Chek raqamini kiriting' };
  if (!/^[0-9A-Za-z/-]{1,40}$/.test(s)) return { err: ERR['fin:fiscal_no'] };
  return { no: s };
}

// ---------------------------------------------------------------- oyna
export async function openFiscal(ctx, o) {
  C = ctx; O = o || {};
  if (!MONTH) MONTH = String(O.today || '').slice(0, 7);
  $('#modal').innerHTML = `<div class="modal-h"><h3>🧾 Fiskal qamrov</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  await load();
}
async function load() {
  try { S = await C.rpc('fin_fiscal_state', { p: { month: MONTH } }); }
  catch (e) { $('#modal .modal-b').innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  draw();
}
function draw() {
  const sum = fiscalSummary(S), rows = fiscalRows(S);
  const tone = sum.tone === 'bad' ? '#991b1b' : sum.tone === 'warn' ? '#92400e' : '#166534';
  const onl = ['click', 'uzum', 'payme'].map(ch => {
    const x = (S.online || {})[ch] || {};
    const sel = S.canCfg ? `<select data-cfg="${ch}" style="${FLD}">${Object.keys(FISCAL_MODE).map(k => `<option value="${k}"${k === (x.mode || '') ? ' selected' : ''}>${esc(FISCAL_MODE[k])}</option>`).join('')}</select>`
      : `<span class="small muted">${esc(FISCAL_MODE[x.mode || ''])}</span>`;
    return `<div class="small" style="display:flex;gap:8px;align-items:center;flex-wrap:wrap;margin-top:6px"><span style="flex:1 1 260px">${esc(fiscalOnlineLine(ch, x))}${x.note ? `<div class="muted">${esc(x.note)}</div>` : ''}</span>${sel}</div>`;
  }).join('');
  const bad = ((S.terminal || {}).badDays || []).map(b => `<div class="small muted">${esc(dmy(b.day))}: terminal ${esc(som(b.card))}${b.state === 'diff' ? `, Z ${esc(som(b.z))}` : ', Z-hisobot kiritilmagan'}${
    b.marked ? ' — hamma to‘lov belgilangan' : num(b.open) ? ` — belgilanmagan to‘lov: ${num(b.open)} (pastdagi ro‘yxatda chek № kiriting)` : ''}</div>`).join('');
  const list = rows.length ? `<div class="tablewrap"><table><thead><tr><th>Sana</th><th>Kanal</th><th>O‘quvchi</th><th style="text-align:right">Summa</th><th>Chek</th><th></th></tr></thead><tbody>
    ${rows.map(r => `<tr><td class="small">${esc(dmy(r.day))}</td><td>${esc(r.chName)}</td><td class="small">${esc(r.student)}</td><td style="text-align:right;white-space:nowrap">${esc(som(r.amount))}</td>
      <td class="small">${r.state === 'receipt' ? `№ ${esc(r.receiptNo)}` : r.state === 'exempt' ? `Istisno: ${esc(r.reason)}` : '<b style="color:#991b1b">ochiq</b>'}${r.by ? `<div class="muted">${esc(r.by)}</div>` : ''}</td>
      <td style="white-space:nowrap"><button type="button" class="btn ghost2" data-no="${esc(r.id)}">Chek №</button>${S.canExempt ? ` <button type="button" class="btn ghost2" data-ex="${esc(r.id)}">Istisno</button>` : ''}${S.canCfg && r.state !== 'open' ? ` <button type="button" class="btn ghost2" data-cl="${esc(r.id)}">Olib tashlash</button>` : ''}</td></tr>`).join('')}
    </tbody></table></div>` : '<div class="empty">Qo‘lda belgilanadigan to‘lov yo‘q</div>';
  $('#modal').innerHTML = `<div class="modal-h"><h3>🧾 Fiskal qamrov</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Har naqd va terminal to‘lov fiskal chek bilan yopilishi kerak (FD-29). Naqd — KO-1 dagi chek raqami, terminal — kunlik Z-hisobot, Click / Uzum / Payme — to‘lov tizimi chek beradimi yoki raqam qo‘lda kiritiladimi. Tashqi tizimga hech narsa yuborilmaydi.</div>
      <div style="display:flex;gap:8px;align-items:center;margin-top:8px"><input id="fs-m" type="month" value="${esc(MONTH)}" style="${FLD}"><button type="button" class="btn ghost2" id="fs-go">Ko‘rsatish</button></div>
      <div style="font-weight:800;color:${tone};margin-top:8px">${esc(sum.text)}</div>
      <div class="card" style="padding:10px 12px;margin-top:8px"><div class="small"><b>Naqd:</b> ${esc(fiscalCashLine(S.cash))}</div>
        <div class="small" style="margin-top:4px"><b>Terminal:</b> ${esc(fiscalTermLine(S.terminal))}</div>${bad}${onl}</div>
      <div id="fs-out" style="margin-top:10px">${list}</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#fs-go').onclick = () => { MONTH = $('#fs-m').value || MONTH; load(); };
  C.$('#modal').querySelectorAll('[data-cfg]').forEach(el => el.addEventListener('change', async () => {
    const mode = el.value; let note = '';
    if (mode === 'provider') { const n = (typeof prompt === 'function') ? prompt('Asos: to‘lov tizimi chekni qanday beradi? (shartnoma, kabinet sozlamasi)', '') : null; if (n == null) { draw(); return; } note = n.trim(); }
    try { await C.rpc('fin_fiscal_cfg_save', { p: { channel: el.dataset.cfg, mode, note } }); C.toast('Saqlandi'); } catch (e) { C.toast(errText(e)); }
    load();
  }));
  $('#fs-out').onclick = async ev => {
    const nb = ev.target.closest('[data-no]'), eb = ev.target.closest('[data-ex]'), cb = ev.target.closest('[data-cl]');
    let p = null;
    if (nb) { const v = (typeof prompt === 'function') ? prompt('Fiskal chek raqami:', '') : null; if (v == null) return; const c = fiscalNoCheck(v); if (c.err) { C.toast(c.err); return; } p = { paymentId: nb.dataset.no, receiptNo: c.no }; }
    else if (eb) { const v = (typeof prompt === 'function') ? prompt('Istisno sababi (5–300 belgi):', '') : null; if (v == null) return; p = { paymentId: eb.dataset.ex, exempt: true, reason: v.trim() }; }
    else if (cb) p = { paymentId: cb.dataset.cl, clear: true };
    if (!p) return;
    try { await C.rpc('fin_fiscal_mark', { p }); C.toast('Saqlandi'); } catch (e) { C.toast(errText(e)); return; }
    load();
  };
}
