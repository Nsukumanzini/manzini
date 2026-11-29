import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('familyPushSupported')
external JSBoolean _supported();

@JS('familyPushPermissionGranted')
external JSBoolean _granted();

@JS('familyPushEndpoint')
external JSPromise<JSString?> _endpoint();

@JS('familyPushPermission')
external JSPromise<JSBoolean> _permission();

@JS('familyPushSubscribe')
external JSPromise<JSString> _subscribe(JSString key);

@JS('familyPushUnsubscribe')
external JSPromise<JSAny?> _unsubscribe();

bool get browserPushSupported =>
    globalContext.has('familyPushSupported') && _supported().toDart;

bool get browserPushPermissionGranted =>
    globalContext.has('familyPushPermissionGranted') && _granted().toDart;

Future<String?> browserPushEndpoint() async =>
    (await _endpoint().toDart)?.toDart;
Future<bool> requestBrowserPushPermission() async =>
    (await _permission().toDart).toDart;
Future<String> subscribeToBrowserPush(String key) async =>
    (await _subscribe(key.toJS).toDart).toDart;
Future<void> unsubscribeFromBrowserPush() async {
  await _unsubscribe().toDart;
}
