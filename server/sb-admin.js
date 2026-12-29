// =====================================================================
// sb-admin.js — Firebase Admin SDK (Firestore) yuzasini Supabase service_role
// ustida taqlid qiladi (SERVER tomoni). service_role RLS'ni chetlab o'tadi —
// Admin SDK kabi. Server xizmatlari (ai-assistant, payments) shu
// orqali Supabase'ga o'tadi: biznes-mantiq o'zgarmaydi, faqat data qatlami.
//
// Qoplaydi (xizmatlar aynan shundan foydalanadi):
//   db.collection(t).doc(id).get()/set(data[,{merge}])/update(data)/delete()
//   db.collection(t).get()
//   db.collection(t).where(field,op,value).get()      (chainable)
//   db.collection(t).where(...).select('a','b').get() (faqat shu ustunlar + id — Firestore Query.select)
//   snapshot.docs[i].{id, exists, ref, data()}         (exists = PROPERTY, admin uslubi)
//   FieldValue.serverTimestamp()
//   verifyToken(db, jwt) -> uid | null
//
// Ustun nomlari Firestore maydonlari bilan bir xil -> qator ≈ hujjat.
// =====================================================================
const SERVER_TS = Symbol('serverTimestamp');
const FieldValue = { serverTimestamp: () => SERVER_TS, delete: () => null };

// Node < 22 uchun: @supabase/supabase-js realtime moduli global WebSocket talab
// qiladi. Biz realtime ishlatmaymiz, lekin createClient uni tekshiradi — shu sabab
// `ws` paketini global qilib beramiz (Node 22+ da WebSocket allaqachon global).
try { if (typeof globalThis.WebSocket === 'undefined') globalThis.WebSocket = require('ws'); } catch (_) {}

function prep(data) {
  const o = {};
  for (const k in data) { const v = data[k]; o[k] = (v === SERVER_TS) ? new Date().toISOString() : v; }
  return o;
}
const OPS = { '==': 'eq', '!=': 'neq', '>': 'gt', '>=': 'gte', '<': 'lt', '<=': 'lte' };
function applyCons(q, cons) {
  for (const c of cons) {
    if (c.op === 'in') q = q.in(c.field, c.value);
    else if (c.op === 'array-contains') q = q.contains(c.field, JSON.stringify([c.value]));
    else q = q[OPS[c.op] || 'eq'](c.field, c.value);
  }
  return q;
}

// Kalit ustuni «id» BO'LMAGAN jadvallar (hujjat id'si — shu ustun). Bunday jadvalda «id» bo'yicha tartiblash / filtr bazada xato beradi
//   (42703) — so'rov butunlay bajarilmaydi. Yangi shunday jadval o'qilsa — shu ro'yxatga qo'shiladi (sinov: payments/_fake-sb.cjs yo'q
//   ustunni haqiqiy baza kabi rad etadi).
const KEY_COL = { student_code_prev: 'code' };
const keyCol = table => KEY_COL[table] || 'id';

function makeDocRef(sb, table, id) {
  const key = keyCol(table);
  const ref = {
    id,
    async get() {
      const { data, error } = await sb.from(table).select('*').eq(key, id).maybeSingle();
      if (error && error.code !== 'PGRST116') throw error;
      return { id, exists: !!data, ref, data: () => (data || undefined) };
    },
    async set(data, _opts) {   // set va set+merge — ikkalasi ham upsert (id konflikti)
      const { error } = await sb.from(table).upsert({ [key]: id, ...prep(data) }, { onConflict: key });
      if (error) throw error;
    },
    async create(data) {   // ATOMIK insert — id allaqachon bo'lsa XATO beradi (idempotentlik guard uchun)
      const { error } = await sb.from(table).insert({ [key]: id, ...prep(data) });
      if (error) throw error;
    },
    async update(data) {
      const { error } = await sb.from(table).update(prep(data)).eq(key, id);
      if (error) throw error;
    },
    async delete() {
      const { error } = await sb.from(table).delete().eq(key, id);
      if (error) throw error;
    },
  };
  return ref;
}

// PostgREST max-rows (Supabase standarti — 1000): undan katta jadval bitta so'rovda JIM kesiladi (masalan to'lov serveri
//   student_private / students ning hammasini o'qib telefon bo'yicha o'quvchi qidiradi — 1000 dan keyingilari topilmay qolardi).
//   Shu sabab get() kalit (keyCol — odatda id) bo'yicha barqaror tartib bilan sahifalab o'qiydi (sahifa < PAGE — oxirgisi; brauzerdagi sb/ shim bilan bir xil).
const PAGE = 1000;
function makeQuery(sb, table, cons, fields) {
  return {
    where(field, op, value) { return makeQuery(sb, table, cons.concat([{ field, op, value }]), fields); },
    select(...fs) { return makeQuery(sb, table, cons, fs.flat().filter(Boolean).map(String)); },
    async get() {
      const key = keyCol(table);
      const cols = (fields && fields.length) ? [key, ...fields.filter(f => f !== key)].join(',') : '*';
      let rows = [];
      for (let from = 0; ; from += PAGE) {
        let q = sb.from(table).select(cols);
        q = applyCons(q, cons);
        q = q.order(key, { ascending: true }).range(from, from + PAGE - 1);
        const { data, error } = await q;
        if (error) throw error;
        const page = data || [];
        rows = rows.concat(page);
        if (page.length < PAGE) break;
      }
      const docs = rows.map(r => ({ id: r[key], exists: true, ref: makeDocRef(sb, table, r[key]), data: () => r }));
      return { docs, size: docs.length, empty: docs.length === 0, forEach: fn => docs.forEach(fn) };
    },
  };
}

function makeDb(cfg) {
  cfg = cfg || {};
  let sb = cfg.client;                       // sinov uchun tayyor mijoz inject qilish mumkin
  if (!sb) {
    const { createClient } = require('@supabase/supabase-js');   // kech-require (VPS'da o'rnatiladi)
    const url = cfg.supabaseUrl || process.env.SUPABASE_URL;
    const key = cfg.serviceRoleKey || process.env.SERVICE_ROLE_KEY;
    sb = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  }
  return {
    _sb: sb,
    // Postgres funksiyasini chaqirish (apply_payment / apply_to_invoice — atomik to'lov).
    async rpc(fn, params) { const { data, error } = await sb.rpc(fn, params || {}); if (error) throw error; return data; },
    collection(name) {
      const q = makeQuery(sb, name, []);
      return {
        doc: (id) => makeDocRef(sb, name, String(id)),
        where: (f, op, v) => q.where(f, op, v),
        get: () => q.get(),
      };
    },
  };
}

// Firebase getAuth().verifyIdToken(token).uid ekvivalenti (Supabase JWT).
async function verifyToken(db, jwt) {
  try {
    const { data, error } = await db._sb.auth.getUser(String(jwt || ''));
    if (error || !data || !data.user) return null;
    return data.user.id;
  } catch (_) { return null; }
}

module.exports = { makeDb, FieldValue, verifyToken };
