// Attribution (findStudentByPhone) sinovi: bir xil telefonли to'lovlar noto'g'ri
// bolaга ko'r-ko'rona tushmasin. Soxta Supabase ustida handlePrepare (freeform).
//   node payments/attr.test.cjs
const fs = require('fs'), path = require('path'), crypto = require('crypto'), Module = require('module');

const { makeFake } = require('./_fake-sb.cjs');
const state = { student_private: {}, students: {}, student_codes: {}, payments: {}, invoices: {} };
const orig = Module._load;
Module._load = function (req) { if (req === '@supabase/supabase-js') return { createClient: () => makeFake(state) }; return orig.apply(this, arguments); };

const CFGFILE = path.join(__dirname, '_attr-config.json');
const SECRET = 'ATTRSECRET';
fs.writeFileSync(CFGFILE, JSON.stringify({ backend: 'supabase', supabaseUrl: 'http://x', serviceRoleKey: 'k', click: { serviceId: '111', secretKey: SECRET } }));
process.env.IQROR_CONFIG = '_attr-config.json';
const { handlePrepare, handleComplete } = require('./index.cjs');

let fails = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ FAIL ') + m); if (!c) fails++; };
function sign(p) { return crypto.createHash('md5').update([p.click_trans_id, p.service_id, SECRET, p.merchant_trans_id, p.amount, p.action, p.sign_time].join('')).digest('hex'); }
let ctN = 1000;
async function prep(name, phone, klass, amount) {
  const p = { click_trans_id: String(++ctN), service_id: '111', merchant_trans_id: name, amount: String(amount || 2900000), action: '0', sign_time: '2026-09-10 08:00:00', param2: klass || '', param3: phone || '' };
  p.sign_string = sign(p);
  await handlePrepare(p);
  return state.payments['click_' + p.click_trans_id] || {};
}

(async () => {
  // Seed: IQ-9259 (Oyzekov Abdulloh) parent phone 970000008. Siblings do NOT have this phone.
  state.student_private['IQ-9259'] = { id: 'IQ-9259', parentPhone: '+998970000008' };
  state.students['IQ-9259'] = { id: 'IQ-9259', studentId: 'IQ-9259', name: 'Oyzekov Abdulloh Xojiakbar', grade: 3, classLetter: 'B' };

  // T1: correct child name -> matched to IQ-9259
  let r = await prep('Oyzekov Abdulloh Xojiakbar', '970000008', '3B');
  ok(r.matched === true && r.studentId === 'IQ-9259', `T1 to'g'ri ism -> IQ-9259 (via=${r.raw && r.raw.via})`);

  // T2: DIFFERENT child (Qobuljonov), same phone -> name mismatch -> NOT credited (unmatched)
  r = await prep('Qobuljonov Abdurrohman', '970000008', '5A');
  ok(r.matched === false && !r.studentId, `T2 boshqa ism (Qobuljonov) -> biriktirilmagan (via=${r.raw && r.raw.via})`);

  // T3: no name provided -> DON'T blindly trust phone -> unmatched (admin qo'lda biriktiradi)
  r = await prep('', '970000008', '');
  ok(r.matched === false && !r.studentId, `T3 ism yo'q -> biriktirilmagan (via=${r.raw && r.raw.via})`);

  // T4: two siblings share phone -> disambiguate by name
  state.student_private['IQ-9256'] = { id: 'IQ-9256', parentPhone: '+998910000000' };
  state.students['IQ-9256'] = { id: 'IQ-9256', studentId: 'IQ-9256', name: 'Oyzekov Muhammadulloh', grade: 2, classLetter: 'B' };
  state.student_private['IQ-9259'].parentPhone2 = '910000000';   // both now share 910000000
  state.student_private['IQ-9256'].parentPhone = '910000000';
  r = await prep('Oyzekov Muhammadulloh', '910000000', '2B');
  ok(r.matched === true && r.studentId === 'IQ-9256', `T4 aka-uka -> ism bilan Muhammadulloh=IQ-9256 (via=${r.raw && r.raw.via})`);
  r = await prep('Oyzekov Abdulloh Xojiakbar', '910000000', '3B');
  ok(r.matched === true && r.studentId === 'IQ-9259', 'T4b aka-uka -> ism bilan Abdulloh=IQ-9259');

  // T5: siblings share phone, name matches NEITHER -> ambiguous -> unmatched
  r = await prep('Butunlay Boshqa Odam', '910000000', 'ZZ');
  ok(r.matched === false && !r.studentId, 'T5 aka-uka, ism hech kimга mos emas -> biriktirilmagan');

  // T6: KIRIL alifbosida ism (baza LOTINда) -> translit bilan mos -> AYNAN o'sha o'quvchiga.
  //   IQ-9259 = "Oyzekov Abdulloh Xojiakbar" (lotin). Ota-ona kirilда yozadi (970000008 -> yolg'iz IQ-9259).
  state.student_private['IQ-9259'].parentPhone2 = '';   // 970000008 yana yolg'iz IQ-9259 bo'lsin
  r = await prep('Ойзеков Абдуллоҳ Хожиакбар', '970000008', '3 б');
  ok(r.matched === true && r.studentId === 'IQ-9259', `T6 kiril ism (lotin baza) -> IQ-9259 (via=${r.raw && r.raw.via})`);

  // T7: aka-uka (bir telefon), KIRIL ism bilan to'g'ri bolага -> IQ-9256 (Muhammadulloh).
  state.student_private['IQ-9259'].parentPhone2 = '910000000';   // yana ikkalasi 910000000
  r = await prep('Ойзеков Муҳаммадуллоҳ', '910000000', '2 б');
  ok(r.matched === true && r.studentId === 'IQ-9256', `T7 aka-uka kiril ism -> Muhammadulloh=IQ-9256 (via=${r.raw && r.raw.via})`);

  // T8: LOTIN ism, sinf KIRILда ("6 б") — translit sinf mosligини ta'minlaydi (nomlar farq qilса ham).
  //   Bu yerда ism aniq (Xadicha) bo'lgani uchun ism bo'yicha mos keladi; sinf kirilда ham buzmaydi.
  state.student_private['IQ-0300'] = { id: 'IQ-0300', parentPhone: '+998915151777' };
  state.students['IQ-0300'] = { id: 'IQ-0300', studentId: 'IQ-0300', name: 'Tirgunboyeva Xadicha', grade: 6, classLetter: 'b' };
  r = await prep('Тиргунбоева Хадича', '915151777', '6 б');
  ok(r.matched === true && r.studentId === 'IQ-0300', `T8 kiril ism+sinf -> IQ-0300 (via=${r.raw && r.raw.via})`);

  // T9: IMPORT qilingan o'quvchi (doc id != studentId). student_private/student_codes doc id = students.id —
  //   to'lov yozuvida KANONIK studentId bo'lishi shart (aks holda Moliya tekshiruvi o'quvchini ikkiga bo'lib,
  //   «Qo'llash» pulni ikki marta qo'llardi; to'lov tarixi/chekda ko'rinmasdi).
  state.student_private['fbX9kQ2'] = { id: 'fbX9kQ2', parentPhone: '+998901112233' };
  state.students['fbX9kQ2'] = { id: 'fbX9kQ2', studentId: 'IQ-0042', name: 'Karimov Sardor', grade: 5, classLetter: 'A' };
  r = await prep('Karimov Sardor', '901112233', '5A');
  ok(r.matched === true && r.studentId === 'IQ-0042', `T9 telefon (doc id fbX9kQ2) -> KANONIK IQ-0042 (got ${r.studentId})`);
  state.student_codes['fbX9kQ2'] = { id: 'fbX9kQ2', code: 'K7Q2ZP' };
  r = await prep('IQ-0042 K7Q2ZP', '', '');
  ok(r.matched === true && r.studentId === 'IQ-0042', `T10 «IQ-0042 KOD» (kod doc id bo'yicha) -> IQ-0042 (got ${r.studentId}, via=${r.raw && r.raw.via})`);
  r = await prep('K7Q2ZP', '', '');
  ok(r.matched === true && r.studentId === 'IQ-0042', `T11 faqat KOD -> KANONIK IQ-0042 (got ${r.studentId})`);
  // T12: HOZIRGI kod formati — 12 belgi (audit-4.sql / gen_student_code: upper(md5) 1..12). Avval regex {5,8}
  //   bo'lgani uchun «faqat kod» bilan to'lov topilmay, 'unmatched' bo'lib qolardi.
  state.student_codes['fbX9kQ2'] = { id: 'fbX9kQ2', code: '3FA9C21B7D0E' };
  r = await prep('3fa9c21b7d0e', '', '');
  ok(r.matched === true && r.studentId === 'IQ-0042', `T12 faqat 12 belgili KOD -> KANONIK IQ-0042 (got ${r.studentId}, via=${r.raw && r.raw.via})`);
  r = await prep('IQ-0042 3FA9C21B7D0E', '', '');
  ok(r.matched === true && r.studentId === 'IQ-0042', `T12b «IQ-0042 + 12 belgili KOD» -> IQ-0042 (got ${r.studentId})`);
  // T13: 12 xonali telefon raqami «kod» deb adashtirilmaydi — kod topilmasa avvalgidek telefon yo'liga o'tadi
  //   (ism yo'q -> 'ambiguous' -> admin qo'lda biriktiradi; avvalgi xatti-harakat bilan bir xil).
  r = await prep('998901112233', '901112233', '');
  ok(r.raw && r.raw.via !== 'code' && r.matched !== true, `T13 12 xonali raqam kod emas -> telefon yo'li (via=${r.raw && r.raw.via}, matched=${r.matched})`);
  // T14: O'CHIRILGAN o'quvchining kodi qolib ketgan («arvoh») — to'lov o'sha kalitga TUSHMAYDI (qo'lda biriktirish navbatiga)
  state.student_codes['fbGHOST1'] = { id: 'fbGHOST1', code: '0A1B2C3D4E5F' };
  r = await prep('0a1b2c3d4e5f', '', '');
  ok(r.matched !== true && !(r.raw && r.raw.via === 'code') && r.studentId !== 'fbGHOST1', `T14 o'chirilgan o'quvchi kodi -> biriktirilmagan (got ${r.studentId}, via=${r.raw && r.raw.via})`);
  r = await prep('fbGHOST1 0A1B2C3D4E5F', '', '');
  ok(r.matched !== true && r.studentId !== 'fbGHOST1', `T14a «arvohID + kod» -> biriktirilmagan (got ${r.studentId})`);
  // T14b: o'chirilgan doc 'IQ-0042' kodi, lekin tirik o'quvchi (fbX9kQ2) studentId'si 'IQ-0042' -> IQ-0042
  state.student_codes['IQ-0042'] = { id: 'IQ-0042', code: '9F8E7D6C5B4A' };
  r = await prep('9f8e7d6c5b4a', '', '');
  ok(r.matched === true && r.studentId === 'IQ-0042', `T14b o'chirilgan dublikat kodi -> tirik IQ-0042 (got ${r.studentId})`);

  // ===== PAY-ATTR (2026-12): ism variantlari, aka-uka himoyasi, to'lov tarixidan o'rganish, sabab (raw.why) =====
  //   Ism va telefonlar to'qima (+998 00 …). Avvalgi qoida (bitta so'z to'liq mos) ism variantini rad etar, familiyasi bir xil
  //   BOSHQA farzandni esa «mos» deb o'tkazardi.
  const addStu = (id, name, grade, cls, phone, phone2) => {
    state.students[id] = { id, studentId: id, name, grade, classLetter: cls };
    if (phone !== undefined) state.student_private[id] = { id, parentPhone: phone, parentPhone2: phone2 || '' };
  };
  const via = r => `via=${r.raw && r.raw.via}, why=${r.raw && r.raw.why}, how=${r.raw && r.raw.how}, src=${r.raw && r.raw.src}, n=${r.raw && r.raw.cands}`;
  const unm = (r, why, n) => r.matched === false && !r.studentId && r.raw && r.raw.why === why && (n === undefined || r.raw.cands === n);

  // P1: ism varianti (x↔h, u↔a, «-xon»), birorta so'z to'liq mos EMAS -> endi biriktiriladi (avval — qo'lda)
  addStu('IQ-7101', 'Muhammadsinova Xadichaxon', 6, 'B', '+998001110001');
  r = await prep('Mahammadsinova Hadicha', '+998 00 111 00 01', '6b');
  ok(r.matched === true && r.studentId === 'IQ-7101' && r.raw.via === 'phone' && r.raw.how === 'name' && r.raw.src === 'card' && r.raw.why === undefined,
    `P1 ism varianti (Xadichaxon ~ Hadicha) -> IQ-7101 (${via(r)})`);

  // P2: kartasida telefon YO'Q aka-uka: telefon Jasurniki, yozilgan ism — Bobur -> Jasurga TUSHMAYDI ('other'), qo'lda
  addStu('IQ-7102', 'Sinovov Jasur', 9, 'A', '+998001110002');
  addStu('IQ-7103', 'Sinovov Bobur', 6, 'B');
  r = await prep('Sinovov Bobur', '001110002', '6b');
  ok(unm(r, 'other', 1) && r.raw.via === 'ambiguous', `P2 telefon egasi Jasur, ism Bobur (telefonsiz aka-uka) -> biriktirilmagan (${via(r)})`);
  // P3: ota-onaning o'z ismi (familiya mos, sinf yozilmagan) — avvalgi qoida saqlanadi: telefon egasiga ('overlap')
  r = await prep('Sinovov Rustam', '001110002', '');
  ok(r.matched === true && r.studentId === 'IQ-7102' && r.raw.how === 'overlap', `P3 ota-ona ismi (familiya) -> IQ-7102 (${via(r)})`);
  // P3b: o'sha, lekin yozilgan sinf (6) telefon egasining sinfiga (9) zid -> boshqa farzand bo'lishi mumkin -> qo'lda ('name')
  r = await prep('Sinovov Rustam', '001110002', '6-sinf');
  ok(unm(r, 'name', 1), `P3b familiya mos, sinf zid (6 / 9) -> biriktirilmagan (${via(r)})`);
  r = await prep('Sinovov Rustam', '001110002', '9 а');
  ok(r.matched === true && r.studentId === 'IQ-7102' && r.raw.how === 'overlap', `P3c familiya mos, sinf mos («9 а») -> IQ-7102 (${via(r)})`);
  r = await prep('Sinovov Rustam', '001110002', '11-A');
  ok(unm(r, 'name', 1), `P3f familiya mos, sinf zid (11 / 9) -> biriktirilmagan (${via(r)})`);
  // P3d: sinfi noma'lum o'quvchi (grade bo'sh) — yozilgan sinf zid deb hisoblanmaydi
  addStu('IQ-7110', 'Sinovxonov Elyor', '', '', '+998001110010');
  r = await prep('Sinovxonov Rustam', '001110010', '7b');
  ok(r.matched === true && r.studentId === 'IQ-7110' && r.raw.how === 'overlap', `P3d sinfi noma'lum o'quvchi, familiya mos -> IQ-7110 (${via(r)})`);
  // P3e: «xxx» kabi sinf (raqamsiz) — zid emas
  r = await prep('Sinovov Rustam', '001110002', 'xxx');
  ok(r.matched === true && r.studentId === 'IQ-7102', `P3e sinf «xxx» -> IQ-7102 (${via(r)})`);

  // P4: TARIX — kartada telefon yo'q, lekin shu telefondan avval xodim qo'lda biriktirgan (applied) -> keyingisi o'zi biriktiriladi
  addStu('IQ-7104', 'Sinovova Malika', 4, 'A');
  const ago = d => new Date(Date.now() - d * 864e5).toISOString();
  state.payments['click_h1'] = { id: 'click_h1', provider: 'click', matched: true, status: 'applied', studentId: 'IQ-7104', payerPhone: '+998 00 111 00 04', amount: 100, createdAt: ago(30) };
  r = await prep('Sinovova Malika', '001110004', '4a');
  ok(r.matched === true && r.studentId === 'IQ-7104' && r.raw.src === 'history' && r.raw.how === 'name', `P4 tarix (avval qo'lda biriktirilgan telefon) -> IQ-7104 (${via(r)})`);
  // P4b: tarix bor, lekin ism mos emas -> qo'lda ('name')
  r = await prep('Sinovov Akmal', '001110004', '');
  ok(unm(r, 'name', 1), `P4b tarix bor, ism boshqa -> biriktirilmagan (${via(r)})`);
  // P4c: eski tarix (730 kundan oldin), qaytarilgan (reversed) yoki biriktirilmagan to'lov — hisobga olinmaydi
  addStu('IQ-7105', 'Sinovova Zarina', 5, 'A');
  state.payments['click_h2'] = { id: 'click_h2', provider: 'click', matched: true, status: 'applied', studentId: 'IQ-7105', payerPhone: '001110005', amount: 100, createdAt: ago(800) };
  state.payments['click_h3'] = { id: 'click_h3', provider: 'click', matched: true, status: 'reversed', studentId: 'IQ-7105', payerPhone: '001110006', amount: 100, createdAt: ago(10) };
  state.payments['click_h4'] = { id: 'click_h4', provider: 'click', matched: false, status: 'unmatched', studentId: 'IQ-7105', payerPhone: '001110011', amount: 100, createdAt: ago(10) };
  state.payments['uzum_h5'] = { id: 'uzum_h5', provider: 'uzum', matched: true, status: 'applied', studentId: 'IQ-7105', payerPhone: '001110012', amount: 100, createdAt: ago(10) };
  state.payments['click_h8'] = { id: 'click_h8', provider: 'click', matched: false, status: 'applied', studentId: 'IQ-7105', payerPhone: '001110021', amount: 100, createdAt: ago(10) };
  for (const [ph, lbl] of [['001110005', 'eski (800 kun)'], ['001110006', 'reversed'], ['001110011', 'matched=false'], ['001110012', 'Uzum'], ['001110021', 'matched=false, applied']]) {
    r = await prep('Sinovova Zarina', ph, '5a');
    ok(unm(r, 'phone', 0) && r.raw.via === 'notfound', `P4c tarix: ${lbl} -> hisobga olinmaydi (${via(r)})`);
  }
  state.payments['click_h6'] = { id: 'click_h6', provider: 'click', matched: true, status: 'paid', studentId: 'IQ-7105', payerPhone: '998001110013', amount: 100, createdAt: ago(5) };
  r = await prep('Sinovova Zarina', '+998 00 111 00 13', '');
  ok(r.matched === true && r.studentId === 'IQ-7105' && r.raw.src === 'history', `P4d tarix: status «paid» ham hisobga olinadi (${via(r)})`);

  // P5: aka-uka (bir telefon) — ism varianti bilan ajratiladi (avval: ikkalasida familiya mos -> sinfsiz qo'lda)
  addStu('IQ-7106', 'Sinovov Xumoyun', 7, 'A', '+998001110007');
  addStu('IQ-7107', 'Sinovov Bekzod', 3, 'B', '001110007');
  r = await prep('Sinovov Humoyun', '001110007', '');
  ok(r.matched === true && r.studentId === 'IQ-7106' && r.raw.how === 'name', `P5 aka-uka, ism varianti -> IQ-7106 (${via(r)})`);
  // P5b: ota-ona ismi (ikkalasiga familiya mos) + sinf raqami bittasiga mos -> o'sha ('overlap', sinf zid emas)
  r = await prep('Sinovov Rustam', '001110007', '3b');
  ok(r.matched === true && r.studentId === 'IQ-7107' && r.raw.how === 'overlap', `P5b aka-uka, familiya + sinf raqami -> IQ-7107 (${via(r)})`);
  // P5c: ajratadigan belgi yo'q -> qo'lda ('siblings', 2 nomzod)
  r = await prep('Sinovov Rustam', '001110007', '');
  ok(unm(r, 'siblings', 2), `P5c aka-uka, ism / sinf ajratmaydi -> biriktirilmagan (${via(r)})`);
  // P5d: egizaklar (Xasan / Xusan): «Husan» -> Xusan (100% vs 78%, farq >= 15%), «Hasan» -> Xasan
  addStu('IQ-7108', 'Sinovov Xasan', 5, 'A', '+998001110009');
  addStu('IQ-7109', 'Sinovov Xusan', 5, 'A', '001110009');
  r = await prep('Sinovov Husan', '001110009', '5a');
  ok(r.matched === true && r.studentId === 'IQ-7109' && r.raw.how === 'name', `P5d egizak «Husan» -> Xusan IQ-7109 (${via(r)})`);
  r = await prep('Sinovov Hasan', '001110009', '5a');
  ok(r.matched === true && r.studentId === 'IQ-7108' && r.raw.how === 'name', `P5e egizak «Hasan» -> Xasan IQ-7108 (${via(r)})`);
  // P5f: ikkala aka-ukaga yaqin ism (86% / 79%, farq < 15%), sinf ajratmaydi -> qo'lda
  addStu('IQ-7111', 'Sinovova Mohinur', 8, 'A', '+998001110014');
  addStu('IQ-7112', 'Sinovova Muhinur', 8, 'A', '001110014');
  r = await prep('Sinovova Mohinura', '001110014', '8a');
  ok(unm(r, 'siblings', 2), `P5f aka-uka, ism ikkalasiga yaqin (farq < 15%) -> biriktirilmagan (${via(r)})`);

  // P5g: aka-uka ismlari yaqin (Mohinur / Muhinur, bir sinf) — to'liq yozilgan ism hal qiladi
  r = await prep('Sinovova Mohinur', '001110014', '8a');
  ok(r.matched === true && r.studentId === 'IQ-7111' && r.raw.how === 'name', `P5g aka-uka, to'liq ism -> IQ-7111 (${via(r)})`);
  // P5h: aka-uka, eng mos ism ham 75% dan past (49%) — farq katta bo'lsa ham avtomatik emas -> qo'lda
  addStu('IQ-7118', 'Sinovbekova Zarina', 4, 'A', '+998001110022');
  addStu('IQ-7119', 'Sinovbekova Gulnora', 5, 'B', '001110022');
  r = await prep('Sinovbekova Gulyoz', '001110022', '');     // Gulnora ~49%, Zarina ~3% -> 'siblings'
  ok(unm(r, 'siblings', 2), `P5h aka-uka, eng mos ism < 75% -> biriktirilmagan (${via(r)})`);
  // P5i: aka-uka, ism ikkalasiga yaqin (86% / 79%), yozilgan sinf faqat biriniki -> o'sha ('overlap'); boshqa aka-ukaning yuqoriroq
  //   balli «boshqa o'quvchi» hisoblanmaydi (u ham telefon nomzodi)
  addStu('IQ-7120', 'Sinovjonova Mohinur', 8, 'A', '+998001110020');
  addStu('IQ-7121', 'Sinovjonova Muhinur', 7, 'B', '001110020');
  r = await prep('Sinovjonova Mohinura', '001110020', '7b');
  ok(r.matched === true && r.studentId === 'IQ-7121' && r.raw.how === 'overlap', `P5i aka-uka, sinf raqami hal qiladi -> IQ-7121 (${via(r)})`);
  // P5j: aka-uka ichidan ism bo'yicha tanlangan (Xumoyun 89%), lekin telefonsiz BOSHQA o'quvchiga (Xumoyunbek 100%) ko'proq mos -> qo'lda
  addStu('IQ-7122', 'Sinovov Xumoyunbek', 6, 'A');
  r = await prep('Sinovov Humoyunbek', '001110007', '');
  ok(unm(r, 'other', 2), `P5j aka-uka, ism telefonsiz boshqa o'quvchiga ko'proq mos -> biriktirilmagan (${via(r)})`);

  // P6: «boshqa o'quvchiga ko'proq mos» chegarasi (5%): telefon Muhinurniki (yolg'iz), Mohinur — telefonsiz
  addStu('IQ-7113', 'Sinovqulova Mohinur', 2, 'A');
  addStu('IQ-7114', 'Sinovqulova Muhinur', 2, 'B', '+998001110015');
  r = await prep('Sinovqulova Mohinura', '001110015', '');   // Muhinur 79% , Mohinur 86% (+7% > 5%) -> 'other'
  ok(unm(r, 'other', 1), `P6 ism boshqa (telefonsiz) o'quvchiga 7% ko'proq mos -> biriktirilmagan (${via(r)})`);
  r = await prep('Sinovqulova Mahinur', '001110015', '');    // ikkalasiga 84% (teng) -> telefon egasiga
  ok(r.matched === true && r.studentId === 'IQ-7114' && r.raw.how === 'name', `P6b ism ikkalasiga teng mos -> telefon egasi IQ-7114 (${via(r)})`);
  // P6e: boshqa o'quvchi atigi 1% ko'proq mos (90% / 89%) — farq 5% dan kam -> telefon egasiga
  addStu('IQ-7123', 'Sinovaliyev Muhammadali', 3, 'A', '+998001110023');
  addStu('IQ-7124', 'Sinovaliyev Muhammadamin', 3, 'B');
  r = await prep('Sinovaliyev Muhammadami', '001110023', '');
  ok(r.matched === true && r.studentId === 'IQ-7123' && r.raw.how === 'name', `P6e boshqa o'quvchi 1% ko'proq mos -> telefon egasi IQ-7123 (${via(r)})`);
  // P6f: aka-uka: eng mosi 80% (Muhammadamin), ikkinchisi 69% (Muhammadaziz; 75% dan past, lekin farq 11% < 15%) -> qo'lda
  state.student_private['IQ-7124'] = { id: 'IQ-7124', parentPhone: '+998001110024', parentPhone2: '' };
  addStu('IQ-7125', 'Sinovaliyev Muhammadaziz', 6, 'A', '001110024');
  r = await prep('Sinovaliyev Muhammadam', '001110024', '');
  ok(unm(r, 'siblings', 2), `P6f aka-uka 80% / 69% (farq < 15%) -> biriktirilmagan (${via(r)})`);
  // P6c: NAME_OK chegarasi: 75.1% -> ism bo'yicha ('name'); 67.5% -> faqat familiya ('overlap')
  addStu('IQ-7115', 'Sinovbekov Sardorbek', 10, 'A', '+998001110016');
  r = await prep('Sinovbekov Sarvarbek', '001110016', '');
  ok(r.matched === true && r.studentId === 'IQ-7115' && r.raw.how === 'name', `P6c 75% moslik -> 'name' (${via(r)})`);
  addStu('IQ-7116', 'Sinovbekova Gulnoza', 10, 'B', '+998001110017');
  r = await prep('Sinovbekova Gulyoz', '001110017', '');
  ok(r.matched === true && r.studentId === 'IQ-7116' && r.raw.how === 'overlap', `P6d 67% moslik -> 'overlap' (${via(r)})`);

  // P7: sabab (raw.why / raw.cands) — «Biriktirilmagan to'lovlar»dagi «Sabab» ustuni uchun
  r = await prep('Sinovova Nodira', '+998 00 111 99 99', '');
  ok(unm(r, 'phone', 0) && r.raw.via === 'notfound', `P7 telefon hech qayerda yo'q -> why=phone (${via(r)})`);
  r = await prep('Sinovova Nodira', '', '');
  ok(unm(r, 'nophone', 0) && r.raw.via === 'nophone', `P7b telefon yozilmagan -> why=nophone (${via(r)})`);
  r = await prep('', '001110002', '');
  ok(unm(r, 'noname', 1) && r.raw.via === 'ambiguous', `P7c ism yozilmagan -> why=noname (${via(r)})`);
  r = await prep('Sinovxonova Nodira', '001110016', '');
  ok(unm(r, 'name', 1), `P7d telefon bitta o'quvchida, ism butunlay boshqa -> why=name (${via(r)})`);
  // P7e: Click complete sababni saqlaydi (raw birlashtiriladi)
  { const ct = String(++ctN), q = { click_trans_id: ct, service_id: '111', merchant_trans_id: 'Sinovova Nodira', amount: '2900000', action: '0', sign_time: '2026-09-10 08:00:00', param2: '', param3: '001119998' };
    q.sign_string = sign(q); await handlePrepare(q);
    const pid = state.payments['click_' + ct].merchant_prepare_id;
    const c = { click_trans_id: ct, service_id: '111', merchant_trans_id: q.merchant_trans_id, merchant_prepare_id: String(pid), amount: q.amount, action: '1', error: '0', sign_time: q.sign_time };
    c.sign_string = crypto.createHash('md5').update([c.click_trans_id, c.service_id, SECRET, c.merchant_trans_id, c.merchant_prepare_id, c.amount, c.action, c.sign_time].join('')).digest('hex');
    await handleComplete(c);
    const row = state.payments['click_' + ct] || {};
    ok(row.status === 'unmatched' && row.raw && row.raw.why === 'phone' && row.raw.via === 'notfound', `P7e complete'dan keyin ham sabab saqlanadi (status=${row.status}, ${via(row)})`); }

  // P9: tarix — import qilingan o'quvchi (doc id fbX9kQ2, kanonik IQ-0042): to'lovda kanonik ID -> o'quvchi topiladi
  state.payments['click_h7'] = { id: 'click_h7', provider: 'click', matched: true, status: 'applied', studentId: 'IQ-0042', payerPhone: '001110019', amount: 100, createdAt: ago(400) };
  r = await prep('Karimov Sardor', '001110019', '');
  ok(r.matched === true && r.studentId === 'IQ-0042' && r.raw.src === 'history', `P9 tarix (400 kun oldin, kanonik ID, doc id boshqa) -> IQ-0042 (${via(r)})`);
  // P9b: yozilgan «sinf» — yil (2025) yoki 11 dan katta raqam — sinf raqami emas, zid deb hisoblanmaydi
  r = await prep('Sinovov Rustam', '001110002', '2025');
  ok(r.matched === true && r.studentId === 'IQ-7102' && r.raw.how === 'overlap', `P9b sinf o'rnida yil «2025» -> zid emas, IQ-7102 (${via(r)})`);
  r = await prep('Sinovov Rustam', '001110002', '12-sinf');
  ok(r.matched === true && r.studentId === 'IQ-7102', `P9c «12-sinf» -> zid emas, IQ-7102 (${via(r)})`);
  // P10: bazani o'qib bo'lmadi: student_private yoki students -> 'error' (noto'g'ri «telefon topilmadi» emas); to'lov tarixi
  //   o'qilmasa — karta telefoni bilan avvalgidek biriktiriladi
  state.__failTables = ['student_private'];
  r = await prep('Sinovov Jasur', '001110002', '');
  ok(unm(r, 'error', 0) && r.raw.via === 'error', `P10 student_private o'qilmadi -> why=error (${via(r)})`);
  state.__failTables = ['students'];
  r = await prep('Sinovov Jasur', '001110002', '');
  ok(r.matched !== true && r.raw && r.raw.via === 'error', `P10b students o'qilmadi -> via=error (${via(r)})`);
  state.__failTables = ['payments'];
  r = await prep('Sinovov Jasur', '001110002', '');
  ok(r.matched === true && r.studentId === 'IQ-7102' && r.raw.src === 'card', `P10c to'lov tarixi o'qilmadi -> karta telefoni bilan IQ-7102 (${via(r)})`);
  r = await prep('Sinovova Malika', '001110004', '');
  ok(unm(r, 'phone', 0), `P10d tarix o'qilmadi, kartada telefon yo'q -> why=phone (${via(r)})`);
  state.__failTables = [];

  // P11: KUCHSIZ moslik — «qizi / o'g'li», izoh so'zi yoki yolg'iz otasining ismi moslik EMAS: boshqa bolaning ismi yozilgan to'lov telefon
  //   egasiga tushmaydi (qo'lda biriktiriladi). Oilaning o'z yozuvlari (familiya, bolaning ismi, otaning to'liq ismi) — avvalgidek.
  addStu('IQ-7130', 'Sinovqulova Lola Jahongir qizi', 5, 'A', '+998001110030');
  addStu('IQ-7131', "Sinovjonov Sardorbek Rustam o'g'li", 6, 'A', '+998001110031');
  addStu('IQ-7132', 'Sinovsalimova Nozima Baxtiyor qizi', 5, 'A');                     // kartasida telefon yo'q
  for (const [t, ph, lbl] of [
    ['Sinovtoshova Aziza Botir qizi', '001110030', 'umumiy so\'z faqat «qizi»'], ['Nozima Baxtiyor qizi', '001110030', 'familiyasiz, egasi boshqa'],
    ['Синовтошова Азиза Ботир қизи', '001110030', 'kiril «қизи»'], ["Sinovhamidov Olim o'g'li", '001110031', '«o\'g\'li»'], ['Tolov Olim ogli uchun', '001110031', '«ogli», izoh so\'zi'],
    ['Rustam', '001110031', 'yolg\'iz otasining ismi'], ['Sinovaliyev Rustam', '001110031', 'otasining ismi, boshqa familiya'],
    ['Sinovtoshov Sardorbek', '001110031', 'adash: ismi bir xil, familiyasi boshqa'], ["Sardorbek Akmal o'g'li", '001110031', 'ismi bir xil, otasi boshqa'],
    ['Sinovqulova Aziza Botir qizi', '001110030', 'familiyasi bir xil, to\'liq ism boshqa'], ['Sinovqulova Aziza Botirovna', '001110030', 'familiyasi bir xil, ruscha otasining ismi']]) {
    r = await prep(t, ph, ''); ok(unm(r, 'name', 1), `P11 «${t}» — ${lbl} -> biriktirilmagan (${via(r)})`); }
  for (const [t, ph, id, lbl] of [
    ['Sinovqulova', '001110030', 'IQ-7130', 'faqat familiya'], ['Lola', '001110030', 'IQ-7130', 'faqat ism'], ['Lola qizim uchun oylik', '001110030', 'IQ-7130', 'ism va izoh'],
    ['Lola Jahongir qizi', '001110030', 'IQ-7130', 'ism va otasining ismi'], ['Sinovqulova qizi', '001110030', 'IQ-7130', 'familiya va «qizi»'],
    ['Sinovqulov Jahongir', '001110030', 'IQ-7130', 'otasining to\'liq ismi (familiya erkakcha)'], ['Синовқулов Жаҳонгир', '001110030', 'IQ-7130', 'otasining ismi, kiril'],
    ['Sinovqulova Dildora', '001110030', 'IQ-7130', 'onasining ismi'], ['Sinovjonov Rustam', '001110031', 'IQ-7131', 'otasining to\'liq ismi']]) {
    r = await prep(t, ph, ''); ok(r.matched === true && r.studentId === id && r.raw.how === 'overlap', `P11b «${t}» — ${lbl} -> ${id} (${via(r)})`); }
  // P11c: kuchsiz moslikda takliflar oynasida (60% dan) ko'rinadigan boshqa o'quvchi telefon egasidan ko'proq mos -> 'other'
  addStu('IQ-7133', 'Sinovjonov Abdulloh', 2, 'A');
  r = await prep('Sinovjonov Abdulla', '001110031', '');
  ok(unm(r, 'other', 1), `P11c ism boshqa o'quvchiga ko'proq o'xshash (60–75%) -> biriktirilmagan (${via(r)})`);
  delete state.students['IQ-7133'];
  // P12: aka-uka — boshqa bolaning to'liq ismi yozilgan, sinfi esa biriniki bilan bir xil -> sinf bo'yicha ham biriktirilmaydi
  addStu('IQ-7134', "Sinovboyev Temur Diyor o'g'li", 4, 'A', '+998001110034'); addStu('IQ-7135', "Sinovboyev Elyor Diyor o'g'li", 7, 'B', '001110034');
  r = await prep("Sinovtoshov Olim Botir o'g'li", '001110034', '4a');
  ok(unm(r, 'siblings', 2), `P12 aka-uka telefoni, boshqa bola, sinf mos -> biriktirilmagan (${via(r)})`);
  r = await prep('oylik uchun', '001110034', '4a');
  ok(r.matched === true && r.studentId === 'IQ-7134' && r.raw.how === 'class', `P12b ism yozilmagan, sinf bittasiga mos -> IQ-7134 (${via(r)})`);
  r = await prep("Elyor Diyor o'g'li", '001110034', '');
  ok(r.matched === true && r.studentId === 'IQ-7135', `P12c aka-uka, ism va otasining ismi -> IQ-7135 (${via(r)})`);
  addStu('IQ-7136', "Sinovtemirov Sanjar Ulug'bek o'g'li", 3, 'A', '+998001110036'); addStu('IQ-7137', "Sinovtemirova Zilola Ulug'bek qizi", 6, 'A', '001110036');
  r = await prep("Sinovtemirov Ulug'bek", '001110036', '');
  ok(unm(r, 'siblings', 2), `P12d otasining ismi — ikkala farzandga mos -> biriktirilmagan (${via(r)})`);

  r = await prep('Sinovqulov', '001110030', '');
  ok(unm(r, 'name', 1), `P12e erkakcha familiyaning o'zi (qiz kartasi), otasining ismi yo'q -> biriktirilmagan (${via(r)})`);
  addStu('IQ-7138', "Sinovsobirov Ibrohim Zokir o'g'li", 3, 'A', '+998001110038'); addStu('IQ-7139', 'Sinovhakimova Feruza Zokir qizi', 6, 'A', '001110038');
  r = await prep('Sinovsobirov Zokir', '001110038', '');
  ok(unm(r, 'siblings', 2), `P12f familiya biriga, otasining ismi ikkalasiga mos -> biriktirilmagan (${via(r)})`);
  addStu('IQ-7140', 'Sinovboyev Abdulloh', 9, 'A');
  r = await prep('Sinovboyev Abdulla', '001110034', '4a');
  ok(unm(r, 'other', 2), `P12g aka-uka, familiya va sinf mos, lekin ism boshqa o'quvchiga yaqinroq (60–75%) -> biriktirilmagan (${via(r)})`);

  // P8: katta maktab (> 1000 o'quvchi): PostgREST max-rows (1000) — oxirgi sahifadagi o'quvchi ham topiladi (sahifalab o'qish)
  for (let i = 0; i < 1200; i++) { const id = 'FX-' + String(i).padStart(4, '0');
    state.students[id] = { id, studentId: id, name: 'Sinovfiller Bola' + i, grade: 1, classLetter: 'A' };
    state.student_private[id] = { id, parentPhone: '02' + String(i).padStart(7, '0'), parentPhone2: '' }; }
  addStu('ZZ-7117', 'Sinovqulova Ozoda', 11, 'A', '+998001110018');
  r = await prep('Sinovqulova Ozoda', '001110018', '');
  ok(r.matched === true && r.studentId === 'ZZ-7117', `P8 1200+ o'quvchi, oxirgi sahifadagi -> ZZ-7117 (${via(r)})`);

  fs.unlinkSync(CFGFILE);
  console.log(fails ? `\n❌ ${fails} FAILED` : '\n✅ ALL PASS — attribution ismni tekshiradi');
  process.exit(fails ? 1 : 0);
})().catch(e => { try { fs.unlinkSync(CFGFILE); } catch (_) {} console.error('ERR', e); process.exit(1); });
