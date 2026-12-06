// Browser implementation of the keyboard helpers of the compat RouterLink.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// The legacy `keyCode` of the native keyboard event [nativeEvent], or null
/// when it has none (AngularDart's RouterLink compares it with
/// `KeyCode.ENTER`).
int? nativeKeyCode(Object nativeEvent) {
  final keyCode = (nativeEvent as JSObject).getProperty<JSAny?>('keyCode'.toJS);
  if (keyCode == null || !keyCode.isA<JSNumber>()) return null;
  return (keyCode as JSNumber).toDartInt;
}
