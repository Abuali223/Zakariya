# Face ID agenti (maktab kompyuteri uchun)

Hikvision yuz terminali maktab ichki tarmog'ida turadi — internetdagi server unga yeta olmaydi.
Shu kichik dastur maktabdagi **doim yoqiq** kompyuterda ishlaydi va admin paneldagi
**«📷 Face ID qurilmasi»** buyruqlarini (xodimni qo'shish, yuzini yozish, o'chirish) qurilmaga yetkazadi.

* Faqat **chiquvchi** ulanish: kompyuter → `https://iqroacademy.uz/authapi/...`. Routerda port ochish shart emas.
* Qurilma paroli **faqat shu kompyuterdagi** `config.json`da turadi, serverga yuborilmaydi.
* Yuz rasmi, parol va agent kaliti jurnalga yozilmaydi.
* Qo'shimcha paket o'rnatilmaydi — faqat Node.js (18 yoki yangiroq).

## 1. Serverda (bir marta)
`auth/config.json` → `hik` bo'limiga agent kaliti:
```json
"hik": { "agentSecret": "<openssl rand -hex 24 natijasi>", "agentAllowIps": ["<maktabning tashqi IP manzili>"] }
```
`agentAllowIps` ixtiyoriy (maktab IP'si o'zgarmas bo'lsa qo'ying). So'ng: `sudo systemctl restart iqror-auth`.

## 2. Maktab kompyuterida
1. Node.js 18+ o'rnating (nodejs.org).
2. Repodan **uchta narsa** kerak, papka tuzilishi saqlansin:
   `hik-agent/` (shu papka), `server/hik-isapi.cjs`, `server/hik-enroll.cjs`.
3. `hik-agent` papkasida: `config.example.json` → nusxasini `config.json` deb saqlang va to'ldiring:
   * `agentKey` — serverdagi `hik.agentSecret` bilan **bir xil**;
   * `device.url` — qurilmaning ichki IP manzili (masalan `http://192.168.1.64`), `user` / `password` — qurilma logini.
4. Tekshirish: `node agent.cjs --check` → «✓ qurilma javob berdi» va «✓ server agentni qabul qildi».
   Qurilma paroli xato bo'lsa, qayta-qayta urinmang: Hikvision bir necha xato urinishdan keyin IP'ni vaqtincha bloklaydi.
5. Ishga tushirish: `node agent.cjs`. Kompyuter yoqilganda o'zi ishga tushishi uchun Windows'da
   «Task Scheduler» → *At startup* → `node C:\...\hik-agent\agent.cjs` (Linux'da systemd xizmati).

Admin panelda panel holati: «Ulangan ✓ (maktab agenti)» — agent oxirgi 90 soniyada ulangan;
«Maktab agenti o'chiq» — kompyuter yoki dastur o'chiq (buyruqlar navbatda kutadi, yoqilganda bajariladi).

## Sinov (haqiqiy qurilmasiz)
`node auth/hik-admin.test.cjs` va `node server/hik-isapi.test.cjs` — soxta qurilmada ishlaydi.
