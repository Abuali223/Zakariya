// chat-cleanup.test.cjs — chat tozalashining tartibi (auth/chat-cleanup.cjs), TARMOQSIZ: soxta baza va Storage.
//   Baza qoidalari (qaysi xabar muddati o'tgan) — migration/test-chat.sql. Ishga tushirish: node chat-cleanup.test.cjs
'use strict';
const { makeChatCleanup } = require('./chat-cleanup.cjs');
let pass = 0, failN = 0;
function ok(name, c) { if (c) pass++; else { failN++; console.log('  ✗', name); } }
// due — muddati kelgan fayllar; keep — o'chirilmasligi kerak bo'lganlar
function world({ due = 0, storageFail = null, sticky = false, rpcFail = null, msgs = 3 } = {}) {
  const w = { files: new Set(Array.from({ length: due }, (_, i) => 'eski/' + String(i).padStart(4, '0'))), keep: new Set(['yangi/1']), buckets: new Set(), calls: [], logs: [], commits: 0, msgs };
  w.sb = {
    rpc: async (fn, p) => {
      w.calls.push(fn);
      if (rpcFail === fn) return { data: null, error: { message: 'baza javob bermadi', code: '08006' } };
      if (fn === 'chat_purge_paths') return { data: { cutoff: '2027-07-01', paths: [...w.files].slice(0, p.p_limit) } };
      if (fn === 'chat_purge_commit') { w.commits++; const left = w.files.size ? 1 : 0; const m = left ? 0 : w.msgs; w.msgs -= m; const f = due - w.files.size; due = w.files.size; return { data: { files: f, bytes: f * 1048576, messages: m, left } }; }
      return { error: { message: '?' } };
    },
    storage: { from: b => { w.buckets.add(b); return { remove: async ps => {
      if (storageFail && storageFail(w)) return { error: { message: 'storage o‘chiq' } };
      if (!sticky) ps.forEach(p => w.files.delete(p));
      return { data: ps, error: null };
    } }; } },
  };
  w.C = makeChatCleanup({ sb: w.sb, log: s => w.logs.push(s), warn: s => w.logs.push(s) });
  return w;
}
(async () => {
  let w = world(), r = await w.C.run();
  ok('muddati kelgan fayl yo‘q — Storage chaqirilmaydi, baza tekshiriladi', r.ok && w.buckets.size === 0 && w.commits === 1);
  w = world({ due: 250 }); r = await w.C.run();
  ok('250 ta fayl bo‘lib-bo‘lib o‘chadi (3 marta), faqat «chat» bucket', r.ok && r.removed === 250 && r.files === 250 && r.messages === 3 && w.files.size === 0 && [...w.buckets].join() === 'chat');
  ok('boshqa fayllarga tegilmadi', w.keep.size === 1);
  ok('jurnalda yo‘l yo‘q, faqat sonlar', w.logs.length === 1 && !/eski\//.test(w.logs.join()) && /3 xabar, 250 fayl/.test(w.logs[0]));
  r = await w.C.run(); ok('takror — hech narsa', r.ok && !r.files && !r.messages && w.logs.length === 1);
  let n = 0; w = world({ due: 250, storageFail: () => ++n === 2 }); r = await w.C.run();
  ok('Storage o‘rtada uzilsa: xato qaytadi, xabarlar qoladi', !r.ok && r.files === 100 && r.messages === 0 && r.left === 1 && w.files.size === 150);
  r = await w.C.run(); ok('keyingi safar qolgani o‘chadi', r.ok && r.files === 150 && r.messages === 3 && w.files.size === 0);
  w = world({ due: 5, sticky: true }); r = await w.C.run();
  ok('Storage «ok» deb, fayl o‘chmasa — cheksiz aylanmaydi', !r.ok && w.calls.length < 6 && r.messages === 0);
  w = world({ due: 5, rpcFail: 'chat_purge_paths' }); r = await w.C.run();
  ok('baza javob bermasa — hech narsa o‘chmaydi', !r.ok && w.buckets.size === 0 && w.commits === 0 && w.files.size === 5);
  w = world({ due: 5 }); const [a, b] = await Promise.all([w.C.run(), w.C.run()]);
  ok('bir vaqtda ikki marta ishlamaydi', a.ok && b.skipped && w.commits === 1);
  w = world({ due: 5 }); r = await w.C.dry(); ok('--dry hech narsa o‘chirmaydi', r.files === 5 && w.files.size === 5 && w.commits === 0);
  w = world({ due: 2 }); const stop = w.C.start({ firstMs: 5, everyMs: 20 }); await new Promise(z => setTimeout(z, 60)); stop();
  ok('xizmat ichida o‘zi ishlaydi', w.files.size === 0 && w.commits >= 2);
  console.log(`chat-cleanup: ${pass} o‘tdi, ${failN} xato`);
  if (failN) process.exit(1);
})();
