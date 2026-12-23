/**
 * auth/hik-admin.cjs — Xodimni Face ID (Hikvision yuz terminali) qurilmasiga ADMIN PANELDAN qo'shish va o'chirish.
 * -------------------------------------------------------------------
 *   Admin panel (Direktor yoki HR, faol hisob):
 *     POST /authapi/hik-status  { jwt, refs?:[{refType,refId}], ping? } -> { ok, mode, ready, agent?, device?, jobs:{'staff:<id>':{…}} }
 *     POST /authapi/hik-enroll  { jwt, refType:'staff'|'teacher', refId, photo:<base64 JPEG ≤200 KB> }
 *          -> to'g'ridan-to'g'ri rejim: { ok, done:true, employeeNo, created, cameraIdSet }   agent rejimi: { ok, queued:true, jobId, employeeNo }
 *     POST /authapi/hik-remove  { jwt, refType, refId } -> { ok, done|queued, employeeNo }
 *   Maktabdagi agent (hik-agent/agent.cjs; kalit — config.hik.agentSecret):
 *     POST /authapi/hik-agent-next { agentKey, health?, peek? }  -> { ok, job:null | {id, op, employeeNo, name, fresh, photo?} }
 *     POST /authapi/hik-agent-done { agentKey, jobId, result:{ok, code?, error?, created?, deviceName?} } -> { ok }
 *
 * Rejim (config.json → hik):
 *   * device: { url, user, password, timeoutMs?, tlsInsecure? } — server qurilmaga TO'G'RIDAN-TO'G'RI yeta oladi (VPN / port ochilgan);
 *   * agentSecret (≥24 belgi) — qurilma maktab tarmog'ida, server unga yeta olmaydi: maktabdagi agent navbatdan olib bajaradi
 *     (qurilma paroli agent kompyuterida qoladi, serverga umuman kelmaydi). Ixtiyoriy agentAllowIps — maktab tashqi IP'si.
 *   * ikkalasi ham yo'q — xizmat o'chiq (holat: «sozlanmagan»).
 * Kamera ID: kartada bo'lsa — o'sha ishlatiladi (qurilmadagi shu ID'li odam yangilanadi); bo'lmasa — bo'sh raqam beriladi
 *   (o'quvchi/o'qituvchi/xodim kartalari, kamera skanlari va oldingi vazifalardagi eng katta raqam + 1; bazada hik_next_employee_no()),
 *   qurilmada shu raqamli boshqa odam bo'lsa — uning ustiga YOZILMAYDI, keyingi raqam olinadi. Yangi raqam kartaga faqat qurilma
 *   qabul qilgandan keyin yoziladi.
 * MAXFIYLIK: yuz rasmi logga, xato matniga, javobga tushmaydi; jadvalda faqat vazifa bajarilguncha turadi. Qurilma paroli — faqat
 *   config.json'da (server yoki agent kompyuteri).
 */
'use strict';
const crypto = require('crypto');
const { isWeakSecret } = require('../server/secret-check.cjs');
const E = require('../server/hik-enroll.cjs');
const { validEmp, MAX_FACE } = require('../server/hik-isapi.cjs');

const ROLES = new Set(['director', 'hr']);
const MAX_B64 = Math.ceil(MAX_FACE / 3) * 4 + 8;
const tseq = (a, b) => { const x = Buffer.from(String(a == null ? '' : a)), y = Buffer.from(String(b == null ? '' : b));
  if (x.length !== y.length) return false; try { return crypto.timingSafeEqual(x, y); } catch (_) { return false; } };

function makeHikAdmin(deps) {
  const { sb } = deps;
  const cfg = deps.hikCfg || {};
  const log = deps.log || ((...a) => console.log(new Date().toISOString(), 'hik-admin:', ...a));
  const nowMs = deps.now || (() => Date.now());
  const iso = () => new Date(nowMs()).toISOString();
  const verifyUser = deps.verifyUser;
  const ipMatcher = deps.ipMatcher || require('./net.cjs').ipMatcher;
  const fail = (httpStatus, error, extra) => Object.assign({ ok: false, httpStatus, error }, extra || {});
  const isActive = u => { const s = String((u && u.status) || ''); return s === '' || s === 'active'; };

  const devCfg = cfg.device && cfg.device.url ? cfg.device : null;
  const agentOn = !devCfg && !isWeakSecret(cfg.agentSecret, 24);
  const mode = devCfg ? 'direct' : agentOn ? 'agent' : 'off';
  if (cfg.agentSecret && !devCfg && !agentOn) log('❌ hik.agentSecret namunadagi matn yoki 24 belgidan qisqa — agent ulanmaydi (openssl rand -hex 24).');
  const agentIps = ipMatcher(cfg.agentAllowIps);
  let dev = null;
  if (devCfg) { try { dev = (deps.makeIsapi || require('../server/hik-isapi.cjs').makeIsapi)(devCfg); } catch (e) { log('❌ hik.device sozlamasi xato:', e.message); } }
  const agent = { lastSeenAt: null, health: null };
  let pingCache = { at: 0, val: null };

  async function caller(body) {
    const jwt = String((body && body.jwt) || '');
    if (!jwt) return { err: fail(401, 'Avval tizimga kiring.') };
    const v = await verifyUser(jwt);
    if (v && v.unavailable) return { err: fail(503, 'Kirish tizimi javob bermayapti — birozdan so‘ng qayta urinib ko‘ring.') };
    if (!v || !v.uid) return { err: fail(401, 'Seans eskirgan — qayta kiring.') };
    const { data, error } = await sb.from('users').select('id,role,status').eq('id', String(v.uid)).limit(1);
    if (error) return { err: fail(500, 'Baza xatosi. Qayta urinib ko‘ring.') };
    const u = (data && data[0]) || null;
    if (!u || !ROLES.has(u.role) || !isActive(u)) return { err: fail(403, 'Ruxsat yo‘q: Face ID qurilmasini faqat Direktor yoki HR boshqaradi.') };
    return { actor: String(v.uid) };
  }
  const dbErr = (e) => {
    const m = String((e && e.message) || '') + ' ' + String((e && e.code) || '');
    return /hik_enroll_jobs|hik_next_employee_no|PGRST20[25]|42P01|42883|does not exist|schema cache/i.test(m)
      ? fail(500, 'Baza yangilanmagan (Face ID jadvali yo‘q) — avval deploy qiling: bash deploy.sh') : fail(500, 'Baza xatosi. Qayta urinib ko‘ring.');
  };

  async function person(refType, refId) {
    const t = E.REF_TABLE[refType];
    if (!t || !refId) return { err: fail(400, 'Xodim tanlanmagan.') };
    const { data, error } = await sb.from(t).select('id,name,cameraId,payStatus').eq('id', String(refId)).limit(1);
    if (error) return { err: fail(500, 'Baza xatosi. Qayta urinib ko‘ring.') };
    const p = data && data[0];
    if (!p) return { err: fail(404, 'Xodim topilmadi (o‘chirilgan bo‘lishi mumkin).') };
    return { p, cam: String(p.cameraId == null ? '' : p.cameraId).trim() };
  }
  // Kamera ID boshqa kartada (o'quvchi / o'qituvchi / xodim) bormi.
  async function camOwner(cam, refType, refId) {
    for (const [t, kind, rt] of [['students', 'o‘quvchi', null], ['teachers', 'o‘qituvchi', 'teacher'], ['staff', 'xodim', 'staff']]) {
      const { data, error } = await sb.from(t).select('id,name').eq('cameraId', cam).limit(3);
      if (error) return { error: true };
      const other = (data || []).find(x => !(rt === refType && String(x.id) === String(refId)));
      if (other) return { who: `${kind} «${String(other.name || other.id).slice(0, 60)}»` };
    }
    return {};
  }
  async function openJob(refType, refId) {
    const { data, error } = await sb.from(E.TABLE).select('id,status,claimedAt,createdAt').eq('refId', String(refId)).in('status', ['pending', 'running']).limit(5);
    if (error) return { error };
    const live = (data || []).find(j => j.status === 'pending' || !(j.claimedAt && nowMs() - Date.parse(j.claimedAt) > E.STALE_MS));
    return { live };
  }
  async function nextFree() {
    const { data, error } = await sb.rpc('hik_next_employee_no');
    if (error) return { error };
    const n = Number(data);
    return Number.isFinite(n) && n >= 1 ? { no: String(Math.floor(n)) } : { error: { message: 'hik_next_employee_no' } };
  }
  async function insertJob(row) {
    const at = iso();
    const job = Object.assign({ id: E.newJobId(), status: 'pending', attempts: 0, createdAt: at, updatedAt: at }, row);
    const { error } = await sb.from(E.TABLE).insert(job);
    return error ? { error } : { job };
  }
  // To'g'ridan-to'g'ri rejim: vazifani darhol bajarish (qayta urinish: «taken» — keyingi bo'sh raqam bilan, 3 martagacha).
  async function runNow(job) {
    let cur = job;
    for (let i = 0; i < 3; i++) {
      await sb.from(E.TABLE).update({ status: 'running', claimedAt: iso(), updatedAt: iso(), attempts: 1 }).eq('id', cur.id);
      let res;
      try { res = await E.runJob(dev, cur); } catch (e) { res = { ok: false, code: 'exception', error: 'Qurilma bilan ishlashda kutilmagan xato.' }; log('runJob xato:', String(e && e.message).slice(0, 120)); }
      if (!res.ok && res.code === 'taken' && cur.fresh && i < 2) {
        const nf = await nextFreeAfter(cur.employeeNo);
        await E.finishJob(sb, cur, res, iso());
        if (nf.error) return { res, job: cur };
        const ins = await insertJob(Object.assign({}, pick(cur), { employeeNo: nf.no }));
        if (ins.error) return { res, job: cur };
        cur = ins.job; continue;
      }
      const fin = await E.finishJob(sb, cur, res, iso());
      return { res, fin, job: cur };
    }
  }
  const pick = j => ({ op: j.op, refType: j.refType, refId: j.refId, name: j.name, photo: j.photo, fresh: j.fresh, createdBy: j.createdBy });
  // Band raqam topilgach: vazifa jadvaliga yozilgan raqamni hisobga olib yana so'raymiz; bazaviy funksiya kichikroq bersa — +1.
  async function nextFreeAfter(taken) {
    const nf = await nextFree(); if (nf.error) return nf;
    const t = /^\d+$/.test(String(taken)) ? Number(taken) : 0;
    return { no: String(Math.max(Number(nf.no), t + 1)) };
  }

  // ---------- Holat ----------
  async function status(body) {
    const c = await caller(body); if (c.err) return c.err;
    const out = { ok: true, mode, ready: mode === 'direct' ? !!dev : mode === 'agent' };
    if (mode === 'agent') out.agent = { lastSeenAt: agent.lastSeenAt, online: !!(agent.lastSeenAt && nowMs() - Date.parse(agent.lastSeenAt) < 90e3), device: agent.health };
    if (mode === 'direct' && dev && body && body.ping) {
      if (nowMs() - pingCache.at > 30e3) { const r = await dev.info().catch(() => ({ ok: false, error: 'Qurilmaga ulanib bo‘lmadi.' })); pingCache = { at: nowMs(), val: r.ok ? { online: true, model: r.model || '' } : { online: false, error: r.error } }; }
      out.device = pingCache.val;
    }
    const refs = Array.isArray(body && body.refs) ? body.refs.filter(r => r && E.REF_TABLE[r.refType] && r.refId).slice(0, 500) : [];
    if (refs.length) {
      const l = await E.latestFor(sb, refs);
      if (l.error) out.jobsError = true;
      else {
        out.jobs = {};
        // Faqat ko'rsatiladigan maydonlar (rasm hech qachon javobga tushmasin).
        for (const r of refs) { const j = l.map[r.refType + ':' + r.refId]; if (j) out.jobs[r.refType + ':' + r.refId] = {
          id: j.id, op: j.op, employeeNo: j.employeeNo, status: j.status, fresh: !!j.fresh, error: j.error || '', errorCode: j.errorCode || '',
          deviceName: j.deviceName || '', createdAt: j.createdAt, doneAt: j.doneAt || null }; }
      }
    }
    return out;
  }

  // ---------- Qo'shish / yangilash ----------
  async function enroll(body) {
    const c = await caller(body); if (c.err) return c.err;
    if (mode === 'off') return fail(400, 'Face ID qurilmasi serverga hali ulanmagan (config.json → hik.device yoki hik.agentSecret).');
    if (mode === 'direct' && !dev) return fail(500, 'Qurilma sozlamasi xato (config.json → hik.device) — server jurnalini tekshiring.');
    const refType = String(body.refType || ''), refId = String(body.refId || '');
    const P = await person(refType, refId); if (P.err) return P.err;
    if (String(P.p.payStatus || '') === 'chiqdi') return fail(400, 'Bu xodim «Ishdan chiqqan» — qurilmaga qo‘shilmaydi. Holatini o‘zgartiring yoki qurilmadan o‘chiring.');
    let photo = String(body.photo || '').replace(/^data:image\/jpeg;base64,/, '').replace(/\s+/g, '');
    if (!photo) return fail(400, 'Yuz rasmini tanlang yoki kameradan oling.');
    if (photo.length > MAX_B64 || !/^[A-Za-z0-9+/]+={0,2}$/.test(photo)) return fail(400, 'Rasm 200 KB dan katta yoki noto‘g‘ri — boshqa rasm tanlang.');
    const buf = Buffer.from(photo, 'base64');
    if (buf.length < 2000 || buf[0] !== 0xFF || buf[1] !== 0xD8) return fail(400, 'Rasm JPEG bo‘lishi kerak (juda kichik yoki boshqa tur).');
    const name = String(P.p.name || '').trim();
    if (!name) return fail(400, 'Kartada ism-familiya yo‘q.');
    const oj = await openJob(refType, refId); if (oj.error) return dbErr(oj.error);
    if (oj.live) return fail(409, 'Bu xodim uchun vazifa navbatda turibdi — natijasini kuting.');
    let emp = P.cam, fresh = false;
    if (emp) {
      if (!validEmp(emp)) return fail(400, `Kamera ID «${emp.slice(0, 40)}» qurilmaga mos emas (faqat lotin harf/raqam, 32 belgigacha) — kartada tuzating.`);
      const o = await camOwner(emp, refType, refId);
      if (o.error) return fail(500, 'Baza xatosi. Qayta urinib ko‘ring.');
      if (o.who) return fail(409, `Kamera ID ${emp} boshqa kartada ham bor (${o.who}) — avval takrorni tuzating.`);
    } else {
      const nf = await nextFree(); if (nf.error) return dbErr(nf.error);
      emp = nf.no; fresh = true;
    }
    const ins = await insertJob({ op: 'upsert', refType, refId, employeeNo: emp, name: name.slice(0, 120), photo, fresh, createdBy: c.actor });
    if (ins.error) return dbErr(ins.error);
    log(`navbat: upsert ${refType}:${refId} -> ${emp}${fresh ? ' (yangi raqam)' : ''} (${c.actor})`);
    if (mode === 'agent') return { ok: true, queued: true, jobId: ins.job.id, employeeNo: emp, fresh };
    const r = await runNow(ins.job);
    if (!r.res.ok) return fail(502, r.res.error || 'Qurilma rad etdi.', { code: r.res.code, employeeNo: r.job.employeeNo });
    return { ok: true, done: true, employeeNo: r.job.employeeNo, fresh: !!r.job.fresh, created: !!r.res.created,
      cameraIdSet: !!(r.fin && r.fin.cameraIdSet), cameraIdConflict: !!(r.fin && r.fin.cameraIdConflict) };
  }

  // ---------- Qurilmadan o'chirish ----------
  async function remove(body) {
    const c = await caller(body); if (c.err) return c.err;
    if (mode === 'off') return fail(400, 'Face ID qurilmasi serverga hali ulanmagan (config.json → hik.device yoki hik.agentSecret).');
    if (mode === 'direct' && !dev) return fail(500, 'Qurilma sozlamasi xato (config.json → hik.device) — server jurnalini tekshiring.');
    const refType = String(body.refType || ''), refId = String(body.refId || '');
    const P = await person(refType, refId); if (P.err) return P.err;
    if (!P.cam) return fail(400, 'Kartada Kamera ID yo‘q — qurilmada qaysi odam ekanini bilib bo‘lmaydi.');
    if (!validEmp(P.cam)) return fail(400, `Kamera ID «${P.cam.slice(0, 40)}» qurilmaga mos emas.`);
    const o = await camOwner(P.cam, refType, refId);
    if (o.error) return fail(500, 'Baza xatosi. Qayta urinib ko‘ring.');
    if (o.who) return fail(409, `Kamera ID ${P.cam} boshqa kartada ham bor (${o.who}) — o‘chirilsa u ham davomatdan chiqadi. Avval takrorni tuzating.`);
    const oj = await openJob(refType, refId); if (oj.error) return dbErr(oj.error);
    if (oj.live) return fail(409, 'Bu xodim uchun vazifa navbatda turibdi — natijasini kuting.');
    const ins = await insertJob({ op: 'delete', refType, refId, employeeNo: P.cam, name: String(P.p.name || '').slice(0, 120), photo: null, fresh: false, createdBy: c.actor });
    if (ins.error) return dbErr(ins.error);
    log(`navbat: delete ${refType}:${refId} (${P.cam}) (${c.actor})`);
    if (mode === 'agent') return { ok: true, queued: true, jobId: ins.job.id, employeeNo: P.cam };
    const r = await runNow(ins.job);
    if (!r.res.ok) return fail(502, r.res.error || 'Qurilma rad etdi.', { code: r.res.code, employeeNo: P.cam });
    return { ok: true, done: true, employeeNo: P.cam };
  }

  // ---------- Agent ----------
  function agentAuth(body) {
    if (mode !== 'agent') return fail(404, 'not found');
    if (!tseq(String((body && body.agentKey) || ''), String(cfg.agentSecret).trim())) return fail(401, 'agent kaliti noto‘g‘ri');
    if (agentIps.size && !agentIps.has(String(body._ip || ''))) return fail(403, 'bu IP’dan ruxsat yo‘q');
    return null;
  }
  async function agentNext(body) {
    const bad = agentAuth(body); if (bad) return bad;
    agent.lastSeenAt = iso();
    const h = body && body.health;
    if (h && typeof h === 'object') agent.health = { ok: !!h.ok, model: String(h.model || '').slice(0, 60), error: h.ok ? '' : String(h.error || '').slice(0, 160), at: iso() };
    if (body && body.peek) return { ok: true, job: null, peek: true };   // agent --check: faqat ulanishni tekshirish, vazifa olinmaydi
    const r = await E.claimNext(sb, nowMs());
    if (r.error) return fail(500, 'db');
    if (!r.job) return { ok: true, job: null };
    const j = r.job;
    return { ok: true, job: { id: j.id, op: j.op, employeeNo: j.employeeNo, name: j.name, fresh: !!j.fresh, photo: j.photo || null } };
  }
  async function agentDone(body) {
    const bad = agentAuth(body); if (bad) return bad;
    agent.lastSeenAt = iso();
    const id = String((body && body.jobId) || '');
    const res = (body && body.result && typeof body.result === 'object') ? body.result : { ok: false, error: 'natija yo‘q' };
    const { data, error } = await sb.from(E.TABLE).select(E.COLS + ',photo').eq('id', id).limit(1);
    if (error) return fail(500, 'db');
    const job = data && data[0];
    if (!job) return fail(404, 'vazifa topilmadi');
    if (job.status !== 'running') return { ok: true, ignored: true };   // kechikkan / takror javob
    const clean = { ok: !!res.ok, code: String(res.code || '').slice(0, 60), error: String(res.error || '').slice(0, 300), created: !!res.created, deviceName: res.deviceName ? String(res.deviceName).slice(0, 64) : undefined };
    if (!clean.ok && clean.code === 'taken' && job.fresh) {
      // Qurilmada raqam band — keyingi bo'sh raqam bilan yangi vazifa (rasm ko'chadi), 3 tagacha.
      const prev = await sb.from(E.TABLE).select('id').eq('refId', String(job.refId)).eq('errorCode', 'taken').limit(5);
      if (!prev.error && (prev.data || []).length < 2) {
        const nf = await nextFreeAfter(job.employeeNo);
        if (!nf.error) await insertJob(Object.assign({}, pick(job), { employeeNo: nf.no }));
      }
    }
    const fin = await E.finishJob(sb, job, clean, iso());
    if (!fin.ok) return fail(500, 'db');
    log(`agent natija: ${job.op} ${job.refType}:${job.refId} (${job.employeeNo}) -> ${clean.ok ? 'OK' : 'xato ' + clean.code}`);
    return { ok: true };
  }

  return { status, enroll, remove, agentNext, agentDone, mode };
}

module.exports = { makeHikAdmin, ROLES, MAX_B64 };
