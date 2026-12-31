\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: oila-qoidalar.sql ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  yoki  bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- oila-qoidalar.sql — egasining ikki qarori (2026-12-29): (1) avans boshqa bolaga ko'chmaydi, faqat aka-ukaga — Moliya menejeri tasdig'i bilan;
--   (2) ota-ona hisobining telefoni o'quvchi kartasidagi raqamga mos kelmasa, farzand bog'lanishini SINF RAHBARI tasdiqlaydi.
--   Bu yerda — ikkala qoida uchun belgilar (kartadagi telefonlar, familiya, sinf rahbari) va sahifa ro'yxatlari. Qoidaning o'zi amaldagi
--   funksiyalarda: reattribute_avans (reattribute-avans.sql), claim_child (payer-code-mask.sql), child_claim_decide (audit-11-elon.sql).
--
--   AKA-UKA (app.sibling_why) — «Aka-uka 10%» chegirmasi bilan bir xil belgi (admin.html computeSiblingSet): ikkala kartada bitta ota-ona
--     telefoni VA umumiy familiya / ota-ona ismi. Bola kartasida «Aka-uka — oiladan chiqarish» belgisi bo'lsa — yo'q. 8 tadan ko'p
--     o'qiyotgan bolaning kartasida turgan raqam (maktab raqami) dalil emas. Haqiqiy aka-uka tanilmasa — kartani to'g'rilash (qabulxona
--     yoki Direktor), Moliya menejeri kartani o'zgartira olmaydi: bitta odam o'zi «aka-uka» yasab, pul ko'chirmaydi. Qo'shimcha lavozimi
--     (masalan qabulxona) bilan kartani o'zi o'zgartirgan bo'lsa — 30 kun shu bolalar orasida ko'chira olmaydi (app.card_own_edit).
--   HISOB TELEFONI (app.account_phone) — faqat SMS bilan tasdiqlangan raqam: kirish emaili shu raqamdan yasalgan hisob
--     (998…@phone.…, auth/lib.cjs phoneToEmail). Google / email hisobida telefon yo'q deb olinadi.
--   SINF RAHBARI (app.class_curators) — users."homeroomClasses" (yoki faqat kurator bo'lgan xodimning "assignedClasses"i) shu sinfni
--     o'z ichiga olgan FAOL hisob; app.is_homeroom_for / is_kurator_for bilan bir xil qoida. Bunday hisob yo'q bo'lsa — Direktor tasdiqlaydi.
-- Idempotent — QAYTA ishga tushirishga xavfsiz. Eski bog'lanishlar va avanslar o'zgarmaydi.
-- =====================================================================

-- ---------- Kartadagi telefonlar ----------
-- Kanonik raqamlar (app.tg_phone); bitta katakda bir nechta raqam yoki izoh bo'lsa ham (app.sales_nums). Qolip raqam (000000000) olinmaydi.
create or replace function app.card_phones(p_doc text) returns text[]
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(array_agg(distinct x.n), '{}'::text[]) from (
    select unnest(app.tg_card_phones(p_doc)) as n
    union
    select app.tg_phone(v.x) from public.student_private sp
      cross join lateral unnest(app.sales_nums(coalesce(sp."parentPhone", '')) || app.sales_nums(coalesce(sp."parentPhone2", ''))) as v(x)
     where sp.id = p_doc or (not exists (select 1 from public.student_private o where o.id = p_doc)
             and exists (select 1 from public.students s where s.id = p_doc and nullif(s."studentId", '') = sp.id
                           and not exists (select 1 from public.students t where t.id = sp.id)))) x
   where app.sales_valid(x.n) and x.n !~ '^998(\d)\1{8}$'
$$;

-- ---------- Familiya o'zaklari ----------
-- admin.html pmSurnameStems bilan AYNAN bir xil (bitta ro'yxat ikkalasida sinaladi: test-oila-qoidalar.sql, assets/js/oila-qoidalar.test.mjs).
create or replace function app.name_stems(p_name text, p_strict boolean default false) returns text[]
language plpgsql immutable set search_path = pg_catalog as $$
declare t text := coalesce(p_name, ''); toks text[]; x text; i int; res text[] := '{}';
begin
  t := translate(lower(t), 'АБВГҒДЕЁЖЗИЙКҚЛМНОПРСТУЎФХҲЦЧШЩЪЫЬЭЮЯ', 'абвгғдеёжзийкқлмнопрстуўфхҳцчшщъыьэюя');
  t := regexp_replace(t, '[ʻʼ''‘’`´ʹ′‛]', '', 'g');
  t := replace(replace(replace(replace(replace(replace(replace(t, 'ё', 'yo'), 'ц', 'ts'), 'ч', 'ch'), 'ш', 'sh'), 'щ', 'sh'), 'ю', 'yu'), 'я', 'ya');
  t := translate(t, 'абвгғдежзийкқлмнопрстуўфхҳыэъь', 'abvggdejziykqlmnoprstuofhhie');   -- ъ, ь — olib tashlanadi
  toks := array_remove(regexp_split_to_array(regexp_replace(t, '[^a-z-]+', ' ', 'g'), '[[:space:]-]+'), '');
  for i in 1 .. coalesce(cardinality(toks), 0) loop
    x := toks[i];
    continue when length(x) < 3;
    if p_strict and not ((x ~ '(ov|ova|ev|eva)$' and x !~ '(ovich|ovna|evich|evna)$')
                         or exists (select 1 from generate_subscripts(toks, 1) j where toks[j] = x and coalesce(toks[j + 1], '') ~ '^(ogli|ugli|qizi|kizi)$')) then continue; end if;
    x := replace(replace(regexp_replace(x, '(ovich|ovna|evich|evna|ogli|ugli|qizi|kizi|yeva|yev|ova|eva|ov|ev|ina|in)$', ''), 'x', 'h'), 'q', 'k');
    if length(x) >= 3 and not x = any(res) then res := res || x; end if;
  end loop;
  return res;
end $$;
-- Kartadagi oila o'zaklari: ota va ona F.I.Sh; ular bor bo'lsa farzand ismidan faqat familiya, bo'sh bo'lsa — hamma so'z.
create or replace function app.card_stems(p_doc text) returns text[]
language sql stable security definer set search_path = public, app, pg_temp as $$
  select p.par || app.name_stems(p.name, cardinality(p.par) > 0) from (
    select s.name, app.name_stems(sp."fatherName") || app.name_stems(sp."motherName") as par
      from public.students s
      left join public.student_private sp on sp.id = coalesce((select x.id from public.student_private x where x.id = s.id), nullif(s."studentId", ''))
     where s.id = p_doc) p
$$;

-- ---------- Aka-uka ----------
-- Shu bola bilan bitta telefonli boshqa bolalar (hujjat id) va dalil bo'ladigan raqamlar soni. Raqam 8 tadan ko'p o'qiyotgan bolada — dalil emas.
create or replace function app.phone_kids(p_doc text) returns table (doc text, shared boolean)
language sql stable security definer set search_path = public, app, pg_temp as $$
  with ph as materialized (select n, right(n, 9) as n9 from unnest(app.card_phones(p_doc)) n),
  sp as materialized (select x.id, ph.n from public.student_private x cross join lateral (select regexp_replace(coalesce(x."parentPhone", ''), '\D', '', 'g')
          || '#' || regexp_replace(coalesce(x."parentPhone2", ''), '\D', '', 'g') as d offset 0) t join ph on position(ph.n9 in t.d) > 0),
  cand as (
    select s.id, coalesce(s."payStatus", '') = 'chiqdi' as gone, sp.n from sp join public.students s on s.id = sp.id
    union all   -- kartasi studentId bilan kalitlangan eski yozuv
    select s.id, coalesce(s."payStatus", '') = 'chiqdi', sp.n from sp join public.students s on s."studentId" = sp.id and s.id <> sp.id
     where not exists (select 1 from public.students t where t.id = sp.id)),
  hit as (select distinct c.* from cand c where c.n = any(app.card_phones(c.id))),
  cnt as (select h.n, count(*) filter (where not h.gone or h.id = p_doc) as k from hit h group by h.n)
  select h.id, bool_or(cnt.k <= 8) from hit h join cnt on cnt.n = h.n where h.id <> p_doc group by h.id
$$;
-- '' — aka-uka; aks holda sabab: 'excluded' (kartada «oiladan chiqarish»), 'phone' (umumiy telefon yo'q), 'shared' (raqam juda ko'p bolada),
--   'surname' (telefon bir, familiya / ota-ona ismi har xil). p_shared — app.phone_kids natijasi (null — umumiy telefon yo'q).
create or replace function app.sibling_pair(p_a text, p_b text, p_shared boolean) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select case
    when exists (select 1 from public.students s join public.student_private sp on sp.id in (s.id, nullif(s."studentId", ''))
                  where s.id in (p_a, p_b) and sp."siblingDiscount" = 'Yoq') then 'excluded'
    when p_shared is null then 'phone'
    when not p_shared then 'shared'
    when app.card_stems(p_a) && app.card_stems(p_b) then ''
    else 'surname' end
$$;
create or replace function app.sibling_why(p_a text, p_b text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select app.sibling_pair(p_a, p_b, (select k.shared from app.phone_kids(p_a) k where k.doc = p_b))
$$;
create or replace function app.sibling_text(p_why text) returns text
language sql immutable set search_path = pg_catalog as $$
  select 'Avans faqat aka-uka (opa-singil) o''rtasida ko''chiriladi. ' || case p_why
    when 'excluded' then 'Bu bola kartasida «Aka-uka — oiladan chiqarish» belgisi bor. Haqiqiy aka-uka bo''lsa, Direktor shu belgini olib tashlasin («💸 Chegirma so''rash»).'
    when 'shared' then 'Ikkala kartadagi umumiy telefon 8 tadan ko''p o''quvchida yozilgan — oila raqami emas. Ikkala kartaga ota-onaning o''z raqamini yozing.'
    when 'surname' then 'Telefon bir xil, lekin familiya va ota-ona ismi mos emas. Haqiqiy aka-uka bo''lsa, ikkala kartada ota (yoki ona) F.I.Sh ni bir xil to''ldiring.'
    else 'Ikkala bola kartasida bir xil ota-ona telefoni yo''q. Haqiqiy aka-uka bo''lsa, ikkala kartaga bir xil telefon va ota-ona F.I.Sh ni yozing (qabulxona yoki Direktor).' end
$$;

-- ---------- Avansni kim ko'chiradi ----------
-- Moliya menejeri (o'zi bajargani — tasdiq). Direktor — faqat faol Moliya menejeri hisobi bo'lmasa.
create or replace function app.credit_move_ok() returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select app.has_role('finance_mgr') or (app.is_admin() and not exists (
    select 1 from public.users u where u.role = 'finance_mgr' and coalesce(nullif(u.status, ''), 'active') = 'active'))
$$;
-- Chaqiruvchi shu ikki kartadan birining telefonini yoki ota-ona / bola F.I.Sh ini oxirgi 30 kunda O'ZI o'zgartirgan bo'lsa — oxirgi o'zgarish
--   vaqti (o'zgarishlar tarixidan; yozilgan ustunlar: student-docs.sql, admission-crm.sql). null — o'zgartirmagan.
--   Ism va F.I.Sh tarixga reliz 79 dan yoziladi: undan oldingi o'zgarish bu yerda ko'rinmaydi (telefon — ko'rinadi).
create or replace function app.card_own_edit(p_a text, p_b text) returns timestamptz
language sql stable security definer set search_path = public, app, pg_temp as $$
  select max(c.at) from public.change_log c
   where c.actor_uid = app.uid() and c.at > now() - interval '30 days'
     and (c.tbl = 'student_private' and c.changes ?| array['parentPhone', 'parentPhone2', 'fatherName', 'motherName']
          and c.row_id in (select s.id from public.students s where s.id in (p_a, p_b) union select s."studentId" from public.students s where s.id in (p_a, p_b))
          or c.tbl = 'students' and c.changes ? 'name' and c.row_id in (p_a, p_b))
$$;
-- Sahifa uchun: shu bolaning aka-ukalari (faqat ism va sinf) va chaqiruvchi ko'chira oladimi. Direktor / Moliya menejeri.
create or replace function public.credit_move_kids(p_sid text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare v_doc text; v_kids jsonb; v_other text;
begin
  if not (app.is_admin() or app.has_role('finance_mgr')) then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select s.id into v_doc from public.students s where s.id = p_sid or s."studentId" = p_sid order by (s.id = p_sid) desc limit 1;
  if v_doc is null then return jsonb_build_object('ok', false, 'reason', 'student-notfound'); end if;
  with k as materialized (select p.doc, app.sibling_pair(v_doc, p.doc, p.shared) as why from app.phone_kids(v_doc) p)
  select coalesce(jsonb_agg(jsonb_build_object('sid', coalesce(nullif(s."studentId", ''), s.id), 'name', coalesce(s.name, ''),
           'grade', s.grade, 'letter', coalesce(nullif(s."classLetter", ''), s.track, '')) order by s.grade desc, s.name) filter (where k.why = ''), '[]'),
         min(k.why) filter (where k.why <> '')
    into v_kids, v_other from k join public.students s on s.id = k.doc;
  return jsonb_build_object('ok', true, 'can', app.credit_move_ok(), 'kids', v_kids,
    'hint', case when jsonb_array_length(v_kids) = 0 then app.sibling_text(coalesce(v_other, 'phone')) end);
end $$;
revoke all on function public.credit_move_kids(text) from public, anon;
grant execute on function public.credit_move_kids(text) to authenticated;

-- ---------- Farzand bog'lash so'rovi: kim tasdiqlaydi ----------
-- review: null — Direktor (avvalgi navbat: kod ko'radigan xodim, boshqa hisobga bog'langan bola); 'curator' — sinf rahbari;
--   'nocurator' — telefon mos emas, lekin so'rov paytida sinfda faol hisobli rahbar yo'q edi (Direktor; rahbar keyin tayinlansa — u ham).
--   status 'rejected' — sinf rahbari so'rovi rad etilgan: hech narsa ochilmaydi, ota-ona kabinetda natijani ko'radi.
alter table public.child_claims add column if not exists review text;
alter table public.child_claim_attempts add column if not exists req text;   -- shu urinishda yangi so'rov ochildi (o'quvchi kaliti) — so'rovlar chegarasi

create or replace function app.account_phone(p_uid text) returns text
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce((select app.tg_phone(u.phone) from public.users u
     where u.id = p_uid and app.sales_valid(app.tg_phone(u.phone))
       and lower(coalesce((select a.email from auth.users a where a.id::text = u.id), u.email, '')) like app.tg_phone(u.phone) || '@phone.%'), '')
$$;
create or replace function app.class_curators(p_ck text) returns table (uid text, name text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select u.id, coalesce(nullif(btrim(u.name), ''), 'Sinf rahbari') from public.users u
   where coalesce(nullif(u.status, ''), 'active') = 'active'
     and ((coalesce(u."homeroomClasses", '[]'::jsonb) ? p_ck
           and (u.role = 'admin' or app.u_has(u.role, u."extraRoles", 'zavuch') or app.u_has(u.role, u."extraRoles", 'kurator') or app.u_has(u.role, u."extraRoles", 'teacher')))
          or (coalesce(u."assignedClasses", '[]'::jsonb) ? p_ck and app.u_has(u.role, u."extraRoles", 'kurator')))
$$;
-- Telefon sababli kutilayotgan so'rovlar va ularni ko'ra oladigan rahbarlar. Kirmaydi: rahbarning o'z hisobi (o'z so'rovini tasdiqlamaydi),
--   kodni ko'radigan xodim yoki ish hisobiga aylangan, bloklangan / o'chirilgan hisob — ular Direktorda qoladi.
create or replace function app.curator_claims() returns table (id text, uid text, doc text, ck text, curators text[], names text[])
language sql stable security definer set search_path = public, app, pg_temp as $$
  select q.id, q.uid, q.doc, q.ck, array_agg(c.uid order by c.uid), array_agg(c.name order by c.uid) from (
    select cc.id, cc.uid, s.id as doc, app.student_class_key(s.lang, s.grade, s."classLetter", s.track) as ck
      from public.child_claims cc join public.students s on s.id = app.claim_row(cc."studentId", cc.code)
      join public.users u on u.id = cc.uid
     where cc.status = 'pending' and cc.review in ('curator', 'nocurator') and coalesce(u.status, '') <> 'blocked'
       and coalesce(u.role, '') not in ('accountant', 'sales')
       and not (app.u_has(u.role, u."extraRoles", 'zavuch') or app.u_has(u.role, u."extraRoles", 'reception'))) q
    join lateral app.class_curators(q.ck) c on c.uid <> q.uid
   group by q.id, q.uid, q.doc, q.ck
$$;
-- Sahifa: sinf rahbariga — faqat o'z sinfining so'rovlari (so'ragan odamning ismi va telefoni, bola ismi va sinfi, nega so'rov bo'lgani);
--   kartadagi raqam, kod, o'quvchi ID'si berilmaydi. Direktorga — qaysi so'rovni qaysi rahbar ko'rayotgani (id va ism).
create or replace function public.child_claim_queue() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if app.uid() is null then raise exception 'auth required' using errcode = '42501'; end if;
  if app.is_admin() then
    return (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'curators', to_jsonb(q.names))), '[]') from app.curator_claims() q);
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', coalesce(nullif(btrim(u.name), ''), nullif(btrim(u.email), ''), ''),
                   'phone', app.account_phone(q.uid), 'role', coalesce(u.role, ''), 'child', coalesce(s.name, ''), 'grade', s.grade,
                   'letter', coalesce(nullif(s."classLetter", ''), s.track, ''), 'lang', coalesce(s.lang, ''), 'at', coalesce(cc."updatedAt", cc.created),
                   'why', case when app.account_phone(q.uid) = '' then 'no_phone' when cardinality(app.card_phones(q.doc)) = 0 then 'no_card' else 'other' end)
                 order by coalesce(cc."updatedAt", cc.created)), '[]')
            from app.curator_claims() q join public.child_claims cc on cc.id = q.id join public.users u on u.id = q.uid join public.students s on s.id = q.doc
           where app.uid() = any(q.curators));
end $$;
revoke all on function public.child_claim_queue() from public, anon;
grant execute on function public.child_claim_queue() to authenticated;

do $$ declare f text; begin
  foreach f in array array['app.card_phones(text)', 'app.card_stems(text)', 'app.phone_kids(text)', 'app.sibling_pair(text, text, boolean)', 'app.sibling_why(text, text)', 'app.sibling_text(text)',
      'app.name_stems(text, boolean)', 'app.credit_move_ok()', 'app.card_own_edit(text, text)', 'app.account_phone(text)', 'app.class_curators(text)', 'app.curator_claims()'] loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
  end loop;
end $$;

notify pgrst, 'reload schema';
