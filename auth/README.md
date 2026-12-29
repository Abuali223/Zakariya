# Iqror — AUTH serveri (telefon + parol + OTP)

Telefon raqam (+998XXXXXXXXX) + parol bilan ro‘yxatdan o‘tish / kirish / parol tiklash. OTP (6 xonali SMS kod) orqali
telefon tasdiqlanadi. **SMS faqat O‘zbekiston raqamlariga** yuboriladi. **Maxfiy kalitlar faqat shu serverda.**

## Arxitektura (nega shunday)

- **Parol — Supabase Auth (bcrypt).** Biz parolni HECH QAYERDA saqlamaymiz/hash qilmaymiz.
  Har telefon uchun **sintetik email** yasaymiz: `998XXXXXXXXX@phone.iqroacademy.uz` va Supabase
  Auth’ga shu email + parol bilan yoziladi. Shunday qilib mavjud `sb/firebase-auth.js` shimi
  (signInWithPassword) qayta ishlatiladi — kam yangi kod, kam xato.
- **OTP — alohida qatlam (Eskiz SMS).** 6 xonali kod `otp_codes` jadvalida **HMAC hash** holida
  (ochiq emas), TTL ~3 daqiqa, 5 urinish, 60s qayta-yuborish, soatiga 5 ta. Kod to‘g‘ri bo‘lsa
  server qisqa muddatli imzolangan **ticket** beradi; ro‘yxatdan o‘tish/tiklash o‘sha ticket bilan
  yakunlanadi (OTP’ni chetlab bo‘lmaydi).
- **Rol server tomonда MAJBURLANADI.** Mijoz `staff` («Xodim») yoki `parent` («Ota-ona») yuboradi; boshqasi (admin,
  director, …) rad — «Noto‘g‘ri rol. Sahifani yangilang…». ESKI sahifa (brauzerda uzoq ochiq qolgan, «O‘qituvchi» tugmasi)
  `teacher` yuboradi — u ham `staff` sifatida qabul qilinadi. `staff` → `verified=false, status=pending` (admin
  tasdig‘ini kutadi; telefon bo‘yicha HR yozuviga avtomatik bog‘lanadi va tasdiqlash oynasida lavozimiga mos rol
  oldindan tanlanadi). `parent` → darhol faol.
- **service_role** (RLS chetlab) — foydalanuvchi yaratish/yangilash; **anon** — login (parol tekshiruvi).

## Endpointlar  (nginx `/authapi/*` → `127.0.0.1:8792`)

> ⚠️ Tashqi yo‘l **`/authapi/`** — chunki `/auth/` BAND (Supabase GoTrue, kong:8000). Port **8792**
> (8790 = to‘lov, 8791 = AI). Server yo‘lning oxirgi bo‘lagiga qarab marshrutlaydi.

| Metod | Yo‘l | Tana | Javob |
|---|---|---|---|
| POST | `/auth/request-otp` | `{phone, purpose:'register'|'reset'|'change_phone', jwt?, password?}` | `{ok, resendAfter, smsUncertain?, warning?}` yoki `{ok:false, smsFailed?, redirect?, error}` |
| POST | `/auth/verify-otp` | `{phone, purpose, code}` | `{ok, ticket}` |
| POST | `/auth/register` | `{ticket, password, firstName, lastName, role}` | `{ok, verified, pending, message}` |
| POST | `/auth/login` | `{phone, password}` | `{ok, access_token, refresh_token, role, verified}` yoki `{ok:false, status?:'blocked'|'pending', error}` |
| POST | `/auth/reset-confirm` | `{ticket, newPassword}` | `{ok, message}` |
| POST | `/auth/change-phone-confirm` | `{ticket}` | `{ok, message}` |
| POST | `/auth/sms-remind` | `{jwt, studentId, preview?}` | `{ok, preview?, name, phone, due, months, message}` / `{ok, sent}` / `{ok:false, already?, error}` |
| POST | `/auth/sms-remind-batch` | `{jwt, studentIds:[≤50], preview?}` | `{ok, results:[{studentId, status:'ready'\|'sent'\|'skipped'\|'failed', code, error, phone (niqoblangan)}], summary}` — «Qarzdorlar»da belgilanganlarga |
| POST | `/auth/sms-tpl-check` | `{jwt, texts:{new_invoice?, debt_reminder?, manual_remind?}}` | `{ok, eskiz:{ok,count,approved}, checks:{<tur>:{fit:true\|'partial'\|false\|null, templateIds, parts, unknownVars}}, templates}` — HECH NARSA yubormaydi |
| POST | `/auth/block-user` | `{jwt, uid}` (faqat FAOL direktor) | `{ok, already, prevRole, claims, sessions, message}` / `{ok:false, error}` + HTTP 401/403/400/404/409/502 |
| POST | `/auth/unblock-user` | `{jwt, uid}` (faqat FAOL direktor) | `{ok, already, role, status, claims, message}` / `{ok:false, error}` |
| POST | `/auth/tg-webhook` | Telegram update; sarlavha `X-Telegram-Bot-Api-Secret-Token` = `telegram.webhookSecret` | `{ok}`; sarlavha noto‘g‘ri — 401; takror `update_id` — `{ok, duplicate}` |
| POST | `/auth/tg-link-start` | `{jwt, kind?:'parent'\|'staff'}` (staff — faqat faol Direktor) | `{ok, url:'https://t.me/<bot>?start=<token>', expiresInSec}` — bir martalik, 10 daqiqa |
| POST | `/auth/tg-link-status` | `{jwt}` | `{ok, configured, bot, links:[{id, kind, status:'active'\|'blocked'\|'reverify', students, mismatch, verifiedAt}]}` |
| POST | `/auth/tg-unlink` | `{jwt, linkId?}` | `{ok, unlinked}` |
| POST | `/auth/tg-bot-status` | `{jwt}` (faqat FAOL direktor) | `{ok, connected, source:'admin'\|'config'\|null, bot, botName, connectedAt, webhook:{set, here, pending, lastError}, dbReady}` — kalitsiz |
| POST | `/auth/tg-bot-save` | `{jwt, token}` (faqat FAOL direktor) | `{ok, bot, botName, connectedAt, replaced, canJoinGroups}` — getMe + setWebhook + bazaga; kalit javobda YO‘Q; HTTP 400/401/403/502/500 |
| POST | `/auth/tg-bot-disconnect` | `{jwt}` (faqat FAOL direktor) | `{ok, already?, webhookRemoved, configBot}` |
| GET | `/auth/health` | — | `ok` (ommaviy, hech qanday ma'lumotsiz — tashqi kuzatuv uchun) |
| GET | `/auth/health/deep` | `Authorization: Bearer <direktor JWT>` | `{ok, at, checks:[{key, name, ok, info, at?, ms}]}`; anon 401, boshqa rol 403 |

Mijoz `login`/`register`dan keyin `supabase.auth.setSession({access_token, refresh_token})` chaqiradi
(seansni brauzerda o‘rnatadi).

## SMS kod yetib bormasa — aniq xato

Eskiz'ga so‘rov (~8 soniya muddat — `auth.otpSmsTimeoutMs`, standart 8000; javob baribir muddat + ≤2 s ichida qaytadi) natijasi
ikki xil bo‘ladi (`payments/sms.cjs`: `ambiguous` / `definitelyNotSent` — `sms_log`dagi `failed`/`unknown` bilan bir xil qoida):
- **SMS ANIQ ketmadi** — Eskiz rad etdi (4xx: shablon moderatsiyada, balans tugagan...), Eskiz'ga kirib/ulanib bo‘lmadi:
  `request-otp` → `{ok:false, smsFailed:true, error:'SMS yuborilmadi. Birozdan so‘ng qayta urinib ko‘ring yoki maktabga
  murojaat qiling.'}` (avval `{ok:true}` qaytib, odam kelmaydigan kodni kutardi). Kod yozuvi o‘chiriladi: bu urinish soatlik
  (telefon/IP) limitga va 60 s «qayta yuborish» kutishiga **sanalmaydi**, oldin yetib borgan kod amal qilaveradi; sayt «Qayta
  yuborish»ni darhol bosiladigan qiladi.
- **Natija NOANIQ** — Eskiz 5xx yoki id'siz javob berdi, so‘rov yetib borgandan keyin uzildi yoki muddat o‘tdi (SMS navbatga
  qo‘yilgan bo‘lishi mumkin): `{ok:true, smsUncertain:true, warning:'SMS kechikishi mumkin: …', resendAfter:60}` — kod FAOL
  (kechikib kelgan SMS'dagi kod ishlaydi), sayt kodni kiritish bosqichiga o‘tib sariq ogohlantirish ko‘rsatadi; urinish limitga
  va 60 s kutishga **sanaladi** — aks holda Eskiz sekinlashganda har so‘rov limitsiz haqiqiy SMS yuborardi (SMS-bombing, xarajat).
Kod avval «yuborilmoqda» holida yoziladi (tekshirib bo‘lmaydi) va Eskiz javobidan keyin faollashadi. Sinov rejimi (`sms.dryRun`)
o‘zgarmagan. ⚠️ Parol tiklashda Eskiz aniq rad etib turgan paytda mavjud raqam «SMS yuborilmadi», ro‘yxatda yo‘q raqam esa
«kod yuborildi» oladi — faqat nosozlik paytida.

**Bloklangan hisob** (`users.status='blocked'`): telefon+parol bilan kirishda GoTrue taqig‘i (`user_banned`) — «Hisobingiz
bloklangan. Administratorga murojaat qiling.» (urinish lockout'ga sanalmaydi; admin panelda email bilan kirishda ham shu matn);
parolni tiklash — SMS YUBORILMAYDI (ro‘yxatda yo‘q raqam kabi javob, pulli SMS behuda ketmaydi), oldin olingan tiklash kodi
bilan ham parol o‘zgarmaydi; telefon almashtirish — rad.

## Maktab Wi‑Fi'si — ishonchli IP (`auth.otpTrustedIps`)

Bir IP soatiga `otpMaxPerIpHour` (20) ta kod so‘ray oladi (SMS «pompalash»dan himoya). Maktabda ota-onalar bitta Wi‑Fi'dan
(bitta tashqi IP) ro‘yxatdan o‘tsa — 20 tadan keyin «Juda ko‘p so‘rov» chiqadi. Maktabning tashqi IP'sini ishonchli qiling:
```json
"auth": { "otpTrustedIps": ["203.0.113.7"], "otpMaxPerTrustedIpHour": 300 }
```
- Aniq IP yoki CIDR (`"203.0.113.0/28"`, IPv6 ham). Juda keng tarmoq (IPv4 /16 dan, IPv6 /32 dan keng) va yaroqsiz yozuv
  qabul qilinmaydi (serverni ishga tushirishda ogohlantirish). Telefon bo‘yicha limit (`otpMaxPerHour`, 5) O‘ZGARMAYDI.
- **Maktab IP'sini aniqlash:** maktab Wi‑Fi'siga ulangan telefon/kompyuterda `https://ifconfig.me` ni oching (yoki
  `curl -s https://ifconfig.me`) — chiqqan raqam. Yoki maktabda bir nechta ota-ona ro‘yxatdan o‘tgan soatdan keyin serverda:
  `sudo docker exec supabase-db psql -U postgres -d postgres -c "select ip, count(*) from public.otp_codes where \"createdAt\" > now() - interval '2 hours' group by ip order by 2 desc limit 5"`
  — eng ko‘p takrorlangan IP. Provayder IP'ni o‘zgartirsa (statik bo‘lmasa) — yangisini yozing; provayderdan statik IP so‘rash tavsiya etiladi.
- O‘zgartirgach: `sudo systemctl restart iqror-auth` (jurnalda: «ishonchli (maktab) IP yozuvlari: N ta»).
- Mijoz IP'si: so‘rov nginx'dan (127.0.0.1) kelsa — `X-Real-IP` (nginx `$remote_addr`) yoki `X-Forwarded-For`ning OXIRGI qiymati;
  to‘g‘ridan-to‘g‘ri ulanishda — soket manzili. Mijoz yozgan sarlavha limitni chetlab o‘tmaydi (`net.cjs`, `net.test.cjs`).
  nginx'da `proxy_set_header X-Real-IP $remote_addr; proxy_set_header X-Forwarded-For $remote_addr;` bo‘lishi shart
  (`migration/deploy/nginx.conf.example`) — aks holda hamma so‘rov bitta IP (127.0.0.1) bo‘lib ko‘rinadi.
- Login limiti (audit 2026-12-15) — telefon + IP bo‘yicha (15 daqiqada 10 xato) va telefon bo‘yicha umumiy (barcha IP’lardan 50 xato;
  «Xavfsizlik eslatmalari»ga qarang). Ishonchli IP ro‘yxati login limitiga ta’sir qilmaydi — bu sozlama faqat OTP uchun.

## Hisobni bloklash (ishdan bo‘shatish) — «Foydalanuvchilar» → «🚫 Bloklash»

«O‘chirish» faqat `users` qatorini o‘chiradi — kirish hisobi (auth) qoladi, odam telefon/parol bilan qayta kiradi. Ishdan ketgan
xodim yoki muammoli hisob uchun **Bloklash** (faqat FAOL direktor; tasdiq oynasi bilan):
1. GoTrue taqig‘i (`ban_duration: 876000h`) — yangi kirish va token yangilash yopiladi;
2. bazada (atomik, `public.user_block`): `users.role` olinadi (avvalgisi `blockedRole`ga), `status='blocked'`, `blockedAt/blockedBy`;
   RLS rol funksiyalari statusni tekshirmaydi — rol olinishi ochiq seansni ham DARHOL yopadi; kirish seanslari
   (`auth.sessions`, `auth.refresh_tokens`) o‘chiriladi; ota-ona bo‘lsa — FAOL `child_claims` → `revoked`;
3. o‘zini va oxirgi FAOL direktorni bloklash — rad; 2-bosqich bajarilmasa 1-bosqich orqaga qaytariladi (hech narsa o‘zgarmaydi).
«Blokdan chiqarish» — taqiq olinadi, rol `blockedRole`dan qaytadi (bloklangan paytda qo‘lda rol berilgan bo‘lsa — o‘sha),
shu bloklashda to‘xtatilgan farzand bog‘lanishlari qaytadi; rol tayinlanmagan yangi xodim — yana «kutmoqda». Hammasi
o‘zgarishlar tarixiga (change_log) direktor nomi bilan yoziladi.
- Bloklangan hisobning roli/holati FAQAT «Blokdan chiqarish» bilan o‘zgaradi: «Tahrirlash» oynasida saqlab bo‘lmaydi, eskirgan
  oyna (ro‘yxat bloklashdan oldin ochilgan) ham saqlay olmaydi — baza rad etadi (`trg_users_block_cols`, 42501).
  `blockedRole/blockedAt/blockedBy` va `status='blocked'` — faqat shu ikki RPC orqali.
- Bloklangan ota-ona muddati tugamagan seans (JWT, ≤1 soat) bilan ham farzand ma’lumotini ko‘rmaydi, farzand biriktira olmaydi
  (`claim_child` rad) va o‘z bog‘lanishini o‘chira olmaydi (`owns_child`/`owns_student_doc`/`has_active_child` statusni tekshiradi).
- **Eski usulda bloklangan** hisob (`status='blocked'`, lekin rol SAQLANGAN, taqiqsiz — oldingi versiyalardan) ro‘yxatda
  «eski usulda: rol saqlangan» deb ko‘rinadi: «🚫 To‘liq bloklash» uni to‘liq bloklaydi (rol → `blockedRole`, taqiq, seanslar).

**To‘liq o‘chirish** (masalan hisob egasining talabi bilan; qaytarib bo‘lmaydi) — serverda, email bo‘yicha (telefon hisobida
email — `998XXXXXXXXX@phone.iqroacademy.uz`). Avval kimligini tekshiring, so‘ng bitta tranzaksiyada:
```bash
E='998XXXXXXXXX@phone.iqroacademy.uz'   # o‘chiriladigan hisob (X — raqamlar; o‘zgartirilmasa hech narsa o‘chmaydi)
sudo docker exec -i supabase-db psql -U postgres -d postgres -X -v ON_ERROR_STOP=1 -v e="$E" <<'SQL'
select u.id, u.name, u.role, u.status from public.users u join auth.users a on a.id::text = u.id where lower(a.email) = lower(:'e');
begin;
create temp table del_uid on commit drop as select id::text as uid from auth.users where lower(email) = lower(:'e');
do $$ begin if (select count(*) from del_uid) <> 1 then raise exception 'Aniq bitta hisob topilmadi — hech narsa o''chirilmadi'; end if; end $$;
delete from public.child_claims where uid in (select uid from del_uid);
update public.staff    set "userUid" = '' where "userUid" in (select uid from del_uid);
update public.teachers set "userUid" = '' where "userUid" in (select uid from del_uid);
delete from public.users where id in (select uid from del_uid);
delete from auth.users  where id::text in (select uid from del_uid);
commit;
SQL
```
(Davomat, maosh, to‘lov tarixi o‘chirilmaydi — ular HR/moliya yozuvlari; o‘zgarishlar tarixida o‘chirish qayd etiladi.)

## «🩺 Tizim holati» — `GET /authapi/health/deep`

Faqat FAOL direktor JWT bilan (admin panel → Sozlamalar). Har tekshiruv ≤ 3 s, parallel: baza (`config` jadvalidan yengil
so‘rov), GoTrue (`/auth/v1/health`), Eskiz (kalit bormi va AMAL QILADIMI — Eskiz’ga kirib tasdiqlangan matnlar ro‘yxati
so‘raladi, `GET /api/user/templates`, SMS yuborilmaydi; `auth.health.eskizCheck: false` — faqat kalit borligi; balans — faqat
`auth.health.eskizBalance: true` bo‘lsa, `GET /api/user/get-limit`), to‘lov va AI serverlari (`127.0.0.1:8790/8791/health`), oxirgi muvaffaqiyatli onlayn to‘lov
(Click/Uzum — `payments` jadvalidan), oxirgi zaxira (`/var/log/iqror-backup.log` dagi oxirgi «backup OK»; 26 soatdan eski yoki
oxirgi urinish xato — qizil). Javobda kalit, token, parol, manzil, email, telefon YO‘Q. Sozlama (`auth.health`, ixtiyoriy):
`backupLog` (false — o‘chiq), `backupMaxAgeHours`, `payPort`/`aiPort` (0 — o‘chiq), `eskizCheck` (standart true), `eskizBalance`.

## Xavfsizlik eslatmalari

- Login xatosi **umumiy** (“Telefon yoki parol noto‘g‘ri”) — qaysi biri noto‘g‘riligini oshkor qilmaydi.
  Lockout (`auth_login_attempts`, audit 2026-12-15): **telefon + IP** bo‘yicha 15 daqiqada 10 xato (`loginMaxFails`,
  `loginLockMin`) → shu IP’dan vaqtincha blok — begona joydan ataylab kiritilgan xato parollar egasini hamma joydan
  bloklamaydi; telefon bo‘yicha **umumiy** chegara — barcha IP’lardan 50 xato (`loginMaxFailsPerPhone`, `loginMaxFails`dan kam
  bo‘lmaydi) → hamma uchun blok (ko‘p IP’dan parol tanlash; jurnalda «login: telefon bo‘yicha umumiy limit»). GoTrue javob
  bermasa yoki so‘rov chegarasiga yetsa (429, 5xx, tarmoq) — «Kirish xizmati vaqtincha band…», urinish sanalmaydi.
- **Telefon egasi** (audit 2026-12-15): `users.phone` ga faqat telefonning sintetik email’li auth hisobi qatori
  (`users.id = auth_uid_by_email('998…@phone.<domen>')`) egalik qiladi. Mijoz o‘z qatoriga telefon / `status` yoza olmaydi
  (`users_ins`, `users_upd` — `migration/reports-roles.sql`); oldin (tuzatishdan avval) o‘ziga begona telefon yozib qo‘ygan
  hisob qatori parol tiklashda topilmagandek (SMS yo‘q, parol o‘zgarmaydi), ro‘yxatdan o‘tishda — «boshqa hisobga yozilgan,
  maktab ma’muriyatiga murojaat qiling» (jurnalda «telefon boshqa hisob qatorida … users.id=…»). Login holat/rolni kirgan
  hisobning o‘z qatoridan (GoTrue seansidagi uid) oladi. Bunday qatorlarni topish (faqat o‘qiydi; domen — `auth.phoneEmailDomain`;
  `migration/deploy/server-1215.sh` 4-qadami xuddi shu so‘rovni bajarib, ro‘yxatni faqat egasiga o‘qiladigan faylga yozadi):
  ```bash
  sudo docker exec supabase-db psql -U postgres -d postgres -X -c "select u.id, u.name, u.role, u.status, u.phone, coalesce(a.email, '') as hisob_emaili, coalesce(public.auth_uid_by_email(u.phone || '@phone.iqroacademy.uz'), '') as telefon_egasi_id from public.users u left join auth.users a on a.id::text = u.id::text where coalesce(u.phone, '') ~ '^998[0-9]{9}\$' and coalesce(public.auth_uid_by_email(u.phone || '@phone.iqroacademy.uz'), '') <> u.id::text order by u.role, u.name"
  ```
  Ro‘yxatdagi hisob haqiqiy egasiniki emasligi aniq bo‘lsa — Direktor qarori bilan telefon tozalanadi:
  `update public.users set phone = null where id = '<id>';` (o‘zgarishlar tarixiga yoziladi).
- `reset` da **enumeration yo‘q**: raqam ro‘yxatda bo‘lmasa ham `ok` qaytadi (SMS yuborilmaydi).
- `register` da telefon band bo‘lsa — **ataylab** aniq xabar + `redirect:'login'` (spec talabi).
- **Yetim (squat) hisob**: kimdir sintetik email bilan to‘g‘ridan-to‘g‘ri hisob ochib qo‘ysa (users
  qatorisiz), haqiqiy egasi ro‘yxatdan o‘tganда server uni **o‘chirib qayta yaratadi** (`auth_uid_by_email`).
- **Telefon almashtirish** (`change_phone`): seans (`jwt`) yetmaydi — **joriy parol** ham kerak (server tekshiradi; hisobning kirish
  emaili bo‘yicha, telefon va eski email hisoblarida bir xil). Hisob bo‘yicha 15 daqiqada 5 xato parol (`changePhoneMaxFails`),
  soatiga 10 raqam (`changePhoneMaxPerHour`). Paroli yo‘q (faqat Google) hisob raqamini administrator o‘zgartiradi.
- **O‘chirilgan hisob**: `users` qatori yo‘q bo‘lsa login seans bermaydi (qaytadan ro‘yxatdan o‘tish ochiq); qatorni o‘chirish
  ochiq seanslarni ham yopadi (`migration/user-block.sql`).
- OTP chegaralari va kod qatori **bitta tranzaksiyada** (`public.otp_reserve`) — bir vaqtda kelgan so‘rovlar ham sanaladi.
- **OTP umumiy chegarasi** (audit 2026-12-15): butun tizim bo‘yicha soatiga 400 va sutkasiga 2000 kod (`otpMaxGlobalPerHour`,
  `otpMaxGlobalPerDay`; barcha maqsad — har SMS pulli). Oshsa — «SMS kod yuborish vaqtincha to‘xtatildi…» (SMS yo‘q) va jurnalda
  `⚠️ OTP UMUMIY LIMIT` (daqiqasiga ko‘pi bilan bir qator): `journalctl -u iqror-auth | grep 'UMUMIY LIMIT'`. Telefon (5/soat) va
  IP (20/soat, maktab IP’si — 300) limitlariga qo‘shimcha; maktab tadbirida ko‘p ro‘yxat kutilsa — chegarani oshiring.
- OTP kodi va parol **hech qachon** logga yozilmaydi (faqat DRY rejimда kod ko‘rinadi).
- Tarmoq darajasida: nginx `limit_req` `/authapi/` uchun (10 so‘rov/s, burst 20) va GoTrue’ning `/auth/v1/token` (parol bilan
  kirish), `/auth/v1/{signup,recover,otp,magiclink,resend,verify}` yo‘llari uchun IP bo‘yicha (audit 2026-12-15) —
  `migration/deploy/nginx.conf.example`. Sintetik email telefondan aniq, shuning uchun GoTrue’ga to‘g‘ridan-to‘g‘ri parol tanlash
  `/authapi/login` lockout’ini chetlab o‘tardi. Server o‘zi ham GoTrue’ga shu yo‘l bilan kirsa (`supabaseUrl` = `https://api…`) —
  `auth.gotrueUrl: "http://127.0.0.1:8000"` (Kong, nginx’siz; mijoz IP’si `X-Forwarded-For` bilan uzatiladi) yoki nginx
  namunasidagi `geo` ro‘yxatiga serverning tashqi IP’si. GoTrue’ning o‘z limiti uchun Supabase `docker-compose` (auth xizmati)
  muhitida `GOTRUE_RATE_LIMIT_HEADER: X-Forwarded-For` (nginx bu sarlavhani o‘zi qo‘yadi — mijoz soxtalashtira olmaydi) —
  `auth/DEPLOY.md`.

## Ishga tushirish

```bash
cd auth
cp config.example.json config.json      # to'ldiring (serviceRoleKey/anonKey/hmacSecret/eskiz)
npm ci                                    # package-lock.json dagi aniq versiyalar (serverda — deploy.sh o'zi o'rnatadi)
node index.cjs                            # 127.0.0.1:8792 da tinglaydi
npm test                                  # birlik testlar (tashqi xizmatsiz)
```

## Eskiz SMS shabloni — MUHIM

Eskiz yuborishdan oldin SMS matnini **moderatsiyadan** o‘tkazishni talab qiladi. `auth.otpTemplate`
(standart `IQROR Academy tasdiqlash kodi: {code}. Hech kimga bermang.`) ni Eskiz kabinetida tasdiqlang,
aks holda kodlar yuborilmaydi. `{code}` — 6 xonali kod bilan almashadi.

**Eskiz nimani solishtiradi.** Har bir SMS siz kabinetga yuborgan **asl matn** bilan emas, moderator tasdiqlagan
**naqsh** (`template`) bilan solishtiriladi. Naqshda o‘zgaruvchi joylar: `%w` — 1 so‘z, `%d` — 1 son (`5800000`,
`09.2026`), `%w{1,4}` — 1–4 so‘z. Masalan asl matn `Eslatma: {name} uchun {month} oy to'lovi …` bo‘lsa, naqsh
`Eslatma: %w uchun %w oy to'lovi …` bo‘lishi mumkin — unda `Aliyeva Malika` (2 so‘z), `09.2026, 10.2026` (2 bo‘lak),
`5 800 000` (3 bo‘lak) sig‘maydi va Eskiz «Этот смс текст еще не прошел модерацию» deb rad etadi (matn hali
moderatsiyada bo‘lsa ham xuddi shu xato). O‘zgarmas qism esa harfma-harf bir xil bo‘lishi kerak (`'` va `‘` — har xil belgi).

**Tizim buni o‘zi hal qiladi:**
- o‘zgaruvchilar BITTA so‘z qilib yoziladi: summa `5800000`, oylar `09.2026` / `09.2026,10.2026` / `08.2026-10.2026`
  (oraliq — faqat KETMA-KET oylar uchun; uzilish bo‘lsa vergul bilan: `05.2026,06.2026,08.2026-10.2026` — to‘langan oy qarzdek
  ko‘rinmaydi);
- Eskiz’dagi naqshlar o‘qiladi (`GET /api/user/templates`; «Eslatma» — 10 daqiqa kesh; yangilab bo‘lmasa yoki Eskiz
  5 soniyada javob bermasa — oxirgi muvaffaqiyatli ro‘yxat bilan davom etadi; `sms.dryRun` sinov rejimida ham o‘qiladi —
  sinov matni haqiqiy matn bilan bir xil) va ism naqshga sig‘adigan shaklda olinadi: to‘liq → «Familiya Ism» → «Ism» → «Familiya»;
- admin tasdiq oynasida aynan yuboriladigan matn ko‘rinadi; ism qisqartirilgan bo‘lsa — izoh; matn hech bir tasdiqlangan
  naqshga mos kelmasa — ⚠️ ogohlantirish (SMS baribir urinib ko‘riladi — yakuniy hakam Eskiz’ning o‘zi).

**Tekshiruv (hech narsa yubormaydi):**
```bash
cd ~/iqror-repo/payments && sudo $(which node) eskiz-shablon.cjs   # ikkala sozlamani o'zi topadi (sudo — pastga qarang)
sudo $(which node) eskiz-shablon.cjs --config /opt/iqror/auth/config.json --config ./config.json   # aniq fayllar
node eskiz-shablon.cjs --name "Aliyeva Malika" --months 2026-09,2026-10 --due 5800000
```
Har SMS turi o‘zini **yuboradigan** jarayon sozlamasidan tekshiriladi: «Eslatma» va OTP — auth serveri
(`/opt/iqror/auth/config.json`, bo‘lmasa `../auth/config.json`), avtomatik qarz va yangi faktura — `sms-worker`
(`./config.json`, bo‘lmasa `/opt/iqror/payments/config.json`). Har tur uchun BIRINCHI mavjud fayl jonli hisoblanadi:
unda Eskiz kaliti yo‘q / to‘ldirilmagan bo‘lsa — boshqa faylga o‘tilmaydi, qator «⚪ TEKSHIRILMADI» (bu jarayon SMS yubora
olmaydi). Ikkala sozlama alohida login qilinadi (email bir xil, parol boshqa bo‘lsa ham). `/opt/iqror/auth/config.json` faqat egasiga o‘qilsa
(0600) — `sudo` bilan ishga tushiring (aks holda «Eslatma»/OTP qatori «⚪ TEKSHIRILMADI» bo‘ladi). `--config`
(`--config=YO‘L`, bir necha marta) berilsa — faqat o‘sha fayllar (turi ichidan aniqlanadi: `auth` bo‘limi bor — auth
serveri); nisbiy yo‘l joriy papkaga nisbatan.

Natija: Eskiz’dagi har bir matn holati (Servis / Moderatsiyada / Rad etilgan) va naqshi; tizimning har SMS turi
(«Eslatma», avtomatik qarz, yangi faktura, OTP) mos-mos emasligi — **5 xil** ism/oy/summa/kod bilan, jumladan 1 so‘zli
ism (moderator misolni so‘zma-so‘z tasdiqlagan, faqat ba’zi joylarni o‘zgaruvchi qilgan yoki ism uchun «%w %w» — aniq
2 so‘z — yozgan bo‘lsa ham ushlanadi: aks holda faqat o‘sha misol o‘tib, haqiqiy SMS’lar rad etilardi);
mos bo‘lmasa — aniq sababi (moderatsiyada / rad etilgan / so‘zma-so‘z tasdiqlangan / qaysi o‘zgaruvchi necha so‘z /
qaysi belgi farq qiladi va qaysi FAYLda tuzatish kerak) va nima qilish kerakligi. HAQIQIY misol bilan yuborilgan,
hali moderatsiyadagi matn ham taniladi (maslahat — kutish, qayta yuborish emas). OTP qatori ✅ bo‘lishi kerak (ro‘yxat
kodi SMS’i yetib borayotgan bo‘lsa) — bu tekshiruvning o‘zi to‘g‘ri ishlayotganini ko‘rsatadi. Chiqish kodi: 0 — hammasi
mos, 2 — mos emas yoki tekshirilmagan tur bor, 1 — sozlama/ulanish xatosi (sozlama fayli matni, jumladan buzilgan
JSON xabari, hech qachon chiqarilmaydi; `config.example.json`dagi to‘ldirilmagan kalitlar qabul qilinmaydi).

**Eskiz’ga matn yuborish:** `{name}` kabi belgilar bilan EMAS, HAQIQIY misol bilan yuboring (moderator o‘zgaruvchi
joylarni misoldan aniqlaydi) va izohda yozing: ism — 1–4 so‘z, oy — 1 so‘z, summa — 1 son (bu joylar har SMS’da
o‘zgaradi). Masalan:
```
Eslatma: Aliyeva Malika uchun 09.2026,10.2026 oy to'lovi hali yopilmagan (qarz: 5800000 so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy
```

## Qarzdorga SMS eslatma («Moliya» → «Qarzdorlar» → «Eslatma») — `sms-remind.cjs`

Admin panelda tugma bosilganda: avval **ko‘rib chiqish** (`preview:true` — hech narsa yuborilmaydi), admin
oynada o‘quvchi, telefon, qarz, oylar va SMS matnini ko‘rib tasdiqlaydi, keyin yuboriladi.
- **Ruxsat:** faqat FAOL `director` / `finance_mgr` (`sms.remindRoles` bilan o‘zgartiriladi) — JWT + `users` jadvali.
- **Tinch soat:** `sms.sendHours` (shu `auth/config.json`da; standart `[9, 20]` — Toshkent 09:00–19:59). Oraliqdan tashqarida
  «Eslatma» rad etiladi (sababi oynada yoziladi). Avtomatik SMS (`payments/config.json` → `sms.sendHours`) alohida
  o‘qiladi — ikkalasini bir xil qo‘ying. `false` — cheklovsiz (tavsiya etilmaydi).
- **Bugun shu raqamga boshqa SMS ketgan bo‘lsa** (yangi faktura, aka-uka eslatmasi) — bloklanmaydi, tasdiq oynasida
  ogohlantiriladi (`phoneToday`).
- **Qarz serverda** hisoblanadi (`invoices`, joriy Toshkent oyigacha; bekor/qaytarilgan/to‘langan — 0) — «Qarzdorlar»
  kartasi bilan bir xil qoida. Telefon: `student_private.parentPhone` (yaroqsiz bo‘lsa `parentPhone2`).
- **O‘quvchi:** bosilgan kalit bitta o‘quvchiga mos bo‘lishi shart (ID to‘qnashuvida — rad, SMS boshqa oilaga ketmasin);
  qarz o‘quvchining barcha kalitlaridagi (studentId + eski hujjat id) fakturalardan, qulf — kanonik kalit bilan.
- **Takror yo‘q:** bir o‘quvchiga **kuniga bitta** (`sms_log` id `remind__<kanonik kalit>__<YYYY-MM-DD>`, atomik claim;
  parallel bosishda ham bitta SMS). Eskiz **aniq rad etsa** shu kuni `remindMaxRetries` (3) martagacha qayta urinish;
  natija **noaniq** bo‘lsa (tarmoq xatosi/timeout — `unknown`, yoki jarayon uzilgan — `sending`) — bugun qayta
  yuborilmaydi. Limit: foydalanuvchiga soatiga `remindMaxPerHour` (60), maktabga kuniga `remindMaxPerDay` (500);
  `0` — eslatma o‘chirilgan; `remindRoles: []` — hech kim. Limit claim’dan keyin ham qayta sanaladi (parallel so‘rovlar
  oshib keta olmaydi). Avtomatik `sms-worker` shu kuni qo‘lda eslatma olgan (yoki olayotgan) o‘quvchini o‘tkazadi.
- **Matn:** `sms.templates.remind` → `sms.templates.debt` → standart:
  `Eslatma: {name} uchun {month} oy to'lovi hali yopilmagan (qarz: {due} so'm). Iltimos, to'lovni amalga oshiring. IQROR Academy`
  (`{month}` — qarzdor oylar bitta so‘z: `09.2026,10.2026`, ketma-ket 3+ oy `08.2026-10.2026`, uzilish bilan
  `05.2026,06.2026,08.2026-10.2026`; `{due}` — `5800000`). ⚠️ Bu matn ham Eskiz kabinetida **shablon sifatida tasdiqlangan** bo‘lishi shart — aks holda Eskiz rad
  etadi va admin panel shuni aniq aytadi (yuqoridagi «Eskiz SMS shabloni»: naqsh, ism moslash, `node eskiz-shablon.cjs`).
- `sms.dryRun: true` bo‘lsa — SMS ketmaydi, admin «SINOV rejimi» xabarini ko‘radi (jurnalga yozilmaydi); Eskiz naqshlari
  baribir o‘qiladi (faqat GET) — sinovdagi matn va ⚠️ ogohlantirish haqiqiy yuborishdagidek.

## «Xabarnomalar» sozlamasi (D3) — `notify_settings`
- **Qo‘lda «Eslatma»** (`sms-remind`, `sms-remind-batch`) har so‘rovda `notify_settings`ni o‘qiydi: «Qo‘lda eslatma» o‘chirilgan
  bo‘lsa — yuborilmaydi (`code:'off'`); matn — «Qo‘lda eslatma» faol matni → «Qarz eslatmasi» faol matni → `sms.templates.remind`
  → `sms.templates.debt` → standart; tinch soat — «Qo‘lda eslatma» soatlari → umumiy soatlar → `sms.sendHours`. Sozlamani o‘qib
  bo‘lmasa (jadval hali yo‘q / baza xatosi) — `config.json` bilan ishlaydi (avvalgidek).
- **Ommaviy eslatma** (`sms-remind-batch`): ko‘pi bilan 50 ta o‘quvchi, navbatma-navbat, har biriga `sms-remind`ning AYNAN o‘sha
  qoidalari (kuniga 1, soatlik/kunlik limit, tinch soat, faqat +998). Umumiy to‘siq (tinch soat, o‘chirilgan, limit) — birinchisidan
  keyin qolganlari shu sabab bilan o‘tkaziladi. Vaqt chegarasi `sms.remindBatchBudgetMs` (standart 40 000 ms) — oshsa qolganlari
  «vaqt tugadi» (qayta yuborish xavfsiz). Natijada telefon niqoblangan (`+998 90 *** ** 67`).
- **Shablon tekshiruvi** (`sms-tpl-check`): faqat FAOL Direktor yoki Direktor tayinlagan muharrir (`notify_settings` 'general'
  `.editors`). Eskiz shablonlari ro‘yxati (60 s kesh) bilan har matn bir nechta har xil namuna qiymat bilan solishtiriladi
  (`payments/eskiz-template.cjs` — worker va «Eslatma» shu qoida bilan yig‘adi). Eskiz kaliti yo‘q / o‘qilmasa — `fit:null`.

## Chat tozalashi — `chat-cleanup.cjs`
- Auth xizmati ichida har soatda ishlaydi: 30-iyun tugagach (1-iyul 00:00, Toshkent) undan oldingi chat xabarlari va `chat` bucket fayllari
  o‘chiriladi; xizmat o‘sha paytda o‘chiq bo‘lsa — keyingi yoqilishida. Qoida bazada: `migration/chat.sql` → `chat_purge_paths`, `chat_purge_commit`.
- Ko‘rish (hech narsa o‘chirmaydi): `node chat-cleanup.cjs --dry`. O‘chirib turish: `config.json` → `"chatCleanup": false`.
- Sinov: `node auth/chat-cleanup.test.cjs`, `migration/test-chat.sql`.

## Telegram bot (D4) — `telegram-bot.cjs`, `tg-daily.cjs`, `tg-setup.cjs`
Ota-onaga xabar Telegram orqali — **raqami maktabdagi o‘quvchi kartasidagi raqam bilan bir xilligi tasdiqlangandan keyin**.
- **Ulanish:** kabinet «📨 Telegram» → «Telegramni ulash» → bir martalik havola (`t.me/<bot>?start=<token>`, 10 daqiqa; bazada
  faqat HMAC xeshi) → botda rozilik matni («✅ Roziman») → «📱 Raqamni ulashish» (o‘z kontakti: `contact.user_id === from.id`,
  forward/boshqaning kontakti rad etiladi; faqat shaxsiy chat) → raqam farzand kartasidagi `parentPhone` / `parentPhone2` bilan
  mos bo‘lsa — «✅ Ulandi: <ism>»; mos bo‘lmasa — «maktabga murojaat qiling» (token ishlatilgan bo‘ladi). Bot guruhga qo‘shilsa —
  darhol chiqib ketadi; botni bloklagan ota-ona — `blocked` (xabarlar SMS’ga qaytadi). `/stop` — uzish, `/sozlamalar` — xabar turlari.
- **Kimga yuboriladi** — bitta qoida bazada (`app.tg_recipients`, `migration/telegram.sql`): faol bog‘lanish, 365 kun ichida
  tasdiqlangan, kabinet hisobi faol, farzand bog‘lanishi faol va bog‘lanishdagi raqam **hozirgi** karta raqami. Karta raqami
  o‘zgarsa — o‘sha farzand bo‘yicha xabar darhol to‘xtaydi (kabinetda «Qayta tasdiqlash kerak»); bir yilda bir marta ham.
- **Kanal:** `payments/sms-worker.cjs` avval Telegram, yetkazilmasa SMS (faqat +998, tinch soat, kuniga 1 SMS). Bitta xabar —
  `sms_log`da bitta qator (`channel`: `telegram` / `sms`). «To‘lov qabul qilindi» va sinf e’lonlari — `notify_queue` (baza trigger
  yozadi) orqali; tur «Xabarnomalar» → «📨 Telegram»da yoqiladi (standart O‘CHIQ).
- **Direktorga kunlik hisobot** (`tg-daily.cjs`): Direktor admin «Xabarnomalar» → «📨 Telegram» → «Telegramni ulash (kunlik
  hisobot)» bilan o‘z hisobidan ulanadi (raqami hisobidagi telefon bilan mos bo‘lishi kerak, hisobda telefon bo‘lsa).
  Kunlar va soat — o‘sha yerda; bir kunda bir marta.
- **Kassa xabarlari** (moliya reliz 61; `tg-daily.cjs` → `runKassa`, o‘sha cron, o‘sha qabul qiluvchilar, «Kunlik hisobot» yoqilgan
  bo‘lsa): kassa kuni yopilganda — kun yakuni (bir kunga va bog‘lanishga bir marta, `sms_log` `kassa_close__<kun>__<bog‘lanish>`;
  qayta ochilib yopilgan kun — yangi xabar), oyning 1–3 kunlari soat «hourFrom»dan keyin — o‘tgan oy kassa hisoboti (RP-23)
  jamlari (`kassa_month__<YYYY-MM>__<bog‘lanish>`). Sinov kassasi va ochiq kun — xabarsiz; manba — `kassa_month_report` (server
  61-relizdan eski bo‘lsa — jim o‘tkaziladi). `--dry` — hech narsa yozmaydi va yubormaydi. Sinov: `node auth/tg-daily.test.cjs`.

**O‘rnatish (bir marta, deploydan keyin):**
1. Telegram’da @BotFather → `/newbot` (nom, masalan *IQROR Academy*), so‘ng `/setjoingroups` → **Disable** (guruhga qo‘shib
   bo‘lmasin). Bot kalitini (token) **hech kimga yubormang** — faqat admin panel «Sozlamalar» → «🤖 Telegram bot»ga qo‘ying.
2. Admin panel → «Sozlamalar» → «🤖 Telegram bot» (faqat Direktor): kalitni qo‘yib «Saqlash va ulash». Server kalitni Telegram’da
   tekshiradi (getMe), yangi tasodifiy maxfiy satr bilan webhook o‘rnatadi (`telegram.publicUrl`, standart
   `https://iqroacademy.uz/authapi/tg-webhook`) va kalitni `public.tg_bot_config` jadvaliga yozadi (`migration/tg-bot-config.sql`:
   uni FAQAT service_role o‘qiydi — anon / authenticated, Direktor ham, ko‘ra olmaydi). Kalit brauzerga, sahifaga, API javobiga
   va logga chiqmaydi; panel faqat «ulangan: @bot» holatini ko‘rsatadi (almashtirish / uzish mumkin). Auth-server qayta
   ishga tushirilmasdan yangi botga o‘tadi; cron ishchilari (sms-worker, tg-daily) har safar bazadan o‘qiydi.
   Botni almashtirsangiz — eski botga ulangan ota-onalar va Direktor Telegram’ni qayta ulashi kerak.
   *Eski usul ham ishlaydi:* `auth/config.json` → `telegram` bloki (`botToken`, `webhookSecret`, …; `config.example.json`) +
   `node tg-setup.cjs --set`. Bazada bot bo‘lsa — u ustun (`server/tg-config.cjs`).
3. Holatni tekshirish: panelning o‘zi (webhook, oxirgi xato) yoki `cd /opt/iqror/auth && node tg-setup.cjs`.
4. Kunlik hisobot cron’i: `bash ~/iqror-repo/auth/install-tg-cron.sh` (xavfsiz — «Kunlik hisobot» yoqilmaguncha yubormaydi).
5. SMS ishchisi bot kalitini avval bazadan (`tg_bot_config`), bo‘lmasa `payments/config.json` / `../auth/config.json`dagi
   `telegram` blokidan oladi (qolgan sozlamalar — `perSecond`, `timeoutMs` — doim config’dan).
6. Admin «Xabarnomalar» → «📨 Telegram»: kerakli turlarni yoqing; ota-onalarga kabinetdagi «Telegramni ulash»ni ayting.

## Telefon raqamlari: SMS faqat O‘zbekiston raqamlariga

Raqam qoidasi — `server/phone.cjs` (brauzer `sb/auth-api.js` va `admin.html` da AYNAN shu blok; `phone.test.cjs` tekshiradi):
- O‘zbekiston: `+998 90 123 45 67`, `998901234567`, `901234567` (9 xonali — faqat `+`siz) → kanonik `998901234567`.
- Chet el raqami (`+7 903 157 11 24`, `+48 789 706 619` — faqat `+` yoki `00` bilan) — **ma’lumot sifatida to‘g‘ri**
  (o‘quvchi kartasi, «⚠️ Sifat» xato demaydi), lekin unga **SMS yuborilmaydi** (maktab qoidasi):
  - OTP (`request-otp`: ro‘yxat / parol tiklash / telefon almashtirish) chet el raqami uchun darhol rad etiladi:
    «SMS kod faqat O‘zbekiston raqamlariga yuboriladi… yoki «Email yoki Google bilan» kiring» (bazaga qaralmaydi —
    enumeration yo‘q); brauzer ham shu xabarni ko‘rsatadi;
  - «Eslatma» (`sms-remind`) va avtomatik `sms-worker` faqat O‘zbekiston raqamini oladi (ota chet el raqami bo‘lsa —
    onaning O‘zbekiston raqami); O‘zbekiston raqami umuman bo‘lmasa — SMS yo‘q, sababi aytiladi;
  - `payments/sms.cjs` `send()` chet el raqamiga Eskiz’ga so‘rov yubormaydi (`bad_phone:intl`).
- Kiritish maskasi raqamlarni hech qachon tashlab yubormaydi (ortiqcha raqam ko‘rinadi, raqam yaroqsiz bo‘ladi) —
  `+998 ` ortidan yozilgan boshqa raqam begona odamning O‘zbekiston raqamiga aylanib, kod unga ketmaydi.
- Maydon `sb/auth-api.js` → `bindPhoneInput` bilan ulanadi: o‘rtadagi tuzatishda kursor joyida qoladi (raqamlar tartibi
  buzilib, boshqa yaroqli raqamga kod ketmaydi); to‘liq raqam nusxa qilib qo‘yilsa (ko‘rinmas belgilar bilan ham) — maydon
  shu raqam bilan almashtiriladi; `+998 ` ortidan yana `998…` yozilsa — aniq maslahat (`phoneHint`).

## config.json (maxfiy — gitga tushmaydi)

`serviceRoleKey`, `anonKey`, `auth.hmacSecret`, `sms.eskizEmail/eskizPassword`, `telegram.botToken`, `telegram.webhookSecret` —
barchasi MAXFIY (repoga, chatga, skrinshotga tushmasin).
`hmacSecret` ni yangilash eski ticketlar/OTP’larni bekor qiladi (xavfsiz, lekin faol oqimlar uziladi).
