\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-manual.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F4.8 (reliz 42): QO'LDA JURNAL — buxgalter yozuvi, storno, qayta tasnif; MAN provodka shablonlari (SK 483 — PR-63).
--   Reja: «Qo‘lda jurnal, storno, qayta tasnif; SK 483 shablonlari»; qabul mezoni: «Sabab majburiy». 1.4: qo'lda jurnallarni buxgalter
--   o'tkazadi. Oy yopishdagi MC-3 (eskirish), MC-4 (kelgusi davr xarajatlari), MC-5 (maosh soliqlari, avtomatik bo'lmasa), MC-12 (8840)
--   — shu yerdagi shablonlar bilan yoziladi va buxgalter tasdiqlaydi (fin-gl-close.sql).
--
-- Qoidalar:
--   • Kim: Direktor yoki buxgalter (app.fin_gl_close_rights). Ko'rish — bosh kitob o'quvchilari (Direktor, Moliya menejeri, buxgalter).
--   • Sabab majburiy (10–400 belgi) — yozuv asosiga yoziladi («PR-48 · <sabab>»). Har qatorda statiya / tahlil / izoh — F4.1 qoidalari.
--   • Pul hisobvaraqlari (50xx–57xx: kassa, bank, maxsus, yo'ldagi pul) — qo'lda emas: pul faqat kassa hujjati, bank ko'chirmasi va
--     kanal yopilishi orqali («hech qachon Dt 5010», PR-21). 9910 — faqat oy yopishda (MC-9…MC-11); 0000 — faqat boshlang'ich qoldiqda.
--     Istisno — faqat Direktor (audit 2026-12-15, GL-5): hujjatdan tashqari pul boshqa yo'l bilan bosh kitobga kirmaydi (kassa qayta
--     ishga tushirish farqi — «Д-» dalolatnomasi, bosh kitobdan keyin boshlangan bank hisobining qoldig'i — fin-gl-opening.sql), aks
--     holda F4.10 solishtiruvi (MC-1 «recon») oy qulfini to'xtatib turardi. Sabab majburiy (har qo'lda yozuvdagidek), asosda «Direktor,
--     pul hisobvarag'i» belgisi; pul qatorida obyekt majburiy va mavjud: 5010 — K (haqiqiy kassa), 5110 / 5530 — B, 5710 — CH. Bunday
--     yozuvni storno ham faqat Direktor qiladi. Buxgalter va Moliya menejeriga — avvalgidek taqiq.
--   • Tahlil S / E / C bo'lsa — o'quvchi, xodim kartasi ('teachers:<id>' / 'staff:<id>'), kontragent mavjud bo'lishi shart. O'quvchi —
--     studentId yoki eski hujjat ID si (students.id); yozuvda S studentId ga keltiriladi — avtomatik yozuvlar, boshlang'ich qoldiq va
--     o'quvchi solishtiruvi shu kalit bilan (audit 2026-12-17, R4-3).
--   • Shablon tanlansa — har qator hisobvarag'i shablonning shu tomondagi (Dt / Kt) hisobvaraqlaridan.
--   • F4.11: 8840 debeti (maqsadga ishlatildi, Dt 8840 Kt 8530) — faqat maqsadli foydalanish reyestri orqali (fin-gl-target.sql);
--     qo'lda jurnalda 8840 faqat kreditda (pr63b), qayta tasnifda 8840 yo'q, pr63c shabloni olib tashlandi. 8840 yozuvi storno qilinsa
--     qoldiq reyestrda ishlatilgan summadan kam qolmasligi kerak.
--   • reqId (mijoz yaratgan kalit) — manba kaliti: ikki marta bosilsa ikkinchi yozuv yaratilmaydi (avvalgisi qaytadi).
--   • Storno — faqat qo'lda yozuvga (kind manual: qo'lda jurnal va qayta tasnif). Avtomatik yozuvni sverka boshqaradi (hujjat tuzatiladi
--     — F4.3 o'zi storno qiladi; qo'lda storno qilinsa sverka uni qayta yozib qo'yardi), boshlang'ich qoldiq — o'z bekor qilish tugmasi
--     (F4.4), oy yopish — qayta bajarish (F4.5). Ochiq oyda — o'sha kunga qizil storno, qulflangan oy / yopilgan kunda — bugungi teskari
--     yozuv (app.fin_gl_reverse, F4.1).
--   • Qayta tasnif — aniq «tilim» qoldig'ining (hisobvaraq + statiya + tahlil, ixtiyoriy «kalitsiz») bir qismini boshqa statiya / tahlil /
--     hisobvaraqqa o'tkazish: kartadan bitta bank qatori bilan to'langan avans va maoshni (4210 / 6710 E tahlilisiz) xodimlarga bo'lish
--     (keyin MC-2 ishlaydi), xarajatni boshqa statiyaga o'tkazish, avansni boshqa o'quvchiga va h.k. Summa tilim qoldig'idan oshmaydi
--     (o'sha sanada). Yozuv turi manual — storno qilinadi.
-- RPC: fin_gl_manual_state(p), fin_gl_manual_post(p), fin_gl_manual_reverse(p), fin_gl_reclass(p).
-- =====================================================================================================================

-- ---------- Shablonlar (PR jadvalidagi MAN provodkalar) ----------
-- Har shablon: code (manba turi kaliti), pr, name, mc (oy yopish qadami), lines: [{side D|K, accounts[], article (taklif), keys (taklif)}].
create or replace function app.fin_gl_man_templates() returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select '[
    {"code": "pr17", "pr": "PR-17", "name": "Talab qilinmagan avans (muddati o‘tgan) — boshqa daromadga",
     "lines": [{"side": "D", "accounts": ["6310"], "keys": ["S"]}, {"side": "K", "accounts": ["9390"], "article": "IN-06"}]},
    {"code": "pr18", "pr": "PR-18", "name": "Undirib bo‘lmaydigan o‘quv haqi (+007)",
     "lines": [{"side": "D", "accounts": ["9430", "4910", "007"], "article": "EX-45", "keys": ["S"]}, {"side": "K", "accounts": ["4010"], "keys": ["S", "M"]}]},
    {"code": "pr21", "pr": "PR-21", "name": "Moliya auditi «Qo‘llash»: avansni qarzga hisoblash",
     "lines": [{"side": "D", "accounts": ["6390", "6310"], "keys": ["S"]}, {"side": "K", "accounts": ["4010"], "keys": ["S", "M"]}]},
    {"code": "pr25", "pr": "PR-25", "mc": "MC-5", "name": "JShDS ushlab qolindi (qo‘lda)",
     "lines": [{"side": "D", "accounts": ["6710"], "keys": ["E"]}, {"side": "K", "accounts": ["6410"], "keys": ["TX"]}]},
    {"code": "pr26", "pr": "PR-26", "mc": "MC-5", "name": "INPS (JShDS ichidan, qo‘lda)",
     "lines": [{"side": "D", "accounts": ["6410"], "keys": ["TX"]}, {"side": "K", "accounts": ["6520"], "keys": ["TX"]}]},
    {"code": "pr27", "pr": "PR-27", "mc": "MC-5", "name": "Ijtimoiy soliq hisoblandi (qo‘lda)",
     "lines": [{"side": "D", "accounts": ["2010", "9410", "9420"], "article": "EX-06"}, {"side": "K", "accounts": ["6520"], "keys": ["TX"]}]},
    {"code": "pr31", "pr": "PR-31", "name": "3 ish kunida olinmagan ish haqi deponentga",
     "lines": [{"side": "D", "accounts": ["6710"], "keys": ["E"]}, {"side": "K", "accounts": ["6720"], "keys": ["E"]}]},
    {"code": "pr32", "pr": "PR-32", "name": "Sud qarori bo‘yicha ushlanma",
     "lines": [{"side": "D", "accounts": ["6710"], "keys": ["E"]}, {"side": "K", "accounts": ["6990"], "keys": ["C"]}]},
    {"code": "pr34", "pr": "PR-34", "name": "Qaytarilmagan hisobdor puli ish haqidan (rozilik bilan)",
     "lines": [{"side": "D", "accounts": ["6710"], "keys": ["E"]}, {"side": "K", "accounts": ["4230"], "keys": ["E"]}]},
    {"code": "pr40", "pr": "PR-40", "name": "Ijara hisoblandi",
     "lines": [{"side": "D", "accounts": ["2010"], "article": "EX-10"}, {"side": "K", "accounts": ["6910"], "keys": ["C"]}]},
    {"code": "pr44", "pr": "PR-44", "name": "Yetkazib beruvchiga berilgan avansni hisobga olish",
     "lines": [{"side": "D", "accounts": ["6010"], "keys": ["C"]}, {"side": "K", "accounts": ["4310", "4330"], "keys": ["C"]}]},
    {"code": "pr48", "pr": "PR-48", "mc": "MC-3", "name": "Eskirish va amortizatsiya",
     "lines": [{"side": "D", "accounts": ["2010", "9410", "9420"], "article": "EX-44"}, {"side": "K", "accounts": ["0230", "0240", "0250", "0260", "0290", "0530"]}]},
    {"code": "pr56", "pr": "PR-56", "name": "Ustav kapitaliga hissa e’lon qilindi",
     "lines": [{"side": "D", "accounts": ["4610"], "keys": ["C"]}, {"side": "K", "accounts": ["8330"]}]},
    {"code": "pr57a", "pr": "PR-57", "name": "Dividend e’lon qilindi",
     "lines": [{"side": "D", "accounts": ["8710", "8720"]}, {"side": "K", "accounts": ["6610"], "keys": ["C"]}]},
    {"code": "pr57b", "pr": "PR-57", "name": "Dividenddan JShDS ushlab qolindi",
     "lines": [{"side": "D", "accounts": ["6610"], "keys": ["C"]}, {"side": "K", "accounts": ["6410"], "keys": ["TX"]}]},
    {"code": "pr61a", "pr": "PR-61", "name": "Inventarizatsiya: kamomad aniqlandi",
     "lines": [{"side": "D", "accounts": ["5910"], "keys": ["E"]}, {"side": "K", "accounts": ["1010", "1050", "1080", "1090"]}]},
    {"code": "pr61b", "pr": "PR-61", "name": "Kamomad: aybdorga yoki xarajatga",
     "lines": [{"side": "D", "accounts": ["4730", "9430"], "article": "EX-45", "keys": ["E"]}, {"side": "K", "accounts": ["5910"], "keys": ["E"]}]},
    {"code": "pr63a", "pr": "PR-63", "mc": "MC-12", "name": "SK 483-modda: imtiyoz bo‘yicha shartli soliq hisoblandi",
     "lines": [{"side": "D", "accounts": ["9430", "9810", "9820"], "article": "EX-47"}, {"side": "K", "accounts": ["6410"], "keys": ["TX"]}]},
    {"code": "pr63b", "pr": "PR-63", "mc": "MC-12", "name": "SK 483-modda: imtiyoz summasi maqsadli foydalanishga (8840)",
     "lines": [{"side": "D", "accounts": ["6410"], "keys": ["TX"]}, {"side": "K", "accounts": ["8840"]}]},
    {"code": "pr64", "pr": "PR-64", "mc": "MC-4", "name": "Kelgusi davr xarajatlarini hisobdan chiqarish",
     "lines": [{"side": "D", "accounts": ["2010", "9410", "9420"]}, {"side": "K", "accounts": ["3110", "3120", "3190"], "keys": ["C"]}]}
  ]'::jsonb
$$;
revoke all on function app.fin_gl_man_templates() from public, anon, authenticated;

-- Qo'lda yozilmaydigan hisobvaraqlar: pul (50xx–57xx), 9910, texnik 0000.
create or replace function app.fin_gl_man_banned(p_acc text) returns boolean
language sql stable set search_path = public, app, pg_temp as $$
  select p_acc ~ '^5[0-7][0-9]{2}$' or p_acc = '9910' or exists (select 1 from public.gl_accounts a where a.code = p_acc and a.kind = 'X')
$$;
revoke all on function app.fin_gl_man_banned(text) from public, anon, authenticated;

-- Sabab va so'rov kaliti.
create or replace function app.fin_gl_man_reason(p jsonb) returns text
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare v text := btrim(regexp_replace(coalesce(p ->> 'reason', ''), '\s+', ' ', 'g'));
begin
  if length(v) < 10 or length(v) > 400 then
    raise exception 'Sababni yozing (10–400 belgi): nima uchun bu yozuv kerak, qaysi hujjat asosida' using errcode = '22023', hint = 'fin:gl_man_reason';
  end if;
  return v;
end $$;
revoke all on function app.fin_gl_man_reason(jsonb) from public, anon, authenticated;

create or replace function app.fin_gl_man_req(p jsonb) returns text
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare v text := btrim(coalesce(p ->> 'reqId', ''));
begin
  if v !~ '^[A-Za-z0-9_-]{8,64}$' then
    raise exception 'So''rov kaliti (reqId) noto''g''ri — sahifani yangilang' using errcode = '22023', hint = 'fin:gl_man_req';
  end if;
  return v;
end $$;
revoke all on function app.fin_gl_man_req(jsonb) from public, anon, authenticated;

create or replace function app.fin_gl_man_day(p jsonb) returns date
language plpgsql stable set search_path = public, app, pg_temp as $$
declare v date;
begin
  if nullif(btrim(coalesce(p ->> 'day', '')), '') is null then return app.fin_today(); end if;
  v := app.fin_text_day(p ->> 'day');
  if v is null then raise exception 'Yozuv sanasi noto''g''ri' using errcode = '22023', hint = 'fin:gl_day'; end if;
  return v;
end $$;
revoke all on function app.fin_gl_man_day(jsonb) from public, anon, authenticated;

-- Qator tekshiruvi (F4.1 dan tashqari): taqiqlangan hisobvaraq, tahlil obyekti mavjudligi.
create or replace function app.fin_gl_man_line_check(p_i int, p_acc text, p_an jsonb) returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_an jsonb := coalesce(nullif(p_an, 'null'::jsonb), '{}'::jsonb); v text;
begin
  if app.fin_gl_man_banned(coalesce(p_acc, '')) then
    -- pul hisobvarag'i (50xx–57xx) — faqat Direktorga istisno (audit 2026-12-15, GL-5); 9910 va texnik 0000 — hech kimga
    if not (coalesce(p_acc, '') ~ '^5[0-7][0-9]{2}$' and app.is_admin()) then
      raise exception '%-qator: % — qo''lda yozilmaydi (pul faqat kassa / bank hujjati orqali, istisno — Direktor; 9910 — oy yopishda; 0000 — boshlang''ich qoldiqda)',
        p_i, p_acc using errcode = '22023', hint = 'fin:gl_man_account';
    end if;
    -- yoziladigan pul qatorining obyekti (qayta tasnifning «qaysi tilimdan» tomoni — p_i = 0 — kalitsiz tilim bo'lishi mumkin)
    if p_i > 0 then
      if p_acc = '5010' and not exists (select 1 from public.cash_desks k where k.id = v_an ->> 'K' and not coalesce(k."isTest", false)) then
        raise exception '%-qator: 5010 — kassani (K) ko''rsating (haqiqiy kassa, sinov kassasi emas)', p_i using errcode = '22023', hint = 'fin:gl_man_ref';
      elsif p_acc in ('5110', '5530') and not exists (select 1 from public.fin_bank_accounts b where b.id = v_an ->> 'B') then
        raise exception '%-qator: % — bank hisobini (B) ko''rsating', p_i, p_acc using errcode = '22023', hint = 'fin:gl_man_ref';
      elsif p_acc = '5710' and not exists (select 1 from public.fin_channels c where c.id = v_an ->> 'CH') then
        raise exception '%-qator: 5710 — kanalni (CH) ko''rsating', p_i using errcode = '22023', hint = 'fin:gl_man_ref';
      end if;
    end if;
  end if;
  if jsonb_typeof(v_an) <> 'object' then return; end if;   -- tur xatosini fin_gl_insert aytadi
  v := v_an ->> 'S';
  -- Audit 2026-12-17 (R4-3): o'quvchi — studentId (avtomatik yozuvlar, boshlang'ich qoldiq va o'quvchi solishtiruvi kaliti) YOKI eski hujjat
  --   ID si (students.id); avval faqat students.id — id ≠ studentId bo'lgan o'quvchida solishtiruv farqini tuzatib bo'lmasdi (oy qulfi
  --   abadiy to'silardi). Yoziladigan qatorlarda S studentId ga keltiriladi (app.fin_gl_man_skey).
  if v is not null and not exists (select 1 from public.students s where s.id = v or s."studentId" = v) then
    raise exception '%-qator: o''quvchi «%» topilmadi', p_i, v using errcode = '22023', hint = 'fin:gl_man_ref';
  end if;
  v := v_an ->> 'E';
  if v is not null and not (
       (v like 'teachers:%' and exists (select 1 from public.teachers t where t.id = substr(v, 10)))
    or (v like 'staff:%' and exists (select 1 from public.staff s where s.id = substr(v, 7)))) then
    raise exception '%-qator: xodim kartasi «%» topilmadi (teachers:<id> yoki staff:<id>)', p_i, v using errcode = '22023', hint = 'fin:gl_man_ref';
  end if;
  v := v_an ->> 'C';
  if v is not null and not exists (select 1 from public.fin_counterparties c where c.id = v) then
    raise exception '%-qator: kontragent «%» topilmadi', p_i, v using errcode = '22023', hint = 'fin:gl_man_ref';
  end if;
end $$;
revoke all on function app.fin_gl_man_line_check(int, text, jsonb) from public, anon, authenticated;

-- Tahlildagi o'quvchi (S) — kanonik kalit: studentId (bo'sh bo'lsa — students.id); avval aniq studentId mosi, keyin hujjat ID si.
--   Topilmasa — o'zgarishsiz (tekshiruv app.fin_gl_man_line_check da). Audit 2026-12-17 (R4-3).
create or replace function app.fin_gl_man_skey(p_an jsonb) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when jsonb_typeof(p_an) = 'object' and jsonb_typeof(p_an -> 'S') = 'string' then
           p_an || jsonb_build_object('S', coalesce((select coalesce(nullif(s."studentId", ''), s.id) from public.students s
                                                      where s."studentId" = p_an ->> 'S' or s.id = p_an ->> 'S'
                                                      order by coalesce(s."studentId" = p_an ->> 'S', false) desc, s.id limit 1), p_an ->> 'S'))
         else p_an end
$$;
revoke all on function app.fin_gl_man_skey(jsonb) from public, anon, authenticated;

-- ---------- Qo'lda yozuv ----------
-- p: {day (bo'sh — bugun), reason, template? (shablon code), reqId, lines: [{account, debit, credit, articleId, analytics, note}]}.
create or replace function public.fin_gl_manual_post(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_reason text; v_req text; v_day date; v_tpl jsonb; v_code text := nullif(btrim(coalesce(p ->> 'template', '')), '');
  v_l jsonb; v_i int := 0; v_side text; v_res jsonb;
begin
  if not app.fin_gl_close_rights() then
    raise exception 'Qo''lda yozuvni faqat Direktor yoki buxgalter kiritadi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if exists (select 1 from jsonb_object_keys(p) j where j not in ('day', 'reason', 'template', 'reqId', 'lines')) then
    raise exception 'Noma''lum maydon' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_reason := app.fin_gl_man_reason(p);
  v_req := app.fin_gl_man_req(p);
  v_day := app.fin_gl_man_day(p);
  if v_code is not null then
    select t into v_tpl from jsonb_array_elements(app.fin_gl_man_templates()) t where t ->> 'code' = v_code;
    if v_tpl is null then
      raise exception 'Shablon «%» yo''q', v_code using errcode = '22023', hint = 'fin:gl_man_template';
    end if;
  end if;
  if jsonb_typeof(p -> 'lines') <> 'array' or jsonb_array_length(p -> 'lines') > 100 then
    raise exception 'Yozuv qatorlari yo''q (ko''pi bilan 100)' using errcode = '22023', hint = 'fin:gl_lines';
  end if;
  for v_l in select x from jsonb_array_elements(p -> 'lines') x loop
    v_i := v_i + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception '%-qator noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_line';
    end if;
    perform app.fin_gl_man_line_check(v_i, v_l ->> 'account', v_l -> 'analytics');
    if v_l ->> 'account' = '8840' and coalesce(nullif(v_l ->> 'debit', ''), '0') !~ '^-?0*(\.0*)?$' then
      raise exception '%-qator: 8840 debeti (maqsadga ishlatildi) — faqat «Maqsadli reyestr» orqali (F4.11)', v_i
        using errcode = '22023', hint = 'fin:gl_8840_register';
    end if;
    if v_tpl is not null then
      v_side := case when coalesce(nullif(v_l ->> 'debit', ''), '0') ~ '^-?0*(\.0*)?$' then 'K' else 'D' end;
      if not exists (select 1 from jsonb_array_elements(v_tpl -> 'lines') t, jsonb_array_elements_text(t -> 'accounts') a
                      where t ->> 'side' = v_side and a = v_l ->> 'account') then
        raise exception '%-qator: % hisobvarag''i «%» shablonida % tomonda yo''q', v_i, coalesce(v_l ->> 'account', ''), v_tpl ->> 'pr',
          case v_side when 'D' then 'debet' else 'kredit' end using errcode = '22023', hint = 'fin:gl_man_template';
      end if;
    end if;
  end loop;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_man:' || v_req));
  -- Direktorning pul hisobvarag'i yozuvi — asosda belgi (audit 2026-12-15, GL-5)
  if exists (select 1 from jsonb_array_elements(p -> 'lines') x where x ->> 'account' ~ '^5[0-7][0-9]{2}$') then
    v_reason := 'Direktor, pul hisobvarag''i · ' || v_reason;
  end if;
  -- o'quvchi (S) — studentId bilan yoziladi (audit 2026-12-17, R4-3: solishtiruv kaliti bilan bir xil)
  v_res := app.fin_gl_insert('manual', v_day, left(coalesce(v_tpl ->> 'pr' || ' · ', '') || v_reason, 500),
                             (select jsonb_agg(case when jsonb_typeof(x) = 'object' and jsonb_typeof(x -> 'analytics') = 'object'
                                                    then x || jsonb_build_object('analytics', app.fin_gl_man_skey(x -> 'analytics')) else x end order by o)
                                from jsonb_array_elements(p -> 'lines') with ordinality t(x, o)),
                             jsonb_build_object('type', 'gl_manual', 'id', v_req, 'kind', coalesce(v_code, 'free')), null, app.uid());
  return v_res || jsonb_build_object('template', v_code);
end $$;
revoke all on function public.fin_gl_manual_post(jsonb) from public, anon;
grant execute on function public.fin_gl_manual_post(jsonb) to authenticated;

-- ---------- Storno (faqat qo'lda yozuv) ----------
-- p: {id, reason}. Natija: app.fin_gl_reverse natijasi (kind: storno | reverse).
create or replace function public.fin_gl_manual_reverse(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_e public.gl_entries%rowtype; v_reason text; v_res jsonb;
begin
  if not app.fin_gl_close_rights() then
    raise exception 'Qo''lda yozuvni faqat Direktor yoki buxgalter storno qiladi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_reason := app.fin_gl_man_reason(p);
  select * into v_e from public.gl_entries e where e.id = p ->> 'id';
  if not found then
    raise exception 'Yozuv topilmadi' using errcode = 'P0002', hint = 'fin:gl_not_found';
  end if;
  if v_e.kind <> 'manual' then
    raise exception '%', case v_e.kind
        when 'auto' then 'Avtomatik yozuvni sverka boshqaradi — hujjatni tuzating (sverka o''zi storno qiladi)'
        when 'opening' then 'Boshlang''ich qoldiq — «Boshlang''ich qoldiq» bo''limida bekor qilinadi'
        when 'close' then 'Oy yopish yozuvi — «Oy yopish»da qayta bajariladi'
        else 'Storno yozuvining o''zi storno qilinmaydi — xatoni yangi yozuv bilan tuzating' end
      using errcode = '22023', hint = 'fin:gl_man_not_manual';
  end if;
  -- pul hisobvarag'i qatori bor qo'lda yozuv (Direktor istisnosi) — storno ham faqat Direktor (audit 2026-12-15, GL-5)
  if not app.is_admin() and exists (select 1 from public.gl_lines l where l."entryId" = v_e.id and l.account ~ '^5[0-7][0-9]{2}$') then
    raise exception 'Pul hisobvarag''i yozuvini faqat Direktor storno qiladi' using errcode = '42501', hint = 'fin:gl_man_account';
  end if;
  v_res := app.fin_gl_reverse(v_e.id, null, v_reason, app.uid(), null);
  -- F4.11: 8840 yozuvi storno qilinsa — maqsadli reyestrda ishlatilgan summadan kam qolmasin (qoldiq ≥ 0 har sanada)
  if exists (select 1 from public.gl_lines l where l."entryId" = v_e.id and l.account = '8840')
     and exists (select 1 from (select v_e.day as d union select distinct e.day from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
                                 where l.account = '8840' and e.day > v_e.day) s where app.fin_gl_target_bal(s.d) < 0) then
    raise exception 'Storno qilinmaydi: 8840 qoldig''i maqsadli reyestrda ishlatilgan summadan kam qoladi — avval reyestr yozuvini bekor qiling'
      using errcode = '22023', hint = 'fin:gl_target_balance';
  end if;
  return v_res;
end $$;
revoke all on function public.fin_gl_manual_reverse(jsonb) from public, anon;
grant execute on function public.fin_gl_manual_reverse(jsonb) to authenticated;

-- ---------- Qayta tasnif ----------
-- Tilim qoldig'i (Dt − Kt) sanagacha: hisobvaraq, statiya (berilsa — aniq), tahlil (@>), «kalitsiz» (bu kalitlar yo'q qatorlar).
create or replace function app.fin_gl_man_slice(p_acc text, p_art text, p_an jsonb, p_without text[], p_day date) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(l.debit - l.credit), 0)
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where l.account = p_acc and e.day <= p_day
     and (p_art is null or l."articleId" = p_art)
     and l.analytics @> coalesce(p_an, '{}'::jsonb)
     and (cardinality(coalesce(p_without, '{}'::text[])) = 0 or not (l.analytics ?| p_without))
$$;
revoke all on function app.fin_gl_man_slice(text, text, jsonb, text[], date) from public, anon, authenticated;

-- p: {day, reason, reqId, from: {account, articleId?, analytics?, without?: [kalitlar]}, to: [{account?, articleId?, analytics?, amount, note?}]}.
--   Tilim Dt qoldiqli bo'lsa: Dt yangi tilimlar — Kt eski tilim; Kt qoldiqli bo'lsa — teskari. Σ to.amount ≤ |qoldiq|.
create or replace function public.fin_gl_reclass(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_reason text; v_req text; v_day date; v_f jsonb; v_acc text; v_art text; v_an jsonb; v_wo text[] := '{}';
  v_bal numeric; v_sum numeric := 0; v_amt numeric; v_t jsonb; v_i int := 0; v_lines jsonb := '[]'::jsonb;
  v_tacc text; v_tart text; v_tan jsonb; v_dr boolean; v_res jsonb;
begin
  if not app.fin_gl_close_rights() then
    raise exception 'Qayta tasnifni faqat Direktor yoki buxgalter kiritadi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if exists (select 1 from jsonb_object_keys(p) j where j not in ('day', 'reason', 'reqId', 'from', 'to')) then
    raise exception 'Noma''lum maydon' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_reason := app.fin_gl_man_reason(p);
  v_req := app.fin_gl_man_req(p);
  v_day := app.fin_gl_man_day(p);
  v_f := p -> 'from';
  if v_f is null or jsonb_typeof(v_f) <> 'object' or coalesce(v_f ->> 'account', '') = ''
     or (v_f ? 'analytics' and jsonb_typeof(v_f -> 'analytics') not in ('object', 'null'))
     or (v_f ? 'without' and jsonb_typeof(v_f -> 'without') not in ('array', 'null')) then
    raise exception 'Qaysi qoldiqdan (hisobvaraq, statiya, tahlil) — ko''rsating' using errcode = '22023', hint = 'fin:gl_reclass_from';
  end if;
  v_acc := v_f ->> 'account'; v_art := nullif(v_f ->> 'articleId', '');
  v_an := coalesce(nullif(v_f -> 'analytics', 'null'::jsonb), '{}'::jsonb);
  if jsonb_typeof(v_f -> 'without') = 'array' then
    select coalesce(array_agg(distinct x), '{}') into v_wo from jsonb_array_elements_text(v_f -> 'without') x;
    if exists (select 1 from unnest(v_wo) k where k !~ '^[A-Z]{1,4}$' or v_an ? k) then
      raise exception '«Kalitsiz» ro''yxati noto''g''ri' using errcode = '22023', hint = 'fin:gl_reclass_from';
    end if;
  end if;
  perform app.fin_gl_man_line_check(0, v_acc, v_an);
  if v_acc = '8840' or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(p -> 'to') = 'array' then p -> 'to' else '[]' end) x
                                where jsonb_typeof(x) = 'object' and x ->> 'account' = '8840') then
    raise exception '8840 qayta tasnif qilinmaydi — maqsadli foydalanish «Maqsadli reyestr» orqali (F4.11)' using errcode = '22023', hint = 'fin:gl_8840_register';
  end if;
  if not exists (select 1 from public.gl_accounts a where a.code = v_acc) then
    raise exception 'Hisobvaraq «%» rejada yo''q', v_acc using errcode = '22023', hint = 'fin:gl_account';
  end if;
  if jsonb_typeof(p -> 'to') <> 'array' or jsonb_array_length(p -> 'to') = 0 or jsonb_array_length(p -> 'to') > 100 then
    raise exception 'Qayerga — kamida bitta qator (ko''pi bilan 100)' using errcode = '22023', hint = 'fin:gl_reclass_to';
  end if;

  perform pg_advisory_xact_lock(hashtext('iqror_gl_reclass:' || v_acc));
  -- takror bosish: avvalgi yozuv qaytadi (qoldiq endi kamaygan bo'lishi mumkin)
  if exists (select 1 from public.gl_entries e where e."sourceType" = 'gl_reclass' and e."sourceId" = v_req) then
    return (select jsonb_build_object('ok', true, 'duplicate', true, 'id', e.id, 'year', e.year, 'no', e.no, 'day', e.day, 'period', e.period)
              from public.gl_entries e where e."sourceType" = 'gl_reclass' and e."sourceId" = v_req limit 1);
  end if;
  v_bal := app.fin_gl_man_slice(v_acc, v_art, v_an, v_wo, v_day);
  if v_bal = 0 then
    raise exception 'Bu tilimda % sanasiga qoldiq yo''q', to_char(v_day, 'DD.MM.YYYY') using errcode = '22023', hint = 'fin:gl_reclass_zero';
  end if;
  v_dr := v_bal > 0;

  for v_t in select x from jsonb_array_elements(p -> 'to') x loop
    v_i := v_i + 1;
    if jsonb_typeof(v_t) <> 'object' or (v_t ? 'analytics' and jsonb_typeof(v_t -> 'analytics') not in ('object', 'null')) then
      raise exception '%-qator noto''g''ri', v_i using errcode = '22023', hint = 'fin:gl_reclass_to';
    end if;
    begin v_amt := (v_t ->> 'amount')::numeric; exception when others then v_amt := null; end;
    if v_amt is null or v_amt <= 0 or v_amt <> round(v_amt, 2) or v_amt >= 1e12 then
      raise exception '%-qator: summa musbat, 2 xonali bo''lsin', v_i using errcode = '22023', hint = 'fin:gl_amount';
    end if;
    v_tacc := coalesce(nullif(v_t ->> 'account', ''), v_acc); v_tart := nullif(v_t ->> 'articleId', '');
    v_tan := coalesce(nullif(v_t -> 'analytics', 'null'::jsonb), '{}'::jsonb);
    perform app.fin_gl_man_line_check(v_i, v_tacc, v_tan);
    -- yangi tilimdagi o'quvchi — studentId bilan (audit 2026-12-17, R4-3); «qayerdan» tilimi esa yozilgan qatorlarni aynan tanlaydi
    v_tan := app.fin_gl_man_skey(v_tan);
    if v_tacc = v_acc and v_tart is not distinct from v_art and v_tan = v_an then
      raise exception '%-qator: yangi tilim eskisi bilan bir xil', v_i using errcode = '22023', hint = 'fin:gl_reclass_same';
    end if;
    v_sum := v_sum + v_amt;
    v_lines := v_lines || jsonb_build_object('account', v_tacc, 'debit', case when v_dr then v_amt else 0 end, 'credit', case when v_dr then 0 else v_amt end,
                                             'articleId', v_tart, 'analytics', v_tan, 'note', left(coalesce(v_t ->> 'note', ''), 300));
  end loop;
  if v_sum > abs(v_bal) then
    raise exception 'Qayta tasnif summasi % qoldiqdan (%) katta', trim_scale(v_sum), trim_scale(abs(v_bal)) using errcode = '22023', hint = 'fin:gl_reclass_over';
  end if;
  v_lines := jsonb_build_array(jsonb_build_object('account', v_acc, 'debit', case when v_dr then 0 else v_sum end, 'credit', case when v_dr then v_sum else 0 end,
                                                  'articleId', v_art, 'analytics', v_an, 'note', 'Qayta tasnif')) || v_lines;
  v_res := app.fin_gl_insert('manual', v_day,
                             left('Qayta tasnif · ' || case when exists (select 1 from jsonb_array_elements(v_lines) x where x ->> 'account' ~ '^5[0-7][0-9]{2}$')
                                                           then 'Direktor, pul hisobvarag''i · ' else '' end || v_reason, 500), v_lines,
                             jsonb_build_object('type', 'gl_reclass', 'id', v_req, 'kind', 'reclass'), null, app.uid());
  return v_res || jsonb_build_object('balance', v_bal, 'moved', v_sum, 'left', v_bal - (case when v_dr then v_sum else -v_sum end));
end $$;
revoke all on function public.fin_gl_reclass(jsonb) from public, anon;
grant execute on function public.fin_gl_reclass(jsonb) to authenticated;

-- ---------- Holat (ekran uchun) ----------
-- p: {month?} (bo'sh — joriy oy). Natija: {month, from, to, period, lockedThrough, canPost, templates, accounts, articles, entries,
--   byTemplate, people, counterparties, masked, names}. Ismlar faqat Direktorga (FD-28).
create or replace function public.fin_gl_manual_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_m text := nullif(btrim(coalesce(p ->> 'month', '')), ''); v_from date; v_to date; v_dir boolean := app.is_admin();
  v_ent jsonb; v_lock date; v_pstat text;
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: bosh kitobni Direktor, Moliya menejeri yoki buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is not null and jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_m := coalesce(v_m, to_char(app.fin_today(), 'YYYY-MM'));
  if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_man_month';
  end if;
  v_from := (v_m || '-01')::date; v_to := (v_from + interval '1 month' - interval '1 day')::date;
  select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main';
  select g.status into v_pstat from public.gl_periods g where g.id = v_m;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', e.id, 'year', e.year, 'no', e.no, 'day', e.day, 'basis', e.basis, 'amount', e.amount,
           'type', case e."sourceType" when 'gl_reclass' then 'reclass' else 'manual' end,
           'template', nullif(nullif(e."sourceKind", 'free'), 'reclass'), 'createdByName', e."createdByName", 'createdAt', e."createdAt",
           'reversedBy', (select jsonb_build_object('id', r.id, 'no', r.no, 'year', r.year, 'day', r.day, 'kind', r.kind)
                            from public.gl_entries r where r."reversalOf" = e.id),
           'lines', (select coalesce(jsonb_agg(jsonb_build_object('account', l.account, 'debit', l.debit, 'credit', l.credit, 'articleId', l."articleId",
                                                                  'analytics', app.fin_gl_rep_an(l.analytics, v_dir), 'note', l.note) order by l."lineNo"), '[]'::jsonb)
                       from public.gl_lines l where l."entryId" = e.id))
           order by e.day desc, e.year desc, e.no desc), '[]'::jsonb)
    into v_ent
    from public.gl_entries e where e.kind = 'manual' and e.day between v_from and v_to;
  return jsonb_build_object(
    'month', v_m, 'from', v_from, 'to', v_to, 'today', app.fin_today(), 'glStart', app.fin_gl_start(),
    'period', coalesce(v_pstat, 'open'), 'lockedThrough', v_lock, 'canPost', app.fin_gl_close_rights(),
    'templates', app.fin_gl_man_templates(),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a."nameUz", 'kind', a.kind, 'analytics', to_jsonb(a.analytics),
                                                              'needsArticle', app.fin_gl_needs_article(a.code),
                                                              'allowed', not app.fin_gl_man_banned(a.code) or (v_dir and a.code ~ '^5[0-7][0-9]{2}$'))
                                           order by a.code), '[]'::jsonb) from public.gl_accounts a where a.active),
    'articles', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f."nameUz", 'account', f."accountCode", 'needsNote', f."needsNote")
                                           order by f."sortOrder", f.id), '[]'::jsonb) from public.fin_articles f where f.active),
    'entries', v_ent,
    'byTemplate', (select coalesce(jsonb_object_agg(k, n), '{}'::jsonb) from (
                     select x ->> 'template' k, count(*) n from jsonb_array_elements(v_ent) x
                      where x ->> 'template' is not null and x -> 'reversedBy' = 'null'::jsonb group by 1) z),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('e', q.e, 'name', case when v_dir then q.name end) order by q.e), '[]'::jsonb) from (
                 select 'teachers:' || t.id e, t.name from public.teachers t union all select 'staff:' || s.id, s.name from public.staff s) q),
    'counterparties', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', case when v_dir then c.name end, 'kind', c.kind) order by c.id), '[]'::jsonb)
                         from public.fin_counterparties c where c.active),
    'masked', not v_dir,
    'names', case when v_dir then app.fin_gl_rep_names(coalesce((select jsonb_agg(l -> 'analytics') from jsonb_array_elements(v_ent) x,
                                                                    jsonb_array_elements(x -> 'lines') l), '[]'::jsonb)) end);
end $$;
revoke all on function public.fin_gl_manual_state(jsonb) from public, anon;
grant execute on function public.fin_gl_manual_state(jsonb) to authenticated;
