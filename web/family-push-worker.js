self.addEventListener('install', (event) => event.waitUntil(self.skipWaiting()));

self.addEventListener('push', (event) => {
  let notification;
  try {
    notification = event.data?.json();
  } catch (_) {
    return;
  }
  const kind = notification?.kind;
  if (!['gallery', 'chats', 'comments', 'calendar', 'updates'].includes(kind)) return;
  const destination = new URL('./', self.registration.scope);
  const open = kind === 'comments' || notification.updateKind === 'like' ? 'gallery' :
    notification.updateKind === 'event' ? 'calendar' : kind;
  destination.searchParams.set('open', open);
  if (Number.isSafeInteger(notification.peer)) destination.searchParams.set('peer', notification.peer);
  if (Number.isSafeInteger(notification.photo)) destination.searchParams.set('photo', notification.photo);
  const fallback = kind === 'gallery' ? 'A new photo is in the family gallery.' : 'You have new family activity.';
  event.waitUntil(self.registration.showNotification(notification.title || 'Manzini Family', {
    body: notification.body || fallback,
    tag: `family-${kind}-${notification.id ?? 'latest'}`,
    icon: new URL('icons/Icon-192.png?v=lizzy', self.registration.scope).href,
    data: { address: destination.href },
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const destination = new URL(event.notification.data?.address ?? self.registration.scope);
  event.waitUntil((async () => {
    for (const client of await self.clients.matchAll({ type: 'window', includeUncontrolled: true })) {
      if (new URL(client.url).origin !== destination.origin) continue;
      const opened = await client.navigate(destination.href);
      if (opened) return opened.focus();
    }
    return self.clients.openWindow(destination.href);
  })());
});
