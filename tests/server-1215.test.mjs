// tests/server-1215.test.mjs — migration/deploy/server-1215.sh va server-1215-nginx.py sinovlari (audit 2026-12-15, A10-F2).
//   1) yordamchi (scan / patch): nginx.conf.example'dan olingan 58-relizdan OLDINGI sayt fayli, certbot ko'rinishi, eski «location /»,
//      «^~», URI'li proxy_pass, bir satrli va ichki blokli joylar, boshqa faylda zona, server_name moslash, IP ro'yxati;
//   2) nginx -t: yamalgan fayllar haqiqiy nginx'da tekshiriladi (nginx yo'q bo'lsa — o'tkazib yuboriladi);
//   3) jonli nginx: chegara haqiqatan ishlaydi (parol bilan kirish — 429; token yangilash, OPTIONS, boshqa /auth/ — cheklanmaydi;
//      server IP'lari — istisno; xat yo'llari bitta zonada);
//   4) server-1215.sh oxirigacha — soxta sudo / systemctl / docker / getent va sinov HTTP serverlari (Kong, auth-server) bilan:
//      --check hech narsani o'zgartirmaydi; bajarish; qayta ishga tushirish («allaqachon»); orqaga qaytarish holatlari.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import net from 'node:net';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const HELPER = path.join(ROOT, 'migration/deploy/server-1215-nginx.py');
const COMPOSE = path.join(ROOT, 'migration/deploy/server-1215-compose.py');
const SCRIPT = path.join(ROOT, 'migration/deploy/server-1215.sh');
const EXAMPLE = fs.readFileSync(path.join(ROOT, 'migration/deploy/nginx.conf.example'), 'utf8');
const SECURITY = fs.readFileSync(path.join(ROOT, 'migration/deploy/nginx-security.conf'), 'utf8');
const which = b => { const r = spawnSync('sh', ['-c', 'command -v ' + b], { encoding: 'utf8' }); return r.status === 0 ? r.stdout.trim() : ''; };
const PY = which('python3');
const NGINX = which('nginx') || (fs.existsSync('/usr/sbin/nginx') ? '/usr/sbin/nginx' : '');
const CURL = which('curl');
const OPENSSL = which('openssl');
const IS_ROOT = typeof process.getuid === 'function' && process.getuid() === 0;
const HAS_YAML = !!PY && spawnSync(PY, ['-c', 'import yaml'], { encoding: 'utf8' }).status === 0;
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'iqror-s1215-'));
// sinov yiqilsa ham (assert try'dan oldin) — ishga tushirilgan nginx'lar to'xtatiladi, sinov HTTP serverlari jarayonni ushlab turmaydi
const NGINXES = new Set();
process.on('exit', () => {
  for (const p of NGINXES) { try { p.kill('SIGKILL'); } catch (_) {} }
  try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (_) {}
});
const sleep = ms => new Promise(r => setTimeout(r, ms));
let seq = 0;
const uniq = () => String(++seq);

// ---------------------------------------------------------------- fixtures
// 58-relizdan OLDINGI sayt fayli: nginx.conf.example'dan 0b bo'limi va ikki GoTrue joyi olib tashlanadi.
function pre58(host = 'api.iqror.uz') {
  const L = EXAMPLE.split('\n');
  const a = L.findIndex(x => x.startsWith('# 0b)'));
  const b = L.findIndex(x => x.startsWith('limit_req_zone $iqror_gotrue_mail_key'));
  const c = L.findIndex(x => x.includes('# GoTrue: parol bilan kirish'));
  const d = L.findIndex(x => /^\s*location \/auth\/ \{\s*$/.test(x));
  assert.ok(a > 0 && b > a && c > b && d > c, "nginx.conf.example tuzilmasi o'zgardi — sinov moslamasini yangilang");
  const out = [...L.slice(0, a), ...L.slice(b + 2, c), ...L.slice(d)].join('\n');
  assert.ok(!out.includes('iqror_gotrue'), '0b qoldiqlari qoldi');
  return out.split('api.iqror.uz').join(host);
}
const certbot = (host, cert, key) => `server {
    server_name ${host};
    client_max_body_size 20m;
    location /rest/ {
        proxy_pass http://127.0.0.1:8000;
        proxy_set_header Host $host;
    }
    location /auth/ {
        proxy_pass http://127.0.0.1:8000;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_read_timeout 60s;    # o'z sozlamasi — ko'chirilishi kerak
    }
    location / { return 404; }

    listen 443 ssl; # managed by Certbot
    ssl_certificate ${cert}; # managed by Certbot
    ssl_certificate_key ${key}; # managed by Certbot
}
server {
    if ($host = ${host}) {
        return 301 https://$host$request_uri;
    } # managed by Certbot

    listen 80;
    server_name ${host};
    return 404; # managed by Certbot
}
`;
const apiBlock = (host, authLoc) => `server {
    listen 80;
    server_name ${host};
${authLoc}
    location /rest/ {
        proxy_pass http://127.0.0.1:8000;
    }
}
`;
const ZONE_0B = (() => { // nginx.conf.example'dagi 0b bo'limi (http darajasi) — «boshqa faylda zona» holati uchun
  const L = EXAMPLE.split('\n');
  const a = L.findIndex(x => x.startsWith('geo $iqror_gotrue_internal'));
  const b = L.findIndex(x => x.startsWith('limit_req_zone $iqror_gotrue_mail_key'));
  return L.slice(a, b + 1).join('\n') + '\n';
})();

// ---------------------------------------------------------------- helper runners
function helper(args) {
  const r = spawnSync(PY, [HELPER, ...args], { encoding: 'utf8' });
  return { code: r.status, out: (r.stdout || '') + (r.stderr || '') };
}
function scan(files, host) { // files: { yo'l: matn } — nginx -T chiqishi ko'rinishida
  const dump = Object.entries(files).map(([p, t]) => `# configuration file ${p}:\n${t}\n`).join('');
  const f = path.join(TMP, 'dump-' + uniq());
  fs.writeFileSync(f, dump);
  const r = helper(['scan', '--dump', f, '--host', host]);
  const kv = { code: r.code };
  for (const line of r.out.split('\n')) {
    const m = line.match(/^([A-Z]+)=(.*)$/);
    if (m) kv[m[1]] = m[2].replace(/^'(.*)'$/, '$1');
  }
  return kv;
}
function patch(text, host, extra = []) {
  const id = uniq();
  const f = path.join(TMP, 'in-' + id), o = path.join(TMP, 'out-' + id);
  fs.writeFileSync(f, text);
  const r = helper(['patch', '--file', f, '--host', host, '--out', o, ...extra]);
  return { code: r.code, out: r.out, text: fs.existsSync(o) ? fs.readFileSync(o, 'utf8') : null };
}
const count = (s, sub) => s.split(sub).length - 1;
// direktivalar to'plami: izohsiz, bo'shliqlar bir xil, tartiblangan (mazmunan solishtirish uchun)
const directives = s => s.split('\n').map(x => x.replace(/#.*$/, '').trim().replace(/\s+/g, ' ')).filter(Boolean).sort();
// berilgan sarlavhali blok ichidagi satrlar
function blockBody(text, header) {
  const L = text.split('\n');
  const i = L.findIndex(x => x.trim() === header);
  assert.ok(i >= 0, 'blok topilmadi: ' + header);
  const out = [];
  for (let j = i + 1; j < L.length && L[j].trim() !== '}'; j++) out.push(L[j].trim());
  return out;
}

// ---------------------------------------------------------------- nginx tree
function ngxTree({ sites = {}, confd = {}, port = 0 }) {
  const T = fs.mkdtempSync(path.join(TMP, 'ngx-'));
  for (const d of ['etc/sites-available', 'etc/sites-enabled', 'etc/conf.d', 'etc/snippets', 'tmp']) fs.mkdirSync(path.join(T, d), { recursive: true });
  fs.writeFileSync(path.join(T, 'etc/snippets/iqror-security.conf'), SECURITY);
  for (const [n, t] of Object.entries(sites)) {
    fs.writeFileSync(path.join(T, 'etc/sites-available', n), port ? t.replace(/listen 80;/g, `listen 127.0.0.1:${port};`) : t);
    fs.symlinkSync(path.join(T, 'etc/sites-available', n), path.join(T, 'etc/sites-enabled', n));
  }
  for (const [n, t] of Object.entries(confd)) fs.writeFileSync(path.join(T, 'etc/conf.d', n), t);
  fs.writeFileSync(path.join(T, 'etc/nginx.conf'), `${IS_ROOT ? 'user root;\n' : ''}worker_processes 1;
pid ${T}/nginx.pid;
error_log ${T}/error.log;
events { worker_connections 64; }
http {
    access_log off;
    client_body_temp_path ${T}/tmp/body;
    proxy_temp_path ${T}/tmp/proxy;
    fastcgi_temp_path ${T}/tmp/fcgi;
    uwsgi_temp_path ${T}/tmp/uwsgi;
    scgi_temp_path ${T}/tmp/scgi;
    include ${T}/etc/conf.d/*.conf;
    include ${T}/etc/sites-enabled/*;
}
`);
  return T;
}
const ngxArgs = T => ['-c', path.join(T, 'etc/nginx.conf'), '-e', path.join(T, 'error.log')];
function ngxTest(T) {
  const r = spawnSync(NGINX, ['-t', ...ngxArgs(T)], { encoding: 'utf8' });
  return { code: r.status, out: (r.stdout || '') + (r.stderr || '') };
}
async function freePort() {
  return new Promise(res => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); }); });
}
async function portOpen(port) {
  return new Promise(res => { const c = net.connect(port, '127.0.0.1'); c.on('connect', () => { c.destroy(); res(true); }); c.on('error', () => res(false)); });
}
async function startNginx(T, port) {
  const p = spawn(NGINX, [...ngxArgs(T), '-g', 'daemon off;'], { stdio: ['ignore', 'ignore', 'pipe'] });
  NGINXES.add(p);
  p.on('exit', () => NGINXES.delete(p));
  p.unref();
  p.stderr.unref && p.stderr.unref();
  let err = '';
  p.stderr.on('data', d => { err += d; });
  for (let i = 0; i < 60; i++) {
    if (await portOpen(port)) return p;
    if (p.exitCode !== null) break;
    await sleep(100);
  }
  throw new Error('nginx ishga tushmadi: ' + err + (fs.existsSync(path.join(T, 'error.log')) ? fs.readFileSync(path.join(T, 'error.log'), 'utf8') : ''));
}
async function stopNginx(p) {
  if (!p || p.exitCode !== null) return;
  const done = new Promise(r => p.on('exit', r));
  p.kill('SIGQUIT');
  await Promise.race([done, sleep(5000)]);
}
// Kong o'rnida: apikey'siz — 401; health — 200; token / xat yo'llari — 400; OPTIONS — 200 (CORS); «Via: kong» sarlavhasi.
function fakeKong(stateFn = () => ({})) {
  const seen = [];
  const srv = http.createServer((req, res) => {
    req.resume();
    req.on('end', () => {
      seen.push({ method: req.method, url: req.url, headers: req.headers });
      const st = stateFn();
      const hdr = { 'content-type': 'application/json', via: 'kong/2.8.1', ...(st.cdn ? { 'cf-ray': '0-sinov' } : {}) };
      const send = c => { res.writeHead(c, hdr); res.end('{}'); };
      if (st.broken && req.url.startsWith('/rest/')) return send(503);
      if (st.kongStale && req.url.startsWith('/auth/')) return send(502);
      if (req.method === 'OPTIONS') return send(200);
      if (req.headers.apikey !== 'sinov-anon-kalit') return send(401);
      if (req.url === '/auth/v1/health') return send(200);
      if (/^\/auth\/v1\/(token|signup|recover|otp|magiclink|resend|verify)\b/.test(req.url)) return send(400);
      return send(200);
    });
  });
  return { srv, seen };
}
const listen = srv => new Promise(r => srv.listen(0, '127.0.0.1', () => { srv.unref(); r(srv.address().port); }));
function req(port, { method = 'GET', p, host = 'api.iqror.uz', from = '127.0.0.2' }) {
  return new Promise((resolve, reject) => {
    const r = http.request({ host: '127.0.0.1', port, method, path: p, localAddress: from, agent: false, headers: { host, apikey: 'sinov-anon-kalit' } },
      res => { res.resume(); res.on('end', () => resolve(res.statusCode)); });
    r.on('error', reject);
    r.end();
  });
}
async function many(n, port, o) { const out = []; for (let i = 0; i < n; i++) out.push(await req(port, o)); return out; }

// ================================================================= 1) yordamchi
test('helper: 58-relizdan oldingi sayt fayli — zona + ikki joy qo\'shiladi, natija nginx.conf.example bilan mazmunan bir xil', { skip: !PY && 'python3 yo\'q' }, () => {
  const pre = pre58();
  const s = scan({ '/etc/nginx/nginx.conf': 'http { include /etc/nginx/sites-enabled/*; }', '/etc/nginx/sites-enabled/iqror': pre }, 'api.iqror.uz');
  assert.equal(s.code, 0);
  assert.equal(s.SITES, '/etc/nginx/sites-enabled/iqror');
  assert.equal(s.ZONE, '');
  assert.deepEqual([s.DONE, s.TODO, s.OTHER], ['0', '1', '0']);
  const r = patch(pre, 'api.iqror.uz', ['--ips', '']);
  assert.equal(r.code, 0, r.out);
  assert.deepEqual(directives(r.text), directives(EXAMPLE), 'yamalgan fayl namunadagi direktivalar bilan bir xil bo\'lishi kerak');
  assert.equal(count(r.text, 'location = /auth/v1/token {'), 1);
  assert.equal(count(r.text, 'location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$ {'), 1);
  // yangi joylarning proksi sozlamalari — «location /auth/» blokidagidan aynan
  const auth = blockBody(r.text, 'location /auth/ {');
  assert.deepEqual(blockBody(r.text, 'location = /auth/v1/token {'), ['limit_req zone=iqror_gotrue_token burst=20 nodelay;', 'limit_req_status 429;', ...auth]);
  assert.deepEqual(blockBody(r.text, 'location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$ {'), ['limit_req zone=iqror_gotrue_mail burst=10 nodelay;', 'limit_req_status 429;', ...auth]);
  // ikkinchi marta — o'zgarmaydi
  assert.equal(patch(r.text, 'api.iqror.uz').code, 3);
  const s2 = scan({ '/etc/nginx/sites-enabled/iqror': r.text }, 'api.iqror.uz');
  assert.deepEqual([s2.DONE, s2.TODO, s2.ZONE], ['1', '0', '/etc/nginx/sites-enabled/iqror']);
});

test('helper: joriy nginx.conf.example — «allaqachon bor» (3)', { skip: !PY && 'python3 yo\'q' }, () => {
  const s = scan({ '/etc/nginx/sites-enabled/iqror': EXAMPLE }, 'api.iqror.uz');
  assert.deepEqual([s.DONE, s.TODO, s.ZONE], ['1', '0', '/etc/nginx/sites-enabled/iqror']);
  assert.equal(patch(EXAMPLE, 'api.iqror.uz').code, 3);
});

test('helper: geo ro\'yxati — haqiqiy IP\'lar, takrorsiz; link-local va noto\'g\'ri qiymatlar tashlanadi', { skip: !PY && 'python3 yo\'q' }, () => {
  const r = patch(pre58(), 'api.iqror.uz', ['--ips', ' 203.0.113.10 198.51.100.7  fe80::1 2001:db8::5 junk 127.0.0.1 203.0.113.10 0.0.0.0 ']);
  assert.equal(r.code, 0, r.out);
  const geo = blockBody(r.text, 'geo $iqror_gotrue_internal {').map(x => x.replace(/\s+/g, ' '));
  assert.deepEqual(geo, ['default 0;', '127.0.0.1 1;', '::1 1;', '203.0.113.10 1;', '198.51.100.7 1;', '2001:db8::5 1;']);
});

test('helper: certbot ko\'rinishi — faqat 443 blokiga, o\'z sozlamalari (proxy_read_timeout) ko\'chiriladi; 80 → 443 bloki tegilmaydi', { skip: !PY && 'python3 yo\'q' }, () => {
  const t = certbot('api.iqror.uz', '/x/cert.pem', '/x/key.pem');
  const s = scan({ '/etc/nginx/sites-enabled/api': t }, 'api.iqror.uz');
  assert.deepEqual([s.DONE, s.TODO, s.OTHER], ['0', '1', '1']);
  const r = patch(t, 'api.iqror.uz');
  assert.equal(r.code, 0, r.out);
  assert.ok(blockBody(r.text, 'location = /auth/v1/token {').includes("proxy_read_timeout 60s;    # o'z sozlamasi — ko'chirilishi kerak"));
  const second = r.text.slice(r.text.lastIndexOf('server {'));
  assert.equal(second, t.slice(t.lastIndexOf('server {')), '80-port bloki o\'zgarmasligi kerak');
  assert.ok(r.text.indexOf('location = /auth/v1/token') < r.text.indexOf('location /auth/ {'));
});

test('helper: eski «location /» (hammasi Kong\'ga) — shablon sifatida olinadi', { skip: !PY && 'python3 yo\'q' }, () => {
  const t = apiBlock('api.iqror.uz', '    location / {\n        proxy_pass http://127.0.0.1:8000;\n        proxy_set_header Host $host;\n    }');
  const r = patch(t, 'api.iqror.uz');
  assert.equal(r.code, 0, r.out);
  assert.deepEqual(blockBody(r.text, 'location = /auth/v1/token {').slice(2), ['proxy_pass http://127.0.0.1:8000;', 'proxy_set_header Host $host;']);
});

test('helper: tanilmaydigan tuzilmalar — 4 (qo\'lda; sababi va joylar ro\'yxati bilan): URI\'li / o\'zgaruvchili proxy_pass, bir satrli, ichki blok, proksisiz', { skip: !PY && 'python3 yo\'q' }, () => {
  const bad = {
    'uri': '    location /auth/ {\n        proxy_pass http://127.0.0.1:8000/;\n    }',
    'var': '    location /auth/ {\n        proxy_pass $kong;\n    }',
    'oneline': '    location /auth/ { proxy_pass http://127.0.0.1:8000; }',
    'nested': '    location /auth/ {\n        if ($request_method = OPTIONS) { return 204; }\n        proxy_pass http://127.0.0.1:8000;\n    }',
    'noproxy': '    location /auth/ {\n        return 404;\n    }',
    'brace-next-line': '    location /auth/\n    {\n        proxy_pass http://127.0.0.1:8000;\n    }',
  };
  for (const [k, loc] of Object.entries(bad)) {
    const t = apiBlock('api.iqror.uz', loc);
    const r = patch(t, 'api.iqror.uz');
    assert.equal(r.code, 4, k + ': ' + r.out);
    assert.equal(r.text, null, k + ': fayl yozilmasligi kerak');
    const s = scan({ '/s': t }, 'api.iqror.uz');
    assert.deepEqual([s.TODO, s.OTHER], ['0', '1'], k);
    assert.ok(s.WHY.length > 0, k + ': sabab bo\'sh');
    assert.match(s.DIAG, /^\/auth\/v1\/token → .*; joylar: .*location \/rest\/ \[proxy_pass http:\/\/127\.0\.0\.1:8000\]/, k);
  }
  // statik sayt: /auth/v1/token «location /» (try_files) ga tushadi — sabab va joy aniq ko'rinadi
  const st = apiBlock('api.iqror.uz', '    location / { try_files $uri $uri/ =404; }');
  const ss = scan({ '/s': st }, 'api.iqror.uz');
  assert.equal(ss.WHY, 'bir satrli blok');
  assert.match(ss.DIAG, /^\/auth\/v1\/token → location \/; joylar: location \/ \[try_files \$uri \$uri\/ =404\]/);
});

// bitta domen (sayt + Supabase) — Supabase hujjatidagi regex joylar ko'rinishi
const singleDomain = (host, { kong = '127.0.0.1:8000', auth = null } = {}) => `server {
    listen 80;
    server_name ${host} www.${host};
    root /var/www/iqror;
    index index.html;
    include snippets/iqror-security.conf;
    location ~* \\.(js|mjs)$ { default_type text/javascript; }
    location /authapi/ {
        proxy_pass http://127.0.0.1:8792/;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $remote_addr;
    }
    location ~ ^/rest/v1/(.*)$ {
        proxy_set_header Host $host;
        proxy_pass http://${kong};
        proxy_redirect off;
    }
${auth || `    location ~ ^/auth/v1/(.*)$ {
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_pass http://${kong};
        proxy_redirect off;
    }`}
    location ~ ^/storage/v1/(.*)$ {
        proxy_set_header Host $host;
        proxy_pass http://${kong};
    }
    location / { try_files $uri $uri.html $uri/ =404; }
}
`;

test('helper: bitta domen, regex joylar (Supabase hujjati) — xat yo\'llari regex\'i shablondan OLDIN; regex tartibi saqlanadi', { skip: !PY && 'python3 yo\'q' }, () => {
  const t = singleDomain('iqroacademy.example');
  const s = scan({ '/etc/nginx/sites-enabled/default': t }, 'iqroacademy.example');
  assert.deepEqual([s.DONE, s.TODO, s.OTHER], ['0', '1', '0']);
  const r = patch(t, 'iqroacademy.example');
  assert.equal(r.code, 0, r.out);
  const i = (x) => r.text.indexOf(x);
  assert.ok(i('location ~ ^/rest/v1/(.*)$') < i('location = /auth/v1/token {'));
  assert.ok(i('location = /auth/v1/token {') < i('location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$ {'));
  assert.ok(i('location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$ {') < i('location ~ ^/auth/v1/(.*)$ {'));
  assert.deepEqual(blockBody(r.text, 'location = /auth/v1/token {').slice(2),
    ['proxy_set_header Host $host;', 'proxy_set_header X-Forwarded-For $remote_addr;', 'proxy_pass http://127.0.0.1:8000;', 'proxy_redirect off;']);
  assert.equal(patch(r.text, 'iqroacademy.example').code, 3);
  // umumiy regex (rest|auth|storage) — ham shablon
  const comb = singleDomain('iqroacademy.example', { auth: '    location ~ ^/(auth|graphql)/v1/ {\n        proxy_pass http://127.0.0.1:8000;\n        proxy_set_header Host $host;\n    }' });
  assert.equal(patch(comb, 'iqroacademy.example').code, 0);
  // katta-kichik harfsiz regex (~*)
  const ci = singleDomain('iqroacademy.example', { auth: '    location ~* ^/AUTH/V1/ {\n        proxy_pass http://127.0.0.1:8000;\n    }' });
  assert.equal(patch(ci, 'iqroacademy.example').code, 0);
});

test('helper: /auth/v1/ prefiksi, identity URI\'li proxy_pass, include bilan proksi — qo\'llanadi', { skip: !PY && 'python3 yo\'q' }, () => {
  const v1 = apiBlock('api.iqror.uz', '    location /auth/v1/ {\n        proxy_pass http://127.0.0.1:8000;\n    }');
  const r1 = patch(v1, 'api.iqror.uz');
  assert.equal(r1.code, 0, r1.out);
  assert.equal(count(r1.text, 'location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$ {'), 1);
  // «location /auth/ { proxy_pass http://h:p/auth/; }» — aynan bir xil moslik: yangi joylarga URI'siz yoziladi
  const id = apiBlock('api.iqror.uz', '    location /auth/ {\n        proxy_pass http://127.0.0.1:8000/auth/;\n        proxy_set_header Host $host;\n    }');
  const r2 = patch(id, 'api.iqror.uz');
  assert.equal(r2.code, 0, r2.out);
  assert.deepEqual(blockBody(r2.text, 'location = /auth/v1/token {').slice(2), ['proxy_pass http://127.0.0.1:8000;', 'proxy_set_header Host $host;']);
  assert.equal(count(r2.text, 'proxy_pass http://127.0.0.1:8000/auth/;'), 1, 'asl joy o\'zgarmaydi');
  // proksi sozlamalari include'da
  const inc = apiBlock('api.iqror.uz', '    location /auth/ {\n        include snippets/kong-proxy.conf;\n    }');
  const r3 = patch(inc, 'api.iqror.uz');
  assert.equal(r3.code, 0, r3.out);
  assert.deepEqual(blockBody(r3.text, 'location = /auth/v1/token {').slice(2), ['include snippets/kong-proxy.conf;']);
});

test('helper: «location ^~ /auth/» — regex tekshirilmaydi, shu sabab xat yo\'llari olti ANIQ joy', { skip: !PY && 'python3 yo\'q' }, () => {
  const t = apiBlock('api.iqror.uz', '    location ^~ /auth/ {\n        proxy_pass http://127.0.0.1:8000;\n    }');
  const s = scan({ '/s': t }, 'api.iqror.uz');
  assert.deepEqual([s.TODO, s.OTHER], ['1', '0']);
  const r = patch(t, 'api.iqror.uz');
  assert.equal(r.code, 0, r.out);
  assert.equal(count(r.text, 'location ~ ^/auth/v1/('), 0);
  for (const x of ['signup', 'recover', 'otp', 'magiclink', 'resend', 'verify']) {
    assert.deepEqual(blockBody(r.text, `location = /auth/v1/${x} {`), ['limit_req zone=iqror_gotrue_mail burst=10 nodelay;', 'limit_req_status 429;', 'proxy_pass http://127.0.0.1:8000;'], x);
  }
});

test('helper: server_name — aniq moslik (katta-kichik harf farqsiz), izoh va o\'xshash nomlar hisoblanmaydi; muvozanatsiz fayl', { skip: !PY && 'python3 yo\'q' }, () => {
  const loc = '    location /auth/ {\n        proxy_pass http://127.0.0.1:8000;\n    }';
  assert.equal(patch(apiBlock('xapi.iqror.uz', loc), 'api.iqror.uz').code, 4);
  assert.equal(patch(apiBlock('api.iqror.uz.example', loc), 'api.iqror.uz').code, 4);
  const commented = apiBlock('other.example', loc).replace('server_name other.example;', '# server_name api.iqror.uz;\n    server_name other.example;');
  assert.equal(patch(commented, 'api.iqror.uz').code, 4);
  assert.equal(patch(apiBlock('www.api.iqror.uz API.iqror.uz', loc), 'api.iqror.uz').code, 0);
  const unbalanced = apiBlock('api.iqror.uz', loc).replace(/\}\n$/, '\n');
  assert.equal(patch(unbalanced, 'api.iqror.uz').code, 4);
  assert.equal(scan({ '/u': unbalanced }, 'api.iqror.uz').BAD, '/u');
});

test('helper: zona boshqa faylda (conf.d) — --no-http bilan faqat joylar qo\'shiladi; ikki API bloki — ikkalasiga', { skip: !PY && 'python3 yo\'q' }, () => {
  const pre = pre58();
  const s = scan({ '/etc/nginx/conf.d/gotrue.conf': ZONE_0B, '/etc/nginx/sites-enabled/iqror': pre }, 'api.iqror.uz');
  assert.deepEqual([s.ZONE, s.TODO], ['/etc/nginx/conf.d/gotrue.conf', '1']);
  const r = patch(pre, 'api.iqror.uz', ['--no-http']);
  assert.equal(r.code, 0, r.out);
  assert.equal(count(r.text, 'limit_req_zone $iqror_gotrue'), 0);
  assert.equal(count(r.text, 'geo $iqror_gotrue_internal'), 0);
  assert.equal(count(r.text, 'location = /auth/v1/token {'), 1);
  const loc = '    location /auth/ {\n        proxy_pass http://127.0.0.1:8000;\n    }';
  const two = apiBlock('api.iqror.uz', loc) + apiBlock('api.iqror.uz', loc).replace('listen 80;', 'listen 8443;');
  const r2 = patch(two, 'api.iqror.uz');
  assert.equal(r2.code, 0, r2.out);
  assert.equal(count(r2.text, 'location = /auth/v1/token {'), 2);
  assert.equal(count(r2.text, 'limit_req_zone $iqror_gotrue_token_key'), 1);
});

// ================================================================= 2) nginx -t
test('nginx -t: namuna, 58 gacha fayl, yamalganlari (oddiy, certbot, eski «location /», zona conf.d\'da)', { skip: (!PY || !NGINX) && 'python3 / nginx yo\'q' }, () => {
  const ok = (label, opts) => { const T = ngxTree(opts); const r = ngxTest(T); assert.equal(r.code, 0, label + ': ' + r.out); };
  ok('namuna', { sites: { iqror: EXAMPLE } });
  const pre = pre58();
  ok('58 gacha', { sites: { iqror: pre } });
  ok('yamalgan', { sites: { iqror: patch(pre, 'api.iqror.uz', ['--ips', '203.0.113.10 2001:db8::5']).text } });
  ok('zona conf.d da', { sites: { iqror: patch(pre, 'api.iqror.uz', ['--no-http']).text }, confd: { 'gotrue.conf': ZONE_0B } });
  ok('eski location /', { sites: { api: patch(apiBlock('api.iqror.uz', '    location / {\n        proxy_pass http://127.0.0.1:8000;\n    }'), 'api.iqror.uz').text } });
  ok('bitta domen, regex', { sites: { iqror: patch(singleDomain('iqroacademy.example'), 'iqroacademy.example').text } });
  ok('^~ /auth/ (aniq joylar)', { sites: { api: patch(apiBlock('api.iqror.uz', '    location ^~ /auth/ {\n        proxy_pass http://127.0.0.1:8000;\n    }'), 'api.iqror.uz').text } });
  ok('identity URI', { sites: { api: patch(apiBlock('api.iqror.uz', '    location /auth/ {\n        proxy_pass http://127.0.0.1:8000/auth/;\n    }'), 'api.iqror.uz').text } });
  ok('/auth/v1/ prefiks', { sites: { api: patch(apiBlock('api.iqror.uz', '    location /auth/v1/ {\n        proxy_pass http://127.0.0.1:8000;\n    }'), 'api.iqror.uz').text } });
  if (OPENSSL) {
    const d = fs.mkdtempSync(path.join(TMP, 'crt-'));
    const g = spawnSync(OPENSSL, ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1', '-subj', '/CN=api.iqror.uz',
      '-keyout', path.join(d, 'key.pem'), '-out', path.join(d, 'cert.pem')], { encoding: 'utf8' });
    assert.equal(g.status, 0, g.stderr);
    const t = certbot('api.iqror.uz', path.join(d, 'cert.pem'), path.join(d, 'key.pem'));
    ok('certbot', { sites: { api: patch(t, 'api.iqror.uz').text } });
  }
  // ikki marta e'lon qilingan zona — nginx -t xato beradi (server-1215.sh shuning uchun --no-http ishlatadi)
  const T = ngxTree({ sites: { iqror: patch(pre, 'api.iqror.uz').text }, confd: { 'gotrue.conf': ZONE_0B } });
  assert.notEqual(ngxTest(T).code, 0);
});

// ================================================================= 3) jonli nginx
test('jonli nginx: parol — 429 (burst 20), yangilash / OPTIONS / boshqa /auth/ — cheklanmaydi, server IP — istisno, xat yo\'llari bitta zonada',
  { skip: (!PY || !NGINX) && 'python3 / nginx yo\'q', timeout: 120000 }, async () => {
    const kong = fakeKong();
    const kport = await listen(kong.srv);
    const port = await freePort();
    const site = patch(pre58(), 'api.iqror.uz', ['--ips', '127.0.0.4']).text.split('127.0.0.1:8000').join('127.0.0.1:' + kport);
    const T = ngxTree({ sites: { iqror: site }, port });
    let ng;
    try {
      ng = await startNginx(T, port);
      const pw = await many(25, port, { method: 'POST', p: '/auth/v1/token?grant_type=password' });
      assert.ok(pw.slice(0, 20).every(c => c === 400), 'dastlabki 20 tasi o\'tishi kerak: ' + pw);
      assert.ok(pw.filter(c => c === 429).length >= 3, 'chegaradan keyin 429: ' + pw);
      // o'sha IP: token yangilash, OPTIONS va boshqa /auth/ yo'llari — cheklanmaydi
      assert.deepEqual(await many(5, port, { method: 'POST', p: '/auth/v1/token?grant_type=refresh_token' }), [400, 400, 400, 400, 400]);
      assert.deepEqual(await many(3, port, { method: 'OPTIONS', p: '/auth/v1/token?grant_type=password' }), [200, 200, 200]);
      assert.ok((await many(30, port, { p: '/auth/v1/user' })).every(c => c === 200));
      // parol so'rovi «refresh_token»ni yashira olmaydi (grant_type boshida bo'lmasa — cheklanadi)
      assert.equal(await req(port, { method: 'POST', p: '/auth/v1/token?x=1&grant_type=refresh_token' }), 429);
      // server o'zi (127.0.0.1 va --ips) — istisno
      assert.ok((await many(30, port, { method: 'POST', p: '/auth/v1/token?grant_type=password', from: '127.0.0.1' })).every(c => c === 400));
      assert.ok((await many(30, port, { method: 'POST', p: '/auth/v1/signup', from: '127.0.0.4' })).every(c => c === 400));
      // xat yo'llari: navbat 10 → 11 tadan keyin 429, zona umumiy (signup tugagach recover ham 429)
      const su = await many(15, port, { method: 'POST', p: '/auth/v1/signup', from: '127.0.0.3' });
      assert.ok(su.slice(0, 10).every(c => c === 400) && su.slice(12).every(c => c === 429), 'signup: ' + su);
      assert.equal(await req(port, { method: 'POST', p: '/auth/v1/recover', from: '127.0.0.3' }), 429);
      assert.equal(await req(port, { method: 'POST', p: '/auth/v1/verify', from: '127.0.0.3' }), 429);
      // proksi o'zgarmagan: URI, Host va X-Forwarded-For (= mijoz IP'si) Kong'ga aynan yetadi
      const last = kong.seen.filter(s => s.url === '/auth/v1/token?grant_type=password' && s.headers['x-forwarded-for'] === '127.0.0.2');
      assert.ok(last.length >= 20);
      assert.equal(last[0].headers.host, 'api.iqror.uz');
    } finally {
      await stopNginx(ng);
      kong.srv.close();
    }
  });

for (const [label, mk] of [
  ['bitta domen, regex joylar', kport => singleDomain('api.iqror.uz', { kong: '127.0.0.1:' + kport })],
  ['^~ /auth/ (olti aniq joy)', kport => apiBlock('api.iqror.uz', '    location ^~ /auth/ {\n        proxy_pass http://127.0.0.1:' + kport + ';\n        proxy_set_header Host $host;\n        proxy_set_header X-Forwarded-For $remote_addr;\n    }')],
  ['identity URI', kport => apiBlock('api.iqror.uz', '    location /auth/ {\n        proxy_pass http://127.0.0.1:' + kport + '/auth/;\n        proxy_set_header Host $host;\n        proxy_set_header X-Forwarded-For $remote_addr;\n    }')],
]) {
  test('jonli nginx (' + label + '): parol va xat yo\'llari cheklanadi, yangilash va boshqa /auth/ — yo\'q, URI aynan', { skip: (!PY || !NGINX) && 'python3 / nginx yo\'q', timeout: 120000 }, async () => {
    const kong = fakeKong();
    const kport = await listen(kong.srv);
    const port = await freePort();
    let ng;
    try {
      const r = patch(mk(kport), 'api.iqror.uz');
      assert.equal(r.code, 0, r.out);
      const T = ngxTree({ sites: { api: r.text }, port });
      ng = await startNginx(T, port);
      const pw = await many(25, port, { method: 'POST', p: '/auth/v1/token?grant_type=password' });
      assert.ok(pw.slice(0, 20).every(c => c === 400) && pw.filter(c => c === 429).length >= 3, 'parol: ' + pw);
      assert.deepEqual(await many(3, port, { method: 'POST', p: '/auth/v1/token?grant_type=refresh_token' }), [400, 400, 400]);
      assert.ok((await many(25, port, { p: '/auth/v1/user' })).every(c => c === 200));
      const su = await many(15, port, { method: 'POST', p: '/auth/v1/signup', from: '127.0.0.3' });
      assert.ok(su.slice(0, 10).every(c => c === 400) && su.slice(12).every(c => c === 429), 'signup: ' + su);
      assert.equal(await req(port, { method: 'POST', p: '/auth/v1/otp', from: '127.0.0.3' }), 429);
      assert.equal(await req(port, { method: 'OPTIONS', p: '/auth/v1/signup', from: '127.0.0.3' }), 200);
      // Kong'ga yetgan URI o'zgarmagan (identity URI ham)
      const urls = new Set(kong.seen.map(x => x.url));
      for (const u of ['/auth/v1/token?grant_type=password', '/auth/v1/token?grant_type=refresh_token', '/auth/v1/user', '/auth/v1/signup']) assert.ok(urls.has(u), u);
    } finally {
      await stopNginx(ng);
      kong.srv.close();
    }
  });
}

// ================================================================= 4) server-1215.sh oxirigacha
const FAKE_SUDO = '#!/bin/sh\n[ "$1" = -v ] && exit 0\nexec "$@"\n';
const FAKE_GETENT = '#!/bin/sh\ncase "$2" in *.invalid) exit 2;; esac\nexec /usr/bin/getent "$@"\n';
const FAKE_CURL = '#!/bin/sh\nexec "$REAL_CURL" --connect-to "api.sinov.invalid:80:127.0.0.1:$NGX_PORT" --connect-to "api.sinov.invalid:443:127.0.0.1:1" "$@"\n';
const FAKE_SYSTEMCTL = `#!/usr/bin/env python3
import json, os, subprocess, sys
R = os.environ['FAKE_ROOT']; S = os.path.join(R, 'state.json')
def load(): return json.load(open(S))
def save(st): json.dump(st, open(S, 'w'), indent=1)
st = load(); a = sys.argv[1:]
units = st.get('units', ['iqror-auth', 'iqror-pay'])
def auth_bad():
    if not st['scenario'].get('auth_bad'): return False
    c = json.load(open(os.path.join(R, 'opt/iqror/auth/config.json')))
    return bool((c.get('auth') or {}).get('gotrueUrl'))
cmd = a[0] if a else ''
if cmd == 'cat': sys.exit(0 if a[-1] in units else 1)
if cmd == 'show':
    p = a[a.index('-p') + 1]
    print(os.path.join(R, 'opt/iqror') if p == 'WorkingDirectory' else ('0' if p == 'NRestarts' else 'root')); sys.exit(0)
if cmd in ('restart', 'reload'):
    st['calls'].append(['systemctl'] + a)
    if cmd == 'restart' and 'version' in st: st.setdefault('restarts', []).append([a[-1], st['version']])
    if a[-1] == 'nginx' and st['scenario'].get('break_after_reload'): st['broken'] = True
    save(st)
    if a[-1] == 'nginx':
        r = subprocess.run([os.environ['NGINX'], '-s', 'reload', '-c', os.path.join(R, 'etc/nginx.conf'), '-e', os.path.join(R, 'error.log')])
        sys.exit(r.returncode)
    sys.exit(0)
if cmd == 'is-active':
    good = a[-1] in units and not (a[-1] == 'iqror-auth' and auth_bad())
    if '--quiet' not in a: print('active' if good else 'inactive')
    sys.exit(0 if good else 3)
if cmd == 'is-failed':
    sys.exit(0 if (a[-1] == 'iqror-auth' and auth_bad()) else 1)
if cmd == 'is-enabled': print('enabled'); sys.exit(0)
sys.exit(1)
`;
// node-upgrade.sh uchun soxta dpkg / apt (holat — state.json: version, candidate, repo {major: versiya}, pkg)
const FAKE_NODE = {
  'dpkg': `#!/usr/bin/env python3
import json, os, re, sys
R = os.environ['FAKE_ROOT']; S = os.path.join(R, 'state.json')
st = json.load(open(S)); a = sys.argv[1:]
if a[0] == '-S':
    if st['pkg'] == 'nodejs': print('nodejs: /usr/bin/node'); sys.exit(0)
    print('dpkg-query: no path found matching pattern ' + a[1], file=sys.stderr); sys.exit(1)
if a[0] == '-i':
    v = re.match(r'nodejs_(.+)_amd64\\.deb$', os.path.basename(a[1])).group(1)
    st['version'] = v; st['calls'].append(['dpkg-i', v]); json.dump(st, open(S, 'w')); sys.exit(0)
sys.exit(1)
`,
  'dpkg-query': `#!/usr/bin/env python3
import json, os, sys
st = json.load(open(os.path.join(os.environ['FAKE_ROOT'], 'state.json')))
if st['pkg'] != 'nodejs': sys.exit(1)
print(st['version'], end='')
`,
  'apt-get': `#!/usr/bin/env python3
import glob, json, os, re, sys
R = os.environ['FAKE_ROOT']; S = os.path.join(R, 'state.json')
st = json.load(open(S)); a = sys.argv[1:]; args = []; i = 0
while i < len(a):
    if a[i] == '-o': i += 2; continue
    args.append(a[i]); i += 1
def save(): json.dump(st, open(S, 'w'), indent=1)
if args[0] == 'download':
    st['calls'].append(['download'] + args[1:]); save()
    if st['scenario'].get('no_download'): print('E: Version not found', file=sys.stderr); sys.exit(100)
    open('nodejs_%s_amd64.deb' % args[1].split('=', 1)[1], 'w').write('deb'); sys.exit(0)
if args[0] == 'update':
    major = re.search(r'node_(\\d+)\\.x', open(glob.glob(os.path.join(os.environ['APT_SRC'], 'nodesource.*'))[0]).read()).group(1)
    st['candidate'] = st['repo'].get(major, st['version']); st['calls'].append(['update', major]); save(); sys.exit(0)
if args[0] == 'install':
    st['calls'].append(['install'] + args[1:])
    if st['scenario'].get('install_fail'): save(); print('E: dpkg returned an error code (1)', file=sys.stderr); sys.exit(100)
    st['version'] = st['candidate']; save(); sys.exit(0)
sys.exit(1)
`,
  'apt-cache': `#!/usr/bin/env python3
import json, os
st = json.load(open(os.path.join(os.environ['FAKE_ROOT'], 'state.json')))
print('nodejs:\\n  Installed: %s\\n  Candidate: %s' % (st['version'], st.get('candidate') or st['version']))
`,
  'node-fake': `#!/usr/bin/env python3
import json, os
st = json.load(open(os.path.join(os.environ['FAKE_ROOT'], 'state.json')))
print('v' + st['version'].split('-')[0])
`,
};
const NODESOURCE_LIST = 'deb [arch=amd64 signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_20.x nodistro main\n';
const FAKE_DOCKER = `#!/usr/bin/env python3
import json, os, re, sys
R = os.environ['FAKE_ROOT']; S = os.path.join(R, 'state.json')
st = json.load(open(S)); a = sys.argv[1:]; C = st['containers']
def save(): json.dump(st, open(S, 'w'), indent=1)
def opt(flag): return [a[i + 1] for i, x in enumerate(a) if x == flag and i + 1 < len(a)]
if not a: sys.exit(1)
if a[0] == 'ps':
    for n, c in C.items():
        if not c.get('running'): continue
        if all(c.get('labels', {}).get(m.group(1)) == m.group(2) for m in (re.match(r'label=([^=]+)=(.*)$', f) for f in opt('--filter')) if m):
            print(n)
    sys.exit(0)
if a[0] == 'exec':
    sql = a[-1]; st['calls'].append(['exec', sql]); save()
    if 'kassa_version' in sql: print(st['ver']); sys.exit(0)
    if 'count(*)' in sql: print(st['phone_n']); sys.exit(0)
    print(' id | name | role | status | phone\\n----+------+------+--------+------\\n (sinov qatorlari)'); sys.exit(0)
if a[0] == 'inspect':
    fmt = (opt('--format') or opt('-f') or [''])[0]
    name = [x for x in a[1:] if x not in (fmt, '--format', '-f')][0]
    c = C.get(name)
    if c is None: sys.exit(1)
    if 'Config.Env' in fmt: print('\\n'.join(c.get('env', []))); sys.exit(0)
    m = re.search(r'index \\.Config\\.Labels "([^"]+)"', fmt)
    if m: print(c.get('labels', {}).get(m.group(1), '')); sys.exit(0)
    if 'Config.Image' in fmt: print(c.get('image', '')); sys.exit(0)
    if 'State' in fmt: print(c.get('health', 'running')); sys.exit(0)
    if 'NetworkSettings' in fmt: print(c.get('ip', '') + ' '); sys.exit(0)
    sys.exit(1)
if a[0] == 'restart':
    st['calls'].append(['restart', a[-1]])
    if 'kong' in a[-1]: st['kong_ip_cache'] = C['supabase-auth']['ip']
    save(); sys.exit(0)
if a[0] == 'compose':
    rest = a[1:]
    if rest[:1] == ['version']: print('Docker Compose version v2.27.0'); sys.exit(0)
    if rest[:2] == ['up', '--help']: print('      --pull string   Pull image before running ("always"|"missing"|"never")'); sys.exit(0)
    files = opt('-f')
    def merged():
        import yaml
        sv = json.loads(json.dumps(st['compose_base']))
        for f in files[1:]:
            y = yaml.safe_load(open(f)) or {}
            for name, d in (y.get('services') or {}).items():
                cur = sv.setdefault(name, {})
                for k, v in (d or {}).items():
                    if k == 'environment':
                        e = dict(cur.get('environment') or {})
                        if isinstance(v, list):
                            for x in v:
                                kk, _, vv = str(x).partition('='); e[kk] = vv
                        else:
                            for kk, vv in (v or {}).items(): e[kk] = '' if vv is None else str(vv)
                        cur['environment'] = e
                    elif isinstance(v, dict) and isinstance(cur.get(k), dict): cur[k] = {**cur[k], **v}
                    else: cur[k] = v
        return {'name': 'supabase', 'services': sv}
    if 'config' in rest:
        try: m = merged()
        except Exception as ex:
            print('yaml: ' + str(ex), file=sys.stderr); sys.exit(15)
        if '--format' in rest: print(json.dumps(m))
        else: print('name: supabase\\nservices:\\n  auth:\\n    image: ' + m['services']['auth']['image'])
        sys.exit(0)
    if 'up' in rest:
        st['calls'].append(['up', os.getcwd()] + rest)
        c = C['supabase-auth']; sc = st['scenario']
        auth = merged()['services']['auth']
        c['env'] = [k + '=' + v for k, v in auth.get('environment', {}).items()]
        c['labels']['com.docker.compose.project.config_files'] = ','.join(files)
        ovr = [f for f in files if 'override' in f]
        c['health'] = 'exited' if (ovr and sc.get('crash')) else 'healthy'
        c['running'] = c['health'] != 'exited'
        if sc.get('ip_change'):
            base, n = c['ip'].rsplit('.', 1); c['ip'] = base + '.' + str(int(n) + 1)
        save(); sys.exit(0)
sys.exit(1)
`;

async function e2eEnv(scenario = {}, opts = {}) {
  const T = fs.mkdtempSync(path.join(TMP, 'e2e-'));
  for (const d of ['bin', 'home', 'opt/iqror/auth', 'supabase']) fs.mkdirSync(path.join(T, d), { recursive: true });
  for (const [n, s] of Object.entries({ sudo: FAKE_SUDO, getent: FAKE_GETENT, curl: FAKE_CURL, systemctl: FAKE_SYSTEMCTL, docker: FAKE_DOCKER })) {
    fs.writeFileSync(path.join(T, 'bin', n), s, { mode: 0o755 });
  }
  const WD = path.join(T, 'supabase');
  fs.writeFileSync(path.join(WD, 'docker-compose.yml'), 'name: supabase\n');
  if (opts.override != null) fs.writeFileSync(path.join(WD, 'docker-compose.override.yml'), opts.override, { mode: 0o640 });
  const stateFile = path.join(T, 'state.json');
  fs.writeFileSync(stateFile, JSON.stringify({
    ver: '59', phone_n: scenario.phone_n || '0', scenario, calls: [], broken: false,
    kong_ip_cache: '172.30.0.5',
    compose_base: {
      auth: { image: 'supabase/gotrue:v2.170.0', environment: { GOTRUE_API_HOST: '0.0.0.0', GOTRUE_API_PORT: '9999' } },
      kong: { image: 'kong:2.8.1', environment: { KONG_DATABASE: 'off' } },
    },
    containers: {
      'supabase-db': { running: true },
      'supabase-auth': { running: true, env: ['GOTRUE_API_HOST=0.0.0.0', 'GOTRUE_API_PORT=9999'], image: 'supabase/gotrue:v2.170.0', health: 'healthy', ip: '172.30.0.5',
        labels: { 'com.docker.compose.project': 'supabase', 'com.docker.compose.project.working_dir': WD,
          'com.docker.compose.project.config_files': path.join(WD, 'docker-compose.yml'), 'com.docker.compose.service': 'auth' } },
      'supabase-kong': { running: true, labels: { 'com.docker.compose.project': 'supabase', 'com.docker.compose.service': 'kong' } },
    },
  }, null, 1));
  const readState = () => JSON.parse(fs.readFileSync(stateFile, 'utf8'));
  const kong = fakeKong(() => { const s = readState(); return { cdn: !!s.scenario.cdn, broken: !!s.broken, kongStale: s.kong_ip_cache !== s.containers['supabase-auth'].ip }; });
  const kport = await listen(kong.srv);
  const cfgFile = path.join(T, 'opt/iqror/auth/config.json');
  const authSrv = http.createServer((q, s) => {
    const st = readState(); const c = JSON.parse(fs.readFileSync(cfgFile, 'utf8'));
    s.end(st.scenario.auth_bad && c.auth && c.auth.gotrueUrl ? 'fail' : 'ok');
  });
  const aport = await listen(authSrv);
  const paySrv = http.createServer((q, s) => s.end('ok'));
  const pport = await listen(paySrv);
  fs.mkdirSync(path.join(T, 'opt/iqror/payments'), { recursive: true });
  fs.writeFileSync(path.join(T, 'opt/iqror/payments/config.json'), JSON.stringify({ port: pport }));
  const cfg = { backend: 'supabase', supabaseUrl: 'http://api.sinov.invalid', anonKey: 'sinov-anon-kalit', authPort: aport,
    auth: { phoneEmailDomain: 'phone.sinov.invalid', otpTtlSec: 180, otpTrustedIps: [] } };
  fs.writeFileSync(cfgFile, JSON.stringify(cfg, null, 2) + '\n', { mode: 0o640 });
  const port = await freePort();
  const site = opts.site ? opts.site('api.sinov.invalid', kport) : pre58('api.sinov.invalid').split('127.0.0.1:8000').join('127.0.0.1:' + kport);
  const NT = ngxTree({ sites: { iqror: site }, port });
  // ngxTree o'z papkasini yaratadi — skript NGX_ETC sifatida uning etc/ papkasini oladi; soxta systemctl FAKE_ROOT/etc ni kutadi
  fs.symlinkSync(path.join(NT, 'etc'), path.join(T, 'etc'));
  fs.symlinkSync(path.join(NT, 'error.log'), path.join(T, 'error.log'));
  let ng;
  try { ng = await startNginx(NT, port); } catch (err) { kong.srv.close(); authSrv.close(); paySrv.close(); throw err; }
  const env = { ...process.env, PATH: path.join(T, 'bin') + ':' + process.env.PATH, HOME: path.join(T, 'home'), FAKE_ROOT: T, NGINX,
    REAL_CURL: CURL, NGX_PORT: String(port), NGX_ETC: path.join(NT, 'etc'), KONG_URL: 'http://127.0.0.1:' + kport,
    NO_PROXY: '127.0.0.1,localhost,api.sinov.invalid', no_proxy: '127.0.0.1,localhost,api.sinov.invalid' };
  delete env.SUDO_USER;
  if (opts.node) {
    for (const [n, c] of Object.entries(FAKE_NODE)) fs.writeFileSync(path.join(T, 'bin', n), c, { mode: 0o755 });
    fs.mkdirSync(path.join(T, 'apt'), { recursive: true });
    fs.mkdirSync(path.join(T, 'backups'), { recursive: true });
    fs.writeFileSync(path.join(T, 'apt/nodesource.list'), NODESOURCE_LIST);
    const st = readState();
    Object.assign(st, { version: '20.20.2-1nodesource1', candidate: '20.20.2-1nodesource1', pkg: 'nodejs',
      repo: { 20: '20.20.2-1nodesource1', 24: '24.11.1-1nodesource1' } });
    fs.writeFileSync(stateFile, JSON.stringify(st, null, 1));
    Object.assign(env, { NODE_BIN: path.join(T, 'bin/node-fake'), APT_SRC: path.join(T, 'apt'), BK_ROOT: path.join(T, 'backups') });
  }
  // asinxron: sinov HTTP serverlari (Kong, auth-server) shu jarayonda — spawnSync ularni to'xtatib qo'yardi
  const run = (...args) => new Promise(resolve => {
    const p = spawn('bash', [SCRIPT, ...args], { env, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    p.stdout.on('data', d => { out += d; });
    p.stderr.on('data', d => { out += d; });
    const t = setTimeout(() => p.kill('SIGTERM'), 180000);
    p.on('close', code => { clearTimeout(t); resolve({ code, out }); });
  });
  const siteFile = path.join(NT, 'etc/sites-available/iqror');
  const close = async () => { await stopNginx(ng); kong.srv.close(); authSrv.close(); paySrv.close(); };
  return { T, WD, run, readState, cfgFile, cfg, siteFile, site: fs.readFileSync(siteFile, 'utf8'), close, port, kport, NT };
}
const E2E_SKIP = (!PY || !NGINX || !CURL || !IS_ROOT || !HAS_YAML || process.platform !== 'linux') && 'python3 (+PyYAML) / nginx / curl / root kerak';
const zaxira = e => { const d = path.join(e.NT, 'etc/iqror-zaxira-1215'); return fs.existsSync(d) ? fs.readdirSync(d) : []; };
const cfgBaks = e => fs.readdirSync(path.dirname(e.cfgFile)).filter(f => f.startsWith('config.json.bak-1215-'));

test('server-1215.sh: --check hech narsani o\'zgartirmaydi; bajarish — 5 qadam; qayta ishga tushirish — «allaqachon»', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({ phone_n: '2' });
  try {
    const cfg0 = fs.readFileSync(e.cfgFile, 'utf8');
    const c = await e.run('--check');
    assert.equal(c.code, 0, c.out);
    assert.match(c.out, /\(tekshiruv\) qo'yiladi: http:\/\/127\.0\.0\.1:/);
    assert.match(c.out, /\(tekshiruv\) .*iqror ga GoTrue chegarasi qo'shiladi/);
    assert.match(c.out, /\(tekshiruv\) .*docker-compose\.override\.yml yaratiladi va «auth» qayta yaratiladi/);
    assert.equal(fs.readFileSync(e.cfgFile, 'utf8'), cfg0);
    assert.equal(fs.readFileSync(e.siteFile, 'utf8'), e.site);
    assert.ok(!fs.existsSync(path.join(e.WD, 'docker-compose.override.yml')));
    assert.deepEqual(zaxira(e), []);
    assert.deepEqual(e.readState().calls.filter(x => x[0] !== 'exec'), []);
    assert.deepEqual(fs.readdirSync(path.join(e.T, 'home')), [], '--check fayl yaratmaydi (telefon ro\'yxati — faqat bajarishda)');
    assert.match(c.out, /2 ta qatorda telefon boshqa hisobniki — ro'yxat bajarishda faylga yoziladi/);
    assert.ok(!c.out.includes('sinov-anon-kalit'), 'anon kalit chiqishda ko\'rinmasligi kerak');

    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.ok(!r.out.includes('sinov-anon-kalit'));
    // 1) config: faqat auth.gotrueUrl qo'shildi, ruxsat saqlandi, zaxira bor
    const cfg1 = JSON.parse(fs.readFileSync(e.cfgFile, 'utf8'));
    assert.deepEqual(cfg1, { ...e.cfg, auth: { ...e.cfg.auth, gotrueUrl: 'http://127.0.0.1:' + e.kport } });
    assert.equal(fs.statSync(e.cfgFile).mode & 0o777, 0o640);
    assert.equal(cfgBaks(e).length, 1);
    assert.equal(fs.readFileSync(path.join(path.dirname(e.cfgFile), cfgBaks(e)[0]), 'utf8'), cfg0);
    // 2) nginx: sayt yamaldi, zaxira bor, jonli chegara ishlaydi
    const site1 = fs.readFileSync(e.siteFile, 'utf8');
    assert.equal(count(site1, 'location = /auth/v1/token {'), 1);
    assert.equal(count(site1, 'limit_req_zone $iqror_gotrue_token_key'), 1);
    assert.equal(zaxira(e).length, 1);
    assert.match(r.out, /nginx: GoTrue chegarasi qo'shildi .*javoblar o'zgarmadi \(200:400:400:200:200\)/);
    const pw = await many(25, e.port, { method: 'POST', p: '/auth/v1/token?grant_type=password', host: 'api.sinov.invalid' });
    assert.ok(pw.includes(429), 'yamalgan nginx parol so\'rovlarini cheklashi kerak: ' + pw);
    // 3) GoTrue: override, konteyner muhiti, compose loyiha papkasida ishladi
    const ovr = path.join(e.WD, 'docker-compose.override.yml');
    assert.match(fs.readFileSync(ovr, 'utf8'), /^services:\n {2}auth:\n {4}environment:\n {6}GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For$/m);
    const st = e.readState();
    assert.ok(st.containers['supabase-auth'].env.includes('GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For'));
    const ups = st.calls.filter(x => x[0] === 'up');
    assert.equal(ups.length, 1);
    assert.equal(ups[0][1], e.WD);
    assert.deepEqual(ups[0].slice(2), ['-p', 'supabase', '-f', path.join(e.WD, 'docker-compose.yml'), '-f', ovr, 'up', '-d', '--no-deps', '--pull', 'never', 'auth']);
    assert.ok(!st.calls.some(x => x[0] === 'restart'), 'IP o\'zgarmasa Kong qayta ishga tushmaydi');
    // 4) telefon tekshiruvi: so'rov auth_uid_by_email bilan, ro'yxat faqat egasiga o'qiladigan faylda
    const sql = st.calls.filter(x => x[0] === 'exec').map(x => x[1]).join('\n');
    assert.match(sql, /public\.auth_uid_by_email\(u\.phone \|\| '@phone\.sinov\.invalid'\)/);
    assert.match(sql, /\^998\[0-9\]\{9\}\$/);
    const outs = fs.readdirSync(path.join(e.T, 'home')).filter(f => f.startsWith('iqror-telefon-tekshiruv-'));
    assert.equal(outs.length, 1);
    assert.equal(fs.statSync(path.join(e.T, 'home', outs[0])).mode & 0o777, 0o600);
    assert.match(r.out, /2 ta qatorda telefon boshqa hisobniki/);
    // 5) xizmatlar
    assert.match(r.out, /iqror-auth — ishlayapti/);

    // qayta ishga tushirish: hammasi «allaqachon», yangi zaxira / qayta yaratish yo'q
    const again = await e.run('--yes');
    assert.equal(again.code, 0, again.out);
    assert.match(again.out, /gotrueUrl allaqachon/);
    assert.match(again.out, /GoTrue chegarasi allaqachon bor/);
    assert.match(again.out, /GOTRUE_RATE_LIMIT_HEADER allaqachon X-Forwarded-For/);
    assert.equal(cfgBaks(e).length, 1);
    assert.equal(zaxira(e).length, 1);
    assert.equal(fs.readFileSync(e.siteFile, 'utf8'), site1);
    assert.equal(e.readState().calls.filter(x => x[0] === 'up').length, 1);
  } finally { await e.close(); }
});

test('server-1215.sh: auth-server yangi sozlama bilan ishlamasa — config qaytariladi, GoTrue qadami o\'tkaziladi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({ auth_bad: true });
  try {
    const cfg0 = fs.readFileSync(e.cfgFile, 'utf8');
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /iqror-auth yangi sozlama bilan ishga tushmadi — config\.json qaytarildi/);
    assert.equal(fs.readFileSync(e.cfgFile, 'utf8'), cfg0);
    assert.match(r.out, /1-qadam \(auth gotrueUrl → Kong\) amalda emas/);
    assert.ok(!fs.existsSync(path.join(e.WD, 'docker-compose.override.yml')));
    assert.equal(e.readState().calls.filter(x => x[0] === 'up').length, 0);
    // nginx qadami mustaqil — bajarildi
    assert.match(r.out, /nginx: GoTrue chegarasi qo'shildi/);
  } finally { await e.close(); }
});

test('server-1215.sh: nginx\'dan keyin API javoblari o\'zgarsa — sayt fayli qaytariladi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({ break_after_reload: true });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /nginx'dan keyin API javoblari o'zgardi \(200:400:400:200:200 → 200:400:400:200:503\) — o'zgarish qaytarildi/);
    assert.equal(fs.readFileSync(e.siteFile, 'utf8'), e.site);
    assert.equal(zaxira(e).length, 1);
    assert.ok(e.readState().calls.filter(x => x[0] === 'systemctl' && x[2] === 'nginx').length >= 2, 'qaytarishdan keyin ham qayta yuklanadi');
  } finally { await e.close(); }
});

test('server-1215.sh: CDN ortida — nginx o\'zgartirilmaydi (Kong\'ning «Via: kong» sarlavhasi CDN hisoblanmaydi)', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({ cdn: true });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /CDN \/ tashqi proksi ortida/);
    assert.equal(fs.readFileSync(e.siteFile, 'utf8'), e.site);
    assert.deepEqual(zaxira(e), []);
  } finally { await e.close(); }
});

test('server-1215.sh: GoTrue yangi muhit bilan yiqilsa — yangi override olib tashlanadi, avvalgi holat qayta yaratiladi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({ crash: true });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /GoTrue yangi muhit bilan ishga tushmadi — override avvalgi holatiga qaytarildi/);
    assert.ok(!fs.existsSync(path.join(e.WD, 'docker-compose.override.yml')));
    const st = e.readState();
    assert.ok(!st.containers['supabase-auth'].env.some(x => x.startsWith('GOTRUE_RATE_LIMIT_HEADER=')));
    assert.equal(st.containers['supabase-auth'].health, 'healthy');
    const ups = st.calls.filter(x => x[0] === 'up');
    assert.equal(ups.length, 2);
    assert.ok(!ups[1].some(x => x.includes('override')), 'qaytarish override\'siz');
  } finally { await e.close(); }
});

test('server-1215.sh: GoTrue IP\'si o\'zgarsa — Kong qayta ishga tushiriladi (DNS keshi)', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({ ip_change: true });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /GoTrue qayta yaratildi: GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For .*Kong qayta ishga tushirildi/);
    assert.deepEqual(e.readState().calls.filter(x => x[0] === 'restart'), [['restart', 'supabase-kong']]);
  } finally { await e.close(); }
});

test('server-1215.sh: baza relizi 58 dan eski — hech narsa qilinmaydi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({});
  try {
    const st = e.readState(); st.ver = '57'; fs.writeFileSync(path.join(e.T, 'state.json'), JSON.stringify(st));
    const r = await e.run('--yes');
    assert.equal(r.code, 1);
    assert.match(r.out, /Bazadagi moliya relizi: 57 \(kerak: 58 yoki yangiroq\)/);
    assert.equal(fs.readFileSync(e.siteFile, 'utf8'), e.site);
    assert.deepEqual(cfgBaks(e), []);
  } finally { await e.close(); }
});

test('server-1215.sh: bitta domen (sayt + Supabase regex joylari) — nginx qadami bajariladi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({}, { site: (host, kport) => singleDomain(host, { kong: '127.0.0.1:' + kport }) });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /nginx: GoTrue chegarasi qo'shildi .*javoblar o'zgarmadi \(200:400:400:200:200\)/);
    const t = fs.readFileSync(e.siteFile, 'utf8');
    assert.ok(t.indexOf('location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$ {') < t.indexOf('location ~ ^/auth/v1/(.*)$ {'));
    const pw = await many(25, e.port, { method: 'POST', p: '/auth/v1/token?grant_type=password', host: 'api.sinov.invalid' });
    assert.ok(pw.includes(429), 'parol so\'rovlari cheklanishi kerak: ' + pw);
  } finally { await e.close(); }
});

test('server-1215.sh: tanilmagan /auth/ ko\'rinishi — o\'zgartirmaydi, sabab va joylar ro\'yxatini ko\'rsatadi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({}, { site: (host, kport) => singleDomain(host, { kong: '127.0.0.1:' + kport,
    auth: '    location /auth/ {\n        proxy_pass http://127.0.0.1:' + kport + '/;\n    }' }) });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /blokida GoTrue joyi tanilmadi \(proxy_pass URI qismi bilan \(\/\)\) — o'tkazildi; qo'lda: nginx\.conf\.example \(0b\)\. Joylar: \/auth\/v1\/token → location \/auth\/; joylar: .*location \/auth\/ \[proxy_pass http:\/\/127\.0\.0\.1:\d+\/\]/);
    assert.equal(fs.readFileSync(e.siteFile, 'utf8'), e.site);
    assert.deepEqual(zaxira(e), []);
  } finally { await e.close(); }
});

// ================================================================= 5) GoTrue override (server-1215-compose.py)
function composeInsert(text) {
  const id = uniq();
  const f = path.join(TMP, 'ovr-' + id), o = path.join(TMP, 'ovr-out-' + id);
  fs.writeFileSync(f, text);
  const r = spawnSync(PY, [COMPOSE, 'insert', '--file', f, '--service', 'auth', '--out', o], { encoding: 'utf8' });
  return { code: r.status, out: (r.stdout || '') + (r.stderr || ''), text: fs.existsSync(o) ? fs.readFileSync(o, 'utf8') : null };
}
const yamlJson = t => JSON.parse(spawnSync(PY, ['-c', 'import json, sys, yaml; print(json.dumps(yaml.safe_load(sys.stdin.read())))'], { input: t, encoding: 'utf8' }).stdout);
const authEnv = y => { const e = ((y.services || {}).auth || {}).environment; return Array.isArray(e) ? Object.fromEntries(e.map(x => x.split('='))) : (e || {}); };

test('compose insert: mavjud override\'ga bitta qator — izohlar saqlanadi; map / ro\'yxat / bo\'sh / yo\'q bo\'limlar; allaqachon bor — 3; tanilmasa — 4',
  { skip: !HAS_YAML && 'python3 + PyYAML yo\'q' }, () => {
    const cases = {
      'faqat kong portlari': '# mahalliy portlar (izoh saqlanadi)\nservices:\n  kong:\n    ports:\n      - 127.0.0.1:8000:8000\n',
      'auth map': 'services:\n  auth:\n    environment:\n      GOTRUE_EXTERNAL_PHONE_ENABLED: "false"\n',
      'auth ro\'yxat': 'services:\n    auth:\n        environment:\n            - GOTRUE_EXTERNAL_PHONE_ENABLED=false\n',
      'ro\'yxat kalit bilan bir xil surilgan': 'services:\n  auth:\n    environment:\n    - GOTRUE_EXTERNAL_PHONE_ENABLED=false\n  kong:\n    image: kong:2.8.1\n',
      'auth environment\'siz': 'services:\n  auth:\n    restart: unless-stopped\n',
      'services yo\'q': 'volumes:\n  db-config:\n',
      'bo\'sh fayl': '',
    };
    for (const [k, t] of Object.entries(cases)) {
      const r = composeInsert(t);
      assert.equal(r.code, 0, k + ': ' + r.out);
      const before = t ? yamlJson(t) || {} : {}, after = yamlJson(r.text);
      assert.equal(authEnv(after).GOTRUE_RATE_LIMIT_HEADER, 'X-Forwarded-For', k);
      // boshqa hamma narsa o'zgarmagan
      const strip = y => { const c = JSON.parse(JSON.stringify(y || {})); const a = (c.services || {}).auth; if (a && a.environment) { if (Array.isArray(a.environment)) a.environment = a.environment.filter(x => !x.startsWith('GOTRUE_RATE_LIMIT_HEADER=')); else delete a.environment.GOTRUE_RATE_LIMIT_HEADER; if (!Object.keys(a.environment).length) delete a.environment; } if (a && !Object.keys(a).length) delete c.services.auth; if (c.services && !Object.keys(c.services).length) delete c.services; return c; };
      assert.deepEqual(strip(after), strip(before), k);
      if (t.startsWith('#')) assert.ok(r.text.startsWith('# mahalliy portlar (izoh saqlanadi)\n'), k);
      assert.equal(composeInsert(r.text).code, 3, k + ': ikkinchi marta — allaqachon bor');
    }
    for (const [k, t] of Object.entries({
      'inline services': 'services: {auth: {image: x}}\n',
      'inline environment': 'services:\n  auth:\n    environment: {A: b}\n',
      'anchor': 'services:\n  auth:\n    environment: *env\n',
      'tab': 'services:\n\tauth:\n\t\timage: x\n',
    })) assert.equal(composeInsert(t).code, 4, k);
  });

test('compose verify: faqat bitta kalit qo\'shilgan bo\'lsa — 0 (PENDING — boshqa xizmatlar); boshqa farq — 5 (qiymatsiz, faqat nomlar)', { skip: !PY && 'python3 yo\'q' }, () => {
  const base = { name: 'supabase', services: { auth: { image: 'g:1', environment: { A: 'sir-qiymat' } }, kong: { image: 'k:1' } } };
  const withPorts = JSON.parse(JSON.stringify(base)); withPorts.services.kong.ports = [{ target: 8000, published: '8000', host_ip: '127.0.0.1' }];
  const add = c => { const x = JSON.parse(JSON.stringify(c)); x.services.auth.environment.GOTRUE_RATE_LIMIT_HEADER = 'X-Forwarded-For'; return x; };
  const run = (c0, c1, c2) => {
    const fs3 = [c0, c1, c2].map(c => { const f = path.join(TMP, 'cj-' + uniq()); fs.writeFileSync(f, JSON.stringify(c)); return f; });
    const r = spawnSync(PY, [COMPOSE, 'verify', '--c0', fs3[0], '--c1', fs3[1], '--c2', fs3[2], '--service', 'auth'], { encoding: 'utf8' });
    return { code: r.status, out: r.stdout + r.stderr };
  };
  assert.deepEqual(run(base, base, add(base)), { code: 0, out: "PENDING=''\n" });
  assert.deepEqual(run(base, withPorts, add(withPorts)), { code: 0, out: 'PENDING=kong\n' });
  const other = JSON.parse(JSON.stringify(base)); other.services.auth.environment.B = '1';
  let r = run(base, other, add(other));
  assert.equal(r.code, 5); assert.match(r.out, /boshqa jihatdan ham o'zgartiradi: environment\.B/);
  const wrong = add(base); wrong.services.auth.environment.GOTRUE_RATE_LIMIT_HEADER = 'X-Real-IP';
  r = run(base, base, wrong);
  assert.equal(r.code, 5); assert.match(r.out, /kutilganidan farq qiladi: environment\.GOTRUE_RATE_LIMIT_HEADER/);
  const img = add(base); img.services.auth.image = 'g:2';
  assert.match(run(base, base, img).out, /kutilganidan farq qiladi: image/);
  const kong2 = add(base); kong2.services.kong.image = 'k:2';
  assert.match(run(base, base, kong2).out, /boshqa bo'limlar o'zgaradi: services/);
  assert.ok(!r.out.includes('sir-qiymat'), 'qiymatlar chiqarilmaydi');
});

test('server-1215.sh: mavjud override (kong portlari) — bitta qator qo\'shiladi, izoh saqlanadi, zaxira; boshqa xizmat haqida eslatma', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const OV = '# mahalliy portlar\nservices:\n  kong:\n    ports:\n      - 127.0.0.1:8000:8000\n';
  const e = await e2eEnv({}, { override: OV });
  try {
    const c = await e.run('--check');
    assert.equal(c.code, 0, c.out);
    assert.match(c.out, /\(tekshiruv\) mavjud .*docker-compose\.override\.yml ga bitta qator qo'shiladi/);
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    const ovr = path.join(e.WD, 'docker-compose.override.yml');
    const t = fs.readFileSync(ovr, 'utf8');
    assert.ok(t.startsWith('# mahalliy portlar\nservices:\n  auth:\n    environment:\n      GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For\n  kong:\n'), t);
    assert.equal(fs.statSync(ovr).mode & 0o777, 0o640, 'ruxsat saqlanadi');
    const baks = fs.readdirSync(e.WD).filter(f => f.startsWith('docker-compose.override.yml.bak-1215-'));
    assert.equal(baks.length, 1);
    assert.equal(fs.readFileSync(path.join(e.WD, baks[0]), 'utf8'), OV);
    const st = e.readState();
    assert.ok(st.containers['supabase-auth'].env.includes('GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For'));
    assert.equal(st.containers['supabase-auth'].labels['com.docker.compose.project.config_files'], path.join(e.WD, 'docker-compose.yml') + ',' + ovr);
    assert.match(r.out, /GoTrue qayta yaratildi: GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For \(.*; zaxira: .*bak-1215-/);
    assert.match(r.out, /eslatma: .*boshqa xizmatlarni ham o'zgartiradi \(kong\)/);
    const again = await e.run('--yes');
    assert.equal(again.code, 0, again.out);
    assert.match(again.out, /GOTRUE_RATE_LIMIT_HEADER allaqachon X-Forwarded-For/);
  } finally { await e.close(); }
});

test('server-1215.sh: override auth\'ni boshqa jihatdan ham o\'zgartirsa — tegilmaydi (faqat kalit nomlari ko\'rsatiladi)', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const OV = 'services:\n  auth:\n    environment:\n      GOTRUE_SMTP_PASS: sir-parol\n';
  const e = await e2eEnv({}, { override: OV });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /compose tekshiruvi o'tmadi \(mavjud override «auth» ni boshqa jihatdan ham o'zgartiradi: environment\.GOTRUE_SMTP_PASS\)/);
    assert.ok(!r.out.includes('sir-parol'), 'qiymat chiqmasligi kerak');
    assert.equal(fs.readFileSync(path.join(e.WD, 'docker-compose.override.yml'), 'utf8'), OV);
    assert.equal(e.readState().calls.filter(x => x[0] === 'up').length, 0);
  } finally { await e.close(); }
});

test('server-1215.sh: override\'da sarlavha allaqachon yozilgan (konteynerga qo\'llanmagan) — fayl o\'zgarmaydi, faqat qayta yaratiladi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const OV = 'services:\n  auth:\n    environment:\n      GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For\n';
  const e = await e2eEnv({}, { override: OV });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.equal(fs.readFileSync(path.join(e.WD, 'docker-compose.override.yml'), 'utf8'), OV);
    assert.deepEqual(fs.readdirSync(e.WD).filter(f => f.includes('.bak-1215-')), []);
    assert.ok(e.readState().containers['supabase-auth'].env.includes('GOTRUE_RATE_LIMIT_HEADER=X-Forwarded-For'));
  } finally { await e.close(); }
});

test('server-1215.sh: mavjud override bilan GoTrue yiqilsa — fayl aynan asliga qaytadi, konteyner avvalgidek', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const OV = '# mahalliy portlar\nservices:\n  kong:\n    ports:\n      - 127.0.0.1:8000:8000\n';
  const e = await e2eEnv({ crash: true }, { override: OV });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /override avvalgi holatiga qaytarildi/);
    assert.equal(fs.readFileSync(path.join(e.WD, 'docker-compose.override.yml'), 'utf8'), OV);
    const st = e.readState();
    assert.ok(!st.containers['supabase-auth'].env.some(x => x.startsWith('GOTRUE_RATE_LIMIT_HEADER=')));
    assert.equal(st.containers['supabase-auth'].labels['com.docker.compose.project.config_files'], path.join(e.WD, 'docker-compose.yml'));
  } finally { await e.close(); }
});

// ================================================================= 6) node-upgrade.sh
const NU = path.join(ROOT, 'migration/deploy/node-upgrade.sh');
test('bash -n: deploy skriptlari sintaksisi (server-1215.sh, node-upgrade.sh, deploy.sh, full-deploy.sh, backup.sh)', () => {
  for (const f of ['migration/deploy/server-1215.sh', 'migration/deploy/node-upgrade.sh', 'deploy.sh', 'migration/deploy/full-deploy.sh', 'migration/deploy/backup.sh']) {
    const r = spawnSync('bash', ['-n', path.join(ROOT, f)], { encoding: 'utf8' });
    assert.equal(r.status, 0, f + ': ' + r.stderr);
  }
});

async function nuEnv(scenario = {}, init = {}) {
  const T = fs.mkdtempSync(path.join(TMP, 'nu-'));
  for (const d of ['bin', 'home', 'apt', 'backups', 'opt/iqror/auth', 'opt/iqror/payments', 'opt/iqror/ai-assistant']) fs.mkdirSync(path.join(T, d), { recursive: true });
  for (const [n, c] of Object.entries({ sudo: FAKE_SUDO, systemctl: FAKE_SYSTEMCTL, ...FAKE_NODE })) fs.writeFileSync(path.join(T, 'bin', n), c, { mode: 0o755 });
  if (init.sources !== false) fs.writeFileSync(path.join(T, 'apt/nodesource.list'), NODESOURCE_LIST);
  const stateFile = path.join(T, 'state.json');
  const v0 = init.version || '20.20.2-1nodesource1';
  fs.writeFileSync(stateFile, JSON.stringify({ scenario, calls: [], version: v0, candidate: v0, pkg: init.pkg || 'nodejs',
    units: init.units || ['iqror-auth', 'iqror-pay', 'iqror-ai'], repo: init.repo || { 20: '20.20.2-1nodesource1', 24: '24.11.1-1nodesource1' } }, null, 1));
  const readState = () => JSON.parse(fs.readFileSync(stateFile, 'utf8'));
  const sick = name => { const st = readState(); return st.scenario.bad === name && st.version.startsWith('24'); };
  const srv = name => http.createServer((q, s) => { if (name === 'iqror-ai') { s.writeHead(sick(name) ? 500 : 200); return s.end('{}'); } s.end(sick(name) ? 'fail' : 'ok'); });
  const sa = srv('iqror-auth'), sp = srv('iqror-pay'), si = srv('iqror-ai');
  const [pa, pp, pi] = [await listen(sa), await listen(sp), await listen(si)];
  fs.writeFileSync(path.join(T, 'opt/iqror/auth/config.json'), JSON.stringify({ authPort: pa, anonKey: 'sinov-anon-kalit' }));
  fs.writeFileSync(path.join(T, 'opt/iqror/payments/config.json'), JSON.stringify({ port: pp }));
  fs.writeFileSync(path.join(T, 'opt/iqror/ai-assistant/config.json'), JSON.stringify({ port: String(pi) }));
  const env = { ...process.env, PATH: path.join(T, 'bin') + ':' + process.env.PATH, HOME: path.join(T, 'home'), FAKE_ROOT: T,
    NODE_BIN: path.join(T, 'bin/node-fake'), APT_SRC: path.join(T, 'apt'), BK_ROOT: path.join(T, 'backups'),
    NO_PROXY: '127.0.0.1,localhost', no_proxy: '127.0.0.1,localhost' };
  delete env.SUDO_USER;
  const run = (...args) => new Promise(resolve => {
    const p = spawn('bash', [NU, ...args], { env, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    p.stdout.on('data', d => { out += d; });
    p.stderr.on('data', d => { out += d; });
    p.on('close', code => resolve({ code, out }));
  });
  const src = () => fs.existsSync(path.join(T, 'apt/nodesource.list')) ? fs.readFileSync(path.join(T, 'apt/nodesource.list'), 'utf8') : null;
  const backups = () => { const d = path.join(T, 'backups'); const b = fs.readdirSync(d); return b.length ? fs.readdirSync(path.join(d, b[0])).sort() : []; };
  return { T, run, readState, src, backups, close: () => { sa.close(); sp.close(); si.close(); } };
}
const NU_SKIP = (!PY || process.platform !== 'linux' || !IS_ROOT) && 'python3 / linux / root kerak';

test('node-upgrade.sh: --check hech narsani o\'zgartirmaydi; bajarish: 20 → 24, zaxira (eski .deb + ombor fayli), xizmatlar Node 24 bilan tekshiriladi', { skip: NU_SKIP, timeout: 120000 }, async () => {
  const e = await nuEnv({}, { units: ['iqror-auth', 'iqror-pay', 'iqror-ai', 'iqror-sheets'] });
  try {
    const c = await e.run('--check');
    assert.equal(c.code, 0, c.out);
    assert.match(c.out, /Reja: Node v20\.20\.2 → 24 LTS \(NodeSource: nodesource\.list — node_20\.x → node_24\.x\)/);
    assert.match(c.out, /tekshiriladi: iqror-auth iqror-pay iqror-ai iqror-sheets/);
    assert.deepEqual(e.readState().calls, []);
    assert.equal(e.src(), NODESOURCE_LIST);
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /✅ Node v20\.20\.2 → v24\.11\.1; xizmatlar ishlayapti: iqror-auth iqror-pay iqror-ai iqror-sheets/);
    const st = e.readState();
    assert.equal(st.version, '24.11.1-1nodesource1');
    assert.match(e.src(), /deb\.nodesource\.com\/node_24\.x nodistro main/);
    assert.deepEqual(e.backups(), ['nodejs_20.20.2-1nodesource1_amd64.deb', 'nodesource.list', 'upgrade.log']);
    assert.deepEqual(st.restarts, [['iqror-auth', '24.11.1-1nodesource1'], ['iqror-pay', '24.11.1-1nodesource1'], ['iqror-ai', '24.11.1-1nodesource1'], ['iqror-sheets', '24.11.1-1nodesource1']]);
    assert.ok(!r.out.includes('sinov-anon-kalit'));
    const again = await e.run('--yes');
    assert.equal(again.code, 0);
    assert.match(again.out, /Node v24\.11\.1 — talab \(22\+\) bajarilgan/);
  } finally { e.close(); }
});

test('node-upgrade.sh: xizmat Node 24 bilan ishlamasa — eski paket (dpkg -i) va ombor qaytariladi, xizmatlar qayta ishga tushadi', { skip: NU_SKIP, timeout: 120000 }, async () => {
  const e = await nuEnv({ bad: 'iqror-pay' });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /❌ iqror-pay Node v24\.11\.1 bilan ishlamadi — Node v20\.20\.2 ga qaytarildi/);
    const st = e.readState();
    assert.equal(st.version, '20.20.2-1nodesource1');
    assert.equal(e.src(), NODESOURCE_LIST);
    assert.ok(st.calls.some(x => x[0] === 'dpkg-i' && x[1] === '20.20.2-1nodesource1'));
    assert.deepEqual(st.restarts.slice(-3), [['iqror-auth', '20.20.2-1nodesource1'], ['iqror-pay', '20.20.2-1nodesource1'], ['iqror-ai', '20.20.2-1nodesource1']]);
  } finally { e.close(); }
});

test('node-upgrade.sh: o\'rnatish xatosi / omborda 24 yo\'q / eski paket yuklanmadi — Node va ombor o\'zgarmaydi', { skip: NU_SKIP, timeout: 120000 }, async () => {
  let e = await nuEnv({ install_fail: true });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /Node 24 o'rnatilmadi .* — Node v20\.20\.2 ga qaytarildi/);
    assert.equal(e.readState().version, '20.20.2-1nodesource1');
    assert.equal(e.src(), NODESOURCE_LIST);
  } finally { e.close(); }
  e = await nuEnv({}, { repo: { 20: '20.20.2-1nodesource1' } });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /node_24\.x paketi topilmadi \(Candidate: 20\.20\.2-1nodesource1\) — ombor qaytarildi, Node o'zgarmadi/);
    assert.equal(e.src(), NODESOURCE_LIST);
    assert.ok(!e.readState().calls.some(x => x[0] === 'install'));
  } finally { e.close(); }
  e = await nuEnv({ no_download: true });
  try {
    const r = await e.run('--yes');
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /eski paket \(nodejs 20\.20\.2-1nodesource1\) zaxiraga yuklab olinmadi/);
    assert.equal(e.src(), NODESOURCE_LIST);
    assert.ok(!e.readState().calls.some(x => x[0] === 'update' || x[0] === 'install'));
  } finally { e.close(); }
});

test('node-upgrade.sh: Node 22+ / apt paketi emas / NodeSource ombori yo\'q — tegilmaydi (0)', { skip: NU_SKIP, timeout: 120000 }, async () => {
  for (const [init, re] of [
    [{ version: '22.21.0-1nodesource1' }, /Node v22\.21\.0 — talab \(22\+\) bajarilgan, yangilash shart emas/],
    [{ pkg: 'none' }, /«nodejs» apt paketidan emas/],
    [{ sources: false }, /NodeSource ombori .* topilmadi — avtomatik yangilanmaydi/],
  ]) {
    const e = await nuEnv({}, init);
    try {
      const r = await e.run('--yes');
      assert.equal(r.code, 0, r.out);
      assert.match(r.out, re);
      assert.deepEqual(e.readState().calls, []);
    } finally { e.close(); }
  }
});

test('server-1215.sh: Node 20 — 5-qadam node-upgrade.sh bilan 24 ga yangilaydi', { skip: E2E_SKIP, timeout: 240000 }, async () => {
  const e = await e2eEnv({}, { node: true });
  try {
    const c = await e.run('--check');
    assert.equal(c.code, 0, c.out);
    assert.match(c.out, /│ ==> Reja: Node v20\.20\.2 → 24 LTS/);
    assert.match(c.out, /\(tekshiruv\) Node v20\.20\.2 → 24 LTS \(node-upgrade\.sh, reja yuqorida\)/);
    assert.equal(e.readState().version, '20.20.2-1nodesource1');
    const r = await e.run('--yes');
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /✅ Node v20\.20\.2 → v24\.11\.1 \(node-upgrade\.sh\)/);
    assert.equal(e.readState().version, '24.11.1-1nodesource1');
  } finally { await e.close(); }
});
