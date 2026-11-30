import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('manzini/family_push');
bool get isAndroidApp =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<bool> androidDevicePushSupported() async {
  if (!isAndroidApp) return false;
  try {
    return await _channel.invokeMethod<bool>('available') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<String?> androidDeviceToken(String owner, {bool enable = false}) =>
    _channel.invokeMethod<String>(enable ? 'enable' : 'token', owner);
Future<void> disableAndroidDevice() => _channel.invokeMethod<void>('disable');

Future<Map<String, String>?> launchNotification() =>
    _channel.invokeMapMethod<String, String>('takeNotification');

void listenForAndroidNotifications(void Function(Map<String, String>)? open) {
  if (!isAndroidApp) return;
  _channel.setMethodCallHandler(
    open == null
        ? null
        : (message) async {
            if (message.method == 'notificationOpened') {
              final destination = await launchNotification();
              if (destination != null) open(destination);
            }
          },
  );
}

Future<void> openAndroidWebApp() => _channel.invokeMethod<void>('openWebApp');

Future<bool> androidAlertsAllowed() async =>
    await _channel.invokeMethod<bool>('alertsAllowed') ?? false;
