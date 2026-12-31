// =====================================================================
// fin-kassa.js — «Kassa» bo'limi (moliya ish rejasi 1a, F1.12). admin.html uni kerak bo'lganda import() bilan yuklaydi.
//   Faqat mavjud komponentlar (.page-head, .card, .acc-kpis, .tablewrap, .btn, .chip, #modal) — yangi CSS yo'q (yagona — yangi dizayn, v2).
//   Barcha yozish amallari — serverdagi kassa funksiyalari (migration/kassa-docs.sql, kassa-day.sql) orqali; bu fayl faqat
//   ko'rsatadi va so'rov yuboradi. Raqam, sana, qoldiq va huquqni SERVER belgilaydi.
//   F1.15: kunlik hisobot (RP-02, «kimdan / kimga qancha» — kun oynasida va chop etishda) va nazorat ro'yxati (RP-06).
//   F1.16: «Davr» — davr surati (yil / oy yakuni) va yopilgan davr qulfi.
//   Reliz 61: kassir hisobotlari — kun yopilgach «hisobotlar tayyor» oynasi (KO-4, RP-02, INV-16, Excel), istalgan kunning kunlik
//   hisoboti («📄 Kunlik hisobot») va oylik hisobot («📅 Oylik hisobot», RP-23 — kassa_month_report).
//   Kirish:  renderKassa(ctx)            — sahifa
//            approvalCount(ctx)          — «Tasdiqlash» bo'limidagi navbat soni
//            approvalRender(ctx, el)     — «Tasdiqlash» bo'limidagi navbat ro'yxati
// =====================================================================
let C = null;                                   // admin.html bergan yordamchilar (ctx)
const ST = { desk: 'main', ov: null, refs: null, people: null, students: null, checks: null };
const SERVER_VER = 78;                           // shu sahifa kutadigan server relizi (migration/fin-version.sql: app.kassa_version) — birga oshiriladi
const NOMINALS = [200000, 100000, 50000, 20000, 10000, 5000, 2000, 1000, 500, 200, 100, 50];
const PARTY_LBL = { student: 'O‘quvchi (to‘lovchi)', employee: 'Xodim', counterparty: 'Kontragent', bank: 'Bank', founder: 'Ta’sischi', other: 'Boshqa (yoziladi)' };
const CP_KIND = { supplier: 'Yetkazib beruvchi', org: 'Tashkilot', person: 'Jismoniy shaxs', bank: 'Bank', founder: 'Ta’sischi', other: 'Boshqa' };
// Kontragent turi tasdig'i (sec-3): «Jismoniy shaxs» / «Boshqa» turini buxgalter yoki Direktor tasdiqlaydi; tasdiqlanguncha kontragent yuridik
//   shaxs hisoblanadi (kassadan naqd to'lovga Direktor tasdig'i). Server qoidasi — kassa_refs: «org» (app.kassa_is_org), «confirmed»;
//   «org» bo'lmagan (eski) javobda — tur bo'yicha. Sof funksiyalar (fin-kassa.test.mjs).
export const cpUnconfirmed = c => !!c && (c.kind === 'person' || c.kind === 'other') && c.confirmed === false;
export const cpIsOrg = c => !!c && (typeof c.org === 'boolean' ? c.org : (c.kind === 'supplier' || c.kind === 'org' || cpUnconfirmed(c)));
export const cpLabel = c => String((c && c.name) || '') + (c && c.stir ? ' · STIR ' + c.stir : '') + (cpUnconfirmed(c) ? ' · turi tasdiqlanmagan' : '');
// Fiskal chek № majburiymi (CT-21; g8): operatsiya qoidasida ("fiscalRequired") yoki tomon turi bo'yicha ("fiscalParties": «Boshqa kirim» —
//   o'quvchi / boshqa shaxsdan majburiy, kontragent / xodimdan — yo'q). Server qoidasi — kassa-docs.sql app.kassa_doc_build.
export const fiscalReq = (r, ptype) => !!r && (r.fiscalRequired === true || (!!ptype && Array.isArray(r.fiscalParties) && r.fiscalParties.includes(ptype)));
// Yuridik shaxsga kassadan naqd «Xarajat» (F1.27): kontragent — server belgisi bo'yicha (cpIsOrg); g8: «boshqa» tomon — asos hujjati bilan
//   bo'lsa (ro'yxatga kiritilmagan tashkilot), asossiz (bozordan xarid) — yo'q. Server — kassa_doc_build "orgCash", app.kassa_org_due.
export const orgCashParty = (op, ptype, cp, noBasis) => op === 'out_expense' && ((ptype === 'counterparty' && cpIsOrg(cp)) || (ptype === 'other' && !noBasis));
// Vazifalar ajratilishi (sec-1, sec-5; server — kassa_doc_approve, kassa_doc_pay): 2-ro'yxat xodimi o'zi so'ragan va o'z xodim kartalariga
//   (me.cards — ikkinchi lavozim kartasi ham) beriladigan pulni tasdiqlamaydi; pul oluvchi 2-ro'yxat xodimi bo'lsa (me.l2Cards — faqat
//   Direktorga) yoki so'rovchi 2-ro'yxatdagi yagona faol xodim bo'lsa (me.l2Solo — faqat Direktorga; Direktorning o'z kartasiga — yo'q),
//   2-ro'yxat bosqichini Direktor imzolaydi; o'zi (2-ro'yxat sifatida) tasdiqlagan so'rov pulini bermaydi. Sof funksiyalar
//   (fin-kassa.test.mjs).
export const canApproveList2 = (d, m) => {
  if (!(d && m && d.status === 'draft' && d.needsList2 && !d.approvedBy && d.requestedBy !== m.uid)) return false;
  const emp = d.partyType === 'employee' && !!d.partyId;
  if (m.list2) return !(emp && (m.cards || []).includes(d.partyId));
  if (!m.director) return false;
  return (emp && (m.l2Cards || []).includes(d.partyId)) || (!!m.l2Solo && d.requestedBy === m.l2Solo && !(emp && (m.cards || []).includes(d.partyId)));
};
//   g11 (sec-1): so'rovni yolg'iz tasdiqlagan xodim (2-ro'yxat tasdig'isiz — qaytarish, ta'sischi mablag'i) pulini bermaydi / qabul qilmaydi;
//   Direktor o'ziga (me.cards — bog'langan xodim kartalari) beriladigan chiqim pulini bermaydi (FD-48) — kassir beradi. Kassir o'ziga boshqa
//   xodim tasdiqlagan avansni o'zi beradi.
export const canPayDoc = (d, m) => !!(d && m && d.status === 'approved' && (m.operator || m.director) && (!d.sourceTable || d.op === 'out_refund') && d.approvedBy !== m.uid
  && !(!d.approvedBy && !!d.dirApprovedBy && d.dirApprovedBy === m.uid)
  && !(m.director && d.form === 'KO2' && d.partyType === 'employee' && !!d.partyId && (m.cards || []).includes(d.partyId)));
// F2.6: avans hisoboti (naqdsiz dalolatnoma, tasdiq kutadi) — kirituvchidan boshqa 2-ro'yxat xodimi yoki Direktor tasdiqlaydi (hisobdorning
//   o'zi — bog'langan xodim kartasi — emas); tasdiq bilan o'tkaziladi, puli yo'q. Server — kassa_doc_approve → app.kassa_adv_approve.
//   canApproveDoc — so'rovlar jadvali va «Tasdiqlash» bo'limidagi tugma (boshqa hujjatlarda — avvalgi qoida). Sof funksiyalar (fin-kassa.test.mjs).
export const canApproveAdv = (d, m) => !!(d && m && d.op === 'nc_adv_report' && d.status === 'draft' && (m.list2 || m.director)
  && d.requestedBy !== m.uid && !(d.partyId && (m.cards || []).includes(d.partyId)));
export const canApproveDoc = (d, m) => !!(d && m && d.status === 'draft')
  && (d.op === 'nc_adv_report' ? canApproveAdv(d, m) : (canApproveList2(d, m) || !!(m.director && d.needsDirector && !d.dirApprovedBy)));
// F2.6: avans hisoboti qatorlarining bo'linishi (server qoidasi — kassa_adv_report): hisobdordagi qoldiq qatorlarga tartib bilan (Kt 4230),
//   qolgani — ortiqcha sarf (Kt 6970, hisobdorga qarzimiz); chegaradagi qator ikkiga bo'linadi. → { acc, over, parts: [{ acc, over }] }
export function advSplit(open, lines) {
  let left = Math.max(0, num(open));
  const parts = (lines || []).map(l => { const a = Math.max(0, num(l && l.amount)), p = Math.min(a, left); left -= p; return { acc: p, over: a - p }; });
  return { acc: parts.reduce((t, x) => t + x.acc, 0), over: parts.reduce((t, x) => t + x.over, 0), parts };
}
// F2.6: avans hisoboti qatoriga taklif qilinadigan statiya — eng eski yopilmagan avansning maqsadi (RP-07 kartochkasi: aging, server — FIFO)
export const advSuggest = card => { const a = ((card && card.aging) || []).find(x => x && x.purposeArticle && num(x.remaining) > 0); return a ? String(a.purposeArticle) : ''; };
// Avans hisobotidagi ortiqcha sarf (hujjat surati) va tasdiq oynasi matni
export const advOver = d => num(d && d.sourceSnapshot && d.sourceSnapshot.overspend);
export function advApproveText(d) {
  const o = advOver(d);
  return `Avans hisoboti tasdiqlansinmi?\n\n${(d && d.partyName) || ''} — ${som(d && d.amount)}\n\nTasdiq bilan o‘tkaziladi («A-» raqami): xarajatlar «Buxgalteriya»ga ko‘chadi, hisobdordagi avans qoldig‘i kamayadi.`
    + (o > 0 ? `\nOrtiqcha sarf ${som(o)} — hisobdorga qarzimiz: kassadan «Ortiqcha sarfni qoplash» chiqim orderi bilan beriladi.` : '')
    + (d && d.filesN != null ? `\nCheklar surati: ${num(d.filesN) ? num(d.filesN) + ' ta (ko‘rish — «📎» tugmasi)' : 'biriktirilmagan'}.` : '')
    + '\n\nCheklarni qog‘ozdagi hisobot bilan solishtiring.';
}
// F2.6b: avans hisoboti cheklari surati — yopiq «receipts» bucket (server: kassa.sql siyosatlari, kassa_adv_report.files, kassa_doc_files_add).
//   Tur va hajm — bucket qoidasi bilan bir xil (JPEG / PNG / PDF, 5 MB gacha); yo'l — adv/<uuid>.<kengaytma>; hujjatda 20 tagacha. Sof funksiyalar
//   (fin-kassa.test.mjs). Qo'shish — 2-ro'yxat yoki Direktor, hisobdorning o'zi emas; bekor qilingan / rad etilgan hisobotga — yo'q.
export const RECEIPT_MAX = 5 * 1024 * 1024;
export const RECEIPT_TYPES = { 'image/jpeg': 'jpg', 'image/png': 'png', 'application/pdf': 'pdf' };
export function receiptCheck(f) {   // → null (yaroqli) yoki xato matni
  if (!f) return 'Fayl tanlanmagan';
  const nm = `«${f.name || 'fayl'}»`;
  if (!RECEIPT_TYPES[f.type]) return `${nm} — faqat rasm (JPEG, PNG) yoki PDF`;
  if (!(f.size > 0)) return `${nm} — bo‘sh fayl`;
  if (f.size > RECEIPT_MAX) return `${nm} — 5 MB dan katta (rasmni kichikroq qilib qayta tanlang)`;
  return null;
}
export function uuid4(bytes) {   // tasodifiy UUID (4-versiya); bytes — 16 bayt (sinovda), aks holda crypto.getRandomValues
  const b = bytes || crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 0x0f) | 0x40; b[8] = (b[8] & 0x3f) | 0x80;
  const h = Array.from(b, x => x.toString(16).padStart(2, '0')).join('');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20, 32)}`;
}
export const receiptPath = (type, id) => `adv/${id}.${RECEIPT_TYPES[type]}`;
export const canAddAdvFiles = (d, m) => !!(d && m && d.op === 'nc_adv_report' && (d.status === 'draft' || d.status === 'posted') && (m.list2 || m.director)
  && !(d.partyId && (m.cards || []).includes(d.partyId)));
// RP-07 kartochkasidagi hujjatlar (server tartibida): 4230 (hisobot qilinmagan avans) va 6970 (hisobdorga qarzimiz) ta'siri va ketma-ket qoldiqlar.
//   Avans +4230; qaytim va avans hisobotining 4230 qismi −4230; hisobotning ortiqcha sarf qismi +6970; «Ortiqcha sarfni qoplash» −6970.
export function accCardRows(card) {
  let a = 0, e = 0;
  return ((card && card.items) || []).map(x => {
    const d4 = (x.op === 'out_accountable' ? 1 : -1) * num(x.acc) || 0, d6 = (x.op === 'out_overspend' ? -1 : 1) * num(x.due) || 0;   // «−0» emas
    a += d4; e += d6;
    return { id: x.id, day: x.day, no: (x.form === 'KO1' ? 'K-' : x.form === 'KO2' ? 'Ch-' : 'A-') + (x.no == null ? '' : x.no), op: x.op, amount: num(x.amount),
             d4230: d4, d6970: d6, bal4230: a, bal6970: e, basis: x.basis || '', purposeArticle: x.purposeArticle || '' };
  });
}
// Kassa egasi va smena topshirish (sec-2, state-6; server — kassa_day_close, kassa_handover, kassa_handover_accept / _cancel). Sof funksiyalar
//   (fin-kassa.test.mjs). Kassa egasi — kun kassiri ("cashierUid"); egasi hali aniqlanmagan kunda kassa operatori o'zi egasi hisoblanadi.
//   Egasi bo'lmagan kassir, Direktor va Moliya menejeri — kassir o'rniga: kunni yopish va smena topshirishda kamida 2 kishilik komissiya.
export const deskHolder = (od, m) => (od && od.cashierUid) || (m && m.operator ? m.uid : null);
export const needCommission = (od, m) => !(m && m.operator) || deskHolder(od, m) !== (m && m.uid);
//   Kutilayotgan smena topshirish (kassa_state → handover) — kim nima qila oladi: qabul qiluvchi — «Qabul qildim» / «Rad etish» (faqat o'z
//   hisobidan); topshiruvchi (kassa egasi yoki yozgan xodim) va Direktor — «Bekor qilish».
export function handoverRole(h, m) {
  if (!h || !m || h.status !== 'pending') return { receiver: false, canAccept: false, canCancel: false };
  const receiver = h.toUid === m.uid, giver = h.byUid === m.uid || (!!h.fromUid && h.fromUid === m.uid);
  return { receiver, giver, canAccept: receiver && !!m.operator, canCancel: receiver || giver || !!m.director };
}
// Smena topshirishda sanalgan order (g6v-2; server — kassa_doc_void, kassa:void_counted): raqami qabul qilingan topshirishlar yozilgan
//   paytdagi eng katta raqamgacha (kun javobida countedKo1 / countedKo2). Kassir uni bekor qilmaydi — 2-ro'yxat yoki Direktor bekor qiladi.
export const countedAtHandover = (d, od) => !!(d && od) && num(d.no) > 0 && num(d.no) <= num(d.form === 'KO1' ? od.countedKo1 : d.form === 'KO2' ? od.countedKo2 : 0);
// «Bekor» tugmasi (server — kassa_doc_void): ochiq kun orderi, tizim hujjati emas; bog'langanlardan faqat naqd o'quv to'lovi va naqd maosh
//   orderi (bog'langan yozuv ham teskari bo'ladi; qaytarish — yo'q); kassir — faqat o'zi o'tkazgan va smena topshirishda sanalmagan orderni.
export const canVoidDoc = (d, m, od) => !!(od && d && m) && d.status === 'posted' && !d.isSystem && (!d.sourceTable || d.op === 'in_tuition' || d.op === 'out_salary')
  && !!(m.director || m.list2 || (m.operator && d.postedBy === m.uid && !countedAtHandover(d, od)));
// Kamomad qarori: nega standart javobgar yo'q (g6v-3) — server matni (kassa_overview → shortages: defaultWhy; qaror xatosi ham shu manbadan);
//   eski serverda (defaultWhy yo'q) — sahifaning avvalgi matni. Standart javobgar bor bo'lsa — bo'sh.
export function shortageWhy(x) {
  if (!x || x.defaultParty) return '';
  if (typeof x.defaultWhy === 'string' && x.defaultWhy) return x.defaultWhy;
  const byOther = !!(x.countedBy && x.countedBy !== x.cashierUid);
  return !x.cashierUid ? 'Kassa egasi (kun kassiri) aniqlanmagan' : byOther ? 'Pulni kassa egasining o‘zi sanamagan (kassir o‘rniga sanalgan)' : 'Kassir hisobi xodim kartasiga bog‘lanmagan';
}
// Kun farqi matni (acc-6): kunni yopishdagi farq va smena topshirishdagi farqlar yonma-yon; smena farqi bo'lmasa — avvalgidek (faqat summa).
const sgnS = v => `${num(v) > 0 ? '+' : ''}${som(v)}`;
export function diffText(closeDiff, handovers) {
  const hd = (handovers || []).map(num).filter(x => x !== 0);
  if (!hd.length) return sgnS(closeDiff);
  return [num(closeDiff) ? 'yopishda ' + sgnS(closeDiff) : '', ...hd.map(x => 'smenada ' + sgnS(x))].filter(Boolean).join(', ');
}
// Kunni yopish / smena topshirish — qurilma navbatidagi hali yuborilmagan naqd to'lovlar (state-2; server — kassa_day_close / kassa_handover
//   pendingRefs): har biri kaliti (payId) va summasi bilan yuboriladi. Server shu payt o'tib ketganlarini hisobga olmaydi (ular qoldiqda bor),
//   qolganini sanashdan ayiradi va saqlaydi — keyin kelgan kech kirim orderi shu kalit bilan bog'lanadi. ob — admin.html outboxCash().
//   «old» — eski sahifa (kalitlarsiz soni / summa): yuborilmaydi, sahifani yangilash kerak. Sof funksiya (fin-kassa.test.mjs).
export function outboxRefs(ob) {
  const seen = new Set(), refs = [];
  for (const r of ((ob && ob.refs) || [])) {
    const ref = String((r && r.ref) || ''), amount = Math.round(num(r && r.amount) * 100) / 100;
    if (!/^man_[A-Za-z0-9_]{3,64}$/.test(ref) || !(amount > 0) || seen.has(ref)) continue;
    seen.add(ref); refs.push({ ref, amount });
  }
  return { refs, count: refs.length, sum: Math.round(refs.reduce((t, r) => t + r.amount, 0) * 100) / 100, old: !!ob && !Array.isArray(ob.refs) && num(ob.count) > 0 };
}
// js-1: server rad etgan («Yuborilmadi») navbat yozuvlari (ob.failed — admin.html OUTBOX-CLASS obCashSplit) — oynada har biriga tanlov
//   (choice[ref]): 'cash' — pul kassada, qayta kiritilmagan: «hali o'tkazilmagan» bo'lib e'lon qilinadi; 'drop' — qayta kiritilgan yoki pul
//   qaytarilgan: e'lon qilinmaydi, kun yopilgach / smena topshirilgach navbatdan olinadi. Avval hammasi e'lon qilinardi — tuzatilib qayta
//   kiritilgan to'lov puli ikki marta ayirilib, soxta kamomad chiqardi. Natija — outboxRefs shakli (navbatdagilar + «pul kassada»lar),
//   failed (soni), cash (soni), drop (o'chiriladigan kalitlar), missing (tanlanmaganlar — saqlash rad etiladi). Sof funksiya (fin-kassa.test.mjs).
export function outboxDeclare(ob, choice) {
  const ch = choice || {}, fl = outboxRefs({ refs: (ob && ob.failed) || [] }).refs;
  const cash = fl.filter(r => ch[r.ref] === 'cash'), drop = fl.filter(r => ch[r.ref] === 'drop').map(r => r.ref);
  const o = outboxRefs({ refs: [...((ob && Array.isArray(ob.refs)) ? ob.refs : []), ...cash] });
  return Object.assign(o, { old: outboxRefs(ob).old, failed: fl.length, cash: cash.length, drop, missing: fl.length - cash.length - drop.length });
}
// js-3: qurilma navbatidagi o'quv to'lovlari faqat ASOSIY kassaga tushadi (kassa_tuition_post — 'main'): boshqa (sinov) kassani yopish /
//   smena topshirishda navbat ko'rsatilmaydi va e'lon qilinmaydi (server ham rad etadi — kassa:pending_test). null — navbatsiz oyna. Sof funksiya.
export const deskOutbox = (desk, ob) => desk === 'main' ? (ob || { count: 0, sum: 0, refs: [], skipped: 0, failed: [] }) : null;
// g7v-3: shu kungi qabul qilingan smena topshirishlarida e'lon qilingan, hali kelmagan navbat yozuvlari (kun javobidagi pendingOpen.refs,
//   kind 'handover'; ochiq kunda boshqasi yo'q) — shu qurilma navbatidagilaridan (own — outboxRefs().refs) tashqari. Server kunni yopish va
//   smena topshirishda ularni o'zi qo'shadi (app.kassa_pending_merge): oyna ko'rsatadi va farqqa qo'shadi — oldindan ko'rilgan farq server
//   natijasiga teng. room (berilsa) — qolgan joy: sanalgan − shu qurilma navbati − «Q» blankalari; server kabi kichigidan boshlab sig'guncha
//   olinadi, sig'maganlari ayirilmaydi (left / leftSum — soni va summasi; g7b-v1). Sof funksiya (fin-kassa.test.mjs).
export function handoverRefs(po, own, room) {
  const skip = new Set((own || []).map(r => String((r && r.ref) || ''))), seen = new Set(), all = [];
  for (const r of ((po && po.refs) || [])) {
    const ref = String((r && r.ref) || ''), amount = Math.round(num(r && r.amount) * 100) / 100;
    if (!r || r.kind !== 'handover' || !ref || !(amount > 0) || skip.has(ref) || seen.has(ref)) continue;
    seen.add(ref); all.push({ ref, amount });
  }
  let refs = all;
  if (room != null && Number.isFinite(Number(room))) {
    let rest = Math.round(Number(room) * 100); refs = [];
    for (const r of all.slice().sort((a, b) => a.amount - b.amount || (a.ref < b.ref ? -1 : a.ref > b.ref ? 1 : 0))) {
      const c = Math.round(r.amount * 100); if (c > rest) break;   // kichigidan boshlab: keyingilari ham sig'maydi
      refs.push(r); rest -= c;
    }
  }
  const tot = a => Math.round(a.reduce((t, r) => t + r.amount, 0) * 100) / 100, sum = tot(refs);
  return { refs, count: refs.length, sum, left: all.length - refs.length, leftSum: Math.round((tot(all) - sum) * 100) / 100 };
}
// Server ishlamagan paytdagi «Q» blankalari (crit-3; server — kassa_day_close paper): soni, summasi va raqamlari birga; hammasi bo'sh — yo'q.
//   Natija: {paper: {count, sum, nos}} | {err} | {}. Sof funksiya (fin-kassa.test.mjs).
//   ui-6: summa — amtRead qoidasi bilan (butun so'm, ajratkich jim tashlanmaydi), soni — butun son.
export function paperRead(cnt, sum, nos) {
  const c = String(cnt == null ? '' : cnt).replace(AMT_SP, ''), s = String(sum == null ? '' : sum).trim(), n = String(nos == null ? '' : nos).trim();
  if (!c && !s && !n) return {};
  const sv = amtRead(s);
  if (sv.err) return { err: '«Q» blankalari summasi: ' + sv.err };
  if (c && !/^\d+$/.test(c)) return { err: '«Q» blankalari soni — butun son (dona)' };
  if (!(num(c) > 0) || !(num(sv.v) > 0) || !n) return { err: '«Q» blankalari: soni, summasi va raqamlari birga kiritiladi' };
  return { paper: { count: num(c), sum: sv.v, nos: n.slice(0, 300) } };
}
const smallDiffText = (d, step) => `mayda farq ${sgnS(d)} (${som(step)}dan kam)`;
// Yopish / smena topshirish natijasi — SERVER hisoblagan farq (oynadagi taxmin emas; takror javobda — kun farqi) va hisobga olinmagan
//   (allaqachon o'tib ketgan) navbat yozuvlari. Sof funksiya (fin-kassa.test.mjs).
export function countResultText(r, step) {
  r = r || {};
  const d = num(r.diff != null ? r.diff : (r.day && r.day.diff)), ign = (r.ignoredRefs || []).length;
  return (d === 0 ? 'farq yo‘q' : isSmallDiff(d, step) ? smallDiffText(d, step) : d < 0 ? `KAMOMAD ${som(-d)}` : `ORTIQCHA ${som(d)}`)
    + (ign ? ` · navbatdagi ${ign} ta yozuv allaqachon o‘tgan edi — ayirilmadi` : '');
}
// Kunning hali bog'lanmagan yozuvlari (kun javobidagi pendingOpen; nazorat ro'yxatidagi pendingOpen qatori; server — app.kassa_day_pending):
//   qurilma navbati yozuvining kech kirim orderi hali kelmagan va «Q» blankalari — matn ('' — yo'q). Sof funksiya (fin-kassa.test.mjs).
export function pendingText(p) {
  if (!p) return '';
  const a = [];
  if (num(p.n) > 0) a.push(`qurilma navbatidagi ${num(p.n)} ta yozuvning (${som(p.sum)}) kirim orderi hali kelmagan`);
  if (num(p.paperCount) > 0) a.push(`«Q» blankalari — ${num(p.paperCount)} ta, ${som(p.paperSum)}${p.paperNos ? ` (№: ${p.paperNos})` : ''}`);
  return a.join('; ');
}
// Pul maydoni (ui-6): bo'sh joy (mingliklar orasida) qabul qilinadi; summa — butun so'm: oxiridagi «,00» / «.00» (odat bo'yicha)
//   qabul qilinadi, nolsiz tiyin («1 250 000,50») — rad (naqd pulda tiyin yo'q: bu deyarli doim yozuv xatosi; server tiyinni qabul
//   qilsa ham sahifa uni so'ramaydi — rahbar qarori, g9). Boshqa belgi yoki boshqacha ajratkich («1.000.000», «1,500») — rad, aniq
//   xabar bilan: ajratkich hech qachon jim tashlab yuborilmaydi (avval «1 000 000,00» kirim orderida 100 000 000 bo'lib ketardi).
//   Natija: {v} | {err} | {} (bo'sh). Sof funksiyalar (fin-kassa.test.mjs; admin.html UI-MSG bloki — pmAmtRead, xuddi shu qoida).
export const AMT_ERR = 'Summa noto‘g‘ri: faqat raqamlar, mingliklar orasida bo‘sh joy mumkin (masalan: 1 250 000). Nuqta yoki vergul mingliklar ajratkichi sifatida qabul qilinmaydi';
export const AMT_TIYIN = 'Tiyin yozilmaydi — summani butun so‘mda kiriting (masalan: 1 250 000)';
const AMT_SP = /[\s\u00a0\u202f]/g;
export function amtRead(s) {
  const t = String(s == null ? '' : s).replace(AMT_SP, '');
  if (!t) return {};
  const m = /^(\d+)(?:[.,](\d{1,2}))?$/.exec(t);
  if (!m) return { err: AMT_ERR };
  if (m[2] && Number(m[2]) !== 0) return { err: AMT_TIYIN };
  const v = Number(m[1]);
  return Number.isSafeInteger(v) && v < 1e12 ? { v } : { err: AMT_ERR };
}
// Yozish paytidagi ko'rinish: butun qism mingliklar bilan, ajratkich va tiyin yozilganidek; boshqa ko'rinish o'zgartirilmaydi (xatosi —
//   saqlashda, amtRead).
export function amtShow(s) {
  const raw = String(s == null ? '' : s), m = /^(\d*)([.,]\d{0,2})?$/.exec(raw.replace(AMT_SP, ''));
  return m ? m[1].replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (m[2] || '') : raw;
}
// ---- naqd pul qadami (egasi, 2026-12-26; reliz 71): qo'ldagi pul 500 so'mga karrali — 12 345 003 so'm kabi summa kassaga yozilmaydi. Qadam —
//   server sozlamasi (kassa_state → cashStep: 500 / 1000 / 100; 0 — tekshirilmaydi); server ham tekshiradi (hint kassa:step).
//   admin.html dagi pmStep* bilan bir qoida. Sof funksiyalar (kassa-qadam.test.mjs).
export const CASH_STEP = 500;
export const stepOf = s => { const v = s && s.cashStep; return v == null || !Number.isFinite(Number(v)) || Number(v) < 0 ? CASH_STEP : Number(v); };
// eng yaqin karrali summalar: [] — summa joyida; aks holda [pastkisi (0 bo'lsa — yo'q), yuqorisi]
export function stepNear(v, step) {
  const a = num(v), q = num(step); if (!(q > 0) || !(a > 0) || a % q === 0) return [];
  const lo = Math.floor(a / q) * q; return (lo > 0 ? [lo] : []).concat(lo + q);
}
export function stepErr(v, step) {
  const near = stepNear(v, step); if (!near.length) return '';
  return `Naqd summa ${som(step)}ga karrali bo‘lsin: ${som(v)} emas — ${near.map(som).join(' yoki ')}`;
}
// bir qadamdan kichik sanash farqi: qo'lda bo'lmaydigan pul — hujjati yoziladi, lekin kamomad / ortiqcha deb ogohlantirilmaydi
export const isSmallDiff = (v, step) => num(step) > 0 && num(v) !== 0 && Math.abs(num(v)) < num(step);
// Summa maydoni ostida: karrali bo'lmagan summaga izoh va eng yaqin ikki summa tugmasi (bosilsa — yoziladi). opt: { step(), skip(v) — tekshirilmasin }
function stepBind(el, opt) {
  if (!el) return () => {};
  const box = document.createElement('div'); box.className = 'small'; box.dataset.step = '1'; box.style.cssText = 'display:none;margin-top:6px;color:#B54708;font-weight:600';
  el.insertAdjacentElement('afterend', box);
  const upd = () => {
    const r = amtRead(el.value), v = num(r.v), near = r.err || r.v == null || (opt.skip && opt.skip(v)) ? [] : stepNear(v, opt.step());
    box.style.display = near.length ? '' : 'none';
    box.innerHTML = near.length ? `Naqd pul ${esc(som(opt.step()))}ga karrali bo‘ladi. ` + near.map(n => `<button type="button" class="btn sm" data-stepv="${n}">${esc(som(n))}</button>`).join(' ') : '';
    box.querySelectorAll('[data-stepv]').forEach(b => { b.onclick = ev => { ev.preventDefault(); el.value = amtShow(b.dataset.stepv); el.dispatchEvent(new Event('input', { bubbles: true })); }; });
  };
  el.addEventListener('input', upd); upd();
  return upd;
}
const ST_LBL = { draft: 'Tasdiq kutilmoqda', approved: 'Tasdiqlangan — to‘lanadi', posted: 'O‘tkazilgan', void: 'Bekor qilingan', rejected: 'Rad etilgan', cancelled: 'Bekor qilingan so‘rov' };
const DAY_LBL = { open: 'Ochiq', closed: 'Yopilgan', verified: 'Tekshirilgan' };
const BLOCK_TXT = {
  prev_open: 'Oldingi kun yopilmagan — avval pulni sanab, kunni yoping.',
  day_closed: 'Bugungi kun yopilgan. Yangi hujjat uchun Direktor kunni qayta ochishi kerak.',
  not_started: 'Kassa hali ishga tushirilmagan: Direktor boshlang‘ich qoldiqni kiritishi kerak.',
  clock: 'Server sanasi kassa kunidan orqada — administratorga xabar bering.',
  // ishga-tushirish §9 (ui-5): to'xtatilgan kassa va qayta ishga tushirishni kutayotgan kassa (batafsil matn — draw() da, sana bilan)
  paused: 'Kassa to‘xtatilgan: kassa hujjatlari yozilmaydi. Qayta ishga tushirish — komissiya sanashi bilan (Direktor).',
  restart: 'Kassa qayta ishga tushirish kunini kutmoqda.',
  restart_recount: 'Qayta ishga tushirish sanashidan keyin kassa hujjatisiz naqd yozuv kiritilgan — komissiya pulni qayta sanab, qoldiq qayta kiritilmaguncha birinchi kassa kuni ochilmaydi (Direktor).',
  // state-6: smena topshirish qabul qilinmagan (batafsil — «Smena topshirish» kartasida)
  handover: 'Smena topshirilmoqda: qabul qiluvchi o‘z hisobidan «Qabul qildim» deguncha yoki topshirish bekor qilinguncha kassada hujjat yozilmaydi va kun yopilmaydi.',
};

const $ = s => C.$(s);
// sahifa ctx'i bo'lmasa (node sinovi — sof funksiyalar) — admin.html esc bilan bir xil ekranlash
const esc = s => (C && C.esc) ? C.esc(s) : String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const num = v => Number(v) || 0;
// Pul: «1 234 567 so‘m» (tiyin bo'lsa — «1 234,50 so‘m»). admin.html fmtSom tiyinni noto'g'ri ko'rsatadi, shuning uchun o'zimizniki.
const som = v => { const n = Math.round(num(v) * 100) / 100, a = Math.abs(n), w = Math.floor(a), t = Math.round((a - w) * 100);
  return (n < 0 ? '−' : '') + String(w).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + (t ? ',' + String(t).padStart(2, '0') : '') + ' so‘m'; };
const digits = s => String(s == null ? '' : s).replace(/[^\d]/g, '');
const dmy = d => { const s = String(d || ''); return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : s; };
const hm = ts => { try { return new Date(ts).toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Tashkent' }); } catch (_) { return ''; } };
const newRef = () => 'ks-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 10);
const errText = e => String((e && (e.message || e.code)) || e || 'xato');
const nameOf = uid => (uid && ST.ov && ST.ov.names && ST.ov.names[uid]) || (uid ? '…' : '—');
const me = () => (ST.ov && ST.ov.state && ST.ov.state.me) || {};
// F2.6b: cheklar surati — server 25-reliz va undan keyin, sahifada saqlash funksiyalari bo'lsa (admin.html: finCtx receiptPut / receiptUrl)
const filesOn = () => Number((ST.ov && ST.ov.state && ST.ov.state.version) || 0) >= 25 && typeof C.receiptUrl === 'function';
const rule = op => ((ST.refs && ST.refs.rules) || []).find(r => r.op === op) || null;
const opName = op => { const r = rule(op); return r ? r.nameUz : op; };
const artName = id => { const a = ((ST.refs && ST.refs.articles) || []).find(x => x.id === id); return a ? a.nameUz : (id || ''); };
// Kirim / Chiqim kataklari (egasi, 2026-12-26): ochiq kun — uning jamlari; bugungi kun yopilgan bo'lsa — kun almashguncha o'sha yopilgan kunning
//   muhrlangan jamlari, sanasi bilan; aks holda (yangi kunda hali hujjat yo'q, kassa to'xtatilgan) — 0. Sana — server sanasi (Toshkent). Sof funksiya.
export function flowTiles(od, ld, today) {
  const t = String(today || '').slice(0, 10), day = d => String((d && d.day) || '').slice(0, 10);
  const docs = d => `${num(d.docs)} ta hujjat${num(d.voids) ? `, ${num(d.voids)} tasi bekor` : ''}`;
  if (od) return { rec: num(od.receiptsLive), pay: num(od.payoutsLive), recNote: !t || day(od) === t ? 'bugungi ochiq kun' : `ochiq kun: ${dmy(day(od))}`, payNote: docs(od) };
  if (ld && t && day(ld) >= t) return { rec: num(ld.receipts), pay: num(ld.payouts), recNote: `${dmy(day(ld))} · ${DAY_LBL[ld.status] || ''}`, payNote: `${dmy(day(ld))} · ${docs(ld)}` };
  const none = (t ? dmy(t) + ' · ' : '') + 'ochiq kun yo‘q';
  return { rec: 0, pay: 0, recNote: none, payNote: none };
}
// Shu lahzadagi Toshkent sanasi (UTC+5, yozgi vaqt yo'q): qurilma soat mintaqasiga bog'liq emas.
export const tkDayAt = ms => new Date(ms + 5 * 3600e3).toISOString().slice(0, 10);
const chip = (txt, fg, bg) => `<span class="chip" style="background:${bg};color:${fg};border-color:transparent">${esc(txt)}</span>`;
const stChip = st => chip(ST_LBL[st] || st, ({ posted: '#157347', void: '#B42318', rejected: '#B42318', cancelled: '#667085', approved: '#175CD3', draft: '#B54708' })[st] || '#475467',
  ({ posted: '#E7F6EC', void: '#FDECEC', rejected: '#FDECEC', cancelled: '#F2F4F7', approved: '#E8F1FD', draft: '#FEF3E2' })[st] || '#F2F4F7');
const dayChip = st => chip(DAY_LBL[st] || st, ({ open: '#B54708', closed: '#175CD3', verified: '#157347' })[st] || '#475467', ({ open: '#FEF3E2', closed: '#E8F1FD', verified: '#E7F6EC' })[st] || '#F2F4F7');
const FLD = 'padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;width:100%;background:#fff';
const CHK = 'width:auto;flex:none;padding:0;margin:2px 0 0';   // belgilash katagi: umumiy «input{width:100%}» qoidasi uni cho'zib yubormasin
const lbl = (t, inner, extra) => `<label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;margin-top:8px${extra || ''}">${t}${inner}</label>`;
// pul maydoni (ui-6): mingliklar bo'sh joy bilan, ajratkich va tiyin saqlanadi (amtShow) — raqam bo'lmagan belgi jim o'chirilmaydi
const fmtInput = el => { if (el) el.addEventListener('input', () => { const v = amtShow(el.value); if (v !== el.value) el.value = v; }); };
// KO-3 / statiyalar: davr ichidagi qayta ishga tushirish farqi (texnik dalolatnoma, kassa kitobidan tashqari) — boshi + kirim − chiqim + farq = oxiri
//   (sgnSom — ishorali summa, Z-hisobot bo'limida ta'riflangan)
const restartAdjTxt = v => num(v) ? ` · qayta ishga tushirish farqi (dalolatnoma) <b>${esc(sgnSom(v))}</b>` : '';

// «Kassa ishga tushadigan kun» o'zgarishi (ui-5; ishga-tushirish §9) — qanday amal va qanday tasdiq: sof funksiya (fin-kassa.test.mjs).
//   oldDay — hozirgi sana, newDay — kiritilgani (bo'sh — null), today — server sanasi, desk — asosiy kassa holati (kassa_state('main').desk):
//   started, pausedAt, restart {day, amount, prevClosing, delta, docNo}. Natija: {kind, text}:
//   'stop' — ishlagan kassada kelgan sanani bo'shatish / surish (kassa TO'XTATILADI) yoki tayyorlangan qayta ishga tushirishni bekor qilish;
//   'relaunch' — to'xtatilgan kassani qayta ishga tushirish; 'launch' — ishga tushirish / hali kelmagan sanani o'zgartirish;
//   'block' — avval komissiya sanashi kerak yoki sana qayta ishga tushirish kuniga teng emas (saqlanmaydi); 'none' — tasdiq kerak emas.
//   last — oxirgi YOPILGAN kassa kuni (kassa_state('main').lastDay; ochiq kun bo'lsa — berilmaydi): u qurilma navbatidagi hali
//   o'tkazilmagan (kech kirim orderi hali kelmagan — pendingOpen, state-2) yozuvlar yoki hali kiritilmagan «Q» blankalari (crit-3) bilan
//   yopilgan bo'lsa kassa to'xtatilmaydi (g4b-v1; server ham rad etadi — kassa:rollback_pending).
export function goLiveConfirm(oldDay, newDay, today, desk, last) {
  oldDay = oldDay || null; newDay = newDay || null; desk = desk || {};
  if (oldDay === newDay) return { kind: 'none', text: '' };
  const rs = desk.restart || null, paused = !!desk.pausedAt;
  // set — ishga tushadigan kun allaqachon qayta ishga tushirish kunida (boshqa kun uchun avval uni bo'shatish kerak)
  const notDay = (d, set) => `Qayta ishga tushirish kuni — ${dmy(d)}: ishga tushadigan kun shu sana bo‘ladi. Boshqa sana kerak bo‘lsa — ${set ? 'avval ishga tushadigan kunni bo‘shating (kassa yana to‘xtatiladi), keyin ' : ''}«Qayta ishga tushirish» qoldig‘ini o‘sha sana bilan qayta kiriting.`;
  if (paused) {
    if (!newDay) return { kind: 'none', text: '' };
    if (!rs) return { kind: 'block', text: 'Kassa to‘xtatilgan: avval komissiya sanashi bilan «Qayta ishga tushirish» qoldig‘ini kiriting — ishga tushadigan kun shundan keyin qo‘yiladi.' };
    if (newDay !== rs.day) return { kind: 'block', text: notDay(rs.day, false) };
    return { kind: 'relaunch', text: `Kassa ${dmy(newDay)} dan QAYTA ishga tushsinmi?\n\nKun boshi — komissiya sanagan ${som(rs.amount)} (tizimdagi oxirgi qoldiq ${som(rs.prevClosing)}, farq ${sgnSom(rs.delta)}${rs.docNo ? ' — dalolatnoma D-' + rs.docNo : ''}).\nShu kundan naqd o‘quv to‘lovlari yana faqat kassa orderi va fiskal chek raqami bilan qabul qilinadi.` };
  }
  if (rs) {   // tayyorlangan, hali boshlanmagan qayta ishga tushirish (sana — rs.day)
    if (!newDay) return { kind: 'stop', text: `Qayta ishga tushirish (${dmy(rs.day)}) bekor qilinsinmi?\n\nKassa to‘xtatilgan holatda qoladi: naqd pul kassa hujjatisiz yoziladi, «Kassa»da hujjat yozilmaydi. Qayta ishga tushirish — yana shu oynada o‘sha kun (yoki yangi komissiya sanashi bilan boshqa kun).` };
    return { kind: 'block', text: notDay(rs.day, true) };
  }
  const reached = !!oldDay && !!today && String(oldDay) <= String(today);
  if (reached && (!newDay || newDay > oldDay) && desk.started) {
    // state-2, crit-3: kech kirim orderi hali kelmagan navbat yozuvlari va hali kiritilmagan «Q» blankalari (kun javobidagi pendingOpen;
    //   eski server — pendingCount / pendingSum)
    const po = last && last.pendingOpen, pn = last ? num(po ? po.n : last.pendingCount) : 0, ps = last ? num(po ? po.sum : last.pendingSum) : 0;
    const qn = po ? num(po.paperCount) : 0, qs = po ? num(po.paperSum) : 0;
    if (pn > 0) return { kind: 'block', text: `Kassani to‘xtatib bo‘lmaydi: oxirgi kassa kuni (${dmy(last.day)}) qurilma navbatidagi hali o‘tkazilmagan ${pn} ta yozuv (${som(ps)})${qn ? ` va hali kiritilmagan «Q» blankalari (${qn} ta, ${som(qs)})` : ''} bilan yopilgan — bu pul kassada bor, hisobda hali yo‘q. Avval navbat yuborilsin: kunni qayta oching, qurilmalar navbati o‘tgach kunni qayta sanab yoping (kun tekshirilgan bo‘lsa — navbat keyingi kassa kuniga «kech» tushadi, o‘sha kunni yoping), keyin kassani to‘xtating (ishga-tushirish §9).` };
    if (qn > 0) return { kind: 'block', text: `Kassani to‘xtatib bo‘lmaydi: oxirgi kassa kuni (${dmy(last.day)}) server ishlamagan paytdagi hali kiritilmagan «Q» blankalari (${qn} ta, ${som(qs)}) bilan yopilgan — bu pul kassada bor, hisobda hali yo‘q. Avval «Q» yozuvlarini kiriting (ular yangi kassa kuniga tushadi), o‘sha kunni sanab yoping, keyin kassani to‘xtating (ishga-tushirish §8, §9).` };
    return { kind: 'stop', text: `DIQQAT — KASSANI TO‘XTATISH (ishga-tushirish §9).\n\nKassa ${dmy(oldDay)} dan ishlayapti. Sanani ${newDay ? 'keyinga surish' : 'bo‘shatish'} kassani to‘xtatadi:\n`
      + '• naqd o‘quv to‘lovlari kirim orderisiz va fiskal chek raqamisiz yoziladi; naqd maosh, avans, xarajat va qaytarish — avvalgi (ordersiz) tartibda;\n'
      + '• «Kassa»da yangi hujjat yozilmaydi — kassa nazorati o‘chadi, kassa «Q» blankalari va jurnali bilan ishlaydi (blankalar o‘z raqamlari bilan; tizim raqamlari qayta ishga tushganda davom etadi);\n'
      + '• qayta ishga tushirish — faqat yangi komissiya sanashi bilan: «Qayta ishga tushirish» (sanalgan summa va kun), keyin shu yerda o‘sha kun.\n'
      + (newDay ? `Kiritilgan ${dmy(newDay)} — faqat rejalashtirilgan kun sifatida yoziladi, sana maydoni bo‘sh qoladi.\n` : '')
      + 'Ochiq kassa kuni, qurilma navbatida qolgan («hali o‘tkazilmagan») yozuvlar bilan yopilgan oxirgi kun yoki pul berilmagan so‘rovlar bo‘lsa — tizim to‘xtatmaydi (avval qurilmalar navbati yuborilsin va kun yopilsin, so‘rovlarni bekor qiling yoki pulini bering).\n\nKassa to‘xtatilsinmi?' };
  }
  if (reached && (!newDay || newDay > oldDay)) {   // ishga tushgan deb belgilangan, kassa kuni hali ochilmagan — ishga tushirish bekor qilinadi / suriladi
    return { kind: 'stop', text: `DIQQAT — KASSANI ISHGA TUSHIRISH ${newDay ? 'SURILADI' : 'BEKOR QILINADI'}.\n\nKassa ${dmy(oldDay)} dan ishga tushgan deb belgilangan (kassa kuni hali ochilmagan). ${newDay ? dmy(newDay) + ' gacha' : 'Sana yana qo‘yilguncha'}:\n`
      + '• naqd o‘quv to‘lovlari kirim orderisiz va fiskal chek raqamisiz yoziladi; naqd maosh, avans, xarajat va qaytarish — avvalgi (ordersiz) tartibda; «Kassa»da hujjat yozilmaydi;\n'
      + '• bu oraliqdagi naqd harakat boshlang‘ich qoldiqqa ta’sir qiladi: ishga tushish arafasida komissiya kassani qayta sanaydi va «Boshlang‘ich qoldiq» yangi kun bilan qayta kiritiladi (ishga-tushirish §4).\n\n'
      + (newDay ? 'Ishga tushirish surilsinmi?' : 'Ishga tushirish bekor qilinsinmi?') };
  }
  if (!newDay) return { kind: 'none', text: '' };
  return { kind: 'launch', text: `Kassa ${dmy(newDay)} dan ishga tushsinmi?\n\nShu kundan naqd o‘quv to‘lovlari faqat kassa orderi va fiskal chek raqami bilan qabul qilinadi.` };
}

// Eskirgan qayta ishga tushirish sanashi (g4v-2): sanashdan keyin kiritilgan, sanasi qayta ishga tushirish kunidan oldingi kassa
//   hujjatisiz naqd yozuvlar (kassa_state('main').desk.restart.stale {n, in, out}; countedAt — sanash payti). Server birinchi qayta
//   ochilgan kunni ochmaydi (kassa:restart_recount) — sof funksiya (fin-kassa.test.mjs). today — server sanasi, paused — kassa to'xtatilgan.
const tkDate = ts => { try { return new Date(ts).toLocaleDateString('en-CA', { timeZone: 'Asia/Tashkent' }); } catch (_) { return ''; } };
export function restartStaleTxt(rs, director, today, paused) {
  rs = rs || {}; const st = rs.stale || {};
  const at = rs.countedAt ? ` (${dmy(tkDate(rs.countedAt))} ${hm(rs.countedAt)})` : '';
  const passed = !paused && !!today && !!rs.day && String(today) > String(rs.day);
  return `Qayta ishga tushirish sanashidan${at} keyin kassa hujjatisiz ${num(st.n)} ta naqd yozuv kiritilgan (kirim ${som(st.in)}, chiqim ${som(st.out)}) — ular komissiya sanagan summaga kirmagan. Birinchi kassa kuni ochilmaydi: `
    + (director ? 'komissiya pulni qayta sanaydi, «Qayta ishga tushirish» qoldig‘ini qayta kiriting'
        + (passed ? ' (qayta ishga tushirish kuni o‘tgan — avval «⚙ Sozlamalar»da ishga tushadigan kunni bo‘shating, keyin yangi kun bilan).' : ' (avvalgi dalolatnoma bekor bo‘ladi).')
      : 'Direktor komissiya bilan pulni qayta sanab, qoldiqni qayta kiritadi.');
}

async function call(fn, args) { return await C.rpc(fn, args || {}); }
async function loadOverview() { ST.ov = await call('kassa_overview', { p_desk: ST.desk }); return ST.ov; }
async function loadRefs(force) { if (!ST.refs || force) ST.refs = await call('kassa_refs'); return ST.refs; }
async function loadPeople() { if (!ST.people) ST.people = await call('kassa_people'); return ST.people; }
async function loadStudents() { if (!ST.students) ST.students = await C.students(); return ST.students; }

// ---------------------------------------------------------------- sahifa
export async function renderKassa(ctx) {
  C = ctx;
  ST.refs = null; ST.people = null; ST.students = null;   // bo'lim har ochilganda ma'lumotnomalar yangidan (boshqa foydalanuvchi qo'shgan kontragent va h.k.)
  $('#view').innerHTML = `<div class="page-head"><h2>Kassa</h2><div class="ph-actions" id="ks-actions"></div></div><div id="ks-body"><div class="card"><div class="loading">Yuklanmoqda…</div></div></div>`;
  await reload();
  dayWatch();
}
// Kun almashishi (egasi, 2026-12-26: «Soat almashganda yangilansin»): ochiq turgan sahifa Toshkent vaqti bilan 00:00 dan keyin o'zi yangilanadi.
//   Vaqt — server soatidan (javobdagi state.now bilan qurilma soati farqi — DAY_SKEW), qurilma soati yoki mintaqasi noto'g'ri bo'lsa ham.
//   Uxlagan telefon / yashirin varaq — ochilganda darhol tekshiriladi. Oyna ochiq (kiritilayotgan ma'lumot) yoki boshqa yuklash ketayotgan
//   bo'lsa — keyingi tekshiruvda; internet bo'lmasa eski ko'rinish (sanasi bilan) turadi va qayta uriniladi.
let DAY_SKEW = 0, DAY_TIMER = null, DAY_BOUND = false, OV_BUSY = 0;
const modalOpen = () => { const mb = $('#modal-bg'); return !!(mb && mb.classList.contains('show')); };
function dayTick() {
  if (!C || !$('#ks-body')) { clearInterval(DAY_TIMER); DAY_TIMER = null; return; }
  const today = ST.ov && ST.ov.state && ST.ov.state.today;
  if (!today || OV_BUSY || modalOpen() || tkDayAt(Date.now() + DAY_SKEW) === String(today).slice(0, 10)) return;
  reload(null, true).catch(() => {});
}
function dayWatch() {
  clearInterval(DAY_TIMER); DAY_TIMER = setInterval(dayTick, 15000);
  if (DAY_BOUND) return;
  DAY_BOUND = true;
  document.addEventListener('visibilitychange', () => { if (!document.hidden) dayTick(); });
  ['pageshow', 'focus', 'online'].forEach(e => window.addEventListener(e, dayTick));
}
// ui-11: ketma-ket so'rovlardan faqat OXIRGISINING javobi olinadi (kassa tez almashtirilsa oldingisi kech kelishi mumkin); kassa (ST.desk)
//   javob bilan BIRGA almashadi — kutish paytida sahifa va amallar eski kassa ma'lumoti bilan mos qoladi (boshqa kassaga eski qoldiq
//   yuborilmaydi). desk — almashtirilayotgan kassa (berilmasa — joriy). quiet — kun almashganda o'zi yangilanish: xatoda ko'rinish o'zgarmaydi.
let OV_SEQ = 0;
async function reload(desk, quiet) {
  const body = $('#ks-body'); if (!body) return;
  const want = desk || ST.desk, seq = ++OV_SEQ;
  let ov; OV_BUSY++;
  try { ov = (await Promise.all([call('kassa_overview', { p_desk: want }), loadRefs()]))[0]; }
  catch (e) {
    if (seq !== OV_SEQ || quiet) return;
    const ds = $('#ks-desk'); if (ds) ds.value = ST.desk;   // tanlov ko'rsatilgan ma'lumotdagi kassaga qaytadi
    body.innerHTML = `<div class="card"><div class="empty">Kassa ma’lumotini o‘qib bo‘lmadi: ${esc(errText(e))}</div></div>`; return;
  }
  finally { OV_BUSY--; }
  if (seq !== OV_SEQ) return;                    // eskirgan javob — undan keyin yangi so'rov yuborilgan
  if (quiet && modalOpen()) return;              // kutish paytida oyna ochilgan — ma'lumoti almashtirilmaydi (keyingi dayTick)
  ST.desk = want; ST.ov = ov;
  const at = Date.parse((ov.state && ov.state.now) || ''); DAY_SKEW = Number.isFinite(at) ? at - Date.now() : 0;
  if (!$('#ks-body')) return;                    // boshqa bo'limga o'tilgan
  draw();
  loadControl();                                 // nazorat ro'yxati — alohida so'rov, sahifani kutdirmaydi
}
// Nazorat ro'yxati (RP-06): 2-ro'yxat (Moliya menejeri, buxgalter) va Direktor uchun. Ketma-ket ikki so'rovdan faqat OXIRGISINING
//   javobi ko'rsatiladi (oldingisi kech kelsa — tashlab yuboriladi), aks holda eskirgan holat yangi bo'lib ko'rinishi mumkin.
let CTL_SEQ = 0;
async function loadControl() {
  const m = me(); if (!$('#ks-ctl') || !(m.list2 || m.director)) return;
  const desk = ST.desk, seq = ++CTL_SEQ;
  let c;
  try { c = await call('kassa_checks', { p_desk: desk }); }
  catch (e) {
    if (seq !== CTL_SEQ) return;
    const b = $('#ks-ctl'); if (b) b.innerHTML = `<div class="card" style="padding:14px 18px;margin-bottom:14px"><b>Nazorat ro‘yxati</b><div class="small muted" style="margin-top:6px">O‘qib bo‘lmadi: ${esc(errText(e))}</div></div>`;
    return;
  }
  if (seq !== CTL_SEQ || desk !== ST.desk) return;
  ST.checks = Object.assign(c || {}, { _desk: desk });
  const b2 = $('#ks-ctl'); if (b2) { b2.innerHTML = controlHtml(ST.checks); bindControl(b2); }
}
// Nazorat ro'yxatidagi «✓ Tasdiqlash» (kontragent turi, sec-3): ko'rilgan tur va nom bilan — shu orada o'zgargan bo'lsa server rad etadi.
function bindControl(el) {
  if (!el) return;
  el.querySelectorAll('[data-cpok]').forEach(b => { b.onclick = async ev => {
    ev.preventDefault();
    const kind = b.dataset.cpkind, name = b.dataset.cpname;
    if (!confirm(`«${name}» turi — «${CP_KIND[kind] || kind}» — tasdiqlansinmi?\n\nTasdiqlangach u yuridik shaxs hisoblanmaydi: kassadan naqd to‘lovga Direktor tasdig‘i talab qilinmaydi. Korxona (MChJ, AJ) bo‘lsa — tasdiqlamang, turini o‘zgartiring.`)) return;
    b.disabled = true;
    try { await call('fin_counterparty_confirm', { p_id: b.dataset.cpok, p_kind: kind, p_name: name }); C.toast('Kontragent turi tasdiqlandi ✓'); await loadRefs(true); loadControl(); }
    catch (e) { b.disabled = false; C.toast(errText(e), true); }
  }; });
}
function draw() {
  const s = ST.ov.state, m = me(), od = s.openDay, ld = s.lastDay, started = s.desk && s.desk.started;
  const ready = s.desk && s.desk.startDay && s.desk.openingAmount != null;
  // ishga-tushirish §9 (ui-5): to'xtatilgan kassa va tayyorlangan (hali boshlanmagan) qayta ishga tushirish
  const paused = !!(s.desk && s.desk.pausedAt), rs = (s.desk && s.desk.restart) || null;
  // ---- amallar
  const acts = [];
  const desks = (ST.refs.desks || []);
  if (desks.length > 1 && (m.director || m.list2)) acts.push(`<select id="ks-desk" class="search-inp" style="max-width:170px" title="Kassa">${desks.map(d => `<option value="${esc(d.id)}"${d.id === ST.desk ? ' selected' : ''}>${esc(d.name)}</option>`).join('')}</select>`);
  if (ready && (m.operator || m.director)) acts.push(`<button class="btn gold" id="ks-in">+ Kirim</button>`);
  if (ready && (m.operator || m.director || C.SESSION.role === 'finance_mgr')) acts.push(`<button class="btn ghost2" id="ks-out">+ Chiqim so‘rovi</button>`);
  if (ready && s.kassaGoLive && (m.list2 || m.director)) acts.push(`<button class="btn ghost2" id="ks-adv" title="Hisobdor shaxsning avans hisoboti — qog‘oz hisobot va cheklar bo‘yicha; boshqa 2-ro‘yxat xodimi yoki Direktor tasdiqlaydi">Avans hisoboti</button>`);
  // F2.6: RP-07 — hisobdorlar va hisobdor kartochkasi (server 24+)
  if (started && (m.director || m.list2 || m.operator) && Number(s.version) >= 24) acts.push(`<button class="btn ghost2" id="ks-acc" title="Hisobdorlar (RP-07): hisobot qilinmagan avans, hisobdorga qarzimiz (ortiqcha sarf), eng eski avans yoshi; hisobdor kartochkasi">Hisobdorlar</button>`);
  // state-6: smena topshirish qabul qilinmagan bo'lsa — kunni yopish va yangi topshirish yo'q (kartadagi «Qabul qildim» / «Bekor qilish»)
  const ho = s.handover || null;
  if (od && !ho && (m.operator || m.director || C.SESSION.role === 'finance_mgr')) acts.push(`<button class="btn ghost2" id="ks-close">Kunni yopish</button>`);
  if (od && !ho && (m.operator || m.director)) acts.push(`<button class="btn ghost2" id="ks-hand" title="Smena topshirish-qabul: pul birga sanaladi, qabul qiluvchi o‘z hisobidan qabul qiladi (kun ochiq qoladi)">Smena topshirish</button>`);
  if (m.director || m.list2) acts.push(`<button class="btn ghost2" id="ks-period" title="Davr surati (yil / oy yakuni) va yopilgan davr qulfi">Davr</button>`);
  if (started && (m.director || m.list2 || m.operator)) acts.push(`<button class="btn ghost2" id="ks-ko3" title="KO-3: kirim va chiqim orderlari jurnali — chop etish va Excel">KO-3</button>`);
  if (started && (m.director || m.list2 || m.operator)) acts.push(`<button class="btn ghost2" id="ks-mx" title="Oylik statiya matritsasi (RP-08) — chop etish; buxgalter uchun oylik kassa to‘plami (Excel)">Statiyalar</button>`);
  // reliz 61: kassir hisobotlari — istalgan kunning kunlik hisoboti (RP-02; kassa_day_book — eski serverda ham bor) va oylik hisobot (RP-23)
  if (started && (m.director || m.list2 || m.operator)) acts.push(`<button class="btn ghost2" id="ks-dayrep" title="Istalgan kunning kunlik hisoboti (RP-02): chop etish, kassa kitobi varag‘i (KO-4) va Excel">📄 Kunlik hisobot</button>`);
  if (started && (m.director || m.list2 || m.operator) && reportsOn(s)) acts.push(`<button class="btn ghost2" id="ks-monrep" title="Kassirning oylik hisoboti (RP-23): kunlar, oy jamlari, statiya va operatsiyalar, ogohlantirishlar — chop etish va Excel">📅 Oylik hisobot</button>`);
  if (started && (m.director || m.list2) && Number(s.version) >= 15) acts.push(`<button class="btn ghost2" id="ks-fix" title="Qayta tasnif dalolatnomalari (QT): yopilgan kundagi xarajat orderidagi statiya, oluvchi yoki asos xatosini tuzatish — Direktor tasdig‘i bilan">QT${num(s.pending.fixToApprove) && m.director ? ` (${num(s.pending.fixToApprove)})` : ''}</button>`);
  if (started && (m.operator || m.director || m.list2) && Number(s.version) >= 17) acts.push(`<button class="btn ghost2" id="ks-psheet" title="Xodimning o‘quv yili ish haqi to‘lov qaydnomasi (Sh-8 B17): shu xodimning naqd maosh, avans va qaytimlari — imzo uchun, boshqa xodimlar summalarisiz">Qaydnoma</button>`);
  // F2.12: kassa kitobi — yil muqovasi va varaqlar guvohnomasi (yil oxirida KO-4 1-nusxalari tikiladi; server 21+)
  if (started && (m.director || m.list2 || m.operator) && Number(s.version) >= 21) acts.push(`<button class="btn ghost2" id="ks-book" title="Kassa kitobi: yil muqovasi va varaqlar guvohnomasi (yil oxirida kunlik KO-4 varaqlarining 1-nusxalari tikiladi)">Kitob</button>`);
  if (started && (m.director || m.list2 || m.operator) && Number(s.version) >= 53) acts.push(`<button class="btn ghost2" id="ks-ko4" title="KO-4 imzolari: har yopilgan kun varag‘ini kassir va buxgalter imzolaydi (qog‘ozda yoki ERI bilan)">✍️ KO-4 imzolari</button>`);   // F6.2
  if (started && (m.director || m.list2)) acts.push(`<button class="btn ghost2" id="ks-kpi" title="Haftalik ko‘rsatkichlar (RP-22): o‘z vaqtida yopilgan kunlar, tekshirilmagan, farqlar, EX-49 ulushi, muddati o‘tgan avanslar">KPI</button>`);
  // (tayyorlangan, hali boshlanmagan qayta ishga tushirishda ham — qayta sanash uchun, g4v-2)
  if (ready && (paused || rs) && m.director) acts.push(`<button class="btn gold" id="ks-restart" title="Komissiya sanashi bo‘yicha qayta ishga tushirish qoldig‘i (ishga-tushirish §9)">Qayta ishga tushirish</button>`);
  if (m.director) acts.push(`<button class="btn ghost2" id="ks-set" title="Kassa sozlamalari">⚙ Sozlamalar</button>`);
  $('#ks-actions').innerHTML = acts.join('');

  // ---- ogohlantirishlar
  const warn = [];
  if (s.version != null && Number(s.version) !== SERVER_VER) warn.push(['#B42318', '#FDECEC', Number(s.version) > SERVER_VER
    ? 'Tizim yangilangan, bu sahifa esa eski: sahifani yangilang (Ctrl+Shift+R; telefonda — sahifani yopib qayta oching).'
    : 'Serverdagi kassa moduli bu sahifadan eski relizda — administratorga xabar bering (o‘rnatish to‘liq bajarilmagan).']);
  if (s.blockReason && !(s.blockReason === 'restart_recount' && rs && rs.stale)) warn.push(['#B42318', '#FDECEC', (s.blockReason === 'day_closed' && ld && ld.status === 'verified')   // (restart_recount — batafsil pastda)
    ? 'Bugungi kun yopilgan va tekshirilgan — bugun yangi hujjat yozilmaydi (tekshirilgan kun qayta ochilmaydi).'
    : s.blockReason === 'paused'   // g11 (sql-1): to'xtatilgan kassada ochiq kun qolgan bo'lsa (eski holat) — avval uni yopish («Kunni yopish» tugmasi bor)
      ? (od ? `Kassa to‘xtatilgan (${dmy(s.desk.pausedDay)} dan): kassa hujjatlari yozilmaydi. ${dmy(od.day)} kassa kuni ochiq qolgan — pulni sanab, «Kunni yopish» bilan yoping; qayta ishga tushirish — keyin, yangi komissiya sanashi bilan (ishga-tushirish §9).`
        : `Kassa to‘xtatilgan (${dmy(s.desk.pausedDay)} dan): kassa hujjatlari yozilmaydi, naqd o‘quv to‘lovi kirim orderisiz yozilmoqda. Qayta ishga tushirish — yangi komissiya sanashi bilan${m.director ? ': «Qayta ishga tushirish», keyin «⚙ Sozlamalar»da ishga tushadigan kun' : ' (Direktor)'} (ishga-tushirish §9).`)
      : (s.blockReason === 'restart' && rs ? `Kassa ${dmy(rs.day)} dan qayta ishga tushadi — o‘shangacha hujjat yozilmaydi.` : (BLOCK_TXT[s.blockReason] || s.blockReason))]);
  if (rs) warn.push(['#175CD3', '#E8F1FD', `Qayta ishga tushirish tayyorlangan: ${dmy(rs.day)} dan, kun boshi ${som(rs.amount)} (tizimdagi oxirgi qoldiq ${som(rs.prevClosing)}; farq ${sgnSom(rs.delta)}${rs.docNo ? ' — dalolatnoma D-' + rs.docNo : ''}).`
    + (paused ? (m.director ? ' Endi «⚙ Sozlamalar»da ishga tushadigan kunni shu sanaga qo‘ying.' : ' Ishga tushadigan kunni Direktor belgilaydi.') : '')
    + ' Sanashdan keyin kassa hujjatisiz naqd yozuv kiritilsa — u sanashga kirmaydi: qayta sanash kerak bo‘ladi (aks holda birinchi kassa kuni ochilmaydi).']);
  // g4v-2: sanashdan keyin kiritilgan, sanasi qayta ishga tushirish kunidan oldingi kassa hujjatisiz naqd yozuvlar — server birinchi kunni ochmaydi
  if (rs && rs.stale && num(rs.stale.n) > 0) warn.push(['#B42318', '#FDECEC', restartStaleTxt(rs, m.director, s.today, paused)]);
  if (s.desk && s.desk.isTest) warn.push(['#175CD3', '#E8F1FD', 'Bu — SINOV kassasi: hujjatlari va raqamlari asosiy kassadan alohida, hisobotlarga kirmaydi.']);
  if (!s.kassaGoLive && !paused && !rs) warn.push(['#B54708', '#FEF3E2', 'Kassa hali «ishga tushirilgan» deb belgilanmagan: naqd o‘quv to‘lovlari kassa orderisiz yozilmoqda' + (m.director ? ' («⚙ Sozlamalar» → ishga tushirish sanasi).' : '.')]);
  if (num(s.pending.toApprove) > 0) warn.push(['#175CD3', '#E8F1FD', `Sizning tasdig‘ingizni kutayotgan so‘rovlar: ${s.pending.toApprove} ta.`]);
  if (num(s.pending.fixToApprove) > 0) warn.push(['#175CD3', '#E8F1FD', `Qayta tasnif (QT) so‘rovlari qaroringizni kutmoqda: ${s.pending.fixToApprove} ta — «QT» tugmasi.`]);
  if (num(s.pending.toPay) > 0 && (m.operator || m.director)) warn.push(['#175CD3', '#E8F1FD', `Tasdiqlangan, pul berilishi / qabul qilinishi kerak: ${s.pending.toPay} ta (${som(s.pending.toPaySum)}).`]);
  if (num(s.pending.refundsLate) > 0) warn.push(['#B42318', '#FDECEC', `Direktor tasdiqlagan qaytarish 1 kundan ortiq berilmay turibdi: ${s.pending.refundsLate} ta.`]);
  if (num(s.unverifiedDays) > 0 && (m.list2 || m.director)) warn.push(['#B54708', '#FEF3E2', `Tekshirilmagan (yopilgan) kunlar: ${s.unverifiedDays} ta.`]);
  if (num(s.undecidedShortages) > 0) warn.push(['#B42318', '#FDECEC', `Qarori kutilayotgan kamomad: ${s.undecidedShortages} ta${m.director ? ' — pastda qaror qabul qiling.' : ' (Direktor qarori).'}`]);
  // eslatma (F1.24): avans hisoboti muddati (3 ish kuni) o'tgan hisobdorlar — ismlar nazorat ro'yxatida
  if (s.accOverdue && num(s.accOverdue.n) > 0 && (m.list2 || m.director)) warn.push(['#B54708', '#FEF3E2', `Avans hisoboti muddati o‘tgan hisobdorlar: ${num(s.accOverdue.n)} ta (${som(s.accOverdue.sum)}) — «Avans hisoboti» yoki qaytim; ismlar — nazorat ro‘yxatida.`]);
  if (s.lockedThrough && (m.director || m.list2)) warn.push(['#475467', '#F2F4F7', `Davr ${dmy(s.lockedThrough)} gacha yopilgan: shu sanagacha ${lockScope(s.version)}.`]);
  if (s.limit && s.limit.exceeded) warn.push(['#B54708', '#FEF3E2', `Kassa qoldig‘i limitdan (${som(s.limit.cashLimit)}) oshgan — ortiqchasini bankka topshiring.`]);
  // Sh-8 B15: bankka topshirish (inkassatsiya) kuni — jadval «⚙ Sozlamalar»da (standart — juma); sinov kassasida va hujjat yozib
  //   bo'lmaydigan holatda (kun yopilgan, kecha yopilmagan, smena topshirilmoqda …) — yo'q: o'tkazib yuborilgani — nazorat ro'yxatida
  const dep = s.deposit;
  if (started && !paused && !s.blockReason && !(s.desk && s.desk.isTest) && dep && dep.today && !dep.doneToday && num(dep.amount) > 0 && (m.operator || m.director || m.list2)) warn.push(['#175CD3', '#E8F1FD', depositTxt(dep, s.balance)]);
  const warnHtml = warn.map(w => `<div class="small" style="margin-bottom:8px;color:${w[0]};background:${w[1]};border-radius:10px;padding:10px 12px;font-weight:600">${esc(w[2])}</div>`).join('');

  // ---- kun kartasi
  let top;
  if (!ready) {
    top = `<div class="card"><div class="empty">Kassa hali ishga tushirilmagan.<br><span class="small muted">Birinchi kassa kunidan oldin komissiya kassadagi pulni sanaydi va Direktor shu summani boshlang‘ich qoldiq sifatida kiritadi.</span>
      ${m.director ? '<div style="margin-top:12px"><button class="btn gold" id="ks-opening">Boshlang‘ich qoldiqni kiritish</button></div>' : ''}</div></div>`;
  } else {
    const d = od || ld;
    const opening = od ? od.opening : (rs ? rs.amount : (ld ? ld.closing : s.desk.openingAmount));
    const fl = flowTiles(od, ld, s.today);
    top = `<div class="acc-kpis">
      <div class="acc-kpi teal"><div><div class="k-l">${od ? 'Kun boshi' : (rs ? 'Qayta ishga tushirish qoldig‘i' : 'Oxirgi qoldiq')}</div><div class="k-v">${esc(som(opening))}</div><div class="k-d">${od ? esc(dmy(od.day)) + ' · ' + DAY_LBL.open : (rs ? esc(dmy(rs.day)) + ' dan · komissiya sanashi' : (ld ? esc(dmy(ld.day)) + ' · ' + (DAY_LBL[ld.status] || '') : 'boshlang‘ich qoldiq'))}</div></div></div>
      <div class="acc-kpi pos"><div><div class="k-l">Kirim</div><div class="k-v">${esc(som(fl.rec))}</div><div class="k-d">${esc(fl.recNote)}</div></div></div>
      <div class="acc-kpi neg"><div><div class="k-l">Chiqim</div><div class="k-v">${esc(som(fl.pay))}</div><div class="k-d">${esc(fl.payNote)}</div></div></div>
      <div class="acc-kpi gold"><div><div class="k-l">Kassadagi qoldiq</div><div class="k-v">${esc(som(s.balance))}</div><div class="k-d">${od && od.cashierUid ? 'kassir: ' + esc(od.cashierName || nameOf(od.cashierUid)) : (!started && m.director ? '<a href="#" id="ks-opening">boshlang‘ich qoldiqni o‘zgartirish</a>' : '&nbsp;')}</div></div></div>
    </div>`;
  }

  // ---- bugungi hujjatlar
  const docs = ST.ov.docs || [];
  const docRows = docs.map(d => {
    // bekor qilinadi: qo'lda kiritilganlar, naqd o'quv to'lovi va naqd maosh orderi (bog'langan yozuv ham teskari bo'ladi); qaytarish — yo'q;
    //   kassir — smena topshirishda sanalgan o'z orderini ham emas (g6v-2)
    const canVoid = canVoidDoc(d, m, od);
    const isIn = d.form === 'KO1';
    return `<tr${d.status === 'void' ? ' style="opacity:.55"' : ''}>
      <td data-label="№"><b>${isIn ? 'K' : 'Ch'}-${esc(String(d.no))}</b><div class="small muted">${esc(hm(d.postedAt))}</div></td>
      <td data-label="Operatsiya">${esc(opName(d.op))}${d.late ? ' ' + chip('kech', '#B54708', '#FEF3E2') : ''}${d.fiscalExempt ? ' ' + chip('fiskal cheksiz', '#B42318', '#FDECEC') : ''}<div class="small muted">${esc((d.lines || []).filter(l => l.cash).map(l => (isIn ? l.credit : l.debit) + (l.articleId ? ' · ' + l.articleId : '')).filter((v, i, a) => a.indexOf(v) === i).join(', '))}</div></td>
      <td data-label="${isIn ? 'Kimdan' : 'Kimga'}">${esc(d.partyName || '—')}<div class="small muted">${esc(d.basis || '')}</div></td>
      <td data-label="Kirim" style="text-align:right;white-space:nowrap">${isIn ? (d.status === 'void' ? '<s>' + esc(som(d.amount)) + '</s>' : '<b>' + esc(som(d.amount)) + '</b>') : ''}</td>
      <td data-label="Chiqim" style="text-align:right;white-space:nowrap">${!isIn ? (d.status === 'void' ? '<s>' + esc(som(d.amount)) + '</s>' : '<b>' + esc(som(d.amount)) + '</b>') : ''}</td>
      <td data-label="Holat">${stChip(d.status)}${d.status === 'void' && d.voidReason ? `<div class="small muted">${esc(d.voidReason)}</div>` : ''}<div class="small muted">${d.isSystem ? 'tizim' : esc(d.postedByName || nameOf(d.postedBy))}</div></td>
      <td data-label="" style="white-space:nowrap"><button class="btn sm" data-print="${esc(d.id)}" title="Orderni chop etish">🖨</button>${psheetBtn(d, s)}${canVoid ? ` <button class="btn sm danger" data-void="${esc(d.id)}">Bekor</button>` : ''}</td></tr>`;
  }).join('');
  const docsHtml = ready ? `<div class="card" style="padding:14px 18px;margin-bottom:14px"><div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:8px"><b>${od ? 'Ochiq kun hujjatlari — ' + esc(dmy(od.day)) : 'Ochiq kun yo‘q'}</b>${od ? `<span style="display:flex;gap:6px;flex-wrap:wrap"><button class="btn sm" data-report="${esc(od.day)}" title="Kunlik hisobot: kimdan / kimga qancha">🖨 Kunlik hisobot</button><button class="btn sm" data-book="${esc(od.day)}">🖨 Kassa kitobi varag‘i (qoralama)</button></span>` : ''}</div>
    ${docs.length ? `<div class="tablewrap"><table><thead><tr><th>№</th><th>Operatsiya</th><th>Kimdan / kimga</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th><th>Holat</th><th></th></tr></thead><tbody>${docRows}</tbody></table></div>`
      : `<div class="empty">${od ? 'Bu kunda hali hujjat yo‘q.' : 'Birinchi hujjat bilan yangi kun ochiladi (kun boshi = oxirgi qoldiq).'}</div>`}</div>` : '';

  // ---- so'rovlar
  const reqs = ST.ov.requests || [];
  const reqRows = reqs.map(d => {
    const mine = d.requestedBy === m.uid, adv = d.op === 'nc_adv_report';
    const canAppr = canApproveDoc(d, m);   // F2.6: avans hisoboti — kirituvchidan boshqa 2-ro'yxat xodimi yoki Direktor (hisobdor emas)
    const canRej = d.status === 'draft' && (m.list2 || m.director);
    const canPay = canPayDoc(d, m);   // tasdiqlangan qaytarish ham shu yerdan beriladi; o'zi tasdiqlagan so'rov puli — yo'q (sec-5)
    const canCancel = mine || m.director;
    const need = [];
    if (adv) need.push('… tasdiq: boshqa 2-ro‘yxat xodimi yoki Direktor (hisobdor emas)');
    else {
      if (d.needsList2) need.push(d.approvedBy ? '✓ moliya: ' + nameOf(d.approvedBy) : '… moliya (2-ro‘yxat) tasdig‘i');
      if (d.needsDirector) need.push(d.dirApprovedBy ? '✓ Direktor' : '… Direktor tasdig‘i');
    }
    const lineTxt = reqLineTxt(d), over = adv ? advOver(d) : 0;
    return `<tr${adv ? ` data-advreq="${esc(d.id)}"` : ''}>
      <td data-label="Tur">${adv ? 'Dalolatnoma' : d.form === 'KO1' ? 'Kirim' : 'Chiqim'}<div class="small muted">${esc(dmy(tkDate(d.requestedAt || d.createdAt)))}</div></td>
      <td data-label="Operatsiya">${esc(opName(d.op))}<div class="small muted">${esc(lineTxt)}</div>${over > 0 ? `<div class="small" style="color:#B54708;font-weight:700">ortiqcha sarf ${esc(som(over))} — hisobdorga qarzimiz</div>` : ''}</td>
      <td data-label="${adv ? 'Hisobdor' : d.form === 'KO1' ? 'Kimdan' : 'Kimga'}">${esc(d.partyName || '—')}<div class="small muted">${esc(d.basis || (d.noBasis ? 'asos hujjatisiz' : ''))}</div></td>
      <td data-label="Summa" style="text-align:right;white-space:nowrap"><b>${esc(som(d.amount))}</b></td>
      <td data-label="Holat">${stChip(d.status)}<div class="small muted">so‘radi: ${esc(nameOf(d.requestedBy))}</div><div class="small muted">${esc(need.join(' · '))}</div></td>
      <td data-label="" style="white-space:nowrap">${adv && filesOn() && (m.list2 || m.director) ? `<button class="btn sm" data-advfiles="${esc(d.id)}" title="Cheklar surati">📎${num(d.filesN) ? ' ' + esc(String(num(d.filesN))) : ''}</button> ` : ''}${canAppr ? `<button class="btn sm gold" data-appr="${esc(d.id)}">Tasdiqlash</button> ` : ''}${canPay ? `<button class="btn sm gold" data-pay="${esc(d.id)}">${d.form === 'KO1' ? 'Qabul qilish' : 'Pulni berish'}</button> ` : ''}${canRej ? `<button class="btn sm danger" data-rej="${esc(d.id)}">Rad etish</button> ` : ''}${canCancel ? `<button class="btn sm" data-cancel="${esc(d.id)}">Bekor qilish</button>` : ''}</td></tr>`;
  }).join('');
  const reqHtml = reqs.length ? `<div class="card" style="padding:14px 18px;margin-bottom:14px"><b>So‘rovlar (pul hali berilmagan / qabul qilinmagan) va tasdiq kutayotgan avans hisobotlari</b><div class="small muted" style="margin:2px 0 8px">Chiqim faqat tasdiqdan keyin beriladi: 2-ro‘yxat (Moliya menejeri / buxgalter), ${esc(som(s.t1))}dan katta summada — Direktor ham. Avans hisobotini kirituvchidan boshqa 2-ro‘yxat xodimi yoki Direktor tasdiqlaydi — tasdiq bilan o‘tkaziladi.</div>
    <div class="tablewrap"><table><thead><tr><th>Tur</th><th>Operatsiya</th><th>Kimdan / kimga</th><th style="text-align:right">Summa</th><th>Holat</th><th></th></tr></thead><tbody>${reqRows}</tbody></table></div></div>` : '';

  // ---- kamomadlar (Direktor qarori)
  const sh = ST.ov.shortages || [];
  // sec-2: kassa egasi (kun kassiri) va pulni sanagan xodim alohida (ismlar — sanash paytidagi); smenada — qabul qiluvchi ham
  const shWho = x => { const nm = u => (u && x.names && x.names[u]) || nameOf(u);
    return esc(x.cashierUid ? nm(x.cashierUid) : 'aniqlanmagan') + (x.countedBy && x.countedBy !== x.cashierUid ? `<div class="small muted">sanadi: ${esc(nm(x.countedBy))} (kassir o‘rniga)</div>` : '')
      + (x.kind === 'handover' ? `<div class="small muted">smena topshirishda${x.toUid ? ' → ' + esc(nm(x.toUid)) : ''}</div>` : ''); };
  const shHtml = sh.length ? `<div class="card" style="padding:14px 18px;margin-bottom:14px"><b>${num(s.undecidedShortages) ? 'Qarori kutilayotgan kamomadlar' : 'Mayda farqlar'}</b>${num(s.undecidedShortages) ? '' : `<div class="small muted" style="margin-top:2px">${esc(som(stepOf(s)))}dan kam — qo‘lda bo‘lmaydigan pul. Shoshilinch emas: Direktor xohlagan payti hisobdan chiqaradi.</div>`}
    <div class="tablewrap"><table><thead><tr><th>Kun</th><th>Hujjat</th><th>Kassir</th><th style="text-align:right">Summa</th><th></th></tr></thead><tbody>${sh.map(x => `<tr>
      <td data-label="Kun">${esc(dmy(x.day))}</td><td data-label="Hujjat">Ch-${esc(String(x.no))}</td><td data-label="Kassir">${shWho(x)}</td>
      <td data-label="Summa" style="text-align:right"><b>${esc(som(x.amount))}</b></td>
      <td data-label="">${m.director ? `<button class="btn sm gold" data-decide="${esc(x.id)}">Qaror</button>` : '<span class="small muted">Direktor qarori</span>'}</td></tr>`).join('')}</tbody></table></div></div>` : '';

  // ---- kunlar
  const days = ST.ov.days || [];
  const lastId = days.length ? days[0].id : null;
  const zOp = !(s.desk && s.desk.isTest) && (m.operator || m.director || C.SESSION.role === 'finance_mgr');   // Z-hisobotni kiritadi / tuzatadi
  const dayRows = days.map(d => {
    const closed = d.status !== 'open', zt = closed ? zText(d.z) : '', zBad = closed && d.z && d.z.applies && d.z.ok === false;
    return `<tr>
      <td data-label="Kun"><b>${esc(dmy(d.day))}</b>${num(d.reopenCount) ? `<div class="small muted">qayta ochilgan: ${esc(String(d.reopenCount))}</div>` : ''}</td>
      <td data-label="Kun boshi" style="text-align:right">${esc(som(d.opening))}</td>
      <td data-label="Kirim" style="text-align:right">${esc(som(closed ? d.receipts : d.receiptsLive))}</td>
      <td data-label="Chiqim" style="text-align:right">${esc(som(closed ? d.payouts : d.payoutsLive))}</td>
      <td data-label="Kun oxiri" style="text-align:right"><b>${esc(som(closed ? d.closing : d.balance))}</b></td>
      <td data-label="Farq" style="text-align:right">${closed ? (num(d.diff) === 0 ? '—' : isSmallDiff(d.diff, stepOf(s)) ? `<span class="muted" title="${esc(som(stepOf(s)))}dan kam — mayda farq">${num(d.diff) > 0 ? '+' : ''}${esc(som(d.diff))}</span>` : `<span style="color:${num(d.diff) < 0 ? '#B42318' : '#B54708'};font-weight:700">${num(d.diff) > 0 ? '+' : ''}${esc(som(d.diff))}</span>`) : ''}${(d.handoverDiffs || []).filter(x => num(x)).length ? `<div class="small" style="color:#B54708">smenada ${esc((d.handoverDiffs || []).filter(x => num(x)).map(sgnS).join(', '))}</div>` : ''}</td>
      <td data-label="Holat"><div>${dayChip(d.status)}<div class="small muted">${closed ? 'yopdi: ' + esc(d.closedByName || nameOf(d.closedBy)) : 'kassir: ' + esc(d.cashierName || nameOf(d.cashierUid))}${d.status === 'verified' ? '<br>tekshirdi: ' + esc(d.verifiedByName || nameOf(d.verifiedBy)) : ''}</div>${closed && pendingText(d.pendingOpen) ? `<div class="small" data-pend="${esc(d.day)}" style="color:#B54708">hali o‘tkazilmagan: ${esc(pendingText(d.pendingOpen))}</div>` : ''}${zt ? `<div class="small" data-zst="${esc(d.day)}" style="${zBad ? (d.status === 'closed' ? 'color:#B42318;font-weight:700' : 'color:#B54708') : 'color:var(--muted)'}">Z: ${esc(zt)}</div>` : ''}${closed && d.invKind ? `<div class="small" data-inv="${esc(d.day)}" style="color:#157347;font-weight:700">INV-16: ${d.invKind === 'yearly' ? 'yillik' : 'oylik'} komissiya inventarizatsiyasi</div>` : ''}</div></td>
      <td data-label="" style="white-space:nowrap"><button class="btn sm" data-view="${esc(d.day)}" title="Kun hujjatlari, sanashlar, jurnal">Ko‘rish</button> <button class="btn sm" data-book="${esc(d.day)}" title="Kassa kitobi varag‘i (KO-4)">🖨 KO-4</button>${d.status === 'closed' && zOp && !(d.z && d.z.off) ? ` <button class="btn sm" data-zrep="${esc(d.day)}" title="Onlayn kassa Z-hisobotini kiritish / tuzatish">Z</button>` : ''}${d.status === 'closed' && (m.list2 || m.director) ? ` <button class="btn sm gold" data-verify="${esc(d.day)}">Tekshirish</button>` : ''}${d.status === 'closed' && m.director && d.id === lastId ? ` <button class="btn sm danger" data-reopen="${esc(d.day)}">Qayta ochish</button>` : ''}</td></tr>`;
  }).join('');
  const daysHtml = days.length ? `<div class="card" style="padding:14px 18px"><b>Kassa kunlari</b><div class="small muted" style="margin:2px 0 8px">Kun oxiri = kun boshi + kirim − chiqim. Kun faqat pul sanalgach yopiladi; farq shu kunning hujjati bo‘lib yoziladi.${days.length >= 31 ? ' Ro‘yxatda — oxirgi 31 kun; oldingi kunlar hisoboti — «📄 Kunlik hisobot».' : ''}</div>
    <div class="tablewrap"><table><thead><tr><th>Kun</th><th style="text-align:right">Kun boshi</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th><th style="text-align:right">Kun oxiri</th><th style="text-align:right">Farq</th><th>Holat</th><th></th></tr></thead><tbody>${dayRows}</tbody></table></div></div>` : '';

  const ctlHtml = (m.list2 || m.director) && ready ? `<div id="ks-ctl">${ST.checks && ST.checks._desk === ST.desk ? controlHtml(ST.checks, true) : ''}</div>` : '';

  // ---- kutilayotgan smena topshirish (state-6): qabul qiluvchiga «Smenani qabul qilish», topshiruvchi va Direktorga «Bekor qilish»
  let hoHtml = '';
  if (ho) {
    const hr = handoverRole(ho, m), hn = u => (u && ho.names && ho.names[u]) || nameOf(u), d0 = num(ho.diff);
    const sum = `sanalgan <b>${esc(som(ho.counted))}</b> (hisobda ${esc(som(ho.expected))}${num(ho.pendingSum) ? ', hali o‘tkazilmagan ' + esc(som(ho.pendingSum)) + ((ho.pendingRefs || []).length ? ` — ${(ho.pendingRefs || []).length} ta navbat yozuvi` : '') : ''}) · `
      + (d0 === 0 ? 'farq yo‘q' : isSmallDiff(d0, stepOf(s)) ? esc(smallDiffText(d0, stepOf(s))) : `<b style="color:${d0 < 0 ? '#B42318' : '#B54708'}">${d0 < 0 ? 'KAMOMAD ' + esc(som(-d0)) : 'ORTIQCHA ' + esc(som(d0))}</b>`);
    // g9 (g6 qoldig'i): bugun emas (kechasi qolib ketgan) — vaqt sanasi bilan
    const hoAt = tkDate(ho.createdAt) && tkDate(ho.createdAt) !== String(s.today || '') ? dmy(tkDate(ho.createdAt)) + ' ' + hm(ho.createdAt) : hm(ho.createdAt);
    const who = `${esc(ho.fromUid ? hn(ho.fromUid) : '—')} → <b>${esc(hn(ho.toUid))}</b>${ho.byUid && ho.byUid !== ho.fromUid ? ` · sanadi: ${esc(hn(ho.byUid))} (komissiya bilan)` : ''} · ${esc(hoAt)}`;
    hoHtml = `<div class="card" id="ks-ho" style="padding:14px 18px;margin-bottom:14px;border-color:#F5C26B">
      <b>${hr.receiver ? 'Smenani qabul qilish' : 'Smena topshirish — qabul kutilmoqda'}</b>
      <div class="small" style="margin-top:6px">${who}</div><div class="small" style="margin-top:4px">${sum}</div>
      <div class="small muted" style="margin-top:6px">${hr.receiver ? 'Pulni birga sanang. «Qabul qildim» — kassa siz zimmangizda; farq bo‘lsa, shu kun hujjati topshiruvchi (kassa egasi) nomidan yoziladi. Summa mos kelmasa — «Rad etish» (sababi bilan).'
        : 'Qabul qiluvchi o‘z hisobidan «Qabul qildim» deguncha yoki topshirish bekor qilinguncha kassada hujjat yozilmaydi va kun yopilmaydi.'}</div>
      ${hr.canAccept || hr.canCancel ? `<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:10px">${hr.canAccept ? `<button class="btn sm gold" data-hoacc="${esc(ho.id)}">Qabul qildim</button>` : ''}${hr.canCancel ? `<button class="btn sm danger" data-horej="${esc(ho.id)}">${hr.receiver && !hr.giver ? 'Rad etish' : 'Bekor qilish'}</button>` : ''}</div>` : ''}</div>`;
  }

  // ---- naqdsiz dalolatnomalar: kassa kitobiga kirmaydi (boshlang'ich qoldiq, kamomad bo'yicha qaror, o'zaro hisob)
  const actDocs = ST.ov.acts || [];
  const actRows = actDocs.map(d => { const v = d.status === 'void';
    const canVoid = m.director && d.op === 'nc_offset' && d.status === 'posted' && String(d.businessDay) === String(s.today);   // o'zaro hisob — faqat shu kunda, Direktor
    const canVoidAdv = (m.list2 || m.director) && d.op === 'nc_adv_report' && d.status === 'posted' && String(d.businessDay) === String(s.today);   // avans hisoboti — shu kunda
    return `<tr${v ? ' style="opacity:.55"' : ''}>
      <td data-label="№"><b>${esc(({ OFS: 'O‘H', ADV: 'A' })[d.series] || 'D')}-${esc(String(d.no))}</b><div class="small muted">${esc(dmy(d.businessDay))}</div></td>
      <td data-label="Tur">${esc(opName(d.op))}</td>
      <td data-label="Tomon / asos"><div>${esc(d.partyName || '—')}<div class="small muted">${esc(d.basis || '')}</div></div></td>
      <td data-label="Summa" style="text-align:right;white-space:nowrap">${v ? '<s>' + esc(som(d.amount)) + '</s>' : '<b>' + esc(som(d.amount)) + '</b>'}</td>
      <td data-label="Holat">${v ? stChip('void') + (d.voidReason ? `<div class="small muted">${esc(d.voidReason)}</div>` : '') : `<span class="small muted">${esc(d.postedByName || nameOf(d.postedBy))}</span>`}</td>
      <td data-label="" style="white-space:nowrap"><button class="btn sm" data-print="${esc(d.id)}" title="Dalolatnomani chop etish">🖨</button>${d.op === 'nc_adv_report' && filesOn() && (m.list2 || m.director) ? ` <button class="btn sm" data-advfiles="${esc(d.id)}" title="Cheklar surati">📎${num(d.filesN) ? ' ' + esc(String(num(d.filesN))) : ''}</button>` : ''}${canVoid ? ` <button class="btn sm danger" data-ofsvoid="${esc(d.id)}">Bekor</button>` : ''}${canVoidAdv ? ` <button class="btn sm danger" data-advvoid="${esc(d.id)}">Bekor</button>` : ''}</td></tr>`; }).join('');
  const actsHtml = actDocs.length ? `<div class="card" style="padding:14px 18px;margin-top:14px" id="ks-acts"><b>Naqdsiz dalolatnomalar</b><div class="small muted" style="margin:2px 0 8px">Kassa kitobiga kirmaydi: boshlang‘ich qoldiq, kamomad bo‘yicha qaror, o‘zaro hisob (ish haqidan o‘quv to‘lovi — «Maosh berish» oynasida, faqat Direktor), avans hisoboti. Oxirgi 3 oy.</div>
    <div class="tablewrap"><table><thead><tr><th>№</th><th>Tur</th><th>Tomon / asos</th><th style="text-align:right">Summa</th><th>Holat</th><th></th></tr></thead><tbody>${actRows}</tbody></table></div></div>` : '';
  $('#ks-body').innerHTML = warnHtml + hoHtml + top + docsHtml + reqHtml + shHtml + ctlHtml + daysHtml + actsHtml;
  bind();
}
function bind() {
  const on = (sel, fn) => { const el = $(sel); if (el) el.onclick = fn; };
  const each = (attr, fn) => $('#ks-body').querySelectorAll('[' + attr + ']').forEach(b => { b.onclick = ev => { ev.preventDefault(); fn(b.getAttribute(attr), b); }; });
  on('#ks-in', () => openDocForm('KO1'));
  on('#ks-out', () => openDocForm('KO2'));
  on('#ks-close', openCloseForm);
  on('#ks-hand', openHandoverForm);
  on('#ks-set', openSettings);
  on('#ks-period', openPeriodForm);
  on('#ks-ko3', () => openJournal());
  on('#ks-mx', openMatrix);
  on('#ks-dayrep', () => openDayReport());
  on('#ks-monrep', () => openMonthReport());
  on('#ks-kpi', openKpi);
  on('#ks-book', openBookCover);
  on('#ks-ko4', () => import('./fin-ko4.js').then(mm => mm.openKo4(C, { today: ST.ov && ST.ov.today, desk: ST.desk })).catch(e => C.toast('Xatolik: ' + ((e && e.message) || e))));   // F6.2
  on('#ks-fix', () => openFixList('pending'));
  on('#ks-psheet', () => openPaySheet());
  each('data-psheet', (ref, b) => printPaySheet(ref, Number(b.dataset.psyear) || null));
  on('#ks-adv', openAdvForm);
  on('#ks-acc', openAccList);
  on('#ks-opening', ev => { if (ev && ev.preventDefault) ev.preventDefault(); openOpeningForm(); });
  on('#ks-restart', openRestartForm);
  const ds = $('#ks-desk'); if (ds) ds.onchange = () => { reload(ds.value); };   // ui-11: kassa javob bilan birga almashadi
  each('data-void', id => ask('Hujjatni bekor qilish', 'Bekor qilish sababi (kamida 5 belgi). Hujjat raqami saqlanadi va «bekor qilingan» deb belgilanadi.', 5, r => act('kassa_doc_void', { p_id: id, p_reason: r }, 'Hujjat bekor qilindi')));
  each('data-appr', id => { const d = (ST.ov.requests || []).find(x => x.id === id) || {};
    if (d.op === 'nc_adv_report') {   // F2.6: tasdiq bilan o'tkaziladi (raqam, xarajatlar, qoldiq); keyin — chop etish taklifi
      if (confirm(advApproveText(d))) act('kassa_doc_approve', { p_id: id }, r => `Avans hisoboti tasdiqlandi — A-${(r && r.no) || ''}`, r => offerAdvPrint(r));
      return;
    }
    if (confirm('Bu so‘rov tasdiqlansinmi?')) act('kassa_doc_approve', { p_id: id }, 'Tasdiqlandi'); });
  each('data-rej', id => ask('So‘rovni rad etish', 'Rad etish sababi', 3, r => act('kassa_doc_reject', { p_id: id, p_reason: r }, 'Rad etildi')));
  each('data-cancel', id => ask('So‘rovni bekor qilish', 'Sababi', 3, r => act('kassa_doc_cancel', { p_id: id, p_reason: r }, 'So‘rov bekor qilindi')));
  each('data-pay', (id, b) => { const d = (ST.ov.requests || []).find(x => x.id === id); if (!d) return;
    if (!confirm(`${d.form === 'KO1' ? 'Pul QABUL QILINDI' : 'Pul BERILDI'} deb belgilansinmi?\n\n${opName(d.op)} — ${d.partyName || ''}\n${som(d.amount)}${stepNear(d.amount, stepOf(ST.ov.state)).length ? '\n(summa ' + som(stepOf(ST.ov.state)) + 'ga karrali emas — qo‘lda aynan shuncha pul bo‘lmaydi; kerak bo‘lsa so‘rovni bekor qilib, qaytadan yozing)' : ''}\n\nHujjatga raqam beriladi va kassa qoldig‘i o‘zgaradi.`)) return;
    b.disabled = true; act('kassa_doc_pay', { p_id: id }, d.form === 'KO1' ? 'Kirim o‘tkazildi' : 'Chiqim o‘tkazildi', r => offerPrint(r)); });
  each('data-print', id => printDoc(id));
  each('data-book', day => printBook(day));
  each('data-report', day => printReport(day));
  each('data-view', day => openDayView(day));
  each('data-verify', day => openVerifyForm(day));
  each('data-zrep', day => openZForm(day));
  each('data-reopen', day => ask('Kunni qayta ochish — ' + dmy(day), 'Sababi (kamida 5 belgi). Sanash farqi hujjati bekor bo‘ladi, kun qayta sanab yopiladi.', 5, r => act('kassa_day_reopen', { p_desk: ST.desk, p_day: day, p_reason: r }, 'Kun qayta ochildi')));
  each('data-decide', id => openDecideForm(id));
  each('data-hoacc', id => acceptHandover(id));
  each('data-horej', id => { const h = ST.ov.state.handover || {}, rej = h.toUid === me().uid && h.byUid !== me().uid && h.fromUid !== me().uid;
    ask(rej ? 'Smenani qabul qilmaslik (rad etish)' : 'Smena topshirishni bekor qilish', rej ? 'Sababi (masalan: sanalgan summa mos emas). Topshiruvchi pulni qayta sanab, yangidan topshiradi.' : 'Sababi. Kassa egasi o‘zgarmaydi, hujjat yozilmaydi.', 3,
      r => act('kassa_handover_cancel', { p_id: id, p_reason: r }, rej ? 'Smena qabul qilinmadi (rad etildi)' : 'Smena topshirish bekor qilindi')); });
  each('data-ofsvoid', id => ask('O‘zaro hisobni bekor qilish', 'Sababi (kamida 5 belgi). O‘quv to‘lovi teskari qilinadi, maosh to‘lovi olib tashlanadi; dalolatnoma raqami saqlanadi. Faqat rasmiylashtirilgan kunning o‘zida.', 5,
    r => act('kassa_offset_void', { p_id: id, p_reason: r }, 'O‘zaro hisob bekor qilindi')));
  each('data-advfiles', id => { const d = (ST.ov.requests || []).concat(ST.ov.acts || []).find(x => x.id === id); if (d) openAdvFiles(d); });
  each('data-advvoid', id => ask('Avans hisobotini bekor qilish', 'Sababi (kamida 5 belgi). Xarajatlar «Buxgalteriya»dan olib tashlanadi, hisobdordagi qoldiq tiklanadi; dalolatnoma raqami saqlanadi. Faqat kiritilgan kunning o‘zida.', 5,
    r => act('kassa_adv_report_void', { p_id: id, p_reason: r }, 'Avans hisoboti bekor qilindi')));
  bindControl($('#ks-ctl'));   // nazorat ro'yxati (oldingi yuklash ma'lumoti bilan chizilgan bo'lsa)
}
// Server amali: bajaradi, xabar beradi, sahifani yangilaydi. Xato — serverning o'zbekcha matni bilan.
//   ok = false — server rad etdi, lekin holatni saqlab qoldi (kassa_doc_pay: so'rov Direktor tasdig'iga qaytarildi, sec-3): matn — message.
//   okMsg — matn yoki javobdan matn tuzadigan funksiya (masalan, server hisoblagan farq); onErr(e) — true qaytarsa, xatoni o'zi hal qilgan.
async function act(fn, args, okMsg, after, onErr) {
  try {
    const r = await call(fn, args);
    if (r && r.ok === false) { C.toast(String(r.message || 'Rad etildi'), true); C.closeModal(); await reload().catch(() => {}); if (C.onChange) C.onChange(); return null; }
    C.toast((typeof okMsg === 'function' ? okMsg(r) : okMsg) + (r && r.dup ? ' (avval bajarilgan)' : '') + ' ✓'); C.closeModal(); await reload(); if (after) after(r); if (C.onChange) C.onChange(); return r;
  }
  catch (e) { if (onErr && await onErr(e)) return null; C.toast(errText(e), true); await reload().catch(() => {}); return null; }
}
// state-2: oyna ochilgandan keyin kassa qoldig'i o'zgargan (server — kassa:stale; masalan, qurilma navbati shu orada o'tgan): xabar,
//   oyna yangi qoldiq va navbat bilan qayta ochiladi — pul qayta sanaladi.
const staleReopen = open => async e => {
  if (String((e && e.hint) || '') !== 'kassa:stale') return false;
  C.toast(errText(e), true); C.closeModal(); await reload().catch(() => {}); open(); return true;
};
// state-9: shu oyna kaliti (clientRef) bilan avval BOSHQA ma'lumot yozilgan (javob yo'qolgan, keyin shakl o'zgartirilgan) — server rad etadi
//   (kassa:ref_mismatch), eski hujjatni jim qaytarmaydi: xabar, oyna yopiladi, ro'yxat yangilanadi (yozilgani ko'rinadi; kerak bo'lsa
//   uni bekor qilib, yangi oynada qayta kiritiladi). Oyna kaliti bitta qoladi — yangi kalit bilan jim qayta yuborilmaydi.
const refMismatch = async e => {
  if (String((e && e.hint) || '') !== 'kassa:ref_mismatch') return false;
  C.toast(errText(e), true); C.closeModal(); await reload().catch(() => {}); if (C.onChange) C.onChange(); return true;
};
// Sabab so'raydigan kichik oyna.
function ask(title, hint, minLen, onOk) {
  $('#modal').innerHTML = `<div class="modal-h"><h3>${esc(title)}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">${esc(hint)}</div><textarea id="ks-reason" rows="3" style="${FLD};margin-top:8px"></textarea></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button><button type="button" class="btn gold" id="ks-ok">Tasdiqlash</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  // ui-12: server rad etsa (act() — null, oyna ochiq qoladi) tugma yana yoqiladi: sababni tuzatib qayta yuborish mumkin
  $('#ks-ok').onclick = async () => { const r = $('#ks-reason').value.trim(); if (r.length < minLen) { C.toast(`Sabab kamida ${minLen} belgi bo‘lsin`, true); return; }
    const b = $('#ks-ok'); b.disabled = true;
    try { await onOk(r); } catch (_) { /* xabarni onOk o'zi ko'rsatgan */ }
    if (b.isConnected) b.disabled = false; };
  setTimeout(() => { const t = $('#ks-reason'); if (t) t.focus(); }, 50);
}
function offerPrint(r) { if (r && r.id && r.status === 'posted' && confirm('Order chop etilsinmi?')) printDoc(r.id); }

// ---------------------------------------------------------------- avans hisoboti (hisobdor shaxs, naqdsiz dalolatnoma; F2.6 — ikki bosqich)
//   Qog'ozdagi hisobot va cheklar bo'yicha 2-ro'yxat (Moliya menejeri, buxgalter) yoki Direktor KIRITADI — hisobot tasdiq kutadi; BOSHQA
//   2-ro'yxat xodimi yoki Direktor (hisobdor emas) TASDIQLAYDI: o'tkaziladi, xarajat «Buxgalteriya»ga ko'chadi, hisobdordagi qoldiq kamayadi
//   (server: kassa_adv_report, kassa_doc_approve). Qoldiqdan katta hisobot — ortiqcha sarf (Kt 6970, hisobdorga qarzimiz): tasdiqdan keyin
//   kassadan «Ortiqcha sarfni qoplash» chiqim orderi bilan beriladi. Hisobdorlar va ularning yopilmagan avanslari — RP-07 (kassa_acc_card).
// Avans hisoboti qatoriga tanlanadigan statiyalar — server qabul qiladigan ro'yxatning o'zi (acc-5): kassa_refs har statiyaga «advReport»
//   belgisini serverdagi qoidadan (app.kassa_adv_article: EX — kassa xarajati, OP-18 asosiy vosita, OP-24 sotish uchun tovar) beradi.
export const advArticles = refs => ((refs && refs.articles) || []).filter(a => a && a.advReport === true);
async function openAdvForm() {
  const refs = ST.refs;
  // Hisobdorlar (RP-07 ro'yxati): hisobot qilinmagan qoldig'i bor xodimlar; tasdiq kutayotgan hisoboti borlari tanlanmaydi (server:
  //   kassa:adv_pending). Qoldiq — sinov kassasisiz (server ham shunday).
  let L;
  try { L = await call('kassa_acc_card', { p_party: null }); } catch (e) { C.toast(errText(e), true); return; }
  const acc = ((L && L.list) || []).filter(x => num(x.open) > 0);
  if (!acc.length) { C.toast('Hisobot qilinmagan avansi bor hisobdor yo‘q', true); return; }
  const arts = advArticles(refs);
  const today = ST.ov.state.today;
  const F = { ref: null, lines: [{ articleId: '', amount: '', note: '' }], files: [] };
  const filesOk = filesOn() && typeof C.receiptPut === 'function';   // F2.6b: cheklar surati
  $('#modal').innerHTML = `<div class="modal-h"><h3>Avans hisoboti</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Hisobdor topshirgan qog‘oz hisobot va cheklar bo‘yicha. Har qator — bitta chek yoki hujjat. Kiritilgan hisobot <b>tasdiq kutadi</b>: boshqa 2-ro‘yxat xodimi (Moliya menejeri / buxgalter) yoki Direktor tasdiqlagach o‘tkaziladi — xarajat «Buxgalteriya»ga ko‘chadi, hisobdordagi qoldiq kamayadi.</div>
      ${lbl('Hisobdor shaxs', `<select id="av-p" style="${FLD}"><option value="">— tanlang —</option>${acc.map(x => `<option value="${esc(x.partyId)}"${x.pending ? ' disabled' : ''}>${esc((x.name || x.partyId) + ' — qoldiq ' + som(x.open) + (x.pending ? ' (hisoboti tasdiq kutmoqda)' : ''))}</option>`).join('')}</select><div class="small muted" id="av-pinfo" style="font-weight:500"></div>`)}
      <div class="grid2">${lbl('Hisobot sanasi', `<input id="av-d" type="date" value="${esc(today)}" max="${esc(today)}" style="${FLD}">`)}${lbl('Izoh <span class="muted" style="font-weight:500">— ixtiyoriy</span>', `<input id="av-b" type="text" maxlength="300" style="${FLD}">`)}</div>
      <div class="small" style="font-weight:700;margin-top:10px">Xarajatlar <span class="muted" style="font-weight:500">— statiya, summa, chek yoki hujjat</span></div>
      <div id="av-lines"></div><button type="button" class="btn sm" id="av-add" style="margin-top:6px">+ qator</button>
      <div class="small" id="av-sum" style="margin-top:8px"></div>
      ${filesOk ? `<div class="small" style="font-weight:700;margin-top:12px">Cheklar surati <span class="muted" style="font-weight:500">— ixtiyoriy: rasm (JPEG, PNG) yoki PDF, har biri 5 MB gacha, 20 tagacha; qog‘oz cheklar baribir buxgalteriyaga topshiriladi</span></div>
      <input id="av-files" type="file" accept="image/jpeg,image/png,application/pdf" multiple style="margin-top:6px;max-width:100%">
      <div id="av-flist" class="small" style="margin-top:4px"></div>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="av-save">Tasdiqqa yuborish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const bal = () => { const x = acc.find(a => a.partyId === $('#av-p').value); return x ? num(x.open) : 0; };
  const amts = () => F.lines.map(l => ({ amount: num(amtRead(l.amount).v) }));
  const sum = () => { const b = bal(), sp = advSplit(b, amts()), tt = sp.acc + sp.over;
    $('#av-sum').innerHTML = `Jami: <b>${esc(som(tt))}</b>` + (b ? ` · qoldiq: ${esc(som(b))} → <b>${esc(som(b - sp.acc))}</b>` : '')
      + (b && sp.over > 0 ? `<div id="av-over" style="margin-top:6px;background:#FEF3E2;color:#B54708;border-radius:10px;padding:8px 10px">Hisobot qoldiqdan <b>${esc(som(sp.over))}</b> katta — bu <b>ortiqcha sarf</b>: hisobdorga qarzimiz (6970) bo‘lib yoziladi. Tasdiqdan keyin pul kassadan «Ortiqcha sarfni qoplash» chiqim orderi bilan beriladi.</div>` : ''); };
  const artSel = (i, v) => `<select data-aart="${i}" style="${FLD}"><option value="">— statiya —</option>${arts.map(a => `<option value="${esc(a.id)}"${a.id === v ? ' selected' : ''}>${esc(a.id + ' · ' + a.nameUz)}</option>`).join('')}</select>`;
  const draw = () => {
    $('#av-lines').innerHTML = F.lines.map((l, i) => `<div style="display:grid;grid-template-columns:minmax(0,2fr) minmax(0,1fr) minmax(0,1.4fr) auto;gap:6px;margin-top:6px">${artSel(i, l.articleId)}<input data-aamt="${i}" type="text" inputmode="numeric" placeholder="summa" value="${esc(l.amount)}" style="${FLD}"><input data-anote="${i}" type="text" maxlength="300" placeholder="chek № va sana" value="${esc(l.note)}" style="${FLD}">${F.lines.length > 1 ? `<button type="button" class="btn sm danger" data-adel="${i}">×</button>` : '<span></span>'}</div>`).join('');
    $('#av-lines').querySelectorAll('[data-aart]').forEach(el => el.onchange = () => { F.lines[Number(el.dataset.aart)].articleId = el.value; });
    $('#av-lines').querySelectorAll('[data-aamt]').forEach(el => { fmtInput(el); el.addEventListener('input', () => { F.lines[Number(el.dataset.aamt)].amount = el.value; sum(); }); });
    $('#av-lines').querySelectorAll('[data-anote]').forEach(el => el.addEventListener('input', () => { F.lines[Number(el.dataset.anote)].note = el.value; }));
    $('#av-lines').querySelectorAll('[data-adel]').forEach(el => el.onclick = () => { F.lines.splice(Number(el.dataset.adel), 1); draw(); sum(); });
  };
  draw(); sum();
  // F2.6b: tanlangan cheklar surati — saqlashda yuklanadi (yuklangani qayta yuklanmaydi: xato bo'lsa qayta yuborishda o'sha yo'l bilan)
  const drawFiles = () => { const el = $('#av-flist'); if (!el) return;
    el.innerHTML = F.files.map((x, i) => `<div style="display:flex;gap:6px;align-items:center;margin-top:4px">📎 <span style="overflow-wrap:anywhere">${esc(x.name)}</span><span class="muted">${esc((x.file.size / 1048576).toFixed(1))} MB${x.path ? ' · yuklangan' : ''}</span><button type="button" class="btn sm" data-fdel="${i}" title="Olib tashlash">×</button></div>`).join('');
    el.querySelectorAll('[data-fdel]').forEach(b => b.onclick = () => { F.files.splice(Number(b.dataset.fdel), 1); drawFiles(); }); };
  const fin = $('#av-files');
  if (fin) fin.onchange = () => {
    for (const f of Array.from(fin.files || [])) {
      const er = receiptCheck(f); if (er) { C.toast(er, true); continue; }
      if (F.files.length >= 20) { C.toast('Bitta hisobotga 20 tadan ortiq fayl biriktirilmaydi', true); break; }
      F.files.push({ file: f, name: String(f.name || '').slice(0, 120), path: null });
    }
    fin.value = ''; drawFiles(); };
  // hisobdor tanlanganda — yopilmagan avanslari (FIFO) va avans maqsadi: birinchi qator statiyasi shundan taklif qilinadi (bo'sh bo'lsa)
  let cardSeq = 0;
  $('#av-p').onchange = async () => {
    sum(); const pid = $('#av-p').value, info = $('#av-pinfo'); info.textContent = '';
    if (!pid) return;
    const seq = ++cardSeq;
    let card; try { card = await call('kassa_acc_card', { p_party: pid }); } catch (_) { return; }
    if (seq !== cardSeq || !$('#av-pinfo') || $('#av-p').value !== pid) return;
    const ag = card.aging || [], sg = advSuggest(card);
    $('#av-pinfo').textContent = ag.length ? 'Yopilmagan avanslar: ' + ag.slice(0, 4).map(a => `${dmy(a.day)} — ${som(a.remaining)}${a.purposeArticle ? ' (' + artName(a.purposeArticle) + ')' : ''}${a.overdue ? ', muddati o‘tgan' : ''}`).join('; ') + (ag.length > 4 ? ' …' : '') : '';
    if (sg && !F.lines[0].articleId && arts.some(a => a.id === sg)) { F.lines[0].articleId = sg; draw(); sum(); }
  };
  $('#av-add').onclick = () => { if (F.lines.length < 40) { F.lines.push({ articleId: '', amount: '', note: '' }); draw(); sum(); } };
  let busy = false;
  $('#av-save').onclick = async () => {
    if (busy) return;
    const pid = $('#av-p').value; if (!pid) { C.toast('Hisobdor shaxsni tanlang', true); return; }
    { const bad = F.lines.map(l => amtRead(l.amount)).find(x => x.err); if (bad) { C.toast(bad.err, true); return; } }   // ui-6: ajratkich jim tashlanmaydi
    const ls = F.lines.map(l => ({ articleId: l.articleId, amount: num(amtRead(l.amount).v), note: String(l.note || '').trim() })).filter(l => l.articleId || l.amount || l.note);
    if (!ls.length || ls.some(l => !l.articleId || !(l.amount > 0) || l.note.length < 3)) { C.toast('Har qatorda statiya, summa va chek yoki hujjat bo‘lsin', true); return; }
    const over = advSplit(bal(), ls).over;
    if (over > 0 && !confirm(`Hisobot qoldiqdan ${som(over)} katta.\n\nOrtiqcha sarf hisobdorga qarzimiz (6970) bo‘lib yoziladi va tasdiqdan keyin kassadan «Ortiqcha sarfni qoplash» chiqim orderi bilan beriladi. Davom etilsinmi?`)) return;
    busy = true; $('#av-save').disabled = true;
    if (filesOk && F.files.some(x => !x.path)) {
      const sb = $('#av-save'); sb.textContent = 'Fayllar yuklanmoqda…';
      try { for (const x of F.files) if (!x.path) { const pth = receiptPath(x.file.type, uuid4()); await C.receiptPut(pth, x.file, x.file.type); x.path = pth; drawFiles(); } }
      catch (e) { busy = false; sb.disabled = false; sb.textContent = 'Tasdiqqa yuborish'; C.toast('Chek suratini yuklab bo‘lmadi: ' + errText(e) + '. Qayta yuboring — yuklanganlari qayta yuklanmaydi', true); return; }
      sb.textContent = 'Tasdiqqa yuborish';
    }
    const r = await act('kassa_adv_report', { p: { clientRef: F.ref || (F.ref = newRef()), partyId: pid, reportDate: $('#av-d').value, basis: $('#av-b').value.trim(), lines: ls,
        ...(filesOk ? { files: F.files.map(x => ({ path: x.path, name: x.name })) } : {}) } },
      x => x && x.status === 'posted' ? 'Avans hisoboti' : 'Avans hisoboti kiritildi — tasdiq kutmoqda (boshqa 2-ro‘yxat xodimi yoki Direktor)', null, refMismatch);
    if (!r) { busy = false; const b = $('#av-save'); if (b) b.disabled = false; }
  };
}
const offerAdvPrint = r => { if (r && r.id && r.status === 'posted' && confirm('Avans hisoboti chop etilsinmi?')) printDoc(r.id); };
// F2.6b: avans hisoboti cheklari surati — ro'yxat (asl nomi, kim va qachon qo'shgan), ochish (imzolangan havola, 2 daqiqa) va keyin qo'shish
//   (masalan, chek keyin topildi; tasdiq kutayotgan yoki o'tkazilgan hisobotga). Ko'radi va qo'shadi — 2-ro'yxat va Direktor (hisobdor emas).
async function openAdvFiles(d, onChanged) {   // onChanged — fayl qo'shilgach (masalan, «Tasdiqlash» bo'limini qayta chizish); yo'q bo'lsa — kassa sahifasi
  const canAdd = canAddAdvFiles(d, me()) && typeof C.receiptPut === 'function';
  $('#modal').innerHTML = `<div class="modal-h"><h3>Cheklar surati — ${esc(d.partyName || '')}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Avans hisoboti${d.no ? ' A-' + esc(String(d.no)) : ''}, ${esc(som(d.amount))}${d.status === 'draft' ? ' (tasdiq kutmoqda)' : ''}. Fayllar faqat qo‘shiladi (o‘chirilmaydi); ochish havolasi 2 daqiqa amal qiladi.</div>
      <div id="af-list" style="margin-top:8px"><div class="loading">Yuklanmoqda…</div></div>
      ${canAdd ? `<div class="small" style="font-weight:700;margin-top:12px">Fayl qo‘shish <span class="muted" style="font-weight:500">— rasm (JPEG, PNG) yoki PDF, har biri 5 MB gacha</span></div>
      <input id="af-files" type="file" accept="image/jpeg,image/png,application/pdf" multiple style="margin-top:6px;max-width:100%">` : ''}</div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button>${canAdd ? '<button type="button" class="btn gold" id="af-add">Qo‘shish</button>' : ''}</div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const draw = r => { const el = $('#af-list'); if (!el) return; const fs = (r && r.files) || [];
    el.innerHTML = fs.length ? `<div class="tablewrap"><table id="af-table"><thead><tr><th>Fayl — kim qo‘shgan</th><th></th></tr></thead><tbody>${fs.map(f => `<tr>
      <td data-label="Fayl" style="overflow-wrap:anywhere">${esc(f.name || String(f.path || '').split('/').pop())}<div class="small muted">${esc(f.addedByName || '—')} · ${esc(dmy(tkDate(f.addedAt)))}</div></td>
      <td data-label="" style="text-align:right;white-space:nowrap"><button class="btn sm" data-fopen="${esc(f.path)}">Ochish</button></td></tr>`).join('')}</tbody></table></div>` : '<div class="small muted">Hali fayl biriktirilmagan.</div>';
    el.querySelectorAll('[data-fopen]').forEach(b => b.onclick = async () => {
      const w = window.open('', '_blank');   // qalqib chiquvchi oyna bloklanmasin — havola kelguncha bo'sh oyna (bosish paytida ochiladi)
      try { const u = await C.receiptUrl(b.dataset.fopen); if (w) { w.opener = null; w.location.href = u; } else window.open(u, '_blank', 'noopener'); }
      catch (e) { if (w) w.close(); C.toast('Faylni ochib bo‘lmadi: ' + errText(e), true); } }); };
  let r; try { r = await call('kassa_doc_files', { p_id: d.id }); }
  catch (e) { const el = $('#af-list'); if (el) el.innerHTML = `<div class="empty">${esc(errText(e))}</div>`; return; }
  draw(r);
  if (!canAdd) return;
  let busy = false;
  $('#af-add').onclick = async () => {
    if (busy) return;
    const picked = Array.from(($('#af-files') && $('#af-files').files) || []);
    if (!picked.length) { C.toast('Fayl tanlang', true); return; }
    for (const f of picked) { const er = receiptCheck(f); if (er) { C.toast(er, true); return; } }
    busy = true; const b = $('#af-add'); b.disabled = true; b.textContent = 'Yuklanmoqda…';
    try {
      const files = [];
      for (const f of picked) { const pth = receiptPath(f.type, uuid4()); await C.receiptPut(pth, f, f.type); files.push({ path: pth, name: String(f.name || '').slice(0, 120) }); }
      const x = await call('kassa_doc_files_add', { p_id: d.id, p_files: files });
      C.toast(`Cheklar surati qo‘shildi: ${num(x && x.added)} ta ✓`); const fi = $('#af-files'); if (fi) fi.value = ''; draw(x);
      await (onChanged ? onChanged() : reload()).catch(() => {});
    } catch (e) { C.toast(errText(e), true); }
    busy = false; const b2 = $('#af-add'); if (b2) { b2.disabled = false; b2.textContent = 'Qo‘shish'; }
  };
}
// So'rov qatorlari matni: avans hisobotida — har qator (statiya, summa; ortiqcha sarf qismi belgilanadi), boshqa so'rovlarda — statiyalar
const reqLineTxt = d => d && d.op === 'nc_adv_report'
  ? (d.lines || []).map(l => `${artName(l.articleId) || l.articleId} — ${som(l.amount)}${l.credit === '6970' ? ' (ortiqcha sarf)' : ''}`).join('; ')
  : ((d && d.lines) || []).map(l => artName(l.articleId)).filter((v, i, a) => v && a.indexOf(v) === i).join('; ');

// ---------------------------------------------------------------- RP-07: hisobdorlar va hisobdor kartochkasi (F2.6)
//   Ro'yxat: hisobot qilinmagan qoldig'i (4230), hisobdorga qarzimiz (6970 — avans hisobotidagi ortiqcha sarf) yoki tasdiq kutayotgan hisoboti
//   bor xodimlar — eng eski yopilmagan avans yoshi (ish kunlarida; 3 kundan oshsa — muddati o'tgan). Kartochka: yopilmagan avanslar (FIFO,
//   maqsadi bilan), barcha hujjatlar (4230 / 6970 ta'siri va qoldiqlar), chop etish. Server — kassa_acc_card (kassa hujjatlarini ko'radiganlar).
async function openAccList() {
  $('#modal').innerHTML = `<div class="modal-h"><h3>Hisobdorlar (RP-07)</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal;
  let r; try { r = await call('kassa_acc_card', { p_party: null }); } catch (e) { C.toast(errText(e), true); C.closeModal(); return; }
  const L = (r && r.list) || [], b = $('#modal').querySelector('.modal-b'); if (!b) return;
  b.innerHTML = `<div class="small muted">Hisobot qilinmagan avans (4230), hisobdorga qarzimiz — avans hisobotidagi ortiqcha sarf (6970), tasdiq kutayotgan hisobot. Avans hisoboti muddati — ${esc(String(num(r && r.advDays) || 3))} ish kuni (maktabning dam olish va bayram kunlari sanalmaydi; Direktor — «⚙ Sozlamalar»).</div>
    ${L.length ? `<div class="tablewrap" style="margin-top:8px"><table id="acc-list"><thead><tr><th>Xodim</th><th style="text-align:right">Qoldiq (4230)</th><th style="text-align:right">Qarzimiz (6970)</th><th>Eng eski yopilmagan avans</th><th></th></tr></thead><tbody>${L.map(x => `<tr data-accrow="${esc(x.partyId)}">
      <td data-label="Xodim"><b>${esc(x.name || x.partyId)}</b>${x.pending ? '<div class="small" style="color:#175CD3">hisoboti tasdiq kutmoqda</div>' : ''}</td>
      <td data-label="Qoldiq (4230)" style="text-align:right;white-space:nowrap">${num(x.open) ? esc(som(x.open)) : '—'}</td>
      <td data-label="Qarzimiz (6970)" style="text-align:right;white-space:nowrap">${num(x.due) ? `<b style="color:#B54708">${esc(som(x.due))}</b>` : '—'}</td>
      <td data-label="Eng eski avans">${x.since ? `${esc(dmy(x.since))} · ${esc(String(num(x.workDays)))} ish kuni${x.overdue ? ' ' + chip('muddati o‘tgan', '#B42318', '#FDECEC') : ''}` : '—'}</td>
      <td data-label=""><button class="btn sm" data-acccard="${esc(x.partyId)}">Kartochka</button></td></tr>`).join('')}</tbody></table></div>` : '<div class="empty">Hisobdorlarda pul yo‘q, ularga qarzimiz ham yo‘q.</div>'}`;
  b.querySelectorAll('[data-acccard]').forEach(x => x.onclick = () => openAccCard(x.dataset.acccard));
}
async function openAccCard(pid) {
  let r; try { r = await call('kassa_acc_card', { p_party: pid }); } catch (e) { C.toast(errText(e), true); return; }
  const p = r.party || {}, ag = r.aging || [], pe = r.pending, rows = accCardRows(r);
  const sg = (v, neg) => num(v) === 0 ? '—' : `<span style="color:${num(v) < 0 ? '#157347' : (neg || '#B54708')}">${num(v) > 0 ? '+' : '−'}${esc(som(Math.abs(num(v))))}</span>`;
  $('#modal').innerHTML = `<div class="modal-h"><h3>Hisobdor kartochkasi — ${esc(p.name || pid)}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b" id="acc-card">
      ${p.left ? '<div class="small" style="color:#B42318;font-weight:700;margin-bottom:6px">Ishdan ketgan: yangi avans berilmaydi; qoldiq — qaytim yoki avans hisoboti bilan yopiladi.</div>' : ''}
      <div class="acc-kpis">
        <div class="acc-kpi teal"><div><div class="k-l">Hisobot qilinmagan avans (4230)</div><div class="k-v">${esc(som(r.open))}</div><div class="k-d">${ag.length ? `eng eskisi ${esc(dmy(ag[0].day))}, ${esc(String(num(ag[0].workDays)))} ish kuni` : 'yopilmagan avans yo‘q'}</div></div></div>
        <div class="acc-kpi gold"><div><div class="k-l">Hisobdorga qarzimiz (6970)</div><div class="k-v">${esc(som(r.due))}</div><div class="k-d">${num(r.due) > 0 ? '«Ortiqcha sarfni qoplash» chiqim orderi bilan beriladi' : 'ortiqcha sarf yo‘q'}</div></div></div>
      </div>
      ${pe ? `<div class="small" style="margin-top:10px;background:#E8F1FD;color:#175CD3;border-radius:10px;padding:8px 10px;font-weight:600">Tasdiq kutayotgan avans hisoboti: ${esc(som(pe.amount))} — kiritdi ${esc(pe.requestedByName || '—')}, ${esc(dmy(tkDate(pe.createdAt)))}${num(pe.overspend) ? ` · ortiqcha sarf ${esc(som(pe.overspend))}` : ''}</div>` : ''}
      <div class="small" style="font-weight:700;margin-top:12px">Yopilmagan avanslar <span class="muted" style="font-weight:500">— qaytim va hisobotlar eng eski avansdan boshlab yopadi</span></div>
      ${ag.length ? `<div class="tablewrap"><table><thead><tr><th>Sana</th><th>Order</th><th style="text-align:right">Berilgan</th><th style="text-align:right">Qolgan</th><th>Maqsadi</th><th>Muddat</th></tr></thead><tbody>${ag.map(a => `<tr>
        <td data-label="Sana">${esc(dmy(a.day))}</td><td data-label="Order">Ch-${esc(String(a.no == null ? '' : a.no))}</td>
        <td data-label="Berilgan" style="text-align:right">${esc(som(a.amount))}</td><td data-label="Qolgan" style="text-align:right"><b>${esc(som(a.remaining))}</b></td>
        <td data-label="Maqsadi">${a.purposeArticle ? esc(a.purposeArticle + ' · ' + artName(a.purposeArticle)) : '<span class="muted">—</span>'}</td>
        <td data-label="Muddat">${esc(String(num(a.workDays)))} ish kuni${a.overdue ? ' ' + chip('muddati o‘tgan', '#B42318', '#FDECEC') : ''}</td></tr>`).join('')}</tbody></table></div>` : '<div class="small muted">Yo‘q.</div>'}
      <div class="small" style="font-weight:700;margin-top:12px">Hujjatlar <span class="muted" style="font-weight:500">— avanslar, qaytimlar, avans hisobotlari, ortiqcha sarfni qoplash (sinov kassasisiz)</span></div>
      ${rows.length ? `<div class="tablewrap"><table><thead><tr><th>Sana</th><th>Hujjat</th><th>Operatsiya</th><th style="text-align:right">Summa</th><th style="text-align:right">4230</th><th style="text-align:right">6970</th><th style="text-align:right">Qoldiq / qarz</th></tr></thead><tbody>${rows.map(x => `<tr>
        <td data-label="Sana">${esc(dmy(x.day))}</td><td data-label="Hujjat">${esc(x.no)}</td>
        <td data-label="Operatsiya">${esc(opName(x.op))}${x.basis ? `<div class="small muted">${esc(x.basis)}</div>` : ''}</td>
        <td data-label="Summa" style="text-align:right;white-space:nowrap">${esc(som(x.amount))}</td>
        <td data-label="4230" style="text-align:right;white-space:nowrap">${sg(x.d4230)}</td><td data-label="6970" style="text-align:right;white-space:nowrap">${sg(x.d6970)}</td>
        <td data-label="Qoldiq / qarz" style="text-align:right;white-space:nowrap">${esc(som(x.bal4230))}${num(x.bal6970) ? ` / <span style="color:#B54708">${esc(som(x.bal6970))}</span>` : ''}</td></tr>`).join('')}</tbody></table></div>` : '<div class="small muted">Hujjat yo‘q.</div>'}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="acc-back">← Ro‘yxat</button><button type="button" class="btn gold" id="acc-print">🖨 Chop etish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal;
  $('#acc-back').onclick = () => openAccList();
  $('#acc-print').onclick = async () => {
    try { const [pm, wm] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words')]); C.printHTML(pm.accCardHtml(r, printCtx(null, false, null), wm)); }
    catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
  };
}

// ---------------------------------------------------------------- kirim / chiqim shakli
//   Xodim bilan hisob-kitob kirimlari (acc-1, acc-3, acc-4): xodim (va «Xodim qaytargan pul»da oy) tanlangach oynada qoldiq ko'rinadi
//   (kassa_staff_open) — qaytim / qoplash shundan oshmaydi; qoida baribir serverda (kassa_receipt).
const STAFF_OPS = ['in_staff_return', 'in_acc_return', 'in_damage_repay', 'out_overspend'];
async function openDocForm(form) {
  const refs = ST.refs, m = me();
  const ops = (refs.rules || []).filter(r => r.form === form && r.manual && !r.systemOnly);
  if (!ops.length) { C.toast('Bu turdagi operatsiya yo‘q', true); return; }
  const isOut = form === 'KO2';
  $('#modal').innerHTML = `<div class="modal-h"><h3>${isOut ? 'Chiqim so‘rovi (KO-2)' : 'Kirim orderi (KO-1)'}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      ${lbl('Operatsiya', `<select id="kf-op" style="${FLD}">${ops.map(r => `<option value="${esc(r.op)}">${esc(r.nameUz)}</option>`).join('')}</select>`, ';margin-top:0')}
      <div id="kf-dyn"></div>
      <div class="small" id="kf-orgw" style="display:none;margin-top:10px;background:#FEF3E2;color:#B54708;border-radius:10px;padding:10px 12px"></div>
      <div class="small muted" id="kf-hint" style="margin-top:10px"></div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kf-save">${isOut ? 'So‘rov yuborish' : 'Qabul qilish'}</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const F = { party: null, lines: [{ articleId: '', amount: '', note: '' }], limit: null };
  // reliz 71: naqd summa qadamga karrali; istisno — xodim hisobidagi qoldiqni TO'LIQ yopish (server ham shunday: aks holda qoldiq yopilmasdi)
  const step = () => stepOf(ST.ov && ST.ov.state), whole = v => { const r = ops.find(x => x.op === ($('#kf-op') || {}).value); return !!r && STAFF_OPS.includes(r.op) && F.limit != null && num(v) === F.limit; };
  // xodim qoldig'i (faqat ko'rsatish va oldindan ogohlantirish uchun)
  let infoSeq = 0;
  const staffInfo = async () => {
    const r = ops.find(x => x.op === $('#kf-op').value), box = $('#kf-staff');
    F.limit = null;
    if (!box || !r || !STAFF_OPS.includes(r.op)) return;
    const pid = F.party && F.party.type === 'employee' ? F.party.id : '';
    const mon = r.op === 'in_staff_return' ? String(($('#kf-month') || {}).value || '') : '';
    if (!pid || (r.op === 'in_staff_return' && !/^\d{4}-\d{2}$/.test(mon))) { box.style.display = 'none'; return; }
    const seq = ++infoSeq;
    box.style.display = ''; box.textContent = 'Qoldiq tekshirilmoqda…';
    // F2.6: «Ortiqcha sarfni qoplash» — hisobdorga qarzimiz (6970) RP-07 kartochkasidan (so'rovni Moliya menejeri ham yozadi); avans hisoboti
    //   faqat asosiy kassada — sinov kassasida qarz yo'q (server ham o'sha kassa doirasida tekshiradi)
    if (r.op === 'out_overspend') {
      let cd;
      try { cd = await call('kassa_acc_card', { p_party: pid }); }
      catch (e) { if (seq === infoSeq && $('#kf-staff')) $('#kf-staff').textContent = errText(e); return; }
      if (seq !== infoSeq || !$('#kf-staff')) return;
      const test = !!(ST.ov.state.desk && ST.ov.state.desk.isTest), due = test ? 0 : num(cd.due);
      F.limit = due;
      $('#kf-staff').innerHTML = test ? 'Sinov kassasi: avans hisoboti (ortiqcha sarf) faqat asosiy kassada — bu yerda qoplanadigan qarz yo‘q.'
        : due > 0 ? `Hisobdorga qarzimiz (tasdiqlangan avans hisobotidagi ortiqcha sarf): <b>${esc(som(due))}</b> — summa shundan oshmaydi.`
          : 'Bu xodimga qarzimiz yo‘q: avans hisobotida tasdiqlangan ortiqcha sarf yo‘q yoki allaqachon berilgan.';
      const am = $('#kf-amt'); if (am && !am.value && due > 0) am.value = amtShow(String(due));
      return;
    }
    let j;
    try { j = await call('kassa_staff_open', { p_desk: ST.desk, p_party: pid, p_month: mon || null }); }
    catch (e) { if (seq === infoSeq && $('#kf-staff')) $('#kf-staff').textContent = errText(e); return; }
    if (seq !== infoSeq || !$('#kf-staff')) return;
    const a = j.advance || {}, s = j.salary || {}, art = F.lines[0].articleId;
    let html;
    if (j.testDesk && r.op === 'in_staff_return') {   // g9 (g1 qoldig'i): sinov hujjati haqiqiy avans / maosh hisobiga tegmaydi
      F.limit = null;
      html = 'Sinov kassasi: xodimning haqiqiy avans / maosh hisobi ko‘rsatilmaydi va bu kirim unga ta’sir qilmaydi.';
    } else if (r.op === 'in_acc_return') { F.limit = num(j.accountable); html = `Hisobdordagi hisobot qilinmagan avans: <b>${esc(som(j.accountable))}</b> — qaytim shundan oshmaydi.`; }
    else if (r.op === 'in_damage_repay') { F.limit = num(j.damage); html = `Xodim zimmasidagi kamomad (Direktor qarori bilan): <b>${esc(som(j.damage))}</b> — qoplash shundan oshmaydi.`; }
    else if (art === 'OP-08') {
      F.limit = j.locked ? 0 : num(a.open);
      html = j.locked ? `<span style="color:#B42318">${esc(mon)} oy vedomosti tasdiqlangan — avans maoshdan ushlab qolingan. Pulni «OP-09» (ish haqi to‘lovi) statiyasi bilan qabul qiling yoki Direktor oyni qayta ochsin.</span>`
        : `${esc(mon)} oy naqd avansi: berilgan ${esc(som(a.given))}${num(a.returned) ? `, qaytgan ${esc(som(a.returned))}` : ''} — qoldiq <b>${esc(som(a.open))}</b>. Qaytim avansdan ayiriladi (vedomost sof avansni ushlaydi).`;
    } else if (art === 'OP-09') {
      F.limit = num(s.net);
      html = `${esc(mon)} oy uchun naqd berilgan maosh: ${esc(som(s.paid))}${num(s.returned) ? `, qaytgan ${esc(som(s.returned))}` : ''} — sof <b>${esc(som(s.net))}</b>. Qaytgan pul shu oy yana berilishi yoki keyingi oyga qoldiq bo‘lib o‘tishi mumkin.`;
    } else html = `${esc(mon)}: naqd avans qoldig‘i ${esc(som(a.open))}, naqd berilgan maosh ${esc(som(s.net))} — statiyani tanlang (avans yoki ish haqi).`;
    $('#kf-staff').innerHTML = html;
  };
  // Fiskal chek maydoni — operatsiya va tomon turiga qarab (fiscalReq; g8: «Boshqa kirim» o'quvchi / boshqa shaxsdan — majburiy,
  //   kontragent / xodimdan — yo'q). Tomon turi almashganda qayta chiziladi; kiritilgan raqam saqlanadi.
  const drawFiscal = () => {
    const r = ops.find(x => x.op === $('#kf-op').value), box = $('#kf-fisc'), pt = $('#kf-ptype');
    if (!box || !r) return;
    if (!fiscalReq(r, pt ? pt.value : null)) { box.innerHTML = ''; return; }
    if ($('#kf-fiscal')) return;
    box.innerHTML = lbl('Fiskal chek № <span style="color:#B42318">(majburiy)</span>', `<input id="kf-fiscal" type="text" maxlength="40" style="${FLD}">`)
      + (m.director ? `<label class="small" style="display:flex;gap:8px;align-items:center;margin-top:6px"><input type="checkbox" id="kf-fexempt" style="${CHK}"> Fiskal cheksiz (istisno — jurnalga yoziladi)</label>` : '');
  };
  // g8: «boshqa» tomonga ASOS HUJJATI bilan naqd «Xarajat» — yuridik shaxsga to'lov kabi (orgCashParty): sariq ogohlantirish; «Asos hujjati
  //   yo'q» belgilansa (bozordan xarid) — yo'qoladi.
  const otherWarn = () => {
    const w = $('#kf-orgw'), pt = $('#kf-ptype'), nb = $('#kf-nobasis');
    if (!w || !pt || pt.value !== 'other') return;
    const on = isOut && orgCashParty($('#kf-op').value, 'other', null, !!(nb && nb.checked));
    const mx = num(((ST.refs.org || {}).extra || {}).orgCashMax);
    w.style.display = on ? '' : 'none';
    if (on) w.innerHTML = `<b>Asos hujjati bor «boshqa» tomon — yuridik shaxsga (tashkilotga) kassadan naqd to‘lov hisoblanadi.</b> Asosiy yo‘l — bank o‘tkazmasi yoki hisobdor shaxs orqali (avans hisoboti); imkon bo‘lsa kontragentni tanlang. Kassadan berilsa — `
      + `${mx ? esc(som(mx)) + 'dan katta summada ' : ''}Direktor tasdig‘i ham talab qilinadi; buxgalter nazorat ro‘yxatida ko‘radi. Bozordan asos hujjatisiz xarid bo‘lsa — «Asos hujjati yo‘q» belgisini qo‘ying.`;
  };
  const drawDyn = async () => {
    const r = ops.find(x => x.op === $('#kf-op').value);
    const types = r.partyTypes || [];
    const multi = r.op === 'out_expense';
    const arts = r.articleMode === 'choose' ? (refs.articles || []).filter(a => (r.allowedArticles || []).length ? r.allowedArticles.includes(a.id) : a.cashOutAllowed) : [];
    const artSel = (i, v) => `<select data-art="${i}" style="${FLD}"><option value="">— statiya —</option>${arts.map(a => `<option value="${esc(a.id)}"${a.id === v ? ' selected' : ''}>${esc(a.id + ' · ' + a.nameUz)}</option>`).join('')}</select>`;
    $('#kf-dyn').innerHTML = `
      ${types.length ? lbl(isOut ? 'Kimga' : 'Kimdan', `${types.length > 1 ? `<select id="kf-ptype" style="${FLD}">${types.map(t => `<option value="${t}">${esc(PARTY_LBL[t] || t)}</option>`).join('')}</select>` : `<input type="hidden" id="kf-ptype" value="${esc(types[0])}">`}<div id="kf-party"></div>`) : ''}
      ${r.articleMode === 'choose' && !multi ? lbl('Statiya', artSel(0, F.lines[0].articleId)) : ''}
      ${r.op === 'in_staff_return' ? lbl('Qaysi oy avansi / maoshi <span style="color:#B42318">(majburiy)</span>', `<input id="kf-month" type="month" value="${esc(String((ST.ov && ST.ov.state && ST.ov.state.today) || '').slice(0, 7))}" style="${FLD}">`) : ''}
      ${STAFF_OPS.includes(r.op) ? `<div class="small" id="kf-staff" style="display:none;margin-top:8px;background:#eef3f1;border-radius:10px;padding:10px 12px"></div>` : ''}
      ${r.op === 'out_accountable' ? lbl('Avans maqsadi <span class="muted" style="font-weight:500">— taxminiy statiya, ixtiyoriy (avans hisobotida qator statiyasi shundan taklif qilinadi)</span>', `<select id="kf-purpose" style="${FLD}"><option value="">— ko‘rsatilmagan —</option>${advArticles(refs).map(a => `<option value="${esc(a.id)}">${esc(a.id + ' · ' + a.nameUz)}</option>`).join('')}</select>`) : ''}
      ${multi ? `<div class="small" style="font-weight:700;margin-top:10px">Statiya va summa <span class="muted" style="font-weight:500">— bir hujjatda bir nechta statiya bo‘lishi mumkin</span></div><div id="kf-lines"></div><button type="button" class="btn sm" id="kf-addline" style="margin-top:6px">+ qator</button>`
        : lbl('Summa (so‘m)', `<input id="kf-amt" type="text" inputmode="numeric" placeholder="0" style="${FLD}">`)}
      ${r.op === 'out_handover'
        ? lbl('Asos va maqsadi <span class="muted" style="font-weight:500">— buyruq yoki ariza; nima uchun berilmoqda (masalan: qaytariladigan qarz, xizmat xarajati — hisobot bilan)</span>', `<input id="kf-basis" type="text" maxlength="300" style="${FLD}">`)
          + `<div class="small" style="margin-top:6px;background:#FEF3E2;color:#B54708;border-radius:10px;padding:8px 10px">Rahbar / ta’sischiga berilgan pul xarajat emas — qarz (4290 / 4890): o‘sha oy ichida qaytariladi yoki hisobot bilan yopiladi. <b>Dividend (foyda ulushi) kassadan berilmaydi</b> — faqat bank hisob raqamidan (buxgalter qarori, Sh-8 B7 / B13).</div>`
        : lbl('Asos <span class="muted" style="font-weight:500">— hujjat nomi, raqami, sanasi</span>', `<input id="kf-basis" type="text" maxlength="300" style="${FLD}">`)}
      ${r.op === 'out_expense' ? `<label class="small" style="display:flex;gap:8px;align-items:center;margin-top:8px"><input type="checkbox" id="kf-nobasis" style="${CHK}"> Asos hujjati yo‘q (bozordan naqd xarid) — faqat ${esc(som(ST.ov.state.l1))}gacha va bitta statiya</label>` : ''}
      ${lbl('Ilova <span class="muted" style="font-weight:500">— ixtiyoriy</span>', `<input id="kf-attach" type="text" maxlength="300" style="${FLD}">`)}
      ${lbl('Izoh' + (r.op === 'in_other' ? ' <span style="color:#B42318">(majburiy)</span>' : ''), `<input id="kf-note" type="text" maxlength="300" style="${FLD}">`)}
      <div id="kf-fisc"></div>`;
    fmtInput($('#kf-amt'));
    stepBind($('#kf-amt'), { step, skip: whole });
    drawFiscal();
    { const nb = $('#kf-nobasis'); if (nb) nb.addEventListener('change', otherWarn); }
    const hint = [];
    if (r.needsApproval) hint.push('Pul berishdan oldin Moliya menejeri / buxgalter tasdiqlaydi' + (r.directorAlways ? ', Direktor ham' : `; ${som(ST.ov.state.t1)}dan katta summada — Direktor ham`) + '.');
    else if (r.directorAlways) hint.push('Avval Direktor ruxsat beradi, keyin kassir pulni qabul qiladi.');
    else if (!isOut) hint.push('Order darhol o‘tkaziladi: raqam va sana serverdan beriladi.');
    if (r.op === 'in_staff_return') hint.push('Avans qaytsa (OP-08) — shu oy avansidan ayiriladi (oy vedomosti hali tasdiqlanmagan bo‘lsin); berilgan maosh qaytsa (OP-09) — shu oy berilgan maoshdan.');
    if (r.op === 'in_damage_repay') hint.push('Direktor qarori bilan xodim zimmasiga yozilgan kassa kamomadi naqd qoplanadi.');
    if (r.op === 'out_overspend') hint.push('Avans hisobotida tasdiqlangan ortiqcha sarf (hisobdor o‘z pulidan sarflagani — 6970) unga naqd qaytariladi; summa qarzdan oshmaydi.');
    $('#kf-hint').textContent = hint.join(' ');
    const km = $('#kf-month'); if (km) km.addEventListener('change', staffInfo);
    if (multi) {
      const drawLines = () => {
        $('#kf-lines').innerHTML = F.lines.map((l, i) => `<div style="display:grid;grid-template-columns:minmax(0,2fr) minmax(0,1fr) auto;gap:6px;margin-top:6px">${artSel(i, l.articleId)}<input data-lamt="${i}" type="text" inputmode="numeric" placeholder="summa" value="${esc(l.amount)}" style="${FLD}">${F.lines.length > 1 ? `<button type="button" class="btn sm danger" data-ldel="${i}">×</button>` : '<span></span>'}</div>`).join('')
          + `<div class="small muted" style="margin-top:6px">Jami: <b id="kf-total">0</b> <span id="kf-tstep" style="color:#B54708;font-weight:600"></span></div>`;
        const total = () => { const t = F.lines.reduce((s, l) => s + num(amtRead(l.amount).v), 0), nr = stepNear(t, step()); $('#kf-total').textContent = som(t);
          $('#kf-tstep').textContent = nr.length ? `— naqd jami ${som(step())}ga karrali bo‘lsin: ${nr.map(som).join(' yoki ')}` : ''; };
        $('#kf-lines').querySelectorAll('[data-art]').forEach(el => el.onchange = () => { F.lines[Number(el.dataset.art)].articleId = el.value; });
        $('#kf-lines').querySelectorAll('[data-lamt]').forEach(el => { fmtInput(el); el.addEventListener('input', () => { F.lines[Number(el.dataset.lamt)].amount = el.value; total(); }); });
        $('#kf-lines').querySelectorAll('[data-ldel]').forEach(el => el.onclick = () => { F.lines.splice(Number(el.dataset.ldel), 1); drawLines(); });
        total();
      };
      drawLines(); $('#kf-addline').onclick = () => { if (F.lines.length < 20) { F.lines.push({ articleId: '', amount: '', note: '' }); drawLines(); } };
    } else { const a0 = $('#kf-dyn').querySelector('[data-art="0"]'); if (a0) a0.onchange = () => { F.lines[0].articleId = a0.value; staffInfo(); }; }
    const pt = $('#kf-ptype'); if (pt) { pt.onchange = () => drawParty(pt.value); await drawParty(pt.value); }
  };
  const drawParty = async type => {
    F.party = { type, id: '', name: '' };
    F.limit = null; infoSeq++;   // tomon almashdi — oldingi xodim qoldig'i (va kechikkan javobi) amal qilmaydi
    drawFiscal();
    { const w = $('#kf-orgw'); if (w) w.style.display = 'none'; }
    const box = $('#kf-party'); if (!box) return;
    if (type === 'student') {
      box.innerHTML = `<input id="kf-ps" type="text" placeholder="O‘quvchi: ism yoki ID…" autocomplete="off" style="${FLD};margin-top:6px"><div id="kf-pl" style="max-height:150px;overflow:auto;margin-top:4px"></div><div id="kf-psel" class="small muted"></div><input id="kf-payer" type="text" placeholder="To‘lovchi (ota-ona) F.I.Sh. — ixtiyoriy" maxlength="200" style="${FLD};margin-top:6px">`;
      const list = await loadStudents().catch(() => []);
      const drawL = q => { q = String(q || '').trim().toLowerCase(); if (!q) { $('#kf-pl').innerHTML = ''; return; }
        $('#kf-pl').innerHTML = list.filter(s => String(s.name || '').toLowerCase().includes(q) || String(s.studentId || s._id || '').toLowerCase().includes(q)).slice(0, 20)
          .map(s => { const sid = s.studentId || s._id; return `<div data-sid="${esc(sid)}" style="padding:6px 8px;border:1px solid var(--border-2);border-radius:7px;margin-bottom:4px;cursor:pointer"><b>${esc(s.name || '')}</b> <span class="small muted">${esc(sid)}</span></div>`; }).join('') || '<div class="small muted">Topilmadi.</div>';
        $('#kf-pl').querySelectorAll('[data-sid]').forEach(el => el.onclick = () => { const s = list.find(x => String(x.studentId || x._id) === el.dataset.sid) || {}; F.party.id = el.dataset.sid; $('#kf-psel').innerHTML = `✓ <b>${esc(s.name || el.dataset.sid)}</b> tanlandi`; $('#kf-pl').innerHTML = ''; $('#kf-ps').value = s.name || el.dataset.sid; }); };
      $('#kf-ps').addEventListener('input', e => { F.party.id = ''; $('#kf-psel').textContent = ''; drawL(e.target.value); });
    } else if (type === 'employee') {
      box.innerHTML = `<div class="small muted" style="margin-top:6px">Yuklanmoqda…</div>`;
      const ppl = await loadPeople().catch(() => []);
      const opNow = $('#kf-op').value, noLeft = opNow === 'out_advance' || opNow === 'out_accountable';
      box.innerHTML = `<select id="kf-pe" style="${FLD};margin-top:6px"><option value="">— xodim —</option>${ppl.map(p => `<option value="${esc(p.ref)}"${p.left && noLeft ? ' disabled' : ''}>${esc(p.name + (p.left ? ' (ketgan)' : '') + (p.pos ? ' · ' + p.pos : ''))}</option>`).join('')}</select>`
        + (noLeft && ppl.some(p => p.left) ? `<div class="small muted" style="margin-top:4px">Ishdan ketgan xodimga yangi avans berilmaydi; yakuniy hisob-kitob — maosh, qaytim, avans hisoboti.</div>` : '');
      $('#kf-pe').onchange = () => { F.party.id = $('#kf-pe').value; staffInfo(); };
    } else if (type === 'other') {
      box.innerHTML = `<input id="kf-po" type="text" placeholder="F.I.Sh. yoki nomi (to‘liq)" maxlength="200" style="${FLD};margin-top:6px"><div class="small muted" style="margin-top:4px">«Boshqa» tomonlar nazorat ro‘yxatida alohida ko‘rinadi — imkon bo‘lsa kontragentni tanlang.</div>`;
      $('#kf-po').addEventListener('input', () => { F.party.name = $('#kf-po').value.trim(); });
      otherWarn();
    } else {
      const want = k => type === 'bank' ? k === 'bank' : type === 'founder' ? k === 'founder' : (k !== 'bank' && k !== 'founder');
      const drawC = sel => { const cps = (ST.refs.counterparties || []).filter(c => want(c.kind));
        box.innerHTML = `<div style="display:flex;gap:6px;margin-top:6px"><select id="kf-pc" style="${FLD}"><option value="">— ${esc(PARTY_LBL[type] || type)} —</option>${cps.map(c => `<option value="${esc(c.id)}"${c.id === sel ? ' selected' : ''}>${esc(cpLabel(c))}</option>`).join('')}</select><button type="button" class="btn sm" id="kf-pnew" title="Yangi qo‘shish">+ yangi</button></div><div id="kf-pnewbox"></div>`;
        F.party.id = sel || '';
        // yuridik shaxsga naqd (F1.27): server qoidasi (kassa_refs → org) — turi tasdiqlanmagan «jismoniy shaxs» / «boshqa» ham (sec-3)
        const orgWarn = () => { const op = $('#kf-op').value, c = (ST.refs.counterparties || []).find(x => x.id === F.party.id), w = $('#kf-orgw');
          const on = isOut && type === 'counterparty' && orgCashParty(op, type, c, false);
          const mx = num(((ST.refs.org || {}).extra || {}).orgCashMax);
          if (w) { w.style.display = on ? '' : 'none'; if (on) w.innerHTML = (cpUnconfirmed(c) ? `<b>Kontragent turi («${esc(CP_KIND[c.kind] || c.kind)}») hali tasdiqlanmagan — yuridik shaxs hisoblanadi.</b> Buxgalter yoki Direktor turini tasdiqlaguncha kassadan naqd to‘lov `
            : `<b>Yuridik shaxsga kassadan naqd to‘lov cheklangan.</b> Asosiy yo‘l — bank o‘tkazmasi yoki hisobdor shaxs orqali (avans hisoboti). Kassadan berilsa — `)
            + `${mx ? esc(som(mx)) + 'dan katta summada ' : ''}Direktor tasdig‘i ham talab qilinadi; buxgalter nazorat ro‘yxatida ko‘radi.`; } };
        $('#kf-pc').onchange = () => { F.party.id = $('#kf-pc').value; orgWarn(); };
        orgWarn();
        $('#kf-pnew').onclick = () => {
          const kinds = type === 'bank' ? ['bank'] : type === 'founder' ? ['founder'] : ['supplier', 'org', 'person', 'other'];
          // sec-3: «Jismoniy shaxs» / «Boshqa» turini buxgalter yoki Direktor tasdiqlaydi (ular kiritsa — darhol tasdiqlangan)
          const confNote = kinds.includes('person') && !me().kindConfirm
            ? `<div class="small muted" style="margin-top:6px">«Jismoniy shaxs» va «Boshqa» turini buxgalter yoki Direktor tasdiqlaydi; tasdiqlanguncha kontragent yuridik shaxs hisoblanadi (kassadan naqd to‘lovga Direktor tasdig‘i kerak). Korxona (MChJ, AJ) — «Yetkazib beruvchi» yoki «Tashkilot».</div>` : '';
          $('#kf-pnewbox').innerHTML = `<div style="border:1px dashed var(--border);border-radius:10px;padding:8px;margin-top:6px"><input id="kf-cn" type="text" placeholder="Nomi (to‘liq)" maxlength="200" style="${FLD}"><div style="display:flex;gap:6px;margin-top:6px"><select id="kf-ck" style="${FLD}">${kinds.map(k => `<option value="${k}">${esc(CP_KIND[k])}</option>`).join('')}</select><input id="kf-cs" type="text" inputmode="numeric" placeholder="STIR — 9 raqam (ixtiyoriy)" maxlength="14" style="${FLD}"><button type="button" class="btn sm gold" id="kf-cadd">Qo‘shish</button></div>${confNote}</div>`;
          // ui-13: ikki marta bosilsa ikkinchisi kutadi (busy, tugma o'chirilgan); server ham shu tur, nom va STIR bilan mavjudini qaytaradi (dup)
          let cpBusy = false;
          $('#kf-cadd').onclick = async () => { if (cpBusy) return; const nm = $('#kf-cn').value.trim(); if (nm.length < 2) { C.toast('Nomini yozing', true); return; }
            cpBusy = true; const b = $('#kf-cadd'); b.disabled = true;
            try { const c = await call('fin_counterparty_save', { p_id: null, p_kind: $('#kf-ck').value, p_name: nm, p_stir: digits($('#kf-cs').value) }); await loadRefs(true); drawC(c.id); C.toast(c.dup ? 'Bu kontragent ro‘yxatda bor — o‘sha tanlandi ✓' : 'Qo‘shildi ✓'); }
            catch (e) { C.toast(errText(e), true); }
            finally { cpBusy = false; if (b.isConnected) b.disabled = false; } };
        }; };
      drawC('');
    }
  };
  $('#kf-op').onchange = () => { F.lines = [{ articleId: '', amount: '', note: '' }]; const w = $('#kf-orgw'); if (w) w.style.display = 'none'; drawDyn(); };
  await drawDyn();
  let busy = false;
  $('#kf-save').onclick = async () => {
    if (busy) return;
    const r = ops.find(x => x.op === $('#kf-op').value), multi = r.op === 'out_expense';
    const p = { desk: ST.desk, op: r.op, clientRef: F.ref || (F.ref = newRef()), basis: $('#kf-basis').value.trim(), attachment: $('#kf-attach').value.trim(), note: $('#kf-note').value.trim() };
    if ((r.partyTypes || []).length) {
      const t = F.party && F.party.type; p.partyType = t;
      if (t === 'other') { p.partyName = (F.party.name || '').trim(); if (p.partyName.length < 3) { C.toast('Kimdan / kimga — to‘liq yozing', true); return; } }
      else { p.partyId = F.party && F.party.id; if (!p.partyId) { C.toast((isOut ? 'Kimga' : 'Kimdan') + ' — tanlang', true); return; } if (t === 'student') { const py = $('#kf-payer'); if (py && py.value.trim()) p.partyName = py.value.trim(); } }
    }
    if (multi) {
      { const bad = F.lines.map(l => amtRead(l.amount)).find(x => x.err); if (bad) { C.toast(bad.err, true); return; } }   // ui-6
      const ls = F.lines.map(l => ({ articleId: l.articleId, amount: num(amtRead(l.amount).v) })).filter(l => l.articleId || l.amount);
      if (!ls.length || ls.some(l => !l.articleId || !(l.amount > 0))) { C.toast('Har qatorda statiya va summa bo‘lsin', true); return; }
      p.lines = ls; p.amount = ls.reduce((s, l) => s + l.amount, 0);
      if ($('#kf-nobasis') && $('#kf-nobasis').checked) p.noBasis = true;
    } else {
      const a = amtRead($('#kf-amt').value); if (a.err) { C.toast(a.err, true); return; }   // ui-6: «1 000 000,00» 100 marta katta bo'lib ketmaydi
      p.amount = num(a.v);
      if (r.articleMode === 'choose') { p.articleId = F.lines[0].articleId; if (!p.articleId) { C.toast('Statiyani tanlang', true); return; } }
    }
    if (!(p.amount > 0)) { C.toast('Summani kiriting', true); return; }
    if (!whole(p.amount)) { const e = stepErr(p.amount, step()); if (e) { C.toast(e, true); return; } }   // reliz 71
    if (r.op === 'in_staff_return') { p.month = String(($('#kf-month') || {}).value || ''); if (!/^\d{4}-\d{2}$/.test(p.month)) { C.toast('Qaysi oy avansi / maoshi qaytarilayotganini tanlang', true); return; } }
    if (r.op === 'out_accountable') { const pp = $('#kf-purpose'); if (pp && pp.value) p.purposeArticle = pp.value; }   // F2.6
    if (STAFF_OPS.includes(r.op) && F.limit != null && p.amount > F.limit) { C.toast(r.op === 'out_overspend' ? `Summa hisobdorga qarzimizdan (${som(F.limit)}) katta` : `Summa xodim qoldig‘idan (${som(F.limit)}) katta`, true); return; }
    if (!p.noBasis && p.basis.length < 3) { C.toast('Asosni yozing (hujjat nomi, raqami, sanasi)', true); return; }
    if (fiscalReq(r, p.partyType)) { const fx = $('#kf-fexempt'), fe = $('#kf-fiscal'); p.fiscalNo = fe ? fe.value.trim() : ''; if (!p.fiscalNo) { if (fx && fx.checked) p.fiscalExempt = true; else { C.toast('Fiskal chek raqamini kiriting', true); return; } } }
    // ui-6: kirim orderi darhol o'tkaziladi — T1 dan katta summa yana bir bor so'raladi (yozuvdagi xato summa kassaga tushib qolmasin)
    if (!isOut && p.amount > num(ST.ov.state.t1) && !confirm(`${som(p.amount)} qabul qilinsinmi?\n\n${r.nameUz}${(F.party && F.party.name) || p.partyName ? ' — ' + ((F.party && F.party.name) || p.partyName) : ''}`)) return;
    busy = true; const btn = $('#kf-save'); btn.disabled = true; btn.textContent = 'Yuborilmoqda…';
    try {
      const res = await call(isOut ? 'kassa_payout_request' : 'kassa_receipt', { p });
      C.closeModal();
      if (res.status === 'posted') { C.toast(`Kirim orderi № ${res.no} o‘tkazildi ✓`); await reload(); offerPrint(res); }
      else { C.toast(num(res.accOpen) > 0 ? `So‘rov yuborildi — hisobdorda ${som(res.accOpen)} hisobot qilinmagan avans bor, Direktor tasdig‘i ham kerak ✓`
        : res.orgCash && res.needsDirector ? 'So‘rov yuborildi — yuridik shaxsga naqd to‘lov: Direktor tasdig‘i ham kerak ✓' : 'So‘rov yuborildi — tasdiq kutilmoqda ✓'); await reload(); }
      if (C.onChange) C.onChange();
    } catch (e) { if (await refMismatch(e)) return; busy = false; btn.disabled = false; btn.textContent = isOut ? 'So‘rov yuborish' : 'Qabul qilish'; C.toast(errText(e), true); }
  };
}

// ---------------------------------------------------------------- sanash: kunni yopish / smena topshirish
// state-2: qurilma navbatidagi hali yuborilmagan naqd to'lovlar — oyna ochilganda o'qiladi va kaliti bilan yuboriladi (qo'lda kiritilmaydi:
//   server o'tib ketganlarini o'zi hisobga olmaydi); crit-3: «Q» blankalari — alohida qo'lda (faqat kunni yopishda).
//   opts: paper — «Q» blankalari maydonlari; late — o'tgan kun yopilmoqda (server ishlamagan kun bo'lishi mumkin — ajratib ko'rsatiladi);
//   po — kun javobidagi pendingOpen (g7v-3: smena topshirishda e'lon qilingan, hali kelmagan yozuvlar — server o'zi hisobga oladi,
//   sanalgan pulga sig'ganicha: oyna farqi ham shunday — countBind).
//   g7v-2: pul kassaga tegishli emas deb server rad etgan navbat yozuvlari e'lon qilinmaydi — soni bitta qatorda (ob.skipped).
//   js-1: boshqa sabab bilan rad etilgan («Yuborilmadi») yozuvlar — alohida, server xatosi bilan; har biriga tanlov majburiy (outboxDeclare).
//   js-3: ob = null (sinov kassasi — deskOutbox) — navbat qatori ham, tanlov ham yo'q.
function countFields(expected, ob, opts) {
  opts = opts || {};
  const o = outboxRefs(ob), h = handoverRefs(opts.po, o.refs), sk = num(ob && ob.skipped);
  const fl = outboxRefs({ refs: (ob && ob.failed) || [] }).refs, fx = ref => ((ob && ob.failed) || []).find(x => x && x.ref === ref) || {};
  const flRow = (r, i) => `<div style="margin-top:6px;padding-top:6px;border-top:1px solid #F4C7C3"><div><b>${esc(fx(r.ref).nm || r.ref)}</b> — ${esc(som(r.amount))}${fx(r.ref).err ? ` · <span style="font-weight:400">${esc(String(fx(r.ref).err).slice(0, 160))}</span>` : ''}</div>
      <label style="display:flex;gap:8px;align-items:flex-start;margin-top:4px;color:#344054"><input type="radio" name="kc-fl-${i}" data-flref="${esc(r.ref)}" value="cash" style="${CHK}"> Pul kassada (qayta kiritilmagan) — hisobga olinsin</label>
      <label style="display:flex;gap:8px;align-items:flex-start;margin-top:2px;color:#344054"><input type="radio" name="kc-fl-${i}" data-flref="${esc(r.ref)}" value="drop" style="${CHK}"> Qayta kiritilgan yoki pul qaytarilgan — navbatdan o‘chirilsin</label></div>`;
  return `<div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">Hisobdagi qoldiq: <b>${esc(som(expected))}</b></div>
    ${lbl('Kassadagi pul — SANALGAN summa (so‘m)', `<input id="kc-counted" type="text" inputmode="numeric" placeholder="0" style="${FLD}">`)}
    <details style="margin-top:8px"><summary class="small" style="cursor:pointer;font-weight:700">Nominallar bo‘yicha sanash</summary>
      <div style="display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:6px;margin-top:6px">${NOMINALS.map(n => `<label class="small muted" style="display:flex;flex-direction:column;gap:3px">${n.toLocaleString('ru-RU')}<input data-nom="${n}" type="text" inputmode="numeric" placeholder="dona" style="padding:6px 8px;border:1px solid var(--border);border-radius:8px;font:inherit;width:100%"></label>`).join('')}</div></details>
    ${ob ? `<div class="small" id="kc-ob" style="margin-top:8px;border-radius:10px;padding:8px 10px;${o.count ? 'background:#FEF3E2;color:#B54708' : 'background:#F2F4F7;color:#475467'}">${o.count
      ? `Shu qurilma navbatida hali yuborilmagan naqd to‘lovlar: <b>${esc(String(o.count))} ta, ${esc(som(o.sum))}</b> — «hali o‘tkazilmagan yozuvlar» sifatida hisobga olinadi (pul kassada bor, hisobda hali yo‘q). Keyin o‘tganda «kech» bo‘lib tushadi va shu kun bilan bog‘lanadi.`
      : 'Shu qurilma navbatida yuborilmagan naqd to‘lov yo‘q.'}${o.old ? ' <b>Sahifani yangilang</b> (Ctrl+Shift+R) — navbat yozuvlari kalitsiz.' : ''}</div>` : ''}
    ${fl.length ? `<div class="small" id="kc-failed" style="margin-top:6px;border-radius:10px;padding:8px 10px;background:#FDECEC;color:#B42318"><b>Server rad etgan («Yuborilmadi») naqd to‘lovlar — ${esc(String(fl.length))} ta.</b> Har biri uchun tanlang: pul kassada bo‘lsa — «hali o‘tkazilmagan yozuv» bo‘lib hisobga olinadi; to‘g‘ri ma’lumot bilan qayta kiritilgan (yoki pul qaytarilgan) bo‘lsa — hisobga olinmaydi va kun yopilgach / smena topshirilgach navbatdan o‘chiriladi.${fl.map(flRow).join('')}</div>` : ''}
    ${h.count ? `<div class="small" id="kc-ho" style="margin-top:6px;border-radius:10px;padding:8px 10px;background:#FEF3E2;color:#B54708">Smena topshirishda e’lon qilingan, hali kelmagan: <b>${esc(String(h.count))} ta, ${esc(som(h.sum))}</b> — boshqa qurilma navbatida (pul kassada bor, hisobda hali yo‘q): tizim o‘zi hisobga oladi (sanalgan pulga sig‘ganicha).</div>` : ''}
    ${sk ? `<div class="small muted" id="kc-skip" style="margin-top:6px">${esc(String(sk))} ta navbat yozuvi hisobga olinmadi — kassa ishga tushishidan oldingi pul; ⏳ navbatda ko‘ring</div>` : ''}
    ${opts.paper ? paperFields(!!opts.late) : ''}
    <div id="kc-diff" class="small" style="margin-top:8px;font-weight:700"></div>
    ${lbl('Izoh', `<input id="kc-note" type="text" maxlength="300" style="${FLD}">`)}`;
}
// crit-3: server ishlamagan paytdagi «Q» blankalari (kassada pul bor, hisobda hali yo'q); o'tgan kun yopilayotganda — ajratib ko'rsatiladi.
function paperFields(late) {
  return `<div id="kc-paper" style="margin-top:10px;border-radius:10px;padding:${late ? '8px 10px;background:#FEF3E2' : '0'}">
    <div class="small" style="font-weight:700">Server ishlamagan paytdagi «Q» blankalari <span class="muted" style="font-weight:500">— bo‘lmasa, bo‘sh qoldiring</span></div>
    <div class="small muted">Tizim (server) ishlamagan paytda to‘ldirilgan, hali kiritilmagan «Q» blankalari: pul kassada bor, hisobda hali yo‘q. Kun yopilgach har birini «Q» raqami bilan (izohda) kiriting — ishga-tushirish §8.</div>
    ${late ? `<div class="small" style="color:#B54708;font-weight:700;margin-top:4px">O‘tgan kun yopilmoqda: shu kuni server ishlamagan bo‘lsa — to‘ldirilgan «Q» blankalarini shu yerda ko‘rsating (aks holda ular bugun ortiqcha, keyin kamomad bo‘lib chiqadi).</div>` : ''}
    <div class="grid2" style="margin-top:4px">${lbl('Soni', `<input id="kc-qcnt" type="text" inputmode="numeric" placeholder="0" style="${FLD}">`)}${lbl('Summasi (so‘m)', `<input id="kc-qsum" type="text" inputmode="numeric" placeholder="0" style="${FLD}">`)}</div>
    ${lbl('Blanka raqamlari', `<input id="kc-qnos" type="text" maxlength="300" placeholder="masalan: Q-0012, Q-0013" style="${FLD}">`)}</div>`;
}
function countBind(expected, ob, po) {
  const counted = $('#kc-counted'); fmtInput(counted); fmtInput($('#kc-qsum'));
  const qsum = () => { const el = $('#kc-qsum'); return el ? num(amtRead(el.value).v) : 0; };
  // js-1: e'lon qilinadigan yozuvlar — navbatdagilar + «Yuborilmadi»dan «pul kassada» deb belgilanganlari (tanlov o'zgarsa farq ham)
  const choice = () => { const c = {}; $('#modal').querySelectorAll('[data-flref]').forEach(el => { if (el.checked) c[el.dataset.flref] = el.value; }); return c; };
  let o = outboxDeclare(ob, choice());
  // g7b-v1: smena topshirishda e'lon qilingan yozuvlar — server kabi sanalgan pulga sig'ganicha (qolgan joy: sanalgan − navbat − «Q»)
  const hand = c => handoverRefs(po, o.refs, c - o.sum - qsum());
  // nominallar soni — butun son (dona); boshqa belgi jim o'chirilmaydi (ui-6) — «bad»
  const noms = () => { const o2 = {}; let sum = 0, any = false, bad = false; $('#modal').querySelectorAll('[data-nom]').forEach(el => { const t = String(el.value || '').replace(/\s/g, ''); if (!t) return;
    if (!/^\d+$/.test(t)) { bad = true; return; } const c = Number(t); if (c > 0) { o2[el.dataset.nom] = c; sum += c * Number(el.dataset.nom); any = true; } }); return { o: o2, sum, any, bad }; };
  // reliz 71: sanalgan pul 500 so'mga karrali (hisobdagi qoldiqni ko'chirib yozib bo'lmaydi); mayda tanga haqiqatan bo'lsa — nominallar bilan
  const step = stepOf(ST.ov && ST.ov.state), stepBad = c => { const n = noms(); if (n.any && !n.bad && n.sum === c) return ''; const e = stepErr(c, step);
    return e && e + '. Hisobdagi qoldiqni emas, qo‘lda sanalgan pulni yozing (mayda tanga bo‘lsa — nominallar bo‘yicha)'; };
  // farq — server bilan bir xil: sanalgan − hisobdagi − qurilma navbati − smena topshirishda e'lon qilingan, hali kelmagan (g7v-3) − «Q» blankalari
  const upd = () => { const a = amtRead(counted.value), c = num(a.v), h = hand(c), d = c - expected - o.sum - h.sum - qsum(); const el = $('#kc-diff');
    if (noms().bad) { el.style.color = '#B42318'; el.textContent = 'Nominallar soni — butun son (dona)'; return; }
    if (a.err) { el.style.color = '#B42318'; el.textContent = a.err; return; }
    if (a.v == null) { el.textContent = ''; return; }
    { const e = stepBad(c); if (e) { el.style.color = '#B42318'; el.textContent = e; return; } }
    const small = isSmallDiff(d, step);
    el.style.color = d === 0 || small ? '#157347' : (d < 0 ? '#B42318' : '#B54708');
    el.textContent = (d === 0 ? 'Farq yo‘q ✓' : small ? `Mayda farq ${sgnS(d)} — ${som(step)}dan kam, qo‘lda bo‘lmaydigan pul: tizim o‘zi yozib qo‘yadi, kunni yopavering ✓` : (d < 0 ? `KAMOMAD: ${som(-d)} — shu kun sanasi bilan chiqim hujjati yoziladi (qaror — Direktor)` : `ORTIQCHA: ${som(d)} — shu kun sanasi bilan kirim hujjati yoziladi`))
      + (h.left ? ` · smena yozuvlaridan ${h.left} tasi (${som(h.leftSum)}) sanalgan pulga sig‘madi — ayirilmaydi` : ''); };
  $('#modal').querySelectorAll('[data-nom]').forEach(el => el.addEventListener('input', () => { const n = noms(); if (n.any && !n.bad) counted.value = amtShow(String(n.sum)); upd(); }));
  counted.addEventListener('input', upd); const qs = $('#kc-qsum'); if (qs) qs.addEventListener('input', upd);
  // js-1: «pul kassada» deb belgilangan «Yuborilmadi» yozuvi smena topshirishda ham e'lon qilingan bo'lsa — endi shu qurilma e'lon qiladi:
  //   «Smena topshirishda e'lon qilingan» qatoridan (#kc-ho) chiqadi (server ham ikki marta sanamaydi)
  const hoUpd = () => { const el = $('#kc-ho'); if (!el) return; const hh = handoverRefs(po, o.refs), b = el.querySelector('b');
    el.style.display = hh.count ? '' : 'none'; if (b) b.textContent = `${hh.count} ta, ${som(hh.sum)}`; };
  $('#modal').querySelectorAll('[data-flref]').forEach(el => el.addEventListener('change', () => { o = outboxDeclare(ob, choice()); hoUpd(); upd(); }));
  return () => { o = outboxDeclare(ob, choice());
    const n = noms(), a = amtRead(counted.value), c = num(a.v), h = hand(c), q = $('#kc-qcnt') ? paperRead($('#kc-qcnt').value, $('#kc-qsum').value, $('#kc-qnos').value) : {};
    return { counted: a.v == null ? null : c, countedErr: a.err || (n.bad ? 'Nominallar soni — butun son (dona)' : '') || (a.v == null ? '' : stepBad(c)), denoms: n.any && !n.bad && n.sum === c ? n.o : null,
             pendingRefs: o.refs, pending: o.sum, pendingCount: o.count, failedMissing: o.missing, drop: o.drop,
             handSum: h.sum, handCount: h.count, handLeft: h.left, handLeftSum: h.leftSum, paper: q.paper || null, paperErr: q.err || '', note: $('#kc-note').value.trim() }; };
}
// ---- onlayn kassa (NKM) Z-hisoboti (F1.26): Z dagi SOTUV jamlari yoziladi; tizim fiskal chekli kirim orderlari va terminal
//   to'lovlari bilan solishtiradi (kutilgan summa oldindan ko'rsatilmaydi — kassir Z dagi raqamni yozadi).
const sgnSom = v => num(v) === 0 ? som(0) : `${num(v) > 0 ? '+' : '−'}${som(Math.abs(num(v)))}`;   // g9: farq 0 — «0 so‘m» («−0» emas)
// Reliz 63 (egasi, 2026-12-24): tekshiruv vaqtincha o'chirilgan kun — server «applies: false, off: true» beradi: Z so'ralmaydi, solishtirilmaydi,
//   «mos» ham deyilmaydi. Hozirgi holat — kassa_state / kassa_checks «zCheck» ({on, from}); o'chirish va yoqish — «Kassa sozlamalari» (Direktor).
export const zOffText = zc => zc && zc.on === false ? `vaqtincha o‘chirilgan${zc.from ? ` (${dmy(zc.from)} kunidan)` : ''}` : '';
export function zText(z) {   // kun javobidagi «z» → qisqa holat matni ('' — ko'rsatiladigan narsa yo'q)
  if (!z || !z.applies) return '';
  if (!z.recorded) return z.needed ? 'kiritilmagan' : '';
  if (z.missing) return 'yo‘q' + (z.reason ? ` (${z.reason})` : '');
  if (z.ok === false) return 'farq: ' + [num(z.diffCash) ? `naqd ${sgnSom(z.diffCash)}` : '', num(z.diffCard) ? `karta ${sgnSom(z.diffCard)}` : ''].filter(Boolean).join(', ');
  return z.ok === true ? 'mos' : 'kiritilgan';
}
function zFields(z) {
  z = z || {};
  const v = x => x == null ? '' : String(num(x)).replace(/\B(?=(\d{3})+(?!\d))/g, ' '), m = !!z.missing;
  return `<div class="small" style="font-weight:700;margin-top:12px">Onlayn kassa (NKM) Z-hisoboti${z.needed === false ? ' <span class="muted" style="font-weight:500">— shu kuni fiskal chek bo‘lmagan bo‘lsa, shart emas</span>' : ''}</div>
    <div class="small muted">Kun oxirida kassa apparati chiqargan Z-hisobotdagi sotuv jamlari (qaytarishlarsiz). Tizim fiskal chekli kirim orderlari va terminal to‘lovlari bilan solishtiradi.</div>
    <div class="grid2" style="margin-top:4px">${lbl('Z-hisobot №', `<input id="kz-no" type="text" maxlength="20" value="${esc(m ? '' : (z.no || ''))}" style="${FLD}">`)}${lbl('Naqd (so‘m)', `<input id="kz-cash" type="text" inputmode="numeric" placeholder="0" value="${esc(m ? '' : v(z.cash))}" style="${FLD}">`)}</div>
    <div class="grid2">${lbl('Bank kartasi (so‘m)', `<input id="kz-card" type="text" inputmode="numeric" placeholder="0" value="${esc(m ? '' : v(z.card))}" style="${FLD}">`)}<span></span></div>
    <label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:6px"><input type="checkbox" id="kz-miss" style="${CHK}"${m ? ' checked' : ''}> Z-hisobot yo‘q (kassa apparati ishlamadi yoki hisobot hozir qo‘lda emas — keyin «Z» tugmasi bilan kiritiladi)</label>
    <div id="kz-why-box"${m ? '' : ' style="display:none"'}>${lbl('Sababi', `<input id="kz-why" type="text" maxlength="300" value="${esc(m ? (z.reason || '') : '')}" style="${FLD}">`)}</div>`;
}
function zBind() {   // o'qish funksiyasini qaytaradi: {z} | {err} | {} (hech narsa kiritilmagan)
  ['#kz-cash', '#kz-card'].forEach(s => { const el = $(s); if (el) fmtInput(el); });
  const mb = $('#kz-miss'); if (mb) mb.onchange = () => { $('#kz-why-box').style.display = mb.checked ? '' : 'none'; };
  return () => {
    if (!$('#kz-no')) return {};
    if ($('#kz-miss').checked) { const r = $('#kz-why').value.trim(); return r.length < 5 ? { err: 'Z-hisobot yo‘qligi sababini yozing (kamida 5 belgi)' } : { z: { missing: true, reason: r } }; }
    const no = $('#kz-no').value.trim(), c = amtRead($('#kz-cash').value), k = amtRead($('#kz-card').value);
    if (!no && c.v == null && !c.err && k.v == null && !k.err) return {};
    if (!/^[0-9A-Za-z/-]{1,20}$/.test(no)) return { err: 'Z-hisobot raqamini kiriting (harf, raqam, «-» yoki «/»)' };
    if (c.err || k.err) return { err: 'Z-hisobot: ' + (c.err || k.err) };   // ui-6
    if (c.v == null || k.v == null) return { err: 'Z-hisobotdagi naqd va bank kartasi summalarini kiriting (bo‘lmasa — 0)' };
    return { z: { no, cash: c.v, card: k.v } };
  };
}
function zToast(z) {   // yopish / kiritishdan keyin solishtirish natijasi
  if (!z || !z.applies || !z.recorded || z.missing) return;
  if (z.ok) C.toast('Z-hisobot tizim bilan mos ✓');
  else C.toast(`Z-hisobot ${zText(z)} — buxgalter kunni izoh bilan tekshiradi`, true);
}
function zSummary(z) { return z.missing ? `Z-hisobot: yo‘q (${z.reason})` : `Z-hisobot № ${z.no}: naqd ${som(z.cash)}, karta ${som(z.card)}`; }
function openZForm(day) {
  const d = (ST.ov.days || []).find(x => String(x.day) === String(day)); if (!d) return;
  $('#modal').innerHTML = `<div class="modal-h"><h3>Z-hisobot — ${esc(dmy(day))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">${zFields(d.z)}<div class="small muted" style="margin-top:8px">Kun tekshirilguncha kiritiladi yoki tuzatiladi; har o‘zgarish kun jurnalida qoladi.</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kz-save">Saqlash</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const read = zBind();
  $('#kz-save').onclick = async () => { const zr = read();
    if (zr.err) { C.toast(zr.err, true); return; }
    if (!zr.z) { C.toast('Z-hisobot ma’lumotini kiriting yoki «Z-hisobot yo‘q»ni belgilang', true); return; }
    $('#kz-save').disabled = true;
    await act('kassa_day_z', { p: { desk: ST.desk, day, z: zr.z } }, 'Z-hisobot saqlandi', r => zToast(r && r.day && r.day.z));
    const b = $('#kz-save'); if (b) b.disabled = false; };
}
const commissionFields = () => `<div class="small" id="kcm-h" style="font-weight:700;margin-top:10px">Komissiya (kassir o‘rniga yopilganda kamida 2 kishi)</div>${[0, 1, 2].map(i => `<div class="grid2" style="margin-top:6px"><input data-ct="${i}" type="text" placeholder="Lavozimi" maxlength="120" style="${FLD}"><input data-cn="${i}" type="text" placeholder="F.I.Sh." maxlength="200" style="${FLD}"></div>`).join('')}`;
const commissionRead = () => [0, 1, 2].map(i => ({ title: ($('#modal').querySelector(`[data-ct="${i}"]`) || {}).value || '', name: (($('#modal').querySelector(`[data-cn="${i}"]`) || {}).value || '').trim() })).filter(x => x.name.length >= 3);
// F2.8 (INV-16): komissiya inventarizatsiyasi — oylik / yillik sanash (kunni yopishda; dekabrda — yillik) va moddiy javobgar shaxs
//   almashganda (smena topshirishda). Doimiy komissiya (2-buyruq): rais — direktor, a'zolar — bosh buxgalter, moliya menejeri; kassir
//   (moddiy javobgar) a'zo emas, ishtirok etadi. Server: kassa_day_close (inv), kassa_handover (mol) — komissiya kamida 2 kishi.
const INV_TITLES = ['Rais — direktor', 'A’zo — bosh buxgalter', 'A’zo — moliya menejeri'];
// Oyning oxirgi ish kuni (dushanba–juma; bayramlar hisobga olinmaydi — faqat taklif): keyingi ish kuni boshqa oyga tushadi
export function lastWorkday(day) {
  const d = new Date(String(day || '').slice(0, 10) + 'T12:00:00Z'); if (isNaN(d)) return false;
  const mo = d.getUTCMonth();
  do { d.setUTCDate(d.getUTCDate() + 1); } while (d.getUTCDay() === 0 || d.getUTCDay() === 6);
  return d.getUTCMonth() !== mo;
}
// Foydalanilmagan qat'iy hisobdagi blankalar («Q» kvitansiyalari): soni va raqamlari birga; ikkalasi bo'sh — yozilmaydi (server: app.kassa_blanks)
export function blanksRead(cnt, nos) {
  const c = String(cnt == null ? '' : cnt).trim(), n = String(nos == null ? '' : nos).trim();
  if (!c && !n) return {};
  if (!/^\d{1,5}$/.test(c)) return { err: '«Q» blankalari soni — butun son (blanka yo‘q bo‘lsa — 0)' };
  const k = Number(c);
  if (k > 0 && !n) return { err: '«Q» blankalari raqamlarini yozing (masalan 0013–0050)' };
  if (k === 0 && n) return { err: '«Q» blankalari 0 ta bo‘lsa, raqam yozilmaydi' };
  return { blanks: { count: k, nos: n.slice(0, 300) } };
}
const invBlock = (pre, on, label, hint) => `<div style="margin-top:12px;border:1px solid var(--border-2);border-radius:10px;padding:10px 12px">
    <label class="small" style="display:flex;gap:8px;align-items:flex-start;font-weight:700"><input type="checkbox" id="${pre}-inv" style="${CHK}"${on ? ' checked' : ''}> ${esc(label)}</label>
    <div class="small muted" style="margin-top:4px">${esc(hint)}</div>
    <div id="${pre}-inv-box"${on ? '' : ' style="display:none"'}><div class="grid2">${lbl('«Q» blankalari (foydalanilmagan), soni', `<input id="${pre}-bcnt" type="text" inputmode="numeric" maxlength="5" placeholder="0" style="${FLD}">`)}${lbl('Raqamlari', `<input id="${pre}-bnos" type="text" maxlength="300" placeholder="masalan 0013–0050" style="${FLD}">`)}</div></div></div>`;
// Belgi o'zgarganda: blankalar maydoni, komissiya bloki (kassir o'rniga yoki inventarizatsiya) va lavozimlar taklifi. O'qish: {on, blanks?, err?}
function invBind(pre, needC) {
  const cb = $(`#${pre}-inv`), box = $(`#${pre}-inv-box`), cm = $('#kc-comm'), h = $('#kcm-h');
  const upd = () => { const on = !!(cb && cb.checked);
    if (box) box.style.display = on ? '' : 'none';
    if (cm) cm.style.display = needC || on ? '' : 'none';
    if (h) h.textContent = on ? 'Inventarizatsiya komissiyasi (rais va kamida 1 a’zo; kassir — ishtirokchi)' : 'Komissiya (kassir o‘rniga yopilganda kamida 2 kishi)';
    if (on) INV_TITLES.forEach((t, i) => { const el = $('#modal').querySelector(`[data-ct="${i}"]`); if (el && !el.value) el.value = t; }); };
  if (cb) cb.onchange = upd;
  upd();
  return () => { if (!(cb && cb.checked)) return { on: false };
    return Object.assign({ on: true }, blanksRead(($(`#${pre}-bcnt`) || {}).value, ($(`#${pre}-bnos`) || {}).value)); };
}
const invLine = iv => iv.on ? `\nKomissiya inventarizatsiyasi (INV-16)${iv.blanks ? ` · «Q» blankalari: ${iv.blanks.count} ta${iv.blanks.nos ? ', № ' + iv.blanks.nos : ''}` : ''}` : '';
// Inventarizatsiya dalolatnomasi (INV-16) — kunning oxirgi oylik / yillik sanashi (kunni yopgandan keyin)
async function printInvAct(day) {
  try { const book = await call('kassa_day_book', { p_desk: ST.desk, p_day: day });
    const c = (book.counts || []).filter(x => x.kind === 'monthly' || x.kind === 'yearly').pop();
    if (c) await printCount(book, c.id); }
  catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
}
// Kunni yopish (state-2, CT-15): avval qurilma navbati yuboriladi (internet bo'lsa), keyin oyna yangi qoldiq bilan ochiladi — qolgan (yuborilmagan)
//   navbat yozuvlari kaliti bilan «hali o'tkazilmagan» bo'lib yuboriladi (yopish bloklanmaydi); server qoldiq oyna ochilgandan keyin o'zgargan
//   bo'lsa rad etadi (kassa:stale) — oyna qayta ochiladi. Natija xabarida — server hisoblagan farq. crit-3: «Q» blankalari — alohida.
//   js-1: «Yuborilmadi» yozuvlarining har biriga tanlov majburiy; «navbatdan o'chirilsin» deganlari — kun yopilgach olinadi (dropOutbox).
//   js-3: navbat — faqat asosiy kassada (deskOutbox): sinov kassasida ko'rsatilmaydi va yuborilmaydi.
const dropOutbox = refs => { if (C.outboxRemove) (refs || []).forEach(id => C.outboxRemove(id)); };
const failedAsk = 'Server rad etgan («Yuborilmadi») har bir to‘lov uchun tanlang: pul kassadami yoki qayta kiritilgan (pul qaytarilgan)mi';
async function openCloseForm() {
  if (C.flushOutbox) { try { await C.flushOutbox(); } catch (_) { /* internet yo'q — navbatda qolganlari e'lon qilinadi */ } await reload().catch(() => {}); }
  const od = ST.ov && ST.ov.state.openDay, m = me(); if (!od) return;
  const ob = deskOutbox(ST.desk, C.outboxCash ? C.outboxCash() : null);
  const isTest = !!(ST.ov.state.desk && ST.ov.state.desk.isTest), oz = od.z || {}, noZ = isTest || !!oz.off, late = String(od.day) < String(ST.ov.state.today || '');
  // sec-2: kassa egasi (kun kassiri) bo'lmagan kassir, Direktor, Moliya menejeri — kassir o'rniga: komissiya (server ham tekshiradi)
  const needC = needCommission(od, m);
  const instead = needC && od.cashierUid ? `<div class="small" style="margin-top:8px;background:#FEF3E2;color:#B54708;border-radius:10px;padding:8px 10px;font-weight:600">Kassa egasi — ${esc(od.cashierName || nameOf(od.cashierUid))}. Uning o‘rniga yopilmoqda: komissiya (kamida 2 kishi) dalolatnomani imzolaydi; kamomad bo‘lsa, javobgarni Direktor tanlaydi.</div>` : '';
  // F2.8 (INV-16; server 18-reliz va undan keyin): belgini komissiya o'zi qo'yadi — oyning oxirgi ish kunida eslatma (oldindan belgilanmaydi:
  //   komissiyasiz yopilayotgan kun to'xtab qolmasin; o'tkazilmagani oy oxiri ro'yxatida va nazorat ro'yxatida ko'rinadi)
  const invOk = Number(ST.ov.state.version || 0) >= 18, invDay = invOk && lastWorkday(od.day);
  const invHtml = invOk ? invBlock('kc', false, `${String(od.day).slice(5, 7) === '12' ? 'Yillik' : 'Oylik'} komissiya inventarizatsiyasi (INV-16)`,
    (invDay ? 'Bugun — oyning oxirgi ish kuni: kun komissiya ishtirokida sanab yopiladi. ' : '') + 'Har oyning oxirgi ish kuni kassadagi pul va qat’iy hisobdagi blankalar doimiy komissiya ishtirokida sanaladi (rais — direktor, a’zolar — bosh buxgalter, moliya menejeri; kassir ishtirok etadi). Dekabrda — yillik. Dalolatnoma INV-16 shaklida chop etiladi.') : '';
  $('#modal').innerHTML = `<div class="modal-h"><h3>Kunni yopish — ${esc(dmy(od.day))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">${countFields(num(od.balance), ob, { paper: true, late, po: od.pendingOpen })}${instead}${invHtml}<div id="kc-comm"${needC ? '' : ' style="display:none"'}>${commissionFields()}</div>${noZ ? '' : zFields(oz)}
      <div class="small muted" style="margin-top:8px">Yopilgach bu kunga hujjat yozilmaydi (faqat Direktor qayta ochadi). Kassa kitobi varag‘ini 2 nusxada chop eting va imzolang.</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kc-save">Sanab yopish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const read = countBind(num(od.balance), ob, od.pendingOpen), zRead = zBind(), invRead = invBind('kc', needC);
  $('#kc-save').onclick = async () => {
    const v = read(); if (v.countedErr) { C.toast(v.countedErr, true); return; }
    if (v.counted == null) { C.toast('Sanalgan summani kiriting (0 bo‘lsa — 0)', true); return; }
    if (v.failedMissing) { C.toast(failedAsk, true); return; }   // js-1
    if (v.paperErr) { C.toast(v.paperErr, true); return; }
    // expected — oynadagi qoldiq (state-2: shu orada o'zgargan bo'lsa server rad etadi); pendingRefs — navbat yozuvlari kaliti bilan
    const p = { desk: ST.desk, day: od.day, counted: v.counted, expected: num(od.balance), pendingRefs: v.pendingRefs, note: v.note };
    if (v.paper) p.paper = v.paper;
    if (v.denoms) p.denoms = v.denoms;
    const iv = invRead(); if (iv.err) { C.toast(iv.err, true); return; }
    if (needC || iv.on) { p.commission = commissionRead(); if (p.commission.length < 2) { C.toast(iv.on ? 'Inventarizatsiya komissiyasini kiriting: rais va kamida 1 a’zo (F.I.Sh.)' : 'Komissiya a’zolarini kiriting (kamida 2 kishi)', true); return; } }
    if (iv.on) { p.inv = true; if (iv.blanks) p.blanks = iv.blanks; }
    const zr = zRead(); if (zr.err) { C.toast(zr.err, true); return; }
    if (zr.z) p.z = zr.z;
    else if (!noZ && oz.needed && !confirm('Onlayn kassa Z-hisoboti kiritilmadi.\n\nKun yopiladi, lekin nazorat ro‘yxatida ko‘rinadi va kunni tekshirishda izoh talab qilinadi. Z-hisobotni keyin «Z» tugmasi bilan kiritish mumkin.\n\nDavom etilsinmi?')) return;
    const qs = v.paper ? v.paper.sum : 0, d = v.counted - num(od.balance) - v.pending - v.handSum - qs;   // g7v-3: server ham shunday hisoblaydi
    if (!confirm(`Kun yopilsinmi? ${dmy(od.day)}\n\nSanalgan: ${som(v.counted)}\nHisobda: ${som(od.balance)}${v.pending ? `\nQurilma navbatida (hali o‘tkazilmagan): ${som(v.pending)} (${v.pendingCount} ta)` : ''}${v.handSum ? `\nSmena topshirishda e’lon qilingan, hali kelmagan: ${som(v.handSum)} (${v.handCount} ta)` : ''}${v.handLeft ? `\nSanalgan pulga sig‘magan smena yozuvlari (ayirilmaydi): ${som(v.handLeftSum)} (${v.handLeft} ta)` : ''}${qs ? `\n«Q» blankalari: ${som(qs)} (${v.paper.count} ta, № ${v.paper.nos})` : ''}${v.drop.length ? `\nNavbatdan o‘chiriladi (qayta kiritilgan / pul qaytarilgan): ${v.drop.length} ta` : ''}\n${d === 0 ? 'Farq yo‘q.' : isSmallDiff(d, stepOf(ST.ov.state)) ? 'Mayda farq: ' + sgnS(d) + ' (kamomad emas — qo‘lda bo‘lmaydigan pul).' : (d < 0 ? 'KAMOMAD: ' + som(-d) : 'ORTIQCHA: ' + som(d))}${p.z ? '\n' + zSummary(p.z) : ''}${invLine(iv)}`)) return;
    $('#kc-save').disabled = true;
    await act('kassa_day_close', { p }, r => 'Kun yopildi: ' + countResultText(r, stepOf(ST.ov && ST.ov.state)), async r => { dropOutbox(v.drop); zToast(r && r.day && r.day.z);
      if (reportsOn(ST.ov && ST.ov.state)) { openCloseDone(od.day, r, iv.on); return; }   // reliz 61: «hisobotlar tayyor» oynasi (KO-4, RP-02, INV-16, Excel)
      if (iv.on && confirm('Inventarizatsiya dalolatnomasi (INV-16) chop etilsinmi?')) await printInvAct(od.day);
      if (confirm('Kassa kitobi varag‘i (KO-4) chop etilsinmi?')) printBook(od.day); },
      staleReopen(openCloseForm));
    const b = $('#kc-save'); if (b) b.disabled = false;
  };
}
// Smena topshirish (state-6): IKKI BOSQICH — topshiruvchi pulni qabul qiluvchi bilan birga sanaydi va yozadi (qabul kutiladi); qabul qiluvchi
//   o'z hisobidan «Qabul qildim» deydi (kartadagi tugma) — shundagina dalolatnoma, farq hujjati va yangi kassa egasi. Kassa egasi bo'lmagan
//   kassir yoki Direktor — kassir o'rniga, komissiya bilan (sec-2; o'zi qabul qiluvchi bo'lishi ham mumkin).
async function openHandoverForm() {
  if (C.flushOutbox) { try { await C.flushOutbox(); } catch (_) { /* internet yo'q */ } await reload().catch(() => {}); }   // state-2: avval navbat yuboriladi
  const od = ST.ov && ST.ov.state.openDay, m = me(); if (!od || ST.ov.state.handover) return;
  const holder = deskHolder(od, m), needC = needCommission(od, m);
  const opsL = (ST.refs.operators || []).filter(o => o.uid !== holder);
  const ob = deskOutbox(ST.desk, C.outboxCash ? C.outboxCash() : null);   // js-3: navbat — faqat asosiy kassada
  $('#modal').innerHTML = `<div class="modal-h"><h3>Smena topshirish — ${esc(dmy(od.day))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">${lbl('Qabul qiluvchi kassir', `<select id="kh-to" style="${FLD}"><option value="">— tanlang —</option>${opsL.map(o => `<option value="${esc(o.uid)}">${esc(o.name)}${o.uid === m.uid ? ' (o‘zim)' : ''}</option>`).join('')}</select>`, ';margin-top:0')}
      ${needC ? `<div class="small" style="margin-top:8px;background:#FEF3E2;color:#B54708;border-radius:10px;padding:8px 10px;font-weight:600">${holder ? `Kassa egasi — ${esc(od.cashierName || nameOf(holder))}. ` : ''}Siz kassir o‘rniga topshiryapsiz: komissiya (kamida 2 kishi) bilan.</div>` : ''}
      ${countFields(num(od.balance), ob, { po: od.pendingOpen })}${Number(ST.ov.state.version || 0) >= 18 ? invBlock('kh', false, 'Moddiy javobgar shaxs almashadi (yangi kassir, uzoq ta’til, ishdan ketish) — komissiya inventarizatsiyasi (INV-16)',
        'Kassir ↔ o‘rinbosar smenasi — oddiy topshirish (belgilanmaydi). Moddiy javobgar shaxs almashganda kassa komissiya bilan inventarizatsiya qilinadi (BHMS 19): komissiya — kamida 2 kishi, dalolatnoma INV-16 shaklida.') : ''}<div id="kc-comm"${needC ? '' : ' style="display:none"'}>${commissionFields()}</div><div class="small muted" style="margin-top:8px">Pul ikkala kassir ishtirokida sanaladi. Topshirilgach qabul qiluvchi o‘z hisobidan «Qabul qildim» deydi — shundagina smena o‘tadi va farq bo‘lsa hujjat yoziladi (kassa egasi — topshiruvchi nomidan). Qabul qilinguncha kassada hujjat yozilmaydi; kun ochiq qoladi.</div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kh-save">Topshirish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const read = countBind(num(od.balance), ob, od.pendingOpen), invRead = invBind('kh', needC);
  $('#kh-save').onclick = async () => { const v = read(), to = $('#kh-to').value;
    if (!to) { C.toast('Qabul qiluvchi kassirni tanlang', true); return; }
    if (v.countedErr) { C.toast(v.countedErr, true); return; }
    if (v.counted == null) { C.toast('Sanalgan summani kiriting', true); return; }
    if (v.failedMissing) { C.toast(failedAsk, true); return; }   // js-1
    const p = { desk: ST.desk, counted: v.counted, expected: num(od.balance), pendingRefs: v.pendingRefs, toUid: to, note: v.note }; if (v.denoms) p.denoms = v.denoms;
    const iv = invRead(); if (iv.err) { C.toast(iv.err, true); return; }
    if (needC || iv.on) { p.commission = commissionRead(); if (p.commission.length < 2) { C.toast(iv.on ? 'Inventarizatsiya komissiyasini kiriting: kamida 2 kishi (F.I.Sh.)' : 'Komissiya a’zolarini kiriting (kamida 2 kishi)', true); return; } }
    if (iv.on) { p.mol = true; if (iv.blanks) p.blanks = iv.blanks; }
    $('#kh-save').disabled = true;
    await act('kassa_handover', { p }, r => 'Smena topshirish yozildi (' + countResultText(r, stepOf(ST.ov && ST.ov.state)) + ') — qabul qiluvchi o‘z hisobidan «Qabul qildim» desin', () => dropOutbox(v.drop), staleReopen(openHandoverForm));
    const b = $('#kh-save'); if (b) b.disabled = false; };
}
// Smenani qabul qilish (qabul qiluvchi): tasdiqdan keyin topshirish-qabul dalolatnomasi chop etishga taklif qilinadi (ikkala ism bilan).
function acceptHandover(id) {
  const h = ST.ov.state.handover; if (!h || h.id !== id) return;
  const d0 = num(h.diff), hn = u => (u && h.names && h.names[u]) || nameOf(u);
  // state-2: topshirishda saqlangan hali o'tkazilmagan navbat yozuvlari (topshiruvchi qurilmasidan; g7v-3: shu kungi oldingi smena
  //   topshirishlaridan qolganlari ham — shuning uchun qaysi qurilmada ekani aytilmaydi) — dalolatnomaga o'zgarmay o'tadi
  const np = (h.pendingRefs || []).length;
  if (!confirm(`Smenani qabul qilasizmi?${h.molChange ? ' (moddiy javobgar almashganda — komissiya inventarizatsiyasi, INV-16)' : ''}\n\nTopshiruvchi: ${h.fromUid ? hn(h.fromUid) : '—'}\nSanalgan: ${som(h.counted)}\nHisobda: ${som(h.expected)}${num(h.pendingSum) ? '\nHali o‘tkazilmagan navbat yozuvlari: ' + som(h.pendingSum) + (np ? ` (${np} ta)` : '') : ''}\n${d0 === 0 ? 'Farq yo‘q.' : (isSmallDiff(d0, stepOf(ST.ov.state)) ? 'Mayda farq: ' + sgnS(d0) : d0 < 0 ? 'KAMOMAD: ' + som(-d0) : 'ORTIQCHA: ' + som(d0)) + ' — shu kun hujjati topshiruvchi nomidan yoziladi.'}\n\nQabul qilgach kassa siz zimmangizda bo‘ladi.`)) return;
  act('kassa_handover_accept', { p_id: id }, 'Smena qabul qilindi', async r => {
    if (!(r && r.count && r.count.id) || !confirm(r.count.molChange ? 'Inventarizatsiya dalolatnomasi (INV-16) chop etilsinmi?' : 'Smena topshirish-qabul dalolatnomasi chop etilsinmi?')) return;
    try { const book = await call('kassa_day_book', { p_desk: ST.desk, p_day: r.count.day }); await printCount(book, r.count.id); } catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
  });
}
function openVerifyForm(day) {
  const dd = (ST.ov.days || []).find(x => String(x.day) === String(day)) || {}, zz = dd.z || {}, zNeed = !!(zz.applies && zz.ok === false);
  // state-2, crit-3: kun hali bog'lanmagan yozuvlar bilan yopilgan (navbat yozuvining kech kirim orderi hali kelmagan; «Q» blankalari) — izoh majburiy
  const pTxt = pendingText(dd.pendingOpen);
  $('#modal').innerHTML = `<div class="modal-h"><h3>Kunni tekshirish — ${esc(dmy(day))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Kassa kitobi varag‘i va unga ilova qilingan kirim / chiqim orderlari qog‘ozda qabul qilinadi va tizimdagi yozuvlar bilan solishtiriladi. Tekshirilgan kun endi o‘zgarmaydi.</div>
      ${pTxt ? `<div class="small" id="kv-pend" style="margin-top:10px;background:#FDECEC;color:#B42318;border-radius:10px;padding:10px 12px"><b>Kun hali o‘tkazilmagan yozuvlar bilan yopilgan:</b> ${esc(pTxt)}. Kassir bilan aniqlang (navbat yuborilmaganmi, «Q» yozuvlari kiritilganmi — izohida «Q» raqami); sababini izohda yozing (majburiy).</div>` : ''}
      ${zNeed ? `<div class="small" id="kv-z" style="margin-top:10px;background:#FDECEC;color:#B42318;border-radius:10px;padding:10px 12px"><b>Onlayn kassa Z-hisoboti: ${esc(zText(zz))}.</b>${zz.recorded && !zz.missing ? ` Tizimda: naqd ${esc(som(zz.expCash))} (${esc(String(num(zz.nCash)))} chek), karta ${esc(som(zz.expCard))} (${esc(String(num(zz.nCard)))} ta).` : ''} Qog‘ozdagi Z-hisobot bilan solishtiring; sababini izohda yozing (majburiy).</div>` : ''}
      <label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:10px;font-weight:700"><input type="checkbox" id="kv-papers" style="${CHK}"> Qog‘oz hujjatlar va ilovalarni oldim, yozuvlarni tekshirdim</label>
      ${lbl('Izoh', `<input id="kv-note" type="text" maxlength="300" style="${FLD}">`)}</div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kv-save">Tekshirdim</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#kv-save').onclick = async () => { if (!$('#kv-papers').checked) { C.toast('Avval qog‘oz hujjatlar olinganini belgilang', true); return; }
    if (pTxt && $('#kv-note').value.trim().length < 5) { C.toast('Hali o‘tkazilmagan yozuvlar bo‘yicha sababni izohda yozing (kamida 5 belgi)', true); return; }
    if (zNeed && $('#kv-note').value.trim().length < 5) { C.toast('Z-hisobot bo‘yicha sababni izohda yozing (kamida 5 belgi)', true); return; }
    $('#kv-save').disabled = true; await act('kassa_day_verify', { p_desk: ST.desk, p_day: day, p_papers: true, p_note: $('#kv-note').value.trim() }, 'Kun tekshirildi'); const b = $('#kv-save'); if (b) b.disabled = false; };
}
// Kamomad bo'yicha qaror (sec-2, sec-4): kassa egasi va pulni sanagan xodim alohida, shu kungi smena topshirishlar. «Xodim zimmasiga» —
//   FAQAT xodim kartasiga: standart javobgar faqat kassa egasi o'zi sanagan va kassaga boshqa hech kim tegmagan bo'lsa (server — defaultParty);
//   aks holda Direktor kartani tanlaydi — sababi server matnidan (defaultWhy, g6v-3), kassa egasidan boshqa kassa orderi o'tkazgan / bekor
//   qilganlar ismi bilan (others, g6v-1).
async function openDecideForm(id) {
  const x = (ST.ov.shortages || []).find(s => s.id === id); if (!x) return;
  let people = [];
  try { people = await loadPeople(); } catch (_) { people = []; }
  const nm = u => (u && x.names && x.names[u]) || nameOf(u);
  const ST_HO = { pending: 'qabul kutilmoqda', accepted: 'qabul qilingan', cancelled: 'bekor qilingan' };
  const hist = (x.handovers || []).map(h => { const hn = u => (u && h.names && h.names[u]) || nameOf(u);
    return `<div>${esc(hm(h.createdAt))} · ${esc(h.fromUid ? hn(h.fromUid) : '—')} → ${esc(hn(h.toUid))} · sanalgan ${esc(som(h.counted))}${num(h.diff) ? ' · farq ' + esc(sgnS(h.diff)) : ''} · ${esc(ST_HO[h.status] || h.status)}${h.byUid && h.byUid !== h.fromUid ? ' · sanadi: ' + esc(hn(h.byUid)) : ''}${h.cancelReason ? ' — ' + esc(h.cancelReason) : ''}</div>`; }).join('');
  const byOther = !!(x.countedBy && x.countedBy !== x.cashierUid);
  const why = shortageWhy(x), others = (Array.isArray(x.others) ? x.others : []).map(nm);
  $('#modal').innerHTML = `<div class="modal-h"><h3>Kamomad bo‘yicha qaror</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small" style="background:#FDECEC;color:#B42318;border-radius:10px;padding:10px 12px;font-weight:700">${esc(dmy(x.day))} · Ch-${esc(String(x.no))} · ${esc(som(x.amount))} · ${x.kind === 'handover' ? 'smena topshirishda' : 'kunni yopishda'}</div>
      <div class="small" style="margin-top:8px" id="kd-who">Kassa egasi (kassir): <b>${esc(x.cashierUid ? nm(x.cashierUid) : 'aniqlanmagan')}</b>${x.countedBy ? ` · sanadi: <b>${esc(nm(x.countedBy))}</b>${byOther ? ' (kassir o‘rniga, komissiya bilan)' : ''}` : ''}${x.kind === 'handover' && x.toUid ? ` · qabul qildi: <b>${esc(nm(x.toUid))}</b>` : ''}</div>
      ${others.length ? `<div class="small" style="margin-top:4px" id="kd-others">Kassa egasidan boshqa kassa orderi o‘tkazgan yoki bekor qilgan: <b>${esc(others.join(', '))}</b></div>` : ''}
      ${hist ? `<div class="small muted" style="margin-top:6px"><b>Shu kungi smena topshirishlar:</b>${hist}</div>` : ''}
      ${lbl('Qaror', `<select id="kd-dec" style="${FLD}"><option value="employee">Xodim zimmasiga (yozma rozilik yoki to‘liq moddiy javobgarlik bilan)</option><option value="writeoff">Hisobdan chiqarish (aybdor aniqlanmadi)</option></select>`)}
      <div id="kd-emp">${lbl('Javobgar xodim (xodim kartasi)', `<select id="kd-party" style="${FLD}"><option value="">— tanlang —</option>${(people || []).map(p => `<option value="${esc(p.ref)}"${p.ref === x.defaultParty ? ' selected' : ''}>${esc(p.name)}${p.left ? ' (ketgan)' : ''}${p.pos ? ' · ' + esc(p.pos) : ''}</option>`).join('')}</select>`)}
        <div class="small muted" style="margin-top:4px">${x.defaultParty ? 'Kassa egasi pulni o‘zi sanagan — uning kartasi tanlangan (boshqasini tanlash mumkin).' : esc(why) + ' — javobgar xodim kartasini tanlang.'}</div></div>
      ${lbl('Asos <span class="muted" style="font-weight:500">— buyruq / tushuntirish xati</span>', `<input id="kd-note" type="text" maxlength="300" style="${FLD}">`)}</div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kd-save">Qarorni saqlash</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const sync = () => { $('#kd-emp').style.display = $('#kd-dec').value === 'employee' ? '' : 'none'; };
  $('#kd-dec').onchange = sync; sync();
  $('#kd-save').onclick = async () => { const n = $('#kd-note').value.trim(), dec = $('#kd-dec').value, party = $('#kd-party').value;
    if (n.length < 5) { C.toast('Qaror asosini yozing', true); return; }
    if (dec === 'employee' && !party) { C.toast('Javobgar xodim kartasini tanlang', true); return; }
    const args = { p_doc_id: id, p_decision: dec, p_note: n }; if (dec === 'employee') args.p_party = party;
    $('#kd-save').disabled = true; await act('kassa_shortage_decide', args, 'Qaror saqlandi'); const b = $('#kd-save'); if (b) b.disabled = false; };
}
function openOpeningForm() {
  const s = ST.ov.state;
  $('#modal').innerHTML = `<div class="modal-h"><h3>Boshlang‘ich qoldiq</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Komissiya kassadagi pulni sanaydi (dalolatnoma). Shu summa birinchi kassa kunining «kun boshi» bo‘ladi. Kassa ishga tushgach bu qiymat o‘zgarmaydi.</div>
      <div class="grid2">${lbl('Sanalgan summa (so‘m)', `<input id="ko-amt" type="text" inputmode="numeric" placeholder="sanalgan summa (pul yo‘q bo‘lsa — 0 yozing)" value="${s.desk.openingAmount != null ? esc(String(num(s.desk.openingAmount)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ')) : ''}" style="${FLD}">`)}${lbl('Birinchi kassa kuni', `<input id="ko-day" type="date" value="${esc(s.desk.startDay || s.today)}" style="${FLD}">`)}</div>
      ${commissionFields().replace('Komissiya (kassir o‘rniga yopilganda kamida 2 kishi)', 'Komissiya a’zolari')}
      ${lbl('Izoh', `<input id="ko-note" type="text" maxlength="300" placeholder="masalan: 30.12 sanash dalolatnomasi № 1" style="${FLD}">`)}</div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="ko-save">Saqlash</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal; fmtInput($('#ko-amt')); stepBind($('#ko-amt'), { step: () => stepOf(s) });
  $('#ko-save').onclick = async () => { const ar = amtRead($('#ko-amt').value); if (ar.err) { C.toast(ar.err, true); return; }
    const a = ar.v; if (a == null) { C.toast('Summani kiriting (pul bo‘lmasa — 0)', true); return; }
    { const e = stepErr(a, stepOf(s)); if (e) { C.toast(e, true); return; } }   // reliz 71
    if (!$('#ko-day').value) { C.toast('Birinchi kassa kunini tanlang', true); return; }
    $('#ko-save').disabled = true; await act('kassa_opening_set', { p: { desk: ST.desk, amount: num(a), startDay: $('#ko-day').value, note: $('#ko-note').value.trim(), commission: commissionRead() } }, 'Boshlang‘ich qoldiq saqlandi'); const b = $('#ko-save'); if (b) b.disabled = false; };
}
// Qayta ishga tushirish (ishga-tushirish §9; ui-5): to'xtatilgan kassada komissiya pulni sanaydi; sanalgan summa qayta ochilgan birinchi
//   kun boshi bo'ladi, oxirgi kun oxiri bilan farqi — texnik dalolatnoma (D-, OP-23). Kassirga kamomad / ortiqcha yozilmaydi. Keyin —
//   «⚙ Sozlamalar»da ishga tushadigan kun = shu kun (server boshqa sanani qabul qilmaydi).
function openRestartForm() {
  const s = ST.ov.state, ld = s.lastDay || {}, rs = (s.desk && s.desk.restart) || null, X = num(ld.closing);
  const next = ld.day ? new Date(Date.parse(String(ld.day) + 'T00:00:00Z') + 864e5).toISOString().slice(0, 10) : '';
  const minDay = [String(s.today || ''), next].sort().pop();
  $('#modal').innerHTML = `<div class="modal-h"><h3>Qayta ishga tushirish</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">To‘xtatilgan kassa yangi komissiya sanashi bilan qayta ishga tushadi. Sanalgan summa qayta ochilgan birinchi kun boshi bo‘ladi; tizimdagi oxirgi qoldiq bilan farqi — to‘xtatilgan davrdagi naqd harakat: texnik dalolatnoma (D-) bilan yoziladi, kassirga kamomad yoki ortiqcha bo‘lmaydi. Buxgalter farqni nazorat ro‘yxati bo‘yicha solishtiradi. Qayta ishga tushirish kuni — to‘xtatilgan davrdagi oxirgi naqd yozuvdan keyin (bugun kassa hujjatisiz naqd yozuv bo‘lgan bo‘lsa — ertangi kun); sanashdan keyin qayta ishga tushguncha naqd yozuv bo‘lsa — qayta sanang.</div>
      <div class="small" style="margin-top:8px;background:#eef3f1;border-radius:10px;padding:8px 10px">Oxirgi kassa kuni: <b>${esc(dmy(ld.day))}</b> · tizimdagi kun oxiri <b>${esc(som(X))}</b></div>
      <div class="grid2">${lbl('Sanalgan summa (so‘m)', `<input id="kr-amt" type="text" inputmode="numeric" placeholder="0" value="${rs ? esc(String(num(rs.amount)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ')) : ''}" style="${FLD}">`)}${lbl('Qayta ishga tushirish kuni', `<input id="kr-day" type="date" min="${esc(minDay)}" value="${esc(rs ? rs.day : minDay)}" style="${FLD}">`)}</div>
      <div class="small" id="kr-diff" style="margin-top:6px"></div>
      ${commissionFields().replace('Komissiya (kassir o‘rniga yopilganda kamida 2 kishi)', 'Komissiya a’zolari')}
      ${lbl('Izoh', `<input id="kr-note" type="text" maxlength="300" placeholder="masalan: sanash dalolatnomasi № 2" style="${FLD}">`)}</div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kr-save">Saqlash</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal; fmtInput($('#kr-amt')); stepBind($('#kr-amt'), { step: () => stepOf(s) });
  const diffTxt = () => { const ar = amtRead($('#kr-amt').value), a = ar.v; const el = $('#kr-diff'); if (!el) return;
    if (ar.err) { el.innerHTML = `<b style="color:#B42318">${esc(ar.err)}</b>`; return; }
    if (a == null) { el.innerHTML = ''; return; }
    const d = num(a) - X;
    el.innerHTML = d === 0 ? '<span class="muted">Farq yo‘q — dalolatnoma yozilmaydi.</span>'
      : `<b style="color:${d < 0 ? '#B42318' : '#B54708'}">Farq: ${esc(sgnSom(d))}</b> <span class="muted">— texnik dalolatnoma (${d > 0 ? 'Dt 5010 Kt 0000' : 'Dt 0000 Kt 5010'}): to‘xtatilgan davrdagi naqd ${d > 0 ? 'kirim' : 'chiqim'} ko‘p bo‘lgan</span>`; };
  $('#kr-amt').addEventListener('input', diffTxt); diffTxt();
  $('#kr-save').onclick = async () => {
    const ar = amtRead($('#kr-amt').value), a = ar.v, day = $('#kr-day').value;
    if (ar.err) { C.toast(ar.err, true); return; }
    if (a == null) { C.toast('Komissiya sanagan summani kiriting (pul bo‘lmasa — 0)', true); return; }
    { const e = stepErr(a, stepOf(s)); if (e) { C.toast(e, true); return; } }   // reliz 71
    if (!day) { C.toast('Qayta ishga tushirish kunini tanlang', true); return; }
    const d = num(a) - X;
    if (!confirm(`Qayta ishga tushirish qoldig‘i saqlansinmi?\n\nKun: ${dmy(day)} · sanalgan ${som(num(a))} · tizimda ${som(X)}\n${d === 0 ? 'Farq yo‘q.' : 'Farq ' + sgnSom(d) + ' — texnik dalolatnoma yoziladi.'}\n\nKeyin «⚙ Sozlamalar»da ishga tushadigan kunni ${dmy(day)} ga qo‘ying.`)) return;
    $('#kr-save').disabled = true;
    await act('kassa_opening_set', { p: { desk: ST.desk, amount: num(a), startDay: day, note: $('#kr-note').value.trim(), commission: commissionRead() } },
      `Qayta ishga tushirish qoldig‘i saqlandi — endi «⚙ Sozlamalar»da ishga tushadigan kunni ${dmy(day)} ga qo‘ying`);
    const b = $('#kr-save'); if (b) b.disabled = false;
  };
}
// Imzo egalari (chop etiladigan hujjatlardagi «Rahbar» / «Bosh buxgalter» F.I.Sh.): 1-ro'yxat — rahbariyat, 2-ro'yxat — buxgalteriya / moliya.
function sigRows() {
  const a = (ST.refs && ST.refs.signatories) || [];
  if (!a.length) return '<div class="small muted" style="margin-top:6px">Hali kiritilmagan — hujjatlarda F.I.Sh. qo‘lda yoziladi.</div>';
  return a.map(x => `<div class="small" style="display:flex;gap:8px;align-items:center;justify-content:space-between;margin-top:6px;padding:8px 10px;border:1px solid var(--border);border-radius:10px">
    <span><b>${esc(x.fullName || '')}</b>${x.title ? ' — ' + esc(x.title) : ''} <span class="muted">· ${Number(x.list) === 1 ? '1-ro‘yxat' : '2-ro‘yxat'}${x.uid ? ' · hisobi bog‘langan' : ''}</span></span>
    <button type="button" class="btn ghost2" data-sdel="${esc(x.id)}" style="flex:none">O‘chirish</button></div>`).join('');
}
function openSettings() {
  const o = ST.refs.org || {}, ex = o.extra || {};
  const depDays = Array.isArray(ex.depositDays) ? ex.depositDays.map(Number) : [5];   // kalit yo'q — juma (server bilan bir xil)
  const depOk = Number((ST.ov && ST.ov.state && ST.ov.state.version) || 0) >= 16;      // inkassatsiya jadvali — server 16-reliz va undan keyin
  const advOk = Number((ST.ov && ST.ov.state && ST.ov.state.version) || 0) >= 25;      // F2.6b: avans hisoboti muddati va bloklash
  const guardOk = Number((ST.ov && ST.ov.state && ST.ov.state.version) || 0) >= 26;    // F2.9: to'g'ridan-to'g'ri yozuv detektori va qulfi
  const zcOk = Number((ST.ov && ST.ov.state && ST.ov.state.version) || 0) >= 63, zc = (ST.ov && ST.ov.state && ST.ov.state.zCheck) || {}, zOn = zc.on !== false;   // reliz 63: Z-hisobot tekshiruvi
  const csOk = Number((ST.ov && ST.ov.state && ST.ov.state.version) || 0) >= 71, csNow = stepOf(ST.ov && ST.ov.state);      // reliz 71: naqd pul qadami
  const v = k => esc(o[k] == null ? '' : String(o[k]));
  const nv = k => esc(num(o[k]) ? String(num(o[k])).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') : '');
  // Chop etish tili tanlanmaydi (egasi, 2026-12-18: «barchasi lotin harflarida chop etilishi kerak») — faqat ma'lumot qatori; saqlashda
  //   'uz-latn' yuboriladi (server ham har qanday qiymatni 'uz-latn' qilib saqlaydi).
  $('#modal').innerHTML = `<div class="modal-h"><h3>Kassa sozlamalari</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      ${lbl('Tashkilot nomi (hujjatlarda)', `<input id="kx-name" type="text" maxlength="300" value="${v('nameUz')}" style="${FLD}">`, ';margin-top:0')}
      ${lbl('Tashkilot nomi ruscha hujjatlarda <span class="muted" style="font-weight:500">— ixtiyoriy</span>', `<input id="kx-name-ru" type="text" maxlength="300" value="${v('nameRu')}" style="${FLD}">`)}
      <div class="grid2">${lbl('STIR', `<input id="kx-stir" type="text" inputmode="numeric" maxlength="14" value="${v('stir')}" style="${FLD}">`)}${lbl('Joy (shahar / tuman)', `<input id="kx-place" type="text" maxlength="200" value="${v('place')}" style="${FLD}">`)}</div>
      <div class="small" style="margin-top:12px"><b>Chop etish tili:</b> O‘zbek (lotin) — barcha hujjatlar</div>
      <div class="grid2">${lbl('T1 — shundan katta chiqimga Direktor tasdig‘i (0 — har doim)', `<input id="kx-t1" type="text" inputmode="numeric" value="${nv('t1')}" placeholder="0" style="${FLD}">`)}${lbl('L1 — asos hujjatisiz naqd xarid chegarasi (0 — mumkin emas)', `<input id="kx-l1" type="text" inputmode="numeric" value="${nv('l1')}" placeholder="0" style="${FLD}">`)}</div>
      <div class="grid2">${lbl('Kassa limiti (0 — belgilanmagan)', `<input id="kx-limit" type="text" inputmode="numeric" value="${nv('cashLimit')}" placeholder="0" style="${FLD}">`)}${lbl('Kassa ishga tushadigan kun', `<input id="kx-live" type="date" value="${v('kassaGoLive')}" style="${FLD}">`)}</div>
      ${depOk ? `<div class="small" style="font-weight:700;margin-top:12px">Bankka topshirish (inkassatsiya) kunlari</div>
      <div id="kx-dep" style="display:flex;gap:10px;flex-wrap:wrap;margin-top:6px">${WEEKDAYS.map(([d, t]) => `<label class="small" style="display:flex;gap:4px;align-items:center"><input type="checkbox" data-dep="${d}" style="${CHK}"${depDays.includes(d) ? ' checked' : ''}> ${t}</label>`).join('')}</div>
      ${lbl('Topshirilgandan keyin kassada qoldiriladigan summa (maydalik)', `<input id="kx-keep" type="text" inputmode="numeric" value="${esc(num(ex.depositKeep) ? String(num(ex.depositKeep)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') : '')}" placeholder="0" style="${FLD}">`)}
      <div class="small muted" style="margin-top:4px" id="kx-limhint">${esc(limitHintTxt(((ST.ov && ST.ov.state && ST.ov.state.deposit) || {}).limitHint))}</div>` : ''}
      ${lbl('Yuridik shaxsga (yetkazib beruvchi / tashkilot) kassadan naqd to‘lov — Direktor tasdig‘isiz chegara (0 — har doim Direktor)', `<input id="kx-orgmax" type="text" inputmode="numeric" value="${esc(num((o.extra || {}).orgCashMax) ? String(num(o.extra.orgCashMax)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') : '')}" placeholder="0" style="${FLD}">`)}
      <div class="small muted" style="margin-top:4px">Yuridik shaxslar bilan hisob-kitob asosan bank orqali (yoki hisobdor shaxs — avans hisoboti bilan); chegarani buxgalter hisob siyosatida tasdiqlaydi.</div>
      ${advOk ? `<div class="grid2">${lbl('Avans hisoboti muddati (maktab ish kunlari, 1–30)', `<input id="kx-advdays" type="number" inputmode="numeric" min="1" max="30" step="1" value="${esc(String(num(ex.advDays) || 3))}" style="${FLD}">`)}${lbl('Muddati o‘tganda', `<label class="small" style="display:flex;gap:6px;align-items:center;margin-top:10px"><input type="checkbox" id="kx-advblock" style="${CHK}"${ex.advBlock === true ? ' checked' : ''}> yangi avans berilmasin (bloklash)</label>`)}</div>
      <div class="small muted" style="margin-top:4px">Hisobdor avans olgan kundan keyin shu muddatda avans hisobotini topshiradi (FD-14: 3 ish kuni; dam olish va «Bayram / ta’til kunlari» sanalmaydi). Bloklash yoqilsa — muddati o‘tgan avansi bor xodimga yangi «Hisobdorga avans» so‘rovi ham, pul berish ham rad etiladi; o‘chiq bo‘lsa — faqat ogohlantirish (nazorat ro‘yxati, RP-07).</div>` : ''}
      ${csOk ? lbl('Naqd pulning eng kichik birligi', `<select id="kx-step" style="${FLD}">${[[500, '500 so‘m'], [1000, '1 000 so‘m'], [100, '100 so‘m'], [0, 'tekshirilmasin']].map(([n, t]) => `<option value="${n}"${n === csNow ? ' selected' : ''}>${t}</option>`).join('')}</select>`)
        + '<div class="small muted" style="margin-top:4px">Kassaga olingan, berilgan va sanalgan pul shunga karrali kiritiladi; undan kichik sanash farqi kamomad deb ko‘rsatilmaydi (hujjati baribir yoziladi). Karta, bank va onlayn to‘lovlarga tegishli emas. Yangi hisob-fakturalar summasi ham shunga karrali qilib yaxlitlanadi (mavjudlari o‘zgarmaydi).</div>' : ''}
      ${zcOk ? `<div class="small" style="font-weight:700;margin-top:16px">Onlayn kassa Z-hisoboti</div>
      <label class="small" style="display:flex;gap:6px;align-items:center;margin-top:6px"><input type="checkbox" id="kx-zcheck" style="${CHK}"${zOn ? ' checked' : ''}> Z-hisobot tekshirilsin</label>
      <div class="small muted" style="margin-top:4px" id="kx-zhint">${zOn ? 'Kunni yopishda Z-hisobot so‘raladi va tizim bilan solishtiriladi.' : `Tekshiruv ${esc(zOffText(zc))}.`} O‘chirilsa — kunni yopish, tekshirish va nazorat ro‘yxatida Z-hisobot so‘ralmaydi; hisobotlarda «tekshirilmagan» deb chiqadi. Fiskal chek raqami baribir kiritiladi.</div>` : ''}
      ${guardOk ? `<div class="small" style="font-weight:700;margin-top:16px">To‘g‘ridan-to‘g‘ri yozuvlar — to‘lov, faktura to‘lovi, avans, xarajat</div>
      <div class="small muted" style="margin-top:4px" id="kx-guard">Detektor holati yuklanmoqda…</div>
      <label class="small" style="display:flex;gap:6px;align-items:center;margin-top:6px"><input type="checkbox" id="kx-dguard" style="${CHK}"${ex.directGuard ? ' checked' : ' disabled'}> Yopish (qulf): bu jadvallarga faqat tizim funksiyalari yozadi</label>` : ''}
      <div class="small muted" style="margin-top:8px">«Ishga tushadigan kun»dan boshlab har naqd o‘quv to‘lovi kassa kirim orderi bilan yoziladi: fiskal chek raqami majburiy bo‘ladi, naqd pulni faqat kassir qabul qiladi, kecha yopilmagan bo‘lsa to‘lov qabul qilinmaydi. Bo‘sh qoldirilsa — hozirgidek. Kassa ishlagandan keyin sanani bo‘shatish yoki surish — kassani <b>to‘xtatish</b> (ishga-tushirish §9: ochiq kun, qurilma navbatida qolgan yozuvlar bilan yopilgan oxirgi kun va pul berilmagan so‘rovlar bo‘lmasligi kerak); qayta ishga tushirish — komissiya sanashi bilan («Qayta ishga tushirish»).</div>
      <div class="small" style="font-weight:700;margin-top:16px">Imzo egalari (chop etiladigan hujjatlarda)</div>
      <div class="small muted" style="margin-top:4px">1-ro‘yxat — rahbar; 2-ro‘yxat — bosh buxgalter / moliya. Ro‘yxatda bitta shaxs bo‘lsa — hujjatga o‘zi yoziladi; bir nechta bo‘lsa — hujjatni tizimda tasdiqlagan shaxs, agar uning hisobi shu ro‘yxatdagi biriga bog‘langan bo‘lsa (shu yerdagi to‘liq F.I.Sh. bilan); aks holda F.I.Sh. qo‘lda yoziladi. Qo‘shish va o‘chirish darhol saqlanadi.</div>
      <div id="kx-sigs">${sigRows()}</div>
      <div class="grid2">${lbl('Ro‘yxat', `<select id="kx-slist" style="${FLD}"><option value="1">1-ro‘yxat — rahbar</option><option value="2">2-ro‘yxat — bosh buxgalter / moliya</option></select>`)}${lbl('Lavozimi', `<input id="kx-stitle" type="text" maxlength="200" placeholder="masalan: Direktor" style="${FLD}">`)}</div>
      <div class="grid2">${lbl('F.I.Sh. (to‘liq)', `<input id="kx-sname" type="text" maxlength="200" style="${FLD}">`)}${lbl('Tizimdagi hisobi <span class="muted" style="font-weight:500">— ixtiyoriy</span>', `<select id="kx-suid" style="${FLD}"><option value="">—</option>${((ST.refs && ST.refs.signers) || []).map(u => `<option value="${esc(u.uid)}">${esc(u.name)}</option>`).join('')}</select>`)}</div>
      <div style="margin-top:8px"><button type="button" class="btn ghost2" id="kx-sadd">+ Imzo egasini qo‘shish</button></div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Bekor</button><button type="button" class="btn gold" id="kx-save">Saqlash</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  ['#kx-t1', '#kx-l1', '#kx-limit', '#kx-orgmax'].concat(depOk ? ['#kx-keep'] : []).forEach(s => fmtInput($(s)));
  // F2.9: detektor hisoboti (Direktor) — yopish faqat «7 kun 0 yozuv» bo'lganda (server ham tekshiradi); hisobot olinmasa — belgi ochiq
  if (guardOk) call('fin_guard_report', { p_days: 30 }).then(r => {
    const box = $('#kx-guard'), cb = $('#kx-dguard'); if (!box || !box.isConnected) return;
    box.innerHTML = guardHtml(r); if (cb && !ex.directGuard) cb.disabled = !(r && r.canEnforce);
  }).catch(e => { const box = $('#kx-guard'), cb = $('#kx-dguard'); if (box && box.isConnected) box.textContent = 'Detektor holati olinmadi: ' + errText(e); if (cb && !ex.directGuard) cb.disabled = false; });
  // kassa limiti tavsiyasi — asosiy kassa bo'yicha (sahifada sinov kassasi tanlangan bo'lsa — asosiy kassa holatidan)
  const hintBox = $('#kx-limhint');
  if (hintBox && ST.desk && ST.desk !== 'main') {
    hintBox.textContent = 'Kassa limiti tavsiyasi asosiy kassa bo‘yicha hisoblanmoqda…';
    call('kassa_state', { p_desk: 'main' }).then(sm => { if (hintBox.isConnected) hintBox.textContent = limitHintTxt(sm && sm.deposit && sm.deposit.limitHint); })
      .catch(() => { if (hintBox.isConnected) hintBox.textContent = limitHintTxt(null); });
  }
  const sigSave = (x, active) => call('fin_signatory_save', { p_id: x.id || null, p_list: Number(x.list), p_uid: x.uid || null, p_title: x.title || '', p_full_name: x.fullName, p_active: active });
  const drawSigs = () => {
    const box = $('#kx-sigs'); if (!box) return;
    box.innerHTML = sigRows();
    box.querySelectorAll('[data-sdel]').forEach(b => b.onclick = async () => {
      const x = ((ST.refs && ST.refs.signatories) || []).find(y => y.id === b.dataset.sdel);
      if (!x || !confirm(`${x.fullName} imzo egalari ro‘yxatidan olib tashlansinmi?`)) return;
      b.disabled = true;
      try { await sigSave(x, false); await loadRefs(true); drawSigs(); C.toast('Ro‘yxatdan olib tashlandi ✓'); }
      catch (e) { b.disabled = false; C.toast(errText(e), true); }
    });
  };
  drawSigs();
  $('#kx-sadd').onclick = async () => {
    const x = { list: $('#kx-slist').value, title: $('#kx-stitle').value.trim(), fullName: $('#kx-sname').value.trim(), uid: $('#kx-suid').value || null };
    if (x.fullName.length < 5) { C.toast('F.I.Sh. ni to‘liq yozing', true); $('#kx-sname').focus(); return; }
    if (((ST.refs && ST.refs.signatories) || []).some(y => Number(y.list) === Number(x.list) && String(y.fullName || '').toLowerCase() === x.fullName.toLowerCase())) { C.toast('Bu shaxs shu ro‘yxatda bor', true); return; }
    $('#kx-sadd').disabled = true;
    try { await sigSave(x, true); await loadRefs(true); drawSigs(); $('#kx-stitle').value = ''; $('#kx-sname').value = ''; $('#kx-suid').value = ''; C.toast('Imzo egasi qo‘shildi ✓'); }
    catch (e) { C.toast(errText(e), true); }
    $('#kx-sadd').disabled = false;
  };
  $('#kx-save').onclick = async () => {
    const nums = {};   // ui-6: chegaralar — amtRead qoidasi bilan (ajratkich jim tashlanmaydi)
    for (const [k, sel] of [['t1', '#kx-t1'], ['l1', '#kx-l1'], ['cashLimit', '#kx-limit'], ['orgCashMax', '#kx-orgmax']].concat(depOk ? [['depositKeep', '#kx-keep']] : [])) {
      const r = amtRead($(sel).value); if (r.err) { C.toast(r.err, true); $(sel).focus(); return; } nums[k] = num(r.v); }
    let advDays = null;
    if (advOk) { advDays = Number($('#kx-advdays').value); if (!Number.isInteger(advDays) || advDays < 1 || advDays > 30) { C.toast('Avans hisoboti muddati — 1 dan 30 gacha butun son (ish kunlari)', true); $('#kx-advdays').focus(); return; } }
    const live = $('#kx-live').value || null;
    const dg = guardOk && $('#kx-dguard') ? !!$('#kx-dguard').checked : !!ex.directGuard;
    if (dg !== !!ex.directGuard && !confirm(dg
      ? 'To‘g‘ridan-to‘g‘ri yozuv yopilsinmi?\n\nShundan keyin to‘lov yozuvi, faktura to‘lovi, avans va hujjatsiz xarajatni faqat tizim funksiyalari yozadi (eski sahifa va qo‘lda yozuv rad etiladi). Kerak bo‘lsa shu yerdan qayta ochiladi.'
      : 'Qulf ochilsinmi (orqaga qaytarish)?\n\nTo‘g‘ridan-to‘g‘ri yozuvlar yana qabul qilinadi va detektor jurnaliga yoziladi.')) return;
    const zNew = zcOk && $('#kx-zcheck') ? !!$('#kx-zcheck').checked : zOn;
    if (zNew !== zOn && !confirm(zNew
      ? 'Z-hisobot tekshiruvi yoqilsinmi?\n\nBugungi kundan (bugungi kun yopilgan bo‘lsa — ertadan) Z-hisobot yana so‘raladi va solishtiriladi. O‘chirilgan paytdagi kunlar «tekshirilmagan» bo‘lib qoladi, ularga orqaga qarab talab qo‘yilmaydi. Tekshiruv bugun o‘chirilgan bo‘lsa — o‘chirish butunlay bekor bo‘ladi.'
      : 'Z-hisobot tekshiruvi vaqtincha o‘chirilsinmi?\n\nHali tekshirilmagan kunlardan boshlab Z-hisobot so‘ralmaydi va solishtirilmaydi, hisobotlarda «tekshirilmagan» deb chiqadi. Avval kiritilgan Z-hisobotlar va tekshirilgan kunlar o‘zgarmaydi. Istalgan payt shu yerdan qayta yoqiladi.')) return;
    // ui-5: kelgan sanani bo'shatish / surish — kassani to'xtatish (alohida, oqibatlari yozilgan tasdiq); to'xtatilgan kassada — qayta
    //   ishga tushirish kuni. Holat — asosiy kassaniki (sahifada sinov kassasi tanlangan bo'lishi mumkin); server baribir tekshiradi.
    if (live !== (o.kassaGoLive || null)) {
      let sm = null; try { sm = await call('kassa_state', { p_desk: 'main' }); } catch (_) { sm = null; }
      const g = goLiveConfirm(o.kassaGoLive || null, live, sm ? sm.today : (ST.ov.state && ST.ov.state.today), sm ? sm.desk : null,
        sm && !sm.openDay ? sm.lastDay : null);
      if (g.kind === 'block') { C.toast(g.text, true); return; }
      if (g.text && !confirm(g.text)) return;
    }
    $('#kx-save').disabled = true;
    try { await call('fin_org_set', { p: { nameUz: $('#kx-name').value.trim(), nameRu: $('#kx-name-ru').value.trim(), stir: digits($('#kx-stir').value), place: $('#kx-place').value.trim(), printLang: 'uz-latn',
        t1: nums.t1, l1: nums.l1, cashLimit: nums.cashLimit, orgCashMax: nums.orgCashMax, kassaGoLive: live,
        // Sh-8 B15: inkassatsiya jadvali (server 16-reliz va undan keyin; eski serverga yuborilmaydi — «noma'lum maydon»)
        ...(depOk
          ? { depositDays: [...$('#modal').querySelectorAll('[data-dep]')].filter(x => x.checked).map(x => Number(x.dataset.dep)), depositKeep: nums.depositKeep } : {}),
        // F2.6b: avans hisoboti muddati va bloklash (server 25-reliz va undan keyin)
        ...(advOk ? { advDays, advBlock: !!$('#kx-advblock').checked } : {}),
        // F2.9: qulf — faqat o'zgarganda (yoqish «7 kun 0 yozuv» sharti bilan — server tekshiradi; 26-relizdan oldingi serverga yuborilmaydi)
        ...(guardOk && dg !== !!ex.directGuard ? { directGuard: dg } : {}),
        ...(csOk && $('#kx-step') && Number($('#kx-step').value) !== csNow ? { cashStep: Number($('#kx-step').value) } : {}),   // reliz 71: faqat o'zgarganda
        ...(zNew !== zOn ? { zCheck: zNew } : {}) } });   // reliz 63: faqat o'zgarganda
      await loadRefs(true); C.closeModal(); C.toast('Sozlamalar saqlandi ✓'); await reload(); if (C.onChange) C.onChange(); }
    catch (e) { $('#kx-save').disabled = false; C.toast(errText(e), true); }
  };
}

// ---------------------------------------------------------------- davr surati va qulfi (F1.16)
// Surat — davr oxiridagi holat (qarzdorlik, avanslar, kassa qoldig'i, to'lanmagan ish haqi …): o'zgarmaydi, xeshi bilan saqlanadi.
//   Qulf — shu sanagacha pul yozuvlari kiritilmaydi va o'zgartirilmaydi. Olish va qulfni surish — faqat Direktor; ko'rish — 2-ro'yxat ham.
// Surat turi: 31.12 — moliyaviy (kalendar) yil yakuni (buxgalteriya hisoboti), 30.06 — o'quv yili yakuni (egasi, 2026-12-20: o'quv yili
//   2-sentyabr – 30-iyun; server 60-reliz va undan keyin), boshqa oy oxiri, qo'lda tanlangan kun (fin-period.sql fin_snapshot_take).
const SNAP_KIND = { year_end: 'Moliyaviy yil yakuni (31.12)', school_year_end: 'O‘quv yili yakuni (30.06)', month_end: 'Oy yakuni', manual: 'Qo‘lda' };
const prevMonthEnd = today => { const d = new Date(String(today).slice(0, 7) + '-01T12:00:00Z'); d.setUTCDate(0); return d.toISOString().slice(0, 10); };
function saveJson(name, obj) {
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([JSON.stringify(obj, null, 1)], { type: 'application/json' }));
  a.download = name; document.body.appendChild(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 500);
}
// F2.12: patta tekshiruv havolasi (QR ichidagi matn) — shu sayt manzili bilan
export function verifyLink(tok, origin) {
  const o = origin || (typeof location !== 'undefined' ? location.origin : '');
  return `${o}/verify.html?k=${encodeURIComponent(String(tok || ''))}`;
}
// Kassa kitobi muqovasi to'liq emasligi sabablari (kassa_book_cover javobi bo'yicha; bosmadagi «QORALAMA» bilan bir qoida)
export function bookCoverWhy(r) {
  r = r || {}; const w = [];
  if (!r.yearEnded) w.push('yil hali tugamagan');
  if ((r.openDays || []).length) w.push('yopilmagan kunlar: ' + r.openDays.map(dmy).join(', '));
  if ((r.gaps || []).length) w.push('varaq raqamlari uzluksiz emas: ' + r.gaps.map(dmy).join(', '));
  if (!num(r.closedDays)) w.push('yopilgan kassa kuni yo‘q');
  return w;
}
// ---------------------------------------------------------------- kassa kitobi: yil muqovasi va guvohnoma (F2.12)
//   Yil oxirida kunlik KO-4 varaqlarining 1-nusxalari muqova bilan tikiladi, ip o'tkaziladi va muhrlanadi; guvohnomada varaqlar soni —
//   rahbar va bosh buxgalter imzosi bilan (server: kassa_book_cover). To'liq bo'lmasa — sabablar ko'rsatiladi, bosmada «QORALAMA».
async function openBookCover() {
  const st = (ST.ov && ST.ov.state) || {}, today = String(st.today || '');
  const y0 = +today.slice(0, 4) || new Date().getFullYear();
  const yStart = +String((st.desk && st.desk.startDay) || '').slice(0, 4) || y0;
  const years = []; for (let y = y0; y >= Math.max(2020, Math.min(yStart, y0)); y--) years.push(y);
  const def = (+today.slice(5, 7) <= 2 && years.includes(y0 - 1)) ? y0 - 1 : y0;   // yanvar–fevral: o'tgan yil kitobi tikiladi
  $('#modal').innerHTML = `<div class="modal-h"><h3>Kassa kitobi: yil muqovasi va guvohnoma</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Yil oxirida kunlik KO-4 varaqlarining 1-nusxalari muqova bilan tikiladi, ip o‘tkaziladi va muhrlanadi; guvohnomada varaqlar soni — rahbar va bosh buxgalter imzosi bilan.</div>
      <div class="grid2" style="margin-top:8px">${lbl('Yil', `<select id="kb-year" style="${FLD}">${years.map(y => `<option value="${y}"${y === def ? ' selected' : ''}>${y}</option>`).join('')}</select>`)}<span></span></div>
      <div id="kb-sum" style="margin-top:10px"><div class="loading">Yuklanmoqda…</div></div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button><button type="button" class="btn gold" id="kb-print" disabled>Muqova va guvohnomani chop etish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  let cur = null;
  const load = async () => {
    const sel = $('#kb-year'), box = $('#kb-sum'); if (!sel || !box) return;
    const y = +sel.value; cur = null; $('#kb-print').disabled = true; box.innerHTML = '<div class="loading">Yuklanmoqda…</div>';
    let r; try { r = await call('kassa_book_cover', { p_desk: ST.desk, p_year: y }); }
    catch (e) { box.innerHTML = `<div class="small" style="color:#B42318">${esc(errText(e))}</div>`; return; }
    if (!$('#kb-sum') || +$('#kb-year').value !== y) return;   // oyna yopilgan yoki boshqa yil tanlangan
    cur = r;
    const why = bookCoverWhy(r), nos = x => x && x.first ? `№ ${x.first} — № ${x.last} (${x.count} ta)` : 'yo‘q';
    box.innerHTML = `<div class="tablewrap"><table id="kb-tbl"><tbody>
        <tr><td data-label="">Kassa</td><td data-label=""><b>${esc(r.deskName || r.desk || '')}</b>${r.isTest ? ' ' + chip('sinov', '#5a6b76', '#eef2f5') : ''}</td></tr>
        <tr><td data-label="">Kunlar</td><td data-label="">${esc(String(num(r.days)))} (yopilgan ${esc(String(num(r.closedDays)))})${r.firstDay ? ` · ${esc(dmy(r.firstDay))} — ${esc(dmy(r.lastDay))}` : ''}</td></tr>
        <tr><td data-label="">Varaqlar</td><td data-label=""><b id="kb-sheets">${num(r.sheets) ? `№ ${esc(String(r.sheetFrom))} — № ${esc(String(r.sheetTo))} (${esc(String(r.sheets))} ta)` : 'yo‘q'}</b></td></tr>
        <tr><td data-label="">Kirim orderlari</td><td data-label="">${esc(nos(r.ko1))}</td></tr>
        <tr><td data-label="">Chiqim orderlari</td><td data-label="">${esc(nos(r.ko2))}</td></tr></tbody></table></div>
      <div class="small" id="kb-state" style="margin-top:8px;font-weight:600;color:${r.complete ? '#1F9982' : '#B54708'}">${r.complete ? 'Kitob to‘liq — tikishga tayyor ✓' : `Kitob hali to‘liq emas: ${esc(why.join('; '))}. Chop etilsa — «QORALAMA» belgisi bilan (tikilmaydi).`}</div>`;
    $('#kb-print').disabled = false;
  };
  $('#kb-year').onchange = load; load();
  $('#kb-print').onclick = async () => {
    if (!cur) return; const b = $('#kb-print'); b.disabled = true;
    try { const [pm, wm] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), loadRefs()]);
      C.printHTML(pm.coverHtml(cur, printCtx({}, cur.isTest, null), wm)); }
    catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
    b.disabled = false;
  };
}
// Davr qulfi qamrovi (fin-period.sql): 19-relizdan — hisob-fakturalar, o'quvchi avansi harakatlari, qaytarishlar va oylik vedomost ham
export function lockScope(ver) {
  return Number(ver || 0) >= 19
    ? 'to‘lov, xarajat, maosh, xodim avansi, qaytarish va o‘quvchi avansi yozuvlari kiritilmaydi va o‘zgartirilmaydi; o‘sha oylar hisob-fakturalari yaratilmaydi, qayta hisoblanmaydi va bekor qilinmaydi, oylik vedomost yuborilmaydi, tasdiqlanmaydi va qayta ochilmaydi (eski qarzga to‘lov qabul qilinadi)'
    : 'to‘lov, xarajat, maosh va avans yozuvlari kiritilmaydi va o‘zgartirilmaydi';
}
// F2.8: oy oxiri ro'yxati (kassa_month_check) — server faktlarni beradi, baho va matn shu yerda
const MC_LBL = { days_open: 'Yopilmagan kassa kunlari', days_pending: 'Hali bog‘lanmagan yozuvlar bilan yopilgan kunlar', unverified: 'Tekshirilmagan (yopilgan) kunlar',
  inv: 'Oylik komissiya inventarizatsiyasi (INV-16)', shortages: 'Qarori kutilayotgan kamomad', fixes: 'Qaror kutayotgan qayta tasnif (QT)', z: 'Onlayn kassa Z-hisoboti',
  advances: 'Muddati o‘tgan avans hisobotlari', advPending: 'Tasdiq kutayotgan avans hisobotlari', limit: 'Kassa limitidan oshgan kunlar', unmatched: 'Biriktirilmagan tushumlar', refunds: 'Berilmagan qaytarishlar',
  payroll: 'Vedomost va to‘lanmagan ish haqi', snapshot: 'Oy oxiri surati', lock: 'Davr qulfi' };
const MC_HINT = { days_open: 'Kunni sanab yoping — ochiq kun bilan davr yopilmaydi', days_pending: 'Qurilma navbati yuborilsin; «Q» blankalari yozuvlari kiritilib, kun izoh bilan tekshirilsin',
  unverified: 'Buxgalter qog‘oz varaq va orderlarni olib, kunni tekshiradi',
  inv: 'Har oyning oxirgi ish kuni kun komissiya ishtirokida sanab yopiladi. O‘tkazilmagan bo‘lsa — Direktor oxirgi kunni qayta ochadi (tekshirilmagan bo‘lsa) va kun komissiya bilan qayta yopiladi',
  shortages: 'Direktor qarori: xodim zimmasiga yoki hisobdan chiqarish', fixes: 'Direktor «QT» ro‘yxatida qaror qiladi', z: 'Z-hisobot kiritiladi yoki farq izoh bilan tekshiriladi',
  advances: 'Hisobdorlar avans hisobotini topshiradi yoki qoldiqni qaytaradi',
  advPending: 'Kiritilgan avans hisoboti boshqa 2-ro‘yxat xodimi yoki Direktor tasdiqlaguncha o‘tkazilmaydi; tasdiqlansa xarajat tasdiq kuni bilan yoziladi — oy yopilishidan oldin tasdiqlang yoki rad eting', limit: 'Ortiqcha naqd bankka topshirilishi kerak edi (inkassatsiya)',
  unmatched: 'Tushum o‘quvchiga biriktiriladi («To‘lovlar»)', refunds: 'Kassir qaytarishni beradi yoki Direktor bekor qiladi',
  payroll: 'Vedomost davr yopilishidan OLDIN tasdiqlanadi (boshlangan, lekin tasdiqlanmagan vedomost bilan davr yopilmaydi) — yopilgan oy vedomosti yuborilmaydi, tasdiqlanmaydi va qayta ochilmaydi (o‘sha oy maoshi berilmay qoladi); to‘lanmagan ish haqi keyingi oyga qoldiq bo‘lib o‘tadi', snapshot: 'Direktor oy oxiri suratini oladi', lock: 'Surat bilan birga davr yopiladi' };
const MC_LVL = { block: 'bad', warn: 'warn', info: 'info', ok: 'ok' };
const RUN_ST = { none: 'tuzilmagan', draft: 'qoralama', submitted: 'tasdiqqa yuborilgan', approved: 'tasdiqlangan', returned: 'qaytarilgan' };
export function monthCheckRows(mc) {
  mc = mc || {};
  const days = a => (a || []).slice(0, 6).map(dmy).join(', ') + ((a || []).length > 6 ? ' …' : '');
  return (mc.items || []).map(it => { const n = num(it.n); let v;
    switch (it.code) {
      case 'days_open': case 'days_pending': case 'unverified': v = n ? `${n} ta: ${days(it.days)}` : 'yo‘q'; break;
      case 'inv': v = !it.lastDay ? 'shu oyda yopilgan kassa kuni yo‘q'
        : it.level === 'ok' ? `o‘tkazilgan — ${dmy(it.lastDay)}${it.kind === 'yearly' ? ' (yillik)' : ''}`
        : mc.ended ? `oxirgi kun (${dmy(it.lastDay)}) oddiy yopilgan${(it.invDays || []).length ? `; inventarizatsiya: ${days(it.invDays)}` : ''}` : 'oyning oxirgi ish kunida o‘tkaziladi'; break;
      case 'shortages': v = [n ? `${n} ta · ${som(it.sum)}` : '', num(it.small) ? `mayda farq: ${num(it.small)} ta · ${som(it.smallSum)}` : ''].filter(Boolean).join('; ') || 'yo‘q'; break;
      case 'unmatched': case 'refunds': case 'advPending': v = n ? `${n} ta · ${som(it.sum)}` : 'yo‘q'; break;
      case 'fixes': v = n ? `${n} ta` : 'yo‘q'; break;
      case 'z': v = [n ? `${n} ta kun: ${days(it.days)}` : num(it.off) ? '' : 'mos', num(it.off) ? `tekshiruv o‘chirilgan: ${num(it.off)} ta kun` : ''].filter(Boolean).join('; '); break;
      case 'advances': v = n ? `${n} kishi · ${som(it.sum)} (${dmy(it.asOf)} holatiga)` : 'yo‘q'; break;
      case 'limit': v = !num(it.cashLimit) ? 'limit belgilanmagan' : n ? `${n} ta kun: ${days(it.days)}` : 'oshmagan'; break;
      case 'payroll': v = `vedomost — ${RUN_ST[it.run] || it.run || '—'}${n ? `; to‘lanmagan: ${n} kishi · ${som(it.sum)}` : '; to‘lanmagan qoldiq yo‘q'}`; break;
      case 'snapshot': v = it.snapshot ? `olingan (${num(it.snapshot.version)}-surat${it.snapshot.late ? ', kechikib' : ''})` : 'olinmagan'; break;
      case 'lock': v = n ? `${dmy(it.lockedThrough)} gacha yopilgan` : it.lockedThrough ? `${dmy(it.lockedThrough)} gacha yopilgan — bu oy hali ochiq` : 'davr yopilmagan'; break;
      default: v = n ? String(n) : '—';
    }
    return { code: it.code, label: MC_LBL[it.code] || it.code, level: MC_LVL[it.level] || 'info', value: v, hint: MC_HINT[it.code] || '' };
  });
}
export function monthCheckSummary(mc) {
  mc = mc || {}; const w = num(mc.warnings), who = mc.canLock ? 'davrni yopish mumkin' : 'davrni Direktor yopadi';
  if (mc.isTest) return 'Sinov kassasi — davr qulfi unga qaramaydi; ro‘yxat faqat mashq uchun.';
  if (mc.locked) return `Davr ${dmy(mc.lockedThrough)} gacha yopilgan ✓`;
  if (!mc.ended) return 'Oy hali tugamagan — ro‘yxat oldindan ko‘rish uchun.';
  if (num(mc.blockers) || !mc.ready) return `Davrni yopib bo‘lmaydi${num(mc.blockers) ? `: ${num(mc.blockers)} ta to‘siq` : ''}${mc.readyWhy ? ' — ' + mc.readyWhy : ''}`;
  return w ? `${w} ta ogohlantirish — tuzating yoki izoh bilan qabul qiling; ${who}.` : `Hammasi joyida — ${who}.`;
}
// Davrni yopishda server biriktirilmagan to'lovlar soni va jamini aytib to'xtatsa (fin:unmatched, fin-period.sql) — Direktor o'sha xabarni
//   ko'rib tasdiqlaydi, so'rov aynan shu son va jam bilan qayta yuboriladi (o'zgargan bo'lsa server yana so'raydi). Boshqa xato — null.
export function lockAck(e) {
  if (String((e && e.hint) || '') !== 'fin:unmatched') return null;
  let d = e.details; if (typeof d === 'string') { try { d = JSON.parse(d); } catch (_) { d = null; } }
  return d && num(d.unmatched) > 0 && d.unmatchedSum != null ? { unmatched: num(d.unmatched), unmatchedSum: String(d.unmatchedSum) } : null;
}
export function lockAckText(e) {
  return `${errText(e).split(' Baribir yopish uchun')[0]}\n\nShunga qaramay davr yopilsinmi?`;
}
async function takeSnapshot(p) {
  try { return await call('fin_snapshot_take', { p }); }
  catch (e) { const ack = lockAck(e); if (!ack) throw e; if (!confirm(lockAckText(e))) return null; return await call('fin_snapshot_take', { p: { ...p, ack } }); }
}
async function setPeriodLock(through, note) {
  try { return await call('fin_period_lock', { p_through: through, p_note: note }); }
  catch (e) { const ack = lockAck(e); if (!ack) throw e; if (!confirm(lockAckText(e))) return null;
    return await call('fin_period_lock', { p_through: through, p_note: `biriktirilmagan: ${ack.unmatched} ta${note ? '; ' + note : ''}` }); }
}
// Surat belgilari: kun tugamasdan yoki (yil yakuni) davr yopilmasdan olingan surat boshlang'ich qoldiq uchun yaramasligi mumkin
export function snapMarks(x) {
  x = x || {}; const out = [];
  if (x.early) out.push('kun tugamasdan olingan — qayta oling');
  if (x.kind === 'year_end' && !x.early && x.locked === false) out.push('davr yopilmasdan olingan');
  if (x.late) out.push('kechikib olingan');
  return out;
}
async function openPeriodForm(notes) {
  const m = me();
  $('#modal').innerHTML = `<div class="modal-h"><h3>Davr surati va qulfi</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal;
  let L;
  try { L = await call('fin_snapshots_list'); } catch (e) { C.toast(errText(e), true); C.closeModal(); return; }
  const items = L.items || [], today = L.today || (ST.ov && ST.ov.state && ST.ov.state.today) || '';
  const def = prevMonthEnd(today);
  // F2.8: oy oxiri ro'yxati (server 18-reliz va undan keyin) — oxirgi 7 oy, standart — o'tgan oy
  const sv = Number((ST.ov && ST.ov.state && ST.ov.state.version) || 0), mcOk = sv >= 18, mOpts = [];
  for (let y = +String(today).slice(0, 4), mo = +String(today).slice(5, 7), i = 0; i < 7 && y > 2000; i++) { mOpts.push(`${y}-${String(mo).padStart(2, '0')}`); if (--mo < 1) { mo = 12; y--; } }
  const mcHtml = mcOk && mOpts.length > 1 ? `<div style="margin-top:12px"><b>Oy oxiri ro‘yxati</b>
      <div class="small muted" style="margin-top:2px">Davrni yopishdan oldin: kunlar yopilgan va tekshirilgan, oylik komissiya inventarizatsiyasi (INV-16), kamomad qarorlari, Z-hisobot, avanslar, biriktirilmagan tushumlar, vedomost.</div>
      <div class="grid2">${lbl('Oy', `<select id="kpd-month" style="${FLD}">${mOpts.map((v, i) => `<option value="${esc(v)}"${i === 1 ? ' selected' : ''}>${esc(MONTHS_UZ[+v.slice(5, 7) - 1] + ' ' + v.slice(0, 4))}</option>`).join('')}</select>`)}<span></span></div>
      <div id="kpd-mc" style="margin-top:8px"></div></div>` : '';
  const tot = t => { t = t || {}; return `qarzdorlik ${som(t.receivable)} · avans va oldindan to‘lov ${som(num(t.credit) + num(t.prepaid))} · kassa ${som(t.cash)}${num(t.salaryPayable) ? ' · to‘lanmagan ish haqi ' + som(t.salaryPayable) : ''}${num(t.unmatched) ? ' · biriktirilmagan ' + som(t.unmatched) : ''}`; };
  const rows = items.map(x => `<div data-snap="${esc(x.id)}" style="border:1px solid var(--border-2);border-radius:10px;padding:10px 12px;margin-top:8px">
      <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><div><b>${esc(dmy(x.asOf))}</b> <span class="small muted">${esc(SNAP_KIND[x.kind] || x.kind)}${num(x.version) > 1 ? ' · ' + esc(String(x.version)) + '-surat' : ''}</span>${snapMarks(x).map(t => ' ' + chip(t, '#B54708', '#FEF3E2')).join('')}</div>
        <span style="display:flex;gap:6px"><button class="btn sm" data-snap-chk="${esc(x.id)}">Tekshirish</button><button class="btn sm" data-snap-dl="${esc(x.id)}" title="To‘liq suratni fayl sifatida saqlash">⬇ JSON</button></span></div>
      <div class="small muted" style="margin-top:4px">olindi: ${esc(dmy(tkDate(x.takenAt)))} ${esc(hm(x.takenAt))}${x.byName ? ' · ' + esc(x.byName) : ''}${x.note ? ' · ' + esc(x.note) : ''}</div>
      <div class="small" style="margin-top:4px">${esc(tot(x.totals))}</div>
      <div class="small muted" style="margin-top:2px;overflow-wrap:anywhere" title="${esc(x.hash)}">xesh: ${esc(String(x.hash).slice(0, 16))}…</div></div>`).join('');
  $('#modal').innerHTML = `<div class="modal-h"><h3>Davr surati va qulfi</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" id="kpd-lock" style="background:#eef3f1;border-radius:10px;padding:10px 12px;font-weight:600">${L.lockedThrough ? `Davr <b>${esc(dmy(L.lockedThrough))}</b> gacha yopilgan — shu sanagacha ${esc(lockScope(sv))}.` : 'Davr yopilmagan: orqaga sanali yozuvlar cheklanmagan (to‘lovda — 31 kungacha).'}</div>
      ${(notes || []).length ? `<div class="small" id="kpd-warn" style="background:#FEF3E2;color:#B54708;border-radius:10px;padding:10px 12px;margin-top:8px;font-weight:600">Surat olindi. Diqqat:${notes.map(w => `<div style="margin-top:4px">• ${esc(w.message)}</div>`).join('')}</div>` : ''}
      ${mcHtml}
      ${m.director ? `<div style="margin-top:12px"><b>Yangi surat</b>
        <div class="small muted" style="margin-top:2px">Davr oxiridagi holat saqlanadi: o‘quvchilar bo‘yicha qarzdorlik va avanslar, biriktirilmagan tushumlar, kassa qoldig‘i, to‘lanmagan ish haqi. Surat keyin o‘zgarmaydi. O‘quv yili yakuni — 30-iyun holati (o‘quv yili 2-sentyabr – 30-iyun). Moliyaviy yil yakuni — 31-dekabr holati (buxgalteriya hisoboti uchun), yanvar yozuvlari boshlanguncha olinadi.</div>
        <div class="grid2">${lbl('Qaysi kun oxiri holati', `<input id="kpd-day" type="date" value="${esc(def)}" max="${esc(today)}" style="${FLD}">`)}${lbl('Izoh', `<input id="kpd-note" type="text" maxlength="300" placeholder="masalan: 2026–2027 o‘quv yili yakuni" style="${FLD}">`)}</div>
        <label class="small" style="display:flex;gap:8px;align-items:flex-start;margin-top:8px;font-weight:700"><input type="checkbox" id="kpd-lockit" checked style="${CHK}"> Shu sanagacha davrni yopish (orqaga sanali yozuvlar taqiqlanadi)</label>
        <div style="margin-top:10px"><button type="button" class="btn gold" id="kpd-take">Surat olish</button></div>
        <details style="margin-top:12px"><summary class="small" style="cursor:pointer;font-weight:700">Davr qulfini o‘zgartirish</summary>
          <div class="small muted" style="margin-top:4px">Oldinga surish — erkin. Orqaga surish yoki olib tashlash (yopilgan davrni qayta ochish) — faqat sabab bilan; o‘zgarishlar tarixiga yoziladi.</div>
          <div class="grid2">${lbl('Shu sanagacha yopiq (bo‘sh — qulf yo‘q)', `<input id="kpd-through" type="date" value="${esc(L.lockedThrough || '')}" max="${esc(today)}" style="${FLD}">`)}${lbl('Sabab', `<input id="kpd-reason" type="text" maxlength="300" style="${FLD}">`)}</div>
          <div style="margin-top:8px"><button type="button" class="btn ghost2" id="kpd-setlock">Qulfni saqlash</button></div></details></div>` : ''}
      <div style="margin-top:14px"><b>Olingan suratlar</b></div>
      ${items.length ? rows : '<div class="small muted" style="margin-top:6px">Hali surat olinmagan.</div>'}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const mcSel = $('#kpd-month');
  const loadMc = async () => { const box = $('#kpd-mc'); if (!box) return;
    box.innerHTML = '<div class="loading">Yuklanmoqda…</div>';
    let mc; try { mc = await call('kassa_month_check', { p_desk: ST.desk, p_month: mcSel.value }); }
    catch (e) { box.innerHTML = `<div class="small" style="color:#B42318">${esc(errText(e))}</div>`; return; }
    if (!$('#kpd-mc') || mcSel.value !== mc.month) return;   // oyna yopilgan yoki boshqa oy tanlangan
    const rows = monthCheckRows(mc), mName = MONTHS_UZ[+String(mc.month).slice(5, 7) - 1] + ' ' + String(mc.month).slice(0, 4);
    box.innerHTML = `<div class="tablewrap"><table id="kpd-mc-tbl"><tbody>${rows.map(r => `<tr data-mc="${esc(r.code)}" data-mclv="${esc(r.level)}"><td data-label="Tekshiruv" style="white-space:normal"><b>${esc(r.label)}</b>${r.hint && (r.level === 'warn' || r.level === 'bad') ? `<div class="small muted">${esc(r.hint)}</div>` : ''}</td>
        <td data-label="Holat">${chip(LVL[r.level][0], LVL[r.level][1], LVL[r.level][2])}</td><td data-label="Natija" style="white-space:normal">${esc(r.value)}</td></tr>`).join('')}</tbody></table></div>
      <div class="small" id="kpd-mc-sum" style="margin-top:8px;font-weight:600">${esc(monthCheckSummary(mc))}</div>
      ${mc.canLock ? `<div style="margin-top:8px"><button type="button" class="btn gold" id="kpd-mc-lock">Oy oxiri surati va davrni ${esc(dmy(mc.to))} gacha yopish</button></div>` : ''}`;
    const lb = $('#kpd-mc-lock');
    if (lb) lb.onclick = async () => {
      const w = rows.filter(r => r.level === 'warn').map(r => `• ${r.label}: ${r.value}`);
      if (!confirm(`${mName} yopilsinmi?\n\n${dmy(mc.to)} kuni oxiridagi holat surati olinadi va davr ${dmy(mc.to)} gacha YOPILADI: shu sanagacha ${lockScope(sv)}.${w.length ? `\n\nDiqqat — ogohlantirishlar (izoh bilan qabul qilinadi):\n${w.join('\n')}` : ''}`)) return;
      lb.disabled = true;
      try { const r = await takeSnapshot({ asOf: mc.to, note: `${mName} yakuni`, lock: true });
        if (!r) { lb.disabled = false; return; }
        C.toast(`${mName} yopildi ✓`); await reload().catch(() => {}); if (C.onChange) C.onChange(); await openPeriodForm(r.warnings); }
      catch (e) { lb.disabled = false; C.toast(errText(e), true); }
    };
  };
  if (mcSel) { mcSel.onchange = loadMc; loadMc(); }
  const day = $('#kpd-day'), lk = $('#kpd-lockit');
  if (day && lk) { const upd = () => { const can = day.value && day.value < today; lk.disabled = !can; if (!can) lk.checked = false; }; day.onchange = upd; upd(); }
  const take = $('#kpd-take');
  if (take) take.onclick = async () => {
    if (!day.value) { C.toast('Sanani tanlang', true); return; }
    if (!confirm(`${dmy(day.value)} kuni oxiridagi holat surati olinsinmi?${day.value === today ? `\n\nDIQQAT: ${dmy(day.value)} hali tugamagan — bugungi keyingi yozuvlar suratga kirmaydi. Yil yakuni surati kun tugagach, davrni yopib olinadi.` : !lk.checked && day.value.endsWith('-12-31') ? '\n\nDIQQAT: davr yopilmayapti — keyin shu davrga yozuv kiritilsa surat eskiradi. Yil yakuni surati davrni yopib olinadi.' : ''}${lk.checked ? `\n\nDavr ${dmy(day.value)} gacha YOPILADI: shu sanagacha ${lockScope(sv)}.` : ''}`)) return;
    take.disabled = true;
    try { const r = await takeSnapshot({ asOf: day.value, note: $('#kpd-note').value.trim(), lock: !!lk.checked });
      if (!r) { take.disabled = false; return; }
      C.toast(`Surat olindi ✓${r.late ? ' (kechikib — keyingi kunlar harakati aralashgan bo‘lishi mumkin)' : ''}`); await reload().catch(() => {}); if (C.onChange) C.onChange(); await openPeriodForm(r.warnings); }
    catch (e) { take.disabled = false; C.toast(errText(e), true); }
  };
  const sl = $('#kpd-setlock');
  if (sl) sl.onclick = async () => {
    const v = $('#kpd-through').value || null, why = $('#kpd-reason').value.trim();
    if (!confirm(v ? `Davr ${dmy(v)} gacha yopilsinmi?` : 'Davr qulfi olib tashlansinmi?')) return;
    sl.disabled = true;
    try { if (!await setPeriodLock(v, why)) { sl.disabled = false; return; } C.toast('Davr qulfi saqlandi ✓'); await reload().catch(() => {}); if (C.onChange) C.onChange(); await openPeriodForm(); }
    catch (e) { sl.disabled = false; C.toast(errText(e), true); }
  };
  $('#modal').querySelectorAll('[data-snap-chk]').forEach(b => b.onclick = async () => { b.disabled = true;
    try { const g = await call('fin_snapshot_get', { p_id: b.dataset.snapChk }); C.toast(g.hashOk ? 'Surat butun: xesh mos ✓' : 'DIQQAT: surat xeshi mos emas — administratorga xabar bering', !g.hashOk); }
    catch (e) { C.toast(errText(e), true); } b.disabled = false; });
  $('#modal').querySelectorAll('[data-snap-dl]').forEach(b => b.onclick = async () => { b.disabled = true;
    try { const g = await call('fin_snapshot_get', { p_id: b.dataset.snapDl }); saveJson(`davr-surati-${g.asOf}-${g.version}${g.masked ? '-ismsiz' : ''}.json`, { id: g.id, kind: g.kind, asOf: g.asOf, version: g.version, takenAt: g.takenAt, hash: g.hash, masked: !!g.masked, data: g.data });
      if (g.masked) C.toast('Saqlandi: ismsiz (ID bilan) — ismli nusxa faqat Direktorda'); }
    catch (e) { C.toast(errText(e), true); } b.disabled = false; });
}

// ---------------------------------------------------------------- chop etish (fin-print.js — kerak bo'lganda yuklanadi)
// Asl nusxa / «NUSXA» (egasi, 2026-12-24; server 66): har hujjat chiqarilgan kunidan 3 kun (chiqarilgan kuni bilan) asl nusxa bo'lib chiqadi,
//   keyin — har doim «NUSXA». Belgini server sanasi qo'yadi (doc_print_mark), har chop etish jurnalga yoziladi; ko'rish (doc_print_info) yozilmaydi.
//   Avvalgi «birinchi chop etish — asl, keyingisi — nusxa» qoidasi va «avvalgisi qog'ozga chiqmadi» savoli olib tashlandi.
export const DOCS_VER = 66;
const srvVer = () => Number((ST.ov && ST.ov.state && ST.ov.state.version) || (C && C.docsVer) || 0);
//   Eski serverda (< 66) kassa orderi va KO-4 — avvalgi kassa_print_mark, sanash va qayta tasnif dalolatnomasi — belgisiz.
async function docMark(kind, id, view) {
  if (srvVer() >= DOCS_VER) { const m = await call(view ? 'doc_print_info' : 'doc_print_mark', { p_kind: kind, p_id: id }); return m && m.ok !== false ? m : null; }
  return !view && (kind === 'doc' || kind === 'book') ? await call('kassa_print_mark', { p_kind: kind, p_id: id, p_reissue: false }) : null;
}
//   ui-10: «chop etdi» — server bergan ism (jurnaldagi chop etishda — doc_print_mark, boshqasida — kassa_state.me.name: xodim kartasi
//   ismi); login emaili HECH QACHON (qog'oz buxgalterga beriladi; telefon bilan kirganlarda email telefon raqamidan).
const printCtx = (names, isTest, mk) => ({ org: (ST.refs && ST.refs.org) || {}, signatories: (ST.refs && ST.refs.signatories) || [], rules: (ST.refs && ST.refs.rules) || [], names: names || {}, isTest: !!isTest,
  mark: mk ? { mode: mk.mode, replaced: !!mk.replaced } : {}, printedBy: (mk && mk.byName) || me().name || '', printedAt: (mk && mk.at) || new Date().toISOString() });
// Kassa hujjati qog'ozi (HTML): 'doc' — KO-1 / KO-2 / dalolatnoma, 'book' — KO-4 varag'i, 'count' — sanash dalolatnomasi, 'fix' — qayta tasnif.
//   view=true — faqat ko'rish (jurnalga yozilmaydi). book va count uchun loc = { desk, day } yoki tayyor { book }. «Hujjatlar» (fin-docs.js) ham
//   shu yerdan oladi — qog'oz bitta joyda tuziladi.
export async function docPaper(ctx, kind, id, view, loc) {
  C = ctx; loc = loc || {};
  const [pm, wm] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), loadRefs()]);
  if (kind === 'doc') {
    const got = await call('kassa_doc_get', { p_id: id }), d = got.doc;
    if (!d || !d.no) throw new Error('Faqat o‘tkazilgan (raqam olgan) hujjat chop etiladi');
    // ui-4: boshlang'ich qoldiq / qayta ishga tushirish dalolatnomasida — komissiya a'zolari (server: kassa_doc_get.commission)
    const dd = Array.isArray(got.commission) ? Object.assign({}, d, { commission: got.commission }) : d;
    // F2.12: pattada QR — to'lovchi pul maktab kassa hisobiga kirganini o'zi tekshiradi (verify.html?k=…; server — verify_patta, ismsiz)
    const qr = (d.form === 'KO1' && d.vtok && C.qrDataUrl) ? await Promise.resolve(C.qrDataUrl(verifyLink(d.vtok))).catch(() => '') : '';
    return pm.docHtml(dd, Object.assign(printCtx(got.names, got.isTest, await docMark('doc', id, view)), { qr }), wm);
  }
  if (kind === 'fix') {
    const g = await call('kassa_fix_get', { p_id: id });
    return pm.fixActHtml(g.fix, Object.assign(printCtx({}, g.isTest, g.fix && g.fix.status === 'approved' ? await docMark('fix', id, view) : null), { articles: (ST.refs && ST.refs.articles) || [] }), wm);
  }
  const book = loc.book || await call('kassa_day_book', { p_desk: loc.desk || ST.desk, p_day: loc.day });
  if (!book || !book.day) throw new Error('Bu kunda kassa varag‘i yo‘q');
  if (kind === 'count') {
    const c = (book.counts || []).find(x => x.id === id); if (!c) throw new Error('Sanash dalolatnomasi topilmadi');
    return pm.countHtml(c, book, printCtx(book.names, book.isTest, await docMark('count', id, view)), wm);
  }
  // KO-4: ochiq kun — qoralama, jurnalga yozilmaydi
  return pm.bookHtml(book, printCtx(book.names, book.isTest, book.day.status === 'open' ? null : await docMark('book', book.day.id, view)), wm);
}
async function printPaper(kind, id, loc) {
  try { C.printHTML(await docPaper(C, kind, id, false, loc)); } catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
}
const printDoc = id => printPaper('doc', id);
const printBook = day => printPaper('book', '', { desk: ST.desk, day });
const printCount = (book, countId) => printPaper('count', countId, { book });
const printFix = id => printPaper('fix', id);
// Kassirning kunlik hisoboti (RP-02): raqamli hujjat emas — jurnalga yozilmaydi; ochiq kunda «QORALAMA» belgisi bilan.
//   Ma'lumot KO-4 bilan bir manbadan (kassa_day_book) — jamlari bir xil.
async function printReport(day, bookOrNull) {
  try {
    const [pm, wm, book] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), bookOrNull || call('kassa_day_book', { p_desk: ST.desk, p_day: day }), loadRefs()]);
    if (!book || !book.day) { C.toast('Bu kunda kassa varag‘i yo‘q', true); return; }
    C.printHTML(pm.reportHtml(book, printCtx(book.names, book.isTest, null), wm));
  } catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
}
// ---------------------------------------------------------------- kassir hisobotlari (moliya reliz 61; egasi, 2026-12-18: «kassir kunlik va oylik
//   hisobotlarni tayyorlay olsin; kun yopilganda o'sha kungi hisobot tayyor bo'lsin; barcha ishlarni avtomatlashtir»)
//   • Kun yopilgach — «✅ Kun yopildi — hisobotlar tayyor» oynasi: KO-4, RP-02, INV-16 (inventarizatsiya o'tkazilgan bo'lsa) va kun Excel'i
//     (FD-28: Direktordan boshqaga — ismsiz). Direktorga Telegram xabari — server tomonida (auth/tg-daily.cjs, kunni yopish o'tishi).
//   • «📄 Kunlik hisobot» — istalgan kun (kassa_day_book kun bo'yicha o'qiydi: kunlar ro'yxatidagi oxirgi 31 kun bilan cheklanmaydi).
//   • «📅 Oylik hisobot» (RP-23) — kassa_month_report (migration/kassa-month.sql): oy jamlari (KO-3 bilan bir manba), kunlar, statiya va
//     operatsiya bo'yicha, ogohlantirishlar; chop etish (faqat lotin) va Excel (FD-28: kassir ismlari — faqat Direktor nusxasida).
//   Server 61-relizdan eski bo'lsa — kun yopilgach avvalgi savollar (INV-16, KO-4), «📅 Oylik hisobot» tugmasi yo'q (server funksiyasi yo'q).
export const REPORTS_VER = 61;
export const reportsOn = s => Number((s && s.version) || 0) >= REPORTS_VER;
// Oylik hisobotning sukut oyi: oyning 1–5 kunlari — o'tgan oy (oy yakuni hisoboti), keyin — joriy oy (oraliq hisobot, «QORALAMA»)
export function reportMonthDefault(today) {
  const s = String(today || '').slice(0, 10); if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return '';
  let y = +s.slice(0, 4), mo = +s.slice(5, 7);
  if (+s.slice(8, 10) <= 5 && --mo < 1) { mo = 12; y--; }
  return `${y}-${String(mo).padStart(2, '0')}`;
}
// Oy tanlovi: joriy oydan orqaga n ta (sukut — 24), yangisi birinchi
export function reportMonths(today, n) {
  const s = String(today || '').slice(0, 7); if (!/^\d{4}-\d{2}$/.test(s)) return [];
  const out = []; let y = +s.slice(0, 4), mo = +s.slice(5, 7);
  for (let i = 0; i < (n || 24); i++) { out.push(`${y}-${String(mo).padStart(2, '0')}`); if (--mo < 1) { mo = 12; y--; } }
  return out;
}
// Excel fayl nomi: kind — 'kun' | 'oy'; ismsiz nusxada «-ismsiz» (FD-28)
export const reportFile = (kind, desk, period, named) => `${kind === 'oy' ? 'Kassa-oylik' : 'Kassa-kuni'}_${desk || 'kassa'}_${period}${named ? '' : '-ismsiz'}.xlsx`;
// «✅ Kun yopildi — hisobotlar tayyor» oynasi (sof funksiya — kassa-hisobot.test.mjs). r — kassa_day_close javobi (r.day — yopilgan kun, farqni server
//   hisoblagan); o: { inv — INV-16 tugmasi, isTest — sinov kassasi (Telegram xabari yo'q), named — Excel ismli (Direktor) }.
export function closeDoneHtml(day, r, o) {
  r = r || {}; o = o || {};
  const d = r.day || {}, zt = zText(d.z), pt = pendingText(d.pendingOpen);
  const row = (id, cls, txt, hint) => `<div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap;padding:8px 0;border-bottom:1px solid var(--border-2)"><button type="button" class="btn ${cls}" id="${id}" style="min-width:min(100%,250px)">${txt}</button><span class="small muted">${hint}</span></div>`;
  return `<div class="modal-h"><h3>✅ Kun yopildi — hisobotlar tayyor (${esc(dmy(day))})</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" id="kcd-sum" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${dayChip(d.status || 'closed')} Kun boshi <b>${esc(som(d.opening))}</b> · kirim <b>${esc(som(d.receipts))}</b> · chiqim <b>${esc(som(d.payouts))}</b> · kun oxiri <b>${esc(som(d.closing))}</b> · sanalgan <b>${esc(som(d.counted))}</b> · <b>${esc(countResultText(r))}</b>${zt ? ` · Z-hisobot: ${esc(zt)}` : ''}${pt ? `<div style="color:#B54708;margin-top:4px">Hali o‘tkazilmagan: ${esc(pt)}</div>` : ''}</div>
      <div style="margin-top:10px">
        ${row('kcd-ko4', 'gold', '🖨 Kassa kitobi varag‘i (KO-4)', 'Ikki nusxada chop etilib, kassir va buxgalter imzolaydi')}
        ${row('kcd-rp02', 'ghost2', '🖨 Kunlik hisobot (RP-02)', 'Kimdan / kimga qancha, statiyalar, sanash va farq')}
        ${o.inv ? row('kcd-inv', 'ghost2', '🖨 Inventarizatsiya dalolatnomasi (INV-16)', 'Komissiya a’zolari imzolaydi') : ''}
        ${row('kcd-pdf', 'ghost2', '⬇ PDF (kun)', 'O‘sha hisobot — PDF fayl' + (o.named ? '' : ' (ismsiz nusxa)'))}
        ${row('kcd-xlsx', 'ghost2', '⬇ Excel (kun)', o.named ? 'Kun orderlari va statiyalar — ismli nusxa (Direktor)' : 'Kun orderlari va statiyalar — ismsiz nusxa (FD-28: ismli nusxa — Direktorda)')}
      </div>
      <div class="small" id="kcd-tg" style="margin-top:10px;${o.isTest ? 'color:var(--muted)' : 'color:#175CD3;font-weight:600'}">${o.isTest
        ? 'Sinov kassasi — Direktorga Telegram xabari yuborilmaydi; hisobotlarda «SINOV» belgisi.'
        : '📨 Direktorga kun yakuni (kirim, chiqim, qoldiq, farq, kassir) Telegram orqali avtomatik yuboriladi — 15 daqiqa ichida, Telegram ulangan bo‘lsa.'}</div>
      <div class="small muted" style="margin-top:6px">Keyin ham chop etish mumkin: «📄 Kunlik hisobot» (istalgan kun) yoki kunlar ro‘yxatidagi «Ko‘rish».</div>
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="kcd-close">Yopish</button></div>`;
}
// Kun yopilgach (reliz 61): hisobotlar oynasi. KO-4 ning ikkinchi chop etilishi — «avval chop etilgan» savoli, keyin shu oynaga qaytadi.
function openCloseDone(day, r, invOn) {
  const s = (ST.ov && ST.ov.state) || {}, d = (r && r.day) || {};
  const inv = !!invOn || d.invKind === 'monthly' || d.invKind === 'yearly';
  $('#modal').innerHTML = closeDoneHtml(day, r, { inv, isTest: !!(s.desk && s.desk.isTest), named: !!me().director });
  C.openModal();
  $('#m-x').onclick = C.closeModal; $('#kcd-close').onclick = C.closeModal;
  $('#kcd-ko4').onclick = () => printBook(day);
  $('#kcd-rp02').onclick = () => printReport(day);
  const ib = $('#kcd-inv'); if (ib) ib.onclick = () => printInvAct(day);
  $('#kcd-xlsx').onclick = () => dayXlsx(day);
  $('#kcd-pdf').onclick = () => dayXlsx(day, null, 'pdf');
}
// Kunlik hisobot Excel'i (RP-02 ma'lumoti — kassa_day_book): kun yakuni, orderlar, statiyalar. FD-28: ismli — faqat Direktor; boshqalarga —
//   shaxs turi va o'quvchi ID bilan, asos va bekor qilish sababisiz (fin-print.js daySheets).
// Hisobot varaqlari -> fayl: Excel yoki PDF (reliz 68: aynan o'sha varaqlar, fin-pdf.js). xlsxOk — SheetJS yuklanganmi.
const xlsxOk = () => { const X = window.XLSX; if (X && X.utils && X.writeFile) return true; C.toast('Excel kutubxonasi hali yuklanmadi — sahifani yangilab qayta urining', true); return false; };
async function saveSheets(fmt, sheets, file) {
  if (fmt === 'pdf') return C.savePdf(sheets, file);
  const X = window.XLSX, wb = X.utils.book_new();
  sheets.forEach(sh => { const ws = X.utils.aoa_to_sheet(sh.rows); ws['!cols'] = sh.cols; X.utils.book_append_sheet(wb, ws, sh.name); });
  X.writeFile(wb, file);
}
const fileErr = (fmt, e) => C.toast((fmt === 'pdf' ? 'PDF' : 'Excel') + ' fayl tuzilmadi: ' + errText(e), true);
async function dayXlsx(day, bookOrNull, fmt) {
  if (fmt !== 'pdf' && !xlsxOk()) return;
  try {
    const [pm, book] = await Promise.all([C.finMod('fin-print'), bookOrNull || call('kassa_day_book', { p_desk: ST.desk, p_day: day }), loadRefs()]);
    if (!book || !book.day) { C.toast('Bu kunda kassa varag‘i yo‘q', true); return; }
    const named = !!me().director;
    await saveSheets(fmt, pm.daySheets(book, Object.assign(printCtx(book.names, book.isTest, null), { named })), reportFile('kun', ST.desk, String(book.day.day || day), named));
    C.toast(named ? `Saqlandi: kunlik hisobot (${fmt === 'pdf' ? 'PDF' : 'Excel'})` : 'Saqlandi: ismsiz (FD-28) — ismli nusxa faqat Direktorda');
  } catch (e) { fileErr(fmt, e); }
}
// «📄 Kunlik hisobot» — istalgan kassa kuni: RP-02, KO-4 va Excel. Ochiq kun — «QORALAMA» bilan (KO-4 — qoralama, jurnalga yozilmaydi).
const isDay = v => typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v);
async function openDayReport(pDay) {
  const s = ST.ov.state, today = String(s.today || ''), m = me();
  const d0 = isDay(pDay) ? pDay : String((s.openDay && s.openDay.day) || (s.lastDay && s.lastDay.day) || today);
  $('#modal').innerHTML = `<div class="modal-h"><h3>📄 Kunlik hisobot</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Istalgan kassa kuni: kunlik hisobot (RP-02), kassa kitobi varag‘i (KO-4) va Excel${m.director ? '' : ' (ismsiz — FD-28)'}. Ochiq kun hisoboti «QORALAMA» belgisi bilan chiqadi.</div>
      <div style="display:flex;gap:6px;align-items:flex-end;flex-wrap:wrap;margin-top:8px">
        <button type="button" class="btn ghost2" id="kdr-prev" title="Oldingi kun">‹</button>
        <label class="small" style="font-weight:700;display:flex;flex-direction:column;gap:6px;flex:1;min-width:150px">Kun<input id="kdr-day" type="date" value="${esc(d0)}" max="${esc(today)}" style="${FLD}"></label>
        <button type="button" class="btn ghost2" id="kdr-next" title="Keyingi kun">›</button>
        <button type="button" class="btn ghost2" id="kdr-load">Ko‘rsatish</button></div>
      <div id="kdr-body" style="margin-top:10px"></div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button><button type="button" class="btn ghost2" id="kdr-xlsx" disabled>⬇ Excel</button><button type="button" class="btn ghost2" id="kdr-pdf" disabled>⬇ PDF</button><button type="button" class="btn ghost2" id="kdr-ko4" disabled>🖨 KO-4</button><button type="button" class="btn gold" id="kdr-print" disabled>🖨 Kunlik hisobot</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  let B = null, seq = 0;
  const btns = on => ['#kdr-xlsx', '#kdr-pdf', '#kdr-ko4', '#kdr-print'].forEach(x => { const b = $(x); if (b) b.disabled = !on; });
  const load = async () => {
    const day = $('#kdr-day').value, my = ++seq;
    if (!isDay(day) || day > today) { C.toast('Kunni to‘g‘ri tanlang (bugundan keyingi kun emas)', true); return; }
    B = null; btns(false); $('#kdr-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
    let b; try { b = await call('kassa_day_book', { p_desk: ST.desk, p_day: day }); }
    catch (e) { if (my === seq && $('#kdr-body')) $('#kdr-body').innerHTML = ''; C.toast(errText(e), true); return; }
    if (my !== seq || !$('#kdr-body')) return;   // shu orada boshqa kun tanlangan yoki oyna yopilgan
    if (!b || !b.day) { $('#kdr-body').innerHTML = `<div class="empty" id="kdr-none">${esc(dmy(day))} — kassa kuni yo‘q (bu kunda kassa hujjati yozilmagan).</div>`; return; }
    B = b;
    const d = b.day, closed = d.status !== 'open', docs = (b.docs || []).filter(x => x.form === 'KO1' || x.form === 'KO2');
    const n = f => docs.filter(x => x.form === f && x.status === 'posted').length, nv = docs.filter(x => x.status === 'void').length;
    const nm = uid => (uid && b.names && b.names[uid]) || '', zt = closed ? zText(d.z) : '';
    const who = [d.cashierUid ? 'kassir: ' + (d.cashierName || nm(d.cashierUid)) : '', closed && d.closedBy ? 'yopdi: ' + (d.closedByName || nm(d.closedBy)) : '',
      d.status === 'verified' && d.verifiedBy ? 'tekshirdi: ' + (d.verifiedByName || nm(d.verifiedBy)) : ''].filter(x => x && !/: $/.test(x)).join(' · ');
    const diff = num(d.diff), hd = (d.handoverDiffs || []).filter(x => num(x));
    $('#kdr-body').innerHTML = `<div class="small" id="kdr-sum" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${dayChip(d.status)} Kun boshi <b>${esc(som(d.opening))}</b> · kirim <b>${esc(som(closed ? d.receipts : d.receiptsLive))}</b> (${n('KO1')} ta) · chiqim <b>${esc(som(closed ? d.payouts : d.payoutsLive))}</b> (${n('KO2')} ta) · kun oxiri <b>${esc(som(closed ? d.closing : d.balance))}</b>${closed ? ` · sanalgan <b>${esc(som(d.counted))}</b> · ${diff === 0 ? 'farq yo‘q' : isSmallDiff(diff, stepOf(ST.ov && ST.ov.state)) ? esc(smallDiffText(diff, stepOf(ST.ov && ST.ov.state))) : `<b style="color:${diff < 0 ? '#B42318' : '#B54708'}">${diff < 0 ? 'KAMOMAD ' + esc(som(-diff)) : 'ORTIQCHA ' + esc(som(diff))}</b>`}` : ''}${hd.length ? ` · smena topshirishda farq <b>${esc(hd.map(sgnS).join(', '))}</b>` : ''}${nv ? ` · bekor qilingan: ${nv} ta` : ''}</div>
      ${who || zt ? `<div class="small muted" style="margin-top:6px">${esc(who)}${who && zt ? ' · ' : ''}${zt ? 'Z-hisobot: ' + esc(zt) : ''}</div>` : ''}
      ${closed ? '' : '<div class="small" style="margin-top:6px;color:#B54708;font-weight:600">Kun hali ochiq — hisobot oraliq («QORALAMA»); yakuniy hisobot kun yopilgach.</div>'}`;
    btns(true);
  };
  const shift = k => { const v = $('#kdr-day').value; if (!isDay(v)) return; const t = new Date(v + 'T12:00:00Z'); t.setUTCDate(t.getUTCDate() + k);
    const nv = t.toISOString().slice(0, 10); if (nv > today) return; $('#kdr-day').value = nv; load(); };
  $('#kdr-prev').onclick = () => shift(-1); $('#kdr-next').onclick = () => shift(1);
  $('#kdr-load').onclick = load; $('#kdr-day').onchange = load;
  const cur = () => (B && B.day ? String(B.day.day) : '');
  $('#kdr-print').onclick = () => { const day = cur(); if (day) printReport(day, B); };
  $('#kdr-ko4').onclick = () => { const day = cur(); if (day) printBook(day); };
  $('#kdr-xlsx').onclick = () => { const day = cur(); if (day) dayXlsx(day, B); };
  $('#kdr-pdf').onclick = () => { const day = cur(); if (day) dayXlsx(day, B, 'pdf'); };
  await load();
}
// «📅 Oylik hisobot» (RP-23, reliz 61) — kassa_month_report: oy jamlari, kunlar, ogohlantirishlar; chop etish va Excel.
async function openMonthReport(pMonth) {
  const s = ST.ov.state, today = String(s.today || ''), m = me();
  const opts = reportMonths(today, 24), m0 = opts.includes(pMonth) ? pMonth : reportMonthDefault(today);
  $('#modal').innerHTML = `<div class="modal-h"><h3>📅 Oylik hisobot (RP-23)</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Kassirning oylik hisoboti: oy boshi va oxiridagi qoldiq, kirim va chiqim (KO-3 bilan bir manba), har kun — holati, qoldiqlari, sanash farqi, orderlar soni va Z-hisobot; statiya va operatsiya bo‘yicha; ogohlantirishlar. Oy tugamagan yoki yopilmagan kun bo‘lsa — oraliq hisobot («QORALAMA»).${m.director ? '' : ' Excel — ismsiz (kassir ismlari Direktor nusxasida, FD-28).'}</div>
      <div class="grid2">${lbl('Oy', `<select id="kmr-month" style="${FLD}">${opts.map(v => `<option value="${esc(v)}"${v === m0 ? ' selected' : ''}>${esc(MONTHS_UZ[+v.slice(5, 7) - 1] + ' ' + v.slice(0, 4))}</option>`).join('')}</select>`)}
        <div style="display:flex;align-items:flex-end"><button type="button" class="btn ghost2" id="kmr-load">Ko‘rsatish</button></div></div>
      <div id="kmr-body" style="margin-top:10px"></div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button><button type="button" class="btn ghost2" id="kmr-xlsx" disabled>⬇ Excel (XLSX)</button><button type="button" class="btn ghost2" id="kmr-pdf" disabled>⬇ PDF</button><button type="button" class="btn gold" id="kmr-print" disabled>🖨 Chop etish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  let R = null, seq = 0;
  const btns = on => ['#kmr-xlsx', '#kmr-pdf', '#kmr-print'].forEach(x => { const b = $(x); if (b) b.disabled = !on; });
  const load = async () => {
    const month = $('#kmr-month').value, my = ++seq;
    R = null; btns(false); $('#kmr-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>';
    let pm, rep;
    try { [pm, rep] = await Promise.all([C.finMod('fin-print'), call('kassa_month_report', { p_desk: ST.desk, p_month: month })]); }
    catch (e) { if (my === seq && $('#kmr-body')) $('#kmr-body').innerHTML = ''; C.toast(errText(e), true); return; }
    if (my !== seq || !$('#kmr-body')) return;   // shu orada boshqa oy tanlangan yoki oyna yopilgan
    R = rep;
    const t = R.totals || {}, days = R.days || [], ws = pm.monthWarnings(R, som);
    const sgn = v => num(v) === 0 ? '—' : `<span style="color:${num(v) < 0 ? '#B42318' : '#B54708'};font-weight:700">${esc(sgnSom(v))}</span>`;
    const row = d => { const closed = d.status !== 'open', zt = closed ? zText(d.z) : '', hd = (d.handoverDiffs || []).filter(x => num(x));
      return `<tr data-mrday="${esc(d.day)}"><td data-label="Kun"><b>${esc(dmy(d.day))}</b></td><td data-label="Holat">${dayChip(d.status)}${zt ? `<div class="small muted">Z: ${esc(zt)}</div>` : ''}</td>
        <td data-label="Kirim" style="text-align:right;white-space:nowrap">${esc(som(d.in))}</td><td data-label="Chiqim" style="text-align:right;white-space:nowrap">${esc(som(d.out))}</td>
        <td data-label="Kun oxiri" style="text-align:right;white-space:nowrap"><b>${esc(som(d.closing))}</b></td>
        <td data-label="Farq" style="text-align:right;white-space:nowrap">${closed ? sgn(d.diff) : ''}${hd.length ? `<div class="small" style="color:#B54708">smenada ${esc(hd.map(sgnS).join(', '))}</div>` : ''}</td>
        <td data-label="Orderlar">${num(d.nIn)} / ${num(d.nOut)}${num(d.voids) ? ` <span class="small muted">(bekor ${num(d.voids)})</span>` : ''}</td>
        <td data-label=""><button type="button" class="btn sm" data-mrview="${esc(d.day)}" title="Shu kunning kunlik hisoboti (RP-02)">📄</button></td></tr>`; };
    $('#kmr-body').innerHTML = `<div class="small" id="kmr-sum" style="background:#eef3f1;border-radius:10px;padding:10px 12px">Oy boshi <b>${esc(som(R.opening))}</b> · kirim <b>${esc(som(t.in))}</b> (${num(t.nIn)} ta) · chiqim <b>${esc(som(t.out))}</b> (${num(t.nOut)} ta)${restartAdjTxt(R.restartAdj)} · oy oxiri <b>${esc(som(R.closing))}</b>
        <br>Kassa kunlari: ${num(t.days)} ta (tekshirilgan ${num(t.verifiedDays)}, yopilgan ${num(t.closedDays)}, ochiq ${num(t.openDays)})${num(t.shortage) ? ` · kamomad <b style="color:#B42318">${esc(som(t.shortage))}</b>` : ''}${num(t.surplus) ? ` · ortiqcha <b style="color:#B54708">${esc(som(t.surplus))}</b>` : ''}${R.ended && !R.hasOpen ? '' : ' · <b>oraliq hisobot</b>'}${R.balanced === false ? ' · <b style="color:#B42318">qoldiqlar mos emas — Direktorga xabar bering</b>' : ''}</div>
      ${ws.length ? `<div id="kmr-warn" style="margin-top:8px">${ws.map(w => `<div class="small" data-mrw="${esc(w.code)}" style="margin-bottom:6px;color:${w.level === 'bad' ? '#B42318' : w.level === 'info' ? '#475467' : '#B54708'};background:${w.level === 'bad' ? '#FDECEC' : w.level === 'info' ? '#F2F4F7' : '#FEF3E2'};border-radius:10px;padding:8px 10px;font-weight:600">${esc(w.text)}</div>`).join('')}</div>`
        : '<div class="small" id="kmr-warn" style="margin-top:8px;color:#157347;font-weight:600">Ogohlantirish yo‘q ✓</div>'}
      ${days.length ? `<div class="tablewrap" style="max-height:340px;overflow:auto;margin-top:8px"><table id="kmr-tbl"><thead><tr><th>Kun</th><th>Holat</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th><th style="text-align:right">Kun oxiri</th><th style="text-align:right">Farq</th><th>Orderlar K / Ch</th><th></th></tr></thead><tbody>${days.map(row).join('')}</tbody></table></div>`
        : '<div class="empty" style="margin-top:8px">Bu oyda kassa kuni yo‘q.</div>'}`;
    $('#kmr-body').querySelectorAll('[data-mrview]').forEach(b => { b.onclick = () => openDayReport(b.dataset.mrview); });
    btns(true);
  };
  $('#kmr-load').onclick = load; $('#kmr-month').onchange = load;
  $('#kmr-print').onclick = async () => {
    if (!R) return;
    try { const [pm, wm] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), loadRefs()]); C.printHTML(pm.monthReportHtml(R, printCtx({}, R.desk && R.desk.isTest, null), wm)); }
    catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
  };
  const saveMonth = async fmt => {
    if (!R || (fmt !== 'pdf' && !xlsxOk())) return;
    try {
      const [pm] = await Promise.all([C.finMod('fin-print'), loadRefs()]), named = R.masked === false;
      await saveSheets(fmt, pm.monthReportSheets(R, printCtx({}, false, null)), reportFile('oy', (R.desk && R.desk.id) || ST.desk, R.month, named));
      C.toast(named ? `Saqlandi: oylik hisobot (${fmt === 'pdf' ? 'PDF' : 'Excel'})` : 'Saqlandi: ismsiz (FD-28) — ismli nusxa faqat Direktorda');
    } catch (e) { fileErr(fmt, e); }
  };
  $('#kmr-xlsx').onclick = () => saveMonth(); $('#kmr-pdf').onclick = () => saveMonth('pdf');
  await load();
}
// ---------------------------------------------------------------- KO-3: kirim va chiqim orderlari jurnali (F1.22)
//   Davr (oy yoki chorak) bo'yicha barcha orderlar, bekor qilinganlari bilan; chop etish (KO-3 shakli) va Excel (buxgalter dasturi uchun).
async function openJournal(pFrom, pTo) {   // pFrom / pTo — qaytishda saqlangan davr (tugma bosilganda — hodisa obyekti, e'tiborsiz)
  const isDay = v => typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v);
  const today = String(ST.ov.state.today || ''), m0 = isDay(pFrom) ? pFrom : today.slice(0, 8) + '01', m = me();
  const canX = !!(m.director || m.list2);   // Excel eksporti (FD-28): kassirga yo'q — jurnalni chop etadi; 2-ro'yxatga — ismsiz
  $('#modal').innerHTML = `<div class="modal-h"><h3>KO-3 — kassa orderlari jurnali</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Kirim va chiqim kassa orderlari (bekor qilinganlari raqami bilan) — oy yoki chorak bo‘yicha. Chop etilib, bosh buxgalter imzolaydi; Excel — buxgalter dasturi uchun${canX && !m.director ? ' (ismsiz: shaxslar ID bilan; ismli nusxa — Direktorda)' : ''}.</div>
      <div class="grid2">${lbl('Davr boshi', `<input id="kj-from" type="date" value="${esc(m0)}" max="${esc(today)}" style="${FLD}">`)}${lbl('Davr oxiri', `<input id="kj-to" type="date" value="${esc(isDay(pTo) ? pTo : today)}" max="${esc(today)}" style="${FLD}">`)}</div>
      <div style="margin-top:8px"><button type="button" class="btn ghost2" id="kj-load">Ko‘rsatish</button></div>
      <div id="kj-body" style="margin-top:10px"></div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button>${canX ? '<button type="button" class="btn ghost2" id="kj-xlsx" disabled>⬇ Excel (XLSX)</button><button type="button" class="btn ghost2" id="kj-pdf" disabled>⬇ PDF</button>' : ''}<button type="button" class="btn gold" id="kj-print" disabled>🖨 KO-3</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  let J = null;
  const load = async () => {
    const from = $('#kj-from').value, to = $('#kj-to').value;
    if (!from || !to || from > to) { C.toast('Davrni to‘g‘ri tanlang (boshi oxiridan keyin bo‘lmasin)', true); return; }
    const xOn = on => ['#kj-xlsx', '#kj-pdf'].forEach(x => { const b = $(x); if (b) b.disabled = !on; });
    $('#kj-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>'; $('#kj-print').disabled = true; xOn(false); J = null;
    try { J = await call('kassa_journal', { p_desk: ST.desk, p_from: from, p_to: to }); }
    catch (e) { $('#kj-body').innerHTML = ''; C.toast(errText(e), true); return; }
    const t = J.totals || {}, docs = J.docs || [];
    const row = x => { const isIn = x.form === 'KO1', v = x.status === 'void', a = v ? '<s>' + esc(som(x.amount)) + '</s>' : esc(som(x.amount));
      return `<tr${v ? ' style="opacity:.55"' : ''}><td data-label="Sana">${esc(dmy(x.businessDay))}</td><td data-label="№"><b>${isIn ? 'K' : 'Ch'}-${esc(String(x.no))}</b></td>
        <td data-label="Operatsiya">${esc(opName(x.op))}<div class="small muted">${esc(x.partyName || '')}${v ? ' — bekor qilingan' + (x.voidReason ? ': ' + esc(x.voidReason) : '') : ''}</div>${fixCell(x, m, today)}</td>
        <td data-label="Kirim" style="text-align:right;white-space:nowrap">${isIn ? a : ''}</td><td data-label="Chiqim" style="text-align:right;white-space:nowrap">${isIn ? '' : a}</td></tr>`; };
    $('#kj-body').innerHTML = `<div class="small" id="kj-sum" style="background:#eef3f1;border-radius:10px;padding:10px 12px">Davr boshi <b>${esc(som(J.opening))}</b> · kirim <b>${esc(som(t.in))}</b> (${esc(String(num(t.nIn)))} ta) · chiqim <b>${esc(som(t.out))}</b> (${esc(String(num(t.nOut)))} ta)${restartAdjTxt(J.restartAdj)} · davr oxiri <b>${esc(som(J.closing))}</b>${num(t.voids) ? ` · bekor qilingan: ${esc(String(num(t.voids)))} ta` : ''}${J.balanced === false ? ' · <b style="color:#B42318">qoldiqlar mos emas — Direktorga xabar bering</b>' : ''}</div>
      ${docs.length ? `<div class="tablewrap" style="max-height:340px;overflow:auto;margin-top:8px"><table id="kj-tbl"><thead><tr><th>Sana</th><th>№</th><th>Operatsiya / tomon</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th></tr></thead><tbody>${docs.map(row).join('')}</tbody></table></div>` : '<div class="empty" style="margin-top:8px">Bu davrda order yo‘q.</div>'}`;
    $('#kj-print').disabled = false; xOn(true);
    $('#kj-body').querySelectorAll('[data-kfix]').forEach(b => b.onclick = () => openFixForm(b.dataset.kfix, () => openJournal(from, to)));
  };
  $('#kj-load').onclick = load;
  $('#kj-print').onclick = async () => {
    if (!J) return;
    try { const [pm, wm] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), loadRefs()]); C.printHTML(pm.journalHtml(J, printCtx({}, J.desk && J.desk.isTest, null), wm)); }
    catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
  };
  const saveJ = async fmt => {
    if (!J || (fmt !== 'pdf' && !xlsxOk())) return;
    try {
      // eksport ma'lumoti serverdan alohida (FD-28: 2-ro'yxatga — ismsiz, Direktorga — to'liq)
      const [pm, E] = await Promise.all([C.finMod('fin-print'), call('kassa_journal_export', { p_desk: ST.desk, p_from: J.from, p_to: J.to }), loadRefs()]);
      const sh = pm.journalSheet(E, printCtx({}, false, null));
      await saveSheets(fmt, [sh], `KO-3_${(E.desk && E.desk.id) || 'kassa'}_${E.from}_${E.to}${E.masked ? '-ismsiz' : ''}.xlsx`);
      if (E.masked) C.toast('Saqlandi: ismsiz (ID bilan) — ismli nusxa faqat Direktorda');
    } catch (e) { fileErr(fmt, e); }
  };
  if (canX) { $('#kj-xlsx').onclick = () => saveJ(); $('#kj-pdf').onclick = () => saveJ('pdf'); }
  await load();
}
// ---------------------------------------------------------------- RP-08: oylik statiya matritsasi (F1.22) va oylik kassa to'plami
//   Ekranda va chop etishda — haftalar bo'yicha; Excel (oylik to'plam: KO-3, statiyalar kunlar bo'yicha, kassa kunlari, hisobdorlar) —
//   faqat Moliya menejeri, buxgalter va Direktor (FD-28: 2-ro'yxatga ismsiz).
const MONTHS_UZ = ['Yanvar', 'Fevral', 'Mart', 'Aprel', 'May', 'Iyun', 'Iyul', 'Avgust', 'Sentabr', 'Oktabr', 'Noyabr', 'Dekabr'];
async function openMatrix() {
  const today = String(ST.ov.state.today || ''), m = me(), canX = !!(m.director || m.list2);
  const opts = []; let y = +today.slice(0, 4), mo = +today.slice(5, 7);
  for (let i = 0; i < 24 && y > 2000; i++) { opts.push(`${y}-${String(mo).padStart(2, '0')}`); if (--mo < 1) { mo = 12; y--; } }
  $('#modal').innerHTML = `<div class="modal-h"><h3>Statiyalar — oylik matritsa</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Kassadagi naqd kirim va chiqim statiyalar bo‘yicha, haftalar kesimida (Excel’da — kunlar bo‘yicha). Ichki o‘tkazma (bank) daromad ham, xarajat ham emas.${canX ? ` «Oylik to‘plam» — buxgalter uchun bitta Excel: KO-3, statiyalar, kassa kunlari, hisobdorlar${m.director ? '' : ' (ismsiz: shaxslar ID bilan; to‘liq nusxa — Direktorda)'}.` : ''}</div>
      <div class="grid2">${lbl('Oy', `<select id="km-month" style="${FLD}">${opts.map(v => `<option value="${esc(v)}">${esc(MONTHS_UZ[+v.slice(5, 7) - 1] + ' ' + v.slice(0, 4))}</option>`).join('')}</select>`)}
        <div style="display:flex;align-items:flex-end"><button type="button" class="btn ghost2" id="km-load">Ko‘rsatish</button></div></div>
      <div id="km-body" style="margin-top:10px"></div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button>${canX ? '<button type="button" class="btn ghost2" id="km-pack" disabled>⬇ Oylik to‘plam (Excel)</button><button type="button" class="btn ghost2" id="km-pdf" disabled>⬇ To‘plam PDF</button>' : ''}<button type="button" class="btn gold" id="km-print" disabled>🖨 Chop etish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  let M = null;
  const pOn = on => ['#km-pack', '#km-pdf'].forEach(x => { const b = $(x); if (b) b.disabled = !on; });
  const load = async () => {
    const month = $('#km-month').value;
    $('#km-body').innerHTML = '<div class="loading">Yuklanmoqda…</div>'; $('#km-print').disabled = true; pOn(false); M = null;
    try { M = await call('kassa_matrix', { p_desk: ST.desk, p_month: month }); }
    catch (e) { $('#km-body').innerHTML = ''; C.toast(errText(e), true); return; }
    const n = num(M.nDays), wk = []; for (let a = 1; a <= n; a += 7) wk.push([a, Math.min(a + 6, n)]);
    const sumW = (arr, a, b) => { let v = 0; for (let i = a - 1; i < b; i++) v += num(arr && arr[i]); return Math.round(v * 100) / 100; };
    // ekranda — «statiya | oy jami», haftalar bo'yicha taqsimot nom ostida (to'liq jadval — chop etishda va Excel'da)
    const amt = v => esc(som(v).replace(' so‘m', ''));
    const weeks = arr => wk.map(([a, b]) => [a, b, sumW(arr, a, b)]).filter(w => w[2]).map(([a, b, v]) => `${a}–${b}: ${amt(v)}`).join(' · ');
    const sec = (form, title, totLabel, dayArr, tot) => {
      const rs = (M.rows || []).filter(x => x.form === form);
      return `<tr><td colspan="2" style="font-weight:700;background:#eef3f1">${esc(title)}</td></tr>`
        + rs.map(x => `<tr><td data-label="Statiya" style="white-space:normal;overflow-wrap:anywhere">${esc(x.nameUz || x.articleId || '(statiyasiz)')}<div class="small muted">${esc(x.articleId || '')}${x.transfer ? ' · ichki o‘tkazma' : ''}</div><div class="small muted">${weeks(x.byDay)}</div></td>
            <td data-label="Oy jami" style="text-align:right;white-space:nowrap;vertical-align:top"><b>${amt(x.total)}</b></td></tr>`).join('')
        + `<tr style="font-weight:700"><td data-label="" style="white-space:normal">${esc(totLabel)}<div class="small muted" style="font-weight:400">${weeks(dayArr)}</div></td><td data-label="Oy jami" style="text-align:right;white-space:nowrap;vertical-align:top">${esc(som(tot))}</td></tr>`;
    };
    const exIn = num(M.in) - num(M.transferIn), exOut = num(M.out) - num(M.transferOut);
    $('#km-body').innerHTML = `<div class="small" id="km-sum" style="background:#eef3f1;border-radius:10px;padding:10px 12px">Oy boshi <b>${esc(som(M.opening))}</b> · kirim <b>${esc(som(M.in))}</b> · chiqim <b>${esc(som(M.out))}</b>${restartAdjTxt(M.restartAdj)} · oy oxiri <b>${esc(som(M.closing))}</b><br>Ichki o‘tkazmalarsiz (bank): kirim <b>${esc(som(exIn))}</b>, chiqim <b>${esc(som(exOut))}</b>${M.balanced === false ? ' · <b style="color:#B42318">qoldiqlar mos emas — Direktorga xabar bering</b>' : ''}</div>
      ${(M.rows || []).length ? `<div class="tablewrap" style="max-height:360px;overflow:auto;margin-top:8px"><table id="km-tbl"><thead><tr><th style="white-space:normal">Statiya · haftalar (kunlar)</th><th style="text-align:right">Oy jami</th></tr></thead>
        <tbody>${sec('KO1', 'Kirim', 'Jami kirim', M.dayIn, M.in)}${sec('KO2', 'Chiqim', 'Jami chiqim', M.dayOut, M.out)}</tbody></table></div>` : '<div class="empty" style="margin-top:8px">Bu oyda o‘tkazilgan order yo‘q.</div>'}`;
    $('#km-print').disabled = false; pOn(true);
  };
  $('#km-load').onclick = load; $('#km-month').onchange = load;
  $('#km-print').onclick = async () => {
    if (!M) return;
    try { const [pm, wm] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), loadRefs()]); C.printHTML(pm.matrixHtml(M, printCtx({}, M.desk && M.desk.isTest, null), wm)); }
    catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
  };
  const savePack = async fmt => {
    if (!M || (fmt !== 'pdf' && !xlsxOk())) return;
    try {
      const [pm, P] = await Promise.all([C.finMod('fin-print'), call('kassa_month_pack', { p_desk: ST.desk, p_month: M.month }), loadRefs()]);
      await saveSheets(fmt, pm.packSheets(P, printCtx({}, false, null)), `Kassa_${(P.desk && P.desk.id) || 'kassa'}_${P.month}${P.masked ? '-ismsiz' : ''}.xlsx`);
      C.toast(P.masked ? 'Saqlandi: ismsiz (ID bilan) — ismli nusxa faqat Direktorda' : 'Saqlandi: oylik kassa to‘plami');
    } catch (e) { fileErr(fmt, e); }
  };
  if (canX) { $('#km-pack').onclick = () => savePack(); $('#km-pdf').onclick = () => savePack('pdf'); }
  await load();
}
// ---------------------------------------------------------------- RP-22: haftalik ko'rsatkichlar (F1.25) — Direktor va 2-ro'yxat
//   Bir hafta uchun qatorlar (sof funksiya — sinovda ham ishlatiladi). EX-49 maqsadi — ≤ 2 % (reja, 4.4).
export function kpiRows(w, step) {
  w = w || {};
  const r = [], add = (key, label, level, value) => r.push({ key, label, level, value });
  const d = num(w.days), cl = num(w.closed), ao = w.accOverdue || {};
  add('days', 'Kassa kunlari', d ? 'ok' : 'info', d ? `${d} ta (yopilgan ${cl})` : 'yo‘q');
  add('onTime', 'O‘sha kuni yopilgan', !cl ? 'info' : num(w.onTime) === cl ? 'ok' : 'warn', cl ? `${num(w.onTime)} / ${cl}` : '–');
  add('unverified', 'Tekshirilmagan', num(w.unverified) ? 'warn' : 'ok', num(w.unverified) ? `${num(w.unverified)} ta` : 'yo‘q');
  // acc-6: kunni yopish va smena topshirishdagi farqlar birga (har sanash alohida); shundan smena topshirishdagilari soni
  add('diffs', 'Sanash farqi bo‘lgan kunlar', num(w.diffDays) ? (num(w.shortage) + num(w.surplus) < num(step) ? 'info' : 'warn') : 'ok',
    num(w.diffDays) ? `${num(w.diffDays)} ta` + (num(w.shortage) ? ` · kamomad ${som(w.shortage)}` : '') + (num(w.surplus) ? ` · ortiqcha ${som(w.surplus)}` : '')
      + (num(w.handoverDiffs) ? ` (smena topshirishda: ${num(w.handoverDiffs)} ta)` : '') : 'yo‘q');
  add('ex49', '«Boshqa xarajatlar» (EX-49) ulushi', w.ex49Share == null ? 'info' : num(w.ex49Share) > 2 ? 'warn' : 'ok',
    w.ex49Share == null ? 'naqd xarajat yo‘q' : `${String(w.ex49Share).replace('.', ',')}% (${som(w.ex49)} / ${som(w.exTotal)}; maqsad ≤ 2%)`);
  add('accOverdue', 'Muddati o‘tgan avans (hafta oxirida)', num(ao.n) ? 'warn' : 'ok', num(ao.n) ? `${num(ao.n)} ta · ${som(ao.sum)}` : 'yo‘q');
  add('reopened', 'Qayta ochilgan kunlar', num(w.reopened) ? 'warn' : 'ok', num(w.reopened) ? `${num(w.reopened)} ta` : 'yo‘q');
  add('voids', 'Bekor qilingan hujjatlar', num(w.voids) ? 'info' : 'ok', num(w.voids) ? `${num(w.voids)} ta` : 'yo‘q');
  return r;
}
async function openKpi() {
  $('#modal').innerHTML = `<div class="modal-h"><h3>Haftalik ko‘rsatkichlar (KPI)</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Kassa intizomi haftalar bo‘yicha (dushanba — yakshanba; joriy hafta — bugungacha): kun o‘sha kuni yopildimi, tekshirildimi, sanashda farq, «Boshqa xarajatlar» (EX-49) ulushi va hafta oxirida avans hisoboti muddati o‘tgan hisobdorlar. O‘tgan hafta — dushanba kungi Telegram hisobotida ham.</div>
      <div id="kk-body" style="margin-top:10px"><div class="loading">Yuklanmoqda…</div></div></div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  let K;
  try { K = await call('kassa_kpi', { p_desk: ST.desk, p_weeks: 8 }); }
  catch (e) { $('#kk-body').innerHTML = ''; C.toast(errText(e), true); return; }
  const dm = d => dmy(d).slice(0, 5);
  const tr = (w, i) => `<tr data-week="${esc(String(w.from))}"><td data-label="Hafta" style="vertical-align:top"><b>${esc(dm(w.from))}–${esc(dm(w.to))}</b>${i === 0 ? '<div class="small muted">joriy hafta</div>' : ''}</td>
    <td data-label="Ko‘rsatkichlar" style="white-space:normal">${kpiRows(w, stepOf(ST.ov && ST.ov.state)).map(x => `<div class="small" style="${x.level === 'warn' ? 'color:#B54708;font-weight:700' : ''}">${esc(x.label)}: ${esc(x.value)}</div>`).join('')}</td></tr>`;
  $('#kk-body').innerHTML = `<div class="tablewrap" style="max-height:420px;overflow:auto"><table id="kk-tbl"><thead><tr><th>Hafta</th><th style="white-space:normal">Ko‘rsatkichlar</th></tr></thead><tbody>${(K.weeks || []).map(tr).join('')}</tbody></table></div>`;
}
// «To'lov» oynasidan: naqd o'quv to'lovining kirim orderini chop etish (hujjat id bo'yicha).
export async function printDocById(ctx, docId) { C = ctx; await printDoc(docId); }

// ---------------------------------------------------------------- nazorat ro'yxati (RP-06)
// Server faktlarni beradi (kassa_checks) — baho va matn shu yerda. Daraja: bad — darhol hal qilinadi; warn — ko'rib chiqiladi;
//   info — ma'lumot; ok — joyida. Muddatli ko'rsatkichlar — oxirgi 30 kun.
const SERIES = { KO1: 'kirim orderlari', KO2: 'chiqim orderlari', ACT: 'dalolatnomalar', OFS: 'o‘zaro hisob dalolatnomalari', ADV: 'avans hisobotlari' };
const LVL = { bad: ['muhim', '#B42318', '#FDECEC'], warn: ['diqqat', '#B54708', '#FEF3E2'], info: ['ma’lumot', '#175CD3', '#E8F1FD'], ok: ['joyida', '#157347', '#E7F6EC'] };
export function controlRows(c) {
  c = c || {};
  const rows = [], add = (key, label, level, value, hint) => rows.push({ key, label, level, value, hint: hint || '' });
  const cnt = (v, unit) => `${num(v)} ${unit || 'ta'}`, days = a => (a || []).slice(0, 6).map(dmy).join(', ') + ((a || []).length > 6 ? ' …' : '');
  const gaps = c.gaps || [];
  add('gaps', 'Hujjat raqamlari uzluksizligi', gaps.length ? 'bad' : 'ok',
    gaps.length ? gaps.map(g => `${g.year}: ${(g.problems || []).map(x => SERIES[x.series] || x.series).join(', ')}`).join('; ') + ' — bo‘shliq yoki takror' : 'uzluksiz',
    'Hisoblagich = hujjatlar soni = eng katta raqam');
  add('staleOpenDay', 'Yopilmagan o‘tgan kun', c.staleOpenDay ? 'bad' : 'ok', c.staleOpenDay ? dmy(c.staleOpenDay) : 'yo‘q', 'Kecha yopilmaguncha bugun hujjat yozilmaydi');
  // g9 (g6 qoldig'i): qabul qilinmay qolgan smena topshirish — oldingi kassa kuniniki yoki 2 soatdan ko'p kutilmoqda (server: app.kassa_handover_stale)
  const sho = c.staleHandover;
  add('staleHandover', 'Qabul qilinmagan smena topshirish', sho ? 'warn' : 'ok',
    sho ? `${sho.fromName || '—'} → ${sho.toName || '—'}${num(sho.counted) || sho.counted === 0 ? `, sanalgan ${som(sho.counted)}` : ''}; ${dmy(tkDate(sho.createdAt))} ${hm(sho.createdAt)} dan kutilmoqda${sho.day ? ` (kassa kuni ${dmy(sho.day)})` : ''}` : 'yo‘q',
    'Qabul qilinguncha kassada hujjat yozilmaydi va kun yopilmaydi: qabul qiluvchi o‘z hisobidan qabul qilsin yoki topshirish bekor qilinsin (topshiruvchi, Direktor)');
  const uv = c.unverifiedDays || [];
  add('unverified', 'Tekshirilmagan (yopilgan) kunlar', uv.length > 3 ? 'bad' : uv.length ? 'warn' : 'ok', uv.length ? `${uv.length} ta: ${days(uv)}` : 'yo‘q', 'Qog‘oz varaq va orderlar olinib, «Tekshirish» bosiladi');
  // reliz 71: 500 so'mdan kam kamomadlar — ma'lumot; yig'ilib 500 so'mga yetsa (server bilan bir qoida, app.kassa_undecided) — ular ham muhim
  const sh = c.undecidedShortages || [], sq = num(c.cashStep), sumA = a => a.reduce((t, x) => t + num(x.amount), 0);
  const shS = sh.filter(x => isSmallDiff(x.amount, sq)), shHide = shS.length > 0 && sumA(shS) < sq, shB = shHide ? sh.filter(x => !isSmallDiff(x.amount, sq)) : sh;
  add('shortages', 'Qarori kutilayotgan kamomad', shB.length ? 'bad' : shHide ? 'info' : 'ok',
    [shB.length ? `${shB.length} ta · ${som(sumA(shB))}` : '', shHide ? `mayda (${som(sq)}dan kam): ${shS.length} ta · ${som(sumA(shS))}` : ''].filter(Boolean).join('; ') || 'yo‘q', 'Direktor qarori: xodim zimmasiga yoki hisobdan chiqarish');
  const df = c.diffs30 || [], dfBig = df.some(x => [x.diff].concat(x.handover || []).some(v => num(v) && !isSmallDiff(v, sq)));
  add('diffs', 'Sanash farqlari', df.length ? (dfBig ? 'warn' : 'info') : 'ok', df.length ? df.slice(0, 6).map(x => `${dmy(x.day)}: ${diffText(x.diff, x.handover)}`).join('; ') + (df.length > 6 ? ' …' : '') : 'yo‘q',
    'Kunni yopish va smena topshirishdagi kamomad / ortiqcha (har sanash alohida)');   // acc-6
  add('voids', 'Bekor qilingan hujjatlar', num(c.voids30) ? 'info' : 'ok', num(c.voids30) ? cnt(c.voids30) : 'yo‘q', 'Sababi har hujjatda yozilgan; raqami saqlanadi');
  add('reopens', 'Kunni qayta ochishlar', num(c.reopens30) ? 'warn' : 'ok', num(c.reopens30) ? cnt(c.reopens30, 'marta') : 'yo‘q', 'Faqat Direktor, sabab bilan');
  add('waiting', 'Tasdiq kutayotgan so‘rovlar', num(c.waitingApproval) ? 'info' : 'ok', num(c.waitingApproval) ? cnt(c.waitingApproval) : 'yo‘q', 'Chiqim faqat tasdiqdan keyin beriladi');
  add('unpaid', 'Tasdiqlangan, pul hali berilmagan', num(c.approvedUnpaid) ? 'info' : 'ok', num(c.approvedUnpaid) ? cnt(c.approvedUnpaid) : 'yo‘q', '');
  add('staleRefunds', 'Kechikkan qaytarishlar', num(c.staleRefunds) ? 'bad' : 'ok', num(c.staleRefunds) ? cnt(c.staleRefunds) : 'yo‘q', 'Direktor tasdiqlagan qaytarish 1 kundan ortiq berilmagan');
  add('fiscal', 'Fiskal cheksiz kirimlar', num(c.fiscalExempt30) ? 'warn' : 'ok', num(c.fiscalExempt30) ? cnt(c.fiscalExempt30) : 'yo‘q', 'Direktor istisnosi bilan o‘tkazilgan');
  if (!c.isTest) {
    const zr = c.zreport || [], zOff = zOffText(c.zCheck);
    add('zreport', 'Onlayn kassa Z-hisoboti', zr.length ? 'bad' : zOff ? 'info' : 'ok',
      zr.length ? zr.slice(0, 6).map(x => `${dmy(x.day)}: ${zText(Object.assign({ applies: true, needed: true, ok: false }, x))}`).join('; ') + (zr.length > 6 ? ' …' : '') : zOff ? 'tekshiruv ' + zOff : 'tekshirilmagan kunlarda mos',
      zOff ? 'Kunni yopish va tekshirishda Z-hisobot so‘ralmaydi, tizim bilan solishtirilmaydi. Direktor «Kassa sozlamalari»da qayta yoqadi' : 'Kun yopishda Z dagi naqd va karta sotuvi kiritiladi; tizim fiskal chekli kirim orderlari va terminal to‘lovlari bilan solishtiradi. Farq bo‘lsa — buxgalter izoh bilan tekshiradi');
    // crit-4: Z-hisobot kun yopilgandan keyin kiritilgan / tuzatilgan kunlar (kim, necha marta) — kunni o'sha xodim tekshira olmaydi
    const zc = c.zChanged30 || [];
    add('zChanged', 'Z-hisobot kun yopilgandan keyin o‘zgartirilgan', zc.length ? 'warn' : 'ok',
      zc.length ? zc.slice(0, 6).map(x => `${dmy(x.day)}: ${num(x.n)} marta, oxirgisi — ${x.byName || '—'}${x.status === 'verified' ? ' (tekshirilgan)' : ''}`).join('; ') + (zc.length > 6 ? ' …' : '') : 'yo‘q',
      'Yopilgandan keyin kiritilgan yoki tuzatilgan Z qog‘ozdagi Z bilan solishtiriladi (farqni yashirish mumkin); kunni Z ni o‘zgartirgan xodim tekshira olmaydi');
  }
  const oc = c.orgCash30 || {};
  add('orgCash', 'Yuridik shaxslarga kassadan naqd to‘lov', num(oc.count) ? 'warn' : 'ok', num(oc.count) ? `${cnt(oc.count)} · ${som(oc.sum)}` : 'yo‘q',
    'Yetkazib beruvchi / tashkilot bilan hisob-kitob asosan bankdan; kassadan berilganlari — Direktor tasdig‘i bilan, buxgalter ko‘rib chiqadi');
  // sec-3: kontragent turi o'zgarishlari (30 kun; kim, qachon, eski → yangi) va turi tasdiqlanmagan «jismoniy shaxs» / «boshqa» lar —
  //   «acts»: buxgalter / Direktor sahifada «✓ Tasdiqlash» tugmasi bilan tasdiqlaydi; g9 (g5 qoldig'i): turni kim tasdiqlagani (ism)
  const ck = c.cpKinds30 || [], cu = c.cpUnconfirmed || [], kd = k => k ? (CP_KIND[k] || k) : 'yangi';
  add('cpKinds', 'Kontragent turi', ck.length || cu.length ? 'info' : 'ok',
    [ck.length ? ck.slice(0, 6).map(x => `${x.name || '—'}: ${kd(x.from)} → ${kd(x.to)} (${x.byName || 'tizim'}, ${dmy(tkDate(x.at))}${!x.confirmed && (x.to === 'person' || x.to === 'other') ? ', tasdiqlanmagan' : ''}${x.confirmed && x.confirmedByName ? `, tasdiqladi: ${x.confirmedByName}` : ''})`).join('; ') + (ck.length > 6 ? ' …' : '') : '',
     cu.length ? `turi tasdiqlanmagan: ${cnt(cu.length)} — ${cu.slice(0, 6).map(x => x.name).join(', ')}${cu.length > 6 ? ' …' : ''}` : ''].filter(Boolean).join('; ') || 'yo‘q',
    '«Jismoniy shaxs» / «Boshqa» turini buxgalter yoki Direktor tasdiqlaydi; tasdiqlanguncha kontragent yuridik shaxs hisoblanadi (kassadan naqd to‘lovga Direktor tasdig‘i)');
  rows[rows.length - 1].acts = cu.map(x => ({ id: x.id, kind: x.kind, name: x.name }));
  add('other', '«Boshqa» tomonli hujjatlar', num(c.otherParties30) ? 'info' : 'ok', num(c.otherParties30) ? cnt(c.otherParties30) : 'yo‘q', 'Imkon bo‘lsa kontragent ma’lumotnomasidan tanlanadi');
  const lateTxt = [num(c.late30) ? `kech yozilgan hujjat: ${cnt(c.late30)}` : '', num(c.pendingDays30) ? `oflayn yozuv bilan yopilgan kun: ${cnt(c.pendingDays30)}` : ''].filter(Boolean).join('; ');
  add('late', 'Oflayn va kech kiritilgan yozuvlar', lateTxt ? 'info' : 'ok', lateTxt || 'yo‘q', 'Pul olingan kun yopilgani uchun keyingi kunga yozilgan');
  // state-2, crit-3: kunni yopishda e'lon qilingan, hali bog'lanmagan yozuvlar — qurilma navbati yozuvi 2 kundan (48 soat) beri kelmagan;
  //   «Q» blankalari — kun tekshirilguncha
  const po = c.pendingOpen || [];
  add('pending', 'Hali kelmagan «hali o‘tkazilmagan» yozuvlar', po.length ? 'warn' : 'ok',
    po.length ? po.slice(0, 6).map(x => `${dmy(x.day)}${x.status === 'verified' ? ' (tekshirilgan)' : ''}: ${pendingText(x)}`).join('; ') + (po.length > 6 ? ' …' : '') : 'yo‘q',
    'Kunni yopishda e’lon qilingan qurilma navbati yozuvining kech kirim orderi 2 kun (48 soat) ichida kelmagan — navbat yo‘qolgan, o‘chirilgan yoki yozuv o‘ylab topilgan bo‘lishi mumkin (kassir bilan aniqlang); «Q» blankalari — yozuvlar «Q» raqami bilan kiritilib, kun izoh bilan tekshirilguncha');
  add('reissues', 'Asl nusxani qayta chop etish', num(c.reissues30) ? 'warn' : 'ok', num(c.reissues30) ? cnt(c.reissues30, 'marta') : 'yo‘q', '«Avvalgisi qog‘ozga chiqmadi» deb qayta chiqarilgan (2026-yil dekabrgacha bo‘lgan tartib; endi asl nusxa 3 kun, keyin «NUSXA»)');
  // Sh-8 B15: bankka topshirish kunlari (server 16-reliz va undan keyin) — o'tkazib yuborilgan kunlar (kun oxirida qoldiriladigandan ko'p pul,
  //   «Bankka topshirish» orderi yo'q)
  if (c.deposit) { const dm = c.depositMissed30 || [], dd = c.deposit.days || [];
    add('deposit', 'Bankka topshirish (inkassatsiya)', !dd.length ? 'info' : dm.length ? 'warn' : 'ok',
      !dd.length ? 'jadval belgilanmagan' : dm.length ? `${dm.length} ta kun topshirilmagan: ${days(dm)}` : `${depositDaysText(dd)} — o‘z vaqtida`,
      'Jadvaldagi kunda kun oxiridagi qoldiq (maydalikdan ortig‘i) bankka topshiriladi; jadval va kassa limiti — «⚙ Sozlamalar» (limit bank bilan kelishiladi)'); }
  add('gateOff', 'Vedomost tasdig‘isiz naqd maosh', num(c.salaryGateOff30) ? 'warn' : 'ok', num(c.salaryGateOff30) ? cnt(c.salaryGateOff30) : 'yo‘q', 'Direktor ruxsati bilan berilgan');
  // F2.13: qayta tasnif dalolatnomalari (server 15-reliz va undan keyin) — Direktor qarorini kutayotganlar; 30 kunda tasdiqlanganlari (ma'lumot)
  if (c.fixPending != null) add('fixPending', 'Qaror kutayotgan qayta tasnif (QT) so‘rovlari', num(c.fixPending) ? 'warn' : 'ok', num(c.fixPending) ? cnt(c.fixPending) : 'yo‘q',
    'Direktor «QT» ro‘yxatida yoki «Tasdiqlash» bo‘limida tasdiqlaydi yoki rad etadi');
  if (num(c.fixes30)) add('fixes30', 'Qayta tasniflangan orderlar', 'info', cnt(c.fixes30), 'Statiya, oluvchi yoki asos dalolatnoma bilan tuzatilgan — statiya matritsasi, kontragent ko‘chirmasi va «Buxgalteriya» tuzatilgan holatni ko‘rsatadi');
  // F2.8 (INV-16; server 18-reliz va undan keyin): oxirgi 3 ta tugagan oyda oxirgi kassa kuni komissiya inventarizatsiyasisiz yopilgan oylar
  if (c.invMissing && !c.isTest) { const im = c.invMissing;
    add('inv', 'Oylik komissiya inventarizatsiyasi (INV-16)', im.length ? 'warn' : 'ok',
      im.length ? im.map(x => `${MONTHS_UZ[+String(x.month).slice(5, 7) - 1] || x.month} ${String(x.month).slice(0, 4)}: oxirgi kun ${dmy(x.lastDay)} oddiy yopilgan`).join('; ') : 'kamchilik yo‘q',
      'Har oyning oxirgi ish kuni kun komissiya ishtirokida sanab yopiladi («Kunni yopish» → «Oylik komissiya inventarizatsiyasi»). O‘tkazilmagan bo‘lsa — Direktor oxirgi kunni qayta ochadi (tekshirilmagan bo‘lsa) va kun komissiya bilan qayta yopiladi'); }
  const ub = c.unprintedBooks30 || [];
  add('unprinted', 'Kassa kitobi varag‘i chop etilmagan kunlar', ub.length ? 'warn' : 'ok', ub.length ? `${ub.length} ta: ${days(ub)}` : 'yo‘q', 'KO-4 ikki nusxada chop etilib imzolanadi');
  const lim = c.limit || {};
  add('limit', 'Kassa limiti', !lim.set ? 'info' : lim.exceeded ? 'warn' : num(lim.days30) ? 'info' : 'ok',
    !lim.set ? 'belgilanmagan' : lim.exceeded ? `qoldiq ${som(lim.balance)} — limit ${som(lim.cashLimit)}dan oshgan` : `limit ${som(lim.cashLimit)}` + (num(lim.days30) ? ` · ${cnt(lim.days30, 'kun')} limitdan oshib yopilgan` : ' — oshmagan'),
    'Ortiqchasi bankka topshiriladi');
  const rc = c.reconcile || {};
  if (!c.isTest) {
    if (!rc.live) add('reconcile', 'Moslik: kassa hujjatlari ↔ pul yozuvlari', 'info', 'kassa hali ishga tushirilmagan', 'Ishga tushgan kundan har kuni tekshiriladi');
    else {
      const p1 = rc.p1 || {}, p4 = rc.p4 || {}, p5 = rc.p5 || {}, p8 = rc.p8 || {};
      const bad = [num(p1.pay) ? `kirim orderisiz naqd o‘quv to‘lovi: ${cnt(p1.pay)} (${som(p1.paySum)})` : '', num(p1.doc) ? `to‘lov yozuvisiz kirim orderi: ${cnt(p1.doc)}` : '',
        num(p4.row) ? `chiqim orderisiz naqd xarajat: ${cnt(p4.row)}` : '', num(p4.doc) ? `«Buxgalteriya»ga ko‘chmagan xarajat orderi: ${cnt(p4.doc)}` : '',
        num(p5.row) ? `chiqim orderisiz naqd maosh / avans: ${cnt(p5.row)}` : '', num(p5.doc) ? `yozuvsiz maosh / avans orderi: ${cnt(p5.doc)}` : '',
        num(p5.ofs) ? `o‘zaro hisob (dalolatnoma ↔ maosh ↔ o‘quv to‘lovi) mos emas: ${cnt(p5.ofs)}` : '',
        num(p5.ret) ? `xodim qaytargan pul (kirim orderi ↔ avans / maosh yozuvi) mos emas: ${cnt(p5.ret)}` : '',
        num(p4.adv) ? `avans hisoboti ↔ «Buxgalteriya» xarajatlari mos emas: ${cnt(p4.adv)}` : '',
        num(p8.row) ? `chiqim orderisiz naqd qaytarish: ${cnt(p8.row)}` : '', num(p8.doc) ? `yozuvsiz qaytarish orderi: ${cnt(p8.doc)}` : ''].filter(Boolean);
      add('reconcile', 'Moslik: kassa hujjatlari ↔ pul yozuvlari', num(rc.total) ? 'bad' : 'ok', num(rc.total) ? bad.join('; ') : 'hammasi mos',
        'Naqd o‘quv to‘lovi, xarajat, maosh / avans, qaytarish — har biri o‘z orderi bilan; o‘zaro hisob va avans hisoboti — dalolatnomasi bilan');
    }
  }
  // manfiy qoldiq (qaytim yoki hisobot berilgan avansdan ko'p) — xato yozuv izi: yashirilmaydi, qizil (acc-3, state-5)
  const ac = c.accountable || [], acNeg = ac.filter(x => num(x.balance) < 0), acPos = ac.filter(x => num(x.balance) >= 0);
  add('accountable', 'Hisobdorlardagi pul', acNeg.length ? 'bad' : acPos.some(x => x.overdue) ? 'warn' : acPos.length ? 'info' : 'ok',
    ac.length ? acNeg.map(x => `${x.name || '—'}: ${som(x.balance)} — manfiy qoldiq (qaytim yoki hisobot berilgan avansdan ko‘p), tekshiring`)
      .concat(acPos.map(x => `${x.name || '—'}: ${som(x.balance)} (${dmy(x.since)} dan, ${num(x.workDays)} ish kuni${x.overdue ? ' — muddati o‘tgan' : ''})`)).join('; ') : 'yo‘q',
    'Berilgan − naqd qaytarilgan − avans hisobotlari («Avans hisoboti» tugmasi); hisobot muddati — 3 ish kuni');
  // F2.6 (server 24+): hisobdorlarga qarzimiz (6970) — tasdiqlangan avans hisobotidagi ortiqcha sarf, hali berilmagan; manfiy — qoplangani ko'p
  if (Array.isArray(c.accDue)) { const ad = c.accDue, adNeg = ad.filter(x => num(x.due) < 0);
    add('accDue', 'Hisobdorlarga qarzimiz (ortiqcha sarf)', adNeg.length ? 'bad' : ad.length ? 'warn' : 'ok',
      ad.length ? ad.map(x => `${x.name || '—'}: ${som(x.due)}${num(x.due) < 0 ? ' — qoplangani ortiqcha sarfdan ko‘p, tekshiring' : ''}`).join('; ') : 'yo‘q',
      'Tasdiqlangan avans hisobotidagi ortiqcha sarf (hisobdor o‘z pulidan sarflagani, Kt 6970) — kassadan «Ortiqcha sarfni qoplash» chiqim orderi bilan beriladi'); }
  // xodimlar zimmasidagi kamomad (4730, acc-4): Direktor qarori − kassaga qoplangani; xodim kartasiga bog'lanmagan kassir qarori — alohida belgi
  const dm = c.damage || [], dmNeg = dm.filter(x => num(x.balance) < 0);
  add('damage', 'Xodimlar zimmasidagi kamomad', dmNeg.length ? 'bad' : dm.length ? 'info' : 'ok',
    dm.length ? dm.map(x => `${x.name || '—'}: ${som(x.balance)}${num(x.balance) < 0 ? ' — qoplangani qarordan ko‘p, tekshiring' : ` (${dmy(x.since)} dan${num(x.repaid) ? `, qoplangan ${som(x.repaid)}` : ''})`}${x.linked === false ? ' — xodim kartasiga bog‘lanmagan' : ''}`).join('; ') : 'yo‘q',
    'Direktor qarori bilan xodim zimmasiga yozilgan kamomad: kassaga «Kamomadni qoplash (xodim)» kirim orderi bilan qoplanadi yoki buxgalter ish haqidan ushlaydi');
  // sec-4: xodim kartasiga bog'lanmagan kassa hisoblari — ism foydalanuvchining o'zi yozgani (o'zgartira oladi), kamomad qarorida standart javobgar yo'q
  const ul = c.unlinkedUsers || [], RL = { treasurer: 'g‘aznachi', finance_mgr: 'moliya menejeri', accountant: 'buxgalter', kassir: 'kassir' };
  add('unlinked', 'Xodim kartasiga bog‘lanmagan kassa hisoblari', ul.length ? 'warn' : 'ok',
    ul.length ? ul.map(x => `${x.name || x.uid} (${[RL[x.role] || x.role, x.kassir && x.role !== 'kassir' ? 'kassir' : ''].filter(Boolean).join(' + ')})`).join(', ') : 'yo‘q',
    'Kassa hujjatlaridagi ism xodim kartasidan (HR) olinadi; bog‘lanmagan hisobda — foydalanuvchi o‘zi yozgan ism. Direktor «Foydalanuvchilar» → «Tahrirlash»da hisobni HR yozuviga bog‘laydi');
  const ho = c.handover || {};
  add('handover', 'Rahbar / ta’sischiga berilgan pul', num(ho.earlierCount) ? 'warn' : num(ho.monthCount) ? 'info' : 'ok',
    [num(ho.monthCount) ? `shu oyda: ${cnt(ho.monthCount)} · ${som(ho.monthSum)}` : '', num(ho.earlierCount) ? `oldingi oylarda: ${cnt(ho.earlierCount)} · ${som(ho.earlierSum)} — tasniflanganini tekshiring` : ''].filter(Boolean).join('; ') || 'yo‘q',
    'Buxgalter shu oy ichida tasniflaydi (dividend, ish haqi …) — xarajat emas');
  if (!c.isTest) {
    // crit-1: ishga tushish kunidan oldingi sana bilan, keyin kiritilgan kassa hujjatisiz naqd yozuvlar (Direktor — kech kelgan qog'oz)
    //   chegara — kassa BIRINCHI ishga tushgan kun (g4v-3: qayta ishga tushirilgandan keyin ham); to'xtatilgan davr sanalari — pastdagi qatorda,
    //   kassa ishlagan kunlarniki — «Moslik» qatorida
    const pl = c.preLive || {}, pli = pl.items || [];
    add('preLive', 'Kassa ishga tushishidan oldingi naqd yozuvlar (keyin kiritilgan)', pli.length ? 'info' : 'ok',
      pli.length ? pli.map(x => `${CASH_KIND[x.kind] || x.kind}: ${cnt(x.n)} · ${som(x.sum)}`).join('; ') : 'yo‘q',
      `Sanasi kassa birinchi ishga tushgan kundan${pl.goLive ? ' (' + dmy(pl.goLive) + ')' : ''} oldin, kassa hujjatisiz — boshlang‘ich qoldiq sanashi bilan solishtiriladi (o‘sha pul sanashga kirgan bo‘lishi va bugungi sana bilan ikkinchi marta kiritilmagan bo‘lishi kerak)`
      + ((c.restarts || []).length ? '; to‘xtatilgan davr sanalari — «Kassani to‘xtatish va qayta ishga tushirish» qatorida' : ''));
    // ishga-tushirish §9: to'xtatilgan kassa; qayta ishga tushirishlar — farq dalolatnomasi va to'xtatilgan davrdagi kassa hujjatisiz naqd harakat
    //   (sanasi shu davrda — rows; shu davrda orqa sana bilan kiritilgan — backdated); izohlanmagan farq bo'lsa — sariq
    const pz = c.paused, rsl = c.restarts || [], rowTxt = (o, t) => `${t}: kirim ${som((o || {}).in)}, chiqim ${som((o || {}).out)} (${cnt((o || {}).n)})`;
    add('restart', 'Kassani to‘xtatish va qayta ishga tushirish', pz || rsl.some(r => num(r.unexplained)) ? 'warn' : rsl.length ? 'info' : 'ok',
      [pz ? `kassa to‘xtatilgan: ${dmy(pz.day)} dan (oxirgi kassa kuni ${dmy(pz.lastDay)}) — naqd pul kassa hujjatisiz yozilmoqda` : '']
        .concat(rsl.map(r => `${dmy(r.startDay)} dan qayta ishga tushirildi${r.started ? '' : ' (hali boshlanmagan)'}: tizimda ${som(r.prevClosing)}, sanaldi ${som(r.counted)}, farq ${sgnSom(r.delta)}${r.docNo ? ' (D-' + r.docNo + ')' : ''}`
          + `; ${rowTxt(r.rows, 'to‘xtatilgan davrdagi kassa hujjatisiz naqd')}`
          + (num((r.backdated || {}).n) ? `; ${rowTxt(r.backdated, 'shu davrda orqa sana bilan kiritilgan')}` : '')
          + (num(r.unexplained) ? `; izohlanmagan farq ${sgnSom(r.unexplained)} — «Q» jurnali bilan tekshiring` : '')))
        .filter(Boolean).join('; ') || 'yo‘q',
      'To‘xtatilgan davrda naqd pul kassa hujjatisiz yoziladi; qayta ishga tushirishda sanalgan summa bilan oxirgi qoldiq farqi texnik dalolatnoma (0000) — buxgalter uni shu davrdagi kirim − chiqim bilan solishtiradi (izohlanmagan farq qolmasligi kerak: aks holda u kamomad yoki ortiqcha)');
  }
  // F2.9: pul jadvallariga to'g'ridan-to'g'ri yozuvlar detektori — faqat Direktorga (server c.direct beradi; boshqalarga null)
  if (c.direct) {
    //   yozuv bor — «diqqat»; 7 kun toza va qulf o'chiq — «ma'lumot» (yopish mumkin); qolgani (detektor yangi yoki qulf yoqiq) — joyida
    const dn = num(c.direct.n7), on = c.direct.mode === 'enforce', can = !on && !dn && c.direct.canEnforce === true;
    add('direct', 'To‘g‘ridan-to‘g‘ri yozuvlar (pul jadvallari)', dn ? 'warn' : can ? 'info' : 'ok',
      dn ? `oxirgi 7 kunda ${cnt(dn)} — ro‘yxati «⚙ Sozlamalar»da` : on ? 'yopilgan (qulf yoqiq)'
        : `oxirgi 7 kunda yo‘q · detektor ${c.direct.since ? dmy(c.direct.since) + ' dan' : 'ishlayapti'}${can ? ' — «⚙ Sozlamalar»da yopish mumkin' : ''}`,
      'Sahifa yoki server to‘lov, faktura to‘lovi, avans yoki hujjatsiz xarajatni tizim funksiyasini chetlab yozsa — qayd qilinadi; 7 kun yozuvsiz o‘tgach Direktor «⚙ Sozlamalar»da yopadi');
  }
  return rows;
}
const CASH_KIND = { tuition: 'o‘quv to‘lovi', expense: 'xarajat', salary: 'maosh', advance: 'avans', refund: 'qaytarish' };
function controlHtml(c, stale) {   // stale — oldingi yuklashdagi ma'lumot (yangisi kelguncha ko'rsatiladi)
  const rows = controlRows(c), ord = { bad: 0, warn: 1, info: 2, ok: 3 };
  const att = rows.filter(r => r.level === 'bad' || r.level === 'warn'), rest = rows.filter(r => r.level === 'info'), ok = rows.filter(r => r.level === 'ok');
  // kontragent turini tasdiqlash (sec-3) — buxgalter va Direktor (kassa_state → me.kindConfirm); server ham tekshiradi
  const acts = r => (r.acts || []).length && me().kindConfirm ? `<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:6px">${r.acts.map(a => `<button type="button" class="btn sm" data-cpok="${esc(a.id)}" data-cpkind="${esc(a.kind)}" data-cpname="${esc(a.name)}" title="Turini tasdiqlash: ${esc(CP_KIND[a.kind] || a.kind)}">✓ ${esc(a.name)} — ${esc(CP_KIND[a.kind] || a.kind)}</button>`).join('')}</div>` : '';
  const tr = r => `<tr data-ctl="${esc(r.key)}" data-level="${esc(r.level)}"><td data-label="Tekshiruv"><div><b>${esc(r.label)}</b>${r.hint ? `<div class="small muted cell-hint" title="${esc(r.hint)}">${esc(r.hint)}</div>` : ''}</div></td>
    <td data-label="Holat">${chip(LVL[r.level][0], LVL[r.level][1], LVL[r.level][2])}</td><td data-label="Natija">${esc(r.value)}${acts(r)}</td></tr>`;
  const tbl = xs => `<div class="tablewrap"><table class="tbl-checks"><thead><tr><th>Tekshiruv</th><th>Holat</th><th>Natija</th></tr></thead><tbody>${xs.slice().sort((a, b) => ord[a.level] - ord[b.level]).map(tr).join('')}</tbody></table></div>`;
  const nBad = att.filter(r => r.level === 'bad').length;
  const head = att.length ? chip(`E’tibor talab qiladi: ${att.length} ta`, nBad ? '#B42318' : '#B54708', nBad ? '#FDECEC' : '#FEF3E2') : chip('Hammasi joyida', '#157347', '#E7F6EC');
  return `<div class="card" style="padding:14px 18px;margin-bottom:14px" id="ks-ctl-card"${stale ? ' data-stale="1"' : ''}><div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><b>Nazorat ro‘yxati</b>${head}</div>
    <div class="small muted" style="margin:2px 0 8px">Moliya menejeri va buxgalter har kuni ko‘rib chiqadi. Muddatli ko‘rsatkichlar — oxirgi 30 kun${c && c.isTest ? ' · SINOV kassasi' : ''}.</div>
    ${att.length || rest.length ? tbl(att.concat(rest)) : ''}
    <details style="margin-top:${att.length || rest.length ? 10 : 0}px"><summary class="small" style="cursor:pointer;font-weight:700">Joyida bo‘lgan tekshiruvlar (${ok.length} ta)</summary><div style="margin-top:6px">${ok.length ? tbl(ok) : '<div class="small muted">—</div>'}</div></details></div>`;
}

// ---------------------------------------------------------------- kun varag'i: hujjatlar, sanashlar, jurnal (tekshiruvchi uchun)
const CNT_LBL = { close: 'Kun yopish sanashi', handover: 'Smena topshirish-qabul', opening: 'Boshlang‘ich qoldiq', monthly: 'Oylik komissiya inventarizatsiyasi (INV-16)', yearly: 'Yillik komissiya inventarizatsiyasi (INV-16)', surprise: 'To‘satdan sanash' };
const cntLabel = c => c.kind === 'handover' && c.molChange ? 'Moddiy javobgar almashganda inventarizatsiya (INV-16)' : (CNT_LBL[c.kind] || c.kind);
const EV_LBL = { open: 'Kun ochildi', close: 'Kun yopildi', verify: 'Tekshirildi', reopen: 'Qayta ochildi', handover: 'Smena topshirildi', opening: 'Boshlang‘ich qoldiq', decision: 'Kamomad qarori', zreport: 'Z-hisobot',
  resplit: 'Qaytarish hisobvarag‘i (4010 / 6310) qayta aniqlandi' };
// smena topshirish bosqichlari (state-6; eski yozuvda bosqich yo'q — bir bosqichli topshirish)
const HO_STEP = { pending: 'Smena topshirish yozildi (qabul kutilmoqda)', accept: 'Smena qabul qilindi', cancel: 'Smena topshirish bekor qilindi', reject: 'Smena qabul qilinmadi (rad etildi)' };
const HO_ST = { pending: 'qabul kutilmoqda', accepted: 'qabul qilingan', cancelled: 'bekor qilingan' };
async function openDayView(day) {
  $('#modal').innerHTML = `<div class="modal-h"><h3>Kassa kuni — ${esc(dmy(day))}</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal;
  let book;
  try { book = await call('kassa_day_book', { p_desk: ST.desk, p_day: day }); } catch (e) { C.toast(errText(e), true); C.closeModal(); return; }
  if (!book || !book.day) { C.toast('Bu kunda kassa varag‘i yo‘q', true); C.closeModal(); return; }
  const d = book.day, closed = d.status !== 'open', nm = uid => (uid && book.names && book.names[uid]) || (uid ? '…' : '—');
  const docs = book.docs || [];
  const rows = docs.map(x => { const isIn = x.form === 'KO1', v = x.status === 'void';
    return `<tr${v ? ' style="opacity:.55"' : ''}><td data-label="№"><b>${isIn ? 'K' : 'Ch'}-${esc(String(x.no))}</b><div class="small muted">${esc(hm(x.postedAt))}</div></td>
      <td data-label="Operatsiya">${esc(opName(x.op))}<div class="small muted">${esc(x.partyName || '')}</div>${fixCell(x, me(), String((ST.ov && ST.ov.state && ST.ov.state.today) || ''))}</td>
      <td data-label="Kirim" style="text-align:right;white-space:nowrap">${isIn ? (v ? '<s>' + esc(som(x.amount)) + '</s>' : esc(som(x.amount))) : ''}</td>
      <td data-label="Chiqim" style="text-align:right;white-space:nowrap">${!isIn ? (v ? '<s>' + esc(som(x.amount)) + '</s>' : esc(som(x.amount))) : ''}</td>
      <td data-label="Holat">${v ? stChip('void') : '<span class="small muted">' + (x.isSystem ? 'tizim' : esc(x.postedByName || nm(x.postedBy))) + '</span>'}${num(x.prints) ? `<div class="small muted">chop etilgan: ${esc(String(x.prints))}</div>` : ''}</td>
      <td data-label="" style="white-space:nowrap"><button class="btn sm" data-dprint="${esc(x.id)}" title="Orderni chop etish">🖨</button>${psheetBtn(x, ST.ov && ST.ov.state)}</td></tr>`; }).join('');
  // sanashlar: ismlar — sanash paytidagi (sec-4); kassa egasi va sanagan xodim alohida (sec-2); smenada — topshirdi → qabul qildi
  const cn = (c, u) => (u && c.names && c.names[u]) || nm(u);
  const cnts = (book.counts || []).map(c => `<div style="display:flex;justify-content:space-between;gap:8px;align-items:center;padding:6px 0;border-bottom:1px solid var(--border-2)">
      <div class="small"><b>${esc(cntLabel(c))}</b> · ${esc(hm(c.at))} · sanalgan ${esc(som(c.counted))}${num(c.diff) ? ` · <span style="color:${num(c.diff) < 0 ? '#B42318' : '#B54708'};font-weight:700">farq ${num(c.diff) > 0 ? '+' : ''}${esc(som(c.diff))}</span>` : ' · farq yo‘q'}<div class="muted">${c.kind === 'handover'
        ? esc(cn(c, c.fromUid || c.byUid)) + (c.toUid ? ' → ' + esc(cn(c, c.toUid)) : '') + (c.byUid && c.fromUid && c.byUid !== c.fromUid ? ' · sanadi: ' + esc(cn(c, c.byUid)) : '')
        : esc(cn(c, c.byUid)) + (c.cashierUid && c.cashierUid !== c.byUid ? ' · kassa egasi: ' + esc(cn(c, c.cashierUid)) + ' (kassir o‘rniga)' : '')}</div></div>
      <button class="btn sm" data-cprint="${esc(c.id)}">🖨 Dalolatnoma</button></div>`).join('');
  // qabul qilinmagan (kutilayotgan, bekor qilingan / rad etilgan) smena topshirishlar — dalolatnomasiz, ma'lumot uchun
  const hos = (book.handovers || []).filter(h => h.status !== 'accepted').map(h => { const hn = u => (u && h.names && h.names[u]) || nm(u);
    return `<div class="small muted" style="padding:4px 0">Smena topshirish · ${esc(hm(h.createdAt))} · ${esc(h.fromUid ? hn(h.fromUid) : '—')} → ${esc(hn(h.toUid))} · sanalgan ${esc(som(h.counted))} · ${esc(HO_ST[h.status] || h.status)}${h.cancelReason ? ' — ' + esc(h.cancelReason) : ''}</div>`; }).join('');
  const evs = (book.events || []).map(e => `<div class="small muted">${esc(hm(e.at))} · ${esc((e.kind === 'handover' && HO_STEP[(e.data || {}).step]) || EV_LBL[e.kind] || e.kind)} · ${esc(nm(e.byUid))}${e.reason ? ' — ' + esc(e.reason) : ''}</div>`).join('');
  // «kimdan / kimga qancha» — tomon KALITI bo'yicha (server guruhlaydi); tizim hujjati (sanash farqi) — alohida qator
  const PT = { student: 'o‘quvchi', employee: 'xodim', counterparty: 'kontragent', bank: 'bank', founder: 'ta’sischi', other: 'boshqa', system: 'tizim', none: '' };
  const pName = x => x.partyType === 'system' ? (x.ops || []).map(opName).join(', ') : (x.name || '—');
  const partyTbl = (form, who) => { const xs = (book.byParty || []).filter(x => x.form === form); if (!xs.length) return '';
    return `<div class="small" style="font-weight:700;margin:8px 0 4px">${who} — ${esc(som(xs.reduce((a, x) => a + num(x.amount), 0)))}</div><div class="tablewrap"><table data-party="${form}"><thead><tr><th>${who}</th><th>Turi</th><th style="text-align:right">Hujjat</th><th style="text-align:right">Summa</th></tr></thead><tbody>${xs.map(x => `<tr>
      <td data-label="${who}"><div>${esc(pName(x))}${x.partyType === 'student' && x.partyId ? ` <span class="small muted">${esc(x.partyId)}</span>` : ''}</div></td><td data-label="Turi"><span class="small muted">${esc(PT[x.partyType] || x.partyType || '')}</span></td>
      <td data-label="Hujjat" style="text-align:right">${esc(String(num(x.count)))}</td><td data-label="Summa" style="text-align:right;white-space:nowrap"><b>${esc(som(x.amount))}</b></td></tr>`).join('')}</tbody></table></div>`; };
  const tr = book.transfers || {};
  const trTxt = (num(tr.inCount) || num(tr.outCount)) ? `<div class="small muted" style="margin-top:6px">Ichki o‘tkazmalar (daromad ham, xarajat ham emas): bankdan olindi ${esc(som(tr.inAmount))} · bankka topshirildi ${esc(som(tr.outAmount))}</div>` : '';
  const who = partyTbl('KO1', 'Kimdan') + partyTbl('KO2', 'Kimga');
  // onlayn kassa Z-hisoboti (F1.26): kiritilgan raqamlar; yopilgan kunda — tizim bilan solishtirish
  const z = d.z || {}, zp = [];
  if (z.applies) {
    if (z.recorded && !z.missing) zp.push(`№ ${esc(z.no)} · naqd ${esc(som(z.cash))} · karta ${esc(som(z.card))}`);
    if (closed) { const zt = zText(z); if (zt) zp.push(esc(zt));
      if (z.recorded && !z.missing) zp.push(`tizimda: naqd ${esc(som(z.expCash))} (${esc(String(num(z.nCash)))} chek), karta ${esc(som(z.expCard))} (${esc(String(num(z.nCard)))} ta)`); }
    else if (z.missing) zp.push(esc(zText(z)));
  } else if (z.off && closed) {   // tekshiruv o'chirilgan kun: kiritilgan bo'lsa — raqamlari, lekin solishtirilmagan
    if (z.recorded && !z.missing) zp.push(`№ ${esc(z.no)} · naqd ${esc(som(z.cash))} · karta ${esc(som(z.card))}`);
    zp.push('tekshirilmagan (tekshiruv vaqtincha o‘chirilgan)');
  }
  const zLine = zp.length ? `<div class="small" id="kdv-z" style="margin-top:8px${closed && z.ok === false ? ';color:#B42318;font-weight:700' : ''}">Onlayn kassa Z-hisoboti: ${zp.join(' — ')}</div>` : '';
  $('#modal').innerHTML = `<div class="modal-h"><h3>Kassa kuni — ${esc(dmy(day))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px">${dayChip(d.status)} Kun boshi <b>${esc(som(d.opening))}</b> · kirim <b>${esc(som(closed ? d.receipts : d.receiptsLive))}</b> · chiqim <b>${esc(som(closed ? d.payouts : d.payoutsLive))}</b> · kun oxiri <b>${esc(som(closed ? d.closing : d.balance))}</b>${closed ? ` · sanalgan <b>${esc(som(d.counted))}</b>` : ''}${(d.handoverDiffs || []).filter(x => num(x)).length ? ` · smena topshirishda farq <b>${esc((d.handoverDiffs || []).filter(x => num(x)).map(sgnS).join(', '))}</b>` : ''}${closed && d.sheetFrom ? ` · varaq ${esc(String(d.sheetFrom))}${d.sheetTo > d.sheetFrom ? '–' + esc(String(d.sheetTo)) : ''}` : ''}</div>
      ${zLine}
      <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin:10px 0 6px"><b>Hujjatlar (${docs.length} ta)</b><span style="display:flex;gap:6px;flex-wrap:wrap"><button class="btn sm" id="kdv-report" title="Kunlik hisobot: kimdan / kimga qancha">🖨 Kunlik hisobot</button><button class="btn sm" id="kdv-book">🖨 Kassa kitobi varag‘i${closed ? '' : ' (qoralama)'}</button></span></div>
      ${docs.length ? `<div class="tablewrap"><table><thead><tr><th>№</th><th>Operatsiya / tomon</th><th style="text-align:right">Kirim</th><th style="text-align:right">Chiqim</th><th>Kim</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>` : '<div class="empty">Hujjat yo‘q.</div>'}
      ${who ? `<details style="margin-top:12px" open id="kdv-who"><summary class="small" style="cursor:pointer;font-weight:700">Kimdan / kimga qancha</summary>${who}${trTxt}</details>` : ''}
      ${cnts || hos ? `<div style="margin-top:12px"><b>Sanashlar</b>${cnts}${hos}</div>` : ''}
      ${evs ? `<details style="margin-top:12px"><summary class="small" style="cursor:pointer;font-weight:700">Kun jurnali</summary><div style="margin-top:6px">${evs}</div></details>` : ''}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const back = () => openDayView(day);
  $('#kdv-book').onclick = () => printBook(day);
  $('#kdv-report').onclick = () => printReport(day, book);
  $('#modal').querySelectorAll('[data-dprint]').forEach(b => b.onclick = () => printDoc(b.dataset.dprint));
  $('#modal').querySelectorAll('[data-psheet]').forEach(b => b.onclick = () => printPaySheet(b.dataset.psheet, Number(b.dataset.psyear) || null));
  $('#modal').querySelectorAll('[data-kfix]').forEach(b => b.onclick = () => openFixForm(b.dataset.kfix, back));
  $('#modal').querySelectorAll('[data-cprint]').forEach(b => b.onclick = () => printCount(book, b.dataset.cprint));
}

// ---------------------------------------------------------------- Sh-8 B15: bankka topshirish (inkassatsiya) jadvali
//   Buxgalter (2026-11-26): naqd pul har juma bankka topshiriladi; egasi qarori (2026-11-26): shu tartib standart, kassa limiti bank bilan
//   kelishiladi (Sozlamalar). Jadval kunlari — ISO hafta kunlari (1 — dushanba … 7 — yakshanba); server: kassa-day.sql app.kassa_deposit_cfg.
export const WEEKDAYS = [[1, 'Du'], [2, 'Se'], [3, 'Ch'], [4, 'Pa'], [5, 'Ju'], [6, 'Sh'], [7, 'Ya']];
const WD_LONG = { 1: 'dushanba', 2: 'seshanba', 3: 'chorshanba', 4: 'payshanba', 5: 'juma', 6: 'shanba', 7: 'yakshanba' };
export function depositDaysText(days) {   // [5] → «har juma»; [2, 5] → «har seshanba va juma»; [] → «jadval yo‘q»
  const xs = (days || []).map(Number).filter(d => WD_LONG[d]).sort((a, b) => a - b);
  if (!xs.length) return 'jadval yo‘q';
  if (xs.length === 7) return 'har kuni';
  if (xs.length === 5 && [1, 2, 3, 4, 5].every(d => xs.includes(d))) return 'har ish kuni';
  const n = xs.map(d => WD_LONG[d]);
  return 'har ' + (n.length === 1 ? n[0] : n.slice(0, -1).join(', ') + ' va ' + n[n.length - 1]);
}
// F2.9: detektor hisoboti (fin_guard_report) → «⚙ Sozlamalar» matni (HTML, qiymatlar ekranlangan). Guruh / manba / amal — o'zbekcha.
const DG_GRP = { payments: 'to‘lov yozuvi', invoices: 'faktura to‘lovi', credit: 'avans', expenses: 'xarajat (hujjatsiz)' };
const DG_VIA = { rest: 'sahifa', server: 'to‘lov serveri', rpc: 'bayroqsiz funksiya' };
const DG_OP = { INSERT: 'qo‘shildi', UPDATE: 'o‘zgardi', DELETE: 'o‘chirildi' };
export function guardHtml(r) {
  if (!r) return '';
  if (r.mode === 'enforce') return 'Yopilgan: bu jadvallarga sahifa va server faqat tizim funksiyalari orqali yozadi. Ochish (orqaga qaytarish) — belgini olib, saqlang.';
  const n7 = num(r.n7);
  const head = `Detektor ${r.since ? esc(dmy(r.since)) + ' dan' : ''} ishlayapti; oxirgi 7 kunda — ${n7 ? `<b>${n7} ta yozuv</b>` : 'yozuv yo‘q'}. `
    + (r.canEnforce ? 'Yopish mumkin (7 kun yozuvsiz).'
      : n7 ? 'Yopish uchun 7 kun yozuvsiz o‘tishi kerak — quyidagi manbalarni aniqlang (eski sahifa, qo‘lda yozuv, yangi funksiya).'
        : `Yopish mumkin: ${r.enforceFrom ? esc(dmy(r.enforceFrom)) + ' dan' : '7 kundan keyin'}.`);
  const rec = (r.recent || []).slice(0, 10).map(x => `<li>${esc(dmy(tkDate(x.at)))} ${esc(hm(x.at))} — ${esc(DG_GRP[x.grp] || x.grp)} ${esc(DG_OP[x.op] || x.op)}`
    + ` (${esc(x.tbl)}${x.rowId ? ' · ' + esc(x.rowId) : ''}) · ${esc(DG_VIA[x.via] || x.via)} · ${esc(x.actorName || x.actorRole || '—')}</li>`).join('');
  return head + (rec ? `<ul style="margin:6px 0 0 18px;padding:0">${rec}</ul>` : '');
}
export function limitHintTxt(h) {   // kassa limiti tavsiyasi (kassa_state.deposit.limitHint) — bankka ariza uchun
  if (!h || !num(h.days)) return 'Kassa limiti bank bilan kelishiladi; tavsiya kassa kamida bir necha kun ishlagach hisoblanadi.';
  return `Kassa limiti bank bilan kelishiladi. Tavsiya (bankka ariza uchun): oxirgi ${num(h.days)} ish kunida o‘rtacha kunlik naqd tushum ${som(h.avgDaily)} × topshirish oralig‘i ${num(h.interval)} ish kuni ≈ ${som(h.suggest)}.`;
}
export function depositTxt(dep, balance) {   // topshirish kuni ogohlantirishi (dep — kassa_state.deposit)
  const keep = num(dep && dep.keep), amt = num(dep && dep.amount);
  return `Bugun — bankka topshirish (inkassatsiya) kuni: kassada ${som(balance)}${keep > 0 ? `, ${som(keep)} maydalik qoldirib` : ''} — ${som(amt)} bankka topshiriladi («+ Chiqim so‘rovi» → «Bankka topshirish»).`;
}

// ---------------------------------------------------------------- F2.14: xodimning o'quv yili ish haqi to'lov qaydnomasi (Sh-8 B17)
//   Buxgalter (2026-11-26): naqd maosh vedomost va imzo bilan; xodimlar bir-birining maoshini ko'rmasligi uchun har xodimga o'quv yili
//   davomida bitta qaydnoma. Sarlavhadagi «Qaydnoma» (xodim va o'quv yili tanlanadi) yoki maosh / avans / qaytim orderi yonidagi tugma;
//   server — kassa_pay_sheet (17-reliz va undan keyin), bosma — fin-print.js: paySheetHtml.
const PSHEET_OPS = ['out_salary', 'out_advance', 'in_staff_return'];
export function paySheetRef(d) {   // order → [xodim kaliti, o'quv yili] (maosh / avans / qaytim; o'tkazilgan; xodim tomoni) yoki null
  if (!d || d.status !== 'posted' || !PSHEET_OPS.includes(d.op) || d.partyType !== 'employee' || !/^(teachers|staff):.+$/.test(String(d.partyId || ''))) return null;
  const snap = d.sourceSnapshot || {}, m = /^\d{4}-(0[1-9]|1[0-2])$/.test(String(snap.month || '')) ? snap.month : String(d.businessDay || '').slice(0, 7);
  const y = /^(\d{4})-(\d{2})$/.exec(m); if (!y) return null;
  return [d.partyId, Number(y[2]) >= 9 ? Number(y[1]) : Number(y[1]) - 1];
}
function psheetBtn(d, st) {
  const m = me(), r = paySheetRef(d);
  if (!r || !(m.operator || m.director || m.list2) || Number((st && st.version) || 0) < 17) return '';
  return ` <button class="btn sm ghost2" data-psheet="${esc(r[0])}" data-psyear="${r[1]}" title="Shu xodimning ${r[1]}/${r[1] + 1} o‘quv yili ish haqi to‘lov qaydnomasi">Qaydnoma</button>`;
}
async function printPaySheet(ref, year) {
  try {
    const [pm, wm, sh] = await Promise.all([C.finMod('fin-print'), C.finMod('fin-words'), call('kassa_pay_sheet', { p_party: ref, p_year: year || null }), loadRefs()]);
    C.printHTML(pm.paySheetHtml(sh, printCtx({}, false, null), wm));
  } catch (e) { C.toast('Chop etib bo‘lmadi: ' + errText(e), true); }
}
async function openPaySheet() {
  let ppl;
  try { ppl = await loadPeople(); } catch (e) { C.toast(errText(e), true); return; }
  const today = String((ST.ov && ST.ov.state && ST.ov.state.today) || new Date().toISOString().slice(0, 10));
  const y0 = Number(today.slice(5, 7)) >= 9 ? Number(today.slice(0, 4)) : Number(today.slice(0, 4)) - 1;
  $('#modal').innerHTML = `<div class="modal-h"><h3>Ish haqi to‘lov qaydnomasi</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small muted">Xodimning o‘quv yili (2-sentyabr – 30-iyun) va undan keyingi yozgi ta’til (iyul – avgust) davomidagi naqd maosh, avans va kassaga qaytargan pullari — har to‘lov alohida qatorda, imzo uchun; boshqa xodimlarning summalari ko‘rsatilmaydi (buxgalter, Sh-8 B17).</div>
      ${lbl('Xodim', `<select id="ps-emp" style="${FLD}"><option value="">— tanlang —</option>${(ppl || []).map(x => `<option value="${esc(x.ref)}">${esc(x.name || '—')}${x.code ? ' · ' + esc(x.code) : ''}${x.pos ? ' · ' + esc(x.pos) : ''}${x.left ? ' (ketgan)' : ''}</option>`).join('')}</select>`)}
      ${lbl('O‘quv yili', `<select id="ps-year" style="${FLD}">${[0, 1, 2].map(i => `<option value="${y0 - i}">${y0 - i}/${y0 - i + 1}</option>`).join('')}</select>`)}</div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button><button type="button" class="btn gold" id="ps-print">🖨 Chop etish</button></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  $('#ps-print').onclick = async () => {
    const ref = $('#ps-emp').value; if (!ref) { C.toast('Xodimni tanlang', true); $('#ps-emp').focus(); return; }
    $('#ps-print').disabled = true; await printPaySheet(ref, Number($('#ps-year').value) || null); $('#ps-print').disabled = false;
  };
}

// ---------------------------------------------------------------- F2.13: qayta tasnif dalolatnomasi («QT-», bosmada «ҚТ-»)
//   Yopilgan kundagi o'tkazilgan «Xarajat» chiqim orderidagi HISOB xatosi — statiya (hisobvaraq statiyadan), oluvchi, asos. Buxgalter /
//   Moliya menejeri so'raydi, Direktor tasdiqlaydi yoki rad etadi; order o'zi (summa, sana, raqam, imzolar) o'zgarmaydi (Nizom 143,
//   25-band; server — kassa-fix.sql). Kirish: KO-3 jurnali va yopilgan kun oynasidagi «QT» tugmasi (hujjat yonida «QT-n» / «QT kutilmoqda»
//   belgisi), sarlavhadagi «QT» (ro'yxat) va «Tasdiqlash» bo'limi (Direktor). Statiya matritsasi, kontragent ko'chirmasi va
//   «Buxgalteriya» xarajati — tuzatilgan holat bo'yicha; KO-2 bosmasi va KO-3 — asl.
export const fixable = (d, m, today) => !!(d && m && m.list2 && d.status === 'posted' && d.form === 'KO2' && d.op === 'out_expense'
  && /^\d{4}-\d{2}-\d{2}/.test(String(d.businessDay || '')) && String(d.businessDay).slice(0, 10) < String(today || ''));
export function fixBadge(d) {   // hujjat yonidagi belgi: tasdiqlangan dalolatnomalar raqami va kutilayotgan so'rov
  const fx = (d && d.fixes) || [], parts = fx.filter(f => f.status === 'approved' && f.no).map(f => 'QT-' + f.no);
  if (fx.some(f => f.status === 'pending')) parts.push('QT kutilmoqda');
  return parts.join(' · ');
}
// Amaldagi holat: oxirgi tasdiqlangan dalolatnoma (server: doc.eff) yoki asl order (naqd qatorlar)
export const fixCurrent = d => (d && d.eff) ? d.eff : { partyType: (d && d.partyType) || '', partyId: (d && d.partyId) || null,
  partyName: (d && d.partyName) || '', basis: (d && d.basis) || '',
  lines: ((d && d.lines) || []).filter(l => l.cash !== false).map(l => ({ lineNo: l.lineNo, articleId: l.articleId, debit: l.debit, amount: l.amount })) };
// So'rov mazmuni — faqat o'zgargan qismlar (ko'rsatilmaganini server amaldagi holatdan oladi).
//   v: { arts: {qator: statiya}, ptype, pid, pname, basis, reason }
export function fixPayload(cur, v) {
  cur = cur || {}; v = v || {};
  const p = {}, lines = [];
  (cur.lines || []).forEach(l => { const a = v.arts && v.arts[l.lineNo]; if (a && a !== l.articleId) lines.push({ lineNo: l.lineNo, articleId: a }); });
  if (lines.length) p.lines = lines;
  const pt = v.ptype || cur.partyType, nm = String(v.pname == null ? '' : v.pname).trim();
  if (pt !== cur.partyType || (pt === 'counterparty' ? (v.pid || '') !== (cur.partyId || '') : nm !== String(cur.partyName || '').trim()))
    p.party = pt === 'counterparty' ? { type: pt, id: v.pid || '' } : { type: pt, name: nm };
  const b = String(v.basis == null ? '' : v.basis).trim();
  if (b !== String(cur.basis || '').trim()) p.basis = b;
  p.reason = String(v.reason == null ? '' : v.reason).trim();
  return p;
}
export const fixChanged = p => !!(p && (p.lines || p.party || Object.prototype.hasOwnProperty.call(p, 'basis')));
// Ro'yxat katagi: belgi («QT-n», «QT kutilmoqda») va tugma — so'rash mumkin bo'lsa (2-ro'yxat) yoki dalolatnoma bor bo'lsa (ko'rish)
function fixCell(x, m, today) {
  const bd = fixBadge(x), can = fixable(x, m, today), has = ((x && x.fixes) || []).length > 0;
  if (!bd && !can) return '';
  return `<div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap;margin-top:4px">${bd ? chip(bd, '#175CD3', '#E8F1FD') : ''}${can || (has && (m.director || m.list2))
    ? `<button type="button" class="btn sm" data-kfix="${esc(x.id)}" title="Qayta tasnif dalolatnomasi: statiya, oluvchi yoki asos xatosini tuzatish (Direktor tasdig‘i bilan)">QT</button>` : ''}</div>`;
}
const FIX_ST = { pending: ['Direktor qarorini kutmoqda', '#B54708', '#FEF3E2'], approved: ['Tasdiqlangan', '#157347', '#E7F6EC'],
  rejected: ['Rad etilgan', '#B42318', '#FDECEC'], cancelled: ['Bekor qilingan', '#667085', '#F2F4F7'] };
const fixChip = st => { const x = FIX_ST[st] || [st, '#475467', '#F2F4F7']; return chip(x[0], x[1], x[2]); };
const fixArtLbl = s => { const n = artName(s.articleId); return `${s.articleId || '—'}${n && n !== s.articleId ? ' · ' + n : ''}${s.debit ? ' (Dt ' + s.debit + ')' : ''}`; };
const fixDiffHtml = (pm, f) => pm.fixDiff(f).map(c => c.kind === 'article'
  ? `Statiya (${c.lineNo}-qator, ${esc(som(c.amount))}): ${esc(fixArtLbl(c.from))} → <b>${esc(fixArtLbl(c.to))}</b>`
  : c.kind === 'party' ? `Oluvchi: ${esc(c.from.name || '—')} → <b>${esc(c.to.name || '—')}</b>`
    : `Asos: ${esc(c.from || '—')} → <b>${esc(c.to || '—')}</b>`).join('<br>');
const fixDocLbl = f => { const d = (f && f.doc) || {}; return `Ch-${d.no || '—'} · ${dmy(d.businessDay)} · ${som(d.amount)}`; };
// Qaror va bekor qilish — tasdiqlar bo'limi, ro'yxat va hujjat oynasi uchun bitta yo'l; after — keyingi ko'rinish
async function fixAct(kind, f, after) {
  const fin = async () => { if (C.onChange) C.onChange(); if (after) await after(); };
  if (kind === 'ok') {
    if (!confirm(`${fixDocLbl(f)}: qayta tasnif tasdiqlansinmi? «Buxgalteriya»dagi xarajat qatori va hisobotlar tuzatilgan holatga o‘tadi.`)) return;
    try { const r = await call('kassa_fix_decide', { p_id: f.id, p_approve: true, p_note: '' }); C.toast(`Tasdiqlandi ✓ QT-${r.no}`); } catch (e) { C.toast(errText(e), true); }
    await fin(); return;
  }
  ask(kind === 'no' ? 'Qayta tasnifni rad etish' : 'So‘rovni bekor qilish', kind === 'no' ? 'Rad etish sababi (buxgalter ko‘radi)' : 'Bekor qilish sababi', 3, async r => {
    try {
      if (kind === 'no') await call('kassa_fix_decide', { p_id: f.id, p_approve: false, p_note: r });
      else await call('kassa_fix_cancel', { p_id: f.id, p_reason: r });
      C.toast(kind === 'no' ? 'Rad etildi ✓' : 'Bekor qilindi ✓');
    } catch (e) { C.toast(errText(e), true); }
    C.closeModal(); await fin();
  });
}
const fixActs = (f, m) => [
  f.status === 'approved' ? `<button type="button" class="btn sm" data-fxprint="${esc(f.id)}">🖨 Dalolatnoma</button>` : '',
  f.status === 'pending' && m.director && f.requestedBy !== m.uid ? `<button type="button" class="btn sm gold" data-fxok="${esc(f.id)}">Tasdiqlash</button><button type="button" class="btn sm danger" data-fxno="${esc(f.id)}">Rad etish</button>` : '',
  f.status === 'pending' && (m.director || f.requestedBy === m.uid) ? `<button type="button" class="btn sm ghost" data-fxcancel="${esc(f.id)}">So‘rovni bekor qilish</button>` : ''].join('');
function fixBind(root, list, after) {
  const by = id => list.find(f => f.id === id);
  root.querySelectorAll('[data-fxprint]').forEach(b => b.onclick = () => printFix(b.dataset.fxprint));
  root.querySelectorAll('[data-fxok]').forEach(b => b.onclick = () => fixAct('ok', by(b.dataset.fxok), after));
  root.querySelectorAll('[data-fxno]').forEach(b => b.onclick = () => fixAct('no', by(b.dataset.fxno), after));
  root.querySelectorAll('[data-fxcancel]').forEach(b => b.onclick = () => fixAct('cancel', by(b.dataset.fxcancel), after));
}
async function openFixForm(docId, back) {
  const done = () => { if (back) back(); else C.closeModal(); };
  $('#modal').innerHTML = `<div class="modal-h"><h3>Qayta tasnif (QT)</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal(); $('#m-x').onclick = done;
  let got, hist, pm;
  try { [got, hist, pm] = await Promise.all([call('kassa_doc_get', { p_id: docId }), call('kassa_fix_list', { p_desk: ST.desk, p_status: 'all', p_doc: docId }), C.finMod('fin-print'), loadRefs()]); }
  catch (e) { C.toast(errText(e), true); done(); return; }
  const d = got.doc || {}, m = me(), cur = fixCurrent(d), fixes = (hist && hist.fixes) || [];
  const pend = fixes.find(f => f.status === 'pending');
  const canReq = !pend && fixable(d, m, (ST.ov && ST.ov.state && ST.ov.state.today) || '');
  const r = rule('out_expense') || {};
  const arts = (ST.refs.articles || []).filter(a => (r.allowedArticles || []).length ? r.allowedArticles.includes(a.id) : a.cashOutAllowed);
  const cps = (ST.refs.counterparties || []).filter(c => c.kind !== 'bank' && c.kind !== 'founder');
  const opts = v => (arts.some(a => a.id === v) ? '' : `<option value="${esc(v || '')}" selected>${esc((v || '—') + ' · ' + (artName(v) || '') + ' (hozirgi)')}</option>`)
    + arts.map(a => `<option value="${esc(a.id)}"${a.id === v ? ' selected' : ''}>${esc(a.id + ' · ' + a.nameUz)}</option>`).join('');
  const hist1 = f => `<div class="card" style="padding:10px 12px;margin-top:8px" data-fix="${esc(f.id)}">
      <div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><b>${f.no ? 'QT-' + esc(String(f.no)) : 'So‘rov'}</b>${fixChip(f.status)}</div>
      <div class="small muted">${esc(dmy(tkDate(f.requestedAt)))} · so‘radi: ${esc(f.requestedByName || '—')}${f.decidedByName ? ` · ${f.status === 'approved' ? 'tasdiqladi' : 'rad etdi'}: ${esc(f.decidedByName)}` : ''}${f.actDay ? ` · dalolatnoma sanasi ${esc(dmy(f.actDay))}` : ''}</div>
      <div class="small" style="margin-top:4px">${fixDiffHtml(pm, f)}</div>
      <div class="small muted" style="margin-top:4px">Sabab: ${esc(f.reason || '')}${f.decisionNote ? ` · Direktor: ${esc(f.decisionNote)}` : ''}${f.cancelReason ? ` · bekor qilish sababi: ${esc(f.cancelReason)}` : ''}</div>
      <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:6px">${fixActs(f, m)}</div></div>`;
  const form = canReq ? `<div class="small" style="font-weight:700;margin-top:14px">Yangi so‘rov</div>
      <div class="tablewrap"><table id="fx-lines"><thead><tr><th>Qator</th><th style="text-align:right">Summa</th><th>Statiya</th></tr></thead><tbody>
        ${(cur.lines || []).map(l => `<tr><td data-label="Qator">${esc(String(l.lineNo))}</td><td data-label="Summa" style="text-align:right;white-space:nowrap">${esc(som(l.amount))}</td>
          <td data-label="Statiya"><select data-fxart="${esc(String(l.lineNo))}" style="${FLD}">${opts(l.articleId)}</select><div class="small muted">hozir: ${esc(fixArtLbl(l))}</div></td></tr>`).join('')}</tbody></table></div>
      ${lbl('Kimga', `<select id="fx-ptype" style="${FLD}">${(r.partyTypes || ['counterparty', 'other']).map(t => `<option value="${esc(t)}"${t === cur.partyType ? ' selected' : ''}>${esc(t === 'counterparty' ? 'Kontragent' : t === 'other' ? 'Boshqa (F.I.Sh. yoki nomi)' : t)}</option>`).join('')}</select><div id="fx-party"></div>`)}
      ${lbl('Asos <span class="muted" style="font-weight:500">— hujjat nomi, raqami, sanasi</span>', `<input id="fx-basis" type="text" maxlength="300" value="${esc(cur.basis || '')}" style="${FLD}">`)}
      ${lbl('Tuzatish sababi <span style="color:#B42318">(majburiy)</span>', `<textarea id="fx-reason" rows="2" maxlength="500" placeholder="Qanday xato va qaysi hujjatga asoslanib (masalan: hisob-faktura № … — asosiy vosita, kanselyariya emas)" style="${FLD}"></textarea>`)}`
    : pend ? `<div class="small" style="margin-top:12px;background:#FEF3E2;color:#B54708;border-radius:10px;padding:10px 12px">Bu order bo‘yicha so‘rov Direktor qarorini kutmoqda — yangi so‘rov u hal bo‘lgach yoziladi.</div>`
      : m.list2 ? `<div class="small muted" style="margin-top:12px">Qayta tasnif faqat yopilgan kundagi o‘tkazilgan «Xarajat» chiqim orderida qilinadi (ochiq kunda kassir orderni bekor qilib, to‘g‘risini yozadi).</div>` : '';
  $('#modal').innerHTML = `<div class="modal-h"><h3>Qayta tasnif (QT) — Ch-${esc(String(d.no || '—'))}</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b">
      <div class="small" style="background:#eef3f1;border-radius:10px;padding:10px 12px"><b>Chiqim orderi Ch-${esc(String(d.no || '—'))}</b> · ${esc(dmy(d.businessDay))} · ${esc(som(d.amount))} · ${esc(opName(d.op))}${d.postedByName ? ' · kassir: ' + esc(d.postedByName) : ''}
        <div class="muted" style="margin-top:4px">Order o‘zi (summa, sana, raqam, imzolar) o‘zgarmaydi — hisobdagi tasnif (statiya, oluvchi, asos) dalolatnoma bilan tuzatiladi (Nizom 143, 25-band). Dalolatnomani Direktor tasdiqlaydi; statiya matritsasi, kontragent ko‘chirmasi va «Buxgalteriya» tuzatilgan holatni ko‘rsatadi.</div></div>
      <div class="small" style="margin-top:8px">Amaldagi holat${d.eff ? ` (QT-${esc(String(d.eff.fixNo))} dan keyin)` : ' (asl order)'}: oluvchi <b>${esc(cur.partyName || '—')}</b> · asos: ${esc(cur.basis || '—')}</div>
      ${fixes.length ? `<div class="small" style="font-weight:700;margin-top:12px">Dalolatnomalar va so‘rovlar</div>${fixes.slice().reverse().map(hist1).join('')}` : ''}
      ${form}
    </div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button>${canReq ? '<button type="button" class="btn gold" id="fx-send">So‘rov yuborish</button>' : ''}</div>`;
  $('#m-x').onclick = done; $('#m-cancel').onclick = done;
  const again = () => openFixForm(docId, back);
  fixBind($('#modal'), fixes, again);
  if (!canReq) return;
  const F = { ref: newRef() };
  const drawParty = () => {
    const t = $('#fx-ptype').value, box = $('#fx-party');
    if (t === 'counterparty') {
      const sel = cur.partyType === 'counterparty' ? cur.partyId : '';
      box.innerHTML = `<select id="fx-pc" style="${FLD};margin-top:6px"><option value="">— kontragent —</option>${cps.map(c => `<option value="${esc(c.id)}"${c.id === sel ? ' selected' : ''}>${esc(cpLabel(c))}</option>`).join('')}</select>`;
    } else box.innerHTML = `<input id="fx-po" type="text" maxlength="200" placeholder="F.I.Sh. yoki nomi (to‘liq)" value="${esc(cur.partyType === 'other' ? cur.partyName || '' : '')}" style="${FLD};margin-top:6px">`;
  };
  $('#fx-ptype').onchange = drawParty; drawParty();
  $('#fx-send').onclick = async () => {
    const v = { arts: {}, ptype: $('#fx-ptype').value, pid: $('#fx-pc') ? $('#fx-pc').value : '', pname: $('#fx-po') ? $('#fx-po').value : '', basis: $('#fx-basis').value, reason: $('#fx-reason').value };
    $('#modal').querySelectorAll('[data-fxart]').forEach(x => { v.arts[x.dataset.fxart] = x.value; });
    const p = fixPayload(cur, v);
    if (!fixChanged(p)) { C.toast('O‘zgarish yo‘q — statiya, oluvchi yoki asosni o‘zgartiring', true); return; }
    if (p.reason.length < 5) { C.toast('Tuzatish sababini yozing (kamida 5 belgi)', true); return; }
    const b = $('#fx-send'); b.disabled = true;
    try { await call('kassa_fix_request', { p: Object.assign({ docId, clientRef: F.ref }, p) }); C.toast('So‘rov yuborildi ✓ — Direktor tasdiqlaydi'); if (C.onChange) C.onChange(); await again(); }
    catch (e) { if (b.isConnected) b.disabled = false; C.toast(errText(e), true); }
  };
}
async function openFixList(status) {
  status = status === 'all' ? 'all' : 'pending';
  $('#modal').innerHTML = `<div class="modal-h"><h3>Qayta tasnif dalolatnomalari (QT)</h3><button class="x" id="m-x">×</button></div><div class="modal-b"><div class="loading">Yuklanmoqda…</div></div>`;
  C.openModal(); $('#m-x').onclick = C.closeModal;
  let L, pm;
  try { [L, pm] = await Promise.all([call('kassa_fix_list', { p_desk: ST.desk, p_status: status }), C.finMod('fin-print'), loadRefs()]); }
  catch (e) { C.toast(errText(e), true); C.closeModal(); return; }
  const m = me(), xs = (L && L.fixes) || [];
  const row = f => `<tr data-fixrow="${esc(f.id)}"><td data-label="Dalolatnoma"><b>${f.no ? 'QT-' + esc(String(f.no)) : '—'}</b><div>${fixChip(f.status)}</div></td>
      <td data-label="Order">${esc(fixDocLbl(f))}<div class="small muted">so‘radi: ${esc(f.requestedByName || '—')}, ${esc(dmy(tkDate(f.requestedAt)))}</div></td>
      <td data-label="O‘zgarish"><div class="small">${fixDiffHtml(pm, f)}</div><div class="small muted">Sabab: ${esc(f.reason || '')}</div></td>
      <td data-label="" style="white-space:nowrap"><button type="button" class="btn sm" data-fxopen="${esc(f.docId)}">Ko‘rish</button> ${fixActs(f, m)}</td></tr>`;
  $('#modal').innerHTML = `<div class="modal-h"><h3>Qayta tasnif dalolatnomalari (QT)</h3><button class="x" id="m-x">×</button></div>
    <div class="modal-b"><div class="small muted">Yopilgan kundagi «Xarajat» orderidagi statiya, oluvchi yoki asos xatosi shu dalolatnoma bilan tuzatiladi: buxgalter / Moliya menejeri so‘raydi (KO-3 jurnali yoki kun oynasida «QT»), Direktor tasdiqlaydi. Order o‘zi o‘zgarmaydi.</div>
      <div style="display:flex;gap:6px;margin:10px 0"><button type="button" class="btn sm${status === 'pending' ? ' gold' : ''}" id="fxl-p">Qaror kutayotganlar</button><button type="button" class="btn sm${status === 'all' ? ' gold' : ''}" id="fxl-a">Hammasi</button></div>
      ${xs.length ? `<div class="tablewrap"><table id="fxl-tbl"><thead><tr><th>Dalolatnoma</th><th>Order</th><th>O‘zgarish</th><th></th></tr></thead><tbody>${xs.map(row).join('')}</tbody></table></div>`
        : `<div class="empty">${status === 'pending' ? 'Qaror kutayotgan so‘rov yo‘q.' : 'Dalolatnoma yo‘q.'}</div>`}</div>
    <div class="modal-f"><button type="button" class="btn ghost" id="m-cancel">Yopish</button></div>`;
  $('#m-x').onclick = C.closeModal; $('#m-cancel').onclick = C.closeModal;
  const again = () => openFixList(status);
  $('#fxl-p').onclick = () => openFixList('pending'); $('#fxl-a').onclick = () => openFixList('all');
  $('#modal').querySelectorAll('[data-fxopen]').forEach(b => b.onclick = () => openFixForm(b.dataset.fxopen, again));
  fixBind($('#modal'), xs, again);
}

// ---------------------------------------------------------------- «Tasdiqlash» bo'limi uchun navbat
export async function approvalCount(ctx) {
  C = ctx;
  try { const s = await call('kassa_state', { p_desk: 'main' }); return num(s && s.pending && s.pending.toApprove) + num(s && s.pending && s.pending.fixToApprove); } catch (_) { return 0; }
}
export async function approvalRender(ctx, el) {
  C = ctx; ST.desk = 'main';
  try { await Promise.all([loadOverview(), loadRefs()]); } catch (e) { el.innerHTML = `<div class="empty">O‘qib bo‘lmadi: ${esc(errText(e))}</div>`; return; }
  const m = me();
  const mineToDo = (ST.ov.requests || []).filter(d => canApproveDoc(d, m));   // F2.6: avans hisobotlari ham (kirituvchi va hisobdor emas)
  // F2.13: Direktorga — qayta tasnif (QT) so'rovlari (so'ragan o'zi qaror qilmaydi)
  let fx = [], pm = null;
  const st0 = (ST.ov && ST.ov.state) || {};
  if (m.director && num(st0.pending && st0.pending.fixToApprove) > 0) {
    try { [fx, pm] = await Promise.all([call('kassa_fix_list', { p_desk: 'main', p_status: 'pending' }).then(r => ((r && r.fixes) || []).filter(f => f.requestedBy !== m.uid)), C.finMod('fin-print')]); }
    catch (_) { fx = []; }
  }
  if (!mineToDo.length && !fx.length) { el.innerHTML = '<div class="small muted">Tasdiq kutayotgan kassa so‘rovi yo‘q.</div>'; return; }
  const fxTbl = fx.length ? `<div class="small" style="font-weight:700;margin:${mineToDo.length ? 12 : 0}px 0 6px">Qayta tasnif (QT) so‘rovlari</div><div class="tablewrap"><table data-fxappr="1"><thead><tr><th>Order</th><th>O‘zgarish</th><th>So‘radi</th><th></th></tr></thead><tbody>${fx.map(f => `<tr>
    <td data-label="Order">${esc(fixDocLbl(f))}</td>
    <td data-label="O‘zgarish"><div class="small">${fixDiffHtml(pm, f)}</div><div class="small muted">Sabab: ${esc(f.reason || '')}</div></td>
    <td data-label="So‘radi">${esc(f.requestedByName || '—')}</td>
    <td data-label="" style="white-space:nowrap"><button class="btn sm" data-fxopen="${esc(f.docId)}">Ko‘rish</button> ${fixActs(f, m)}</td></tr>`).join('')}</tbody></table></div>` : '';
  el.innerHTML = (mineToDo.length ? `<div class="tablewrap"><table><thead><tr><th>Operatsiya</th><th>Kimga / kimdan</th><th style="text-align:right">Summa</th><th>So‘radi</th><th></th></tr></thead><tbody>${mineToDo.map(d => `<tr>
    <td data-label="Operatsiya">${esc(opName(d.op))}<div class="small muted">${esc(reqLineTxt(d))}</div>${advOver(d) > 0 ? `<div class="small" style="color:#B54708;font-weight:700">ortiqcha sarf ${esc(som(advOver(d)))} — hisobdorga qarzimiz</div>` : ''}</td>
    <td data-label="Kimga">${esc(d.partyName || '—')}<div class="small muted">${esc(d.basis || (d.noBasis ? 'asos hujjatisiz' : ''))}</div></td>
    <td data-label="Summa" style="text-align:right;white-space:nowrap"><b>${esc(som(d.amount))}</b></td>
    <td data-label="So‘radi">${esc(nameOf(d.requestedBy))}</td>
    <td data-label="" style="white-space:nowrap">${d.op === 'nc_adv_report' && filesOn() ? `<button class="btn sm" data-kfiles="${esc(d.id)}" title="Cheklar surati">📎${num(d.filesN) ? ' ' + esc(String(num(d.filesN))) : ''}</button> ` : ''}<button class="btn sm gold" data-kappr="${esc(d.id)}">Tasdiqlash</button> <button class="btn sm danger" data-krej="${esc(d.id)}">Rad etish</button></td></tr>`).join('')}</tbody></table></div>` : '') + fxTbl;
  const again = () => approvalRender(ctx, el);
  if (fx.length) {
    el.querySelectorAll('[data-fxopen]').forEach(b => b.onclick = () => openFixForm(b.dataset.fxopen, async () => { C.closeModal(); await again(); }));
    fixBind(el, fx, again);
  }
  // F2.6b: avans hisoboti cheklari surati — ko'rish va qo'shish (fayl qo'shilsa ro'yxat soni yangilanadi)
  el.querySelectorAll('[data-kfiles]').forEach(b => b.onclick = () => { const d = mineToDo.find(x => x.id === b.dataset.kfiles); if (d) openAdvFiles(d, again); });
  el.querySelectorAll('[data-kappr]').forEach(b => b.onclick = async () => {
    const d = mineToDo.find(x => x.id === b.dataset.kappr) || {}, adv = d.op === 'nc_adv_report';
    if (!confirm(adv ? advApproveText(d) : 'Bu so‘rov tasdiqlansinmi?')) return; b.disabled = true;
    let r = null;
    try { r = await call('kassa_doc_approve', { p_id: b.dataset.kappr }); C.toast(adv ? `Avans hisoboti tasdiqlandi — A-${(r && r.no) || ''} ✓` : 'Tasdiqlandi ✓'); } catch (e) { C.toast(errText(e), true); }
    await again(); if (C.onChange) C.onChange(); if (adv) offerAdvPrint(r); });
  el.querySelectorAll('[data-krej]').forEach(b => b.onclick = () => ask('So‘rovni rad etish', 'Rad etish sababi', 3, async r => {
    try { await call('kassa_doc_reject', { p_id: b.dataset.krej, p_reason: r }); C.toast('Rad etildi ✓'); } catch (e) { C.toast(errText(e), true); } C.closeModal(); await again(); if (C.onChange) C.onChange(); }));
}
