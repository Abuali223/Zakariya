// «Chat» ekrani (assets/js/chat.js) sof funksiyalari va sahifalarga ulanishi. Kim nimani ko'rishi — migration/test-chat.sql.
//   Ishga tushirish: node --test assets/js/chat.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { esc, classLbl, linkify, fileMime, fileKind, sizeTxt, fileProblem, timeTxt, dayTxt, purgeTxt, sumUnread, errMsg } from './chat.js';
const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

test('matn doim ekranlanadi; faqat https havola bosiladi', () => {
  assert.equal(esc('<b>"\'&'), '&lt;b&gt;&quot;&#39;&amp;');
  assert.equal(linkify('<img src=x onerror=1>'), '&lt;img src=x onerror=1&gt;');
  const h = linkify('Dars: https://youtu.be/abc?a=1&b=2.');
  assert.match(h, /<a href="https:\/\/youtu\.be\/abc\?a=1&amp;b=2" target="_blank" rel="noopener noreferrer nofollow">/); assert.ok(h.endsWith('</a>.'));
  for (const s of ['javascript:alert(1)', 'http://x.uz', 'https://ali:parol@x.uz/', 'https://localhost', 'data:text/html,x']) assert.doesNotMatch(linkify(s), /<a /, s);
  assert.doesNotMatch(linkify('https://x.uz/"onmouseover="alert(1)'), /<a [^>]*onmouseover/);
});

test('sinf nomi: oddiy, tayyorlov, variativ, rus sinfi', () => {
  assert.equal(classLbl('uz-5-B', 'uz'), '5-B'); assert.equal(classLbl('ru-5-B', 'uz'), '5-B (rus)'); assert.equal(classLbl('ru-5-B', 'ru'), '5-B (рус.)');
  assert.match(classLbl('uz-0-A', 'uz'), /^Tayyorlov/); assert.match(classLbl('uz-13-X', 'uz'), /^Variativ/); assert.equal(classLbl('', 'uz'), '');
});

test('fayl turi va hajmi: rasm, PDF, video; qolgani rad', () => {
  const L = { imageMb: 5, pdfMb: 10, videoMb: 20 };
  assert.equal(fileMime({ name: 'A.PDF', type: '' }), 'application/pdf'); assert.equal(fileMime({ name: 'a.jpg', type: 'image/jpg' }), 'image/jpeg');
  assert.equal(fileMime({ name: 'a.pdf', type: 'text/html' }), '', 'turi boshqa — kengaytmaga ishonilmaydi'); assert.equal(fileMime({ name: 'a.svg', type: 'image/svg+xml' }), '');
  assert.equal(fileKind('video/quicktime'), 'video'); assert.equal(fileKind('text/html'), '');
  assert.equal(fileProblem({ name: 'a.pdf', type: 'application/pdf', size: 10e6 }, L, false, 'uz'), '');
  assert.match(fileProblem({ name: 'a.pdf', type: 'application/pdf', size: 10e6 + 1 }, L, false, 'uz'), /10 MB/);
  assert.equal(fileProblem({ name: 'a.mp4', type: 'video/mp4', size: 20e6 }, L, true, 'uz'), ''); assert.match(fileProblem({ name: 'a.mp4', type: 'video/mp4', size: 20e6 + 1 }, L, true, 'uz'), /20 MB/);
  assert.ok(fileProblem({ name: 'a.mp4', type: 'video/mp4', size: 5 }, L, false, 'uz'), 'o‘quvchiga video yopiq'); assert.ok(fileProblem({ name: 'a.docx', type: '', size: 5 }, L, true, 'ru')); assert.ok(fileProblem({ name: 'a.pdf', type: '', size: 0 }, L, true, 'uz'));
  assert.equal(sizeTxt(1500000), '1,5 MB'); assert.equal(sizeTxt(12e6), '12 MB'); assert.equal(sizeTxt(300), '1 KB');
});

test('eng katta video nginx chegarasiga (sarlavhasi bilan) sig‘adi', () => {
  const ngx = read('migration/deploy/nginx.conf.example'), sql = read('migration/chat.sql');
  const api = ngx.slice(ngx.indexOf('server_name api.iqror.uz')), lim = Number(api.match(/client_max_body_size\s+(\d+)m;/)[1]);
  const max = Number(sql.match(/"videoMb"\s+int\s+not null default \d+\s+check \("videoMb"\s+between 1 and (\d+)\)/)[1]);
  assert.ok(max * 1e6 + 65536 <= lim * 1048576); assert.match(sql, /v_max \* 1000000::bigint/); assert.doesNotMatch(sql, /1048576/);
});

test('vaqt — Toshkent bo‘yicha; tozalash sanasi va ogohlantirish', () => {
  assert.equal(timeTxt('2027-01-10T20:05:00Z'), '01:05');
  const now = '2027-01-11T06:00:00Z';
  assert.equal(dayTxt('2027-01-10T20:05:00Z', now, 'uz'), 'Bugun'); assert.equal(dayTxt('2027-01-10T18:00:00Z', now, 'uz'), 'Kecha');
  assert.equal(dayTxt('2026-12-24T06:00:00Z', now, 'uz'), '24-dekabr 2026'); assert.equal(dayTxt('2027-01-02T06:00:00Z', now, 'ru'), '2 января');
  assert.match(purgeTxt({ purgeOn: '2027-06-30', warn: false }, 'uz'), /30-iyun/); assert.notEqual(purgeTxt({ purgeOn: '2027-06-30', warn: true }, 'uz'), purgeTxt({ purgeOn: '2027-06-30', warn: false }, 'uz')); assert.equal(purgeTxt(null, 'uz'), '');
});

test('o‘qilmaganlar yig‘indisi va xato matnlari', () => {
  assert.equal(sumUnread([{ unread: 2, unreadClass: 1 }, { unread: '3' }, {}]), 6); assert.equal(sumUnread(null), 0);
  assert.match(errMsg({ code: 'PGRST202', message: 'x' }, 'uz'), /yoqilmagan/); assert.match(errMsg(new TypeError('Failed to fetch'), 'uz'), /Internet/);
  assert.equal(errMsg({ code: '22023', message: 'Fayl juda katta' }, 'uz'), 'Fayl juda katta'); assert.doesNotMatch(errMsg({ code: '22023', message: 'Fayl juda katta' }, 'ru'), /Fayl/);
  assert.doesNotMatch(errMsg({ message: 'new row violates row-level security policy' }, 'uz'), /row-level/);
});

test('ulanish: panel va kabinet bitta moduldan, chiqishda to‘xtaydi, bucket yopiq', () => {
  const A = read('admin.html'), K = read('index.html'), Q = read('migration/chat.sql');
  assert.match(A, /function chatTabOk\(\)\{ return !!bootUid && \(SESSION\.isAdmin \|\| SESSION\.role==='teacher'\); \}/);
  assert.match(A, /if\(!user\)\{ bootUid=null;[^\n]*chatStop\(\)[^\n]*CHAT_KEEP=\{\}/); assert.match(A, /if\(tab==='chat'\) return renderChat\(\);/);
  assert.match(K, /id="kab-chat"/); assert.match(K, /stopKabBus\(\); stopKabChat\(\);/); assert.match(K, /mode:'family', studentId:s\.id/);
  for (const s of [A, K]) assert.match(s, /uploadBytesNoOverwrite\(x\.ref\(x\.getStorage\(app,'chat'\)/);
  assert.match(Q, /values \('chat', 'chat', false,/); assert.match(read('migration/run-all.sql'), /\\ir doc-prints\.sql\s+[^\n]*\n(?:--[^\n]*\n)*\\ir chat\.sql/);
});

test('ikki bo‘lim: umumiy va maxsus; umumiyga ota-ona hisobidan ham yoziladi, farzand nomi bilan', () => {
  const C = read('assets/js/chat.js'), A = read('admin.html'), Q = read('migration/chat.sql');
  for (const x of ["gen: 'Umumiy chat'", "priv: 'Maxsus chat'", "gen: 'Общий чат'", "priv: 'Личный чат'"]) assert.ok(C.includes(x), x);
  assert.match(C, /fam && !c\.studentId \? \{ p_as: c\.asId \|\| null \} : \{\}/); assert.match(C, /data-s="classWrite"/);
  assert.match(Q, /"classWrite" text not null default 'family'/); assert.match(Q, /drop function if exists public\.chat_send\(uuid, text, text, text, text, text, text, uuid\[\]\);/);
  assert.match(A, /Number\(x\.unread\)\|\|0\)\+\(Number\(x\.unreadClass\)\|\|0\)/, 'menyu belgisi umumiyni ham sanaydi');
});
