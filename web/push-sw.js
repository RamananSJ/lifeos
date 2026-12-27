// Shows LifeOS notifications while the app is closed.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let message = { title: 'LifeOS', body: '', type: 'today', id: null, at: null };
  try { message = { ...message, ...event.data.json() }; } catch (_) { /* show the default text */ }
  const late = message.at && Date.now() - Date.parse(message.at) > 15 * 60 * 1000;
  const actions = message.type === 'task' ? [{ action: 'done', title: 'Done' }, { action: 'snooze', title: 'Snooze' }]
    : message.type === 'commitment' ? [{ action: 'paid', title: 'Paid' }, { action: 'snooze', title: 'Snooze' }]
    : [];
  event.waitUntil(self.registration.showNotification(message.title + (late ? ' (late)' : ''), {
    body: message.body,
    icon: 'icons/Icon-192.png',
    tag: `${message.type}-${message.id}-${message.at}`,
    data: { type: message.type, id: message.id },
    actions,
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const { type, id } = event.notification.data;
  const route = id ? `/open/${type}/${id}?action=${event.action || 'view'}` : '/today';
  const url = `${self.registration.scope}#${route}`;
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const open = windows.find((w) => w.url.startsWith(self.registration.scope));
    if (!open) return self.clients.openWindow(url);
    await open.focus();
    open.postMessage({ lifeosRoute: route });
  })());
});
