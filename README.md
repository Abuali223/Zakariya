# Iqror Academy — veb-platforma

**Iqror Academy** — IT va MED (tibbiyot) yo‘nalishlarida chuqurlashtirilgan ta'lim
beruvchi zamonaviy maktabning rasmiy veb-platformasi: ochiq sayt, admin panel,
ota-ona kabineti, o‘qituvchilar tanlovi imtihoni va backend xizmatlari.
Ikki tilli (o‘zbek / rus).

🔗 **Sayt:** https://iqroacademy.uz

## 📄 Sahifalar

| Fayl | Tavsif |
|------|--------|
| `index.html` | **Asosiy sayt** — mustaqil (self-contained) landing sahifa: hero, yo‘nalishlar, o‘quvchi natijalari (reyting + ID qidiruv), o‘qituvchilar, yutuqlar, galereya, narxlar, FAQ, aloqa/ariza formasi, **ota-ona kabineti** (davomat, monitoring, to‘lovlar, dars jadvali, uy vazifalari — har biri «Bajardi / Bajarmadi» va bajarilish foizi, choraklik xarakteristika, **avtobus kuzatuvi**) va AI chatbot. |
| `admin.html` | **Admin panel** — o‘quvchilar/o‘qituvchilar CRUD, davomat, uy vazifalari (har o‘quvchi «Bajardi / Bajarmadi»; maktabda baho qo‘yilmaydi — ball faqat monitoringda), monitoring, xarakteristika, to‘lovlar, arizalar, import (Excel/CSV/Google Sheets), ma'lumotnoma (transkript) chop etish. Rollar: admin, zavuch, kurator, sinf rahbari, fan o‘qituvchisi, moliya, kassir. |
| `imtihon.html` | **O‘qituvchilar tanlovi** — nomzodlar uchun imtihon sahifasi (savollar KaTeX bilan; javoblarni direktor qo‘lda baholaydi). |
| `oquv-platforma.html` | O‘quvchilar uchun oflayn o‘quv platformasi (darslar, SRS kartochkalar, testlar, AI murabbiy) — IT va tibbiyot bo‘yicha. |
| `haydovchi.html` | **Avtobus haydovchisi** — maxfiy havola orqali (login yo‘q) joylashuvni ulashish sahifasi. |
| `verify.html` | O‘quvchi profili / hujjat haqiqiyligini tekshirish sahifasi. |
| `prezentatsiya.html` | Maktab taqdimoti (slaydlar). |
| `taqdimot.html` | Tizim taqdimoti (animatsiyali — imkoniyatlar sharhi). |
| `manifest.json`, `sw.js`, `icon-192.png`, `icon-512.png` | PWA (o‘rnatiladigan ilova + network-first service worker). |
| `vendor/` | O‘z-o‘zida joylashgan kutubxonalar: KaTeX (matematik formulalar), SheetJS (`xlsx`), jsPDF (PDF) va DejaVu Sans Condensed shrifti (PDF matni). |
| `assets/`, `uploads/` | Logotip va rasm resurslari. |

## 🗄️ Backend — mustaqil (self-hosted) Supabase

Loyiha **o‘z serverida** ishlaydi (ilgari Firebase'da edi — endi to‘liq
Supabase/PostgreSQL'ga ko‘chirilgan):

- **Nginx** — statik saytni (`/var/www/iqror`) uzatadi.
- **Supabase (PostgreSQL)** — barcha ma'lumotlar (o‘quvchilar, uy vazifasi belgilari, monitoring, davomat,
  to‘lovlar, xarakteristika, arizalar, avtobus…). Ruxsatlar — **RLS** (Row Level
  Security) siyosatlari: `migration/*.sql`.
- **Supabase Storage** — rasmlar; ruxsatlar `migration/storage-rls.sql`.
- **`/sb` shim** — sahifalar Firebase SDK importlarini `/sb` shimga yozadi
  (`sb/firebase-*.js`), u Firebase shaklidagi API'ni Supabase ustida bajaradi.
  Shu sabab frontend kodni deyarli o‘zgartirmasdan ko‘chirildi.

## 🧩 Backend xizmatlari (mustaqil Node servislari)

| Papka | Vazifa |
|-------|--------|
| `server/` | Supabase Admin SDK shimi (`sb-admin.js`) + backend yordamchilari — Node servislari shu orqali bazaga ulanadi. |
| `ai-assistant/` | AI yordamchi serveri — Claude API orqali chatbot, oylik xulosa, xavf tahlili. |
| `payments/index.cjs` (`/hik`) | Yuz-terminal (Hikvision) hodisalari → `staff_checkins` (xodim + o‘quvchi). O‘quvchi davomati: kurator «Davomat»da kamera ko‘rganlar avtomatik «Keldi» bo‘lib turadi (`class_arrivals`). (Eski `camera-bridge/` olib tashlangan.) |
| `payments/` | To‘lov provayderlari (Click; Uzum — kelishuv tayyor bo‘lguncha qo‘lda kiritiladi) webhook serveri + xabarnoma ishchisi (`sms-worker.cjs auto`: avval Telegram, yetkazilmasa SMS; sozlama — admin «Xabarnomalar»). |
| `auth/` | Telefon + parol + OTP auth serveri, «Eslatma» SMS, hisobni bloklash, «🩺 Tizim holati», **Telegram bot** (`telegram-bot.cjs`: ota-ona raqami kartadagi raqam bilan tasdiqlanib ulanadi) va Direktorga kunlik hisobot (`tg-daily.cjs`). |
| `sheets/` | **Google Sheets'ga avtomatik yozish** (`iqror-sheets`, ixtiyoriy): o‘quvchilar, oylik to‘lovlar, to‘lovlar, qarzdorlik, oylik hisobot, xarajatlar, qaytarishlar — har o‘zgarish bir necha soniyada jadvalda (faqat platforma → jadval). O‘rnatish: `sheets/README.md`. |

Har bir xizmatning maxfiy sozlamalari (`config.json`, kalitlar) va `sb/sb-config.js`
`.gitignore` bilan himoyalangan — repozitoriyaga qo‘shilmaydi.

## 🚀 Deploy

To‘liq deploy (tavsiya) — oldindan tekshiruv + zaxiralar + deploy + keyingi tekshiruvlar, bitta buyruq
(serverda, sudo‘siz):

```bash
cd ~/iqror-repo && git fetch origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- deploy.sh migration && bash migration/deploy/full-deploy.sh
```

Faqat deploy (zaxirasiz): `bash deploy.sh` — git'dan kodni oladi, idempotent SQL migratsiyalarni (`migration/`,
bitta tranzaksiyada) qo‘llaydi, `/sb` shimlarni va sahifalarni `/var/www/iqror` ga, server kodini xizmatlar papkasiga
(`/opt/iqror`) joylaydi, xizmatlarni qayta ishga tushiradi va bazani kanonik holat bilan solishtiradi.
`config.json` va `sb/sb-config.js` ga tegmaydi. Batafsil (xato bo‘lsa nima qilish, orqaga qaytarish):
`migration/deploy/README.md` → «To'liq deploy».
