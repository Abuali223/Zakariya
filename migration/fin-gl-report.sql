\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-report.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-gl-report.sql — MOLIYA ISH REJASI, 4-BOSQICH (F4.6): BOSH KITOB HISOBOTLARI — JURNAL, OSV, KARTOCHKA, HISOB TAHLILI.
--   Reja: «Jurnal, OSV, kartochka, tahlillar; XLSX»; qabul mezoni: «OSV → kartochka → hujjat». RP-13…16 (bosh kitob qismi E5–E8 —
--   F4.9 da 1C shabloniga yig'iladi).
--
--   RPC (faqat o'qish — Direktor, Moliya menejeri, buxgalter: app.fin_gl_reader()); hammasi bitta jsonb parametr oladi:
--     fin_gl_osv({from, to, account?, by?})      — aylanma-saldo vedomosti: hisobvaraq bo'yicha davr boshi (Dt/Kt), aylanma (Dt/Kt),
--          davr oxiri (Dt/Kt); jami va balans tengligi (Σ Dt = Σ Kt har ustun juftida). by = tahlil kaliti (S, E, C, K, B, CH …) yoki
--          'article' — bitta hisobvaraq ichida kesim (account majburiy), saldo har kesim qatori uchun alohida (yoyilgan).
--     fin_gl_card({account, from, to, key?, value?, article?, limit?, offset?}) — hisobvaraq kartochkasi: davr boshi, har qator (yozuv
--          raqami, kun, asos, manba hujjat — sourceType / sourceId, muxbir hisobvaraqlar, Dt / Kt, ketma-ket qoldiq), aylanma, davr oxiri.
--     fin_gl_journal({from, to, kind?, account?, q?, limit?, offset?}) — yozuvlar jurnali qatorlari bilan (q — yozuv raqami yoki manba ID).
--     fin_gl_analysis({account, from, to}) — hisob tahlili: Dt aylanma muxbir Kt hisobvaraqlar bo'yicha, Kt aylanma muxbir Dt bo'yicha
--          (ko'p qatorli yozuv Dt — Kt juftlariga bo'linadi — app.fin_gl_entry_pairs, 1C eksporti bilan bir xil; summa ulushlanmaydi —
--          audit 2026-12-17, R6-5: avval ulush bo'yicha taqsimlanardi va Dt 9030 / Kt 9030, Dt 6310 / Kt 9030 kabi muxbirlar chiqardi).
--     «Hujjat» — kartochka qatoridan fin_gl_entry_get (F4.1) va manba ID; sahifa (assets/js/fin-gl.js) shu zanjirni ko'rsatadi.
--   audit 2026-12-15: boshlang'ich qoldiq yozuvi (kind 'opening') va uning stornosi — hamma hisobotda davr boshi qoldig'i (aylanma emas;
--     1-shakl / 4-shakl qoidasi). Balansdan tashqari (BT: 001/006/007/014) hisobvaraqlar bir tomonlama: to'liq OSV jamisi va balans
--     tengligiga kirmaydi (alohida — offBalance), hisob tahlilida muxbir bo'lmaydi.
--
--   FD-28 (ismlar): ism faqat Direktorga. Direktor javobida names — {S: {id: ism}, E: …, C / F / B: …} (o'quvchi, xodim, kontragent);
--     Moliya menejeri va buxgalterga names yo'q (masked = true): tahlil qiymatlari — ID; «O» (boshqa shaxs) qiymati — «—»; avtomatik
--     yozuvlar asosida ism bo'lishi mumkin (faktura, to'lov, bank, xarajat, kassa) — asos o'rniga manba turi va ID; kassa hujjati
--     yuridik shaxs / tizim hujjati bo'lsa asos qoladi (KO-3 eksportidagi app.kassa_mask_party qoidasi); shunday yozuvlarning qator
--     izohlari ham chiqmaydi. Qo'lda, boshlang'ich qoldiq va oy yopish yozuvlari asosi o'zgarmaydi. XLSX sahifada shu javobdan tuziladi.
--     Qidiruv (q) asos matni bo'yicha emas — ismsiz rejimda ism bo'yicha topib bo'lmasin.
--   Cheklovlar: davr — 2 yilgacha; limit — 5000 gacha (sahifa 200, eksport 5000; ortig'i — truncated).
-- =====================================================================

-- ---------- Yordamchilar ----------
create or replace function app.fin_gl_rep_rights() returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: bosh kitob hisobotlarini Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
end $$;
revoke all on function app.fin_gl_rep_rights() from public, anon, authenticated;

-- Davr: from / to ('YYYY-MM-DD'); bo'sh bo'lsa — joriy oy.
create or replace function app.fin_gl_rep_period(p jsonb, out f date, out t date)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_today date := app.fin_today();
begin
  begin
    f := coalesce(nullif(btrim(coalesce(p ->> 'from', '')), '')::date, date_trunc('month', v_today)::date);
    t := coalesce(nullif(btrim(coalesce(p ->> 'to', '')), '')::date, (date_trunc('month', v_today) + interval '1 month - 1 day')::date);
  exception when others then
    raise exception 'Sana noto''g''ri (YYYY-MM-DD)' using errcode = '22023', hint = 'fin:gl_rep_range';
  end;
  if f > t or t - f > 731 then
    raise exception 'Davr noto''g''ri: boshi oxiridan oldin va 2 yildan oshmasin' using errcode = '22023', hint = 'fin:gl_rep_range';
  end if;
end $$;
revoke all on function app.fin_gl_rep_period(jsonb) from public, anon, authenticated;

create or replace function app.fin_gl_rep_account(p_code text, p_need boolean) returns text
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v text := nullif(btrim(coalesce(p_code, '')), '');
begin
  if v is null then
    if p_need then raise exception 'Hisobvaraqni tanlang' using errcode = '22023', hint = 'fin:gl_rep_account'; end if;
    return null;
  end if;
  if not exists (select 1 from public.gl_accounts a where a.code = v) then
    raise exception 'Hisobvaraq topilmadi: %', left(v, 20) using errcode = '22023', hint = 'fin:gl_rep_account';
  end if;
  return v;
end $$;
revoke all on function app.fin_gl_rep_account(text, boolean) from public, anon, authenticated;

create or replace function app.fin_gl_rep_limit(p jsonb, out lim int, out off int)
language plpgsql immutable set search_path = public, app, pg_temp as $$
begin
  begin
    lim := coalesce((p ->> 'limit')::int, 200); off := coalesce((p ->> 'offset')::int, 0);
  exception when others then
    raise exception 'limit / offset — butun son' using errcode = '22023', hint = 'fin:gl_rep_range';
  end;
  lim := least(greatest(lim, 1), 5000); off := greatest(off, 0);
end $$;
revoke all on function app.fin_gl_rep_limit(jsonb) from public, anon, authenticated;

-- Tahlil (FD-28): ismsiz rejimda «O» (boshqa shaxs — ism yozilgan bo'lishi mumkin) yashiriladi.
create or replace function app.fin_gl_rep_an(p_an jsonb, p_dir boolean) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select case when p_dir or not coalesce(p_an, '{}'::jsonb) ? 'O' then coalesce(p_an, '{}'::jsonb)
              else p_an || jsonb_build_object('O', '—') end
$$;
revoke all on function app.fin_gl_rep_an(jsonb, boolean) from public, anon, authenticated;

-- Yozuv asosi (FD-28): {basis, hide} — hide: qator izohlarini ham chiqarmaslik.
create or replace function app.fin_gl_rep_basis(p_e public.gl_entries, p_dir boolean) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_o public.gl_entries%rowtype; v_st text; v_sid text; v_sk text; v_doc public.cash_docs%rowtype; v_lbl text;
begin
  if p_dir then return jsonb_build_object('basis', p_e.basis, 'hide', false); end if;
  if p_e."reversalOf" is not null then select * into v_o from public.gl_entries o where o.id = p_e."reversalOf"; end if;
  v_st := coalesce(p_e."sourceType", v_o."sourceType");
  v_sid := coalesce(p_e."sourceId", v_o."sourceId");
  v_sk := coalesce(nullif(p_e."sourceKind", ''), v_o."sourceKind", '');
  if v_st is null or v_st not in ('invoice', 'payment', 'credit', 'bank_line', 'exp_doc', 'cash_doc', 'cash_fix') then
    return jsonb_build_object('basis', p_e.basis, 'hide', false);
  end if;
  if v_st in ('cash_doc', 'cash_fix') then
    if v_st = 'cash_doc' then select * into v_doc from public.cash_docs d where d.id = v_sid;
    else select d.* into v_doc from public.cash_doc_fixes x join public.cash_docs d on d.id = x."docId" where x.id = v_sid; end if;
    if v_doc.id is not null and coalesce((app.kassa_mask_party(v_doc."partyType", v_doc."partyId", v_doc."partyName",
                                                                coalesce(v_doc."isSystem", false)) ->> 'partyKept')::boolean, false) then
      return jsonb_build_object('basis', p_e.basis, 'hide', false);
    end if;
    v_lbl := case when v_doc.id is null then 'Kassa hujjati' else app.fin_gl_doc_label(v_doc) end;
    v_lbl := case when v_st = 'cash_fix' then 'Qayta tasnif, ' || v_lbl when v_sk = 'void' then 'Bekor qilingan ' || v_lbl else v_lbl end;
  else
    v_lbl := case v_st || '/' || v_sk
               when 'invoice/accr' then 'O''quv haqi hisoblandi' when 'invoice/cancel' then 'Faktura bekor qilindi'
               when 'payment/recv' then 'To''lov' when 'payment/rev' then 'To''lov qaytarildi'
               when 'credit/apply' then 'Avans fakturaga qo''llandi'
               -- audit 2026-12-17 (R6-6, R4-1, R4-2): sverkaning yangi manbalari (asosida o'quvchi / to'lovchi ismi bo'lishi mumkin)
               when 'payment/match' then 'Aniqlanmagan tushum biriktirildi' when 'credit/reattr' then 'Avans o''quvchilar o''rtasida ko''chirildi'
               when 'credit/sick' then 'Kasal kunlar krediti avansga' when 'credit/recompute' then 'Qayta hisoblash: ortiqcha to''lov avansga'
               else case v_st when 'bank_line' then 'Bank ko''chirmasi qatori' when 'exp_doc' then 'Xarajat hujjati' else 'Hujjat' end end
             || ' (' || v_sid || ')';
  end if;
  return jsonb_build_object('basis', case when p_e.kind in ('storno', 'reverse') then 'Storno: ' else '' end || v_lbl || ' [ismsiz]', 'hide', true);
end $$;
revoke all on function app.fin_gl_rep_basis(public.gl_entries, boolean) from public, anon, authenticated;

-- Ismlar (faqat Direktor): tahlil obyektlari ro'yxatidan {S: {id: ism}, E: {...}, C: {...}, F: {...}, B: {...}}.
create or replace function app.fin_gl_rep_names(p_an jsonb) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  with v as (select distinct e.key as k, e.value #>> '{}' as id
               from jsonb_array_elements(coalesce(p_an, '[]'::jsonb)) a(x), jsonb_each(case when jsonb_typeof(a.x) = 'object' then a.x else '{}' end) e
              where e.key in ('S', 'E', 'C', 'F', 'B') and jsonb_typeof(e.value) in ('string', 'number')),
  n as (
    -- audit 2026-12-17 (R4-3): S — o'quvchining studentId si (avtomatik yozuvlar, boshlang'ich qoldiq va solishtiruv kaliti) yoki eski
    --   hujjat ID si (students.id) — ikkalasi bo'yicha; avval faqat students.id, studentId li qatorlarda ism chiqmasdi
    select v.k, v.id, (select s.name from public.students s where s."studentId" = v.id or s.id = v.id
                        order by coalesce(s."studentId" = v.id, false) desc, s.id limit 1) as name
      from v where v.k = 'S'
    union all
    select v.k, v.id, c.name from v join public.fin_counterparties c on c.id = v.id where v.k in ('C', 'F', 'B')
    union all
    select v.k, v.id, coalesce(
             case split_part(v.id, ':', 1) when 'staff' then (select st.name from public.staff st where st.id = substr(v.id, 7))
                                           when 'teachers' then (select tc.name from public.teachers tc where tc.id = substr(v.id, 10)) end,
             (select st.name from public.staff st where st.id = v.id), (select tc.name from public.teachers tc where tc.id = v.id))
      from v where v.k = 'E')
  select case when app.is_admin() then coalesce((select jsonb_object_agg(k, m) from (
           select k, jsonb_object_agg(id, name) m from n where coalesce(name, '') <> '' group by k) z), '{}'::jsonb) end
$$;
revoke all on function app.fin_gl_rep_names(jsonb) from public, anon, authenticated;

-- Yozuvlarni Dt — Kt juftlariga bo'lish (1C eksporti — fin-gl-export.sql, E5–E8 — va hisob tahlili uchun YAGONA qoida). Natija: (eid,
--   seq, dline, kline, amount, norm) — qator ID lari, summa (storno — manfiy), norm — aralash ishorali yozuv aylantirilgan.
--   Audit 2026-12-17 (R6-5): bosh kitob qatorlari kanonik tartibda saqlanadi (app.fin_gl_norm — hisobvaraq bo'yicha saralangan, bir xil
--   qatorlar qo'shilgan), shuning uchun qatorlarni navbatma-navbat juftlash noto'g'ri korrespondensiya berardi (faktura: Dt 4010 / Kt 4010,
--   Dt 6310 / Kt 9030; MC-6: Dt 4010 / Kt 6010; MC-9: Dt 9030 / Kt 9030). Endi har Dt qatori uchun Kt qatori: (1) boshqa hisobvaraq
--   (o'zi bilan — faqat boshqasi qolmasa), (2) shular ichida avval o'sha statiyali (ikkalasida bor bo'lsa) va o'sha tahlilli, (3) teng
--   bo'lsa — qator tartibida. Summa ulushlanmaydi, tiyin yo'qolmaydi (juft — ikki qator qoldig'ining kichigi). Ishora guruhlari, aralash
--   ishorali yozuvni tomonga aylantirish (norm) va balansdan tashqari qatorlar (bir tomonlama; audit 2026-12-15, A8-F5) — avvalgidek.
create or replace function app.fin_gl_entry_pairs(p_ids text[])
returns table (eid text, seq int, dline text, kline text, amount numeric, norm boolean)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  e record; g int; x int; n int; i int; j int; j0 int; nk int; m numeric; v_s numeric; v_ok boolean;
  v_best int; v_sc int; v_bsc int; v_max int; v_d int[]; v_da numeric[]; v_k int[]; v_ka numeric[];
begin
  for e in select l."entryId" as id, array_agg(l.id order by l."lineNo") as ids, array_agg(l.account order by l."lineNo") as acc,
                  array_agg(l.debit order by l."lineNo") as dt, array_agg(l.credit order by l."lineNo") as kt,
                  array_agg(l."articleId" order by l."lineNo") as art, array_agg(l.analytics order by l."lineNo") as an,
                  array_agg(a.kind = 'BT' order by l."lineNo") as bt
             from public.gl_lines l join public.gl_accounts a on a.code = l.account
            where l."entryId" = any (p_ids)
            group by l."entryId" loop
    eid := e.id; seq := 0; n := array_length(e.ids, 1);
    -- ishora guruhlari (musbat / manfiy — storno) o'zi balanslanadimi; balansdan tashqari qatorlarsiz
    v_ok := true;
    foreach g in array array[1, -1] loop
      v_s := 0;
      for x in 1 .. n loop
        if not e.bt[x] and sign(e.dt[x] + e.kt[x]) = g then v_s := v_s + e.dt[x] - e.kt[x]; end if;
      end loop;
      v_ok := v_ok and v_s = 0;
    end loop;
    foreach g in array case when v_ok then array[1, -1] else array[0] end loop
      -- g = 0 (aylantirish): musbat Dt va manfiy Kt — Dt tomoni, musbat Kt va manfiy Dt — Kt tomoni (summalar musbat)
      v_d := '{}'; v_da := '{}'; v_k := '{}'; v_ka := '{}';
      for x in 1 .. n loop
        continue when e.bt[x];
        if (g = 0 and (e.dt[x] > 0 or e.kt[x] < 0)) or (g <> 0 and e.dt[x] <> 0 and sign(e.dt[x]) = g) then
          v_d := v_d || x; v_da := v_da || abs(e.dt[x] + e.kt[x]);
        elsif (g = 0 and (e.kt[x] > 0 or e.dt[x] < 0)) or (g <> 0 and e.kt[x] <> 0 and sign(e.kt[x]) = g) then
          v_k := v_k || x; v_ka := v_ka || abs(e.dt[x] + e.kt[x]);
        end if;
      end loop;
      nk := coalesce(array_length(v_k, 1), 0);
      continue when coalesce(array_length(v_d, 1), 0) = 0 or nk = 0;
      j0 := 1;   -- birinchi to'liq juftlanmagan Kt qatori
      for i in 1 .. array_length(v_d, 1) loop
        v_max := case when e.art[v_d[i]] is not null then 3 else 1 end;
        while v_da[i] > 0 loop
          while j0 <= nk and v_ka[j0] = 0 loop j0 := j0 + 1; end loop;
          exit when j0 > nk;
          v_best := null; v_bsc := -1;
          for j in j0 .. nk loop
            continue when v_ka[j] = 0 or e.acc[v_k[j]] = e.acc[v_d[i]];
            v_sc := case when e.art[v_d[i]] is not null and e.art[v_k[j]] = e.art[v_d[i]] then 2 else 0 end
                    + case when e.an[v_k[j]] = e.an[v_d[i]] then 1 else 0 end;
            if v_sc > v_bsc then v_best := j; v_bsc := v_sc; end if;
            exit when v_bsc = v_max;
          end loop;
          j := coalesce(v_best, j0);   -- Kt tomonida faqat shu hisobvaraq qoldi — o'zi bilan (balanslangan yozuvda amalda bo'lmaydi)
          m := least(v_da[i], v_ka[j]);
          seq := seq + 1; dline := e.ids[v_d[i]]; kline := e.ids[v_k[j]]; amount := case when g = -1 then -m else m end; norm := g = 0;
          return next;
          v_da[i] := v_da[i] - m; v_ka[j] := v_ka[j] - m;
        end loop;
      end loop;
    end loop;
    -- balansdan tashqari (BT) qatorlar — bir tomonlama provodka (ikkinchi tomoni null; storno — manfiy summa)
    for x in 1 .. n loop
      continue when not e.bt[x];
      seq := seq + 1; dline := case when e.dt[x] <> 0 then e.ids[x] end; kline := case when e.dt[x] <> 0 then null else e.ids[x] end;
      amount := e.dt[x] + e.kt[x]; norm := false;
      return next;
    end loop;
  end loop;
end $$;
revoke all on function app.fin_gl_entry_pairs(text[]) from public, anon, authenticated;

-- ---------- RP-14: aylanma-saldo vedomosti (OSV) ----------
create or replace function public.fin_gl_osv(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_f date; v_t date; v_acc text; v_by text := nullif(btrim(coalesce(p ->> 'by', '')), ''); v_dir boolean := app.is_admin();
  v_rows jsonb; v_tot jsonb; v_off jsonb;
begin
  perform app.fin_gl_rep_rights();
  select f, t into v_f, v_t from app.fin_gl_rep_period(p);
  v_acc := app.fin_gl_rep_account(p ->> 'account', v_by is not null);
  if v_by is not null and v_by <> 'article' and v_by !~ '^[A-Z]{1,4}$' then
    raise exception 'Kesim noto''g''ri (tahlil kaliti yoki article)' using errcode = '22023', hint = 'fin:gl_rep_by';
  end if;
  with l as (
    -- audit 2026-12-15 (A8-F6): boshlang'ich qoldiq yozuvi (va uning stornosi) — davr boshi qoldig'i, aylanma emas
    --   (1-shakl app.fin_gl_f1_vals va 4-shakl kabi; yozuv bosh kitob boshlanish kuni bilan, aks holda yanvar aylanmasiga tushardi)
    select l.account, e.day, l.debit, l.credit,
           e.day < v_f or e.kind = 'opening' or coalesce(o.kind, '') = 'opening' as op,
           case when v_by is null then ''
                when v_by = 'article' then coalesce(l."articleId", '')
                when v_by = 'O' and not v_dir then case when l.analytics ? 'O' then '—' else '' end
                else coalesce(l.analytics ->> v_by, '') end as g
      from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
      left join public.gl_entries o on o.id = e."reversalOf"
     where e.day <= v_t and (v_acc is null or l.account = v_acc)),
  s as (
    select account, g, sum(case when op then debit - credit else 0 end) o,
           sum(case when op then 0 else debit end) td, sum(case when op then 0 else credit end) tk
      from l group by account, g),
  r as (
    select s.account, s.g, a."nameUz", a.kind, a."sortOrder",
           greatest(s.o, 0) odt, greatest(-s.o, 0) okt, s.td, s.tk,
           greatest(s.o + s.td - s.tk, 0) cdt, greatest(-(s.o + s.td - s.tk), 0) ckt,
           -- audit 2026-12-15 (A8-F5): balansdan tashqari (BT) hisobvaraqlar bir tomonlama — to'liq OSV jamisi va balans tengligiga
           --   kirmaydi (1C dagi kabi jamidan keyin alohida: offBalance); bitta hisobvaraq tanlansa — jami o'sha qatorlar
           v_acc is not null or a.kind <> 'BT' as inb
      from s join public.gl_accounts a on a.code = s.account
     where s.o <> 0 or s.td <> 0 or s.tk <> 0)
  select coalesce(jsonb_agg(jsonb_build_object('account', account, 'name', "nameUz", 'kind', kind, 'key', g,
                                               'oDt', odt, 'oKt', okt, 'tDt', td, 'tKt', tk, 'cDt', cdt, 'cKt', ckt)
                            order by "sortOrder", account, g), '[]'::jsonb),
         jsonb_build_object('oDt', coalesce(sum(odt) filter (where inb), 0), 'oKt', coalesce(sum(okt) filter (where inb), 0),
                            'tDt', coalesce(sum(td) filter (where inb), 0), 'tKt', coalesce(sum(tk) filter (where inb), 0),
                            'cDt', coalesce(sum(cdt) filter (where inb), 0), 'cKt', coalesce(sum(ckt) filter (where inb), 0)),
         case when bool_or(not inb) then
           jsonb_build_object('oDt', coalesce(sum(odt) filter (where not inb), 0), 'oKt', coalesce(sum(okt) filter (where not inb), 0),
                              'tDt', coalesce(sum(td) filter (where not inb), 0), 'tKt', coalesce(sum(tk) filter (where not inb), 0),
                              'cDt', coalesce(sum(cdt) filter (where not inb), 0), 'cKt', coalesce(sum(ckt) filter (where not inb), 0)) end
    into v_rows, v_tot, v_off from r;
  return jsonb_build_object('from', v_f, 'to', v_t, 'account', v_acc, 'by', v_by, 'rows', v_rows, 'totals', v_tot, 'offBalance', v_off,
    'balanced', case when v_acc is null then (v_tot ->> 'oDt')::numeric = (v_tot ->> 'oKt')::numeric
                                         and (v_tot ->> 'tDt')::numeric = (v_tot ->> 'tKt')::numeric
                                         and (v_tot ->> 'cDt')::numeric = (v_tot ->> 'cKt')::numeric end,
    'masked', not v_dir,
    'names', case when v_dir and v_by ~ '^(S|E|C|F|B)$' then
               app.fin_gl_rep_names((select coalesce(jsonb_agg(jsonb_build_object(v_by, x ->> 'key')), '[]'::jsonb)
                                       from jsonb_array_elements(v_rows) x where x ->> 'key' <> '')) end);
end $$;
revoke all on function public.fin_gl_osv(jsonb) from public, anon;
grant execute on function public.fin_gl_osv(jsonb) to authenticated;

-- ---------- RP-15: hisobvaraq kartochkasi ----------
create or replace function public.fin_gl_card(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_f date; v_t date; v_acc text; v_lim int; v_off int; v_dir boolean := app.is_admin();
  v_key text := nullif(btrim(coalesce(p ->> 'key', '')), ''); v_val text := p ->> 'value';
  v_art text := nullif(btrim(coalesce(p ->> 'article', '')), '');
  v_open numeric; v_td numeric; v_tk numeric; v_n int; v_lines jsonb; v_a public.gl_accounts%rowtype;
begin
  perform app.fin_gl_rep_rights();
  select f, t into v_f, v_t from app.fin_gl_rep_period(p);
  v_acc := app.fin_gl_rep_account(p ->> 'account', true);
  select lim, off into v_lim, v_off from app.fin_gl_rep_limit(p);
  if v_key is not null and v_key !~ '^[A-Z]{1,4}$' then
    raise exception 'Tahlil kaliti noto''g''ri' using errcode = '22023', hint = 'fin:gl_rep_by';
  end if;
  if v_key = 'O' and not v_dir then
    raise exception 'Bu kesim faqat Direktorga ochiq (FD-28)' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  select * into v_a from public.gl_accounts a where a.code = v_acc;
  if to_regclass('pg_temp.gl_rep_card') is null then
    create temp table gl_rep_card (eid text, lid text, year int, no int, day date, line int, debit numeric, credit numeric, bal numeric, ord int) on commit drop;
  end if;
  truncate gl_rep_card;
  -- audit 2026-12-15 (A8-F6): boshlang'ich qoldiq yozuvi (va uning stornosi) — davr boshi qoldig'iga, kartochka qatoriga emas (OSV kabi)
  select coalesce(sum(case when e.day < v_f or e.kind = 'opening' or coalesce(o.kind, '') = 'opening' then l.debit - l.credit else 0 end), 0),
         coalesce(sum(case when e.day < v_f or e.kind = 'opening' or coalesce(o.kind, '') = 'opening' then 0 else l.debit end), 0),
         coalesce(sum(case when e.day < v_f or e.kind = 'opening' or coalesce(o.kind, '') = 'opening' then 0 else l.credit end), 0)
    into v_open, v_td, v_tk
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" left join public.gl_entries o on o.id = e."reversalOf"
   where l.account = v_acc and e.day <= v_t
     and (v_key is null or coalesce(l.analytics ->> v_key, '') = coalesce(v_val, ''))
     and (v_art is null or l."articleId" is not distinct from nullif(v_art, '-'));
  insert into gl_rep_card
  select e.id, l.id, e.year, e.no, e.day, l."lineNo", l.debit, l.credit,
         v_open + sum(l.debit - l.credit) over (order by e.day, e.year, e.no, l."lineNo" rows unbounded preceding),
         row_number() over (order by e.day, e.year, e.no, l."lineNo")
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" left join public.gl_entries o on o.id = e."reversalOf"
   where l.account = v_acc and e.day between v_f and v_t and e.kind <> 'opening' and coalesce(o.kind, '') <> 'opening'
     and (v_key is null or coalesce(l.analytics ->> v_key, '') = coalesce(v_val, ''))
     and (v_art is null or l."articleId" is not distinct from nullif(v_art, '-'));
  select count(*) into v_n from gl_rep_card;
  select coalesce(jsonb_agg(jsonb_build_object(
           'entryId', c.eid, 'year', c.year, 'no', c.no, 'day', c.day, 'kind', e.kind, 'lineNo', c.line,
           'basis', b ->> 'basis', 'sourceType', e."sourceType", 'sourceId', e."sourceId", 'sourceKind', e."sourceKind", 'reversalOf', e."reversalOf",
           'debit', c.debit, 'credit', c.credit, 'balance', c.bal, 'articleId', l."articleId",
           'analytics', app.fin_gl_rep_an(l.analytics, v_dir), 'note', case when (b ->> 'hide')::boolean then '' else l.note end,
           'corr', (select coalesce(jsonb_agg(distinct o.account), '[]'::jsonb) from public.gl_lines o
                     where o."entryId" = c.eid and (o.debit <> 0) <> (l.debit <> 0)))
           order by c.ord), '[]'::jsonb)
    into v_lines
    from gl_rep_card c join public.gl_lines l on l.id = c.lid join public.gl_entries e on e.id = c.eid
         cross join lateral (select app.fin_gl_rep_basis(e, v_dir) as b) bb
   where c.ord > v_off and c.ord <= v_off + v_lim;
  return jsonb_build_object('from', v_f, 'to', v_t, 'account', v_acc, 'name', v_a."nameUz", 'kind', v_a.kind, 'analyticsKeys', to_jsonb(v_a.analytics),
    'key', v_key, 'value', case when v_key is not null then v_val end, 'article', v_art,
    'opening', v_open, 'tDt', v_td, 'tKt', v_tk, 'closing', v_open + v_td - v_tk,
    'count', v_n, 'offset', v_off, 'limit', v_lim, 'truncated', v_n > v_off + v_lim, 'lines', v_lines, 'masked', not v_dir,
    'names', case when v_dir then app.fin_gl_rep_names(coalesce((select jsonb_agg(x -> 'analytics') from jsonb_array_elements(v_lines) x), '[]'::jsonb)
                                                       || case when v_key ~ '^(S|E|C|F|B)$' then jsonb_build_array(jsonb_build_object(v_key, v_val)) else '[]'::jsonb end) end);
end $$;
revoke all on function public.fin_gl_card(jsonb) from public, anon;
grant execute on function public.fin_gl_card(jsonb) to authenticated;

-- ---------- RP-13: yozuvlar jurnali ----------
create or replace function public.fin_gl_journal(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_f date; v_t date; v_acc text; v_lim int; v_off int; v_dir boolean := app.is_admin();
  v_kind text := nullif(btrim(coalesce(p ->> 'kind', '')), ''); v_q text := nullif(btrim(coalesce(p ->> 'q', '')), '');
  v_n int; v_sum numeric; v_rows jsonb;
begin
  perform app.fin_gl_rep_rights();
  select f, t into v_f, v_t from app.fin_gl_rep_period(p);
  v_acc := app.fin_gl_rep_account(p ->> 'account', false);
  select lim, off into v_lim, v_off from app.fin_gl_rep_limit(p);
  if v_kind is not null and v_kind not in ('auto', 'manual', 'opening', 'close', 'storno', 'reverse') then
    raise exception 'Yozuv turi noto''g''ri' using errcode = '22023', hint = 'fin:gl_rep_by';
  end if;
  if to_regclass('pg_temp.gl_rep_j') is null then create temp table gl_rep_j (id text, ord int) on commit drop; end if;
  truncate gl_rep_j;
  insert into gl_rep_j
  select e.id, row_number() over (order by e.day, e.year, e.no)
    from public.gl_entries e
   where e.day between v_f and v_t and (v_kind is null or e.kind = v_kind)
     and (v_acc is null or exists (select 1 from public.gl_lines l where l."entryId" = e.id and l.account = v_acc))
     and (v_q is null or e.no::text = v_q or e."sourceId" = v_q or e.id = v_q);
  select count(*), coalesce(sum(e.amount), 0) into v_n, v_sum from gl_rep_j j join public.gl_entries e on e.id = j.id;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', e.id, 'year', e.year, 'no', e.no, 'day', e.day, 'period', e.period, 'kind', e.kind, 'basis', b ->> 'basis',
           'sourceType', e."sourceType", 'sourceId', e."sourceId", 'sourceKind', e."sourceKind", 'reversalOf', e."reversalOf",
           'amount', e.amount, 'createdByName', e."createdByName",
           'lines', (select coalesce(jsonb_agg(jsonb_build_object('lineNo', l."lineNo", 'account', l.account, 'debit', l.debit, 'credit', l.credit,
                                                                  'articleId', l."articleId", 'analytics', app.fin_gl_rep_an(l.analytics, v_dir),
                                                                  'note', case when (b ->> 'hide')::boolean then '' else l.note end)
                                               order by l."lineNo"), '[]'::jsonb)
                       from public.gl_lines l where l."entryId" = e.id))
           order by j.ord), '[]'::jsonb)
    into v_rows
    from gl_rep_j j join public.gl_entries e on e.id = j.id cross join lateral (select app.fin_gl_rep_basis(e, v_dir) as b) bb
   where j.ord > v_off and j.ord <= v_off + v_lim;
  return jsonb_build_object('from', v_f, 'to', v_t, 'account', v_acc, 'kind', v_kind, 'q', v_q,
    'count', v_n, 'amount', v_sum, 'offset', v_off, 'limit', v_lim, 'truncated', v_n > v_off + v_lim, 'entries', v_rows, 'masked', not v_dir,
    'names', case when v_dir then app.fin_gl_rep_names(coalesce((select jsonb_agg(l -> 'analytics') from jsonb_array_elements(v_rows) x,
                                                                     jsonb_array_elements(x -> 'lines') l), '[]'::jsonb)) end);
end $$;
revoke all on function public.fin_gl_journal(jsonb) from public, anon;
grant execute on function public.fin_gl_journal(jsonb) to authenticated;

-- ---------- RP-16: hisob tahlili (muxbir hisobvaraqlar bo'yicha) ----------
create or replace function public.fin_gl_analysis(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_f date; v_t date; v_acc text; v_open numeric; v_td numeric; v_tk numeric; v_dt jsonb; v_kt jsonb; v_a public.gl_accounts%rowtype;
begin
  perform app.fin_gl_rep_rights();
  select f, t into v_f, v_t from app.fin_gl_rep_period(p);
  v_acc := app.fin_gl_rep_account(p ->> 'account', true);
  select * into v_a from public.gl_accounts a where a.code = v_acc;
  -- audit 2026-12-15 (A8-F6): boshlang'ich qoldiq yozuvi (va uning stornosi) — davr boshi qoldig'i, aylanma emas (OSV kabi)
  select coalesce(sum(case when e.day < v_f or e.kind = 'opening' or coalesce(rv.kind, '') = 'opening' then l.debit - l.credit else 0 end), 0),
         coalesce(sum(case when e.day < v_f or e.kind = 'opening' or coalesce(rv.kind, '') = 'opening' then 0 else l.debit end), 0),
         coalesce(sum(case when e.day < v_f or e.kind = 'opening' or coalesce(rv.kind, '') = 'opening' then 0 else l.credit end), 0)
    into v_open, v_td, v_tk
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId" left join public.gl_entries rv on rv.id = e."reversalOf"
   where l.account = v_acc and e.day <= v_t;
  -- audit 2026-12-15 (A8-F5): balansdan tashqari (BT) qatorlar bir tomonlama — muxbir bo'lmaydi: BT hisobvaraq tahlilida muxbir yo'q,
  --   balansdagi hisobvaraq tahlilida BT qatorlari qarama-qarshi tomonga kirmaydi (PR-18: 4010 Kt — 9430 ga to'liq, 007 ga emas)
  -- audit 2026-12-17 (R6-5): muxbirlar — 1C eksportidagi Dt — Kt juftlaridan (app.fin_gl_entry_pairs; avval qarama-qarshi tomon
  --   qatorlari ulushida taqsimlanardi: ko'p qatorli yozuvda Dt 6310 «9030 ga», Dt 9030 «9030 ga» bo'lib chiqardi). Shu hisobvaraq qatori
  --   juftning qaysi tomonida bo'lsa, muxbir — ikkinchisi; tomon va ishora qatorning o'zidan (aralash ishorali aylantirilgan juftda ham
  --   aylanma bilan mos).
  with pr as (
    select p.amount as pa, dl.account as dacc, dl.debit as dd, dl.credit as dc, kl.account as kacc, kl.debit as kd, kl.credit as kc
      from app.fin_gl_entry_pairs(array(
             select e.id from public.gl_entries e left join public.gl_entries rv on rv.id = e."reversalOf"
              where v_a.kind <> 'BT' and e.day between v_f and v_t and e.kind <> 'opening' and coalesce(rv.kind, '') <> 'opening'
                and exists (select 1 from public.gl_lines x where x."entryId" = e.id and x.account = v_acc))) p
      join public.gl_lines dl on dl.id = p.dline join public.gl_lines kl on kl.id = p.kline),
  z as (
    select (dd <> 0) as dside, kacc as corr, sign(dd + dc) * abs(pa) as v from pr where dacc = v_acc
    union all
    select (kd <> 0) as dside, dacc as corr, sign(kd + kc) * abs(pa) as v from pr where kacc = v_acc),
  g as (select dside, z.corr, sum(v) v from z group by dside, z.corr having sum(v) <> 0)
  select coalesce(jsonb_agg(jsonb_build_object('account', g.corr, 'name', a."nameUz", 'amount', g.v) order by a."sortOrder", g.corr)
                    filter (where g.dside), '[]'::jsonb),
         coalesce(jsonb_agg(jsonb_build_object('account', g.corr, 'name', a."nameUz", 'amount', g.v) order by a."sortOrder", g.corr)
                    filter (where not g.dside), '[]'::jsonb)
    into v_dt, v_kt
    from g join public.gl_accounts a on a.code = g.corr;
  return jsonb_build_object('from', v_f, 'to', v_t, 'account', v_acc, 'name', v_a."nameUz", 'kind', v_a.kind,
    'opening', v_open, 'tDt', v_td, 'tKt', v_tk, 'closing', v_open + v_td - v_tk, 'debit', v_dt, 'credit', v_kt);
end $$;
revoke all on function public.fin_gl_analysis(jsonb) from public, anon;
grant execute on function public.fin_gl_analysis(jsonb) to authenticated;

notify pgrst, 'reload schema';
