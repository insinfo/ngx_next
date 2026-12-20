// The JavaScript API of `Testability` (ngdart 8.0.0-dev.4
// lib/src/testability/js_impl.dart).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'testability.dart';

/// Makes [registry] available to JavaScript. The registries of every
/// application of the page, which may be separate programs, are in
/// `ngTestabilityRegistries`; the first one defines the functions that tools
/// call.
void addToWindow(TestabilityRegistry registry) {
  final existing = globalContext['ngTestabilityRegistries'] as JSArray<JSObject>?;
  final registries = existing ?? JSArray<JSObject>();
  if (existing == null) {
    globalContext['ngTestabilityRegistries'] = registries;
    globalContext['getAngularTestability'] = ((JSObject element) {
      for (final registry in registries.toDart) {
        final testability = registry.callMethod<JSObject?>('getAngularTestability'.toJS, element);
        if (testability != null) return testability;
      }
      return null;
    }).toJS;
    globalContext['getAllAngularTestabilities'] = (() => _all(registries).toJS).toJS;
    final stabilizers = globalContext['frameworkStabilizers'] as JSArray<JSFunction>? ?? JSArray<JSFunction>();
    globalContext['frameworkStabilizers'] = stabilizers;
    stabilizers.callMethod<JSAny?>(
        'push'.toJS,
        ((JSFunction callback) {
          final testabilities = _all(registries);
          var pending = testabilities.length;
          void decrement() {
            if (--pending == 0) callback.callAsFunction();
          }

          for (final testability in testabilities) {
            testability.callMethod<JSAny?>('whenStable'.toJS, decrement.toJS);
          }
        }).toJS);
  }
  registries.callMethod<JSAny?>(
      'push'.toJS,
      JSObject()
        ..['getAngularTestability'] = ((JSObject element) {
          final testability = registry.testabilityFor(element);
          return testability == null ? null : _toJs(testability);
        }).toJS
        ..['getAllAngularTestabilities'] = (() => [for (final t in registry.allTestabilities) _toJs(t)].toJS).toJS);
}

List<JSObject> _all(JSArray<JSObject> registries) => [
      for (final registry in registries.toDart)
        ...registry.callMethod<JSArray<JSObject>>('getAllAngularTestabilities'.toJS).toDart,
    ];

JSObject _toJs(Testability testability) => JSObject()
  ..['isStable'] = (() => testability.isStable).toJS
  ..['whenStable'] = ((JSFunction callback) => testability.whenStable(() => callback.callAsFunction())).toJS;
