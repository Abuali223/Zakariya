\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-period.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- fin-period.sql — MOLIYA ISH REJASI, 1a-BOSQICH (F1.16): DAVR SURATI VA YOPILGAN DAVR QULFI (CT-27, CT-01).
--   fin_snapshots (kassa.sql)   — davr oxiridagi holat surati (31-dekabr — yillik; oy oxiri; qo'lda): o'quvchilar bo'yicha
--                                 qarzdorlik va avanslar, aniqlanmagan tushumlar, kassa qoldig'i, hujjat hisoblagichlari,
--                                 to'lanmagan ish haqi, berilishi kerak bo'lgan qaytarishlar. O'zgarmaydi (faqat qo'shiladi),
--                                 SHA-256 xeshi bilan — keyin bosh kitobning boshlang'ich qoldig'i shundan tekshiriladi (F4.4).
--   fin_snapshot_take(p)        — suratni olish (FAQAT Direktor); xohlasa shu sanagacha davrni yopadi;
--                                 Yopishdan oldin: kassa kunlari yopilgan, boshlangan oylik vedomost tasdiqlangan, biriktirilmagan to'lovlar soni va
--                                 jami Direktorga ko'rsatilib tasdiqlangan (app.fin_lock_ready / fin_lock_pay_ready / fin_lock_unmatched_ok);
--   fin_snapshots_list() / fin_snapshot_get(id) — ro'yxat va to'liq surat (xeshi qayta hisoblanib tekshiriladi; ismlar — faqat Direktorga);
--   fin_period_lock(date, note) — davr qulfi: shu sanagacha (shu kun ham) pul yozuvlari kiritilmaydi va o'zgartirilmaydi
--                                 (42501; server — webhook'lar — mustasno). Orqaga surish — faqat sabab bilan.
--   Qulf qamrovi (1a): to'lovlar (yangi yozuvning kassa kuni; mavjud to'lovning kuni, summasi, kanali, bekor qilinishi; tushumga
--   kirish-chiqishi — qaytarish, holatni to'g'ridan-to'g'ri o'zgartirish — va hisoblangan to'lovning o'quvchisi, state-1; BIRIKTIRILMAGAN
--   to'lovni o'quvchiga biriktirish va bo'lish — mumkin, reliz 77: pastda app.fin_lock_payments), «Buxgalteriya»
--   xarajatlari, maosh to'lovlari, xodim avanslari (yangi yozuv, o'zgartirish, o'chirish). Kassa hujjatlari doim bugungi kunga yoziladi — ularga qulf kerak emas; lekin:
--   davr faqat shu sanagacha bo'lgan kassa kunlari yopilgan bo'lsa yopiladi (app.fin_lock_ready), yopilgan davrdagi kassa kuni
--   qayta ochilmaydi va birinchi kassa kuni yopilgan davrga qo'yilmaydi (kassa-day.sql: kassa_day_reopen, kassa_opening_set).
--   F2.8 (2-qism, reliz 19): hisob-fakturalar (hisoblanish maydonlari va bekor qilish; to'lov qo'llanishi — yo'q), avans (kredit)
--   harakatlari, qaytarishlar va oylik vedomost ham (pastda: app.fin_lock_invoices / _credit / _refunds / _payroll).
--   HOLAT: run-all.sql'da jonli zanjirda (2026-12-14 dan; docs/moliya/ishga-tushirish.md §3.2).
-- =====================================================================

-- ---------- Jadval ----------
--   public.fin_snapshots kassa.sql da yaratilgan (id, kind, "asOf", payload, hash, note, "createdAt", "createdBy"; faqat qo'shiladi —
--   app.kassa_append_only: o'zgartirish va o'chirish yo'q, yozish faqat funksiya orqali; jadvalni faqat Direktor o'qiydi —
--   2-ro'yxat fin_snapshot_get orqali ismsiz nusxa oladi, FD-28).
--   Bu yerda — qo'shimcha ustunlar: qaysi KUN oxiri holati, shu kun uchun nechanchi surat, kechikib olinganmi.
alter table public.fin_snapshots add column if not exists "asOfDay" date;
alter table public.fin_snapshots add column if not exists version int not null default 1 check (version > 0);
alter table public.fin_snapshots add column if not exists late boolean not null default false;   -- "asOfDay" dan KEYIN olingan: keyingi kunlar harakati aralashgan bo'lishi mumkin
alter table public.fin_snapshots add column if not exists early boolean not null default false;  -- "asOfDay" hali TUGAMASDAN olingan: kunning keyingi yozuvlari suratda yo'q
alter table public.fin_snapshots add column if not exists locked boolean;                        -- olingan paytda davr shu kungacha yopilganmidi (null — bu ustundan oldingi surat)
-- Reliz 77: yopilgan davrda tushgan biriktirilmagan to'lov shu kuni o'quvchiga biriktirilgan (bo'sh — davr yopilmasdan biriktirilgan yoki hali
--   biriktirilmagan). Faqat trigger qo'yadi (app.fin_lock_payments). Yopilgan oy hisobotlari shu belgi bo'yicha o'zgarmaydi: fin-matrix.sql
--   (statiya matritsasi), fin-gl-opening.sql (boshlang'ich qoldiq); bosh kitobda yopilgan oyga baribir yozilmaydi (fin-gl-sync.sql).
alter table public.payments add column if not exists "lateMatchDay" date;
create unique index if not exists fin_snapshots_day_ver on public.fin_snapshots ("asOfDay", version) where "asOfDay" is not null;

-- ---------- Surat mazmuni ----------
--   students       — qarzi (to'liq to'lanmagan fakturasi), kelgusi oy uchun oldindan to'lovi yoki avansi bor o'quvchilar;
--   unmatched      — o'quvchiga biriktirilmagan tushumlar;  cash — kassalar qoldig'i;  counters — hujjat hisoblagichlari;
--   salary         — hali to'lanmagan (yoki ortiqcha to'langan) ish haqi: xodim bo'yicha bitta qator, jami qoldiq (app.salary_owed);
--   refundsPending — Direktor tasdiqlagan, kassadan hali berilmagan qaytarishlar.
--   totals: receivable (shu oygacha bo'lgan fakturalar qarzi — 4010), receivableFuture (kelgusi oylar fakturalari qoldig'i),
--           prepaid (kelgusi oylar fakturalariga to'langan — 6310), credit (avans — 6310), unmatched (6390), cash (5010),
--           salaryPayable (6710), refundsPending.
create or replace function app.fin_snapshot_data(p_as_of date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_m text := to_char(p_as_of, 'YYYY-MM'); v_students jsonb; v_unm jsonb; v_cash jsonb; v_cnt jsonb; v_sal jsonb; v_ref jsonb; v_tot jsonb;
begin
  with inv as (
    select i.id, i."studentId" as sid, coalesce(i.month, '') as month, coalesce(i.amount, 0) as amount, coalesce(i.status, '') as status,
           case when i.status = 'paid' then greatest(coalesce(i."paidAmount", 0), coalesce(i.amount, 0)) else coalesce(i."paidAmount", 0) end as paid
      from public.invoices i
     where coalesce(i.status, '') not in ('canceled', 'reversed') and coalesce(i."studentId", '') <> ''),
  pick as (
    select * from inv where (status <> 'paid' and amount - paid > 0) or (month > v_m and paid > 0)),
  keys as (
    select sid from pick union select c.id from public.student_credit c where coalesce(c.credit, 0) <> 0)
  select coalesce(jsonb_agg(jsonb_build_object(
           'studentId', k.sid,
           'name', coalesce((select st.name from public.students st where st."studentId" = k.sid or st.id = k.sid order by (st."studentId" = k.sid) desc limit 1), ''),
           'credit', coalesce((select c.credit from public.student_credit c where c.id = k.sid), 0),
           'invoices', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'month', p.month, 'amount', p.amount, 'paid', p.paid, 'status', p.status)
                                                 order by p.month, p.id) from pick p where p.sid = k.sid), '[]'::jsonb))
           order by k.sid), '[]'::jsonb)
    into v_students from keys k;
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'provider', coalesce(p.provider, ''), 'amount', coalesce(p.amount, 0),
                                               'day', app.pay_rday(p."createdAt", p."receivedAt", p.raw)) order by p."createdAt", p.id), '[]'::jsonb)
    into v_unm from public.payments p where coalesce(p.status, '') = 'unmatched' and coalesce(p.amount, 0) > 0;
  select coalesce(jsonb_agg(jsonb_build_object('desk', k.id, 'isTest', k."isTest", 'startDay', k."startDay", 'openingAmount', k."openingAmount",
           'lastDay', (select max(d.day) from public.cash_days d where d.desk = k.id),
           -- qayta ishga tushirish tayyorlangan bo'lsa — sanalgan summa (kassa-day.sql: app.kassa_desk_balance)
           'balance', coalesce(app.kassa_desk_balance(k.id), 0)) order by k.id), '[]'::jsonb)
    into v_cash from public.cash_desks k where k.active;
  select coalesce(jsonb_agg(jsonb_build_object('desk', c.desk, 'series', c.series, 'year', c.year, 'lastNo', c."lastNo") order by c.desk, c.series, c.year), '[]'::jsonb)
    into v_cnt from public.doc_counters c;
  -- To'lanmagan ish haqi — xodim bo'yicha bitta qator, jami qoldiq (app.salary_owed, payroll-approval.sql; audit 2026-12-15: avval vedomost
  --   qatorlari bo'yicha qo'shilib, bir xodimning ikki ochiq oyi qoldiqni ikki marta sanardi — 6710 ochilish qoldig'i oshib ketardi).
  select coalesce(jsonb_agg(jsonb_build_object('month', x.month, 'personId', x."personId", 'name', x.name, 'payable', x.payable, 'paid', x.paid, 'due', x.due)
                            order by x.month, x."personId"), '[]'::jsonb)
    into v_sal
    from app.salary_owed(v_m) x
   where x.due <> 0;
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'amount', c.amount, 'party', c."partyName", 'approvedAt', c."dirApprovedAt") order by c."createdAt"), '[]'::jsonb)
    into v_ref from public.cash_docs c where c.op = 'out_refund' and c.status = 'approved';
  v_tot := jsonb_build_object(
    'students', jsonb_array_length(v_students),
    'receivable', coalesce((select sum((i ->> 'amount')::numeric - (i ->> 'paid')::numeric) from jsonb_array_elements(v_students) s, jsonb_array_elements(s -> 'invoices') i
                             where i ->> 'status' <> 'paid' and i ->> 'month' <= v_m), 0),
    'receivableFuture', coalesce((select sum((i ->> 'amount')::numeric - (i ->> 'paid')::numeric) from jsonb_array_elements(v_students) s, jsonb_array_elements(s -> 'invoices') i
                                   where i ->> 'status' <> 'paid' and i ->> 'month' > v_m), 0),
    'prepaid', coalesce((select sum((i ->> 'paid')::numeric) from jsonb_array_elements(v_students) s, jsonb_array_elements(s -> 'invoices') i where i ->> 'month' > v_m), 0),
    'credit', coalesce((select sum((s ->> 'credit')::numeric) from jsonb_array_elements(v_students) s), 0),
    'unmatched', coalesce((select sum((u ->> 'amount')::numeric) from jsonb_array_elements(v_unm) u), 0),
    'unmatchedCount', jsonb_array_length(v_unm),
    'cash', coalesce((select sum((k ->> 'balance')::numeric) from jsonb_array_elements(v_cash) k where not (k ->> 'isTest')::boolean), 0),
    'salaryPayable', coalesce((select sum((x ->> 'due')::numeric) from jsonb_array_elements(v_sal) x), 0),
    'refundsPending', coalesce((select sum((x ->> 'amount')::numeric) from jsonb_array_elements(v_ref) x), 0));
  return jsonb_build_object('asOf', p_as_of, 'month', v_m, 'students', v_students, 'unmatched', v_unm, 'cash', v_cash, 'counters', v_cnt,
                            'salary', v_sal, 'refundsPending', v_ref, 'totals', v_tot);
end $$;
revoke all on function app.fin_snapshot_data(date) from public, anon, authenticated;

-- ---------- Davr qulfi ----------
-- Yozuv sanasi yopilgan davrga tushsa — rad (server / webhook mustasno).
--   Sozlama qatori FOR SHARE (state-7): davr shu payt yopilayotgan bo'lsa (fin_period_lock / fin_snapshot_take qatorni FOR UPDATE bilan
--   ushlab turadi) yozuv u tugaguncha kutadi va YANGI qulf bilan tekshiriladi — aks holda eski qiymat bilan o'tib, yangi yopilgan davrga
--   tushib qolardi. Aksincha, yozuv qulfdan oldin boshlangan bo'lsa — qulf (va surat mazmuni: fin_snapshot_take qatorni suratdan OLDIN
--   oladi) yozuv tugashini kutadi, yozuv suratga kiradi. FOR SHARE faqat VOLATILE funksiyada ishlaydi; chaqiruvchilar — faqat yozuvchi
--   yo'llar (pul jadvallari triggerlari, kassa_opening_set, kassa_day_reopen). Sozlamani o'zgartiruvchilar (FOR UPDATE) kassa qulfini
--   kutmaydi — o'zaro qulflanish (deadlock) yo'q (kassa.sql: QULF TARTIBI; kassa-day.sql: app.kassa_golive_guard).
create or replace function app.fin_lock_check(p_day date, p_what text) returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_lock date;
begin
  if p_day is null or app.is_system() then return; end if;
  select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main' for share;
  if v_lock is not null and p_day <= v_lock then
    raise exception '%: % — yopilgan davr (% gacha yopilgan). Sana % dan keyin bo''lishi kerak; yopilgan davrni faqat Direktor qayta ochadi',
      coalesce(p_what, 'Yozuv'), to_char(p_day, 'DD.MM.YYYY'), to_char(v_lock, 'DD.MM.YYYY'), to_char(v_lock, 'DD.MM.YYYY')
      using errcode = '42501', hint = 'fin:locked';
  end if;
end $$;
revoke all on function app.fin_lock_check(date, text) from public, anon, authenticated;

-- Matn ko'rinishidagi sana ('YYYY-MM-DD') — xavfsiz o'qish.
create or replace function app.fin_text_day(p text) returns date
language plpgsql immutable set search_path = public, app, pg_temp as $$
begin
  if p is null or p !~ '^\d{4}-\d{2}-\d{2}' then return null; end if;
  begin return left(p, 10)::date; exception when others then return null; end;
end $$;
revoke all on function app.fin_text_day(text) from public, anon, authenticated;

-- state-1: mavjud to'lov tushumga kirsa yoki undan chiqsa (app.counts_as_receipt — biriktirilmagan to'lovni qaytarish 'refunded', holatni
--   to'g'ridan-to'g'ri 'reversed' / 'pending' / 'failed' … qilish), yoki biriktirilgan to'lov boshqa o'quvchiga o'tkazilsa — o'sha
--   kun tushumi o'zgaradi (biriktirilmaganini birinchi marta biriktirish — mumkin, app.fin_lock_payments). Kun yopilgan davrda bo'lsa — rad (fin_lock_check bilan bir xil qulf qoidasi; server / webhook mustasno): yopilgan
--   davr jim o'zgarmaydi — kerak bo'lsa Direktor «Davr»da davrni sababi bilan qayta ochadi (fin_period_lock), amaldan keyin qayta yopadi.
--   To'lovlar triggeri va naqd qaytarish so'rovi (kassa-links.sql: kassa_refund_request — biriktirilmagan to'lov) chaqiradi.
create or replace function app.fin_lock_receipt(p_day date) returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_lock date;
begin
  if p_day is null or app.is_system() then return; end if;
  select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main' for share;
  if v_lock is not null and p_day <= v_lock then
    raise exception 'To‘lov (% kuni) yopilgan davrga tegishli (% gacha yopilgan): uning holati yoki o''quvchisi o''zgarsa (qaytarish, bekor qilish, boshqa o''quvchiga o''tkazish) o''sha oy tushumi o''zgaradi. Biriktirilmagan to''lovni o''quvchiga biriktirish mumkin. Kerak bo''lsa Direktor «Davr»da davrni sababi bilan qayta ochadi, amaldan keyin qayta yopadi',
      to_char(p_day, 'DD.MM.YYYY'), to_char(v_lock, 'DD.MM.YYYY') using errcode = '42501', hint = 'fin:locked';
  end if;
end $$;
revoke all on function app.fin_lock_receipt(date) from public, anon, authenticated;

-- To'lovlar: YANGI yozuvning kassa kuni yopilgan davrga tushmasin (qo'lda to'lovda kassir tanlagan «Sana»).
--   Mavjud to'lov holatining tushumga ta'sir qilmaydigan o'zgarishi (bo'lish 'unmatched' → 'split', 'applied' ↔ 'paid' …) — bugungi amal,
--   cheklanmaydi. Lekin to'lovning KUNI (raw.manual / raw.date), SUMMASI yoki KANALI o'zgarsa, yoki yozuv BEKOR qilinsa / bekori
--   qaytarilsa — eski ham, yangi kun ham yopilgan davrga tushmasin (aks holda yopilgan oy tushumi orqaga o'zgarardi yoki yangi kunga
--   yopilgan davr yozuvi «ko'chib» kelardi). state-1: to'lov tushumga kirsa / chiqsa yoki hisoblangan to'lovning o'quvchisi o'zgarsa —
--   ham (app.fin_lock_receipt).
--   Reliz 77 (egasi, 2026-12-31): yopilgan davrda ham BITTA amal ochiq — biriktirilmagan ('unmatched', o'quvchisiz) to'lovni o'quvchiga
--   birinchi marta biriktirish (assign_payment) yoki bo'lish (split_payment). To'lovning kuni, summasi va kanali o'zgarmaydi — o'sha oy tushumi
--   ham; qarz / avansga qo'llanish — bugungi amal. Qator "lateMatchDay" (bugun) bilan belgilanadi. Biriktirilgani keyin boshqa o'quvchiga
--   o'tmaydi, qaytarilmaydi va bekor qilinmaydi (yuqoridagi qoidalar). Kim biriktira oladi — funksiyalarning o'zida, avvalgidek.
--   Mijozning setDoc'i — upsert (INSERT … ON CONFLICT DO UPDATE): mavjud qator uchun taklif qilingan INSERT qatori tekshirilmaydi
--   (createdAt unda — hozirgi payt, raw esa eski: oddiy belgi qo'yish ham «yopilgan davr» bo'lib rad etilardi); o'zgarishni BEFORE
--   UPDATE tarmog'i tekshiradi, oddiy INSERT esa noyoblik xatosi bilan to'xtaydi.
--   F3.1: kassa kuni — yakunlangan payt bo'yicha (app.pay_rday). Yangi qatorning "receivedAt"i shu triggerdan KEYIN qo'yiladi
--   (trg_pay_received — oxirgi BEFORE trigger), shuning uchun u o'sha qoida bilan shu yerda hisoblanadi (app.pay_recv_calc).
create or replace function app.fin_lock_payments() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_new date := app.pay_rday(coalesce(new."createdAt", app.fin_now()), app.pay_recv_calc(new, old), new.raw); v_old date; v_was boolean; v_lock date;
begin
  if tg_op = 'INSERT' then
    if not exists (select 1 from public.payments p where p.id = new.id) then
      perform app.fin_lock_check(v_new, 'To‘lov');
    end if;
  else
    v_old := app.pay_rday(old."createdAt", old."receivedAt", old.raw);
    if v_new is distinct from v_old or new.amount is distinct from old.amount or new.provider is distinct from old.provider
       or (new.status is distinct from old.status and 'canceled' in (coalesce(new.status, ''), coalesce(old.status, ''))) then
      perform app.fin_lock_check(v_old, 'To‘lov');
      perform app.fin_lock_check(v_new, 'To‘lov');
    end if;
    v_was := app.counts_as_receipt(old.id, old.status, old.provider, old.amount);
    -- birinchi marta biriktirish / bo'lish (reliz 77). Qulf qatori FOR SHARE: davr shu payt yopilayotgan bo'lsa — tugashini kutadi
    if v_was and coalesce(old.status, '') = 'unmatched' and coalesce(old."studentId", '') = ''
       and v_new is not distinct from v_old and new.amount is not distinct from old.amount and new.provider is not distinct from old.provider
       and ((new.status = 'applied' and coalesce(new."studentId", '') <> '') or (new.status = 'split' and coalesce(new."studentId", '') = '')) then
      select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main' for share;
      if v_lock is not null and v_old <= v_lock then new."lateMatchDay" := app.fin_today(); end if;
      return new;
    end if;
    if v_was is distinct from app.counts_as_receipt(new.id, new.status, new.provider, new.amount)
       or (v_was and new."studentId" is distinct from old."studentId") then
      perform app.fin_lock_receipt(v_old);
      if v_new is distinct from v_old then perform app.fin_lock_receipt(v_new); end if;
    end if;
  end if;
  return new;
end $$;
revoke all on function app.fin_lock_payments() from public, anon, authenticated;
drop trigger if exists trg_fin_zlock on public.payments;   -- nomi «z» bilan: trg_fin_server_ts dan KEYIN ishlaydi (createdAt serverdan qo'yilgan / tiklangan bo'ladi)
create trigger trg_fin_zlock before insert or update on public.payments for each row execute function app.fin_lock_payments();

-- Xarajat, maosh to'lovi, xodim avansi: yopilgan davr sanasi bilan yangi yozuv ham, o'sha davr yozuvini o'zgartirish / o'chirish ham yo'q.
--   Audit 2026-12-15 (KX-1): hisobotlar (bosh sahifa, A4, matritsa) xarajat va xodim avansini «month» ustuni bo'yicha guruhlaydi, qulf esa
--   faqat «date»ni tekshirardi — {date:'2026-12-15', month:'2026-11'} (bank / karta) yopilgan noyabrni o'zgartirardi, mavjud dekabr yozuvining
--   oyini noyabrga o'zgartirish ham; sanasiz yozuv (date bo'sh — 'payroll__2026-11' kabi) tekshiruvdan butunlay o'tardi. Endi (server / webhook
--   — mustasno, app.is_system):
--   • xarajat: sana to'g'ri bo'lsa oy sanadan olinadi (month := sananing oyi — barcha yozuvchilar shunday yozadi: sahifa, kassa, xarajat
--     hujjati, oylik maosh hisobi qatori 'payroll__YYYY-MM' — sanasi oyning 1-kuni);
--   • xarajat va xodim avansi: eski va yangi OY ham tekshiriladi — oyning oxirgi kuni yopilgan bo'lsa (oylik vedomost qoidasi,
--     app.fin_lock_payroll bilan bir xil) rad. Sanasiz / noto'g'ri sanali yozuv shu tariqa oyi bo'yicha tekshiriladi (sanasiz NAQD yozuvni
--     kassa himoyasi o'zi rad etadi — kassa:cash_date; bu yerda alohida talab qo'yilmaydi). Xodim avansining oyi — vedomost oyi (kassaga
--     qaytgan avans keyingi oy sanasi bilan o'sha oyga yoziladi), shuning uchun sanadan olinmaydi. Maosh to'lovi — faqat sana (noyabr
--     maoshi dekabrda beriladi).
create or replace function app.fin_lock_rows() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_what text := case tg_table_name when 'expenses' then 'Xarajat' when 'salary_payments' then 'Maosh to‘lovi' else 'Xodim avansi' end;
        v_nd date; v_m text;
begin
  if tg_op <> 'DELETE' then
    v_nd := app.fin_text_day(new.date);
    if tg_table_name = 'expenses' and v_nd is not null and not app.is_system() then new.month := to_char(v_nd, 'YYYY-MM'); end if;
  end if;
  if tg_op <> 'INSERT' then perform app.fin_lock_check(app.fin_text_day(old.date), v_what); end if;
  if tg_op <> 'DELETE' then perform app.fin_lock_check(v_nd, v_what); end if;
  if tg_table_name in ('expenses', 'staff_advances') then
    foreach v_m in array array[case when tg_op <> 'INSERT' then left(coalesce(old.month, ''), 7) end, case when tg_op <> 'DELETE' then left(coalesce(new.month, ''), 7) end] loop
      perform app.fin_lock_check((app.fin_text_day(v_m || '-01') + interval '1 month' - interval '1 day')::date, v_what || ' (' || v_m || ' oyi)');
    end loop;
  end if;
  return coalesce(new, old);
end $$;
revoke all on function app.fin_lock_rows() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['expenses', 'salary_payments', 'staff_advances'] loop
    execute format('drop trigger if exists trg_fin_zlock on public.%I', t);
    execute format('create trigger trg_fin_zlock before insert or update or delete on public.%I for each row execute function app.fin_lock_rows()', t);
  end loop;
end $$;

-- ---------- F2.8 (2-qism): barcha pul jadvallari uchun oy qulfi (tizim — server / webhook — mustasno) ----------
--   Yopilgan davr surati (fin_snapshot_data: qarzdorlik, avans, to'lanmagan ish haqi, berilmagan qaytarishlar) keyin jim o'zgarmasin:
--   hisob-fakturalar — hisoblanish kuni oyning 1-kuni (faktura oy boshida hisoblanadi): yopilgan oy fakturasi yozilmaydi va o'chirilmaydi,
--     summasi, chegirmasi, imtiyozi, kasallik ayirmasi, oyi, o'quvchisi, hisoblash oralig'i o'zgarmaydi, bekor qilinmaydi va bekori
--     qaytarilmaydi ('canceled' / 'reversed'). To'lov qo'llanishi (paidAmount, holat to'langan / qisman / kutilmoqda, kanal, to'lov
--     vaqti) — o'sha kungi pul hodisasi (to'lov kuni — o'z qulfi bilan, app.fin_lock_payments): cheklanmaydi;
--   avans (kredit) harakatlari — credit_ledger."at" kuni: foydalanuvchi yozuvida "at" — server vaqti (orqa sana bilan yozib bo'lmaydi;
--     ilgari mijoz o'zi berardi), yopilgan davr yozuvi o'zgarmaydi va o'chirilmaydi;
--   qaytarishlar — refunds."createdAt" kuni (server vaqti, app.fin_server_ts): o'sha davr yozuvining summasi, nishoni, o'quvchisi,
--     oyi, usuli va kassa hujjati o'zgarmaydi, yozuv o'chirilmaydi (ism / izoh — cheklanmaydi);
--   oylik vedomost — hisoblanish kuni oyning oxirgi kuni (ish haqi oy oxirida hisoblanadi): yopilgan oy vedomostini yuborish, tasdiqlash,
--     qaytarish, qayta ochish va qatorlarini o'zgartirish mumkin emas (vedomost davr yopilishidan oldin tasdiqlanadi — oy oxiri
--     ro'yxatida ogohlantirish).
--   Server yo'llari (zanjir / migratsiya, webhook, service_role) — app.is_system(): mustasno (masalan kalitlarni kanonlash, maxfiy
--   kodni yashirish). Foydalanuvchi RPC'lari (security definer bo'lsa ham) — tekshiriladi.
--   Qulf sozlamasi FOR SHARE bilan o'qiladi (state-7, app.fin_lock_check kabi). Xato — 42501, hint 'fin:locked'; tuzatish — joriy
--   davr hujjati bilan, zarur bo'lsa Direktor «Davr»da davrni sababi bilan qayta ochadi (fin_period_lock).
create or replace function app.fin_lock_hit(p_day date) returns date
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_lock date;
begin
  if p_day is null or app.is_system() then return null; end if;
  select o."lockedThrough" into v_lock from public.fin_org o where o.id = 'main' for share;
  return case when v_lock is not null and p_day <= v_lock then v_lock end;
end $$;
revoke all on function app.fin_lock_hit(date) from public, anon, authenticated;

create or replace function app.fin_lock_invoices() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_d date; v_lock date; v_m text;
begin
  if tg_op = 'UPDATE'
     and (new.amount, new."baseAmount", new.discount, new."isGrant", new."pctApplied", new."sickAmount", new."sickDaysApplied", new.month,
          new."studentId", new."billedFrom", new."billedTo", new."priceKey", new."grossAmount", new."discountParts")
         is not distinct from
         (old.amount, old."baseAmount", old.discount, old."isGrant", old."pctApplied", old."sickAmount", old."sickDaysApplied", old.month,
          old."studentId", old."billedFrom", old."billedTo", old."priceKey", old."grossAmount", old."discountParts")
     and (coalesce(new.status, '') in ('canceled', 'reversed')) = (coalesce(old.status, '') in ('canceled', 'reversed')) then
    return new;   -- to'lov qo'llanishi va boshqa belgi — hisoblanishni o'zgartirmaydi
  end if;
  foreach v_m in array array[case when tg_op <> 'INSERT' then old.month end, case when tg_op <> 'DELETE' then new.month end] loop
    v_d := app.fin_text_day(v_m || '-01');
    v_lock := app.fin_lock_hit(v_d);
    if v_lock is not null then
      raise exception 'Hisob-faktura (% oyi) yopilgan davrga tegishli (davr % gacha yopilgan): yangi faktura yozilmaydi va o''chirilmaydi, summasi, chegirmasi, oyi, o''quvchisi va bekor qilinishi o''zgarmaydi (to''lov qabul qilish mumkin). Tuzatish — joriy oy hujjati bilan; zarur bo''lsa Direktor «Davr»da davrni sababi bilan qayta ochadi',
        v_m, to_char(v_lock, 'DD.MM.YYYY') using errcode = '42501', hint = 'fin:locked';
    end if;
  end loop;
  return coalesce(new, old);
end $$;
revoke all on function app.fin_lock_invoices() from public, anon, authenticated;
-- Nomi boshqa pul jadvallaridagi kabi (kassa-checks 3, 8, 23-bandlari). Faktura qo'riqchilari (trg_invoice_*) undan keyin ishlaydi —
--   ular hisoblanish maydonlarini o'zgartirmaydi (faqat rad etadi; bonus qo'riqchisi "bonusRef" ni tozalaydi), shuning uchun tartib farq qilmaydi.
drop trigger if exists trg_fin_zlock on public.invoices;
create trigger trg_fin_zlock before insert or update or delete on public.invoices for each row execute function app.fin_lock_invoices();

create or replace function app.fin_lock_credit() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_t timestamptz; v_lock date;
begin
  -- Server vaqti (F0.14 kabi): foydalanuvchi yozuvida "at" — hozir (mijoz orqa sana bera olmaydi), o'zgartirishda — avvalgisi
  if not app.is_system() then
    if tg_op = 'INSERT' then new."at" := app.fin_now();
    elsif tg_op = 'UPDATE' then new."at" := old."at"; end if;
  end if;
  foreach v_t in array array[case when tg_op <> 'INSERT' then old."at" end, case when tg_op <> 'DELETE' then coalesce(new."at", app.fin_now()) end] loop
    v_lock := app.fin_lock_hit((v_t at time zone 'Asia/Tashkent')::date);
    if v_lock is not null then
      raise exception 'Avans (kredit) harakati (% kuni) yopilgan davrga tushadi (davr % gacha yopilgan): orqa sana bilan yozilmaydi, o''sha davr yozuvi o''zgarmaydi va o''chirilmaydi; zarur bo''lsa Direktor «Davr»da davrni sababi bilan qayta ochadi',
        to_char((v_t at time zone 'Asia/Tashkent')::date, 'DD.MM.YYYY'), to_char(v_lock, 'DD.MM.YYYY') using errcode = '42501', hint = 'fin:locked';
    end if;
  end loop;
  return coalesce(new, old);
end $$;
revoke all on function app.fin_lock_credit() from public, anon, authenticated;
drop trigger if exists trg_fin_zlock on public.credit_ledger;
create trigger trg_fin_zlock before insert or update or delete on public.credit_ledger for each row execute function app.fin_lock_credit();

create or replace function app.fin_lock_refunds() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_t timestamptz; v_lock date;
begin
  if tg_op = 'UPDATE'
     and (new.amount, new.target, new."targetId", new."studentId", new.month, new."createdAt", new.method, new."cashDocId")
         is not distinct from
         (old.amount, old.target, old."targetId", old."studentId", old.month, old."createdAt", old.method, old."cashDocId") then
    return new;   -- ism (maxfiy kodni yashirish), izoh — pul emas
  end if;
  foreach v_t in array array[case when tg_op <> 'INSERT' then old."createdAt" end, case when tg_op <> 'DELETE' then coalesce(new."createdAt", app.fin_now()) end] loop
    v_lock := app.fin_lock_hit((v_t at time zone 'Asia/Tashkent')::date);
    if v_lock is not null then
      raise exception 'Qaytarish yozuvi (% kuni) yopilgan davrga tegishli (davr % gacha yopilgan): o''zgartirilmaydi va o''chirilmaydi; zarur bo''lsa Direktor «Davr»da davrni sababi bilan qayta ochadi',
        to_char((v_t at time zone 'Asia/Tashkent')::date, 'DD.MM.YYYY'), to_char(v_lock, 'DD.MM.YYYY') using errcode = '42501', hint = 'fin:locked';
    end if;
  end loop;
  return coalesce(new, old);
end $$;
revoke all on function app.fin_lock_refunds() from public, anon, authenticated;
drop trigger if exists trg_fin_zlock on public.refunds;   -- nomi «z» bilan: trg_fin_server_ts dan KEYIN ("createdAt" — server vaqti)
create trigger trg_fin_zlock before insert or update or delete on public.refunds for each row execute function app.fin_lock_refunds();

create or replace function app.fin_lock_payroll() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_m text; v_d date; v_lock date;
begin
  foreach v_m in array case when tg_table_name = 'payroll_runs'
                            then array[case when tg_op <> 'INSERT' then old.id end, case when tg_op <> 'DELETE' then new.id end]
                            else array[case when tg_op <> 'INSERT' then (to_jsonb(old) ->> 'runId') end, case when tg_op <> 'DELETE' then (to_jsonb(new) ->> 'runId') end] end loop
    v_d := (app.fin_text_day(left(coalesce(v_m, ''), 7) || '-01') + interval '1 month' - interval '1 day')::date;
    v_lock := app.fin_lock_hit(v_d);
    if v_lock is not null then
      raise exception 'Oylik vedomost (% oyi) yopilgan davrga tegishli (davr % gacha yopilgan): yuborish, tasdiqlash, qaytarish, qayta ochish va qatorlarini o''zgartirish mumkin emas — vedomost davr yopilishidan oldin tasdiqlanadi; zarur bo''lsa Direktor «Davr»da davrni sababi bilan qayta ochadi',
        left(v_m, 7), to_char(v_lock, 'DD.MM.YYYY') using errcode = '42501', hint = 'fin:locked';
    end if;
  end loop;
  return coalesce(new, old);
end $$;
revoke all on function app.fin_lock_payroll() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['payroll_runs', 'payroll_lines'] loop
    execute format('drop trigger if exists trg_fin_zlock on public.%I', t);
    execute format('create trigger trg_fin_zlock before insert or update or delete on public.%I for each row execute function app.fin_lock_payroll()', t);
  end loop;
end $$;

-- Davrni yopishdan oldin: shu sanagacha bo'lgan kassa kunlari YOPILGAN bo'lishi kerak. Ochiq kun — hali sanalmagan pul: uni
--   yopishda farq hujjati yozilishi mumkin, bu esa yopilgan davrga yozuv bo'lardi. Sinov kassasi hisobga olinmaydi.
--   state-3: hali bog'lanmagan yozuvlar bilan yopilgan, tekshirilmagan kun ham (qurilma navbatidagi yozuvning kech kirim orderi hali
--   kelmagan yoki «Q» blankalari — kassa-day.sql: app.kassa_day_pending): navbat yozuvi kelsa — bog'lanadi; qolganini va «Q» blankalarini
--   (ular avtomatik bog'lanmaydi) 2-ro'yxat kunni izoh bilan tekshirib tasdiqlaydi (kassa_day_verify — izoh majburiy). Kech yozuvning o'zi
--   yopilgan oyga tushmaydi — u ochiq kunga yoziladi (fin-prereq.sql: record_manual_payment).
create or replace function app.fin_lock_ready(p_through date) returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_day date; v_p jsonb;
begin
  if p_through is null then return; end if;
  select min(d.day) into v_day from public.cash_days d join public.cash_desks k on k.id = d.desk
   where d.status = 'open' and d.day <= p_through and not k."isTest";
  if v_day is not null then
    raise exception 'Davrni yopib bo''lmaydi: % kassa kuni hali yopilmagan — avval kunni sanab yoping', to_char(v_day, 'DD.MM.YYYY')
      using errcode = 'P0001', hint = 'fin:open_day';
  end if;
  select x.day, x.p into v_day, v_p
    from (select d.day, app.kassa_day_pending(d.id) as p from public.cash_days d join public.cash_desks k on k.id = d.desk
           where d.status = 'closed' and d.day <= p_through and not k."isTest"
             and (jsonb_array_length(d."pendingRefs") > 0 or d."paperCount" > 0
                  or exists (select 1 from public.cash_counts n where n."dayId" = d.id and n.kind = 'handover' and jsonb_array_length(n."pendingRefs") > 0))) x
   where (x.p ->> 'n')::int > 0 or (x.p ->> 'paperCount')::int > 0
   order by x.day limit 1;
  if v_day is not null then
    raise exception 'Davrni yopib bo''lmaydi: % kassa kuni hali o''tkazilmagan yozuvlar bilan yopilgan (%) va tekshirilmagan — avval qurilma navbati yuborilsin; qolganini (va «Q» blankalarini — yozuvlari kiritilgach) 2-ro''yxat kunni izoh bilan tekshirib tasdiqlaydi',
      to_char(v_day, 'DD.MM.YYYY'),
      concat_ws('; ', case when (v_p ->> 'n')::int > 0 then format('qurilma navbatidagi %s ta yozuvning kirim orderi hali kelmagan', v_p ->> 'n') end,
                      case when (v_p ->> 'paperCount')::int > 0 then format('«Q» blankalari — %s ta', v_p ->> 'paperCount') end)
      using errcode = 'P0001', hint = 'fin:pending';
  end if;
end $$;
revoke all on function app.fin_lock_ready(date) from public, anon, authenticated;

-- Davrni yopishdan oldin: tasdiqlash tartibidagi (config "payrollApprovalFrom" dan) oy vedomosti boshlangan bo'lsa — TASDIQLANGAN bo'lishi
--   kerak. Yopilgan oy vedomosti yuborilmaydi va tasdiqlanmaydi (app.fin_lock_payroll): tasdiqlanmay yopilsa, o'sha oy maoshi suratga ham,
--   boshlang'ich qoldiqqa ham (6710) tushmaydi va maosh berish to'xtaydi. Faqat yangi yopilayotgan oylar qaraladi (p_prev — avvalgi qulf).
--   Istisno — vedomosti hech qachon tasdiqlanmaydigan oy (adashib boshlangan, maosh hisoblanmaydi): Direktor izohga
--   «vedomostsiz YYYY-MM» deb yozadi (surat izohida / qulf sababida qoladi). p_note null — istisnosiz (oy oxiri ro'yxati).
create or replace function app.fin_lock_pay_ready(p_through date, p_prev date, p_note text) returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare r record; v_from text;
begin
  if p_through is null then return; end if;
  select nullif(btrim(coalesce(c."payrollApprovalFrom", '')), '') into v_from from public.config c where c.id = 'finance';
  if v_from is null then return; end if;
  for r in select x.id, x.status from public.payroll_runs x
            where x.id ~ '^\d{4}-(0[1-9]|1[0-2])$' and x.id >= v_from and x.status <> 'approved'
              and (x.id || '-01')::date + interval '1 month' - interval '1 day' <= p_through
              and (p_prev is null or (x.id || '-01')::date + interval '1 month' - interval '1 day' > p_prev)
            order by x.id loop
    if coalesce(p_note, '') ~* ('vedomostsiz[^0-9]{0,5}' || r.id) then continue; end if;
    raise exception 'Davrni yopib bo''lmaydi: % oyi vedomosti tasdiqlanmagan (holati: %). Yopilgandan keyin uni tasdiqlab bo''lmaydi va shu oy maoshi berilmay qoladi. Avval vedomost oxirigacha o''tsin: %. Agar bu oyga vedomost umuman kerak bo''lmasa — izohga «vedomostsiz %» deb yozib, qayta bosing',
      r.id, case r.status when 'returned' then 'qaytarilgan' when 'hr_sent' then 'HR yuborgan, kassir tayyorlamagan' when 'submitted' then 'Moliya menejeri tasdig''ida'
                          when 'fin_ok' then 'Direktor tasdig''ida' else 'boshlangan, yuborilmagan' end,
      case r.status when 'fin_ok' then 'Direktor tasdiqlaydi' when 'submitted' then 'Moliya menejeri, keyin Direktor tasdiqlaydi'
                    when 'hr_sent' then 'kassir tayyorlaydi, Moliya menejeri va Direktor tasdiqlaydi'
                    else 'HR yuboradi, kassir tayyorlaydi, Moliya menejeri va Direktor tasdiqlaydi' end, r.id
      using errcode = 'P0001', hint = 'fin:payroll_open';
  end loop;
end $$;
revoke all on function app.fin_lock_pay_ready(date, date, text) from public, anon, authenticated;

-- Davrni yopishdan oldin: shu sanagacha tushgan, o'quvchiga BIRIKTIRILMAGAN to'lovlar (Click, Uzum, bank …) bo'lsa — Direktor soni va
--   jamini ko'rib, bilib tasdiqlaydi: yopilgach ular qaytarilmaydi (app.fin_lock_receipt); biriktirish mumkin (reliz 77), lekin biriktirilguncha
--   to'lagan oila qarzdor bo'lib ko'rinib turadi. To'siq emas (egasi hech qachon topilmaydigan to'lov ham bo'ladi). Tasdiq — ikki yo'ldan biri:
--     p_ack {unmatched: soni, unmatchedSum: jami} (sahifa oynasi) yoki izohda «biriktirilmagan: N ta» (eski sahifada ham ishlaydi).
--   Soni o'zgargan bo'lsa — qayta so'raladi. Faqat yangi yopilayotgan kunlar (p_prev — avvalgi qulf). Boshqa tekshiruvlardan keyin chaqiriladi.
create or replace function app.fin_lock_unmatched_ok(p_through date, p_prev date, p_note text, p_ack jsonb) returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_n int; v_s numeric; v_first date;
begin
  if p_through is null then return; end if;
  select count(*), coalesce(sum(x.amount), 0), min(x.d) into v_n, v_s, v_first
    from (select p.amount, app.pay_rday(p."createdAt", p."receivedAt", p.raw) as d from public.payments p
           where coalesce(p.status, '') = 'unmatched' and coalesce(p.amount, 0) > 0) x
   where x.d <= p_through and (p_prev is null or x.d > p_prev);
  if v_n = 0 then return; end if;
  if coalesce(p_ack ->> 'unmatched', '') = v_n::text and coalesce(p_ack ->> 'unmatchedSum', '') = trim_scale(v_s)::text then return; end if;
  if coalesce(p_note, '') ~* ('biriktirilmagan[^0-9]{0,5}' || v_n || '([^0-9]|$)') then return; end if;
  raise exception 'O''quvchiga biriktirilmagan to''lovlar bor: % ta, jami % so''m (eng eskisi % kuni). Ularni davr yopilgandan keyin ham «To''lovlar»da o''quvchiga biriktirish mumkin, lekin qaytarib bo''lmaydi (davrni qayta ochmaguncha). Biriktirilguncha to''lagan oila qarzdor bo''lib ko''rinib turadi. Baribir yopish uchun izohga «biriktirilmagan: % ta» deb yozib, qayta bosing',
    v_n, trim_scale(v_s), to_char(v_first, 'DD.MM.YYYY'), v_n
    using errcode = 'P0001', hint = 'fin:unmatched', detail = jsonb_build_object('unmatched', v_n, 'unmatchedSum', trim_scale(v_s)::text)::text;
end $$;
revoke all on function app.fin_lock_unmatched_ok(date, date, text, jsonb) from public, anon, authenticated;

-- Qulfni o'rnatish: FAQAT Direktor. Oldinga (yangi davrni yopish) — erkin; orqaga yoki olib tashlash (yopilgan davrni qayta ochish)
--   — faqat sabab bilan (o'zgarishlar tarixida qoladi). Bugungi va kelajakdagi kun yopilmaydi.
create or replace function public.fin_period_lock(p_through date, p_note text default '') returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_old date; v_note text := left(btrim(coalesce(p_note, '')), 300);
begin
  if not app.is_admin() then raise exception 'Ruxsat yo''q: davrni faqat Direktor yopadi' using errcode = '42501'; end if;
  select o."lockedThrough" into v_old from public.fin_org o where o.id = 'main' for update;
  if p_through is not null and p_through >= app.fin_today() then
    raise exception 'Bugungi yoki kelajakdagi kun yopilmaydi' using errcode = '22023', hint = 'fin:lock_day';
  end if;
  if v_old is not null and (p_through is null or p_through < v_old) and length(v_note) < 5 then
    raise exception 'Yopilgan davrni qayta ochish uchun sababni yozing' using errcode = '22023', hint = 'fin:lock_reason';
  end if;
  if p_through is not null and (v_old is null or p_through > v_old) then
    perform app.fin_lock_ready(p_through);
    perform app.fin_lock_pay_ready(p_through, v_old, v_note);
    perform app.fin_lock_unmatched_ok(p_through, v_old, v_note, null);
  end if;
  update public.fin_org
     set "lockedThrough" = p_through, "updatedAt" = now(), "updatedBy" = app.uid(),
         extra = coalesce(extra, '{}'::jsonb) || jsonb_build_object('lockNote', v_note, 'lockPrev', v_old)
   where id = 'main';
  return jsonb_build_object('ok', true, 'lockedThrough', p_through, 'previous', v_old);
end $$;
revoke all on function public.fin_period_lock(date, text) from public, anon;
grant execute on function public.fin_period_lock(date, text) to authenticated;

-- ---------- Suratni olish ----------
--   p: asOf ('YYYY-MM-DD' — bugundan kech emas), note, lock (true — shu sanagacha davr ham yopiladi; faqat o'tgan kun uchun),
--      ack ({unmatched, unmatchedSum} — biriktirilmagan to'lovlar soni va jamini ko'rib tasdiqlash; app.fin_lock_unmatched_ok)
--   Javobda warnings — [{kind, message}]: «early» — kun tugamasdan olingan; «unlocked» — yil yakuni surati qulfsiz; «jan_docs» — suratgacha
--     keyingi davr hujjatlari ham o'tgan (surat hozirgi holatni oladi; yil boshidagi bosh kitob qoldig'ida ular o'zi teskari qo'shiladi).
create or replace function public.fin_snapshot_take(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_uid text := app.uid(); v_as date; v_today date := app.fin_today(); v_kind text; v_ver int; v_data jsonb; v_hash text; v_id text;
  v_lock boolean; v_old date; v_early boolean; v_isl boolean; v_warn jsonb := '[]'::jsonb; v_n int; v_s numeric;
begin
  if not app.is_admin() then raise exception 'Ruxsat yo''q: davr suratini faqat Direktor oladi' using errcode = '42501'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Ma''lumot yuborilmagan' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_as := app.fin_text_day(p ->> 'asOf');
  if v_as is null or v_as > v_today or v_as < v_today - 400 then
    raise exception 'Surat sanasi noto''g''ri (bugundan kech bo''lmasin)' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  v_lock := lower(coalesce(p ->> 'lock', '')) in ('true', 't', '1');
  if v_lock and v_as >= v_today then
    raise exception 'Bugungi kun yopilmaydi: suratni qulfsiz oling yoki ertaga yoping' using errcode = '22023', hint = 'fin:lock_day';
  end if;
  if v_lock then
    -- Sozlama qatori FOR UPDATE — surat mazmunidan OLDIN (state-7): shu payt yozilayotgan orqa sanali pul yozuvlari (FOR SHARE bilan
    --   tekshirilgan) tugashi kutiladi va suratga kiradi; yangilari qulf o'rnatilguncha kutib, yangi qulf bilan tekshiriladi — yopilgan
    --   davrda suratda yo'q yozuv qolmaydi. Ochiq kun tekshiruvi ham shundan keyin (bir vaqtda qayta ochilayotgan kun ham ko'rinadi).
    select o."lockedThrough" into v_old from public.fin_org o where o.id = 'main' for update;
    perform app.fin_lock_ready(v_as);   -- yopib bo'lmasa — surat ham olinmaydi (bitta amal)
    if v_old is null or v_old < v_as then
      perform app.fin_lock_pay_ready(v_as, v_old, p ->> 'note');
      perform app.fin_lock_unmatched_ok(v_as, v_old, p ->> 'note', p -> 'ack');
    end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_fin_snapshot'));
  -- Turi: 31.12 — moliyaviy (kalendar) yil yakuni (buxgalteriya hisoboti; 'year_end'); 30.06 — o'quv yili yakuni (egasi, 2026-12-20:
  --   o'quv yili 2-sentyabr – 30-iyun, maktab yil yakuni o'quv yiliga bog'liq; 'school_year_end'); boshqa oy oxiri — 'month_end'.
  v_kind := case when to_char(v_as, 'MM-DD') = '12-31' then 'year_end'
                 when to_char(v_as, 'MM-DD') = '06-30' then 'school_year_end'
                 when (v_as + 1) = date_trunc('month', v_as + 1)::date then 'month_end' else 'manual' end;
  select coalesce(max(s.version), 0) + 1 into v_ver from public.fin_snapshots s where s."asOfDay" = v_as;
  v_data := app.fin_snapshot_data(v_as);
  v_hash := encode(sha256(convert_to(v_data::text, 'UTF8')), 'hex');
  v_id := 'fs_' || to_char(v_as, 'YYYYMMDD') || '_' || v_ver;
  v_early := v_today <= v_as;
  v_isl := v_lock or coalesce((select o."lockedThrough" >= v_as from public.fin_org o where o.id = 'main'), false);
  if v_early then
    v_warn := v_warn || jsonb_build_object('kind', 'early', 'message', to_char(v_as, 'DD.MM.YYYY') || ' hali tugamagan: shu kunning keyingi yozuvlari suratda yo''q'
      || case when v_kind = 'year_end' then '. Yil yakuni uchun kun tugagach, davrni yopib, QAYTA surat oling' else '' end);
  elsif v_kind = 'year_end' and not v_isl then
    v_warn := v_warn || jsonb_build_object('kind', 'unlocked', 'message', 'Yil yakuni surati davr yopilmasdan olindi: '
      || to_char(v_as, 'DD.MM.YYYY') || ' gacha yangi yozuv kiritilsa surat eskiradi — davrni yopib, qayta surat oling');
  end if;
  if not v_early then
    select count(*), coalesce(sum(c.amount), 0) into v_n, v_s from public.cash_docs c join public.cash_desks k on k.id = c.desk
     where c.status = 'posted' and c."businessDay" > v_as and c.op in ('in_tuition', 'out_refund', 'nc_offset', 'out_salary') and not coalesce(k."isTest", false);
    if v_n > 0 then
      v_warn := v_warn || jsonb_build_object('kind', 'jan_docs', 'n', v_n, 'sum', v_s, 'message', 'Suratdan oldin keyingi davrning '
        || v_n || ' ta kassa hujjati o''tgan (o''quv to''lovi, qaytarish, maosh; jami ' || trim_scale(v_s) || ' so''m): suratdagi qarz, avans va ish haqi ularni ham o''z ichiga oladi'
        || case when v_kind = 'year_end' then '. Yangi yil boshlang''ich qoldig''ini tuzishda ular o''zi ayirib tashlanadi' else '' end);
    end if;
  end if;
  perform app.kassa_flag(true);
  insert into public.fin_snapshots (id, kind, "asOf", "asOfDay", version, late, early, locked, payload, hash, note, "createdAt", "createdBy")
    values (v_id, v_kind, ((v_as + 1)::timestamp at time zone 'Asia/Tashkent') - interval '1 second', v_as, v_ver, v_today > v_as, v_early, v_isl, v_data, v_hash,
            left(btrim(coalesce(p ->> 'note', '')), 300), app.fin_now(), v_uid);
  perform app.kassa_flag(false);
  if v_lock then   -- (sozlama qatori boshida FOR UPDATE bilan olingan — v_old o'shandan)
    if v_old is null or v_old < v_as then
      update public.fin_org set "lockedThrough" = v_as, "updatedAt" = now(), "updatedBy" = v_uid,
             extra = coalesce(extra, '{}'::jsonb) || jsonb_build_object('lockNote', 'Davr surati ' || v_id, 'lockPrev', v_old) where id = 'main';
    end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'kind', v_kind, 'asOf', v_as, 'version', v_ver, 'late', v_today > v_as, 'early', v_early, 'locked', v_isl, 'warnings', v_warn, 'hash', v_hash,
                            'totals', v_data -> 'totals', 'lockedThrough', (select o."lockedThrough" from public.fin_org o where o.id = 'main'));
end $$;
revoke all on function public.fin_snapshot_take(jsonb) from public, anon;
grant execute on function public.fin_snapshot_take(jsonb) to authenticated;

-- Suratlar ro'yxati (mazmunsiz) va davr qulfi holati — Direktor va 2-ro'yxat.
create or replace function public.fin_snapshots_list() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not (app.is_admin() or app.fin_list2()) then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  return jsonb_build_object('ok', true, 'today', app.fin_today(),
    'lockedThrough', (select o."lockedThrough" from public.fin_org o where o.id = 'main'),
    'lockNote', (select o.extra ->> 'lockNote' from public.fin_org o where o.id = 'main'),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'kind', s.kind, 'asOf', s."asOfDay", 'version', s.version, 'takenAt', s."createdAt",
                                                           'takenBy', s."createdBy", 'byName', app.kassa_names(array[s."createdBy"]) ->> s."createdBy",
                                                           'late', s.late, 'early', s.early, 'locked', s.locked, 'note', s.note, 'totals', s.payload -> 'totals', 'hash', s.hash)
                                         order by s."asOfDay" desc, s.version desc)
                         from public.fin_snapshots s where s."asOfDay" is not null), '[]'::jsonb));
end $$;
revoke all on function public.fin_snapshots_list() from public, anon;
grant execute on function public.fin_snapshots_list() to authenticated;

-- To'liq surat; "hashOk" — saqlangan mazmun xeshi qayta hisoblanib solishtirilgan (har doim to'liq mazmun bo'yicha).
--   Ismlar (o'quvchi, xodim, qaytarish oluvchisi) — faqat Direktorga; 2-ro'yxatga ID bilan, ismsiz ("masked": true) — FD-28 / D7.
create or replace function public.fin_snapshot_get(p_id text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare s public.fin_snapshots%rowtype; v_dir boolean := app.is_admin(); v_data jsonb;
begin
  if not (v_dir or app.fin_list2()) then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select * into s from public.fin_snapshots x where x.id = p_id;
  if not found then raise exception 'Surat topilmadi' using errcode = '22023', hint = 'fin:not_found'; end if;
  v_data := s.payload;
  if not v_dir then
    v_data := v_data
      || jsonb_build_object('students', coalesce((select jsonb_agg(x - 'name' order by o) from jsonb_array_elements(v_data -> 'students') with ordinality t(x, o)), '[]'::jsonb),
                            'salary', coalesce((select jsonb_agg(x - 'name' order by o) from jsonb_array_elements(v_data -> 'salary') with ordinality t(x, o)), '[]'::jsonb),
                            'refundsPending', coalesce((select jsonb_agg(x - 'party' order by o) from jsonb_array_elements(v_data -> 'refundsPending') with ordinality t(x, o)), '[]'::jsonb));
  end if;
  return jsonb_build_object('ok', true, 'id', s.id, 'kind', s.kind, 'asOf', s."asOfDay", 'version', s.version, 'takenAt', s."createdAt", 'takenBy', s."createdBy",
                            'late', s.late, 'early', s.early, 'locked', s.locked, 'note', s.note, 'totals', s.payload -> 'totals', 'hash', s.hash, 'masked', not v_dir,
                            'hashOk', s.hash = encode(sha256(convert_to(s.payload::text, 'UTF8')), 'hex'), 'data', v_data);
end $$;
revoke all on function public.fin_snapshot_get(text) from public, anon;
grant execute on function public.fin_snapshot_get(text) to authenticated;

-- O'zgarishlar tarixi: davr qulfi ham yoziladi.
select app.chlog_attach('fin_org', 'nameUz,nameRu,stir,place,printLang,t1,l1,cashLimit,kassaGoLive,lockedThrough');

notify pgrst, 'reload schema';
