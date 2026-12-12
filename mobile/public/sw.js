// YOUcart service worker. It makes the app installable and shows push alerts. It does not store pages or work offline,
// so people always get the latest version and never see old content.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {
  // Nothing to do: the browser handles every request as normal.
});

// A push alert arrived (sent by the send-notifications function).
self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (e) {
    data = {};
  }
  const title = typeof data.title === 'string' && data.title ? data.title : 'YOUcart';
  const options = {
    body: typeof data.body === 'string' ? data.body : '',
    icon: '/icons/icon-192.png',
    badge: '/icons/icon-192.png',
    data: { link: typeof data.link === 'string' ? data.link : null },
    // Messages from the same chat replace each other on the lock screen instead of piling up, and still buzz.
    tag: typeof data.link === 'string' ? data.link : undefined,
    renotify: typeof data.link === 'string',
  };
  event.waitUntil(self.registration.showNotification(title, options));
});

// Tapping the alert opens the app at the right page. Only addresses inside the app are followed.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const link = event.notification.data && event.notification.data.link;
  const path = typeof link === 'string' && link.startsWith('/') && !link.startsWith('//') ? link : '/';
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
      for (const c of list) {
        if ('focus' in c) {
          c.navigate(path).catch(() => {});
          return c.focus();
        }
      }
      return self.clients.openWindow(path);
    }),
  );
});
