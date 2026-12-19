const CACHE = "dominus-shell-v38";
const ASSETS = [
  "./",
  "./index.html",
  "./styles.css",
  "./visual-refresh.css",
  "./app.js",
  "./auth-ui.js",
  "./connect-ui.js",
  "./profile-preferences.js",
  "./boundary-profile.js",
  "./relationship-boundary-view.js",
  "./help-ui.js",
  "./chat-ui.js",
  "./online-status.js",
  "./notifications-ui.js",
  "./dynamic-ui.js",
  "./roulette-ui.js",
  "./intelligence-ui.js",
  "./moderation-ui.js",
  "./supabase-config.js",
  "./manifest.webmanifest",
  "./icon-180.png",
  "./icon-192.png",
  "./icon-512.png"
];
const ASSET_PATHS = new Set(ASSETS.map(asset => new URL(asset, self.location.href).pathname));

self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(ASSETS)));
  self.skipWaiting();
});

self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys().then(keys => Promise.all(
      keys.filter(key => key.startsWith("dominus-shell-") && key !== CACHE).map(key => caches.delete(key))
    ))
  );
  self.clients.claim();
});

self.addEventListener("fetch", event => {
  const request = event.request;
  if (request.method !== "GET") return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  if (request.mode === "navigate") {
    event.respondWith((async () => {
      try {
        const response = await fetch(request);
        if (response.ok) {
          const cache = await caches.open(CACHE);
          await cache.put(request, response.clone());
        }
        return response;
      } catch {
        return (await caches.match(request)) || caches.match("./index.html");
      }
    })());
    return;
  }

  if (!ASSET_PATHS.has(url.pathname)) return;
  // Network-first keeps installed app shells current after a deployment,
  // while retaining an offline fallback for every known local asset.
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    try {
      const response = await fetch(request, { cache: "no-cache" });
      if (response.ok) await cache.put(request, response.clone());
      return response;
    } catch {
      const cached = await cache.match(request);
      if (cached) return cached;
      throw new Error("DOMINUS asset unavailable online and offline");
    }
  })());
});
