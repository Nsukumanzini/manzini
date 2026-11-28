{{flutter_js}}
{{flutter_build_config}}

const failStartup = (error) => window.manziniStartupFailed(error);
const software = new URL(location.href).searchParams.get('render') === 'software';

_flutter.loader.load({
  config: { canvasKitForceCpuOnly: software },
  onEntrypointLoaded: async (engineInitializer) => {
    try {
      const appRunner = await engineInitializer.initializeEngine({
        canvasKitForceCpuOnly: software,
      });
      await appRunner.runApp();
    } catch (error) {
      failStartup(error);
    }
  },
}).catch(failStartup);

// An older Flutter worker may still be registered. Clear it without
// delaying the first frame or reloading an open session.
try {
  const workerUrl = new URL('flutter_service_worker.js', document.baseURI);
  navigator.serviceWorker?.getRegistration(workerUrl.href).then((registration) => {
    const workers = [registration?.active, registration?.waiting, registration?.installing];
    if (workers.some((worker) => worker && new URL(worker.scriptURL).pathname === workerUrl.pathname)) {
      return registration.unregister();
    }
  }).catch((error) => console.warn('Could not retire the old Flutter service worker', error));
} catch (error) {
  console.warn('Service worker storage is unavailable', error);
}
