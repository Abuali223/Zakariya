// =====================================================================
// server/secret-check.cjs — config.json'dagi maxfiy kalit «haqiqiy»mi yoki namunadan qolgan matnmi (xavfsizlik tekshiruvi
//   2026-12-22, S1). config.example.json'dagi «UZUN_TASODIFIY_SATR — …», «CLICK_SECRET_KEY», «PASTE_…» kabi matnlar
//   nusxalanib qolsa, kalit hammaga ma'lum bo'ladi: OTP/ticket imzosini soxtalashtirib istalgan hisobni egallash yoki Click
//   imzosini yasab hisob-fakturani «to'landi» qilish mumkin (lokal nusxada isbotlangan). Shu sabab bunday qiymat bo'sh deb
//   hisoblanadi (fail-closed). Qiymat hech qachon jurnalga yozilmaydi.
// =====================================================================
'use strict';

// Namuna (placeholder) belgilari: config.example.json uslubi — bo'shliq/qavs/izoh, faqat KATTA_HARF_VA_PASTKI_CHIZIQ, PASTE_/CHANGE_ME.
function looksLikePlaceholder(v) {
  const s = String(v == null ? '' : v).trim();
  if (!s) return true;
  if (/\s|[()—«»]/.test(s)) return true;                                  // «UZUN_TASODIFIY_SATR — OTP hash …», «CLICK_SECRET_KEY (…)»
  if (/^[A-Z0-9]*[A-Z]_[A-Z0-9_]*$/.test(s) && !/\d/.test(s)) return true;   // CLICK_SECRET_KEY, HIK_SECRET, UZUM_PASSWORD
  if (/(^|_)(PASTE|CHANGE_?ME|EXAMPLE|PLACEHOLDER|YOUR_|TODO)/i.test(s)) return true;
  if (/^(.)\1+$/.test(s)) return true;                                    // «xxxxxxxx», «00000000»
  return false;
}

// Kalit kuchsizmi: namuna matni yoki minLen'dan qisqa.
function isWeakSecret(v, minLen) {
  const s = String(v == null ? '' : v).trim();
  return looksLikePlaceholder(s) || s.length < Number(minLen || 1);
}

module.exports = { looksLikePlaceholder, isWeakSecret };
