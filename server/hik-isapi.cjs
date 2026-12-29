/**
 * server/hik-isapi.cjs — Hikvision yuz terminali (DS-K1T… seriyasi) bilan ISAPI orqali gaplashish: xodimni QO'SHISH / YANGILASH,
 *   yuz rasmini YUKLASH va qurilmadan O'CHIRISH. Tarmoq: HTTP(S) + Digest auth (qurilma login/paroli).
 * -------------------------------------------------------------------
 *   const { makeIsapi } = require('../server/hik-isapi.cjs');
 *   const dev = makeIsapi({ url:'http://192.168.1.64', user:'admin', password:'…', timeoutMs:15000 });
 *   await dev.info();                          -> { ok, model, serial, firmware }
 *   await dev.findUser('17');                  -> { ok, found, user? }
 *   await dev.upsertUser({ employeeNo:'17', name:'Ali Valiyev' }, { fresh })  -> { ok, created }
 *   await dev.setFace('17', jpegBuffer);       -> { ok }
 *   await dev.deleteUser('17');                -> { ok }
 *   Xato: { ok:false, code, error } — `error` o'zbekcha, foydalanuvchiga ko'rsatsa bo'ladi; `code` — qurilma subStatusCode yoki
 *   'auth' | 'network' | 'timeout' | 'taken' | 'bad_id' | 'http_<n>'.
 *
 * MAXFIYLIK: parol, Authorization sarlavhasi va yuz rasmi HECH QAYERGA (log, xato matni, javob) yozilmaydi.
 * Qurilma noto'g'ri parol bilan bir necha marta urinilsa IP'ni ~30 daqiqaga bloklaydi — shuning uchun 401 kelsa QAYTA URINILMAYDI.
 */
'use strict';
const http = require('http');
const https = require('https');
const crypto = require('crypto');

const FDID = '1', FD_TYPE = 'blackFD';
const EMP_RE = /^[A-Za-z0-9]{1,32}$/;
const MAX_FACE = 200 * 1024;   // Hikvision: yuz rasmi JPEG, ≤200 KB

// Qurilmada ko'rinadigan ism: 32 belgigacha, o'zbekcha tutuq belgilari oddiy ' ga.
function deviceName(s) {
  const t = String(s == null ? '' : s).replace(/[\u2018\u2019\u02BB\u02BC`´]/g, "'").replace(/\s+/g, ' ').trim();
  return Array.from(t).slice(0, 32).join('');
}
const validEmp = v => EMP_RE.test(String(v == null ? '' : v));

function parseAuthHeader(h) {
  const list = Array.isArray(h) ? h : [h];
  for (const one of list) {
    const s = String(one || '');
    if (!/^\s*digest\s/i.test(s)) continue;
    const out = {}; const re = /(\w+)=(?:"([^"]*)"|([^,\s]*))/g; let m;
    while ((m = re.exec(s.replace(/^\s*digest\s+/i, '')))) out[m[1].toLowerCase()] = m[2] != null ? m[2] : m[3];
    return out;
  }
  return null;
}
function digestHeader(ch, { method, uri, user, password, cnonce, nc }) {
  const alg = String(ch.algorithm || 'MD5').toUpperCase();
  const hf = alg.startsWith('SHA-256') ? 'sha256' : 'md5';
  const H = s => crypto.createHash(hf).update(s).digest('hex');
  const qop = ch.qop ? (String(ch.qop).split(',').map(x => x.trim()).includes('auth') ? 'auth' : null) : null;
  let ha1 = H(`${user}:${ch.realm}:${password}`);
  if (/-SESS$/.test(alg)) ha1 = H(`${ha1}:${ch.nonce}:${cnonce}`);
  const ha2 = H(`${method}:${uri}`);
  const response = qop ? H(`${ha1}:${ch.nonce}:${nc}:${cnonce}:${qop}:${ha2}`) : H(`${ha1}:${ch.nonce}:${ha2}`);
  const q = v => String(v).replace(/"/g, '');
  let hdr = `Digest username="${q(user)}", realm="${q(ch.realm)}", nonce="${q(ch.nonce)}", uri="${q(uri)}", response="${response}"`;
  if (ch.algorithm) hdr += `, algorithm=${ch.algorithm}`;
  if (ch.opaque != null) hdr += `, opaque="${q(ch.opaque)}"`;
  if (qop) hdr += `, qop=${qop}, nc=${nc}, cnonce="${cnonce}"`;
  return hdr;
}

// ISAPI javobidagi holat: JSON ResponseStatus yoki XML <ResponseStatus>.
function parseStatus(text) {
  const s = String(text || '');
  try {
    const j = JSON.parse(s);
    const r = (j && (j.ResponseStatus || j.responseStatus)) || j || {};
    return { json: j, statusCode: Number(r.statusCode != null ? r.statusCode : NaN), sub: String(r.subStatusCode || ''), msg: String(r.errorMsg || r.statusString || '') };
  } catch (_) {}
  const g = t => { const m = s.match(new RegExp('<' + t + '>([^<]*)</' + t + '>')); return m ? m[1] : ''; };
  return { json: null, statusCode: Number(g('statusCode') || NaN), sub: g('subStatusCode'), msg: g('statusString') };
}

// Qurilma xatosini o'zbekchaga (foydalanuvchi uchun). Kod saqlanadi — diagnostika uchun.
function explain(sub, msg, httpStatus) {
  const k = String(sub || '').toLowerCase(), m = String(msg || '').toLowerCase();
  if (/userisfull|deviceuserfull|libraryfull|fdlibfull|full/.test(k)) return 'Qurilma xotirasi to‘lgan — keraksiz (ishdan ketgan) odamlarni qurilmadan o‘chiring.';
  if (/employeeno.*exist|alreadyexist.*employee/.test(k)) return 'Bu ID qurilmada boshqa odamga berilgan.';
  if (/(face|pic|picture|image|model|modeling|feature)/.test(k + ' ' + m) && /(fail|quality|small|large|invalid|error|noface|detect|bad|size|format)/.test(k + ' ' + m))
    return 'Qurilma rasmdagi yuzni qabul qilmadi: yuz to‘g‘riga qaragan, aniq va yorug‘ bo‘lsin, ko‘zoynak/niqobsiz, bitta odam (JPEG).';
  if (/notsupport|invalidoperation|methodnotallowed/.test(k)) return 'Qurilma bu amalni qo‘llab-quvvatlamaydi (model yoki proshivka eski bo‘lishi mumkin).';
  if (/badjson|badxml|badparameter|invalidcontent|badurl/.test(k)) return 'Qurilma so‘rovni rad etdi (format mos kelmadi).';
  if (httpStatus === 403) return 'Qurilma bu foydalanuvchiga ruxsat bermadi (qurilmada administrator login kerak).';
  return 'Qurilma xato qaytardi' + (sub ? ` (${String(sub).slice(0, 60)})` : httpStatus ? ` (HTTP ${httpStatus})` : '') + '.';
}

function makeIsapi(cfg) {
  cfg = cfg || {};
  const base = new URL(String(cfg.url || ''));
  if (!/^https?:$/.test(base.protocol)) throw new Error('hik qurilma manzili http:// yoki https:// bilan boshlanishi kerak');
  const user = String(cfg.user || 'admin'), password = String(cfg.password || '');
  const timeoutMs = Number(cfg.timeoutMs || 15000);
  const transport = cfg.request || ((base.protocol === 'https:') ? https.request : http.request);
  const tlsOpt = base.protocol === 'https:' ? { rejectUnauthorized: cfg.tlsInsecure === true ? false : true } : {};
  let ncSeq = 0;

  function once(method, path, body, ctype, auth) {
    return new Promise(resolve => {
      const headers = { 'Accept': 'application/json, text/xml;q=0.9, */*;q=0.5' };
      if (body) { headers['Content-Type'] = ctype; headers['Content-Length'] = body.length; }
      if (auth) headers['Authorization'] = auth;
      let done = false; const fin = v => { if (!done) { done = true; resolve(v); } };
      const req = transport({ protocol: base.protocol, hostname: base.hostname, port: base.port || undefined, method, path, headers, ...tlsOpt }, res => {
        const chunks = []; let len = 0;
        res.on('data', c => { len += c.length; if (len <= 2e6) chunks.push(c); });
        res.on('end', () => fin({ status: res.statusCode, headers: res.headers, text: Buffer.concat(chunks).toString('utf8') }));
        res.on('error', () => fin({ netError: 'network' }));
      });
      req.setTimeout(timeoutMs, () => { try { req.destroy(); } catch (_) {} fin({ netError: 'timeout' }); });
      req.on('error', () => fin({ netError: 'network' }));
      if (body) req.write(body);
      req.end();
    });
  }

  async function call(method, path, body, ctype) {
    const uri = (base.pathname.replace(/\/+$/, '') || '') + path;
    let r = await once(method, uri, body, ctype, null);
    if (r.status === 401) {
      const ch = parseAuthHeader(r.headers && r.headers['www-authenticate']);
      let auth;
      if (ch && ch.nonce) auth = digestHeader(ch, { method, uri, user, password, cnonce: crypto.randomBytes(8).toString('hex'), nc: String(++ncSeq).padStart(8, '0') });
      // Digest taklif qilinmasa — Basic faqat sertifikati tekshirilgan https'da: http'da parol tarmoqda ochiq ketardi.
      else if (base.protocol !== 'https:' || cfg.tlsInsecure === true) return { ok: false, code: 'auth_insecure', error: 'Qurilma himoyalangan (Digest) kirishni taklif qilmadi — parol yuborilmadi. Qurilma manzilini va undagi «Digest» autentifikatsiya sozlamasini tekshiring.' };
      else auth = 'Basic ' + Buffer.from(`${user}:${password}`).toString('base64');
      r = await once(method, uri, body, ctype, auth);
      if (r.status === 401) return { ok: false, code: 'auth', error: 'Qurilma login yoki paroli noto‘g‘ri (sozlamani tekshiring; ko‘p xato urinishda qurilma vaqtincha bloklaydi).' };
    }
    if (r.netError) return { ok: false, code: r.netError, error: r.netError === 'timeout' ? 'Qurilma javob bermadi (vaqt tugadi) — qurilma yoqilgan va tarmoqda ekanini tekshiring.' : 'Qurilmaga ulanib bo‘lmadi — manzil (IP/port) va tarmoqni tekshiring.' };
    const st = parseStatus(r.text);
    const okHttp = r.status >= 200 && r.status < 300;
    const okIsapi = isNaN(st.statusCode) ? okHttp : st.statusCode === 1;
    if (okHttp && okIsapi) return { ok: true, status: r.status, json: st.json, text: r.text };
    return { ok: false, status: r.status, code: st.sub || ('http_' + r.status), error: explain(st.sub, st.msg, r.status), json: st.json };
  }
  const json = (method, path, obj) => call(method, path, Buffer.from(JSON.stringify(obj)), 'application/json');

  async function info() {
    const r = await call('GET', '/ISAPI/System/deviceInfo', null, null);
    if (!r.ok) return r;
    const g = t => { const m = String(r.text || '').match(new RegExp('<' + t + '>([^<]*)</' + t + '>')); return m ? m[1] : ''; };
    const j = (r.json && r.json.DeviceInfo) || {};
    return { ok: true, model: j.model || g('model'), serial: j.serialNumber || g('serialNumber'), firmware: j.firmwareVersion || g('firmwareVersion'), name: j.deviceName || g('deviceName') };
  }

  async function findUser(emp) {
    if (!validEmp(emp)) return { ok: false, code: 'bad_id', error: 'Kamera ID faqat lotin harf/raqamdan iborat bo‘lishi kerak (32 belgigacha).' };
    const r = await json('POST', '/ISAPI/AccessControl/UserInfo/Search?format=json',
      { UserInfoSearchCond: { searchID: crypto.randomBytes(6).toString('hex'), searchResultPosition: 0, maxResults: 1, EmployeeNoList: [{ employeeNo: String(emp) }] } });
    if (!r.ok) return r;
    const s = (r.json && r.json.UserInfoSearch) || {};
    const list = Array.isArray(s.UserInfo) ? s.UserInfo : [];
    const u = list.find(x => String(x.employeeNo) === String(emp));
    return { ok: true, found: !!u, user: u ? { employeeNo: String(u.employeeNo), name: String(u.name || ''), faces: Number(u.numOfFace || 0) } : null };
  }

  function userBody(emp, name) {
    return { UserInfo: { employeeNo: String(emp), name: deviceName(name) || String(emp), userType: 'normal',
      Valid: { enable: true, beginTime: '2020-01-01T00:00:00', endTime: '2037-12-31T23:59:59', timeType: 'local' },
      doorRight: '1', RightPlan: [{ doorNo: 1, planTemplateNo: '1' }] } };
  }
  // fresh=true: ID sayt tomonidan YANGI berilgan — qurilmada shu ID bilan boshqa odam bo'lsa, uning ustiga yozilmaydi.
  async function upsertUser({ employeeNo, name }, opts) {
    opts = opts || {};
    const f = await findUser(employeeNo);
    if (!f.ok) return f;
    if (f.found) {
      // Shu ID'da AYNAN shu ism — oldingi urinishda (javobi yetib kelmay qolgan) biz yaratgan yozuv: davom etamiz.
      if (opts.fresh && deviceName(f.user.name) !== (deviceName(name) || String(employeeNo))) return { ok: false, code: 'taken', error: `Kamera ID ${employeeNo} qurilmada boshqa odamda band («${deviceName(f.user.name)}»).`, deviceName: f.user.name };
      const r = await json('PUT', '/ISAPI/AccessControl/UserInfo/Modify?format=json', userBody(employeeNo, name));
      return r.ok ? { ok: true, created: false } : r;
    }
    const r = await json('POST', '/ISAPI/AccessControl/UserInfo/Record?format=json', userBody(employeeNo, name));
    return r.ok ? { ok: true, created: true } : r;
  }

  async function deleteFace(emp) {
    return json('PUT', `/ISAPI/Intelligent/FDLib/FDSearch/Delete?format=json&FDID=${FDID}&faceLibType=${FD_TYPE}`, { FPID: [{ value: String(emp) }] });
  }
  async function setFace(emp, jpeg) {
    if (!validEmp(emp)) return { ok: false, code: 'bad_id', error: 'Kamera ID noto‘g‘ri.' };
    if (!Buffer.isBuffer(jpeg) || jpeg.length < 2000) return { ok: false, code: 'bad_photo', error: 'Yuz rasmi juda kichik yoki yo‘q.' };
    if (jpeg.length > MAX_FACE) return { ok: false, code: 'bad_photo', error: 'Yuz rasmi 200 KB dan katta.' };
    if (!(jpeg[0] === 0xFF && jpeg[1] === 0xD8)) return { ok: false, code: 'bad_photo', error: 'Yuz rasmi JPEG bo‘lishi kerak.' };
    await deleteFace(emp);   // eski yuz bo'lsa — almashtiramiz (yo'q bo'lsa qurilma xato beradi — e'tiborsiz)
    const boundary = '----iqror' + crypto.randomBytes(10).toString('hex');
    const meta = JSON.stringify({ faceLibType: FD_TYPE, FDID, FPID: String(emp) });
    const body = Buffer.concat([
      Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="FaceDataRecord"\r\nContent-Type: application/json\r\nContent-Length: ${Buffer.byteLength(meta)}\r\n\r\n${meta}\r\n`),
      Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="FaceImage"; filename="face.jpg"\r\nContent-Type: image/jpeg\r\nContent-Length: ${jpeg.length}\r\n\r\n`),
      jpeg, Buffer.from(`\r\n--${boundary}--\r\n`)]);
    const r = await call('POST', '/ISAPI/Intelligent/FDLib/FaceDataRecord?format=json', body, 'multipart/form-data; boundary=' + boundary);
    return r.ok ? { ok: true } : r;
  }

  async function deleteUser(emp) {
    if (!validEmp(emp)) return { ok: false, code: 'bad_id', error: 'Kamera ID noto‘g‘ri.' };
    let r = await json('PUT', '/ISAPI/AccessControl/UserInfo/Delete?format=json', { UserInfoDelCond: { EmployeeNoList: [{ employeeNo: String(emp) }] } });
    if (!r.ok && /notsupport|invalidoperation|http_404|http_405/i.test(String(r.code || '')))   // yangi proshivka: UserInfoDetail/Delete
      r = await json('PUT', '/ISAPI/AccessControl/UserInfoDetail/Delete?format=json', { UserInfoDetail: { mode: 'byEmployeeNo', EmployeeNoList: [{ employeeNo: String(emp) }] } });
    if (!r.ok) {
      // Ba'zi proshivkalar yo'q odamni o'chirishda xato qaytaradi — qurilmada umuman yo'q bo'lsa, maqsadga erishilgan.
      const g = await findUser(emp);
      return g.ok && !g.found ? { ok: true, absent: true } : r;
    }
    const f = await findUser(emp);   // haqiqatan o'chdimi
    if (f.ok && f.found) return { ok: false, code: 'still_there', error: 'Qurilma o‘chirishni qabul qildi, lekin odam hali ro‘yxatda — birozdan so‘ng qayta tekshiring.' };
    return { ok: true };
  }

  return { info, findUser, upsertUser, setFace, deleteUser, deleteFace };
}

module.exports = { makeIsapi, deviceName, validEmp, parseAuthHeader, digestHeader, parseStatus, explain, MAX_FACE, FDID, FD_TYPE };
