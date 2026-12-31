-- =====================================================================
-- rollback-79-student-private.sql — sayt 79-relizdan OLDINGI sahifaga qaytarilganda (rollback.sh; baza yangi qoladi) qabulxona va O'IBDO'
--   ishlashi uchun: o'quvchining maxfiy ma'lumot jadvali (student_private) qoidalarini 78-relizdagi holatga qaytaradi. Eski sahifa jadvalni
--   to'g'ridan-to'g'ri o'qiydi va yozadi, 79 qoidalari esa buni faqat Direktorga (va o'z farzandiga — ota-onaga) beradi.
--   Buyruqni rollback.sh o'zi chiqaradi:
--     sudo docker exec -i supabase-db psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 < ~/iqror-repo/migration/deploy/rollback-79-student-private.sql
--   DIQQAT: shundan keyin qabulxona va O'IBDO' JSHSHIR, metrika va sog'liq izohini yana ko'radi (78-relizdagidek).
--   Faqat qoidalar o'zgaradi — ma'lumotga tegilmaydi. Qayta ishga tushirish xavfsiz. Oldinga qaytish: oddiy deploy (78 zanjiri) yangi
--   qoidalarni o'zi tiklaydi — bu faylni bekor qilish shart emas.
-- =====================================================================
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '10s';
drop policy if exists priv_sel on public.student_private;
create policy priv_sel on public.student_private for select using ((select app.rls_gate_private())
  and ((select app.is_admin()) or (select app.is_zavuch()) or (select app.is_reception()) or app.rls_in((select app.my_student_docs()), id)));
drop policy if exists priv_ins on public.student_private;
create policy priv_ins on public.student_private for insert with check ((select app.is_admin()) or (select app.is_reception()));
drop policy if exists priv_upd on public.student_private;
create policy priv_upd on public.student_private for update using ((select app.is_admin()) or (select app.is_reception()))
  with check ((select app.is_admin()) or (select app.is_reception()));
commit;
notify pgrst, 'reload schema';
\echo '✅ student_private qoidalari 78-relizdagi holatga qaytarildi. Ochiq sahifalarni yangilang.'
