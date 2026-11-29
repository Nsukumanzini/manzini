bool get browserPushSupported => false;
Future<String?> browserPushEndpoint() async => null;
Future<bool> requestBrowserPushPermission() async => false;
Future<String> subscribeToBrowserPush(String key) =>
    Future.error(UnsupportedError('Browser notifications are unavailable.'));
Future<void> unsubscribeFromBrowserPush() async {}

bool get browserPushPermissionGranted => false;
