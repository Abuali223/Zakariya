// =====================================================================
// _fake-sb.cjs — pul oqimi testlari uchun SOXTA, stateful Supabase mijozi.
//   Ikki qismdan iborat:
//     1) from(table)  — doc/collection ustasi (sb-admin.js shuni chaqiradi):
//        select/eq/in/maybeSingle/upsert/insert/update/delete/then — in-memory `state` ustida.
//     2) rpc(fn,params) — pul RPC'larini (apply_payment / apply_to_invoice / reverse_payment)
//        HAQIQIY SQL (migration/audit-7.sql, audit-5.sql, reverse-payment.sql) kabi, aynan
//        o'sha jsonb shakllarini qaytarib va o'sha jadval o'zgarishlarini `state` ustida bajaradi.
//        (Ruxsat/JWT tekshiruvi, FOR UPDATE, advisory lock — bir-oqimli jarayonda keraksiz.)
//
//   Ishlatish (test faylida):
//     const { makeFake } = require('./_fake-sb.cjs');
//     const state = { invoices:{}, payments:{}, students:{} };
//     Module._load = (req,...a)=> req==='@supabase/supabase-js'
//        ? { createClient: () => makeFake(state) } : orig(req,...a);
// =====================================================================

const NOW = '2026-08-01T12:00:00+05:00';
const MAX_ROWS = 1000;                      // PostgREST db-max-rows (Supabase standarti)   // test uchun qat'iy "hozir" (faqat truthy/ketma-ketlik muhim)

// QAT'IY SXEMA: haqiqiy PostgREST jadvalda YO'Q ustunga yozishni rad etadi (PGRST204) — butun yozuv yo'qoladi.
//   Avval soxta mijoz HAR QANDAY kalitni qabul qilardi -> payments."appliedTo"/"note" kabi yo'q ustunga yozish
//   (Uzum confirm / Click complete'da 500) testlarda ko'rinmasdi. Ustunlar: _schema-columns.json (kanonik zanjir).
const SCHEMA = (() => { try { return require('./_schema-columns.json'); } catch (e) { return null; } })();
function badCol(table, obj) { const cols = SCHEMA && SCHEMA[table]; if (!Array.isArray(cols)) return null;
  for (const k of Object.keys(obj || {})) if (!cols.includes(k)) return { code: 'PGRST204', message: `Could not find the '${k}' column of '${table}' in the schema cache` };
  return null; }
// O'QISH ham qat'iy (2026-12-29): select / filtr / order'da jadvalda YO'Q ustun — haqiqiy PostgreSQL kabi 42703, so'rov bajarilmaydi. Avval
//   order() e'tiborsiz qoldirilardi: server jadvalda yo'q ustun bo'yicha tartiblasa ham sinovlar o'tardi.
function badRead(table, fields) { const cols = SCHEMA && SCHEMA[table]; if (!Array.isArray(cols)) return null;
  for (const f of fields) if (f !== '*' && !cols.includes(f)) return { code: '42703', message: `column ${table}.${f} does not exist` };
  return null; }

// (audit 2026-12-17, R3-3 / R1b-1) TIMESTAMPTZ ustunlar o'qishda PostgreSQL / PostgREST kabi qaytadi: qiymat INSTANT sifatida saqlanadi va
//   sessiya vaqt zonasida (Supabase — UTC) «2026-12-14T03:01:00+00:00» ko'rinishida beriladi (yozilgan «…08:01:00+05:00» emas; offsetsiz
//   kirish — sessiya zonasi, ya'ni UTC deb olinadi). Avval soxta mijoz yozilgan satrni o'zgartirmay qaytarardi — Hik qayta yuborish
//   idempotentligi (payments/index.cjs hikWrite: vaqtni satr sifatida solishtirardi) sinovda o'tib, haqiqiy bazada har qayta yuborish
//   takror yozuv va 4-chisidan doimiy 503 berardi. Ro'yxat — kanonik zanjirdagi timestamptz ustunlar (shu soxta mijoz biladigan jadvallar).
//   state — yozilgan qiymat bilan qoladi (sinovlar state'ni to'g'ridan-to'g'ri o'qiy oladi); faqat API javobi (maybeSingle / select) PG ko'rinishida.
const TSTZ = {
  applied_payments: ['createdAt'], class_announcements: ['createdAt', 'expiresAt'], credit_ledger: ['at'], invoices: ['paidAt', 'reversedAt', 'createdAt'],
  notify_queue: ['createdAt', 'processedAt'], notify_settings: ['enabledAt', 'updatedAt'], payments: ['createdAt', 'statusAt', 'receivedAt', 'reversedAt'],
  refunds: ['createdAt'], sms_log: ['createdAt'], staff_checkins: ['ts', 'createdAt'], staff_checkins_hold: ['ts', 'createdAt', 'decidedAt'], student_code_prev: ['retiredAt'], student_codes: ['updatedAt'],
  student_credit: ['updatedAt'], students: ['updatedAt'], telegram_links: ['verifiedAt', 'lastReverifyAt', 'blockedAt', 'createdAt', 'updatedAt'],
};
function pgTs(v) {
  if (v == null || v === '') return v;
  let d;
  if (v instanceof Date) d = v;
  else { const s = String(v).trim(); d = new Date(/^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?$/.test(s) ? s.replace(' ', 'T') + 'Z' : s); }
  if (isNaN(d)) return v;
  const iso = d.toISOString(), ms = iso.slice(20, 23);
  return iso.slice(0, 19) + (ms === '000' ? '' : '.' + ms.replace(/0+$/, '')) + '+00:00';
}
function pgRow(table, r) {
  const o = JSON.parse(JSON.stringify(r)), cols = TSTZ[table] || [];
  for (const c of cols) if (c in o) o[c] = pgTs(o[c]);
  return o;
}

// [f, v] — tenglik (eq); [f, [v1, v2, ...], 'in'] — ro'yxatdagi biri (in); [f, v, 'gte'] — vaqt / son: r[f] >= v (null — mos emas).
const geq = (a, b) => { if (a == null || a === '') return false; const x = Date.parse(a), y = Date.parse(b);
  return (isFinite(x) && isFinite(y)) ? x >= y : Number(a) >= Number(b); };
function match(r, filters) { return filters.every(([f, v, op]) => op === 'in' ? v.map(String).includes(String(r[f])) : op === 'gte' ? geq(r[f], v) : String(r[f]) === String(v)); }

function makeFake(state, nowFn) {
  const now = nowFn || (() => NOW);
  const tbl = t => (state[t] = state[t] || {});
  const num = v => { const n = Number(v); return isFinite(n) ? n : 0; };
  const ledger = row => { const id = 'cl_' + (state.__cl = (state.__cl || 0) + 1); tbl('credit_ledger')[id] = Object.assign({ id, at: now() }, row); };

  // ---- Kanonik studentId (audit-7.sql:51-54): id==p_sid yoki studentId==p_sid, id mosligi ustun ----
  const canonicalSid = p_sid => {
    const studs = Object.values(state.students || {});
    const byId = studs.find(r => String(r.id) === String(p_sid));
    const bySid = studs.find(r => String(r.studentId) === String(p_sid));
    const hit = byId || bySid;
    return (hit && hit.studentId) ? String(hit.studentId) : String(p_sid);
  };
  const isUnpaid = inv => (inv.status == null) || !['paid', 'canceled', 'reversed'].includes(inv.status);
  const sortKey = inv => String((inv.month && inv.month !== '') ? inv.month : inv.id);

  // ---- apply_payment (migration/audit-7.sql) — avans + waterfall (eski invoicelar oldin) ----
  const apply_payment = p => {
    const amt = num(p.p_amount); if (amt < 0) return { ok: false, reason: 'neg' };
    const provider = (p.p_provider && String(p.p_provider)) || (amt > 0 ? 'click' : 'credit');
    const sid = canonicalSid(p.p_sid);
    if (p.p_pay_id) { const ap = tbl('applied_payments'); if (ap[p.p_pay_id]) return { dup: true };
      ap[p.p_pay_id] = { id: p.p_pay_id, studentId: sid, amount: amt, createdAt: now() }; }
    const sc = tbl('student_credit');
    const credit = (sc[sid] && num(sc[sid].credit)) || 0;
    let available = amt + credit;   // mavjud avans AVVAL sarflanadi
    const unpaid = Object.values(state.invoices || {})
      .filter(inv => String(inv.studentId) === String(sid) && isUnpaid(inv))
      .sort((a, b) => sortKey(a).localeCompare(sortKey(b)));
    for (const inv of unpaid) {
      if (available <= 0) break;
      const paid = num(inv.paidAmount), amount = num(inv.amount), remaining = amount - paid;
      if (remaining <= 0) continue;
      const pay = Math.min(available, remaining), newpaid = paid + pay, full = newpaid >= amount - 0.5;
      inv.paidAmount = newpaid; inv.status = full ? 'paid' : 'partial'; inv.provider = provider; if (full) inv.paidAt = now();
      available -= pay;
    }
    sc[sid] = { id: sid, studentId: sid, credit: available, updatedAt: now() };   // yakuniy avans (absolute)
    const delta = available - credit;
    if (Math.abs(delta) >= 0.5) ledger({ studentId: sid, studentName: (state.students && state.students[sid] && state.students[sid].name) || '', delta, balanceAfter: available, reason: delta > 0 ? 'overpay' : 'applied', provider });
    return { ok: true, credit: available, sid };
  };

  // ---- apply_to_invoice (migration/audit-5.sql) — bitta invoice, ortig'i avansga ----
  const apply_to_invoice = p => {
    const amt = num(p.p_amount); if (amt < 0) return { ok: false, reason: 'neg' };
    if (amt === 0) return { ok: false, reason: 'zero' };                     // audit 2026-12-15 (M2): 0 so'm — rad, posbondan OLDIN (SQL bilan bir xil)
    const provider = (p.p_provider && String(p.p_provider)) || 'click';
    const inv = (state.invoices || {})[p.p_invoice];
    if (!inv) return { ok: false, error: 'notfound' };                         // guard'dan OLDIN
    if (inv.status === 'reversed' || inv.status === 'canceled') return { ok: false, error: 'terminal' };
    const sid = inv.studentId;
    if (p.p_pay_id) { const ap = tbl('applied_payments'); if (ap[p.p_pay_id]) return { dup: true };
      ap[p.p_pay_id] = { id: p.p_pay_id, studentId: sid, amount: amt, createdAt: now() }; }
    const amount = num(inv.amount), paid = inv.status === 'paid' ? Math.max(num(inv.paidAmount), amount) : num(inv.paidAmount), newpaid = paid + amt;   // eski 'paid' = amount (SQL bilan bir xil)
    const full = newpaid >= amount - 0.5, overflow = Math.max(0, newpaid - amount);
    inv.paidAmount = full ? amount : newpaid;                                   // to'liqda amount'ga qisiladi
    inv.status = full ? 'paid' : 'partial'; inv.provider = provider; if (full) inv.paidAt = now();
    if (overflow > 0 && sid) { const sc = tbl('student_credit'); const cr = (sc[sid] && num(sc[sid].credit)) || 0;
      sc[sid] = { id: sid, studentId: sid, credit: cr + overflow, updatedAt: now() };   // ortig'i avansga (delta)
      ledger({ studentId: sid, studentName: (state.students && state.students[sid] && state.students[sid].name) || '', delta: overflow, balanceAfter: cr + overflow, reason: 'overpay', provider }); }
    return { ok: true, status: full ? 'paid' : 'partial', overflow, studentId: sid || '' };
  };

  // ---- reverse_payment (migration/reverse-payment.sql) — bitta to'lovni qaytarish ----
  const reverse_payment = p => {
    const amt = num(p.p_amount); if (amt <= 0) return { ok: false, reason: 'amount<=0' };   // <=0 (apply'dagi <0 emas)
    const provider = (p.p_provider && String(p.p_provider)) || 'uzum';
    const inv = (state.invoices || {})[p.p_invoice];
    if (!inv) return { ok: false, error: 'notfound' };
    const sid = inv.studentId;
    if (p.p_ref) { const gid = 'reverse:' + p.p_ref; const ap = tbl('applied_payments');   // ALOHIDA namespace
      if (ap[gid]) return Object.assign({}, ap[gid].result || {}, { dup: true, ref: p.p_ref });   // birinchi natija ham (SQL kabi)
      ap[gid] = { id: gid, studentId: sid || '', amount: amt, createdAt: now() }; }
    const amount = num(inv.amount), paid = inv.status === 'paid' ? Math.max(num(inv.paidAmount), amount) : num(inv.paidAmount);   // eski 'paid' (paidAmount yo'q) = amount
    const fromInvoice = Math.min(amt, paid), fromCredit = Math.max(0, amt - fromInvoice), newpaid = Math.max(0, paid - fromInvoice);
    const status = (inv.status === 'canceled' || inv.status === 'reversed') ? inv.status   // bekor qilingan faktura bekorligicha qoladi
      : (newpaid <= 0 ? 'pending' : (newpaid >= amount - 0.5 ? 'paid' : 'partial'));   // haqiqiy SQL: to'liq qaytsa QARZ tiriladi ('pending')
    inv.paidAmount = newpaid; inv.status = status; inv.reversedAt = now();      // provider'ga TEGMAYDI
    let crHad = 0;
    if (fromCredit > 0 && sid) { const sc = tbl('student_credit'); const cr = (sc[sid] && num(sc[sid].credit)) || 0; crHad = cr;
      const nc = Math.max(0, cr - fromCredit); sc[sid] = { id: sid, studentId: sid, credit: nc, updatedAt: now() };
      ledger({ studentId: sid, studentName: (state.students && state.students[sid] && state.students[sid].name) || '', delta: -Math.min(cr, fromCredit), balanceAfter: nc, reason: 'reversed', provider }); }
    const res = { ok: true, status, fromInvoice, fromCredit, newPaid: newpaid, studentId: sid || '', unrecovered: Math.max(0, fromCredit - crHad) };
    if (p.p_ref) tbl('applied_payments')['reverse:' + p.p_ref].result = res;
    return res;
  };

  const RPCS = { apply_payment, apply_to_invoice, reverse_payment };

  return {
    from(table) {
      const filters = []; let rng = null, ord = null, sel = ['*'];
      const bad = () => badRead(table, [...sel, ...filters.map(f => f[0]), ...(ord ? [ord] : [])]);
      const api = {
        select(c) { sel = String(c == null ? '*' : c).split(',').map(x => x.trim()).filter(Boolean); return api; },
        order(f) { ord = f; return api; },
        range(a, z) { rng = [a, z]; return api; },
        eq(f, v) { filters.push([f, v]); return api; },
        in(f, vals) { filters.push([f, Array.from(vals || []), 'in']); return api; },
        gte(f, v) { filters.push([f, v, 'gte']); return api; },
        // O'qish — NUSXA (PostgREST har javobda yangi JSON beradi): avval jonli obyekt qaytardi va bir so'rov o'qigan qatorni boshqa so'rovning
        //   yozuvi «orqasidan» o'zgartirardi (poyga sinovlari — audit 2026-12-15, M3 — real bo'lmagan natija berardi).
        maybeSingle() { const be = bad(); if (be) return Promise.resolve({ data: null, error: be }); const rows = Object.values(state[table] || {}).filter(r => match(r, filters)); return Promise.resolve({ data: rows[0] ? pgRow(table, rows[0]) : null, error: null }); },
        upsert(obj) { const bc = badCol(table, obj); if (bc) return Promise.resolve({ error: bc }); tbl(table)[obj.id] = Object.assign({}, state[table][obj.id], obj); return Promise.resolve({ error: null }); },
        insert(obj) { const bc = badCol(table, obj); if (bc) return Promise.resolve({ error: bc }); if (tbl(table)[obj.id]) return Promise.resolve({ error: { message: 'dup' } }); state[table][obj.id] = obj; return Promise.resolve({ error: null }); },
        // update(obj).eq(..)[.eq(..)|.in(..)][.select()] — filtrlar zanjiri (shartli yangilash / compare-and-set: audit 2026-12-15, M3);
        //   await qilinganda bajariladi, data — yangilangan qatorlar ({id}).
        update(obj) { const bc = badCol(table, obj); const fl = [];
          const run = () => { const be = bc || badRead(table, fl.map(f => f[0])); if (be) return { data: null, error: be }; const hit = [];
            for (const id in state[table] || {}) if (match(state[table][id], fl)) { Object.assign(state[table][id], obj); hit.push({ id }); }
            return { data: hit, error: null }; };
          const b = { eq(f, v) { fl.push([f, v]); return b; }, in(f, vals) { fl.push([f, Array.from(vals || []), 'in']); return b; },
                      select() { return b; }, then(res, rej) { return Promise.resolve(run()).then(res, rej); } };
          return b; },
        delete() { return { eq(f, v) { for (const id in state[table] || {}) if (String(state[table][id][f]) === String(v)) delete state[table][id]; return Promise.resolve({ error: null }); } }; },
        // PostgREST max-rows (Supabase standarti 1000): range'siz so'rov ham 1000 qatordan ko'p qaytarmaydi (JIM kesiladi).
        //   state.__failTables — shu jadvallarni o'qish xato qaytaradi (bazaga ulanish uzilishi sinovi).
        then(res) { if ((state.__failTables || []).includes(table)) return Promise.resolve({ data: null, error: { message: 'fake: read failed ' + table } }).then(res);
          { const be = bad(); if (be) return Promise.resolve({ data: null, error: be }).then(res); }
          const by = ord || 'id'; let rows = Object.values(state[table] || {}).filter(r => match(r, filters)).sort((a, b) => String(a[by]).localeCompare(String(b[by])));
          rows = rng ? rows.slice(rng[0], Math.min(rng[1] + 1, rng[0] + MAX_ROWS)) : rows.slice(0, MAX_ROWS);
          return Promise.resolve({ data: rows.map(r => pgRow(table, r)), error: null }).then(res); },
      };
      return api;
    },
    // sb-admin.js:94 -> const {data,error}=await sb.rpc(fn,params); if(error) throw error; return data;
    rpc(fn, params) {
      const h = RPCS[fn];
      if (!h) return Promise.resolve({ data: null, error: { message: 'fake: unknown rpc ' + fn } });
      try { return Promise.resolve({ data: h(params || {}), error: null }); }
      catch (e) { return Promise.resolve({ data: null, error: { message: String(e && e.message || e) } }); }
    },
  };
}

module.exports = { makeFake };
