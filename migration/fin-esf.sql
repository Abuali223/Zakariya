\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-esf.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F6.4 (reliz 55): ISH BERUVCHI TO'LOVLARI — OYLIK DALOLATNOMA VA ESF MAYDONLARI (FD-34, CL-24).
--   Reja: «ESF maydonlari; ish beruvchi dalolatnomalari». FD-34: o'quvchi bo'yicha, to'lovchi — tashkilot; oylik ma'lumotnoma; ESF — so'rov
--   bo'yicha. CL-24: bank o'tkazmasi uchun ESF — mansabdor fikri (normativ hujjat emas), shuning uchun ESF faqat tashkilot so'raganda.
--
--   Oy bo'yicha ro'yxat: shu oyda bank orqali o'quvchi uchun to'lagan tashkilotlar (kontragent turi org; F5.4 dalolatnomasi ta'rifi —
--   app.fin_cert_employer) va shu oy uchun ESF yozuvi bor tashkilotlar. Har biri: o'quvchilar soni, hisoblangan / to'langan, shu oyni
--   qamragan amaldagi dalolatnoma (ID-…, F5.4 da beriladi) va ESF holati.
--   ESF maydonlari (operator kabinetiga kiritish uchun; tizim tashqariga hech narsa yubormaydi): sotuvchi (maktab: nom, STIR, manzil,
--   hisob raqami va MFO), xaridor (tashkilot kartasidan: nom, STIR, hisob, MFO, bank, shartnoma), qatorlar — har o'quvchi uchun shu oy
--   hisoblangan summa: xizmat nomi, IKPU (MXIK) kodi, o'lchov birligi kodi, miqdor 1, narx, QQS — «QQSsiz». Yetishmayotgan maydonlar
--   ro'yxati. O'quvchi ismi faqat Direktorga (FD-28, CL-11); boshqalarga — «5A-sinf o'quvchisi».
--   ESF jurnali (fin_esf): so'rov (sana, izoh) → berildi (ESF raqami va sanasi; maydonlar to'liq bo'lishi shart; summa va qatorlar soni,
--   ma'lumot izi saqlanadi — keyin to'lov / hisob o'zgarsa «o'zgargan» deb ko'rsatiladi) → bekor (sabab bilan; berilgan ESF ni faqat
--   Direktor bekor qiladi). Tashkilot va oy bo'yicha bitta amaldagi yozuv; ESF raqami takrorlanmaydi.
--   Sozlama (fin_org.extra.esf): xizmat nomi, IKPU kodi (17 raqam), o'lchov birligi kodi, sotuvchi hisobi (fin_bank_accounts) — maktab
--   buxgalteri kiritadi. Huquq: hammasi — Direktor, MM, buxgalter (app.fin_gl_reader()).
-- =====================================================================================================================

create table if not exists public.fin_esf (
  id                 text primary key check (id ~ '^es_[0-9a-f]{32}$'),
  "counterpartyId"   text not null references public.fin_counterparties (id),
  month              text not null check (month ~ '^\d{4}-(0[1-9]|1[0-2])$'),
  status             text not null check (status in ('requested', 'issued', 'canceled')),
  "requestedOn"      date,
  "requestNote"      text not null default '' check (length("requestNote") <= 300),
  "esfNo"            text check ("esfNo" is null or "esfNo" ~ '^[0-9A-Za-z/-]{1,60}$'),
  "esfDate"          date,
  amount             numeric check (amount is null or (amount >= 0 and amount < 1e13 and amount = round(amount, 2))),
  items              int check (items is null or items between 0 and 10000),
  fp                 text check (fp is null or fp ~ '^[0-9a-f]{32}$'),
  "byId"             text,
  "byName"           text not null default '',
  at                 timestamptz not null default now(),
  "issuedById"       text,
  "issuedByName"     text not null default '',
  "issuedAt"         timestamptz,
  "cancelReason"     text check ("cancelReason" is null or length(btrim("cancelReason")) between 5 and 300),
  "canceledByName"   text not null default '',
  "canceledAt"       timestamptz,
  constraint fin_esf_issued_chk check (status <> 'issued' or ("esfNo" is not null and "esfDate" is not null and amount is not null and fp is not null)),
  constraint fin_esf_cancel_chk check ((status = 'canceled') = ("cancelReason" is not null))
);
create unique index if not exists fin_esf_active_uq on public.fin_esf ("counterpartyId", month) where status <> 'canceled';
create unique index if not exists fin_esf_no_uq on public.fin_esf ("esfNo") where status = 'issued';

do $$ begin
  alter table public.fin_esf enable row level security;
  revoke all on table public.fin_esf from public, anon, authenticated;
  grant select on table public.fin_esf to authenticated;
  grant all on table public.fin_esf to service_role;
  drop policy if exists fin_esf_sel on public.fin_esf;
  create policy fin_esf_sel on public.fin_esf for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_esf_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if coalesce(current_setting('iqror.fin_esf_rpc', true), '') <> '1' then
    raise exception 'ESF jurnali faqat o''z funksiyasi orqali o''zgaradi' using errcode = '42501', hint = 'fin:esf_rpc_only';
  end if;
  if tg_op = 'DELETE' then raise exception 'ESF yozuvi o''chirilmaydi — bekor qiling' using errcode = '42501', hint = 'fin:esf_rpc_only'; end if;
  return new;
end $$;
revoke all on function app.fin_esf_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_esf_guard on public.fin_esf;
create trigger trg_fin_esf_guard before insert or update or delete on public.fin_esf for each row execute function app.fin_esf_guard();
select app.chlog_attach('fin_esf', 'status,esfNo,esfDate,amount,cancelReason');

create or replace function app.fin_esf_rights() returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if app.uid() is null or not app.fin_gl_reader() then
    raise exception 'ESF va dalolatnomalar Direktor, Moliya menejeri va buxgalter uchun' using errcode = '42501', hint = 'fin:esf_rights';
  end if;
end $$;
revoke all on function app.fin_esf_rights() from public, anon, authenticated;

-- Tugagan oy: 'YYYY-MM' (bo'sh — oxirgi tugagan oy).
create or replace function app.fin_esf_month(p_m text) returns text
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text := nullif(btrim(coalesce(p_m, '')), '');
begin
  if v_m is null then return to_char(app.fin_today() - interval '1 month', 'YYYY-MM'); end if;
  if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023', hint = 'fin:esf_month'; end if;
  if ((v_m || '-01')::date + interval '1 month')::date > app.fin_today() then
    raise exception 'Oy hali tugamagan' using errcode = '22023', hint = 'fin:esf_month';
  end if;
  return v_m;
end $$;
revoke all on function app.fin_esf_month(text) from public, anon, authenticated;

create or replace function app.fin_esf_cfg() returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select case when jsonb_typeof(o.extra -> 'esf') = 'object' then o.extra -> 'esf' end
                     from public.fin_org o where o.id = 'main'), '{}'::jsonb)
$$;
revoke all on function app.fin_esf_cfg() from public, anon, authenticated;

-- ESF maydonlari. p_names — o'quvchi ismi (Direktor) yoki sinf belgisi. fp — doim ismli to'liq ma'lumotdan.
create or replace function app.fin_esf_fields(p_cp text, p_m text, p_names boolean) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_from date := (p_m || '-01')::date; v_to date := ((p_m || '-01')::date + interval '1 month')::date - 1;
  v_emp jsonb; v_cfg jsonb := app.fin_esf_cfg(); v_org public.fin_org%rowtype; v_acc public.fin_bank_accounts%rowtype;
  v_cp public.fin_counterparties%rowtype; v_items jsonb; v_full jsonb; v_total numeric; v_n int; v_miss text[] := '{}';
  v_svc text; v_mlab text;
begin
  v_emp := app.fin_cert_employer(p_cp, v_from, v_to);
  select * into v_cp from public.fin_counterparties c where c.id = p_cp;
  select * into v_org from public.fin_org o where o.id = 'main';
  select * into v_acc from public.fin_bank_accounts a
   where a.kind = 'bank' and a.active and (coalesce(v_cfg ->> 'accountId', '') = '' or a.id = v_cfg ->> 'accountId')
   order by (a.id = coalesce(v_cfg ->> 'accountId', '')) desc, a."startDate", a.id limit 1;
  v_svc := coalesce(nullif(btrim(v_cfg ->> 'serviceName'), ''), 'Ta''lim xizmati');
  v_mlab := extract(year from v_from)::int || '-yil ' || (array['yanvar','fevral','mart','aprel','may','iyun','iyul','avgust','sentabr','oktabr','noyabr','dekabr'])[extract(month from v_from)::int];
  select coalesce(jsonb_agg(jsonb_build_object('no', x.rn, 'sid', x.sid,
             'name', v_svc || ', ' || v_mlab || ' (' || x.label || ')',
             'ikpu', coalesce(v_cfg ->> 'ikpu', ''), 'unit', coalesce(v_cfg ->> 'unit', ''), 'qty', 1,
             'price', x.charged, 'vat', 'QQSsiz', 'amount', x.charged) order by x.rn), '[]'::jsonb),
         coalesce(sum(x.charged), 0), count(*)
    into v_items, v_total, v_n
    from (select s ->> 'sid' as sid, (s ->> 'charged')::numeric as charged,
                 case when p_names and btrim(coalesce(s ->> 'name', '')) <> '' then s ->> 'name'
                      else coalesce((s ->> 'grade') || coalesce(s ->> 'letter', '') || '-sinf o''quvchisi', 'o''quvchi') end as label,
                 row_number() over (order by (s ->> 'grade')::int nulls last, s ->> 'name', s ->> 'sid') as rn
            from jsonb_array_elements(v_emp -> 'students') s where (s ->> 'charged')::numeric > 0) x;
  if coalesce(v_org.stir, '') !~ '^\d{9}$' then v_miss := array_append(v_miss, 'seller_stir'); end if;
  if v_acc.id is null then v_miss := array_append(v_miss, 'seller_account'); end if;
  if coalesce(v_cp.stir, '') !~ '^\d{9}$' then v_miss := array_append(v_miss, 'buyer_stir'); end if;
  if coalesce(v_cp.account, '') = '' then v_miss := array_append(v_miss, 'buyer_account'); end if;
  if coalesce(v_cp."contractNo", '') = '' then v_miss := array_append(v_miss, 'contract'); end if;
  if coalesce(v_cfg ->> 'ikpu', '') !~ '^\d{17}$' then v_miss := array_append(v_miss, 'ikpu'); end if;
  if coalesce(v_cfg ->> 'unit', '') = '' then v_miss := array_append(v_miss, 'unit'); end if;
  if v_n = 0 then v_miss := array_append(v_miss, 'no_items'); end if;
  return jsonb_build_object('month', p_m, 'from', v_from, 'to', v_to,
    'seller', jsonb_build_object('name', coalesce(nullif(v_org."nameUz", ''), v_org."nameRu", ''), 'stir', coalesce(v_org.stir, ''),
                                 'address', coalesce(v_org.place, ''), 'account', coalesce(v_acc.account, ''), 'mfo', coalesce(v_acc.mfo, ''),
                                 'bankName', coalesce(v_acc."bankName", ''), 'vat', 'QQS to''lovchisi emas'),
    'buyer', jsonb_build_object('id', v_cp.id, 'name', v_cp.name, 'stir', coalesce(v_cp.stir, ''), 'account', coalesce(v_cp.account, ''),
                                'mfo', coalesce(v_cp.mfo, ''), 'bankName', coalesce(v_cp."bankName", ''),
                                'contractNo', coalesce(v_cp."contractNo", ''), 'contractDate', v_cp."contractDate"),
    'items', v_items, 'total', trim_scale(v_total), 'count', v_n, 'missing', to_jsonb(v_miss));
end $$;
revoke all on function app.fin_esf_fields(text, text, boolean) from public, anon, authenticated;

create or replace function app.fin_esf_fp(p_cp text, p_m text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select md5((x - 'missing')::text) from (select app.fin_esf_fields(p_cp, p_m, true) as x) y
$$;
revoke all on function app.fin_esf_fp(text, text) from public, anon, authenticated;

-- ---------- RPC ----------
-- Oy ro'yxati: {month}
create or replace function public.fin_esf_state(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text; v_from date; v_to date; v_rows jsonb := '[]'::jsonb; r record; v_emp jsonb; v_e public.fin_esf%rowtype; v_act public.fin_certs%rowtype;
        v_f jsonb; v_cfg jsonb := app.fin_esf_cfg();
begin
  perform app.fin_esf_rights();
  if p is not null and jsonb_typeof(p) <> 'object' then raise exception 'Parametr obyekt bo''lishi kerak' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_m := app.fin_esf_month(p ->> 'month');
  v_from := (v_m || '-01')::date; v_to := (v_from + interval '1 month')::date - 1;
  for r in
    select c.id from public.fin_counterparties c
     where c.kind = 'org' and (
       exists (select 1 from public.fin_bank_lines l join public.payments pp on pp.id = l."linkId"
                where l."counterpartyId" = c.id and l."linkSrc" = 'pay' and l.state = 'done' and l.dir = 'in' and l.day between v_from and v_to
                  and coalesce(pp."studentId", '') <> '')
       or exists (select 1 from public.fin_esf e where e."counterpartyId" = c.id and e.month = v_m))
     order by c.name, c.id
  loop
    v_emp := app.fin_cert_employer(r.id, v_from, v_to);
    v_f := app.fin_esf_fields(r.id, v_m, false);
    select * into v_e from public.fin_esf e where e."counterpartyId" = r.id and e.month = v_m order by (e.status <> 'canceled') desc, e.at desc limit 1;
    select * into v_act from public.fin_certs c
     where c.kind = 'employer' and c.subject = r.id and c.status = 'active' and c."dateFrom" <= v_from and c."dateTo" >= v_to
     order by c."issuedAt" desc limit 1;
    v_rows := v_rows || jsonb_build_object('id', r.id, 'name', v_emp #>> '{party,name}', 'stir', v_emp #>> '{party,stir}',
      'students', jsonb_array_length(v_emp -> 'students'), 'charged', v_emp -> 'charged', 'paid', v_emp -> 'paid', 'esfTotal', v_f -> 'total',
      'act', case when v_act.id is null then null else jsonb_build_object('no', v_act.no, 'from', v_act."dateFrom", 'to', v_act."dateTo") end,
      'esf', case when v_e.id is null then null else jsonb_build_object('status', v_e.status, 'requestedOn', v_e."requestedOn", 'note', v_e."requestNote",
               'esfNo', v_e."esfNo", 'esfDate', v_e."esfDate", 'amount', v_e.amount, 'items', v_e.items, 'byName', v_e."byName",
               'issuedByName', v_e."issuedByName", 'cancelReason', v_e."cancelReason",
               'changed', v_e.status = 'issued' and v_e.fp is distinct from app.fin_esf_fp(r.id, v_m)) end,
      'missing', v_f -> 'missing');
  end loop;
  return jsonb_build_object('month', v_m, 'from', v_from, 'to', v_to, 'rows', v_rows,
    'cfg', jsonb_build_object('serviceName', coalesce(v_cfg ->> 'serviceName', ''), 'ikpu', coalesce(v_cfg ->> 'ikpu', ''),
                              'unit', coalesce(v_cfg ->> 'unit', ''), 'accountId', coalesce(v_cfg ->> 'accountId', '')),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'account', a.account) order by a."startDate", a.id), '[]'::jsonb)
                   from public.fin_bank_accounts a where a.kind = 'bank' and a.active),
    'summary', jsonb_build_object('orgs', jsonb_array_length(v_rows),
      'noAct', (select count(*) from jsonb_array_elements(v_rows) x where x -> 'act' = 'null'::jsonb),
      'requested', (select count(*) from jsonb_array_elements(v_rows) x where x #>> '{esf,status}' = 'requested'),
      'issued', (select count(*) from jsonb_array_elements(v_rows) x where x #>> '{esf,status}' = 'issued'),
      'changed', (select count(*) from jsonb_array_elements(v_rows) x where (x #>> '{esf,changed}')::boolean)),
    'names', app.is_admin(), 'canCancelIssued', app.is_admin());
end $$;
revoke all on function public.fin_esf_state(jsonb) from public, anon;
grant execute on function public.fin_esf_state(jsonb) to authenticated;

-- ESF maydonlari: {counterpartyId, month}
create or replace function public.fin_esf_fields(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text;
begin
  perform app.fin_esf_rights();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_m := app.fin_esf_month(coalesce(p ->> 'month', ''));
  return app.fin_esf_fields(btrim(coalesce(p ->> 'counterpartyId', '')), v_m, app.is_admin());
exception when sqlstate 'P0002' then
  raise exception 'Tashkilot (kontragent turi «tashkilot») topilmadi' using errcode = 'P0002', hint = 'fin:esf_party';
end $$;
revoke all on function public.fin_esf_fields(jsonb) from public, anon;
grant execute on function public.fin_esf_fields(jsonb) to authenticated;

-- Jurnal: {counterpartyId, month, action: request|issue|cancel, requestedOn?, note?, esfNo?, esfDate?, reason?}
create or replace function public.fin_esf_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_cp text; v_m text; v_act text; v_e public.fin_esf%rowtype; v_f jsonb; v_prev text; v_d date; v_no text;
        v_note text; v_reason text; v_who text; v_today date := app.fin_today(); v_from date;
begin
  perform app.fin_esf_rights();
  if p is null or jsonb_typeof(p) <> 'object'
     or exists (select 1 from jsonb_object_keys(p) k where k not in ('counterpartyId', 'month', 'action', 'requestedOn', 'note', 'esfNo', 'esfDate', 'reason')) then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_act := btrim(coalesce(p ->> 'action', ''));
  if v_act not in ('request', 'issue', 'cancel') then raise exception 'Amal: request, issue yoki cancel' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_cp := btrim(coalesce(p ->> 'counterpartyId', ''));
  if not exists (select 1 from public.fin_counterparties c where c.id = v_cp and c.kind = 'org') then
    raise exception 'Tashkilot (kontragent turi «tashkilot») topilmadi' using errcode = 'P0002', hint = 'fin:esf_party';
  end if;
  v_m := app.fin_esf_month(coalesce(p ->> 'month', '')); v_from := (v_m || '-01')::date;
  v_who := app.fin_exp_who(v_uid);
  perform pg_advisory_xact_lock(hashtext('iqror_esf:' || v_cp || ':' || v_m));
  select * into v_e from public.fin_esf e where e."counterpartyId" = v_cp and e.month = v_m and e.status <> 'canceled' for update;
  v_prev := current_setting('iqror.fin_esf_rpc', true);
  perform set_config('iqror.fin_esf_rpc', '1', true);

  if v_act = 'request' then
    if v_e.id is not null then raise exception 'Bu oy uchun ESF yozuvi bor' using errcode = '23505', hint = 'fin:esf_dup'; end if;
    begin v_d := coalesce(nullif(btrim(coalesce(p ->> 'requestedOn', '')), '')::date, v_today);
    exception when others then raise exception 'Sana noto''g''ri' using errcode = '22023', hint = 'fin:esf_date'; end;
    if v_d > v_today then raise exception 'So''rov sanasi kelajakda' using errcode = '22023', hint = 'fin:esf_date'; end if;
    v_note := btrim(coalesce(p ->> 'note', ''));
    if length(v_note) > 300 then raise exception 'Izoh 300 belgigacha' using errcode = '22023', hint = 'fin:bad_input'; end if;
    insert into public.fin_esf (id, "counterpartyId", month, status, "requestedOn", "requestNote", "byId", "byName", at)
    values ('es_' || replace(gen_random_uuid()::text, '-', ''), v_cp, v_m, 'requested', v_d, v_note, v_uid, v_who, app.fin_now());

  elsif v_act = 'issue' then
    if v_e.status = 'issued' then raise exception 'ESF allaqachon berilgan' using errcode = '23505', hint = 'fin:esf_dup'; end if;
    v_no := btrim(coalesce(p ->> 'esfNo', ''));
    if v_no !~ '^[0-9A-Za-z/-]{1,60}$' then raise exception 'ESF raqami: harf, raqam, «/» yoki «-», 60 belgigacha' using errcode = '22023', hint = 'fin:esf_no'; end if;
    if exists (select 1 from public.fin_esf e where e."esfNo" = v_no and e.status = 'issued') then
      raise exception 'Bu ESF raqami boshqa yozuvda' using errcode = '23505', hint = 'fin:esf_no_dup';
    end if;
    begin v_d := (p ->> 'esfDate')::date;
    exception when others then raise exception 'Sana noto''g''ri' using errcode = '22023', hint = 'fin:esf_date'; end;
    if v_d is null or v_d < v_from or v_d > v_today then
      raise exception 'ESF sanasi oy boshidan bugungacha' using errcode = '22023', hint = 'fin:esf_date';
    end if;
    v_f := app.fin_esf_fields(v_cp, v_m, true);
    if jsonb_array_length(v_f -> 'missing') > 0 then
      raise exception 'ESF maydonlari to''liq emas: %', (select string_agg(x, ', ') from jsonb_array_elements_text(v_f -> 'missing') x)
        using errcode = '22023', hint = 'fin:esf_missing';
    end if;
    if v_e.id is null then
      insert into public.fin_esf (id, "counterpartyId", month, status, "requestedOn", "byId", "byName", at, "esfNo", "esfDate", amount, items, fp,
                                  "issuedById", "issuedByName", "issuedAt")
      values ('es_' || replace(gen_random_uuid()::text, '-', ''), v_cp, v_m, 'issued', null, v_uid, v_who, app.fin_now(), v_no, v_d,
              (v_f ->> 'total')::numeric, (v_f ->> 'count')::int, app.fin_esf_fp(v_cp, v_m), v_uid, v_who, app.fin_now());
    else
      update public.fin_esf set status = 'issued', "esfNo" = v_no, "esfDate" = v_d, amount = (v_f ->> 'total')::numeric, items = (v_f ->> 'count')::int,
                                fp = app.fin_esf_fp(v_cp, v_m), "issuedById" = v_uid, "issuedByName" = v_who, "issuedAt" = app.fin_now()
       where id = v_e.id;
    end if;

  else
    if v_e.id is null then raise exception 'Bekor qilinadigan ESF yozuvi yo''q' using errcode = 'P0002', hint = 'fin:esf_none'; end if;
    if v_e.status = 'issued' and not app.is_admin() then
      raise exception 'Berilgan ESF ni faqat Direktor bekor qiladi' using errcode = '42501', hint = 'fin:esf_rights';
    end if;
    v_reason := btrim(coalesce(p ->> 'reason', ''));
    if length(v_reason) not between 5 and 300 then raise exception 'Sabab 5–300 belgi' using errcode = '22023', hint = 'fin:esf_reason'; end if;
    update public.fin_esf set status = 'canceled', "cancelReason" = v_reason, "canceledByName" = v_who, "canceledAt" = app.fin_now() where id = v_e.id;
  end if;

  perform set_config('iqror.fin_esf_rpc', coalesce(v_prev, ''), true);
  return public.fin_esf_state(jsonb_build_object('month', v_m));
end $$;
revoke all on function public.fin_esf_save(jsonb) from public, anon;
grant execute on function public.fin_esf_save(jsonb) to authenticated;

-- Sozlama: {serviceName, ikpu, unit, accountId}
create or replace function public.fin_esf_cfg_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_svc text; v_ikpu text; v_unit text; v_acc text; v jsonb;
begin
  perform app.fin_esf_rights();
  if p is null or jsonb_typeof(p) <> 'object'
     or exists (select 1 from jsonb_object_keys(p) k where k not in ('serviceName', 'ikpu', 'unit', 'accountId')) then
    raise exception 'Parametr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_svc := btrim(coalesce(p ->> 'serviceName', '')); v_ikpu := btrim(coalesce(p ->> 'ikpu', ''));
  v_unit := btrim(coalesce(p ->> 'unit', '')); v_acc := btrim(coalesce(p ->> 'accountId', ''));
  if length(v_svc) > 120 then raise exception 'Xizmat nomi 120 belgigacha' using errcode = '22023', hint = 'fin:esf_cfg'; end if;
  if v_ikpu <> '' and v_ikpu !~ '^\d{17}$' then raise exception 'IKPU (MXIK) kodi — 17 raqam' using errcode = '22023', hint = 'fin:esf_cfg'; end if;
  if v_unit <> '' and v_unit !~ '^[0-9A-Za-z-]{1,20}$' then raise exception 'O''lchov birligi kodi: 20 belgigacha' using errcode = '22023', hint = 'fin:esf_cfg'; end if;
  if v_acc <> '' and not exists (select 1 from public.fin_bank_accounts a where a.id = v_acc and a.kind = 'bank' and a.active) then
    raise exception 'Bank hisobi topilmadi' using errcode = '22023', hint = 'fin:esf_cfg';
  end if;
  v := jsonb_build_object('serviceName', v_svc, 'ikpu', v_ikpu, 'unit', v_unit, 'accountId', v_acc);
  update public.fin_org set extra = extra || jsonb_build_object('esf', v), "updatedAt" = now(), "updatedBy" = app.uid() where id = 'main';
  return v;
end $$;
revoke all on function public.fin_esf_cfg_save(jsonb) from public, anon;
grant execute on function public.fin_esf_cfg_save(jsonb) to authenticated;

notify pgrst, 'reload schema';
