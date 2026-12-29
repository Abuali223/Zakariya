// stu-mon.test.mjs — qayta audit 2026-12-17 (R2, o'quvchilar): monitoring chegirmasi konteksti va aka-uka oilasi. admin.html'dan HAQIQIY kod
//   o'qiladi (yuqori darajadagi e'lonlar — inv-parts.test.mjs usuli) va Firestore-shim'ning kichik soxta nusxasi (collection / query / where /
//   getDocs / getDoc / doc) bilan bazasiz ishga tushiriladi:
//   • R2-1 — pmLoadCtx (monFullFn): «to'liq qamrov» talabi (5–9 dan tashqari sinflar — sinf ro'yxati bo'yicha) o'quvchining O'Z yozuvlari
//     ASL sinf(lar)idan (origClassKey, bo'lmasa classKey) yig'iladi. Sinf almashtirilganda: (a) o'tgan oy (lag) yozuvlari eski sinfda — ko'chgan
//     bola 20% ni yo'qotmaydi; (b) joriy oy yozuvlarini baza yangi sinfga ko'chiradi (asl kalit bilan) — qabul qiluvchi sinf o'quvchilari to'liq
//     qamrovni yo'qotmaydi. Holatlar migration/test-audit-12-c6.sql (A02, A04, A06) bilan BIR XIL — baza app.monitoring_avg bilan bir xil natija.
//   • R2-5 — computeSiblingSet: oila CAP (8) fakturaga tushadigan bolalar soni bo'yicha — arxivdagi / bitirgan aka-opalar 3 ta o'qiyotgan
//     farzandning avtomatik 10% ini o'chirmaydi; 9 ta fakturaga tushadigan bola (umumiy telefon — begona oila xavfi) — avvalgidek ogohlantirish.
//   node --test assets/js/stu-mon.test.mjs        Ma'lumotlar to'qima («Sinov …»).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
const AL = ADM.split('\n');
// Yuqori darajadagi e'lon (0-ustundan): function / async function / const — bir qatorli yoki tanasi surilgan ko'p qatorli.
function decl(name) {
  const i = AL.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`) || new RegExp(`^const ${name}\\s*=`).test(l));
  if (i < 0) throw new Error('admin.html: e’lon topilmadi — ' + name);
  const out = [AL[i]];
  for (let j = i + 1; j < AL.length; j++) { const l = AL[j]; if (l === '' || /^\s/.test(l)) { out.push(l); continue; } if (l.startsWith('}')) out.push(l); break; }
  return out.join('\n');
}
const NAMES = ['SA_WORKDAYS', 'SA_RULES', 'hmToMin', 'personRules', '_saDate', 'saWorkdaysFor', '_pausesOf', 'inPause', 'billingInterval',
  'trackOf', 'priceKeyOf', 'priceOf', 'pmNum', 'fmtSom', 'INV_PART_LBL', 'invPartKind', 'invPartsNorm', 'invPartsSame', 'invPartsText',
  'computeTuition', 'applyReferral', 'applyReferralUnits', 'reconcileInvoice', 'pmNormPhone', 'pmValidPhone', 'pmSurnameStems',
  'computeSiblingSet', 'sibSlotHeld', 'statusSkipCertain', 'prevMonthStr', 'classKeyOf', 'monSlug', 'MON_SLUG_ALIAS', 'monCanon',
  'MON_DISC_SUBJECTS', 'monDiscountSlugs', 'discGroup', 'discountEffective', 'discApplyEff', 'sickNoteDays', 'pmInvStep', 'pmReferralMaps', 'pmLoadCtx'];
const plain = v => JSON.parse(JSON.stringify(v == null ? null : v));
// Soxta baza: { kolleksiya: { hujjat id: ma'lumot } } — shim'dagi kabi where('f','==' | 'in' | '>', v).
function load(DB) {
  const fake = {
    db: {},
    collection: (_db, name) => ({ name }),
    doc: (_db, name, id) => ({ name, id }),
    where: (f, op, v) => ({ f, op, v }),
    query: (col, ...ws) => ({ name: col.name, ws }),
    getDocs: async q => {
      const ok = d => (q.ws || []).every(w => (w.op === '==' ? d[w.f] === w.v : w.op === 'in' ? w.v.includes(d[w.f]) : w.op === '>' ? d[w.f] > w.v : true));
      return { docs: Object.entries(DB[q.name] || {}).filter(([, d]) => ok(d)).map(([id, d]) => ({ id, data: () => plain(d), exists: () => true })) };
    },
    getDoc: async r => { const d = (DB[r.name] || {})[r.id]; return { id: r.id, exists: () => !!d, data: () => (d ? plain(d) : undefined) }; },
    tkDay: d => String(d || '2026-12-17').slice(0, 10),
    setDoc: async (r, d) => { if (DB.__fail && DB.__fail(r.name)) throw new Error('aloqa uzildi'); (DB[r.name] = DB[r.name] || {})[r.id] = plain(d); }, serverTimestamp: () => 'HOZIR', errMsg: e => String(e.message),
    rpc: async () => ({ cashStep: 500 }), rpcMissing: () => false,
    console,
  };
  const ctx = vm.createContext(fake);
  vm.runInContext(NAMES.map(decl).join('\n') + '\n;this.__x = {' + NAMES.filter(n => !/^[A-Z_]+$/.test(n)).join(',') + '};', ctx);
  return ctx.__x;
}
const baseDB = extra => Object.assign({ students: {}, student_private: {}, discount_requests: {}, referral_requests: {}, referral_ledger: {}, invoices: {},
  attendance: {}, sick_notes: {}, monitoring_bonus: {}, monitoring: {}, config: { finance: { bonusApprovalFrom: '2026-11' } } }, extra || {});
const stu = (id, grade, letter, extra) => Object.assign({ _id: id, studentId: id, name: 'Sinov ' + id, grade, classLetter: letter, lang: 'uz', payStatus: '' }, extra || {});
// Monitoring yozuvi — kalit {studentId}__{oy}__{fan slug}; tasdiqlangan.
const mon = (sid, per, ck, subj, score, extra) => [`${sid}__${per}__${subj.toLowerCase()}`,
  Object.assign({ studentId: sid, classKey: ck, subject: subj, period: per, score, status: 'approved' }, extra || {})];
async function run(month, students, monRows, prices) {
  const DB = baseDB({ price_table: Object.fromEntries(Object.entries(prices).map(([k, v]) => [k, { amount: v }])), monitoring: Object.fromEntries(monRows) });
  const X = load(DB);
  const r = await X.pmLoadCtx(month, students, 0, new Set());
  const out = {};
  students.forEach(s => { const sid = s.studentId; const t = X.computeTuition(s, r.privOf(sid), r.ctx); out[sid] = { full: !!r.ctx.monFullFn(sid), net: t.net, info: t.info }; });
  return { out, r, X };
}
const P10 = { 'uz-10-IT': 3000000, 'uz-10-MED': 3000000 };

test('admin.html: pmLoadCtx, computeSiblingSet va yordamchilar topildi', () => {
  for (const n of ['pmLoadCtx', 'computeSiblingSet', 'monDiscountSlugs', 'billingInterval']) assert.ok(decl(n).length > 0, n);
});

// ---- R2-1 (a): o'tgan oy (lag) — IQ-1201 noyabrda 10-IT da o'qigan (Matematika + Informatika 95), dekabrda 10-MED ga o'tdi. Noyabr yozuvlari
//   eski sinfda qoladi (baza faqat joriy oydan boshlab ko'chiradi). Avval talab — HOZIRGI sinf (10-MED) fanlari: Biologiya + Kimyo -> to'liq emas.
test('R2-1 (lag): ko‘chgan bola o‘tgan oy monitoringi o‘z (eski) sinfi fanlari bilan — to‘liq, 20% saqlanadi; MED sinfdoshlar o‘zgarmaydi', async () => {
  const S = [stu('IQ-1201', 10, 'MED'), stu('IQ-1202', 10, 'MED'), stu('IQ-1203', 10, 'MED')];
  const M = [mon('IQ-1201', '2026-11', 'uz-10-IT', 'Matematika', 95), mon('IQ-1201', '2026-11', 'uz-10-IT', 'Informatika', 95),
    mon('IQ-1202', '2026-11', 'uz-10-MED', 'Biologiya', 100), mon('IQ-1202', '2026-11', 'uz-10-MED', 'Kimyo', 100),
    mon('IQ-1203', '2026-11', 'uz-10-MED', 'Biologiya', 92), mon('IQ-1203', '2026-11', 'uz-10-MED', 'Kimyo', 92)];
  const { out } = await run('2026-12', S, M, P10);
  assert.deepEqual(plain(Object.fromEntries(Object.entries(out).map(([k, v]) => [k, [v.full, v.net]]))),
    { 'IQ-1201': [true, 2400000], 'IQ-1202': [true, 2400000], 'IQ-1203': [true, 2400000] });
  assert.match(out['IQ-1201'].info, /Monitoring 90–99 · 20%/);
});

// ---- R2-1 (b): joriy oy — IQ-1201 dekabr o'rtasida ko'chdi, baza uning dekabr satrlarini 10-MED kalitiga ko'chirdi va ASL sinfni (origClassKey =
//   uz-10-IT) saqladi (monitoring_guard). Avval MED talabi ko'chgan bolaning Matematika + Informatika sini ham o'z ichiga olib (4 fan), MED
//   o'quvchilarining HAMMASI yanvar fakturasida 20% ni yo'qotardi. IQ-1206 — ikki sinfda yozuvi bor (IT dan ko'chgan + MED da Biologiya):
//   talab birlashma (4 fan), Kimyo yo'q -> to'liq emas; IQ-1207 — shu oy yozuvi yo'q (talab — hozirgi sinf). SQL: test-audit-12-c6 A02 / A04 / A06.
test('R2-1 (joriy oy): ko‘chirilgan satr qabul qiluvchi sinf talabini o‘zgartirmaydi — MED-A / MED-B / ko‘chgan bola to‘liq (20%); ikki sinfli — birlashma talabi', async () => {
  const S = [stu('IQ-1201', 10, 'MED'), stu('IQ-1202', 10, 'MED'), stu('IQ-1203', 10, 'MED'), stu('IQ-1206', 10, 'MED'), stu('IQ-1207', 10, 'MED')];
  const moved = { origClassKey: 'uz-10-IT' };
  const M = [mon('IQ-1201', '2026-12', 'uz-10-MED', 'Matematika', 95, moved), mon('IQ-1201', '2026-12', 'uz-10-MED', 'Informatika', 95, moved),
    mon('IQ-1202', '2026-12', 'uz-10-MED', 'Biologiya', 100), mon('IQ-1202', '2026-12', 'uz-10-MED', 'Kimyo', 100),
    mon('IQ-1203', '2026-12', 'uz-10-MED', 'Biologiya', 92), mon('IQ-1203', '2026-12', 'uz-10-MED', 'Kimyo', 92),
    mon('IQ-1206', '2026-12', 'uz-10-MED', 'Matematika', 95, moved), mon('IQ-1206', '2026-12', 'uz-10-MED', 'Informatika', 95, moved),
    mon('IQ-1206', '2026-12', 'uz-10-MED', 'Biologiya', 95)];
  const { out } = await run('2027-01', S, M, P10);
  assert.deepEqual(plain(Object.fromEntries(Object.entries(out).map(([k, v]) => [k, [v.full, v.net]]))),
    { 'IQ-1201': [true, 2400000], 'IQ-1202': [true, 2400000], 'IQ-1203': [true, 2400000], 'IQ-1206': [false, 3000000], 'IQ-1207': [false, 3000000] });
  assert.match(out['IQ-1206'].info, /barcha fanlar tasdiqlanmagan/);
});

test('R2-1: sinf almashmagan o‘quvchi — talab avvalgidek o‘z sinfi fanlari (bitta fan tasdiqlanmagan -> to‘liq emas)', async () => {
  const S = [stu('IQ-1301', 10, 'MED'), stu('IQ-1302', 10, 'MED')];
  const M = [mon('IQ-1301', '2026-11', 'uz-10-MED', 'Biologiya', 95), mon('IQ-1301', '2026-11', 'uz-10-MED', 'Kimyo', 95),
    mon('IQ-1302', '2026-11', 'uz-10-MED', 'Biologiya', 95), mon('IQ-1302', '2026-11', 'uz-10-MED', 'Kimyo', 95, { status: 'pending' })];
  const { out } = await run('2026-12', S, M, P10);
  assert.deepEqual([out['IQ-1301'].full, out['IQ-1302'].full], [true, false]);
});

// ---- R2-5: aka-uka oilasi CAP (8) — 3 ta o'qiyotgan farzand + 6 ta bitirgan / chiqqan aka-opa (bir telefon, bir familiya). pmLoadCtx BARCHA
//   o'quvchilarni (arxiv ham) beradi; avval CAP xom a'zolar soni (9 > 8) bo'yicha -> oila avtomatik 10% olmasdi.
const SIB_PRIV = { parentPhone: '+998 00 111 22 33', fatherName: 'Sinov Karimov Bobur' };
const ACT = [1, 2, 3].map(i => stu(`IQ-95${i}0`, 4 + i, 'A', { name: `Sinov Karimov Bola${i}` }));
const ARCH = [1, 2, 3, 4, 5, 6].map(i => stu(`IQ-94${i}0`, 11, 'A', { name: `Sinov Karimov Eski${i}`, payStatus: 'chiqdi', exitReason: 'bitirdi',
  exitAt: `202${i % 2 ? 5 : 6}-05-31`, stopFrom: `202${i % 2 ? 5 : 6}-05-31` }));
test('R2-5: 3 ta o‘qiyotgan + 6 ta bitirgan aka-opa — CAP fakturaga tushadiganlar bo‘yicha: uchala farzand 10% oladi, ogohlantirish yo‘q', () => {
  const X = load(baseDB());
  const canBill = s => !X.billingInterval(s, '2026-12').skip;
  const r = X.computeSiblingSet(ACT.concat(ARCH), () => SIB_PRIV, () => null, canBill, () => 0, null);
  assert.deepEqual([...r.tenHolders].sort(), ['IQ-9510', 'IQ-9520', 'IQ-9530']);
  assert.equal(r.famBill['IQ-9510'], 3);
  assert.ok(!r.conflicts.some(c => /Oila hajmi/.test(c)), r.conflicts.join(' | '));
});
test('R2-5: 9 ta fakturaga tushadigan bola bir telefon + familiyada — avvalgidek CAP: avtomatik chegirma yo‘q, ogohlantirishda shu 9 ta', () => {
  const X = load(baseDB());
  const many = ACT.concat([4, 5, 6, 7, 8, 9].map(i => stu(`IQ-96${i}0`, 5, 'B', { name: `Sinov Karimov Uka${i}` })));
  const canBill = s => !X.billingInterval(s, '2026-12').skip;
  const r = X.computeSiblingSet(many.concat(ARCH), () => SIB_PRIV, () => null, canBill, () => 0, null);
  assert.deepEqual([...r.tenHolders], []);
  const c = r.conflicts.find(x => /Oila hajmi/.test(x)) || '';
  assert.match(c, /Oila hajmi 9 > 8/);
  assert.doesNotMatch(c, /IQ-94[1-6]0/, 'arxivdagi bola ro‘yxatda emas');
  assert.equal(r.famBill['IQ-9510'], 0);
});
test('R2-5: canBillFn berilmasa (hamma fakturaga tushadi) — CAP avvalgidek a’zolar soni bo‘yicha', () => {
  const X = load(baseDB());
  const r = X.computeSiblingSet(ACT.concat(ARCH), () => SIB_PRIV, () => null, null, () => 0, null);
  assert.deepEqual([...r.tenHolders], []);
  assert.ok(r.conflicts.some(c => /Oila hajmi 9 > 8/.test(c)));
});
test('R2-5: faktura yaratish konteksti (pmLoadCtx) — arxiv ro‘yxatda bo‘lsa ham uchala o‘qiyotgan farzand fakturasi 10% bilan', async () => {
  const S = ACT.concat(ARCH);
  const DB = baseDB({ price_table: { 'uz-5': { amount: 3000000 }, 'uz-6': { amount: 3000000 }, 'uz-7': { amount: 3000000 }, 'uz-11': { amount: 3000000 } },
    student_private: Object.fromEntries(S.map(s => [s._id, SIB_PRIV])) });
  const X = load(DB);
  const r = await X.pmLoadCtx('2026-12', S, 0, new Set());
  const nets = ACT.map(s => { const t = X.computeTuition(s, r.privOf(s.studentId), r.ctx); return [s.studentId, t.net, t.info]; });
  assert.deepEqual(nets, [['IQ-9510', 2700000, 'Aka-uka · 10%'], ['IQ-9520', 2700000, 'Aka-uka · 10%'], ['IQ-9530', 2700000, 'Aka-uka · 10%']]);
  assert.ok(!r.conflicts.some(c => /Oila hajmi/.test(c)), r.conflicts.join(' | '));
});

// ---- Faktura yaxlitlanadigan qadam — serverdan yangidan; o'qilmasa — xato (faktura noto'g'ri qadam bilan yozilmaydi), funksiya yo'q — 0 ----
test('pmInvStep: kassa sozlamasi; kalit yo‘q — 500; funksiya yo‘q — 0; tarmoq xatosi — xato', async () => {
  const run1 = (rpc, missing) => { const c = vm.createContext({ rpc, rpcMissing: () => missing }); vm.runInContext(decl('pmInvStep') + '\n;this.f = pmInvStep;', c); return c.f(); };
  assert.deepEqual([await run1(async () => ({ cashStep: 1000 })), await run1(async () => ({ cashStep: 0 })), await run1(async () => ({}))], [1000, 0, 500]);
  assert.equal(await run1(async () => { throw new Error('404'); }, true), 0);
  await assert.rejects(run1(async () => { throw new Error('Failed to fetch'); }, false), /Failed to fetch/);
});
// ---- «Pul ta'siri» (chegirma so'rovi) — yangi fakturadagi bilan bir xil yaxlitlangan summa ----
test('discImpactTxt: oldin → keyin summalari fakturadagidek yaxlit', () => {
  const c = vm.createContext({ curMonth: () => '2027-01', esc: String, KASSA: { state: { cashStep: 500 } } });
  vm.runInContext(['trackOf', 'priceKeyOf', 'priceOf', 'fmtSom', 'discGroup', 'discountEffective', 'roundDue', 'invStepNow', 'discImpactTxt'].map(decl).join('\n') + '\n;this.f = discImpactTxt;', c);
  const s = stu('IQ-1401', 5, 'A'), f = (kind, price, params) => c.f({ kind, studentId: 'IQ-1401', params: params || {}, fromMonth: '2027-01' }, s, { 'uz-5': price }, []).replace(/[\u00a0\u202f]/g, ' ');
  assert.match(f('teacher_child', 2900500), /2 900 500 so‘m → <b>1 450 500 so‘m<\/b>/);
  assert.match(f('contract', 2900300, { contractAmount: 2111167 }), /2 900 000 so‘m → <b>2 111 000 so‘m<\/b>/);
  assert.match(f('sibling_force', 2999000), /≈ −300 000 so‘m\/oy/);   // 2 999 000 → 2 699 100 → 2 699 000
});

// ---- Tavsiya bonusi: noyabr fakturasi bonus bilan yaratilgan, jurnal qatori esa yozilmay qolgan (aloqa uzilgan). Noyabr qayta yaratilmay dekabr
//   yaratilsa — bonus ikkinchi marta berilmasin; jurnal noyabr oyi bilan tiklansin. Eski (kartadagi) va yangi (tasdiqlangan so'rov) qoidada.
test('tavsiya bonusi: jurnalga yozilmay qolgani keyingi oyda ikkinchi marta qo‘llanmaydi', async () => {
  const S = [stu('IQ-1401', 10, 'MED'), stu('IQ-1402', 10, 'MED')], NOV = 'IQ-1401__2026-11';
  const bon = async (yangi, inv, fail) => {
    const DB = baseDB({ price_table: Object.fromEntries(Object.entries(P10).map(([k, v]) => [k, { amount: v }])), invoices: inv ? { [NOV]: Object.assign({ studentId: 'IQ-1401', month: '2026-11', status: 'pending', amount: 2700000, referralUsedIds: ['IQ-1402'] }, inv) } : {} });
    if (yangi) { DB.config.finance.discountApprovalFrom = '2026-10'; DB.referral_requests['IQ-1402'] = { status: 'approved', referrerId: 'IQ-1401' }; } else DB.student_private['IQ-1402'] = { referrerId: 'IQ-1401' };
    if (fail) DB.__fail = n => n === 'referral_ledger';
    const X = load(DB), net = async m => { const r = await X.pmLoadCtx(m, S, 0, new Set()), M = X.pmReferralMaps(S, r.privOf, r.ledger, m, r.refOpts), t = X.computeTuition(S[0], r.privOf('IQ-1401'), r.ctx);
      X.applyReferralUnits(t, M.existRef['IQ-1401'] || 0, M.pendingRef['IQ-1401'] || [], M.unit); return t.net; };
    return { dek: await net('2026-12'), noy: await net('2026-11'), L: plain(DB.referral_ledger['IQ-1402']) }; };
  for (const yangi of [false, true]) {
    assert.deepEqual(await bon(yangi, {}), { dek: 3000000, noy: 2700000, L: { referrerId: 'IQ-1401', amount: 300000, month: '2026-11', appliedAt: 'HOZIR' } }, 'tiklandi: ' + yangi);
    assert.deepEqual(await bon(yangi, {}, true), { dek: 3000000, noy: 2700000, L: null }, 'jurnal yana yozilmasa ham ikki marta berilmaydi: ' + yangi);
    assert.equal((await bon(yangi, null)).dek, 2700000, 'ishlatilmagan bonus — beriladi: ' + yangi);
    for (const status of ['canceled', 'reversed']) assert.equal((await bon(yangi, { status })).dek, 2700000, 'bekor qilingan fakturadagi bonus ishlatilmagan: ' + status + yangi);
    assert.equal((await bon(yangi, { studentId: 'IQ-9999' })).dek, 2700000, 'boshqa o‘quvchi fakturasi hisoblanmaydi: ' + yangi);
  }
});
