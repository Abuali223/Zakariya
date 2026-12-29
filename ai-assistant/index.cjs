/**
 * Iqror — AI YORDAMCHI (assistant)
 * -------------------------------------------------------------------
 * Uchta vazifa (barchasi Claude AI orqali, serverda):
 *   1) chat            — sayt uchun ota-onalar yordamchisi (FAQ + qabul).
 *                        Faqat maktab ma'lumoti asosida javob beradi (UZ/RU).
 *   2) studentSummary  — bitta o'quvchi bo'yicha ota-onaga tushunarli oylik
 *                        xulosa (davomat/baho/monitoring/to'lov) yozadi.
 *   3) risk            — orqada qolayotgan o'quvchilarni aniqlaydi (qoida) va
 *                        har biriga qisqa AI tavsiya beradi.
 *
 * Kalit faqat shu serverda (config.json / ANTHROPIC_API_KEY). Saytga tushmaydi.
 * Firestore'ni Admin SDK orqali o'qiydi. HTTPS orqasida ishlating (CORS bor).
 *
 * Ishga tushirish:
 *   npm install
 *   cp config.example.json config.json     # kalit + service account + allowOrigin
 *   node index.cjs test                     # kalit ishlaydimi
 *   node index.cjs serve                     # HTTP server (/chat, /student-summary, /risk)
 *
 * Batafsil: README.md
 */
const fs = require('fs');
const path = require('path');
const http = require('http');

const CFG = JSON.parse(fs.readFileSync(path.join(__dirname, process.env.IQROR_CONFIG || 'config.json'), 'utf8'));
// Data qatlami: CFG.backend='supabase' -> Supabase, aks holda Firebase (rollback).
const { db, verifyToken } = require('../server/backend.js')({ ...CFG, __dir: __dirname });
const MODEL = CFG.model || 'claude-opus-4-8';
const RISK_ATT = Number(CFG.riskAttendance) || 80;   // davomat % — shundan past = xavf
const RISK_SCORE = Number(CFG.riskScore) || 60;      // umumiy ball — shundan past = xavf
// O'quvchi ma'lumoti (ism, davomat, baho, qarz) TASHQI AI xizmatiga ketadigan yo'llar (/student-summary, /risk) STANDART
//   holda O'CHIQ — huquqshunos ruxsatidan keyin config.json'da "allowStudentData": true qilinadi. Kod saqlanadi.
const ALLOW_STUDENT_DATA = CFG.allowStudentData === true;
const DISABLED_MSG = 'Bu xizmat vaqtincha o‘chirilgan';

// null/'' = NOMA'LUM (Number(null) 0 bo'lib, davomati hali yo'q yangi o'quvchi «past davomat (0%)» deb belgilanardi).
const num = v => { if (v == null || v === '') return null; const n = Number(v); return isNaN(n) ? null : n; };
const fmtSom = n => (Number(n)||0).toLocaleString('ru-RU').replace(/,/g,' ') + ' so‘m';
// To'lov muddati (egasi qarori 2026-11-30): M oy fakturasi SHU oyning 10-sanasigacha to'lanadi — 10-sanagacha qoldiq «kutilmoqda», 11-sanadan
//   QARZ; oldindan yaratilgan kelgusi oylar va oysiz faktura — qarz emas. admin.html DEBT-RULE invOverdue bilan AYNAN bir xil (app.kpi_debt_aging,
//   payments/sms-worker.cjs ham shu qoida). A3-F6 (audit 2026-12-15): avval «qarz»ga joriy oy (10-sanagacha) va kelgusi oylar ham kirardi.
//   month — 'YYYY-MM', today — Toshkent kuni 'YYYY-MM-DD'.
const PAY_DUE_DAY = 10;
function invOverdue(month, today){ const m=String(month==null?'':month).slice(0,7), t=String(today==null?'':today);
  if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(m) || !/^\d{4}-\d{2}-\d{2}/.test(t)) return false;
  const cur=t.slice(0,7); return m<cur || (m===cur && Number(t.slice(8,10))>PAY_DUE_DAY); }

/* ---------------- Claude ---------------- */
let _client = null, _key = null;
// Kalit: config.json → ANTHROPIC_API_KEY → Firestore secrets/ai (admin paneldan kiritilgan).
// secrets/ai ni faqat server (Admin SDK) o'qiy oladi; mijozlarga qoidada taqiqlangan.
async function apiKey(){
  if(_key) return _key;
  _key = CFG.anthropicKey || process.env.ANTHROPIC_API_KEY || '';
  if(!_key){ try{ const s = await db.collection('secrets').doc('ai').get(); if(s.exists) _key = s.data().anthropicKey || ''; }catch(e){} }
  return _key;
}
async function anthropic(){
  if(_client) return _client;
  const key = await apiKey();
  if(!key) throw new Error('Anthropic kaliti topilmadi (config.json, ANTHROPIC_API_KEY yoki secrets/ai — admin paneldan kiriting).');
  const Pkg = require('@anthropic-ai/sdk');
  const Anthropic = Pkg.default || Pkg;
  _client = new Anthropic({ apiKey: key });
  return _client;
}
async function askText(system, messages, maxTokens, effort){
  const r = await (await anthropic()).messages.create({
    model: MODEL, max_tokens: maxTokens || 700,
    thinking: { type: 'adaptive' },
    output_config: { effort: effort || 'medium' },
    system, messages
  });
  const block = (r.content || []).find(b => b.type === 'text');
  return ((block && block.text) || '').trim();
}

/* ---------------- Maktab bilimi (chatbot uchun kontekst) ----------------
 * Faqat ommaviy maktab ma'lumoti (sayt kontakti, tariflar, yo'nalishlar, qabul, FAQ) — o'quvchi/ota-ona ma'lumoti
 *   (students, student_private, users ...) bu yerda O'QILMAYDI va /chat orqali tashqi AI'ga ketmaydi.
 * To'lov qoidasi: maktabda FAQAT OYLIK to'lov — yillik / yarim yillik / choraklik reja va oldindan to'lov chegirmasi YO'Q.
 *   Bazadagi eski FAQ/tarif matnida shunday jumla bo'lsa — u AI'ga berilmaydi (tizim matnidagi qoida bilan birga). */
const NON_MONTHLY = [
  /(yillik|yarim\s*yillik|choraklik|oldindan)\s+to[‘'ʻ’`]?lov/i,
  /(yillik|choraklik|oldindan)[^.!?\n]{0,40}chegirma|chegirma[^.!?\n]{0,40}(yillik|choraklik|oldindan)/i,
  /(годов|полугодов|квартальн|поквартальн)[а-яё]*\s+оплат|предоплат/i,
  /(годов|полугодов|квартал|предоплат)[^.!?\n]{0,40}скидк|скидк[^.!?\n]{0,40}(годов|полугодов|квартал|предоплат)/i,
];
function dropNonMonthly(text){
  return String(text==null?'':text).split(/(?<=[.!?\n])/).filter(s => !NON_MONTHLY.some(re => re.test(s))).join('').trim();
}
// Yo'nalishlar — saytdagi «Yo'nalishlar» bo'limi matni (index.html: courses_sub, it_*, med_*; bazada bunday jadval yo'q). Sayt matni o'zgarsa —
//   shu yer ham (ai.test.cjs solishtiradi).
const DIRECTIONS = [
  'Umumta\'lim dasturi bilan birga har bir o‘quvchi IT yoki MED yo‘nalishida chuqurlashtirilgan dastur bo‘yicha o‘qiydi.',
  'IT yo‘nalishi (5–11-sinflar): Dasturlash, robototexnika va chuqurlashtirilgan matematika — haqiqiy amaliy loyihalar bilan. Bitiruvchilar portfolio bilan chiqadi.',
  'MED yo‘nalishi (7–11-sinflar): Biologiya, kimyo va anatomiya bo‘yicha kuchaytirilgan dastur — tibbiyot universitetlariga maqsadli tayyorgarlik.'
];
let _kb = null, _kbAt = 0;
async function loadKnowledge(force){
  if(!force && _kb && (Date.now() - _kbAt) < 5*60*1000) return _kb;   // 5 daqiqa kesh
  const [site, plans, faq, adm] = await Promise.all([
    db.collection('settings').doc('site').get().then(d=>d.exists?d.data():{}).catch(()=>({})),
    db.collection('plans').get().then(s=>s.docs.map(d=>d.data())).catch(()=>[]),
    db.collection('faq').get().then(s=>s.docs.map(d=>d.data())).catch(()=>[]),
    db.collection('admission_steps').get().then(s=>s.docs.map(d=>d.data())).catch(()=>[])
  ]);
  const c = site.contact || {};
  const lines = [];
  lines.push('MAKTAB: Iqror Academy — natijaga yo‘naltirilgan zamonaviy maktab (IT va MED yo‘nalishlari).');
  if(c.address) lines.push('Manzil: ' + c.address);
  if(c.phone)   lines.push('Telefon: ' + c.phone);
  if(c.telegram)lines.push('Telegram: ' + c.telegram);
  if(c.hours)   lines.push('Ish vaqti: ' + c.hours);
  if(plans.length){ lines.push('\nNARXLAR (tariflar):');
    plans.forEach(p=>{ lines.push(`- ${p.name_uz||p.name_ru||''}: ${p.price||''} (oyiga). ${dropNonMonthly((p.features_uz||'').replace(/\n/g,', '))}`); }); }
  lines.push('\nYO‘NALISHLAR:', ...DIRECTIONS.map(d=>`- ${d}`));
  if(adm.length){ lines.push('\nQABUL BOSQICHLARI:'); adm.forEach((a,i)=>lines.push(`${a.num||i+1}. ${a.title_uz||''} — ${dropNonMonthly(a.text_uz||'')}`)); }
  // FAQ: savoli yillik/choraklik/oldindan to'lov haqida bo'lsa yoki javobidan faqat shunday jumlalar qolsa — umuman olinadi
  //   (bunday savolga AI tizim matnidagi qoida bo'yicha «faqat oylik» deb javob beradi).
  const faqOk = faq.map(f=>({ q:String(f.q_uz||''), a:dropNonMonthly(f.a_uz||'') })).filter(f=>f.a && !NON_MONTHLY.some(re=>re.test(f.q)));
  if(faqOk.length){ lines.push('\nTEZ-TEZ BERILADIGAN SAVOLLAR:'); faqOk.forEach(f=>lines.push(`S: ${f.q}\nJ: ${f.a}`)); }
  _kb = lines.join('\n'); _kbAt = Date.now();
  return _kb;
}

/* ---------------- AI (test uchun mock berish mumkin) ---------------- */
function makeAI(){
  return {
    async chat(history, message, knowledge){
      const system = `Siz "Iqror Academy" xususiy maktabining rasmiy yordamchisisiz. Vazifangiz — ota-onalar va abituriyentlarning savollariga do'stona, aniq va qisqa javob berish.
QAT'IY QOIDALAR:
- FAQAT quyidagi maktab ma'lumotidan foydalaning. Ma'lumotda bo'lmagan narsani O'YLAB TOPMANG (ayniqsa narx, sana, kafolat). Bilmasangiz: "Bu savolga aniq javob uchun ma'muriyatga murojaat qiling" deb ayting va telefon/telegramni bering.
- Foydalanuvchi qaysi tilda yozsa (o'zbek yoki rus), o'sha tilda javob bering.
- Siyosat, din, maktabga aloqasiz mavzularга kirmang — muloyim rad eting.
- Javob 1-4 jumla, aniq. Kerak bo'lsa qabul (ariza) qoldirishni taklif qiling.
- TO'LOV: maktabda to'lov FAQAT OYLIK. Yillik, yarim yillik yoki choraklik to'lov rejasi va oldindan to'lov uchun chegirma YO'Q — quyidagi ma'lumotda (yoki suhbatda) boshqacha aytilgan bo'lsa ham. So'rashsa: "To'lov oylik amalga oshiriladi; yillik, choraklik yoki oldindan to'lov chegirmasi yo'q" deb ayting.
- KO'RINISH: javobni ODDIY MATN bilan yozing. Markdown ishlatmang — ** yoki * (qalin/kursiv), # (sarlavha) va boshidagi - / * (ro'yxat) belgilarini QO'YMANG. Ro'yxat kerak bo'lsa, har bandni yangi qatordan « • » belgisi bilan boshlang. Narxlarni « • Nomi: 1 900 000 so'm/oy » ko'rinishida yozing.

MAKTAB MA'LUMOTI:
${knowledge}`;
      const msgs = [];
      // Kirish hajmi cheklangan (har so'rov pullik): oxirgi 6 xabar, 1000 belgidan; savol — 1000 belgi (sahifadagi maydon 500 ga ruxsat beradi).
      (Array.isArray(history)?history:[]).slice(-6).forEach(m=>{ if(m && m.content) msgs.push({ role: m.role==='assistant'?'assistant':'user', content: String(m.content).slice(0,1000) }); });
      msgs.push({ role:'user', content: String(message||'').slice(0,1000) });
      return await askText(system, msgs, 600, 'low');
    },
    async studentSummary(dataText, lang){
      const L = lang==='ru' ? 'rus' : 'o‘zbek';
      const system = `Siz maktab o'qituvchisi bo'lib, ota-onaga farzandi haqida iliq, hurmatli va aniq oylik xulosa yozasiz. ${L} tilida. 4-6 jumla. Real raqamlarga tayaning, o'ylab topmang. Tuzilishi: umumiy holat → davomat → o'zlashtirish → nimaga e'tibor berish → to'lov holati (agar qarz bo'lsa muloyim eslatma). Ortiqcha rasmiyatchiliksiz.`;
      return await askText(system, [{ role:'user', content: dataText }], 500, 'low');
    },
    async riskNote(dataText, lang){
      const L = lang==='ru' ? 'rus' : 'o‘zbek';
      const system = `Siz o'quv ishlari bo'yicha mutaxassissiz. Orqada qolayotgan o'quvchi haqidagi raqamlarga qarab, ${L} tilida 1-2 jumlali aniq, amaliy tavsiya bering (nima qilish kerak). Qisqa.`;
      return await askText(system, [{ role:'user', content: dataText }], 200, 'low');
    }
  };
}

/* ---------------- Ma'lumot yuklash (Firestore) ---------------- */
async function loadStudentData(sid, today){   // today — Toshkent kuni 'YYYY-MM-DD' (sinov uchun; standart — bugun)
  // sid — hujjat id yoki studentId (import qilingan bolada ular farq qiladi). AYNAN BITTA o'quvchi qatoriga mos kelsa — o'sha;
  //   to'qnash kalit (bir nechta qator — eski import) -> null: boshqa bolaning ma'lumoti aralashmasin (RLS bilan bir xil qoida).
  sid = String(sid||''); if(!sid) return null;
  const [byId, bySid] = await Promise.all([ db.collection('students').doc(sid).get(), db.collection('students').where('studentId','==',sid).get() ]);
  const rows = new Map(); if(byId.exists) rows.set(byId.id, byId.data()); (bySid.docs||[]).forEach(d => rows.set(d.id, d.data()));
  if(rows.size !== 1) return null;
  const [docId, s] = [...rows.entries()][0];
  const key = String((s && s.studentId) || docId);   // davomat/monitoring/faktura/uy vazifasi — kanonik studentId bilan
  // Uy vazifasi belgilari (homework_marks, egasi 2026-11-30: maktabda baho qo'yilmaydi — faqat «bajardi / bajarmadi»); jadval hali
  //   bo'lmagan eski bazada — bo'sh (xulosa to'xtamaydi).
  const [attSnap, monSnap, invSnap, hwSnap] = await Promise.all([
    db.collection('attendance').where('studentId','==',key).get(),
    db.collection('monitoring').where('studentId','==',key).get(),
    db.collection('invoices').where('studentId','==',key).get(),
    db.collection('homework_marks').where('studentId','==',key).get().catch(() => ({ docs: [] }))
  ]);
  // Davomat % — admin.html recomputeAttendancePct / bazadagi trigger (attendance-sync.sql) bilan BIR XIL formula:
  //   (keldi + kech) / (jami − bemor − sababli). Avval bemor/sababli kunlar ham maxrajga kirib, AI boshqa raqam aytardi.
  let present=0,late=0,absent=0,total=0,sick=0,excused=0;
  attSnap.docs.forEach(d=>{ const days=(d.data()||{}).days||{}; Object.values(days).forEach(st=>{ if(st==='sick'){ sick++; return; } if(st==='excused'){ excused++; return; } total++; if(st==='present')present++; else if(st==='late')late++; else if(st==='absent')absent++; }); });
  const attPct = total?Math.round(100*(present+late)/total):null;   // avval ko'paytirish (trigger bilan bir xil yaxlitlash)
  const monBySub={}; monSnap.docs.forEach(d=>{ const m=d.data(); if(m && m.status==='approved' && typeof m.score==='number') (monBySub[m.subject||'—']=monBySub[m.subject||'—']||[]).push(m.score); });
  const mon = Object.keys(monBySub).map(k=>({ subject:k, avg: Math.round(monBySub[k].reduce((a,b)=>a+b,0)/monBySub[k].length) }));
  const inv = invSnap.docs.map(d=>d.data());
  // Balans-aware: qisman to'lov (paidAmount) ham hisobga olinadi.
  const paidAmt = i => i.status==='paid' ? (Number(i.amount)||0) : ((i.status==='reversed'||i.status==='canceled')?0:(Number(i.paidAmount)||0));   // admin.html paidAmt bilan bir xil
  const paid = inv.reduce((x,i)=>x+paidAmt(i),0);
  // A3-F6: qarz — faqat MUDDATI O'TGAN oylar qoldig'i; pending — joriy oyning muddati hali kelmagan qoldig'i (admin.html debtAgingCalc: m0).
  const day = /^\d{4}-\d{2}-\d{2}$/.test(String(today||'')) ? String(today) : new Date(Date.now()+5*3600e3).toISOString().slice(0,10);
  const rem = i => (i.status==='canceled'||i.status==='reversed') ? 0 : Math.max(0,(Number(i.amount)||0)-paidAmt(i));
  const due     = inv.reduce((x,i)=>x+((i.month && invOverdue(i.month, day)) ? rem(i) : 0),0);
  const pending = inv.reduce((x,i)=>x+((i.month && !invOverdue(i.month, day) && String(i.month).slice(0,7)<=day.slice(0,7)) ? rem(i) : 0),0);
  let hwDone=0, hwNot=0; (hwSnap.docs||[]).forEach(d=>{ const st=(d.data()||{}).status; if(st==='done') hwDone++; else if(st==='not_done') hwNot++; });
  return { s, attPct, present, late, absent, total, sick, excused, mon, paid, due, pending, hwDone, hwNot };
}
function studentDataText(d){
  const s=d.s; const g=Number(s.grade)||0;
  const L=[];
  L.push(`O‘quvchi: ${s.name||''} (${g===0?'Tayyorlov':g+'-sinf'} ${s.classLetter||s.track||''}, ${s.lang==='ru'?'rus':'o‘zbek'} sinf).`);
  L.push(`Davomat: ${d.attPct==null?'ma’lumot yo‘q':d.attPct+'%'} (kelgan ${d.present}, kechikkan ${d.late}, kelmagan ${d.absent}, jami ${d.total} kun${(d.sick||d.excused)?`; bemor ${d.sick||0}, sababli ${d.excused||0} — foizga kirmaydi`:''}).`);
  L.push(`Umumiy ball: ${s.score==null?'—':s.score}.`);
  if(d.mon.length) L.push('Monitoring (fan — ball): ' + d.mon.map(m=>`${m.subject} ${m.avg}`).join(', ') + '.');
  if(d.hwDone || d.hwNot) L.push(`Uy vazifalari: bajardi ${d.hwDone}, bajarmadi ${d.hwNot} (${Math.round(100*d.hwDone/(d.hwDone+d.hwNot))}%).`);
  L.push(`To‘lov: to‘langan ${fmtSom(d.paid)}, qarz ${fmtSom(d.due)}${d.pending ? `; joriy oy to‘lovi ${fmtSom(d.pending)} — muddati ${PAY_DUE_DAY}-sanagacha, hali qarz emas` : ''}.`);
  return L.join('\n');
}

/* ---------------- Xavf tahlili (qoida) ---------------- */
function assessRisk(s){
  const att = num(s.attendance), score = num(s.score);
  const reasons = [];
  if(att!=null && att < RISK_ATT) reasons.push(`past davomat (${att}%)`);
  if(score!=null && score>0 && score < RISK_SCORE) reasons.push(`past ball (${score})`);
  return reasons;
}
// Arxivdagi o'quvchi (chiqarilgan yoki bitirgan, chiqqan kuni kelgan) xavf tahliliga KIRMAYDI — admin.html stuArchived() bilan
//   bir xil qoida: holat 'chiqdi' va chiqqan kun (exitAt, bo'lmasa stopFrom) bugun (Toshkent) yoki o'tgan, yoki sana yo'q.
function isArchived(s, today){
  if(!s || String(s.payStatus||'')!=='chiqdi') return false;
  const d=[s.exitAt, s.stopFrom].map(v=>String(v||'').slice(0,10)).find(v=>/^\d{4}-\d{2}-\d{2}$/.test(v));
  return !d || d <= String(today || new Date(Date.now()+5*3600e3).toISOString().slice(0,10));
}
async function riskScan(withAI, lang){
  const snap = await db.collection('students').get();
  const flagged = [], today = new Date(Date.now()+5*3600e3).toISOString().slice(0,10);
  snap.docs.forEach(d=>{ const s=d.data(); if(isArchived(s, today)) return; const reasons=assessRisk(s); if(reasons.length) flagged.push({ studentId: s.studentId||d.id, name: s.name||'', grade: s.grade||0, classLetter: s.classLetter||s.track||'', lang: s.lang||'uz', attendance: num(s.attendance), score: num(s.score), reasons }); });
  flagged.sort((a,b)=>(a.score||0)-(b.score||0) || (a.attendance||0)-(b.attendance||0));
  if(withAI){ const ai = makeAI();
    for(const f of flagged){
      try{ f.recommendation = await ai.riskNote(`Ism: ${f.name}. Sinf: ${f.grade}. Davomat: ${f.attendance}%. Ball: ${f.score}. Sabab: ${f.reasons.join(', ')}.`, lang||(f.lang==='ru'?'ru':'uz')); }
      catch(e){ f.recommendation=''; }
    }
  }
  return flagged;
}

/* ---------------- Autentifikatsiya / ruxsat (RLS bilan bir xil model) ----------------
 * verifyToken(jwt) -> uid (Supabase). Rol users.role'dan, farzand egaligi
 * child_claims'dan (2b). Bu server service_role bilan ishlaydi (RLS'ni chetlab
 * o'tadi), shuning uchun maxfiy endpointlarda ruxsatni O'ZIMIZ tekshiramiz. */
function bearer(req){
  const h = req.headers['authorization'] || req.headers['Authorization'] || '';
  const m = /^Bearer\s+(.+)$/i.exec(String(h).trim());
  return m ? m[1].trim() : '';
}
async function userRole(uid){
  // Tasdiq kutayotgan / bloklangan hisob — rolsiz (bazadagi rol funksiyalari bilan bir xil).
  try{ const d = await db.collection('users').doc(uid).get(); const u = d.exists ? (d.data()||{}) : {};
    return ['pending','blocked'].includes(String(u.status||'')) ? '' : String(u.role||''); }
  catch(e){ return ''; }
}
// Ota-ona shu bolaga bog'langanmi — bazadagi app.owns_child qoidasi bilan bir xil: faqat FAOL bog'lanish, va sid FAQAT bitta
//   o'quvchi qatorining kaliti (hujjat id yoki studentId). To'qnash kalit (eski import) — hech narsa ochilmaydi (aks holda
//   service_role bilan o'qilgani uchun boshqa oila bolasining ma'lumoti AI xulosasiga tushardi).
async function ownsChild(uid, sid){
  if(!uid || !sid) return false;
  try{
    const snap = await db.collection('child_claims').where('uid','==',uid).where('studentId','==',sid).get();
    if(!(snap.docs||[]).some(d => { const st = (d.data()||{}).status; return st == null || st === '' || st === 'active'; })) return false;
    const [byId, bySid] = await Promise.all([
      db.collection('students').where('id','==',sid).get(),
      db.collection('students').where('studentId','==',sid).get()
    ]);
    return new Set([...(byId.docs||[]), ...(bySid.docs||[])].map(d => d.id)).size <= 1;
  }
  catch(e){ return false; }
}
// /chat — jamoat endpointi (kirmagan tashrifchilar uchun). Auth emas, lekin
// token-burn/DoS'ni kamaytirish uchun oddiy IP throttle.
const _hits = new Map();
// MUHIM: nginx `$proxy_add_x_forwarded_for` HAQIQIY mijoz IP'sini XFF ning ENG O'NGIGA qo'shadi.
// Mijoz yuborgan soxta chap qiymatga ISHONMAYMIZ (aks holda throttle chetlab o'tiladi -> cost-DoS).
// Shuning uchun ENG O'NGDAGI (nginx qo'shgan) qiymatni olamiz; yo'q bo'lsa — soket manzili.
function clientIp(req){
  const xff = String(req.headers['x-forwarded-for']||'').split(',').map(s=>s.trim()).filter(Boolean);
  return (xff.length ? xff[xff.length-1] : (req.socket && req.socket.remoteAddress)) || '?';
}
// Global /chat cheklovi — bitta mijoz emas, BUTUN endpoint uchun (Anthropic xarajati himoyasi): kunlik (chatDailyCap, 2000) va soatlik
//   (chatHourlyCap, standart — kunlikning 1/8 qismi: 250). Avval ko'p manzildan kelgan oqim kunlik chegarani bir necha daqiqada tugatib,
//   chatni kun oxirigacha hamma uchun to'xtatardi; endi eng ko'pi — shu soat oxirigacha, bir soatlik xarajat ham cheklangan.
// Kun — Toshkent vaqti bilan: chegaralar soat 05:00 da emas, 00:00 da yangilanadi.
const tkIso = () => new Date(Date.now() + 5*3600e3).toISOString();
let _chatDay = tkIso().slice(0,10), _chatDayCount = 0, _chatHour = '', _chatHourCount = 0;
function chatGlobalOk(){
  const now = tkIso(), d = now.slice(0,10), h = now.slice(0,13);
  if(d !== _chatDay){ _chatDay = d; _chatDayCount = 0; }
  if(h !== _chatHour){ _chatHour = h; _chatHourCount = 0; }
  const day = Number(CFG.chatDailyCap) || 2000, hour = Number(CFG.chatHourlyCap) || Math.max(20, Math.ceil(day / 8));
  if(_chatHourCount >= hour || _chatDayCount >= day) return false;   // rad etilgan so'rov hisobga kirmaydi
  _chatHourCount++; _chatDayCount++;
  return true;
}
// Xavfsizlik tekshiruvi 2026-12-22 (№3): bitta manba butun kunlik chegarani (chatDailyCap) yeb, saytdagi chatni kun oxirigacha
//   HAMMA uchun to'xtatib qo'ya olardi (lokal nusxada isbotlangan). Endi: har IP uchun (IPv6 — butun /64) kunlik chegara
//   chatDailyPerIp (standart 100) — u UMUMIY hisoblagichdan OLDIN tekshiriladi, rad etilgan so'rov umumiy chegarani yemaydi.
//   Xotira himoyasi endi eskirgan yozuvlarni o'chiradi (avval _hits.clear() — hammaning daqiqalik limitini nolga qaytarardi).
const { ipKey } = require('../auth/net.cjs');
const _ipDay = new Map();   // kalit -> { d: 'YYYY-MM-DD', n }
function chatAllowed(req){
  const ip = ipKey(clientIp(req)) || clientIp(req);
  const now = Date.now(), win = 60*1000, LIM = Number(CFG.chatRateLimit) || 20;
  const arr = (_hits.get(ip)||[]).filter(t => now - t < win);
  arr.push(now); _hits.set(ip, arr);
  if(_hits.size > 20000) for(const [k, v] of _hits) if(!v.some(t => now - t < win)) _hits.delete(k);
  if(arr.length > LIM) return false;
  const d = tkIso().slice(0,10);
  const day = _ipDay.get(ip);
  const n = (day && day.d === d) ? day.n + 1 : 1;
  _ipDay.set(ip, { d, n });
  if(_ipDay.size > 50000) for(const [k, v] of _ipDay) if(v.d !== d) _ipDay.delete(k);
  if(n > (Number(CFG.chatDailyPerIp) || 100)) return false;
  return chatGlobalOk();
}
// /sheet (Google Sheets importi) — O'Z cheklovlari, /chat'nikidan ALOHIDA. Avval chatAllowed ishlatilardi: CSV o'qish AI
//   chaqirmasa ham AI xarajati chegarasini (chatDailyCap) yeyardi va token so'ralmasdi — bitta IP kun oxirigacha sayt
//   chatbotini ham, Direktor importini ham 429 qilib qo'yardi. Endi: IP oynasi (token tekshiruvidan OLDIN — anonim oqim
//   GoTrue'ga yetmaydi) -> Direktor tokeni -> foydalanuvchi oynasi + alohida kunlik hisoblagich (faqat ruxsatli so'rov sanaladi).
const _sheetIpHits = new Map(), _sheetUidHits = new Map();
let _sheetDay = tkIso().slice(0,10), _sheetDayCount = 0;
function sheetWindowOk(map, key, lim){
  const now = Date.now(), arr = (map.get(key)||[]).filter(t => now - t < 60*1000);
  arr.push(now); map.set(key, arr);
  if(map.size > 20000) map.clear();       // xotira himoyasi
  return arr.length <= lim;
}
function sheetDayOk(){
  const d = tkIso().slice(0,10);
  if(d !== _sheetDay){ _sheetDay = d; _sheetDayCount = 0; }
  _sheetDayCount++;
  return _sheetDayCount <= (Number(CFG.sheetDailyCap) || 300);
}
// Import tugmasi faqat Direktorda (admin.html: canDeleteStudents) — server ham shuni talab qiladi.
const SHEET_ROLES = new Set(['director']);

/* ---------------- HTTP handlerlar ---------------- */
async function handleChat(body){
  const knowledge = await loadKnowledge();
  const reply = await makeAI().chat(body.history || [], body.message || '', knowledge);
  return { reply };
}
async function handleStudentSummary(body){
  const d = await loadStudentData(body.studentId);
  if(!d) return { error: 'not_found' };
  const summary = await makeAI().studentSummary(studentDataText(d), body.lang || (d.s.lang==='ru'?'ru':'uz'));
  return { summary };
}
async function handleRisk(body){
  const students = await riskScan(body.withAI !== false, body.lang);
  return { count: students.length, students };
}

/* ---------------- Google Sheets import (ommaviy CSV proksi) ----------------
 * Faqat docs.google.com — SSRF yo'q: id/gid ichki quriladi, boshqa host mumkin emas.
 * Ommaviy («havolasi bor hamma ko'radi») jadval CSV'sini qaytaradi. Bazaga tegmaydi. */
function parseSheetRef(u){
  try{
    const url = new URL(String(u||''));
    if(!/(^|\.)docs\.google\.com$/.test(url.hostname)) return null;
    const m = url.pathname.match(/\/spreadsheets\/d\/([a-zA-Z0-9\-_]+)/); if(!m) return null;
    let gid = null;
    const qg = url.searchParams.get('gid'); const hg = (url.hash||'').match(/gid=(\d+)/);
    if(qg && /^\d+$/.test(qg)) gid = qg; else if(hg) gid = hg[1];
    return { id: m[1], gid };
  }catch(e){ return null; }
}
// Yo'naltirish (redirect) qo'lda kuzatiladi: har qadamda manzil faqat https va Google Sheets hostlari (docs.google.com,
//   *.googleusercontent.com — CSV shu yerdan beriladi). Kirish sahifasiga (accounts.google.com) yo'naltirsa — jadval ochiq emas.
const SHEET_HOST = /^(docs\.google\.com|([a-z0-9-]+\.)+googleusercontent\.com)$/;
async function fetchCsv(u){
  let r, text;
  try{
    for(let hop = 0; ; hop++){
      const at = new URL(u);
      if(at.protocol !== 'https:' || at.port || !SHEET_HOST.test(at.hostname)) return { err: at.hostname === 'accounts.google.com' ? 'not_public' : 'fetch_failed' };
      r = await fetch(u, { redirect:'manual' });
      if(![301,302,303,307,308].includes(r.status)) break;
      const to = r.headers.get('location');
      if(!to || hop >= 5) return { err:'fetch_failed' };
      u = new URL(to, u).toString();
    }
    text = await r.text();
  }catch(e){ return { err:'fetch_failed' }; }
  if(!r.ok) return { err: (r.status===401||r.status===403||r.status===404) ? 'not_public' : 'fetch_failed' };
  if(/^\s*<(!doctype|html)/i.test(text)) return { err:'not_public' };   // login/HTML sahifa = ochiq emas
  return { text };
}
async function handleSheet(body){
  const ref = parseSheetRef(body.url);
  if(!ref) return { error:'bad_url' };
  const base = 'https://docs.google.com/spreadsheets/d/' + ref.id;
  const g = ref.gid!=null ? ('&gid=' + ref.gid) : '';
  // 1) export?format=csv (gid bo'lsa — o'sha varaq, bo'lmasa — birinchi varaq)
  // 2) gviz/tq (ba'zan export bo'sh qaytadi, gviz ishlaydi) — zaxira
  const urls = [ base + '/export?format=csv' + g, base + '/gviz/tq?tqx=out:csv' + g ];
  let lastErr = 'not_public';
  for(const u of urls){
    const res = await fetchCsv(u);
    if(res.err){ lastErr = res.err; continue; }
    if(res.text && res.text.replace(/[\s,]/g,'').length){ return { csv: res.text }; }  // bo'sh emas
    lastErr = 'empty_sheet';   // varaq bo'sh yoki noto'g'ri varaq (gid)
  }
  return { error: lastErr };
}

/* ---------------- Server ---------------- */
// So'rov ishlovchisi (serve() va sinov — ai.test.cjs — shuni ishlatadi).
function makeRequestHandler(){
  const ORIGIN = CFG.allowOrigin || '*';
  return (req,res)=>{
    res.setHeader('Access-Control-Allow-Origin', ORIGIN);
    res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
    if(req.method === 'OPTIONS'){ res.writeHead(204); return res.end(); }
    // Sog'liq tekshiruvi — sayt shu orqali server tirikligini biladi (AI so'rovsiz, arzon)
    if(req.method === 'GET' && req.url.startsWith('/health')){ res.writeHead(200,{'Content-Type':'application/json'}); return res.end(JSON.stringify({ ok:true, model: MODEL })); }
    if(req.method !== 'POST'){ res.writeHead(405); return res.end('POST only'); }
    let raw=''; req.on('data',c=>{ raw+=c; if(raw.length>1e6) req.destroy(); });
    req.on('end', async()=>{
      let body={}; try{ body = raw?JSON.parse(raw):{}; }catch(e){ res.writeHead(400); return res.end('{"error":"bad_json"}'); }
      try{
        let out;
        if(req.url.startsWith('/chat')){
          if(!chatAllowed(req)){ res.writeHead(429, {'Content-Type':'application/json'}); return res.end('{"error":"rate_limited"}'); }
          out = await handleChat(body);
        }
        else if((req.url.startsWith('/student-summary') || req.url.startsWith('/risk')) && !ALLOW_STUDENT_DATA){
          // O'quvchi ma'lumoti tashqi AI'ga ketmasin: sozlamada allowStudentData: true bo'lmaguncha yopiq (410, bazaga tegmaydi).
          res.writeHead(410, {'Content-Type':'application/json; charset=utf-8'});
          return res.end(JSON.stringify({ error:'disabled', message: DISABLED_MSG }));
        }
        else if(req.url.startsWith('/student-summary')){
          // Maxfiy: o'quvchi bahosi/davomati/QARZI. Faqat DIREKTOR (rollar yangilangach 'admin' = ma'muriyat rahbari — moliyani
          //   ko'rmaydi; zavuch ham qarzni ko'rmaydi) YOKI shu farzand egasi (ota-ona).
          const uid = await verifyToken(bearer(req));
          if(!uid){ res.writeHead(401, {'Content-Type':'application/json'}); return res.end('{"error":"auth_required"}'); }
          const role = await userRole(uid);
          const allowed = role==='director' || await ownsChild(uid, String(body.studentId||''));
          if(!allowed){ res.writeHead(403, {'Content-Type':'application/json'}); return res.end('{"error":"forbidden"}'); }
          out = await handleStudentSummary(body);
        }
        else if(req.url.startsWith('/risk')){
          // Maxfiy: barcha xavf ostidagi o'quvchilar ro'yxati (davomat + ball). Faqat direktor / O'IBDO' (zavuch).
          const uid = await verifyToken(bearer(req));
          if(!uid){ res.writeHead(401, {'Content-Type':'application/json'}); return res.end('{"error":"auth_required"}'); }
          const role = await userRole(uid);
          if(!(role==='director' || role==='zavuch')){ res.writeHead(403, {'Content-Type':'application/json'}); return res.end('{"error":"forbidden"}'); }
          out = await handleRisk(body);
        }
        else if(req.url.startsWith('/sheet')){
          // Ommaviy Google Sheets CSV'sini o'qib beradi (import uchun). Bazaga tegmaydi. Faqat Direktor tokeni bilan, o'z cheklovi
          //   bilan (yuqorida, sheetWindowOk) — /chat'ning kunlik AI chegarasiga tegmaydi.
          if(!sheetWindowOk(_sheetIpHits, clientIp(req), Number(CFG.sheetIpRateLimit) || 30)){ res.writeHead(429, {'Content-Type':'application/json'}); return res.end('{"error":"rate_limited"}'); }
          const uid = await verifyToken(bearer(req));
          if(!uid){ res.writeHead(401, {'Content-Type':'application/json'}); return res.end('{"error":"auth_required"}'); }
          if(!SHEET_ROLES.has(await userRole(uid))){ res.writeHead(403, {'Content-Type':'application/json'}); return res.end('{"error":"forbidden"}'); }
          if(!sheetWindowOk(_sheetUidHits, uid, Number(CFG.sheetRateLimit) || 10)){ res.writeHead(429, {'Content-Type':'application/json'}); return res.end('{"error":"rate_limited"}'); }
          // Kunlik chegara — ALOHIDA xato: u daqiqa oynasi kabi bir daqiqada emas, faqat UTC yarim tunda tiklanadi. Avval ikkalasi
          //   ham 'rate_limited' edi va admin.html «Bir daqiqadan so'ng qayta urinib ko'ring» derdi — Direktor kun bo'yi behuda urinardi.
          if(!sheetDayOk()){ res.writeHead(429, {'Content-Type':'application/json'}); return res.end('{"error":"daily_cap"}'); }
          out = await handleSheet(body);
        }
        else { res.writeHead(404); return res.end('{"error":"not_found"}'); }
        res.writeHead(200, {'Content-Type':'application/json; charset=utf-8'});
        res.end(JSON.stringify(out));
      }catch(e){ console.error('ERR', e.message); res.writeHead(500, {'Content-Type':'application/json'}); res.end(JSON.stringify({error:'server'})); }   // 2026-12-22: ichki xato matni mijozga berilmaydi (faqat jurnalga)
    });
  };
}
function serve(){
  const PORT = Number(CFG.port) || 8791;
  const server = http.createServer(makeRequestHandler());
  require('../server/lifecycle.cjs').attachLifecycle(server, 'ai-assistant');
  // FAQAT localhost — nginx (TLS) shu portga proxy qiladi. Tashqaridan to'g'ridan-to'g'ri kirish yopiladi.
  server.listen(PORT, '127.0.0.1', ()=>console.log(`Iqror AI yordamchi tinglayapti 127.0.0.1:${PORT}  (/chat, /sheet${ALLOW_STUDENT_DATA ? ', /student-summary, /risk' : '; /student-summary, /risk — o‘chiq (allowStudentData)'}) · model ${MODEL}`));
}

/* ---------------- CLI ---------------- */
if(require.main === module){
  const mode = process.argv[2];
  (async()=>{
    if(mode === 'serve'){ serve(); return; }               // process ochiq qoladi
    if(mode === 'test'){
      process.stdout.write(`Model: ${MODEL} · kalit tekshirilmoqda… `);
      const t = await askText('Siz sinov yordamchisisiz.', [{role:'user',content:'Faqat "ok" deb javob bering.'}], 20, 'low');
      console.log(/ok/i.test(t) ? '✓ ISHLAYAPTI — kalit to‘g‘ri.' : '⚠ javob: '+t);
    } else if(mode === 'chat'){
      const kb = await loadKnowledge(); const msg = process.argv.slice(3).join(' ') || 'Narxlar qancha?';
      console.log('SAVOL:', msg); console.log('JAVOB:', await makeAI().chat([], msg, kb));
    } else if((mode === 'summary' || (mode === 'risk' && process.argv[3]!=='norec')) && !ALLOW_STUDENT_DATA){
      // HTTP yo'llari bilan bir xil qoida: o'quvchi ma'lumoti tashqi AI'ga faqat allowStudentData: true bo'lsa ketadi.
      console.error(`${DISABLED_MSG} (o‘quvchi ma’lumoti tashqi AI’ga yuborilmaydi; config.json: "allowStudentData": true). Faqat qoida bo‘yicha ro‘yxat: node index.cjs risk norec`);
      process.exit(1);
    } else if(mode === 'summary'){
      const sid = process.argv[3]; if(!sid){ console.error('node index.cjs summary IQ-0002'); process.exit(1); }
      const d = await loadStudentData(sid); if(!d){ console.error('topilmadi'); process.exit(1); }
      console.log(await makeAI().studentSummary(studentDataText(d), process.argv[4]||'uz'));
    } else if(mode === 'risk'){
      const list = await riskScan(process.argv[3]!=='norec', 'uz');
      console.log(`Xavf ostida: ${list.length} o‘quvchi`);
      list.forEach(f=>console.log(`- ${f.name} (${f.studentId}): ${f.reasons.join(', ')}${f.recommendation?' → '+f.recommendation:''}`));
    } else {
      console.error('Buyruqlar:\n  node index.cjs test\n  node index.cjs serve\n  node index.cjs chat "narx qancha?"\n  node index.cjs summary IQ-0002 [uz|ru]\n  node index.cjs risk');
      process.exit(1);
    }
    process.exit(0);
  })().catch(e=>{ console.error('Xatolik:', e.stack||e.message); process.exit(1); });
}

module.exports = { makeAI, loadKnowledge, loadStudentData, studentDataText, assessRisk, isArchived, riskScan, handleChat, handleStudentSummary, handleRisk, handleSheet, parseSheetRef, makeRequestHandler, dropNonMonthly, invOverdue };
