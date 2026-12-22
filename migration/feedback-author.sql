\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: feedback-author.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- feedback-author.sql — «Arz-shikoyat» murojaatida muallif va o'quvchi SERVERDA to'ldiriladi (xavfsizlik tekshiruvi 2026-12-22, №7).
--   Avval: fb_ins faqat uid = o'zi ekanini tekshirardi; authorName, studentId, studentName, status va reply brauzer yuborganicha
--     yozilardi — ota-ona boshqa odam nomi bilan yoki «hal qilingan / javob berilgan» ko'rinishida murojaat qoldira olardi.
--   Endi (service_role'dan boshqa har qanday yozuvchi uchun):
--     * authorName — users jadvalidagi o'z ismi (bo'lmasa — email);
--     * authorRole — faqat 'parent' yoki 'student' (boshqasi — 'parent');
--     * studentId / studentName — faqat o'z farzandi bo'lsa (app.owns_child); ism students jadvalidan. Aks holda bo'sh qoladi;
--     * status = 'new', reply va updatedAt — bo'sh (javobni faqat Direktor / Ma'muriyat rahbari fb_upd orqali yozadi).
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
-- =====================================================================
create or replace function app.feedback_author_fill() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare u public.users; nm text; sid text := coalesce(new."studentId", '');
begin
  -- Server (service_role) va migratsiya / qo'lda psql — tegilmaydi. (security definer ichida current_user — funksiya egasi,
  --   shu sabab sessiyadagi rol «role» sozlamasidan o'qiladi: PostgREST so'rovida u 'authenticated' / 'anon'.)
  if coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb->>'role', '') = 'service_role'
     or coalesce(current_setting('role', true), 'none') not in ('authenticated', 'anon') then
    return new;
  end if;
  select * into u from public.users where id = app.uid();
  new.uid := app.uid();
  new."authorName" := left(coalesce(nullif(btrim(u.name), ''), nullif(btrim(concat_ws(' ', u."firstName", u."lastName")), ''), u.email, ''), 200);
  if coalesce(new."authorRole", '') not in ('parent', 'student') then new."authorRole" := 'parent'; end if;
  if sid <> '' and app.owns_child(sid) then
    select s.name into nm from public.students s where s.id = sid or s."studentId" = sid order by (s.id = sid) desc limit 1;
    new."studentName" := coalesce(nm, '');
  else
    new."studentId" := ''; new."studentName" := '';
  end if;
  new.status := 'new'; new.reply := null; new."updatedAt" := null;
  new."createdAt" := now();
  new."text" := left(coalesce(new."text", ''), 4000);
  return new;
end $$;
revoke all on function app.feedback_author_fill() from public, anon, authenticated;
drop trigger if exists trg_feedback_author on public.feedback;
create trigger trg_feedback_author before insert on public.feedback for each row execute function app.feedback_author_fill();
