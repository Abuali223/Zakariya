// =====================================================================
// fin-recon.js — Click / Uzum kabineti bilan kunlik solishtirish va RP-11 «Kanallar bo'yicha pul» (moliya ish rejasi 3-bosqich, F3.6).
//   Qabul mezoni: «Farqlar kunlik». Kabinetdan (Click Merchant / Uzum Bank kabineti) yuklab olingan tranzaksiyalar reyestri (CSV yoki
//   Excel) brauzerda o'qiladi: tranzaksiya ID, sana, summa, holat (muvaffaqiyatli / bekor qilingan) — serverga faqat shular va fayl xeshi
//   boradi (to'lovchi ismi, telefoni, karta raqami yuborilmaydi). Kabinet API kalitlari kerak emas.
//   Ekranlar: kanal (Click / Uzum) va oy bo'yicha kunlar (tizim, kabinet, farq, holat), kun tafsiloti (farq turlari, o'quvchi, izoh —
//   «tushuntirildi»), fayl yuklash (oldindan ko'rish → yuklash), RP-11 (oy: har kanal kunlik tushum, Click / Uzum farqi, 5710 bloki).
//   fin-bank.js («🏦 Bank ko'chirmasi» → «🔁 Click / Uzum solishtirish») kerak bo'lganda import() bilan yuklaydi (server relizi 33+).
//   Server: migration/fin-recon.sql — fin_rc_state, fin_rc_day, fin_rc_import (p.dryRun — oldindan ko'rish), fin_rc_note, fin_rp11.
//   Fayl o'qish — fin-bank.js dagi decodeBytes / splitCsv / parseNum / parseDay / normHead / readFile.
//   Faqat mavjud komponentlar (.modal-*, .btn, .chip, .tablewrap) — yangi CSS yo'q.
//   Kirish:  openRecon(ctx, o) — o: { today, back }
//            Sof funksiyalar (fin-recon.test.mjs): RC_FIELDS, detectRcHeader, stateOf, normTrans, buildRcRows, rcPeriod, rcPayload,
//            noteOk, monthRange, ISSUE_LABEL, STATUS_LABEL, dayTotals.
// =====================================================================

import { parseNum, parseDay, normHead, readFile } from './fin-bank.js';

let C = null;
let O = {};
let V = { ch: 'click', month: '' };             // tanlangan kanal va oy (YYYY-MM)
let ST = null;                                   // fin_rc_state javobi
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;width:100%;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const errText = e => String((e && (e.message || e.code)) || e || 'xato');
const som = v => { const n = Math.round(num(v) * 100) / 100, a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : '') + ' so‘m'; };
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const isDay = s => /^\d{4}-\d{2}-\d{2}$/.test(String(s || ''));
const lbl = (t, inner, extra) => `<label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;margin-top:8px${extra || ''}">${t}${inner}</label>`;
const opt = (v, t, sel) => `<option value="${esc(v)}"${String(v) === String(sel) ? ' selected' : ''}>${esc(t)}</option>`;
const chip = (t, fg, bg) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(t)}</span>`;
const tkd = ts => { try { return ts ? new Date(ts).toLocaleString('ru-RU', { timeZone: 'Asia/Tashkent', dateStyle: 'short', timeStyle: 'short' }) : ''; } catch (_) { return ''; } };
const CH_NAME = { click: 'Click', uzum: 'Uzum' };

// ---------------------------------------------------------------- sof funksiyalar
// Kabinet reyestri ustunlari (o'zbekcha, ruscha, inglizcha). Tartib muhim: aniqrog'i oldin.
export const RC_FIELDS = [
  { k: 'transId', t: 'Tranzaksiya ID', req: true, syn: ['click trans id', 'click_trans_id', 'click id', 'id транзакции', 'номер транзакции', 'транзакция id', 'id платежа',
      'номер платежа', 'transaction id', 'trans id', 'transid', 'tranzaksiya id', 'tranzaksiya raqami', 'tranzaksiya', 'id'] },
  { k: 'day', t: 'Sana', req: true, syn: ['дата оплаты', 'дата платежа', 'дата проведения', 'дата транзакции', 'дата создания', 'дата и время', 'дата', "to'lov sanasi", 'sana', 'date'] },
  { k: 'amount', t: 'Summa', req: true, syn: ['сумма платежа', 'сумма оплаты', 'сумма транзакции', 'сумма', 'amount', "to'lov summasi", 'summa'] },
  { k: 'state', t: 'Holat', syn: ['статус платежа', 'статус транзакции', 'статус', 'состояние', 'status', 'holati', 'holat'] },
];
const SKIP_RC = /комисси|komissiya|commission|к выплате|итого|merchant trans|merchant_trans|номер заказа|счет|телефон|карта|phone|card/;

// Sarlavha qatorini topish (birinchi 40 qator): tranzaksiya ID, sana va summa topilgan, eng ko'p mos ustunli qator.
export function detectRcHeader(rows) {
  let best = { row: -1, map: {}, score: 0 };
  const lim = Math.min((rows || []).length, 40);
  for (let r = 0; r < lim; r++) {
    const map = {}; let score = 0;
    (rows[r] || []).forEach((cell, c) => {
      const h = normHead(cell).replace(/[«»"]/g, '');
      if (!h || h.length > 60 || SKIP_RC.test(h)) return;
      for (const f of RC_FIELDS) {
        if (map[f.k] != null) continue;
        if (f.syn.some(s => h === s || (s.length > 3 && (h.startsWith(s + ' ') || h.endsWith(' ' + s) || h.includes(' ' + s + ' '))))) { map[f.k] = c; score++; break; }
      }
    });
    if (map.transId != null && map.day != null && map.amount != null && score > best.score) best = { row: r, map, score };
  }
  return best;
}

// Holat so'zi → ok (muvaffaqiyatli), cancel (bekor qilingan / qaytarilgan), skip (kutilmoqda, xato, rad etilgan — pul tushmagan).
//   Holat ustuni bo'lmasa (null) — ok.
const OK_RE = /^(успешн\S*|оплачен\S*|проведен\S*|выполнен\S*|подтвержден\S*|завершен\S*|success\S*|paid|confirmed|completed?|done|ok|muvaffaqiyatli|to'langan|o'tkazilgan|bajarilgan|tasdiqlangan)$/;
const CANCEL_RE = /(отмен|возврат|возвращ|сторн|reversed|reversal|refund|cancel|bekor|qaytar)/;
export function stateOf(v) {
  if (v == null) return 'ok';
  const s = normHead(v).replace(/[‘’ʻʼ`´]/g, "'");
  if (CANCEL_RE.test(s)) return 'cancel';
  if (OK_RE.test(s)) return 'ok';
  return 'skip';
}

// Tranzaksiya ID: bo'shliqsiz; Excel raqami (1234567890 yoki 1.23456789E9) — butun son matni. Noto'g'ri → ''.
export function normTrans(v) {
  let s = typeof v === 'number' ? (Number.isInteger(v) ? v.toFixed(0) : '') : String(v == null ? '' : v).replace(/[\s  ]/g, '');
  if (/^\d+\.0+$/.test(s)) s = s.replace(/\.0+$/, '');
  return /^[0-9A-Za-z_.:-]{1,64}$/.test(s) ? s : '';
}

// Qatorlar → server qatorlari. Bir ID ikki marta (to'lov va alohida bekor qilish qatori) — bitta qator, bekor qilingani ustun.
//   Manfiy summa — bekor qilish (holat ustuni bo'lmasa). Natija: { rows, skipped: [{ n, why }], merged }.
export function buildRcRows(rows, head, map) {
  const out = new Map(), skipped = []; let merged = 0;
  for (let r = head + 1; r < (rows || []).length; r++) {
    const R = rows[r] || [], n = r + 1, cell = k => (map[k] == null ? null : R[map[k]]);
    const tid = normTrans(cell('transId')), day = parseDay(cell('day')), a = parseNum(cell('amount'));
    if (!tid && day === '' && a == null) continue;
    if (!tid) { skipped.push({ n, why: 'tranzaksiya ID yo‘q' }); continue; }
    if (!day) { skipped.push({ n, why: 'sana o‘qilmadi' }); continue; }
    if (a == null || a === 0) { skipped.push({ n, why: 'summa yo‘q' }); continue; }
    let st = stateOf(map.state == null ? null : cell('state'));
    if (map.state == null && a < 0) st = 'cancel';
    if (st === 'skip') { skipped.push({ n, why: 'holat: ' + String(cell('state') || '').slice(0, 30) }); continue; }
    const row = { transId: tid, day, amount: Math.abs(a), state: st };
    const prev = out.get(tid);
    if (!prev) { out.set(tid, row); continue; }
    merged++;
    if (row.state === 'cancel') prev.state = 'cancel';
    if (row.day < prev.day) prev.day = row.day;
    if (prev.amount !== row.amount && row.state === 'ok') prev.amount = row.amount;
  }
  return { rows: [...out.values()], skipped, merged };
}

// Davr: fayldagi eng kichik va eng katta sana (foydalanuvchi kengaytirishi mumkin).
export function rcPeriod(rows) {
  let from = '', to = '';
  (rows || []).forEach(r => { if (!from || r.day < from) from = r.day; if (!to || r.day > to) to = r.day; });
  return { from, to };
}

export const rcPayload = f => ({ channel: f.channel, fileName: String(f.fileName || '').slice(0, 255), fileHash: f.fileHash,
  periodFrom: f.periodFrom || null, periodTo: f.periodTo || null, rows: (f.rows || []).map(r => ({ transId: r.transId, day: r.day, amount: r.amount, state: r.state })),
  dryRun: !!f.dryRun });

// Izoh: bo'sh (o'chirish) yoki kamida 5 belgi, ko'pi bilan 500.
export const noteOk = s => { const t = String(s == null ? '' : s).replace(/\s+/g, ' ').trim(); return t === '' || (t.length >= 5 && t.length <= 500); };

// Oy (YYYY-MM) → davr; bugungi oy bo'lsa — bugungacha.
export function monthRange(month, today) {
  const m = /^(\d{4})-(\d{2})$/.exec(String(month || '')); if (!m) return null;
  const y = +m[1], mo = +m[2], last = new Date(Date.UTC(y, mo, 0)).getUTCDate();
  const from = `${m[1]}-${m[2]}-01`; let to = `${m[1]}-${m[2]}-${String(last).padStart(2, '0')}`;
  if (isDay(today) && today < to) to = today;
  return from > to ? null : { from, to };
}

export const ISSUE_LABEL = { missing_sys: 'tizimda yo‘q', missing_cab: 'kabinetda yo‘q', amount: 'summa boshqa', day: 'kuni boshqa', status: 'holati boshqa',
  manual: 'qo‘lda kiritilgan — summa va kun bo‘yicha mos' };
export const STATUS_LABEL = { ok: 'mos', diff: 'farq bor', explained: 'tushuntirilgan', nodata: 'kabinet ma’lumoti yo‘q' };

// Kunlar bo'yicha jami (ekran sarlavhasi uchun).
export function dayTotals(days, today) {
  const r = { ok: 0, diff: 0, explained: 0, nodata: 0, sys: 0, cab: 0 };
  (days || []).forEach(d => { if (d.status in r && !(d.status === 'nodata' && isDay(today) && d.day >= today)) r[d.status]++;
    r.sys += num(d.sys); if (d.covered) r.cab += num(d.cab); });
  r.sys = Math.round(r.sys * 100) / 100; r.cab = Math.round(r.cab * 100) / 100;
  return r;
}

// ---------------------------------------------------------------- oyna
const stChip = s => s === 'ok' ? chip('mos ✓', '#067647', '#ECFDF3') : s === 'diff' ? chip('farq bor', '#B42318', '#FEF3F2')
  : s === 'explained' ? chip('tushuntirilgan', '#175CD3', '#EFF8FF') : chip('ma’lumot yo‘q', '#667085', '#F2F4F7');

export async function openRecon(ctx, o) {
  C = ctx; O = o || {};
  if (!V.month) V.month = String(O.today || new Date().toISOString().slice(0, 10)).slice(0, 7);
  $('#modal').innerHTML = `<div class="modal-h"><h3>🔁 Click / Uzum solishtirish</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  await showHome();
}
const goBack = () => { if (O.back) O.back(); else C.closeModal(); };
async function reload() {
  const R = monthRange(V.month, O.today); if (!R) throw new Error('Oy noto‘g‘ri');
  ST = await C.rpc('fin_rc_state', { p_channel: V.ch, p_from: R.from, p_to: R.to });
}
async function showHome() {
  try { await reload(); } catch (e) { $('#modal').querySelector('.modal-b').innerHTML = `<div class="empty">Ma’lumot yuklanmadi: ${esc(errText(e))}</div>`; return; }
  drawHome();
}

function drawHome() {
  const D = (ST.days || []).slice().reverse(), T = dayTotals(ST.days, ST.today), I = ST.imports || [];
  const rows = D.map(d => `<tr${d.status === 'diff' ? ' style="background:#FEF3F2"' : ''}><td data-label="Kun" style="white-space:nowrap">${esc(dmy(d.day))}</td>
      <td data-label="Tizim" style="text-align:right;white-space:nowrap">${esc(som(d.sys))}<div class="small muted">${esc(String(num(d.sysN)))} ta</div></td>
      <td data-label="Kabinet" style="text-align:right;white-space:nowrap">${d.covered ? `${esc(som(d.cab))}<div class="small muted">${esc(String(num(d.cabN)))} ta</div>` : '<span class="small muted">—</span>'}</td>
      <td data-label="Farq" style="text-align:right;white-space:nowrap">${d.covered && num(d.diff) ? `<b style="color:#B42318">${esc(som(d.diff))}</b>` : d.covered ? '0' : ''}${num(d.issues) ? `<div class="small muted">${esc(String(d.issues))} ta tranzaksiya</div>` : ''}</td>
      <td data-label="Holat">${stChip(d.status)}${d.note ? `<div class="small muted">${esc(d.note)}</div>` : ''}</td>
      <td data-label="" style="text-align:right">${d.covered ? `<button class="btn ghost2" data-dy="${esc(d.day)}">Tafsilot</button>` : ''}</td></tr>`).join('');
  const imps = I.slice(0, 10).map(i => `<tr><td data-label="Yuklandi" style="white-space:nowrap">${esc(tkd(i.createdAt))}<div class="small muted">${esc(i.createdByName || '')}</div></td>
      <td data-label="Fayl">${esc(i.fileName || '')}</td><td data-label="Davr" style="white-space:nowrap">${esc(dmy(i.periodFrom))} — ${esc(dmy(i.periodTo))}</td>
      <td data-label="Qatorlar">${esc(String(i.rowsTotal))} ta: ${esc(String(i.rowsNew))} yangi${i.rowsChanged ? ` · ${esc(String(i.rowsChanged))} o‘zgargan` : ''}${i.rowsSame ? ` · ${esc(String(i.rowsSame))} o‘zgarishsiz` : ''}</td></tr>`).join('');
  $('#modal').innerHTML = `<div class="modal-h"><h3>🔁 Click / Uzum solishtirish</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Har kuni ${esc(CH_NAME[V.ch])} kabinetidan tranzaksiyalar reyestrini (CSV yoki Excel) yuklab oling va shu yerga yuklang. Tizimdagi to‘lovlar kabinet bilan tranzaksiya raqami bo‘yicha solishtiriladi; farq bo‘lgan kunda sababini toping yoki izoh yozing.</div>
      <div style="display:flex;gap:8px;align-items:flex-end;flex-wrap:wrap;margin-top:10px">
        <div style="display:flex;gap:6px">${['click', 'uzum'].map(c => `<button type="button" class="btn ${c === V.ch ? 'gold' : 'ghost2'}" data-ch="${c}">${esc(CH_NAME[c])}</button>`).join('')}</div>
        ${lbl('Oy', `<input id="rc-month" type="month" value="${esc(V.month)}" style="${FLD};max-width:180px">`, ';margin-top:0')}
        <button type="button" class="btn gold" id="rc-up">⬆ Kabinet faylini yuklash</button>
        <button type="button" class="btn ghost2" id="rc-rp">📊 RP-11 kanallar bo‘yicha pul</button>
      </div>
      <div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px;margin-top:10px">
        ${T.diff ? `<b style="color:#B42318">${esc(String(T.diff))} kunda tushuntirilmagan farq</b>` : '<b>Tushuntirilmagan farq yo‘q</b>'} · mos: ${esc(String(T.ok))} kun${T.explained ? ` · tushuntirilgan: ${esc(String(T.explained))} kun` : ''}${T.nodata ? ` · <span style="color:#B54708">kabinet ma’lumoti yo‘q: ${esc(String(T.nodata))} kun</span>` : ''}
        <br>Tizimda tushum: <b>${esc(som(T.sys))}</b>${ST.lastCovered ? ` · kabinet fayllari ${esc(dmy(ST.lastCovered))} gacha` : ' · kabinet fayli hali yuklanmagan'}</div>
      ${rows ? `<div class="tablewrap" style="margin-top:8px;max-height:420px;overflow:auto"><table><thead><tr><th>Kun</th><th style="text-align:right">Tizim</th><th style="text-align:right">Kabinet</th><th style="text-align:right">Farq</th><th>Holat</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>`
        : '<div class="empty" style="margin-top:8px">Bu oyda kun yo‘q.</div>'}
      ${imps ? `<div class="small" style="font-weight:700;margin-top:14px">Oxirgi yuklangan fayllar (${esc(CH_NAME[V.ch])})</div><div class="tablewrap" style="margin-top:6px;max-height:240px;overflow:auto"><table><thead><tr><th>Yuklandi</th><th>Fayl</th><th>Davr</th><th>Qatorlar</th></tr></thead><tbody>${imps}</tbody></table></div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="rc-back">← Orqaga</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#rc-back').onclick = goBack;
  $('#modal').querySelectorAll('[data-ch]').forEach(b => b.onclick = () => { if (b.dataset.ch === V.ch) return; V.ch = b.dataset.ch; showHome(); });
  $('#rc-month').onchange = () => { const v = $('#rc-month').value; if (!monthRange(v, O.today)) { C.toast('Bu oy hali boshlanmagan', true); $('#rc-month').value = V.month; return; } V.month = v; showHome(); };
  $('#rc-up').onclick = openUpload;
  $('#rc-rp').onclick = () => openRp11(V.month);
  $('#modal').querySelectorAll('[data-dy]').forEach(b => b.onclick = () => openDay(b.dataset.dy));
}

async function openDay(day) {
  $('#modal').querySelector('.modal-b').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
  let D;
  try { D = await C.rpc('fin_rc_day', { p_channel: V.ch, p_day: day }); }
  catch (e) { C.toast(errText(e), true); drawHome(); return; }
  drawDay(D);
}

function drawDay(D) {
  const side = (a, d, extra) => a == null ? '<span class="small muted">—</span>' : `${esc(som(a))}<div class="small muted">${esc(dmy(d))}${extra || ''}</div>`;
  const rows = (D.items || []).map(x => `<tr><td data-label="Farq">${x.issue === 'manual' ? chip(ISSUE_LABEL.manual, '#175CD3', '#EFF8FF') : chip(ISSUE_LABEL[x.issue] || x.issue, '#B42318', '#FEF3F2')}</td>
      <td data-label="Tranzaksiya">${esc(x.transId || '—')}${x.studentName ? `<div class="small muted">${esc(x.studentName)}</div>` : ''}</td>
      <td data-label="Tizimda" style="text-align:right;white-space:nowrap">${side(x.sysAmount, x.sysDay, (x.manual ? ' · qo‘lda' : '') + (x.revDay ? ` · qaytarilgan ${esc(dmy(x.revDay))}` : ''))}</td>
      <td data-label="Kabinetda" style="text-align:right;white-space:nowrap">${side(x.cabAmount, x.cabDay, x.cabState === 'cancel' ? ' · bekor qilingan' : '')}</td></tr>`).join('');
  const real = (D.items || []).filter(x => x.issue !== 'manual').length;
  $('#modal').innerHTML = `<div class="modal-h"><h3>${esc(CH_NAME[D.channel])} · ${esc(dmy(D.day))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">Tizim: <b>${esc(som(D.sys))}</b> (${esc(String(num(D.sysN)))} ta) · kabinet: <b>${esc(som(D.cab))}</b> (${esc(String(num(D.cabN)))} ta) · farq: <b${num(D.diff) ? ' style="color:#B42318"' : ''}>${esc(som(D.diff))}</b> · ${stChip(D.status)}
        <br>Tranzaksiya raqami bo‘yicha mos kelgani: ${esc(String(num(D.matched)))} ta${real ? ` · farqli: <b>${esc(String(real))}</b> ta` : ''}</div>
      ${rows ? `<div class="tablewrap" style="margin-top:8px;max-height:360px;overflow:auto"><table><thead><tr><th>Farq</th><th>Tranzaksiya</th><th style="text-align:right">Tizimda</th><th style="text-align:right">Kabinetda</th></tr></thead><tbody>${rows}</tbody></table></div>`
        : '<div class="empty" style="margin-top:8px">Farqli tranzaksiya yo‘q.</div>'}
      <div class="small muted" style="margin-top:8px">«Tizimda yo‘q» — to‘lov kabinetda bor, lekin tizimga tushmagan (to‘lovlar ro‘yxatida qidiring). «Kabinetda yo‘q» — tizimdagi to‘lov kabinet faylida topilmadi. «Kuni boshqa» — kun chegarasida (yarim tunda) o‘tgan to‘lov, odatda keyingi kun bilan yopiladi.</div>
      ${lbl('Izoh <span class="muted" style="font-weight:500">— farq sababi (kamida 5 belgi; bo‘sh qoldirsangiz izoh o‘chadi)</span>', `<textarea id="rd-note" rows="2" maxlength="500" style="${FLD}">${esc(D.note || '')}</textarea>`)}
      ${D.noteBy ? `<div class="small muted">Izoh: ${esc(D.noteBy)}</div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="rd-back">← Orqaga</button><button type="button" class="btn gold" id="rd-save">Izohni saqlash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#rd-back').onclick = showHome;
  $('#rd-save').onclick = async () => {
    const v = $('#rd-note').value;
    if (!noteOk(v)) { C.toast('Izoh kamida 5 belgi bo‘lsin (yoki bo‘sh qoldiring)', true); return; }
    const b = $('#rd-save'); b.disabled = true;
    try { await C.rpc('fin_rc_note', { p: { channel: D.channel, day: D.day, note: v } }); C.toast(v.trim() ? 'Izoh saqlandi ✓' : 'Izoh o‘chirildi'); await openDay(D.day); }
    catch (e) { if (b.isConnected) b.disabled = false; C.toast('Xatolik: ' + errText(e), true); }
  };
}

function openUpload() {
  const S = { file: null, rows: null, hash: '', head: 0, map: {}, res: null, from: '', to: '' };
  $('#modal').innerHTML = `<div class="modal-h"><h3>⬆ ${esc(CH_NAME[V.ch])} kabineti fayli</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">${esc(CH_NAME[V.ch])} kabinetidan tranzaksiyalar reyestrini yuklab oling (CSV yoki Excel). Fayl faqat brauzerda o‘qiladi: serverga tranzaksiya raqami, sana, summa va holat boradi — to‘lovchi ismi, telefoni va karta raqami yuborilmaydi. Fayl davri — kabinetda tanlangan kunlar (to‘liq kunlar bo‘lsin).</div>
      ${lbl('Fayl', `<input id="ru-file" type="file" accept=".csv,.txt,.xlsx,.xls,.xlsm" style="${FLD}">`)}
      <div id="ru-map"></div>
      <div id="ru-res" style="margin-top:10px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="ru-back">← Orqaga</button><button type="button" class="btn ghost2" id="ru-check" disabled>Tekshirish</button><button type="button" class="btn gold" id="ru-go" disabled>Yuklash</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#ru-back').onclick = drawHome;
  const parsed = () => buildRcRows(S.rows, S.head, S.map);
  const drawMap = () => {
    const P = parsed(), okN = P.rows.filter(r => r.state === 'ok').length, okSum = P.rows.filter(r => r.state === 'ok').reduce((a, r) => a + r.amount, 0);
    const cols = (S.rows[S.head] || []).map((h, i) => ({ i, t: `${i + 1}: ${String(h).slice(0, 40) || '(bo‘sh)'}` }));
    $('#ru-map').innerHTML = `<div class="small" style="margin-top:10px;background:#eef3f1;border-radius:10px;padding:10px 12px">
        O‘qilgan tranzaksiyalar: <b>${esc(String(P.rows.length))}</b> (muvaffaqiyatli ${esc(String(okN))} ta, ${esc(som(okSum))}${P.rows.length - okN ? ` · bekor qilingan ${esc(String(P.rows.length - okN))} ta` : ''})${P.merged ? ` · bir raqamli qatorlar birlashtirildi: ${esc(String(P.merged))}` : ''}${P.skipped.length ? ` · o‘tkazib yuborildi: ${esc(String(P.skipped.length))} (${esc(P.skipped.slice(0, 3).map(s => s.n + '-qator: ' + s.why).join('; '))}${P.skipped.length > 3 ? '…' : ''})` : ''}</div>
      <details style="margin-top:8px"${S.headScore < 3 ? ' open' : ''}><summary class="small" style="cursor:pointer;font-weight:700">Ustunlar (avtomatik aniqlandi — xato bo‘lsa shu yerda tanlang)</summary>
        <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
          ${lbl('Sarlavha qatori raqami', `<input id="ru-head" type="number" min="1" max="${S.rows.length}" value="${S.head + 1}" style="${FLD}">`)}
          ${RC_FIELDS.map(f => lbl(esc(f.t) + (f.req ? '' : ' <span class="muted" style="font-weight:500">— bo‘lmasa hammasi muvaffaqiyatli</span>'), `<select data-fld="${f.k}" style="${FLD}">${opt('', '— yo‘q —', S.map[f.k] == null ? '' : S.map[f.k])}${cols.map(c => opt(c.i, c.t, S.map[f.k] == null ? '' : S.map[f.k])).join('')}</select>`)).join('')}
        </div>
      </details>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:0 10px">
        ${lbl('Davr boshi', `<input id="ru-from" type="date" value="${esc(S.from)}" style="${FLD}">`)}
        ${lbl('Davr oxiri', `<input id="ru-to" type="date" value="${esc(S.to)}" max="${esc(O.today || '')}" style="${FLD}">`)}
      </div>`;
    $('#ru-map').querySelectorAll('[data-fld]').forEach(s => s.onchange = () => { S.map[s.dataset.fld] = s.value === '' ? null : +s.value; S.res = null; resetPeriod(); drawMap(); drawRes(); });
    $('#ru-head').onchange = () => { S.head = Math.max(1, Math.min(S.rows.length, parseInt($('#ru-head').value, 10) || 1)) - 1; S.res = null; resetPeriod(); drawMap(); drawRes(); };
    $('#ru-from').onchange = () => { S.from = $('#ru-from').value; S.res = null; drawRes(); };
    $('#ru-to').onchange = () => { S.to = $('#ru-to').value; S.res = null; drawRes(); };
    $('#ru-check').disabled = !P.rows.length;
  };
  const resetPeriod = () => { const p = rcPeriod(parsed().rows); S.from = p.from; S.to = p.to; };
  const drawRes = () => {
    const R = S.res, go = $('#ru-go');
    if (!R) { $('#ru-res').innerHTML = ''; go.disabled = true; go.textContent = 'Yuklash'; return; }
    if (R.duplicate) { $('#ru-res').innerHTML = '<div class="small" style="background:#F2F4F7;border-radius:10px;padding:10px 12px">Bu fayl oldin yuklangan — hech narsa o‘zgarmaydi.</div>'; go.disabled = true; go.textContent = 'Oldin yuklangan'; return; }
    const cn = R.counts || {}, days = (R.days || []).filter(d => d.status !== 'ok');
    $('#ru-res').innerHTML = `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">
        ${esc(dmy(R.periodFrom))} — ${esc(dmy(R.periodTo))}: <b>${esc(String(cn.new))}</b> ta yangi tranzaksiya${cn.changed ? `, <b>${esc(String(cn.changed))}</b> ta o‘zgargan (masalan, keyin bekor qilingan)` : ''}${cn.same ? `, ${esc(String(cn.same))} ta oldin yuklangan` : ''}.
        <br>Yuklangandan keyin: ${num(R.diffDays) ? `<b style="color:#B42318">${esc(String(R.diffDays))} kunda farq</b>` : '<b>hamma kun mos ✓</b>'}</div>
      ${days.length ? `<div class="tablewrap" style="margin-top:8px;max-height:300px;overflow:auto"><table><thead><tr><th>Kun</th><th style="text-align:right">Tizim</th><th style="text-align:right">Kabinet</th><th style="text-align:right">Farq</th><th>Holat</th></tr></thead><tbody>${days.map(d => `<tr><td data-label="Kun">${esc(dmy(d.day))}</td><td data-label="Tizim" style="text-align:right;white-space:nowrap">${esc(som(d.sys))}</td><td data-label="Kabinet" style="text-align:right;white-space:nowrap">${esc(som(d.cab))}</td><td data-label="Farq" style="text-align:right;white-space:nowrap">${esc(som(d.diff))}${num(d.issues) ? `<div class="small muted">${esc(String(d.issues))} ta tranzaksiya</div>` : ''}</td><td data-label="Holat">${stChip(d.status)}</td></tr>`).join('')}</tbody></table></div>` : ''}`;
    go.disabled = !(num(cn.new) + num(cn.changed)); go.textContent = go.disabled ? 'Yangi tranzaksiya yo‘q' : 'Yuklash';
  };
  const send = dry => C.rpc('fin_rc_import', { p: rcPayload({ channel: V.ch, fileName: S.file.name, fileHash: S.hash, periodFrom: S.from, periodTo: S.to, rows: parsed().rows, dryRun: dry }) });
  $('#ru-file').onchange = async () => {
    const f = $('#ru-file').files && $('#ru-file').files[0]; S.res = null; drawRes(); $('#ru-map').innerHTML = '';
    if (!f) return;
    if (f.size > 15 * 1024 * 1024) { C.toast('Fayl juda katta (15 MB dan oshmasin) — davrni bo‘lib yuklang', true); return; }
    $('#ru-map').innerHTML = '<div class="loading">O‘qilmoqda…</div>';
    try { const r = await readFile(f); S.file = f; S.rows = r.rows; S.hash = r.hash; }
    catch (e) { $('#ru-map').innerHTML = ''; C.toast(errText(e), true); return; }
    if (!/^[0-9a-f]{64}$/.test(S.hash)) { $('#ru-map').innerHTML = ''; C.toast('Brauzer fayl xeshini hisoblay olmadi — sahifani https orqali oching', true); return; }
    const H = detectRcHeader(S.rows);
    if (H.row < 0) { S.head = 0; S.map = {}; S.headScore = 0; C.toast('Sarlavha qatori topilmadi — ustunlarni qo‘lda tanlang', true); }
    else { S.head = H.row; S.map = H.map; S.headScore = H.score; }
    resetPeriod(); drawMap();
  };
  $('#ru-check').onclick = async () => {
    if (!S.rows) return; const b = $('#ru-check'); b.disabled = true;
    try { S.res = await send(true); drawRes(); }
    catch (e) { S.res = null; drawRes(); C.toast(errText(e), true); }
    finally { if (b.isConnected) b.disabled = false; }
  };
  $('#ru-go').onclick = async () => {
    if (!S.res) return; const b = $('#ru-go'); b.disabled = true;
    let r;
    try { r = await send(false); }
    catch (e) { b.disabled = false; C.toast('Xatolik: ' + errText(e), true); return; }
    C.toast(r.duplicate ? 'Bu fayl oldin yuklangan' : `Yuklandi ✓ ${r.counts.new} ta yangi${r.counts.changed ? `, ${r.counts.changed} ta o‘zgargan` : ''}${num(r.diffDays) ? ` · ${r.diffDays} kunda farq` : ' · hamma kun mos'}`);
    await showHome();
  };
}

async function openRp11(month) {
  $('#modal').querySelector('.modal-b').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
  let R;
  try { R = await C.rpc('fin_rp11', { p_month: month + '-01' }); }
  catch (e) { C.toast(errText(e), true); drawHome(); return; }
  drawRp11(R);
}

function drawRp11(R) {
  const CH = R.channels || [], days = R.days || [];
  const by = CH.map(c => { const m = {}; (c.daily || []).forEach(d => { m[d.day] = d; }); return m; });
  const tot = CH.map(c => (c.daily || []).reduce((a, d) => a + num(d.sys), 0));
  const cell = (c, d) => { const x = by[c][d]; if (!x || (!num(x.sys) && !CH[c].recon)) return '<td></td>';
    const bad = x.status === 'diff', expl = x.status === 'explained';
    return `<td style="text-align:right;white-space:nowrap${bad ? ';background:#FEF3F2' : ''}">${num(x.sys) ? esc(som(x.sys)) : ''}${CH[c].recon && (bad || expl) ? `<div class="small" style="color:${bad ? '#B42318' : '#175CD3'}">farq ${esc(som(x.diff))}</div>` : ''}</td>`; };
  const grid = days.slice().reverse().map(d => `<tr><td style="white-space:nowrap">${esc(dmy(d))}</td>${CH.map((_, i) => cell(i, d)).join('')}</tr>`).join('');
  const m5 = c => { const m = c.month5710 || {}; if (m.before) return '<span class="small muted">hisob boshlanmagan</span>';
    return `<div class="small">kirish ${esc(som(m.opening))} · tushum ${esc(som(m.debit))} · bankka ${esc(som(m.credit))}${num(m.fee) ? ` · komissiya ${esc(som(m.fee))}` : ''}</div><div class="small"><b>chiqish ${esc(som(m.closing))}</b></div>`; };
  const cov = c => (c.daily || []).some(d => d.status && d.status !== 'nodata');
  const diffN = c => (c.daily || []).filter(d => d.status === 'diff').length, nod = c => (c.daily || []).filter(d => d.status === 'nodata' && d.day < R.today).length;
  $('#modal').innerHTML = `<div class="modal-h"><h3>📊 RP-11 · kanallar bo‘yicha pul · ${esc(String(R.month || '').slice(0, 7))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Har kanal bo‘yicha kunlik tushum (tizim, qaytarilgani ayirilgan), Click va Uzum uchun kabinet bilan farq, oy bo‘yicha 5710 «yo‘ldagi pul» harakati.</div>
      <div class="tablewrap" style="margin-top:10px"><table><thead><tr><th>Kanal</th><th style="text-align:right">Oy tushumi</th><th>Kabinet bilan</th><th>5710</th></tr></thead><tbody>
        ${CH.map((c, i) => `<tr><td data-label="Kanal"><b>${esc(c.name)}</b></td><td data-label="Oy tushumi" style="text-align:right;white-space:nowrap">${esc(som(tot[i]))}</td>
          <td data-label="Kabinet bilan">${c.recon ? (diffN(c) ? chip(`${diffN(c)} kunda farq`, '#B42318', '#FEF3F2') : cov(c) ? chip('farq yo‘q', '#067647', '#ECFDF3') : '') + (nod(c) ? ' ' + chip(`ma’lumot yo‘q: ${nod(c)} kun`, '#B54708', '#FEF3E2') : '') : '<span class="small muted">solishtirilmaydi</span>'}</td>
          <td data-label="5710">${m5(c)}</td></tr>`).join('')}
      </tbody></table></div>
      ${grid ? `<div class="small" style="font-weight:700;margin-top:14px">Kunlar bo‘yicha</div><div class="tablewrap" style="margin-top:6px;max-height:420px;overflow:auto"><table><thead><tr><th>Kun</th>${CH.map(c => `<th style="text-align:right">${esc(c.name)}</th>`).join('')}</tr></thead><tbody>${grid}</tbody></table></div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="rp-back">← Orqaga</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#rp-back').onclick = drawHome;
}
