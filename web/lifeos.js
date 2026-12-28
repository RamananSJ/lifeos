// Browser features used by lib/core/platform.dart.
(() => {
  const bytes = (b64) => Uint8Array.from(atob(b64.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
  const base64 = (buffer) => {
    let text = '';
    for (const b of new Uint8Array(buffer)) text += String.fromCharCode(b);
    return btoa(text);
  };
  const supported = () => 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  const worker = async () => {
    await navigator.serviceWorker.register('push-sw.js');
    return navigator.serviceWorker.ready;
  };
  const keyFor = async (password, salt, usage) => {
    const raw = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveKey']);
    return crypto.subtle.deriveKey({ name: 'PBKDF2', salt, iterations: 600000, hash: 'SHA-256' }, raw,
      { name: 'AES-GCM', length: 256 }, false, usage);
  };

  // The diary key lives only in this page's memory, so reloading or locking forgets it.
  let diary = null;
  const openEntry = async (key, box) => {
    const [, iv, data] = box.split('.');
    return new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: bytes(iv) }, key, bytes(data)));
  };

  window.lifeos = {
    // An entry is "salt.iv.data". With a sample entry, the passphrase must open it; without one, it is new.
    async diaryUnlock(passphrase, sample) {
      const salt = sample ? sample.split('.')[0] : base64(crypto.getRandomValues(new Uint8Array(16)));
      const key = await keyFor(passphrase, bytes(salt), ['encrypt', 'decrypt']);
      if (sample) {
        try { await openEntry(key, sample); } catch (_) { return false; }
      }
      diary = { salt, key };
      return true;
    },
    diaryOpen: () => diary !== null,
    diaryLock() { diary = null; },
    async diaryEncrypt(text) {
      if (!diary) throw new Error('Unlock your diary first.');
      const { salt, key } = diary;
      const iv = crypto.getRandomValues(new Uint8Array(12));
      const data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(text));
      return [salt, base64(iv), base64(data)].join('.');
    },
    async diaryDecrypt(box) {
      if (!diary) throw new Error('Unlock your diary first.');
      return openEntry(diary.key, box);
    },
    async copy(text) { await navigator.clipboard.writeText(text); },
    // Opens the GPay app. There is no link that can fill in a group split.
    openGPay() {
      location.href = /android/i.test(navigator.userAgent)
        ? 'intent://upi/#Intent;scheme=tez;package=com.google.android.apps.nbu.paisa.user;end'
        : 'gpay://';
    },
    // unsupported | denied | off | on
    async pushStatus() {
      if (!supported()) return 'unsupported';
      if (Notification.permission === 'denied') return 'denied';
      const registration = await navigator.serviceWorker.getRegistration();
      return registration && await registration.pushManager.getSubscription() ? 'on' : 'off';
    },
    async subscribe(publicKey) {
      if (!supported()) throw new Error('This browser does not support notifications.');
      if (await Notification.requestPermission() !== 'granted') throw new Error('Notifications were not allowed.');
      const registration = await worker();
      const subscription = await registration.pushManager.getSubscription() ??
        await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(publicKey) });
      return JSON.stringify(subscription);
    },
    async unsubscribe() {
      const registration = supported() ? await navigator.serviceWorker.getRegistration() : null;
      const subscription = registration && await registration.pushManager.getSubscription();
      if (!subscription) return '';
      const { endpoint } = subscription;
      await subscription.unsubscribe();
      return endpoint;
    },
    onRoute(callback) {
      navigator.serviceWorker?.addEventListener('message', (e) => {
        if (e.data?.lifeosRoute) callback(e.data.lifeosRoute);
      });
    },
    load: (key) => localStorage.getItem('lifeos.' + key) ?? '',
    store(key, value) { value ? localStorage.setItem('lifeos.' + key, value) : localStorage.removeItem('lifeos.' + key); },
    timezone: () => Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC',
    device: () => navigator.userAgent.slice(0, 200),
    openUrl(url) { window.open(url, '_blank', 'noopener'); },
    async share(text) {
      if (navigator.share) {
        try { await navigator.share({ text }); } catch (e) { if (e.name !== 'AbortError') throw e; }
        return true;
      }
      return false;
    },
    download(name, text, type) {
      const url = URL.createObjectURL(new Blob([text], { type }));
      const a = Object.assign(document.createElement('a'), { href: url, download: name });
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 10000);
    },
    pickFile: () => new Promise((resolve, reject) => {
      const input = Object.assign(document.createElement('input'), { type: 'file', accept: '.json,application/json' });
      input.onchange = () => input.files[0] ? input.files[0].text().then(resolve, reject) : resolve('');
      input.oncancel = () => resolve('');
      input.click();
    }),
    async encrypt(text, password) {
      const salt = crypto.getRandomValues(new Uint8Array(16));
      const iv = crypto.getRandomValues(new Uint8Array(12));
      const data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await keyFor(password, salt, ['encrypt']),
        new TextEncoder().encode(text));
      return JSON.stringify({ app: 'lifeos', version: 1, salt: base64(salt), iv: base64(iv), data: base64(data) });
    },
    async decrypt(file, password) {
      const box = JSON.parse(file);
      if (box.app !== 'lifeos' || box.version !== 1) throw new Error('This is not a LifeOS backup.');
      const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: bytes(box.iv) },
        await keyFor(password, bytes(box.salt), ['decrypt']), bytes(box.data));
      return new TextDecoder().decode(plain);
    },
  };
})();
