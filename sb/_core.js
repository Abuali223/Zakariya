// =====================================================================
// _core.js — Supabase mijozi (barcha firebase-* shimlar shu bitta mijozdan foydalanadi).
// =====================================================================
// Kutubxona MAHALLIY nusxadan (2026-12-29): avval har safar begona CDN'dan (esm.sh) olinardi — u ishlamasa yoki bloklansa sayt va kassa ham
//   ochilmasdi, buzilsa — begona kod kirgan foydalanuvchi nomidan ishlardi. Versiya aniq; yangilash tartibi va sha256 —
//   vendor/supabase-js/README.md. Service worker keshlaydi (/vendor) — bir marta ochilgan sahifa kutubxonani oflayn ham topadi.
import { createClient } from "../vendor/supabase-js/supabase-js-2.119.2.min.js";

let _sb = null;
export function initSupabase(url, anonKey) { _sb = createClient(url, anonKey); return _sb; }
export function supabase() { return _sb; }
export function _setClient(c) { _sb = c; }   // faqat sinov uchun (soxta mijoz inject)
