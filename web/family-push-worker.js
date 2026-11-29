self.addEventListener('install', (event) => event.waitUntil(self.skipWaiting()));

self.addEventListener('push', (event) => {
  let kind;
  try {
    kind = event.data?.json().kind;
  } catch (_) {
    return;
  }
  if (kind !== 'gallery' && kind !== 'chats') return;
  event.waitUntil(self.registration.showNotification('Manzini Family', {
    body: kind === 'gallery' ? 'A new photo is in the family gallery.' : 'You have a new family message.',
    tag: kind,
    icon: new URL('icons/Icon-192.png', self.registration.scope).href,
    data: { kind },
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const target = new URL('./', self.registration.scope);
  target.searchParams.set('open', event.notification.data.kind);
  event.waitUntil((async () => {
    for (const client of await self.clients.matchAll({ type: 'window', includeUncontrolled: true })) {
      if (new URL(client.url).origin !== target.origin) continue;
      await client.navigate(target.href);
      return client.focus();
    }
    return self.clients.openWindow(target.href);
  })());
});
