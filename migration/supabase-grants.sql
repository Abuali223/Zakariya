\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: supabase-grants.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- supabase-grants.sql — Supabase rollari uchun ruxsatlar (RLS baribir cheklaydi).
-- schema.sql + rls.sql + storage-rls.sql DAN KEYIN yuklanadi.
--
-- Supabase'da uchta rol PostgREST orqali keladi:
--   anon           — login qilmagan (ommaviy)
--   authenticated  — login qilgan foydalanuvchi
--   service_role   — server (RLS'ni chetlab o'tadi, BYPASSRLS)
-- Ruxsat berilsa ham, RLS siyosatlari kim nimani ko'rishini belgilaydi.
-- =====================================================================

-- app sxemasi rls.sql'da yaratiladi, lekin bu fayl run-all'da undan OLDIN ishlaydi ->
-- toza bazada "schema app does not exist" xatosini oldini olamiz (idempotent).
create schema if not exists app;
grant usage on schema public to anon, authenticated, service_role;
grant usage on schema app    to anon, authenticated, service_role;

-- Jadval huquqlari (RLS cheklaydi)
grant select, insert, update, delete on all tables in schema public to anon, authenticated;
grant all on all tables in schema public to service_role;

-- Ketma-ketliklar (kerak bo'lsa)
grant usage, select on all sequences in schema public to anon, authenticated, service_role;

-- app.* yordamchi funksiyalari (RLS siyosatlari chaqiradi)
grant execute on all functions in schema app to anon, authenticated, service_role;

-- Kelajakda qo'shiladigan jadvallar uchun ham avtomatik
--   (anon — YO'Q: yangi jadval kirmagan odamga o'zi ochilib qolmasin; ommaviy jadvalga huquq o'z faylida aniq beriladi, rls-timing.sql 5-band)
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to authenticated, service_role;
alter default privileges in schema public revoke all on sequences from anon;

-- PostgREST sxema keshini yangilash (yangi jadvallarni ko'rishi uchun)
notify pgrst, 'reload schema';
