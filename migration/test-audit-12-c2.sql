-- =====================================================================
-- test-audit-12-c2.sql — qayta audit 2026-12-17, C2 to'plami (to'lovlar / avans / hisob-fakturalar) sinovi:
--   (A) R8-4  ikki parallel «Hisob-fakturalar yaratish»: sahifa upsert'i (Direktor ham) oraliqda tushgan to'lovni o'chirmaydi
--             (app.inv_paid_guard); yangi faktura — sof INSERT (mavjudiga 23505);
--   (B) R2-3  generatsiyadagi avans qo'llash — server qoidasi (public.credit_sweep_student -> app.credit_sweep): muzlatilgan / ketgan
--             o'quvchining ochiq fantom fakturasiga avans sarflanmaydi;
--   (C) R8-5  adjust_credit(p_expected): oyna ochilgandan keyin avans o'zgargan bo'lsa (to'lov kelgan) — 'stale', hech narsa yozilmaydi;
--   (D) R4-7  reverse_payment provayder qaytarishida to'lovning O'Z taqsimoti bo'yicha qaytaradi (naqd to'langan faktura qarzga aylanmaydi;
--             avans qismi — avansdan; avans keyin boshqa oyga sarflangan bo'lsa — «unrecovered», qo'lda qaytarish navbati);
--   (E) R4-6  split_payment yig'indisi tiyin aniqligida (± 0.5 emas) — qoldiq yo'qolmaydi, bosh kitob taqsimotni ko'radi;
--   (F) R4-5  split_payment yopilgan davr qulfini tekshiradi (assign_payment kabi).
--   R8-7 (reattribute_avans / split_payment o'zaro qulflanishi) — parallel seanslar kerak: migration/test-audit-12-c2-race.sh.
--   Har chaqiruv haqiqiy rol bilan (authenticated + JWT sub) — RLS va GRANT haqiqiy. SYSTEM — to'lov serveri (service_role da'vosi).
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-audit-12-c2.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. O'quvchilar jadvali bo'sh bo'lmasa — darhol to'xtaydi. Ma'lumot to'qima.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-audit-12-c2.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', case when p_uid is null then '' when p_uid = 'SYSTEM' then '{"role":"service_role"}'
                                                else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  -- SYSTEM (to'lov serveri): faqat JWT da'vosi qo'yiladi — lokal sinov bazasida service_role RLS ni chetlab o'tmaydi (jonli bazada o'tadi)
  if p_uid is null then execute 'set local role anon'; elsif p_uid <> 'SYSTEM' then execute 'set local role authenticated'; end if;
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
create table if not exists zz.res (n serial, name text, got text, pat text, ok boolean);
truncate zz.res;
create or replace function zz.chk(p_name text, p_got text, p_pat text) returns void language plpgsql as $$
begin insert into zz.res (name, got, pat, ok) values (p_name, p_got, p_pat, coalesce(p_got ~ p_pat, false)); end $$;
-- Holatni o'qish — VOLATILE plpgsql (har so'rov yangi surat; mutatsiyada FAIL, to'plam to'xtamaydi)
create or replace function zz.q(p_q text) returns text language plpgsql as $$
declare r text;
begin
  begin execute p_q into r; exception when others then r := 'ERR ' || sqlstate || ' ' || sqlerrm; end;
  return coalesce(r, '<null>');
end $$;
create or replace function zz.js(p text) returns jsonb language plpgsql as $$
begin return p::jsonb; exception when others then return null; end $$;
-- JSON javobdan maydon / kalitlarsiz matn; javob JSON bo'lmasa (xato matni «ERR …») — matnning o'zi (mutatsiyada tekshiruv FAIL bo'ladi,
--   to'plam «invalid json» ERROR bilan to'xtamaydi)
create or replace function zz.jf(p text, p_k text) returns text language plpgsql as $$
begin return coalesce(p::jsonb ->> p_k, '<null>'); exception when others then return p; end $$;
create or replace function zz.jx(p text, p_drop text[]) returns text language plpgsql as $$
declare j jsonb; k text;
begin
  begin j := p::jsonb; exception when others then return p; end;
  if jsonb_typeof(j) = 'object' then foreach k in array p_drop loop j := j - k; end loop; end if;
  return j::text;
end $$;
create or replace function zz.clock(p_t timestamptz) returns void language sql as $$
  insert into app.fin_clock (id, t) values (1, p_t) on conflict (id) do update set t = excluded.t $$;
-- faktura «id=holat:to'langan/summa»; avans; to'lov qatori «holat:kanal:summa:o'quvchi»
create or replace function zz.inv(p_id text) returns text language plpgsql as $$
begin return coalesce((select id || '=' || coalesce(status, '-') || ':' || trim_scale(coalesce("paidAmount", 0)) || '/' || trim_scale(coalesce(amount, 0))
                         from public.invoices where id = p_id), p_id || '=yo''q'); end $$;
create or replace function zz.cr(p_sid text) returns text language plpgsql as $$
begin return coalesce((select trim_scale(credit)::text from public.student_credit where id = p_sid), '0'); end $$;
create or replace function zz.p(p_id text) returns text language plpgsql as $$
begin return coalesce((select coalesce(status, '-') || ':' || coalesce(provider, '-') || ':' || coalesce(trim_scale(amount)::text, '-') || ':' || coalesce(nullif("studentId", ''), '-')
                         from public.payments where id = p_id), 'yo''q'); end $$;
-- sahifa setDoc'i (shim: PostgREST upsert — INSERT … ON CONFLICT (id) DO UPDATE berilgan ustunlar bilan) — «Hisob-fakturalar yaratish»ning
--   eski yozuvi (paidAmount 0, holat 'pending')
create or replace function zz.gen_upsert(p_id text, p_sid text, p_month text, p_amount numeric) returns text language sql as $$
  select format($f$with x as (insert into public.invoices as t (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, provider)
                    values (%L, %L, 'Sinov', %L, %s, %s, 0, 'pending', '')
                    on conflict (id) do update set "studentId" = excluded."studentId", month = excluded.month, amount = excluded.amount,
                       "baseAmount" = excluded."baseAmount", "paidAmount" = excluded."paidAmount", status = excluded.status, provider = excluded.provider
                    returning status || '/' || "paidAmount") select * from x$f$, p_id, p_sid, p_month, p_amount, p_amount) $$;

-- ---------- Urug' (triggerlarsiz) ----------
set local session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles") values
  ('U_DIR','d@example.org','director','active','[]'), ('U_FM','f@example.org','finance_mgr','active','[]'),
  ('U_KAS','k@example.org','kassir','active','[]'), ('U_ACC','a@example.org','accountant','active','[]')
on conflict (id) do update set role = excluded.role, status = excluded.status, email = excluded.email;
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "activeFrom", "stopFrom", "exitAt", pauses, "order") values
  ('T-1','T-1','Sinov Bir',5,'A','uz','',null,null,null,'[]',1),
  ('T-1B','T-1B','Sinov Bir B',5,'A','uz','',null,null,null,'[]',2),
  ('IQ-9201','IQ-9201','Sinov Muzlagan',5,'A','uz','muzlatilgan','2026-09-01','2026-10-15',null,'[]',3),   -- 15.10 dan muzlatilgan
  ('T-2','T-2','Sinov Ikki',5,'A','uz','',null,null,null,'[]',4),
  ('doc-T3','T-3','Sinov Uch',6,'A','uz','',null,null,null,'[]',5),                                         -- import: hujjat id ≠ studentId
  ('T-4','T-4','Sinov Tort',6,'A','uz','',null,null,null,'[]',6),
  ('T-U','T-U','Sinov U',7,'A','uz','',null,null,null,'[]',7),
  ('T-V','T-V','Sinov V',7,'A','uz','',null,null,null,'[]',8),
  ('T-G','T-G','Sinov G',8,'A','uz','',null,null,null,'[]',9),
  ('T-H','T-H','Sinov H',8,'A','uz','',null,null,null,'[]',10),
  ('T-Y','T-Y','Sinov Y',9,'A','uz','',null,null,null,'[]',11),
  ('T-Z','T-Z','Sinov Z',9,'A','uz','',null,null,null,'[]',12);
insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, provider) values
  ('T-1B__2026-11','T-1B','Sinov Bir B','2026-11',2000000,2000000,1200000,'partial','click'),
  ('T-1B__2026-10','T-1B','Sinov Bir B','2026-10',2000000,2000000,null,'paid','click'),                  -- eski 'paid' (paidAmount bo'sh)
  ('IQ-9201__2026-11','IQ-9201','Sinov Muzlagan','2026-11',3000000,3000000,0,'pending',''),             -- fantom (muzlatilgandan keyin)
  ('T-2__2026-12','T-2','Sinov Ikki','2026-12',1000000,1000000,0,'pending',''),
  ('T-3__2026-12','T-3','Sinov Uch','2026-12',1000000,1000000,0,'pending',''),
  ('T-U__2027-01','T-U','Sinov U','2027-01',1000000,1000000,0,'pending',''),
  ('T-V__2026-10','T-V','Sinov V','2026-10',1000000,1000000,0,'pending',''),
  ('T-V__2026-11','T-V','Sinov V','2026-11',1000000,1000000,0,'pending',''),
  ('T-G__2027-01','T-G','Sinov G','2027-01',1000000,1000000,0,'pending',''),
  ('T-H__2027-01','T-H','Sinov H','2027-01',1000000,1000000,0,'pending',''),
  ('T-Y__2027-01','T-Y','Sinov Y','2027-01',1000000,1000000,0,'pending',''),
  ('T-Z__2027-01','T-Z','Sinov Z','2027-01',1000000,1000000,0,'pending','');
insert into public.student_credit (id, "studentId", credit) values
  ('IQ-9201','IQ-9201',500000), ('T-2','T-2',300000), ('T-3','T-3',200000), ('T-4','T-4',5800000);
-- To'lov serveri yozgan qatorlar (holat — webhook yo'li): Uzum / Click aniq to'lovlari (taqsimot — apply_to_invoice yozadi), biriktirilmagan
--   Click to'lovlari (bo'lish uchun; kasr summali ham), yanvar kuni tushgan biriktirilmagan to'lov (yopilgan davr).
insert into public.payments (id, "studentId", "invoiceId", provider, amount, status, raw, click_trans_id, "transId", "payerName", matched, "createdAt") values
  ('click_c2a01','T-U','T-U__2027-01','click',1000000,'prepared','{"mode":"precise"}','c2a01',null,'Sinov Ota U',true,'2027-01-08 09:00+05'),
  ('uzum_c2u01','T-U','T-U__2027-01','uzum',1000000,'created','{}',null,'c2u01','Sinov Ota U',true,'2027-01-08 09:30+05'),
  ('click_c2v01','T-V','T-V__2026-11','click',1500000,'prepared','{"mode":"precise"}','c2v01',null,'Sinov Ota V',true,'2027-01-08 10:00+05'),
  ('click_c2s01','',null,'click',1000000.40,'unmatched','{}','c2s01',null,'Sinov Ota 1',false,'2027-01-09 10:00+05'),
  ('click_c2s02','',null,'click',600000,'unmatched','{}','c2s02',null,'Sinov Ota 2',false,'2027-01-20 10:00+05'),
  ('click_c2s03','',null,'click',600000,'unmatched','{}','c2s03',null,'Sinov Ota 3',false,'2027-01-20 11:00+05');
set local session_replication_role = origin;

-- ===== (A) R8-4: ikki parallel «Hisob-fakturalar yaratish» to'lovni o'chirmaydi =====
select zz.chk('A01 1-oyna fakturani yaratdi (sahifa upsert''i, Direktor), so''ng Click to''lovi uni to''liq yopdi',
  zz.as('U_DIR', zz.gen_upsert('T-1__2026-12', 'T-1', '2026-12', 1500000)) || ' | '
  || zz.jf(zz.as('SYSTEM', $q$select public.apply_to_invoice('T-1__2026-12', 1500000, 'click', 'c2gen01')::text$q$), 'status') || ' | ' || zz.inv('T-1__2026-12'),
  '^pending/0 \| paid \| T-1__2026-12=paid:1500000/1500000$');
select zz.chk('A02 2-oyna (mavjudlarni OLDIN o''qigan) xuddi shu fakturani upsert qiladi (paidAmount 0, «pending») — RAD (inv:paid), to''lov saqlandi',
  zz.as('U_DIR', zz.gen_upsert('T-1__2026-12', 'T-1', '2026-12', 1500000)) || ' | ' || zz.inv('T-1__2026-12')
  || ' | ' || zz.q($q$select count(*) from public.applied_payments where id = 'c2gen01'$q$),
  '^ERR 42501 \[inv:paid\] .* \| T-1__2026-12=paid:1500000/1500000 \| 1$');
select zz.chk('A03 qisman to''langan va eski «paid» (paidAmount bo''sh) faktura ham upsert bilan qarzga qaytmaydi; to''g''ridan-to''g''ri «pending» / «canceled» ham',
  zz.as('U_DIR', zz.gen_upsert('T-1B__2026-11', 'T-1B', '2026-11', 2000000)) || ' | '
  || zz.as('U_DIR', zz.gen_upsert('T-1B__2026-10', 'T-1B', '2026-10', 2000000)) || ' | '
  || zz.as('U_DIR', $q$with u as (update public.invoices set status = 'pending' where id = 'T-1B__2026-11' returning 1) select count(*)::text from u$q$) || ' | '
  || zz.as('U_DIR', $q$with u as (update public.invoices set status = 'canceled' where id = 'T-1B__2026-10' returning 1) select count(*)::text from u$q$) || ' | '
  || zz.inv('T-1B__2026-11') || ' ' || zz.inv('T-1B__2026-10'),
  '^ERR 42501 \[inv:paid\].* \| ERR 42501 \[inv:paid\].* \| ERR 42501 \[inv:paid\].* \| ERR 42501 \[inv:paid\].* \| T-1B__2026-11=partial:1200000/2000000 T-1B__2026-10=paid:0/2000000$');
select zz.chk('A04 yangi generatsiya yo''li — sof INSERT (createDoc): mavjud fakturaga 23505, faktura o''zgarmaydi; yangi faktura — avvalgidek',
  zz.as('U_DIR', $q$with x as (insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, provider) values ('T-1__2026-12', 'T-1', 'Sinov', '2026-12', 1500000, 1500000, 0, 'pending', '') returning id) select id from x$q$) || ' | '
  || zz.as('U_DIR', $q$with x as (insert into public.invoices (id, "studentId", "studentName", month, amount, "baseAmount", "paidAmount", status, provider) values ('T-1__2027-01', 'T-1', 'Sinov', '2027-01', 1500000, 1500000, 0, 'pending', '') returning id) select id from x$q$) || ' | '
  || zz.inv('T-1__2026-12'),
  '^ERR 23505 .* \| T-1__2027-01 \| T-1__2026-12=paid:1500000/1500000$');
select zz.chk('A05 Direktor avvalgidek: to''lanmagan faktura upsert / izoh (to''langan fakturada ham) / to''lovni oshirish; pul funksiyasi (reprice_invoice bekor) — avansga',
  zz.as('U_DIR', zz.gen_upsert('T-1__2027-01', 'T-1', '2027-01', 1400000)) || ' | '
  || zz.as('U_DIR', $q$with u as (update public.invoices set "discountInfo" = 'Sinov izoh' where id = 'T-1__2026-12' returning 1) select count(*)::text from u$q$) || ' | '
  || zz.as('U_DIR', $q$with u as (update public.invoices set "paidAmount" = 1300000 where id = 'T-1B__2026-11' returning 1) select count(*)::text from u$q$) || ' | '
  || zz.jf(zz.as('U_DIR', $q$select public.reprice_invoice('T-1__2026-12', 0, '{"statusReason":"chiqgan"}'::jsonb, true)::text$q$), 'excess') || ' | '
  || zz.inv('T-1__2027-01') || ' ' || zz.inv('T-1__2026-12'),
  '^pending/0 \| 1 \| 1 \| 1500000 \| T-1__2027-01=paid:1400000/1400000 T-1__2026-12=canceled:0/1500000$');

-- ===== (B) R2-3: generatsiyadagi avans qo'llash — server qoidasi =====
select zz.chk('B01 muzlatilgan o''quvchi (15.10 dan) — ochiq noyabr fantom fakturasi: avans TURADI (held), faktura to''lanmagan',
  zz.as('U_DIR', $q$select public.credit_sweep_student('IQ-9201')::text$q$) || ' | ' || zz.inv('IQ-9201__2026-11') || ' | ' || zz.cr('IQ-9201'),
  '^\{.*"held": true.*\} \| IQ-9201__2026-11=pending:0/3000000 \| 500000$');
select zz.chk('B01b (eski yo''l bilan solishtirish) app.credit_sweep ham ushlab turadi — sahifaning apply_payment(sid, 0) dan farqli',
  zz.q($q$select app.credit_sweep('IQ-9201')::text$q$) || ' | ' || zz.cr('IQ-9201'), '^false \| 500000$');
select zz.chk('B02 oddiy o''quvchi: avans ochiq fakturaga qo''llandi (applied), avans 0',
  zz.as('U_FM', $q$select public.credit_sweep_student('T-2')::text$q$) || ' | ' || zz.inv('T-2__2026-12') || ' | ' || zz.cr('T-2'),
  '^\{.*"applied": true.*\} \| T-2__2026-12=partial:300000/1000000 \| 0$');
select zz.chk('B03 hujjat id si bilan (import) — kanonik studentId bo''yicha',
  zz.jf(zz.as('U_DIR', $q$select public.credit_sweep_student('doc-T3')::text$q$), 'sid') || ' | ' || zz.inv('T-3__2026-12') || ' | ' || zz.cr('T-3'),
  '^T-3 \| T-3__2026-12=partial:200000/1000000 \| 0$');
select zz.chk('B04 ruxsat: kassir, buxgalter, mehmon — rad; avans o''zgarmadi',
  zz.as('U_KAS', $q$select public.credit_sweep_student('IQ-9201')::text$q$) || ' | ' || zz.as('U_ACC', $q$select public.credit_sweep_student('IQ-9201')::text$q$)
  || ' | ' || zz.as(null, $q$select public.credit_sweep_student('IQ-9201')::text$q$) || ' | ' || zz.cr('IQ-9201'),
  '^ERR 42501 \[\] forbidden \| ERR 42501 \[\] forbidden \| ERR 42501 .* \| 500000$');

-- ===== (C) R8-5: adjust_credit — eskirgan (oyna ochilgandan keyin o'zgargan) avans ustiga yozilmaydi =====
--   Direktor tarixni ochdi: avans 5 800 000 ko'rindi (takror hisoblangan 2 900 000). Shu orada Click 700 000 avansga tushdi.
select zz.chk('C01 Direktor ko''rgan 5 800 000 dan 2 900 000 ga tuzatadi, lekin shu orada 700 000 kelgan — «stale», hech narsa yozilmadi',
  zz.jf(zz.as('SYSTEM', $q$select public.apply_payment('T-4', 700000, 'click', 'c2adj01')::text$q$), 'credit') || ' | '
  || zz.as('U_DIR', $q$select public.adjust_credit('T-4', 2900000, 'Sinov: takror avans', 'c2adj-ref1', 5800000)::text$q$) || ' | ' || zz.cr('T-4') || ' | '
  || zz.q($q$select count(*) from public.credit_ledger where "studentId" = 'T-4' and reason = 'manual'$q$) || ':'
  || zz.q($q$select count(*) from public.applied_payments where id = 'adjcredit:c2adj-ref1'$q$),
  '^6500000 \| \{"ok": false, "old": 6500000, "reason": "stale", "expected": 5800000, "studentId": "T-4"\} \| 6500000 \| 0:0$');
select zz.chk('C02 qayta ochib (6 500 000 ko''rindi) 3 600 000 kiritadi — tuzatildi, jurnalda −2 900 000; o''sha ref qayta — dup (stale emas)',
  zz.jf(zz.as('U_DIR', $q$select public.adjust_credit('T-4', 3600000, 'Sinov: takror avans', 'c2adj-ref2', 6500000)::text$q$), 'ok') || ' | '
  || zz.as('U_DIR', $q$select public.adjust_credit('T-4', 3600000, 'Sinov: takror avans', 'c2adj-ref2', 6500000)::text$q$) || ' | ' || zz.cr('T-4') || ' | '
  || zz.q($q$select string_agg(trim_scale(delta)::text, ',') from public.credit_ledger where "studentId" = 'T-4' and reason = 'manual'$q$),
  '^true \| \{"dup": true, "ref": "c2adj-ref2"\} \| 3600000 \| -2900000$');
select zz.chk('C03 p_expected siz (eski mijoz) — avvalgidek mutlaq; yagona imzo (5 argument), Direktordan boshqasi — rad',
  zz.jf(zz.as('U_DIR', $q$select public.adjust_credit('T-4', 3500000, 'Sinov', 'c2adj-ref3')::text$q$), 'new') || ' | '
  || zz.q($q$select string_agg(p.oid::regprocedure::text, ',') from pg_proc p where p.proname = 'adjust_credit' and p.pronamespace = 'public'::regnamespace$q$) || ' | '
  || zz.as('U_FM', $q$select public.adjust_credit('T-4', 1, 'Sinov', 'c2adj-ref4', 3500000)::text$q$),
  '^3500000 \| adjust_credit\(text,numeric,text,text,numeric\) \| ERR 42501 \[\] forbidden$');

-- ===== (D) R4-7: provayder qaytarishi — to'lovning o'z taqsimoti bo'yicha =====
select zz.clock('2027-01-08 10:00+05');
--   (a) faktura avval Click bilan to'langan; Uzum (shu fakturaga yaratilgan) tasdiqlanganda puli to'liq avansga o'tdi (taqsimot: fakturasiz,
--       6310); Uzum qaytardi -> pul avansdan olinadi, Click bilan to'langan faktura qarzga aylanmaydi.
select zz.chk('D01 Click to''ladi, keyin Uzum tasdiqlandi — Uzum puli avansga (taqsimot: fakturasiz qator)',
  zz.jf(zz.as('SYSTEM', $q$select public.apply_to_invoice('T-U__2027-01', 1000000, 'click', 'c2a01')::text$q$), 'status') || ' | '
  || zz.jf(zz.as('SYSTEM', $q$select public.apply_to_invoice('T-U__2027-01', 1000000, 'uzum', 'uzum_c2u01')::text$q$), 'overflow') || ' | '
  || zz.inv('T-U__2027-01') || ' | ' || zz.cr('T-U') || ' | '
  || zz.q($q$select string_agg(coalesce("invoiceId", '-') || ':' || trim_scale("fromCash") || '@' || account || '/' || mode, ',') from public.payment_allocations where "paymentId" = 'uzum_c2u01'$q$),
  '^paid \| 1000000 \| T-U__2027-01=paid:1000000/1000000 \| 1000000 \| -:1000000@6310/exact$');
select zz.chk('D02 Uzum qaytardi (reverse_payment, server): pul AVANSDAN olindi, Click bilan to''langan faktura «paid» qoldi; unrecovered 0',
  zz.jx(zz.as('SYSTEM', $q$select public.reverse_payment('T-U__2027-01', 1000000, 'uzum', 'uzum_c2u01')::text$q$), array['invoices', 'studentId']) || ' | '
  || zz.inv('T-U__2027-01') || ' | ' || zz.cr('T-U'),
  '^\{"ok": true, "alloc": true, "status": "paid", "newPaid": 1000000, "fromCredit": 1000000, "fromInvoice": 0, "unrecovered": 0\} \| T-U__2027-01=paid:1000000/1000000 \| 0$');
select zz.chk('D03 qayta yuborilgan qaytarish — dup, ikki marta olinmaydi',
  zz.jf(zz.as('SYSTEM', $q$select public.reverse_payment('T-U__2027-01', 1000000, 'uzum', 'uzum_c2u01')::text$q$), 'dup') || ' | ' || zz.inv('T-U__2027-01') || ' | ' || zz.cr('T-U'),
  '^true \| T-U__2027-01=paid:1000000/1000000 \| 0$');
--   (b) Click 1 500 000 noyabrga (aniq): 1 000 000 noyabrga, ortig'i 500 000 avansga, avans shu zahoti oktyabrga (credit_sweep).
--       Taqsimot (R4-1, audit-5.sql: avans qo'llashdan OLDIN yoziladi) — noyabr puldan + ortig'i fakturasiz 6310 qatori; avansning
--       oktyabrga o'tishi — alohida avans harakati (bosh kitobda PR-08). Click bekor qildi -> taqsimot bo'yicha: noyabrdan 1 000 000,
--       avans qismi (500 000) — avansdan; avans oktyabrga sarflangani uchun olinmagani «unrecovered» (qo'lda qaytarish navbati,
--       needsManualReverse — Direktor oktyabrdan qaytaradi; avvalgi qoida ham shunday edi). Asosiy R4-7 holati (to'lov puli avansda,
--       faktura boshqa pul bilan to'langan) — D01/D02.
select zz.chk('D04 Click 1 500 000 noyabrga: noyabr to''landi, ortig''i avans (6310) qatori, avans oktyabrga qo''llandi',
  zz.jf(zz.as('SYSTEM', $q$select public.apply_to_invoice('T-V__2026-11', 1500000, 'click', 'c2v01')::text$q$), 'overflow') || ' | '
  || zz.inv('T-V__2026-11') || ' ' || zz.inv('T-V__2026-10') || ' | ' || zz.cr('T-V') || ' | '
  || zz.q($q$select string_agg(coalesce("invoiceId", '-') || ':' || trim_scale("fromCash") || '/' || trim_scale("fromCredit"), ',' order by "invoiceId") from public.payment_allocations where "paymentId" = 'click_c2v01'$q$),
  '^500000 \| T-V__2026-11=paid:1000000/1000000 T-V__2026-10=partial:500000/1000000 \| 0 \| T-V__2026-11:1000000/0,-:500000/0$');
select zz.chk('D05 Click bekor (reverse_payment, server): noyabrdan 1 000 000; avans qismi sarflangan — 500 000 qo''lda qaytarish navbatiga (unrecovered)',
  zz.jx(zz.as('SYSTEM', $q$select public.reverse_payment('T-V__2026-11', 1500000, 'click', 'click_c2v01')::text$q$), array['studentId']) || ' | '
  || zz.inv('T-V__2026-11') || ' ' || zz.inv('T-V__2026-10') || ' | ' || zz.cr('T-V'),
  '^\{"ok": true, "alloc": true, "status": "pending", "newPaid": 0, "invoices": \[\], "fromCredit": 500000, "fromInvoice": 1000000, "unrecovered": 500000\} \| T-V__2026-11=pending:0/1000000 T-V__2026-10=partial:500000/1000000 \| 0$');
select zz.chk('D06 taqsimotsiz / qo''lda qaytarish (mrev: kaliti, moliya menejeri) — avvalgi qoida (avval shu fakturadan)',
  zz.jf(zz.as('SYSTEM', $q$select public.apply_to_invoice('T-V__2026-11', 400000, 'click', 'c2v02-noalloc')::text$q$), 'status') || ' | '
  || zz.jx(zz.as('U_FM', $q$select public.reverse_payment('T-V__2026-11', 100000, 'click', 'mrev:c2v02')::text$q$), array['studentId']) || ' | ' || zz.inv('T-V__2026-11'),
  '^partial \| \{"ok": true, "status": "partial", "newPaid": 300000, "fromCredit": 0, "fromInvoice": 100000, "unrecovered": 0\} \| T-V__2026-11=partial:300000/1000000$');

-- ===== (E) R4-6: bo'lish yig'indisi tiyin aniqligida =====
select zz.clock('2027-01-10 10:00+05');
select zz.chk('E01 1 000 000,40 so''mlik to''lovni 500 000 + 500 000 ga bo''lish — rad (sum-mismatch), hech narsa yozilmadi',
  zz.as('U_KAS', $q$select public.split_payment('click_c2s01','click','[{"sid":"T-G","amount":500000},{"sid":"T-H","amount":500000}]')::text$q$) || ' | '
  || zz.p('click_c2s01') || ' | ' || zz.q($q$select count(*) from public.payments where id like 'click_c2s01:s:%'$q$) || ' | ' || zz.inv('T-G__2027-01'),
  '^\{"ok": false, "reason": "sum-mismatch", "payment": 1000000.40, "allocated": 1000000\} \| unmatched:click:1000000.4:- \| 0 \| T-G__2027-01=pending:0/1000000$');
select zz.chk('E02 qoldiq (0,40) oxirgi o''quvchiga — o''tdi; bolalar yig''indisi = ota summasi, taqsimot ham',
  zz.jf(zz.as('U_KAS', $q$select public.split_payment('click_c2s01','click','[{"sid":"T-G","amount":500000},{"sid":"T-H","amount":500000.40}]')::text$q$), 'ok') || ' | '
  || zz.p('click_c2s01') || ' | ' || zz.q($q$select trim_scale(sum(amount)) from public.payments where id like 'click_c2s01:s:%'$q$) || ' | '
  || zz.q($q$select trim_scale(sum("fromCash")) from public.payment_allocations where split_part("paymentId", ':s:', 1) = 'click_c2s01'$q$),
  '^true \| split:click:1000000.4:- \| 1000000.4 \| 1000000.4$');
select zz.chk('E03 bosh kitob: bo''lingan to''lov taqsimoti mos — «pay_alloc_mismatch» yo''q, o''quvchilar bo''yicha 4010',
  zz.q($q$select app.fin_gl_sync('test', 'U_ACC', false) ->> 'failed'$q$) || ' | '
  || zz.q($q$select coalesce(string_agg(kind, ','), '-') from public.gl_sync_problems where "resolvedAt" is null and "sourceId" = 'click_c2s01'$q$) || ' | '
  || zz.q($q$select string_agg((l.analytics ->> 'S') || '=' || trim_scale(l.credit), ',' order by l.analytics ->> 'S') from public.gl_lines l join public.gl_entries e on e.id = l."entryId"
            where l.account = '4010' and l.credit > 0 and l.analytics ->> 'PAY' = 'click_c2s01'$q$),
  '^0 \| - \| T-G=500000,T-H=500000.4$');

-- ===== (F) R4-5: bo'lish yopilgan davr qulfini tekshiradi =====
select zz.clock('2027-02-03 10:00+05');
select zz.chk('F01 Direktor yanvarni yopdi (31.01 gacha)', zz.js(zz.as('U_DIR', $q$select public.fin_period_lock('2027-01-31', 'Yanvar yopildi; biriktirilmagan: 2 ta')::text$q$)) ->> 'lockedThrough', '^2027-01-31$');
select zz.chk('F02 yopilgan davr (20.01) tushumini biriktirish ham, BO''LISH ham — rad (fin:locked); hech narsa yozilmadi',
  zz.as('U_KAS', $q$select public.assign_payment('click_c2s02','T-Y')::text$q$) || ' | '
  || zz.as('U_KAS', $q$select public.split_payment('click_c2s03','click','[{"sid":"T-Y","amount":300000},{"sid":"T-Z","amount":300000}]')::text$q$) || ' | '
  || zz.p('click_c2s03') || ' | ' || zz.q($q$select count(*) from public.payments where id like 'click_c2s03:s:%'$q$) || ' | ' || zz.inv('T-Y__2027-01') || ' ' || zz.inv('T-Z__2027-01'),
  '^ERR 42501 \[fin:locked\].* \| ERR 42501 \[fin:locked\] To‘lov \(20\.01\.2027 kuni\) yopilgan davrga tegishli.* \| unmatched:click:600000:- \| 0 \| T-Y__2027-01=pending:0/1000000 T-Z__2027-01=pending:0/1000000$');
select zz.chk('F03 Direktor davrni sababi bilan qayta ochgach — bo''lish o''tadi',
  left(zz.as('U_DIR', $q$select public.fin_period_lock('2026-12-31', 'Sinov: yanvar tushumi biriktiriladi')::text$q$), 0)
  || zz.jf(zz.as('U_KAS', $q$select public.split_payment('click_c2s03','click','[{"sid":"T-Y","amount":300000},{"sid":"T-Z","amount":300000}]')::text$q$), 'ok') || ' | '
  || zz.inv('T-Y__2027-01') || ' ' || zz.inv('T-Z__2027-01'),
  '^true \| T-Y__2027-01=partial:300000/1000000 T-Z__2027-01=partial:300000/1000000$');

select case when ok then 'PASS' else 'FAIL' end || ' | ' || name || case when ok then '' else ' | got=' || got || ' | want~' || pat end from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || ' PASS / ' || count(*) filter (where not ok) || ' FAIL' from zz.res;
rollback;
