-- =====================================================================
-- «Kassa» / moliya moduli tekshiruvi — FAQAT O'QIYDI (bazaga hech narsa yozmaydi). Moliya ish rejasi, F1.18.
--   Ishlatish (VPS; o'rnatishdan keyin va istalgan payt — masalan har oy oxirida):
--     sudo docker exec -i supabase-db psql -U postgres -d postgres -X -P pager=off < ~/iqror-repo/migration/kassa-checks.sql
--   (migration/deploy/full-deploy.sh buni «Keyingi tekshiruvlar»da o'zi ishga tushiradi.)
--   O'qish: har band ostida BO'SH jadval = muammo yo'q. Muammo qatorlari «!!» bilan boshlanadi. Oxirgi qator — yakun:
--     «✅ Kassa tekshiruvi: muammo topilmadi»  yoki  «!! Kassa tekshiruvi: N ta muammo qatori …».
--   Chiqishda ism, telefon va pul summalari YO'Q — faqat identifikatorlar, sanalar, sonlar va farqlar (ko'chirib yuborish xavfsiz).
--   Modul o'rnatilmagan bazada faqat 1-band ishlaydi. Sxema eski bo'lsa ayrim band ERROR berishi mumkin — keyingilari baribir
--     ishlaydi, yakunda «bajarilmagan bandlar» soni ko'rsatiladi.
--   Bandlar: 1–10 — tuzilma va huquqlar (har doim bir xil bo'lishi kerak); 11–22 — ma'lumot yaxlitligi; 23 — himoya mantig'i izi
--     (funksiya matnlari, himoya triggerlari, o'qish siyosatlari va cheklovlar — shu reliz toza zanjiridan olingan barmoq izlari bilan
--     solishtiriladi; qo'lda «tuzatilgan» funksiya yoki o'chirilgan cheklov keyingi deploydan oldin ham ko'rinadi); 24 — vazifalar
--     ajratilishi (ma'lumot: tasdiqsiz o'tgan hujjat, o'zi tasdiqlagan / pul bergan / tekshirgan); 25 — holat (ma'lumot uchun).
--   QOIDA: modul relizi o'zgarganda want_ver va 3-banddagi kutilgan sonlar yangilanadi (migration/fin-version.sql ga qarang); har
--     reliz (va himoya funksiyasi, trigger, siyosat yoki cheklov o'zgargan har o'zgarish) bilan 23-band barmoq izlari toza zanjirdan
--     qayta yoziladi: bash migration/kassa-fingerprints.sh (lokal sinov bazasida; pastdagi «barmoq-izlari» bloki — qo'lda tahrirlanmaydi).
--     Sinovi — migration/test-kassa-checks.sql (har band uchun toza va buzilgan holat).
--   Barmoq izi: funksiya — matni (prosrc), argumentlari, natijasi, tili, SECURITY DEFINER, o'zgaruvchanligi, search_path; trigger — jadval,
--     voqealar, funksiya, ustunlar; siyosat — buyruq, rollar, USING / WITH CHECK ifodasi; cheklov — ta'rifi. Funksiya va trigger izi
--     PostgreSQL versiyasiga bog'liq emas; siyosat va cheklov ifodasi (deparse) versiyaga bog'liq bo'lishi mumkin — bazaning asosiy
--     versiyasi izlar yozilgan versiyadan farq qilsa, ular solishtirilmaydi (25-bandda yoziladi; to'liq solishtirish — verify-db.sh).
-- =====================================================================
\set QUIET on
set default_transaction_read_only = on;
\pset footer off
\pset null ''
\set bad 0
\set err 0
\set want_ver 76
\set ver 0
-- har band bo'yicha muammo qatorlari soni (c1 … c24) — sinov (test-kassa-checks.sql) shularni o'qiydi
\set c1 0 \set c2 0 \set c3 0 \set c4 0 \set c5 0 \set c6 0 \set c7 0 \set c8 0 \set c9 0 \set c10 0 \set c11 0
\set c12 0 \set c13 0 \set c14 0 \set c15 0 \set c16 0 \set c17 0 \set c18 0 \set c19 0 \set c20 0 \set c21 0 \set c22 0
\set c23 0 \set c24 0
\set fn_re '^(kassa|fin_|tuition_)'
\set fin_tables '{gl_accounts,fin_articles,fin_category_map,fin_op_rules,fin_org,fin_signatories,fin_counterparties,cash_desks,doc_counters,cash_days,cash_docs,cash_doc_lines,payment_allocations,cash_day_events,cash_counts,fin_snapshots,cash_prints,cash_handovers,fin_exp_docs,cash_doc_fixes,cash_doc_verify,cash_doc_files,fin_direct_log,fin_exp_class,fin_exp_class_sign,fin_bank_accounts,fin_bank_imports,fin_bank_lines,fin_bank_rules,fin_channels,fin_ch_settlements,fin_ch_closes,fin_rc_imports,fin_rc_rows,fin_rc_days,gl_periods,gl_entries,gl_lines,gl_sync_runs,gl_sync_problems,gl_openings,gl_opening_lines,gl_month_closes,gl_target_uses,fin_certs,fin_cal_marks,fin_fiscal_cfg,fin_fiscal_marks,fin_ko4_cfg,fin_ko4_signs,fin_ptax_reports,fin_esf,fin_regime}'
-- 23-band (qa-5): himoya mantig'i barmoq izlari — bazadagi holat (kind | name | h). Bitta so'rov matni — 23-band ham, izlarni qayta yozish
--   (bash migration/kassa-fingerprints.sh → «psql -v fp_dump=1», pastda) ham shuni ishlatadi. Nomlar search_path = public bilan olinadi.
--   Obyektlar: app / public dagi ^(kassa|fin_|tuition_) funksiyalar; moliya jadvallaridagi barcha va istalgan jadvaldagi trg_kassa_* /
--   trg_fin_* triggerlar (test soati qo'riqchisi ham); moliya jadvallarining va buxgalter o'qishining (*_acc_sel) siyosatlari; moliya
--   jadvallari cheklovlari (vazifalar ajratilishi: cash_days_verifier_ne_closer, cash_docs_approver_ne_requester ham).
select format($fp$
select 'func'::text as kind, n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as name,
       left(md5(concat_ws('#', p.prosrc, pg_get_function_result(p.oid), l.lanname, p.prokind, p.prosecdef, p.provolatile, p.proisstrict,
                          p.proretset, array_to_string(p.proconfig, ','))), 16) as h
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace join pg_language l on l.oid = p.prolang
 where n.nspname in ('app', 'public') and p.proname ~ %1$L
union all
select 'trigger', case when n.nspname = 'public' then '' else n.nspname || '.' end || c.relname || '.' || t.tgname,
       left(md5(concat_ws('#', t.tgtype, fn.nspname || '.' || fp.proname || '(' || pg_get_function_identity_arguments(fp.oid) || ')',
                          encode(t.tgargs, 'hex'), t.tgattr::text, pg_get_expr(t.tgqual, t.tgrelid), t.tgdeferrable, t.tginitdeferred)), 16)
  from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
  join pg_proc fp on fp.oid = t.tgfoid join pg_namespace fn on fn.oid = fp.pronamespace
 where not t.tgisinternal and n.nspname in ('app', 'public')
   and ((n.nspname = 'public' and c.relname = any(%2$L::text[])) or t.tgname ~ '^trg_(kassa|fin)_')
union all
select 'policy', p.tablename || '.' || p.policyname,
       left(md5(concat_ws('#', p.cmd, p.permissive, array_to_string(p.roles, ','), p.qual, p.with_check)), 16)
  from pg_policies p
 where p.schemaname = 'public' and (p.tablename = any(%2$L::text[]) or p.policyname like '%%\_acc\_sel')
union all
select 'constraint', c.relname || '.' || k.conname, left(md5(k.contype::text || '#' || pg_get_constraintdef(k.oid)), 16)
  from pg_constraint k join pg_class c on c.oid = k.conrelid
 where c.relnamespace = 'public'::regnamespace and c.relname = any(%2$L::text[])
$fp$, :'fn_re', :'fin_tables') as fp_have \gset
\if :{?fp_dump}
-- Izlarni qayta yozish rejimi (migration/kassa-fingerprints.sh): faqat «kind|name|h» qatorlari, boshqa band ishlamaydi.
set search_path = public;
\pset tuples_only on
\pset format unaligned
select x.kind || '|' || x.name || '|' || x.h from (:fp_have) x order by x.kind, x.name;
\quit
\endif

\qecho '== 1) SECURITY DEFINER funksiyalar search_path''siz (butun baza: app, public) — bunday funksiyani chaqiruvchi o''z sxemasi orqali aldashi mumkin'
select '!!' as belgi, n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as funksiya
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname in ('app', 'public') and p.prosecdef
   and not exists (select 1 from unnest(coalesce(p.proconfig, '{}'::text[])) c where c like 'search_path=%')
   and not exists (select 1 from pg_depend dp where dp.classid = 'pg_proc'::regclass and dp.objid = p.oid and dp.deptype = 'e')
 order by 2;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c1 \gset

select to_regclass('public.cash_docs') is not null and to_regclass('public.fin_org') is not null as has_kassa \gset
\if :has_kassa

select to_regprocedure('app.kassa_version()') is not null as has_ver \gset
\if :has_ver
select app.kassa_version() as ver \gset
\else
\set ver 0
\endif
select (:ver = :want_ver) as ver_ok \gset

\qecho '== 2) Modul relizi (deploy markeri): bazadagi reliz shu tekshiruv fayli kutgani bilan bir xil bo''lishi kerak'
select '!!' as belgi,
       case when :ver = 0 then 'app.kassa_version() yo''q — modul to''liq o''rnatilmagan (zanjirni qayta ishga tushiring)'
            else 'bazada reliz ' || :ver || ', tekshiruv fayli kutgani ' || :want_ver || ' — repo va baza turli relizda (git fetch + deploy)' end as muammo
 where :ver <> :want_ver;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c2 \gset

\if :ver_ok
\qecho '== 3) Obyektlar soni (shu reliz uchun kutilgan). Farq bo''lsa — qaysi obyektligini verify-db.sh ko''rsatadi'
select '!!' as belgi, x.nima, x.bor, case when x.aniq then '' else 'kamida ' end || x.kutilgan as kutilgan
  from (values
    ('moliya jadvallari', (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname = any(:'fin_tables'::text[])), 53, true),   -- +1: fin_regime (F6.5; ish rejimi va rozilik qaydi); +1: fin_esf (F6.4; ESF jurnali); +1: fin_ptax_reports (F6.3; topshirilgan maosh soliqlari hisoboti); +2: fin_ko4_cfg, fin_ko4_signs (F6.2; KO-4 imzolari); +2: fin_fiscal_cfg, fin_fiscal_marks (F6.1; fiskal qamrov); +1: fin_cal_marks (F5.6; muvofiqlik taqvimi belgilari); +1: fin_certs (F5.4; ma'lumotnomalar jurnali); +1: gl_target_uses (F4.11; maqsadli reyestr); +1: gl_month_closes (F4.5; oy yopish); +2: gl_openings, gl_opening_lines (F4.4; boshlang'ich qoldiq); +2: gl_sync_runs, gl_sync_problems (F4.3; sverka); +3: gl_periods, gl_entries, gl_lines (F4.1; bosh kitob); +3: fin_rc_imports, fin_rc_rows, fin_rc_days (F3.6; kabinet bilan solishtirish); +3: fin_channels, fin_ch_settlements, fin_ch_closes (F3.4; yo'ldagi pul); +1: fin_bank_rules (F3.3; tasniflash qoidalari); +3: fin_bank_accounts, fin_bank_imports, fin_bank_lines (F3.2; bank ko'chirmasi); +2: fin_exp_class, fin_exp_class_sign (F2.3; statiya tasnifi); +1: fin_direct_log (F2.9; to'g'ridan-to'g'ri yozuv detektori); +1: cash_doc_files (F2.6b; cheklar surati); +1: cash_doc_verify (F2.12, patta tekshiruv kaliti); +1: cash_handovers (state-6, ikki bosqichli smena topshirish); +1: fin_exp_docs (F2.1, xarajatlar reyestri); +1: cash_doc_fixes (F2.13, qayta tasnif dalolatnomasi)
    ('ochiq (public) funksiyalar', (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ :'fn_re'), 158, true),   -- +1: fin_rows_lite (moliya ekranlari uchun yengil qatorlar); +1: fin_pay_checked (Click kabineti bilan solishtirish belgisi); +3: fin_old_pay_site, fin_old_pay_import, fin_old_pay_batch_void (reliz 64, Google Sheets importi); +2: fin_old_pay_add, fin_old_pay_void (reliz 63, eski sanali tushum); +1: kassa_month_report (reliz 61, RP-23 — kassir oylik hisoboti); +1: fin_bank_import_undo (audit 2026-12-15, A6-F1); +2: fin_regime_state, fin_regime_save (F6.5); +4: fin_esf_state, _fields, _save, _cfg_save (F6.4); +2: fin_ptax_state, fin_ptax_report_save (F6.3); +3: fin_ko4_state, fin_ko4_sign, fin_ko4_cfg_save (F6.2); +3: fin_fiscal_state, fin_fiscal_cfg_save, fin_fiscal_mark (F6.1); +2: fin_cal_state, fin_cal_mark (F5.6); +1: fin_gl_control (F5.5); +5: fin_cert_preview, fin_cert_issue, fin_cert_list, fin_cert_get, fin_cert_revoke (F5.4; QR tekshiruvi — public.verify_cert: mehmonga ataylab ochiq, verify_patta kabi doiradan tashqarida); +1: fin_gl_accrual (F5.3); +1: fin_gl_cf (F5.2); +1: fin_gl_forms (F5.1); +3: fin_gl_target_state, fin_gl_target_post, fin_gl_target_void (F4.11); +1: fin_gl_recon (F4.10); +1: fin_gl_export (F4.9); +4: fin_gl_manual_state, fin_gl_manual_post, fin_gl_manual_reverse, fin_gl_reclass (F4.8); +2: fin_gl_payroll_state, fin_gl_payroll_tax_set (F4.7); +4: fin_gl_osv, fin_gl_card, fin_gl_journal, fin_gl_analysis (F4.6); +3: fin_gl_close_state, fin_gl_close_confirm, fin_gl_close_run (F4.5); +5: fin_gl_opening_state, fin_gl_opening_build, fin_gl_opening_set, fin_gl_opening_approve, fin_gl_opening_void (F4.4); +2: fin_gl_sync_run, fin_gl_sync_state (F4.3); +2: fin_gl_backpost, fin_gl_doc_gaps (F4.2); +3: fin_gl_period_state, fin_gl_period_lock, fin_gl_entry_get (F4.1); +5: fin_rc_import, fin_rc_state, fin_rc_day, fin_rc_note, fin_rp11 (F3.6); +2: fin_card_state, fin_card_detail (F3.5); +8: fin_ch_state, fin_ch_lines, fin_ch_detail, fin_ch_settle, fin_ch_auto, fin_ch_close, fin_ch_reopen, fin_ch_cfg_save (F3.4); +6: fin_bank_line_set, fin_bank_confirm, fin_bank_auto, fin_bank_candidates, fin_bank_rules, fin_bank_rule_save (F3.3); +4: fin_bank_account_save, fin_bank_import, fin_bank_state, fin_bank_lines (F3.2); +3: fin_exp_class_list, fin_exp_classify, fin_exp_class_sign (F2.3); +4: fin_pay_cancel, fin_pay_rev_done, fin_guard_report, fin_marketing_spend (F2.9); +2: kassa_doc_files, kassa_doc_files_add (F2.6b); +1: kassa_acc_card (F2.6; RP-07); +1: fin_matrix (F2.5; RP-09); +1: kassa_book_cover (F2.12; patta tekshiruvi — public.verify_patta: mehmonga ataylab ochiq, verify_doc kabi moliya nomlari doirasidan tashqarida); +1: fin_refund_credit (F2.11); +1: kassa_staff_open (acc-1); +1: fin_counterparty_confirm (sec-3); +2: kassa_handover_accept, kassa_handover_cancel (state-6); +3: fin_exp_refs, fin_exp_save, fin_exp_void (F2.1); +2: fin_cp_save, fin_cp_statement (F2.2); +5: kassa_fix_request, kassa_fix_decide, kassa_fix_cancel, kassa_fix_list, kassa_fix_get (F2.13); +1: kassa_pay_sheet (F2.14); +1: kassa_month_check (F2.8)
    ('ichki (app) funksiyalar', (select count(*) from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname ~ :'fn_re'), 345, true),   -- +1: kassa_l2_solo (2-ro'yxatdagi yagona faol xodim); +4: kassa_step, kassa_step_check, kassa_undecided, kassa_staff_left (reliz 71, naqd pul qadami 500 so'm); +1: fin_old_pay_range, +3: kassa_z_off, kassa_z_check, kassa_z_switch (reliz 63); +3: fin_bank_exp_follow (qayta audit 2026-12-17, R5-1), fin_gl_entry_pairs (R6-5), fin_gl_man_skey (R4-3); +2: fin_bank_tok, fin_bank_words_tok (audit 2026-12-15, A6-F3); +2: fin_exp_classify_core, fin_exp_class_sign_core (reliz 57; F2.3 o'ramlari — bayroq set_config bilan); +3: fin_regime_guard, _clean, _check (F6.5); +6: fin_esf_guard, _rights, _month, _cfg, _fields, _fp (F6.4); +4: fin_ptax_guard, _month, _rows, _calc (F6.3); +5: fin_ko4_guard, _mode, _payload, _day, _eri_days (F6.2); +4: fin_fiscal_guard, _rights, _month, _calc (F6.1); +9: fin_cal_guard, _items, _range, _nth_wd, _last_wd, _due, _periods, _rights, _calc (F5.6); +2: fin_gl_ctl_calc, fin_gl_ctl_mc1 (F5.5); +10: fin_cert_guard, _org_of, _period, _student, _parent, _employer, _rights, _build, _org, _json (F5.4); +2: fin_gl_f2_income, fin_gl_f2_270 (F5.3); +5: fin_gl_is_cash, fin_gl_cf_code, fin_gl_f4_def, fin_gl_f4_fill, fin_gl_cf_calc (F5.2); +6: fin_gl_f1_line, _f2_line, _form_def, _form_fill, _f1_vals, _f2_vals (F5.1); +4: fin_gl_target_guard, _bal, _used, _check (F4.11); +2: fin_gl_recon_calc, fin_gl_recon_mc1 (F4.10); +1: fin_gl_exp_pairs (F4.9); +7: fin_gl_man_templates, _banned, _reason, _req, _day, _line_check, _slice (F4.8); +6: fin_gl_pay_cfg, _ref, _amt, _tax_on, _rows, fin_gl_payroll_want (F4.7); +7: fin_gl_rep_rights, _period, _account, _limit, _an, _basis, _names (F4.6); +14: fin_gl_close_guard, _rights, _month, _pstat, _sync_pending, _mc1, _pair, _xfer, _want, _diff, _tbal, _steps, _ready, _turn (F4.5); +12: fin_gl_open_guard, fin_gl_open_rights, fin_gl_open_add, fin_gl_open_prob, fin_gl_open_snap, fin_gl_open_calc, fin_gl_open_fp_calc, fin_gl_open_fp_stored, fin_gl_open_check, fin_gl_open_store, fin_gl_open_acc_lines, fin_gl_open_current (F4.4); +13: fin_gl_an, fin_gl_ln, fin_gl_norm, fin_gl_entry_norm, fin_gl_day_open, fin_gl_art_acc, fin_gl_prob, fin_gl_pay_lines, fin_gl_swap, fin_gl_sync_want, fin_gl_sync_apply, fin_gl_sync, fin_gl_sync_night (F4.3); +9: fin_gl_doc_an, fin_gl_doc_label, fin_gl_doc_in, fin_gl_doc_post, fin_gl_fix_post, fin_gl_doc_void, fin_gl_doc_trg, fin_gl_fix_trg, fin_gl_backpost (F4.2); +10: fin_gl_append_only, fin_gl_period_guard, fin_gl_check, fin_gl_balance_trg, fin_gl_start, fin_gl_needs_article, fin_gl_insert, fin_gl_post, fin_gl_reverse, fin_gl_reader (F4.1); +2: fin_alloc_snap, fin_alloc_write (F3.7; barcha kanallar taqsimoti); +5: fin_rc_items, fin_rc_covered, fin_rc_days, fin_rc_rights, fin_rc_channel (F3.6); +6: fin_card_manual, fin_acc_manual, fin_card_art_ok, fin_card_days, fin_card_open, fin_card_line_guard (F3.5); +11: fin_ch_rates, fin_ch_rate_ok, fin_ch_line_ok, fin_ch_month_of, fin_ch_closed, fin_ch_moves, fin_ch_month, fin_ch_detect, fin_ch_guess, fin_ch_set_json, fin_ch_line_guard (F3.4); +7: fin_bank_norm, fin_bank_words_hit, fin_bank_art_fits, fin_bank_link_article, fin_bank_suggest, fin_bank_autorun, fin_bank_line_json (F3.3); +2: fin_bank_key, fin_bank_manual (F3.2); +6: fin_class_guard, fin_class_months, fin_class_in, fin_class_article_ok, fin_class_ok, fin_class_stats (F2.3); +6: fin_guard_on, fin_guard_since, fin_guard_check, fin_guard_brief, fin_direct_note, fin_direct_detect (F2.9); +5: kassa_adv_days, kassa_adv_block, kassa_acc_late, kassa_files_norm, kassa_files_add (F2.6b); +4: kassa_acc_part, kassa_acc_due, kassa_adv_approve, kassa_acc_fifo (F2.6); +1: fin_pos_article (F2.5; lavozim -> statiya); +1: kassa_vtok (F2.12); +1: fin_exp_kind (F2.4); +5: fin_lock_hit, fin_lock_invoices, fin_lock_credit, fin_lock_refunds, fin_lock_payroll (F2.8, 2-qism); +8: fin_exp_article_ok, fin_exp_docno_key, fin_exp_who, fin_exp_json, fin_exp_legacy_void, fin_exp_legacy_check, fin_exp_guard, fin_exp_doc_guard (F2.1); +1: kassa_user_label (F1.21); +1: kassa_damage_open (acc-4); +3: kassa_adv_article (acc-5), kassa_exp_category (acc-9), kassa_refund_resplit (acc-7); +4: kassa_golive_guard, kassa_restart_adj, kassa_desk_balance (ui-5, §9 qayta ishga tushirish), kassa_cash_rows (crit-1); +4: kassa_periods, kassa_pre_day (g4v-1), kassa_restart_stale (g4v-2), kassa_reconcile_range (g4v-4); +2: kassa_user_cards (sec-1), kassa_org_due (sec-3); +4: kassa_handover_guard, kassa_handover_pending, kassa_handover_block (state-6), kassa_op_user (sec-2); +1: kassa_shortage_default (sec-2 / sec-4); +1: kassa_shortage_why (g6v-3); +3: kassa_pending_parse, kassa_pending_open, kassa_day_pending (state-2, crit-3); +2: kassa_z_day (g7v-1), kassa_pending_merge (g7v-3); +1: fin_lock_receipt (state-1); +2: kassa_emp_left (g9: ketgan xodimga yangi avans yo'q), kassa_handover_stale (g9: qabul qilinmay qolgan smena topshirish); +4: fin_cp_digits, fin_cp_name_key, fin_cp_stir_check, fin_cp_day (F2.2); +7: kassa_fix_guard, kassa_eff_art, kassa_eff_doc, kassa_fix_target, kassa_fix_state, kassa_fix_article, kassa_fix_json (F2.13); +2: kassa_deposit_cfg, kassa_limit_hint (Sh-8 B15); +1: kassa_blanks (F2.8, INV-16)
    ('himoya triggerlari (trg_kassa_*, trg_fin_*)', (select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid
                                                      where not t.tgisinternal and c.relnamespace = 'public'::regnamespace and t.tgname ~ '^trg_(kassa|fin)_'), 63, true),   -- +1: trg_fin_regime_guard (fin_regime — F6.5); +1: trg_fin_esf_guard (fin_esf — F6.4); +1: trg_fin_ptax_guard (fin_ptax_reports — F6.3); +2: trg_fin_ko4_guard (fin_ko4_cfg, fin_ko4_signs — F6.2); +2: trg_fin_fiscal_guard (fin_fiscal_cfg, fin_fiscal_marks — F6.1); +1: trg_fin_cal_guard (fin_cal_marks — F5.6); +1: trg_fin_cert_guard (fin_certs — F5.4); +1: trg_fin_gl_target_guard (gl_target_uses — F4.11); +1: trg_fin_gl_close_guard (gl_month_closes — F4.5); +2: trg_fin_gl_open_guard (gl_openings, gl_opening_lines — F4.4); +2: trg_fin_gl_doc (cash_docs), trg_fin_gl_fix (cash_doc_fixes) (F4.2); +4: trg_fin_gl_append_only (gl_entries, gl_lines), trg_fin_gl_period_guard, trg_fin_gl_balance (F4.1); +1: trg_fin_card_line_guard (fin_bank_lines — F3.5); +1: trg_fin_ch_line_guard (fin_bank_lines — F3.4); +2: trg_fin_class_guard (fin_exp_class, fin_exp_class_sign — F2.3); +5: trg_fin_direct (payments, invoices, student_credit, credit_ledger, expenses — F2.9); +1: trg_kassa_vtok (cash_docs — F2.12); +1: trg_fin_exp_0kind (expenses — F2.4); +5: trg_fin_zlock (invoices, credit_ledger, refunds, payroll_runs, payroll_lines — F2.8, 2-qism); +1: trg_kassa_handover_guard (state-6); +2: trg_fin_exp_guard (expenses), trg_fin_exp_doc_guard (F2.1); +1: trg_kassa_fix_guard (F2.13)
    ('o''qish siyosatlari (RLS)', (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename = any(:'fin_tables'::text[])), 52, true),   -- +1: fin_regime_sel (F6.5); +1: fin_esf_sel (F6.4); +1: fin_ptax_reports_sel (F6.3); +2: fin_ko4_cfg_sel, fin_ko4_signs_sel (F6.2); +2: fin_fiscal_cfg_sel, fin_fiscal_marks_sel (F6.1); +1: fin_cal_marks_sel (F5.6); +1: fin_certs_sel (F5.4); +1: gl_target_uses_sel (F4.11); +1: gl_month_closes_sel (F4.5); +2: gl_openings_sel, gl_opening_lines_sel (F4.4); +2: gl_sync_runs_sel, gl_sync_problems_sel (F4.3); +3: gl_periods_sel, gl_entries_sel, gl_lines_sel (F4.1); +3: fin_rc_imports_sel, fin_rc_rows_sel, fin_rc_days_sel (F3.6); +3: fin_channels_sel, fin_ch_settlements_sel, fin_ch_closes_sel (F3.4); +1: fin_bank_rules_sel (F3.3); +3: fin_bank_accounts_sel, fin_bank_imports_sel, fin_bank_lines_sel (F3.2); +2: fin_exp_class_sel, fin_exp_class_sign_sel (F2.3); +1: fin_direct_log_sel (F2.9); +1: cash_doc_files_sel (F2.6b); +1: cash_doc_verify_sel (F2.12); +1: cash_handovers_sel (state-6); +1: fin_exp_docs_sel (F2.1); +1: cash_doc_fixes_sel (F2.13)
    -- ma'lumotnomalar keyin to'ldirilishi mumkin — faqat kamayishi muammo
    ('hisobvaraqlar rejasi (gl_accounts)', (select count(*) from public.gl_accounts), 92, false),
    ('statiyalar (fin_articles)', (select count(*) from public.fin_articles), 76, false),   -- +1: OP-25 INPS (qayta audit 2026-12-17, R5-3)
    ('operatsiya qoidalari (fin_op_rules)', (select count(*) from public.fin_op_rules), 23, false)   -- 21 + in_damage_repay (acc-4) + out_overspend (F2.6)
  ) x(nima, bor, kutilgan, aniq)
 where x.bor <> x.kutilgan and (x.aniq or x.bor < x.kutilgan);
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c3 \gset
\endif

\qecho '== 4) Moliya funksiyalari search_path''siz (SECURITY DEFINER bo''lmaganlari ham)'
select '!!' as belgi, n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as funksiya
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname in ('app', 'public') and p.proname ~ :'fn_re'
   and not exists (select 1 from unnest(coalesce(p.proconfig, '{}'::text[])) c where c like 'search_path=%')
 order by 2;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c4 \gset

\qecho '== 5) Ichki (app.*) moliya funksiyalarini mijoz rollari chaqira oladi — faqat app.kassa_reader / kassa_operator / fin_list2 (RLS siyosatlari ishlatadi) va fin_direct_note (detektor triggeri so''rov egasi nomidan chaqiradi; faqat trigger ichidan) ochiq bo''lishi kerak'
select '!!' as belgi, 'app.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as funksiya,
       concat_ws(', ', case when has_function_privilege('anon', p.oid, 'execute') then 'anon' end,
                       case when has_function_privilege('authenticated', p.oid, 'execute') then 'authenticated' end) as chaqira_oladi
  from pg_proc p
 where p.pronamespace = 'app'::regnamespace and p.proname ~ :'fn_re'
   and p.proname not in ('kassa_reader', 'kassa_operator', 'fin_list2', 'fin_direct_note')
   and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
 order by 2;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c5 \gset

\qecho '== 6) Ochiq (public.*) moliya funksiyalari: tizimga kirmagan (anon) chaqira olmasligi, kirgan foydalanuvchi (authenticated) chaqira olishi kerak'
select '!!' as belgi, 'public.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as funksiya,
       case when has_function_privilege('anon', p.oid, 'execute') then 'anon chaqira oladi' else 'authenticated chaqira olmaydi (sahifa ishlamaydi)' end as muammo
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname ~ :'fn_re'
   and (has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('authenticated', p.oid, 'execute'))
 order by 2;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c6 \gset

\qecho '== 7) Moliya jadvallari: RLS yoqilgan, mijoz rollarida yozish huquqi va yozish siyosati yo''q, anon o''qiy olmaydi (yozish faqat funksiyalar orqali); kirgan foydalanuvchi o''qiy oladi (ko''rinishini siyosat belgilaydi)'
with t as (select c.oid, c.relname, c.relrowsecurity from pg_class c
            where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname = any(:'fin_tables'::text[]))
select '!!' as belgi, x.jadval, x.muammo
  from (select w.name as jadval, 'jadval yo''q' as muammo from unnest(:'fin_tables'::text[]) w(name) where not exists (select 1 from t where t.relname = w.name)
        union all
        select t.relname, 'RLS o''chiq' from t where not t.relrowsecurity
        union all
        select t.relname, r.rol || ': ' || pr.priv || ' huquqi bor'
          from t cross join (values ('anon'), ('authenticated')) r(rol) cross join (values ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE')) pr(priv)
         where case when pr.priv in ('INSERT', 'UPDATE') then has_any_column_privilege(r.rol, t.oid, pr.priv) else has_table_privilege(r.rol, t.oid, pr.priv) end
        union all
        select t.relname, 'anon: SELECT huquqi bor' from t where has_any_column_privilege('anon', t.oid, 'SELECT')
        union all
        -- qa-5: SELECT huquqi olib qo'yilsa sahifa ishlamaydi (hisoblagichlar — doc_counters — faqat funksiyalar orqali o'qiladi)
        select t.relname, 'authenticated: SELECT huquqi yo''q (sahifa o''qiy olmaydi)' from t where t.relname <> 'doc_counters' and not has_table_privilege('authenticated', t.oid, 'SELECT')
        union all
        select p.tablename, 'yozish siyosati: ' || p.policyname || ' (' || p.cmd || ')'
          from pg_policies p where p.schemaname = 'public' and p.tablename = any(:'fin_tables'::text[]) and p.cmd <> 'SELECT') x
 order by 2, 3;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c7 \gset

\qecho '== 8) Himoya triggerlari: yo''q yoki o''chirib qo''yilgan (o''zgarmaslik, kun va davr qulfi, server vaqti, «faqat funksiya orqali», test soati faqat sinov bazasida)'
select '!!' as belgi, w.jadval, w.trigger, case when t.oid is null then 'yo''q' else 'o''chirilgan (DISABLE)' end as holat
  from (values ('cash_counts', 'trg_kassa_append_only'), ('cash_day_events', 'trg_kassa_append_only'), ('cash_prints', 'trg_kassa_append_only'),
               ('fin_snapshots', 'trg_kassa_append_only'), ('payment_allocations', 'trg_kassa_append_only'),
               ('cash_days', 'trg_kassa_day_guard'), ('cash_desks', 'trg_kassa_desk_guard'), ('cash_doc_lines', 'trg_kassa_line_guard'),
               ('cash_handovers', 'trg_kassa_handover_guard'), ('cash_doc_fixes', 'trg_kassa_fix_guard'),   -- F2.13: qayta tasnif dalolatnomasi o'zgarmasligi
               ('cash_docs', 'trg_kassa_doc_guard'), ('cash_docs', 'trg_kassa_doc_after'), ('doc_counters', 'trg_kassa_counter_guard'),
               ('expenses', 'trg_kassa_cash_guard'), ('salary_payments', 'trg_kassa_cash_guard'), ('staff_advances', 'trg_kassa_cash_guard'),
               ('payments', 'trg_kassa_pay_guard'),
               ('expenses', 'trg_fin_exp_guard'), ('fin_exp_docs', 'trg_fin_exp_doc_guard'),   -- F2.1: xarajat hujjati qatorlari va hujjat o'zgarmasligi
               ('payments', 'trg_fin_zlock'), ('expenses', 'trg_fin_zlock'), ('salary_payments', 'trg_fin_zlock'), ('staff_advances', 'trg_fin_zlock'),
               ('payroll_steps', 'trg_payroll_steps_guard'), ('doc_prints', 'trg_doc_prints_guard'),   -- reliz 66: vedomost qadamlari va chop etish jurnali
               ('invoices', 'trg_fin_zlock'), ('credit_ledger', 'trg_fin_zlock'), ('refunds', 'trg_fin_zlock'),   -- F2.8 (2-qism): davr qulfi
               ('payroll_runs', 'trg_fin_zlock'), ('payroll_lines', 'trg_fin_zlock'),
               ('expenses', 'trg_fin_exp_0kind'),   -- F2.4: xarajat turi faqat id dan (naqd ko'rinishlar shu ustunga tayanadi)
               ('cash_docs', 'trg_kassa_vtok'),   -- F2.12: kirim orderi o'tkazilganda patta tekshiruv kaliti
               ('payments', 'trg_fin_direct'), ('invoices', 'trg_fin_direct'), ('student_credit', 'trg_fin_direct'),   -- F2.9: to'g'ridan-to'g'ri yozuv detektori / qulfi
               ('credit_ledger', 'trg_fin_direct'), ('expenses', 'trg_fin_direct'),
               ('fin_exp_class', 'trg_fin_class_guard'), ('fin_exp_class_sign', 'trg_fin_class_guard'),   -- F2.3: tasnif jurnali va imzolar — faqat qo'shiladi
               ('payments', 'trg_fin_server_ts'), ('expenses', 'trg_fin_server_ts'), ('salary_payments', 'trg_fin_server_ts'),
               ('staff_advances', 'trg_fin_server_ts'), ('refunds', 'trg_fin_server_ts'),
               ('app.fin_clock', 'trg_fin_clock_guard')) w(jadval, trigger)   -- qa-5: test soati faqat sinov bazasida (fin-prereq.sql)
  left join pg_trigger t on t.tgname = w.trigger and not t.tgisinternal
                        and t.tgrelid = to_regclass(case when w.jadval like '%.%' then w.jadval else 'public.' || quote_ident(w.jadval) end)
 where t.oid is null or t.tgenabled = 'D'
 order by 2, 3;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c8 \gset

\qecho '== 9) Noyoblik indekslari: yo''q yoki yaroqsiz (bitta ochiq kun, hujjat raqami, takror yuborish kaliti, surat versiyasi, bitta kutilayotgan smena topshirish)'
select '!!' as belgi, w.indeks, case when i.indexrelid is null then 'yo''q' else 'yaroqsiz (INVALID) — qayta quring' end as holat
  from (values ('cash_days_one_open'), ('cash_days_desk_day_key'), ('cash_docs_number'), ('cash_docs_client_ref'), ('fin_snapshots_day_ver'),
               ('cash_handovers_one_pending'), ('fin_exp_docs_client_ref'),
               ('cash_doc_fixes_one_pending'), ('cash_doc_fixes_number'), ('cash_doc_fixes_client_ref'),
               ('cash_doc_verify_token_key'), ('fin_certs_no_key'), ('fin_certs_token_key'), ('fin_certs_active_uq'), ('fin_cal_marks_uq'), ('fin_fiscal_marks_pay_uq'), ('fin_fiscal_marks_no_uq'), ('fin_ko4_signs_uq'), ('fin_esf_active_uq'), ('fin_esf_no_uq')) w(indeks)   -- F6.4: tashkilot va oy bo'yicha bitta amaldagi ESF, raqam takrorlanmaydi   -- F6.2: kun nusxasi va rol bo'yicha bitta imzo   -- F6.1: to'lovga bitta belgi, kanalda chek raqami takrorlanmaydi   -- F5.6: band va davr bo'yicha bitta belgi   -- F5.4: ma'lumotnoma raqami va QR kaliti takrorlanmaydi, bir davrga bitta amaldagi hujjat   -- F2.12: patta tekshiruv kaliti takrorlanmaydi   -- F2.13: hujjatda bitta kutilayotgan so'rov, «ҚТ-» raqami, so'rov kaliti   -- state-6: kassada bittadan ortiq kutilayotgan smena topshirish yo'q; F2.1: xarajat oynasi kaliti
  left join pg_index i on i.indexrelid = to_regclass('public.' || quote_ident(w.indeks))
 where i.indexrelid is null or not i.indisvalid or not i.indisunique
 order by 2;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c9 \gset

\qecho '== 10) Bir xil nomli (overload) moliya funksiyalari — sahifa qaysi birini chaqirishini ajrata olmaydi'
select '!!' as belgi, n.nspname || '.' || p.proname as funksiya, count(*) as nusxa
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname in ('app', 'public') and p.proname ~ :'fn_re'
 group by 2 having count(*) > 1 order by 2;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c10 \gset

\qecho '== 11) Kassa kunlari zanjiri: kun boshi = oldingi kun oxiri (qayta ishga tushirishda — + farq dalolatnomasi); birinchi kun boshi = boshlang''ich qoldiq = uning dalolatnomasi; kassada bittadan ortiq ochiq kun yo''q'
-- qayta ishga tushirish (ishga-tushirish §9; ui-5): oldingi kun bilan shu kun orasidagi «Д-» farq dalolatnomasi (OP-23, Dt 5010 Kt 0000 yoki teskari)
with d as (select d.id, d.desk, d.day, d.status, d.opening,
                  lag(d.closing) over w as prev_closing, lag(d.day) over w as prev_day, row_number() over w as rn
             from public.cash_days d window w as (partition by d.desk order by d.day)),
     d2 as (select d.*, coalesce((select sum(case when l.debit = '5010' then l.amount else -l.amount end)
                                    from public.cash_docs c join public.cash_doc_lines l on l."docId" = c.id and l.cash
                                   where c.desk = d.desk and c.op = 'nc_opening' and c.status = 'posted' and c."sourceSnapshot" ->> 'kind' = 'restart'
                                     and c."businessDay" > d.prev_day and c."businessDay" <= d.day), 0) as restart_adj
              from d)
select '!!' as belgi, x.kassa, x.kun, x.muammo, x.farq
  from (select d.desk as kassa, d.day as kun, 'kun boshi oldingi kun (' || to_char(d.prev_day, 'DD.MM.YYYY') || ') oxiriga teng emas'
               || case when d.restart_adj <> 0 then ' (qayta ishga tushirish farqi bilan)' else '' end as muammo,
               d.opening - d.prev_closing - d.restart_adj as farq
          from d2 d where d.rn > 1 and d.opening is distinct from d.prev_closing + d.restart_adj
        union all
        select d.desk, d.day, 'birinchi kun boshi kassaning boshlang''ich qoldig''iga teng emas', d.opening - k."openingAmount"
          from d join public.cash_desks k on k.id = d.desk where d.rn = 1 and d.opening is distinct from k."openingAmount"
        union all
        select d.desk, min(d.day), 'kassada ' || count(*) || ' ta ochiq kun', null from d where d.status = 'open' group by d.desk having count(*) > 1
        union all
        select k.id, k."startDay", 'boshlang''ich qoldiq dalolatnomasi yo''q, o''tkazilmagan yoki summasi boshlang''ich qoldiqqa teng emas',
               (select c.amount from public.cash_docs c where c.id = k."openingDocId") - k."openingAmount"
          from public.cash_desks k
         where coalesce(k."openingAmount", 0) > 0
           and not exists (select 1 from public.cash_docs c where c.id = k."openingDocId" and c.desk = k.id and c.op = 'nc_opening'
                                                               and c.status = 'posted' and c.amount = k."openingAmount")
        union all
        select c.desk, min(c."businessDay"), 'kassada ' || count(*) || ' ta o''tkazilgan boshlang''ich qoldiq dalolatnomasi', null
          from public.cash_docs c where c.op = 'nc_opening' and c.status = 'posted' and coalesce(c."sourceSnapshot" ->> 'kind', '') <> 'restart'
         group by c.desk having count(*) > 1) x
 order by 2, 3;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c11 \gset

\qecho '== 12) Yopilgan kun jamlari hujjatlardan qayta hisoblanganda mos kelmaydi (kirim, chiqim, hujjatlar soni)'
select '!!' as belgi, d.desk as kassa, d.day as kun, x.muammo, x.farq
  from public.cash_days d
 cross join lateral (select coalesce(sum(c.amount) filter (where c.status = 'posted' and c.form = 'KO1'), 0) as r,
                            coalesce(sum(c.amount) filter (where c.status = 'posted' and c.form = 'KO2'), 0) as p, count(*) as n
                       from public.cash_docs c where c."dayId" = d.id and c.status in ('posted', 'void')) s
 cross join lateral (values ('kirim jami kirim orderlari yig''indisiga teng emas', d.receipts - s.r),
                            ('chiqim jami chiqim orderlari yig''indisiga teng emas', d.payouts - s.p),
                            ('hujjatlar soni mos emas', (d."docCount" - s.n)::numeric),
                            ('kun oxiri = kun boshi + kirim − chiqim emas', d.closing - (d.opening + s.r - s.p))) x(muammo, farq)
 where d.status <> 'open' and x.farq is distinct from 0
 order by 2, 3, 4;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c12 \gset

\qecho '== 13) Yopilgan kun mazmuni izi (xesh) mos emas — kun yopilgandan keyin hujjatlari o''zgargan'
select '!!' as belgi, d.desk as kassa, d.day as kun, d.status as holat
  from public.cash_days d
 where d.status <> 'open' and d.hash is distinct from app.kassa_day_hash(d.id)
 order by 2, 3;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c13 \gset

\qecho '== 14) Raqamlash: bo''shliq yoki takror (hisoblagich = hujjatlar soni = eng katta raqam bo''lishi kerak)'
with s as (select c.desk, c.series, c.year, count(*) as cnt, max(c.no) as mx
             from public.cash_docs c where c.no is not null group by 1, 2, 3),
     k as (select k.desk, k.series, k.year, k."lastNo" as last_no from public.doc_counters k where k.series in ('KO1', 'KO2', 'ACT', 'OFS', 'ADV'))
select '!!' as belgi, coalesce(s.desk, k.desk) as kassa, coalesce(s.series, k.series) as turkum, coalesce(s.year, k.year) as yil,
       coalesce(k.last_no, 0) as hisoblagich, coalesce(s.cnt, 0) as hujjatlar, coalesce(s.mx, 0) as eng_katta_raqam
  from s full join k on k.desk = s.desk and k.series = s.series and k.year = s.year
 where coalesce(k.last_no, 0) <> coalesce(s.cnt, 0) or coalesce(k.last_no, 0) <> coalesce(s.mx, 0)
 order by 2, 3, 4;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c14 \gset

\qecho '== 15) Kassa kitobi (KO-4) varaqlari: raqamlar yil ichida uzluksiz emas yoki varaqlar soni hujjatlar soniga mos emas'
with d as (select d.desk, d.day, d."sheetFrom" as sf, d."sheetTo" as st, d."docCount" as n, d."sheetRows" as rows,
                  lag(d."sheetTo") over (partition by d.desk, extract(year from d.day) order by d.day) as prev_to
             from public.cash_days d where d.status <> 'open')
select '!!' as belgi, x.kassa, x.kun, x.muammo
  from (select d.desk as kassa, d.day as kun, 'birinchi varaq ' || coalesce(d.sf::text, '—') || ', kutilgan ' || (coalesce(d.prev_to, 0) + 1) as muammo
          from d where d.sf is distinct from coalesce(d.prev_to, 0) + 1
        union all
        select d.desk, d.day, 'varaqlar ' || coalesce((d.st - d.sf + 1)::text, '—') || ' ta, hujjatlar ' || coalesce(d.n::text, '—') || ' ta (varaqda ' || coalesce(d.rows::text, '—') || ' qator)'
          from d where (d.st - d.sf + 1) is distinct from greatest(1, ceil(d.n::numeric / nullif(d.rows, 0))::int)) x
 order by 2, 3;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c15 \gset

\qecho '== 16) O''tkazilgan hujjat qatorlari: qatorsiz hujjat; order summasi naqd (5010) qatorlar jamiga teng emas; dalolatnomada naqd qator (boshlang''ich qoldiq dalolatnomasidan tashqari)'
select '!!' as belgi, c.desk as kassa, c.form as shakl, c.year as yil, c.no as raqam, c.id as hujjat, x.muammo
  from public.cash_docs c
 cross join lateral (select count(*) as n, coalesce(sum(l.amount) filter (where l.debit = '5010'), 0) as dt,
                            coalesce(sum(l.amount) filter (where l.credit = '5010'), 0) as kt,
                            coalesce(sum(l.amount) filter (where l.debit <> '5010' and l.credit <> '5010' and l.analytics ->> 'kind' is distinct from 'credit_applied'), 0) as nc
                       from public.cash_doc_lines l where l."docId" = c.id) s
 cross join lateral (select case when s.n = 0 then 'qatorlari yo''q'
                                 when c.form = 'KO1' and (s.dt <> c.amount or s.kt <> 0) then 'kirim orderi: Dt 5010 qatorlar jami summaga teng emas'
                                 when c.form = 'KO2' and (s.kt <> c.amount or s.dt <> 0) then 'chiqim orderi: Kt 5010 qatorlar jami summaga teng emas'
                                 when c.op = 'nc_opening' and coalesce(c."sourceSnapshot" ->> 'kind', '') = 'restart'   -- qayta ishga tushirish farqi: ikkala tomon ham mumkin
                                      and (s.nc <> 0 or not ((s.dt = c.amount and s.kt = 0) or (s.kt = c.amount and s.dt = 0)))
                                   then 'qayta ishga tushirish dalolatnomasi: kassa (5010) qatori summaga teng emas'
                                 when c.op = 'nc_opening' and coalesce(c."sourceSnapshot" ->> 'kind', '') <> 'restart' and (s.dt <> c.amount or s.kt <> 0 or s.nc <> 0)
                                   then 'boshlang''ich qoldiq dalolatnomasi: Dt 5010 qatorlar jami summaga teng emas'
                                 when c.form = 'ACT' and c.op <> 'nc_opening' and (s.dt <> 0 or s.kt <> 0) then 'dalolatnomada naqd (5010) qator bor'
                                 when c.form = 'ACT' and c.op <> 'nc_opening' and s.nc <> c.amount then 'dalolatnoma: qatorlar jami summaga teng emas' end as muammo) x
 where c.status in ('posted', 'void') and x.muammo is not null
 order by 2, 3, 4, 5;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c16 \gset

\qecho '== 17) Hujjat va kassa kuni: hujjat boshqa kun yoki boshqa kassa kuniga bog''langan; raqam yili ish kuni yiliga teng emas'
select '!!' as belgi, c.desk as kassa, c.form as shakl, c.year as yil, c.no as raqam, c.id as hujjat, x.muammo
  from public.cash_docs c left join public.cash_days d on d.id = c."dayId"
 cross join lateral (select case when c."dayId" is not null and d.id is null then 'kassa kuni topilmadi'
                                 when d.id is not null and d.desk <> c.desk then 'boshqa kassaning kuniga bog''langan'
                                 when d.id is not null and c."businessDay" is distinct from d.day then 'ish kuni kassa kuniga teng emas'
                                 when c.no is not null and c.year is distinct from extract(year from c."businessDay")::int then 'raqam yili ish kuni yiliga teng emas'
                                 when c.form in ('KO1', 'KO2') and c.no is not null and c."dayId" is null then 'order kassa kuniga bog''lanmagan' end as muammo) x
 where x.muammo is not null
 order by 2, 3, 4, 5;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c17 \gset

\qecho '== 18) O''quv to''lovi taqsimoti: taqsimot jami hujjat summasiga teng emas (naqd o''quv to''lovi va o''zaro hisob)'
select '!!' as belgi, c.form as shakl, c.year as yil, c.no as raqam, c.id as hujjat,
       coalesce((select sum(a."fromCash") from public.payment_allocations a where a."docId" = c.id), 0) - c.amount as farq
  from public.cash_docs c
 where c.op in ('in_tuition', 'nc_offset') and c.status in ('posted', 'void')
   and coalesce((select sum(a."fromCash") from public.payment_allocations a where a."docId" = c.id), 0) <> c.amount
 order by 2, 3, 4;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c18 \gset

\qecho '== 19) Bog''lanishlar: yozuv yo''q kassa hujjatiga yoki SINOV kassasi hujjatiga bog''langan (sinov hujjatlari haqiqiy hisobga kirmasligi kerak)'
select '!!' as belgi, x.jadval, x.id as yozuv, x.doc as hujjat, case when c.id is null then 'kassa hujjati topilmadi' else 'SINOV kassasi hujjati' end as muammo
  from (select 'payments' as jadval, p.id, p."cashDocId" as doc from public.payments p where p."cashDocId" is not null
        union all select 'expenses', e.id, e."cashDocId" from public.expenses e where e."cashDocId" is not null
        union all select 'salary_payments', s.id, s."cashDocId" from public.salary_payments s where s."cashDocId" is not null
        union all select 'staff_advances', a.id, a."cashDocId" from public.staff_advances a where a."cashDocId" is not null
        union all select 'refunds', r.id, r."cashDocId" from public.refunds r where r."cashDocId" is not null) x
  left join public.cash_docs c on c.id = x.doc
  left join public.cash_desks k on k.id = c.desk
 where c.id is null or k."isTest"
 order by 2, 3;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c19 \gset

\qecho '== 20) Moslik (kassa ishlagan barcha kunlar: birinchi ishga tushgan kundan bugungacha, to''xtatilgan davrlarsiz — g4v-4): pul yozuvlari va kassa hujjatlari bir-biriga mos kelmaydi — P1 o''quv to''lovi, P4 xarajat, P5 maosh / avans / o''zaro hisob / xodim qaytargan pul, P8 qaytarish'
select '!!' as belgi, x.tekshiruv, x.soni
  from (select app.kassa_reconcile(null, null) as j) r
 cross join lateral (values ('P1: kirim orderisiz naqd o''quv to''lovi', (r.j #>> '{p1,pay}')::int),
                            ('P1: to''lov yozuvisiz kirim orderi', (r.j #>> '{p1,doc}')::int),
                            ('P4: chiqim orderisiz naqd xarajat', (r.j #>> '{p4,row}')::int),
                            ('P4: «Buxgalteriya»ga ko''chmagan xarajat orderi', (r.j #>> '{p4,doc}')::int),
                            ('P5: chiqim orderisiz naqd maosh / avans', (r.j #>> '{p5,row}')::int),
                            ('P5: yozuvsiz maosh / avans orderi', (r.j #>> '{p5,doc}')::int),
                            ('P5: o''zaro hisob (dalolatnoma, maosh, o''quv to''lovi) mos emas', (r.j #>> '{p5,ofs}')::int),
                            ('P5: xodim qaytargan pul (kirim orderi) va manfiy avans / maosh yozuvi mos emas', (r.j #>> '{p5,ret}')::int),
                            ('P8: chiqim orderisiz naqd qaytarish', (r.j #>> '{p8,row}')::int),
                            ('P8: yozuvsiz qaytarish orderi', (r.j #>> '{p8,doc}')::int)) x(tekshiruv, soni)
 where coalesce((r.j ->> 'live')::boolean, false) and coalesce(x.soni, 0) > 0;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c20 \gset

\qecho '== 21) Davr suratlari: saqlangan mazmun xeshi mos emas (surat o''zgargan)'
select '!!' as belgi, s.id as surat, s."asOfDay" as sana, s.version as versiya
  from public.fin_snapshots s
 where s.hash is distinct from encode(sha256(convert_to(s.payload::text, 'UTF8')), 'hex')
 order by 3, 4;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c21 \gset

\qecho '== 22) Sozlamalar ziddiyati: davr qulfi bugungi yoki kelajakdagi kunda; ishga tushirish sanasi bor, lekin asosiy kassada boshlang''ich qoldiq yo''q'
select '!!' as belgi, x.muammo
  from public.fin_org o
 cross join lateral (values (case when o."lockedThrough" >= app.fin_today() then 'davr qulfi (' || to_char(o."lockedThrough", 'DD.MM.YYYY') || ') bugundan oldin emas' end),
                            (case when o."kassaGoLive" is not null and o."kassaGoLive" <= app.fin_today()
                                       and not exists (select 1 from public.cash_desks k where k.id = 'main' and k."startDay" is not null and k."openingAmount" is not null)
                                  then 'kassa ishga tushirilgan (' || to_char(o."kassaGoLive", 'DD.MM.YYYY') || '), lekin asosiy kassaning boshlang''ich qoldig''i kiritilmagan' end)) x(muammo)
 where o.id = 'main' and x.muammo is not null;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c22 \gset

-- <barmoq-izlari> Shu reliz toza zanjiridan olingan himoya mantig'i izlari (23-band). Qo'lda tahrirlanmaydi — qayta yozish:
--   bash migration/kassa-fingerprints.sh   (lokal PostgreSQL'da vaqtinchalik bazaga --dev zanjirni quradi va shu blokni almashtiradi)
\set fp_rel 76
\set fp_pg 16
select $fp$
constraint|cash_counts.cash_counts_counted_check|4771070363f33300
constraint|cash_counts.cash_counts_dayId_fkey|3ddb3cb9109705b7
constraint|cash_counts.cash_counts_desk_fkey|50ecb89a0ca8bcf3
constraint|cash_counts.cash_counts_kind_check|47143847aea1c855
constraint|cash_counts.cash_counts_paperCount_check|2f14ff1b48e44260
constraint|cash_counts.cash_counts_paperSum_check|921b98dd5d579c4b
constraint|cash_counts.cash_counts_pendingSum_check|0e7987b8a7cdecf0
constraint|cash_counts.cash_counts_pkey|73a6946c22c2793d
constraint|cash_day_events.cash_day_events_dayId_fkey|3ddb3cb9109705b7
constraint|cash_day_events.cash_day_events_kind_check|1569694d9d91391c
constraint|cash_day_events.cash_day_events_pkey|73a6946c22c2793d
constraint|cash_days.cash_days_closed_by|ddb57fc70ac1cbcb
constraint|cash_days.cash_days_closing_check|72fcdbcbd5ddfef0
constraint|cash_days.cash_days_counted|ca0333dc625cd7d7
constraint|cash_days.cash_days_counted_check|f1fcb0047d14ea2e
constraint|cash_days.cash_days_desk_day_key|2af19de801c39007
constraint|cash_days.cash_days_desk_fkey|50ecb89a0ca8bcf3
constraint|cash_days.cash_days_i4|0f564e7fae6de8ce
constraint|cash_days.cash_days_open_null|3ec5ae97ee5af5cf
constraint|cash_days.cash_days_opening_check|d47e7760c6eb3f4d
constraint|cash_days.cash_days_paper|96212016563e3242
constraint|cash_days.cash_days_paperCount_check|2f14ff1b48e44260
constraint|cash_days.cash_days_paperSum_check|921b98dd5d579c4b
constraint|cash_days.cash_days_payouts_check|19565aa8ebbd422f
constraint|cash_days.cash_days_pendingCount_check|b48bac6edc866ead
constraint|cash_days.cash_days_pendingSum_check|0e7987b8a7cdecf0
constraint|cash_days.cash_days_pkey|73a6946c22c2793d
constraint|cash_days.cash_days_receipts_check|a3e194eff74e3a21
constraint|cash_days.cash_days_status_check|fea58f265e8546df
constraint|cash_days.cash_days_verified_by|ed788cdff202db19
constraint|cash_days.cash_days_verifier_ne_closer|da99e530f29cde6f
constraint|cash_desks.cash_desks_openingAmount_check|05ec31e1159f65f2
constraint|cash_desks.cash_desks_pkey|73a6946c22c2793d
constraint|cash_desks.cash_desks_restartAmount_check|0fed0c495d438fa5
constraint|cash_doc_files.cash_doc_files_docId_fkey|63d9d9c2ffe62e9d
constraint|cash_doc_files.cash_doc_files_name_check|fe8f6339fdf4b6be
constraint|cash_doc_files.cash_doc_files_path_check|5603bbbc345ebc18
constraint|cash_doc_files.cash_doc_files_pkey|a969b9a384043b40
constraint|cash_doc_fixes.cash_doc_fixes_cancel|3ab42fd6134c5c0a
constraint|cash_doc_fixes.cash_doc_fixes_client_ref|e73e5ca00536824b
constraint|cash_doc_fixes.cash_doc_fixes_decided|5ee3f67328bc304a
constraint|cash_doc_fixes.cash_doc_fixes_desk_fkey|50ecb89a0ca8bcf3
constraint|cash_doc_fixes.cash_doc_fixes_docId_fkey|973ac815366d1f18
constraint|cash_doc_fixes.cash_doc_fixes_no|1b02c7718294eed1
constraint|cash_doc_fixes.cash_doc_fixes_no_check|46cd7d1a6da8335f
constraint|cash_doc_fixes.cash_doc_fixes_not_self|b52a51af80d3673f
constraint|cash_doc_fixes.cash_doc_fixes_pkey|73a6946c22c2793d
constraint|cash_doc_fixes.cash_doc_fixes_reason_check|867271a4e9a34731
constraint|cash_doc_fixes.cash_doc_fixes_reject_note|55d6d70aff2b7bbf
constraint|cash_doc_fixes.cash_doc_fixes_status_check|16b90d231255dddd
constraint|cash_doc_lines.cash_doc_lines_amount_check|5c245c77d04b5dc5
constraint|cash_doc_lines.cash_doc_lines_articleId_fkey|ae3b69226c59598a
constraint|cash_doc_lines.cash_doc_lines_cash|38f280838a7c66cd
constraint|cash_doc_lines.cash_doc_lines_credit_fkey|90cfb9e634f23241
constraint|cash_doc_lines.cash_doc_lines_debit_fkey|446da048a3a2f061
constraint|cash_doc_lines.cash_doc_lines_docId_fkey|973ac815366d1f18
constraint|cash_doc_lines.cash_doc_lines_docId_lineNo_key|f3dfae2d14fa4e4c
constraint|cash_doc_lines.cash_doc_lines_lineNo_check|2238577477cbec88
constraint|cash_doc_lines.cash_doc_lines_pkey|73a6946c22c2793d
constraint|cash_doc_lines.cash_doc_lines_sides|61b8e29837d9d538
constraint|cash_doc_verify.cash_doc_verify_docId_fkey|f4824a323282ff83
constraint|cash_doc_verify.cash_doc_verify_pkey|9526bfaca832e986
constraint|cash_doc_verify.cash_doc_verify_token_check|6dc0cc980d1827ee
constraint|cash_doc_verify.cash_doc_verify_token_key|24d3455b43a1bbcf
constraint|cash_docs.cash_docs_amount_check|5c245c77d04b5dc5
constraint|cash_docs.cash_docs_approver_ne_requester|c26b449eb6df5cd2
constraint|cash_docs.cash_docs_client_ref|e73e5ca00536824b
constraint|cash_docs.cash_docs_dayId_fkey|3ddb3cb9109705b7
constraint|cash_docs.cash_docs_decision_check|f38126f87a034eb7
constraint|cash_docs.cash_docs_desk_fkey|50ecb89a0ca8bcf3
constraint|cash_docs.cash_docs_fiscal|2ab3402af2e9ef93
constraint|cash_docs.cash_docs_form_check|504da4428060202f
constraint|cash_docs.cash_docs_no_check|46cd7d1a6da8335f
constraint|cash_docs.cash_docs_no_status|76bf42f2b82c80a0
constraint|cash_docs.cash_docs_op_fkey|7154f4639527430a
constraint|cash_docs.cash_docs_partyType_check|cc99bef5929bf854
constraint|cash_docs.cash_docs_pkey|73a6946c22c2793d
constraint|cash_docs.cash_docs_posted_fields|2307e55d5144f025
constraint|cash_docs.cash_docs_status_check|8c603bd516d2763a
constraint|cash_handovers.cash_handovers_counted_check|4771070363f33300
constraint|cash_handovers.cash_handovers_dayId_fkey|3ddb3cb9109705b7
constraint|cash_handovers.cash_handovers_desk_fkey|50ecb89a0ca8bcf3
constraint|cash_handovers.cash_handovers_pendingSum_check|0e7987b8a7cdecf0
constraint|cash_handovers.cash_handovers_pkey|73a6946c22c2793d
constraint|cash_handovers.cash_handovers_status_check|eeaa414740953501
constraint|cash_prints.cash_prints_dayId_fkey|3ddb3cb9109705b7
constraint|cash_prints.cash_prints_docId_fkey|63d9d9c2ffe62e9d
constraint|cash_prints.cash_prints_kind_check|4d6cf8c76c4661f8
constraint|cash_prints.cash_prints_mode_check|46f4abb3b7cf66c2
constraint|cash_prints.cash_prints_pkey|73a6946c22c2793d
constraint|cash_prints.cash_prints_target|58c02eccfe119f30
constraint|doc_counters.doc_counters_lastNo_check|6505ec655161ab65
constraint|doc_counters.doc_counters_pkey|e0cee437038e1bd9
constraint|fin_articles.fin_articles_kind_check|84c631da99fdce28
constraint|fin_articles.fin_articles_pkey|73a6946c22c2793d
constraint|fin_bank_accounts.fin_bank_accounts_account_check|2f8afcfe9c5f1112
constraint|fin_bank_accounts.fin_bank_accounts_account_uq|1aa033af4acc6278
constraint|fin_bank_accounts.fin_bank_accounts_bankName_check|5e29f8bfa5b177f7
constraint|fin_bank_accounts.fin_bank_accounts_holder_check|240cf04fba187dc1
constraint|fin_bank_accounts.fin_bank_accounts_holder_chk|92cebe2c72aa7c35
constraint|fin_bank_accounts.fin_bank_accounts_kind_check|978ed859618851a3
constraint|fin_bank_accounts.fin_bank_accounts_mfo_check|9fe58b4c728ced82
constraint|fin_bank_accounts.fin_bank_accounts_name_check|25613ea2c0608875
constraint|fin_bank_accounts.fin_bank_accounts_openingBalance_check|6d28d21aaaee502c
constraint|fin_bank_accounts.fin_bank_accounts_pkey|73a6946c22c2793d
constraint|fin_bank_accounts.fin_bank_accounts_startDate_check|48bea4eecc086fee
constraint|fin_bank_imports.fin_bank_imports_accountId_fkey|443ba5e9804d2b89
constraint|fin_bank_imports.fin_bank_imports_balanceCheck_check|21fb892bc50bc6f5
constraint|fin_bank_imports.fin_bank_imports_chainCheck_check|5a8c44013052902b
constraint|fin_bank_imports.fin_bank_imports_counts|fc7a36f44ad6d402
constraint|fin_bank_imports.fin_bank_imports_fileHash_check|b4985d098c2ad3ae
constraint|fin_bank_imports.fin_bank_imports_fileName_check|fb8f7de5741ccf93
constraint|fin_bank_imports.fin_bank_imports_linesDup_check|914a1762ad264d41
constraint|fin_bank_imports.fin_bank_imports_linesEarly_check|693b49774c961272
constraint|fin_bank_imports.fin_bank_imports_linesNew_check|36492166c18f762c
constraint|fin_bank_imports.fin_bank_imports_linesTotal_check|82d9246a632034d3
constraint|fin_bank_imports.fin_bank_imports_mismatch_note|ebaa2921d633b4eb
constraint|fin_bank_imports.fin_bank_imports_note_check|0b347fc672e317d9
constraint|fin_bank_imports.fin_bank_imports_period|31a8cc18f20b510d
constraint|fin_bank_imports.fin_bank_imports_pkey|73a6946c22c2793d
constraint|fin_bank_imports.fin_bank_imports_undoReason_check|5733a2799cc9fd58
constraint|fin_bank_imports.fin_bank_imports_undo_chk|a8143587af47c61f
constraint|fin_bank_lines.fin_bank_lines_accountId_fkey|443ba5e9804d2b89
constraint|fin_bank_lines.fin_bank_lines_amount_check|5c245c77d04b5dc5
constraint|fin_bank_lines.fin_bank_lines_articleId_fkey|ae3b69226c59598a
constraint|fin_bank_lines.fin_bank_lines_classSrc_check|0caf398d1638e3c0
constraint|fin_bank_lines.fin_bank_lines_class_chk|66d8e170f9e849a3
constraint|fin_bank_lines.fin_bank_lines_counterpartyId_fkey|2b3d0b86aa6c334d
constraint|fin_bank_lines.fin_bank_lines_day_check|9e7b5605e20734dd
constraint|fin_bank_lines.fin_bank_lines_dir_check|ce7c55447f05fe24
constraint|fin_bank_lines.fin_bank_lines_docNo_check|89ba5fbc053363db
constraint|fin_bank_lines.fin_bank_lines_hash_check|3d2934f538f130c4
constraint|fin_bank_lines.fin_bank_lines_hash_uq|425938813e1a2e5d
constraint|fin_bank_lines.fin_bank_lines_importId_fkey|5662bc0c4f58d7ca
constraint|fin_bank_lines.fin_bank_lines_linkSrc_check|a410cdb16c8265f8
constraint|fin_bank_lines.fin_bank_lines_manualRef_check|31ec3f79984b6dba
constraint|fin_bank_lines.fin_bank_lines_note_check|0b347fc672e317d9
constraint|fin_bank_lines.fin_bank_lines_partyAccount_check|723387fd568f653c
constraint|fin_bank_lines.fin_bank_lines_partyMfo_check|1d37ab0c65075a51
constraint|fin_bank_lines.fin_bank_lines_partyName_check|5f78c71623315b94
constraint|fin_bank_lines.fin_bank_lines_partyStir_check|47276a42586bdcf0
constraint|fin_bank_lines.fin_bank_lines_pkey|73a6946c22c2793d
constraint|fin_bank_lines.fin_bank_lines_purpose_check|9bd8e7e3847ded12
constraint|fin_bank_lines.fin_bank_lines_ruleId_fkey|9a4b84e001680eab
constraint|fin_bank_lines.fin_bank_lines_state_check|7318eaf5be5c7884
constraint|fin_bank_rules.fin_bank_rules_articleId_fkey|ae3b69226c59598a
constraint|fin_bank_rules.fin_bank_rules_cond|b0b0f51d9db81ec1
constraint|fin_bank_rules.fin_bank_rules_counterpartyId_fkey|2b3d0b86aa6c334d
constraint|fin_bank_rules.fin_bank_rules_dir_check|18351a5393693d26
constraint|fin_bank_rules.fin_bank_rules_name_check|25613ea2c0608875
constraint|fin_bank_rules.fin_bank_rules_partyAccount_check|723387fd568f653c
constraint|fin_bank_rules.fin_bank_rules_partyStir_check|47276a42586bdcf0
constraint|fin_bank_rules.fin_bank_rules_pkey|73a6946c22c2793d
constraint|fin_bank_rules.fin_bank_rules_priority_check|2152cd99aa50cd4b
constraint|fin_bank_rules.fin_bank_rules_setCounterpartyId_fkey|9728ae5ffd638d64
constraint|fin_bank_rules.fin_bank_rules_words_check|ecc13eb77f8db9c1
constraint|fin_cal_marks.fin_cal_marks_code_check|3f232463e78315a3
constraint|fin_cal_marks.fin_cal_marks_id_check|e3d1d171fe8aff35
constraint|fin_cal_marks.fin_cal_marks_note_check|3c5fb4697c637f85
constraint|fin_cal_marks.fin_cal_marks_period_check|29e53f7ae06ce9ee
constraint|fin_cal_marks.fin_cal_marks_pkey|73a6946c22c2793d
constraint|fin_cal_marks.fin_cal_marks_skip_chk|955f1ba2c8e4fa66
constraint|fin_cal_marks.fin_cal_marks_status_check|8202c94f900d24c8
constraint|fin_cal_marks.fin_cal_marks_uq|f3202a4a380c10e7
constraint|fin_category_map.fin_category_map_pkey|a82e749a863c72f7
constraint|fin_certs.fin_certs_fp_check|8e5632a2e9d864f9
constraint|fin_certs.fin_certs_id_check|bc491ec31a884ff6
constraint|fin_certs.fin_certs_kind_check|a022b1ee3527fe4f
constraint|fin_certs.fin_certs_no_key|b84f3364c199899b
constraint|fin_certs.fin_certs_period_chk|8d4b768ee42fa67b
constraint|fin_certs.fin_certs_pkey|73a6946c22c2793d
constraint|fin_certs.fin_certs_prints_check|9187940b89d7a83c
constraint|fin_certs.fin_certs_replacedBy_fkey|657d268cc5d4530d
constraint|fin_certs.fin_certs_seq_check|e52a6ccaf297e3e4
constraint|fin_certs.fin_certs_seq_uq|30292857c0b0f2d6
constraint|fin_certs.fin_certs_state_chk|6b5623c71a92f6fd
constraint|fin_certs.fin_certs_status_check|ed40e3d0cdd0d011
constraint|fin_certs.fin_certs_token_check|6dc0cc980d1827ee
constraint|fin_certs.fin_certs_token_key|24d3455b43a1bbcf
constraint|fin_certs.fin_certs_year_check|2e813115574c4cec
constraint|fin_ch_closes.fin_ch_closes_channel_fkey|7ed2cdb45ef86e68
constraint|fin_ch_closes.fin_ch_closes_month_check|2521cee92acc8dc4
constraint|fin_ch_closes.fin_ch_closes_note|592e90049f97f108
constraint|fin_ch_closes.fin_ch_closes_note_check|0b347fc672e317d9
constraint|fin_ch_closes.fin_ch_closes_pkey|73a6946c22c2793d
constraint|fin_ch_closes.fin_ch_closes_reopen|cade684b5999715d
constraint|fin_ch_closes.fin_ch_closes_reopenReason_check|526e9105e0403404
constraint|fin_ch_closes.fin_ch_closes_sum|739533bff99e151e
constraint|fin_ch_settlements.fin_ch_settlements_channel_fkey|7ed2cdb45ef86e68
constraint|fin_ch_settlements.fin_ch_settlements_feeMode_check|be93411c3ff34c46
constraint|fin_ch_settlements.fin_ch_settlements_fee_check|25aa625ffd41f359
constraint|fin_ch_settlements.fin_ch_settlements_gross_check|110fd9dc39db5d20
constraint|fin_ch_settlements.fin_ch_settlements_lineId_fkey|3bcf7b77b72dbcc8
constraint|fin_ch_settlements.fin_ch_settlements_line_uq|691a65be91a5141c
constraint|fin_ch_settlements.fin_ch_settlements_mode|0baf8d0c5594dd95
constraint|fin_ch_settlements.fin_ch_settlements_net_check|1390d11eb9c5bfe0
constraint|fin_ch_settlements.fin_ch_settlements_note|0a513c93ecfad1ad
constraint|fin_ch_settlements.fin_ch_settlements_note_check|0b347fc672e317d9
constraint|fin_ch_settlements.fin_ch_settlements_period|275451413e7e7133
constraint|fin_ch_settlements.fin_ch_settlements_pkey|73a6946c22c2793d
constraint|fin_ch_settlements.fin_ch_settlements_src_check|e1cb97ac46478449
constraint|fin_ch_settlements.fin_ch_settlements_sum|6174cc04bec3ffeb
constraint|fin_channels.fin_channels_id_check|6db04d81fb7681e7
constraint|fin_channels.fin_channels_lagDays_check|85e82003e48478b5
constraint|fin_channels.fin_channels_name_check|7ef3e7979903ecc1
constraint|fin_channels.fin_channels_openingBalance_check|7ce5addbea436842
constraint|fin_channels.fin_channels_partyAccount_check|723387fd568f653c
constraint|fin_channels.fin_channels_partyStir_check|47276a42586bdcf0
constraint|fin_channels.fin_channels_pkey|73a6946c22c2793d
constraint|fin_channels.fin_channels_rateTol_check|caee4c11dd2e09ea
constraint|fin_channels.fin_channels_rates_check|5801070e6e5493bd
constraint|fin_channels.fin_channels_startMonth_check|29fc64e3a4e77cd9
constraint|fin_channels.fin_channels_words_check|ecc13eb77f8db9c1
constraint|fin_counterparties.fin_counterparties_bank_chk|9bbc124502c3fc7c
constraint|fin_counterparties.fin_counterparties_contract_chk|b1232bf0ebb42ea7
constraint|fin_counterparties.fin_counterparties_kind_check|67ff4b945f0c7bc2
constraint|fin_counterparties.fin_counterparties_name_check|2f2154323b181dfb
constraint|fin_counterparties.fin_counterparties_pkey|73a6946c22c2793d
constraint|fin_direct_log.fin_direct_log_grp_check|1f545a0862553396
constraint|fin_direct_log.fin_direct_log_op_check|1f5b7f3ee19962e8
constraint|fin_direct_log.fin_direct_log_pkey|73a6946c22c2793d
constraint|fin_direct_log.fin_direct_log_via_check|d5758a643301361d
constraint|fin_esf.fin_esf_amount_check|d0010a42da8a5749
constraint|fin_esf.fin_esf_cancelReason_check|9f0e357de0b267d1
constraint|fin_esf.fin_esf_cancel_chk|d651f7dfc7fe7b1e
constraint|fin_esf.fin_esf_counterpartyId_fkey|2b3d0b86aa6c334d
constraint|fin_esf.fin_esf_esfNo_check|7930ece801219c8f
constraint|fin_esf.fin_esf_fp_check|38eb18001c5a9dba
constraint|fin_esf.fin_esf_id_check|bf66f78f8e22ce31
constraint|fin_esf.fin_esf_issued_chk|839cfc1bd468b305
constraint|fin_esf.fin_esf_items_check|e7ddb1b45cd585a5
constraint|fin_esf.fin_esf_month_check|7341850a7c70dbf7
constraint|fin_esf.fin_esf_pkey|73a6946c22c2793d
constraint|fin_esf.fin_esf_requestNote_check|6cb5097ed6e8a8f9
constraint|fin_esf.fin_esf_status_check|3f9d9c3578759b78
constraint|fin_exp_class.fin_exp_class_month_check|7341850a7c70dbf7
constraint|fin_exp_class.fin_exp_class_newArticle_fkey|86ca48539d3126a2
constraint|fin_exp_class.fin_exp_class_pkey|73a6946c22c2793d
constraint|fin_exp_class_sign.fin_exp_class_sign_month_check|7341850a7c70dbf7
constraint|fin_exp_class_sign.fin_exp_class_sign_pkey|73a6946c22c2793d
constraint|fin_exp_docs.fin_exp_docs_counterpartyId_fkey|2b3d0b86aa6c334d
constraint|fin_exp_docs.fin_exp_docs_form|6a1a2de1c712a3af
constraint|fin_exp_docs.fin_exp_docs_legacy|b962049f522a784d
constraint|fin_exp_docs.fin_exp_docs_method_check|1d31805cfdedea04
constraint|fin_exp_docs.fin_exp_docs_origin_check|82d856ceeb8e1cc1
constraint|fin_exp_docs.fin_exp_docs_pkey|73a6946c22c2793d
constraint|fin_exp_docs.fin_exp_docs_status_check|bd4278fd9da6e20e
constraint|fin_exp_docs.fin_exp_docs_void|8b6d8c855dcd833d
constraint|fin_fiscal_cfg.fin_fiscal_cfg_channel_check|f42558a059f4cc14
constraint|fin_fiscal_cfg.fin_fiscal_cfg_mode_check|bcecd644779dc45b
constraint|fin_fiscal_cfg.fin_fiscal_cfg_note_check|3c5fb4697c637f85
constraint|fin_fiscal_cfg.fin_fiscal_cfg_pkey|2b184550e38cde06
constraint|fin_fiscal_marks.fin_fiscal_marks_channel_check|a7cb73a19c0bcabf
constraint|fin_fiscal_marks.fin_fiscal_marks_id_check|9b40dff690ba46f2
constraint|fin_fiscal_marks.fin_fiscal_marks_kind_check|3fe754e1709391d8
constraint|fin_fiscal_marks.fin_fiscal_marks_kind_chk|1e726fc845a807d9
constraint|fin_fiscal_marks.fin_fiscal_marks_pay_uq|5ea02d7f3a30a854
constraint|fin_fiscal_marks.fin_fiscal_marks_pkey|73a6946c22c2793d
constraint|fin_fiscal_marks.fin_fiscal_marks_reason_check|303b96978add4217
constraint|fin_fiscal_marks.fin_fiscal_marks_receiptNo_check|9586bc756784be9f
constraint|fin_ko4_cfg.fin_ko4_cfg_id_check|ca1492af615f9835
constraint|fin_ko4_cfg.fin_ko4_cfg_mode_check|fb4af073a8e74ec9
constraint|fin_ko4_cfg.fin_ko4_cfg_note_check|3c5fb4697c637f85
constraint|fin_ko4_cfg.fin_ko4_cfg_pkey|73a6946c22c2793d
constraint|fin_ko4_signs.fin_ko4_signs_certName_check|8c5d803bef0726ec
constraint|fin_ko4_signs.fin_ko4_signs_certSerial_check|c061448b3f741204
constraint|fin_ko4_signs.fin_ko4_signs_certTin_check|b132ff1fb043c8c5
constraint|fin_ko4_signs.fin_ko4_signs_dayHash_check|e9c168328bba6e31
constraint|fin_ko4_signs.fin_ko4_signs_dayId_fkey|3ddb3cb9109705b7
constraint|fin_ko4_signs.fin_ko4_signs_eri_chk|0937c67285038fa9
constraint|fin_ko4_signs.fin_ko4_signs_id_check|6cda025f68190e98
constraint|fin_ko4_signs.fin_ko4_signs_method_check|bfcf7aa5c29e4e99
constraint|fin_ko4_signs.fin_ko4_signs_pkcs7_check|8f8e8f9182bd1836
constraint|fin_ko4_signs.fin_ko4_signs_pkey|73a6946c22c2793d
constraint|fin_ko4_signs.fin_ko4_signs_role_check|2774549b9433d6d9
constraint|fin_ko4_signs.fin_ko4_signs_uq|1b484dc2baa491e5
constraint|fin_ko4_signs.fin_ko4_signs_version_check|29cdcd1119871816
constraint|fin_op_rules.fin_op_rules_articleMode_check|b6abcb85b9d426fe
constraint|fin_op_rules.fin_op_rules_form_check|504da4428060202f
constraint|fin_op_rules.fin_op_rules_pkey|db736d573cf8eaad
constraint|fin_org.fin_org_cashLimit_check|291880eb5fc3c7ec
constraint|fin_org.fin_org_l1_check|b582362f859514c4
constraint|fin_org.fin_org_pkey|73a6946c22c2793d
constraint|fin_org.fin_org_printLang_check|1f0b8892d48ee077
constraint|fin_org.fin_org_t1_check|2f9480911611771f
constraint|fin_ptax_reports.fin_ptax_reports_inps_check|0bbb95179613696e
constraint|fin_ptax_reports.fin_ptax_reports_inps_chk|69f13ac11c19f4ea
constraint|fin_ptax_reports.fin_ptax_reports_month_check|7341850a7c70dbf7
constraint|fin_ptax_reports.fin_ptax_reports_note_check|3c5fb4697c637f85
constraint|fin_ptax_reports.fin_ptax_reports_pit_check|9712afa335643b7e
constraint|fin_ptax_reports.fin_ptax_reports_pkey|185dba5c42c6f0db
constraint|fin_ptax_reports.fin_ptax_reports_social_check|7ab02b2cbf7ada10
constraint|fin_rc_days.fin_rc_days_channel_check|e33b33f3e0986304
constraint|fin_rc_days.fin_rc_days_id_check|09d056abd63d14da
constraint|fin_rc_days.fin_rc_days_id_chk|82e55e5116a55aa7
constraint|fin_rc_days.fin_rc_days_note_check|3988f89338da32b1
constraint|fin_rc_days.fin_rc_days_pkey|73a6946c22c2793d
constraint|fin_rc_imports.fin_rc_imports_channel_check|e33b33f3e0986304
constraint|fin_rc_imports.fin_rc_imports_counts|72fe748cd80ea92f
constraint|fin_rc_imports.fin_rc_imports_fileHash_check|c047f8572c6256cc
constraint|fin_rc_imports.fin_rc_imports_fileName_check|fb8f7de5741ccf93
constraint|fin_rc_imports.fin_rc_imports_hash_uq|ec15efb7fde743e9
constraint|fin_rc_imports.fin_rc_imports_period|f0555cf84cc51783
constraint|fin_rc_imports.fin_rc_imports_periodFrom_check|9b3ab4949aed456a
constraint|fin_rc_imports.fin_rc_imports_pkey|73a6946c22c2793d
constraint|fin_rc_imports.fin_rc_imports_rowsChanged_check|64cee81e7168b048
constraint|fin_rc_imports.fin_rc_imports_rowsNew_check|fcb98180a8625054
constraint|fin_rc_imports.fin_rc_imports_rowsSame_check|e7911390a44b2e5e
constraint|fin_rc_imports.fin_rc_imports_rowsTotal_check|26090b633771aae4
constraint|fin_rc_rows.fin_rc_rows_amount_check|5c245c77d04b5dc5
constraint|fin_rc_rows.fin_rc_rows_channel_check|e33b33f3e0986304
constraint|fin_rc_rows.fin_rc_rows_day_check|00567ddfe4619f00
constraint|fin_rc_rows.fin_rc_rows_importId_fkey|daf4ae7f7e45c5a2
constraint|fin_rc_rows.fin_rc_rows_pkey|73a6946c22c2793d
constraint|fin_rc_rows.fin_rc_rows_state_check|f7f988d280e4eec0
constraint|fin_rc_rows.fin_rc_rows_transId_check|a25210a68d23fbc7
constraint|fin_rc_rows.fin_rc_rows_trans_uq|6f9574c7534a299a
constraint|fin_regime.fin_regime_b_chk|1bbf8ecfacf99b4b
constraint|fin_regime.fin_regime_consentBy_check|f26b062f782616bf
constraint|fin_regime.fin_regime_consentDoc_check|317373ecee0be92b
constraint|fin_regime.fin_regime_consentNote_check|ee300d45fc4bcef4
constraint|fin_regime.fin_regime_consent_chk|908ffb2406ce0fd5
constraint|fin_regime.fin_regime_id_check|ca1492af615f9835
constraint|fin_regime.fin_regime_modeNote_check|4882545051bcc591
constraint|fin_regime.fin_regime_mode_check|d1061276fe3349c9
constraint|fin_regime.fin_regime_pkey|73a6946c22c2793d
constraint|fin_signatories.fin_signatories_list_check|d6d8693d8f653fed
constraint|fin_signatories.fin_signatories_pkey|73a6946c22c2793d
constraint|fin_snapshots.fin_snapshots_pkey|73a6946c22c2793d
constraint|fin_snapshots.fin_snapshots_version_check|ec4db17c2a692af6
constraint|gl_accounts.gl_accounts_kind_check|5bff40152473b561
constraint|gl_accounts.gl_accounts_pkey|2e0bf1d368ef45d1
constraint|gl_entries.gl_entries_amount_check|ff178c330c02d937
constraint|gl_entries.gl_entries_basis_check|c96b2aa12dc688d9
constraint|gl_entries.gl_entries_kind_check|36fbc422cd1753ee
constraint|gl_entries.gl_entries_no_check|eb4ad0ce475b3203
constraint|gl_entries.gl_entries_no_uq|fbe90a0cd055a879
constraint|gl_entries.gl_entries_period_chk|d2dd2a622579ed0b
constraint|gl_entries.gl_entries_period_fkey|077f20dfd090bd09
constraint|gl_entries.gl_entries_pkey|73a6946c22c2793d
constraint|gl_entries.gl_entries_rev_chk|2c5abcd705abeca2
constraint|gl_entries.gl_entries_rev_uq|e228054d6456ecce
constraint|gl_entries.gl_entries_reversalOf_fkey|a0adb31aa5a5b55e
constraint|gl_entries.gl_entries_sourceId_check|c6ae3842571e49c6
constraint|gl_entries.gl_entries_sourceKind_check|eb5026a2627b8b34
constraint|gl_entries.gl_entries_sourceType_check|b7d033ffd4dc5ac8
constraint|gl_entries.gl_entries_sourceVer_check|dadb245ed6a7c68c
constraint|gl_entries.gl_entries_src_chk|4c064182672ed706
constraint|gl_entries.gl_entries_year_check|d8f4af57f9b62926
constraint|gl_entries.gl_entries_year_chk|74c3804e0da1a4a3
constraint|gl_entries.trg_fin_gl_balance|193cf140544386ac
constraint|gl_lines.gl_lines_account_fkey|f0c2024252d23d4c
constraint|gl_lines.gl_lines_analytics_check|94c6b87b9ce21f5c
constraint|gl_lines.gl_lines_articleId_fkey|ae3b69226c59598a
constraint|gl_lines.gl_lines_credit_check|302f1aa24919095e
constraint|gl_lines.gl_lines_debit_check|288d1694dc7b5662
constraint|gl_lines.gl_lines_entryId_fkey|824e739706770941
constraint|gl_lines.gl_lines_lineNo_check|571bb439980335bb
constraint|gl_lines.gl_lines_no_uq|1d245ffe029a03f6
constraint|gl_lines.gl_lines_note_check|3c5fb4697c637f85
constraint|gl_lines.gl_lines_pkey|73a6946c22c2793d
constraint|gl_lines.gl_lines_side_chk|5c75c0ab066303b5
constraint|gl_month_closes.gl_month_closes_confirms_check|1221bbace6c3fd58
constraint|gl_month_closes.gl_month_closes_id_check|74559f91c008ed90
constraint|gl_month_closes.gl_month_closes_lastResult_check|47cc4c6aea159c50
constraint|gl_month_closes.gl_month_closes_pkey|73a6946c22c2793d
constraint|gl_month_closes.gl_month_closes_rev_check|a6a67a23a855b8ae
constraint|gl_opening_lines.gl_opening_lines_account_fkey|f0c2024252d23d4c
constraint|gl_opening_lines.gl_opening_lines_analytics_check|94c6b87b9ce21f5c
constraint|gl_opening_lines.gl_opening_lines_articleId_fkey|ae3b69226c59598a
constraint|gl_opening_lines.gl_opening_lines_credit_check|5d092690384c6575
constraint|gl_opening_lines.gl_opening_lines_debit_check|ad0d513e246deb02
constraint|gl_opening_lines.gl_opening_lines_lineNo_check|d5594f92cc18e0ae
constraint|gl_opening_lines.gl_opening_lines_no_uq|5a1b52c4d449ead9
constraint|gl_opening_lines.gl_opening_lines_note_check|3c5fb4697c637f85
constraint|gl_opening_lines.gl_opening_lines_openingId_fkey|15091573f2efca69
constraint|gl_opening_lines.gl_opening_lines_origin_check|670cc68a275ea491
constraint|gl_opening_lines.gl_opening_lines_pkey|73a6946c22c2793d
constraint|gl_opening_lines.gl_opening_lines_ref_check|e736f1cbd11a9c22
constraint|gl_opening_lines.gl_opening_lines_side_chk|5c75c0ab066303b5
constraint|gl_openings.gl_openings_appr_chk|0480dfa3db5e03a8
constraint|gl_openings.gl_openings_controls_check|583287a85c553ad2
constraint|gl_openings.gl_openings_entries_check|fa4b064647adb409
constraint|gl_openings.gl_openings_id_check|bce27c5c2566a845
constraint|gl_openings.gl_openings_note_check|0b347fc672e317d9
constraint|gl_openings.gl_openings_pkey|73a6946c22c2793d
constraint|gl_openings.gl_openings_problems_check|9c4feafe4419cb85
constraint|gl_openings.gl_openings_snapshotId_fkey|d8077b2b9da20138
constraint|gl_openings.gl_openings_status_check|63fb3d7db0a37c35
constraint|gl_openings.gl_openings_voidReason_check|b18bfb675162305a
constraint|gl_openings.gl_openings_void_chk|829c964274418c3e
constraint|gl_periods.gl_periods_id_check|74559f91c008ed90
constraint|gl_periods.gl_periods_lock_chk|9c5aa8c1b6564601
constraint|gl_periods.gl_periods_note_check|3c5fb4697c637f85
constraint|gl_periods.gl_periods_pkey|73a6946c22c2793d
constraint|gl_periods.gl_periods_status_check|19b693899857f345
constraint|gl_sync_problems.gl_sync_problems_key_check|6cf9e35deff3b282
constraint|gl_sync_problems.gl_sync_problems_kind_check|0b459a51e1f68c2e
constraint|gl_sync_problems.gl_sync_problems_level_check|e4b648dc583a090f
constraint|gl_sync_problems.gl_sync_problems_message_check|5adcef4283c32794
constraint|gl_sync_problems.gl_sync_problems_pkey|90dc841a8ed3bb79
constraint|gl_sync_runs.gl_sync_runs_pkey|73a6946c22c2793d
constraint|gl_sync_runs.gl_sync_runs_trigger_check|3554dd26f26f4284
constraint|gl_target_uses.gl_target_uses_amount_check|8ffc21262e423168
constraint|gl_target_uses.gl_target_uses_docRef_check|b7d0ef0ac3a14d6b
constraint|gl_target_uses.gl_target_uses_id_check|515f5635359cc5ed
constraint|gl_target_uses.gl_target_uses_pkey|73a6946c22c2793d
constraint|gl_target_uses.gl_target_uses_purpose_check|d1b412888217d3de
constraint|gl_target_uses.gl_target_uses_reqId_check|799cfd1f3300e04f
constraint|gl_target_uses.gl_target_uses_reqId_key|7e3475d351f87498
constraint|gl_target_uses.gl_target_uses_status_check|bd4278fd9da6e20e
constraint|gl_target_uses.gl_target_uses_void_chk|8dd978734c0e4adc
constraint|payment_allocations.payment_allocations_docId_fkey|63d9d9c2ffe62e9d
constraint|payment_allocations.payment_allocations_fromCash_check|3015930b18e695dd
constraint|payment_allocations.payment_allocations_fromCredit_check|f5ed755876e7f5f5
constraint|payment_allocations.payment_allocations_pkey|73a6946c22c2793d
func|app.fin_acc_manual(p_acc text, p_from date, p_to date)|faa0aede9870c6ff
func|app.fin_alloc_snap(p_sid text, p_amount numeric, p_provider text, p_pay_id text)|6abb3ef2de3a8ac9
func|app.fin_alloc_write(p_pay_id text, p_amount numeric, p_provider text, p_snap jsonb, p_target text)|4bb1d0d4cc8bdbe7
func|app.fin_bank_art_fits(p_kind text, p_dir text)|2cc67b686c4bf0b7
func|app.fin_bank_autorun(p_acc text, p_import text, p_line text)|e5609f93019ccfc6
func|app.fin_bank_exp_follow(p_old text, p_new text)|97b6636d2abe62cf
func|app.fin_bank_key(p_day date, p_dir text, p_amount numeric, p_doc text, p_pacc text, p_pstir text, p_purpose text)|c1bb078955f79b0b
func|app.fin_bank_line_json(p_id text)|0795c3986ae4b722
func|app.fin_bank_link_article(p_src text, p_id text)|1fa70b3612495775
func|app.fin_bank_manual(p_from date, p_to date)|6be8ffecf0594260
func|app.fin_bank_norm(p text)|d3cf307e4348de78
func|app.fin_bank_suggest(p_dir text, p_purpose text, p_party text, p_stir text, p_acc text, p_cp text, p_skip text)|8a9a5dbc02656cad
func|app.fin_bank_tok(p text)|fd7e399195c119ad
func|app.fin_bank_words_hit(p_words text, p_text text)|b1eff0de5975a4f7
func|app.fin_bank_words_tok(p_words text)|2de8a0c7035fb182
func|app.fin_cal_calc(p_soon integer)|a08bf56cef0f96c0
func|app.fin_cal_due(p_code text, p_period text)|4144e71436a2f8a0
func|app.fin_cal_guard()|743ebdc352d04db0
func|app.fin_cal_items()|6739192cbf85f8da
func|app.fin_cal_last_wd(p_first date)|369972b506e25bee
func|app.fin_cal_nth_wd(p_first date, p_n integer)|1adc180a7a1ada71
func|app.fin_cal_periods(p_freq text, p_until date)|9be5c802b7512887
func|app.fin_cal_range(p_period text)|153d2f63bf57e9fa
func|app.fin_cal_rights()|69cb7ef8179685d0
func|app.fin_card_art_ok(p_art text, p_dir text)|84001d955f4136e6
func|app.fin_card_days()|4bcbf3c10c2711df
func|app.fin_card_line_guard()|5bd382cf691325a3
func|app.fin_card_manual(p_from date, p_to date)|a0f646bc6ff11c35
func|app.fin_card_open(p_acc text)|8daa84c6d13aa58c
func|app.fin_cert_build(p jsonb)|98177f0f5b4a9732
func|app.fin_cert_employer(p_cp text, p_from date, p_to date)|d45c7d3da3ce42a1
func|app.fin_cert_guard()|1b0ffdaee48745e5
func|app.fin_cert_json(p_id text)|a7ef65ca6a5e86b5
func|app.fin_cert_org()|3cb5fbeaeb0c08cc
func|app.fin_cert_org_of(p_pid text)|14c5b7cf08641189
func|app.fin_cert_parent(p_sid text, p_from date, p_to date, p_payer text)|e5d47e26962b2bdc
func|app.fin_cert_period(p jsonb)|5ab73f7610a0e351
func|app.fin_cert_rights()|4d33d029b97c8378
func|app.fin_cert_student(p_sid text)|2ece89bd85f98307
func|app.fin_ch_closed(p_ch text, p_month date)|bce335211bf3ac13
func|app.fin_ch_detect(p_article text, p_purpose text, p_party text, p_stir text, p_acc text)|d44ccf165056781d
func|app.fin_ch_guess(p_line text)|520104a80f7813c6
func|app.fin_ch_line_guard()|036d55f6e72df993
func|app.fin_ch_line_ok(p_dir text, p_article text)|bd0a91aadaecc941
func|app.fin_ch_month(p_ch text, p_month date)|d155e0b321b2445c
func|app.fin_ch_month_of(p_day date)|2fa405da81b2205f
func|app.fin_ch_moves(p_from date, p_to date)|80260ab03b793b55
func|app.fin_ch_rate_ok(p_ch text, p_mode text, p_rate numeric)|7d1827ab3fda1de7
func|app.fin_ch_rates(p text)|ff0fe8c4d518573a
func|app.fin_ch_set_json(p_id text)|8ef8c696d0b4c2c5
func|app.fin_class_article_ok(p_art fin_articles)|7cbb951549bef342
func|app.fin_class_guard()|3b442eba93111d4a
func|app.fin_class_in(p_kind text, p_doc text, p_cash text, p_month text, p_date text)|f29b516e6fb4ebb3
func|app.fin_class_months()|6ea4da1c7c483874
func|app.fin_class_ok(p_id text, p_article text)|634d2b60b4afda80
func|app.fin_class_stats(p_months text[])|58d7225209ef67fe
func|app.fin_clock_allowed()|7894de1623f34f3e
func|app.fin_clock_guard()|197376d472b3cc8d
func|app.fin_cp_day(p text)|f846cb8c5b6588a1
func|app.fin_cp_digits(p text)|81a19281a29f5b15
func|app.fin_cp_name_key(p text)|17870b53c1cef09a
func|app.fin_cp_stir_check(p_new text, p_old text)|7a852ea31f01c762
func|app.fin_credit_moves(p_sid text, p_at timestamp with time zone, p_amount numeric)|5ff2a8542e581686
func|app.fin_direct_detect()|405703267a5b779a
func|app.fin_direct_note(p_grp text, p_tbl text, p_op text, p_id text, p_via text, p_cols text[])|59155b37719f0ae4
func|app.fin_esf_cfg()|033f3cd7590bd2f1
func|app.fin_esf_fields(p_cp text, p_m text, p_names boolean)|62a08401bcbb96df
func|app.fin_esf_fp(p_cp text, p_m text)|bef3d56cc3c48d7d
func|app.fin_esf_guard()|fdc1e0c8463b73af
func|app.fin_esf_month(p_m text)|25e2b6ac71adb240
func|app.fin_esf_rights()|6d07a1e2eff1a64c
func|app.fin_exp_article_ok(p_art fin_articles, p_method text)|e705ed02d1d2fb24
func|app.fin_exp_class_sign_core(p_month text)|d4c861a7fc568327
func|app.fin_exp_classify_core(p_items jsonb)|417ce75ad1591b58
func|app.fin_exp_doc_guard()|f76701a69398c8b9
func|app.fin_exp_docno_key(p text)|da011e7bbbf73f1d
func|app.fin_exp_guard()|1ea59ebd7304a98d
func|app.fin_exp_json(p_id text)|56a8de67b1cbea99
func|app.fin_exp_kind()|622946ed5cbffea0
func|app.fin_exp_legacy_check(p_row expenses)|349289c20c56f31b
func|app.fin_exp_legacy_void(p_row expenses, p_uid text, p_reason text, p_by text)|1bb2a8c86fa4bb26
func|app.fin_exp_who(p_uid text)|cb59e888121a1814
func|app.fin_fiscal_calc(p_from date)|099b39f21c6af16e
func|app.fin_fiscal_guard()|faddac29aaa39a70
func|app.fin_fiscal_month(p_month text)|c2a26efa8f7dfdd5
func|app.fin_fiscal_rights(p_what text)|f447e8a2b2d12f4b
func|app.fin_gl_an(p jsonb)|151f79f0009ae915
func|app.fin_gl_append_only()|14fbb3240370d710
func|app.fin_gl_art_acc(p_art text)|2f01633f59b35285
func|app.fin_gl_backpost()|e9aa9f466251edc0
func|app.fin_gl_balance_trg()|bcc51b2381110b52
func|app.fin_gl_cf_calc(p_from date, p_to date)|ba1f118ddf013aeb
func|app.fin_gl_cf_code(p_cf text, p_counter text[])|70e0eb4806e006ad
func|app.fin_gl_check(p_entry text)|dd640ce24099b5f6
func|app.fin_gl_close_diff(p_m text, p_apply boolean, p_uid text)|1e4191020c7ad3d6
func|app.fin_gl_close_guard()|f726b449ad9cf5df
func|app.fin_gl_close_mc1(p_m text)|e6e8d626fae3b293
func|app.fin_gl_close_month(p_m text)|6e2059214ef6390b
func|app.fin_gl_close_pair(p_kind text, p_ord text, p_dacc text, p_dart text, p_dan jsonb, p_cacc text, p_cart text, p_can jsonb, p_amt numeric)|0e598fa840af0b3e
func|app.fin_gl_close_pstat(p_m text)|e0faee5417e8aa22
func|app.fin_gl_close_ready(p_m text)|43c614d72cf7a720
func|app.fin_gl_close_rights()|ec6bfc9292eda0cb
func|app.fin_gl_close_steps()|4c12e7475b2c260b
func|app.fin_gl_close_sync_pending(p_to date)|b39c6900230f477e
func|app.fin_gl_close_tbal(p_to date)|b0ebebe50ef99823
func|app.fin_gl_close_turn(p_re text, p_from date, p_to date, p_bal boolean)|0b96eeb908bc0c28
func|app.fin_gl_close_want(p_m text)|63f7f0a15e751229
func|app.fin_gl_close_xfer(p_kind text, p_re text, p_to text, p_keep_an boolean)|e1393aa1d0713596
func|app.fin_gl_ctl_calc(p_m text)|c458abb104168030
func|app.fin_gl_ctl_mc1(p_m text)|c280eb4029eb7b8c
func|app.fin_gl_day_open(p_day date)|0844aac27e57974f
func|app.fin_gl_doc_an(p_doc cash_docs, p_line cash_doc_lines, p_account text)|06cc45d4b63d4650
func|app.fin_gl_doc_in(p_doc cash_docs)|3abd3e0d60fc48dc
func|app.fin_gl_doc_label(p_doc cash_docs)|a2440f0cdf5e0366
func|app.fin_gl_doc_post(p_doc_id text)|a32c84e4b9b128f1
func|app.fin_gl_doc_trg()|7a5f677634c78687
func|app.fin_gl_doc_void(p_doc_id text, p_day date)|3946a4fbaf7e0113
func|app.fin_gl_entry_norm(p_entry text)|508b92cf24eb5d15
func|app.fin_gl_entry_pairs(p_ids text[])|0ba37c1d716709db
func|app.fin_gl_exp_pairs(p_f date, p_t date)|11d143f76e5a5070
func|app.fin_gl_f1_line(p_acc text)|cbfdcf79e5beeb22
func|app.fin_gl_f1_vals(p_y0 date, p_to date, p_start boolean)|028c05c0e64db830
func|app.fin_gl_f2_270(p_from date, p_to date)|42d6d497c1db1141
func|app.fin_gl_f2_income(p_line text)|5d799b8aa5fd1125
func|app.fin_gl_f2_line(p_acc text)|dd5c282a27ddfc48
func|app.fin_gl_f2_vals(p_from date, p_to date)|b9e57a159cdcae15
func|app.fin_gl_f4_def()|41992b738bb631aa
func|app.fin_gl_f4_fill(p_vals jsonb)|35dee0330bfffbe3
func|app.fin_gl_fix_post(p_fix_id text)|9e24cb79f80fc582
func|app.fin_gl_fix_trg()|823a4026aa1b3ead
func|app.fin_gl_form_def(p_form integer)|93ca76b16aa76dc5
func|app.fin_gl_form_fill(p_form integer, p_vals jsonb)|bfe6a6dcbb17cad8
func|app.fin_gl_insert(p_kind text, p_day date, p_basis text, p_lines jsonb, p_src jsonb, p_rev text, p_uid text)|4bac9cc93991034a
func|app.fin_gl_is_cash(p_acc text)|0ec939c70cae7f5d
func|app.fin_gl_ln(p_acc text, p_dt numeric, p_kt numeric, p_art text, p_an jsonb)|108072fd79d79b7b
func|app.fin_gl_man_banned(p_acc text)|fced975b1787c6de
func|app.fin_gl_man_day(p jsonb)|3fc4254fdd30c94d
func|app.fin_gl_man_line_check(p_i integer, p_acc text, p_an jsonb)|d0bb37cba93a59f7
func|app.fin_gl_man_reason(p jsonb)|5b2f6addeb03c369
func|app.fin_gl_man_req(p jsonb)|7d50a288b5441517
func|app.fin_gl_man_skey(p_an jsonb)|385afeb5dbca3cfa
func|app.fin_gl_man_slice(p_acc text, p_art text, p_an jsonb, p_without text[], p_day date)|037284da05fee996
func|app.fin_gl_man_templates()|51f412894edd49c5
func|app.fin_gl_needs_article(p_acc text)|d86a20e77a267996
func|app.fin_gl_norm(p_lines jsonb)|99d11db6b779b893
func|app.fin_gl_open_acc_lines(p_id text)|f533f9e6e33f7b8b
func|app.fin_gl_open_add(p_acc text, p_amt numeric, p_art text, p_an jsonb, p_origin text, p_ref text, p_note text)|4796dc538e7f4822
func|app.fin_gl_open_calc(p_start date, p_snap text)|4a2eb6c8e482d1ee
func|app.fin_gl_open_check(p_id text)|6836e43140a51696
func|app.fin_gl_open_current(p_start date)|c780b8e3b9050460
func|app.fin_gl_open_fp_calc()|133cce689096a6e9
func|app.fin_gl_open_fp_stored(p_id text)|c83f54c1ff458d8e
func|app.fin_gl_open_guard()|944b906085623c42
func|app.fin_gl_open_prob(p_level text, p_kind text, p_ref text, p_amt numeric, p_msg text)|6a86c0d25d7f9463
func|app.fin_gl_open_rights()|ec6bfc9292eda0cb
func|app.fin_gl_open_snap(p_start date)|b33b373c9cda9cf8
func|app.fin_gl_open_stale(p_start date, p_snap text)|d18c3e6c05d4e77e
func|app.fin_gl_open_store(p_id text, p_acc jsonb)|3d401cf16c23cb60
func|app.fin_gl_pay_amt(p_gross numeric, p_ded numeric, p_sub numeric)|0ff07e62ba95b709
func|app.fin_gl_pay_cfg()|0fa141dd901ad8fc
func|app.fin_gl_pay_lines(p_pid text, p_sid text, p_inv text, p_amount numeric, p_unmatched boolean, p_credit boolean, p_stype text, p_srcid text, p_day date)|ed6531713ad4d4ca
func|app.fin_gl_pay_ref(p_type text, p_ref text)|583c510efda49622
func|app.fin_gl_pay_rows(p_m text)|14ac568826b15ade
func|app.fin_gl_pay_tax_on(p_m text)|538ad86c490611cf
func|app.fin_gl_payroll_want(p_start date, p_today date)|5e08ae2d9234819b
func|app.fin_gl_period_guard()|f4e38ae1f21b3b9e
func|app.fin_gl_post(p jsonb, p_uid text)|60f5f36de58d34e8
func|app.fin_gl_prob(p_kind text, p_level text, p_stype text, p_sid text, p_day date, p_amount numeric, p_msg text)|8260c5cd6ec2f1ed
func|app.fin_gl_reader()|fcc05bf0a014ded0
func|app.fin_gl_recon_calc(p_to date)|0d8d794c4a4f04ab
func|app.fin_gl_recon_mc1(p_m text)|d4e2e110e4c3d075
func|app.fin_gl_rep_account(p_code text, p_need boolean)|79eec71ace9dc172
func|app.fin_gl_rep_an(p_an jsonb, p_dir boolean)|1eaaf25b6b997bbb
func|app.fin_gl_rep_basis(p_e gl_entries, p_dir boolean)|915992007ed7ce41
func|app.fin_gl_rep_limit(p jsonb, OUT lim integer, OUT off integer)|aafcb015db6abeef
func|app.fin_gl_rep_names(p_an jsonb)|d99a7e9272cd243a
func|app.fin_gl_rep_period(p jsonb, OUT f date, OUT t date)|6852c4a8c1d83ae8
func|app.fin_gl_rep_rights()|fa3081d2464d7c78
func|app.fin_gl_reverse(p_entry text, p_day date, p_reason text, p_uid text, p_src jsonb)|184ac638fd1f22e1
func|app.fin_gl_start()|ccdf26405f5176a4
func|app.fin_gl_swap(p_lines jsonb)|42bb581bbe66e5ef
func|app.fin_gl_sync(p_trigger text, p_uid text, p_dry boolean)|64e006f9b2fa61c0
func|app.fin_gl_sync_apply(p_uid text)|51295c1039cbd65b
func|app.fin_gl_sync_night()|27573ade89dc48a2
func|app.fin_gl_sync_want()|ec4e91b4071d964e
func|app.fin_gl_target_bal(p_to date)|6a4e875b0209fecd
func|app.fin_gl_target_check(p_to date)|b8d0e37d5c3685a5
func|app.fin_gl_target_guard()|b04e3806823e3ceb
func|app.fin_gl_target_used(p_to date)|c9ad7d79f1020ba1
func|app.fin_guard_brief()|fca7bc2ede70104e
func|app.fin_guard_check()|a7484bcb2f8185f2
func|app.fin_guard_on()|ef224a130ffc4032
func|app.fin_guard_since()|f0500ffd740555d1
func|app.fin_ko4_day(p_day_id text)|a6cf8117175ffc5c
func|app.fin_ko4_eri_days()|40c0cf4c5b92fb73
func|app.fin_ko4_guard()|c01156bd69433196
func|app.fin_ko4_mode()|fff148ad46d45982
func|app.fin_ko4_payload(p_day_id text)|acb0a42807db5931
func|app.fin_list2()|ab97be7d87bc6225
func|app.fin_lock_check(p_day date, p_what text)|af22cffb251779f2
func|app.fin_lock_credit()|eaebccae37cd41b9
func|app.fin_lock_hit(p_day date)|d7476176cd02b586
func|app.fin_lock_invoices()|b67b32e96ab052c7
func|app.fin_lock_pay_ready(p_through date, p_prev date, p_note text)|5874e314d36a9e5d
func|app.fin_lock_payments()|060431a1a7a0040a
func|app.fin_lock_payroll()|144e0cda2abfd125
func|app.fin_lock_ready(p_through date)|6190bd5e0a67239c
func|app.fin_lock_receipt(p_day date)|5218ffb28599649f
func|app.fin_lock_refunds()|0e6b9a922873511e
func|app.fin_lock_rows()|ad57178b2be317b2
func|app.fin_lock_unmatched_ok(p_through date, p_prev date, p_note text, p_ack jsonb)|58d959e92f099fe8
func|app.fin_now()|af9b775fb20c9237
func|app.fin_old_pay_range()|d9050d24a7f40b70
func|app.fin_pos_article(p_type text, p_position text)|00e2fbd7e33b404a
func|app.fin_ptax_calc(p_m text)|cb17c91314145fc3
func|app.fin_ptax_guard()|5a399f1c1d540426
func|app.fin_ptax_month(p_m text)|fa3819a7b4f2b26d
func|app.fin_ptax_rows(p_m text)|5114d0c385ba10df
func|app.fin_rc_channel(p text)|90bfe948c06af8e2
func|app.fin_rc_covered(p_ch text, p_day date)|232db4353eba7ed9
func|app.fin_rc_days(p_ch text, p_from date, p_to date)|248a2e837c2b50cd
func|app.fin_rc_items(p_ch text, p_from date, p_to date, p_wide boolean)|6792c60f33ec59ab
func|app.fin_rc_rights()|a7535ec5fa92257f
func|app.fin_reattr_used(p_start date, p_to timestamp with time zone, p_sid text)|beede1d7c314282d
func|app.fin_receipts(p_from date, p_to date)|ad977795848e9fee
func|app.fin_regime_check()|f80c86c2fb6e1351
func|app.fin_regime_clean()|4c2d282b751502a6
func|app.fin_regime_guard()|a1cf514911913caa
func|app.fin_server_ts()|a9cddfc6cf65d785
func|app.fin_snapshot_data(p_as_of date)|db6f6555c0c8f3bb
func|app.fin_text_day(p text)|6443cb4dbb6a384e
func|app.fin_today()|096719722f3d421d
func|app.kassa_acc_due(p_party text, p_desk text)|37d06484046ef54f
func|app.kassa_acc_fifo(p_party text)|38777a4e9e239ace
func|app.kassa_acc_late(p_party text)|59535875c989bef5
func|app.kassa_acc_open(p_party text, p_desk text)|de1e0ea3c9be4ff3
func|app.kassa_acc_overdue(p_desk text, p_asof date)|742864bdd787bd19
func|app.kassa_acc_part(p_doc text, p_op text, p_amount numeric)|a0ebbe93ed4b5de7
func|app.kassa_accountables(p_desk text, p_asof date)|4376f7f52e122a34
func|app.kassa_act_post(p_doc_id text, p_uid text, p_day date)|433520fe45b83c4c
func|app.kassa_adv_approve(p_id text, p_uid text)|6904ea420bfb208f
func|app.kassa_adv_article(a fin_articles)|0b16c7bdfbc9660a
func|app.kassa_adv_block()|26b0b16e01f737e3
func|app.kassa_adv_days()|c7dd37050b41fe41
func|app.kassa_advance_check(p_month text)|eec913db5b30ccfd
func|app.kassa_amount(p_val jsonb, p_what text)|4013fd8e6c38a4a1
func|app.kassa_amount0(p_val jsonb, p_what text)|38a7b4b28b048712
func|app.kassa_append_only()|e78400a0126c0b26
func|app.kassa_blanks(p jsonb)|4580eb54ebf06b1b
func|app.kassa_bool(p jsonb, p_key text)|ec2651748a219629
func|app.kassa_cash_guard()|f9235340990d2906
func|app.kassa_cash_rows(p_from date, p_to date, p_created_from timestamp with time zone, p_created_to timestamp with time zone, p_skip tstzrange[])|3a9be9d7181b10d8
func|app.kassa_commission(p jsonb)|810d98851fdc01f0
func|app.kassa_count_apply(p_desk text, p_day_id text, p_day date, p_kind text, p_counted numeric, p_pending numeric, p_refs jsonb, p_paper jsonb, p_denoms jsonb, p_commission jsonb, p_note text, p_uid text, p_holder text, p_by text, p_to_uid text, p_handover text, p_mol boolean, p_blanks jsonb, OUT o_expected numeric, OUT o_diff numeric, OUT o_doc_id text, OUT o_count_id text)|a48b9d07474b8776
func|app.kassa_counter_guard()|17b5ccd9254b3d1f
func|app.kassa_daily(p_day date)|b99d41a35211d15b
func|app.kassa_damage_open(p_party text, p_desk text)|26cd9b92f22f1e5d
func|app.kassa_day_balance(p_day_id text)|bc0ad242d09ccbc8
func|app.kassa_day_blocks(p_day_id text)|a3d90a53356eff46
func|app.kassa_day_guard()|9c1a99de32d107b7
func|app.kassa_day_hash(p_day_id text)|b4282d860efa2abe
func|app.kassa_day_json(p_day_id text)|26d880dd3b472125
func|app.kassa_day_pending(p_day_id text)|dd20f40c49a8dda0
func|app.kassa_denoms_check(p_denoms jsonb, p_counted numeric)|28ec036da759e4b5
func|app.kassa_deposit_cfg(OUT days integer[], OUT keep numeric)|2889540af3ff9e00
func|app.kassa_desk_balance(p_desk text)|9d7cf8a3ad593b5b
func|app.kassa_desk_guard()|3cc432899ef14193
func|app.kassa_doc_after()|01a4fe37a1af50a2
func|app.kassa_doc_build(p jsonb, p_form text, p_uid text, p_internal boolean, OUT o_id text, OUT o_dup boolean)|4776201ac8658486
func|app.kassa_doc_guard()|e6d92321f3b7e851
func|app.kassa_doc_json(p_id text)|374f77fe3536978f
func|app.kassa_doc_post(p_doc_id text, p_uid text, p_system boolean, p_captured timestamp with time zone, p_late_ok boolean, p_day_id text)|a037ec747ce87092
func|app.kassa_eff_art(p_doc text, p_line integer, p_art text)|49d17d8777760340
func|app.kassa_eff_doc(p_doc text)|451c3b66e40e2820
func|app.kassa_emp_left(p_ref text)|f781309f5cc1c81f
func|app.kassa_exp_category(p_article text, OUT o_category text, OUT o_label text)|ea94a5427c6e363c
func|app.kassa_files_add(p_doc text, p_files jsonb, p_uid text)|f210370acee151e5
func|app.kassa_files_norm(p_files jsonb)|3113a04586ea61f0
func|app.kassa_fix_article(p_rule fin_op_rules, p_aid text, p_ptype text)|e22e6af4b6820a43
func|app.kassa_fix_guard()|96363091d346d0d0
func|app.kassa_fix_json(p_id text)|f172501b647ce23c
func|app.kassa_fix_state(p_doc cash_docs)|61f46c7495c4d982
func|app.kassa_fix_target(p_doc cash_docs, p_what text)|39369b15c7f2533f
func|app.kassa_flag(p_on boolean)|0ad01f53a15ee249
func|app.kassa_gap_check(p_desk text, p_year integer)|c1f885b0d59a3a35
func|app.kassa_golive_guard(p_old date, p_new date)|b3b9bd8c24b7a8ff
func|app.kassa_handover_block(p_desk text)|6b7553e04ed6f6bc
func|app.kassa_handover_guard()|06886cf0d564e479
func|app.kassa_handover_pending(p_desk text)|576708a6230b8640
func|app.kassa_handover_stale(p_desk text)|663654fcf3f1965a
func|app.kassa_is_org(p_cp text)|304a009463af2dff
func|app.kassa_l2_solo()|fc1e22d2b504c315
func|app.kassa_limit_hint(p_desk text, p_days integer[])|3dfba0f4f6ea012a
func|app.kassa_line_guard()|551b384bb7536672
func|app.kassa_link_paid(p_doc_id text, p_uid text)|c5d2d1569800b16e
func|app.kassa_link_prelock(p_doc_id text)|0d99d8c5d267016f
func|app.kassa_link_void(p_doc_id text, p_uid text, p_reason text)|dc26dd7a4294bfb5
func|app.kassa_live()|7f04fd57dee29464
func|app.kassa_lock_desk(p_desk text)|75a587a584ed9666
func|app.kassa_mask_party(p_type text, p_id text, p_name text, p_system boolean)|fac7e559a8576f51
func|app.kassa_names(p_uids text[])|87ee55d6d6808a42
func|app.kassa_next_no(p_desk text, p_series text, p_year integer)|80a68d07a41b7b43
func|app.kassa_num(p jsonb, p_key text)|a410a52fbbcfc99b
func|app.kassa_op_user(p_uid text)|cd748347796953d5
func|app.kassa_operator()|76132a0c877c1c02
func|app.kassa_org_due(p_doc cash_docs)|a81036df4022afea
func|app.kassa_party(p_type text, p_id text, p_name text, OUT o_id text, OUT o_name text)|6c8ff2c8c20098fe
func|app.kassa_party_label(p_type text, p_id text)|420c44cb60b52498
func|app.kassa_pay_guard()|5a7ae598a61f8171
func|app.kassa_payee_code(p_ref text)|97456c6b2da91ec2
func|app.kassa_pending_merge(p_day_id text, p_refs jsonb, p_room numeric)|0560d6301e488391
func|app.kassa_pending_open(p_refs jsonb)|a2d58abefb915025
func|app.kassa_pending_parse(p jsonb)|29242948e205b99f
func|app.kassa_period_bal(p_desk text, p_from date, p_to date, OUT o_open numeric, OUT o_close numeric, OUT o_adj numeric, OUT o_ref date)|ea334c823ac1b1f6
func|app.kassa_periods(p_desk text)|bb7d288361ea5c39
func|app.kassa_pre_day(p_desk text, p_day date)|7555f89f12002d06
func|app.kassa_reader()|aff598995ce3d9ba
func|app.kassa_reconcile(p_from date, p_to date)|3d726ad7c5e34a30
func|app.kassa_reconcile_range(p_from date, p_to date)|d856be75d9fa5f58
func|app.kassa_refund_resplit(p_doc_id text, p_uid text)|6b438097ecb4ddc5
func|app.kassa_resolve_day(p_desk text, p_captured timestamp with time zone, p_uid text, p_late_ok boolean, OUT o_day_id text, OUT o_day date, OUT o_late boolean)|a834ab2c32c73636
func|app.kassa_restart_adj(p_desk text, p_after date, p_to date)|00ca231ec05c1cf3
func|app.kassa_restart_stale(p_desk text)|b6274167f9a09762
func|app.kassa_shortage_default(p_snap jsonb)|d43e6f7ea6b29333
func|app.kassa_shortage_why(p_snap jsonb)|917aed96d5936108
func|app.kassa_staff_left(p_pid text, p_month text, p_article text)|44ecc1a81cb3fefa
func|app.kassa_step()|95fd59b105225f7a
func|app.kassa_step_check(p_amount numeric, p_what text, p_tail text)|f95377d02e6a7f11
func|app.kassa_tuition_alloc(p_before jsonb, p_amount numeric, p_debit text, p_credit_lines boolean, p_apply_dup boolean, p_day date)|15db213049c020fa
func|app.kassa_tuition_before(p_sid text, p_day date, p_captured timestamp with time zone, p_asked text)|fa2088fc826b29ef
func|app.kassa_tuition_info(p_pay_id text)|bc91bdae2f75c015
func|app.kassa_tuition_post(p_pay_id text, p_amount numeric, p_payer_name text, p_captured timestamp with time zone, p_extra jsonb, p_before jsonb, p_apply_dup boolean)|d6cec73706448d8f
func|app.kassa_undecided(p_desk text, p_from date, p_to date)|47bbc4950b3e43cf
func|app.kassa_user_cards(p_uid text)|2fecd501adbfa623
func|app.kassa_user_label(p_name text, p_ref_type text, p_ref_id text, p_uid text)|1619d01296fbe3b6
func|app.kassa_version()|bc582275f2a76216
func|app.kassa_vtok()|83ce0606e28b4575
func|app.kassa_week_kpi(p_desk text, p_from date, p_to date)|23dc58b8b45d39cc
func|app.kassa_z_check()|6a51ccc32062081c
func|app.kassa_z_day(p_desk text, p_day date, p_late boolean, p_captured timestamp with time zone)|e388c6c761abaa22
func|app.kassa_z_off(p_day date, p_verified timestamp with time zone)|88d84554110b0139
func|app.kassa_z_put(p_day_id text, p_z jsonb, p_uid text, p_after boolean)|50bfdd09bc7cec0c
func|app.kassa_z_state(p_day_id text)|2c7dfcb86097bb37
func|app.kassa_z_switch(p_list jsonb, p_on boolean)|cbfdd2fed38da650
func|app.tuition_reverse_core(p_doc_id text, p_uid text, p_reason text)|fd66bc2a0c079bcf
func|public.fin_bank_account_save(p jsonb)|0af03b42f7868d26
func|public.fin_bank_auto(p jsonb)|d4a34d882b1a715f
func|public.fin_bank_candidates(p_line text)|d1195346e61fdf78
func|public.fin_bank_confirm(p jsonb)|9a7c321e1b21a3be
func|public.fin_bank_import(p jsonb)|7185c8b592dfccef
func|public.fin_bank_import_undo(p jsonb)|6f8dd60a39542e47
func|public.fin_bank_line_set(p jsonb)|301ab913d88e6699
func|public.fin_bank_lines(p_account text, p_from date, p_to date)|28100a79da48d66b
func|public.fin_bank_rule_save(p jsonb)|561642b946306bfb
func|public.fin_bank_rules()|d88ff27089061c83
func|public.fin_bank_state()|f7fb5ff2ea4346f2
func|public.fin_cal_mark(p jsonb)|4fdc3bdaf1715e57
func|public.fin_cal_state(p jsonb)|f8bd08d9ec74e423
func|public.fin_card_detail(p_account text)|19ee37d603a5fbdd
func|public.fin_card_state()|ffab4b778874be61
func|public.fin_cert_get(p jsonb)|facf68d109598010
func|public.fin_cert_issue(p jsonb)|aaba034bf1ede2ba
func|public.fin_cert_list(p jsonb)|67ecde711ae1d48a
func|public.fin_cert_preview(p jsonb)|efe822c08c47dc7c
func|public.fin_cert_revoke(p jsonb)|4d164033a6140356
func|public.fin_ch_auto(p jsonb)|0294a3b2d9a89c00
func|public.fin_ch_cfg_save(p jsonb)|9060725b887ed623
func|public.fin_ch_close(p jsonb)|40ffc0b85177cd33
func|public.fin_ch_detail(p_channel text, p_month date)|18967d2badbcc41c
func|public.fin_ch_lines(p_month date)|bad00aa538ab27ae
func|public.fin_ch_reopen(p jsonb)|61d45ebd12694611
func|public.fin_ch_settle(p jsonb)|c3ebf2bbfe678ea7
func|public.fin_ch_state(p_month date)|4447a52615c47be3
func|public.fin_counterparty_confirm(p_id text, p_kind text, p_name text)|9752777eede3c416
func|public.fin_counterparty_save(p_id text, p_kind text, p_name text, p_stir text, p_note text, p_active boolean)|7e11fc555253e573
func|public.fin_cp_save(p jsonb)|77a38bed4a75bf8d
func|public.fin_cp_statement(p_id text, p_from date, p_to date, p_file boolean)|da2eb86aa23ac6e7
func|public.fin_esf_cfg_save(p jsonb)|a3cffb19fe27a556
func|public.fin_esf_fields(p jsonb)|e23ffeb436a47391
func|public.fin_esf_save(p jsonb)|1c9a1b2963ca96f6
func|public.fin_esf_state(p jsonb)|5b5569b35be3ec87
func|public.fin_exp_class_list(p_month text)|b744546985b165cd
func|public.fin_exp_class_sign(p_month text)|08fc83c28f7a986c
func|public.fin_exp_classify(p_items jsonb)|c8bc6fd8c6468a5b
func|public.fin_exp_refs()|540c6e4d1e621bbd
func|public.fin_exp_save(p jsonb)|03529ac7bfe0b549
func|public.fin_exp_void(p_id text, p_reason text)|57bcddfc78bf8a94
func|public.fin_fiscal_cfg_save(p jsonb)|d6c63ce316f47bb3
func|public.fin_fiscal_mark(p jsonb)|267c9da6ee545fd3
func|public.fin_fiscal_state(p jsonb)|6af42033cc0c2b34
func|public.fin_gl_accrual(p jsonb)|8b2cb0a0599bc79e
func|public.fin_gl_analysis(p jsonb)|301de711d605e645
func|public.fin_gl_backpost()|0d581d42837d0df9
func|public.fin_gl_card(p jsonb)|ac87327de5139ac1
func|public.fin_gl_cf(p jsonb)|e01b06f38017a69c
func|public.fin_gl_close_confirm(p jsonb)|047611af8e2d065f
func|public.fin_gl_close_run(p jsonb)|f75e82e03cede109
func|public.fin_gl_close_state(p_period text)|0f17c7dd32cd33ae
func|public.fin_gl_control(p jsonb)|99adf3ca296fc1e4
func|public.fin_gl_doc_gaps()|d4a8d9dbf8191909
func|public.fin_gl_entry_get(p_id text)|c2b5d32ce8189758
func|public.fin_gl_export(p jsonb)|b83261957f2ffcf4
func|public.fin_gl_forms(p jsonb)|7c35d1869dcedf8b
func|public.fin_gl_journal(p jsonb)|24b6294ce4637d9d
func|public.fin_gl_manual_post(p jsonb)|dbe1b2b4ff049833
func|public.fin_gl_manual_reverse(p jsonb)|9d722e7504d79cd6
func|public.fin_gl_manual_state(p jsonb)|b70c71c060091787
func|public.fin_gl_opening_approve(p jsonb)|d6dea686ac428d55
func|public.fin_gl_opening_build(p jsonb)|698a4384ae866688
func|public.fin_gl_opening_set(p jsonb)|f51a7aa7b38b9522
func|public.fin_gl_opening_state()|bbf3166b4ce16585
func|public.fin_gl_opening_void(p jsonb)|694456f25a2d31c3
func|public.fin_gl_osv(p jsonb)|8338a49c0132f192
func|public.fin_gl_payroll_state(p jsonb)|d4409e5d649ba10e
func|public.fin_gl_payroll_tax_set(p jsonb)|4c0235aa4bf7699b
func|public.fin_gl_period_lock(p_period text, p_lock boolean, p_note text)|ba0d637e7a39182b
func|public.fin_gl_period_state(p_year integer)|efe8b1ef0ef62b3e
func|public.fin_gl_reclass(p jsonb)|e26b2595f8d08879
func|public.fin_gl_recon(p jsonb)|8d60da135af55c63
func|public.fin_gl_sync_run(p jsonb)|ed06321180ebadb1
func|public.fin_gl_sync_state()|b273ddcff6054230
func|public.fin_gl_target_post(p jsonb)|1622638280484416
func|public.fin_gl_target_state(p jsonb)|5a11d84232cc04fd
func|public.fin_gl_target_void(p jsonb)|68ed146b17a87425
func|public.fin_guard_report(p_days integer)|b4bd5fbc807e12c9
func|public.fin_ko4_cfg_save(p jsonb)|77926ad625ea121e
func|public.fin_ko4_sign(p jsonb)|5202ce03d43736ef
func|public.fin_ko4_state(p jsonb)|6b42f9764fe4ef3a
func|public.fin_marketing_spend()|ccb31e572750a129
func|public.fin_matrix(p_kind text, p_year integer)|1ea68c68fb505d88
func|public.fin_old_pay_add(p jsonb)|6d2bc5afec16b61d
func|public.fin_old_pay_batch_void(p jsonb)|87fc0429cd092600
func|public.fin_old_pay_import(p jsonb)|66df0be920c223ea
func|public.fin_old_pay_site()|93c6ce40868ebd4b
func|public.fin_old_pay_void(p_id text, p_reason text)|bc5283db43b8a844
func|public.fin_org_set(p jsonb)|07c600b11dac1ba7
func|public.fin_pay_cancel(p_id text)|9967f5f69b71b5c0
func|public.fin_pay_checked(p_id text)|8816fdf54e7296ff
func|public.fin_pay_rev_done(p_id text)|a43db7638f9d03df
func|public.fin_period_lock(p_through date, p_note text)|11b8d173db51b473
func|public.fin_ptax_report_save(p jsonb)|0ba10642a5e7cbb5
func|public.fin_ptax_state(p jsonb)|f869d9a7340db35b
func|public.fin_rc_day(p_channel text, p_day date)|6f47acde57c4c71a
func|public.fin_rc_import(p jsonb)|5ca408de0d57d524
func|public.fin_rc_note(p jsonb)|93a25e3bd251743e
func|public.fin_rc_state(p_channel text, p_from date, p_to date)|67e5f9a2a92da5a7
func|public.fin_refund_credit(p jsonb)|c26e046639c3d81b
func|public.fin_regime_save(p jsonb)|f0605d3bf793de7b
func|public.fin_regime_state(p jsonb)|46a03e89302bd209
func|public.fin_rows_lite(p_table text)|a6a6fcd2a875262b
func|public.fin_rp11(p_month date)|72dae1c9cf42b277
func|public.fin_signatory_save(p_id text, p_list integer, p_uid text, p_title text, p_full_name text, p_active boolean)|57c06fa6ae46d25c
func|public.fin_snapshot_get(p_id text)|773a8fdaf3a62060
func|public.fin_snapshot_take(p jsonb)|6e5e62129387970c
func|public.fin_snapshots_list()|e4c0d16003f5de0f
func|public.kassa_acc_card(p_party text)|c6784a499e78ebb2
func|public.kassa_adv_report(p jsonb)|e8b2f9920c998685
func|public.kassa_adv_report_void(p_id text, p_reason text)|6aa0c388cb8423a0
func|public.kassa_book_cover(p_desk text, p_year integer)|ea8a9f86a771a89e
func|public.kassa_checks(p_desk text)|fa397e1edebc1e20
func|public.kassa_day_book(p_desk text, p_day date)|ae3154dcd50a6ef3
func|public.kassa_day_close(p jsonb)|385ee420c283cd42
func|public.kassa_day_reopen(p_desk text, p_day date, p_reason text)|552711197fee976c
func|public.kassa_day_verify(p_desk text, p_day date, p_papers boolean, p_note text)|12d24fc1d1d40a02
func|public.kassa_day_z(p jsonb)|df7dd934ea930d3d
func|public.kassa_doc_approve(p_id text, p_note text)|72bcce919331969d
func|public.kassa_doc_cancel(p_id text, p_reason text)|db85f1ade475c0f6
func|public.kassa_doc_files(p_id text)|23e6794ca0b1f8bd
func|public.kassa_doc_files_add(p_id text, p_files jsonb)|c1e3685b7cd71e96
func|public.kassa_doc_get(p_id text)|b50c76a4880785c6
func|public.kassa_doc_pay(p_id text)|0097f9e90a1ae7f9
func|public.kassa_doc_reject(p_id text, p_reason text)|5d5573f6a368421e
func|public.kassa_doc_void(p_id text, p_reason text)|a5337e8048ef498b
func|public.kassa_fix_cancel(p_id text, p_reason text)|b76143a55f2065b7
func|public.kassa_fix_decide(p_id text, p_approve boolean, p_note text)|9d6593c7404ba333
func|public.kassa_fix_get(p_id text)|4978a962c6117143
func|public.kassa_fix_list(p_desk text, p_status text, p_doc text)|60707a54aeaf2488
func|public.kassa_fix_request(p jsonb)|d6ed7ebbb5e97f26
func|public.kassa_handover(p jsonb)|ca87663515634c37
func|public.kassa_handover_accept(p_id text)|7f04af9fbc542a4a
func|public.kassa_handover_cancel(p_id text, p_reason text)|b013fa34d41b3d8f
func|public.kassa_journal(p_desk text, p_from date, p_to date)|d67fb5f5d01b22c1
func|public.kassa_journal_export(p_desk text, p_from date, p_to date)|c2fe36b38ee75f88
func|public.kassa_kpi(p_desk text, p_weeks integer)|dad4c51aa918bc20
func|public.kassa_matrix(p_desk text, p_month text)|973e1ce48052cd3a
func|public.kassa_month_check(p_desk text, p_month text)|5cb75041b3683192
func|public.kassa_month_pack(p_desk text, p_month text)|90becfaa27063df2
func|public.kassa_month_report(p_desk text, p_month text)|835c02e8147e7da4
func|public.kassa_offset(p jsonb)|4f7a62400fbf8314
func|public.kassa_offset_void(p_id text, p_reason text)|9897bfc090c5c6c8
func|public.kassa_opening_set(p jsonb)|f88ea79a3658ffe0
func|public.kassa_overview(p_desk text)|449146faee03b115
func|public.kassa_pay_sheet(p_party text, p_year integer)|cc816a0f51750c2a
func|public.kassa_payout_request(p jsonb)|e07b35753e1233d5
func|public.kassa_people()|4f633283d004d704
func|public.kassa_print_mark(p_kind text, p_id text, p_reissue boolean)|05d6615d056d1319
func|public.kassa_receipt(p jsonb)|49a307f08d05a02b
func|public.kassa_refs()|dc942708c9b16a35
func|public.kassa_refund_request(p jsonb)|2c2cb0bf30136ad5
func|public.kassa_salary_pay(p jsonb)|9f14c66891532a50
func|public.kassa_shortage_decide(p_doc_id text, p_decision text, p_note text, p_party text)|bcc0d451b2182306
func|public.kassa_staff_open(p_desk text, p_party text, p_month text)|bdb9a20e3f767c70
func|public.kassa_state(p_desk text)|8208fed6e6b3b04e
policy|cash_counts.cash_counts_sel|c7bb2ccc4a83a1b4
policy|cash_day_events.cash_day_events_sel|c7bb2ccc4a83a1b4
policy|cash_days.cash_days_sel|c7bb2ccc4a83a1b4
policy|cash_desks.cash_desks_sel|c7bb2ccc4a83a1b4
policy|cash_doc_files.cash_doc_files_sel|ac1352ebc6b51bed
policy|cash_doc_fixes.cash_doc_fixes_sel|c7bb2ccc4a83a1b4
policy|cash_doc_lines.cash_doc_lines_sel|c7bb2ccc4a83a1b4
policy|cash_doc_verify.cash_doc_verify_sel|c7bb2ccc4a83a1b4
policy|cash_docs.cash_docs_sel|c7bb2ccc4a83a1b4
policy|cash_handovers.cash_handovers_sel|c7bb2ccc4a83a1b4
policy|cash_prints.cash_prints_sel|c7bb2ccc4a83a1b4
policy|config.config_acc_sel|217dec050bee35bc
policy|credit_ledger.credit_ledger_acc_sel|57f2921c5671f415
policy|expenses.expenses_acc_sel|57f2921c5671f415
policy|fin_articles.fin_articles_sel|c7bb2ccc4a83a1b4
policy|fin_bank_accounts.fin_bank_accounts_sel|f9d3ae5e5923fdce
policy|fin_bank_imports.fin_bank_imports_sel|f9d3ae5e5923fdce
policy|fin_bank_lines.fin_bank_lines_sel|f9d3ae5e5923fdce
policy|fin_bank_rules.fin_bank_rules_sel|f9d3ae5e5923fdce
policy|fin_cal_marks.fin_cal_marks_sel|f9d3ae5e5923fdce
policy|fin_category_map.fin_category_map_sel|c7bb2ccc4a83a1b4
policy|fin_certs.fin_certs_sel|f9d3ae5e5923fdce
policy|fin_ch_closes.fin_ch_closes_sel|f9d3ae5e5923fdce
policy|fin_ch_settlements.fin_ch_settlements_sel|f9d3ae5e5923fdce
policy|fin_channels.fin_channels_sel|f9d3ae5e5923fdce
policy|fin_counterparties.fin_counterparties_sel|c7bb2ccc4a83a1b4
policy|fin_direct_log.fin_direct_log_sel|909780daff6a2fd9
policy|fin_esf.fin_esf_sel|f9d3ae5e5923fdce
policy|fin_exp_class.fin_exp_class_sel|f9d3ae5e5923fdce
policy|fin_exp_class_sign.fin_exp_class_sign_sel|f9d3ae5e5923fdce
policy|fin_exp_docs.fin_exp_docs_sel|c7bb2ccc4a83a1b4
policy|fin_fiscal_cfg.fin_fiscal_cfg_sel|f9d3ae5e5923fdce
policy|fin_fiscal_marks.fin_fiscal_marks_sel|f9d3ae5e5923fdce
policy|fin_ko4_cfg.fin_ko4_cfg_sel|f9d3ae5e5923fdce
policy|fin_ko4_signs.fin_ko4_signs_sel|f9d3ae5e5923fdce
policy|fin_op_rules.fin_op_rules_sel|c7bb2ccc4a83a1b4
policy|fin_org.fin_org_sel|c7bb2ccc4a83a1b4
policy|fin_ptax_reports.fin_ptax_reports_sel|f9d3ae5e5923fdce
policy|fin_rc_days.fin_rc_days_sel|f9d3ae5e5923fdce
policy|fin_rc_imports.fin_rc_imports_sel|f9d3ae5e5923fdce
policy|fin_rc_rows.fin_rc_rows_sel|f9d3ae5e5923fdce
policy|fin_regime.fin_regime_sel|f9d3ae5e5923fdce
policy|fin_signatories.fin_signatories_sel|c7bb2ccc4a83a1b4
policy|fin_snapshots.fin_snapshots_sel|909780daff6a2fd9
policy|gl_accounts.gl_accounts_sel|c7bb2ccc4a83a1b4
policy|gl_entries.gl_entries_sel|909780daff6a2fd9
policy|gl_lines.gl_lines_sel|909780daff6a2fd9
policy|gl_month_closes.gl_month_closes_sel|f9d3ae5e5923fdce
policy|gl_opening_lines.gl_opening_lines_sel|f9d3ae5e5923fdce
policy|gl_openings.gl_openings_sel|f9d3ae5e5923fdce
policy|gl_periods.gl_periods_sel|f9d3ae5e5923fdce
policy|gl_sync_problems.gl_sync_problems_sel|f9d3ae5e5923fdce
policy|gl_sync_runs.gl_sync_runs_sel|f9d3ae5e5923fdce
policy|gl_target_uses.gl_target_uses_sel|f9d3ae5e5923fdce
policy|payment_allocations.payment_allocations_sel|c7bb2ccc4a83a1b4
policy|payroll_runs.payroll_runs_acc_sel|57f2921c5671f415
policy|staff_advances.staff_advances_acc_sel|57f2921c5671f415
policy|student_credit.student_credit_acc_sel|57f2921c5671f415
trigger|app.fin_clock.trg_fin_clock_guard|339ff52879201f41
trigger|cash_counts.trg_kassa_append_only|37e5f38a40fc5ecf
trigger|cash_day_events.trg_kassa_append_only|37e5f38a40fc5ecf
trigger|cash_days.trg_change_log|39b037665bb56478
trigger|cash_days.trg_kassa_day_guard|80bf0c34bb6959da
trigger|cash_desks.trg_change_log|006a6be359eaad50
trigger|cash_desks.trg_kassa_desk_guard|77a53a25a48dcc48
trigger|cash_doc_fixes.trg_change_log|48fd8a51fd964ef8
trigger|cash_doc_fixes.trg_fin_gl_fix|3659e623adc195a7
trigger|cash_doc_fixes.trg_kassa_fix_guard|42893bd562faf6ba
trigger|cash_doc_lines.trg_kassa_line_guard|9dac5fa7011872f9
trigger|cash_doc_lines.trg_sheets_mark|3ede122191328488
trigger|cash_docs.trg_change_log|fb27fe6cd0c9cfe5
trigger|cash_docs.trg_fin_gl_doc|02af213444604a6b
trigger|cash_docs.trg_kassa_doc_after|92c7b830a867390a
trigger|cash_docs.trg_kassa_doc_guard|12e63715894dac2c
trigger|cash_docs.trg_kassa_vtok|6bd628a065ad8c05
trigger|cash_docs.trg_sheets_mark|2e170d3163f71779
trigger|cash_handovers.trg_kassa_handover_guard|6294542289af399d
trigger|cash_prints.trg_kassa_append_only|37e5f38a40fc5ecf
trigger|credit_ledger.trg_fin_direct|e7c0287bfd38272c
trigger|credit_ledger.trg_fin_zlock|8a3e927c53b65734
trigger|doc_counters.trg_kassa_counter_guard|cfa615cab93d0e55
trigger|expenses.trg_fin_direct|43ccd2f2be4dd92a
trigger|expenses.trg_fin_exp_0kind|4f91605605e80c2e
trigger|expenses.trg_fin_exp_guard|bb1d7f99a5c4f6ad
trigger|expenses.trg_fin_server_ts|bc50f81cab944305
trigger|expenses.trg_fin_zlock|5a2618b507878a85
trigger|expenses.trg_kassa_cash_guard|1ce9b92eedcce8b6
trigger|fin_articles.trg_change_log|77669933e056c28b
trigger|fin_bank_accounts.trg_change_log|9e0ed2d59954cc67
trigger|fin_bank_lines.trg_fin_card_line_guard|27bed372c19b31cd
trigger|fin_bank_lines.trg_fin_ch_line_guard|49e0f9ce59b9b678
trigger|fin_bank_rules.trg_change_log|4c223274a5d6551f
trigger|fin_cal_marks.trg_change_log|573059977502e759
trigger|fin_cal_marks.trg_fin_cal_guard|bfbf6dc4175a5187
trigger|fin_certs.trg_change_log|c2957a2079f2dbf7
trigger|fin_certs.trg_fin_cert_guard|fd9e506ab53ea408
trigger|fin_ch_closes.trg_change_log|922d02f29640f11f
trigger|fin_ch_settlements.trg_change_log|8d601b03c5554081
trigger|fin_channels.trg_change_log|e2090d2efff461d9
trigger|fin_counterparties.trg_change_log|985c4236fb2783db
trigger|fin_esf.trg_change_log|a08bdb4464dd6256
trigger|fin_esf.trg_fin_esf_guard|f57f97c35aeb24ee
trigger|fin_exp_class.trg_fin_class_guard|48dbf7f57c1a1390
trigger|fin_exp_class_sign.trg_fin_class_guard|48dbf7f57c1a1390
trigger|fin_exp_docs.trg_change_log|f1a7f190199566de
trigger|fin_exp_docs.trg_fin_exp_doc_guard|0b31b96e0173818f
trigger|fin_fiscal_cfg.trg_change_log|067a9a43058424b0
trigger|fin_fiscal_cfg.trg_fin_fiscal_guard|54561fcf370c6705
trigger|fin_fiscal_marks.trg_change_log|0948dc10883a793a
trigger|fin_fiscal_marks.trg_fin_fiscal_guard|54561fcf370c6705
trigger|fin_ko4_cfg.trg_change_log|067a9a43058424b0
trigger|fin_ko4_cfg.trg_fin_ko4_guard|096bc054ca9b5f6f
trigger|fin_ko4_signs.trg_change_log|c1cf9d0633021ce0
trigger|fin_ko4_signs.trg_fin_ko4_guard|096bc054ca9b5f6f
trigger|fin_op_rules.trg_change_log|78a05dc42a94b893
trigger|fin_org.trg_change_log|c36be6a8b62f493f
trigger|fin_ptax_reports.trg_change_log|49f05615a0c414ee
trigger|fin_ptax_reports.trg_fin_ptax_guard|e7d47f73ca056cbd
trigger|fin_rc_days.trg_change_log|c8886206cf04b2d8
trigger|fin_regime.trg_change_log|9825916f18cd8ef1
trigger|fin_regime.trg_fin_regime_guard|922d06a41fbbc318
trigger|fin_signatories.trg_change_log|66755163057ba48b
trigger|fin_snapshots.trg_kassa_append_only|37e5f38a40fc5ecf
trigger|gl_entries.trg_fin_gl_append_only|dd44b8ffc0c4b2d5
trigger|gl_entries.trg_fin_gl_balance|0e4fd2767bddb288
trigger|gl_lines.trg_fin_gl_append_only|dd44b8ffc0c4b2d5
trigger|gl_month_closes.trg_change_log|ba9188ccfc7c059b
trigger|gl_month_closes.trg_fin_gl_close_guard|523b30af462f5bf4
trigger|gl_opening_lines.trg_fin_gl_open_guard|457fe7197ed342b8
trigger|gl_openings.trg_fin_gl_open_guard|457fe7197ed342b8
trigger|gl_periods.trg_change_log|cf4d42d614865bec
trigger|gl_periods.trg_fin_gl_period_guard|cbbb3a7491992305
trigger|gl_target_uses.trg_fin_gl_target_guard|cb173e4d5c6e843a
trigger|invoices.trg_fin_direct|39002471cd163ade
trigger|invoices.trg_fin_zlock|5368057b1719ad9f
trigger|payment_allocations.trg_kassa_append_only|37e5f38a40fc5ecf
trigger|payments.trg_fin_direct|c92ef01fe58a2b0b
trigger|payments.trg_fin_server_ts|bc50f81cab944305
trigger|payments.trg_fin_zlock|0fd85f02274ed119
trigger|payments.trg_kassa_pay_guard|ae7170961f70ccc4
trigger|payroll_lines.trg_fin_zlock|c3329d40aa2c9197
trigger|payroll_runs.trg_fin_zlock|c3329d40aa2c9197
trigger|refunds.trg_fin_server_ts|bc50f81cab944305
trigger|refunds.trg_fin_zlock|4b8c36029dd222d8
trigger|salary_payments.trg_fin_server_ts|bc50f81cab944305
trigger|salary_payments.trg_fin_zlock|5a2618b507878a85
trigger|salary_payments.trg_kassa_cash_guard|1ce9b92eedcce8b6
trigger|staff_advances.trg_fin_server_ts|bc50f81cab944305
trigger|staff_advances.trg_fin_zlock|5a2618b507878a85
trigger|staff_advances.trg_kassa_cash_guard|1ce9b92eedcce8b6
trigger|student_credit.trg_fin_direct|e7c0287bfd38272c
$fp$ as fp_want \gset
-- </barmoq-izlari>

\if :ver_ok
\qecho '== 23) Himoya mantig''i izi: funksiya matni, himoya triggeri, o''qish siyosati yoki cheklov shu reliz (toza zanjir) izidan farq qiladi — qo''lda «tuzatilgan» yoki yarim o''rnatilgan baza (qaysi farqligini verify-db.sh to''liq ko''rsatadi)'
select current_setting('search_path') as kc_sp \gset
set search_path = public;
-- (o'zgaruvchilar matni 'true' / 'false' — SQL ichida mantiqiy qiymat bo'lib qo'yiladi)
select (current_setting('server_version_num')::int / 10000 = :fp_pg)::text as fp_same_pg, (:fp_rel = :want_ver)::text as fp_rel_ok \gset
select '!!' as belgi, x.tur, x.obyekt, x.holat
  from (select case coalesce(h.kind, w.kind) when 'func' then 'funksiya' when 'trigger' then 'trigger' when 'policy' then 'o''qish siyosati' else 'cheklov' end as tur,
               coalesce(h.name, w.name) as obyekt,
               case when h.h is null then 'yo''q (reliz izida bor)' when w.h is null then 'ortiqcha (reliz izida yo''q)' else 'o''zgargan' end as holat
          from (:fp_have) h
          full join (select split_part(l, '|', 1) as kind, split_part(l, '|', 2) as name, split_part(l, '|', 3) as h
                       from regexp_split_to_table(:'fp_want', E'\n') l where l ~ '^[a-z]+\|.+\|[0-9a-f]{16}$') w on w.kind = h.kind and w.name = h.name
         where :fp_rel_ok and h.h is distinct from w.h and (:fp_same_pg or coalesce(h.kind, w.kind) in ('func', 'trigger'))
        union all
        select 'reliz', 'barmoq izlari ' || :fp_rel || '-reliz uchun yozilgan, tekshiruv fayli ' || :want_ver || '-relizni kutadi',
               'eskirgan — bash migration/kassa-fingerprints.sh'
         where not :fp_rel_ok) x
 order by 2, 3;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c23 \gset
select set_config('search_path', :'kc_sp', false) as kc_sp \gset
\endif

\qecho '== 24) Vazifalar ajratilishi (CT-05, CT-07; g5) — o''tkazilgan / bekor qilingan hujjat va tekshirilgan kun: talab qilingan tasdiq yo''q; tasdiqlovchi so''rovchi yoki pul oluvchining o''zi; 2-ro''yxat bosqichini Direktor imzolagan (oluvchi 2-ro''yxat xodimi emas); pulni tasdiqlovchi bergan; so''rovni yolg''iz tasdiqlagan xodim yoki o''ziga beriladigan pulni Direktor o''zi bergan; avans hisobotini hisobdorning o''zi kiritgan / bekor qilgan; kunni unda qatnashgan xodim (qayta ochilishidan oldin yopgan ham) tekshirgan (rollar va xodim kartasiga bog''lanishlar — hozirgi holati bo''yicha)'
select '!!' as belgi, x.kassa, x.kun, x.hujjat, x.muammo
  from (select c.desk as kassa, c."businessDay" as kun, c.form || coalesce(' № ' || c.no, '') || ' (' || c.id || ')' as hujjat, m.muammo
          from public.cash_docs c
         cross join lateral (values
           (case when c."needsList2" and c."approvedBy" is null then '2-ro''yxat tasdig''isiz o''tkazilgan' end),
           (case when c."needsDirector" and c."dirApprovedBy" is null then 'Direktor tasdig''isiz o''tkazilgan' end),
           (case when c."approvedBy" = c."requestedBy" then 'tasdiqlovchi — so''rovchining o''zi' end),
           (case when c."partyType" = 'employee' and c."approvedBy" is not null and c."partyId" = any(app.kassa_user_cards(c."approvedBy"))
                 then 'tasdiqlovchi — pul oluvchining o''zi (bog''langan xodim kartasi)' end),
           -- F2.6: avans hisobotini (ikkinchi bosqich) boshqa 2-ro'yxat xodimi yoki Direktor tasdiqlaydi — Direktor tasdig'i bu yerda qoida
           (case when exists (select 1 from public.users u where u.id = c."approvedBy" and u.role = 'director') and c.op is distinct from 'nc_adv_report'
                  and not (c."partyType" = 'employee'
                           and exists (select 1 from public.users u where u.role in ('finance_mgr', 'accountant') and c."partyId" = any(app.kassa_user_cards(u.id))))
                 then '2-ro''yxat bosqichini Direktor imzolagan, pul oluvchi 2-ro''yxat xodimi emas' end),
           -- avans hisoboti (F2.6) tasdiq bilan o'tkaziladi — pul berilmaydi (tasdiqlovchi = o'tkazgan, qoidaga ko'ra)
           (case when c."approvedBy" is not null and c."postedBy" = c."approvedBy" and c.op is distinct from 'nc_adv_report'
                 then 'pulni so''rovni tasdiqlagan xodimning o''zi bergan' end),
           -- g11 (sec-1): yagona tasdiq — Direktorniki (2-ro'yxatsiz: qaytarish, «Qarz / ta'sischi mablag'i»), pulni ham u bergan / qabul qilgan
           --   (kassa orderi; o'zaro hisob dalolatnomasini Direktor o'zi rasmiylashtiradi — u kirmaydi)
           (case when c.form in ('KO1', 'KO2') and c."approvedBy" is null and c."dirApprovedBy" is not null and c."postedBy" = c."dirApprovedBy"
                 then 'so''rovni yolg''iz tasdiqlagan xodim pulini o''zi bergan / qabul qilgan' end),
           -- g11 (sec-1, FD-48): Direktor o'ziga (bog'langan xodim kartasiga) chiqim orderi bo'yicha pulni o'zi bergan (maosh ham)
           (case when c.form = 'KO2' and c."partyType" = 'employee' and exists (select 1 from public.users u where u.id = c."postedBy" and u.role = 'director')
                  and c."partyId" = any(app.kassa_user_cards(c."postedBy"))
                 then 'Direktor o''ziga (bog''langan xodim kartasiga) pulni o''zi bergan' end),
           (case when c.op = 'nc_adv_report' and c."partyId" = any(app.kassa_user_cards(c."createdBy")) then 'avans hisobotini hisobdorning o''zi kiritgan' end),
           (case when c.op = 'nc_adv_report' and c.status = 'void' and c."partyId" = any(app.kassa_user_cards(c."voidedBy"))
                 then 'avans hisobotini hisobdorning o''zi bekor qilgan' end)) m(muammo)
         where c.status in ('posted', 'void') and m.muammo is not null
        union all
        select d.desk, d.day, '—', 'kunni tekshirgan xodim ' || m.why
          from public.cash_days d
         cross join lateral (select case when d."verifiedBy" = d."closedBy"   -- g11 (sec-2): qayta ochilishidan oldin yopgan ham (yopish hodisasi)
                                              or exists (select 1 from public.cash_day_events e where e."dayId" = d.id and e.kind = 'close' and e."byUid" = d."verifiedBy")
                                           then 'uni yopgan'
                                         when exists (select 1 from public.cash_docs c where c."dayId" = d.id and c."postedBy" = d."verifiedBy") then 'shu kuni hujjat o''tkazgan'
                                         when exists (select 1 from public.cash_day_events e where e."dayId" = d.id and e.kind = 'reopen' and e."byUid" = d."verifiedBy")
                                           then 'kunni qayta ochgan'
                                         when exists (select 1 from public.cash_docs c where c."dayId" = d.id and c."voidedBy" = d."verifiedBy") then 'shu kunning hujjatini bekor qilgan'
                                         when exists (select 1 from public.cash_day_events e where e."dayId" = d.id and e.kind = 'zreport' and e."byUid" = d."verifiedBy")
                                           then 'shu kunning Z-hisobotini kiritgan yoki tuzatgan'
                                         when exists (select 1 from public.cash_handovers h where h."dayId" = d.id and h.status = 'accepted'
                                                        and d."verifiedBy" in (h."byUid", h."toUid", coalesce(h."fromUid", '')))
                                           then 'shu kungi smena topshirish-qabulida qatnashgan' end as why) m
         where d.status = 'verified' and m.why is not null) x
 order by 2, 3, 4, 5;
select :bad + :ROW_COUNT as bad, :err + (:'ERROR' = 'true')::int as err, :ROW_COUNT as c24 \gset

\qecho '== 25) Holat (ma''lumot uchun; muammo emas)'
select x.nima, x.qiymat
  from (values
    (1, 'modul relizi', :ver::text),
    (2, 'ishga tushirish sanasi (kassaGoLive)', coalesce((select to_char(o."kassaGoLive", 'DD.MM.YYYY') from public.fin_org o where o.id = 'main'), 'belgilanmagan')),
    (3, 'davr qulfi', coalesce((select to_char(o."lockedThrough", 'DD.MM.YYYY') || ' gacha' from public.fin_org o where o.id = 'main'), 'yo''q')),
    (4, 'kassa limiti / T1 / L1', (select case when coalesce(o."cashLimit", 0) > 0 then 'limit belgilangan' else 'limit belgilanmagan' end
                                       || '; T1 ' || case when coalesce(o.t1, 0) > 0 then 'belgilangan' else 'belgilanmagan' end
                                       || '; L1 ' || case when coalesce(o.l1, 0) > 0 then 'belgilangan' else 'belgilanmagan' end
                                     from public.fin_org o where o.id = 'main')),
    (5, 'tashkilot rekvizitlari va imzolar', (select case when coalesce(o."nameUz", '') <> '' then 'nomi bor' else 'nomi YO''Q' end
                                                  || '; STIR ' || case when coalesce(o.stir, '') <> '' then 'bor' else 'YO''Q' end
                                                from public.fin_org o where o.id = 'main')
                                              || '; imzo egalari: ' || (select count(*) from public.fin_signatories)::text),
    (6, 'kassalar', (select string_agg(k.id || case when k."isTest" then ' (sinov)' else '' end || case when not k.active then ' (o''chirilgan)' else '' end
                                       || ': ' || case when k."startDay" is null then 'boshlanmagan' else to_char(k."startDay", 'DD.MM.YYYY') || ' dan' end, '; ' order by k.id)
                       from public.cash_desks k)),
    (7, 'asosiy kassa kunlari', (select count(*) filter (where d.status = 'open') || ' ochiq, ' || count(*) filter (where d.status = 'closed') || ' yopilgan (tekshirilmagan), '
                                        || count(*) filter (where d.status = 'verified') || ' tekshirilgan; oxirgisi '
                                        || coalesce(to_char(max(d.day), 'DD.MM.YYYY'), '—')
                                   from public.cash_days d where d.desk = 'main')),
    (8, 'asosiy kassa hujjatlari', (select coalesce(string_agg(y.form || ' ' || y.status || ': ' || y.n, '; ' order by y.form, y.status), 'yo''q')
                                      from (select c.form, c.status, count(*) as n from public.cash_docs c where c.desk = 'main' group by 1, 2) y)),
    (9, 'sinov kassalari hujjatlari', (select count(*)::text from public.cash_docs c join public.cash_desks k on k.id = c.desk where k."isTest")),
    (10, 'davr suratlari', (select count(*) || ' ta' || coalesce('; oxirgisi ' || to_char(max(s."asOfDay"), 'DD.MM.YYYY'), '') from public.fin_snapshots s where s."asOfDay" is not null)),
    -- kassani to'xtatish va qayta ishga tushirish (ishga-tushirish §9) — summasiz
    (11, 'asosiy kassa: to''xtatish / qayta ishga tushirish',
         (select case when k."pausedAt" is not null then 'TO''XTATILGAN (' || to_char(k."pausedAt" at time zone 'Asia/Tashkent', 'DD.MM.YYYY') || ' dan)'
                           || case when k."restartDay" > coalesce((select max(d.day) from public.cash_days d where d.desk = k.id), k."restartDay" - 1)
                                   then '; qayta ishga tushirish tayyorlangan: ' || to_char(k."restartDay", 'DD.MM.YYYY') else '' end
                      when k."restartDay" > coalesce((select max(d.day) from public.cash_days d where d.desk = k.id), k."restartDay" - 1)
                        then 'qayta ishga tushadi: ' || to_char(k."restartDay", 'DD.MM.YYYY')
                      else 'ishlaydi' || coalesce('; oxirgi qayta ishga tushirish: ' || to_char(k."restartDay", 'DD.MM.YYYY'), '') end
            from public.cash_desks k where k.id = 'main')),
    (13, 'Z-hisobot tekshiruvi (reliz 63)', (select case when (x ->> 'on')::boolean then 'yoqilgan'
                                                         else 'VAQTINCHA O''CHIRILGAN (' || to_char((x ->> 'from')::date, 'DD.MM.YYYY') || ' kunidan)' end
                                               from app.kassa_z_check() x)),
    -- qa-5: 23-band izlari qaysi reliz va PostgreSQL versiyasida yozilgani; versiya boshqa bo'lsa — siyosat va cheklovlar solishtirilmagan
    (12, 'himoya mantig''i izi (23-band)',
         'reliz ' || :fp_rel || ', ' || (select count(*) from regexp_split_to_table(:'fp_want', E'\n') l where l ~ '^[a-z]+\|.+\|[0-9a-f]{16}$')
         || ' ta obyekt, PostgreSQL ' || :fp_pg
         || case when current_setting('server_version_num')::int / 10000 <> :fp_pg
                 then ' (bazada PostgreSQL ' || current_setting('server_version_num')::int / 10000 || ': siyosat va cheklovlar solishtirilmadi — verify-db.sh)'
                 else '' end)
  ) x(n, nima, qiymat)
 order by x.n;
select :err + (:'ERROR' = 'true')::int as err \gset

\else
\qecho '   «Kassa» moduli bu bazada o''rnatilmagan — 2–25-bandlar o''tkazib yuborildi.'
\endif

\pset tuples_only on
select case when :bad = 0 and :err = 0 then '✅ Kassa tekshiruvi: muammo topilmadi'
            else '!! Kassa tekshiruvi: ' || :bad || ' ta muammo qatori'
                 || case when :err > 0 then ', ' || :err || ' ta band bajarilmadi (yuqoridagi ERROR xabarlari)' else '' end
                 || ' — yuqoridagi «!!» bilan boshlangan qatorlarni ko''ring' end
       || case when :'has_kassa' = 't' then ' (modul relizi ' || :ver || ').' else ' (kassa moduli o''rnatilmagan).' end;
