\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: auth-hardening.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- AUTH QATTIQLASHTIRISH (xavfsizlik ko'rigidan keyin).
--   1) otp_consume — ATOMIK OTP tekshiruvi (FOR UPDATE): urinish sanog'ini poyga (race)
--      orqali chetlab o'tib 6-xonali kodni brute-force qilishni yopadi.
--   2) is_staff() / is_teacher_for_class() — endi FAOL (status active) foydalanuvchini talab
--      qiladi: tasdiqlanmagan (pending) yoki bloklangan o'qituvchi, seansi bo'lsa ham, xodim/
--      o'quvchi ro'yxati va sinf ma'lumotini O'QIY OLMAYDI (RLS darajasida — frontend emas).
--      status bo'sh/NULL -> 'active' (mavjud foydalanuvchilar buzilmaydi).
-- Idempotent. run-all.sql + deploy.sh'da (secdef-searchpath'dan OLDIN).
-- =====================================================================

-- 1) ATOMIK OTP tekshiruvi. service_role chaqiradi; hash serverда hisoblanadi (secret serverда).
--    Eng oxirgi ishlatilmagan kodni FOR UPDATE bilan qulflaydi -> parallel so'rovlar
--    ketma-ket bajariladi -> attempts cap haqiqiy ishlaydi.
create or replace function public.otp_consume(p_phone text, p_purpose text, p_hash text, p_max int)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; v_att int;
begin
  select * into r from public.otp_codes
    where phone = p_phone and purpose = p_purpose and consumed = false
    order by "createdAt" desc limit 1
    for update;
  if not found then return jsonb_build_object('ok', false, 'nocode', true); end if;
  if r."expiresAt" < now() then return jsonb_build_object('ok', false, 'expired', true); end if;
  if coalesce(r.attempts,0) >= p_max then return jsonb_build_object('ok', false, 'locked', true); end if;
  if r."codeHash" = p_hash then
    update public.otp_codes set consumed = true where id = r.id;
    return jsonb_build_object('ok', true, 'uid', r.uid);
  end if;
  update public.otp_codes set attempts = coalesce(attempts,0) + 1 where id = r.id returning attempts into v_att;
  return jsonb_build_object('ok', false, 'remaining', greatest(0, p_max - v_att), 'locked', v_att >= p_max);
end $$;
revoke all on function public.otp_consume(text, text, text, int) from public, anon, authenticated;
grant execute on function public.otp_consume(text, text, text, int) to service_role;

-- 1b) OTP: chegaralarni tekshirish va kod qatorini yozish — BITTA tranzaksiya, umumiy qulf ostida. Avval auth-server qatorlarni
--     o'qib, keyin yozardi: bir vaqtda kelgan so'rovlar hammasi tekshiruvdan o'tib, limitdan ortiq SMS ketardi. Yangi qator
--     «yuborilmoqda» holida (consumed = true) yoziladi — SMS ketgach auth-server faollashtiradi (auth/index.cjs).
--     p_lim: { phoneHour, ipHour (0 — tekshirilmaydi), hour, day, regHour, regDay, resend (soniya) }. Qiymati yo'q chegara — rad.
--     Natija: {ok:true, id} | {ok:false, reason: phone|ip|hour|day|regHour|regDay|resend, n?, wait?}.
create index if not exists idx_otp_created on public.otp_codes("createdAt");
create or replace function public.otp_reserve(p_phone text, p_purpose text, p_hash text, p_expires timestamptz, p_uid text, p_ip text, p_lim jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare h timestamptz; d timestamptz; v_now timestamptz; n int; v_last timestamptz; v_id bigint;
  lim constant jsonb := coalesce(p_lim, '{}'::jsonb);
begin
  perform pg_advisory_xact_lock(hashtext('iqror_otp_reserve'));
  v_now := clock_timestamp(); h := v_now - interval '1 hour'; d := v_now - interval '1 day';
  select count(*) into n from public.otp_codes where phone = p_phone and "createdAt" >= h;
  if n >= coalesce((lim->>'phoneHour')::int, 0) then return jsonb_build_object('ok', false, 'reason', 'phone', 'n', n); end if;
  if coalesce((lim->>'ipHour')::int, 0) > 0 and coalesce(p_ip, '') <> '' then
    select count(*) into n from public.otp_codes where ip = p_ip and "createdAt" >= h;
    if n >= (lim->>'ipHour')::int then return jsonb_build_object('ok', false, 'reason', 'ip', 'n', n); end if;
  end if;
  select count(*) into n from public.otp_codes where "createdAt" >= h;
  if n >= coalesce((lim->>'hour')::int, 0) then return jsonb_build_object('ok', false, 'reason', 'hour', 'n', n); end if;
  select count(*) into n from public.otp_codes where "createdAt" >= d;
  if n >= coalesce((lim->>'day')::int, 0) then return jsonb_build_object('ok', false, 'reason', 'day', 'n', n); end if;
  if p_purpose = 'register' then
    select count(*) into n from public.otp_codes where purpose = 'register' and "createdAt" >= h;
    if n >= coalesce((lim->>'regHour')::int, 0) then return jsonb_build_object('ok', false, 'reason', 'regHour', 'n', n); end if;
    select count(*) into n from public.otp_codes where purpose = 'register' and "createdAt" >= d;
    if n >= coalesce((lim->>'regDay')::int, 0) then return jsonb_build_object('ok', false, 'reason', 'regDay', 'n', n); end if;
  end if;
  select max("createdAt") into v_last from public.otp_codes where phone = p_phone and purpose = p_purpose;
  if v_last > v_now - make_interval(secs => coalesce((lim->>'resend')::int, 60)) then
    return jsonb_build_object('ok', false, 'reason', 'resend',
      'wait', greatest(1, ceil(coalesce((lim->>'resend')::int, 60) - extract(epoch from (v_now - v_last)))::int));
  end if;
  insert into public.otp_codes(phone, "codeHash", purpose, "expiresAt", attempts, uid, ip, consumed, "createdAt")
    values (p_phone, p_hash, p_purpose, p_expires, 0, p_uid, p_ip, true, v_now) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.otp_reserve(text, text, text, timestamptz, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.otp_reserve(text, text, text, timestamptz, text, text, jsonb) to service_role;

-- 2a) is_staff() — FAOL status talab qiladi (pending/blocked -> xodim emas).
create or replace function app.is_staff() returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid()
    and role in ('admin','director','zavuch','kurator','teacher',
                 'hr','admin_head','finance_mgr','treasurer','marketing_mgr','reception')
    and coalesce(nullif(status,''),'active') = 'active')
$$;

-- 2b) is_teacher_for_class() — o'qituvchi FAOL bo'lishi shart (mudofaa: tasdiqlanmagan o'qituvchi
--     biriktirilgan sinf baholariga ham kira olmasin).
create or replace function app.is_teacher_for_class(ck text) returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role='teacher'
    and coalesce(nullif(status,''),'active') = 'active'
    and coalesce("assignedClasses",'[]'::jsonb) ? ck)
$$;

-- 2c) Qolgan sinf-xodim predikatlari ham FAOL status talab qiladi — BLOKLANGAN (yoki pending)
--     kurator/sinf rahbari/kassir, seansi tirik bo'lsa ham, davomat/tavsif/baho ko'ra olmasin.
--     (can_write_general / is_class_staff — shu ikkalasidan tuzilgani uchun avtomatik gated.)
--     is_admin() — alohida qoida (2e): faqat 'pending' / 'blocked' rad etiladi (Direktorni tasodifan qulflab qo'ymaslik uchun).
create or replace function app.is_homeroom_for(ck text) returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role in ('admin','zavuch','kurator','teacher')
    and coalesce(nullif(status,''),'active') = 'active'
    and coalesce("homeroomClasses",'[]'::jsonb) ? ck)
$$;
create or replace function app.is_kurator_for(ck text) returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role='kurator'
    and coalesce(nullif(status,''),'active') = 'active'
    and coalesce("assignedClasses",'[]'::jsonb) ? ck)
$$;
create or replace function app.teacher_has_subject(subj text) returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid()
    and coalesce(nullif(status,''),'active') = 'active'
    and coalesce("assignedSubjects",'[]'::jsonb) ? subj)
$$;
create or replace function app.is_cashier() returns boolean language sql stable security definer as $$
  select coalesce((select role = 'kassir' and coalesce(nullif(status,''),'active') = 'active'
                   from public.users where id = app.uid()), false)
$$;

-- 2d) OFIS ROLLARI (moliya/HR/qabul/marketing/ma'muriyat rahbari) ham FAOL status talab qiladi.
--     Audit (H1): auth-hardening is_staff/is_cashier'ga status tekshiruvini qo'shgan, LEKIN bu
--     predikatlar (roles-rbac.sql / reception-access.sql'da ta'riflangan) gated EMAS edi. Natijada
--     status='blocked' qilingan finance/HR/reception hisob, GoTrue tokeni tirik bo'lgani uchun,
--     RLS orqali OYLIK / PII / to'lov (apply_payment) ni O'QIY/YOZA olardi. Bu yerda QAYTA ta'riflaymiz
--     (auth-hardening roles-rbac/reception-access'DAN KEYIN, secdef-searchpath'DAN OLDIN ishga tushadi,
--     shuning uchun bu ta'riflar g'olib bo'ladi; search_path keyin secdef-searchpath'da qayta mahkamlanadi).
--     Rol ro'yxatlari roles-rbac.sql bilan BIR XIL — faqat status sharti qo'shildi (a'zolik o'zgarmadi).
--     is_admin() — 2e.
create or replace function app.is_admin_head() returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role in ('director','admin','admin_head')
    and coalesce(nullif(status,''),'active') = 'active')
$$;
create or replace function app.is_hr() returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role in ('director','hr')
    and coalesce(nullif(status,''),'active') = 'active')
$$;
create or replace function app.is_finance() returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role in ('director','finance_mgr','treasurer')
    and coalesce(nullif(status,''),'active') = 'active')
$$;
create or replace function app.is_marketing() returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role in ('director','marketing_mgr')
    and coalesce(nullif(status,''),'active') = 'active')
$$;
create or replace function app.is_reception() returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role = 'reception'
    and coalesce(nullif(status,''),'active') = 'active')
$$;

-- 2e) is_admin() — Direktor. Avval holat umuman tekshirilmasdi: «kutilmoqda» holatiga o'tkazilgan ikkinchi direktorni sahifa kiritmasdi,
--     lekin uning seansi bazada to'liq huquqda qolardi. Endi 'pending' va 'blocked' — Direktor emas (admin.html kirish darvozasi bilan bir
--     xil shart). Holati bo'sh, NULL yoki boshqa (eski) qiymatdagi Direktor avvalgidek ishlaydi — hech kim tasodifan qulflanmaydi.
create or replace function app.is_admin() returns boolean language sql stable security definer as $$
  select exists(select 1 from public.users where id = app.uid() and role = 'director'
    and coalesce(status, '') not in ('pending', 'blocked'))
$$;

notify pgrst, 'reload schema';
