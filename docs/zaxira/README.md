# Tashqi shifrlangan nusxa — o'rnatish, himoya, mashq

Maqsad: server butunlay yo'qolsa yoki uni begona egallab hammasini o'chirsa ham, sayt va ma'lumotlar qaytsin. Bu yerda sir yo'q va bo'lmasin.

| Bo'lak | Qayerda ishlaydi | Nima qiladi |
|---|---|---|
| `migration/deploy/offsite.sh` | server | kuniga 3 marta bazani, faqat YANGI rasm-fayllarni va (o'zgargan bo'lsa) sayt kodini shifrlab yuboradi, yetib borganini tekshiradi |
| `qoriqchi.gs` | nusxalar turadigan Google hisobi (Apps Script) | har soatda yangi nusxani server ko'rmaydigan papkaga ko'chiradi, eskisini muddati bilan tozalaydi, muammoda va joy kamayganda email |
| yopiq kalit | qog'oz va USB, kalit egasida | nusxani ochadigan yagona narsa. Yo'qolsa — nusxalarni HECH KIM ocholmaydi |
| `migration/deploy/restore.sh` | yangi server | ochish, mashq, tiklash |

Nimadan himoyalaydi: server yo'qolishi, diskning buzilishi, serverni egallash (nusxani o'qiy ham, himoyalangan papkadan o'chira ham olmaydi).
Nimadan himoyalamaydi: egasining Google hisobi egallansa (ikki bosqichli kirish shart; oyda bir marta USB'ga ham nusxa oling), kalit yo'qolsa.

## Nechta xil fayl bor
| Fayl | Ichida | Qachon ketadi |
|---|---|---|
| `iqror-set_<vaqt>` | baza, hisoblar, sozlamalar, fayllar ro'yxati va sha256 | har safar |
| `iqror-fayl_<avlod>_<vaqt>_<NN>` | rasm, PDF, video | har fayl bir marta; ko'pi o'chirilsa — yangi avlod, eskisi 60 kun turadi |
| `iqror-kod_<vaqt>` | sayt kodi | faqat o'zgarganda, oxirgi 10 tasi |

Tiklash uchun: bitta `iqror-set_`, eng yangi avlodning hamma `iqror-fayl_` fayllari va u so'ragan `iqror-kod_` — bitta papkada. Yetishmasa, `restore.sh open` nomini aytadi.
60 kundan eski to'plamlarda, orada yangi avlod boshlangan bo'lsa, o'sha paytda o'chirib yuborilgan rasm-fayllar bo'lmasligi mumkin; baza to'liq.

## Qaysi Google hisobi
Tavsiya: nusxalar uchun **alohida hisob** — 15 GB to'liq nusxalarga qoladi va server shaxsiy Drive'ga umuman ulanmaydi. Ikki bosqichli kirish yoqilsin, rasm zaxirasi
(Google Photos) o'chiq bo'lsin. Quyidagi 2, 3 va 5-qadamlar SHU hisobda bajariladi. Bu hisobning pochtasini har kuni hech kim ochmaydi, shuning uchun `qoriqchi.gs` → `C.XABAR` ga
o'zingiz o'qiydigan manzilni yozing — faqat Google'dagi nusxada, bu ochiq koddagi faylga EMAS. Bir hisob uzoq (2 yil) ishlatilmasa, Google o'chirishi mumkin: yilda bir necha marta kiring.

## O'rnatish tartibi
1. **Kalit** (kalit egasining kompyuterida, serverda EMAS): `age` ni o'rnating (github.com/FiloSottile/age, Windows'da `winget install FiloSottile.age`),
   `age-keygen -o kalit.txt`. `age1…` qatori — ochiq kalit (yuborsa bo'ladi); `AGE-SECRET-KEY-…` — yopiq kalit: ikki nusxa qog'ozga chop eting, USB'ga
   yozing, kompyuterdan o'chiring. Tavsiya: ikki odam — ikki alohida kalit (`--key` ikki marta), har biri o'zi ochadi.
2. **O'z Google «Client ID»si** (bir marta, console.cloud.google.com, nusxalar hisobi): loyiha → «Google Drive API» yoqish → OAuth consent screen
   (External) → Data access: faqat `…/auth/drive.file` → Audience: **Publish app** («Testing» holatida ruxsat har hafta tugaydi) → Clients: «Desktop app» →
   ID va secret. Nega shart: rclone'ning umumiy client_id'si 2026 yil davomida o'chirilmoqda (rclone.org/drive) — unga
   tayangan nusxalash jim to'xtab qoladi. «Publish» sayt va maxfiylik sahifasi manzilini so'rasa — maktab sayti manzilini kiriting.
3. **Server**: `sudo bash offsite-setup.sh --check`, `--drive`, so'ng `--key age1…`. Birinchi nusxa ketmasa cron o'rnatilmaydi. Shundan keyin
   **avvalgi rclone ruxsatini (bo'lsa) bekor qilish**: Google hisobi → Xavfsizlik → uchinchi tomon ilovalari → rclone → ruxsatni olib tashlash (yangi client — alohida
   nom bilan turadi, unga tegmang). Server hisobida bittagina tor ruxsat qolsin — himoya shunga tayanadi.
4. **Darhol sinash**: `iqror-set_…` ni kompyuterga yuklab, `age -d -i kalit.txt iqror-set_….tar.age > sinov.tar` — ochilsin; so'ng ikkala faylni o'chiring.
5. **Qo'riqchi**: `qoriqchi.gs` boshidagi ko'rsatma (`C.XABAR` va «Drive API» xizmati bilan). Sinov emaili IKKALA pochtaga kelsin va «iqror-himoyalangan-nusxalar» papkasida fayl paydo bo'lsin.
6. **Mashq** (serverda): `sudo iqror-restore.sh drill` → `✓ MASHQ O'TDI`.
7. Bir hafta kuzatib, avvalgi nusxalash ishlarini va eski nusxalarni olib tashlash — egasining qarori.

## Hajm va muddat
14 kun hammasi + 90 kun kunlik + 12 oy oylik (`qoriqchi.gs` → `C`). Quyidagi hisob savatdagi (30 kun joy egallaydi) va yo'ldagi fayllar bilan, 400 kunlik simulyatsiyadan
(`JOY=1 node --test tests/zaxira-qoriqchi.test.mjs`); baza oyiga ~0,7 MB kattalashadi deb olingan:

| Holat | Jami joy |
|---|---|
| bugungi hajm (to'plam ~5,5 MB, rasm-fayllar ~3 MB) | ~1,3 GB |
| bir yildan keyin (to'plam ~15 MB), rasm-fayllarsiz | ~3 GB |
| bir yildan keyin, kuniga 5 MB rasm-fayl qo'shilsa | ~5 GB |

Rasm va fayllar bir marta saqlanadi: har 1 GB fayl ≈ 1 GB joy. Bo'sh 15 GB li hisobda ogohlantirish (1,5 GB qolganda) rasm-video taxminan **10 GB** ga yetganda keladi.
Shunda: eski chat fayllarini saytdan tozalash (yangi avlod boshlanadi, eskisi ~90 kundan keyin joyni bo'shatadi) yoki joy sotib olish. 1 GB dan kam qolsa — yangi fayllar
to'xtaydi, baza ketaveradi; har ikkisi ham «Tizim holati»da, Telegram'da va emailda ko'rinadi.

## Boshqa joy
`--remote` orqali rclone biladigan istalgan joy (O'zbekistondagi ikkinchi server — sftp, S3) ishlaydi. O'chirishdan himoyani u yerda alohida qilish kerak:
S3 — Object Lock (muddatli qulf), ikkinchi server — yangi faylni boshqa egaga ko'chiradigan cron. Qo'riqchi skript faqat Google Drive uchun.

## Qonun (2026-12-26 holatiga; bu yuridik maslahat emas)
«Shaxsga doir ma'lumotlar to'g'risida»gi Qonun 27¹-moddasi 26.03.2026 dagi O'RQ-1125 bilan o'zgargan: biometrik va genetik ma'lumot O'zbekistonda
saqlanishi shart; qolganini xorijda saqlash mumkin, agar uchta shartdan biri bajarilsa — davlat ro'yxatda bo'lsa, tasdiqlangan shartnoma shartlari
yoki xalqaro standart qo'llansa (lex.uz/docs/4396419). Ro'yxat — Vazirlar Mahkamasining 415-son qarori, 29.07.2026 (lex.uz/uz/docs/-8369688): 49 davlat va
hudud; AQSh — faqat «Data Privacy Framework» doirasidagi kompaniyalar uchun. Tasdiqlanmagan: Google Drive fayllari aynan qaysi davlatda turishi va Google'ning
bu ro'yxatdagi maqomi; Face ID rasmlari biometrik hisoblanadi (ular bazada faqat vazifa bajarilguncha turadi). Huquqshunosdan so'rang.
