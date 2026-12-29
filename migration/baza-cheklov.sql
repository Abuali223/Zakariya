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
--   ESKI QATORLAR TEGILMAYDI va ishlatilaveradi: qiymat faqat yangi qatorda yoki SHU USTUN o'zgarganda tekshiriladi (trigger, CHECK cheklovi
--   emas). CHECK (NOT VALID ham) eski buzuq qatorning istalgan ustuni o'zgarganda butun qatorni rad etardi — masalan yil yakunida eski
--   xarajatga statiya qo'yib bo'lmasdi, oldingi reliz zanjiri ham shu qatorda to'xtardi. Eski buzuq qatorlar soni «OGOHLANTIRISH» bo'lib
--   chiqadi. Takror bor bo'lsa noyob indeks qurilmaydi — ro'yxati chiqadi, takror tuzatilgach keyingi o'rnatishda o'zi quriladi.
--   Tekshirilmaydi: zanjirning o'zi (iqror.migrating) va nusxa ko'chirish (session_replication_role = replica — zaxiradan tiklash).
-- Idempotent — QAYTA ishga tushirishga xavfsiz.
-- =====================================================================

-- ---------- 1) Qiymatlar ----------
-- AFTER: boshqa triggerlar o'zgartirgan yakuniy qiymatni ko'radi; upsert'da faqat haqiqatan bajarilgan amal (qo'shish yoki tahrir) tekshiriladi.
create or replace function app.value_check() returns trigger
language plpgsql set search_path = public, app, pg_temp as $$
declare
  c_day   constant text := '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$';
  c_month constant text := '^\d{4}-(0[1-9]|1[0-2])$';
  v_ins constant boolean := tg_op = 'INSERT'; v_bad text; v_msg text;
begin
  if coalesce(current_setting('iqror.migrating', true), '') = '1' then return null; end if;
  -- NaN eng katta son hisoblanadi — «< 1e12» uni ham rad etadi. Bo'sh (null) summa — avvalgidek.
  if tg_table_name = 'expenses' then
    -- 0 mumkin: jamlarni buzmaydi, maosh hisobi qatorida ham uchraydi.
    if (v_ins or new.amount is distinct from old.amount) and (new.amount >= 0 and new.amount < 1e12) is false then
      v_bad := 'expenses_amount_chk'; v_msg := 'Xarajat summasi noto''g''ri: manfiy yoki haddan tashqari katta bo''lmasin';
    elsif (v_ins or new.date is distinct from old.date) and coalesce(new.date, '') <> '' and new.date !~ c_day then
      v_bad := 'expenses_date_chk'; v_msg := 'Xarajat sanasi noto''g''ri: YYYY-OO-KK ko''rinishida bo''lsin (masalan 2026-12-05)';
    elsif (v_ins or new.month is distinct from old.month) and coalesce(new.month, '') <> '' and new.month !~ c_month then
      v_bad := 'expenses_month_chk'; v_msg := 'Xarajat oyi noto''g''ri: YYYY-OO ko''rinishida bo''lsin (masalan 2026-12)';
    end if;
  elsif tg_table_name = 'refunds' then
    if (v_ins or new.amount is distinct from old.amount) and (new.amount > 0 and new.amount < 1e12) is false then
      v_bad := 'refunds_amount_chk'; v_msg := 'Qaytarish summasi noto''g''ri: 0 dan katta bo''lsin';
    elsif (v_ins or new.month is distinct from old.month) and coalesce(new.month, '') <> '' and new.month !~ c_month then
      v_bad := 'refunds_month_chk'; v_msg := 'Qaytarish oyi noto''g''ri: YYYY-OO ko''rinishida bo''lsin (masalan 2026-12)';
    end if;
  elsif tg_table_name = 'invoices' then
    -- 0 so'm (grant, to'liq chegirma) mumkin; 'unpaid' — eski yozuvlardagi «to'lanmagan»
    if (v_ins or new.amount is distinct from old.amount) and (new.amount >= 0 and new.amount < 1e12) is false then
      v_bad := 'invoices_amount_chk'; v_msg := 'Hisob-faktura summasi noto''g''ri: manfiy yoki haddan tashqari katta bo''lmasin';
    elsif (v_ins or new."paidAmount" is distinct from old."paidAmount") and (new."paidAmount" < 1e12) is false then
      v_bad := 'invoices_paid_chk'; v_msg := 'Hisob-fakturaning to''langan summasi noto''g''ri';
    elsif (v_ins or new.status is distinct from old.status)
          and coalesce(new.status, '') not in ('', 'pending', 'unpaid', 'partial', 'paid', 'canceled', 'reversed') then
      v_bad := 'invoices_status_chk'; v_msg := 'Hisob-faktura holati noto''g''ri';
    elsif (v_ins or new.month is distinct from old.month) and new.month is not null and new.month !~ c_month then
      v_bad := 'inv_month_chk'; v_msg := 'Hisob-faktura oyi noto''g''ri: YYYY-OO ko''rinishida bo''lsin (masalan 2026-12)';
    end if;
  end if;
  if v_bad is not null then
    raise exception '% — saqlanmadi', v_msg using errcode = '23514', constraint = v_bad, table = tg_table_name, hint = 'qiymat:' || v_bad;
  end if;
  return null;
end $$;
revoke all on function app.value_check() from public, anon, authenticated;

do $$
declare
  c_day   constant text := '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$';
  c_month constant text := '^\d{4}-(0[1-9]|1[0-2])$';
  r record; v_n bigint;
begin
  for r in select * from (values
      ('expenses', 'amount, date, month'), ('refunds', 'amount, month'), ('invoices', 'amount, "paidAmount", status, month')) x(tbl, cols) loop
    execute format('drop trigger if exists trg_value_check_ins on public.%I', r.tbl);
    execute format('create trigger trg_value_check_ins after insert on public.%I for each row execute function app.value_check()', r.tbl);
    execute format('drop trigger if exists trg_value_check_upd on public.%I', r.tbl);
    execute format('create trigger trg_value_check_upd after update on public.%I for each row when (%s) execute function app.value_check()', r.tbl,
      (select string_agg(format('old.%s is distinct from new.%s', c, c), ' or ') from regexp_split_to_table(r.cols, ', ') c));
  end loop;
  -- Eski qatorlar: faqat sanaladi (qoidalar yuqoridagi bilan bir xil; deploydan oldin — migration/deploy/predeploy-checks.sql, 14-band).
  for r in select * from (values
      ('expenses', 'summasi', '(amount >= 0 and amount < 1e12) is false'),
      ('expenses', 'sanasi',  format($e$coalesce(date, '') <> '' and date !~ %L$e$, c_day)),
      ('expenses', 'oyi',     format($e$coalesce(month, '') <> '' and month !~ %L$e$, c_month)),
      ('refunds',  'summasi', '(amount > 0 and amount < 1e12) is false'),
      ('refunds',  'oyi',     format($e$coalesce(month, '') <> '' and month !~ %L$e$, c_month)),
      ('invoices', 'summasi', '(amount >= 0 and amount < 1e12) is false or ("paidAmount" < 1e12) is false'),
      ('invoices', 'holati',  $e$coalesce(status, '') not in ('', 'pending', 'unpaid', 'partial', 'paid', 'canceled', 'reversed')$e$),
      ('invoices', 'oyi',     format($e$month is not null and month !~ %L$e$, c_month))) x(tbl, nima, expr) loop
    execute format('select count(*) from public.%I where %s', r.tbl, r.expr) into v_n;
    if v_n > 0 then
      raise notice 'OGOHLANTIRISH: %: % ta eski qatorning % noto''g''ri (o''zgartirilmadi, boshqa maydonlarini tahrirlash mumkin; yangi qiymatlar tekshiriladi)', r.tbl, v_n, r.nima;
    end if;
  end loop;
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
      execute format('select count(*) from %s where not (%s)', r.tbl, r.expr) into v_n;
      raise notice 'OGOHLANTIRISH: %: % ta eski qator «%» cheklovidan o''tmaydi (o''zgartirilmadi)', r.tbl, v_n, r.conname;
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
