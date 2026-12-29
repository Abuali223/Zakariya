\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: student-docs.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- student-docs.sql — bolaning HUJJAT RAQAMLARI va SOG'LIQ IZOHI (egasining qarori, 2026-12-29):
--   student_private.pinfl (JSHSHIR), metrika (tug'ilganlik guvohnomasi) va health ni faqat DIREKTOR va HAMSHIRA o'qiydi (ota-ona —
--   o'z farzandinikini, avvalgidek). Qabulxona faqat KIRITADI / ALMASHTIRADI: qiymat unga qaytmaydi, «kiritilgan» belgisi ko'rinadi.
--   O'IBDO' va boshqalar — ko'rmaydi.
--   * MA'LUMOT KO'CHIRILMAYDI: uch ustun o'z joyida qoladi, faqat o'qish yo'llari ajratiladi (RLS qator beradi, ustunni ajrata olmaydi).
--   * student_private jadvali — Direktor (o'qish/yozish) va farzandi bog'langan ota-ona (o'qish). Qabulxona va O'IBDO' jadvalni endi
--     to'g'ridan-to'g'ri o'qimaydi va yozmaydi.
--   * public.student_private_open — qolgan maydonlar (telefon, manzil, ota-ona …) + hasPinfl / hasMetrika / hasHealth belgilari:
--     Direktor, O'IBDO', qabulxona. student_private'ga yangi ustun qo'shilsa, bu yerga ONGLI ravishda qo'shiladi (aks holda yopiq).
--   * public.student_docs — uch maydonning o'zi: Direktor va hamshira (telefon va manzilsiz).
--   * public.student_private_put(id, {maydon: qiymat}) — qabulxona (va Direktor) yozuvi: faqat YUBORILGAN maydonlar; uch maydonda
--     bo'sh qiymat E'TIBORSIZ (o'chirmaydi) — o'chirish faqat Direktorda, kartaning o'zidan.
--   * Yangilanishdan oldin ochilgan qabulxona sahifasi: telefonlarni ko'rsatmaydi va saqlashda ruxsat xatosini beradi, hech narsa
--     o'chirmaydi — sahifani yangilash kerak. Direktor va ota-ona sahifalari o'zgarmaydi.
--   * Orqaga qaytarish: oldingi zanjir (reception-access.sql) priv_* qoidalarini o'zi tiklaydi; ko'rinishlar va funksiya qolsa zarari yo'q.
-- Idempotent. run-all.sql: reception-access.sql, discounts.sql va staff-d6.sql dan KEYIN, rls-timing.sql dan OLDIN.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
-- =====================================================================

-- 1) Jadvalning o'zi: Direktor va ota-ona (o'z farzandi). priv_del — avvalgidek (Direktor).
drop policy if exists priv_sel on public.student_private;
create policy priv_sel on public.student_private for select using (app.is_admin() or app.owns_student_doc(id));
drop policy if exists priv_ins on public.student_private;
create policy priv_ins on public.student_private for insert with check (app.is_admin());
drop policy if exists priv_upd on public.student_private;
create policy priv_upd on public.student_private for update using (app.is_admin()) with check (app.is_admin());

-- 2) Qabulxona va O'IBDO' uchun — hujjat raqami va sog'liq izohisiz. Rol tekshiruvi qatorga bog'liq emas (bir marta hisoblanadi).
create or replace view public.student_private_open with (security_barrier = true) as
  select p.id, p."parentPhone", p."parentPhone2", p.guardian, p."birthDate", p."prevSchool", p.address, p."livesWith", p.interests, p.clubs,
         p."fatherName", p."fatherWork", p."motherName", p."motherWork", p."hearAbout",
         p."specialCategory", p."teacherId", p."contractAmount", p."siblingDiscount", p."referrerId",
         coalesce(btrim(p.pinfl), '') <> ''   as "hasPinfl",
         coalesce(btrim(p.metrika), '') <> '' as "hasMetrika",
         coalesce(btrim(p.health), '') <> ''  as "hasHealth"
    from public.student_private p
   where (select app.is_admin()) or (select app.is_zavuch()) or (select app.is_reception());
revoke all on public.student_private_open from public, anon, authenticated;
grant select on public.student_private_open to authenticated, service_role;

-- 3) Hujjat raqamlari va sog'liq izohi — Direktor va hamshira.
create or replace view public.student_docs with (security_barrier = true) as
  select p.id, p.pinfl, p.metrika, p.health
    from public.student_private p
   where (select app.is_admin()) or (select app.is_nurse());
revoke all on public.student_docs from public, anon, authenticated;
grant select on public.student_docs to authenticated, service_role;

-- 4) Yozish (qabulxona). Chegirma maydonlari (toifa, kontrakt, aka-uka, tavsiya) bu yerda YO'Q — faqat so'rov orqali (discount-approval.sql).
create or replace function public.student_private_put(p_id text, p_patch jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_open constant text[] := array['parentPhone', 'parentPhone2', 'guardian', 'birthDate', 'prevSchool', 'address', 'livesWith', 'interests', 'clubs',
                                  'fatherName', 'fatherWork', 'motherName', 'motherWork', 'hearAbout'];
  v_docs constant text[] := array['pinfl', 'metrika', 'health'];
  v_id text := coalesce(p_id, ''); d jsonb := '{}'::jsonb; k text; v jsonb;
begin
  if not (app.is_admin() or app.is_reception()) then
    raise exception 'O''quvchining maxfiy ma''lumotini faqat Direktor va qabulxona kiritadi' using errcode = '42501';
  end if;
  if jsonb_typeof(p_patch) is distinct from 'object' then raise exception 'Maydonlar noto''g''ri yuborildi' using errcode = '22023'; end if;
  for k, v in select * from jsonb_each(p_patch) loop
    if jsonb_typeof(v) not in ('string', 'null', 'number') then raise exception 'Qiymat matn bo''lishi kerak: %', k using errcode = '22023'; end if;
    if k = any(v_docs) then
      if btrim(coalesce(v #>> '{}', '')) <> '' then d := d || jsonb_build_object(k, btrim(v #>> '{}')); end if;   -- bo'sh — tegilmaydi
    elsif k = any(v_open) then d := d || jsonb_build_object(k, v);
    else raise exception 'Bu maydon shu yerdan yozilmaydi: %', k using errcode = '22023'; end if;
  end loop;
  perform 1 from public.students s where s.id = v_id for key share;   -- o'chirilgan / yo'q o'quvchiga maxfiy qator ochilmaydi
  if not found then raise exception 'O''quvchi topilmadi — sahifani yangilang' using errcode = 'P0002'; end if;
  if d <> '{}'::jsonb then
    insert into public.student_private as sp (id, pinfl, metrika, health, "parentPhone", "parentPhone2", guardian, "birthDate", "prevSchool", address,
                "livesWith", interests, clubs, "fatherName", "fatherWork", "motherName", "motherWork", "hearAbout")
    values (v_id, d ->> 'pinfl', d ->> 'metrika', d ->> 'health', d ->> 'parentPhone', d ->> 'parentPhone2', d ->> 'guardian', d ->> 'birthDate',
            d ->> 'prevSchool', d ->> 'address', d ->> 'livesWith', d ->> 'interests', d ->> 'clubs', d ->> 'fatherName', d ->> 'fatherWork',
            d ->> 'motherName', d ->> 'motherWork', d ->> 'hearAbout')
    on conflict (id) do update set
      pinfl          = case when d ? 'pinfl'        then excluded.pinfl          else sp.pinfl end,
      metrika        = case when d ? 'metrika'      then excluded.metrika        else sp.metrika end,
      health         = case when d ? 'health'       then excluded.health         else sp.health end,
      "parentPhone"  = case when d ? 'parentPhone'  then excluded."parentPhone"  else sp."parentPhone" end,
      "parentPhone2" = case when d ? 'parentPhone2' then excluded."parentPhone2" else sp."parentPhone2" end,
      guardian       = case when d ? 'guardian'     then excluded.guardian       else sp.guardian end,
      "birthDate"    = case when d ? 'birthDate'    then excluded."birthDate"    else sp."birthDate" end,
      "prevSchool"   = case when d ? 'prevSchool'   then excluded."prevSchool"   else sp."prevSchool" end,
      address        = case when d ? 'address'      then excluded.address        else sp.address end,
      "livesWith"    = case when d ? 'livesWith'    then excluded."livesWith"    else sp."livesWith" end,
      interests      = case when d ? 'interests'    then excluded.interests      else sp.interests end,
      clubs          = case when d ? 'clubs'        then excluded.clubs          else sp.clubs end,
      "fatherName"   = case when d ? 'fatherName'   then excluded."fatherName"   else sp."fatherName" end,
      "fatherWork"   = case when d ? 'fatherWork'   then excluded."fatherWork"   else sp."fatherWork" end,
      "motherName"   = case when d ? 'motherName'   then excluded."motherName"   else sp."motherName" end,
      "motherWork"   = case when d ? 'motherWork'   then excluded."motherWork"   else sp."motherWork" end,
      "hearAbout"    = case when d ? 'hearAbout'    then excluded."hearAbout"    else sp."hearAbout" end;
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.student_private_put(text, jsonb) from public, anon;
grant execute on function public.student_private_put(text, jsonb) to authenticated, service_role;

-- 5) O'zgarishlar tarixi: hujjat raqami / sog'liq izohi, telefon va ota-ona F.I.Sh almashtirilsa — kim va qachon («o'zgardi»; qiymat yozilmaydi).
--    Telefon va F.I.Sh avans ko'chirish qoidasiga ham kerak (app.card_own_edit — oila-qoidalar.sql).
select app.chlog_attach('student_private', 'specialCategory,contractAmount,siblingDiscount,referrerId,teacherId,!parentPhone,!parentPhone2,!fatherName,!motherName,!pinfl,!metrika,!health');

notify pgrst, 'reload schema';
