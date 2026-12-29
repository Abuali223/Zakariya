// Har bir ochiq funksiya (public.*) hech bo'lmasa bitta SQL to'plamda (migration/test-*.sql) nomi bilan uchraydi: yangi funksiya sinovsiz qolmasin.
//   Nom bo'yicha tekshiruv — to'liq sinalganini anglatmaydi, faqat umuman unutilganini topadi.  Ishga tushirish: node tests/rpc-qamrov.test.mjs
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url';
const M = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'migration');
const all = fs.readdirSync(M), rd = f => fs.readFileSync(path.join(M, f), 'utf8');
const chain = [...rd('run-all.sql').matchAll(/^\\ir (\S+\.sql)/gm)].map(m => m[1]);
const made = new Set(), dropped = new Set();
for (const f of chain) for (const m of rd(f).matchAll(/^\s*(create or replace function|create function|drop function if exists) public\.(\w+)/gim)) /^drop/i.test(m[1]) ? dropped.add(m[2]) : made.add(m[2]);
const tests = all.filter(f => /^test-.*\.sql$/.test(f)).map(rd).join('\n');
const miss = [...made].filter(n => !new RegExp('\\b' + n + '\\b').test(tests)).sort();
if (made.size < 250) { console.log(`✗ FAIL: funksiyalar topilmadi (${made.size})`); process.exit(1); }
console.log(miss.length ? `✗ FAIL: SQL sinovi yo'q funksiyalar: ${miss.join(', ')}` : `✓ ${made.size} ta ochiq funksiyaning hammasi SQL to'plamlarda uchraydi\n1 passed, 0 failed`);
process.exit(miss.length ? 1 : 0);
