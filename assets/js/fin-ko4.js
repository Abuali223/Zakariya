// =====================================================================
// fin-ko4.js — KO-4 (kassa kitobi varag'i) imzolari: qog'oz va ERI (moliya ish rejasi 6-bosqich, F6.2; FD-43, CL-05, RK-11).
//   fin-kassa.js («Kassa» → «KO-4 imzolari») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-ko4sign.sql — fin_ko4_state({month}) (oy kunlari, imzolar, usul, ERI sinov davri), fin_ko4_sign (qog'oz belgisi
//   yoki ERI PKCS#7; olib tashlash — Direktor), fin_ko4_cfg_save (usul: qog'oz / ERI; ERI ga — Direktor, 3 kun sinovdan keyin).
//   ERI: brauzerda E-IMZO orqali imzolanadi. Bu fayl E-IMZO kutubxonasini o'zi yuklamaydi: sahifa window.IQROR_EIMZO ni beradi
//   ({ listKeys() → [{id, name, serial, tin, validTo}], sign(id, text) → { pkcs7 (base64) } }). E-IMZO domen kaliti (iqroacademy.uz)
//   maktab tomonidan olinadi va repozitoriyga yozilmaydi; ulanmagan bo'lsa «ERI ulanmagan» deyiladi, qog'oz belgisi ishlaydi.
//   Kirish:  openKo4(ctx, o) — o: { today, desk }
//            Sof funksiyalar (fin-ko4.test.mjs): ko4StateLabel, ko4Summary, ko4SignLine, ko4Rows, ko4Can, ko4PilotLine, KO4_MODE, KO4_ROLE.
// =====================================================================

let C = null, O = {}, S = null, MONTH = '';

export const KO4_MODE = { paper: 'Qog‘oz: asl nusxa imzolanadi', eri: 'ERI: elektron imzo' };
export const KO4_ROLE = { cashier: 'Kassir', accountant: 'Buxgalter' };
const STATE = { done: 'imzolangan', partial: 'qisman', none: 'imzosiz', open: 'ochiq kun' };
const ERR = {
  'fin:ko4_rights': 'Bu amal uchun huquq yo‘q',
  'fin:ko4_day': 'Kun topilmadi yoki hali yopilmagan',
  'fin:ko4_hash': 'Varaq o‘zgargan — oynani yangilab qayta imzolang',
  'fin:ko4_integrity': 'Kun mazmuni izi mos emas — Direktorga xabar bering',
  'fin:ko4_same': 'Bir kishi varaqni ikki rolda imzolamaydi',
  'fin:ko4_dup': 'Bu rol varaqni allaqachon imzolagan',
  'fin:ko4_unprinted': 'Avval varaqning asl nusxasini chop eting',
  'fin:ko4_pkcs7': 'ERI imzosi noto‘g‘ri',
  'fin:ko4_payload': 'Imzo boshqa matnga qo‘yilgan',
  'fin:ko4_cert': 'Sertifikat ma’lumoti noto‘g‘ri',
  'fin:ko4_cert_expired': 'ERI sertifikati muddati o‘tgan',
  'fin:ko4_reason': 'Sabab 5–300 belgi',
  'fin:ko4_note': 'ERI ga o‘tish uchun izoh yozing',
  'fin:ko4_pilot': 'Avval kamida 3 kun varag‘ini ikkala ERI imzosi bilan yoping',
  'fin:bad_input': 'Ma’lumot noto‘g‘ri',
};
const FLD = 'padding:8px 10px;border:1px solid var(--border);border-radius:10px;font:inherit;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const errText = e => ERR[String((e && e.hint) || '')] || String((e && (e.message || e.code)) || e || 'xato');

// ---------------------------------------------------------------- sof funksiyalar
export function ko4StateLabel(st) { return STATE[st] || String(st || ''); }
export function ko4Summary(s) {
  const m = (s && s.summary) || {};
  if (!num(m.days)) return { tone: 'ok', text: 'Bu oyda yopilgan kun yo‘q' };
  const left = num(m.partial) + num(m.none);
  const stale = num(m.stale) ? `; ${num(m.stale)} ta imzo eskirgan (varaq o‘zgargan)` : '';
  return left ? { tone: 'bad', text: `${num(m.days)} kundan ${num(m.done)} tasi to‘liq imzolangan, ${left} tasi kutmoqda${stale}` }
              : { tone: 'ok', text: `${num(m.days)} kunning hammasi imzolangan${stale}` };
}
// Bitta rol imzosi qatori.
export function ko4SignLine(role, x) {
  const r = KO4_ROLE[role] || role;
  if (!x) return `${r}: imzo yo‘q`;
  const how = x.method === 'eri' ? `ERI${x.certName ? ' (' + x.certName + ')' : ''}` : 'qog‘ozda';
  return `${r}: ${how}, ${x.byName || ''}${x.stale ? ' — eskirgan' : ''}`;
}
// Kunlar: kutayotganlari birinchi, keyin sana bo'yicha.
export function ko4Rows(s) {
  const ord = { none: 0, partial: 1, done: 2 };
  return ((s && s.days) || []).map(d => ({ dayId: d.dayId, day: d.day, desk: d.desk, state: d.state, label: ko4StateLabel(d.state), printed: !!d.printed,
      version: num(d.version), replaced: num(d.replaced), payload: d.payload || '', signs: d.signs || {} }))
    .sort((a, b) => (ord[a.state] ?? 3) - (ord[b.state] ?? 3) || String(a.day).localeCompare(String(b.day)) || String(a.desk).localeCompare(String(b.desk)));
}
// Joriy foydalanuvchi shu rolda imzolay oladimi va qaysi usulda: { ok, paper, eri, why }.
export function ko4Can(s, row, role, eriReady) {
  const can = role === 'cashier' ? !!(s && s.canCashier) : !!(s && s.canAcct);
  if (!can) return { ok: false, why: 'huquq yo‘q' };
  if (row.signs && row.signs[role]) return { ok: false, why: 'imzolangan' };
  const paper = row.printed;
  return { ok: paper || !!eriReady, paper, eri: !!eriReady, why: paper || eriReady ? '' : 'avval asl nusxani chop eting yoki ERI ulang' };
}
export function ko4PilotLine(s) {
  const n = num(s && s.eriDays), need = num(s && s.eriNeed) || 3;
  if (s && s.mode === 'eri') return 'ERI usulida: qog‘oz imzosi talab qilinmaydi (qog‘oz belgisi yetarli hisoblanmaydi).';
  return n >= need ? `ERI sinovi tugadi (${n} kun) — Direktor ERI usuliga o‘tkazishi mumkin.` : `ERI sinovi: ${n} / ${need} kun ikkala ERI imzosi bilan.`;
}

// ---------------------------------------------------------------- E-IMZO (sahifa beradi)
function eimzo() { const g = (typeof window !== 'undefined') ? window.IQROR_EIMZO : null; return g && typeof g.listKeys === 'function' && typeof g.sign === 'function' ? g : null; }

// ---------------------------------------------------------------- oyna
export async function openKo4(ctx, o) {
  C = ctx; O = o || {};
  if (!MONTH) MONTH = String(O.today || '').slice(0, 7);
  $('#modal').innerHTML = `<div class="modal-h"><h3>✍️ KO-4 imzolari</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  await load();
}
async function load() {
  try { S = await C.rpc('fin_ko4_state', { p: { month: MONTH, desk: O.desk || '' } }); if (!MONTH) MONTH = S.month || '';}
  catch (e) { $('#modal .modal-b').innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  draw();
}
function draw() {
  const sum = ko4Summary(S), rows = ko4Rows(S), E = eimzo();
  const tone = sum.tone === 'bad' ? '#991b1b' : '#166534';
  const btns = (r, role) => {
    const c = ko4Can(S, r, role, !!E);
    if (!c.ok) return c.why === 'imzolangan' || c.why === 'huquq yo‘q' ? '' : `<span class="small muted">${esc(c.why)}</span>`;
    return (c.paper ? `<button type="button" class="btn ghost2" data-pp="${esc(r.dayId)}" data-role="${role}">${esc(KO4_ROLE[role])}: qog‘ozda imzoladim</button> ` : '')
      + (c.eri ? `<button type="button" class="btn ghost2" data-er="${esc(r.dayId)}" data-role="${role}">${esc(KO4_ROLE[role])}: ERI</button>` : '');
  };
  const list = rows.length ? `<div class="tablewrap"><table><thead><tr><th>Kun</th><th>Holat</th><th>Imzolar</th><th></th></tr></thead><tbody>
    ${rows.map(r => `<tr><td class="small">${esc(dmy(r.day))}<div class="muted">${esc(r.desk)}${r.version ? ` · ${r.version}-nusxa` : ''}</div></td>
      <td class="small"><b style="color:${r.state === 'done' ? '#166534' : '#991b1b'}">${esc(r.label)}</b>${r.printed ? '' : '<div class="muted">asl nusxa chop etilmagan</div>'}${r.replaced ? `<div class="muted">${r.replaced} ta eski imzo almashtirilgan</div>` : ''}</td>
      <td class="small">${['cashier', 'accountant'].map(role => `<div>${esc(ko4SignLine(role, r.signs[role]))}${S.canClear && r.signs[role] ? ` <button type="button" class="btn ghost2" data-cl="${esc(r.dayId)}" data-role="${role}">Olib tashlash</button>` : ''}</div>`).join('')}</td>
      <td style="white-space:nowrap">${btns(r, 'cashier')}${btns(r, 'accountant')}</td></tr>`).join('')}
    </tbody></table></div>` : '<div class="empty">Bu oyda yopilgan kun yo‘q</div>';
  const cfg = S.canCfg ? `<select id="k4-mode" style="${FLD}">${Object.keys(KO4_MODE).map(k => `<option value="${k}"${k === S.mode ? ' selected' : ''}>${esc(KO4_MODE[k])}</option>`).join('')}</select>`
    : `<span class="small">${esc(KO4_MODE[S.mode] || S.mode)}</span>`;
  $('#modal').innerHTML = `<div class="modal-h"><h3>✍️ KO-4 imzolari</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Har yopilgan kun varag‘ini kassir va buxgalter imzolaydi (Nizom 143). Hozir asl nusxa qog‘ozda imzolanadi va bu yerda belgilanadi; ERI ulangach, 3 kunlik sinovdan keyin Direktor ERI usuliga o‘tkazadi va qog‘oz imzosi to‘xtaydi. Kun qayta ochilsa, varaq qayta imzolanadi.</div>
      <div style="display:flex;gap:8px;align-items:center;margin-top:8px;flex-wrap:wrap"><input id="k4-m" type="month" value="${esc(MONTH)}" style="${FLD}"><button type="button" class="btn ghost2" id="k4-go">Ko‘rsatish</button><span style="flex:1"></span>${cfg}</div>
      <div style="font-weight:800;color:${tone};margin-top:8px">${esc(sum.text)}</div>
      <div class="small muted" style="margin-top:4px">${esc(ko4PilotLine(S))}${E ? '' : ' ERI hali ulanmagan (E-IMZO domen kaliti kerak).'}</div>
      <div id="k4-out" style="margin-top:10px">${list}</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#k4-go').onclick = () => { MONTH = $('#k4-m').value || MONTH; load(); };
  if ($('#k4-mode')) $('#k4-mode').onchange = async ev => {
    const mode = ev.target.value; let note = '';
    if (mode === 'eri') { const n = (typeof prompt === 'function') ? prompt('ERI ga o‘tish asosi (masalan, buyruq raqami):', '') : null; if (n == null) { draw(); return; } note = n.trim(); }
    try { await C.rpc('fin_ko4_cfg_save', { p: { mode, note } }); C.toast('Saqlandi'); } catch (e) { C.toast(errText(e)); }
    load();
  };
  $('#k4-out').onclick = async ev => {
    const pp = ev.target.closest('[data-pp]'), er = ev.target.closest('[data-er]'), cl = ev.target.closest('[data-cl]');
    const b = pp || er || cl; if (!b) return;
    const row = rows.find(r => r.dayId === (b.dataset.pp || b.dataset.er || b.dataset.cl)); if (!row) return;
    const role = b.dataset.role; const hash = String(row.payload).split('|').pop();
    let p;
    if (cl) { const v = (typeof prompt === 'function') ? prompt('Imzoni olib tashlash sababi (5–300 belgi):', '') : null; if (v == null) return; p = { dayId: row.dayId, role, clear: true, reason: v.trim() }; }
    else if (pp) { if (typeof confirm === 'function' && !confirm(`${dmy(row.day)} varag‘ining asl nusxasini qog‘ozda imzoladingizmi?`)) return; p = { dayId: row.dayId, role, method: 'paper', hash }; }
    else {
      const E2 = eimzo(); if (!E2) { C.toast('ERI ulanmagan'); return; }
      try {
        const keys = await E2.listKeys(); if (!keys || !keys.length) { C.toast('ERI kaliti topilmadi'); return; }
        const k = keys.length === 1 ? keys[0] : keys[Math.max(0, Math.min(keys.length - 1, num((typeof prompt === 'function' ? prompt(keys.map((x, i) => `${i + 1}. ${x.name}`).join('\n'), '1') : 1)) - 1))];
        const sig = await E2.sign(k.id, row.payload);
        p = { dayId: row.dayId, role, method: 'eri', hash, pkcs7: sig && sig.pkcs7, cert: { serial: k.serial, name: k.name, tin: k.tin, validTo: k.validTo } };
      } catch (e) { C.toast('ERI: ' + errText(e)); return; }
    }
    try { await C.rpc('fin_ko4_sign', { p }); C.toast('Saqlandi'); } catch (e) { C.toast(errText(e)); }
    load();
  };
}
