\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: bir-amalda.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- bir-amalda.sql — bir nechta qatorni BITTA amalda saqlash: internet o'rtada uzilsa yarim yozilgan holat qolmaydi.
--   attendance_mark_day      — sinfning bitta kunlik davomati. Avval sahifa butun oyni o'qib, bitta kunni qo'shib, oyni qaytarib yozardi: ikki
--                              xodim bir vaqtda (hatto har xil kunni) saqlasa, birining belgisi yo'qolardi. Endi faqat shu kun qo'shiladi.
--   class_supervisor_set     — sinf rahbarini almashtirish: eski rahbardan olish va yangisiga berish birga bajariladi yoki hech biri.
--   price_table_save         — narx jadvali: hamma narx birga yoziladi yoki hech biri.
--   Uchalasi SECURITY INVOKER: huquqni jadvallarning avvalgi RLS siyosatlari va triggerlari tekshiradi — yangi huquq berilmaydi. Eski yo'l
--   (jadvalga to'g'ridan-to'g'ri yozish) ham ishlayveradi — oldin ochilgan sahifalar uchun.
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
-- =====================================================================

-- ---------- Davomat: bitta kun ----------
-- p_marks: [{sid, s, was, touched}] — sid (o'quvchi kaliti), s (yangi belgi), was (ekran ochilganda ko'ringan belgi, '' — yo'q),
--   touched (foydalanuvchi shu o'quvchi belgisini bosgan). Tegilmagan va shu orada boshqa xodim o'zgartirgan belgi ustiga yozilmaydi (kept) —
--   sahifadagi avvalgi qoida, endi qator qulfi ostida. Javob: {saved: [sid], kept: [sid], failed: [{sid, err}]} — bitta o'quvchining xatosi
--   qolganlarini to'xtatmaydi.
create or replace function public.attendance_mark_day(p_class text, p_month text, p_day text, p_marks jsonb) returns jsonb
language plpgsql volatile security invoker set search_path = public, app, pg_temp as $$
declare r record; v_cur jsonb; v_saved jsonb := '[]'; v_kept jsonb := '[]'; v_fail jsonb := '[]';
begin
  if coalesce(p_month, '') !~ '^\d{4}-(0[1-9]|1[0-2])$' or coalesce(p_day, '') !~ '^(0[1-9]|[12]\d|3[01])$' or coalesce(btrim(p_class), '') = '' then
    raise exception 'Davomat: sinf, oy (YYYY-MM) yoki kun (01–31) noto''g''ri' using errcode = '22023';
  end if;
  if p_marks is null or jsonb_typeof(p_marks) <> 'array' or jsonb_array_length(p_marks) > 200 then
    raise exception 'Davomat: ro''yxat noto''g''ri (ko''pi bilan 200 o''quvchi)' using errcode = '22023';
  end if;
  -- tartib doim bir xil — ikki xodim bir vaqtda saqlasa o'zaro qulflanish bo'lmaydi
  for r in select distinct on (x ->> 'sid') btrim(coalesce(x ->> 'sid', '')) as sid, coalesce(x ->> 's', '') as s, coalesce(x ->> 'was', '') as was,
                  coalesce(x ->> 'touched', '') = 'true' as touched
             from jsonb_array_elements(p_marks) x order by x ->> 'sid' loop
    begin
      if r.sid = '' then raise exception 'o''quvchi ID''si yo''q' using errcode = '22023'; end if;
      select case when jsonb_typeof(a.days) = 'object' then a.days else '{}'::jsonb end into v_cur
        from public.attendance a where a.id = r.sid || '__' || p_month for update;
      if not r.touched and coalesce(v_cur ->> p_day, '') <> r.was then
        v_kept := v_kept || to_jsonb(r.sid); continue;
      end if;
      insert into public.attendance (id, "studentId", "classKey", month, days)
        values (r.sid || '__' || p_month, r.sid, p_class, p_month, coalesce(v_cur, '{}'::jsonb) || jsonb_build_object(p_day, r.s))
        on conflict (id) do update set "classKey" = excluded."classKey",
          days = case when jsonb_typeof(attendance.days) = 'object' then attendance.days else '{}'::jsonb end || jsonb_build_object(p_day, excluded.days -> p_day)
        -- oyning birinchi belgisi: qator yuqorida hali yo'q edi (qulflanmadi), lekin shu orada boshqa xodim uni yaratgan bo'lishi mumkin
        where r.touched or coalesce(case when jsonb_typeof(attendance.days) = 'object' then attendance.days ->> p_day end, '') = r.was;
      if not found then v_kept := v_kept || to_jsonb(r.sid); continue; end if;
      v_saved := v_saved || to_jsonb(r.sid);
    exception when others then
      v_fail := v_fail || jsonb_build_object('sid', r.sid, 'err', case when sqlstate = '42501' and sqlerrm like '%row-level security%' then '42501' else sqlerrm end);
    end;
  end loop;
  return jsonb_build_object('saved', v_saved, 'kept', v_kept, 'failed', v_fail);
end $$;
revoke all on function public.attendance_mark_day(text, text, text, jsonb) from public, anon;
grant execute on function public.attendance_mark_day(text, text, text, jsonb) to authenticated;

-- ---------- Sinf rahbari ----------
-- p_key — sinf kaliti, p_old — sinf nomi o'zgargan bo'lsa eski kalit (yo'q — null), p_uid — yangi rahbar ('' — rahbarsiz).
--   Qoida — sahifadagi reconcileSupervisor bilan bir xil: bitta sinf — bitta rahbar (homeroomClasses); faqat kurator bo'lgan xodimning eski
--   usuldagi assignedClasses biriktiruvi ham olinadi; o'qituvchining assignedClasses'i (dars beradigan sinflari) o'zgarmaydi.
--   Yangi rahbar — faol xodim hisobi: kurator yoki o'qituvchi (sahifa ro'yxati), O'IBDO' yoki «admin» (app.is_homeroom_for shu rollarni
--   taniydi), asosiy yoki qo'shimcha lavozim. Shu sinfning hozirgi rahbari qayta yuborilsa (sinfning boshqa maydoni tahrirlanganda sahifa
--   shunday qiladi) — hisobi bloklangan yoki lavozimi o'zgargan bo'lsa ham xato chiqmaydi, biriktiruv avvalgidek qoladi.
--   Ikki oynadan bir vaqtda tayinlansa — navbat bilan (bitta umumiy qulf): sinf ikki rahbarli bo'lib qolmaydi, oxirgisi qoladi.
create or replace function public.class_supervisor_set(p_key text, p_old text default null, p_uid text default '') returns jsonb
language plpgsql volatile security invoker set search_path = public, app, pg_temp as $$
declare u record; v_h jsonb; v_a jsonb; v_h0 jsonb; v_a0 jsonb; v_n int := 0; v_k text := btrim(coalesce(p_key, '')); v_uid text := btrim(coalesce(p_uid, ''));
        v_old text := nullif(btrim(coalesce(p_old, '')), '');
begin
  if not app.is_admin() then raise exception 'Sinf rahbarini faqat Direktor biriktiradi' using errcode = '42501'; end if;
  if v_k = '' then raise exception 'Sinf kaliti yo''q' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtext('iqror_sinf_rahbari'));
  if v_uid <> '' then
    select x.role, x."extraRoles", x.status, x."homeroomClasses", x."assignedClasses" into u from public.users x where x.id = v_uid;
    if not found then raise exception 'Tanlangan xodim hisobi topilmadi — sahifani yangilang' using errcode = 'P0002'; end if;
    if not (coalesce(u."homeroomClasses" ?| array_remove(array[v_k, v_old], null), false)
            or app.u_has(u.role, u."extraRoles", 'kurator') and coalesce(u."assignedClasses" ?| array_remove(array[v_k, v_old], null), false)) then
      if coalesce(nullif(u.status, ''), 'active') <> 'active' then
        raise exception 'Sinf rahbari biriktirilmadi: tanlangan xodimning hisobi faol emas' using errcode = '22023';
      end if;
      if not (u.role = 'admin' or app.u_has(u.role, u."extraRoles", 'kurator') or app.u_has(u.role, u."extraRoles", 'teacher') or app.u_has(u.role, u."extraRoles", 'zavuch')) then
        raise exception 'Sinf rahbari biriktirilmadi: tanlangan hisobda «Kurator» yoki «O‘qituvchi» lavozimi yo‘q' using errcode = '22023';
      end if;
    end if;
  end if;
  for u in select x.id, x.role, x."extraRoles", x."homeroomClasses", x."assignedClasses" from public.users x
            where x.id = v_uid or x."homeroomClasses" ?| array_remove(array[v_k, v_old], null) or x."assignedClasses" ?| array_remove(array[v_k, v_old], null)
            order by x.id for update loop
    v_h0 := case when jsonb_typeof(u."homeroomClasses") = 'array' then u."homeroomClasses" else '[]'::jsonb end;
    v_a0 := case when jsonb_typeof(u."assignedClasses") = 'array' then u."assignedClasses" else '[]'::jsonb end;
    v_h := v_h0; v_a := v_a0;
    if v_old is not null and v_old <> v_k then v_h := v_h - v_old; end if;
    if u.id = v_uid then
      if not v_h ? v_k then v_h := v_h || to_jsonb(v_k); end if;
    else v_h := v_h - v_k; end if;
    if u.role = 'kurator' or (app.u_has(u.role, u."extraRoles", 'kurator') and not app.u_has(u.role, u."extraRoles", 'teacher')) then
      if v_old is not null and v_old <> v_k then v_a := v_a - v_old; end if;
      if u.id <> v_uid then v_a := v_a - v_k; end if;
    end if;
    if v_h <> v_h0 or v_a <> v_a0 then
      update public.users set "homeroomClasses" = v_h, "assignedClasses" = case when v_a <> v_a0 then v_a else "assignedClasses" end where id = u.id;
      v_n := v_n + 1;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'changed', v_n);
end $$;
revoke all on function public.class_supervisor_set(text, text, text) from public, anon;
grant execute on function public.class_supervisor_set(text, text, text) to authenticated;

-- ---------- Narx jadvali ----------
-- p_rows: [{id, grade, track, lang, amount, order}]. Bitta noto'g'ri qator bo'lsa hech biri yozilmaydi.
create or replace function public.price_table_save(p_rows jsonb) returns jsonb
language plpgsql volatile security invoker set search_path = public, app, pg_temp as $$
declare v_bad text; v_n int;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 500 then
    raise exception 'Narx jadvali: ro''yxat noto''g''ri' using errcode = '22023';
  end if;
  select coalesce(nullif(x ->> 'id', ''), '—') into v_bad from jsonb_array_elements(p_rows) x
   where coalesce(btrim(x ->> 'id'), '') = '' or jsonb_typeof(x -> 'amount') is distinct from 'number' or (x ->> 'amount')::numeric < 0 or (x ->> 'amount')::numeric >= 1e12
   limit 1;
  if found then raise exception 'Narx jadvali: «%» narxi noto''g''ri — hech narsa saqlanmadi', v_bad using errcode = '22023'; end if;
  insert into public.price_table (id, grade, track, lang, amount, "order", "updatedAt")
    select distinct on (x.id) x.id, coalesce(x.grade, 0), coalesce(x.track, ''), coalesce(nullif(x.lang, ''), 'uz'), x.amount, x."order", now()
      from jsonb_to_recordset(p_rows) as x(id text, grade int, track text, lang text, amount numeric, "order" numeric) order by x.id
    on conflict (id) do update set grade = excluded.grade, track = excluded.track, lang = excluded.lang, amount = excluded.amount, "order" = excluded."order", "updatedAt" = now();
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'n', v_n);
end $$;
revoke all on function public.price_table_save(jsonb) from public, anon;
grant execute on function public.price_table_save(jsonb) to authenticated;

notify pgrst, 'reload schema';
