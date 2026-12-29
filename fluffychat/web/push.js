// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Notifications while Circle is closed (Web Push). The app asks for them in
// lib/circle/nudges/, gives the subscription to Synapse, and push_sw.js shows
// what arrives.
(function () {
  // Its own scope, so it doesn't get in the way of the app's service worker
  const SCOPE = 'circle-push/';
  // The Matrix device that has them on, in this browser
  const DEVICE = 'circle.push';

  const supported = () =>
    'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;

  const toBytes = (base64url) => {
    const base64 = base64url.replace(/-/g, '+').replace(/_/g, '/');
    return Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
  };
  const toText = (buffer) =>
    btoa(String.fromCharCode(...new Uint8Array(buffer)))
      .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

  async function registration() {
    const found = await navigator.serviceWorker.register('push_sw.js', { scope: SCOPE });
    if (found.active) return found;
    const worker = found.installing || found.waiting;
    await new Promise((resolve) => {
      worker.addEventListener('statechange', () => worker.state === 'activated' && resolve());
    });
    return found;
  }

  window.circlePush = {
    // Returns JSON for Synapse's pusher, or "" when it can't be done
    async subscribe(device) {
      // First of all, because browsers only ask right after a tap
      if (!supported() || (await Notification.requestPermission()) !== 'granted') return '';
      const config = await (await fetch('push.json')).json();
      if (!config.key) return '';
      const found = await registration();
      const subscription = await found.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: toBytes(config.key),
      });
      localStorage.setItem(DEVICE, device);
      return JSON.stringify({
        gateway: config.gateway,
        endpoint: subscription.endpoint,
        p256dh: toText(subscription.getKey('p256dh')),
        auth: toText(subscription.getKey('auth')),
      });
    },

    // Returns the key of the pusher to remove, or ""
    async unsubscribe() {
      localStorage.removeItem(DEVICE);
      if (!supported()) return '';
      const found = await navigator.serviceWorker.getRegistration(SCOPE);
      const subscription = await found?.pushManager.getSubscription();
      if (!subscription) return '';
      const key = toText(subscription.getKey('p256dh'));
      await subscription.unsubscribe();
      return key;
    },

    isOn: (device) => supported() && localStorage.getItem(DEVICE) === device,

    // Whether push_sw.js shows this notification, so the app must not show it too
    covers: (device) => window.circlePush.isOn(device) && !document.hasFocus(),
  };

  // A tap on a notification while Circle is open somewhere
  navigator.serviceWorker?.addEventListener('message', (event) => {
    if (event.data?.circleRoom) location.hash = '#/rooms/' + encodeURIComponent(event.data.circleRoom);
  });
})();
