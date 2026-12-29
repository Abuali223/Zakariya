// server/hik-isapi.test.cjs — Face ID qurilmasi bilan aloqa moduli (hik-isapi.cjs) + vazifa bajaruvchi (hik-enroll.runJob).
//   SOXTA qurilmada (_hik-mock-device.cjs, digest auth) — haqiqiy qurilmaga tegmaydi.  node server/hik-isapi.test.cjs
'use strict';
const { makeIsapi, deviceName, validEmp } = require('./hik-isapi.cjs');
const { runJob } = require('./hik-enroll.cjs');
const { startMockDevice, fakeJpeg } = require('./_hik-mock-device.cjs');
let pass = 0, failN = 0;
const ok = (name, cond) => { if (cond) pass++; else { failN++; console.log('❌', name); } };

(async () => {
  ok('validEmp raqam', validEmp('1024') && validEmp('A12') && !validEmp('') && !validEmp('12 3') && !validEmp('x'.repeat(33)) && !validEmp("12'"));
  ok('deviceName 32 belgi, apostrof', deviceName("O‘tkir G‘ofurov ") === "O'tkir G'ofurov" && deviceName('x'.repeat(50)).length === 32);

  const M = await startMockDevice({ password: 'pw-123' });
  const dev = makeIsapi({ url: M.url, user: 'admin', password: 'pw-123', timeoutMs: 3000 });
  const i = await dev.info();
  ok('info: model (XML)', i.ok && i.model === 'DS-K1T341AM');

  let r = await dev.upsertUser({ employeeNo: '101', name: 'Ali Valiyev' }, { fresh: true });
  ok('yangi foydalanuvchi yaratildi', r.ok && r.created === true && M.users.get('101').name === 'Ali Valiyev');
  r = await dev.upsertUser({ employeeNo: '101', name: 'Boshqa' }, { fresh: true });
  ok('fresh: band ID ustiga yozilmaydi', !r.ok && r.code === 'taken' && r.deviceName === 'Ali Valiyev' && M.users.get('101').name === 'Ali Valiyev');
  r = await dev.upsertUser({ employeeNo: '101', name: 'Ali Valiyev' }, { fresh: true });
  ok('fresh: shu ID va AYNAN shu ism (oldingi urinish) — davom etadi', r.ok && r.created === false);
  r = await dev.upsertUser({ employeeNo: '101', name: 'Ali Valiyev (yangi)' }, {});
  ok('mavjud ID — ism yangilanadi', r.ok && r.created === false && M.users.get('101').name === 'Ali Valiyev (yangi)');

  r = await dev.setFace('101', fakeJpeg(15000));
  ok('yuz yozildi (multipart, blackFD, FDID 1)', r.ok && M.faces.get('101') && M.faces.get('101').bytes === 15000 && M.faces.get('101').lib === 'blackFD' && String(M.faces.get('101').fdid) === '1');
  ok('yuz: JPEG emas — rad', (await dev.setFace('101', Buffer.alloc(5000, 1))).code === 'bad_photo');
  ok('yuz: 200 KB dan katta — rad', (await dev.setFace('101', fakeJpeg(210 * 1024))).code === 'bad_photo');
  ok('yuz: juda kichik — rad', (await dev.setFace('101', fakeJpeg(500))).code === 'bad_photo');

  const f = await dev.findUser('101');
  ok('findUser: yuz soni', f.ok && f.found && f.user.faces === 1);

  r = await dev.deleteUser('101');
  ok('o‘chirish: foydalanuvchi va yuz ketdi', r.ok && !M.users.has('101') && !M.faces.has('101'));
  r = await dev.deleteUser('101');
  ok('yo‘q odamni o‘chirish — xato emas', r.ok);
  ok('noto‘g‘ri ID — so‘rov yuborilmaydi', (await dev.deleteUser('1 2')).code === 'bad_id');

  // runJob: yuz rad etilsa yangi yaratilgan (yuzsiz) foydalanuvchi qurilmada qolmaydi
  const M2 = await startMockDevice({ password: 'pw', rejectFace: 'faceQualityLow' });
  const dev2 = makeIsapi({ url: M2.url, user: 'admin', password: 'pw', timeoutMs: 3000 });
  r = await runJob(dev2, { op: 'upsert', employeeNo: '7', name: 'Test', fresh: true, photo: fakeJpeg(9000).toString('base64') });
  ok('runJob: yuz rad — foydalanuvchi qaytarib o‘chirildi', !r.ok && r.code === 'faceQualityLow' && !M2.users.has('7') && /sifat|yuz/i.test(r.error));
  M2.users.set('8', { employeeNo: '8', name: 'Eski' });
  r = await runJob(dev2, { op: 'upsert', employeeNo: '8', name: 'Eski', fresh: false, photo: fakeJpeg(9000).toString('base64') });
  ok('runJob: mavjud odam yuzi rad — odam o‘chirilmaydi', !r.ok && M2.users.has('8'));
  r = await runJob(dev, { op: 'upsert', employeeNo: '55', name: 'Zuhra', fresh: true, photo: fakeJpeg(9000).toString('base64') });
  ok('runJob: qo‘shish + yuz', r.ok && r.created && M.users.has('55') && M.faces.has('55'));
  r = await runJob(dev, { op: 'delete', employeeNo: '55' });
  ok('runJob: o‘chirish', r.ok && !M.users.has('55'));

  // Yangi proshivka: UserInfo/Delete yo'q → UserInfoDetail/Delete
  const M3 = await startMockDevice({ password: 'pw', oldFirmware: false });
  const dev3 = makeIsapi({ url: M3.url, user: 'admin', password: 'pw', timeoutMs: 3000 });
  M3.users.set('9', { employeeNo: '9', name: 'X' });
  r = await dev3.deleteUser('9');
  ok('UserInfoDetail/Delete zaxira yo‘li', r.ok && !M3.users.has('9') && M3.calls.some(c => c.path.endsWith('UserInfoDetail/Delete')));

  // Parol xato: bitta urinish, takrorlanmaydi (qurilma IP'ni bloklamasin)
  const bad = makeIsapi({ url: M.url, user: 'admin', password: 'wrong', timeoutMs: 3000 });
  const before = M.authFails;
  r = await bad.info();
  ok('parol xato — auth, bitta urinish', !r.ok && r.code === 'auth' && M.authFails - before === 1 && !/wrong/.test(r.error));

  // Digest taklif qilmagan qurilma: parol http'da (yoki sertifikat tekshirilmasa) yuborilmaydi; tekshirilgan https'da — Basic
  for (const [url, tlsInsecure, basicOk] of [['http://192.0.2.5', false, false], ['https://192.0.2.5', true, false], ['https://qurilma.example.org', false, true]]) {
    const sentAuth = [];
    const request = (o, cb) => { sentAuth.push(o.headers.Authorization || ''); const { PassThrough } = require('stream'); const rs = new PassThrough();
      rs.statusCode = o.headers.Authorization ? 200 : 401; rs.headers = o.headers.Authorization ? {} : { 'www-authenticate': 'Basic realm="x"' }; setImmediate(() => { cb(rs); rs.end('<DeviceInfo><model>M</model></DeviceInfo>'); });
      return { setTimeout() {}, on() {}, write() {}, end() {} }; };
    r = await makeIsapi({ url, user: 'admin', password: 'maxfiy-parol', tlsInsecure, request }).info();
    const leaked = sentAuth.some(a => a.startsWith('Basic '));
    ok('Digestsiz: ' + url + (tlsInsecure ? ' (tekshirilmagan)' : ''), basicOk ? (r.ok && leaked) : (!r.ok && r.code === 'auth_insecure' && !leaked && sentAuth.length === 1 && !/maxfiy/.test(r.error)));
  }

  // Tarmoq: yopiq port
  const off = makeIsapi({ url: 'http://127.0.0.1:1', user: 'a', password: 'b', timeoutMs: 1500 });
  r = await off.info();
  ok('ulanib bo‘lmadi — network', !r.ok && r.code === 'network');
  let threw = false; try { makeIsapi({ url: 'ftp://x' }); } catch (_) { threw = true; }
  ok('noto‘g‘ri manzil — xato', threw);

  await M.close(); await M2.close(); await M3.close();
  console.log(`hik-isapi: ${pass} o‘tdi, ${failN} yiqildi`);
  process.exit(failN ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
