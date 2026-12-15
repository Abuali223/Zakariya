// =====================================================================
// _core.js — Supabase mijozi (barcha firebase-* shimlar shu bitta mijozdan foydalanadi).
// =====================================================================
// ANIQ versiya (audit 2026-12-15, A10-F6): «@2» har yangi 2.x chiqishi bilan brauzerga tekshirilmagan kodni yuklardi. Yangilash —
//   ataylab: shu qator + deploy.sh (npm install) + migration/shim-selftest.html (import map) birga, sinovdan keyin.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.119.2";

let _sb = null;
export function initSupabase(url, anonKey) { _sb = createClient(url, anonKey); return _sb; }
export function supabase() { return _sb; }
export function _setClient(c) { _sb = c; }   // faqat sinov uchun (soxta mijoz inject)
