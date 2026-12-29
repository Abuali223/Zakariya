\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: audit-11-elon.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- AUDIT-11 (to'liq audit, 2026-11-18) — KABINET, SINF E'LONLARI, SAYT (sinovi: test-audit-11-elon.sql).
--
-- 1) XODIM HISOBIGA FARZAND BOG'LASH — DIREKTOR TASDIG'I BILAN (A7-01).
--    Muammo: O'IBDO' va qabulxona (asosiy yoki qo'shimcha lavozim) har o'quvchining maxfiy kodini ko'radi (student_codes sc_sel) va
--    claim_child bilan istalgan bolani o'z hisobiga ulab, uning baho, davomat, monitoring, sog'liq kartasi va hamshira yozuvlarini
--    «ota-ona» sifatida o'qiy olardi (RLS bu rollarga ularni bermaydi; haqiqiy ota-onaga xabar ham bormasdi).
--    Yechim: child_claims.status 'pending' (parent-student-links.sql shu holatni oldindan ko'zda tutgan). claim_child (payer-code-mask.sql)
--    kod ko'radigan xodimning bog'lanishini 'pending' yozadi; owns_child / owns_student_doc, Telegram, e'lonlar, avtobus faqat 'active'ni
--    hisoblaydi. Direktor «✅ Tasdiqlash» → «Xodim hisobiga farzand bog‘lash»da (admin.html) haqiqiy farzandi ekanini kartadagi ota-ona
--    ma'lumoti bilan solishtirib tasdiqlaydi (public.child_claim_decide — faqat Direktor; tasdiq: 'active' + approvedBy/approvedAt, rad:
--    bog'lanish o'chiriladi). Har qaror o'zgarishlar tarixiga yoziladi (child_claims change_log triggeri). Kod ko'rmaydigan xodim
--    (o'qituvchi, kurator, HR, kassir, hamshira…) va oddiy ota-ona — avvalgidek darhol; Direktor — darhol (u baribir hamma o'quvchini ko'radi).
--    HIMOYA TO'RI (har deployda, app.child_claims_review): kod ko'radigan xodim hisobidagi Direktor tasdiqlamagan FAOL bog'lanish ->
--    'pending' — bu tuzatishdan oldin claim_child orqali yozilganlari ham, keyin shunday lavozim berilgan hisobniki ham.
-- 2) E'LON TAHRIRLANSA — TELEGRAM NAVBATI HAM (A7-02). Navbat yozuvi (notify_queue 'ann__<id>') e'lon yozilganda nusxa (sinflar,
--    sarlavha, matn) oladi; tahrir (✏️) navbatga yetmasdi — tinch soatda yoki cron oralig'ida tuzatilgan e'lon (masalan, «Butun maktab»
--    adashib belgilanib, keyin 5-A ga o'zgartirilgan) Telegram'da ESKI matn bilan ESKI auditoriyaga (butun maktabga) ketardi. Endi hali
--    yuborilmagan ('pending') yozuv tahrir bilan yangilanadi. Yuborilgan xabar qayta yuborilmaydi (takror xabar bo'lmasin).
-- 3) ISHDAN KETGAN O'QITUVCHI (A7-05): teachers_public (ommaviy sayt «O‘qituvchilar» va kabinet «Ustozga reyting» ro'yxati) — holati
--    «chiqdi» va ketish kuni (stopFrom) o'tgan yoki yozilmagan o'qituvchisiz (ketish kunining o'zi hali ish kuni — kassa_emp_left /
--    child_card qoidasi). Qator maosh tarixi uchun saqlanadi — faqat ommaga ko'rinmaydi.
-- Amaldagi ta'rifi o'z faylida tahrirlangan (shu yerda emas): claim_child (payer-code-mask.sql), my_child_class_keys / ann_visible
--   (notify-settings.sql — A7-03, A7-04, A3-09), issue_doc_token (public-close.sql — A7-07), tg_unlink / tg_announce_recipients
--   (telegram.sql — A7-09, A3-09).
-- Idempotent (create or replace, add column if not exists, drop trigger if exists) — har deployda qayta ishga tushirishga xavfsiz.
-- =====================================================================

-- ---------- 1) Xodim hisobiga farzand bog'lash ----------
alter table public.child_claims add column if not exists "approvedBy" text;          -- tasdiqlagan Direktor (uid)
alter table public.child_claims add column if not exists "approvedAt" timestamptz;

-- Qaror: p_approve = true — bog'lanish faollashadi (approvedBy — himoya to'ri uni qayta o'tkazmaydi). Faqat 'pending' bog'lanish.
--   Direktor — istalgan so'rov. SINF RAHBARI (egasi qarori, 2026-12-29; oila-qoidalar.sql) — faqat hisob telefoni kartaga mos kelmagan va
--   HOZIR o'z sinfidagi bolaning so'rovi, o'z hisobinikidan tashqari (app.curator_claims). Shu orada bola boshqa hisobga bog'langan bo'lsa,
--   rahbar emas, Direktor hal qiladi (claim_child dagi «boshqa hisobga bog'langan bola» qoidasi) — so'rov Direktor navbatiga o'tadi.
--   Rad: Direktor navbatidagi so'rov avvalgidek o'chiriladi (xodim keyin yana so'rashi mumkin); telefon sababli so'rov 'rejected' bo'lib
--   qoladi — hech narsa ochmaydi, ota-ona natijani kabinetda ko'radi.
create or replace function public.child_claim_decide(p_id text, p_approve boolean) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_st text; v_rv text; v_uid text; v_doc text; v_dir boolean := app.is_admin();
begin
  if not v_dir and not exists (select 1 from app.curator_claims() q where q.id = p_id and app.uid() = any(q.curators)) then
    -- rahbarning o'z sinfidagi, allaqachon ko'rilgan so'rovi (Direktor yoki o'zi boshqa oynada hal qilgan) — xato emas
    if exists (select 1 from public.child_claims cc join public.students s on s.id = app.claim_row(cc."studentId", cc.code)
                 join lateral app.class_curators(app.student_class_key(s.lang, s.grade, s."classLetter", s.track)) c on c.uid = app.uid()
                where cc.id = p_id and cc.uid <> c.uid and cc.status in ('active', 'rejected')) then
      return jsonb_build_object('ok', false, 'reason', 'not_pending');
    end if;
    raise exception 'Farzand bog''lanishini faqat Direktor tasdiqlaydi (telefoni mos kelmagan ota-onani — o''z sinfi rahbari)' using errcode = '42501';
  end if;
  if coalesce(p_id, '') = '' or p_approve is null then return jsonb_build_object('ok', false, 'reason', 'bad_request'); end if;
  -- Bir bola bo'yicha qarorlar navbat bilan (claim_child ham shu qulfni oladi): aks holda bir vaqtdagi ikki tasdiq bir-birini ko'rmay,
  --   ikkalasi ham faol bo'lardi va ikkinchisi Direktorga o'tmasdi. Qulfdan keyin holat qaytadan o'qiladi.
  select app.claim_row(cc."studentId", cc.code) into v_doc from public.child_claims cc where cc.id = p_id;
  if v_doc is not null then perform pg_advisory_xact_lock(hashtext('iqror_claim_kid:' || v_doc)); end if;
  select cc.status, cc.review, cc.uid, app.claim_row(cc."studentId", cc.code) into v_st, v_rv, v_uid, v_doc from public.child_claims cc where cc.id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  if v_st is distinct from 'pending' or (v_rv is null and not v_dir) then return jsonb_build_object('ok', false, 'reason', 'not_pending'); end if;
  if p_approve then
    if not v_dir and exists (
         select 1 from public.child_claims o join public.students s on s.id = v_doc
          where o.uid <> v_uid and coalesce(nullif(o.status, ''), 'active') = 'active' and o."studentId" in (s.id, s."studentId")
            and not exists (select 1 from public.users u where u.id = o.uid and u.status = 'blocked')
            and app.claim_row(o."studentId", o.code) = v_doc) then
      update public.child_claims set review = null, "updatedAt" = now() where id = p_id;
      return jsonb_build_object('ok', false, 'reason', 'director');
    end if;
    update public.child_claims set status = 'active', "approvedBy" = app.uid(), "approvedAt" = now(), "updatedAt" = now() where id = p_id;
    return jsonb_build_object('ok', true, 'status', 'active');
  end if;
  if v_rv is not null then
    update public.child_claims set status = 'rejected', "approvedBy" = app.uid(), "approvedAt" = now(), "updatedAt" = now() where id = p_id;
  else
    delete from public.child_claims where id = p_id;
  end if;
  return jsonb_build_object('ok', true, 'status', 'rejected');
end $$;
revoke all on function public.child_claim_decide(text, boolean) from public, anon;
grant execute on function public.child_claim_decide(text, boolean) to authenticated, service_role;

-- Himoya to'ri: kod ko'radigan xodim (O'IBDO' / qabulxona — asosiy yoki qo'shimcha lavozim; claim_child dagi qoida bilan bir xil, Direktor
--   kirmaydi) hisobidagi Direktor tasdiqlamagan FAOL bog'lanishlar -> 'pending'. Konservativ: faqat Direktor tasdig'ini qo'shadi; Direktor
--   tasdiqlagan (approvedBy) bog'lanishga tegmaydi — qayta chaqiruv hech narsani o'zgartirmaydi. O'tkazilgan bog'lanish ID'lari qaytariladi.
create or replace function app.child_claims_review() returns text[]
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v text[];
begin
  with moved as (
    update public.child_claims cc set status = 'pending', "updatedAt" = now()
     where coalesce(nullif(cc.status, ''), 'active') = 'active' and cc."approvedBy" is null
       and exists (select 1 from public.users u where u.id = cc.uid
                    and (app.u_has(u.role, u."extraRoles", 'zavuch') or app.u_has(u.role, u."extraRoles", 'reception')))
    returning cc.id)
  select coalesce(array_agg(id order by id), '{}'::text[]) into v from moved;
  return v;
end $$;
revoke all on function app.child_claims_review() from public, anon, authenticated;

-- Yozish paytidagi qo'riqchi (himoya to'rining davomi; mustaqil tekshiruv 2-raund): kod ko'radigan xodim hisobidagi bog'lanish (O'IBDO' /
--   qabulxona — asosiy, qo'shimcha yoki bloklashdan OLDINGI lavozim) Direktor tasdig'isiz 'active' holatga O'TMAYDI — 'pending' bo'ladi.
--   Sabab: himoya to'ri faqat FAOL bog'lanishlarni ko'radi; deploy paytida bloklangan hisobning bog'lanishi 'revoked' (user_block) edi va
--   user_unblock uni tasdiqsiz yana 'active' qilardi (A7-01 dagi o'zi bog'lagan bola — Direktor tasdig'isiz qaytardi). Direktor tasdiqlagani
--   (approvedBy), oddiy ota-ona va boshqa xodimlar — o'zgarishsiz; allaqachon faol bog'lanishning boshqa ustunlari yangilanganda tegilmaydi.
create or replace function app.child_claim_staff_gate() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  -- Ish hisoblari (buxgalter, sotuvchi) farzand biriktirmaydi — claim_child'dagi qoida boshqa har qanday yo'lda ham (Direktor tasdig'i,
  --   xizmat yozuvi): bunday hisobdagi bog'lanish 'active' holatga o'tmaydi (to'g'ridan-to'g'ri REST yozuvi — cc_ins = false, audit-4.sql).
  --   Blokdan chiqarish (user_unblock) ish hisobining bog'lanishini qaytarmaydi; allaqachon faol eski bog'lanishga tegilmaydi.
  if coalesce(nullif(new.status, ''), 'active') = 'active'
     and (tg_op = 'INSERT' or coalesce(nullif(old.status, ''), 'active') <> 'active')
     and exists (select 1 from public.users u where u.id = new.uid and u.role in ('accountant', 'sales')) then
    raise exception 'Bu ish hisobiga (buxgalter / sotuvchi) farzand biriktirilmaydi — ota-ona hisobidan foydalaning' using errcode = '42501';
  end if;
  if coalesce(nullif(new.status, ''), 'active') = 'active' and new."approvedBy" is null
     and (tg_op = 'INSERT' or coalesce(nullif(old.status, ''), 'active') <> 'active')
     and exists (select 1 from public.users u where u.id = new.uid
                  and (app.u_has(u.role, u."extraRoles", 'zavuch') or app.u_has(u.role, u."extraRoles", 'reception')
                       or coalesce(u."blockedRole", '') in ('zavuch', 'reception'))) then
    new.status := 'pending';
  end if;
  return new;
end $$;
revoke all on function app.child_claim_staff_gate() from public, anon, authenticated;
drop trigger if exists trg_child_claims_staff_gate on public.child_claims;
create trigger trg_child_claims_staff_gate before insert or update of status on public.child_claims
  for each row execute function app.child_claim_staff_gate();

-- HAR DEPLOYDA (bir martalik emas). Zanjirda change_log yozilmaydi (iqror.migrating) — o'tkazilganlar shu NOTICE'da: bog'lanish ID'lari
--   (uid__studentId; ism / kod yo'q; birinchi 20 tasi, qolgani «… yana N»). > 0 bo'lsa — «OGOHLANTIRISH: » (deploy.sh chiqishida ko'rinadi).
do $$
declare v text[]; n int;
begin
  v := app.child_claims_review(); n := coalesce(cardinality(v), 0);
  if n > 0 then
    raise notice 'OGOHLANTIRISH: % ta farzand bog''lanishi (o''quvchi kodlarini ko''radigan xodim hisobi — O''IBDO'' / qabulxona) Direktor tasdig''iga o''tkazildi: % — «✅ Tasdiqlash» → «Xodim hisobiga farzand bog‘lash»da ko''rib chiqing',
      n, array_to_string(v[1:20], ', ') || case when n > 20 then ', … yana ' || (n - 20) else '' end;
  else
    raise notice 'Farzand bog''lanishlari: Direktor tasdig''iga o''tkaziladigan xodim bog''lanishi yo''q (0)';
  end if;
end $$;

-- ---------- 2) E'lon tahrirlansa — Telegram navbatidagi nusxa ham ----------
-- Faqat sinflar / sarlavha / matn / muddat o'zgarganda (📌 qadash — Telegram'ga ta'sir qilmaydi). Xato yutilmaydi: navbat yangilanmay
--   qolsa, eski matn eski auditoriyaga ketardi — undan ko'ra tahrir rad etilsin (bitta qatorli yangilash, amalda xato bermaydi).
--   A9-F4 (audit 2026-12-15): muddat ("expiresAt") ham nusxada (telegram.sql tg_queue_announce) — ishchi muddati o'tgan e'lonni Telegram'da
--   yubormaydi; muddat uzaytirilsa, qisqartirilsa yoki olib tashlansa — hali yuborilmagan nusxa ham yangilanadi.
create or replace function app.tg_requeue_announce() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if new."classKeys" is distinct from old."classKeys" or new.title is distinct from old.title or new.body is distinct from old.body
     or new."expiresAt" is distinct from old."expiresAt" then
    update public.notify_queue
       set payload = coalesce(payload, '{}'::jsonb)
                     || jsonb_build_object('classKeys', new."classKeys", 'title', new.title, 'body', new.body, 'expiresAt', new."expiresAt")
     where id = 'ann__' || new.id and status = 'pending';
  end if;
  return null;
end $$;
revoke all on function app.tg_requeue_announce() from public, anon, authenticated;
drop trigger if exists trg_tg_requeue_announce on public.class_announcements;
create trigger trg_tg_requeue_announce after update of "classKeys", title, body, "expiresAt" on public.class_announcements
  for each row execute function app.tg_requeue_announce();
-- A9-F4: shu tuzatishdan oldin navbatga tushgan, hali yuborilmagan e'lon nusxalariga muddat qo'shiladi (maydoni yo'qlariga; har deployda xavfsiz).
update public.notify_queue q
   set payload = coalesce(q.payload, '{}'::jsonb) || jsonb_build_object('expiresAt', a."expiresAt")
  from public.class_announcements a
 where q.type = 'announce' and q.status = 'pending' and q.ref = a.id and not (coalesce(q.payload, '{}'::jsonb) ? 'expiresAt');

-- ---------- 3) Ishdan ketgan o'qituvchi ommaviy ro'yxatda yo'q ----------
-- Ustunlar staff-access.sql dagi bilan AYNAN bir xil (ko'rinish ustuni o'chirilmaydi / o'zgarmaydi). Bugun — Toshkent kuni (anon uchun
--   app.* funksiyasiz: ko'rinishdagi funksiyani chaqiruvchining o'zi bajara olishi kerak).
create or replace view public.teachers_public as
  select id, name, photo, "subject_uz", "subject_ru",
         rating, years, certs, avg, votes, "order"
  from public.teachers t
  where not (coalesce(t."payStatus", '') = 'chiqdi'
             and not (left(coalesce(t."stopFrom", ''), 10) ~ '^\d{4}-\d{2}-\d{2}$'
                      and left(t."stopFrom", 10) >= to_char(now() at time zone 'Asia/Tashkent', 'YYYY-MM-DD')));
grant select on public.teachers_public to anon, authenticated;
revoke all on public.teachers_public from public;
grant select on public.teachers_public to service_role;

notify pgrst, 'reload schema';
