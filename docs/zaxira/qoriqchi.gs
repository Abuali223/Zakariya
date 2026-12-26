/**
 * qoriqchi.gs — TASHQI NUSXA QO'RIQCHISI (Google Apps Script). Maktab egasining Google hisobida ishlaydi, serverda EMAS.
 *   Nega kerak: server o'zi yuborgan faylni o'chira oladi. Bu skript har soatda yangi to'plamni server KO'RMAYDIGAN papkaga ko'chiradi:
 *   serverdagi kirish huquqi (rclone, «drive.file») faqat o'zi yaratgan fayllarni ko'radi, bu skript yaratgan nusxalarni — yo'q.
 *   Ko'chirib, hajmini tekshirgach, server papkasidagi faylning nomiga «.saqlandi» qo'shadi — server shunga qarab o'z nusxasini o'chiradi
 *   (joy ikki marta ketmasin). Himoyalangan nusxaga server tega olmaydi.
 *   Yana: nusxa kelmay qolsa, keskin kichraysa yoki Google'da joy kamaysa — sizga EMAIL yuboradi (server o'chib qolganda ham).
 *
 *   O'rnatish (bir marta, 5 daqiqa): script.google.com → «New project» → shu matnni qo'ying → chapda «Services» yonidagi «+» → «Drive API» →
 *   «Add» (bo'sh joyni pochta va rasmlar bilan birga aniq bilish uchun) → tepada «ornatish» funksiyasini tanlab «Run» → o'z hisobingizga
 *   ruxsat bering. Sinov emaili keladi. Sozlamalar — pastdagi C: avval XABAR ga o'zingiz o'qiydigan pochtani yozing
 *   (faqat shu yerda, Google'dagi nusxada; ochiq koddagi faylga yozmang).
 *   Fayllar shifrlangan: skript ularni ocholmaydi, faqat ko'chiradi. Bu yerda hech qanday kalit yoki parol yo'q.
 */
var C = {
  XABAR: '',                              // ogohlantirish shu pochtaga HAM keladi — har kuni o'qiydigan manzilingiz (nusxalar alohida hisobda bo'lsa — shart)
  KIRISH: 'iqror-tashqi',                 // server yuboradigan papka (rclone o'zi yaratadi)
  HIMOYA: 'iqror-himoyalangan-nusxalar',  // qo'riqchi papkasi (skript o'zi yaratadi)
  KECHIKISH_SOAT: 26,                     // shuncha soat yangi nusxa kelmasa — email
  HAMMASI_KUN: 14,                        // shuncha kun ichidagi har bir nusxa saqlanadi
  KUNLIK_KUN: 90,                         // undan keyin — har kunning oxirgisi
  OYLIK_OY: 12,                           // undan keyin — har oyning birinchisi, shuncha oy
  ESKI_AVLOD_KUN: 60,                     // rasm va fayllarning eski avlodi — yangisi kelgach shuncha kun
  KOD_SONI: 10,                           // sayt kodining oxirgi nechta nusxasi
  KAM_JOY_MB: 1536                        // Google hisobida shundan kam joy qolsa — email
};
var BELGI = '.saqlandi';
// set — baza; fayl_<avlod>_<vaqt>_<NN> — yangi rasm va fayllar; kod — sayt kodi
var RX = /^iqror-(set|kod|fayl_(\d{8}_\d{6}))_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})(?:_\d{2,3})?\.tar\.age$/;

function ornatish() {
  himoyaPapka_();
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'tekshir') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('tekshir').timeBased().everyHours(1).create();
  PropertiesService.getScriptProperties().setProperty('boshlandi', String(Date.now()));
  xabar_('Zaxira qo‘riqchisi ishga tushdi', 'Har soatda tekshiraman. Bu sinov xabari: demak ogohlantirishlar sizga yetib keladi.');
  tekshir();
}
function himoyaPapka_() {
  var P = PropertiesService.getScriptProperties(), id = P.getProperty('himoya');
  if (id) return DriveApp.getFolderById(id);
  var f = DriveApp.createFolder(C.HIMOYA); P.setProperty('himoya', f.getId()); return f;
}
function manzil_() { var a = Session.getEffectiveUser().getEmail(), b = String(C.XABAR || '').trim(); return b && b.toLowerCase() !== a.toLowerCase() ? a + ',' + b : a; }
function xabar_(mavzu, matn) { MailApp.sendEmail(manzil_(), '[Iqro zaxira] ' + mavzu, matn); }
// Bir muammo haqida kuniga bitta email
function ogohlantir_(kalit, mavzu, matn) {
  var P = PropertiesService.getScriptProperties(), kun = new Date().toISOString().slice(0, 10);
  if (P.getProperty('xabar_' + kalit) === kun) return;
  P.setProperty('xabar_' + kalit, kun); xabar_(mavzu, matn);
}
function vaqt_(nom) { var m = RX.exec(nom); return m ? { tur: m[2] ? 'fayl' : m[1], avlod: m[2] || '', ms: Date.UTC(+m[3], m[4] - 1, +m[5], +m[6], +m[7], +m[8]), kun: m[3] + m[4] + m[5], oy: m[3] + m[4] } : null; }
function royxat_(papka) {   // «.saqlandi» belgilanganlar RX ga tushmaydi — ko'rilgan
  var it = papka.getFiles(), out = [];
  while (it.hasNext()) { var f = it.next(), v = vaqt_(f.getName()); if (v) out.push({ f: f, nom: f.getName(), v: v, hajm: f.getSize() }); }
  return out.sort(function (a, b) { return a.v.ms - b.v.ms || (a.nom < b.nom ? -1 : 1); });
}
// Qaysi nusxalar qoladi (toza hisob — sinovda alohida tekshiriladi). x — {nom, v}, vaqt bo'yicha. -> { nom: true }
function qoladi_(hammasi, hozir) {
  var K = {}, kunlar = {}, oylar = {}, KUN = 864e5, tur = function (t) { return hammasi.filter(function (x) { return x.v.tur === t; }); };
  var sets = tur('set'), fayl = tur('fayl'), kod = tur('kod');
  sets.forEach(function (s) { kunlar[s.v.kun] = s.nom; if (!oylar[s.v.oy]) oylar[s.v.oy] = s.nom; });
  sets.forEach(function (s, i) {
    var yosh = hozir - s.v.ms;
    if (yosh <= C.HAMMASI_KUN * KUN || i >= sets.length - 5 || (yosh <= C.KUNLIK_KUN * KUN && kunlar[s.v.kun] === s.nom) ||
        (yosh <= C.OYLIK_OY * 31 * KUN && oylar[s.v.oy] === s.nom)) K[s.nom] = true;
  });
  // Rasm va fayllar: oxirgi avlod TO'LIQ qoladi (baza nusxalari unga tayanadi); eskisi — yangisi boshlanganidan keyin ESKI_AVLOD_KUN kun
  var boshi = {}, oxirgi = fayl.length ? fayl[fayl.length - 1].v.avlod : '';
  fayl.forEach(function (x) { if (!(x.v.avlod in boshi)) boshi[x.v.avlod] = x.v.ms; });
  fayl.forEach(function (x) { if (x.v.avlod === oxirgi || hozir - boshi[oxirgi] <= C.ESKI_AVLOD_KUN * KUN) K[x.nom] = true; });
  kod.slice(-C.KOD_SONI).forEach(function (x) { K[x.nom] = true; });
  return K;
}
// Google hisobidagi bo'sh joy, MB. «Drive API» qo'shilgan bo'lsa — pochta va rasmlar bilan birga (aniq); bo'lmasa — faqat Drive hisobi (taxminiy)
function boshJoy_() {
  try { var q = Drive.About.get({ fields: 'storageQuota' }).storageQuota; if (!q.limit) return null; return { mb: Math.floor((q.limit - q.usage) / 1048576), aniq: true }; } catch (e) { /* xizmat qo'shilmagan */ }
  try { return { mb: Math.floor((DriveApp.getStorageLimit() - DriveApp.getStorageUsed()) / 1048576), aniq: false }; } catch (e) { return null; }
}
function tekshir() {
  var L = LockService.getScriptLock(); if (!L.tryLock(1000)) return;
  try {
    var hozir = Date.now(), him = himoyaPapka_(), KUN = 864e5, bor = {}, oxir = {};
    var eslab = function (x) { bor[x.nom] = x; if (!oxir[x.v.tur] || x.v.ms >= oxir[x.v.tur].v.ms) oxir[x.v.tur] = x; };
    royxat_(him).forEach(eslab);
    // Server papkasidagi yangi fayllar (nom takrorlansa — hamma papkalar)
    var kir = [], it = DriveApp.getFoldersByName(C.KIRISH);
    while (it.hasNext()) kir = kir.concat(royxat_(it.next()));
    kir.forEach(function (x) {
      var eski = bor[x.nom], old = oxir[x.v.tur];
      if (eski && eski.hajm !== x.hajm) { ogohlantir_('ozgardi', 'Yuborilgan nusxa keyin o‘zgartirilgan', x.nom + ' server papkasida boshqa fayl bilan almashtirilgan. Himoyalangan nusxa o‘zgarmagan. Serverga begona kirganini tekshiring.'); return; }
      if (!eski) {
        if (x.v.ms > hozir + KUN) { ogohlantir_('kelajak', 'Shubhali fayl', 'Sanasi kelajakdagi fayl ko‘chirilmadi: ' + x.nom); return; }
        // Nusxalar faqat ketma-ket keladi. Orqa sanali yangi fayl — yaxshi nusxaning o'rnini egallashga urinish bo'lishi mumkin
        if (old && x.v.ms < old.v.ms) { ogohlantir_('orqa', 'Shubhali fayl', 'Orqa sana bilan qo‘yilgan fayl ko‘chirilmadi: ' + x.nom + '. Serverga begona kirganini tekshiring.'); return; }
        var yangi;
        try { yangi = x.f.makeCopy(x.nom, him); } catch (e) { ogohlantir_('kochmadi', 'Nusxa himoyalangan papkaga ko‘chmadi', x.nom + ': ' + String(e && e.message || e).slice(0, 200) + '\nKo‘pincha sababi — Google hisobida joy tugagan.'); return; }
        if (yangi.getSize() !== x.hajm) { yangi.setTrashed(true); ogohlantir_('kochmadi', 'Nusxa himoyalangan papkaga ko‘chmadi', x.nom + ': hajmi mos kelmadi, keyingi soatda qayta urinaman.'); return; }
        eslab({ f: yangi, nom: x.nom, v: x.v, hajm: x.hajm });
        if (old && x.v.tur === 'set' && x.hajm < old.hajm / 2) ogohlantir_('kichik', 'Nusxa keskin kichraydi', 'Oldingisi ' + old.hajm + ' bayt, yangisi ' + x.hajm + ' bayt (' + x.nom + '). Ma’lumot o‘chirilgan bo‘lishi mumkin — admin panelni tekshiring. Eski nusxalar joyida.');
      }
      x.f.setName(x.nom + BELGI);   // himoyalangan papkada bor — server o'zinikini o'chirishi mumkin
    });
    var oxirgi = oxir.set ? oxir.set.v.ms : Number(PropertiesService.getScriptProperties().getProperty('boshlandi') || 0), kech = (hozir - oxirgi) / 36e5;
    if (kech > C.KECHIKISH_SOAT) ogohlantir_('kech', 'Yangi nusxa kelmayapti', 'Oxirgi nusxa ' + Math.floor(kech) + ' soat oldingi. Server o‘chgan, internet uzilgan, joy tugagan yoki kirish huquqi bekor bo‘lgan bo‘lishi mumkin.');
    else if (oxir.set) {   // eskilarini tozalash — faqat yangi nusxalar kelib turgan bo'lsa (savatda yana 30 kun turadi)
      var h = Object.keys(bor).map(function (k) { return bor[k]; }).sort(function (a, b) { return a.v.ms - b.v.ms || (a.nom < b.nom ? -1 : 1); }), K = qoladi_(h, hozir);
      h.forEach(function (x) { if (!K[x.nom]) x.f.setTrashed(true); });
    }
    var j = boshJoy_();
    if (j && j.mb < C.KAM_JOY_MB) ogohlantir_('joy', 'Google hisobida kam joy qoldi: ' + j.mb + ' MB', 'To‘lsa, yangi nusxa ham, sizga keladigan xatlar ham to‘xtaydi. Google Photos yoki Drive’dan keraksizini o‘chirib, savatni bo‘shating yoki joy sotib oling.' + (j.aniq ? '' : ' (Taxminiy hisob: pochta va rasmlar kirmagan bo‘lishi mumkin.)'));
  } finally { L.releaseLock(); }
}
