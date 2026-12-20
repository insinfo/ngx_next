// The JavaScript API of `Testability`, as end-to-end test tools use it, in an
// application started by `runApp`.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'testability_browser_test.ngx.dart' as ng;

@GenerateInjector([testabilityProvider])
final InjectorFactory appInjector = ng.appInjector$Injector;

@Component(selector: 'testable-app', template: '<p>{{text}}</p>', styles: ['p { color: rgb(1, 2, 3); }'])
class TestableApp {
  String text = 'loading';

  void load() => Timer(const Duration(milliseconds: 5), () => text = 'loaded');
}

@Component(selector: 'plain-app', template: 'plain')
class PlainApp {}

void main() {
  JSObject? testabilityOf(Object element) =>
      globalContext.callMethod<JSObject?>('getAngularTestability'.toJS, element as JSObject);

  test('runApp registers the testability of the application', () async {
    final ref = runApp<TestableApp>(ng.TestableAppNgFactory, createInjector: appInjector);
    addTearDown(ref.destroy);
    final root = ref.location as web.Element;
    final testability = testabilityOf(root)!;
    bool isStable() => testability.callMethod<JSBoolean>('isStable'.toJS).toDart;
    expect(isStable(), isTrue);

    (ref.injector.get(NgZone) as NgZone).run(() => ref.instance.load());
    expect(isStable(), isFalse);
    final stable = Completer<void>();
    testability.callMethod<JSAny?>('whenStable'.toJS, (() => stable.complete()).toJS);
    await stable.future;
    expect(root.textContent, 'loaded');

    final all = globalContext.callMethod<JSArray<JSObject>>('getAllAngularTestabilities'.toJS);
    expect(all.toDart, isNotEmpty);
    final stabilized = Completer<void>();
    final stabilizers = (globalContext['frameworkStabilizers'] as JSArray<JSFunction>).toDart;
    stabilizers.last.callAsFunction(null, (() => stabilized.complete()).toJS);
    await stabilized.future;
  });

  test('an application that does not provide it is not registered', () {
    final app = runApp<TestableApp>(ng.TestableAppNgFactory, createInjector: appInjector);
    addTearDown(app.destroy);
    final plain = runApp<PlainApp>(ng.PlainAppNgFactory);
    addTearDown(plain.destroy);
    expect(testabilityOf(plain.location as Object), isNull);
  });

  test('debugClearComponentStyles removes the styles of the components', () {
    Iterable<String?> styles() {
      final elements = web.document.querySelectorAll('head style');
      return [for (var i = 0; i < elements.length; i++) elements.item(i)!.textContent].where((s) => s!.contains('rgb(1, 2, 3)'));
    }

    final ref = runApp<TestableApp>(ng.TestableAppNgFactory, createInjector: appInjector);
    addTearDown(ref.destroy);
    expect(styles(), isNotEmpty);
    debugClearComponentStyles();
    expect(styles(), isEmpty);
  });
}
