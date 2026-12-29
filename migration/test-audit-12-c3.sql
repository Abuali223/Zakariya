-- =====================================================================
-- test-audit-12-c3.sql — qayta audit 2026-12-17, C3 klasteri (bosh kitob yadrosi) sinovi:
--   (A) R6-1: kech tuzatishdan keyin oy qayta ochilsa manba o'sha oyda IKKI marta sanalmaydi (faktura; bank qatori) va qayta ochilgan
--       oyning buxgalter tasdiqlari bekor qilinadi (qayta qulflashdan oldin yangidan tasdiqlanadi);
--   (B) R6-3: MC-1 «sync» bandi oydan CHIQISHI kerak bo'lgan yozuvni ham ko'radi (oy noto'g'ri daromad bilan yopilmaydi);
--   (C) R6-2: yanvar kunlari yopilgach ham boshlang'ich qoldiq tasdiqlanadi va o'z sanasida storno qilinadi (yanvar ikki marta emas);
--       yanvar bosh kitobda qulflangan bo'lsa — bekor qilish rad, tayyorlik sababi period_locked;
--   (D) R6-5: 1C eksporti va hisob tahlili — to'g'ri korrespondensiya (Dt X / Kt X yo'q; faktura, MC-6, MC-9 juftlari), bir xil qoida;
--   (E) R6-6 / R4-2: boshlanishdan oldingi aniqlanmagan to'lov keyin biriktirildi (PR-13), avans ko'chirish (PR-19), bemor kuni krediti
--       (PR-04) — bosh kitobda bor, o'quvchi solishtiruvi farqsiz; surat kechikib olinsa ular boshlang'ich qoldiqda ayiriladi (ikki marta emas);
--   (F) R4-1: Click aniq to'lovining ortig'i boshqa fakturaga o'tsa (credit_sweep) — bosh kitobda bir marta; to'langan faktura narxi
--       tushganda ortiqcha avansga (Kt 6310) — 4010 / 6310 bo'linishi to'g'ri;
--   (G) R4-3: qo'lda jurnal / qayta tasnif o'quvchini studentId bo'yicha ham qabul qiladi va studentId bilan yozadi; ismlar ikkala kalit bo'yicha.
--   Repro manbalari: audit3/r6 (s1, s1b, s2, s3, s4, s6, s6b), audit3/r4 (s1, s1b, s2, s3c, s6, s10).
--   Migratsiya EMAS. FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-audit-12-c3.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK; har bo'lim — o'z savepoint'ida. Ma'lumot to'qima. Natija: PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.invoices) or exists (select 1 from public.gl_entries) or exists (select 1 from public.payments) then
    raise exception 'test-audit-12-c3.sql: baza bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  if p_uid is null then execute 'set local role anon'; else execute 'set local role authenticated'; end if;
  begin
    execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
-- server (service_role) nomidan — to'lov serveri kabi; rol almashtirilmaydi
create or replace function zz.svc(p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  begin
    execute p_q into r;
  exception when others then
    get stacked diagnostics v_hint = pg_exception_hint;
    r := 'ERR ' || sqlstate || ' [' || coalesce(v_hint, '') || '] ' || sqlerrm;
  end;
  perform set_config('request.jwt.claims', '', true);
  return coalesce(r, '<null>');
end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, coalesce(p_got, '<NULL>'), p_pat, coalesce(p_got ~ p_pat, false)); end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- yozuv qisqachasi: tur kun | qator;qator … (qator: hisob D/K summa statiya {tahlil})
create or replace function zz.ent(p_id text) returns text language sql as $$
  select coalesce((select e.kind || ' ' || e.day || ' | ' || string_agg(
            l.account || case when l.debit <> 0 then 'D' || trim_scale(l.debit) else 'K' || trim_scale(l.credit) end
            || coalesce(':' || l."articleId", '')
            || coalesce('{' || (select string_agg(k || '=' || (l.analytics ->> k), ',' order by k) from jsonb_object_keys(l.analytics) k) || '}', ''),
            ';' order by l."lineNo")
     from public.gl_entries e join public.gl_lines l on l."entryId" = e.id where e.id = p_id group by e.id), '-') $$;
-- manba kaliti bo'yicha amaldagi (oxirgi versiya) yozuv qisqachasi — qidiruv funksiya ichida (chaqiruvchi so'rovdagi zz.sync() yozganini ko'radi)
create or replace function zz.entk(p_type text, p_kind text, p_id text default null) returns text language sql as $$
  select zz.ent((select e.id from public.gl_entries e where e."sourceType" = p_type and e."sourceKind" = p_kind and (p_id is null or e."sourceId" = p_id)
                  order by e."sourceVer" desc, e."createdAt" desc limit 1)) $$;
create or replace function zz.raw(p_q text) returns text language plpgsql as $$
declare r text;
begin
  set local session_replication_role = replica;
  execute p_q into r;
  set local session_replication_role = origin;
  return coalesce(r, '<null>');
end $$;
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text; begin execute p_q into r; return coalesce(r, '<null>'); end $$;
create or replace function zz.h(p text) returns text language sql as $$ select md5(p) || md5(p || 'x') $$;
-- sverka: yozildi/storno/o'zgarmagan/kechikkan/xato
create or replace function zz.sync() returns text language plpgsql as $$
declare v jsonb;
begin
  v := app.fin_gl_sync('test', 'U_ACC', false);
  return (v ->> 'posted') || '/' || (v ->> 'reversed') || '/' || (v ->> 'unchanged') || '/' || (v ->> 'late') || '/' || (v ->> 'failed');
end $$;
-- hisob qoldiqlari (kun oxirida): hisob=summa
create or replace function zz.bal(p_to date, p_re text) returns text language sql as $$
  select coalesce(string_agg(account || '=' || trim_scale(b), ' ' order by account), '-')
    from (select l.account, sum(l.debit - l.credit) as b from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where e.day <= p_to and l.account ~ p_re group by 1 having sum(l.debit - l.credit) <> 0) x $$;
-- oy ichidagi aylanma: hisob=Dt/Kt
create or replace function zz.turn(p_from date, p_to date, p_re text) returns text language sql as $$
  select coalesce(string_agg(account || '=' || trim_scale(d) || '/' || trim_scale(c), ' ' order by account), '-')
    from (select l.account, sum(l.debit) d, sum(l.credit) c from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
           where e.day between p_from and p_to and l.account ~ p_re group by 1) x $$;
-- manba yozuvlari: tur@kun:vN:hodisa:summa ; …
create or replace function zz.srcents(p_type text, p_id text) returns text language sql as $$
  select coalesce(string_agg(e.kind || '@' || e.day || ':v' || e."sourceVer" || ':' || e."sourceKind" || ':' || trim_scale(e.amount), ' ; ' order by e."createdAt", e.no), '-')
    from public.gl_entries e where e."sourceType" = p_type and e."sourceId" = p_id $$;
-- o'quvchi bo'yicha 4010 / 6310 qoldig'i (barcha yozuvlar)
create or replace function zz.sb(p_s text) returns text language sql as $$
  select trim_scale(coalesce(sum(l.debit - l.credit) filter (where l.account = '4010'), 0)) || '/'
         || trim_scale(coalesce(sum(l.debit - l.credit) filter (where l.account = '6310'), 0))
    from public.gl_lines l where l.analytics ->> 'S' = p_s and l.account in ('4010', '6310') $$;
-- o'quvchi solishtiruvi (F4.10): farqli kalitlar va MC-1 darajasi
create or replace function zz.recon(p_m text) returns text language sql as $$
  select coalesce((select string_agg((x ->> 'key') || ' diff=' || (x ->> 'diff'), '; ' order by x ->> 'key')
                     from jsonb_array_elements(zz.js(zz.as('U_ACC', format('select public.fin_gl_recon(%L)::text', jsonb_build_object('month', p_m)))) #> '{sections,st,rows}') x), 'farqsiz')
         || ' | mc1=' || (app.fin_gl_recon_mc1(p_m) ->> 'level') $$;
-- sinov bazasida now() (tranzaksiya boshi) — sinov soatiga (jonli bazadagi kabi now() = app.fin_now()): credit_ledger.at, taqsimot va
--   posbon "createdAt" kabi ustunlar sverka kuniga ta'sir qiladi (r4/h.sql dagi usul)
create or replace function zz.restamp() returns trigger language plpgsql as $$
declare j jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end; k text; t timestamptz := now(); f timestamptz := app.fin_now(); ch boolean := false;
begin
  if f = t then return new; end if;
  for k in select a.attname from pg_attribute a where a.attrelid = tg_relid and a.atttypid = 'timestamptz'::regtype and a.attnum > 0 and not a.attisdropped loop
    if (j ->> k) is not null and (j ->> k)::timestamptz = t and (o is null or (o ->> k) is distinct from (j ->> k)) then j := jsonb_set(j, array[k], to_jsonb(f)); ch := true; end if;
  end loop;
  if ch then new := jsonb_populate_record(new, j); end if;
  return new;
end $$;
create or replace function zz.restamp_on() returns int language plpgsql as $$
declare r record; n int := 0;
begin
  for r in select distinct c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace join pg_attribute a on a.attrelid = c.oid
            where s.nspname = 'public' and c.relkind = 'r' and a.atttypid = 'timestamptz'::regtype and a.attnum > 0 and not a.attisdropped
              and c.relname not like 'gl\_%' loop
    execute format('create trigger aaa_zz_restamp before insert or update on public.%I for each row execute function zz.restamp()', r.relname);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------- Urug' (hamma bo'limlarga) ----------
set local session_replication_role = replica;
insert into public.users (id, email, name, role, status, "extraRoles") values
  ('U_DIR','d@x','Sinov Direktor','director','active','[]'), ('U_ACC','a@x','Sinov Buxgalter','accountant','active','[]'),
  ('U_FM','f@x','Sinov Moliya','finance_mgr','active','[]'), ('U_KAS','k@x','Sinov Kassir','kassir','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email, name = excluded.name;
set local session_replication_role = origin;

-- =====================================================================
-- (A1) R6-1: faktura — yanvar qulflangach tuzatildi (fevralda teskari yozuv + v2), keyin yanvar qayta ochildi
-- =====================================================================
savepoint a1;
-- tayyorlik o'chirildi: bu bo'lim faqat sverka versiyalashini sinaydi (r6/s1)
create or replace function app.fin_gl_close_ready(p_m text) returns jsonb language sql as $$ select '{"ready": true, "reasons": []}'::jsonb $$;
set local session_replication_role = replica;
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('i1', 'st1', 'Sinov Bir', '2027-01', 1000000, 0, 'pending', '2027-01-01', 1000000, '{}', 0, '2027-01-01 08:00+05');
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
select null from (select zz.sync()) x;
select zz.clock('2027-02-03 10:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_period_lock('2027-01-31', 'Yanvar yopildi')::text$x$),
                         zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true, 'Yanvar')::text$x$),
                         zz.as('U_DIR', $x$select public.fin_period_lock('2026-12-31', 'Yanvar fakturasi tuzatiladi')::text$x$)) x;
select null from (select zz.raw($x$update public.invoices set amount = 900000, discount = 100000, "discountParts" = '{"siblings":100000}' where id = 'i1' returning id$x$)) x;
select zz.chk('A1.1 qulflangan yanvar: fevralda teskari yozuv va v2 (asl tartib saqlangan)',
  zz.sync() || ' | ' || zz.srcents('invoice', 'i1'),
  '^1/1/0/1/0 \| auto@2027-01-01:v1:accr:1000000 ; reverse@2027-02-03:v1:accr_x:1000000 ; auto@2027-02-03:v2:accr:1100000$');
select null from (select zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', false, 'Kechikkan tuzatish yanvarga')::text$x$)) x;
select zz.chk('A1.2 yanvar qayta ochilgach sverka v2 ni yanvarga QAYTARMAYDI (0 o''zgarish; avval storno + v3 01.01 — yanvar 2x)',
  zz.sync() || ' | ' || zz.srcents('invoice', 'i1'),
  '^0/0/1/0/0 \| auto@2027-01-01:v1:accr:1000000 ; reverse@2027-02-03:v1:accr_x:1000000 ; auto@2027-02-03:v2:accr:1100000$');
select zz.chk('A1.3 yanvar daromadi bir marta (1 000 000), 4010 = 1 000 000; tuzatish fevralda; MC-1 «sync» — kutilayotgan yo''q',
  zz.turn('2027-01-01', '2027-01-31', '^90') || ' | ' || zz.bal('2027-01-31', '^4010$') || ' | ' || zz.turn('2027-02-01', '2027-02-28', '^90')
  || ' | ' || (app.fin_gl_close_sync_pending('2027-01-31') ->> 'pending') || ' | ' || zz.sync(),
  '^9030=0/1000000 \| 4010=1000000 \| 9030=1000000/1000000 9050=100000/0 \| 0 \| 0/0/1/0/0$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint a1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (A2) R6-1: bank qatori — yanvar yopilib qulflangach qayta tasniflandi; yanvar qayta ochildi (kechikkan qo'lda yozuv uchun)
-- =====================================================================
savepoint a2;
set local session_replication_role = replica;
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt") values
  ('cp1', 'supplier', 'Sinov Ta''minotchi', '000000101', true, '2026-12-01 09:00+05');
insert into public.fin_bank_accounts (id, account, mfo, "bankName", name, "startDate", active, kind, holder) values
  ('ba1', '20208000000000000001', '00001', 'Sinov bank', 'Asosiy hisob', '2027-01-01', true, 'bank', null);
insert into public.fin_bank_imports (id, "accountId", "periodFrom", "periodTo", "linesTotal", "linesNew", "linesDup", "linesEarly", "balanceCheck", "chainCheck") values
  ('imp1', 'ba1', '2027-01-01', '2027-01-31', 1, 1, 0, 0, 'none', 'none');
insert into public.fin_bank_lines (id, "accountId", "importId", day, dir, amount, "docNo", "partyName", "partyAccount", "counterpartyId", hash, state,
                                   "articleId", "linkSrc", "linkId", "decidedAt") values
  ('bl1', 'ba1', 'imp1', '2027-01-20', 'out', 500000, '07', 'Sinov Ta''minotchi', '', 'cp1', zz.h('bl1'), 'done', 'EX-32', null, null, '2027-01-21 09:00+05');
update public.fin_channels set active = false;
set local session_replication_role = origin;
select zz.clock('2027-01-25 10:00+05');
select null from (select zz.sync()) x;
select zz.clock('2027-02-03 10:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_period_lock('2027-01-31', 'Yanvar yopildi')::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_close_run('{"period":"2027-01"}'::jsonb)::text$x$)) x;
select null from (select zz.as('U_ACC', format('select public.fin_gl_close_confirm(%L)::text', jsonb_build_object('period', '2027-01', 'step', s, 'note', 'Tekshirildi')))
                    from unnest(array['mc01','mc03','mc04','mc05','mc12']) s) x;
select zz.chk('A2.1 yanvar yopildi va qulflandi (5 tasdiq)',
  zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true, 'Yanvar') ->> 'status'$x$)
  || ' ' || zz.q($x$select (select count(*) from jsonb_object_keys(confirms))::text from public.gl_month_closes where id = '2027-01'$x$),
  '^locked 5$');
select zz.clock('2027-02-10 10:00+05');
-- Kun qulfi (pul jadvallari 31.01 gacha) ostidagi qator qayta tasniflanmaydi (fin_bank_line_set: yopilgan davr qulfi — audit 2026-12-17,
--   R6-1 ning bank qismi, C4). Tuzatish uchun Direktor kun qulfini orqaga suradi — bosh kitobning yanvar oyi esa QULFLANGANICHA qoladi:
--   sverka farqni fevralda (teskari yozuv + v2) yozadi; yanvar keyin qayta ochilsa — v2 yanvarga qaytmasligi kerak (A2.4).
select zz.chk('A2.2a kun qulfi ostidagi bank qatorini qayta tasniflash — rad (fin:locked)',
  zz.as('U_ACC', $x$select public.fin_bank_line_set('{"id":"bl1","articleId":"EX-10"}'::jsonb)::text$x$),
  '^ERR 42501 \[fin:locked\]');
select null from (select zz.as('U_DIR', $x$select public.fin_period_lock('2026-12-31', 'Yanvar bank qatori tasnifini tuzatish')::text$x$)) x;
select null from (select zz.as('U_ACC', $x$select public.fin_bank_line_set('{"id":"bl1","articleId":"EX-10"}'::jsonb)::text$x$)) x;
select zz.chk('A2.2 qayta tasnif (kun qulfi ochilgach, bosh kitob yanvari qulflangan): fevralda teskari yozuv va v2',
  zz.sync() || ' | ' || zz.srcents('bank_line', 'bl1'),
  '^1/1/0/1/0 \| auto@2027-01-20:v1:post:500000 ; reverse@2027-02-10:v1:post_x:500000 ; auto@2027-02-10:v2:post:500000$');
select zz.clock('2027-02-20 10:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_period_lock('2026-12-31', 'Yanvarga kechikkan hujjat')::text$x$)) x;
select zz.chk('A2.3 yanvar qayta ochildi — buxgalter tasdiqlari bekor (qayta tasdiqlanadi)',
  zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', false, 'Yanvarga kechikkan hujjat') ->> 'status'$x$)
  || ' ' || zz.q($x$select confirms::text from public.gl_month_closes where id = '2027-01'$x$),
  '^open \{\}$');
select null from (select zz.as('U_ACC', $x$select public.fin_gl_manual_post('{"day":"2027-01-25","reason":"Unutilgan yanvar ijara hisobi (dalolatnoma 5)","reqId":"req0000001","lines":[{"account":"2010","debit":100000,"articleId":"EX-10"},{"account":"6910","credit":100000,"analytics":{"C":"cp1"}}]}'::jsonb)::text$x$)) x;
select zz.chk('A2.4 tungi sverka v2 ni yanvarga qaytarmaydi; yanvar 5110 = ko''chirma (−500 000), xarajat bir marta',
  zz.sync() || ' | ' || zz.srcents('bank_line', 'bl1') || ' | ' || zz.turn('2027-01-01', '2027-01-31', '^(2010|5110)$') || ' | ' || zz.bal('2027-01-31', '^5110$'),
  '^0/0/1/0/0 \| auto@2027-01-20:v1:post:500000 ; reverse@2027-02-10:v1:post_x:500000 ; auto@2027-02-10:v2:post:500000 \| 2010=100000/0 5110=0/500000 \| 5110=-500000$');
select null from (select zz.as('U_DIR', $x$select public.fin_period_lock('2027-01-31', 'Yanvar qayta yopildi')::text$x$)) x;
select zz.chk('A2.5 qayta yopish: natija −600 000; eski tasdiqlar bilan qayta qulflash — rad',
  coalesce(zz.js(zz.as('U_ACC', $x$select public.fin_gl_close_run('{"period":"2027-01"}'::jsonb)::text$x$)) ->> 'result', 'ERR')
  || ' | ' || zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true, 'Yanvar qayta yopildi')::text$x$),
  '^-600000 \| ERR 22023 \[fin:gl_close_not_ready\].*confirm:mc01.*$');
select null from (select zz.as('U_ACC', format('select public.fin_gl_close_confirm(%L)::text', jsonb_build_object('period', '2027-01', 'step', s, 'note', 'Qayta tekshirildi')))
                    from unnest(array['mc01','mc03','mc04','mc05','mc12']) s) x;
select zz.chk('A2.6 qayta tasdiqlangach qulflanadi; qulflangan yanvar: 5110 = −500 000, 2-shakl 270 = −600 000',
  zz.as('U_DIR', $x$select public.fin_gl_period_lock('2027-01', true, 'Yanvar qayta yopildi') ->> 'status'$x$) || ' | ' || zz.bal('2027-01-31', '^5110$') || ' | '
  || (select x ->> 'value' from jsonb_array_elements(zz.js(zz.as('U_ACC', $x$select public.fin_gl_forms('{"period":"2027-01"}')::text$x$)) -> 'form2') x where x ->> 'code' = '270'),
  '^locked \| 5110=-500000 \| -600000$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint a2;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (B) R6-3: MC-1 «sync» — oydan chiqishi kerak bo'lgan yozuv (faktura oyi fevralga tuzatildi)
-- =====================================================================
savepoint b;
set local session_replication_role = replica;
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('i1', 'st1', 'Sinov Bir', '2027-01', 1000000, 0, 'pending', '2027-01-01', 1000000, '{}', 0, '2027-01-01 08:00+05'),
  ('i2', 'st2', 'Sinov Ikki', '2027-01', 800000, 0, 'pending', '2027-01-01', 800000, '{}', 0, '2027-01-01 08:00+05');
update public.fin_channels set active = false;
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
select null from (select zz.sync()) x;
select zz.clock('2027-02-02 09:00+05');
select null from (select zz.raw($x$update public.invoices set month = '2027-02', "billedFrom" = '2027-02-01' where id = 'i1' returning id$x$)) x;
select zz.chk('B1 MC-1 «sync» (yanvar): oydan chiqadigan faktura — xato, n=1 (avval ok, n=0)',
  (select (i ->> 'level') || ' n=' || (i ->> 'n') || ' ' || (i #>> '{items,0,id}') || ':' || (i #>> '{items,0,action}')
     from jsonb_array_elements(zz.js(zz.as('U_ACC', $x$select public.fin_gl_close_state('2027-01')::text$x$)) -> 'mc1') i where i ->> 'code' = 'sync'),
  '^error n=1 i1:change$');
select zz.chk('B2 yopish sverkagacha rad (MC-1 xato)',
  zz.as('U_ACC', $x$select public.fin_gl_close_run('{"period":"2027-01"}'::jsonb)::text$x$), '^ERR 22023 \[fin:gl_close_not_ready\]');
select zz.chk('B3 sverkadan keyin: «sync» ok; yanvar daromadi faqat i2 (800 000)',
  zz.sync() || ' | ' || (select (i ->> 'level') || ' n=' || (i ->> 'n')
     from jsonb_array_elements(zz.js(zz.as('U_ACC', $x$select public.fin_gl_close_state('2027-01')::text$x$)) -> 'mc1') i where i ->> 'code' = 'sync')
  || ' | ' || zz.bal('2027-01-31', '^9030$'),
  '^1/1/1/0/0 \| ok n=0 \| 9030=-800000$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint b;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (C) R6-2: boshlang'ich qoldiq va yanvar kun qulfi
-- =====================================================================
savepoint c;
set local session_replication_role = replica;
update public.cash_desks set "openingAmount" = 1000000, "startDay" = '2026-12-01' where id = 'main';
set local session_replication_role = origin;
select zz.clock('2027-01-04 09:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true}')::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}')::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_opening_set('{"id":"gop_1","rev":1,"lines":[{"account":"8720","credit":1000000,"note":"Jamg''arilgan foyda"}],"controls":[{"account":"5010","debit":1000000},{"account":"8720","credit":1000000}]}')::text$x$)) x;
savepoint c_a;
select zz.clock('2027-02-03 09:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_period_lock('2027-01-31', 'Yanvar kunlari yopildi')::text$x$)) x;
select zz.chk('C1 yanvar kunlari yopilgach ham tasdiqlanadi (01.01 sanasi bilan; avval fin:gl_locked)',
  coalesce(zz.js(zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":2}')::text$x$)) ->> 'ok',
           zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":2}')::text$x$))
  || ' ' || zz.q($x$select coalesce(string_agg(distinct kind || '@' || day, ','), '-') from public.gl_entries$x$),
  '^true opening@2027-01-01$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint c_a;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');
select null from (select zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":2}')::text$x$)) x;
select zz.clock('2027-02-03 09:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_period_lock('2027-01-31', 'Yanvar kunlari yopildi')::text$x$)) x;
select zz.clock('2027-02-10 09:00+05');
select zz.chk('C2 bekor qilish (yanvar kunlari yopilgan, oy ochiq) — o''z sanasida storno (avval bugungi teskari yozuv)',
  coalesce(zz.js(zz.as('U_DIR', $x$select public.fin_gl_opening_void('{"id":"gop_1","reason":"Nazorat jami xato kiritilgan"}')::text$x$)) ->> 'ok', 'ERR')
  || ' ' || zz.q($x$select string_agg(kind || '@' || day, ',' order by kind, day) from public.gl_entries where kind in ('storno', 'reverse')$x$),
  '^true storno@2027-01-01,storno@2027-01-01$');
select null from (select zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}')::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_opening_set('{"id":"gop_2","rev":1,"lines":[{"account":"8720","credit":1000000,"note":"Jamg''arilgan foyda"}],"controls":[{"account":"5010","debit":1000000},{"account":"8720","credit":1000000}]}')::text$x$)) x;
select zz.chk('C3 yangi boshlang''ich qoldiq tasdiqlanadi; yanvar oxiri = fevral boshi (5010 bir marta), 5010 = KO-4',
  coalesce(zz.js(zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_2","rev":2}')::text$x$)) ->> 'ok', 'ERR')
  || ' | ' || zz.bal('2027-01-31', '^(5010|8720)$')
  || ' | ' || coalesce((select (r ->> 'cDt') from jsonb_array_elements(zz.js(zz.as('U_ACC', $x$select public.fin_gl_osv('{"from":"2027-01-01","to":"2027-01-31"}')::text$x$)) -> 'rows') r where r ->> 'account' = '5010'), '-')
  || '=' || coalesce((select (r ->> 'oDt') from jsonb_array_elements(zz.js(zz.as('U_ACC', $x$select public.fin_gl_osv('{"from":"2027-02-01","to":"2027-02-28"}')::text$x$)) -> 'rows') r where r ->> 'account' = '5010'), '-')
  || ' | ' || (select (s #>> '{cash,diff}') from (select zz.js(zz.as('U_ACC', $x$select public.fin_gl_recon('{"month":"2027-02"}')::text$x$)) -> 'sections' s) x),
  '^true \| 5010=1000000 8720=-1000000 \| 1000000=1000000 \| 0$');
-- yanvar bosh kitobda qulflangan (oy yopish shu bo'limda emas — to'g'ridan-to'g'ri)
select null from (select zz.raw($x$insert into public.gl_periods (id, status, "lockedAt") values ('2027-01', 'locked', now()) on conflict (id) do update set status = 'locked', "lockedAt" = now() returning id$x$)) x;
select zz.chk('C4 yanvar qulflangan: bekor qilish rad (fin:gl_period_locked; avval bugungi teskari yozuv), tayyorlikda period_locked',
  zz.as('U_DIR', $x$select public.fin_gl_opening_void('{"id":"gop_2","reason":"Yana xato topildi"}')::text$x$)
  || ' | ' || (select string_agg(x, ',' order by x) from jsonb_array_elements_text(zz.js(zz.as('U_DIR', $x$select public.fin_gl_opening_state()::text$x$)) #> '{opening,check,reasons}') x)
  || ' | ' || zz.q($x$select count(*)::text from public.gl_entries where kind = 'reverse'$x$),
  '^ERR 42501 \[fin:gl_period_locked\].* \| period_locked \| 0$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint c;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (D) R6-5: 1C eksporti va hisob tahlili — korrespondensiya
-- =====================================================================
savepoint d;
set local session_replication_role = replica;
insert into public.students (id, name) values ('st1', 'Sinov Bir'), ('st2', 'Sinov Ikki');
insert into public.fin_counterparties (id, kind, name, stir, active, "createdAt") values
  ('c1', 'supplier', 'Sinov Ta''minotchi', '000000101', true, '2026-12-01 09:00+05'),
  ('c2', 'supplier', 'Sinov Ijara', '000000102', true, '2026-12-01 09:00+05');
-- yanvar fakturasi: aka-uka chegirmasi, bir qismi dekabrda oldindan to'langan (Click, taqsimot 6310)
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('i1', 'st1', 'Sinov Bir', '2027-01', 900000, 300000, 'partial', '2027-01-01', 1000000, '{"siblings":100000}', 100000, '2026-12-20 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p0', 'st1', 'i1', 'click', 300000, 'applied', 'Sinov', '2026-12-28 10:00+05', null, '2026-12-28 10:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('a0', 'p0', null, 'st1', 'i1', '2027-01', 300000, 0, '6310', 'click', 'exact');
set local session_replication_role = origin;
select zz.clock('2027-01-20 10:00+05');
select null from (select zz.sync()) x;
select null from (select zz.as('U_ACC', $x$select public.fin_gl_manual_post('{"day":"2027-01-16","reason":"Ijara hisobi yanvar (dalolatnoma 1)","reqId":"req0000001","lines":[{"account":"2010","debit":200000,"articleId":"EX-10"},{"account":"6010","credit":200000,"analytics":{"C":"c1"}}]}'::jsonb)::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_manual_post('{"day":"2027-01-17","reason":"Yetkazib beruvchiga avans hisobga olindi","reqId":"req0000002","lines":[{"account":"6010","debit":50000,"analytics":{"C":"c2"}},{"account":"4330","credit":50000,"analytics":{"C":"c2"}}]}'::jsonb)::text$x$),
                         -- o'quvchi 4010 kredit qoldig'i (MC-6 da 6310 ga) — moliya auditi «Qo'llash» kabi
                         zz.as('U_ACC', $x$select public.fin_gl_manual_post('{"day":"2027-01-18","reason":"Aniqlanmagan tushum o''quvchiga qo''llandi (PR-21)","reqId":"req0000003","lines":[{"account":"6390","debit":200000},{"account":"4010","credit":200000,"analytics":{"S":"st2"}}]}'::jsonb)::text$x$)) x;
select zz.clock('2027-02-03 10:00+05');
select null from (select app.fin_gl_close_diff('2027-01', true, 'U_ACC')) x;
create temp table zz_ex on commit drop as select zz.js(zz.as('U_ACC', $x$select public.fin_gl_export('{"month":"2027-01"}')::text$x$)) j;
select zz.chk('D1 eksport: OSV ga yig''iladi, Dt X / Kt X juft yo''q (avval 4010/4010, 9030/9030, 9910/9910, 8710/8710)',
  (select (j #>> '{check,ok}') from zz_ex) || ' | '
  || coalesce((select string_agg((r ->> 'd') || '/' || (r ->> 'k') || '/' || (r ->> 'amount'), '; ') from zz_ex, jsonb_array_elements(j -> 'postings') r where r ->> 'd' = r ->> 'k'), '-'),
  '^true \| -$');
select zz.chk('D2 faktura yozuvi: 4010/9030 yalpi, 9050/4010 chegirma, 6310/4010 oldindan to''lov (avval 4010/4010, 6310/9030)',
  (select string_agg((r ->> 'd') || '/' || (r ->> 'k') || '/' || (r ->> 'amount'), '; ' order by (r ->> 'd'))
     from zz_ex, jsonb_array_elements(j -> 'postings') r where (j -> 'entries' -> (r ->> 'e') ->> 'sourceType') = 'invoice'),
  '^4010/9030/1000000; 6310/4010/300000; 9050/4010/100000$');
select zz.chk('D3 MC-6 va MC-9: o''quvchi va kontragent juftlari aralashmaydi (avval Dt 4010 / Kt 6010), statiya juftlari (avval Dt 9030 / Kt 9030)',
  (select string_agg((r ->> 'd') || coalesce((r -> 'dAn')::text, '') || '/' || (r ->> 'k') || coalesce((r -> 'kAn')::text, '') || '/' || (r ->> 'amount'), '; ' order by (r ->> 'n')::int)
     from zz_ex, jsonb_array_elements(j -> 'postings') r
    where (j -> 'entries' -> (r ->> 'e') ->> 'basis') like 'MC-6.%' and (j -> 'entries' -> (r ->> 'e') ->> 'day') = '2027-01-31') || ' | '
  || (select string_agg((r ->> 'd') || ':' || coalesce(r ->> 'dArt', '') || '/' || (r ->> 'k') || ':' || coalesce(r ->> 'kArt', '') || '/' || (r ->> 'amount'), '; ' order by (r ->> 'n')::int)
        from zz_ex, jsonb_array_elements(j -> 'postings') r where (j -> 'entries' -> (r ->> 'e') ->> 'basis') like 'MC-9.%'),
  '^4010\{"S": "st2"\}/6310\{"S": "st2"\}/200000; 4330\{"C": "c2"\}/6010\{"C": "c2"\}/50000 \| 9030:IN-01/9910:IN-01/1000000; 9910:IN-05/9030:IN-05/100000$');
select zz.chk('D4 hisob tahlili eksport bilan bir xil: 9030 Dt — 9050, 9910 (o''zi emas); 6310 Dt — 4010 (avval 9030 ga ulush)',
  (select string_agg((x ->> 'account') || '=' || trim_scale((x ->> 'amount')::numeric), ',') from jsonb_array_elements(zz.js(zz.as('U_ACC', $x$select public.fin_gl_analysis('{"account":"9030","from":"2027-01-01","to":"2027-01-31"}')::text$x$)) -> 'debit') x)
  || ' | ' || (select string_agg((x ->> 'account') || '=' || trim_scale((x ->> 'amount')::numeric), ',') from jsonb_array_elements(zz.js(zz.as('U_ACC', $x$select public.fin_gl_analysis('{"account":"6310","from":"2027-01-01","to":"2027-01-31"}')::text$x$)) -> 'debit') x)
  || ' | ' || (select string_agg(k || '=' || trim_scale(s), ',' order by k) from (select r ->> 'k' k, sum((r ->> 'amount')::numeric) s from zz_ex, jsonb_array_elements(j -> 'postings') r where r ->> 'd' = '9030' group by 1) z),
  '^9050=100000,9910=1000000 \| 4010=300000 \| 9050=100000,9910=1000000$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint d;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (E1) R6-6a: boshlanishdan oldingi aniqlanmagan tushum (boshlang'ich qoldiqda 6390) yanvarda biriktirildi
-- =====================================================================
savepoint e1;
set local session_replication_role = replica;
update public.cash_desks set "openingAmount" = 0, "startDay" = '2026-12-01' where id = 'main';
insert into public.students (id, name) values ('st1', 'Sinov Bir');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('i1', 'st1', 'Sinov Bir', '2026-12', 500000, 0, 'pending', '2026-12-01', 500000, '{}', 0, '2026-12-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('p1', null, null, 'click', 500000, 'unmatched', 'Noma''lum', '2026-12-28 10:00+05', null, '2026-12-28 10:00+05');
set local session_replication_role = origin;
select zz.clock('2027-01-04 09:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true,"note":"biriktirilmagan: 1 ta"}')::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}')::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_opening_set('{"id":"gop_1","rev":1,"controls":[{"account":"4010","debit":500000},{"account":"6390","credit":500000}]}')::text$x$),
                         zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":2}')::text$x$)) x;
-- 10.01: to'lov egasi topildi va dekabr fakturasiga biriktirildi (taqsimot shu kuni)
select zz.clock('2027-01-10 11:00+05');
select null from (select zz.raw($x$update public.payments set status = 'applied', "studentId" = 'st1', "invoiceId" = 'i1', matched = true where id = 'p1' returning id$x$),
                         zz.raw($x$insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode, "createdAt")
                                   values ('a1', 'p1', null, 'st1', 'i1', '2026-12', 500000, 0, '4010', 'click', 'exact', '2027-01-10 11:00+05') returning id$x$),
                         zz.raw($x$update public.invoices set "paidAmount" = 500000, status = 'paid' where id = 'i1' returning id$x$)) x;
select zz.chk('E1.1 biriktirilgan kuni: Dt 6390 [PAY] / Kt 4010 taqsimot bo''yicha (avval hech narsa yozilmasdi)',
  zz.sync() || ' | ' || zz.entk('payment', 'match', 'p1'),
  '^1/0/0/0/0 \| auto 2027-01-10 \| 4010K500000\{INV=i1,M=2026-12,PAY=p1,S=st1\};6390D500000\{PAY=p1\}$');
select zz.clock('2027-02-02 10:00+05');
select zz.chk('E1.2 6390 va o''quvchi 4010 yopildi; o''quvchi solishtiruvi farqsiz (avval st1 farq 500 000, MC-1 xato)',
  zz.bal('2027-01-31', '^(4010|6390)$') || ' | ' || zz.recon('2027-01') || ' | ' || zz.sync(),
  '^- \| farqsiz \| mc1=ok \| 0/0/1/0/0$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (E2) R6-6b / R4-2: avansni boshqa o'quvchiga ko'chirish (PR-19)
-- =====================================================================
savepoint e2;
select null from (select zz.restamp_on()) x;
set local session_replication_role = replica;
insert into public.students (id, "studentId", name) values ('sA', 'sA', 'Sinov A'), ('sB', 'sB', 'Sinov B');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "billedFrom", "grossAmount", "discountParts", discount, "createdAt") values
  ('iB', 'sB', 'Sinov B', '2027-01', 300000, 0, 'pending', '2027-01-01', 300000, '{}', 0, '2027-01-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('pA', 'sA', null, 'click', 400000, 'applied', 'Sinov', '2027-01-05 10:00+05', null, '2027-01-05 10:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('aA', 'pA', null, 'sA', null, null, 400000, 0, '6310', 'click', 'exact');
insert into public.student_credit (id, "studentId", credit) values ('sA', 'sA', 400000);
set local session_replication_role = origin;
select zz.clock('2027-01-10 10:00+05');
select null from (select zz.sync()) x;
-- pA to'lovi sB niki edi (adashib sA ga biriktirilgan — p_ref = to'lov ID'si, Direktor): 400 000 sB ga — 300 000 fakturasiga, 100 000 avansiga
select null from (select zz.as('U_DIR', $x$select public.reattribute_avans('sA', 'sB', 400000, 'Noto''g''ri farzand', 'pA')::text$x$)) x;
select zz.chk('E2.1 avans ko''chirmasi yozildi: Dt 6310 [sA] / Kt 6310 [sB]; sB fakturasiga qo''llangan 300 000 — Dt 6310 Kt 4010',
  zz.sync() || ' | ' || zz.entk('credit', 'reattr'),
  '^1/0/[0-9]+/0/0 \| auto 2027-01-10 \| 4010K300000\{S=sB\};6310D400000\{S=sA,T=reattr\};6310D300000\{S=sB,T=credit_applied\};6310K400000\{S=sB,T=reattr\}$');
select zz.chk('E2.2 o''quvchilar: sA 0/0, sB 4010 = 0, 6310 = −100 000 (avans); solishtiruv farqsiz (avval sA, sB farqli)',
  zz.sb('sA') || ' ' || zz.sb('sB') || ' | ' || zz.recon('2027-01'),
  '^0/0 0/-100000 \| farqsiz \| mc1=ok$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e2;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (E3) R4-2: ketgan o'quvchining bemor kunlari avansga (PR-04)
-- =====================================================================
savepoint e3;
select null from (select zz.restamp_on()) x;
set local session_replication_role = replica;
insert into public.config (id, "sickApprovalFrom", "sickRate") values ('finance', '2027-01', 40000)
  on conflict (id) do update set "sickApprovalFrom" = excluded."sickApprovalFrom", "sickRate" = excluded."sickRate";
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "stopFrom", pauses) values
  ('T-W', 'T-W', 'Sinov Ketdi', 5, 'A', 'uz', 'chiqdi', '2027-02-03', '[]');
insert into public.sick_notes (id, "studentId", "fromDay", "toDay", "schoolDays", status, "enteredBy", "reviewedBy") values
  ('NW1', 'T-W', '2027-01-18', '2027-01-20', '["2027-01-18","2027-01-19","2027-01-20"]', 'approved', 'NURSE', 'U_FM');
insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, "billedFrom", "billedTo", "createdAt") values
  ('T-W__2027-01', 'T-W', 'Sinov Ketdi', '2027-01', 1000000, 1000000, 1000000, 'paid', '2027-01-01', '2027-01-31', '2027-01-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "reversedAt", "createdAt") values
  ('pW', 'T-W', 'T-W__2027-01', 'click', 1000000, 'paid', 'Sinov', '2027-01-10 10:00+05', null, '2027-01-10 10:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('aW', 'pW', null, 'T-W', 'T-W__2027-01', '2027-01', 1000000, 0, '4010', 'click', 'exact');
set local session_replication_role = origin;
select zz.clock('2027-02-05 10:00+05');
select zz.chk('E3.1 bemor kunlari avansga (3 kun × 40 000)',
  zz.as('U_FM', $x$select public.sick_note_refund('NW1')::text$x$), '"ok": true.*"amount": 120000');
select zz.chk('E3.2 yozildi: Dt 9030 [T sick] / Kt 6310 (avval yozilmasdi); T-W 6310 = −120 000; solishtiruv farqsiz (avval farq 120 000)',
  zz.sync() || ' | ' || zz.entk('credit', 'sick')
  || ' | ' || zz.sb('T-W') || ' | ' || zz.recon('2027-02'),
  '^3/0/0/0/0 \| auto 2027-02-05 \| 6310K120000\{S=T-W,T=sick\};9030D120000:IN-01\{M=2027-01,S=T-W,T=sick\} \| 0/-120000 \| farqsiz \| mc1=ok$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e3;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (E4) R4-2 / R6-6: surat kechikib olinsa (4-yanvar) — 1–3 yanvardagi bemor kuni krediti va avans ko'chirmasi suratda ham, sverkada ham
--   bor; boshlang'ich qoldiq ularni ayiradi (tuzatish qatorlari), bosh kitobda ikki marta sanalmaydi
-- =====================================================================
savepoint e4;
select null from (select zz.restamp_on()) x;
set local session_replication_role = replica;
update public.cash_desks set "openingAmount" = 0, "startDay" = '2026-12-01' where id = 'main';
insert into public.config (id, "sickApprovalFrom", "sickRate") values ('finance', '2026-12', 40000)
  on conflict (id) do update set "sickApprovalFrom" = excluded."sickApprovalFrom", "sickRate" = excluded."sickRate";
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "stopFrom", pauses) values
  ('T-W', 'T-W', 'Sinov Ketdi', 5, 'A', 'uz', 'chiqdi', '2026-12-31', '[]'),
  ('sA', 'sA', 'Sinov A', 5, 'A', 'uz', '', null, '[]'), ('sB', 'sB', 'Sinov B', 5, 'A', 'uz', '', null, '[]');
insert into public.student_private (id, "fatherName", "parentPhone") values ('sA', 'Sinov Karim', '998000002205'), ('sB', 'Sinov Karim', '998000002205');   -- aka-uka
insert into public.sick_notes (id, "studentId", "fromDay", "toDay", "schoolDays", status, "enteredBy", "reviewedBy") values
  ('NW2', 'T-W', '2026-12-15', '2026-12-17', '["2026-12-15","2026-12-16","2026-12-17"]', 'approved', 'NURSE', 'U_FM');
insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, "billedFrom", "billedTo", "createdAt") values
  ('T-W__2026-12', 'T-W', 'Sinov Ketdi', '2026-12', 1000000, 1000000, 1000000, 'paid', '2026-12-01', '2026-12-31', '2026-12-01 08:00+05'),
  ('iB', 'sB', 'Sinov B', '2027-01', 300000, 300000, 0, 'pending', '2027-01-01', '2027-01-31', '2026-12-20 08:00+05');
insert into public.student_credit (id, "studentId", credit) values ('sA', 'sA', 300000);
set local session_replication_role = origin;
select zz.clock('2027-01-02 10:00+05');
select null from (select zz.as('U_FM', $x$select public.sick_note_refund('NW2')::text$x$)) x;
select zz.clock('2027-01-03 10:00+05');
select null from (select zz.as('U_FM', $x$select public.reattribute_avans('sA', 'sB', 300000, 'Aka-ukasiga', 'mv-0002')::text$x$)) x;
select zz.clock('2027-01-04 09:00+05');
select null from (select zz.as('U_DIR', $x$select public.fin_snapshot_take('{"asOf":"2026-12-31","lock":true}')::text$x$),
                         zz.as('U_ACC', $x$select public.fin_gl_opening_build('{}')::text$x$)) x;
select zz.chk('E4.1 kechikkan surat: bemor kuni va avans ko''chirmasi uchun tuzatish qatorlari (sverka ularni yanvarda yozadi)',
  zz.q($x$select string_agg(account || ':' || (analytics ->> 'S') || ':' || trim_scale(debit - credit), ',' order by account, analytics ->> 'S', debit - credit)
            from public.gl_opening_lines where "openingId" = 'gop_1' and origin = 'adjust'$x$),
  '^6310:T-W:120000,6310:sA:-300000,6310:sB:300000$');   -- sB fakturasi yanvarniki: 4010 emas, suratda «oldindan to''langan» 6310 qaytariladi
select null from (select zz.as('U_ACC', $x$select public.fin_gl_opening_set('{"id":"gop_1","rev":1,"lines":[{"account":"8720","debit":300000,"note":"Sinov: qolgan qoldiqlar"}],"controls":[{"account":"6310","credit":300000},{"account":"8720","debit":300000}]}')::text$x$)) x;
select zz.chk('E4.2 boshlang''ich qoldiq tasdiqlanadi',
  coalesce(zz.js(zz.as('U_DIR', $x$select public.fin_gl_opening_approve('{"id":"gop_1","rev":2}')::text$x$)) ->> 'ok', 'ERR'), '^true$');
select zz.clock('2027-01-10 10:00+05');
select zz.chk('E4.3 sverkadan keyin har o''quvchi bir marta: T-W 6310 = −120 000, sA 0, sB 0; solishtiruv farqsiz',
  zz.sync() || ' | ' || zz.sb('T-W') || ' ' || zz.sb('sA') || ' ' || zz.sb('sB') || ' | ' || zz.recon('2027-01'),
  '^3/0/0/0/0 \| 0/-120000 0/0 0/0 \| farqsiz \| mc1=ok$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint e4;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (F1) R4-1: Click aniq to'lovining ortig'i boshqa ochiq fakturaga (credit_sweep)
-- =====================================================================
savepoint f1;
select null from (select zz.restamp_on()) x;
set local session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('T-1', 'T-1', 'Sinov Bir', 5, 'A', 'uz', '', 1, '[]');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "createdAt") values
  ('T-1__2027-01', 'T-1', 'Sinov Bir', '2027-01', 1000000, 0, 'pending', '2027-01-01 08:00+05'),
  ('T-1__2027-02', 'T-1', 'Sinov Bir', '2027-02', 1000000, 0, 'pending', '2027-01-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "createdAt", matched, click_trans_id) values
  ('click_0001', 'T-1', 'T-1__2027-02', 'click', 1500000, 'paid', 'Sinov Ota', '2027-02-12 10:00+05', '2027-02-12 10:00+05', true, '0001');
set local session_replication_role = origin;
select zz.clock('2027-02-12 10:00+05');
-- fevral fakturasiga 1 500 000 (yanvar hali to'lanmagan): ortig'i 500 000 — avansga va darhol yanvar fakturasiga
select null from (select zz.svc($x$select public.apply_to_invoice('T-1__2027-02', 1500000, 'click', '0001')::text$x$)) x;
select zz.chk('F1.1 taqsimot: fevral 1 000 000 puldan (4010), ortiqcha 500 000 — fakturasiz 6310 (avval yanvarga «puldan» 4010)',
  zz.q($x$select string_agg(coalesce(a."invoiceId", '-') || ':' || trim_scale(a."fromCash") || '/' || trim_scale(a."fromCredit") || '@' || a.account, ',' order by a."invoiceId" nulls last)
            from public.payment_allocations a where a."paymentId" = 'click_0001'$x$)
  || ' | ' || zz.q($x$select string_agg(reason || '/' || coalesce(provider, '') || ' ' || trim_scale(delta), ', ' order by at, delta desc) from public.credit_ledger$x$)
  || ' | ' || zz.q($x$select string_agg(id || '=' || trim_scale("paidAmount") || ':' || status, ' ' order by id) from public.invoices$x$),
  '^T-1__2027-02:1000000/0@4010,-:500000/0@6310 \| overpay/click 500000, applied/credit -500000 \| T-1__2027-01=500000:partial T-1__2027-02=1000000:paid$');
select zz.chk('F1.2 bosh kitob: har so''m bir marta — 4010 = 500 000 (yanvar qarzi), 6310 = 0 (avval 4010 = 0, 6310 debet 500 000); solishtiruv farqsiz',
  zz.sync() || ' | ' || zz.sb('T-1') || ' | ' || zz.recon('2027-02'),
  '^4/0/0/0/0 \| 500000/0 \| farqsiz \| mc1=ok$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint f1;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (F2) R4-1: to'langan faktura narxi tushdi (paidDecrease) — ortiqcha avansga va keyingi oy fakturasiga
-- =====================================================================
savepoint f2;
select null from (select zz.restamp_on()) x;
set local session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('T-M', 'T-M', 'Sinov Em', 5, 'A', 'uz', '', 1, '[]');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "createdAt") values
  ('T-M__2027-01', 'T-M', 'Sinov Em', '2027-01', 1000000, 0, 'pending', '2027-01-01 08:00+05'),
  ('T-M__2027-02', 'T-M', 'Sinov Em', '2027-02', 1000000, 0, 'pending', '2027-01-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "createdAt", matched, click_trans_id) values
  ('click_0002', 'T-M', 'T-M__2027-01', 'click', 1000000, 'paid', 'Sinov Ota', '2027-01-10 10:00+05', '2027-01-10 10:00+05', true, '0002');
set local session_replication_role = origin;
select zz.clock('2027-01-10 10:00+05');
select null from (select zz.svc($x$select public.apply_to_invoice('T-M__2027-01', 1000000, 'click', '0002')::text$x$)) x;
select null from (select zz.sync()) x;
select zz.clock('2027-01-11 10:00+05');
select zz.chk('F2.1 narx 900 000 ga (aka-uka 10%), ortiqcha 100 000 avansga va fevral fakturasiga',
  zz.as('U_DIR', $x$select public.reprice_invoice('T-M__2027-01', 900000, '{"paidDecrease":true,"discount":100000,"discountInfo":"aka-uka 10%"}'::jsonb, false) ->> 'excess'$x$)
  || ' ' || zz.q($x$select string_agg(id || '=' || trim_scale("paidAmount") || ':' || status, ' ' order by id) from public.invoices$x$),
  '^100000 T-M__2027-01=900000:paid T-M__2027-02=100000:partial$');
select zz.chk('F2.2 ortiqcha — Dt 4010 / Kt 6310 (PR-04); 4010 = −100 000 (fevralga oldindan), 6310 = 0 (avval −200 000 / +100 000)',
  zz.sync() || ' | ' || zz.entk('credit', 'recompute')
  || ' | ' || zz.sb('T-M') || ' | ' || zz.recon('2027-01'),
  '^3/1/[0-9]+/0/0 \| auto 2027-01-11 \| 4010D100000\{INV=T-M__2027-01,M=2027-01,S=T-M\};6310K100000\{S=T-M,T=recompute\} \| -100000/0 \| farqsiz \| mc1=ok$');
select zz.clock('2027-02-05 10:00+05');
select zz.chk('F2.3 fevral hisoblangach: 4010 = 900 000 (fevral qarzi), 6310 = 0',
  zz.sync() || ' | ' || zz.sb('T-M'), '^1/0/[0-9]+/0/0 \| 900000/0$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint f2;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- =====================================================================
-- (G) R4-3: id ≠ studentId bo'lgan (eski) o'quvchi — qo'lda jurnal, qayta tasnif, ismlar
-- =====================================================================
savepoint g;
set local session_replication_role = replica;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('fbDoc0001', 'IQ-0501', 'Sinov Eski Kalit', 5, 'A', 'uz', '', 1, '[]'),
  ('fbDoc0002', 'IQ-0502', 'Sinov Eski Ikki', 5, 'A', 'uz', '', 2, '[]');
insert into public.invoices (id, "studentId", "studentName", month, amount, "paidAmount", status, "createdAt") values
  ('IQ-0501__2027-01', 'IQ-0501', 'Sinov Eski Kalit', '2027-01', 1000000, 1000000, 'paid', '2027-01-01 08:00+05');
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, "payerName", "receivedAt", "createdAt") values
  ('pG', 'IQ-0501', null, 'click', 1200000, 'applied', 'Sinov', '2027-01-10 10:00+05', '2027-01-10 10:00+05');
insert into public.payment_allocations (id, "paymentId", "docId", "studentId", "invoiceId", month, "fromCash", "fromCredit", account, channel, mode) values
  ('aG1', 'pG', null, 'IQ-0501', 'IQ-0501__2027-01', '2027-01', 1000000, 0, '4010', 'click', 'exact'),
  ('aG2', 'pG', null, 'IQ-0501', null, null, 200000, 0, '6310', 'click', 'exact');
insert into public.student_credit (id, "studentId", credit) values ('IQ-0501', 'IQ-0501', 200000);
set local session_replication_role = origin;
select zz.clock('2027-01-12 10:00+05');
select null from (select zz.sync()) x;
select zz.chk('G1 qayta tasnif: «qayerdan» S = studentId qabul qilinadi (avval fin:gl_man_ref), «qayerga» eski hujjat ID si studentId bilan yoziladi',
  coalesce(zz.js(zz.as('U_ACC', $x$select public.fin_gl_reclass('{"day":"2027-01-12","reason":"Avansning bir qismi ukasiniki (ariza 3)","reqId":"reqC3g00001","from":{"account":"6310","analytics":{"S":"IQ-0501"}},"to":[{"analytics":{"S":"fbDoc0002"},"amount":50000}]}'::jsonb)::text$x$)) ->> 'ok',
           zz.as('U_ACC', $x$select public.fin_gl_reclass('{"day":"2027-01-12","reason":"Avansning bir qismi ukasiniki (ariza 3)","reqId":"reqC3g00001","from":{"account":"6310","analytics":{"S":"IQ-0501"}},"to":[{"analytics":{"S":"fbDoc0002"},"amount":50000}]}'::jsonb)::text$x$))
  || ' | ' || zz.q($x$select coalesce(string_agg(l.analytics ->> 'S', ',' order by l."lineNo"), '-') from public.gl_lines l join public.gl_entries e on e.id = l."entryId" where e."sourceType" = 'gl_reclass'$x$),
  '^true \| IQ-0501,IQ-0502$');
select zz.chk('G2 qo''lda jurnal: S = studentId qabul qilinadi (avval rad); eski hujjat ID si — studentId bilan yoziladi (avval fbDoc… — solishtiruvda alohida kalit)',
  coalesce(zz.js(zz.as('U_ACC', $x$select public.fin_gl_manual_post('{"day":"2027-01-12","reason":"Avans tuzatmasi (PR-20, dalolatnoma 4)","reqId":"reqC3g00002","lines":[{"account":"6310","debit":10000,"analytics":{"S":"IQ-0501"}},{"account":"9390","credit":10000,"articleId":"IN-06"}]}'::jsonb)::text$x$)) ->> 'ok', 'ERR')
  || ' ' || coalesce(zz.js(zz.as('U_ACC', $x$select public.fin_gl_manual_post('{"day":"2027-01-12","reason":"Avans tuzatmasi qaytarildi (dalolatnoma 5)","reqId":"reqC3g00003","lines":[{"account":"9390","debit":10000,"articleId":"IN-06"},{"account":"6310","credit":10000,"analytics":{"S":"fbDoc0001"}}]}'::jsonb)::text$x$)) ->> 'ok', 'ERR')
  || ' | ' || zz.q($x$select coalesce(string_agg(distinct l.analytics ->> 'S', ','), '-') from public.gl_lines l join public.gl_entries e on e.id = l."entryId" where e."sourceType" = 'gl_manual'$x$)
  || ' | ' || zz.sb('IQ-0501') || ' ' || zz.sb('IQ-0502') || ' ' || zz.sb('fbDoc0001'),
  '^true true \| IQ-0501 \| 0/-150000 0/-50000 0/0$');
select zz.chk('G3 Direktorga ismlar studentId kaliti bo''yicha ham (avval faqat students.id)',
  (select coalesce(v #>> '{names,S,IQ-0501}', '-') || ' / ' || coalesce(v #>> '{names,S,IQ-0502}', '-')
     from (select zz.js(zz.as('U_DIR', $x$select public.fin_gl_osv('{"from":"2027-01-01","to":"2027-01-31","account":"6310","by":"S"}')::text$x$)) v) z),
  '^Sinov Eski Kalit / Sinov Eski Ikki$');
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]'::jsonb) as zzkeep from zz.res r \gset
rollback to savepoint g;
truncate zz.res; insert into zz.res select * from jsonb_populate_recordset(null::zz.res, :'zzkeep');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else E'\n     got: ' || coalesce(got, '<null>') || E'\n     pat: ' || pat end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
