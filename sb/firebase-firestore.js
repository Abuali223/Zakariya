// =====================================================================
// firebase-firestore.js (SHIM) — Firestore (modular) API'sini Supabase ustida taqlid.
// ⚠️ Bu Firebase EMAS — Supabase adapteri. Nomi shu (firebase-firestore.js) chunki
// frontend importlari ${V}/firebase-firestore.js ni chaqiradi; V -> /sb bo'lganda
// shu fayl yuklanadi. Ustun nomlari Firestore maydonlari bilan bir xil bo'lgani
// uchun qaytgan qator ≈ Firestore hujjati.
//
// Qoplaydi: getFirestore, initializeFirestore, persistentLocalCache,
// persistentMultipleTabManager, collection, doc, query, where, orderBy, limit,
// getDoc, getDocs, setDoc, addDoc, createDoc, updateDoc, deleteDoc, deleteField,
// serverTimestamp, writeBatch, onSnapshot, getCountFromServer; qo'shimcha: createDoc, rpc, onTableChange.
// =====================================================================
import { supabase } from "./_core.js";

// db handle (Firestore init funksiyalarini bekorga chiqaramiz)
export function getFirestore() { return { __sb: true }; }
export function initializeFirestore() { return { __sb: true }; }
export function persistentLocalCache() { return {}; }
export function persistentMultipleTabManager() { return {}; }

// ---- sentinels ----
const SERVER_TS = Symbol("serverTimestamp");
const DELETE_FIELD = Symbol("deleteField");
export function serverTimestamp() { return SERVER_TS; }
export function deleteField() { return DELETE_FIELD; }

// ---- timestamptz (ISO satr) -> .toDate() bo'ladigan obyekt ----
function wrapVal(v) {
  if (typeof v === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:/.test(v)) {
    const d = new Date(v);
    return { toDate: () => d, seconds: Math.floor(d.getTime() / 1000), toString: () => v, valueOf: () => v };
  }
  return v;
}
function wrapRow(row) { if (!row) return row; const o = {}; for (const k of Object.keys(row)) o[k] = wrapVal(row[k]); return o; }
// Faqat obyektning O'Z maydonlari (Object.keys): begona kutubxona hamma obyektlarga maydon qo'shib yuborsa ham (masalan, buzuq Excel faylini
//   o'qiganda) u bazaga ketadigan qatorga aralashmaydi — aks holda har saqlash «bunday ustun yo'q» xatosini berardi.
function prep(data) {
  const o = {};
  for (const k of Object.keys(data || {})) {
    const v = data[k];
    if (v === SERVER_TS) o[k] = new Date().toISOString();
    else if (v === DELETE_FIELD) o[k] = null;
    // wrapVal o'ragan timestamp (o'qilgan timestamptz) QAYTA yozilganda {seconds:...} obyekti
    // bo'lib ketardi -> PostgREST timestamptz uchun 22007 (invalid datetime). ISO satrga qaytaramiz.
    else if (v && typeof v === "object" && typeof v.toDate === "function" && typeof v.toString === "function") o[k] = v.toString();
    else o[k] = v;
  }
  return o;
}

// Bo'sh/aniqlanmagan qator kaliti bilan yozish — XATO (jim emas): staff.id DEFAULT gen_random_uuid() tufayli
//   setDoc(doc(db,'staff',undefined), ...) JSON'da id'siz ketib, YANGI (takroriy) xodim yaratardi; updateDoc esa
//   ?id=eq.undefined bilan jim 0 qator yangilardi.
//   Satr ko'rinishidagi «undefined» / «null» va faqat bo'shliq ham (String(x._id) — x._id yo'q bo'lsa) — kalit EMAS.
function badId(id) {
  if (id === undefined || id === null) return true;
  const s = String(id);
  return s.trim() === "" || s === "undefined" || s === "null";
}
function needId(ref) {
  const id = ref ? ref._id : undefined;
  if (badId(id)) {
    const e = new Error("Yozuv kaliti (id) bo'sh — " + ((ref && ref._t) || "?") + " ga yozilmadi");
    e.code = "invalid-argument";
    throw e;
  }
}

// ---- refs ----
export function collection(_db, name) { return { _kind: "coll", _t: name }; }
export function doc(a, b, c) {
  if (a && a._kind === "coll") return { _kind: "doc", _t: a._t, _id: b };  // doc(collRef, id)
  return { _kind: "doc", _t: b, _id: c };                                   // doc(db, name, id)
}
export function query(collRef, ...cons) { return { _kind: "query", _t: collRef._t, _cons: cons }; }
export function where(field, op, value) { return { _c: "where", field, op, value }; }
export function orderBy(field, dir) { return { _c: "order", field, dir: dir || "asc" }; }
export function limit(n) { return { _c: "limit", n }; }

// «ilike» — Firestore'da yo'q, faqat shu shim uchun: katta-kichik harfsiz qidiruv («*» — istalgan matn), masalan bir xil ism.
//   «is» — ham shim uchun: bo'sh (null) qiymatni topish — where(ustun, 'is', null); «==» null bilan hech narsa topmaydi (SQL qoidasi).
const OPS = { "==": "eq", "!=": "neq", ">": "gt", ">=": "gte", "<": "lt", "<=": "lte", "ilike": "ilike", "is": "is" };
function applyCons(q, cons) {
  for (const c of cons || []) {
    if (c._c === "where") {
      if (c.op === "in") q = q.in(c.field, c.value);
      else if (c.op === "array-contains") q = q.contains(c.field, JSON.stringify([c.value]));
      else q = q[OPS[c.op] || "eq"](c.field, c.value);
    } else if (c._c === "order") q = q.order(c.field, { ascending: c.dir !== "desc" });
    else if (c._c === "limit") q = q.limit(c.n);
  }
  return q;
}

// ---- reads ----
export async function getDoc(ref) {
  // Yaroqsiz kalit — so'rov yuborilmaydi (?id=eq.undefined «arvoh» qatorni topib, «bor» deb qaytarardi).
  if (!ref || badId(ref._id)) return { id: ref ? ref._id : undefined, exists: () => false, data: () => undefined };
  const { data, error } = await supabase().from(ref._t).select("*").eq("id", ref._id).maybeSingle();
  if (error && error.code !== "PGRST116") throw error;
  return { id: ref._id, exists: () => !!data, data: () => wrapRow(data) };
}
export async function getDocs(refOrQuery) {
  const all0 = refOrQuery._kind === "query" ? (refOrQuery._cons || []) : [];
  const lim = all0.filter(c => c._c === "limit").reduce((m, c) => Math.min(m, Number(c.n) || 0), Infinity);
  const cons = all0.filter(c => c._c !== "limit"), ordered = cons.some(c => c._c === "order");
  const PAGE = 1000;   // PostgREST bitta javobda ko'pi bilan shuncha qator beradi (max-rows)
  const all = [], seen = new Set(), base = () => applyCons(supabase().from(refOrQuery._t).select("*"), cons);
  if (lim <= PAGE) {   // aniq limit(n), bitta javobga sig'adi
    const { data, error } = await base().limit(lim);
    if (error) throw error;
    all.push(...(data || []));
  } else for (let from = 0; ; from += PAGE) {
    // Hamma qator (yoki limit(n), n > 1000 — avval bitta javobdagi 1000 tasi kelib, qolgani JIM tushib qolardi) sahifalab olinadi.
    //   Tartib so'ralmagan bo'lsa — KALIT bo'yicha davom etiladi (id > oxirgisi): sahifalar orasida boshqa odam qator qo'shsa yoki o'chirsa
    //   ham takror ham, tushib qolgan qator ham bo'lmaydi. Tartib so'ralgan bo'lsa — OFFSET (id oxirgi kalit), takrori olib tashlanadi.
    const n = Math.min(PAGE, lim - from);
    let q = base().order("id", { ascending: true });
    q = ordered ? q.range(from, from + n - 1) : (all.length ? q.gt("id", all[all.length - 1].id) : q).limit(n);
    const { data, error } = await q;
    if (error) throw error;
    const rows = data || [];
    for (const r of rows) if (!seen.has(r.id)) { seen.add(r.id); all.push(r); }
    if (rows.length < n || from + n >= lim) break;
  }
  const docs = all.map(r => ({ id: r.id, exists: () => true, data: () => wrapRow(r) }));
  return { docs, size: docs.length, empty: docs.length === 0, forEach: fn => docs.forEach(fn) };
}

// Faqat SONI (Firestore'dagi nom): qatorlar yuklanmaydi — PostgREST «Prefer: count=exact», HEAD so'rovi.
export async function getCountFromServer(refOrQuery) {
  const cons = (refOrQuery._kind === "query" ? (refOrQuery._cons || []) : []).filter(c => c._c === "where");
  const { count, error } = await applyCons(supabase().from(refOrQuery._t).select("id", { count: "exact", head: true }), cons);
  if (error) throw error;
  return { data: () => ({ count: Number(count) || 0 }) };
}

// ---- writes ----
export async function setDoc(ref, data, opts) {
  // Supabase upsert (INSERT ... ON CONFLICT (id) DO UPDATE): faqat BERILGAN ustunlarni yozadi,
  //   ro'yxatda yo'q ustunlar O'ZGARMAY qoladi. Bu Firestore setDoc(..., {merge:true}) bilan
  //   AYNAN bir xil va kodda ko'p joy shunga tayanadi (masalan {specialCategory:'olympiad'}
  //   faqat o'sha ustunni yangilaydi, qolgan PII'ni saqlaydi).
  // DIQQAT: Firestore'ning merge'SIZ setDoc'i (to'liq REPLACE — ro'yxatda yo'q maydonlarni
  //   O'CHIRADI) ATAYLAB emulatsiya QILINMAYDI: aks holда qisman obyekt yozuvchi o'nlab
  //   chaqiruvlar boshqa ustunlarni NULL qilib, MA'LUMOT YO'QOTILARDI. Maydonni tozalash kerak
  //   bo'lsa — uni ochiq `null` qilib bering. Shuning uchun opts.merge qiymatidan qat'i nazar
  //   (true, false yoki berilmаган) xatti-harakat bir xil: xavfsiz merge-upsert.
  void opts;   // merge semantikasi upsert orqali ta'minlanadi (yuqoridagi izohga qarang)
  needId(ref);
  // Qator kaliti FAQAT ref'dan: payload'dagi `id` (masalan keshdagi qatorni yoyib yuborish) boshqa qatorga yozib
  //   yubormasin — avval {id, ...data} edi va data.id g'olib chiqardi.
  const { error } = await supabase().from(ref._t).upsert({ ...prep(data), id: ref._id }, { onConflict: "id" });
  if (error) throw error;
}
// createDoc — sof INSERT berilgan kalit bilan: qator allaqachon bo'lsa XATO (23505), ustiga YOZILMAYDI (setDoc upsert'idan
//   farqi). Yangi yozuv uchun (masalan import: oldindan ko'rishdan beri shu ID bilan boshqa o'quvchi qo'shilgan bo'lishi mumkin).
export async function createDoc(ref, data) {
  needId(ref);
  const { error } = await supabase().from(ref._t).insert({ ...prep(data), id: ref._id });
  if (error) throw error;
}
export async function addDoc(collRef, data) {
  const id = (globalThis.crypto?.randomUUID?.() || Date.now() + Math.random().toString(36).slice(2));
  const { error } = await supabase().from(collRef._t).insert({ ...prep(data), id });
  if (error) throw error;
  return { id };
}
// updateDoc — sof UPDATE (PATCH): qator yo'q bo'lsa HECH NARSA yaratmaydi (setDoc'dan farqi — upsert o'chirilgan
//   yozuvni qayta tiklab yuborardi). Payload'dagi `id` tashlanadi (qator kaliti o'zgartirilmaydi).
//   opts.mustExist — yangilangan qator QAYTARILADI va 0 qator bo'lsa xato (code 'not-found'): yozuv o'chirilgan yoki
//   unga yozishga ruxsat yo'q. (Firestore'ning updateDoc'i ham yo'q hujjatda 'not-found' beradi.) Eski chaqiruvlar
//   (opts'siz) avvalgidek: 0 qator — jim.
export async function updateDoc(ref, data, opts) {
  needId(ref);
  const row = prep(data);
  delete row.id;
  Object.keys(row).forEach(k => { if (row[k] === undefined) delete row[k]; });
  // Yoziladigan ustun qolmadi: bo'sh PATCH yuborilmaydi (PostgREST 200 [] qaytarib, BOR qatorni «topilmadi» deb ko'rsatardi);
  //   mustExist bo'lsa — faqat borligi tekshiriladi.
  if (!Object.keys(row).length) {
    if (opts && opts.mustExist) {
      const { data: got, error } = await supabase().from(ref._t).select("id").eq("id", ref._id).maybeSingle();
      if (error && error.code !== "PGRST116") throw error;
      if (!got) { const e = new Error("Yozuv topilmadi (o'chirilgan) yoki uni ko'rishga ruxsat yo'q: " + ref._t + "/" + ref._id); e.code = "not-found"; throw e; }
    }
    return;
  }
  const q = supabase().from(ref._t).update(row).eq("id", ref._id);
  if (opts && opts.mustExist) {
    const { data: got, error } = await q.select("id");
    if (error) throw error;
    if (!got || !got.length) {
      const e = new Error("Yozuv topilmadi (o'chirilgan) yoki unga yozishga ruxsat yo'q: " + ref._t + "/" + ref._id);
      e.code = "not-found";
      throw e;
    }
    return;
  }
  const { error } = await q;
  if (error) throw error;
}
export async function deleteDoc(ref) {
  needId(ref);
  const { error } = await supabase().from(ref._t).delete().eq("id", ref._id);
  if (error) throw error;
}
export function writeBatch(_db) {
  const ops = [];
  return {
    // Kalit navbatga qo'shishda tekshiriladi: yaroqsiz kalit commit O'RTASIDA (oldingilari yozilib bo'lgach) xato bermasin.
    set(ref, data, opts) { needId(ref); ops.push(["set", ref, data, opts]); return this; },
    update(ref, data) { needId(ref); ops.push(["update", ref, data]); return this; },
    delete(ref) { needId(ref); ops.push(["delete", ref]); return this; },
    async commit() {
      for (const [k, ref, data, opts] of ops) {
        if (k === "set") await setDoc(ref, data, opts);
        else if (k === "update") await updateDoc(ref, data);
        else if (k === "delete") await deleteDoc(ref);
      }
    }
  };
}

// ---- rpc: Postgres funksiyasini chaqirish (Firebase'da yo'q — Supabase kengaytmasi).
//      Masalan apply_payment (atomik to'lov waterfall'i) va claim_child (farzand biriktirish).
export async function rpc(fn, params) {
  const { data, error } = await supabase().rpc(fn, params || {});
  if (error) throw error;
  return data;
}

// ---- onSnapshot (boshlang'ich o'qish + realtime) ----
//   Ketma-ket hodisalar YIG'ILADI: 1,2 soniyada ko'pi bilan bitta qayta o'qish (avval har hodisada butun jadval qayta yuklanardi). Bir vaqtda
//   faqat BITTA o'qish: javob har safar yetkaziladi, o'qish paytida hodisa kelgan bo'lsa (dirty) — tugagach yana o'qiladi. Shuning uchun uzluksiz
//   hodisa va sekin internetda ham sahifa yangilanib turadi, eski javob yangisini bosmaydi. O'qish xatosi onErr ga; keyingi hodisada yana uriniladi.
const WATCH_MS = 1200;
function watchTable(table, read, cb, onErr) {
  let alive = true, busy = false, dirty = false, timer = null, ch = null;
  const plan = () => { if (!alive) return; if (busy) dirty = true; else if (!timer) timer = setTimeout(emit, WATCH_MS); };
  const emit = async () => {
    timer = null; busy = true;
    try { const s = await read(); if (alive) cb(s); }
    catch (e) { if (alive && typeof onErr === "function") onErr(e); }
    finally { busy = false; if (dirty) { dirty = false; plan(); } }
  };
  emit();
  try {
    ch = supabase().channel("c_" + table + "_" + Math.random().toString(36).slice(2))
      .on("postgres_changes", { event: "*", schema: "public", table }, plan)
      .subscribe();
  } catch (e) {}
  return () => { alive = false; clearTimeout(timer); try { ch && supabase().removeChannel(ch); } catch (e) {} };
}
export function onSnapshot(refOrQuery, cb, onErr) { return watchTable(refOrQuery._t, () => getDocs(refOrQuery), cb, onErr); }
// Jonli SON: read() — jadval o'zgarganda qayta chaqiriladigan funksiya (masalan, getCountFromServer bilan); cb(natija).
export function onTableChange(collRef, read, cb, onErr) { return watchTable(collRef._t, read, cb, onErr); }
