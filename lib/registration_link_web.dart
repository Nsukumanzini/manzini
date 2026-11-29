import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('familyRegistrationInvite')
external JSString? get _invite;

@JS('clearFamilyRegistrationInvite')
external void _clear();

String? currentRegistrationInvite() =>
    globalContext.has('familyRegistrationInvite') ? _invite?.toDart : null;

void clearRegistrationInvite() {
  if (globalContext.has('clearFamilyRegistrationInvite')) _clear();
}
