// =====================================================================
// _fake.cjs — auth testlari uchun SOXTA, stateful Supabase mijozi + auth.admin.
//   Qo'llab-quvvatlaydi: from(t).select/eq/gte/in/not('like')/or('c.is.null,c.eq.v')/order/limit/range/insert/
//   update(+eq, +select qaytarish)/delete (thenable),
//   rpc('auth_uid_by_email' | 'otp_reserve' | 'otp_consume' | 'user_block' | 'user_unblock'), neq(), auth.admin.createUser/getUserById/updateUserById
//   (ban_duration ham)/deleteUser,
//   auth.signInWithPassword (taqiqlangan — banned — hisobga GoTrue kabi seans bermaydi: code 'user_banned').
//   Hammasi in-memory `state` ustida.
//   QAT'IY: `id` takrori -> 23505 (PK); payments/_schema-columns.json'dagi jadvallarda yo'q ustunni
//   o'qish/yozish -> xato (haqiqiy PostgREST kabi), shunда ustun nomi xatosi testда ko'rinadi.
// =====================================================================
const SCHEMA = (() => { try { return require('../payments/_schema-columns.json'); } catch (e) { return null; } })();
function badCols(t, keys) { const cols = SCHEMA && SCHEMA[t]; if (!Array.isArray(cols)) return null;
  for (const k of keys) if (!cols.includes(k)) return { code: 'PGRST204', message: `Could not find the '${k}' column of '${t}' in the schema cache` };
  return null; }
function cmp(a, b) { return String(a) < String(b) ? -1 : String(a) > String(b) ? 1 : 0; }

function makeFake(state) {
  state.users = state.users || [];
  state.otp_codes = state.otp_codes || [];
  state.auth_login_attempts = state.auth_login_attempts || [];
  state.authUsers = state.authUsers || [];     // [{id,email,password}]
  state.__otpSeq = state.__otpSeq || 0;
  state.__attSeq = state.__attSeq || 0;
  state.__uidSeq = state.__uidSeq || 0;

  function table(t) { return (state[t] = state[t] || []); }

  function from(t) {
    const rows = table(t);
    const eqs = [], gtes = [], ins = [], nots = [], ors = [], neqs = [];
    let mode = 'select', payload = null, order = null, lim = null, rng = null, selCols = null, selOpts = null, returning = false;
    // PostgREST like: % -> istalgan (faqat shu kerak); not(col,'like',p) — mos KELMAYDIGAN qatorlar (null ham mos kelmaydi).
    const likeRe = p => new RegExp('^' + String(p).split('%').map(s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('.*') + '$');
    const orMatch = (r, alts) => alts.some(([f, op, v]) => op === 'is' ? (v === 'null' ? r[f] == null : String(r[f]) === v) : String(r[f] == null ? '' : r[f]) === v && r[f] != null);
    const matchRow = r => eqs.every(([f, v]) => String(r[f]) === String(v)) && neqs.every(([f, v]) => String(r[f]) !== String(v)) && gtes.every(([f, v]) => String(r[f] || '') >= String(v))
      && ins.every(([f, arr]) => arr.map(String).includes(String(r[f])))
      && nots.every(([f, op, v]) => op === 'like' ? (r[f] != null && !likeRe(v).test(String(r[f]))) : true)
      && ors.every(alts => orMatch(r, alts));
    function runSelect() {
      if (selCols && selCols !== '*') { const e = badCols(t, String(selCols).split(',').map(x => x.trim()).filter(Boolean)); if (e) return { data: null, error: { code: '42703', message: e.message } }; }
      const fe = badCols(t, eqs.map(x => x[0]).concat(gtes.map(x => x[0]), ins.map(x => x[0]), nots.map(x => x[0]))); if (fe) return { data: null, error: { code: '42703', message: fe.message } };
      if (state.__failSelect && state.__failSelect[t]) return { data: null, error: { code: 'XX000', message: 'injected failure' } };
      let out = rows.filter(matchRow);
      if (order) out = out.slice().sort((a, b) => order.asc ? cmp(a[order.f], b[order.f]) : cmp(b[order.f], a[order.f]));
      if (rng) out = out.slice(rng[0], rng[1] + 1);
      const count = (selOpts && selOpts.count) ? out.length : null;           // PostgREST kabi: jami soni, limit'dan qat'i nazar
      if (lim != null) out = out.slice(0, lim);
      return { data: (selOpts && selOpts.head) ? null : out.map(r => ({ ...r })), count, error: null };
    }
    function runWrite() {
      if (mode === 'insert') {
        const arr = Array.isArray(payload) ? payload : [payload];
        const added = [];
        for (const obj of arr) {
          const be = badCols(t, Object.keys(obj || {})); if (be) return { data: null, error: be };
          if (obj && obj.id != null && rows.some(r => String(r.id) === String(obj.id))) return { data: null, error: { code: '23505', message: 'duplicate key value violates unique constraint' } };
          const row = { ...obj };
          if (t === 'otp_codes') { row.id = ++state.__otpSeq; if (!row.createdAt) row.createdAt = new Date().toISOString(); if (row.consumed == null) row.consumed = false; }   // DB default
          else if (t === 'sms_log') { if (!row.createdAt) row.createdAt = new Date(state.__now ? state.__now() : Date.now()).toISOString(); }   // DB: default now()
          else if (t === 'auth_login_attempts') { row.id = ++state.__attSeq; if (!row.at) row.at = new Date().toISOString(); }
          // users unique phone guard
          if (t === 'users' && row.phone) { if (rows.some(r => r.phone === row.phone)) return { data: null, error: { message: 'duplicate phone' } }; }
          rows.push(row); added.push(row);
        }
        return { data: returning ? added.map(r => ({ ...r })) : null, error: null };   // insert(...).select() — yozilgan qatorlar
      }
      if (mode === 'delete') {
        const be = badCols(t, eqs.map(x => x[0])); if (be) return { data: null, error: be };
        for (let i = rows.length - 1; i >= 0; i--) if (matchRow(rows[i])) rows.splice(i, 1);
        return { data: null, error: null };
      }
      if (mode === 'update') {
        const be = badCols(t, Object.keys(payload || {}).concat(eqs.map(x => x[0]))); if (be) return { data: null, error: be };
        const hit = rows.filter(matchRow); hit.forEach(r => Object.assign(r, payload));
        return { data: returning ? hit.map(r => ({ ...r })) : null, error: null };
      }
      return { data: null, error: null };
    }
    const thenable = {
      select(cols, opts) { if (mode === 'update' || mode === 'insert') returning = true; else { mode = 'select'; selCols = cols || null; selOpts = opts || null; } return thenable; },
      eq(f, v) { eqs.push([f, v]); return thenable; },
      neq(f, v) { neqs.push([f, v]); return thenable; },
      in(f, arr) { ins.push([f, Array.isArray(arr) ? arr : []]); return thenable; },
      is(f, v) { ors.push([[f, 'is', v === null ? 'null' : String(v)]]); return thenable; },
      not(f, op, v) { nots.push([f, op, v]); return thenable; },
      // or('userUid.is.null,userUid.eq.') — faqat shu shakllar (c.is.null | c.eq.qiymat).
      or(expr) { ors.push(String(expr).split(',').map(s => { const m = s.match(/^([^.]+)\.(is|eq)\.(.*)$/); return m ? [m[1], m[2], m[3]] : ['__none', 'eq', '\u0000']; })); return thenable; },
      range(a, b) { rng = [a, b]; return thenable; },
      delete() { mode = 'delete'; return thenable; },
      gte(f, v) { gtes.push([f, v]); return thenable; },
      order(f, opts) { order = { f, asc: !(opts && opts.ascending === false) }; return thenable; },
      limit(n) { lim = n; return thenable; },
      insert(obj) { mode = 'insert'; payload = obj; return thenable; },
      update(patch) { mode = 'update'; payload = patch; return thenable; },
      then(resolve) { resolve(mode === 'select' ? runSelect() : runWrite()); },
    };
    return thenable;
  }

  async function rpc(fn, params) {
    const p = params || {};
    if (fn === 'auth_uid_by_email') {
      const u = state.authUsers.find(a => String(a.email).toLowerCase() === String(p.p_email).toLowerCase());
      return { data: u ? u.id : null, error: null };
    }
    if (fn === 'otp_consume') {
      // migration/auth-hardening.sql otp_consume bilan bir xil mantiq (test uchun — ketma-ket).
      const rows = (state.otp_codes || []).filter(o => o.phone === p.p_phone && o.purpose === p.p_purpose && !o.consumed)
        .sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1));
      const r = rows[0];
      if (!r) return { data: { ok: false, nocode: true }, error: null };
      if (Date.parse(r.expiresAt) < Date.now()) return { data: { ok: false, expired: true }, error: null };
      if ((r.attempts || 0) >= p.p_max) return { data: { ok: false, locked: true }, error: null };
      if (r.codeHash === p.p_hash) { r.consumed = true; return { data: { ok: true, uid: r.uid || null }, error: null }; }
      r.attempts = (r.attempts || 0) + 1;
      return { data: { ok: false, remaining: Math.max(0, p.p_max - r.attempts), locked: r.attempts >= p.p_max }, error: null };
    }
    if (fn === 'otp_reserve') {
      // migration/auth-hardening.sql otp_reserve bilan bir xil mantiq (bitta sinxron qadam — bazada qulf ostidagi tranzaksiya).
      const L = p.p_lim || {}, rows = state.otp_codes || [], now = Date.now(), H = 3600e3, D = 864e5;
      const n = (ms, f) => rows.filter(o => now - Date.parse(o.createdAt) <= ms && (!f || f(o))).length;
      const no = (reason, k) => ({ data: { ok: false, reason, n: k }, error: null });
      if (n(H, o => o.phone === p.p_phone) >= L.phoneHour) return no('phone');
      if (L.ipHour > 0 && p.p_ip && n(H, o => o.ip === p.p_ip) >= L.ipHour) return no('ip');
      if (n(H) >= L.hour) return no('hour', n(H));
      if (n(D) >= L.day) return no('day', n(D));
      if (p.p_purpose === 'register') {
        const r = o => o.purpose === 'register';
        if (n(H, r) >= L.regHour) return no('regHour', n(H, r));
        if (n(D, r) >= L.regDay) return no('regDay', n(D, r));
      }
      const last = rows.filter(o => o.phone === p.p_phone && o.purpose === p.p_purpose).map(o => Date.parse(o.createdAt)).sort((a, b) => b - a)[0];
      if (last != null && now - last < L.resend * 1000) return { data: { ok: false, reason: 'resend', wait: Math.ceil(L.resend - (now - last) / 1000) }, error: null };
      const id = ++state.__otpSeq;
      rows.push({ id, phone: p.p_phone, purpose: p.p_purpose, codeHash: p.p_hash, expiresAt: p.p_expires, attempts: 0, uid: p.p_uid, ip: p.p_ip, consumed: true, createdAt: new Date().toISOString() });
      return { data: { ok: true, id }, error: null };
    }
    if (fn === 'user_block' || fn === 'user_unblock') {
      // migration/user-block.sql bilan bir xil mantiq (test uchun — ketma-ket). state.__failRpc[fn] — soxta baza xatosi.
      if (state.__failRpc && state.__failRpc[fn]) return { data: null, error: { code: 'XX000', message: 'injected failure' } };
      const uid = String(p.p_uid == null ? '' : p.p_uid).trim(), act = String(p.p_actor == null ? '' : p.p_actor).trim();
      if (!uid || !act) return { data: { ok: false, code: 'bad_request' }, error: null };
      const active = u => { const s = String(u.status || ''); return s === '' || s === 'active'; };
      const a = state.users.find(u => u.id === act);
      if (!a || a.role !== 'director' || !active(a)) return { data: { ok: false, code: 'forbidden' }, error: null };
      if (fn === 'user_block' && uid === act) return { data: { ok: false, code: 'self' }, error: null };
      const t = state.users.find(u => u.id === uid);
      if (!t) return { data: { ok: false, code: 'not_found' }, error: null };
      const now = new Date().toISOString();
      const was = String(t.status || '') === 'blocked';
      if (fn === 'user_block') {
        // To'liq bloklangan = status 'blocked' VA rol olingan; eski usulda bloklangan (rol saqlangan) — to'liq bloklanadi.
        const full = was && !t.role;
        if (!full) {
          if (t.role === 'director' && active(t) && !state.users.some(u => u.id !== uid && u.role === 'director' && active(u))) return { data: { ok: false, code: 'last_director' }, error: null };
          Object.assign(t, { blockedRole: t.role ? t.role : (t.blockedRole || null), role: null, status: 'blocked', blockedAt: now, blockedBy: act, updatedAt: now });
        }
        let claims = 0;
        (state.child_claims || []).forEach(c => { if (c.uid === uid && (c.status == null || c.status === '' || c.status === 'active')) { c.status = 'revoked'; c.updatedAt = now; claims++; } });
        const before = (state.sessions || []).length;
        state.sessions = (state.sessions || []).filter(s => s.user_id !== uid);
        return { data: { ok: true, already: full, prevRole: t.blockedRole || null, claims, sessions: before - state.sessions.length, tokens: 0, sessionsError: null }, error: null };
      }
      if (!was) return { data: { ok: true, already: true, role: t.role, status: t.status, claims: 0 }, error: null };
      const role = t.role || t.blockedRole || null;
      const status = ((role || 'staff') === 'staff' && !t.verified) ? 'pending' : 'active';
      const at = t.blockedAt;
      Object.assign(t, { role, status, blockedRole: null, blockedAt: null, blockedBy: null, updatedAt: now });
      let claims = 0;
      // ish hisobi (buxgalter, sotuvchi) bog'lanishni qaytarib olmaydi — migration/user-block.sql bilan bir xil
      if (at && !['accountant', 'sales'].includes(role)) (state.child_claims || []).forEach(c => { if (c.uid === uid && c.status === 'revoked' && c.updatedAt === at) { c.status = 'active'; c.updatedAt = now; claims++; } });
      return { data: { ok: true, already: false, role, status, claims }, error: null };
    }
    return { data: null, error: { message: 'unknown rpc ' + fn } };
  }

  const auth = {
    admin: {
      async createUser({ email, password, user_metadata }) {
        if (state.authUsers.some(a => String(a.email).toLowerCase() === String(email).toLowerCase()))
          return { data: null, error: { message: 'email exists' } };
        const id = 'uid_' + (++state.__uidSeq);
        state.authUsers.push({ id, email, password, user_metadata: user_metadata || {} });
        return { data: { user: { id, email } }, error: null };
      },
      async getUserById(id) {
        if (state.__failGetUser) return { data: { user: null }, error: { status: 500, message: 'injected failure' } };
        const u = state.authUsers.find(a => a.id === id);
        if (!u) return { data: { user: null }, error: { status: 404, code: 'user_not_found', message: 'User not found' } };
        return { data: { user: { id: u.id, email: u.email, app_metadata: { providers: u.providers || ['email'] } } }, error: null };
      },
      async updateUserById(id, patch) {
        if (state.__failBan && patch.ban_duration != null) return { data: null, error: { status: 500, message: 'injected ban failure' } };
        const u = state.authUsers.find(a => a.id === id);
        if (!u) return { data: null, error: { status: 404, code: 'user_not_found', message: 'User not found' } };
        if (patch.password != null) u.password = patch.password;
        if (patch.email != null) u.email = patch.email;
        if (patch.ban_duration != null) { u.banned = patch.ban_duration !== 'none'; u.banDuration = patch.ban_duration; (state.__banLog = state.__banLog || []).push([id, patch.ban_duration]); }
        return { data: { user: { id } }, error: null };
      },
      async deleteUser(id) {
        const i = state.authUsers.findIndex(a => a.id === id);
        if (i >= 0) state.authUsers.splice(i, 1);
        return { data: null, error: null };
      },
    },
    async signInWithPassword({ email, password }) {
      // GoTrue: taqiqlangan hisob — parol tekshiruvidan oldin «User is banned» (400, user_banned).
      const b = state.authUsers.find(a => String(a.email).toLowerCase() === String(email).toLowerCase());
      if (b && b.banned) return { data: { session: null, user: null }, error: { status: 400, code: 'user_banned', message: 'User is banned' } };
      const u = state.authUsers.find(a => String(a.email).toLowerCase() === String(email).toLowerCase() && a.password === password);
      if (!u) return { data: null, error: { message: 'Invalid login credentials' } };
      return { data: { session: { access_token: 'at_' + u.id, refresh_token: 'rt_' + u.id, user: { id: u.id } } }, error: null };
    },
  };

  return { from, rpc, auth };
}
module.exports = { makeFake };
