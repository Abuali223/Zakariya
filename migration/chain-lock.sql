\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: chain-lock.sql ALOHIDA ishga tushirilmaydi — zanjirning birinchi qadami (alohida ishlatilsa jadvallarni bekorga qulflaydi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- chain-lock.sql — zanjirning BIRINCHI qadami: barcha jadvallarni bir martada qulflash (ochiq sahifalar ishlab turganda deploy).
--   Muammo: zanjir jadvallarni fayllar tartibida, asta-sekin qulflar edi — shu payt yozayotgan foydalanuvchi bilan o'zaro qulflanib
--   qolardi («deadlock detected»): kassirning to'lovi yoki zanjirning o'zi uzilardi.
--   Endi: hammasi SHU YERDA, bir tartibda qulflanadi; undan keyin zanjir hech kimni kutmaydi, foydalanuvchi amallari esa zanjir
--   tugaguncha (odatda 1–3 s) navbatda turadi va o'zi davom etadi — xato chiqmaydi.
--   Tartib:
--     1) SHARE UPDATE EXCLUSIVE — o'qish va yozishni to'xtatmaydi, faqat avtomatik tozalovchini (autovacuum) chetlatadi;
--     2) uzoq tranzaksiya (hisobot, tugallanmagan seans) bo'lsa — hech narsani ushlamasdan kutiladi (sayt ishlayveradi);
--     3) ACCESS EXCLUSIVE: band jadval — hech narsa ushlamay kutiladi, qolganlari KUTMASDAN (nowait) olinadi. Bittasi band bo'lsa —
--        hammasi qo'yib yuboriladi va qaytadan uriniladi. Zanjir qulf ushlab turib kutmaydi — o'zaro qulflanish bo'lmaydi;
--     4) sayt juda band bo'lib, 5 s da ulgurmasa — qulf ushlab turib ham kutiladi, lekin faqat boshqa seanslarning «o'zaro qulflanish»
--        tekshiruvi (deadlock_timeout, 1 s) boshlanishidan OLDIN qo'yib yuboriladi: birov allaqachon kutayotgan bo'lsa — shuncha kam;
--     5) 45 s da ham olinmasa — «lock timeout» xatosi: baza o'zgarmaydi, deploy.sh o'zi qayta urinadi.
--   Faqat zanjir egasi qulflay oladigan jadvallar (UPDATE / DELETE / TRUNCATE huquqi); boshqasi o'tkazib yuboriladi.
-- =====================================================================
-- JIT zanjir so'rovlarini sekinlashtiradi (har biriga 0,3–0,7 s) — qulf shuncha uzoq ushlanardi. Faqat shu tranzaksiyada.
set local jit = off;
do $iqror_lock$
declare
  r text; v_all text[]; v_oids oid[]; v_first text; v_try int := 0; v_ok boolean := false;
  v_start timestamptz := clock_timestamp(); v_t0 timestamptz; v_left numeric; v_soft boolean;
  v_max constant interval := '45 seconds'; v_old text := current_setting('lock_timeout');
  v_dl numeric := 1000 * extract(epoch from current_setting('deadlock_timeout')::interval); v_budget numeric;
begin
  -- public.users — birinchi: deyarli har amal huquqni shu jadvaldan tekshiradi, ya'ni yangi amallar boshqa jadvalni ushlamasdan navbatga turadi.
  -- jadvallar va ko'rinishlar (views): ko'rinish faqat shu sxemalardagi jadvallarga tayansa (tizim jadvali qulflanmasin)
  select array_agg(c.oid::regclass::text order by c.relkind, c.oid = to_regclass('public.users') desc, n.nspname, c.relname), array_agg(c.oid) into v_all, v_oids
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where (n.nspname in ('public', 'app') and c.relkind in ('r', 'p', 'v') or n.nspname = 'storage' and c.relname = 'objects' and c.relkind in ('r', 'p'))
     and (has_table_privilege(c.oid, 'UPDATE') or has_table_privilege(c.oid, 'DELETE') or has_table_privilege(c.oid, 'TRUNCATE'))
     and (c.relkind <> 'v' or pg_has_role(c.relowner, 'USAGE') and not exists (
           select 1 from pg_rewrite w join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = w.oid and d.refclassid = 'pg_class'::regclass
             join pg_class t on t.oid = d.refobjid join pg_namespace tn on tn.oid = t.relnamespace
            where w.ev_class = c.oid and tn.nspname not in ('public', 'app')));
  if v_all is null then return; end if;   -- bo'sh baza (toza o'rnatish)
  foreach r in array v_all loop
    if not exists (select 1 from pg_class where oid = r::regclass and relkind = 'v') then execute format('lock table %s in share update exclusive mode', r); end if;
  end loop;
  while not v_ok loop
    v_try := v_try + 1;
    loop   -- uzoq tranzaksiya: hech narsa ushlamasdan kutish
      perform pg_stat_clear_snapshot();
      exit when clock_timestamp() - v_start > v_max or not exists (
        select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
         where l.locktype = 'relation' and l.granted and l.relation = any(v_oids) and l.pid <> pg_backend_pid()
           and a.backend_type = 'client backend' and clock_timestamp() - a.xact_start > interval '1 second');
      perform pg_sleep(0.1);
    end loop;
    v_soft := clock_timestamp() - v_start > interval '10 seconds';
    begin
      v_t0 := clock_timestamp();
      if v_soft then
        select least(150, v_dl * 0.8 - coalesce(max(extract(epoch from v_t0 - l.waitstart) * 1000), 0)) into v_budget from pg_locks l where not l.granted and l.pid <> pg_backend_pid();
      end if;
      foreach r in array v_all loop
        v_first := r;
        if v_soft then
          v_left := v_budget - extract(epoch from clock_timestamp() - v_t0) * 1000;
          if v_left < 5 then raise lock_not_available; end if;
          perform set_config('lock_timeout', round(v_left) || 'ms', true);
          execute format('lock table %s in access exclusive mode', r);
        else execute format('lock table %s in access exclusive mode nowait', r); end if;
      end loop;
      v_ok := true;
    exception when lock_not_available or deadlock_detected then   -- shu urinishda olingan hamma qulf qo'yib yuborildi
      if clock_timestamp() - v_start > v_max then
        raise exception 'canceling statement due to lock timeout: sayt band — % ta urinishda jadvallarni qulflab bo''lmadi (oxirgi band jadval: %)', v_try, v_first using errcode = 'lock_not_available';
      end if;
    end;
    if not v_ok then perform pg_sleep(0.005 + random() * case when v_soft then 0.15 else 0.02 end); end if;
  end loop;
  perform set_config('lock_timeout', v_old, true);
  perform set_config('iqror.lock_at', clock_timestamp()::text, true);
  raise notice 'qulf: % ta jadval, %-urinishda, % ms', cardinality(v_all), v_try, round(extract(epoch from clock_timestamp() - v_start) * 1000);
end $iqror_lock$;
-- baza-cheklov.sql qo'ygan qiymat cheklovlari zanjir davomida olib turiladi va oxirida qayta qo'yiladi: eski (cheklovdan oldingi) buzuq qatorni
--   zanjirning biror UPDATE'i o'zgartirsa, o'rnatish to'xtab qolmasin. Jadvallar qulflangan — tashqaridan hech kim cheklovsiz yoza olmaydi;
--   zanjir xato bilan tugasa cheklovlar joyida qoladi (hammasi bitta tranzaksiyada).
do $iqror_chk$
declare r record;
begin
  for r in select c.conrelid::regclass::text as tbl, c.conname from pg_constraint c
            where c.contype = 'c' and c.connamespace = 'public'::regnamespace and obj_description(c.oid, 'pg_constraint') = 'baza-cheklov.sql' loop
    execute format('alter table %s drop constraint %I', r.tbl, r.conname);
  end loop;
end $iqror_chk$;
