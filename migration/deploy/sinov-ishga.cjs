// migration/deploy/sinov-ishga.cjs — yangi server kodini JONLI xizmatga tegmasdan sinab ko'rish (deploy.sh 2/7, node -r bilan ulanadi):
//     node -r ./sinov-ishga.cjs auth/index.cjs        → 0 — ishga tushdi va /health javob berdi; boshqa kod — yangi versiya ishga tushmaydi
//   Xizmat haqiqiy config.json bilan ishga tushadi, lekin hech narsaga ta'sir qila olmaydi:
//     * standart port o'rniga 127.0.0.1 dagi bo'sh port;
//     * tashqariga birorta ulanish yo'q (baza, SMS, Telegram, to'lov tizimi — ulanish darhol rad etiladi), yangi jarayon ham ochilmaydi;
//     * faylga yozish yo'q;
//     * /health javob bergan zahoti jarayon tugaydi (taymerlar ishlashga ulgurmaydi).
'use strict';
const net = require('net'), http = require('http'), fs = require('fs'), cp = require('child_process'), dgram = require('dgram');
const LIMIT = Number(process.env.IQROR_SINOV_MS) || 15000;
const deny = what => Object.assign(new Error('sinov: ' + what + ' taqiqlangan'), { code: 'ECONNREFUSED' });
let own = 0;
const connect = net.Socket.prototype.connect;
net.Socket.prototype.connect = function (...a) {
  const o = Array.isArray(a[0]) ? a[0][0] : a[0], port = Number(o && typeof o === 'object' ? o.port : o);
  if (own && port === own) return connect.apply(this, a);
  process.nextTick(() => this.destroy(deny('tashqi ulanish')));
  return this;
};
dgram.Socket.prototype.send = function () { const f = arguments[arguments.length - 1]; if (typeof f === 'function') process.nextTick(f, deny('tashqi ulanish')); };
for (const k of ['spawn', 'exec', 'execFile', 'fork', 'spawnSync', 'execSync', 'execFileSync']) cp[k] = () => { throw deny('yangi jarayon'); };
for (const k of ['writeFile', 'appendFile', 'mkdir', 'rename', 'unlink', 'rm', 'truncate', 'copyFile', 'chmod', 'chown']) {
  if (fs[k + 'Sync']) fs[k + 'Sync'] = () => { throw deny('faylga yozish'); };
  if (fs.promises[k]) fs.promises[k] = async () => { throw deny('faylga yozish'); };
  if (fs[k]) fs[k] = (...a) => { const f = a[a.length - 1]; if (typeof f === 'function') process.nextTick(f, deny('faylga yozish')); };
}
const done = (code, msg) => { console.log('SINOV: ' + msg); process.exit(code); };
const listen = net.Server.prototype.listen;
net.Server.prototype.listen = function (...a) {
  const cb = a.find(x => typeof x === 'function');
  return listen.call(this, 0, '127.0.0.1', () => {
    own = this.address().port;
    if (cb) cb.call(this);
    http.get({ host: '127.0.0.1', port: own, path: '/health', timeout: 5000 }, r => { r.resume(); done(r.statusCode === 200 ? 0 : 1, '/health → ' + r.statusCode); })
      .on('timeout', () => done(1, '/health javob bermadi')).on('error', e => done(1, '/health: ' + (e.code || e.message)));
  });
};
setTimeout(() => done(1, `${LIMIT / 1000} s ichida ishga tushmadi (port ochilmadi)`), LIMIT);
