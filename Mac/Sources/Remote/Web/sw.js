// No offline commands or stored screen frames. The Mac must be reachable.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
