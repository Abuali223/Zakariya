// =====================================================================
// fin-card.js — korporativ karta (5530 / 4230) (moliya ish rejasi 3-bosqich, F3.5): kartalar holati (qoldiq, to'ldirilgan, sarflangan,
//   bank komissiyasi, hisobot qilinmagan sarf va muddati o'tgani), karta tafsiloti (hisobot qilinmagan sarflar — FIFO, ish kunlarida
//   yoshi; sarf cheki bilan bog'lash va bog'lashni bekor qilish; qaytarilgan sarflar va to'ldirishlar), hisobot muddati sozlamasi.
//   Qabul mezoni: «Karta xarajat emas» — karta sarfi «hisobot kutilmoqda» (OP-06) bo'lib turadi, xarajat esa xodimning sarf chekidan
//   («Xarajatlar» → to'lov usuli «Korporativ karta») yoziladi.
//   fin-bank.js («🏦 Bank ko'chirmasi» → «💳 Korporativ karta») kerak bo'lganda import() bilan yuklaydi (server relizi 32+).
//   Server: migration/fin-card.sql — fin_card_state, fin_card_detail; bog'lash — fin_bank_line_set (fin-bank.sql); muddat — fin_org_set
//           (cardDays, faqat Direktor).
//   Faqat mavjud komponentlar (.modal-*, .btn, .chip, .tablewrap) — yangi CSS yo'q.
//   Kirish:  openCard(ctx, o) — o: { today, back }
//            Sof funksiyalar (fin-card.test.mjs): cardDaysOk, ageText, docMatches, linkPayload, unlinkPayload, cardTotals.
// =====================================================================

let C = null;
let O = {};
let ST = null;                                   // fin_card_state javobi
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;width:100%;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const errText = e => String((e && (e.message || e.code)) || e || 'xato');
const hint = e => String((e && e.hint) || '');
const som = v => { const n = Math.round(num(v) * 100) / 100, a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : '') + ' so‘m'; };
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const lbl = (t, inner, extra) => `<label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;margin-top:8px${extra || ''}">${t}${inner}</label>`;
const opt = (v, t, sel) => `<option value="${esc(v)}"${String(v) === String(sel) ? ' selected' : ''}>${esc(t)}</option>`;
const chip = (t, fg, bg) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(t)}</span>`;
const cents = v => Math.round(num(v) * 100);
const dayNo = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? Date.UTC(+s.slice(0, 4), +s.slice(5, 7) - 1, +s.slice(8, 10)) / 864e5 : NaN; };

// ---------------------------------------------------------------- sof funksiyalar
// Hisobot muddati: 1–30 ish kuni (butun son).
export const cardDaysOk = v => { const s = String(v == null ? '' : v).trim(); return /^\d{1,2}$/.test(s) && +s >= 1 && +s <= 30; };
// Sarf yoshi: «3 ish kuni», muddatdan o'tgan bo'lsa — «12 ish kuni · muddatdan 2 kun o'tgan».
export function ageText(workDays, days) {
  if (workDays == null) return '';
  const w = num(workDays), d = num(days);
  if (w <= 0) return 'bugun';
  return `${w} ish kuni` + (d > 0 && w > d ? ` · muddatdan ${w - d} kun o‘tgan` : '');
}
// Qatorga mos sarf cheklari: summa bir xil, sana qatordan ±30 kun ichida (server ham shuni tekshiradi); eng yaqin sana birinchi.
export function docMatches(line, docs) {
  if (!line || line.lineId == null) return [];
  const a = cents(line.amount), d0 = dayNo(line.day);
  return (docs || []).filter(x => cents(x.amount) === a && Math.abs(dayNo(x.day) - d0) <= 30)
    .sort((x, y) => Math.abs(dayNo(x.day) - d0) - Math.abs(dayNo(y.day) - d0) || String(x.id).localeCompare(String(y.id)));
}
// Server so'rovi: fin_bank_line_set — sarf chekini karta qatoriga bog'lash (statiya — OP-06).
export const linkPayload = (line, docId) => ({ id: line.lineId, rev: num(line.rev), articleId: 'OP-06', linkSrc: 'exp', linkId: docId });
// Bog'lashni bekor qilish: qator yana «hisobot kutilmoqda» (OP-06) bo'lib qoladi.
export const unlinkPayload = line => ({ id: line.lineId, rev: num(line.rev), articleId: 'OP-06' });
// Barcha kartalar bo'yicha jami: hisobot qilinmagan va muddati o'tgan sarflar.
export function cardTotals(cards) {
  const r = { unreported: 0, unreportedN: 0, overdueN: 0, overdueSum: 0 };
  (cards || []).forEach(c => { r.unreported += Math.max(0, num(c.unreported)); r.unreportedN += num(c.unreportedN);
    r.overdueN += num(c.overdueN); r.overdueSum += num(c.overdueSum); });
  r.unreported = Math.round(r.unreported * 100) / 100; r.overdueSum = Math.round(r.overdueSum * 100) / 100;
  return r;
}

// ---------------------------------------------------------------- oyna
export async function openCard(ctx, o) {
  C = ctx; O = o || {};
  $('#modal').innerHTML = `<div class="modal-h"><h3>💳 Korporativ karta</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  try { await reload(); } catch (e) { $('#modal').querySelector('.modal-b').innerHTML = `<div class="empty">Ma’lumot yuklanmadi: ${esc(errText(e))}</div>`; return; }
  drawHome();
}
async function reload() { ST = await C.rpc('fin_card_state', {}); }
const goBack = () => { if (O.back) O.back(); else C.closeModal(); };

function drawHome() {
  const K = ST.cards || [], T = cardTotals(K), days = num(ST.cardDays);
  const rows = K.map(c => `<tr><td data-label="Karta"><b>${esc(c.name)}</b>${c.active ? '' : ' ' + chip('nofaol', '#667085', '#F2F4F7')}<div class="small muted">${esc(c.holderName || c.holder || '')}${c.holderLeft ? ' ' + chip('ishdan ketgan', '#B42318', '#FEF3F2') : ''}</div>${c.lastDay ? `<div class="small muted">oxirgi qator: ${esc(dmy(c.lastDay))}</div>` : ''}</td>
      <td data-label="Qoldiq" style="text-align:right;white-space:nowrap">${c.balance == null ? '<span class="small muted">boshlang‘ich qoldiq kiritilmagan</span>' : esc(som(c.balance))}<div class="small muted">to‘ldirildi ${esc(som(c.topup))}</div></td>
      <td data-label="Sarflandi" style="text-align:right;white-space:nowrap">${esc(som(c.spent))}<div class="small muted">hisobot qilindi ${esc(som(c.reported))}</div>${num(c.fees) ? `<div class="small muted">komissiya ${esc(som(c.fees))}</div>` : ''}</td>
      <td data-label="Hisobot kutilmoqda" style="text-align:right;white-space:nowrap">${num(c.unreportedN) ? `<b>${esc(som(c.unreported))}</b><div class="small muted">${esc(String(c.unreportedN))} ta sarf${c.oldestWorkDays != null ? ' · eng eskisi ' + esc(ageText(c.oldestWorkDays, 0)) : ''}</div>` : num(c.unreported) < 0 ? `<span class="small">ortiqcha qaytarilgan ${esc(som(-num(c.unreported)))}</span>` : '<span class="small muted">yo‘q</span>'}${num(c.overdueN) ? `<div>${chip(`muddati o‘tgan: ${c.overdueN} ta · ${som(c.overdueSum)}`, '#B42318', '#FEF3F2')}</div>` : ''}</td>
      <td data-label="" style="text-align:right"><button class="btn ghost2" data-cd="${esc(c.id)}">Batafsil</button></td></tr>`).join('');
  $('#modal').innerHTML = `<div class="modal-h"><h3>💳 Korporativ karta</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Kartadan qilingan sarf xarajat bo‘lmaydi: u «hisobot kutilmoqda» bo‘lib turadi. Karta egasi sarf chekini «Xarajatlar»da «Korporativ karta» usuli bilan kiritadi, keyin chek shu yerda karta qatoriga bog‘lanadi. Hisobot muddati — <b>${esc(String(days))} ish kuni</b>. Kartani to‘ldirish va bank komissiyasi hisobot talab qilmaydi.</div>
      ${K.length ? `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px;margin-top:10px">Hisobot kutilmoqda: <b>${esc(som(T.unreported))}</b> (${esc(String(T.unreportedN))} ta sarf)${T.overdueN ? ` · muddati o‘tgan: <b style="color:#B42318">${esc(String(T.overdueN))} ta, ${esc(som(T.overdueSum))}</b>` : ''}</div>
        <div class="tablewrap" style="margin-top:8px"><table><thead><tr><th>Karta</th><th style="text-align:right">Qoldiq</th><th style="text-align:right">Sarflandi</th><th style="text-align:right">Hisobot kutilmoqda</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>`
        : '<div class="empty" style="margin-top:10px">Korporativ karta hali kiritilmagan. Uni «🏦 Bank ko‘chirmasi» → «＋ Hisob raqami qo‘shish» → turi «Korporativ karta» orqali kiritasiz, keyin karta ko‘chirmasini yuklaysiz.</div>'}
      ${ST.canCfg ? `<div style="display:flex;gap:8px;align-items:flex-end;flex-wrap:wrap;margin-top:12px">${lbl('Hisobot muddati <span class="muted" style="font-weight:500">— ish kunlarida, 1–30</span>', `<input id="cc-days" type="number" min="1" max="30" step="1" value="${esc(String(days))}" style="${FLD};max-width:160px">`)}<button type="button" class="btn ghost2" id="cc-save">Saqlash</button></div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="cc-back">← Orqaga</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#cc-back').onclick = goBack;
  $('#modal').querySelectorAll('[data-cd]').forEach(b => b.onclick = () => openDetail(b.dataset.cd));
  const sv = $('#cc-save');
  if (sv) sv.onclick = async () => {
    const v = $('#cc-days').value;
    if (!cardDaysOk(v)) { C.toast('Muddat — 1 dan 30 gacha ish kuni', true); return; }
    sv.disabled = true;
    try { await C.rpc('fin_org_set', { p: { cardDays: Number(v) } }); C.toast('Saqlandi ✓'); await reload(); drawHome(); }
    catch (e) { if (sv.isConnected) sv.disabled = false; C.toast('Xatolik: ' + errText(e), true); }
  };
}

async function openDetail(id) {
  $('#modal').querySelector('.modal-b').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
  let D;
  try { D = await C.rpc('fin_card_detail', { p_account: id }); }
  catch (e) { C.toast(errText(e), true); drawHome(); return; }
  drawDetail(D);
}

function drawDetail(D) {
  const days = num(D.cardDays), canLink = !!ST.canLink;
  const open = (D.open || []).filter(x => x.lineId != null), surplus = (D.open || []).find(x => x.lineId == null);
  const orow = x => { const m = docMatches(x, D.docs);
    return `<tr${x.overdue ? ' style="background:#FEF3F2"' : ''}><td data-label="Sana" style="white-space:nowrap">${esc(dmy(x.day))}</td>
      <td data-label="Tomon / maqsad">${esc(x.partyName || '')}<div class="small muted">${esc(x.purpose || '')}</div></td>
      <td data-label="Summa" style="text-align:right;white-space:nowrap">${esc(som(x.amount))}${num(x.rest) !== num(x.amount) ? `<div class="small muted">qolgani ${esc(som(x.rest))}</div>` : ''}</td>
      <td data-label="Yoshi">${x.overdue ? chip(ageText(x.workDays, days), '#B42318', '#FEF3F2') : esc(ageText(x.workDays, days))}</td>
      <td data-label="" style="text-align:right;white-space:nowrap">${canLink ? `<button class="btn ${m.length ? 'gold' : 'ghost2'}" data-lk="${esc(x.lineId)}">${m.length ? '🧾 Chek bog‘lash' : 'Chek qidirish'}</button>` : ''}</td></tr>`; };
  const rrow = x => `<tr><td data-label="Sana" style="white-space:nowrap">${esc(dmy(x.day))}</td><td data-label="Tomon">${esc(x.partyName || '')}</td>
      <td data-label="Summa" style="text-align:right;white-space:nowrap">${esc(som(x.amount))}</td><td data-label="Chek">${esc(x.docLabel || x.docId || '')}${x.docDay ? `<div class="small muted">${esc(dmy(x.docDay))}</div>` : ''}</td>
      <td data-label="" style="text-align:right">${canLink ? `<button class="btn ghost2" data-ul="${esc(x.lineId)}" title="Chekni qatordan ajratish">Bekor qilish</button>` : ''}</td></tr>`;
  const small = (L, t) => L.length ? `<div class="small" style="font-weight:700;margin-top:14px">${t}</div><div class="small" style="margin-top:4px">${L.map(x => `${esc(dmy(x.day))} — ${esc(som(x.amount))}${x.partyName ? ' · ' + esc(x.partyName) : ''}`).join('<br>')}</div>` : '';
  $('#modal').innerHTML = `<div class="modal-h"><h3>💳 ${esc(D.name)}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Karta egasi: <b>${esc(D.holderName || D.holder || '')}</b> · hisob ${esc(D.account || '')} · hisobot muddati ${esc(String(days))} ish kuni</div>
      <div class="small" style="font-weight:700;margin-top:12px">Hisobot kutilayotgan sarflar</div>
      ${open.length ? `<div class="tablewrap" style="margin-top:6px;max-height:360px;overflow:auto"><table><thead><tr><th>Sana</th><th>Tomon / maqsad</th><th style="text-align:right">Summa</th><th>Yoshi</th><th></th></tr></thead><tbody>${open.map(orow).join('')}</tbody></table></div>`
        : '<div class="empty" style="margin-top:6px">Hisobot kutilayotgan sarf yo‘q.</div>'}
      ${surplus ? `<div class="small" style="margin-top:6px;color:#B54708">Qaytarilgan sarflar hisobot kutilayotganlardan ${esc(som(-num(surplus.rest)))} ko‘p — ko‘chirmani tekshiring.</div>` : ''}
      ${(D.reported || []).length ? `<div class="small" style="font-weight:700;margin-top:14px">Hisobot qilingan (oxirgi 90 kun)</div><div class="tablewrap" style="margin-top:6px;max-height:260px;overflow:auto"><table><thead><tr><th>Sana</th><th>Tomon</th><th style="text-align:right">Summa</th><th>Sarf cheki</th><th></th></tr></thead><tbody>${D.reported.map(rrow).join('')}</tbody></table></div>` : ''}
      ${small(D.refunds || [], 'Kartaga qaytarilgan sarflar (oxirgi 90 kun)')}
      ${small(D.topups || [], 'Kartani to‘ldirish (oxirgi 90 kun)')}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="cd-back">← Orqaga</button></div>`;
  $('#m-x').onclick = C.closeModal;
  $('#cd-back').onclick = async () => { try { await reload(); } catch (_) { /* eski holat */ } drawHome(); };
  $('#modal').querySelectorAll('[data-lk]').forEach(b => b.onclick = () => { const x = open.find(y => y.lineId === b.dataset.lk); if (x) openLink(D, x); });
  $('#modal').querySelectorAll('[data-ul]').forEach(b => b.onclick = () => {
    const x = (D.reported || []).find(y => y.lineId === b.dataset.ul); if (!x) return;
    send(unlinkPayload(x), b, D.id, 'Bog‘lash bekor qilindi — sarf yana hisobot kutmoqda');
  });
}

function openLink(D, x) {
  const M = docMatches(x, D.docs);
  $('#modal').innerHTML = `<div class="modal-h"><h3>Sarf chekini bog‘lash</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>${esc(dmy(x.day))}</b> · ${esc(som(x.amount))} · ${esc(x.partyName || '')}<br><span class="muted">${esc(x.purpose || '')}</span></div>
      ${M.length ? lbl('Sarf cheki <span class="muted" style="font-weight:500">— shu summa, ±30 kun, hali bog‘lanmagan</span>', `<select id="cl-doc" style="${FLD}">${M.map(d => opt(d.id, `${d.label || d.id} · ${dmy(d.day)} · ${som(d.amount)}`, M[0].id)).join('')}</select>`)
        : `<div class="empty" style="margin-top:10px">Shu summadagi sarf cheki topilmadi. Karta egasi chekni «Xarajatlar»da to‘lov usuli «Korporativ karta» bilan, ${esc(som(x.amount))} summada kiritgach, shu yerda bog‘lanadi.</div>`}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="cl-back">← Orqaga</button>${M.length ? '<button type="button" class="btn gold" id="cl-save">Bog‘lash</button>' : ''}</div>`;
  $('#m-x').onclick = C.closeModal; $('#cl-back').onclick = () => drawDetail(D);
  const sv = $('#cl-save'); if (sv) sv.onclick = () => send(linkPayload(x, $('#cl-doc').value), sv, D.id, 'Chek bog‘landi ✓');
}

let busy = false;
async function send(p, btn, cardId, okText) {
  if (busy) return; busy = true; btn.disabled = true;
  try { await C.rpc('fin_bank_line_set', { p }); C.toast(okText); }
  catch (e) {
    if (btn.isConnected) btn.disabled = false;
    C.toast(hint(e) === 'fin:bank_line_changed' ? 'Qator shu orada o‘zgartirilgan — ro‘yxat yangilandi' : 'Xatolik: ' + errText(e), true);
    if (hint(e) !== 'fin:bank_line_changed') { busy = false; return; }
  }
  busy = false;
  await openDetail(cardId);
}
