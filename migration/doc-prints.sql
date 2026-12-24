\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: doc-prints.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- doc-prints.sql — BARCHA AMALIYOT HUJJATLARINI QAYTA KO'RISH VA CHOP ETISH, «NUSXA» BELGISI (egasi, 2026-12-24):
--   «Barcha amaliyotlar hujjatini qayta ko'rish va printerda chop etish imkoni bo'lsin … Asl nusxa vedomost tayyorlangan kundan boshlab 3 ish
--    kunigacha amal qiladi. Har bir chiqarilgan hujjat 3 kungacha aslicha qolsin, keyingilari nusxasi bo'lib chiqarilsin.»
--   Turlar (kind):  doc — kassa orderi / dalolatnoma (cash_docs)      book — KO-4 varag'i (cash_days)          count — sanash dalolatnomasi
--                   fix — qayta tasnif dalolatnomasi («QT-»)          payroll — oylik vedomosti (payroll_runs)
--                   salary / advance / expense / expdoc — kassa orderisiz (naqdsiz yoki kassadan oldingi) maosh, avans, xarajat varaqasi
--                   cert — to'lov ma'lumotnomasi (fin_certs)
--   Muddat: chiqarilgan kun — 1-kun; 3 kalendar kun (app.doc_until), vedomostda — 3 ish kuni (app.doc_until_work). Asl / nusxani FAQAT server
--   belgilaydi (sana — bazadagi yozuvdan, bugun — app.fin_today). Har chop etish jurnalga yoziladi: kassa orderi va KO-4 — cash_prints
--   (kassa_print_mark), qolganlari — doc_prints. Hisobotlar (oylik, KO-3, matritsa, ro'yxatlar, qaydnoma) — chiqarilgan hujjat emas: har safar
--   joriy ma'lumotdan tuziladi, muddat va «NUSXA» belgisi yo'q.
-- Idempotent. Kassa jadvallariga yozmaydi (cash_prints'dan tashqari — kassa_print_mark orqali).
-- =====================================================================
create table if not exists public.doc_prints (
  id           text primary key default 'dp_' || replace(gen_random_uuid()::text, '-', ''),
  kind         text not null,
  "docId"      text not null,
  version      int not null default 0,                    -- vedomost versiyasi (qayta tayyorlangan — yangi hujjat)
  mode         text not null check (mode in ('original', 'copy')),
  "issuedOn"   date not null,
  "validUntil" date not null,
  "byUid"      text,
  "byName"     text,
  at           timestamptz not null default now()
);
create index if not exists doc_prints_doc_idx on public.doc_prints (kind, "docId");
alter table public.doc_prints enable row level security;   -- siyosat yo'q: brauzer faqat RPC orqali
revoke all on public.doc_prints from anon, authenticated;
grant all on public.doc_prints to service_role;
create or replace function app.doc_prints_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  raise exception 'Chop etish jurnali faqat qo''shiladi (o''zgartirish va o''chirish yo''q)' using errcode = '42501';
end $$;
revoke all on function app.doc_prints_guard() from public, anon, authenticated;
drop trigger if exists trg_doc_prints_guard on public.doc_prints;
create trigger trg_doc_prints_guard before update or delete on public.doc_prints for each row execute function app.doc_prints_guard();

-- Matnli sana ustunlari (salary_payments.date, expenses.date …) — xavfsiz o'girish (noto'g'ri matn — null).
create or replace function app.doc_day(p text) returns date
language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
begin
  if coalesce(p, '') !~ '^\d{4}-\d{2}-\d{2}' then return null; end if;
  return left(p, 10)::date;
exception when others then return null; end $$;
revoke all on function app.doc_day(text) from public, anon, authenticated;

-- Kim qaysi turni ko'radi va chop etadi. Maosh, avans, vedomost — maoshni ko'radiganlar va buxgalter; kassa va xarajat — kassani o'qiydiganlar;
--   qayta tasnif — 2-ro'yxat va Direktor; ma'lumotnoma — bosh kitob o'quvchilari (fin_cert_rights bilan bir xil).
create or replace function app.doc_can(p_kind text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(app.uid() is not null and case
    when p_kind in ('payroll', 'salary', 'advance') then app.can_see_salary() or app.acc_read()   -- buxgalter: F1.21 o'qish ro'yxati kaliti (fin-rights.sql) o'chiq bo'lsa — yo'q
    when p_kind in ('doc', 'book', 'count', 'expense', 'expdoc') then app.kassa_reader()
    when p_kind = 'fix' then app.is_admin() or app.fin_list2()
    when p_kind = 'cert' then app.fin_gl_reader()
    else false end, false)
$$;
revoke all on function app.doc_can(text) from public, anon, authenticated;

-- Hujjat chiqarilgan kun, amal muddati va versiyasi. Topilmasa yoki hali hujjat bo'lmasa (qoralama) — qator yo'q.
create or replace function app.doc_issue(p_kind text, p_id text) returns table ("issuedOn" date, "validUntil" date, version int)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with x as (
    select (coalesce(c."postedAt", c."createdAt") at time zone 'Asia/Tashkent')::date as d, 0 as v from public.cash_docs c
     where p_kind = 'doc' and c.id = p_id and c.no is not null
    union all select coalesce((d."closedAt" at time zone 'Asia/Tashkent')::date, d.day), d."reopenCount" from public.cash_days d
     where p_kind = 'book' and d.id = p_id and d.status <> 'open'
    union all select (n.at at time zone 'Asia/Tashkent')::date, 0 from public.cash_counts n where p_kind = 'count' and n.id = p_id
    union all select (f."decidedAt" at time zone 'Asia/Tashkent')::date, 0 from public.cash_doc_fixes f
     where p_kind = 'fix' and f.id = p_id and f.status = 'approved'
    union all select (r."submittedAt" at time zone 'Asia/Tashkent')::date, r.version from public.payroll_runs r
     where p_kind = 'payroll' and r.id = p_id and r.status in ('submitted', 'fin_ok', 'approved') and r."submittedAt" is not null
    union all select coalesce((s."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(s.date)), 0 from public.salary_payments s
     where p_kind = 'salary' and s.id = p_id and s."cashDocId" is null
    union all select coalesce((a."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(a.date)), 0 from public.staff_advances a
     where p_kind = 'advance' and a.id = p_id and a."cashDocId" is null
    union all select coalesce((e."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(e.date)), 0 from public.expenses e
     where p_kind = 'expense' and e.id = p_id and e."cashDocId" is null
    union all select coalesce((e."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(e.date::text)), 0 from public.fin_exp_docs e
     where p_kind = 'expdoc' and e.id = p_id
    union all select (k."issuedAt" at time zone 'Asia/Tashkent')::date, 0 from public.fin_certs k
     where p_kind = 'cert' and k.id = p_id and k.status = 'active')
  select x.d, case when p_kind = 'payroll' then app.doc_until_work(x.d) else app.doc_until(x.d) end, x.v from x where x.d is not null
$$;
revoke all on function app.doc_issue(text, text) from public, anon, authenticated;

-- Ko'rish uchun (jurnalga yozmaydi): hozir chop etilsa asl nusxami yoki «NUSXA», qachongacha, avval necha marta chop etilgan.
create or replace function public.doc_print_info(p_kind text, p_id text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare x record; v_prior int; v_repl boolean := false;
begin
  if not app.doc_can(p_kind) then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select * into x from app.doc_issue(p_kind, p_id);
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_issued'); end if;
  if p_kind in ('doc', 'book') then
    select count(*) into v_prior from public.cash_prints c where c.kind = p_kind and case when p_kind = 'doc' then c."docId" else c."dayId" end = p_id and c.version = x.version;
    v_repl := p_kind = 'book' and exists (select 1 from public.cash_prints c where c.kind = 'book' and c."dayId" = p_id and c.version < x.version);
  else
    select count(*) into v_prior from public.doc_prints d where d.kind = p_kind and d."docId" = p_id and d.version = x.version;
  end if;
  return jsonb_build_object('ok', true, 'mode', case when app.fin_today() <= x."validUntil" then 'original' else 'copy' end,
    'issuedOn', x."issuedOn", 'validUntil', x."validUntil", 'version', x.version, 'prior', v_prior, 'replaced', v_repl,
    'at', app.fin_now(), 'byName', app.kassa_names(array[app.uid()]) ->> app.uid());
end $$;
revoke all on function public.doc_print_info(text, text) from public, anon;
grant execute on function public.doc_print_info(text, text) to authenticated;

-- Chop etish: belgini server beradi va jurnalga yozadi. Kassa orderi va KO-4 — kassa_print_mark (cash_prints).
create or replace function public.doc_print_mark(p_kind text, p_id text) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare x jsonb; v_uid text := app.uid();
begin
  if p_kind in ('doc', 'book') then return public.kassa_print_mark(p_kind, p_id, false); end if;
  x := public.doc_print_info(p_kind, p_id);
  if not coalesce((x ->> 'ok')::boolean, false) then
    raise exception 'Hujjat topilmadi yoki hali tayyor emas (qoralama)' using errcode = '22023', hint = 'doc:not_issued';
  end if;
  insert into public.doc_prints (kind, "docId", version, mode, "issuedOn", "validUntil", "byUid", "byName", at)
  values (p_kind, p_id, (x ->> 'version')::int, x ->> 'mode', (x ->> 'issuedOn')::date, (x ->> 'validUntil')::date, v_uid, x ->> 'byName', app.fin_now());
  return x || jsonb_build_object('by', v_uid);
end $$;
revoke all on function public.doc_print_mark(text, text) from public, anon;
grant execute on function public.doc_print_mark(text, text) to authenticated;

-- «Hujjatlar» reyestri: davrdagi (chiqarilgan kuni bo'yicha) barcha hujjatlar — chaqiruvchi ko'ra oladigan turlari.
--   p: {from, to (YYYY-MM-DD; sukut — oxirgi 31 kun), kind, q (raqam, ism, izoh), limit (≤ 500)}
create or replace function public.doc_register(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_to date; v_from date; v_kind text := nullif(btrim(coalesce(p ->> 'kind', '')), ''); v_q text := translate(lower(btrim(coalesce(p ->> 'q', ''))), '’‘ʻʼ`', '''''''''''');
        v_lim int; v_rows jsonb; v_n int; v_kinds text[];
begin
  select array_agg(k) into v_kinds from unnest(array['doc','book','count','fix','payroll','salary','advance','expense','expdoc','cert']) k
   where app.doc_can(k) and (v_kind is null or k = v_kind or (v_kind = 'expense' and k = 'expdoc'));
  if not exists (select 1 from unnest(array['doc','payroll']) k where app.doc_can(k)) then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  v_to := coalesce(app.doc_day(p ->> 'to'), app.fin_today()); v_from := coalesce(app.doc_day(p ->> 'from'), v_to - 30);
  if v_from > v_to or v_to - v_from > 400 then raise exception 'Davr noto''g''ri (ko''pi bilan 400 kun)' using errcode = '22023'; end if;
  v_lim := least(greatest(coalesce(nullif(regexp_replace(coalesce(p ->> 'limit', ''), '\D', '', 'g'), '')::int, 200), 1), 500);
  with src as (
    select 'doc'::text kind, c.id, c.form as sub, c.op, coalesce(c.series, '') as series, c.no::text as no, c."partyName" as who, c.amount, c.status, c.desk, c."businessDay" as day,
           (coalesce(c."postedAt", c."createdAt") at time zone 'Asia/Tashkent')::date as d, coalesce(c."postedAt", c."createdAt") as at, coalesce(c.basis, '') as note
      from public.cash_docs c where 'doc' = any (v_kinds) and c.no is not null
    union all select 'book', b.id, null, null, '', case when b."sheetFrom" is null then null when b."sheetTo" > b."sheetFrom" then b."sheetFrom" || '–' || b."sheetTo" else b."sheetFrom"::text end,
           b."cashierName", b.closing, b.status, b.desk, b.day, coalesce((b."closedAt" at time zone 'Asia/Tashkent')::date, b.day), b."closedAt", ''
      from public.cash_days b where 'book' = any (v_kinds) and b.status <> 'open'
    union all select 'count', n.id, n.kind, null, '', null, coalesce(n.names ->> n."byUid", ''), n.counted, null, n.desk, n.day, (n.at at time zone 'Asia/Tashkent')::date, n.at, coalesce(n.note, '')
      from public.cash_counts n where 'count' = any (v_kinds)
    union all select 'fix', f.id, null, null, '', 'QT-' || f.no, coalesce(f."requestedByName", ''), null, f.status, f.desk, f."actDay", (f."decidedAt" at time zone 'Asia/Tashkent')::date, f."decidedAt", coalesce(f.reason, '')
      from public.cash_doc_fixes f where 'fix' = any (v_kinds) and f.status = 'approved'
    union all select 'payroll', r.id, null, null, '', r.id, '', (r.totals ->> 'payable')::numeric, r.status, null, null, (r."submittedAt" at time zone 'Asia/Tashkent')::date, r."submittedAt", ''
      from public.payroll_runs r where 'payroll' = any (v_kinds) and r.status in ('submitted', 'fin_ok', 'approved') and r."submittedAt" is not null
    union all select 'salary', s.id, s.method, null, '', null, s."teacherName", s.paid, null, null, app.doc_day(s.date), coalesce((s."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(s.date)), s."createdAt", coalesce(s.month, '')
      from public.salary_payments s where 'salary' = any (v_kinds) and s."cashDocId" is null
    union all select 'advance', a.id, a.method, null, '', null, a."teacherName", a.amount, null, null, app.doc_day(a.date), coalesce((a."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(a.date)), a."createdAt", coalesce(a.note, '')
      from public.staff_advances a where 'advance' = any (v_kinds) and a."cashDocId" is null
    union all select 'expense', e.id, e.method, null, '', null, coalesce(e.category, ''), e.amount, null, null, app.doc_day(e.date), coalesce((e."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(e.date)), e."createdAt", coalesce(e.note, '')
      from public.expenses e where 'expense' = any (v_kinds) and e."cashDocId" is null and e."expDocId" is null
    union all select 'expdoc', x.id, x.method, null, '', nullif(x."docNo", ''), coalesce(x."partyName", ''), x.amount, x.status, null, app.doc_day(x.date::text), coalesce((x."createdAt" at time zone 'Asia/Tashkent')::date, app.doc_day(x.date::text)), x."createdAt", coalesce(x.note, '')
      from public.fin_exp_docs x where 'expdoc' = any (v_kinds)
    union all select 'cert', k.id, k.kind, null, '', k.no, coalesce(case when k.kind = 'parent' then k.data #>> '{student,name}' else k.data #>> '{party,name}' end, ''), k.total, k.status, null, null, (k."issuedAt" at time zone 'Asia/Tashkent')::date, k."issuedAt", ''
      from public.fin_certs k where 'cert' = any (v_kinds) and k.status = 'active'),
  -- qidiruvda raqam qog'ozdagidek yoziladi: K-7, Ch-12, D-3, O'H-1, A-2 (fin-print.js dagi seriyalar bilan bir xil)
  hit as (select src.* from src left join lateral (select case src.series when 'KO1' then 'k' when 'KO2' then 'ch' when 'ACT' then 'd' when 'OFS' then 'o''h' when 'ADV' then 'a' end as x) pre on true
           where d between v_from and v_to
             and (v_q = '' or translate(lower(concat_ws(' ', no, coalesce(pre.x, series) || '-' || no, who, note, id)), '’‘ʻʼ`', '''''''''''') like '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%')),
  top as (select * from hit order by d desc, at desc nulls last, id limit v_lim)
  select (select count(*) from hit), coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', t.kind, 'id', t.id, 'sub', t.sub, 'op', t.op, 'series', nullif(t.series, ''),
           'no', t.no, 'who', nullif(t.who, ''), 'amount', t.amount, 'status', t.status, 'desk', t.desk, 'day', t.day, 'note', nullif(left(t.note, 140), ''),
           'issuedOn', t.d, 'validUntil', w.u, 'mode', case when app.fin_today() <= w.u then 'original' else 'copy' end,
           'prints', case when t.kind = 'doc' then (select count(*) from public.cash_prints z where z.kind = 'doc' and z."docId" = t.id)
                          when t.kind = 'book' then (select count(*) from public.cash_prints z where z.kind = 'book' and z."dayId" = t.id)
                          else (select count(*) from public.doc_prints z where z.kind = t.kind and z."docId" = t.id) end)) order by t.d desc, t.at desc nulls last, t.id)
      from top t cross join lateral (select case when t.kind = 'payroll' then app.doc_until_work(t.d) else app.doc_until(t.d) end as u) w), '[]'::jsonb)
    into v_n, v_rows;
  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'total', v_n, 'rows', v_rows, 'kinds', to_jsonb(v_kinds), 'today', app.fin_today());
end $$;
revoke all on function public.doc_register(jsonb) from public, anon;
grant execute on function public.doc_register(jsonb) to authenticated;

notify pgrst, 'reload schema';
