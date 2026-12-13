\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-forms.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F5.1 (reliz 46): MOLIYAVIY HISOBOT QORALAMASI — 1-SHAKL «BUXGALTERIYA BALANSI» VA 2-SHAKL «MOLIYAVIY NATIJALAR TO'G'RISIDA HISOBOT».
--   Reja: «1/2-shakl qoralamasi (FD-45 bo'yicha 3/4 ham)»; qabul mezoni: «400 = 780; 270 = MC-11». RP-17. CL-25: yillik hisobot
--   1-martgacha. FD-45 (korxona o'lchami — buxgalter, 27-mart): kichik bo'lsa 1/2-shakl yetarli; aks holda 3/4-shakl ham. 4-shakl —
--   pul oqimi (statiyalarning cfLine ustuni) F5.2 da quriladi; 3/4-shakl FD-45 qarori va F5.2 dan keyin qo'shiladi.
--
--   Hammasi bosh kitobdan (gl_entries / gl_lines) hisoblanadi — qo'lda raqam yo'q. Satr kodlari va nomlari — amaldagi shakl (yillik
--   moliyaviy hisobot shakllari); hisobvaraq → satr xaritasi kod guruhlari bo'yicha (quyida), buxgalter hisob siyosati to'plamida
--   tasdiqlaydi (§1.4). Bu QORALAMA: topshiriladigan hisobot buxgalter tasdig'idan keyin.
--
--   1-shakl (balans): davr boshi — hisobot yili boshidagi qoldiq (oldingi yillar yozuvlari + boshlang'ich qoldiq yozuvi va uning
--     stornosi), davr oxiri — hisobot oyi oxirigacha barcha yozuvlar. Aktiv satrlari — Dt − Kt, passiv satrlari — Kt − Dt (kontraktiv
--     011 / 021 — Kt − Dt, qoldiq qiymatida ayiriladi; 4910 — 220 dan ayiriladi; 86xx — 440 manfiy chiqadi). 9xxx (yopilmagan natija)
--     450 ga qo'shiladi — oy yopilmagan bo'lsa ham balans teng chiqadi. 0000 texnik hisobi va balansdan tashqari (001 …) kirmaydi.
--     400 = 780 — tekshiruv; farq bo'lsa sababi: 0000 qoldig'i yoki xaritada yo'q hisob (unmapped).
--   2-shakl: hisobot yili boshidan hisobot oyi oxirigacha 9xxx hisoblari harakati (daromad satrlari Kt − Dt, xarajat satrlari Dt − Kt),
--     oy yopishning natija yozuvlarisiz (MC-8, MC-9, MC-10, MC-11 va ularning stornolari). MC-7 (2010 → 9130) kiradi — tannarx.
--     Ustunlar: hisobot davri va o'tgan yilning shu davri (bosh kitobdan oldingi davr — yo'q, «—»).
--     270 = MC-11 — tekshiruv: davr oylarining MC-11 yozuvlari (9910 → 8710) summasi; hamma oy qulflangan bo'lsagina solishtiriladi,
--     aks holda «qoralama: yopilmagan oylar» ro'yxati.
--
--   RPC: fin_gl_forms({period: 'YYYY-MM'}) — o'qish (Direktor, Moliya menejeri, buxgalter: app.fin_gl_reader()). Davr — yil boshidan
--     shu oy oxirigacha (yig'ma). Bo'sh — o'tgan oy (bosh kitob boshlangan oydan oldin emas). Ism yo'q — maskalash kerak emas.
-- =====================================================================================================================

-- ---------- Hisobvaraq → 1-shakl satri ----------
-- Natija: satr kodi; null — balansga kirmaydi (0000, balansdan tashqari, noma'lum).
create or replace function app.fin_gl_f1_line(p_acc text) returns text
language sql immutable set search_path = public, app, pg_temp as $$
  select case
    when p_acc !~ '^[0-9]{4}$' or p_acc = '0000' then null
    when p_acc ~ '^0[13]' then '010'
    when p_acc ~ '^02' then '011'
    when p_acc ~ '^04' then '020'
    when p_acc ~ '^05' then '021'
    when p_acc ~ '^061' then '040'
    when p_acc ~ '^062' then '050'
    when p_acc ~ '^063' then '060'
    when p_acc ~ '^064' then '070'
    when p_acc ~ '^06' then '080'
    when p_acc ~ '^07' then '090'
    when p_acc ~ '^08' then '100'
    when p_acc ~ '^09[1-4]' then '110'
    when p_acc ~ '^09' then '120'
    when p_acc ~ '^1' then '150'
    when p_acc ~ '^2[0-7]' then '160'
    when p_acc ~ '^28' then '170'
    when p_acc ~ '^29' then '180'
    when p_acc ~ '^32' then '200'
    when p_acc ~ '^3' then '190'
    when p_acc ~ '^4[09]' then '220'
    when p_acc ~ '^411' then '230'
    when p_acc ~ '^41' then '240'
    when p_acc ~ '^42' then '250'
    when p_acc ~ '^43' then '260'
    when p_acc ~ '^44' then '270'
    when p_acc ~ '^45' then '280'
    when p_acc ~ '^46' then '290'
    when p_acc ~ '^47' then '300'
    when p_acc ~ '^48' then '310'
    when p_acc ~ '^50' then '330'
    when p_acc ~ '^51' then '340'
    when p_acc ~ '^52' then '350'
    when p_acc ~ '^5[3-7]' then '360'
    when p_acc ~ '^58' then '370'
    when p_acc ~ '^59' then '380'
    when p_acc ~ '^60' then '610'
    when p_acc ~ '^611' then '620'
    when p_acc ~ '^61' then '630'
    when p_acc ~ '^62[1-3]' then '640'
    when p_acc ~ '^624' then '650'
    when p_acc ~ '^62' then '660'
    when p_acc ~ '^63' then '670'
    when p_acc ~ '^64' then '680'
    when p_acc ~ '^651' then '690'
    when p_acc ~ '^65' then '700'
    when p_acc ~ '^66' then '710'
    when p_acc ~ '^67' then '720'
    when p_acc ~ '^681' then '730'
    when p_acc ~ '^68' then '740'
    when p_acc ~ '^695' then '750'
    when p_acc ~ '^6' then '760'
    when p_acc ~ '^70' then '500'
    when p_acc ~ '^711' then '510'
    when p_acc ~ '^71' then '520'
    when p_acc ~ '^72[1-3]' then '530'
    when p_acc ~ '^724' then '540'
    when p_acc ~ '^72' then '550'
    when p_acc ~ '^73' then '560'
    when p_acc ~ '^781' then '570'
    when p_acc ~ '^78' then '580'
    when p_acc ~ '^7' then '590'
    when p_acc ~ '^83' then '410'
    when p_acc ~ '^84' then '420'
    when p_acc ~ '^85' then '430'
    when p_acc ~ '^86' then '440'
    when p_acc ~ '^87' then '450'
    when p_acc ~ '^88' then '460'
    when p_acc ~ '^89' then '470'
    when p_acc ~ '^9' then '450'
  end
$$;
revoke all on function app.fin_gl_f1_line(text) from public, anon, authenticated;

-- ---------- Hisobvaraq → 2-shakl satri (faqat 9xxx; 99xx — null) ----------
create or replace function app.fin_gl_f2_line(p_acc text) returns text
language sql immutable set search_path = public, app, pg_temp as $$
  select case
    when p_acc !~ '^9[0-9]{3}$' then null
    when p_acc ~ '^90' then '010'
    when p_acc ~ '^91' then '020'
    when p_acc ~ '^9[23]' then '090'
    when p_acc = '9410' then '050'
    when p_acc = '9420' then '060'
    when p_acc = '9440' then '080'
    when p_acc ~ '^94' then '070'
    when p_acc = '9510' then '120'
    when p_acc = '9530' then '130'
    when p_acc = '9540' then '150'
    when p_acc ~ '^95' then '160'
    when p_acc = '9610' then '180'
    when p_acc = '9620' then '200'
    when p_acc ~ '^96' then '210'
    when p_acc ~ '^97' then '230'
    when p_acc = '9810' then '250'
    when p_acc ~ '^98' then '260'
  end
$$;
revoke all on function app.fin_gl_f2_line(text) from public, anon, authenticated;

-- ---------- Shakllar tuzilmasi ----------
-- Har satr: [kod, nom, tur, formula]. Tur: 1-shakl — item / total / head; 2-shakl — inc (daromad) / exp (xarajat) / res (natija, ishorali).
--   Formula — jami satrlar uchun: «+012+022-011» kabi (satrlar tartibi — hisoblash tartibi: formula faqat oldingi satrlarga tayanadi).
create or replace function app.fin_gl_form_def(p_form int) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select case p_form when 1 then '[
    ["A", "AKTIV", "head", ""],
    ["I", "I. Uzoq muddatli aktivlar", "head", ""],
    ["010", "Asosiy vositalar: boshlang''ich (tiklash) qiymati (0100, 0300)", "item", ""],
    ["011", "Eskirish summasi (0200)", "item", ""],
    ["012", "Qoldiq (balans) qiymati (010 − 011)", "total", "+010-011"],
    ["020", "Nomoddiy aktivlar: boshlang''ich qiymati (0400)", "item", ""],
    ["021", "Amortizatsiya summasi (0500)", "item", ""],
    ["022", "Qoldiq (balans) qiymati (020 − 021)", "total", "+020-021"],
    ["040", "Qimmatli qog''ozlar (0610)", "item", ""],
    ["050", "Sho''ba xo''jalik jamiyatlariga investitsiyalar (0620)", "item", ""],
    ["060", "Qaram xo''jalik jamiyatlariga investitsiyalar (0630)", "item", ""],
    ["070", "Chet el kapitali mavjud korxonalarga investitsiyalar (0640)", "item", ""],
    ["080", "Boshqa uzoq muddatli investitsiyalar (0690)", "item", ""],
    ["030", "Uzoq muddatli investitsiyalar, jami (040 + 050 + 060 + 070 + 080)", "total", "+040+050+060+070+080"],
    ["090", "O''rnatiladigan asbob-uskunalar (0700)", "item", ""],
    ["100", "Kapital qo''yilmalar (0800)", "item", ""],
    ["110", "Uzoq muddatli debitorlik qarzlari (0910 – 0940)", "item", ""],
    ["120", "Uzoq muddatli kechiktirilgan xarajatlar (0950 – 0990)", "item", ""],
    ["130", "I bo''lim bo''yicha jami (012 + 022 + 030 + 090 + 100 + 110 + 120)", "total", "+012+022+030+090+100+110+120"],
    ["II", "II. Joriy aktivlar", "head", ""],
    ["150", "Ishlab chiqarish zaxiralari (1000 – 1900)", "item", ""],
    ["160", "Tugallanmagan ishlab chiqarish (2000 – 2700)", "item", ""],
    ["170", "Tayyor mahsulot (2800)", "item", ""],
    ["180", "Tovarlar (2900)", "item", ""],
    ["140", "Tovar-moddiy zaxiralar, jami (150 + 160 + 170 + 180)", "total", "+150+160+170+180"],
    ["190", "Kelgusi davr xarajatlari (3100)", "item", ""],
    ["200", "Kechiktirilgan xarajatlar (3200)", "item", ""],
    ["220", "Xaridor va buyurtmachilarning qarzi (4000, 4900 ayirmasi)", "item", ""],
    ["230", "Ajratilgan bo''linmalarning qarzi (4110)", "item", ""],
    ["240", "Sho''ba va qaram xo''jalik jamiyatlarining qarzi (4120)", "item", ""],
    ["250", "Xodimlarga berilgan bo''naklar (4200)", "item", ""],
    ["260", "Mol yetkazib beruvchi va pudratchilarga berilgan bo''naklar (4300)", "item", ""],
    ["270", "Byudjetga soliq va yig''imlar bo''yicha bo''naklar (4400)", "item", ""],
    ["280", "Maqsadli davlat jamg''armalari va sug''urtalar bo''yicha bo''naklar (4500)", "item", ""],
    ["290", "Ta''sischilarning ustav kapitaliga ulushlar bo''yicha qarzi (4600)", "item", ""],
    ["300", "Xodimlarning boshqa operatsiyalar bo''yicha qarzi (4700)", "item", ""],
    ["310", "Boshqa debitorlik qarzlari (4800)", "item", ""],
    ["210", "Debitorlar, jami (220 – 310)", "total", "+220+230+240+250+260+270+280+290+300+310"],
    ["330", "Kassadagi pul mablag''lari (5000)", "item", ""],
    ["340", "Hisob-kitob schyotidagi pul mablag''lari (5100)", "item", ""],
    ["350", "Chet el valyutasidagi pul mablag''lari (5200)", "item", ""],
    ["360", "Boshqa pul mablag''lari va ekvivalentlari (5500, 5600, 5700)", "item", ""],
    ["320", "Pul mablag''lari, jami (330 + 340 + 350 + 360)", "total", "+330+340+350+360"],
    ["370", "Qisqa muddatli investitsiyalar (5800)", "item", ""],
    ["380", "Boshqa joriy aktivlar (5900)", "item", ""],
    ["390", "II bo''lim bo''yicha jami (140 + 190 + 200 + 210 + 320 + 370 + 380)", "total", "+140+190+200+210+320+370+380"],
    ["400", "Balans aktivi bo''yicha jami (130 + 390)", "total", "+130+390"],
    ["P", "PASSIV", "head", ""],
    ["III", "I. O''z mablag''lari manbalari", "head", ""],
    ["410", "Ustav kapitali (8300)", "item", ""],
    ["420", "Qo''shilgan kapital (8400)", "item", ""],
    ["430", "Rezerv kapitali (8500)", "item", ""],
    ["440", "Sotib olingan xususiy aksiyalar (8600)", "item", ""],
    ["450", "Taqsimlanmagan foyda (qoplanmagan zarar) (8700)", "item", ""],
    ["460", "Maqsadli tushumlar (8800)", "item", ""],
    ["470", "Kelgusi xarajatlar va to''lovlar rezervlari (8900)", "item", ""],
    ["480", "I bo''lim bo''yicha jami (410 – 470)", "total", "+410+420+430+440+450+460+470"],
    ["IV", "II. Majburiyatlar", "head", ""],
    ["500", "Mol yetkazib beruvchi va pudratchilarga uzoq muddatli qarz (7000)", "item", ""],
    ["510", "Ajratilgan bo''linmalarga uzoq muddatli qarz (7110)", "item", ""],
    ["520", "Sho''ba va qaram xo''jalik jamiyatlariga uzoq muddatli qarz (7120)", "item", ""],
    ["530", "Uzoq muddatli kechiktirilgan daromadlar (7210, 7220, 7230)", "item", ""],
    ["540", "Soliq va majburiy to''lovlar bo''yicha uzoq muddatli kechiktirilgan majburiyatlar (7240)", "item", ""],
    ["550", "Boshqa uzoq muddatli kechiktirilgan majburiyatlar (7250, 7290)", "item", ""],
    ["560", "Xaridor va buyurtmachilardan olingan bo''naklar (7300)", "item", ""],
    ["570", "Uzoq muddatli bank kreditlari (7810)", "item", ""],
    ["580", "Uzoq muddatli qarzlar (7820, 7830, 7840)", "item", ""],
    ["590", "Boshqa uzoq muddatli kreditorlik qarzlar (7900)", "item", ""],
    ["490", "Uzoq muddatli majburiyatlar, jami (500 – 590)", "total", "+500+510+520+530+540+550+560+570+580+590"],
    ["610", "Mol yetkazib beruvchi va pudratchilarga qarz (6000)", "item", ""],
    ["620", "Ajratilgan bo''linmalarga qarz (6110)", "item", ""],
    ["630", "Sho''ba va qaram xo''jalik jamiyatlariga qarz (6120)", "item", ""],
    ["640", "Kechiktirilgan daromadlar (6210, 6220, 6230)", "item", ""],
    ["650", "Soliq va majburiy to''lovlar bo''yicha kechiktirilgan majburiyatlar (6240)", "item", ""],
    ["660", "Boshqa kechiktirilgan majburiyatlar (6250, 6290)", "item", ""],
    ["670", "Olingan bo''naklar (6300)", "item", ""],
    ["680", "Byudjetga to''lovlar bo''yicha qarz (6400)", "item", ""],
    ["690", "Sug''urtalar bo''yicha qarz (6510)", "item", ""],
    ["700", "Maqsadli davlat jamg''armalariga to''lovlar bo''yicha qarz (6520)", "item", ""],
    ["710", "Ta''sischilarga bo''lgan qarzlar (6600)", "item", ""],
    ["720", "Mehnatga haq to''lash bo''yicha qarz (6700)", "item", ""],
    ["730", "Qisqa muddatli bank kreditlari (6810)", "item", ""],
    ["740", "Qisqa muddatli qarzlar (6820, 6830, 6840)", "item", ""],
    ["750", "Uzoq muddatli majburiyatlarning joriy qismi (6950)", "item", ""],
    ["760", "Boshqa kreditorlik qarzlar (6950 dan tashqari 6900)", "item", ""],
    ["600", "Joriy majburiyatlar, jami (610 – 760)", "total", "+610+620+630+640+650+660+670+680+690+700+710+720+730+740+750+760"],
    ["770", "II bo''lim bo''yicha jami (490 + 600)", "total", "+490+600"],
    ["780", "Balans passivi bo''yicha jami (480 + 770)", "total", "+480+770"]
  ]'::jsonb else '[
    ["010", "Mahsulot (tovar, ish va xizmat)larni sotishdan sof tushum", "inc", ""],
    ["020", "Sotilgan mahsulot (tovar, ish va xizmat)larning tannarxi", "exp", ""],
    ["030", "Mahsulot (tovar, ish va xizmat)larni sotishning yalpi foydasi (zarari) (010 − 020)", "res", "+010-020"],
    ["050", "Sotish xarajatlari", "exp", ""],
    ["060", "Ma''muriy xarajatlar", "exp", ""],
    ["070", "Boshqa operatsion xarajatlar", "exp", ""],
    ["080", "Kelgusida soliqqa tortiladigan bazadan chiqariladigan hisobot davri xarajatlari", "exp", ""],
    ["040", "Davr xarajatlari, jami (050 + 060 + 070 + 080)", "exp", "+050+060+070+080"],
    ["090", "Asosiy faoliyatning boshqa daromadlari", "inc", ""],
    ["100", "Asosiy faoliyatning foydasi (zarari) (030 − 040 + 090)", "res", "+030-040+090"],
    ["120", "Dividendlar shaklidagi daromadlar", "inc", ""],
    ["130", "Foizlar shaklidagi daromadlar", "inc", ""],
    ["140", "Moliyaviy ijaradan daromadlar", "inc", ""],
    ["150", "Valyuta kursi farqidan daromadlar", "inc", ""],
    ["160", "Moliyaviy faoliyatning boshqa daromadlari", "inc", ""],
    ["110", "Moliyaviy faoliyatning daromadlari, jami (120 – 160)", "inc", "+120+130+140+150+160"],
    ["180", "Foizlar shaklidagi xarajatlar", "exp", ""],
    ["190", "Moliyaviy ijara bo''yicha foizlar shaklidagi xarajatlar", "exp", ""],
    ["200", "Valyuta kursi farqidan zararlar", "exp", ""],
    ["210", "Moliyaviy faoliyat bo''yicha boshqa xarajatlar", "exp", ""],
    ["170", "Moliyaviy faoliyat bo''yicha xarajatlar, jami (180 – 210)", "exp", "+180+190+200+210"],
    ["220", "Umumxo''jalik faoliyatining foydasi (zarari) (100 + 110 − 170)", "res", "+100+110-170"],
    ["230", "Favqulodda foyda va zararlar", "res", ""],
    ["240", "Foyda solig''ini to''laguncha foyda (zarar) (220 ± 230)", "res", "+220+230"],
    ["250", "Foyda solig''i", "exp", ""],
    ["260", "Foydadan boshqa soliqlar va yig''imlar", "exp", ""],
    ["270", "Hisobot davrining sof foydasi (zarari) (240 − 250 − 260)", "res", "+240-250-260"]
  ]'::jsonb end
$$;
revoke all on function app.fin_gl_form_def(int) from public, anon, authenticated;

-- Shakl qatorlari: item qiymatlari (p_vals: {satr: summa}) → [{code, name, kind, value}] jami satrlar formula bo'yicha.
create or replace function app.fin_gl_form_fill(p_form int, p_vals jsonb) returns jsonb
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare d jsonb; v jsonb := '{}'::jsonb; out jsonb := '[]'::jsonb; f text; s numeric; m text[];
begin
  for d in select x from jsonb_array_elements(app.fin_gl_form_def(p_form)) x loop
    if d ->> 2 = 'head' then
      out := out || jsonb_build_array(jsonb_build_object('code', d ->> 0, 'name', d ->> 1, 'kind', 'head'));
      continue;
    end if;
    f := d ->> 3;
    if f = '' then
      s := case when p_vals is null then null else coalesce((p_vals ->> (d ->> 0))::numeric, 0) end;
    elsif p_vals is null then
      s := null;
    else
      s := 0;
      for m in select regexp_matches(f, '([+-])([0-9]{3})', 'g') loop
        s := s + case m[1] when '+' then 1 else -1 end * coalesce((v ->> m[2])::numeric, 0);
      end loop;
    end if;
    v := v || jsonb_build_object(d ->> 0, s);
    out := out || jsonb_build_array(jsonb_build_object('code', d ->> 0, 'name', d ->> 1,
      'kind', case when f <> '' and p_form = 1 then 'total' else d ->> 2 end, 'total', f <> '', 'value', s));
  end loop;
  return out;
end $$;
revoke all on function app.fin_gl_form_fill(int, jsonb) from public, anon, authenticated;

-- 1-shakl item qiymatlari: p_start — yil boshidagi holat (p_y0 dan oldingi yozuvlar + boshlang'ich qoldiq), aks holda p_to gacha.
create or replace function app.fin_gl_f1_vals(p_y0 date, p_to date, p_start boolean) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_object_agg(x.line, x.v), '{}'::jsonb)
    from (select app.fin_gl_f1_line(l.account) as line,
                 sum(case when app.fin_gl_f1_line(l.account) in ('011', '021') or app.fin_gl_f1_line(l.account) >= '410'
                          then l.credit - l.debit else l.debit - l.credit end) as v
            from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where app.fin_gl_f1_line(l.account) is not null
             and case when p_start
                      then e.day < p_y0 or (e.day <= p_to and (e.kind = 'opening'
                           or exists (select 1 from public.gl_entries o where o.id = e."reversalOf" and o.kind = 'opening')))
                      else e.day <= p_to end
           group by 1) x
$$;
revoke all on function app.fin_gl_f1_vals(date, date, boolean) from public, anon, authenticated;

-- 2-shakl item qiymatlari [p_from, p_to]: oy yopishning natija yozuvlarisiz (MC-8 … MC-11 va stornolari).
create or replace function app.fin_gl_f2_vals(p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_object_agg(x.line, x.v), '{}'::jsonb)
    from (select app.fin_gl_f2_line(l.account) as line,
                 sum(case when app.fin_gl_f2_line(l.account) in ('010', '090', '120', '130', '140', '150', '160', '230')
                          then l.credit - l.debit else l.debit - l.credit end) as v
            from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where e.day between p_from and p_to and app.fin_gl_f2_line(l.account) is not null
             and not (e."sourceType" = 'gl_close' and e."sourceKind" ~ '^mc(08|09|10|11y?)_')
           group by 1) x
$$;
revoke all on function app.fin_gl_f2_vals(date, date) from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function public.fin_gl_forms(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_today date := app.fin_today(); v_start date := app.fin_gl_start(); v_m text; v_from date; v_to date; v_y0 date;
  v_pf date; v_pt date; v_f1s jsonb; v_f1e jsonb; v_f2 jsonb; v_f2p jsonb; v_a numeric; v_p numeric; v_as numeric; v_ps numeric;
  v_270 numeric; v_mc11 numeric; v_open jsonb; v_t0 numeric; v_t0s numeric; v_un jsonb; v_neg jsonb; v_res jsonb; v_ok boolean;
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: moliyaviy hisobotni Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is not null and jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if exists (select 1 from jsonb_object_keys(coalesce(p, '{}'::jsonb)) k where k <> 'period') then
    raise exception 'Noma''lum parametr (faqat period)' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_m := nullif(btrim(coalesce(p ->> 'period', '')), '');
  if v_m is null then
    -- bo'sh: o'tgan oy, lekin bosh kitob boshlangan oydan oldin emas; bosh kitob hali boshlanmagan bo'lsa — faqat holat
    v_from := greatest((date_trunc('month', v_today) - interval '1 month')::date, date_trunc('month', v_start)::date);
    if v_from > v_today then
      return jsonb_build_object('notStarted', true, 'glStart', v_start, 'today', v_today, 'period', to_char(v_from, 'YYYY-MM'));
    end if;
    v_m := to_char(v_from, 'YYYY-MM');
  end if;
  if v_m !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Davr noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v_to := ((v_m || '-01')::date + interval '1 month' - interval '1 day')::date;
  if (v_m || '-01')::date > v_today then
    raise exception 'Kelajak davri uchun hisobot yo''q' using errcode = '22023', hint = 'fin:gl_future';
  end if;
  if v_to < v_start then
    raise exception 'Bosh kitob % dan boshlangan — undan oldingi davr uchun hisobot yo''q', to_char(v_start, 'DD.MM.YYYY')
      using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v_y0 := date_trunc('year', v_to)::date;
  v_from := greatest(v_y0, v_start);

  -- 1-shakl
  v_f1s := app.fin_gl_f1_vals(v_y0, v_to, true);
  v_f1e := app.fin_gl_f1_vals(v_y0, v_to, false);
  -- 2-shakl: joriy va o'tgan yilning shu davri (bosh kitobdan oldin — yo'q)
  v_f2 := app.fin_gl_f2_vals(v_from, v_to);
  v_pt := (v_to - interval '1 year')::date;
  v_pt := (date_trunc('month', v_pt) + interval '1 month' - interval '1 day')::date;
  v_pf := greatest((v_y0 - interval '1 year')::date, v_start);
  v_f2p := case when v_pt >= v_start then app.fin_gl_f2_vals(v_pf, v_pt) end;

  v_f1s := app.fin_gl_form_fill(1, v_f1s);
  v_f1e := app.fin_gl_form_fill(1, v_f1e);
  select (x ->> 'value')::numeric into v_as from jsonb_array_elements(v_f1s) x where x ->> 'code' = '400';
  select (x ->> 'value')::numeric into v_ps from jsonb_array_elements(v_f1s) x where x ->> 'code' = '780';
  select (x ->> 'value')::numeric into v_a from jsonb_array_elements(v_f1e) x where x ->> 'code' = '400';
  select (x ->> 'value')::numeric into v_p from jsonb_array_elements(v_f1e) x where x ->> 'code' = '780';
  v_res := app.fin_gl_form_fill(2, v_f2);
  v_f2p := app.fin_gl_form_fill(2, v_f2p);
  -- 2-shakl qatorlari: {code, name, kind, total, value, prev}
  v_res := (select jsonb_agg(c || jsonb_build_object('prev', pr -> 'value') order by o)
              from jsonb_array_elements(v_res) with ordinality a(c, o)
              join jsonb_array_elements(v_f2p) with ordinality b(pr, o2) on o2 = o);
  select (x ->> 'value')::numeric into v_270 from jsonb_array_elements(v_res) x where x ->> 'code' = '270';
  -- 1-shakl qatorlari: {code, name, kind, total, start, end}
  v_f1e := (select jsonb_agg((c - 'value') || jsonb_build_object('start', s -> 'value', 'end', c -> 'value') order by o)
              from jsonb_array_elements(v_f1e) with ordinality a(c, o)
              join jsonb_array_elements(v_f1s) with ordinality b(s, o2) on o2 = o);

  -- MC-11 davr bo'yicha: 9910 → 8710 (yopish yozuvlari va ularning stornolari)
  select coalesce(sum(l.credit - l.debit), 0) into v_mc11
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where e.day between v_from and v_to and e."sourceType" = 'gl_close' and e."sourceKind" ~ '^mc11_' and l.account = '8710';
  -- qulflanmagan oylar (bosh kitob boshlangan oydan)
  select coalesce(jsonb_agg(to_char(g, 'YYYY-MM') order by g), '[]'::jsonb) into v_open
    from generate_series(date_trunc('month', v_from), date_trunc('month', v_to), interval '1 month') g
   where not exists (select 1 from public.gl_periods x where x.id = to_char(g, 'YYYY-MM') and x.status = 'locked');
  -- 0000 qoldig'i; xaritada yo'q hisoblar (balansdagi 4 xonali / 2-shakl davrida 99xx harakati)
  select coalesce(sum(l.debit - l.credit) filter (where e.day <= v_to), 0),
         coalesce(sum(l.debit - l.credit) filter (where e.day < v_y0 or e.kind = 'opening'), 0)
    into v_t0, v_t0s
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" where l.account = '0000';
  select coalesce(jsonb_agg(jsonb_build_object('account', x.account, 'amount', x.v) order by x.account), '[]'::jsonb) into v_un
    from (select l.account, sum(l.debit - l.credit) as v
            from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where e.day between v_from and v_to and l.account ~ '^99' and l.account <> '9910'
              or (e.day between v_from and v_to and l.account = '9910'
                  and not (e."sourceType" = 'gl_close' and e."sourceKind" ~ '^mc(08|09|10|11y?)_'))
           group by 1 having sum(l.debit - l.credit) <> 0) x;
  -- manfiy item satrlari (440 dan tashqari — u doim manfiy) — ma'lumot uchun
  select coalesce(jsonb_agg(jsonb_build_object('code', x ->> 'code', 'value', (x ->> 'end')::numeric) order by x ->> 'code'), '[]'::jsonb) into v_neg
    from jsonb_array_elements(v_f1e) x
   where x ->> 'kind' = 'item' and x ->> 'code' <> '440' and (x ->> 'end')::numeric < 0;

  v_ok := v_a = v_p and v_as = v_ps and v_t0 = 0 and jsonb_array_length(v_un) = 0;
  return jsonb_build_object(
    'period', v_m, 'from', v_from, 'to', v_to, 'yearStart', v_y0, 'today', v_today, 'glStart', v_start,
    'prevFrom', case when v_pt >= v_start then v_pf end, 'prevTo', case when v_pt >= v_start then v_pt end,
    'form1', v_f1e, 'form2', v_res,
    'checks', jsonb_build_object(
      'balance', jsonb_build_object('ok', v_a = v_p and v_as = v_ps, 'aktiv', v_a, 'passiv', v_p, 'diff', v_a - v_p,
                                    'aktivStart', v_as, 'passivStart', v_ps, 'diffStart', v_as - v_ps),
      'result', jsonb_build_object('applicable', jsonb_array_length(v_open) = 0, 'ok', jsonb_array_length(v_open) = 0 and v_270 = v_mc11,
                                   'f270', v_270, 'mc11', v_mc11, 'diff', v_270 - v_mc11, 'openMonths', v_open),
      'tech0000', jsonb_build_object('ok', v_t0 = 0 and v_t0s = 0, 'end', v_t0, 'start', v_t0s),
      'unmapped', v_un, 'negative', v_neg),
    'status', case when not v_ok or (jsonb_array_length(v_open) = 0 and v_270 <> v_mc11) then 'error'
                   when jsonb_array_length(v_open) > 0 then 'draft' else 'ok' end);
end $$;
revoke all on function public.fin_gl_forms(jsonb) from public, anon;
grant execute on function public.fin_gl_forms(jsonb) to authenticated;
