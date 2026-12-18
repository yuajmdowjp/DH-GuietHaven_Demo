/**
 * QuietHaven × AbyssGaze — Network-First + Offline-Fallback Service Worker
 * Always serves latest assets when online on LAN/localhost, while preserving 100%
 * functionality in Airplane Mode (FR-12, NFR-07, TC-04) with 0 external requests.
 */

const CACHE_NAME = 'quiethaven-abyss-v11';
const CORE_ASSETS = [
  './',
  './index.html',
  './styles.css',
  './fsm.js',
  './storage.js',
  './eye.js',
  './qr.js',
  './app.js',
  './prototype-sketch-stage2.jpg',
  './pebble-stone.png',
  './buffer-card-sprite.png',
  './pastel-card-0.png',
  './pastel-card-1.png',
  './pastel-card-2.png',
  './cube-face-open.jpg',
  './cube-face-focus.jpg',
  './cube-face-recharge.jpg',
  './cube-face-plain.jpg',
  './manifest.webmanifest',
  './icon.png',
  './favicon.png',
  './apple-touch-icon.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(CORE_ASSETS))
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keys = await caches.keys();
      const staleKeys = keys.filter((k) => k !== CACHE_NAME);
      await Promise.all(staleKeys.map((k) => caches.delete(k)));
      await self.clients.claim();
      if (staleKeys.length > 0) {
        const windowClients = await self.clients.matchAll({ type: 'window' });
        await Promise.all(
          windowClients.map(async (client) => {
            try {
              await client.navigate(client.url);
            } catch {
              // Ignore if navigation is disallowed
            }
          })
        );
      }
    })()
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;

  const url = new URL(req.url);
  if (url.origin !== self.location.origin) {
    return;
  }
  if (url.pathname.startsWith('/api/')) {
    return;
  }

  event.respondWith(
    fetch(req)
      .then((response) => {
        if (response && response.status === 200 && response.type === 'basic') {
          const clone = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(req, clone));
        }
        return response;
      })
      .catch(async () => {
        const exact = await caches.match(req, { ignoreSearch: true });
        if (exact) return exact;
        if (req.mode === 'navigate') {
          return caches.match('./index.html', { ignoreSearch: true });
        }
        throw new Error('Offline cache miss');
      })
  );
});
