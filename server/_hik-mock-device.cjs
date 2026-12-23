/**
 * server/_hik-mock-device.cjs — TESTLAR uchun soxta Hikvision yuz terminali (ISAPI, digest auth). Haqiqiy qurilmaga tegmaydi.
 *   const M = await startMockDevice({ password: 'p', oldFirmware?: true, rejectFace?: 'subCode' });  M.url, M.users, M.faces, M.calls, M.close()
 */
'use strict';
const http = require('http');
const crypto = require('crypto');
const md5 = s => crypto.createHash('md5').update(s).digest('hex');

function startMockDevice(opt) {
  opt = opt || {};
  const user = opt.user || 'admin', password = opt.password || 'secret-pass', realm = 'DS-K1T341';
  const users = new Map(), faces = new Map(), calls = [];
  const nonces = new Set();
  let authFails = 0;
  const send = (res, code, obj, ctype) => { const b = typeof obj === 'string' ? obj : JSON.stringify(obj); res.writeHead(code, { 'Content-Type': ctype || 'application/json' }); res.end(b); };
  const okJ = res => send(res, 200, { statusCode: 1, statusString: 'OK', subStatusCode: 'ok' });
  const errJ = (res, code, sub, msg) => send(res, code, { statusCode: 6, statusString: 'Invalid Content', subStatusCode: sub, errorMsg: msg || sub });

  function checkAuth(req) {
    const h = String(req.headers.authorization || '');
    if (!h.startsWith('Digest ')) return false;
    const p = {}; h.slice(7).replace(/(\w+)=(?:"([^"]*)"|([^,\s]*))/g, (_, k, a, b) => { p[k] = a != null ? a : b; });
    if (!nonces.has(p.nonce) || p.username !== user) return false;
    const ha1 = md5(`${user}:${realm}:${password}`), ha2 = md5(`${req.method}:${p.uri}`);
    const exp = p.qop ? md5(`${ha1}:${p.nonce}:${p.nc}:${p.cnonce}:${p.qop}:${ha2}`) : md5(`${ha1}:${p.nonce}:${ha2}`);
    return exp === p.response && p.uri === req.url;
  }

  const server = http.createServer((req, res) => {
    const chunks = [];
    req.on('data', c => chunks.push(c));
    req.on('end', () => {
      const body = Buffer.concat(chunks);
      if (!checkAuth(req)) {
        if (req.headers.authorization) authFails++;
        const nonce = crypto.randomBytes(12).toString('hex'); nonces.add(nonce);
        res.writeHead(401, { 'WWW-Authenticate': `Digest qop="auth", realm="${realm}", nonce="${nonce}", stale="FALSE"` });
        return res.end();
      }
      const path = req.url.split('?')[0];
      calls.push({ method: req.method, path, url: req.url, bodyLen: body.length });
      let j = null; if (/json/.test(String(req.headers['content-type'] || ''))) { try { j = JSON.parse(body.toString('utf8')); } catch (_) {} }
      if (req.method === 'GET' && path === '/ISAPI/System/deviceInfo')
        return send(res, 200, '<?xml version="1.0"?><DeviceInfo><deviceName>Mock</deviceName><model>DS-K1T341AM</model><serialNumber>MOCK1</serialNumber></DeviceInfo>', 'application/xml');
      if (req.method === 'POST' && path === '/ISAPI/AccessControl/UserInfo/Search') {
        const want = (((j || {}).UserInfoSearchCond || {}).EmployeeNoList || []).map(x => String(x.employeeNo));
        const list = want.filter(e => users.has(e)).map(e => Object.assign({}, users.get(e), { numOfFace: faces.has(e) ? 1 : 0 }));
        return send(res, 200, { UserInfoSearch: { searchID: 'x', responseStatusStrg: list.length ? 'OK' : 'NO MATCH', numOfMatches: list.length, totalMatches: list.length, UserInfo: list.length ? list : undefined } });
      }
      if (req.method === 'POST' && path === '/ISAPI/AccessControl/UserInfo/Record') {
        const u = (j || {}).UserInfo || {};
        if (users.has(String(u.employeeNo))) return errJ(res, 400, 'employeeNoAlreadyExist');
        users.set(String(u.employeeNo), { employeeNo: String(u.employeeNo), name: u.name }); return okJ(res);
      }
      if (req.method === 'PUT' && path === '/ISAPI/AccessControl/UserInfo/Modify') {
        const u = (j || {}).UserInfo || {};
        if (!users.has(String(u.employeeNo))) return errJ(res, 400, 'employeeNoNotExist');
        users.set(String(u.employeeNo), { employeeNo: String(u.employeeNo), name: u.name }); return okJ(res);
      }
      if (req.method === 'PUT' && (path === '/ISAPI/AccessControl/UserInfo/Delete' || path === '/ISAPI/AccessControl/UserInfoDetail/Delete')) {
        if (opt.oldFirmware === false && path.endsWith('UserInfo/Delete')) return errJ(res, 400, 'notSupport');
        const list = path.endsWith('UserInfo/Delete') ? (((j || {}).UserInfoDelCond || {}).EmployeeNoList || []) : (((j || {}).UserInfoDetail || {}).EmployeeNoList || []);
        let missing = false;
        for (const x of list) { const e = String(x.employeeNo); if (!users.delete(e)) missing = true; faces.delete(e); }
        if (missing && opt.strictDelete) return errJ(res, 400, 'employeeNoNotExist');
        return okJ(res);
      }
      if (req.method === 'PUT' && path === '/ISAPI/Intelligent/FDLib/FDSearch/Delete') {
        for (const x of ((j || {}).FPID || [])) faces.delete(String(x.value));
        return okJ(res);
      }
      if (req.method === 'POST' && path === '/ISAPI/Intelligent/FDLib/FaceDataRecord') {
        const s = body.toString('latin1');
        const m = s.match(/name="FaceDataRecord"[\s\S]*?\r\n\r\n(\{[^\r]*\})\r\n/);
        const meta = m ? JSON.parse(m[1]) : {};
        const imgStart = s.indexOf('\r\n\r\n', s.indexOf('name="FaceImage"')) + 4;
        const img = body.slice(imgStart, body.lastIndexOf(Buffer.from('\r\n--')));
        if (opt.rejectFace) return errJ(res, 400, opt.rejectFace);
        if (!users.has(String(meta.FPID))) return errJ(res, 400, 'employeeNoNotExist');
        if (!(img[0] === 0xFF && img[1] === 0xD8)) return errJ(res, 400, 'badJpeg');
        faces.set(String(meta.FPID), { bytes: img.length, lib: meta.faceLibType, fdid: meta.FDID }); return okJ(res);
      }
      return errJ(res, 404, 'notSupport');
    });
  });
  return new Promise(resolve => server.listen(0, '127.0.0.1', () => {
    const port = server.address().port;
    resolve({ url: `http://127.0.0.1:${port}`, users, faces, calls, get authFails() { return authFails; }, close: () => new Promise(r => server.close(r)) });
  }));
}

// Test uchun haqiqiyga o'xshash JPEG (SOI + to'ldiruvchi + EOI).
function fakeJpeg(size) { const b = Buffer.alloc(size || 12000, 0x55); b[0] = 0xFF; b[1] = 0xD8; b[2] = 0xFF; b[3] = 0xE0; b[size - 2 || 11998] = 0xFF; b[(size || 12000) - 1] = 0xD9; return b; }

module.exports = { startMockDevice, fakeJpeg };
