const PREFIX = 'shiftmate-home-2027-';
const CACHE = PREFIX + 'release-3';
const resources = ['./', './index.html', './style.css', './app.mjs', './model.mjs', './calendar.json',
  './manifest.webmanifest', './assets/icons.css', './assets/icons.woff2', './assets/icon-180.png',
  './assets/icon-192.png', './assets/icon-512.png'];
const url = path => new URL(path,self.registration.scope).href;
const known = new Set(resources.map(url));
self.addEventListener('install',event=>{
  event.waitUntil((async()=>{
    const cache=await caches.open(CACHE);
    await cache.addAll(resources.map(path=>new Request(url(path),{cache:'reload'})));
    await self.skipWaiting();
  })());
});
self.addEventListener('activate',event=>{
  event.waitUntil((async()=>{
    const names=await caches.keys();
    await Promise.all(names.filter(name=>name.startsWith(PREFIX) && name!==CACHE).map(name=>caches.delete(name)));
    await self.clients.claim();
  })());
});
self.addEventListener('fetch',event=>{
  if (event.request.method!=='GET' || !event.request.url.startsWith(self.registration.scope)) return;
  const isPage = event.request.mode==='navigate';
  const address=new URL(event.request.url);
  address.search='';
  address.hash='';
  if (!known.has(address.href)) return;
  const key=isPage?url('./index.html'):address.href;
  event.respondWith((async()=>{
    const cache=await caches.open(CACHE);
    const cached=await cache.match(key);
    if (cached) return cached;
    const response=await fetch(event.request);
    if (response.ok) await cache.put(key,response.clone());
    return response;
  })());
});
