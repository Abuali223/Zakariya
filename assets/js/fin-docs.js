// =====================================================================
// fin-docs.js — «Hujjatlar» bo'limi: chiqarilgan hujjatlarni qayta ko'rish va chop etish (egasi, 2026-12-24; moliya reliz 66).
//   admin.html kerak bo'lganda import() bilan yuklaydi: renderDocs(ctx) — bo'lim; viewDoc(ctx, kind, id, row) — ko'rish oynasi;
//   printDocKind(ctx, kind, id, row) — chop etish (oylik vedomost kartasidan ham chaqiriladi).
//   Server: migration/doc-prints.sql — doc_register (ro'yxat), doc_print_info (ko'rish, jurnalga yozilmaydi), doc_print_mark (chop etish).
//   Asl nusxa / «NUSXA»: har hujjat chiqarilgan kunidan 3 kun (vedomost — tayyorlangan kunidan 3 ish kuni) asl nusxa, keyin «NUSXA».
//   Belgini FAQAT server sanasi qo'yadi — kompyuter soati ta'sir qilmaydi.
//   Qog'ozlar: kassa hujjatlari — fin-kassa.js docPaper, vedomost — fin-print.js payrollHtml, ma'lumotnoma — fin-cert.js certPaper,
//   maosh / avans / xarajat varaqasi — admin.html receiptHtml. Ko'rish oynasi — skriptsiz (sandbox) iframe.
//   Sof funksiyalar (fin-docs.test.mjs): KIND_LBL, docTitle, docState, docWho, receiptOf, defaultRange.
// =====================================================================

let C = null;
const F = { from: '', to: '', kind: '', q: '' };
let ROWS = [];
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const som = v => { const n = Math.round(num(v) * 100) / 100, a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : '') + ' so‘m'; };
const errText = e => String((e && (e.message || e.code)) || e || 'xato');
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;background:#fff';
const chip = (t, fg, bg) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(t)}</span>`;

// ---------------------------------------------------------------- sof funksiyalar
export const KIND_LBL = { payroll: 'Oylik maosh vedomosti', doc: 'Kassa orderlari va dalolatnomalar', book: 'Kassa kitobi varag‘i (KO-4)', count: 'Sanash dalolatnomasi', fix: 'Qayta tasnif dalolatnomasi',
  salary: 'Maosh varaqasi', advance: 'Avans varaqasi', expense: 'Xarajat varaqasi', expdoc: 'Xarajat varaqasi', cert: 'Ma’lumotnoma' };
const FORM = { KO1: 'Kirim orderi', KO2: 'Chiqim orderi', ACT: 'Dalolatnoma' };
const PRE = { KO1: 'K', KO2: 'Ch', ACT: 'D', OFS: 'O‘H', ADV: 'A' };
const MONTHS = ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentabr', 'oktabr', 'noyabr', 'dekabr'];
const monTxt = m => /^\d{4}-\d{2}/.test(String(m || '')) ? `${MONTHS[Number(m.slice(5, 7)) - 1]} ${m.slice(0, 4)}` : String(m || '');
export function docTitle(r) {
  r = r || {};
  if (r.kind === 'payroll') return `Oylik maosh vedomosti — ${monTxt(r.id)}`;
  if (r.kind === 'doc') return `${r.series === 'ADV' ? 'Avans hisoboti' : FORM[r.sub] || 'Hujjat'} ${PRE[r.series || r.sub] ? PRE[r.series || r.sub] + '-' : '№ '}${r.no || ''}`;
  if (r.kind === 'book') return `Kassa kitobi varag‘i (KO-4) — ${dmy(r.day)}`;
  if (r.kind === 'fix') return `Qayta tasnif dalolatnomasi QT-${r.no || ''}`;
  if (r.kind === 'cert') return `${r.sub === 'employer' ? 'Ish beruvchi dalolatnomasi' : 'Ota-ona ma’lumotnomasi'} ${r.no || ''}`.trim();
  return `${KIND_LBL[r.kind] || 'Hujjat'}${r.no ? ' № ' + r.no : ''}`;
}
// Holat: asl nusxa (qachongacha) yoki nusxa — ro'yxatdagi belgi.
export function docState(r) {
  const until = dmy(r && r.validUntil);
  return r && r.mode === 'copy' ? { copy: true, label: 'Nusxasi beriladi', hint: until ? `asl nusxa muddati ${until} da tugagan` : '' } : { copy: false, label: 'Asl nusxa', hint: until ? `${until} gacha` : '' };
}
export const docWho = r => [r && r.who, r && r.note].filter(Boolean).filter((x, i, a) => a.indexOf(x) === i).join(' · ');
// Maosh / avans / xarajat varaqasi (80/58 mm) — ro'yxat qatoridan
export function receiptOf(r) {
  const base = { kind: 'expense', docKind: r.kind, docId: r.id, amount: num(r.amount), date: r.day || r.issuedOn || '', period: String(r.period || r.day || '').slice(0, 7) };
  if (r.kind === 'salary') return Object.assign(base, { who: r.who || '', reason: 'Oylik maosh' });
  if (r.kind === 'advance') return Object.assign(base, { who: r.who || '', reason: 'Avans' + (r.note ? ' · ' + r.note : '') });
  if (r.kind === 'expense') return Object.assign(base, { who: '', reason: [r.who || 'Xarajat', r.note].filter(Boolean).join(' · ') });
  return Object.assign(base, { who: r.who || '', reason: r.note || 'Xarajat' });
}
// Boshlang'ich davr: oxirgi 31 kun (server ham shuni oladi)
export function defaultRange(today) {
  const t = /^\d{4}-\d{2}-\d{2}$/.test(String(today || '')) ? today : new Date(Date.now() + 5 * 3600e3).toISOString().slice(0, 10);
  return { from: new Date(Date.parse(t + 'T00:00:00Z') - 30 * 864e5).toISOString().slice(0, 10), to: t };
}

// ---------------------------------------------------------------- qog'oz (HTML)
async function payrollPaper(mon, view) {
  const [pm, wm, I, flow, refs, info] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), C.payrollInfo(mon), C.rpc('payroll_flow', { p_month: mon }),
    C.rpc('kassa_refs', {}).catch(() => null),   // HR kassa ma'lumotnomasini o'qimaydi — maktab nomi pastdagi sukut bilan
    C.rpc('doc_print_info', { p_kind: 'payroll', p_id: mon })]);
  if (I.err) throw I.err;
  if (!I.run || !(I.lines || []).length) throw new Error('Bu oy vedomosti hali tayyorlanmagan');
  // Kassir tayyorlab yubormagan (yoki tuzatishga qaytarilgan) vedomost — qoralama: imzolanmaydi, jurnalga yozilmaydi
  const issued = !!(info && info.ok), mk = !issued ? { draft: true } : view ? info : await C.rpc('doc_print_mark', { p_kind: 'payroll', p_id: mon });
  return pm.payrollHtml(I.run, I.lines, { org: (refs && refs.org) || { nameUz: 'Iqror Academy' }, signatories: (refs && refs.signatories) || [], isTest: !!C.isTest, steps: (flow && flow.steps) || [],
    mark: mk, printedBy: (info && info.byName) || '', printedAt: (mk && mk.at) || new Date().toISOString() }, wm);
}
async function paper(kind, id, row, view) {
  if (kind === 'payroll') return payrollPaper(id, view);
  if (['doc', 'book', 'count', 'fix'].includes(kind)) return (await C.finMod('fin-kassa')).docPaper(C, kind, id, view, { desk: row && row.desk, day: row && row.day });
  if (kind === 'cert') { const c = await C.rpc('fin_cert_get', { p: { id, print: !view } }); return (await C.finMod('fin-cert')).certPaper(C, c, view); }
  const mk = await C.rpc('doc_print_info', { p_kind: kind, p_id: id });
  if (!mk || mk.ok === false) throw new Error('Hujjat topilmadi');
  return (await C.receiptHtml(Object.assign(receiptOf(Object.assign({}, row, { kind, id })), { mode: mk.mode }))).html;
}
export async function printDocKind(ctx, kind, id, row) {
  C = ctx;
  // Varaqa (chek printeri) — admin.html printReceipt: belgini o'zi serverdan oladi va jurnalga yozadi
  if (['salary', 'advance', 'expense', 'expdoc'].includes(kind)) { await C.printReceipt(receiptOf(Object.assign({}, row, { kind, id }))); return; }
  C.printHTML(await paper(kind, id, row, false));
}
export async function viewDoc(ctx, kind, id, row) {
  C = ctx;
  const html = C.latinPrint(await paper(kind, id, row, true)), title = docTitle(Object.assign({ kind, id }, row || {}));
  $('#modal').innerHTML = `<div class="modal-h"><h3>${esc(title)}</h3><button class="x" id="fd-x" aria-label="Yopish">×</button></div>
    <div class="modal-b"><iframe id="fd-frame" title="${esc(title)}" sandbox="" style="width:100%;height:min(68vh,900px);border:1px solid var(--border);border-radius:10px;background:#fff"></iframe></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="fd-close">Yopish</button><button type="button" class="btn gold" id="fd-print">🖨 Chop etish</button></div>`;
  $('#fd-frame').srcdoc = html;
  C.openModal();
  $('#fd-x').onclick = C.closeModal; $('#fd-close').onclick = C.closeModal;
  $('#fd-print').onclick = async () => { const b = $('#fd-print'); b.disabled = true;
    try { await printDocKind(C, kind, id, row); } catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
    if (b.isConnected) b.disabled = false; };
}

// ---------------------------------------------------------------- bo'lim
export async function renderDocs(ctx) {
  C = ctx;
  if (!F.from) Object.assign(F, defaultRange());
  $('#view').innerHTML = `<div class="page-head"><h2>Hujjatlar</h2></div>
    <div class="card" style="padding:16px"><div class="small muted">Chiqarilgan hujjatlarni istalgan vaqtda qayta ochib ko‘rish va chop etish mumkin. Hujjat chiqarilgan kunidan 3 kun (oylik vedomosti 3 ish kuni) asl nusxa bo‘lib chiqadi, keyin qog‘ozda «NUSXA» belgisi bo‘ladi.</div>
      <form id="fd-f" style="display:flex;gap:8px;flex-wrap:wrap;align-items:flex-end;margin-top:10px">
        <label class="small" style="font-weight:700">Dan<br><input type="date" id="fd-from" value="${esc(F.from)}" style="${FLD};width:auto"></label>
        <label class="small" style="font-weight:700">Gacha<br><input type="date" id="fd-to" value="${esc(F.to)}" style="${FLD};width:auto"></label>
        <label class="small" style="font-weight:700;flex:1 1 200px">Turi<br><select id="fd-kind" style="${FLD};width:100%"><option value="">Barcha hujjatlar</option></select></label>
        <label class="small" style="font-weight:700;flex:2 1 200px">Qidirish<br><input type="search" id="fd-q" placeholder="Raqam, ism yoki izoh" value="${esc(F.q)}" style="${FLD};width:100%"></label>
        <button type="submit" class="btn gold">Ko‘rsatish</button></form>
      <div id="fd-out" style="margin-top:12px"><div class="loading">Yuklanmoqda…</div></div></div>`;
  $('#fd-f').onsubmit = ev => { ev.preventDefault(); F.from = $('#fd-from').value; F.to = $('#fd-to').value; F.kind = $('#fd-kind').value; F.q = $('#fd-q').value.trim(); load(); };
  $('#fd-out').onclick = async ev => {
    const b = ev.target.closest('[data-fdv],[data-fdp]'); if (!b) return;
    const view = b.dataset.fdv != null, r = ROWS[Number(view ? b.dataset.fdv : b.dataset.fdp)]; if (!r) return;
    b.disabled = true;
    try { await (view ? viewDoc : printDocKind)(C, r.kind, r.id, r); } catch (e) { C.toast((view ? 'Ochib' : 'Chop etib') + ' bo‘lmadi: ' + errText(e), true); }
    if (b.isConnected) b.disabled = false;
  };
  await load();
}
async function load() {
  const out = $('#fd-out'); if (!out) return;
  out.innerHTML = '<div class="loading">Yuklanmoqda…</div>';
  let g;
  try { g = await C.rpc('doc_register', { p: { from: F.from, to: F.to, kind: F.kind, q: F.q, limit: 300 } }); }
  catch (e) { if (out.isConnected) out.innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  if (!out.isConnected) return;
  ROWS = (g && g.rows) || [];
  const kinds = ((g && g.kinds) || []).filter(k => k !== 'expdoc'), sel = $('#fd-kind');
  if (sel && !F.kind) sel.innerHTML = '<option value="">Barcha hujjatlar</option>' + Object.keys(KIND_LBL).filter(k => kinds.includes(k)).map(k => `<option value="${k}">${esc(KIND_LBL[k])}</option>`).join('');
  if (!ROWS.length) { out.innerHTML = '<div class="empty">Bu davrda hujjat yo‘q</div>'; return; }
  out.innerHTML = `${num(g.total) > ROWS.length ? `<div class="small muted" style="margin-bottom:6px">${num(g.total)} ta hujjatdan ${ROWS.length} tasi ko‘rsatildi — davrni qisqartiring yoki qidiring.</div>` : ''}
    <div class="tablewrap"><table><thead><tr><th>Chiqarilgan</th><th>Hujjat</th><th>Kim / nima uchun</th><th style="text-align:right">Summa</th><th>Holat</th><th></th></tr></thead><tbody>
    ${ROWS.map((r, i) => { const s = docState(r); return `<tr><td style="white-space:nowrap">${esc(dmy(r.issuedOn))}</td><td><b>${esc(docTitle(r))}</b>${r.status === 'void' ? '<div class="small" style="color:#B42318">bekor qilingan</div>' : ''}</td>
      <td class="small" style="min-width:140px;white-space:normal">${esc(docWho(r))}</td><td style="text-align:right;white-space:nowrap">${r.amount == null ? '' : esc(som(r.amount))}</td>
      <td style="min-width:130px">${s.copy ? chip(s.label, '#B54708', '#FEF3E2') : chip(s.label, '#157347', '#E7F6EC')}<div class="small muted">${esc(s.hint)}${num(r.prints) ? `${s.hint ? ' · ' : ''}${num(r.prints)} marta chop etilgan` : ''}</div></td>
      <td class="td-actions"><div style="display:flex;flex-direction:column;gap:6px;width:max-content"><button type="button" class="btn sm ghost" data-fdv="${i}">Ko‘rish</button><button type="button" class="btn sm" data-fdp="${i}">🖨 Chop etish</button></div></td></tr>`; }).join('')}
    </tbody></table></div>`;
}
