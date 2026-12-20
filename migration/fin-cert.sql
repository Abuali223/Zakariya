\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: fin-cert.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using errcode = 'P0001'; end $iqror_guard$;
\quit
\endif
-- =====================================================================================================================
-- F5.4 (reliz 49): OTA-ONA MA'LUMOTNOMASI (QR) VA ISH BERUVCHI DALOLATNOMALARI (RP-20; FD-34).
--   Reja: «Ota-ona ma'lumotnomasi (QR), ish beruvchi dalolatnomalari»; qabul mezoni: «Raqam o'zgarmaydi; jurnal».
--
--   Raqam prefiksi — lotinda: «OM-» / «ID-» (egasi, 2026-12-18 — barcha hujjatlar lotin harflarida chop etiladi; avval «ОМ-» / «ИД-»
--   edi — mavjud raqamlar deployda o'giriladi, pastda).
--   Ota-ona ma'lumotnomasi (kind parent, «OM-2027/0001»): o'quvchi uchun davrda to'langan o'quv to'lovlari — barcha kanallar (kassa,
--   Click, Uzum, Payme, terminal, bank) app.fin_receipts ta'rifi bo'yicha (provayder qaytargani — minus), qaytarilgan pul — minus (o'tkazilgan
--   out_refund va KO-2 siz qaytarishlar — refunds jurnali; audit 2026-12-15), bo'lingan to'lovning shu o'quvchidagi qismi va avans ko'chirmasi
--   ('reattr', ishorasi bilan) — app.fin_cert_parent izohi. Tashkilot (ish beruvchi) bank orqali to'lagani ma'lumotnomaga KIRMAYDI (alohida
--   ko'rsatiladi) — ota-onaning o'zi to'lagan summa. Oylar va to'lov usullari bo'yicha jami.
--   Ish beruvchi dalolatnomasi (kind employer, «ID-2027/0001»; FD-34): tashkilot (kontragent turi org) bank orqali to'lagan o'quvchilar —
--   har o'quvchi bo'yicha davr oylari uchun hisoblangan (faktura) va tashkilot to'lagan summa, jami va qoldiq (davr oylari fakturalari
--   bo'yicha hali to'lanmagani, hujjat kuni holatiga — audit 2026-12-15).
--
--   Raqam o'zgarmaydi: bir xil hujjat (tur + o'quvchi / tashkilot + davr) ma'lumoti o'zgarmagan bo'lsa qayta chop etilganda o'sha raqam va
--   QR (nusxa soni oshadi); davom etayotgan davr — so'ralgan davr bo'yicha (bugungi sana kalitda emas; audit 2026-12-15). Ma'lumot o'zgargan
--   bo'lsa (masalan, to'lov qaytarilgan) — yangi raqam, eski hujjat «almashtirilgan» bo'lib qoladi (QR sahifasi yangi raqamni ko'rsatadi).
--   Bekor qilish — sabab bilan; o'chirish yo'q. Raqamlar tur va yil bo'yicha uzluksiz.
--   Jurnal: fin_cert_list — berilgan hujjatlar (raqam, tur, kimga, davr, summa, holat, kim bergan, nusxa soni).
--
--   Huquq: Direktor, Moliya menejeri, buxgalter (app.fin_gl_reader()). QR tekshiruvi public.verify_cert — mehmon ham (faqat raqam, holat,
--   davr, summa, tashkilot nomi, o'quvchining qisqa ismi yoki to'lovchi tashkilot nomi; to'lovchi ota-ona ismi, to'lovlar ro'yxati — yo'q).
-- =====================================================================================================================

create table if not exists public.fin_certs (
  id               text primary key check (id ~ '^ct_[A-Za-z0-9_-]{8,64}$'),
  kind             text not null check (kind in ('parent', 'employer')),
  year             int not null check (year between 2020 and 2100),
  seq              int not null check (seq > 0),
  no               text not null unique,
  subject          text not null,                    -- parent: o'quvchi qatori (students.id); employer: kontragent id
  "dateFrom"       date not null,
  "dateTo"         date not null,
  total            numeric(16, 2) not null,
  data             jsonb not null,
  fp               text not null check (fp ~ '^[0-9a-f]{32}$'),
  token            text not null unique check (token ~ '^[0-9a-f]{32}$'),
  status           text not null default 'active' check (status in ('active', 'replaced', 'revoked')),
  "replacedBy"     text references public.fin_certs (id) deferrable initially deferred,   -- yangi hujjat shu tranzaksiyada yoziladi
  prints           int not null default 1 check (prints >= 1),
  "lastPrintAt"    timestamptz not null default now(),
  "issuedBy"       text,
  "issuedByName"   text not null default '',
  "issuedAt"       timestamptz not null default now(),
  "revokedBy"      text,
  "revokedByName"  text not null default '',
  "revokedAt"      timestamptz,
  "revokeReason"   text not null default '',
  constraint fin_certs_seq_uq unique (kind, year, seq),
  constraint fin_certs_period_chk check ("dateFrom" <= "dateTo" and "dateTo" - "dateFrom" <= 400),
  constraint fin_certs_state_chk check ((status = 'revoked') = ("revokedAt" is not null) and (status = 'replaced') = ("replacedBy" is not null))
);
create unique index if not exists fin_certs_active_uq on public.fin_certs (kind, subject, "dateFrom", "dateTo") where status = 'active';
create index if not exists fin_certs_year_idx on public.fin_certs (year, kind);

do $$ begin
  alter table public.fin_certs enable row level security;
  revoke all on table public.fin_certs from public, anon, authenticated;
  grant select on table public.fin_certs to authenticated;
  grant all on table public.fin_certs to service_role;
  drop policy if exists fin_certs_sel on public.fin_certs;
  create policy fin_certs_sel on public.fin_certs for select using (app.is_admin() or app.fin_list2());
end $$;

create or replace function app.fin_cert_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Berilgan hujjat o''chirilmaydi — bekor qiling' using errcode = '42501', hint = 'fin:cert_immutable';
  end if;
  -- Raqam prefiksini lotinga o'girish (egasi, 2026-12-18: hujjatlar faqat lotin harflarida chop etiladi): FAQAT deploy zanjirida
  --   (iqror.migrating — chain.sh / run-all.sql) va FAQAT «ОМ-» → «OM-», «ИД-» → «ID-» almashinuvi, raqamning qolgan qismi va boshqa
  --   hech bir ustun o'zgarmasa. Qolgan hamma holat — avvalgidek (faqat RPC, raqam va ma'lumot o'zgarmas).
  if tg_op = 'UPDATE' and coalesce(current_setting('iqror.migrating', true), '') = '1' and old.no ~ '^(ОМ|ИД)-'
     and new.no = (case when old.no like 'ОМ-%' then 'OM-' else 'ID-' end) || substr(old.no, 4)
     and (to_jsonb(new) - 'no') = (to_jsonb(old) - 'no') then
    return new;
  end if;
  if coalesce(current_setting('iqror.fin_cert_rpc', true), '') <> '1' then
    raise exception 'Ma''lumotnomalar jurnali faqat uning funksiyalari orqali o''zgaradi' using errcode = '42501', hint = 'fin:cert_rpc_only';
  end if;
  if tg_op = 'UPDATE' and (new.id, new.kind, new.year, new.seq, new.no, new.subject, new."dateFrom", new."dateTo", new.total, new.data, new.fp,
                           new.token, new."issuedBy", new."issuedAt")
                 is distinct from (old.id, old.kind, old.year, old.seq, old.no, old.subject, old."dateFrom", old."dateTo", old.total, old.data, old.fp,
                           old.token, old."issuedBy", old."issuedAt") then
    raise exception 'Berilgan hujjatning raqami va ma''lumoti o''zgarmaydi' using errcode = '42501', hint = 'fin:cert_immutable';
  end if;
  if tg_op = 'UPDATE' and old.status <> 'active' and new.status is distinct from old.status then
    raise exception 'Almashtirilgan yoki bekor qilingan hujjat holati o''zgarmaydi' using errcode = '42501', hint = 'fin:cert_immutable';
  end if;
  return new;
end $$;
revoke all on function app.fin_cert_guard() from public, anon, authenticated;
drop trigger if exists trg_fin_cert_guard on public.fin_certs;
create trigger trg_fin_cert_guard before insert or update or delete on public.fin_certs for each row execute function app.fin_cert_guard();
select app.chlog_attach('fin_certs', 'kind,no,subject,dateFrom,dateTo,total,status,replacedBy,prints,issuedBy,revokedBy,revokeReason,!token,!data');
-- Avval berilgan raqamlar lotinga (egasi, 2026-12-18): «ОМ-2027/0001» → «OM-2027/0001», «ИД-…» → «ID-…» — HAR DEPLOYDA (idempotent: lotin
--   raqamga tegilmaydi). Raqam qismi, holat, almashtirish bog'lanishi, QR kaliti va iz (fp) o'zgarmaydi — QR havolasi ishlashda davom
--   etadi, tekshiruv sahifasi va jurnal lotin raqamni ko'rsatadi; hisoblagich (seq) o'sha — yangi raqamlar eskilaridan keyin davom etadi.
--   Qo'riqchi faqat zanjirdagi aniq prefiks almashinuviga ruxsat beradi (yuqorida); o'zgarishlar tarixiga yozilmaydi (iqror.migrating).
--   Noyoblik: shu lotin raqam allaqachon bo'lsa (amalda bo'lmaydi — raqam tur, yil va seq dan) — qator tegilmaydi, deploy to'xtamaydi.
update public.fin_certs c set no = case when c.no like 'ОМ-%' then 'OM-' else 'ID-' end || substr(c.no, 4)
 where c.no ~ '^(ОМ|ИД)-'
   and not exists (select 1 from public.fin_certs x where x.no = case when c.no like 'ОМ-%' then 'OM-' else 'ID-' end || substr(c.no, 4));

-- ---------- Yordamchilar ----------
-- Tashkilot (kontragent turi org) bank orqali to'lagan to'lov: bank qatori to'lovga bog'langan, tasdiqlangan — kontragent id, aks holda null.
create or replace function app.fin_cert_org_of(p_pid text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select l."counterpartyId" from public.fin_bank_lines l join public.fin_counterparties c on c.id = l."counterpartyId"
   where l."linkSrc" = 'pay' and l."linkId" = p_pid and l.state = 'done' and l.dir = 'in' and c.kind = 'org'
   order by l.id limit 1
$$;
revoke all on function app.fin_cert_org_of(text) from public, anon, authenticated;

-- Davr kiritmasi: from / to (YYYY-MM-DD), yoki year (butun yil), yoki month (YYYY-MM). Bo'sh — o'tgan kalendar yili. Kelajak — bugungacha.
--   Audit 2026-12-15 (A8-F10): davom etayotgan davr (oxiri bugundan keyin) — 'to' bugun (hujjat shu kun holatiga), 'end' — so'ralgan oxir:
--   hujjat kaliti shu (fin_cert_issue / _preview), aks holda ertasi kuni o'sha «2027 yil» yangi raqam olib, eskisi ham amalda qolardi.
create or replace function app.fin_cert_period(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_today date := app.fin_today(); v_from date; v_to date; v_y text := btrim(coalesce(p ->> 'year', '')); v_end date;
        v_m text := btrim(coalesce(p ->> 'month', '')); v_f text := btrim(coalesce(p ->> 'from', '')); v_t text := btrim(coalesce(p ->> 'to', ''));
begin
  if v_f <> '' or v_t <> '' then
    if v_f !~ '^\d{4}-\d{2}-\d{2}$' or v_t !~ '^\d{4}-\d{2}-\d{2}$' then
      raise exception 'Davr: boshlanish va tugash sanasi (YYYY-MM-DD)' using errcode = '22023', hint = 'fin:bad_input';
    end if;
    begin v_from := v_f::date; v_to := v_t::date;
    exception when others then raise exception 'Davr sanasi noto''g''ri' using errcode = '22023', hint = 'fin:bad_input'; end;
  elsif v_m <> '' then
    if v_m !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'Oy: YYYY-MM' using errcode = '22023', hint = 'fin:bad_input'; end if;
    v_from := (v_m || '-01')::date; v_to := (v_from + interval '1 month')::date - 1;
  elsif v_y <> '' then
    if v_y !~ '^(20[2-9][0-9])$' then raise exception 'Yil: YYYY' using errcode = '22023', hint = 'fin:bad_input'; end if;
    v_from := (v_y || '-01-01')::date; v_to := (v_y || '-12-31')::date;
  else
    v_from := make_date(extract(year from v_today)::int - 1, 1, 1); v_to := make_date(extract(year from v_today)::int - 1, 12, 31);
  end if;
  if v_from > v_today then raise exception 'Davr hali boshlanmagan' using errcode = '22023', hint = 'fin:cert_future'; end if;
  v_end := v_to;
  v_to := least(v_to, v_today);
  if v_from > v_to or v_to - v_from > 400 then
    raise exception 'Davr noto''g''ri (ko''pi bilan bir yil)' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  return jsonb_build_object('from', v_from, 'to', v_to) || case when v_end > v_to then jsonb_build_object('end', v_end) else '{}'::jsonb end;
end $$;
revoke all on function app.fin_cert_period(jsonb) from public, anon, authenticated;

-- O'quvchi qatori: id yoki studentId aynan bitta qatorga mos.
create or replace function app.fin_cert_student(p_sid text) returns public.students
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_n int; v_s public.students%rowtype;
begin
  p_sid := btrim(coalesce(p_sid, ''));
  select count(*) into v_n from public.students t where p_sid <> '' and (t.id = p_sid or t."studentId" = p_sid);
  if v_n <> 1 then raise exception 'O''quvchi topilmadi yoki ID takrorlangan' using errcode = 'P0002', hint = 'fin:cert_student'; end if;
  select t.* into v_s from public.students t where t.id = p_sid or t."studentId" = p_sid;
  return v_s;
end $$;
revoke all on function app.fin_cert_student(text) from public, anon, authenticated;

-- Ota-ona ma'lumotnomasi ma'lumoti (saqlanmaydi; chaqiruvchi davrni tekshirgan).
--   Audit 2026-12-15: o'quvchiga tegishli pul (app.fin_receipts umumiy tushumni sanaydi, o'quvchi bo'yicha emas — shu yerda to'ldiriladi):
--   • bo'lingan to'lov (split_payment): ota qator ('split', odatda o'quvchisiz) o'rniga shu o'quvchidagi bola qatori (id «<ota>:s:<o'quvchi>»)
--     — kun, kanal va ishora ota qatordan (fin_receipts: tushgan kuni; provayder qaytargan bo'lsa — qaytarilgan kuni manfiy). Avval bola
--     qatorlar umuman kirmasdi (yagona to'lov bo'lsa — «Davrda to'lov yo'q»);
--   • avans ko'chirmasi (reattribute_avans, provider 'reattr'): manbada −, qabul qiluvchida + — ko'chirilgan kuni (app.student_real_net va
--     «P = I + C» kabi; yopilgan davr orqaga o'zgarmaydi — provayder qaytarishi kabi);
--   • qaytarilgan pul: o'tkazilgan KO-2 (kassadan) va KO-2 SIZ qaytarishlar — refunds jurnali (faktura va avans: Direktor «↩ Qaytarish»
--     kassa ishga tushmagan paytda yoki «Naqdsiz (bank / karta)» usulida, avansni bank / karta orqali qaytarish — fin_refund_credit).
--     "cashDocId" to'ldirilgan qator — KO-2 bilan berilgan, u yuqorida bir marta ayiriladi; biriktirilmagan to'lov qaytarilishi
--     ('payment') — yo'q: to'lov qatori 'refunded' bo'lib tushumdan o'zi chiqadi. Kun — refunds."createdAt" (server vaqti), Toshkent.
--     Avval faqat KO-2 ayirilardi: kassa ishga tushmaguncha har qaytarish ma'lumotnomada (va QR tekshiruvida) to'liq summa bilan qolardi.
create or replace function app.fin_cert_parent(p_sid text, p_from date, p_to date, p_payer text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_s public.students%rowtype; v_keys text[]; v_rows jsonb; v_org jsonb; v_months jsonb; v_ch jsonb; v_tot numeric;
begin
  v_s := app.fin_cert_student(p_sid);
  v_keys := array_remove(array[v_s.id, nullif(btrim(coalesce(v_s."studentId", '')), '')], null);
  with f as (select * from app.fin_receipts(p_from, p_to)),
  r as (
    select f.day, f.provider as ch, f.amount, case when f.amount < 0 then 'reversal' else 'pay' end as k, f.id as ref,
           app.fin_cert_org_of(f.id) as org
      from f where f."studentId" = any (v_keys) and coalesce(f.status, '') <> 'split'   -- bo'lingan to'lov puli — bola qatorlarida (pastda)
    union all
    -- bo'lingan to'lovning shu o'quvchidagi qismi: ota qatorning kuni, kanali va ishorasi; tashkilot to'lagani — ota qator bo'yicha
    select f.day, f.provider, sign(f.amount) * c.amount, case when f.amount < 0 then 'reversal' else 'pay' end, c.id, app.fin_cert_org_of(f.id)
      from public.payments c join f on f.id = split_part(c.id, ':s:', 1)
     where c."studentId" = any (v_keys) and strpos(c.id, ':s:') > 0
       and app.counts_as_receipt(split_part(c.id, ':s:', 1), c.status, c.provider, c.amount)
    union all
    -- avans ko'chirmasi: ishorasi bilan, ko'chirilgan kuni
    select app.pay_rday(p."createdAt", p."receivedAt", p.raw), 'reattr', p.amount, 'reattr', p.id, null
      from public.payments p
     where p."studentId" = any (v_keys) and p.provider = 'reattr' and coalesce(p.status, '') in ('applied', 'paid', 'confirmed')
       and coalesce(p.amount, 0) <> 0 and p.amount <> 'NaN'::numeric
       and app.pay_rday(p."createdAt", p."receivedAt", p.raw) between p_from and p_to
    union all
    select c."businessDay", 'cash', -c.amount, 'refund', c.id, null
      from public.cash_docs c
     where c.op = 'out_refund' and c.status = 'posted' and c."businessDay" between p_from and p_to
       and c."sourceSnapshot" ->> 'studentId' = any (v_keys)
    union all
    -- KO-2 siz qaytarishlar (faktura va avans); kanal — usul (bank / karta), noma'lum bo'lsa «boshqa»
    select (x."createdAt" at time zone 'Asia/Tashkent')::date, coalesce(nullif(x.method, ''), 'boshqa'), -x.amount, 'refund', x.id, null
      from public.refunds x
     where x."studentId" = any (v_keys) and x.target in ('invoice', 'credit') and x."cashDocId" is null
       and coalesce(x.amount, 0) > 0 and x.amount <> 'NaN'::numeric
       and x."createdAt" >= (p_from::timestamp at time zone 'Asia/Tashkent') and x."createdAt" < ((p_to + 1)::timestamp at time zone 'Asia/Tashkent')
  ), own as (select * from r where org is null)
  select coalesce((select jsonb_agg(jsonb_build_object('day', o.day, 'channel', o.ch, 'amount', trim_scale(o.amount), 'kind', o.k)
                                    order by o.day, o.ref) from own o), '[]'::jsonb),
         coalesce((select jsonb_build_object('count', count(*), 'amount', trim_scale(coalesce(sum(x.amount), 0))) from r x where x.org is not null),
                  '{}'::jsonb),
         coalesce((select jsonb_object_agg(m.k, trim_scale(m.v)) from (select to_char(o.day, 'YYYY-MM') k, sum(o.amount) v from own o group by 1) m), '{}'::jsonb),
         coalesce((select jsonb_object_agg(m.k, trim_scale(m.v)) from (select o.ch k, sum(o.amount) v from own o group by 1) m), '{}'::jsonb),
         coalesce((select sum(o.amount) from own o), 0)
    into v_rows, v_org, v_months, v_ch, v_tot;
  return jsonb_build_object('kind', 'parent', 'from', p_from, 'to', p_to,
    'student', jsonb_build_object('doc', v_s.id, 'sid', coalesce(nullif(btrim(coalesce(v_s."studentId", '')), ''), v_s.id),
                                  'name', btrim(coalesce(v_s.name, '')), 'short', app.short_name(v_s.name),
                                  'grade', v_s.grade, 'letter', coalesce(v_s."classLetter", '')),
    'payer', left(btrim(coalesce(p_payer, '')), 120),
    'rows', v_rows, 'months', v_months, 'byChannel', v_ch, 'orgPaid', v_org, 'total', trim_scale(v_tot));
end $$;
revoke all on function app.fin_cert_parent(text, date, date, text) from public, anon, authenticated;

-- Ish beruvchi dalolatnomasi ma'lumoti: tashkilot to'lagan o'quvchilar (davr yili boshidan davr oxirigacha to'lagan) — davr oylari
--   fakturalari (hisoblangan) va davrda tashkilot to'lagani.
--   Audit 2026-12-15 (A3-F4): qoldiq (debt) — davr oylari fakturalari bo'yicha HALI to'lanmagan summa (hujjat tuzilgan kun holatiga; to'langan
--   summa — refund_invoice dagi qoida: 'paid' faktura — kamida faktura summasi): kim to'laganidan qat'i nazar (tashkilot, ota-ona) va qachon
--   to'langanidan qat'i nazar (oldindan / kechikib). Avval chop etilgan «To'lanmagan qoldiq» = hisoblangan − davrda tashkilot to'lagani edi:
--   yanvarda fevral uchun oldindan to'langan pul fevral dalolatnomasida «qarz», yanvarda «ortiqcha» bo'lib, birgalikda to'lashda (tashkilot +
--   ota-ona) ota-ona ulushi tashkilotdan so'ralardi. diff (hisoblangan − tashkilot to'lagani) — ma'lumot sifatida qoladi (eski hujjatlar shakli).
create or replace function app.fin_cert_employer(p_cp text, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_c public.fin_counterparties%rowtype; v_rows jsonb; v_ch numeric; v_pd numeric; v_y0 date := date_trunc('year', p_to)::date; v_db numeric;
begin
  select c.* into v_c from public.fin_counterparties c where c.id = btrim(coalesce(p_cp, ''));
  if v_c.id is null or v_c.kind <> 'org' then
    raise exception 'Tashkilot (kontragent turi «tashkilot») topilmadi' using errcode = 'P0002', hint = 'fin:cert_party';
  end if;
  with pays as (
    select p.id, p."studentId" as sid, p.amount, l.day
      from public.fin_bank_lines l join public.payments p on p.id = l."linkId"
     where l."linkSrc" = 'pay' and l.state = 'done' and l.dir = 'in' and l."counterpartyId" = v_c.id
       and app.counts_as_receipt(p.id, p.status, p.provider, p.amount) and coalesce(p."studentId", '') <> ''
       and l.day between least(v_y0, p_from) and p_to
  ), studs as (select distinct sid from pays),
  rows as (
    select s.sid, t.id as doc, btrim(coalesce(t.name, '')) as name, t.grade, coalesce(t."classLetter", '') as letter,
           coalesce(iv.charged, 0) as charged, coalesce(iv.debt, 0) as debt,
           coalesce((select sum(x.amount) from pays x where x.sid = s.sid and x.day between p_from and p_to), 0) as paid
      from studs s left join public.students t on t.id = s.sid or t."studentId" = s.sid
      left join lateral (
        select sum(coalesce(i.amount, 0)) as charged,
               sum(greatest(coalesce(i.amount, 0) - case when i.status = 'paid' then greatest(coalesce(i."paidAmount", 0), coalesce(i.amount, 0))
                                                         else coalesce(i."paidAmount", 0) end, 0)) as debt
          from public.invoices i
         where i."studentId" in (s.sid, t.id, t."studentId") and coalesce(i.status, '') not in ('canceled', 'cancelled', 'reversed')
           and i.month between to_char(p_from, 'YYYY-MM') and to_char(p_to, 'YYYY-MM')) iv on true
  )
  select coalesce(jsonb_agg(jsonb_build_object('sid', r.sid, 'doc', r.doc, 'name', r.name, 'grade', r.grade, 'letter', r.letter,
                                               'charged', trim_scale(r.charged), 'paid', trim_scale(r.paid), 'debt', trim_scale(r.debt))
                            order by r.grade nulls last, r.name, r.sid), '[]'::jsonb),
         coalesce(sum(r.charged), 0), coalesce(sum(r.paid), 0), coalesce(sum(r.debt), 0)
    into v_rows, v_ch, v_pd, v_db from rows r;
  return jsonb_build_object('kind', 'employer', 'from', p_from, 'to', p_to,
    'party', jsonb_build_object('id', v_c.id, 'name', v_c.name, 'stir', v_c.stir, 'contractNo', v_c."contractNo",
                                'contractDate', v_c."contractDate"),
    'students', v_rows, 'charged', trim_scale(v_ch), 'paid', trim_scale(v_pd), 'total', trim_scale(v_pd), 'diff', trim_scale(v_ch - v_pd),
    'debt', trim_scale(v_db));
end $$;
revoke all on function app.fin_cert_employer(text, date, date) from public, anon, authenticated;

create or replace function app.fin_cert_rights() returns void
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if app.uid() is null or not app.fin_gl_reader() then
    raise exception 'Ma''lumotnoma faqat Direktor, Moliya menejeri va buxgalter uchun' using errcode = '42501', hint = 'fin:cert_rights';
  end if;
end $$;
revoke all on function app.fin_cert_rights() from public, anon, authenticated;

-- Audit 2026-12-15 (A8-F10): davom etayotgan davrda ma'lumotga 'end' (so'ralgan davr oxiri) qo'shiladi — hujjat kaliti; 'to' — bugungi holat
--   sanasi (chop etiladi). Yopilgan davr ma'lumoti avvalgidek (izi — fp — o'zgarmaydi).
create or replace function app.fin_cert_build(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_kind text := btrim(coalesce(p ->> 'kind', '')); v_per jsonb; v jsonb;
begin
  if v_kind not in ('parent', 'employer') then raise exception 'Hujjat turi: parent yoki employer' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_per := app.fin_cert_period(p);
  if v_kind = 'parent' then
    v := app.fin_cert_parent(p ->> 'sid', (v_per ->> 'from')::date, (v_per ->> 'to')::date, p ->> 'payer');
  else
    v := app.fin_cert_employer(p ->> 'counterpartyId', (v_per ->> 'from')::date, (v_per ->> 'to')::date);
  end if;
  if v_per ? 'end' then v := v || jsonb_build_object('end', v_per -> 'end'); end if;
  return v;
end $$;
revoke all on function app.fin_cert_build(jsonb) from public, anon, authenticated;

create or replace function app.fin_cert_org() returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select jsonb_build_object('nameUz', o."nameUz", 'nameRu', o."nameRu", 'stir', o.stir, 'place', o.place, 'printLang', o."printLang")
                     from public.fin_org o where o.id = 'main'), '{}'::jsonb)
$$;
revoke all on function app.fin_cert_org() from public, anon, authenticated;

create or replace function app.fin_cert_json(p_id text) returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select jsonb_build_object('id', c.id, 'kind', c.kind, 'no', c.no, 'year', c.year, 'seq', c.seq, 'from', c."dateFrom", 'to', c."dateTo",
           'total', trim_scale(c.total), 'data', c.data, 'token', c.token, 'status', c.status,
           'replacedByNo', (select r.no from public.fin_certs r where r.id = c."replacedBy"), 'prints', c.prints,
           'issuedAt', c."issuedAt", 'issuedDay', to_char(c."issuedAt" at time zone 'Asia/Tashkent', 'YYYY-MM-DD'), 'issuedByName', c."issuedByName",
           'revokedAt', c."revokedAt", 'revokedByName', c."revokedByName", 'revokeReason', c."revokeReason", 'org', app.fin_cert_org())
    from public.fin_certs c where c.id = p_id
$$;
revoke all on function app.fin_cert_json(text) from public, anon, authenticated;

-- ---------- RPC ----------
-- Oldindan ko'rish (hech narsa yozmaydi).
create or replace function public.fin_cert_preview(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v jsonb; v_cur public.fin_certs%rowtype;
begin
  perform app.fin_cert_rights();
  v := app.fin_cert_build(coalesce(p, '{}'::jsonb));
  -- amaldagi hujjat va iz — fin_cert_issue bilan bir xil qoida (audit 2026-12-15, A8-F10: davom etayotgan davr — so'ralgan oxir bo'yicha)
  select c.* into v_cur from public.fin_certs c
   where c.kind = v ->> 'kind' and c.subject = case when v ->> 'kind' = 'parent' then v #>> '{student,doc}' else v #>> '{party,id}' end
     and c."dateFrom" = (v ->> 'from')::date and c.status = 'active'
     and (c."dateTo" = (v ->> 'to')::date or (v ? 'end' and c.data ->> 'end' = v ->> 'end'))
   order by (c.data ->> 'end' is not distinct from v ->> 'end') desc, c."issuedAt" desc limit 1;
  return jsonb_build_object('data', v, 'org', app.fin_cert_org(),
    'current', case when v_cur.id is null then null
                    else jsonb_build_object('id', v_cur.id, 'no', v_cur.no, 'prints', v_cur.prints,
                           'same', v_cur.fp = md5((case when v ? 'end' then v || jsonb_build_object('to', v -> 'end') else v end)::text)) end);
end $$;
revoke all on function public.fin_cert_preview(jsonb) from public, anon;
grant execute on function public.fin_cert_preview(jsonb) to authenticated;

-- Berish / qayta chop etish. Bir xil ma'lumot — o'sha raqam (prints + 1); boshqacha — yangi raqam, eskisi almashtirilgan.
--   Audit 2026-12-15 (A8-F10): davom etayotgan davr (ma'lumotda 'end') — amaldagi hujjat so'ralgan davr bo'yicha topiladi (oxiri bugunga
--   qisqartirilgan "dateTo" emas), iz (fp) bugungi holat sanasisiz ('to' o'rniga 'end'): to'lovlar o'zgarmagan bo'lsa ertasi kuni ham o'sha
--   raqam (chop etiladigan holat sanasi — birinchi berilgan kun), o'zgargan bo'lsa yangi raqam va eskisi «almashtirilgan». Avval kalitda
--   bugungi sana bo'lgani uchun har kuni yangi raqam berilib, eskisi ham amalda qolardi. Yopilgan davr — avvalgidek (iz ham o'sha).
create or replace function public.fin_cert_issue(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v jsonb; v_kind text; v_subj text; v_from date; v_to date; v_fp text; v_cur public.fin_certs%rowtype; v_uid text := app.uid();
        v_year int := extract(year from app.fin_today())::int; v_seq int; v_id text; v_no text; v_prev text;
begin
  perform app.fin_cert_rights();
  v := app.fin_cert_build(coalesce(p, '{}'::jsonb));
  v_kind := v ->> 'kind'; v_from := (v ->> 'from')::date; v_to := (v ->> 'to')::date;
  v_subj := case when v_kind = 'parent' then v #>> '{student,doc}' else v #>> '{party,id}' end;
  if (v ->> 'total')::numeric <= 0 and (v_kind = 'parent' or jsonb_array_length(v -> 'students') = 0) then
    raise exception 'Davrda to''lov yo''q — hujjat berilmaydi' using errcode = '22023', hint = 'fin:cert_empty';
  end if;
  v_fp := md5((case when v ? 'end' then v || jsonb_build_object('to', v -> 'end') else v end)::text);
  perform pg_advisory_xact_lock(hashtext('iqror_cert:' || v_kind || ':' || v_subj));
  v_prev := current_setting('iqror.fin_cert_rpc', true);
  perform set_config('iqror.fin_cert_rpc', '1', true);
  select c.* into v_cur from public.fin_certs c
   where c.kind = v_kind and c.subject = v_subj and c."dateFrom" = v_from and c.status = 'active'
     and (c."dateTo" = v_to or (v ? 'end' and c.data ->> 'end' = v ->> 'end'))
   order by (c.data ->> 'end' is not distinct from v ->> 'end') desc, c."issuedAt" desc limit 1 for update;
  if v_cur.id is not null and v_cur.fp = v_fp then
    update public.fin_certs set prints = prints + 1, "lastPrintAt" = app.fin_now() where id = v_cur.id;
    perform set_config('iqror.fin_cert_rpc', coalesce(v_prev, ''), true);
    return app.fin_cert_json(v_cur.id) || jsonb_build_object('reprint', true);
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror_cert_no:' || v_kind || ':' || v_year));
  select coalesce(max(c.seq), 0) + 1 into v_seq from public.fin_certs c where c.kind = v_kind and c.year = v_year;
  v_id := 'ct_' || replace(gen_random_uuid()::text, '-', '');
  v_no := case when v_kind = 'parent' then 'OM-' else 'ID-' end || v_year || '/' || lpad(v_seq::text, 4, '0');   -- lotin prefiks (egasi, 2026-12-18)
  -- eski hujjat (boshqa ma'lumot) — almashtirilgan, QR sahifasi yangi raqamni ko'rsatadi; o'sha kalitli ("dateTo" ham bugun) boshqa amaldagi
  --   hujjat bo'lsa — u ham (fin_certs_active_uq)
  update public.fin_certs set status = 'replaced', "replacedBy" = v_id
   where kind = v_kind and subject = v_subj and "dateFrom" = v_from and status = 'active' and (id = v_cur.id or "dateTo" = v_to);
  insert into public.fin_certs (id, kind, year, seq, no, subject, "dateFrom", "dateTo", total, data, fp, token, "issuedBy", "issuedByName", "issuedAt", "lastPrintAt")
  values (v_id, v_kind, v_year, v_seq, v_no, v_subj, v_from, v_to, (v ->> 'total')::numeric, v, v_fp, replace(gen_random_uuid()::text, '-', ''),
          v_uid, app.fin_exp_who(v_uid), app.fin_now(), app.fin_now());
  perform set_config('iqror.fin_cert_rpc', coalesce(v_prev, ''), true);
  return app.fin_cert_json(v_id) || jsonb_build_object('reprint', false, 'replacedNo', v_cur.no);
end $$;
revoke all on function public.fin_cert_issue(jsonb) from public, anon;
grant execute on function public.fin_cert_issue(jsonb) to authenticated;

-- Jurnal: {year, kind, q, status}. Eng yangisi birinchi, ko'pi bilan 500.
create or replace function public.fin_cert_list(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_year int; v_kind text := btrim(coalesce(p ->> 'kind', '')); v_q text := lower(btrim(coalesce(p ->> 'q', '')));
        v_st text := btrim(coalesce(p ->> 'status', '')); v_rows jsonb;
begin
  perform app.fin_cert_rights();
  if coalesce(p ->> 'year', '') !~ '^(20[2-9][0-9])?$' then raise exception 'Yil: YYYY' using errcode = '22023', hint = 'fin:bad_input'; end if;
  v_year := coalesce(nullif(p ->> 'year', '')::int, extract(year from app.fin_today())::int);
  if v_kind not in ('', 'parent', 'employer') or v_st not in ('', 'active', 'replaced', 'revoked') then
    raise exception 'Filtr noto''g''ri' using errcode = '22023', hint = 'fin:bad_input';
  end if;
  select coalesce(jsonb_agg(x order by x ->> 'kind', (x ->> 'seq')::int desc), '[]'::jsonb) into v_rows from (
    select jsonb_build_object('id', c.id, 'kind', c.kind, 'no', c.no, 'seq', c.seq, 'from', c."dateFrom", 'to', c."dateTo", 'total', trim_scale(c.total),
             'who', case when c.kind = 'parent' then c.data #>> '{student,name}' else c.data #>> '{party,name}' end,
             'grade', c.data #>> '{student,grade}', 'payer', c.data ->> 'payer', 'status', c.status,
             'replacedByNo', (select r.no from public.fin_certs r where r.id = c."replacedBy"), 'prints', c.prints,
             'issuedDay', to_char(c."issuedAt" at time zone 'Asia/Tashkent', 'YYYY-MM-DD'), 'issuedByName', c."issuedByName",
             'revokeReason', c."revokeReason") as x
      from public.fin_certs c
     where c.year = v_year and (v_kind = '' or c.kind = v_kind) and (v_st = '' or c.status = v_st)
       and (v_q = '' or lower(c.no) like '%' || v_q || '%' or lower(coalesce(c.data #>> '{student,name}', c.data #>> '{party,name}', '')) like '%' || v_q || '%'
            or lower(coalesce(c.data #>> '{student,sid}', '')) = v_q)
     order by c."issuedAt" desc limit 500) s;
  return jsonb_build_object('year', v_year, 'rows', v_rows,
    'counts', (select jsonb_build_object('parent', count(*) filter (where kind = 'parent'), 'employer', count(*) filter (where kind = 'employer'),
                                         'revoked', count(*) filter (where status = 'revoked'))
                 from public.fin_certs where year = v_year));
end $$;
revoke all on function public.fin_cert_list(jsonb) from public, anon;
grant execute on function public.fin_cert_list(jsonb) to authenticated;

-- Bitta hujjat (qayta chop etish uchun): {id, print: true} — nusxa soni oshadi (faqat aktiv hujjatda).
create or replace function public.fin_cert_get(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_id text := btrim(coalesce(p ->> 'id', '')); v_c public.fin_certs%rowtype; v_prev text;
begin
  perform app.fin_cert_rights();
  select c.* into v_c from public.fin_certs c where c.id = v_id;
  if v_c.id is null then raise exception 'Hujjat topilmadi' using errcode = 'P0002', hint = 'fin:cert_missing'; end if;
  if coalesce((p ->> 'print')::boolean, false) then
    if v_c.status <> 'active' then
      raise exception 'Almashtirilgan yoki bekor qilingan hujjat chop etilmaydi' using errcode = '22023', hint = 'fin:cert_inactive';
    end if;
    v_prev := current_setting('iqror.fin_cert_rpc', true);
    perform set_config('iqror.fin_cert_rpc', '1', true);
    update public.fin_certs set prints = prints + 1, "lastPrintAt" = app.fin_now() where id = v_c.id;
    perform set_config('iqror.fin_cert_rpc', coalesce(v_prev, ''), true);
  end if;
  return app.fin_cert_json(v_c.id);
end $$;
revoke all on function public.fin_cert_get(jsonb) from public, anon;
grant execute on function public.fin_cert_get(jsonb) to authenticated;

-- Bekor qilish: {id, reason} (kamida 5 belgi).
create or replace function public.fin_cert_revoke(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_id text := btrim(coalesce(p ->> 'id', '')); v_r text := btrim(coalesce(p ->> 'reason', '')); v_c public.fin_certs%rowtype;
        v_uid text := app.uid(); v_prev text;
begin
  perform app.fin_cert_rights();
  if length(v_r) < 5 or length(v_r) > 300 then raise exception 'Sabab (5–300 belgi)' using errcode = '22023', hint = 'fin:bad_input'; end if;
  select c.* into v_c from public.fin_certs c where c.id = v_id for update;
  if v_c.id is null then raise exception 'Hujjat topilmadi' using errcode = 'P0002', hint = 'fin:cert_missing'; end if;
  if v_c.status <> 'active' then raise exception 'Hujjat allaqachon almashtirilgan yoki bekor qilingan' using errcode = '22023', hint = 'fin:cert_inactive'; end if;
  v_prev := current_setting('iqror.fin_cert_rpc', true);
  perform set_config('iqror.fin_cert_rpc', '1', true);
  update public.fin_certs set status = 'revoked', "revokedAt" = app.fin_now(), "revokedBy" = v_uid, "revokedByName" = app.fin_exp_who(v_uid), "revokeReason" = v_r
   where id = v_c.id;
  perform set_config('iqror.fin_cert_rpc', coalesce(v_prev, ''), true);
  return app.fin_cert_json(v_c.id);
end $$;
revoke all on function public.fin_cert_revoke(jsonb) from public, anon;
grant execute on function public.fin_cert_revoke(jsonb) to authenticated;

-- QR tekshiruvi (verify.html?c=): mehmon ham. Nomi verify_patta kabi — moliya nomlari doirasidan tashqarida, ataylab ochiq, faqat kalit bo'yicha.
--   Qaytaradi: tur, raqam, holat (amalda / almashtirilgan → yangi raqam / bekor qilingan va sanasi), berilgan kun, davr, summa, tashkilot nomi;
--   ota-ona ma'lumotnomasida — o'quvchining qisqa ismi va sinfi, dalolatnomada — to'lovchi tashkilot nomi va o'quvchilar soni.
--   To'lovchi ota-ona ismi, to'lovlar ro'yxati, o'quvchi ID — QAYTARILMAYDI.
create or replace function public.verify_cert(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_c public.fin_certs%rowtype; v_org text;
begin
  p_token := lower(btrim(coalesce(p_token, '')));
  if p_token !~ '^[0-9a-f]{32}$' then return jsonb_build_object('valid', false); end if;
  select c.* into v_c from public.fin_certs c where c.token = p_token;
  if v_c.id is null then return jsonb_build_object('valid', false); end if;
  select coalesce(nullif(btrim(o."nameUz"), ''), nullif(btrim(o."nameRu"), ''), '') into v_org from public.fin_org o where o.id = 'main';
  return jsonb_build_object('valid', true, 'kind', v_c.kind, 'no', v_c.no, 'status', v_c.status,
    'issuedDay', to_char(v_c."issuedAt" at time zone 'Asia/Tashkent', 'YYYY-MM-DD'), 'from', v_c."dateFrom", 'to', v_c."dateTo",
    'total', trim_scale(v_c.total), 'org', coalesce(v_org, ''),
    'student', case when v_c.kind = 'parent' then v_c.data #>> '{student,short}' end,
    'grade', case when v_c.kind = 'parent' then v_c.data #>> '{student,grade}' end,
    'party', case when v_c.kind = 'employer' then v_c.data #>> '{party,name}' end,
    'students', case when v_c.kind = 'employer' then jsonb_array_length(v_c.data -> 'students') end,
    'replacedByNo', (select r.no from public.fin_certs r where r.id = v_c."replacedBy"),
    'revokedDay', to_char(v_c."revokedAt" at time zone 'Asia/Tashkent', 'YYYY-MM-DD'));
end $$;
revoke all on function public.verify_cert(text) from public;
grant execute on function public.verify_cert(text) to anon, authenticated, service_role;
