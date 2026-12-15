-- =====================================================================================================================
-- F4.2 (reliz 36): kassa hujjatlaridan bosh kitobga provodka (§4.6, manba NEW) va 1-yanvardan orqaga o'tkazish (back-post).
--
-- Qoida: kassa hujjati (KO-1, KO-2, dalolatnoma) o'tkazilganda — o'sha tranzaksiyada bosh kitobda balansli yozuv (tur «auto»,
--   sana — hujjatning kassa kuni, manba kaliti cash_doc / hujjat id / post). Hujjat qatorlari (cash_doc_lines) allaqachon Dt / Kt
--   hisobvaraqlari bilan saqlanadi (§4.5 xaritasi) — har hujjat qatori bosh kitobda ikki qator: debet va kredit, o'sha statiya bilan.
--   Bosh kitob yozuvi yozilmasa (hisobvaraq, statiya, qulflangan oy …) — hujjat ham o'tkazilmaydi (qat'iy: «har hujjatda balansli yozuv»).
--   Tahlil: 5010 qatorida K = kassa; boshqa qatorda — qator tahlili (S o'quvchi, INV faktura, M oy, PAY to'lov, P hisobdor, T turi)
--   va hujjat tomoni (S / E / C / F / B, «boshqa» — O = ism).
-- Bekor qilish (posted → void): hujjat yozuvi storno qilinadi (fin_gl_reverse: oy ochiq va kun yopilmagan — o'sha kunga qizil storno,
--   aks holda bugungi sana bilan teskari yozuv); hujjatdagi tasdiqlangan qayta tasnif (QT) yozuvlari ham — oxirgisidan boshlab.
--   Hujjat bosh kitob boshlanishidan oldin o'tkazilib, keyin bekor qilingan bo'lsa (yozuvi yo'q — qoldig'i boshlang'ich qoldiqda) —
--   bekor qilingan kunga teskari yozuv (manba void), lekin faqat boshlang'ich qoldiq tasdiqlangandan keyin bekor qilinganda (undan
--   oldin bekor qilingani boshlang'ich qoldiqqa kirmagan — audit 2026-12-15, GL-7).
-- Qayta tasnif (F2.13, cash_doc_fixes → approved): dalolatnoma sanasiga tuzatish yozuvi — o'zgargan har naqd qator: Dt yangi hisobvaraq
--   (yangi statiya, yangi tomon) / Kt eski hisobvaraq (eski statiya, eski tomon); statiya o'zgarsa — naqd qatori ham: Dt 5010 [eski
--   statiya] / Kt 5010 [yangi statiya] (pul oqimi tasnifi uchun; audit 2026-12-15). Faqat asos o'zgargan bo'lsa — yozuv yo'q.
-- Boshlang'ich qoldiq dalolatnomasi (nc_opening, Dt 5010 Kt 0000) — bosh kitobga yozilmaydi: kassa qoldig'i bosh kitobga boshlang'ich
--   qoldiq yozuvi bilan kiradi (F4.4). Boshlanishdan oldingi hujjatlar — ham (ularning natijasi boshlang'ich qoldiqda).
-- Sinov kassasi (cash_desks."isTest") hujjatlari — hech qachon (CT-20: hisobotlarga kirmaydi; audit 2026-12-15, GL-1): o'tkazish,
--   bekor qilish, QT va orqaga o'tkazish ularni o'tkazib yuboradi, «yozilmagan hujjatlar» ro'yxatida ham yo'q.
-- Orqaga o'tkazish: app.fin_gl_backpost — boshlanish sanasidan beri o'tkazilgan / bekor qilingan / tuzatilgan hujjatlarni xronologik
--   tartibda bosh kitobga yozadi (manba kaliti — takror ishga tushirish yangi yozuv yaratmaydi); har hodisa alohida: xato bo'lsa — ro'yxatda,
--   qolganlari yoziladi. Deploy zanjirida chaqiriladi; Direktor «public.fin_gl_backpost» bilan qayta ishga tushiradi.
-- Qulf tartibi: kassa qulflari (L4 kassa, L5 raqam) → bosh kitob (fin_org FOR SHARE, oy FOR SHARE, yil maslahat qulfi).
-- =====================================================================================================================

-- ---------- Hujjat qatorining tahlili ----------
create or replace function app.fin_gl_doc_an(p_doc public.cash_docs, p_line public.cash_doc_lines, p_account text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v jsonb := '{}'::jsonb; v_a jsonb := coalesce(p_line.analytics, '{}'::jsonb); v_pk text; v_val text;
begin
  if p_account = '5010' then
    return jsonb_build_object('K', p_doc.desk);
  end if;
  -- qator tahlili (kassa kalitlari → bosh kitob kalitlari)
  select coalesce(jsonb_object_agg(m.k, left(btrim(v_a ->> m.src), 120)), '{}'::jsonb) into v
    from (values ('S', 'studentId'), ('INV', 'invoiceId'), ('M', 'month'), ('PAY', 'paymentId'), ('P', 'partyId'), ('T', 'kind')) m(k, src)
   where jsonb_typeof(v_a -> m.src) in ('string', 'number') and btrim(v_a ->> m.src) <> '';
  -- hujjat tomoni
  v_pk := case p_doc."partyType" when 'student' then 'S' when 'employee' then 'E' when 'counterparty' then 'C'
                                 when 'founder' then 'F' when 'bank' then 'B' when 'other' then 'O' end;
  v_val := left(btrim(case when p_doc."partyType" = 'other' then coalesce(nullif(p_doc."partyName", ''), p_doc."partyId")
                           else coalesce(p_doc."partyId", '') end), 120);
  if v_pk is not null and coalesce(v_val, '') <> '' and not v ? v_pk then
    v := v || jsonb_build_object(v_pk, v_val);
  end if;
  return v;
end $$;
revoke all on function app.fin_gl_doc_an(public.cash_docs, public.cash_doc_lines, text) from public, anon, authenticated;

-- Hujjat yorlig'i (yozuv asosi uchun): «KO-1 №12/2027 (05.01.2027): …»
create or replace function app.fin_gl_doc_label(p_doc public.cash_docs) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select (case p_doc.series when 'KO1' then 'KO-1' when 'KO2' then 'KO-2' when 'OFS' then 'O''zaro hisob dalolatnomasi'
                            when 'ADV' then 'Avans hisoboti' else 'Dalolatnoma' end)
         || ' №' || coalesce(p_doc.no::text, '—') || '/' || coalesce(p_doc.year::text, '—')
         || ' (' || coalesce(to_char(p_doc."businessDay", 'DD.MM.YYYY'), '—') || ')'
$$;
revoke all on function app.fin_gl_doc_label(public.cash_docs) from public, anon, authenticated;

-- Hujjat bosh kitobga yoziladimi (boshlanishdan keyin, boshlang'ich qoldiq dalolatnomasi emas, sinov kassasi hujjati emas).
--   Audit 2026-12-15 (GL-1): sinov kassasi (cash_desks."isTest") hujjatlari haqiqiy hisobga kirmaydi (CT-20; ishga-tushirish.md —
--   «hisobotlarga, Buxgalteriyaga kirmaydi»; kassa-checks 19-band) — na o'tkazishda, na bekor qilishda, na QT da, na orqaga o'tkazishda.
create or replace function app.fin_gl_doc_in(p_doc public.cash_docs) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select p_doc."businessDay" is not null and p_doc.op is distinct from 'nc_opening' and p_doc."businessDay" >= app.fin_gl_start()
     and not coalesce((select k."isTest" from public.cash_desks k where k.id = p_doc.desk), false)
$$;
revoke all on function app.fin_gl_doc_in(public.cash_docs) from public, anon, authenticated;

-- ---------- O'tkazilgan hujjat → yozuv ----------
--   Natija: fin_gl_insert natijasi; yozilmaydigan hujjatda — NULL. Takror chaqiruv — mavjud yozuv (duplicate).
create or replace function app.fin_gl_doc_post(p_doc_id text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_doc public.cash_docs%rowtype; v_lines jsonb := '[]'::jsonb; l public.cash_doc_lines%rowtype; v_basis text;
begin
  select * into v_doc from public.cash_docs c where c.id = p_doc_id;
  if not found then raise exception 'Hujjat topilmadi' using errcode = 'P0002', hint = 'fin:gl_not_found'; end if;
  if v_doc.status not in ('posted', 'void') or not app.fin_gl_doc_in(v_doc) then
    return null;
  end if;
  -- yozuvi bor — o'sha (oy keyin qulflangan bo'lsa ham xatosiz)
  if exists (select 1 from public.gl_entries e where e."sourceType" = 'cash_doc' and e."sourceId" = v_doc.id and e."sourceKind" = 'post' and e."sourceVer" = 1) then
    return (select jsonb_build_object('ok', true, 'duplicate', true, 'id', e.id, 'year', e.year, 'no', e.no, 'day', e.day, 'period', e.period)
              from public.gl_entries e where e."sourceType" = 'cash_doc' and e."sourceId" = v_doc.id and e."sourceKind" = 'post' and e."sourceVer" = 1);
  end if;
  for l in select * from public.cash_doc_lines x where x."docId" = v_doc.id order by x."lineNo" loop
    v_lines := v_lines
      || jsonb_build_object('account', l.debit, 'debit', l.amount, 'articleId', l."articleId",
                            'analytics', app.fin_gl_doc_an(v_doc, l, l.debit), 'note', left(l.note, 300))
      || jsonb_build_object('account', l.credit, 'credit', l.amount, 'articleId', l."articleId",
                            'analytics', app.fin_gl_doc_an(v_doc, l, l.credit), 'note', left(l.note, 300));
  end loop;
  v_basis := left(app.fin_gl_doc_label(v_doc) || ': ' || coalesce(nullif(btrim(v_doc.basis), ''), v_doc.op), 500);
  return app.fin_gl_insert('auto', v_doc."businessDay", v_basis, v_lines,
                           jsonb_build_object('type', 'cash_doc', 'id', v_doc.id, 'kind', 'post', 'ver', 1), null, v_doc."postedBy");
end $$;
revoke all on function app.fin_gl_doc_post(text) from public, anon, authenticated;

-- ---------- Qayta tasnif (QT) → tuzatish yozuvi ----------
create or replace function app.fin_gl_fix_post(p_fix_id text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_f public.cash_doc_fixes%rowtype; v_doc public.cash_docs%rowtype; v_lines jsonb := '[]'::jsonb;
  b jsonb; a jsonb; v_old_an jsonb; v_new_an jsonb; v_bd public.cash_docs%rowtype; l public.cash_doc_lines%rowtype;
begin
  select * into v_f from public.cash_doc_fixes f where f.id = p_fix_id;
  if not found or v_f.status <> 'approved' or v_f."actDay" is null or v_f."actDay" < app.fin_gl_start() then return null; end if;
  if exists (select 1 from public.gl_entries e where e."sourceType" = 'cash_fix' and e."sourceId" = v_f.id and e."sourceKind" = 'post' and e."sourceVer" = 1) then
    return (select jsonb_build_object('ok', true, 'duplicate', true, 'id', e.id, 'year', e.year, 'no', e.no, 'day', e.day, 'period', e.period)
              from public.gl_entries e where e."sourceType" = 'cash_fix' and e."sourceId" = v_f.id and e."sourceKind" = 'post' and e."sourceVer" = 1);
  end if;
  select * into v_doc from public.cash_docs c where c.id = v_f."docId";
  -- sinov kassasi hujjatining QT si ham bosh kitobga yozilmaydi (audit 2026-12-15, GL-1)
  if v_doc.op = 'nc_opening' or coalesce((select k."isTest" from public.cash_desks k where k.id = v_doc.desk), false) then return null; end if;
  -- hujjat yozuvi hali yo'q bo'lsa (boshlanishdan keyingi hujjat) — avval u
  if app.fin_gl_doc_in(v_doc) then perform app.fin_gl_doc_post(v_doc.id); end if;
  for b in select x from jsonb_array_elements(coalesce(v_f.before -> 'lines', '[]'::jsonb)) x loop
    select x into a from jsonb_array_elements(coalesce(v_f.after -> 'lines', '[]'::jsonb)) x where x ->> 'lineNo' = b ->> 'lineNo';
    if a is null then continue; end if;
    select * into l from public.cash_doc_lines x where x."docId" = v_doc.id and x."lineNo" = (b ->> 'lineNo')::int;
    -- eski / yangi tomon bilan tahlil (qator tahlili o'sha, tomon «before» / «after» dan)
    v_bd := v_doc; v_bd."partyType" := v_f.before ->> 'partyType'; v_bd."partyId" := v_f.before ->> 'partyId'; v_bd."partyName" := coalesce(v_f.before ->> 'partyName', '');
    v_old_an := app.fin_gl_doc_an(v_bd, l, b ->> 'debit');
    v_bd := v_doc; v_bd."partyType" := v_f.after ->> 'partyType'; v_bd."partyId" := v_f.after ->> 'partyId'; v_bd."partyName" := coalesce(v_f.after ->> 'partyName', '');
    v_new_an := app.fin_gl_doc_an(v_bd, l, a ->> 'debit');
    if (a ->> 'debit') is distinct from (b ->> 'debit') or (a ->> 'articleId') is distinct from (b ->> 'articleId') or v_new_an is distinct from v_old_an then
      v_lines := v_lines
        || jsonb_build_object('account', a ->> 'debit', 'debit', (b ->> 'amount')::numeric, 'articleId', a ->> 'articleId', 'analytics', v_new_an,
                              'note', 'QT: ' || (b ->> 'lineNo') || '-qator')
        || jsonb_build_object('account', b ->> 'debit', 'credit', (b ->> 'amount')::numeric, 'articleId', b ->> 'articleId', 'analytics', v_old_an,
                              'note', 'QT: ' || (b ->> 'lineNo') || '-qator');
    end if;
    -- naqd tomoni (KO-2 «Xarajat»: Kt 5010): statiya o'zgarsa, pul qatori ham yangi statiyaga o'tadi — pul oqimi hisoboti (fin-gl-cf.sql)
    --   50xx qatorining statiyasi bo'yicha tasniflaydi: Dt 5010 [eski statiya] / Kt 5010 [yangi statiya], kassa qoldig'i o'zgarmaydi
    --   (audit 2026-12-15, GL-6). Boshlanishdan oldingi hujjatda — yo'q (asl chiqim bosh kitobda emas, boshlang'ich qoldiqda).
    if (a ->> 'articleId') is distinct from (b ->> 'articleId') and l.credit ~ '^5[0-7][0-9]{2}$' and app.fin_gl_doc_in(v_doc) then
      v_lines := v_lines
        || jsonb_build_object('account', l.credit, 'debit', (b ->> 'amount')::numeric, 'articleId', b ->> 'articleId',
                              'analytics', app.fin_gl_doc_an(v_doc, l, l.credit), 'note', 'QT: ' || (b ->> 'lineNo') || '-qator, naqd')
        || jsonb_build_object('account', l.credit, 'credit', (b ->> 'amount')::numeric, 'articleId', a ->> 'articleId',
                              'analytics', app.fin_gl_doc_an(v_doc, l, l.credit), 'note', 'QT: ' || (b ->> 'lineNo') || '-qator, naqd');
    end if;
  end loop;
  if jsonb_array_length(v_lines) = 0 then return null; end if;   -- faqat asos o'zgargan
  return app.fin_gl_insert('auto', v_f."actDay",
                           left('Qayta tasnif QT-' || v_f.no || '/' || v_f.year || ' (' || to_char(v_f."actDay", 'DD.MM.YYYY') || '), '
                                || app.fin_gl_doc_label(v_doc) || ': ' || btrim(v_f.reason), 500),
                           v_lines, jsonb_build_object('type', 'cash_fix', 'id', v_f.id, 'kind', 'post', 'ver', 1), null, v_f."decidedBy");
end $$;
revoke all on function app.fin_gl_fix_post(text) from public, anon, authenticated;

-- ---------- Bekor qilingan hujjat → storno ----------
--   p_day — boshlanishdan oldingi hujjat uchun teskari yozuv sanasi (bekor qilingan kun; jonli holatda — bugun).
create or replace function app.fin_gl_doc_void(p_doc_id text, p_day date default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_doc public.cash_docs%rowtype; v_e public.gl_entries%rowtype; v_reason text; v_res jsonb; v_day date; v_lines jsonb;
  v_src jsonb; v_n int := 0;
begin
  select * into v_doc from public.cash_docs c where c.id = p_doc_id;
  if not found or v_doc.status <> 'void' or v_doc.op = 'nc_opening' or v_doc."businessDay" is null then return null; end if;
  -- sinov kassasi hujjati — bosh kitobga tegmaydi (boshlanishdan oldingisi ham; audit 2026-12-15, GL-1)
  if coalesce((select k."isTest" from public.cash_desks k where k.id = v_doc.desk), false) then return null; end if;
  v_reason := 'hujjat bekor qilindi — ' || left(coalesce(nullif(btrim(v_doc."voidReason"), ''), 'sabab ko''rsatilmagan'), 250);
  v_src := jsonb_build_object('type', 'cash_doc', 'id', v_doc.id, 'kind', 'void', 'ver', 1);
  if exists (select 1 from public.gl_entries e where e."sourceType" = 'cash_doc' and e."sourceId" = v_doc.id and e."sourceKind" = 'void') then
    return jsonb_build_object('ok', true, 'duplicate', true);
  end if;
  -- QT yozuvlari — oxirgisidan
  for v_e in select e.* from public.gl_entries e join public.cash_doc_fixes f on f.id = e."sourceId"
              where e."sourceType" = 'cash_fix' and e."sourceKind" = 'post' and f."docId" = v_doc.id
                and not exists (select 1 from public.gl_entries r where r."reversalOf" = e.id)
              order by e.day desc, e.year desc, e.no desc loop
    perform app.fin_gl_reverse(v_e.id, null, v_reason, v_doc."voidedBy",
                               jsonb_build_object('type', 'cash_fix', 'id', v_e."sourceId", 'kind', 'void', 'ver', 1));
  end loop;
  if app.fin_gl_doc_in(v_doc) then
    perform app.fin_gl_doc_post(v_doc.id);   -- yozuvi yo'q bo'lsa (masalan, orqaga o'tkazish xatosi) — avval yoziladi
    select * into v_e from public.gl_entries e
     where e."sourceType" = 'cash_doc' and e."sourceId" = v_doc.id and e."sourceKind" = 'post' and e."sourceVer" = 1;
    if exists (select 1 from public.gl_entries r where r."reversalOf" = v_e.id) then
      return jsonb_build_object('ok', true, 'duplicate', true, 'id', (select r.id from public.gl_entries r where r."reversalOf" = v_e.id));
    end if;
    return app.fin_gl_reverse(v_e.id, null, v_reason, v_doc."voidedBy", v_src);
  end if;
  -- boshlanishdan oldingi hujjat: bekor qilingan kun boshlanishdan keyin bo'lsa — teskari yozuv
  v_day := coalesce(p_day, app.fin_today());
  if v_day < app.fin_gl_start() then return null; end if;
  -- Audit 2026-12-15 (GL-7): boshlang'ich qoldiq (F4.4) kassa va o'quvchi qoldiqlarini TASDIQLASH paytidagi holatdan oladi (tasdiqda tizim
  --   qismi qayta hisoblanib solishtiriladi): hujjat undan oldin bekor qilingan bo'lsa (masalan, 30-dekabr kuni 2-yanvarda yopilgunicha) —
  --   qoldiqda u allaqachon yo'q, teskari yozuv uni ikkinchi marta qaytarardi. Teskari yozuv faqat hujjat tasdiqlangan boshlang'ich
  --   qoldiqqa kirib, keyin bekor qilinganda. (gl_openings — fin-gl-opening.sql, zanjirda keyin; deploy orqaga o'tkazishi undan oldin.)
  if to_regclass('public.gl_openings') is null then return null; end if;
  if not exists (select 1 from public.gl_openings o
                  where o."glStart" = app.fin_gl_start() and o.status = 'approved' and o."approvedAt" < coalesce(v_doc."voidedAt", now())) then
    return null;
  end if;
  -- QT bilan amaldagi holat (oxirgi tasdiqlangan «after»): bosh kitobdagi qoldiq shu holatda
  select jsonb_agg(z order by n, side) into v_lines from (
    select l."lineNo" n, 1 side, jsonb_build_object('account', l.credit, 'debit', l.amount, 'articleId', coalesce(q.aid, l."articleId"),
                                                    'analytics', app.fin_gl_doc_an(v_doc, l, l.credit), 'note', 'Bekor: ' || l."lineNo" || '-qator') z
      from public.cash_doc_lines l
      left join lateral (select x ->> 'articleId' aid, x ->> 'debit' acc from public.cash_doc_fixes f, jsonb_array_elements(f.after -> 'lines') x
                          where f."docId" = v_doc.id and f.status = 'approved' and (x ->> 'lineNo')::int = l."lineNo"
                          order by f.year desc, f.no desc limit 1) q on true
     where l."docId" = v_doc.id
    union all
    select l."lineNo", 2, jsonb_build_object('account', coalesce(q.acc, l.debit), 'credit', l.amount, 'articleId', coalesce(q.aid, l."articleId"),
                                             'analytics', app.fin_gl_doc_an(v_doc, l, coalesce(q.acc, l.debit)), 'note', 'Bekor: ' || l."lineNo" || '-qator')
      from public.cash_doc_lines l
      left join lateral (select x ->> 'articleId' aid, x ->> 'debit' acc from public.cash_doc_fixes f, jsonb_array_elements(f.after -> 'lines') x
                          where f."docId" = v_doc.id and f.status = 'approved' and (x ->> 'lineNo')::int = l."lineNo"
                          order by f.year desc, f.no desc limit 1) q on true
     where l."docId" = v_doc.id) t;
  if v_lines is null then return null; end if;
  return app.fin_gl_insert('auto', v_day, left('Bekor qilingan ' || app.fin_gl_doc_label(v_doc) || ': ' || v_reason, 500),
                           v_lines, v_src, null, v_doc."voidedBy");
end $$;
revoke all on function app.fin_gl_doc_void(text, date) from public, anon, authenticated;

-- ---------- Triggerlar (hamma o'tkazish / bekor qilish yo'llari: KO-1, KO-2, dalolatnoma, avans hisoboti, kun qayta ochish …) ----------
create or replace function app.fin_gl_doc_trg() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if new.status = 'posted' and old.status is distinct from 'posted' then
    perform app.fin_gl_doc_post(new.id);
  elsif new.status = 'void' and old.status = 'posted' then
    perform app.fin_gl_doc_void(new.id, null);
  end if;
  return null;
end $$;
revoke all on function app.fin_gl_doc_trg() from public, anon, authenticated;
drop trigger if exists trg_fin_gl_doc on public.cash_docs;
-- WHEN shartisiz (kassa-checks barmoq izi trigger shartini OLD / NEW bilan o'qiy olmaydi) — shart funksiya ichida
create trigger trg_fin_gl_doc after update of status on public.cash_docs
  for each row execute function app.fin_gl_doc_trg();

create or replace function app.fin_gl_fix_trg() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' then
    perform app.fin_gl_fix_post(new.id);
  end if;
  return null;
end $$;
revoke all on function app.fin_gl_fix_trg() from public, anon, authenticated;
drop trigger if exists trg_fin_gl_fix on public.cash_doc_fixes;
create trigger trg_fin_gl_fix after update of status on public.cash_doc_fixes
  for each row execute function app.fin_gl_fix_trg();

-- ---------- Orqaga o'tkazish ----------
--   Hodisalar xronologik: hujjat o'tkazildi (kassa kuni), QT tasdiqlandi (dalolatnoma sanasi), hujjat bekor qilindi (bekor qilingan kun).
--   Natija: {posted, voided, fixes, duplicates, failed: [{event, id, error, hint}]} (failed — 50 tagacha; failedCount — hammasi).
create or replace function app.fin_gl_backpost() returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_start date := app.fin_gl_start(); v_today date := app.fin_today(); r record; v_res jsonb;
  v_posted int := 0; v_voided int := 0; v_fixes int := 0; v_dup int := 0; v_failed jsonb := '[]'::jsonb; v_nf int := 0;
  v_msg text; v_hint text;
begin
  for r in
    select * from (
      select 'post'::text ev, c.id, c."businessDay" d, c."postedAt" ts from public.cash_docs c
       where c.status in ('posted', 'void') and c.op is distinct from 'nc_opening' and c."businessDay" between v_start and v_today
      union all
      select 'fix', f.id, f."actDay", f."decidedAt" from public.cash_doc_fixes f
       where f.status = 'approved' and f."actDay" between v_start and v_today
      union all
      select 'void', c.id, (c."voidedAt" at time zone 'Asia/Tashkent')::date, c."voidedAt" from public.cash_docs c
       where c.status = 'void' and c.op is distinct from 'nc_opening' and c."voidedAt" is not null
         and (c."businessDay" >= v_start or (c."voidedAt" at time zone 'Asia/Tashkent')::date between v_start and v_today)
    ) e order by e.d, e.ts nulls last, case e.ev when 'post' then 1 when 'fix' then 2 else 3 end, e.id
  loop
    begin
      v_res := case r.ev when 'post' then app.fin_gl_doc_post(r.id)
                         when 'fix' then app.fin_gl_fix_post(r.id)
                         else app.fin_gl_doc_void(r.id, least(greatest(r.d, v_start), v_today)) end;
      if v_res is null then null;
      elsif coalesce((v_res ->> 'duplicate')::boolean, false) then v_dup := v_dup + 1;
      elsif r.ev = 'post' then v_posted := v_posted + 1;
      elsif r.ev = 'fix' then v_fixes := v_fixes + 1;
      else v_voided := v_voided + 1;
      end if;
    exception when others then
      get stacked diagnostics v_msg = message_text, v_hint = pg_exception_hint;
      v_nf := v_nf + 1;
      if v_nf <= 50 then
        v_failed := v_failed || jsonb_build_object('event', r.ev, 'id', r.id, 'error', left(v_msg, 300), 'hint', v_hint);
      end if;
    end;
  end loop;
  return jsonb_build_object('start', v_start, 'posted', v_posted, 'voided', v_voided, 'fixes', v_fixes, 'duplicates', v_dup,
                            'failedCount', v_nf, 'failed', v_failed);
end $$;
revoke all on function app.fin_gl_backpost() from public, anon, authenticated;

-- Direktor: orqaga o'tkazishni qayta ishga tushirish (masalan, xato tuzatilgandan keyin). Takror ishga tushirish xavfsiz.
create or replace function public.fin_gl_backpost() returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin() then
    raise exception 'Faqat Direktor' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  return app.fin_gl_backpost();
end $$;
revoke all on function public.fin_gl_backpost() from public, anon;
grant execute on function public.fin_gl_backpost() to authenticated;

-- Bosh kitobga yozilmagan hujjatlar (nazorat): boshlanishdan beri o'tkazilgan, lekin yozuvi yo'q hujjatlar soni va birinchi 20 tasi.
--   Sinov kassasi hujjatlari sanalmaydi — ular bosh kitobga yozilmaydi (audit 2026-12-15, GL-1).
create or replace function public.fin_gl_doc_gaps() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_start date := app.fin_gl_start();
begin
  if not app.fin_gl_reader() then
    raise exception 'Bosh kitobni ko''rish huquqi yo''q' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  return (
    with g as (
      select c.id, c.form, c.series, c.no, c.year, c."businessDay", c.amount from public.cash_docs c
       where c.status in ('posted', 'void') and c.op is distinct from 'nc_opening' and c."businessDay" >= v_start
         and not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest")
         and not exists (select 1 from public.gl_entries e where e."sourceType" = 'cash_doc' and e."sourceId" = c.id and e."sourceKind" = 'post'))
    select jsonb_build_object('start', v_start, 'count', (select count(*) from g),
             'docs', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'series', x.series, 'no', x.no, 'year', x.year,
                                                                   'day', x."businessDay", 'amount', x.amount) order by x."businessDay", x.id)
                                 from (select * from g order by "businessDay", id limit 20) x), '[]'::jsonb)));
end $$;
revoke all on function public.fin_gl_doc_gaps() from public, anon;
grant execute on function public.fin_gl_doc_gaps() to authenticated;

-- Deploy: boshlanishdan beri yozilmagan hodisalar (takror — yangi yozuvsiz). Boshlanish sanasi kelmagan bo'lsa — hech narsa.
do $iqror_bp$
declare v jsonb;
begin
  v := app.fin_gl_backpost();
  if (v ->> 'failedCount')::int > 0 then
    raise warning 'F4.2: bosh kitobga yozilmagan hodisalar: % (public.fin_gl_doc_gaps)', v ->> 'failedCount';
  end if;
end $iqror_bp$;
