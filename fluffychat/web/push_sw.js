// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Shows the notifications that Sygnal sends while Circle isn't in front, see push.js.

const windows = () => clients.matchAll({ type: 'window', includeUncontrolled: true });

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('push', (event) => {
  event.waitUntil(show(event.data?.json() ?? {}));
});

async function show(data) {
  // In front, the app says so itself
  if ((await windows()).some((client) => client.focused)) return;
  const content = data.content ?? {};
  const sender = data.sender_display_name;
  let body = content.msgtype === 'm.audio' ? 'Voice note' : content.body;
  body ||= data.membership === 'invite' ? 'You have a new invitation' : 'New message';
  if (data.room_name && sender) body = `${sender}: ${body}`;
  const fromBot = data.sender?.startsWith('@circle-bot:');
  await self.registration.showNotification(data.room_name || (fromBot ? 'Circle' : sender) || 'Circle', {
    body,
    icon: new URL('icons/Icon-192.png', self.location).href,
    badge: new URL('icons/notification-badge.png', self.location).href,
    tag: data.room_id,
    renotify: Boolean(data.room_id),
    data: { room: data.room_id },
  });
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const room = event.notification.data?.room;
  event.waitUntil(
    windows().then(async (open) => {
      if (open.length) {
        open[0].postMessage({ circleRoom: room });
        return open[0].focus();
      }
      const path = room ? `#/rooms/${encodeURIComponent(room)}` : '';
      return clients.openWindow(new URL(path, self.location).href);
    }),
  );
});
