\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-fiscal.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F6.1, 1-qism (reliz 52): FISKAL QAMROV. Reja: «Fiskal integratsiya (virtual kassa, Click submit_items, Payme/Uzum)»; qabul mezoni:
--   «Har naqd/POS fiskal yoki belgilangan» (FD-29, FD-49, CL-08, CL-16, RK-04).
--
--   Bu qism tashqi tizimga hech narsa yubormaydi. U har oy bo'yicha qaysi tushum fiskal chek bilan yopilganini ko'rsatadi:
--     naqd    — KO-1: fiskal chek № bor / Direktor istisnosi / talab qilinmaydi (xodim, kontragent) — mavjud ma'lumotdan (CT-21);
--     terminal — kassa kuni bo'yicha NKM Z-hisoboti (F1.26: kiritilgan va karta summasi tizim bilan teng) — FD-29: terminal shu NKM da;
--       Z yo'q / farqli kun — shu kunning hamma terminal to'lovi chek raqami yoki istisno bilan belgilansa yopiladi (audit 2026-12-15);
--     Click / Uzum / Payme — kanal usuli (fin_fiscal_cfg): «provider» — chekni to'lov tizimi beradi (VM 943, 1a-ilova; har to'lov yopilgan
--       deb hisoblanadi), «manual» — har to'lovga chek raqami qo'lda kiritiladi (fin_fiscal_marks) yoki Direktor istisnosi, bo'sh —
--       sozlanmagan (hamma to'lov «ochiq» deb ko'rinadi). Usulni Direktor yoki Moliya menejeri tanlaydi (maktab ma'lumoti, F0.5 / G1).
--   Click `submit_items` orqali avtomatik yuborish (2-qism) — maktab qaroridan keyin: IKPU va qadoq kodi (buxgalter, FD-29) va Click
--   merchant kalitlari faqat serverdagi config.json da.
--   Huquq: ko'rish va chek raqamini kiritish — Direktor, MM, buxgalter; usulni tanlash va belgini olib tashlash — Direktor, MM;
--   istisno — faqat Direktor. Bir kanalda bir chek raqami ikki to'lovga yozilmaydi (FD-49 kabi).
-- =====================================================================================================================

create table if not exists public.fin_fiscal_cfg (
  channel     text primary key check (channel in ('click', 'uzum', 'payme')),
  mode        text not null default '' check (mode in ('', 'provider', 'manual')),
  note        text not null default '' check (length(note) <= 300),
  "byId"      text,
  "byName"    text not null default '',
  at          timestamptz not null default now()
);

create table if not exists public.fin_fiscal_marks (
  id            text primary key check (id ~ '^fm_[0-9a-f]{32}$'),
  "paymentId"   text not null,
  channel       text not null check (channel in ('terminal', 'click', 'uzum', 'payme')),
  kind          text not null check (kind in ('receipt', 'exempt')),
  "receiptNo"   text check ("receiptNo" is null or "receiptNo" ~ '^[0-9A-Za-z/-]{1,40}$'),
  reason        text not null default '' check (length(reason) <= 300),
  "byId"        text,
  "byName"      text not null default '',
  at            timestamptz not null default now(),
  constraint fin_fiscal_marks_pay_uq unique ("paymentId"),
  constraint fin_fiscal_marks_kind_chk check ((kind = 'receipt') = ("receiptNo" is not null) and (kind <> 'exempt' or length(btrim(reason)) >= 5))
);
create unique index if not exists fin_fiscal_marks_no_uq on public.fin_fiscal_marks (channel, "receiptNo") where "receiptNo" is not null;

do $$ begin
  alter table public.fin_fiscal_cfg enable row level security;
  alter table public.fin_fiscal_marks enable row level security;
  revoke all on table public.fin_fiscal_cfg, public.fin_fiscal_marks from public, anon, authenticated;
  grant select on table public.fin_fiscal_cfg, public.fin_fiscal_marks to authenticated;
  grant all on table public.fin_fiscal_cfg, public.fin_fiscal_marks to service_role;
  drop policy if exists fin_fiscal_cfg_sel on public.fin_fiscal_cfg;
  create policy fin_fiscal_cfg_sel on public.fin_fiscal_cfg for select using (app.is_admin() or app.fin_list2());
  drop policy if exists fin_fiscal_marks_sel on public.fin_fiscal_marks;
  create policy fin_fiscal_marks_sel on public.fin_fiscal_marks for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_fiscal_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if coalesce(current_setting('iqror.fin_fiscal_rpc', true), '') <> '1' then
    raise exception 'Fiskal qamrov ma''lumoti faqat uning funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:fiscal_rpc_only';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke all on function app.fin_fiscal_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_fiscal_guard on public.fin_fiscal_cfg;
create trigger trg_fin_fiscal_guard before insert or update or delete on public.fin_fiscal_cfg for each row execute function app.fin_fiscal_guard();
drop trigger if exists trg_fin_fiscal_guard on public.fin_fiscal_marks;
create trigger trg_fin_fiscal_guard before insert or update or delete on public.fin_fiscal_marks for each row execute function app.fin_fiscal_guard();
select app.chlog_attach('fin_fiscal_cfg', 'mode,note,byId');
select app.chlog_attach('fin_fiscal_marks', 'paymentId,channel,kind,receiptNo,reason,byId');

-- Huquq: 'read' — Direktor, MM, buxgalter; 'cfg' — Direktor, MM; 'exempt' — Direktor.
create or replace function app.fin_fiscal_rights(p_what text default 'read') returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if app.uid() is null or not app.fin_gl_reader() then
    raise exception 'Fiskal qamrov faqat Direktor, Moliya menejeri va buxgalter uchun' using errcode = '42501', hint = 'fin:fiscal_rights';
  end if;
  if p_what = 'cfg' and not (app.is_admin() or app.is_finance_mgr()) then
    raise exception 'Bu amal Direktor yoki Moliya menejeri uchun' using errcode = '42501', hint = 'fin:fiscal_rights';
  end if;
  if p_what = 'exempt' and not app.is_admin() then
    raise exception 'Fiskal istisno faqat Direktor uchun' using errcode = '42501', hint = 'fin:fiscal_rights';
  end if;
end $$;
revoke all on function app.fin_fiscal_rights(text) from public, anon, authenticated;

-- Oy: 'YYYY-MM' (bo'sh — joriy oy); bosh kitob boshidan oldin yoki kelajak — xato.
create or replace function app.fin_fiscal_month(p_month text) returns date
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text := nullif(btrim(coalesce(p_month, '')), ''); v_d date;
begin
  if v_m is null then return date_trunc('month', app.fin_today())::date; end if;
  if v_m !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then raise exception 'Oy: YYYY-MM' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_d := (v_m || '-01')::date;
  if v_d > app.fin_today() then raise exception 'Oy kelajakda' using errcode = '22023', hint = 'fin:fiscal_month'; end if;
  if v_d < date_trunc('month', app.fin_gl_start())::date then
    raise exception 'Fiskal qamrov % dan boshlanadi', to_char(app.fin_gl_start(), 'MM.YYYY') using errcode = '22023', hint = 'fin:fiscal_month';
  end if;
  return v_d;
end $$;
revoke all on function app.fin_fiscal_month(text) from public, anon, authenticated;

-- Oy hisobi.
create or replace function app.fin_fiscal_calc(p_from date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_to date := (p_from + interval '1 month')::date - 1; v_cash jsonb; v_term jsonb; v_on jsonb; v_open jsonb; v_gaps int;
begin
  -- naqd KO-1 (o'tkazilgan, bekor qilinmagan)
  select jsonb_build_object('count', count(*), 'amount', coalesce(sum(c.amount), 0),
           'fiscal', count(*) filter (where c."fiscalNo" is not null), 'fiscalAmount', coalesce(sum(c.amount) filter (where c."fiscalNo" is not null), 0),
           'exempt', count(*) filter (where c."fiscalExempt"), 'exemptAmount', coalesce(sum(c.amount) filter (where c."fiscalExempt"), 0),
           'notRequired', count(*) filter (where c."fiscalNo" is null and not c."fiscalExempt"),
           'notRequiredAmount', coalesce(sum(c.amount) filter (where c."fiscalNo" is null and not c."fiscalExempt"), 0))
    into v_cash
    from public.cash_docs c join public.cash_desks k on k.id = c.desk
   where c.form = 'KO1' and c.status = 'posted' and c."businessDay" between p_from and v_to and not coalesce(k."isTest", false);
  -- terminal: kun bo'yicha — shu kunning terminal to'lovlari (app.fin_receipts; kassa_z_state ham karta summasini shu qoida bilan oladi)
  --   va kassa kunlari (sinov kassasisiz) Z-hisoboti: mos (kiritilgan, karta summasi teng) / farq / Z yo'q.
  --   audit 2026-12-15 (A8-F8): Z yo'q yoki farqli kun shu kunning HAMMA terminal to'lovi chek raqami yoki Direktor istisnosi bilan
  --   belgilangan bo'lsa yopilgan (marked — «Har naqd/POS fiskal yoki belgilangan»); kassa kuni ochilmagan kundagi terminal to'lovi —
  --   Z yo'q kun (ilgari hech qayerda ko'rinmasdi). Z holati (noZ / diff) o'zgarmaydi — u fakt; bo'shliqqa belgilanmagan kunlar kiradi.
  --   Reliz 63: Z-hisobot tekshiruvi vaqtincha o'chirilgan kun — alohida holat «off»: mos ham, bo'shliq ham emas.
  with t as (select x.day, count(*) n, sum(x.amount) amt, count(m.kind) nm
               from app.fin_receipts(p_from, v_to) x left join public.fin_fiscal_marks m on m."paymentId" = x.id
              where x.amount > 0 and x.provider = 'terminal' group by x.day),
       z as (select d.day, app.kassa_z_state(d.id) s from public.cash_days d join public.cash_desks k on k.id = d.desk
              where d.day between p_from and v_to and not coalesce(k."isTest", false)),
       dz as (select t.day, t.n, t.amt, t.nm, max((z.s ->> 'card')::numeric) zcard,
                     coalesce(bool_or((z.s ->> 'recorded')::boolean and not (z.s ->> 'missing')::boolean and (z.s ->> 'diffCard')::numeric = 0), false) zok,
                     coalesce(bool_or((z.s ->> 'recorded')::boolean and not (z.s ->> 'missing')::boolean), false) zrec,
                     coalesce(bool_or((z.s ->> 'off')::boolean), max(z.day) is null and app.kassa_z_off(t.day)) zoff
                from t left join z on z.day = t.day group by t.day, t.n, t.amt, t.nm),
       ds as (select dz.*, case when zoff then 'off' when zok then 'ok' when zrec then 'diff' else 'noZ' end st from dz)
  select jsonb_build_object('days', count(*), 'amount', coalesce(sum(amt), 0), 'count', coalesce(sum(n), 0),
           'ok', count(*) filter (where st = 'ok'), 'noZ', count(*) filter (where st = 'noZ'), 'diff', count(*) filter (where st = 'diff'), 'off', count(*) filter (where st = 'off'),
           'marked', count(*) filter (where st not in ('ok', 'off') and nm = n),
           'badDays', coalesce(jsonb_agg(jsonb_build_object('day', day, 'card', amt, 'z', zcard, 'state', st, 'n', n, 'open', n - nm, 'marked', nm = n)
                                         order by day) filter (where st not in ('ok', 'off')), '[]'::jsonb))
    into v_term from ds;
  -- onlayn kanallar
  with r as (select x.id, x.provider ch, x.amount, x.day, x."studentId" from app.fin_receipts(p_from, v_to) x
              where x.amount > 0 and x.provider in ('click', 'uzum', 'payme')),
       j as (select r.*, coalesce(cf.mode, '') mode, m.kind, m."receiptNo", m.reason, m."byName",
                    case when coalesce(cf.mode, '') = 'provider' then 'provider' when m.kind is not null then m.kind else 'open' end st
               from r left join public.fin_fiscal_cfg cf on cf.channel = r.ch left join public.fin_fiscal_marks m on m."paymentId" = r.id)
  select coalesce(jsonb_object_agg(c.ch, (select jsonb_build_object('mode', coalesce((select cf.mode from public.fin_fiscal_cfg cf where cf.channel = c.ch), ''),
                                         'note', coalesce((select cf.note from public.fin_fiscal_cfg cf where cf.channel = c.ch), ''),
                                         'count', count(j.id), 'amount', coalesce(sum(j.amount), 0),
                                         'provider', count(*) filter (where j.st = 'provider'), 'receipt', count(*) filter (where j.st = 'receipt'),
                                         'exempt', count(*) filter (where j.st = 'exempt'), 'open', count(*) filter (where j.st = 'open'),
                                         'openAmount', coalesce(sum(j.amount) filter (where j.st = 'open'), 0))
                                    from j where j.ch = c.ch)), '{}'::jsonb)
    into v_on from (values ('click'), ('uzum'), ('payme')) c(ch);
  -- ochiq to'lovlar ro'yxati (qo'lda usul yoki sozlanmagan kanal), terminal ham — Z yo'q / farqli kun to'lovlari (chek № yoki istisno
  --   kiritish uchun; audit 2026-12-15 A8-F8: ilgari faqat allaqachon belgilangani chiqardi) va belgilangan har terminal to'lovi
  with r as (select x.id, x.provider ch, x.amount, x.day, x."studentId" from app.fin_receipts(p_from, v_to) x
              where x.amount > 0 and x.provider in ('click', 'uzum', 'payme', 'terminal'))
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'channel', r.ch, 'amount', r.amount, 'day', r.day,
                                               'student', coalesce((select s.name from public.students s where s.id = r."studentId"), ''),
                                               'kind', m.kind, 'receiptNo', m."receiptNo", 'reason', m.reason, 'by', m."byName")
                            order by r.day, r.id), '[]'::jsonb)
    into v_open
    from r left join public.fin_fiscal_marks m on m."paymentId" = r.id left join public.fin_fiscal_cfg cf on cf.channel = r.ch
   where (r.ch = 'terminal' and (m.kind is not null
                                 or r.day in (select (b ->> 'day')::date from jsonb_array_elements(v_term -> 'badDays') b)))
      or (r.ch <> 'terminal' and coalesce(cf.mode, '') <> 'provider');
  v_gaps := (select coalesce(sum((v -> 'open')::int), 0) from jsonb_each(v_on) e(k, v))
            + (v_term ->> 'noZ')::int + (v_term ->> 'diff')::int - (v_term ->> 'marked')::int;
  return jsonb_build_object('month', to_char(p_from, 'YYYY-MM'), 'from', p_from, 'to', v_to, 'cash', v_cash, 'terminal', v_term, 'online', v_on,
                            'payments', v_open, 'gaps', v_gaps, 'ok', v_gaps = 0);
end $$;
revoke all on function app.fin_fiscal_calc(date) from public, anon, authenticated;

-- ---------- RPC ----------
create or replace function public.fin_fiscal_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  perform app.fin_fiscal_rights('read');
  if p is null or jsonb_typeof(p) <> 'object' or exists (select 1 from jsonb_object_keys(p) k where k not in ('month')) then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  return app.fin_fiscal_calc(app.fin_fiscal_month(p ->> 'month'))
      || jsonb_build_object('canCfg', app.is_admin() or app.is_finance_mgr(), 'canExempt', app.is_admin());
end $$;
revoke all on function public.fin_fiscal_state(jsonb) from public, anon;
grant execute on function public.fin_fiscal_state(jsonb) to authenticated;

-- Kanal usuli: {channel: click | uzum | payme, mode: '' | provider | manual, note}.
create or replace function public.fin_fiscal_cfg_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_ch text; v_mode text; v_note text; v_uid text := app.uid(); v_prev text;
begin
  perform app.fin_fiscal_rights('cfg');
  if p is null or jsonb_typeof(p) <> 'object' or exists (select 1 from jsonb_object_keys(p) k where k not in ('channel', 'mode', 'note')) then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_ch := btrim(coalesce(p ->> 'channel', '')); v_mode := btrim(coalesce(p ->> 'mode', '')); v_note := btrim(coalesce(p ->> 'note', ''));
  if v_ch not in ('click', 'uzum', 'payme') then raise exception 'Kanal: click, uzum yoki payme' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if v_mode not in ('', 'provider', 'manual') then raise exception 'Usul: provider yoki manual' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if length(v_note) > 300 then raise exception 'Izoh 300 belgigacha' using errcode = '22023', hint = 'fin:bad_input'; end if;
  if v_mode = 'provider' and length(v_note) < 5 then   -- asos: to'lov tizimi bilan shartnoma / kabinet sozlamasi
    raise exception 'Asosni yozing (masalan, shartnoma yoki kabinet sozlamasi)' using errcode = '22023', hint = 'fin:fiscal_note';
  end if;
  v_prev := current_setting('iqror.fin_fiscal_rpc', true);
  perform set_config('iqror.fin_fiscal_rpc', '1', true);
  insert into public.fin_fiscal_cfg (channel, mode, note, "byId", "byName", at)
  values (v_ch, v_mode, v_note, v_uid, app.fin_exp_who(v_uid), app.fin_now())
  on conflict (channel) do update set mode = excluded.mode, note = excluded.note, "byId" = excluded."byId", "byName" = excluded."byName", at = excluded.at;
  perform set_config('iqror.fin_fiscal_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('channel', v_ch, 'mode', v_mode);
end $$;
revoke all on function public.fin_fiscal_cfg_save(jsonb) from public, anon;
grant execute on function public.fin_fiscal_cfg_save(jsonb) to authenticated;

-- To'lov belgisi: {paymentId, receiptNo} — chek raqami; {paymentId, exempt: true, reason} — Direktor istisnosi; {paymentId, clear: true}.
create or replace function public.fin_fiscal_mark(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_pid text; v_no text; v_reason text; v_ex boolean; v_clear boolean; v_pay record; v_uid text := app.uid(); v_prev text; v_kind text;
begin
  perform app.fin_fiscal_rights('read');
  if p is null or jsonb_typeof(p) <> 'object' or exists (select 1 from jsonb_object_keys(p) k where k not in ('paymentId', 'receiptNo', 'exempt', 'reason', 'clear')) then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_pid := btrim(coalesce(p ->> 'paymentId', '')); v_no := btrim(coalesce(p ->> 'receiptNo', '')); v_reason := btrim(coalesce(p ->> 'reason', ''));
  begin v_ex := coalesce((p ->> 'exempt')::boolean, false); v_clear := coalesce((p ->> 'clear')::boolean, false);
  exception when others then raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input'; end;
  if (v_no <> '')::int + v_ex::int + v_clear::int <> 1 then
    raise exception 'Bittasini bering: chek raqami, istisno yoki olib tashlash' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  select x.id, x.provider, x.day into v_pay from app.fin_receipts(app.fin_gl_start(), app.fin_today()) x
   where x.id = v_pid and x.amount > 0 and x.provider in ('terminal', 'click', 'uzum', 'payme') limit 1;
  if v_pay.id is null then raise exception 'Bunday terminal yoki onlayn tushum topilmadi' using errcode = '22023', hint = 'fin:fiscal_payment'; end if;
  if v_clear then perform app.fin_fiscal_rights('cfg');
  elsif v_ex then
    perform app.fin_fiscal_rights('exempt');
    if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'Istisno sababi 5–300 belgi' using errcode = '22023', hint = 'fin:fiscal_reason'; end if;
  else
    if v_no !~ '^[0-9A-Za-z/-]{1,40}$' then raise exception 'Chek raqami: harf, raqam, «/» yoki «-», 40 belgigacha' using errcode = '22023', hint = 'fin:fiscal_no'; end if;
    if exists (select 1 from public.fin_fiscal_marks m where m.channel = v_pay.provider and m."receiptNo" = v_no and m."paymentId" <> v_pid) then
      raise exception 'Bu chek raqami boshqa to''lovga yozilgan' using errcode = '23505', hint = 'fin:fiscal_dup';
    end if;
    if length(v_reason) > 300 then raise exception 'Izoh 300 belgigacha' using errcode = '22023', hint = 'fin:bad_input'; end if;
  end if;
  if exists (select 1 from public.fin_fiscal_marks m where m."paymentId" = v_pid and m.kind = 'exempt') and not v_clear and not app.is_admin() then
    raise exception 'Direktor istisnosini faqat Direktor o''zgartiradi' using errcode = '42501', hint = 'fin:fiscal_rights';
  end if;
  v_prev := current_setting('iqror.fin_fiscal_rpc', true);
  perform set_config('iqror.fin_fiscal_rpc', '1', true);
  if v_clear then
    delete from public.fin_fiscal_marks where "paymentId" = v_pid;
    v_kind := 'open';
  else
    v_kind := case when v_ex then 'exempt' else 'receipt' end;
    insert into public.fin_fiscal_marks (id, "paymentId", channel, kind, "receiptNo", reason, "byId", "byName", at)
    values ('fm_' || md5(v_pid), v_pid, v_pay.provider, v_kind, nullif(v_no, ''), v_reason, v_uid, app.fin_exp_who(v_uid), app.fin_now())
    on conflict ("paymentId") do update set kind = excluded.kind, "receiptNo" = excluded."receiptNo", reason = excluded.reason,
                                            "byId" = excluded."byId", "byName" = excluded."byName", at = excluded.at;
  end if;
  perform set_config('iqror.fin_fiscal_rpc', coalesce(v_prev, ''), true);
  return jsonb_build_object('paymentId', v_pid, 'channel', v_pay.provider, 'kind', v_kind, 'receiptNo', nullif(v_no, ''));
end $$;
revoke all on function public.fin_fiscal_mark(jsonb) from public, anon;
grant execute on function public.fin_fiscal_mark(jsonb) to authenticated;
