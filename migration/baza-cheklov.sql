\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: baza-cheklov.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- baza-cheklov.sql — ma'lumot butunligi: noto'g'ri qiymat bazaning o'zida to'xtaydi (sahifa tekshiruvi — birinchi qator, bu — oxirgisi).
--   1) Pul jadvallari: summa manfiy emas va chekli (NaN ham rad), sana / oy haqiqiy ko'rinishda, faktura holati — ma'lum ro'yxatdan.
--   2) Takrorlar: ikki o'quvchiga bitta ID; bitta o'quvchi-oyga ikkita amaldagi faktura.
--   3) Faktura: pul turgan faktura to'g'ridan-to'g'ri o'chirilmaydi, o'quvchisi va oyi almashtirilmaydi; yo'q o'quvchiga faktura yozilmaydi.
--   ESKI QATORLAR TEGILMAYDI va o'rnatishni to'xtatmaydi: cheklov avval NOT VALID qo'yiladi, eski qatorlar mos bo'lsagina tasdiqlanadi
--   (VALIDATE); mos kelmaganlari soni «OGOHLANTIRISH» bo'lib chiqadi. Takror bor bo'lsa noyob indeks qurilmaydi — ro'yxati chiqadi,
--   takror tuzatilgach keyingi o'rnatishda o'zi quriladi.
--   Zanjirning o'zi eski qatorni o'zgartirsa ham to'xtamasin — cheklovlar zanjir boshida olinadi (chain-lock.sql), shu yerda qayta qo'yiladi.
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
-- =====================================================================

-- ---------- 1) Qiymat cheklovlari ----------
create or replace function app.put_check(p_tbl text, p_name text, p_expr text) returns void
language plpgsql set search_path = public, app, pg_temp as $$
declare v_n bigint;
begin
  if to_regclass('public.' || quote_ident(p_tbl)) is null then return; end if;
  execute format('alter table public.%I drop constraint if exists %I', p_tbl, p_name);
  execute format('alter table public.%I add constraint %I check (%s) not valid', p_tbl, p_name, p_expr);
  execute format('comment on constraint %I on public.%I is %L', p_name, p_tbl, 'baza-cheklov.sql');   -- keyingi o'rnatishda chain-lock.sql shu belgi bo'yicha oladi
  begin
    execute format('alter table public.%I validate constraint %I', p_tbl, p_name);
  exception when check_violation then
    execute format('select count(*) from public.%I where not (%s)', p_tbl, p_expr) into v_n;
    raise notice 'OGOHLANTIRISH: %: % ta eski qator «%» cheklovidan o''tmaydi (o''zgartirilmadi; yangi yozuvlar tekshiriladi)', p_tbl, v_n, p_name;
  end;
end $$;
revoke all on function app.put_check(text, text, text) from public, anon, authenticated;

do $$
declare
  c_day   constant text := '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$';
  c_month constant text := '^\d{4}-(0[1-9]|1[0-2])$';
begin
  -- Manfiy xarajat yo'q (0 jamlarni buzmaydi — maosh hisobi qatorida ham uchraydi). NaN eng katta son hisoblanadi — «< 1e12» uni ham rad etadi.
  perform app.put_check('expenses', 'expenses_amount_chk', $e$amount >= 0 and amount < 1e12$e$);
  perform app.put_check('expenses', 'expenses_date_chk',  format($e$coalesce(date, '') = '' or date ~ %L$e$, c_day));
  perform app.put_check('expenses', 'expenses_month_chk', format($e$coalesce(month, '') = '' or month ~ %L$e$, c_month));
  perform app.put_check('refunds',  'refunds_amount_chk', $e$amount > 0 and amount < 1e12$e$);
  perform app.put_check('refunds',  'refunds_month_chk',  format($e$coalesce(month, '') = '' or month ~ %L$e$, c_month));
  -- Faktura: 0 so'm (grant, to'liq chegirma) mumkin.
  perform app.put_check('invoices', 'invoices_amount_chk', $e$amount >= 0 and amount < 1e12 and coalesce("paidAmount", 0) < 1e12$e$);
  -- 'unpaid' — eski yozuvlardagi «to'lanmagan»
  perform app.put_check('invoices', 'invoices_status_chk', $e$coalesce(status, '') in ('', 'pending', 'unpaid', 'partial', 'paid', 'canceled', 'reversed')$e$);
  perform app.put_check('invoices', 'inv_month_chk',       format($e$month is null or month ~ %L$e$, c_month));   -- audit-4.sql dagi ('2026-13' ham o'tardi) o'rniga
end $$;

-- Boshqa fayllar qo'ygan, hali tasdiqlanmagan cheklovlar: eski qatorlar mos bo'lsa — tasdiqlanadi.
do $$
declare r record; v_n bigint; v_e text;
begin
  for r in select c.conname, c.conrelid::regclass::text as tbl, pg_get_expr(c.conbin, c.conrelid) as expr from pg_constraint c
            where c.contype = 'c' and not c.convalidated and c.connamespace = 'public'::regnamespace order by 2, 1 loop
    begin
      execute format('alter table %s validate constraint %I', r.tbl, r.conname);
    exception when check_violation then
      if r.conname not in ('expenses_amount_chk', 'expenses_date_chk', 'expenses_month_chk', 'refunds_amount_chk', 'refunds_month_chk',
                           'invoices_amount_chk', 'invoices_status_chk', 'inv_month_chk') then   -- ular yuqorida aytildi
        execute format('select count(*) from %s where not (%s)', r.tbl, r.expr) into v_n;
        raise notice 'OGOHLANTIRISH: %: % ta eski qator «%» cheklovidan o''tmaydi (o''zgartirilmadi)', r.tbl, v_n, r.conname;
      end if;
    end;
  end loop;
end $$;

-- ---------- 2) Takrorlar ----------
do $$
declare v text; v_n int;
begin
  select count(*), left(string_agg(k || ' (' || n || ')', ', ' order by k), 1500) into v_n, v
    from (select "studentId" as k, count(*) as n from public.students where coalesce("studentId", '') <> '' group by 1 having count(*) > 1) x;
  if v_n > 0 then
    raise notice 'OGOHLANTIRISH: % ta o''quvchi ID''si takror — noyoblik qo''yilmadi, avval tuzating: %', v_n, v;
  else
    create unique index if not exists students_studentid_uq on public.students ("studentId") where coalesce("studentId", '') <> '';
  end if;
  select count(*), left(string_agg(k || ' (' || n || ')', ', ' order by k), 1500) into v_n, v
    from (select "studentId" || ' / ' || month as k, count(*) as n from public.invoices
           where coalesce("studentId", '') <> '' and coalesce(month, '') <> '' and coalesce(status, '') not in ('canceled', 'reversed')
           group by 1 having count(*) > 1) x;
  if v_n > 0 then
    raise notice 'OGOHLANTIRISH: % ta o''quvchi-oyda bittadan ko''p amaldagi faktura bor — noyoblik qo''yilmadi, avval ortig''ini bekor qiling: %', v_n, v;
  else
    create unique index if not exists invoices_student_month_uq on public.invoices ("studentId", month)
      where coalesce("studentId", '') <> '' and coalesce(month, '') <> '' and coalesce(status, '') not in ('canceled', 'reversed');
  end if;
end $$;

-- ID boshqa o'quvchining hujjat kaliti (id) bilan ham to'qnashmasin — indeks faqat bitta ustunni ko'radi. Faqat ilova foydalanuvchisi
--   (JWT) yozuvi va faqat yangi kalitda; mavjud qatorni tahrirlash, tiklash, import skripti (server) — avvalgidek.
create or replace function app.student_key_clash() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_sid text := btrim(coalesce(new."studentId", ''));
begin
  if app.uid() is null or (tg_op = 'UPDATE' and v_sid = btrim(coalesce(old."studentId", ''))) then return new; end if;
  if tg_op = 'INSERT' and exists (select 1 from public.students s where s.id = new.id) then return new; end if;   -- upsert: UPDATE tarmog'i tekshiradi
  if exists (select 1 from public.students s where s.id <> new.id
              and ((v_sid <> '' and (s."studentId" = v_sid or s.id = v_sid)) or (tg_op = 'INSERT' and s."studentId" = new.id))) then
    raise exception 'O''quvchi ID''si «%» band: boshqa o''quvchiga berilgan. Boshqa ID tanlang', coalesce(nullif(v_sid, ''), new.id) using errcode = '23505';
  end if;
  return new;
end $$;
revoke all on function app.student_key_clash() from public, anon, authenticated;
drop trigger if exists trg_student_key_clash on public.students;
create trigger trg_student_key_clash before insert or update of "studentId" on public.students
  for each row execute function app.student_key_clash();

-- ---------- 3) Faktura: pul turganini o'chirish / ko'chirish va yo'q o'quvchiga yozish ----------
--   Faqat to'g'ridan-to'g'ri (REST) yozuv: pul funksiyalari (SECURITY DEFINER), server va zanjir — mustasno (inv_paid_guard kabi SECURITY
--   INVOKER). Direktor ham: to'lov fakturasiz qolardi. Yo'li: «↩ Qaytarish», «Bekor» yoki to'lanmagan bo'lsa «🗑» (delete_unpaid_invoice).
create or replace function app.invoice_row_guard() returns trigger
language plpgsql security invoker set search_path = public, app, pg_temp as $$
declare v_paid numeric;
begin
  if current_user::text not in ('authenticated', 'anon') or app.is_system() then return coalesce(new, old); end if;
  if tg_op = 'INSERT' then
    if coalesce(new."studentId", '') <> '' and not exists (select 1 from public.invoices i where i.id = new.id)
       and not app.student_exists(new."studentId") then
      raise exception 'Hisob-faktura yozilmadi: «%» ID''li o''quvchi yo''q (o''chirilgan bo''lsa — avval «O''chirilganlar»dan tiklang)', new."studentId" using errcode = '23503';
    end if;
    return new;
  end if;
  v_paid := case when old.status = 'paid' then greatest(coalesce(old."paidAmount", 0), coalesce(old.amount, 0)) else coalesce(old."paidAmount", 0) end;
  if v_paid > 0.5 then
    if tg_op = 'DELETE' then
      raise exception 'To''lov turgan hisob-faktura o''chirilmaydi (% so''m to''langan): avval «↩ Qaytarish» yoki «↻ Qayta hisoblash»', trim_scale(v_paid)
        using errcode = '42501', hint = 'inv:paid';
    end if;
    if new."studentId" is distinct from old."studentId" or new.month is distinct from old.month then
      raise exception 'To''lov turgan hisob-fakturaning o''quvchisi va oyi almashtirilmaydi (% so''m to''langan)', trim_scale(v_paid)
        using errcode = '42501', hint = 'inv:paid';
    end if;
  end if;
  return coalesce(new, old);
end $$;
revoke all on function app.invoice_row_guard() from public, anon, authenticated;
-- RLS'ga bog'liq bo'lmagan «bor / yo'q» javobi (trigger mijoz rolida ishlaydi; ism yoki boshqa ma'lumot qaytmaydi).
create or replace function app.student_exists(p_sid text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select exists (select 1 from public.students s where s."studentId" = p_sid or s.id = p_sid)
$$;
revoke all on function app.student_exists(text) from public, anon;
grant execute on function app.student_exists(text) to authenticated;
drop trigger if exists trg_invoice_row_guard on public.invoices;
create trigger trg_invoice_row_guard before insert or update of "studentId", month or delete on public.invoices
  for each row execute function app.invoice_row_guard();

notify pgrst, 'reload schema';
