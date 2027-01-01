const CACHE_NAME = "amazing-school-connect-v33";
const APP_FILES = [
  "./index.html",
  "./app.html",
  "./app.webmanifest",
  "./app-icon.svg",
  "./app-icon-192.png",
  "./app-icon-512.png",
  "./ai-tutor-local.js",
  "./student-question-workflow.js"
];
self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE_NAME).then(cache => cache.addAll(APP_FILES)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(key => key !== CACHE_NAME).map(key => caches.delete(key)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", event => {
  if (event.request.method !== "GET" || new URL(event.request.url).origin !== self.location.origin) return;
  const isCode = ["script","style"].includes(event.request.destination);
  const isManifest = event.request.url.endsWith("/app.webmanifest");
  const updateCache = response => {
    if (response && response.ok) {
      const copy = response.clone();
      caches.open(CACHE_NAME).then(cache => cache.put(event.request, copy));
    }
    return response;
  };
  if (isManifest) {
    event.respondWith(fetch(event.request, { cache: "no-store" }).then(updateCache).catch(() => caches.match(event.request)));
    return;
  }
  event.respondWith((isCode ? fetch(event.request).then(updateCache).catch(() => caches.match(event.request)) : caches.match(event.request).then(cached => cached || fetch(event.request).then(updateCache))).catch(() => caches.match("./app.html")));
});