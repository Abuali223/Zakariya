\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-seed.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-seed.sql — MOLIYA ISH REJASI, 1a-BOSQICH: BOSHLANG'ICH MA'LUMOTNOMALAR (docs/moliya/buxgalteriya-ish-reja.md §4.2, §4.4, §4.5).
--   Ishchi hisobvaraqlar rejasi (BHMS 21), statiyalar katalogi (IN 7, EX 44, OP 24 = 75), «Buxgalteriya»dagi 21 eski toifa → statiya
--   mosligi, kassa operatsiyalari qoidalari.
--   HAMMASI «ON CONFLICT DO NOTHING»: qayta ishga tushirilganda (har deploy) MAVJUD qator o'zgarmaydi — buxgalter/Direktor kiritgan
--   tuzatish saqlanadi. Mavjud qatorni o'zgartirish kerak bo'lsa — alohida, aniq UPDATE bilan (sababi yozilgan holda).
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2).
-- =====================================================================

-- ---------- 1) Ishchi hisobvaraqlar rejasi (§4.2). kind: A aktiv, P passiv, KA kontraktiv, T tranzit, BT balansdan tashqari, X texnik ----------
insert into public.gl_accounts (code, "nameUz", "nameRu", kind, analytics, note, "sortOrder") values
  ('0130', 'Mashina va asbob-uskunalar', 'Машины и оборудование', 'A', '{FA}', 'asosiy vositalar (buxgalter reyestri)', 10),
  ('0140', 'Mebel va ofis jihozlari', 'Мебель и офисное оборудование', 'A', '{FA}', 'asosiy vositalar (buxgalter reyestri)', 20),
  ('0150', 'Kompyuter jihozlari va hisoblash texnikasi', 'Компьютерное оборудование и вычислительная техника', 'A', '{FA}', 'asosiy vositalar (buxgalter reyestri)', 30),
  ('0160', 'Transport vositalari', 'Транспортные средства', 'A', '{FA}', 'ixtiyoriy, asosiy vositalar (buxgalter reyestri)', 40),
  ('0190', 'Boshqa asosiy vositalar', 'Прочие основные средства', 'A', '{FA}', 'asosiy vositalar (buxgalter reyestri)', 50),
  ('0230', 'Mashina va asbob-uskunalarning eskirishi', 'Износ машин и оборудования', 'KA', '{FA}', 'qo‘lda jurnal', 60),
  ('0240', 'Mebel va ofis jihozlarining eskirishi', 'Износ мебели и офисного оборудования', 'KA', '{FA}', 'qo‘lda jurnal', 70),
  ('0250', 'Kompyuter jihozlari va hisoblash texnikasining eskirishi', 'Износ компьютерного оборудования и вычислительной техники', 'KA', '{FA}', 'qo‘lda jurnal', 80),
  ('0260', 'Transport vositalarining eskirishi', 'Износ транспортных средств', 'KA', '{FA}', 'ixtiyoriy, qo‘lda jurnal', 90),
  ('0290', 'Boshqa asosiy vositalarning eskirishi', 'Износ прочих основных средств', 'KA', '{FA}', 'qo‘lda jurnal', 100),
  ('0430', 'Dasturiy ta’minot', 'Программное обеспечение', 'A', '{FA}', 'ixtiyoriy, doimiy litsenziya', 110),
  ('0530', 'Dasturiy ta’minotning amortizatsiyasi', 'Амортизация программного обеспечения', 'KA', '{FA}', 'qo‘lda jurnal', 120),
  ('0820', 'Asosiy vositalarni xarid qilish', 'Приобретение основных средств', 'A', '{C}', 'kapital qo‘yilma', 130),
  ('0830', 'Nomoddiy aktivlarni xarid qilish', 'Приобретение нематериальных активов', 'A', '{C}', 'ixtiyoriy, kapital qo‘yilma', 140),
  ('0870', 'Operativ ijaraga olingan asosiy vositalarga kapital qo‘yilmalar', 'Капитальные вложения в основные средства, полученные по оперативной аренде', 'A', '{C}', 'ijaradagi bino (0870 da qoladi)', 150),
  ('1010', 'Xom ashyo va materiallar', 'Сырье и материалы', 'A', '{A}', 'oziq-ovqat zaxirasi', 160),
  ('1050', 'Qurilish materiallari', 'Строительные материалы', 'A', '{A}', 'ixtiyoriy', 170),
  ('1080', 'Inventar va xo‘jalik jihozlari', 'Инвентарь и хозяйственные принадлежности', 'A', '{A}', 'kitob, idish, kichik inventar', 180),
  ('1090', 'Boshqa materiallar', 'Прочие материалы', 'A', '{A}', 'sarf materiallari', 190),
  ('2010', 'Asosiy ishlab chiqarish', 'Основное производство', 'A', '{A,DEP}', 'xizmat tannarxi (→ 9130)', 200),
  ('2910', 'Ombordagi tovarlar', 'Товары на складах', 'A', '{A,DEP}', 'ixtiyoriy, sotish uchun forma', 210),
  ('3110', 'Oldindan to‘langan operativ ijara haqi', 'Предоплаченная оперативная аренда', 'A', '{C}', 'oldindan to‘lov (MC-4)', 220),
  ('3120', 'Oldindan to‘langan xizmat haqi', 'Предоплаченные услуги', 'A', '{C}', 'oldindan to‘lov (MC-4)', 230),
  ('3190', 'Boshqa kelgusi davr xarajatlari', 'Прочие расходы будущих периодов', 'A', '{C}', 'oldindan to‘lov (MC-4)', 240),
  ('4010', 'Xaridorlar va buyurtmachilardan olinadigan to‘lovlar', 'Счета к получению от покупателей и заказчиков', 'A', '{S,M,P}', 'o‘quv haqi (4010 + to‘lovchi turi)', 250),
  ('4210', 'Ish haqi bo‘yicha berilgan bo‘naklar', 'Авансы, выданные по оплате труда', 'A', '{E}', 'ish haqi avansi', 260),
  ('4220', 'Xizmat safarlariga berilgan bo‘naklar', 'Авансы, выданные на служебные командировки', 'A', '{E}', 'ixtiyoriy, safar', 270),
  ('4230', 'Umumxo‘jalik xarajatlari uchun berilgan bo‘naklar', 'Авансы, выданные на общехозяйственные расходы', 'A', '{E}', 'zavxoz, oshpaz, karta (hisobdorlar)', 280),
  ('4290', 'Xodimlarga berilgan boshqa bo‘naklar', 'Прочие авансы, выданные персоналу', 'A', '{E}', 'xodim-rahbarga berilgan pul', 290),
  ('4310', 'TMZ uchun mol yetkazib beruvchilarga berilgan bo‘naklar', 'Авансы, выданные поставщикам и подрядчикам под ТМЦ', 'A', '{C}', 'oldindan to‘lov', 300),
  ('4330', 'Boshqa berilgan bo‘naklar', 'Прочие авансы выданные', 'A', '{C}', 'oldindan to‘lov', 310),
  ('4410', 'Byudjetga bo‘nak to‘lovlari', 'Авансовые платежи по налогам и сборам в бюджет (по видам)', 'A', '{TX}', 'ortiqcha soliq (qayta tasnif)', 320),
  ('4520', 'Davlat maqsadli jamg‘armalariga bo‘nak to‘lovlari', 'Авансовые платежи в государственные целевые фонды (по видам)', 'A', '{TX}', 'ortiqcha to‘lov (qayta tasnif)', 330),
  ('4610', 'Ta’sischilarning ustav kapitali ulushlari bo‘yicha qarzi', 'Задолженность учредителей по вкладам в уставный капитал', 'A', '{C,E,S}', 'ixtiyoriy, ta’sischi', 340),
  ('4720', 'Berilgan qarzlar bo‘yicha xodimlar qarzi', 'Задолженность персонала по предоставленным займам', 'A', '{C,E,S}', 'ixtiyoriy, xodim qarzi', 350),
  ('4730', 'Moddiy zararni qoplash bo‘yicha xodimlar qarzi', 'Задолженность персонала по возмещению материального ущерба', 'A', '{C,E,S}', 'tasdiqlangan kamomad', 360),
  ('4790', 'Xodimlarning boshqa qarzlari', 'Прочая задолженность персонала', 'A', '{C,E,S}', 'xodim qarzi', 370),
  ('4890', 'Boshqa debitorlik qarzlar', 'Задолженность прочих дебиторов', 'A', '{C,E,S}', 'ta’sischiga berilgan pul', 380),
  ('4910', 'Shubhali qarzlar rezervi', 'Резерв по сомнительным долгам', 'KA', '{C,E,S}', 'rezerv', 390),
  ('5010', 'Milliy valyutadagi pul mablag‘lari', 'Денежные средства в национальной валюте', 'A', '{K,B}', 'KASSA (KO-4 ning yagona hisobvarag‘i)', 400),
  ('5020', 'Chet el valyutasidagi pul mablag‘lari', 'Денежные средства в иностранной валюте', 'A', '{K,B}', 'ixtiyoriy, faqat zarur bo‘lsa', 410),
  ('5110', 'Hisob-kitob hisobvarag‘i', 'Расчетный счет', 'A', '{B}', 'bank', 420),
  ('5210', 'Mamlakat ichidagi chet el valyutasi hisobvaraqlari', 'Валютные счета внутри страны', 'A', '{K,B}', 'ixtiyoriy, faqat zarur bo‘lsa', 430),
  ('5530', 'Boshqa maxsus hisobvaraqlar', 'Прочие специальные счета', 'A', '{B}', 'korporativ karta', 440),
  ('5710', 'Yo‘ldagi pul mablag‘ (o‘tkazma)lari', 'Денежные средства (переводы) в пути', 'A', '{CH}', 'POS, Click, Uzum, Payme, QR; bankka topshirilgan naqd', 450),
  ('5910', 'Kamomadlar va qiymatliklarning buzilishidan yo‘qotishlar', 'Недостачи и потери от порчи ценностей', 'A', '{E}', 'qarori kutilayotgan kamomad', 460),
  ('6010', 'Mol yetkazib beruvchilar va pudratchilarga to‘lovlar', 'Счета к оплате поставщикам и подрядчикам', 'P', '{C,S,P}', 'yetkazib beruvchi', 470),
  ('6310', 'Xaridorlar va buyurtmachilardan olingan bo‘naklar', 'Авансы, полученные от покупателей и заказчиков', 'P', '{C,S,P}', 'o‘quvchi avansi', 480),
  ('6390', 'Boshqa olingan bo‘naklar', 'Прочие полученные авансы', 'P', '{C,S,P}', 'aniqlanmagan kirim', 490),
  ('6410', 'Byudjetga to‘lovlar bo‘yicha qarzlar', 'Задолженность по платежам в бюджет (по видам)', 'P', '{TX,C}', 'JShDS va soliqlar', 500),
  ('6520', 'Davlat maqsadli jamg‘armalariga to‘lovlar', 'Платежи в государственные целевые фонды', 'P', '{TX,C}', 'ijtimoiy soliq, INPS', 510),
  ('6610', 'To‘lanadigan dividendlar', 'Дивиденды к оплате', 'P', '{TX,C}', 'ixtiyoriy, dividend', 520),
  ('6710', 'Ish haqi bo‘yicha xodimlar bilan hisob-kitoblar', 'Расчеты с персоналом по оплате труда', 'P', '{E}', 'ish haqi', 530),
  ('6720', 'Deponentlangan ish haqi', 'Депонированная заработная плата', 'P', '{E}', 'olinmagan ish haqi', 540),
  ('6810', 'Qisqa muddatli kreditlar', 'Краткосрочные банковские кредиты', 'P', '{C}', 'ixtiyoriy, qarzlar', 550),
  ('6820', 'Qisqa muddatli qarzlar', 'Краткосрочные займы', 'P', '{C}', 'qarzlar', 560),
  ('6910', 'To‘lanadigan operativ ijara', 'Оперативная аренда к оплате', 'P', '{C,E}', 'ijara', 570),
  ('6970', 'Hisobdor shaxslarga bo‘lgan qarzlar', 'Задолженность подотчетным лицам', 'P', '{C,E}', 'ortiqcha sarf', 580),
  ('6990', 'Boshqa majburiyatlar', 'Прочие обязательства', 'P', '{C,E}', 'ushlanma, agentlik tushumi', 590),
  ('7820', 'Uzoq muddatli qarzlar', 'Долгосрочные займы', 'P', '{C}', 'ixtiyoriy, qarzlar', 600),
  ('8330', 'Pay va ulushlar', 'Паи и вклады', 'P', '{}', 'ustav', 610),
  ('8530', 'Tekinga olingan mulk', 'Безвозмездно полученное имущество', 'P', '{}', '8840 → 8530', 620),
  ('8710', 'Hisobot davrining taqsimlanmagan foydasi', 'Нераспределенная прибыль (непокрытый убыток) отчетного периода', 'P', '{}', 'natija', 630),
  ('8720', 'Jamg‘arilgan foyda', 'Накопленная прибыль (непокрытый убыток)', 'P', '{}', 'o‘tgan yillar natijasi', 640),
  ('8840', 'Maqsadli foydalaniladigan soliq imtiyozlari', 'Налоговые льготы с целевым использованием', 'P', '{}', 'SK 483-modda maqsadli mablag‘i', 650),
  ('8910', 'Kelgusi xarajatlar va to‘lovlar rezervlari', 'Резервы предстоящих расходов и платежей', 'P', '{}', 'ixtiyoriy, ta’til rezervi', 660),
  ('9020', 'Tovarlarni sotishdan daromadlar', 'Доходы от реализации товаров', 'T', '{SV,M,DT}', 'ixtiyoriy, forma', 670),
  ('9030', 'Ishlar bajarish va xizmatlar ko‘rsatishdan daromadlar', 'Доходы от выполнения работ и оказания услуг', 'T', '{SV,M,DT}', 'o‘quv haqi', 680),
  ('9050', 'Xaridorlar va buyurtmachilarga berilgan chegirmalar', 'Скидки, предоставленные покупателям и заказчикам', 'T', '{SV,M,DT}', 'chegirma va grant (daromadni kamaytiradi)', 690),
  ('9120', 'Sotilgan tovarlarning tannarxi', 'Себестоимость реализованных товаров', 'T', '{SV,M,DT}', 'ixtiyoriy, forma tannarxi', 700),
  ('9130', 'Bajarilgan ish va ko‘rsatilgan xizmatlarning tannarxi', 'Себестоимость выполненных работ и оказанных услуг', 'T', '{SV,M,DT}', 'tannarx', 710),
  ('9220', 'Boshqa aktivlarning chiqib ketishi', 'Выбытие прочих активов', 'T', '{A}', 'ixtiyoriy', 720),
  ('9330', 'Undirilgan jarima, penya va ustamalar', 'Взысканные штрафы, пени и неустойки', 'T', '{A}', 'ixtiyoriy, boshqa daromad', 730),
  ('9360', 'Kreditor va deponent qarzlarni hisobdan chiqarishdan daromadlar', 'Доходы от списания кредиторской и депонентской задолженности', 'T', '{A}', 'boshqa daromad', 740),
  ('9380', 'Qaytarilmaydigan moliyaviy yordam', 'Безвозмездная финансовая помощь', 'T', '{A}', 'ixtiyoriy, boshqa daromad', 750),
  ('9390', 'Boshqa operatsion daromadlar', 'Прочие операционные доходы', 'T', '{A}', 'boshqa daromad, kassa ortiqchasi', 760),
  ('9410', 'Sotish xarajatlari', 'Расходы по реализации', 'T', '{A}', 'davr xarajatlari', 770),
  ('9420', 'Ma’muriy xarajatlar', 'Административные расходы', 'T', '{A}', 'davr xarajatlari', 780),
  ('9430', 'Boshqa operatsion xarajatlar', 'Прочие операционные расходы', 'T', '{A}', 'davr xarajatlari, bank va ekvayring komissiyasi', 790),
  ('9530', 'Foiz daromadlari', 'Доходы в виде процентов', 'T', '{TX}', 'ixtiyoriy, moliyaviy', 800),
  ('9540', 'Kurs farqidan daromad', 'Доходы от валютных курсовых разниц', 'T', '{TX}', 'ixtiyoriy, moliyaviy', 810),
  ('9610', 'Foiz xarajatlari', 'Расходы в виде процентов', 'T', '{TX}', 'ixtiyoriy, moliyaviy', 820),
  ('9620', 'Kurs farqidan zarar', 'Убытки от валютных курсовых разниц', 'T', '{TX}', 'ixtiyoriy, moliyaviy', 830),
  ('9690', 'Moliyaviy faoliyat bo‘yicha boshqa xarajatlar', 'Прочие расходы по финансовой деятельности', 'T', '{TX}', 'moliyaviy', 840),
  ('9810', 'Foyda solig‘i bo‘yicha xarajatlar', 'Расходы по налогу на прибыль', 'T', '{TX}', 'ixtiyoriy, faqat 8840 tartibida', 850),
  ('9820', 'Foydadan boshqa soliq xarajatlari', 'Расходы по прочим налогам и сборам от прибыли', 'T', '{TX}', 'ixtiyoriy, faqat 8840 tartibida', 860),
  ('9910', 'Yakuniy moliyaviy natija', 'Конечный финансовый результат', 'T', '{}', 'oy oxirida 8710 ga', 870),
  ('0000', 'Boshlang‘ich qoldiq (texnik hisob)', 'Начальные остатки (технический счет)', 'X', '{}', 'BHMS 21 da yo‘q; qoldig‘i 0 bo‘lishi shart', 880),
  ('001', 'Operativ ijaraga olingan asosiy vositalar', 'Основные средства, полученные по оперативной аренде', 'BT', '{}', 'ijaradagi bino', 890),
  ('006', 'Qat’iy hisobdagi blankalar', 'Бланки строгой отчетности', 'BT', '{}', '«Q» va kvitansiya daftarlari', 900),
  ('007', 'Hisobdan chiqarilgan to‘lovga qobiliyatsiz debitorlar qarzi', 'Списанная в убыток задолженность неплатежеспособных дебиторов', 'BT', '{}', 'hisobdan chiqarilgan qarz', 910),
  ('014', 'Foydalanishdagi inventar', 'Инвентарь и хозяйственные принадлежности в эксплуатации', 'BT', '{}', 'inventar', 920)
on conflict (code) do nothing;
-- Reliz 62: qo'lda to'ldiriladigan zaxira blankalar belgisi — lotin «Q» (avval kirillcha «Қ»). Mavjud bazada seed izohi
--   o'zgartirilmagan bo'lsa yangilanadi (foydalanuvchi yozgan izohga tegilmaydi); idempotent.
update public.gl_accounts set note = '«Q» va kvitansiya daftarlari' where code = '006' and note = '«Қ» va kvitansiya daftarlari';

-- ---------- 2) Statiyalar katalogi (§4.4): IN 7, EX 44, OP 24 = 75. "accountCode" — bitta standart hisobvaraq ----------
insert into public.fin_articles (id, kind, "nameUz", "nameRu", "accountCode", "form2Line", "cfLine", "cashOutAllowed", "needsNote", "sortOrder") values
  ('IN-01', 'IN', 'Ta’lim xizmati (oylik to‘lov)', 'Образовательные услуги (ежемесячная оплата)', '9030', '010', 'O·010', false, false, 101),
  ('IN-02', 'IN', 'Tayyorlov kursi', 'Подготовительный курс', '9030', '010', 'O·010', false, false, 102),
  ('IN-03', 'IN', 'Qo‘shimcha xizmatlar', 'Дополнительные услуги', '9030', '010', 'O·010', false, false, 103),
  ('IN-04', 'IN', 'Forma va boshqa tovarlar sotuvi', 'Реализация формы и прочих товаров', '9020', '010', 'O·010', false, false, 104),
  ('IN-05', 'IN', 'Chegirmalar va grantlar', 'Скидки и гранты', '9050', '010', '', false, false, 105),
  ('IN-06', 'IN', 'Boshqa operatsion daromad (kassa ortiqchasi, hisobdan chiqarilgan qarz, jarima, beg‘araz yordam)', 'Прочие операционные доходы (излишки кассы, списанная задолженность, штрафы, безвозмездная помощь)', '9390', '090', 'O·040', false, false, 106),
  ('IN-07', 'IN', 'Moliyaviy daromad', 'Финансовые доходы', '9530', '130/150', 'F·110; 221', false, false, 107),
  ('EX-01', 'EX', 'O‘qituvchilar ish haqi', 'Заработная плата учителей', '2010', '020', 'O·030', false, false, 201),
  ('EX-02', 'EX', 'Xizmat ko‘rsatuvchi xodimlar ish haqi', 'Заработная плата обслуживающего персонала', '2010', '020', 'O·030', false, false, 202),
  ('EX-03', 'EX', 'Ma’muriy xodimlar ish haqi', 'Заработная плата административного персонала', '9420', '060', 'O·030', false, false, 203),
  ('EX-04', 'EX', 'Qabul va marketing xodimlari ish haqi', 'Заработная плата сотрудников приёмной и маркетинга', '9410', '050', 'O·030', false, false, 204),
  ('EX-05', 'EX', 'Bir martalik mukofot, moddiy yordam', 'Единовременные премии, материальная помощь', '9430', '070', 'O·030', false, false, 205),
  ('EX-06', 'EX', 'Ijtimoiy soliq', 'Социальный налог', null, '020/060/050', 'Tax·200', false, false, 206),
  ('EX-07', 'EX', 'Xodimlar ovqati va ish kiyimi (soliq agenti belgisi)', 'Питание и спецодежда сотрудников (признак налогового агента)', '2010', '020', 'O·020', true, false, 207),
  ('EX-08', 'EX', 'Xodim yollash va malaka oshirish', 'Подбор персонала и повышение квалификации', '9430', '070', 'O·020', true, false, 208),
  ('EX-10', 'EX', 'Bino ijarasi', 'Аренда здания', '2010', '020', 'O·020', true, false, 210),
  ('EX-11', 'EX', 'Elektr energiyasi', 'Электроэнергия', '2010', '020', 'O·020', true, false, 211),
  ('EX-12', 'EX', 'Gaz va isitish yoqilg‘isi', 'Газ и топливо для отопления', '2010', '020', 'O·020', true, false, 212),
  ('EX-13', 'EX', 'Suv, kanalizatsiya, chiqindi', 'Вода, канализация, вывоз отходов', '2010', '020', 'O·020', true, false, 213),
  ('EX-14', 'EX', 'Internet va telefon', 'Интернет и телефон', '9420', '060', 'O·020', true, false, 214),
  ('EX-15', 'EX', 'Joriy ta’mir va texnik xizmat', 'Текущий ремонт и техническое обслуживание', '2010', '020', 'O·020', true, false, 215),
  ('EX-16', 'EX', 'Xo‘jalik va tozalash vositalari', 'Хозяйственные и моющие средства', '2010', '020', 'O·020', true, false, 216),
  ('EX-17', 'EX', 'Qo‘riqlash va yong‘in xavfsizligi', 'Охрана и пожарная безопасность', '2010', '020', 'O·020', true, false, 217),
  ('EX-20', 'EX', 'Oziq-ovqat mahsulotlari', 'Продукты питания', '1010', '020', 'O·020', true, false, 220),
  ('EX-21', 'EX', 'Oshxona inventari va idishlar', 'Кухонный инвентарь и посуда', '1080', '020', 'O·020', true, false, 221),
  ('EX-22', 'EX', 'O‘quvchilar avtobusi (pudratchilar)', 'Школьный автобус (подрядчики)', '2010', '020', 'O·020', true, false, 222),
  ('EX-23', 'EX', 'Taksi, yetkazib berish, yo‘l kira', 'Такси, доставка, проезд', '9420', '060', 'O·020', true, false, 223),
  ('EX-25', 'EX', 'Darsliklar va kitoblar', 'Учебники и книги', '1080', '020', 'O·020', true, false, 225),
  ('EX-26', 'EX', 'O‘quv qurollari va laboratoriya', 'Учебные принадлежности и лаборатория', '2010', '020', 'O·020', true, false, 226),
  ('EX-27', 'EX', 'Autsors o‘qitish (robototexnika va b.)', 'Аутсорсинг обучения (робототехника и др.)', '2010', '020', 'O·020', true, false, 227),
  ('EX-28', 'EX', 'O‘quvchilar tadbirlari va bayramlar', 'Мероприятия и праздники для учащихся', '2010', '020', 'O·020', true, false, 228),
  ('EX-29', 'EX', 'Olimpiada, imtihon, sertifikatlash', 'Олимпиады, экзамены, сертификация', '2010', '020', 'O·020', true, false, 229),
  ('EX-30', 'EX', 'Tibbiy xarajatlar', 'Медицинские расходы', '2010', '020', 'O·020', true, false, 230),
  ('EX-31', 'EX', 'Elektron jurnal va o‘quv platformalari', 'Электронный журнал и учебные платформы', '2010', '020', 'O·020', true, false, 231),
  ('EX-32', 'EX', 'Kanselyariya va chop etish', 'Канцелярские товары и печать', '9420', '060', 'O·020', true, false, 232),
  ('EX-33', 'EX', 'Dasturiy ta’minot, xosting, ERI', 'Программное обеспечение, хостинг, ЭЦП', '9420', '060', 'O·020', true, false, 233),
  ('EX-34', 'EX', 'Buxgalteriya xizmati (autsors)', 'Бухгалтерские услуги (аутсорсинг)', '9420', '060', 'O·020', true, false, 234),
  ('EX-35', 'EX', 'Yuridik, audit, konsalting', 'Юридические, аудиторские и консалтинговые услуги', '9430', '070', 'O·020', true, false, 235),
  ('EX-36', 'EX', 'Litsenziya, davlat boji, ruxsatnomalar', 'Лицензии, государственная пошлина, разрешения', '9420', '060', 'Tax·200', false, false, 236),
  ('EX-37', 'EX', 'Vakillik va yig‘ilishlar', 'Представительские расходы и собрания', '9420', '060', 'O·020', true, false, 237),
  ('EX-38', 'EX', 'Reklama', 'Реклама', '9410', '050', 'O·020', true, false, 238),
  ('EX-39', 'EX', 'Marketing xizmatlari', 'Маркетинговые услуги', '9410', '050', 'O·020', true, false, 239),
  ('EX-40', 'EX', 'Bank komissiyasi', 'Банковская комиссия', '9430', '070', 'O·040', false, false, 240),
  ('EX-41', 'EX', 'Ekvayring va to‘lov tizimlari komissiyasi', 'Комиссия за эквайринг и платёжные системы', '9430', '070', 'O·040', false, false, 241),
  ('EX-42', 'EX', 'Homiylik va xayriya', 'Спонсорство и благотворительность', '9430', '070', 'O·040', true, false, 242),
  ('EX-43', 'EX', 'Jarima va penyalar', 'Штрафы и пени', '9430', '070', 'O·040', false, false, 243),
  ('EX-44', 'EX', 'Eskirish va amortizatsiya', 'Износ и амортизация', '2010', '020/060', '', false, false, 244),
  ('EX-45', 'EX', 'Umidsiz qarz, kamomad, yo‘qotish (soliq agenti belgisi)', 'Безнадёжные долги, недостачи, потери (признак налогового агента)', '9430', '070', '', false, false, 245),
  ('EX-46', 'EX', 'Moliyaviy xarajatlar', 'Финансовые расходы', '9690', '180/200/210', 'F·110; 221', false, false, 246),
  ('EX-47', 'EX', 'Soliq imtiyozi bo‘yicha hisoblangan soliq (8840 ga)', 'Налог, начисленный по налоговой льготе (на 8840)', '9430', '070/250/260', '', false, false, 247),
  ('EX-49', 'EX', 'Boshqa xarajatlar (izoh majburiy)', 'Прочие расходы (комментарий обязателен)', '9430', '070', 'O·040', true, true, 249),
  ('OP-01', 'OP', 'Bankdan naqd olish', 'Получение наличных из банка', '5110', '', 'ichki', false, false, 301),
  ('OP-02', 'OP', 'Bankka topshirish', 'Сдача наличных в банк', '5710', '', 'ichki', false, false, 302),
  ('OP-03', 'OP', 'Ekvayring / Click / Uzum hisob-kitobi', 'Расчёты по эквайрингу / Click / Uzum', '5710', '', 'ichki', false, false, 303),
  ('OP-04', 'OP', 'O‘z hisoblari, kassalar, karta o‘rtasida', 'Между своими счетами, кассами и картой', '5530', '', 'ichki', false, false, 304),
  ('OP-05', 'OP', 'Valyuta ayirboshlash', 'Обмен валюты', '5020', '', 'ichki', false, false, 305),
  ('OP-06', 'OP', 'Hisobdor shaxsga avans', 'Аванс подотчётному лицу', '4230', '', 'O·040', false, false, 306),
  ('OP-07', 'OP', 'Hisobdor bilan hisob-kitob', 'Расчёты с подотчётным лицом', '4230', '', 'O·040', false, false, 307),
  ('OP-08', 'OP', 'Ish haqi avansi', 'Аванс по заработной плате', '4210', '', 'O·030', false, false, 308),
  ('OP-09', 'OP', 'Ish haqi to‘lovi (naqd, karta, deponent)', 'Выплата заработной платы (наличные, карта, депонент)', '6710', '', 'O·030', false, false, 309),
  ('OP-10', 'OP', 'Ushlanmalarni o‘tkazish', 'Перечисление удержаний', '6990', '', 'O·030', false, false, 310),
  ('OP-11', 'OP', 'Ish haqi ↔ o‘quv to‘lovi o‘zaro hisobi', 'Взаимозачёт заработной платы и оплаты за обучение', '6710', '', '', false, false, 311),
  ('OP-12', 'OP', 'JShDS va INPS (faqat bank)', 'НДФЛ и ИНПС (только банк)', '6410', '', 'O·030', false, false, 312),
  ('OP-13', 'OP', 'Ijtimoiy soliq (faqat bank)', 'Социальный налог (только банк)', '6520', '', 'Tax·200', false, false, 313),
  ('OP-14', 'OP', 'Boshqa soliqlar; soliq qaytimi (faqat bank)', 'Прочие налоги; возврат налога (только банк)', '6410', '', 'Tax·200', false, false, 314),
  ('OP-15', 'OP', 'Ota-onaga qaytarish', 'Возврат родителям', '6310', '', 'O·010 (−)', false, false, 315),
  ('OP-16', 'OP', 'Aniqlanmagan tushum va biriktirish', 'Невыясненные поступления и их привязка', '6390', '', 'O·010', false, false, 316),
  ('OP-17', 'OP', 'Yetkazib beruvchilar bilan hisob-kitob', 'Расчёты с поставщиками', '6010', '', 'O·020', true, false, 317),
  ('OP-18', 'OP', 'Asosiy vosita, nomoddiy aktiv, ijaradagi binoga qo‘yilma', 'Основные средства, нематериальные активы, вложения в арендованное здание', '0820', '', 'I·060/070', true, false, 318),
  ('OP-19', 'OP', 'So‘mdagi qarz olish / qaytarish', 'Получение / возврат займа в сумах', '6820', '', 'F·150', false, false, 319),
  ('OP-20', 'OP', 'Ta’sischi: ustav hissasi; dividend', 'Учредитель: вклад в уставный капитал; дивиденды', '4610', '', 'F·130/120', false, false, 320),
  ('OP-21', 'OP', 'Rahbar yoki ta’sischiga berilgan pul', 'Денежные средства, выданные руководителю или учредителю', '4290', '', 'O·040', false, false, 321),
  ('OP-22', 'OP', 'Xodimlar bilan boshqa hisob-kitob (qarz, zarar, kamomad)', 'Прочие расчёты с персоналом (займы, ущерб, недостачи)', '4730', '', 'I·090 / O·040', false, false, 322),
  ('OP-23', 'OP', 'Boshlang‘ich qoldiq (texnik)', 'Начальные остатки (технические)', '0000', '', '', false, false, 323),
  ('OP-24', 'OP', 'Sotish uchun tovar xaridi', 'Закупка товаров для перепродажи', '2910', '', 'O·020', true, false, 324)
on conflict (id) do nothing;
-- Audit 2026-12-17 (R5-3): INPS — bank orqali alohida to'lov (Xalq banki, shaxsiy jamg'arib boriladigan pensiya hisobvaraqlari). Maosh
--   hisobida u JShDS ichidan 6520 [TX INPS] ga o'tkaziladi (fin-gl-payroll.sql, PR-26), bank to'lovi esa OP-12 «JShDS va INPS» bilan 6410
--   ga yozilardi: 6410 da ortiqcha, 6520 da kam to'langan ko'rinib, maosh soliqlari moduli (fin-paytax.sql) «kam to'langan» derdi. Alohida
--   statiya — 6520 (bosh kitobda TX INPS bilan; fin-gl-sync.sql), tizim qoidasi — sys_out_inps (fin-bank.sql). Faqat bank (kassadan emas).
--   Katalog: OP 25 = 76 statiya. BUXGALTER TASDIG'IGA: nomi, pul oqimi satri (OP-12 dagi kabi O·030) va OP-12 nomidagi «va INPS».
insert into public.fin_articles (id, kind, "nameUz", "nameRu", "accountCode", "form2Line", "cfLine", "cashOutAllowed", "needsNote", "sortOrder") values
  ('OP-25', 'OP', 'INPS — shaxsiy jamg‘arib boriladigan pensiya badali (faqat bank)', 'ИНПС — взносы на индивидуальные накопительные пенсионные счета (только банк)',
   '6520', '', 'O·030', false, false, 312)
on conflict (id) do nothing;

-- ---------- 3) «Buxgalteriya» bo'limidagi 21 eski xarajat toifasi → standart statiya (§4.4 «Moslik») ----------
insert into public.fin_category_map (category, "articleId") values
  ('Maosh', 'OP-09'), ('Soliq', 'OP-14'), ('Bank', 'EX-40'), ('Ijara', 'EX-10'), ('Avtobus', 'EX-22'), ('Oziq-ovqat', 'EX-20'),
  ('Kommunal', 'EX-11'), ('Xo‘jalik tovarlari', 'EX-16'), ('Kanselyariya', 'EX-32'), ('Boshqa', 'EX-49'), ('Ta‘mir', 'EX-15'),
  ('Inventar', 'EX-21'), ('Outsource (buxgalteriya)', 'EX-34'), ('Marketing', 'EX-38'), ('Qaytarilgan', 'OP-15'),
  ('Med chiqim', 'EX-30'), ('Korporativ karta', 'OP-04'), ('Dasturiy ta‘minot', 'EX-33'), ('Kitoblar', 'EX-25'),
  ('IT-PARK', 'EX-33'), ('Hayriya', 'EX-42')
on conflict (category) do nothing;

-- ---------- 4) Kassa operatsiyalari qoidalari (§4.5) ----------
--   debit / credit: qat'iy hisobvaraq; NULL — tomon turi ("accountByParty") yoki statiya hisobvarag'idan olinadi.
--   KO-1 da debet doim 5010, KO-2 da kredit doim 5010 (kassa.sql shuni tekshiradi). ACT — naqdsiz dalolatnoma (KO-4 ga kirmaydi).
insert into public.fin_op_rules (op, form, "nameUz", "nameRu", debit, credit, "articleMode", "articleId", "allowedArticles", "accountByParty",
                                 "partyTypes", "needsApproval", "directorAlways", "systemOnly", "fiscalRequired", manual, "sortOrder") values
  ('in_tuition',      'KO1', 'O‘quv haqi (naqd)',            'Оплата за обучение (наличные)',      '5010', null,   'fixed',  'IN-01', '{}', '{}', '{student}',                         false, false, false, true,  false, 10),
  ('in_bank',         'KO1', 'Bankdan naqd',                 'Наличные из банка',                  '5010', '5110', 'fixed',  'OP-01', '{}', '{}', '{bank}',                            false, false, false, false, true,  20),
  ('in_acc_return',   'KO1', 'Hisobdordan qaytim',           'Возврат от подотчётного лица',       '5010', '4230', 'fixed',  'OP-07', '{}', '{}', '{employee}',                        false, false, false, false, true,  30),
  ('in_staff_return', 'KO1', 'Xodim qaytargan pul',          'Возврат от сотрудника',              '5010', null,   'choose', null,    '{OP-09,OP-08}', '{}', '{employee}',             false, false, false, false, true,  40),
  -- xodim zimmasiga yozilgan kamomadni (Direktor qarori, Dt 4730 Kt 5910) naqd qoplash — OP-22 «va teskari» (Dt 5010 Kt 4730)
  ('in_damage_repay', 'KO1', 'Kamomadni qoplash (xodim)',    'Возмещение недостачи (сотрудник)',   '5010', '4730', 'fixed',  'OP-22', '{}', '{}', '{employee}',                        false, false, false, false, true,  45),
  ('in_sale',         'KO1', 'Forma va tovarlar',            'Форма и товары',                     '5010', '9020', 'fixed',  'IN-04', '{}', '{}', '{student,other}',                   false, false, false, true,  true,  50),
  ('in_other',        'KO1', 'Boshqa kirim',                 'Прочий приход',                      '5010', null,   'choose', null,    '{IN-06,OP-16}', '{}', '{counterparty,employee,student,other}', false, false, false, false, true, 60),
  ('in_funding',      'KO1', 'Qarz / ta’sischi mablag‘i',    'Заём / средства учредителя',         '5010', null,   'choose', null,    '{OP-19,OP-20}', '{}', '{founder,counterparty}', false, true,  false, false, true,  70),
  ('in_surplus',      'KO1', 'Kassa ortiqchasi',             'Излишки кассы',                      '5010', '9390', 'fixed',  'IN-06', '{}', '{}', '{}',                                false, false, true,  false, false, 80),
  ('out_expense',     'KO2', 'Xarajat',                      'Расход',                             null,   '5010', 'choose', null,    '{}', '{}', '{counterparty,other}',              true,  false, false, false, true,  110),
  ('out_salary',      'KO2', 'Ish haqi',                     'Заработная плата',                   '6710', '5010', 'fixed',  'OP-09', '{}', '{}', '{employee}',                        false, false, false, false, false, 120),
  ('out_advance',     'KO2', 'Ish haqi avansi',              'Аванс по заработной плате',          '4210', '5010', 'fixed',  'OP-08', '{}', '{}', '{employee}',                        true,  false, false, false, true,  130),
  ('out_accountable', 'KO2', 'Hisobdorga avans',             'Аванс подотчётному лицу',            '4230', '5010', 'fixed',  'OP-06', '{}', '{}', '{employee}',                        true,  false, false, false, true,  140),
  -- F2.6: avans hisobotidagi ortiqcha sarf (Kt 6970 — hisobdorga qarzimiz) hisobdorga naqd beriladi; summa qarzdan oshmaydi (kassa-docs.sql)
  ('out_overspend',   'KO2', 'Ortiqcha sarfni qoplash',      'Возмещение перерасхода',             '6970', '5010', 'fixed',  'OP-07', '{}', '{}', '{employee}',                        true,  false, false, false, true,  145),
  ('out_refund',      'KO2', 'Qaytarish',                    'Возврат',                            '6310', '5010', 'fixed',  'OP-15', '{}', '{}', '{student,other}',                   false, false, false, false, false, 150),
  ('out_bank',        'KO2', 'Bankka topshirish',            'Сдача в банк',                       '5710', '5010', 'fixed',  'OP-02', '{}', '{}', '{bank}',                            true,  false, false, false, true,  160),
  ('out_handover',    'KO2', 'Rahbar / ta’sischiga',         'Руководителю / учредителю',          null,   '5010', 'fixed',  'OP-21', '{}', '{"employee":"4290","founder":"4890"}', '{employee,founder}', true, true, false, false, true, 170),
  ('out_shortage',    'KO2', 'Kassa kamomadi',               'Недостача кассы',                    '5910', '5010', 'fixed',  'OP-22', '{}', '{}', '{}',                                false, false, true,  false, false, 180),
  ('out_loan_repay',  'KO2', 'So‘mdagi qarzni qaytarish',    'Возврат займа в сумах',              '6820', '5010', 'fixed',  'OP-19', '{}', '{}', '{founder,counterparty}',            true,  true,  false, false, true,  190),
  ('nc_offset',       'ACT', 'O‘zaro hisob',                 'Взаимозачёт',                        '6710', null,   'fixed',  'OP-11', '{}', '{}', '{employee}',                        false, true,  false, false, false, 210),
  ('nc_adv_report',   'ACT', 'Avans hisoboti',               'Авансовый отчёт',                    null,   '4230', 'choose', null,    '{}', '{}', '{employee}',                        false, false, false, false, false, 215),
  ('nc_opening',      'ACT', 'Boshlang‘ich qoldiq',          'Начальные остатки',                  '5010', '0000', 'fixed',  'OP-23', '{}', '{}', '{}',                                false, true,  false, false, false, 220),
  ('nc_shortage_dec', 'ACT', 'Kamomad bo‘yicha qaror',       'Решение по недостаче',               null,   '5910', 'fixed',  'OP-22', '{}', '{}', '{employee,other}',                  false, true,  false, false, false, 230)
on conflict (op) do nothing;
-- «Boshqa kirim»: aholidan (o'quvchi / to'lovchi, boshqa shaxs) naqd pul — fiskal chek № majburiy (CT-21, CL-08; istisno — Direktor),
--   kontragent va xodimdan — yo'q (g8, fin-core.sql "fiscalParties"). Mavjud bazada ham (qoidani hech kim o'zgartirmagan bo'lsa).
update public.fin_op_rules set "fiscalParties" = '{student,other}' where op = 'in_other' and "fiscalParties" = '{}';

notify pgrst, 'reload schema';
