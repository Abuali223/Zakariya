\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-gl-target.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F4.11 (reliz 45): MAQSADLI FOYDALANISH REYESTRI (MC-12) — 8840 «Maqsadli foydalaniladigan soliq imtiyozlari».
--   Reja: «Maqsadli foydalanish reyestri (MC-12)»; qabul mezoni: «8840 bilan mos». PR-63: SK 483-modda imtiyozi — shartli soliq
--   (Dt 9430/9810/9820 Kt 6410), imtiyoz summasi maqsadli foydalanishga (Dt 6410 Kt 8840) — qo'lda jurnal shablonlari pr63a / pr63b
--   (F4.8); davr tugaganda ishlatilgani — Dt 8840 Kt 8530 [FD-40]. FD-40: «8840 + reyestr (013 emas)». RK-19: «8840 reyestri; berilgan
--   pul xarajat emas».
--
--   Qoidalar:
--     • 8840 debeti (maqsadga ishlatildi → 8530) faqat shu reyestr orqali: har yozuv — sana, summa, maqsad (nimaga ishlatildi), asos
--       hujjat (ixtiyoriy) va bosh kitobdagi Dt 8840 Kt 8530 yozuvi (manba kaliti target_use / tu_<reqId>). Qo'lda jurnal va qayta
--       tasnif 8840 debetini yozmaydi (fin-gl-manual.sql: fin:gl_8840_register), pr63c shabloni olib tashlandi.
--     • Summa ≤ 8840 kredit qoldig'i — yozuv sanasida va undan keyingi har sanada (qoldiq manfiyga tushmaydi).
--     • Bekor qilish — sabab bilan; bosh kitobdagi yozuv storno (ochiq oy) yoki bugungi teskari yozuv (qulflangan oy, app.fin_gl_reverse).
--       Reyestr qatori o'chirilmaydi: holati «void», bekor qilingan sana va sabab saqlanadi.
--     • reqId (mijoz kaliti) — ikki marta bosilsa ikkinchi yozuv yaratilmaydi.
--   Mosligi (app.fin_gl_target_check, oy oxiri): (1) 8840 debetida reyestrdan tashqari yozuv yo'q (storno / teskari yozuvlar — o'z yozuvining
--     davomi, sanalmaydi; oy oxirigacha storno qilingan yozuv ham sanalmaydi); (2) reyestrda ishlatilgan summa (oy oxirigacha, o'sha sanada bekor qilinmagan) = bosh kitobdagi target_use
--     yozuvlarining 8840 debeti; (3) 8840 kredit qoldig'i ≥ 0. Mos kelmasa: MC-12 qadami «to'siq», tasdiqlanmaydi (fin:gl_target_mismatch),
--     oy qulflanmaydi (sabab «target», fin-gl-close.sql).
--   Jadval: public.gl_target_uses — faqat RPC orqali (iqror.gl_target_rpc), o'chirilmaydi. RLS: o'qish — Direktor / 2-ro'yxat.
--   RPC: fin_gl_target_state({month}) — o'qish (Direktor, Moliya menejeri, buxgalter); fin_gl_target_post(p), fin_gl_target_void(p) —
--     Direktor yoki buxgalter.
-- =====================================================================================================================

-- ---------- Jadval ----------
create table if not exists public.gl_target_uses (
  id              text primary key check (id ~ '^tu_[A-Za-z0-9_-]{8,64}$'),
  "reqId"         text not null unique check ("reqId" ~ '^[A-Za-z0-9_-]{8,64}$'),
  day             date not null,
  amount          numeric(16, 2) not null check (amount > 0),
  purpose         text not null check (length(purpose) between 5 and 400),
  "docRef"        text not null default '' check (length("docRef") <= 120),
  status          text not null default 'posted' check (status in ('posted', 'void')),
  "entryId"       text not null,
  "voidEntryId"   text,
  "voidDay"       date,
  "voidReason"    text not null default '',
  "createdBy"     text,
  "createdByName" text not null default '',
  "createdAt"     timestamptz not null default now(),
  "voidedBy"      text,
  "voidedByName"  text not null default '',
  "voidedAt"      timestamptz,
  constraint gl_target_uses_void_chk check ((status = 'void') = ("voidDay" is not null and "voidEntryId" is not null))
);
create index if not exists gl_target_uses_day_idx on public.gl_target_uses (day);

do $$ begin
  alter table public.gl_target_uses enable row level security;
  revoke all on table public.gl_target_uses from public, anon, authenticated;
  grant select on table public.gl_target_uses to authenticated;
  grant all on table public.gl_target_uses to service_role;
  drop policy if exists gl_target_uses_sel on public.gl_target_uses;
  create policy gl_target_uses_sel on public.gl_target_uses for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_gl_target_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Maqsadli foydalanish yozuvi o''chirilmaydi — bekor qiling' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  if coalesce(current_setting('iqror.gl_target_rpc', true), '') <> '1' then
    raise exception 'Maqsadli foydalanish reyestri faqat uning funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:gl_rpc_only';
  end if;
  if tg_op = 'UPDATE' and (new.id, new."reqId", new.day, new.amount, new.purpose, new."docRef", new."entryId", new."createdBy", new."createdAt")
                          is distinct from (old.id, old."reqId", old.day, old.amount, old.purpose, old."docRef", old."entryId", old."createdBy", old."createdAt") then
    raise exception 'Yozilgan maqsadli foydalanish o''zgarmaydi — bekor qilib qayta kiriting' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  if tg_op = 'UPDATE' and old.status = 'void' then
    raise exception 'Bekor qilingan yozuv o''zgarmaydi' using errcode = '42501', hint = 'fin:gl_immutable';
  end if;
  return new;
end $$;
revoke all on function app.fin_gl_target_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_gl_target_guard on public.gl_target_uses;
create trigger trg_fin_gl_target_guard before insert or update or delete on public.gl_target_uses
  for each row execute function app.fin_gl_target_guard();

-- ---------- Ichki yordamchilar ----------
-- 8840 kredit qoldig'i (kredit − debet) sanagacha (p_to null — hamma yozuvlar).
create or replace function app.fin_gl_target_bal(p_to date) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(l.credit - l.debit), 0)
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where l.account = '8840' and (p_to is null or e.day <= p_to)
$$;
revoke all on function app.fin_gl_target_bal(date) from public, anon, authenticated;

-- Reyestrda ishlatilgan summa sanagacha (o'sha sanada bekor qilinmagan).
create or replace function app.fin_gl_target_used(p_to date) returns numeric
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(sum(t.amount), 0) from public.gl_target_uses t
   where t.day <= p_to and (t.status = 'posted' or t."voidDay" > p_to)
$$;
revoke all on function app.fin_gl_target_used(date) from public, anon, authenticated;

-- Mosligi (oy oxiri p_to): {ok, reasons[], balance, accrued, used, usedGl, foreign, foreignSum, foreignList}.
create or replace function app.fin_gl_target_check(p_to date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_bal numeric; v_used numeric; v_gl numeric; v_acc numeric; v_fn int; v_fs numeric; v_fl jsonb; v_r text[] := '{}';
begin
  v_bal := app.fin_gl_target_bal(p_to);
  v_used := app.fin_gl_target_used(p_to);
  select coalesce(sum(l.debit - l.credit), 0) into v_gl
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where l.account = '8840' and e.day <= p_to and e."sourceType" = 'target_use';
  select coalesce(sum(l.credit - l.debit), 0) into v_acc
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where l.account = '8840' and e.day <= p_to and e."sourceType" is distinct from 'target_use';
  select count(*), coalesce(sum(x.debit), 0),
         coalesce(jsonb_agg(jsonb_build_object('entryId', x.id, 'no', x.no, 'year', x.year, 'day', x.day, 'kind', x.kind, 'amount', x.debit,
                                               'basis', x.basis) order by x.day, x.year, x.no) filter (where x.rn <= 50), '[]'::jsonb)
    into v_fn, v_fs, v_fl
    from (select e.id, e.no, e.year, e.day, e.kind, e.basis, sum(l.debit) as debit, row_number() over (order by e.day, e.year, e.no) as rn
            from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where l.account = '8840' and l.debit > 0 and e.day <= p_to and e."sourceType" is distinct from 'target_use' and e."reversalOf" is null
             and not exists (select 1 from public.gl_entries r where r."reversalOf" = e.id and r.day <= p_to)
           group by e.id, e.no, e.year, e.day, e.kind, e.basis) x;
  if v_fn > 0 then v_r := v_r || 'foreign'::text; end if;
  if v_gl <> v_used then v_r := v_r || 'mismatch'::text; end if;
  if v_bal < 0 then v_r := v_r || 'negative'::text; end if;
  return jsonb_build_object('ok', cardinality(v_r) = 0, 'reasons', to_jsonb(v_r), 'to', p_to, 'balance', v_bal, 'accrued', v_acc,
    'used', v_used, 'usedGl', v_gl, 'foreign', v_fn, 'foreignSum', v_fs, 'foreignList', v_fl);
end $$;
revoke all on function app.fin_gl_target_check(date) from public, anon, authenticated;

-- ---------- RPC ----------
-- Yozish: p = {day (bo'sh — bugun), amount, purpose, docRef?, reqId}. Direktor yoki buxgalter.
create or replace function public.fin_gl_target_post(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_req text; v_day date; v_amt numeric; v_pur text := btrim(coalesce(p ->> 'purpose', '')); v_doc text := btrim(coalesce(p ->> 'docRef', ''));
  v_id text; v_old public.gl_target_uses%rowtype; v_min numeric; v_res jsonb; v_prev text; v_uid text := app.uid();
begin
  if not app.fin_gl_close_rights() then
    raise exception 'Maqsadli foydalanishni faqat Direktor yoki buxgalter yozadi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if exists (select 1 from jsonb_object_keys(p) j where j not in ('day', 'amount', 'purpose', 'docRef', 'reqId')) then
    raise exception 'Noma''lum maydon' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_req := app.fin_gl_man_req(p);
  v_id := 'tu_' || v_req;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_target'));
  select * into v_old from public.gl_target_uses t where t."reqId" = v_req;
  if found then
    return jsonb_build_object('ok', true, 'duplicate', true, 'id', v_old.id, 'entryId', v_old."entryId", 'day', v_old.day, 'amount', v_old.amount);
  end if;
  v_day := app.fin_gl_man_day(p);
  begin v_amt := (p ->> 'amount')::numeric; exception when others then v_amt := null; end;
  if v_amt is null or v_amt <= 0 or v_amt <> round(v_amt, 2) or v_amt >= 1e12 then
    raise exception 'Summa musbat son bo''lishi kerak (2 xonagacha)' using errcode = '22023', hint = 'fin:gl_amount';
  end if;
  if length(v_pur) < 5 or length(v_pur) > 400 then
    raise exception 'Maqsadni yozing — nimaga ishlatildi (5–400 belgi)' using errcode = '22023', hint = 'fin:gl_target_purpose';
  end if;
  if length(v_doc) > 120 then
    raise exception 'Asos hujjat juda uzun (≤ 120)' using errcode = '22023', hint = 'fin:gl_target_doc';
  end if;
  if v_day < app.fin_gl_start() then
    raise exception 'Sana bosh kitob boshlanishidan oldin' using errcode = '22023', hint = 'fin:gl_day';
  end if;
  if v_day > app.fin_today() then
    raise exception 'Kelajakdagi sana bo''lmaydi' using errcode = '22023', hint = 'fin:gl_day';
  end if;
  if not app.fin_gl_day_open(v_day) then
    raise exception 'Sana % — yopilgan davr. Ishlatilganini joriy davrda yozing', to_char(v_day, 'DD.MM.YYYY')
      using errcode = '42501', hint = 'fin:gl_locked';
  end if;
  -- qoldiq: yozuv sanasida va undan keyingi har 8840 harakati sanasida
  select min(app.fin_gl_target_bal(d)) into v_min
    from (select v_day as d union select distinct e.day from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
                                   where l.account = '8840' and e.day > v_day) s;
  if v_amt > coalesce(v_min, 0) then
    raise exception '8840 qoldig''i yetmaydi: % so''mdan ko''p emas (yozuv sanasida va keyin)', trim_scale(greatest(coalesce(v_min, 0), 0))
      using errcode = '22023', hint = 'fin:gl_target_balance';
  end if;
  v_res := app.fin_gl_insert('auto', v_day, left('PR-63 · Maqsadli foydalanish: ' || v_pur || case when v_doc <> '' then ' (' || v_doc || ')' else '' end, 500),
                             jsonb_build_array(jsonb_build_object('account', '8840', 'debit', v_amt, 'credit', 0, 'note', left(v_pur, 300)),
                                               jsonb_build_object('account', '8530', 'debit', 0, 'credit', v_amt, 'note', left(v_pur, 300))),
                             jsonb_build_object('type', 'target_use', 'id', v_id, 'kind', 'post'), null, v_uid);
  v_prev := current_setting('iqror.gl_target_rpc', true);
  perform set_config('iqror.gl_target_rpc', '1', true);
  insert into public.gl_target_uses (id, "reqId", day, amount, purpose, "docRef", "entryId", "createdBy", "createdByName")
  values (v_id, v_req, v_day, v_amt, v_pur, v_doc, v_res ->> 'id', v_uid, app.fin_exp_who(v_uid));
  perform set_config('iqror.gl_target_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'duplicate', false, 'id', v_id, 'entryId', v_res ->> 'id', 'no', v_res -> 'no', 'year', v_res -> 'year',
                            'day', v_day, 'amount', v_amt);
end $$;
revoke all on function public.fin_gl_target_post(jsonb) from public, anon;
grant execute on function public.fin_gl_target_post(jsonb) to authenticated;

-- Bekor qilish: p = {id, reason}. Bosh kitobda storno (ochiq oy) yoki bugungi teskari yozuv (qulflangan oy).
create or replace function public.fin_gl_target_void(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_t public.gl_target_uses%rowtype; v_reason text := btrim(coalesce(p ->> 'reason', '')); v_res jsonb; v_prev text; v_uid text := app.uid();
        v_day date;
begin
  if not app.fin_gl_close_rights() then
    raise exception 'Maqsadli foydalanishni faqat Direktor yoki buxgalter bekor qiladi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then
    raise exception 'Bekor qilish sababini yozing (5–300 belgi)' using errcode = '22023', hint = 'fin:gl_reason';
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_gl_target'));
  select * into v_t from public.gl_target_uses t where t.id = btrim(coalesce(p ->> 'id', '')) for update;
  if not found then
    raise exception 'Yozuv topilmadi' using errcode = 'P0002', hint = 'fin:gl_not_found';
  end if;
  if v_t.status = 'void' then
    raise exception 'Yozuv allaqachon bekor qilingan' using errcode = '22023', hint = 'fin:gl_reversed';
  end if;
  v_res := app.fin_gl_reverse(v_t."entryId", null, v_reason, v_uid, jsonb_build_object('type', 'target_use', 'id', v_t.id, 'kind', 'post_x'));
  v_day := (v_res ->> 'day')::date;
  v_prev := current_setting('iqror.gl_target_rpc', true);
  perform set_config('iqror.gl_target_rpc', '1', true);
  update public.gl_target_uses t set status = 'void', "voidEntryId" = v_res ->> 'id', "voidDay" = v_day, "voidReason" = v_reason,
         "voidedBy" = v_uid, "voidedByName" = app.fin_exp_who(v_uid), "voidedAt" = now()
   where t.id = v_t.id;
  perform set_config('iqror.gl_target_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('ok', true, 'id', v_t.id, 'kind', v_res ->> 'kind', 'voidDay', v_day, 'entryId', v_res ->> 'id');
end $$;
revoke all on function public.fin_gl_target_void(jsonb) from public, anon;
grant execute on function public.fin_gl_target_void(jsonb) to authenticated;

-- Holat: p = {month} (bo'sh — joriy oy). O'qish huquqi.
--   {month, from, to, today, glStart, check (oy oxiri), balanceNow, rows (oy ichida yozilgan yoki bekor qilingan), accruals (oydagi 8840
--    kredit harakati), canPost, openDay (bugun yozish mumkinmi)}.
create or replace function public.fin_gl_target_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_m text := nullif(btrim(coalesce(p ->> 'month', '')), ''); v_from date; v_to date; v_today date := app.fin_today();
        v_start date := app.fin_gl_start(); v_rows jsonb; v_acc jsonb;
begin
  if not app.fin_gl_reader() then
    raise exception 'Ruxsat yo''q: bosh kitobni Direktor, Moliya menejeri va buxgalter ko''radi' using errcode = '42501', hint = 'fin:gl_rights';
  end if;
  if p is not null and jsonb_typeof(p) <> 'object' then
    raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_m := coalesce(v_m, to_char(v_today, 'YYYY-MM'));
  if v_m !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:gl_period';
  end if;
  v_from := (v_m || '-01')::date;
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  if v_from > v_today then
    raise exception 'Kelajakdagi oy' using errcode = '22023', hint = 'fin:gl_future';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'day', t.day, 'amount', t.amount, 'purpose', t.purpose, 'docRef', t."docRef",
           'status', t.status, 'entryId', t."entryId", 'no', e.no, 'year', e.year, 'voidDay', t."voidDay", 'voidReason', t."voidReason",
           'voidNo', v.no, 'voidYear', v.year, 'byName', t."createdByName", 'voidByName', t."voidedByName",
           'canVoid', t.status = 'posted' and app.fin_gl_close_rights()) order by t.day, t."createdAt"), '[]'::jsonb)
    into v_rows
    from public.gl_target_uses t left join public.gl_entries e on e.id = t."entryId" left join public.gl_entries v on v.id = t."voidEntryId"
   where t.day between v_from and v_to or t."voidDay" between v_from and v_to;
  select coalesce(jsonb_agg(jsonb_build_object('entryId', e.id, 'no', e.no, 'year', e.year, 'day', e.day, 'kind', e.kind, 'basis', e.basis,
           'amount', x.amt) order by e.day, e.year, e.no), '[]'::jsonb)
    into v_acc
    from (select l."entryId", sum(l.credit - l.debit) as amt from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where l.account = '8840' and e.day between v_from and v_to and e."sourceType" is distinct from 'target_use'
           group by l."entryId" having sum(l.credit - l.debit) <> 0) x join public.gl_entries e on e.id = x."entryId";
  return jsonb_build_object('month', v_m, 'from', v_from, 'to', v_to, 'today', v_today, 'glStart', v_start,
    'check', app.fin_gl_target_check(least(v_to, v_today)), 'balanceNow', app.fin_gl_target_bal(null),
    'rows', v_rows, 'accruals', v_acc, 'canPost', app.fin_gl_close_rights(), 'openDay', app.fin_gl_day_open(v_today));
end $$;
revoke all on function public.fin_gl_target_state(jsonb) from public, anon;
grant execute on function public.fin_gl_target_state(jsonb) to authenticated;
