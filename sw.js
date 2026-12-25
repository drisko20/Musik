// Min Musik – service worker v83
// Keeps the app itself on the phone so it opens without internet.
// Songs live in IndexedDB on the phone, not here. The app fetches nothing from other sites.
const CACHE = 'minmusik-v83';
const FILES = ['./', 'index.html', 'manifest.webmanifest', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png', 'dj.png', 'manifest-lys.webmanifest', 'icon-192-lys.png', 'icon-512-lys.png', 'apple-touch-icon-lys.png', 'icons/ikon-10-180.png', 'icons/ikon-10.png', 'icons/ikon-11-180.png', 'icons/ikon-11.png', 'icons/ikon-2-180.png', 'icons/ikon-2.png', 'icons/ikon-3-180.png', 'icons/ikon-3.png', 'icons/ikon-4-180.png', 'icons/ikon-4.png', 'icons/ikon-5-180.png', 'icons/ikon-5.png', 'icons/ikon-6-180.png', 'icons/ikon-6.png', 'icons/ikon-7-180.png', 'icons/ikon-7.png', 'icons/ikon-8-180.png', 'icons/ikon-8.png', 'icons/ikon-9-180.png', 'icons/ikon-9.png', 'icons/m-10.webmanifest', 'icons/m-11.webmanifest', 'icons/m-2.webmanifest', 'icons/m-3.webmanifest', 'icons/m-4.webmanifest', 'icons/m-5.webmanifest', 'icons/m-6.webmanifest', 'icons/m-7.webmanifest', 'icons/m-8.webmanifest', 'icons/m-9.webmanifest'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES.map(f => new Request(f, { cache: 'reload' }))))); // never take old copies from the browser's cache
  self.skipWaiting();
});
self.addEventListener('activate', e => {
  // v58: podcasts removed – throw away every older cache (old versions, podcast covers, the icon number)
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))));
  self.clients.claim();
});
self.addEventListener('fetch', e => {
  const r = e.request, url = new URL(r.url);
  // Only the app's own small files – never songs (they are on the phone) and never partial (range) requests
  if (r.method !== 'GET' || url.origin !== location.origin || r.headers.has('range')) return;
  e.respondWith(
    // Always ask for the newest file (no-cache), use the saved copy only when offline
    fetch(r, { cache: 'no-cache' }).then(res => {
      if (res.ok) { const copy = res.clone(); caches.open(CACHE).then(c => c.put(r, copy)); }
      return res;
    }).catch(() => caches.match(r, { ignoreSearch: true }))
  );
});
