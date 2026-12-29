\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: kassa-day.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- kassa-day.sql — MOLIYA ISH REJASI, 1a-BOSQICH (F1.9): KASSA KUNI SIKLI VA O'QISH FUNKSIYALARI.
--   kassa_opening_set(p)        — boshlang'ich qoldiq (komissiya sanashi) va birinchi kassa kuni: FAQAT Direktor, kassa ishga tushguncha;
--                                 to'xtatilgan kassada — qayta ishga tushirish qoldig'i va farq dalolatnomasi (ishga-tushirish §9);
--   app.kassa_golive_guard(...) — «ishga tushadigan kun» o'zgarishi (fin_org_set): to'xtatish va qayta ishga tushirish shartlari (ui-5);
--   kassa_day_close(p)          — kunni SANAB yopish (oyning oxirgi ish kunida — oylik komissiya inventarizatsiyasi, INV-16, F2.8):
--                                 farq (sanalgan − hisobdagi − hali o'tkazilmagan) shu kun sanasi bilan tizim
--                                 hujjatiga aylanadi (kamomad KO-2 Dt 5910, ortiqcha KO-1 Kt 9390), varaqlar va xesh muzlaydi; hali
--                                 o'tkazilmagan yozuvlar — qurilma navbati ro'yxati (kalit bilan; keyin kech kirim orderiga bog'lanadi)
--                                 va «Q» blankalari (state-2, crit-3); oyna ko'rsatgan qoldiq o'zgargan bo'lsa — rad (kassa:stale);
--   kassa_handover(p)           — smena topshirish-qabul, IKKI BOSQICHLI (state-6): topshiruvchi sanab KUTILAYOTGAN topshirish yozadi
--                                 (kassa egasi bo'lmasa — kassir o'rniga, komissiya bilan; sec-2), kassada hujjat to'xtaydi;
--   kassa_handover_accept(id)   — qabul qiluvchi o'z hisobidan qabul qiladi: sanash dalolatnomasi, farq hujjati (kassa egasi —
--                                 topshiruvchi), kassa egasi — qabul qiluvchi; kassa_handover_cancel(id, sabab) — bekor / rad etish;
--   kassa_day_verify(...)       — 2-ro'yxat / Direktor tekshiradi: tekshiruvchi ≠ yopuvchi, ≠ shu kun hujjat o'tkazgan, bekor qilgan,
--                                 Z-hisobotni kiritgan / tuzatgan va kunni qayta ochganlar (crit-4); raqamlarda bo'shliq, xesh yoki
--                                 jamlar mos kelmasa — rad;
--   kassa_day_z(p)              — onlayn kassa (NKM) Z-hisobotini kiritish / tuzatish (kun tekshirilguncha; yopishda ham beriladi);
--                                 tizim Z ni fiskal chekli KO-1 va terminal to'lovlari bilan solishtiradi (F1.26); yopilgandan keyingi
--                                 o'zgarish belgilanadi va nazorat ro'yxatida ko'rinadi;
--   kassa_day_reopen(...)       — FAQAT Direktor, sabab bilan, faqat oxirgi yopilgan (tekshirilmagan) kun;
--   kassa_shortage_decide(...)  — kamomad bo'yicha Direktor qarori (xodim zimmasiga 4730 — faqat xodim kartasiga; hisobdan chiqarish 9430);
--   kassa_state(desk)           — «Kassa» kun kartasi uchun holat; kassa_day_book(desk, day) — KO-4 / kunlik hisobot (RP-02) ma'lumoti;
--   kassa_journal(desk, from, to) — KO-3: kirim va chiqim orderlari jurnali (davr ≤ 93 kun; chop etish va XLSX — sahifada);
--   kassa_journal_export(...)   — KO-3 Excel uchun ma'lumot (FD-28): kassirga yo'q, 2-ro'yxatga ismsiz, Direktorga to'liq;
--   kassa_matrix(desk, month)   — RP-08: oylik statiya matritsasi (statiya × kun; kunlik jamlar va qoldiq; chop etish va XLSX — sahifada);
--   kassa_month_pack(desk, month) — buxgalter uchun oylik kassa to'plami (E1–E4: KO-3, matritsa, kassa kunlari, hisobdorlar; FD-28);
--   kassa_pay_sheet(party, year) — xodimning o'quv yili ish haqi to'lov qaydnomasi (F2.14, Sh-8 B17);
--   kassa_month_check(desk, month) — oy oxiri ro'yxati (F2.8): yopilmagan / tekshirilmagan kunlar, oylik komissiya inventarizatsiyasi
--                                 (INV-16), qarorsiz kamomad, Z-hisobot, avanslar, biriktirilmagan tushumlar, vedomost, surat va davr qulfi;
--   kassa_kpi(desk, weeks)      — RP-22 haftalik ko'rsatkichlar (o'z vaqtida yopilgan kunlar, tekshirilmagan, farqlar, EX-49 ulushi,
--                                 muddati o'tgan avanslar) — Direktor va 2-ro'yxat; dushanba kungi Telegram hisobotida o'tgan hafta;
--   kassa_checks(desk)          — nazorat ro'yxati, RP-06 (raqam bo'shliqlari, yopilmagan / tekshirilmagan kunlar, qarorsiz kamomad,
--                                 moslik P1/P4/P5/P8, hisobdorlar muddati, limit, Z-hisobot …);
--   app.kassa_daily(day)        — Direktorning kunlik Telegram hisobotidagi kassa bloki va nazorat qatori (RP-05; director_daily chaqiradi);
--   kassa_refs() / kassa_people() / kassa_overview(desk) / kassa_doc_get(id) — «Kassa» ekrani va chop etish uchun o'qish;
--   kassa_print_mark(kind, id)  — chop etish jurnali: birinchi chop etish — asl nusxa, keyingilari — «НУСХА».
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2).
-- =====================================================================

-- ---------- Yordamchilar ----------
-- Yopilgan kun mazmuni izi: kun boshi + hujjatlar (raqam, holat, summa, tomon, Dt/Kt qatorlari). Yopilgandan keyin o'zgarmasligi shart.
create or replace function app.kassa_day_hash(p_day_id text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select encode(sha256(convert_to(
           d.desk || '|' || to_char(d.day, 'YYYY-MM-DD') || '|' || trim_scale(d.opening)::text || '|' ||
           coalesce((select string_agg(
                       c.form || ':' || c.no || ':' || c.status || ':' || trim_scale(c.amount)::text || ':' || c.op || ':' ||
                       coalesce(c."partyType", '') || ':' || coalesce(c."partyId", '') || ':' ||
                       coalesce((select string_agg(l.debit || '>' || l.credit || '=' || trim_scale(l.amount)::text || '@' || coalesce(l."articleId", ''), ','
                                                   order by l."lineNo")
                                   from public.cash_doc_lines l where l."docId" = c.id), ''),
                       ';' order by c.form, c.no)
                       from public.cash_docs c where c."dayId" = d.id and c.status in ('posted', 'void')), ''), 'UTF8')), 'hex')
    from public.cash_days d where d.id = p_day_id
$$;
revoke all on function app.kassa_day_hash(text) from public, anon, authenticated;

-- Raqamlash nazorati: hisoblagich = hujjatlar soni = eng katta raqam (bo'shliq va takror yo'q).
create or replace function app.kassa_gap_check(p_desk text, p_year int) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('series', x.series, 'lastNo', x.last_no, 'count', x.cnt, 'max', x.mx) order by x.series), '[]'::jsonb)
    from (select s.series,
                 coalesce((select k."lastNo" from public.doc_counters k where k.desk = p_desk and k.series = s.series and k.year = p_year), 0) as last_no,
                 (select count(*) from public.cash_docs c where c.desk = p_desk and c.series = s.series and c.year = p_year and c.no is not null) as cnt,
                 coalesce((select max(c.no) from public.cash_docs c where c.desk = p_desk and c.series = s.series and c.year = p_year), 0) as mx
            from (values ('KO1'), ('KO2'), ('ACT'), ('OFS'), ('ADV')) s(series)) x
   where x.last_no <> x.cnt or x.last_no <> x.mx
$$;
revoke all on function app.kassa_gap_check(text, int) from public, anon, authenticated;

-- JSON'dan manfiy bo'lmagan summa (0 mumkin): sanalgan pul, hali o'tkazilmagan yozuvlar.
create or replace function app.kassa_amount0(p_val jsonb, p_what text) returns numeric
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare v numeric;
begin
  if p_val is null or jsonb_typeof(p_val) = 'null' then return null; end if;
  if jsonb_typeof(p_val) not in ('number', 'string') then
    raise exception '%: summa noto''g''ri', p_what using errcode = '22023', hint = 'kassa:amount';
  end if;
  begin v := (p_val #>> '{}')::numeric;
  exception when others then raise exception '%: summa noto''g''ri', p_what using errcode = '22023', hint = 'kassa:amount'; end;
  if v is null or v = 'NaN'::numeric or not (v >= 0 and v < 1e12) or v <> round(v, 2) then
    raise exception '%: summa noto''g''ri (manfiy emas, tiyin 2 xonagacha)', p_what using errcode = '22023', hint = 'kassa:amount';
  end if;
  return v;
end $$;
revoke all on function app.kassa_amount0(jsonb, text) from public, anon, authenticated;

-- Nominallar bo'yicha sanash {"100000": 12, "50000": 3} — yig'indisi sanalgan summaga teng bo'lishi shart.
create or replace function app.kassa_denoms_check(p_denoms jsonb, p_counted numeric) returns jsonb
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare k text; v_sum numeric := 0; v_nom numeric; v_cnt numeric;
begin
  if p_denoms is null or jsonb_typeof(p_denoms) = 'null' then return null; end if;
  if jsonb_typeof(p_denoms) <> 'object' then
    raise exception 'Nominallar noto''g''ri' using errcode = '22023', hint = 'kassa:denoms';
  end if;
  if p_denoms = '{}'::jsonb then return null; end if;
  for k in select jsonb_object_keys(p_denoms) loop
    begin v_nom := k::numeric; v_cnt := (p_denoms ->> k)::numeric;
    exception when others then raise exception 'Nominallar noto''g''ri' using errcode = '22023', hint = 'kassa:denoms'; end;
    if v_nom is null or v_cnt is null or v_nom = 'NaN'::numeric or v_cnt = 'NaN'::numeric
       or not (v_nom > 0 and v_nom < 1e9) or not (v_cnt >= 0 and v_cnt < 1e9) or v_cnt <> trunc(v_cnt) then
      raise exception 'Nominallar noto''g''ri' using errcode = '22023', hint = 'kassa:denoms';
    end if;
    v_sum := v_sum + v_nom * v_cnt;
  end loop;
  if v_sum <> p_counted then
    raise exception 'Nominallar yig''indisi (%) sanalgan summaga (%) teng emas', v_sum, p_counted using errcode = '22023', hint = 'kassa:denoms';
  end if;
  return p_denoms;
end $$;
revoke all on function app.kassa_denoms_check(jsonb, numeric) from public, anon, authenticated;

-- Komissiya a'zolari [{title, name}] — matnlar tozalanadi; nechta a'zo borligi qaytadi.
create or replace function app.kassa_commission(p jsonb) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce((select jsonb_agg(jsonb_build_object('title', left(btrim(coalesce(m ->> 'title', '')), 120), 'name', left(btrim(coalesce(m ->> 'name', '')), 200)))
                     from jsonb_array_elements(case when jsonb_typeof(p) = 'array' then p else '[]'::jsonb end) m
                    where jsonb_typeof(m) = 'object' and length(btrim(coalesce(m ->> 'name', ''))) >= 3), '[]'::jsonb)
$$;
revoke all on function app.kassa_commission(jsonb) from public, anon, authenticated;

-- Komissiya inventarizatsiyasi (F2.8, INV-16): kassadagi foydalanilmagan qat'iy hisobdagi blankalar («Q» kvitansiyalari) — {count, nos}:
--   soni (butun son; blanka yo'q — 0) va raqamlari (soni > 0 bo'lsa majburiy, masalan «0012–0050»). Berilmagan — NULL (dalolatnomada qator yo'q).
create or replace function app.kassa_blanks(p jsonb) returns jsonb
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare v_cnt int; v_nos text;
begin
  if p is null or jsonb_typeof(p) = 'null' then return null; end if;
  if jsonb_typeof(p) <> 'object' then
    raise exception 'Qat''iy hisobdagi blankalar ma''lumoti noto''g''ri' using errcode = '22023', hint = 'kassa:blanks';
  end if;
  begin v_cnt := nullif(btrim(coalesce(p ->> 'count', '')), '')::int; exception when others then v_cnt := -1; end;
  v_nos := left(btrim(coalesce(p ->> 'nos', '')), 300);
  if v_cnt is null and v_nos = '' then return null; end if;
  if v_cnt is null or v_cnt < 0 or v_cnt > 100000 or (v_cnt > 0 and v_nos = '') or (v_cnt = 0 and v_nos <> '') then
    raise exception 'Qat''iy hisobdagi blankalar: soni (butun son) va raqamlari birga kiritiladi; blanka yo''q bo''lsa — 0' using errcode = '22023', hint = 'kassa:blanks';
  end if;
  return jsonb_build_object('count', v_cnt, 'nos', v_nos);
end $$;
revoke all on function app.kassa_blanks(jsonb) from public, anon, authenticated;

-- ---------- Hali o'tkazilmagan yozuvlar (state-2, crit-3) ----------
-- Qurilma navbati (oflayn) yozuvlari — mijoz yuboradi: [{ref: to'lov kaliti (record_manual_payment payId, 'man_…'), amount}]. Avval
--   mijoz faqat soni va summasini yuborardi — server uni tekshira olmasdi (navbat shu orada o'tib ketsa yoki yozuv o'ylab topilsa ham).
--   Tekshiriladi: kalit shakli, summa, takror yo'q, ko'pi bilan 200 ta; berilmagan — bo'sh ro'yxat.
create or replace function app.kassa_pending_parse(p jsonb) returns jsonb
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare r jsonb; v_out jsonb := '[]'::jsonb; v_ref text; v_seen text[] := '{}';
begin
  if p is null or jsonb_typeof(p) = 'null' then return '[]'::jsonb; end if;
  if jsonb_typeof(p) <> 'array' then
    raise exception 'Qurilma navbatidagi yozuvlar ro''yxati noto''g''ri' using errcode = '22023', hint = 'kassa:pending_refs';
  end if;
  if jsonb_array_length(p) > 200 then
    raise exception 'Bitta sanashda qurilma navbatidagi yozuvlar 200 tadan ko''p bo''lmaydi' using errcode = '22023', hint = 'kassa:pending_refs';
  end if;
  for r in select x from jsonb_array_elements(p) x loop
    v_ref := case when jsonb_typeof(r) = 'object' then btrim(coalesce(r ->> 'ref', '')) else '' end;
    if v_ref !~ '^man_[A-Za-z0-9_]{3,64}$' then
      raise exception 'Qurilma navbatidagi yozuv kaliti noto''g''ri (%)', left(r::text, 80) using errcode = '22023', hint = 'kassa:pending_refs';
    end if;
    if v_ref = any (v_seen) then
      raise exception 'Qurilma navbatidagi yozuv ikki marta ko''rsatilgan (%)', v_ref using errcode = '22023', hint = 'kassa:pending_refs';
    end if;
    v_seen := v_seen || v_ref;
    v_out := v_out || jsonb_build_object('ref', v_ref, 'amount', app.kassa_amount(r -> 'amount', 'Qurilma navbatidagi yozuv (' || v_ref || ')'));
  end loop;
  return v_out;
end $$;
revoke all on function app.kassa_pending_parse(jsonb) from public, anon, authenticated;

-- Hali KELMAGAN yozuvlar: ro'yxatdagi to'lovi serverda hali yo'qlari. Navbatdagi naqd to'lov kirim orderi bilan BIR tranzaksiyada yoziladi —
--   «to'lov bor» = «kech kirim orderi keldi» (bog'landi). Kunni yopish / smena topshirishda kassa qulfi ostida chaqiriladi: navbat shu payt
--   o'tib ketgan bo'lsa — yozuv tushib qoladi (pul qoldiqda bor, ikkinchi marta ayirilmaydi), o'tmagan bo'lsa — kelmagan hisoblanadi.
--   O'ylab topilgan kalit hisobga olinmagan (kirim orderisiz) to'lov bera oladiganidan ortiq narsa bermaydi: faqat ortiqchani yashiradi
--   va bog'lanmay qoladi (nazorat ro'yxatida, kunni tekshirishda izoh majburiy).
create or replace function app.kassa_pending_open(p_refs jsonb) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_agg(x.r order by x.o), '[]'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(p_refs) = 'array' then p_refs else '[]'::jsonb end) with ordinality x(r, o)
   where not exists (select 1 from public.payments p where p.id = x.r ->> 'ref')
$$;
revoke all on function app.kassa_pending_open(jsonb) from public, anon, authenticated;

-- Kunning hali bog'lanmagan e'lon qilingan yozuvlari: kunni yopishda (cash_days."pendingRefs") va shu kungi qabul qilingan smena
--   topshirishlarda (cash_counts) e'lon qilingan qurilma navbati yozuvlaridan kirim orderi hali kelmaganlari (takrorsiz) va «Q» blankalari
--   (avtomatik bog'lanmaydi). {refs: [{ref, amount, kind}], n, sum, paperCount, paperSum, paperNos}. Kunni tekshirish (izoh majburiy),
--   davr qulfi, kassani to'xtatish, nazorat ro'yxati va «Kassa» sahifasi — shu bitta qoida.
create or replace function app.kassa_day_pending(p_day_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  with refs as (
    select r ->> 'ref' as ref, (r ->> 'amount')::numeric as amount, 'close' as kind, 1 as ord
      from public.cash_days d cross join lateral jsonb_array_elements(case when jsonb_typeof(d."pendingRefs") = 'array' then d."pendingRefs" else '[]'::jsonb end) r
     where d.id = p_day_id and d.status <> 'open'
    union all
    select r ->> 'ref', (r ->> 'amount')::numeric, 'handover', 2
      from public.cash_counts n cross join lateral jsonb_array_elements(case when jsonb_typeof(n."pendingRefs") = 'array' then n."pendingRefs" else '[]'::jsonb end) r
     where n."dayId" = p_day_id and n.kind = 'handover'),
  o as (select distinct on (x.ref) x.ref, x.amount, x.kind from refs x
         where not exists (select 1 from public.payments p where p.id = x.ref)
         order by x.ref, x.ord)
  select jsonb_build_object('refs', coalesce((select jsonb_agg(jsonb_build_object('ref', o.ref, 'amount', o.amount, 'kind', o.kind) order by o.ref) from o), '[]'::jsonb),
                            'n', (select count(*) from o), 'sum', coalesce((select sum(o.amount) from o), 0),
                            'paperCount', d."paperCount", 'paperSum', d."paperSum", 'paperNos', d."paperNos")
    from public.cash_days d where d.id = p_day_id
$$;
revoke all on function app.kassa_day_pending(text) from public, anon, authenticated;

-- g7v-3: kunni yopish va smena topshirishda mijoz ro'yxatiga (qurilma navbati) shu kungi QABUL QILINGAN smena topshirishlarida e'lon
--   qilingan, hali kelmagan yozuvlar qo'shiladi (app.kassa_day_pending, 'handover'; takrorsiz — ikkalasida bo'lsa, mijozniki): qabul sanashi
--   ularni ayirgan — pul kassada, hisobda hali yo'q. Avval qabul qiluvchi kunni navbatida bu yozuv bo'lmagan qurilmadan yopsa — soxta
--   ortiqcha, yozuv kelgan kuni esa xuddi shuncha soxta kamomad chiqardi. Ochiq kunda kunni yopish yozuvlari yo'q. Qo'shilganlari ham
--   sanashdan ayiriladi, yopish / yangi topshirish bilan saqlanadi va keyin kelgan kech kirim orderiga odatdagidek bog'lanadi.
--   Qo'shilganlari sanalgan puldan oshmaydi: p_room — sanalgan pul − mijozning hali kelmagan yozuvlari − «Q» blankalari; kichigidan
--   boshlab sig'guncha qo'shiladi. Sig'magani — puli kassada emas (masalan, to'lov yangi kalit bilan qayta kiritilib, pul bankka topshirilgan
--   yoki kamomad hisobdagi qoldiqdan katta): ayirilmaydi va saqlanmaydi — smena topshirish yozuvi bo'lib bog'lanmagan qoladi
--   (app.kassa_day_pending: kunni tekshirishda izoh, nazorat ro'yxati), keyin kelsa — odatdagidek bog'lanadi (o'sha yopishdagi ortiqcha va
--   kelgan kungi kamomad birgalikda haqiqiy farq). Aks holda «sanalgan summa hali o'tkazilmagan yozuvlardan kam bo'lmaydi» (kassa:count;
--   kun oxiri qoldig'i manfiy bo'lmaydi: sanalgan = qoldiq + hali o'tkazilmagan — cash_days_counted) qoidasi kunni yopish va smena
--   topshirishni butunlay to'xtatardi — yopuvchi server qo'shgan yozuvni olib tashlay olmaydi (g7b-v1). p_refs — mijozning hali kelmagan
--   yozuvlari (app.kassa_pending_open dan keyin). Kassa qulfi ostida chaqiriladi.
drop function if exists app.kassa_pending_merge(text, jsonb);   -- oraliq ta'rif (sig'imsiz; chiqarilmagan)
create or replace function app.kassa_pending_merge(p_day_id text, p_refs jsonb, p_room numeric) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare r record; v_out jsonb := coalesce(p_refs, '[]'::jsonb); v_room numeric := coalesce(p_room, 0);
begin
  for r in select x ->> 'ref' as ref, (x ->> 'amount')::numeric as amount
             from jsonb_array_elements(app.kassa_day_pending(p_day_id) -> 'refs') x
            where x ->> 'kind' = 'handover'
              and not exists (select 1 from jsonb_array_elements(coalesce(p_refs, '[]'::jsonb)) a where a ->> 'ref' = x ->> 'ref')
            order by (x ->> 'amount')::numeric, (x ->> 'ref') collate "C" loop
    exit when r.amount > v_room;   -- kichigidan boshlab: keyingilari ham sig'maydi
    v_out := v_out || jsonb_build_object('ref', r.ref, 'amount', r.amount);
    v_room := v_room - r.amount;
  end loop;
  return v_out;
end $$;
revoke all on function app.kassa_pending_merge(text, jsonb, numeric) from public, anon, authenticated;

-- ---------- Sanash yadrosi: farq bo'lsa — SHU KUN sanasi bilan tizim hujjati (CT-14) ----------
--   farq = sanalgan − hisobdagi qoldiq − hali o'tkazilmagan (oflayn) yozuvlar. Kamomad — KO-2 Dt 5910; ortiqcha — KO-1 Kt 9390.
--   Tizim hujjati hech kimni «o'tkazuvchi» qilmaydi (postedBy bo'sh) — tekshiruvchini cheklamaydi.
--   sec-2: kassa egasi (p_holder — kun kassiri; smenada — topshiruvchi) va sanagan xodim (p_by) ALOHIDA yoziladi — hujjat suratida
--   ("cashierUid", "countedBy"; smenada — "toUid", "handoverId") va sanash dalolatnomasida; ismlar shu paytdagi holatda (sec-4).
--   Kamomad bo'yicha «xodim zimmasiga» qarorida standart javobgar — faqat kassa egasi o'zi sanagan va boshqa hech kim kassa orderini
--   o'tkazmagan / bekor qilmagan bo'lsa (app.kassa_shortage_default). g6v-1: kunning «boshqalar» ro'yxati (cash_days."othersUids"; kassa
--   egasisiz) hujjat suratiga ko'chadi ("others", ismlari — names da); smenada bu — topshiruvchining davri.
--   p_uid — amalni bajarayotgan seans (hujjatni yaratgan): kunni yopgan yoki smenani qabul qilgan xodim.
--   state-2, crit-3: p_pending — hali o'tkazilmagan yozuvlar jami; tarkibi sanash dalolatnomasida saqlanadi — p_refs (qurilma navbati
--   yozuvlari, sanash paytida serverda hali yo'q bo'lganlari: [{ref, amount}]) va p_paper («Q» blankalari: {count, sum, nos}; faqat kunni
--   yopishda); farq hujjati suratida ham ("pendingRefs", "paper").
--   F2.8 (INV-16): komissiya inventarizatsiyasi — p_kind 'monthly' / 'yearly' (oylik / yillik sanash, kunni yopishda) yoki p_mol (moddiy
--   javobgar shaxs almashganda, smena topshirishda): dalolatnoma va farq hujjati asosi — «inventarizatsiya qilish dalolatnomasi (INV-16)»;
--   p_blanks — foydalanilmagan qat'iy hisobdagi blankalar (app.kassa_blanks; faqat komissiya inventarizatsiyasida).
drop function if exists app.kassa_count_apply(text, text, date, text, numeric, numeric, jsonb, jsonb, text, text, text);   -- avvalgi ta'rif (kassa egasisiz)
drop function if exists app.kassa_count_apply(text, text, date, text, numeric, numeric, jsonb, jsonb, text, text, text, text, text, text);   -- avvalgi ta'rif (navbat yozuvlarisiz)
drop function if exists app.kassa_count_apply(text, text, date, text, numeric, numeric, jsonb, jsonb, jsonb, jsonb, text, text, text, text, text, text);   -- avvalgi ta'rif (INV-16 belgisisiz)
create or replace function app.kassa_count_apply(p_desk text, p_day_id text, p_day date, p_kind text, p_counted numeric, p_pending numeric,
                                                 p_refs jsonb, p_paper jsonb, p_denoms jsonb, p_commission jsonb, p_note text, p_uid text,
                                                 p_holder text, p_by text, p_to_uid text, p_handover text, p_mol boolean, p_blanks jsonb,
                                                 out o_expected numeric, out o_diff numeric, out o_doc_id text, out o_count_id text)
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_names jsonb := app.kassa_names(array[p_holder, p_by, p_to_uid]); v_others text[];
        v_refs jsonb := case when jsonb_typeof(p_refs) = 'array' then p_refs else '[]'::jsonb end;
        v_pc int := coalesce((p_paper ->> 'count')::int, 0); v_ps numeric := coalesce((p_paper ->> 'sum')::numeric, 0);
        v_inv boolean := p_kind in ('monthly', 'yearly') or coalesce(p_mol, false);
begin
  o_expected := app.kassa_day_balance(p_day_id);
  if p_counted < p_pending then
    raise exception 'Sanalgan summa hali o''tkazilmagan yozuvlar summasidan kam bo''lmaydi' using errcode = '22023', hint = 'kassa:count';
  end if;
  o_diff := p_counted - o_expected - p_pending;
  if o_diff <> 0 then
    select coalesce(array_agg(u.x order by u.n), '{}'::text[]) into v_others
      from public.cash_days d cross join lateral unnest(d."othersUids") with ordinality u(x, n)
     where d.id = p_day_id and u.x is distinct from p_holder;
    select b.o_id into o_doc_id from app.kassa_doc_build(jsonb_build_object(
        'desk', p_desk, 'op', case when o_diff > 0 then 'in_surplus' else 'out_shortage' end, 'amount', abs(o_diff),
        'clientRef', 'sysdiff_' || replace(gen_random_uuid()::text, '-', ''), 'isSystem', true,
        'partyName', case when o_diff > 0 then 'Kassa ortiqchasi' else 'Kassa kamomadi' end,
        'basis', case when v_inv then 'Kassani inventarizatsiya qilish dalolatnomasi (INV-16), ' else 'Kassani sanash dalolatnomasi, ' end || to_char(p_day, 'DD.MM.YYYY'),
        'note', case p_kind when 'handover' then case when coalesce(p_mol, false) then 'Moddiy javobgar shaxs almashganda inventarizatsiya (smena topshirish-qabul)'
                                                      else 'Smena topshirish-qabul sanashi' end
                            when 'monthly' then 'Oylik komissiya inventarizatsiyasi (kun yopish)'
                            when 'yearly' then 'Yillik komissiya inventarizatsiyasi (kun yopish)'
                            else 'Kun yopish sanashi' end,
        'sourceSnapshot', jsonb_strip_nulls(jsonb_build_object('cashierUid', p_holder, 'countedBy', p_by, 'toUid', p_to_uid, 'handoverId', p_handover,
                                                               'expected', o_expected, 'counted', p_counted, 'pending', p_pending, 'kind', p_kind,
                                                               'molChange', case when coalesce(p_mol, false) then true end,
                                                               'pendingRefs', case when jsonb_array_length(v_refs) > 0 then v_refs end,
                                                               'paper', case when v_pc > 0 then jsonb_build_object('count', v_pc, 'sum', v_ps, 'nos', p_paper ->> 'nos') end,
                                                               'others', case when cardinality(v_others) > 0 then to_jsonb(v_others) end,
                                                               'names', v_names || app.kassa_names(v_others)))),
      case when o_diff > 0 then 'KO1' else 'KO2' end, p_uid, true) b;
    perform app.kassa_doc_post(o_doc_id, p_uid, true, null, false, p_day_id);
  end if;
  o_count_id := 'cc_' || replace(gen_random_uuid()::text, '-', '');
  insert into public.cash_counts (id, desk, day, "dayId", kind, expected, counted, "pendingSum", diff, "diffDocId", denoms, commission, "fromUid", "toUid", note, "byUid",
                                  "cashierUid", "handoverId", names, at, "pendingRefs", "paperCount", "paperSum", "paperNos", "molChange", blanks)
    values (o_count_id, p_desk, p_day, p_day_id, p_kind, o_expected, p_counted, p_pending, o_diff, o_doc_id, p_denoms, p_commission,
            case when p_kind = 'handover' then p_holder end, p_to_uid, left(btrim(coalesce(p_note, '')), 500), p_by,
            p_holder, p_handover, v_names, clock_timestamp(), v_refs, v_pc, v_ps, coalesce(p_paper ->> 'nos', ''),
            coalesce(p_mol, false) and p_kind = 'handover', case when v_inv then p_blanks end);
end $$;
revoke all on function app.kassa_count_apply(text, text, date, text, numeric, numeric, jsonb, jsonb, jsonb, jsonb, text, text, text, text, text, text, boolean, jsonb) from public, anon, authenticated;

-- Kamomad «xodim zimmasiga» bo'lsa — standart javobgar (sec-2, sec-4): FAQAT kassa egasi pulni o'zi sanagan (hujjat suratida
--   "cashierUid" = "countedBy") va shu davrda kassaga boshqa hech kim tegmagan bo'lsa (g6v-1: "others" — kassa egasidan boshqa kassa orderi
--   o'tkazgan / bekor qilganlar — bo'sh) — uning xodim kartasi (asosiy havola; bo'lmasa — yagona bog'langan karta). Boshqa holatda (kassir
--   o'rniga sanalgan, kassa egasi aniqlanmagan, boshqa xodim ham kassa orderi bilan ishlagan, hisob kartaga bog'lanmagan yoki kartalar bir
--   nechta; eski hujjat — sanagan xodim yozilmagan) — NULL: Direktor javobgar xodim kartasini o'zi tanlaydi (sababi — app.kassa_shortage_why).
create or replace function app.kassa_shortage_default(p_snap jsonb) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when coalesce(p_snap ->> 'cashierUid', '') <> '' and p_snap ->> 'cashierUid' = p_snap ->> 'countedBy'
                   and coalesce(jsonb_array_length(case when jsonb_typeof(p_snap -> 'others') = 'array' then p_snap -> 'others' end), 0) = 0 then
           coalesce((select case when u."staffRefType" = 'teacher' then 'teachers:' else 'staff:' end || u."staffRefId"
                       from public.users u
                      where u.id = p_snap ->> 'cashierUid' and coalesce(u."staffRefId", '') <> ''
                        and case when u."staffRefType" = 'teacher' then exists (select 1 from public.teachers t where t.id = u."staffRefId")
                                 else exists (select 1 from public.staff s where s.id = u."staffRefId") end),
                    (select c[1] from (select app.kassa_user_cards(p_snap ->> 'cashierUid') as c) x where cardinality(x.c) = 1)) end
$$;
revoke all on function app.kassa_shortage_default(jsonb) from public, anon, authenticated;

-- Nega standart javobgar yo'q (g6v-3) — BITTA manba: kamomad qarori xatosi (kassa_shortage_decide, kassa:shortage_party) ham, qaror oynasi
--   ham (kassa_overview → shortages: defaultWhy) shu matnni ko'rsatadi. Tartib: kassa egasi aniqlanmagan → eski hujjat (sanagan xodim
--   yozilmagan) → kassir o'rniga sanalgan → boshqa xodim ham kassa orderi o'tkazgan / bekor qilgan (ismlari — hujjat suratidagi ismlardan,
--   sanash paytidagi holatda) → hisob kartaga bog'lanmagan yoki kartalar bir nechta. Standart javobgar bor bo'lsa — NULL.
create or replace function app.kassa_shortage_why(p_snap jsonb) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when coalesce(p_snap ->> 'cashierUid', '') = '' then 'Kassa egasi (kun kassiri) aniqlanmagan'
              when coalesce(p_snap ->> 'countedBy', '') = '' then 'Eski hujjat: pulni kim sanagani yozilmagan'
              when p_snap ->> 'countedBy' <> p_snap ->> 'cashierUid' then 'Pulni kassa egasining o''zi sanamagan (kassir o''rniga sanalgan)'
              when o.names is not null then 'Shu kuni kassa egasidan boshqa xodim ham kassa orderini o''tkazgan yoki bekor qilgan: ' || o.names
              when app.kassa_shortage_default(p_snap) is null then 'Kassir hisobi xodim kartasiga bog''lanmagan (yoki bir nechta kartaga)' end
    from (select string_agg(coalesce(nullif(btrim(p_snap -> 'names' ->> u.x), ''), u.x), ', ' order by u.n) as names
            from jsonb_array_elements_text(case when jsonb_typeof(p_snap -> 'others') = 'array' then p_snap -> 'others' else '[]'::jsonb end)
                 with ordinality u(x, n)) o
$$;
revoke all on function app.kassa_shortage_why(jsonb) from public, anon, authenticated;

-- Hisobning kassada ko'rinadigan ismi (sec-4): bog'langan xodim kartasi ismi (HR yuritadi; asosiy havola — users.staffRefType / staffRefId,
--   bo'lmasa — teskari havola staff / teachers."userUid") → kartaga bog'lanmagan hisobda users.name (ism o'rnida email bo'lmasa — eski
--   ro'yxatdan o'tishda name = email) → uid. users.name ni foydalanuvchi o'zi o'zgartira oladi («Profil») — bog'langan hisobda u kassa
--   hujjatlariga chiqmaydi; bog'lanmaganlar nazorat ro'yxatida (kassa_checks → unlinkedUsers). Email HECH QACHON: kassa javoblari va
--   chop etishni 2-ro'yxat, jumladan buxgalter ham ko'radi (F1.21, D6); xodim ismi 2-ro'yxatga ochiq.
create or replace function app.kassa_user_label(p_name text, p_ref_type text, p_ref_id text, p_uid text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(case when coalesce(p_ref_id, '') <> '' then
                    case when p_ref_type = 'teacher' then (select nullif(btrim(t.name), '') from public.teachers t where t.id = p_ref_id)
                         else (select nullif(btrim(s.name), '') from public.staff s where s.id = p_ref_id) end end,
                  (select nullif(btrim(s.name), '') from public.staff s where coalesce(p_uid, '') <> '' and s."userUid" = p_uid order by s.id limit 1),
                  (select nullif(btrim(t.name), '') from public.teachers t where coalesce(p_uid, '') <> '' and t."userUid" = p_uid order by t.id limit 1),
                  nullif(case when p_name ~ '@' then '' else btrim(p_name) end, ''),
                  p_uid)
$$;
revoke all on function app.kassa_user_label(text, text, text, text) from public, anon, authenticated;

-- Foydalanuvchi ismlari {uid: ism} — ekran va chop etish uchun (faqat berilgan uid'lar); ism — app.kassa_user_label (email emas).
create or replace function app.kassa_names(p_uids text[]) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select jsonb_object_agg(u.id, app.kassa_user_label(u.name, u."staffRefType", u."staffRefId", u.id))
                     from public.users u where u.id = any (coalesce(p_uids, '{}'))), '{}'::jsonb)
$$;
revoke all on function app.kassa_names(text[]) from public, anon, authenticated;

-- ---------- Onlayn kassa (NKM) Z-hisoboti (F1.26, buxgalter ko'rigi M6) ----------
-- Kech (state-8) fiskal kirim orderining Z-hisobot kuni (g7v-1) — oflayn chek NKM ning qaysi smenasiga (qaysi kunning Z-hisobotiga) tushgan:
--   chek pul olingan paytda urilgan, Z esa kun yopilishidan oldin chiqariladi — demak, olingan paytdan KEYIN yopilgan birinchi kassa kuni
--   (olingan kun yoki undan keyingi, order kunidan oldingi). Kun yopilgandan keyin olingan pul cheki NKM ning keyingi smenasida; bunday kun
--   bo'lmasa (olingan kuni kassa kuni ochilmagan — masalan, yakshanba — yoki order kunigacha boshqa kun yopilmagan) — order kuni. Kech
--   bo'lmagan order — o'z kunida. Yopilish payti — cash_days."closedAt" (app.fin_now(): jonli bazada now(), sinovda — test soati, "capturedAt"
--   bilan solishtiriladi). Faqat oxirgi kassa kuni qayta ochiladi: kech order yozilgan (keyingi) kun bor ekan, undan oldingi kunlar (olingan
--   kun ham) qayta ochilib qayta yopilmaydi — ularning yopilish payti, demak orderning Z kuni o'zgarmaydi.
create or replace function app.kassa_z_day(p_desk text, p_day date, p_late boolean, p_captured timestamptz) returns date
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when not coalesce(p_late, false) or p_captured is null then p_day
              else coalesce((select min(x.day) from public.cash_days x
                              where x.desk = p_desk and x.day >= (p_captured at time zone 'Asia/Tashkent')::date and x.day < p_day
                                and x.status <> 'open' and x."closedAt" >= p_captured), p_day) end
$$;
revoke all on function app.kassa_z_day(text, date, boolean, timestamptz) from public, anon, authenticated;

-- Kun bo'yicha Z holati: kassir kun oxirida NKM Z-hisobotidagi SOTUV jamlarini kiritadi — naqd va bank kartasi (qaytarishlarsiz). Tizim solishtiradi:
--     naqd  ↔ shu kunning fiskal chekli kirim orderlari (KO-1, "fiscalNo" bor, bekor qilinmagan; fiskal cheksiz istisno — chekda yo'q);
--             «kech» order (state-8) — Z-hisobot kunida (app.kassa_z_day, g7v-1): oflayn chek pul olingandan keyin yopilgan birinchi kunning
--             Z-hisobotida (odatda — olingan kun), order esa keyingi ochiq kunga tushgan — ikki kunda teskari «farq» ko'rinmasin;
--     karta ↔ shu kunning terminal to'lovlari («💵 To‘lov» → Terminal; kassa kuni bo'yicha, app.fin_receipts bilan bir xil qoida).
--   Faktlar (Z raqami va summalar yoki «Z-hisobot yo'q» + sabab) kun hodisasi bo'lib yoziladi (cash_day_events, 'zreport'; faqat
--   qo'shiladi, oxirgisi amalda); kutilgan summalar va farq har safar hujjatlardan hisoblanadi (qayta ochilgan kunda ham to'g'ri).
--   Kiritilmagan yoki mos kelmagan Z kunni yopishga to'sqinlik qilmaydi: nazorat ro'yxatida ko'rinadi, kunni tekshirishda izoh
--   talab qilinadi. Sinov kassasida Z-hisobot yuritilmaydi (karta to'lovlari asosiy kassaga tegishli).
-- Tekshiruvni vaqtincha o'chirish (egasi, 2026-12-24; reliz 63). fin_org.extra.zOff —
--   o'chirilgan davrlar: [{from, to, at, day}] — from kuni kiradi, to kuni kirmaydi (null — hozir ham o'chiq), at / day — qachon
--   o'chirilgani. Faqat Direktor: fin_org_set({zCheck}); har o'zgarish audit jurnalida (fin_org «extra»). O'chirilgan kunda Z so'ralmaydi,
--   solishtirilmaydi va «mos» ham deyilmaydi (off: true); kun qayta yoqilgandan keyin ham shunday qoladi. Kiritilgan Z yozuvlari o'zgarmaydi.
--   O'chirishdan oldin tekshirilgan kun natijasi saqlanadi (p_verified < at).
create or replace function app.kassa_z_off(p_day date, p_verified timestamptz default null) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select exists (select 1 from public.fin_org o cross join lateral jsonb_array_elements(coalesce(o.extra -> 'zOff', '[]'::jsonb)) x
                  where o.id = 'main' and p_day >= (x ->> 'from')::date and (x ->> 'to' is null or p_day < (x ->> 'to')::date)
                    and (p_verified is null or p_verified >= (x ->> 'at')::timestamptz))
$$;
revoke all on function app.kassa_z_off(date, timestamptz) from public, anon, authenticated;

-- Hozirgi holat (sahifaga): on — tekshiruv yoqilgan; from — o'chirilgan bo'lsa, qaysi kundan.
create or replace function app.kassa_z_check() returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object('on', x is null, 'from', x ->> 'from')
    from (select (select e from public.fin_org o cross join lateral jsonb_array_elements(coalesce(o.extra -> 'zOff', '[]'::jsonb)) e
                   where o.id = 'main' and e ->> 'to' is null limit 1) as x) q
$$;
revoke all on function app.kassa_z_check() from public, anon, authenticated;

-- Yangi davrlar ro'yxati (fin_org_set yozadi). O'chirish — hali tekshirilmagan eng eski kundan (yo'q bo'lsa — bugundan). Yoqish — bugundan;
--   bugungi kun allaqachon yopilgan bo'lsa — ertadan (kassir yopgan kunga orqaga qarab talab qo'yilmaydi). O'chirilgan kunning o'zida
--   qayta yoqilsa — davr olib tashlanadi (adashib bosilgan bo'lsa iz faqat audit jurnalida qoladi). Holat o'zgarmasa — ro'yxat o'zgarmaydi.
create or replace function app.kassa_z_switch(p_list jsonb, p_on boolean) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_list jsonb := coalesce(p_list, '[]'::jsonb); v_last jsonb; v_off boolean; v_today date := app.fin_today(); v_from date;
begin
  v_last := v_list -> -1;
  v_off := v_last is not null and v_last ->> 'to' is null;
  if p_on <> v_off then return v_list; end if;
  if not p_on then
    select least(min(d.day), v_today) into v_from from public.cash_days d join public.cash_desks k on k.id = d.desk
     where d.status <> 'verified' and not coalesce(k."isTest", false);
    return v_list || jsonb_build_array(jsonb_build_object('from', coalesce(v_from, v_today), 'to', null, 'at', now(), 'day', v_today));
  end if;
  if (v_last ->> 'day')::date = v_today then return v_list - (jsonb_array_length(v_list) - 1); end if;
  return jsonb_set(v_list, array[(jsonb_array_length(v_list) - 1)::text, 'to'], to_jsonb(
    v_today + case when exists (select 1 from public.cash_days d join public.cash_desks k on k.id = d.desk
                                 where d.day = v_today and d.status <> 'open' and not coalesce(k."isTest", false)) then 1 else 0 end));
end $$;
revoke all on function app.kassa_z_switch(jsonb, boolean) from public, anon, authenticated;

create or replace function app.kassa_z_state(p_day_id text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_d public.cash_days%rowtype; v_e public.cash_day_events%rowtype; v_cash numeric; v_ncash int; v_card numeric; v_ncard int;
  v_rec boolean; v_miss boolean; v_need boolean; v_zc numeric; v_zk numeric; v_dc numeric; v_dk numeric;
begin
  select * into v_d from public.cash_days d where d.id = p_day_id;
  if not found then return null; end if;
  if coalesce((select k."isTest" from public.cash_desks k where k.id = v_d.desk), false) then return jsonb_build_object('applies', false); end if;
  -- tekshiruv vaqtincha o'chirilgan kun (reliz 63): faqat kiritilgan faktlar — kutilgan summa, farq va «mos» yo'q
  if app.kassa_z_off(v_d.day, case when v_d.status = 'verified' then v_d."verifiedAt" end) then
    select * into v_e from public.cash_day_events e where e."dayId" = v_d.id and e.kind = 'zreport' order by e.at desc, e.id desc limit 1;
    v_rec := v_e.id is not null;
    v_miss := v_rec and coalesce((v_e.data ->> 'missing')::boolean, false);
    return jsonb_build_object('applies', false, 'off', true, 'needed', false, 'recorded', v_rec, 'missing', v_miss, 'no', v_e.data ->> 'no',
      'reason', v_e.reason, 'cash', case when not v_miss then (v_e.data ->> 'cash')::numeric end,
      'card', case when not v_miss then (v_e.data ->> 'card')::numeric end, 'byUid', v_e."byUid", 'at', v_e.at);
  end if;
  -- kech orderning Z kuni olingan kundan oldin emas (arzon filtr: olingan kun ≤ shu kun ≤ order kuni)
  select coalesce(sum(c.amount), 0), count(*) into v_cash, v_ncash from public.cash_docs c
   where c.desk = v_d.desk and c.form = 'KO1' and c.status = 'posted' and c."fiscalNo" is not null and c."businessDay" >= v_d.day
     and ((c."dayId" = v_d.id and not c.late)
          or (c.late and (c."capturedAt" is null or (c."capturedAt" at time zone 'Asia/Tashkent')::date <= v_d.day)
              and app.kassa_z_day(c.desk, c."businessDay", true, c."capturedAt") = v_d.day));
  -- terminal to'lovlari (app.fin_receipts bilan bir xil: kassa kuni = pay_rday — F3.1, yakunlangan payt; avval arzon filtr — usul va
  --   tushgan vaqt oralig'i)
  select coalesce(sum(p.amount), 0), count(*) into v_card, v_ncard from public.payments p
   where p.provider = 'terminal' and coalesce(p.raw ->> 'backfill', '') <> 'true'   -- eski sanali tushum (old-pay.sql) — Z ga kirmaydi
     and coalesce(p."receivedAt", p."createdAt") >= (v_d.day::timestamp at time zone 'Asia/Tashkent')
     and coalesce(p."receivedAt", p."createdAt") <  ((v_d.day + 32)::timestamp at time zone 'Asia/Tashkent')
     and app.pay_was_receipt(p.id, p.status, p.provider, p.amount, p."reversedAt")
     and app.pay_rday(p."createdAt", p."receivedAt", p.raw) = v_d.day;
  select * into v_e from public.cash_day_events e where e."dayId" = v_d.id and e.kind = 'zreport' order by e.at desc, e.id desc limit 1;
  v_rec := v_e.id is not null;
  v_miss := v_rec and coalesce((v_e.data ->> 'missing')::boolean, false);
  v_need := v_cash > 0 or v_card > 0;
  if v_rec and not v_miss then
    v_zc := (v_e.data ->> 'cash')::numeric; v_zk := (v_e.data ->> 'card')::numeric;
    v_dc := v_zc - v_cash; v_dk := v_zk - v_card;
  end if;
  return jsonb_build_object('applies', true, 'needed', v_need, 'recorded', v_rec, 'missing', v_miss,
    'no', v_e.data ->> 'no', 'reason', v_e.reason, 'cash', v_zc, 'card', v_zk, 'byUid', v_e."byUid", 'at', v_e.at,
    'expCash', v_cash, 'nCash', v_ncash, 'expCard', v_card, 'nCard', v_ncard, 'diffCash', v_dc, 'diffCard', v_dk,
    -- mos: kiritilgan Z tizim bilan teng; yoki Z kerak emas edi (shu kuni fiskal kirim va terminal to'lovi yo'q)
    'ok', case when v_rec and not v_miss then v_dc = 0 and v_dk = 0 else not v_need end);
end $$;
revoke all on function app.kassa_z_state(text) from public, anon, authenticated;

-- Z-hisobot faktini yozish (ichki; chaqiruvchi kassa bayrog'ini yoqqan). p_z: {no, cash, card[, note]} yoki {missing: true, reason}.
--   Oxirgi yozuv bilan aynan bir xil bo'lsa — qayta yozilmaydi (false qaytadi).
--   p_after — kun yopilgandan keyin kiritilgan / tuzatilgan (kassa_day_z): hodisada "afterClose" belgisi (crit-4) — nazorat ro'yxati
--   («Z-hisobot kun yopilgandan keyin o'zgartirilgan») shundan; faktlar bir xil bo'lsa — belgisiz yozuv bilan ham takror hisoblanadi.
drop function if exists app.kassa_z_put(text, jsonb, text);
create or replace function app.kassa_z_put(p_day_id text, p_z jsonb, p_uid text, p_after boolean default false) returns boolean
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_d public.cash_days%rowtype; v_no text; v_cash numeric; v_card numeric; v_miss boolean; v_reason text; v_data jsonb;
  v_last public.cash_day_events%rowtype;
begin
  if p_z is null or jsonb_typeof(p_z) <> 'object' then
    raise exception 'Z-hisobot ma''lumoti noto''g''ri' using errcode = '22023', hint = 'kassa:z';
  end if;
  select * into v_d from public.cash_days d where d.id = p_day_id;
  if not found then raise exception 'Kassa kuni topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if coalesce((select k."isTest" from public.cash_desks k where k.id = v_d.desk), false) then
    raise exception 'Sinov kassasida Z-hisobot yuritilmaydi' using errcode = '22023', hint = 'kassa:z';
  end if;
  v_miss := app.kassa_bool(p_z, 'missing');
  v_reason := left(btrim(coalesce(p_z ->> case when v_miss then 'reason' else 'note' end, '')), 300);
  if v_miss then
    if length(v_reason) < 5 then
      raise exception 'Z-hisobot yo''qligi sababini yozing (kamida 5 belgi)' using errcode = '22023', hint = 'kassa:z';
    end if;
    v_data := jsonb_build_object('missing', true);
  else
    v_no := btrim(coalesce(p_z ->> 'no', ''));
    if v_no !~ '^[0-9A-Za-z/-]{1,20}$' then
      raise exception 'Z-hisobot raqamini kiriting (kassa apparati chiqargan hisobotdagi №)' using errcode = '22023', hint = 'kassa:z';
    end if;
    v_cash := app.kassa_amount0(p_z -> 'cash', 'Z-hisobot: naqd');
    v_card := app.kassa_amount0(p_z -> 'card', 'Z-hisobot: bank kartasi');
    if v_cash is null or v_card is null then
      raise exception 'Z-hisobotdagi naqd va bank kartasi summalarini kiriting (bo''lmasa — 0)' using errcode = '22023', hint = 'kassa:z';
    end if;
    v_data := jsonb_build_object('missing', false, 'no', v_no, 'cash', v_cash, 'card', v_card);
  end if;
  select * into v_last from public.cash_day_events e where e."dayId" = v_d.id and e.kind = 'zreport' order by e.at desc, e.id desc limit 1;
  if v_last.id is not null and (v_last.data - 'afterClose') = v_data and coalesce(v_last.reason, '') = v_reason then return false; end if;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", at, reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_d.id, v_d.desk, v_d.day, 'zreport', p_uid, clock_timestamp(), nullif(v_reason, ''),
            v_data || case when coalesce(p_after, false) then jsonb_build_object('afterClose', true) else '{}'::jsonb end);
  return true;
end $$;
revoke all on function app.kassa_z_put(text, jsonb, text, boolean) from public, anon, authenticated;

-- Kun (javob uchun): ochiq kunda jamlar hujjatlardan hisoblanadi.
create or replace function app.kassa_day_json(p_day_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select to_jsonb(d) || jsonb_build_object(
           'receiptsLive', coalesce((select sum(c.amount) from public.cash_docs c where c."dayId" = d.id and c.status = 'posted' and c.form = 'KO1'), 0),
           'payoutsLive',  coalesce((select sum(c.amount) from public.cash_docs c where c."dayId" = d.id and c.status = 'posted' and c.form = 'KO2'), 0),
           'balance', app.kassa_day_balance(d.id),
           'docs', (select count(*) from public.cash_docs c where c."dayId" = d.id and c.status in ('posted', 'void')),
           'voids', (select count(*) from public.cash_docs c where c."dayId" = d.id and c.status = 'void'),
           -- kassa kitobi varag'i necha marta chop etishga yuborilgan: hozirgi holati (prints) va qayta ochilishdan oldingisi (printsOld)
           -- acc-6: smena topshirishda topilgan farqlar (qabul qilingan topshirishlar sanashidan, cash_counts — yagona manba): jami va
           --   har biri (vaqt tartibida, 0 lari tashlanadi). Yopish farqi — "diff"; kun farqi ko'rsatkichlari ikkalasidan
           'handoverDiff', coalesce((select sum(n.diff) from public.cash_counts n where n."dayId" = d.id and n.kind = 'handover'), 0),
           'handoverDiffs', coalesce((select jsonb_agg(n.diff order by n.at, n.id) from public.cash_counts n where n."dayId" = d.id and n.kind = 'handover' and n.diff <> 0), '[]'::jsonb),
           -- F2.8 (INV-16): kun oylik / yillik komissiya inventarizatsiyasi bilan yopilgan bo'lsa — 'monthly' / 'yearly' (oxirgi yopish sanashi
           --   bo'yicha: qayta ochilib oddiy yopilgan kunda — yo'q; ochiq kunda — yo'q)
           'invKind', case when d.status <> 'open'
                           then (select case when n.kind in ('monthly', 'yearly') then n.kind end from public.cash_counts n
                                  where n."dayId" = d.id and n.kind in ('close', 'monthly', 'yearly') order by n.at desc, n.id desc limit 1) end,
           -- g6v-2: smena topshirishda sanalgan orderlar — qabul qilingan topshirishlar yozilgan paytdagi eng katta KO-1 / KO-2 raqamlari
           --   (shu raqamgacha orderni kassir bekor qilmaydi — kassa-docs.sql: kassa_doc_void; sahifa «Bekor» tugmasini ko'rsatmaydi)
           'countedKo1', (select max(h."lastKo1") from public.cash_handovers h where h."dayId" = d.id and h.status = 'accepted'),
           'countedKo2', (select max(h."lastKo2") from public.cash_handovers h where h."dayId" = d.id and h.status = 'accepted'),
           -- state-2, crit-3: e'lon qilingan, hali bog'lanmagan yozuvlar (qurilma navbati — kech kirim orderi hali kelmagan; «Q» blankalari) —
           --   kunni tekshirishda izoh majburiy, kassani to'xtatish oynasi ham shundan
           'pendingOpen', app.kassa_day_pending(d.id),
           'prints', (select count(*) from public.cash_prints x where x."dayId" = d.id and x.kind = 'book' and x.version = d."reopenCount"),
           'printsOld', (select count(*) from public.cash_prints x where x."dayId" = d.id and x.kind = 'book' and x.version < d."reopenCount"),
           -- g9: hozirgi holatining asl nusxasi chiqarilganlari (asl va «qayta asl»; asl nusxani faqat kassa operatori yoki Direktor chiqaradi)
           'printsOrig', (select count(*) from public.cash_prints x where x."dayId" = d.id and x.kind = 'book' and x.version = d."reopenCount" and coalesce(x."byOp", x.mode <> 'copy')),
           -- onlayn kassa Z-hisoboti: ochiq kunda faqat kiritilgan faktlar va «kerakmi» (kutilgan summalar — yopilgach; kassir
           --   Z dagi raqamni yozadi, tizimnikini emas)
           'z', case when d.status = 'open'
                     then app.kassa_z_state(d.id) - 'expCash' - 'nCash' - 'expCard' - 'nCard' - 'diffCash' - 'diffCard' - 'ok'
                     else app.kassa_z_state(d.id) end)
    from public.cash_days d where d.id = p_day_id
$$;
revoke all on function app.kassa_day_json(text) from public, anon, authenticated;

-- Qayta ishga tushirish farqi (ishga-tushirish §9): kuni (p_after, p_to] oralig'idagi o'tkazilgan qayta ishga tushirish dalolatnomalarining
--   (nc_opening, "sourceSnapshot".kind = 'restart') kassa qoldig'iga ta'siri: Dt 5010 — «+», Kt 5010 — «−». Farq 0 bo'lsa dalolatnoma yo'q.
create or replace function app.kassa_restart_adj(p_desk text, p_after date, p_to date) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(case when l.debit = '5010' then l.amount else -l.amount end), 0)
    from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id and l.cash
   where c.desk = p_desk and c.op = 'nc_opening' and c.status = 'posted' and c."sourceSnapshot" ->> 'kind' = 'restart'
     and c."businessDay" > p_after and c."businessDay" <= p_to
$$;
revoke all on function app.kassa_restart_adj(text, date, date) from public, anon, authenticated;

-- Kassadagi hisob qoldig'i (hozir): ochiq kun bo'lsa — uning qoldig'i; bo'lmasa — tayyorlangan qayta ishga tushirishning sanalgan summasi,
--   oxirgi yopilgan kun oxiri yoki boshlang'ich qoldiq (hech biri yo'q — NULL). «Kassa» kartasi, nazorat ro'yxati, Telegram bloki va davr
--   surati — bitta qoida.
create or replace function app.kassa_desk_balance(p_desk text) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select app.kassa_day_balance(d.id) from public.cash_days d where d.desk = k.id and d.status = 'open'),
                  case when k."restartDay" > (select max(d.day) from public.cash_days d where d.desk = k.id) then k."restartAmount" end,
                  (select d.closing from public.cash_days d where d.desk = k.id and d.status <> 'open' order by d.day desc limit 1),
                  k."openingAmount")
    from public.cash_desks k where k.id = p_desk
$$;
revoke all on function app.kassa_desk_balance(text) from public, anon, authenticated;

-- Kassa ishlagan va ishlamagan davrlar (ishga-tushirish §4, §9; g4v-1, g4v-4) — bitta manba (naqd yozuv himoyasi, naqd o'quv to'lovi,
--   moslik, nazorat ro'yxati, «Kassa» sahifasi):
--   «first» — birinchi ishga tushgan kun: kassa hech to'xtatilmagan bo'lsa — hozirgi «ishga tushadigan kun» (bo'sh yoki kelmagan —
--     kassa hali ishga tushmagan); to'xtatilgan bo'lsa — birinchi to'xtatishda amalda bo'lgan sana (hodisa jurnalidan; topilmasa —
--     birinchi kassa kuni). g8 (g4b qoldig'i): kassa hujjati ishga tushadigan kundan OLDINGI kunga ham tushishi mumkin — boshlang'ich
--     qoldiqdagi «Birinchi kassa kuni» undan oldin bo'lsa (kassa_receipt / kassa_doc_pay ishga tushishni tekshirmaydi, kun birinchi
--     hujjat bilan ochiladi: kassa-docs.sql app.kassa_resolve_day), shuning uchun ishga tushish sanasi bor bo'lsa «first» — u va birinchi
--     kassa kunining ertarog'i: bu kunlar ham kassa kitobida (qoldiq zanjiri boshlang'ich qoldiqdan), kassa hujjatisiz naqd yozuv
--     ularga tushmasin va moslik ularni ham tekshirsin. Ishga tushish sanasi hech qo'yilmagan (sinov) — bo'sh, avvalgidek;
--   «gaps» — to'xtatilgan davrlar [{after, before}]: oxirgi kassa kunidan (after) KEYIN va qayta ishga tushirish kunidan (before)
--     OLDIN (qayta sanalgan bo'lsa — oxirgi sanash kuni); kassa hozir to'xtatilgan va qayta ishga tushirish hali tayyorlanmagan
--     bo'lsa — oxirgi kassa kunidan keyingi kunlar («paused», «last»);
--   «hold» — kassa ushlab turilgan: to'xtatilgan yoki qayta ishga tushirish kunini kutmoqda (kassa kunlari bor, kassa hozir ishlamaydi).
create or replace function app.kassa_periods(p_desk text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object(
           'first', least(case when s.stopped then coalesce(s.pause_from, k."startDay") else o."kassaGoLive" end,
                          case when s.stopped or o."kassaGoLive" is not null then s.first_day end),
           'last', s.last_day,
           'paused', k."pausedAt" is not null,
           'hold', not k."isTest" and s.last_day is not null
                   and (k."pausedAt" is not null or (k."restartDay" > s.last_day and (o."kassaGoLive" is null or o."kassaGoLive" > app.fin_today()))),
           'gaps', s.gaps)
    from public.cash_desks k
    left join public.fin_org o on o.id = 'main'
   cross join lateral (
     select (select max(d.day) from public.cash_days d where d.desk = k.id) as last_day,
            (select min(d.day) from public.cash_days d where d.desk = k.id) as first_day,
            (select (e.data ->> 'from')::date from public.cash_day_events e
              where e.desk = k.id and e.kind = 'golive' and e.data ->> 'pause' = 'true' and e.data ->> 'from' is not null
              order by e.at, e.id limit 1) as pause_from,
            k."pausedAt" is not null
              or exists (select 1 from public.cash_day_events e
                          where e.desk = k.id and ((e.kind = 'golive' and e.data ->> 'pause' = 'true') or (e.kind = 'opening' and e.data ->> 'restart' = 'true'))) as stopped,
            coalesce((select jsonb_agg(jsonb_build_object('after', g.prev_day, 'before', g.day) order by g.prev_day)
                        from (select distinct on (e.data ->> 'prevDay') (e.data ->> 'prevDay')::date as prev_day, e.day
                                from public.cash_day_events e
                               where e.desk = k.id and e.kind = 'opening' and e.data ->> 'restart' = 'true'
                               order by e.data ->> 'prevDay', e.at desc, e.id desc) g), '[]'::jsonb) as gaps) s
   where k.id = p_desk
$$;
revoke all on function app.kassa_periods(text) from public, anon, authenticated;

-- Kassa ishlamagan kunmi (g4v-1): birinchi ishga tushgan kundan OLDIN yoki to'xtatilgan davr ICHIDA (oxirgi kassa kunidan keyin,
--   qayta ishga tushirish kunidan oldin; hozir to'xtatilgan kassada — oxirgi kassa kunidan keyin). Faqat shunday kunning naqd puli
--   kassa hujjatisiz yoziladi (u komissiya sanashiga kirgan; kim — kassa-pay.sql, kassa-links.sql). Kassa ishlagan davr kuni
--   (oxirgi kassa kuni ham) — yo'q: u kunning naqd harakati faqat kassa hujjati bilan.
create or replace function app.kassa_pre_day(p_desk text, p_day date) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(p_day is not null
                  and ((x.j ->> 'first') is null or p_day < (x.j ->> 'first')::date
                       or exists (select 1 from jsonb_array_elements(x.j -> 'gaps') g
                                   where p_day > (g ->> 'after')::date and p_day < (g ->> 'before')::date)
                       or ((x.j ->> 'paused')::boolean and p_day > (x.j ->> 'last')::date)), false)
    from (select app.kassa_periods(p_desk) as j) x
$$;
revoke all on function app.kassa_pre_day(text, date) from public, anon, authenticated;

-- ---------- Boshlang'ich qoldiq (CT-02): FAQAT Direktor, kassa ishga tushguncha ----------
--   p: desk, amount (0 mumkin), startDay ('YYYY-MM-DD' — birinchi kassa kuni), note, commission [{title, name}]
--   QAYTA ISHGA TUSHIRISH (ishga-tushirish §9; ui-5): to'xtatilgan kassada (yoki tayyorlangan, hali boshlanmagan qayta ishga
--   tushirishni o'sha kun bilan qayta sanashda) — amount: komissiya sanagan summa, startDay: qayta ishga tushirish kuni (oxirgi kassa
--   kunidan keyin, bugundan oldin emas). Sanalgan summa bilan oxirgi kun oxiri farqi — texnik dalolatnoma («Д-», OP-23; ortiqcha —
--   Dt 5010 Kt 0000, kam — Dt 0000 Kt 5010; asos «Qayta ishga tushirish: sanash dalolatnomasi»): to'xtatilgan davrda kassa hujjatisiz
--   yozilgan naqd harakat (nazorat ro'yxati, «Kassani to'xtatish va qayta ishga tushirish» — buxgalter solishtiradi). Kassir zimmasiga
--   kamomad / ortiqcha yozilmaydi. Qayta ochilgan birinchi kun boshi — sanalgan summa; kassa ishga tushadigan kun (fin_org_set) shu
--   sanaga qo'yilgach qayta ishlaydi. Kassa keyin yana to'xtatilsa — navbatdagi qayta ishga tushirish xuddi shunday (har biri o'z
--   dalolatnomasi bilan). Qayta ishga tushirish kuni va undan keyingi sana bilan kassa hujjatisiz naqd yozuv bo'lmasin (kassa:restart_gap):
--   u yangi kassa davrida «hujjatisiz naqd harakat» bo'lib qolardi (fin_org_set ham qabul qilmaydi — kassa:live_gap). Sanashdan KEYIN
--   to'xtatilgan davr sanasi bilan kassa hujjatisiz naqd yozuv kiritilsa — u sanashga kirmagan: ishga tushadigan kun qo'yilmaydi va birinchi
--   qayta ochilgan kun ochilmaydi (kassa:restart_recount), komissiya qayta sanaydi (shu kun bilan qayta kiritish avvalgisini bekor qiladi).
create or replace function public.kassa_opening_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text; v_amount numeric; v_start date; v_k public.cash_desks%rowtype; v_doc_id text;
  v_comm jsonb; v_note text; v_last public.cash_days%rowtype; v_delta numeric; v_gap jsonb; v_pfrom timestamptz;
begin
  if not app.is_admin() then raise exception 'Ruxsat yo''q: boshlang''ich qoldiqni faqat Direktor kiritadi' using errcode = '42501'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Ma''lumot yuborilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  v_desk := coalesce(nullif(btrim(coalesce(p ->> 'desk', '')), ''), 'main');
  v_amount := app.kassa_amount0(p -> 'amount', 'Boshlang''ich qoldiq');
  if v_amount is null then raise exception 'Boshlang''ich qoldiq kiritilmagan' using errcode = '22023', hint = 'kassa:amount'; end if;
  begin
    if coalesce(p ->> 'startDay', '') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'x'; end if;
    v_start := (p ->> 'startDay')::date;
  exception when others then raise exception 'Birinchi kassa kuni (sana) noto''g''ri' using errcode = '22023', hint = 'kassa:bad_input'; end;
  if v_start > app.fin_today() + 366 or v_start < app.fin_today() - 366 then
    raise exception 'Birinchi kassa kuni juda uzoq sana' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  v_comm := app.kassa_commission(p -> 'commission');
  v_note := left(btrim(coalesce(p ->> 'note', '')), 500);

  -- Qulf tartibi (kassa.sql, QULF TARTIBI): sozlama qatori FOR SHARE — kassa qulfi (L4) va kassa qatoridan OLDIN. «Ishga tushadigan kun»
  --   shu payt o'zgarayotgan bo'lsa (fin_org_set FOR UPDATE → app.kassa_golive_guard kassa qatorini yangilaydi) — u tugaguncha kutiladi;
  --   aksincha (kassa qatori ushlangan holda sozlama qatorini kutish) o'zaro qulflanish (deadlock) bo'lardi.
  perform 1 from public.fin_org o where o.id = 'main' for share;
  perform app.kassa_lock_desk(v_desk);
  select * into v_k from public.cash_desks k where k.id = v_desk and k.active for update;
  if not found then raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:bad_desk'; end if;
  select * into v_last from public.cash_days d where d.desk = v_desk order by d.day desc limit 1;
  if v_last.id is not null then
    -- tayyorlangan qayta ishga tushirish va ishga tushadigan kun allaqachon shu sanada: boshqa kun — avval sanani bo'shatish (kassa yana
    --   to'xtatiladi), keyin yangi kun bilan qayta sanash
    if not v_k."isTest" and v_k."pausedAt" is null and v_k."restartDay" > v_last.day and v_start <> v_k."restartDay" then
      raise exception 'Qayta ishga tushirish % ga tayyorlangan va ishga tushadigan kun shu sanaga qo''yilgan: boshqa kun bilan qayta sanash uchun avval «⚙ Sozlamalar»da ishga tushadigan kunni bo''shating (kassa yana to''xtatiladi), keyin qoldiqni yangi kun bilan kiriting',
        to_char(v_k."restartDay", 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:restart_pending';
    end if;
    if v_k."isTest" or not (v_k."pausedAt" is not null or coalesce(v_k."restartDay" > v_last.day and v_start = v_k."restartDay", false)) then
      raise exception 'Kassa ishga tushgan — boshlang''ich qoldiq endi o''zgarmaydi' using errcode = '42501', hint = 'kassa:started';
    end if;
    if v_last.status = 'open' then   -- (to'xtatishda ochiq kun bo'lmaydi — himoya)
      raise exception 'Avval % kassa kunini sanab yoping', to_char(v_last.day, 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:prev_open';
    end if;
    if v_start <= v_last.day or v_start < app.fin_today() then
      raise exception 'Qayta ishga tushirish kuni oxirgi kassa kunidan (%) keyin va bugundan oldin bo''lmasin', to_char(v_last.day, 'DD.MM.YYYY')
        using errcode = '22023', hint = 'kassa:bad_input';
    end if;
  end if;
  if not v_k."isTest" then   -- yopilgan davrga kassa kuni qo'yilmaydi (fin-period.sql); sozlama qatori boshida FOR SHARE bilan olingan
    perform app.fin_lock_check(v_start, case when v_last.id is null then 'Birinchi kassa kuni' else 'Qayta ishga tushirish kuni' end);
  end if;
  if v_last.id is not null then   -- qayta ishga tushirish (sinov kassasida — yo'q, yuqorida rad)
    -- to'xtatilgan davrdagi kassa hujjatisiz naqd yozuvlar qayta ishga tushirish kunidan OLDINGI sanali bo'lsin
    v_gap := app.kassa_cash_rows(v_start, v_start + 366, null);
    if (v_gap ->> 'n')::int > 0 then
      raise exception 'Qayta ishga tushirish kuni (%) yoki undan keyingi sana bilan kassa hujjatisiz naqd yozuvlar bor (% ta) — ular to''xtatilgan davrga tegishli: qayta ishga tushirish kunini ulardan keyingi kunga qo''ying (sana xato bo''lsa — yozuvni tuzating)',
        to_char(v_start, 'DD.MM.YYYY'), v_gap ->> 'n' using errcode = 'P0001', hint = 'kassa:restart_gap';
    end if;
    -- to'xtatilgan davr boshi (nazorat ro'yxati: shu paytdan qayta ishga tushirish kunigacha kiritilgan yozuvlar, sanasidan qat'i nazar):
    --   kassa hozir to'xtatilgan bo'lsa — "pausedAt"; tayyorlangan qayta ishga tushirishni qayta sanashda — avvalgi sanashdagisi (eng erta)
    v_pfrom := least(v_k."pausedAt",
                     (select (e.data ->> 'pausedFrom')::timestamptz from public.cash_day_events e
                       where e.desk = v_desk and e.kind = 'opening' and e.data ->> 'restart' = 'true' and v_k."restartDay" > v_last.day
                         and e.day = v_k."restartDay" order by e.at desc, e.id desc limit 1));
  end if;
  perform app.kassa_step_check(v_amount, 'Sanalgan qoldiq');   -- reliz 71
  perform app.kassa_flag(true);
  if v_last.id is not null then   -- qayta ishga tushirish
    v_delta := v_amount - v_last.closing;
    -- Avval kiritilgan (hali boshlanmagan) qayta ishga tushirish dalolatnomasi bo'lsa — bekor qilinadi (raqami saqlanadi).
    if v_k."restartDocId" is not null and v_k."restartDay" > v_last.day then
      update public.cash_docs set status = 'void', "voidedBy" = v_uid, "voidedAt" = now(), "voidReason" = 'Qayta ishga tushirish qoldig''i qayta kiritildi'
       where id = v_k."restartDocId" and status = 'posted';
    end if;
    if v_delta <> 0 then
      select b.o_id into v_doc_id from app.kassa_doc_build(jsonb_build_object(
          'desk', v_desk, 'op', 'nc_opening', 'amount', abs(v_delta), 'clientRef', 'opening_' || replace(gen_random_uuid()::text, '-', ''),
          'partyName', 'Qayta ishga tushirish', 'basis', 'Qayta ishga tushirish: sanash dalolatnomasi', 'note', v_note,
          'sourceSnapshot', jsonb_build_object('kind', 'restart', 'prevDay', v_last.day, 'prevClosing', v_last.closing, 'counted', v_amount,
                                               'startDay', v_start, 'pausedAt', v_k."pausedAt"),
          'lines', jsonb_build_array(jsonb_build_object('debit', case when v_delta > 0 then '5010' else '0000' end,
                                                        'credit', case when v_delta > 0 then '0000' else '5010' end, 'amount', abs(v_delta), 'articleId', 'OP-23'))),
        'ACT', v_uid, true) b;
      perform app.kassa_act_post(v_doc_id, v_uid, v_start);
    end if;
    -- "restartAt" — sanash payti, pul yozuvlari "createdAt" bilan bir soatda (app.fin_now): undan keyin kiritilgan kassa hujjatisiz naqd
    --   yozuv sanashga kirmagan — birinchi qayta ochilgan kun qayta sanashsiz ochilmaydi (g4v-2: kassa-links.sql app.kassa_restart_stale)
    update public.cash_desks set "restartDay" = v_start, "restartAmount" = v_amount, "restartDocId" = v_doc_id, "restartBy" = v_uid, "restartAt" = app.fin_now()
     where id = v_desk;
    insert into public.cash_counts (id, desk, day, kind, expected, counted, diff, "diffDocId", commission, note, "byUid", at)
      values ('cc_' || replace(gen_random_uuid()::text, '-', ''), v_desk, v_start, 'opening', v_last.closing, v_amount, v_delta, v_doc_id, v_comm, v_note, v_uid, clock_timestamp());
    insert into public.cash_day_events (id, desk, day, kind, "byUid", at, reason, data)   -- at — qayta sanash bir tranzaksiyada ham tartibli
      values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_desk, v_start, 'opening', v_uid, clock_timestamp(), v_note,
              jsonb_build_object('amount', v_amount, 'docId', v_doc_id, 'restart', true, 'prevDay', v_last.day, 'prevClosing', v_last.closing, 'delta', v_delta,
                                 'pausedFrom', v_pfrom));
    perform app.kassa_flag(false);
    return jsonb_build_object('ok', true, 'restart', true, 'delta', v_delta, 'doc', case when v_doc_id is not null then app.kassa_doc_json(v_doc_id) end,
                              'desk', (select to_jsonb(k) from public.cash_desks k where k.id = v_desk));
  end if;
  -- Avval kiritilgan dalolatnoma bo'lsa — bekor qilinadi (raqami saqlanadi), yangisi yoziladi.
  if v_k."openingDocId" is not null then
    update public.cash_docs set status = 'void', "voidedBy" = v_uid, "voidedAt" = now(), "voidReason" = 'Boshlang''ich qoldiq qayta kiritildi'
     where id = v_k."openingDocId" and status = 'posted';
  end if;
  if v_amount > 0 then
    select b.o_id into v_doc_id from app.kassa_doc_build(jsonb_build_object(
        'desk', v_desk, 'op', 'nc_opening', 'amount', v_amount, 'clientRef', 'opening_' || replace(gen_random_uuid()::text, '-', ''),
        'partyName', 'Boshlang''ich qoldiq', 'basis', 'Kassani sanash dalolatnomasi (boshlang''ich qoldiq)', 'note', v_note,
        'lines', jsonb_build_array(jsonb_build_object('debit', '5010', 'credit', '0000', 'amount', v_amount, 'articleId', 'OP-23'))),
      'ACT', v_uid, true) b;
    perform app.kassa_act_post(v_doc_id, v_uid, v_start);
  end if;
  update public.cash_desks set "startDay" = v_start, "openingAmount" = v_amount, "openingDocId" = v_doc_id, "openingBy" = v_uid, "openingAt" = now()
   where id = v_desk;
  insert into public.cash_counts (id, desk, day, kind, expected, counted, diff, "diffDocId", commission, note, "byUid")
    values ('cc_' || replace(gen_random_uuid()::text, '-', ''), v_desk, v_start, 'opening', v_amount, v_amount, 0, v_doc_id, v_comm, v_note, v_uid);
  insert into public.cash_day_events (id, desk, day, kind, "byUid", reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_desk, v_start, 'opening', v_uid, v_note, jsonb_build_object('amount', v_amount, 'docId', v_doc_id));
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'desk', (select to_jsonb(k) from public.cash_desks k where k.id = v_desk));
end $$;
revoke all on function public.kassa_opening_set(jsonb) from public, anon;
grant execute on function public.kassa_opening_set(jsonb) to authenticated;

-- ---------- «Kassa ishga tushadigan kun» o'zgarishi: to'xtatish va qayta ishga tushirish (ishga-tushirish §9; ui-5) ----------
--   fin_org_set (fin-core.sql) sana o'zgarganda DINAMIK chaqiradi — sozlama qatori FOR UPDATE bilan ushlangan holda. Natija — saqlanadigan sana.
--   * TO'XTATISH — kelgan sana bo'shatilsa yoki keyinga surilsa, kassada kunlar bo'lsa: kassa qulfi (L4) bo'sh bo'lishi (shu payt hujjat
--     yozilmayotgan), qabul qilinmagan smena topshirish (state-6, kassa:rollback_handover), ochiq kassa kuni, qurilma navbatidagi hali
--     o'tkazilmagan (kech kirim orderi hali kelmagan — state-2) yozuvlar yoki hali kiritilmagan «Q» blankalari (crit-3) bilan yopilgan
--     oxirgi kun (g4b-v1: ishga-tushirish §9 (1)
--     — navbat avval yuborilsin) va pul berilmagan so'rovlar (tasdiq kutayotgan / tasdiqlangan) bo'lmasligi shart — aks holda rad,
--     alohida hint bilan. Kassa to'xtatiladi ("pausedAt"): yangi kassa kuni ochilmaydi, naqd pul kassa hujjatisiz yoziladi. Saqlanadigan sana —
--     bo'sh (kiritilgan keyingi sana — rejalashtirilgan kun sifatida hodisada qoladi): qayta ishga tushirish faqat yangi komissiya sanashi bilan.
--   * TO'XTATILGAN kassada sana faqat tayyorlangan qayta ishga tushirish kuniga ("restartDay", kassa_opening_set) qo'yiladi — kassa
--     shundan qayta ishlaydi; tayyorlangan, hali boshlanmagan qayta ishga tushirishda sana bo'shatilsa — kassa yana to'xtatiladi
--     (g11, sql-1: TO'XTATISHdagi qulf va shartlar bilan — pul berilmagan so'rov qolmasin; kun shu payt ochilayotgan bo'lsa — kassa:busy).
--     Sanashdan keyin to'xtatilgan davr sanasi bilan kassa hujjatisiz naqd yozuv kiritilgan bo'lsa — rad (kassa:restart_recount, g4v-2);
--     qayta ishga tushirish kuni va undan keyingi sana bilan bunday yozuv bo'lsa ham — rad (kassa:restart_gap, g4b).
--   Har o'zgarish kun jurnaliga 'golive' hodisasi bo'lib yoziladi (kim, qachon, qaysi sanadan qaysiga). Sinov kassasi bunga kirmaydi.
--   Qulf tartibi: sozlama qatori (FOR UPDATE) → kassa qulfi faqat pg_try_advisory_xact_lock bilan (kutmaydi) — yozuvchilar sozlama qatorini
--   FOR SHARE bilan kassa qulfidan oldin ham, keyin ham oladi; kutmaydigan qulf o'zaro qulflanishga (deadlock) yo'l qo'ymaydi.
create or replace function app.kassa_golive_guard(p_old date, p_new date) returns date
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_today date := app.fin_today(); v_k public.cash_desks%rowtype; v_last date; v_open date; v_req text;
  v_store date := p_new; v_pause boolean; v_resume boolean; v_reached boolean := p_old is not null and p_old <= app.fin_today(); v_stale jsonb;
  v_pcnt int; v_psum numeric; v_qcnt int; v_qsum numeric; v_gap jsonb;
begin
  for v_k in select * from public.cash_desks k where not k."isTest" and k.active order by k.id loop
    select max(d.day) into v_last from public.cash_days d where d.desk = v_k.id;
    v_pause := false; v_resume := false;
    if v_k."pausedAt" is not null then   -- to'xtatilgan kassa
      if p_new is not null then
        if v_k."restartDay" is null or v_k."restartDay" <= v_last then
          raise exception 'Kassa to''xtatilgan: avval komissiya sanashi bilan qayta ishga tushirish qoldig''ini kiriting («Qayta ishga tushirish»), keyin ishga tushadigan kunni shu sanaga qo''ying'
            using errcode = 'P0001', hint = 'kassa:restart_needed';
        end if;
        if p_new <> v_k."restartDay" then
          raise exception 'Qayta ishga tushirish kuni — %: ishga tushadigan kun shu sana bo''ladi (boshqa sana kerak bo''lsa — qoldiqni o''sha sana bilan qayta kiriting)',
            to_char(v_k."restartDay", 'DD.MM.YYYY') using errcode = '22023', hint = 'kassa:restart_day';
        end if;
        -- g4v-2: sanashdan keyin to'xtatilgan davr sanasi bilan kassa hujjatisiz naqd yozuv kiritilgan — sanalgan summa eskirgan
        --   (birinchi qayta ochilgan kun ham ochilmaydi: kassa-docs.sql app.kassa_resolve_day)
        v_stale := app.kassa_restart_stale(v_k.id);
        if coalesce((v_stale ->> 'n')::int, 0) > 0 then
          raise exception 'Qayta ishga tushirish sanashidan (%) keyin kassa hujjatisiz % ta naqd yozuv kiritilgan, sanasi qayta ishga tushirish kunidan (%) oldin: kirim % so''m, chiqim % so''m — ular komissiya sanagan summaga kirmagan. Ishga tushadigan kun qo''yilmaydi: komissiya pulni qayta sanaydi va «Qayta ishga tushirish» qoldig''i qayta kiritiladi (avvalgi dalolatnoma bekor bo''ladi)',
            to_char(v_k."restartAt" at time zone 'Asia/Tashkent', 'DD.MM.YYYY HH24:MI'), v_stale ->> 'n', to_char(v_k."restartDay", 'DD.MM.YYYY'),
            trim_scale((v_stale ->> 'in')::numeric), trim_scale((v_stale ->> 'out')::numeric) using errcode = 'P0001', hint = 'kassa:restart_recount';
        end if;
        -- g4b: qayta ishga tushirish kuni va undan keyingi sana bilan kassa hujjatisiz naqd yozuv (sanashdan keyin, kassa to'xtatilgan
        --   paytda kiritilgan — kun o'tib ketgach eski tartib davom etgan; yoki himoyasiz eski yo'l) — yangi kassa davri yetimi bo'lardi
        --   (sanashda kassa_opening_set ham shu qoida bilan rad etadi; kelgan kunda fin_org_set — kassa:live_gap, kelajakdagisida — faqat shu yerda)
        v_gap := app.kassa_cash_rows(v_k."restartDay", v_k."restartDay" + 366, null);
        if coalesce((v_gap ->> 'n')::int, 0) > 0 then
          raise exception 'Qayta ishga tushirish kuni (%) yoki undan keyingi sana bilan kassa hujjatisiz % ta naqd yozuv bor — kassa shu kundan ishlasa, ular kassa hujjatlarida bo''lmaydi. Ishga tushadigan kun qo''yilmaydi: sana xato bo''lsa — yozuvni tuzating; aks holda komissiya qayta sanaydi va «Qayta ishga tushirish» qoldig''i ulardan keyingi kun bilan qayta kiritiladi',
            to_char(v_k."restartDay", 'DD.MM.YYYY'), v_gap ->> 'n' using errcode = 'P0001', hint = 'kassa:restart_gap';
        end if;
        v_resume := true;
      end if;
    elsif p_new is not null and v_k."restartDay" is not null and v_k."restartDay" > coalesce(v_last, v_k."restartDay" - 1) then   -- tayyorlangan qayta ishga tushirish
      if p_new <> v_k."restartDay" then   -- (sana allaqachon qayta ishga tushirish kunida: boshqa kun — avval bo'shatib, qayta sanash)
        raise exception 'Qayta ishga tushirish kuni — %: ishga tushadigan kun shu sana bo''ladi. Boshqa sana kerak bo''lsa — avval ishga tushadigan kunni bo''shating (kassa yana to''xtatiladi), keyin «Qayta ishga tushirish» qoldig''ini o''sha sana bilan qayta kiriting',
          to_char(v_k."restartDay", 'DD.MM.YYYY') using errcode = '22023', hint = 'kassa:restart_day';
      end if;
    -- Kassani to'xtatish: kelgan sana bo'shatiladi yoki suriladi; yoki tayyorlangan, hali boshlanmagan qayta ishga tushirishda sana bo'shatiladi
    --   (kassa yana to'xtatiladi). g11 (sql-1): ikkinchisi ham xuddi shu qulf va shartlar bilan — qayta ishga tushirish kuni shu payt birinchi
    --   hujjat bilan ochilayotgan bo'lishi (kassa qulfi band — kassa:busy; kun ochilib bo'lgan bo'lsa — qulf ostida qayta o'qilgan oxirgi kun
    --   bilan ishlayotgan kassa qoidalari) yoki pul berilmagan so'rov qolgan bo'lishi mumkin (avval kassa ochiq kun yoki so'rov bilan
    --   to'xtab qolardi). Qayta ishga tushirish kuni kelajakda bo'lsa v_reached false — shart alohida.
    elsif (p_new is null and v_k."restartDay" is not null and v_k."restartDay" > coalesce(v_last, v_k."restartDay" - 1))
          or (v_reached and (p_new is null or p_new > p_old)) then
      if not pg_try_advisory_xact_lock(hashtext('iqror_desk:' || v_k.id)) then   -- shu payt kun ochilayotgan / hujjat yozilayotgan bo'lmasin
        raise exception 'Kassada hozir hujjat yozilmoqda — bir oz kutib, qayta saqlang' using errcode = 'P0001', hint = 'kassa:busy';
      end if;
      select max(d.day) into v_last from public.cash_days d where d.desk = v_k.id;
      -- state-6: smena topshirish qabul qilinmagan (pul sanalgan, ikki kassir kassa yonida) — avval qabul qilinsin yoki bekor qilinsin
      if exists (select 1 from public.cash_handovers h where h.desk = v_k.id and h.status = 'pending') then
        raise exception 'Kassani to''xtatib bo''lmaydi: smena topshirish qabul qilinmagan — avval qabul qiluvchi uni qabul qilsin yoki topshirish bekor qilinsin, keyin kunni sanab yoping (ishga-tushirish §9)'
          using errcode = 'P0001', hint = 'kassa:rollback_handover';
      end if;
      select d.day into v_open from public.cash_days d where d.desk = v_k.id and d.status = 'open';
      if v_open is not null then
        raise exception 'Kassani to''xtatib bo''lmaydi: % kassa kuni ochiq — avval pulni sanab, kunni yoping (ishga-tushirish §9)', to_char(v_open, 'DD.MM.YYYY')
          using errcode = 'P0001', hint = 'kassa:rollback_open_day';
      end if;
      -- g4b-v1 (ishga-tushirish §9 (1)): oxirgi kun qurilma navbatidagi hali o'tkazilmagan yozuvlar bilan yopilgan — bu pul kassada bor
      --   (sanalgan), hisobda hali yo'q. To'xtatilgandan keyin u to'g'ri yozilmaydi: to'xtatilgan kassa oxirgi kassa kuni sanasi bilan naqd
      --   to'lovni qabul qilmaydi, qayta ishga tushgach esa kech kirim orderi uni komissiya sanashiga qo'shimcha — ikkinchi marta — hisoblardi
      --   (birinchi yopishda kassirga kamomad). Navbat avval yuboriladi: kun qayta ochiladi, yozuvlar o'sha kunga tushadi, kun qayta yopiladi.
      --   state-2: e'lon qilingan yozuvlardan kech kirim orderi hali KELMAGANLARI bo'yicha (app.kassa_day_pending); «Q» blankalari (crit-3) —
      --   xuddi shunday (avtomatik bog'lanmaydi: yozuvlar kiritilib, ular tushgan yangi kun yopilgach — oxirgi kun o'sha bo'ladi).
      select (p ->> 'n')::int, (p ->> 'sum')::numeric, (p ->> 'paperCount')::int, (p ->> 'paperSum')::numeric into v_pcnt, v_psum, v_qcnt, v_qsum
        from (select app.kassa_day_pending(d.id) as p from public.cash_days d where d.desk = v_k.id and d.day = v_last) x;
      if coalesce(v_pcnt, 0) > 0 then
        raise exception 'Kassani to''xtatib bo''lmaydi: oxirgi kassa kuni (%) qurilma navbatidagi hali o''tkazilmagan % ta yozuv (% so''m)% bilan yopilgan — bu pul kassada bor, hisobda hali yo''q (to''xtatilgandan keyin u to''g''ri yozilmaydi). Avval navbat yuborilsin: Direktor kunni qayta ochadi, qurilmalar navbati o''tgach kun qayta sanab yopiladi (kun tekshirilgan bo''lsa — navbat keyingi kassa kuniga «kech» tushadi, o''sha kun yopiladi), keyin kassa to''xtatiladi (ishga-tushirish §9)',
          to_char(v_last, 'DD.MM.YYYY'), v_pcnt, trim_scale(v_psum),
          case when coalesce(v_qcnt, 0) > 0 then format(' va hali kiritilmagan «Q» blankalari (%s ta, %s so''m)', v_qcnt, trim_scale(v_qsum)) else '' end
          using errcode = 'P0001', hint = 'kassa:rollback_pending';
      end if;
      if coalesce(v_qcnt, 0) > 0 then
        raise exception 'Kassani to''xtatib bo''lmaydi: oxirgi kassa kuni (%) server ishlamagan paytdagi hali kiritilmagan «Q» blankalari (% ta, % so''m) bilan yopilgan — bu pul kassada bor, hisobda hali yo''q. Avval «Q» yozuvlari kiritilsin (ular yangi kassa kuniga tushadi), o''sha kun sanab yopilsin, keyin kassa to''xtatiladi (ishga-tushirish §8, §9)',
          to_char(v_last, 'DD.MM.YYYY'), v_qcnt, trim_scale(v_qsum) using errcode = 'P0001', hint = 'kassa:rollback_pending';
      end if;
      select string_agg(x.t, '; ' order by x.rn) filter (where x.rn <= 10)
             || case when count(*) > 10 then '; … (jami ' || count(*) || ' ta)' else '' end
        into v_req
        from (select case when c.form = 'KO1' then 'kirim' else 'chiqim' end || ' «' || coalesce(r."nameUz", c.op) || '» ' || trim_scale(c.amount) || ' so''m — '
                     || case when c.status = 'draft' then 'tasdiq kutilmoqda' else 'tasdiqlangan, pul berilmagan' end as t,
                     row_number() over (order by c."createdAt", c.id) as rn
                from public.cash_docs c left join public.fin_op_rules r on r.op = c.op
               where c.desk = v_k.id and c.status in ('draft', 'approved')) x;
      if v_req is not null then
        raise exception 'Kassani to''xtatib bo''lmaydi: pul berilmagan kassa so''rovlari bor — avval ularni bekor qiling yoki pulini bering: %', v_req
          using errcode = 'P0001', hint = 'kassa:rollback_requests';
      end if;
      v_pause := v_last is not null;
      if v_pause then v_store := null; end if;
    end if;
    perform app.kassa_flag(true);
    if v_pause then
      update public.cash_desks set "pausedAt" = app.fin_now(), "pausedBy" = v_uid where id = v_k.id;
    elsif v_resume then
      update public.cash_desks set "pausedAt" = null, "pausedBy" = null where id = v_k.id;
    end if;
    insert into public.cash_day_events (id, desk, day, kind, "byUid", at, data)
      values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_k.id, v_today, 'golive', v_uid, clock_timestamp(),
              jsonb_build_object('from', p_old, 'to', p_new, 'stored', v_store, 'pause', v_pause, 'resume', v_resume, 'lastDay', v_last));
    perform app.kassa_flag(false);
  end loop;
  return v_store;
end $$;
revoke all on function app.kassa_golive_guard(date, date) from public, anon, authenticated;

-- ---------- Kunni sanab yopish (CT-03) ----------
--   p: desk, day ('YYYY-MM-DD' — yopilayotgan kun; eski ekrandan boshqa kunni yopib qo'ymaslik uchun), counted, denoms {nominal: soni},
--      expected — oynada ko'rsatilgan hisobdagi qoldiq (state-2; berilsa va kun qoldig'i shu orada o'zgargan bo'lsa — rad, kassa:stale:
--        qurilma navbati oyna ochiq paytda o'tib ketgan bo'lishi mumkin — oyna yangilanadi, pul qayta sanaladi),
--      pendingRefs — qurilma navbatidagi hali yuborilmagan naqd to'lovlar [{ref: to'lov kaliti (payId), amount}] (state-2): server shu
--        payt allaqachon o'tganlarini hisobga olmaydi (ular qoldiqda bor — javobda ignoredRefs), qolganini sanashdan ayiradi va saqlaydi —
--        keyin kelgan kech kirim orderi shu kalit bilan bog'lanadi (app.kassa_day_pending); shu kungi qabul qilingan smena topshirishlarida
--        e'lon qilingan, hali kelmagan yozuvlarni server o'zi qo'shadi — sanalgan pulga sig'ganicha (g7v-3, app.kassa_pending_merge);
--        navbat yozuvlari (o'quv to'lovi) faqat asosiy kassaga tushadi — sinov kassasida ro'yxat bo'sh bo'lmasa rad (js-3, kassa:pending_test);
--      paper — server ishlamagan paytdagi, hali kiritilmagan «Q» blankalari {count, sum, nos} (crit-3; soni, summasi va raqamlari birga);
--      note, commission [{title, name}],
--      z — onlayn kassa Z-hisoboti {no, cash, card} yoki {missing: true, reason} (ixtiyoriy; sinov kassasida e'tiborga olinmaydi),
--      inv — true: oylik komissiya inventarizatsiyasi (F2.8, INV-16; 2-buyruq: har oyning oxirgi ish kuni) — kamida 2 kishilik komissiya
--        (rais va a'zo); sanash dalolatnomasi turi 'monthly' (dekabrda — 'yearly'); blanks — foydalanilmagan qat'iy hisobdagi blankalar
--        {count, nos} (app.kassa_blanks; faqat inv bilan)
--   Avvalgi pendingCount / pendingSum (ro'yxatsiz soni va summasi — server tekshira olmasdi) endi qabul qilinmaydi (kassa:pending_refs).
--   Kassa egasi (kun kassiri, "cashierUid") yopadi. Boshqa kassir (g'aznachi), Direktor yoki Moliya menejeri — kassir o'rniga, kamida
--   2 kishilik komissiya bilan (sec-2; kassa egasi hali aniqlanmagan kunni kassa operatori o'zi yopadi). Smena topshirish kutilayotganda
--   kun yopilmaydi (state-6: avval qabul qilinadi yoki bekor qilinadi). Kamomad hujjati suratida kassa egasi va sanagan xodim alohida.
create or replace function public.kassa_day_close(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text; v_day date; v_d public.cash_days%rowtype; v_counted numeric; v_pending numeric; v_pcount int;
  v_denoms jsonb; v_comm jsonb; v_note text; v_exp numeric; v_diff numeric; v_doc_id text; v_cnt_id text;
  v_rec numeric; v_pay numeric; v_docs int; v_f1 int; v_l1 int; v_f2 int; v_l2 int; v_rows int; v_sheets int; v_from int;
  v_op boolean := app.kassa_operator(); v_holder text;
  v_seen numeric; v_all jsonb; v_refs jsonb; v_ign jsonb; v_rsum numeric; v_qcnt int := 0; v_qsum numeric := 0; v_qnos text := ''; v_paper jsonb;
  v_inv boolean; v_kind text := 'close'; v_blanks jsonb;
begin
  if not (v_op or app.is_admin() or app.is_finance_mgr()) then
    raise exception 'Ruxsat yo''q: kunni kassir yopadi' using errcode = '42501';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Ma''lumot yuborilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  v_desk := coalesce(nullif(btrim(coalesce(p ->> 'desk', '')), ''), 'main');
  begin
    if coalesce(p ->> 'day', '') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'x'; end if;
    v_day := (p ->> 'day')::date;
  exception when others then raise exception 'Yopilayotgan kun (sana) ko''rsatilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end;
  v_counted := app.kassa_amount0(p -> 'counted', 'Sanalgan summa');
  if v_counted is null then raise exception 'Kassadagi pulni sanab, summasini kiriting' using errcode = '22023', hint = 'kassa:count'; end if;
  v_seen := app.kassa_amount0(p -> 'expected', 'Oynadagi hisobdagi qoldiq');
  -- state-2: ro'yxatsiz soni / summa (avvalgi oyna) — server tekshira olmaydi, qabul qilinmaydi
  if coalesce(app.kassa_amount0(p -> 'pendingSum', 'Hali o''tkazilmagan yozuvlar'), 0) > 0 or coalesce(p ->> 'pendingCount', '') !~ '^0*$' then
    raise exception 'Hali o''tkazilmagan yozuvlar endi ro''yxat bilan yuboriladi (qurilma navbatidagi har yozuv kaliti va summasi; «Q» blankalari — alohida): sahifani yangilang (Ctrl+Shift+R)'
      using errcode = '22023', hint = 'kassa:pending_refs';
  end if;
  v_all := app.kassa_pending_parse(p -> 'pendingRefs');
  -- js-3: qurilma navbatidagi o'quv to'lovlari faqat asosiy kassaga tushadi (kassa_tuition_post) — sinov kassasida e'lon qilinmaydi (aks holda
  --   sinov kuni yopilmasdi — kassa:count — yoki sinov kassasida soxta kamomad yozilardi)
  if jsonb_array_length(v_all) > 0 and coalesce((select k."isTest" from public.cash_desks k where k.id = v_desk), false) then
    raise exception 'Sinov kassasida navbat to''lovlari e''lon qilinmaydi — ular asosiy kassaga tushadi; sahifani yangilang'
      using errcode = '22023', hint = 'kassa:pending_test';
  end if;
  -- crit-3: «Q» blankalari — soni, summasi va raqamlari birga
  if jsonb_typeof(p -> 'paper') = 'object' then
    begin v_qcnt := coalesce(nullif(btrim(coalesce(p -> 'paper' ->> 'count', '')), '')::int, 0); exception when others then v_qcnt := -1; end;
    v_qsum := coalesce(app.kassa_amount0(p -> 'paper' -> 'sum', '«Q» blankalari summasi'), 0);
    v_qnos := left(btrim(coalesce(p -> 'paper' ->> 'nos', '')), 300);
    if v_qcnt < 0 or v_qcnt > 500 or (v_qcnt > 0) <> (v_qsum > 0) or (v_qcnt > 0 and v_qnos = '') or (v_qcnt = 0 and v_qnos <> '') then
      raise exception '«Q» blankalari: soni, summasi va raqamlari birga kiritiladi' using errcode = '22023', hint = 'kassa:paper';
    end if;
  elsif p ? 'paper' and jsonb_typeof(p -> 'paper') <> 'null' then
    raise exception '«Q» blankalari ma''lumoti noto''g''ri' using errcode = '22023', hint = 'kassa:paper';
  end if;
  v_paper := case when v_qcnt > 0 then jsonb_build_object('count', v_qcnt, 'sum', v_qsum, 'nos', v_qnos) end;
  v_denoms := app.kassa_denoms_check(p -> 'denoms', v_counted);
  v_comm := app.kassa_commission(p -> 'commission');
  v_note := left(btrim(coalesce(p ->> 'note', '')), 500);
  if not v_op and jsonb_array_length(v_comm) < 2 then   -- kassir o'rniga yopish: 2 kishilik dalolatnoma
    raise exception 'Kassir o''rniga yopishda kamida 2 kishilik komissiya ko''rsatiladi' using errcode = '22023', hint = 'kassa:commission';
  end if;
  -- F2.8 (INV-16): oylik komissiya inventarizatsiyasi — komissiya majburiy; qat'iy hisobdagi blankalar faqat shunda yoziladi
  v_inv := app.kassa_bool(p, 'inv');
  v_blanks := app.kassa_blanks(p -> 'blanks');
  if v_blanks is not null and not v_inv then
    raise exception 'Qat''iy hisobdagi blankalar faqat komissiya inventarizatsiyasida (oylik sanash) yoziladi' using errcode = '22023', hint = 'kassa:blanks';
  end if;
  if v_inv and jsonb_array_length(v_comm) < 2 then
    raise exception 'Oylik komissiya inventarizatsiyasida kamida 2 kishilik komissiya ko''rsatiladi (rais va a''zo — doimiy inventarizatsiya komissiyasi)'
      using errcode = '22023', hint = 'kassa:commission';
  end if;

  perform app.kassa_lock_desk(v_desk);
  select * into v_d from public.cash_days d where d.desk = v_desk and d.status = 'open' for update;
  if not found then
    select * into v_d from public.cash_days d where d.desk = v_desk and d.day = v_day;
    if found and v_d.counted = v_counted then   -- qayta yuborish (javob yetib kelmagan)
      return jsonb_build_object('ok', true, 'dup', true, 'day', app.kassa_day_json(v_d.id));
    end if;
    raise exception 'Ochiq kassa kuni yo''q' using errcode = 'P0001', hint = 'kassa:no_open_day';
  end if;
  if v_d.day <> v_day then
    raise exception 'Ochiq kun — % (ekrandagi sana eskirgan, sahifani yangilang)', to_char(v_d.day, 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:wrong_day';
  end if;
  if v_d.day > app.fin_today() then
    raise exception 'Server sanasi ochiq kassa kunidan oldin — soatni tekshiring' using errcode = 'P0001', hint = 'kassa:clock';
  end if;
  -- reliz 71: sanalgan pul 500 so'mga karrali — hisobdagi qoldiq (masalan 12 345 003) sanalgan summa o'rniga yozib yuborilmasin; mayda tanga
  --   haqiqatan bo'lsa — nominallar bilan (yig'indisi tekshirilgan). Qoldiqdagi qoldiq 1–499 so'm shu sanashda farq hujjati bo'lib chiqadi.
  if v_denoms is null then
    perform app.kassa_step_check(v_counted, 'Sanalgan pul', '. Hisobdagi qoldiqni emas, qo''lda sanalgan pulni yozing (mayda tanga bo''lsa — nominallar bo''yicha)');
  end if;
  if v_inv then v_kind := case when extract(month from v_d.day) = 12 then 'yearly' else 'monthly' end; end if;
  perform app.kassa_handover_block(v_desk);   -- state-6: smena topshirish kutilmoqda — avval qabul qilinadi yoki bekor qilinadi
  -- sec-2: kassa egasi bo'lmagan kassir (g'aznachi) yopsa — kassir o'rniga: 2 kishilik dalolatnoma (Direktor / Moliya menejeri — yuqorida).
  --   Kassa egasi hali aniqlanmagan kunni (faqat Direktor / Moliya menejeri hujjatlari) kassa operatori o'zi yopadi — u kassa egasi.
  v_holder := coalesce(v_d."cashierUid", case when v_op then v_uid end);
  if v_op and v_holder is distinct from v_uid and jsonb_array_length(v_comm) < 2 then
    raise exception 'Kunni kassa egasi — % — yopadi: uning o''rniga yopishda kamida 2 kishilik komissiya ko''rsatiladi (yoki avval smena topshiriladi)',
      coalesce(v_d."cashierName", app.kassa_names(array[v_holder]) ->> v_holder, v_holder) using errcode = '22023', hint = 'kassa:commission';
  end if;
  -- state-2: oyna ochilgandan keyin kun qoldig'i o'zgargan (masalan, qurilma navbati shu orada o'tgan) — eski qoldiq bilan farq hisoblanmaydi
  if v_seen is not null and v_seen <> app.kassa_day_balance(v_d.id) then
    raise exception 'Kassa qoldig''i oyna ochilgandan keyin o''zgargan (oynada % so''m, hozir % so''m) — oyna yangilanadi: pulni qayta sanab, yana yuboring',
      trim_scale(v_seen), trim_scale(app.kassa_day_balance(v_d.id)) using errcode = 'P0001', hint = 'kassa:stale';
  end if;
  -- state-2: navbat yozuvlaridan kassa qulfi ostida allaqachon o'tganlari (qoldiqda bor) tushib qoladi; qolganlari — sanashdan ayiriladi.
  --   g7v-3: shu kungi qabul qilingan smena topshirishlarida e'lon qilingan, hali kelmaganlari ham (boshqa qurilma navbatida bo'lsa ham) —
  --   sanalgan pulga sig'ganicha (app.kassa_pending_merge: qolgan joy = sanalgan − mijoz yozuvlari − «Q» blankalari)
  v_refs := app.kassa_pending_open(v_all);
  select coalesce(sum((r ->> 'amount')::numeric), 0) into v_rsum from jsonb_array_elements(v_refs) r;
  v_refs := app.kassa_pending_merge(v_d.id, v_refs, v_counted - v_rsum - v_qsum);
  select coalesce(sum((r ->> 'amount')::numeric), 0) into v_rsum from jsonb_array_elements(v_refs) r;
  select coalesce(jsonb_agg(a ->> 'ref'), '[]'::jsonb) into v_ign from jsonb_array_elements(v_all) a where not (v_refs @> jsonb_build_array(a));
  v_pending := v_rsum + v_qsum; v_pcount := jsonb_array_length(v_refs) + v_qcnt;

  perform app.kassa_flag(true);
  -- Z-hisobot (F1.26) — sanashdan oldin: noto'g'ri ma'lumot bo'lsa kun yopilmaydi (xato matni bilan qaytadi)
  if jsonb_typeof(p -> 'z') = 'object' and not coalesce((select k."isTest" from public.cash_desks k where k.id = v_desk), false) then
    perform app.kassa_z_put(v_d.id, p -> 'z', v_uid);
  end if;
  select c.o_expected, c.o_diff, c.o_doc_id, c.o_count_id into v_exp, v_diff, v_doc_id, v_cnt_id
    from app.kassa_count_apply(v_desk, v_d.id, v_d.day, v_kind, v_counted, v_pending, v_refs, v_paper, v_denoms, v_comm, v_note, v_uid,
                               v_holder, v_uid, null, null, false, v_blanks) c;
  select coalesce(sum(c.amount) filter (where c.status = 'posted' and c.form = 'KO1'), 0),
         coalesce(sum(c.amount) filter (where c.status = 'posted' and c.form = 'KO2'), 0),
         count(*), min(c.no) filter (where c.form = 'KO1'), max(c.no) filter (where c.form = 'KO1'),
         min(c.no) filter (where c.form = 'KO2'), max(c.no) filter (where c.form = 'KO2')
    into v_rec, v_pay, v_docs, v_f1, v_l1, v_f2, v_l2
    from public.cash_docs c where c."dayId" = v_d.id and c.status in ('posted', 'void');
  -- KO-4 varaqlari: varaqdagi qatorlar soni qat'iy; raqamlar yil ichida uzluksiz (qayta ochib yopilsa — o'sha raqamdan).
  begin v_rows := coalesce(nullif((select o.extra ->> 'ko4Rows' from public.fin_org o where o.id = 'main'), '')::int, 30);
  exception when others then v_rows := 30; end;
  v_rows := least(greatest(v_rows, 10), 60);
  v_sheets := greatest(1, ceil(v_docs::numeric / v_rows)::int);
  select coalesce(max(d."sheetTo"), 0) + 1 into v_from from public.cash_days d
   where d.desk = v_desk and d.day < v_d.day and extract(year from d.day) = extract(year from v_d.day);
  update public.cash_days
     set status = 'closed', receipts = v_rec, payouts = v_pay, closing = opening + v_rec - v_pay, counted = v_counted, diff = v_diff,
         "diffDocId" = v_doc_id, denoms = v_denoms, "pendingCount" = v_pcount, "pendingSum" = v_pending, "docCount" = v_docs,
         "pendingRefs" = v_refs, "paperCount" = v_qcnt, "paperSum" = v_qsum, "paperNos" = v_qnos,   -- state-2, crit-3: tarkibi
         "firstKo1" = v_f1, "lastKo1" = v_l1, "firstKo2" = v_f2, "lastKo2" = v_l2, "sheetFrom" = v_from, "sheetTo" = v_from + v_sheets - 1, "sheetRows" = v_rows,
         -- "closedAt" — moliya soati bilan (g7v-1: kech chekning Z kuni "capturedAt" bilan solishtiriladi; jonli bazada app.fin_now() = now())
         hash = app.kassa_day_hash(v_d.id), "closedBy" = v_uid, "closedAt" = app.fin_now(), "closeNote" = v_note, commission = v_comm,
         "closedByName" = app.kassa_names(array[v_uid]) ->> v_uid   -- sec-4: yopish paytidagi ism
   where id = v_d.id;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_d.id, v_desk, v_d.day, 'close', v_uid, v_note,
            jsonb_build_object('expected', v_exp, 'counted', v_counted, 'pendingSum', v_pending, 'diff', v_diff, 'diffDocId', v_doc_id, 'countId', v_cnt_id,
                               'cashierUid', v_holder, 'pendingRefs', v_refs, 'paper', v_paper, 'ignoredRefs', v_ign, 'countKind', v_kind));
  perform app.kassa_flag(false);
  -- ignoredRefs — e'lon qilingan, lekin shu payt allaqachon o'tgan navbat yozuvlari (qoldiqda bor — sanashdan ayirilmadi)
  return jsonb_build_object('ok', true, 'dup', false, 'day', app.kassa_day_json(v_d.id), 'expected', v_exp, 'diff', v_diff,
                            'pending', v_pending, 'ignoredRefs', v_ign,
                            'diffDoc', case when v_doc_id is not null then app.kassa_doc_json(v_doc_id) end);
end $$;
revoke all on function public.kassa_day_close(jsonb) from public, anon;
grant execute on function public.kassa_day_close(jsonb) to authenticated;

-- ---------- Smena topshirish-qabul (FD-16): IKKI BOSQICHLI (state-6), kun ochiq qoladi ----------
--   1) kassa_handover(p) — topshiruvchi pulni qabul qiluvchi bilan birga sanaydi va KUTILAYOTGAN topshirish yozadi (cash_handovers):
--      kassa egasi hali o'zgarmaydi, sanash dalolatnomasi va farq hujjati hali yozilmaydi. Kassa egasi (kun kassiri) bo'lmagan kassir
--      (g'aznachi) yoki Direktor — kassir o'rniga (sec-2): kamida 2 kishilik komissiya bilan (shunda qabul qiluvchi o'zi ham bo'lishi
--      mumkin — egasi yo'q kassani qabul qilish). Kutilayotgan paytda kassada hujjat yozilmaydi va bekor qilinmaydi, kun yopilmaydi
--      (app.kassa_handover_block). Aynan shu so'rov qayta kelsa (javob yetib kelmagan) — o'sha topshirish qaytadi.
--   2) kassa_handover_accept(id) — FAQAT qabul qiluvchi o'z hisobidan: sanash dalolatnomasi (cash_counts), farq bo'lsa — shu kun hujjati
--      (kamomad / ortiqcha; kassa egasi — topshiruvchi, sanagan — topshirishni yozgan xodim), kassa egasi — qabul qiluvchi. Topshirish
--      yozilgan paytgacha o'tkazilgan orderlar (raqami "lastKo1" / "lastKo2" gacha) sanashga kirgan — kassir ularni bekor qilmaydi (g6v-2).
--   3) kassa_handover_cancel(id, sabab) — topshiruvchi (kassa egasi yoki topshirishni yozgan xodim), qabul qiluvchi (rad etish) yoki Direktor.
--   p: desk, counted, denoms, toUid (qabul qiluvchi kassir), note, commission [{title, name}],
--      expected — oynada ko'rsatilgan hisobdagi qoldiq (state-2: o'zgargan bo'lsa — rad, kassa:stale), pendingRefs — qurilma navbatidagi
--      hali yuborilmagan naqd to'lovlar [{ref, amount}] (kunni yopishdagi kabi: o'tganlari tushib qoladi, qolganlari topshirishda saqlanadi
--      va qabulda dalolatnomaga o'tadi; shu kungi oldingi topshirishlarda e'lon qilingan, hali kelmaganlarini server qo'shadi — sanalgan
--      pulga sig'ganicha, g7v-3). Avvalgi ro'yxatsiz pendingSum — qabul qilinmaydi (kassa:pending_refs); sinov kassasida navbat yozuvlari —
--      rad (js-3, kassa:pending_test: ular asosiy kassaga tushadi);
--      mol — true: moddiy javobgar shaxs almashadi (F2.8, INV-16; BHMS 19: yangi kassir, uzoq ta'til, ishdan ketish) — komissiya
--      inventarizatsiyasi: kamida 2 kishilik komissiya (kassa egasining o'zi topshirsa ham), dalolatnoma INV-16 shaklida; blanks —
--      foydalanilmagan qat'iy hisobdagi blankalar {count, nos} (faqat mol bilan). Kassir ↔ o'rinbosar smenasi — oddiy topshirish (3-buyruq).
create or replace function public.kassa_handover(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_op boolean := app.kassa_operator(); v_desk text; v_d public.cash_days%rowtype; v_counted numeric; v_pending numeric;
  v_denoms jsonb; v_to text; v_note text; v_comm jsonb; v_holder text; v_from text; v_h public.cash_handovers%rowtype; v_exp numeric;
  v_seen numeric; v_all jsonb; v_refs jsonb; v_ign jsonb; v_mol boolean; v_blanks jsonb;
begin
  if not (v_op or app.is_admin()) then
    raise exception 'Ruxsat yo''q: smenani kassir topshiradi' using errcode = '42501';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Ma''lumot yuborilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  v_desk := coalesce(nullif(btrim(coalesce(p ->> 'desk', '')), ''), 'main');
  v_counted := app.kassa_amount0(p -> 'counted', 'Sanalgan summa');
  if v_counted is null then raise exception 'Kassadagi pulni sanab, summasini kiriting' using errcode = '22023', hint = 'kassa:count'; end if;
  v_seen := app.kassa_amount0(p -> 'expected', 'Oynadagi hisobdagi qoldiq');
  if coalesce(app.kassa_amount0(p -> 'pendingSum', 'Hali o''tkazilmagan yozuvlar'), 0) > 0 then   -- state-2: ro'yxatsiz summa — tekshirib bo'lmaydi
    raise exception 'Hali o''tkazilmagan yozuvlar endi ro''yxat bilan yuboriladi (qurilma navbatidagi har yozuv kaliti va summasi): sahifani yangilang (Ctrl+Shift+R)'
      using errcode = '22023', hint = 'kassa:pending_refs';
  end if;
  v_all := app.kassa_pending_parse(p -> 'pendingRefs');
  if jsonb_array_length(v_all) > 0 and coalesce((select k."isTest" from public.cash_desks k where k.id = v_desk), false) then   -- js-3 (kunni yopishdagi kabi)
    raise exception 'Sinov kassasida navbat to''lovlari e''lon qilinmaydi — ular asosiy kassaga tushadi; sahifani yangilang'
      using errcode = '22023', hint = 'kassa:pending_test';
  end if;
  v_denoms := app.kassa_denoms_check(p -> 'denoms', v_counted);
  v_note := left(btrim(coalesce(p ->> 'note', '')), 500);
  v_comm := app.kassa_commission(p -> 'commission');
  v_to := nullif(btrim(coalesce(p ->> 'toUid', '')), '');
  -- F2.8 (INV-16): moddiy javobgar shaxs almashganda — komissiya inventarizatsiyasi (komissiya majburiy; blankalar faqat shunda)
  v_mol := app.kassa_bool(p, 'mol');
  v_blanks := app.kassa_blanks(p -> 'blanks');
  if v_blanks is not null and not v_mol then
    raise exception 'Qat''iy hisobdagi blankalar faqat komissiya inventarizatsiyasida (moddiy javobgar shaxs almashganda) yoziladi' using errcode = '22023', hint = 'kassa:blanks';
  end if;
  if v_mol and jsonb_array_length(v_comm) < 2 then
    raise exception 'Moddiy javobgar shaxs almashganda kassa komissiya bilan inventarizatsiya qilinadi: kamida 2 kishilik komissiya ko''rsatiladi'
      using errcode = '22023', hint = 'kassa:commission';
  end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_d from public.cash_days d where d.desk = v_desk and d.status = 'open' for update;
  if not found then raise exception 'Ochiq kassa kuni yo''q' using errcode = 'P0001', hint = 'kassa:no_open_day'; end if;
  -- state-2: navbat yozuvlaridan kassa qulfi ostida allaqachon o'tganlari tushib qoladi (kutilayotgan topshirishda yangi order yo'q — takror
  --   yuborishda ham natija o'sha). g7v-3: shu kungi oldingi (qabul qilingan) topshirishlarda e'lon qilingan, hali kelmaganlari ham —
  --   sanalgan pulga sig'ganicha (app.kassa_pending_merge); yangi topshirishda saqlanadi va qabul sanashiga o'tadi
  v_refs := app.kassa_pending_open(v_all);
  select coalesce(sum((r ->> 'amount')::numeric), 0) into v_pending from jsonb_array_elements(v_refs) r;
  v_refs := app.kassa_pending_merge(v_d.id, v_refs, v_counted - v_pending);
  select coalesce(sum((r ->> 'amount')::numeric), 0) into v_pending from jsonb_array_elements(v_refs) r;
  select coalesce(jsonb_agg(a ->> 'ref'), '[]'::jsonb) into v_ign from jsonb_array_elements(v_all) a where not (v_refs @> jsonb_build_array(a));
  if v_counted < v_pending then
    raise exception 'Sanalgan summa hali o''tkazilmagan yozuvlar summasidan kam bo''lmaydi' using errcode = '22023', hint = 'kassa:count';
  end if;
  -- kutilayotgan topshirish bor: aynan shu so'rov qayta kelgan bo'lsa — o'sha (javob yetib kelmagan); boshqasi — rad
  v_h := app.kassa_handover_pending(v_desk);
  if v_h.id is not null then
    if v_h."byUid" = v_uid and v_h."toUid" is not distinct from v_to and v_h.counted = v_counted and v_h."pendingSum" = v_pending
       and v_h."molChange" = v_mol then
      return jsonb_build_object('ok', true, 'dup', true, 'pending', true, 'handover', to_jsonb(v_h), 'expected', v_h.expected, 'diff', v_h.diff,
                                'day', app.kassa_day_json(v_d.id));
    end if;
    perform app.kassa_handover_block(v_desk);
  end if;
  if v_denoms is null then   -- reliz 71 (kunni yopishdagi kabi)
    perform app.kassa_step_check(v_counted, 'Sanalgan pul', '. Hisobdagi qoldiqni emas, qo''lda sanalgan pulni yozing (mayda tanga bo''lsa — nominallar bo''yicha)');
  end if;
  -- state-2: oyna ochilgandan keyin kun qoldig'i o'zgargan — eski qoldiq bilan topshirilmaydi
  if v_seen is not null and v_seen <> app.kassa_day_balance(v_d.id) then
    raise exception 'Kassa qoldig''i oyna ochilgandan keyin o''zgargan (oynada % so''m, hozir % so''m) — oyna yangilanadi: pulni qayta sanab, yana yuboring',
      trim_scale(v_seen), trim_scale(app.kassa_day_balance(v_d.id)) using errcode = 'P0001', hint = 'kassa:stale';
  end if;
  -- sec-2: kassa egasi (kun kassiri) bo'lmagan kassir yoki Direktor — kassir o'rniga: kamida 2 kishilik komissiya.
  --   Kassa egasi hali aniqlanmagan kunda (faqat Direktor / Moliya menejeri hujjatlari) kassa operatori — o'zi topshiruvchi.
  v_holder := v_d."cashierUid";
  v_from := coalesce(v_holder, case when v_op then v_uid end);
  if v_from is distinct from v_uid and jsonb_array_length(v_comm) < 2 then
    raise exception '%', case when v_holder is not null
                              then format('Smenani kassa egasi — %s — topshiradi: uning o''rniga topshirishda kamida 2 kishilik komissiya ko''rsatiladi',
                                          coalesce(v_d."cashierName", app.kassa_names(array[v_holder]) ->> v_holder, v_holder))
                              else 'Kassir o''rniga smena topshirishda kamida 2 kishilik komissiya ko''rsatiladi' end
      using errcode = '22023', hint = 'kassa:commission';
  end if;
  -- qabul qiluvchi: faol kassir / g'aznachi, kassa egasining o'zi emas (o'zingizga — faqat kassir o'rniga, komissiya bilan)
  if v_to is null or not app.kassa_op_user(v_to) or v_to is not distinct from v_from then
    raise exception 'Qabul qiluvchi kassir tanlanmagan, kassir emas yoki kassaning hozirgi egasi' using errcode = '22023', hint = 'kassa:handover_to';
  end if;
  v_exp := app.kassa_day_balance(v_d.id);
  perform app.kassa_flag(true);
  -- g6v-2: sanashga kirgan orderlar — shu paytdagi eng katta KO-1 / KO-2 raqamlari (kutilayotganda yangi order yo'q, raqam kassa qulfi ostida)
  insert into public.cash_handovers (id, desk, "dayId", day, status, "fromUid", "toUid", "byUid", expected, counted, "pendingSum", diff, denoms, commission, note,
                                     names, "createdAt", "lastKo1", "lastKo2", "pendingRefs", "molChange", blanks)
    values ('ho_' || replace(gen_random_uuid()::text, '-', ''), v_desk, v_d.id, v_d.day, 'pending', v_from, v_to, v_uid, v_exp, v_counted, v_pending,
            v_counted - v_exp - v_pending, v_denoms, v_comm, v_note, app.kassa_names(array[v_from, v_to, v_uid]), clock_timestamp(),
            (select max(c.no) from public.cash_docs c where c."dayId" = v_d.id and c.form = 'KO1' and c.no is not null),
            (select max(c.no) from public.cash_docs c where c."dayId" = v_d.id and c.form = 'KO2' and c.no is not null), v_refs, v_mol, v_blanks)
    returning * into v_h;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", at, reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_d.id, v_desk, v_d.day, 'handover', v_uid, clock_timestamp(), nullif(v_note, ''),
            jsonb_build_object('step', 'pending', 'handoverId', v_h.id, 'fromUid', v_from, 'toUid', v_to, 'expected', v_exp, 'counted', v_counted,
                               'pendingSum', v_pending, 'pendingRefs', v_refs, 'diff', v_h.diff, 'molChange', v_mol));
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'dup', false, 'pending', true, 'handover', to_jsonb(v_h), 'expected', v_exp, 'diff', v_h.diff,
                            'ignoredRefs', v_ign, 'day', app.kassa_day_json(v_d.id));
end $$;
revoke all on function public.kassa_handover(jsonb) from public, anon;
grant execute on function public.kassa_handover(jsonb) to authenticated;

-- Smenani qabul qilish (state-6): FAQAT qabul qiluvchi kassir o'z hisobidan. Kutilayotgan paytda kassa qoldig'i o'zgarmagan bo'lishi shart
--   (hujjatlar to'xtatilgan; himoya — farq bo'lsa rad, topshirish bekor qilinib qayta sanaladi). Farq hujjati — kassa egasi (topshiruvchi)
--   nomidan, sanagan — topshirishni yozgan xodim; kassa egasi — qabul qiluvchi, kunning «boshqalar» ro'yxati bo'shatiladi (g6v-1).
--   Qayta yuborilsa — takror (o'zgarishsiz).
create or replace function public.kassa_handover_accept(p_id text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text; v_h public.cash_handovers%rowtype; v_d public.cash_days%rowtype; v_exp numeric; v_diff numeric;
  v_doc_id text; v_cnt_id text;
begin
  if not app.kassa_operator() then
    raise exception 'Ruxsat yo''q: smenani qabul qiluvchi kassir o''z hisobidan qabul qiladi' using errcode = '42501';
  end if;
  select h.desk into v_desk from public.cash_handovers h where h.id = p_id;
  if v_desk is null then raise exception 'Smena topshirish topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_h from public.cash_handovers h where h.id = p_id for update;
  if v_h."toUid" is distinct from v_uid then
    raise exception 'Smenani faqat qabul qiluvchi kassir — % — o''z hisobidan qabul qiladi', coalesce(v_h.names ->> v_h."toUid", v_h."toUid")
      using errcode = '42501', hint = 'kassa:handover_receiver';
  end if;
  if v_h.status = 'accepted' then
    return jsonb_build_object('ok', true, 'dup', true, 'handover', to_jsonb(v_h), 'count', (select to_jsonb(n) from public.cash_counts n where n.id = v_h."countId"),
                              'diff', v_h.diff, 'day', app.kassa_day_json(v_h."dayId"));
  end if;
  if v_h.status <> 'pending' then
    raise exception 'Smena topshirish bekor qilingan — topshiruvchi pulni qayta sanab, yangidan topshiradi' using errcode = 'P0001', hint = 'kassa:handover_state';
  end if;
  select * into v_d from public.cash_days d where d.id = v_h."dayId" for update;
  if v_d.status <> 'open' then raise exception 'Kassa kuni ochiq emas' using errcode = 'P0001', hint = 'kassa:no_open_day'; end if;
  v_exp := app.kassa_day_balance(v_d.id);
  if v_exp <> v_h.expected then
    raise exception 'Smena topshirilgandan keyin kassa qoldig''i o''zgargan (% → % so''m): topshirishni bekor qiling va pulni qayta sanang', trim_scale(v_h.expected), trim_scale(v_exp)
      using errcode = 'P0001', hint = 'kassa:handover_stale';
  end if;
  perform app.kassa_flag(true);
  -- state-2: topshirishda e'lon qilingan qurilma navbati yozuvlari (kutilayotganda order yozilmagan — o'zgarmagan) dalolatnomaga o'tadi
  select c.o_diff, c.o_doc_id, c.o_count_id into v_diff, v_doc_id, v_cnt_id
    from app.kassa_count_apply(v_h.desk, v_d.id, v_d.day, 'handover', v_h.counted, v_h."pendingSum", v_h."pendingRefs", null, v_h.denoms, v_h.commission,
                               v_h.note, v_uid, v_h."fromUid", v_h."byUid", v_h."toUid", v_h.id, v_h."molChange", v_h.blanks) c;
  update public.cash_handovers set status = 'accepted', "acceptedAt" = clock_timestamp(), "countId" = v_cnt_id, "diffDocId" = v_doc_id
   where id = v_h.id returning * into v_h;
  -- g6v-1: qabul sanashi hammasini hisobga oldi (farq hujjati suratida — topshiruvchi davrining «boshqalar» ro'yxati): yangi kassa egasi toza boshlaydi
  update public.cash_days set "cashierUid" = v_h."toUid", "cashierName" = app.kassa_names(array[v_h."toUid"]) ->> v_h."toUid", "othersUids" = '{}'::text[]
   where id = v_d.id;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", at, reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_d.id, v_h.desk, v_d.day, 'handover', v_uid, clock_timestamp(), nullif(v_h.note, ''),
            jsonb_build_object('step', 'accept', 'handoverId', v_h.id, 'fromUid', v_h."fromUid", 'toUid', v_h."toUid", 'countedBy', v_h."byUid",
                               'expected', v_exp, 'counted', v_h.counted, 'pendingSum', v_h."pendingSum", 'diff', v_diff, 'diffDocId', v_doc_id, 'countId', v_cnt_id));
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'dup', false, 'handover', to_jsonb(v_h), 'count', (select to_jsonb(n) from public.cash_counts n where n.id = v_cnt_id),
                            'diff', v_diff, 'diffDoc', case when v_doc_id is not null then app.kassa_doc_json(v_doc_id) end, 'day', app.kassa_day_json(v_d.id));
end $$;
revoke all on function public.kassa_handover_accept(text) from public, anon;
grant execute on function public.kassa_handover_accept(text) to authenticated;

-- Kutilayotgan smena topshirishni bekor qilish (state-6): topshiruvchi (kassa egasi yoki topshirishni yozgan xodim), qabul qiluvchi
--   («Rad etish» — summa mos emas va h.k.) yoki Direktor; sabab bilan. Kassa egasi o'zgarmaydi, hujjat yozilmaydi; kassa yana ishlaydi.
create or replace function public.kassa_handover_cancel(p_id text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text; v_h public.cash_handovers%rowtype; v_reason text := left(btrim(coalesce(p_reason, '')), 500); v_step text;
begin
  if not (app.kassa_operator() or app.is_admin()) then
    raise exception 'Ruxsat yo''q: smena topshirishni topshiruvchi, qabul qiluvchi yoki Direktor bekor qiladi' using errcode = '42501';
  end if;
  if length(v_reason) < 3 then raise exception 'Sababini yozing' using errcode = '22023', hint = 'kassa:reason'; end if;
  select h.desk into v_desk from public.cash_handovers h where h.id = p_id;
  if v_desk is null then raise exception 'Smena topshirish topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_h from public.cash_handovers h where h.id = p_id for update;
  if not (app.is_admin() or v_uid = v_h."byUid" or v_uid = v_h."toUid" or v_uid is not distinct from v_h."fromUid") then
    raise exception 'Kutilayotgan smena topshirishni topshiruvchi, qabul qiluvchi yoki Direktor bekor qiladi' using errcode = '42501', hint = 'kassa:handover_cancel';
  end if;
  if v_h.status = 'cancelled' then return jsonb_build_object('ok', true, 'dup', true, 'handover', to_jsonb(v_h)); end if;
  if v_h.status <> 'pending' then
    raise exception 'Smena allaqachon qabul qilingan — bekor qilinmaydi' using errcode = 'P0001', hint = 'kassa:handover_state';
  end if;
  v_step := case when v_uid = v_h."toUid" and v_uid <> v_h."byUid" and v_uid is distinct from v_h."fromUid" then 'reject' else 'cancel' end;
  perform app.kassa_flag(true);
  update public.cash_handovers set status = 'cancelled', "cancelledBy" = v_uid, "cancelledAt" = clock_timestamp(), "cancelReason" = v_reason
   where id = v_h.id returning * into v_h;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", at, reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_h."dayId", v_h.desk, v_h.day, 'handover', v_uid, clock_timestamp(), v_reason,
            jsonb_build_object('step', v_step, 'handoverId', v_h.id, 'fromUid', v_h."fromUid", 'toUid', v_h."toUid", 'counted', v_h.counted, 'diff', v_h.diff));
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'dup', false, 'handover', to_jsonb(v_h));
end $$;
revoke all on function public.kassa_handover_cancel(text, text) from public, anon;
grant execute on function public.kassa_handover_cancel(text, text) to authenticated;

-- ---------- Kunni tekshirish (CT-05): 2-ro'yxat yoki Direktor; tekshiruvchi ≠ yopuvchi, ≠ shu kun hujjat o'tkazganlar ----------
--   Yopuvchi — kunni hozir yopgan va qayta ochilishidan oldin yopgan har kim (g11, sec-2: yopish hodisasi bo'yicha).
--   crit-4: kunning nazorat ma'lumotini o'zgartirganlar ham tekshirmaydi — shu kun hujjatini bekor qilgan, shu kunning Z-hisobotini
--   kiritgan yoki tuzatgan (kassa_day_z; yopilgandan keyin ham, oldin ham), kunni qayta ochgan xodim, shu kungi smena topshirish-qabulida
--   qatnashgan xodim (state-6). Har holat o'z matni bilan (hint 'kassa:self_verify'); kunni boshqa 2-ro'yxat xodimi yoki Direktor tekshiradi.
--   Tekshirgan xodim ismi tekshirish paytidagi holatda muzlatiladi (sec-4). Kun hali bog'lanmagan yozuvlar bilan yopilgan bo'lsa (qurilma
--   navbati yozuvining kech kirim orderi hali kelmagan — state-2; «Q» blankalari — crit-3) — izoh majburiy (kassa:pending_note).
create or replace function public.kassa_day_verify(p_desk text, p_day date, p_papers boolean, p_note text default '') returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_d public.cash_days%rowtype;
  v_prev date; v_gaps jsonb; v_rec numeric; v_pay numeric; v_z jsonb; v_self text; v_pend jsonb;
begin
  if not (app.fin_list2() or app.is_admin()) then
    raise exception 'Ruxsat yo''q: kassa kunini Moliya menejeri / buxgalter yoki Direktor tekshiradi' using errcode = '42501';
  end if;
  if p_day is null then raise exception 'Kun ko''rsatilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_d from public.cash_days d where d.desk = v_desk and d.day = p_day for update;
  if not found then raise exception 'Kassa kuni topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if v_d.status = 'verified' then
    if v_d."verifiedBy" = v_uid then return jsonb_build_object('ok', true, 'dup', true, 'day', app.kassa_day_json(v_d.id)); end if;
    raise exception 'Bu kun allaqachon tekshirilgan' using errcode = 'P0001', hint = 'kassa:verified';
  end if;
  if v_d.status <> 'closed' then
    raise exception 'Kun hali yopilmagan — avval kassir sanab yopadi' using errcode = 'P0001', hint = 'kassa:not_closed';
  end if;
  select min(d.day) into v_prev from public.cash_days d where d.desk = v_desk and d.day < p_day and d.status <> 'verified';
  if v_prev is not null then
    raise exception 'Avval % kunini tekshiring (kunlar tartib bilan tekshiriladi)', to_char(v_prev, 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:verify_order';
  end if;
  -- (qayta ochish sanash farqi hujjatini ham qayta ochgan nomidan bekor qiladi — avval shu holat tekshiriladi)
  v_self := case when v_d."closedBy" = v_uid then 'Kunni o''zingiz yopgansiz'
                 -- g11 (sec-2): kunni qayta ochilishidan OLDIN yopgan xodim ham (qayta ochish "closedBy" ni bo'shatadi, yopish hodisasi qoladi)
                 when exists (select 1 from public.cash_day_events e where e."dayId" = v_d.id and e.kind = 'close' and e."byUid" = v_uid)
                   then 'Kunni o''zingiz yopgansiz (qayta ochilishidan oldin)'
                 when exists (select 1 from public.cash_docs c where c."dayId" = v_d.id and c."postedBy" = v_uid) then 'Shu kuni o''zingiz hujjat o''tkazgansiz'
                 when exists (select 1 from public.cash_day_events e where e."dayId" = v_d.id and e.kind = 'reopen' and e."byUid" = v_uid)
                   then 'Kunni o''zingiz qayta ochgansiz'
                 when exists (select 1 from public.cash_docs c where c."dayId" = v_d.id and c."voidedBy" = v_uid) then 'Shu kunning hujjatini o''zingiz bekor qilgansiz'
                 when exists (select 1 from public.cash_day_events e where e."dayId" = v_d.id and e.kind = 'zreport' and e."byUid" = v_uid)
                   then 'Shu kunning Z-hisobotini o''zingiz kiritgansiz yoki tuzatgansiz'
                 -- state-6: shu kungi smena topshirish sanashida qatnashgan (topshirgan, sanagan yoki qabul qilgan) — o'z sanashini tekshirmaydi
                 when exists (select 1 from public.cash_handovers h where h."dayId" = v_d.id and h.status = 'accepted'
                                and v_uid in (h."byUid", h."toUid", coalesce(h."fromUid", '')))
                   then 'Shu kuni smena topshirish-qabulida qatnashgansiz' end;
  if v_self is not null then
    raise exception '% — kunni o''zingiz tekshira olmaysiz: uni boshqa 2-ro''yxat xodimi (Moliya menejeri / buxgalter) yoki Direktor tekshiradi', v_self
      using errcode = '42501', hint = 'kassa:self_verify';
  end if;
  if not coalesce(p_papers, false) then
    raise exception 'Qog''oz hujjatlar va ilovalar olinganini tasdiqlang' using errcode = '22023', hint = 'kassa:papers';
  end if;
  -- state-2, crit-3 (Z dan oldin — Z farqi ko'pincha shundan): kun hali bog'lanmagan yozuvlar bilan yopilgan — e'lon qilingan qurilma
  --   navbati yozuvining kech kirim orderi hali kelmagan (yoki yozuv o'ylab topilgan) yoki «Q» blankalari (avtomatik bog'lanmaydi):
  --   tekshiruvchi sababini yozadi
  v_pend := app.kassa_day_pending(v_d.id);
  if ((v_pend ->> 'n')::int > 0 or (v_pend ->> 'paperCount')::int > 0) and length(btrim(coalesce(p_note, ''))) < 5 then
    raise exception 'Kun hali o''tkazilmagan yozuvlar bilan yopilgan: %. Qog''oz va kirim orderlari bilan solishtiring; izohda sababini yozing (kamida 5 belgi)',
      concat_ws('; ', case when (v_pend ->> 'n')::int > 0
                           then format('qurilma navbatidagi %s ta yozuvning (%s so''m) kirim orderi hali kelmagan', v_pend ->> 'n', trim_scale((v_pend ->> 'sum')::numeric)) end,
                      case when (v_pend ->> 'paperCount')::int > 0
                           then format('«Q» blankalari — %s ta, %s so''m (№: %s)', v_pend ->> 'paperCount', trim_scale((v_pend ->> 'paperSum')::numeric), v_pend ->> 'paperNos') end)
      using errcode = '22023', hint = 'kassa:pending_note';
  end if;
  -- Onlayn kassa Z-hisoboti (F1.26): kiritilmagan, «yo'q» deb belgilangan yoki tizim bilan mos emas — tekshiruvchi sababini yozadi
  v_z := app.kassa_z_state(v_d.id);
  if coalesce((v_z ->> 'applies')::boolean, false) and not coalesce((v_z ->> 'ok')::boolean, true)
     and length(btrim(coalesce(p_note, ''))) < 5 then
    raise exception 'Onlayn kassa Z-hisoboti %: izohda sababini yozing (kamida 5 belgi)',
      case when not coalesce((v_z ->> 'recorded')::boolean, false) then 'kiritilmagan'
           when coalesce((v_z ->> 'missing')::boolean, false) then 'yo''q deb belgilangan'
           else 'tizimdagi summalar bilan mos emas' end
      using errcode = '22023', hint = 'kassa:z_note';
  end if;
  v_gaps := app.kassa_gap_check(v_desk, extract(year from p_day)::int);
  if jsonb_array_length(v_gaps) > 0 then
    raise exception 'Hujjat raqamlarida nomuvofiqlik bor — tekshirish to''xtatildi: %', v_gaps::text using errcode = 'P0001', hint = 'kassa:gaps';
  end if;
  select coalesce(sum(c.amount) filter (where c.form = 'KO1'), 0), coalesce(sum(c.amount) filter (where c.form = 'KO2'), 0)
    into v_rec, v_pay from public.cash_docs c where c."dayId" = v_d.id and c.status = 'posted';
  if v_rec <> v_d.receipts or v_pay <> v_d.payouts or app.kassa_day_hash(v_d.id) is distinct from v_d.hash then
    raise exception 'Yopilgan kun ma''lumoti o''zgargan (jamlar yoki iz mos kelmadi) — Direktorga xabar bering' using errcode = 'P0001', hint = 'kassa:hash';
  end if;
  perform app.kassa_flag(true);
  update public.cash_days set status = 'verified', "verifiedBy" = v_uid, "verifiedAt" = now(), "verifyNote" = left(btrim(coalesce(p_note, '')), 500),
         "verifiedByName" = app.kassa_names(array[v_uid]) ->> v_uid
   where id = v_d.id;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", reason)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_d.id, v_desk, v_d.day, 'verify', v_uid, left(btrim(coalesce(p_note, '')), 500));
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'dup', false, 'day', app.kassa_day_json(v_d.id));
end $$;
revoke all on function public.kassa_day_verify(text, date, boolean, text) from public, anon;
grant execute on function public.kassa_day_verify(text, date, boolean, text) to authenticated;

-- ---------- Onlayn kassa Z-hisobotini kiritish / tuzatish (F1.26) ----------
--   Kunni yopishda kiritilmagan bo'lsa (kassir yo'q edi, hisobot keyin topildi) yoki xato yozilgan bo'lsa — kun tekshirilguncha.
--   p: desk, day ('YYYY-MM-DD'), z: {no, cash, card[, note]} | {missing: true, reason}. Tarix saqlanadi (oxirgi yozuv amalda).
create or replace function public.kassa_day_z(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_desk text; v_day date; v_d public.cash_days%rowtype; v_new boolean;
begin
  if not (app.kassa_operator() or app.is_admin() or app.is_finance_mgr()) then
    raise exception 'Ruxsat yo''q: Z-hisobotni kassir (kassir o''rniga — Direktor yoki Moliya menejeri) kiritadi' using errcode = '42501';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Ma''lumot yuborilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  v_desk := coalesce(nullif(btrim(coalesce(p ->> 'desk', '')), ''), 'main');
  begin
    if coalesce(p ->> 'day', '') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'x'; end if;
    v_day := (p ->> 'day')::date;
  exception when others then raise exception 'Kun (sana) ko''rsatilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end;
  perform app.kassa_lock_desk(v_desk);
  select * into v_d from public.cash_days d where d.desk = v_desk and d.day = v_day for update;
  if not found then raise exception 'Kassa kuni topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if v_d.status = 'verified' then
    raise exception 'Tekshirilgan kunning Z-hisoboti o''zgarmaydi' using errcode = 'P0001', hint = 'kassa:verified';
  end if;
  perform app.kassa_flag(true);
  v_new := app.kassa_z_put(v_d.id, p -> 'z', v_uid, v_d.status = 'closed');   -- yopilgan kunda — «yopilgandan keyin» belgisi (crit-4)
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'dup', not v_new, 'day', app.kassa_day_json(v_d.id));
end $$;
revoke all on function public.kassa_day_z(jsonb) from public, anon;
grant execute on function public.kassa_day_z(jsonb) to authenticated;

-- ---------- Qayta ochish (CT-06): FAQAT Direktor, sabab bilan, faqat oxirgi yopilgan (tekshirilmagan) kun ----------
--   Sanash farqi hujjati bekor qilinadi (raqami saqlanadi) — kun qayta sanab yopiladi; KO-4 varaqlari o'sha raqamlardan qayta beriladi.
create or replace function public.kassa_day_reopen(p_desk text, p_day date, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_d public.cash_days%rowtype;
  v_reason text := left(btrim(coalesce(p_reason, '')), 500);
begin
  if not app.is_admin() then raise exception 'Ruxsat yo''q: kassa kunini faqat Direktor qayta ochadi' using errcode = '42501'; end if;
  if length(v_reason) < 5 then raise exception 'Qayta ochish sababini yozing' using errcode = '22023', hint = 'kassa:reason'; end if;
  if p_day is null then raise exception 'Kun ko''rsatilmagan' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_d from public.cash_days d where d.desk = v_desk and d.day = p_day for update;
  if not found then raise exception 'Kassa kuni topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if v_d.status = 'open' then return jsonb_build_object('ok', true, 'dup', true, 'day', app.kassa_day_json(v_d.id)); end if;
  if v_d.status = 'verified' then
    raise exception 'Tekshirilgan kun qayta ochilmaydi (tuzatish — buxgalter storno hujjati bilan)' using errcode = '42501', hint = 'kassa:verified';
  end if;
  if exists (select 1 from public.cash_days d where d.desk = v_desk and d.day > p_day) then
    raise exception 'Faqat oxirgi kassa kuni qayta ochiladi (keyingi kunda hujjat bor)' using errcode = 'P0001', hint = 'kassa:reopen_last';
  end if;
  -- To'xtatilgan kassa yoki tayyorlangan qayta ishga tushirish (ishga-tushirish §9): oxirgi kun qayta ochilmaydi — qayta yopilsa kun oxiri
  --   o'zgarib, qayta ishga tushirish sanashi (farq dalolatnomasi) shu kun oxiridan hisoblangani bilan mos kelmay qolardi. Tuzatish —
  --   qayta ishga tushirish sanashida (farq dalolatnomasida) aks etadi.
  if exists (select 1 from public.cash_desks k where k.id = v_desk and not k."isTest" and (k."pausedAt" is not null or k."restartDay" > p_day)) then
    raise exception 'Kassa to''xtatilgan yoki qayta ishga tushirish tayyorlangan: % kassa kuni qayta ochilmaydi — farq qayta ishga tushirish sanashida (dalolatnomada) aks etadi (ishga-tushirish §9)',
      to_char(p_day, 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:reopen_paused';
  end if;
  -- Yopilgan davrdagi kun qayta ochilmaydi (qayta yopilishida farq hujjati o'zgarishi mumkin) — avval Direktor davrni qayta ochadi.
  --   (fin_org qatori FOR SHARE: bir vaqtda davr yopilayotgan bo'lsa — u tugaguncha kutib, yangi qulf bilan tekshiradi)
  if not exists (select 1 from public.cash_desks k where k.id = v_desk and k."isTest") then
    perform 1 from public.fin_org o where o.id = 'main' for share;
    perform app.fin_lock_check(p_day, 'Kassa kuni');
  end if;
  perform app.kassa_flag(true);
  update public.cash_days
     set status = 'open', receipts = null, payouts = null, closing = null, counted = null, diff = null, "diffDocId" = null, denoms = null,
         "pendingCount" = 0, "pendingSum" = 0, "pendingRefs" = '[]'::jsonb, "paperCount" = 0, "paperSum" = 0, "paperNos" = '',   -- state-2, crit-3
         "docCount" = null, "firstKo1" = null, "lastKo1" = null, "firstKo2" = null, "lastKo2" = null,
         "sheetFrom" = null, "sheetTo" = null, "sheetRows" = null, hash = null, "closedBy" = null, "closedAt" = null, "closeNote" = null, commission = null,
         "closedByName" = null,
         "reopenCount" = "reopenCount" + 1, "reopenedBy" = v_uid, "reopenedAt" = now(), "reopenReason" = v_reason
   where id = v_d.id;
  if v_d."diffDocId" is not null then
    -- Kamomad bo'yicha qaror qabul qilingan bo'lsa — qaror dalolatnomasi ham bekor bo'ladi (kun qayta sanaladi, qaror yangidan).
    update public.cash_docs set status = 'void', "voidedBy" = v_uid, "voidedAt" = now(), "voidReason" = 'Kun qayta ochildi: ' || v_reason
     where id = (select c."decisionDocId" from public.cash_docs c where c.id = v_d."diffDocId") and status = 'posted';
    update public.cash_docs set status = 'void', "voidedBy" = v_uid, "voidedAt" = now(), "voidReason" = 'Kun qayta ochildi: ' || v_reason
     where id = v_d."diffDocId" and status = 'posted';
  end if;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_d.id, v_desk, v_d.day, 'reopen', v_uid, v_reason,
            jsonb_build_object('closing', v_d.closing, 'counted', v_d.counted, 'diff', v_d.diff, 'diffDocId', v_d."diffDocId", 'hash', v_d.hash,
                               'closedBy', v_d."closedBy", 'closedAt', v_d."closedAt", 'sheetFrom', v_d."sheetFrom", 'sheetTo', v_d."sheetTo",
                               'pendingSum', v_d."pendingSum", 'pendingRefs', v_d."pendingRefs", 'paperCount', v_d."paperCount", 'paperSum', v_d."paperSum",
                               'paperNos', v_d."paperNos"));
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'dup', false, 'day', app.kassa_day_json(v_d.id));
end $$;
revoke all on function public.kassa_day_reopen(text, date, text) from public, anon;
grant execute on function public.kassa_day_reopen(text, date, text) to authenticated;

-- ---------- Kamomad bo'yicha Direktor qarori (PR-60): xodim zimmasiga (Dt 4730) yoki hisobdan chiqarish (Dt 9430), Kt 5910 ----------
--   «Xodim zimmasiga» — FAQAT xodim kartasiga (sec-4; tomon 'employee', ism kartadan — HR yuritadi; foydalanuvchi o'zi o'zgartiradigan
--   users.name hech qachon). p_party — Direktor tanlagan javobgar xodim kartasi ('teachers:<id>' / 'staff:<id>'). Berilmasa — standart
--   javobgar (sec-2): faqat kassa egasi pulni o'zi sanagan va kassaga boshqa hech kim tegmagan bo'lsa (g6v-1), uning kartasi
--   (app.kassa_shortage_default); aks holda (kassir o'rniga sanalgan, kassa egasi yo'q, boshqa xodim ham kassa orderi bilan ishlagan yoki
--   kartaga bog'lanmagan) — rad (kassa:shortage_party; sababi — app.kassa_shortage_why, g6v-3): Direktor javobgarni o'zi tanlaydi.
drop function if exists public.kassa_shortage_decide(text, text, text);   -- avvalgi ta'rif (javobgar tanlovisiz)
create or replace function public.kassa_shortage_decide(p_doc_id text, p_decision text, p_note text default '', p_party text default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text; v_doc public.cash_docs%rowtype; v_act text; v_ref text; v_snap jsonb;
  v_note text := left(btrim(coalesce(p_note, '')), 500); v_party jsonb; v_pick text := nullif(btrim(coalesce(p_party, '')), '');
begin
  if not app.is_admin() then raise exception 'Ruxsat yo''q: kamomad bo''yicha qarorni faqat Direktor qabul qiladi' using errcode = '42501'; end if;
  if coalesce(p_decision, '') not in ('employee', 'writeoff') then
    raise exception 'Qaror noto''g''ri (xodim zimmasiga / hisobdan chiqarish)' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  if length(v_note) < 5 then raise exception 'Qaror asosini yozing' using errcode = '22023', hint = 'kassa:reason'; end if;
  select c.desk into v_desk from public.cash_docs c where c.id = p_doc_id;
  if v_desk is null then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_doc from public.cash_docs c where c.id = p_doc_id for update;
  if v_doc.op <> 'out_shortage' or v_doc.status <> 'posted' then
    raise exception 'Bu hujjat — amaldagi kamomad hujjati emas' using errcode = 'P0001', hint = 'kassa:bad_status';
  end if;
  if v_doc.decision is not null then
    if v_doc.decision = p_decision and (p_decision <> 'employee' or v_pick is null
         or v_pick = (select a."partyId" from public.cash_docs a where a.id = v_doc."decisionDocId")) then
      return app.kassa_doc_json(p_doc_id) || jsonb_build_object('ok', true, 'dup', true);
    end if;
    raise exception 'Bu kamomad bo''yicha qaror allaqachon qabul qilingan' using errcode = 'P0001', hint = 'kassa:decided';
  end if;
  v_snap := coalesce(v_doc."sourceSnapshot", '{}'::jsonb);
  if p_decision = 'employee' then
    v_ref := coalesce(v_pick, app.kassa_shortage_default(v_snap));
    if v_ref is null then
      raise exception '%', coalesce(app.kassa_shortage_why(v_snap), 'Standart javobgar aniqlanmadi') || ' — javobgar xodim kartasini tanlang'
        using errcode = '22023', hint = 'kassa:shortage_party';
    end if;
    -- karta kassa_doc_build ichida tekshiriladi (app.kassa_party: 'teachers:<id>' / 'staff:<id>', mavjud bo'lishi shart); ism — kartadan
    v_party := jsonb_build_object('partyType', 'employee', 'partyId', v_ref);
  else
    v_party := jsonb_build_object('partyType', 'other', 'partyName', 'Kassa kamomadi (hisobdan chiqarildi)');
  end if;
  perform app.kassa_flag(true);
  select b.o_id into v_act from app.kassa_doc_build(v_party || jsonb_build_object(
      'desk', v_desk, 'op', 'nc_shortage_dec', 'amount', v_doc.amount, 'clientRef', 'shdec_' || p_doc_id,
      'basis', 'Direktor qarori: KO-2 № ' || v_doc.no || ', ' || to_char(v_doc."businessDay", 'DD.MM.YYYY'), 'note', v_note,
      'sourceTable', 'cash_docs', 'sourceId', p_doc_id,
      'sourceSnapshot', jsonb_strip_nulls(jsonb_build_object('cashierUid', v_snap ->> 'cashierUid', 'countedBy', v_snap ->> 'countedBy', 'kind', v_snap ->> 'kind',
                                                             'others', v_snap -> 'others',
                                                             'defaultParty', app.kassa_shortage_default(v_snap), 'picked', v_pick is not null)),
      'lines', jsonb_build_array(jsonb_build_object('debit', case when p_decision = 'employee' then '4730' else '9430' end, 'credit', '5910',
                                                    'amount', v_doc.amount, 'articleId', case when p_decision = 'employee' then 'OP-22' else 'EX-45' end))),
    'ACT', v_uid, true) b;
  perform app.kassa_act_post(v_act, v_uid, app.fin_today());
  update public.cash_docs set decision = p_decision, "decidedBy" = v_uid, "decidedAt" = now(), "decisionNote" = v_note, "decisionDocId" = v_act
   where id = p_doc_id;
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", reason, data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), v_doc."dayId", v_desk, v_doc."businessDay", 'decision', v_uid, v_note,
            jsonb_strip_nulls(jsonb_build_object('docId', p_doc_id, 'decision', p_decision, 'actId', v_act, 'amount', v_doc.amount,
                                                 'partyId', case when p_decision = 'employee' then v_ref end)));
  perform app.kassa_flag(false);
  return app.kassa_doc_json(p_doc_id) || jsonb_build_object('ok', true, 'dup', false, 'act', app.kassa_doc_json(v_act));
end $$;
revoke all on function public.kassa_shortage_decide(text, text, text, text) from public, anon;
grant execute on function public.kassa_shortage_decide(text, text, text, text) to authenticated;

-- ---------- Bankka topshirish (inkassatsiya) jadvali va kassa limiti tavsiyasi (Sh-8 B15) ----------
--   Buxgalter (2026-11-26): naqd pul har kuni emas, har juma bankka topshiriladi; egasi qarori (2026-11-26): shu tartib — standart, kassa
--   limiti bank bilan kelishiladi (⚙ Sozlamalar — «Kassa limiti»; tizim faqat ogohlantiradi, FD-22). Jadval — fin_org.extra:
--   depositDays — ISO hafta kunlari (1 — dushanba … 7 — yakshanba; kalit yo'q — [5], juma; bo'sh massiv — jadval yo'q), depositKeep —
--   topshirilgandan keyin kassada qoldiriladigan summa (maydalik; yo'q — 0). Topshirish — «Bankka topshirish» chiqim orderi (out_bank).
create or replace function app.kassa_deposit_cfg(out days int[], out keep numeric)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select array_agg((x #>> '{}')::int order by (x #>> '{}')::int)
                     from jsonb_array_elements(case when jsonb_typeof(o.extra -> 'depositDays') = 'array' then o.extra -> 'depositDays' else '[5]'::jsonb end) x
                    where (x #>> '{}') ~ '^[1-7]$'), '{}'::int[]),
         coalesce(case when (o.extra ->> 'depositKeep') ~ '^[0-9]+(\.[0-9]+)?$' then (o.extra ->> 'depositKeep')::numeric end, 0)
    from public.fin_org o where o.id = 'main'
$$;
revoke all on function app.kassa_deposit_cfg() from public, anon, authenticated;
-- Kassa limiti tavsiyasi (bankka ariza uchun; faqat tavsiya — limitni bank belgilaydi): oxirgi 92 kundagi (bugungisiz) naqd tushum (kirim
--   orderlarining naqd qatorlari; bankdan olingan naqd, yo'ldagi pul va o'z hisoblaridan o'tkazma — yo'q) / shu davrdagi kassa kunlari
--   (tushum qaysi kunlardan olingan bo'lsa — o'sha kunlar; kecha yopilmay qolgan kun ham) × topshirish oralig'i (5 ish kunlik hafta /
--   jadvaldagi kunlar soni, yuqoriga; jadval yo'q — 1 kun), mingga yuqoriga yaxlitlangan.
create or replace function app.kassa_limit_hint(p_desk text, p_days int[]) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  with t as materialized (select app.fin_today() as d),   -- bir marta: shart ichida har qator uchun qayta chaqirilmasin (indeks ham ishlaydi)
       r as (select coalesce(sum(l.amount), 0) as s
               from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
              where c.desk = p_desk and c.form = 'KO1' and c.status = 'posted' and l.cash and l.credit not in ('5110', '5710', '5530')
                and c."businessDay" between (select t.d from t) - 92 and (select t.d from t) - 1),
       d as (select count(*) as n from public.cash_days x
              where x.desk = p_desk and x.day between (select t.d from t) - 92 and (select t.d from t) - 1),
       v as (select r.s, d.n, case when d.n > 0 then round(r.s / d.n) else 0 end as avg_,
                    case when cardinality(coalesce(p_days, '{}'::int[])) = 0 then 1 else ceil(5.0 / cardinality(p_days))::int end as iv
               from r, d)
  select jsonb_build_object('receipts', v.s, 'days', v.n, 'avgDaily', v.avg_, 'interval', v.iv, 'suggest', ceil(v.avg_ * v.iv / 1000.0) * 1000)
    from v
$$;
revoke all on function app.kassa_limit_hint(text, int[]) from public, anon, authenticated;

-- ---------- O'qish: «Kassa» kun kartasi ----------
create or replace function public.kassa_state(p_desk text default 'main') returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_today date := app.fin_today();
  v_k public.cash_desks%rowtype; v_o public.fin_org%rowtype; v_open public.cash_days%rowtype; v_last public.cash_days%rowtype;
  v_block text; v_bal numeric; v_l2 boolean := app.fin_list2(); v_dir boolean := app.is_admin(); v_op boolean := app.kassa_operator();
  v_paused boolean; v_restart jsonb; v_per jsonb; v_cards text[] := app.kassa_user_cards(v_uid); v_ho public.cash_handovers%rowtype;
  -- 2-ro'yxat xodimlarining kartalari (faqat Direktorga): ularga beriladigan pulning 2-ro'yxat bosqichini Direktor imzolaydi (sec-1)
  v_l2cards text[] := case when app.is_admin() then array(select distinct x from public.users u cross join lateral unnest(app.kassa_user_cards(u.id)) x
                                                           where u.role in ('finance_mgr', 'accountant') order by 1) else '{}'::text[] end;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select * into v_k from public.cash_desks k where k.id = v_desk;
  if not found then raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:bad_desk'; end if;
  select * into v_o from public.fin_org o where o.id = 'main';
  select * into v_open from public.cash_days d where d.desk = v_desk and d.status = 'open';
  select * into v_last from public.cash_days d where d.desk = v_desk and d.status <> 'open' order by d.day desc limit 1;
  v_bal := app.kassa_desk_balance(v_desk);
  v_per := app.kassa_periods(v_desk);
  v_ho := app.kassa_handover_pending(v_desk);   -- state-6: kutilayotgan smena topshirish (qabul qilinguncha hujjat yozilmaydi)
  -- To'xtatilgan kassa va tayyorlangan (hali boshlanmagan) qayta ishga tushirish (ishga-tushirish §9; ui-5); «stale» — sanashdan keyin
  --   kiritilgan, sanasi qayta ishga tushirish kunidan oldingi kassa hujjatisiz naqd yozuvlar (g4v-2: bo'lsa — qayta sanash kerak)
  v_paused := not v_k."isTest" and v_k."pausedAt" is not null;
  if v_open.id is null and v_last.id is not null and v_k."restartDay" > v_last.day then
    v_restart := jsonb_build_object('day', v_k."restartDay", 'amount', v_k."restartAmount", 'prevDay', v_last.day, 'prevClosing', v_last.closing,
                                    'delta', v_k."restartAmount" - v_last.closing, 'docId', v_k."restartDocId",
                                    'docNo', (select c.no from public.cash_docs c where c.id = v_k."restartDocId" and c.status = 'posted'),
                                    'countedAt', v_k."restartAt", 'stale', app.kassa_restart_stale(v_desk));
  end if;
  if v_open.id is not null then
    -- g11 (sql-1): to'xtatilgan kassada ochiq kun qolgan bo'lsa ham (to'xtatish shartlari himoyasi; eski holat) hujjat yozilmaydi —
    --   sabab 'paused' birinchi (kassa_resolve_day ham shunday rad etadi); kunni sanab yopish mumkin («Kunni yopish» tugmasi ochiq kunga qarab)
    v_block := case when v_paused then 'paused' when v_ho.id is not null then 'handover' when v_open.day < v_today then 'prev_open'
                    when v_open.day > v_today then 'clock' end;
  else
    v_block := case when v_paused then 'paused'
                    when v_restart is not null and v_today < v_k."restartDay" then 'restart'
                    -- g4v-2: qayta ishga tushirish kuni keldi, lekin sanashdan keyin kassa hujjatisiz naqd yozuv bor — birinchi kun ochilmaydi
                    when v_restart is not null and coalesce((v_restart #>> '{stale,n}')::int, 0) > 0 then 'restart_recount'
                    when v_last.id is null and (v_k."startDay" is null or v_k."openingAmount" is null or v_today < v_k."startDay") then 'not_started'
                    when v_last.day = v_today then 'day_closed' when v_last.day > v_today then 'clock' end;
  end if;
  return jsonb_build_object(
    'desk', jsonb_build_object('id', v_k.id, 'name', v_k.name, 'isTest', v_k."isTest", 'active', v_k.active, 'startDay', v_k."startDay",
                               'openingAmount', v_k."openingAmount", 'started', exists (select 1 from public.cash_days d where d.desk = v_desk),
                               'pausedAt', case when v_paused then v_k."pausedAt" end,
                               'pausedDay', case when v_paused then (v_k."pausedAt" at time zone 'Asia/Tashkent')::date end,
                               'restart', v_restart,
                               -- kassa ishlamagan kunlar (g4v-1; app.kassa_pre_day bilan bir xil): birinchi ishga tushgan kundan oldin va
                               --   to'xtatilgan davrlar (after < kun < before) — Direktorning kassa hujjatisiz naqd yozuv oynalari shundan
                               'firstDay', v_per -> 'first', 'gaps', coalesce(v_per -> 'gaps', '[]'::jsonb)),
    'today', v_today, 'now', app.fin_now(),
    'openDay', case when v_open.id is not null then app.kassa_day_json(v_open.id) end,
    'lastDay', case when v_last.id is not null then app.kassa_day_json(v_last.id) end,
    -- state-6: kutilayotgan smena topshirish — qabul qiluvchiga «Smenani qabul qilish», topshiruvchi va Direktorga «Bekor qilish»
    'handover', case when v_ho.id is not null then to_jsonb(v_ho) end,
    'balance', v_bal,
    'canPost', v_block is null, 'blockReason', v_block,
    'pending', jsonb_build_object(
      -- sec-1: o'z kartasiga beriladigan pulni boshqa 2-ro'yxat xodimi tasdiqlaydi — bu xodimning navbatida yo'q; 2-ro'yxat xodimiga
      --   beriladigan pulning 2-ro'yxat bosqichi — Direktor navbatida ham (kassa_doc_approve). F2.6: avans hisobotini kirituvchidan boshqa
      --   2-ro'yxat xodimi yoki Direktor tasdiqlaydi (hisobdorning o'zi emas) — Direktor navbatida ham (app.kassa_adv_approve)
      'toApprove', (select count(*) from public.cash_docs c where c.desk = v_desk and c.status = 'draft'
                      and ((v_l2 and c."needsList2" and c."approvedBy" is null and c."requestedBy" is distinct from v_uid
                            and not (c."partyType" = 'employee' and c."partyId" = any(v_cards)))
                        or (v_dir and c."needsDirector" and c."dirApprovedBy" is null)
                        or (v_dir and c."needsList2" and c."approvedBy" is null and c."requestedBy" is distinct from v_uid
                            and c."partyType" = 'employee' and c."partyId" = any(v_l2cards))
                        or (v_dir and c.op = 'nc_adv_report' and c."requestedBy" is distinct from v_uid
                            and not (c."partyId" = any(v_cards))))),
      'waiting', (select count(*) from public.cash_docs c where c.desk = v_desk and c.status = 'draft'),
      -- F2.13: Direktor qarorini kutayotgan qayta tasnif so'rovlari (so'ragan o'zi emas — kassa-fix.sql: kassa_fix_decide)
      'fixToApprove', case when v_dir then (select count(*) from public.cash_doc_fixes f where f.desk = v_desk and f.status = 'pending'
                                                                                              and f."requestedBy" is distinct from v_uid) else 0 end,
      'toPay', (select count(*) from public.cash_docs c where c.desk = v_desk and c.status = 'approved'),
      'toPaySum', (select coalesce(sum(c.amount), 0) from public.cash_docs c where c.desk = v_desk and c.status = 'approved' and c.form = 'KO2'),
      -- CT-26: Direktor tasdiqlagan qaytarish 1 kundan ortiq berilmay turibdi
      'refundsLate', (select count(*) from public.cash_docs c where c.desk = v_desk and c.op = 'out_refund' and c.status = 'approved'
                        and c."dirApprovedAt" < app.fin_now() - interval '1 day')),
    'unverifiedDays', (select count(*) from public.cash_days d where d.desk = v_desk and d.status = 'closed'),
    'undecidedShortages', (app.kassa_undecided(v_desk) ->> 'n')::int,
    'smallShortages', (app.kassa_undecided(v_desk) ->> 'small')::int,   -- reliz 71: bir qadamdan (500 so'm) kichik — ogohlantirish emas
    'cashStep', app.kassa_step(),
    'accOverdue', app.kassa_acc_overdue(v_desk, v_today),   -- eslatma (F1.24): avans hisoboti muddati o'tgan hisobdorlar
    'limit', jsonb_build_object('cashLimit', v_o."cashLimit", 'set', v_o."cashLimit" > 0, 'exceeded', v_o."cashLimit" > 0 and coalesce(v_bal, 0) > v_o."cashLimit"),
    -- Sh-8 B15: bankka topshirish kuni (bugun jadvalda bo'lsa — eslatma; bugun topshirilgan bo'lsa — yo'q), topshiriladigan summa (qoldiq −
    --   qoldiriladigan), kassa limiti tavsiyasi (bankka ariza uchun)
    'deposit', (select jsonb_build_object('days', to_jsonb(coalesce(dc.days, '{}'::int[])), 'keep', coalesce(dc.keep, 0),
                                          'today', extract(isodow from v_today)::int = any(coalesce(dc.days, '{}'::int[])),
                                          -- reliz 71: qo'lda topshiriladigan summa — naqd qadamiga pastga yaxlitlangan (12 345 003 emas, 12 345 000)
                                          'amount', (select greatest(0, case when t.st > 0 then floor((coalesce(v_bal, 0) - coalesce(dc.keep, 0)) / t.st) * t.st
                                                                             else coalesce(v_bal, 0) - coalesce(dc.keep, 0) end) from (select app.kassa_step() as st) t),
                                          'doneToday', exists (select 1 from public.cash_docs c where c.desk = v_desk and c.op = 'out_bank'
                                                                  and c.status = 'posted' and c."businessDay" = v_today),
                                          'limitHint', app.kassa_limit_hint(v_desk, dc.days))
                  from app.kassa_deposit_cfg() dc),
    't1', v_o.t1, 'l1', v_o.l1, 'kassaGoLive', v_o."kassaGoLive", 'printLang', v_o."printLang", 'lockedThrough', v_o."lockedThrough",
    'zCheck', app.kassa_z_check(),   -- reliz 63: Z-hisobot tekshiruvi yoqilganmi; o'chirilgan bo'lsa — qaysi kundan
    'counters', (select coalesce(jsonb_object_agg(k.series, k."lastNo"), '{}'::jsonb) from public.doc_counters k
                  where k.desk = v_desk and k.year = extract(year from v_today)::int),
    -- kindConfirm — kontragent turini tasdiqlay oladi (buxgalter, Direktor; sec-3); cards — bog'langan xodim kartalari (sec-1: o'ziga beriladigan
    --   pulni tasdiqlamaydi — sahifa tugmani ko'rsatmaydi, server ham rad etadi); l2Cards — Direktorga: 2-ro'yxat xodimlarining kartalari
    --   (ularga beriladigan pulning 2-ro'yxat bosqichini Direktor imzolaydi); l2Solo — Direktorga: 2-ro'yxatdagi yagona faol xodim (uning o'z
    --   so'rovini Direktor tasdiqlaydi); name — joriy foydalanuvchining kassadagi ismi
    --   (app.kassa_user_label — email EMAS; ui-10: jurnalga yozilmaydigan chop etishlar ostidagi «chop etdi»)
    'me', jsonb_build_object('uid', v_uid, 'operator', v_op, 'list2', v_l2, 'director', v_dir, 'kindConfirm', v_dir or app.is_accountant(),
                             'cards', to_jsonb(v_cards), 'l2Cards', to_jsonb(v_l2cards),
                             'l2Solo', case when v_dir then app.kassa_l2_solo() end, 'name', app.kassa_names(array[v_uid]) ->> v_uid),
    'accRead', app.acc_read(),   -- F1.21: buxgalterning «To‘lovlar» / «Buxgalteriya» bo'limlari (fin-rights.sql «fin_rights_on»)
    'version', app.kassa_version());   -- modul relizi (fin-version.sql): sahifa o'zi kutgani bilan solishtiradi
end $$;
revoke all on function public.kassa_state(text) from public, anon;
grant execute on function public.kassa_state(text) to authenticated;

-- ---------- Kunlik hisobot (RP-02) bloklari ----------
-- Tomonning asosiy nomi — KALIT bo'yicha (CT-22): o'quvchi, xodim, kontragent ma'lumotnomadan. Topilmasa — NULL.
create or replace function app.kassa_party_label(p_type text, p_id text) returns text
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v text; v_coll text; v_row text;
begin
  if p_id is null or p_type is null then return null; end if;
  if p_type = 'student' then
    select s.name into v from public.students s where s."studentId" = p_id or s.id = p_id order by (s."studentId" = p_id) desc limit 1;
  elsif p_type = 'employee' then
    v_coll := split_part(p_id, ':', 1); v_row := substr(p_id, length(v_coll) + 2);
    if v_coll = 'teachers' then select t.name into v from public.teachers t where t.id = v_row;
    elsif v_coll = 'staff' then select x.name into v from public.staff x where x.id = v_row;
    end if;
  elsif p_type in ('counterparty', 'bank', 'founder') then
    select c.name into v from public.fin_counterparties c where c.id = p_id;
  end if;
  return nullif(btrim(coalesce(v, '')), '');
end $$;
revoke all on function app.kassa_party_label(text, text) from public, anon, authenticated;

-- Kun bo'yicha jamlanmalar (faqat o'tkazilgan hujjatlar, faqat naqd qatorlar):
--   byParty   — «kimdan / kimga qancha»: tomon KALITI bo'yicha (tur + kod); «boshqa» — yozilgan nom bo'yicha; tizim hujjati — alohida;
--   byArticle — statiya va korrespondent hisobvaraq bo'yicha; "transfer" — ichki o'tkazma (bank 5110 / yo'ldagi pul 5710):
--               daromad ham, xarajat ham emas;
--   transfers — bankdan olingan va bankka topshirilgan naqd pul.
create or replace function app.kassa_day_blocks(p_day_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object(
    'byParty', coalesce((select jsonb_agg(jsonb_build_object('form', x.form, 'partyType', x.ptype, 'partyId', x.pid, 'name', x.name,
                                                             'ops', x.ops, 'count', x.n, 'amount', x.amount)
                                          order by x.form, x.amount desc, x.name, x.pid)
                           from (select c.form, coalesce(c."partyType", case when c."isSystem" then 'system' else 'none' end) as ptype,
                                        c."partyId" as pid,
                                        coalesce(app.kassa_party_label(max(c."partyType"), c."partyId"), max(c."partyName"), '') as name,
                                        to_jsonb(array_agg(distinct c.op order by c.op)) as ops, count(*) as n, sum(c.amount) as amount
                                   from public.cash_docs c
                                  where c."dayId" = p_day_id and c.status = 'posted' and c.form in ('KO1', 'KO2')
                                  group by c.form, 2, c."partyId",
                                           case when c."partyId" is null then lower(regexp_replace(btrim(c."partyName"), '\s+', ' ', 'g')) end) x), '[]'::jsonb),
    'byArticle', coalesce((select jsonb_agg(jsonb_build_object('form', x.form, 'articleId', x."articleId", 'kind', a.kind, 'nameUz', a."nameUz",
                                                               'nameRu', a."nameRu", 'debit', x.debit, 'credit', x.credit, 'amount', x.amount,
                                                               'transfer', x.transfer)
                                            order by x.form, x."articleId", x.debit, x.credit)
                             from (select c.form, l."articleId", l.debit, l.credit, sum(l.amount) as amount,
                                          (case when c.form = 'KO1' then l.credit else l.debit end) in ('5110', '5710') as transfer
                                     from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
                                    where c."dayId" = p_day_id and c.status = 'posted' and c.form in ('KO1', 'KO2') and l.cash
                                    group by c.form, l."articleId", l.debit, l.credit) x
                             left join public.fin_articles a on a.id = x."articleId"), '[]'::jsonb),
    'transfers', (select jsonb_build_object(
                    'inCount', count(distinct c.id) filter (where c.form = 'KO1'), 'inAmount', coalesce(sum(l.amount) filter (where c.form = 'KO1'), 0),
                    'outCount', count(distinct c.id) filter (where c.form = 'KO2'), 'outAmount', coalesce(sum(l.amount) filter (where c.form = 'KO2'), 0))
                    from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
                   where c."dayId" = p_day_id and c.status = 'posted' and c.form in ('KO1', 'KO2') and l.cash
                     and (case when c.form = 'KO1' then l.credit else l.debit end) in ('5110', '5710')))
$$;
revoke all on function app.kassa_day_blocks(text) from public, anon, authenticated;

-- ---------- O'qish: kassa kitobi varag'i (KO-4) va kunlik hisobot (RP-02) uchun kun ma'lumoti ----------
--   KO-4 ham, kunlik hisobot ham SHU javobdan tuziladi — jamlari bir xil bo'lishi shundan (F1.15 qabul mezoni: RP-02 = KO-4).
--   channels — shu kunda barcha usullar bo'yicha tushgan o'quv to'lovlari (to'lovlar jadvalidan; MA'LUMOT uchun — naqd bo'lmaganlari
--   kassa kitobiga kirmaydi); pending / limit — hisobot olingan paytdagi holat.
create or replace function public.kassa_day_book(p_desk text, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_id text; v_uids text[]; v_test boolean; v_limit numeric; v_end numeric;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select d.id into v_id from public.cash_days d where d.desk = v_desk and d.day = p_day;
  if v_id is null then return jsonb_build_object('ok', true, 'day', null, 'docs', '[]'::jsonb, 'counts', '[]'::jsonb, 'events', '[]'::jsonb, 'names', '{}'::jsonb); end if;
  select array_agg(distinct x) into v_uids from (
      select unnest(array[c."requestedBy", c."approvedBy", c."dirApprovedBy", c."postedBy", c."voidedBy", c."createdBy", c."decidedBy"]) as x
        from public.cash_docs c where c."dayId" = v_id
      union all
      select unnest(array[d."cashierUid", d."openedBy", d."closedBy", d."verifiedBy", d."reopenedBy"]) from public.cash_days d where d.id = v_id
      union all
      select unnest(array[n."byUid", n."fromUid", n."toUid", n."cashierUid"]) from public.cash_counts n where n."dayId" = v_id
      union all
      select unnest(array[h."byUid", h."fromUid", h."toUid", h."cancelledBy"]) from public.cash_handovers h where h."dayId" = v_id
      union all
      select e."byUid" from public.cash_day_events e where e."dayId" = v_id) q
   where x is not null;
  v_test := coalesce((select k."isTest" from public.cash_desks k where k.id = v_desk), false);
  select o."cashLimit" into v_limit from public.fin_org o where o.id = 'main';
  select case when d.status = 'open' then app.kassa_day_balance(d.id) else d.closing end into v_end from public.cash_days d where d.id = v_id;
  return jsonb_build_object('ok', true,
    'isTest', v_test,
    'names', app.kassa_names(v_uids),
    'day', app.kassa_day_json(v_id),
    'docs', coalesce((select jsonb_agg(app.kassa_doc_json(c.id) order by c."postedAt", c.form, c.no)
                        from public.cash_docs c where c."dayId" = v_id and c.status in ('posted', 'void')), '[]'::jsonb),
    'counts', coalesce((select jsonb_agg(to_jsonb(n) order by n.at) from public.cash_counts n where n."dayId" = v_id), '[]'::jsonb),
    -- smena topshirishlar (state-6): kutilayotgan, qabul qilingan, bekor qilingan / rad etilgan — kun varag'i va kamomad qarori uchun
    'handovers', coalesce((select jsonb_agg(to_jsonb(h) order by h."createdAt", h.id) from public.cash_handovers h where h."dayId" = v_id), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(to_jsonb(e) order by e.at) from public.cash_day_events e where e."dayId" = v_id), '[]'::jsonb))
    || app.kassa_day_blocks(v_id)
    || jsonb_build_object(
    -- F3.1: kanal summasi — sof (shu kuni tushgan − shu kuni provayder qaytargan); count — tushgan to'lovlar soni, rev / revAmount —
    --   qaytarilganlar soni va summasi (manfiy). Avval qaytarilgan to'lov tushgan kunidan orqaga «yo'qolardi».
    'channels', case when v_test then '[]'::jsonb else
                  coalesce((select jsonb_agg(jsonb_build_object('provider', z.provider, 'count', z.n, 'amount', z.s, 'rev', z.rn, 'revAmount', z.rs)
                                             order by z.s desc, z.provider)
                              from (select r.provider, count(*) filter (where r.amount > 0) as n, sum(r.amount) as s,
                                           count(*) filter (where r.amount < 0) as rn, coalesce(sum(r.amount) filter (where r.amount < 0), 0) as rs
                                      from app.fin_receipts(p_day, p_day) r
                                     where not exists (select 1 from public.payments o where o.id = r.id and coalesce(o.raw ->> 'backfill', '') = 'true')   -- old-pay.sql
                                     group by r.provider) z), '[]'::jsonb) end,
    'pending', (select jsonb_build_object(
                  'waiting', count(*) filter (where c.status = 'draft'), 'waitingSum', coalesce(sum(c.amount) filter (where c.status = 'draft'), 0),
                  'toPay', count(*) filter (where c.status = 'approved'), 'toPaySum', coalesce(sum(c.amount) filter (where c.status = 'approved'), 0))
                  from public.cash_docs c where c.desk = v_desk and c.status in ('draft', 'approved')),
    'limit', jsonb_build_object('cashLimit', coalesce(v_limit, 0), 'set', coalesce(v_limit, 0) > 0,
                                'exceeded', coalesce(v_limit, 0) > 0 and coalesce(v_end, 0) > v_limit));
end $$;
revoke all on function public.kassa_day_book(text, date) from public, anon;
grant execute on function public.kassa_day_book(text, date) to authenticated;

-- ---------- Kassa kitobi: yil muqovasi va varaqlar guvohnomasi (F2.12, reliz 21) ----------
--   Kassa kitobi varaqlari raqamlanadi, ip o'tkaziladi va muhr bilan mahkamlanadi; varaqlar soni rahbar va bosh buxgalter imzosi bilan
--   tasdiqlanadi (guvohnoma). Elektron kitobda varaq — kun yopilganda chop etiladigan KO-4 varaqlari (kassa_day_close: "sheetFrom" /
--   "sheetTo", yil ichida uzluksiz; 1-nusxa kitobda qoladi). Yil oxirida 1-nusxalar muqova bilan tikiladi — shu funksiya muqova va
--   guvohnoma uchun ma'lumot beradi. To'liq emas belgilari (ekranda va bosmada): yil tugamagan, ochiq (yopilmagan) kun, raqamlar
--   uzluksiz emas (kassa-checks 15-band bilan bir qoida).
create or replace function public.kassa_book_cover(p_desk text, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_k public.cash_desks%rowtype; v_today date := app.fin_today();
  v jsonb;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  if p_year is null or p_year < 2000 or p_year > extract(year from v_today)::int then
    raise exception 'Yil noto''g''ri: %', coalesce(p_year::text, '—') using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  select * into v_k from public.cash_desks k where k.id = v_desk;
  if not found then raise exception 'Kassa topilmadi: %', v_desk using errcode = '22023', hint = 'kassa:bad_input'; end if;
  with d as (select x.* from public.cash_days x where x.desk = v_desk and x.day >= make_date(p_year, 1, 1) and x.day < make_date(p_year + 1, 1, 1)),
       c as (select d.*, lag(d."sheetTo") over (order by d.day) as prev_to from d where d.status <> 'open'),
       g as (select c.day from c where c."sheetFrom" is distinct from coalesce(c.prev_to, 0) + 1
                                    or (c."sheetTo" - c."sheetFrom" + 1) is distinct from greatest(1, ceil(c."docCount"::numeric / nullif(c."sheetRows", 0))::int)),
       n as (select x.series, min(x.no) as f, max(x.no) as l, count(*) as cnt from public.cash_docs x
              where x.desk = v_desk and x.year = p_year and x.no is not null and x.series in ('KO1', 'KO2') group by x.series)
  select jsonb_build_object('ok', true, 'desk', v_desk, 'deskName', v_k.name, 'isTest', coalesce(v_k."isTest", false), 'year', p_year,
           'yearEnded', p_year < extract(year from v_today)::int,
           'firstDay', (select min(d.day) from d), 'lastDay', (select max(d.day) from d),
           'days', (select count(*) from d), 'closedDays', (select count(*) from c),
           'openDays', coalesce((select jsonb_agg(d.day order by d.day) from d where d.status = 'open'), '[]'::jsonb),
           'sheetFrom', (select min(c."sheetFrom") from c), 'sheetTo', (select max(c."sheetTo") from c),
           'sheets', (select coalesce(sum(c."sheetTo" - c."sheetFrom" + 1), 0) from c),   -- tikiladigan varaqlar (har kun — o'z varaqlari)
           'gaps', coalesce((select jsonb_agg(g.day order by g.day) from g), '[]'::jsonb),
           'ko1', (select jsonb_build_object('first', n.f, 'last', n.l, 'count', n.cnt) from n where n.series = 'KO1'),
           'ko2', (select jsonb_build_object('first', n.f, 'last', n.l, 'count', n.cnt) from n where n.series = 'KO2'))
    into v;
  return v || jsonb_build_object('complete', (v ->> 'yearEnded')::boolean and jsonb_array_length(v -> 'openDays') = 0
                                             and jsonb_array_length(v -> 'gaps') = 0 and (v ->> 'closedDays')::int > 0);
end $$;
revoke all on function public.kassa_book_cover(text, int) from public, anon;
grant execute on function public.kassa_book_cover(text, int) to authenticated;

-- Davr boshidagi va oxiridagi kassa qoldig'i — KO-3 va RP-08 uchun bitta qoida: boshi — davrdagi birinchi kassa kunining boshi;
--   kun bo'lmasa — oldingi oxirgi kun oxiri; u ham bo'lmasa — boshlang'ich qoldiq (birinchi kassa kuni davr oxirigacha bo'lsa).
--   Oxiri — davrdagi (yoki undan oldingi) oxirgi kun oxiri (ochiq kunda — joriy qoldiq).
--   Qayta ishga tushirish (ishga-tushirish §9): o_ref — boshi olingan kun; o_adj — o_ref dan davr oxirigacha bo'lgan qayta ishga tushirish
--   dalolatnomalari farqi (oxiriga ham qo'shiladi: kun ochilmagan bo'lsa ham hisob qoldig'i — sanalgan summa). Davr uchun: boshi + kirim −
--   chiqim + o_adj = oxiri. OUT parametrlar o'zgargani uchun avvalgi ta'rif o'chiriladi (chaqiruvchilar — kassa_journal, kassa_matrix).
drop function if exists app.kassa_period_bal(text, date, date);
create or replace function app.kassa_period_bal(p_desk text, p_from date, p_to date, out o_open numeric, out o_close numeric, out o_adj numeric, out o_ref date)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_k public.cash_desks%rowtype; v_cday date;
begin
  select * into v_k from public.cash_desks k where k.id = p_desk;
  select d.opening, d.day into o_open, o_ref from public.cash_days d where d.desk = p_desk and d.day between p_from and p_to order by d.day limit 1;
  if o_open is null then
    select case when d.status = 'open' then app.kassa_day_balance(d.id) else d.closing end, d.day into o_open, o_ref
      from public.cash_days d where d.desk = p_desk and d.day < p_from order by d.day desc limit 1;
  end if;
  if o_open is null then
    o_open := case when v_k."startDay" is not null and v_k."startDay" <= p_to then coalesce(v_k."openingAmount", 0) else 0 end;
    o_ref := p_from - 1;
  end if;
  select case when d.status = 'open' then app.kassa_day_balance(d.id) else d.closing end, d.day into o_close, v_cday
    from public.cash_days d where d.desk = p_desk and d.day <= p_to order by d.day desc limit 1;
  o_close := coalesce(o_close, o_open) + app.kassa_restart_adj(p_desk, coalesce(v_cday, o_ref), p_to);
  o_adj := app.kassa_restart_adj(p_desk, o_ref, p_to);
end $$;
revoke all on function app.kassa_period_bal(text, date, date) from public, anon, authenticated;

-- ---------- O'qish: KO-3 — kirim va chiqim kassa hujjatlarini ro'yxatga olish jurnali (F1.22, buxgalter ko'rigi M4) ----------
--   Davr (≤ 93 kun: oy yoki chorak) bo'yicha barcha kirim va chiqim orderlari — o'tkazilgan va bekor qilingan (raqami saqlanadi),
--   jamlar (faqat o'tkazilgan), davr boshi va oxiridagi qoldiq va ularning mosligi (boshi + kirim − chiqim = oxiri), har shakl
--   bo'yicha davrdagi birinchi / oxirgi raqam. Chop etish (KO-3) va XLSX — sahifada (fin-print.js: journalHtml, journalSheet).
create or replace function public.kassa_journal(p_desk text, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_k public.cash_desks%rowtype;
  v_open numeric; v_close numeric; v_adj numeric; v_t jsonb;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_from > p_to then
    raise exception 'Jurnal davri noto''g''ri (boshi oxiridan keyin bo''lmasin)' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  if p_to - p_from > 92 then
    raise exception 'Jurnal davri 93 kundan oshmasin (oy yoki chorak)' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  select * into v_k from public.cash_desks k where k.id = v_desk;
  if not found then raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:bad_desk'; end if;
  select b.o_open, b.o_close, b.o_adj into v_open, v_close, v_adj from app.kassa_period_bal(v_desk, p_from, p_to) b;
  select jsonb_build_object(
           'in', coalesce(sum(c.amount) filter (where c.form = 'KO1' and c.status = 'posted'), 0),
           'nIn', count(*) filter (where c.form = 'KO1' and c.status = 'posted'),
           'out', coalesce(sum(c.amount) filter (where c.form = 'KO2' and c.status = 'posted'), 0),
           'nOut', count(*) filter (where c.form = 'KO2' and c.status = 'posted'),
           'voids', count(*) filter (where c.status = 'void'),
           'firstKo1', min(c.no) filter (where c.form = 'KO1'), 'lastKo1', max(c.no) filter (where c.form = 'KO1'),
           'firstKo2', min(c.no) filter (where c.form = 'KO2'), 'lastKo2', max(c.no) filter (where c.form = 'KO2'))
    into v_t
    from public.cash_docs c
   where c.desk = v_desk and c.form in ('KO1', 'KO2') and c.status in ('posted', 'void') and c."businessDay" between p_from and p_to;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to,
    'desk', jsonb_build_object('id', v_k.id, 'name', v_k.name, 'isTest', v_k."isTest"),
    'opening', v_open, 'closing', v_close, 'totals', v_t,
    'restartAdj', v_adj,   -- qayta ishga tushirish farqi (texnik dalolatnoma, kassa kitobidan tashqari): boshi + kirim − chiqim + farq = oxiri
    'balanced', v_open + (v_t ->> 'in')::numeric - (v_t ->> 'out')::numeric + v_adj = v_close,
    'docs', coalesce((select jsonb_agg(app.kassa_doc_json(c.id) order by c."businessDay", c."postedAt", c.form, c.no)
                        from public.cash_docs c
                       where c.desk = v_desk and c.form in ('KO1', 'KO2') and c.status in ('posted', 'void')
                         and c."businessDay" between p_from and p_to), '[]'::jsonb));
end $$;
revoke all on function public.kassa_journal(text, date, date) from public, anon;
grant execute on function public.kassa_journal(text, date, date) to authenticated;

-- Shaxs ma'lumotini eksport uchun yashirish (FD-28 / D7): {partyName, partyId, partyKept}.
--   Yuridik shaxs (yetkazib beruvchi, tashkilot, bank) va tizim hujjati nomi qoladi (partyKept); o'quvchi — ID, xodim — tabel
--   kodi, jismoniy shaxs / ta'sischi / «boshqa» turdagi kontragent — kontragent ID, yozilgan «boshqa» tomon — nomsiz.
create or replace function app.kassa_mask_party(p_type text, p_id text, p_name text, p_system boolean) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_kind text; v_coll text; v_row text; v_code text;
begin
  if coalesce(p_system, false) or p_type is null then
    return jsonb_build_object('partyName', p_name, 'partyId', null, 'partyKept', true);
  end if;
  if p_type = 'student' then return jsonb_build_object('partyName', null, 'partyId', p_id, 'partyKept', false); end if;
  if p_type = 'employee' then
    v_coll := split_part(coalesce(p_id, ''), ':', 1); v_row := substr(coalesce(p_id, ''), length(v_coll) + 2);
    if v_coll = 'teachers' then select nullif(t."teacherId", '') into v_code from public.teachers t where t.id = v_row;
    elsif v_coll = 'staff' then select nullif(s."staffId", '') into v_code from public.staff s where s.id = v_row; end if;
    return jsonb_build_object('partyName', null, 'partyId', coalesce(v_code, nullif(v_row, '')), 'partyKept', false);
  end if;
  if p_type in ('counterparty', 'bank', 'founder') then
    select c.kind into v_kind from public.fin_counterparties c where c.id = p_id;
    if v_kind in ('supplier', 'org', 'bank') then return jsonb_build_object('partyName', p_name, 'partyId', p_id, 'partyKept', true); end if;
    return jsonb_build_object('partyName', null, 'partyId', p_id, 'partyKept', false);
  end if;
  return jsonb_build_object('partyName', null, 'partyId', null, 'partyKept', false);   -- 'other': yozilgan ism — eksportga chiqmaydi
end $$;
revoke all on function app.kassa_mask_party(text, text, text, boolean) from public, anon, authenticated;

-- KO-3 Excel eksporti uchun ma'lumot (FD-28): kassirga — yo'q (jurnalni chop etadi); 2-ro'yxatga (Moliya menejeri, buxgalter) —
--   ismsiz (app.kassa_mask_party; hujjat surati va qatorlari chiqmaydi); Direktorga — to'liq. Jismoniy shaxs hujjatida qo'lda
--   kiritilgan matn (asos, bekor qilish sababi) ismsiz nusxaga chiqmaydi — unda ism bo'lishi mumkin (masalan, qaytarish sababi);
--   operatsiya turi, summa, raqam va ID qoladi. Yuridik shaxs va tizim hujjatlarida asos qoladi.
create or replace function public.kassa_journal_export(p_desk text, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_j jsonb; v_dir boolean := app.is_admin();
begin
  if not (v_dir or app.fin_list2()) then
    raise exception 'Ruxsat yo''q: Excel eksporti — Moliya menejeri, buxgalter yoki Direktor (kassir jurnalni chop etadi)' using errcode = '42501';
  end if;
  v_j := public.kassa_journal(p_desk, p_from, p_to);
  if v_dir then return v_j || jsonb_build_object('masked', false); end if;
  return v_j || jsonb_build_object('masked', true, 'docs', coalesce((
    select jsonb_agg(jsonb_build_object('id', d ->> 'id', 'form', d ->> 'form', 'no', d -> 'no', 'year', d -> 'year', 'businessDay', d ->> 'businessDay',
                                        'op', d ->> 'op', 'amount', d -> 'amount', 'status', d ->> 'status', 'partyType', d ->> 'partyType',
                                        'basis', case when (m ->> 'partyKept')::boolean then d ->> 'basis' end, 'fiscalNo', d ->> 'fiscalNo',
                                        'voidReason', case when (m ->> 'partyKept')::boolean then d ->> 'voidReason' end, 'isSystem', d -> 'isSystem')
                     || m
                     order by x.ord)
      from jsonb_array_elements(v_j -> 'docs') with ordinality x(d, ord)
      cross join lateral (select app.kassa_mask_party(d ->> 'partyType', d ->> 'partyId', d ->> 'partyName', coalesce((d ->> 'isSystem')::boolean, false)) as m) mm), '[]'::jsonb));
end $$;
revoke all on function public.kassa_journal_export(text, date, date) from public, anon;
grant execute on function public.kassa_journal_export(text, date, date) to authenticated;

-- ---------- O'qish: RP-08 — oylik statiya matritsasi (kassa) (F1.22) ----------
--   Oy bo'yicha kassadagi naqd harakat statiyalar kesimida: qator — (shakl, statiya), ustun — oy kunlari. Manba — o'tkazilgan KO-1 /
--   KO-2 ning naqd qatorlari (KO-4 va kunlik hisobot bilan bir manba). Ichki o'tkazma (bank 5110 / yo'ldagi pul 5710 — kunlik
--   hisobotdagi qoida) belgilanadi: daromad ham, xarajat ham emas. Kunlar bo'yicha jami kirim / chiqim va qoldiq; oy boshi + kirim −
--   chiqim = oy oxiri (KO-3 bilan bir qoida). Chop etish (haftalar bo'yicha) va XLSX (kunlar bo'yicha) — sahifada (fin-print.js).
create or replace function public.kassa_matrix(p_desk text, p_month text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_k public.cash_desks%rowtype;
  v_from date; v_to date; v_n int; v_open numeric; v_close numeric; v_adj numeric; v_ref date; v_rows jsonb; v_t jsonb;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  if coalesce(p_month, '') !~ '^20\d{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  select * into v_k from public.cash_desks k where k.id = v_desk;
  if not found then raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:bad_desk'; end if;
  v_from := to_date(p_month || '-01', 'YYYY-MM-DD'); v_to := (v_from + interval '1 month')::date - 1; v_n := v_to - v_from + 1;
  select b.o_open, b.o_close, b.o_adj, b.o_ref into v_open, v_close, v_adj, v_ref from app.kassa_period_bal(v_desk, v_from, v_to) b;
  -- statiya — AMALDAGI (F2.13: qayta tasnif dalolatnomasidan keyingi; kassa.sql: app.kassa_eff_art); summa va kun — asl hujjatniki
  with l as (
         select c.form, coalesce(app.kassa_eff_art(c.id, l."lineNo", l."articleId"), '') as art, c."businessDay" as d, sum(l.amount) as amount,
                bool_or((case when c.form = 'KO1' then l.credit else l.debit end) in ('5110', '5710')) as transfer
           from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
          where c.desk = v_desk and c.status = 'posted' and c.form in ('KO1', 'KO2') and l.cash
            and c."businessDay" between v_from and v_to
          group by 1, 2, 3),
       g as (select i, v_from + i as d from generate_series(0, v_n - 1) i),
       k as (select form, art, bool_or(transfer) as transfer from l group by form, art),
       m as (select k.form, k.art, k.transfer, jsonb_agg(coalesce(l.amount, 0) order by g.i) as byday, coalesce(sum(l.amount), 0) as total
               from k cross join g left join l on l.form = k.form and l.art = k.art and l.d = g.d
              group by k.form, k.art, k.transfer)
  select coalesce(jsonb_agg(jsonb_build_object('form', m.form, 'articleId', nullif(m.art, ''), 'kind', a.kind, 'nameUz', a."nameUz",
                                               'nameRu', a."nameRu", 'transfer', m.transfer, 'byDay', m.byday, 'total', m.total)
                            order by m.form, coalesce(a."sortOrder", 9999), m.art), '[]'::jsonb)
    into v_rows
    from m left join public.fin_articles a on a.id = m.art;
  with t as (
         select c."businessDay" as d, c.form, sum(l.amount) as s,
                sum(l.amount) filter (where (case when c.form = 'KO1' then l.credit else l.debit end) in ('5110', '5710')) as tr
           from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
          where c.desk = v_desk and c.status = 'posted' and c.form in ('KO1', 'KO2') and l.cash
            and c."businessDay" between v_from and v_to
          group by 1, 2),
       x as (select g.i, coalesce(i.s, 0) as din, coalesce(o.s, 0) as dout, coalesce(i.tr, 0) as trin, coalesce(o.tr, 0) as trout
               from generate_series(0, v_n - 1) g(i)
               left join t i on i.d = v_from + g.i and i.form = 'KO1'
               left join t o on o.d = v_from + g.i and o.form = 'KO2')
  select jsonb_build_object('dayIn', jsonb_agg(y.din order by y.i), 'dayOut', jsonb_agg(y.dout order by y.i),
                            -- kun oxiri qoldig'i: qayta ishga tushirish farqi o'z kunidan qo'shiladi (ishga-tushirish §9)
                            'dayBal', jsonb_agg(v_open + y.cum + case when v_adj <> 0 then app.kassa_restart_adj(v_desk, v_ref, v_from + y.i) else 0 end order by y.i),
                            'in', sum(y.din), 'out', sum(y.dout), 'transferIn', sum(y.trin), 'transferOut', sum(y.trout))
    into v_t
    from (select x.*, sum(x.din - x.dout) over (order by x.i) as cum from x) y;
  return jsonb_build_object('ok', true, 'month', p_month, 'from', v_from, 'to', v_to, 'nDays', v_n,
    'desk', jsonb_build_object('id', v_k.id, 'name', v_k.name, 'isTest', v_k."isTest"),
    'opening', v_open, 'closing', v_close, 'restartAdj', v_adj,
    'balanced', v_open + (v_t ->> 'in')::numeric - (v_t ->> 'out')::numeric + v_adj = v_close,
    'rows', v_rows,
    'days', coalesce((select jsonb_agg(jsonb_build_object('day', d.day, 'status', d.status,
                                                          'closing', case when d.status = 'open' then app.kassa_day_balance(d.id) else d.closing end)
                                       order by d.day)
                        from public.cash_days d where d.desk = v_desk and d.day between v_from and v_to), '[]'::jsonb))
    || v_t;
end $$;
revoke all on function public.kassa_matrix(text, text) from public, anon;
grant execute on function public.kassa_matrix(text, text) to authenticated;

-- ---------- O'qish: buxgalter uchun oylik kassa to'plami (F1.22; E1–E8 — eksport to'plamining kassa va ish haqi qismi) ----------
--   Bitta javob — bitta XLSX kitob: E1 KO-3 (kassa_journal_export, FD-28), E2 statiya matritsasi (kassa_matrix), E3 kassa kunlari
--   (KO-4 jamlari, sanash va farq — yopishdagi va smena topshirishdagi (acc-6), tekshirilganmi, Z-hisobot), E4 hisobdorlar (oy boshi,
--   berildi, qaytdi, hisobot, oy oxiri); Sh-8 qarorlari (2026-11-26): E5 o'zaro hisob — JShDS imtiyozi uchun (B20, F2.16), E6 xodim
--   farzandi chegirmasi — moddiy naf bo'yicha buxgalter xulosasi uchun ma'lumot (B20), E7 vedomost va to'lovlar — ish haqi fondi bilan
--   solishtirish (B19); E8 provodkalar — 1C ga yuklash uchun (F2.15, Sh-8 B1).
--   Moliya menejeri / buxgalter va Direktor; 2-ro'yxatga ismsiz (xodim — tabel kodi bilan), Direktorga to'liq. Kassir — yo'q.
create or replace function public.kassa_month_pack(p_desk text, p_month text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_dir boolean := app.is_admin(); v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main');
  v_m jsonb; v_from date; v_to date; v_test boolean;
begin
  if not (v_dir or app.fin_list2()) then
    raise exception 'Ruxsat yo''q: oylik kassa to''plami — Moliya menejeri, buxgalter yoki Direktor (kassir hisobotlarni chop etadi)' using errcode = '42501';
  end if;
  v_m := public.kassa_matrix(v_desk, p_month);      -- oy va kassa shu yerda tekshiriladi
  v_from := (v_m ->> 'from')::date; v_to := (v_m ->> 'to')::date; v_test := coalesce((v_m -> 'desk' ->> 'isTest')::boolean, false);
  return jsonb_build_object('ok', true, 'month', p_month, 'from', v_from, 'to', v_to, 'masked', not v_dir, 'desk', v_m -> 'desk',
    'journal', public.kassa_journal_export(v_desk, v_from, v_to),
    'matrix', v_m,
    'days', coalesce((select jsonb_agg(jsonb_build_object(
                                 'day', d.day, 'status', d.status, 'opening', d.opening,
                                 'receipts', coalesce(d.receipts, (j ->> 'receiptsLive')::numeric), 'payouts', coalesce(d.payouts, (j ->> 'payoutsLive')::numeric),
                                 'closing', coalesce(d.closing, (j ->> 'balance')::numeric), 'counted', d.counted, 'diff', d.diff,
                                 'handoverDiff', (j ->> 'handoverDiff')::numeric,   -- acc-6: smena topshirishdagi farq (E3 da yopish farqi yonida)
                                 'docs', (j ->> 'docs')::int, 'voids', (j ->> 'voids')::int, 'reopens', d."reopenCount",
                                 'z', case when coalesce((j -> 'z' ->> 'applies')::boolean, false)
                                           then jsonb_strip_nulls(jsonb_build_object('needed', j -> 'z' -> 'needed', 'recorded', j -> 'z' -> 'recorded',
                                                  'missing', j -> 'z' -> 'missing', 'reason', j -> 'z' -> 'reason', 'no', j -> 'z' -> 'no',
                                                  'cash', j -> 'z' -> 'cash', 'card', j -> 'z' -> 'card', 'expCash', j -> 'z' -> 'expCash',
                                                  'expCard', j -> 'z' -> 'expCard', 'diffCash', j -> 'z' -> 'diffCash', 'diffCard', j -> 'z' -> 'diffCard',
                                                  'ok', j -> 'z' -> 'ok'))
                                           -- reliz 63: tekshiruv o'chirilgan kun — faqat kiritilgani va «off» belgisi
                                           when coalesce((j -> 'z' ->> 'off')::boolean, false)
                                           then jsonb_strip_nulls(jsonb_build_object('off', true, 'recorded', j -> 'z' -> 'recorded', 'missing', j -> 'z' -> 'missing',
                                                  'reason', j -> 'z' -> 'reason', 'no', j -> 'z' -> 'no', 'cash', j -> 'z' -> 'cash', 'card', j -> 'z' -> 'card')) end)
                               order by d.day)
                        from public.cash_days d cross join lateral (select app.kassa_day_json(d.id) as j) jj
                       where d.desk = v_desk and d.day between v_from and v_to), '[]'::jsonb),
    'advances', coalesce((select jsonb_agg(jsonb_build_object(
                                 'code', app.kassa_mask_party('employee', a.pid, null, false) ->> 'partyId',
                                 'partyName', case when v_dir then app.kassa_party_label('employee', a.pid) end,
                                 'opening', a.op, 'issued', a.iss, 'returned', a.ret, 'reported', a.rep, 'closing', a.op + a.iss - a.ret - a.rep)
                               order by app.kassa_mask_party('employee', a.pid, null, false) ->> 'partyId', a.pid)
                            from (select c."partyId" as pid,
                                         coalesce(sum(case when c.op = 'out_accountable' then c.amount else -app.kassa_acc_part(c.id, c.op, c.amount) end)
                                                    filter (where c."businessDay" < v_from), 0) as op,
                                         coalesce(sum(c.amount) filter (where c.op = 'out_accountable' and c."businessDay" >= v_from), 0) as iss,
                                         coalesce(sum(c.amount) filter (where c.op = 'in_acc_return' and c."businessDay" >= v_from), 0) as ret,
                                         -- F2.6: avans hisobotining 4230 qismi (ortiqcha sarf — Kt 6970, hisobdor qoldig'iga kirmaydi)
                                         coalesce(sum(app.kassa_acc_part(c.id, c.op, c.amount)) filter (where c.op = 'nc_adv_report' and c."businessDay" >= v_from), 0) as rep
                                    from public.cash_docs c
                                   where c."partyType" = 'employee' and c.status = 'posted' and c."businessDay" <= v_to
                                     and c.op in ('out_accountable', 'in_acc_return', 'nc_adv_report')
                                     and case when v_test then c.desk = v_desk
                                              else not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest") end
                                   group by c."partyId") a
                           where a.op <> 0 or a.iss <> 0 or a.ret <> 0 or a.rep <> 0), '[]'::jsonb),
    -- E5 (Sh-8 B20; F2.16): o'zaro hisob — xodimning ish haqidan farzandining o'quv to'lovi (o'zaro hisob dalolatnomalari «ЎҲ-», o'tkazilgan,
    --   shu oy sanasi bilan): daromad solig'i (JShDS) imtiyozi uchun xodim, oy (qaysi oy ish haqi hisobidan) va summa bo'yicha
    'offsets', coalesce((select jsonb_agg(jsonb_build_object(
                                'day', c."businessDay", 'no', c.no, 'month', c."sourceSnapshot" ->> 'month',
                                'code', app.kassa_mask_party('employee', c."partyId", null, false) ->> 'partyId',
                                'partyName', case when v_dir then app.kassa_party_label('employee', c."partyId") end,
                                'studentId', c."sourceSnapshot" ->> 'studentId',
                                'studentName', case when v_dir then c."sourceSnapshot" ->> 'studentName' end,
                                'amount', c.amount)
                              order by c."businessDay", c.no)
                         from public.cash_docs c
                        where c.op = 'nc_offset' and c.status = 'posted' and c."businessDay" between v_from and v_to
                          and case when v_test then c.desk = v_desk
                                   else not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest") end), '[]'::jsonb),
    -- E6 (Sh-8 B20, 2-qism — moddiy naf, SK 376): xodim farzandi chegirmasi bilan shu oy hisob-fakturalari (bekor qilinmagan): asosiy
    --   narx, chegirma, hisoblangan summa; xodim — «xodim farzandi» bog'lanishidagi kod. Soliq bazasiga kiritish — buxgalter xulosasi
    --   bo'yicha (tizim hisoblamaydi). Sinov kassasi to'plamida — yo'q (kassa ma'lumoti emas).
    'staffDiscounts', case when v_test then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object(
                                'studentId', coalesce(nullif(st.sid, ''), i."studentId"),
                                'studentName', case when v_dir then coalesce(nullif(st.nm, ''), i."studentName") end,
                                'employee', nullif(btrim(coalesce(pv."teacherId", '')), ''),
                                -- bog'lanish kaliti — o'qituvchi yoki xodim ID'si (id-guards.sql 9: coalesce(teacherId / staffId, id))
                                'employeeName', case when v_dir then coalesce(
                                    (select nullif(btrim(t.name), '') from public.teachers t
                                      where coalesce(nullif(t."teacherId", ''), t.id) = pv."teacherId" order by t.id limit 1),
                                    (select nullif(btrim(x.name), '') from public.staff x
                                      where coalesce(nullif(x."staffId", ''), x.id) = pv."teacherId" order by x.id limit 1)) end,
                                'base', coalesce(i."baseAmount", i.amount), 'discount', coalesce(i.discount, coalesce(i."baseAmount", i.amount) - i.amount),
                                'amount', i.amount, 'status', i.status)
                              order by nullif(btrim(coalesce(pv."teacherId", '')), ''), coalesce(nullif(st.sid, ''), i."studentId"))
                         from public.invoices i
                         left join lateral (select s.id, s."studentId" as sid, s.name as nm from public.students s
                                             where s.id = i."studentId" or s."studentId" = i."studentId"
                                             order by (s.id = i."studentId") desc limit 1) st on true
                         left join public.student_private pv on pv.id = st.id
                        -- (yorliq 2026-08-20 gacha «O'qituvchi farzandi 50%», keyin «Xodim farzandi 50%» — admin.html; ikkalasi ham)
                        where i.month = p_month and coalesce(i."discountInfo", '') ~* '(xodim|o.qituvchi) farzandi'
                          and coalesce(i.status, '') not in ('canceled', 'reversed')), '[]'::jsonb) end,
    -- E7 (Sh-8 B19 — tizim vedomosti = ish haqi fondi): shu oy vedomosti (holati) va har xodim bo'yicha hisoblangan, ushlanma, o'rinbosarlik,
    --   avans, oldingi qoldiq, to'lanadigan va to'langan (naqd — kassa, karta, o'zaro hisob, hisobdor orqali) — buxgalter 1C dagi ish haqi
    --   fondi bilan solishtiradi. Sinov kassasi to'plamida — yo'q.
    'payroll', case when v_test then null else (select jsonb_build_object('status', r.status, 'approvedAt', r."approvedAt",
                                'lines', coalesce((select jsonb_agg(jsonb_build_object(
                                    'code', l."personId", 'type', l."personType", 'name', case when v_dir then l.name end,
                                    'gross', l.gross, 'deduction', l.deduction, 'subBonus', l."subBonus", 'advance', l.advance,
                                    'carryIn', l."carryIn", 'payable', l.payable,
                                    'paidCash', coalesce(sp.cash, 0), 'paidCard', coalesce(sp.card, 0), 'paidOffset', coalesce(sp.ofs, 0),
                                    'paidOther', coalesce(sp.oth, 0))
                                  order by l."personType", l."personId")
                                  from public.payroll_lines l
                                  -- berilgani — yozuvlarning «paid» yig'indisi (bo'sh — 0): vedomost darvozasi va payroll_submit dagi ortiqcha
                                  --   to'lov hisobi bilan bir xil (payroll-approval.sql); usuli bo'sh — kassagacha yozilgan naqd
                                  left join lateral (select sum(coalesce(x.paid, 0)) filter (where coalesce(x.method, 'cash') = 'cash') as cash,
                                                            sum(coalesce(x.paid, 0)) filter (where x.method = 'card') as card,
                                                            sum(coalesce(x.paid, 0)) filter (where x.method = 'offset') as ofs,
                                                            sum(coalesce(x.paid, 0)) filter (where coalesce(x.method, 'cash') not in ('cash', 'card', 'offset')) as oth
                                                       from public.salary_payments x where x.month = p_month and x."teacherId" = l."personId") sp on true
                                 where l."runId" = r.id), '[]'::jsonb))
                           from public.payroll_runs r where r.id = p_month) end,
    -- E8 (F2.15; Sh-8 B1 — 1C ga yuklash, «Загрузка данных из табличного документа»): shu oy provodkalari — shu kassaning o'tkazilgan
    --   KO-1 / KO-2 va dalolatnomalari qatorlari ASL holatda, hujjat kuni bilan (boshlang'ich qoldiq / qayta ishga tushirish dalolatnomasi —
    --   yo'q: 1C da boshlang'ich qoldiq kiritiladi); shu oy tasdiqlangan qayta tasnif dalolatnomalari (F2.13) — alohida tuzatish yozuvi
    --   (Dt yangi — Kt eski hisobvaraq, dalolatnoma kuni bilan; hisobvaraq o'zgarmagan qator — yozuvsiz): import qilingan oy keyin
    --   o'zgarmaydi. Tomon — kod; 2-ro'yxatga ismsiz (FD-28: tashkilot, yetkazib beruvchi va bank nomi va asos qoladi — KO-3 eksporti kabi).
    'postings', coalesce((select jsonb_agg(z.j order by z.d, z.o1, z.o2, z.ln) from (
        select c."businessDay" as d, 1 as o1, (case c.form when 'KO1' then 1 when 'KO2' then 2 else 3 end) * 1000000 + c.no as o2, l."lineNo" as ln,
               jsonb_build_object('day', c."businessDay", 'form', c.form, 'series', c.series, 'no', c.no, 'op', c.op, 'docId', c.id, 'lineNo', l."lineNo",
                                  'debit', l.debit, 'credit', l.credit, 'amount', l.amount, 'articleId', l."articleId", 'cash', l.cash,
                                  'partyType', c."partyType", 'code', mm.m ->> 'partyId',
                                  'partyName', case when v_dir or coalesce((mm.m ->> 'partyKept')::boolean, false) then nullif(c."partyName", '') end,
                                  'basis', case when v_dir or coalesce((mm.m ->> 'partyKept')::boolean, false) then nullif(c.basis, '') end) as j
          from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
          cross join lateral (select app.kassa_mask_party(c."partyType", c."partyId", c."partyName", c."isSystem") as m) mm
         where c.desk = v_desk and c.status = 'posted' and c.op <> 'nc_opening' and c."businessDay" between v_from and v_to
        union all
        select f."actDay", 2, f.no, (x ->> 'lineNo')::int,
               jsonb_build_object('day', f."actDay", 'form', 'FIX', 'series', 'FIX', 'no', f.no, 'op', 'fix', 'docId', f."docId", 'fixId', f.id,
                                  'lineNo', (x ->> 'lineNo')::int, 'debit', x ->> 'debit', 'credit', b.y ->> 'debit', 'amount', (x ->> 'amount')::numeric,
                                  'articleId', x ->> 'articleId', 'fromArticle', b.y ->> 'articleId', 'cash', false,
                                  'srcSeries', c.series, 'srcNo', c.no, 'srcDay', c."businessDay",
                                  'partyType', f.after ->> 'partyType', 'code', mm.m ->> 'partyId',
                                  'partyName', case when v_dir or coalesce((mm.m ->> 'partyKept')::boolean, false) then nullif(f.after ->> 'partyName', '') end)
          from public.cash_doc_fixes f
          join public.cash_docs c on c.id = f."docId"
          cross join lateral jsonb_array_elements(f.after -> 'lines') x
          cross join lateral (select y from jsonb_array_elements(f.before -> 'lines') y where (y ->> 'lineNo') = (x ->> 'lineNo') limit 1) b
          cross join lateral (select app.kassa_mask_party(f.after ->> 'partyType', f.after ->> 'partyId', f.after ->> 'partyName', false) as m) mm
         where f.desk = v_desk and f.status = 'approved' and f."actDay" between v_from and v_to
           and (x ->> 'debit') is distinct from (b.y ->> 'debit')) z), '[]'::jsonb));
end $$;
revoke all on function public.kassa_month_pack(text, text) from public, anon;
grant execute on function public.kassa_month_pack(text, text) to authenticated;

-- ---------- O'qish: xodimning o'quv yili ish haqi to'lov qaydnomasi (F2.14; Sh-8 B17) ----------
--   Buxgalter (2026-11-26): naqd maosh vedomost va imzo bilan; xodimlar bir-birining maoshini ko'rmasligi uchun har xodimga o'quv yili
--   (sentyabr – avgust) davomida bitta to'lov qaydnomasi. Qatorlar — SHU xodimning o'tkazilgan kassa hujjatlari (sinov kassalarisiz):
--   naqd ish haqi (KO-2 «Ish haqi»), ish haqi avansi (KO-2 «Ish haqi avansi») va xodim qaytargan pul (KO-1; birinchi qator statiyasi
--   OP-08 — avans, aks holda ish haqi qaytdi — kassa-links.sql dagi kabi). Oy — qaysi oy uchun (hujjat suratidagi oy; yo'q bo'lsa —
--   hujjat kuni oyi); o'quv yili oylari bo'yicha. Kassa ishga tushgunga qadar kassa hujjatisiz yozilgan naqd to'lovlar (maosh va avans
--   yozuvlari) — alohida ma'lumot (legacy; qaydnoma jamiga kirmaydi). Bekor qilinganlar — yo'q. Boshqa xodim summalari yo'q.
--   p_year — o'quv yili boshlanadigan yil (2026 — 2026-09 … 2027-08); bo'sh — joriy o'quv yili. Kassa operatori, 2-ro'yxat va Direktor.
create or replace function public.kassa_pay_sheet(p_party text, p_year int default null) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_pid text; v_name text; v_code text; v_coll text; v_row text; v_pos text; v_today date := app.fin_today(); v_y int; v_from text; v_to text;
  v_rows jsonb; v_legacy jsonb;
begin
  if not app.kassa_reader() then
    raise exception 'Ruxsat yo''q: to''lov qaydnomasi — kassa xodimlari, 2-ro''yxat va Direktor' using errcode = '42501';
  end if;
  v_y := coalesce(p_year, extract(year from v_today)::int - case when extract(month from v_today) < 9 then 1 else 0 end);
  if v_y < 2000 or v_y > 2100 then raise exception 'O''quv yili noto''g''ri' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  select k.o_id, k.o_name into v_pid, v_name from app.kassa_party('employee', p_party, null) k;   -- kalit noto'g'ri yoki topilmasa — kassa:party
  v_code := app.kassa_payee_code(v_pid);
  v_coll := split_part(v_pid, ':', 1); v_row := substr(v_pid, length(v_coll) + 2);
  if v_coll = 'staff' then select nullif(btrim(coalesce(x.position, '')), '') into v_pos from public.staff x where x.id = v_row; end if;
  v_from := v_y || '-09'; v_to := (v_y + 1) || '-08';
  with d as (
    select c.id, c.form, c.series, c.op, c.no, c."businessDay" as day, c.amount,
           coalesce(case when (c."sourceSnapshot" ->> 'month') ~ '^\d{4}-(0[1-9]|1[0-2])$' then c."sourceSnapshot" ->> 'month' end,
                    to_char(c."businessDay", 'YYYY-MM')) as m,
           case c.op when 'out_salary' then 'salary' when 'out_advance' then 'advance'
                else case when (select x."articleId" from public.cash_doc_lines x where x."docId" = c.id order by x."lineNo" limit 1) = 'OP-08'
                          then 'advanceReturn' else 'salaryReturn' end end as kind
      from public.cash_docs c
     where c."partyType" = 'employee' and c."partyId" = v_pid and c.status = 'posted'
       and c.op in ('out_salary', 'out_advance', 'in_staff_return')
       and not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest"))
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'form', d.form, 'series', d.series, 'op', d.op, 'no', d.no, 'day', d.day,
                                               'month', d.m, 'kind', d.kind, 'amount', d.amount)
                            order by d.m, d.day, d.form desc, d.no), '[]'::jsonb)
    into v_rows
    from d where d.m between v_from and v_to;
  -- kassa hujjatisiz (kassagacha) naqd yozuvlar: maosh (berilgani — «paid», eski yozuvda — «net») va avans (qaytimlar — minus)
  select jsonb_build_object('n', count(*), 'sum', coalesce(sum(z.a), 0))
    into v_legacy
    from (select coalesce(x.paid, x.net, 0) as a from public.salary_payments x
           where v_code is not null and x."teacherId" = v_code and x.month between v_from and v_to
             and coalesce(x.method, '') in ('', 'cash') and x."cashDocId" is null and coalesce(x.paid, x.net, 0) <> 0
          union all
          select coalesce(a.amount, 0) from public.staff_advances a
           where v_code is not null and a."teacherId" = v_code and coalesce(nullif(a.month, ''), left(coalesce(a.date, ''), 7)) between v_from and v_to
             and coalesce(a.method, '') in ('', 'cash') and a."cashDocId" is null and coalesce(a.amount, 0) <> 0) z;
  return jsonb_build_object('ok', true, 'year', v_y, 'from', v_from, 'to', v_to,
    'party', jsonb_build_object('id', v_pid, 'code', v_code, 'name', v_name, 'kind', case when v_coll = 'teachers' then 'teacher' else 'staff' end,
                                'position', v_pos),
    'rows', v_rows,
    'totals', (select jsonb_build_object(
                 'salary', coalesce(sum((r ->> 'amount')::numeric) filter (where r ->> 'kind' = 'salary'), 0),
                 'advance', coalesce(sum((r ->> 'amount')::numeric) filter (where r ->> 'kind' = 'advance'), 0),
                 'salaryReturn', coalesce(sum((r ->> 'amount')::numeric) filter (where r ->> 'kind' = 'salaryReturn'), 0),
                 'advanceReturn', coalesce(sum((r ->> 'amount')::numeric) filter (where r ->> 'kind' = 'advanceReturn'), 0),
                 'paid', coalesce(sum((r ->> 'amount')::numeric) filter (where r ->> 'kind' in ('salary', 'advance')), 0),
                 'returned', coalesce(sum((r ->> 'amount')::numeric) filter (where r ->> 'kind' in ('salaryReturn', 'advanceReturn')), 0),
                 'net', coalesce(sum(case when r ->> 'kind' in ('salary', 'advance') then (r ->> 'amount')::numeric else -(r ->> 'amount')::numeric end), 0))
                 from jsonb_array_elements(v_rows) r),
    'legacy', v_legacy);
end $$;
revoke all on function public.kassa_pay_sheet(text, int) from public, anon;
grant execute on function public.kassa_pay_sheet(text, int) to authenticated;

-- ---------- Oy oxiri ro'yxati (F2.8; ish reja 4.12 «Davrni yopish») ----------
--   kassa_month_check(desk, month) — Direktor oy oxiri suratini olib davrni yopishidan oldin: hammasi joyidami. month — 'YYYY-MM'
--   (berilmasa — o'tgan oy). Bandlar — {code, level, n, …}; level: 'block' — davr yopilmaydi (fin_lock_ready sharti), 'warn' — tuzatish
--   yoki izoh kerak, 'ok', 'info' — ma'lumot:
--     days_open    — oy oxirigacha (shu sana ham) yopilmagan kassa kunlari (oy tugamagan bo'lsa bugungi ochiq kun — info);
--     days_pending — hali bog'lanmagan yozuvlar bilan yopilgan, tekshirilmagan kunlar (qurilma navbati, «Q» blankalari);
--     unverified   — oyning yopilgan, tekshirilmagan kunlari;
--     inv          — oylik komissiya inventarizatsiyasi (INV-16, 2-buyruq): oyning oxirgi yopilgan kassa kuni oylik / yillik sanash bilan
--                    yopilganmi (oxirgi yopish sanashi bo'yicha); invDays — oyning INV-16 bilan yopilgan kunlari;
--     shortages    — qarorsiz kamomadlar;  fixes — qaror kutayotgan qayta tasnif so'rovlari (oy hujjatlari bo'yicha);
--     z            — Z-hisoboti kiritilmagan yoki tizim bilan mos kelmagan yopilgan kunlar;
--     advances     — oy oxirida muddati o'tgan avans hisobotlari (hisobdorlar; soni va summasi);
--     limit        — kun oxiridagi qoldig'i kassa limitidan oshgan kunlar;
--     unmatched    — kuni shu oyga tushgan, o'quvchiga biriktirilmagan tushumlar;
--     refunds      — Direktor tasdiqlagan, kassadan hali berilmagan qaytarishlar;
--     payroll      — shu oy vedomosti holati va tasdiqlangan vedomostlar bo'yicha shu oygacha to'lanmagan ish haqi (soni va summasi);
--                    tasdiqlash rejimidagi tugagan oy vedomosti tasdiqlanmagan — block (davr yopilgach u o'zgarmaydi: app.fin_lock_pay_ready),
--                    vedomost umuman boshlanmagan — warn;
--     snapshot     — oy oxiri surati (fin_snapshots, "asOfDay" = oy oxiri);  lock — davr qulfi oy oxirigacha.
--   Sinov kassasida pul jadvallari bandlari (z, unmatched, payroll, snapshot, lock) — yo'q, block ham yo'q (davr qulfi sinov kassasiga
--   qaramaydi). ready / readyWhy — davrni oy oxirigacha yopish mumkinmi (app.fin_lock_ready: barcha haqiqiy kassalar); canLock — oy
--   tugagan, davr hali yopilmagan, ready va so'rovchi Direktor. Huquq — Direktor va 2-ro'yxat («Davr surati va qulfi» oynasi bilan bir xil);
--   ismlar yo'q (soni, summa, sana).
create or replace function public.kassa_month_check(p_desk text default 'main', p_month text default null) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_today date := app.fin_today(); v_m text; v_from date; v_to date;
  v_test boolean; v_lock date; v_limit numeric; v_ended boolean; v_items jsonb := '[]'::jsonb; v_days jsonb; v_n int; v_s numeric;
  v_did text; v_last date; v_kind text; v_cnt text; v_snap jsonb; v_run text; v_ready boolean := false; v_why text; v_asof date; v_pfrom text;
begin
  if not (app.is_admin() or app.fin_list2()) then
    raise exception 'Ruxsat yo''q: oy oxiri ro''yxati — Direktor va 2-ro''yxat (Moliya menejeri, buxgalter)' using errcode = '42501';
  end if;
  select k."isTest" into v_test from public.cash_desks k where k.id = v_desk;
  if not found then raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  v_m := coalesce(nullif(btrim(coalesce(p_month, '')), ''), to_char(date_trunc('month', v_today) - interval '1 day', 'YYYY-MM'));
  if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'kassa:bad_input'; end if;
  v_from := (v_m || '-01')::date;
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  if v_from > v_today or v_from < date '2000-01-01' then
    raise exception 'Oy noto''g''ri: kelajakdagi yoki juda eski oy' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  v_ended := v_to < v_today;
  v_asof := least(v_to, v_today);
  select o."lockedThrough", o."cashLimit" into v_lock, v_limit from public.fin_org o where o.id = 'main';

  -- yopilmagan kunlar (oy oxirigacha; oldingi oylarniki ham — davr qulfi ularga ham qaraydi)
  select coalesce(jsonb_agg(d.day order by d.day), '[]'::jsonb), count(*) filter (where d.day < v_today or v_ended)
    into v_days, v_n from public.cash_days d where d.desk = v_desk and d.status = 'open' and d.day <= v_to;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'days_open', 'n', jsonb_array_length(v_days), 'days', v_days,
    'level', case when jsonb_array_length(v_days) = 0 then 'ok' when v_n = 0 or v_test then 'info' else 'block' end));
  -- hali bog'lanmagan yozuvlar bilan yopilgan kunlar (app.fin_lock_ready bilan bir xil shart)
  select coalesce(jsonb_agg(x.day order by x.day), '[]'::jsonb) into v_days
    from (select d.day, app.kassa_day_pending(d.id) as p from public.cash_days d
           where d.desk = v_desk and d.status = 'closed' and d.day <= v_to
             and (jsonb_array_length(d."pendingRefs") > 0 or d."paperCount" > 0
                  or exists (select 1 from public.cash_counts n where n."dayId" = d.id and n.kind = 'handover' and jsonb_array_length(n."pendingRefs") > 0))) x
   where (x.p ->> 'n')::int > 0 or (x.p ->> 'paperCount')::int > 0;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'days_pending', 'n', jsonb_array_length(v_days), 'days', v_days,
    'level', case when jsonb_array_length(v_days) = 0 then 'ok' when v_test then 'warn' else 'block' end));
  -- tekshirilmagan kunlar (shu oy)
  select coalesce(jsonb_agg(d.day order by d.day), '[]'::jsonb) into v_days
    from public.cash_days d where d.desk = v_desk and d.status = 'closed' and d.day between v_from and v_to;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'unverified', 'n', jsonb_array_length(v_days), 'days', v_days,
    'level', case when jsonb_array_length(v_days) = 0 then 'ok' else 'warn' end));
  -- oylik komissiya inventarizatsiyasi (INV-16): oyning oxirgi yopilgan kuni — oxirgi yopish sanashi turi
  select d.id, d.day into v_did, v_last from public.cash_days d
   where d.desk = v_desk and d.status <> 'open' and d.day between v_from and v_to order by d.day desc limit 1;
  if v_did is not null then
    select n.kind, n.id into v_kind, v_cnt from public.cash_counts n
     where n."dayId" = v_did and n.kind in ('close', 'monthly', 'yearly') order by n.at desc, n.id desc limit 1;
  end if;
  select coalesce(jsonb_agg(x.day order by x.day), '[]'::jsonb) into v_days
    from (select d.day, (select n.kind from public.cash_counts n where n."dayId" = d.id and n.kind in ('close', 'monthly', 'yearly')
                          order by n.at desc, n.id desc limit 1) as k
            from public.cash_days d where d.desk = v_desk and d.status <> 'open' and d.day between v_from and v_to) x
   where x.k in ('monthly', 'yearly');
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'inv', 'lastDay', v_last, 'kind', v_kind,
    'countId', case when v_kind in ('monthly', 'yearly') then v_cnt end, 'invDays', v_days,
    'n', case when v_last is null or v_kind in ('monthly', 'yearly') then 0 else 1 end,
    'level', case when v_last is null then 'info' when v_kind in ('monthly', 'yearly') then 'ok' when v_ended then 'warn' else 'info' end));
  -- qarorsiz kamomadlar
  select (x ->> 'n')::int, (x ->> 'sum')::numeric into v_n, v_s from (select app.kassa_undecided(v_desk, v_from, v_to) as x) q;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'shortages', 'n', v_n, 'sum', v_s, 'level', case when v_n = 0 then 'ok' else 'warn' end)
                                          || (app.kassa_undecided(v_desk, v_from, v_to) - 'n' - 'sum'));
  -- qaror kutayotgan qayta tasnif so'rovlari (shu oy hujjatlari)
  select count(*) into v_n from public.cash_doc_fixes f join public.cash_docs c on c.id = f."docId"
   where f.desk = v_desk and f.status = 'pending' and c."businessDay" between v_from and v_to;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'fixes', 'n', v_n, 'level', case when v_n = 0 then 'ok' else 'warn' end));
  if not v_test then
    -- Z-hisobot: kiritilmagan yoki mos kelmagan yopilgan kunlar
    select coalesce(jsonb_agg(d.day order by d.day), '[]'::jsonb) into v_days
      from public.cash_days d where d.desk = v_desk and d.status <> 'open' and d.day between v_from and v_to
       and coalesce((app.kassa_z_state(d.id) ->> 'ok')::boolean, true) = false;
    -- off (reliz 63): tekshiruv vaqtincha o'chirilgan yopilgan kunlar soni — to'siq emas, lekin «joyida» ham deyilmaydi
    select count(*) into v_n from public.cash_days d where d.desk = v_desk and d.status <> 'open' and d.day between v_from and v_to
       and app.kassa_z_off(d.day, case when d.status = 'verified' then d."verifiedAt" end);
    v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'z', 'n', jsonb_array_length(v_days), 'days', v_days, 'off', v_n,
      'level', case when jsonb_array_length(v_days) > 0 then 'warn' when v_n > 0 then 'info' else 'ok' end));
  end if;
  -- oy oxirida muddati o'tgan avans hisobotlari (soni va summasi — ismsiz)
  v_items := v_items || jsonb_build_array((select jsonb_build_object('code', 'advances', 'n', (x ->> 'n')::int, 'sum', (x ->> 'sum')::numeric, 'asOf', v_asof,
                                                                     'level', case when (x ->> 'n')::int = 0 then 'ok' else 'warn' end)
                                             from (select app.kassa_acc_overdue(v_desk, v_asof) as x) q));
  -- F2.6: tasdiq kutayotgan avans hisobotlari (kiritilgan, hali o'tkazilmagan): tasdiqlansa xarajat TASDIQ kuni bilan yoziladi — oy
  --   yopilishidan oldin tasdiqlash yoki rad etish kerak (aks holda xarajat keyingi oyga tushadi); soni va summasi — ismsiz
  select count(*), coalesce(sum(c.amount), 0) into v_n, v_s from public.cash_docs c where c.desk = v_desk and c.op = 'nc_adv_report' and c.status = 'draft';
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'advPending', 'n', v_n, 'sum', v_s, 'level', case when v_n = 0 then 'ok' else 'warn' end));
  -- kassa limitidan oshgan kun oxiri qoldiqlari
  select coalesce(jsonb_agg(d.day order by d.day), '[]'::jsonb) into v_days
    from public.cash_days d where d.desk = v_desk and d.status <> 'open' and d.day between v_from and v_to
     and coalesce(v_limit, 0) > 0 and coalesce(d.closing, 0) > v_limit;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'limit', 'n', jsonb_array_length(v_days), 'days', v_days, 'cashLimit', v_limit,
    'level', case when jsonb_array_length(v_days) = 0 then 'ok' else 'info' end));
  if not v_test then
    -- biriktirilmagan tushumlar (kuni shu oyda)
    select count(*), coalesce(sum(p.amount), 0) into v_n, v_s from public.payments p
     where coalesce(p.status, '') = 'unmatched' and coalesce(p.amount, 0) > 0
       and app.pay_rday(p."createdAt", p."receivedAt", p.raw) between v_from and v_to;
    v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'unmatched', 'n', v_n, 'sum', v_s, 'level', case when v_n = 0 then 'ok' else 'warn' end));
  end if;
  -- tasdiqlangan, hali berilmagan qaytarishlar
  select count(*), coalesce(sum(c.amount), 0) into v_n, v_s from public.cash_docs c where c.desk = v_desk and c.op = 'out_refund' and c.status = 'approved';
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'refunds', 'n', v_n, 'sum', v_s, 'level', case when v_n = 0 then 'ok' else 'info' end));
  if not v_test then
    -- vedomost va to'lanmagan ish haqi (tasdiqlangan vedomostlar, shu oygacha; davr surati bilan bir xil qoida)
    select r.status into v_run from public.payroll_runs r where r.id = v_m;
    select nullif(btrim(coalesce(c."payrollApprovalFrom", '')), '') into v_pfrom from public.config c where c.id = 'finance';
    --   Xodim bo'yicha jami qoldiq (app.salary_owed — davr surati bilan bir xil; audit 2026-12-15: qator bo'yicha qo'shish qoldiqni ikki marta sanardi).
    select count(*), coalesce(sum(o.due), 0) into v_n, v_s from app.salary_owed(v_m) o where o.due <> 0;
    -- F2.8 (2-qism, reliz 19): davr yopilgach shu oy vedomosti yuborilmaydi, tasdiqlanmaydi va qayta ochilmaydi (fin-period.sql:
    --   app.fin_lock_payroll) — tasdiqlash rejimidagi (payrollApprovalFrom dan) tugagan oy vedomosti tasdiqlanmagan bo'lsa — ogohlantirish.
    v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'payroll', 'run', coalesce(v_run, 'none'), 'n', v_n, 'sum', v_s,
      'approvalFrom', v_pfrom,
      'level', case when v_run = 'approved' and v_n = 0 then 'ok'
                    when v_ended and v_pfrom is not null and v_m >= v_pfrom and v_run <> 'approved' and not coalesce(v_lock >= v_to, false) then 'block'   -- app.fin_lock_pay_ready
                    when v_ended and v_pfrom is not null and v_m >= v_pfrom and v_run is distinct from 'approved' then 'warn'
                    else 'info' end));
    -- oy oxiri surati va davr qulfi
    select jsonb_build_object('id', s.id, 'version', s.version, 'late', s.late, 'takenAt', s."createdAt") into v_snap
      from public.fin_snapshots s where s."asOfDay" = v_to order by s.version desc limit 1;
    v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'snapshot', 'n', case when v_snap is null then 0 else 1 end, 'snapshot', v_snap,
      'level', case when v_snap is not null then 'ok' else 'info' end));
    v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'lock', 'lockedThrough', v_lock, 'n', case when v_lock >= v_to then 1 else 0 end,
      'level', case when v_lock >= v_to then 'ok' else 'info' end));
    if v_lock >= v_to then v_ready := true;
    elsif v_ended then
      begin perform app.fin_lock_ready(v_to); perform app.fin_lock_pay_ready(v_to, v_lock, null); v_ready := true;
      exception when others then v_ready := false; v_why := sqlerrm; end;
    end if;
  end if;
  return jsonb_build_object('ok', true, 'desk', v_desk, 'isTest', v_test, 'month', v_m, 'from', v_from, 'to', v_to, 'today', v_today, 'ended', v_ended,
    'lockedThrough', v_lock, 'locked', coalesce(v_lock >= v_to, false), 'snapshot', v_snap, 'items', v_items,
    'blockers', (select count(*) from jsonb_array_elements(v_items) i where i ->> 'level' = 'block'),
    'warnings', (select count(*) from jsonb_array_elements(v_items) i where i ->> 'level' = 'warn'),
    'ready', v_ready, 'readyWhy', v_why,
    'canLock', app.is_admin() and v_ended and not v_test and not coalesce(v_lock >= v_to, false) and v_ready);
end $$;
revoke all on function public.kassa_month_check(text, text) from public, anon;
grant execute on function public.kassa_month_check(text, text) to authenticated;

-- Hisobdorlardagi pul (4230) p_asof sanasi holatiga: berilgan − naqd qaytarilgan − avans hisobotlari; "since" — hali yopilmagan
--   eng eski berilgan sana (FIFO); "workDays" — o'shandan p_asof gacha o'tgan ish kunlari (du–ju; g9: maktabning «Bayram / ta'til
--   kunlari» ham sanalmaydi — app.school_days, nurse-sick.sql); hisobot muddati — sozlama (app.kassa_adv_days, standart 3 ish kuni; §4.9, F2.6b).
--   Manfiy qoldiq (qaytim yoki hisobot berilgan avansdan ko'p, avanssiz qaytim ham — xato yozuv izi; acc-3, state-5) yashirilmaydi:
--   "negative" belgisi bilan (muddat hisoblanmaydi) — nazorat ro'yxatida qizil.
create or replace function app.kassa_accountables(p_desk text, p_asof date) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  with g as (select c."partyId" as pid, c."partyName" as nm, c."businessDay" as d,
                    sum(c.amount) over (partition by c."partyId" order by c."businessDay", c."postedAt", c.id) as cum
               from public.cash_docs c where c.desk = p_desk and c.op = 'out_accountable' and c.status = 'posted' and c."businessDay" <= p_asof),
       r as (select c."partyId" as pid, max(c."partyName") as nm, coalesce(sum(c.amount) filter (where c.op = 'in_acc_return'), 0) as ret,
                    coalesce(sum(app.kassa_acc_part(c.id, c.op, c.amount)) filter (where c.op = 'nc_adv_report'), 0) as rep   -- F2.6: 4230 qismi
               from public.cash_docs c
              where c.desk = p_desk and c.op in ('in_acc_return', 'nc_adv_report') and c.status = 'posted' and c."businessDay" <= p_asof
              group by 1),
       o as (select coalesce(gg.pid, r.pid) as pid, coalesce(gg.nm, r.nm) as nm, coalesce(gg.given, 0) as given,
                    coalesce(r.ret, 0) as ret, coalesce(r.rep, 0) as rep,
                    (select min(g.d) from g where g.pid = gg.pid and g.cum > coalesce(r.ret, 0) + coalesce(r.rep, 0)) as since
               from (select g.pid, max(g.nm) as nm, max(g.cum) as given from g group by g.pid) gg
               full join r on r.pid = gg.pid)
  select coalesce((select jsonb_agg(jsonb_build_object('partyId', o.pid, 'name', coalesce(app.kassa_party_label('employee', o.pid), o.nm, ''),
                                                       'given', o.given, 'returned', o.ret, 'reported', o.rep, 'balance', o.given - o.ret - o.rep, 'since', o.since,
                                                       'workDays', jsonb_array_length(app.school_days(o.since + 1, p_asof)),
                                                       'overdue', jsonb_array_length(app.school_days(o.since + 1, p_asof)) > app.kassa_adv_days(),
                                                       'negative', o.given - o.ret - o.rep < 0)
                                    order by o.since, o.pid)
                     from o where o.given - o.ret - o.rep <> 0), '[]'::jsonb)
$$;
revoke all on function app.kassa_accountables(text, date) from public, anon, authenticated;

-- Hisobdorning yopilmagan avanslari (FIFO, F2.6): naqd qaytim va avans hisobotlarining 4230 qismi eng eski avansdan boshlab yopadi; har avans —
--   qolgani (remaining) va taxminiy maqsadi (out_accountable "sourceSnapshot".purposeArticle). Doira — sinov kassasisiz (app.kassa_acc_open
--   bilan bir xil). RP-07 hisobdor kartochkasi (kassa_acc_card) va avans hisoboti oynasidagi statiya taklifi shundan.
create or replace function app.kassa_acc_fifo(p_party text)
returns table(doc_id text, day date, no int, amount numeric, purpose text, remaining numeric)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with adv as (select c.id, c."businessDay" as d, c.no, c.amount, c."sourceSnapshot" ->> 'purposeArticle' as purpose,
                      coalesce(sum(c.amount) over (order by c."businessDay", c."postedAt", c.id rows between unbounded preceding and 1 preceding), 0) as before
                 from public.cash_docs c join public.cash_desks k on k.id = c.desk and not k."isTest"
                where c."partyType" = 'employee' and c."partyId" = p_party and c.op = 'out_accountable' and c.status = 'posted'),
       cov as (select coalesce(sum(app.kassa_acc_part(c.id, c.op, c.amount)), 0) as s
                 from public.cash_docs c join public.cash_desks k on k.id = c.desk and not k."isTest"
                where c."partyType" = 'employee' and c."partyId" = p_party and c.op in ('in_acc_return', 'nc_adv_report') and c.status = 'posted')
  select adv.id, adv.d, adv.no, adv.amount, adv.purpose, least(adv.amount, greatest(adv.before + adv.amount - cov.s, 0)) from adv, cov
$$;
revoke all on function app.kassa_acc_fifo(text) from public, anon, authenticated;

-- Hisobdorning muddati o'tgan eng eski yopilmagan avansi sanasi (F2.6b): FIFO bo'yicha eng eski yopilmagan avansdan bugungacha o'tgan maktab
--   ish kunlari muddatdan (app.kassa_adv_days) ko'p bo'lsa — o'sha sana, aks holda NULL. Yangi avansni bloklash (sozlama) — kassa_doc_build,
--   kassa_doc_pay. Doira — app.kassa_acc_fifo bilan bir xil (sinov kassasisiz).
create or replace function app.kassa_acc_late(p_party text) returns date
language sql stable security definer set search_path = public, app, pg_temp as $$
  select s.since from (select min(f.day) as since from app.kassa_acc_fifo(p_party) f where f.remaining > 0) s
   where s.since is not null and jsonb_array_length(app.school_days(s.since + 1, app.fin_today())) > app.kassa_adv_days()
$$;
revoke all on function app.kassa_acc_late(text) from public, anon, authenticated;

-- Muddati o'tgan avans hisobotlari soni va summasi (eslatmalar — F1.24: «Kassa» sahifasi va Telegram nazorat qatori).
create or replace function app.kassa_acc_overdue(p_desk text, p_asof date) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object('n', count(*), 'sum', coalesce(sum((x ->> 'balance')::numeric), 0))
    from jsonb_array_elements(app.kassa_accountables(p_desk, p_asof)) x where (x ->> 'overdue')::boolean
$$;
revoke all on function app.kassa_acc_overdue(text, date) from public, anon, authenticated;

-- RP-22 haftalik KPI (F1.25) davr bo'yicha: kassa kunlari (yopilgan, o'z vaqtida — o'sha kuni yopilgan, tekshirilgan / tekshirilmagan,
--   qayta ochilgan), sanash farqlari (kunlar, kamomad, ortiqcha), bekor qilingan hujjatlar, «Boshqa xarajatlar» (EX-49) ulushi —
--   davrdagi naqd xarajat (EX statiyalari) ichida, davr oxirida muddati o'tgan avans hisobotlari.
--   acc-6: sanash farqi = kunni yopishdagi (cash_days.diff) va smena topshirishdagi (qabul qilingan topshirishlar sanashi, cash_counts)
--   farqlar; har sanash alohida (kamomad va ortiqcha bir-birini «yopmaydi»); "handoverDiffs" — shundan smena topshirishdagi farqlar soni.
create or replace function app.kassa_week_kpi(p_desk text, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object('from', p_from, 'to', p_to) || d.j || e.j || jsonb_build_object('voids', v.n) || jsonb_build_object('accOverdue', app.kassa_acc_overdue(p_desk, p_to))
    from (select jsonb_build_object(
                   'days', count(*), 'closed', count(*) filter (where x.status <> 'open'),
                   'onTime', count(*) filter (where x.status <> 'open' and (x."closedAt" at time zone 'Asia/Tashkent')::date <= x.day),
                   'verified', count(*) filter (where x.status = 'verified'), 'unverified', count(*) filter (where x.status = 'closed'),
                   'reopened', count(*) filter (where x."reopenCount" > 0),
                   'diffDays', count(*) filter (where coalesce(x.diff, 0) <> 0 or h.n > 0),
                   'shortage', coalesce(sum(-x.diff) filter (where x.diff < 0), 0) + coalesce(sum(h.short), 0),
                   'surplus', coalesce(sum(x.diff) filter (where x.diff > 0), 0) + coalesce(sum(h.over), 0),
                   'handoverDiffs', coalesce(sum(h.n), 0)) as j
            from public.cash_days x
            cross join lateral (select count(*) filter (where n.diff <> 0) as n, sum(-n.diff) filter (where n.diff < 0) as short,
                                       sum(n.diff) filter (where n.diff > 0) as over
                                  from public.cash_counts n where n."dayId" = x.id and n.kind = 'handover') h
           where x.desk = p_desk and x.day between p_from and p_to) d,
         (select jsonb_build_object('exTotal', coalesce(sum(l.amount), 0), 'ex49', coalesce(sum(l.amount) filter (where l."articleId" = 'EX-49'), 0),
                                    'ex49Share', case when coalesce(sum(l.amount), 0) > 0
                                                      then round(100 * coalesce(sum(l.amount) filter (where l."articleId" = 'EX-49'), 0) / sum(l.amount), 1) end) as j
            from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id join public.fin_articles a on a.id = l."articleId"
           where c.desk = p_desk and c.status = 'posted' and c.form = 'KO2' and l.cash and a.kind = 'EX' and c."businessDay" between p_from and p_to) e,
         (select count(*) as n from public.cash_docs c where c.desk = p_desk and c.status = 'void' and c."businessDay" between p_from and p_to) v
$$;
revoke all on function app.kassa_week_kpi(text, date, date) from public, anon, authenticated;

-- O'qish: RP-22 haftalik KPI — oxirgi N hafta (du–ya; joriy hafta — bugungacha). Direktor va 2-ro'yxat ko'radi.
create or replace function public.kassa_kpi(p_desk text, p_weeks int default 8) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_k public.cash_desks%rowtype; v_today date := app.fin_today();
  v_n int := least(greatest(coalesce(p_weeks, 8), 1), 26); v_mon date;
begin
  if not (app.is_admin() or app.fin_list2()) then raise exception 'Ruxsat yo''q: haftalik ko''rsatkichlar — Direktor, Moliya menejeri yoki buxgalter' using errcode = '42501'; end if;
  select * into v_k from public.cash_desks k where k.id = v_desk;
  if not found then raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:bad_desk'; end if;
  v_mon := v_today - (extract(isodow from v_today)::int - 1);
  return jsonb_build_object('ok', true, 'today', v_today, 'desk', jsonb_build_object('id', v_k.id, 'name', v_k.name, 'isTest', v_k."isTest"),
    'weeks', (select jsonb_agg(app.kassa_week_kpi(v_desk, w.m, least(w.m + 6, v_today)) order by w.m desc)
                from (select v_mon - 7 * i as m from generate_series(0, v_n - 1) i) w));
end $$;
revoke all on function public.kassa_kpi(text, int) from public, anon;
grant execute on function public.kassa_kpi(text, int) to authenticated;

-- Qabul qilinmay qolgan smena topshirish (g9, g6 qoldig'i): kutilayotgan topshirish oldingi kassa kuniga tegishli (kechasi qolib ketgan) yoki
--   2 soatdan ko'p (haqiqiy vaqt: "createdAt" — clock_timestamp) kutilmoqda — qabul qilinguncha kassada hujjat yozilmaydi va kun yopilmaydi.
--   Nazorat ro'yxati (kassa_checks → staleHandover) va Direktorning kunlik Telegram nazorat qatori (app.kassa_daily) — shu bitta qoida.
--   Ismlar — topshirish yozilgan paytdagi (names; email emas). Bo'lmasa — NULL.
create or replace function app.kassa_handover_stale(p_desk text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object('id', h.id, 'day', h.day, 'createdAt', h."createdAt", 'counted', h.counted,
                            'fromName', case when h."fromUid" is not null then coalesce(nullif(btrim(h.names ->> h."fromUid"), ''), h."fromUid") end,
                            'toName', coalesce(nullif(btrim(h.names ->> h."toUid"), ''), h."toUid"))
    from public.cash_handovers h
   where h.desk = p_desk and h.status = 'pending' and (h.day < app.fin_today() or h."createdAt" < now() - interval '2 hours')
   order by h."createdAt" limit 1
$$;
revoke all on function app.kassa_handover_stale(text) from public, anon, authenticated;

-- ---------- O'qish: nazorat ro'yxati (RP-06) ----------
--   Faktlar (baho va matn — mijozda): raqam bo'shliqlari, yopilmagan / tekshirilmagan kunlar, qarorsiz kamomad, sanash farqlari,
--   bekor qilish va qayta ochishlar, tasdiq kutayotgan va berilmagan so'rovlar, eski qaytarishlar, fiskal cheksiz kirimlar, «boshqa»
--   tomonlar, kech (oflayn) yozuvlar, asl nusxani qayta chiqarish, darvozasiz naqd maosh, KO-4 chop etilmagan kunlar, limit,
--   moslik (P1/P4/P5/P8), hisobdorlardagi pul (4230) muddati va manfiy qoldiq, xodimlar zimmasidagi kamomad (4730),
--   rahbar / ta'sischiga berilgan pul (4290 / 4890), onlayn kassa Z-hisoboti (tekshirilmagan kunlarda kiritilmagan / mos emas; kun
--   yopilgandan keyin o'zgartirilgani — crit-4), kontragent turi o'zgarishlari va tasdiqlanmagan turlar (sec-3),
--   kassa ishga tushishidan oldingi sanali, keyin kiritilgan naqd yozuvlar (crit-1), kassani to'xtatish va qayta ishga tushirish (§9),
--   xodim kartasiga bog'lanmagan kassa hisoblari (sec-4); sanash farqlari smena topshirishdagilari bilan (acc-6); e'lon qilingan, hali
--   bog'lanmagan yozuvlar — qurilma navbati (48 soatdan oshgan) va «Q» blankalari (state-2, crit-3).
create or replace function public.kassa_checks(p_desk text default 'main') returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_today date := app.fin_today(); v_limit numeric; v_bal numeric;
  v_test boolean; v_m0 date := date_trunc('month', app.fin_today())::date; v_first date; v_skip tstzrange[]; v_restarts jsonb := '[]'::jsonb;
  v_direct jsonb;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  v_test := coalesce((select k."isTest" from public.cash_desks k where k.id = v_desk), false);
  -- F2.9: pul jadvallariga to'g'ridan-to'g'ri yozuv detektori (rejim, oxirgi 7 kundagi yozuvlar) — faqat Direktorga (fin-guard.sql)
  if app.is_admin() and to_regprocedure('app.fin_guard_brief()') is not null then
    execute 'select app.fin_guard_brief()' into v_direct;
  end if;
  select o."cashLimit" into v_limit from public.fin_org o where o.id = 'main';
  v_bal := coalesce(app.kassa_desk_balance(v_desk), 0);
  -- birinchi ishga tushgan kun (app.kassa_periods; kassa to'xtatilib qayta ishga tushirilgan bo'lsa ham — birinchisi)
  v_first := (app.kassa_periods('main') ->> 'first')::date;
  -- Kassani to'xtatish va qayta ishga tushirishlar (ishga-tushirish §9): har to'xtatish uchun oxirgi sanash (qayta sanalganlari o'rniga) —
  --   oxirgi kun oxiri, komissiya sanagan summa, farq dalolatnomasi va to'xtatilgan davrdagi kassa hujjatisiz naqd harakat.
  --   Har yozuv bitta joyda: «rows» — sanasi to'xtatilgan davrda (oxirgi kassa kunidan KEYIN, qayta ishga tushirish kunidan oldin — kassa
  --   ishlamagan kunlar, app.kassa_pre_day), qachon kiritilganidan qat'i nazar (keyin Direktor kiritgan kechikkan qog'oz ham — farqni
  --   tushuntiradi), keyingi to'xtatilgan davrlar oynasida kiritilganlaridan tashqari; oxirgi kassa kuni va undan oldingi kassa kunlari
  --   sanali hujjatisiz yozuv — moslikda (g4v-4: kassa ishlagan barcha davrlar); «backdated» — shu to'xtatilgan davr oynasida
  --   (to'xtatilgandan qayta ishga tushirish kunigacha) kiritilgan, sanasi oxirgi kassa kuni yoki undan oldingi (g4r-2: endi bunday yozuv
  --   qabul qilinmaydi — ro'yxat himoya chizig'i bo'lib qoladi, yangi yozuvlar uchun bo'sh). v_skip — barcha to'xtatilgan davr oynalari:
  --   «preLive» ularda kiritilgan yozuvni sanamaydi (u «backdated» da).
  if not v_test then
    with ev as (select distinct on (y.data ->> 'prevDay') y.day, (y.data ->> 'prevDay')::date as prev_day, (y.data ->> 'prevClosing')::numeric as prev_closing,
                       (y.data ->> 'amount')::numeric as counted, (y.data ->> 'delta')::numeric as delta, (y.data ->> 'pausedFrom')::timestamptz as paused_from,
                       y.data ->> 'docId' as doc_id
                  from public.cash_day_events y
                 where y.desk = v_desk and y.kind = 'opening' and y.data ->> 'restart' = 'true'
                 order by y.data ->> 'prevDay', y.at desc, y.id desc),
         r as (select e.*, (select c.no from public.cash_docs c where c.id = e.doc_id and c.status = 'posted') as doc_no,
                      exists (select 1 from public.cash_days d where d.desk = v_desk and d.day >= e.day) as started,
                      app.kassa_cash_rows(e.prev_day + 1, e.day - 1, null, null,
                                          (select array_agg(tstzrange(w.paused_from, w.day::timestamp at time zone 'Asia/Tashkent', '[)')) from ev w
                                            where w.prev_day > e.prev_day and w.paused_from is not null)) as rows,
                      case when e.paused_from is not null
                           then app.kassa_cash_rows(e.prev_day - 400, e.prev_day, e.paused_from, e.day::timestamp at time zone 'Asia/Tashkent') end as back
                 from ev e where e.day >= v_today - 400)
    select coalesce((select jsonb_agg(jsonb_build_object('startDay', r.day, 'prevDay', r.prev_day, 'prevClosing', r.prev_closing,
                                                         'counted', r.counted, 'delta', r.delta, 'docNo', r.doc_no, 'started', r.started,
                                                         'rows', r.rows, 'backdated', r.back,
                                                         'unexplained', r.delta - ((r.rows ->> 'in')::numeric - (r.rows ->> 'out')::numeric)
                                                                        - coalesce((r.back ->> 'in')::numeric - (r.back ->> 'out')::numeric, 0))
                                      order by r.day desc) from r), '[]'::jsonb),
           (select array_agg(tstzrange(w.paused_from, w.day::timestamp at time zone 'Asia/Tashkent', '[)')) from ev w where w.paused_from is not null)
      into v_restarts, v_skip;
  end if;
  return jsonb_build_object('ok', true, 'today', v_today, 'isTest', v_test, 'cashStep', app.kassa_step(),
    'gaps', (select coalesce(jsonb_agg(jsonb_build_object('year', y.year, 'problems', y.g)), '[]'::jsonb)
               from (select k.year, app.kassa_gap_check(v_desk, k.year) as g from (select distinct year from public.doc_counters where desk = v_desk) k) y
              where jsonb_array_length(y.g) > 0),
    'staleOpenDay', (select d.day from public.cash_days d where d.desk = v_desk and d.status = 'open' and d.day < v_today),
    -- g9 (g6 qoldig'i): qabul qilinmay qolgan smena topshirish (oldingi kassa kuniniki yoki 2 soatdan ko'p kutilmoqda) — app.kassa_handover_stale
    'staleHandover', app.kassa_handover_stale(v_desk),
    'unverifiedDays', coalesce((select jsonb_agg(d.day order by d.day) from public.cash_days d where d.desk = v_desk and d.status = 'closed'), '[]'::jsonb),
    'undecidedShortages', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'day', c."businessDay", 'amount', c.amount) order by c."businessDay")
                                      from public.cash_docs c where c.desk = v_desk and c.op = 'out_shortage' and c.status = 'posted' and c.decision is null), '[]'::jsonb),
    -- sanash farqlari (acc-6): kunni yopishdagi ("diff"; ochiq kunda 0) va smena topshirishdagi ("handover" — qabul qilingan topshirishlar
    --   sanashidagi farqlar, vaqt tartibida) — ikkalasidan biri bo'lgan kunlar
    'diffs30', coalesce((select jsonb_agg(jsonb_build_object('day', d.day, 'diff', coalesce(d.diff, 0), 'handover', h.diffs) order by d.day)
                           from public.cash_days d
                           cross join lateral (select coalesce(jsonb_agg(n.diff order by n.at, n.id), '[]'::jsonb) as diffs from public.cash_counts n
                                                where n."dayId" = d.id and n.kind = 'handover' and n.diff <> 0) h
                          where d.desk = v_desk and d.day >= v_today - 30 and (coalesce(d.diff, 0) <> 0 or jsonb_array_length(h.diffs) > 0)), '[]'::jsonb),
    'voids30', (select count(*) from public.cash_docs c where c.desk = v_desk and c.status = 'void' and c."businessDay" >= v_today - 30),
    'reopens30', (select count(*) from public.cash_day_events e where e.desk = v_desk and e.kind = 'reopen' and e.at >= now() - interval '30 days'),
    'waitingApproval', (select count(*) from public.cash_docs c where c.desk = v_desk and c.status = 'draft'),
    'approvedUnpaid', (select count(*) from public.cash_docs c where c.desk = v_desk and c.status = 'approved'),
    'fiscalExempt30', (select count(*) from public.cash_docs c where c.desk = v_desk and c."fiscalExempt" and c.status = 'posted' and c."businessDay" >= v_today - 30),
    'otherParties30', (select count(*) from public.cash_docs c where c.desk = v_desk and c."partyType" = 'other' and c.status = 'posted' and not c."isSystem" and c."businessDay" >= v_today - 30),
    'late30', (select count(*) from public.cash_docs c where c.desk = v_desk and c.late and c.status = 'posted' and c."businessDay" >= v_today - 30),
    -- yuridik shaxslarga (yetkazib beruvchi / tashkilot; tasdiqlanmagan «jismoniy shaxs» / «boshqa» ham) kassadan naqd xarajat (F1.27) —
    --   buxgalter ko'rib chiqadi. Hujjatda saqlangan belgi bo'yicha (sec-3: kontragent keyin qayta tasniflansa ham o'tgan to'lov yashirinmaydi;
    --   belgidan oldingi hujjatlar — kontragentning hozirgi turi bo'yicha); g8: «Boshqa» tomonga asos hujjati bilan xarajat ham (belgi bo'yicha)
    'orgCash30', (select jsonb_build_object('count', count(*), 'sum', coalesce(sum(c.amount), 0)) from public.cash_docs c
                   where c.desk = v_desk and c.op = 'out_expense' and c.status = 'posted'
                     and ((c."partyType" = 'counterparty' and coalesce(c."orgCash", app.kassa_is_org(c."partyId")))
                          or (c."partyType" = 'other' and coalesce(c."orgCash", false)))
                     and c."businessDay" >= v_today - 30),
    -- kontragent turi o'zgarishlari (sec-3; o'zgarishlar tarixi — change_log): oxirgi 30 kunda turi o'zgargan yoki «jismoniy shaxs» /
    --   «boshqa» turi bilan qo'shilgan kontragentlar — eski → yangi tur, kim (ism, email emas), qachon, tur hozir tasdiqlanganmi (ma'lumot uchun);
    --   g9 (g5 qoldig'i): turni kim (ism — app.kassa_user_label, email emas) va qachon tasdiqlagan (fin_counterparties."kindConfirmedBy" / "At")
    'cpKinds30', coalesce((select jsonb_agg(jsonb_build_object('id', l.row_id, 'name', coalesce(c.name, ''), 'from', l.changes -> 'kind' ->> 0, 'to', l.changes -> 'kind' ->> 1,
                                                               'byName', case when l.actor_uid is not null then app.kassa_user_label(u.name, u."staffRefType", u."staffRefId", l.actor_uid) end,
                                                               'at', l.at, 'confirmed', coalesce(c."kindConfirmedBy" is not null, false),
                                                               'confirmedByName', case when c."kindConfirmedBy" is not null
                                                                                       then app.kassa_user_label(cu.name, cu."staffRefType", cu."staffRefId", c."kindConfirmedBy") end,
                                                               'confirmedAt', c."kindConfirmedAt") order by l.at desc, l.id desc)
                             from public.change_log l
                             left join public.fin_counterparties c on c.id = l.row_id
                             left join public.users u on u.id = l.actor_uid
                             left join public.users cu on cu.id = c."kindConfirmedBy"
                            where l.tbl = 'fin_counterparties' and l.changes ? 'kind' and l.at >= now() - interval '30 days'
                              and (l.op = 'UPDATE' or (l.op = 'INSERT' and l.changes -> 'kind' ->> 1 in ('person', 'other')))), '[]'::jsonb),
    -- tasdiqlanmagan «jismoniy shaxs» / «boshqa» kontragentlar (sec-3): tasdiqlanguncha yuridik shaxs hisoblanadi (kassadan naqd to'lovga
    --   Direktor tasdig'i) — buxgalter yoki Direktor turini tasdiqlaydi (fin-core.sql: fin_counterparty_confirm)
    'cpUnconfirmed', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'kind', c.kind, 'stir', c.stir) order by c.name, c.id)
                                 from public.fin_counterparties c where c.active and c.kind in ('person', 'other') and c."kindConfirmedBy" is null), '[]'::jsonb),
    -- sec-4: xodim kartasiga bog'lanmagan kassa hisoblari (kassir — asosiy yoki qo'shimcha lavozim, g'aznachi, Moliya menejeri, buxgalter):
    --   kassa hujjatlaridagi ism kartadan olinadi (HR); bog'lanmagan hisobda — foydalanuvchi o'zi yozgan va o'zgartira oladigan ism, kamomad
    --   «xodim zimmasiga» qarorida esa standart javobgar yo'q. Direktor «Foydalanuvchilar»da hisobni HR yozuviga (kartaga) bog'laydi
    'unlinkedUsers', coalesce((select jsonb_agg(jsonb_build_object('uid', u.id, 'name', app.kassa_user_label(u.name, u."staffRefType", u."staffRefId", u.id),
                                                                  'role', u.role, 'kassir', app.u_has(u.role, u."extraRoles", 'kassir')) order by u.role, u.id)
                                 from public.users u
                                where coalesce(nullif(u.status, ''), 'active') = 'active'
                                  and (u.role in ('treasurer', 'finance_mgr', 'accountant') or app.u_has(u.role, u."extraRoles", 'kassir'))
                                  and cardinality(app.kassa_user_cards(u.id)) = 0), '[]'::jsonb),
    'reissues30', (select count(*) from public.cash_prints x where x.desk = v_desk and x.mode = 'reissue' and x.at >= app.fin_now() - interval '30 days'),
    -- Sh-8 B15: bankka topshirish jadvali va oxirgi 30 kunda o'tkazib yuborilgan topshirish kunlari — jadvaldagi (yopilgan) kun oxirida
    --   qoldiq qoldiriladigan summadan ko'p bo'lgan, o'sha kuni «Bankka topshirish» orderi yo'q. Sinov kassasida — yo'q (bankka topshirilmaydi)
    'deposit', case when not v_test then (select jsonb_build_object('days', to_jsonb(coalesce(dc.days, '{}'::int[])), 'keep', coalesce(dc.keep, 0))
                                            from app.kassa_deposit_cfg() dc) end,
    'depositMissed30', case when v_test then '[]'::jsonb else coalesce((select jsonb_agg(d.day order by d.day)
                                   from public.cash_days d cross join app.kassa_deposit_cfg() dc
                                  where d.desk = v_desk and d.status <> 'open' and d.day between v_today - 30 and v_today - 1
                                    and extract(isodow from d.day)::int = any(coalesce(dc.days, '{}'::int[]))
                                    and coalesce(d.closing, 0) > coalesce(dc.keep, 0)
                                    and not exists (select 1 from public.cash_docs c where c.desk = d.desk and c.op = 'out_bank'
                                                       and c.status = 'posted' and c."businessDay" = d.day)), '[]'::jsonb) end,
    -- F2.13: Direktor qarorini kutayotgan qayta tasnif so'rovlari va oxirgi 30 kunda tasdiqlanganlari (kassa-fix.sql)
    'fixPending', (select count(*) from public.cash_doc_fixes f where f.desk = v_desk and f.status = 'pending'),
    'fixes30', (select count(*) from public.cash_doc_fixes f where f.desk = v_desk and f.status = 'approved' and f."actDay" >= v_today - 30),
    -- F2.8 (INV-16): oylik komissiya inventarizatsiyasi — oxirgi 3 ta tugagan oyda oyning oxirgi yopilgan kassa kuni oylik / yillik sanash
    --   bilan yopilmagan (oxirgi yopish sanashi bo'yicha) oylar. Sinov kassasida — yo'q
    'invMissing', case when v_test then '[]'::jsonb else
                   coalesce((select jsonb_agg(jsonb_build_object('month', x.m, 'lastDay', x.day) order by x.m)
                               from (select distinct on (to_char(d.day, 'YYYY-MM')) to_char(d.day, 'YYYY-MM') as m, d.day, d.id
                                       from public.cash_days d
                                      where d.desk = v_desk and d.status <> 'open' and d.day < v_m0 and d.day >= (v_m0 - interval '3 months')::date
                                      order by to_char(d.day, 'YYYY-MM'), d.day desc) x
                              where coalesce((select n.kind from public.cash_counts n where n."dayId" = x.id and n.kind in ('close', 'monthly', 'yearly')
                                               order by n.at desc, n.id desc limit 1), 'close') not in ('monthly', 'yearly')), '[]'::jsonb) end,
    'staleRefunds', (select count(*) from public.cash_docs c where c.desk = v_desk and c.op = 'out_refund' and c.status = 'approved'
                       and c."dirApprovedAt" < app.fin_now() - interval '1 day'),
    'salaryGateOff30', (select count(*) from public.cash_docs c where c.desk = v_desk and c.op = 'out_salary' and c.status = 'posted'
                          and c."sourceSnapshot" ->> 'gateOff' = 'true' and c."businessDay" >= v_today - 30),
    -- yopilgan, lekin kassa kitobi varag'i (KO-4) hali chop etilmagan kunlar (2 nusxa imzolanishi kerak). g9: asl nusxasi — 2-ro'yxat
    --   (buxgalter) chiqargan nusxa varaqni «chop etilgan» qilmaydi (asl nusxani kassir yoki Direktor chiqaradi — kassa_print_mark)
    'unprintedBooks30', coalesce((select jsonb_agg(d.day order by d.day) from public.cash_days d
                                   where d.desk = v_desk and d.status <> 'open' and d.day >= v_today - 30
                                     and not exists (select 1 from public.cash_prints x where x."dayId" = d.id and x.kind = 'book' and x.version = d."reopenCount"
                                                        and coalesce(x."byOp", x.mode <> 'copy'))), '[]'::jsonb),
    -- yopish paytida «hali o'tkazilmagan» (oflayn navbatdagi) yozuv bilan yopilgan kunlar
    'pendingDays30', (select count(*) from public.cash_days d where d.desk = v_desk and d.status <> 'open' and coalesce(d."pendingCount", 0) > 0 and d.day >= v_today - 30),
    -- state-2, crit-3: e'lon qilingan, hali bog'lanmagan yozuvlar (app.kassa_day_pending) — qurilma navbati yozuvi kuni 2 kundan (48 soatdan)
    --   oshgan, kech kirim orderi hali kelmagan (navbat yo'qolgan, o'chirilgan yoki yozuv o'ylab topilgan bo'lishi mumkin); «Q» blankalari —
    --   kun tekshirilguncha (kiritilib, tekshiruvchi izoh bilan tasdiqlaydi). Tekshirilmagan kunlar va oxirgi 30 kun
    'pendingOpen', coalesce((select jsonb_agg(jsonb_build_object('day', x.day, 'status', x.status, 'n', (x.p ->> 'n')::int, 'sum', (x.p ->> 'sum')::numeric,
                                                                 'refs', x.p -> 'refs', 'paperCount', (x.p ->> 'paperCount')::int, 'paperSum', (x.p ->> 'paperSum')::numeric,
                                                                 'paperNos', x.p ->> 'paperNos') order by x.day)
                               from (select d.day, d.status, app.kassa_day_pending(d.id) as p from public.cash_days d
                                      where d.desk = v_desk and d.status <> 'open' and (d.status = 'closed' or d.day >= v_today - 30)
                                        and (jsonb_array_length(d."pendingRefs") > 0 or d."paperCount" > 0
                                             or exists (select 1 from public.cash_counts n where n."dayId" = d.id and n.kind = 'handover' and jsonb_array_length(n."pendingRefs") > 0))) x
                              where ((x.p ->> 'n')::int > 0 and x.day <= v_today - 2) or ((x.p ->> 'paperCount')::int > 0 and x.status = 'closed')), '[]'::jsonb),
    'zCheck', app.kassa_z_check(),   -- reliz 63: tekshiruv vaqtincha o'chirilgan bo'lsa — «mos» emas, «o'chirilgan» ko'rsatiladi
    -- onlayn kassa Z-hisoboti (F1.26): yopilgan, hali tekshirilmagan kunlarda — kiritilmagan, «yo'q» yoki tizim bilan mos emas
    'zreport', case when v_test then '[]'::jsonb else
                 coalesce((select jsonb_agg(jsonb_build_object('day', x.day, 'recorded', (x.z ->> 'recorded')::boolean, 'missing', (x.z ->> 'missing')::boolean,
                                                               'diffCash', x.z -> 'diffCash', 'diffCard', x.z -> 'diffCard') order by x.day)
                             from (select d.day, app.kassa_z_state(d.id) as z from public.cash_days d where d.desk = v_desk and d.status = 'closed') x
                            where not coalesce((x.z ->> 'ok')::boolean, true)), '[]'::jsonb) end,
    -- Z-hisobot kun yopilgandan keyin kiritilgan yoki tuzatilgan kunlar (crit-4; «afterClose» belgili hodisa, kassa_day_z): tekshirilmagan
    --   kunlar va oxirgi 30 kun — necha marta, oxirgisini kim (ism) va qachon. Kunni o'sha xodim tekshira olmaydi; buxgalter qog'ozdagi Z bilan
    --   solishtiradi (kassir xatosini tuzatgan bo'lishi ham, farqni yashirgan bo'lishi ham mumkin)
    'zChanged30', case when v_test then '[]'::jsonb else
                    coalesce((select jsonb_agg(jsonb_build_object('day', x.day, 'status', x.status, 'n', x.n, 'at', x.at,
                                                                  'byName', app.kassa_user_label(u.name, u."staffRefType", u."staffRefId", x.by_uid)) order by x.day)
                                from (select d.day, d.status, count(*) as n, max(e.at) as at, (array_agg(e."byUid" order by e.at desc, e.id desc))[1] as by_uid
                                        from public.cash_days d
                                        join public.cash_day_events e on e."dayId" = d.id and e.kind = 'zreport' and e.data ->> 'afterClose' = 'true'
                                       where d.desk = v_desk and (d.status = 'closed' or d.day >= v_today - 30)
                                         and not app.kassa_z_off(d.day, case when d.status = 'verified' then d."verifiedAt" end)
                                       group by d.id, d.day, d.status) x
                                left join public.users u on u.id = x.by_uid), '[]'::jsonb) end,
    'limit', jsonb_build_object('cashLimit', coalesce(v_limit, 0), 'set', coalesce(v_limit, 0) > 0, 'balance', v_bal,
                                'exceeded', coalesce(v_limit, 0) > 0 and v_bal > v_limit,
                                'days30', case when coalesce(v_limit, 0) > 0 then
                                            (select count(*) from public.cash_days d where d.desk = v_desk and d.status <> 'open' and d.closing > v_limit and d.day >= v_today - 30)
                                          else 0 end),
    -- moslik (kassa-links.sql: app.kassa_reconcile) — faqat asosiy kassa
    'reconcile', case when v_test then jsonb_build_object('live', false, 'total', 0) else app.kassa_reconcile(v_today - 30, v_today) end,
    -- hisobdorlardagi pul (4230): app.kassa_accountables — berilgan − naqd qaytarilgan − avans hisobotlari; hisobot muddati — sozlama
    --   (app.kassa_adv_days, standart 3 ish kuni; §4.9);
    --   manfiy qoldiq ham («negative»)
    'accountable', app.kassa_accountables(v_desk, v_today),
    -- F2.6: hisobdorlarga qarzimiz (6970): tasdiqlangan avans hisobotidagi ortiqcha sarf − «Ortiqcha sarfni qoplash» orderlari
    'accDue', coalesce((select jsonb_agg(jsonb_build_object('partyId', x.pid, 'name', coalesce(app.kassa_party_label('employee', x.pid), x.nm, ''), 'due', x.due)
                                         order by x.pid)
                          from (select c."partyId" as pid, max(c."partyName") as nm, app.kassa_acc_due(c."partyId", v_desk) as due
                                  from public.cash_docs c
                                 where c."partyType" = 'employee' and c.op in ('nc_adv_report', 'out_overspend') and c.status = 'posted'
                                 group by c."partyId") x
                         where x.due <> 0), '[]'::jsonb),
    -- xodimlar zimmasidagi kamomad (4730, acc-4): Direktor qarori bilan yozilgan − kassaga qoplangani («Kamomadni qoplash (xodim)»);
    --   qolgani — qoplash orderi yoki ish haqidan ushlash (buxgalter). Xodim kartasiga bog'lanmagan kassir qarori («boshqa» tomon,
    --   kassadan qoplab bo'lmaydi) ham ismi bilan ko'rinadi ("linked": false). Doira — app.kassa_damage_open bilan bir xil.
    'damage', coalesce((select jsonb_agg(jsonb_build_object('partyId', x.pid, 'name', coalesce(app.kassa_party_label('employee', x.pid), x.nm, ''),
                                                            'charged', x.dt, 'repaid', x.kt, 'balance', x.dt - x.kt, 'since', x.since, 'linked', x.pid is not null)
                                         order by x.since, x.nm)
                         from (select y.pid, max(y.nm) as nm, sum(y.dt) as dt, sum(y.kt) as kt, min(y.d) filter (where y.dt > 0) as since
                                 from (select case when c."partyType" = 'employee' then c."partyId" end as pid,
                                              case when c."partyType" = 'employee' then c."partyId" else 'other:' || lower(btrim(c."partyName")) end as k,
                                              c."partyName" as nm, c."businessDay" as d,
                                              case when l.debit = '4730' then l.amount else 0 end as dt, case when l.credit = '4730' then l.amount else 0 end as kt
                                         from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
                                        where c.status = 'posted' and (l.debit = '4730' or l.credit = '4730') and c."partyType" in ('employee', 'other')
                                          and case when v_test then c.desk = v_desk
                                                   else not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest") end) y
                                group by y.k, y.pid) x
                        where x.dt - x.kt <> 0), '[]'::jsonb),
    -- rahbar / ta'sischiga berilgan pul: buxgalter shu oy ichida tasniflaydi (dividend, ish haqi …) — hech qachon xarajat emas
    'handover', (select jsonb_build_object(
                   'monthCount', count(*) filter (where c."businessDay" >= v_m0), 'monthSum', coalesce(sum(c.amount) filter (where c."businessDay" >= v_m0), 0),
                   'earlierCount', count(*) filter (where c."businessDay" < v_m0), 'earlierSum', coalesce(sum(c.amount) filter (where c."businessDay" < v_m0), 0))
                   from public.cash_docs c where c.desk = v_desk and c.op = 'out_handover' and c.status = 'posted' and c."businessDay" >= v_today - 92),
    -- kassa ishga tushishidan OLDINGI sanali, ishga tushgandan KEYIN kiritilgan kassa hujjatisiz naqd yozuvlar (crit-1: kech kelgan
    --   to'lov / xarajat qog'ozi — Direktor haqiqiy sanasi bilan kiritadi): turi bo'yicha soni va summasi. Buxgalter ularni boshlang'ich
    --   qoldiq sanashi bilan solishtiradi — o'sha pul sanashga kirgan bo'lishi va ikkinchi marta (bugungi sana bilan) kiritilmagan bo'lishi kerak.
    --   Chegara — BIRINCHI ishga tushgan kun (g4v-3: qayta ishga tushirilgandan keyin ham birinchi davrda kiritilganlari yo'qolmaydi);
    --   to'xtatilgan davr sanalari bu yerga kirmaydi (ular «restarts» ro'yxatida), kassa ishlagan kunlarniki — moslikda («reconcile»).
    'preLive', case when v_test or v_first is null then null
                    else jsonb_build_object('goLive', v_first, 'to', v_first - 1)
                         || app.kassa_cash_rows(v_first - 400, v_first - 1, v_first::timestamp at time zone 'Asia/Tashkent', null, v_skip) end,
    -- kassani to'xtatish va qayta ishga tushirish (ishga-tushirish §9): to'xtatilgan bo'lsa — qachondan; oxirgi 400 kundagi qayta ishga
    --   tushirishlar (har to'xtatish uchun oxirgi sanash — qayta sanalganlari o'rniga) — oxirgi kun oxiri, komissiya sanagan summa, farq
    --   dalolatnomasi va to'xtatilgan davrdagi kassa hujjatisiz naqd harakat; izohlanmagan farq = farq − (shu harakat kirimi − chiqimi):
    --   0 bo'lmasa — buxgalter «Q» jurnali bilan tekshiradi (texnik 0000 yozuvi orqasida kamomad / ortiqcha qolmasin).
    'paused', case when v_test then null else
                (select jsonb_build_object('day', (k."pausedAt" at time zone 'Asia/Tashkent')::date,
                                           'lastDay', (select max(d.day) from public.cash_days d where d.desk = k.id))
                   from public.cash_desks k where k.id = v_desk and k."pausedAt" is not null) end,
    --   Oxirgi 400 kundagi qayta ishga tushirishlar (yuqorida hisoblangan: «rows», «backdated», izohlanmagan farq).
    'restarts', v_restarts) || jsonb_build_object('direct', v_direct);
end $$;
revoke all on function public.kassa_checks(text) from public, anon;
grant execute on function public.kassa_checks(text) to authenticated;

-- ---------- O'qish: RP-07 — hisobdor kartochkasi (F2.6) ----------
--   p_party bo'sh — ro'yxat: hisobdor qoldig'i (4230), hisobdorga qarzimiz (6970) yoki tasdiq kutayotgan avans hisoboti bor xodimlar — eng eski
--   yopilmagan avans sanasi, ish kunlarida yoshi, muddati o'tganlik (sozlama — app.kassa_adv_days, standart 3 ish kuni; §4.9 / FD-14;
--   maktabning dam olish kunlari sanalmaydi).
--   p_party berilsa — bitta xodim: qoldiqlar, yopilmagan avanslar (FIFO, maqsadi bilan), tasdiq kutayotgan hisobot, barcha o'tkazilgan
--   hujjatlar (avans, qaytim, avans hisoboti — 4230 va 6970 qismlari, ortiqcha sarfni qoplash). Doira — sinov kassasisiz. Kim: kassa
--   hujjatlarini ko'radiganlar (kassir, g'aznachi, Moliya menejeri, buxgalter, Direktor).
create or replace function public.kassa_acc_card(p_party text default null) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_today date := app.fin_today(); v_pid text; v_name text; v_days int := app.kassa_adv_days();
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  if nullif(btrim(coalesce(p_party, '')), '') is null then
    return jsonb_build_object('ok', true, 'today', v_today, 'advDays', v_days, 'list', coalesce((
      select jsonb_agg(jsonb_build_object('partyId', x.pid, 'name', coalesce(app.kassa_party_label('employee', x.pid), x.nm, ''),
                                          'open', x.open, 'due', x.due, 'pending', x.pend > 0, 'since', a.since,
                                          'workDays', case when a.since is not null then jsonb_array_length(app.school_days(a.since + 1, v_today)) end,
                                          'overdue', a.since is not null and jsonb_array_length(app.school_days(a.since + 1, v_today)) > v_days)
                       order by a.since nulls last, x.pid)
        from (select c."partyId" as pid, max(c."partyName") as nm, app.kassa_acc_open(c."partyId") as open, app.kassa_acc_due(c."partyId") as due,
                     count(*) filter (where c.op = 'nc_adv_report' and c.status = 'draft') as pend
                from public.cash_docs c join public.cash_desks k on k.id = c.desk and not k."isTest"
               where c."partyType" = 'employee' and c.op in ('out_accountable', 'in_acc_return', 'nc_adv_report', 'out_overspend')
                 and c.status in ('posted', 'draft')
               group by c."partyId") x
        left join lateral (select min(f.day) as since from app.kassa_acc_fifo(x.pid) f where f.remaining > 0) a on true
       where x.open <> 0 or x.due <> 0 or x.pend > 0), '[]'::jsonb));
  end if;
  select k.o_id, k.o_name into v_pid, v_name from app.kassa_party('employee', p_party, null) k;
  return jsonb_build_object('ok', true, 'today', v_today, 'advDays', v_days,
    'party', jsonb_build_object('id', v_pid, 'name', coalesce(app.kassa_party_label('employee', v_pid), v_name), 'left', app.kassa_emp_left(v_pid)),
    'open', app.kassa_acc_open(v_pid), 'due', app.kassa_acc_due(v_pid),
    'aging', coalesce((select jsonb_agg(jsonb_build_object('docId', f.doc_id, 'day', f.day, 'no', f.no, 'amount', f.amount, 'remaining', f.remaining,
                                                          'purposeArticle', f.purpose, 'workDays', jsonb_array_length(app.school_days(f.day + 1, v_today)),
                                                          'overdue', jsonb_array_length(app.school_days(f.day + 1, v_today)) > v_days)
                                        order by f.day, f.no)
                         from app.kassa_acc_fifo(v_pid) f where f.remaining > 0), '[]'::jsonb),
    'pending', (select jsonb_build_object('id', c.id, 'amount', c.amount, 'createdAt', c."createdAt", 'requestedBy', c."requestedBy",
                                          'requestedByName', app.kassa_names(array[c."requestedBy"]) ->> c."requestedBy",
                                          'overspend', coalesce((c."sourceSnapshot" ->> 'overspend')::numeric, 0))
                  from public.cash_docs c where c.op = 'nc_adv_report' and c.status = 'draft' and c."partyId" = v_pid order by c."createdAt" limit 1),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'day', c."businessDay", 'form', c.form, 'op', c.op, 'series', c.series, 'no', c.no,
                                                          'amount', c.amount,
                                                          'acc', case when c.op = 'out_overspend' then 0 else app.kassa_acc_part(c.id, c.op, c.amount) end,
                                                          'due', case c.op when 'nc_adv_report' then c.amount - app.kassa_acc_part(c.id, c.op, c.amount)
                                                                           when 'out_overspend' then c.amount else 0 end,
                                                          'basis', c.basis, 'purposeArticle', c."sourceSnapshot" ->> 'purposeArticle')
                                        order by c."businessDay", c."postedAt", c.id)
                         from public.cash_docs c join public.cash_desks k on k.id = c.desk and not k."isTest"
                        where c."partyType" = 'employee' and c."partyId" = v_pid and c.status = 'posted'
                          and c.op in ('out_accountable', 'in_acc_return', 'nc_adv_report', 'out_overspend')), '[]'::jsonb));
end $$;
revoke all on function public.kassa_acc_card(text) from public, anon;
grant execute on function public.kassa_acc_card(text) to authenticated;

-- ---------- Direktorning kunlik Telegram hisoboti uchun kassa bloki va nazorat qatori (RP-05) ----------
--   director_daily (telegram.sql) shu funksiyani DINAMIK chaqiradi: kassa moduli o'rnatilmagan bo'lsa — blok yo'q.
--   NULL — kassa hali ishlatilmayapti (ishga tushirish sanasi yo'q va birorta kassa kuni ochilmagan).
--   day — shu kunning kassa varag'i (jamlari KO-4 va kunlik hisobot bilan AYNAN bir manbadan); control — nazorat qatori.
create or replace function app.kassa_daily(p_day date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_day date := coalesce(p_day, app.fin_today()); v_d public.cash_days%rowtype; v_open public.cash_days%rowtype; v_last public.cash_days%rowtype;
  v_o public.fin_org%rowtype; v_k public.cash_desks%rowtype; v_bal numeric; v_j jsonb; v_closed boolean; v_rec jsonb;
begin
  select * into v_k from public.cash_desks k where k.id = 'main';
  select * into v_o from public.fin_org o where o.id = 'main';
  if v_k.id is null or (v_o."kassaGoLive" is null and not exists (select 1 from public.cash_days d where d.desk = 'main')) then return null; end if;
  -- moslik — kassa ishlagan barcha davrlar bo'yicha (g4v-4; to'xtatilgan kassada ham — oxirgi kassa kunigacha): «live» — moslik
  --   tekshiriladimi (kassa hech bo'lmasa bir marta ishga tushgan)
  v_rec := app.kassa_reconcile(v_day - 6, v_day);
  select * into v_d from public.cash_days d where d.desk = 'main' and d.day = v_day;
  select * into v_open from public.cash_days d where d.desk = 'main' and d.status = 'open';
  select * into v_last from public.cash_days d where d.desk = 'main' and d.status <> 'open' order by d.day desc limit 1;
  v_bal := coalesce(app.kassa_desk_balance('main'), 0);   -- qayta ishga tushirish tayyorlangan bo'lsa — sanalgan summa
  if v_d.id is not null then
    v_j := app.kassa_day_json(v_d.id); v_closed := v_d.status <> 'open';
  end if;
  return jsonb_build_object(
    'live', coalesce((v_rec ->> 'live')::boolean, false),
    'day', case when v_d.id is not null then jsonb_build_object(
             'day', v_d.day, 'status', v_d.status, 'opening', v_d.opening,
             'receipts', case when v_closed then v_d.receipts else (v_j ->> 'receiptsLive')::numeric end,
             'payouts', case when v_closed then v_d.payouts else (v_j ->> 'payoutsLive')::numeric end,
             'closing', case when v_closed then v_d.closing else (v_j ->> 'balance')::numeric end,
             'counted', v_d.counted, 'diff', v_d.diff,
             -- acc-6: smena topshirishdagi farqlar (jami va har biri) — kunni yopishdagi farq bilan yonma-yon
             'handoverDiff', (v_j ->> 'handoverDiff')::numeric, 'handoverDiffs', v_j -> 'handoverDiffs',
             'n1', (select count(*) from public.cash_docs c where c."dayId" = v_d.id and c.status = 'posted' and c.form = 'KO1'),
             'n2', (select count(*) from public.cash_docs c where c."dayId" = v_d.id and c.status = 'posted' and c.form = 'KO2'),
             'voids', (v_j ->> 'voids')::int,
             'transfers', app.kassa_day_blocks(v_d.id) -> 'transfers') end,
    'balance', v_bal,
    'control', jsonb_build_object(
      'reconcile', (v_rec ->> 'total')::int,
      'openDay', v_open.day,
      'staleOpenDay', case when v_open.id is not null and v_open.day < v_day then v_open.day end,
      'staleHandover', app.kassa_handover_stale('main'),   -- g9 (g6 qoldig'i): qabul qilinmay qolgan smena topshirish (nazorat ro'yxati bilan bir qoida)
      'unverifiedDays', (select count(*) from public.cash_days d where d.desk = 'main' and d.status = 'closed'),
      'voids', coalesce((v_j ->> 'voids')::int, 0),
      'diff', coalesce(v_d.diff, 0),
      'handoverDiffs', coalesce(v_j -> 'handoverDiffs', '[]'::jsonb),   -- acc-6: shu kungi smena topshirishdagi farqlar
      'undecidedShortages', (app.kassa_undecided('main') ->> 'n')::int,
      'cashStep', app.kassa_step(),   -- reliz 71: bundan kichik sanash farqi — «mayda farq», ogohlantirish emas
      'waitingApproval', (select count(*) from public.cash_docs c where c.desk = 'main' and c.status = 'draft'),
      'approvedUnpaid', (select count(*) from public.cash_docs c where c.desk = 'main' and c.status = 'approved'),
      'staleRefunds', (select count(*) from public.cash_docs c where c.desk = 'main' and c.op = 'out_refund' and c.status = 'approved'
                         and c."dirApprovedAt" < app.fin_now() - interval '1 day'),
      'gaps', (select count(*) from (select distinct year from public.doc_counters where desk = 'main') k
                where jsonb_array_length(app.kassa_gap_check('main', k.year)) > 0),
      'fiscalExempt', (select count(*) from public.cash_docs c where c.desk = 'main' and c."fiscalExempt" and c.status = 'posted' and c."businessDay" = v_day),
      'limitExceeded', coalesce(v_o."cashLimit", 0) > 0 and v_bal > v_o."cashLimit",
      'accOverdue', app.kassa_acc_overdue('main', v_day),   -- eslatma (F1.24)
      -- onlayn kassa Z-hisoboti (F1.26) — shu kun yopilgan bo'lsa
      'z', case when v_closed then (select jsonb_build_object('ok', (z ->> 'ok')::boolean, 'needed', (z ->> 'needed')::boolean,
                                                               'recorded', (z ->> 'recorded')::boolean, 'missing', (z ->> 'missing')::boolean,
                                                               'diffCash', z -> 'diffCash', 'diffCard', z -> 'diffCard')
                                      from app.kassa_z_state(v_d.id) z) end),
    -- RP-22 (F1.25): dushanba kungi hisobotda o'tgan hafta (du–ya) ko'rsatkichlari
    'week', case when extract(isodow from v_day) = 1 then app.kassa_week_kpi('main', v_day - 7, v_day - 1) end);
end $$;
revoke all on function app.kassa_daily(date) from public, anon, authenticated;

-- ---------- O'qish: shakllar uchun ma'lumotnomalar (bitta chaqiruv) ----------
create or replace function public.kassa_refs() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  return jsonb_build_object(
    'rules', coalesce((select jsonb_agg(to_jsonb(r) order by r."sortOrder") from public.fin_op_rules r where r.active), '[]'::jsonb),
    -- advReport — avans hisoboti (АО-1) qatoriga tanlanadimi: server bilan bir xil qoida (kassa-docs.sql: app.kassa_adv_article; acc-5)
    'articles', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.kind, 'nameUz', a."nameUz", 'nameRu', a."nameRu", 'accountCode', a."accountCode",
                                                              'cashOutAllowed', a."cashOutAllowed", 'needsNote', a."needsNote", 'advReport', app.kassa_adv_article(a)) order by a."sortOrder")
                            from public.fin_articles a where a.active), '[]'::jsonb),
    -- confirmed — turini buxgalter / Direktor tasdiqlagan; org — yuridik shaxs hisoblanadi (server qoidasi, app.kassa_is_org; sec-3)
    'counterparties', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.kind, 'name', c.name, 'stir', c.stir,
                                                                    'confirmed', c."kindConfirmedBy" is not null, 'org', app.kassa_is_org(c.id)) order by c.name)
                                  from public.fin_counterparties c where c.active), '[]'::jsonb),
    'org', (select to_jsonb(o) from public.fin_org o where o.id = 'main'),
    'desks', coalesce((select jsonb_agg(to_jsonb(k) order by k.id) from public.cash_desks k where k.active), '[]'::jsonb),
    'signatories', coalesce((select jsonb_agg(to_jsonb(s) order by s.list, s."fullName") from public.fin_signatories s where s.active), '[]'::jsonb),
    'operators', coalesce((select jsonb_agg(jsonb_build_object('uid', u.id, 'name', app.kassa_user_label(u.name, u."staffRefType", u."staffRefId", u.id)) order by u.name)   -- email emas
                             from public.users u
                            where coalesce(nullif(u.status, ''), 'active') = 'active'
                              and (u.role = 'treasurer' or app.u_has(u.role, u."extraRoles", 'kassir'))), '[]'::jsonb),
    -- imzo huquqi bo'lishi mumkin bo'lgan hisoblar («⚙ Sozlamalar» → «Imzo egalari» da hisobni bog'lash uchun) — faqat Direktorga
    'signers', case when app.is_admin() then
                 coalesce((select jsonb_agg(jsonb_build_object('uid', u.id, 'name', coalesce(nullif(btrim(u.name), ''), nullif(btrim(u.email), ''), u.id), 'role', u.role) order by u.name)
                             from public.users u
                            where coalesce(nullif(u.status, ''), 'active') = 'active'
                              and u.role in ('director', 'finance_mgr', 'accountant')), '[]'::jsonb)   -- faqat asosiy rol (qo'shimcha bo'lmaydi)
               else '[]'::jsonb end);
end $$;
revoke all on function public.kassa_refs() from public, anon;
grant execute on function public.kassa_refs() to authenticated;

-- Xodimlar ro'yxati (tomon tanlash uchun): faqat kalit, ism, lavozim — maosh va boshqa ma'lumot yo'q. left — ishdan ketgan (g9;
--   app.kassa_emp_left): ro'yxatda «(ketgan)» belgisi bilan qoladi (yakuniy hisob-kitob uchun), yangi avans unga berilmaydi.
create or replace function public.kassa_people() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not (app.kassa_operator() or app.fin_list2() or app.is_admin()) then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x.j || jsonb_build_object('left', app.kassa_emp_left(x.j ->> 'ref')) order by x.nm)
                     from (select jsonb_build_object('ref', 'teachers:' || t.id, 'name', coalesce(t.name, ''), 'pos', 'O‘qituvchi', 'code', coalesce(t."teacherId", '')) as j, coalesce(t.name, '') as nm
                             from public.teachers t
                           union all
                           select jsonb_build_object('ref', 'staff:' || s.id, 'name', coalesce(s.name, ''), 'pos', coalesce(s.position, ''), 'code', coalesce(s."staffId", '')), coalesce(s.name, '')
                             from public.staff s) x), '[]'::jsonb);
end $$;
revoke all on function public.kassa_people() from public, anon;
grant execute on function public.kassa_people() to authenticated;

-- ---------- O'qish: «Kassa» sahifasi uchun hammasi bir chaqiruvda ----------
--   holat + ochiq kun hujjatlari + so'rovlar (tasdiq kutayotgan / to'lanishi kerak) + oxirgi kunlar + qarorsiz kamomadlar +
--   naqdsiz dalolatnomalar + ismlar.
create or replace function public.kassa_overview(p_desk text default 'main') returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_desk text := coalesce(nullif(btrim(coalesce(p_desk, '')), ''), 'main'); v_state jsonb; v_day text; v_uids text[];
begin
  v_state := public.kassa_state(v_desk);   -- ruxsatni shu tekshiradi
  select d.id into v_day from public.cash_days d where d.desk = v_desk and d.status = 'open';
  select array_agg(distinct x) into v_uids from (
      select unnest(array[c."requestedBy", c."approvedBy", c."dirApprovedBy", c."rejectedBy", c."postedBy", c."voidedBy", c."createdBy"]) as x
        from public.cash_docs c where c.desk = v_desk and (c."dayId" = v_day or c.status in ('draft', 'approved'))
      union all
      select unnest(array[c."postedBy", c."voidedBy", c."dirApprovedBy"]) from public.cash_docs c
       where c.desk = v_desk and c.form = 'ACT' and c.no is not null and c."businessDay" >= app.fin_today() - 92
      union all
      select unnest(array[d."cashierUid", d."closedBy", d."verifiedBy", d."reopenedBy"]) from public.cash_days d where d.desk = v_desk and d.day >= app.fin_today() - 62
      union all   -- kamomad qarori: kassa egasi, sanagan, qabul qiluvchi (sec-2); kutilayotgan va shu kunlardagi smena topshirishlar (state-6)
      select unnest(array[c."sourceSnapshot" ->> 'cashierUid', c."sourceSnapshot" ->> 'countedBy', c."sourceSnapshot" ->> 'toUid']) from public.cash_docs c
       where c.desk = v_desk and c.op = 'out_shortage' and c.status = 'posted' and c.decision is null
      union all   -- g6v-1: kassa egasidan boshqa kassa orderi o'tkazgan / bekor qilganlar
      select jsonb_array_elements_text(case when jsonb_typeof(c."sourceSnapshot" -> 'others') = 'array' then c."sourceSnapshot" -> 'others' else '[]'::jsonb end)
        from public.cash_docs c where c.desk = v_desk and c.op = 'out_shortage' and c.status = 'posted' and c.decision is null
      union all
      select unnest(array[h."fromUid", h."toUid", h."byUid", h."cancelledBy"]) from public.cash_handovers h
       where h.desk = v_desk and (h.status = 'pending' or h."dayId" = v_day
                                  or h."dayId" in (select c."dayId" from public.cash_docs c where c.desk = v_desk and c.op = 'out_shortage' and c.status = 'posted' and c.decision is null))) q
   where x is not null;
  return jsonb_build_object('ok', true, 'state', v_state,
    'docs', coalesce((select jsonb_agg(app.kassa_doc_json(c.id) order by c."postedAt" desc, c.form, c.no desc)
                        from public.cash_docs c where c."dayId" = v_day and c.status in ('posted', 'void')), '[]'::jsonb),
    'requests', coalesce((select jsonb_agg(app.kassa_doc_json(c.id) order by c."createdAt")
                            from public.cash_docs c where c.desk = v_desk and c.status in ('draft', 'approved')), '[]'::jsonb),
    'days', coalesce((select jsonb_agg(app.kassa_day_json(d.id) order by d.day desc)
                        from (select x.id, x.day from public.cash_days x where x.desk = v_desk order by x.day desc limit 31) d), '[]'::jsonb),
    -- qarori kutilayotgan kamomadlar (sec-2): kassa egasi va sanagan xodim alohida (ismlar — sanash paytidagi holatda), smenada — qabul qiluvchi;
    --   standart javobgar (faqat kassa egasi o'zi sanagan va kassaga boshqa hech kim tegmagan bo'lsa — uning kartasi; aks holda bo'sh — Direktor
    --   tanlaydi) va nega yo'qligi (defaultWhy — server matni, g6v-3); kassa egasidan boshqa kassa orderi o'tkazgan / bekor qilganlar (others,
    --   g6v-1; ismlari — names da); shu kungi smena topshirishlar
    'shortages', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'day', c."businessDay", 'amount', c.amount,
                                                               'cashierUid', c."sourceSnapshot" ->> 'cashierUid', 'countedBy', c."sourceSnapshot" ->> 'countedBy',
                                                               'toUid', c."sourceSnapshot" ->> 'toUid', 'kind', c."sourceSnapshot" ->> 'kind',
                                                               'handoverId', c."sourceSnapshot" ->> 'handoverId', 'names', coalesce(c."sourceSnapshot" -> 'names', '{}'::jsonb),
                                                               'defaultParty', x.def, 'defaultPartyName', app.kassa_party_label('employee', x.def),
                                                               'defaultWhy', app.kassa_shortage_why(c."sourceSnapshot"),
                                                               'others', case when jsonb_typeof(c."sourceSnapshot" -> 'others') = 'array' then c."sourceSnapshot" -> 'others' else '[]'::jsonb end,
                                                               'handovers', coalesce((select jsonb_agg(to_jsonb(h) order by h."createdAt", h.id) from public.cash_handovers h
                                                                                       where h."dayId" = c."dayId"), '[]'::jsonb)) order by c."businessDay")
                             from public.cash_docs c cross join lateral (select app.kassa_shortage_default(c."sourceSnapshot") as def) x
                            where c.desk = v_desk and c.op = 'out_shortage' and c.status = 'posted' and c.decision is null), '[]'::jsonb),
    -- naqdsiz dalolatnomalar (boshlang'ich qoldiq, kamomad qarori, o'zaro hisob): kassa kitobiga kirmaydi — oxirgi 92 kun, eng yangisi 30 ta
    'acts', coalesce((select jsonb_agg(app.kassa_doc_json(a.id) order by a."postedAt" desc, a.no desc)
                        from (select c.id, c."postedAt", c.no from public.cash_docs c
                               where c.desk = v_desk and c.form = 'ACT' and c.no is not null and c."businessDay" >= app.fin_today() - 92
                               order by c."postedAt" desc, c.no desc limit 30) a), '[]'::jsonb),
    'names', app.kassa_names(v_uids));
end $$;
revoke all on function public.kassa_overview(text) from public, anon;
grant execute on function public.kassa_overview(text) to authenticated;

-- ---------- O'qish: bitta hujjat (chop etish uchun — ismlar bilan) ----------
create or replace function public.kassa_doc_get(p_id text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_c public.cash_docs%rowtype;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select * into v_c from public.cash_docs c where c.id = p_id;
  if not found then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  return jsonb_build_object('ok', true, 'doc', app.kassa_doc_json(v_c.id),
    'isTest', coalesce((select k."isTest" from public.cash_desks k where k.id = v_c.desk), false),
    -- ui-4: boshlang'ich qoldiq / qayta ishga tushirish dalolatnomasi (nc_opening, «Д-») — sanagan komissiya a'zolari (kassa_opening_set
    --   sanash yozuvida saqlagan: cash_counts, "diffDocId" = shu hujjat) — chop etishda imzo qatorlari bilan
    'commission', case when v_c.op = 'nc_opening' then
                    coalesce((select n.commission from public.cash_counts n where n."diffDocId" = v_c.id and n.kind = 'opening' order by n.at desc, n.id desc limit 1), '[]'::jsonb) end,
    -- o'tkazgan xodim ismi — o'tkazish paytidagisi (sec-4: "postedByName"; keyingi o'zgarish chop etilgan hujjatga ta'sir qilmaydi)
    'names', app.kassa_names(array[v_c."requestedBy", v_c."approvedBy", v_c."dirApprovedBy", v_c."rejectedBy", v_c."postedBy",
                                   v_c."voidedBy", v_c."createdBy", v_c."decidedBy"])
             || case when v_c."postedBy" is not null and v_c."postedByName" is not null then jsonb_build_object(v_c."postedBy", v_c."postedByName") else '{}'::jsonb end);
end $$;
revoke all on function public.kassa_doc_get(text) from public, anon;
grant execute on function public.kassa_doc_get(text) to authenticated;

-- ---------- Asl nusxa muddati (egasi, 2026-12-24) ----------
--   «Har bir chiqarilgan hujjat 3 kungacha aslicha qolsin, keyingilari nusxasi bo'lib chiqarilsin»: chiqarilgan kun — 1-kun, 3-kun oxirigacha
--   asl nusxa (24-da chiqarilgan hujjat 26-gacha), keyin «NUSXA». Kalendar kunlari, Toshkent vaqti.
create or replace function app.doc_until(p_issued date) returns date
language sql immutable set search_path = pg_catalog, pg_temp as $$ select p_issued + 2 $$;
--   «Asl nusxa vedomost tayyorlangan kundan boshlab 3 ISH kunigacha amal qiladi»: maktab ish kunlari (app.school_days — dushanba–juma, bayramsiz);
--   tayyorlangan kun ish kuni bo'lsa — u 1-kun.
create or replace function app.doc_until_work(p_issued date) returns date
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((app.school_days(p_issued, p_issued + 60) ->> 2)::date, p_issued + 2)
$$;
revoke all on function app.doc_until(date), app.doc_until_work(date) from public, anon, authenticated;

-- ---------- Chop etishni qayd qilish (FD-07): «NUSXA» belgisi server jurnaliga va hujjat sanasiga tayanadi ----------
--   p_kind 'doc' (p_id — hujjat) yoki 'book' (p_id — kassa kuni; faqat yopilgan kun). Asl / nusxa — faqat SANA bo'yicha (egasi, 2026-12-24):
--   hujjat o'tkazilgan (varaq — kun yopilgan) kundan boshlab 3 kun kim va necha marta chop etsa ham 'original', keyin 'copy'. Qayta ochib
--   yopilgan kun varag'i — yangi hujjat (yangi muddat), eskisi «ALMASHTIRILDI». Avvalgi qoida (birinchi chop etish — asl, keyingisi —
--   nusxa; «qayta asl»; 2-ro'yxat doim nusxa) bekor: p_reissue eski sahifalar uchun qoldirilgan, hisobga olinmaydi.
--   "byOp" — chop etgan kassa operatori yoki Direktor (KO-4 qog'oz imzosi va «chop etilmagan varaqlar» nazorati shunga qaraydi).
create or replace function public.kassa_print_mark(p_kind text, p_id text, p_reissue boolean default false) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_c public.cash_docs%rowtype; v_d public.cash_days%rowtype; v_prior int := 0; v_old int := 0;
  v_mode text; v_ver int := 0; v_desk text; v_take boolean := app.kassa_operator() or app.is_admin(); v_iss date; v_until date;
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  if p_id is null or p_kind is null or p_kind not in ('doc', 'book') then
    raise exception 'Chop etish turi noto''g''ri' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  if p_kind = 'doc' then
    select * into v_c from public.cash_docs c where c.id = p_id;
    if not found or v_c.no is null then
      raise exception 'Faqat o''tkazilgan (raqam olgan) hujjat chop etiladi' using errcode = '22023', hint = 'kassa:print';
    end if;
    v_desk := v_c.desk; v_iss := (coalesce(v_c."postedAt", v_c."createdAt") at time zone 'Asia/Tashkent')::date;
    select count(*) into v_prior from public.cash_prints x where x."docId" = p_id;
  else
    select * into v_d from public.cash_days d where d.id = p_id;
    if not found or v_d.status = 'open' then
      raise exception 'Kassa kitobi varag''i yopilgan kun uchun chop etiladi (ochiq kunda — faqat qoralama)' using errcode = '22023', hint = 'kassa:print';
    end if;
    v_desk := v_d.desk; v_ver := v_d."reopenCount"; v_iss := coalesce((v_d."closedAt" at time zone 'Asia/Tashkent')::date, v_d.day);
    select count(*) filter (where x.version = v_ver), count(*) filter (where x.version < v_ver) into v_prior, v_old
      from public.cash_prints x where x."dayId" = p_id and x.kind = 'book';
  end if;
  v_until := app.doc_until(v_iss);
  v_mode := case when app.fin_today() <= v_until then 'original' else 'copy' end;
  perform app.kassa_flag(true);
  insert into public.cash_prints (id, kind, "docId", "dayId", desk, mode, version, "byUid", at, "byOp")
    values ('cp_' || replace(gen_random_uuid()::text, '-', ''), p_kind, case when p_kind = 'doc' then p_id end,
            case when p_kind = 'doc' then v_c."dayId" else p_id end, v_desk, v_mode, v_ver, v_uid, app.fin_now(), v_take);
  perform app.kassa_flag(false);
  return jsonb_build_object('ok', true, 'mode', v_mode, 'prior', v_prior, 'replaced', p_kind = 'book' and v_old > 0,
                            'issuedOn', v_iss, 'validUntil', v_until,
                            'at', app.fin_now(), 'by', v_uid, 'byName', app.kassa_names(array[v_uid]) ->> v_uid);
end $$;
revoke all on function public.kassa_print_mark(text, text, boolean) from public, anon;
grant execute on function public.kassa_print_mark(text, text, boolean) to authenticated;

notify pgrst, 'reload schema';
