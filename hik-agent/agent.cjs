#!/usr/bin/env node
/**
 * hik-agent/agent.cjs — maktab kompyuteridagi Face ID agenti.
 * -------------------------------------------------------------------
 * Nima uchun: Face ID qurilmasi (Hikvision) maktab ichki tarmog'ida — server unga yeta olmaydi. Agent maktabdagi doim yoqiq
 *   kompyuterda ishlaydi: har bir necha soniyada serverdan (/authapi/hik-agent-next) navbatdagi vazifani so'raydi, uni qurilmada
 *   bajaradi (xodimni qo'shish / yuzini yozish / o'chirish) va natijani qaytaradi (/authapi/hik-agent-done).
 *   Faqat CHIQUVCHI ulanish (kompyuter → server): routerda port ochish shart emas. Qurilma paroli faqat shu kompyuterdagi config.json'da.
 * Ishga tushirish (Node.js 18+):  cd hik-agent && cp config.example.json config.json (to'ldiring) && node agent.cjs
 *   Bir marta tekshirish:          node agent.cjs --check     (qurilma va serverga ulanishni tekshiradi, vazifa olmaydi)
 * MAXFIYLIK: yuz rasmi, qurilma paroli va agent kaliti hech qachon jurnalga yozilmaydi.
 */
'use strict';
const fs = require('fs');
const path = require('path');
const { makeIsapi } = require('../server/hik-isapi.cjs');
const { runJob } = require('../server/hik-enroll.cjs');

const log = (...a) => console.log(new Date().toISOString(), ...a);
const sleep = ms => new Promise(r => setTimeout(r, ms));

function loadConfig(file) {
  const cfg = JSON.parse(fs.readFileSync(file, 'utf8'));
  const bad = [];
  if (!/^https:\/\//.test(String(cfg.server || '')) && !/^http:\/\/(127\.0\.0\.1|localhost)(:|\/|$)/.test(String(cfg.server || ''))) bad.push('server (https://… bo‘lishi kerak)');
  if (String(cfg.agentKey || '').trim().length < 24 || /MAXFIY|SERVERDAGI/.test(String(cfg.agentKey))) bad.push('agentKey');
  if (!cfg.device || !cfg.device.url || !cfg.device.user || !cfg.device.password || /MAXFIY/.test(String(cfg.device.password))) bad.push('device.url / user / password');
  if (bad.length) throw new Error('config.json to‘ldirilmagan: ' + bad.join(', '));
  return cfg;
}

function makeAgent(cfg, deps) {
  deps = deps || {};
  const dev = deps.dev || makeIsapi(cfg.device);
  const fetchFn = deps.fetch || globalThis.fetch;
  const base = String(cfg.server).replace(/\/+$/, '');
  const key = String(cfg.agentKey).trim();
  let health = null, healthAt = 0;

  async function post(route, body) {
    const ctl = new AbortController(); const t = setTimeout(() => ctl.abort(), 30e3);
    try {
      const r = await fetchFn(base + '/' + route, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(Object.assign({ agentKey: key }, body)), signal: ctl.signal });
      let j = null; try { j = await r.json(); } catch (_) {}
      return { status: r.status, body: j };
    } finally { clearTimeout(t); }
  }
  async function checkDevice() {
    const r = await dev.info().catch(e => ({ ok: false, error: String(e && e.message || e) }));
    health = r.ok ? { ok: true, model: r.model || '' } : { ok: false, error: r.error || 'qurilmaga ulanib bo‘lmadi' };
    healthAt = Date.now();
    return health;
  }
  // Bitta aylanish: vazifa so'rash → bajarish → natija. Qaytaradi: 'job' | 'idle' | 'error'.
  async function tick() {
    const healthMs = Math.max(1, Number(cfg.healthMin) || 5) * 60e3;
    const body = {};
    if (!health || Date.now() - healthAt > healthMs) body.health = await checkDevice();
    let r;
    try { r = await post('hik-agent-next', body); } catch (e) { log('⚠ serverga ulanib bo‘lmadi:', String(e && e.message || e).slice(0, 120)); return 'error'; }
    if (r.status === 401 || r.status === 403 || r.status === 404) { log('❌ server agentni qabul qilmadi (HTTP ' + r.status + '): agentKey yoki serverdagi hik.agentSecret / agentAllowIps ni tekshiring.'); return 'error'; }
    if (!r.body || !r.body.ok) { log('⚠ server javobi xato (HTTP ' + r.status + ')'); return 'error'; }
    const job = r.body.job;
    if (!job) return 'idle';
    log(`vazifa ${job.id}: ${job.op === 'delete' ? 'o‘chirish' : 'qo‘shish/yangilash'} — ID ${job.employeeNo}`);
    let res;
    try { res = await runJob(dev, job); } catch (e) { res = { ok: false, code: 'exception', error: 'Agentda kutilmagan xato.' }; log('runJob xato:', String(e && e.message).slice(0, 120)); }
    if (res.code === 'auth') health = { ok: false, error: res.error };   // parol xato — keyingi so'rovda serverga bildiriladi
    const result = { ok: !!res.ok, code: res.code || '', error: res.error || '', created: !!res.created, deviceName: res.deviceName || undefined };
    for (let i = 0; i < 3; i++) {
      try { const d = await post('hik-agent-done', { jobId: job.id, result }); if (d.body && d.body.ok) break; } catch (_) {}
      await sleep(2000 * (i + 1));
    }
    log(`vazifa ${job.id}: ${res.ok ? 'bajarildi ✓' : 'xato — ' + (res.code || '') + ' ' + String(res.error || '').slice(0, 120)}`);
    return 'job';
  }
  return { tick, checkDevice, post };
}

async function main() {
  const file = path.join(__dirname, process.env.HIK_AGENT_CONFIG || 'config.json');
  let cfg;
  try { cfg = loadConfig(file); } catch (e) { console.error('❌', e.message); process.exit(1); }
  const A = makeAgent(cfg);
  if (process.argv.includes('--check')) {
    const h = await A.checkDevice();
    console.log(h.ok ? `✓ qurilma javob berdi${h.model ? ' (' + h.model + ')' : ''}` : '❌ qurilma: ' + h.error);
    const r = await A.post('hik-agent-next', { health: h, peek: true }).catch(e => ({ status: 0, err: e }));
    // peek: server vazifa bermaydi — faqat kalit / IP to'g'riligini tekshiradi.
    console.log(r.status === 200 && r.body && r.body.ok ? '✓ server agentni qabul qildi' : '❌ server: HTTP ' + r.status);
    process.exit(h.ok && r.status === 200 ? 0 : 2);
  }
  log('Face ID agenti ishga tushdi. Server:', cfg.server, '| qurilma:', cfg.device.url);
  const poll = Math.max(2, Number(cfg.pollSec) || 5) * 1000;
  let backoff = poll;
  for (;;) {
    const r = await A.tick();
    if (r === 'job') { backoff = poll; continue; }          // navbatda yana bo'lishi mumkin — darhol keyingisi
    backoff = r === 'error' ? Math.min(backoff * 2, 5 * 60e3) : poll;
    await sleep(backoff);
  }
}

if (require.main === module) main();
module.exports = { makeAgent, loadConfig };
