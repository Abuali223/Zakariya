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
--     * public.refund_pin_set(pin)   — Direktor yangi PIN o'rnatadi (kamida 4 belgi);
--     * public.refund_pin_status()   — Direktor: PIN o'rnatilganmi (true / false) — PIN'ning o'zi qaytmaydi;
--     * public.refund_pin_check(pin) — Direktor: to'g'rimi; har bir foydalanuvchiga 15 daqiqada 5 ta xato urinish.
--   Eslatma: qaytarish funksiyalarining (refund_invoice, kassa_refund_request, fin_refund_credit) o'zi o'zgartirilmadi —
--     ular kassa ichki yo'llarida ham chaqiriladi va kassa-checks.sql da barmoq izi bilan nazorat qilinadi.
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
revoke all on app.refund_pin, app.refund_pin_fail from public, anon, authenticated;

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

create or replace function public.refund_pin_set(p_pin text) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare s text := replace(gen_random_uuid()::text, '-', '');
begin
  if not app.is_admin() then raise exception 'ruxsat yo''q' using errcode = '42501'; end if;
  if length(coalesce(p_pin, '')) < 4 or length(p_pin) > 64 then return jsonb_build_object('ok', false, 'reason', 'short'); end if;
  insert into app.refund_pin (id, salt, hash, updated_at, updated_by) values ('security', s, app.refund_pin_hash(s, p_pin), now(), app.uid())
    on conflict (id) do update set salt = excluded.salt, hash = excluded.hash, updated_at = now(), updated_by = excluded.updated_by;
  update public.config set "refundPin" = null where id = 'security' and "refundPin" is not null;
  delete from app.refund_pin_fail;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.refund_pin_check(p_pin text) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare r app.refund_pin; u text := coalesce(app.uid(), ''); n int; w int;
begin
  if not app.is_admin() then raise exception 'ruxsat yo''q' using errcode = '42501'; end if;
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

revoke all on function public.refund_pin_status(), public.refund_pin_set(text), public.refund_pin_check(text) from public, anon;
grant execute on function public.refund_pin_status(), public.refund_pin_set(text), public.refund_pin_check(text) to authenticated;
