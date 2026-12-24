// =====================================================================
// chat.js — «Chat»: o'qituvchi va o'quvchilar yozishmasi (egasi, 2026-12-24). Bitta komponent ikki joyda:
//   admin.html  — o'qituvchi (sinf × fan) va Direktor (hammasini o'qiydi, shikoyatlar, sozlamalar);
//   index.html  — kabinet: o'quvchi / ota-ona o'z fanlari bo'yicha.
//   Har xonada ikki bo'lim (egasi, 2026-12-25): «Umumiy chat» — butun sinf (studentId yo'q), «Maxsus chat» — o'qituvchi va bitta o'quvchi.
//     Ochiq suhbat tepasida ham shu ikki tugma turadi. Umumiyga kim yozishi — sozlama (chat_rooms.classWrite).
//   mountChat(ctx) -> { stop, refresh }.  ctx: { host, rpc(fn,p), put(path,blob,type), url(path) -> imzolangan havola, lang:'uz'|'ru',
//     mode:'staff'|'family', studentId (family), admin (Direktor), toast(t,bad), onUnread(n), addHomework({classKey,subject,text,dueDate}),
//     visible() — ixtiyoriy: ekran ko'rinib turibdimi (yig'ilgan bo'limda ochiq suhbat o'qilmaydi va «o'qildi» bo'lib qolmaydi),
//     onInfo({ err, rooms, why }) — ixtiyoriy: ro'yxat yuklangach / yuklanmagach (kabinet kartasining bitta qatori uchun; why — xona yo'qligining sababi),
//     keep:{} — sahifa ko'rinishi qayta chizilganda yozilayotgan matn va ochiq suhbat saqlanadigan joy (chiqishda chaqiruvchi yangilaydi) }.
//   HUQUQNI BU FAYL HAL QILMAYDI: kim qaysi chatni ko'rishi va yozishi — serverda (migration/chat.sql); bu yerda faqat ko'rinish.
//   Fayl: rasm brauzerda kichraytiriladi (1600 px, JPEG — joylashuv va qurilma ma'lumoti ham o'chadi), PDF va video — o'zicha, chegara bilan.
//   Sof funksiyalar (chat.test.mjs): classLbl, linkify, fileKind, fileProblem, sizeTxt, dayTxt, timeTxt, purgeTxt, sumUnread, errMsg.
// =====================================================================

// ---------------------------------------------------------------- sof funksiyalar
export const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const TZ = 'Asia/Tashkent';
const MON = { uz: ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentabr', 'oktabr', 'noyabr', 'dekabr'],
  ru: ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'] };
export function classLbl(ck, lang) {
  const m = /^([a-z]+)-(\d+)-(.*)$/i.exec(String(ck || '')); if (!m) return String(ck || '');
  const g = Number(m[2]), ru = lang === 'ru', L = m[3] && m[3] !== '-' ? m[3] : '';
  const nm = g === 0 ? (ru ? 'Подготовительный' : 'Tayyorlov') : g === 13 ? (ru ? 'Вариатив' : 'Variativ') : String(g);
  const t = L ? (/^\d+$/.test(nm) && L.length <= 2 ? nm + '-' + L : nm + ' «' + L + '»') : nm + (/^\d+$/.test(nm) ? (ru ? ' класс' : '-sinf') : '');
  return m[1].toLowerCase() === 'ru' ? t + (ru ? ' (рус.)' : ' (rus)') : t;
}
// Matn -> xavfsiz HTML: hamma belgi ekranlanadi, faqat https:// havolalar bosiladigan bo'ladi.
export function linkify(s) {
  return String(s == null ? '' : s).split(/(https:\/\/[^\s<>"'`]+)/g).map((p, i) => {
    if (i % 2 === 0) return esc(p);
    const m = /^(.*?)([).,;:!?\]»]*)$/.exec(p), u = m[1];
    let ok = false; try { const x = new URL(u); ok = x.protocol === 'https:' && !x.username && !x.password && x.hostname.includes('.'); } catch (e) { ok = false; }
    return ok ? `<a href="${esc(u)}" target="_blank" rel="noopener noreferrer nofollow">${esc(u)}</a>${esc(m[2])}` : esc(p);
  }).join('');
}
const TYPES = { 'image/jpeg': 'image', 'image/png': 'image', 'image/webp': 'image', 'application/pdf': 'pdf', 'video/mp4': 'video', 'video/quicktime': 'video', 'video/webm': 'video' };
const EXT = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', pdf: 'application/pdf', mp4: 'video/mp4', mov: 'video/quicktime', webm: 'video/webm' };
// Fayl turi: brauzer turini bermasa (ba'zi Android) — kengaytmadan.
export function fileMime(f) {
  const t = String((f && f.type) || '').toLowerCase().split(';')[0]; if (TYPES[t]) return t; if (t === 'image/jpg') return 'image/jpeg';
  if (t && t !== 'application/octet-stream') return '';
  const m = /\.([a-z0-9]+)$/i.exec(String((f && f.name) || '')); return (m && EXT[m[1].toLowerCase()]) || '';
}
export const fileKind = mime => TYPES[String(mime || '').toLowerCase()] || '';
export function sizeTxt(b) { b = Number(b) || 0; return b >= 1e6 ? (b / 1e6).toFixed(b >= 1e7 ? 0 : 1).replace(".", ",") + " MB" : Math.max(1, Math.round(b / 1e3)) + " KB"; }   // 1 MB = 1 000 000 bayt (serverda ham)
// Yuborishdan oldingi tekshiruv (server baribir qayta tekshiradi). Rasm kichraytirilgani uchun asl hajmi 25 MB gacha.
export function fileProblem(f, limits, canVideo, lang) {
  const T = TXT[lang] || TXT.uz, k = fileKind(fileMime(f)), L = limits || {}, sz = Number(f && f.size) || 0;
  if (!k) return T.badType; if (!sz) return T.emptyFile;
  if (k === 'video' && !canVideo) return T.noVideo;
  const max = k === 'image' ? 25 : k === 'pdf' ? (L.pdfMb || 10) : (L.videoMb || 20);
  return sz > max * 1e6 ? T.tooBig(max) + (k === 'video' ? ' ' + T.videoHint : '') : '';
}
const parts = d => { const o = {}; new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).formatToParts(d).forEach(p => { o[p.type] = p.value; }); return o; };
const dayKey = v => { const p = parts(new Date(v)); return `${p.year}-${p.month}-${p.day}`; };
export const timeTxt = v => { const p = parts(new Date(v)); return `${p.hour}:${p.minute}`; };
const dmTxt = (k, lang) => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(k || '')); if (!m) return String(k || ''); const mn = (MON[lang] || MON.uz)[Number(m[2]) - 1]; return lang === 'ru' ? `${Number(m[3])} ${mn}` : `${Number(m[3])}-${mn}`; };
export function dayTxt(v, now, lang) {
  const T = TXT[lang] || TXT.uz, k = dayKey(v), t = dayKey(now || new Date()), y = dayKey(new Date(new Date(now || Date.now()).getTime() - 864e5));
  return k === t ? T.today : k === y ? T.yesterday : dmTxt(k, lang) + (k.slice(0, 4) !== t.slice(0, 4) ? ' ' + k.slice(0, 4) : '');
}
export const purgeTxt = (st, lang) => { const T = TXT[lang] || TXT.uz; return st && st.purgeOn ? (st.warn ? T.purgeWarn(dmTxt(st.purgeOn, lang)) : T.purgeNote(dmTxt(st.purgeOn, lang))) : ''; };
export const sumUnread = rooms => (rooms || []).reduce((a, r) => a + (Number(r.unread) || 0) + (Number(r.unreadClass) || 0), 0);
export function errMsg(e, lang) {
  const T = TXT[lang] || TXT.uz, c = String((e && e.code) || ''), m = String((e && (e.message || e.error)) || '');
  if (/PGRST202|42883/.test(c) || /could not find the function/i.test(m)) return T.notReady;
  if (/failed to fetch|network|load failed|timeout|fetch failed/i.test(m) || (e && e.name === 'AbortError')) return T.offline;
  if (/jwt|PGRST30/i.test(m + c)) return T.relogin;
  if (/exceeded the maximum|too large|\b413\b/i.test(m + String((e && (e.statusCode || e.status)) || ''))) return T.srvBig;
  if (lang === 'ru') return c === '54000' || /54000/.test(c) ? T.limit : c === '42501' ? T.denied : T.fail;
  return /row-level security|permission denied/i.test(m) ? T.denied : (m || T.fail);
}
const uuid = () => { if (globalThis.crypto && crypto.randomUUID) return crypto.randomUUID(); const b = crypto.getRandomValues(new Uint8Array(16)); b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
  const h = [...b].map(x => x.toString(16).padStart(2, '0')).join(''); return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`; };

// ---------------------------------------------------------------- matnlar
const TXT = {
  uz: { title: 'Chat', loading: 'Yuklanmoqda…', back: '‹ Orqaga', gen: 'Umumiy chat', genSub: { teacher: 'Butun sinf ko‘radi, faqat o‘qituvchi yozadi', student: 'Butun sinf ko‘radi, o‘quvchilar ham yozadi', family: 'Butun sinf ko‘radi va yozadi' },
    priv: 'Maxsus chat', privSub: 'Faqat siz va o‘qituvchi ko‘radi (Direktor ham o‘qiy oladi)', privSubT: 'Bitta o‘quvchi bilan, sinfdoshlari ko‘rmaydi', genWarn: 'Bu yerga yozganingizni butun sinf ko‘radi.', genAsk: 'Savol, uy vazifasi va e’lonlar shu yerda.', notice: 'Direktor barcha yozishmalarni o‘qiy oladi.', noTeacher: 'O‘qituvchi biriktirilmagan', noRoomsF: 'Farzandning sinfiga hali fan o‘qituvchisi biriktirilmagan.', noRoomsK: '{c} sinfiga hozircha fan o‘qituvchisi biriktirilmagan. Sinf noto‘g‘ri bo‘lsa yoki o‘qituvchi bor bo‘lsa, maktabga ayting.', noKid: 'Farzand hozir hech bir sinfda ko‘rinmayapti. Maktabga ayting.', parOff: 'Maktab ota-onalar uchun chatni hozircha yopgan.', noRoomsT: 'Sizga hali sinf va fan biriktirilmagan. Direktorga ayting.',
    noRoomsA: 'Hali yozishma yo‘q.', empty: 'Hali xabar yo‘q.', emptyAsk: 'Tushunmagan mavzuni yozing, daftaringiz rasmini ham yuborishingiz mumkin.', older: 'Oldingi xabarlar', ph: 'Xabar yozing…', send: 'Yuborish', attach: 'Fayl qo‘shish', hw: 'Uy vazifasi', due: 'Topshirish', hwSec: '«Uy vazifalari» bo‘limiga ham qo‘shilsin',
    hwSecFail: 'Xabar yuborildi, lekin «Uy vazifalari» bo‘limiga qo‘shilmadi. O‘sha bo‘limda qo‘lda kiriting.', hwFile: 'Vazifa chatdagi faylda', readOnlyClass: 'Umumiy chatga faqat o‘qituvchi yozadi. Savolingizni «Maxsus chat»da yozing.', readOnlyPar: 'Umumiy chatga o‘qituvchi va o‘quvchilar yozadi. Savolingizni «Maxsus chat»da yozing.', readOnly: 'Bu yozishmani faqat o‘qish mumkin.', readAdmin: 'Direktor: faqat o‘qish.',
    del: 'O‘chirish', delQ: 'Xabar o‘chirilsinmi?', hide: 'Yashirish', hideQ: 'Xabar hammadan yashirilsinmi? Sizga ko‘rinib turadi.', report: 'Shikoyat', reportQ: 'Nima bo‘ldi? Shikoyat Direktorga boradi:', reported: 'Shikoyat yuborildi', deleted: 'Xabar o‘chirilgan', deletedAdm: 'Direktor yashirgan', parent: 'ota-ona hisobi', teacher: 'o‘qituvchi',
    today: 'Bugun', yesterday: 'Kecha', open: 'Ochish', show: 'Ko‘rish', left: 'sinfda emas', search: 'O‘quvchini qidirish…', pupils: 'O‘quvchilar', me: 'Siz', sending: 'Yuborilmoqda…', prep: 'Fayl tayyorlanmoqda…', parentNote: n => `Xabar ${n ? n + ' nomidan, ' : ''}«ota-ona hisobi» belgisi bilan boradi.`,
    purgeNote: d => `Xabar va fayllar ${d} kuni oxirida o‘chiriladi.`, purgeWarn: d => `${d} kuni oxirida chatdagi barcha xabar va fayllar o‘chiriladi. Kerakli fayllarni hozir saqlab oling.`,
    badType: 'Faqat rasm (JPG, PNG, WEBP), PDF yoki video (MP4, MOV, WEBM).', emptyFile: 'Fayl bo‘sh.', noVideo: 'Videoni faqat o‘qituvchi yuboradi.', tooBig: n => `Fayl juda katta: ko‘pi bilan ${n} MB.`, videoHint: 'Uzun videoni YouTube’ga qo‘yib, havolasini yuboring.', max5: 'Bitta xabarga ko‘pi bilan 5 ta fayl.', badImg: 'Rasmni o‘qib bo‘lmadi.', srvBig: 'Server bu hajmdagi faylni qabul qilmadi. Kichikroq fayl yuboring.',
    notReady: 'Chat bu serverda hali yoqilmagan.', offline: 'Internet yo‘q. Matn saqlanib turibdi, qayta yuboring.', offlineLoad: 'Internetni tekshiring.', relogin: 'Seans tugagan. Chiqib, qayta kiring.', limit: 'Bugungi chegara tugadi.', denied: 'Bu chat sizga biriktirilmagan.', fail: 'Bajarilmadi. Qayta urinib ko‘ring.', off: 'Chat hozir o‘chirilgan.', fileFail: 'Faylni ochib bo‘lmadi: ',
    tabTalk: 'Suhbatlar', tabRep: 'Shikoyatlar', tabSet: 'Sozlamalar', noRep: 'Shikoyat yo‘q.', done: 'Ko‘rib chiqildi', toTalk: 'Suhbatni ochish', msgs: 'xabar', wrote: 'yozgan' },
  ru: { title: 'Чат', loading: 'Загрузка…', back: '‹ Назад', gen: 'Общий чат', genSub: { teacher: 'Видит весь класс, пишет только учитель', student: 'Видит весь класс, ученики тоже пишут', family: 'Видит и пишет весь класс' },
    priv: 'Личный чат', privSub: 'Видите только вы и учитель (директор тоже может читать)', privSubT: 'С одним учеником, одноклассники не видят', genWarn: 'Всё, что вы здесь напишете, увидит весь класс.', genAsk: 'Здесь вопросы, домашние задания и объявления.', notice: 'Директор может читать всю переписку.', noTeacher: 'Учитель не назначен', noRoomsF: 'Классу ребёнка пока не назначены учителя-предметники.', noRoomsK: 'Классу {c} пока не назначен учитель-предметник. Если класс указан неверно или учитель есть, сообщите школе.', noKid: 'Ребёнок сейчас не числится ни в одном классе. Сообщите школе.', parOff: 'Школа пока закрыла чат для родителей.', noRoomsT: 'Вам пока не назначены класс и предмет. Сообщите директору.',
    noRoomsA: 'Переписки пока нет.', empty: 'Сообщений пока нет.', emptyAsk: 'Напишите, какая тема непонятна. Можно отправить и фото тетради.', older: 'Предыдущие сообщения', ph: 'Напишите сообщение…', send: 'Отправить', attach: 'Добавить файл', hw: 'Домашнее задание', due: 'Сдать до', hwSec: 'Добавить и в раздел «Домашние задания»',
    hwSecFail: 'Сообщение отправлено, но в раздел «Домашние задания» не добавлено.', hwFile: 'Задание в файле в чате', readOnlyClass: 'В общий чат пишет только учитель. Свой вопрос задайте в «Личном чате».', readOnlyPar: 'В общий чат пишут учитель и ученики. Свой вопрос задайте в «Личном чате».', readOnly: 'Эту переписку можно только читать.', readAdmin: 'Директор: только чтение.',
    del: 'Удалить', delQ: 'Удалить сообщение?', hide: 'Скрыть', hideQ: 'Скрыть сообщение от всех? Вы его будете видеть.', report: 'Пожаловаться', reportQ: 'Что случилось? Жалобу получит директор:', reported: 'Жалоба отправлена', deleted: 'Сообщение удалено', deletedAdm: 'Скрыто директором', parent: 'аккаунт родителя', teacher: 'учитель',
    today: 'Сегодня', yesterday: 'Вчера', open: 'Открыть', show: 'Показать', left: 'не в классе', search: 'Найти ученика…', pupils: 'Ученики', me: 'Вы', sending: 'Отправка…', prep: 'Подготовка файла…', parentNote: n => `Сообщение уйдёт ${n ? 'от имени: ' + n + ', ' : ''}с пометкой «аккаунт родителя».`,
    purgeNote: d => `Сообщения и файлы удаляются в конце дня ${d}.`, purgeWarn: d => `В конце дня ${d} все сообщения и файлы чата будут удалены. Сохраните нужные файлы сейчас.`,
    badType: 'Только фото (JPG, PNG, WEBP), PDF или видео (MP4, MOV, WEBM).', emptyFile: 'Файл пустой.', noVideo: 'Видео отправляет только учитель.', tooBig: n => `Файл слишком большой: не больше ${n} МБ.`, videoHint: 'Длинное видео загрузите на YouTube и отправьте ссылку.', max5: 'Не больше 5 файлов в сообщении.', badImg: 'Не удалось прочитать фото.', srvBig: 'Сервер не принял файл такого размера. Отправьте файл поменьше.',
    notReady: 'Чат на этом сервере ещё не включён.', offline: 'Нет интернета. Текст сохранён, отправьте ещё раз.', offlineLoad: 'Проверьте интернет.', relogin: 'Сеанс закончился. Выйдите и войдите снова.', limit: 'Лимит на сегодня исчерпан.', denied: 'У вас нет доступа к этому чату.', fail: 'Не получилось. Попробуйте ещё раз.', off: 'Чат сейчас отключён.', fileFail: 'Не удалось открыть файл: ',
    tabTalk: 'Переписка', tabRep: 'Жалобы', tabSet: 'Настройки', noRep: 'Жалоб нет.', done: 'Рассмотрено', toTalk: 'Открыть переписку', msgs: 'сообщ.', wrote: 'написал(а)' },
};

const CSS = `.icx{container-type:inline-size;font-size:15px;line-height:1.45}
.icx button{font:inherit;cursor:pointer}
.icx .i-note{font-size:12.5px;color:var(--muted);margin:0 0 10px}
.icx .i-warn{background:#FFF4E5;border:1px solid #F0C98A;color:#7A4B00;border-radius:12px;padding:10px 14px;margin:0 0 12px;font-size:14px;font-weight:600}
.icx .i-tabs{display:flex;gap:6px;margin:0 0 12px;flex-wrap:wrap}
.icx .i-tabs button{border:1px solid var(--border);background:#fff;border-radius:999px;padding:8px 14px;font-weight:600;color:var(--ink);min-height:40px}
.icx .i-tabs button.on{background:var(--teal);border-color:var(--teal);color:#fff}
.icx .i-pane{background:#fff;border:1px solid var(--border);border-radius:16px;overflow:hidden}
.icx .i-row{display:flex;align-items:center;gap:10px;width:100%;text-align:left;border:0;border-bottom:1px solid var(--border-2);background:#fff;padding:12px 16px;min-height:52px;color:var(--ink)}
.icx .i-row:last-child{border-bottom:0}
.icx .i-row:hover,.icx .i-row.on{background:var(--it-bg)}
.icx .i-row .t{flex:1;min-width:0;overflow-wrap:anywhere}.icx .i-row .t b{display:block;font-size:15px}.icx .i-row .t span{display:block;font-size:12.5px;color:var(--muted)}
.icx .i-row .go{color:var(--muted);flex:0 0 auto}
.icx .i-sub{background:var(--bg)}.icx .i-sub .i-row{background:transparent;padding-left:28px}.icx .i-sub .i-row:hover,.icx .i-sub .i-row.on{background:var(--it-bg)}
.icx .i-h{padding:12px 16px 4px;font-weight:700;display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap}.icx .i-h span{font-weight:400;font-size:12.5px;color:var(--muted)}
.icx .i-part{padding:12px 16px 4px 28px;border-top:1px solid var(--border-2)}.icx .i-part b{display:block;font-size:15px}.icx .i-part span{display:block;font-size:12.5px;color:var(--muted)}
.icx .i-ic{flex:0 0 auto;font-size:18px;line-height:1}
.icx .i-seg,.icx .i-parts{display:flex;gap:6px;padding:8px 14px;border-bottom:1px solid var(--border);background:#fff}
.icx .i-pnote{padding:10px 16px;font-size:12.5px;color:var(--muted);border-bottom:1px solid var(--border-2)}
.icx .i-seg button,.icx .i-parts button{flex:1 1 0;min-width:0;display:flex;align-items:center;justify-content:center;gap:6px;border:1px solid var(--border);background:#fff;border-radius:10px;padding:8px 6px;font-weight:600;font-size:14px;color:var(--ink);min-height:44px}
.icx .i-seg button.on,.icx .i-parts button.on{background:var(--teal);border-color:var(--teal);color:#fff}
.icx .i-bd{background:var(--bad,#C0392B);color:#fff;border-radius:999px;min-width:20px;padding:1px 7px;font-size:12px;font-weight:700;text-align:center;flex:0 0 auto}
.icx .i-empty{padding:22px 16px;text-align:center;color:var(--muted)}
.icx .i-find{margin:10px 16px;width:calc(100% - 32px);padding:10px 12px;border:1px solid var(--border);border-radius:10px;font:inherit;font-size:16px;box-sizing:border-box}
.icx .i-chat{display:flex;flex-direction:column;height:min(74vh,720px);min-height:380px}
.icx .i-top{display:flex;align-items:center;gap:10px;padding:10px 14px;border-bottom:1px solid var(--border)}
.icx .i-top .t{flex:1;min-width:0}.icx .i-top .t b{display:block;overflow-wrap:anywhere}.icx .i-top .t span{font-size:12.5px;color:var(--muted)}
.icx .i-back{border:1px solid var(--border);background:#fff;border-radius:10px;padding:8px 12px;font-weight:600;min-height:40px;color:var(--ink);white-space:nowrap}
.icx .i-list{flex:1;overflow-y:auto;overscroll-behavior:contain;padding:12px 14px;background:var(--bg);display:flex;flex-direction:column;gap:8px}
.icx .i-day{align-self:center;font-size:12px;color:var(--muted);background:#fff;border:1px solid var(--border);border-radius:999px;padding:2px 12px;margin:4px 0}
.icx .i-m{max-width:min(86%,560px);background:#fff;border:1px solid var(--border);border-radius:14px 14px 14px 4px;padding:8px 12px;align-self:flex-start}
.icx .i-m.me{align-self:flex-end;background:#E3F1EC;border-color:#CBE3DA;border-radius:14px 14px 4px 14px}
.icx .i-m.hw{border-left:4px solid var(--gold)}
.icx .i-m .w{font-size:12.5px;font-weight:700;color:var(--teal)}.icx .i-m .w i{font-style:normal;font-weight:400;color:var(--muted)}
.icx .i-m .b{white-space:pre-wrap;overflow-wrap:anywhere}.icx .i-m .b a{color:var(--teal);text-decoration:underline}
.icx .i-m .x{color:var(--muted);font-style:italic}
.icx .i-m .hwl{display:inline-block;background:var(--med-bg);color:var(--med-fg);border-radius:8px;padding:2px 8px;font-size:12.5px;font-weight:700;margin:2px 0 4px}
.icx .i-m .f{display:flex;gap:10px;align-items:center;font-size:12px;color:var(--muted);margin-top:4px;flex-wrap:wrap}
.icx .i-m .f button{border:0;background:none;color:var(--muted);text-decoration:underline;padding:4px 2px;font-size:12px}
.icx .i-file{display:flex;align-items:center;gap:8px;width:100%;margin-top:6px;border:1px solid var(--border);background:#fff;border-radius:10px;padding:9px 12px;text-align:left;min-height:44px;color:var(--ink)}
.icx .i-file .n{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.icx .i-file small{color:var(--muted);white-space:nowrap}
.icx .i-img{display:block;border:0;background:var(--border-2);padding:0;margin-top:6px;border-radius:10px;overflow:hidden;min-width:140px;min-height:100px;max-width:100%}
.icx .i-img img{display:block;max-width:100%;max-height:320px;width:auto;height:auto}
.icx video{display:block;max-width:100%;max-height:320px;margin-top:6px;border-radius:10px;background:#000}
.icx .i-ed{border-top:1px solid var(--border);padding:10px 12px;background:#fff}
.icx .i-ed textarea{width:100%;box-sizing:border-box;border:1px solid var(--border);border-radius:12px;padding:10px 12px;font:inherit;font-size:16px;resize:none;min-height:46px;max-height:160px}
.icx .i-ed .r{display:flex;align-items:center;gap:8px;margin-top:8px;flex-wrap:wrap}
.icx .i-ed .r .sp{flex:1}
.icx .i-ed .r label{display:inline-flex;align-items:center;gap:6px;font-size:13.5px;margin:0;font-weight:500;color:var(--ink);text-transform:none;letter-spacing:0;min-height:40px}
.icx .i-ed .r input[type=checkbox]{width:18px;height:18px;margin:0;flex:0 0 auto}
.icx .i-ed .r input[type=date]{border:1px solid var(--border);border-radius:8px;padding:7px 9px;font:inherit;font-size:16px;width:auto}
.icx .i-btn{border:1px solid var(--border);background:#fff;border-radius:10px;padding:9px 14px;font-weight:600;min-height:44px;color:var(--ink)}
.icx .i-btn.p{background:var(--teal);border-color:var(--teal);color:#fff}
.icx .i-btn:disabled{opacity:.55;cursor:default}
.icx .i-att{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px}
.icx .i-att span{display:inline-flex;align-items:center;gap:6px;background:var(--it-bg);border-radius:8px;padding:4px 6px 4px 10px;font-size:13px;max-width:100%;overflow-wrap:anywhere}
.icx .i-att button{border:0;background:none;font-size:18px;line-height:1;padding:6px 8px;color:var(--muted)}
.icx .i-err{color:#A33A1D;font-size:13.5px;margin-top:6px;overflow-wrap:anywhere}
.icx .i-rep{padding:14px 16px;border-bottom:1px solid var(--border-2)}.icx .i-rep:last-child{border-bottom:0}
.icx .i-rep q{display:block;background:var(--bg);border-radius:10px;padding:8px 12px;margin:6px 0;white-space:pre-wrap;overflow-wrap:anywhere;quotes:none}
.icx .i-rep .r{display:flex;gap:8px;flex-wrap:wrap;margin-top:8px}
.icx .i-set{padding:16px;display:grid;gap:14px}.icx .i-set label{display:flex;justify-content:space-between;align-items:center;gap:12px;margin:0;font-size:14.5px;font-weight:500;text-transform:none;letter-spacing:0;color:var(--ink)}
.icx .i-set input[type=number]{width:96px;padding:8px 10px;border:1px solid var(--border);border-radius:8px;font:inherit;font-size:16px}
.icx .i-set select{padding:8px 10px;border:1px solid var(--border);border-radius:8px;font:inherit;font-size:16px;max-width:60%}
.icx .i-set input[type=checkbox]{width:20px;height:20px;flex:0 0 auto}
@container (min-width:860px){.icx .i-two{display:grid;grid-template-columns:340px minmax(0,1fr);gap:14px;align-items:start}.icx .i-two>.i-l{max-height:min(74vh,720px);overflow:auto}.icx .i-two .i-back{display:none}}
@container (max-width:859.98px){.icx .i-two.c>.i-l{display:none}.icx .i-two:not(.c)>.i-r{display:none}}`;

// ---------------------------------------------------------------- komponent
export function mountChat(ctx) {
  const lang = ctx.lang === 'ru' ? 'ru' : 'uz', T = TXT[lang], host = ctx.host, fam = ctx.mode === 'family', adm = !!ctx.admin && !fam;
  const doc = host.ownerDocument;
  if (!doc.getElementById('icx-css')) { const st = doc.createElement('style'); st.id = 'icx-css'; st.textContent = CSS; doc.head.appendChild(st); }
  const keep = ctx.keep || {}; keep.drafts = keep.drafts || {};
  const S = { st: null, tab: 'talk', openRoom: keep.openRoom || '', threads: {}, find: '', cur: keep.cur || null, chat: null, drafts: keep.drafts, dead: false, sig: '', gen: 0, err: '' };
  const URLS = new Map();                     // path -> { u, till } (imzolangan havola 5 daqiqa)
  const q = s => host.querySelector(s), qa = s => [...host.querySelectorAll(s)];
  const say = (m, bad) => { try { ctx.toast ? ctx.toast(m, bad) : (bad && alert(m)); } catch (e) { /* oyna yo'q */ } };
  const E = e => errMsg(e, lang);
  const alive = () => !S.dead && host.isConnected;
  const shown = () => { try { return !ctx.visible || !!ctx.visible(); } catch (e) { return true; } };
  const roomKey = r => [r.classKey, r.subject, r.studentId || ''].join('\u0001');
  const famP = fam ? { p_family: true } : {};      // kabinet: xodim (Direktor, o'qituvchi) ham o'z farzandi chatida — ota-ona
  const args = c => ({ p_class: c.classKey, p_subject: c.subject, p_student: c.studentId || null, ...famP });
  const draft = () => { const k = roomKey(S.cur); return S.drafts[k] || (S.drafts[k] = { text: '', files: [], hw: false, due: '', sec: true, id: uuid(), busy: '', err: '', paint: null }); };
  // Xona chiqmasa — rost sababi: sozlama yopiq / o'quvchi bog'lanmagan yoki sinfi yo'q / shu (nomi yozilgan) sinfga fan o'qituvchisi ulanmagan.
  const noRoomsTxt = () => { if (S.st.parentMode === 'off') return T.parOff; const ks = S.st.kids; if (!Array.isArray(ks)) return T.noRoomsF;
    const k = ks.find(x => !ctx.studentId || x.studentId === ctx.studentId); return k ? T.noRoomsK.split('{c}').join(classLbl(k.classKey, lang)) : T.noKid; };
  const badge = n => n > 0 ? `<span class="i-bd" aria-label="${n}">${n > 99 ? '99+' : n}</span>` : '';
  const genSub = () => T.genSub[(S.st && S.st.classWrite) || 'teacher'] || T.genSub.teacher;
  const rowBtn = (attrs, t, sub, n, on, ic) => `<button type="button" class="i-row${on ? ' on' : ''}" ${attrs}>${ic ? `<span class="i-ic" aria-hidden="true">${ic}</span>` : ''}<span class="t"><b>${esc(t)}</b>${sub ? `<span>${esc(sub)}</span>` : ''}</span>${badge(n)}<span class="go" aria-hidden="true">›</span></button>`;

  host.innerHTML = `<div class="icx"><div class="i-body"><div class="i-pane"><div class="i-empty">${esc(T.loading)}</div></div></div></div>`;
  const root = q('.icx');

  // ---- ro'yxat ----
  const rooms = () => ((S.st && S.st.rooms) || []).filter(r => !fam || !ctx.studentId || r.studentId === ctx.studentId);
  async function loadRooms(quiet) {
    try { S.st = await ctx.rpc('chat_rooms', { ...famP }); S.err = ''; }
    catch (e) { const x = E(e); S.err = x === T.offline ? T.offlineLoad : x; if (quiet && S.st) return; }
    if (!alive()) return;
    if (ctx.onInfo) ctx.onInfo({ err: S.st ? '' : S.err, rooms: rooms().length, why: !S.st || rooms().length ? '' : S.st.enabled ? noRoomsTxt() : T.off });
    if (!alive()) return;
    if (ctx.onUnread && S.st) ctx.onUnread(adm ? Number(S.st.reports) || 0 : sumUnread(rooms()));
    if (S.openRoom && !fam) await loadThreads(S.openRoom, true);
    if (!alive()) return; const first = !q('.i-head'); paintList(quiet); if (first && S.cur && !S.chat && shown()) loadChat();
  }
  async function loadThreads(key, quiet) {
    const [classKey, subject] = key.split('\u0001');
    try { S.threads[key] = await ctx.rpc('chat_threads', { p_class: classKey, p_subject: subject }) || []; }
    catch (e) { if (!quiet) say(E(e), true); }
  }
  function listHtml() {
    const rs = rooms(), cur = S.cur ? roomKey(S.cur) : '';
    if (!rs.length) return `<div class="i-empty">${esc(!S.st.enabled && !adm ? T.off : fam ? noRoomsTxt() : adm ? T.noRoomsA : T.noRoomsT)}</div>`;
    if (fam) return famHtml(rs, cur);
    return rs.map((r, i) => { const k = r.classKey + '\u0001' + r.subject, open = S.openRoom === k;
      const sub = adm ? `${(r.teachers || []).join(', ') || T.noTeacher} · ${r.count} ${T.msgs}` : '';
      const inner = !open ? '' : threadsHtml(k, cur, r);
      return `${rowBtn(`data-room="${i}" aria-expanded="${open}"`, `${classLbl(r.classKey, lang)} · ${r.subject}`, sub, adm ? r.reports : (Number(r.unread) || 0) + (Number(r.unreadClass) || 0), false)}${open ? `<div class="i-sub">${inner}</div>` : ''}`; }).join('');
  }
  // Kabinet: tepada «Umumiy chat | Maxsus chat», ostida fanlar — bitta bosishda shu bo'limdagi suhbat (egasi, 2026-12-25). Tanlov keep'da.
  function famHtml(rs, cur) {
    const n = k => rs.reduce((a, r) => a + (Number(r[k]) || 0), 0), nG = n('unreadClass'), nP = n('unread');
    if (!keep.part) keep.part = !nG && nP ? 'priv' : 'gen';
    const priv = keep.part === 'priv';
    return `<div class="i-parts" role="group" aria-label="${esc(T.title)}">${[['gen', '👥', T.gen, nG], ['priv', '👤', T.priv, nP]].map(([k, ic, l, c]) => `<button type="button" data-part="${k}" aria-pressed="${keep.part === k}" class="${keep.part === k ? 'on' : ''}"><span aria-hidden="true">${ic}</span><span>${esc(l)}</span>${badge(c)}</button>`).join('')}</div>
      <div class="i-pnote">${esc(priv ? T.privSub : genSub())}</div>${rs.map((r, i) => rowBtn(`data-fam="${i}"`, r.subject, (r.teachers || []).join(', ') || T.noTeacher, priv ? r.unread : r.unreadClass, cur === roomKey(priv ? r : { ...r, studentId: '' }))).join('')}`;
  }
  function threadsHtml(k, cur, room) {
    const [classKey, subject] = k.split('\u0001'), th = S.threads[k];
    const top = rowBtn('data-th=""', T.gen, genSub(), room.unreadClass, cur === roomKey({ classKey, subject }), '👥') + `<div class="i-part" data-priv><b>👤 ${esc(T.priv)}</b><span>${esc(T.privSubT)}</span></div>`;
    if (!th) return top + `<div class="i-empty">${esc(T.loading)}</div>`;
    const f = S.find.trim().toLowerCase();
    return top + (th.length > 8 ? `<input class="i-find" type="search" placeholder="${esc(T.search)}" aria-label="${esc(T.search)}" value="${esc(S.find)}">` : '')
      + th.map((t, i) => (f && !String(t.name).toLowerCase().includes(f)) ? '' : rowBtn(`data-th="${i}"`, t.name, [t.left ? T.left : '', t.last ? dayTxt(t.last, null, lang) + ' ' + timeTxt(t.last) : ''].filter(Boolean).join(' · '), t.unread, cur === roomKey({ classKey, subject, studentId: t.studentId }))).join('');
  }
  function headHtml() {
    const w = purgeTxt(S.st, lang);
    return `${S.st && S.st.warn ? `<div class="i-warn" role="status">${esc(w)}</div>` : ''}${adm ? `<div class="i-tabs" role="tablist">${[['talk', T.tabTalk], ['rep', T.tabRep + (S.st && S.st.reports ? ` (${S.st.reports})` : '')], ['set', T.tabSet]].map(([k, l]) => `<button type="button" role="tab" aria-selected="${S.tab === k}" class="${S.tab === k ? 'on' : ''}" data-tab2="${k}">${esc(l)}</button>`).join('')}</div>` : ''}
      <p class="i-note">${esc(adm ? '' : T.notice + ' ')}${esc(S.st && S.st.warn ? '' : w)}</p>`;
  }
  // Butun ko'rinish. Yozish maydoni va suhbat alohida (paintChat) — ro'yxat yangilanganda yozilayotgan matn va kursor buzilmaydi.
  function paint() {
    S.sig = '';
    if (!S.st) { root.innerHTML = `<div class="i-pane"><div class="i-empty">${esc(S.err || T.loading)}${S.err ? `<div style="margin-top:12px"><button type="button" class="i-btn" data-retry>↻</button></div>` : ''}</div></div>`; const b = q('[data-retry]'); if (b) b.onclick = () => loadRooms(); return; }
    root.innerHTML = `<div class="i-head">${headHtml()}</div>${S.tab === 'talk' ? `<div class="i-two${S.cur ? ' c' : ''}"><div class="i-pane i-l"></div><div class="i-r"></div></div>` : '<div class="i-pane i-l"></div>'}`;
    wireTabs();
    if (S.tab === 'rep') return paintReports(); if (S.tab === 'set') return paintSettings();
    paintList(); if (S.cur) paintChat();
  }
  function wireTabs() { qa('[data-tab2]').forEach(b => { b.onclick = () => { S.tab = b.dataset.tab2; S.cur = keep.cur = null; S.chat = null; paint(); }; }); }
  function paintList(quiet) {
    if (!S.st || !q('.i-head')) return paint();
    const h = q('.i-head'), hh = headHtml(); if (h.dataset.sig !== hh) { h.innerHTML = hh; h.dataset.sig = hh; wireTabs(); }
    if (S.tab !== 'talk') return; paintSeg();
    const el = q('.i-l'), html = listHtml(), foc = doc.activeElement && doc.activeElement.classList && doc.activeElement.classList.contains('i-find');
    if (quiet && el.dataset.sig === html) return;
    const top = el.scrollTop; el.innerHTML = html; el.dataset.sig = html; el.scrollTop = top;
    qa('[data-fam]').forEach(b => { b.onclick = () => openFam(rooms()[Number(b.dataset.fam)], keep.part === 'priv'); });
    qa('[data-part]').forEach(b => { b.onclick = () => { keep.part = b.dataset.part; paintList(); }; });
    qa('[data-room]').forEach(b => { b.onclick = async () => { const r = rooms()[Number(b.dataset.room)], k = r.classKey + '\u0001' + r.subject;
      if (S.openRoom === k) { S.openRoom = keep.openRoom = ''; paintList(); return; }
      S.openRoom = keep.openRoom = k; S.find = ''; paintList(); await loadThreads(k); if (alive()) paintList(); }; });
    qa('[data-th]').forEach(b => { b.onclick = () => { const [classKey, subject] = S.openRoom.split('\u0001'), t = b.dataset.th === '' ? null : S.threads[S.openRoom][Number(b.dataset.th)];
      if (!t) return openGen(classKey, subject);
      openChat({ classKey, subject, studentId: t.studentId, title: t.name, sub: `${classLbl(classKey, lang)} · ${subject}` }); }; });
    const fi = q('.i-find'); if (fi) { fi.oninput = () => { S.find = fi.value; paintList(); }; if (foc) { fi.focus(); fi.setSelectionRange(fi.value.length, fi.value.length); } }
  }

  // ---- suhbat ----
  // Kabinet: shu fan bo'yicha maxsus yoki umumiy chat. asId — umumiyda qaysi farzand nomidan yoziladi (hisobda bir necha farzand bo'lishi mumkin).
  function openFam(r, priv) {
    const who = (r.teachers || []).join(', '); keep.part = priv ? 'priv' : 'gen';
    openChat({ classKey: r.classKey, subject: r.subject, studentId: priv ? r.studentId : '', asId: r.studentId, asName: r.studentName || '', title: r.subject, sub: priv ? [who, T.privSub].filter(Boolean).join(' · ') : `${classLbl(r.classKey, lang)} · ${genSub()}` });
  }
  const openGen = (classKey, subject) => openChat({ classKey, subject, studentId: '', title: `${classLbl(classKey, lang)} · ${subject}`, sub: genSub() });
  // Ochiq suhbat tepasidagi «Umumiy chat | Maxsus chat» (o'qilmagan soni bilan). O'qituvchida «Maxsus» — shu sinf o'quvchilari ro'yxati.
  function paintSeg() {
    const el = q('.i-seg'), c = S.cur; if (!el || !c) return;
    const r = rooms().find(x => x.classKey === c.classKey && x.subject === c.subject && (!fam || x.studentId === c.asId)) || {}, gen = !c.studentId;
    const html = [['gen', '👥', T.gen, gen, adm ? 0 : r.unreadClass], ['priv', '👤', T.priv, !gen, adm ? 0 : r.unread]].map(([k, ic, l, on, n]) => `<button type="button" data-seg="${k}" aria-pressed="${on}" class="${on ? 'on' : ''}"><span aria-hidden="true">${ic}</span><span>${esc(l)}</span>${badge(on && !(k === 'priv' && !fam) ? 0 : n)}</button>`).join('');
    if (el.dataset.sig === html) return; el.innerHTML = html; el.dataset.sig = html;
    qa('[data-seg]').forEach(b => { b.onclick = () => { const priv = b.dataset.seg === 'priv';
      if (fam) { if (priv === gen && r.subject) openFam(r, priv); return; }
      if (!priv) { if (!gen) openGen(c.classKey, c.subject); return; }
      goPupils(c.classKey, c.subject); }; });
  }
  async function goPupils(classKey, subject) {
    const k = classKey + '\u0001' + subject; if (S.openRoom !== k) { S.openRoom = keep.openRoom = k; S.find = ''; }
    closeChat(); if (!S.threads[k]) { await loadThreads(k); if (!alive() || S.cur || S.openRoom !== k) return; paintList(); }
    const el = q('[data-priv]'); if (el && el.scrollIntoView) el.scrollIntoView({ block: 'start' });
  }
  function openChat(c) {
    S.cur = keep.cur = c; S.chat = null; S.gen++; S.sig = '';
    const two = q('.i-two'); if (two) two.classList.add('c');
    paintList(); paintChat(); loadChat();
    if (host.getBoundingClientRect && root.scrollIntoView && host.getBoundingClientRect().top < 0) root.scrollIntoView({ block: 'start' });
  }
  function closeChat() { S.cur = keep.cur = null; S.chat = null; S.gen++; const two = q('.i-two'); if (two) two.classList.remove('c'); const r = q('.i-r'); if (r) r.innerHTML = ''; paintList(); loadRooms(true); }
  async function loadChat(quiet) {
    const g = S.gen, c = S.cur; if (!c) return;
    try {
      const r = await ctx.rpc('chat_list', { ...args(c), p_before: null, p_limit: 50 });
      if (g !== S.gen || !alive()) return;
      const old = S.chat && S.chat.items ? S.chat.items.filter(m => r.items.length && m.seq < r.items[0].seq) : [];   // «Oldingi xabarlar» bilan olinganlari qoladi
      const first = !S.chat; S.chat = { ...r, items: old.concat(r.items), more: old.length ? S.chat.more : r.more, err: '' };
      paintMsgs(first ? 'end' : 'keep'); if (first) { paintEditor(); if (!adm) loadRooms(true); }
    } catch (e) { if (g !== S.gen || !alive()) return; if (!S.chat) { S.chat = { items: [], canWrite: false, err: E(e) }; paintMsgs('end'); paintEditor(); S.chat = null; } else if (!quiet) say(E(e), true); }
  }
  function paintChat() {
    const c = S.cur; q('.i-r').innerHTML = `<div class="i-pane i-chat"><div class="i-top"><button type="button" class="i-back">${esc(T.back)}</button><div class="t"><b>${esc(c.title)}</b><span>${esc(c.sub || '')}</span></div></div><div class="i-seg" role="group" aria-label="${esc(T.title)}"></div>
      <div class="i-list" tabindex="0" role="log" aria-live="polite" aria-label="${esc(T.title)}"><div class="i-empty">${esc(T.loading)}</div></div><div class="i-ed" hidden></div></div>`;
    S.sig = ''; q('.i-back').onclick = closeChat; paintSeg();
    if (S.chat) { paintMsgs('end'); paintEditor(); }
  }
  const fileHtml = f => { const k = fileKind(f.mime);
    if (k === 'image') return `<button type="button" class="i-img" data-img="${esc(f.path)}" aria-label="${esc(f.name)}"></button>`;
    return `<button type="button" class="i-file" data-${k === 'video' ? 'vid' : 'pdf'}="${esc(f.path)}"><span aria-hidden="true">${k === 'video' ? '🎬' : '📄'}</span><span class="n">${esc(f.name)}</span><small>${sizeTxt(f.size)} · ${esc(k === 'video' ? T.show : T.open)}</small></button>`; };
  function msgHtml(m) {
    const who = m.mine ? T.me : m.name || '—', tag = m.role === 'teacher' ? T.teacher : m.role === 'parent' ? T.parent : '';
    const gone = m.deleted ? `<div class="x">${esc(m.deletedByRole === 'admin' ? T.deletedAdm : T.deleted)}</div>` : '';
    const acts = m.deleted ? '' : adm ? `<button type="button" data-hide="${esc(m.id)}">${esc(T.hide)}</button>` : m.mine ? `<button type="button" data-hide="${esc(m.id)}">${esc(T.del)}</button>` : m.reported ? `<span>${esc(T.reported)}</span>` : `<button type="button" data-rep="${esc(m.id)}">${esc(T.report)}</button>`;
    return `<div class="i-m${m.mine ? ' me' : ''}${m.kind === 'homework' ? ' hw' : ''}"${m.reported && adm ? ' style="border-color:var(--bad)"' : ''}><div class="w">${esc(who)}${tag && !(m.mine && m.role === 'teacher') ? ` <i>· ${esc(tag)}</i>` : ''}</div>
      ${m.kind === 'homework' && (!m.deleted || adm) ? `<div class="hwl">📚 ${esc(T.hw)}${m.due ? ` · ${esc(T.due)}: ${esc(dmTxt(m.due, lang))}` : ''}</div>` : ''}${gone}${m.body ? `<div class="b">${linkify(m.body)}</div>` : ''}${(m.files || []).map(fileHtml).join('')}<div class="f"><span>${timeTxt(m.at)}</span>${acts}</div></div>`;
  }
  function paintMsgs(pos) {
    const el = q('.i-list'); if (!el || !S.chat) return;
    const c = S.chat; let day = '';
    const html = c.err ? `<div class="i-empty">${esc(c.err)}</div>` : c.items.length ? (c.more ? `<button type="button" class="i-btn" data-older style="align-self:center">${esc(T.older)}</button>` : '')
      + c.items.map(m => { const d = dayTxt(m.at, null, lang), h = d !== day ? `<div class="i-day">${esc(d)}</div>` : ''; day = d; return h + msgHtml(m); }).join('')
      : `<div class="i-empty">${esc(T.empty)}${fam && S.chat.canWrite ? '<br>' + esc(S.cur.studentId ? T.emptyAsk : T.genAsk) : ''}</div>`;
    if (html === S.sig) return;
    const h0 = el.scrollHeight, t0 = el.scrollTop, atEnd = pos === 'end' || h0 - t0 - el.clientHeight < 80;
    // ochiq turgan video va yuklangan rasmlar qayta chizilganda yo'qolmasin
    const keep = new Map(qa('.i-list [data-kept]').map(n => [n.dataset.kept, n]));
    S.sig = html; el.innerHTML = html;
    qa('[data-img],[data-vid]').forEach(b => { const p = b.dataset.img || b.dataset.vid, k = keep.get(p); if (k) b.replaceWith(k); });
    el.scrollTop = pos === 'older' ? el.scrollHeight - h0 + t0 : atEnd ? el.scrollHeight : t0;
    wireMsgs(el);
  }
  async function urlOf(path, fresh) { const x = URLS.get(path); if (!fresh && x && x.till > Date.now()) return x.u; const u = await ctx.url(path); URLS.set(path, { u, till: Date.now() + 240e3 }); return u; }
  // Yangi oyna bosish paytida darhol ochiladi (keyin ochilsa brauzer bloklaydi), manzil havola kelgach qo'yiladi.
  async function openFile(path) { const w = window.open('', '_blank'); if (w) w.opener = null;
    try { const u = await urlOf(path); if (w) w.location.replace(u); else window.location.assign(u); } catch (e) { if (w) w.close(); say(T.fileFail + E(e), true); } }
  function wireMsgs(el) {
    const older = q('[data-older]'); if (older) older.onclick = async () => { older.disabled = true; const g = S.gen;
      try { const r = await ctx.rpc('chat_list', { ...args(S.cur), p_before: S.chat.items[0].seq, p_limit: 50 }); if (g !== S.gen || !alive()) return; S.chat.items = r.items.concat(S.chat.items); S.chat.more = r.more; paintMsgs('older'); }
      catch (e) { older.disabled = false; say(E(e), true); } };
    qa('[data-pdf]').forEach(b => { b.onclick = () => openFile(b.dataset.pdf); });
    qa('[data-vid]').forEach(b => { if (b.dataset.kept) return; b.onclick = async () => { b.disabled = true; const p = b.dataset.vid;
      try { const v = doc.createElement('video'); v.controls = true; v.playsInline = true; v.preload = 'metadata'; v.dataset.kept = p; v.src = await urlOf(p, true); let again = false;
        v.onerror = async () => { if (again) return; again = true; const t = v.currentTime; try { v.src = await urlOf(p, true); v.currentTime = t; } catch (e) { say(T.fileFail + E(e), true); } };   // havola muddati tugagan bo'lsa — yangisi
        b.replaceWith(v); const pl = v.play && v.play(); if (pl && pl.catch) pl.catch(() => {}); }
      catch (e) { b.disabled = false; say(T.fileFail + E(e), true); } }; });
    const load = async b => { if (b.dataset.on) return; b.dataset.on = '1';
      try { const im = doc.createElement('img'); im.alt = b.getAttribute('aria-label') || ''; im.src = await urlOf(b.dataset.img); im.onload = () => { b.dataset.kept = b.dataset.img; const l = q('.i-list'); if (l && l.scrollHeight - l.scrollTop - l.clientHeight < b.offsetHeight + 80) l.scrollTop = l.scrollHeight; }; im.onerror = () => { b.dataset.on = ''; URLS.delete(b.dataset.img); b.textContent = '🖼 ' + T.show; }; b.replaceChildren(im); }
      catch (e) { b.dataset.on = ''; b.textContent = '🖼 ' + T.show; } };
    if (S.io) S.io.disconnect();
    S.io = typeof IntersectionObserver === 'function' ? new IntersectionObserver(es => es.forEach(x => { if (x.isIntersecting) { S.io.unobserve(x.target); load(x.target); } }), { root: el, rootMargin: '200px' }) : null;
    qa('[data-img]').forEach(b => { b.onclick = () => (b.dataset.kept ? openFile(b.dataset.img) : load(b)); if (!b.dataset.kept) { S.io ? S.io.observe(b) : load(b); } });
    qa('[data-hide]').forEach(b => { b.onclick = async () => { if (!confirm(adm ? T.hideQ : T.delQ)) return; b.disabled = true; try { await ctx.rpc('chat_hide', { p_id: b.dataset.hide, ...famP }); await loadChat(); if (adm) loadRooms(true); } catch (e) { b.disabled = false; say(E(e), true); } }; });
    qa('[data-rep]').forEach(b => { b.onclick = async () => { const r = prompt(T.reportQ, ''); if (r === null) return; b.disabled = true; try { await ctx.rpc('chat_report', { p_id: b.dataset.rep, p_reason: r.slice(0, 500), ...famP }); say(T.reported); await loadChat(); } catch (e) { b.disabled = false; say(E(e), true); } }; });
  }

  // ---- yozish maydoni ----
  // Yozib bo'lmaydigan umumiy chat: sabab sozlamadan (maxsus chatga yozish mumkin bo'lsagina o'sha yerga yo'naltiriladi).
  function roText() {
    const c = S.cur, w = S.st && S.st.classWrite, par = S.chat.as === 'parent', r = rooms().find(x => x.classKey === c.classKey && x.subject === c.subject && x.studentId === c.asId);
    if (!fam || c.studentId || !r || !(r.teachers || []).length || (par && S.st.parentMode !== 'write')) return T.readOnly;
    return w === 'teacher' ? T.readOnlyClass : par && w === 'student' ? T.readOnlyPar : T.readOnly;
  }
  function paintEditor() {
    const el = q('.i-ed'); if (!el || !S.chat) return; el.hidden = false;
    if (!S.chat.canWrite) { el.innerHTML = S.chat.err ? '' : `<div class="i-note" style="margin:0">${esc(adm ? T.readAdmin : roText())}</div>`; el.hidden = !!S.chat.err; return; }
    const d = draft(), k = roomKey(S.cur), teach = S.chat.as === 'teacher', cls = teach && !S.cur.studentId, video = teach || (S.st && S.st.limits && S.st.limits.familyVideo);
    const note = !fam ? '' : [S.cur.studentId ? '' : T.genWarn, S.chat.as === 'parent' ? T.parentNote(S.cur.asName) : ''].filter(Boolean).join(' ');
    d.paint = () => { if (alive() && S.cur && S.chat && roomKey(S.cur) === k) paintEditor(); };
    el.innerHTML = `${note ? `<div class="i-note">${esc(note)}</div>` : ''}<div class="i-att">${d.files.map((f, i) => `<span>${esc(f.name)} · ${sizeTxt(f.blob ? f.blob.size : f.size)}<button type="button" data-rm="${i}" aria-label="${esc(T.del)}"${d.busy ? ' disabled' : ''}>×</button></span>`).join('')}</div>
      <textarea rows="2" maxlength="4000" placeholder="${esc(T.ph)}" aria-label="${esc(T.ph)}"${d.busy ? ' disabled' : ''}></textarea>
      <div class="r"><button type="button" class="i-btn" data-att${d.busy ? ' disabled' : ''}>📎 ${esc(T.attach)}</button><input type="file" hidden multiple accept="image/jpeg,image/png,image/webp,application/pdf${video ? ',video/mp4,video/quicktime,video/webm' : ''}">
      ${cls ? `<label><input type="checkbox" data-hw${d.hw ? ' checked' : ''}> ${esc(T.hw)}</label>${d.hw ? `<label>${esc(T.due)} <input type="date" data-due value="${esc(d.due)}"></label>` : ''}` : ''}<span class="sp"></span><button type="button" class="i-btn p" data-send${d.busy ? ' disabled' : ''}>${esc(d.busy || T.send)}</button></div>
      ${cls && d.hw && ctx.addHomework ? `<div class="r" style="margin-top:0"><label><input type="checkbox" data-sec${d.sec ? ' checked' : ''}> ${esc(T.hwSec)}</label></div>` : ''}<div class="i-err" role="alert">${esc(d.err)}</div>`;
    const ta = q('.i-ed textarea'), inp = q('.i-ed input[type=file]'); ta.value = d.text;
    const grow = () => { ta.style.height = 'auto'; ta.style.height = Math.min(160, ta.scrollHeight + 2) + 'px'; }; grow();
    ta.oninput = () => { d.text = ta.value; grow(); };
    ta.onkeydown = e => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); send(); } };
    q('[data-att]').onclick = () => inp.click();
    inp.onchange = () => { addFiles([...inp.files], video); inp.value = ''; };
    qa('[data-rm]').forEach(b => { b.onclick = () => { d.files.splice(Number(b.dataset.rm), 1); paintEditor(); }; });
    const hw = q('[data-hw]'); if (hw) hw.onchange = () => { d.hw = hw.checked; if (d.hw && !d.due) d.due = dayKey(Date.now() + 864e5); paintEditor(); };
    const due = q('[data-due]'); if (due) due.onchange = () => { d.due = due.value; };
    const sec = q('[data-sec]'); if (sec) sec.onchange = () => { d.sec = sec.checked; };
    q('[data-send]').onclick = send;
  }
  function addFiles(list, video) {
    const d = draft(); d.err = '';
    for (const f of list) { if (d.files.length >= 5) { d.err = T.max5; break; } const p = fileProblem(f, S.st && S.st.limits, video, lang); if (p) { d.err = `${f.name || ''}: ${p}`; continue; } d.files.push({ name: f.name || 'fayl', size: f.size, file: f }); }
    paintEditor();
  }
  // Rasm: canvas'da qayta chiziladi (EXIF — joylashuv, qurilma — o'chadi), uzun tomoni 1600 px, JPEG.
  async function shrink(file) {
    const u = URL.createObjectURL(file);
    try { const im = await new Promise((res, rej) => { const x = new Image(); x.onload = () => res(x); x.onerror = () => rej(new Error(T.badImg)); x.src = u; });
      const W = im.naturalWidth || 1, H = im.naturalHeight || 1, k = Math.min(1, 1600 / Math.max(W, H)), c = doc.createElement('canvas'); c.width = Math.max(1, Math.round(W * k)); c.height = Math.max(1, Math.round(H * k));
      const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(im, 0, 0, c.width, c.height);
      const b = await new Promise(r => c.toBlob(r, 'image/jpeg', 0.8)); if (!b) throw new Error(T.badImg); return b;
    } finally { URL.revokeObjectURL(u); }
  }
  async function send() {
    const d = draft(), c = S.cur; if (d.busy) return;
    if (!d.text.trim() && !d.files.length) { const ta = q('.i-ed textarea'); if (ta) ta.focus(); return; }
    const mine = () => alive() && S.cur && roomKey(S.cur) === roomKey(c);
    const show = b => { d.busy = b; if (d.paint) d.paint(); };   // sahifa qayta chizilgan bo'lsa — yangi oynadagi maydon
    d.err = ''; show(d.files.length ? T.prep : T.sending);
    try {
      for (const f of d.files) { if (f.id) continue;                              // qayta yuborishda yuklangani qayta yuklanmaydi
        const mime = fileMime(f.file);
        if (!f.blob) { f.blob = fileKind(mime) === 'image' ? await (ctx.shrink || shrink)(f.file) : f.file; f.type = fileKind(mime) === 'image' ? 'image/jpeg' : mime; }
        if (!f.t) f.t = await ctx.rpc('chat_upload', { ...args(c), p_name: f.name, p_mime: f.type, p_size: f.blob.size });   // uzilgan bo'lsa — o'sha joyga qayta
        try { await ctx.put(f.t.path, f.blob, f.type); } catch (e) { if (!/already exists|duplicate/i.test(String(e && e.message))) throw e; }
        f.id = f.t.id; }
      if (d.files.length) show(T.sending);
      const isHw = d.hw && !c.studentId, text = d.text.trim();
      const r = await ctx.rpc('chat_send', { p_id: d.id, ...args(c), p_body: text, p_kind: isHw ? 'homework' : 'msg', p_due: isHw ? d.due || null : null, p_files: d.files.map(f => f.id), ...(fam && !c.studentId ? { p_as: c.asId || null } : {}) });
      delete S.drafts[roomKey(c)];
      if (isHw && d.sec && ctx.addHomework && !(r && r.dup)) { try { await ctx.addHomework({ classKey: c.classKey, subject: c.subject, text: text || `${T.hwFile}: ${d.files.map(f => f.name).join(', ')}`, dueDate: d.due || dayKey(Date.now() + 864e5) }); } catch (e) { say(T.hwSecFail, true); } }
      if (d.paint) d.paint(); if (mine()) { await loadChat(); const l = q('.i-list'); if (l) l.scrollTop = l.scrollHeight; }
    } catch (e) {
      d.busy = ''; d.err = E(e);
      if (/fayl yuklanmagan|tegishli emas|row-level security/i.test(String(e && e.message))) d.files.forEach(f => { f.id = ''; f.t = null; });   // eskirgan joy — keyingi urinishda yangisi olinadi
      if (d.paint) d.paint(); if (!mine()) say(d.err, true);
    }
  }

  // ---- Direktor: shikoyatlar va sozlamalar ----
  async function paintReports() {
    const el = q('.i-l'); el.innerHTML = `<div class="i-empty">${esc(T.loading)}</div>`;
    let rs; try { rs = await ctx.rpc('chat_reports_list', {}) || []; } catch (e) { if (S.tab === 'rep' && alive()) el.innerHTML = `<div class="i-empty">${esc(E(e))}</div>`; return; }
    if (S.tab !== 'rep' || !alive() || !el.isConnected) return;
    el.innerHTML = rs.length ? rs.map((r, i) => `<div class="i-rep"><b>${esc(classLbl(r.classKey, lang))} · ${esc(r.subject)}</b> <span class="i-note">${esc(dayTxt(r.at, null, lang))} ${timeTxt(r.at)} · ${esc(r.by)}</span>${r.reason ? `<div>${esc(r.reason)}</div>` : ''}<q>${esc(r.author)}${r.role === 'parent' ? ` (${esc(T.parent)})` : ''}: ${esc(r.body || '')}${r.files ? ` [${r.files} fayl]` : ''}</q>
      <div class="r"><button type="button" class="i-btn" data-go="${i}">${esc(T.toTalk)}</button>${r.deleted ? `<span class="i-note">${esc(T.deletedAdm)}</span>` : `<button type="button" class="i-btn" data-rh="${i}">${esc(T.hide)}</button>`}<button type="button" class="i-btn p" data-ok="${i}">${esc(T.done)}</button></div></div>`).join('') : `<div class="i-empty">${esc(T.noRep)}</div>`;
    const act = (sel, fn) => qa(sel).forEach(b => { b.onclick = async () => { b.disabled = true; try { await fn(rs[Number(Object.values(b.dataset)[0])]); await loadRooms(true); if (S.tab === 'rep') paintReports(); } catch (e) { b.disabled = false; say(E(e), true); } }; });
    qa('[data-go]').forEach(b => { b.onclick = () => { const r = rs[Number(b.dataset.go)]; S.tab = 'talk'; S.cur = keep.cur = { classKey: r.classKey, subject: r.subject, studentId: r.studentId || '', title: `${classLbl(r.classKey, lang)} · ${r.subject}`, sub: r.studentId ? r.studentId : T.gen }; S.chat = null; S.gen++; paint(); loadChat(); }; });
    act('[data-rh]', async r => { if (confirm(T.hideQ)) await ctx.rpc('chat_hide', { p_id: r.messageId }); });
    act('[data-ok]', r => ctx.rpc('chat_report_done', { p_id: r.id }));
  }
  async function paintSettings() {
    const el = q('.i-l'); el.innerHTML = `<div class="i-empty">${esc(T.loading)}</div>`;
    let a; try { a = await ctx.rpc('chat_admin', {}); } catch (e) { if (S.tab === 'set' && alive()) el.innerHTML = `<div class="i-empty">${esc(E(e))}</div>`; return; }
    if (S.tab !== 'set' || !alive() || !el.isConnected) return;
    const s = a.settings, num = (k, l, u) => `<label><span>${esc(l)}</span><span><input type="number" min="1" data-n="${k}" value="${Number(s[k])}"> ${esc(u)}</span></label>`;
    // Bir necha sinf VA bir necha fan biriktirilgan o'qituvchida ortiqcha juftlik chiqishi mumkin (masalan 5-B rus tili va 6-A adabiyot -> 5-B adabiyot ham).
    const by = {}; (a.staff || []).forEach(x => { (by[x.uid] = by[x.uid] || { name: x.name, rows: [] }).rows.push(x); });
    const multi = Object.values(by).filter(t => new Set(t.rows.map(r => r.classKey)).size > 1 && new Set(t.rows.map(r => r.subject)).size > 1).sort((x, y) => x.name.localeCompare(y.name));
    el.innerHTML = `<div class="i-set"><div>Band joy: <b>${sizeTxt(a.usedBytes)}</b> / ${Number(s.totalGb)} GB · ${Number(a.files)} fayl · ${Number(a.messages)} xabar${a.lastPurge ? `<br><span class="i-note">Oxirgi tozalash: ${esc(dayTxt(a.lastPurge.at, null, lang))}, ${Number(a.lastPurge.messages)} xabar, ${Number(a.lastPurge.files)} fayl</span>` : ''}</div>
      <label><span>Chat yoqilgan</span><input type="checkbox" data-c="enabled"${s.enabled ? ' checked' : ''}></label>
      <label><span>Ota-ona hisobi</span><select data-s="parentMode">${[['write', 'O‘qiydi va yozadi'], ['read', 'Faqat o‘qiydi'], ['off', 'Ko‘rmaydi']].map(([v, l]) => `<option value="${v}"${s.parentMode === v ? ' selected' : ''}>${l}</option>`).join('')}</select></label>
      <label><span>«Umumiy chat»ga kim yozadi</span><select data-s="classWrite">${[['family', 'O‘qituvchi, o‘quvchi va ota-ona hisobi'], ['student', 'O‘qituvchi va o‘quvchi hisobi'], ['teacher', 'Faqat o‘qituvchi']].map(([v, l]) => `<option value="${v}"${s.classWrite === v ? ' selected' : ''}>${l}</option>`).join('')}</select></label>
      <p class="i-note" style="margin:0">O‘quvchilarning ko‘pi ota-ona telefonidan kiradi: ular ham yozishi uchun birinchi band tanlangan bo‘lsin.</p>
      ${num('imageMb', 'Bitta rasm', 'MB')}${num('pdfMb', 'Bitta PDF', 'MB')}${num('videoMb', 'Bitta video (20 dan oshmaydi)', 'MB')}<label><span>O‘quvchi ham video yubora olsin</span><input type="checkbox" data-c="familyVideo"${s.familyVideo ? ' checked' : ''}></label>
      ${num('staffDayMb', 'O‘qituvchi bir kunda', 'MB')}${num('familyDayMb', 'O‘quvchi bir kunda', 'MB')}${num('totalGb', 'Chat uchun jami joy', 'GB')}${num('warnDays', 'Tozalashdan necha kun oldin eslatilsin', 'kun')}
      <div><button type="button" class="i-btn p" data-save>Saqlash</button></div></div>
      <div class="i-h">Kim qaysi sinfda qaysi fanni o‘tadi</div><p class="i-note" style="margin:0 16px 12px">Bir necha sinf va bir necha fani bor o‘qituvchilar. O‘qituvchi shu sinfda shu fanni o‘tmasa, belgini olib tashlang: o‘sha chat unga yopiladi.</p>
      <div class="i-set" style="padding-top:0">${multi.length ? multi.map(t => `<div><b>${esc(t.name)}</b>${t.rows.map(r => `<label style="padding:6px 0"><span>${esc(classLbl(r.classKey, lang))} · ${esc(r.subject)}${Number(r.others) ? ` <span class="i-note">boshqa o‘qituvchi ham bor</span>` : ''}</span><input type="checkbox" data-off="${a.staff.indexOf(r)}"${r.off ? '' : ' checked'}></label>`).join('')}</div>`).join('') : '<div class="i-note">Bunday o‘qituvchi yo‘q.</div>'}</div>`;
    q('[data-save]').onclick = async e => { const p = {}, b = e.currentTarget; qa('[data-n]').forEach(i => { p[i.dataset.n] = Number(i.value); }); qa('[data-c]').forEach(i => { p[i.dataset.c] = i.checked; }); qa('[data-s]').forEach(i => { p[i.dataset.s] = i.value; });
      if (Object.values(p).some(v => typeof v === 'number' && !(Number.isInteger(v) && v > 0))) { say('Raqamlarni to‘g‘ri kiriting', true); return; }
      b.disabled = true; try { await ctx.rpc('chat_settings_set', { p }); say('Saqlandi ✓'); await loadRooms(true); if (S.tab === 'set') paintSettings(); } catch (x) { b.disabled = false; say(E(x), true); } };
    qa('[data-off]').forEach(i => { i.onchange = async () => { const r = a.staff[Number(i.dataset.off)]; i.disabled = true; try { await ctx.rpc('chat_off_set', { p_uid: r.uid, p_class: r.classKey, p_subject: r.subject, p_off: !i.checked }); r.off = !i.checked; say('Saqlandi ✓'); } catch (x) { i.checked = !i.checked; say(E(x), true); } i.disabled = false; }; });
  }

  // ---- yangilanib turish: faqat sahifa ko'rinib turganda ----
  let n = 0;
  const tick = setInterval(() => { if (!alive()) return stop(); if (doc.hidden || S.tab !== 'talk') return; n++; if (S.cur && S.chat && shown()) loadChat(true); if (n % 5 === 0) loadRooms(true); }, ctx.pollMs || 12000);
  if (tick.unref) tick.unref();
  function stop() { S.dead = true; clearInterval(tick); if (S.io) S.io.disconnect(); }
  loadRooms();
  // Yig'ilgan bo'lim qayta ochilganda chaqiriladi: ro'yxat va ochiq suhbat yangilanadi, suhbat oxirgi xabarda turadi.
  function refresh() { loadRooms(true); if (!S.st || !S.cur || !shown() || !q('.i-list')) return; const l = q('.i-list'); l.scrollTop = l.scrollHeight; loadChat(!!S.chat); }
  return { stop, refresh };
}
