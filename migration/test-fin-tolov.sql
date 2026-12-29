-- =====================================================================
-- test-fin-tolov.sql — to'lov yordamchi funksiyalari sinovi:
--   (A) split_payment: o'quvchi topilmasa — rad, hech narsa yozilmaydi; to'g'ri bo'lish avvalgidek;
--   (B) adjust_credit: yaroqsiz (NaN, cheksiz) va haddan katta summa — rad;
--   (C) reattribute_avans: 0,5 so'mgacha farqda boridan ortig'i ko'chmaydi — manba avansi manfiyga tushmaydi;
--   (D) fin_pay_checked: faqat Direktor, faqat solishtirish ro'yxatidagi yozuv; pul, holat va kun o'zgarmaydi;
--   (E) kassa_doc_approve: 2-ro'yxatdagi YAGONA faol xodim yozgan so'rovni Direktor tasdiqlaydi; boshqa holatlarda avvalgi qoida.
--   Har chaqiruv haqiqiy rol bilan (authenticated + JWT sub).
--   Migratsiya EMAS (run-all.sql'da yo'q). FAQAT BO'SH sinov bazasida, kanonik zanjirdan keyin:
--     bash migration/chain.sh --no-lock-timeout | psql -d sinov -q && psql -d sinov -X -f migration/test-fin-tolov.sql
--   Hamma narsa BITTA tranzaksiyada va oxirida ROLLBACK. Ismlar to'qima. Natija: har tekshiruv PASS/FAIL + JAMI.
-- =====================================================================
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
begin;
do $g$ begin
  if exists (select 1 from public.students) then
    raise exception 'test-fin-tolov.sql: o''quvchilar jadvali bo''sh emas — faqat bo''sh sinov bazasida ishga tushiring';
  end if;
end $g$;
create schema if not exists zz;
create or replace function zz.as(p_uid text, p_q text) returns text language plpgsql as $$
declare r text; v_hint text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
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
-- to'lov yozuvi holati (alohida funksiya: chaqiruv natijasi shu so'rovning o'zida ko'rinsin)
create or replace function zz.py(p text, p_old jsonb default null) returns text language sql as $$
  select status || ':' || trim_scale(amount) || ':' || coalesce(raw ->> 'checkedBy', '-') || ':' || coalesce(raw ->> 'mode', '-') || ':' || (raw ? 'checkedAt')
         || ':' || coalesce(((to_jsonb(x) - 'raw') = p_old)::text, '-') from public.payments x where id = p $$;
create or replace function zz.cr(p text) returns text language sql as $$ select coalesce((select trim_scale(credit)::text from public.student_credit where id = p), '-') $$;

set local session_replication_role = replica;
insert into public.users (id, email, role, status, "extraRoles", "staffRefType", "staffRefId") values
  ('U_DIR','d@x','director','active','[]','staff','stD'), ('U_FM','f@x','finance_mgr','active','[]','staff','st2'), ('U_KAS','k@x','kassir','active','[]',null,null),
  ('U_ACC','a@x','accountant','blocked','[]',null,null)
on conflict (id) do update set role = excluded.role, status = excluded.status;
insert into public.staff (id, "staffId", name, position) values ('stD','IQX-T1','Sinov Direktor','Direktor'), ('st2','IQX-T2','Sinov Moliya','Moliya'), ('st3','IQX-T3','Sinov Xodim','Xodim');
insert into public.students (id, "studentId", name, grade, "classLetter", lang, "payStatus", "order", pauses) values
  ('s1','T-1','Sinov A',5,'A','uz','',1,'[]'), ('s2','T-2','Sinov B',5,'A','uz','',2,'[]'), ('s3',null,'Sinov C',5,'A','uz','',3,'[]');
insert into public.student_private (id, "fatherName", "parentPhone") values ('s1','Sinov Karim','998000002201'), ('s2','Sinov Karim','998000002201');   -- aka-uka: umumiy telefon va ota ismi (avans ko'chirish sharti)
insert into public.payments (id, "studentId", provider, amount, status, raw, "createdAt", matched) values
  ('click_u1','','click',300000,'unmatched','{"mode":"freeform"}',now(),false), ('click_u2','','click',300000,'unmatched','{"mode":"freeform"}',now(),false),
  ('click_p1','T-1','click',500000,'prepared','{"mode":"precise"}',now() - interval '3 hours',true),
  ('click_d1','T-1','click',500000,'paid','{"mode":"precise"}',now() - interval '3 hours',true),
  ('click_d2','T-1','click',400000,'paid','{"mode":"precise","lateCancelAt":"2026-12-01T10:00:00Z"}',now() - interval '40 days',true);
insert into public.student_credit (id, "studentId", credit) values ('T-1','T-1',100000.4), ('T-2','T-2',0);
set local session_replication_role = origin;

-- ---------- (A) ----------
select zz.chk('A1 bo''lish: o''quvchi topilmadi — rad', zz.as('U_KAS', $q$select public.split_payment('click_u1','click','[{"sid":"T-1","amount":100000},{"sid":"ZZZ-9","amount":200000}]')::text$q$),
  '"ok": false.*"reason": "student-notfound"');
select zz.chk('A2 rad etilganda hech narsa yozilmadi', (select status from public.payments where id = 'click_u1') || '/' || zz.cr('ZZZ-9') || '/' || zz.cr('T-1')
  || '/' || (select count(*) from public.payments where id like 'click_u1:s:%'), '^unmatched/-/100000\.4/0$');
select zz.chk('A3 to''g''ri bo''lish — avvalgidek (kartada studentId bo''sh bo''lsa — yozuv kaliti)',
  zz.as('U_KAS', $q$select (public.split_payment('click_u2','click','[{"sid":"s2","amount":100000},{"sid":"s3","amount":200000}]') ->> 'ok')$q$)
  || '/' || split_part(zz.py('click_u2'), ':', 1) || '/' || zz.cr('T-2') || '/' || zz.cr('s3'), '^true/split/100000/200000$');

-- ---------- (B) ----------
select zz.chk('B1 avansni tuzatish: ' || v || ' — rad', zz.as('U_DIR', format('select public.adjust_credit(%L, %L::numeric, %L, %L)::text', 'T-1', v, 'sinov', 'b1-' || v)) || '/' || zz.cr('T-1'),
  '"ok": false.*"reason": "(bad-amount|neg)".*/100000\.4$') from unnest(array['NaN','Infinity','-Infinity','1e15']) v;
select zz.chk('B2 oddiy tuzatish — ishlaydi', zz.as('U_DIR', $q$select (public.adjust_credit('T-2', 150000, 'sinov', 'b2') ->> 'ok')$q$) || '/' || zz.cr('T-2'), '^true/150000$');

-- ---------- (C) ----------
select zz.chk('C1 avans ko''chirish: 0,4 so''m ortiq so''ralsa — bori ko''chadi, manba 0 da', zz.as('U_FM', $q$select (public.reattribute_avans('T-1','T-2',100000.8,'sinov','c1') ->> 'ok')$q$)
  || '/' || zz.cr('T-1') || '/' || zz.cr('T-2'), '^true/0/250000\.4$');
select zz.chk('C2 avans yo''q — 0,4 so''m ham ko''chmaydi', zz.as('U_FM', $q$select public.reattribute_avans('T-1','T-2',0.4,'sinov','c2')::text$q$) || '/' || zz.cr('T-1'), '"reason": "insufficient".*/0$');

-- ---------- (D) ----------
select zz.chk('D1 «✓ Solishtirildi» — kassir va Moliya menejeriga yo''q', zz.as('U_KAS', $q$select public.fin_pay_checked('click_p1')::text$q$) || '|' || zz.as('U_FM', $q$select public.fin_pay_checked('click_p1')::text$q$),
  '^ERR 42501.*\|ERR 42501');
select to_jsonb(p) - 'raw' as d_old from public.payments p where id = 'click_p1' \gset
select zz.chk('D2 yakunlanmagan to''lov: faqat belgi yozildi', zz.as('U_DIR', $q$select public.fin_pay_checked('click_p1')::text$q$) || '/'
  || zz.py('click_p1', :'d_old'::jsonb), '"ok": true.*/prepared:500000:U_DIR:precise:true:true$');
select zz.chk('D3 oddiy yakunlangan to''lov — ro''yxatda emas', zz.as('U_DIR', $q$select public.fin_pay_checked('click_d1')::text$q$), '^ERR 22023 \[pay:not_check\]');
select zz.chk('D4 kech bekor belgisi bor yakunlangan to''lov — belgilanadi, holat o''zgarmaydi', zz.as('U_DIR', $q$select public.fin_pay_checked('click_d2')::text$q$)
  || '/' || zz.py('click_d2'), '"ok": true.*/paid:400000:U_DIR:precise:true:-$');
select zz.chk('D5 to''g''ridan-to''g''ri yozuv jurnaliga tushmaydi', (select count(*)::text from public.fin_direct_log where row_id in ('click_p1', 'click_d2')), '^0$');

-- ---------- (E) ----------
create or replace function zz.doc(p_id text, p_req text, p_ptype text, p_party text, p_dir boolean default false) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  insert into public.cash_docs (id, desk, form, op, status, amount, "partyType", "partyId", "needsList2", "needsDirector", "requestedBy", "clientRef")
    values (p_id, 'main', 'KO2', 'out_expense', 'draft', 100000, p_ptype, p_party, true, p_dir, p_req, p_id);
  set local session_replication_role = origin;
end $$;
create or replace function zz.appr(p_uid text, p_id text) returns text language sql as $$ select zz.as(p_uid, format('select public.kassa_doc_approve(%L)::text', p_id)) $$;
create or replace function zz.st(p_id text) returns text language sql as $$
  select status || ':' || coalesce("approvedBy", '-') || ':' || coalesce("dirApprovedBy", '-') from public.cash_docs where id = p_id $$;
select zz.doc('e1','U_FM','counterparty','cp1'), zz.doc('e2','U_FM','counterparty','cp1',true), zz.doc('e3','U_KAS','counterparty','cp1'), zz.doc('e4','U_FM','employee','staff:stD'),
       zz.doc('e5','U_FM','counterparty','cp1'), zz.doc('e6','U_DIR','counterparty','cp1');
select zz.chk('E1 yagona Moliya menejeri o''z so''rovini tasdiqlay olmaydi', zz.appr('U_FM','e1') || '/' || zz.st('e1'), '^ERR 42501 \[kassa:self_approve\].*/draft:-:-$');
select zz.chk('E2 uni Direktor tasdiqlaydi (2-ro''yxatda boshqa faol xodim yo''q)', left(zz.appr('U_DIR','e1'), 1) || '/' || zz.st('e1'), '^\{/approved:U_DIR:-$');
select zz.chk('E3 Direktor tasdig''i ham kerak bo''lsa — bir tasdiq bilan', left(zz.appr('U_DIR','e2'), 1) || '/' || zz.st('e2'), '^\{/approved:U_DIR:U_DIR$');
select zz.chk('E4 kassir so''rovi — Moliya menejeri tasdiqlaydi, Direktor emas (avvalgidek)', zz.appr('U_DIR','e3') || '/' || left(zz.appr('U_FM','e3'), 1) || '/' || zz.st('e3'), '^ERR 42501 \[kassa:no_approval\].*/\{/approved:U_FM:-$');
select zz.chk('E5 Direktorning o''z kartasiga beriladigan pul — bu yo''l bilan emas', zz.appr('U_DIR','e4') || '/' || zz.st('e4'), '^ERR 42501 \[kassa:no_approval\].*/draft:-:-$');
select zz.chk('E6 Direktor o''zi so''ragan — o''zi tasdiqlamaydi; sahifa uchun belgi (l2Solo) faqat Direktorga',
  zz.appr('U_DIR','e6') || '|' || zz.as('U_DIR', $q$select public.kassa_state('main') #>> '{me,l2Solo}'$q$) || '|' || zz.as('U_FM', $q$select public.kassa_state('main') #>> '{me,l2Solo}'$q$), '^ERR 42501.*\|U_FM\|<null>$');
update public.users set status = 'active' where id = 'U_ACC';
select zz.chk('E7 ikkinchi faol xodim bor — Direktor emas, buxgalter tasdiqlaydi (avvalgidek)',
  zz.appr('U_DIR','e5') || '/' || left(zz.appr('U_ACC','e5'), 1) || '/' || zz.st('e5') || '|' || zz.as('U_DIR', $q$select public.kassa_state('main') #>> '{me,l2Solo}'$q$), '^ERR 42501 \[kassa:no_approval\].*/\{/approved:U_ACC:-\|<null>$');

-- ---------- Natija ----------
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  (olindi: ' || coalesce(left(got, 400), '<null>') || ' ; kutilgan: ' || pat || ')' end
  from zz.res order by n;
select 'JAMI: ' || count(*) filter (where ok) || '/' || count(*) || ' o''tdi' from zz.res;
rollback;
