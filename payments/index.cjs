/**
 * Iqror — TO'LOV serveri (Uzum Merchant API + Click → invoices)
 * -------------------------------------------------------------------
 * Ota-ona kabinetdagi hisob-fakturani Uzum (yoki Click) orqali to'laganda,
 * to'lov tizimi shu serverga chaqiruv yuboradi. Server so'rovni tekshirib,
 * `invoices/<id>` ni «paid» qiladi. Maxfiy kalitlar faqat shu serverda.
 *
 * ⚠️ PUL bilan ishlaydi — ishonchli, HTTPS orqasidagi serverda ishlating.
 * Supabase service_role (yoki Firebase Admin) orqali yozadi (RLS chetlab).
 *
 * UZUM Merchant API (server-to-server) — Uzum 5 ta endpoint chaqiradi
 * (har birida Basic auth: login:password kabinetdan):
 *   POST /uzum/check     — hisob-faktura bor/to'lanmaganini tekshiradi
 *   POST /uzum/create    — tranzaksiya yaratadi (rezerv)
 *   POST /uzum/confirm   — to'lov tasdiqlandi → invoice «paid» ★
 *   POST /uzum/reverse   — qaytarish (refund) → invoice «reversed»
 *   POST /uzum/status    — tranzaksiya holatini qaytaradi
 *   Javob status: OK / CREATED / CONFIRMED / REVERSED / FAILED(errorCode).
 *   Hujjat: developer.uzumbank.uz/merchant
 *
 * CLICK SHOP-API (Merchant API) — TO'LIQ, saqlab qolingan (ixtiyoriy):
 *   POST /click/prepare (action=0) · POST /click/complete (action=1)
 *   imzo = md5(click_trans_id + service_id + SECRET_KEY + merchant_trans_id
 *              [+ merchant_prepare_id]  + amount + action + sign_time)
 *
 * Ishga tushirish:
 *   npm install
 *   cp config.example.json config.json   # to'ldiring
 *   node index.cjs                        # :8790 da tinglaydi
 *
 * Batafsil: README.md
 */
const fs = require('fs');
const http = require('http');
const path = require('path');
const crypto = require('crypto');
// Konstant-vaqtли solishtiruv (imzo/parol uchun — timing side-channelни kamaytiradi).
function tseq(a, b){ const ab = Buffer.from(String(a==null?'':a)), bb = Buffer.from(String(b==null?'':b));
  if(ab.length !== bb.length) return false; try{ return crypto.timingSafeEqual(ab, bb); }catch(e){ return false; } }
const CFG = JSON.parse(fs.readFileSync(path.join(__dirname, process.env.IQROR_CONFIG || 'config.json'), 'utf8'));
// Data qatlami: CFG.backend='supabase' -> Supabase service_role, aks holda Firebase (rollback).
const { db, FieldValue } = require('../server/backend.js')({ ...CFG, __dir: __dirname });
const CLICK = CFG.click || {};        // { serviceId, secretKey, merchantId }
const UZUM  = CFG.uzum  || {};        // { serviceId, login, password, accountField?, amountUnit? }
const HIK   = CFG.hik   || {};        // { secret, debug, allowIps? } — Hikvision yuz terminali (xodimlar keldi-ketdi)
// 2026-12-22 (№10): URL'dagi kalit nginx jurnaliga tushadi — uni ko'rgan odam soxta «keldi» yozuvi yubormasin: kalit kamida 16 belgi,
//   namunadagi matn emas; ixtiyoriy hik.allowIps — terminal (maktab) tashqi IP'si yoki tarmog'i ('203.0.113.7', '198.51.100.0/28').
const { clientIp, ipMatcher } = require('../auth/net.cjs');
const HIK_IPS = ipMatcher(HIK.allowIps);
const HIK_OK  = !require('../server/secret-check.cjs').isWeakSecret(HIK.secret, 16);
if (HIK.secret && !HIK_OK) console.error('❌ hik.secret namunadagi matn yoki 16 belgidan qisqa — terminal hodisalari qabul qilinmaydi (openssl rand -hex 24).');
if (HIK_IPS.bad.length) console.error('⚠️ hik.allowIps: yaroqsiz yozuv(lar) e’tiborsiz qoldirildi:', HIK_IPS.bad.join(', '));

const md5 = s => crypto.createHash('md5').update(s).digest('hex');
const amtEq = (a, b) => Math.abs(Number(a) - Number(b)) < 0.5;
const getInvoice = async id => { const s = await db.collection('invoices').doc(String(id||'')).get(); return s.exists ? s.data() : null; };

/* ---------- To'lov identifikatorini invoice'ga aylantirish (moslashuvchan) ----------
 * merchant_trans_id / Uzum account quyidagilardan biri bo'lishi mumkin:
 *   1) "{sid}__{YYYY-MM}"  — ANIQ invoice ID (kabinet «Click» tugmasi) — o'zgarmagan
 *   2) "IQ-0042 KOD"       — o'quvchi ID + maxfiy kod (Click ilova / QR / kassa)
 *   3) "KOD"               — faqat maxfiy kod (kod noyob bo'lsa)
 * Kod = 2b student_codes (admin paneldagi «Kod» ustuni). Server service_role bilan
 * o'qiydi (RLS chetlab). Topilса o'quvchining TO'LANMAGAN hisob-fakturasi qaytadi
 * (mos summali afzal, aks holda eng eski).
 * ALMASHTIRILGAN (eski) kod ham — faqat TO'LOV uchun — qabul qilinadi (student_code_prev, migration/payer-code-mask.sql):
 * ota-ona Click/Uzum'da saqlab qo'ygan eski kod bilan to'lasa ham pul avtomatik biriktirilsin. Farzand ulash
 * (claim_child) esa faqat JORIY kod bilan. */
// Kod jadvallarini o'qib bo'lmasa kod qoidalari ishlamaydi (to'lov biriktirilmaganlarga tushadi) — sababi jurnalda ko'rinsin: faqat baza
//   xato kodi va jadval nomi (to'lovchi matni, kod, ism yozilmaydi).
const codeReadErr = (table, e) => console.error('⚠️ to‘lov: ' + table + ' o‘qilmadi (' + String((e && e.code) || 'xato') + ') — kod bo‘yicha biriktirish ishlamadi');
// Eski kodning egasi (o'quvchi doc id) — kod bitta o'quvchiniki bo'lsa, aks holda / o'qib bo'lmasa null.
async function prevCodeOwner(code){
  try{ const snap = await db.collection('student_code_prev').where('code','==',code).get();
       const docs = snap.docs || []; return docs.length === 1 ? (String((docs[0].data()||{}).studentDocId||'') || null) : null; }
  catch(e){ codeReadErr('student_code_prev', e); return null; }
}
async function studentIdByCode(code){
  code = String(code||'').trim().toUpperCase(); if(!code) return null;
  try{ const snap = await db.collection('student_codes').where('code','==',code).get();
       const docs = snap.docs || []; if(docs.length) return docs.length === 1 ? String(docs[0].id) : null; }
  catch(e){ return null; }
  return await prevCodeOwner(code);   // joriy kod emas — almashtirilgan kod bo'lsa, uning egasi
}
async function codeMatches(sid, code){
  code = String(code||'').trim().toUpperCase(); if(!sid || !code) return false;
  try{ const s = await db.collection('student_codes').doc(String(sid)).get();
       if(s.exists && String((s.data()||{}).code||'').toUpperCase() === code) return true; }
  catch(e){ return false; }
  return (await prevCodeOwner(code)) === String(sid);   // shu o'quvchining eski kodi
}

/* ---------- To'lovchi matnidagi MAXFIY KODni yashirish (egasi qarori (a), 2026-11-16) ----------
 * Ota-ona yozgan matn (merchant_trans_id, payerName, payerClass, payerPhone, Uzum so'rovi — raw) payments qatorida
 * saqlanadi va moliya rollariga (moliya menejeri, g'aznachi, kassir) ko'rinadi; kod esa claim_child orqali farzandni
 * ulashga yetadi. Shuning uchun bunday matn SAQLASHDAN (va debug logdan) OLDIN tekshiriladi: joriy yoki almashtirilgan
 * (student_code_prev) kod «[kod]» bo'ladi. Biriktirish ASL matn bilan ishlaydi, Click / Uzum'ga javob ham asl qiymatlarni
 * qaytaradi — faqat saqlanadigan nusxa va log yashiriladi.
 * Bo'lak — harf/raqamning uzluksiz qatori (lotin, kiril); bo'laklar QATORI — orasida ajratgich bo'lgan bo'laklar. Ajratgich: 1–2 ta
 * belgi (bo'sh joy, tab, «.», «,», «-», «_», «/») yoki 3 tagacha bo'sh joy belgisi (bo'sh joy, tab, yangi qator, bo'linmas bo'sh joy):
 * «3FA9 C21B 7D0E», «3FA9-C21B-7D0E», «3FA9  C21B  7D0E», «3FA9_C21B_7D0E», «3FA9/C21B/7D0E», «3FA9, C21B, 7D0E», qatorma-qator
 * yozilgan «3FA9⏎C21B⏎7D0E», «IQ-0042 3FA9C2 1B7D0E». Taqqoslash katta-kichik harfga sezgir emas; kodga o'xshash kiril harflari
 * (А, Б/В, С, Д, Е, Ф) va «O» harfi (nol o'rniga) ham hisobga olinadi.
 * Kod: kodga teng bo'lak yoki qator bo'laklari ulanganda undagi 12 belgili 0-9/A-F oyna (bitta uzun bo'lak ichida ham). Yashiriladigan
 * joy — kod va qatorda unga yondosh HEX-shaklli (normallangandan keyin faqat 0-9/A-F) bo'laklarning eng uzun ketma-ketligi, oradagi
 * ajratgichlar bilan BITTA «[kod]» (kodning bir belgisi farq qiladigan nusxasi ham ochiq qolmasin). IQ uslubidagi ID raqami (SID_IQ
 * taniydigan yozilishlar: «IQ-0042», «IQ+0043», «IQ = 0043», «ИҚ-0043» — kodIdNum) va hex bo'lmagan bo'lak (ism, so'z) o'zgarmaydi:
 * «IQ-0042 3FA9 C21B 7D0E» -> «IQ-0042 [kod]», «IQ+0043 3FA9 C21B 7D0E» -> «IQ+0043 [kod]», «3FA9C21B7D0E 3FA9C21B7D0F» -> «[kod]»,
 * «Sinov Ali 3FA9C21B7D0E» -> «Sinov Ali [kod]», «5A 3FA9C21B 7D0E» -> «[kod]», «IQ00423FA9C21B7D0E» -> «IQ0042[kod]» (kod bo'lak
 * o'rtasida bo'lsa — bo'lakning kod oldidagi / ortidagi qismi ham hex bo'lsagina u ham yashiriladi).
 * Bazadan o'qib bo'lmasa (xato) — o'qilmagan kalitlarga FAIL-CLOSED shakl qoidasi: 12 ta 0-9/A-F va kamida bitta harf A–F
 * (app.new_student_code har doim harfli kod beradi) — bo'lak ichida yoki aynan bo'lak chegaralaridagi guruh; telefon
 * («+998 90 123 45 67» — faqat raqam), sana, summa, sinf (5A) va IQ-0042 kabi ID tegilmaydi; harfi faqat boshidagi sinf nomidan
 * bo'lgan guruh ham («5A 998 90 123 45 67», «5-A 998 90 123 45 67», «A5 998 90 123 45 67», «11B 2026-11-16 1 500 000» — sinf va
 * undan keyingi faqat raqamli bo'laklar).
 * Eski yozuvlar uchun SQL tomoni (migration/payer-code-mask.sql: app.payer_codes_fix / app.payer_mask) — AYNAN shu qoida
 * (shakl qoidasi — faqat shu yerda: bazasiz holat uchun). */
const KOD_MASK = '[kod]';
const KOD_TOK = /[0-9A-Za-zА-Яа-яЁё]+/g;
// bo'laklar qatori: ajratgich — 1–2 ta [bo'sh joy, tab . , - _ /] yoki 3 tagacha bo'sh joy belgisi (yangi qator ham); SQL bilan bir xil
const KOD_RUN = /[0-9A-Za-zА-Яа-яЁё]+(?:(?:[ \t.,_\/-]{1,2}|[ \t\r\n\u00A0]{1,3})[0-9A-Za-zА-Яа-яЁё]+)*/g;
const KOD_LOOK = { 'А':'A','а':'A','Б':'B','б':'B','В':'B','в':'B','С':'C','с':'C','Д':'D','д':'D','Е':'E','е':'E','Ф':'F','ф':'F','О':'0','о':'0','O':'0','o':'0' };
const kodNorm = t => String(t).replace(/[АаБбВвСсДдЕеФфОоOo]/g, ch => KOD_LOOK[ch]).toUpperCase();
const KOD_WORD = /^[0-9A-Z]{5,16}$/, KOD_HEX12 = /^[0-9A-F]{12}$/;
const kodShape = w => KOD_HEX12.test(w) && /[A-F]/.test(w);
const KOD_CLASS = /^[0-9]{1,2}[A-F]$/;   // sinf nomiga o'xshash bo'lak (normallangan): «5A», «11B», kiril «5В» -> «5B»
const KOD_MAX_KEYS = 120;   // bitta yozuvdagi kalitlar chegarasi (bitta «in» so'roviga sig'sin); oshsa — shakl qoidasi (fail-closed)
// IQ-ID raqami (yashirishda «[kod]» ga qo'shilmaydi): raqam bilan boshlangan bo'lakdan oldingi matn IQ belgisi bilan tugaydi — SID_IQ
//   (pastda, biriktirish qoidasi) bilan bir xil: «IQ» + «-» / «_» / «–» / «—» (+ 2 tagacha bo'sh joy / «_» / «-») yoki oldida harf yo'q
//   «IQ», «ІQ», «IҚ», «ІҚ», «ИҚ», «ИК» (katta-kichik harf) + 3 tagacha boshqa belgi (atrofida bo'sh joylar): «IQ+0043», «IQ = 0043»,
//   «ИҚ-0043», «ІQ-0043». SQL app.payer_idnum bilan AYNAN bir xil bo'lishi uchun \p{L} / \p{N} / \s o'rniga ro'yxat (PostgreSQL regexida
//   \p{…} yo'q): U+0000–U+052F dagi (lotin, kiril, yunon) harf / son — SID_IQ (/iu) bilan aynan — va JS bo'sh joy belgilari. Belgi va
//   ajratgichlar 20 belgidan (UTF-16) oshmaydi: 40 belgilik oyna natijani o'zgartirmaydi (uzun matnda ham tez).
const KOD_L = 'A-Za-z\u00AA\u00B5\u00BA\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u02C1\u02C6-\u02D1\u02E0-\u02E4\u02EC\u02EE\u0345\u0370-\u0374' +
              '\u0376\u0377\u037A-\u037D\u037F\u0386\u0388-\u038A\u038C\u038E-\u03A1\u03A3-\u03F5\u03F7-\u0481\u048A-\u052F';
const KOD_N = '0-9\u00B2\u00B3\u00B9\u00BC-\u00BE', KOD_S = '\u0009-\u000D \u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF';
// belgilar: \u0406 / \u0456 — kiril І / і, \u049A / \u049B — Қ / қ, \u0418 / \u0438 — И / и, \u041A / \u043A — К / к
const KOD_IDPRE = new RegExp(`(?:[Ii][Qq][-_\u2013\u2014][${KOD_S}_-]{0,2}|(?:^|[^${KOD_L}])(?:[Ii][Qq]|[\u0406\u0456][Qq]|[Ii][\u049A\u049B]|` +
  `[\u0406\u0456][\u049A\u049B]|[\u0418\u0438][\u049A\u049B]|[\u0418\u0438][\u041A\u043A])(?:[${KOD_S}]{0,3}[^${KOD_L}${KOD_N}${KOD_S}]){0,3}[${KOD_S}]{0,3})$`, 'u');
const kodIdNum = (s, at) => /[0-9]/.test(s[at] || '') && KOD_IDPRE.test(s.slice(Math.max(0, at - 40), at));   // s[at] — bo'lak boshi
// Qator: bo'laklari (s/e — qatordagi o'rni, j — ulangan matndagi o'rni, u — katta harfda, n — normallangan), ulangan
//   normallangan matn J va J'ning har belgisi qatorning qaysi o'rnida (pos).
function kodRun(r){
  const toks = [], pos = [], re = new RegExp(KOD_TOK.source, 'g'); let J = '', m;
  while((m = re.exec(r))){ const t = m[0], n = kodNorm(t);
    toks.push({ s: m.index, e: m.index + t.length, j: J.length, u: t.toUpperCase(), n });
    for(let i = 0; i < t.length; i++) pos.push(m.index + i);
    J += n; }
  return { toks, J, pos };
}
// Qator uchun bazada qidiriladigan kalitlar (SQL app.payer_codes_fix «keys» bilan bir xil): 5–16 belgili bo'lak (katta harfda va
//   normallangan) va ulangan qatordagi har 12 belgili 0-9/A-F oyna.
function kodKeys(r, out){
  const { toks, J } = kodRun(r);
  for(const t of toks){ if(KOD_WORD.test(t.u)) out.add(t.u); if(KOD_WORD.test(t.n)) out.add(t.n); }
  for(let i = 0; i + 12 <= J.length; i++){ const w = J.slice(i, i + 12); if(KOD_HEX12.test(w)) out.add(w); }
}
// Satr va son qiymatlarini (obyekt/massiv ichida ham; kalitlar — provayderniki) yig'adi / almashtiradi.
function kodLeaves(v, acc){
  if(typeof v === 'string') acc.push(v);
  else if(typeof v === 'number') acc.push(String(v));
  else if(Array.isArray(v)) v.forEach(x => kodLeaves(x, acc));
  else if(v && typeof v === 'object') Object.keys(v).forEach(k => kodLeaves(v[k], acc));
  return acc;
}
function kodWalk(v, fn){
  if(typeof v === 'string') return fn(v);
  if(typeof v === 'number'){ const s = String(v), m = fn(s); return m === s ? v : m; }
  if(Array.isArray(v)) return v.map(x => kodWalk(x, fn));
  if(v && typeof v === 'object'){ const o = {}; for(const k of Object.keys(v)) o[k] = kodWalk(v[k], fn); return o; }
  return v;
}
// Yashiriladigan joyni KENGAYTIRADI (base — kod belgilari, oradagi ajratgichlar bilan): kod turgan bo'lakdan chapga va o'ngga
//   qatordagi HEX-shaklli (normallangan: faqat 0-9/A-F) bo'laklar ham — «3FA9C21B7D0E 3FA9C21B7D0F» -> «[kod]». Kod bo'lak o'rtasida
//   bo'lsa — bo'lakning kod oldidagi / ortidagi qismi ham hex bo'lsagina («AB3FA9…» -> «[kod]», «Kod3FA9…» -> «Kod[kod]»). To'xtaydi:
//   hex bo'lmagan bo'lakda (ism, so'z, «IQ») va IQ-ID raqamida (qatorda «IQ» dan keyingi yoki IQ belgisidan keyingi (kodIdNum: «IQ+0043»,
//   «ИҚ-0043», «IQ = 0043») faqat raqamli bo'lak; shunday bo'lakdagi kodning oldi — «IQ-00423FA9…» -> «IQ-0042[kod]»). s — butun matn,
//   off — qatorning undagi o'rni. SQL app.payer_mask bilan AYNAN bir xil.
function kodWiden(r, toks, base, s, off){
  const mk = new Uint8Array(r.length), at = new Int32Array(r.length).fill(-1);
  toks.forEach((t, k) => { for(let i = t.s; i < t.e; i++) at[i] = k; });
  const idPos = k => (k > 0 && toks[k - 1].u === 'IQ') || kodIdNum(s, off + toks[k].s);    // «IQ» yoki IQ belgisidan keyingi bo'lak
  const take = k => /^[0-9A-F]+$/.test(toks[k].n) && !(idPos(k) && /^[0-9]+$/.test(toks[k].n));
  for(let a = 0; a < r.length; a++){
    if(!base[a]) continue;
    let b = a; while(b + 1 < r.length && base[b + 1]) b++;
    const ka = at[a], kb = at[b]; let A = a, B = b;
    if(!idPos(ka) && /^[0-9A-F]*$/.test(toks[ka].n.slice(0, a - toks[ka].s))){ A = toks[ka].s; for(let k = ka - 1; k >= 0 && take(k); k--) A = toks[k].s; }
    if(/^[0-9A-F]*$/.test(toks[kb].n.slice(b + 1 - toks[kb].s))){ B = toks[kb].e - 1; for(let k = kb + 1; k < toks.length && take(k); k++) B = toks[k].e - 1; }
    for(let i = A; i <= B; i++) mk[i] = 1;
    a = b;
  }
  return mk;
}
// Bitta qatordagi kodlarni yashiradi. found — bazada topilgan kodlar (Map/Set); unknown(k) — k'ni bazadan tekshirib bo'lmadi;
//   exact — faqat kod belgilari, kengaytirmasdan va bo'sh joy bilan (kodBlank: ID tekshiruvi uchun); s, off — butun matn va qatorning
//   undagi o'rni (kodWiden: IQ-ID raqami).
function kodMaskRun(r, found, unknown, exact, s, off){
  const { toks, J, pos } = kodRun(r), base = new Uint8Array(r.length), starts = new Map(), ends = new Set(), idNum = new Set();
  const mark = (a, b) => { for(let i = a; i <= b; i++) base[i] = 1; };
  // Shakl qoidasi sinf + raqamlarni kod deb olmasin: oyna (J'da i dan) boshidagi bo'lak(lar) sinf nomi, qolganlari faqat raqam — A–F
  //   harfi faqat sinfdan: «5A» / «11B» / kiril «5В» (KOD_CLASS), «5-A» / «5 A» / «11-B» / «7 Д» (1–2 raqam + bitta harf; oyna shu
  //   harfdan boshlansa ham), «A5» (harf + 1–2 raqam): «5A 998 90 123 45 67», «5-A 998 90 123 45 67», «11-B 2026-11-16 1 500 000»,
  //   «9D 16.11.2026 15», «A5 998 90 123 45 67».
  const classLead = i => { let k = starts.get(i); const n = toks[k].n, one = /^[A-F]$/;
    if(one.test(n) && k > 0 && /^[0-9]{1,2}$/.test(toks[k - 1].n)) k++;                              // «5 A»ning harfi
    else if(/^[0-9]{1,2}$/.test(n) && k + 1 < toks.length && one.test(toks[k + 1].n)) k += 2;         // «5-A», «5 A»
    else if(KOD_CLASS.test(n) || /^[A-F][0-9]{1,2}$/.test(n)) k++;                                    // «5A», «A5»
    else return false;
    for(; k < toks.length && toks[k].j < i + 12; k++) if(!/^[0-9]+$/.test(toks[k].n)) return false;
    return true; };
  toks.forEach((t, k) => {
    starts.set(t.j, k); ends.add(t.j + t.n.length);
    // «IQ-0042» kabi ID'ning raqam qismi (harfli bo'lak + «-» + faqat raqam) — shakl qoidasida guruh boshi bo'lmaydi
    if(k && r[t.s - 1] === '-' && /^[0-9]+$/.test(r.slice(t.s, t.e)) && /^[A-Za-zА-Яа-яЁё]+$/.test(r.slice(toks[k - 1].s, toks[k - 1].e))) idNum.add(t.j);
    if(found.has(t.u) || found.has(t.n)) mark(t.s, t.e - 1);
    else if(unknown) for(let i = 0; i + 12 <= t.n.length; i++){ const w = t.n.slice(i, i + 12); if(kodShape(w) && unknown(w)){ mark(t.s, t.e - 1); break; } }
  });
  for(let i = 0; i + 12 <= J.length; i++){
    const w = J.slice(i, i + 12); if(!KOD_HEX12.test(w)) continue;
    // Bazadagi kod — istalgan o'rinda; shakl qoidasi — faqat bo'lak chegaralaridagi guruh («5A 998901234567» kabi aralash emas).
    if(found.has(w) || (unknown && starts.has(i) && ends.has(i + 12) && !idNum.has(i) && kodShape(w) && !classLead(i) && unknown(w))) mark(pos[i], pos[i + 11]);
  }
  const mk = exact ? base : kodWiden(r, toks, base, s, off), rep = exact ? ' ' : KOD_MASK;
  let out = '';
  for(let i = 0; i < r.length; i++){ if(!mk[i]) out += r[i]; else if(i === 0 || !mk[i - 1]) out += rep; }
  return out;
}
const kodMaskText = (s, found, unknown) => { s = String(s); return s.replace(KOD_RUN, (r, off) => kodMaskRun(r, found, unknown, false, s, off)); };
// Matndagi kodlar (faqat kod belgilari) bo'sh joy bilan almashtirilgan nusxa — ID qidirishda kodga yopishgan raqamlar ID'ga qo'shilmasin
//   («IQ00423FA9C21B7D0E» -> «IQ0042 »).
const kodBlank = (s, codes) => String(s).replace(KOD_RUN, r => kodMaskRun(r, codes, null, true));
// Berilgan qiymatlardagi (satr / obyekt) kodlarni bazadan aniqlab (ikki so'rov: joriy va eski kodlar), yashiruvchi funksiya
//   qaytaradi: mask(qiymat) -> nusxa. mask.owners — topilgan har kodning egasi (o'quvchi doc id) to'plami, mask.codes — topilgan
//   kodlar — biriktirish uchun (ownerSid); biror so'rov bajarilmagan bo'lsa — null (matnda tekshirilmay qolgan boshqa kod bo'lishi mumkin).
async function kodMasker(...vals){
  const keys = new Set();
  for(const s of kodLeaves(vals, [])) for(const r of (s.match(KOD_RUN) || [])) kodKeys(r, keys);
  const own = new Map();   // kod -> egalari
  const add = (code, sid) => { code = String(code || '').toUpperCase(); if(!keys.has(code)) return;
    if(!own.has(code)) own.set(code, new Set()); own.get(code).add(String(sid || '')); };
  let failed = keys.size > KOD_MAX_KEYS;
  if(keys.size && !failed){
    const ks = [...keys];
    // allSettled: bitta jadval o'qilmasa ham ikkinchisida topilgan kod yashiriladi; topilmagan kalitlarga — shakl qoidasi.
    const [a, b] = await Promise.allSettled([db.collection('student_codes').where('code', 'in', ks).get(),
                                             db.collection('student_code_prev').where('code', 'in', ks).get()]);
    if(a.status === 'fulfilled') (a.value.docs || []).forEach(d => add((d.data() || {}).code, d.id)); else { failed = true; codeReadErr('student_codes', a.reason); }
    if(b.status === 'fulfilled') (b.value.docs || []).forEach(d => add((d.data() || {}).code, (d.data() || {}).studentDocId)); else { failed = true; codeReadErr('student_code_prev', b.reason); }
  }
  const unknown = failed ? (k => !own.has(k)) : null;
  const mask = v => kodWalk(v, s => kodMaskText(s, own, unknown));
  mask.owners = failed ? null : new Set([...own.values()].flatMap(x => [...x]));
  mask.codes = failed ? null : new Set(own.keys());
  mask.own = failed ? null : own;   // kod -> egalari (aniq kod qoidasi: matndagi boshqa kodlar ham shu o'quvchinikimi)
  mask.found = own; mask.unknown = unknown;   // o'qib bo'lmagan holatda ham: topilgan kodlar va tekshirilmagan kalit (onlyOwnCodes)
  return mask;
}
const maskPayer = async v => (await kodMasker(v))(v);
// Telefon (+ ism) va faktura ID qoidalari uchun: matndagi BARCHA kodlar faqat docs (o'quvchi doc id'lari) egasiniki-mi? mk — kodMasker
//   natijasi, fields — matn maydonlari (merchant_trans_id, sinf), phone — telefon maydoni. Kod jadvallari o'qilgan bo'lsa — egalar docs
//   ichida. O'qib bo'lmasa (yoki kalit juda ko'p) — topilgan kodlar egalari docs ichida VA kodga o'xshash tekshirilmagan kalit yo'q: 12 ta
//   0-9/A-F (normallangan) — matn maydonlarida (faqat raqamli eski kod ham) yoki telefon maydonida harfli (kodShape). Faqat telefon
//   maydonidagi raqamli kalit (telefonning o'zi) va ism so'zlari kod bo'la olmaydi — ular rad etishga sabab emas.
function onlyOwnCodes(mk, docs, fields, phone){
  if(mk.owners) return [...mk.owners].every(o => docs.has(o));
  for(const os of mk.found.values()) for(const o of os) if(!docs.has(o)) return false;
  const fk = new Set(), pk = new Set();
  for(const s of fields) for(const r of (String(s || '').match(KOD_RUN) || [])) kodKeys(r, fk);
  for(const r of (String(phone || '').match(KOD_RUN) || [])) kodKeys(r, pk);
  return ![...fk].some(k => KOD_HEX12.test(k) && mk.unknown(k)) && ![...pk].some(k => kodShape(k) && mk.unknown(k));
}
async function unpaidInvoices(sid){
  try{ const snap = await db.collection('invoices').where('studentId','==',String(sid)).get();
       return (snap.docs || []).map(d=>d.data())
         .filter(x=>x && x.status!=='paid' && x.status!=='canceled' && x.status!=='reversed')
         .sort((a,b)=>String(a.month||a.id||'').localeCompare(String(b.month||b.id||''))); }
  catch(e){ return []; }
}
// Telefonni normallashtiradi: faqat raqamlar, oxirgi 9 ta (+998/bo'sh joy farqi muhim emas).
const normPhone = p => String(p||'').replace(/\D/g,'').slice(-9);
// Kiril <-> Lotin: ota-ona to'lovда ismни/sinfни ISTALGAN alifboда yozса ham to'lov AYNAN
//   o'sha o'quvchiga tushsin. Ikkala tomon ham UMUMIY "translit kalit"га keltiriladi
//   (kiril->lotin + iotli unlilar folding), so'ng solishtiriladi.
//   Misol: "Хадичахон 6 б" == "Xadichaxon 6b",  "Тиргунбоева" == "Tirgunboyeva".
const CYR2LAT = {
  'а':'a','б':'b','в':'v','г':'g','д':'d','е':'e','ё':'yo','ж':'j','з':'z','и':'i','й':'y',
  'к':'k','л':'l','м':'m','н':'n','о':'o','п':'p','р':'r','с':'s','т':'t','у':'u','ф':'f',
  'х':'x','ц':'ts','ч':'ch','ш':'sh','щ':'sh','ъ':'','ы':'i','ь':'','э':'e','ю':'yu','я':'ya',
  'ў':'o','қ':'q','ғ':'g','ҳ':'h'   // o'zbekcha maxsus harflar
};
const translit = s => {
  let t = String(s||'').toLowerCase();
  t = t.replace(/[Ѐ-ӿ]/g, ch => Object.prototype.hasOwnProperty.call(CYR2LAT, ch) ? CYR2LAT[ch] : ch);  // kiril -> lotin
  // Iotli unlilar / й — ikkala alifbo bir xil ko'rinsin (е≈ye, ё≈yo, ю≈yu, я≈ya):
  t = t.replace(/yo/g,'o').replace(/yu/g,'u').replace(/ya/g,'a').replace(/ye/g,'e').replace(/yi/g,'i');
  t = t.replace(/kh/g,'x');                    // ruscha "kh" -> o'zbekcha "x"
  t = t.replace(/[^a-z0-9\s]/g,'');            // apostrof/tinish belgilar olib tashlanadi (o' -> o, g' -> g)
  return t;
};
const normTxt = s => translit(s).replace(/\s+/g,' ').trim();
const normClass = s => translit(s).replace(/\s+/g,'');
// Ism mosligi — sb/name-match.js («Biriktirish» oynasidagi «Ehtimol shu o'quvchi» takliflari bilan BIR XIL ball: kiril / lotin,
//   x↔h, o↔u, qo'sh harf, «-xon», otasining ismi va «o'g'li / qizi»). Avval faqat bitta so'z (≥3 harf) to'liq mos kelishi
//   tekshirilardi: «Mahammadsinova Hadicha» ↔ «Muhammadsinova Xadicha» rad etilar, familiyasi bir xil BOSHQA farzand esa «mos»
//   deb o'tardi. Avtomatik biriktirish chegaralari:
//   NAME_OK     — telefoni mos o'quvchining ismi kamida shuncha mos bo'lsa biriktiriladi (75% — takliflardagi «yuqori moslik»);
//   NAME_GAP    — bir telefonli aka-uka orasida eng mosi ikkinchisidan kamida shuncha yuqori bo'lsin (aks holda — sinf / qo'lda);
//   NAME_BETTER — yozilgan ism telefoni mos BO'LMAGAN boshqa o'quvchiga (masalan kartasida telefon yo'q aka-uka) shuncha
//   ko'proq mos bo'lsa — telefon egasiga biriktirilmaydi, qo'lda tanlanadi.
const NM = require('../sb/name-match.js');
//   NAME_WEAK   — kuchsiz moslikda (weakName) «boshqa o'quvchi» shu balldan boshlab ko'riladi (60% — takliflar oynasidagi chegara).
const NAME_OK = 0.75, NAME_GAP = 0.15, NAME_BETTER = 0.05, NAME_WEAK = 0.6;
// KUCHSIZ moslik (ball NAME_OK dan past): telefon egasining FAMILIYASI yoki ISMI yozilgan — ota-onaning o'z ismi («Sinovov Rustam» ↔
//   Sinovov Jasur) yoki faqat bolaning ismi. Qarindoshlik so'zi («qizi», «o'g'li»), izoh so'zlari va yolg'iz otasining ismi moslik EMAS:
//   ular ko'p bolada bir xil, matnda esa boshqa bolaning ismi turgan bo'lishi mumkin. Shubha bo'lsa — '' (qo'lda biriktiriladi):
//   - yozilgan otasining ismi («X qizi / o'g'li») o'quvchinikidan boshqa — boshqa bola;
//   - familiya mos, lekin otasining ismi bilan to'liq ism yozilgan va ism boshqa («… Botir qizi», «… Botirovna») — boshqa bola;
//   - faqat ism mos, yonida esa o'quvchi yozuvida yo'q so'z (boshqa familiya) bor — adash.
//   Qaytadi: 'surname' | 'given' | ''. shares(…) — matn va yozuvda umumiy so'z (otasining ismi ham; qarindoshlik so'zlarisiz) bormi.
const PATR_WORD = /(^|\s)(qizi|kizi|o'?g'?li|u'?g'?li|o'?g'?il)(?=\s|$)/g, PATR_RU = /(vich|vna|ichna)(?=\s|$)/;
const FATHER = /([a-z']+)\s+(?:qizi|kizi|o'?g'?li|u'?g'?li|o'?g'?il)(?=\s|$)/g;
const SURNAME_FORM = /(ov|ova|ev|eva)$/;
const noPatr = s => NM.toLatin(s).replace(PATR_WORD, ' ');           // «qizi» / «o'g'li» so'zisiz (undan oldingi ism qoladi)
const nameWords = s => NM.normalizeName(noPatr(s)).split(' ').filter(w => w.length >= 3);
// bir so'zning ikki yozilishi: normalizeName (x↔h, qo'sh harf) ustiga o ↔ o' va apostrof farqisiz
const wordKey = w => String(w).replace(/'/g, '').replace(/u/g, 'o'), sameWord = (a, b) => wordKey(a) === wordKey(b);
const shares = (name, rec) => { const rw = nameWords(rec); return nameWords(name).some(w => rw.some(o => sameWord(w, o))); };
function weakName(name, rec){
  const base = NM.normalizeName(rec).split(' ').filter(Boolean);
  if(base.length > 2 && PATR_RU.test(base[base.length - 1])) base.pop();
  const two = base.slice(0, 2);                                    // familiya va ism (otasining ismisiz; tartibi har xil bo'lishi mumkin)
  if(!two.length) return '';
  const si = two.length > 1 && !SURNAME_FORM.test(two[0]) && SURNAME_FORM.test(two[1]) ? 1 : 0, sur = two[si], given = two[1 - si] || '';
  const recWords = nameWords(rec), inRec = w => recWords.some(o => sameWord(w, o)), lat = NM.toLatin(name);
  const typed = NM.nameTokens(name, rec).filter(w => w.length >= 3);   // izoh so'zlari va «X qizi / o'g'li» dagi X siz
  const fathers = [...lat.matchAll(FATHER)].map(m => NM.normalizeName(m[1])).filter(w => w.length >= 3);
  if(recWords.length > 2 && fathers.some(w => !inRec(w))) return '';
  const strange = typed.filter(w => !inRec(w));                    // o'quvchi yozuvida yo'q so'zlar
  const surForm = SURNAME_FORM.test(sur) && sur.length >= 4, words = surForm ? nameWords(name) : typed;
  if(sur.length >= 3 && words.some(w => sameWord(w, sur))) return strange.length && (fathers.length || PATR_RU.test(lat)) ? '' : 'surname';
  // Otasi qizi uchun o'z ismini yozgan («Sinovov Rustam» ↔ Sinovova Lola Rustam qizi): familiya erkakcha shaklda VA otasining ismi mos
  if(surForm && /a$/.test(sur)){ const m = sur.slice(0, -1);
    if(typed.some(w => sameWord(w, m)) && typed.some(inRec) && strange.every(w => sameWord(w, m))) return 'surname'; }
  return given.length >= 3 && typed.some(w => sameWord(w, given)) && !strange.length ? 'given' : '';
}
// Yozilgan sinfdagi raqam (0–11) — «6b», «6-sinf B», «6 б» -> 6; raqam yo'q yoki noto'g'ri («xxx») -> null.
const typedGrade = k => { const m = translit(k).match(/\d{1,2}/); const g = m ? Number(m[0]) : NaN; return (g >= 0 && g <= 11) ? g : null; };
// Shu telefondan avval biriktirilgan Click to'lovlari egalari (kanonik studentId): matched, holati applied / paid — xodim qo'lda
//   biriktirgani ham, kod / telefon bilan avtomatik biriktirilgani ham. Faqat oxirgi HISTORY_DAYS kun va kerakli ustunlar o'qiladi
//   (jadval yillar davomida o'sadi). O'qib bo'lmasa — bo'sh (faqat karta telefoni bilan, avvalgidek).
const HISTORY_DAYS = 730;
async function historySids(ph){
  const out = new Set();
  try{
    const since = new Date(Date.now() - HISTORY_DAYS * 864e5).toISOString();
    const snap = await db.collection('payments').where('provider', '==', 'click').where('matched', '==', true)
      .where('createdAt', '>=', since).select('studentId', 'payerPhone', 'status').get();
    for(const d of snap.docs){ const x = d.data() || {}, sid = String(x.studentId || '').trim();
      if(sid && (x.status === 'applied' || x.status === 'paid') && normPhone(x.payerPhone) === ph) out.add(sid); }
  }catch(e){}
  return out;
}
// Telefon (+ ism / sinf) bo'yicha o'quvchini topadi. Telefon nomzodlari: (1) o'quvchi kartasidagi ota-ona telefoni (student_private:
//   parentPhone / parentPhone2) va (2) shu telefondan avval biriktirilgan to'lovlar egalari (historySids) — xodim to'lovni bir marta
//   qo'lda biriktirsa, shu telefondan keyingi to'lov (ism mos bo'lsa) o'zi biriktiriladi, kartaga telefon yozilmagan bo'lsa ham.
// Qaytadi: { status:'ok', studentId (doc id), how:'name'|'overlap'|'class', src:'card'|'history' }
//   yoki { status:'notfound'|'ambiguous'|'nophone'|'error', why, n } — why (sababi «Biriktirilmagan to'lovlar»da ko'rsatiladi):
//   'nophone' — telefon yozilmagan; 'phone' — telefon hech bir kartada / biriktirilgan to'lovda yo'q; 'noname' — ism yozilmagan;
//   'name' — telefon egasining ismi mos emas; 'other' — yozilgan ism BOSHQA o'quvchiga ko'proq mos; 'siblings' — bir telefonli
//   bir nechta o'quvchi, ism / sinf bilan ajratib bo'lmadi; 'error' — bazani o'qib bo'lmadi. n — telefoni mos o'quvchilar soni.
async function findStudentByPhone(phone, name, klass){
  const ph = normPhone(phone); if(ph.length < 7) return { status:'nophone', why:'nophone', n:0 };
  // Uchala o'qish parallel (Click javob kutish vaqti cheklangan). student_private yoki students o'qilmasa — xato (telefon / ism
  //   tekshirib bo'lmadi; «telefon topilmadi» deb noto'g'ri sabab ko'rsatilmasin). O'quvchilar (ism/sinf tekshiruvi) — nomzod BITTA
  //   bo'lsa ham kerak: bir xil telefonli (aka-uka yoki xato kiritilgan) boshqa bolaning to'lovi shu bolaga ko'r-ko'rona tushmasin.
  //   To'lov tarixi o'qilmasa — faqat karta telefoni bilan (historySids bo'sh qaytaradi).
  const rows = c => db.collection(c).get().then(s => s.docs.map(d => ({ id:d.id, ...(d.data()||{}) })));
  const [privs, studs, hist] = await Promise.all([rows('student_private').catch(() => null), rows('students').catch(() => null), historySids(ph)]);
  if(!privs || !studs) return { status:'error', why:'error', n:0 };
  const cardIds = new Set(privs.filter(x => normPhone(x.parentPhone) === ph || normPhone(x.parentPhone2) === ph).map(x => String(x.id)));
  const histIds = new Set();
  if(hist.size) for(const s of studs){ const sid = String(s.studentId || '').trim() || String(s.id); if(hist.has(sid) || hist.has(String(s.id))) histIds.add(String(s.id)); }
  const ids = new Set([...cardIds, ...histIds]);
  const cand = studs.filter(s => ids.has(String(s.id)));
  if(!cand.length) return { status:'notfound', why:'phone', n:0 };
  const src = s => cardIds.has(String(s.id)) ? 'card' : 'history';
  const nm = normTxt(name), kl = normClass(klass), g = typedGrade(klass);
  // Ism YO'Q -> ko'r-ko'rona telefonga ishonmaymiz (bir xil / xato terilgan telefon boshqa oilaga tegishli bo'lishi mumkin) ->
  //   admin qo'lda biriktiradi (biriktirilmagan ro'yxatda telefon ko'rinadi, bir bosishda ulanadi).
  if(!nm) return { status:'ambiguous', why:'noname', n:cand.length };
  // Yozilgan ism butun maktab bo'yicha: eng mos o'quvchilar (NAME_OK dan yuqori) — «boshqa o'quvchiga ko'proq mos» tekshiruvi.
  //   Hammasi (limitsiz): ism bo'yicha sinf yoki familiya bilan tanlangan nomzoddan yuqori turgan har bir boshqa o'quvchi ko'rinsin.
  const named = studs.filter(s => s && s.name);
  const top = NM.rankByName(name, named, { minName: NAME_OK, limit: named.length || 1 });
  const simOf = s => NM.nameSimilarity(name, s.name);
  const betterOther = (s, v) => top.some(x => !ids.has(String(x.item.id)) && x.nameScore > v + NAME_BETTER);
  // Kuchsiz moslikda ehtiyotkorroq: takliflar oynasida (60% dan) ko'rinadigan boshqa o'quvchi ham hisobga olinadi.
  const betterOtherWeak = (s, v) => NM.rankByName(name, named, { minName: NAME_WEAK, limit: named.length || 1 })
    .some(x => !ids.has(String(x.item.id)) && x.nameScore > v + NAME_BETTER);
  // Yozilgan sinf raqami telefon egasinikiga zid (masalan «6b» — o'quvchi 9-sinfda): familiya bo'yicha (kuchsiz) moslikda — boshqa farzand.
  const gradeClash = s => { const sg = (s.grade == null || s.grade === '') ? NaN : Number(s.grade); return g != null && Number.isFinite(sg) && sg !== g; };
  const ok = (s, how) => ({ status:'ok', studentId: s.id, how, src: src(s) });
  if(cand.length === 1){
    const c = cand[0], v = simOf(c);
    if(betterOther(c, v)) return { status:'ambiguous', why:'other', n:1 };
    if(v >= NAME_OK) return ok(c, 'name');
    // Kuchsiz moslik: familiya / ism (weakName) — sinf raqami zid bo'lmasa va ism boshqa o'quvchiga ko'proq mos bo'lmasa.
    if(weakName(name, c.name) && !gradeClash(c)) return betterOtherWeak(c, v) ? { status:'ambiguous', why:'other', n:1 } : ok(c, 'overlap');
    return { status:'ambiguous', why:'name', n:1 };
  }
  // Aka-uka (bir telefon) — ism / sinf bilan ajratamiz.
  const exact = cand.filter(s => normTxt(s.name) === nm);                                                 // (1) to'liq ism
  if(exact.length === 1) return ok(exact[0], 'name');
  let hit = null, how = '';
  const sc = cand.map(s => ({ s, v: simOf(s) })).sort((a, b) => b.v - a.v);                               // (2) ism mosligi
  if(sc[0].v >= NAME_OK && sc[0].v - sc[1].v >= NAME_GAP){ hit = sc[0].s; how = 'name'; }
  if(!hit){ const ov = cand.filter(s => weakName(name, s.name) && !gradeClash(s)), one = ov.length === 1 ? ov[0] : null;
    // familiya bo'yicha — boshqa aka-ukada ham umumiy so'z (masalan otasining ismi) bo'lmasa; aynan ismi yozilgan bola — o'zi ajraladi
    if(one && (weakName(name, one.name) === 'given' || !cand.some(s => s !== one && !gradeClash(s) && shares(name, s.name)))){ hit = one; how = 'overlap'; } }   // (3) familiya / ism
  // (4) sinf — faqat matnda ism yozilmagan («oylik uchun») yoki shu bolaning familiyasi / ismi bo'lsa: boshqa bolaning ismi yozilgan
  //   to'lov sinfi bir xil bo'lgani uchun aka-ukaning biriga tushmasin.
  if(!hit && kl){ const byCls = cand.filter(s => normClass(String(s.grade||'') + (s.classLetter || s.track || '')) === kl && (!NM.wroteName(name, s.name) || weakName(name, s.name))); if(byCls.length === 1){ hit = byCls[0]; how = 'class'; } }
  if(hit){
    if((how === 'name' ? betterOther : betterOtherWeak)(hit, simOf(hit))) return { status:'ambiguous', why:'other', n:cand.length };
    return ok(hit, how);
  }
  return { status:'ambiguous', why:'siblings', n:cand.length };
}

// KANONIK o'quvchi kaliti: student_codes / student_private hujjat id'si = students.id (doc _id), butun moliya
//   (invoices / student_credit / to'lov tarixi / Moliya tekshiruvi) esa students.studentId (IQ-xxxx) bilan
//   ishlaydi. payments.studentId'ga doc _id yozilsa: Moliya tekshiruvi bir o'quvchini IKKIGA bo'lib
//   ko'rsatardi va «🔧 Qo'llash» o'sha pulni IKKINCHI marta qo'llardi; to'lov tarixi/chekda ko'rinmasdi.
//   apply_payment (audit-7) bilan bir xil qoida: id YOKI studentId mos -> studentId (bo'sh bo'lsa id).
async function canonSid(sid){
  sid = String(sid||'').trim(); if(!sid) return sid;
  try{ const d = await db.collection('students').doc(sid).get();
       if(d.exists){ const x = d.data()||{}; return String(x.studentId||'').trim() || sid; } }catch(e){}
  return sid;   // doc id emas -> allaqachon studentId (yoki noma'lum) — o'zgarishsiz
}
// Foydalanuvchi yozgan ID (IQ-xxxx yoki doc id) + kod: kod hujjati students.id bilan kalitlangan, shuning uchun
//   IQ-xxxx berilsa avval o'quvchining doc id'sini topamiz (import qilinganlarda id != studentId).
async function codeMatchesAny(idOrSid, code){
  if(await codeMatches(idOrSid, code)) return true;
  try{ const q = await db.collection('students').where('studentId','==',String(idOrSid)).get();
       for(const d of (q.docs||[])){ if(String(d.id) !== String(idOrSid) && await codeMatches(String(d.id), code)) return true; } }catch(e){}
  return false;
}
// O'quvchi hozir MAVJUDmi (doc id yoki studentId bo'yicha)? O'chirilgan o'quvchining kodi (student_codes qatori) qolib
//   ketgan bo'lishi mumkin — u bilan kelgan to'lov «arvoh» kalitga avans bo'lib tushib, biriktirilmagan navbatda ham
//   ko'rinmasdi. Mavjud bo'lmasa kod mos deb hisoblanmaydi (to'lov telefon yo'liga / qo'lda biriktirishga o'tadi).
async function studentExists(x){
  x = String(x||'').trim(); if(!x) return false;
  try{ const d = await db.collection('students').doc(x).get(); if(d.exists) return true; }catch(e){}
  try{ const q = await db.collection('students').where('studentId','==',x).get(); return (q.docs||[]).length > 0; }catch(e){ return false; }
}
// merchant_trans_id (+ Click paramlari) dan o'quvchini aniqlaydi.
// Qaytadi: { sid, via } — via: 'code' | 'phone' | (topilmasa) 'notfound'/'ambiguous'/'nophone'/'code_conflict'.
//   sid — DOIM kanonik (students.studentId). Kod bo'yicha topilgan o'quvchi — matnda (merchant_trans_id, telefon, sinf) BOSHQA
//   o'quvchi tilga olinmagan (otherStudentInText — kod egasi qoidasi bilan bir xil) va matndagi BARCHA kodlar (kodMasker egalari)
//   shu o'quvchiniki bo'lsagina; aks holda kod qoidasi o'tkaziladi (ikki o'quvchining kodi — kod egasi qoidasi ham rad etadi).
//   Telefon (+ ism) bo'yicha topilgan o'quvchi ham — matndagi kod(lar) faqat o'shaniki (onlyOwnCodes; kodlarni o'qib bo'lmasa — kodga
//   o'xshash bo'lak yo'q) va matnda BOSHQA o'quvchi (doc id / IQ-ID) tilga olinmagan bo'lsa; aks holda (yoki tekshirib bo'lmasa) —
//   'code_conflict': ism / telefon bir o'quvchini, kod yoki ID boshqasini ko'rsatadi -> biriktirilmaydi (kod egasi va faktura ID
//   qoidalari ham ishlamaydi), Direktor qo'lda biriktiradi.
async function attributeStudent(mti, params){
  mti = String(mti||'').trim();
  const ph = (params && (params.param3 || params.phone)) || '';   // Click: param3 = telefon, param2 = sinf
  const texts = [mti, ph, params && params.param2];
  let mk0 = null; const masker = async () => mk0 || (mk0 = await kodMasker(...texts));
  // Matndagi BARCHA kodlar faqat docs (o'quvchi doc id'lari) egasiniki-mi? O'qib bo'lmasa — yo'q (fail-closed).
  const onlyOwn = async docs => { const mk = await masker(); return !!mk.owners && [...mk.owners].every(o => docs.has(o)); };
  const solo = async (key, sid, code) => { const mk = await masker(), docs = mk.own && mk.own.get(String(code).toUpperCase());
    return !!docs && await onlyOwn(docs) && (await otherStudentInText(texts, key, sid, new Set([code, ...mk.codes]))) === false; };
  const raw = mti.split(/[\s*\/+#:.,;|]+/).filter(Boolean), parts = raw.map(x => x.toUpperCase());
  if(parts.length >= 2){                                     // ID + kod (har ikki tartib)
    for(const [i, j] of [[0, 1], [1, 0]]){
      // doc id katta-kichik harfga SEZGIR (import qilingan Firebase id, masalan fbX9kQ2) — avval asl yozilishi bilan;
      //   studentId (IQ-xxxx) va katta harfli doc id — katta harfda (avvalgidek).
      if(raw[i] !== parts[i] && await codeMatches(raw[i], parts[j])){ const sid = await canonSid(raw[i]); if(await studentExists(sid) && await solo(raw[i], sid, parts[j])) return { sid, via:'code' }; }
      if(await codeMatchesAny(parts[i], parts[j])){ const sid = await canonSid(parts[i]); if(await studentExists(sid) && await solo(parts[i], sid, parts[j])) return { sid, via:'code' }; }
    }
  } else if(parts.length === 1 && /^[A-Z0-9]{5,16}$/.test(parts[0])){   // faqat kod (kod-shaklli bo'lsa; hozirgi kodlar 12 belgi — audit-4/gen_student_code; topilmasa telefon bo'yicha davom etadi)
    const s = await studentIdByCode(parts[0]);
    if(s){ const sid = await canonSid(s); if(await studentExists(sid) && await solo(s, sid, parts[0])) return { sid, via:'code' }; }
  }
  // Ism solishtirishda matndagi kod xalaqit bermasin: «Sinov Bobur KOD» -> to'liq ism «Sinov Bobur» (aka-ukani ajratadi; kod kimniki —
  //   pastda tekshiriladi).
  let name = mti;
  if(normPhone(ph).length >= 7) name = kodBlank(mti, (await masker()).found);
  const r = await findStudentByPhone(ph, name, params && params.param2);
  if(r.status === 'ok'){
    const mk = await masker(), doc = String(r.studentId), sid = await canonSid(doc);
    // matnda boshqa o'quvchining kodi (yoki tekshirilmagan kodga o'xshash bo'lak) yoki boshqa o'quvchining ID'si — qo'lda
    if(!onlyOwnCodes(mk, new Set([doc]), [mti, params && params.param2], ph)
       || (await otherStudentInText(texts, doc, sid, new Set(mk.found.keys()))) !== false) return { sid: null, via: 'code_conflict' };
    return { sid, via:'phone', how: r.how, src: r.src };
  }
  return { sid: null, via: r.status, why: r.why, n: r.n };
}
// Kod EGASI bo'yicha biriktirish — faqat yuqoridagi qoidalar o'quvchi topmaganda (kod kiril / «O» harfli yoki guruhlab yozilgan):
//   matndagi BARCHA kodlar (kodMasker topgan — joriy yoki eski) BITTA o'quvchiniki, o'quvchi mavjud va matnda BOSHQA o'quvchi
//   tilga olinmagan bo'lsa (otherStudentInText) — o'sha o'quvchi (kanonik studentId), aks holda null. Kodi matnda bo'lmagan
//   o'quvchiga hech qachon biriktirilmaydi (egalar faqat matndagi kodlardan). mk — kodMasker natijasi (owners, codes).
async function ownerSid(mk, ...texts){
  const owners = mk && mk.owners;
  if(!owners || owners.size !== 1) return null;
  const doc = [...owners][0], sid = await canonSid(doc);
  if(!sid || !(await studentExists(sid))) return null;
  return (await otherStudentInText(texts, doc, sid, mk.codes)) === false ? sid : null;   // boshqa o'quvchi yoki o'qib bo'lmadi — yo'q
}
// Click «{sid}__{oy}» (aniq faktura ID, fakturasi topilmagan — o'chirilgan / oy noto'g'ri) bo'yicha biriktirish — telefon / ism qoidasi
//   'code_conflict' bermaganda (chaqiruvchi tekshiradi): sid'ning to'lanmagan fakturasi bor, matndagi BARCHA kodlar shu o'quvchiniki
//   (onlyOwnCodes) va matnda BOSHQA o'quvchi (doc id / IQ-ID) tilga olinmagan bo'lsa — sid, aks holda null (qo'lda): «IQ-0050__2026-08
//   <boshqa o'quvchining kodi>» B ga tushmaydi. mk — kodMasker(mti, phone, klass) natijasi.
async function invoiceIdSid(mk, mti, phone, klass){
  const sid = mti.split('__')[0]; if(!sid || !(await unpaidInvoices(sid)).length) return null;
  const docs = new Set();   // matndagi kodlar egalaridan shu o'quvchiniki (doc id != studentId bo'lishi mumkin)
  for(const os of mk.found.values()) for(const o of os) if((await canonSid(o)) === sid) docs.add(o);
  if(!onlyOwnCodes(mk, docs, [mti, klass], phone)) return null;
  return (await otherStudentInText([mti, phone, klass], sid, await canonSid(sid), new Set(mk.found.keys()))) === false ? sid : null;
}
// IQ uslubidagi o'quvchi ID'si matnning istalgan joyida: (1) «IQ» + «-» / «_» / «–» / «—» + raqam — oldida harf bo'lsa ham
//   («IQ-0042», «iq_0042», «IQ-0042'…», «IQ-0042-KOD», «5AIQ-0042»); (2) so'z boshidagi (oldida harf yo'q) «IQ» yoki kiril harfli
//   «ІQ», «IҚ», «ІҚ», «ИҚ», «ИК» — raqam bilan orasida 3 tagacha istalgan belgi (harf va raqamdan boshqa; atrofidagi bo'sh joylar
//   sanalmaydi): «IQ0042», «IQ 0042», «IQ,0042», «IQ(0042)», «IQ'0042», «IQ\0042», «IQ  -  0042», «№IQ-0042», «ИҚ-0042». Harfga
//   yopishgan (2)-shakl — ID emas: ism oxiridagi «…iq» («Rafiq 3FA9…», «Sodiq 0042 …»); shu sabab «AliIQ0042», «5AIQ0042» kabi
//   yozilgan boshqa o'quvchi ID'si ham tanilmaydi (qabul qilingan qoldiq xavf — payments/README.md).
const SID_IQ = /(?:IQ[-_–—][\s_-]{0,2}|(?<!\p{L})(?:IQ|ІQ|IҚ|ІҚ|ИҚ|ИК)(?:\s{0,3}[^\p{L}\p{N}\s]){0,3}\s{0,3})([0-9]+)/giu;
// Matnda BOSHQA o'quvchi tilga olinganmi (kod bo'yicha biriktirishdan oldin)? texts — to'lovchi matnlari, doc — egasining doc id'si
//   (yoki yozilgan kaliti), sid — kanonik studentId, codes — matndagi kodlar (Set). Nomzodlar (3–64 belgi, asl va katta harfda):
//   (1) attributeStudent bo'lgichi bilan bo'laklar; (2) harf / raqam / «-» dan boshqa belgida bo'lingan qismlarning «-» bilan
//   ulangan 1–4 bo'lakli har ketma-ketligi («IQ-0043-KOD» -> «IQ-0043», «0043-KOD», …). Bazada (bitta so'rov juft: students.id —
//   katta-kichik harfga sezgir, studentId — katta harfda) egasidan boshqa o'quvchiga mos nomzod -> true. (3) Kodlar olib tashlangan
//   matndagi har IQ-ID (SID_IQ) egasining o'z studentId'si bo'lmasa (bazada yo'q ID ham) -> true. Nomzod juda ko'p (KOD_MAX_KEYS
//   dan ortiq) yoki o'qib bo'lmasa -> null. Aks holda false. So'rovga faqat ID belgilaridan (harf, raqam, «-», «_») iborat nomzod
//   boradi: qo'shtirnoq / qavsli bo'lak «in» ro'yxatini buzmasin (uning toza qismlari (2) da bor).
// IQ-ID raqami qiymat bo'yicha solishtiriladi: ota-ona «IQ-42» deb yozsa ham «IQ-0042» egasiniki (boshida nollar — farqsiz).
const iqNum = n => String(n).replace(/^0+(?=[0-9])/, '');
async function otherStudentInText(texts, doc, sid, codes){
  const cand = new Set(), iq = new Set();
  const add = x => { if(x.length >= 3 && x.length <= 64 && /^[0-9A-Za-zА-Яа-яЁё_-]+$/.test(x)){ cand.add(x); cand.add(x.toUpperCase()); } };
  for(const t0 of texts){
    const t = String(t0 || ''); if(!t) continue;
    t.split(/[\s*\/+#:.,;|]+/).forEach(add);
    for(const ch of t.split(/[^0-9A-Za-zА-Яа-яЁё-]+/)){
      const ps = ch.split('-');
      for(let i = 0; i < ps.length; i++) if(ps[i]) for(let j = i; j < ps.length && j < i + 4; j++) if(ps[j]) add(ps.slice(i, j + 1).join('-'));
    }
    for(const m of kodBlank(t, codes || new Set()).matchAll(SID_IQ)) iq.add(iqNum(m[1]));
  }
  const own = new Set();
  for(const k of [doc, sid]){ const m = /^IQ[-_ ]?([0-9]+)$/i.exec(String(k || '').trim()); if(m) own.add(iqNum(m[1])); }
  for(const n of iq) if(!own.has(n)) return true;          // egasinikidan boshqa (yoki bazada yo'q) IQ-ID; «IQ-42» = «IQ-0042»
  if(!cand.size) return false;
  if(cand.size > KOD_MAX_KEYS) return null;
  let docs;
  try{
    const ks = [...cand];
    const [a, b] = await Promise.all([db.collection('students').where('id', 'in', ks).get(),
                                      db.collection('students').where('studentId', 'in', ks.filter(x => x === x.toUpperCase())).get()]);
    docs = [...(a.docs || []), ...(b.docs || [])];
  }catch(e){ return null; }
  for(const d of docs){ const id = String(d.id), s = String((d.data() || {}).studentId || '').trim() || id; if(id !== String(doc) && s !== sid) return true; }
  return false;
}

// To'lov summasini o'quvchi BALANSIGA qo'llaydi (waterfall: eng eski invoice avval).
// AVANS HARAKATI jurnali — student_credit har o'zgarishini sababi bilan yozadi (izlanish uchun).
async function logCredit(studentId, delta, balanceAfter, reason, provider){
  if(!studentId || Math.abs(Number(delta)||0) < 0.5) return;
  const id = 'cl_' + Date.now() + '_' + Math.random().toString(36).slice(2,8);
  try{ await db.collection('credit_ledger').doc(id).set({ studentId:String(studentId), delta:Number(delta)||0,
    balanceAfter:Number(balanceAfter)||0, reason, provider:provider||'', at: FieldValue.serverTimestamp() }); }catch(e){}
}
// Kam -> qisman (qarzdorlik qoladi); to'liq -> paid; ortiqcha -> student_credit (avans).
// Mavjud kredit avval ishlatiladi. IDEMPOTENT: transId bo'yicha ikki marta hisoblanmaydi.
async function applyPaymentToStudent(studentId, amount, transId, provider){
  studentId = String(studentId||''); amount = Number(amount)||0; provider = provider || 'click';
  // [P0 tuzatildi] Supabase: ATOMIK + IDEMPOTENT apply_payment RPC (kassir yo'li bilan bir xil yagona
  // haqiqat manbai). Butun waterfall bitta tranzaksiyada; xato bo'lsa TO'LIQ rollback (posbon ham),
  // shuning uchun provayder qayta yuborganда ikki marta hisoblanmaydi. (Eski JS yo'li atomik EMAS edi.)
  if(db.rpc){
    const r = await db.rpc('apply_payment', { p_sid: studentId, p_amount: amount, p_provider: provider, p_pay_id: String(transId||'')||null });
    return (r && r.dup) ? { dup:true } : (r || {});
  }
  // ---- Firebase (rollback) — eski, atomik BO'LMAGAN JS waterfall ----
  const guardRef = db.collection('applied_payments').doc(String(transId||''));
  // ATOMIK band qilish — bir vaqtda kelgan takroriy callback ikki marta hisoblamasin (create id konfliktida xato beradi).
  try{ await guardRef.create({ studentId, amount, createdAt: FieldValue.serverTimestamp() }); }
  catch(e){ try{ const g = await guardRef.get(); return (g.data()||{}).result || { applied:[], leftover:0, dup:true }; }catch(_){ return { dup:true }; } }
  try{
  let credit = 0;
  try{ const c = await db.collection('student_credit').doc(studentId).get(); if(c.exists) credit = Number((c.data()||{}).credit)||0; }catch(e){}
  let available = amount + credit;
  const applied = [];
  const list = await unpaidInvoices(studentId);              // eng eski avval, pending/partial
  for(const inv of list){
    if(available <= 0) break;
    const paidSoFar = Number(inv.paidAmount)||0;
    const remaining = Number(inv.amount) - paidSoFar;
    if(remaining <= 0) continue;
    const pay = Math.min(available, remaining);
    const newPaid = paidSoFar + pay;
    const paidFull = newPaid >= Number(inv.amount) - 0.5;
    await db.collection('invoices').doc(String(inv.id)).set(Object.assign(
      { paidAmount: newPaid, status: paidFull ? 'paid' : 'partial', provider },
      paidFull ? { providerTrans: String(transId||''), paidAt: FieldValue.serverTimestamp() } : {}
    ), { merge:true });
    applied.push({ invoiceId: inv.id, amount: pay, status: paidFull ? 'paid' : 'partial' });
    available -= pay;
  }
  await db.collection('student_credit').doc(studentId).set(
    { studentId, credit: available, updatedAt: FieldValue.serverTimestamp() }, { merge:true });
  await logCredit(studentId, available - credit, available, (available-credit)>0?'overpay':'applied', provider);
  const result = { applied, leftover: available, usedCredit: credit };
  try{ await guardRef.set({ studentId, amount, result, createdAt: FieldValue.serverTimestamp() }); }catch(e){}
  return result;
  }catch(e){ try{ await guardRef.delete(); }catch(_){}   // mutatsiya xatosi -> band qilishni bo'shatamiz (qayta urinish mumkin)
    throw e; }
}

// Summani BITTA aniq invoice balansiga qo'llaydi (kabinet «Click» tugmasi / precise).
// paidAmount += amount; to'lsa -> paid, kam -> partial, ortiqcha -> student_credit. IDEMPOTENT.
async function applyToInvoice(invoiceId, amount, transId, provider){
  invoiceId = String(invoiceId||''); amount = Number(amount)||0; provider = provider || 'click';
  // [P0 tuzatildi] Supabase: ATOMIK + IDEMPOTENT apply_to_invoice RPC (aynan shu invoysга; ortiqcha ->
  // avans). Terminal (bekor/qaytarilgan)/topilmadi holatlarини {error:...} bilan qaytaradi (chaqiruvchi
  // buni o'quvchi balansiga fallback uchun ishlatadi). Eski JS yo'li atomik emas edi -> qisman-yozuv-keyin-
  // xato + posbon o'chirilishi ikki marta hisoblardi.
  if(db.rpc){
    const r = await db.rpc('apply_to_invoice', { p_invoice: invoiceId, p_amount: amount, p_provider: provider, p_pay_id: String(transId||'')||null });
    return (r && r.dup) ? { dup:true } : (r || {});
  }
  // ---- Firebase (rollback) — eski, atomik BO'LMAGAN inkremental JS ----
  const guardRef = db.collection('applied_payments').doc(String(transId||''));
  // ATOMIK band qilish (idempotentlik) — takroriy/bir vaqtli callback ikki marta hisoblamasin.
  try{ await guardRef.create({ amount, createdAt: FieldValue.serverTimestamp() }); }
  catch(e){ try{ const g = await guardRef.get(); return (g.data()||{}).result || { dup:true }; }catch(_){ return { dup:true }; } }
  const inv = await getInvoice(invoiceId); if(!inv){ try{ await guardRef.delete(); }catch(_){ } return { error:'notfound' }; }
  // Qaytarilgan/bekor qilingan hisob-fakturani qayta to'lash mumkin emas (refund tirilmasin).
  if(inv.status==='reversed' || inv.status==='canceled'){ try{ await guardRef.delete(); }catch(_){ } return { error:'terminal' }; }
  try{
  const paidSoFar = Number(inv.paidAmount)||0;
  const newPaid = paidSoFar + amount;
  const paidFull = newPaid >= Number(inv.amount) - 0.5;
  const overflow = Math.max(0, newPaid - Number(inv.amount));
  await db.collection('invoices').doc(invoiceId).set(Object.assign(
    { paidAmount: paidFull ? Number(inv.amount) : newPaid, status: paidFull ? 'paid' : 'partial', provider: provider||'click' },
    paidFull ? { providerTrans: String(transId||''), paidAt: FieldValue.serverTimestamp() } : {}
  ), { merge:true });
  if(overflow > 0 && inv.studentId){
    let cr = 0; try{ const c = await db.collection('student_credit').doc(String(inv.studentId)).get(); if(c.exists) cr = Number((c.data()||{}).credit)||0; }catch(e){}
    await db.collection('student_credit').doc(String(inv.studentId)).set({ studentId:String(inv.studentId), credit: cr + overflow, updatedAt: FieldValue.serverTimestamp() }, { merge:true });
    await logCredit(String(inv.studentId), overflow, cr + overflow, 'overpay', provider||'click');
  }
  const result = { invoiceId, applied: amount, status: paidFull ? 'paid' : 'partial', overflow, studentId: inv.studentId||'' };
  try{ await guardRef.set({ studentId: String(inv.studentId||''), amount, result, createdAt: FieldValue.serverTimestamp() }); }catch(e){}
  return result;
  }catch(e){ try{ await guardRef.delete(); }catch(_){}   // mutatsiya xatosi -> band qilishni bo'shatamiz
    throw e; }
}

// Uzum uchun: account = aniq invoice ID ({sid}__{oy}) yoki kod -> to'lanmagan invoice (eng eski). Qaytadi: { inv, via } —
//   via 'code_norm': kod egasi bo'yicha topilgan (uzCreate uni saqlanadigan raw'ga yozadi — Direktor ko'rsin).
async function resolveInvoiceByCode(rawId){
  rawId = String(rawId||'').trim(); if(!rawId) return { inv: null };
  if(rawId.includes('__')) return { inv: await getInvoice(rawId) };
  let at = await attributeStudent(rawId, {});            // kod-shaklli bo'lsa -> studentId
  if(!at.sid && at.via !== 'code_conflict'){ const sid = await ownerSid(await kodMasker(rawId), rawId); if(sid) at = { sid, via:'code_norm' }; }   // kiril / «O» / guruhlab yozilgan kod
  if(!at.sid) return { inv: null };
  const list = await unpaidInvoices(at.sid);
  return { inv: list[0] || null, via: at.via };
}

/* ---------- CLICK ---------- */
function clickSign(p, isComplete){
  const parts = [p.click_trans_id, p.service_id, CLICK.secretKey, p.merchant_trans_id];
  if(isComplete) parts.push(p.merchant_prepare_id);
  parts.push(p.amount, p.action, p.sign_time);
  return md5(parts.join(''));
}
const clickErr = (p, code, note, isComplete) => Object.assign(
  { click_trans_id: p.click_trans_id, merchant_trans_id: p.merchant_trans_id, error: code, error_note: note },
  isComplete ? { merchant_confirm_id: 0 } : { merchant_prepare_id: 0 });

// XAVFSIZLIK: Click faqat secretKey sozlangan VA service_id mos bo'lsagina ishlaydi.
// Aks holda (secret bo'sh/placeholder) imzoni soxtalashtirib istalgan hisob-fakturani
// «to'landi» qilib bo'lardi. Fail-closed — sozlanmagan bo'lsa rad etiladi.
//   Xavfsizlik tekshiruvi 2026-12-22 (S1): config.example.json'dagi «CLICK_SECRET_KEY» kabi namuna matni ham «sozlanmagan» hisoblanadi —
//   u hammaga ma'lum, u bilan imzo yasab hisob-fakturani «to'landi» qilish lokal nusxada isbotlangan.
const { isWeakSecret } = require('../server/secret-check.cjs');
const CLICK_KEY_OK = !isWeakSecret(CLICK.secretKey, 6);
if (CLICK.secretKey && !CLICK_KEY_OK) console.error('❌ click.secretKey namunadagi matn yoki juda qisqa — Click to‘lovlari RAD etiladi (kabinetdagi haqiqiy kalitni qo‘ying).');
// So'rov turi (action): prepare — 0, complete — 1. Boshqa turdagi (to'g'ri imzolangan) so'rov — protokol bo'yicha -3, qatorga tegilmaydi.
const clickActionBad = (p, want) => p.action != null && String(p.action).trim() !== '' && Number(p.action) !== want;
// sign_time (Toshkent vaqti) — faqat jurnal uchun: bir sutkadan eski bo'lsa ogohlantirish, so'rov HECH QACHON rad etilmaydi.
function clickOldSign(p, now){
  const m = String(p.sign_time || '').match(/^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})/), t = m ? Date.parse(m[1]+'T'+m[2]+'+05:00') : NaN;
  const old = Math.abs((now || Date.now()) - t) > 864e5;
  if(old) console.error('[CLICK] sign_time bir sutkadan ko‘p farq qiladi (so‘rov qabul qilinadi):', String(p.click_trans_id));
  return old;
}
const clickReady = p => CLICK_KEY_OK && (!CLICK.serviceId || String(p.service_id) === String(CLICK.serviceId));

// Audit 2026-12-17 (R8-3): prepare IDEMPOTENT. Avval har prepare qatorni SHARTSIZ qayta yozardi (yangi merchant_prepare_id, holat
//   'prepared'): takror prepare (Click qayta yuborgan / javob yo'qolgan) id ni almashtirib, Click birinchi javobdagi id bilan yuborgan
//   complete -6 (topilmadi) olardi; complete'dan KEYIN kelgan kech prepare esa qo'llangan to'lovni 'paid' / 'applied' dan 'prepared' ga
//   qaytarib (raw — rejim / izohlar — ham qayta yozilib), u tushumdan chiqardi va Direktor uni «Bekor» qila olardi. Endi qator faqat BIRINCHI
//   prepare'da yaratiladi (INSERT); bor bo'lsa — o'zgartirilmaydi, saqlangan merchant_prepare_id qaytadi (bekor qilingan — -9).
function clickPrepareAgain(p, cur){
  if(String((cur && cur.status) || '') === 'canceled') return clickErr(p, -9, 'Transaction cancelled', false);
  return { click_trans_id:p.click_trans_id, merchant_trans_id:p.merchant_trans_id, merchant_prepare_id:String((cur && cur.merchant_prepare_id) || ''), error:0, error_note:'Success' };
}
// ATOMIK yaratish (INSERT; setDoc upsert EMAS). Bir vaqtda ikki prepare — biri yaratadi, ikkinchisi saqlangan qatorni oladi. Qaytadi:
//   null — yaratildi; qator — allaqachon bor edi (o'zgartirilmadi).
async function clickCreate(payRef, row){
  try{ await payRef.create(row); return null; }
  catch(e){ const s = await payRef.get(); if(s.exists) return s.data() || {}; throw e; }
}

async function handlePrepare(p){
  if(!clickReady(p)) return clickErr(p, -1, 'SIGN CHECK FAILED', false);
  if(CFG.debugClick) console.error('[CLICK-DEBUG]', JSON.stringify({ ct:p.click_trans_id, sid:p.service_id, mti: await maskPayer(String(p.merchant_trans_id||'')), amt:p.amount, act:p.action, st:p.sign_time, sigMatch:(String(p.sign_string||'').toLowerCase()===clickSign(p,false)), hasSecret:!!CLICK.secretKey }));
  if(!tseq(clickSign(p, false), String(p.sign_string||'').toLowerCase())) return clickErr(p, -1, 'SIGN CHECK FAILED', false);
  if(clickActionBad(p, 0)) return clickErr(p, -3, 'Action not found', false);
  clickOldSign(p);
  const amount = Number(p.amount);
  if(!(amount > 0)) return clickErr(p, -2, 'Summa mos emas', false);
  const mti = String(p.merchant_trans_id || '');
  const prepareId = String(Date.now());
  const payRef = db.collection('payments').doc('click_' + p.click_trans_id);
  // R8-3: shu tranzaksiya qatori allaqachon bor — takror / kech prepare: qatorga TEGMAYMIZ.
  { const ex = await payRef.get(); if(ex.exists) return clickPrepareAgain(p, ex.data()); }

  // A) ANIQ invoice ID (kabinet «Click» tugmasi).
  if(mti.includes('__')){
    const inv = await getInvoice(mti);
    if(inv && inv.status === 'paid') return clickErr(p, -4, 'Allaqachon to\'langan', false);
    if(inv){
      // Balans modeli: summa aynan mos kelishi shart emas — qolganiga (partial) yoki to'liq tushadi.
      //   Saqlanadigan nusxa — kod yashirilgan (javob esa Click'ning asl merchant_trans_id'si).
      const prev = await clickCreate(payRef, { provider:'click', click_trans_id:String(p.click_trans_id), merchant_trans_id: await maskPayer(mti),
        invoiceId:String(inv.id), studentId:String(inv.studentId||''), merchant_prepare_id:prepareId,
        amount, status:'prepared', matched:true, raw:{ mode:'precise' }, createdAt: FieldValue.serverTimestamp() });
      if(prev) return clickPrepareAgain(p, prev);
      return { click_trans_id:p.click_trans_id, merchant_trans_id:mti, merchant_prepare_id:prepareId, error:0, error_note:'Success' };
    }
    // Invoice YO'Q (o'chirilgan / oy noto'g'ri) -> RAD ETMAYMIZ (to'lov yo'qolmasin). Pastga (ERKIN)
    // tushamiz: mti'даги o'quvchi ID sini ajratib, balansiga yoki biriktirilmagan sifatida qabul qilamiz.
  }

  // B) ERKIN to'lov (ism/telefon/kod + ixtiyoriy summa) -> BALANS modeli. HAR DOIM QABUL QILINADI
  //    (pul keladi -> yoziladi; biriktirilmasa admin biriktiradi). Attribution: kod yoki telefon.
  let at = await attributeStudent(mti, p);
  // Biriktirish ASL matn bilan bo'ldi; saqlanadigan to'lovchi matni — kod yashirilgan (moliya rollari o'qiydi).
  const phone = String(p.param3||''), klass = String(p.param2||''), mask = await kodMasker(mti, phone, klass), mtiS = mask(mti);
  // precise mti (sid__oy) invoice topilmagan bo'lsa — o'quvchi ID sini ajratib olamiz (invoiceIdSid: to'lanmagan fakturasi bor, matndagi
  //   kodlar faqat shu o'quvchiniki, boshqa o'quvchi tilga olinmagan). Yuqoridagi qoidalar topmagach — matndagi kod(lar)ning yagona egasi
  //   (kiril / «O» harfli, guruhlab yozilgan kod); via 'code_norm'. 'code_conflict' (telefon / ism boshqa o'quvchini ko'rsatdi) — ikkalasi
  //   ham yo'q: qo'lda biriktiriladi.
  if(!at.sid && at.via !== 'code_conflict' && mti.includes('__')){ const sid = await invoiceIdSid(mask, mti, phone, klass); if(sid) at = { sid, via:'invoice-id' }; }
  if(!at.sid && at.via !== 'code_conflict'){ const sid = await ownerSid(mask, mti, phone, klass); if(sid) at = { sid, via:'code_norm' }; }
  // raw.via — qaysi yo'l bilan topildi / nega topilmadi; why / cands (biriktirilmaganda) va how / src (telefon bo'yicha topilganda) —
  //   «Biriktirilmagan to'lovlar»dagi «Sabab» ustuni va tekshiruv uchun (shaxsiy ma'lumot yo'q).
  //   Bo'sh (undefined) maydonlar JSON'da yozilmaydi.
  const why = at.sid ? { how: at.how, src: at.src } : { why: at.why, cands: at.n };
  const prev = await clickCreate(payRef, { provider:'click', click_trans_id:String(p.click_trans_id), merchant_trans_id:mtiS,
    studentId: at.sid || '', matched: !!at.sid, merchant_prepare_id:prepareId, amount, status:'prepared',
    payerName: mtiS, payerPhone: mask(phone), payerClass: mask(klass),
    raw: Object.assign({ mode:'freeform', via: at.via }, why), createdAt: FieldValue.serverTimestamp() });
  if(prev) return clickPrepareAgain(p, prev);   // R8-3: parallel prepare birinchi bo'lib yaratgan
  return { click_trans_id:p.click_trans_id, merchant_trans_id:mti, merchant_prepare_id:prepareId, error:0, error_note:'Success' };
}
// Shu to'lov tranzaksiyasi allaqachon QO'LLANGANmi? (applied_payments posboni — apply_to_invoice / apply_payment
//   bir xil jadvalga yozadi). Topilsa — posbon id'si; null — faqat qator haqiqatan yo'q bo'lsa. O'qib bo'lmasa — XATO yuqoriga (HTTP 500,
//   provayder qayta yuboradi): «pul qo'llanmagan» deb taxmin qilinsa, bekor so'rovida faktura to'langan, to'lov esa bekor bo'lib qolardi.
async function appliedGuard(ids){
  for(const id of ids){ if(!id) continue; const g = await db.collection('applied_payments').doc(String(id)).get(); if(g.exists) return String(id); }
  return null;
}
// MUHIM: payments jadvalida YO'Q ustunga yozish (masalan note/appliedTo) -> PostgREST PGRST204 -> BUTUN yozuv
//   rad etiladi (status yangilanmaydi, webhook 500). Qo'shimcha belgilar shu sabab `raw` jsonb ichida saqlanadi.
const withRaw = (pay, extra) => Object.assign({}, (pay && pay.raw && typeof pay.raw === 'object') ? pay.raw : {}, extra);
// complete to'lovchi matnini YOZMAYDI: holat / summa / id va server o'zi tuzgan raw (mode, via, taqsimot, izoh) — so'rovdagi
//   merchant_trans_id saqlanmaydi; biriktirish prepare'da saqlangan studentId bilan (matn qayta o'qilmaydi).
// Yakuniy holatlar (audit 2026-12-15, M1): complete'ning o'zi yozadiganlari (paid / applied / unmatched) VA undan keyingi qayta ishlash
//   holatlari — 'split' (kassir aka-ukalarga bo'lgan; bolalari click_<ct>:s:<sid>, split-payment.sql), 'refunded' (to'lovchiga
//   qaytarilgan, refund-rpc.sql), 'reversed'. Qayta kelgan complete ularni 'unmatched'ga qaytarib, pulni IKKINCHI marta biriktirish
//   («Biriktirish» butun summani click_<ct> bilan yana qo'llardi) yoki ikkinchi marta qaytarishga yo'l ochardi.
const CLICK_DONE = new Set(['paid', 'applied', 'unmatched', 'split', 'refunded', 'reversed']);
// ---- Audit 2026-12-17 (R8-2): Click complete(error=0) va complete(error<0) poygasi (Uzum M3 ning Click'dagi o'xshashi) ----
//   Qator bir marta o'qilib, qaror JS'da qabul qilinar va holat SHARTSIZ yozilardi: (1) muvaffaqiyatli complete RPC'si sekin (hali commit
//   bo'lmagan) — shu orada Click vaqt chegarasidan keyin yuborgan bekor (error<0) posbonni ko'rmay 'canceled' yozib -9 qaytarardi (to'lovchiga
//   pul qaytadi), so'ng RPC commit bo'lib 'paid' yozilardi — faktura pulsiz to'langan; (2) RPC commit bo'lgach, holat yozuvidan oldin bekor
//   pulni qaytarib 'canceled' yozardi, keyin 'paid' bilan bosilardi — tushum bor, pul qaytarilgan; (3) bekor posbonni o'qigach (pul hali yo'q)
//   muvaffaqiyatli complete oxirigacha o'tib 'paid' yozardi, keyin bekor 'canceled' yozardi — faktura to'langan, to'lov bekor, belgi yo'q.
//   Endi har holat yozuvi SHARTLI (compare-and-set — clickSetIf: UPDATE … WHERE id AND status = <o'qilgan holat>). Yozuv o'tmasa — qator qayta
//   o'qiladi (CLICK_RETRY) va: bekor so'rovi qatorni OCHIQ ko'rib boshlagan bo'lsa (ctx.open), shu orada yakunlangan ('paid' / 'applied' /
//   'unmatched') to'lov ham bekor qilinadi; muvaffaqiyatli complete pul qo'llagan (ctx.applied) bo'lsa-yu qator shu orada 'canceled' bo'lgan
//   bo'lsa — -9 qaytadi. Ikkala holatda qo'llangan pul qaytariladi: aniq faktura — reverse_payment, bekor yo'li bilan BIR XIL idempotent kalit
//   'click_'+ct (ikki marta ayirilmaydi); balansga qo'llangani — «qo'lda qaytarish» navbati (needsManualReverse).
const CLICK_RETRY = Symbol('click-retry');
const CLICK_RACE = new Set(['paid', 'applied', 'unmatched']);   // complete'ning o'zi yozadigan yakuniy holatlar (bekor bilan poyga)
// true — yozildi; false — holat allaqachon boshqa so'rov bilan o'zgargan. Supabase mijozi yo'q / holat noma'lum — avvalgidek (shartsiz).
async function clickSetIf(ct, fromStatus, data){
  if(!db._sb || !fromStatus){ await db.collection('payments').doc('click_' + String(ct)).set(data, { merge:true }); return true; }
  const { data: rows, error } = await db._sb.from('payments').update(data).eq('id', 'click_' + String(ct)).eq('status', String(fromStatus)).select('id');
  if(error) throw error;
  return (rows || []).length > 0;
}
// Click BEKOR qildi (yoki bekor qilingan to'lovga shu so'rov pul qo'llagan). Pul ALLAQACHON qo'llangan bo'lsa (avvalgi urinishda RPC commit
//   bo'lib, status yozuvi/javob yo'qolgan — masalan restart; yoki poyga) faktura «to'langan» qolib, pul esa to'lovchiga qaytardi. Shuning uchun
//   posbonni tekshiramiz: aynan shu fakturaga (precise) qo'llangan -> reverse_payment (atomik, idempotent 'reverse:click_'+id); balansga
//   (waterfall) qo'llangan / faktura topilmadi / avans allaqachon sarflangan -> «qo'lda qaytarish» navbati. Holat — SHARTLI (st dan 'canceled').
async function clickCancelRow(p, pay, st){
  const ct = String(p.click_trans_id);
  const data = { status:'canceled' };
  // 'click_'+ct — kassir «Biriktirish»i (assign_payment) posboni: poygada 'unmatched' qator shu orada biriktirilgan bo'lsa ham — qo'lda navbat.
  const g = await appliedGuard([ct, ct+'_cr', 'click_'+ct]);
  if(g){
    const som = Number(pay.amount)||Number(p.amount)||0;
    let note = '';
    // toBalance (faktura avval to'langan edi — pul balansga o'tgan) — yangi o'qiladi: belgi bu so'rov qatorni o'qigandan keyin yozilgan bo'lishi mumkin
    const fresh = await db.collection('payments').doc('click_' + ct).get(), fr = (fresh.exists && (fresh.data()||{}).raw) || {};
    if(fr.toBalance) pay = Object.assign({}, pay, { raw: fr });
    if(!fr.toBalance && ((pay.raw && pay.raw.mode) || 'precise') === 'precise' && g === ct && pay.invoiceId && db.rpc){
      let rv = null;
      try{ const a = { p_invoice:String(pay.invoiceId), p_amount:som, p_provider:'click', p_ref:'click_'+ct };
        rv = await db.rpc('reverse_payment', a); if(rv && rv.error === 'retry') rv = await db.rpc('reverse_payment', a); }
      catch(e){ rv = { ok:false, error:String((e && (e.code||e.message)) || 'xato') }; }
      const unrec = Number(rv && rv.unrecovered)||0;
      if(rv && rv.ok === false) note = 'faktura '+String(pay.invoiceId)+' avtomatik qaytarilmadi ('+String(rv.error||rv.reason||'xato')+')';
      else if(unrec > 0.5) note = 'avans allaqachon sarflangan — '+unrec+' so‘m qaytarib olinmadi';
    } else note = 'pul o‘quvchi balansiga (eng eski qarz / avans) qo‘llangan edi';
    data.raw = withRaw(pay, note
      ? { needsManualReverse:true, reverseNote:'Click bekor qildi: '+note+' — QO‘LDA tuzating (som='+som+', studentId='+String(pay.studentId||'')+')' }
      : { reversedApplied:true, needsManualReverse:false, reverseNote:'' });   // qayta urinishda avtomatik qaytdi — eski belgi qolmasin
  }
  if(!(await clickSetIf(ct, st, data))) return CLICK_RETRY;
  return clickErr(p, -9, 'Transaction cancelled', true);
}
async function handleComplete(p){
  if(!clickReady(p)) return clickErr(p, -1, 'SIGN CHECK FAILED', true);
  if(!tseq(clickSign(p, true), String(p.sign_string||'').toLowerCase())) return clickErr(p, -1, 'SIGN CHECK FAILED', true);
  if(clickActionBad(p, 1)) return clickErr(p, -3, 'Action not found', true);
  clickOldSign(p);
  const ctx = { open:false, applied:false };
  for(let i = 0; i < 4; i++){ const r = await clickCompleteOnce(p, ctx); if(r !== CLICK_RETRY) return r; }
  throw new Error('click complete: tranzaksiya holati o‘zgarib turibdi — qayta urinib ko‘ring');   // 500 — Click qayta yuboradi
}
// Yakunlangan to'lovga kech kelgan bekor so'rovi: Click protokoli bo'yicha javob -4 («avval tasdiqlangan»; bizda qaytarilgan bo'lsa — -9).
//   Pul ham, holat ham o'zgarmaydi (avtomatik qaytarish yo'q) — qatorga belgi (raw.lateCancelAt) yoziladi: «To'lovlar» → «Click kabineti bilan
//   solishtiring» ro'yxatida odam tekshiradi. Birinchi so'rov vaqti saqlanadi; belgi yozilmasa — xato (500), Click qayta yuboradi.
async function clickLateCancel(p, pay, st){
  if(st === 'reversed') return clickErr(p, -9, 'Transaction cancelled', true);
  if(!(pay.raw && pay.raw.lateCancelAt)){
    if(!(await clickSetIf(p.click_trans_id, st, { raw: withRaw(pay, { lateCancelAt: new Date().toISOString(), lateCancelError: Number(p.error) }) }))) return CLICK_RETRY;
    console.error('[CLICK] yakunlangan to‘lovga bekor so‘rovi keldi — qo‘lda tekshiring:', String(p.click_trans_id));
  }
  return clickErr(p, -4, 'Already paid', true);
}
async function clickCompleteOnce(p, ctx){
  const ct = String(p.click_trans_id);
  const payRef = db.collection('payments').doc('click_' + p.click_trans_id);
  const paySnap = await payRef.get(); const pay = paySnap.exists ? paySnap.data() : null;
  if(!pay || String(pay.merchant_prepare_id) !== String(p.merchant_prepare_id)) return clickErr(p, -6, 'Tranzaksiya topilmadi', true);
  const confirmId = String(Date.now());
  const st = String(pay.status || ''), cancel = Number(p.error) < 0;
  const okRes = id => ({ click_trans_id:p.click_trans_id, merchant_trans_id:p.merchant_trans_id, merchant_confirm_id:String(id), error:0, error_note:'Success' });
  // R8-2: poyga natijasi (yuqoriga qarang) — bekor ochiq qatordan boshlangan, to'lov shu orada yakunlangan; yoki shu complete pul qo'llagan,
  //   to'lov shu orada bekor qilingan -> qo'llangan pul qaytariladi, holat 'canceled', javob -9.
  if((cancel && ctx.open && CLICK_RACE.has(st)) || (!cancel && ctx.applied && st === 'canceled')) return clickCancelRow(p, pay, st);
  // Idempotentlik AVVAL: yakuniy holatдаги (CLICK_DONE: paid/applied/unmatched, split/refunded/reversed) to'lovni CANCEL/apply qilmaymiz
  // (kech kelgan error<0 to'langan to'lovni 'canceled' qilib invoice bilan nomuvofiqlik yaratmasin) — takror complete: o'zgartirmasdan
  //   muvaffaqiyat; bekor so'rovi: -4 va tekshirish belgisi (clickLateCancel).
  if(CLICK_DONE.has(st) && cancel) return clickLateCancel(p, pay, st);
  if(CLICK_DONE.has(st)) return okRes(pay.merchant_confirm_id||confirmId);
  // Audit 2026-12-15 (M1): bekor qilingan to'lov (Direktor «🚫 Bekor» — fin_pay_cancel, yoki Click avval bekor qilgan) muvaffaqiyatli
  //   complete bilan 'unmatched'/'applied'ga qaytmaydi — Click semantikasi bo'yicha -9 (Transaction cancelled). Bekor (error<0) qayta
  //   kelsa — pastdagi yo'l (avtomatik qaytarishni qayta urinadi, eski «qo'lda qaytarish» belgisini tozalaydi).
  if(st === 'canceled' && !cancel) return clickErr(p, -9, 'Transaction cancelled', true);
  if(cancel){
    if(st !== 'canceled') ctx.open = true;   // R8-2: shu bekor qatorni yakunlanmagan holda ko'rdi
    return clickCancelRow(p, pay, st);
  }
  // Summa prepare'dagidan farq qilsa — protokol bo'yicha -2, pul qo'llanmaydi (avval faktura complete summasi bilan, to'lov yozuvi esa
  //   prepare summasi bilan qolardi). Qatorga belgi yoziladi — odam Click kabineti bilan solishtiradi.
  if(Number(pay.amount) > 0 && !(Math.abs(Number(p.amount) - Number(pay.amount)) < 0.01)){
    if(!(await clickSetIf(ct, st, { raw: withRaw(pay, { amountMismatch: { prepare:Number(pay.amount), complete:Number(p.amount)||0, at:new Date().toISOString() } }) }))) return CLICK_RETRY;
    console.error('[CLICK] complete summasi prepare summasidan farq qiladi — qo‘lda tekshiring:', ct);
    return clickErr(p, -2, 'Incorrect parameter amount', true);
  }
  const mode = (pay.raw && pay.raw.mode) || 'precise';

  if(mode === 'precise'){
    const inv = await getInvoice(String(pay.invoiceId||''));
    // Idempotentlik (qayta urinish): SHU tranzaksiya puli allaqachon qo'llangan bo'lsa (avvalgi urinishda RPC
    //   commit bo'lib, status yozuvi/javob yo'qolgan — masalan deploy paytidagi restart) — «Allaqachon
    //   to'langan» (-4) DEMAYMIZ: Click bu tranzaksiyani bekor qilib pulni qaytarardi, invoice esa to'langan
    //   bo'lib qolardi. Holatni yakunlab, MUVAFFAQIYAT qaytaramiz.
    const done = await appliedGuard([ct, ct+'_cr']);
    if(done){
      ctx.applied = true;
      if(!(await clickSetIf(ct, st, Object.assign({ status: (inv && !done.endsWith('_cr') && !(pay.raw && pay.raw.toBalance)) ? 'paid' : 'applied', merchant_confirm_id:confirmId },
        (inv && inv.studentId) ? { studentId:String(inv.studentId) } : {})))) return CLICK_RETRY;
      return okRes(confirmId);
    }
    // Faktura prepare'dan keyin BOSHQA to'lov bilan yopilgan (ota-ona ikkalasi to'lagan, ikki marta bosilgan, kassada to'langan): Click
    //   complete'ni pul yechilgandan keyin yuboradi va bunga xato javob kutmaydi (-4 — faqat shu tranzaksiyaning o'zi avval tasdiqlangan
    //   bo'lsa). Avval bu yerda -4 qaytib, pul hech qayerda ko'rinmasdi (qator 'prepared' da qolardi). Endi pul o'quvchi balansiga —
    //   boshqa qarzi bo'lsa o'shanga, bo'lmasa avansga; to'langan fakturaning kanali va sanasi o'zgarmaydi. Kalit — aniq faktura yo'li
    //   bilan BIR XIL (click_trans_id): parallel yoki takror complete pulni ikki marta qo'llamaydi.
    if(inv && inv.status === 'paid'){
      const amt = Number(p.amount)||Number(pay.amount)||0, sid = String(inv.studentId||'');
      const raw = withRaw(pay, { toBalance:true, note:'faktura avval to‘langan -> o‘quvchi balansi' });
      // Belgi pul qo'llanishidan OLDIN yoziladi: shu orada bekor kelsa, birinchi to'lov yopgan faktura emas — «qo'lda qaytarish» navbati.
      if(sid){ if(!(await clickSetIf(ct, st, { raw }))) return CLICK_RETRY;
        ctx.applied = true; await applyPaymentToStudent(sid, amt, p.click_trans_id); }
      if(!(await clickSetIf(ct, st, Object.assign({ status: sid ? 'applied' : 'unmatched', amount:amt, merchant_confirm_id:confirmId, raw }, sid ? { studentId:sid } : {})))) return CLICK_RETRY;
      return okRes(confirmId);
    }
    if(!inv){
      // Invoice prepare bilan complete orasида o'chirilgan -> pulni YO'QOTMAYMIZ.
      const amount = Number(pay.amount)||Number(p.amount)||0;
      if(pay.studentId){ ctx.applied = true; await applyPaymentToStudent(String(pay.studentId), amount, p.click_trans_id);
        if(!(await clickSetIf(ct, st, { status:'applied', amount, merchant_confirm_id:confirmId }))) return CLICK_RETRY; }
      else if(!(await clickSetIf(ct, st, { status:'unmatched', amount, merchant_confirm_id:confirmId }))) return CLICK_RETRY;
      return okRes(confirmId);
    }
    ctx.applied = true;
    const ar = await applyToInvoice(String(pay.invoiceId), Number(p.amount)||0, p.click_trans_id);  // qolganiga/to'liq
    if(ar && ar.error){
      // backend[0]: invoice bekor/qaytarilgan (terminal) yoki topilmadi -> pulni YO'QOTMAYMIZ.
      // O'quvchining boshqa qarzlari/avansiga qo'llaymiz (aks holda pul qabul qilinib "paid" bo'lib,
      // hech qayerga qo'llanmasdan yo'qolardi).
      const amt2 = Number(p.amount)||Number(pay.amount)||0;
      if(inv.studentId){ await applyPaymentToStudent(String(inv.studentId), amt2, p.click_trans_id+'_cr');
        if(!(await clickSetIf(ct, st, { status:'applied', studentId:String(inv.studentId), amount:amt2, merchant_confirm_id:confirmId, raw: withRaw(pay, { note:'invoice terminal -> student balans' }) }))) return CLICK_RETRY; }
      else if(!(await clickSetIf(ct, st, { status:'unmatched', amount:amt2, merchant_confirm_id:confirmId }))) return CLICK_RETRY;
    } else if(!(await clickSetIf(ct, st, { status:'paid', studentId:String(inv.studentId||''), merchant_confirm_id:confirmId }))) return CLICK_RETRY;
  } else {
    // ERKIN: balans modeli. Biriktirilgan -> qo'llanadi (qisman/to'liq/avans); aks holda -> biriktirilmagan.
    const amount = Number(pay.amount) || Number(p.amount) || 0;
    let result = { applied:[], leftover:amount };
    if(pay.matched && pay.studentId){ ctx.applied = true; result = await applyPaymentToStudent(pay.studentId, amount, p.click_trans_id); }
    if(!(await clickSetIf(ct, st, { status: (pay.matched && pay.studentId) ? 'applied' : 'unmatched', amount,
      raw: Object.assign({}, pay.raw||{}, { allocation: result.applied, credit: result.leftover }),
      merchant_confirm_id:confirmId }))) return CLICK_RETRY;
  }
  return okRes(confirmId);
}

/* ---------- UZUM MERCHANT API ---------- */
// Uzum bizning serverga 5 chaqiruv yuboradi (Basic auth): check → create →
// confirm (→ reverse / status). To'lov TASDIQLANGANDA (confirm) invoice «paid».
// Xato kodlari (Uzum Merchant API standarti):
const UZ = { AUTH:10001, PARSE:10002, UNKNOWN_OP:10003, NOT_ENOUGH_PARAMS:10005,
             INVALID_SERVICE:10006, ALREADY_PAID:10007, NOT_FOUND:10008, CANCELLED:10009, CHECK_ERROR:99999 };
const uzTs   = () => Date.now();
const uzFail = code => ({ serviceId: UZUM.serviceId, timestamp: uzTs(), status:'FAILED', errorCode: code });

// Basic auth: Authorization: Basic base64(login:password) — kabinetdagi kalitlar.
//   2026-12-22 (S1): namunadagi «UZUM_LOGIN (…)» / «UZUM_PASSWORD (…)» matni — sozlanmagan (hammaga ma'lum) — rad.
//   Login katta harfli bo'lishi mumkin, shuning uchun unda faqat bo'shliq / qavs / izoh belgilari tekshiriladi.
const UZUM_KEYS_OK = !!String(UZUM.login || '').trim() && !/\s|[()—«»]/.test(String(UZUM.login)) && !isWeakSecret(UZUM.password, 6);
if ((UZUM.login || UZUM.password) && !UZUM_KEYS_OK) console.error('❌ uzum.login / uzum.password namunadagi matn yoki juda qisqa — Uzum to‘lovlari RAD etiladi.');
function uzumAuthOK(headers){
  const h = String((headers||{}).authorization || '');
  if(!/^Basic\s+/i.test(h)) return false;
  let dec=''; try{ dec = Buffer.from(h.replace(/^Basic\s+/i,''), 'base64').toString('utf8'); }catch(e){ return false; }
  const i = dec.indexOf(':'); if(i < 0) return false;
  return UZUM_KEYS_OK && tseq(dec.slice(0,i), UZUM.login) && tseq(dec.slice(i+1), UZUM.password);
}
// Hisob-faktura id sini Uzum `params` ichidan oladi (kabinetda belgilangan maydon).
function uzInvoiceId(params){
  if(!params || typeof params !== 'object') return null;
  const keys = [UZUM.accountField, 'invoice', 'invoiceId', 'order', 'orderId', 'account'].filter(Boolean);
  for(const k of keys){ if(params[k] != null && params[k] !== '') return String(params[k]); }
  const vals = Object.values(params); return vals.length ? String(vals[0]) : null;
}
// Uzum summasi (default: tiyin = so'm×100) hisob-faktura summasiga mos keladimi.
function uzAmountOK(bodyAmount, invAmount){
  const a = Number(bodyAmount);
  return UZUM.amountUnit === 'som' ? amtEq(a, invAmount) : amtEq(a, Number(invAmount) * 100);
}
const uzPayRef = transId => db.collection('payments').doc('uzum_' + String(transId));
// Saqlangan raw'ni (Uzum so'rovi) qayta yozishda ham kod yashiriladi — eski server (deploy oralig'ida) yozgan matn ham.
const uzRaw = async (pay, extra) => maskPayer(withRaw(pay, extra));
// O'quvchining QISQA ismi (audit 2026-12-15, A10-F4): faktura ID (IQ-NNNN__YYYY-MM) taxmin qilinadi va maxfiy kodsiz topiladi —
//   Uzum check javobida (to'lovchi ilovasida ko'rinadi) TO'LIQ ism yo'q, faqat «Aziza K.» (to'g'ri o'quvchini tanish uchun yetarli).
//   Qoida ochiq hujjat tekshiruvidagi app.short_name (migration/public-close.sql) bilan bir xil: birinchi so'z familiyaga o'xshasa
//   («Karimova Aziza») — ikkinchisi ism; bitta so'z — o'zi.
const UZ_SURNAME = /(ov|ova|ev|eva|yev|yeva)$|(ов|ова|ев|ева)$/i;
function uzShortName(p){
  const w = String(p == null ? '' : p).trim().split(/\s+/).filter(Boolean);
  if(!w.length) return '';
  if(w.length === 1) return w[0];
  const swap = w[0].length > 4 && UZ_SURNAME.test(w[0]) && !UZ_SURNAME.test(w[1]);
  const f = swap ? w[1] : w[0], l = swap ? w[0] : w[1];
  return f + ' ' + l.charAt(0).toUpperCase() + '.';
}

async function uzCheck(b){
  if(String(b.serviceId) !== String(UZUM.serviceId)) return uzFail(UZ.INVALID_SERVICE);
  const raw = uzInvoiceId(b.params); if(!raw) return uzFail(UZ.NOT_ENOUGH_PARAMS);
  const { inv } = await resolveInvoiceByCode(raw); if(!inv) return uzFail(UZ.NOT_FOUND);
  if(inv.status === 'paid') return uzFail(UZ.ALREADY_PAID);
  if(inv.status === 'reversed' || inv.status === 'canceled') return uzFail(UZ.CANCELLED);   // qaytarilgan/bekor -> qayta to'lanmaydi
  // Qolgan balansga tekshiramiz (qisman to'langan hisobни ham Uzum bilan yopish mumkin bo'lsin).
  if(b.amount != null && !uzAmountOK(b.amount, (Number(inv.amount)||0)-(Number(inv.paidAmount)||0))) return uzFail(UZ.CHECK_ERROR);
  return { serviceId: UZUM.serviceId, timestamp: uzTs(), status:'OK',
           data: { account: { invoice: inv.id, month: inv.month || '', student: uzShortName(inv.studentName) } } };
}
async function uzCreate(b){
  if(String(b.serviceId) !== String(UZUM.serviceId)) return uzFail(UZ.INVALID_SERVICE);
  const raw = uzInvoiceId(b.params); if(!raw || !(Number(b.amount) > 0)) return uzFail(UZ.NOT_ENOUGH_PARAMS);
  const { inv, via } = await resolveInvoiceByCode(raw); if(!inv) return uzFail(UZ.NOT_FOUND);
  if(inv.status === 'paid') return uzFail(UZ.ALREADY_PAID);
  if(inv.status === 'reversed' || inv.status === 'canceled') return uzFail(UZ.CANCELLED);   // qaytarilgan/bekor -> qayta to'lanmaydi
  if(!uzAmountOK(b.amount, (Number(inv.amount)||0)-(Number(inv.paidAmount)||0))) return uzFail(UZ.CHECK_ERROR);
  // Idempotentlik: allaqachon yakuniy holatdagi tranzaksiyani 'created'ga qaytarmaymiz.
  const _ex = await uzPayRef(b.transId).get();
  if(_ex.exists && (_ex.data().status === 'confirmed' || _ex.data().status === 'reversed'))
    return { serviceId: UZUM.serviceId, timestamp: uzTs(), status:'CREATED', transTime: uzTs(), transId: b.transId, amount: b.amount };
  // MUHIM: payments qatorini SO'M da saqlaymiz (admin «Moliya tekshiruvi»/«To'lovlar tarixi» so'mda
  // o'qiydi). Uzum tiyin (so'm×100) yuboradi — shu yerda normallashtiramiz; protokol javoblari
  // (create/reverse response) b.amount (tiyin) qoladi. Invoice qo'llash pastda so'mda ishlaydi.
  const som = UZUM.amountUnit === 'som' ? Number(b.amount) : Number(b.amount)/100;
  // raw — Uzum so'rovi (params.account'da to'lovchi kodi bo'lishi mumkin): kod yashirilgan nusxa saqlanadi. Kod egasi bo'yicha topilgan
  //   faktura (guruhlab / kiril harfli kod) — raw.via = 'code_norm' (Click'dagi kabi; confirm / reverse withRaw bilan saqlaydi).
  await uzPayRef(b.transId).set({ provider:'uzum', transId:String(b.transId), invoiceId:String(inv.id),
    studentId: inv.studentId || '', amount:som, status:'created',
    raw: await maskPayer(via === 'code_norm' ? Object.assign({}, b, { via }) : b), createdAt: FieldValue.serverTimestamp() });
  return { serviceId: UZUM.serviceId, timestamp: uzTs(), status:'CREATED', transTime: uzTs(), transId: b.transId, amount: b.amount };
}
async function uzConfirm(b){
  if(String(b.serviceId) !== String(UZUM.serviceId)) return uzFail(UZ.INVALID_SERVICE);
  const snap = await uzPayRef(b.transId).get(); const pay = snap.exists ? snap.data() : null;
  if(!pay) return uzFail(UZ.NOT_FOUND);
  // Yakuniy holat (qaytarilgan/bekor) — confirm qayta to'lamaydi.
  if(pay.status === 'reversed' || pay.status === 'canceled') return uzFail(UZ.CANCELLED);
  if(pay.status !== 'confirmed'){
    // Idempotentlik (qayta urinish): shu tranzaksiya puli ALLAQACHON qo'llangan (avvalgi urinishda RPC commit bo'lib,
    //   status yozuvi/javob yo'qolgan) — qayta qo'llamaymiz, holatni yakunlaymiz (Click complete bilan bir xil). Aks holda
    //   oraliqda faktura bekor bo'lsa, ikkinchi urinish pulni '_cr' kaliti bilan o'quvchi balansiga YANA qo'shardi.
    const done = await appliedGuard(['uzum_'+b.transId, 'uzum_'+b.transId+'_cr']);
    if(done){
      // Audit 2026-12-15 (M3): holat SHARTLI yoziladi (uzSetIf) — oraliqda kelgan reverse 'confirmed' bilan bosib ketilmasin.
      const to = done.endsWith('_cr') ? 'balance' : 'invoice';
      if(!(await uzSetIf(b.transId, pay.status, { status:'confirmed', raw: await uzRaw(pay, { appliedTo: to }) }))) return uzConfirmLost(b, pay, to);
      return { serviceId: UZUM.serviceId, transId: b.transId, status:'CONFIRMED', confirmTime: uzTs() };
    }
    // pay.amount endi SO'M da saqlanadi (uzCreate normallashtiradi) — to'g'ridan-to'g'ri qo'llaymiz.
    const ar = await applyToInvoice(pay.invoiceId, Number(pay.amount)||0, 'uzum_'+b.transId, 'uzum');   // inkremental: qisman to'lovni to'g'ri qo'llaydi, ortiqcha -> avans
    // backend[1]: create->confirm orasида invoice bekor/qaytarilgan bo'lsa pulni yo'qotmaymiz -> o'quvchi balansiga.
    // QAYSI YO'L ishlaganini YOZAMIZ (appliedTo) — reverse paytida to'g'ri target tanlash uchun:
    //   'invoice' -> reverse_payment(invoice); 'balance' -> waterfall (teskarisi qo'lda).
    //   (appliedTo/note `raw` ichida — payments jadvalida bunday ustun YO'Q: alohida ustunga yozish PGRST204
    //   berib, status 'confirmed' bo'lmay qolardi -> Uzum'ga xato, pul esa allaqachon qo'llangan.)
    let appliedTo = 'invoice', note = '';
    if(ar && ar.error){
      appliedTo = 'balance';
      if(pay.studentId){ await applyPaymentToStudent(String(pay.studentId), Number(pay.amount)||0, 'uzum_'+b.transId+'_cr', 'uzum'); }
      else { note = 'invoice terminal, studentId yo‘q — qo‘lda biriktiring'; }
    }
    // Audit 2026-12-15 (M3): SHARTLI yozuv — RPC sekin bo'lib, shu orada Uzum reverse yuborgan va REVERSED olgan bo'lsa (holat 'reversed',
    //   to'lovchiga pul qaytadi), 'confirmed' bilan bosib ketilmaydi: qo'llangan pul darhol qaytariladi (uzConfirmLost).
    if(!(await uzSetIf(b.transId, pay.status, { status:'confirmed', raw: await uzRaw(pay, note ? { appliedTo, note } : { appliedTo }) })))
      return uzConfirmLost(b, pay, appliedTo);
  }
  return { serviceId: UZUM.serviceId, transId: b.transId, status:'CONFIRMED', confirmTime: uzTs() };
}
// Audit 2026-12-15 (M3): reverse holatni o'qib bo'lgach, shartli yozuv o'tmasa (oraliqda confirm pulni qo'llab 'confirmed' yozgan) —
//   qayta o'qib, qo'llangan yo'l bilan qaytariladi; holat o'zgarib tursa (juda kam) — xato, Uzum qayta yuboradi.
async function uzReverse(b){
  for(let i = 0; i < 3; i++){ const r = await uzReverseOnce(b); if(r !== UZ_RETRY) return r; }
  throw new Error('uzum reverse: tranzaksiya holati o‘zgarib turibdi — qayta urinib ko‘ring');
}
async function uzReverseOnce(b){
  if(String(b.serviceId) !== String(UZUM.serviceId)) return uzFail(UZ.INVALID_SERVICE);
  const snap = await uzPayRef(b.transId).get(); const pay = snap.exists ? snap.data() : null;
  if(!pay) return uzFail(UZ.NOT_FOUND);
  if(pay.status !== 'reversed'){
    // Pul QO'LLANGAN to'lovgina invoice/avansga ta'sir qilgan. Butun paidAmount'ni 0 qilmaymiz — AYNAN shu
    // tranzaksiya summasini ayiramiz (boshqa to'lovlar saqlanadi), ortiqcha (avans) qismini student_credit'dan
    // qaytarib olamiz. confirmed -> qo'llangan (appliedTo bo'yicha). confirmed EMAS bo'lsa ham posbonni tekshiramiz:
    // confirm'da RPC commit bo'lib, status yozuvi yo'qolgan (restart) bo'lsa pul turibdi — aks holda faktura
    // «to'langan» qolib, Uzum esa pulni to'lovchiga qaytarardi.
    let applied = (pay.status === 'confirmed') ? (((pay.raw && pay.raw.appliedTo) || pay.appliedTo) || 'invoice') : null;
    if(!applied){ const g = await appliedGuard(['uzum_'+b.transId, 'uzum_'+b.transId+'_cr']); if(g) applied = g.endsWith('_cr') ? 'balance' : 'invoice'; }
    if(applied){
      const som = Number(pay.amount)||0;   // pay.amount SO'M da saqlangan (uzCreate)
      if(applied === 'balance'){
        // Pul invoice'ga EMAS, o'quvchi BALANSIGA qo'llangan edi (confirm paytida invoice terminal bo'lgan).
        // reverse_payment(invoice) bu yerda NOTO'G'RI — u aloqasiz invoice/avansni buzadi. Balansga
        // qo'llangan to'lovni teskari qilish (waterfall'ni ochib) avtomatik qilinmaydi; MA'MURIYATga
        // belgilab qo'yamiz (needsManualReverse) va Uzum'ga REVERSED qaytaramiz (webhook xato bermasin).
        await uzPayRef(b.transId).set({ status:'reversed', raw: await uzRaw(pay, { needsManualReverse:true,
          reverseNote:'Pul o‘quvchi balansiga qo‘llangan edi — QO‘LDA qaytaring (som='+som+', studentId='+String(pay.studentId||'')+')' }) }, { merge:true });
        return { serviceId: UZUM.serviceId, transId: b.transId, status:'REVERSED', reverseTime: uzTs(), amount: (UZUM.amountUnit==='som'?som:som*100) };
      }
      if(db.rpc){
        // [High B tuzatildi] ATOMIK + IDEMPOTENT reverse_payment RPC: invoice↓ + avans clawback +
        // credit_ledger — BITTA tranzaksiya (advisory lock + 'reverse:'+ref posbon). Eski JS yo'li
        // 4 alohida yozuv edi -> crash/parallel'da invoice ikki marta kamayishi mumkin edi.
        // p_ref noyob (transId) -> webhook retry ikki marta pulни qaytarmaydi ({dup:true}).
        const rvArgs = { p_invoice: String(pay.invoiceId), p_amount: som, p_provider: 'uzum', p_ref: 'uzum_'+String(b.transId) };
        let rv = await db.rpc('reverse_payment', rvArgs);
        if(rv && rv.error === 'retry') rv = await db.rpc('reverse_payment', rvArgs);   // qulf ostida kalit o'zgargan (juda kam) — bir marta qayta
        // To'liq avtomatik qaytarilmadi: faktura topilmadi (o'chirilgan) yoki ortiqcha qism avansdan olinmadi (avans
        //   allaqachon sarflangan) — jim yo'qolmasin: «qo'lda qaytarish» navbatiga (admin «↩️ Qo'lda qaytarilishi kerak»).
        const unrec = Number(rv && rv.unrecovered)||0;
        if((rv && rv.ok === false) || unrec > 0.5){
          const why = (rv && rv.ok === false) ? ('faktura '+String(pay.invoiceId)+' avtomatik qaytarilmadi ('+String(rv.error||rv.reason||'xato')+')')
                                              : ('avans allaqachon sarflangan — '+unrec+' so‘m qaytarib olinmadi');
          await uzPayRef(b.transId).set({ status:'reversed', raw: await uzRaw(pay, { needsManualReverse:true,
            reverseNote:'Uzum qaytardi: '+why+' — QO‘LDA tuzating (som='+som+', studentId='+String(pay.studentId||'')+')' }) }, { merge:true });
          return { serviceId: UZUM.serviceId, transId: b.transId, status:'REVERSED', reverseTime: uzTs(), amount: (UZUM.amountUnit==='som'?som:som*100) };
        }
      } else {
        // ---- Firebase (rollback) — eski, atomik BO'LMAGAN yo'l ----
        const inv = await getInvoice(String(pay.invoiceId));
        if(inv){
          const amt = Number(inv.amount)||0, paid0 = Number(inv.paidAmount)||0;
          const fromInvoice = Math.min(som, paid0);            // paidAmount'dan ayiriladigan qism
          const fromCredit  = Math.max(0, som - fromInvoice);  // ortiqcha -> avansdan qaytariladi
          const newPaid = Math.max(0, paid0 - fromInvoice);
          const status = newPaid<=0 ? 'reversed' : (newPaid >= amt-0.5 ? 'paid' : 'partial');
          await db.collection('invoices').doc(String(pay.invoiceId)).set(
            { paidAmount:newPaid, status, reversedAt: FieldValue.serverTimestamp() }, { merge:true });
          if(fromCredit>0 && inv.studentId){
            let cr=0; try{ const c=await db.collection('student_credit').doc(String(inv.studentId)).get(); if(c.exists) cr=Number((c.data()||{}).credit)||0; }catch(e){}
            await db.collection('student_credit').doc(String(inv.studentId)).set({ studentId:String(inv.studentId), credit:Math.max(0,cr-fromCredit), updatedAt: FieldValue.serverTimestamp() }, { merge:true });
            await logCredit(String(inv.studentId), -fromCredit, Math.max(0,cr-fromCredit), 'reversed', 'uzum');
          }
        }
      }
    }
    // Pul qaytarilgan (applied) — holat shartsiz. Audit 2026-12-15 (M3): pul QO'LLANMAGAN (posbon ko'rinmadi) — SHARTLI: shu orada confirm
    //   pulni qo'llab 'confirmed' yozgan bo'lsa, holat jim 'reversed' bo'lib faktura to'langan qolardi (to'lovchiga esa pul qaytadi) ->
    //   qayta o'qib (uzReverse), qo'llangan yo'l bilan qaytaramiz.
    if(applied) await uzPayRef(b.transId).set({ status:'reversed' }, { merge:true });
    else if(!(await uzSetIf(b.transId, pay.status, { status:'reversed' }))) return UZ_RETRY;
  }
  return { serviceId: UZUM.serviceId, transId: b.transId, status:'REVERSED', reverseTime: uzTs(), amount: (UZUM.amountUnit==='som'?Number(pay.amount)||0:(Number(pay.amount)||0)*100) };
}
// ---- Audit 2026-12-15 (M3): Uzum confirm / reverse poygasi ----
//   Ikkalasi holatni JS'da o'qib, keyin SHARTSIZ yozardi: sekin confirm RPC'si + Uzum vaqt chegarasi -> reverse 'created'ni ko'rib 'reversed'
//   yozib REVERSED javob berardi (to'lovchiga pul qaytdi), so'ng confirm commit bo'lib 'confirmed' yozardi — faktura to'langan qolardi.
//   Endi holat SHARTLI yoziladi (compare-and-set, sms-worker.cjs dagi kabi): bitta UPDATE … WHERE id AND status = <o'qilgan holat>.
const UZ_RETRY = Symbol('uz-retry');
// true — yozildi; false — holat allaqachon boshqa so'rov bilan o'zgargan. Supabase mijozi yo'q / holat noma'lum — avvalgidek (shartsiz).
async function uzSetIf(transId, fromStatus, data){
  if(!db._sb || !fromStatus){ await uzPayRef(transId).set(data, { merge:true }); return true; }
  const { data: rows, error } = await db._sb.from('payments').update(data).eq('id', 'uzum_' + String(transId)).eq('status', String(fromStatus)).select('id');
  if(error) throw error;
  return (rows || []).length > 0;
}
// confirm pulni qo'llagan, lekin holatni yoza olmadi. Qayta o'qiymiz: 'confirmed' — parallel confirm yakunlagan (pul bir marta — posbon);
//   'reversed' / 'canceled' — Uzum qaytargan va REVERSED olgan (to'lovchiga pul qaytadi) -> qo'llangan pulni ham qaytaramiz: fakturaga —
//   reverse_payment (atomik, idempotent kalit 'reverse:uzum_<id>': reverse o'zi qaytargan bo'lsa — dup, ikki marta ayirilmaydi); balansga —
//   «qo'lda qaytarish» navbati. Boshqa holat (kutilmagan) — yana bir marta shartli yozib ko'riladi.
async function uzConfirmLost(b, pay, appliedTo){
  const ok = { serviceId: UZUM.serviceId, transId: b.transId, status:'CONFIRMED', confirmTime: uzTs() };
  const snap = await uzPayRef(b.transId).get(); const cur = snap.exists ? snap.data() : null;
  if(cur && cur.status === 'confirmed') return ok;
  if(cur && cur.status !== 'reversed' && cur.status !== 'canceled'
     && await uzSetIf(b.transId, cur.status, { status:'confirmed', raw: await uzRaw(cur, { appliedTo }) })) return ok;
  const som = Number(pay.amount)||0;
  let why = '';
  if(appliedTo === 'balance') why = 'pul o‘quvchi balansiga qo‘llangan edi';
  else if(db.rpc){
    const a = { p_invoice:String(pay.invoiceId), p_amount:som, p_provider:'uzum', p_ref:'uzum_'+String(b.transId) };
    let rv = null;
    try{ rv = await db.rpc('reverse_payment', a); if(rv && rv.error === 'retry') rv = await db.rpc('reverse_payment', a); }
    catch(e){ rv = { ok:false, error:String((e && (e.code||e.message)) || 'xato') }; }
    const unrec = Number(rv && rv.unrecovered)||0;
    if(rv && rv.ok === false) why = 'faktura '+String(pay.invoiceId)+' avtomatik qaytarilmadi ('+String(rv.error||rv.reason||'xato')+')';
    else if(unrec > 0.5) why = 'avans allaqachon sarflangan — '+unrec+' so‘m qaytarib olinmadi';
  }
  await uzPayRef(b.transId).set({ status: (cur && cur.status === 'canceled') ? 'canceled' : 'reversed', raw: await uzRaw(cur || pay, why
    ? { needsManualReverse:true, reverseNote:'Uzum qaytardi (confirm bilan bir vaqtda): '+why+' — QO‘LDA tuzating (som='+som+', studentId='+String(pay.studentId||'')+')' }
    : { reversedApplied:true }) }, { merge:true });
  return uzFail(UZ.CANCELLED);
}
async function uzStatus(b){
  if(String(b.serviceId) !== String(UZUM.serviceId)) return uzFail(UZ.INVALID_SERVICE);
  const snap = await uzPayRef(b.transId).get(); const pay = snap.exists ? snap.data() : null;
  if(!pay) return uzFail(UZ.NOT_FOUND);
  const map = { created:'CREATED', confirmed:'CONFIRMED', reversed:'REVERSED' };
  return { serviceId: UZUM.serviceId, transId: b.transId, status: map[pay.status] || 'CREATED' };
}
async function handleUzum(op, body){
  // create / confirm / reverse / status — transId shart: usiz hamma so'rov bitta «uzum_undefined» yozuviga tushib, bir-birini bosardi
  if(['create', 'confirm', 'reverse', 'status'].includes(op) && !String((body && body.transId) == null ? '' : body.transId).trim())
    return uzFail(String(body && body.serviceId) !== String(UZUM.serviceId) ? UZ.INVALID_SERVICE : UZ.NOT_ENOUGH_PARAMS);
  switch(op){
    case 'check':   return uzCheck(body);
    case 'create':  return uzCreate(body);
    case 'confirm': return uzConfirm(body);
    case 'reverse': return uzReverse(body);
    case 'status':  return uzStatus(body);
    default:        return uzFail(UZ.UNKNOWN_OP);
  }
}

/* ---------- HTTP server ---------- */
// Log uchun shaxsiy ma'lumotni yashirish (debug loglari yoqilib qolsa ham PII oqib ketmasin).
function redactPII(o){
  if(!o || typeof o!=='object') return o;
  const SENS=/name|fio|phone|tel|passport|pinfl|jshshir|address|manzil|guardian/i;
  const out=Array.isArray(o)?[]:{};
  for(const k of Object.keys(o)){ const v=o[k];
    if(SENS.test(k)) out[k]='***';
    else if(v && typeof v==='object') out[k]=redactPII(v);
    else out[k]=v; }
  return out;
}
const MAX_BODY = 8e6;   // ~8 MB chegara (Hik multipart hodisasi ham shu ichida)
// Tanani o'qish — HECH QACHON osilib qolmaydi: end/error/aborted/close hammasi resolve qiladi.
//   Chegaradan oshsa {tooLarge:true} qaytaradi (chaqiruvchi 413 beradi), req.destroy()dan keyin
//   'end' kelmasdi va await abadiy osilib qolardi.
function readBody(req){ return new Promise(resolve=>{
  const chunks=[]; let len=0, done=false, tooLarge=false;
  const finish=()=>{ if(done) return; done=true; resolve({ raw: tooLarge?'':Buffer.concat(chunks).toString('utf8'), tooLarge }); };
  req.on('data',c=>{ len+=c.length; if(len>MAX_BODY){ tooLarge=true; try{ req.destroy(); }catch(_){}; return finish(); } chunks.push(c); });
  req.on('end',finish);
  req.on('error',finish);
  req.on('aborted',finish);
  req.on('close',finish);
}); }
function parseBody(raw, ctype){
  if((ctype||'').includes('application/json')){ try{ return JSON.parse(raw||'{}'); }catch(e){ return {}; } }
  return Object.fromEntries(new URLSearchParams(raw||''));
}
// ---------- Hikvision yuz terminali: xodimlar keldi-ketdi + tanaffus ----------
function hikMapStatus(v){
  const x=String(v||'').toLowerCase().replace(/[\s_-]/g,'');
  if(x==='checkin') return 'in';
  if(x==='checkout') return 'out';
  if(x==='breakout') return 'break_out';
  if(x==='breakin') return 'break_in';
  return x||'unknown';
}
// Xom tanadan BALANSLANGAN {...} JSON bloklarini ajratadi (multipart + bitta POSTda bir nechta hodisa).
//   Qavs chuqurligини sanaydi; satr ("...") ichidagi qavs/tirnoqlar hisobga olinmaydi.
function hikJsonBlocks(s){
  s=String(s||''); const out=[]; let depth=0, start=-1, inStr=false, esc=false;
  for(let i=0;i<s.length;i++){ const c=s[i];
    if(inStr){ if(esc) esc=false; else if(c==='\\') esc=true; else if(c==='"') inStr=false; continue; }
    if(c==='"'){ inStr=true; continue; }
    if(c==='{'){ if(depth===0) start=i; depth++; }
    else if(c==='}'){ if(depth>0){ depth--; if(depth===0 && start>=0){ out.push(s.slice(start,i+1)); start=-1; } } }
  }
  return out;
}
// Bitta parsed obyektdan davomat maydonlari.
function hikFields(ev){
  const ace=(ev && (ev.AccessControllerEvent||ev.accessControllerEvent))||ev||{};
  return {
    personId:String(ace.employeeNoString||ace.employeeNo||ace.userID||ace.empNo||'').trim(),
    name:String(ace.name||ev.name||'').trim(),
    status:hikMapStatus(ace.attendanceStatus||ev.attendanceStatus||''),
    ts:String(ev.dateTime||ace.dateTime||ev.time||'').trim(),
    serial:String(ace.serialNo||ev.serialNo||'').trim(),
    device:String(ev.macAddress||ev.ipAddress||ev.deviceID||ace.deviceName||ace.devIndex||ev.devIndex||'').trim(),
    raw:ev
  };
}
// Barqaror (deterministik), QURILMA bilan nomlangan hodisa IDsi — idempotentlik uchun.
//   serialNo bir qurilmada noyob, lekin TURLI qurilmalarda takrorlanishi mumkin -> qurilma bilan namespace.
//   serial bo'lmasa: Date.now() ISHLATILMAYDI (qayta kelgan hodisa yangi ID olib DUBL bo'lardi);
//   o'rniga ts yoki xom hodisadan barqaror kalit.
function hikEventId(ev){
  const dev=(String(ev.device||'').replace(/[^0-9A-Za-z._:-]/g,'')) || 'dev';
  if(ev.serial) return 'hik_'+dev+'_'+ev.serial;
  const tms=Date.parse(ev.ts);
  if(ev.ts && !isNaN(tms)) return 'hik_'+dev+'_'+ev.personId+'_'+tms+'_'+ev.status;
  const h=crypto.createHash('sha1').update(dev+'|'+ev.personId+'|'+ev.status+'|'+JSON.stringify(ev.raw||'')).digest('hex').slice(0,16);
  return 'hik_'+dev+'_'+ev.personId+'_'+h;
}
// Xom tanadan hodisa(lar) massivi: JSON bloklar -> har biri; bo'lmasa butun JSON; bo'lmasa XML.
function hikEvents(raw){
  const s=String(raw||''); const evs=[];
  for(const b of hikJsonBlocks(s)){ try{ const o=JSON.parse(b); if(o && typeof o==='object') evs.push(hikFields(o)); }catch(_){} }
  if(evs.length) return evs;
  try{ const o=JSON.parse(s); if(o && typeof o==='object') return [hikFields(o)]; }catch(_){}
  const g=t=>{ const m=s.match(new RegExp('<'+t+'>([^<]*)</'+t+'>','i')); return m?m[1].trim():''; };
  // (audit 2026-12-15, A2-F6) XML hodisada ham QURILMA (EventNotificationAlert: macAddress / ipAddress, bo'lmasa deviceID / deviceName) —
  //   ID shu bilan nomlanadi (hikEventId). Avval XML'da qurilma o'qilmasdi: ikki terminalning bir xil serialNo'si «hik_dev_<serial>» bo'lib
  //   to'qnashar, keyingi hodisa oldingi xodimning skani ustiga yozilardi.
  return [{ personId:(g('employeeNoString')||g('employeeNo')).trim(), name:g('name'), status:hikMapStatus(g('attendanceStatus')), ts:g('dateTime')||g('time'), serial:g('serialNo')||g('serialNumber'),
            device:g('macAddress')||g('ipAddress')||g('deviceID')||g('deviceName'), raw:{ xml:s.slice(0,2000) } }];
}
// Eski nom (test/moslik uchun) — bitta hodisa.
function hikParse(raw){ return hikEvents(raw)[0] || { personId:'', name:'', status:'unknown', ts:'', serial:'', raw:null }; }
function hikDay(ts){ const m=String(ts||'').match(/^(\d{4}-\d{2}-\d{2})/); if(m) return m[1];
  try{ return new Date(ts||Date.now()).toISOString().slice(0,10); }catch(e){ return new Date().toISOString().slice(0,10); } }
// Terminal vaqti server soatidan qancha farq qilishi mumkin: eski — 7 kun (hik.maxLateDays; terminal internetsiz turib, keyin yuboradi),
//   kelajakda — 1 kun (soati biroz oldinda bo'lsa yozilaveradi). Tashqarisi — 'old' / 'future': davomatga emas, kutish ro'yxatiga.
const HIK_LATE_MS = (Number(HIK.maxLateDays) > 0 ? Number(HIK.maxLateDays) : 7) * 864e5, HIK_AHEAD_MS = 864e5;
function hikOutOfRange(tsStr, nowMs){ const t = Date.parse(tsStr); return t < nowMs - HIK_LATE_MS ? 'old' : t > nowMs + HIK_AHEAD_MS ? 'future' : ''; }
// Istalgan vaqtni Asia/Tashkent (+05:00, DST yo'q) formatiga keltiradi (taqvimda yo'q sana, masalan 31-fevral — null):
//   tz-ko'rsatilgan (Z yoki ±offset) -> o'sha instant +05:00 da; naive (offsetsiz) -> allaqachon mahalliy.
function hikRealDay(m){ const d=new Date(Date.UTC(+m[1], +m[2]-1, +m[3])); return d.getUTCMonth()===+m[2]-1 && d.getUTCDate()===+m[3] && !(+m[4]>23 || +m[5]>59 || +m[6]>59); }
function toTashkent(raw){
  const s=String(raw||'').trim(); if(!s) return null; const p=n=>String(n).padStart(2,'0');
  if(/[zZ]$|[+-]\d{2}:?\d{2}$/.test(s)){ const q=s.match(/^(\d{4})-(\d{2})-(\d{2})/), d=new Date(s); if(isNaN(d) || (q && !hikRealDay(q))) return null; const z=new Date(d.getTime()+5*3600000);
    return `${z.getUTCFullYear()}-${p(z.getUTCMonth()+1)}-${p(z.getUTCDate())}T${p(z.getUTCHours())}:${p(z.getUTCMinutes())}:${p(z.getUTCSeconds())}+05:00`; }
  const m=s.match(/^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?/);
  if(m && !hikRealDay(m)) return null;
  if(m) return `${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:${m[6]||'00'}+05:00`;
  return null;
}
// (audit 2026-12-15, A2-F6) Skanni yozish — mavjud BOSHQA yozuv ustiga hech qachon yozilmaydi: avval ATOMIK create (id band bo'lsa xato);
//   band bo'lsa o'qiladi — o'sha hodisaning o'zi (shaxs, vaqt, holat bir xil: terminal qayta yubordi) — idempotent, yozilmaydi; boshqa hodisa
//   (qurilmasiz XML'da serial takrori va h.k.) — hodisa mazmunidan BARQAROR qo'shimchali yangi id (qayta yuborilganda ham o'sha id).
//   Yozish xatosi — yuqoriga (handleHikEvent «failed»: javob 5xx, terminal hodisani qayta yuboradi). Avval set(merge) boshqa xodimning
//   skanini jim almashtirardi.
//   (audit 2026-12-17, R3-3 / R1b-1) «O'sha hodisa» — vaqt INSTANT bo'yicha (Date.parse): staff_checkins.ts — timestamptz, PostgREST uni
//   bazaning sessiya zonasida (Supabase — UTC) «…T03:01:00+00:00» qilib qaytaradi, yozilgani esa «…T08:01:00+05:00» (toTashkent). Avval satr
//   solishtirilardi — har qayta yuborish «boshqa hodisa» bo'lib alt / alt_2 id bilan TAKROR skan yozardi, 4-yuborishdan esa uchala id band —
//   doimiy 503 (terminal hodisani to'xtovsiz qayta yuboradi). Mazmuni bir xil (shaxs, instant, holat) to'qnashuv — takror (dup), yozilmaydi.
const hikTsMs=v=>{ const t=Date.parse(String(v==null?'':v)); return isNaN(t) ? null : t; };
const hikSameTs=(a,b)=>{ const x=hikTsMs(a), y=hikTsMs(b); return (x!=null && y!=null) ? x===y : String(a||'')===String(b||''); };
async function hikWrite(rec, table){
  const col=db.collection(table||'staff_checkins');
  // Vaqti yaroqsiz hodisa server vaqti bilan yoziladi (raw.vaqtXato — qurilma yuborgani): qayta kelganda vaqt boshqa bo'ladi, shu belgi solishtiriladi
  const bad=o=>o && o.raw && o.raw.vaqtXato!=null ? String(o.raw.vaqtXato) : null;
  const same=x=>!!x && String(x.personId||'')===rec.personId && String(x.status||'')===rec.status
    && (bad(rec)!=null ? bad(x)===bad(rec) : hikSameTs(x.ts, rec.ts));
  const alt=rec.id+'_'+crypto.createHash('sha1').update(rec.personId+'|'+rec.ts+'|'+rec.status).digest('hex').slice(0,10);
  for(const id of [rec.id, alt, alt+'_2']){
    try{ await col.doc(id).create(Object.assign({}, rec, { id })); return { id, dup:false }; }
    catch(e){
      let snap; try{ snap=await col.doc(id).get(); }catch(_){ throw e; }
      if(!snap || !snap.exists) throw e;              // id band emas — haqiqiy yozish xatosi
      if(same(snap.data())) return { id, dup:true };  // o'sha hodisa qayta keldi
    }
  }
  throw new Error('staff_checkins: id to\'qnashuvi hal bo\'lmadi ('+rec.id+')');
}
// Multipart tana chegara (boundary) bo'yicha bo'laklanadi va rasm bo'laklari tashlanadi: rasm baytlaridagi tasodifiy qo'shtirnoq undan keyingi
//   JSON'ni «satr ichida» qilib, hodisa jim yo'qolardi. Chegara sarlavhadan, bo'lmasa tananing birinchi qatoridan. Multipart emas — o'zi.
function hikParts(raw, ctype){
  const s=String(raw||''); let b=(/boundary="?([^";,\s]+)/i.exec(String(ctype||''))||[])[1];
  if(!b || !s.includes('--'+b)) b=(/^\s*--([^\r\n]{1,200}?)\s*\r?\n/.exec(s)||[])[1];
  if(!b) return [s];
  const out=[];
  for(const p of s.split('--'+b)){ const m=/^\s*\r?\n?([\s\S]*?)\r?\n\r?\n([\s\S]*)$/.exec(p); if(!m) continue;
    if(!/content-type:\s*(image|application\/octet-stream|video|audio)/i.test(m[1])) out.push(m[2]); }
  return out.length ? out : [s];
}
async function handleHikEvent(raw, ctype, nowMs){
  const now=nowMs||Date.now(); let evs=[];
  for(const p of hikParts(raw, ctype)) evs=evs.concat(hikEvents(p).filter(e=>e.personId || e.ts || e.serial));
  if(!evs.length){ evs=hikEvents(raw); if(!evs.some(e=>e.personId || e.ts || e.serial)) console.error('[HIK] hodisa o‘qilmadi: '+String(raw||'').length+' belgi, turi '+String(ctype||'—').split(';')[0].slice(0,40)); }   // mazmuni yozilmaydi
  // RAW tana ataylab LOGLANMAYDI — Hik multipart ichida yuz-shabloni (biometrik) / ism bo'lishi mumkin.
  if(HIK.debug) console.error('[HIK-EVENT]', JSON.stringify(evs.map(e=>({pid:e.personId,status:e.status,ts:e.ts,serial:e.serial,device:e.device}))));
  let written=0, skipped=0, failed=0, dups=0, held=0; const ids=[];
  for(const ev of evs){
    // FAQAT attributlanadigan davomat skani yoziladi: shaxs ID SHART.
    //   Eshik/tizim hodisalari va notanish yuz (employeeNo yo'q) -> o'tkazib yuboriladi.
    if(!ev.personId){ skipped++; continue; }
    const id=hikEventId(ev);   // qurilma bilan namespace + deterministik (idempotentlik)
    // Vaqtni DOIM Asia/Tashkent (+05:00, DST yo'q) ga keltiramiz -> sayt mahalliy soatni to'g'ri
    //   ko'rsatadi. Qurilma UTC (...Z) yuborsa — +5 soat suriladi; +05:00 yuborsa — o'zgarmaydi;
    //   offsetsiz (naive) yuborsa — allaqachon mahalliy deb olinadi. (Ilgari ev.ts as-is saqlanib,
    //   qurilma UTC yuborganda 07:37 -> 02:37 bo'lib ko'rinardi.)
    //   Yaroqsiz vaqt (taqvimda yo'q sana) — server vaqti bilan, belgi qo'yib: avval baza rad etib, terminal hodisani to'xtovsiz qayta yuborardi.
    const okTs = toTashkent(ev.ts), tsStr = okTs || toTashkent(new Date(now).toISOString());
    const rec = { id, personId:ev.personId, name:ev.name, status:ev.status, ts:tsStr, day:hikDay(tsStr), raw: okTs ? ev.raw : Object.assign({}, ev.raw, { vaqtXato: ev.ts.slice(0,40) }), createdAt: FieldValue.serverTimestamp() };
    if(!okTs) console.error('[HIK] hodisa vaqti yaroqsiz — server vaqti bilan yozildi:', id);
    try{
      const off = okTs ? hikOutOfRange(tsStr, now) : '';
      if(off){
        try{ const h=await hikWrite(Object.assign({}, rec, { reason: off }), 'staff_checkins_hold'); if(h.dup) dups++; else { held++; console.error('[HIK] hodisa vaqti shubhali ('+off+') — kutish ro‘yxatiga yozildi:', h.id, tsStr); } ids.push(h.id); continue; }
        catch(e){ if(!/staff_checkins_hold/.test(String(e && e.message))) throw e; console.error('[HIK] kutish ro‘yxati jadvali yo‘q (baza hali yangilanmagan) — avvalgidek yoziladi'); }
      }
      const w=await hikWrite(rec);
      if(w.dup) dups++; else written++;
      ids.push(w.id);
    }catch(e){ failed++; console.error('[HIK] yozishda xato:', e.message); }
  }
  // (A2-F6) birorta skan yozilmasa — ok:false: HTTP javobi 5xx (terminal qayta yuboradi; avval 200 qaytib, skan jim yo'qolardi)
  return { ok:failed===0, written, skipped, failed, dups, held, ids };
}

// Tartibli to'xtash (SIGTERM / SIGINT — serverni yangilash, qayta ishga tushirish): yangi ulanish qabul qilinmaydi, boshlangan so'rovlar (pul
//   qo'llash va holat yozuvi) oxirigacha bajariladi, keyin jarayon tugaydi. Avval signal so'rov o'rtasida uzib, pul qo'llangan, to'lov yozuvi
//   esa «prepared» bo'lib qolardi. Ulanish uzilgan bo'lsa ham ish tugashi kutiladi (busy). Cheklov (maxMs) — osilib qolgan so'rov
//   to'xtashni cheksiz ushlamasin (systemd standarti — 90 s).
function gracefulServer(handler, maxMs, exit){
  let busy = 0, stopping = false, closed = false;
  const done = () => { if(stopping && closed && busy === 0) exit(0); };
  const server = http.createServer(async (req, res) => {
    busy++;
    if(stopping) res.setHeader('Connection', 'close');
    try{ await handler(req, res); } finally{ busy--; done(); }
  });
  const stop = sig => {
    if(stopping) return; stopping = true;
    console.error('[STOP]', sig, '— boshlangan so‘rovlar:', busy);
    server.close(() => { closed = true; done(); });
    if(server.closeIdleConnections) server.closeIdleConnections();
    setTimeout(() => { console.error('[STOP] kutish vaqti tugadi — tugamagan so‘rovlar:', busy); exit(1); }, maxMs).unref();
  };
  return { server, stop };
}

if(require.main === module){
  const PORT = Number(CFG.port || 8790);
  const { server, stop } = gracefulServer(async (req, res) => {
    if(req.method === 'GET' && req.url === '/health'){ res.writeHead(200); return res.end('ok'); }
    if(req.method !== 'POST'){ res.writeHead(405); return res.end('POST kutiladi'); }
    const { raw, tooLarge } = await readBody(req);
    if(tooLarge){ res.writeHead(413); return res.end('payload too large'); }
    const body = parseBody(raw, req.headers['content-type']);
    // DIAGNOSTIKA: Click/Uzum aynan nima yuborishini ko'rish uchun (config.json: "debugPay": true).
    // Aniqlab bo'lgach o'chiring — loglar shaxsiy ma'lumot (ism/telefon/summa) o'z ichiga oladi.
    //   To'lovchi matnidagi maxfiy kod logda ham «[kod]» (maskPayer).
    if(CFG.debugPay && /^\/(click|uzum)\//.test(req.url)) console.error('[PAY-BODY]', req.url, JSON.stringify(await maskPayer(redactPII(body))));
    const send = obj => { res.writeHead(200, { 'Content-Type':'application/json' }); res.end(JSON.stringify(obj)); };
    try{
      if(req.url.startsWith('/click/prepare'))       send(await handlePrepare(body));
      else if(req.url.startsWith('/click/complete')) send(await handleComplete(body));
      else if(req.url.startsWith('/uzum/')){
        if(!uzumAuthOK(req.headers)){ res.writeHead(401, { 'Content-Type':'application/json' }); return res.end(JSON.stringify(uzFail(UZ.AUTH))); }
        const op = (req.url.split('?')[0].split('/')[2] || '');
        send(await handleUzum(op, body));
      }
      else if(req.url.startsWith('/hik/')){
        // Hikvision yuz terminali -> xodimlar keldi-ketdi. URL'dagi maxfiy segment bilan himoyalangan
        //   (qurilma qo'shimcha auth yubora olmaydi). Hodisa RAW tanada (multipart/XML/JSON).
        const seg = (req.url.split('?')[0].split('/')[2] || '');
        //   2026-12-22 (№10): namunadagi / qisqa kalit — o'chiq; hik.allowIps berilsa — faqat terminal(lar) IP'sidan.
        if(!HIK_OK || !tseq(seg, HIK.secret) || (HIK_IPS.size && !HIK_IPS.has(clientIp(req)))){ res.writeHead(404); return res.end('not found'); }
        // (audit 2026-12-15, A2-F6) yozilmagan skan bo'lsa — 503: terminal hodisani qayta yuboradi (qayta yozish idempotent — hikWrite)
        const hr = await handleHikEvent(raw, req.headers['content-type']);
        if(!hr.ok){ res.writeHead(503, { 'Content-Type':'application/json' }); return res.end(JSON.stringify(hr)); }
        send(hr);
      }
      else { res.writeHead(404); res.end('not found'); }
    }catch(e){ console.error('Xatolik:', e.message); res.writeHead(500); res.end('xatolik'); }
  }, 20000, code => process.exit(code));
  process.on('SIGTERM', () => stop('SIGTERM')); process.on('SIGINT', () => stop('SIGINT'));
  // FAQAT localhost — nginx (TLS) shu portga proxy qiladi. Provayder webhooklari api.iqror.uz (nginx) orqali keladi.
  server.listen(PORT, '127.0.0.1', () => console.log(`Iqror to'lov serveri tinglayapti 127.0.0.1:${PORT}  (/uzum/{check,create,confirm,reverse,status}, /click/prepare, /click/complete)`));
}

module.exports = { handlePrepare, handleComplete, handleUzum, uzumAuthOK, clickSign, md5, hikParse, hikEvents, hikFields, hikMapStatus, hikEventId, handleHikEvent, readBody, redactPII, maskPayer, clickOldSign, gracefulServer };
