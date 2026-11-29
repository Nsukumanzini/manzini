(() => {
  const supported = () => isSecureContext && 'serviceWorker' in navigator &&
    'PushManager' in window && 'Notification' in window;

  async function getSubscription() {
    if (!supported()) return null;
    const registration = await navigator.serviceWorker.getRegistration(document.baseURI);
    if (!registration?.active || !registration.active.scriptURL.endsWith('/family-push-worker.js')) return null;
    return registration.pushManager.getSubscription();
  }

  // Refresh an existing worker without waiting for it during startup.
  if (supported()) {
    navigator.serviceWorker.getRegistration(document.baseURI).then((registration) => {
      if (registration?.active?.scriptURL.endsWith('/family-push-worker.js')) {
        return registration.update();
      }
    }).catch(() => {});
  }

  window.familyPushSupported = supported;
  window.familyPushPermissionGranted = () => supported() && Notification.permission === 'granted';
  window.familyPushEndpoint = async () => (await getSubscription())?.endpoint ?? null;
  window.familyPushUnsubscribe = async () => (await getSubscription())?.unsubscribe();
  window.familyPushPermission = async () => supported() && await Notification.requestPermission() === 'granted';
  window.familyPushSubscribe = async (publicKey) => {
    const url = new URL('family-push-worker.js', document.baseURI);
    const options = { scope: new URL('./', url).pathname };
    const registration = await navigator.serviceWorker.register(url, options);
    if (!registration.active || !registration.active.scriptURL.endsWith('/family-push-worker.js')) {
      const worker = registration.installing ?? registration.waiting;
      if (worker) {
        await new Promise((resolve, reject) => {
          const timeout = setTimeout(reject, 7000, new Error('Notification worker did not start.'));
          const changed = () => {
            if (worker.state !== 'activated' && worker.state !== 'redundant') return;
            clearTimeout(timeout);
            worker.removeEventListener('statechange', changed);
            if (worker.state === 'activated') resolve();
            else reject(new Error('Notification worker could not start.'));
          };
          worker.addEventListener('statechange', changed);
          changed();
        });
      }
    }
    const subscription = await registration.pushManager.getSubscription() ??
      await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: publicKey });
    return JSON.stringify(subscription);
  };
})();
