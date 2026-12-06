// Internal JS helpers for the event-dispatch port (web-only). Not part of the
// Angular sources: these replace TypeScript idioms (`Object.create(null)`,
// `Object.defineProperty`, JS truthiness, `for...in`, `Date.now()`,
// `Symbol.for`, untyped property access) without relying on Dart identity,
// Expando or hash maps of JS objects, so the code stays dart2js- and
// dart2wasm-friendly.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

final JSObject _object = globalContext['Object'] as JSObject;
final JSObject _date = globalContext['Date'] as JSObject;
final JSObject _symbol = globalContext['Symbol'] as JSObject;

/// `Object.create(null)`.
///
/// (`callMethod` treats a `null` argument as "not passed", which would call
/// `Object.create()`; the var-args form passes an explicit JS `null`.)
JSObject objectCreateNull() =>
    _object.callMethodVarArgs<JSObject>('create'.toJS, <JSAny?>[null]);

/// `Object.defineProperty(target, property, {value, configurable})`.
void defineValueProperty(
  JSObject target,
  String property,
  JSAny? value, {
  bool configurable = false,
}) {
  final descriptor = JSObject()
    ..['value'] = value
    ..['configurable'] = configurable.toJS;
  _object.callMethod<JSAny?>(
    'defineProperty'.toJS,
    target,
    property.toJS,
    descriptor,
  );
}

/// `Date.now()` (read from JS so it can be stubbed like Angular's tests do).
double dateNow() => _date.callMethod<JSNumber>('now'.toJS).toDartDouble;

/// `Symbol.for(key)`.
JSAny symbolFor(String key) => _symbol.callMethod<JSAny>('for'.toJS, key.toJS);

/// JavaScript truthiness (`!!value`).
bool isTruthy(JSAny? value) => value != null && value.isTruthy.toDart;

/// `target[property]` (untyped).
JSAny? readProperty(JSObject target, String property) =>
    target.getProperty<JSAny?>(property.toJS);

/// `target[property]` if it is a JS number, `null` otherwise.
num? numberProperty(JSObject target, String property) {
  final value = readProperty(target, property);
  if (value == null || !value.typeofEquals('number')) return null;
  return (value as JSNumber).toDartDouble;
}

/// `target[property]` if it is a JS string, `null` otherwise.
String? stringProperty(JSObject target, String property) {
  final value = readProperty(target, property);
  if (value == null || !value.typeofEquals('string')) return null;
  return (value as JSString).toDart;
}

/// `target[property] || fallback` for string properties: returns the
/// property if it is a non-empty string, `null` otherwise.
String? nonEmptyStringProperty(JSObject target, String property) {
  final value = stringProperty(target, property);
  return value == null || value.isEmpty ? null : value;
}

/// The keys a JavaScript `for (const key in target)` loop visits: enumerable
/// string keys of the object and its prototype chain, own keys first, keys
/// shadowed by a nearer (even non-enumerable) property skipped.
List<String> forInKeys(JSObject target) {
  final seen = <String>{};
  final keys = <String>[];
  JSObject? current = target;
  while (current != null) {
    final names = _object
        .callMethod<JSArray<JSString>>('getOwnPropertyNames'.toJS, current)
        .toDart;
    for (final jsName in names) {
      final name = jsName.toDart;
      if (!seen.add(name)) continue;
      final descriptor = _object.callMethod<JSObject?>(
        'getOwnPropertyDescriptor'.toJS,
        current,
        jsName,
      );
      if (descriptor != null && isTruthy(descriptor['enumerable'])) {
        keys.add(name);
      }
    }
    current = _object.callMethod<JSObject?>('getPrototypeOf'.toJS, current);
  }
  return keys;
}
