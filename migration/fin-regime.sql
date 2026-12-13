\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-regime.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F6.5 (reliz 56): B REJIMGA O'TISH RO'YXATI. Reja: «B rejimga o'tish ro'yxati»; qabul mezoni: «3 toza yopilish + yozma rozilik»
--   (FD-43; FD-03: «A: tizim hujjatlari + boshqaruv bosh kitobi, statutor registrlar buxgalterda; B — 3 toza yopilish + rozilik + ERI
--   yoki imzolangan nusxalardan keyin»).
--
--   Ro'yxat uch banddan iborat, uchalasi ham tizim ma'lumotidan jonli hisoblanadi:
--     clean3  — oxirgi 3 ta qulflangan bosh kitob oyi «toza»: qulflangandan keyin hech qachon qayta ochilmagan (gl_periods o'zgarishlar
--               jurnalida status locked → open yo'q). Oylar ketma-ket qulflanadi (fin_gl_period_lock), shuning uchun oxirgi qulflangan
--               oydan orqaga qayta ochilmaganlar sanaladi; kamida 3 ta kerak.
--     signs   — shu 3 oydagi har yopilgan kassa kuni varag'i (KO-4, sinov kassalari kirmaydi) joriy usul bo'yicha to'liq imzolangan
--               (F6.2: qog'oz — asl nusxa imzosi, ERI usulida — ikki ERI imzosi). FD-03: «ERI yoki imzolangan nusxalar».
--     consent — buxgalterning yozma roziligi qayd etilgan: hujjat sanasi, raqami / nomi, kim imzolagani (qog'oz hujjat maktabda turadi;
--               tizim faqat qaydni saqlaydi). Qaydni Direktor yoki buxgalter kiritadi.
--   B ga o'tkazish — faqat Direktor va faqat uchala band bajarilganda. A ga qaytish — Direktor, sabab bilan (har doim mumkin).
--   B rejimda band keyin buzilsa (masalan oy qayta ochilsa), rejim avtomatik o'zgarmaydi — ekran «shart endi bajarilmayapti» deb ko'rsatadi.
--   Rejim belgisi faqat qayd: hisobot va eksportlar (F4.9, F5.1) ikkala rejimda bir xil ishlaydi.
-- =====================================================================================================================

create table if not exists public.fin_regime (
  id              text primary key check (id = 'main'),
  mode            text not null default 'A' check (mode in ('A', 'B')),
  "consentOn"     date,
  "consentDoc"    text not null default '' check (length("consentDoc") <= 200),
  "consentBy"     text not null default '' check (length("consentBy") <= 120),
  "consentNote"   text not null default '' check (length("consentNote") <= 300),
  "consentById"   text,
  "consentByName" text not null default '',
  "consentAt"     timestamptz,
  "modeNote"      text not null default '' check (length("modeNote") <= 300),
  "modeById"      text,
  "modeByName"    text not null default '',
  "modeAt"        timestamptz,
  constraint fin_regime_consent_chk check (("consentOn" is null) = ("consentAt" is null)),
  constraint fin_regime_b_chk check (mode = 'A' or "consentOn" is not null)
);

do $$ begin
  alter table public.fin_regime enable row level security;
  revoke all on table public.fin_regime from public, anon, authenticated;
  grant select on table public.fin_regime to authenticated;
  grant all on table public.fin_regime to service_role;
  drop policy if exists fin_regime_sel on public.fin_regime;
  create policy fin_regime_sel on public.fin_regime for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_regime_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Ish rejimi yozuvi o''chirilmaydi' using errcode = '42501', hint = 'fin:regime_rpc_only';
  end if;
  if coalesce(current_setting('iqror.fin_regime_rpc', true), '') <> '1' then
    raise exception 'Ish rejimi faqat uning funksiyasi orqali o''zgaradi' using errcode = '42501', hint = 'fin:regime_rpc_only';
  end if;
  return new;
end $$;
revoke all on function app.fin_regime_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_regime_guard on public.fin_regime;
create trigger trg_fin_regime_guard before insert or update or delete on public.fin_regime for each row execute function app.fin_regime_guard();
select app.chlog_attach('fin_regime', 'mode,consentOn,consentDoc,consentBy,modeNote');

-- Qulflangan oylar (yangisidan eskisiga) va «toza» ketma-ketlik: {months: [{month, lockedAt, lockedByName, reopens, clean}], streak: [..]}.
create or replace function app.fin_regime_clean() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare r record; v_rows jsonb := '[]'::jsonb; v_streak jsonb := '[]'::jsonb; v_run boolean := true;
begin
  for r in
    select p.id, p."lockedAt", p."lockedByName",
           (select count(*)::int from public.change_log c
             where c.tbl = 'gl_periods' and c.row_id = p.id
               and c.changes -> 'status' ->> 0 = 'locked' and c.changes -> 'status' ->> 1 = 'open') as reopens
      from public.gl_periods p where p.status = 'locked' order by p.id desc
  loop
    if r.reopens > 0 then v_run := false; end if;
    if v_run then v_streak := v_streak || to_jsonb(r.id); end if;
    v_rows := v_rows || jsonb_build_array(jsonb_build_object('month', r.id, 'lockedAt', r."lockedAt", 'lockedByName', r."lockedByName",
      'reopens', r.reopens, 'clean', r.reopens = 0));
  end loop;
  return jsonb_build_object('months', v_rows, 'streak', v_streak);
end $$;
revoke all on function app.fin_regime_clean() from public, anon, authenticated;

-- Ro'yxat: {items: [clean3, signs, consent], ready, missing[]}.
create or replace function app.fin_regime_check() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_cl jsonb := app.fin_regime_clean(); v_m text[]; v_n int; v_days jsonb; v_reg public.fin_regime%rowtype;
  v_items jsonb := '[]'::jsonb; v_miss text[] := '{}'; v_ok boolean;
begin
  select coalesce(array_agg(x order by x desc), '{}') into v_m
    from (select x from jsonb_array_elements_text(v_cl -> 'streak') x order by x desc limit 3) s;
  v_ok := cardinality(v_m) >= 3;
  if not v_ok then v_miss := array_append(v_miss, 'clean3'); end if;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'clean3', 'ok', v_ok, 'n', jsonb_array_length(v_cl -> 'streak'), 'need', 3,
    'months', to_jsonb(v_m), 'locked', v_cl -> 'months'));
  -- KO-4 imzolari shu oylarda (oylar yo'q bo'lsa — tekshiriladigan kun yo'q, band ham bajarilmagan hisoblanadi)
  select count(*)::int, coalesce(jsonb_agg(jsonb_build_object('dayId', z.id, 'desk', z.desk, 'day', z.day, 'state', z.st) order by z.day, z.desk)
                                 filter (where z.rn <= 20), '[]'::jsonb)
    into v_n, v_days
    from (select d.id, d.desk, d.day, app.fin_ko4_day(d.id) ->> 'state' as st, row_number() over (order by d.day, d.desk) as rn
            from public.cash_days d join public.cash_desks k on k.id = d.desk
           where d.status <> 'open' and not coalesce(k."isTest", false) and to_char(d.day, 'YYYY-MM') = any(v_m)
             and coalesce(app.fin_ko4_day(d.id) ->> 'state', '') <> 'done') z;
  v_ok := cardinality(v_m) >= 3 and v_n = 0;
  if not v_ok then v_miss := array_append(v_miss, 'signs'); end if;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'signs', 'ok', v_ok, 'n', v_n, 'days', v_days, 'ko4Mode', app.fin_ko4_mode(),
    'checked', cardinality(v_m) >= 3));
  select * into v_reg from public.fin_regime r where r.id = 'main';
  v_ok := v_reg."consentOn" is not null;
  if not v_ok then v_miss := array_append(v_miss, 'consent'); end if;
  v_items := v_items || jsonb_build_array(jsonb_build_object('code', 'consent', 'ok', v_ok));
  return jsonb_build_object('items', v_items, 'ready', cardinality(v_miss) = 0, 'missing', to_jsonb(v_miss));
end $$;
revoke all on function app.fin_regime_check() from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function public.fin_regime_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_reg public.fin_regime%rowtype; v_chk jsonb; v_hist jsonb;
begin
  if app.uid() is null or not app.fin_gl_reader() then
    raise exception 'Ish rejimini Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:regime_rights';
  end if;
  select * into v_reg from public.fin_regime r where r.id = 'main';
  v_chk := app.fin_regime_check();
  select coalesce(jsonb_agg(jsonb_build_object('at', h.at, 'byName', coalesce(h.actor_name, ''), 'changes', h.changes) order by h.at desc, h.id desc), '[]'::jsonb)
    into v_hist
    from (select c.* from public.change_log c where c.tbl = 'fin_regime' order by c.at desc, c.id desc limit 20) h;
  return jsonb_build_object(
    'mode', coalesce(v_reg.mode, 'A'),
    'consent', case when v_reg."consentOn" is null then null else jsonb_build_object('on', v_reg."consentOn", 'doc', v_reg."consentDoc",
      'by', v_reg."consentBy", 'note', v_reg."consentNote", 'byName', v_reg."consentByName", 'at', v_reg."consentAt") end,
    'modeInfo', case when v_reg."modeAt" is null then null else jsonb_build_object('note', v_reg."modeNote", 'byName', v_reg."modeByName", 'at', v_reg."modeAt") end,
    'checks', v_chk -> 'items', 'ready', v_chk -> 'ready', 'missing', v_chk -> 'missing',
    'broken', coalesce(v_reg.mode, 'A') = 'B' and not (v_chk ->> 'ready')::boolean,
    'history', v_hist, 'today', app.fin_today(),
    'canConsent', app.is_admin() or app.is_accountant(), 'canSwitch', app.is_admin());
end $$;
revoke all on function public.fin_regime_state(jsonb) from public, anon;
grant execute on function public.fin_regime_state(jsonb) to authenticated;

-- p: {action: 'consent', consentOn, consentDoc, consentBy, note} | {action: 'consent_clear', note} | {action: 'switch', mode: 'A'|'B', note}.
create or replace function public.fin_regime_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_act text := btrim(coalesce(p ->> 'action', '')); v_note text := btrim(coalesce(p ->> 'note', ''));
  v_reg public.fin_regime%rowtype; v_on date; v_doc text; v_by text; v_mode text; v_chk jsonb; v_prev text; v_found boolean;
begin
  if v_uid is null or not (app.is_admin() or app.is_accountant()) then
    raise exception 'Ish rejimini Direktor (rozilik qaydini buxgalter ham) o''zgartiradi' using errcode = '42501', hint = 'fin:regime_rights';
  end if;
  if v_act not in ('consent', 'consent_clear', 'switch') or length(v_note) > 300 then
    raise exception 'Amal: consent, consent_clear yoki switch; izoh 300 belgigacha' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_fin_regime'));
  select * into v_reg from public.fin_regime r where r.id = 'main' for update;
  v_found := found;
  v_prev := current_setting('iqror.fin_regime_rpc', true);
  perform set_config('iqror.fin_regime_rpc', '1', true);
  if not v_found then
    insert into public.fin_regime (id) values ('main') returning * into v_reg;
  end if;
  if v_act = 'consent' then
    if v_reg.mode = 'B' then
      raise exception 'B rejimda rozilik qaydi o''zgarmaydi — avval A ga qayting' using errcode = '22023', hint = 'fin:regime_mode';
    end if;
    begin
      v_on := (p ->> 'consentOn')::date;
    exception when others then v_on := null; end;
    if v_on is null or v_on > app.fin_today() or v_on < date '2025-01-01' then
      raise exception 'Rozilik hujjati sanasi noto''g''ri (bugundan keyin bo''lmaydi)' using errcode = '22023', hint = 'fin:regime_date';
    end if;
    v_doc := btrim(coalesce(p ->> 'consentDoc', '')); v_by := btrim(coalesce(p ->> 'consentBy', ''));
    if length(v_doc) not between 3 and 200 or length(v_by) not between 3 and 120 then
      raise exception 'Hujjat raqami / nomi (3–200) va imzolagan shaxs (3–120) kerak' using errcode = '22023', hint = 'fin:regime_doc';
    end if;
    update public.fin_regime set "consentOn" = v_on, "consentDoc" = v_doc, "consentBy" = v_by, "consentNote" = v_note,
           "consentById" = v_uid, "consentByName" = app.fin_exp_who(v_uid), "consentAt" = app.fin_now()
     where id = 'main';
  elsif v_act = 'consent_clear' then
    if not app.is_admin() then
      raise exception 'Rozilik qaydini faqat Direktor olib tashlaydi' using errcode = '42501', hint = 'fin:regime_rights';
    end if;
    if v_reg.mode = 'B' then
      raise exception 'B rejimda rozilik qaydi olib tashlanmaydi — avval A ga qayting' using errcode = '22023', hint = 'fin:regime_mode';
    end if;
    if length(v_note) < 5 then raise exception 'Sababni yozing (5 belgidan)' using errcode = '22023', hint = 'fin:regime_note'; end if;
    update public.fin_regime set "consentOn" = null, "consentDoc" = '', "consentBy" = '', "consentNote" = v_note,
           "consentById" = v_uid, "consentByName" = app.fin_exp_who(v_uid), "consentAt" = null
     where id = 'main';
  else
    if not app.is_admin() then
      raise exception 'Ish rejimini faqat Direktor o''tkazadi' using errcode = '42501', hint = 'fin:regime_rights';
    end if;
    v_mode := btrim(coalesce(p ->> 'mode', ''));
    if v_mode not in ('A', 'B') then raise exception 'Rejim: A yoki B' using errcode = '22023', hint = 'fin:bad_input'; end if;
    if v_mode <> v_reg.mode then
      if v_mode = 'B' then
        v_chk := app.fin_regime_check();
        if not (v_chk ->> 'ready')::boolean then
          raise exception 'B rejimga o''tib bo''lmaydi: %', (select string_agg(x, ', ') from jsonb_array_elements_text(v_chk -> 'missing') x)
            using errcode = '22023', hint = 'fin:regime_not_ready';
        end if;
      elsif length(v_note) < 5 then
        raise exception 'A ga qaytish sababini yozing (5 belgidan)' using errcode = '22023', hint = 'fin:regime_note';
      end if;
      update public.fin_regime set mode = v_mode, "modeNote" = v_note, "modeById" = v_uid, "modeByName" = app.fin_exp_who(v_uid), "modeAt" = app.fin_now()
       where id = 'main';
    end if;
  end if;
  perform set_config('iqror.fin_regime_rpc', coalesce(v_prev, ''), true);
  return public.fin_regime_state('{}'::jsonb);
end $$;
revoke all on function public.fin_regime_save(jsonb) from public, anon;
grant execute on function public.fin_regime_save(jsonb) to authenticated;

notify pgrst, 'reload schema';
