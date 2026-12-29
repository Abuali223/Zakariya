/* Iqror Academy — network-first service worker.
   Onlaynda doim yangi kontent (fresh), oflaynda keshdan ishlaydi.
   Firebase/Google so'rovlariga tegmaydi (boshqa origin).
   MUHIM: kod fayllari (HTML/JS/JSON) uchun fetch {cache:'no-cache'} — har safar serverdan «o'zgardimi?» deb so'raladi, shuning uchun
   deploy darhol ko'rinadi; o'zgarmagan fayl esa qayta yuklanmaydi (304). Ilgari 'reload' har kirishda hammasini to'liq yuklardi.
   Yangi sahifa (ETag boshqa) kelganda keshdagi avvalgi reliz kodi o'chiriladi: internet uzilsa yangi sahifaga eski modul berilmaydi.
   Keshda yo'q sahifa oflaynda bosh sahifa bilan almashtirilmaydi — «Internet yo'q» sahifasi chiqadi.
   XAVFSIZLIK (audit 2026-12-17, R7-5 / R9-4): API sayt bilan BITTA domenda (prod) — eski versiya har bir navigatsiyani (shu jumladan
   imzolangan /storage/v1/object/sign/... tibbiy ma'lumotnoma va cheklar, token=... havolalar) Cache Storage'ga yozib, chiqishdan va
   havola muddati tugagandan keyin ham oflaynda qaytarardi. Endi faqat ilovaning O'Z sahifalari (sayt ildizidagi *.html, /, /admin/,
   /verify/) va statik fayllari (/sb, /vendor, /assets, /uploads, manifest, ikonlar) keshlanadi — ro'yxat bo'yicha. API yo'llari
   (/storage, /rest, /auth*, /realtime, /functions, /graphql, /pg, /ai, /pay) va token= li har qanday so'rovga SW UMUMAN tegmaydi
   (brauzer o'zi yuboradi; keshga yozilmaydi, oflayn javob ham yo'q). Sahifa kaliti so'rov satrisiz (/verify.html?id=... — id keshga
   yozilmaydi). Kesh nomi oshirildi: eski keshlar (iqror-v4 — u yerda maxfiy fayl qolgan bo'lishi mumkin) activate'da o'chiriladi;
   chiqishda (index.html / admin.html) keshlar ham tozalanadi. Sinov: tests/sw.test.cjs. */
const V = 'iqror-v6';

// Ilova sahifalari: sayt ildizidagi .html, ildiz «/», /admin/ va /verify/ (index.html bilan yoki usiz).
const PAGE_RE = /^\/(?:[A-Za-z0-9_-]+\.html|(?:admin|verify)(?:\/(?:index\.html)?)?)?$/;
// Statik fayllar: faqat repo papkalari (deploy.sh shularni joylaydi) va ildizdagi manifest / ikonlar.
const STATIC_RE = /^\/(?:(?:sb|vendor|assets|uploads)\/[A-Za-z0-9_./-]+\.(?:html|js|mjs|css|json|webmanifest|png|jpe?g|gif|webp|svg|ico|woff2?|ttf)|manifest\.json|icon-[0-9]+\.png)$/;
// Hech qachon: API / fayl xizmati yo'llari va token li so'rovlar (yo'l ro'yxatda bo'lsa ham).
const PRIVATE_RE = /^\/(?:storage|rest|realtime|functions|graphql|pg|auth[^/]*|ai|pay)(?:\/|$)/i;

const isCodePath = p => PAGE_RE.test(p) || /\.(?:html|js|mjs|json|webmanifest)$/.test(p);
// Fayl nusxasi belgisi: deploy har faylni qayta yozadi, ETag / Last-Modified o'zgaradi.
const tagOf = r => (r && r.headers && (r.headers.get('etag') || r.headers.get('last-modified'))) || '';
async function dropOldRelease(cache) {
  for (const k of await cache.keys()) if (isCodePath(new URL(k.url).pathname)) await cache.delete(k);
}
const OFFLINE = '<!doctype html><html lang="uz"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Internet yo‘q</title>'
  + '<body style="font:16px/1.5 system-ui,sans-serif;margin:15vh auto;max-width:420px;padding:0 20px;text-align:center"><h1 style="font-size:22px">Internet yo‘q</h1>'
  + '<p>Sahifa ochilmadi. Internetni tekshirib, qayta urinib ko‘ring.</p><p>Нет интернета. Проверьте подключение и попробуйте снова.</p>'
  + '<p><a href="">Qayta urinish / Повторить</a></p></body></html>';

self.addEventListener('install', () => { self.skipWaiting(); });

self.addEventListener('activate', (e) => {
  e.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.filter(k => k !== V).map(k => caches.delete(k)));
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return; // faqat o'z origin
  if (PRIVATE_RE.test(url.pathname) || /token=/i.test(url.search) || /token=/i.test(url.hash)) return;

  const isPage = PAGE_RE.test(url.pathname);
  const isStatic = !isPage && STATIC_RE.test(url.pathname);
  if (!isPage && !isStatic) return;   // ro'yxatda yo'q — brauzer o'zi (SW keshlamaydi va javob bermaydi)

  // Kod/ma'lumot (HTML/JS/JSON) — HAR DOIM serverdan so'raladi. Rasm/css/shrift — oddiy (kesh foydali).
  const isCode = isCodePath(url.pathname);
  // Sahifa kaliti — so'rov satrisiz (masalan /verify.html?id=… dagi hujjat kodi keshga yozilmaydi; HTML bir xil).
  const key = isPage ? url.origin + url.pathname : req;

  e.respondWith((async () => {
    try {
      const fresh = await fetch(req, isCode ? { cache: 'no-cache' } : undefined);
      if (fresh && fresh.status === 200 && !fresh.redirected) {
        const cache = await caches.open(V);
        if (isPage) {
          const old = await cache.match(key);
          if (old && tagOf(old) !== tagOf(fresh)) await dropOldRelease(cache);
        }
        cache.put(key, fresh.clone());
      }
      return fresh;
    } catch (err) {
      const cached = await caches.match(key);
      if (cached) return cached;
      if (isPage) {
        // «/» va «/index.html» — bitta sahifa. Boshqa sahifa o'rniga bosh sahifa berilmaydi (masalan hujjat tekshiruvi).
        const twin = url.pathname === '/' ? '/index.html' : url.pathname === '/index.html' ? '/' : '';
        const idx = twin && await caches.match(url.origin + twin);
        if (idx) return idx;
        return new Response(OFFLINE, { status: 503, headers: { 'content-type': 'text/html; charset=utf-8' } });
      }
      throw err;
    }
  })());
});
