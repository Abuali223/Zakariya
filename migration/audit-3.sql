\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: audit-3.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- AUDIT-3 — jonli ishga tushirish oldidan audit tuzatmalari (2026-09).
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
-- Idempotent.
-- =====================================================================

-- 1) [P0] config.refundPin — refund PIN saqlanadigan ustun YO'Q edi -> setDoc PGRST204
--    beruvchi -> PIN hech qachon saqlanmasди -> refund PINSIZ o'tardi (himoya o'chiq).
alter table public.config add column if not exists "refundPin" text;

-- 2) [P1] teacher_ratings — "ballot-stuffing": tr_ins/upd faqat uid'ни tekshirardi,
--    id (= uid__teacherId) ни emas -> bir foydalanuvchi turli id bilan cheksiz ovoz
--    kiritib reytingни shishirardi. Endi id MAJBURAN uid__teacherId (PK -> 1 ovoz).
drop policy if exists tr_ins on public.teacher_ratings;
--    «Sotuvchi» (sales-role.sql) ish hisobi o'qituvchiga baho qo'ymaydi (ko'rish va o'zgartirish — faqat ota-onalar ismi va telefoni).
--    Rol users qatoridan (app.role_set zanjirda keyinroq — reports-roles.sql — yaratiladi).
--    FAQAT FARZANDI BOG'LANGAN HISOB (audit 2026-12-17, R7-4): avval har qanday hisob (farzandsiz ota-ona, tasdiq kutayotgan xodim, users
--    qatori yo'q yangi kirish) o'qituvchiga 1 yulduz qo'yib, ommaviy saytdagi reytingni tushira olardi (bir necha hisob bilan — 5.0 -> 1.8).
--    Endi baho faqat faol (bloklanmagan) bog'lanishi va maktabdagi farzandi bor hisobdan (app.has_active_child) va "studentId" — o'z
--    farzandi (app.owns_child = studentId ∈ app.my_child_sids()). Ikkalasi zanjirda keyinroq (bus-access.sql, rls-timing.sql) aniqlanadi —
--    shuning uchun plpgsql o'ram (chaqiruv paytida topiladi). Faqat yozuvda (INSERT / UPDATE) — o'qish policy'siga tegmaydi.
create or replace function app.rating_child_ok(p_sid text) returns boolean
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  return coalesce(p_sid, '') <> '' and app.has_active_child() and app.owns_child(p_sid);
end $$;
revoke all on function app.rating_child_ok(text) from public, anon;
grant execute on function app.rating_child_ok(text) to authenticated, service_role;
create policy tr_ins on public.teacher_ratings for insert
  with check (uid = app.uid() and id = uid || '__' || "teacherId" and coalesce((select u.role from public.users u where u.id = app.uid()), '') <> 'sales'
              and app.rating_child_ok("studentId"));
drop policy if exists tr_upd on public.teacher_ratings;
create policy tr_upd on public.teacher_ratings for update
  using (uid = app.uid() and id = uid || '__' || "teacherId")
  with check (uid = app.uid() and id = uid || '__' || "teacherId" and coalesce((select u.role from public.users u where u.id = app.uid()), '') <> 'sales'
              and app.rating_child_ok("studentId"));
--    O'chirish ham: sotuvchiga aylangan hisob eski bahosini o'chira olmaydi (o'qituvchining ochiq reytingi o'zgarardi); Direktor — o'chiradi.
drop policy if exists tr_del on public.teacher_ratings;
create policy tr_del on public.teacher_ratings for delete
  using ((uid = app.uid() and coalesce((select u.role from public.users u where u.id = app.uid()), '') <> 'sales') or app.is_admin());

-- 3) [P1] teachers xom jadvali (baseSalary/salary/salaryBonus/phone/cameraId) barcha
--    xodimga (is_staff: teacher/kurator/reception/marketing ham) ochiq edi -> oddiy
--    o'qituvchи hamkasb MAOSHI/telefoni/cameraId'ini o'qiy olardi. Endi faqat
--    admin/HR/moliya/zavuch. Qolgan xodim/anon -> teachers_public (maoshsiz KO'RINISH).
--    (Panelда 'teachers' faqat renderDashboard[director]/loadPayees[hr,finance]/
--     populateDynselects[admin,zavuch] da o'qiladi — barchasi shu ro'yxatда, try/catch bilan.)
-- MAOSH MAXFIYLIGI: o'qituvchi/xodim oyligi FAQAT direktor/moliya/HR va KASSIR ga ko'rinadi.
-- Boshqalar (o'qituvchi/zavuch/kurator/marketing) ko'ra olmaydi.
-- (salary teachers/staff jadvalidagi USTUN -> butun qatorni shu rollardan tashqarига yopamiz;
--  qolganlar/ommaviy sayt maoshsiz `teachers_public` KO'RINISHINI o'qiydi.)
create or replace function app.can_see_salary() returns boolean language sql stable security definer as $$
  select app.is_admin() or app.is_hr() or app.is_finance() or app.is_cashier();
$$;
drop policy if exists teachers_sel on public.teachers;
create policy teachers_sel on public.teachers for select using (app.can_see_salary());
drop policy if exists staff_sel on public.staff;
create policy staff_sel on public.staff for select using (app.can_see_salary());
drop policy if exists salpay_sel on public.salary_payments;
create policy salpay_sel on public.salary_payments for select using (app.can_see_salary());

-- 4) [P0] Kassir to'lov qabul qilganda 42501/403 berardi. Sabab: shim `setDoc` = Supabase UPSERT
--    (INSERT ... ON CONFLICT) -> Postgres INSERT huquqini ham talab qiladi (faktura mavjud bo'lsa ham,
--    INSERT with-check baholanadi). `inv_ins` kassirni qamramagan edi. Kassir/moliya UPSERT qila olsin.
drop policy if exists inv_ins on invoices;
create policy inv_ins on invoices for insert with check (app.is_admin() or app.is_finance() or app.is_cashier());

-- 5) credit_ledger (avans harakati jurnali) — ilgari faqat admin yozardi -> moliya/kassir to'lovlarida
--    jurnal bo'sh qolardi (applyPaymentClient'da try/catch yutardi). Endi to'lov oluvchilar ham yozadi.
drop policy if exists cl_ins on credit_ledger;
create policy cl_ins on credit_ledger for insert with check (app.is_admin() or app.is_finance() or app.is_cashier());

-- 6) refunds — Buxgalteriyada «Qaytarilgan» summani ko'rsatish uchun moliya/zavuch ham O'QIY oladi
--    (YOZISH — refunds_ins — faqat direktor, o'zgarmaydi).
drop policy if exists refunds_sel on public.refunds;
create policy refunds_sel on public.refunds for select using (app.is_admin() or app.is_finance() or app.is_zavuch());

-- 7) KASSIR barcha KIRIM/CHIQIMni bajaradi: xarajatlar (expenses) TO'LIQ CRUD + maosh berish
--    (salary_payments) + xodim avansi (staff_advances). Kirim (payments/invoices) allaqachon kassirda.
drop policy if exists exp_sel on expenses;
create policy exp_sel on expenses for select using (app.is_admin() or app.is_zavuch() or app.is_finance() or app.is_marketing() or app.is_cashier());
drop policy if exists exp_ins on expenses;
create policy exp_ins on expenses for insert with check (app.is_admin() or app.is_zavuch() or app.is_finance() or app.is_cashier());
drop policy if exists exp_upd on expenses;
create policy exp_upd on expenses for update using (app.is_admin() or app.is_zavuch() or app.is_finance() or app.is_cashier()) with check (app.is_admin() or app.is_zavuch() or app.is_finance() or app.is_cashier());
drop policy if exists exp_del on expenses;
create policy exp_del on expenses for delete using (app.is_admin() or app.is_cashier());

drop policy if exists salpay_ins on public.salary_payments;
create policy salpay_ins on public.salary_payments for insert with check (app.is_admin() or app.is_hr() or app.is_finance() or app.is_cashier());
-- DELETE'da KASSIR YO'Q: maosh payout jurnali kassir uchun faqat-qo'shiladi (append-only). Kassir payoutни
--   o'chira olsa — qoldiq (carry-over) balansini o'zgartirib, audit izini yo'qotardi. Xatoni direktor/
--   HR/moliya tuzatadi (ular o'chira oladi). (audit-11 r4: endi HR / moliya ham o'chira olmaydi — faqat Direktor va kassa
--   funksiyalari; qoida audit-11-maosh.sql dagi trg_salpay_delete_guard trigger'ida, siyosat o'zgarmagan — rad aniq xabar bilan.)
drop policy if exists salpay_del on public.salary_payments;
create policy salpay_del on public.salary_payments for delete using (app.is_admin() or app.is_hr() or app.is_finance());

drop policy if exists sa_sel on staff_advances;
-- Audit (H2): HR ham o'qiy olishi SHART — HR maosh payout'ni ochganda (openSalaryPayout) avanslarni
--   o'qiydi; aks holda RLS bo'sh [] qaytaradi -> avans 0 deb hisoblanadi -> oylik avans summasicha
--   ortiqcha beriladi. HR faqat SELECT (avans YOZISH/O'ZGARTIRISH moliya/kassir ishi — sa_ins/upd/del'da HR yo'q).
create policy sa_sel on staff_advances for select using (app.is_admin() or app.is_hr() or app.is_finance() or app.is_cashier());
drop policy if exists sa_ins on staff_advances;
create policy sa_ins on staff_advances for insert with check (app.is_admin() or app.is_finance() or app.is_cashier());
drop policy if exists sa_upd on staff_advances;
create policy sa_upd on staff_advances for update using (app.is_admin() or app.is_finance() or app.is_cashier()) with check (app.is_admin() or app.is_finance() or app.is_cashier());
drop policy if exists sa_del on staff_advances;
create policy sa_del on staff_advances for delete using (app.is_admin() or app.is_finance() or app.is_cashier());

-- 8) O'qituvchi/xodim EMAIL ustuni (jadvalda va formada — masalan adadaboyev@gmail.com).
alter table public.teachers add column if not exists email text;
alter table public.staff    add column if not exists email text;

-- 9) [PII-minimal] Kassir/moliya o'quvchi TELEFONINI ko'rsin — lekin qolgan PII
--    (JSHSHIR, manzil, sog'liq, oila a'zolari) YOPIQ qolsin. Shu bois butun
--    student_private'ni ochmaymiz; FAQAT telefon ustunlarini beruvchi rolga
--    bog'langan view yaratamiz. View egasi (postgres) huquqi bilan ishlaydi
--    (student_private RLS'ini chetlab o'tadi), ammo WHERE — faqat direktor/zavuch/
--    moliya/kassir va o'z farzandi bo'yicha ota-ona qatorlarni oladi.
create or replace view public.student_phones with (security_barrier = true) as
  select id, "parentPhone", "parentPhone2"
  from public.student_private
  where app.is_admin() or app.is_zavuch() or app.is_finance() or app.is_cashier() or app.owns_student_doc(id);
grant select on public.student_phones to anon, authenticated;
revoke all on public.student_phones from public;
grant select on public.student_phones to service_role;

notify pgrst, 'reload schema';
