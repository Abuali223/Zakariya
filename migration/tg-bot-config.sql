\if :{?iqror_chain}
\else
\set ON_ERROR_STOP on
do $iqror_guard$ begin raise exception 'iqror: tg-bot-config.sql ALOHIDA ishga tushirilmaydi — zanjirdagi keyingi fayllar uni qayta belgilaydi (alohida ishlatilsa xavfsizlik/moliya qoidalari ESKI holatga qaytadi)' using hint = 'Butun zanjir: bash ~/iqror-repo/deploy.sh  (eski deploy.sh bo''lsa avval: cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash deploy.sh). Qo''lda: bash ~/iqror-repo/migration/chain.sh | sudo docker exec -i supabase-db psql -U postgres -d postgres -q'; end $iqror_guard$;
\quit
\endif
-- =====================================================================
-- tg-bot-config.sql — Telegram BOT KALITI admin paneldan («Sozlamalar» → «🤖 Telegram bot» → kalitni kiritib «Saqlash va ulash»).
--   Kalit (botToken) va webhook maxfiy satri FAQAT shu jadvalda va FAQAT server (service_role) o'qiydi / yozadi:
--     * anon / authenticated (Direktor ham) — jadvalga HECH QANDAY huquq yo'q (RLS yoqilgan, policy yo'q, grant olingan);
--     * yozish — faqat auth-server (auth/tg-bot-admin.cjs, POST /authapi/tg-bot-save): Direktor JWT'si tekshiriladi, kalit
--       Telegram getMe bilan sinaladi, webhook o'rnatiladi, so'ng service_role bilan yoziladi;
--     * brauzerga faqat «ulangan: @bot_nomi», ulangan vaqt va webhook holati qaytadi — kalitning o'zi HECH QACHON qaytmaydi.
--   O'quvchilar: auth-server (bot webhook / havola), payments/sms-worker.cjs, auth/tg-daily.cjs — server/tg-config.cjs orqali
--     (bu jadvaldagi kalit bo'lsa — u, bo'lmasa — avvalgidek config.json → telegram.botToken).
--   Bitta qator: id = 'main'.
-- Idempotent — QAYTA ishga tushirishga xavfsiz. (ALOHIDA ishga tushirilmaydi — faqat butun zanjir ichida.)
-- =====================================================================
create table if not exists public.tg_bot_config (
  id              text primary key default 'main',
  "botToken"      text,                 -- MAXFIY (Bot API kaliti, @BotFather)
  "webhookSecret" text,                 -- MAXFIY (setWebhook secret_token — har saqlashda yangi tasodifiy satr)
  "botId"         bigint,
  "botUsername"   text,
  "botName"       text,
  "connectedAt"   timestamptz,
  "connectedBy"   text,                 -- users.id (Direktor)
  "updatedAt"     timestamptz not null default now()
);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'tg_bot_config_id_chk') then
    alter table public.tg_bot_config add constraint tg_bot_config_id_chk check (id = 'main');
  end if;
end $$;
alter table public.tg_bot_config enable row level security;
revoke all on public.tg_bot_config from public, anon, authenticated;
grant all on public.tg_bot_config to service_role;
