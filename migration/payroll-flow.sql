\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: payroll-flow.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- payroll-flow.sql — OYLIK VEDOMOSTI TARTIBI (egasi, 2026-12-24):
--   «Oylik vedomost HR dan buxgalter va kassirga tushadi, kassir maosh hisoblab vedomost tayyorlab moliya menejeriga beradi. Moliya
--    menejeri tasdiqlab direktorga imzo qo'yib tasdiqlashga beradi … Tasdiq bo'lganidan keyin kassir oyliklarni tarqatadi.»
--   1) payroll_steps — har qadam jurnali: kim (uid, rol, ism), qachon, izoh, jamlar; tayyorlash va Direktor tasdig'ida — qatorlar nusxasi.
--      Faqat qo'shiladi (brauzer roliga yozish huquqi yo'q; o'zgartirish / o'chirish — trigger rad etadi).
--   2) payroll_hr_send — HR oy ma'lumotini (xodimlar, davomat, ta'til, o'rinbosarlik) tekshirib, buxgalter va kassirga yuboradi.
--   3) Eski tartibda (HR yuborishisiz) yuborilib, tasdiqlanmagan vedomostlar kassirga qaytariladi — qatorlari jurnalda saqlanadi.
--   Tayyorlash, ikki bosqichli tasdiq, qaytarish, qayta ochish va to'lov darvozasi — payroll-approval.sql.
-- Idempotent.
-- =====================================================================

create table if not exists public.payroll_steps (
  id        text primary key,                      -- 'YYYY-MM_0001'
  "runId"   text not null,                         -- oy (payroll_runs.id)
  seq       int not null,
  version   int not null default 0,                -- vedomost versiyasi (har tayyorlashda +1)
  step      text not null check (step in ('hr_send', 'submit', 'fin_ok', 'approve', 'return', 'reopen', 'migrate')),
  "byUid"   text, "byRole" text, "byName" text,
  at        timestamptz not null default now(),
  note      text,
  totals    jsonb not null default '{}'::jsonb,
  lines     jsonb                                  -- tayyorlash / tasdiq / eski tartibdan o'tkazishda vedomost qatorlari nusxasi
);
create unique index if not exists payroll_steps_run_uq on public.payroll_steps("runId", seq);
alter table public.payroll_steps enable row level security;
revoke all on public.payroll_steps from anon, authenticated;
grant select on public.payroll_steps to authenticated;
grant all on public.payroll_steps to service_role;
drop policy if exists pst_sel on public.payroll_steps;
create policy pst_sel on public.payroll_steps for select using (app.can_see_salary());

create or replace function app.payroll_steps_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  raise exception 'Vedomost qadamlari jurnali faqat qo''shiladi (o''zgartirish va o''chirish yo''q)' using errcode = '42501';
end $$;
revoke all on function app.payroll_steps_guard() from public, anon, authenticated;
drop trigger if exists trg_payroll_steps_guard on public.payroll_steps;
create trigger trg_payroll_steps_guard before update or delete on public.payroll_steps
  for each row execute function app.payroll_steps_guard();

-- Qadamni yozish (faqat vedomost funksiyalari ichidan; payroll_runs qatori shu tranzaksiyada qulflangan — tartib raqami takrorlanmaydi).
create or replace function app.payroll_step(p_month text, p_step text, p_note text, p_lines boolean) returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); v_seq int; v_ver int; v_tot jsonb;
begin
  select r.version, r.totals into v_ver, v_tot from public.payroll_runs r where r.id = p_month;
  select coalesce(max(s.seq), 0) + 1 into v_seq from public.payroll_steps s where s."runId" = p_month;
  insert into public.payroll_steps (id, "runId", seq, version, step, "byUid", "byRole", "byName", at, note, totals, lines)
  values (p_month || '_' || lpad(v_seq::text, 4, '0'), p_month, v_seq, coalesce(v_ver, 0), p_step, v_uid,
          case when v_uid is null then 'system' else (select u.role from public.users u where u.id = v_uid) end,
          (select coalesce(nullif(btrim(u.name), ''), nullif(btrim(concat_ws(' ', u."firstName", u."lastName")), '')) from public.users u where u.id = v_uid),
          app.fin_now(), nullif(btrim(coalesce(p_note, '')), ''), coalesce(v_tot, '{}'::jsonb),
          case when p_lines then (select jsonb_agg(to_jsonb(l) - array['id', 'runId'] order by l."personId") from public.payroll_lines l where l."runId" = p_month) end);
end $$;
revoke all on function app.payroll_step(text, text, text, boolean) from public, anon, authenticated;

-- HR → buxgalter va kassir. HR menejer (yoki Direktor — HR yo'qligida) oy ma'lumotini tekshirib yuboradi. Moliya menejeri yoki Direktorda turgan
--   va tasdiqlangan vedomost ustidan qayta yuborilmaydi. Qaytarilgan vedomostda HR yana yuborishi mumkin (ma'lumot tuzatilgan bo'lsa).
create or replace function public.payroll_hr_send(p_month text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare v_uid text := app.uid(); r public.payroll_runs%rowtype;
begin
  if v_uid is null or not (app.has_role('hr') or app.has_role('director')) then
    raise exception 'Ruxsat yo''q: oy ma''lumotini HR menejer (yoki Direktor) yuboradi' using errcode = '42501';
  end if;
  if coalesce(p_month, '') !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'Oy noto''g''ri (YYYY-MM)' using errcode = '22023'; end if;
  if p_month > to_char(app.fin_today(), 'YYYY-MM') then return jsonb_build_object('ok', false, 'reason', 'future'); end if;
  insert into public.payroll_runs(id, status) values (p_month, 'draft') on conflict (id) do nothing;
  select * into r from public.payroll_runs where id = p_month for update;
  if r.status in ('submitted', 'fin_ok', 'approved') then return jsonb_build_object('ok', false, 'reason', 'status', 'status', r.status); end if;
  update public.payroll_runs set status = 'hr_sent', "hrBy" = v_uid, "hrAt" = app.fin_now(), "hrNote" = nullif(btrim(coalesce(p_note, '')), '')
   where id = p_month;
  perform app.payroll_step(p_month, 'hr_send', p_note, false);
  return jsonb_build_object('ok', true, 'status', 'hr_sent');
end $$;
revoke all on function public.payroll_hr_send(text, text) from public, anon;
grant execute on function public.payroll_hr_send(text, text) to authenticated, service_role;

-- Eski tartibda (Moliya menejeri tuzib, HR ga yuborgan) hali tasdiqlanmagan vedomostlar: yangi tartibda ularni tasdiqlaydigan bosqich yo'q —
--   «Qaytarilgan» holatiga o'tadi: HR ma'lumotni yuboradi, kassir qayta hisoblab tayyorlaydi. Qatorlar o'chmaydi (vedomostda turadi va
--   jurnalda nusxasi qoladi); tasdiqlangan va to'langan oylarga tegilmaydi. Yangi tartibda «submitted» doim hrAt bilan — keyingi deployda 0 ta.
do $pf$
declare m text; n int := 0;
begin
  for m in select r.id from public.payroll_runs r where r.status in ('submitted', 'fin_ok') and r."hrAt" is null order by r.id for update loop
    perform app.payroll_step(m, 'migrate', 'Eski tartibda yuborilgan vedomost (yangi tartibga o''tishda qaytarildi) — qatorlar nusxasi', true);
    update public.payroll_runs set status = 'returned', "returnedBy" = null, "returnedAt" = app.fin_now(),
           "returnNote" = 'Yangi tartib: HR oy ma''lumotini yuboradi, kassir vedomostni qayta hisoblab tayyorlaydi, keyin Moliya menejeri va Direktor tasdiqlaydi'
     where id = m;
    n := n + 1;
    raise notice 'Oylik vedomosti: % oy eski tartibda yuborilgan va tasdiqlanmagan edi — yangi tartib bo''yicha qaytarildi (qatorlar saqlandi)', m;
  end loop;
  if n = 0 then raise notice 'Oylik vedomosti: eski tartibda tasdiq kutayotgan oy yo''q (0)'; end if;
end $pf$;

-- Sahifa uchun: oy vedomostining holati va qadamlari (kim, qachon, izoh). Maoshni ko'radiganlar va buxgalter; qatorlar nusxasi berilmaydi.
create or replace function public.payroll_flow(p_month text) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare r public.payroll_runs%rowtype;
begin
  if not (app.can_see_salary() or app.acc_read()) then raise exception 'Ruxsat yo''q' using errcode = '42501'; end if;
  select * into r from public.payroll_runs where id = p_month;
  return jsonb_build_object('ok', true, 'month', p_month, 'status', coalesce(r.status, 'draft'), 'version', coalesce(r.version, 0),
    'steps', coalesce((select jsonb_agg(jsonb_build_object('step', s.step, 'version', s.version, 'by', s."byUid", 'byName', s."byName", 'byRole', s."byRole",
                                                           'at', s.at, 'note', s.note, 'payable', s.totals -> 'payable') order by s.seq)
                         from public.payroll_steps s where s."runId" = p_month), '[]'::jsonb));
end $$;
revoke all on function public.payroll_flow(text) from public, anon;
grant execute on function public.payroll_flow(text) to authenticated;

notify pgrst, 'reload schema';
