// Min Musik – service worker v71
// Keeps the app itself on the phone so it opens without internet.
// Songs live in IndexedDB on the phone, not here. The app fetches nothing from other sites.
const CACHE = 'minmusik-v71';
const FILES = ['./', 'index.html', 'manifest.webmanifest', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png', 'dj.png', 'manifest-lys.webmanifest', 'icon-192-lys.png', 'icon-512-lys.png', 'apple-touch-icon-lys.png'];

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
