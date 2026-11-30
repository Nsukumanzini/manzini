{{flutter_js}}
{{flutter_build_config}}

const startupUrl = new URL(location.href);
const software = startupUrl.searchParams.get('render') === 'software';
const config = { canvasKitForceCpuOnly: software };
let firstFrame = false;
window.addEventListener('flutter-first-frame', () => { firstFrame = true; }, { once: true });

_flutter.loader.load({
  config,
  onEntrypointLoaded: async (engineInitializer) => {
    let appRunner;
    try {
      appRunner = await engineInitializer.initializeEngine(config);
    } catch (error) {
      // A rejected graphics engine cannot safely restart in the same document.
      if (!software && !firstFrame) {
        startupUrl.searchParams.set('render', 'software');
        location.replace(startupUrl.href);
        return;
      }
      window.manziniStartupFailed(error);
      return;
    }
    try {
      await appRunner.runApp();
    } catch (error) {
      window.manziniStartupFailed(error);
    }
  },
}).catch(window.manziniStartupFailed);

// Retire the generated worker from older releases without blocking startup.
navigator.serviceWorker?.getRegistration().then((registration) => {
  const workers = [registration?.active, registration?.waiting, registration?.installing];
  if (workers.some((worker) => worker && new URL(worker.scriptURL).pathname.endsWith('/flutter_service_worker.js'))) {
    return registration.unregister();
  }
}).catch((error) => console.warn('Could not retire the old Flutter service worker', error));
