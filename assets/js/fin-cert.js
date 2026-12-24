// =====================================================================
// fin-cert.js — ota-ona ma'lumotnomasi (QR) va ish beruvchi dalolatnomasi (moliya ish rejasi 5-bosqich, F5.4; RP-20, FD-34).
//   admin.html («Buxgalteriya» → «📄 Ma'lumotnomalar») kerak bo'lganda import() bilan yuklaydi.
//   Server: migration/fin-cert.sql — fin_cert_preview (ko'rish, hech narsa yozmaydi), fin_cert_issue (berish: bir xil ma'lumot —
//   o'sha raqam va QR, nusxa soni oshadi; boshqacha — yangi raqam, eskisi «almashtirilgan»), fin_cert_list (jurnal), fin_cert_get
//   (qayta chop etish), fin_cert_revoke (bekor qilish, sabab bilan). QR → verify.html?c=<kalit> (verify_cert: to'lovchi va to'lovlar
//   ro'yxati ko'rsatilmaydi).
//   Imzo qatorlari bo'sh (imzo qo'yuvchilar ro'yxati — maktab ma'lumoti, G2/G5 ochiq). Yangi CSS yo'q (oynada).
//   Kirish:  openCerts(ctx, o) — o: { today }
//            Sof funksiyalar (fin-cert.test.mjs): certPeriod, certPayload, certSummary, certVerifyLink, certHtml, certFileName, CERT_KIND.
// =====================================================================

let C = null, O = {}, TAB = 'new';
const F = { kind: 'parent', sid: '', q: '', cp: '', mode: 'year', year: '', month: '', from: '', to: '', payer: '' };   // yangi hujjat shakli
const J = { year: '', kind: '', status: '', q: '' };                                                                     // jurnal filtri
let STU = [], CPS = [], PREV = null;

export const CERT_KIND = { parent: 'Ota-ona ma’lumotnomasi', employer: 'Ish beruvchi dalolatnomasi' };
const STATUS = { active: 'Amalda', replaced: 'Almashtirilgan', revoked: 'Bekor qilingan' };
const ERR = {
  'fin:cert_future': 'Davr kelajakda — bugungacha bo‘lgan davrni tanlang',
  'fin:cert_empty': 'Bu davrda to‘lov yo‘q — hujjat berilmaydi',
  'fin:cert_party': 'Tashkilot topilmadi (kontragent turi «Tashkilot» bo‘lishi kerak)',
  'fin:cert_student': 'O‘quvchi topilmadi',
  'fin:cert_inactive': 'Almashtirilgan yoki bekor qilingan hujjat chop etilmaydi',
  'fin:cert_missing': 'Hujjat topilmadi',
  'fin:bad_input': 'Ma’lumot noto‘g‘ri',
};
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;width:100%;background:#fff';
const $ = s => C.$(s);
const esc = s => C.esc(s);
const num = v => Number(v) || 0;
const isDay = s => /^\d{4}-\d{2}-\d{2}$/.test(String(s || ''));
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const som = v => { const n = Math.round(num(v) * 100) / 100, a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : '') + ' so‘m'; };
const lbl = (t, inner) => `<label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;margin-top:8px">${t}${inner}</label>`;
const opt = (v, t, sel) => `<option value="${esc(v)}"${String(v) === String(sel) ? ' selected' : ''}>${esc(t)}</option>`;
const errText = e => ERR[String((e && e.hint) || '')] || String((e && (e.message || e.code)) || e || 'xato');
const chip = (t, fg, bg) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(t)}</span>`;
const stChip = r => r.status === 'active' ? chip(STATUS.active, '#166534', '#dcfce7')
  : r.status === 'replaced' ? chip(`${STATUS.replaced}${r.replacedByNo ? ' → ' + r.replacedByNo : ''}`, '#92400e', '#fef3c7') : chip(STATUS.revoked, '#991b1b', '#fee2e2');

// ---------------------------------------------------------------- sof funksiyalar
// Davr: «year» — o'tgan kalendar yil (standart, soliq imtiyozi uchun), «month» — bitta oy, «range» — ixtiyoriy kunlar.
//   Bo'sh qiymat serverga bo'sh ketadi (server standartni qo'yadi). Xato bo'lsa — { err }.
export function certPeriod(f, today) {
  f = f || {};
  const mode = f.mode || 'year';
  if (mode === 'year') {
    const y = String(f.year || '').trim();
    if (y && !/^20[2-9]\d$/.test(y)) return { err: 'Yil: 4 ta raqam' };
    if (y && isDay(today) && y > today.slice(0, 4)) return { err: 'Yil kelajakda' };
    return y ? { year: Number(y) } : {};
  }
  if (mode === 'month') {
    const m = String(f.month || '').trim();
    if (!/^20[2-9]\d-(0[1-9]|1[0-2])$/.test(m)) return { err: 'Oyni tanlang' };
    if (isDay(today) && m > today.slice(0, 7)) return { err: 'Oy kelajakda' };
    return { month: m };
  }
  const a = String(f.from || ''), b = String(f.to || '');
  if (!isDay(a) || !isDay(b)) return { err: 'Davr boshi va oxirini kiriting' };
  if (a > b) return { err: 'Davr boshi oxiridan keyin' };
  if (isDay(today) && a > today) return { err: 'Davr kelajakda' };
  return { from: a, to: b };
}
// Shakl → server so'rovi (preview / issue uchun bir xil).
export function certPayload(f, today) {
  f = f || {};
  const per = certPeriod(f, today);
  if (per.err) return per;
  if (f.kind === 'parent') {
    const sid = String(f.sid || '').trim(), payer = String(f.payer || '').trim().replace(/\s+/g, ' ');
    if (!sid) return { err: 'O‘quvchini tanlang' };
    if (payer.length > 120) return { err: 'To‘lovchi ismi 120 belgidan oshmasin' };
    return { p: { kind: 'parent', sid, payer, ...per } };
  }
  if (f.kind === 'employer') {
    const cp = String(f.cp || '').trim();
    if (!cp) return { err: 'Tashkilotni tanlang' };
    return { p: { kind: 'employer', counterpartyId: cp, ...per } };
  }
  return { err: 'Hujjat turini tanlang' };
}
// Oldindan ko'rish yig'masi (oynadagi qisqa matn va tugma holati).
export function certSummary(prev) {
  const d = (prev && prev.data) || {}, cur = prev && prev.current;
  const out = { kind: d.kind, from: d.from, to: d.to, total: num(d.total), lines: [], canIssue: false, action: '' };
  if (d.kind === 'parent') {
    // audit 2026-12-15: avans ko'chirmasi ('reattr' — boshqa o'quvchidan / boshqa o'quvchiga) — to'lov ham, qaytarish ham emas
    const rows = d.rows || [], refunds = rows.filter(r => r.kind === 'refund' || r.kind === 'reversal'), moves = rows.filter(r => r.kind === 'reattr');
    out.lines.push(`To‘lovlar: ${rows.length - refunds.length - moves.length} ta${refunds.length ? `, qaytarish / bekor: ${refunds.length} ta` : ''}${moves.length ? `, avans ko‘chirish: ${moves.length} ta` : ''}`);
    const op = d.orgPaid || {};
    if (num(op.count)) out.lines.push(`Tashkilot to‘lagani (${op.count} ta, ${som(op.amount)}) — ma’lumotnomaga kirmaydi`);
    out.canIssue = out.total > 0;
  } else if (d.kind === 'employer') {
    const n = (d.students || []).length;
    out.lines.push(`O‘quvchilar: ${n} ta; hisoblangan ${som(d.charged)}, tashkilot to‘lagani ${som(d.paid)}`);
    // audit 2026-12-15 (A3-F4): qoldiq — davr oylari fakturalari bo'yicha hali to'lanmagani (barcha to'lovchilar, bugungi holat; server: debt).
    //   «hisoblangan − tashkilot to'lagani» qoldiq EMAS (oldindan to'lov, ota-ona ulushi) — faqat eski shakldagi ma'lumotda (debt yo'q).
    if (d.debt != null) out.lines.push(num(d.debt) > 0 ? `To‘lanmagan qoldiq (davr oylari fakturalari, bugungi holat): ${som(d.debt)}` : 'Davr oylari fakturalari to‘liq to‘langan');
    else if (num(d.diff) > 0) out.lines.push(`To‘lanmagan qoldiq: ${som(d.diff)}`);
    else if (num(d.diff) < 0) out.lines.push(`Ortiqcha to‘lov (avans): ${som(-num(d.diff))}`);
    out.canIssue = n > 0;
  }
  if (!out.canIssue) out.action = 'Bu davrda to‘lov yo‘q — hujjat berilmaydi';
  else if (cur && cur.same) out.action = `Shu ma’lumot bilan ${cur.no} berilgan — qayta chop etiladi (raqam o‘zgarmaydi)`;
  else if (cur) out.action = `${cur.no} dan keyin to‘lovlar o‘zgargan — yangi raqam beriladi, ${cur.no} «almashtirilgan» bo‘ladi`;
  else out.action = 'Yangi raqam beriladi';
  return out;
}
export function certVerifyLink(token, origin) {
  const o = origin || (typeof location !== 'undefined' ? location.origin : '');
  return `${o}/verify.html?c=${encodeURIComponent(String(token || ''))}`;
}
export const certFileName = c => `${String((c && c.no) || 'hujjat').replace(/[^\wЀ-ӿ-]/g, '_')}.html`;

// ---------------------------------------------------------------- chop etish shakli (A4)
const TX = {
  'uz-cyrl': { html: 'uz', stir: 'СТИР', no: '№', date: 'Берилган сана', per: (a, b) => `${a} — ${b}`, seal: 'М.Ў.', sign: 'имзо',
    pT: 'МАЪЛУМОТНОМА', pS: 'ўқув тўлови тўланганлиги ҳақида',
    pBody: (s, g, a, b, o) => `Ушбу маълумотнома ${s}${g ? ` (${g}-синф ўқувчиси)` : ''} учун ${a} дан ${b} гача бўлган даврда ${o} га ўқув тўлови сифатида қуйидаги маблағ тўланганлигини тасдиқлайди.`,
    payer: 'Тўловчи', month: 'Ой', sum: 'Сумма, сўм', total: 'Жами тўланган', words: 'сўз билан',
    orgNote: (n, a) => `Иш берувчи (ташкилот) тўлаган ${n} та тўлов (${a} сўм) ушбу суммага кирмайди.`,
    refNote: 'Қайтарилган ва бекор қилинган тўловлар айириб ҳисобланган.',
    movNote: 'Бошқа ўқувчи ҳисобидан ёки ҳисобига кўчирилган аванс ҳисобга олинган.',
    eT: 'ДАЛОЛАТНОМА', eS: 'иш берувчи тўлаган ўқув тўлови бўйича ҳисоб-китоблар ҳақида',
    party: 'Тўловчи ташкилот', contract: 'Шартнома', cols: ['№', 'Ўқувчи', 'Синф', 'Ҳисобланган', 'Тўланган'],
    charged: 'Ҳисобланган', paid: 'Тўланган', debt: 'Тўланмаган қолдиқ', over: 'Ортиқча тўлов (аванс)', even: 'Ҳисоб-китоблар тўлиқ',
    colDebt: 'Қолдиқ', asOf: d => `${d} ҳолатига`, noDebt: 'Тўланмаган қолдиқ йўқ',
    debtNote: 'Қолдиқ — давр ойлари ҳисоб-фактуралари бўйича ҳали тўланмаган сумма (барча тўловчилар, жумладан ота-оналар тўловлари ҳисобга олинган).',
    school: 'Мактаб', head: 'Директор', chief: 'Бош бухгалтер', orgHead: 'Раҳбар',
    qr: 'Ҳужжатни текшириш: QR кодни телефонда сканерланг', copies: n => `нусха: ${n}` },
  'uz-latn': { html: 'uz', stir: 'STIR', no: '№', date: 'Berilgan sana', per: (a, b) => `${a} — ${b}`, seal: 'M.O‘.', sign: 'imzo',
    pT: 'MA’LUMOTNOMA', pS: 'o‘quv to‘lovi to‘langanligi haqida',
    pBody: (s, g, a, b, o) => `Ushbu ma’lumotnoma ${s}${g ? ` (${g}-sinf o‘quvchisi)` : ''} uchun ${a} dan ${b} gacha bo‘lgan davrda ${o} ga o‘quv to‘lovi sifatida quyidagi mablag‘ to‘langanligini tasdiqlaydi.`,
    payer: 'To‘lovchi', month: 'Oy', sum: 'Summa, so‘m', total: 'Jami to‘langan', words: 'so‘z bilan',
    orgNote: (n, a) => `Ish beruvchi (tashkilot) to‘lagan ${n} ta to‘lov (${a} so‘m) ushbu summaga kirmaydi.`,
    refNote: 'Qaytarilgan va bekor qilingan to‘lovlar ayirib hisoblangan.',
    movNote: 'Boshqa o‘quvchi hisobidan yoki hisobiga ko‘chirilgan avans hisobga olingan.',
    eT: 'DALOLATNOMA', eS: 'ish beruvchi to‘lagan o‘quv to‘lovi bo‘yicha hisob-kitoblar haqida',
    party: 'To‘lovchi tashkilot', contract: 'Shartnoma', cols: ['№', 'O‘quvchi', 'Sinf', 'Hisoblangan', 'To‘langan'],
    charged: 'Hisoblangan', paid: 'To‘langan', debt: 'To‘lanmagan qoldiq', over: 'Ortiqcha to‘lov (avans)', even: 'Hisob-kitoblar to‘liq',
    colDebt: 'Qoldiq', asOf: d => `${d} holatiga`, noDebt: 'To‘lanmagan qoldiq yo‘q',
    debtNote: 'Qoldiq — davr oylari hisob-fakturalari bo‘yicha hali to‘lanmagan summa (barcha to‘lovchilar, jumladan ota-onalar to‘lovlari hisobga olingan).',
    school: 'Maktab', head: 'Direktor', chief: 'Bosh buxgalter', orgHead: 'Rahbar',
    qr: 'Hujjatni tekshirish: QR kodni telefonda skanerlang', copies: n => `nusxa: ${n}` },
  ru: { html: 'ru', stir: 'ИНН', no: '№', date: 'Дата выдачи', per: (a, b) => `${a} — ${b}`, seal: 'М.П.', sign: 'подпись',
    pT: 'СПРАВКА', pS: 'об оплате обучения',
    pBody: (s, g, a, b, o) => `Настоящая справка подтверждает, что за обучение ${s}${g ? ` (ученик ${g} класса)` : ''} в период с ${a} по ${b} в ${o} оплачена следующая сумма.`,
    payer: 'Плательщик', month: 'Месяц', sum: 'Сумма, сум', total: 'Итого оплачено', words: 'прописью',
    orgNote: (n, a) => `Оплата работодателя (организации) — ${n} платеж(а) на ${a} сум — в эту сумму не входит.`,
    refNote: 'Возвраты и отменённые платежи вычтены.',
    movNote: 'Учтён аванс, перенесённый со счёта или на счёт другого ученика.',
    eT: 'АКТ', eS: 'сверки расчётов по оплате обучения работодателем',
    party: 'Организация-плательщик', contract: 'Договор', cols: ['№', 'Ученик', 'Класс', 'Начислено', 'Оплачено'],
    charged: 'Начислено', paid: 'Оплачено', debt: 'Неоплаченный остаток', over: 'Переплата (аванс)', even: 'Расчёты завершены полностью',
    colDebt: 'Остаток', asOf: d => `на ${d}`, noDebt: 'Неоплаченного остатка нет',
    debtNote: 'Остаток — неоплаченная часть счетов за месяцы периода (с учётом оплат всех плательщиков, в том числе родителей).',
    school: 'Школа', head: 'Директор', chief: 'Главный бухгалтер', orgHead: 'Руководитель',
    qr: 'Проверка документа: отсканируйте QR-код телефоном', copies: n => `экз.: ${n}` },
};
const MON = { 'uz-cyrl': ['январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'],
  'uz-latn': ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentabr', 'oktabr', 'noyabr', 'dekabr'],
  ru: ['январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'] };
// til ko'rsatilmasa yoki noma'lum bo'lsa — o'zbek lotin (egasi, 2026-12-18: barcha hujjatlar lotin harflarida; server ham doim 'uz-latn'
//   beradi); 'uz-cyrl' va 'ru' — faqat aniq ko'rsatilganda (sinovlar)
const langOf = l => l === 'ru' ? 'ru' : l === 'uz-cyrl' ? 'uz-cyrl' : 'uz-latn';
const hx = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const CSS = `@page{size:A4;margin:15mm 15mm 15mm 20mm}body{font:11pt/1.4 "Times New Roman",serif;color:#000;margin:0}
.hd{display:flex;justify-content:space-between;gap:8mm}.org b{font-size:12pt}h1{text-align:center;font-size:15pt;margin:8mm 0 0;letter-spacing:1px}
.sub{text-align:center;margin:1mm 0 0}.no{text-align:center;margin:2mm 0 6mm}p{margin:2mm 0;text-align:justify}
table{border-collapse:collapse;width:100%;margin:3mm 0}th,td{border:1px solid #000;padding:1.2mm 2mm;font-size:10pt;vertical-align:top}th{background:#f2f2f2}
.r{text-align:right;white-space:nowrap}.c{text-align:center}.tot td{font-weight:bold}.sm{font-size:9pt}
.sigs{display:flex;gap:10mm;margin-top:10mm}.sigs>div{flex:1}.sg{margin-top:6mm}.sg span{display:inline-block;border-bottom:1px solid #000;width:45mm;margin-left:3mm}
.sg i{display:block;font-size:8pt;margin-left:3mm;padding-left:45mm;font-style:normal;color:#444}
.qr{display:flex;gap:4mm;align-items:center;margin-top:8mm;font-size:9pt}.qr img{width:28mm;height:28mm}.mk{border:2px solid #b91c1c;color:#b91c1c;padding:1mm 3mm;font-weight:bold;align-self:flex-start}`;

// cert — fin_cert_issue / fin_cert_get javobi; o: { qr (data: URL), lang, W (fin-words.js), isTest }
//   o.mode === 'copy' — «NUSXA» belgisi (berilganidan 3 kun o'tgan — doc_print_mark).
export function certHtml(cert, o) {
  cert = cert || {}; o = o || {};
  const d = cert.data || {}, org = cert.org || {}, lang = langOf(o.lang || org.printLang), t = TX[lang], W = o.W;
  const money = v => (W && W.fmtMoney) ? W.fmtMoney(v) : som(v), long = v => (W && W.fmtDateLong && W.fmtDateLong(String(v || '').slice(0, 10), lang)) || dmy(v);
  const orgName = (lang === 'ru' ? (org.nameRu || org.nameUz) : (org.nameUz || org.nameRu)) || '';
  const sg = (role, name) => `<div class="sg">${hx(role)}:<span>${hx(name || '')}</span><i>${hx(t.sign)}</i></div>`;
  const mark = cert.status && cert.status !== 'active' ? `<div class="mk">${hx(cert.status === 'revoked' ? (lang === 'ru' ? 'АННУЛИРОВАН' : lang === 'uz-latn' ? 'BEKOR QILINGAN' : 'БЕКОР ҚИЛИНГАН')
    : (lang === 'ru' ? 'ЗАМЕНЁН' : lang === 'uz-latn' ? 'ALMASHTIRILGAN' : 'АЛМАШТИРИЛГАН'))}</div>` : (o.isTest ? `<div class="mk">${lang === 'ru' ? 'ТЕСТ' : lang === 'uz-latn' ? 'SINOV' : 'СИНОВ'}</div>` : o.mode === 'copy' ? `<div class="mk">${lang === 'uz-latn' ? 'NUSXA' : lang === 'ru' ? 'КОПИЯ' : 'НУСХА'}</div>` : '');
  const head = `<div class="hd"><div class="org"><b>${hx(orgName)}</b>${org.stir ? `<div>${hx(t.stir)}: ${hx(org.stir)}</div>` : ''}${org.place ? `<div>${hx(org.place)}</div>` : ''}</div>${mark}</div>`;
  const per = t.per(long(d.from), long(d.to));
  let body;
  if (cert.kind === 'parent' || d.kind === 'parent') {
    const s = d.student || {}, g = s.grade != null && s.grade !== '' ? `${s.grade}${s.letter ? '-' + s.letter : ''}` : '';
    const months = Object.keys(d.months || {}).sort();
    const mrow = months.map(k => `<tr><td>${hx(MON[lang][Number(k.slice(5, 7)) - 1] || k)} ${hx(k.slice(0, 4))}</td><td class="r">${hx(money(d.months[k]))}</td></tr>`).join('');
    // audit 2026-12-15: avans ko'chirmasi ('reattr') qaytarish emas — o'z izohi (avval har «pay» bo'lmagan qator «qaytarilgan» deyilardi)
    const op = d.orgPaid || {}, hasRef = (d.rows || []).some(r => r.kind === 'refund' || r.kind === 'reversal'), hasMove = (d.rows || []).some(r => r.kind === 'reattr');
    body = `<h1>${hx(t.pT)}</h1><div class="sub">${hx(t.pS)}</div><div class="no">${hx(t.no)} ${hx(cert.no || '')} · ${hx(t.date)}: ${hx(long(cert.issuedDay))}</div>
      <p>${hx(t.pBody(s.name || '', g, long(d.from), long(d.to), orgName))}</p>
      ${d.payer ? `<p>${hx(t.payer)}: <b>${hx(d.payer)}</b></p>` : ''}
      <table><thead><tr><th>${hx(t.month)}</th><th style="width:45mm">${hx(t.sum)}</th></tr></thead><tbody>${mrow}
        <tr class="tot"><td>${hx(t.total)}</td><td class="r">${hx(money(d.total))}</td></tr></tbody></table>
      ${W && W.sumWords ? `<p>${hx(t.total)} (${hx(t.words)}): <b>${hx(W.sumWords(d.total, lang))}</b></p>` : ''}
      ${hasRef ? `<p class="sm">${hx(t.refNote)}</p>` : ''}${hasMove ? `<p class="sm">${hx(t.movNote)}</p>` : ''}${num(op.count) ? `<p class="sm">${hx(t.orgNote(op.count, money(op.amount)))}</p>` : ''}
      <div class="sigs"><div>${sg(t.head, '')}${sg(t.chief, '')}<div class="sg">${hx(t.seal)}</div></div></div>`;
  } else {
    const p = d.party || {}, st = d.students || [], diff = num(d.diff);
    // audit 2026-12-15 (A3-F4): yangi shakl (server debt beradi) — «Qoldiq» ustuni va hujjat kuni holatidagi qoldiq (davr oylari fakturalari
    //   bo'yicha hali to'lanmagani, barcha to'lovchilar); «hisoblangan − tashkilot to'lagani» endi qoldiq deb chop etilmaydi. Eski shakldagi
    //   (debt yo'q) berilgan hujjat nusxasi — avvalgidek.
    const nd = d.debt != null, cols = nd ? [...t.cols, t.colDebt] : t.cols, asOf = t.asOf ? t.asOf(dmy(cert.issuedDay || d.to)) : '';
    const rows = st.map((x, i) => `<tr><td class="c">${i + 1}</td><td>${hx(x.name || x.sid)}</td><td class="c">${hx(x.grade != null ? `${x.grade}${x.letter ? '-' + x.letter : ''}` : '')}</td><td class="r">${hx(money(x.charged))}</td><td class="r">${hx(money(x.paid))}</td>${nd ? `<td class="r">${hx(money(x.debt))}</td>` : ''}</tr>`).join('');
    const bottom = nd ? (num(d.debt) > 0 ? `${t.debt} (${asOf}): ${money(d.debt)}` : `${t.noDebt} (${asOf})`)
      : diff > 0 ? `${t.debt}: ${money(diff)}` : diff < 0 ? `${t.over}: ${money(-diff)}` : t.even;
    body = `<h1>${hx(t.eT)}</h1><div class="sub">${hx(t.eS)}</div><div class="no">${hx(t.no)} ${hx(cert.no || '')} · ${hx(t.date)}: ${hx(long(cert.issuedDay))}</div>
      <p>${hx(t.party)}: <b>${hx(p.name || '')}</b>${p.stir ? `, ${hx(t.stir)} ${hx(p.stir)}` : ''}${p.contractNo ? `; ${hx(t.contract)} ${hx(t.no)} ${hx(p.contractNo)}${p.contractDate ? ` (${hx(dmy(p.contractDate))})` : ''}` : ''}</p>
      <p>${hx(per)}</p>
      <table><thead><tr>${cols.map((c, i) => `<th${i === 0 ? ' style="width:8mm"' : i >= 3 ? ` style="width:${nd ? 28 : 32}mm"` : ''}>${hx(c)}</th>`).join('')}</tr></thead><tbody>${rows}
        <tr class="tot"><td></td><td colspan="2">${hx(lang === 'ru' ? 'Итого' : lang === 'uz-latn' ? 'Jami' : 'Жами')}</td><td class="r">${hx(money(d.charged))}</td><td class="r">${hx(money(d.paid))}</td>${nd ? `<td class="r">${hx(money(d.debt))}</td>` : ''}</tr></tbody></table>
      <p><b>${hx(bottom)}</b></p>${nd ? `<p class="sm">${hx(t.debtNote)}</p>` : ''}
      <div class="sigs"><div><b>${hx(t.school)}</b>${sg(t.head, '')}${sg(t.chief, '')}<div class="sg">${hx(t.seal)}</div></div>
        <div><b>${hx(p.name || '')}</b>${sg(t.orgHead, '')}${sg(t.chief, '')}<div class="sg">${hx(t.seal)}</div></div></div>`;
  }
  const qr = o.qr ? `<div class="qr"><img src="${hx(o.qr)}" alt="QR"><div>${hx(t.qr)}<br>${hx(t.no)} ${hx(cert.no || '')}${num(cert.prints) > 1 ? ` · ${hx(t.copies(cert.prints))}` : ''}</div></div>` : '';
  return `<!DOCTYPE html><html lang="${t.html}"><head><meta charset="utf-8"><title>${hx(cert.no || '')}</title><style>${CSS}</style></head><body>${head}${body}${qr}</body></html>`;
}

// ---------------------------------------------------------------- oyna
export async function openCerts(ctx, o) {
  C = ctx; O = o || {};
  if (!J.year) J.year = String(O.today || '').slice(0, 4);
  $('#modal').innerHTML = `<div class="modal-h"><h3>📄 Ma’lumotnomalar</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal('wide'); $('#m-x').onclick = C.closeModal;
  try {
    const [s, c] = await Promise.all([C.students ? C.students() : [], C.cpList ? C.cpList() : []]);
    STU = (s || []).filter(x => x && x.status !== 'archived'); CPS = (c || []).filter(x => x && x.kind === 'org' && x.active !== false);
  } catch (e) { STU = STU || []; CPS = CPS || []; }
  draw();
}
function frame(inner, foot) {
  $('#modal').innerHTML = `<div class="modal-h"><h3>📄 Ma’lumotnomalar</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Ota-onaga o‘quv to‘lovi haqida ma’lumotnoma (QR bilan) va ish beruvchi tashkilotga dalolatnoma. Bir xil ma’lumot bilan qayta chop etilsa raqam o‘zgarmaydi; to‘lovlar o‘zgarsa — yangi raqam, eskisi «almashtirilgan».</div>
      <div style="display:flex;gap:6px;margin-top:8px" id="ct-tabs">${[['new', 'Yangi hujjat'], ['log', 'Jurnal']].map(([k, n]) => `<button type="button" class="btn ${k === TAB ? 'gold' : 'ghost2'}" data-tab="${k}">${n}</button>`).join('')}</div>
      ${inner}</div><div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button>${foot || ''}</div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#ct-tabs').onclick = ev => { const b = ev.target.closest('[data-tab]'); if (!b) return; TAB = b.dataset.tab; draw(); };
}
function draw() { if (TAB === 'log') drawLog(); else drawNew(); }

function stuLabel(s) { return `${s.name || ''}${s.grade != null && s.grade !== '' ? ` · ${s.grade}${s.classLetter ? '-' + s.classLetter : ''}` : ''}${s.studentId ? ` · ${s.studentId}` : ''}`; }
function stuOpts() {
  const q = F.q.trim().toLowerCase();
  const list = STU.filter(s => !q || String(s.name || '').toLowerCase().includes(q) || String(s.studentId || '').toLowerCase() === q).slice(0, 200);
  return opt('', list.length ? 'O‘quvchini tanlang' : 'Topilmadi', F.sid) + list.map(s => opt(s.id, stuLabel(s), F.sid)).join('');
}
function drawNew() {
  const y0 = String(O.today || '').slice(0, 4), years = [0, 1, 2, 3].map(i => String(Number(y0) - i)).filter(y => /^\d{4}$/.test(y));
  const who = F.kind === 'parent'
    ? lbl('O‘quvchi', `<input id="ct-q" type="search" placeholder="Ism yoki ID bo‘yicha qidirish" value="${esc(F.q)}" style="${FLD}"><select id="ct-sid" style="${FLD}">${stuOpts()}</select>`)
      + lbl('To‘lovchi (ota-ona, ixtiyoriy)', `<input id="ct-payer" maxlength="120" value="${esc(F.payer)}" placeholder="Masalan: Karimov Anvar" style="${FLD}">`)
    : lbl('Tashkilot', `<select id="ct-cp" style="${FLD}">${opt('', CPS.length ? 'Tashkilotni tanlang' : 'Kontragentlarda «Tashkilot» turi yo‘q', F.cp)}${CPS.map(c => opt(c.id, c.name + (c.stir ? ' · ' + c.stir : ''), F.cp)).join('')}</select>`);
  const perIn = F.mode === 'year' ? lbl('Yil', `<select id="ct-year" style="${FLD}">${opt('', `O‘tgan yil (${Number(y0) - 1})`, F.year)}${years.map(y => opt(y, y, F.year)).join('')}</select>`)
    : F.mode === 'month' ? lbl('Oy', `<input id="ct-month" type="month" value="${esc(F.month)}" style="${FLD}">`)
      : `<div style="display:grid;grid-template-columns:1fr 1fr;gap:0 10px">${lbl('Boshi', `<input id="ct-from" type="date" value="${esc(F.from)}" style="${FLD}">`)}${lbl('Oxiri', `<input id="ct-to" type="date" value="${esc(F.to)}" style="${FLD}">`)}</div>`;
  frame(`<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:0 12px;margin-top:6px">
      <div>${lbl('Hujjat turi', `<select id="ct-kind" style="${FLD}">${opt('parent', CERT_KIND.parent, F.kind)}${opt('employer', CERT_KIND.employer, F.kind)}</select>`)}${who}</div>
      <div>${lbl('Davr', `<select id="ct-mode" style="${FLD}">${opt('year', 'Yil', F.mode)}${opt('month', 'Oy', F.mode)}${opt('range', 'Ixtiyoriy kunlar', F.mode)}</select>`)}${perIn}</div></div>
    <div style="margin-top:10px"><button type="button" class="btn ghost2" id="ct-prev">Ko‘rish</button></div><div id="ct-out" style="margin-top:10px"></div>`,
  '<button type="button" class="btn gold" id="ct-issue" disabled>🖨 Berish va chop etish</button>');
  const read = () => {
    F.kind = $('#ct-kind').value; F.mode = $('#ct-mode').value;
    const v = id => { const e = $(id); return e ? e.value : undefined; };
    if (v('#ct-sid') !== undefined) F.sid = v('#ct-sid'); if (v('#ct-payer') !== undefined) F.payer = v('#ct-payer');
    if (v('#ct-cp') !== undefined) F.cp = v('#ct-cp'); if (v('#ct-year') !== undefined) F.year = v('#ct-year');
    if (v('#ct-month') !== undefined) F.month = v('#ct-month'); if (v('#ct-from') !== undefined) F.from = v('#ct-from'); if (v('#ct-to') !== undefined) F.to = v('#ct-to');
  };
  $('#ct-kind').onchange = () => { read(); PREV = null; drawNew(); };
  $('#ct-mode').onchange = () => { read(); PREV = null; drawNew(); };
  const q = $('#ct-q'); if (q) q.addEventListener('input', () => { F.q = q.value; $('#ct-sid').innerHTML = stuOpts(); });
  $('#ct-prev').onclick = async () => {
    read(); const b = certPayload(F, O.today), out = $('#ct-out'), btn = $('#ct-issue');
    btn.disabled = true; PREV = null;
    if (b.err) { out.innerHTML = `<div class="empty">${esc(b.err)}</div>`; return; }
    out.innerHTML = '<div class="loading">Hisoblanmoqda…</div>';
    try { PREV = { p: b.p, r: await C.rpc('fin_cert_preview', { p: b.p }) }; } catch (e) { out.innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
    const s = certSummary(PREV.r);
    out.innerHTML = `<div class="card" style="padding:10px 12px"><div><b>${esc(CERT_KIND[s.kind] || '')}</b> · ${esc(dmy(s.from))} — ${esc(dmy(s.to))}</div>
      <div style="font-size:20px;font-weight:800;margin:4px 0">${esc(som(s.total))}</div>${s.lines.map(l => `<div class="small">${esc(l)}</div>`).join('')}
      <div class="small muted" style="margin-top:6px">${esc(s.action)}</div></div>`;
    btn.disabled = !s.canIssue;
  };
  $('#ct-issue').onclick = async () => {
    if (!PREV) return; const btn = $('#ct-issue'); btn.disabled = true;
    try {
      const c = await C.rpc('fin_cert_issue', { p: PREV.p });
      C.toast(c.reprint ? `${c.no} — qayta chop etildi (raqam o‘zgarmadi)` : c.replacedNo ? `${c.no} berildi; ${c.replacedNo} almashtirildi` : `${c.no} berildi`);
      await printCert(c); PREV = null; $('#ct-out').innerHTML = '';
    } catch (e) { C.toast(errText(e)); btn.disabled = false; }
  };
}
// Asl nusxa — berilgan kunidan 3 kun, keyin «NUSXA» (server 66: doc_print_mark; ko'rish — doc_print_info).
export async function certPaper(ctx, c, view) {
  C = ctx || C;
  let qr = '', mk = null;
  if (Number(C.docsVer) >= 66) { mk = await C.rpc(view ? 'doc_print_info' : 'doc_print_mark', { p_kind: 'cert', p_id: c.id }); if (mk && mk.ok === false) mk = null; }
  try { if (C.qrDataUrl && c.token) qr = await C.qrDataUrl(certVerifyLink(c.token)); } catch (_) { qr = ''; }
  let W = null; try { W = await C.finMod('fin-words'); } catch (_) { W = null; }
  return certHtml(c, { qr, W, mode: mk && mk.mode });
}
async function printCert(c) { C.printHTML(await certPaper(C, c, false)); }

async function drawLog() {
  const y0 = Number(String(O.today || '').slice(0, 4)), years = [0, 1, 2, 3].map(i => String(y0 - i));
  frame(`<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:8px">
      <select id="cl-year" style="${FLD};flex:0 1 110px;width:auto">${years.map(y => opt(y, y, J.year)).join('')}</select>
      <select id="cl-kind" style="${FLD};flex:1 1 170px;width:auto">${opt('', 'Barcha turlar', J.kind)}${opt('parent', CERT_KIND.parent, J.kind)}${opt('employer', CERT_KIND.employer, J.kind)}</select>
      <select id="cl-st" style="${FLD};flex:1 1 140px;width:auto">${opt('', 'Barcha holatlar', J.status)}${Object.keys(STATUS).map(k => opt(k, STATUS[k], J.status)).join('')}</select>
      <input id="cl-q" type="search" placeholder="Raqam, ism yoki ID" value="${esc(J.q)}" style="${FLD};flex:2 1 180px;width:auto">
      <button type="button" class="btn ghost2" id="cl-load">Ko‘rsatish</button></div><div id="cl-out" style="margin-top:10px"><div class="loading">Yuklanmoqda…</div></div>`);
  $('#cl-load').onclick = () => { J.year = $('#cl-year').value; J.kind = $('#cl-kind').value; J.status = $('#cl-st').value; J.q = $('#cl-q').value.trim(); drawLog(); };
  let r;
  try { r = await C.rpc('fin_cert_list', { p: { year: J.year, kind: J.kind, status: J.status, q: J.q } }); }
  catch (e) { $('#cl-out').innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  const rows = (r && r.rows) || [];
  if (!rows.length) { $('#cl-out').innerHTML = '<div class="empty">Bu yilda hujjat yo‘q</div>'; return; }
  $('#cl-out').innerHTML = `<div class="tablewrap"><table><thead><tr><th>Raqam</th><th>Kim uchun</th><th>Davr</th><th style="text-align:right">Summa</th><th>Holat</th><th>Berildi</th><th></th></tr></thead><tbody>
    ${rows.map(x => `<tr><td><b>${esc(x.no)}</b></td><td>${esc(x.who || '')}${x.payer ? `<div class="small muted">${esc(x.payer)}</div>` : ''}</td><td class="small">${esc(dmy(x.from))} — ${esc(dmy(x.to))}</td>
      <td style="text-align:right;white-space:nowrap">${esc(som(x.total))}</td><td>${stChip(x)}${x.revokeReason ? `<div class="small muted">${esc(x.revokeReason)}</div>` : ''}</td>
      <td class="small">${esc(dmy(x.issuedDay))}<div class="muted">${esc(x.issuedByName || '')}${num(x.prints) > 1 ? ` · ${x.prints} nusxa` : ''}</div></td>
      <td style="white-space:nowrap">${x.status === 'active' ? `<button type="button" class="btn ghost2" data-pr="${esc(x.id)}">🖨</button> <button type="button" class="btn ghost2" data-rv="${esc(x.id)}" data-no="${esc(x.no)}">Bekor</button>` : ''}</td></tr>`).join('')}
    </tbody></table></div>`;
  $('#cl-out').onclick = async ev => {
    const pb = ev.target.closest('[data-pr]'), rb = ev.target.closest('[data-rv]');
    if (pb) { pb.disabled = true; try { await printCert(await C.rpc('fin_cert_get', { p: { id: pb.dataset.pr, print: true } })); } catch (e) { C.toast(errText(e)); } pb.disabled = false; drawLog(); }
    else if (rb) {
      const why = (typeof prompt === 'function') ? prompt(`${rb.dataset.no} — bekor qilish sababi (5–300 belgi):`, '') : null;
      if (why == null) return;
      try { await C.rpc('fin_cert_revoke', { p: { id: rb.dataset.rv, reason: why.trim() } }); C.toast(`${rb.dataset.no} bekor qilindi`); } catch (e) { C.toast(errText(e)); }
      drawLog();
    }
  };
}
