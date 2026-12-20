// Port of angular/packages/platform-browser/src/browser/testability.ts: the
// `window` hooks that end-to-end test tools look for.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/testability.dart';

/// Makes the application's [Testability] available to end-to-end test tools
/// such as Protractor: `getAngularTestability`, `getAllAngularTestabilities`,
/// `getAllAngularRootElements` and `frameworkStabilizers` of `window`.
///
/// ```dart
/// await bootstrapApplication(AppNgDef, providers: [...provideProtractorTestingSupport()]);
/// ```
List<Object> provideProtractorTestingSupport() => provideTestability(BrowserGetTestability.new);

/// The [GetTestability] of the browser.
class BrowserGetTestability implements GetTestability {
  const BrowserGetTestability();

  @override
  void addToWindow(TestabilityRegistry registry) {
    globalContext['getAngularTestability'] = ((JSAny? element, [JSBoolean? findInAncestors]) {
      final testability = findTestabilityInTree(registry, element, findInAncestors?.toDart ?? true);
      if (testability == null) throw StateError('NG05103: Could not find testability for element.');
      return _toJs(testability);
    }).toJS;
    globalContext['getAllAngularTestabilities'] =
        (() => [for (final t in registry.getAllTestabilities()) _toJs(t)].toJS).toJS;
    globalContext['getAllAngularRootElements'] =
        (() => [for (final e in registry.getAllRootElements()) e as JSObject].toJS).toJS;

    void whenAllStable(JSFunction callback) {
      final testabilities = registry.getAllTestabilities();
      var count = testabilities.length;
      for (final testability in testabilities) {
        testability.whenStable(() {
          if (--count == 0) callback.callAsFunction();
        });
      }
    }

    final stabilizers = globalContext['frameworkStabilizers'] as JSArray<JSFunction>? ?? JSArray<JSFunction>();
    globalContext['frameworkStabilizers'] = stabilizers;
    stabilizers.callMethod<JSAny?>('push'.toJS, whenAllStable.toJS);
  }

  static JSObject _toJs(Testability testability) => JSObject()
    ..['isStable'] = testability.isStable.toJS
    ..['whenStable'] = ((JSFunction callback, [JSNumber? timeout]) {
      testability.whenStable(() => callback.callAsFunction(),
          timeout == null ? null : Duration(milliseconds: timeout.toDartDouble.toInt()));
    }).toJS
    ..['findProviders'] = ((JSAny? using, JSString provider, [JSBoolean? exactMatch]) => JSArray<JSAny?>()).toJS;

  @override
  Testability? findTestabilityInTree(TestabilityRegistry registry, Object? element, bool findInAncestors) {
    // ignore: invalid_runtime_check_with_js_interop_types
    web.Node? node = element is JSObject && element.isA<web.Node>() ? element as web.Node : null;
    while (node != null) {
      // Wrappers of the same node are not equal under dart2wasm.
      for (final root in registry.getAllRootElements()) {
        if ((root as web.Node).isSameNode(node)) return registry.getTestability(root);
      }
      if (!findInAncestors) return null;
      node = node.isA<web.ShadowRoot>() ? (node as web.ShadowRoot).host : node.parentNode;
    }
    return null;
  }
}
