// YOUcart service worker. It only makes the app installable on a phone. It does not store pages or work offline,
// so people always get the latest version and never see old content.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {
  // Nothing to do: the browser handles every request as normal.
});
