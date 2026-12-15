\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-paytax.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F6.3 (reliz 54): MAOSH SOLIQLARI MODULI VA INPS REYESTRI. Reja: «Maosh soliqlari moduli + INPS reyestri»; qabul mezoni: «Hisobot bilan
--   mos» (FD-38, PR-25…27, PR-33, CL-21: «Maosh soliqlari va INPS reyestri 15-sanagacha»; SK 381, 405; ro'yxat 3577).
--
--   Oy bo'yicha (HR vedomosti, payroll_runs / payroll_lines) har xodim: hisoblangan ish haqi (F4.7 bilan bir xil formula), JShDS, INPS
--   (JShDS ichida), ijtimoiy soliq, qo'lga — stavkalar Direktor sozlamasidan (fin_org.extra.payTax, fin_gl_payroll_tax_set; ozod xodimlar
--   o'sha ro'yxatdan). Bosh kitobda soliqlar avtomatik bo'lmagan oylarda ham hisoblanadi (stavka kiritilgan bo'lsa) — buxgalter hisobotini
--   tekshirish uchun. Uch tomonlama solishtiruv:
--     hisob (tizim)  ↔  bosh kitob (F4.7 soliq yozuvi; avtomatik oylarda)  ↔  topshirilgan hisobot (buxgalter kiritadi: JShDS, INPS,
--     ijtimoiy soliq jami va topshirilgan sana — fin_ptax_reports).
--   To'lov: muddat — keyingi oyning 15-sanasi; muddatgacha bankdan o'tkazilgani — 6410 va 6520 debeti pul hisobvarag'i (50xx/51xx) krediti bilan,
--   kerak bo'lgani: 6410 ← JShDS − INPS, 6520 ← INPS + ijtimoiy soliq.
--   INPS reyestri — xodim bo'yicha INPS summasi (ekrandan CSV). Ismlar faqat Direktorga (FD-28); boshqalarga — xodim kaliti.
--   Huquq: ko'rish va hisobotni kiritish — Direktor, MM, buxgalter; hisobot belgisini o'chirish — Direktor.
-- =====================================================================================================================

create table if not exists public.fin_ptax_reports (
  month       text primary key check (month ~ '^\d{4}-(0[1-9]|1[0-2])$'),
  pit         numeric not null check (pit >= 0 and pit < 1e13 and pit = round(pit, 2)),
  inps        numeric not null check (inps >= 0 and inps < 1e13 and inps = round(inps, 2)),
  social      numeric not null check (social >= 0 and social < 1e13 and social = round(social, 2)),
  "filedOn"   date not null,
  note        text not null default '' check (length(note) <= 300),
  "byId"      text,
  "byName"    text not null default '',
  at          timestamptz not null default now(),
  constraint fin_ptax_reports_inps_chk check (inps <= pit)
);

do $$ begin
  alter table public.fin_ptax_reports enable row level security;
  revoke all on table public.fin_ptax_reports from public, anon, authenticated;
  grant select on table public.fin_ptax_reports to authenticated;
  grant all on table public.fin_ptax_reports to service_role;
  drop policy if exists fin_ptax_reports_sel on public.fin_ptax_reports;
  create policy fin_ptax_reports_sel on public.fin_ptax_reports for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_ptax_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if coalesce(current_setting('iqror.fin_ptax_rpc', true), '') <> '1' then
    raise exception 'Maosh soliqlari hisoboti faqat o''z funksiyasi orqali o''zgaradi' using errcode = '42501', hint = 'fin:ptax_rpc_only';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke all on function app.fin_ptax_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_ptax_guard on public.fin_ptax_reports;
create trigger trg_fin_ptax_guard before insert or update or delete on public.fin_ptax_reports for each row execute function app.fin_ptax_guard();
select app.chlog_attach('fin_ptax_reports', 'pit,inps,social,filedOn,byId');

-- Oy: 'YYYY-MM' (bo'sh — oxirgi tugagan oy).
create or replace function app.fin_ptax_month(p_m text) returns text
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text := nullif(btrim(coalesce(p_m, '')), '');
begin
  if v_m is null then return to_char(app.fin_today() - interval '1 month', 'YYYY-MM'); end if;
  if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:ptax_month'; end if;
  if (v_m || '-01')::date > app.fin_today() then raise exception 'Oy kelajakda' using errcode = '22023', hint = 'fin:ptax_month'; end if;
  return v_m;
end $$;
revoke all on function app.fin_ptax_month(text) from public, anon, authenticated;

-- Xodim bo'yicha hisob (stavka bor bo'lsa — bosh kitob avtomatikligidan qat'i nazar). F4.7 (app.fin_gl_pay_rows) bilan bir xil yaxlitlash.
create or replace function app.fin_ptax_rows(p_m text)
returns table (e text, ptype text, pid text, lname text, amt numeric, pit numeric, inps numeric, soc numeric, "noPit" boolean, "noSoc" boolean)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with c as (select app.fin_gl_pay_cfg() as j),
  t as (select coalesce(nullif(c.j ->> 'pit', '')::numeric, 0) as rp, coalesce(nullif(c.j ->> 'inps', '')::numeric, 0) as ri,
               coalesce(nullif(c.j ->> 'social', '')::numeric, 0) as rs,
               case when jsonb_typeof(c.j -> 'noPit') = 'array' then c.j -> 'noPit' else '[]'::jsonb end as np,
               case when jsonb_typeof(c.j -> 'noSocial') = 'array' then c.j -> 'noSocial' else '[]'::jsonb end as ns
          from c),
  l as (select pl."personType" as ptype, pl."personId" as pid, pl.name as lname, app.fin_gl_pay_ref(pl."personType", pl."refId") as e,
               app.fin_gl_pay_amt(pl.gross, pl.deduction, pl."subBonus") as amt
          from public.payroll_lines pl where pl."runId" = p_m)
  select l.e, l.ptype, l.pid, l.lname, l.amt, x.pit,
         case when x.pit > 0 then least(x.pit, round(l.amt * t.ri / 100)) else 0 end,
         case when t.ns ? coalesce(l.e, '') then 0 else round(l.amt * t.rs / 100) end,
         t.np ? coalesce(l.e, ''), t.ns ? coalesce(l.e, '')
    from l cross join t
    cross join lateral (select case when t.np ? coalesce(l.e, '') then 0 else round(l.amt * t.rp / 100) end as pit) x
   where l.amt > 0
$$;
revoke all on function app.fin_ptax_rows(text) from public, anon, authenticated;

-- Oy hisobi (huquqni chaqiruvchi tekshiradi).
create or replace function app.fin_ptax_calc(p_m text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_cfg jsonb := app.fin_gl_pay_cfg(); v_end date := ((p_m || '-01')::date + interval '1 month' - interval '1 day')::date;
  v_due date := ((p_m || '-01')::date + interval '1 month' + interval '14 day')::date; v_today date := app.fin_today();
  v_run public.payroll_runs%rowtype; v_tot jsonb; v_gl jsonb; v_rep public.fin_ptax_reports%rowtype; v_paid jsonb; v_e text;
  v_rates boolean; v_on boolean := app.fin_gl_pay_tax_on(p_m); v_probs jsonb := '[]'::jsonb; v_need6410 numeric; v_need6520 numeric;
  v_wh numeric;
begin
  v_rates := coalesce(nullif(v_cfg ->> 'pit', ''), nullif(v_cfg ->> 'social', '')) is not null;
  select * into v_run from public.payroll_runs pr where pr.id = p_m;
  select jsonb_build_object('n', count(*), 'amount', coalesce(sum(r.amt), 0), 'pit', coalesce(sum(r.pit), 0), 'inps', coalesce(sum(r.inps), 0),
                            'social', coalesce(sum(r.soc), 0), 'net', coalesce(sum(r.amt - r.pit), 0))
    into v_tot from app.fin_ptax_rows(p_m) r;
  -- bosh kitob: amaldagi soliq yozuvi
  select e.id into v_e from public.gl_entries e
   where e."sourceType" = 'payroll' and e."sourceId" = p_m and e."sourceKind" = 'tax'
     and not exists (select 1 from public.gl_entries z where z."reversalOf" = e.id)
   order by e."sourceVer" desc limit 1;
  if v_e is not null then
    select jsonb_build_object('pit', coalesce(sum(l.credit) filter (where l.account = '6410'), 0),
                              'inps', coalesce(sum(l.credit) filter (where l.account = '6520' and l.analytics ->> 'TX' = 'INPS'), 0),
                              'social', coalesce(sum(l.credit) filter (where l.account = '6520' and l.analytics ->> 'TX' = 'Ijtimoiy soliq'), 0))
      into v_gl from public.gl_lines l where l."entryId" = v_e;
  end if;
  -- muddatgacha o'tkazilgan (6410 / 6520 debeti, o'sha yozuvda pul hisobvarag'i krediti bilan)
  --   (audit 2026-12-15, A2-F11) faqat ish haqi soliqlari to'lovi: debet qatorida statiya OP-12 (JShDS va INPS) / OP-13 (ijtimoiy soliq)
  --   yoki soliq tahlili TX (JShDS / INPS / Ijtimoiy soliq). Avval 6410 / 6520 ga har qanday bank to'lovi (mol-mulk, yer solig'i, QQS —
  --   OP-14 va h.k.) «maosh soliqlari to'langan» deb sanalib, kam to'langan JShDS ogohlantirishini yashirardi.
  select jsonb_build_object('p6410', coalesce(sum(l.debit) filter (where l.account = '6410'), 0),
                            'p6520', coalesce(sum(l.debit) filter (where l.account = '6520'), 0))
    into v_paid
    from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
   where l.account in ('6410', '6520') and l.debit > 0 and e.day > v_end and e.day <= v_due
     and (coalesce(l."articleId", '') in ('OP-12', 'OP-13') or coalesce(l.analytics ->> 'TX', '') in ('JShDS', 'INPS', 'Ijtimoiy soliq'))
     and coalesce(e."sourceType", '') <> 'payroll' and e."reversalOf" is null
     and not exists (select 1 from public.gl_entries z where z."reversalOf" = e.id)
     and exists (select 1 from public.gl_lines c where c."entryId" = e.id and c.account ~ '^5[01]' and c.credit > 0);
  -- (audit 2026-12-15, A2-F2) vedomostda ish haqidan ushlab qolingan JShDS (payroll_lines.pit — payroll_submit muhrlagan) hisobdagi bilan
  --   bir xilmi: soliq sozlamasi vedomost yuborilgandan keyin o'zgargan (yoki soliqlar tasdiqlangan oy uchun keyin yoqilgan) bo'lsa — xodimga
  --   ushlanmagan (yoki ortiqcha ushlangan) soliq; vedomostni qayta ochib, qayta yuborish kerak.
  select coalesce(sum(pl.pit), 0) into v_wh from public.payroll_lines pl where pl."runId" = p_m;
  v_need6410 := (v_tot ->> 'pit')::numeric - (v_tot ->> 'inps')::numeric;
  v_need6520 := (v_tot ->> 'inps')::numeric + (v_tot ->> 'social')::numeric;
  select * into v_rep from public.fin_ptax_reports r where r.month = p_m;

  if not v_rates then v_probs := v_probs || jsonb_build_object('code', 'no_rates', 'level', 'error'); end if;
  if v_run.id is null then v_probs := v_probs || jsonb_build_object('code', 'no_run', 'level', 'error');
  elsif v_run.status is distinct from 'approved' then v_probs := v_probs || jsonb_build_object('code', 'run_draft', 'level', 'warn'); end if;
  if v_on and v_run.status = 'approved' and v_wh <> (v_tot ->> 'pit')::numeric then
    v_probs := v_probs || jsonb_build_object('code', 'pit_withheld', 'level', 'error');
  end if;
  if v_on and v_end <= v_today and v_end >= app.fin_gl_start() and v_run.status = 'approved' then
    if v_gl is null then v_probs := v_probs || jsonb_build_object('code', 'gl_missing', 'level', 'warn');
    elsif (v_gl ->> 'pit')::numeric <> (v_tot ->> 'pit')::numeric or (v_gl ->> 'inps')::numeric <> (v_tot ->> 'inps')::numeric
       or (v_gl ->> 'social')::numeric <> (v_tot ->> 'social')::numeric then
      v_probs := v_probs || jsonb_build_object('code', 'gl_diff', 'level', 'error');
    end if;
  end if;
  if v_rep.month is null then
    if v_today > v_due then v_probs := v_probs || jsonb_build_object('code', 'report_missing', 'level', 'error'); end if;
  elsif v_rep.pit <> (v_tot ->> 'pit')::numeric or v_rep.inps <> (v_tot ->> 'inps')::numeric or v_rep.social <> (v_tot ->> 'social')::numeric then
    v_probs := v_probs || jsonb_build_object('code', 'report_diff', 'level', 'error');
  elsif v_rep."filedOn" > v_due then
    v_probs := v_probs || jsonb_build_object('code', 'report_late', 'level', 'warn');
  end if;
  if v_today > v_due and v_rates and ((v_paid ->> 'p6410')::numeric < v_need6410 or (v_paid ->> 'p6520')::numeric < v_need6520) then
    v_probs := v_probs || jsonb_build_object('code', 'paid_short', 'level', 'warn');
  end if;

  return jsonb_build_object('month', p_m, 'end', v_end, 'due', v_due, 'today', v_today, 'rates', v_rates, 'autoGl', v_on,
    'rate', jsonb_build_object('pit', v_cfg -> 'pit', 'inps', v_cfg -> 'inps', 'social', v_cfg -> 'social'),
    'run', case when v_run.id is null then null else jsonb_build_object('status', v_run.status, 'approvedAt', v_run."approvedAt") end,
    'totals', v_tot, 'gl', v_gl,
    'report', case when v_rep.month is null then null else jsonb_build_object('pit', v_rep.pit, 'inps', v_rep.inps, 'social', v_rep.social,
                'filedOn', v_rep."filedOn", 'note', v_rep.note, 'byName', v_rep."byName", 'at', v_rep.at) end,
    'pay', jsonb_build_object('need6410', v_need6410, 'need6520', v_need6520, 'paid6410', v_paid -> 'p6410', 'paid6520', v_paid -> 'p6520'),
    'withheld', v_wh,
    'problems', v_probs,
    'ok', jsonb_array_length(v_probs) = 0);
end $$;
revoke all on function app.fin_ptax_calc(text) from public, anon, authenticated;

-- O'qish: {month}. Xodimlar ro'yxati — INPS reyestri uchun; ismlar faqat Direktorga.
create or replace function public.fin_ptax_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text; v_dir boolean := app.is_admin(); v_people jsonb;
begin
  if app.uid() is null or not app.fin_gl_reader() then
    raise exception 'Maosh soliqlari Direktor, Moliya menejeri va buxgalter uchun' using errcode = '42501', hint = 'fin:ptax_rights';
  end if;
  if p is not null and jsonb_typeof(p) <> 'object' then raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_m := app.fin_ptax_month(p ->> 'month');
  select coalesce(jsonb_agg(jsonb_build_object('e', r.e, 'type', r.ptype, 'pid', r.pid, 'name', case when v_dir then r.lname end,
                                               'amount', r.amt, 'pit', r.pit, 'inps', r.inps, 'social', r.soc, 'net', r.amt - r.pit,
                                               'noPit', r."noPit", 'noSocial', r."noSoc")
                            order by r.ptype, r.pid), '[]'::jsonb)
    into v_people from app.fin_ptax_rows(v_m) r;
  return app.fin_ptax_calc(v_m) || jsonb_build_object('people', v_people, 'masked', not v_dir, 'canClear', v_dir,
    'months', (select coalesce(jsonb_agg(jsonb_build_object('month', x.id, 'status', x.status,
                                         'reported', exists (select 1 from public.fin_ptax_reports r where r.month = x.id)) order by x.id desc), '[]'::jsonb)
                 from (select * from public.payroll_runs pr where pr.id ~ '^\d{4}-(0[1-9]|1[0-2])$' order by pr.id desc limit 24) x));
end $$;
revoke all on function public.fin_ptax_state(jsonb) from public, anon;
grant execute on function public.fin_ptax_state(jsonb) to authenticated;

-- Topshirilgan hisobot: {month, pit, inps, social, filedOn, note} yoki {month, clear: true} (Direktor).
create or replace function public.fin_ptax_report_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_m text; v_clear boolean; v_pit numeric; v_inps numeric; v_soc numeric; v_on date; v_note text; v_prev text; v_end date;
begin
  if v_uid is null or not app.fin_gl_reader() then
    raise exception 'Maosh soliqlari Direktor, Moliya menejeri va buxgalter uchun' using errcode = '42501', hint = 'fin:ptax_rights';
  end if;
  if p is null or jsonb_typeof(p) <> 'object'
     or exists (select 1 from jsonb_object_keys(p) k where k not in ('month', 'pit', 'inps', 'social', 'filedOn', 'note', 'clear')) then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_m := btrim(coalesce(p ->> 'month', ''));
  if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:ptax_month'; end if;
  v_end := ((v_m || '-01')::date + interval '1 month' - interval '1 day')::date;
  begin v_clear := coalesce((p ->> 'clear')::boolean, false);
  exception when others then raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input'; end;
  v_prev := current_setting('iqror.fin_ptax_rpc', true);
  if v_clear then
    if not app.is_admin() then raise exception 'Hisobot belgisini faqat Direktor o''chiradi' using errcode = '42501', hint = 'fin:ptax_rights'; end if;
    perform set_config('iqror.fin_ptax_rpc', '1', true);
    delete from public.fin_ptax_reports where month = v_m;
    perform set_config('iqror.fin_ptax_rpc', coalesce(v_prev, ''), true);
    return jsonb_build_object('month', v_m, 'cleared', true);
  end if;
  if v_end >= app.fin_today() then raise exception 'Oy hali tugamagan' using errcode = '22023', hint = 'fin:ptax_month'; end if;
  begin
    v_pit := (p ->> 'pit')::numeric; v_inps := (p ->> 'inps')::numeric; v_soc := (p ->> 'social')::numeric; v_on := (p ->> 'filedOn')::date;
  exception when others then raise exception 'Summa yoki sana noto''g''ri' using errcode = '22023', hint = 'fin:ptax_amount'; end;
  if v_pit is null or v_inps is null or v_soc is null or v_pit < 0 or v_inps < 0 or v_soc < 0 or v_pit >= 1e13 or v_soc >= 1e13
     or v_pit <> round(v_pit, 2) or v_inps <> round(v_inps, 2) or v_soc <> round(v_soc, 2) or v_pit = 'NaN'::numeric or v_soc = 'NaN'::numeric
     or v_inps = 'NaN'::numeric then
    raise exception 'Summa noto''g''ri (0 yoki musbat, 2 xonagacha)' using errcode = '22023', hint = 'fin:ptax_amount';
  end if;
  if v_inps > v_pit then raise exception 'INPS JShDS ichida — JShDS dan katta bo''lmaydi' using errcode = '22023', hint = 'fin:ptax_amount'; end if;
  if v_on is null or v_on <= v_end or v_on > app.fin_today() then
    raise exception 'Topshirilgan sana oy tugagandan keyin va bugundan kech bo''lmasin' using errcode = '22023', hint = 'fin:ptax_date';
  end if;
  v_note := btrim(coalesce(p ->> 'note', ''));
  if length(v_note) > 300 then raise exception 'Izoh 300 belgigacha' using errcode = '22023', hint = 'fin:bad_input'; end if;
  perform set_config('iqror.fin_ptax_rpc', '1', true);
  insert into public.fin_ptax_reports (month, pit, inps, social, "filedOn", note, "byId", "byName", at)
  values (v_m, v_pit, v_inps, v_soc, v_on, v_note, v_uid, app.fin_exp_who(v_uid), app.fin_now())
  on conflict (month) do update set pit = excluded.pit, inps = excluded.inps, social = excluded.social, "filedOn" = excluded."filedOn",
                                    note = excluded.note, "byId" = excluded."byId", "byName" = excluded."byName", at = excluded.at;
  perform set_config('iqror.fin_ptax_rpc', coalesce(v_prev, ''), true);
  return app.fin_ptax_calc(v_m);
end $$;
revoke all on function public.fin_ptax_report_save(jsonb) from public, anon;
grant execute on function public.fin_ptax_report_save(jsonb) to authenticated;

notify pgrst, 'reload schema';
