\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: chat.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh)'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- CHAT (egasi, 2026-12-24): o'qituvchi va o'quvchi suhbati — HAR SINF VA HAR FAN ALOHIDA.
--   (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida: bash deploy.sh yoki migration/chain.sh | psql)
--
-- Xona = sinf ("classKey") × fan (subject). Xonada ikki xil yozishma:
--   "studentId" is null — «Umumiy chat»: sinfning hammasi o'qiydi. Kim yozadi — sozlama ("classWrite"): teacher — faqat shu fan o'qituvchisi;
--                         student — o'quvchi hisoblari ham; family — ota-ona hisoblari ham (standart; egasi, 2026-12-25: «O'quvchilar ham yozsin»,
--                         «O'quvchi asosan ota-ona telefonidan foydalanib kiradi. Shuning uchun shu kabinetdan yoza olsin»).
--                         Ota-ona hisobidan yozilgan xabar tanlangan farzand nomi va «ota-ona hisobi» belgisi bilan chiqadi ("parentMode" = write bo'lsa).
--                         Uy vazifasini har doim faqat o'qituvchi beradi;
--   "studentId" = X     — «Maxsus chat»: o'quvchi X bilan shu fan o'qituvchisi orasidagi yozishma; sinfdoshlari KO'RMAYDI.
-- Kim (app.chat_acc):
--   * o'qituvchi — shu sinf VA shu fan o'ziga biriktirilgan bo'lsa (users."assignedClasses" / "assignedSubjects" — baho, uy vazifasi bilan
--     bir xil). Biriktirish «sinflar × fanlar» bo'lgani uchun ortiqcha juftlik chiqishi mumkin (5-B da rus tili, 6-A da adabiyot o'tadigan
--     o'qituvchi 5-B adabiyotini ham ko'rardi) — Direktor bunday juftlikni chat_off orqali o'chiradi;
--   * o'quvchi / ota-ona hisobi — faqat bog'langan o'quvchining HOZIRGI sinfi va faqat shu o'quvchining yozishmasi; arxivdagi (chiqqan) — yo'q;
--     ota-ona hisoblari — sozlama ("parentMode": write / read / off);
--   * Direktor — HAMMASINI o'qiydi (egasi, 2026-12-24: «Ha, ko'rsin»; chatda bu haqda doimiy yozuv turadi), yozmaydi; noo'rin xabarni yashiradi;
--   * boshqa rollar (O'IBDO', kurator, sinf rahbari, kassir …) — yo'q.
--   * Kabinet («oila ko'rinishi», p_family = true; egasi, 2026-12-25): xodimlik roli hisobga olinmaydi, faqat hisobga bog'langan o'z farzandi.
--     Direktor yoki o'qituvchi ham ota-ona bo'lishi mumkin: o'z farzandi chatida «ota-ona hisobi» bo'lib yozadi, boshqalarning chatiga yo'l ochilmaydi.
-- Jadvallarga to'g'ridan-to'g'ri (REST) kirish HECH KIMGA yo'q — faqat quyidagi funksiyalar; har biri app.chat_acc dan o'tadi.
-- Fayllar: yopiq «chat» bucket. Avval chat_upload ruxsat va hajmni tekshirib yo'l beradi, storage policy faqat SHU yo'lga yuklatadi;
--   chat_send faylning haqiqiy hajmi va turini storage yozuvidan tekshiradi. Ochish — imzolangan qisqa havola (storage policy: app.chat_file_read).
-- Hajm: fayl chegarasi, kunlik chegara va JAMI chegara (chat_settings, Direktor o'zgartiradi) — jami to'lsa yangi fayl olinmaydi, matn ishlayveradi.
-- Yillik tozalash: har 30-iyun tugashi bilan (1-iyul 00:00 Toshkent) shu paytgacha yozilgan xabar va fayllar o'chiriladi
--   (auth/chat-cleanup.cjs — auth xizmati ichida, har soatda tekshiradi; server o'chiq bo'lgan bo'lsa — yoqilgach). Faqat chat_* jadvallari va
--   «chat» bucket — baho, uy vazifasi, davomat, moliyaga tegmaydi.
-- Idempotent.
-- =====================================================================

create table if not exists public.chat_settings (
  id             text primary key default 'main' check (id = 'main'),
  enabled        boolean not null default true,
  "parentMode"   text    not null default 'write' check ("parentMode" in ('write', 'read', 'off')),
  "familyVideo"  boolean not null default false,                                   -- o'quvchi video yubora oladimi
  "imageMb"      int     not null default 5   check ("imageMb"   between 1 and 20),
  "pdfMb"        int     not null default 10  check ("pdfMb"     between 1 and 20),
  "videoMb"      int     not null default 20  check ("videoMb"   between 1 and 20), -- 1 MB = 1 000 000 bayt: 20 MB nginx 20m chegarasiga (sarlavhasi bilan) sig'adi
  "staffDayMb"   int     not null default 100 check ("staffDayMb"  between 1 and 2000),
  "familyDayMb"  int     not null default 15  check ("familyDayMb" between 1 and 500),
  "totalGb"      int     not null default 10  check ("totalGb"   between 1 and 500),
  "familyDayMsgs" int    not null default 60  check ("familyDayMsgs" between 1 and 1000),
  "warnDays"     int     not null default 15  check ("warnDays"  between 1 and 60),
  "updatedAt"    timestamptz not null default now(),
  "updatedBy"    text
);
-- Umumiy chatga kim yozadi (2026-12-25). Alohida qo'shiladi: jonli bazada jadval va «main» qatori allaqachon bor.
alter table public.chat_settings add column if not exists "classWrite" text not null default 'family' check ("classWrite" in ('teacher', 'student', 'family'));
insert into public.chat_settings (id) values ('main') on conflict (id) do nothing;

create table if not exists public.chat_messages (
  id           uuid primary key,
  seq          bigint generated always as identity unique,
  "classKey"   text not null,
  subject      text not null,
  "studentId"  text,                                      -- null — «Umumiy chat»
  kind         text not null default 'msg' check (kind in ('msg', 'homework')),
  body         text not null default '' check (length(body) <= 4000),
  "dueDate"    text check ("dueDate" is null or "dueDate" ~ '^\d{4}-\d{2}-\d{2}$'),
  "authorUid"  text not null,
  "authorName" text not null default '',
  "authorRole" text not null check ("authorRole" in ('teacher', 'student', 'parent')),
  "createdAt"  timestamptz not null default now(),
  "deletedAt"  timestamptz,
  "deletedBy"  text,
  "deletedByRole" text
);
create index if not exists chat_messages_room_idx on public.chat_messages ("classKey", subject, "studentId", seq desc);
create index if not exists chat_messages_at_idx   on public.chat_messages ("createdAt");
create index if not exists chat_messages_author_idx on public.chat_messages ("authorUid", "createdAt");

create table if not exists public.chat_files (
  id           uuid primary key default gen_random_uuid(),
  "messageId"  uuid references public.chat_messages(id) on delete restrict,   -- null — yuklanmoqda (hali yuborilmagan)
  path         text not null unique,
  name         text not null,
  mime         text not null,
  size         bigint not null check (size > 0),
  "classKey"   text not null,
  subject      text not null,
  "studentId"  text,
  "uploadedBy" text not null,
  "createdAt"  timestamptz not null default now()
);
create index if not exists chat_files_msg_idx on public.chat_files ("messageId");
create index if not exists chat_files_by_idx  on public.chat_files ("uploadedBy", "createdAt");

create table if not exists public.chat_reads (
  uid         text not null,
  "classKey"  text not null,
  subject     text not null,
  "studentId" text not null default '',                   -- '' — «Umumiy chat»
  seq         bigint not null default 0,
  "readAt"    timestamptz not null default now(),
  primary key (uid, "classKey", subject, "studentId")
);

create table if not exists public.chat_reports (
  id           uuid primary key default gen_random_uuid(),
  "messageId"  uuid not null references public.chat_messages(id) on delete cascade,
  "byUid"      text not null,
  "byName"     text not null default '',
  reason       text not null default '' check (length(reason) <= 500),
  "createdAt"  timestamptz not null default now(),
  "doneAt"     timestamptz,
  "doneBy"     text,
  unique ("messageId", "byUid")
);

-- Direktor o'chirgan juftliklar: shu o'qituvchi shu sinfda shu fanni o'tmaydi (biriktirish «sinflar × fanlar» bo'lgani uchun).
create table if not exists public.chat_off (
  uid        text not null,
  "classKey" text not null,
  subject    text not null,
  "byUid"    text,
  "at"       timestamptz not null default now(),
  primary key (uid, "classKey", subject)
);

create table if not exists public.chat_purges (
  id        bigint generated always as identity primary key,
  cutoff    timestamptz not null,
  "at"      timestamptz not null default now(),
  messages  int not null default 0,
  files     int not null default 0,
  bytes     bigint not null default 0
);

do $$
declare t text;
begin
  foreach t in array array['chat_settings', 'chat_messages', 'chat_files', 'chat_reads', 'chat_reports', 'chat_off', 'chat_purges'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;

-- ---------- 1) Kim kim ----------
create or replace function app.chat_cfg() returns public.chat_settings
language sql stable security definer set search_path = public, app, pg_temp as $$
  select s from public.chat_settings s where s.id = 'main'
$$;

-- O'quvchi hozir o'qiyaptimi (arxivda emas) — my_child_class_keys bilan bir xil qoida.
create or replace function app.chat_active(s public.students) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select not (coalesce(s."payStatus", '') = 'chiqdi'
              and case when left(coalesce(s."exitAt", ''), 10) ~ '^\d{4}-\d{2}-\d{2}$' then left(s."exitAt", 10)
                       when left(coalesce(s."stopFrom", ''), 10) ~ '^\d{4}-\d{2}-\d{2}$' then left(s."stopFrom", 10)
                       else '' end <= to_char(app.tashkent_now(), 'YYYY-MM-DD'))
$$;

-- Sinfning hozirgi o'quvchilari. sid — "studentId", bo'lmasa hujjat id'si (admin.html bilan bir xil).
create or replace function app.chat_class_pupils(p_ck text) returns table (sid text, name text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select distinct on (coalesce(nullif(s."studentId", ''), s.id)) coalesce(nullif(s."studentId", ''), s.id), coalesce(s.name, '')
    from public.students s
   where app.student_class_key(s.lang, s.grade, s."classLetter", s.track) = p_ck and app.chat_active(s)
   order by 1
$$;

-- Chaqiruvchining (faol bog'langan) o'quvchilari: hozirgi sinfi bilan.
create or replace function app.chat_my_kids() returns table (sid text, name text, ck text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select distinct coalesce(nullif(s."studentId", ''), s.id), coalesce(s.name, ''), app.student_class_key(s.lang, s.grade, s."classLetter", s.track)
    from public.child_claims cc join public.students s on s.id = app.claim_row(cc."studentId", cc.code)
   where app.uid() is not null and cc.uid = app.uid() and coalesce(nullif(cc.status, ''), 'active') = 'active'
     and coalesce(s.grade, 0) > 0
     and app.chat_active(s) and app.owns_child(coalesce(nullif(s."studentId", ''), s.id))
$$;

-- Shu sinfda shu fanni o'tadigan faol o'qituvchilar.
create or replace function app.chat_teachers(p_ck text, p_subj text) returns table (uid text, name text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select u.id, coalesce(nullif(btrim(u.name), ''), 'O''qituvchi') from public.users u
   where coalesce(nullif(u.status, ''), 'active') = 'active' and app.u_has(u.role, u."extraRoles", 'teacher')
     and jsonb_typeof(u."assignedClasses") = 'array' and u."assignedClasses" ? p_ck
     and jsonb_typeof(u."assignedSubjects") = 'array' and u."assignedSubjects" ? p_subj
     and not exists (select 1 from public.chat_off o where o.uid = u.id and o."classKey" = p_ck and o.subject = p_subj)
$$;

create or replace function app.chat_teaches(p_ck text, p_subj text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select app.uid() is not null and exists (select 1 from app.chat_teachers(p_ck, p_subj) t where t.uid = app.uid())
$$;

-- O'qish huquqi: 'admin' | 'teacher' | 'student' | 'parent' | null. p_sid null — «Umumiy chat».
-- p_family — kabinet (oila) ko'rinishi: xodim roli hisobga olinmaydi, faqat chaqiruvchining O'ZIGA BOG'LANGAN farzandi. Farzandi shu maktabda
--   o'qiydigan Direktor yoki o'qituvchi kabinetida ota-ona bo'lib o'qiydi va yozadi; bog'lanmagan bola yoki boshqa sinf chati — null.
drop function if exists app.chat_acc(text, text, text);         -- 2026-12-25 gacha: p_family siz
drop function if exists app.chat_acc_write(text, text, text);
create or replace function app.chat_acc(p_ck text, p_subj text, p_sid text, p_family boolean default false) returns text
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare c public.chat_settings := app.chat_cfg(); v_role text; v_fam boolean := coalesce(p_family, false);
begin
  if app.uid() is null or coalesce(p_ck, '') = '' or coalesce(p_subj, '') = '' then return null; end if;
  if not v_fam and app.is_admin() then return 'admin'; end if;
  if not coalesce(c.enabled, false) then return null; end if;
  if not v_fam and app.chat_teaches(p_ck, p_subj) then return 'teacher'; end if;
  if exists (select 1 from app.chat_my_kids() k where k.ck = p_ck and (p_sid is null or k.sid = p_sid)) then
    select u.role into v_role from public.users u where u.id = app.uid();
    if v_role = 'student' then return 'student'; end if;
    return case when c."parentMode" = 'off' then null else 'parent' end;
  end if;
  return null;
end $$;

-- Yozish huquqi — o'qishdan tor: Direktor yozmaydi (faqat kabinetida, o'z farzandining ota-onasi bo'lib — p_family); «Umumiy chat»ga — sozlama bo'yicha ("classWrite"); o'qituvchisi yo'q fanga o'quvchi yozmaydi;
--   o'qituvchi faqat hozir shu sinfda o'qiyotgan o'quvchiga yozadi. Xato matni bilan to'xtaydi, aks holda rolni qaytaradi.
create or replace function app.chat_acc_write(p_ck text, p_subj text, p_sid text, p_family boolean default false) returns text
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare c public.chat_settings := app.chat_cfg(); v text := app.chat_acc(p_ck, p_subj, p_sid, p_family);
begin
  if v is null then raise exception 'Bu chat sizga biriktirilmagan' using errcode = '42501'; end if;
  if v = 'admin' then raise exception 'Direktor chatni faqat o''qiydi' using errcode = '42501'; end if;
  if v = 'teacher' then
    if p_sid is not null and not exists (select 1 from app.chat_class_pupils(p_ck) p where p.sid = p_sid) then
      raise exception 'O''quvchi hozir bu sinfda emas' using errcode = '42501';
    end if;
    return v;
  end if;
  if p_sid is null and c."classWrite" = 'teacher' then raise exception 'Umumiy chatga faqat o''qituvchi yozadi' using errcode = '42501'; end if;
  if p_sid is null and v = 'parent' and c."classWrite" <> 'family' then raise exception 'Umumiy chatni ota-ona hisobi faqat o''qiydi' using errcode = '42501'; end if;
  if v = 'parent' and c."parentMode" <> 'write' then raise exception 'Ota-ona hisobidan faqat o''qish mumkin' using errcode = '42501'; end if;
  if not exists (select 1 from app.chat_teachers(p_ck, p_subj)) then
    raise exception 'Bu fanga hozir o''qituvchi biriktirilmagan' using errcode = '42501';
  end if;
  return v;
end $$;

-- ---------- 2) Tozalash chegarasi ----------
-- Oxirgi tugagan 30-iyun: eng yaqin o'tgan 1-iyul 00:00 (Toshkent). Shu paytdan OLDIN yozilganlar o'chiriladi.
create or replace function app.chat_cutoff() returns timestamptz
language sql stable security definer set search_path = public, app, pg_temp as $$
  select (make_date(extract(year from t.n)::int - case when to_char(t.n, 'MMDD') >= '0701' then 0 else 1 end, 7, 1)::timestamp) at time zone 'Asia/Tashkent'
    from (select app.tashkent_now() as n) t
$$;

-- ---------- 3) Fayllar ----------
-- Storage yozuvi: haqiqiy hajm va tur (topilmasa — qator yo'q).
create or replace function app.chat_obj(p_path text) returns table (size bigint, mime text)
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if to_regclass('storage.objects') is null then return; end if;
  return query execute $q$select nullif(o.metadata ->> 'size', '')::bigint, lower(split_part(coalesce(o.metadata ->> 'mimetype', ''), ';', 1))
                            from storage.objects o where o.bucket_id = 'chat' and o.name = $1$q$ using p_path;
end $$;

-- Storage policy: o'qish — xabar yozishmasini o'qiy oladigan (yashirilgan xabar fayli — faqat Direktor) yoki hozir yuklayotgan odam.
create or replace function app.chat_file_read(p_path text) returns boolean
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare f public.chat_files; v_del timestamptz; v text;
begin
  if app.uid() is null then return false; end if;
  select * into f from public.chat_files x where x.path = p_path;
  if not found then return false; end if;
  if f."messageId" is null then return f."uploadedBy" = app.uid(); end if;
  v := app.chat_acc(f."classKey", f.subject, f."studentId");
  if v is null then return false; end if;
  select m."deletedAt" into v_del from public.chat_messages m where m.id = f."messageId";
  return v_del is null or v = 'admin';
end $$;
-- Yuklash — faqat o'zi olgan (chat_upload), hali yuborilmagan, 1 soatdan eskirmagan yo'lga va huquq hali bor bo'lsa.
create or replace function app.chat_file_put(p_path text) returns boolean
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  return app.uid() is not null and exists (select 1 from public.chat_files f
          where f.path = p_path and f."uploadedBy" = app.uid() and f."messageId" is null and f."createdAt" > now() - interval '1 hour'
            and (app.chat_acc(f."classKey", f.subject, f."studentId") in ('teacher', 'student', 'parent')
                 or app.chat_acc(f."classKey", f.subject, f."studentId", true) is not null));   -- kabinetdan yuklayotgan Direktor / o'qituvchi
end $$;

do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  if exists (select 1 from information_schema.columns
              where table_schema = 'storage' and table_name = 'buckets' and column_name = 'file_size_limit')
     and exists (select 1 from information_schema.columns
              where table_schema = 'storage' and table_name = 'buckets' and column_name = 'allowed_mime_types') then
    execute $q$insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
               values ('chat', 'chat', false, 20971520, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf', 'video/mp4', 'video/quicktime', 'video/webm'])
               on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                                              allowed_mime_types = excluded.allowed_mime_types$q$;
  else
    execute $q$insert into storage.buckets (id, name, public) values ('chat', 'chat', false)
               on conflict (id) do update set public = false$q$;
  end if;
end $$;
do $$
begin
  if to_regclass('storage.objects') is null then return; end if;
  execute 'drop policy if exists iqror_chat_read on storage.objects';
  execute $q$create policy iqror_chat_read on storage.objects for select to authenticated
             using ( bucket_id = 'chat' and app.chat_file_read(name) )$q$;
  execute 'drop policy if exists iqror_chat_insert on storage.objects';
  execute $q$create policy iqror_chat_insert on storage.objects for insert to authenticated
             with check ( bucket_id = 'chat' and app.chat_file_put(name) )$q$;
end $$;

-- Fayl uchun joy so'rash: huquq, tur, hajm, kunlik va jami chegaralar. Javob: {id, path}.
drop function if exists public.chat_upload(text, text, text, text, text, bigint);   -- 2026-12-25 gacha: p_family siz
create or replace function public.chat_upload(p_class text, p_subject text, p_student text, p_name text, p_mime text, p_size bigint, p_family boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare c public.chat_settings := app.chat_cfg(); v_sid text := nullif(p_student, ''); v_acc text; v_ext text; v_max int; v_day bigint; v_tot bigint;
        v_id uuid := gen_random_uuid(); v_path text; v_mime text := lower(split_part(coalesce(p_mime, ''), ';', 1));
        v_from timestamptz := date_trunc('day', app.tashkent_now()) at time zone 'Asia/Tashkent';
begin
  v_acc := app.chat_acc_write(p_class, p_subject, v_sid, p_family);
  v_ext := case v_mime when 'image/jpeg' then 'jpg' when 'image/png' then 'png' when 'image/webp' then 'webp' when 'application/pdf' then 'pdf'
                       when 'video/mp4' then 'mp4' when 'video/quicktime' then 'mov' when 'video/webm' then 'webm' end;
  if v_ext is null then raise exception 'Faqat rasm (JPG, PNG, WEBP), PDF yoki video (MP4, MOV, WEBM) yuborish mumkin' using errcode = '22023'; end if;
  if v_mime like 'video/%' and v_acc <> 'teacher' and not c."familyVideo" then
    raise exception 'Videoni faqat o''qituvchi yuboradi' using errcode = '22023';
  end if;
  v_max := case when v_mime like 'video/%' then c."videoMb" when v_mime = 'application/pdf' then c."pdfMb" else c."imageMb" end;
  if coalesce(p_size, 0) <= 0 then raise exception 'Fayl bo''sh' using errcode = '22023'; end if;
  if p_size > v_max * 1000000::bigint then raise exception 'Fayl juda katta: ko''pi bilan % MB', v_max using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtext('iqror.chat_files'));
  select coalesce(sum(size), 0) into v_day from public.chat_files where "uploadedBy" = app.uid() and "createdAt" >= v_from;
  if v_day + p_size > (case when v_acc = 'teacher' then c."staffDayMb" else c."familyDayMb" end) * 1000000::bigint then
    raise exception 'Bugungi fayl chegarasi tugadi (kuniga % MB)', case when v_acc = 'teacher' then c."staffDayMb" else c."familyDayMb" end using errcode = '54000';
  end if;
  select coalesce(sum(size), 0) into v_tot from public.chat_files;
  if v_tot + p_size > c."totalGb" * 1073741824::bigint then
    raise exception 'Chat uchun ajratilgan joy to''ldi — hozircha faqat matn yuborish mumkin. Direktorga ayting' using errcode = '54000';
  end if;
  v_path := app.acad_year_start(app.tashkent_now()::date)::text || '/' || coalesce(nullif(regexp_replace(p_class, '[^A-Za-z0-9_-]+', '_', 'g'), ''), 'sinf')
            || '/' || coalesce(app.mon_slug(p_subject), 'fan') || '/' || coalesce(nullif(regexp_replace(v_sid, '[^A-Za-z0-9_-]+', '_', 'g'), ''), 'sinf')
            || '/' || v_id::text || '.' || v_ext;
  insert into public.chat_files (id, path, name, mime, size, "classKey", subject, "studentId", "uploadedBy")
    values (v_id, v_path, left(coalesce(nullif(btrim(regexp_replace(coalesce(p_name, ''), '[[:cntrl:]/\\]+', ' ', 'g')), ''), 'fayl.' || v_ext), 160),
            v_mime, p_size, p_class, p_subject, v_sid, app.uid());
  return jsonb_build_object('id', v_id, 'path', v_path);
end $$;

-- ---------- 4) Xabarlar ----------
-- p_id — mijoz bergan uuid: javob yo'qolib qayta yuborilsa ikkinchi xabar chiqmaydi.
-- p_as — umumiy chatda qaysi farzand nomidan (ota-ona kabinetida tanlangan o'quvchi); shu sinfda o'qiydigan o'z farzandi bo'lishi shart.
drop function if exists public.chat_send(uuid, text, text, text, text, text, text, uuid[]);   -- 2026-12-25 gacha: p_as siz (ikki nusxa qolsa PostgREST chalkashadi)
drop function if exists public.chat_send(uuid, text, text, text, text, text, text, uuid[], text);   -- 2026-12-25 gacha: p_family siz
create or replace function public.chat_send(p_id uuid, p_class text, p_subject text, p_student text, p_body text,
                                            p_kind text default 'msg', p_due text default null, p_files uuid[] default null, p_as text default null,
                                            p_family boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp set jit = off as $$
declare c public.chat_settings := app.chat_cfg(); v_sid text := nullif(p_student, ''); v_acc text; v_body text := btrim(coalesce(p_body, ''), E' \n\r\t');
        v_kind text := coalesce(nullif(p_kind, ''), 'msg'); v_due text := nullif(p_due, ''); v_name text; v_n int; v_max int; f public.chat_files; o record;
        v_files uuid[] := array(select distinct x from unnest(coalesce(p_files, '{}'::uuid[])) x where x is not null); m public.chat_messages;
        v_from timestamptz := date_trunc('day', app.tashkent_now()) at time zone 'Asia/Tashkent';
begin
  if p_id is null then raise exception 'Xabar raqami yo''q' using errcode = '22023'; end if;
  v_acc := app.chat_acc_write(p_class, p_subject, v_sid, p_family);
  select * into m from public.chat_messages x where x.id = p_id;
  if found then
    if m."authorUid" = app.uid() then return jsonb_build_object('id', m.id, 'seq', m.seq, 'dup', true); end if;
    raise exception 'Xabar raqami band' using errcode = '23505';
  end if;
  if v_body = '' and cardinality(v_files) = 0 then raise exception 'Xabar bo''sh' using errcode = '22023'; end if;
  if length(v_body) > 4000 then raise exception 'Xabar juda uzun (ko''pi bilan 4000 belgi)' using errcode = '22023'; end if;
  if cardinality(v_files) > 5 then raise exception 'Bitta xabarga ko''pi bilan 5 ta fayl' using errcode = '22023'; end if;
  if v_kind not in ('msg', 'homework') then raise exception 'Xabar turi noto''g''ri' using errcode = '22023'; end if;
  if v_kind = 'homework' and v_acc <> 'teacher' then raise exception 'Uy vazifasini faqat o''qituvchi beradi' using errcode = '42501'; end if;
  if v_due is not null then
    if v_kind <> 'homework' then v_due := null;
    elsif v_due !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Sana noto''g''ri' using errcode = '22023'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('iqror.chat_send'), hashtext(app.uid()));
  select count(*) into v_n from public.chat_messages where "authorUid" = app.uid() and "createdAt" >= v_from
    and ("authorRole" = 'teacher') = (v_acc = 'teacher');   -- o'qituvchi-ota-ona: ikki tomon chegarasi alohida
  if v_n >= (case when v_acc = 'teacher' then 500 else c."familyDayMsgs" end) then
    raise exception 'Bugun juda ko''p xabar yuborildi — ertaga davom eting' using errcode = '54000';
  end if;
  if v_acc = 'teacher' then
    select coalesce(nullif(btrim(u.name), ''), 'O''qituvchi') into v_name from public.users u where u.id = app.uid();
  else
    -- umumiy chatda — tanlangan farzand; tanlanmagan (eski sahifa) va bir sinfda ikki farzandi bo'lsa — ikkalasining ismi
    select string_agg(k.name, ', ' order by k.name, k.sid) into v_name from app.chat_my_kids() k
     where k.ck = p_class and (coalesce(v_sid, nullif(p_as, '')) is null or k.sid = coalesce(v_sid, p_as));
    if v_name is null then raise exception 'Bu o''quvchi shu sinfda emas yoki sizga bog''lanmagan' using errcode = '42501'; end if;
  end if;
  insert into public.chat_messages (id, "classKey", subject, "studentId", kind, body, "dueDate", "authorUid", "authorName", "authorRole")
    values (p_id, p_class, p_subject, v_sid, v_kind, v_body, v_due, app.uid(), coalesce(v_name, ''), v_acc) returning * into m;
  for i in 1 .. cardinality(v_files) loop
    select * into f from public.chat_files x where x.id = v_files[i] for update;
    if not found or f."uploadedBy" <> app.uid() or f."messageId" is not null or f."classKey" <> p_class or f.subject <> p_subject
       or f."studentId" is distinct from v_sid then
      raise exception 'Fayl bu chatga tegishli emas' using errcode = '42501';
    end if;
    select * into o from app.chat_obj(f.path);
    if not found then raise exception 'Fayl yuklanmagan — qaytadan urinib ko''ring' using errcode = '22023'; end if;
    v_max := case when f.mime like 'video/%' then c."videoMb" when f.mime = 'application/pdf' then c."pdfMb" else c."imageMb" end;
    if coalesce(o.size, 0) <= 0 or o.size > v_max * 1000000::bigint then raise exception 'Fayl hajmi noto''g''ri (ko''pi bilan % MB)', v_max using errcode = '22023'; end if;
    if o.size > f.size then raise exception 'Fayl hajmi so''ralganidan katta' using errcode = '22023'; end if;
    if o.mime is distinct from f.mime then raise exception 'Fayl turi mos emas' using errcode = '22023'; end if;
    update public.chat_files set "messageId" = m.id, size = o.size where id = f.id;
  end loop;
  insert into public.chat_reads (uid, "classKey", subject, "studentId", seq) values (app.uid(), p_class, p_subject, coalesce(v_sid, ''), m.seq)
    on conflict (uid, "classKey", subject, "studentId") do update set seq = greatest(chat_reads.seq, excluded.seq), "readAt" = now();
  return jsonb_build_object('id', m.id, 'seq', m.seq);
end $$;

-- Yozishma (eng yangi p_limit ta, seq o'sish tartibida). Yashirilgan xabar matni va fayli — faqat Direktorga.
drop function if exists public.chat_list(text, text, text, bigint, int);   -- 2026-12-25 gacha: p_family siz
create or replace function public.chat_list(p_class text, p_subject text, p_student text default null, p_before bigint default null, p_limit int default 50,
                                            p_family boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp set jit = off as $$
declare v_sid text := nullif(p_student, ''); v_acc text := app.chat_acc(p_class, p_subject, v_sid, p_family); v jsonb; v_lim int := least(greatest(coalesce(p_limit, 50), 1), 100);
        v_can boolean := false;
begin
  if v_acc is null then raise exception 'Bu chat sizga biriktirilmagan' using errcode = '42501'; end if;
  begin perform app.chat_acc_write(p_class, p_subject, v_sid, p_family); v_can := true; exception when insufficient_privilege then v_can := false; end;
  select coalesce(jsonb_agg(x.j order by x.seq), '[]'::jsonb) into v from (
    select m.seq, jsonb_build_object('id', m.id, 'seq', m.seq, 'at', m."createdAt", 'kind', m.kind, 'due', m."dueDate",
             -- o'qituvchi-ota-ona: kabinetda yozgani o'qituvchi tomonida «meniki» emas (va aksincha)
             'mine', m."authorUid" = app.uid() and v_acc <> 'admin' and (m."authorRole" = 'teacher') = (v_acc = 'teacher'), 'name', m."authorName", 'role', m."authorRole", 'deleted', m."deletedAt" is not null,
             'body', case when m."deletedAt" is null or v_acc = 'admin' then m.body end,
             'deletedByRole', m."deletedByRole",
             'reported', exists (select 1 from public.chat_reports r where r."messageId" = m.id and (r."byUid" = app.uid() or (v_acc = 'admin' and r."doneAt" is null))),
             'files', case when m."deletedAt" is null or v_acc = 'admin' then
                        coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'mime', f.mime, 'size', f.size) order by f."createdAt", f.id)
                                    from public.chat_files f where f."messageId" = m.id), '[]'::jsonb) else '[]'::jsonb end) as j
      from public.chat_messages m
     where m."classKey" = p_class and m.subject = p_subject and m."studentId" is not distinct from v_sid
       and (p_before is null or m.seq < p_before)
     order by m.seq desc limit v_lim) x;
  if v_acc <> 'admin' and p_before is null and jsonb_array_length(v) > 0 then
    insert into public.chat_reads (uid, "classKey", subject, "studentId", seq)
      values (app.uid(), p_class, p_subject, coalesce(v_sid, ''), (v -> -1 ->> 'seq')::bigint)
      on conflict (uid, "classKey", subject, "studentId") do update set seq = greatest(chat_reads.seq, excluded.seq), "readAt" = now()
      where chat_reads.seq < excluded.seq;
  end if;
  return jsonb_build_object('as', v_acc, 'canWrite', v_can, 'more', jsonb_array_length(v) = v_lim, 'items', v);
end $$;

create or replace function app.chat_unread(p_ck text, p_subj text, p_sid text) returns int
language sql stable security definer set search_path = public, app, pg_temp as $$
  select count(*)::int from public.chat_messages m
   where m."classKey" = p_ck and m.subject = p_subj and m."studentId" is not distinct from p_sid and m."deletedAt" is null and m."authorUid" <> app.uid()
     and m.seq > coalesce((select r.seq from public.chat_reads r where r.uid = app.uid() and r."classKey" = p_ck and r.subject = p_subj and r."studentId" = coalesce(p_sid, '')), 0)
$$;

-- «set jit = off» (chat_rooms, chat_threads, chat_list, chat_send, chat_admin, chat_reports_list): jsonb_array_elements_text va jadval qaytaruvchi
--   funksiyalar sabab reja bahosi juda katta chiqadi va JIT har chaqiruvga 0,3–0,7 s qo'shardi; so'rovning o'zi 2–90 ms (sales-role.sql bilan bir xil yechim).
-- Foydalanuvchining xonalari + umumiy holat (chegaralar, keyingi tozalash kuni, ogohlantirish).
-- p_family — kabinet: xodim roli qanday bo'lsa ham faqat o'z farzandlarining xonalari; 'kids' — farzandlar va sinfi (xona chiqmasa, sababini aytish uchun).
drop function if exists public.chat_rooms();   -- 2026-12-25 gacha: p_family siz
create or replace function public.chat_rooms(p_family boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp set jit = off as $$
declare c public.chat_settings := app.chat_cfg(); v jsonb := '[]'::jsonb; v_end date; v_today date := app.tashkent_now()::date; v_role text; v_fam boolean := coalesce(p_family, false); v_adm boolean := app.is_admin() and not coalesce(p_family, false);
begin
  if app.uid() is null then raise exception 'Kirish kerak' using errcode = '42501'; end if;
  v_end := make_date(extract(year from v_today)::int + case when to_char(v_today, 'MMDD') >= '0701' then 1 else 0 end, 6, 30);
  if v_adm then
    select coalesce(jsonb_agg(jsonb_build_object('as', 'admin', 'classKey', x.ck, 'subject', x.subj, 'count', x.n, 'last', x.last, 'reports', x.rep,
             'teachers', coalesce((select jsonb_agg(t.name order by t.name) from app.chat_teachers(x.ck, x.subj) t), '[]'::jsonb)) order by x.rep desc, x.last desc), '[]'::jsonb)
      into v from (select m."classKey" ck, m.subject subj, count(*) n, max(m."createdAt") last,
                          count(*) filter (where exists (select 1 from public.chat_reports r where r."messageId" = m.id and r."doneAt" is null)) rep
                     from public.chat_messages m group by 1, 2) x;
  elsif c.enabled then
    select u.role into v_role from public.users u where u.id = app.uid();
    select coalesce(jsonb_agg(x.j order by x.o, x.a, x.b, x.d), '[]'::jsonb) into v from (
      select 1 o, k.ck a, s.subj b, '' d, jsonb_build_object('as', 'teacher', 'classKey', k.ck, 'subject', s.subj,
               'unreadClass', app.chat_unread(k.ck, s.subj, null),
               'unread', (select coalesce(sum(app.chat_unread(k.ck, s.subj, t.sid)), 0) from (select distinct m."studentId" sid from public.chat_messages m
                            where m."classKey" = k.ck and m.subject = s.subj and m."studentId" is not null) t)) j
        from public.users u
        cross join lateral jsonb_array_elements_text(case when jsonb_typeof(u."assignedClasses") = 'array' then u."assignedClasses" else '[]' end) k(ck)
        cross join lateral jsonb_array_elements_text(case when jsonb_typeof(u."assignedSubjects") = 'array' then u."assignedSubjects" else '[]' end) s(subj)
       where not v_fam and u.id = app.uid() and app.chat_teaches(k.ck, s.subj)
      union all
      select 2, k.name, s.subj, k.sid, jsonb_build_object('as', case when v_role = 'student' then 'student' else 'parent' end, 'classKey', k.ck, 'subject', s.subj,
               'studentId', k.sid, 'studentName', k.name,
               'teachers', coalesce((select jsonb_agg(t.name order by t.name) from app.chat_teachers(k.ck, s.subj) t), '[]'::jsonb),
               'unreadClass', app.chat_unread(k.ck, s.subj, null), 'unread', app.chat_unread(k.ck, s.subj, k.sid))
        from app.chat_my_kids() k
        cross join lateral (
          select e.subj from public.users u2
            cross join lateral jsonb_array_elements_text(case when jsonb_typeof(u2."assignedSubjects") = 'array' then u2."assignedSubjects" else '[]' end) e(subj)
           where jsonb_typeof(u2."assignedClasses") = 'array' and u2."assignedClasses" ? k.ck
             and exists (select 1 from app.chat_teachers(k.ck, e.subj) t where t.uid = u2.id)
          union
          select m.subject from public.chat_messages m where m."classKey" = k.ck and (m."studentId" is null or m."studentId" = k.sid)) s(subj)
       where v_role = 'student' or c."parentMode" <> 'off') x;
  end if;
  return jsonb_build_object('enabled', c.enabled, 'classWrite', c."classWrite", 'parentMode', c."parentMode", 'rooms', v, 'purgeOn', to_char(v_end, 'YYYY-MM-DD'), 'warn', v_end - v_today < c."warnDays",
    'limits', jsonb_build_object('imageMb', c."imageMb", 'pdfMb', c."pdfMb", 'videoMb', c."videoMb", 'familyVideo', c."familyVideo"))
    || case when v_adm then jsonb_build_object('reports', (select count(*) from public.chat_reports where "doneAt" is null)) else '{}'::jsonb end
    || case when v_fam then jsonb_build_object('kids', (select coalesce(jsonb_agg(jsonb_build_object('studentId', k.sid, 'classKey', k.ck) order by k.sid), '[]'::jsonb) from app.chat_my_kids() k)) else '{}'::jsonb end;
end $$;

-- O'qituvchi / Direktor: xonadagi o'quvchilar va oxirgi yozishma.
create or replace function public.chat_threads(p_class text, p_subject text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp set jit = off as $$
declare v_acc text := app.chat_acc(p_class, p_subject, null);
begin
  if v_acc is null or v_acc not in ('admin', 'teacher') then raise exception 'Bu chat sizga biriktirilmagan' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('studentId', x.sid, 'name', x.name, 'left', not x.cur, 'last', x.last,
                    'unread', case when v_acc = 'teacher' then app.chat_unread(p_class, p_subject, x.sid) else 0 end) order by x.last desc nulls last, x.name), '[]'::jsonb)
            from (select coalesce(p.sid, m.sid) sid, coalesce(p.name, m.name, coalesce(p.sid, m.sid)) name, p.sid is not null cur, m.last
                    from app.chat_class_pupils(p_class) p
                    full join (select a."studentId" sid, max(a."createdAt") last, max(a."authorName") filter (where a."authorRole" <> 'teacher') name
                                 from public.chat_messages a where a."classKey" = p_class and a.subject = p_subject and a."studentId" is not null group by 1) m on m.sid = p.sid) x);
end $$;

-- Yashirish: muallif — o'zinikini, Direktor — istalganini. Matn Direktorga ko'rinib turadi (iz qoladi).
drop function if exists public.chat_hide(uuid);   -- 2026-12-25 gacha: p_family siz
create or replace function public.chat_hide(p_id uuid, p_family boolean default false) returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare m public.chat_messages; v_acc text;
begin
  select * into m from public.chat_messages x where x.id = p_id for update;
  if found then v_acc := app.chat_acc(m."classKey", m.subject, m."studentId", p_family); end if;
  if v_acc is null or (v_acc <> 'admin' and m."authorUid" <> app.uid()) then raise exception 'Bu xabarni o''chira olmaysiz' using errcode = '42501'; end if;
  if m."deletedAt" is not null then return; end if;
  update public.chat_messages set "deletedAt" = now(), "deletedBy" = app.uid(), "deletedByRole" = v_acc where id = p_id;
end $$;

-- Shikoyat: xabarni o'qiy oladigan har kim (o'zinikidan tashqari). Ro'yxat — faqat Direktor.
drop function if exists public.chat_report(uuid, text);   -- 2026-12-25 gacha: p_family siz
create or replace function public.chat_report(p_id uuid, p_reason text default '', p_family boolean default false) returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare m public.chat_messages; v_acc text; v_name text;
begin
  select * into m from public.chat_messages x where x.id = p_id;
  if found then v_acc := app.chat_acc(m."classKey", m.subject, m."studentId", p_family); end if;
  if v_acc is null or v_acc = 'admin' or m."deletedAt" is not null then raise exception 'Bu xabar sizga ko''rinmaydi' using errcode = '42501'; end if;
  if m."authorUid" = app.uid() then raise exception 'O''z xabaringizga shikoyat qilib bo''lmaydi' using errcode = '22023'; end if;
  if v_acc = 'teacher' then select u.name into v_name from public.users u where u.id = app.uid();
  else select string_agg(k.name, ', ' order by k.name, k.sid) || case when v_acc = 'parent' then ' (ota-ona hisobi)' else '' end into v_name from app.chat_my_kids() k
        where k.ck = m."classKey" and (m."studentId" is null or k.sid = m."studentId"); end if;
  insert into public.chat_reports ("messageId", "byUid", "byName", reason) values (p_id, app.uid(), coalesce(v_name, ''), left(btrim(coalesce(p_reason, '')), 500))
    on conflict ("messageId", "byUid") do nothing;
end $$;
create or replace function public.chat_reports_list() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp set jit = off as $$
begin
  if not app.is_admin() then raise exception 'Faqat Direktor' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'messageId', m.id, 'at', r."createdAt", 'by', r."byName", 'reason', r.reason, 'classKey', m."classKey",
                    'subject', m.subject, 'studentId', m."studentId", 'author', m."authorName", 'role', m."authorRole", 'body', left(m.body, 300),
                    'files', (select count(*) from public.chat_files f where f."messageId" = m.id), 'deleted', m."deletedAt" is not null) order by r."createdAt" desc), '[]'::jsonb)
            from public.chat_reports r join public.chat_messages m on m.id = r."messageId" where r."doneAt" is null);
end $$;
create or replace function public.chat_report_done(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin() then raise exception 'Faqat Direktor' using errcode = '42501'; end if;
  update public.chat_reports set "doneAt" = now(), "doneBy" = app.uid() where id = p_id and "doneAt" is null;
end $$;

-- ---------- 5) Direktor sozlamalari ----------
create or replace function public.chat_admin() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp set jit = off as $$
begin
  if not app.is_admin() then raise exception 'Faqat Direktor' using errcode = '42501'; end if;
  return jsonb_build_object('settings', to_jsonb(app.chat_cfg()),
    'usedBytes', (select coalesce(sum(size), 0) from public.chat_files), 'files', (select count(*) from public.chat_files), 'messages', (select count(*) from public.chat_messages),
    'lastPurge', (select to_jsonb(p) from public.chat_purges p order by p.id desc limit 1),
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('uid', u.id, 'name', coalesce(u.name, ''), 'classKey', k.ck, 'subject', s.subj,
                 'off', exists (select 1 from public.chat_off o where o.uid = u.id and o."classKey" = k.ck and o.subject = s.subj),
                 'others', (select count(*) from app.chat_teachers(k.ck, s.subj) t where t.uid <> u.id)) order by k.ck, s.subj, u.name), '[]'::jsonb)
                from public.users u
                cross join lateral jsonb_array_elements_text(case when jsonb_typeof(u."assignedClasses") = 'array' then u."assignedClasses" else '[]' end) k(ck)
                cross join lateral jsonb_array_elements_text(case when jsonb_typeof(u."assignedSubjects") = 'array' then u."assignedSubjects" else '[]' end) s(subj)
               where coalesce(nullif(u.status, ''), 'active') = 'active' and app.u_has(u.role, u."extraRoles", 'teacher')));
end $$;
create or replace function public.chat_settings_set(p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin() then raise exception 'Faqat Direktor' using errcode = '42501'; end if;
  begin
    update public.chat_settings set
      enabled         = coalesce((p ->> 'enabled')::boolean, enabled),
      "parentMode"    = coalesce(p ->> 'parentMode', "parentMode"),
      "classWrite"    = coalesce(p ->> 'classWrite', "classWrite"),
      "familyVideo"   = coalesce((p ->> 'familyVideo')::boolean, "familyVideo"),
      "imageMb"       = coalesce((p ->> 'imageMb')::int, "imageMb"),
      "pdfMb"         = coalesce((p ->> 'pdfMb')::int, "pdfMb"),
      "videoMb"       = coalesce((p ->> 'videoMb')::int, "videoMb"),
      "staffDayMb"    = coalesce((p ->> 'staffDayMb')::int, "staffDayMb"),
      "familyDayMb"   = coalesce((p ->> 'familyDayMb')::int, "familyDayMb"),
      "totalGb"       = coalesce((p ->> 'totalGb')::int, "totalGb"),
      "familyDayMsgs" = coalesce((p ->> 'familyDayMsgs')::int, "familyDayMsgs"),
      "warnDays"      = coalesce((p ->> 'warnDays')::int, "warnDays"),
      "updatedAt" = now(), "updatedBy" = app.uid()
     where id = 'main';
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range then
    raise exception 'Sozlama qiymati ruxsat etilgan oraliqda emas' using errcode = '22023';
  end;
  return to_jsonb(app.chat_cfg());
end $$;
create or replace function public.chat_off_set(p_uid text, p_class text, p_subject text, p_off boolean) returns void
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin() then raise exception 'Faqat Direktor' using errcode = '42501'; end if;
  if coalesce(p_uid, '') = '' or coalesce(p_class, '') = '' or coalesce(p_subject, '') = '' then raise exception 'Ma''lumot yetarli emas' using errcode = '22023'; end if;
  if p_off then insert into public.chat_off (uid, "classKey", subject, "byUid") values (p_uid, p_class, p_subject, app.uid()) on conflict do nothing;
  else delete from public.chat_off where uid = p_uid and "classKey" = p_class and subject = p_subject; end if;
end $$;

-- ---------- 6) Tozalash (faqat server: service_role) ----------
-- Tartib: chat_purge_paths -> fayllar Storage API orqali o'chiriladi -> chat_purge_commit (fayli rostdan yo'qolganlarining qatorlari o'chadi).
--   Fayl o'chmay qolsa — qatori ham qoladi va keyingi safar qayta uriniladi.
-- Muddati kelgan fayllar: (a) 30-iyundan oldingi xabarniki; (b) yuklanib, yuborilmay qolgan (24 soat); (c) yashirilganiga 30 kun bo'lgan xabarniki;
--   (d) bucket'da bor, lekin bizda qatori yo'q (24 soat).
create or replace function app.chat_due_files() returns table (id uuid, path text, size bigint)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select f.id, f.path, f.size from public.chat_files f left join public.chat_messages m on m.id = f."messageId"
   where m."createdAt" < app.chat_cutoff()
      or (f."messageId" is null and f."createdAt" < now() - interval '24 hours')
      or m."deletedAt" < now() - interval '30 days'
$$;
create or replace function public.chat_purge_paths(p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v jsonb; v2 jsonb := '[]'::jsonb; v_lim int := least(greatest(coalesce(p_limit, 100), 1), 1000);
begin
  if not app.is_system() then raise exception 'Faqat server' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(x.path), '[]'::jsonb) into v
    from (select d.path from app.chat_due_files() d where exists (select 1 from app.chat_obj(d.path)) order by d.path limit v_lim) x;
  if to_regclass('storage.objects') is not null and jsonb_array_length(v) < v_lim then
    execute $q$select coalesce(jsonb_agg(x.name), '[]'::jsonb) from (select o.name from storage.objects o
                 where o.bucket_id = 'chat' and o.created_at < now() - interval '24 hours'
                   and not exists (select 1 from public.chat_files f where f.path = o.name) order by o.name limit $1) x$q$
      into v2 using v_lim - jsonb_array_length(v);
  end if;
  return jsonb_build_object('cutoff', app.chat_cutoff(), 'paths', v || v2);
end $$;
create or replace function public.chat_purge_commit() returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_f int := 0; v_b bigint := 0; v_m int := 0; v_left int; v_cut timestamptz := app.chat_cutoff();
begin
  if not app.is_system() then raise exception 'Faqat server' using errcode = '42501'; end if;
  with d as (delete from public.chat_files f using app.chat_due_files() x
              where f.id = x.id and not exists (select 1 from app.chat_obj(x.path)) returning f.size)
    select count(*), coalesce(sum(size), 0) into v_f, v_b from d;
  with d as (delete from public.chat_messages m where m."createdAt" < v_cut and not exists (select 1 from public.chat_files f where f."messageId" = m.id) returning 1)
    select count(*) into v_m from d;
  delete from public.chat_reads r where r."readAt" < v_cut;
  select count(*) into v_left from public.chat_messages m where m."createdAt" < v_cut;
  if v_f + v_m > 0 then insert into public.chat_purges (cutoff, messages, files, bytes) values (v_cut, v_m, v_f, v_b); end if;
  return jsonb_build_object('cutoff', v_cut, 'files', v_f, 'bytes', v_b, 'messages', v_m, 'left', v_left);
end $$;

-- ---------- 7) Huquqlar ----------
do $$
declare f text;
begin
  -- ichki yordamchilar: mijozga yopiq
  foreach f in array array['app.chat_cfg()', 'app.chat_active(public.students)', 'app.chat_class_pupils(text)', 'app.chat_my_kids()', 'app.chat_teachers(text, text)',
      'app.chat_teaches(text, text)', 'app.chat_acc(text, text, text, boolean)', 'app.chat_acc_write(text, text, text, boolean)', 'app.chat_cutoff()', 'app.chat_obj(text)',
      'app.chat_unread(text, text, text)', 'app.chat_due_files()'] loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
  end loop;
  -- storage policy ichida chaqiruvchi nomidan ishlaydi
  foreach f in array array['app.chat_file_read(text)', 'app.chat_file_put(text)'] loop
    execute 'revoke all on function ' || f || ' from public, anon';
    execute 'grant execute on function ' || f || ' to authenticated, service_role';
  end loop;
  foreach f in array array['public.chat_upload(text, text, text, text, text, bigint, boolean)', 'public.chat_send(uuid, text, text, text, text, text, text, uuid[], text, boolean)',
      'public.chat_list(text, text, text, bigint, int, boolean)', 'public.chat_rooms(boolean)', 'public.chat_threads(text, text)', 'public.chat_hide(uuid, boolean)',
      'public.chat_report(uuid, text, boolean)', 'public.chat_reports_list()', 'public.chat_report_done(uuid)', 'public.chat_admin()',
      'public.chat_settings_set(jsonb)', 'public.chat_off_set(text, text, text, boolean)'] loop
    execute 'revoke all on function ' || f || ' from public, anon';
    execute 'grant execute on function ' || f || ' to authenticated, service_role';
  end loop;
  foreach f in array array['public.chat_purge_paths(int)', 'public.chat_purge_commit()'] loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
    execute 'grant execute on function ' || f || ' to service_role';
  end loop;
end $$;
