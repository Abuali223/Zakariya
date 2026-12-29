// lifecycle.test.cjs — xizmat jarayoni: SIGTERM'da boshlangan so'rov tugaydi; ushlanmagan rad xizmatni yiqitmaydi.  node lifecycle.test.cjs
'use strict';
const { spawn } = require('child_process'); const http = require('http'); const path = require('path');
let pass = 0, fail = 0; const ok = (n, c, x) => { if (c) pass++; else { fail++; console.log('  ✗ FAIL:', n, x != null ? x : ''); } };
const SRC = `const http=require('http');const {attachLifecycle}=require(${JSON.stringify(path.join(__dirname, 'lifecycle.cjs'))});
const s=http.createServer((q,r)=>{ if(q.url==='/rad'){ Promise.reject(new Error('sinov')); return setTimeout(()=>r.end('ok'),20); } if(q.url==='/x'){ setTimeout(()=>{ throw new Error('portladi'); },0); return; } setTimeout(()=>r.end('tugadi'),q.url==='/sekin'?500:0); });
attachLifecycle(s,'sinov',{graceMs:3000}); s.listen(0,'127.0.0.1',()=>console.log('PORT '+s.address().port));`;
const start = () => new Promise(res => { const p = spawn(process.execPath, ['-e', SRC], { stdio: ['ignore', 'pipe', 'pipe'] }); p.err = ''; p.stderr.on('data', d => { p.err += d; });
  p.done = new Promise(r => p.on('exit', c => r(c))); p.stdout.on('data', d => { const m = /PORT (\d+)/.exec(d); if (m) res({ p, port: m[1] }); }); });
const get = (port, u) => new Promise(res => http.get({ host: '127.0.0.1', port, path: u, agent: false }, r => { let b = ''; r.on('data', d => { b += d; }); r.on('end', () => res(b)); }).on('error', e => res('ERR ' + e.code)));
(async () => {
  const a = await start();
  ok('ushlanmagan rad — javob keldi', await get(a.port, '/rad') === 'ok');
  ok('… xizmat ishlayapti, jurnalda yozuv bor', await get(a.port, '/') === 'tugadi' && /ushlanmagan rad/.test(a.p.err), a.p.err);
  const slow = get(a.port, '/sekin'); await new Promise(r => setTimeout(r, 100)); a.p.kill('SIGTERM'); await new Promise(r => setTimeout(r, 100));
  ok('to‘xtash boshlangach yangi so‘rov olinmaydi', /^ERR/.test(await get(a.port, '/')));
  ok('SIGTERM: boshlangan so‘rov tugadi', await slow === 'tugadi');
  ok('… keyin 0 kodi bilan chiqdi', await a.p.done === 0);
  const b = await start(); get(b.port, '/x');
  ok('ushlanmagan istisno — 1 kodi bilan chiqadi (systemd qayta ko‘taradi)', await b.p.done === 1 && /portladi/.test(b.p.err));
  console.log(`\n${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
})();
