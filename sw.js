// Min Musik – service worker v100
// Keeps the app itself on the phone so it opens without internet.
// Songs live in IndexedDB on the phone, not here. The app fetches nothing from other sites.
const CACHE = 'minmusik-v100';
const IMGS = 'minmusik-billeder';   // v86: podcast covers, kept between versions
const FILES = ['./', 'index.html', 'manifest.webmanifest', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png', 'dj.png', 'manifest-lys.webmanifest', 'icon-192-lys.png', 'icon-512-lys.png', 'apple-touch-icon-lys.png', 'icons/ikon-1-180.png', 'icons/ikon-1.png', 'icons/m-1.webmanifest', 'icons/ikon-2-180.png', 'icons/ikon-2.png', 'icons/ikon-3-180.png', 'icons/ikon-3.png', 'icons/ikon-4-180.png', 'icons/ikon-4.png', 'icons/ikon-5-180.png', 'icons/ikon-5.png', 'icons/m-2.webmanifest', 'icons/m-3.webmanifest', 'icons/m-4.webmanifest', 'icons/m-5.webmanifest', 'icons/ikon-12-180.png', 'icons/ikon-12.png', 'icons/m-12.webmanifest', 'icons/ikon-13-180.png', 'icons/ikon-13.png', 'icons/m-13.webmanifest', 'icons/ikon-14-180.png', 'icons/ikon-14.png', 'icons/m-14.webmanifest', 'icons/ikon-15-180.png', 'icons/ikon-15.png', 'icons/m-15.webmanifest', 'icons/ikon-16-180.png', 'icons/ikon-16.png', 'icons/m-16.webmanifest', 'icons/ikon-17-180.png', 'icons/ikon-17.png', 'icons/m-17.webmanifest', 'icons/ikon-18-180.png', 'icons/ikon-18.png', 'icons/m-18.webmanifest', 'icons/ikon-19-180.png', 'icons/ikon-19.png', 'icons/m-19.webmanifest', 'icons/ikon-20-180.png', 'icons/ikon-20.png', 'icons/m-20.webmanifest', 'icons/ikon-21-180.png', 'icons/ikon-21.png', 'icons/m-21.webmanifest'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES.map(f => new Request(f, { cache: 'reload' }))))); // never take old copies from the browser's cache
  self.skipWaiting();
});
self.addEventListener('activate', e => {
  // v58: podcasts removed – throw away every older cache (old versions, podcast covers, the icon number)
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE && k !== IMGS).map(k => caches.delete(k)))));
  self.clients.claim();
});
self.addEventListener('fetch', e => {
  const r = e.request, url = new URL(r.url);
  // Only the app's own small files – never songs (they are on the phone) and never partial (range) requests
  if (r.method !== 'GET' || url.origin !== location.origin || r.headers.has('range')) return;
  if (url.pathname.endsWith('/p/img')) {   // v86: covers: the saved one at once, otherwise fetch and keep (max 300)
    e.respondWith(caches.open(IMGS).then(async c => {
      const hit = await c.match(r); if (hit) return hit;
      const res = await fetch(r);
      if (res.ok) { const copy = res.clone(); e.waitUntil(c.put(r, copy).then(() => c.keys()).then(k => k.length > 300 ? c.delete(k[0]) : 0).catch(() => {})); }
      return res;
    })); return;
  }
  if (/\/p\/(feed|search|audio|yt|hent|lyd)$|mine-/.test(url.pathname)) return;   // never saved here
  e.respondWith(
    // Always ask for the newest file (no-cache), use the saved copy only when offline
    fetch(r, { cache: 'no-cache' }).then(res => {
      if (res.ok) { const copy = res.clone(); caches.open(CACHE).then(c => c.put(r, copy)); }
      return res;
    }).catch(() => caches.match(r, { ignoreSearch: true }))
  );
});
