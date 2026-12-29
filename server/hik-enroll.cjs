/**
 * server/hik-enroll.cjs — Face ID qurilmasiga xodim qo'shish / o'chirish NAVBATI (public.hik_enroll_jobs) va uni bajaruvchi.
 * -------------------------------------------------------------------
 *   Admin panel (auth/hik-admin.cjs) navbatga vazifa qo'yadi; uni:
 *     * «to'g'ridan-to'g'ri» rejimda — auth-server o'zi darhol bajaradi (config.hik.device: server qurilmaga yeta oladi);
 *     * «agent» rejimida — maktab tarmog'idagi kichik dastur (hik-agent/agent.cjs) navbatdan olib, qurilmada bajaradi va natijani
 *       qaytaradi (server qurilmaga yeta olmaganda: qurilma maktab routeri ortida).
 *   Yuz rasmi (base64 JPEG) faqat vazifa bajarilguncha jadvalda turadi — natija (muvaffaqiyat ham, xato ham) yozilishi bilan O'CHIRILADI.
 *   Jadvalni faqat service_role o'qiydi/yozadi (migration/hik-enroll.sql).
 */
'use strict';
const crypto = require('crypto');
const { validEmp } = require('./hik-isapi.cjs');

const TABLE = 'hik_enroll_jobs';
const REF_TABLE = { staff: 'staff', teacher: 'teachers' };
const COLS = 'id,op,refType,refId,employeeNo,name,fresh,status,attempts,error,errorCode,createdBy,createdAt,updatedAt,doneAt,claimedAt,deviceName';
const STALE_MS = 3 * 60 * 1000;   // «running» shuncha vaqt javobsiz qolsa — agent uzilgan, vazifa qayta beriladi

const MAX_AGE_MS = 7 * 24 * 3600 * 1000;   // «qo'shish» vazifasi shundan eski bo'lsa bajarilmaydi (qurilma uzoq o'chiq turgan)

const newJobId = () => 'hj_' + Date.now().toString(36) + crypto.randomBytes(5).toString('hex');

// Bitta vazifani qurilmada bajarish (dev = makeIsapi(...) natijasi). Hech narsa yozmaydi — faqat natija.
async function runJob(dev, job) {
  const emp = String(job.employeeNo || '');
  if (!validEmp(emp)) return { ok: false, code: 'bad_id', error: 'Kamera ID noto‘g‘ri (faqat lotin harf/raqam, 32 belgigacha).' };
  if (job.op === 'delete') return dev.deleteUser(emp);
  if (job.op !== 'upsert') return { ok: false, code: 'bad_op', error: 'Noma’lum amal.' };
  const u = await dev.upsertUser({ employeeNo: emp, name: job.name }, { fresh: !!job.fresh });
  if (!u.ok) return u;
  if (job.photo) {
    let buf = null; try { buf = Buffer.from(String(job.photo), 'base64'); } catch (_) {}
    const f = await dev.setFace(emp, buf);
    if (!f.ok) {
      // Yangi yaratilgan (yuzsiz) foydalanuvchi qurilmada qolmasin — keyingi urinish toza boshlansin.
      if (u.created) await dev.deleteUser(emp).catch(() => {});
      return Object.assign({}, f, { userCreated: false });
    }
  }
  return { ok: true, created: !!u.created, face: !!job.photo };
}

// Natijani yozish: holat, xato; yuz rasmi o'chiriladi. Yangi berilgan Kamera ID (fresh) — faqat muvaffaqiyatda kartaga yoziladi
//   (kartada hali Kamera ID bo'lmasa). Qaytaradi { ok, cameraIdSet, cameraIdConflict }.
async function finishJob(sb, job, result, nowIso) {
  const at = nowIso || new Date().toISOString();
  const ok = !!(result && result.ok);
  const patch = { status: ok ? 'done' : 'failed', photo: null, updatedAt: at, doneAt: at,
    error: ok ? null : String((result && result.error) || 'Noma’lum xato').slice(0, 300),
    errorCode: ok ? null : String((result && result.code) || '').slice(0, 60) || null,
    deviceName: (!ok && result && result.deviceName) ? String(result.deviceName).slice(0, 64) : null };
  const { error } = await sb.from(TABLE).update(patch).eq('id', String(job.id));
  if (error) return { ok: false, error: 'db' };
  const out = { ok: true, cameraIdSet: false, cameraIdConflict: false };
  if (ok && job.op === 'upsert' && job.fresh && REF_TABLE[job.refType]) {
    const t = REF_TABLE[job.refType];
    const { data, error: e2 } = await sb.from(t).update({ cameraId: String(job.employeeNo) }).eq('id', String(job.refId)).or('cameraId.is.null,cameraId.eq.').select('id');
    if (!e2 && data && data.length) out.cameraIdSet = true;
    else out.cameraIdConflict = true;   // shu orada kartaga boshqa Kamera ID yozilgan (yoki karta o'chirilgan)
  }
  return out;
}

// «Qo'shish» vazifasi hali ham o'rinlimi: navbatda turganda xodim ishdan chiqqan yoki kartasi o'chirilgan bo'lishi mumkin. «O'chirish»
//   vazifasi har doim bajariladi. Natija: null — o'rinli; { code, error } — bajarilmaydi; { dbError } — bilib bo'lmadi.
async function staleReason(sb, j, now) {
  if (j.op !== 'upsert') return null;
  if (j.createdAt && now - Date.parse(j.createdAt) > MAX_AGE_MS) return { code: 'expired', error: 'Vazifa eskirgan (qurilma 7 kundan ko‘p ulanmagan) — kerak bo‘lsa qayta yuboring.' };
  const t = REF_TABLE[j.refType];
  if (!t) return null;
  const { data, error } = await sb.from(t).select('id,payStatus').eq('id', String(j.refId)).limit(1);
  if (error) return { dbError: true };
  if (!data || !data[0]) return { code: 'left', error: 'Xodim kartasi o‘chirilgan — qurilmaga qo‘shilmadi.' };
  if (String(data[0].payStatus || '') === 'chiqdi') return { code: 'left', error: 'Xodim «Ishdan chiqqan» — qurilmaga qo‘shilmadi.' };
  return null;
}

// Agent uchun: eng eski «pending» (yoki uzilib qolgan «running») vazifani olish. Atomar: status sharti bilan update.
async function claimNext(sb, nowMs) {
  const now = nowMs != null ? nowMs : Date.now();
  const { data, error } = await sb.from(TABLE).select(COLS + ',photo').in('status', ['pending', 'running']).order('createdAt', { ascending: true }).limit(20);
  if (error) return { error: true };
  for (const j of data || []) {
    if (j.status === 'running' && !(j.claimedAt && now - Date.parse(j.claimedAt) > STALE_MS)) continue;
    if (Number(j.attempts || 0) >= 5) {   // 5 marta uzilgan — muvaffaqiyatsiz deb yopamiz
      await finishJob(sb, j, { ok: false, code: 'agent_lost', error: 'Agent vazifani 5 marta tugatmadi — qayta yuboring.' }, new Date(now).toISOString());
      continue;
    }
    const bad = await staleReason(sb, j, now);
    if (bad && bad.dbError) return { error: true };
    if (bad) { await finishJob(sb, j, Object.assign({ ok: false }, bad), new Date(now).toISOString()); continue; }
    const at = new Date(now).toISOString();
    const { data: got, error: e2 } = await sb.from(TABLE).update({ status: 'running', claimedAt: at, updatedAt: at, attempts: Number(j.attempts || 0) + 1 })
      .eq('id', j.id).eq('status', j.status).select('id');
    if (e2) return { error: true };
    if (got && got.length) return { job: j };
  }
  return { job: null };
}

// Kartalar bo'yicha oxirgi vazifa holati (rasmsiz).
async function latestFor(sb, refs) {
  const ids = Array.from(new Set((refs || []).map(r => String(r.refId)))).slice(0, 500);
  if (!ids.length) return { map: {} };
  const { data, error } = await sb.from(TABLE).select(COLS).in('refId', ids).order('createdAt', { ascending: false }).limit(2000);
  if (error) return { error: true };
  const map = {};
  for (const j of data || []) { const k = j.refType + ':' + j.refId; if (!map[k]) map[k] = j; }
  return { map };
}

module.exports = { TABLE, REF_TABLE, COLS, STALE_MS, newJobId, runJob, finishJob, claimNext, latestFor };
