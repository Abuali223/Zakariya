# supabase-js (brauzer uchun, mahalliy nusxa)

`sb/_core.js` shu faylni yuklaydi — sayt kirish kutubxonasi uchun begona CDN'ga bog'liq emas.

- Paket: `@supabase/supabase-js` **2.119.2** (npm, MIT — `LICENSE`); versiya va `integrity` — `auth/package-lock.json` dagi bilan bir xil.
- Fayl: `supabase-js-2.119.2.min.js` — bitta ES moduli, faqat `createClient` eksport qilinadi (esbuild 0.28.2, `es2018`).
- sha256: `216a7cc63c7915e672373f4a3a2642ff568d6e5fddcf64c50a896b596b08b705`

Yangilash yoki qayta yig'ish (bir xil versiya — bir xil fayl):

```bash
mkdir /tmp/sbjs && cd /tmp/sbjs && npm init -y && npm install --ignore-scripts @supabase/supabase-js@2.119.2 esbuild@0.28.2
echo 'export { createClient } from "@supabase/supabase-js";' > entry.mjs
npx esbuild entry.mjs --bundle --minify --format=esm --platform=browser --target=es2018 --legal-comments=none \
  --banner:js='/* @supabase/supabase-js 2.119.2 (MIT) - vendor/supabase-js/README.md */' --outfile=supabase-js-2.119.2.min.js
sha256sum supabase-js-2.119.2.min.js
```

Yangi versiyada birga o'zgaradi: fayl nomi, shu README, `sb/_core.js`, `deploy.sh` (4/7), `migration/shim-selftest.html`, server
paketlari (`*/package-lock.json`). Tekshiruv: `node assets/js/supabase-lokal.test.mjs`.
