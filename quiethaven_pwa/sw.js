/**
 * QuietHaven × AbyssGaze — Offline-First Service Worker (Cache-First)
 * Ensures 100% functionality in Airplane Mode (FR-12, NFR-07, TC-04) with 0 external requests.
 */

const CACHE_NAME = 'quiethaven-oled-v1';
const CORE_ASSETS = [
  './',
  './index.html',
  './styles.css',
  './fsm.js',
  './storage.js',
  './eye.js',
  './app.js',
  './manifest.webmanifest',
  './icon.svg',
  './icon-192.png',
  './icon-512.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(CORE_ASSETS))
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)))
    )
  );
  self.clients.claim();
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;

  const url = new URL(req.url);
  // Guardrail 1: Never proxy or fetch third-party external origins
  if (url.origin !== self.location.origin) {
    return;
  }

  // Strip query parameters like ?m=open&v=1 when looking up cached index.html
  if (req.mode === 'navigate' || url.pathname.endsWith('/') || url.pathname.endsWith('/index.html')) {
    event.respondWith(
      caches.match('./index.html').then((cached) => cached || fetch(req))
    );
    return;
  }

  event.respondWith(
    caches.match(req).then((cached) => {
      if (cached) return cached;
      return fetch(req).then((response) => {
        if (response && response.status === 200 && response.type === 'basic') {
          const clone = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(req, clone));
        }
        return response;
      });
    })
  );
});
