// =====================================================================
// hik-admin.test.cjs — Face ID qurilmasiga xodimni admin paneldan qo'shish / o'chirish (auth/hik-admin.cjs),
//   navbat (server/hik-enroll.cjs) va maktab agenti (hik-agent/agent.cjs). TARMOQSIZ: soxta Supabase (_fake.cjs, qat'iy ustunlar)
//   va SOXTA qurilma (server/_hik-mock-device.cjs). Haqiqiy qurilma / server ishlatilmaydi.
//   Asosiy talablar: faqat Direktor/HR; yuz rasmi va qurilma paroli hech bir javobda chiqmaydi; vazifa tugagach rasm bazadan o'chadi;
//   qurilmadagi boshqa odam ustiga yozilmaydi; yangi Kamera ID kartaga faqat muvaffaqiyatdan keyin yoziladi.
//   Ishga tushirish: node hik-admin.test.cjs
// =====================================================================
'use strict';
const { makeFake } = require('./_fake.cjs');
const { makeHikAdmin } = require('./hik-admin.cjs');
const { makeAgent } = require('../hik-agent/agent.cjs');
const { makeIsapi } = require('../server/hik-isapi.cjs');
const { startMockDevice, fakeJpeg } = require('../server/_hik-mock-device.cjs');

let pass = 0, failN = 0;
function ok(name, cond) { if (cond) pass++; else { failN++; console.log('  ✗', name); } }
const DEV_PASS = 'dev-PAROL-9f8e7d';
const AGENT_KEY = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4';
const PHOTO = fakeJpeg(30000).toString('base64');
const leaks = o => { const s = JSON.stringify(o); return s.includes(DEV_PASS) || s.includes(AGENT_KEY) || s.includes(PHOTO.slice(100, 160)); };

function setup(hikCfg, extra) {
  const state = {
    users: [{ id: 'u-dir', role: 'director', status: 'active' }, { id: 'u-hr', role: 'hr', status: 'active' },
            { id: 'u-acc', role: 'accountant', status: 'active' }, { id: 'u-hr2', role: 'hr', status: 'blocked' }],
    staff: [{ id: 's1', name: 'Karimova Dilnoza', cameraId: '', payStatus: '' },
            { id: 's2', name: 'Toshev Bekzod', cameraId: '12', payStatus: '' },
            { id: 's3', name: 'Chiqqan Xodim', cameraId: '33', payStatus: 'chiqdi' },
            { id: 's4', name: 'Takror', cameraId: '40', payStatus: '' }],
    teachers: [{ id: 't1', name: 'Rahimov Anvar', cameraId: null, payStatus: '' }, { id: 't2', name: 'Boshqa', cameraId: '40', payStatus: '' }],
    students: [{ id: 'st1', name: 'Bola', cameraId: '20' }],
    staff_checkins: [{ id: 'c1', personId: '25', name: 'x', day: '2026-12-20', ts: '2026-12-20T03:00:00Z', status: 'in' }],
    hik_enroll_jobs: [],
  };
  Object.assign(state, extra || {});
  const fake = makeFake(state);
  const num = v => /^\d{1,9}$/.test(String(v == null ? '' : v).trim()) ? Number(String(v).trim()) : 0;
  const sb = Object.assign({}, fake, { rpc: async (fn, p) => {
    if (fn !== 'hik_next_employee_no') return fake.rpc(fn, p);
    let m = 0;
    for (const t of ['students', 'teachers', 'staff']) for (const r of state[t] || []) m = Math.max(m, num(r.cameraId));
    for (const r of state.staff_checkins || []) m = Math.max(m, num(r.personId));
    for (const r of state.hik_enroll_jobs || []) m = Math.max(m, num(r.employeeNo));
    return { data: m + 1, error: null };
  } });
  let t = Date.parse('2026-12-23T08:00:00Z');
  const clock = { now: () => (t += 1), add: ms => { t += ms; } };   // har chaqiruvda +1 ms (haqiqiy vaqt kabi)
  const verifyUser = async jwt => jwt === 'bad' ? null : jwt === 'down' ? { unavailable: true } : { uid: jwt };
  const logs = [];
  const H = makeHikAdmin({ sb, verifyUser, hikCfg, now: clock.now, log: (...a) => logs.push(a.join(' ')) });
  return { state, H, clock, logs, sb };
}

(async () => {
  // ---------------- o'chiq ----------------
  {
    const { H } = setup({});
    ok('sozlanmagan: mode off', H.mode === 'off');
    const s = await H.status({ jwt: 'u-dir' });
    ok('holat: off, ready false', s.ok && s.mode === 'off' && s.ready === false);
    const e = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1', photo: PHOTO });
    ok('off: qo‘shish rad', !e.ok && /ulanmagan/.test(e.error));
    const w = setup({ agentSecret: 'AGENT_KALITI (≥24 belgi) — MAXFIY' });
    ok('namunadagi agent kaliti — off', w.H.mode === 'off' && w.logs.some(l => /agentSecret/.test(l)));
    ok('qisqa agent kaliti — off', setup({ agentSecret: 'abc123' }).H.mode === 'off');
  }

  // ---------------- to'g'ridan-to'g'ri rejim ----------------
  const M = await startMockDevice({ password: DEV_PASS });
  M.users.set('26', { employeeNo: '26', name: 'Saytda yo‘q odam' });   // qurilmada bor, saytda yo'q
  {
    const { state, H } = setup({ device: { url: M.url, user: 'admin', password: DEV_PASS, timeoutMs: 3000 } });
    ok('direct rejim', H.mode === 'direct');
    // Rollar
    ok('JWT yo‘q — 401', (await H.status({})).httpStatus === 401);
    ok('seans eskirgan — 401', (await H.status({ jwt: 'bad' })).httpStatus === 401);
    ok('auth ishlamayapti — 503', (await H.status({ jwt: 'down' })).httpStatus === 503);
    ok('hisobchi — 403', (await H.enroll({ jwt: 'u-acc', refType: 'staff', refId: 's1', photo: PHOTO })).httpStatus === 403);
    ok('bloklangan HR — 403', (await H.remove({ jwt: 'u-hr2', refType: 'staff', refId: 's2' })).httpStatus === 403);
    const st = await H.status({ jwt: 'u-hr', ping: true });
    ok('HR holat + qurilma ping', st.ok && st.ready && st.device && st.device.online && st.device.model === 'DS-K1T341AM' && !leaks(st));

    // Tekshiruvlar
    ok('rasm yo‘q — 400', (await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1' })).httpStatus === 400);
    ok('rasm JPEG emas — 400', (await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1', photo: Buffer.alloc(5000, 7).toString('base64') })).httpStatus === 400);
    ok('rasm katta — 400', (await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1', photo: fakeJpeg(220 * 1024).toString('base64') })).httpStatus === 400);
    ok('noma’lum tur — 400', (await H.enroll({ jwt: 'u-dir', refType: 'student', refId: 'st1', photo: PHOTO })).httpStatus === 400);
    ok('karta yo‘q — 404', (await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 'zz', photo: PHOTO })).httpStatus === 404);
    ok('ishdan chiqqan — qo‘shilmaydi', /chiqqan/.test((await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's3', photo: PHOTO })).error || ''));
    const dup = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's4', photo: PHOTO });
    ok('Kamera ID boshqa kartada — 409, qurilmaga tegilmaydi', dup.httpStatus === 409 && /o‘qituvchi/.test(dup.error) && !M.users.has('40'));

    // Yangi xodim (Kamera ID yo'q): bo'sh raqam = max(20, 12, 33, 40, 25)+1 = 41
    const callsBefore = M.calls.length;
    const e1 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1', photo: 'data:image/jpeg;base64,' + PHOTO });
    ok('yangi xodim qo‘shildi (41)', e1.ok && e1.done && e1.employeeNo === '41' && e1.fresh && e1.created && e1.cameraIdSet);
    ok('qurilmada ism va yuz bor', M.users.get('41') && M.users.get('41').name === 'Karimova Dilnoza' && M.faces.get('41') && M.faces.get('41').bytes === 30000);
    ok('kartaga Kamera ID yozildi', state.staff.find(x => x.id === 's1').cameraId === '41');
    const j1 = state.hik_enroll_jobs.find(j => j.employeeNo === '41');
    ok('vazifa done, rasm bazadan o‘chdi', j1 && j1.status === 'done' && j1.photo === null && j1.createdBy === 'u-dir');
    ok('javobda parol/rasm yo‘q', !leaks(e1) && M.calls.length > callsBefore);

    // Mavjud Kamera ID (12): qurilmada yo'q — yaratiladi, fresh emas
    const e2 = await H.enroll({ jwt: 'u-hr', refType: 'staff', refId: 's2', photo: PHOTO });
    ok('mavjud Kamera ID bilan qo‘shish', e2.ok && e2.employeeNo === '12' && !e2.fresh && M.users.get('12').name === 'Toshev Bekzod');
    // Qayta yuborish — yangilanadi (yuz almashadi)
    const e3 = await H.enroll({ jwt: 'u-hr', refType: 'staff', refId: 's2', photo: fakeJpeg(20000).toString('base64') });
    ok('qayta yuborish — yangilandi, yangi odam yaratilmadi', e3.ok && e3.created === false && M.faces.get('12').bytes === 20000);

    // O'qituvchi: bo'sh raqam 42 qurilmada boshqa odamda bo'lsa — ustiga yozilmaydi, keyingisi olinadi
    M.users.set('42', { employeeNo: '42', name: 'Qurilmadagi begona' });
    const e4 = await H.enroll({ jwt: 'u-dir', refType: 'teacher', refId: 't1', photo: PHOTO });
    ok('band raqam o‘tkazib yuborildi (43)', e4.ok && e4.employeeNo === '43' && M.users.get('42').name === 'Qurilmadagi begona' && M.users.get('43').name === 'Rahimov Anvar');
    ok('o‘qituvchi kartasiga 43', state.teachers.find(x => x.id === 't1').cameraId === '43');
    ok('band urinish failed/taken sifatida qoldi', state.hik_enroll_jobs.some(j => j.employeeNo === '42' && j.status === 'failed' && j.errorCode === 'taken' && j.photo === null));

    // Holat: oxirgi vazifalar
    const s2 = await H.status({ jwt: 'u-dir', refs: [{ refType: 'staff', refId: 's1' }, { refType: 'teacher', refId: 't1' }] });
    ok('holat: oxirgi vazifa', s2.jobs['staff:s1'].status === 'done' && s2.jobs['teacher:t1'].employeeNo === '43' && !leaks(s2) && !('photo' in s2.jobs['staff:s1']));

    // O'chirish
    ok('Kamera ID yo‘q — o‘chirish rad', (await H.remove({ jwt: 'u-dir', refType: 'staff', refId: 'zz' })).httpStatus === 404);
    ok('takroriy Kamera ID — o‘chirish rad', (await H.remove({ jwt: 'u-dir', refType: 'staff', refId: 's4' })).httpStatus === 409);
    const r1 = await H.remove({ jwt: 'u-dir', refType: 'staff', refId: 's1' });
    ok('qurilmadan o‘chirildi', r1.ok && r1.done && !M.users.has('41') && !M.faces.has('41'));
    ok('karta Kamera ID saqlanadi (davomat tarixi uchun)', state.staff.find(x => x.id === 's1').cameraId === '41');
    ok('saytda yo‘q odam (26) tegilmagan', M.users.has('26'));

    // Kartadagi Kamera ID shu orada o'zgargan — eskisi ustiga yozilmaydi
    state.staff.push({ id: 's5', name: 'Yangi Xodim', cameraId: '', payStatus: '' });
    const origUpdate = null; // (to'g'ridan-to'g'ri rejimda tekshirish qiyin — agent rejimida tekshiriladi)
    void origUpdate;
  }

  // Parol xato
  {
    const { H } = setup({ device: { url: M.url, user: 'admin', password: 'xato-parol', timeoutMs: 3000 } });
    const r = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's2', photo: PHOTO });
    ok('qurilma paroli xato — 502, tushunarli xabar', !r.ok && r.httpStatus === 502 && r.code === 'auth' && /parol/.test(r.error) && !leaks(r));
  }

  // ---------------- agent rejimi ----------------
  const MA = await startMockDevice({ password: DEV_PASS });
  {
    const { state, H, clock } = setup({ agentSecret: AGENT_KEY, agentAllowIps: ['203.0.113.7'] });
    ok('agent rejim', H.mode === 'agent');
    // Agentning fetch'i to'g'ridan-to'g'ri handlerlarga (nginx/HTTP o'rnida)
    const route = { 'hik-agent-next': H.agentNext, 'hik-agent-done': H.agentDone };
    let agentIp = '203.0.113.7';
    const sent = [];
    const fakeFetch = async (url, opt) => {
      const seg = url.split('/').pop(); const body = JSON.parse(opt.body); body._ip = agentIp; sent.push(seg);
      const out = await route[seg](body);
      return { status: out.httpStatus || 200, json: async () => out };
    };
    const agent = makeAgent({ server: 'https://iqroacademy.uz/authapi', agentKey: AGENT_KEY, device: { url: MA.url, user: 'admin', password: DEV_PASS }, healthMin: 5 },
      { dev: makeIsapi({ url: MA.url, user: 'admin', password: DEV_PASS, timeoutMs: 3000 }), fetch: fakeFetch });

    ok('noto‘g‘ri kalit — 401', (await H.agentNext({ agentKey: 'x'.repeat(40), _ip: '203.0.113.7' })).httpStatus === 401);
    ok('boshqa IP — 403', (await H.agentNext({ agentKey: AGENT_KEY, _ip: '198.51.100.1' })).httpStatus === 403);
    const st0 = await H.status({ jwt: 'u-dir' });
    ok('agent hali ulanmagan — offline', st0.mode === 'agent' && st0.agent.online === false);
    ok('bo‘sh navbat — idle', (await agent.tick()) === 'idle');
    const st1 = await H.status({ jwt: 'u-dir' });
    ok('agent onlayn, qurilma holati keldi', st1.agent.online && st1.agent.device && st1.agent.device.ok && st1.agent.device.model === 'DS-K1T341AM' && !leaks(st1));
    ok('peek — vazifa bermaydi', (await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7', peek: true })).peek === true);

    const q = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1', photo: PHOTO });
    ok('navbatga qo‘yildi (41)', q.ok && q.queued && q.employeeNo === '41' && q.fresh && !leaks(q));
    ok('qurilmaga hali tegilmagan', !MA.users.has('41'));
    ok('navbatdagi vazifa bor ekan — ikkinchisi 409', (await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1', photo: PHOTO })).httpStatus === 409);
    ok('karta hali bo‘sh (muvaffaqiyatdan oldin yozilmaydi)', state.staff.find(x => x.id === 's1').cameraId === '');
    ok('agent vazifani bajardi', (await agent.tick()) === 'job');
    ok('qurilmada odam + yuz', MA.users.get('41').name === 'Karimova Dilnoza' && MA.faces.has('41'));
    const ja = state.hik_enroll_jobs.find(j => j.id === q.jobId);
    ok('vazifa done, rasm o‘chdi, kartaga 41', ja.status === 'done' && ja.photo === null && state.staff.find(x => x.id === 's1').cameraId === '41');
    ok('kechikkan takroriy javob e’tiborsiz', (await H.agentDone({ agentKey: AGENT_KEY, _ip: '203.0.113.7', jobId: q.jobId, result: { ok: false, error: 'x' } })).ignored === true && ja.status === 'done');

    // Band raqam: agent «taken» qaytaradi → server keyingi raqam bilan yangi vazifa qo'yadi
    MA.users.set('42', { employeeNo: '42', name: 'Begona' });
    const q2 = await H.enroll({ jwt: 'u-hr', refType: 'teacher', refId: 't1', photo: PHOTO });
    ok('o‘qituvchi navbatda (42)', q2.ok && q2.employeeNo === '42');
    await agent.tick(); await agent.tick();
    ok('agent: band 42 — keyingi 43 ga yozildi', MA.users.get('42').name === 'Begona' && MA.users.get('43') && MA.users.get('43').name === 'Rahimov Anvar' && state.teachers.find(x => x.id === 't1').cameraId === '43');
    ok('barcha vazifalarda rasm yo‘q', state.hik_enroll_jobs.every(j => j.photo === null));

    // Kartaga shu orada qo'lda boshqa Kamera ID yozilgan — server ustiga yozmaydi
    state.staff.push({ id: 's6', name: 'Qo‘lda Kiritilgan', cameraId: '', payStatus: '' });
    const q3 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's6', photo: PHOTO });
    state.staff.find(x => x.id === 's6').cameraId = '777';
    await agent.tick();
    ok('qo‘lda yozilgan Kamera ID saqlandi', q3.ok && state.staff.find(x => x.id === 's6').cameraId === '777');

    // Agent uzilib qoldi: vazifa 3 daqiqadan so'ng qayta beriladi; 5 urinishdan keyin failed
    const q4 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's2', photo: PHOTO });
    const got = await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' });
    ok('agent vazifani oldi (rasm bilan)', got.job && got.job.id === q4.jobId && got.job.photo === PHOTO);
    ok('ishlanayotgan vazifa qayta berilmaydi', (await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' })).job === null);
    ok('ishlanayotganda yangi so‘rov 409', (await H.remove({ jwt: 'u-dir', refType: 'staff', refId: 's2' })).httpStatus === 409);
    clock.add(4 * 60e3);
    const again = await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' });
    ok('eskirgan vazifa qayta berildi', again.job && again.job.id === q4.jobId);
    for (let i = 0; i < 4; i++) { clock.add(4 * 60e3); await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' }); }
    clock.add(4 * 60e3); await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' });
    const j4 = state.hik_enroll_jobs.find(j => j.id === q4.jobId);
    ok('5 urinishdan keyin failed, rasm o‘chdi', j4.status === 'failed' && j4.errorCode === 'agent_lost' && j4.photo === null);

    // O'chirish agent orqali
    const rq = await H.remove({ jwt: 'u-dir', refType: 'staff', refId: 's1' });
    ok('o‘chirish navbatda', rq.ok && rq.queued && rq.employeeNo === '41');
    await agent.tick();
    ok('agent qurilmadan o‘chirdi', !MA.users.has('41') && !MA.faces.has('41'));

    // Navbatda turganda xodim ishdan chiqqan / kartasi o'chirilgan / vazifa 7 kundan eski — «qo'shish» bajarilmaydi, rasm o'chadi; «o'chirish» — bajariladi
    state.staff.push({ id: 's7', name: 'Ketgan Bir', cameraId: '71', payStatus: '' }, { id: 's8', name: 'Ketgan Ikki', cameraId: '72', payStatus: '' }, { id: 's9', name: 'Uzoq Kutgan', cameraId: '73', payStatus: '' });
    const w1 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's7', photo: PHOTO }), w2 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's8', photo: PHOTO });
    state.staff.find(x => x.id === 's7').payStatus = 'chiqdi'; state.staff = state.staff.filter(x => x.id !== 's8');
    ok('ketgan xodim vazifasi agentga berilmaydi', (await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' })).job === null);
    const jw = id => state.hik_enroll_jobs.find(j => j.id === id);
    ok('… sababi bilan yopildi, rasm o‘chdi', [w1, w2].every(w => jw(w.jobId).status === 'failed' && jw(w.jobId).errorCode === 'left' && jw(w.jobId).photo === null));
    const w3 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's9', photo: PHOTO });
    clock.add(3 * 864e5);
    const g3 = await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' });
    ok('3 kunlik (dam olish kunlari) vazifa — beriladi', g3.job && g3.job.id === w3.jobId);
    await H.agentDone({ agentKey: AGENT_KEY, _ip: '203.0.113.7', jobId: w3.jobId, result: { ok: false, code: 'x', error: 'x' } });
    const w4 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's9', photo: PHOTO }); clock.add(8 * 864e5);
    ok('7 kundan eski «qo‘shish» — berilmaydi', (await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' })).job === null && jw(w4.jobId).errorCode === 'expired');
    const w5 = await H.remove({ jwt: 'u-dir', refType: 'staff', refId: 's7' }); clock.add(30 * 864e5);
    const g5 = await H.agentNext({ agentKey: AGENT_KEY, _ip: '203.0.113.7' });
    ok('ketgan xodimni «o‘chirish» — eski bo‘lsa ham bajariladi', g5.job && g5.job.id === w5.jobId && g5.job.op === 'delete');
    await H.agentDone({ agentKey: AGENT_KEY, _ip: '203.0.113.7', jobId: w5.jobId, result: { ok: true } });

    // Agent qurilma parolini bilmasa — xato natija, server xabarni saqlaydi
    const badAgent = makeAgent({ server: 'https://x', agentKey: AGENT_KEY, device: { url: MA.url, user: 'admin', password: 'xato' } },
      { dev: makeIsapi({ url: MA.url, user: 'admin', password: 'xato', timeoutMs: 3000 }), fetch: fakeFetch });
    const q5 = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's2', photo: PHOTO });
    await badAgent.tick();
    const j5 = state.hik_enroll_jobs.find(j => j.id === q5.jobId);
    ok('agent: parol xato — failed, auth', j5.status === 'failed' && j5.errorCode === 'auth' && j5.photo === null && !String(j5.error).includes('xato-'));
    const st2 = await H.status({ jwt: 'u-dir', refs: [{ refType: 'staff', refId: 's2' }] });
    ok('holat: oxirgi xato ko‘rinadi, rasm yo‘q', st2.jobs['staff:s2'].status === 'failed' && !leaks(st2));
    agentIp = '198.51.100.1';
    ok('agent boshqa IP’dan — xato', (await agent.tick()) === 'error');
  }

  // Bazada jadval yo'q (deploy qilinmagan)
  {
    const { H, sb } = setup({ device: { url: M.url, user: 'admin', password: DEV_PASS } });
    sb.rpc = async () => ({ data: null, error: { code: '42883', message: 'function public.hik_next_employee_no() does not exist' } });
    const r = await H.enroll({ jwt: 'u-dir', refType: 'staff', refId: 's1', photo: PHOTO });
    ok('migratsiya yo‘q — tushunarli xabar', !r.ok && /deploy/.test(r.error));
  }

  await M.close(); await MA.close();
  console.log(`hik-admin: ${pass} o‘tdi, ${failN} yiqildi`);
  process.exit(failN ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
