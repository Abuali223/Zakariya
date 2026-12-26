/**
 * qoriqchi.gs — TASHQI NUSXA QO'RIQCHISI (Google Apps Script). Maktab egasining Google hisobida ishlaydi, serverda EMAS.
 *   Nega kerak: server o'zi yuborgan faylni o'chira oladi. Bu skript har soatda yangi to'plamni server KO'RMAYDIGAN papkaga ko'chiradi:
 *   serverdagi kirish huquqi (rclone, «drive.file») faqat o'zi yaratgan fayllarni ko'radi, bu skript yaratgan nusxalarni — yo'q.
 *   Yana: nusxa kelmay qolsa, keskin kichraysa yoki server yuborganini kimdir o'chirsa — sizga EMAIL yuboradi (server o'chib qolganda ham).
 *
 *   O'rnatish (bir marta, 5 daqiqa): script.google.com → «New project» → shu matnni qo'ying → tepada «ornatish» funksiyasini tanlab «Run»
 *   → o'z hisobingizga ruxsat bering. Sinov emaili keladi. Sozlamalar — pastdagi C.
 *   Fayllar shifrlangan: skript ularni ocholmaydi, faqat ko'chiradi. Bu yerda hech qanday kalit yoki parol yo'q.
 */
var C = {
  KIRISH: 'iqror-tashqi',                 // server yuboradigan papka (rclone o'zi yaratadi)
  HIMOYA: 'iqror-himoyalangan-nusxalar',  // qo'riqchi papkasi (skript o'zi yaratadi)
  KECHIKISH_SOAT: 26,                     // shuncha soat yangi nusxa kelmasa — email
  HAMMASI_KUN: 14,                        // shuncha kun ichidagi har bir nusxa saqlanadi
  KUNLIK_KUN: 90,                         // undan keyin — har kunning oxirgisi
  OYLIK_OY: 12,                           // undan keyin — har oyning birinchisi, shuncha oy
  KIRISH_KUN: 14                          // server papkasidagi eski fayllar shuncha kundan keyin savatga
};
var RX = /^iqror-(set|files)_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})\.tar\.age$/;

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
function xabar_(mavzu, matn) { MailApp.sendEmail(Session.getEffectiveUser().getEmail(), '[Iqro zaxira] ' + mavzu, matn); }
// Bir muammo haqida kuniga bitta email
function ogohlantir_(kalit, mavzu, matn) {
  var P = PropertiesService.getScriptProperties(), kun = new Date().toISOString().slice(0, 10);
  if (P.getProperty('xabar_' + kalit) === kun) return;
  P.setProperty('xabar_' + kalit, kun); xabar_(mavzu, matn);
}
function vaqt_(nom) { var m = RX.exec(nom); return m ? { tur: m[1], ms: Date.UTC(+m[2], m[3] - 1, +m[4], +m[5], +m[6], +m[7]), kun: m[2] + m[3] + m[4], oy: m[2] + m[3] } : null; }
function royxat_(papka) {
  var it = papka.getFiles(), out = [];
  while (it.hasNext()) { var f = it.next(), v = vaqt_(f.getName()); if (v) out.push({ f: f, nom: f.getName(), v: v, hajm: f.getSize() }); }
  return out.sort(function (a, b) { return a.v.ms - b.v.ms; });
}
// Qaysi nusxalar qoladi (toza hisob — sinovda alohida tekshiriladi). sets, files — {nom, v}, vaqt bo'yicha. -> { nom: true }
function qoladi_(sets, files, hozir) {
  var K = {}, kunlar = {}, oylar = {}, KUN = 864e5;
  sets.forEach(function (s) { kunlar[s.v.kun] = s.nom; if (!oylar[s.v.oy]) oylar[s.v.oy] = s.nom; });
  sets.forEach(function (s, i) {
    var yosh = hozir - s.v.ms;
    if (yosh <= C.HAMMASI_KUN * KUN || i >= sets.length - 5 || (yosh <= C.KUNLIK_KUN * KUN && kunlar[s.v.kun] === s.nom) ||
        (yosh <= C.OYLIK_OY * 31 * KUN && oylar[s.v.oy] === s.nom)) K[s.nom] = true;
  });
  // Katta fayllar to'plami — unga tayanadigan birorta nusxa qolgan bo'lsa
  files.forEach(function (x, i) {
    var keyingi = files[i + 1] ? files[i + 1].v.ms : Infinity;
    if (!files[i + 1] || sets.some(function (s) { return K[s.nom] && s.v.ms >= x.v.ms && s.v.ms < keyingi; })) K[x.nom] = true;
  });
  return K;
}
function tekshir() {
  var L = LockService.getScriptLock(); if (!L.tryLock(1000)) return;
  try {
    var hozir = Date.now(), him = himoyaPapka_(), bor = {}, him0 = royxat_(him), KUN = 864e5;
    him0.forEach(function (x) { bor[x.nom] = x; });
    // Server papkalari (nom takrorlansa — hammasi)
    var kir = [], it = DriveApp.getFoldersByName(C.KIRISH);
    while (it.hasNext()) kir = kir.concat(royxat_(it.next()));
    var kirNom = {};
    kir.forEach(function (x) {
      kirNom[x.nom] = true;
      if (!bor[x.nom]) {
        if (x.v.ms > hozir + KUN) { ogohlantir_('kelajak', 'Shubhali fayl', 'Sanasi kelajakdagi fayl ko‘chirilmadi: ' + x.nom); return; }
        var oldingi = royxat_(him).filter(function (y) { return y.v.tur === x.v.tur; }).pop();
        // Nusxalar faqat ketma-ket keladi. Orqa sanali yangi fayl — yaxshi nusxaning o'rnini egallashga urinish bo'lishi mumkin
        if (oldingi && x.v.ms < oldingi.v.ms) { ogohlantir_('orqa', 'Shubhali fayl', 'Orqa sana bilan qo‘yilgan fayl ko‘chirilmadi: ' + x.nom + '. Serverga begona kirganini tekshiring.'); return; }
        bor[x.nom] = { f: x.f.makeCopy(x.nom, him), nom: x.nom, v: x.v, hajm: x.hajm };
        if (oldingi && x.hajm < oldingi.hajm / 2) ogohlantir_('kichik', 'Nusxa keskin kichraydi', 'Oldingisi ' + oldingi.hajm + ' bayt, yangisi ' + x.hajm + ' bayt (' + x.nom + '). Ma’lumot o‘chirilgan bo‘lishi mumkin — admin panelni tekshiring. Eski nusxalar joyida.');
      } else if (bor[x.nom].hajm !== x.hajm) ogohlantir_('ozgardi', 'Yuborilgan nusxa keyin o‘zgartirilgan', x.nom + ' server papkasida boshqa fayl bilan almashtirilgan. Himoyalangan nusxa o‘zgarmagan. Serverga begona kirganini tekshiring.');
    });
    // Server yuborganini kimdir o'chirganmi (skriptning o'zi faqat KIRISH_KUN dan eskisini savatga tashlaydi)
    var yoq = him0.filter(function (x) { return hozir - x.v.ms < (C.KIRISH_KUN - 1) * KUN && !kirNom[x.nom]; });
    if (yoq.length) ogohlantir_('ochgan', 'Yuborilgan nusxalar o‘chirilgan', yoq.length + ' ta fayl «' + C.KIRISH + '» papkasidan yo‘qolgan. Himoyalangan nusxalar joyida. Buni o‘zingiz qilmagan bo‘lsangiz — serverga begona kirgan bo‘lishi mumkin: tiklash rejasidagi «Hujum» bo‘limini oching.');
    var sets = royxat_(him).filter(function (x) { return x.v.tur === 'set'; }), files = royxat_(him).filter(function (x) { return x.v.tur === 'files'; });
    var oxir = sets.length ? sets[sets.length - 1].v.ms : Number(PropertiesService.getScriptProperties().getProperty('boshlandi') || 0);
    var kech = (hozir - oxir) / 36e5;
    if (kech > C.KECHIKISH_SOAT) ogohlantir_('kech', 'Yangi nusxa kelmayapti', 'Oxirgi nusxa ' + Math.floor(kech) + ' soat oldingi. Server o‘chgan, internet uzilgan yoki kirish huquqi bekor bo‘lgan bo‘lishi mumkin.');
    // Eskilarini tozalash — faqat yangi nusxalar kelib turgan bo'lsa
    if (sets.length && kech <= C.KECHIKISH_SOAT) {
      var K = qoladi_(sets, files, hozir);
      sets.concat(files).forEach(function (x) { if (!K[x.nom]) x.f.setTrashed(true); });
      kir.forEach(function (x) { if (hozir - x.v.ms > C.KIRISH_KUN * KUN) x.f.setTrashed(true); });
    }
  } finally { L.releaseLock(); }
}
