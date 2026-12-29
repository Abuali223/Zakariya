\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: public-forms.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- public-forms.sql — saytdagi OCHIQ formalar (kirmagan odam yuboradi): qabul arizasi va o'qituvchilar tanlovi imtihoni.
--   Avval sahifa jadvalga to'g'ridan-to'g'ri yozardi: matn uzunligi, telefon va son hech qayerda cheklanmagan edi. Endi:
--     * public.site_enroll(p)  — qabul arizasi (index.html). Jadvalga to'g'ridan-to'g'ri qo'shish faqat xodimlarga qoldi (enr_ins);
--     * public.exam_submit(p)  — imtihon javoblari (imtihon.html);
--     * chegaralar SAXIY — ochiq eshiklar kunida bitta Wi-Fi'dan yuzlab oila yuborsa ham o'tadi (sonlar pastda, IP hisobga olinmaydi;
--       IP bo'yicha chegara — nginx, migration/deploy/nginx.conf.example).
--   Oldin ochilgan imtihon sahifasi (javoblar yozib bo'lingan bo'lishi mumkin) yangilanmasdan ham yubora oladi: jadvalga qo'shish xuddi
--     shu tekshiruvdan (app.site_application_guard) o'tadi. Oldin ochilgan bosh sahifa «Yuborishda xatolik. Iltimos, telefon qilib
--     bog'laning» deydi — sahifa yangilansa, yuboriladi.
--   Mavjud qatorlarga tegilmaydi (cheklov faqat yangi qatorda); xodimlar ekranlari o'zgarmaydi.
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
-- =====================================================================
create index if not exists enrollments_created_idx on public.enrollments (created);
create index if not exists applications_created_idx on public.applications (created);

-- Matn: boshqaruv belgilari va chetdagi bo'shliqlar olinadi.
create or replace function app.site_text(p text) returns text
language sql immutable set search_path = pg_catalog, pg_temp as $$ select btrim(regexp_replace(coalesce(p, ''), '[[:cntrl:]]+', ' ', 'g')) $$;
-- Telefon: +, bo'shliq, qavs, chiziqcha bilan yozilgan 9–15 raqam (shahar raqami va chet el raqami ham). Boshqa matn — yaroqsiz.
create or replace function app.site_phone_ok(p text) returns boolean
language sql immutable set search_path = pg_catalog, pg_temp as $$
  select length(coalesce(p, '')) <= 40 and p ~ '^[0-9+() .\-]+$' and length(regexp_replace(p, '\D', '', 'g')) between 9 and 15 $$;
-- Yuborishlar soni (sutka / soat; bir raqamdan sutkada 10 tagacha). NULL — mumkin. Jadval nomi — faqat shu fayldan (enrollments / applications).
--   Tranzaksiya qulfi: bir vaqtda kelgan yuborishlar ketma-ket sanaladi.
create or replace function app.site_form_limit(p_tbl text, p_phone text, p_hour int, p_day int) returns text
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare h int; d int; ph int; v text := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 9);
begin
  perform pg_advisory_xact_lock(hashtext('iqror_site_form:' || p_tbl));
  execute format('select count(*) filter (where created >= now() - interval ''1 hour''), count(*), '
    || 'count(*) filter (where $1 <> '''' and right(regexp_replace(coalesce(phone, ''''), ''\D'', '''', ''g''), 9) = $1) '
    || 'from public.%I where created >= now() - interval ''1 day''', p_tbl) into h, d, ph using v;
  if ph >= 10 then return 'phone_limit'; end if;
  if h >= p_hour or d >= p_day then return 'busy'; end if;
  return null;
end $$;
revoke all on function app.site_form_limit(text, text, int, int) from public, anon, authenticated;

-- 1) Qabul arizasi. p: { name, phone, grade, direction, lang }. Natija: {ok:true} | {ok:false, reason: name|phone|long|phone_limit|busy}
create or replace function public.site_enroll(p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_name text; v_phone text; v_grade text; v_dir text; v_lim text;
begin
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 8000 then return jsonb_build_object('ok', false, 'reason', 'long'); end if;
  v_name := app.site_text(p->>'name'); v_phone := app.site_text(p->>'phone');
  v_grade := app.site_text(p->>'grade'); v_dir := app.site_text(p->>'direction');
  if length(v_name) < 2 then return jsonb_build_object('ok', false, 'reason', 'name'); end if;
  if length(v_name) > 120 or length(v_grade) > 80 or length(v_dir) > 80 then return jsonb_build_object('ok', false, 'reason', 'long'); end if;
  if not app.site_phone_ok(v_phone) then return jsonb_build_object('ok', false, 'reason', 'phone'); end if;
  v_lim := app.site_form_limit('enrollments', v_phone, 1000, 3000);
  if v_lim is not null then return jsonb_build_object('ok', false, 'reason', v_lim); end if;
  insert into public.enrollments (id, name, phone, grade, direction, lang, ts, status, source, created)
    values (gen_random_uuid()::text, v_name, v_phone, v_grade, v_dir, case when p->>'lang' = 'ru' then 'ru' else 'uz' end,
            to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'yangi', 'sayt', now());
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.site_enroll(jsonb) from public;
grant execute on function public.site_enroll(jsonb) to anon, authenticated;

-- To'g'ridan-to'g'ri qo'shish — faqat xodim («+ Murojaat»; admission-crm.sql dagi ro'yxat).
drop policy if exists enr_ins on public.enrollments;
create policy enr_ins on public.enrollments for insert to authenticated with check (
  app.is_admin() or app.is_admin_head() or app.is_reception() or app.is_marketing()
);
revoke insert on public.enrollments from anon;

-- 2) Imtihon javoblari. Tekshiruv jadval trigger'ida — RPC orqali ham, oldin ochilgan sahifadan ham bir xil. Server va Direktor / O'IBDO' — cheklovsiz.
create or replace function app.site_application_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_lim text; e jsonb;
begin
  new.ts := coalesce(new.ts, to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  new.day := coalesce(new.day, to_char(now() at time zone 'Asia/Tashkent', 'YYYY-MM-DD'));
  if app.is_system() or app.is_admin() or app.is_zavuch() then return new; end if;
  -- Qisqa maydonlar shu yerda rad etilmaydi, qirqiladi: oldin ochilgan sahifada yozib bo'lingan imtihon «telefon noto'g'ri» deb qaytmasin
  --   (yangi sahifa telefonni imtihondan OLDIN tekshiradi, RPC — aniq rad javobi beradi).
  new.name := left(app.site_text(new.name), 120); new.phone := left(app.site_text(new.phone), 40); new.specialty := left(app.site_text(new.specialty), 80);
  if new.name = '' then raise exception 'name' using errcode = 'P0001', hint = 'Ism-familiyani kiriting'; end if;
  if jsonb_typeof(new.answers) is distinct from 'array' or jsonb_array_length(new.answers) not between 1 and 200
     or octet_length(new.answers::text) > 200000 then
    raise exception 'long' using errcode = 'P0001', hint = 'Javoblar juda uzun';
  end if;
  for e in select x from jsonb_array_elements(new.answers) x loop
    if jsonb_typeof(e) <> 'object' or length(coalesce(e->>'qid', '')) > 80 then raise exception 'long' using errcode = 'P0001', hint = 'Javoblar noto''g''ri'; end if;
  end loop;
  v_lim := app.site_form_limit('applications', new.phone, 300, 600);
  if v_lim is not null then raise exception '%', v_lim using errcode = 'P0001', hint = 'Juda ko''p yuborildi, birozdan so''ng urinib ko''ring'; end if;
  new.id := gen_random_uuid()::text; new.status := 'submitted'; new.result := null; new."gradedAt" := null; new.created := now();
  new.ts := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'); new.day := to_char(now() at time zone 'Asia/Tashkent', 'YYYY-MM-DD');
  return new;
end $$;
revoke all on function app.site_application_guard() from public, anon, authenticated;
drop trigger if exists trg_site_application_guard on public.applications;
create trigger trg_site_application_guard before insert on public.applications for each row execute function app.site_application_guard();

-- p: { name, phone, specialty, answers:[{qid,text}] }. Natija: {ok:true} | {ok:false, reason: name|phone|specialty|long|phone_limit|busy}
create or replace function public.exam_submit(p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_phone text;
begin
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 250000 then return jsonb_build_object('ok', false, 'reason', 'long'); end if;
  v_phone := app.site_text(p->>'phone');
  if length(app.site_text(p->>'name')) not between 2 and 120 then return jsonb_build_object('ok', false, 'reason', 'name'); end if;
  if v_phone <> '' and not app.site_phone_ok(v_phone) then return jsonb_build_object('ok', false, 'reason', 'phone'); end if;
  if length(app.site_text(p->>'specialty')) not between 2 and 80 then return jsonb_build_object('ok', false, 'reason', 'specialty'); end if;
  insert into public.applications (id, name, phone, specialty, answers, status)
    values (gen_random_uuid()::text, p->>'name', p->>'phone', p->>'specialty', p->'answers', 'submitted');
  return jsonb_build_object('ok', true);
exception when raise_exception then return jsonb_build_object('ok', false, 'reason', sqlerrm);
end $$;
revoke all on function public.exam_submit(jsonb) from public;
grant execute on function public.exam_submit(jsonb) to anon, authenticated;
