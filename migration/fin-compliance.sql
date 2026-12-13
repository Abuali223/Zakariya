\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-compliance.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F5.6 (reliz 51): MUVOFIQLIK TAQVIMI VA ESLATMALAR. Reja: «Muvofiqlik taqvimi va eslatmalar»; qabul mezoni: «Direktor va MM ko'radi».
--
--   Taqvim — rejadagi qonunchilik nazorat ro'yxati (§7, CL-*) va davrni yopish tartibidan (§4.12) takrorlanadigan majburiyatlar:
--     gl_close      — bosh kitob oyini yopish (MC-1 … MC-13), keyingi oyning 5-maktab ish kunigacha [§4.12]; AVTOMATIK: oy qulflangan
--                     bo'lsa (gl_periods.status = 'locked') bajarilgan, qo'lda belgilanmaydi.
--     payroll_tax   — maosh soliqlari va INPS reyestri, keyingi oyning 15-sanasigacha [CL-21; SK 381, 405-modda; ro'yxat 3577].
--     kassa_inv     — kassa oylik komissiya inventarizatsiyasi (INV-16), oyning oxirgi maktab ish kuni [CL-13; BHMS 19].
--     food_inv      — choraklik oziq-ovqat inventarizatsiyasi, chorak oxirgi kuni [CL-15; BHMS 19, 5-band].
--     year_count    — yil yakuni: 30-dekabr komissiya sanashi va qog'oz daftarlarni yopish dalolatnomasi (006) [§4.12].
--     annual_inv    — yillik inventarizatsiya (asosiy vositalar, materiallar, hisob-kitoblar, blankalar), 31-dekabrgacha [§4.12].
--     ko4_book      — KO-4 kitobini tikish (muqova, varaqlar soni guvohnomasi), keyingi yil 15-yanvargacha — ICHKI muddat [§4.12, F2.12].
--     annual_report — yillik moliyaviy hisobot (kichik bo'lmasa 1–4-shakl), keyingi yil 1-martgacha [CL-25; 181-buyruq].
--   Har band davri: oy (YYYY-MM), chorak (YYYY-QN) yoki yil (YYYY); davrlar bosh kitob boshlangan oydan (app.fin_gl_start()).
--   Holat: done (bajarildi — kim, qachon, izoh), skip (bu davrda taalluqli emas — sabab majburiy), aks holda: overdue (muddat o'tgan),
--   soon (7 kun ichida), upcoming (keyinroq). Eslatma: fin_cal_state → overdue va soon soni («Buxgalteriya» tugmasida belgi).
--   Huquq: ko'rish va belgilash — Direktor, Moliya menejeri, buxgalter (app.fin_gl_reader()); belgini bekor qilish — o'sha.
--   Jadval fin_cal_marks faqat RPC orqali (iqror.fin_cal_rpc bayrog'i va trg_fin_cal_guard).
-- =====================================================================================================================

create table if not exists public.fin_cal_marks (
  id          text primary key check (id ~ '^cm_[0-9a-f]{32}$'),
  code        text not null check (code ~ '^[a-z0-9_]{2,40}$'),
  period      text not null check (period ~ '^20[0-9]{2}(-(0[1-9]|1[0-2]|Q[1-4]))?$'),
  status      text not null check (status in ('done', 'skip')),
  note        text not null default '' check (length(note) <= 300),
  "byId"      text,
  "byName"    text not null default '',
  at          timestamptz not null default now(),
  constraint fin_cal_marks_uq unique (code, period),
  constraint fin_cal_marks_skip_chk check (status <> 'skip' or length(btrim(note)) >= 5)
);

do $$ begin
  alter table public.fin_cal_marks enable row level security;
  revoke all on table public.fin_cal_marks from public, anon, authenticated;
  grant select on table public.fin_cal_marks to authenticated;
  grant all on table public.fin_cal_marks to service_role;
  drop policy if exists fin_cal_marks_sel on public.fin_cal_marks;
  create policy fin_cal_marks_sel on public.fin_cal_marks for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_cal_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if coalesce(current_setting('iqror.fin_cal_rpc', true), '') <> '1' then
    raise exception 'Muvofiqlik taqvimi belgilari faqat uning funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:cal_rpc_only';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke all on function app.fin_cal_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_cal_guard on public.fin_cal_marks;
create trigger trg_fin_cal_guard before insert or update or delete on public.fin_cal_marks for each row execute function app.fin_cal_guard();
select app.chlog_attach('fin_cal_marks', 'code,period,status,note,byId');

-- ---------- Katalog ----------
-- freq: month | quarter | year; legal: muddat qonunchilikdan (true) yoki ichki (false); auto: holat tizimdan.
create or replace function app.fin_cal_items() returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select '[
    {"code":"gl_close","freq":"month","legal":false,"auto":true,"title":"Bosh kitob oyini yopish (MC-1 … MC-13) va qulf","rule":"keyingi oyning 5-maktab ish kuni","source":"Reja §4.12"},
    {"code":"payroll_tax","freq":"month","legal":true,"auto":false,"title":"Maosh soliqlari va INPS reyestri","rule":"keyingi oyning 15-sanasi","source":"CL-21: SK 381, 405-modda; ro''yxat 3577"},
    {"code":"kassa_inv","freq":"month","legal":true,"auto":false,"title":"Kassa oylik komissiya inventarizatsiyasi (INV-16)","rule":"oyning oxirgi maktab ish kuni","source":"CL-13: BHMS 19, 5, 8-band"},
    {"code":"food_inv","freq":"quarter","legal":true,"auto":false,"title":"Choraklik oziq-ovqat inventarizatsiyasi","rule":"chorakning oxirgi kuni","source":"CL-15: BHMS 19, 5-band"},
    {"code":"year_count","freq":"year","legal":false,"auto":false,"title":"Yil yakuni: komissiya sanashi va qog''oz daftarlarni yopish dalolatnomasi","rule":"30-dekabr","source":"Reja §4.12"},
    {"code":"annual_inv","freq":"year","legal":true,"auto":false,"title":"Yillik inventarizatsiya (asosiy vositalar, materiallar, hisob-kitoblar, blankalar)","rule":"31-dekabr","source":"Reja §4.12; BHMS 19"},
    {"code":"ko4_book","freq":"year","legal":false,"auto":false,"title":"KO-4 kitobini tikish (muqova, varaqlar soni guvohnomasi)","rule":"keyingi yil 15-yanvar (ichki muddat)","source":"Reja §4.12; F2.12"},
    {"code":"annual_report","freq":"year","legal":true,"auto":false,"title":"Yillik moliyaviy hisobot (1–4-shakl)","rule":"keyingi yil 1-mart","source":"CL-25: 181-buyruq, 7, 9–10, 13-band"}
  ]'::jsonb
$$;
revoke all on function app.fin_cal_items() from public, anon, authenticated;

-- Davr chegaralari: {from, to}
create or replace function app.fin_cal_range(p_period text) returns jsonb
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare v_from date; v_to date;
begin
  if p_period ~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then v_from := (p_period || '-01')::date; v_to := (v_from + interval '1 month')::date - 1;
  elsif p_period ~ '^20[0-9]{2}-Q[1-4]$' then
    v_from := make_date(left(p_period, 4)::int, (right(p_period, 1)::int - 1) * 3 + 1, 1); v_to := (v_from + interval '3 months')::date - 1;
  elsif p_period ~ '^20[0-9]{2}$' then v_from := make_date(p_period::int, 1, 1); v_to := make_date(p_period::int, 12, 31);
  else return null;
  end if;
  return jsonb_build_object('from', v_from, 'to', v_to);
end $$;
revoke all on function app.fin_cal_range(text) from public, anon, authenticated;

-- Oyning n-maktab ish kuni (yo'q bo'lsa — oxirgi kalendar kuni) va oxirgi maktab ish kuni.
create or replace function app.fin_cal_nth_wd(p_first date, p_n int) returns date
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((app.school_days(p_first, (p_first + interval '1 month')::date - 1) ->> (p_n - 1))::date, (p_first + interval '1 month')::date - 1)
$$;
revoke all on function app.fin_cal_nth_wd(date, int) from public, anon, authenticated;
create or replace function app.fin_cal_last_wd(p_first date) returns date
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select (x #>> '{}')::date from jsonb_array_elements(app.school_days(p_first, (p_first + interval '1 month')::date - 1)) x
                    order by 1 desc limit 1), (p_first + interval '1 month')::date - 1)
$$;
revoke all on function app.fin_cal_last_wd(date) from public, anon, authenticated;

-- Band va davr bo'yicha muddat.
create or replace function app.fin_cal_due(p_code text, p_period text) returns date
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare r jsonb := app.fin_cal_range(p_period); v_from date := (r ->> 'from')::date; v_to date := (r ->> 'to')::date; v_y int := extract(year from v_to)::int;
begin
  return case p_code
    when 'gl_close'      then app.fin_cal_nth_wd(v_to + 1, 5)
    when 'payroll_tax'   then make_date(extract(year from v_to + 1)::int, extract(month from v_to + 1)::int, 15)
    when 'kassa_inv'     then app.fin_cal_last_wd(v_from)
    when 'food_inv'      then v_to
    when 'year_count'    then make_date(v_y, 12, 30)
    when 'annual_inv'    then make_date(v_y, 12, 31)
    when 'ko4_book'      then make_date(v_y + 1, 1, 15)
    when 'annual_report' then make_date(v_y + 1, 3, 1)
  end;
end $$;
revoke all on function app.fin_cal_due(text, text) from public, anon, authenticated;

-- Bandning davrlari: bosh kitob boshlangan oydan; muddati bugundan + p_ahead kungacha bo'lganlar (oxirgi p_back kun ichidagilar va
--   undan eskiroq ochiq qolganlari ham), oy bandlarida ko'pi bilan 24 ta.
create or replace function app.fin_cal_periods(p_freq text, p_until date) returns setof text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case p_freq when 'month' then to_char(g, 'YYYY-MM')
                     when 'quarter' then to_char(g, 'YYYY') || '-Q' || extract(quarter from g)::int
                     else to_char(g, 'YYYY') end
    from generate_series(date_trunc(case p_freq when 'month' then 'month' when 'quarter' then 'quarter' else 'year' end, app.fin_gl_start()::timestamp),
                         p_until::timestamp,
                         case p_freq when 'month' then interval '1 month' when 'quarter' then interval '3 months' else interval '1 year' end) g
$$;
revoke all on function app.fin_cal_periods(text, date) from public, anon, authenticated;

create or replace function app.fin_cal_rights() returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if app.uid() is null or not app.fin_gl_reader() then
    raise exception 'Muvofiqlik taqvimi faqat Direktor, Moliya menejeri va buxgalter uchun' using errcode = '42501', hint = 'fin:cal_rights';
  end if;
end $$;
revoke all on function app.fin_cal_rights() from public, anon, authenticated;

-- Hisob: barcha band davrlari holati bilan. p_soon — «yaqin» chegarasi (kun).
create or replace function app.fin_cal_calc(p_soon int default 7) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_today date := app.fin_today(); v_items jsonb := '[]'::jsonb; it jsonb; v_occ jsonb; v_n_over int := 0; v_n_soon int := 0;
begin
  for it in select x from jsonb_array_elements(app.fin_cal_items()) x loop
    with p as (
      select pr.period, app.fin_cal_due(it ->> 'code', pr.period) as due, (app.fin_cal_range(pr.period) ->> 'to')::date as pto
        from app.fin_cal_periods(it ->> 'freq', v_today) pr(period)
    ), s as (
      select p.*, m.status as mstatus, m.note, m."byName", m.at,
             case when it ->> 'code' = 'gl_close' then (select gp.status = 'locked' from public.gl_periods gp where gp.id = p.period) end as locked
        from p left join public.fin_cal_marks m on m.code = it ->> 'code' and m.period = p.period
    ), t as (
      select s.*, case when s.mstatus is not null then s.mstatus
                       when coalesce(s.locked, false) then 'done'
                       when s.due < v_today then 'overdue'
                       when s.due <= v_today + p_soon then 'soon'
                       else 'upcoming' end as st
        from s
    )
    select coalesce(jsonb_agg(jsonb_build_object('period', t.period, 'due', t.due, 'status', t.st, 'auto', coalesce(t.locked, false) and t.mstatus is null,
                                                 'note', t.note, 'by', t."byName", 'at', t.at,
                                                 'canMark', not coalesce((it ->> 'auto')::boolean, false) and t.pto <= v_today + 31) order by t.due desc), '[]'::jsonb)
      into v_occ
      from t
     where t.st in ('overdue', 'soon') or t.due >= v_today - 400;
    v_n_over := v_n_over + (select count(*) from jsonb_array_elements(v_occ) o where o ->> 'status' = 'overdue');
    v_n_soon := v_n_soon + (select count(*) from jsonb_array_elements(v_occ) o where o ->> 'status' = 'soon');
    v_items := v_items || jsonb_build_array(it || jsonb_build_object('occ', v_occ));
  end loop;
  return jsonb_build_object('today', v_today, 'glStart', app.fin_gl_start(), 'soonDays', p_soon, 'items', v_items, 'overdue', v_n_over, 'soon', v_n_soon);
end $$;
revoke all on function app.fin_cal_calc(int) from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function public.fin_cal_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  perform app.fin_cal_rights();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if exists (select 1 from jsonb_object_keys(p) k where k not in ('brief')) then
    raise exception 'Noma''lum parametr' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if coalesce((p ->> 'brief')::boolean, false) then   -- eslatma belgisi uchun: faqat sonlar
    return (select jsonb_build_object('today', c -> 'today', 'overdue', c -> 'overdue', 'soon', c -> 'soon') from app.fin_cal_calc() c);
  end if;
  return app.fin_cal_calc();
end $$;
revoke all on function public.fin_cal_state(jsonb) from public, anon;
grant execute on function public.fin_cal_state(jsonb) to authenticated;

-- Belgilash: {code, period, status: done | skip | open, note}. open — belgini olib tashlaydi.
create or replace function public.fin_cal_mark(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_code text; v_period text; v_status text; v_note text; it jsonb; v_r jsonb; v_uid text := app.uid(); v_prev text;
begin
  perform app.fin_cal_rights();
  if p is null or jsonb_typeof(p) <> 'object' or exists (select 1 from jsonb_object_keys(p) k where k not in ('code', 'period', 'status', 'note')) then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_code := btrim(coalesce(p ->> 'code', '')); v_period := btrim(coalesce(p ->> 'period', ''));
  v_status := btrim(coalesce(p ->> 'status', '')); v_note := btrim(coalesce(p ->> 'note', ''));
  select x into it from jsonb_array_elements(app.fin_cal_items()) x where x ->> 'code' = v_code;
  if it is null then raise exception 'Taqvimda bunday band yo''q' using errcode = '22023', hint = 'fin:cal_item'; end if;
  if coalesce((it ->> 'auto')::boolean, false) then
    raise exception 'Bu band holati tizimdan olinadi (oy qulflanganda bajarilgan bo''ladi)' using errcode = '22023', hint = 'fin:cal_auto';
  end if;
  if v_status not in ('done', 'skip', 'open') then raise exception 'Holat: done, skip yoki open' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if length(v_note) > 300 then raise exception 'Izoh 300 belgigacha' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if v_status = 'skip' and length(v_note) < 5 then
    raise exception 'Taalluqli emas deb belgilash uchun sabab kerak (kamida 5 belgi)' using errcode = '22023', hint = 'fin:cal_reason';
  end if;
  v_r := app.fin_cal_range(v_period);
  if v_r is null or (it ->> 'freq' = 'month' and v_period !~ '^\d{4}-\d{2}$') or (it ->> 'freq' = 'quarter' and v_period !~ '-Q[1-4]$')
     or (it ->> 'freq' = 'year' and v_period !~ '^\d{4}$') then
    raise exception 'Davr bu bandga mos emas' using errcode = '22023', hint = 'fin:cal_period';
  end if;
  if (v_r ->> 'to')::date < app.fin_gl_start() then
    raise exception 'Taqvim % dan boshlanadi', to_char(app.fin_gl_start(), 'DD.MM.YYYY') using errcode = '22023', hint = 'fin:cal_period';
  end if;
  if (v_r ->> 'to')::date > app.fin_today() + 31 then
    raise exception 'Bu davr hali uzoqda — belgilab bo''lmaydi' using errcode = '22023', hint = 'fin:cal_future';
  end if;
  v_prev := current_setting('iqror.fin_cal_rpc', true);
  perform set_config('iqror.fin_cal_rpc', '1', true);
  if v_status = 'open' then
    delete from public.fin_cal_marks where code = v_code and period = v_period;
  else
    insert into public.fin_cal_marks (id, code, period, status, note, "byId", "byName", at)
    values ('cm_' || md5(v_code || '|' || v_period), v_code, v_period, v_status, v_note, v_uid, app.fin_exp_who(v_uid), app.fin_now())
    on conflict (code, period) do update set status = excluded.status, note = excluded.note, "byId" = excluded."byId",
                                             "byName" = excluded."byName", at = excluded.at;
  end if;
  perform set_config('iqror.fin_cal_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('code', v_code, 'period', v_period, 'status', v_status, 'due', app.fin_cal_due(v_code, v_period));
end $$;
revoke all on function public.fin_cal_mark(jsonb) from public, anon;
grant execute on function public.fin_cal_mark(jsonb) to authenticated;
