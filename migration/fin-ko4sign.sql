\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-ko4sign.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F6.2 (reliz 53): KO-4 (KASSA KITOBI VARAG'I) IMZOLARI — qog'oz va ERI. Reja: «KO-4 ni ERI bilan imzolash»; qabul mezoni:
--   «Qog'oz imzosi to'xtashi mumkin» (FD-43, CL-05: «ERI yoki har kuni imzolangan nusxa» — Nizom 143, 3–5-band; RK-11).
--
--   Har yopilgan kun varag'ini ikki kishi imzolaydi: kassir (kassa operatori) va buxgalter (2-ro'yxat: buxgalter yoki MM). Imzo kun
--   varag'ining joriy nusxasiga (reopenCount) va mazmun iziga (cash_days.hash) bog'lanadi: kun qayta ochilib yopilsa yoki izi o'zgarsa,
--   eski imzo «eskirgan» bo'ladi va varaq qayta imzolanadi.
--     paper — «asl nusxa qog'ozda imzolandi» belgisi (varaqning asl nusxasi chop etilgan bo'lishi shart — kassa_print_mark);
--     eri   — E-IMZO bilan imzolangan PKCS#7 (brauzerda yaratiladi, server saqlaydi). Imzolanadigan matn:
--             «IQROR KO-4|<kassa>|<YYYY-MM-DD>|v<nusxa>|<iz>»; server PKCS#7 ichida aynan shu matn borligini tekshiradi
--             (imzo shu varaqqa tegishli), sertifikat muddatini tekshiradi. Kriptografik tekshiruv (sertifikat zanjiri, OCSP) — E-IMZO
--             serveri ulanganda; hozircha imzo «server tekshirmagan» deb saqlanadi (verified = null). audit 2026-12-15: tekshirilmagan
--             ERI imzosi varaqni to'liq imzolangan qilmaydi (qog'oz usulida — asl nusxa chop etilgan bo'lsa, qog'oz belgisi kabi) va
--             ERI sinov davriga sanalmaydi — ERI usuli va «qog'oz to'xtashi» E-IMZO serveri tekshiruvi ulangach ishlaydi.
--   Usul (fin_ko4_cfg): «paper» (FD-43: hozir) yoki «eri». ERI ga o'tish — faqat Direktor, kamida 3 ta kun ikki ERI imzosi bilan
--   (sinov davri) va izoh bilan; shundan keyin qog'oz imzosi talab qilinmaydi (qog'oz belgisi qabul qilinadi, lekin varaq to'liq imzolangan hisoblanmaydi). Qaytish — Direktor
--   yoki MM. Bir kishi bitta varaqni ikki rolda imzolamaydi. Imzoni olib tashlash — faqat Direktor (izoh bilan, o'zgarishlar jurnalida).
--   E-IMZO API kaliti (iqroacademy.uz domeni uchun) — maktab ma'lumoti; brauzer qismi kalit bo'lmasa «ERI ulanmagan» deydi.
-- =====================================================================================================================

create table if not exists public.fin_ko4_cfg (
  id          text primary key check (id = 'main'),
  mode        text not null default 'paper' check (mode in ('paper', 'eri')),
  note        text not null default '' check (length(note) <= 300),
  "byId"      text,
  "byName"    text not null default '',
  at          timestamptz not null default now()
);

create table if not exists public.fin_ko4_signs (
  id            text primary key check (id ~ '^ks_[0-9a-f]{32}$'),
  "dayId"       text not null references public.cash_days(id),
  version       int not null check (version >= 0),
  "dayHash"     text not null check ("dayHash" ~ '^[0-9a-f]{64}$'),
  role          text not null check (role in ('cashier', 'accountant')),
  method        text not null check (method in ('paper', 'eri')),
  pkcs7         text check (pkcs7 is null or (length(pkcs7) >= 100 and length(pkcs7) <= 65536 and pkcs7 ~ '^[A-Za-z0-9+/=\s]+$')),
  "certSerial"  text check ("certSerial" is null or "certSerial" ~ '^[0-9A-Fa-f]{1,64}$'),
  "certName"    text not null default '' check (length("certName") <= 200),
  "certTin"     text check ("certTin" is null or "certTin" ~ '^[0-9]{9}$|^[0-9]{14}$'),
  "certTo"      date,
  verified      boolean,
  "byId"        text not null,
  "byName"      text not null default '',
  at            timestamptz not null default now(),
  constraint fin_ko4_signs_uq unique ("dayId", version, role),
  constraint fin_ko4_signs_eri_chk check ((method = 'eri') = (pkcs7 is not null) and (method <> 'eri' or ("certSerial" is not null and "certTo" is not null)))
);
drop index if exists public.fin_ko4_signs_day_idx;   -- fin_ko4_signs_uq ("dayId", …) shu ishni bajaradi
-- pkcs7 cheklovi PostgreSQL o'zi chop etadigan (kanonik) ko'rinishda (audit 2026-12-17, R10-5): avvalgi «length(pkcs7) between 100 and
--   65536 and …» ichma-ich AND bo'lib saqlanardi, pg_dump/tiklashdan keyin esa tekis AND bo'lib qaytadi — «create table if not exists»
--   uni hech qachon qayta yozmagani uchun verify-db (7/7) va kassa-checks (23) har deploy'da «ta'rifi farqli» derdi. Ma'nosi aynan
--   o'sha. Har zanjirda qayta yaratiladi (eski, tiklangan yoki qo'lda o'zgartirilgan baza ham toza zanjir bilan bir xil bo'ladi;
--   jadval kichik — tekshiruv bir zumda, qulf yuqoridagi siyosat bilan bir xil).
alter table public.fin_ko4_signs drop constraint if exists fin_ko4_signs_pkcs7_check;
alter table public.fin_ko4_signs add constraint fin_ko4_signs_pkcs7_check
  check (pkcs7 is null or (length(pkcs7) >= 100 and length(pkcs7) <= 65536 and pkcs7 ~ '^[A-Za-z0-9+/=\s]+$'));

do $$ begin
  alter table public.fin_ko4_cfg enable row level security;
  alter table public.fin_ko4_signs enable row level security;
  revoke all on table public.fin_ko4_cfg, public.fin_ko4_signs from public, anon, authenticated;
  grant select on table public.fin_ko4_cfg, public.fin_ko4_signs to authenticated;
  grant all on table public.fin_ko4_cfg, public.fin_ko4_signs to service_role;
  drop policy if exists fin_ko4_cfg_sel on public.fin_ko4_cfg;
  create policy fin_ko4_cfg_sel on public.fin_ko4_cfg for select using (app.is_admin() or app.fin_list2());
  drop policy if exists fin_ko4_signs_sel on public.fin_ko4_signs;
  create policy fin_ko4_signs_sel on public.fin_ko4_signs for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_ko4_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if coalesce(current_setting('iqror.fin_ko4_rpc', true), '') <> '1' then
    raise exception 'KO-4 imzolari faqat o''z funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:ko4_rpc_only';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke all on function app.fin_ko4_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_ko4_guard on public.fin_ko4_cfg;
create trigger trg_fin_ko4_guard before insert or update or delete on public.fin_ko4_cfg for each row execute function app.fin_ko4_guard();
drop trigger if exists trg_fin_ko4_guard on public.fin_ko4_signs;
create trigger trg_fin_ko4_guard before insert or update or delete on public.fin_ko4_signs for each row execute function app.fin_ko4_guard();
select app.chlog_attach('fin_ko4_cfg', 'mode,note,byId');
select app.chlog_attach('fin_ko4_signs', 'dayId,version,role,method,certSerial,byId');

-- Joriy usul.
create or replace function app.fin_ko4_mode() returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select c.mode from public.fin_ko4_cfg c where c.id = 'main'), 'paper')
$$;
revoke all on function app.fin_ko4_mode() from public, anon, authenticated;

-- Imzolanadigan matn (brauzer ham aynan shuni imzolaydi).
create or replace function app.fin_ko4_payload(p_day_id text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select 'IQROR KO-4|' || d.desk || '|' || to_char(d.day, 'YYYY-MM-DD') || '|v' || d."reopenCount" || '|' || coalesce(d.hash, '')
    from public.cash_days d where d.id = p_day_id
$$;
revoke all on function app.fin_ko4_payload(text) from public, anon, authenticated;

-- Kunning joriy nusxasidagi imzo holati: 'done' (ikki rol, usulga mos), 'partial', 'none'.
--   audit 2026-12-15 (A8-F9): server kriptografik tekshirmagan ERI imzosi (verified = null — hozir hammasi shunday: server faqat PKCS#7
--   ichida matn borligini tekshiradi, sertifikat ma'lumotini mijoz beradi) haqiqiy ERI hisoblanmaydi — qog'oz belgisi kabi: faqat qog'oz
--   usulida va varaqni kassa operatori yoki Direktor chop etgan bo'lsa (cash_prints."byOp"; egasi, 2026-12-24 — asl / nusxa sanadan) (CL-05: «ERI yoki har kuni imzolangan nusxa»); ERI usulida va sinov davrida
--   (app.fin_ko4_eri_days) faqat tekshirilgan (verified = true) imzo; verified = false — hech qachon.
create or replace function app.fin_ko4_day(p_day_id text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_d public.cash_days%rowtype; v_mode text := app.fin_ko4_mode(); v_signs jsonb; v_ok int; v_any int; v_orig boolean; v_old int;
begin
  select * into v_d from public.cash_days d where d.id = p_day_id;
  if not found then return null; end if;
  v_orig := exists (select 1 from public.cash_prints x where x."dayId" = v_d.id and x.kind = 'book' and x.version = v_d."reopenCount" and coalesce(x."byOp", x.mode <> 'copy'));
  select coalesce(jsonb_object_agg(s.role, jsonb_build_object('method', s.method, 'byId', s."byId", 'byName', s."byName", 'at', s.at,
                    'certName', s."certName", 'certTo', s."certTo", 'verified', s.verified, 'stale', s."dayHash" is distinct from v_d.hash)), '{}'::jsonb),
         count(*) filter (where s."dayHash" = v_d.hash
                            and ((s.method = 'eri' and s.verified is true)
                                 or (v_mode = 'paper' and (s.method = 'paper' or (s.method = 'eri' and s.verified is null and v_orig))))),
         count(*)
    into v_signs, v_ok, v_any
    from public.fin_ko4_signs s where s."dayId" = v_d.id and s.version = v_d."reopenCount";
  select count(*) into v_old from public.fin_ko4_signs s where s."dayId" = v_d.id and s.version < v_d."reopenCount";
  return jsonb_build_object('dayId', v_d.id, 'desk', v_d.desk, 'day', v_d.day, 'status', v_d.status, 'version', v_d."reopenCount",
    'printed', v_orig, 'signs', v_signs, 'replaced', v_old,
    'state', case when v_d.status = 'open' then 'open' when v_ok >= 2 then 'done' when v_any > 0 then 'partial' else 'none' end,
    'payload', app.fin_ko4_payload(v_d.id));
end $$;
revoke all on function app.fin_ko4_day(text) from public, anon, authenticated;

-- ERI sinov davri: joriy nusxasi ikki ERI imzosi (iz mos) bilan yopilgan kunlar soni (sinov kassalari hisobga olinmaydi).
--   audit 2026-12-15 (A8-F9): faqat server tekshirgan (verified = true) imzolar — tekshirilmagan PKCS#7 ni istalgan matn bilan yasash mumkin
create or replace function app.fin_ko4_eri_days() returns int
language sql stable security definer set search_path = public, app, pg_temp as $$
  select count(*)::int from public.cash_days d join public.cash_desks k on k.id = d.desk
   where d.status <> 'open' and not coalesce(k."isTest", false)
     and (select count(*) from public.fin_ko4_signs s
           where s."dayId" = d.id and s.version = d."reopenCount" and s.method = 'eri' and s.verified is true and s."dayHash" = d.hash) >= 2
$$;
revoke all on function app.fin_ko4_eri_days() from public, anon, authenticated;

-- O'qish: oy (YYYY-MM, bo'sh — joriy) bo'yicha yopilgan kunlar va imzolar.
create or replace function public.fin_ko4_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text := nullif(btrim(coalesce(p ->> 'month', '')), ''); v_from date; v_to date; v_desk text := nullif(btrim(coalesce(p ->> 'desk', '')), '');
        v_days jsonb;
begin
  if app.uid() is null or not (app.kassa_reader()) then
    raise exception 'KO-4 imzolari kassa va moliya xodimlari uchun' using errcode = '42501', hint = 'fin:ko4_rights';
  end if;
  if v_m is null then v_from := date_trunc('month', app.fin_today())::date;
  elsif v_m !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then raise exception 'Oy: YYYY-MM' using errcode = '22023', hint = 'fin:bad_input';
  else v_from := (v_m || '-01')::date; end if;
  v_to := (v_from + interval '1 month')::date - 1;
  select coalesce(jsonb_agg(app.fin_ko4_day(d.id) order by d.day, d.desk), '[]'::jsonb) into v_days
    from public.cash_days d join public.cash_desks k on k.id = d.desk
   where d.day between v_from and v_to and d.status <> 'open' and not coalesce(k."isTest", false)
     and (v_desk is null or d.desk = v_desk);
  return jsonb_build_object('month', to_char(v_from, 'YYYY-MM'), 'mode', app.fin_ko4_mode(),
    'cfg', (select jsonb_build_object('note', c.note, 'byName', c."byName", 'at', c.at) from public.fin_ko4_cfg c where c.id = 'main'),
    'eriDays', app.fin_ko4_eri_days(), 'eriNeed', 3,
    'canCashier', app.kassa_operator(), 'canAcct', app.fin_list2(), 'canCfg', app.is_admin() or app.is_finance_mgr(), 'canClear', app.is_admin(),
    'days', v_days,
    'summary', jsonb_build_object('days', jsonb_array_length(v_days),
      'done', (select count(*) from jsonb_array_elements(v_days) e where e ->> 'state' = 'done'),
      'partial', (select count(*) from jsonb_array_elements(v_days) e where e ->> 'state' = 'partial'),
      'none', (select count(*) from jsonb_array_elements(v_days) e where e ->> 'state' = 'none'),
      'stale', (select count(*) from jsonb_array_elements(v_days) e, jsonb_each(e -> 'signs') s where (s.value ->> 'stale')::boolean)));
end $$;
revoke all on function public.fin_ko4_state(jsonb) from public, anon;
grant execute on function public.fin_ko4_state(jsonb) to authenticated;

-- Imzolash: {dayId, role cashier|accountant, method paper|eri, hash, pkcs7?, cert?: {serial, name, tin, validTo}} yoki
--   {dayId, role, clear: true, reason} (faqat Direktor).
create or replace function public.fin_ko4_sign(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_d public.cash_days%rowtype; v_role text := btrim(coalesce(p ->> 'role', '')); v_method text := btrim(coalesce(p ->> 'method', ''));
        v_hash text := lower(btrim(coalesce(p ->> 'hash', ''))); v_pk text := nullif(btrim(coalesce(p ->> 'pkcs7', '')), ''); v_c jsonb := coalesce(p -> 'cert', '{}'::jsonb);
        v_clear boolean; v_reason text := btrim(coalesce(p ->> 'reason', '')); v_serial text; v_name text; v_tin text; v_to date; v_raw bytea; v_prev text;
begin
  if v_uid is null or not app.kassa_reader() then
    raise exception 'KO-4 imzolari kassa va moliya xodimlari uchun' using errcode = '42501', hint = 'fin:ko4_rights';
  end if;
  begin v_clear := coalesce((p ->> 'clear')::boolean, false);
  exception when others then raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input'; end;
  if v_role not in ('cashier', 'accountant') then raise exception 'Rol: cashier yoki accountant' using errcode = '22023', hint = 'fin:bad_input'; end if;
  select * into v_d from public.cash_days d where d.id = btrim(coalesce(p ->> 'dayId', '')) for update;
  if not found then raise exception 'Kassa kuni topilmadi' using errcode = '22023', hint = 'fin:ko4_day'; end if;
  if v_d.status = 'open' then raise exception 'Ochiq kun varag''i imzolanmaydi' using errcode = '22023', hint = 'fin:ko4_day'; end if;
  v_prev := current_setting('iqror.fin_ko4_rpc', true);

  if v_clear then
    if not app.is_admin() then raise exception 'Imzoni faqat Direktor olib tashlaydi' using errcode = '42501', hint = 'fin:ko4_rights'; end if;
    if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'Sabab 5–300 belgi' using errcode = '22023', hint = 'fin:ko4_reason'; end if;
    perform set_config('iqror.fin_ko4_rpc', '1', true);
    delete from public.fin_ko4_signs s where s."dayId" = v_d.id and s.version = v_d."reopenCount" and s.role = v_role;
    perform set_config('iqror.fin_ko4_rpc', coalesce(v_prev, ''), true);
    return jsonb_build_object('cleared', true, 'day', app.fin_ko4_day(v_d.id));
  end if;

  if v_role = 'cashier' and not app.kassa_operator() then
    raise exception 'Kassir imzosini kassa operatori qo''yadi' using errcode = '42501', hint = 'fin:ko4_rights';
  end if;
  if v_role = 'accountant' and not app.fin_list2() then
    raise exception 'Buxgalter imzosini buxgalter yoki Moliya menejeri qo''yadi' using errcode = '42501', hint = 'fin:ko4_rights';
  end if;
  if v_method not in ('paper', 'eri') then raise exception 'Usul: paper yoki eri' using errcode = '22023', hint = 'fin:bad_input'; end if;
  -- iz: mijoz ko'rgan varaq bilan bazadagi bir xil, bazadagi iz esa hujjatlardan qayta hisoblanganiga teng
  if v_hash is distinct from v_d.hash then
    raise exception 'Varaq o''zgargan — sahifani yangilab qayta imzolang' using errcode = '40001', hint = 'fin:ko4_hash';
  end if;
  if app.kassa_day_hash(v_d.id) is distinct from v_d.hash then
    raise exception 'Kun mazmuni izi mos emas — Direktorga xabar bering' using errcode = '22023', hint = 'fin:ko4_integrity';
  end if;
  if exists (select 1 from public.fin_ko4_signs s where s."dayId" = v_d.id and s.version = v_d."reopenCount" and s.role <> v_role and s."byId" = v_uid) then
    raise exception 'Bir kishi varaqni ikki rolda imzolamaydi' using errcode = '42501', hint = 'fin:ko4_same';
  end if;
  if exists (select 1 from public.fin_ko4_signs s where s."dayId" = v_d.id and s.version = v_d."reopenCount" and s.role = v_role) then
    raise exception 'Bu rol varaqni allaqachon imzolagan' using errcode = '23505', hint = 'fin:ko4_dup';
  end if;

  if v_method = 'paper' then
    if v_pk is not null then raise exception 'Qog''oz belgisida PKCS#7 bo''lmaydi' using errcode = '22023', hint = 'fin:bad_input'; end if;
    if not exists (select 1 from public.cash_prints x where x."dayId" = v_d.id and x.kind = 'book' and x.version = v_d."reopenCount" and coalesce(x."byOp", x.mode <> 'copy')) then
      raise exception 'Avval kassir (yoki Direktor) varaqni chop etsin' using errcode = '22023', hint = 'fin:ko4_unprinted';
    end if;
  else
    if v_pk is null or length(v_pk) < 100 or length(v_pk) > 65536 or v_pk !~ '^[A-Za-z0-9+/=\s]+$' then
      raise exception 'ERI imzosi (PKCS#7) noto''g''ri' using errcode = '22023', hint = 'fin:ko4_pkcs7';
    end if;
    begin v_raw := decode(regexp_replace(v_pk, '\s', '', 'g'), 'base64');
    exception when others then raise exception 'ERI imzosi (PKCS#7) noto''g''ri' using errcode = '22023', hint = 'fin:ko4_pkcs7'; end;
    if position(convert_to(app.fin_ko4_payload(v_d.id), 'UTF8') in v_raw) = 0 then
      raise exception 'Imzo boshqa matnga qo''yilgan' using errcode = '22023', hint = 'fin:ko4_payload';
    end if;
    v_serial := btrim(coalesce(v_c ->> 'serial', '')); v_name := left(btrim(coalesce(v_c ->> 'name', '')), 200);
    v_tin := nullif(btrim(coalesce(v_c ->> 'tin', '')), '');
    if v_serial !~ '^[0-9A-Fa-f]{1,64}$' or (v_tin is not null and v_tin !~ '^[0-9]{9}$|^[0-9]{14}$') then
      raise exception 'Sertifikat ma''lumoti noto''g''ri' using errcode = '22023', hint = 'fin:ko4_cert';
    end if;
    begin v_to := (v_c ->> 'validTo')::date;
    exception when others then raise exception 'Sertifikat ma''lumoti noto''g''ri' using errcode = '22023', hint = 'fin:ko4_cert'; end;
    if v_to is null then raise exception 'Sertifikat ma''lumoti noto''g''ri' using errcode = '22023', hint = 'fin:ko4_cert'; end if;
    if v_to < app.fin_today() then raise exception 'ERI sertifikati muddati o''tgan' using errcode = '22023', hint = 'fin:ko4_cert_expired'; end if;
  end if;

  perform set_config('iqror.fin_ko4_rpc', '1', true);
  insert into public.fin_ko4_signs (id, "dayId", version, "dayHash", role, method, pkcs7, "certSerial", "certName", "certTin", "certTo", verified, "byId", "byName", at)
  values ('ks_' || replace(gen_random_uuid()::text, '-', ''), v_d.id, v_d."reopenCount", v_d.hash, v_role, v_method,
          case when v_method = 'eri' then regexp_replace(v_pk, '\s', '', 'g') end, case when v_method = 'eri' then upper(v_serial) end,
          coalesce(v_name, ''), v_tin, v_to, null, v_uid, app.fin_exp_who(v_uid), app.fin_now());
  perform set_config('iqror.fin_ko4_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'day', app.fin_ko4_day(v_d.id));
end $$;
revoke all on function public.fin_ko4_sign(jsonb) from public, anon;
grant execute on function public.fin_ko4_sign(jsonb) to authenticated;

-- Usul: {mode paper|eri, note}. ERI ga — faqat Direktor, sinov davri (3 kun) va izoh ≥5; qog'ozga — Direktor yoki MM.
create or replace function public.fin_ko4_cfg_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_mode text := btrim(coalesce(p ->> 'mode', '')); v_note text := btrim(coalesce(p ->> 'note', '')); v_prev text; v_n int;
begin
  if v_uid is null or not (app.is_admin() or app.is_finance_mgr()) then
    raise exception 'KO-4 imzo usulini Direktor yoki Moliya menejeri tanlaydi' using errcode = '42501', hint = 'fin:ko4_rights';
  end if;
  if v_mode not in ('paper', 'eri') then raise exception 'Usul: paper yoki eri' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if length(v_note) > 300 then raise exception 'Izoh 300 belgigacha' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if v_mode = 'eri' then
    if not app.is_admin() then raise exception 'ERI ga o''tishni Direktor tasdiqlaydi' using errcode = '42501', hint = 'fin:ko4_rights'; end if;
    if length(v_note) < 5 then raise exception 'ERI ga o''tish uchun izoh (5 belgidan) kerak' using errcode = '22023', hint = 'fin:ko4_note'; end if;
    v_n := app.fin_ko4_eri_days();
    if v_n < 3 then
      raise exception 'Avval kamida 3 kun varag''ini ikkala ERI imzosi bilan yoping (hozir %)', v_n using errcode = '22023', hint = 'fin:ko4_pilot';
    end if;
  end if;
  v_prev := current_setting('iqror.fin_ko4_rpc', true);
  perform set_config('iqror.fin_ko4_rpc', '1', true);
  insert into public.fin_ko4_cfg (id, mode, note, "byId", "byName", at) values ('main', v_mode, v_note, v_uid, app.fin_exp_who(v_uid), app.fin_now())
  on conflict (id) do update set mode = excluded.mode, note = excluded.note, "byId" = excluded."byId", "byName" = excluded."byName", at = excluded.at;
  perform set_config('iqror.fin_ko4_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('mode', v_mode);
end $$;
revoke all on function public.fin_ko4_cfg_save(jsonb) from public, anon;
grant execute on function public.fin_ko4_cfg_save(jsonb) to authenticated;

notify pgrst, 'reload schema';
