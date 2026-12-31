// Network-first: always shows the newest version when online, and still works offline.
const CACHE = 'paceup-v2';
const ASSETS = ['./index.html', './manifest.json', './images/144.jpg', './images/180.jpg'];

self.addEventListener('install', e => {
  e.waitUntil(
    caches.open(CACHE)
      .then(c => c.addAll(ASSETS.map(u => new Request(u, { cache: 'reload' }))))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k.startsWith('paceup-') && k !== CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== self.location.origin) return;
  const key = req.mode === 'navigate' ? './index.html' : req;

  const network = fetch(req.url, { cache: 'no-cache' }).then(res => {
    if (res.ok) {
      const copy = res.clone();
      e.waitUntil(caches.open(CACHE).then(c => c.put(key, copy)));
    }
    return res;
  });
  network.catch(() => {});

  // With a weak signal, fall back to the saved copy after 3 seconds.
  const timeout = new Promise(r => setTimeout(r, 3000));
  e.respondWith((async () => {
    try {
      const res = await Promise.race([network, timeout]);
      if (res && res.ok) return res;
    } catch (err) {}
    return (await caches.match(key)) || network;
  })());
});
