// =====================================================================
// fin-regime.js — B rejimga o'tish ro'yxati (moliya ish rejasi 6-bosqich, F6.5; FD-43, FD-03).
//   admin.html («Buxgalteriya» → «🔀 Ish rejimi (A / B)») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-regime.sql — fin_regime_state() (rejim, ro'yxat, rozilik, tarix), fin_regime_save(p) (rozilik qaydi,
//   uni olib tashlash, rejimni o'tkazish). Ro'yxat: 3 toza yopilish (qayta ochilmagan oylar), shu oylardagi KO-4 imzolari,
//   buxgalterning yozma roziligi. B ga — faqat Direktor va hamma band bajarilganda; A ga qaytish — sabab bilan.
//   Kirish:  openRegime(ctx, o) — o: { today }
//            Sof funksiyalar (fin-regime.test.mjs): regimeItem, regimeHeadline, regimeConsentCheck, regimeHist, REGIME_ITEM.
// =====================================================================

let C = null, O = {}, S = null;

export const REGIME_ITEM = {
  clean3: 'Oxirgi 3 oy toza yopilgan (qulflangandan keyin qayta ochilmagan)',
  signs: 'Shu oylarning har kassa kuni varag‘i (KO-4) to‘liq imzolangan',
  consent: 'Buxgalterning yozma roziligi qayd etilgan',
};
const ERR = {
  'fin:regime_rights': 'Bu amal uchun huquq yo‘q',
  'fin:regime_date': 'Rozilik hujjati sanasi noto‘g‘ri',
  'fin:regime_doc': 'Hujjat raqami / nomi (3 belgidan) va imzolagan shaxs (3 belgidan) kerak',
  'fin:regime_note': 'Sababni yozing (5 belgidan)',
  'fin:regime_mode': 'B rejimda rozilik qaydi o‘zgarmaydi — avval A ga qayting',
  'fin:regime_not_ready': 'Ro‘yxat to‘liq bajarilmagan',
  'fin:bad_input': 'Ma’lumot noto‘g‘ri',
};
const FLD = 'padding:8px 10px;border:1px solid var(--border);border-radius:10px;font:inherit;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const errText = e => ERR[String((e && e.hint) || '')] || String((e && (e.message || e.code)) || e || 'xato');
const ask = (q, d) => (typeof prompt === 'function') ? prompt(q, d || '') : null;

// ---------------------------------------------------------------- sof funksiyalar
// Bitta band uchun izoh qatori.
export function regimeItem(it) {
  if (!it) return '';
  if (it.code === 'clean3') {
    const m = (it.months || []).join(', ');
    return it.ok ? `Bajarildi: ${m}` : `${num(it.n)} / 3 toza oy` + (m ? ` (${m})` : '') + '; qayta ochilgan oy ketma-ketlikni uzadi';
  }
  if (it.code === 'signs') {
    if (!it.checked) return '3 toza oy bo‘lgach tekshiriladi';
    const how = it.ko4Mode === 'eri' ? 'ikki ERI imzosi' : 'qog‘ozdagi ikki imzo';
    return it.ok ? `Bajarildi (${how})` : `${num(it.n)} ta kun varag‘i to‘liq imzolanmagan (${how})`;
  }
  if (it.code === 'consent') return it.ok ? 'Bajarildi' : 'Hujjat sanasi, raqami va kim imzolagani kiritilmagan';
  return '';
}
// Yuqoridagi xulosa qatori.
export function regimeHeadline(s) {
  s = s || {};
  const miss = (s.missing || []).length;
  if (s.mode === 'B') return s.broken ? 'B rejim: shart endi bajarilmayapti — A ga qaytishni ko‘rib chiqing' : 'B rejim: hamma shart bajarilgan';
  return miss ? `A rejim: B ga o‘tish uchun ${miss} ta band qoldi` : 'A rejim: ro‘yxat bajarildi, Direktor B ga o‘tkazishi mumkin';
}
// Rozilik formasi (server ham tekshiradi).
export function regimeConsentCheck(f, today) {
  f = f || {};
  const on = String(f.consentOn || ''), doc = String(f.consentDoc || '').trim(), by = String(f.consentBy || '').trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(on) || (today && on > today) || on < '2025-01-01') return { err: ERR['fin:regime_date'] };
  if (doc.length < 3 || doc.length > 200 || by.length < 3 || by.length > 120) return { err: ERR['fin:regime_doc'] };
  return { consentOn: on, consentDoc: doc, consentBy: by, note: String(f.note || '').trim().slice(0, 300) };
}
// O'zgarishlar jurnali qatori.
export function regimeHist(h) {
  const c = (h && h.changes) || {}, out = [];
  if (c.mode) out.push(`rejim ${c.mode[0] || '—'} → ${c.mode[1] || '—'}`);
  if ('consentOn' in c) out.push(c.consentOn[1] ? `rozilik ${dmy(c.consentOn[1])}` : 'rozilik olib tashlandi');
  if (c.modeNote && c.modeNote[1]) out.push(`sabab: ${c.modeNote[1]}`);
  return `${dmy(String((h && h.at) || '').slice(0, 10))} ${(h && h.byName) || ''}: ${out.join('; ') || 'o‘zgarish'}`.trim();
}

// ---------------------------------------------------------------- oyna
export async function openRegime(ctx, o) {
  C = ctx; O = o || {};
  $('#modal').innerHTML = `<div class="modal-h"><h3>🔀 Ish rejimi (A / B)</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  await load();
}
async function load() {
  try { S = await C.rpc('fin_regime_state', { p: {} }); }
  catch (e) { $('#modal .modal-b').innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  draw();
}
async function save(p) {
  try { S = await C.rpc('fin_regime_save', { p }); C.toast('Saqlandi'); } catch (e) { C.toast(errText(e)); return; }
  draw();
}
function draw() {
  const today = String(O.today || S.today || ''), cs = S.consent;
  const items = (S.checks || []).map(it => `<div style="display:flex;gap:8px;margin-top:6px"><div style="font-size:18px">${it.ok ? '✅' : '⬜'}</div>
    <div><div><b>${esc(REGIME_ITEM[it.code] || it.code)}</b></div><div class="small muted">${esc(regimeItem(it))}</div>
    ${it.code === 'signs' && (it.days || []).length ? `<div class="small" style="color:#92400e">${(it.days || []).map(d => `${esc(dmy(d.day))} (${esc(d.desk)})`).join(', ')}</div>` : ''}</div></div>`).join('');
  const consentForm = S.canConsent && S.mode !== 'B' ? `<details style="margin-top:8px"${cs ? '' : ' open'}><summary class="small"><b>${cs ? 'Rozilik qaydini yangilash' : 'Rozilikni qayd etish'}</b></summary>
      <div class="small muted" style="margin-top:4px">Qog‘oz hujjat maktabda saqlanadi; bu yerda faqat uning sanasi, raqami va kim imzolagani yoziladi.</div>
      <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:6px">
        <input id="rg-on" type="date" max="${esc(today)}" value="${esc((cs && cs.on) || '')}" style="${FLD}">
        <input id="rg-doc" placeholder="Hujjat raqami / nomi" maxlength="200" value="${esc((cs && cs.doc) || '')}" style="${FLD};flex:1 1 180px">
        <input id="rg-by" placeholder="Kim imzolagan" maxlength="120" value="${esc((cs && cs.by) || '')}" style="${FLD};flex:1 1 160px">
        <input id="rg-note" placeholder="Izoh (ixtiyoriy)" maxlength="300" style="${FLD};flex:1 1 160px">
        <button type="button" class="btn ghost2" id="rg-cs">Saqlash</button></div></details>` : '';
  const sw = S.canSwitch ? (S.mode === 'B'
    ? `<button type="button" class="btn ghost2" id="rg-a">A ga qaytish</button>`
    : `<button type="button" class="btn gold" id="rg-b"${S.ready ? '' : ' disabled title="Ro‘yxat to‘liq bajarilmagan"'}>B rejimga o‘tkazish</button>`) : '';
  $('#modal').innerHTML = `<div class="modal-h"><h3>🔀 Ish rejimi (A / B)</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">A — statutor registrlar buxgalterda, tizim boshqaruv bosh kitobi; B — 3 toza yopilish, imzolangan KO-4 va buxgalterning yozma roziligidan keyin (FD-03, FD-43). Rejim belgisi hisobotlarni o‘zgartirmaydi.</div>
      <div style="font-weight:800;margin-top:8px;${S.broken ? 'color:#991b1b' : ''}">${esc(regimeHeadline(S))}</div>
      ${S.modeInfo ? `<div class="small muted">Oxirgi o‘zgarish: ${esc(S.modeInfo.byName)}, ${esc(dmy(String(S.modeInfo.at || '').slice(0, 10)))}${S.modeInfo.note ? ` — ${esc(S.modeInfo.note)}` : ''}</div>` : ''}
      <div class="card" style="padding:10px 12px;margin-top:8px">${items}</div>
      ${cs ? `<div class="small" style="margin-top:6px">Rozilik: ${esc(cs.doc)}, ${esc(dmy(cs.on))}, imzolagan ${esc(cs.by)} (kiritgan ${esc(cs.byName)})${cs.note ? ` — ${esc(cs.note)}` : ''}${S.canSwitch && S.mode !== 'B' ? ` <button type="button" class="btn ghost2" id="rg-clr">Olib tashlash</button>` : ''}</div>` : ''}
      ${consentForm}
      ${(S.history || []).length ? `<details style="margin-top:8px"><summary class="small"><b>Tarix</b></summary>${(S.history || []).map(h => `<div class="small">${esc(regimeHist(h))}</div>`).join('')}</details>` : ''}</div>
    <div class="modal-f">${sw}<button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  if ($('#rg-cs')) $('#rg-cs').onclick = () => {
    const c = regimeConsentCheck({ consentOn: $('#rg-on').value, consentDoc: $('#rg-doc').value, consentBy: $('#rg-by').value, note: $('#rg-note').value }, today);
    if (c.err) { C.toast(c.err); return; }
    save(Object.assign({ action: 'consent' }, c));
  };
  if ($('#rg-clr')) $('#rg-clr').onclick = () => { const n = ask('Rozilik qaydini olib tashlash sababi (5 belgidan):'); if (n == null) return; save({ action: 'consent_clear', note: n.trim() }); };
  if ($('#rg-b')) $('#rg-b').onclick = () => { const n = ask('B rejimga o‘tkazish izohi (ixtiyoriy):'); if (n == null) return; save({ action: 'switch', mode: 'B', note: n.trim() }); };
  if ($('#rg-a')) $('#rg-a').onclick = () => { const n = ask('A ga qaytish sababi (5 belgidan):'); if (n == null) return; save({ action: 'switch', mode: 'A', note: n.trim() }); };
}
