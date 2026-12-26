// =====================================================================
// fin-print.js — kassa hujjatlarining chop etish shakllari (moliya ish rejasi §4.15, F1.14).
//   docHtml(doc, ctx, W)            — KO-1 kirim orderi + «PATTA» yoki KO-2 chiqim orderi (ACT — qisqa dalolatnoma);
//   bookHtml(book, ctx, W)          — KO-4: kassa kitobi varag'i va «Kassir hisoboti» (2 nusxa; varaqda qatorlar soni qat'iy);
//   countHtml(count, book, ctx, W)  — kassadagi naqd pulni sanash / smena topshirish-qabul dalolatnomasi;
//   fixActHtml(fix, ctx, W)         — qayta tasnif dalolatnomasi («QT-», F2.13): kassa hujjati o'zgarmaydi, hisobdagi tasnif tuzatiladi;
//   reportHtml(book, ctx, W)        — kassirning kunlik hisoboti (RP-02, «kimdan / kimga qancha»): kun yakuni, kirim va chiqim
//                                     orderlari, tomon va statiya bo'yicha jamlar, ichki o'tkazmalar, kanallar, kutilayotganlar, limit.
//                                     Ichki hisobot: ilova tilida (o'zbek lotin); chop etish tili rus bo'lsa — ruscha.
//   monthReportHtml(rep, ctx, W)    — kassirning oylik hisoboti (RP-23, reliz 61; kassa_month_report): oy yakuni, kunlar, statiya va
//                                     operatsiya bo'yicha, ogohlantirishlar — faqat o'zbek lotin (XLSX: monthReportSheets, kun — daySheets).
//   payrollHtml(run, lines, ctx, W) — oylik maosh vedomosti (imzo uchun, A4 yotiq; egasi, 2026-12-24): qatorlar, jami, HR / kassir / bosh
//                                     buxgalter / Moliya menejeri / Direktor imzo qatorlari va tizimdagi tasdiqlar; ctx.steps — payroll_flow.
//                                     Karta qismi bor oyda (cardDue; egasi, 2026-12-26) — «Kartaga» va «Naqd» ustunlari va jami.
//   ctx: { org, signatories, names, isTest, lang?, mark?: { mode: 'original' | 'copy' | 'reissue', replaced, draft },
//          printedBy, printedAt }
//   W — fin-words.js moduli (sumWords, countWords, fmtMoney, fmtDateLong).
//   Sof funksiyalar: to'liq HTML hujjat (o'z @page va uslublari bilan) qaytaradi — admin.html uni printHTML() ga beradi;
//   Node'da ham sinaladi (fin-print.test.mjs). Til: org.printLang — doim 'uz-latn' (egasi, 2026-12-18: «barchasi lotin harflarida chop
//   etilishi kerak»; server shuni saqlaydi, til ko'rsatilmasa yoki noma'lum bo'lsa ham — 'uz-latn'). 'uz-cyrl' va 'ru' yo'llari saqlangan
//   (sinovlar, eski nusxalar); 'uz-latn' shakllarida kirill harfi yo'q (print-latin.test.mjs), xodim kirillda yozgan ma'lumotni esa
//   admin.html printHTML() chop etishdan oldin lotinga o'giradi (latinPrint).
//   Foydalanuvchi kiritgan matnlar (tomon, asos, ilova) o'z holicha chiqadi; tizim tuzgan matnlar (o'quv to'lovi asosi,
//   sanash farqi) chop etish tilida qayta tuziladi. Pul: «1 234 567=89», nol «–», tegishli emas «X».
// =====================================================================

// Ruscha son bilan kelishish (1 лист, 2 листа, 5 листов)
const ruPl = (n, one, few, many) => { const a = Math.abs(n) % 100, b = a % 10; return a > 10 && a < 20 ? many : b === 1 ? one : b >= 2 && b <= 4 ? few : many; };
const T = {
  'uz-cyrl': {
    html: 'uz', stir: 'СТИР', no: '№',
    ko1: 'КИРИМ КАССА ОРДЕРИ', ko2: 'ЧИҚИМ КАССА ОРДЕРИ', patta: 'ПАТТА', pattaSub: 'кирим касса ордерига',
    qrHint: 'Тўловни текшириш: QR кодни телефонда сканерланг',
    cv: { title: 'КАССА КИТОБИ', sub: 'КО-4 шаклидаги варақлар (1-нусха)', year: y => `${y} йил`, desk: 'Касса', from: 'Бошланди', to: 'Тугади',
      sheets: 'Варақлар', range: (a, b, n) => `№ ${a} — № ${b} (${n} та)`, ko1: 'Кирим касса ордерлари', ko2: 'Чиқим касса ордерлари', none: 'йўқ',
      cert: 'ГУВОҲНОМА', certText: (n, w) => `Ушбу касса китобида ${n} (${w}) варақ рақамланган, ип ўтказилган ва муҳр билан маҳкамланган.`,
      warn: 'КИТОБ ТЎЛИҚ ЭМАС', notEnded: 'йил ҳали тугамаган', open: d => `ёпилмаган кунлар: ${d}`, gaps: d => `варақ рақамлари узлуксиз эмас: ${d}`,
      noDays: 'бу йилда ёпилган касса куни йўқ' },
    debit: 'Дебет', credit: 'Кредит', corr: 'корреспонденцияловчи ҳисобварақ, субсчёт', an: 'аналитик ҳисоб коди',
    sum: 'Сумма, сўм', target: 'Мақсадли йўналиш белгиси',
    from: 'Олинди', to: 'Берилсин', basis: 'Асоси', attach: 'Иловаси', amount: 'Сумма', words: 'сўз билан',
    fiscal: 'Фискал чек №', fiscalExempt: 'фискал чексиз — Директор рухсати билан', notFiscal: 'Фискал чек эмас',
    chief: 'Бош бухгалтер', cashier: 'Кассир', payer: 'Тўловчи', head: 'Раҳбар', accountant: 'Бухгалтер',
    accepted: 'Қабул қилди: кассир', gave: 'Берди: кассир', got: 'Олдим', gotHint: 'сумма сўз билан',
    date: 'Сана', sign: 'имзо', idDoc: 'Шахсни тасдиқловчи ҳужжат', idHint: 'номи, серияси ва рақами, ким томонидан ва қачон берилган',
    seal: 'М.Ў.', mVoid: 'БЕКОР ҚИЛИНГАН', mCopy: 'НУСХА', mRepl: 'АЛМАШТИРИЛДИ', mTest: 'СИНОВ', mDraft: 'ҚОРАЛАМА',
    voided: 'Бекор қилинди', reason: 'сабаб', noBasis: 'асос ҳужжатисиз нақд харид', late: 'Пул қабул қилинган сана',
    student: 'ўқувчи', tuition: 'Ўқув тўлови', advance: 'аванс', surplus: 'Касса ортиқчаси', shortage: 'Касса камомади',
    salary: 'Иш ҳақи', refund: 'Қайтариш', application: 'ариза', writtenApp: 'Ёзма ариза', monthOf: 'аванс / иш ҳақи ойи', refundCredit: 'ўқувчи аванси',
    countBasis: 'Кассани санаш далолатномаси', nonCash: 'Маълумот учун, нақд пулсиз ёзув', docId: 'Ҳужжат', printed: 'чоп этилди',
    creditApplied: 'Маълумот учун — ўқувчининг аввалги аванси фактурага қўлланди (далолатнома суммасига кирмайди)',
    act: 'ДАЛОЛАТНОМА', actOps: { nc_opening: 'Кассанинг бошланғич қолдиғи', nc_offset: 'Ўзаро ҳисоб', nc_shortage_dec: 'Камомад бўйича қарор', nc_adv_report: 'Аванс ҳисоботи' },
    actTitle: { nc_offset: 'ЎЗАРО ҲИСОБ ДАЛОЛАТНОМАСИ', nc_adv_report: 'АВАНС ҲИСОБОТИ' },
    kassaFor: d => `КАССА ${d} учун`, sheet: 'Варақ', copy1: 'КАССА ДАФТАРИ ВАРАҒИ', copy2: 'КАССИР ҲИСОБОТИ',
    cols: ['Ҳужжат рақами', 'Кимдан олинди ёки кимга берилди', 'Корреспонденцияловчи ҳисобварақ, субсчёт рақами', 'Кирим', 'Чиқим'],
    openBal: 'Кун бошига қолдиқ', carried: 'Олдинги варақдан кўчирилди', dayTotal: 'Кун бўйича жами', closeBal: 'Кун охирига қолдиқ',
    incl: 'шу жумладан иш ҳақи, ижтимоий тусдаги тўловлар ва стипендиялар учун',
    counted: 'Санаб чиқилган нақд пул', diff: 'Фарқ', diffNone: 'йўқ', pending: 'Ҳали ўтказилмаган ёзувлар', pcs: 'та',
    verify: (a, aw, b, bw) => `Касса дафтаридаги ёзувларни текширдим ҳамда ${a} (${aw}) та кирим ва ${b} (${bw}) та чиқим ҳужжатини олдим.`,
    pre: { KO1: 'К', KO2: 'Ч', ACT: 'Д', OFS: 'ЎҲ', ADV: 'А' },
    cntTitle: 'КАССАДАГИ НАҚД ПУЛНИ САНАШ ДАЛОЛАТНОМАСИ',
    inv: { title: 'НАҚД ПУЛ МАБЛАҒЛАРИНИ ИНВЕНТАРИЗАЦИЯ ҚИЛИШ ДАЛОЛАТНОМАСИ', form: 'ИНВ-16',
      why: { monthly: 'ойлик инвентаризация (ойнинг охирги иш куни)', yearly: 'йиллик инвентаризация', mol: 'моддий жавобгар шахс алмашганда' },
      receipt: 'ТИЛХАТ. Инвентаризация бошлангунига қадар барча кирим ва чиқим ҳужжатлари касса китобига киритилган, жавобгарлигимдаги барча пул маблағлари кирим қилинган, чиқимлари ҳисобдан чиқарилган.',
      mol: 'Моддий жавобгар шахс (кассир)', blanks: 'Қатъий ҳисобдаги бланкалар («Q» квитанциялари), фойдаланилмаган', pcs: 'та',
      chair: 'Комиссия раиси', member: 'Комиссия аъзоси', decision: 'Инвентаризация натижалари бўйича раҳбар қарори' },
    cntKind: { close: 'кунни ёпишда', handover: 'сменани топшириш-қабул қилишда', opening: 'бошланғич қолдиқни аниқлашда', monthly: 'ойлик санаш', yearly: 'йиллик санаш', surprise: 'тўсатдан санаш' },
    commission: 'Комиссия', lastNos: 'Санаш пайтидаги охирги ҳужжат рақамлари', lastIn: 'кирим ордери', lastOut: 'чиқим ордери', none: 'йўқ',
    expected: 'Ҳисобдаги қолдиқ', pendingSum: 'Ҳали ўтказилмаган ёзувлар суммаси', diffFull: 'Фарқ (санаб чиқилган − ҳисобдаги − ўтказилмаган)',
    nominal: 'Номинал', qty: 'Сони', total: 'Жами', resNone: 'Фарқ аниқланмади.',
    resShort: (a, no) => `Камомад — ${a}. Шу кун санаси билан чиқим касса ордери ${no} расмийлаштирилди.`,
    resOver: (a, no) => `Ортиқча — ${a}. Шу кун санаси билан кирим касса ордери ${no} расмийлаштирилди.`,
    decision: 'Раҳбар қарори', explain: 'Кассирнинг тушунтириши', handFrom: 'Топширди', handTo: 'Қабул қилди', countedBy: 'Санади', note: 'Изоҳ', member: 'Комиссия аъзоси',
    employee: 'Ходим', pupil: 'Ўқувчи', liable: 'Жавобгар шахс', acquainted: 'Танишдим, розиман: ходим',
    decEmp: 'Ходим зиммасига', decOff: 'Зарарга (ҳисобдан чиқарилди)', acqLiable: 'Танишдим, розиман: жавобгар шахс',
    actRestart: 'Қайта ишга тушириш: санаш далолатномаси', dayFor: d => `${d} кун учун`, cntAt: 'Санаш вақти', hoCounted: 'Саналди', hoAccepted: 'Қабул қилинди',
    pendIncl: 'шу жумладан', pendQueue: n => `қурилма навбатидаги ёзувлар — ${n} та`, pendPaper: (n, nos) => `«Q» бланкалари — ${n} та${nos ? ` (№ ${nos})` : ''}`,
    ko3: 'КИРИМ ВА ЧИҚИМ КАССА ҲУЖЖАТЛАРИНИ РЎЙХАТГА ОЛИШ ЖУРНАЛИ', ko3Form: 'КО-3 шакли', ko3In: 'Кирим касса ҳужжатлари', ko3Out: 'Чиқим касса ҳужжатлари',
    ko3Cols: ['Сана', 'Рақами', 'Сумма', 'Изоҳ'], ko3Per: (a, b) => `${a} – ${b}`, ko3Tot: 'Жами (бекор қилинганларсиз)', ko3Open: 'Давр бошига қолдиқ', ko3Close: 'Давр охирига қолдиқ', ko3Adj: 'Қайта ишга тушириш фарқи (техник далолатнома «Д-»)',
    ko3Nos: (f1, l1, f2, l2) => `Рақамлар: кирим ${f1 ? f1 + '–' + l1 : 'йўқ'}, чиқим ${f2 ? f2 + '–' + l2 : 'йўқ'}`, ko3Bad: 'ДИҚҚАТ: давр боши + кирим − чиқим давр охирига тенг эмас', ko3Docs: (a, b, v) => `Кирим: ${a} та, чиқим: ${b} та, бекор қилинган: ${v} та`,
    mx: 'КАССА БЎЙИЧА ОЙЛИК СТАТИЯЛАР МАТРИЦАСИ', mxPer: (y, mi) => `${y} йил ${['январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'][mi]}`,
    mxCode: 'Код', mxArt: 'Статья', mxDays: 'Ой кунлари', mxIn: 'КИРИМ', mxOut: 'ЧИҚИМ', mxInTot: 'Жами кирим', mxOutTot: 'Жами чиқим', mxTr: 'ички ўтказма',
    mxNoArt: '(статьясиз)', mxBalEnd: 'Давр охирига қолдиқ', mxOpen: 'Ой бошига қолдиқ', mxClose: 'Ой охирига қолдиқ',
    mxExTr: (a, b) => `Ички ўтказмаларсиз (банк): кирим ${a}, чиқим ${b}`, mxEmpty: 'Бу ойда ўтказилган ордер йўқ.',
    mxSrc: 'Манба — ўтказилган кирим ва чиқим ордерларининг нақд қаторлари (KO-4 билан бир манба). Ички ўтказма (банк) даромад ҳам, харажат ҳам эмас.',
    mxMade: 'Тузди', accPerson: 'Ҳисобдор шахс', advDoc: 'Чек, ҳужжат', advAttach: n => `Чеклар ва ҳужжатлар: ${n} та`, advBal: (b, a) => `Ҳисобдордаги аванс қолдиғи: ҳисоботдан олдин ${b} сўм, кейин ${a} сўм.`, advOver: v => `Ортиқча сарф (ҳисобдорга қарзимиз, 6970): ${v} сўм — кассадан «Ортиқча сарфни қоплаш» чиқим ордери билан берилади.`, advWho: (a, b) => `Киритди: ${a}; тасдиқлади: ${b}.`,
    offsetBasis: (m, st, req) => `Ўзаро ҳисоб: ${m} ойи иш ҳақи ҳисобидан ўқув тўлови — ${st}${req ? '; ариза ' + req : ''}`,
    offsetText: (a, m) => `Ходимнинг ёзма аризасига асосан унинг ${m} ойи учун иш ҳақидан ${a} сўм фарзандининг ўқув тўлови ҳисобига ўтказилди. Нақд пул берилмади ва қабул қилинмади.`,
  },
  'uz-latn': {
    html: 'uz', stir: 'STIR', no: '№',
    ko1: 'KIRIM KASSA ORDERI', ko2: 'CHIQIM KASSA ORDERI', patta: 'PATTA', pattaSub: 'kirim kassa orderiga',
    qrHint: 'To‘lovni tekshirish: QR kodni telefonda skanerlang',
    cv: { title: 'KASSA KITOBI', sub: 'KO-4 shaklidagi varaqlar (1-nusxa)', year: y => `${y} yil`, desk: 'Kassa', from: 'Boshlandi', to: 'Tugadi',
      sheets: 'Varaqlar', range: (a, b, n) => `№ ${a} — № ${b} (${n} ta)`, ko1: 'Kirim kassa orderlari', ko2: 'Chiqim kassa orderlari', none: 'yo‘q',
      cert: 'GUVOHNOMA', certText: (n, w) => `Ushbu kassa kitobida ${n} (${w}) varaq raqamlangan, ip o‘tkazilgan va muhr bilan mahkamlangan.`,
      warn: 'KITOB TO‘LIQ EMAS', notEnded: 'yil hali tugamagan', open: d => `yopilmagan kunlar: ${d}`, gaps: d => `varaq raqamlari uzluksiz emas: ${d}`,
      noDays: 'bu yilda yopilgan kassa kuni yo‘q' },
    debit: 'Debet', credit: 'Kredit', corr: 'korrespondensiyalovchi hisobvaraq, subschyot', an: 'analitik hisob kodi',
    sum: 'Summa, so‘m', target: 'Maqsadli yo‘nalish belgisi',
    from: 'Olindi', to: 'Berilsin', basis: 'Asosi', attach: 'Ilovasi', amount: 'Summa', words: 'so‘z bilan',
    fiscal: 'Fiskal chek №', fiscalExempt: 'fiskal cheksiz — Direktor ruxsati bilan', notFiscal: 'Fiskal chek emas',
    chief: 'Bosh buxgalter', cashier: 'Kassir', payer: 'To‘lovchi', head: 'Rahbar', accountant: 'Buxgalter',
    accepted: 'Qabul qildi: kassir', gave: 'Berdi: kassir', got: 'Oldim', gotHint: 'summa so‘z bilan',
    date: 'Sana', sign: 'imzo', idDoc: 'Shaxsni tasdiqlovchi hujjat', idHint: 'nomi, seriyasi va raqami, kim tomonidan va qachon berilgan',
    seal: 'M.O‘.', mVoid: 'BEKOR QILINGAN', mCopy: 'NUSXA', mRepl: 'ALMASHTIRILDI', mTest: 'SINOV', mDraft: 'QORALAMA',
    voided: 'Bekor qilindi', reason: 'sabab', noBasis: 'asos hujjatisiz naqd xarid', late: 'Pul qabul qilingan sana',
    student: 'o‘quvchi', tuition: 'O‘quv to‘lovi', advance: 'avans', surplus: 'Kassa ortiqchasi', shortage: 'Kassa kamomadi',
    salary: 'Ish haqi', refund: 'Qaytarish', application: 'ariza', writtenApp: 'Yozma ariza', monthOf: 'avans / ish haqi oyi', refundCredit: 'o‘quvchi avansi',
    countBasis: 'Kassani sanash dalolatnomasi', nonCash: 'Ma’lumot uchun, naqd pulsiz yozuv', docId: 'Hujjat', printed: 'chop etildi',
    creditApplied: 'Ma’lumot uchun — o‘quvchining avvalgi avansi fakturaga qo‘llandi (dalolatnoma summasiga kirmaydi)',
    act: 'DALOLATNOMA', actOps: { nc_opening: 'Kassaning boshlang‘ich qoldig‘i', nc_offset: 'O‘zaro hisob', nc_shortage_dec: 'Kamomad bo‘yicha qaror', nc_adv_report: 'Avans hisoboti' },
    actTitle: { nc_offset: 'O‘ZARO HISOB DALOLATNOMASI', nc_adv_report: 'AVANS HISOBOTI' },
    kassaFor: d => `KASSA ${d} uchun`, sheet: 'Varaq', copy1: 'KASSA DAFTARI VARAG‘I', copy2: 'KASSIR HISOBOTI',
    cols: ['Hujjat raqami', 'Kimdan olindi yoki kimga berildi', 'Korrespondensiyalovchi hisobvaraq, subschyot raqami', 'Kirim', 'Chiqim'],
    openBal: 'Kun boshiga qoldiq', carried: 'Oldingi varaqdan ko‘chirildi', dayTotal: 'Kun bo‘yicha jami', closeBal: 'Kun oxiriga qoldiq',
    incl: 'shu jumladan ish haqi, ijtimoiy tusdagi to‘lovlar va stipendiyalar uchun',
    counted: 'Sanab chiqilgan naqd pul', diff: 'Farq', diffNone: 'yo‘q', pending: 'Hali o‘tkazilmagan yozuvlar', pcs: 'ta',
    verify: (a, aw, b, bw) => `Kassa daftaridagi yozuvlarni tekshirdim hamda ${a} (${aw}) ta kirim va ${b} (${bw}) ta chiqim hujjatini oldim.`,
    pre: { KO1: 'K', KO2: 'Ch', ACT: 'D', OFS: 'O‘H', ADV: 'A' },
    cntTitle: 'KASSADAGI NAQD PULNI SANASH DALOLATNOMASI',
    inv: { title: 'NAQD PUL MABLAG‘LARINI INVENTARIZATSIYA QILISH DALOLATNOMASI', form: 'INV-16',
      why: { monthly: 'oylik inventarizatsiya (oyning oxirgi ish kuni)', yearly: 'yillik inventarizatsiya', mol: 'moddiy javobgar shaxs almashganda' },
      receipt: 'TILXAT. Inventarizatsiya boshlanguniga qadar barcha kirim va chiqim hujjatlari kassa kitobiga kiritilgan, javobgarligimdagi barcha pul mablag‘lari kirim qilingan, chiqimlari hisobdan chiqarilgan.',
      mol: 'Moddiy javobgar shaxs (kassir)', blanks: 'Qat’iy hisobdagi blankalar («Q» kvitansiyalari), foydalanilmagan', pcs: 'ta',
      chair: 'Komissiya raisi', member: 'Komissiya a’zosi', decision: 'Inventarizatsiya natijalari bo‘yicha rahbar qarori' },
    cntKind: { close: 'kunni yopishda', handover: 'smenani topshirish-qabul qilishda', opening: 'boshlang‘ich qoldiqni aniqlashda', monthly: 'oylik sanash', yearly: 'yillik sanash', surprise: 'to‘satdan sanash' },
    commission: 'Komissiya', lastNos: 'Sanash paytidagi oxirgi hujjat raqamlari', lastIn: 'kirim orderi', lastOut: 'chiqim orderi', none: 'yo‘q',
    expected: 'Hisobdagi qoldiq', pendingSum: 'Hali o‘tkazilmagan yozuvlar summasi', diffFull: 'Farq (sanab chiqilgan − hisobdagi − o‘tkazilmagan)',
    nominal: 'Nominal', qty: 'Soni', total: 'Jami', resNone: 'Farq aniqlanmadi.',
    resShort: (a, no) => `Kamomad — ${a}. Shu kun sanasi bilan chiqim kassa orderi ${no} rasmiylashtirildi.`,
    resOver: (a, no) => `Ortiqcha — ${a}. Shu kun sanasi bilan kirim kassa orderi ${no} rasmiylashtirildi.`,
    decision: 'Rahbar qarori', explain: 'Kassirning tushuntirishi', handFrom: 'Topshirdi', handTo: 'Qabul qildi', countedBy: 'Sanadi', note: 'Izoh', member: 'Komissiya a’zosi',
    employee: 'Xodim', pupil: 'O‘quvchi', liable: 'Javobgar shaxs', acquainted: 'Tanishdim, roziman: xodim',
    decEmp: 'Xodim zimmasiga', decOff: 'Zararga (hisobdan chiqarildi)', acqLiable: 'Tanishdim, roziman: javobgar shaxs',
    actRestart: 'Qayta ishga tushirish: sanash dalolatnomasi', dayFor: d => `${d} kun uchun`, cntAt: 'Sanash vaqti', hoCounted: 'Sanaldi', hoAccepted: 'Qabul qilindi',
    pendIncl: 'shu jumladan', pendQueue: n => `qurilma navbatidagi yozuvlar — ${n} ta`, pendPaper: (n, nos) => `«Q» blankalari — ${n} ta${nos ? ` (№ ${nos})` : ''}`,
    ko3: 'KIRIM VA CHIQIM KASSA HUJJATLARINI RO‘YXATGA OLISH JURNALI', ko3Form: 'KO-3 shakli', ko3In: 'Kirim kassa hujjatlari', ko3Out: 'Chiqim kassa hujjatlari',
    ko3Cols: ['Sana', 'Raqami', 'Summa', 'Izoh'], ko3Per: (a, b) => `${a} – ${b}`, ko3Tot: 'Jami (bekor qilinganlarsiz)', ko3Open: 'Davr boshiga qoldiq', ko3Close: 'Davr oxiriga qoldiq', ko3Adj: 'Qayta ishga tushirish farqi (texnik dalolatnoma «D-»)',
    ko3Nos: (f1, l1, f2, l2) => `Raqamlar: kirim ${f1 ? f1 + '–' + l1 : 'yo‘q'}, chiqim ${f2 ? f2 + '–' + l2 : 'yo‘q'}`, ko3Bad: 'DIQQAT: davr boshi + kirim − chiqim davr oxiriga teng emas', ko3Docs: (a, b, v) => `Kirim: ${a} ta, chiqim: ${b} ta, bekor qilingan: ${v} ta`,
    mx: 'KASSA BO‘YICHA OYLIK STATIYALAR MATRITSASI', mxPer: (y, mi) => `${y}-yil ${['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentabr', 'oktabr', 'noyabr', 'dekabr'][mi]}`,
    mxCode: 'Kod', mxArt: 'Statiya', mxDays: 'Oy kunlari', mxIn: 'KIRIM', mxOut: 'CHIQIM', mxInTot: 'Jami kirim', mxOutTot: 'Jami chiqim', mxTr: 'ichki o‘tkazma',
    mxNoArt: '(statiyasiz)', mxBalEnd: 'Davr oxiriga qoldiq', mxOpen: 'Oy boshiga qoldiq', mxClose: 'Oy oxiriga qoldiq',
    mxExTr: (a, b) => `Ichki o‘tkazmalarsiz (bank): kirim ${a}, chiqim ${b}`, mxEmpty: 'Bu oyda o‘tkazilgan order yo‘q.',
    mxSrc: 'Manba — o‘tkazilgan kirim va chiqim orderlarining naqd qatorlari (KO-4 bilan bir manba). Ichki o‘tkazma (bank) daromad ham, xarajat ham emas.',
    mxMade: 'Tuzdi', accPerson: 'Hisobdor shaxs', advDoc: 'Chek, hujjat', advAttach: n => `Cheklar va hujjatlar: ${n} ta`, advBal: (b, a) => `Hisobdordagi avans qoldig‘i: hisobotdan oldin ${b} so‘m, keyin ${a} so‘m.`, advOver: v => `Ortiqcha sarf (hisobdorga qarzimiz, 6970): ${v} so‘m — kassadan «Ortiqcha sarfni qoplash» chiqim orderi bilan beriladi.`, advWho: (a, b) => `Kiritdi: ${a}; tasdiqladi: ${b}.`,
    offsetBasis: (m, st, req) => `O‘zaro hisob: ${m} oyi ish haqi hisobidan o‘quv to‘lovi — ${st}${req ? '; ariza ' + req : ''}`,
    offsetText: (a, m) => `Xodimning yozma arizasiga asosan uning ${m} oyi uchun ish haqidan ${a} so‘m farzandining o‘quv to‘lovi hisobiga o‘tkazildi. Naqd pul berilmadi va qabul qilinmadi.`,
  },
  ru: {
    html: 'ru', stir: 'ИНН', no: '№',
    ko1: 'ПРИХОДНЫЙ КАССОВЫЙ ОРДЕР', ko2: 'РАСХОДНЫЙ КАССОВЫЙ ОРДЕР', patta: 'КВИТАНЦИЯ', pattaSub: 'к приходному кассовому ордеру',
    qrHint: 'Проверка оплаты: отсканируйте QR-код телефоном',
    cv: { title: 'КАССОВАЯ КНИГА', sub: 'вкладные листы формы КО-4 (1-й экземпляр)', year: y => `${y} год`, desk: 'Касса', from: 'Начата', to: 'Окончена',
      sheets: 'Листы', range: (a, b, n) => `№ ${a} — № ${b} (${n} шт.)`, ko1: 'Приходные кассовые ордера', ko2: 'Расходные кассовые ордера', none: 'нет',
      cert: 'ЗАВЕРИТЕЛЬНАЯ НАДПИСЬ', certText: (n, w) => `В данной кассовой книге пронумеровано, прошнуровано и скреплено печатью ${n} (${w}) ${ruPl(n, 'лист', 'листа', 'листов')}.`,
      warn: 'КНИГА НЕ ЗАВЕРШЕНА', notEnded: 'год ещё не окончен', open: d => `незакрытые дни: ${d}`, gaps: d => `нумерация листов прерывается: ${d}`,
      noDays: 'в этом году нет закрытых кассовых дней' },
    debit: 'Дебет', credit: 'Кредит', corr: 'корреспондирующий счёт, субсчёт', an: 'код аналитического учёта',
    sum: 'Сумма, сум', target: 'Код целевого назначения',
    from: 'Принято от', to: 'Выдать', basis: 'Основание', attach: 'Приложение', amount: 'Сумма', words: 'прописью',
    fiscal: 'Фискальный чек №', fiscalExempt: 'без фискального чека — с разрешения Директора', notFiscal: 'Не является фискальным чеком',
    chief: 'Главный бухгалтер', cashier: 'Кассир', payer: 'Плательщик', head: 'Руководитель', accountant: 'Бухгалтер',
    accepted: 'Получил кассир', gave: 'Выдал кассир', got: 'Получил', gotHint: 'сумма прописью',
    date: 'Дата', sign: 'подпись', idDoc: 'По документу, удостоверяющему личность', idHint: 'наименование, серия и номер, кем и когда выдан',
    seal: 'М.П.', mVoid: 'АННУЛИРОВАН', mCopy: 'КОПИЯ', mRepl: 'ЗАМЕНЁН', mTest: 'ТЕСТ', mDraft: 'ЧЕРНОВИК',
    voided: 'Аннулирован', reason: 'причина', noBasis: 'покупка за наличные без документа-основания', late: 'Дата приёма денег',
    student: 'учащийся', tuition: 'Оплата за обучение', advance: 'аванс', surplus: 'Излишек кассы', shortage: 'Недостача кассы',
    salary: 'Заработная плата', refund: 'Возврат', application: 'заявление', writtenApp: 'Письменное заявление', monthOf: 'месяц аванса / зарплаты', refundCredit: 'аванс учащегося',
    countBasis: 'Акт пересчёта наличных денег в кассе', nonCash: 'Справочно, безналичная запись', docId: 'Документ', printed: 'напечатано',
    creditApplied: 'Справочно — ранее внесённый аванс учащегося зачтён в счёт (в сумму акта не входит)',
    act: 'АКТ', actOps: { nc_opening: 'Начальный остаток кассы', nc_offset: 'Взаимозачёт', nc_shortage_dec: 'Решение по недостаче', nc_adv_report: 'Авансовый отчёт' },
    actTitle: { nc_offset: 'АКТ ВЗАИМОЗАЧЁТА', nc_adv_report: 'АВАНСОВЫЙ ОТЧЁТ' },
    kassaFor: d => `КАССА за ${d}`, sheet: 'Лист', copy1: 'ВКЛАДНОЙ ЛИСТ КАССОВОЙ КНИГИ', copy2: 'ОТЧЁТ КАССИРА',
    cols: ['Номер документа', 'От кого получено или кому выдано', 'Номер корреспондирующего счёта, субсчёта', 'Приход', 'Расход'],
    openBal: 'Остаток на начало дня', carried: 'Перенос с предыдущего листа', dayTotal: 'Итого за день', closeBal: 'Остаток на конец дня',
    incl: 'в том числе на заработную плату, выплаты социального характера и стипендии',
    counted: 'Пересчитано наличных денег', diff: 'Расхождение', diffNone: 'нет', pending: 'Ещё не проведённые записи', pcs: 'шт.',
    verify: (a, aw, b, bw) => `Записи в кассовой книге проверил и документы в количестве ${a} (${aw}) приходных и ${b} (${bw}) расходных получил.`,
    pre: { KO1: 'П', KO2: 'Р', ACT: 'А', OFS: 'ВЗ', ADV: 'АО' },
    cntTitle: 'АКТ ПЕРЕСЧЁТА НАЛИЧНЫХ ДЕНЕГ В КАССЕ',
    inv: { title: 'АКТ ИНВЕНТАРИЗАЦИИ НАЛИЧНЫХ ДЕНЕЖНЫХ СРЕДСТВ', form: 'ИНВ-16',
      why: { monthly: 'ежемесячная инвентаризация (последний рабочий день месяца)', yearly: 'годовая инвентаризация', mol: 'при смене материально ответственного лица' },
      receipt: 'РАСПИСКА. К началу проведения инвентаризации все приходные и расходные документы на денежные средства внесены в кассовую книгу, все денежные средства, поступившие на мою ответственность, оприходованы, а выбывшие списаны в расход.',
      mol: 'Материально ответственное лицо (кассир)', blanks: 'Бланки строгой отчётности (квитанции «Q»), неиспользованные', pcs: 'шт.',
      chair: 'Председатель комиссии', member: 'Член комиссии', decision: 'Решение руководителя по результатам инвентаризации' },
    cntKind: { close: 'при закрытии дня', handover: 'при приёме-передаче смены', opening: 'при определении начального остатка', monthly: 'ежемесячный пересчёт', yearly: 'годовой пересчёт', surprise: 'внезапный пересчёт' },
    commission: 'Комиссия', lastNos: 'Последние номера документов на момент пересчёта', lastIn: 'приходный ордер', lastOut: 'расходный ордер', none: 'нет',
    expected: 'Остаток по учёту', pendingSum: 'Сумма ещё не проведённых записей', diffFull: 'Расхождение (пересчитано − по учёту − не проведено)',
    nominal: 'Номинал', qty: 'Количество', total: 'Итого', resNone: 'Расхождений не выявлено.',
    resShort: (a, no) => `Недостача — ${a}. Датой этого дня оформлен расходный кассовый ордер ${no}.`,
    resOver: (a, no) => `Излишек — ${a}. Датой этого дня оформлен приходный кассовый ордер ${no}.`,
    decision: 'Решение руководителя', explain: 'Объяснение кассира', handFrom: 'Сдал', handTo: 'Принял', countedBy: 'Пересчитал', note: 'Примечание', member: 'Член комиссии',
    employee: 'Сотрудник', pupil: 'Учащийся', liable: 'Ответственное лицо', acquainted: 'Ознакомлен, согласен: сотрудник',
    decEmp: 'Отнести на сотрудника', decOff: 'Списать на убытки', acqLiable: 'Ознакомлен, согласен: ответственное лицо',
    actRestart: 'Повторный запуск кассы: акт пересчёта', dayFor: d => `Кассовый день: ${d}`, cntAt: 'Время пересчёта', hoCounted: 'Пересчитано', hoAccepted: 'Принято',
    pendIncl: 'в том числе', pendQueue: n => `записи в очереди устройств — ${n} шт.`, pendPaper: (n, nos) => `бланки «Q» — ${n} шт.${nos ? ` (№ ${nos})` : ''}`,
    ko3: 'ЖУРНАЛ РЕГИСТРАЦИИ ПРИХОДНЫХ И РАСХОДНЫХ КАССОВЫХ ДОКУМЕНТОВ', ko3Form: 'Форма КО-3', ko3In: 'Приходные кассовые документы', ko3Out: 'Расходные кассовые документы',
    ko3Cols: ['Дата', 'Номер', 'Сумма', 'Примечание'], ko3Per: (a, b) => `${a} – ${b}`, ko3Tot: 'Итого (без аннулированных)', ko3Open: 'Остаток на начало периода', ko3Close: 'Остаток на конец периода', ko3Adj: 'Разница при повторном запуске кассы (технический акт «Д-»)',
    ko3Nos: (f1, l1, f2, l2) => `Номера: приход ${f1 ? f1 + '–' + l1 : 'нет'}, расход ${f2 ? f2 + '–' + l2 : 'нет'}`, ko3Bad: 'ВНИМАНИЕ: остаток на начало + приход − расход не равен остатку на конец', ko3Docs: (a, b, v) => `Приход: ${a}, расход: ${b}, аннулировано: ${v}`,
    mx: 'МЕСЯЧНАЯ МАТРИЦА СТАТЕЙ ПО КАССЕ', mxPer: (y, mi) => `${['Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', 'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь'][mi]} ${y} г.`,
    mxCode: 'Код', mxArt: 'Статья', mxDays: 'Дни месяца', mxIn: 'ПРИХОД', mxOut: 'РАСХОД', mxInTot: 'Итого приход', mxOutTot: 'Итого расход', mxTr: 'внутреннее перемещение',
    mxNoArt: '(без статьи)', mxBalEnd: 'Остаток на конец периода', mxOpen: 'Остаток на начало месяца', mxClose: 'Остаток на конец месяца',
    mxExTr: (a, b) => `Без внутренних перемещений (банк): приход ${a}, расход ${b}`, mxEmpty: 'В этом месяце проведённых ордеров нет.',
    mxSrc: 'Источник — наличные строки проведённых приходных и расходных ордеров (тот же источник, что и КО-4). Внутреннее перемещение (банк) не является ни доходом, ни расходом.',
    mxMade: 'Составил', accPerson: 'Подотчётное лицо', advDoc: 'Чек, документ', advAttach: n => `Чеки и документы: ${n} шт.`, advBal: (b, a) => `Остаток аванса у подотчётного лица: до отчёта ${b} сум, после ${a} сум.`, advOver: v => `Перерасход (задолженность подотчётному лицу, 6970): ${v} сум — выдаётся из кассы расходным ордером «Возмещение перерасхода».`, advWho: (a, b) => `Ввёл: ${a}; утвердил: ${b}.`,
    offsetBasis: (m, st, req) => `Взаимозачёт: оплата за обучение в счёт заработной платы за ${m} — ${st}${req ? '; заявление от ' + req : ''}`,
    offsetText: (a, m) => `На основании письменного заявления сотрудника из его заработной платы за ${m} сумма ${a} сум зачтена в счёт оплаты за обучение ребёнка. Наличные деньги не выдавались и не принимались.`,
  },
};

const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
// til ko'rsatilmasa yoki noma'lum bo'lsa — o'zbek lotin (egasi, 2026-12-18; avval o'zbek kirill edi)
const langOf = ctx => { const l = (ctx && (ctx.lang || (ctx.org && ctx.org.printLang))) || ''; return T[l] ? l : 'uz-latn'; };
const num = v => Number(v) || 0;
const iso = d => String(d == null ? '' : d).slice(0, 10);
const dmy = d => { const s = iso(d); return /^\d{4}-\d{2}-\d{2}$/.test(s) ? s.slice(8, 10) + '.' + s.slice(5, 7) + '.' + s.slice(0, 4) : ''; };
// Vaqt belgisi Toshkent vaqtida: «04.01.2027 14:05» (Intl bo'lmasa — bo'sh).
function stamp(ts) {
  if (!ts) return '';
  try {
    const p = {}; new Intl.DateTimeFormat('ru-RU', { timeZone: 'Asia/Tashkent', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false })
      .formatToParts(new Date(ts)).forEach(x => { p[x.type] = x.value; });
    return p.day ? `${p.day}.${p.month}.${p.year} ${p.hour}:${p.minute}` : '';
  } catch (_) { return ''; }
}
// Vaqt belgisining Toshkent kuni (YYYY-MM-DD)
const tkIso = ts => { const d = new Date(ts); return isNaN(d) ? iso(ts) : new Date(d.getTime() + 5 * 3600e3).toISOString().slice(0, 10); };
const nameOf = (ctx, uid) => (uid && ctx.names && ctx.names[uid]) || '';
// Imzo qo'yuvchining F.I.Sh. (ui-7; «⚙ Sozlamalar» yordam matni bilan bir qoida): ro'yxatda bitta faol shaxs bo'lsa — o'sha; bir nechta
//   bo'lsa — hujjatni tasdiqlagan foydalanuvchi, agar uning hisobi ulardan biriga bog'langan bo'lsa (ro'yxatdagi to'liq F.I.Sh.); aks holda
//   bo'sh — qo'lda yoziladi. Tasdiqlovchining tizimdagi hisob ismi (to'liq F.I.Sh. emas) imzo o'rniga chiqmaydi. Shakldagi yorliq
//   («Раҳбар», «Бош бухгалтер») o'zgarmaydi — chop etish tilida, shakl bo'yicha.
function pickSign(ctx, list, uid, label) {
  const all = (ctx.signatories || []).filter(s => Number(s.list) === list && s.active !== false);
  const s = all.length === 1 ? all[0] : (uid && all.length > 1 ? all.find(x => x.uid === uid) : null);
  return { title: label, name: (s && s.fullName) || '' };
}
// «Hali o'tkazilmagan yozuvlar» tarkibi (g7 qoldig'i): qurilma navbati yozuvlari (kalit bilan — pendingRefs; eski yozuvda — soni farqdan)
//   va server ishlamagan paytdagi «Q» blankalari (paperCount / paperSum / paperNos) alohida. Sanash dalolatnomasi (cash_counts), KO-4 va
//   RP-02 (cash_days) — bitta qoida. Jami bo'lmasa — null.
function pendParts(x) {
  x = x || {};
  const total = num(x.pendingSum); if (!(total > 0)) return null;
  const qn = num(x.paperCount), qs = qn > 0 ? num(x.paperSum) : 0, refs = Array.isArray(x.pendingRefs) ? x.pendingRefs : [];
  const ps = Math.round((total - qs) * 100) / 100;
  return { total, pn: ps > 0 ? (refs.length || Math.max(0, num(x.pendingCount) - qn)) : 0, ps: Math.max(0, ps), qn, qs, nos: String(x.paperNos || '') };
}
const pendLine = (pp, t, W) => !pp ? '' : t.pendIncl + ': ' + [pp.ps > 0 ? `${t.pendQueue(pp.pn)}, ${money(W, pp.ps)}` : '', pp.qn > 0 ? `${t.pendPaper(pp.qn, pp.nos)}, ${money(W, pp.qs)}` : '']
  .filter(Boolean).join('; ');
const money = (W, v) => W.fmtMoney(v == null ? 0 : v) || '';
const ymLabel = m => /^\d{4}-\d{2}$/.test(m || '') ? m.slice(5, 7) + '.' + m.slice(0, 4) : (m || '');
// Raqam seriyasi (reja 4.14): server cash_docs.series beradi; eski javobda bo'lmasa — shakl va operatsiyadan.
const seriesOf = doc => (doc && doc.series) || (doc && doc.form === 'ACT' ? (doc.op === 'nc_offset' ? 'OFS' : doc.op === 'nc_adv_report' ? 'ADV' : 'ACT') : (doc && doc.form) || '');
const docNo = (doc, t) => doc && doc.no ? `${t.pre[seriesOf(doc)] || ''}-${doc.no}` : '—';

// Tizim tuzgan matnlarni chop etish tilida qayta tuzish: tomon, asos va ilova.
function texts(doc, t) {
  let party = doc.partyName || '', basis = doc.basis || '', attachment = doc.attachment || '';
  const snap = doc.sourceSnapshot || {};
  if (doc.op === 'out_salary' && /^\d{4}-\d{2}$/.test(snap.month || '')) basis = t.salary + ': ' + ymLabel(snap.month);
  // xodim qaytargan pul (acc-1): qaysi oy avansi / maoshi kamaygani qog'ozda ham ko'rinsin — kassir yozgan asosdan keyin
  if (doc.op === 'in_staff_return' && /^\d{4}-\d{2}$/.test(snap.month || '')) basis = (basis ? basis + '; ' : '') + t.monthOf + ': ' + ymLabel(snap.month);
  if (doc.op === 'out_refund') {   // «Qaytarish: [o‘quvchi avansi — ]<sabab>; ariza DD.MM.YYYY» — kalit so'zlar chop etish tilida, sabab — yozilganidek
    basis = basis.replace(/^Qaytarish: o‘quvchi avansi/, t.refund + ': ' + t.refundCredit).replace(/^Qaytarish: /, t.refund + ': ')
      .replace(/; ariza (\d{2}\.\d{2}\.\d{4})$/, '; ' + t.application + ' $1');
    if (attachment === 'Yozma ariza') attachment = t.writtenApp;
    if (doc.partyType === 'student' && doc.partyId) party = (party ? party + ' ' : '') + `(${t.student}: ${doc.partyId})`;
  }
  if (doc.op === 'nc_offset') {   // asos — suratdagi oy, o'quvchi va ariza sanasidan, chop etish tilida
    const st = [snap.studentName, snap.studentId ? `(${snap.studentId})` : ''].filter(Boolean).join(' ');
    if (/^\d{4}-\d{2}$/.test(snap.month || '')) basis = t.offsetBasis(ymLabel(snap.month), st, dmy(snap.requestDate));
    if (attachment === 'Yozma ariza') attachment = t.writtenApp;
  }
  if (doc.op === 'nc_adv_report') {   // asos — hisobot sanasi chop etish tilida; foydalanuvchi izohi — yozilganidek
    const rest = basis.replace(/^Avans hisoboti \d{2}\.\d{2}\.\d{4}(; )?/, '');
    basis = t.actOps.nc_adv_report + (snap.reportDate ? ' ' + dmy(snap.reportDate) : '') + (rest ? '; ' + rest : '');
    const m = /^Cheklar va hujjatlar: (\d+) ta$/.exec(attachment); if (m) attachment = t.advAttach(m[1]);
  }
  if (doc.op === 'in_surplus' || doc.op === 'out_shortage') {
    party = doc.op === 'in_surplus' ? t.surplus : t.shortage;
    basis = t.countBasis + (dmy(doc.businessDay) ? ', ' + dmy(doc.businessDay) : '');
  } else if (doc.op === 'in_tuition') {
    const ls = doc.lines || [], months = [];
    ls.forEach(l => { const m = l.analytics && l.analytics.month; if (m && !months.includes(m)) months.push(m); });
    months.sort();
    const over = ls.some(l => l.cash !== false && l.analytics && l.analytics.kind === 'overpay');
    basis = t.tuition + (months.length ? ': ' + months.map(ymLabel).join(', ') : '') + (over ? (months.length ? ' + ' + t.advance : ' (' + t.advance + ')') : '');
    if (doc.partyId) party = (party ? party + ' ' : '') + `(${t.student}: ${doc.partyId})`;
  } else if (doc.noBasis && !basis) basis = t.noBasis;
  return { party, basis, attachment };
}
// Analitik hisob kodi: o'quvchi kodi va oy; bo'lmasa — qisqa tomon kodi; bo'lmasa «X» (tegishli emas).
function anCode(line, doc) {
  const a = (line && line.analytics) || {}, parts = [];
  if (a.studentId) parts.push(a.studentId);
  if (a.month) parts.push(ymLabel(a.month));
  if (!parts.length && doc.partyId && String(doc.partyId).length <= 16) parts.push(doc.partyId);
  return parts.length ? parts.join(' · ') : 'X';
}
function marksOf(doc, ctx, t) {
  const m = [], k = ctx.mark || {};
  if (ctx.isTest) m.push(t.mTest);
  if (k.draft) m.push(t.mDraft);
  if (k.mode === 'copy') m.push(t.mCopy);
  if (k.replaced) m.push(t.mRepl);
  if (doc && doc.status === 'void') m.push(t.mVoid);
  return m;
}
const marksHtml = m => m.length ? `<div class="marks">${m.map(x => `<span class="mark">${esc(x)}</span>`).join('')}</div>` : '';
const sig = (label, name, cls) => `<div class="sig${cls ? ' ' + cls : ''}"><span class="sl">${esc(label)}</span><span class="line"></span><span class="sn">${esc(name || '')}</span></div>`;
const fld = (label, valueHtml, cls) => `<div class="f${cls ? ' ' + cls : ''}"><span class="l">${esc(label)}:</span><span class="v">${valueHtml || '&nbsp;'}</span></div>`;
function footer(doc, ctx, t) {
  const bits = [];
  if (doc && doc.id) bits.push(`${t.docId}: ${doc.id}`);
  const at = stamp(ctx.printedAt); if (at || ctx.printedBy) bits.push(`${t.printed}: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  return bits.length ? `<div class="ft">${esc(bits.join(' · '))}</div>` : '';
}
function orgBlock(o, t, lang) {
  const nm = (lang === 'ru' && o.nameRu) ? o.nameRu : (o.nameUz || o.nameRu || '');
  const sub = [o.stir ? `${t.stir}: ${o.stir}` : '', o.place || ''].filter(Boolean).join(' · ');
  return `<div class="orgb"><b>${esc(nm) || '&nbsp;'}</b>${sub ? `<br><span class="sub">${esc(sub)}</span>` : ''}</div>`;
}
function voidInfo(doc, ctx, t) {
  if (!doc || doc.status !== 'void') return '';
  const who = nameOf(ctx, doc.voidedBy);
  return `<div class="vinfo">${esc(t.voided)}: ${esc([stamp(doc.voidedAt), who].filter(Boolean).join(', '))}${doc.voidReason ? ` — ${esc(t.reason)}: ${esc(doc.voidReason)}` : ''}</div>`;
}

const CSS = `
@page{size:A4 portrait;margin:0}
*{box-sizing:border-box}
html,body{margin:0;padding:0}
body{font-family:'Times New Roman','Liberation Serif','Noto Serif','DejaVu Serif',serif;font-size:10pt;line-height:1.2;color:#000;-webkit-print-color-adjust:exact;print-color-adjust:exact}
.pg{position:relative;width:210mm;padding:8mm 8mm 0 8mm;page-break-after:always;break-after:page}
.pg:last-child{page-break-after:auto;break-after:auto}
.orgb{font-size:10pt}.orgb .sub{font-size:8pt}
.hd{display:flex;justify-content:space-between;align-items:flex-start;gap:3mm}
.marks{display:flex;flex-wrap:wrap;gap:1.5mm;justify-content:flex-end}
.mark{border:1.2pt solid #000;padding:.4mm 2mm;font-weight:bold;font-size:9pt;letter-spacing:.4pt;white-space:nowrap}
.ttl{text-align:center;font-weight:bold;font-size:12pt;margin-top:2.5mm}
.ttl .nob{display:inline-block;min-width:16mm;border-bottom:.5pt solid #000;text-align:center}
.dt{text-align:center;margin-top:1mm}
table{border-collapse:collapse;width:100%}
.t{margin-top:2.5mm}
.t th,.t td{border:.5pt solid #000;padding:.8mm 1.2mm;vertical-align:middle}
.t th{font-weight:normal;font-size:7.5pt;text-align:center;line-height:1.1}
.t td{font-size:9.5pt}
.c{text-align:center}.r{text-align:right;white-space:nowrap}
.f{display:flex;gap:2mm;margin-top:1.8mm;align-items:flex-end}
.f .l{white-space:nowrap;font-weight:bold}
.f .v{flex:1;border-bottom:.4pt solid #000;min-height:4.4mm;overflow-wrap:anywhere}
.sig{display:flex;align-items:flex-end;gap:2mm;margin-top:4mm}
.sig .sl{white-space:nowrap}.sig .line{flex:1;min-width:18mm;border-bottom:.4pt solid #000;height:4mm}.sig .sn{white-space:nowrap}
.note{font-size:8pt;margin-top:1.5mm}
.vinfo{font-size:8.5pt;font-weight:bold;margin-top:1.5mm;border:.8pt solid #000;padding:.8mm 1.5mm}
.ft{font-size:6.5pt;color:#333;margin-top:2.5mm;overflow-wrap:anywhere}
.wm{position:absolute;left:0;right:0;top:40%;text-align:center;font-size:24pt;font-weight:bold;letter-spacing:2pt;transform:rotate(-16deg);opacity:.2;pointer-events:none}
.ko1{display:flex;align-items:stretch}
.order{position:relative;width:132mm}
.cut{width:6mm;position:relative}
.cut:before{content:'';position:absolute;left:3mm;top:0;bottom:0;border-left:.5pt dashed #000}
.patta{position:relative;width:56mm;font-size:8.5pt}
.patta .ttl{font-size:11pt;margin-top:2mm}.patta .pst{text-align:center;font-size:8pt}
.patta .pf{margin-top:1.5mm;border-bottom:.4pt solid #000;padding-bottom:.3mm;overflow-wrap:anywhere}
.patta .sig{margin-top:3.2mm}.patta .sig .line{min-width:8mm}
.patta .pn{font-size:7.5pt;text-align:right;min-height:3mm}
.patta .nf{margin-top:2.5mm;text-align:center;font-weight:bold;border:.8pt solid #000;padding:.6mm 1mm}
.patta .seal{margin-top:2mm}
.patta .pqr{margin-top:2mm;text-align:center;font-size:7pt;line-height:1.15}.patta .pqr img{display:block;width:21mm;height:21mm;margin:0 auto .8mm;image-rendering:pixelated}
.cutline{position:absolute;left:0;top:148.5mm;width:210mm;border-top:.4pt dashed #777}
.ko2 .two{display:flex;gap:8mm}.ko2 .two .sig{flex:1}
.cap{font-size:6.5pt;text-align:center;margin-top:.2mm}
.bk{position:relative;width:210mm;height:296mm;padding:10mm 10mm 7mm 20mm;overflow:hidden;page-break-after:always;break-after:page}
.bk:last-child{page-break-after:auto;break-after:auto}
.bk .cpy{font-size:8.5pt;letter-spacing:.3pt}
.bk .ktl{display:flex;justify-content:space-between;align-items:baseline;font-weight:bold;font-size:12pt;margin-top:1.5mm}
.bk table{table-layout:fixed;margin-top:2mm}
.bk th,.bk td{border:.5pt solid #000;padding:0 1.2mm;overflow:hidden}
.bk th{font-weight:normal;font-size:7pt;line-height:1.05;text-align:center;height:9.5mm}
.bk tr.nn th{height:3.6mm;font-size:6.5pt}
.bk td{white-space:nowrap;text-overflow:ellipsis}
.bk td.b{font-weight:bold}
.bk s{text-decoration:line-through}
.bk .sum{margin-top:2.5mm;font-size:9.5pt}.bk .sum div{margin-top:.8mm}
.bk .vf{margin-top:4mm;font-size:9.5pt}
.bk .ft{position:absolute;left:20mm;right:10mm;bottom:4mm;margin:0}
.act{font-size:10.5pt}.act .ttl{font-size:12.5pt}.act p{margin:2.5mm 0 0}.act .t td{font-size:10pt}
.act .ln{border-bottom:.4pt solid #000;height:6mm}
.ps .t td{height:6.5mm}.ps tr.em td{color:#555}.ps .small{font-size:8.5pt}.ps .two .sig{flex:1}
.jr .t th{font-size:7pt}.jr .t td{font-size:8.5pt;padding:.6mm 1mm}.jr td.jn{font-size:7.5pt;overflow-wrap:anywhere}
.jr .t td.sep,.jr .t th.sep{border-left:1.2pt solid #000}
.jr .sumj{margin-top:2.5mm;font-size:9.5pt}.jr .sumj div{margin-top:.8mm}
.mx .t th{font-size:7pt}.mx .t td{font-size:8pt;padding:.5mm 1mm}.mx .b{font-weight:bold}
.mx tr.sh td{font-weight:bold;letter-spacing:.3pt;background:#eee}.mx tr.tot td{font-weight:bold;border-top:1pt solid #000}
.mx td.an{overflow-wrap:anywhere}.mx .src{font-size:7.5pt;margin-top:1.5mm}.mx .sumj b{white-space:nowrap}
.jr .warnj{margin-top:2mm;font-weight:bold;border:.8pt solid #000;padding:.8mm 1.5mm}
.cv,.crt{height:296mm;padding:12mm 18mm}
.cv .cvt,.crt .cvt{text-align:center;font-weight:bold;font-size:24pt;letter-spacing:2pt;margin-top:42mm}
.crt .cvt{font-size:16pt;margin-top:34mm}
.cv .cvs{text-align:center;font-size:11pt;margin-top:2mm}
.cv .cvy{text-align:center;font-weight:bold;font-size:18pt;margin-top:8mm}
.cv .cvd{width:130mm;margin:16mm auto 0}.cv .cvd td{font-size:11pt;padding:1.6mm 2.5mm}
.cvw{margin-top:10mm;border:1pt solid #000;padding:2mm 3mm;font-size:10pt}
.crt .crtx{font-size:12.5pt;line-height:1.7;margin:12mm 6mm 0;text-indent:10mm}
.crt .sig{margin:12mm 6mm 0}.crt .crtd{margin:10mm 6mm 0}.crt .seal{margin:4mm 6mm 0}
.cv .ft,.crt .ft{position:absolute;left:18mm;right:18mm;bottom:6mm;margin:0}
`;
const page = (title, t, body) => `<!DOCTYPE html><html lang="${t.html}"><head><meta charset="utf-8"><title>${esc(title)}</title><style>${CSS}</style></head><body>${body}</body></html>`;

// ---------------------------------------------------------------- KO-1: kirim orderi + patta
function ko1Html(doc, ctx, W, t, lang) {
  const o = ctx.org || {}, tx = texts(doc, t), marks = marksOf(doc, ctx, t);
  const cash = (doc.lines || []).filter(l => l.cash !== false), nonCash = (doc.lines || []).filter(l => l.cash === false);
  const amount = money(W, doc.amount), words = W.sumWords(doc.amount, lang), date = W.fmtDateLong(iso(doc.businessDay), lang);
  const cashier = doc.isSystem ? '' : (doc.postedByName || nameOf(ctx, doc.postedBy));   // sec-4: o'tkazish paytidagi ism
  // KO-1 va pattadagi «Бош бухгалтер» qatorini kassada pulni qabul qilgan kassir imzolaydi (buxgalter qarori 2026-11-26, Sh-8 B16;
  //   1-buyruq 5-band) — qatorda kassir ismi; KO-2 va dalolatnomalarda — 2-ro'yxat (pickSign) avvalgidek.
  const chief = { title: t.chief, name: cashier };
  const fiscal = doc.fiscalNo ? esc(doc.fiscalNo) : (doc.fiscalExempt ? esc(t.fiscalExempt) : '');
  const wm = doc.status === 'void' ? `<div class="wm">${esc(t.mVoid)}</div>` : '';
  // F2.12: pattadagi QR (verify.html?k=…) — chaqiruvchi tayyorlagan rasm (faqat data:image/…; kalitsiz orderda yo'q)
  const qr = typeof ctx.qr === 'string' && /^data:image\/(png|gif|jpeg);base64,[A-Za-z0-9+/=]+$/.test(ctx.qr) ? ctx.qr : '';
  const rows = (cash.length ? cash : [{ debit: '5010', credit: '', amount: doc.amount }]).map(l =>
    `<tr><td class="c">${esc(l.debit)}</td><td class="c">${esc(l.credit)}</td><td class="c">${esc(anCode(l, doc))}</td><td class="r">${esc(money(W, l.amount))}</td><td class="c">${esc(l.articleId || 'X')}</td></tr>`).join('');
  const order = `<div class="order">${wm}
    <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="ttl">${esc(t.ko1)} ${t.no} <span class="nob">${esc(doc.no || '—')}</span></div>
    <div class="dt">${esc(date)}</div>
    <table class="t"><thead><tr><th rowspan="2" style="width:14mm">${esc(t.debit)}</th><th colspan="2">${esc(t.credit)}</th><th rowspan="2" style="width:30mm">${esc(t.sum)}</th><th rowspan="2" style="width:22mm">${esc(t.target)}</th></tr>
      <tr><th style="width:26mm">${esc(t.corr)}</th><th>${esc(t.an)}</th></tr></thead><tbody>${rows}</tbody></table>
    ${fld(t.from, esc(tx.party))}
    ${fld(t.basis, esc(tx.basis))}
    ${fld(t.amount, `<b>${esc(amount)}</b> — ${esc(words)}`)}
    ${fld(t.attach, esc(doc.attachment || ''))}
    ${fld(t.fiscal, fiscal)}
    ${doc.late && doc.capturedAt ? `<div class="note">${esc(t.late)}: ${esc(stamp(doc.capturedAt))}</div>` : ''}
    ${nonCash.length ? `<div class="note">${esc(t.nonCash)}: ${nonCash.map(l => `${esc(t.debit)} ${esc(l.debit)} — ${esc(t.credit)} ${esc(l.credit)}: ${esc(money(W, l.amount))}`).join('; ')}</div>` : ''}
    ${voidInfo(doc, ctx, t)}
    ${sig(chief.title, chief.name)}
    ${sig(t.accepted, cashier)}
    ${sig(t.payer, '')}
    ${footer(doc, ctx, t)}</div>`;
  const patta = `<div class="patta">${wm}
    <div class="hd">${orgBlock(o, t, lang)}</div>${marksHtml(marks)}
    <div class="ttl">${esc(t.patta)}</div><div class="pst">${esc(t.pattaSub)} ${t.no} <b>${esc(doc.no || '—')}</b></div>
    <div class="dt">${esc(date)}</div>
    <div class="pf"><b>${esc(t.from)}:</b> ${esc(tx.party)}</div>
    <div class="pf"><b>${esc(t.basis)}:</b> ${esc(tx.basis)}</div>
    <div class="pf"><b>${esc(t.amount)}:</b> <b>${esc(amount)}</b></div>
    <div class="note" style="font-size:8.5pt">${esc(words)}</div>
    ${sig(chief.title, '')}<div class="pn">${esc(chief.name)}</div>
    ${sig(t.cashier, '')}<div class="pn">${esc(cashier)}</div>
    <div class="seal">${esc(t.seal)}</div>
    <div class="nf">${esc(t.notFiscal)}</div>
    ${fiscal ? `<div class="note">${esc(t.fiscal)}: ${fiscal}</div>` : ''}
    ${qr ? `<div class="pqr"><img src="${esc(qr)}" alt="QR"><div>${esc(t.qrHint)}</div></div>` : ''}
    ${voidInfo(doc, ctx, t)}</div>`;
  return `<div class="pg"><div class="ko1">${order}<div class="cut"></div>${patta}</div><div class="cutline"></div></div>`;
}

// ---------------------------------------------------------------- KO-2: chiqim orderi
function ko2Html(doc, ctx, W, t, lang) {
  const o = ctx.org || {}, tx = texts(doc, t), marks = marksOf(doc, ctx, t);
  const cash = (doc.lines || []).filter(l => l.cash !== false);
  const amount = money(W, doc.amount), words = W.sumWords(doc.amount, lang), date = W.fmtDateLong(iso(doc.businessDay), lang);
  const head = pickSign(ctx, 1, doc.dirApprovedBy, t.head), chief = pickSign(ctx, 2, doc.approvedBy, t.chief);
  const cashier = doc.isSystem ? '' : (doc.postedByName || nameOf(ctx, doc.postedBy));   // sec-4: o'tkazish paytidagi ism
  const wm = doc.status === 'void' ? `<div class="wm">${esc(t.mVoid)}</div>` : '';
  const rows = (cash.length ? cash : [{ debit: '', credit: '5010', amount: doc.amount }]).map(l =>
    `<tr><td class="c">${esc(l.debit)}</td><td class="c">${esc(anCode(l, doc))}</td><td class="c">${esc(l.credit)}</td><td class="r">${esc(money(W, l.amount))}</td><td class="c">${esc(l.articleId || 'X')}</td></tr>`).join('');
  return `<div class="pg ko2">${wm}
    <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="ttl">${esc(t.ko2)} ${t.no} <span class="nob">${esc(doc.no || '—')}</span></div>
    <div class="dt">${esc(date)}</div>
    <table class="t"><thead><tr><th colspan="2">${esc(t.debit)}</th><th rowspan="2" style="width:18mm">${esc(t.credit)}</th><th rowspan="2" style="width:38mm">${esc(t.sum)}</th><th rowspan="2" style="width:30mm">${esc(t.target)}</th></tr>
      <tr><th style="width:40mm">${esc(t.corr)}</th><th>${esc(t.an)}</th></tr></thead><tbody>${rows}</tbody></table>
    ${fld(t.to, esc(tx.party))}
    ${fld(t.basis, esc(tx.basis))}
    ${fld(t.amount, `<b>${esc(amount)}</b> — ${esc(words)}`)}
    ${fld(t.attach, esc(tx.attachment))}
    ${voidInfo(doc, ctx, t)}
    <div class="two">${sig(head.title, head.name)}${sig(chief.title, chief.name)}</div>
    ${fld(t.got, '')}<div class="cap">(${esc(t.gotHint)})</div>
    <div class="two">${sig(t.date, '')}${sig(t.sign.charAt(0).toUpperCase() + t.sign.slice(1), '')}</div>
    ${fld(t.idDoc, '')}<div class="cap">(${esc(t.idHint)})</div>
    ${sig(t.gave, cashier)}
    ${footer(doc, ctx, t)}</div>`;
}

// ---------------------------------------------------------------- ACT: naqdsiz dalolatnoma (qisqa shakl)
function actHtml(doc, ctx, W, t, lang) {
  const o = ctx.org || {}, tx = texts(doc, t), marks = marksOf(doc, ctx, t), snap = doc.sourceSnapshot || {};
  // o'zaro hisobda o'quvchining eski avansi fakturaga qo'llangan qator (Dt 6310 Kt 4010, acc-2) — jadvalda emas, ma'lumot qatori sifatida:
  //   jadval qatorlari jami = dalolatnoma summasi (KO-1 dagi naqdsiz qator bilan bir xil ko'rinish)
  const memo = l => !!(l && l.analytics && l.analytics.kind === 'credit_applied');
  const memoLines = (doc.lines || []).filter(memo);
  // avans hisobotida tahlil ustuni o'rnida — chek / hujjat (qatordagi izoh)
  const rows = (doc.lines || []).filter(l => !memo(l)).map(l => `<tr><td class="c">${esc(l.debit)}</td><td class="c">${esc(l.credit)}</td><td class="c">${esc(doc.op === 'nc_adv_report' ? (l.note || 'X') : anCode(l, doc))}</td><td class="r">${esc(money(W, l.amount))}</td><td class="c">${esc(l.articleId || 'X')}</td></tr>`).join('');
  const head = pickSign(ctx, 1, doc.dirApprovedBy || doc.decidedBy, t.head), chief = pickSign(ctx, 2, doc.approvedBy, t.chief);
  const ofs = doc.op === 'nc_offset', adv = doc.op === 'nc_adv_report', shd = doc.op === 'nc_shortage_dec', opn = doc.op === 'nc_opening';
  // kamomad qarori (ui-4): xodim zimmasiga (Dt 4730) — javobgar shaxs (xodim kartasi ismi; eski, kartaga bog'lanmagan qarorda — «boshqa»
  //   tomon nomi), qaror so'z bilan va javobgarning «Tanishdim, roziman» imzo qatori; hisobdan chiqarish (Dt 9430) — faqat qaror so'z bilan
  const liable = shd && (doc.lines || []).some(l => l.debit === '4730');
  // tomon yorlig'i: o'zaro hisob — xodim; avans hisoboti — hisobdor shaxs; kamomad qarori — javobgar shaxs (xodim zimmasiga olinganda)
  const partyLbl = ofs ? t.employee : adv ? t.accPerson : liable ? t.liable : '';
  const pupil = ofs ? [snap.studentName, snap.studentId ? `(${snap.studentId})` : ''].filter(Boolean).join(' ') : '';
  // boshlang'ich qoldiq / qayta ishga tushirish dalolatnomasi (ui-4): sanagan komissiya a'zolari imzo qatorlari bilan (server: kassa_doc_get);
  //   qayta ishga tushirish farqi dalolatnomasi — o'z sarlavhasi bilan (g4 qoldig'i)
  const comm = opn && Array.isArray(doc.commission) ? doc.commission.filter(m => m && m.name) : [];
  const opLbl = opn && snap.kind === 'restart' ? t.actRestart : t.actOps[doc.op];
  return `<div class="pg act">${doc.status === 'void' ? `<div class="wm">${esc(t.mVoid)}</div>` : ''}
    <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="ttl">${esc(t.actTitle[doc.op] || t.act)} ${t.no} <span class="nob">${esc(docNo(doc, t))}</span></div>
    <div class="dt">${esc((t.actTitle[doc.op] ? '' : (opLbl || '') + (opLbl ? ' — ' : '')) + W.fmtDateLong(iso(doc.businessDay), lang))}</div>
    ${ofs && /^\d{4}-\d{2}$/.test(snap.month || '') ? `<p>${esc(t.offsetText(money(W, doc.amount), ymLabel(snap.month)))}</p>` : ''}
    <table class="t"><thead><tr><th style="width:20mm">${esc(t.debit)}</th><th style="width:20mm">${esc(t.credit)}</th><th>${esc(adv ? t.advDoc : t.an)}</th><th style="width:38mm">${esc(t.sum)}</th><th style="width:30mm">${esc(t.target)}</th></tr></thead><tbody>${rows}</tbody></table>
    ${memoLines.length ? `<div class="note">${esc(t.creditApplied)}: ${memoLines.map(l => `${esc(t.debit)} ${esc(l.debit)} — ${esc(t.credit)} ${esc(l.credit)}: ${esc(money(W, l.amount))} (${esc(anCode(l, doc))})`).join('; ')}</div>` : ''}
    ${partyLbl && tx.party ? fld(partyLbl, esc(tx.party)) : ''}
    ${pupil ? fld(t.pupil, esc(pupil)) : ''}
    ${shd ? fld(t.decision, `<b>${esc(liable ? t.decEmp : t.decOff)}</b>`) : ''}
    ${fld(t.basis, esc(tx.basis))}
    ${fld(t.amount, `<b>${esc(money(W, doc.amount))}</b> — ${esc(W.sumWords(doc.amount, lang))}`)}
    ${comm.length ? `<p><b>${esc(t.commission)}:</b> ${comm.map(m => esc([m.title, m.name].filter(Boolean).join(' — '))).join('; ')}</p>` : ''}
    ${tx.attachment ? fld(t.attach, esc(tx.attachment)) : ''}
    ${doc.note ? fld(t.note, esc(doc.note)) : ''}
    ${adv && snap.openBefore != null && snap.openAfter != null ? `<p>${esc(t.advBal(money(W, snap.openBefore), money(W, snap.openAfter)))}</p>` : ''}
    ${adv && num(snap.overspend) > 0 ? `<p><b>${esc(t.advOver(money(W, snap.overspend)))}</b></p>` : ''}
    ${adv && doc.approvedBy ? `<p class="small">${esc(t.advWho(nameOf(ctx, doc.requestedBy) || '—', nameOf(ctx, doc.approvedBy) || '—'))}</p>` : ''}
    ${voidInfo(doc, ctx, t)}
    <div class="two" style="display:flex;gap:8mm">${sig(head.title, head.name)}${sig(chief.title, chief.name)}</div>
    ${ofs ? sig(t.acquainted, tx.party) : adv ? sig(t.accPerson, tx.party) : liable ? sig(t.acqLiable, tx.party) : ''}
    ${comm.map(m => sig(m.title || t.member, m.name)).join('')}
    ${footer(doc, ctx, t)}</div>`;
}

export function docHtml(doc, ctx, W) {
  ctx = ctx || {}; doc = doc || {};
  const lang = langOf(ctx), t = T[lang];
  const body = doc.form === 'KO1' ? ko1Html(doc, ctx, W, t, lang) : doc.form === 'KO2' ? ko2Html(doc, ctx, W, t, lang) : actHtml(doc, ctx, W, t, lang);
  return page(`${doc.form === 'KO1' ? t.ko1 : doc.form === 'KO2' ? t.ko2 : (t.actTitle[doc.op] || t.act)} ${t.no} ${docNo(doc, t)}`, t, body);
}

// ---------------------------------------------------------------- KO-4: kassa kitobi varag'i + kassir hisoboti
// Varaqdagi qatorlar soni — serverdagi bilan AYNAN bir xil qoida (kassa_day_close): 10…60, standart 30.
// ---------------------------------------------------------------- KO-3: kirim va chiqim kassa hujjatlari jurnali (F1.22)
//   j — kassa_journal() javobi. Ikki tomonlama jadval: chapda kirim, o'ngda chiqim orderlari (sana, raqam, summa, izoh) — har biri
//   o'z tartibida; bekor qilingan order raqami bilan qoladi (summa chizilgan, izohda sabab). Pastda jamlar va qoldiqlar.
// Qayta ishga tushirish farqi (ishga-tushirish §9, ui-5): kassa to'xtatilib qayta ishga tushirilgan davrda texnik «Д-» dalolatnoma
//   (kassa kitobidan tashqari) — boshi + kirim − chiqim + farq = oxiri. Farq 0 bo'lsa qator chiqmaydi.
const adjHtml = (W, t, v) => num(v) ? ` · ${esc(t.ko3Adj)}: <b>${num(v) > 0 ? '+' : ''}${esc(money(W, v))}</b>` : '';
export function journalHtml(j, ctx, W) {
  ctx = ctx || {}; j = j || {};
  const lang = langOf(ctx), t = T[lang], o = ctx.org || {}, tt = j.totals || {};
  const docs = (j.docs || []).filter(x => x.form === 'KO1' || x.form === 'KO2');
  const ins = docs.filter(x => x.form === 'KO1'), outs = docs.filter(x => x.form === 'KO2');
  const n = Math.max(ins.length, outs.length, 1);
  const cell = (x, sep) => {
    const s = sep ? ' sep' : '';
    if (!x) return `<td class="c${s}"></td><td class="c"></td><td class="r"></td><td class="jn"></td>`;
    const v = x.status === 'void', note = v ? `${t.mVoid.toLowerCase()}${x.voidReason ? ': ' + x.voidReason : ''}` : texts(x, t).party;
    return `<td class="c${s}">${esc(dmy(x.businessDay))}</td><td class="c">${esc(String(x.no || ''))}</td><td class="r">${v ? `<s>${esc(money(W, x.amount))}</s>` : esc(money(W, x.amount))}</td><td class="jn">${esc(note)}</td>`;
  };
  const rows = Array.from({ length: n }, (_, i) => `<tr>${cell(ins[i], false)}${cell(outs[i], true)}</tr>`).join('');
  const cols = t.ko3Cols;
  const head = `<thead><tr><th colspan="4">${esc(t.ko3In)}</th><th colspan="4" class="sep">${esc(t.ko3Out)}</th></tr>
    <tr><th style="width:17mm">${esc(cols[0])}</th><th style="width:11mm">${esc(cols[1])}</th><th style="width:24mm">${esc(cols[2])}</th><th>${esc(cols[3])}</th>
        <th class="sep" style="width:17mm">${esc(cols[0])}</th><th style="width:11mm">${esc(cols[1])}</th><th style="width:24mm">${esc(cols[2])}</th><th>${esc(cols[3])}</th></tr></thead>`;
  const foot = `<tr><td colspan="2" class="b">${esc(t.ko3Tot)}</td><td class="r b">${esc(money(W, tt.in))}</td><td></td>
    <td colspan="2" class="b sep">${esc(t.ko3Tot)}</td><td class="r b">${esc(money(W, tt.out))}</td><td></td></tr>`;
  const per = t.ko3Per(dmy(j.from), dmy(j.to));
  const marks = marksOf(null, Object.assign({}, ctx, { isTest: ctx.isTest || !!(j.desk && j.desk.isTest) }), t);
  const chief = pickSign(ctx, 2, null, t.chief);
  const body = `<div class="pg jr">
    <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="note" style="text-align:right">${esc(t.ko3Form)}</div>
    <div class="ttl">${esc(t.ko3)}</div><div class="dt">${esc(per)}${j.desk && j.desk.name ? ' · ' + esc(j.desk.name) : ''}</div>
    <table class="t">${head}<tbody>${rows}${foot}</tbody></table>
    <div class="sumj"><div>${esc(t.ko3Open)}: <b>${esc(money(W, j.opening))}</b>${adjHtml(W, t, j.restartAdj)} · ${esc(t.ko3Close)}: <b>${esc(money(W, j.closing))}</b></div>
      <div>${esc(t.ko3Docs(num(tt.nIn), num(tt.nOut), num(tt.voids)))} · ${esc(t.ko3Nos(tt.firstKo1, tt.lastKo1, tt.firstKo2, tt.lastKo2))}</div></div>
    ${j.balanced === false ? `<div class="warnj">${esc(t.ko3Bad)}</div>` : ''}
    ${sig(t.chief, chief.name)}${sig(t.cashier, '')}
    ${footer({ id: `${(j.desk && j.desk.id) || ''} ${iso(j.from)}…${iso(j.to)}` }, ctx, t)}</div>`;
  return page(`${t.ko3} ${per}`, t, body);
}

// XLSX katakchalari (SheetJS aoa_to_sheet): sana — Excel sanasi (kk.oo.yyyy; nuqta — matn belgisi: Excel, LibreOffice, SheetJS),
//   summa — son (ustunlar bo'yicha qo'shiladi).
const xlDate = d => { const s = iso(d); if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return ''; return { t: 'n', v: Math.round((Date.UTC(+s.slice(0, 4), +s.slice(5, 7) - 1, +s.slice(8, 10)) - Date.UTC(1899, 11, 30)) / 864e5), z: 'dd\\.mm\\.yyyy' }; };
const xlMoney = v => ({ t: 'n', v: Math.round(num(v) * 100) / 100, z: '#,##0.00' });
const xlOrgName = (o, ru) => (ru && o.nameRu) ? o.nameRu : (o.nameUz || o.nameRu || '');
const FD28_NOTE = { ru: 'Обезличенная копия (FD-28): физические лица — по ID, основание и причина аннулирования их документов не выводятся; полная копия — у директора',
  uz: 'Ismsiz nusxa (FD-28): jismoniy shaxslar ID bilan, ular hujjatlarining asosi va bekor qilish sababi chiqmaydi; to‘liq nusxa — Direktorda' };

// KO-3 XLSX varag'i (SheetJS aoa_to_sheet uchun): xronologik ro'yxat — bitta qator = bitta order. j — kassa_journal_export() javobi:
//   masked (Moliya menejeri, buxgalter — FD-28) bo'lsa tomon ID bilan, ismsiz (yuridik shaxs nomi qoladi; jismoniy shaxs hujjatining
//   asosi va bekor qilish sababini server bermaydi). Ichki hujjat: o'zbek lotin
//   (chop etish tili rus bo'lsa — ruscha). Sana — Excel sanasi (kk.oo.yyyy), summalar — son (ustunlar bo'yicha qo'shiladi).
export function journalSheet(j, ctx) {
  ctx = ctx || {}; j = j || {};
  const ru = langOf(ctx) === 'ru', t = T[ru ? 'ru' : 'uz-latn'], o = ctx.org || {}, tt = j.totals || {};
  const rules = {}; (ctx.rules || []).forEach(x => { if (x && x.op) rules[x.op] = x; });
  const opName = op => { const x = rules[op]; return x ? ((ru && x.nameRu) || x.nameUz || op) : (op || ''); };
  const masked = !!j.masked;
  const LBL = ru ? { student: 'учащийся', employee: 'сотрудник', counterparty: 'контрагент', founder: 'учредитель', bank: 'банк', other: 'прочее лицо' }
                 : { student: 'o‘quvchi', employee: 'xodim', counterparty: 'kontragent', founder: 'ta’sischi', bank: 'bank', other: 'boshqa shaxs' };
  const party = x => !masked ? texts(x, t).party : x.partyKept ? (x.partyName || '') : [LBL[x.partyType] || '', x.partyId || ''].filter(Boolean).join(' ');
  const basis = x => masked ? (x.basis || '') : texts(x, t).basis;
  const serial = xlDate, money2 = xlMoney;
  const H = ru ? ['Дата', 'Документ', '№', 'Операция', 'От кого / кому', 'Основание', 'Приход, сум', 'Расход, сум', 'Состояние', 'Фискальный чек №']
               : ['Sana', 'Hujjat', '№', 'Operatsiya', 'Kimdan / kimga', 'Asos', 'Kirim, so‘m', 'Chiqim, so‘m', 'Holat', 'Fiskal chek №'];
  const rows = [[xlOrgName(o, ru)], [t.ko3 + ' (' + t.ko3Form + ')'], [t.ko3Per(dmy(j.from), dmy(j.to)) + (j.desk && j.desk.name ? ' · ' + j.desk.name : '')],
    masked ? [ru ? FD28_NOTE.ru : FD28_NOTE.uz] : [], H];
  (j.docs || []).filter(x => x.form === 'KO1' || x.form === 'KO2').forEach(x => {
    const v = x.status === 'void', isIn = x.form === 'KO1';
    rows.push([serial(x.businessDay), (ru ? (isIn ? 'ПКО' : 'РКО') : (isIn ? 'Kirim orderi' : 'Chiqim orderi')), num(x.no), opName(x.op), party(x), basis(x),
      isIn && !v ? money2(x.amount) : '', !isIn && !v ? money2(x.amount) : '',
      v ? (ru ? 'аннулирован' : 'bekor qilingan') + (x.voidReason ? ': ' + x.voidReason : '') + ` (${String(Math.round(num(x.amount) * 100) / 100).replace(/\B(?=(\d{3})+(?!\d))/g, ' ')})` : (ru ? 'проведён' : 'o‘tkazilgan'), x.fiscalNo || '']);
  });
  rows.push([]);
  rows.push(['', '', '', '', '', t.ko3Tot, money2(tt.in), money2(tt.out)]);
  rows.push(['', '', '', '', '', t.ko3Open, money2(j.opening)]);
  if (num(j.restartAdj)) rows.push(['', '', '', '', '', t.ko3Adj, money2(j.restartAdj)]);
  rows.push(['', '', '', '', '', t.ko3Close, money2(j.closing)]);
  if (j.balanced === false) rows.push([t.ko3Bad]);
  return { name: 'KO-3', rows, cols: [{ wch: 11 }, { wch: 14 }, { wch: 6 }, { wch: 26 }, { wch: 30 }, { wch: 36 }, { wch: 15 }, { wch: 15 }, { wch: 26 }, { wch: 16 }] };
}

// ---------------------------------------------------------------- RP-08: oylik statiya matritsasi (kassa) (F1.22)
//   m — kassa_matrix() javobi: qator — (shakl, statiya), byDay — oy kunlari bo'yicha summa. Chop etish — haftalar bo'yicha
//   (1–7, 8–14, …) va jami (A4 ga sig'adi); XLSX — kunlar bo'yicha (matrixSheet). Ichki o'tkazma (bank) belgilanadi.
const mxWeeks = n => { const w = []; for (let a = 1; a <= n; a += 7) w.push([a, Math.min(a + 6, n)]); return w; };
const mxSum = (arr, a, b) => { let s = 0; for (let i = a - 1; i < b; i++) s += num(arr && arr[i]); return Math.round(s * 100) / 100; };
const mxPerOf = (m, t) => { const s = String(m.month || ''); return /^\d{4}-\d{2}$/.test(s) ? t.mxPer(s.slice(0, 4), +s.slice(5, 7) - 1) : s; };
const mxName = (x, t, lang) => ((lang === 'ru' && x.nameRu) ? x.nameRu : (x.nameUz || '')) || x.articleId || t.mxNoArt;
export function matrixHtml(m, ctx, W) {
  ctx = ctx || {}; m = m || {};
  const lang = langOf(ctx), t = T[lang], o = ctx.org || {}, rows = m.rows || [], n = num(m.nDays);
  const wk = mxWeeks(n), span = wk.length + 3;
  const cellsW = arr => wk.map(([a, b]) => { const v = mxSum(arr, a, b); return `<td class="r">${v ? esc(money(W, v)) : ''}</td>`; }).join('');
  const sec = (form, title, totLabel, dayArr, tot) => {
    const rs = rows.filter(x => x.form === form);
    return `<tr class="sh"><td colspan="${span}">${esc(title)}</td></tr>`
      + (rs.length ? rs.map(x => `<tr><td class="c">${esc(x.articleId || '')}</td><td class="an">${esc(mxName(x, t, lang))}${x.transfer ? ` (${esc(t.mxTr)})` : ''}</td>${cellsW(x.byDay)}<td class="r b">${esc(money(W, x.total))}</td></tr>`).join('')
                   : `<tr><td colspan="${span}" class="c">–</td></tr>`)
      + `<tr class="tot"><td></td><td>${esc(totLabel)}</td>${cellsW(dayArr)}<td class="r">${esc(money(W, tot))}</td></tr>`;
  };
  const head = `<thead><tr><th rowspan="2" style="width:13mm">${esc(t.mxCode)}</th><th rowspan="2">${esc(t.mxArt)}</th><th colspan="${wk.length}">${esc(t.mxDays)}</th><th rowspan="2" style="width:24mm">${esc(t.total)}</th></tr>
    <tr>${wk.map(([a, b]) => `<th style="width:21mm">${a}–${b}</th>`).join('')}</tr></thead>`;
  const bal = `<tr class="tot"><td></td><td>${esc(t.mxBalEnd)}</td>${wk.map(([, b]) => `<td class="r">${esc(money(W, (m.dayBal || [])[b - 1]))}</td>`).join('')}<td class="r">${esc(money(W, m.closing))}</td></tr>`;
  const per = mxPerOf(m, t);
  const marks = marksOf(null, Object.assign({}, ctx, { isTest: ctx.isTest || !!(m.desk && m.desk.isTest) }), t);
  const chief = pickSign(ctx, 2, null, t.chief);
  const exIn = num(m.in) - num(m.transferIn), exOut = num(m.out) - num(m.transferOut);
  const body = `<div class="pg jr mx">
    <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="ttl">${esc(t.mx)}</div><div class="dt">${esc(per)}${m.desk && m.desk.name ? ' · ' + esc(m.desk.name) : ''}</div>
    ${rows.length ? `<table class="t">${head}<tbody>${sec('KO1', t.mxIn, t.mxInTot, m.dayIn, m.in)}${sec('KO2', t.mxOut, t.mxOutTot, m.dayOut, m.out)}${bal}</tbody></table>`
                  : `<div class="note" style="margin-top:4mm">${esc(t.mxEmpty)}</div>`}
    <div class="sumj"><div>${esc(t.mxOpen)}: <b>${esc(money(W, m.opening))}</b> · ${esc(t.mxInTot)}: <b>${esc(money(W, m.in))}</b> · ${esc(t.mxOutTot)}: <b>${esc(money(W, m.out))}</b>${adjHtml(W, t, m.restartAdj)} · ${esc(t.mxClose)}: <b>${esc(money(W, m.closing))}</b></div>
      <div>${esc(t.mxExTr(money(W, exIn), money(W, exOut)))}</div></div>
    ${m.balanced === false ? `<div class="warnj">${esc(t.ko3Bad)}</div>` : ''}
    <div class="src">${esc(t.mxSrc)}</div>
    ${sig(t.mxMade + ': ' + t.accountant.toLowerCase(), '')}${sig(t.chief, chief.name)}
    ${footer({ id: `${(m.desk && m.desk.id) || ''} ${m.month || ''}` }, ctx, t)}</div>`;
  return page(`${t.mx} ${per}`, t, body);
}
// RP-08 XLSX varag'i: kunlar bo'yicha (1 … 28–31) va jami; kun oxiri qoldig'i — faqat kassa kuni bo'lgan sanalarda.
export function matrixSheet(m, ctx) {
  ctx = ctx || {}; m = m || {};
  const ru = langOf(ctx) === 'ru', lang = ru ? 'ru' : 'uz-latn', t = T[lang], o = ctx.org || {}, n = num(m.nDays), rows = m.rows || [];
  const cell = v => num(v) ? xlMoney(v) : '';
  const days = Array.from({ length: n }, (_, i) => i + 1);
  const out = [[xlOrgName(o, ru)], [t.mx], [mxPerOf(m, t) + (m.desk && m.desk.name ? ' · ' + m.desk.name : '')], [], [t.mxCode, t.mxArt, ...days.map(String), t.total]];
  const sec = (form, title, totLabel, dayArr, tot) => {
    out.push(['', title]);
    rows.filter(x => x.form === form).forEach(x => out.push([x.articleId || '', mxName(x, t, lang) + (x.transfer ? ` (${t.mxTr})` : ''), ...days.map(d => cell((x.byDay || [])[d - 1])), xlMoney(x.total)]));
    out.push(['', totLabel, ...days.map(d => cell((dayArr || [])[d - 1])), xlMoney(tot)]);
  };
  sec('KO1', t.mxIn, t.mxInTot, m.dayIn, m.in);
  sec('KO2', t.mxOut, t.mxOutTot, m.dayOut, m.out);
  const has = new Set((m.days || []).map(x => iso(x.day)));
  out.push(['', t.closeBal, ...days.map(d => has.has(`${m.month}-${String(d).padStart(2, '0')}`) ? xlMoney((m.dayBal || [])[d - 1]) : ''), xlMoney(m.closing)]);
  out.push([]);
  out.push(['', t.mxOpen, xlMoney(m.opening)]);
  if (num(m.restartAdj)) out.push(['', t.ko3Adj, xlMoney(m.restartAdj)]);
  out.push(['', t.mxClose, xlMoney(m.closing)]);
  out.push(['', `${t.mxInTot} — ${t.mxTr}`, xlMoney(m.transferIn)]);
  out.push(['', `${t.mxOutTot} — ${t.mxTr}`, xlMoney(m.transferOut)]);
  if (m.balanced === false) out.push([t.ko3Bad]);
  return { name: ru ? 'E2 Статьи' : 'E2 Statiyalar', rows: out, cols: [{ wch: 8 }, { wch: 42 }, ...days.map(() => ({ wch: 12 })), { wch: 15 }] };
}
// Oylik kassa to'plami (E3): kassa kunlari — KO-4 jamlari, sanash va farq (kunni yopishdagi va smena topshirishdagi — acc-6), holat,
//   Z-hisobot solishtiruvi.
export function daysSheet(p, ctx) {
  ctx = ctx || {}; p = p || {};
  const ru = langOf(ctx) === 'ru', t = T[ru ? 'ru' : 'uz-latn'], o = ctx.org || {}, days = p.days || [];
  const ST = ru ? { open: 'открыт', closed: 'закрыт', verified: 'проверен' } : { open: 'ochiq', closed: 'yopilgan', verified: 'tekshirilgan' };
  const H = ru ? ['Дата', 'Состояние', 'Остаток на начало', 'Приход', 'Расход', 'Остаток на конец', 'Пересчитано', 'Разница', 'Разница при приёме-передаче смены', 'Документов', 'Аннулировано', 'Переоткрыт', 'Z-отчёт №', 'Z: наличные', 'Z: карты', 'Z: сверка']
               : ['Sana', 'Holat', 'Kun boshi', 'Kirim', 'Chiqim', 'Kun oxiri', 'Sanalgan', 'Farq', 'Smena topshirishdagi farq', 'Hujjatlar', 'Bekor qilingan', 'Qayta ochilgan', 'Z-hisobot №', 'Z: naqd', 'Z: karta', 'Z: solishtirish'];
  const n2 = v => String(Math.round(num(v) * 100) / 100).replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
  const zState = z => !z ? '' : z.off ? (ru ? 'не проверялся (проверка временно отключена)' : 'tekshirilmagan (tekshiruv vaqtincha o‘chirilgan)') : z.missing ? (ru ? 'нет: ' : 'yo‘q: ') + (z.reason || '')
    : !z.recorded ? (z.needed ? (ru ? 'не введён' : 'kiritilmagan') : '')
    : z.ok === true ? (ru ? 'совпадает' : 'mos') : z.ok === false ? (ru ? `расхождение: наличные ${n2(z.diffCash)}, карты ${n2(z.diffCard)}` : `farq: naqd ${n2(z.diffCash)}, karta ${n2(z.diffCard)}`) : '';
  const rows = [[xlOrgName(o, ru)], [ru ? 'КАССОВЫЕ ДНИ (итоги КО-4, пересчёт, Z-отчёт)' : 'KASSA KUNLARI (KO-4 jamlari, sanash, Z-hisobot)'],
    [mxPerOf(p, t) + (p.desk && p.desk.name ? ' · ' + p.desk.name : '')], [], H];
  days.forEach(d => { const z = d.z || null;
    rows.push([xlDate(d.day), ST[d.status] || d.status || '', xlMoney(d.opening), xlMoney(d.receipts), xlMoney(d.payouts), xlMoney(d.closing),
      d.counted == null ? '' : xlMoney(d.counted), d.diff == null ? '' : xlMoney(d.diff), num(d.handoverDiff) ? xlMoney(d.handoverDiff) : '', num(d.docs), num(d.voids), num(d.reopens),
      (z && z.no) || '', z && z.cash != null ? xlMoney(z.cash) : '', z && z.card != null ? xlMoney(z.card) : '', zState(z)]); });
  rows.push([]);
  rows.push([t.total, '', '', xlMoney(days.reduce((s, d) => s + num(d.receipts), 0)), xlMoney(days.reduce((s, d) => s + num(d.payouts), 0)), '', '',
    xlMoney(days.reduce((s, d) => s + num(d.diff), 0)), xlMoney(days.reduce((s, d) => s + num(d.handoverDiff), 0)), days.reduce((s, d) => s + num(d.docs), 0), days.reduce((s, d) => s + num(d.voids), 0)]);
  return { name: ru ? 'E3 Кассовые дни' : 'E3 Kassa kunlari', rows, cols: [{ wch: 11 }, { wch: 13 }, ...Array.from({ length: 6 }, () => ({ wch: 15 })), { wch: 16 }, { wch: 10 }, { wch: 10 }, { wch: 10 }, { wch: 12 }, { wch: 14 }, { wch: 14 }, { wch: 34 }] };
}
// Oylik kassa to'plami (E4): hisobdor shaxslar bilan hisob-kitob (4230) — oy boshi, berildi, qaytdi, avans hisoboti, oy oxiri.
//   2-ro'yxatga — tabel kodi bilan, ismsiz (FD-28); Direktorga — ism bilan.
export function advSheet(p, ctx) {
  ctx = ctx || {}; p = p || {};
  const ru = langOf(ctx) === 'ru', t = T[ru ? 'ru' : 'uz-latn'], o = ctx.org || {}, a = p.advances || [], masked = !!p.masked;
  const H = (ru ? ['Сотрудник (табельный №)', 'ФИО', 'Остаток на начало месяца', 'Выдано под отчёт', 'Возвращено в кассу', 'Авансовые отчёты', 'Остаток на конец месяца']
                : ['Xodim (tabel kodi)', 'F.I.Sh.', 'Oy boshiga qoldiq', 'Berildi (avans)', 'Qaytdi (qaytim)', 'Avans hisobotlari', 'Oy oxiriga qoldiq']).filter((_, i) => i !== 1 || !masked);
  const rows = [[xlOrgName(o, ru)], [ru ? 'РАСЧЁТЫ С ПОДОТЧЁТНЫМИ ЛИЦАМИ (4230)' : 'HISOBDOR SHAXSLAR BILAN HISOB-KITOB (4230)'],
    [mxPerOf(p, t) + (p.desk && p.desk.name ? ' · ' + p.desk.name : '')],
    masked ? [ru ? 'Обезличенная копия (FD-28): сотрудники — по табельному номеру; полная копия — у директора' : 'Ismsiz nusxa (FD-28): xodimlar tabel kodi bilan; to‘liq nusxa — Direktorda'] : [], H];
  const sum = k => xlMoney(a.reduce((s, x) => s + num(x[k]), 0));
  a.forEach(x => rows.push([x.code || '', ...(masked ? [] : [x.partyName || '']), xlMoney(x.opening), xlMoney(x.issued), xlMoney(x.returned), xlMoney(x.reported), xlMoney(x.closing)]));
  if (!a.length) rows.push([ru ? 'Нет движения и остатков' : 'Harakat va qoldiq yo‘q']);
  rows.push([]);
  rows.push([t.total, ...(masked ? [] : ['']), sum('opening'), sum('issued'), sum('returned'), sum('reported'), sum('closing')]);
  // manfiy oy oxiri qoldig'i — xato yozuv izi (qaytim yoki hisobot berilgan avansdan ko'p): yashirilmaydi, alohida belgilanadi
  const neg = a.filter(x => num(x.closing) < 0).map(x => x.code || '—');
  if (neg.length) rows.push([], [(ru ? 'Внимание: отрицательный остаток на конец месяца (возврат или авансовый отчёт больше выданного аванса) — проверьте: '
                                     : 'Diqqat: oy oxiriga manfiy qoldiq (qaytim yoki avans hisoboti berilgan avansdan ko‘p) — tekshiring: ') + neg.join(', ')]);
  return { name: ru ? 'E4 Подотчётные' : 'E4 Hisobdorlar', rows, cols: [{ wch: 20 }, ...(masked ? [] : [{ wch: 30 }]), ...Array.from({ length: 5 }, () => ({ wch: 17 }))] };
}
// Ismsiz nusxa izohi (FD-28) — E4–E7 varaqlarida bir xil
const maskNote = ru => [ru ? 'Обезличенная копия (FD-28): сотрудники — по табельному номеру, ученики — по ID; полная копия — у директора'
                           : 'Ismsiz nusxa (FD-28): xodimlar tabel kodi, o‘quvchilar ID bilan; to‘liq nusxa — Direktorda'];
const sumOf = (a, k) => a.reduce((s, x) => s + num(x[k]), 0);
// Oylik to'plam (E5; Sh-8 B20, F2.16): o'zaro hisob — xodimning ish haqidan farzandining o'quv to'lovi («ЎҲ-» dalolatnomalari, shu oy sanasi
//   bilan). O'z farzandining o'qishi uchun ish haqidan to'langan summa daromad solig'idan ozod (buxgalter, 2026-11-26): ro'yxat va xodim
//   bo'yicha jami — imtiyozni hisobga olish uchun. Jami = shu oydagi o'zaro hisob dalolatnomalari.
export function offsetSheet(p, ctx) {
  ctx = ctx || {}; p = p || {};
  const ru = langOf(ctx) === 'ru', t = T[ru ? 'ru' : 'uz-latn'], o = ctx.org || {}, a = p.offsets || [], masked = !!p.masked;
  const pre = t.pre.OFS + '-';
  const H = (ru ? ['Дата', 'Акт №', 'Месяц зарплаты', 'Сотрудник (табельный №)', 'ФИО сотрудника', 'Ученик (ID)', 'ФИО ученика', 'Сумма']
                : ['Sana', 'Dalolatnoma №', 'Ish haqi oyi', 'Xodim (tabel kodi)', 'Xodim F.I.Sh.', 'O‘quvchi (ID)', 'O‘quvchi F.I.Sh.', 'Summa'])
    .filter((_, i) => !masked || (i !== 4 && i !== 6));
  const rows = [[xlOrgName(o, ru)], [ru ? 'ВЗАИМОЗАЧЁТ: ОПЛАТА ОБУЧЕНИЯ РЕБЁНКА СОТРУДНИКА ИЗ ЗАРПЛАТЫ' : 'O‘ZARO HISOB: XODIM FARZANDINING O‘QISHI UCHUN ISH HAQIDAN TO‘LOV'],
    [mxPerOf(p, t)], masked ? maskNote(ru) : [], H];
  a.forEach(x => rows.push([xlDate(x.day), x.no ? pre + x.no : '', x.month || '', x.code || '', ...(masked ? [] : [x.partyName || '']),
    x.studentId || '', ...(masked ? [] : [x.studentName || '']), xlMoney(x.amount)]));
  if (!a.length) rows.push([ru ? 'Взаимозачётов за месяц нет' : 'Shu oyda o‘zaro hisob yo‘q']);
  rows.push([]);
  rows.push([t.total, ...Array.from({ length: H.length - 2 }, () => ''), xlMoney(sumOf(a, 'amount'))]);
  if (a.length) {   // xodim bo'yicha jami — imtiyoz xodim kesimida hisobga olinadi
    const by = new Map();
    a.forEach(x => { const k = x.code || '—', g = by.get(k) || { code: k, name: x.partyName || '', n: 0, sum: 0 }; g.n++; g.sum += num(x.amount); by.set(k, g); });
    rows.push([], [ru ? 'Итого по сотрудникам' : 'Xodim bo‘yicha jami'],
      ru ? ['Сотрудник (табельный №)', ...(masked ? [] : ['ФИО сотрудника']), 'Актов', 'Сумма'] : ['Xodim (tabel kodi)', ...(masked ? [] : ['Xodim F.I.Sh.']), 'Dalolatnomalar', 'Summa']);
    [...by.values()].sort((x, y) => String(x.code).localeCompare(String(y.code))).forEach(g => rows.push([g.code, ...(masked ? [] : [g.name]), g.n, xlMoney(g.sum)]));
  }
  rows.push([], [ru ? 'Оплата обучения собственного ребёнка из заработной платы освобождается от НДФЛ (бухгалтер, Ш-8 B20): учитывается по сотруднику и месяцу; основание — акт взаимозачёта, заявление сотрудника и решение директора.'
                    : 'O‘z farzandining o‘qishi uchun ish haqidan to‘langan summa daromad solig‘idan ozod (buxgalter, Sh-8 B20): xodim va oy bo‘yicha hisobga olinadi; asos — o‘zaro hisob dalolatnomasi, xodim arizasi va Direktor qarori.']);
  return { name: ru ? 'E5 Взаимозачёт' : 'E5 O‘zaro hisob', rows,
    cols: [{ wch: 11 }, { wch: 13 }, { wch: 12 }, { wch: 20 }, ...(masked ? [] : [{ wch: 28 }]), { wch: 14 }, ...(masked ? [] : [{ wch: 28 }]), { wch: 16 }] };
}
// Oylik to'plam (E6; Sh-8 B20, 2-qism): xodim farzandi chegirmasi (50 %) bilan shu oy hisob-fakturalari — asosiy narx, chegirma, hisoblangan.
//   Chegirma moddiy naf (SK 376-modda) hisoblanadimi va soliq bazasiga kiritiladimi — buxgalter xulosasi; tizim soliq hisoblamaydi.
const INV_ST = { uz: { pending: 'to‘lanmagan', partial: 'qisman to‘langan', paid: 'to‘langan' }, ru: { pending: 'не оплачен', partial: 'оплачен частично', paid: 'оплачен' } };
export function staffDiscSheet(p, ctx) {
  ctx = ctx || {}; p = p || {};
  const ru = langOf(ctx) === 'ru', t = T[ru ? 'ru' : 'uz-latn'], o = ctx.org || {}, a = p.staffDiscounts || [], masked = !!p.masked, st = INV_ST[ru ? 'ru' : 'uz'];
  const H = (ru ? ['Сотрудник (табельный №)', 'ФИО сотрудника', 'Ученик (ID)', 'ФИО ученика', 'Полная стоимость', 'Скидка', 'Начислено', 'Статус счёта']
                : ['Xodim (tabel kodi)', 'Xodim F.I.Sh.', 'O‘quvchi (ID)', 'O‘quvchi F.I.Sh.', 'Asosiy narx', 'Chegirma', 'Hisoblangan', 'Hisob holati'])
    .filter((_, i) => !masked || (i !== 1 && i !== 3));
  const rows = [[xlOrgName(o, ru)], [ru ? 'СКИДКА «РЕБЁНОК СОТРУДНИКА» (50 %)' : 'XODIM FARZANDI CHEGIRMASI (50 %)'], [mxPerOf(p, t)], masked ? maskNote(ru) : [], H];
  a.forEach(x => rows.push([x.employee || '—', ...(masked ? [] : [x.employeeName || '']), x.studentId || '', ...(masked ? [] : [x.studentName || '']),
    xlMoney(x.base), xlMoney(x.discount), xlMoney(x.amount), st[x.status] || x.status || '']));
  if (!a.length) rows.push([ru ? 'Счетов со скидкой «ребёнок сотрудника» за месяц нет' : 'Shu oyda xodim farzandi chegirmali hisob yo‘q']);
  rows.push([]);
  rows.push([t.total, ...Array.from({ length: H.length - 5 }, () => ''), xlMoney(sumOf(a, 'base')), xlMoney(sumOf(a, 'discount')), xlMoney(sumOf(a, 'amount'))]);
  const nolink = a.filter(x => !x.employee).length;
  if (nolink) rows.push([], [(ru ? 'Внимание: у счетов без табельного № связь «ребёнок сотрудника» не указана — проверьте карточку ученика: ' : 'Diqqat: tabel kodisiz hisoblarda «xodim farzandi» bog‘lanishi yo‘q — o‘quvchi kartasini tekshiring: ') + nolink]);
  rows.push([], [ru ? 'Является ли скидка материальной выгодой сотрудника (НК, ст. 376) и включается ли в налоговую базу — по заключению бухгалтера (Ш-8 B20, 2-я часть); система налог не рассчитывает.'
                    : 'Chegirma xodimning moddiy nafi (SK 376-modda) hisoblanadimi va soliq bazasiga kiritiladimi — buxgalter xulosasi bo‘yicha (Sh-8 B20, 2-qism); tizim soliq hisoblamaydi.']);
  return { name: ru ? 'E6 Скидка сотрудникам' : 'E6 Xodim farzandi', rows,
    cols: [{ wch: 20 }, ...(masked ? [] : [{ wch: 28 }]), { wch: 14 }, ...(masked ? [] : [{ wch: 28 }]), { wch: 16 }, { wch: 16 }, { wch: 16 }, { wch: 18 }] };
}
// Oylik to'plam (E7; Sh-8 B19): shu oy vedomosti va to'lovlari — buxgalter 1C dagi ish haqi fondi bilan solishtiradi (FD-44). To'landi —
//   maosh yozuvlari («paid»; avanslar «Avans» ustunida, vedomostda ayrilgan): naqd (kassa), karta, o'zaro hisob, boshqa. Qoldiq = to'lanadigan − to'langan.
const RUN_ST = { uz: { draft: 'qoralama', submitted: 'tasdiqqa yuborilgan', approved: 'tasdiqlangan', returned: 'qaytarilgan' },
                 ru: { draft: 'черновик', submitted: 'на утверждении', approved: 'утверждена', returned: 'возвращена' } };
export function payrollSheet(p, ctx) {
  ctx = ctx || {}; p = p || {};
  const ru = langOf(ctx) === 'ru', t = T[ru ? 'ru' : 'uz-latn'], o = ctx.org || {}, pr = p.payroll || null, masked = !!p.masked;
  const a = (pr && pr.lines) || [];
  const H = (ru ? ['Таб. №', 'Категория', 'ФИО', 'Начислено', 'Удержание', 'Замещение', 'Аванс', 'Остаток прошлых месяцев', 'К выплате',
                   'Выплачено: наличные', 'Выплачено: карта', 'Выплачено: взаимозачёт', 'Выплачено: прочее', 'Остаток к выплате']
                : ['Tabel kodi', 'Toifa', 'F.I.Sh.', 'Hisoblangan', 'Ushlanma', 'O‘rinbosarlik', 'Avans', 'Oldingi oylar qoldig‘i', 'To‘lanadigan',
                   'To‘landi: naqd', 'To‘landi: karta', 'To‘landi: o‘zaro hisob', 'To‘landi: boshqa', 'To‘lanmagan qoldiq'])
    .filter((_, i) => !masked || i !== 2);
  const typ = v => v === 'teacher' ? (ru ? 'учитель' : 'o‘qituvchi') : v === 'staff' ? (ru ? 'сотрудник' : 'xodim') : (v || '');
  const paid = x => num(x.paidCash) + num(x.paidCard) + num(x.paidOffset) + num(x.paidOther);
  const rows = [[xlOrgName(o, ru)], [ru ? 'ВЕДОМОСТЬ И ВЫПЛАТЫ ЗАРАБОТНОЙ ПЛАТЫ (сверка с фондом оплаты труда)' : 'ISH HAQI VEDOMOSTI VA TO‘LOVLAR (ish haqi fondi bilan solishtirish)'],
    [mxPerOf(p, t) + (pr ? ` · ${ru ? 'ведомость' : 'vedomost'}: ${RUN_ST[ru ? 'ru' : 'uz'][pr.status] || pr.status || ''}${pr.approvedAt && stamp(pr.approvedAt) ? ` (${stamp(pr.approvedAt).slice(0, 10)})` : ''}` : '')],
    masked ? maskNote(ru) : [], H];
  if (!pr) rows.push([ru ? 'Ведомость за этот месяц не составлена' : 'Shu oy vedomosti tuzilmagan']);
  a.forEach(x => rows.push([x.code || '', typ(x.type), ...(masked ? [] : [x.name || '']), xlMoney(x.gross), xlMoney(x.deduction), xlMoney(x.subBonus), xlMoney(x.advance),
    xlMoney(x.carryIn), xlMoney(x.payable), xlMoney(x.paidCash), xlMoney(x.paidCard), xlMoney(x.paidOffset), xlMoney(x.paidOther), xlMoney(num(x.payable) - paid(x))]));
  if (pr && !a.length) rows.push([ru ? 'В ведомости нет строк' : 'Vedomostda qator yo‘q']);
  rows.push([]);
  rows.push([t.total, '', ...(masked ? [] : ['']), xlMoney(sumOf(a, 'gross')), xlMoney(sumOf(a, 'deduction')), xlMoney(sumOf(a, 'subBonus')), xlMoney(sumOf(a, 'advance')),
    xlMoney(sumOf(a, 'carryIn')), xlMoney(sumOf(a, 'payable')), xlMoney(sumOf(a, 'paidCash')), xlMoney(sumOf(a, 'paidCard')), xlMoney(sumOf(a, 'paidOffset')),
    xlMoney(sumOf(a, 'paidOther')), xlMoney(a.reduce((s, x) => s + num(x.payable) - paid(x), 0))]);
  const over = a.filter(x => paid(x) > num(x.payable) + 0.5).map(x => x.code || '—');
  if (over.length) rows.push([], [(ru ? 'Внимание: выплачено больше суммы «к выплате» (переплата переходит в следующий месяц): ' : 'Diqqat: to‘langani «To‘lanadigan»dan ko‘p (ortiqchasi keyingi oyga o‘tadi): ') + over.join(', ')]);
  rows.push([], [ru ? 'Начислено — фонд оплаты труда по системе; бухгалтер сверяет с ФОТ в 1С и подтверждает письменно (Ш-8 B19, FD-44). Аванс — выданный за месяц (вычтен в ведомости).'
                    : 'Hisoblangan — tizimdagi ish haqi fondi; buxgalter 1C dagi fond bilan solishtirib, yozma tasdiqlaydi (Sh-8 B19, FD-44). Avans — shu oy berilgani (vedomostda ayrilgan).']);
  return { name: ru ? 'E7 Ведомость' : 'E7 Vedomost', rows,
    cols: [{ wch: 14 }, { wch: 12 }, ...(masked ? [] : [{ wch: 28 }]), ...Array.from({ length: 11 }, () => ({ wch: 15 }))] };
}
// Oylik to'plam (E8; F2.15, Sh-8 B1 — 1C ga yuklash): provodkalar — 1C «Загрузка данных из табличного документа» uchun: 1-qator —
//   ustun nomlari, keyin har provodka bir qator (sana — Excel sanasi, hisobvaraqlar — matn, summa — son); jamlar va izoh — bo'sh qatordan
//   keyin (yuklashda qatorlar oralig'i shu yergacha belgilanadi). Hujjatlar ASL holatda; qayta tasnif dalolatnomasi (QT) — alohida
//   tuzatish yozuvi (Dt yangi — Kt eski). Ismsiz nusxada (FD-28) shaxslar — kod bilan, tashkilot / yetkazib beruvchi nomi qoladi.
const PT_KIND = { uz: { student: 'o‘quvchi', employee: 'xodim', counterparty: 'kontragent', bank: 'bank', founder: 'ta’sischi', other: 'boshqa' },
                  ru: { student: 'ученик', employee: 'сотрудник', counterparty: 'контрагент', bank: 'банк', founder: 'учредитель', other: 'прочее' } };
export function postingsSheet(p, ctx) {
  ctx = ctx || {}; p = p || {};
  const ru = langOf(ctx) === 'ru', lang = ru ? 'ru' : 'uz-latn', t = T[lang], fx = FX[lang], a = p.postings || [], masked = !!p.masked, pk = PT_KIND[ru ? 'ru' : 'uz'];
  const H = ru ? ['Дата', 'Номер документа', 'Счёт Дт', 'Счёт Кт', 'Сумма', 'Статья', 'Вид субконто', 'Код субконто', masked ? 'Наименование (организации)' : 'Наименование', 'Содержание', 'ID документа']
               : ['Sana', 'Hujjat №', 'Dt hisobvaraq', 'Kt hisobvaraq', 'Summa', 'Statiya', 'Tomon turi', 'Tomon kodi', masked ? 'Nomi (tashkilotlar)' : 'Nomi', 'Mazmun', 'Hujjat ID'];
  const no = x => x.series === 'FIX' ? `${fx.pre}-${x.no}` : docNo(x, t);
  const what = x => x.op === 'fix'
    ? (ru ? `${fx.pre}-${x.no}: исправление ${docNo({ series: x.srcSeries, no: x.srcNo }, t)} от ${dmy(x.srcDay)}, статья ${x.fromArticle || '—'} → ${x.articleId || '—'}`
          : `${fx.pre}-${x.no}: ${docNo({ series: x.srcSeries, no: x.srcNo }, t)} (${dmy(x.srcDay)}) tuzatish, statiya ${x.fromArticle || '—'} → ${x.articleId || '—'}`)
    : (x.basis || '');
  const rows = [H];
  a.forEach(x => rows.push([xlDate(x.day), no(x), String(x.debit || ''), String(x.credit || ''), xlMoney(x.amount), x.articleId || '',
    pk[x.partyType] || x.partyType || '', x.code || '', x.partyName || '', what(x), x.docId || '']));
  if (!a.length) rows.push([ru ? 'Проводок за месяц нет' : 'Shu oyda provodka yo‘q']);
  rows.push([]);
  rows.push([t.total, '', '', '', xlMoney(a.reduce((s, x) => s + num(x.amount), 0))]);
  // kassa aylanmasi (KO-3 bilan solishtirish uchun) va hisobvaraqlar juftligi bo'yicha jamlar
  const cashIn = a.filter(x => x.debit === '5010').reduce((s, x) => s + num(x.amount), 0), cashOut = a.filter(x => x.credit === '5010').reduce((s, x) => s + num(x.amount), 0);
  rows.push([ru ? 'Дт 5010 (приход в кассу)' : 'Dt 5010 (kassaga kirim)', '', '', '', xlMoney(cashIn)], [ru ? 'Кт 5010 (расход из кассы)' : 'Kt 5010 (kassadan chiqim)', '', '', '', xlMoney(cashOut)]);
  const pairs = new Map();
  a.forEach(x => { const k = `${x.debit}|${x.credit}`; pairs.set(k, (pairs.get(k) || 0) + num(x.amount)); });
  if (pairs.size) {
    rows.push([], [ru ? 'Обороты по корреспонденции счетов' : 'Hisobvaraqlar korrespondensiyasi bo‘yicha aylanma'], ru ? ['Счёт Дт', 'Счёт Кт', 'Сумма'] : ['Dt', 'Kt', 'Summa']);
    [...pairs.entries()].sort((x, y) => x[0].localeCompare(y[0])).forEach(([k, v]) => { const [d, c] = k.split('|'); rows.push([d, c, xlMoney(v)]); });
  }
  rows.push([], [ru ? 'Документы — в исходном виде на дату документа; акты переклассификации (QT) — отдельной исправительной записью (Дт новый — Кт прежний счёт) на дату акта. Акты начальных остатков и перезапуска кассы не включены (начальные остатки вводятся в 1С отдельно).'
                    : 'Hujjatlar — asl holatda, hujjat sanasi bilan; qayta tasnif dalolatnomalari (QT) — alohida tuzatish yozuvi (Dt yangi — Kt eski hisobvaraq), dalolatnoma sanasi bilan. Boshlang‘ich qoldiq va kassani qayta ishga tushirish dalolatnomalari kiritilmagan (1C da boshlang‘ich qoldiq alohida kiritiladi).'],
    [ru ? '1С: «Загрузка данных из табличного документа» — строка 1 — заголовки; диапазон загрузки — до первой пустой строки.' : '1C: «Загрузка данных из табличного документа» — 1-qator — ustun nomlari; yuklash oralig‘i — birinchi bo‘sh qatorgacha.']);
  if (masked) rows.push([ru ? 'Обезличенная копия (FD-28): физические лица — по коду; полная копия — у директора' : 'Ismsiz nusxa (FD-28): jismoniy shaxslar kod bilan; to‘liq nusxa — Direktorda']);
  return { name: ru ? 'E8 Проводки' : 'E8 Provodkalar', rows,
    cols: [{ wch: 11 }, { wch: 12 }, { wch: 9 }, { wch: 9 }, { wch: 16 }, { wch: 9 }, { wch: 12 }, { wch: 16 }, { wch: 28 }, { wch: 50 }, { wch: 24 }] };
}
// Buxgalter uchun oylik kassa to'plami — bitta XLSX kitob: E1 KO-3, E2 statiyalar, E3 kassa kunlari, E4 hisobdorlar; Sh-8 (2026-11-26):
//   E5 o'zaro hisob, E6 xodim farzandi chegirmasi, E7 vedomost va to'lovlar (server 16-reliz va undan keyin — eski javobda bu varaqlar yo'q);
//   E8 provodkalar — 1C ga yuklash uchun (F2.15; server 17-reliz va undan keyin).
//   p — kassa_month_pack() javobi (2-ro'yxatga ismsiz, FD-28).
export function packSheets(p, ctx) {
  p = p || {}; const ru = langOf(ctx || {}) === 'ru';
  const out = [Object.assign(journalSheet(p.journal || {}, ctx), { name: ru ? 'E1 КО-3' : 'E1 KO-3' }), matrixSheet(p.matrix || {}, ctx), daysSheet(p, ctx), advSheet(p, ctx)];
  if (Array.isArray(p.offsets)) out.push(offsetSheet(p, ctx));
  if (Array.isArray(p.staffDiscounts) && !(p.desk && p.desk.isTest)) out.push(staffDiscSheet(p, ctx));
  if ('payroll' in p && !(p.desk && p.desk.isTest)) out.push(payrollSheet(p, ctx));
  if (Array.isArray(p.postings)) out.push(postingsSheet(p, ctx));   // F2.15 — server 17-reliz va undan keyin
  return out;
}

export function bookRows(v) { const n = parseInt(v, 10); return Math.min(Math.max(Number.isFinite(n) && n > 0 ? n : 30, 10), 60); }
// Smena topshirishdagi farqlar (acc-6): kun varag'idagi qabul qilingan topshirish sanashlari (book.counts, kind 'handover') — har biri farq
//   hujjati raqami bilan. KO-4 va RP-02 dagi «Farq» qatorida kunni yopishdagi farq yonida chiqadi.
function handoverDiffTxt(book, docs, W, t, short, surplus) {
  return (book.counts || []).filter(c => c && c.kind === 'handover' && num(c.diff) !== 0).map(c => {
    const dd = c.diffDocId ? (docs || []).find(x => x.id === c.diffDocId) : null;
    return `${num(c.diff) < 0 ? short : surplus} ${money(W, Math.abs(num(c.diff)))}${dd ? ' — ' + docNo(dd, t) : ''}`;
  }).join('; ');
}
// Kassir va tekshirgan ismi — amal paytidagi (sec-4: cashierName / closedByName / verifiedByName); eski javobda — ismlar ro'yxatidan.
const dayCashier = (d, ctx) => d.cashierName || nameOf(ctx, d.cashierUid) || d.closedByName || nameOf(ctx, d.closedBy);
const dayVerifier = (d, ctx) => d.verifiedBy ? (d.verifiedByName || nameOf(ctx, d.verifiedBy)) : '';
export function bookHtml(book, ctx, W) {
  ctx = ctx || {}; book = book || {};
  const lang = langOf(ctx), t = T[lang], o = ctx.org || {}, d = book.day || {};
  const docs = (book.docs || []).filter(x => x.form === 'KO1' || x.form === 'KO2');
  const closed = !!d.status && d.status !== 'open';
  const per = bookRows(closed && d.sheetRows ? d.sheetRows : (o.extra && o.extra.ko4Rows));
  const nSheets = Math.max(1, Math.ceil(docs.length / per));
  const receipts = closed ? num(d.receipts) : num(d.receiptsLive), payouts = closed ? num(d.payouts) : num(d.payoutsLive);
  const closing = closed ? num(d.closing) : num(d.balance);
  const date = W.fmtDateLong(iso(d.day), lang);
  const mark = Object.assign({}, ctx.mark || {}, closed ? {} : { draft: true });
  const marks = marksOf(null, Object.assign({}, ctx, { mark }), t);
  // qator balandligi: doimiy qismlar (sarlavha, jadval boshi, yakun, imzolar) ≈ 84 mm; qolgani (qatorlar + 4 xizmat qatori)ga
  const rh = Math.min(7, Math.floor(1950 / (per + 4)) / 10), fs = Math.min(9.5, Math.max(6, Math.floor(rh / 1.3 / 0.3528 * 2) / 2));
  const td = (cls, html) => `<td class="${cls}" style="height:${rh}mm;font-size:${fs}pt">${html}</td>`;
  const corr = x => [...new Set((x.lines || []).filter(l => l.cash !== false).map(l => x.form === 'KO1' ? l.credit : l.debit))].join(', ');
  const n1 = docs.filter(x => x.form === 'KO1').length, n2 = docs.filter(x => x.form === 'KO2').length;
  const diffDoc = d.diffDocId ? docs.find(x => x.id === d.diffDocId) : null;
  const closeTxt = num(d.diff) === 0 ? t.diffNone
    : `${num(d.diff) < 0 ? t.shortage : t.surplus} ${money(W, Math.abs(num(d.diff)))}${diffDoc ? ' — ' + docNo(diffDoc, t) : ''}`;
  const hoTxt = handoverDiffTxt(book, docs, W, t, t.shortage, t.surplus);   // acc-6: smena topshirishdagi farq — yopish farqi yonida
  const diffTxt = !closed ? '' : hoTxt ? `${t.cntKind.close}: ${closeTxt}; ${t.cntKind.handover}: ${hoTxt}` : closeTxt;
  const cashier = dayCashier(d, ctx), verifier = dayVerifier(d, ctx);
  const cw = W.countWords;
  const head = `<thead><tr><th style="width:21mm">${esc(t.cols[0])}</th><th>${esc(t.cols[1])}</th><th style="width:27mm">${esc(t.cols[2])}</th><th style="width:29mm">${esc(t.cols[3])}</th><th style="width:29mm">${esc(t.cols[4])}</th></tr>
    <tr class="nn"><th>1</th><th>2</th><th>3</th><th>4</th><th>5</th></tr></thead>`;
  let runIn = 0, runOut = 0;
  const sheetBodies = [];
  for (let i = 0; i < nSheets; i++) {
    const part = docs.slice(i * per, (i + 1) * per), rows = [];
    rows.push(i === 0
      ? `<tr>${td('', '')}${td('b', esc(t.openBal))}${td('c', 'X')}${td('r b', esc(money(W, d.opening)))}${td('c', 'X')}</tr>`
      : `<tr>${td('', '')}${td('b', esc(t.carried))}${td('c', 'X')}${td('r b', esc(money(W, runIn)))}${td('r b', esc(money(W, runOut)))}</tr>`);
    part.forEach(x => {
      const tx = texts(x, t), isVoid = x.status === 'void', isIn = x.form === 'KO1';
      if (!isVoid) { if (isIn) runIn += num(x.amount); else runOut += num(x.amount); }
      const nm = isVoid ? `<s>${esc(tx.party)}</s> — ${esc(t.mVoid.toLowerCase())}` : esc(tx.party);
      rows.push(`<tr>${td('c', esc(docNo(x, t)))}${td('', nm)}${td('c', isVoid ? 'X' : esc(corr(x)))}${td('r', isVoid ? (isIn ? 'X' : '') : (isIn ? esc(money(W, x.amount)) : ''))}${td('r', isVoid ? (isIn ? '' : 'X') : (isIn ? '' : esc(money(W, x.amount))))}</tr>`);
    });
    let tail = '';
    if (i === nSheets - 1) {
      rows.push(`<tr>${td('', '')}${td('b', esc(t.dayTotal))}${td('c', 'X')}${td('r b', esc(money(W, receipts)))}${td('r b', esc(money(W, payouts)))}</tr>`);
      rows.push(`<tr>${td('', '')}${td('b', esc(t.closeBal))}${td('c', 'X')}${td('r b', esc(money(W, closing)))}${td('c', 'X')}</tr>`);
      rows.push(`<tr>${td('', '')}${td('', esc(t.incl))}${td('c', 'X')}${td('r', '–')}${td('c', 'X')}</tr>`);
      tail = `${closed ? `<div class="sum"><div>${esc(t.counted)}: <b>${esc(money(W, d.counted))}</b> (${esc(W.sumWords(d.counted, lang))})</div>
          ${num(d.pendingSum) > 0 ? `<div>${esc(t.pending)}: ${esc(String(num(d.pendingCount)))} ${esc(t.pcs)}, ${esc(money(W, d.pendingSum))} (${esc(pendLine(pendParts(d), t, W))})</div>` : ''}
          <div>${esc(t.diff)}: <b>${esc(diffTxt)}</b></div></div>` : ''}
        ${sig(t.cashier, cashier)}
        <div class="vf">${esc(t.verify(n1, cw(n1, lang), n2, cw(n2, lang)))}</div>
        ${sig(t.accountant, verifier)}`;
    }
    sheetBodies.push({ rows: rows.join(''), tail });
  }
  const sheetNo = i => closed && d.sheetFrom ? String(num(d.sheetFrom) + i) : '—';
  const ftDoc = { id: (d.id || '') + (closed && d.hash ? ' · ' + String(d.hash).slice(0, 16) : '') };
  const pages = [t.copy1, t.copy2].map(cp => sheetBodies.map((sb, i) => `<div class="bk">
      <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
      <div class="cpy">${esc(cp)}</div>
      <div class="ktl"><span>${esc(t.kassaFor(date))}</span><span>${esc(t.sheet)} ${esc(sheetNo(i))}</span></div>
      <table>${head}<tbody>${sb.rows}</tbody></table>${sb.tail}
      ${footer(ftDoc, ctx, t)}</div>`).join('')).join('');
  return page(`${t.kassaFor(date)}`, t, pages);
}

// ---------------------------------------------------------------- sanash / topshirish-qabul dalolatnomasi
export function countHtml(count, book, ctx, W) {
  ctx = ctx || {}; count = count || {}; book = book || {};
  const lang = langOf(ctx), t = T[lang], o = ctx.org || {}, d = book.day || {};
  const docs = (book.docs || []).filter(x => (x.form === 'KO1' || x.form === 'KO2') && x.no);
  const tAt = Date.parse(count.at || ''), before = docs.filter(x => { const tp = Date.parse(x.postedAt || ''); return !(tAt > 0) || !(tp > 0) || tp <= tAt; });
  const last = f => { const xs = before.filter(x => x.form === f && x.id !== count.diffDocId).map(x => num(x.no)); return xs.length ? `${t.no} ${Math.max(...xs)}` : t.none; };
  const diff = num(count.diff), diffDoc = count.diffDocId ? docs.find(x => x.id === count.diffDocId) : null;
  const res = diff === 0 ? t.resNone : (diff < 0 ? t.resShort : t.resOver)(money(W, Math.abs(diff)), diffDoc ? `${t.no} ${diffDoc.no}` : `${t.no} —`);
  const comm = Array.isArray(count.commission) ? count.commission.filter(m => m && m.name) : [];
  const den = count.denoms && typeof count.denoms === 'object' ? Object.keys(count.denoms).map(k => [Number(k), num(count.denoms[k])]).filter(x => x[0] > 0 && x[1] > 0).sort((a, b) => b[0] - a[0]) : [];
  const marks = marksOf(null, ctx, t);
  const day = iso(count.day || d.day);
  // ui-8: sanash payti (haqiqiy vaqt, Toshkent) va kassa kuni alohida — kecha yopilmagan kun ertasi kuni sanab yopilsa ham dalolatnomadagi
  //   sana-vaqt haqiqiy; smena topshirishda (g6 qoldig'i) — topshiruvchi sanagan payt (cash_handovers."createdAt") va qabul payti ("acceptedAt")
  const hov = count.kind === 'handover' && count.handoverId ? (book.handovers || []).find(h => h && h.id === count.handoverId) : null;
  const times = (hov ? [[t.hoCounted, stamp(hov.createdAt)], [t.hoAccepted, stamp(hov.acceptedAt || count.at)]] : [[t.cntAt, stamp(count.at)]]).filter(x => x[1]);
  const pp = pendParts(count);
  // ismlar — sanash paytidagi (sec-4: count.names); kassa egasi va sanagan xodim alohida (sec-2): boshqa xodim sanagan bo'lsa — «Санади» qatori
  const cn = uid => (uid && count.names && count.names[uid]) || nameOf(ctx, uid);
  const fromName = cn(count.fromUid) || cn(count.byUid), toName = cn(count.toUid);
  const holderUid = count.kind === 'handover' ? count.fromUid : (count.cashierUid || d.cashierUid);
  const cashier = count.kind === 'handover' ? '' : (cn(holderUid) || cn(count.byUid));
  const counter = count.byUid && holderUid && count.byUid !== holderUid ? cn(count.byUid) : '';
  // F2.8 (INV-16): komissiya inventarizatsiyasi — oylik / yillik sanash (kunni yopishda) va moddiy javobgar shaxs almashganda (smena
  //   topshirishda): sarlavha va shakl kodi, sababi, moddiy javobgar shaxsning tilxati (sanashdan oldin), qat'iy hisobdagi blankalar,
  //   komissiya imzolari (birinchisi — rais), natija bo'yicha rahbar qarori qatori
  const isInv = count.kind === 'monthly' || count.kind === 'yearly' || (count.kind === 'handover' && !!count.molChange);
  const iv = t.inv || T['uz-latn'].inv, title = isInv ? iv.title : t.cntTitle;
  const bl = isInv && count.blanks && typeof count.blanks === 'object' ? count.blanks : null;
  return page(title, t, `<div class="pg act">
    <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    ${isInv ? `<div class="dt" style="text-align:right">${esc(iv.form)}</div>` : ''}
    <div class="ttl">${esc(title)}</div>
    <div class="dt">${esc(t.dayFor(W.fmtDateLong(day, lang)))}${isInv ? ' — ' + esc(iv.why[count.kind === 'handover' ? 'mol' : count.kind]) : (t.cntKind[count.kind] ? ' — ' + esc(t.cntKind[count.kind]) : '')}</div>
    ${times.length ? `<div class="dt">${times.map(x => esc(x[0] + ': ' + x[1])).join(' · ')}</div>` : ''}
    ${comm.length ? `<p><b>${esc(t.commission)}:</b> ${comm.map(m => esc([m.title, m.name].filter(Boolean).join(' — '))).join('; ')}</p>` : ''}
    ${isInv ? `<p>${esc(iv.receipt)}</p>${sig(iv.mol, count.kind === 'handover' ? fromName : cashier)}` : ''}
    ${count.kind === 'opening' ? '' : `<p>${esc(t.lastNos)}: ${esc(t.lastIn)} ${esc(last('KO1'))}, ${esc(t.lastOut)} ${esc(last('KO2'))}.</p>`}
    <table class="t"><tbody>
      <tr><td>${esc(t.expected)}</td><td class="r" style="width:45mm">${esc(money(W, count.expected))}</td></tr>
      <tr><td><b>${esc(t.counted)}</b></td><td class="r"><b>${esc(money(W, count.counted))}</b></td></tr>
      <tr><td>${esc(t.pendingSum)}${pp ? `<br><span class="note">${esc(pendLine(pp, t, W))}</span>` : ''}</td><td class="r">${esc(money(W, count.pendingSum))}</td></tr>
      <tr><td>${esc(t.diffFull)}</td><td class="r"><b>${diff === 0 ? '–' : (diff > 0 ? '+' : '−') + esc(money(W, Math.abs(diff)))}</b></td></tr>
    </tbody></table>
    <p>${esc(t.counted)} ${esc(t.words)}: ${esc(W.sumWords(count.counted, lang))}</p>
    ${den.length ? `<table class="t" style="width:110mm"><thead><tr><th>${esc(t.nominal)}</th><th>${esc(t.qty)}</th><th>${esc(t.sum)}</th></tr></thead><tbody>
      ${den.map(x => `<tr><td class="r">${esc(money(W, x[0]))}</td><td class="r">${esc(String(x[1]))}</td><td class="r">${esc(money(W, x[0] * x[1]))}</td></tr>`).join('')}
      <tr><td colspan="2"><b>${esc(t.total)}</b></td><td class="r"><b>${esc(money(W, den.reduce((s, x) => s + x[0] * x[1], 0)))}</b></td></tr></tbody></table>` : ''}
    ${bl ? `<p>${esc(iv.blanks)}: ${esc(String(num(bl.count)))} ${esc(iv.pcs)}${bl.nos ? ' (№ ' + esc(bl.nos) + ')' : ''}.</p>` : ''}
    <p><b>${esc(res)}</b></p>
    ${count.note ? `<p>${esc(t.note)}: ${esc(count.note)}</p>` : ''}
    ${diff < 0 ? `<p>${esc(t.explain)}:</p><div class="ln"></div><div class="ln"></div>` : ''}${diff < 0 || isInv ? `<p>${esc(isInv ? iv.decision : t.decision)}:</p><div class="ln"></div>` : ''}
    ${comm.map((m, i) => sig(m.title || (isInv ? (i === 0 ? iv.chair : iv.member) : t.member), m.name)).join('')}
    ${count.kind === 'handover' ? sig(t.handFrom, fromName) + sig(t.handTo, toName) : sig(t.cashier, cashier)}
    ${counter ? sig(t.countedBy, counter) : ''}
    ${footer({ id: count.id }, ctx, t)}</div>`);
}

// ---------------------------------------------------------------- RP-02: kassirning kunlik hisoboti («kimdan / kimga qancha»)
// Ichki boshqaruv hisoboti (qat'iy shakl emas): ilova tilida — o'zbek lotin; chop etish tili rus bo'lsa — ruscha. Ma'lumot —
//   kassa_day_book javobi: KO-4 bilan AYNAN bir manba, shuning uchun jamlar bir xil. Uzun kunlarda bir necha varaqqa o'tadi.
const R = {
  uz: {
    title: 'KASSIRNING KUNLIK HISOBOTI', state: { open: 'kun ochiq', closed: 'kun yopilgan', verified: 'kun tekshirilgan' },
    sum: 'Kun yakuni', opening: 'Kun boshiga qoldiq', receipts: 'Kirim', payouts: 'Chiqim', closing: 'Kun oxiriga qoldiq', orders: n => `${n} ta order`,
    counted: 'Sanab chiqilgan naqd pul', pending: 'Hali o‘tkazilmagan yozuvlar', pcs: 'ta', diff: 'Farq', diffNone: 'yo‘q',
    shortage: 'kamomad', surplus: 'ortiqcha', notCounted: 'Kun hali yopilmagan — pul sanalmagan.', voids: 'Bekor qilingan hujjatlar',
    ko1: 'Kirim orderlari', ko2: 'Chiqim orderlari', no: '№', time: 'Vaqt', from: 'Kimdan', to: 'Kimga', what: 'Operatsiya, asos', art: 'Statiya',
    amount: 'Summa, so‘m', total: 'Jami', none: 'Hujjat yo‘q.', voided: 'bekor qilingan', sys: 'tizim',
    byFrom: 'Kimdan qancha (kirim — tomon bo‘yicha)', byTo: 'Kimga qancha (chiqim — tomon bo‘yicha)', party: 'Tomon', kind: 'Turi', docs: 'Hujjat',
    ptype: { student: 'o‘quvchi', employee: 'xodim', counterparty: 'kontragent', bank: 'bank', founder: 'ta’sischi', other: 'boshqa (yozilgan)', system: 'tizim hujjati', none: '—' },
    byArt: 'Statiya bo‘yicha', code: 'Kod', artName: 'Statiya', acct: 'Hisobvaraq', inn: 'Kirim', out: 'Chiqim', transfer: 'ichki o‘tkazma',
    tr: 'Ichki o‘tkazmalar (daromad ham, xarajat ham emas)', trIn: 'Bankdan naqd olindi', trOut: 'Bankka topshirildi',
    ch: 'Tushumlar kanallar bo‘yicha (ma’lumot uchun — naqd bo‘lmaganlari kassa kitobiga kirmaydi)', channel: 'Kanal', cnt: 'Soni',
    rev: (n, v) => `shu kuni provayder qaytargan: ${n} ta, −${v}`,
    revNote: 'Summa — sof: shu kuni tushgan pul minus shu kuni provayder qaytargani; qaytarilgan to‘lov tushgan kunining hisobotidan olib tashlanmaydi.',
    prov: { cash: 'naqd', click: 'Click', uzum: 'Uzum', payme: 'Payme', transfer: 'o‘tkazma', bank: 'bank', terminal: 'terminal', boshqa: 'boshqa', fix: 'tuzatish', offset: 'o‘zaro hisob' },
    p1: (a, b) => `Naqd o‘quv to‘lovi: to‘lovlar jadvalida ${a} — kassa kirim orderlarida ${b}`, p1ok: 'mos', p1bad: 'FARQ BOR — tekshiring',
    pend: 'Kutilayotganlar (hisobot olingan paytda)', waiting: 'Tasdiq kutayotgan so‘rovlar', toPay: 'Tasdiqlangan, pul hali berilmagan / qabul qilinmagan',
    limit: 'Kassa limiti', limitNone: 'Kassa limiti belgilanmagan.', limitOk: 'kun oxiridagi qoldiq limitdan oshmagan',
    limitOver: 'KUN OXIRIDAGI QOLDIQ LIMITDAN OSHGAN — ortiqchasi bankka topshiriladi',
    cashier: 'Kassir', checked: 'Tekshirdi', draft: 'QORALAMA', test: 'SINOV', printed: 'chop etildi', day: 'Kun',
    zSec: 'Onlayn kassa (NKM) Z-hisoboti', zNo: 'Z-hisobot №', zZ: 'Z-hisobotda', zSys: 'Tizimda', zDiff: 'Farq', zCash: 'Naqd', zCard: 'Bank kartasi',
    zChecks: n => `${n} chek`, zPcs: n => `${n} ta`, zOk: 'mos', zNone: 'Z-hisobot kiritilmagan', zMissing: 'Z-hisobot yo‘q', zOpen: 'kun yopilgach solishtiriladi', zOff: 'Z-hisobot tekshirilmagan: tekshiruv vaqtincha o‘chirilgan',
    zNote: 'Tizimda: naqd — fiskal chekli kirim orderlari, karta — terminal to‘lovlari.',
  },
  ru: {
    title: 'ЕЖЕДНЕВНЫЙ ОТЧЁТ КАССИРА', state: { open: 'день открыт', closed: 'день закрыт', verified: 'день проверен' },
    sum: 'Итоги дня', opening: 'Остаток на начало дня', receipts: 'Приход', payouts: 'Расход', closing: 'Остаток на конец дня', orders: n => `ордеров: ${n}`,
    counted: 'Пересчитано наличных денег', pending: 'Ещё не проведённые записи', pcs: 'шт.', diff: 'Расхождение', diffNone: 'нет',
    shortage: 'недостача', surplus: 'излишек', notCounted: 'День ещё не закрыт — деньги не пересчитаны.', voids: 'Аннулированные документы',
    ko1: 'Приходные ордера', ko2: 'Расходные ордера', no: '№', time: 'Время', from: 'От кого', to: 'Кому', what: 'Операция, основание', art: 'Статья',
    amount: 'Сумма, сум', total: 'Итого', none: 'Документов нет.', voided: 'аннулирован', sys: 'система',
    byFrom: 'От кого сколько (приход — по контрагентам)', byTo: 'Кому сколько (расход — по контрагентам)', party: 'Сторона', kind: 'Тип', docs: 'Док.',
    ptype: { student: 'учащийся', employee: 'сотрудник', counterparty: 'контрагент', bank: 'банк', founder: 'учредитель', other: 'прочее (вписано)', system: 'системный документ', none: '—' },
    byArt: 'По статьям', code: 'Код', artName: 'Статья', acct: 'Счёт', inn: 'Приход', out: 'Расход', transfer: 'внутреннее перемещение',
    tr: 'Внутренние перемещения (не доход и не расход)', trIn: 'Получено наличных из банка', trOut: 'Сдано в банк',
    ch: 'Поступления по каналам (справочно — безналичные в кассовую книгу не входят)', channel: 'Канал', cnt: 'Кол-во',
    rev: (n, v) => `возвращено провайдером в этот день: ${n} шт., −${v}`,
    revNote: 'Сумма — нетто: поступления за день минус возвраты провайдера за этот день; возвращённый платёж не исключается из отчёта за день его поступления.',
    prov: { cash: 'наличные', click: 'Click', uzum: 'Uzum', payme: 'Payme', transfer: 'перевод', bank: 'банк', terminal: 'терминал', boshqa: 'прочее', fix: 'корректировка', offset: 'взаимозачёт' },
    p1: (a, b) => `Наличная оплата за обучение: в таблице платежей ${a} — в приходных ордерах ${b}`, p1ok: 'совпадает', p1bad: 'ЕСТЬ РАСХОЖДЕНИЕ — проверьте',
    pend: 'Ожидают (на момент отчёта)', waiting: 'Заявки, ожидающие утверждения', toPay: 'Утверждено, деньги ещё не выданы / не приняты',
    limit: 'Лимит кассы', limitNone: 'Лимит кассы не установлен.', limitOk: 'остаток на конец дня не превышает лимит',
    limitOver: 'ОСТАТОК НА КОНЕЦ ДНЯ ПРЕВЫШАЕТ ЛИМИТ — излишек сдаётся в банк',
    cashier: 'Кассир', checked: 'Проверил', draft: 'ЧЕРНОВИК', test: 'ТЕСТ', printed: 'напечатано', day: 'День',
    zSec: 'Z-отчёт онлайн-ККМ', zNo: 'Z-отчёт №', zZ: 'В Z-отчёте', zSys: 'В системе', zDiff: 'Расхождение', zCash: 'Наличные', zCard: 'Банковские карты',
    zChecks: n => `чеков: ${n}`, zPcs: n => `операций: ${n}`, zOk: 'совпадает', zNone: 'Z-отчёт не введён', zMissing: 'Z-отчёта нет', zOpen: 'сверка — после закрытия дня', zOff: 'Z-отчёт не проверялся: проверка временно отключена',
    zNote: 'В системе: наличные — приходные ордера с фискальным чеком, карты — платежи через терминал.',
  },
};
const CSS_RP = `
@page{size:A4 portrait;margin:12mm 10mm 12mm 18mm}
*{box-sizing:border-box}
html,body{margin:0;padding:0}
body{font-family:'Times New Roman','Liberation Serif','Noto Serif','DejaVu Serif',serif;font-size:9.5pt;line-height:1.25;color:#000;-webkit-print-color-adjust:exact;print-color-adjust:exact}
.hd{display:flex;justify-content:space-between;align-items:flex-start;gap:3mm}
.orgb{font-size:10pt}.orgb .sub{font-size:8pt}
.marks{display:flex;flex-wrap:wrap;gap:1.5mm;justify-content:flex-end}
.mark{border:1.2pt solid #000;padding:.4mm 2mm;font-weight:bold;font-size:9pt;letter-spacing:.4pt;white-space:nowrap}
h1{font-size:13pt;text-align:center;margin:3mm 0 0}
.dt{text-align:center;margin-top:1mm}
h2{font-size:10pt;margin:4mm 0 1.2mm;break-after:avoid;page-break-after:avoid}
table{border-collapse:collapse;width:100%}
th,td{border:.5pt solid #000;padding:.6mm 1.2mm;vertical-align:top;overflow-wrap:anywhere}
th{font-size:8pt;text-align:center;background:#eee}
thead{display:table-header-group}
tr{break-inside:avoid;page-break-inside:avoid}
.r{text-align:right;white-space:nowrap}.c{text-align:center;white-space:nowrap}.b{font-weight:bold}
.sm{font-size:8pt}
.vd td{color:#444}
p{margin:1.2mm 0 0}
.warn{font-weight:bold;border:.8pt solid #000;padding:.8mm 1.5mm;margin-top:1.5mm}
.sigs{display:flex;gap:10mm;margin-top:7mm;break-inside:avoid;page-break-inside:avoid}
.sig{flex:1;display:flex;align-items:flex-end;gap:2mm}
.sig .sl{white-space:nowrap}.sig .line{flex:1;min-width:18mm;border-bottom:.4pt solid #000;height:4mm}.sig .sn{white-space:nowrap}
.ft{font-size:6.5pt;color:#333;margin-top:3mm;overflow-wrap:anywhere}
`;
export function reportHtml(book, ctx, W) {
  ctx = ctx || {}; book = book || {};
  const ru = langOf(ctx) === 'ru', r = ru ? R.ru : R.uz, lang = ru ? 'ru' : 'uz-latn', t = T[lang], o = ctx.org || {}, d = book.day || {};
  const closed = !!d.status && d.status !== 'open';
  const all = (book.docs || []).filter(x => x.form === 'KO1' || x.form === 'KO2');
  const receipts = closed ? num(d.receipts) : num(d.receiptsLive), payouts = closed ? num(d.payouts) : num(d.payoutsLive);
  const closing = closed ? num(d.closing) : num(d.balance);
  const m = v => esc(money(W, v));
  const rules = {}; (ctx.rules || []).forEach(x => { if (x && x.op) rules[x.op] = x; });
  const opName = op => { const x = rules[op]; return x ? ((ru && x.nameRu) || x.nameUz || op) : (op || ''); };
  const hm = ts => { const s = stamp(ts); return s ? s.slice(11) : ''; };
  const posted = f => all.filter(x => x.form === f && x.status === 'posted');
  const n1 = posted('KO1').length, n2 = posted('KO2').length, nVoid = all.filter(x => x.status === 'void').length;
  const diffDoc = d.diffDocId ? all.find(x => x.id === d.diffDocId) : null;
  const diffTxt0 = num(d.diff) === 0 ? r.diffNone : `${num(d.diff) < 0 ? r.shortage : r.surplus} ${money(W, Math.abs(num(d.diff)))}${diffDoc ? ' — ' + docNo(diffDoc, t) : ''}`;
  const hoTxt = handoverDiffTxt(book, all, W, t, r.shortage, r.surplus);   // acc-6: smena topshirishdagi farq — yopish farqi yonida
  const diffTxt = hoTxt ? `${t.cntKind.close}: ${diffTxt0}; ${t.cntKind.handover}: ${hoTxt}` : diffTxt0;
  const kv = (k, v, cls) => `<tr><td>${k}</td><td class="r${cls ? ' ' + cls : ''}" style="width:42mm">${v}</td></tr>`;
  const marks = []; if (ctx.isTest) marks.push(r.test); if (!closed) marks.push(r.draft);

  // 1) kun yakuni
  const sum = `<table><tbody>
    ${kv(esc(r.opening), m(d.opening))}
    ${kv(`${esc(r.receipts)} (${esc(r.orders(n1))})`, m(receipts))}
    ${kv(`${esc(r.payouts)} (${esc(r.orders(n2))})`, m(payouts))}
    ${kv(`<b>${esc(r.closing)}</b>`, m(closing), 'b')}
    ${closed ? kv(esc(r.counted), m(d.counted)) + (num(d.pendingSum) > 0 ? kv(`${esc(r.pending)} (${esc(String(num(d.pendingCount)))} ${esc(r.pcs)})<br><span class="sm">${esc(pendLine(pendParts(d), t, W))}</span>`, m(d.pendingSum)) : '') + kv(esc(r.diff), `<b>${esc(diffTxt)}</b>`)
      : (hoTxt ? kv(esc(r.diff), `<b>${esc(t.cntKind.handover + ': ' + hoTxt)}</b>`) : '')}
    ${nVoid ? kv(esc(r.voids), `${esc(String(nVoid))} ${esc(r.pcs)}`) : ''}
  </tbody></table>${closed ? '' : `<p>${esc(r.notCounted)}</p>`}`;

  // 2–3) orderlar ro'yxati
  const list = (form, who) => {
    const xs = all.filter(x => x.form === form);
    if (!xs.length) return `<p>${esc(r.none)}</p>`;
    const rows = xs.map(x => {
      const tx = texts(x, t), v = x.status === 'void';
      const arts = [...new Set((x.lines || []).filter(l => l.cash !== false).map(l => l.articleId || '').filter(Boolean))].join(', ');
      const what = [opName(x.op), tx.basis].filter(Boolean).join(' — ');
      return `<tr${v ? ' class="vd"' : ''}><td class="c">${esc(docNo(x, t))}</td><td class="c">${esc(hm(x.postedAt))}</td><td>${v ? `<s>${esc(tx.party)}</s>` : esc(tx.party)}</td>
        <td>${esc(what)}${v ? ` <span class="sm">(${esc(r.voided)}${x.voidReason ? ': ' + esc(x.voidReason) : ''})</span>` : ''}</td><td class="c sm">${esc(arts)}</td>
        <td class="r">${v ? `<s>${m(x.amount)}</s>` : m(x.amount)}</td></tr>`;
    }).join('');
    return `<table><thead><tr><th style="width:15mm">${esc(r.no)}</th><th style="width:12mm">${esc(r.time)}</th><th style="width:46mm">${esc(who)}</th><th>${esc(r.what)}</th><th style="width:17mm">${esc(r.art)}</th><th style="width:29mm">${esc(r.amount)}</th></tr></thead>
      <tbody>${rows}<tr><td colspan="5" class="b">${esc(r.total)}</td><td class="r b">${m(form === 'KO1' ? receipts : payouts)}</td></tr></tbody></table>`;
  };

  // 4–5) tomon bo'yicha
  const partyName = x => x.partyType === 'system' ? (x.ops || []).map(op => op === 'in_surplus' ? t.surplus : op === 'out_shortage' ? t.shortage : opName(op)).join(', ') : (x.name || '—');
  const byParty = form => {
    const xs = (book.byParty || []).filter(x => x.form === form);
    if (!xs.length) return '';
    return `<table><thead><tr><th>${esc(r.party)}</th><th style="width:36mm">${esc(r.kind)}</th><th style="width:15mm">${esc(r.docs)}</th><th style="width:29mm">${esc(r.amount)}</th></tr></thead><tbody>
      ${xs.map(x => `<tr><td>${esc(partyName(x))}${x.partyType === 'student' && x.partyId ? ` <span class="sm">(${esc(x.partyId)})</span>` : ''}</td><td>${esc(r.ptype[x.partyType] || x.partyType || '')}</td><td class="c">${esc(String(num(x.count)))}</td><td class="r">${m(x.amount)}</td></tr>`).join('')}
      <tr><td colspan="2" class="b">${esc(r.total)}</td><td class="c b">${esc(String(xs.reduce((s, x) => s + num(x.count), 0)))}</td><td class="r b">${m(xs.reduce((s, x) => s + num(x.amount), 0))}</td></tr></tbody></table>`;
  };

  // 6) statiya bo'yicha
  const arts = book.byArticle || [];
  const artSec = arts.length ? `<table><thead><tr><th style="width:15mm">${esc(r.code)}</th><th>${esc(r.artName)}</th><th style="width:17mm">${esc(r.acct)}</th><th style="width:29mm">${esc(r.inn)}</th><th style="width:29mm">${esc(r.out)}</th></tr></thead><tbody>
      ${arts.map(x => { const isIn = x.form === 'KO1';
        return `<tr><td class="c">${esc(x.articleId || '—')}</td><td>${esc((ru && x.nameRu) || x.nameUz || '')}${x.transfer ? ` <span class="sm">(${esc(r.transfer)})</span>` : ''}</td><td class="c">${esc(isIn ? x.credit : x.debit)}</td><td class="r">${isIn ? m(x.amount) : ''}</td><td class="r">${isIn ? '' : m(x.amount)}</td></tr>`; }).join('')}
      <tr><td colspan="3" class="b">${esc(r.total)}</td><td class="r b">${m(arts.filter(x => x.form === 'KO1').reduce((s, x) => s + num(x.amount), 0))}</td><td class="r b">${m(arts.filter(x => x.form === 'KO2').reduce((s, x) => s + num(x.amount), 0))}</td></tr></tbody></table>` : '';

  // 7) ichki o'tkazmalar
  const tr = book.transfers || {};
  const trSec = (num(tr.inCount) || num(tr.outCount)) ? `<table><tbody>
      ${kv(`${esc(r.trIn)} (${esc(String(num(tr.inCount)))} ${esc(r.pcs)})`, m(tr.inAmount))}
      ${kv(`${esc(r.trOut)} (${esc(String(num(tr.outCount)))} ${esc(r.pcs)})`, m(tr.outAmount))}</tbody></table>` : '';

  // 8) kanallar (ma'lumot) + naqd o'quv to'lovi mosligi. F3.1: summa — sof (tushgan − shu kuni provayder qaytargan), «Soni» — tushganlar;
  //   qaytarish kanal nomi yonida izoh bilan (rev — soni, revAmount — manfiy summa)
  const ch = book.channels || [];
  const anyRev = ch.some(x => num(x.rev) > 0);
  const tuitionDocs = all.filter(x => x.op === 'in_tuition' && x.status === 'posted').reduce((s, x) => s + num(x.amount), 0);
  const cashCh = ch.filter(x => x.provider === 'cash').reduce((s, x) => s + num(x.amount), 0);
  const chSec = (ch.length || tuitionDocs) && !ctx.isTest ? `${ch.length ? `<table><thead><tr><th>${esc(r.channel)}</th><th style="width:20mm">${esc(r.cnt)}</th><th style="width:29mm">${esc(r.amount)}</th></tr></thead><tbody>
      ${ch.map(x => `<tr><td>${esc(r.prov[x.provider] || x.provider)}${num(x.rev) > 0 ? ` <span class="sm">(${esc(r.rev(num(x.rev), money(W, Math.abs(num(x.revAmount)))))})</span>` : ''}</td><td class="c">${esc(String(num(x.count)))}</td><td class="r">${m(x.amount)}</td></tr>`).join('')}
      <tr><td class="b">${esc(r.total)}</td><td class="c b">${esc(String(ch.reduce((s, x) => s + num(x.count), 0)))}</td><td class="r b">${m(ch.reduce((s, x) => s + num(x.amount), 0))}</td></tr></tbody></table>${anyRev ? `<p class="sm">${esc(r.revNote)}</p>` : ''}` : ''}
      <p${Math.abs(cashCh - tuitionDocs) >= 0.005 ? ' class="warn"' : ''}>${esc(r.p1(money(W, cashCh), money(W, tuitionDocs)))}: ${esc(Math.abs(cashCh - tuitionDocs) < 0.005 ? r.p1ok : r.p1bad)}.</p>` : '';

  // 8b) onlayn kassa (NKM) Z-hisoboti (F1.26): Z raqamlari ↔ tizim (fiskal chekli KO-1, terminal); ochiq kunda — faqat kiritilgani
  const z = d.z || {};
  let zSec = '';
  if (z.applies && !ctx.isTest && (z.recorded || (closed && z.needed))) {
    const zd = v => num(v) === 0 ? esc(r.zOk) : `<b>${num(v) > 0 ? '+' : '−'}${m(Math.abs(num(v)))}</b>`;
    if (z.recorded && !z.missing && closed) {
      zSec = `<p>${esc(r.zNo)} ${esc(z.no || '')}</p><table><thead><tr><th></th><th style="width:30mm">${esc(r.zZ)}</th><th style="width:42mm">${esc(r.zSys)}</th><th style="width:30mm">${esc(r.zDiff)}</th></tr></thead><tbody>
        <tr${num(z.diffCash) ? ' class="warn"' : ''}><td>${esc(r.zCash)}</td><td class="r">${m(z.cash)}</td><td class="r">${m(z.expCash)} <span class="sm">(${esc(r.zChecks(num(z.nCash)))})</span></td><td class="r">${zd(z.diffCash)}</td></tr>
        <tr${num(z.diffCard) ? ' class="warn"' : ''}><td>${esc(r.zCard)}</td><td class="r">${m(z.card)}</td><td class="r">${m(z.expCard)} <span class="sm">(${esc(r.zPcs(num(z.nCard)))})</span></td><td class="r">${zd(z.diffCard)}</td></tr></tbody></table>
        <p class="sm">${esc(r.zNote)}</p>`;
    } else if (z.recorded && !z.missing) {
      zSec = `<p>${esc(r.zNo)} ${esc(z.no || '')}: ${esc(r.zCash)} ${m(z.cash)}, ${esc(r.zCard)} ${m(z.card)} (${esc(r.zOpen)}).</p>`;
    } else {
      zSec = `<p class="warn">${esc(z.missing ? r.zMissing : r.zNone)}${z.missing && z.reason ? ': ' + esc(z.reason) : ''}.</p>`
        + (closed ? `<p>${esc(r.zSys)}: ${esc(r.zCash)} ${m(z.expCash)} (${esc(r.zChecks(num(z.nCash)))}), ${esc(r.zCard)} ${m(z.expCard)} (${esc(r.zPcs(num(z.nCard)))}).</p>` : '');
    }
  } else if (z.off && !ctx.isTest && closed) {   // reliz 63: solishtirilmagan — «mos» deyilmaydi
    zSec = `<p>${esc(r.zOff)}.${z.recorded && !z.missing ? ` ${esc(r.zNo)} ${esc(z.no || '')}: ${esc(r.zCash)} ${m(z.cash)}, ${esc(r.zCard)} ${m(z.card)}.` : ''}</p>`;
  }

  // 9) kutilayotganlar, 10) limit
  const pe = book.pending || {};
  const peSec = (num(pe.waiting) || num(pe.toPay)) ? `<table><tbody>
      ${num(pe.waiting) ? kv(`${esc(r.waiting)} (${esc(String(num(pe.waiting)))} ${esc(r.pcs)})`, m(pe.waitingSum)) : ''}
      ${num(pe.toPay) ? kv(`${esc(r.toPay)} (${esc(String(num(pe.toPay)))} ${esc(r.pcs)})`, m(pe.toPaySum)) : ''}</tbody></table>` : '';
  const lim = book.limit || {};
  const limSec = `${lim.set ? `<p${lim.exceeded ? ' class="warn"' : ''}>${esc(r.limit)}: ${m(lim.cashLimit)} — ${esc(lim.exceeded ? r.limitOver : r.limitOk)}.</p>` : `<p>${esc(r.limitNone)}</p>`}`;

  const cashier = dayCashier(d, ctx), verifier = dayVerifier(d, ctx);
  const at = stamp(ctx.printedAt), ft = [`${r.day}: ${d.id || ''}${closed && d.hash ? ' · ' + String(d.hash).slice(0, 16) : ''}`];
  if (at || ctx.printedBy) ft.push(`${r.printed}: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  const title = `${r.title} — ${dmy(d.day)}`;
  // bo'limlar — bo'sh bo'lgani tushib qoladi, raqamlar ketma-ket
  const secs = [[r.sum, sum], [r.ko1, list('KO1', r.from)], [r.ko2, list('KO2', r.to)], [r.byFrom, byParty('KO1')], [r.byTo, byParty('KO2')],
    [r.byArt, artSec], [r.tr, trSec], [r.ch, chSec], [r.zSec, zSec], [r.pend, peSec], [r.limit, limSec]].filter(x => x[1]);
  const body = `<div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <h1>${esc(r.title)}</h1><div class="dt">${esc(W.fmtDateLong(iso(d.day), lang))} · ${esc(r.state[d.status] || '')}</div>
    ${secs.map((x, i) => `<h2>${i + 1}. ${esc(x[0])}</h2>${x[1]}`).join('')}
    <div class="sigs">${sig(r.cashier, cashier)}${sig(r.checked, verifier)}</div>
    <div class="ft">${esc(ft.join(' · '))}</div>`;
  return `<!DOCTYPE html><html lang="${t.html}"><head><meta charset="utf-8"><title>${esc(title)}</title><style>${CSS_RP}</style></head><body>${body}</body></html>`;
}

// ---------------------------------------------------------------- RP-10: kontragent ko'chirmasi (F2.2)
// Ichki hisobot (RP-02 kabi, qat'iy shakl emas): ilova tilida — o'zbek lotin; chop etish tili rus bo'lsa — ruscha. st — fin_cp_statement()
//   javobi; fayl va chop etish uchun p_file bilan olinadi (FD-28: jismoniy shaxs / ta'sischi / «boshqa» turidagi kontragent ko'chirmasi
//   Direktordan boshqaga ismsiz — buni server qiladi, bu yerda faqat izoh). Faqat pul harakati: kassa orderlari, bank va karta to'lovlari,
//   eski yozuvlar; hisob-kitob qoldig'i (qarz) — bosh kitob bilan (4-bosqich). Sof = berildi − olindi (davr oxirigacha, yig'ma).
const R10 = {
  uz: {
    title: 'KONTRAGENT KO‘CHIRMASI', sub: 'Pul harakati: kassa orderlari, bank o‘tkazmalari va korporativ karta to‘lovlari (RP-10)',
    per: (a, b) => `Davr: ${a} – ${b}`, cp: 'Kontragent', kind: 'Turi', stir: 'STIR', acc: 'Hisob raqami', mfo: 'MFO', bank: 'Bank',
    contract: 'Shartnoma', cNo: (n, d) => `№ ${n}${d ? ' (' + d + ')' : ''}`, cUntil: d => `amal qilish muddati — ${d}`, inactive: 'nofaol',
    kinds: { supplier: 'yetkazib beruvchi', org: 'tashkilot', person: 'jismoniy shaxs', bank: 'bank', founder: 'ta’sischi', other: 'boshqa' },
    cols: ['№', 'Sana', 'Hujjat', 'Operatsiya, statiya, asos', 'Usul', 'Olindi, so‘m', 'Berildi, so‘m', 'Sof (yig‘ma), so‘m'],
    m: { cash: 'naqd', bank: 'bank', card: 'karta' }, legacy: 'eski yozuv',
    open: 'Davr boshigacha', tot: 'Davr jami', close: 'Davr oxirigacha', net: 'Sof: berildi − olindi', none: 'Davrda operatsiya yo‘q.',
    ops: n => `${n} ta operatsiya`,
    note: 'Faqat pul harakati: hisob-kitob qoldig‘i (qarz) bosh kitob bilan aniqlanadi.',
    masked: 'Ismsiz nusxa (FD-28): kontragent ID bilan, rekvizitlari va asos matni chiqmaydi; to‘liq nusxa — Direktorda',
    made: 'Tuzdi', chief: 'Bosh buxgalter', printed: 'chop etildi', sheet: 'RP-10', id: 'ID',
  },
  ru: {
    title: 'ВЫПИСКА ПО КОНТРАГЕНТУ', sub: 'Движение денежных средств: кассовые ордера, банковские переводы и платежи корпоративной картой (RP-10)',
    per: (a, b) => `Период: ${a} – ${b}`, cp: 'Контрагент', kind: 'Тип', stir: 'ИНН', acc: 'Расчётный счёт', mfo: 'МФО', bank: 'Банк',
    contract: 'Договор', cNo: (n, d) => `№ ${n}${d ? ' от ' + d : ''}`, cUntil: d => `срок действия — до ${d}`, inactive: 'неактивен',
    kinds: { supplier: 'поставщик', org: 'организация', person: 'физическое лицо', bank: 'банк', founder: 'учредитель', other: 'прочее' },
    cols: ['№', 'Дата', 'Документ', 'Операция, статья, основание', 'Способ', 'Получено, сум', 'Выдано, сум', 'Сальдо (нараст.), сум'],
    m: { cash: 'наличные', bank: 'банк', card: 'карта' }, legacy: 'старая запись',
    open: 'До начала периода', tot: 'Итого за период', close: 'На конец периода', net: 'Сальдо: выдано − получено', none: 'Операций за период нет.',
    ops: n => `операций: ${n}`,
    note: 'Только движение денежных средств: сальдо расчётов (задолженность) определяется по главной книге.',
    masked: 'Обезличенная копия (FD-28): контрагент по ID, реквизиты и основание не выводятся; полная копия — у директора',
    made: 'Составил', chief: 'Главный бухгалтер', printed: 'напечатано', sheet: 'RP-10', id: 'ID',
  },
};
const r10Of = (st, ctx) => {
  const o = (ctx && ctx.org) || (st && st.org) || {};
  const ru = langOf(Object.assign({}, ctx || {}, { org: o })) === 'ru';
  return { ru, r: ru ? R10.ru : R10.uz, lang: ru ? 'ru' : 'uz-latn', o };
};
const r10Art = (st, ids, ru) => (ids || []).map(id => { const a = (st.articles || {})[id]; const nm = a ? ((ru && a.ru) || a.uz || '') : ''; return nm ? `${id} ${nm}` : String(id); }).join('; ');
const r10Op = (x, ru) => ((ru && x.opNameRu) || x.opName || x.op || '');
const r10Doc = (x, r) => x.doc || (x.src === 'legacy' ? r.legacy : '');
const r10Cp = (st, r) => {
  const c = st.cp || {}, out = [];
  out.push([r.cp, st.masked || !c.name ? `${r.id} ${c.id || ''}` : c.name + (c.active === false ? ` (${r.inactive})` : '')]);
  out.push([r.kind, r.kinds[c.kind] || c.kind || '']);
  if (c.stir) out.push([r.stir, c.stir]);
  if (c.account || c.mfo) out.push([r.acc, [c.account, c.mfo ? `${r.mfo} ${c.mfo}` : '', c.bankName || ''].filter(Boolean).join(' · ')]);
  if (c.contractNo) out.push([r.contract, r.cNo(c.contractNo, dmy(c.contractDate)) + (c.contractUntil ? '; ' + r.cUntil(dmy(c.contractUntil)) : '')]);
  return out;
};
// Qatorlar va yig'ma sof (berildi − olindi): davr boshigacha qiymatdan boshlanadi.
export function cpStatementRows(st) {
  st = st || {};
  const op = st.opening || {}; let bal = Math.round((num(op.out) - num(op.in)) * 100) / 100;
  return (st.rows || []).map(x => { bal = Math.round((bal + num(x.out) - num(x.in)) * 100) / 100; return Object.assign({}, x, { bal }); });
}
export function cpStatementHtml(st, ctx, W) {
  ctx = ctx || {}; st = st || {};
  const { ru, r, lang, o } = r10Of(st, ctx), t = T[lang], m = v => esc(money(W, v));
  const op = st.opening || {}, tt = st.totals || {}, cl = st.closing || {};
  const rows = cpStatementRows(st);
  const body = rows.length ? rows.map((x, i) => {
    const arts = r10Art(st, x.arts, ru);
    return `<tr><td class="c">${i + 1}</td><td class="c">${esc(dmy(x.day))}</td><td>${esc(r10Doc(x, r))}</td><td>${esc(r10Op(x, ru))}${arts ? `<div class="sm">${esc(arts)}</div>` : ''}${x.text ? `<div class="sm">${esc(x.text)}</div>` : ''}</td>
      <td class="c">${esc(r.m[x.method] || x.method || '—')}</td><td class="r">${num(x.in) ? m(x.in) : ''}</td><td class="r">${num(x.out) ? m(x.out) : ''}</td><td class="r">${m(x.bal)}</td></tr>`;
  }).join('') : `<tr><td colspan="8" class="c">${esc(r.none)}</td></tr>`;
  const kv = (k, a, b, cls) => `<tr${cls ? ` class="${cls}"` : ''}><td>${esc(k)}</td><td class="r" style="width:34mm">${a}</td><td class="r" style="width:34mm">${b}</td></tr>`;
  const sum = `<table><thead><tr><th></th><th>${esc(r.cols[5])}</th><th>${esc(r.cols[6])}</th></tr></thead><tbody>
      ${kv(r.open, m(op.in), m(op.out))}${kv(`${r.tot} (${r.ops(num(tt.n))})`, m(tt.in), m(tt.out))}${kv(r.close, `<b>${m(cl.in)}</b>`, `<b>${m(cl.out)}</b>`)}
      <tr><td>${esc(r.net)}</td><td class="r" colspan="2"><b>${m(num(cl.out) - num(cl.in))}</b></td></tr></tbody></table>`;
  const cpRows = r10Cp(st, r).map(([k, v]) => `<tr><td style="width:36mm">${esc(k)}</td><td>${esc(v)}</td></tr>`).join('');
  const per = r.per(dmy(st.from), dmy(st.to));
  const at = stamp(ctx.printedAt), ft = [`${r.cp} ${r.id}: ${(st.cp && st.cp.id) || ''} · ${iso(st.from)}…${iso(st.to)}`];
  if (at || ctx.printedBy) ft.push(`${r.printed}: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  const marks = ctx.isTest ? marksHtml([t.mTest || 'SINOV']) : '';
  const html = `<div class="hd">${orgBlock(o, t, lang)}${marks}</div>
    <h1>${esc(r.title)}</h1><div class="dt">${esc(per)}</div><div class="dt sm">${esc(r.sub)}</div>
    ${st.masked ? `<p class="warn">${esc(r.masked)}</p>` : ''}
    <table style="margin-top:3mm"><tbody>${cpRows}</tbody></table>
    <h2>${esc(r.tot)}</h2>${sum}
    <h2>${esc(r.ops(rows.length))}</h2>
    <table><thead><tr>${r.cols.map((c, i) => `<th${i === 0 ? ' style="width:8mm"' : i === 1 ? ' style="width:17mm"' : i === 4 ? ' style="width:14mm"' : i >= 5 ? ' style="width:24mm"' : ''}>${esc(c)}</th>`).join('')}</tr></thead>
      <tbody>${body}</tbody></table>
    <p class="sm">${esc(r.note)}</p>
    <div class="sigs">${sig(r.made, ctx.printedBy || '')}${sig(r.chief, st.chief || '')}</div>
    <div class="ft">${esc(ft.join(' · '))}</div>`;
  return `<!DOCTYPE html><html lang="${t.html}"><head><meta charset="utf-8"><title>${esc(`${r.title} — ${per}`)}</title><style>${CSS_RP}</style></head><body>${html}</body></html>`;
}
// XLSX varag'i (SheetJS aoa_to_sheet): sana — Excel sanasi, summa — son; ismsiz nusxada izoh qatori.
export function cpStatementSheet(st, ctx) {
  ctx = ctx || {}; st = st || {};
  const { ru, r, o } = r10Of(st, ctx);
  const op = st.opening || {}, tt = st.totals || {}, cl = st.closing || {};
  const rows = [[xlOrgName(o, ru)], [r.title + ' (RP-10)'], [r.per(dmy(st.from), dmy(st.to))]];
  if (st.masked) rows.push([r.masked]);
  r10Cp(st, r).forEach(([k, v]) => rows.push([k, v]));
  rows.push([]);
  rows.push(r.cols);
  cpStatementRows(st).forEach((x, i) => rows.push([i + 1, xlDate(x.day), r10Doc(x, r), [r10Op(x, ru), r10Art(st, x.arts, ru), x.text || ''].filter(Boolean).join(' — '),
    r.m[x.method] || x.method || '', num(x.in) ? xlMoney(x.in) : '', num(x.out) ? xlMoney(x.out) : '', xlMoney(x.bal)]));
  rows.push([]);
  rows.push(['', '', '', r.open, '', xlMoney(op.in), xlMoney(op.out)]);
  rows.push(['', '', '', `${r.tot} (${r.ops(num(tt.n))})`, '', xlMoney(tt.in), xlMoney(tt.out)]);
  rows.push(['', '', '', r.close, '', xlMoney(cl.in), xlMoney(cl.out)]);
  rows.push(['', '', '', r.net, '', '', '', xlMoney(num(cl.out) - num(cl.in))]);
  rows.push([r.note]);
  return { name: r.sheet, rows, cols: [{ wch: 5 }, { wch: 11 }, { wch: 22 }, { wch: 48 }, { wch: 10 }, { wch: 15 }, { wch: 15 }, { wch: 17 }] };
}

// ---------------------------------------------------------------- F2.13: qayta tasnif dalolatnomasi («ҚТ-», seriya 'FIX')
// Kassa hujjati (KO-2) o'zgarmaydi (Nizom 143, 25-band) — hisobdagi tasnif (statiya va undan hisobvaraq, oluvchi, asos) shu dalolatnoma
//   bilan tuzatiladi: buxgalter / Moliya menejeri tuzadi, Direktor tasdiqlaydi. f — kassa_fix_get().fix yoki kassa_fix_list() elementi:
//   { no, year, actDay, status, reason, decisionNote, before, after, requestedByName, decidedByName, doc: { no, businessDay, amount,
//   postedByName } }; before / after — { partyType, partyId, partyName, basis, lines: [{ lineNo, articleId, debit, amount }] }.
//   ctx.articles — kassa_refs().articles (statiya nomlari); til — org.printLang (KO shakllari kabi).
//   Tuzatish yozuvi (buxgalter dasturi uchun): hisobvaraq o'zgargan har qator — Dt yangi, Kt eski, qator summasi; faqat statiya yoki
//   oluvchi o'zgargan bo'lsa — hisobvaraq o'zgarmaydi (tahliliy tasnif).
const FX = {
  'uz-cyrl': { pre: 'ҚТ', title: 'ҚАЙТА ТАСНИФ ДАЛОЛАТНОМАСИ', sub: 'бухгалтерия маълумотномаси — ҳисобдаги хатони тузатиш',
    doc: 'Тузатилаётган ҳужжат', ko2: n => `чиқим касса ордери № Ч-${n}`, of: 'сана', sum: 'сумма', cashier: 'кассир',
    keep: 'Касса ҳужжатининг ўзи (сумма, сана, рақам, имзолар) ўзгармайди (Низом 143, 25-банд); ҳисобдаги тасниф қуйидагича тузатилади:',
    cols: ['Кўрсаткич', 'Аввал', 'Тузатилгандан кейин'], art: (n, a) => `Статья (${n}-қатор, ${a})`, party: 'Олувчи', basis: 'Асоси',
    entries: 'Тузатиш ёзуви', entry: (dr, cr, a) => `Дт ${dr} — Кт ${cr}: ${a}`, entryNone: 'Ҳисобварақ ўзгармади — фақат таҳлилий тасниф (статья, олувчи).',
    reason: 'Тузатиш сабаби', dirNote: 'Директор изоҳи', made: 'Тузди', approved: 'Тасдиқлади: Директор', printed: 'чоп этилди',
    mTest: 'СИНОВ', mDraft: 'ҚОРАЛАМА', none: '—' },
  'uz-latn': { pre: 'QT', title: 'QAYTA TASNIF DALOLATNOMASI', sub: 'buxgalteriya ma’lumotnomasi — hisobdagi xatoni tuzatish',
    doc: 'Tuzatilayotgan hujjat', ko2: n => `chiqim kassa orderi № Ch-${n}`, of: 'sana', sum: 'summa', cashier: 'kassir',
    keep: 'Kassa hujjatining o‘zi (summa, sana, raqam, imzolar) o‘zgarmaydi (Nizom 143, 25-band); hisobdagi tasnif quyidagicha tuzatiladi:',
    cols: ['Ko‘rsatkich', 'Avval', 'Tuzatilgandan keyin'], art: (n, a) => `Statiya (${n}-qator, ${a})`, party: 'Oluvchi', basis: 'Asosi',
    entries: 'Tuzatish yozuvi', entry: (dr, cr, a) => `Dt ${dr} — Kt ${cr}: ${a}`, entryNone: 'Hisobvaraq o‘zgarmadi — faqat tahliliy tasnif (statiya, oluvchi).',
    reason: 'Tuzatish sababi', dirNote: 'Direktor izohi', made: 'Tuzdi', approved: 'Tasdiqladi: Direktor', printed: 'chop etildi',
    mTest: 'SINOV', mDraft: 'QORALAMA', none: '—' },
  ru: { pre: 'АП', title: 'АКТ ПЕРЕКЛАССИФИКАЦИИ', sub: 'бухгалтерская справка — исправление ошибки в учёте',
    doc: 'Исправляемый документ', ko2: n => `расходный кассовый ордер № Р-${n}`, of: 'дата', sum: 'сумма', cashier: 'кассир',
    keep: 'Сам кассовый документ (сумма, дата, номер, подписи) не изменяется (Положение 143, п. 25); учётная классификация исправляется следующим образом:',
    cols: ['Показатель', 'Было', 'Стало'], art: (n, a) => `Статья (строка ${n}, ${a})`, party: 'Получатель', basis: 'Основание',
    entries: 'Исправительная запись', entry: (dr, cr, a) => `Дт ${dr} — Кт ${cr}: ${a}`, entryNone: 'Счёт не изменился — только аналитическая классификация (статья, получатель).',
    reason: 'Причина исправления', dirNote: 'Комментарий директора', made: 'Составил', approved: 'Утвердил: директор', printed: 'напечатано',
    mTest: 'ТЕСТ', mDraft: 'ЧЕРНОВИК', none: '—' },
};
// O'zgarishlar ro'yxati (sof funksiya; sahifa va bosma — bir xil): [{ kind: 'article', lineNo, amount, from: {articleId, debit},
//   to: {articleId, debit} } | { kind: 'party', from: {type, id, name}, to } | { kind: 'basis', from, to }]
export function fixDiff(f) {
  const b = (f && f.before) || {}, a = (f && f.after) || {}, out = [], bl = b.lines || [];
  (a.lines || []).forEach(l => { const o = bl.find(x => Number(x.lineNo) === Number(l.lineNo)) || {};
    if ((o.articleId || '') !== (l.articleId || '') || (o.debit || '') !== (l.debit || ''))
      out.push({ kind: 'article', lineNo: Number(l.lineNo), amount: num(l.amount), from: { articleId: o.articleId || '', debit: o.debit || '' }, to: { articleId: l.articleId || '', debit: l.debit || '' } }); });
  if ((b.partyType || '') !== (a.partyType || '') || (b.partyId || '') !== (a.partyId || '') || (b.partyName || '') !== (a.partyName || ''))
    out.push({ kind: 'party', from: { type: b.partyType || '', id: b.partyId || '', name: b.partyName || '' }, to: { type: a.partyType || '', id: a.partyId || '', name: a.partyName || '' } });
  if ((b.basis || '') !== (a.basis || '')) out.push({ kind: 'basis', from: b.basis || '', to: a.basis || '' });
  return out;
}
export function fixNo(f, ctx) { const x = FX[langOf(ctx)] || FX['uz-latn']; return f && f.no ? `${x.pre}-${f.no}` : '—'; }
export function fixActHtml(f, ctx, W) {
  ctx = ctx || {}; f = f || {};
  const lang = langOf(ctx), t = T[lang], x = FX[lang] || FX['uz-latn'], o = ctx.org || {}, d = f.doc || {}, m = v => esc(money(W, v));
  const arts = ctx.articles || [], ru = lang === 'ru', dt = lang === 'uz-latn' ? 'Dt' : 'Дт';
  const artTxt = s => { const a = arts.find(z => z.id === s.articleId); const nm = a ? ((ru && a.nameRu) || a.nameUz || '') : '';
    return `${s.articleId || x.none}${nm ? ' ' + nm : ''}${s.debit ? ` (${dt} ${s.debit})` : ''}`; };
  const diff = fixDiff(f);
  const rows = diff.map(c => c.kind === 'article' ? [x.art(c.lineNo, money(W, c.amount)), artTxt(c.from), artTxt(c.to)]
    : c.kind === 'party' ? [x.party, c.from.name || x.none, c.to.name || x.none] : [x.basis, c.from || x.none, c.to || x.none]);
  const ent = diff.filter(c => c.kind === 'article' && c.from.debit && c.to.debit && c.from.debit !== c.to.debit);
  const marks = [].concat(ctx.isTest ? [x.mTest] : [], f.status !== 'approved' ? [x.mDraft] : [], (ctx.mark || {}).mode === 'copy' ? [t.mCopy] : []);
  const at = stamp(ctx.printedAt), ft = [`${fixNo(f, ctx)} · ${f.id || ''}`];
  if (at || ctx.printedBy) ft.push(`${x.printed}: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  const body = `<div class="pg act">
    <div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="ttl">${esc(x.title)} ${t.no} <span class="nob">${esc(fixNo(f, ctx))}</span></div>
    <div class="dt">${esc(f.actDay ? W.fmtDateLong(iso(f.actDay), lang) : '')}</div>
    <div class="dt">${esc(x.sub)}</div>
    ${fld(x.doc, `${esc(x.ko2(d.no || '—'))}; ${esc(x.of)} ${esc(dmy(d.businessDay))}; ${esc(x.sum)} <b>${m(d.amount)}</b>${d.postedByName ? `; ${esc(x.cashier)} ${esc(d.postedByName)}` : ''}`)}
    <p>${esc(x.keep)}</p>
    <table class="t"><thead><tr><th style="width:42mm">${esc(x.cols[0])}</th><th>${esc(x.cols[1])}</th><th>${esc(x.cols[2])}</th></tr></thead>
      <tbody>${rows.map(r => `<tr><td>${esc(r[0])}</td><td>${esc(r[1])}</td><td><b>${esc(r[2])}</b></td></tr>`).join('')}</tbody></table>
    ${fld(x.entries, ent.length ? ent.map(c => esc(x.entry(c.to.debit, c.from.debit, money(W, c.amount)))).join('; ') : esc(x.entryNone))}
    ${fld(x.reason, esc(f.reason || ''))}
    ${f.decisionNote ? fld(x.dirNote, esc(f.decisionNote)) : ''}
    <div class="two" style="display:flex;gap:8mm">${sig(x.made, f.requestedByName || '')}${sig(x.approved, f.status === 'approved' ? (f.decidedByName || '') : '')}</div>
    <div class="ft">${esc(ft.join(' · '))}</div></div>`;
  return page(`${x.title} ${t.no} ${fixNo(f, ctx)}`, t, body);
}

// ---------------------------------------------------------------- F2.14: xodimning o'quv yili ish haqi to'lov qaydnomasi (Sh-8 B17)
//   Buxgalter (2026-11-26): naqd maosh vedomost va imzo bilan; xodimlar bir-birining maoshini ko'rmasligi uchun har xodimga o'quv yili
//   (sentyabr – avgust) davomida bitta qaydnoma. Ma'lumot — kassa_pay_sheet (shu xodimning o'tkazilgan KO-2 «Ish haqi» / «Ish haqi
//   avansi» va KO-1 «Xodim qaytargan pul»); 12 oy qatori (to'lovsiz oy — bo'sh qator), har to'lov — alohida qator imzo bilan.
// ---------------------------------------------------------------- RP-07: hisobdor kartochkasi (F2.6)
//   card — kassa_acc_card(p_party) javobi. Qatorlar — fin-kassa.js accCardRows bilan bir qoida: avans +4230; qaytim va avans hisobotining
//   4230 qismi −4230; hisobotning ortiqcha sarf qismi +6970; «Ortiqcha sarfni qoplash» −6970; ketma-ket qoldiq / qarz.
const AC = {
  'uz-cyrl': { title: 'ҲИСОБДОР ШАХС КАРТОЧКАСИ', sub: 'Ҳисобдор шахслар билан ҳисоб-китоб (4230) ва ҳисобдор шахсга қарз (6970)', emp: 'Ҳисобдор шахс', asof: 'Ҳолат',
    open: 'Ҳисобот қилинмаган аванс (4230)', due: 'Ҳисобдорга қарзимиз (6970)', aging: 'Ёпилмаган аванслар (қайтим ва ҳисоботлар энг эски авансдан бошлаб ёпади)', docs: 'Ҳужжатлар',
    agCols: ['Сана', 'Ордер', 'Берилган', 'Қолган', 'Мақсади', 'Иш куни'], cols: ['Сана', 'Ҳужжат', 'Операция', 'Сумма', '4230', '6970', 'Қолдиқ / қарз'],
    none: 'Йўқ', overdue: 'муддати ўтган', left: 'Ишдан кетган', pending: (a, n) => `Тасдиқ кутаётган аванс ҳисоботи: ${a} сўм (киритди: ${n}).`,
    ops: { out_accountable: 'Ҳисобдорга аванс', in_acc_return: 'Ҳисобдордан қайтим', nc_adv_report: 'Аванс ҳисоботи', out_overspend: 'Ортиқча сарфни қоплаш' },
    acq: 'Танишдим: ҳисобдор шахс', made: 'Тузди', printed: 'чоп этилди' },
  'uz-latn': { title: 'HISOBDOR SHAXS KARTOCHKASI', sub: 'Hisobdor shaxslar bilan hisob-kitob (4230) va hisobdor shaxsga qarz (6970)', emp: 'Hisobdor shaxs', asof: 'Holat',
    open: 'Hisobot qilinmagan avans (4230)', due: 'Hisobdorga qarzimiz (6970)', aging: 'Yopilmagan avanslar (qaytim va hisobotlar eng eski avansdan boshlab yopadi)', docs: 'Hujjatlar',
    agCols: ['Sana', 'Order', 'Berilgan', 'Qolgan', 'Maqsadi', 'Ish kuni'], cols: ['Sana', 'Hujjat', 'Operatsiya', 'Summa', '4230', '6970', 'Qoldiq / qarz'],
    none: 'Yo‘q', overdue: 'muddati o‘tgan', left: 'Ishdan ketgan', pending: (a, n) => `Tasdiq kutayotgan avans hisoboti: ${a} so‘m (kiritdi: ${n}).`,
    ops: { out_accountable: 'Hisobdorga avans', in_acc_return: 'Hisobdordan qaytim', nc_adv_report: 'Avans hisoboti', out_overspend: 'Ortiqcha sarfni qoplash' },
    acq: 'Tanishdim: hisobdor shaxs', made: 'Tuzdi', printed: 'chop etildi' },
  ru: { title: 'КАРТОЧКА ПОДОТЧЁТНОГО ЛИЦА', sub: 'Расчёты с подотчётными лицами (4230) и задолженность подотчётному лицу (6970)', emp: 'Подотчётное лицо', asof: 'Состояние на',
    open: 'Неотчитанный аванс (4230)', due: 'Задолженность подотчётному лицу (6970)', aging: 'Незакрытые авансы (возвраты и отчёты закрывают самый ранний аванс)', docs: 'Документы',
    agCols: ['Дата', 'Ордер', 'Выдано', 'Остаток', 'Назначение', 'Раб. дней'], cols: ['Дата', 'Документ', 'Операция', 'Сумма', '4230', '6970', 'Остаток / долг'],
    none: 'Нет', overdue: 'просрочен', left: 'Уволен', pending: (a, n) => `Авансовый отчёт ожидает утверждения: ${a} сум (ввёл: ${n}).`,
    ops: { out_accountable: 'Аванс подотчётному лицу', in_acc_return: 'Возврат от подотчётного лица', nc_adv_report: 'Авансовый отчёт', out_overspend: 'Возмещение перерасхода' },
    acq: 'Ознакомлен: подотчётное лицо', made: 'Составил', printed: 'напечатано' }
};
export function accCardHtml(card, ctx, W) {
  ctx = ctx || {}; card = card || {};
  const lang = langOf(ctx), t = T[lang], x = AC[lang] || AC['uz-latn'], o = ctx.org || {}, p = card.party || {}, ag = card.aging || [], pe = card.pending;
  const sg = v => num(v) === 0 ? '' : `${num(v) > 0 ? '+' : '−'}${money(W, Math.abs(num(v)))}`;
  let a = 0, e = 0;
  const rows = (card.items || []).map(it => {
    const d4 = it.op === 'out_accountable' ? num(it.acc) : -num(it.acc), d6 = it.op === 'out_overspend' ? -num(it.due) : num(it.due);
    a += d4; e += d6;
    return `<tr><td class="c">${esc(dmy(it.day))}</td><td class="c">${esc(docNo(it, t))}</td><td>${esc(x.ops[it.op] || it.op || '')}${it.purposeArticle ? ` (${esc(it.purposeArticle)})` : ''}</td>
      <td class="r">${esc(money(W, it.amount))}</td><td class="r">${esc(sg(d4))}</td><td class="r">${esc(sg(d6))}</td><td class="r">${esc(money(W, a))}${e ? ' / ' + esc(money(W, e)) : ''}</td></tr>`;
  }).join('');
  const agRows = ag.map(r => `<tr><td class="c">${esc(dmy(r.day))}</td><td class="c">${esc(docNo({ series: 'KO2', no: r.no }, t))}</td><td class="r">${esc(money(W, r.amount))}</td>
    <td class="r"><b>${esc(money(W, r.remaining))}</b></td><td>${esc(r.purposeArticle || '')}</td><td class="c">${esc(String(num(r.workDays)))}${r.overdue ? ' — ' + esc(x.overdue) : ''}</td></tr>`).join('');
  const at = stamp(ctx.printedAt), ft = [`${p.id || ''} · ${dmy(card.today)}`];
  if (at || ctx.printedBy) ft.push(`${x.printed}: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  const chief = pickSign(ctx, 2, null, t.chief);
  const html = `<div class="pg act ps">
    <div class="hd">${orgBlock(o, t, lang)}</div>
    <div class="ttl">${esc(x.title)}</div>
    <div class="dt">${esc(x.sub)}</div>
    ${fld(x.emp, `<b>${esc(p.name || p.id || '')}</b>${p.left ? ' — ' + esc(x.left) : ''}`)}
    ${fld(x.asof, esc(dmy(card.today)))}
    ${fld(x.open, `<b>${esc(money(W, card.open))}</b>`)}
    ${fld(x.due, `<b>${esc(money(W, card.due))}</b>`)}
    ${pe ? `<p>${esc(x.pending(money(W, pe.amount), pe.requestedByName || '—'))}</p>` : ''}
    <p><b>${esc(x.aging)}</b></p>
    ${ag.length ? `<table class="t"><thead><tr>${x.agCols.map(h => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${agRows}</tbody></table>` : `<p>${esc(x.none)}</p>`}
    <p><b>${esc(x.docs)}</b></p>
    ${rows ? `<table class="t"><thead><tr>${x.cols.map(h => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows}</tbody></table>` : `<p>${esc(x.none)}</p>`}
    <div class="two" style="display:flex;gap:8mm">${sig(x.made, '')}${sig(chief.title, chief.name)}</div>
    ${sig(x.acq, p.name || '')}
    <div class="ft">${esc(ft.join(' · '))}</div></div>`;
  return page(`${x.title} — ${p.name || p.id || ''}`, t, html);
}

const PS = {
  'uz-cyrl': { title: 'ИШ ҲАҚИ ТЎЛОВ ҚАЙДНОМАСИ', year: (a, b) => `${a}/${b} ўқув йили (2-сентябрь – 30-июнь) ва ёзги таътил (июль – август)`, emp: 'Ходим', code: 'Табел рақами',
    pos: 'Лавозими', teacher: 'Ўқитувчи', cols: ['№', 'Ой', 'Тўлов тури', 'Ҳужжат', 'Сана', 'Сумма', 'Олувчи имзоси'],
    kinds: { salary: 'Иш ҳақи', advance: 'Иш ҳақи аванси', salaryReturn: 'Иш ҳақи кассага қайтарилди', advanceReturn: 'Аванс кассага қайтарилди' },
    months: ['январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'],
    paid: 'Жами берилди (чиқим касса ордерлари)', returned: 'Кассага қайтарилди (кирим касса ордерлари)', net: 'Соф тўланди', words: 'сўз билан',
    legacy: (n, sum) => `Касса ишга тушгунга қадар касса ҳужжатисиз ёзилган нақд тўловлар: ${n} та, ${sum} — бу қайдномага киритилмаган.`,
    note: 'Қайднома фақат шу ходимга тегишли; бошқа ходимларнинг суммалари кўрсатилмайди.', cashier: 'Кассир', acq: 'Танишдим: ходим', printed: 'чоп этилди' },
  'uz-latn': { title: 'ISH HAQI TO‘LOV QAYDNOMASI', year: (a, b) => `${a}/${b} o‘quv yili (2-sentyabr – 30-iyun) va yozgi ta’til (iyul – avgust)`, emp: 'Xodim', code: 'Tabel raqami',
    pos: 'Lavozimi', teacher: 'O‘qituvchi', cols: ['№', 'Oy', 'To‘lov turi', 'Hujjat', 'Sana', 'Summa', 'Oluvchi imzosi'],
    kinds: { salary: 'Ish haqi', advance: 'Ish haqi avansi', salaryReturn: 'Ish haqi kassaga qaytarildi', advanceReturn: 'Avans kassaga qaytarildi' },
    months: ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentyabr', 'oktyabr', 'noyabr', 'dekabr'],
    paid: 'Jami berildi (chiqim kassa orderlari)', returned: 'Kassaga qaytarildi (kirim kassa orderlari)', net: 'Sof to‘landi', words: 'so‘z bilan',
    legacy: (n, sum) => `Kassa ishga tushgunga qadar kassa hujjatisiz yozilgan naqd to‘lovlar: ${n} ta, ${sum} — bu qaydnomaga kiritilmagan.`,
    note: 'Qaydnoma faqat shu xodimga tegishli; boshqa xodimlarning summalari ko‘rsatilmaydi.', cashier: 'Kassir', acq: 'Tanishdim: xodim', printed: 'chop etildi' },
  ru: { title: 'ПЛАТЁЖНАЯ ВЕДОМОСТЬ ПО ЗАРАБОТНОЙ ПЛАТЕ', year: (a, b) => `${a}/${b} учебный год (2 сентября – 30 июня) и летние каникулы (июль – август)`, emp: 'Сотрудник', code: 'Табельный номер',
    pos: 'Должность', teacher: 'Учитель', cols: ['№', 'Месяц', 'Вид выплаты', 'Документ', 'Дата', 'Сумма', 'Подпись получателя'],
    kinds: { salary: 'Заработная плата', advance: 'Аванс по заработной плате', salaryReturn: 'Возврат заработной платы в кассу', advanceReturn: 'Возврат аванса в кассу' },
    months: ['январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'],
    paid: 'Итого выдано (расходные кассовые ордера)', returned: 'Возвращено в кассу (приходные кассовые ордера)', net: 'Чистая выплата', words: 'прописью',
    legacy: (n, sum) => `Наличные выплаты, записанные без кассовых документов до запуска кассы: ${n} шт., ${sum} — в ведомость не включены.`,
    note: 'Ведомость относится только к этому сотруднику; суммы других сотрудников не показываются.', cashier: 'Кассир', acq: 'Ознакомлен: сотрудник', printed: 'напечатано' },
};
// O'quv yili (sentyabrdan boshlanadigan yil): '2027-01' / '2027-01-15' → 2026; '2026-09' → 2026. Noto'g'ri qiymat — null.
//   Qaydnoma OYLAR bo'yicha: o'quv yili (2-sentyabr – 30-iyun) oylari va undan keyingi yozgi ta'til (iyul – avgust) — 12 oy, yozdagi
//   maosh ham shu xodimning shu yilgi qaydnomasida (egasi, 2026-12-20; buxgalter, 2026-11-26: har xodimga yil davomida bitta qaydnoma).
export function eduYearOf(v) {
  const m = /^(\d{4})-(\d{2})/.exec(String(v || '')); if (!m) return null;
  const y = Number(m[1]), mo = Number(m[2]); if (!(mo >= 1 && mo <= 12)) return null;
  return mo >= 9 ? y : y - 1;
}
// O'quv yili oylari: 2026 → ['2026-09', …, '2027-08']
export function eduMonths(y) { return Array.from({ length: 12 }, (_, i) => { const mo = (8 + i) % 12 + 1, yy = mo >= 9 ? y : y + 1; return `${yy}-${String(mo).padStart(2, '0')}`; }); }
export function paySheetHtml(sh, ctx, W) {
  ctx = ctx || {}; sh = sh || {};
  const lang = langOf(ctx), t = T[lang], x = PS[lang] || PS['uz-latn'], o = ctx.org || {}, p = sh.party || {}, tot = sh.totals || {};
  const y = Number(sh.year) || eduYearOf(new Date().toISOString()) || 0, rows = sh.rows || [];
  const mName = m => `${x.months[Number(m.slice(5, 7)) - 1] || m} ${m.slice(0, 4)}`;
  const neg = k => k === 'salaryReturn' || k === 'advanceReturn';
  let n = 0;
  const body = eduMonths(y).map(m => {
    const rs = rows.filter(r => r.month === m);
    if (!rs.length) return `<tr class="em"><td></td><td>${esc(mName(m))}</td><td class="c">—</td><td class="c">—</td><td class="c">—</td><td class="r">—</td><td></td></tr>`;
    return rs.map((r, i) => `<tr><td class="c">${++n}</td><td>${i ? '' : esc(mName(m))}</td><td>${esc(x.kinds[r.kind] || r.kind || '')}</td>
      <td class="c">${esc(docNo(r, t))}</td><td class="c">${esc(dmy(r.day))}</td><td class="r">${neg(r.kind) ? '−' : ''}${esc(money(W, r.amount))}</td><td></td></tr>`).join('');
  }).join('');
  const lg = sh.legacy && num(sh.legacy.n) > 0 ? `<p class="small">${esc(x.legacy(num(sh.legacy.n), money(W, sh.legacy.sum)))}</p>` : '';
  const at = stamp(ctx.printedAt), ft = [`${p.code || p.id || ''} · ${y}/${y + 1}`];
  if (at || ctx.printedBy) ft.push(`${x.printed}: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  const chief = pickSign(ctx, 2, null, t.chief);
  const html = `<div class="pg act ps">
    <div class="hd">${orgBlock(o, t, lang)}</div>
    <div class="ttl">${esc(x.title)}</div>
    <div class="dt">${esc(x.year(y, y + 1))}</div>
    ${fld(x.emp, `<b>${esc(p.name || '')}</b>`)}
    ${fld(x.code, esc(p.code || '—'))}
    ${fld(x.pos, esc(p.kind === 'teacher' ? x.teacher : (p.position || '—')))}
    <table class="t"><thead><tr><th style="width:8mm">${esc(x.cols[0])}</th><th style="width:28mm">${esc(x.cols[1])}</th><th>${esc(x.cols[2])}</th>
      <th style="width:20mm">${esc(x.cols[3])}</th><th style="width:20mm">${esc(x.cols[4])}</th><th style="width:28mm">${esc(x.cols[5])}</th><th style="width:30mm">${esc(x.cols[6])}</th></tr></thead>
      <tbody>${body}</tbody></table>
    ${fld(x.paid, esc(money(W, tot.paid)))}
    ${num(tot.returned) ? fld(x.returned, '−' + esc(money(W, tot.returned))) : ''}
    ${fld(x.net, `<b>${esc(money(W, tot.net))}</b> (${esc(x.words)}: ${esc(W.sumWords(num(tot.net), lang))})`)}
    ${lg}<p class="small">${esc(x.note)}</p>
    <div class="two" style="display:flex;gap:8mm">${sig(x.cashier, '')}${sig(chief.title, chief.name)}</div>
    ${sig(x.acq, p.name || '')}
    <div class="ft">${esc(ft.join(' · '))}</div></div>`;
  return page(`${x.title} — ${p.name || ''} — ${y}/${y + 1}`, t, html);
}

// ---------------------------------------------------------------- oylik maosh vedomosti (egasi, 2026-12-24): imzo uchun qog'oz
//   run — payroll_runs qatori, lines — payroll_lines, steps — payroll_flow qadamlari (kim, qachon). Tasdiqlar shu yuborilgan versiyadan olinadi:
//   oxirgi «submit»dan keyingi qadamlar; HR yuborishi — o'sha «submit»dan oldingi oxirgisi. ctx.mark: {draft} — hali tayyorlanmagan yoki
//   qaytarilgan (qog'oz imzolanmaydi), {mode:'copy'} — tayyorlanganiga 3 ish kunidan oshgan. Faqat o'zbek lotinida (loyiha qoidasi), A4 yotiq.
export function payrollSigns(steps) {
  const s = steps || [], last = (k, from, to) => { for (let i = to; i >= from; i--) if (s[i].step === k) return i; return -1; };
  const sub = last('submit', 0, s.length - 1), cut = Math.max(last('return', 0, s.length - 1), last('reopen', 0, s.length - 1), last('migrate', 0, s.length - 1));
  const hr = last('hr_send', 0, sub < 0 ? s.length - 1 : sub), live = sub >= 0 && sub > cut;
  const at = i => i >= 0 ? s[i] : null;
  return { hr: at(hr), cashier: live ? at(sub) : null, fin: live ? at(last('fin_ok', sub, s.length - 1)) : null, director: live ? at(last('approve', sub, s.length - 1)) : null };
}
const PR_CSS = '@page{size:A4 landscape;margin:9mm}.pg.vd{width:auto;padding:0}.vd .t{table-layout:fixed}.vd .t th{font-size:7.5pt}.vd .t td{font-size:9pt;height:7mm;overflow-wrap:anywhere}.vd tr{break-inside:avoid;page-break-inside:avoid}'
  + '.vd tr.tot td{font-weight:bold}.vd th.rep{border:0;text-align:right;font-size:8pt;padding:0 0 .8mm}.vd .sgs{break-inside:avoid;page-break-inside:avoid;margin-top:4mm}.vd .sg3{display:flex;align-items:flex-end;gap:3mm;margin-top:3.2mm}'
  + '.vd .sg3 .a{width:62mm}.vd .sg3 .ln{width:45mm;border-bottom:.4pt solid #000;height:5mm}.vd .sg3 .n{width:62mm}.vd .sg3 .s{flex:1;font-size:8pt}';
export function payrollHtml(run, lines, ctx, W) {
  ctx = ctx || {}; run = run || {};
  const lang = 'uz-latn', t = T[lang], o = ctx.org || {}, mk = ctx.mark || {}, m = v => esc(money(W, v));
  const ls = (lines || []).slice().sort((a, b) => String(a.name || '').localeCompare(String(b.name || '')));
  const sum = k => ls.reduce((s, l) => s + num(l[k]), 0), hasPit = ls.some(l => num(l.pit) > 0);
  const card = l => Math.min(Math.max(0, num(l.payable)), Math.max(0, num(l.cardDue))), hasCard = ls.some(l => card(l) > 0);
  const mon = String(run.id || run.month || ''), monTxt = `${PS[lang].months[Number(mon.slice(5, 7)) - 1] || mon} ${mon.slice(0, 4)}`;
  const marks = marksOf(null, ctx, t), prepared = run.submittedAt ? W.fmtDateLong(tkIso(run.submittedAt), lang) : '';
  const sg = payrollSigns(ctx.steps), chief = pickSign(ctx, 2, null, t.chief), head = pickSign(ctx, 1, null, 'Direktor');
  const ks = ['gross', 'deduction', 'subBonus', 'advance', 'carryIn'].concat(hasPit ? ['pit'] : []);
  const cols = hasCard   // ikki ustun ko'p — qolganlari torroq (A4 yotiq, ism ustuniga kamida 40 mm)
    ? [['№', 8], ['Xodim', 0], ['ID', 18], ['Maosh', 23], ['Ushlanma', 20], ['O‘rinbosarlik', 20], ['Avans', 20], ['Oldingi qoldiq', 20]].concat(hasPit ? [['JShDS', 20]] : [], [['To‘lanadigan', 23], ['Kartaga', 23], ['Naqd', 23], ['Imzo', 22]])
    : [['№', 8], ['Xodim', 0], ['ID', 20], ['Maosh', 25], ['Ushlanma', 22], ['O‘rinbosarlik', 22], ['Avans', 22], ['Oldingi qoldiq', 22]].concat(hasPit ? [['JShDS', 22]] : [], [['To‘lanadigan', 27], ['Imzo', 30]]);
  const cardTot = ls.reduce((s, l) => s + card(l), 0), two = (a, b) => hasCard ? `<td class="r">${m(a)}</td><td class="r">${m(b)}</td>` : '';
  const rep = `Oylik maosh vedomosti · ${monTxt}${num(run.version) > 1 ? ` · ${num(run.version)}-versiya` : ''}${marks.length ? ' · ' + marks.join(' · ') : ''}`;
  const rows = ls.map((l, i) => `<tr><td class="c">${i + 1}</td><td>${esc(l.name || '')}</td><td class="c">${esc(l.personId || '')}</td>${ks.map(k => `<td class="r">${m(l[k])}</td>`).join('')}<td class="r"><b>${m(l.payable)}</b></td>${two(card(l), Math.max(0, num(l.payable)) - card(l))}<td></td></tr>`).join('');
  const st = s => s ? `tizimda tasdiqlagan: ${[s.byName, stamp(s.at)].filter(Boolean).join(', ')}` : '';
  const line = (a, n, s) => `<div class="sg3"><span class="a">${esc(a)}</span><span class="ln"></span><span class="n">${esc(n || '')}</span><span class="s">${esc(s || '')}</span></div>`;
  const total = sum('payable'), ft = [`Vedomost ${mon} · ${num(run.version) || 1}-versiya`], at = stamp(ctx.printedAt);
  if (at || ctx.printedBy) ft.push(`chop etildi: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  const valid = mk.draft ? 'Qoralama: imzolanmaydi va shu qog‘oz bo‘yicha maosh berilmaydi.'
    : mk.validUntil && mk.mode === 'copy' ? `Asl nusxa muddati ${dmy(mk.validUntil)} da tugagan (tayyorlangan kundan 3 ish kuni) — bu nusxasi.`
    : mk.validUntil ? `Asl nusxa ${dmy(mk.validUntil)} gacha (tayyorlangan kundan 3 ish kuni) amal qiladi, keyin nusxasi beriladi.` : '';
  const body = `<div class="pg act vd"><div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="ttl">OYLIK MAOSH VEDOMOSTI</div><div class="dt">${esc(monTxt)}${prepared ? ` · tayyorlangan: ${esc(prepared)}` : ''}${num(run.version) > 1 ? ` · ${num(run.version)}-versiya` : ''}</div>
    <table class="t"><colgroup>${cols.map(c => `<col${c[1] ? ` style="width:${c[1]}mm"` : ''}>`).join('')}</colgroup><thead><tr><th class="rep" colspan="${cols.length}">${esc(rep)}</th></tr><tr>${cols.map(c => `<th>${esc(c[0])}</th>`).join('')}</tr></thead>
      <tbody>${rows || `<tr><td colspan="${cols.length}" class="c">Qator yo‘q</td></tr>`}
      <tr class="tot"><td></td><td>Jami: ${ls.length} xodim</td><td></td>${ks.map(k => `<td class="r">${m(sum(k))}</td>`).join('')}<td class="r">${m(total)}</td>${two(cardTot, total - cardTot)}<td></td></tr></tbody></table>
    ${fld('To‘lanadigan jami', `<b>${m(total)}</b> so‘m (${esc(W.sumWords(total, lang))})`)}
    ${hasCard ? fld('Shundan', `kartaga <b>${m(cardTot)}</b> so‘m (bank orqali), naqd <b>${m(total - cardTot)}</b> so‘m (kassadan)`) : ''}
    <div class="sgs">${line('HR menejer', sg.hr && sg.hr.byName, sg.hr ? `ma’lumot yuborgan: ${stamp(sg.hr.at)}` : '')}${line('Tuzdi: kassir', sg.cashier && sg.cashier.byName, sg.cashier ? `tayyorlagan: ${stamp(sg.cashier.at)}` : '')}
      ${line(chief.title, chief.name, '')}${line('Moliya menejeri', sg.fin && sg.fin.byName, st(sg.fin))}${line('Direktor', head.name || (sg.director && sg.director.byName), st(sg.director))}</div>
    ${valid ? `<div class="note">${esc(valid)}</div>` : ''}<div class="ft">${esc(ft.join(' · '))}</div></div>`;
  return page(`Oylik maosh vedomosti — ${monTxt}`, t, `<style>${PR_CSS}</style>${body}`);
}

// ---------------------------------------------------------------- kassa kitobi: yil muqovasi va guvohnoma (F2.12)
//   Yil oxirida kunlik KO-4 varaqlarining 1-nusxalari muqova bilan tikiladi, ip o'tkaziladi va muhrlanadi; guvohnoma — varaqlar soni
//   (raqam va so'z bilan), rahbar va bosh buxgalter imzosi, sana, muhr. cover — kassa_book_cover javobi. To'liq bo'lmasa (yil tugamagan,
//   ochiq kun, varaq raqamlari uzilgan, yopilgan kun yo'q) — «ҚОРАЛАМА» belgisi va sabablar: bunday nusxa tikilmaydi.
export function coverHtml(cover, ctx, W) {
  ctx = ctx || {}; cover = cover || {};
  const lang = langOf(ctx), t = T[lang], c = t.cv, o = ctx.org || {};
  const n = num(cover.sheets), draft = !cover.complete, warns = [];
  if (!cover.yearEnded) warns.push(c.notEnded);
  if ((cover.openDays || []).length) warns.push(c.open(cover.openDays.map(dmy).join(', ')));
  if ((cover.gaps || []).length) warns.push(c.gaps(cover.gaps.map(dmy).join(', ')));
  if (!num(cover.closedDays)) warns.push(c.noDays);
  const mark = Object.assign({}, ctx.mark || {}, draft ? { draft: true } : {});
  const marks = marksOf(null, Object.assign({}, ctx, { isTest: !!(ctx.isTest || cover.isTest), mark }), t);
  const nos = x => x && x.first ? c.range(x.first, x.last, x.count) : c.none;
  const warnHtml = draft ? `<div class="cvw"><b>${esc(c.warn)}:</b> ${esc(warns.join('; '))}</div>` : '';
  const head = pickSign(ctx, 1, null, t.head), chief = pickSign(ctx, 2, null, t.chief);
  const ft = footer({ id: `${cover.desk || ''} · ${cover.year || ''}` }, ctx, t);
  const cv = `<div class="pg cv"><div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="cvt">${esc(c.title)}</div><div class="cvs">${esc(c.sub)}</div>
    <div class="cvy">${esc(c.year(cover.year))}</div>
    <table class="t cvd"><tbody>
      <tr><td>${esc(c.desk)}</td><td><b>${esc(cover.deskName || cover.desk || '')}</b></td></tr>
      <tr><td>${esc(c.from)}</td><td>${esc(dmy(cover.firstDay) || '—')}</td></tr>
      <tr><td>${esc(c.to)}</td><td>${esc(dmy(cover.lastDay) || '—')}</td></tr>
      <tr><td>${esc(c.sheets)}</td><td><b>${n ? esc(c.range(cover.sheetFrom, cover.sheetTo, n)) : esc(c.none)}</b></td></tr>
      <tr><td>${esc(c.ko1)}</td><td>${esc(nos(cover.ko1))}</td></tr>
      <tr><td>${esc(c.ko2)}</td><td>${esc(nos(cover.ko2))}</td></tr>
    </tbody></table>${warnHtml}${ft}</div>`;
  const crt = `<div class="pg crt"><div class="hd">${orgBlock(o, t, lang)}${marksHtml(marks)}</div>
    <div class="cvt">${esc(c.cert)}</div>
    <p class="crtx">${esc(c.certText(n, W.countWords(n, lang)))}</p>
    ${sig(head.title, head.name)}${sig(chief.title, chief.name)}
    <div class="crtd">${esc(t.date)}: «____» ______________ 20____</div><div class="seal">${esc(t.seal)}</div>
    ${warnHtml}${ft}</div>`;
  return page(`${c.title} — ${cover.year || ''}`, t, cv + crt);
}

// ---------------------------------------------------------------- RP-23: kassirning oylik hisoboti (moliya reliz 61)
// Ichki hisobot (RP-02 kabi, qat'iy shakl emas) — FAQAT o'zbek lotin (egasi, 2026-12-18: «barchasi lotin harflarida chop etilishi kerak»;
//   chop etish tili boshqa ko'rsatilgan bo'lsa ham). rep — kassa_month_report() javobi (migration/kassa-month.sql): oy jamlari (KO-3 bilan
//   bir manba), kunlar (KO-4 jamlari, sanash, farq, orderlar soni, Z-hisobot, kassir), statiya va operatsiya bo'yicha, ogohlantirishlar.
//   Oy tugamagan yoki ochiq kun bor — «QORALAMA» (oraliq hisobot); sinov kassasi — «SINOV».
//   monthWarnings(rep, fmt)    — ogohlantirish qatorlari [{code, level, text}] (chop etish, XLSX va «Kassa» oynasi — bitta matn);
//   monthReportSheets(rep, ctx) — XLSX varaqlari: oy yakuni va kunlar, statiya / operatsiya; kassir ismi — faqat ismli nusxada (FD-28:
//                                 rep.masked = false — Direktor);
//   daySheets(book, ctx)        — kunlik hisobot (RP-02) Excel varaqlari (kassa_day_book javobi): kun yakuni, orderlar, statiya bo'yicha;
//                                 ismsiz nusxada (ctx.named yo'q — Direktordan boshqa) shaxs turi va o'quvchi ID bilan, asos va bekor
//                                 qilish sababi chiqmaydi (FD-28).
const MR = {
  title: 'KASSIRNING OYLIK HISOBOTI', form: 'RP-23', state: { open: 'ochiq', closed: 'yopilgan', verified: 'tekshirilgan' },
  sum: 'Oy yakuni', opening: 'Oy boshiga qoldiq', receipts: 'Kirim', payouts: 'Chiqim', closing: 'Oy oxiriga qoldiq', orders: n => `${n} ta order`,
  adj: 'Qayta ishga tushirish farqi (texnik dalolatnoma «D-»)', days: 'Kassa kunlari',
  daysTxt: (n, c, v, o) => `${n} ta: tekshirilgan ${v}, yopilgan (tekshirilmagan) ${c}${o ? `, ochiq ${o}` : ''}`,
  diffs: 'Sanash farqlari (kunni yopishda va smena topshirishda)', shortage: 'Kamomad', surplus: 'Ortiqcha', none: 'yo‘q',
  voids: 'Bekor qilingan orderlar', pcs: 'ta', nos: 'Order raqamlari',
  nosTxt: (f1, l1, f2, l2) => `kirim ${f1 ? f1 + '–' + l1 : 'yo‘q'}, chiqim ${f2 ? f2 + '–' + l2 : 'yo‘q'}`,
  tr: 'Ichki o‘tkazmalar (daromad ham, xarajat ham emas)', trTxt: (a, b) => `bankdan olindi ${a}, bankka topshirildi ${b}`,
  bad: 'DIQQAT: oy boshi + kirim − chiqim oy oxiriga teng emas — Direktorga xabar bering',
  byDay: 'Kunlar bo‘yicha', cols: ['Sana', 'Holat', 'Kun boshi', 'Kirim', 'Chiqim', 'Kun oxiri', 'Sanalgan', 'Farq', 'Orderlar K / Ch / bekor', 'Z-hisobot', 'Kassir'],
  total: 'Jami', noDays: 'Bu oyda kassa kuni yo‘q.', hand: 'smenada',
  byArt: 'Statiya bo‘yicha', code: 'Kod', art: 'Statiya', docs: 'Hujjat', inn: 'Kirim', out: 'Chiqim', transfer: 'ichki o‘tkazma', noArt: '(statiyasiz)',
  byOp: 'Operatsiya bo‘yicha', op: 'Operatsiya', cnt: 'Soni',
  warn: 'Ogohlantirishlar', warnNone: 'Ogohlantirish yo‘q.',
  z: { ok: 'mos', none: 'kiritilmagan', miss: 'yo‘q', diff: 'farq', na: '–', open: 'kiritilgan', off: 'tekshirilmagan' },
  cashier: 'Kassir', chief: 'Tekshirdi: bosh buxgalter', draft: 'QORALAMA', test: 'SINOV', printed: 'chop etildi', id: 'Hisobot',
  src: 'Manba — kassa kunlari (KO-4 jamlari) va o‘tkazilgan kirim / chiqim orderlari (KO-3 bilan bir manba); statiya — amaldagi (qayta tasnif dalolatnomasidan keyingi).',
  fd28: 'Ismsiz nusxa (FD-28): kassir ismlari chiqmaydi; to‘liq nusxa — Direktorda',
};
const somPlain = v => { const n = Math.round(num(v)); return (n < 0 ? '−' : '') + String(Math.abs(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + ' so‘m'; };
const mrDays = xs => (xs || []).map(dmy).filter(Boolean).join(', ');
// Kun qatoridagi Z-hisobot holati (qisqa matn): kerak bo'lmagan / sinov kassasi — «–»
function mrZ(d) {
  const z = (d && d.z) || {};
  if (z.off) return d.status === 'open' ? MR.z.na : MR.z.off;   // reliz 63: tekshiruv vaqtincha o'chirilgan kun
  if (!z.applies) return MR.z.na;
  if (z.missing) return MR.z.miss;
  if (!z.recorded) return d.status !== 'open' && z.needed ? MR.z.none : MR.z.na;
  const no = z.no ? '№ ' + z.no : MR.z.open;
  return d.status === 'open' ? no : `${no} — ${z.ok === false ? MR.z.diff : MR.z.ok}`;
}
// Oy bo'yicha bitta kassir (hamma kunda bir xil kassa egasi) — imzo qatoriga; bir nechta bo'lsa — bo'sh (qo'lda yoziladi)
const mrCashier = days => { const xs = [...new Set((days || []).map(d => d && d.cashierName).filter(Boolean))]; return xs.length === 1 ? xs[0] : ''; };
export function monthWarnings(rep, fmt) {
  const f = typeof fmt === 'function' ? fmt : somPlain;
  const how = k => k === 'handover' ? 'smena topshirishda' : 'kunni yopishda';
  const items = w => (w.items || []).map(i => `${dmy(i.day)} — ${f(i.amount)} (${how(i.kind)})`).join('; ');
  const TX = {
    unclosed: w => `Yopilmagan kunlar: ${mrDays(w.days)} — pulni sanab, kunni yoping`,
    shortage: w => `Kamomad: ${items(w)}; jami ${f(w.sum)}`,
    surplus: w => `Ortiqcha: ${items(w)}; jami ${f(w.sum)}`,
    small: w => `Mayda farq (${f(w.step)}dan kam, qo‘lda bo‘lmaydigan pul): ${items(w)}`,   // reliz 71
    handover: w => `Qabul qilinmagan smena topshirish: ${mrDays(w.days)}`,
    unverified: w => `Tekshirilmagan kunlar: ${mrDays(w.days)}`,
    z: w => `Z-hisobot kiritilmagan yoki tizim bilan mos emas: ${mrDays(w.days)}`,
    pending: w => `Hali bog‘lanmagan yozuvlar bilan yopilgan kunlar (qurilma navbati, «Q» blankalari): ${mrDays(w.days)}`,
    undecided: w => `Qarori kutilayotgan kamomad: ${num(w.n)} ta, ${f(w.sum)} (Direktor qarori)`,
    unbalanced: () => 'Qoldiqlar mos emas: oy boshi + kirim − chiqim oy oxiriga teng emas — Direktorga xabar bering',
  };
  return ((rep && rep.warnings) || []).filter(w => w && w.code).map(w => ({ code: w.code, level: w.level === 'bad' ? 'bad' : w.level === 'info' ? 'info' : 'warn',
    text: (TX[w.code] || (x => `${x.code}: ${num(x.n)}`))(w) }));
}
const CSS_MR = CSS_RP.replace('@page{size:A4 portrait;margin:12mm 10mm 12mm 18mm}', '@page{size:A4 landscape;margin:10mm 10mm 10mm 14mm}')
  + '.dt8 th,.dt8 td{font-size:8pt;padding:.5mm 1mm}.dt8 tr.vd td{color:#444}.src{font-size:7.5pt;margin-top:2mm}\n';
export function monthReportHtml(rep, ctx, W) {
  ctx = ctx || {}; rep = rep || {};
  const t = T['uz-latn'], o = ctx.org || {}, tt = rep.totals || {}, days = rep.days || [];
  const m = v => esc(money(W, v));
  const sgn = v => num(v) === 0 ? '–' : `${num(v) > 0 ? '+' : '−'}${esc(money(W, Math.abs(num(v))))}`;
  const kv = (k, v, cls) => `<tr><td>${k}</td><td class="r${cls ? ' ' + cls : ''}" style="width:62mm">${v}</td></tr>`;
  const per = mxPerOf(rep, t) + (rep.desk && rep.desk.name ? ' · ' + rep.desk.name : '');
  const marks = []; if (ctx.isTest || (rep.desk && rep.desk.isTest)) marks.push(MR.test); if (!rep.ended || rep.hasOpen) marks.push(MR.draft);
  // 1) oy yakuni
  const dTxt = [num(tt.shortage) ? `${MR.shortage.toLowerCase()} ${money(W, tt.shortage)}` : '', num(tt.surplus) ? `${MR.surplus.toLowerCase()} ${money(W, tt.surplus)}` : '']
    .filter(Boolean).join('; ') || MR.none;
  const sum = `<table><tbody>
    ${kv(esc(MR.opening), m(rep.opening))}
    ${kv(`${esc(MR.receipts)} (${esc(MR.orders(num(tt.nIn)))})`, m(tt.in))}
    ${kv(`${esc(MR.payouts)} (${esc(MR.orders(num(tt.nOut)))})`, m(tt.out))}
    ${num(rep.restartAdj) ? kv(esc(MR.adj), sgn(rep.restartAdj)) : ''}
    ${kv(`<b>${esc(MR.closing)}</b>`, m(rep.closing), 'b')}
    ${kv(esc(MR.days), esc(MR.daysTxt(num(tt.days), num(tt.closedDays), num(tt.verifiedDays), num(tt.openDays))))}
    ${kv(esc(MR.diffs), `<b>${esc(dTxt)}</b>`)}
    ${num(tt.voids) ? kv(esc(MR.voids), `${esc(String(num(tt.voids)))} ${esc(MR.pcs)}`) : ''}
    ${tt.firstKo1 || tt.firstKo2 ? kv(esc(MR.nos), esc(MR.nosTxt(tt.firstKo1, tt.lastKo1, tt.firstKo2, tt.lastKo2))) : ''}
    ${num(tt.transferIn) || num(tt.transferOut) ? kv(esc(MR.tr), esc(MR.trTxt(money(W, tt.transferIn), money(W, tt.transferOut)))) : ''}
  </tbody></table>${rep.balanced === false ? `<p class="warn">${esc(MR.bad)}</p>` : ''}`;
  // 2) kunlar (ochiq kun — joriy qoldiq, sanash va farqsiz)
  const dRow = d => { const hd = (d.handoverDiffs || []).map(num).filter(x => x !== 0), open = d.status === 'open';
    return `<tr${open ? ' class="vd"' : ''}><td class="c">${esc(dmy(d.day))}</td><td class="c">${esc(MR.state[d.status] || d.status || '')}</td>
      <td class="r">${m(d.opening)}</td><td class="r">${m(d.in)}</td><td class="r">${m(d.out)}</td><td class="r">${m(d.closing)}</td>
      <td class="r">${open || d.counted == null ? '' : m(d.counted)}</td>
      <td class="r">${open ? '' : sgn(d.diff)}${hd.length ? `<br><span class="sm">${esc(MR.hand)}: ${hd.map(sgn).join(', ')}</span>` : ''}</td>
      <td class="c">${num(d.nIn)} / ${num(d.nOut)} / ${num(d.voids)}</td><td class="c sm">${esc(mrZ(d))}</td><td class="sm">${esc(d.cashierName || '')}</td></tr>`; };
  const W8 = ['17mm', '19mm', '25mm', '25mm', '25mm', '25mm', '25mm', '24mm', '20mm', '24mm', ''];
  const dayTbl = days.length ? `<table class="dt8"><thead><tr>${MR.cols.map((h, i) => `<th${W8[i] ? ` style="width:${W8[i]}"` : ''}>${esc(h)}</th>`).join('')}</tr></thead><tbody>
      ${days.map(dRow).join('')}
      <tr><td colspan="3" class="b">${esc(MR.total)}</td><td class="r b">${m(tt.in)}</td><td class="r b">${m(tt.out)}</td><td colspan="2"></td><td class="r b">${sgn(days.reduce((s, d) => s + num(d.diff) + num(d.handoverDiff), 0))}</td>
        <td class="c b">${num(tt.nIn)} / ${num(tt.nOut)} / ${num(tt.voids)}</td><td colspan="2"></td></tr></tbody></table>` : `<p>${esc(MR.noDays)}</p>`;
  // 3) statiya bo'yicha, 4) operatsiya bo'yicha
  const arts = rep.byArticle || [], ops = rep.byOp || [];
  const sumF = (xs, f) => xs.filter(x => x.form === f).reduce((s, x) => s + num(x.amount), 0);
  const artSec = arts.length ? `<table><thead><tr><th style="width:16mm">${esc(MR.code)}</th><th>${esc(MR.art)}</th><th style="width:16mm">${esc(MR.docs)}</th><th style="width:34mm">${esc(MR.inn)}</th><th style="width:34mm">${esc(MR.out)}</th></tr></thead><tbody>
      ${arts.map(a => `<tr><td class="c">${esc(a.articleId || '—')}</td><td>${esc(a.nameUz || a.articleId || MR.noArt)}${a.transfer ? ` <span class="sm">(${esc(MR.transfer)})</span>` : ''}</td><td class="c">${num(a.count)}</td>
        <td class="r">${a.form === 'KO1' ? m(a.amount) : ''}</td><td class="r">${a.form === 'KO2' ? m(a.amount) : ''}</td></tr>`).join('')}
      <tr><td colspan="3" class="b">${esc(MR.total)}</td><td class="r b">${m(sumF(arts, 'KO1'))}</td><td class="r b">${m(sumF(arts, 'KO2'))}</td></tr></tbody></table>` : '';
  const opSec = ops.length ? `<table><thead><tr><th>${esc(MR.op)}</th><th style="width:16mm">${esc(MR.cnt)}</th><th style="width:34mm">${esc(MR.inn)}</th><th style="width:34mm">${esc(MR.out)}</th></tr></thead><tbody>
      ${ops.map(x => `<tr><td>${esc(x.nameUz || x.op || '')}</td><td class="c">${num(x.count)}</td><td class="r">${x.form === 'KO1' ? m(x.amount) : ''}</td><td class="r">${x.form === 'KO2' ? m(x.amount) : ''}</td></tr>`).join('')}
      <tr><td class="b">${esc(MR.total)}</td><td class="c b">${ops.reduce((s, x) => s + num(x.count), 0)}</td><td class="r b">${m(sumF(ops, 'KO1'))}</td><td class="r b">${m(sumF(ops, 'KO2'))}</td></tr></tbody></table>` : '';
  // 5) ogohlantirishlar
  const ws = monthWarnings(rep, v => money(W, v));
  const warnSec = ws.length ? ws.map(w => `<p${w.level === 'bad' ? ' class="warn"' : ''}>• ${esc(w.text)}</p>`).join('') : `<p>${esc(MR.warnNone)}</p>`;
  const secs = [[MR.sum, sum], [MR.byDay, dayTbl], [MR.byArt, artSec], [MR.byOp, opSec], [MR.warn, warnSec]].filter(x => x[1]);
  const chief = pickSign(ctx, 2, null, t.chief);
  const at = stamp(ctx.printedAt), ft = [`${MR.id}: ${(rep.desk && rep.desk.id) || ''} ${rep.month || ''}`];
  if (at || ctx.printedBy) ft.push(`${MR.printed}: ${[at, ctx.printedBy].filter(Boolean).join(', ')}`);
  const title = `${MR.title} — ${mxPerOf(rep, t)}`;
  const body = `<div class="hd">${orgBlock(o, t, 'uz-latn')}${marksHtml(marks)}</div>
    <h1>${esc(MR.title)} <span style="font-weight:normal;font-size:9pt">(${esc(MR.form)})</span></h1><div class="dt">${esc(per)}</div>
    ${secs.map((x, i) => `<h2>${i + 1}. ${esc(x[0])}</h2>${x[1]}`).join('')}
    <div class="src">${esc(MR.src)}</div>
    <div class="sigs">${sig(MR.cashier, mrCashier(days))}${sig(MR.chief, chief.name)}</div>
    <div class="ft">${esc(ft.join(' · '))}</div>`;
  return `<!DOCTYPE html><html lang="uz"><head><meta charset="utf-8"><title>${esc(title)}</title><style>${CSS_MR}</style></head><body>${body}</body></html>`;
}
export function monthReportSheets(rep, ctx) {
  ctx = ctx || {}; rep = rep || {};
  const t = T['uz-latn'], o = ctx.org || {}, tt = rep.totals || {}, days = rep.days || [], named = rep.masked === false;
  const per = mxPerOf(rep, t) + (rep.desk && rep.desk.name ? ' · ' + rep.desk.name : '') + (rep.desk && rep.desk.isTest ? ' · SINOV' : '');
  const H = ['Sana', 'Holat', 'Kun boshi', 'Kirim', 'Chiqim', 'Kun oxiri', 'Sanalgan', 'Farq (kunni yopishda)', 'Farq (smena topshirishda)', 'Kirim orderlari', 'Chiqim orderlari',
    'Bekor qilingan', 'Z-hisobot', ...(named ? ['Kassir', 'Yopdi', 'Tekshirdi'] : [])];
  const rows = [[xlOrgName(o, false)], [`${MR.title} (${MR.form})`], [per + ((!rep.ended || rep.hasOpen) ? ' · oraliq hisobot (QORALAMA)' : '')], named ? [] : [MR.fd28], [],
    [MR.opening, xlMoney(rep.opening)], [MR.receipts, xlMoney(tt.in), MR.orders(num(tt.nIn))], [MR.payouts, xlMoney(tt.out), MR.orders(num(tt.nOut))]];
  if (num(rep.restartAdj)) rows.push([MR.adj, xlMoney(rep.restartAdj)]);
  rows.push([MR.closing, xlMoney(rep.closing)], [MR.days, num(tt.days), MR.daysTxt(num(tt.days), num(tt.closedDays), num(tt.verifiedDays), num(tt.openDays))],
    [MR.shortage, xlMoney(tt.shortage)], [MR.surplus, xlMoney(tt.surplus)], [MR.voids, num(tt.voids)]);
  if (rep.balanced === false) rows.push([MR.bad]);
  rows.push([], H);
  days.forEach(d => { const open = d.status === 'open';
    rows.push([xlDate(d.day), MR.state[d.status] || d.status || '', xlMoney(d.opening), xlMoney(d.in), xlMoney(d.out), xlMoney(d.closing),
      open || d.counted == null ? '' : xlMoney(d.counted), open || d.diff == null ? '' : xlMoney(d.diff), num(d.handoverDiff) ? xlMoney(d.handoverDiff) : '',
      num(d.nIn), num(d.nOut), num(d.voids), mrZ(d), ...(named ? [d.cashierName || '', d.closedByName || '', d.verifiedByName || ''] : [])]); });
  if (!days.length) rows.push([MR.noDays]);
  rows.push([MR.total, '', '', xlMoney(tt.in), xlMoney(tt.out), '', '', xlMoney(days.reduce((s, d) => s + num(d.diff), 0)), xlMoney(days.reduce((s, d) => s + num(d.handoverDiff), 0)),
    num(tt.nIn), num(tt.nOut), num(tt.voids)]);
  const ws = monthWarnings(rep, somPlain);
  rows.push([], [MR.warn]); (ws.length ? ws.map(w => [w.text]) : [[MR.warnNone]]).forEach(r => rows.push(r));
  rows.push([], [MR.src]);
  const arts = rep.byArticle || [], ops = rep.byOp || [];
  const sumF = (xs, f) => xs.filter(x => x.form === f).reduce((s, x) => s + num(x.amount), 0);
  const fl = f => f === 'KO1' ? 'Kirim' : 'Chiqim';
  const r2 = [[xlOrgName(o, false)], [`${MR.byArt}; ${MR.byOp.toLowerCase()} (${MR.form})`], [per], [], ['Shakl', MR.code, MR.art, 'Hujjatlar', 'Kirim', 'Chiqim', 'Ichki o‘tkazma']];
  arts.forEach(a => r2.push([fl(a.form), a.articleId || '', a.nameUz || MR.noArt, num(a.count), a.form === 'KO1' ? xlMoney(a.amount) : '', a.form === 'KO2' ? xlMoney(a.amount) : '', a.transfer ? 'ha' : '']));
  r2.push([MR.total, '', '', '', xlMoney(sumF(arts, 'KO1')), xlMoney(sumF(arts, 'KO2'))]);
  r2.push([], ['Shakl', MR.op, MR.cnt, 'Kirim', 'Chiqim']);
  ops.forEach(x => r2.push([fl(x.form), x.nameUz || x.op || '', num(x.count), x.form === 'KO1' ? xlMoney(x.amount) : '', x.form === 'KO2' ? xlMoney(x.amount) : '']));
  r2.push([MR.total, '', ops.reduce((s, x) => s + num(x.count), 0), xlMoney(sumF(ops, 'KO1')), xlMoney(sumF(ops, 'KO2'))]);
  return [{ name: 'RP-23 Oylik hisobot', rows, cols: [{ wch: 14 }, { wch: 14 }, ...Array.from({ length: 7 }, () => ({ wch: 16 })), { wch: 10 }, { wch: 10 }, { wch: 10 }, { wch: 18 }, ...(named ? [{ wch: 24 }, { wch: 24 }, { wch: 24 }] : [])] },
          { name: 'Statiyalar', rows: r2, cols: [{ wch: 10 }, { wch: 32 }, { wch: 40 }, { wch: 10 }, { wch: 16 }, { wch: 16 }, { wch: 14 }] }];
}
const DAY_FD28 = 'Ismsiz nusxa (FD-28): shaxslar turi va o‘quvchi ID bilan, asos va bekor qilish sababi chiqmaydi; to‘liq nusxa — Direktorda';
export function daySheets(book, ctx) {
  ctx = ctx || {}; book = book || {};
  const t = T['uz-latn'], o = ctx.org || {}, d = book.day || {}, named = !!ctx.named, closed = !!d.status && d.status !== 'open';
  const rules = {}; (ctx.rules || []).forEach(x => { if (x && x.op) rules[x.op] = x; });
  const opName = op => { const x = rules[op]; return x ? (x.nameUz || op) : (op || ''); };
  const all = (book.docs || []).filter(x => x.form === 'KO1' || x.form === 'KO2');
  const LBL = { student: 'o‘quvchi', employee: 'xodim', counterparty: 'kontragent', bank: 'bank', founder: 'ta’sischi', other: 'boshqa shaxs' };
  const party = x => named || x.isSystem ? texts(x, t).party : [LBL[x.partyType] || '', x.partyType === 'student' ? (x.partyId || '') : ''].filter(Boolean).join(' ');
  const receipts = closed ? num(d.receipts) : num(d.receiptsLive), payouts = closed ? num(d.payouts) : num(d.payoutsLive), closing = closed ? num(d.closing) : num(d.balance);
  const n1 = all.filter(x => x.form === 'KO1' && x.status === 'posted').length, n2 = all.filter(x => x.form === 'KO2' && x.status === 'posted').length;
  const H = ['№', 'Vaqt', 'Hujjat', 'Operatsiya', 'Kimdan / kimga', 'Statiya', 'Kirim, so‘m', 'Chiqim, so‘m', 'Holat', ...(named ? ['Asos'] : [])];
  const rows = [[xlOrgName(o, false)], [`KASSIRNING KUNLIK HISOBOTI — ${dmy(d.day)} (RP-02)`],
    [[R.uz.state[d.status] || '', ctx.isTest || book.isTest ? 'SINOV' : ''].filter(Boolean).join(' · ')], named ? [] : [DAY_FD28], [],
    ['Kun boshiga qoldiq', xlMoney(d.opening)], ['Kirim', xlMoney(receipts), MR.orders(n1)], ['Chiqim', xlMoney(payouts), MR.orders(n2)], ['Kun oxiriga qoldiq', xlMoney(closing)]];
  if (closed) rows.push(['Sanab chiqilgan naqd pul', xlMoney(d.counted)], ['Farq (kunni yopishda)', xlMoney(d.diff)]);
  if (num(d.handoverDiff)) rows.push(['Farq (smena topshirishda)', xlMoney(d.handoverDiff)]);
  rows.push([], H);
  all.forEach((x, i) => { const v = x.status === 'void', isIn = x.form === 'KO1';
    const arts = [...new Set((x.lines || []).filter(l => l.cash !== false).map(l => l.articleId || '').filter(Boolean))].join(', ');
    rows.push([i + 1, (stamp(x.postedAt) || '').slice(11), docNo(x, t), opName(x.op), party(x), arts, isIn && !v ? xlMoney(x.amount) : '', !isIn && !v ? xlMoney(x.amount) : '',
      v ? 'bekor qilingan' + (named && x.voidReason ? ': ' + x.voidReason : '') + ` (${somPlain(x.amount)})` : 'o‘tkazilgan', ...(named ? [texts(x, t).basis] : [])]); });
  if (!all.length) rows.push(['Hujjat yo‘q']);
  rows.push([], ['', '', '', '', '', MR.total, xlMoney(receipts), xlMoney(payouts)]);
  const arts = book.byArticle || [];
  const r2 = [[xlOrgName(o, false)], [`Statiya bo‘yicha — ${dmy(d.day)} (RP-02)`], [], [MR.code, MR.art, 'Hisobvaraq', 'Kirim, so‘m', 'Chiqim, so‘m', 'Ichki o‘tkazma']];
  arts.forEach(a => r2.push([a.articleId || '', a.nameUz || MR.noArt, a.form === 'KO1' ? (a.credit || '') : (a.debit || ''), a.form === 'KO1' ? xlMoney(a.amount) : '', a.form === 'KO2' ? xlMoney(a.amount) : '', a.transfer ? 'ha' : '']));
  r2.push([MR.total, '', '', xlMoney(arts.filter(a => a.form === 'KO1').reduce((s, a) => s + num(a.amount), 0)), xlMoney(arts.filter(a => a.form === 'KO2').reduce((s, a) => s + num(a.amount), 0))]);
  return [{ name: 'Kun ' + dmy(d.day), rows, cols: [{ wch: 5 }, { wch: 7 }, { wch: 9 }, { wch: 26 }, { wch: 30 }, { wch: 14 }, { wch: 15 }, { wch: 15 }, { wch: 22 }, ...(named ? [{ wch: 36 }] : [])] },
          { name: 'Statiyalar', rows: r2, cols: [{ wch: 10 }, { wch: 40 }, { wch: 12 }, { wch: 15 }, { wch: 15 }, { wch: 14 }] }];
}
