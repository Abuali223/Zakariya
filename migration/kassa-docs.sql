\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: kassa-docs.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- kassa-docs.sql — MOLIYA ISH REJASI, 1a-BOSQICH (F1.3, F1.4, F1.10): KASSA HUJJATLARI FUNKSIYALARI.
--   Ichki yadro (mijoz chaqira olmaydi):
--     app.kassa_party(...)        — tomonni (o'quvchi / xodim / kontragent / bank / ta'sischi / boshqa) tekshiradi, nomini oladi;
--     app.kassa_doc_build(...)    — operatsiya qoidasi bo'yicha hujjat va Dt/Kt qatorlarini yaratadi (so'rov holatida, raqamsiz);
--     app.kassa_resolve_day(...)  — hujjat qaysi kassa kuniga yozilishini aniqlaydi (kerak bo'lsa kunni ochadi);
--     app.kassa_doc_post(...)     — kassa qulfi ostida o'tkazadi: kun, qoldiq (manfiy bo'lmasin), OXIRIDA raqam.
--   Mijoz funksiyalari (har birida aniq rol tekshiruvi):
--     kassa_receipt(p)            — KO-1 kirim orderi (kassir; Direktor ruxsati kerak bo'lgan operatsiya — avval so'rov);
--     kassa_payout_request(p)     — KO-2 chiqim so'rovi (raqamsiz); to'lovdan OLDIN 2-ro'yxat tasdig'i, katta summada Direktor ham;
--     kassa_doc_approve / kassa_doc_reject / kassa_doc_cancel — tasdiqlash (≠ so'rovchi), rad etish, so'rovni bekor qilish;
--     kassa_doc_pay(id)           — tasdiqlangan hujjat bo'yicha pulni berish / qabul qilish (o'tkazish, raqam);
--     kassa_doc_void(id, sabab)   — shu kunning o'zida bekor qilish (raqam saqlanadi).
--   Xato javoblarida HINT — dastur uchun qisqa kod ('kassa:prev_open', 'kassa:negative' …), MESSAGE — foydalanuvchiga matn.
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2).
-- =====================================================================

-- ---------- Tomon (kimdan / kimga) ----------
create or replace function app.kassa_party(p_type text, p_id text, p_name text, out o_id text, out o_name text)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_coll text; v_row text; v_kind text; v_active boolean;
begin
  p_id := nullif(btrim(coalesce(p_id, '')), '');
  p_name := left(btrim(coalesce(p_name, '')), 200);
  if p_type = 'student' then
    select coalesce(nullif(s."studentId", ''), s.id), s.name into o_id, o_name
      from public.students s where s.id = p_id or s."studentId" = p_id order by (s.id = p_id) desc limit 1;
    if o_id is null then raise exception 'O''quvchi topilmadi' using errcode = '22023', hint = 'kassa:party'; end if;
    -- to'lovchi (ota-ona) ismi berilgan bo'lsa — hujjatda o'sha, o'quvchi kaliti analitikada qoladi
    o_name := coalesce(nullif(p_name, ''), o_name, '');
  elsif p_type = 'employee' then
    v_coll := split_part(coalesce(p_id, ''), ':', 1);
    v_row := substr(coalesce(p_id, ''), length(v_coll) + 2);
    if v_coll not in ('teachers', 'staff') or v_row = '' then
      raise exception 'Xodim tanlanmagan' using errcode = '22023', hint = 'kassa:party';
    end if;
    if v_coll = 'teachers' then select t.name into o_name from public.teachers t where t.id = v_row;
    else select s.name into o_name from public.staff s where s.id = v_row; end if;
    if not found then raise exception 'Xodim topilmadi' using errcode = '22023', hint = 'kassa:party'; end if;
    o_id := v_coll || ':' || v_row; o_name := coalesce(o_name, '');
  elsif p_type in ('counterparty', 'bank', 'founder') then
    select c.id, c.name, c.kind, c.active into o_id, o_name, v_kind, v_active from public.fin_counterparties c where c.id = p_id;
    if o_id is null then raise exception 'Kontragent topilmadi' using errcode = '22023', hint = 'kassa:party'; end if;
    if not v_active then raise exception 'Kontragent faol emas' using errcode = '22023', hint = 'kassa:party'; end if;
    if (p_type = 'bank' and v_kind <> 'bank') or (p_type = 'founder' and v_kind <> 'founder')
       or (p_type = 'counterparty' and v_kind in ('bank', 'founder')) then
      raise exception 'Kontragent turi bu operatsiyaga mos emas' using errcode = '22023', hint = 'kassa:party';
    end if;
  elsif p_type = 'other' then
    if length(p_name) < 3 then raise exception 'Kimdan / kimga — to''liq yozing' using errcode = '22023', hint = 'kassa:party'; end if;
    o_id := null; o_name := p_name;
  else
    raise exception 'Tomon turi noto''g''ri' using errcode = '22023', hint = 'kassa:party';
  end if;
end $$;
revoke all on function app.kassa_party(text, text, text) from public, anon, authenticated;

-- Ishdan ketgan xodim (g9, ko'rik bo'shlig'i): kartasi «Ishdan chiqqan» ("payStatus" = 'chiqdi') va ketish sanasi ("stopFrom") o'tgan
--   yoki yozilmagan — ketish kunining o'zi hali ish kuni (public-close.sql dagi qoida bilan bir xil). Bunday xodimga YANGI ish haqi
--   avansi va hisobdorga avans berilmaydi (kassa:emp_left: so'rovda ham, pul berishda ham); yakuniy hisob-kitob — naqd maosh, xodim
--   qaytargan pul, hisobdordan qaytim, kamomadni qoplash, avans hisoboti — avvalgidek. Ro'yxatlarda (kassa_people) «(ketgan)» belgisi.
--   p_ref — 'teachers:<id>' / 'staff:<id>'.
create or replace function app.kassa_emp_left(p_ref text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select coalesce(x.st, '') = 'chiqdi'
                          and not (left(coalesce(x.sf, ''), 10) ~ '^\d{4}-\d{2}-\d{2}$' and left(x.sf, 10) >= to_char(app.fin_today(), 'YYYY-MM-DD'))
                     from (select t."payStatus" as st, t."stopFrom" as sf from public.teachers t
                            where left(coalesce(p_ref, ''), 9) = 'teachers:' and t.id = substr(p_ref, 10)
                           union all
                           select s."payStatus", s."stopFrom" from public.staff s
                            where left(coalesce(p_ref, ''), 6) = 'staff:' and s.id = substr(p_ref, 7)) x
                    limit 1), false)
$$;
revoke all on function app.kassa_emp_left(text) from public, anon, authenticated;

-- JSON'dan mantiqiy qiymatni xavfsiz o'qish (noto'g'ri matn — false).
create or replace function app.kassa_bool(p jsonb, p_key text) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select lower(coalesce(p ->> p_key, '')) in ('true', 't', '1', 'yes')
$$;
revoke all on function app.kassa_bool(jsonb, text) from public, anon, authenticated;

-- JSON'dan pul summasini xavfsiz o'qish (NaN / Infinity / matn / 2 xonadan ortiq tiyin — rad).
create or replace function app.kassa_amount(p_val jsonb, p_what text) returns numeric
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare v numeric;
begin
  if p_val is null or jsonb_typeof(p_val) not in ('number', 'string') then
    raise exception '%: summa kiritilmagan', p_what using errcode = '22023', hint = 'kassa:amount';
  end if;
  begin v := (p_val #>> '{}')::numeric;
  exception when others then raise exception '%: summa noto''g''ri', p_what using errcode = '22023', hint = 'kassa:amount'; end;
  if v is null or v = 'NaN'::numeric or not (v > 0 and v < 1e12) or v <> round(v, 2) then
    raise exception '%: summa noto''g''ri (musbat, tiyin 2 xonagacha)', p_what using errcode = '22023', hint = 'kassa:amount';
  end if;
  return v;
end $$;
revoke all on function app.kassa_amount(jsonb, text) from public, anon, authenticated;

-- ---------- Naqd pul qadami (reliz 71; egasi, 2026-12-26: «eng kichik muomaladagi summa 500 so'm — shunda xatolar kamayadi») ----------
--   Kassadagi jismoniy naqd pul (olingan, berilgan, sanalgan) 500 so'mga karrali: 12 345 003 so'm kabi summa qo'lda bo'lmaydi — hujjatga
--   yozilsa, haqiqiy pul bilan farq qoladi. Qadam — fin_org.extra.cashStep (kalit yo'q — 500; 0 — tekshirilmaydi; «⚙ Sozlamalar»).
--   Qo'llanadi: kassa kirimi va chiqimi so'rovi (hujjat jami; qatorlar emas), naqd o'quv to'lovi, naqd maosh, naqd qaytarish, sanalgan
--   pul (kunni yopish, smena topshirish, boshlang'ich qoldiq). Qo'llanmaydi: naqdsiz (karta, bank, terminal, onlayn), dalolatnomalar
--   (o'zaro hisob, avans hisoboti), tizim yozadigan sanash farqi, eski sanali tushum, tasdiqlangan (yozib bo'lingan) so'rovlar, qayta yuborish.
create or replace function app.kassa_step() returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select case when jsonb_typeof(o.extra -> 'cashStep') = 'number' and (o.extra ->> 'cashStep')::numeric between 0 and 10000
                               then (o.extra ->> 'cashStep')::numeric end
                     from public.fin_org o where o.id = 'main'), 500)
$$;
revoke all on function app.kassa_step() from public, anon, authenticated;

-- Naqd summa qadamga karrali bo'lmasa — rad: xabarda eng yaqin ikki summa. p_tail — xabar oxiri (ixtiyoriy).
create or replace function app.kassa_step_check(p_amount numeric, p_what text, p_tail text default '') returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_step numeric := app.kassa_step(); v_lo numeric; v_f text := 'FM999,999,999,999,990.99';
begin
  if v_step <= 0 or p_amount is null or p_amount <= 0 or mod(p_amount, v_step) = 0 then return; end if;
  v_lo := p_amount - mod(p_amount, v_step);
  raise exception '%: naqd summa % so''mga karrali bo''lishi kerak. % so''m emas, % so''m yozing%', p_what, trim_scale(v_step),
    rtrim(replace(to_char(p_amount, v_f), ',', ' '), '.'),
    case when v_lo > 0 then rtrim(replace(to_char(v_lo, v_f), ',', ' '), '.') || ' yoki ' else '' end || rtrim(replace(to_char(v_lo + v_step, v_f), ',', ' '), '.'),
    coalesce(p_tail, '') using errcode = '22023', hint = 'kassa:step';
end $$;
revoke all on function app.kassa_step_check(numeric, text, text) from public, anon, authenticated;

-- Direktor qarori kutilayotgan kamomadlar (davr — ixtiyoriy). Bir qadamdan kichik kamomad (masalan 3 so'm) — qo'lda bo'lmaydigan pul: hujjati
--   yoziladi va ro'yxatda qoladi, lekin ogohlantirish emas (small, smallSum). Kichiklari yig'ilib qadamga yetsa — ular ham ogohlantirishga qaytadi:
--   haqiqiy kamomad mayda bo'laklarda yashirinmaydi. n, sum — e'tibor talab qiladiganlari.
create or replace function app.kassa_undecided(p_desk text, p_from date default null, p_to date default null) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object('n', case when x.hide then x.n - x.sn else x.n end, 'sum', case when x.hide then x.s - x.ss else x.s end,
                            'small', case when x.hide then x.sn else 0 end, 'smallSum', case when x.hide then x.ss else 0 end)
    from (select count(c.id) as n, coalesce(sum(c.amount), 0) as s, count(*) filter (where c.amount < t.step) as sn,
                 coalesce(sum(c.amount) filter (where c.amount < t.step), 0) as ss,
                 coalesce(sum(c.amount) filter (where c.amount < t.step), 0) < max(t.step) as hide
            from (select app.kassa_step() as step) t
            left join public.cash_docs c on c.desk = p_desk and c.op = 'out_shortage' and c.status = 'posted' and c.decision is null
                                            and (p_from is null or c."businessDay" >= p_from) and (p_to is null or c."businessDay" <= p_to)) x
$$;
revoke all on function app.kassa_undecided(text, date, date) from public, anon, authenticated;

-- ---------- Hujjatni yaratish (so'rov holatida, raqamsiz) ----------
--   p: desk, op, amount, partyType, partyId, partyName, basis, attachment, note, noBasis, fiscalNo, fiscalExempt, clientRef,
--      capturedAt, articleId | lines:[{articleId, amount, note}],
--      month ('YYYY-MM' — «Xodim qaytargan pul»da majburiy: qaysi oy avansi / maoshi; hujjat suratiga yoziladi, kassa-links.sql
--      app.kassa_link_paid shu oy bo'yicha avans / maosh yozuvini yozadi)
--   p_internal (faqat tizim funksiyalari): systemOnly / manual=false operatsiyalar, qatorlarda aniq debit/credit/analytics,
--      sourceTable/sourceId/sourceSnapshot, isSystem, tasdiq talablari (needsList2/needsDirector), so'rov izi (reqHash) berilishi mumkin.
--   Bir xil clientRef qayta kelsa — mavjud hujjat qaytadi (o_dup = true); mazmuni boshqa bo'lsa — xato (kassa:ref_mismatch). state-9: mijoz
--      hujjatida mazmun — operatsiya, kassa, summa, tomon (turi, kaliti, nomi), statiya / qatorlar, asos, ilova, izoh, asossiz belgisi, fiskal
--      chek (va istisno), oy: kanonik izi (md5) hujjatda ("reqHash") saqlanadi va qayta kelganda solishtiriladi (javob yo'qolgach tomon yoki
--      fiskal chek tuzatilib qayta yuborilsa eski hujjat jim qaytmasin).
--   Fiskal chek (CT-21): operatsiya qoidasida majburiy ("fiscalRequired") yoki tomon turi bo'yicha ("fiscalParties": «Boshqa kirim» —
--      o'quvchi / boshqa shaxs, ya'ni aholidan; kontragent va xodimdan — yo'q; g8) — raqam yoki Direktor istisnosi.
--   Yuridik shaxsga naqd xarajat ("orgCash", F1.27): kontragent yuridik shaxs hisoblansa (app.kassa_is_org) yoki tomon «Boshqa» (erkin yozilgan
--      nom) va xarajat asos hujjati bilan (hisob-faktura, shartnoma — yuridik shaxsnikidek; g8, g5 qoldig'i). Asossiz «Boshqa» xarid (≤ L1) — yo'q.
create or replace function app.kassa_doc_build(p jsonb, p_form text, p_uid text, p_internal boolean default false,
                                               out o_id text, out o_dup boolean)
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_ref text; v_op text; v_desk text; v_amount numeric; v_rule public.fin_op_rules%rowtype; v_ex public.cash_docs%rowtype;
  v_org public.fin_org%rowtype; v_ptype text; v_pid text; v_pname text;
  v_basis text; v_note text; v_attach text; v_nobasis boolean; v_fiscal text; v_fexempt boolean := false;
  v_lines jsonb; v_line jsonb; v_i int := 0; v_n int; v_lamt numeric; v_art public.fin_articles%rowtype; v_aid text;
  v_debit text; v_credit text; v_counter text; v_sum_cash numeric := 0; v_sum_all numeric := 0; v_lnote text;
  v_need2 boolean; v_needd boolean; v_cap timestamptz; v_rows jsonb := '[]'::jsonb; v_is_cash boolean; v_orgcash boolean := false;
  v_month text; v_hash text; v_purpose text; v_due numeric; v_late date; v_whole numeric;
begin
  o_dup := false;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Hujjat ma''lumoti yuborilmagan' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  v_ref := btrim(coalesce(p ->> 'clientRef', ''));
  if v_ref !~ '^[A-Za-z0-9_.:-]{6,80}$' then
    raise exception 'Hujjat kaliti (clientRef) noto''g''ri' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  -- Tizim hujjatlari kalitlari (sanash farqi, boshlang'ich qoldiq, kamomad qarori, o'quv to'lovi / maosh / avans / qaytarish
  --   orderlari, o'zaro hisob dalolatnomasi, avans hisoboti) mijozga band qilib qo'yilmaydi.
  if not p_internal and v_ref ~* '^(sys|opening_|shdec_|pay_|sal_|adv_|ref_|ofs_|avh_)' then
    raise exception 'Hujjat kaliti (clientRef) noto''g''ri' using errcode = '22023', hint = 'kassa:bad_input';
  end if;
  v_op := btrim(coalesce(p ->> 'op', ''));
  v_desk := coalesce(nullif(btrim(coalesce(p ->> 'desk', '')), ''), 'main');
  v_amount := app.kassa_amount(p -> 'amount', 'Hujjat');
  -- Xodim qaytargan pul: qaysi oy avansi / maoshi qaytgani — avans yoki maosh yozuvi shu oyga yoziladi (acc-1)
  if v_op = 'in_staff_return' and not p_internal then
    v_month := btrim(coalesce(p ->> 'month', ''));
    if v_month !~ '^\d{4}-(0[1-9]|1[0-2])$' then
      raise exception 'Qaysi oy avansi / maoshi qaytarilayotgani tanlanmagan' using errcode = '22023', hint = 'kassa:month';
    end if;
  end if;

  -- state-9: so'rov mazmunining kanonik izi (yuqoridagi izoh); qiymatlar hujjatga yoziladigandek me'yorlanadi (btrim, uzunlik, summa
  --   ko'rinishi — trim_scale), shuning uchun bir xil mazmun doim bir xil iz beradi. Tizim funksiyalari izni o'zi beradi (yoki bermaydi).
  v_hash := case when p_internal then nullif(btrim(coalesce(p ->> 'reqHash', '')), '') else md5((jsonb_build_object(
      'op', v_op, 'desk', v_desk, 'form', p_form, 'amount', trim_scale(v_amount), 'month', v_month,
      'partyType', nullif(btrim(coalesce(p ->> 'partyType', '')), ''), 'partyId', nullif(btrim(coalesce(p ->> 'partyId', '')), ''),
      'partyName', left(btrim(coalesce(p ->> 'partyName', '')), 200), 'basis', left(btrim(coalesce(p ->> 'basis', '')), 500),
      'attachment', left(btrim(coalesce(p ->> 'attachment', '')), 500), 'note', left(btrim(coalesce(p ->> 'note', '')), 500),
      'noBasis', app.kassa_bool(p, 'noBasis'), 'fiscalNo', nullif(left(btrim(coalesce(p ->> 'fiscalNo', '')), 40), ''),
      'fiscalExempt', app.kassa_bool(p, 'fiscalExempt'),
      'lines', (select jsonb_agg(jsonb_build_object('articleId', nullif(btrim(coalesce(x ->> 'articleId', '')), ''),
                                                    'amount', trim_scale(app.kassa_num(x, 'amount')), 'note', left(btrim(coalesce(x ->> 'note', '')), 300)) order by o)
                  from jsonb_array_elements(case when jsonb_typeof(p -> 'lines') = 'array' and jsonb_array_length(p -> 'lines') > 0 then p -> 'lines'
                                                 else jsonb_build_array(jsonb_build_object('articleId', p ->> 'articleId', 'amount', v_amount)) end)
                       with ordinality t(x, o)))
      || case when v_op = 'out_accountable' and nullif(btrim(coalesce(p ->> 'purposeArticle', '')), '') is not null
              then jsonb_build_object('purposeArticle', btrim(p ->> 'purposeArticle')) else '{}'::jsonb end)::text) end;

  perform pg_advisory_xact_lock(hashtext('iqror_doc:' || v_ref));   -- L0: bir xil kalit bilan parallel yuborish navbatga turadi
  select * into v_ex from public.cash_docs c where c."clientRef" = v_ref;
  if found then
    if v_ex.op <> v_op or v_ex.amount <> v_amount or v_ex.desk <> v_desk or v_ex.form <> p_form
       or (v_month is not null and (v_ex."sourceSnapshot" ->> 'month') is distinct from v_month)
       or (v_ex."reqHash" is not null and v_hash is not null and v_ex."reqHash" <> v_hash) then
      raise exception 'Bu oynadan avval boshqa ma''lumot bilan hujjat yozilgan (javob yo''qolgan bo''lishi mumkin) — ro''yxatdagi hujjatni tekshiring; kerak bo''lsa uni bekor qilib, yangi oynada qayta kiriting'
        using errcode = '22023', hint = 'kassa:ref_mismatch';
    end if;
    o_id := v_ex.id; o_dup := true; return;
  end if;

  select * into v_rule from public.fin_op_rules r where r.op = v_op and r.active;
  if not found or v_rule.form <> p_form then
    raise exception 'Kassa operatsiyasi noto''g''ri' using errcode = '22023', hint = 'kassa:bad_op';
  end if;
  if not p_internal and (v_rule."systemOnly" or not v_rule.manual) then
    raise exception '«%» qo''lda kiritilmaydi — tegishli bo''limdan avtomatik yoziladi', v_rule."nameUz" using errcode = '42501', hint = 'kassa:not_manual';
  end if;
  if not exists (select 1 from public.cash_desks k where k.id = v_desk and k.active) then
    raise exception 'Kassa topilmadi' using errcode = '22023', hint = 'kassa:bad_desk';
  end if;
  select * into v_org from public.fin_org o where o.id = 'main';

  -- Tomon (CT-22): tur + kalit; erkin matn faqat «boshqa».
  v_ptype := nullif(btrim(coalesce(p ->> 'partyType', '')), '');
  if cardinality(v_rule."partyTypes") > 0 then
    if v_ptype is null or not (v_ptype = any (v_rule."partyTypes")) then
      raise exception 'Kimdan / kimga — tanlanmagan yoki bu operatsiyaga mos emas' using errcode = '22023', hint = 'kassa:party';
    end if;
    select k.o_id, k.o_name into v_pid, v_pname from app.kassa_party(v_ptype, p ->> 'partyId', p ->> 'partyName') k;
  elsif p_internal and v_ptype is not null then
    select k.o_id, k.o_name into v_pid, v_pname from app.kassa_party(v_ptype, p ->> 'partyId', p ->> 'partyName') k;
  else
    v_ptype := null; v_pid := null; v_pname := left(btrim(coalesce(p ->> 'partyName', '')), 200);
  end if;
  -- g9: ishdan ketgan xodimga yangi ish haqi avansi / hisobdorga avans yo'q (yakuniy hisob-kitob operatsiyalari — mumkin)
  if v_op in ('out_advance', 'out_accountable') and v_ptype = 'employee' and app.kassa_emp_left(v_pid) then
    raise exception '«%» ishdan ketgan: unga yangi % berilmaydi. Yakuniy hisob-kitob (naqd maosh, xodim qaytargan pul, hisobdordan qaytim, avans hisoboti) — mumkin',
      v_pname, case when v_op = 'out_advance' then 'ish haqi avansi' else 'hisobdorga avans' end using errcode = '22023', hint = 'kassa:emp_left';
  end if;

  -- F2.6: hisobdorga avansning taxminiy maqsadi (statiya; ixtiyoriy) — avans hisobotida qator statiyasi shundan taklif qilinadi
  v_purpose := case when v_op = 'out_accountable' and not p_internal then nullif(btrim(coalesce(p ->> 'purposeArticle', '')), '') end;
  if v_purpose is not null and not exists (select 1 from public.fin_articles a where a.id = v_purpose and app.kassa_adv_article(a)) then
    raise exception 'Avans maqsadi statiyasi noto''g''ri (avans hisobotida ishlatiladigan xarajat statiyasi tanlanadi)' using errcode = '22023', hint = 'kassa:article';
  end if;
  -- F2.6: ortiqcha sarfni qoplash — hisobdorga qarzimizdan (6970) oshmaydi (pul berishda hisobdor qulfi ostida yana tekshiriladi)
  if v_op = 'out_overspend' and not p_internal then
    v_due := app.kassa_acc_due(v_pid, v_desk);
    if v_due <= 0 then
      raise exception '«%» bo''yicha qoplanadigan ortiqcha sarf yo''q (avans hisobotida ortiqcha sarf tasdiqlanmagan yoki allaqachon berilgan)', v_pname
        using errcode = 'P0001', hint = 'kassa:due_none';
    end if;
    if v_amount > v_due then
      raise exception 'Summa (% so''m) hisobdorga qarzimizdan (ortiqcha sarf: % so''m) katta', trim_scale(v_amount), trim_scale(v_due)
        using errcode = 'P0001', hint = 'kassa:due_over';
    end if;
  end if;
  -- F2.6b (FD-14): muddati o'tgan yopilmagan avansi bor xodimga yangi avans — sozlamada bloklash yoqilgan bo'lsa rad (Direktor ham; pul
  --   berishda hisobdor qulfi ostida yana tekshiriladi). Muddat — app.kassa_adv_days (maktab ish kunlari), doira — sinov kassasisiz.
  if v_op = 'out_accountable' and not p_internal and v_ptype = 'employee' and app.kassa_adv_block() then
    v_late := app.kassa_acc_late(v_pid);
    if v_late is not null then
      raise exception '«%»da % dan beri hisobot qilinmagan avans bor (avans hisoboti muddati — % ish kuni): yangi avans avans hisoboti yoki qaytimdan keyin beriladi (bloklash — «⚙ Sozlamalar»)',
        v_pname, to_char(v_late, 'DD.MM.YYYY'), app.kassa_adv_days() using errcode = 'P0001', hint = 'kassa:adv_overdue';
    end if;
  end if;

  -- reliz 71: naqd summa 500 so'mga karrali (app.kassa_step). Istisno — xodim bilan hisobni TO'LIQ yopish: qoldiq karrali bo'lmasa (masalan
  --   avans hisobotidan keyin 12 345 so'm qolgan) aynan qoldiq summasi o'tadi — aks holda uni hech qachon yopib bo'lmasdi. Qayta yuborish
  --   yuqorida qaytgan; tasdiqlangan so'rovlar bu yerdan o'tmaydi (pul berish — kassa_doc_pay).
  if not p_internal and p_form in ('KO1', 'KO2') then
    if v_op = 'in_acc_return' then v_whole := app.kassa_acc_open(v_pid, v_desk);
    elsif v_op = 'in_damage_repay' then v_whole := app.kassa_damage_open(v_pid, v_desk);
    elsif v_op = 'out_overspend' then v_whole := v_due;
    elsif v_op = 'in_staff_return' and to_regprocedure('app.kassa_staff_left(text,text,text)') is not null then   -- kassa-links.sql
      execute 'select app.kassa_staff_left($1, $2, $3)' into v_whole using v_pid, v_month, p ->> 'articleId';
    end if;
    if v_whole is distinct from v_amount then perform app.kassa_step_check(v_amount, v_rule."nameUz"); end if;
  end if;

  v_basis := left(btrim(coalesce(p ->> 'basis', '')), 500);
  v_attach := left(btrim(coalesce(p ->> 'attachment', '')), 500);
  v_note := left(btrim(coalesce(p ->> 'note', '')), 500);
  v_nobasis := app.kassa_bool(p, 'noBasis');

  -- Qatorlar
  v_lines := p -> 'lines';
  if v_lines is null or jsonb_typeof(v_lines) <> 'array' or jsonb_array_length(v_lines) = 0 then
    v_lines := jsonb_build_array(jsonb_build_object('articleId', p ->> 'articleId', 'amount', v_amount));
  end if;
  v_n := jsonb_array_length(v_lines);
  if v_n > (case when p_internal then 80 else 20 end) then
    raise exception 'Bitta hujjatda 20 tadan ortiq qator bo''lmaydi' using errcode = '22023', hint = 'kassa:lines';
  end if;
  if v_n > 1 and not p_internal and v_op <> 'out_expense' then
    raise exception 'Bu operatsiyada bitta qator bo''ladi' using errcode = '22023', hint = 'kassa:lines';
  end if;
  for v_line in select x from jsonb_array_elements(v_lines) x loop
    v_i := v_i + 1;
    if jsonb_typeof(v_line) <> 'object' then raise exception 'Qator noto''g''ri' using errcode = '22023', hint = 'kassa:lines'; end if;
    v_lamt := app.kassa_amount(v_line -> 'amount', v_i || '-qator');
    v_lnote := left(btrim(coalesce(v_line ->> 'note', '')), 300);
    -- statiya
    v_aid := null; v_art := null;
    if v_rule."articleMode" = 'fixed' then
      v_aid := v_rule."articleId";
      if p_internal and nullif(v_line ->> 'articleId', '') is not null then v_aid := v_line ->> 'articleId'; end if;
    elsif v_rule."articleMode" = 'choose' then
      v_aid := nullif(btrim(coalesce(v_line ->> 'articleId', '')), '');
      if v_aid is null then raise exception 'Statiya tanlanmagan' using errcode = '22023', hint = 'kassa:article'; end if;
    end if;
    if v_aid is not null then
      select * into v_art from public.fin_articles a where a.id = v_aid and a.active;
      if not found then raise exception 'Statiya topilmadi yoki faol emas (%)', v_aid using errcode = '22023', hint = 'kassa:article'; end if;
      if v_rule."articleMode" = 'choose' and not p_internal then
        if cardinality(v_rule."allowedArticles") > 0 then
          if not (v_aid = any (v_rule."allowedArticles")) then
            raise exception '«%» statiyasi bu operatsiyada ishlatilmaydi', v_art."nameUz" using errcode = '22023', hint = 'kassa:article';
          end if;
        elsif not v_art."cashOutAllowed" then   -- CT-23: ish haqi, soliq, eskirish va h.k. kassa xarajati emas
          raise exception '«%» statiyasi bo''yicha kassadan to''g''ridan-to''g''ri xarajat qilinmaydi', v_art."nameUz" using errcode = '22023', hint = 'kassa:article';
        end if;
      end if;
      if v_art."needsNote" and length(v_lnote) < 3 and length(v_note) < 3 then
        raise exception '«%» statiyasi uchun izoh majburiy', v_art."nameUz" using errcode = '22023', hint = 'kassa:note';
      end if;
    end if;
    -- hisobvaraqlar
    if p_internal and nullif(v_line ->> 'debit', '') is not null and nullif(v_line ->> 'credit', '') is not null then
      v_debit := v_line ->> 'debit'; v_credit := v_line ->> 'credit';
    else
      v_counter := case when p_form = 'KO1' then v_rule.credit else v_rule.debit end;
      if v_counter is null then v_counter := v_rule."accountByParty" ->> coalesce(v_ptype, ''); end if;
      if v_counter is null then v_counter := v_art."accountCode"; end if;
      if v_counter is null then raise exception 'Hisobvaraq aniqlanmadi (operatsiya «%»)', v_rule."nameUz" using errcode = '22023', hint = 'kassa:account'; end if;
      if p_form = 'KO1' then v_debit := '5010'; v_credit := v_counter;
      elsif p_form = 'KO2' then v_debit := v_counter; v_credit := '5010';
      else v_debit := coalesce(v_rule.debit, v_counter); v_credit := coalesce(v_rule.credit, v_counter); end if;
    end if;
    if v_debit = v_credit
       or not exists (select 1 from public.gl_accounts g where g.code = v_debit and g.active)
       or not exists (select 1 from public.gl_accounts g where g.code = v_credit and g.active) then
      raise exception 'Hisobvaraq noto''g''ri (Dt % / Kt %)', v_debit, v_credit using errcode = '22023', hint = 'kassa:account';
    end if;
    v_is_cash := (v_debit = '5010' or v_credit = '5010');
    if v_is_cash and ((p_form = 'KO1' and v_debit <> '5010') or (p_form = 'KO2' and v_credit <> '5010')
                      or (p_form = 'ACT' and v_op <> 'nc_opening')) then
      raise exception 'Kassa hisobvarag''i (5010) noto''g''ri tomonda' using errcode = '22023', hint = 'kassa:account';
    end if;
    -- naqdsiz ma'lumot qatori «avans fakturaga qo'llandi» (Dt 6310 Kt 4010 — o'quv to'lovi taqsimotidan): hujjat summasiga kirmaydi (acc-2)
    if not coalesce(p_internal and v_line -> 'analytics' ->> 'kind' = 'credit_applied', false) then v_sum_all := v_sum_all + v_lamt; end if;
    if v_is_cash then v_sum_cash := v_sum_cash + v_lamt; end if;
    v_rows := v_rows || jsonb_build_object('n', v_i, 'debit', v_debit, 'credit', v_credit, 'amount', v_lamt, 'articleId', v_aid,
                                           'cash', v_is_cash, 'note', v_lnote,
                                           'analytics', case when p_internal and jsonb_typeof(v_line -> 'analytics') = 'object' then v_line -> 'analytics' else '{}'::jsonb end);
  end loop;
  if (p_form in ('KO1', 'KO2') and v_sum_cash <> v_amount) or (p_form = 'ACT' and v_sum_all <> v_amount) then
    raise exception 'Qatorlar yig''indisi hujjat summasiga teng emas' using errcode = '22023', hint = 'kassa:lines';
  end if;

  -- Asos (CT-24): xarajatda asos hujjati bo'lmasa — faqat L1 gacha va bitta statiya.
  if not p_internal then
    if v_nobasis then
      if v_op <> 'out_expense' then raise exception 'Asos hujjati majburiy' using errcode = '22023', hint = 'kassa:basis'; end if;
      if coalesce(v_org.l1, 0) <= 0 or v_amount > v_org.l1 or v_n > 1 then
        raise exception 'Asos hujjatisiz naqd xarid faqat % so''mgacha va bitta statiya bilan', coalesce(v_org.l1, 0) using errcode = '22023', hint = 'kassa:basis';
      end if;
    elsif length(v_basis) < 3 then
      raise exception 'Asos (hujjat nomi, raqami, sanasi) yozilmagan' using errcode = '22023', hint = 'kassa:basis';
    end if;
    if v_op = 'in_other' and length(v_note) < 3 then
      raise exception 'Boshqa kirimda izoh majburiy' using errcode = '22023', hint = 'kassa:note';
    end if;
  end if;

  -- Fiskal chek (CT-21): aholidan naqd kirimda raqam majburiy; istisno — faqat Direktor. «Boshqa kirim» — tomon turiga qarab
  --   ("fiscalParties": o'quvchi / boshqa shaxs — aholi; kontragent, xodim — yo'q; g8).
  v_fiscal := nullif(left(btrim(coalesce(p ->> 'fiscalNo', '')), 40), '');
  if (v_rule."fiscalRequired" or coalesce(v_ptype = any (v_rule."fiscalParties"), false)) and v_fiscal is null then
    if app.kassa_bool(p, 'fiscalExempt') and (app.is_admin() or p_internal) then
      v_fexempt := true;
    else
      raise exception 'Fiskal chek raqami kiritilmagan' using errcode = '22023', hint = 'kassa:fiscal';
    end if;
  end if;
  -- Bitta fiskal chek — bitta kirim: shu raqam boshqa (bekor qilinmagan) hujjatda ishlatilgan bo'lsa rad etiladi (bu yerda qulfsiz; o'tkazishda
  --   kassa qulfi ostida yana — app.kassa_doc_post, g11 sql-2: parallel ikki yozuvchi).
  if v_fiscal is not null and exists (select 1 from public.cash_docs c where c."fiscalNo" = v_fiscal and c.desk = v_desk
                                          and c.status in ('draft', 'approved', 'posted') and c."createdAt" > now() - interval '400 days') then
    raise exception 'Bu fiskal chek raqami boshqa hujjatda ishlatilgan (%)', v_fiscal using errcode = '22023', hint = 'kassa:fiscal_dup';
  end if;

  -- Tasdiq talablari (CT-07): 2-ro'yxat; T1 dan katta chiqim, rahbarga berish, qarz — Direktor ham.
  if p_internal then
    v_need2 := app.kassa_bool(p, 'needsList2');
    v_needd := app.kassa_bool(p, 'needsDirector');
  else
    v_need2 := v_rule."needsApproval";
    v_needd := v_rule."directorAlways" or (p_form = 'KO2' and v_rule."needsApproval" and v_amount > coalesce(v_org.t1, 0))
               -- hisobdorga avans: oldingi avans bo'yicha hisobot qilinmagan qoldiq bo'lsa — Direktor ham (kassa tartibi: yangi avans
               --   oldingisi hisobotidan keyin; istisno — Direktor). Pul berishda (kassa_doc_pay) hisobdor qulfi ostida yana tekshiriladi.
               or (v_op = 'out_accountable' and app.kassa_acc_open(v_pid) > 0);
    -- yuridik shaxsga (kontragent turi «yetkazib beruvchi» / «tashkilot») kassadan naqd xarajat: hisob-kitob asosan bankdan
    --   (yoki hisobdor shaxs orqali); kassadan — sozlamadagi chegaradan (fin_org.extra.orgCashMax, standart 0) katta bo'lsa
    --   Direktor tasdig'i bilan (F1.27, buxgalter ko'rigi M3). g8 (g5 qoldig'i): «Boshqa» tomon (erkin yozilgan nom) asos hujjati bilan
    --   (hisob-faktura, shartnoma) — yuridik shaxsga to'lov kabi (aks holda korxonani «Boshqa» deb yozib qoidani chetlab o'tish mumkin edi);
    --   asossiz «Boshqa» xarid (≤ L1, bitta statiya) — yo'q. Bir qoida: app.kassa_org_due, kassa_doc_pay, nazorat ro'yxati (orgCash30).
    v_orgcash := v_op = 'out_expense' and ((v_ptype = 'counterparty' and app.kassa_is_org(v_pid)) or (v_ptype = 'other' and not v_nobasis));
    v_needd := v_needd or (v_orgcash and v_amount > coalesce(app.kassa_num(v_org.extra, 'orgCashMax'), 0));   -- kassa-links.sql
  end if;

  begin v_cap := nullif(p ->> 'capturedAt', '')::timestamptz; exception when others then v_cap := null; end;
  if v_cap is not null and v_cap > app.fin_now() + interval '5 minutes' then v_cap := null; end if;

  o_id := 'kd_' || replace(gen_random_uuid()::text, '-', '');
  -- "orgCash" — yuridik shaxsga naqd xarajat belgisi (sec-3; kassa.sql): «Xarajat» so'rovida saqlanadi, boshqa operatsiyalarda bo'sh
  insert into public.cash_docs (id, desk, form, op, status, amount, "partyType", "partyId", "partyName", basis, attachment, note, "noBasis",
                                "fiscalNo", "fiscalExempt", "sourceTable", "sourceId", "sourceSnapshot", "clientRef", "capturedAt",
                                "needsList2", "needsDirector", "requestedBy", "requestedAt", "isSystem", "createdBy", "orgCash", "reqHash")
    values (o_id, v_desk, p_form, v_op, 'draft', v_amount, v_ptype, v_pid, coalesce(v_pname, ''), v_basis, v_attach, v_note, v_nobasis,
            v_fiscal, v_fexempt,
            case when p_internal then nullif(p ->> 'sourceTable', '') end, case when p_internal then nullif(p ->> 'sourceId', '') end,
            case when p_internal then p -> 'sourceSnapshot' when v_month is not null then jsonb_build_object('month', v_month)
                 when v_purpose is not null then jsonb_build_object('purposeArticle', v_purpose) end, v_ref, v_cap,
            v_need2, v_needd, p_uid, now(), p_internal and app.kassa_bool(p, 'isSystem'), p_uid,
            case when v_op = 'out_expense' and not p_internal then v_orgcash end, v_hash);
  insert into public.cash_doc_lines (id, "docId", "lineNo", debit, credit, amount, "articleId", cash, analytics, note)
    select o_id || '_' || (r ->> 'n'), o_id, (r ->> 'n')::int, r ->> 'debit', r ->> 'credit', (r ->> 'amount')::numeric,
           r ->> 'articleId', (r ->> 'cash')::boolean, r -> 'analytics', r ->> 'note'
      from jsonb_array_elements(v_rows) r;
end $$;
revoke all on function app.kassa_doc_build(jsonb, text, text, boolean) from public, anon, authenticated;

-- ---------- Kassa egasi va smena topshirish (sec-2, state-6) ----------
-- Hisob faol kassa operatorimi (kassir — asosiy yoki qo'shimcha lavozim; g'aznachi). app.kassa_operator() — joriy foydalanuvchi uchun;
--   bu — istalgan hisob uchun: kassa egasi ("cashierUid") va smenani qabul qiluvchi shu qoida bilan.
create or replace function app.kassa_op_user(p_uid text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select coalesce(nullif(u.status, ''), 'active') = 'active' and (u.role = 'treasurer' or app.u_has(u.role, u."extraRoles", 'kassir'))
                     from public.users u where u.id = p_uid), false)
$$;
revoke all on function app.kassa_op_user(text) from public, anon, authenticated;

-- Kassadagi kutilayotgan (qabul qilinmagan) smena topshirish; yo'q bo'lsa — bo'sh qator (id NULL).
create or replace function app.kassa_handover_pending(p_desk text) returns public.cash_handovers
language sql stable security definer set search_path = public, app, pg_temp as $$
  select h.* from public.cash_handovers h where h.desk = p_desk and h.status = 'pending' limit 1
$$;
revoke all on function app.kassa_handover_pending(text) from public, anon, authenticated;

-- Smena topshirish kutilmoqda (state-6) — kassa qulfi (L4) ostida chaqiriladi: pul sanalgan, ikkala kassir kassa yonida. Qabul qiluvchi
--   o'z hisobidan qabul qilguncha yoki topshirish bekor qilinguncha kassa qoldig'i o'zgarmasin — yangi kirim / chiqim orderi (o'quv
--   to'lovi, maosh, so'rov puli ham), orderni bekor qilish va kunni yopish rad etiladi (alohida hint). So'rov yozish, tasdiqlash,
--   naqdsiz dalolatnomalar va Z-hisobot — qoldiqqa ta'sir qilmaydi, mumkin.
create or replace function app.kassa_handover_block(p_desk text) returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_h public.cash_handovers%rowtype := app.kassa_handover_pending(p_desk);
begin
  if v_h.id is not null then
    raise exception 'Smena topshirilmoqda (% → %, sanalgan % so''m): qabul qiluvchi o''z hisobidan «Qabul qildim» deguncha yoki topshirish bekor qilinguncha kassada hujjat yozilmaydi va bekor qilinmaydi, kun yopilmaydi — ikkala kassir kassa yonida',
      coalesce(v_h.names ->> v_h."fromUid", v_h."fromUid", '—'), coalesce(v_h.names ->> v_h."toUid", v_h."toUid"), trim_scale(v_h.counted)
      using errcode = 'P0001', hint = 'kassa:handover_pending';
  end if;
end $$;
revoke all on function app.kassa_handover_block(text) from public, anon, authenticated;

-- ---------- Hujjat qaysi kassa kuniga yoziladi (kassa qulfi ostida chaqiriladi) ----------
--   Odatda — bugungi ochiq kun (yo'q bo'lsa ochiladi: kun boshi = oldingi kun oxiri). Oldingi kun yopilmagan bo'lsa — rad,
--   faqat o'sha kuni olingan (capturedAt) oflayn yozuv o'sha ochiq kunga tushadi. Olingan kuni yopilgan bo'lsa — joriy ochiq
--   kunga «kech» belgisi bilan. 48 soatdan eski yozuv — faqat Direktor ruxsati bilan (p_late_ok).
--   To'xtatilgan kassa (ishga-tushirish §9; ui-5) hujjat qabul qilmaydi; qayta ishga tushirilganda birinchi kun "restartDay" dan
--   ochiladi va uning boshi — komissiya sanagan summa ("restartAmount"); sanashdan keyin kassa hujjatisiz naqd yozuv kiritilgan
--   bo'lsa — ochilmaydi (kassa:restart_recount, g4v-2).
--   Smena topshirish kutilayotgan kassa hujjat qabul qilmaydi (kassa:handover_pending, state-6). Kassa egasi (sec-2) — kunning birinchi
--   hujjatini o'tkazgan KASSA OPERATORI: kun Direktor / Moliya menejeri hujjati bilan ochilsa — egasi hali yo'q, birinchi operator hujjati
--   bilan belgilanadi (keyin faqat qabul qilingan smena bilan o'zgaradi). Kassa egasidan boshqa o'tkazuvchi — app.kassa_doc_post (g6v-1).
create or replace function app.kassa_resolve_day(p_desk text, p_captured timestamptz, p_uid text, p_late_ok boolean,
                                                 out o_day_id text, out o_day date, out o_late boolean)
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_today date := app.fin_today(); v_now timestamptz := app.fin_now();
  v_open public.cash_days%rowtype; v_last public.cash_days%rowtype; v_k public.cash_desks%rowtype; v_cap date; v_opening numeric; v_stale jsonb;
begin
  o_late := false;
  select * into v_k from public.cash_desks k where k.id = p_desk;
  if not coalesce(v_k."isTest", false) and v_k."pausedAt" is not null then
    raise exception 'Kassa to''xtatilgan (% dan): kassa hujjati yozilmaydi. Qayta ishga tushirish — komissiya sanashi, «Qayta ishga tushirish» va ishga tushadigan kun (Direktor)',
      to_char(v_k."pausedAt" at time zone 'Asia/Tashkent', 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:paused';
  end if;
  perform app.kassa_handover_block(p_desk);   -- state-6: smena topshirish qabul qilinmagan
  if p_captured is not null and p_captured > v_now + interval '5 minutes' then p_captured := null; end if;
  if p_captured is not null then
    v_cap := (p_captured at time zone 'Asia/Tashkent')::date;
    if p_captured < v_now - interval '48 hours' and not coalesce(p_late_ok, false) then
      raise exception '48 soatdan oldin olingan pul — faqat Direktor ruxsati bilan kech kiritiladi' using errcode = 'P0001', hint = 'kassa:late_limit';
    end if;
  end if;
  select * into v_open from public.cash_days d where d.desk = p_desk and d.status = 'open';
  if found then
    -- kassa egasi hali yo'q (kun Direktor / Moliya menejeri hujjati bilan ochilgan) — birinchi kassa operatori egasi bo'ladi (sec-2)
    if v_open."cashierUid" is null and app.kassa_op_user(p_uid) and (v_open.day = v_today or (v_cap is not null and v_cap = v_open.day)) then
      update public.cash_days set "cashierUid" = p_uid, "cashierName" = app.kassa_names(array[p_uid]) ->> p_uid where id = v_open.id;
    end if;
    if v_open.day = v_today then
      o_day_id := v_open.id; o_day := v_open.day; o_late := (v_cap is not null and v_cap < v_today); return;
    elsif v_open.day < v_today then
      if v_cap is not null and v_cap = v_open.day then o_day_id := v_open.id; o_day := v_open.day; return; end if;
      raise exception '% kuni yopilmagan — avval pulni sanab, kunni yoping', to_char(v_open.day, 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:prev_open';
    else
      raise exception 'Server sanasi ochiq kassa kunidan (%) oldin — soatni tekshiring', to_char(v_open.day, 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:clock';
    end if;
  end if;
  select * into v_last from public.cash_days d where d.desk = p_desk order by d.day desc limit 1;
  if found then
    if v_last.day = v_today then
      raise exception 'Bugungi kassa kuni yopilgan. Yangi hujjat uchun Direktor kunni qayta ochishi kerak' using errcode = 'P0001', hint = 'kassa:day_closed';
    elsif v_last.day > v_today then
      raise exception 'Server sanasi oxirgi kassa kunidan (%) oldin — soatni tekshiring', to_char(v_last.day, 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:clock';
    end if;
    if v_k."restartDay" is not null and v_k."restartDay" > v_last.day then   -- qayta ishga tushirish (kassa.sql: I3 istisnosi)
      if v_today < v_k."restartDay" then
        raise exception 'Kassa % dan qayta ishga tushadi', to_char(v_k."restartDay", 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:not_started';
      end if;
      -- g4v-2: komissiya sanashidan KEYIN to'xtatilgan davr sanasi bilan kassa hujjatisiz naqd yozuv kiritilgan — u sanalgan summaga
      --   kirmagan: birinchi kun shu summa bilan ochilsa, farqi birinchi yopishda kassirga kamomad / ortiqcha bo'lib tushardi. Qayta sanash kerak.
      v_stale := app.kassa_restart_stale(p_desk);
      if coalesce((v_stale ->> 'n')::int, 0) > 0 then
        raise exception 'Qayta ishga tushirish sanashidan (%) keyin kassa hujjatisiz % ta naqd yozuv kiritilgan, sanasi qayta ishga tushirish kunidan (%) oldin: kirim % so''m, chiqim % so''m — ular komissiya sanagan summaga kirmagan. Birinchi kassa kuni ochilmaydi: Direktor — komissiya pulni qayta sanaydi va «Qayta ishga tushirish» qoldig''i qayta kiritiladi (%)',
          to_char(v_k."restartAt" at time zone 'Asia/Tashkent', 'DD.MM.YYYY HH24:MI'), v_stale ->> 'n', to_char(v_k."restartDay", 'DD.MM.YYYY'),
          trim_scale((v_stale ->> 'in')::numeric), trim_scale((v_stale ->> 'out')::numeric),
          case when v_today > v_k."restartDay" then 'qayta ishga tushirish kuni o''tgan: avval «⚙ Sozlamalar»da ishga tushadigan kunni bo''shating, keyin qoldiqni yangi kun bilan kiriting'
               else 'shu kun bilan; avvalgi dalolatnoma bekor bo''ladi' end
          using errcode = 'P0001', hint = 'kassa:restart_recount';
      end if;
      v_opening := v_k."restartAmount";
    else
      v_opening := v_last.closing;
    end if;
  else
    if v_k."startDay" is null or v_k."openingAmount" is null then
      raise exception 'Kassa hali ishga tushirilmagan: boshlang''ich qoldiq kiritilmagan (Direktor)' using errcode = 'P0001', hint = 'kassa:not_started';
    end if;
    if v_today < v_k."startDay" then
      raise exception 'Kassa % dan ishlaydi', to_char(v_k."startDay", 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:not_started';
    end if;
    v_opening := v_k."openingAmount";
  end if;
  o_day_id := 'cd_' || p_desk || '_' || to_char(v_today, 'YYYY-MM-DD'); o_day := v_today;
  insert into public.cash_days (id, desk, day, status, opening, "cashierUid", "cashierName", "openedBy")
    values (o_day_id, p_desk, v_today, 'open', v_opening, case when app.kassa_op_user(p_uid) then p_uid end,
            case when app.kassa_op_user(p_uid) then app.kassa_names(array[p_uid]) ->> p_uid end, p_uid);
  insert into public.cash_day_events (id, "dayId", desk, day, kind, "byUid", data)
    values ('ce_' || replace(gen_random_uuid()::text, '-', ''), o_day_id, p_desk, v_today, 'open', p_uid, jsonb_build_object('opening', v_opening));
  o_late := (v_cap is not null and v_cap < v_today);
end $$;
revoke all on function app.kassa_resolve_day(text, timestamptz, text, boolean) from public, anon, authenticated;

-- ---------- O'tkazish: kassa qulfi → kun → qoldiq → OXIRIDA raqam ----------
--   p_captured — faqat DARHOL o'tkaziladigan kirimda (oflayn navbat): pul olingan payt. Tasdiqdan keyin to'lanadigan
--   hujjatda berilmaydi (pul to'lash paytida beriladi — kun o'sha payt bo'yicha).
--   p_day_id   — tizim hujjati (sanash farqi) aynan shu OCHIQ kunga yoziladi (kecha yopilayotgan bo'lsa ham).
--   O'tkazuvchi kassa egasi bo'lmasa — kunning «boshqalar» ro'yxatiga ("othersUids", g6v-1; tizim hujjatida — yo'q).
create or replace function app.kassa_doc_post(p_doc_id text, p_uid text, p_system boolean default false,
                                              p_captured timestamptz default null, p_late_ok boolean default false,
                                              p_day_id text default null)
returns public.cash_docs
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_desk text; v_doc public.cash_docs%rowtype; v_day_id text; v_day date; v_late boolean; v_bal numeric; v_no int;
begin
  select c.desk into v_desk from public.cash_docs c where c.id = p_doc_id;
  if v_desk is null then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  perform app.kassa_lock_desk(v_desk);                                         -- L4
  select * into v_doc from public.cash_docs c where c.id = p_doc_id for update;
  if v_doc.status = 'posted' then return v_doc; end if;                        -- qayta chaqiruv: o'zgarishsiz
  if v_doc.status not in ('draft', 'approved') or v_doc.form not in ('KO1', 'KO2') then
    raise exception 'Hujjat o''tkazilmaydi (holati: %)', v_doc.status using errcode = 'P0001', hint = 'kassa:bad_status';
  end if;
  if (v_doc."needsList2" and v_doc."approvedBy" is null) or (v_doc."needsDirector" and v_doc."dirApprovedBy" is null) then
    raise exception 'Hujjat tasdiqlanmagan — avval tasdiq kerak' using errcode = '42501', hint = 'kassa:not_approved';
  end if;
  -- g11 (sql-2): bitta fiskal chek — bitta kirim (CT-21, FD-49) — kassa qulfi ostida yana bir bor. kassa_doc_build'dagi tekshiruv qulfsiz
  --   (kirim orderi L4 dan oldin yoziladi): parallel ikkinchi yozuvchi birinchisining hali saqlanmagan hujjatini ko'rmay, L4 ni kutib o'tib
  --   ketardi. Faqat o'tkazilgan hujjat bilan (parallel qoralamalar bir-birini to'smaydi; yangi qulf yo'q — qulf tartibi o'zgarmaydi):
  --   kirim orderi, so'rov bo'yicha qabul qilingan kirim va naqd o'quv to'lovi (kassa_tuition_post) — hammasi shu yerdan o'tadi.
  if v_doc.form = 'KO1' and v_doc."fiscalNo" is not null
     and exists (select 1 from public.cash_docs c where c."fiscalNo" = v_doc."fiscalNo" and c.desk = v_desk and c.id <> p_doc_id
                    and c.status = 'posted' and c."createdAt" > now() - interval '400 days') then
    raise exception 'Bu fiskal chek raqami boshqa hujjatda ishlatilgan (%)', v_doc."fiscalNo" using errcode = '22023', hint = 'kassa:fiscal_dup';
  end if;
  if p_day_id is not null then
    select d.id, d.day, false into v_day_id, v_day, v_late from public.cash_days d where d.id = p_day_id and d.desk = v_desk and d.status = 'open';
    if not found then raise exception 'Kassa kuni ochiq emas' using errcode = 'P0001', hint = 'kassa:day_closed'; end if;
  else
    select d.o_day_id, d.o_day, d.o_late into v_day_id, v_day, v_late from app.kassa_resolve_day(v_desk, p_captured, p_uid, p_late_ok) d;
  end if;
  -- g6v-1: kassa egasidan boshqa xodim kassa orderini o'tkazdi (kassa egasi aniqlanmagan kunda — har o'tkazuvchi; kunning birinchi kassa
  --   operatori yuqorida kassa egasi bo'ldi — u «boshqa» emas) — kunning «boshqalar» ro'yxatiga: kamomad bo'yicha standart javobgar faqat
  --   boshqa hech kim tegmagan kassada (kassa-day.sql: app.kassa_shortage_default). Tizim hujjati (sanash farqi) — yo'q.
  if not p_system then
    update public.cash_days set "othersUids" = "othersUids" || p_uid
     where id = v_day_id and "cashierUid" is distinct from p_uid and not (p_uid = any ("othersUids"));
  end if;
  if v_doc.form = 'KO2' then
    v_bal := app.kassa_day_balance(v_day_id);
    if v_bal < v_doc.amount then   -- CT-12
      raise exception 'Kassada yetarli pul yo''q: qoldiq % so''m, kerak % so''m', v_bal, v_doc.amount using errcode = 'P0001', hint = 'kassa:negative';
    end if;
  end if;
  v_no := app.kassa_next_no(v_desk, v_doc.form, extract(year from v_day)::int);   -- L5: oxirgi qadam
  update public.cash_docs
     set status = 'posted', year = extract(year from v_day)::int, no = v_no, "businessDay" = v_day, "dayId" = v_day_id,
         "postedBy" = case when p_system then null else p_uid end, "postedAt" = now(), late = v_late,
         "postedByName" = case when p_system then null else app.kassa_names(array[p_uid]) ->> p_uid end   -- sec-4: o'tkazish paytidagi ism
   where id = p_doc_id returning * into v_doc;
  return v_doc;
end $$;
revoke all on function app.kassa_doc_post(text, text, boolean, timestamptz, boolean, text) from public, anon, authenticated;

-- Naqdsiz dalolatnomani (ACT) o'tkazish: kassa kuniga bog'lanmaydi; raqam — hujjat turi seriyasidan (Д- / ЎҲ- / А-, cash_docs.series).
create or replace function app.kassa_act_post(p_doc_id text, p_uid text, p_day date) returns public.cash_docs
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_desk text; v_doc public.cash_docs%rowtype; v_no int;
begin
  select c.desk into v_desk from public.cash_docs c where c.id = p_doc_id;
  if v_desk is null then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_doc from public.cash_docs c where c.id = p_doc_id for update;
  if v_doc.status = 'posted' then return v_doc; end if;
  if v_doc.status not in ('draft', 'approved') or v_doc.form <> 'ACT' then
    raise exception 'Dalolatnoma o''tkazilmaydi (holati: %)', v_doc.status using errcode = 'P0001', hint = 'kassa:bad_status';
  end if;
  v_no := app.kassa_next_no(v_desk, v_doc.series, extract(year from p_day)::int);
  update public.cash_docs
     set status = 'posted', year = extract(year from p_day)::int, no = v_no, "businessDay" = p_day, "postedBy" = p_uid, "postedAt" = now(),
         "postedByName" = app.kassa_names(array[p_uid]) ->> p_uid   -- sec-4: o'tkazish paytidagi ism
   where id = p_doc_id returning * into v_doc;
  return v_doc;
end $$;
revoke all on function app.kassa_act_post(text, text, date) from public, anon, authenticated;

-- Hujjat + qatorlari + chop etishlar soni (javob uchun). printsOrig — kassa operatori yoki Direktor
--   chiqarganlari (cash_prints."byOp"). Asl / nusxa — sanadan (kassa-day.sql kassa_print_mark, egasi 2026-12-24).
create or replace function app.kassa_doc_json(p_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select to_jsonb(c) || jsonb_build_object('lines', coalesce((
           select jsonb_agg(to_jsonb(l) - 'docId' order by l."lineNo") from public.cash_doc_lines l where l."docId" = c.id), '[]'::jsonb),
           'prints', (select count(*) from public.cash_prints x where x."docId" = c.id),   -- necha marta chop etishga yuborilgan
           'printsOrig', (select count(*) from public.cash_prints x where x."docId" = c.id and coalesce(x."byOp", x.mode <> 'copy')),
           -- F2.13: qayta tasnif dalolatnomalari (kutilayotgan va tasdiqlangan) va amaldagi (tuzatilgan) holat — asl ustunlar o'zgarmaydi
           'fixes', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'status', f.status, 'no', f.no, 'year', f.year, 'actDay', f."actDay")
                                               order by f."requestedAt", f.id)
                                from public.cash_doc_fixes f where f."docId" = c.id and f.status in ('pending', 'approved')), '[]'::jsonb),
           'eff', app.kassa_eff_doc(c.id),
           -- F2.12: patta QR kaliti (faqat o'tkazilgan kirim orderida; tekshirish — public.verify_patta)
           'vtok', (select v.token from public.cash_doc_verify v where v."docId" = c.id),
           -- F2.6b: biriktirilgan fayllar (cheklar surati) soni; ro'yxat va havolalar — 2-ro'yxat va Direktorga, public.kassa_doc_files RPC orqali
           'filesN', (select count(*) from public.cash_doc_files f where f."docId" = c.id))
    from public.cash_docs c where c.id = p_id
$$;
revoke all on function app.kassa_doc_json(text) from public, anon, authenticated;

-- ---------- Patta tekshiruvi (F2.12, reliz 21) ----------
-- Kalit kirim orderi (KO-1) raqam olganda yaratiladi; bekor qilingan orderning kaliti qoladi — tekshirish sahifasi «bekor qilingan» deydi.
create or replace function app.kassa_vtok() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if new.form = 'KO1' and new.no is not null then
    insert into public.cash_doc_verify ("docId", token) values (new.id, replace(gen_random_uuid()::text, '-', ''))
      on conflict ("docId") do nothing;
  end if;
  return null;
end $$;
revoke all on function app.kassa_vtok() from public, anon, authenticated;
drop trigger if exists trg_kassa_vtok on public.cash_docs;
create trigger trg_kassa_vtok after insert or update of no on public.cash_docs for each row execute function app.kassa_vtok();
-- reliz 21 dan oldingi kirim orderlari (zanjir takror ishga tushsa — mavjud kalit o'zgarmaydi)
insert into public.cash_doc_verify ("docId", token)
  select c.id, replace(gen_random_uuid()::text, '-', '') from public.cash_docs c
   where c.form = 'KO1' and c.no is not null and not exists (select 1 from public.cash_doc_verify v where v."docId" = c.id);

-- Tekshirish (verify.html?k=): mehmon (anon) ham chaqiradi. Faqat: haqiqiy / emas, holat (o'tkazilgan / bekor qilingan va sanasi),
--   raqam, sana, summa, tashkilot nomi, sinov kassasi belgisi. To'lovchi, o'quvchi, asos, kassir, fiskal chek — QAYTARILMAYDI.
--   Nomi verify_doc (public-close.sql) kabi — kassa_* / fin_* doirasidan tashqarida: moliya funksiyalari qoidasi (mehmonga yopiq, avval
--   «ruxsat yo'q» — kassa-checks 6-band, test-kassa H9) qat'iyligicha qoladi; bu funksiya ataylab ochiq va faqat kalit bo'yicha o'qiydi.
create or replace function public.verify_patta(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_doc public.cash_docs%rowtype; v_test boolean; v_org text;
begin
  p_token := lower(btrim(coalesce(p_token, '')));
  if p_token !~ '^[0-9a-f]{32}$' then return jsonb_build_object('valid', false); end if;
  select c.* into v_doc from public.cash_doc_verify v join public.cash_docs c on c.id = v."docId" where v.token = p_token;
  if not found or v_doc.no is null or v_doc.form <> 'KO1' then return jsonb_build_object('valid', false); end if;
  v_test := coalesce((select k."isTest" from public.cash_desks k where k.id = v_doc.desk), false);
  select coalesce(nullif(btrim(o."nameUz"), ''), nullif(btrim(o."nameRu"), ''), '') into v_org from public.fin_org o where o.id = 'main';
  return jsonb_build_object('valid', true, 'status', v_doc.status, 'form', v_doc.form, 'no', v_doc.no, 'year', v_doc.year,
    'day', to_char(v_doc."businessDay", 'YYYY-MM-DD'), 'amount', trim_scale(v_doc.amount), 'org', coalesce(v_org, ''), 'isTest', v_test,
    'voidedAt', case when v_doc.status = 'void' then to_char(v_doc."voidedAt" at time zone 'Asia/Tashkent', 'YYYY-MM-DD') end);
end $$;
revoke all on function public.verify_patta(text) from public;
grant execute on function public.verify_patta(text) to anon, authenticated, service_role;

-- ---------- KO-1: kirim orderi ----------
--   Xodim bilan hisob-kitob kirimlari (kassa-links.sql): «Hisobdordan qaytim» hisobdordagi hisobot qilinmagan qoldiqdan, «Kamomadni
--   qoplash (xodim)» xodim zimmasidagi kamomad qoldig'idan oshmaydi; «Xodim qaytargan pul» — tanlangan oyning naqd avans qoldig'idan
--   (OP-08, oy vedomosti hali tasdiqlanmagan) yoki shu oy naqd berilgan maoshdan (OP-09) oshmaydi va avans / maosh yozuvi (manfiy)
--   SHU tranzaksiyada yoziladi. Qoldiq qulfi kassa qulfidan (L4) OLDIN (app.kassa_link_prelock); tekshiruv va yozuv — o'tkazilgandan
--   keyin, o'sha tranzaksiyada (app.kassa_link_paid): rad etilsa hujjat ham, raqam ham qolmaydi.
create or replace function public.kassa_receipt(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_id text; v_dup boolean; v_doc public.cash_docs%rowtype; v_k public.cash_desks%rowtype;
begin
  if not (app.kassa_operator() or app.is_admin()) then
    raise exception 'Ruxsat yo''q: kirim orderini kassir (favqulodda — Direktor) yozadi' using errcode = '42501';
  end if;
  -- g9: to'xtatilgan kassada Direktor ruxsatini kutadigan kirim so'rovi ham yozilmaydi (darhol o'tkaziladigani — app.kassa_resolve_day rad
  --   etadi, xuddi shu matn va hint bilan)
  select * into v_k from public.cash_desks k where k.id = coalesce(nullif(btrim(coalesce(p ->> 'desk', '')), ''), 'main');
  if not coalesce(v_k."isTest", false) and v_k."pausedAt" is not null then
    raise exception 'Kassa to''xtatilgan (% dan): kassa hujjati yozilmaydi. Qayta ishga tushirish — komissiya sanashi, «Qayta ishga tushirish» va ishga tushadigan kun (Direktor)',
      to_char(v_k."pausedAt" at time zone 'Asia/Tashkent', 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:paused';
  end if;
  perform app.kassa_flag(true);
  select b.o_id, b.o_dup into v_id, v_dup from app.kassa_doc_build(p, 'KO1', v_uid, false) b;
  select * into v_doc from public.cash_docs c where c.id = v_id;
  -- Direktor ruxsati kerak bo'lmagan kirim darhol o'tkaziladi; kerak bo'lsa — so'rov bo'lib qoladi (keyin kassa_doc_pay).
  --   48 soatdan eski (qog'oz «Q» bo'yicha) kirimni faqat Direktor o'zi kiritadi.
  if v_doc.status = 'draft' and not v_doc."needsList2" and not v_doc."needsDirector" then
    perform app.kassa_link_prelock(v_id);   -- xodim qoldig'i / maosh navbati — kassa qulfidan (L4) oldin
    v_doc := app.kassa_doc_post(v_id, v_uid, false, v_doc."capturedAt", app.is_admin());
    perform app.kassa_link_paid(v_id, v_uid);   -- xodim bilan hisob-kitob: qoldiq tekshiruvi, avans / maosh yozuvi (boshqa kirimda — hech narsa)
  end if;
  perform app.kassa_flag(false);
  return app.kassa_doc_json(v_id) || jsonb_build_object('ok', true, 'dup', v_dup);
end $$;
revoke all on function public.kassa_receipt(jsonb) from public, anon;
grant execute on function public.kassa_receipt(jsonb) to authenticated;

-- ---------- KO-2: chiqim so'rovi (raqamsiz; pul berilmaydi) ----------
-- Kontragent yuridik shaxsmi (F1.27): «yetkazib beruvchi» va «tashkilot» turlari — ha; bank, ta'sischi — yo'q; «jismoniy shaxs» (YaTT ham)
--   va «boshqa» — turini buxgalter yoki Direktor tasdiqlagan bo'lsa yo'q, tasdiqlanmagan bo'lsa (kassir yoki Moliya menejeri kiritgan yoki
--   turini, nomini, STIR'ini o'zgartirgan — fin-core.sql: fin_counterparty_save) — ha: so'rovchi turni o'zi tanlab Direktor tasdig'ini
--   chetlab o'tolmaydi (sec-3). Buxgalter kontragent turini shu qoida bilan belgilaydi va tasdiqlaydi.
create or replace function app.kassa_is_org(p_cp text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select c.kind in ('supplier', 'org') or (c.kind in ('person', 'other') and c."kindConfirmedBy" is null)
                     from public.fin_counterparties c where c.id = p_cp), false)
$$;
revoke all on function app.kassa_is_org(text) from public, anon, authenticated;

-- Yuridik shaxsga naqd xarajat qoidasi HOZIRGI holat bo'yicha (sec-3): «Xarajat» kontragentga, kontragent hozir yuridik shaxs hisoblanadi,
--   summa sozlamadagi chegaradan (fin_org.extra.orgCashMax) katta, Direktor tasdig'i esa yo'q — Direktor tasdig'i kerak. Kontragent turi va
--   chegara so'rovdan keyin o'zgarishi mumkin: 2-ro'yxat tasdig'ida (kassa_doc_approve) va pul berishda (kassa_doc_pay) qayta baholanadi.
--   g8 (g5 qoldig'i): «Boshqa» tomonga asos hujjati bilan xarajat — turi tasdiqlanmagan kontragent kabi (yuridik shaxs hisoblanadi).
create or replace function app.kassa_org_due(p_doc public.cash_docs) returns boolean
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  return coalesce(p_doc.op = 'out_expense' and p_doc."dirApprovedBy" is null
                  and ((p_doc."partyType" = 'counterparty' and app.kassa_is_org(p_doc."partyId")) or (p_doc."partyType" = 'other' and not p_doc."noBasis"))
                  and p_doc.amount > coalesce((select app.kassa_num(o.extra, 'orgCashMax') from public.fin_org o where o.id = 'main'), 0), false);   -- kassa-links.sql
end $$;
revoke all on function app.kassa_org_due(public.cash_docs) from public, anon, authenticated;

-- Foydalanuvchining barcha bog'langan xodim kartalari — kassa tomoni kaliti ko'rinishida ('teachers:<id>' / 'staff:<id>'): asosiy havola
--   (users.staffRefType / staffRefId, kassa-day.sql: kassa_shortage_decide dagi qoida bilan bir xil) va teskari havolalar
--   (staff / teachers."userUid", staff-user-link.sql — ikkinchi lavozim kartasi shu yo'l bilan bog'lanadi); bog'lanmagan — bo'sh massiv.
--   sec-1: pul oluvchi xodim hujjatni tasdiqlovchining yoki avans hisobotini kirituvchining o'zi emasligi shu bilan tekshiriladi.
drop function if exists app.kassa_user_card(text);   -- avvalgi (bitta kartali) ta'rif
create or replace function app.kassa_user_cards(p_uid text) returns text[]
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(array_agg(distinct x.card order by x.card) filter (where x.card is not null), '{}'::text[]) from (
    select case when coalesce(u."staffRefId", '') <> '' then (case when u."staffRefType" = 'teacher' then 'teachers' else 'staff' end) || ':' || u."staffRefId" end
      from public.users u where u.id = p_uid
    union all select 'staff:' || s.id from public.staff s where coalesce(p_uid, '') <> '' and s."userUid" = p_uid
    union all select 'teachers:' || t.id from public.teachers t where coalesce(p_uid, '') <> '' and t."userUid" = p_uid) x(card)
$$;
revoke all on function app.kassa_user_cards(text) from public, anon, authenticated;

-- Hujjatning hisobdor (4230) hisobidagi ulushi (musbat): avans berish va qaytim — hujjat summasi; avans hisoboti (F2.6) — faqat Kt 4230
--   qatorlari (ortiqcha sarf qismi — Kt 6970, hisobdorga qarzimiz; u 4230 ni kamaytirmaydi). Eski hisobotlarda hamma qator Kt 4230 — natija
--   avvalgidek. Bir qoida: app.kassa_acc_open, app.kassa_accountables, oylik to'plam E4, hisobdor kartochkasi (kassa_acc_card).
create or replace function app.kassa_acc_part(p_doc text, p_op text, p_amount numeric) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when p_op = 'nc_adv_report'
              then (select coalesce(sum(l.amount), 0) from public.cash_doc_lines l where l."docId" = p_doc and l.credit = '4230')
              else coalesce(p_amount, 0) end
$$;
revoke all on function app.kassa_acc_part(text, text, numeric) from public, anon, authenticated;

-- Hisobdordagi hisobot qilinmagan qoldiq (4230): berilgan avanslar − naqd qaytim − avans hisobotlari (4230 qismi). Doira — sinov kassasisiz
--   barcha kassalar; p_desk sinov kassasi bo'lsa — faqat o'sha kassa (sinov hujjatlari haqiqiy hisobga kirmaydi, ularning qoldig'i alohida).
--   Avvalgi bir argumentli ta'rif o'rniga (chaqiruvlar o'zgarmaydi: p_desk berilmasa — avvalgidek).
drop function if exists app.kassa_acc_open(text);
create or replace function app.kassa_acc_open(p_party text, p_desk text default null) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(case when c.op = 'out_accountable' then c.amount else -app.kassa_acc_part(c.id, c.op, c.amount) end), 0)
    from public.cash_docs c
   where c."partyType" = 'employee' and c."partyId" = p_party and c.status = 'posted'
     and c.op in ('out_accountable', 'in_acc_return', 'nc_adv_report')
     and case when coalesce((select k."isTest" from public.cash_desks k where k.id = p_desk), false) then c.desk = p_desk
              else not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest") end
$$;
revoke all on function app.kassa_acc_open(text, text) from public, anon, authenticated;

-- Ortiqcha sarf qoldig'i (6970 — hisobdorga qarzimiz, F2.6): tasdiqlangan avans hisobotlarining Kt 6970 qatorlari − «Ortiqcha sarfni
--   qoplash» chiqim orderlari (out_overspend). Doira — app.kassa_acc_open bilan bir xil.
create or replace function app.kassa_acc_due(p_party text, p_desk text default null) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(case when c.op = 'nc_adv_report'
                           then (select coalesce(sum(l.amount), 0) from public.cash_doc_lines l where l."docId" = c.id and l.credit = '6970')
                           else -c.amount end), 0)
    from public.cash_docs c
   where c."partyType" = 'employee' and c."partyId" = p_party and c.status = 'posted'
     and c.op in ('nc_adv_report', 'out_overspend')
     and case when coalesce((select k."isTest" from public.cash_desks k where k.id = p_desk), false) then c.desk = p_desk
              else not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest") end
$$;
revoke all on function app.kassa_acc_due(text, text) from public, anon, authenticated;

-- F2.6b (FD-14): avans hisoboti muddati — maktab ish kunlarida (fin_org.extra.advDays: 1–30, kalit yo'q yoki noto'g'ri — 3) va muddati
--   o'tgan yopilmagan avansi bor xodimga yangi avansni bloklash (extra.advBlock; yo'q — false: faqat ogohlantirish). Bitta qoida:
--   hisobdorlar ro'yxati (kassa_accountables — nazorat ro'yxati, eslatmalar), RP-07 (kassa_acc_card), so'rov va pul berish (kassa_doc_build,
--   kassa_doc_pay: app.kassa_acc_late — kassa-day.sql).
create or replace function app.kassa_adv_days() returns int
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select case when (o.extra ->> 'advDays') ~ '^[0-9]{1,2}$' and (o.extra ->> 'advDays')::int between 1 and 30
                               then (o.extra ->> 'advDays')::int end
                     from public.fin_org o where o.id = 'main'), 3)
$$;
revoke all on function app.kassa_adv_days() from public, anon, authenticated;
create or replace function app.kassa_adv_block() returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select (o.extra ->> 'advBlock') = 'true' from public.fin_org o where o.id = 'main'), false)
$$;
revoke all on function app.kassa_adv_block() from public, anon, authenticated;

-- Avans hisobotining (АО-1) qatoriga tanlanadigan statiya — BITTA qoida (acc-5): server (kassa-links.sql: kassa_adv_report) ham,
--   «Avans hisoboti» shaklidagi ro'yxat ham (kassa-day.sql: kassa_refs — «advReport» belgisi) shundan. Reja §4.4 da ikkinchi tomoni
--   Kt 4230 bo'lishi mumkin bo'lgan statiyalar: kassadan xarajat qilinadigan EX (ish haqi, soliq, eskirish, bank komissiyasi, jarima
--   kabilar — yo'q), OP-18 (asosiy vosita, nomoddiy aktiv — Dt 0820) va OP-24 (sotish uchun tovar — Dt 2910). OP-17 (yetkazib
--   beruvchi bilan hisob-kitob) — yo'q: uning provodkasida 4230 yo'q, qarz kassa yoki bankdan to'lanadi; boshqa OP statiyalari ham yo'q.
create or replace function app.kassa_adv_article(a public.fin_articles) returns boolean
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(a.active and a."cashOutAllowed" and nullif(a."accountCode", '') is not null and (a.kind = 'EX' or a.id in ('OP-18', 'OP-24')), false)
$$;
revoke all on function app.kassa_adv_article(public.fin_articles) from public, anon, authenticated;

-- Xodim zimmasidagi kamomad qoldig'i (4730): Direktor qarori bilan xodimga yozilgan kamomad (Dt 4730) − kassaga qoplangani
--   («Kamomadni qoplash (xodim)», Kt 4730). Doira — app.kassa_acc_open bilan bir xil (acc-4).
create or replace function app.kassa_damage_open(p_party text, p_desk text default null) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(case when l.debit = '4730' then l.amount else -l.amount end), 0)
    from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id
   where c."partyType" = 'employee' and c."partyId" = p_party and c.status = 'posted' and (l.debit = '4730' or l.credit = '4730')
     and case when coalesce((select k."isTest" from public.cash_desks k where k.id = p_desk), false) then c.desk = p_desk
              else not exists (select 1 from public.cash_desks k where k.id = c.desk and k."isTest") end
$$;
revoke all on function app.kassa_damage_open(text, text) from public, anon, authenticated;

create or replace function public.kassa_payout_request(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_id text; v_dup boolean; v_party text; v_extra jsonb := '{}'::jsonb; v_k public.cash_desks%rowtype;
begin
  if not (app.kassa_operator() or app.is_admin() or app.is_finance_mgr()) then
    raise exception 'Ruxsat yo''q: chiqim so''rovini kassir, Moliya menejeri yoki Direktor yozadi' using errcode = '42501';
  end if;
  -- g9 (g4 qoldig'i): to'xtatilgan kassada so'rov ham yozilmaydi — puli baribir berilmaydi (kassa:paused; app.kassa_resolve_day bilan bir xil matn)
  select * into v_k from public.cash_desks k where k.id = coalesce(nullif(btrim(coalesce(p ->> 'desk', '')), ''), 'main');
  if not coalesce(v_k."isTest", false) and v_k."pausedAt" is not null then
    raise exception 'Kassa to''xtatilgan (% dan): kassa hujjati yozilmaydi. Qayta ishga tushirish — komissiya sanashi, «Qayta ishga tushirish» va ishga tushadigan kun (Direktor)',
      to_char(v_k."pausedAt" at time zone 'Asia/Tashkent', 'DD.MM.YYYY') using errcode = 'P0001', hint = 'kassa:paused';
  end if;
  -- Ish haqi avansi: shu oy vedomosti tasdiqlangan bo'lsa so'rov ham qabul qilinmaydi (kassa-links.sql).
  if jsonb_typeof(p) = 'object' and coalesce(p ->> 'op', '') = 'out_advance' then
    perform app.kassa_advance_check(to_char(app.fin_today(), 'YYYY-MM'));
  end if;
  perform app.kassa_flag(true);
  select b.o_id, b.o_dup into v_id, v_dup from app.kassa_doc_build(p, 'KO2', v_uid, false) b;
  -- Hisobdorga avans: javobda hisobot qilinmagan qoldiq (bo'lsa — so'rov Direktor tasdig'ini ham kutadi: kassa_doc_build).
  --   Yuridik shaxsga naqd «Xarajat» (F1.27) — javobdagi hujjatning "orgCash" belgisi (sahifa ogohlantiradi; sec-3: hujjatda saqlanadi).
  if coalesce(p ->> 'op', '') = 'out_accountable' then
    select c."partyId" into v_party from public.cash_docs c where c.id = v_id;
    v_extra := jsonb_build_object('accOpen', app.kassa_acc_open(v_party));
  end if;
  -- Tasdiq talab qilmaydigan chiqim (hozircha qo'lda kiritiladiganlar ichida yo'q) darhol «tasdiqlangan» bo'ladi.
  update public.cash_docs set status = 'approved'
   where id = v_id and status = 'draft' and not "needsList2" and not "needsDirector";
  perform app.kassa_flag(false);
  return app.kassa_doc_json(v_id) || v_extra || jsonb_build_object('ok', true, 'dup', v_dup);
end $$;
revoke all on function public.kassa_payout_request(jsonb) from public, anon;
grant execute on function public.kassa_payout_request(jsonb) to authenticated;

-- ---------- Tasdiqlash: 2-ro'yxat (≠ so'rovchi, ≠ pul oluvchi xodim) va / yoki Direktor ----------
--   sec-1: 2-ro'yxat xodimi o'z xodim kartalariga (app.kassa_user_cards — ikkinchi lavozim kartasi ham) beriladigan pulni tasdiqlamaydi —
--   boshqa 2-ro'yxat xodimi yoki Direktor tasdiqlaydi: pul oluvchi 2-ro'yxat xodimi bo'lsa, 2-ro'yxat bosqichini Direktor ham imzolaydi
--   (2-ro'yxatda boshqa xodim bo'lmasa ham so'rov to'xtab qolmaydi; Direktor tasdig'i ham kerak bo'lsa — o'sha bir tasdiq bilan). Xuddi
--   shunday: so'rovni 2-ro'yxatdagi YAGONA faol xodim yozgan bo'lsa (app.kassa_l2_solo) — uni tasdiqlaydigan boshqa odam yo'q. Boshqa
--   hujjatlarda 2-ro'yxat bosqichi Direktorniki emas. Direktorning o'z kartasiga — Direktor tasdig'i bosqichi (u eng yuqori vakolat).
--   sec-3: yuridik shaxsga naqd «Xarajat»
--   qoidasi tasdiqda HOZIRGI holat bo'yicha qayta baholanadi — kontragent turi so'rovdan keyin o'zgargan bo'lsa ham so'rov Direktor
--   tasdig'ini kutadi (Direktor ham shu payt tasdiqlay oladi).
--   2-ro'yxatdagi yagona faol xodim uid'i (boshqasi bo'lsa yoki umuman yo'q bo'lsa — NULL).
create or replace function app.kassa_l2_solo() returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case when count(*) = 1 then min(u.id) end from public.users u
   where u.role in ('finance_mgr', 'accountant') and coalesce(nullif(u.status, ''), 'active') = 'active'
$$;
revoke all on function app.kassa_l2_solo() from public, anon, authenticated;
create or replace function public.kassa_doc_approve(p_id text, p_note text default '') returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_doc public.cash_docs%rowtype; v_dup boolean := false; v_due boolean;
begin
  if not (app.fin_list2() or app.is_admin()) then
    raise exception 'Ruxsat yo''q: hujjatni Moliya menejeri / buxgalter yoki Direktor tasdiqlaydi' using errcode = '42501';
  end if;
  -- F2.6: avans hisobotida hisobdor qulfi (iqror_acc) hujjat qatori qulfidan OLDIN — avans hisoboti, uni bekor qilish (kassa_adv_report_void)
  --   va avans / qaytim to'lovi bilan bir tartib (iqror_acc → qator / L4): aks holda bir vaqtdagi tasdiq va bekor qilish o'zaro qulflanardi
  perform pg_advisory_xact_lock(hashtext('iqror_acc:' || coalesce(c."partyId", ''))) from public.cash_docs c where c.id = p_id and c.op = 'nc_adv_report';
  select * into v_doc from public.cash_docs c where c.id = p_id for update;
  if not found then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if v_doc.status <> 'draft' then
    if v_doc.status in ('approved', 'posted') and v_uid in (v_doc."approvedBy", v_doc."dirApprovedBy") then
      return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', true);
    end if;
    raise exception 'Hujjat tasdiq kutmayapti (holati: %)', v_doc.status using errcode = 'P0001', hint = 'kassa:bad_status';
  end if;
  if v_doc.op = 'nc_adv_report' then   -- F2.6: avans hisoboti — tasdiq bilan o'tkaziladi (kassa-links.sql: app.kassa_adv_approve)
    return app.kassa_adv_approve(p_id, v_uid);
  end if;
  v_due := not v_doc."needsDirector" and app.kassa_org_due(v_doc);   -- sec-3: Direktor talabi endi qo'shiladimi
  perform app.kassa_flag(true);
  if app.fin_list2() and v_doc."needsList2" and v_doc."approvedBy" is null then
    if v_doc."requestedBy" = v_uid then   -- CT-07
      raise exception 'O''zingiz so''ragan hujjatni o''zingiz tasdiqlay olmaysiz' using errcode = '42501', hint = 'kassa:self_approve';
    end if;
    if v_doc."partyType" = 'employee' and v_doc."partyId" = any(app.kassa_user_cards(v_uid)) then   -- sec-1
      raise exception 'O''zingizga (bog''langan xodim kartangizga) beriladigan pulni o''zingiz tasdiqlay olmaysiz — uni boshqa 2-ro''yxat xodimi (Moliya menejeri / buxgalter) yoki Direktor tasdiqlaydi'
        using errcode = '42501', hint = 'kassa:self_party';
    end if;
    update public.cash_docs set "approvedBy" = v_uid, "approvedAt" = now(), "needsDirector" = "needsDirector" or v_due,
           "orgCash" = case when v_due then true else "orgCash" end
     where id = p_id;
  elsif app.is_admin() and v_doc."needsList2" and v_doc."approvedBy" is null
        and ((v_doc."partyType" = 'employee'
              and exists (select 1 from public.users u where u.role in ('finance_mgr', 'accountant') and v_doc."partyId" = any(app.kassa_user_cards(u.id))))
             or (v_doc."requestedBy" = app.kassa_l2_solo()
                 and not (v_doc."partyType" = 'employee' and v_doc."partyId" = any(app.kassa_user_cards(v_uid))))) then
    -- sec-1: pul oluvchi — 2-ro'yxat xodimi (o'zi tasdiqlay olmaydi) yoki so'rovchi — 2-ro'yxatdagi yagona xodim (tasdiqlaydigan boshqasi
    --   yo'q): 2-ro'yxat bosqichini Direktor imzolaydi, kerak bo'lsa Direktor bosqichini ham. Direktorning o'z kartasiga — bu yo'l bilan emas
    if v_doc."requestedBy" = v_uid then   -- CT-07
      raise exception 'O''zingiz so''ragan hujjatni o''zingiz tasdiqlay olmaysiz' using errcode = '42501', hint = 'kassa:self_approve';
    end if;
    update public.cash_docs set "approvedBy" = v_uid, "approvedAt" = now(),
           "dirApprovedBy" = case when ("needsDirector" or v_due) and "dirApprovedBy" is null then v_uid else "dirApprovedBy" end,
           "dirApprovedAt" = case when ("needsDirector" or v_due) and "dirApprovedBy" is null then now() else "dirApprovedAt" end,
           "needsDirector" = "needsDirector" or v_due, "orgCash" = case when v_due then true else "orgCash" end
     where id = p_id;
  elsif app.is_admin() and (v_doc."needsDirector" or v_due) and v_doc."dirApprovedBy" is null then
    update public.cash_docs set "dirApprovedBy" = v_uid, "dirApprovedAt" = now(), "needsDirector" = true,
           "orgCash" = case when v_due then true else "orgCash" end
     where id = p_id;
  elsif v_uid in (v_doc."approvedBy", v_doc."dirApprovedBy") then
    v_dup := true;
  else
    raise exception 'Bu hujjatda sizning tasdig''ingiz talab qilinmaydi' using errcode = '42501', hint = 'kassa:no_approval';
  end if;
  update public.cash_docs set status = 'approved'
   where id = p_id and status = 'draft'
     and (not "needsList2" or "approvedBy" is not null) and (not "needsDirector" or "dirApprovedBy" is not null);
  perform app.kassa_flag(false);
  return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', v_dup);
end $$;
revoke all on function public.kassa_doc_approve(text, text) from public, anon;
grant execute on function public.kassa_doc_approve(text, text) to authenticated;

-- ---------- Rad etish (tasdiqlovchilar) ----------
create or replace function public.kassa_doc_reject(p_id text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_doc public.cash_docs%rowtype; v_reason text := left(btrim(coalesce(p_reason, '')), 500);
begin
  if not (app.fin_list2() or app.is_admin()) then
    raise exception 'Ruxsat yo''q: hujjatni Moliya menejeri / buxgalter yoki Direktor rad etadi' using errcode = '42501';
  end if;
  if length(v_reason) < 3 then raise exception 'Rad etish sababini yozing' using errcode = '22023', hint = 'kassa:reason'; end if;
  select * into v_doc from public.cash_docs c where c.id = p_id for update;
  if not found then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if v_doc.status = 'rejected' then return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', true); end if;
  if v_doc.status <> 'draft' then
    raise exception 'Faqat tasdiq kutayotgan hujjat rad etiladi (holati: %)', v_doc.status using errcode = 'P0001', hint = 'kassa:bad_status';
  end if;
  perform app.kassa_flag(true);
  update public.cash_docs set status = 'rejected', "rejectedBy" = v_uid, "rejectedAt" = now(), "rejectReason" = v_reason where id = p_id;
  perform app.kassa_flag(false);
  return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', false);
end $$;
revoke all on function public.kassa_doc_reject(text, text) from public, anon;
grant execute on function public.kassa_doc_reject(text, text) to authenticated;

-- ---------- So'rovni bekor qilish (pul berilmagan): so'rovchi yoki Direktor ----------
create or replace function public.kassa_doc_cancel(p_id text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_doc public.cash_docs%rowtype; v_reason text := left(btrim(coalesce(p_reason, '')), 500);
begin
  if not app.kassa_reader() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  if length(v_reason) < 3 then raise exception 'Bekor qilish sababini yozing' using errcode = '22023', hint = 'kassa:reason'; end if;
  select * into v_doc from public.cash_docs c where c.id = p_id for update;
  if not found then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if v_doc.status = 'cancelled' then return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', true); end if;
  if v_doc.status not in ('draft', 'approved') then
    raise exception 'Faqat pul berilmagan so''rov bekor qilinadi (holati: %)', v_doc.status using errcode = 'P0001', hint = 'kassa:bad_status';
  end if;
  if not (app.is_admin() or v_doc."requestedBy" = v_uid) then
    raise exception 'So''rovni uni yozgan xodim yoki Direktor bekor qiladi' using errcode = '42501';
  end if;
  perform app.kassa_flag(true);
  update public.cash_docs set status = 'cancelled', "voidedBy" = v_uid, "voidedAt" = now(), "voidReason" = v_reason where id = p_id;
  perform app.kassa_flag(false);
  return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', false);
end $$;
revoke all on function public.kassa_doc_cancel(text, text) from public, anon;
grant execute on function public.kassa_doc_cancel(text, text) to authenticated;

-- ---------- Tasdiqlangan hujjat bo'yicha pulni berish / qabul qilish ----------
--   Bog'langan amallar (kassa-links.sql) SHU tranzaksiyada bajariladi: tasdiqlangan qaytarish (out_refund) — refund_invoice (o'quvchi
--   avansini qaytarish — avans kamayadi; faktura qismining hisobvarag'i 4010 / 6310 o'tkazishdan oldin to'lov kuniga ko'ra qayta aniqlanadi);
--   ish haqi avansi (out_advance) — staff_advances qatori; xarajat (out_expense) — «Buxgalteriya»ga (expenses) ko'chirish;
--   xodim bilan hisob-kitob kirimlari (tasdiq talab qilinsa) — kassa_receipt'dagi kabi qoldiq tekshiruvi va avans / maosh yozuvi.
--   Boshqa bo'limdan yozilib, o'sha zahoti o'tkaziladigan hujjatlar (o'quv to'lovi, maosh) bu yerdan to'lanmaydi.
--   sec-5: so'rovni 2-ro'yxat sifatida tasdiqlagan xodim (qo'shimcha «kassir» lavozimi bo'lsa ham) shu so'rov pulini bermaydi (reja 4.13).
--   g11 (sec-1): Direktor (favqulodda pul beruvchi) o'zi yolg'iz tasdiqlagan so'rov (qaytarish) pulini va o'ziga (bog'langan xodim kartasiga)
--   beriladigan pulni bermaydi (FD-48) — kassir beradi; uchinchi shaxsga 2-ro'yxat tasdiqlagan pulni favqulodda berishi — avvalgidek.
--   sec-3: yuridik shaxsga naqd «Xarajat» qoidasi pul berish paytida qayta baholanadi. Direktor tasdig'i endi kerak, lekin yo'q bo'lsa — pul
--   berilmaydi va so'rov Direktor tasdig'iga qaytariladi (holati «tasdiq kutilmoqda», "needsDirector"): javob ok = false, hint
--   'kassa:org_director', message — sabab (qaytarish saqlanishi uchun xato emas, qaytish qiymati; sahifa uni rad deb ko'rsatadi).
--   Pul berilsa — "orgCash" belgisi shu paytdagi holat bilan saqlanadi (nazorat ro'yxati, orgCash30).
create or replace function public.kassa_doc_pay(p_id text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_doc public.cash_docs%rowtype; v_was text; v_src text; v_op text; v_desk text;
        v_party text; v_dir text; v_nd boolean; v_open numeric; v_cur public.cash_docs%rowtype; v_org boolean; v_late date;
begin
  if not (app.kassa_operator() or app.is_admin()) then
    raise exception 'Ruxsat yo''q: naqd pulni kassir (favqulodda — Direktor) beradi' using errcode = '42501';
  end if;
  select c.status, c."sourceTable", c.op, c.desk into v_was, v_src, v_op, v_desk from public.cash_docs c where c.id = p_id;
  if v_was is null then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  if v_src is not null and v_op <> 'out_refund' then
    raise exception 'Bu hujjat boshqa bo''limdan yozilgan — pul o''sha bo''limdan beriladi' using errcode = '42501', hint = 'kassa:linked_doc';
  end if;
  if v_was = 'draft' then
    raise exception 'Hujjat hali tasdiqlanmagan' using errcode = '42501', hint = 'kassa:not_approved';
  end if;
  perform app.kassa_link_prelock(p_id);   -- bog'langan amal qulflari kassa qulfidan OLDIN (qulf tartibi: L1 → L4)
  perform app.kassa_lock_desk(v_desk);    -- L4 (kassa_doc_post shu qulfni qayta oladi)
  select * into v_cur from public.cash_docs c where c.id = p_id;   -- qulf ostida: aynan shu chaqiruv o'tkazadimi
  v_was := v_cur.status;
  if v_was = 'approved' and v_cur."approvedBy" = v_uid then   -- sec-5: tasdiqlovchi ≠ pul beruvchi
    raise exception 'Bu so''rovni o''zingiz tasdiqlagansiz — pulini o''zingiz bera olmaysiz (tasdiqlovchi va pul beruvchi boshqa-boshqa kishi): pulni kassir beradi'
      using errcode = '42501', hint = 'kassa:self_pay';
  end if;
  -- g11 (sec-1): so'rovni yolg'iz tasdiqlagan xodim (2-ro'yxat tasdig'i yo'q, yagona tasdiq — Direktorniki: qaytarishda so'rovning o'zi
  --   tasdiq; «Qarz / ta'sischi mablag'i» kirimi) uning pulini o'zi bermaydi va qabul qilmaydi — kassir beradi / qabul qiladi (reja §4.11)
  if v_was = 'approved' and v_cur."approvedBy" is null and v_cur."dirApprovedBy" = v_uid then
    raise exception '%', case when v_cur.form = 'KO1'
                              then 'Bu kirim so''rovini o''zingiz tasdiqlagansiz va boshqa tasdiq yo''q — pulni o''zingiz qabul qila olmaysiz: pulni kassir qabul qiladi'
                              else 'Bu qaytarishni (so''rovni) o''zingiz tasdiqlagansiz va boshqa tasdiq yo''q — pulini o''zingiz bera olmaysiz: pulni kassir beradi' end
      using errcode = '42501', hint = 'kassa:self_pay';
  end if;
  -- g11 (sec-1, FD-48): Direktorning o'ziga (bog'langan xodim kartasiga) beriladigan pulni Direktor o'zi bermaydi — kassir beradi. Faqat
  --   chiqim (KO-2): xodimdan kirim (hisobdordan qaytim, xodim qaytargan pul, kamomadni qoplash) ham shu funksiyadan o'tadi. Kassir (yoki
  --   qo'shimcha «kassir» lavozimli Moliya menejeri) o'ziga boshqa xodim tasdiqlagan avans / hisobdorga avansni o'zi beradi (yo'riqnoma §1).
  if v_was = 'approved' and app.is_admin() and v_cur.form = 'KO2' and v_cur."partyType" = 'employee'
     and v_cur."partyId" = any(app.kassa_user_cards(v_uid)) then
    raise exception 'Bu pul sizga (bog''langan xodim kartangizga) beriladi — Direktor o''ziga pulni o''zi bermaydi: pulni kassir beradi (FD-48)'
      using errcode = '42501', hint = 'kassa:self_recipient';
  end if;
  -- g9: so'rov yozilgandan keyin xodim ishdan ketgan — yangi avans berilmaydi (so'rov bekor qilinadi; yakuniy hisob-kitob — boshqa operatsiyalar)
  if v_was = 'approved' and v_op in ('out_advance', 'out_accountable') and v_cur."partyType" = 'employee' and app.kassa_emp_left(v_cur."partyId") then
    raise exception '«%» ishdan ketgan: unga % berilmaydi — so''rovni bekor qiling. Yakuniy hisob-kitob (naqd maosh, xodim qaytargan pul, hisobdordan qaytim, avans hisoboti) — mumkin',
      v_cur."partyName", case when v_op = 'out_advance' then 'ish haqi avansi' else 'hisobdorga avans' end using errcode = '22023', hint = 'kassa:emp_left';
  end if;
  -- sec-3: yuridik shaxsga naqd «Xarajat» — kontragent qatori FOR SHARE (turi shu payt o'zgarayotgan bo'lsa — tugashini kutib, yangi qiymat bilan);
  --   g8: «Boshqa» tomonga asos hujjati bilan xarajat — xuddi shu qoida (chegara shu payt bo'yicha)
  if v_was = 'approved' and v_op = 'out_expense' and v_cur."partyType" in ('counterparty', 'other') then
    if v_cur."partyType" = 'counterparty' then perform 1 from public.fin_counterparties c where c.id = v_cur."partyId" for share; end if;
    if app.kassa_org_due(v_cur) then
      perform app.kassa_flag(true);
      update public.cash_docs set "needsDirector" = true, status = 'draft', "orgCash" = true where id = p_id;
      perform app.kassa_flag(false);
      return app.kassa_doc_json(p_id) || jsonb_build_object('ok', false, 'dup', false, 'hint', 'kassa:org_director',
        'message', 'Pul berilmadi: yuridik shaxsga kassadan naqd to''lov qoidasi bo''yicha endi Direktor tasdig''i kerak (so''rovdan keyin kontragent turi yoki sozlamadagi chegara o''zgargan, yoki tur hali tasdiqlanmagan). So''rov Direktor tasdig''iga qaytarildi; Direktor tasdiqlagach pulni bering');
    end if;
    -- belgi pul berish paytidagi holat bilan qotiriladi («ha» bo'lsa — qoladi; ustundan oldingi so'rovda bo'sh bo'lsa — shu paytdagi qiymat)
    v_org := coalesce(v_cur."orgCash", false)
             or case when v_cur."partyType" = 'counterparty' then app.kassa_is_org(v_cur."partyId") else not v_cur."noBasis" end;
    if v_cur."orgCash" is distinct from v_org then
      perform app.kassa_flag(true);
      update public.cash_docs set "orgCash" = v_org where id = p_id;
      perform app.kassa_flag(false);
    end if;
  end if;
  -- Hisobdorga avans: hisobot qilinmagan qoldiq bo'lsa — faqat Direktor tasdiqlagan so'rov bo'yicha (hisobdor qulfi prelock'da olingan).
  if v_op = 'out_accountable' and v_was <> 'posted' then
    select c."partyId", c."dirApprovedBy", c."needsDirector" into v_party, v_dir, v_nd from public.cash_docs c where c.id = p_id;
    -- F2.6b: so'rovdan keyin avans hisoboti muddati o'tgan bo'lsa (bloklash yoqilgan) — pul berilmaydi (so'rov bekor qilinadi)
    if app.kassa_adv_block() then
      v_late := app.kassa_acc_late(v_party);
      if v_late is not null then
        raise exception 'Hisobdorda % dan beri hisobot qilinmagan avans bor (avans hisoboti muddati — % ish kuni o''tgan): yangi avans berilmaydi — so''rovni bekor qiling; avval avans hisoboti yoki qaytim (bloklash — «⚙ Sozlamalar»)',
          to_char(v_late, 'DD.MM.YYYY'), app.kassa_adv_days() using errcode = 'P0001', hint = 'kassa:adv_overdue';
      end if;
    end if;
    v_open := app.kassa_acc_open(v_party);
    if v_open > 0 and v_dir is null then
      -- So'rov yozilganda qoldiq yo'q edi (Direktorga bormagan), keyin boshqa avans berilgan — yangi so'rov Direktorga boradi.
      raise exception 'Hisobdorda oldingi avans bo''yicha hisobot qilinmagan qoldiq bor (% so''m): avval avans hisoboti yoki qaytim; istisno — Direktor tasdig''i bilan%', v_open,
        case when coalesce(v_nd, false) then '' else ' (bu so''rov Direktorga bormagan: uni bekor qilib, qaytadan yozing — yangi so''rov Direktor tasdig''iga boradi)' end
        using errcode = '42501', hint = 'kassa:acc_open';
    end if;
  end if;
  perform app.kassa_flag(true);
  -- Qaytarish: faktura qismining hisobvarag'i (4010 — boshlangan davr / 6310 — kelgusi oy) pul berilayotgan kunga ko'ra (acc-7)
  if v_op = 'out_refund' and v_was = 'approved' then perform app.kassa_refund_resplit(p_id, v_uid); end if;
  v_doc := app.kassa_doc_post(p_id, v_uid);
  if v_was <> 'posted' and v_op in ('out_refund', 'out_advance', 'out_expense', 'in_acc_return', 'in_staff_return', 'in_damage_repay', 'out_overspend') then
    perform app.kassa_link_paid(p_id, v_uid);
  end if;
  perform app.kassa_flag(false);
  return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', v_was = 'posted');
end $$;
revoke all on function public.kassa_doc_pay(text) from public, anon;
grant execute on function public.kassa_doc_pay(text) to authenticated;

-- ---------- Shu kunning o'zida bekor qilish (raqam saqlanadi) ----------
--   Kassir — faqat o'zi o'tkazgan hujjatni; Moliya menejeri, buxgalter, Direktor — istalganini. Kun yopilgan bo'lsa — yo'q.
--   Naqd o'quv to'lovi orderi (in_tuition) bekor qilinsa — to'lovning o'zi ham teskari qilinadi (kassa-pay.sql:
--   app.tuition_reverse_core): fakturalar va avans to'lovdan OLDINGI holatga qaytadi, to'lov «bekor qilingan» bo'ladi, ota-onaga
--   hali yuborilmagan xabarnoma to'xtatiladi. Faqat shu to'lovdan keyin o'quvchi bo'yicha boshqa pul harakati bo'lmagan bo'lsa.
--   Naqd maosh (out_salary), ish haqi avansi (out_advance), xarajat (out_expense) va xodim qaytargan pul (in_staff_return) orderi
--   bekor qilinsa — bog'langan yozuv (maosh to'lovi, avans, «Buxgalteriya»dagi xarajat, manfiy avans / maosh yozuvi) ham olib
--   tashlanadi (kassa-links.sql: app.kassa_link_void; vedomost shu orada tasdiqlangan yoki qaytgan maosh qayta berilgan bo'lsa — rad;
--   avans / maosh orderidan kassaga qaytim yozilgan va bekor qilinsa oy avansi / berilgan maosh manfiy bo'lib qolsa — rad, avval qaytim).
--   Hisobdorga avans (out_accountable) — undan avans hisoboti yoki qaytim yozilgan bo'lsa (bekor qilinsa qoldiq manfiy bo'lardi)
--   bekor qilinmaydi: avval o'sha hisobot yoki qaytim bekor qilinadi (hisobdor qulfi ostida, pul berish va avans hisoboti bilan bir navbat).
--   Qaytarish orderi (out_refund) bekor qilinmaydi. Smena topshirish kutilayotganda (state-6) — bekor qilinmaydi (kassa:handover_pending).
--   g6v-2: qabul qilingan smena topshirish sanashiga kirgan orderni (topshirish yozilgan paytdagi raqamgacha) kassir bekor qilmaydi —
--   2-ro'yxat yoki Direktor bekor qiladi (kassa:void_counted). g6v-1: bekor qilgan xodim kassa egasi bo'lmasa — kunning «boshqalar»
--   ro'yxatiga (kamomad bo'yicha standart javobgar bo'lmaydi).
create or replace function public.kassa_doc_void(p_id text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_desk text; v_doc public.cash_docs%rowtype; v_day public.cash_days%rowtype;
        v_reason text := left(btrim(coalesce(p_reason, '')), 500); v_bal numeric; v_op text; v_src text; v_party text; v_tuition boolean;
        v_open numeric;
begin
  if not (app.kassa_operator() or app.fin_list2() or app.is_admin()) then
    raise exception 'Ruxsat yo''q' using errcode = '42501';
  end if;
  if length(v_reason) < 5 then raise exception 'Bekor qilish sababini yozing' using errcode = '22023', hint = 'kassa:reason'; end if;
  select c.desk, c.op, c."sourceTable", c."partyId" into v_desk, v_op, v_src, v_party from public.cash_docs c where c.id = p_id;
  if v_desk is null then raise exception 'Hujjat topilmadi' using errcode = '22023', hint = 'kassa:not_found'; end if;
  v_tuition := (v_op = 'in_tuition' and v_src = 'payments');
  -- Qulf tartibi: o'quvchi bo'yicha navbat (L1) kassa qulfidan (L4) OLDIN — yangi to'lov bilan o'zaro qulflanish bo'lmasin.
  if v_tuition then perform pg_advisory_xact_lock(hashtext('iqror_pay:' || coalesce(v_party, ''))); end if;
  -- Hisobdor qulfi (hisobdorga avans, qaytim) va maosh / avans navbati (xodim qaytargan pul, avans va naqd maosh orderi) — pul berish /
  --   qabul qilishdagi tartibda (S → P → L4)
  if v_op in ('out_accountable', 'in_acc_return', 'in_staff_return', 'out_advance', 'out_salary', 'out_overspend') then perform app.kassa_link_prelock(p_id); end if;
  perform app.kassa_lock_desk(v_desk);
  select * into v_doc from public.cash_docs c where c.id = p_id for update;
  if v_doc.status = 'void' then return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', true); end if;
  if v_doc.status <> 'posted' or v_doc.form not in ('KO1', 'KO2') then
    raise exception 'Faqat o''tkazilgan kassa orderi bekor qilinadi (holati: %)', v_doc.status using errcode = 'P0001', hint = 'kassa:bad_status';
  end if;
  if v_doc."isSystem" then
    raise exception 'Sanash farqi hujjati alohida bekor qilinmaydi (Direktor kunni qayta ochadi)' using errcode = '42501', hint = 'kassa:system_doc';
  end if;
  perform app.kassa_handover_block(v_desk);   -- state-6: smena topshirish qabul qilinmagan — kassa qoldig'i o'zgarmasin
  if v_doc."sourceTable" is not null and not v_tuition and v_doc.op <> 'out_salary' then
    raise exception 'Bu hujjat bekor qilinmaydi (qaytarish orderi — xato bo''lsa, pulni yangi to''lov sifatida qayta qabul qiling)' using errcode = '42501', hint = 'kassa:linked_doc';
  end if;
  if not (app.fin_list2() or app.is_admin()) and v_doc."postedBy" is distinct from v_uid then
    raise exception 'Kassir faqat o''zi o''tkazgan hujjatni bekor qiladi' using errcode = '42501', hint = 'kassa:not_own';
  end if;
  select * into v_day from public.cash_days d where d.id = v_doc."dayId";
  if v_day.status <> 'open' then
    raise exception 'Kun yopilgan — hujjat bekor qilinmaydi (Direktor kunni qayta ochadi yoki buxgalter storno qiladi)' using errcode = 'P0001', hint = 'kassa:day_closed';
  end if;
  -- g6v-2: smena topshirishda sanalgan order (qabul qilingan topshirish yozilgan paytdagi raqamgacha — cash_handovers."lastKo1" / "lastKo2")
  --   kassir tomonidan bekor qilinmaydi: sanash uni hisobga olgan, bekor qilinsa yangi kassa egasining qoldig'i uning ishtirokisiz o'zgarardi
  if not (app.fin_list2() or app.is_admin())
     and exists (select 1 from public.cash_handovers h where h."dayId" = v_day.id and h.status = 'accepted'
                    and v_doc.no <= coalesce(case when v_doc.form = 'KO1' then h."lastKo1" else h."lastKo2" end, 0)) then
    raise exception 'Bu order smena topshirishda sanalgan (topshirish-qabul dalolatnomasiga kirgan) — kassir uni bekor qilmaydi. Xato bo''lsa, moliya menejeri, buxgalter yoki Direktor bekor qiladi; farq kunni yopishda ko''rinadi'
      using errcode = '42501', hint = 'kassa:void_counted';
  end if;
  if v_doc.form = 'KO1' then
    v_bal := app.kassa_day_balance(v_day.id);
    if v_bal < v_doc.amount then
      raise exception 'Bekor qilinsa kassa qoldig''i manfiy bo''lib qoladi (qoldiq % so''m)', v_bal using errcode = 'P0001', hint = 'kassa:negative';
    end if;
  end if;
  -- Hisobdorga avans: hisobdordagi qoldiq (shu avans bilan) avansdan kam bo'lsa — undan hisobot yoki qaytim yozilgan (state-5)
  if v_doc.op = 'out_accountable' then
    v_open := app.kassa_acc_open(v_doc."partyId", v_doc.desk);
    if v_open - v_doc.amount < 0 then
      raise exception 'Bu avans bo''yicha avans hisoboti yoki qaytim yozilgan (hisobdordagi qoldiq % so''m, avans % so''m): bekor qilinsa qoldiq manfiy bo''ladi — avval o''sha hisobot yoki qaytimni bekor qiling',
        v_open, v_doc.amount using errcode = 'P0001', hint = 'kassa:acc_used';
    end if;
  end if;
  perform app.kassa_flag(true);
  -- g6v-1: kassa egasidan boshqa xodim orderni bekor qildi (kassa egasining qoldig'i uning ishtirokisiz o'zgardi) — kunning «boshqalar» ro'yxatiga
  update public.cash_days set "othersUids" = "othersUids" || v_uid
   where id = v_day.id and "cashierUid" is distinct from v_uid and not (v_uid = any ("othersUids"));
  if v_tuition then perform app.tuition_reverse_core(p_id, v_uid, v_reason); end if;
  if v_doc.op in ('out_salary', 'out_advance', 'out_expense', 'in_staff_return') then perform app.kassa_link_void(p_id, v_uid, v_reason); end if;
  update public.cash_docs set status = 'void', "voidedBy" = v_uid, "voidedAt" = now(), "voidReason" = v_reason where id = p_id;
  perform app.kassa_flag(false);
  return app.kassa_doc_json(p_id) || jsonb_build_object('ok', true, 'dup', false, 'balance', app.kassa_day_balance(v_day.id));
end $$;
revoke all on function public.kassa_doc_void(text, text) from public, anon;
grant execute on function public.kassa_doc_void(text, text) to authenticated;

notify pgrst, 'reload schema';
