\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: refund-pin.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- refund-pin.sql — «Qaytarish PIN»i (Direktor) endi SERVERDA tekshiriladi (xavfsizlik tekshiruvi 2026-12-22, №4).
--   Avval: PIN config('security')."refundPin" ustunida OCHIQ matn bo'lib turardi, brauzer uni o'qib, kiritilganini
--     o'zi solishtirardi; urinishlar soni cheklanmagan edi.
--   Endi:
--     * PIN faqat tuzli xesh ko'rinishida, HECH KIM (anon / authenticated, Direktor ham) o'qiy olmaydigan app.refund_pin
--       jadvalida saqlanadi; config."refundPin" tozalanadi (bor bo'lsa — xeshga ko'chiriladi, eski PIN ishlayveradi);
--     * public.refund_pin_set(pin, old) — Direktor PIN o'rnatadi (kamida 4 belgi). PIN allaqachon bor bo'lsa — ESKI PIN kerak;
--       unutilgan bo'lsa: chiqib, qaytadan kirgandan keyin 10 daqiqa ichida eski PIN'siz almashtiriladi (parol yoki Google bilan yangi
--       kirish — JWT dagi amr vaqti; ochiq qolgan seans tokenini yangilash bu vaqtni o'zgartirmaydi);
--     * public.refund_pin_status()   — Direktor: PIN o'rnatilganmi (true / false) — PIN'ning o'zi qaytmaydi;
--     * public.refund_pin_check(pin) — Direktor: to'g'rimi; har bir foydalanuvchiga 15 daqiqada 5 ta xato urinish.
--   Qaytarish funksiyalari (refund_invoice, kassa_refund_request, fin_refund_credit) app.refund_pin_gate() ni chaqiradi: PIN
--     O'RNATILGAN bo'lsa — refund_pin_check muvaffaqiyatidan keyingi bir martalik ruxsat (5 daqiqa) kerak; PIN o'rnatilmagan bo'lsa —
--     hech narsa o'zgarmaydi. Kassirning tasdiqlangan naqd qaytarishni berishi (kassa_doc_pay) va server — PIN so'ramaydi.
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
-- =====================================================================
create table if not exists app.refund_pin (
  id         text primary key default 'security' check (id = 'security'),
  salt       text not null,
  hash       text not null,
  updated_at timestamptz not null default now(),
  updated_by text
);
create table if not exists app.refund_pin_fail (
  uid text not null,
  at  timestamptz not null default now()
);
create index if not exists refund_pin_fail_uid_at on app.refund_pin_fail (uid, at);
-- To'g'ri PIN'dan keyingi bir martalik ruxsat (qaytarish uni ishlatib o'chiradi).
create table if not exists app.refund_pin_ok (
  uid        text primary key,
  expires_at timestamptz not null
);
revoke all on app.refund_pin, app.refund_pin_fail, app.refund_pin_ok from public, anon, authenticated;

-- 20 000 marta sha256 (tuz bilan) — kengaytma (pgcrypto) talab qilinmaydi.
create or replace function app.refund_pin_hash(p_salt text, p_pin text) returns text
language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare h bytea := convert_to(p_salt || ':' || p_pin, 'UTF8'); i int;
begin
  for i in 1..20000 loop h := sha256(h || convert_to(p_salt, 'UTF8')); end loop;
  return encode(h, 'hex');
end $$;
revoke all on function app.refund_pin_hash(text, text) from public, anon, authenticated;

-- Eski ochiq PIN bo'lsa — xeshga ko'chiriladi va ochiq ustun tozalanadi.
do $$
declare v text; s text;
begin
  select "refundPin" into v from public.config where id = 'security';
  if coalesce(v, '') <> '' then
    if not exists (select 1 from app.refund_pin) then
      s := replace(gen_random_uuid()::text, '-', '');
      insert into app.refund_pin (id, salt, hash, updated_by) values ('security', s, app.refund_pin_hash(s, v), 'migratsiya');
    end if;
    update public.config set "refundPin" = null where id = 'security';
  end if;
end $$;

create or replace function public.refund_pin_status() returns boolean
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin() then raise exception 'ruxsat yo''q' using errcode = '42501'; end if;
  return exists (select 1 from app.refund_pin);
end $$;

-- PIN'ni solishtirish (urinishlar chegarasi bilan) — refund_pin_check va refund_pin_set uchun bitta. {ok} | {ok:false, reason: wrong|locked}
create or replace function app.refund_pin_try(p_pin text) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare r app.refund_pin; u text := coalesce(app.uid(), ''); n int; w int;
begin
  perform pg_advisory_xact_lock(hashtext('iqror_refund_pin:' || u));   -- parallel urinishlar ham sanaladi
  select * into r from app.refund_pin where id = 'security';
  if not found then return jsonb_build_object('ok', true, 'set', false); end if;
  delete from app.refund_pin_fail where at < now() - interval '1 day';
  select count(*), coalesce(ceil(extract(epoch from (min(at) + interval '15 minutes' - now())))::int, 0)
    into n, w from app.refund_pin_fail where uid = u and at > now() - interval '15 minutes';
  if n >= 5 then return jsonb_build_object('ok', false, 'reason', 'locked', 'wait', greatest(w, 1)); end if;
  if app.refund_pin_hash(r.salt, coalesce(p_pin, '')) = r.hash then
    delete from app.refund_pin_fail where uid = u;
    return jsonb_build_object('ok', true, 'set', true);
  end if;
  insert into app.refund_pin_fail (uid) values (u);
  return jsonb_build_object('ok', false, 'reason', 'wrong', 'left', greatest(4 - n, 0));
end $$;
revoke all on function app.refund_pin_try(text) from public, anon, authenticated;

-- Shu seans p_sec soniya ichida PAROL / Google bilan ochilganmi (GoTrue JWT: amr[].timestamp — token yangilanganda o'zgarmaydi).
create or replace function app.fresh_login(p_sec int) returns boolean
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare j jsonb; t numeric;
begin
  j := nullif(current_setting('request.jwt.claims', true), '')::jsonb -> 'amr';
  if j is null or jsonb_typeof(j) <> 'array' then return false; end if;
  select max((e ->> 'timestamp')::numeric) into t from jsonb_array_elements(j) e
   where jsonb_typeof(e) = 'object' and jsonb_typeof(e -> 'timestamp') = 'number' and e ->> 'method' in ('password', 'oauth');
  return coalesce(t > extract(epoch from now()) - p_sec, false);
end $$;
revoke all on function app.fresh_login(int) from public, anon, authenticated;

drop function if exists public.refund_pin_set(text);   -- bitta parametrli eski ko'rinish (p_old — ixtiyoriy: ochiq turgan sahifa chaqiruvi ham ishlaydi)
create or replace function public.refund_pin_set(p_pin text, p_old text default null) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare s text := replace(gen_random_uuid()::text, '-', ''); r jsonb;
begin
  if not app.is_admin() then raise exception 'ruxsat yo''q' using errcode = '42501'; end if;
  if length(coalesce(p_pin, '')) < 4 or length(p_pin) > 64 then return jsonb_build_object('ok', false, 'reason', 'short'); end if;
  if exists (select 1 from app.refund_pin) then
    if coalesce(p_old, '') <> '' then
      r := app.refund_pin_try(p_old);
      if not (r ->> 'ok')::boolean then return r; end if;
    elsif not app.fresh_login(600) then
      return jsonb_build_object('ok', false, 'reason', 'old_required');
    end if;
  end if;
  insert into app.refund_pin (id, salt, hash, updated_at, updated_by) values ('security', s, app.refund_pin_hash(s, p_pin), now(), app.uid())
    on conflict (id) do update set salt = excluded.salt, hash = excluded.hash, updated_at = now(), updated_by = excluded.updated_by;
  update public.config set "refundPin" = null where id = 'security' and "refundPin" is not null;
  delete from app.refund_pin_fail;
  delete from app.refund_pin_ok;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.refund_pin_check(p_pin text) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare r jsonb;
begin
  if not app.is_admin() then raise exception 'ruxsat yo''q' using errcode = '42501'; end if;
  r := app.refund_pin_try(p_pin);
  if (r ->> 'ok')::boolean and (r ->> 'set')::boolean then   -- bir martalik ruxsat: shundan keyingi bitta qaytarish uchun
    insert into app.refund_pin_ok (uid, expires_at) values (app.uid(), now() + interval '5 minutes')
      on conflict (uid) do update set expires_at = excluded.expires_at;
  end if;
  return r;
end $$;

-- Qaytarish funksiyalari boshida: PIN o'rnatilgan bo'lsa ruxsatni ishlatadi, bo'lmasa — xato (hech narsa yozilmaydi).
create or replace function app.refund_pin_gate() returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
begin
  if not exists (select 1 from app.refund_pin) then return; end if;
  delete from app.refund_pin_ok where uid = app.uid() and expires_at > now();
  if not found then
    raise exception 'Qaytarish PIN kodi tasdiqlanmagan — oynani yopib qayta oching, PIN kodni kiriting va qayta urinib ko''ring'
      using errcode = '42501', hint = 'refund:pin';
  end if;
end $$;
revoke all on function app.refund_pin_gate() from public, anon, authenticated;

revoke all on function public.refund_pin_status(), public.refund_pin_set(text, text), public.refund_pin_check(text) from public, anon;
grant execute on function public.refund_pin_status(), public.refund_pin_set(text, text), public.refund_pin_check(text) to authenticated;
