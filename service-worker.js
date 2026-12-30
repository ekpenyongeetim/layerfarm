// Retire the prototype's cached shell. The connected app requires a network
// connection for confirmed writes. Do not cache private farm data.
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',event=>event.waitUntil((async()=>{
 for(const key of await caches.keys())if(key.startsWith('layerfarm'))await caches.delete(key);
 await self.clients.claim();
 await self.registration.unregister();
})()));
