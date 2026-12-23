// =====================================================================
// sms-remind.test.cjs — «Qarzdorlar» → «Eslatma» (auth/sms-remind.cjs) birlik testlari (tashqi xizmatsiz).
//   node sms-remind.test.cjs
// =====================================================================
const { makeFake } = require('./_fake.cjs');
const { makeSmsRemind, debtOf, smsName, humanEskizError } = require('./sms-remind.cjs');

let pass = 0, fail = 0;
const ok = (name, cond, extra) => { if (cond) pass++; else { fail++; console.log('  ✗ FAIL:', name, extra != null ? '→ ' + JSON.stringify(extra) : ''); } };
const sec = s => console.log('\n— ' + s);

// 2026-10-16 10:00 Toshkent (05:00Z)
const T0 = Date.parse('2026-10-16T05:00:00Z');
function setup(opts) {
  const o = opts || {};
  const state = {};
  let clock = o.now || T0;
  state.__now = () => clock;
  const sb = makeFake(state);
  const sent = [];
  let failNext = o.failNext || 0;
  let throwNext = o.throwNext || 0, resultNext = o.resultNext ? o.resultNext.slice() : [];
  const mkErr = o.throwErr || (() => { const e = new Error('eskiz_timeout'); e.stage = 'send'; return e; });
  let tplCalls = 0;
  const eskiz = o.dry ? null : { tplCalls: () => tplCalls,
    // Sinxron (async EMAS) — funksiya sinxron xato otsa, u ham sinxron chiqadi (haqiqiy chaqiruvchi shuni ko'tarishi kerak).
    templates: o.templates ? () => { tplCalls++; return typeof o.templates === 'function' ? o.templates() : Promise.resolve(o.templates); } : undefined,
    send: async (phone, msg) => {
    if (throwNext > 0) { throwNext--; throw mkErr(); }
    if (resultNext.length) return resultNext.shift();
    if (failNext > 0) { failNext--; return { ok: false, error: 'Этот смс текст еще не прошел модерацию' }; }
    sent.push({ phone, msg }); return { ok: true, id: 'esk' + sent.length };
  } };
  state.users = [
    { id: 'uid_dir', role: 'director', status: 'active' },
    { id: 'uid_fin', role: 'finance_mgr', status: '' },
    { id: 'uid_blk', role: 'director', status: 'blocked' },
    { id: 'uid_tch', role: 'teacher', status: 'active' },
    { id: 'uid_kas', role: 'kassir', status: 'active' },
  ];
  state.students = [
    { id: 'd255', studentId: 'IQ-9255', name: 'Qobuljonov Muhammadiy' },
    { id: 'd268', studentId: 'IQ-9268', name: 'Oʻgʻiloy  Qobuljonova' },
    { id: 'IQ-0300', studentId: '', name: 'Hujjat Kalitli' },            // studentId bo'sh -> kalit = id
    { id: 'c1', studentId: 'IQ-0400', name: 'Birinchi' },               // to'qnashuv
    { id: 'c2', studentId: 'IQ-0400', name: 'Ikkinchi' },
    { id: 'd500', studentId: 'IQ-0500', name: 'Taxallus Bola' },        // maxfiy yozuv studentId bilan kalitlangan
    { id: 'd600', studentId: 'IQ-0600', name: 'Begona Taxallus' },
    { id: 'IQ-0600', studentId: 'IQ-0601', name: 'Boshqa Bola' },        // IQ-0600 — boshqa o'quvchining hujjat id'si
    { id: 'IQ-0800', studentId: 'IQ-0801', name: 'Hujjat Bola' },        // to'qnashuv: hujjat id = boshqa bolaning studentId'si
    { id: 'x800', studentId: 'IQ-0800', name: 'Kalit Bola' },
    { id: 'dOld', studentId: 'IQ-0900', name: 'Eski Faktura' },          // eski faktura hujjat id bilan kalitlangan
    { id: 'IQ-0610', studentId: 'IQ-0611', name: 'Taxallussiz' },        // o'z maxfiy yozuvi yo'q; 'IQ-0611' — boshqa bolaning hujjati
    { id: 'IQ-0611', studentId: 'IQ-0612', name: 'Boshqa Oila' },
    ...[1, 2, 3, 4, 5].map(k => ({ id: 'p' + k, studentId: 'IQ-100' + k, name: 'Parallel Bola' + k })),
    { id: 'IQ-0820', studentId: 'IQ-0821', name: 'Ikki Kalitli' },       // hujjat id = BOSHQA bolaning studentId'si
    { id: 'y820', studentId: 'IQ-0820', name: 'Begona Bola' },
    { id: 'm6', studentId: 'IQ-0606', name: 'Ko‘p Oylik' },
    { id: 'd700', studentId: 'IQ-0700', name: 'Qarzsiz Bola' },          // fakturasi bor, lekin qarzi yo'q
    { id: 'i380', studentId: 'IQ-0380', name: 'Obidova Mehrinigor' },     // chet el raqami (+48)
    { id: 'i226', studentId: 'IQ-0226', name: 'Ismoilov Iskandar' },      // '+'siz chet el raqami (noaniq)
    { id: 'i466', studentId: 'IQ-0466', name: 'Ma\'mirjonov Azizbek' },  // ota chet el, ona O'zbekiston
  ];
  state.student_private = [
    { id: 'd255', parentPhone: '+998 70 014 37 77', parentPhone2: '' },
    { id: 'd268', parentPhone: '123', parentPhone2: '901234567' },       // 1-raqam yaroqsiz -> 2-raqam
    { id: 'IQ-0300', parentPhone: '998935554433' },
    { id: 'c1', parentPhone: '998901111111' }, { id: 'c2', parentPhone: '998902222222' },
    { id: 'IQ-0500', parentPhone: '998977777777' },
    { id: 'IQ-0600', parentPhone: '998998888888' },
    { id: 'IQ-0800', parentPhone: '998931111111' }, { id: 'x800', parentPhone: '998932222222' },
    { id: 'dOld', parentPhone: '998933333333' },
    { id: 'IQ-0611', parentPhone: '998934444444' },
    ...[1, 2, 3, 4, 5].map(k => ({ id: 'p' + k, parentPhone: '99890500000' + k })),
    { id: 'IQ-0820', parentPhone: '998935550000' }, { id: 'y820', parentPhone: '998935551111' }, { id: 'm6', parentPhone: '998935552222' },
    { id: 'd700', parentPhone: '998935553333' },
    { id: 'i380', parentPhone: '+48789706619', parentPhone2: '' },
    { id: 'i226', parentPhone: '79031571124', parentPhone2: '' },
    { id: 'i466', parentPhone: '+7 963 768 23 01', parentPhone2: '90 123 45 67' },
  ];
  state.invoices = [
    { id: 'IQ-9255__2026-09', studentId: 'IQ-9255', month: '2026-09', amount: 2610000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-9255__2026-10', studentId: 'IQ-9255', month: '2026-10', amount: 2900000, paidAmount: 1000000, status: 'partial' },
    { id: 'IQ-9255__2026-08', studentId: 'IQ-9255', month: '2026-08', amount: 2900000, paidAmount: 0, status: 'paid' },
    { id: 'IQ-9255__2026-07', studentId: 'IQ-9255', month: '2026-07', amount: 2900000, paidAmount: 0, status: 'canceled' },
    { id: 'IQ-9255__2026-06', studentId: 'IQ-9255', month: '2026-06', amount: 2900000, paidAmount: 0, status: 'reversed' },
    { id: 'IQ-9255__2026-11', studentId: 'IQ-9255', month: '2026-11', amount: 2900000, paidAmount: 0, status: 'pending' },   // kelgusi oy — qarz emas
    { id: 'IQ-9268__2026-10', studentId: 'IQ-9268', month: '2026-10', amount: 2900000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0300__2026-10', studentId: 'IQ-0300', month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0400__2026-10', studentId: 'IQ-0400', month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0500__2026-10', studentId: 'IQ-0500', month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0600__2026-10', studentId: 'IQ-0600', month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0700__2026-10', studentId: 'IQ-0700', month: '2026-10', amount: 0, paidAmount: 0, status: 'paid' },
    { id: 'IQ-0800__2026-10', studentId: 'IQ-0800', month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' },
    { id: 'dOld__2026-09', studentId: 'dOld', month: '2026-09', amount: 50000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0610__2026-10', studentId: 'IQ-0610', month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0900__2026-10', studentId: 'IQ-0900', month: '2026-10', amount: 70000, paidAmount: 0, status: 'pending' },
    ...[1, 2, 3, 4, 5].map(k => ({ id: 'IQ-100' + k + '__2026-10', studentId: 'IQ-100' + k, month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' })),
    { id: 'IQ-0821__2026-10', studentId: 'IQ-0821', month: '2026-10', amount: 100000, paidAmount: 0, status: 'pending' },
    { id: 'IQ-0820__2026-10', studentId: 'IQ-0820', month: '2026-10', amount: 555000, paidAmount: 0, status: 'pending' },   // Begona Bola'niki
    ...['2026-05', '2026-06', '2026-08', '2026-09', '2026-10'].map(m => ({ id: 'IQ-0606__' + m, studentId: 'IQ-0606', month: m, amount: 100000, paidAmount: 0, status: 'pending' })),
    ...['IQ-0380', 'IQ-0226', 'IQ-0466'].map(k => ({ id: k + '__2026-10', studentId: k, month: '2026-10', amount: 300000, paidAmount: 0, status: 'pending' })),
  ];
  state.sms_log = [];
  const R = makeSmsRemind({ sb, eskiz, tplReader: o.tplReader, smsCfg: o.smsCfg || {}, now: () => clock, tplWaitMs: o.tplWaitMs,
    verifyJwt: async jwt => (jwt && String(jwt).startsWith('uid_')) ? jwt : null });
  return { state, R, sent, eskiz, setClock: t => { clock = t; } };
}

(async () => {
  sec('yordamchilar');
  ok('debtOf partial', debtOf({ amount: 2900000, paidAmount: 1000000, status: 'partial' }) === 1900000);
  ok('debtOf paid/canceled/reversed = 0', [ 'paid', 'canceled', 'reversed' ].every(s => debtOf({ amount: 5, paidAmount: 0, status: s }) === 0));
  ok('smsName apostrof + bo\'shliq', smsName('Oʻgʻiloy  Qobuljonova') === "O'g'iloy Qobuljonova", smsName('Oʻgʻiloy  Qobuljonova'));
  ok('Eskiz moderatsiya xatosi tushunarli (naqsh + tekshiruv buyrug\'i)', /TASDIQLANGAN shablon naqshiga/.test(humanEskizError('Этот смс текст еще не прошел модерацию')) && /eskiz-shablon\.cjs/.test(humanEskizError('Этот смс текст еще не прошел модерацию')));

  sec('kim yubora oladi');
  { const { R, sent } = setup();
    ok('JWT yo\'q -> rad', /Seans/.test((await R({ studentId: 'IQ-9255' })).error || ''));
    ok('o\'qituvchi -> rad', /Ruxsat/.test((await R({ jwt: 'uid_tch', studentId: 'IQ-9255' })).error || ''));
    ok('kassir (standart) -> rad', /Ruxsat/.test((await R({ jwt: 'uid_kas', studentId: 'IQ-9255' })).error || ''));
    ok('bloklangan direktor -> rad', /Ruxsat/.test((await R({ jwt: 'uid_blk', studentId: 'IQ-9255' })).error || ''));
    ok('noma\'lum foydalanuvchi -> rad', /Ruxsat/.test((await R({ jwt: 'uid_xxx', studentId: 'IQ-9255' })).error || ''));
    ok('hech narsa yuborilmadi', sent.length === 0);
    const f = await R({ jwt: 'uid_fin', studentId: 'IQ-9255', preview: true });
    ok('moliya menejeri (status bo\'sh = faol) -> ruxsat', f.ok === true, f); }
  { const { R } = setup({ smsCfg: { remindRoles: ['director', 'finance_mgr', 'kassir'] } });
    ok('config remindRoles: kassir qo\'shilsa -> ruxsat', (await R({ jwt: 'uid_kas', studentId: 'IQ-9255', preview: true })).ok === true); }

  sec('preview — qarz SERVERDA, hech narsa yuborilmaydi/yozilmaydi');
  { const { R, sent, state } = setup();
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('ok + preview', p.ok && p.preview, p);
    ok('qarz = 2 610 000 + 1 900 000 (to\'langan/bekor/qaytarilgan/kelgusi oy hisobga olinmaydi)', p.due === 4510000, p.due);
    ok('oylar: 2026-09, 2026-10', JSON.stringify(p.months) === JSON.stringify(['2026-09', '2026-10']), p.months);
    ok('telefon chiroyli', p.phone === '+998 70 014 37 77', p.phone);
    // Eskiz naqshiga sig'adigan shakl: oylar bitta so'z (09.2026,10.2026), summa bo'shliqsiz (4510000).
    ok('matn: ism + oylar + summa', p.message === "Eslatma: Qobuljonov Muhammadiy uchun 09.2026,10.2026 oy to'lovi hali yopilmagan (qarz: 4510000 so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy", p.message);
    ok('bugun hali yuborilmagan', p.today === null);
    ok('SMS ketmadi', sent.length === 0);
    ok('jurnalga yozilmadi', state.sms_log.length === 0); }

  sec('yuborish — kuniga bitta, jurnal');
  { const { R, sent, state } = setup();
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('yuborildi', r.ok && r.sent, r);
    ok('Eskiz: kanonik telefon', sent.length === 1 && sent[0].phone === '998700143777', sent);
    const row = state.sms_log.find(x => x.id === 'remind__IQ-9255__2026-10-16');
    ok('jurnal: sent, remind, sentBy, attempts=1', row && row.status === 'sent' && row.type === 'remind' && row.sentBy === 'uid_dir' && row.attempts === 1 && row.providerId === 'esk1', row);
    ok('jurnal: oxirgi qarz fakturasi + oy', row && row.invoiceId === 'IQ-9255__2026-10' && row.month === '2026-10', row);
    const r2 = await R({ jwt: 'uid_fin', studentId: 'IQ-9255' });
    ok('shu kuni 2-marta -> already=sent, SMS yo\'q', !r2.ok && r2.already === 'sent' && sent.length === 1, r2);
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('preview: bugun yuborilgan', p.today && p.today.status === 'sent', p.today); }

  sec('Toshkent sanasi (UTC 20:00 = ertasi kun)');
  { const { R, state } = setup({ now: Date.parse('2026-10-15T20:30:00Z'), smsCfg: { sendHours: false } });   // tunda — tinch soat o'chirilgan
    await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('id Toshkent sanasi bilan', !!state.sms_log.find(x => x.id === 'remind__IQ-9268__2026-10-16'), state.sms_log.map(x => x.id)); }
  // To'lov muddati — shu oyning 10-sanasi (egasi qarori 2026-11-30): noyabr fakturasi 1–10-noyabrda hali qarz emas, 11-noyabrdan — qarz.
  { const { R } = setup({ now: Date.parse('2026-10-31T19:30:00Z') });   // Toshkent: 2026-11-01 00:30
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('oy chegarasi: Toshkentda noyabr boshlandi -> noyabr fakturasi hali qarz EMAS (muddat 10-noyabr), faqat sentabr–oktabr',
      !p.months.includes('2026-11') && p.due === 4510000 && JSON.stringify(p.months) === JSON.stringify(['2026-09', '2026-10']), p); }
  { const { R } = setup({ now: Date.parse('2026-11-10T18:59:00Z') });   // Toshkent: 2026-11-10 23:59 — muddat kuni hali tugamagan
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('10-noyabr (Toshkent, 23:59): noyabr fakturasi hali qarz emas', !p.months.includes('2026-11') && p.due === 4510000, p); }
  { const { R } = setup({ now: Date.parse('2026-11-10T19:30:00Z') });   // UTC hali 10-noyabr, Toshkentda 2026-11-11 00:30
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('11-noyabr (Toshkent sanasi bilan; UTC hali 10-sana) -> noyabr fakturasi ham qarz', p.months.includes('2026-11') && p.due === 4510000 + 2900000, p); }

  sec('Eskiz xatosi -> failed, qayta urinish, maks. urinish');
  { const { R, sent, state } = setup({ failNext: 1 });
    const r1 = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('1-urinish xato (moderatsiya — tushunarli xabar)', !r1.ok && /shablon naqshiga/.test(r1.error || ''), r1);
    const row = () => state.sms_log.find(x => x.id === 'remind__IQ-9268__2026-10-16');
    ok('jurnal: failed, attempts=1', row().status === 'failed' && row().attempts === 1, row());
    const r2 = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('2-urinish yuborildi', r2.ok && sent.length === 1, r2);
    ok('jurnal: sent, attempts=2', row().status === 'sent' && row().attempts === 2, row());
    ok('2-raqam ishlatildi (1-raqam yaroqsiz)', sent[0].phone === '998901234567', sent[0]);
    ok('ism SMS uchun tozalandi', /O'g'iloy Qobuljonova uchun 10\.2026/.test(sent[0].msg), sent[0].msg); }
  { const { R, sent, state } = setup({ failNext: 10, smsCfg: { remindMaxRetries: 2 } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9268' }); await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    const r3 = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('maks. urinishdan keyin rad (Eskiz chaqirilmaydi)', !r3.ok && /2 marta urinildi/.test(r3.error || '') && sent.length === 0, r3);
    ok('attempts=2 da qoldi', state.sms_log[0].attempts === 2, state.sms_log[0]); }
  { const { R, sent, state } = setup();
    state.sms_log.push({ id: 'remind__IQ-9268__2026-10-16', status: 'sending', attempts: 1, createdAt: '2026-10-16T04:00:00.000Z', type: 'remind' });
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('noaniq (sending) holat -> qayta YUBORILMAYDI', !r.ok && r.already === 'sending' && sent.length === 0, r); }

  sec('parallel bosish — faqat BITTA SMS');
  { const { R, sent } = setup();
    const rs = await Promise.all([1, 2, 3].map(() => R({ jwt: 'uid_dir', studentId: 'IQ-9255' })));
    ok('3 parallel so\'rov -> 1 SMS', sent.length === 1, sent.length);
    ok('qolganlari already=sending', rs.filter(x => x.ok).length === 1 && rs.filter(x => x.already === 'sending').length === 2, rs); }

  sec('o\'quvchi/telefon aniqlash');
  { const { R, sent } = setup();
    const a = await R({ jwt: 'uid_dir', studentId: 'IQ-0300' });
    ok('studentId bo\'sh -> hujjat id kalit', a.ok && sent[0].phone === '998935554433', a);
    const c = await R({ jwt: 'uid_dir', studentId: 'IQ-0400' });
    ok('ID to\'qnashuvi -> rad (boshqa oilaga ketmasin)', !c.ok && /bir nechta/.test(c.error || '') && sent.length === 1, c);
    const t = await R({ jwt: 'uid_dir', studentId: 'IQ-0500' });
    ok('maxfiy yozuv studentId bilan (taxallus) -> topiladi', t.ok && sent[1].phone === '998977777777', t);
    const b = await R({ jwt: 'uid_dir', studentId: 'IQ-0600' });
    ok('kalit bir bolaning studentId\'si + boshqasining hujjat id\'si -> rad', !b.ok && /bir nechta/.test(b.error || '') && sent.length === 2, b);
    const b2 = await R({ jwt: 'uid_dir', studentId: 'IQ-0610' });
    ok('taxallus BOSHQA o\'quvchining hujjati -> ishlatilmaydi', !b2.ok && /telefoni/.test(b2.error || '') && sent.length === 2, b2);
    const cc = await R({ jwt: 'uid_dir', studentId: 'IQ-0800' });
    ok('hujjat id ↔ studentId to\'qnashuvi -> rad', !cc.ok && /bir nechta/.test(cc.error || '') && sent.length === 2, cc);
    const lg = await R({ jwt: 'uid_dir', studentId: 'dOld', preview: true });
    ok('eski (hujjat id kalitli) + yangi faktura -> o\'quvchining JAMI qarzi', lg.ok && lg.due === 120000 && lg.phone === '+998 93 333 33 33', lg);
    const n = await R({ jwt: 'uid_dir', studentId: 'IQ-9999' });
    ok('topilmadi', !n.ok && /topilmadi/.test(n.error || ''), n);
    const z = await R({ jwt: 'uid_dir', studentId: 'IQ-0700' });
    ok('qarz yo\'q -> SMS yo\'q', !z.ok && /qarz yo‘q/.test(z.error || '') && sent.length === 2, z);
    ok('bo\'sh ID -> rad', !(await R({ jwt: 'uid_dir', studentId: '  ' })).ok); }

  sec('limitlar, DRY, shablon, avtomatik eslatma');
  { const { R, sent } = setup({ smsCfg: { remindMaxPerHour: 1 } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('soatlik limit (foydalanuvchi)', !r.ok && /Soatiga 1/.test(r.error || '') && sent.length === 1, r);
    const r2 = await R({ jwt: 'uid_fin', studentId: 'IQ-9268' });
    ok('boshqa foydalanuvchining limiti alohida', r2.ok && sent.length === 2, r2); }
  { const { R, sent } = setup({ smsCfg: { remindMaxPerDay: 1 } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    const r = await R({ jwt: 'uid_fin', studentId: 'IQ-9268' });
    ok('kunlik umumiy limit', !r.ok && /chegarasi/.test(r.error || '') && sent.length === 1, r); }
  { const { R, state } = setup({ dry: true });
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('DRY: ok+dry, jurnal yozilmaydi', r.ok && r.dry && state.sms_log.length === 0, r); }
  { const { R, sent } = setup({ smsCfg: { templates: { remind: 'IQROR: {name} — qarz {due} so\'m ({month}).' } } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('templates.remind ishlatiladi', sent[0].msg === "IQROR: Qobuljonov Muhammadiy — qarz 4510000 so'm (09.2026,10.2026).", sent[0].msg); }
  { const { R, sent } = setup({ smsCfg: { templates: { debt: 'D {name} {due}' } } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('remind yo\'q -> templates.debt', sent[0].msg === 'D Qobuljonov Muhammadiy 4510000', sent[0].msg); }
  { const { R, state } = setup();
    state.sms_log.push({ id: 'IQ-9255__2026-10__debt__2026-10-16', studentId: 'IQ-9255', type: 'debt', status: 'sent', createdAt: '2026-10-16T04:30:00.000Z' });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('preview: bugun avtomatik eslatma ham ketgan', p.autoToday === 1, p.autoToday); }

  sec('ko\'rik tuzatmalari: atomik limit, noaniq holat, kanonik qulf, fail-closed sozlama');
  { const { R, sent, state } = setup({ smsCfg: { remindMaxPerHour: 2 } });
    const rs = await Promise.all([1, 2, 3, 4, 5].map(k => R({ jwt: 'uid_dir', studentId: 'IQ-100' + k })));
    ok('5 parallel (turli o\'quvchi), soatiga 2 -> ko\'pi bilan 2 SMS', sent.length <= 2, { sent: sent.length, rs: rs.map(x => x.ok ? 'ok' : x.error) });
    ok('rad etilganlar claim\'i o\'chirildi (sending qolmadi)', state.sms_log.filter(x => x.status === 'sending').length === 0, state.sms_log);
    ok('jurnaldagi remind qatorlari = yuborilganlar', state.sms_log.filter(x => x.type === 'remind').length === sent.length, state.sms_log.length);
    const more = await R({ jwt: 'uid_dir', studentId: 'IQ-1005' });
    ok('ketma-ket: limitga yetgach rad', !more.ok || sent.length <= 2, more); }
  { const { R, sent, state } = setup({ throwNext: 1 });
    const a = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('Eskiz istisno (timeout) -> noaniq xabar', !a.ok && /noaniq/.test(a.error || ''), a);
    ok('jurnal: unknown', state.sms_log[0] && state.sms_log[0].status === 'unknown', state.sms_log[0]);
    const b = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('noaniq holatdan keyin bugun qayta YUBORILMAYDI', !b.ok && b.already === 'sending' && sent.length === 0, b); }
  { const { R, sent } = setup();
    const a = await R({ jwt: 'uid_dir', studentId: 'dOld' });
    ok('eski kalit bilan yuborildi (jami qarz)', a.ok && a.due === 120000, a);
    const b = await R({ jwt: 'uid_dir', studentId: 'IQ-0900' });
    ok('kanonik kalit bilan 2-marta -> already (bitta qulf)', !b.ok && b.already === 'sent' && sent.length === 1, b); }
  { const { R } = setup({ smsCfg: { remindRoles: [] } });
    ok('remindRoles: [] -> hech kim', /Ruxsat/.test((await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true })).error || '')); }
  { const { R, sent } = setup({ smsCfg: { remindMaxPerHour: 0 } });
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('remindMaxPerHour: 0 -> o\'chirilgan', !r.ok && /o‘chirilgan/.test(r.error || '') && sent.length === 0, r); }
  { const { R, sent } = setup({ smsCfg: { remindMaxPerHour: 'abc', remindMaxPerDay: -5, remindMaxRetries: 'x' } });
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('yaroqsiz sozlama -> standart (NaN cheksiz emas), yuboriladi', r.ok && sent.length === 1, r); }
  { const { cfgNum } = require('./sms-remind.cjs');
    ok('cfgNum', cfgNum('abc', 60) === 60 && cfgNum(-1, 5) === 5 && cfgNum(0, 5) === 0 && cfgNum('7', 5) === 7 && cfgNum(undefined, 3) === 3 && cfgNum(null, 3) === 3); }

  sec('3-ko\'rik tuzatmalari: ikkinchi kalit to\'qnashuvi, aniq/noaniq Eskiz xatosi, ASCII oylar');
  { const { R } = setup();
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-0821', preview: true });
    ok('hujjat id boshqa bolaning studentId\'si -> uning fakturasi QO\'SHILMAYDI', p.ok && p.due === 100000 && JSON.stringify(p.months) === '["2026-10"]', p); }
  { const { R, sent, state } = setup({ throwNext: 1, throwErr: () => { const e = new Error('Eskiz login muvaffaqiyatsiz: 401'); e.stage = 'login'; return e; } });
    const a = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('login xatosi -> failed (aniq ketmagan)', !a.ok && state.sms_log[0].status === 'failed', state.sms_log[0]);
    const b = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('login xatosidan keyin qayta urinish yuborildi', b.ok && sent.length === 1, b); }
  { const { R, state } = setup({ throwNext: 1, throwErr: () => { const e = new Error('connect ECONNREFUSED'); e.code = 'ECONNREFUSED'; e.stage = 'send'; return e; } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('ECONNREFUSED -> failed (ulanish bo\'lmagan)', state.sms_log[0].status === 'failed', state.sms_log[0]); }
  { const { R, state } = setup({ throwNext: 1, throwErr: () => { const e = new Error('socket hang up'); e.code = 'ECONNRESET'; e.stage = 'send'; return e; } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('ECONNRESET yuborish paytida -> unknown', state.sms_log[0].status === 'unknown', state.sms_log[0]); }
  { const { R } = setup();
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-0606', preview: true });
    ok('5 oy (07 to\'langan) -> bitta so\'z «05.2026,06.2026,08.2026-10.2026», faqat ASCII', /uchun 05\.2026,06\.2026,08\.2026-10\.2026 oy/.test(p.message) && /^[\x00-\x7F]*$/.test(p.message), p.message); }
  { const { definitelyNotSent } = require('./sms-remind.cjs');
    ok('definitelyNotSent', definitelyNotSent({ stage: 'login' }) && definitelyNotSent({ code: 'ENOTFOUND' }) && definitelyNotSent({ code: 'CERT_HAS_EXPIRED' }) && !definitelyNotSent({ code: 'ECONNRESET', stage: 'send' }) && !definitelyNotSent(new Error('eskiz_timeout')) && !definitelyNotSent(null)); }

  sec('UI ko\'rigi tuzatmalari: preview bloklash sababi, tasdiq bilan bog\'lash');
  { const { R, sent, state } = setup();
    const p0 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('preview: bloklanmagan', p0.blocked === null && p0.blockedMsg === '', p0);
    const bad = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p0.message.replace('4510000', '9999999'), phone: p0.phone } });
    ok('tasdiqlangan matn farq qiladi -> changed, SMS yo\'q', !bad.ok && bad.changed && sent.length === 0 && state.sms_log.length === 0, bad);
    const bad2 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p0.message, phone: '+998 90 000 00 00' } });
    ok('tasdiqlangan telefon farq qiladi -> changed', !bad2.ok && bad2.changed && sent.length === 0, bad2);
    const good = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p0.message, phone: p0.phone } });
    ok('mos -> yuborildi', good.ok && sent.length === 1, good);
    const p1 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('preview: blocked=sent', p1.blocked === 'sent' && /allaqachon/.test(p1.blockedMsg), p1); }
  { const { R, state } = setup();
    state.sms_log.push({ id: 'remind__IQ-9268__2026-10-16', status: 'unknown', attempts: 1, createdAt: '2026-10-16T04:00:00.000Z', type: 'remind' });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9268', preview: true });
    ok('preview: noaniq -> blocked=uncertain', p.blocked === 'uncertain', p); }
  { const { R, state } = setup({ smsCfg: { remindMaxRetries: 1 } });
    state.sms_log.push({ id: 'remind__IQ-9268__2026-10-16', status: 'failed', attempts: 1, error: 'x', createdAt: '2026-10-16T04:00:00.000Z', type: 'remind' });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9268', preview: true });
    ok('preview: urinishlar tugagan -> blocked=retries', p.blocked === 'retries', p); }
  { const { R } = setup();
    ok('preview: qarz yo\'q -> nodebt', (await R({ jwt: 'uid_dir', studentId: 'IQ-0700', preview: true })).blocked === 'nodebt');
    ok('preview: telefon yo\'q -> nophone', (await R({ jwt: 'uid_dir', studentId: 'IQ-0610', preview: true })).blocked === 'nophone'); }

  sec('deploy ko\'rigi tuzatmalari: Eskiz 5xx/noaniq javob, qayta urinish limiti');
  { const { R, sent, state } = setup({ resultNext: [{ ok: false, error: 'http_502', httpStatus: 502, ambiguous: true }] });
    const a = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('Eskiz 502 -> unknown (noaniq)', !a.ok && /noaniq/.test(a.error || '') && state.sms_log[0].status === 'unknown', { a, row: state.sms_log[0] });
    const b = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('noaniq 502 dan keyin qayta YUBORILMAYDI', !b.ok && b.already === 'sending' && sent.length === 0, b); }
  { const { R, state } = setup({ resultNext: [{ ok: false, error: 'Этот смс текст еще не прошел модерацию', httpStatus: 400, ambiguous: false }] });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('Eskiz 400 JSON rad -> failed (aniq)', state.sms_log[0].status === 'failed', state.sms_log[0]); }
  { const { R, sent, state } = setup({ smsCfg: { remindMaxPerHour: 1 }, failNext: 1 });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });                                   // failed (1 qator)
    state.sms_log.push({ id: 'remind__X__2026-10-16', type: 'remind', sentBy: 'uid_dir', status: 'sent', createdAt: new Date(T0 - 60e3).toISOString() });
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9268' });
    ok('qayta urinish ham soatlik limitga bo\'ysunadi', !r.ok && /Soatiga 1/.test(r.error || '') && sent.length === 0, r); }


  sec('SMS faqat O\'zbekiston raqamlariga');
  { const { R, sent, state } = setup();
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-0380', preview: true });
    ok('faqat chet el raqami -> blok (sababi: SMS faqat O\'zbekiston)', p.ok && p.blocked === 'nophone' && /faqat O‘zbekiston/.test(p.blockedMsg || ''), p);
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-0380' });
    ok('yuborilmaydi, jurnal yo\'q', !r.ok && sent.length === 0 && !state.sms_log.some(x => /IQ-0380/.test(x.id)), { r, sent });
    const u = await R({ jwt: 'uid_dir', studentId: 'IQ-0226', preview: true });
    ok("'+'siz chet el raqami (yaroqsiz) -> telefon yo'q", u.ok && u.blocked === 'nophone' && !/faqat O‘zbekiston/.test(u.blockedMsg || ''), u);
    const k = await R({ jwt: 'uid_dir', studentId: 'IQ-0466', preview: true });
    ok('ota chet el, ona O\'zbekiston -> ona raqami tanlanadi', k.ok && k.phone === '+998 90 123 45 67' && !k.blocked, k);
    const s2 = await R({ jwt: 'uid_dir', studentId: 'IQ-0466', expect: { message: k.message, phone: k.phone } });
    ok('yuborildi O\'zbekiston raqamiga', s2.ok && sent.length === 1 && sent[0].phone === '998901234567', { s2, sent });
    ok('preview javobida intl maydoni yo\'q', !('intl' in k), k); }
  sec('Eskiz shablon NAQSHIGA moslash (ism/oy/summa)');
  { const P1 = "Eslatma: %w uchun %w oy to'lovi hali yopilmagan (qarz: %d so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
    const { R, sent, eskiz } = setup({ templates: { ok: true, list: [{ id: 7, status: 'service', template: P1, original: '' }] } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('naqsh ismga 1 so\'z ruxsat beradi -> ism qisqartirildi (Muhammadiy), mos', p.ok && p.tplFit === true && p.nameShort === true && /^Eslatma: Muhammadiy uchun 09\.2026,10\.2026 oy/.test(p.message) && /qarz: 4510000 so'm/.test(p.message), p);
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p.message, phone: p.phone } });
    ok('yuborildi aynan ko\'rsatilgan matn bilan', r.ok && sent.length === 1 && sent[0].msg === p.message, { r, sent });
    ok('naqshlar keshlanadi (preview+yuborish = 1 so\'rov)', eskiz.tplCalls() === 1, eskiz.tplCalls()); }
  { const P2 = "Eslatma: %w{1,4} uchun %w oy to'lovi hali yopilmagan (qarz: %d{1,3} so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
    const { R } = setup({ templates: { ok: true, list: [{ id: 8, status: 'service', template: P2 }] } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('naqsh 1–4 so\'z -> to\'liq ism', p.ok && p.tplFit === true && p.nameShort === false && /^Eslatma: Qobuljonov Muhammadiy uchun/.test(p.message), p.message); }
  { const { R } = setup({ templates: { ok: true, list: [{ id: 9, status: 'moderation', template: "Eslatma: %w uchun %w oy to'lovi hali yopilmagan (qarz: %d so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy" }] } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('faqat moderatsiyadagi shablon -> tplFit=false (ogohlantirish), matn to\'liq', p.ok && p.tplFit === false && /^Eslatma: Qobuljonov Muhammadiy uchun/.test(p.message), p); }
  { const { R } = setup({ templates: { ok: false, error: 'http_500' } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('naqshlar o\'qilmadi -> tplFit=null, oddiy matn', p.ok && p.tplFit === null && /^Eslatma: Qobuljonov Muhammadiy uchun/.test(p.message), p); }
  { const { R } = setup({ templates: () => { throw new Error('net'); } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('naqsh o\'qishda istisno -> eslatma baribir ishlaydi', p.ok && p.tplFit === null, p); }
  { const P1 = "Eslatma: %w uchun %w oy to'lovi hali yopilmagan (qarz: %d so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
    const slow = ms => () => new Promise(res => setTimeout(() => res({ ok: true, list: [{ id: 7, status: 'service', template: P1 }] }), ms));
    const { R, eskiz } = setup({ templates: slow(200), tplWaitMs: 30 });
    const t0 = Date.now();
    const p1 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('Eskiz sekin -> admin kutib qolmaydi (naqshsiz, tplFit=null)', p1.ok && p1.tplFit === null && Date.now() - t0 < 150 && /^Eslatma: Qobuljonov Muhammadiy uchun/.test(p1.message), { ms: Date.now() - t0, p1 });
    await new Promise(r => setTimeout(r, 260));
    const p2 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('fondagi so\'rov keshni to\'ldirdi -> keyingi oynada mos matn, Eskiz\'ga 1 so\'rov', p2.tplFit === true && /^Eslatma: Muhammadiy uchun/.test(p2.message) && eskiz.tplCalls() === 1, { p2, calls: eskiz.tplCalls() });
    const s = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p1.message, phone: p1.phone } });
    ok('eski (naqshsiz) oynadagi matn bilan tasdiq -> changed (yangi matnni qayta tasdiqlash)', !s.ok && s.changed && s.message === p2.message, s); }
  { const P1 = "Eslatma: %w uchun %w oy to'lovi hali yopilmagan (qarz: %d so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
    const { R, eskiz } = setup({ templates: () => new Promise(res => setTimeout(() => res({ ok: true, list: [{ id: 7, status: 'service', template: P1 }] }), 40)), tplWaitMs: 2000 });
    const [a, b] = await Promise.all([R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true }), R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true })]);
    ok('parallel oynalar bitta Eskiz so\'rovini kutadi', a.tplFit === true && b.tplFit === true && eskiz.tplCalls() === 1, { a: a.tplFit, b: b.tplFit, calls: eskiz.tplCalls() }); }
  { let n = 0;
    const { R, eskiz, setClock } = setup({ templates: () => { n++; if (n === 1) throw new Error('sinxron xato'); return { ok: true, list: [] }; } });
    await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    setClock(Date.parse('2026-10-16T05:02:00.000Z'));                 // 1 daqiqadan keyin (xato keshi tugadi)
    await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('xatodan keyin naqshlar QAYTA so\'raladi (osilib qolgan va\'da yo\'q)', eskiz.tplCalls() === 2, eskiz.tplCalls()); }
  // Ko'rik (R6): yangilash xato/sekin bo'lsa — oxirgi YAXSHI ro'yxat ishlatiladi (mos matn yo'qolmasin)
  { const P1 = "Eslatma: %w uchun %w oy to'lovi hali yopilmagan (qarz: %d so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
    const LIST = { ok: true, list: [{ id: 7, status: 'service', template: P1 }] };
    let n = 0;
    const { R, eskiz, setClock } = setup({ templates: () => { n++; return Promise.resolve(n === 1 ? LIST : { ok: false, error: 'http_502' }); } });
    const p1 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    setClock(T0 + 601e3);                                                       // 10 daqiqa o'tdi -> yangilash, Eskiz 502
    const p2 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('yangilash xato -> oxirgi yaxshi ro\'yxat: mos matn saqlanadi (Muhammadiy, tplFit=true)', p1.tplFit === true && p2.tplFit === true && p2.message === p1.message && eskiz.tplCalls() === 2, { p1: p1.message, p2: p2.message, fit: p2.tplFit, calls: eskiz.tplCalls() });
    setClock(T0 + 601e3 + 30e3); await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('xatodan keyin 1 daqiqa ichida qayta so\'ralmaydi', eskiz.tplCalls() === 2, eskiz.tplCalls());
    setClock(T0 + 601e3 + 61e3); const p3 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('1 daqiqadan keyin yana urinadi, eski ro\'yxat bilan ishlayveradi', eskiz.tplCalls() === 3 && p3.tplFit === true, { calls: eskiz.tplCalls(), fit: p3.tplFit }); }
  { const P1 = "Eslatma: %w uchun %w oy to'lovi hali yopilmagan (qarz: %d so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
    const LIST = { ok: true, list: [{ id: 7, status: 'service', template: P1 }] };
    let n = 0;
    const { R, setClock } = setup({ tplWaitMs: 30, templates: () => { n++; return n === 1 ? Promise.resolve(LIST) : new Promise(res => setTimeout(() => res(LIST), 200)); } });
    const p1 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    setClock(T0 + 601e3);
    const t0 = Date.now(); const p2 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('yangilash sekin -> admin kutmaydi, eski ro\'yxat bilan mos matn', p2.tplFit === true && p2.message === p1.message && Date.now() - t0 < 150, { ms: Date.now() - t0, fit: p2.tplFit });
    await new Promise(r => setTimeout(r, 260)); }
  // Ko'rik (R6): sinov rejimi (yuborish o'chiq) — naqshlar tplReader orqali o'qiladi: sinov matni = haqiqiy matn
  { const P1 = "Eslatma: %w uchun %w oy to'lovi hali yopilmagan (qarz: %d so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy";
    const reader = { n: 0, templates: async () => { reader.n++; return { ok: true, list: [{ id: 7, status: 'service', template: P1 }] }; } };
    const { R, sent } = setup({ dry: true, tplReader: reader });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('sinov rejimi: naqshlar o\'qiladi -> haqiqiy matn (Muhammadiy), tplFit=true', p.ok && p.dry === true && p.tplFit === true && p.nameShort === true && /^Eslatma: Muhammadiy uchun/.test(p.message), p);
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p.message, phone: p.phone } });
    ok('sinov rejimi: tasdiq -> dry, hech narsa yuborilmadi, naqshlar keshdan', r.ok && r.dry === true && sent.length === 0 && reader.n === 1, { r, n: reader.n }); }
  ok('humanEskizError bad_phone:intl', /faqat O‘zbekiston/.test(humanEskizError('bad_phone:intl')));

  sec('Bugun shu raqamga boshqa SMS ketgan — ogohlantirish (bloklamaydi)');
  { const { R, sent, state } = setup();
    state.sms_log.push({ id: 'INV_X__new', phone: '998700143777', type: 'new', status: 'sent', createdAt: '2026-10-16T04:30:00.000Z' });
    state.sms_log.push({ id: 'INV_Y__new', phone: '998700143777', type: 'new', status: 'failed', createdAt: '2026-10-16T04:31:00.000Z' });
    state.sms_log.push({ id: 'INV_Z__new', phone: '998700143777', type: 'new', status: 'sent', createdAt: '2026-10-15T10:00:00.000Z' });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('preview: phoneToday=1 (bugungi sent; failed va kechagi sanalmaydi), bloklanmagan', p.phoneToday === 1 && p.blocked === null, p);
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p.message, phone: p.phone } });
    ok('yuborish bloklanmaydi (admin qarori)', r.ok && sent.length === 1, r);
    const p2 = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('o‘z eslatmasi phoneToday ga qo‘shilmaydi', p2.phoneToday === 1 && p2.blocked === 'sent', p2); }

  sec('Tinch soat (Toshkent 09:00–20:00): ota-onani kechasi bezovta qilmaslik');
  { const { R, sent, state } = setup({ now: Date.parse('2026-10-16T16:30:00Z') });   // Toshkent 21:30
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('preview tunda ishlaydi: matn bor, blocked=quiet, sababi yozilgan', p.ok && p.preview && !!p.message && p.blocked === 'quiet' && /Tinch soat/.test(p.blockedMsg) && /9:00–20:00/.test(p.blockedMsg), p);
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p.message, phone: p.phone } });
    ok('tunda yuborish rad: SMS yo\'q, jurnal yo\'q', !r.ok && /Tinch soat/.test(r.error) && sent.length === 0 && state.sms_log.length === 0, r); }
  { const { R, sent } = setup({ now: Date.parse('2026-10-16T03:59:00Z') });   // Toshkent 08:59
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('08:59 — hali tinch soat', !r.ok && /Tinch soat/.test(r.error) && sent.length === 0, r); }
  { const { R, sent } = setup({ now: Date.parse('2026-10-16T04:00:00Z') });   // Toshkent 09:00
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('09:00 — yuboriladi', r.ok && sent.length === 1, r); }
  { const { R, sent } = setup({ now: Date.parse('2026-10-16T14:59:00Z') });   // Toshkent 19:59
    ok('19:59 — yuboriladi', (await R({ jwt: 'uid_dir', studentId: 'IQ-9255' })).ok && sent.length === 1); }
  { const { R, sent } = setup({ now: Date.parse('2026-10-16T16:30:00Z'), smsCfg: { sendHours: [8, 22] } });   // 21:30, oyna 8–22
    ok('sozlangan oyna [8,22] — 21:30 da yuboriladi', (await R({ jwt: 'uid_dir', studentId: 'IQ-9255' })).ok && sent.length === 1); }
  { const { R, sent } = setup({ now: Date.parse('2026-10-16T16:30:00Z') });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-0700', preview: true });
    ok('qarz yo\'q bo\'lsa — avvalgi sabab (nodebt) ustun', p.blocked === 'nodebt' && sent.length === 0, p); }

  // ---- PKG-9: Sozlamalar → «📱 Xabarnomalar» (notify_settings) ----
  sec('Xabarnoma sozlamalari: o‘chirish, faol matn, soatlar, o‘qilmasa — config.json');
  const NSROWS = extra => [
    { id: 'general', enabled: true, smsActive: null, hourFrom: 9, hourTo: 20 },
    { id: 'debt_reminder', enabled: false, smsActive: null, hourFrom: null, hourTo: null },
    { id: 'manual_remind', enabled: true, smsActive: null, hourFrom: null, hourTo: null },
  ].map(r => Object.assign(r, (extra || {})[r.id] || {}));
  { const { R, sent, state } = setup(); state.notify_settings = NSROWS({ manual_remind: { enabled: false } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('qo‘lda eslatma o‘chirilgan -> preview blocked=off (sababi Sozlamalar)', p.ok && p.blocked === 'off' && /Xabarnomalar/.test(p.blockedMsg), p);
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('o‘chirilgan -> yuborilmaydi, jurnal yo‘q', !r.ok && r.code === 'off' && sent.length === 0 && state.sms_log.length === 0, r); }
  { const { R, sent, state } = setup(); state.notify_settings = NSROWS({ manual_remind: { smsActive: 'Hurmatli ota-ona, {name} qarzi {due} som ({month}). IQROR' } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', preview: true });
    ok('faol matn Sozlamalardan (qo‘lda eslatma)', p.message === 'Hurmatli ota-ona, Qobuljonov Muhammadiy qarzi 4510000 som (09.2026,10.2026). IQROR' && p.tplSource === 'settings', p);
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255', expect: { message: p.message, phone: p.phone } });
    ok('shu matn yuboriladi', r.ok && sent.length === 1 && sent[0].msg === p.message, { r, sent }); }
  { const { R, state } = setup({ smsCfg: { templates: { remind: 'CFG {name} {due}' } } }); state.notify_settings = NSROWS({ debt_reminder: { smsActive: 'QARZ {name} {due}' } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9268', preview: true });
    ok('qo‘lda matn bo‘sh -> «Qarz eslatmasi» faol matni (config.json’dan ustun)', p.message === "QARZ O'g'iloy Qobuljonova 2900000" && p.tplSource === 'settings-debt', p); }
  { const { R, state } = setup({ smsCfg: { templates: { remind: 'CFG {name} {due}' } } }); state.notify_settings = NSROWS({ manual_remind: { smsActive: '   ' } });
    const p = await R({ jwt: 'uid_dir', studentId: 'IQ-9268', preview: true });
    ok('Sozlamalarda matn yo‘q (bo‘shliq) -> config.json matni', p.message === "CFG O'g'iloy Qobuljonova 2900000" && p.tplSource === 'config', p); }
  { const { R, sent, state } = setup({ now: Date.parse('2026-10-16T16:30:00Z') });   // Toshkent 21:30
    state.notify_settings = NSROWS({ general: { hourFrom: 8, hourTo: 22 } });
    ok('umumiy soat 8–22 (Sozlamalar) -> 21:30 da yuboriladi', (await R({ jwt: 'uid_dir', studentId: 'IQ-9255' })).ok && sent.length === 1); }
  { const { R, sent, state } = setup({ now: Date.parse('2026-10-16T09:30:00Z') });   // Toshkent 14:30
    state.notify_settings = NSROWS({ manual_remind: { hourFrom: 9, hourTo: 13 } });
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('qo‘lda eslatma soati 9–13 -> 14:30 da tinch soat (umumiydan ustun)', !r.ok && r.code === 'quiet' && /9:00–13:00/.test(r.error) && sent.length === 0, r); }
  { const { R, sent, state } = setup({ now: Date.parse('2026-10-16T16:30:00Z'), smsCfg: { sendHours: [8, 22] } });
    state.notify_settings = NSROWS({ manual_remind: { enabled: false } }); state.__failSelect = { notify_settings: true };
    const r = await R({ jwt: 'uid_dir', studentId: 'IQ-9255' });
    ok('sozlama o‘qilmadi -> config.json (sendHours 8–22, o‘chirish e’tiborsiz) — avvalgidek', r.ok && sent.length === 1, r); }

  sec('Ommaviy eslatma (sms-remind-batch): belgilanganlarga, har biriga bir xil qoidalar');
  { const { R } = setup();
    ok('batch funksiyasi bor', typeof R.batch === 'function');
    ok('JWT yo‘q -> rad', (await R.batch({ studentIds: ['IQ-9255'] })).code === 'auth');
    ok('kassir -> rad', (await R.batch({ jwt: 'uid_kas', studentIds: ['IQ-9255'] })).code === 'forbidden');
    ok('ro‘yxat yo‘q -> xato', /tanlanmagan/.test((await R.batch({ jwt: 'uid_dir' })).error || ''));
    ok('bo‘sh qiymatlar -> xato', /tanlanmagan/.test((await R.batch({ jwt: 'uid_dir', studentIds: ['', ' ', null] })).error || ''));
    const many = Array.from({ length: 51 }, (_, i) => 'X' + i);
    ok('51 ta -> rad (ko‘pi bilan 50)', /50/.test((await R.batch({ jwt: 'uid_dir', studentIds: many })).error || '')); }
  { const { R, sent, state } = setup();
    const ids = ['IQ-9255', 'IQ-9255', 'IQ-9268', 'IQ-0700', 'IQ-0380', 'IQ-0400', 'NOPE'];
    const p = await R.batch({ jwt: 'uid_dir', studentIds: ids, preview: true });
    const st = Object.fromEntries((p.results || []).map(x => [x.studentId, x]));
    ok('preview: takror olib tashlandi (6 ta), hech narsa yuborilmadi/yozilmadi', p.ok && p.preview && p.results.length === 6 && sent.length === 0 && state.sms_log.length === 0, p);
    ok('preview: tayyor 2 ta (matn, niqoblangan raqam)', st['IQ-9255'].status === 'ready' && st['IQ-9268'].status === 'ready' && st['IQ-9255'].phone === '+998 70 *** ** 77' && /Qobuljonov/.test(st['IQ-9255'].message), st);
    ok('preview: qarzsiz / chet el raqami / to‘qnashuv / topilmadi -> o‘tkaziladi (sabab bilan)', st['IQ-0700'].code === 'nodebt' && st['IQ-0380'].code === 'nophone' && st['IQ-0400'].code === 'student' && st['NOPE'].code === 'student' && ['IQ-0700', 'IQ-0380', 'IQ-0400', 'NOPE'].every(k => st[k].status === 'skipped' && st[k].error), st);
    ok('preview: yig‘ma', p.summary.ready === 2 && p.summary.skipped === 4 && p.summary.total === 6, p.summary);
    const r = await R.batch({ jwt: 'uid_fin', studentIds: ids });
    const rs = Object.fromEntries(r.results.map(x => [x.studentId, x]));
    ok('yuborish: 2 ta yuborildi, 4 ta o‘tkazildi', r.ok && r.summary.sent === 2 && r.summary.skipped === 4 && r.summary.failed === 0 && sent.length === 2, r.summary);
    ok('jurnal: ikkalasi remind, sentBy = moliya menejeri', ['remind__IQ-9255__2026-10-16', 'remind__IQ-9268__2026-10-16'].every(id => { const x = state.sms_log.find(y => y.id === id); return x && x.status === 'sent' && x.sentBy === 'uid_fin'; }), state.sms_log);
    ok('natijada raqam niqoblangan (to‘liq raqam yo‘q)', r.results.every(x => x.phone === '' || /^\+998 \d\d \*\*\* \*\* \d\d$/.test(x.phone)) && !JSON.stringify(r).includes('700143777') && !JSON.stringify(r).includes('014 37'), r.results);
    const r2 = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-9255', 'IQ-9268'] });
    ok('takror ommaviy -> bugun yuborilgan (o‘tkazildi), ikkinchi SMS yo‘q', r2.summary.sent === 0 && r2.results.every(x => x.status === 'skipped' && x.code === 'sent') && sent.length === 2, r2); }
  { const { R, sent } = setup({ now: Date.parse('2026-10-16T16:30:00Z') });   // tinch soat
    const r = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-0700', 'IQ-9255', 'IQ-9268', 'IQ-0300'] });
    ok('tinch soat: birinchi to‘siqdan keyin qolganlari o‘sha sabab bilan o‘tkaziladi, SMS yo‘q', r.ok && sent.length === 0 && r.results[0].code === 'nodebt' && r.results.slice(1).every(x => x.status === 'skipped' && x.code === 'quiet'), r.results); }
  { const { R, sent, state } = setup({ smsCfg: { remindMaxPerHour: 2 } });
    const r = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-9255', 'IQ-9268', 'IQ-0300', 'IQ-0500'] });
    ok('soatlik limit 2: 2 ta yuborildi, keyingilari limit sababi bilan', r.summary.sent === 2 && sent.length === 2 && r.results.slice(2).every(x => x.status === 'skipped' && x.code === 'limit') && state.sms_log.length === 2, r.results); }
  { const { R, sent, state } = setup({ failNext: 1 });
    const r = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-9268', 'IQ-9255'] });
    ok('Eskiz rad etdi (1-chisi) -> xato, keyingisi baribir yuboriladi', r.results[0].status === 'failed' && r.results[0].code === 'eskiz' && r.results[1].status === 'sent' && sent.length === 1, r.results); }
  { const { R, state } = setup(); state.notify_settings = NSROWS({ manual_remind: { enabled: false } });
    const r = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-9255', 'IQ-9268'] });
    ok('qo‘lda eslatma o‘chirilgan -> hammasi off', r.results.every(x => x.status === 'skipped' && x.code === 'off'), r.results); }
  { let t = T0; const st = {}; st.__now = () => t;
    const sb = makeFake(st);
    st.users = [{ id: 'uid_dir', role: 'director', status: 'active' }];
    st.students = [1, 2, 3].map(k => ({ id: 'b' + k, studentId: 'IQ-B' + k, name: 'Bola' + k }));
    st.student_private = [1, 2, 3].map(k => ({ id: 'b' + k, parentPhone: '99890700000' + k }));
    st.invoices = [1, 2, 3].map(k => ({ id: 'IQ-B' + k + '__2026-10', studentId: 'IQ-B' + k, month: '2026-10', amount: 100, paidAmount: 0, status: 'pending' }));
    st.sms_log = [];
    const sent = [];
    const eskiz = { send: async (ph, m) => { sent.push(ph); t += 25e3; return { ok: true, id: 'e' + sent.length }; } };   // har SMS 25 s
    const R = makeSmsRemind({ sb, eskiz, smsCfg: {}, now: () => t, verifyJwt: async j => j });
    const r = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-B1', 'IQ-B2', 'IQ-B3'] });
    ok('vaqt chegarasi (40 s): 2 ta yuborildi, 3-chisi «vaqt tugadi» (qayta yuborish xavfsiz)', sent.length === 2 && r.results[2].status === 'skipped' && r.results[2].code === 'time' && /qayta/.test(r.results[2].error), r.results); }

  sec('Ommaviy ko‘rib chiqish: limitlar holati (faqat ma’lumot)');
  { const { R, state } = setup({ smsCfg: { remindMaxPerHour: 5, remindMaxPerDay: 7 } });
    const p0 = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-9255', 'IQ-9268'], preview: true });
    ok('preview: limits bor (5/7, ishlatilgan 0, qoldi 5)', p0.limits && p0.limits.perHour === 5 && p0.limits.perDay === 7 && p0.limits.usedHour === 0 && p0.limits.usedDay === 0 && p0.limits.left === 5, p0.limits);
    await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-9255', 'IQ-9268'] });
    const p1 = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-0300'], preview: true });
    ok('2 ta yuborilgandan keyin: soatlik 2, kunlik 2, qoldi 3', p1.limits && p1.limits.usedHour === 2 && p1.limits.usedDay === 2 && p1.limits.left === 3, p1.limits);
    const p2 = await R.batch({ jwt: 'uid_fin', studentIds: ['IQ-0300'], preview: true });
    ok('boshqa foydalanuvchi: soatlik 0 (o‘ziniki), kunlik 2 (maktab), qoldi 5', p2.limits && p2.limits.usedHour === 0 && p2.limits.usedDay === 2 && p2.limits.left === 5, p2.limits);
    const r = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-0300'] });
    ok('yuborish javobida limits yo‘q (faqat ko‘rib chiqishda)', r.ok && !('limits' in r), r);
    const before = state.sms_log.length;
    await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-0500'], preview: true });
    ok('limit ma’lumoti jurnalga hech narsa yozmaydi', state.sms_log.length === before); }
  { const { R, state } = setup(); state.__failSelect = { sms_log: true };
    const p = await R.batch({ jwt: 'uid_dir', studentIds: ['IQ-9255'], preview: true });
    ok('jurnal o‘qilmasa -> limits null (ko‘rib chiqish baribir javob beradi)', p.ok && p.limits === null, p); }

  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
