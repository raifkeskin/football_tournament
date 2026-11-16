// Web Push service worker. Flutter'ın kendi service worker'ı kök kapsamda
// kendini sildiği için bu dosya ayrı kapsamla ("/push/") kaydedilir.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (_) {
    data = { title: 'Master Futbol', body: event.data ? event.data.text() : '' };
  }
  // Katılım sorgusu: kişisel anahtarla bildirimden cevap (attend).
  const a = data.attend && data.attend.k && data.attend.poll ? data.attend : null;
  event.waitUntil(
    self.registration.showNotification(data.title || 'Master Futbol', {
      body: data.body || '',
      icon: '/icons/Icon-maskable-192.png',
      badge: '/icons/Icon-maskable-192.png',
      tag: data.tag || undefined,
      data: { url: data.url || '/', attend: a },
      actions: a
        ? [
            { action: 'attend-yes', title: 'Geliyorum' },
            { action: 'attend-no', title: 'Gelemiyorum' },
          ]
        : undefined,
    }),
  );
});

/** Bildirim düğmesinden katılım cevabı; sonuç kısa bir bildirimle söylenir. */
async function answerAttend(n, status) {
  const a = n.data.attend;
  let ok = false;
  try {
    const res = await fetch(a.api + '/rest/v1/rpc/attendance_link_answer', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        apikey: a.key,
        Authorization: 'Bearer ' + a.key,
      },
      body: JSON.stringify({ p_token: a.k, p_poll_id: a.poll, p_status: status }),
    });
    ok = res.ok;
  } catch (_) {
    ok = false;
  }
  await self.registration.showNotification(
    ok ? (status === 'yes' ? 'Kaydedildi: Geliyorsun' : 'Kaydedildi: Gelemiyorsun')
       : 'Cevap kaydedilemedi',
    {
      body: ok ? n.body : 'Uygulamayı açıp tekrar dene.',
      icon: '/icons/Icon-maskable-192.png',
      badge: '/icons/Icon-maskable-192.png',
      tag: n.tag || undefined,
      silent: true,
      data: { url: n.data.url || '/' },
    },
  );
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const n = event.notification;
  if ((event.action === 'attend-yes' || event.action === 'attend-no') && n.data && n.data.attend) {
    event.waitUntil(answerAttend(n, event.action === 'attend-yes' ? 'yes' : 'no'));
    return;
  }
  const url = new URL((event.notification.data && event.notification.data.url) || '/', self.location.origin).href;
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
      for (const c of list) {
        if (c.url.startsWith(self.location.origin) && 'focus' in c) {
          // Açık uygulama ilgili ekranı kendisi açar.
          c.postMessage({ type: 'push-open', url });
          return c.focus();
        }
      }
      return self.clients.openWindow(url);
    }),
  );
});
