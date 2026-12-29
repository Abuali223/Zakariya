\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: hr-recruit.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- HR: ISHGA QABUL — nomzod anketasi + lavozim bo'yicha test (ishga-qabul.html), natijalar admin «Ishga qabul (HR)» bo'limida.
--   Telegram bot (bot.py) ish tartibi saytga ko'chirildi: til -> bo'lim -> lavozim -> shaxsiy ma'lumot -> ta'lim -> tajriba ->
--   tavsiyanomalar -> tillar -> lavozim savollari -> kutilmalar -> tekshirish + rozilik -> ariza raqami.
-- Idempotent — QAYTA ishga tushirishga xavfsiz. (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida.)
--
-- Xavfsizlik:
--   * hr_departments / hr_positions (savollar va TO'G'RI JAVOBLAR shu yerda) / hr_invites / hr_applications —
--     FAQAT direktor va HR (app.is_hr) o'qiydi. anon'ga jadval huquqi YO'Q.
--   * Nomzod (login yo'q) faqat RPC orqali ishlaydi:
--       hr_catalog()                 — faol bo'lim / lavozim nomlari (savolsiz, javobsiz);
--       hr_start(lavozim, til, taklif) — seans kaliti (tasodifiy, 64 hex), shaxsiy havola bo'lsa — ism / telefon;
--       hr_questions(kalit)          — savollar TO'G'RI JAVOB belgisisiz; vaqt shu paytdan sanaladi;
--       hr_submit(kalit, anketa)     — server tekshiradi, ballni o'zi hisoblaydi, bir seans = bitta ariza.
--     Boshqa nomzodlarning ma'lumotini o'qib bo'lmaydi; hr_sessions jadvalida shaxsiy ma'lumot yo'q.
--   * Baholash (yozma javob balli, holat, izoh) — faqat hr_grade (HR); ariza qatorini to'g'ridan-to'g'ri o'zgartirib bo'lmaydi.
-- =====================================================================

-- 1) Jadvallar --------------------------------------------------------
create table if not exists public.hr_departments (
  id          text primary key,
  name_uz     text not null default '',
  name_ru     text not null default '',
  sort        int  not null default 0,
  active      boolean not null default true,
  "updatedAt" timestamptz not null default now()
);
create table if not exists public.hr_positions (
  id              text primary key,
  dept_id         text not null default '',
  name_uz         text not null default '',
  name_ru         text not null default '',
  sort            int  not null default 0,
  active          boolean not null default true,
  time_limit_min  int,
  pass_percent    int  not null default 70,
  questions       jsonb not null default '[]'::jsonb,
  "updatedAt"     timestamptz not null default now()
);
create table if not exists public.hr_invites (
  id             text primary key default left(encode(sha256(convert_to(gen_random_uuid()::text || gen_random_uuid()::text, 'UTF8')), 'hex'), 40),
  position_id    text not null,
  full_name      text not null default '',
  phone          text not null default '',
  note           text not null default '',
  created_by     text,
  created_at     timestamptz not null default now(),
  expires_at     timestamptz,
  used_at        timestamptz,
  application_id text
);
create table if not exists public.hr_sessions (
  id            text primary key,
  position_id   text not null,
  lang          text not null default 'uz',
  invite_id     text,
  created_at    timestamptz not null default now(),
  q_started_at  timestamptz,
  submitted_at  timestamptz,
  application_id text
);
create sequence if not exists public.hr_app_seq;
create table if not exists public.hr_applications (
  id              text primary key default gen_random_uuid()::text,
  app_no          text unique,
  session_id      text unique,
  invite_id       text,
  position_id     text not null default '',
  position_name   text not null default '',
  department_name text not null default '',
  lang            text not null default 'uz',
  full_name       text not null default '',
  phone           text not null default '',
  data            jsonb not null default '{}'::jsonb,
  answers         jsonb not null default '[]'::jsonb,
  score_auto      numeric not null default 0,
  score_manual    numeric not null default 0,
  score_max       numeric not null default 0,
  score_pct       numeric,
  pass_percent    int not null default 70,
  needs_review    boolean not null default false,
  time_spent_sec  int,
  late            boolean not null default false,
  status          text not null default 'new',
  hr_note         text not null default '',
  rejection_reason text not null default '',
  hr_interview_at timestamptz,
  demo_at         timestamptz,
  demo_topic      text not null default '',
  ref_notes       text not null default '',
  principal_at    timestamptz,
  reviewed_by     text,
  reviewed_at     timestamptz,
  created_at      timestamptz not null default now()
);
-- Holatlar (4 bosqich): new -> reviewing -> hr_interview -> demo (sinov darsi + tavsiyanoma tekshiruvi) -> principal (direktor suhbati)
--   -> hired / reserved / rejected; nomzod o'zi voz kechsa — withdrawn.
alter table public.hr_applications drop constraint if exists hr_applications_status_chk;
alter table public.hr_applications add constraint hr_applications_status_chk
  check (status in ('new','reviewing','hr_interview','demo','principal','hired','reserved','rejected','withdrawn'));
create index if not exists hr_applications_created_idx on public.hr_applications (created_at desc);
create index if not exists hr_sessions_created_idx on public.hr_sessions (created_at);

-- 2) RLS va huquqlar ---------------------------------------------------
alter table public.hr_departments  enable row level security;
alter table public.hr_positions    enable row level security;
alter table public.hr_invites      enable row level security;
alter table public.hr_sessions     enable row level security;
alter table public.hr_applications enable row level security;

drop policy if exists hr_dep_all on public.hr_departments;
create policy hr_dep_all on public.hr_departments for all to authenticated using (app.is_hr()) with check (app.is_hr());
drop policy if exists hr_pos_all on public.hr_positions;
create policy hr_pos_all on public.hr_positions for all to authenticated using (app.is_hr()) with check (app.is_hr());
drop policy if exists hr_inv_sel on public.hr_invites;
create policy hr_inv_sel on public.hr_invites for select to authenticated using (app.is_hr());
drop policy if exists hr_inv_del on public.hr_invites;
create policy hr_inv_del on public.hr_invites for delete to authenticated using (app.is_hr());
drop policy if exists hr_app_sel on public.hr_applications;
create policy hr_app_sel on public.hr_applications for select to authenticated using (app.is_hr());
drop policy if exists hr_app_del on public.hr_applications;
create policy hr_app_del on public.hr_applications for delete to authenticated using (app.is_hr());
-- hr_sessions: policy YO'Q — faqat security definer RPC'lar.

revoke all on public.hr_departments, public.hr_positions, public.hr_invites, public.hr_sessions, public.hr_applications from anon;
revoke all on public.hr_sessions from authenticated;
revoke insert, update on public.hr_invites, public.hr_applications from authenticated;
revoke all on sequence public.hr_app_seq from anon, authenticated;
-- Yangi anketa belgisi sahifada o'zi yangilansin (audit-4.sql dagi ro'yxat kabi; qatorni faqat RLS ruxsat bergan rol oladi).
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'hr_applications') then
    alter publication supabase_realtime add table public.hr_applications;
  end if;
exception when others then raise notice 'OGOHLANTIRISH: hr_applications jonli yangilanishga qo''shilmadi (%)', sqlerrm;
end $$;

-- 3) Yordamchilar (ichki) ------------------------------------------------
-- Savol ko'rinadimi: show_if = {q, op: has|not_has, opt}. Bog'langan savolga javob bo'lmasa — ko'rinmaydi.
create or replace function app.hr_visible(p_q jsonb, p_ans jsonb) returns boolean
language plpgsql immutable set search_path = public, app, pg_temp as $$
declare v_si jsonb := p_q->'show_if'; v_a jsonb; v_has boolean;
begin
  if v_si is null or jsonb_typeof(v_si) <> 'object' or coalesce(v_si->>'q','') = '' then return true; end if;
  v_a := p_ans -> (v_si->>'q');
  if v_a is null or v_a = 'null'::jsonb or v_a = '""'::jsonb or v_a = '[]'::jsonb then return false; end if;
  if jsonb_typeof(v_a) = 'array' then v_has := v_a ? (v_si->>'opt');
  else v_has := (v_a #>> '{}') = (v_si->>'opt'); end if;
  return case when v_si->>'op' = 'not_has' then not v_has else v_has end;
end $$;

-- Savollarni nomzodga ko'rsatiladigan holga keltirish: faqat ruxsat etilgan kalitlar (oq ro'yxat) qoladi —
--   to'g'ri javob belgilari, ball, son oralig'i va HR izohlari (note va boshqalar) nomzodga bormaydi.
create or replace function app.hr_public_questions(p_qs jsonb) returns jsonb
language sql immutable set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_agg(
    jsonb_build_object('id', q->'id', 'type', q->'type', 'text_uz', q->'text_uz', 'text_ru', q->'text_ru',
                       'required', coalesce(q->'required', 'true'::jsonb),
                       'show_if', case when jsonb_typeof(q->'show_if') = 'object'
                                       then jsonb_build_object('q', q->'show_if'->'q', 'op', q->'show_if'->'op', 'opt', q->'show_if'->'opt') end,
                       'options', coalesce((select jsonb_agg(jsonb_build_object('id', o->'id', 'uz', o->'uz', 'ru', o->'ru',
                                                                                'exclusive', coalesce(o->'exclusive', 'false'::jsonb)) order by oi)
                                            from jsonb_array_elements(case when jsonb_typeof(q->'options') = 'array' then q->'options' else '[]'::jsonb end)
                                                 with ordinality as t(o, oi)), '[]'::jsonb))
    order by qi), '[]'::jsonb)
  from jsonb_array_elements(case when jsonb_typeof(p_qs) = 'array' then p_qs else '[]'::jsonb end) with ordinality as s(q, qi)
$$;
revoke all on function app.hr_visible(jsonb, jsonb) from public, anon, authenticated;
revoke all on function app.hr_public_questions(jsonb) from public, anon, authenticated;

-- 4) Nomzod RPC'lari -------------------------------------------------------
create or replace function public.hr_catalog() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  return jsonb_build_object('ok', true, 'departments', coalesce((
    select jsonb_agg(jsonb_build_object('id', d.id, 'name_uz', d.name_uz, 'name_ru', d.name_ru,
             'positions', (select jsonb_agg(jsonb_build_object('id', p.id, 'name_uz', p.name_uz, 'name_ru', p.name_ru,
                                 'time_limit_min', p.time_limit_min,
                                 'qcount', jsonb_array_length(case when jsonb_typeof(p.questions)='array' then p.questions else '[]'::jsonb end))
                               order by p.sort, p.name_uz)
                           from public.hr_positions p where p.dept_id = d.id and p.active))
           order by d.sort, d.name_uz)
    from public.hr_departments d
    where d.active and exists (select 1 from public.hr_positions p where p.dept_id = d.id and p.active)), '[]'::jsonb));
end $$;

create or replace function public.hr_start(p_position text, p_lang text, p_invite text default null) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_pos public.hr_positions; v_dep public.hr_departments; v_inv public.hr_invites; v_key text; v_lang text;
begin
  v_lang := case when p_lang = 'ru' then 'ru' else 'uz' end;
  -- eski, yakunlanmagan seanslarni tozalash (2 kun)
  delete from public.hr_sessions where submitted_at is null and created_at < now() - interval '2 days';
  -- Umumiy chegara faqat ommaviy (havolasiz) boshlashga: begona odam uni to'ldirsa ham shaxsiy taklif havolasi ishlayveradi (taklif o'z
  --   chegarasi bilan). IP bo'yicha chegara — nginx (nginx.conf.example); shuning uchun umumiy son katta.
  if coalesce(p_invite, '') = '' then
    if (select count(*) from public.hr_sessions where created_at > now() - interval '10 minutes' and invite_id is null) >= 1500 then
      return jsonb_build_object('ok', false, 'msg', 'busy');
    end if;
  else
    select * into v_inv from public.hr_invites where id = p_invite;
    if not found then return jsonb_build_object('ok', false, 'msg', 'invite_bad'); end if;
    if v_inv.used_at is not null then return jsonb_build_object('ok', false, 'msg', 'invite_used'); end if;
    if v_inv.expires_at is not null and v_inv.expires_at < now() then return jsonb_build_object('ok', false, 'msg', 'invite_expired'); end if;
    if (select count(*) from public.hr_sessions where invite_id = v_inv.id and created_at > now() - interval '10 minutes') >= 30 then
      return jsonb_build_object('ok', false, 'msg', 'busy');
    end if;
    p_position := v_inv.position_id;
  end if;
  select * into v_pos from public.hr_positions where id = p_position and active;
  if not found then return jsonb_build_object('ok', false, 'msg', 'position'); end if;
  select * into v_dep from public.hr_departments where id = v_pos.dept_id;
  v_key := encode(sha256(convert_to(gen_random_uuid()::text || gen_random_uuid()::text || clock_timestamp()::text, 'UTF8')), 'hex');
  insert into public.hr_sessions (id, position_id, lang, invite_id) values (v_key, v_pos.id, v_lang, v_inv.id);
  return jsonb_build_object('ok', true, 'key', v_key,
    'position', jsonb_build_object('id', v_pos.id, 'name_uz', v_pos.name_uz, 'name_ru', v_pos.name_ru,
                                   'dept_uz', coalesce(v_dep.name_uz, ''), 'dept_ru', coalesce(v_dep.name_ru, ''),
                                   'time_limit_min', v_pos.time_limit_min),
    'prefill', case when v_inv.id is null then null
                    else jsonb_build_object('full_name', v_inv.full_name, 'phone', v_inv.phone) end);
end $$;

create or replace function public.hr_questions(p_key text) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_s public.hr_sessions; v_pos public.hr_positions; v_rem int;
begin
  select * into v_s from public.hr_sessions where id = coalesce(p_key, '') for update;
  if not found then return jsonb_build_object('ok', false, 'msg', 'session'); end if;
  if v_s.submitted_at is not null then return jsonb_build_object('ok', false, 'msg', 'submitted'); end if;
  select * into v_pos from public.hr_positions where id = v_s.position_id;
  if not found then return jsonb_build_object('ok', false, 'msg', 'position'); end if;
  if v_s.q_started_at is null then
    update public.hr_sessions set q_started_at = now() where id = v_s.id returning * into v_s;
  end if;
  if v_pos.time_limit_min is not null and v_pos.time_limit_min > 0 then
    v_rem := greatest(0, ceil(extract(epoch from (v_s.q_started_at + make_interval(mins => v_pos.time_limit_min) - now())))::int);
  end if;
  return jsonb_build_object('ok', true, 'questions', app.hr_public_questions(v_pos.questions),
                            'time_limit_min', v_pos.time_limit_min, 'remaining_sec', v_rem);
end $$;

create or replace function public.hr_submit(p_key text, p_payload jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare
  v_s public.hr_sessions; v_pos public.hr_positions; v_dep public.hr_departments;
  v_p jsonb; v_ans jsonb; v_name text; v_phone text; v_dob date; v_age int; v_addr text;
  q jsonb; v_a jsonb; v_type text; v_pts numeric; v_got numeric; v_auto numeric := 0; v_max numeric := 0;
  v_ncor int; v_sel int; v_wrong int; v_num numeric; v_disp text; v_out jsonb := '[]'::jsonb; v_review boolean := false;
  v_late boolean := false; v_spent int; v_no text; v_id text; o jsonb; v_req boolean; v_excl int;
begin
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then return jsonb_build_object('ok', false, 'msg', 'payload'); end if;
  if octet_length(p_payload::text) > 80000 then return jsonb_build_object('ok', false, 'msg', 'too_big'); end if;
  select * into v_s from public.hr_sessions where id = coalesce(p_key, '') for update;
  if not found then return jsonb_build_object('ok', false, 'msg', 'session'); end if;
  if v_s.submitted_at is not null then   -- qayta yuborish (tarmoq uzilishi): o'sha raqam qaytadi, yangi ariza YO'Q
    return jsonb_build_object('ok', true, 'again', true,
      'app_no', (select app_no from public.hr_applications where id = v_s.application_id));
  end if;
  if v_s.invite_id is null and (select count(*) from public.hr_applications where created_at > now() - interval '1 hour' and invite_id is null) >= 200 then
    return jsonb_build_object('ok', false, 'msg', 'busy');
  end if;
  select * into v_pos from public.hr_positions where id = v_s.position_id;
  if not found then return jsonb_build_object('ok', false, 'msg', 'position'); end if;
  select * into v_dep from public.hr_departments where id = v_pos.dept_id;

  -- Shaxsiy ma'lumot
  v_p := coalesce(p_payload->'personal', '{}'::jsonb);
  v_name := btrim(coalesce(v_p->>'full_name', ''));
  v_phone := regexp_replace(coalesce(v_p->>'phone', ''), '\D', '', 'g');
  v_addr := btrim(coalesce(v_p->>'address', ''));
  if length(v_name) < 5 or length(v_name) > 120 or v_name !~ '\S+\s+\S+' then return jsonb_build_object('ok', false, 'msg', 'name'); end if;
  if v_phone !~ '^998\d{9}$' then return jsonb_build_object('ok', false, 'msg', 'phone'); end if;
  begin v_dob := (v_p->>'dob')::date; exception when others then v_dob := null; end;
  if v_dob is null then return jsonb_build_object('ok', false, 'msg', 'dob'); end if;
  v_age := extract(year from age(app.tashkent_now()::date, v_dob))::int;
  if v_age < 16 or v_age > 75 then return jsonb_build_object('ok', false, 'msg', 'dob'); end if;
  if length(v_addr) < 3 or length(v_addr) > 300 then return jsonb_build_object('ok', false, 'msg', 'address'); end if;
  if coalesce(p_payload->>'consent', '') <> 'true' then return jsonb_build_object('ok', false, 'msg', 'consent'); end if;
  if jsonb_typeof(coalesce(p_payload->'education', '[]')) <> 'array' or jsonb_array_length(coalesce(p_payload->'education', '[]')) > 10
     or jsonb_typeof(coalesce(p_payload->'experience', '[]')) <> 'array' or jsonb_array_length(coalesce(p_payload->'experience', '[]')) > 15
     or jsonb_typeof(coalesce(p_payload->'languages', '[]')) <> 'array' or jsonb_array_length(coalesce(p_payload->'languages', '[]')) > 12
     or jsonb_typeof(coalesce(p_payload->'references', '[]')) <> 'array' or jsonb_array_length(coalesce(p_payload->'references', '[]')) > 2 then
    return jsonb_build_object('ok', false, 'msg', 'lists');
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_payload->'references', '[]')) r
             where coalesce(r->>'consent', '') <> 'true' or regexp_replace(coalesce(r->>'phone', ''), '\D', '', 'g') !~ '^998\d{9}$') then
    return jsonb_build_object('ok', false, 'msg', 'references');
  end if;

  -- Lavozim savollari: ko'rinish, majburiylik, ball (to'g'ri javoblar faqat serverda)
  v_ans := case when jsonb_typeof(p_payload->'answers') = 'object' then p_payload->'answers' else '{}'::jsonb end;
  for q in select x from jsonb_array_elements(case when jsonb_typeof(v_pos.questions) = 'array' then v_pos.questions else '[]'::jsonb end) x loop
    continue when not app.hr_visible(q, v_ans);
    v_type := coalesce(q->>'type', 'text');
    v_pts := greatest(0, coalesce(nullif(q->>'points', '')::numeric, 0));
    v_req := coalesce((q->>'required')::boolean, true);
    v_a := v_ans -> (q->>'id');
    if v_a = 'null'::jsonb or v_a = '""'::jsonb or v_a = '[]'::jsonb then v_a := null; end if;
    if v_a is null and v_req then return jsonb_build_object('ok', false, 'msg', 'answer_required', 'q', q->>'id'); end if;
    v_got := null; v_disp := '';
    if v_type = 'single' then
      if v_a is not null and (jsonb_typeof(v_a) <> 'string'
           or not exists (select 1 from jsonb_array_elements(q->'options') o2 where o2->>'id' = v_a #>> '{}')) then
        return jsonb_build_object('ok', false, 'msg', 'answer_bad', 'q', q->>'id');
      end if;
      select count(*) into v_ncor from jsonb_array_elements(q->'options') o2 where coalesce((o2->>'correct')::boolean, false);
      if v_ncor = 0 then v_pts := 0; end if;
      if v_a is not null then
        select coalesce(nullif(o2->>'uz', ''), o2->>'ru'), case when coalesce((o2->>'correct')::boolean, false) then v_pts else 0 end
          into v_disp, v_got from jsonb_array_elements(q->'options') o2 where o2->>'id' = v_a #>> '{}' limit 1;
      else v_got := 0; end if;
    elsif v_type = 'multi' then
      if v_a is not null and (jsonb_typeof(v_a) <> 'array' or jsonb_array_length(v_a) > 50
           or exists (select 1 from jsonb_array_elements_text(v_a) e
                      where not exists (select 1 from jsonb_array_elements(q->'options') o2 where o2->>'id' = e))) then
        return jsonb_build_object('ok', false, 'msg', 'answer_bad', 'q', q->>'id');
      end if;
      if v_a is not null then
        select count(*) into v_excl from jsonb_array_elements(q->'options') o2
          where coalesce((o2->>'exclusive')::boolean, false) and v_a ? (o2->>'id');
        if v_excl > 0 and jsonb_array_length(v_a) > 1 then return jsonb_build_object('ok', false, 'msg', 'answer_exclusive', 'q', q->>'id'); end if;
      end if;
      select count(*) into v_ncor from jsonb_array_elements(q->'options') o2 where coalesce((o2->>'correct')::boolean, false);
      if v_ncor = 0 then v_pts := 0; end if;
      if v_a is not null then
        select count(*) filter (where coalesce((o2->>'correct')::boolean, false)), count(*) filter (where not coalesce((o2->>'correct')::boolean, false)),
               string_agg(coalesce(nullif(o2->>'uz', ''), o2->>'ru'), '; ' order by oi)
          into v_sel, v_wrong, v_disp
          from jsonb_array_elements(q->'options') with ordinality t(o2, oi) where v_a ? (o2->>'id');
        v_got := case when v_ncor = 0 then 0 else round(v_pts * greatest(0, (v_sel - v_wrong)::numeric / v_ncor), 2) end;
      else v_got := 0; end if;
    elsif v_type = 'number' then
      if v_a is not null then
        begin v_num := (v_a #>> '{}')::numeric; exception when others then v_num := null; end;
        if v_num is null or v_num < 0 or v_num > 100 then return jsonb_build_object('ok', false, 'msg', 'answer_bad', 'q', q->>'id'); end if;
        v_disp := v_num::text;
      end if;
      if nullif(q->>'ok_min', '') is null and nullif(q->>'ok_max', '') is null then v_pts := 0; end if;
      v_got := case when v_pts > 0 and v_num is not null
                         and v_num >= coalesce(nullif(q->>'ok_min', '')::numeric, v_num)
                         and v_num <= coalesce(nullif(q->>'ok_max', '')::numeric, v_num) then v_pts else 0 end;
      v_num := null;
    else  -- text: qo'lda baholanadi
      if v_a is not null and (jsonb_typeof(v_a) <> 'string' or length(v_a #>> '{}') > 4000) then
        return jsonb_build_object('ok', false, 'msg', 'answer_bad', 'q', q->>'id');
      end if;
      v_disp := coalesce(v_a #>> '{}', '');
      v_got := null;
      if v_pts > 0 then v_review := true; end if;
    end if;
    v_max := v_max + v_pts;
    v_auto := v_auto + coalesce(v_got, 0);
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'qid', q->>'id', 'type', v_type, 'text', coalesce(nullif(q->>'text_uz', ''), q->>'text_ru', ''),
      'answer', coalesce(v_disp, ''), 'value', v_a, 'points_max', v_pts,
      'points_auto', case when v_type = 'text' then null else coalesce(v_got, 0) end, 'points_manual', null));
  end loop;

  if v_s.q_started_at is not null then
    v_spent := extract(epoch from (now() - v_s.q_started_at))::int;
    if v_pos.time_limit_min is not null and v_pos.time_limit_min > 0
       and now() > v_s.q_started_at + make_interval(mins => v_pos.time_limit_min) + interval '2 minutes' then v_late := true; end if;
  end if;

  v_no := 'HR-' || to_char(now() at time zone 'Asia/Tashkent', 'YYYY') || '-' || lpad(nextval('public.hr_app_seq')::text, 5, '0');
  insert into public.hr_applications (app_no, session_id, invite_id, position_id, position_name, department_name, lang, full_name, phone,
      data, answers, score_auto, score_max, score_pct, pass_percent, needs_review, time_spent_sec, late)
    values (v_no, v_s.id, v_s.invite_id, v_pos.id, v_pos.name_uz, coalesce(v_dep.name_uz, ''), v_s.lang, v_name, v_phone,
      (p_payload - 'answers') || jsonb_build_object('personal', v_p || jsonb_build_object('full_name', v_name, 'phone', v_phone, 'age', v_age)),
      v_out, v_auto, v_max, case when v_max > 0 then round(100 * v_auto / v_max, 1) end, v_pos.pass_percent, v_review, v_spent, v_late)
    returning id into v_id;
  update public.hr_sessions set submitted_at = now(), application_id = v_id where id = v_s.id;
  if v_s.invite_id is not null then
    update public.hr_invites set used_at = now(), application_id = v_id where id = v_s.invite_id;
  end if;
  return jsonb_build_object('ok', true, 'app_no', v_no);
end $$;

-- 5) HR RPC'lari ---------------------------------------------------------------
-- p_patch: {status, note, rejection_reason, hr_interview_at, demo_at, demo_topic, ref_notes, principal_at} — faqat berilgan kalitlar o'zgaradi.
drop function if exists public.hr_grade(text, jsonb, text, text);
create or replace function public.hr_grade(p_id text, p_manual jsonb, p_patch jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_a public.hr_applications; v_new jsonb := '[]'::jsonb; e jsonb; v_m numeric; v_man numeric := 0; v_review boolean := false;
  v_p jsonb := case when jsonb_typeof(p_patch) = 'object' then p_patch else '{}'::jsonb end;
  v_ts timestamptz[] := array[null, null, null]::timestamptz[]; k text; i int := 0;
begin
  if not app.is_hr() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select * into v_a from public.hr_applications where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'msg', 'not_found'); end if;
  if v_p ? 'status' and coalesce(v_p->>'status', '') not in ('new','reviewing','hr_interview','demo','principal','hired','reserved','rejected','withdrawn') then
    return jsonb_build_object('ok', false, 'msg', 'status');
  end if;
  foreach k in array array['hr_interview_at', 'demo_at', 'principal_at'] loop
    i := i + 1;
    if v_p ? k and nullif(v_p->>k, '') is not null then
      begin v_ts[i] := (v_p->>k)::timestamptz; exception when others then return jsonb_build_object('ok', false, 'msg', 'date', 'field', k); end;
    end if;
  end loop;
  for e in select x from jsonb_array_elements(v_a.answers) x loop
    if e->>'type' = 'text' and coalesce((e->>'points_max')::numeric, 0) > 0 then
      v_m := null;
      if p_manual is not null and jsonb_typeof(p_manual) = 'object' and p_manual ? (e->>'qid') then
        begin v_m := nullif(p_manual->>(e->>'qid'), '')::numeric; exception when others then v_m := null; end;
        if v_m is not null then v_m := least(greatest(v_m, 0), (e->>'points_max')::numeric); end if;
        e := jsonb_set(e, '{points_manual}', coalesce(to_jsonb(v_m), 'null'::jsonb));
      else
        v_m := nullif(e->>'points_manual', '')::numeric;
      end if;
      if v_m is null then v_review := true; else v_man := v_man + v_m; end if;
    end if;
    v_new := v_new || jsonb_build_array(e);
  end loop;
  update public.hr_applications set answers = v_new, score_manual = v_man, needs_review = v_review,
      score_pct = case when score_max > 0 then round(100 * (score_auto + v_man) / score_max, 1) end,
      status           = case when v_p ? 'status' then v_p->>'status' else status end,
      hr_note          = case when v_p ? 'note' then left(coalesce(v_p->>'note', ''), 4000) else hr_note end,
      rejection_reason = case when v_p ? 'rejection_reason' then left(coalesce(v_p->>'rejection_reason', ''), 1000) else rejection_reason end,
      demo_topic       = case when v_p ? 'demo_topic' then left(coalesce(v_p->>'demo_topic', ''), 300) else demo_topic end,
      ref_notes        = case when v_p ? 'ref_notes' then left(coalesce(v_p->>'ref_notes', ''), 4000) else ref_notes end,
      hr_interview_at  = case when v_p ? 'hr_interview_at' then v_ts[1] else hr_interview_at end,
      demo_at          = case when v_p ? 'demo_at' then v_ts[2] else demo_at end,
      principal_at     = case when v_p ? 'principal_at' then v_ts[3] else principal_at end,
      reviewed_by = app.uid(), reviewed_at = now()
    where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.hr_invite_create(p_position text, p_name text, p_phone text, p_note text, p_days int) returns jsonb
language plpgsql volatile security definer set search_path = public, app, pg_temp as $$
declare v_id text;
begin
  if not app.is_hr() then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  if not exists (select 1 from public.hr_positions where id = p_position) then return jsonb_build_object('ok', false, 'msg', 'position'); end if;
  insert into public.hr_invites (position_id, full_name, phone, note, created_by, expires_at)
    values (p_position, left(btrim(coalesce(p_name, '')), 120), left(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 12),
            left(coalesce(p_note, ''), 500), app.uid(),
            case when coalesce(p_days, 0) > 0 then now() + make_interval(days => least(p_days, 365)) end)
    returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

revoke all on function public.hr_catalog() from public;
revoke all on function public.hr_start(text, text, text) from public;
revoke all on function public.hr_questions(text) from public;
revoke all on function public.hr_submit(text, jsonb) from public;
revoke all on function public.hr_grade(text, jsonb, jsonb) from public, anon;
revoke all on function public.hr_invite_create(text, text, text, text, int) from public, anon;
grant execute on function public.hr_catalog() to anon, authenticated;
grant execute on function public.hr_start(text, text, text) to anon, authenticated;
grant execute on function public.hr_questions(text) to anon, authenticated;
grant execute on function public.hr_submit(text, jsonb) to anon, authenticated;
grant execute on function public.hr_grade(text, jsonb, jsonb) to authenticated;
grant execute on function public.hr_invite_create(text, text, text, text, int) to authenticated;

notify pgrst, 'reload schema';
