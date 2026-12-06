// Cache dell'app per l'uso offline.
const VERSION = 'v1';
const CACHE = `lidar-3d-${VERSION}`;
const FILES = [
  './',
  "app.js",
  "index.html",
  "manifest.webmanifest",
  "style.css",
  "vendor/addons/controls/OrbitControls.js",
  "vendor/addons/exporters/GLTFExporter.js",
  "vendor/addons/exporters/STLExporter.js",
  "vendor/addons/exporters/USDZExporter.js",
  "vendor/addons/libs/fflate.module.js",
  "vendor/addons/loaders/GLTFLoader.js",
  "vendor/addons/loaders/OBJLoader.js",
  "vendor/addons/loaders/PLYLoader.js",
  "vendor/addons/loaders/STLLoader.js",
  "vendor/addons/loaders/USDLoader.js",
  "vendor/addons/loaders/usd/USDAParser.js",
  "vendor/addons/loaders/usd/USDCParser.js",
  "vendor/addons/loaders/usd/USDComposer.js",
  "vendor/addons/utils/BufferGeometryUtils.js",
  "vendor/addons/utils/SkeletonUtils.js",
  "vendor/three.core.js",
  "vendor/three.module.js",
  'icons/icon-180.png',
  'icons/icon-192.png',
  'icons/icon-512.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((c) => c.addAll([...new Set(FILES)])).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET' || !event.request.url.startsWith(self.location.origin)) return;
  // Prima la rete (così gli aggiornamenti arrivano subito), poi la cache se offline.
  event.respondWith(
    fetch(event.request)
      .then((res) => {
        if (res.ok) {
          const copy = res.clone();
          caches.open(CACHE).then((c) => c.put(event.request, copy));
        }
        return res;
      })
      .catch(() => caches.match(event.request, { ignoreSearch: true })),
  );
});
