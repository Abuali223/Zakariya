\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: ai-key.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- ai-key.sql — AI yordamchi kaliti (secrets.anthropicKey): Direktor YOZADI, lekin o'qiy olmaydi (Telegram bot kaliti kabi).
--   Avval Direktor seansi kalitni REST orqali o'qiy olardi. Endi brauzer (Direktor ham) faqat «bor / yo'q» holatini biladi
--     (config 'ai' → keySet); kalitni faqat server (service_role — ai-assistant/index.cjs) o'qiydi.
--   Saqlangan kalit JOYIDA qoladi — hech narsa ko'chirilmaydi, qayta kiritish kerak emas; server kodi ham o'zgarmaydi.
--   Yozish: public.ai_key_set(kalit) — faqat Direktor («Sozlamalar» → «AI yordamchi»). Oldin ochilgan sahifada kalit saqlash «Xatolik:
--     42501» beradi (kalit o'zgarmaydi) — sahifani yangilash kifoya.
-- Idempotent. Zanjir boshida (supabase-grants.sql) jadval huquqlari qayta beriladi — shu fayl ularni yana oladi (bitta tranzaksiya).
-- =====================================================================
revoke all on public.secrets from public, anon, authenticated;
grant all on public.secrets to service_role;

create or replace function public.ai_key_set(p_key text) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare k text := btrim(coalesce(p_key, ''));
begin
  if not app.is_admin() then raise exception 'Ruxsat yo''q: AI kalitini faqat Direktor saqlaydi' using errcode = '42501', hint = 'ai:key'; end if;
  if k !~ '^[A-Za-z0-9_-]+$' or length(k) not between 20 and 300 then
    raise exception 'Kalit noto''g''ri ko''rinishda — uni to''liq nusxalang (bo''shliqsiz)' using errcode = '22023', hint = 'ai:key';
  end if;
  insert into public.secrets (id, "anthropicKey", "updatedAt") values ('ai', k, now())
    on conflict (id) do update set "anthropicKey" = excluded."anthropicKey", "updatedAt" = now();
  insert into public.config (id, "keySet", "updatedAt") values ('ai', true, now()) on conflict (id) do update set "keySet" = true, "updatedAt" = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.ai_key_set(text) from public, anon;
grant execute on function public.ai_key_set(text) to authenticated;
