// pay-gen.test.mjs — qayta audit 2026-12-17, C2 (to'lovlar / avans / hisob-fakturalar) sahifa tomoni. admin.html'dan HAQIQIY kod o'qiladi
//   (nomi bo'yicha yuqori darajadagi funksiyalar, inv-parts.test.mjs dagi usul) va bazasiz ishga tushiriladi; ulanish (handler ichidagi
//   chaqiruvlar) — manba matni bo'yicha:
//   • R8-4  «Hisob-fakturalar yaratish» yangi fakturani FAQAT INSERT qiladi (pmCreateInvoice -> createDoc): shu orada boshqa oyna yaratgan
//           (23505) faktura ustiga yozilmaydi — oraliqda tushgan to'lov o'chmaydi; batch.set (upsert) yo'q;
//   • R2-3  generatsiyadagi avans qo'llash — server qoidasi (pmSweepCredit -> credit_sweep_student), apply_payment(sid, 0) emas; o'quvchilar
//           generatsiya / qayta hisoblashdan oldin yangidan o'qiladi;
//   • R8-5  «✏️ Avansni tuzatish» ko'rsatilgan avansni (p_expected) yuboradi, 'stale' javobida yozmasdan tarixni yangilaydi;
//   • R4-6  bo'lish ulushlari yig'indisi to'lov summasiga tiyin aniqligida teng (qoldiq oxirgi o'quvchiga — splitAllocsExact).
//   node --test assets/js/pay-gen.test.mjs        Ma'lumotlar to'qima («Sinov …»).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const ADM = readFileSync(new URL('../../admin.html', import.meta.url), 'utf8');
// Yuqori darajadagi e'lon (0-ustundan): function / async function / const — bir qatorli yoki tanasi surilgan ko'p qatorli.
function decl(name) {
  const L = ADM.split('\n');
  const i = L.findIndex(l => l.startsWith(`function ${name}(`) || l.startsWith(`async function ${name}(`) || new RegExp(`^const ${name}\\s*=`).test(l));
  if (i < 0) return '';
  const out = [L[i]];
  for (let j = i + 1; j < L.length; j++) { const l = L[j]; if (l === '' || /^\s/.test(l)) { out.push(l); continue; } if (l.startsWith('}')) out.push(l); break; }
  return out.join('\n');
}
function load(names, extra) {
  const ctx = vm.createContext(Object.assign({ console }, extra || {}));
  vm.runInContext(names.map(decl).join('\n') + `\n;this.__t = { ${names.map(n => `${n}: typeof ${n} === 'undefined' ? undefined : ${n}`).join(', ')} };`, ctx);
  return ctx.__t;
}
const plain = v => JSON.parse(JSON.stringify(v));
// pm-gen / pm-recalc / ph-fix ishlovchilari (manba bo'lagi): tugma ishlovchisidan keyingi ishlovchigacha
const block = (from, to) => { const a = ADM.indexOf(from), b = ADM.indexOf(to, a + 1); return a >= 0 && b > a ? ADM.slice(a, b) : ''; };
const GEN = block("if($('#pm-gen')) $('#pm-gen').addEventListener('click'", "if($('#pm-recalc')) $('#pm-recalc').addEventListener('click'");
const RECALC = block("if($('#pm-recalc')) $('#pm-recalc').addEventListener('click'", "if($('#pm-clear')) $('#pm-clear').addEventListener('click'");
const FIX = block("const fx=$('#ph-fix'); if(fx) fx.onclick=async()=>{", 'body.querySelectorAll(\'[data-cancelpay]\')');
const SPLIT = block('const doSplit=async()=>{', 'const updateFoot=()=>{');

test('manba bo\'laklari topildi', () => {
  assert.ok(GEN.length > 1000 && RECALC.length > 1000 && FIX.length > 200 && SPLIT.length > 200, 'pm-gen / pm-recalc / ph-fix / doSplit bo\'laklari');
});

// ---------- R8-4 ----------
test('R8-4: pmCreateInvoice — sof INSERT (createDoc); mavjud faktura (23505) — false, ustiga yozilmaydi', async () => {
  const DB = { 'S1__2026-12': { status: 'paid', paidAmount: 1500000 } };
  const calls = [];
  const fake = {
    db: {}, doc: (_db, t, id) => ({ t, id }),
    createDoc: async (ref, data) => { calls.push(['create', ref.id]); if (DB[ref.id]) { const e = new Error('duplicate key value violates unique constraint "invoices_pkey"'); e.code = '23505'; throw e; } DB[ref.id] = data; },
    setDoc: async (ref) => { calls.push(['set', ref.id]); throw new Error('setDoc (upsert) chaqirilmasligi kerak'); },
  };
  const T = load(['pmCreateInvoice'], fake);
  assert.equal(typeof T.pmCreateInvoice, 'function', 'pmCreateInvoice admin.html da yuqori darajadagi funksiya');
  assert.equal(await T.pmCreateInvoice('S1__2026-12', { status: 'pending', paidAmount: 0 }), false, 'mavjud (to\'langan) faktura — yaratilmadi');
  assert.deepEqual(DB['S1__2026-12'], { status: 'paid', paidAmount: 1500000 }, 'to\'lov saqlandi');
  assert.equal(await T.pmCreateInvoice('S2__2026-12', { status: 'pending', paidAmount: 0 }), true, 'yangi faktura yaratildi');
  assert.deepEqual(plain(calls), [['create', 'S1__2026-12'], ['create', 'S2__2026-12']], 'faqat createDoc');
  // boshqa xato — yuqoriga (jim yutilmaydi)
  const T2 = load(['pmCreateInvoice'], Object.assign({}, fake, { createDoc: async () => { const e = new Error('permission denied'); e.code = '42501'; throw e; } }));
  await assert.rejects(T2.pmCreateInvoice('S3__2026-12', {}), /permission denied/);
});
test('R8-4: «Hisob-fakturalar yaratish» fakturani batch.set (upsert) bilan yozmaydi — pmCreateInvoice orqali', () => {
  assert.doesNotMatch(GEN, /batch\.set\(doc\(db,'invoices'/, 'upsert yo\'q');
  assert.doesNotMatch(GEN, /setDoc\(doc\(db,'invoices'/, 'upsert yo\'q');
  assert.match(GEN, /if\(!\(await pmCreateInvoice\(x\.id, x\.inv\)\)\)\{ raced\+\+; continue; \}/, 'mavjud faktura — tegilmaydi, referral qatorlari ham yozilmaydi');
});

// ---------- R2-3 ----------
test('R2-3: pmSweepCredit — server qoidasi (credit_sweep_student); RPC yo\'q (eski baza) — avvalgi apply_payment(sid, 0)', async () => {
  const rpcCalls = [], applied = [];
  const ctx = { rpc: async (fn, p) => { rpcCalls.push([fn, p]); return { ok: true, sid: p.p_sid, applied: false, held: true, credit: 500000 }; },
                applyPaymentClient: async (sid, amt) => { applied.push([sid, amt]); return { ok: true }; } };
  const T = load(['rpcMissing', 'pmSweepCredit'], ctx);
  assert.equal(typeof T.pmSweepCredit, 'function', 'pmSweepCredit admin.html da yuqori darajadagi funksiya');
  const r = await T.pmSweepCredit('IQ-9201');
  assert.deepEqual(plain(rpcCalls), [['credit_sweep_student', { p_sid: 'IQ-9201' }]]);
  assert.equal(r.held, true); assert.equal(applied.length, 0, 'apply_payment(sid, 0) to\'g\'ridan-to\'g\'ri chaqirilmadi');
  const T2 = load(['rpcMissing', 'pmSweepCredit'], Object.assign({}, ctx, { rpc: async () => { const e = new Error('Could not find the function public.credit_sweep_student'); e.code = 'PGRST202'; throw e; } }));
  const r2 = await T2.pmSweepCredit('T-2');
  assert.deepEqual(plain(applied), [['T-2', 0]], 'eski baza — avvalgi yo\'l'); assert.equal(r2.applied, true);
});
test('R2-3: generatsiya avansni pmSweepCredit bilan qo\'llaydi (ushlab turilganlar xabarda); o\'quvchilar generatsiya / qayta hisoblashdan oldin yangidan o\'qiladi', () => {
  assert.doesNotMatch(GEN, /applyPaymentClient\(cd\.id, 0\)/, 'to\'g\'ridan-to\'g\'ri apply_payment(sid, 0) yo\'q');
  assert.match(GEN, /const r=await pmSweepCredit\(cd\.id\);/);
  assert.match(GEN, /if\(r && r\.held\) heldL\.push\(/);
  for (const [nm, b] of [['pm-gen', GEN], ['pm-recalc', RECALC]]) {
    const i = b.indexOf("students=await loadCol('students','order'); cache.students=students;");
    assert.ok(i > 0, nm + ': o\'quvchilar yangidan o\'qiladi');
    assert.ok(i < b.indexOf('pmLoadCtx(month, students'), nm + ': hisoblashdan OLDIN');
  }
});

// ---------- R8-5 ----------
test('R8-5: «Avansni tuzatish» ko\'rsatilgan avansni (p_expected) yuboradi; «stale» — yozilmadi, tarix yangilanadi', () => {
  assert.match(FIX, /rpc\('adjust_credit', \{ p_sid:String\(sid\), p_new_credit:nv, p_note:[^}]*p_expected:credit \}\)/);
  assert.match(FIX, /res\.reason==='stale'\)\{ toast\([^;]*;\s*openPayHistory\(sid, name\); return; \}/);
});

// ---------- R4-6 ----------
test('R4-6: splitAllocsExact — yaxlitlash qoldig\'i oxirgi o\'quvchiga, yig\'indi tiyin aniqligida', () => {
  const T = load(['splitAllocsExact']);
  assert.equal(typeof T.splitAllocsExact, 'function', 'splitAllocsExact admin.html da yuqori darajadagi funksiya');
  let r = T.splitAllocsExact({ 'T-G': 500000, 'T-H': 500000 }, 1000000.40);
  assert.deepEqual(plain(r), { allocs: [{ sid: 'T-G', amount: 500000 }, { sid: 'T-H', amount: 500000.4 }], ok: true }, 'kasr summa: 0,40 oxirgisiga');
  r = T.splitAllocsExact({ 'T-G': 500000, 'T-H': 500000 }, 999999.60);
  assert.deepEqual(plain(r.allocs), [{ sid: 'T-G', amount: 500000 }, { sid: 'T-H', amount: 499999.6 }]); assert.equal(r.ok, true);
  r = T.splitAllocsExact({ 'IQ-1': 1666667, 'IQ-2': 1666667, 'IQ-3': 1666666 }, 5000000);
  assert.deepEqual(plain(r), { allocs: [{ sid: 'IQ-1', amount: 1666667 }, { sid: 'IQ-2', amount: 1666667 }, { sid: 'IQ-3', amount: 1666666 }], ok: true }, 'butun summa — o\'zgarmaydi');
  r = T.splitAllocsExact({ 'IQ-1': 400000, 'IQ-2': 500000 }, 1000000);
  assert.equal(r.ok, false, 'haqiqiy farq (100 000) — tuzatilmaydi, rad');
  r = T.splitAllocsExact({ 'IQ-1': 0, 'IQ-2': 300000.4 }, 300000.4);
  assert.deepEqual(plain(r), { allocs: [{ sid: 'IQ-2', amount: 300000.4 }], ok: true }, 'nol ulush tashlanadi; yaxlitlangan 300 000 + 0,40');
  assert.match(SPLIT, /const \{ allocs, ok:exact \}=splitAllocsExact\(picked, total\);/, 'bo\'lish oynasi shu funksiyadan foydalanadi');
  assert.doesNotMatch(SPLIT, /Math\.abs\(sum-total\)>0\.5/, '± 0.5 tolerantlik yo\'q');
});
