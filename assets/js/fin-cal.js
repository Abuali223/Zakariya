// =====================================================================
// fin-cal.js — muvofiqlik taqvimi va eslatmalar (moliya ish rejasi 5-bosqich, F5.6; CL-13, CL-15, CL-21, CL-25, reja §4.12).
//   admin.html («Buxgalteriya» → «📅 Muvofiqlik taqvimi») kerak bo'lganda import() bilan yuklaydi; tugmadagi son — calBadge.
//   Server: migration/fin-compliance.sql — fin_cal_state (bandlar, davrlar, muddat va holat; {brief:true} — faqat sonlar),
//   fin_cal_mark (bajarildi / taalluqli emas (sabab bilan) / qaytarish). «Bosh kitob oyini yopish» — avtomatik (oy qulflanganda).
//   Ko'radi va belgilaydi: Direktor, Moliya menejeri, buxgalter. Yangi CSS yo'q (oynada).
//   Kirish:  openCal(ctx, o) — o: { today }
//            Sof funksiyalar (fin-cal.test.mjs): calStatusLabel, calPeriodLabel, calRows, calSummary, calBadge, CAL_STATUS.
// =====================================================================

let C = null, O = {}, S = null, FLT = 'open';

export const CAL_STATUS = {
  overdue: 'Muddati o‘tgan', soon: 'Yaqin', upcoming: 'Kelgusi', done: 'Bajarildi', skip: 'Taalluqli emas',
};
const CHIP = { overdue: ['#991b1b', '#fee2e2'], soon: ['#92400e', '#fef3c7'], upcoming: ['#334155', '#f1f5f9'], done: ['#166534', '#dcfce7'], skip: ['#475569', '#e2e8f0'] };
const ORDER = { overdue: 0, soon: 1, upcoming: 2, done: 3, skip: 4 };
const MON = ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentabr', 'oktabr', 'noyabr', 'dekabr'];
const ERR = {
  'fin:cal_rights': 'Taqvim faqat Direktor, Moliya menejeri va buxgalter uchun',
  'fin:cal_item': 'Taqvimda bunday band yo‘q',
  'fin:cal_auto': 'Bu band holati tizimdan olinadi: oy qulflanganda bajarilgan bo‘ladi',
  'fin:cal_reason': 'Sabab kamida 5 belgi bo‘lsin',
  'fin:cal_period': 'Davr bu bandga mos emas',
  'fin:cal_future': 'Bu davr hali uzoqda',
  'fin:bad_input': 'Ma’lumot noto‘g‘ri',
};
const $ = s => C.$(s);
const esc = s => C.esc(s);
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const errText = e => ERR[String((e && e.hint) || '')] || String((e && (e.message || e.code)) || e || 'xato');
const dayDiff = (a, b) => Math.round((Date.parse(a + 'T00:00:00Z') - Date.parse(b + 'T00:00:00Z')) / 86400000);

// ---------------------------------------------------------------- sof funksiyalar
export function calStatusLabel(st) { return CAL_STATUS[st] || String(st || ''); }

// «2027-02» → «fevral 2027», «2027-Q1» → «2027, 1-chorak», «2027» → «2027-yil».
export function calPeriodLabel(p) {
  const s = String(p || '');
  let m = s.match(/^(\d{4})-(0[1-9]|1[0-2])$/); if (m) return `${MON[Number(m[2]) - 1]} ${m[1]}`;
  m = s.match(/^(\d{4})-Q([1-4])$/); if (m) return `${m[1]}, ${m[2]}-chorak`;
  return /^\d{4}$/.test(s) ? `${s}-yil` : s;
}

// Holat matni muddat bilan: «3 kun o'tdi», «bugun», «ertaga», «5 kun qoldi».
function dueText(due, today, st) {
  if (st === 'done' || st === 'skip' || !due || !today) return '';
  const d = dayDiff(due, today);
  return d < 0 ? `${-d} kun o‘tdi` : d === 0 ? 'bugun' : d === 1 ? 'ertaga' : `${d} kun qoldi`;
}

// Server javobi → tekis qatorlar (band × davr). f: 'open' (bajarilmaganlar, standart), 'all', 'overdue'.
//   Tartib: muddati o'tgan, yaqin, kelgusi, keyin bajarilgan; har birining ichida muddat bo'yicha.
export function calRows(s, f = 'open') {
  const today = (s && s.today) || '';
  const out = [];
  for (const it of (s && s.items) || []) {
    for (const o of it.occ || []) {
      const st = o.status;
      if (f === 'open' && (st === 'done' || st === 'skip')) continue;
      if (f === 'overdue' && st !== 'overdue') continue;
      out.push({ code: it.code, title: it.title || it.code, rule: it.rule || '', source: it.source || '', legal: !!it.legal, auto: !!it.auto,
        period: o.period, periodLabel: calPeriodLabel(o.period), due: o.due, status: st, statusLabel: calStatusLabel(st),
        dueText: dueText(o.due, today, st), note: o.note || '', by: o.by || '', at: o.at || '', canMark: !!o.canMark, autoDone: !!o.auto });
    }
  }
  out.sort((a, b) => (ORDER[a.status] ?? 9) - (ORDER[b.status] ?? 9) || (a.status === 'done' || a.status === 'skip'
    ? String(b.due).localeCompare(String(a.due)) : String(a.due).localeCompare(String(b.due))) || a.code.localeCompare(b.code));
  return out;
}

// Yuqoridagi qisqa xulosa.
export function calSummary(s) {
  const over = Number(s && s.overdue) || 0, soon = Number(s && s.soon) || 0, days = Number(s && s.soonDays) || 7;
  if (!over && !soon) return { tone: 'ok', text: `Muddati o‘tgan ish yo‘q, keyingi ${days} kunda ham muddat yo‘q` };
  const parts = [];
  if (over) parts.push(`${over} ta ishning muddati o‘tgan`);
  if (soon) parts.push(`${soon} ta ishning muddati ${days} kun ichida`);
  return { tone: over ? 'bad' : 'warn', text: parts.join(', ') };
}

// Tugmadagi belgi (qisqa so'rov javobi): muddati o'tgan bo'lsa — qizil son, yaqin bo'lsa — sariq, aks holda bo'sh.
export function calBadge(b) {
  const over = Number(b && b.overdue) || 0, soon = Number(b && b.soon) || 0;
  if (over) return { n: over, tone: 'bad', title: `${over} ta muddati o‘tgan` + (soon ? `, ${soon} ta yaqin` : '') };
  if (soon) return { n: soon, tone: 'warn', title: `${soon} ta muddati yaqin` };
  return null;
}

// ---------------------------------------------------------------- oyna
export async function openCal(ctx, o) {
  C = ctx; O = o || {};
  $('#modal').innerHTML = `<div class="modal-h"><h3>📅 Muvofiqlik taqvimi</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  await load();
}
async function load() {
  try { S = await C.rpc('fin_cal_state', { p: {} }); }
  catch (e) { $('#modal .modal-b').innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  if (typeof O.onChange === 'function') { try { O.onChange({ overdue: S.overdue, soon: S.soon }); } catch (_) { /* belgi — ixtiyoriy */ } }
  draw();
}
function chip(st) { const [fg, bg] = CHIP[st] || CHIP.upcoming; return `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(calStatusLabel(st))}</span>`; }
function draw() {
  const sum = calSummary(S), rows = calRows(S, FLT);
  const tone = sum.tone === 'bad' ? '#991b1b' : sum.tone === 'warn' ? '#92400e' : '#166534';
  const body = rows.length ? `<div class="tablewrap"><table><thead><tr><th>Ish</th><th>Davr</th><th>Muddat</th><th>Holat</th><th></th></tr></thead><tbody>
    ${rows.map(r => `<tr><td><b>${esc(r.title)}</b>${(t => `<div class="small muted cell-hint" title="${esc(t)}">${esc(t)}</div>`)(`${r.rule}${r.source ? ' · ' + r.source : ''}${r.legal ? '' : ' · ichki muddat'}`)}</td>
      <td class="small">${esc(r.periodLabel)}</td><td class="small" style="white-space:nowrap">${esc(dmy(r.due))}${r.dueText ? `<div class="muted">${esc(r.dueText)}</div>` : ''}</td>
      <td>${chip(r.status)}${r.autoDone ? '<div class="small muted">oy qulflangan</div>' : ''}${r.by ? `<div class="small muted">${esc(r.by)}${r.at ? ' · ' + esc(dmy(String(r.at).slice(0, 10))) : ''}</div>` : ''}${r.note ? `<div class="small muted">${esc(r.note)}</div>` : ''}</td>
      <td style="white-space:nowrap">${r.auto ? '<span class="small muted">avtomatik</span>' : !r.canMark ? '' : (r.status === 'done' || r.status === 'skip')
        ? `<button type="button" class="btn ghost2" data-m="open" data-c="${esc(r.code)}" data-p="${esc(r.period)}">Qaytarish</button>`
        : `<button type="button" class="btn ghost2" data-m="done" data-c="${esc(r.code)}" data-p="${esc(r.period)}">Bajarildi</button> <button type="button" class="btn ghost2" data-m="skip" data-c="${esc(r.code)}" data-p="${esc(r.period)}">Taalluqli emas</button>`}</td></tr>`).join('')}
    </tbody></table></div>` : `<div class="empty">${FLT === 'open' ? 'Ochiq ish yo‘q' : 'Ro‘yxat bo‘sh'}</div>`;
  $('#modal').innerHTML = `<div class="modal-h"><h3>📅 Muvofiqlik taqvimi</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Qonun va ichki tartib bo‘yicha davriy ishlar: maosh soliqlari, inventarizatsiyalar, oy va yil yopish, yillik hisobot. Bajarilganini belgilang; maktabga taalluqli bo‘lmasa — sababini yozing. Bosh kitob oyi qulflanganda «oy yopish» o‘zi bajarilgan bo‘ladi.</div>
      <div style="font-weight:800;color:${tone};margin-top:8px">${esc(sum.text)}</div>
      <div style="display:flex;gap:6px;margin-top:8px" id="cal-f">${[['open', 'Ochiq'], ['overdue', 'Muddati o‘tgan'], ['all', 'Hammasi']].map(([k, n]) => `<button type="button" class="btn ${k === FLT ? 'gold' : 'ghost2'}" data-f="${k}">${n}</button>`).join('')}</div>
      <div id="cal-out" style="margin-top:10px">${body}</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#cal-f').onclick = ev => { const b = ev.target.closest('[data-f]'); if (!b) return; FLT = b.dataset.f; draw(); };
  $('#cal-out').onclick = async ev => {
    const b = ev.target.closest('[data-m]'); if (!b) return;
    const st = b.dataset.m; let note = '';
    if (st === 'skip') {
      const why = (typeof prompt === 'function') ? prompt('Nega taalluqli emas? (5–300 belgi)', '') : null;
      if (why == null) return; note = why.trim();
    } else if (st === 'done') {
      const n = (typeof prompt === 'function') ? prompt('Izoh (ixtiyoriy): masalan, dalolatnoma raqami', '') : '';
      if (n == null) return; note = n.trim();
    }
    b.disabled = true;
    try { await C.rpc('fin_cal_mark', { p: { code: b.dataset.c, period: b.dataset.p, status: st, note } }); C.toast(st === 'open' ? 'Belgi olib tashlandi' : 'Belgilandi'); }
    catch (e) { C.toast(errText(e)); b.disabled = false; return; }
    await load();
  };
}
