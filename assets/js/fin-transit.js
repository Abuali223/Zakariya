// =====================================================================
// fin-transit.js — yo'ldagi pul (5710) kanal bo'yicha (moliya ish rejasi 3-bosqich, F3.4): oy holati (kanallar: kirish qoldig'i, to'lovlar,
//   bankdan kelgani, komissiya, chiqish qoldig'i, «yo'lda» va eskirgan qism), bank qatorlarining hisob-kitobi (yalpi summa, komissiya —
//   EX-41, davr; tavsiyani qabul qilish va avtomatik qabul qilish), kanal tafsiloti va ochiq qoldiqlar, oylik yopish va qayta ochish,
//   kanal sozlamasi. Qabul mezoni: «5710 har oy yopiladi».
//   fin-bank.js («🏦 Bank ko'chirmasi» → «🚚 Yo'ldagi pul (5710)») kerak bo'lganda import() bilan yuklaydi (server relizi 31+).
//   Server: migration/fin-transit.sql — fin_ch_state, fin_ch_lines, fin_ch_detail, fin_ch_settle, fin_ch_auto, fin_ch_close,
//           fin_ch_reopen, fin_ch_cfg_save.
//   Faqat mavjud komponentlar (.modal-*, .btn, .chip, .tablewrap) — yangi CSS yo'q.
//   Kirish:  openTransit(ctx, o) — o: { today, back }
//            Sof funksiyalar (fin-transit.test.mjs): parseRates, feeOf, rateOf, rateFits, grossFromRate, monthStart, monthLabel,
//            prevMonth, nextMonth, chOptions, settlePayload, closeBlock, guessText, KIND_LABEL.
//   Audit 2026-12-15 (A6): F6 — bankka topshirilgan naqd (cit) komissiyasiz: yalpi = sof; F7 — «Mos tavsiyalarni qabul qilish»da server
//            rad etgan qatorlar (failed) xabarda ko'rsatiladi.
// =====================================================================

let C = null;
let O = {};
let M = null;                                    // tanlangan oy (YYYY-MM-01)
let ST = null;                                   // fin_ch_state javobi
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;width:100%;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const errText = e => String((e && (e.message || e.code)) || e || 'xato');
const som = v => { const n = Math.round(num(v) * 100) / 100, a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : '') + ' so‘m'; };
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const dm = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) : s; };
const isDay = s => /^\d{4}-\d{2}-\d{2}$/.test(String(s || ''));
const lbl = (t, inner, extra) => `<label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;margin-top:8px${extra || ''}">${t}${inner}</label>`;
const opt = (v, t, sel) => `<option value="${esc(v)}"${String(v) === String(sel) ? ' selected' : ''}>${esc(t)}</option>`;
const chip = (t, fg, bg) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(t)}</span>`;
const tkd = ts => { try { return ts ? new Date(ts).toLocaleString('ru-RU', { timeZone: 'Asia/Tashkent', dateStyle: 'short', timeStyle: 'short' }) : ''; } catch (_) { return ''; } };
const pct = v => v == null ? '—' : String(Math.round(num(v) * 10000) / 10000).replace('.', ',') + ' %';
const r2 = v => Math.round(num(v) * 100) / 100;

// ---------------------------------------------------------------- sof funksiyalar
const MONTHS = ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentabr', 'oktabr', 'noyabr', 'dekabr'];
export const KIND_LABEL = { rcpt: 'To‘lovlar', dep: 'Bankka topshirilgan naqd', set: 'Bankdan kelgan (hisob-kitob)' };

// "0.2;1" yoki "1,5; 0.2" → [0.2, 1.5] (tartiblangan, takrorsiz)
export function parseRates(s) {
  const out = String(s == null ? '' : s).replace(/,/g, '.').split(/[;\s]+/).map(x => x.trim()).filter(Boolean).map(Number);
  if (out.some(x => !Number.isFinite(x))) return null;
  return [...new Set(out)].sort((a, b) => a - b);
}
export const feeOf = (net, gross) => r2(num(gross) - num(net));
export const rateOf = (net, gross) => num(gross) > 0 ? Math.round((num(gross) - num(net)) / num(gross) * 1e6) / 1e4 : null;
// stavka kanal stavkalaridan biriga bardosh ichida mosmi; stavka yo'q kanal — null (tekshirilmaydi)
export function rateFits(rate, rates, tol) {
  const R = Array.isArray(rates) ? rates : parseRates(rates) || [];
  if (!R.length || rate == null) return null;
  const t = tol == null ? 0.05 : num(tol);
  return Math.min(...R.map(x => Math.abs(num(rate) - x))) <= t + 0.00005;
}
export const grossFromRate = (net, rate) => num(rate) > 0 && num(rate) < 100 ? r2(num(net) / (1 - num(rate) / 100)) : r2(net);
export const monthStart = d => { const s = String(d || ''); return /^\d{4}-\d{2}/.test(s) ? s.slice(0, 7) + '-01' : ''; };
export const monthLabel = m => { const s = String(m || ''); return /^\d{4}-\d{2}/.test(s) ? MONTHS[Number(s.slice(5, 7)) - 1] + ' ' + s.slice(0, 4) : s; };
const shiftMonth = (m, k) => { const y = Number(String(m).slice(0, 4)), mo = Number(String(m).slice(5, 7)) - 1 + k;
  const yy = y + Math.floor(mo / 12), mm = ((mo % 12) + 12) % 12; return `${yy}-${String(mm + 1).padStart(2, '0')}-01`; };
export const prevMonth = m => shiftMonth(m, -1);
export const nextMonth = m => shiftMonth(m, 1);
// qator turiga mos kanallar: OP-02 (naqd tushum topshirildi) — faqat «cit»; OP-03 — qolgan faol kanallar
export function chOptions(channels, article) {
  return (channels || []).filter(c => article === 'OP-02' ? c.id === 'cit' : c.id !== 'cit' && c.active !== false);
}
export function settlePayload(line, f) {
  const s = line && line.settlement, p = { lineId: line.id };
  if (s) p.rev = s.rev;
  if (f.remove) return Object.assign(p, { remove: true });
  p.channel = String(f.channel || '');
  p.feeMode = f.feeMode === 'separate' ? 'separate' : 'net';
  // audit 2026-12-15 (F6): bankka topshirilgan naqd (cit) komissiyasiz — yalpi = bank qatori summasi (server ham rad etadi: fin:ch_cit_fee)
  p.gross = p.feeMode === 'separate' || p.channel === 'cit' ? num(line.amount) : r2(f.gross);
  if (isDay(f.periodFrom) || isDay(f.periodTo)) { p.periodFrom = f.periodFrom || null; p.periodTo = f.periodTo || null; }
  const n = String(f.note || '').trim(); if (n) p.note = n;
  if (f.src === 'guess') p.src = 'auto';
  return p;
}
// Oyni yopish nega mumkin emas (bo'sh satr — mumkin). st — fin_ch_state, ch — st.channels elementi.
export function closeBlock(st, ch) {
  if (!st || !ch) return 'ma’lumot yo‘q';
  if (!st.canClose) return 'oyni buxgalter yoki Direktor yopadi';
  if (ch.calc && ch.calc.before) return 'kanal hisobi bu oydan keyin boshlanadi';
  if (ch.close) return 'oy yopilgan';
  if (!st.monthOver) return 'oy hali tugamagan';
  if (!ch.prevClosed) return 'oldingi oy yopilmagan';
  if (num(st.bankOpen)) return `oyning ${num(st.bankOpen)} ta bank kirim qatori tasdiqlanmagan`;
  const u = ch.id === 'cit' ? num(st.unsettledCit) : num(st.unsettled);
  if (u) return `${u} ta bank qatorining kanali va yalpi summasi kiritilmagan`;
  return '';
}
export function guessText(g) {
  if (!g || !g.channel) return 'kanal aniqlanmadi';
  if (g.gross == null) return 'faqat kanal aniqlandi — yalpi summani kiriting';
  const per = g.periodFrom ? (g.periodFrom === g.periodTo ? dm(g.periodFrom) : dm(g.periodFrom) + '–' + dm(g.periodTo)) : '';
  if (g.how === 'ko2') return `KO-2 orderi (${per}) bo‘yicha`;
  if (g.how === 'equal') return 'summa teng (komissiyasiz)';
  if (g.how === 'rate') return `kutilgan stavka bo‘yicha (${pct(g.rate)}), davr topilmadi`;
  return `${per} to‘lovlari, ${pct(g.rate)}`;
}

// ---------------------------------------------------------------- oyna
export async function openTransit(ctx, o) {
  C = ctx; O = o || {};
  M = monthStart(O.month || prevMonth(monthStart(O.today || new Date().toISOString().slice(0, 10))));
  await drawMonth();
}
const head = t => `<div class="modal-h"><h3>${t}</h3><button class="x" id="m-x">×</button></div>`;
function loading(t) { $('#modal').innerHTML = `${head(t)}<div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`; C.openModal('wide'); $('#m-x').onclick = C.closeModal; }
function fail(e) { const b = $('#modal').querySelector('.modal-b'); if (b) b.innerHTML = `<div class="empty">Ma’lumot yuklanmadi: ${esc(errText(e))}</div>`; }

async function drawMonth() {
  loading('🚚 Yo‘ldagi pul (5710)');
  try { ST = await C.rpc('fin_ch_state', { p_month: M }); } catch (e) { fail(e); return; }
  const chs = ST.channels || [];
  const warn = [];
  if (num(ST.bankOpen)) warn.push(`Bu oyda ${num(ST.bankOpen)} ta bank kirim qatori hali tasdiqlanmagan (bank ko‘chirmasi → qatorlar va tasnif).`);
  if (num(ST.unsettled) + num(ST.unsettledCit)) warn.push(`${num(ST.unsettled) + num(ST.unsettledCit)} ta bank qatorining kanali va yalpi summasi kiritilmagan.`);
  const rows = chs.map(c => { const k = c.calc || {}, blk = closeBlock(ST, c);
    if (k.before) return `<tr><td data-label="Kanal"><b>${esc(c.name)}</b></td><td colspan="6" class="small muted">hisob ${esc(monthLabel(c.startMonth))} dan boshlanadi</td><td></td></tr>`;
    return `<tr><td data-label="Kanal"><b>${esc(c.name)}</b>${c.active === false ? ' ' + chip('nofaol', '#667085', '#F2F4F7') : ''}${c.rates ? `<div class="small muted">stavka: ${esc(String(c.rates).replace(/;/g, ' yoki ').replace(/\./g, ','))} %</div>` : ''}</td>
      <td data-label="Kirish" style="text-align:right;white-space:nowrap">${esc(som(k.opening))}</td>
      <td data-label="To‘lovlar" style="text-align:right;white-space:nowrap">${esc(som(k.debit))}</td>
      <td data-label="Bankdan" style="text-align:right;white-space:nowrap">${esc(som(k.credit))}${num(k.fee) ? `<div class="small muted">komissiya ${esc(som(k.fee))}</div>` : ''}</td>
      <td data-label="Chiqish" style="text-align:right;white-space:nowrap"><b>${esc(som(k.closing))}</b>${k.negative ? `<div class="small" style="color:#B42318">manfiy</div>` : ''}</td>
      <td data-label="Yo‘lda / eskirgan" style="text-align:right;white-space:nowrap">${esc(som(k.recent))}${num(k.stale) ? `<div class="small" style="color:#B54708">eskirgan ${esc(som(k.stale))}</div>` : ''}</td>
      <td data-label="Holat">${c.close ? chip('yopilgan', '#067647', '#ECFDF3') + `<div class="small muted">${esc(c.close.closedByName || '')} · ${esc(tkd(c.close.closedAt))}</div>` : chip('ochiq', '#B54708', '#FEF3E2') + (blk && ST.monthOver ? `<div class="small muted">${esc(blk)}</div>` : '')}</td>
      <td data-label="" style="white-space:nowrap;text-align:right"><button class="btn ghost2" data-dt="${esc(c.id)}">Tafsilot</button>${!blk ? ` <button class="btn gold" data-cl="${esc(c.id)}">Yopish</button>` : ''}${c.close && ST.canReopen && !c.nextClosed ? ` <button class="btn ghost2" data-ro="${esc(c.id)}">Qayta ochish</button>` : ''}</td></tr>`; }).join('');
  $('#modal').innerHTML = `${head('🚚 Yo‘ldagi pul (5710)')}
    <div class="modal-b">
      <div class="small muted">Click, Uzum, Payme, QR, terminal orqali olingan va bankka topshirilgan naqd pul bank hisobiga kelguncha «yo‘lda» turadi (5710). Bank qatoriga kanal va yalpi summa yoziladi: farq — komissiya. Oy tugagach har kanal yopiladi; eskirgan qoldiq bo‘lsa — izoh bilan.</div>
      <div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap;margin-top:10px">
        <button class="btn ghost2" id="tr-prev">‹</button><input id="tr-month" type="month" value="${esc(M.slice(0, 7))}" style="${FLD};width:auto"><button class="btn ghost2" id="tr-next">›</button>
        <span class="small muted">${esc(monthLabel(M))}${ST.monthOver ? '' : ' · oy hali tugamagan'}</span>
      </div>
      ${warn.length ? `<div class="small" style="margin-top:8px;color:#B54708">${warn.map(esc).join('<br>')}</div>` : ''}
      ${num(ST.feeSeparate) ? `<div class="small muted" style="margin-top:4px">Bankda alohida chiqim qatori bo‘lgan komissiya (EX-41): ${esc(som(ST.feeSeparate))} — bu 5710 qoldig‘iga ta’sir qilmaydi.</div>` : ''}
      <div class="tablewrap" style="margin-top:10px"><table><thead><tr><th>Kanal</th><th style="text-align:right">Kirish qoldig‘i</th><th style="text-align:right">To‘lovlar</th><th style="text-align:right">Bankdan kelgan</th><th style="text-align:right">Chiqish qoldig‘i</th><th style="text-align:right">Yo‘lda</th><th>Holat</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>
      <div style="margin-top:8px;display:flex;gap:6px;flex-wrap:wrap"><button class="btn gold" id="tr-lines">Bank qatorlari: kanal va komissiya</button>${ST.canCfg ? '<button class="btn ghost2" id="tr-cfg">⚙ Kanallar sozlamasi</button>' : ''}</div>
    </div>
    <div class="modal-f">${O.back ? '<button type="button" class="btn ghost" id="tr-back">← Bank ko‘chirmasi</button>' : ''}<button type="button" class="btn ghost" id="tr-close">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#tr-close').onclick = C.closeModal;
  if ($('#tr-back')) $('#tr-back').onclick = () => O.back();
  $('#tr-prev').onclick = () => { M = prevMonth(M); drawMonth(); };
  $('#tr-next').onclick = () => { M = nextMonth(M); drawMonth(); };
  $('#tr-month').onchange = e => { const v = String(e.target.value || ''); if (/^\d{4}-\d{2}$/.test(v)) { M = v + '-01'; drawMonth(); } };
  $('#tr-lines').onclick = openLines;
  if ($('#tr-cfg')) $('#tr-cfg').onclick = openCfg;
  const byId = id => chs.find(c => c.id === id);
  $('#modal').querySelectorAll('[data-dt]').forEach(b => b.onclick = () => openDetail(byId(b.dataset.dt)));
  $('#modal').querySelectorAll('[data-cl]').forEach(b => b.onclick = () => openClose(byId(b.dataset.cl)));
  $('#modal').querySelectorAll('[data-ro]').forEach(b => b.onclick = () => openReopen(byId(b.dataset.ro)));
}

// ---------------------------------------------------------------- bank qatorlari
async function openLines() {
  loading('Bank qatorlari: kanal va komissiya');
  let L;
  try { L = await C.rpc('fin_ch_lines', { p_month: M }); } catch (e) { fail(e); return; }
  const chs = ST.channels || [];
  const ready = L.filter(l => !l.settlement && l.guess && l.guess.gross != null && l.guess.rateOk !== false).length;
  const rows = L.map(l => { const s = l.settlement, g = l.guess;
    return `<tr><td data-label="Sana" style="white-space:nowrap">${esc(dmy(l.day))}<div class="small muted">${esc(l.articleId)}${l.state !== 'done' ? ' · tasdiqlanmagan' : ''}</div></td>
      <td data-label="Summa" style="text-align:right;white-space:nowrap">${esc(som(l.amount))}</td>
      <td data-label="Tomon / mazmun">${esc(l.partyName || '')}<div class="small muted">${esc(l.purpose || '')}</div></td>
      <td data-label="Hisob-kitob">${s ? `<b>${esc(s.channelName)}</b> · yalpi ${esc(som(s.gross))}${s.feeMode === 'separate' ? ' · komissiya alohida' : ` · komissiya ${esc(som(s.fee))} (${esc(pct(s.rate))})`}${s.rateOk === false ? ' ' + chip('stavka mos emas', '#B42318', '#FEF3F2') : ''}<div class="small muted">${s.periodFrom ? (s.channel === 'cit' ? 'KO-2 kuni ' : '') + esc(dmy(s.periodFrom)) + (s.periodTo !== s.periodFrom ? ' — ' + esc(dmy(s.periodTo)) : '') + (s.channel === 'cit' ? '' : ' to‘lovlari') + ' · ' : ''}${esc(s.src === 'auto' ? 'tavsiyadan' : 'qo‘lda')}${s.note ? ' · ' + esc(s.note) : ''}</div>`
        : `<span class="small" style="color:#B54708">kiritilmagan</span><div class="small muted">tavsiya: ${esc(guessText(g))}${g && g.channel ? ' — ' + esc((chs.find(c => c.id === g.channel) || {}).name || g.channel) : ''}${g && g.gross != null ? ', yalpi ' + esc(som(g.gross)) : ''}</div>`}</td>
      <td data-label="" style="white-space:nowrap;text-align:right">${l.closed ? chip('oy yopilgan', '#067647', '#ECFDF3') : `${!s && g && g.gross != null ? `<button class="btn gold" data-ok="${esc(l.id)}">Qabul qilish</button> ` : ''}<button class="btn ghost2" data-ed="${esc(l.id)}">${s ? 'Tahrirlash' : 'Kiritish'}</button>`}</td></tr>`; }).join('');
  $('#modal').innerHTML = `${head('Bank qatorlari: kanal va komissiya — ' + esc(monthLabel(M)))}
    <div class="modal-b">
      <div class="small muted">To‘lov tizimi va bankka topshirilgan naqd bo‘yicha bank qatorlari (OP-03, OP-02). Har qatorga kanal va yalpi summa (to‘lovlar yig‘indisi) yoziladi: farq — komissiya (EX-41). Tavsiya — shu kanalning hali hisob-kitob qilinmagan kunlik tushumlari va kutilgan stavka bo‘yicha.</div>
      ${L.length ? `<div class="tablewrap" style="margin-top:10px"><table><thead><tr><th>Sana</th><th style="text-align:right">Summa</th><th>Tomon / mazmun</th><th>Hisob-kitob</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>` : '<div class="empty" style="margin-top:10px">Bu oyda bunday bank qatori yo‘q.</div>'}
      ${ready ? `<div style="margin-top:8px"><button class="btn gold" id="tl-auto">Mos tavsiyalarni qabul qilish (${ready})</button></div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="tl-back">← Oy holati</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#tl-back').onclick = drawMonth;
  const byId = id => L.find(l => l.id === id);
  if ($('#tl-auto')) $('#tl-auto').onclick = async e => { e.target.disabled = true;
    // audit 2026-12-15 (F7): server rad etgan qator butun chaqiruvni to'xtatmaydi — failed da sababi bilan qaytadi
    try { const r = await C.rpc('fin_ch_auto', { p: { month: M } }), fl = (r && r.failed) || [];
      C.toast(`${num(r.settled)} ta qabul qilindi${num(r.skipped) ? `, ${num(r.skipped)} ta qo‘lda kiritiladi` : ''}${fl.length ? ` (${fl.length} tasini server rad etdi: ${fl[0].error || fl[0].hint || ''})` : ''} ✓`, fl.length > 0); }
    catch (er) { C.toast(errText(er), true); } openLines(); };
  $('#modal').querySelectorAll('[data-ok]').forEach(b => b.onclick = async () => { const l = byId(b.dataset.ok), g = l.guess; b.disabled = true;
    try { await C.rpc('fin_ch_settle', { p: settlePayload(l, { channel: g.channel, gross: g.gross, periodFrom: g.periodFrom, periodTo: g.periodTo, src: 'guess' }) }); C.toast('Saqlandi ✓'); }
    catch (er) { if (/fin:ch_note_req/.test(String(er && er.hint))) { openSettle(l); return; } C.toast(errText(er), true); } openLines(); });
  $('#modal').querySelectorAll('[data-ed]').forEach(b => b.onclick = () => openSettle(byId(b.dataset.ed)));
}

function openSettle(l) {
  const s = l.settlement, g = l.guess || {}, chs = chOptions(ST.channels, l.articleId);
  const f0 = s ? { channel: s.channel, gross: s.gross, feeMode: s.feeMode, periodFrom: s.periodFrom, periodTo: s.periodTo, note: s.note }
               : { channel: g.channel || (chs[0] || {}).id, gross: g.gross != null ? g.gross : l.amount, feeMode: 'net', periodFrom: g.periodFrom, periodTo: g.periodTo, note: '' };
  $('#modal').innerHTML = `${head('Hisob-kitob: ' + esc(dmy(l.day)) + ', ' + esc(som(l.amount)))}
    <div class="modal-b">
      <div class="small muted">${esc(l.partyName || '')} — ${esc(l.purpose || '')}</div>
      ${lbl('Kanal', `<select id="ts-ch" style="${FLD}">${chs.map(c => opt(c.id, c.name, f0.channel)).join('')}</select>`)}
      ${lbl('Komissiya', `<select id="ts-mode" style="${FLD}">${opt('net', 'bank summadan ushlagan (yalpi − sof)', f0.feeMode)}${opt('separate', 'bankda alohida qator (EX-41) — yalpi = sof', f0.feeMode)}</select>`)}
      ${lbl('Yalpi summa <span class="muted" style="font-weight:500">— shu qator qoplaydigan to‘lovlar yig‘indisi</span>', `<input id="ts-gross" type="number" step="0.01" min="0" value="${esc(String(f0.gross == null ? '' : f0.gross))}" style="${FLD}">`)}
      <div id="ts-calc" class="small" style="margin-top:6px"></div>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:0 10px">
        ${lbl('To‘lovlar davri: dan', `<input id="ts-from" type="date" value="${esc(f0.periodFrom || '')}" max="${esc(l.day)}" style="${FLD}">`)}
        ${lbl('gacha', `<input id="ts-to" type="date" value="${esc(f0.periodTo || '')}" max="${esc(l.day)}" style="${FLD}">`)}
      </div>
      ${lbl('Izoh <span class="muted" style="font-weight:500">— stavka mos kelmasa majburiy</span>', `<textarea id="ts-note" rows="2" maxlength="500" style="${FLD}">${esc(f0.note || '')}</textarea>`)}
      <div id="ts-err" class="small" style="color:#B42318;margin-top:6px"></div>
    </div>
    <div class="modal-f">${s ? '<button type="button" class="btn ghost2" id="ts-del">Olib tashlash</button>' : ''}<button type="button" class="btn ghost" id="ts-back">Bekor qilish</button><button type="button" class="btn gold" id="ts-save">Saqlash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#ts-back').onclick = openLines;
  const calc = () => { const ch = (ST.channels || []).find(c => c.id === $('#ts-ch').value) || {}, sep = $('#ts-mode').value === 'separate' || ch.id === 'cit';
    $('#ts-gross').disabled = sep; if (sep) $('#ts-gross').value = String(l.amount);   // F6: cit — komissiyasiz
    const gr = num($('#ts-gross').value), fee = feeOf(l.amount, gr), rt = rateOf(l.amount, gr), ok = sep ? null : rateFits(rt, ch.rates, ch.rateTol);
    $('#ts-calc').innerHTML = sep ? (ch.id === 'cit' ? '<span class="muted">Bankka topshirilgan naqd komissiyasiz — yalpi summa bank qatori summasiga teng.</span>'
        : '<span class="muted">Komissiya bankda alohida qator sifatida — bu yerda 0.</span>')
      : gr < num(l.amount) ? '<span style="color:#B42318">Yalpi summa bankka kelgan summadan kam bo‘lmaydi.</span>'
      : `Komissiya: <b>${esc(som(fee))}</b> (${esc(pct(rt))})${ok === true ? ' ' + chip('stavka mos', '#067647', '#ECFDF3') : ok === false ? ' ' + chip('kutilgan ' + String(ch.rates).replace(/;/g, ' / ') + ' % emas', '#B42318', '#FEF3F2') : ''}`; };
  ['#ts-ch', '#ts-mode', '#ts-gross'].forEach(id => { $(id).oninput = calc; $(id).onchange = calc; }); calc();
  const send = async p => { $('#ts-err').textContent = '';
    try { await C.rpc('fin_ch_settle', { p }); C.toast('Saqlandi ✓'); openLines(); } catch (e) { $('#ts-err').textContent = errText(e); } };
  $('#ts-save').onclick = () => send(settlePayload(l, { channel: $('#ts-ch').value, feeMode: $('#ts-mode').value, gross: $('#ts-gross').value,
    periodFrom: $('#ts-from').value, periodTo: $('#ts-to').value, note: $('#ts-note').value }));
  if ($('#ts-del')) $('#ts-del').onclick = () => send(settlePayload(l, { remove: true }));
}

// ---------------------------------------------------------------- tafsilot va ochiq qoldiqlar
async function openDetail(ch) {
  loading(esc(ch.name) + ' — ' + esc(monthLabel(M)));
  let D;
  try { D = await C.rpc('fin_ch_detail', { p_channel: ch.id, p_month: M }); } catch (e) { fail(e); return; }
  const k = D.calc || {};
  const rows = (D.rows || []).map(r => `<tr><td data-label="Sana" style="white-space:nowrap">${esc(dmy(r.day))}</td>
      <td data-label="Harakat">${esc(KIND_LABEL[r.kind] || r.kind)}${r.kind === 'rcpt' ? ` <span class="small muted">(${esc(String(r.n))} ta)</span>` : ''}${r.label ? ` <span class="small muted">${r.kind === 'set' ? '№' : ''}${esc(r.label)}</span>` : ''}${r.settlement && r.settlement.periodFrom ? `<div class="small muted">${esc(dm(r.settlement.periodFrom))}${r.settlement.periodTo !== r.settlement.periodFrom ? '–' + esc(dm(r.settlement.periodTo)) : ''} to‘lovlari · komissiya ${esc(som(r.settlement.fee))}</div>` : ''}</td>
      <td data-label="Summa" style="text-align:right;white-space:nowrap;color:${num(r.amount) < 0 ? '#B42318' : 'inherit'}">${esc(som(r.amount))}</td>
      <td data-label="Qoldiq" style="text-align:right;white-space:nowrap">${esc(som(r.balance))}</td></tr>`).join('');
  const open = (D.open || []).map(o => `<tr><td data-label="To‘lov kuni">${o.day ? esc(dmy(o.day)) : 'boshlang‘ich qoldiq'}</td><td data-label="Ochiq" style="text-align:right;white-space:nowrap">${esc(som(o.open))}${num(o.open) !== num(o.amount) ? `<div class="small muted">${esc(som(o.amount))} dan</div>` : ''}</td><td data-label="">${o.stale ? chip('eskirgan', '#B54708', '#FEF3E2') : chip('yo‘lda', '#175CD3', '#EFF8FF')}</td></tr>`).join('');
  const hist = (D.history || []).map(h => `<div class="small">${esc(tkd(h.closedAt))} — yopildi (${esc(h.closedByName || '')}), qoldiq ${esc(som(h.closing))}${h.note ? ': ' + esc(h.note) : ''}${h.reopenedAt ? `<br><span class="muted">${esc(tkd(h.reopenedAt))} — qayta ochildi (${esc(h.reopenedByName || '')}): ${esc(h.reopenReason || '')}</span>` : ''}</div>`).join('');
  $('#modal').innerHTML = `${head(esc(ch.name) + ' — ' + esc(monthLabel(M)))}
    <div class="modal-b">
      <div class="small">Kirish qoldig‘i <b>${esc(som(k.opening))}</b> + to‘lovlar ${esc(som(k.debit))} − bankdan kelgan ${esc(som(k.credit))} = chiqish qoldig‘i <b>${esc(som(k.closing))}</b>${num(k.fee) ? ` · komissiya ${esc(som(k.fee))}` : ''}</div>
      ${rows ? `<div class="tablewrap" style="margin-top:10px;max-height:340px;overflow:auto"><table><thead><tr><th>Sana</th><th>Harakat</th><th style="text-align:right">Summa</th><th style="text-align:right">Qoldiq</th></tr></thead><tbody>${rows}</tbody></table></div>` : '<div class="empty" style="margin-top:10px">Bu oyda harakat yo‘q.</div>'}
      <div class="small" style="font-weight:700;margin-top:14px">Bankka hali kelmagan to‘lovlar (eskisidan boshlab)</div>
      ${open ? `<div class="tablewrap" style="margin-top:6px"><table><thead><tr><th>To‘lov kuni</th><th style="text-align:right">Ochiq qism</th><th></th></tr></thead><tbody>${open}</tbody></table></div><div class="small muted" style="margin-top:4px">Eskirgan — ${esc(String(ch.lagDays))} kundan ko‘p kelmagan; oyni yopishda izoh kerak.</div>` : '<div class="small muted" style="margin-top:6px">Ochiq qoldiq yo‘q ✓</div>'}
      ${hist ? `<div class="small" style="font-weight:700;margin-top:14px">Yopish tarixi</div><div style="margin-top:6px;display:flex;flex-direction:column;gap:6px">${hist}</div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="td-back">← Oy holati</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#td-back').onclick = drawMonth;
}

// ---------------------------------------------------------------- yopish / qayta ochish
function openClose(ch) {
  const k = ch.calc || {};
  $('#modal').innerHTML = `${head('Oyni yopish: ' + esc(ch.name) + ' — ' + esc(monthLabel(M)))}
    <div class="modal-b">
      <div class="small">Chiqish qoldig‘i <b>${esc(som(k.closing))}</b>: yo‘lda ${esc(som(k.recent))}${num(k.stale) ? `, eskirgan <b style="color:#B54708">${esc(som(k.stale))}</b>` : ''}. Yopilgach bu oyning hisob-kitob yozuvlari va kanal qatorlarining statiyasi o‘zgarmaydi (qayta ochish — faqat Direktor).</div>
      ${lbl(`Izoh${k.needsNote ? ' <span style="color:#B42318">— majburiy: eskirgan yoki manfiy qoldiq sababi</span>' : ''}`, `<textarea id="tc-note" rows="3" maxlength="500" style="${FLD}"></textarea>`)}
      <div id="tc-err" class="small" style="color:#B42318;margin-top:6px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="tc-back">Bekor qilish</button><button type="button" class="btn gold" id="tc-ok">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#tc-back').onclick = drawMonth;
  $('#tc-ok').onclick = async () => { $('#tc-err').textContent = '';
    try { await C.rpc('fin_ch_close', { p: { channel: ch.id, month: M, note: $('#tc-note').value.trim() } }); C.toast('Oy yopildi ✓'); drawMonth(); }
    catch (e) { $('#tc-err').textContent = errText(e); } };
}
function openReopen(ch) {
  $('#modal').innerHTML = `${head('Qayta ochish: ' + esc(ch.name) + ' — ' + esc(monthLabel(M)))}
    <div class="modal-b">
      <div class="small muted">Yopilgan oy qayta ochiladi: hisob-kitob yozuvlarini o‘zgartirish mumkin bo‘ladi, keyin oy yana yopiladi. Avvalgi yopish tarixda qoladi.</div>
      ${lbl('Sabab <span style="color:#B42318">— majburiy</span>', `<textarea id="tr-reason" rows="3" maxlength="500" style="${FLD}"></textarea>`)}
      <div id="tr-err" class="small" style="color:#B42318;margin-top:6px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="trr-back">Bekor qilish</button><button type="button" class="btn gold" id="trr-ok">Qayta ochish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#trr-back').onclick = drawMonth;
  $('#trr-ok').onclick = async () => { $('#tr-err').textContent = '';
    try { await C.rpc('fin_ch_reopen', { p: { channel: ch.id, month: M, reason: $('#tr-reason').value.trim() } }); C.toast('Qayta ochildi ✓'); drawMonth(); }
    catch (e) { $('#tr-err').textContent = errText(e); } };
}

// ---------------------------------------------------------------- kanal sozlamasi
function openCfg() {
  const chs = ST.channels || [];
  $('#modal').innerHTML = `${head('⚙ Kanallar sozlamasi')}
    <div class="modal-b">
      <div class="small muted">Bank qatori kanalga tomon STIR, hisob raqami yoki mazmundagi ibora bo‘yicha bog‘lanadi. Stavka — kutilgan komissiya foizi (bir nechta bo‘lsa «;» bilan); bardoshdan ortiq farqda izoh so‘raladi. «Yo‘lda» kunlari — to‘lov bankka kelishi kutiladigan kunlar; undan eski qoldiq eskirgan hisoblanadi.</div>
      <div class="tablewrap" style="margin-top:10px"><table><thead><tr><th>Kanal</th><th>Bog‘lanish</th><th>Stavka</th><th>Yo‘lda</th><th style="text-align:right">Boshlang‘ich qoldiq</th><th></th></tr></thead><tbody>
      ${chs.map(c => `<tr><td data-label="Kanal"><b>${esc(c.name)}</b>${c.active === false ? ' ' + chip('nofaol', '#667085', '#F2F4F7') : ''}</td>
        <td data-label="Bog‘lanish" class="small">${c.id === 'cit' ? 'OP-02 qatorlari' : esc([c.partyStir && 'STIR ' + c.partyStir, c.partyAccount && 'hisob ' + c.partyAccount, c.words && 'iboralar: ' + String(c.words).replace(/;/g, ', ')].filter(Boolean).join(' · ') || '—')}</td>
        <td data-label="Stavka" class="small">${c.rates ? esc(String(c.rates).replace(/;/g, ' / ')) + ' % ± ' + esc(String(c.rateTol)) : '—'}</td>
        <td data-label="Yo‘lda" class="small">${esc(String(c.lagDays))} kun</td>
        <td data-label="Boshlang‘ich" style="text-align:right;white-space:nowrap">${esc(som(c.openingBalance))}</td>
        <td data-label=""><button class="btn ghost2" data-ce="${esc(c.id)}">Tahrirlash</button></td></tr>`).join('')}
      </tbody></table></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="tg-back">← Oy holati</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#tg-back').onclick = drawMonth;
  $('#modal').querySelectorAll('[data-ce]').forEach(b => b.onclick = () => openCfgEdit(chs.find(c => c.id === b.dataset.ce)));
}
function openCfgEdit(c) {
  const cit = c.id === 'cit', locked = !!c.anyClose;
  $('#modal').innerHTML = `${head('⚙ ' + esc(c.name))}
    <div class="modal-b">
      ${cit ? '<div class="small muted">Bankka topshirilgan naqd — OP-02 qatorlari, komissiyasiz.</div>' : `
      ${lbl('Iboralar <span class="muted" style="font-weight:500">— mazmun yoki tomon nomida; «;» bilan, har biri kamida 3 belgi</span>', `<input id="cg-words" type="text" maxlength="1000" value="${esc(c.words || '')}" style="${FLD}">`)}
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
        ${lbl('Tomon STIR', `<input id="cg-stir" type="text" inputmode="numeric" maxlength="17" value="${esc(c.partyStir || '')}" style="${FLD}">`)}
        ${lbl('Tomon hisob raqami', `<input id="cg-acc" type="text" inputmode="numeric" maxlength="26" value="${esc(c.partyAccount || '')}" style="${FLD}">`)}
        ${lbl('Stavka, % <span class="muted" style="font-weight:500">— masalan 0.2;1</span>', `<input id="cg-rates" type="text" maxlength="60" value="${esc(c.rates || '')}" style="${FLD}">`)}
        ${lbl('Bardosh, foiz punkti', `<input id="cg-tol" type="number" step="0.01" min="0" max="1" value="${esc(String(c.rateTol))}" style="${FLD}">`)}
      </div>`}
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
        ${lbl('«Yo‘lda» kunlari', `<input id="cg-lag" type="number" step="1" min="0" max="15" value="${esc(String(c.lagDays))}" style="${FLD}">`)}
        ${lbl(`Boshlang‘ich qoldiq (${esc(monthLabel(c.startMonth))} boshiga)${locked ? ' <span class="muted" style="font-weight:500">— yopilgan oy bor</span>' : ''}`, `<input id="cg-open" type="number" step="0.01" value="${esc(String(c.openingBalance))}" style="${FLD}"${locked ? ' disabled' : ''}>`)}
      </div>
      <label class="small" style="display:flex;gap:8px;align-items:center;margin-top:10px"><input id="cg-act" type="checkbox" style="width:auto"${c.active !== false ? ' checked' : ''}> faol (yangi bank qatorlari shu kanalga bog‘lanadi)</label>
      <div id="cg-err" class="small" style="color:#B42318;margin-top:6px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="cg-back">Bekor qilish</button><button type="button" class="btn gold" id="cg-save">Saqlash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#cg-back').onclick = openCfg;
  $('#cg-save').onclick = async () => { $('#cg-err').textContent = '';
    const p = { id: c.id, rev: c.rev, lagDays: $('#cg-lag').value, active: $('#cg-act').checked };
    if (!locked) p.openingBalance = $('#cg-open').value;
    if (!cit) Object.assign(p, { words: $('#cg-words').value, partyStir: $('#cg-stir').value, partyAccount: $('#cg-acc').value, rates: $('#cg-rates').value, rateTol: $('#cg-tol').value });
    if (!cit && parseRates(p.rates) == null) { $('#cg-err').textContent = 'Stavka — sonlar, «;» bilan (masalan 0.2;1)'; return; }
    try { await C.rpc('fin_ch_cfg_save', { p }); C.toast('Saqlandi ✓'); ST = await C.rpc('fin_ch_state', { p_month: M }); openCfg(); }
    catch (e) { $('#cg-err').textContent = errText(e); } };
}
