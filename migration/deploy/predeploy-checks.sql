-- =====================================================================
-- Deploy'dan OLDINGI ma'lumot tekshiruvi — FAQAT O'QIYDI (bazaga hech narsa yozmaydi).
--   Ishlatish (VPS):
--     sudo docker exec -i supabase-db psql -U postgres -d postgres -X -P pager=off < ~/iqror-repo/migration/deploy/predeploy-checks.sql
--   (migration/deploy/full-deploy.sh buni o'zi ishga tushiradi.) Bo'sh jadval = muammo yo'q.
--   Chiqishda ISM YO'Q (faqat ID va sonlar): u deploy logida va terminalda qoladi. Ismini ID bo'yicha admin paneldan toping.
--   Eski sxemada (masalan child_claims.status hali yo'q) ayrim band ERROR berishi mumkin — keyingi bandlar baribir ishlaydi.
-- =====================================================================
\set QUIET on
set default_transaction_read_only = on;
\pset footer off
-- Kanonik o'qituvchi/xodim ID'si (deploy'dagi app.pid_key bilan AYNAN bir xil — eski bazada funksiya hali yo'q): ko'rinmas format
--   belgilari (:'pidcf' — zero-width, bidi, soft hyphen, BOM) hamma joydan, keyin chetidagi bo'shliqlar (:'pidws' — JavaScript trim()
--   to'plami: tab, NBSP …) olinadi, katta harf — faqat a–z (translate; locale'ga bog'liq emas).
\set pidcf '[\\u00ad\\u061c\\u180e\\u200b-\\u200f\\u202a-\\u202e\\u2060-\\u2064\\u2066-\\u206f\\ufeff]'
\set pidws '^[ \\t\\n\\v\\f\\r\\u00a0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000\\ufeff]+|[ \\t\\n\\v\\f\\r\\u00a0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000\\ufeff]+$'
\echo '== 1) Import to''qnashuvi: o''quvchining studentId''si BOSHQA o''quvchining id/studentId''siga teng (yoki doc id''si boshqa o''quvchining studentId''si) (deploy bunday o''quvchining doc-id to''lovlarini KO''CHIRMAYDI — qo''lda hal qiling: kalitni noyob qiling yoki ataylab birlashtiring)'
select s.id, s."studentId",
       (select string_agg(t.id, ', ') from public.students t
         where t.id <> s.id and (t.id = s."studentId" or t."studentId" = s."studentId" or t."studentId" = s.id)) as toqnashadi,
       (select count(*) from public.payments p where p."studentId" = s.id) as doc_id_tolovlar
  from public.students s
 where coalesce(s."studentId", '') <> '' and s."studentId" <> s.id
   and exists (select 1 from public.students t where t.id <> s.id and (t.id = s."studentId" or t."studentId" = s."studentId" or t."studentId" = s.id));
\echo '== 2) Chetida bo''sh joy yoki ko''rinmas / ASCII bo''lmagan belgi (tab, NBSP, zero-width …; quote_literal''da ko''rinmasligi mumkin) bor kalitlar (o''quvchi studentId''sini deploy''dan keyin ilovada tuzatib bo''lmaydi — faqat SQL; o''qituvchi/xodim ID''si chetidagi bo''shliqlarsiz, katta harf bilan solishtiriladi)'
select 'students' as jadval, id, quote_literal("studentId") as kalit from public.students where "studentId" <> btrim("studentId") or "studentId" !~ '^[ -~]*$'
union all select 'teachers', id, quote_literal("teacherId") from public.teachers where "teacherId" <> btrim("teacherId") or "teacherId" !~ '^[ -~]*$'
union all select 'staff', id, quote_literal("staffId") from public.staff where "staffId" <> btrim("staffId") or "staffId" !~ '^[ -~]*$'
order by 1, 2;
\echo '== 3) Takroriy o''qituvchi/xodim ID''lari (o''qituvchi+xodim BITTA nomlar fazosida; kanonik — bo''shliqsiz, katta harf — bo''yicha): bu odamlarga maosh/avans berish BLOKLANGAN — kartochkada «Yangi noyob ID berish» bilan bir martalik tuzating (prefiksi jadvalga mos egasi — IQT- o''qituvchi / IQX- xodim — ID''ni saqlaydi; ID''lar pasport kabi o''zgarmaydi)'
with k as (select 'teachers' coll, id, coalesce(nullif("teacherId", ''), id) as raw from public.teachers
           union all select 'staff', id, coalesce(nullif("staffId", ''), id) from public.staff),
     g as (select translate(regexp_replace(regexp_replace(raw, :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') as maosh_kaliti, count(*) as egalari,
                  string_agg(coll || ':' || id || ' raw=' || quote_literal(raw), '; ' order by coll, id) as kimlar
             from k group by 1 having count(*) > 1)
select g.*, (select count(*) from public.salary_payments sp where translate(regexp_replace(regexp_replace(sp."teacherId", :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') = g.maosh_kaliti) as maosh_qatorlari,
            (select count(*) from public.staff_advances sa where translate(regexp_replace(regexp_replace(sa."teacherId", :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') = g.maosh_kaliti) as avans_qatorlari
  from g order by 1;
\echo '== 4) Hozirgi o''qituvchi/xodimga tegishli bo''lmagan kalitdagi maosh tarixi (o''chirilganlar; kichik harf/bo''sh joy variantlari) — ma''lumot uchun'
with keys as (select coalesce(nullif("teacherId", ''), id) k from public.teachers union all select coalesce(nullif("staffId", ''), id) from public.staff)
select 'salary_payments' jadval, quote_literal("teacherId") kalit, count(*) from public.salary_payments where coalesce("teacherId", '') <> '' and "teacherId" not in (select k from keys) group by 2
union all
select 'staff_advances', quote_literal("teacherId"), count(*) from public.staff_advances where coalesce("teacherId", '') <> '' and "teacherId" not in (select k from keys) group by 2
order by 1, 2;
-- Moliyaviy yozuvi yoki ota-ona bog'lanishi bor arvoh kodni deploy o'chirmaydi. Ro'yxat app.student_code_refs (student-ids.sql) bilan BIR XIL
--   (bu tekshiruv deploydan OLDIN ishlaydi — funksiya hali yo'q yoki eski bo'lishi mumkin); bazada yo'q jadval / ustun o'tkazib yuboriladi.
select coalesce(string_agg(format('select %L::text as tbl, %I::text as id from public.%I', x.tbl, x.col, x.tbl), ' union all '),
                'select null::text as tbl, null::text as id') as kod_havolalari
  from (values
      -- <kod-havolalari>
      ('invoices', 'studentId'), ('payments', 'studentId'), ('applied_payments', 'studentId'),
      ('student_credit', 'id'), ('student_credit', 'studentId'), ('credit_ledger', 'studentId'),
      ('refunds', 'studentId'), ('payment_allocations', 'studentId'), ('cash_docs', 'partyId'),
      ('discount_requests', 'studentId'), ('monitoring_bonus', 'studentId'),
      ('referral_ledger', 'id'), ('referral_ledger', 'referrerId'),
      ('referral_requests', 'id'), ('referral_requests', 'referrerId'),
      ('pay_notes', 'id'), ('child_claims', 'studentId'), ('child_claim_attempts', 'studentId')
      -- </kod-havolalari>
    ) as x(tbl, col)
  join information_schema.columns c on c.table_schema = 'public' and c.table_name = x.tbl and c.column_name = x.col \gset
\echo '== 5) O''quvchisiz («arvoh») kodlar — kalit hech qaysi o''quvchining id/studentId''si emas (zararsiz): deploy faqat moliyaviy yozuvi / ota-ona bog''lanishi YO''Qlarini va faqat arvohlar <= max(5, 20%) bo''lsa o''chiradi; ko''p bo''lsa yoki yozuvi borlari qolsa — deploy chiqishida ⚠️ qatori (migration/deploy/README.md «Arvoh kodlar»)'
with g as (select sc.id, exists (select 1 from (:kod_havolalari) h where h.id = sc.id and sc.id <> '') as yozuvli from public.student_codes sc
            where not exists (select 1 from public.students s where s.id = sc.id or s."studentId" = sc.id)),
     n as (select count(*) as arvohlar, count(*) filter (where yozuvli) as yozuvli, (select count(*) from public.student_codes) as jami_kodlar from g)
select arvohlar, yozuvli as shundan_yozuvi_bor, jami_kodlar,
       case when arvohlar = 0 then 'hech narsa'
            when arvohlar > greatest(5, jami_kodlar / 5) or not exists (select 1 from public.students) then 'avtomatik o''chirilMAYDI (deploy ⚠️ ko''rsatadi)'
            when arvohlar = yozuvli then 'hech narsa (yozuvi borlar QOLADI — deploy ⚠️ ko''rsatadi)'
            when yozuvli > 0 then 'deploy ' || (arvohlar - yozuvli) || ' tasini O''CHIRADI, yozuvi bor ' || yozuvli || ' tasi QOLADI'
            else 'deploy O''CHIRADI' end as deploy_amali
  from n;
\echo '== 5b) Moliyaviy yozuvi yoki ota-ona bog''lanishi bor arvoh kodlar (deploy ularni o''chirMAYDI; buxgalter ko''rib chiqsin). Bo''sh jadval = yo''q'
select sc.id, string_agg(distinct h.tbl, ', ') as qayerda from public.student_codes sc join (:kod_havolalari) h on h.id = sc.id
 where sc.id <> '' and not exists (select 1 from public.students s where s.id = sc.id or s."studentId" = sc.id)
 group by sc.id order by sc.id;
\echo '== 6) Ota-ona bog''lanishlari holati: «active» bo''lmaganlari deploy''dan keyin farzand ma''lumotini KO''RMAYDI'
select coalesce(nullif(status, ''), '(bo''sh = active)') as holat, count(*) from public.child_claims group by 1 order by 1;
\echo '== 7) Deploy qayta yozadigan ma''lumot (rejali tenglashlar)'
select 'to''lovlar: doc id -> studentId' as nima, count(*) from public.payments p join public.students s on p."studentId" = s.id
 where coalesce(s."studentId", '') <> '' and s."studentId" <> s.id
   and not exists (select 1 from public.students t where t.id <> s.id and (t.id = s."studentId" or t."studentId" = s."studentId" or t."studentId" = s.id))
union all
select 'qaytarishlar: doc id -> studentId', count(*) from public.refunds r join public.students s on r."studentId" = s.id
 where coalesce(s."studentId", '') <> '' and s."studentId" <> s.id
   and not exists (select 1 from public.students t where t.id <> s.id and (t.id = s."studentId" or t."studentId" = s."studentId" or t."studentId" = s.id))
union all
select '«Davomat %» qayta hisoblanadigan o''quvchilar', count(*) from public.students s
  join (select a."studentId" sid,
               round(100.0 * count(*) filter (where coalesce(e.v, '') in ('present', 'late'))
                     / nullif(count(*) filter (where coalesce(e.v, '') not in ('sick', 'excused')), 0))::int pct
          from public.attendance a cross join lateral jsonb_each_text(case when jsonb_typeof(a.days) = 'object' then a.days else '{}'::jsonb end) e(k, v)
         where coalesce(a."studentId", '') <> '' group by 1) x
    on (s."studentId" = x.sid or (coalesce(s."studentId", '') = '' and s.id = x.sid))
 where x.pct is not null and s.attendance is distinct from x.pct;
\echo '== 8) Deploy''ni to''sib qo''yishi mumkin bo''lgan ulanishlar (lock_timeout 20 s) — deploy oldidan bo''sh bo''lishi kerak'
select pid, usename, application_name, state, now() - xact_start as yoshi, left(query, 80) as sorov
  from pg_stat_activity
 where datname = current_database() and pid <> pg_backend_pid() and xact_start is not null and now() - xact_start > interval '5 seconds'
 order by xact_start;
\echo '== 9) O''qituvchi/xodim ID reyestri (payroll_ids): deploy shu ID''larni «hech qachon qayta berilmaydi» deb yozadi — o''chirilgan xodimlarniki (tarix / bog''langan login yorlig''i). Juda katta yoki g''alati raqam (masalan IQT-999999999) bo''lsa — deploy''dan OLDIN manbasini tekshiring: u yangi ID chegarasini abadiy ko''taradi'
select translate(regexp_replace(regexp_replace(h.k, :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') as id, string_agg(distinct h.src, ', ') as qayerdan
  from (select "teacherId" k, 'maosh' src from public.salary_payments
        union all select "teacherId", 'avans' from public.staff_advances
        union all select "teacherId", 'xodim farzandi' from public.student_private
        union all select "staffCode", 'login yorlig''i (users.staffCode)' from public.users
         where "staffRefType" in ('teacher', 'staff') and coalesce("staffRefId", '') <> '') h
 where translate(regexp_replace(regexp_replace(coalesce(h.k, ''), :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') <> ''
   and not exists (select 1 from public.teachers t where t.id = h.k or translate(regexp_replace(regexp_replace(t."teacherId", :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') = translate(regexp_replace(regexp_replace(h.k, :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'))
   and not exists (select 1 from public.staff s where s.id = h.k or translate(regexp_replace(regexp_replace(s."staffId", :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') = translate(regexp_replace(regexp_replace(h.k, :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'))
 group by 1 order by 1;
select coalesce(to_regclass('public.payroll_ids') is not null, false) as has_reg \gset
\if :has_reg
\echo '== 10) Reyestrda YO''Q joriy ID (trigger o''chirilgan / SQL bilan chetlab o''tilgan) — deploy to''ldiradi'
select coll, id, quote_literal(k) as kalit
  from (select 'teachers' coll, id, "teacherId" k from public.teachers union all select 'staff', id, "staffId" from public.staff) x
 where translate(regexp_replace(regexp_replace(coalesce(k, ''), :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') <> ''
   and not exists (select 1 from public.payroll_ids p where p.id = translate(regexp_replace(regexp_replace(x.k, :'pidcf', '', 'g'), :'pidws', '', 'g'), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'))
 order by 1, 2;
\endif
\echo '== 11) D6 — ommaviy saytni yopish (ma''lumot uchun): deploy ommaviy o''quvchi ro''yxatini (students_public) O''CHIRADI; saytdagi ismli yutuqlar va rozilik belgisiz sharhlardagi ismlar hamda ota-ona rasmlari (havola) avval faqat direktor ko''radigan zaxiraga (public_names_backup) olinib, keyin tozalanadi. Deploydan keyin students_public 0 bo''lishi kerak'
select exists(select 1 from information_schema.columns where table_schema = 'public' and table_name = 'testimonials' and column_name = 'nameConsent') as has_consent \gset
select exists(select 1 from information_schema.columns where table_schema = 'public' and table_name = 'achievements_students' and column_name = 'label') as has_label \gset
select 'students_public ko''rinishi (bor = 1)' as nima, count(*) as soni from pg_views where schemaname = 'public' and viewname = 'students_public'
union all
select 'ismli o''quvchi yutuqlari (ism tozalanadi)', count(*) from public.achievements_students where coalesce(btrim(name), '') <> ''
union all
\if :has_consent
select 'rozilik belgisiz ismli sharhlar (ism tozalanadi)', count(*) from public.testimonials where coalesce(btrim(name), '') <> '' and not "nameConsent"
union all
select 'rozilik belgisiz rasmli sharhlar (ota-ona rasmi havolasi tozalanadi)', count(*) from public.testimonials where coalesce(btrim(photo), '') <> '' and not "nameConsent";
\else
select 'ismli sharhlar (rozilik belgisi hali yo''q — ism tozalanadi)', count(*) from public.testimonials where coalesce(btrim(name), '') <> ''
union all
select 'rasmli sharhlar (rozilik belgisi hali yo''q — ota-ona rasmi havolasi tozalanadi)', count(*) from public.testimonials where coalesce(btrim(photo), '') <> '';
\endif
-- D9 (faqat oylik to'lov): bazadagi FAQ / narx rejalarini deploy O'ZGARTIRMAYDI — direktor admin panelda tahrirlaydi
--   yoki o'chiradi (JORIY-ETISH-REJA.md, 9-qaror). Sayt va AI yordamchi shu jadvallarni o'qiydi.
\set d9uz 'chorak[a-z]* +to.lov|yillik +to.lov|yarim +yillik|oldindan +to.l|to.lovda +chegirma'
\set d9ru 'поквартальн|годов[а-я]* +оплат|полугодов|предоплат'
\echo '== 12) D9 — bazadagi FAQ va narx rejalarida faqat oylik to''lovga ZID matn (choraklik / yillik / yarim yillik / oldindan to''lov, yillik chegirma): direktor admin panelda («Savol-javob (FAQ)» / «Narxlar (tariflar)» bo''limi) tahrirlaydi yoki o''chiradi — deploy bu matnni o''zgartirmaydi. Bo''sh jadval = yo''q'
select 'faq' as jadval, id, left(coalesce(nullif(q_uz, ''), q_ru, ''), 90) as savol_yoki_reja
  from public.faq where concat_ws(' ', q_uz, a_uz) ~* :'d9uz' or concat_ws(' ', q_ru, a_ru) ~* :'d9ru'
union all
select 'plans', id, left(coalesce(nullif(name_uz, ''), name_ru, ''), 90)
  from public.plans where concat_ws(' ', name_uz, features_uz, price) ~* :'d9uz' or concat_ws(' ', name_ru, features_ru) ~* :'d9ru'
order by 1, 2;
-- Saytdagi «O'quvchi yutuqlari»: koddagi namuna matnidan ko'chib qolgan (to'qima) yozuvlar va deploydan keyin «Kim»siz
--   chiqadigan yozuvlar (ism tozalanadi — «Kim»: masalan «7-sinf o'quvchisi»).
\echo '== 13) D6 — o''quvchi yutuqlari: koddagi namunadan ko''chgan (to''qima) yozuvlar — o''chiring; qolganlariga «Kim»ni (ismsiz, masalan «7-sinf o''quvchisi») to''ldiring (admin panel → «O''quvchi yutuqlari» bo''limi). Bo''sh jadval = yo''q'
with namuna(t) as (values ('Respublika informatika olimpiadasi — oltin medal'), ('Biologiya fan olimpiadasi — kumush medal'),
                          ('IELTS — 8.0 ball'), ('Xalqaro robototexnika musobaqasi — 1-o‘rin'))
select a.id, a.year, left(coalesce(a.text_uz, ''), 70) as matn,
       case when n.t is not null then 'namuna (koddan ko''chgan) — o''chiring' else '«Kim»ni to''ldiring' end as nima
  from public.achievements_students a left join namuna n on n.t = a.text_uz
 where n.t is not null
\if :has_label
    or coalesce(btrim(a.label), '') = ''
\else
    or true
\endif
 order by (n.t is null), a.id;
\echo '== 14) Qiymati noto''g''ri eski yozuvlar — faqat soni (deploy ularni o''zgartirmaydi va ularda to''xtamaydi: boshqa maydonlari tahrirlanaveradi, yangi noto''g''ri qiymat esa yozilmaydi — baza-cheklov.sql). Takror ID / faktura bo''lsa noyoblik qo''yilmaydi. Bo''sh jadval = yo''q'
\set c14day '^\\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\\d|3[01])$'
\set c14mon '^\\d{4}-(0[1-9]|1[0-2])$'
select * from (
  select 'expenses' as jadval, x.nima, count(*) as soni from public.expenses e cross join lateral (values
      ('summasi (manfiy / yaroqsiz)', (e.amount >= 0 and e.amount < 1e12) is false), ('sanasi', coalesce(e.date, '') <> '' and e.date !~ :'c14day'),
      ('oyi', coalesce(e.month, '') <> '' and e.month !~ :'c14mon')) x(nima, yomon) where x.yomon group by 2
  union all
  select 'refunds', x.nima, count(*) from public.refunds r cross join lateral (values
      ('summasi (manfiy / nol / yaroqsiz)', (r.amount > 0 and r.amount < 1e12) is false), ('oyi', coalesce(r.month, '') <> '' and r.month !~ :'c14mon')) x(nima, yomon) where x.yomon group by 2
  union all
  select 'invoices', x.nima, count(*) from public.invoices i cross join lateral (values
      ('summasi (manfiy / yaroqsiz)', (i.amount >= 0 and i.amount < 1e12) is false or (i."paidAmount" < 1e12) is false),
      ('holati', coalesce(i.status, '') not in ('', 'pending', 'unpaid', 'partial', 'paid', 'canceled', 'reversed')),
      ('oyi', i.month is not null and i.month !~ :'c14mon')) x(nima, yomon) where x.yomon group by 2
  union all
  select 'students', 'takror ID (nechta ID)', count(*) from (select 1 from public.students where coalesce("studentId", '') <> '' group by "studentId" having count(*) > 1) d having count(*) > 0
  union all
  select 'invoices', 'bitta o''quvchi-oyda bittadan ko''p amaldagi faktura (nechta o''quvchi-oy)', count(*) from (
      select 1 from public.invoices where coalesce("studentId", '') <> '' and coalesce(month, '') <> '' and coalesce(status, '') not in ('canceled', 'reversed')
       group by "studentId", month having count(*) > 1) d having count(*) > 0) t
 order by 1, 2;
