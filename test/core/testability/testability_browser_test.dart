// The `window` hooks of `provideProtractorTestingSupport` (parts of
// angular/packages/platform-browser/test/browser/bootstrap_spec.ts and
// testability_spec.ts).
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:ngx_next/browser.dart';
import 'package:ngx_next/core.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'components.ngx.dart';

extension type _Testability._(JSObject _) implements JSObject {
  external bool isStable();
  external void whenStable(JSFunction callback, [int timeout]);
}

@JS()
external _Testability getAngularTestability(web.Node? element, [bool findInAncestors]);
@JS()
external JSArray<_Testability> getAllAngularTestabilities();
@JS()
external JSArray<web.Element> getAllAngularRootElements();
@JS()
external JSArray<JSFunction> get frameworkStabilizers;

void main() {
  late web.Element one;
  late web.Element two;

  setUp(() {
    one = web.document.createElement('testability-one');
    two = web.document.createElement('testability-two');
    web.document.body!
      ..append(one)
      ..append(two);
  });
  tearDown(() {
    one.remove();
    two.remove();
  });

  test('every application is registered by its root element', () async {
    final first = await bootstrapApplication(OneCmpNgDef, providers: [...provideProtractorTestingSupport()]);
    final second = await bootstrapApplication(TwoCmpNgDef, providers: [...provideProtractorTestingSupport()]);
    final registry = first.injector.get<TestabilityRegistry>(TestabilityRegistry);
    expect(second.injector.get<TestabilityRegistry>(TestabilityRegistry), same(registry));
    expect(registry.findTestabilityInTree(one), same(first.injector.get<Testability>(Testability)));
    expect(registry.findTestabilityInTree(two), same(second.injector.get<Testability>(Testability)));
    final inner = one.querySelector('i')!;
    expect(registry.findTestabilityInTree(inner), same(first.injector.get<Testability>(Testability)));
    expect(registry.findTestabilityInTree(inner, findInAncestors: false), isNull);

    expect(getAllAngularRootElements().toDart, [one, two]);
    expect(getAllAngularTestabilities().toDart, hasLength(2));
    expect(() => getAngularTestability(web.document.body), throwsA(anything));

    final tasks = first.injector.get<PendingTasks>(PendingTasks);
    await first.injector.get<ApplicationRef>(ApplicationRef).whenStable();
    final testability = getAngularTestability(inner);
    expect(testability.isStable(), isTrue);
    final removeTask = tasks.add();
    expect(testability.isStable(), isFalse);

    // Waits for every application.
    final stable = Completer<void>();
    frameworkStabilizers.toDart.last.callAsFunction(null, (() => stable.complete()).toJS);
    var timedOut = false;
    testability.whenStable((() => timedOut = true).toJS, 10);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect((timedOut, stable.isCompleted), (true, false));
    removeTask();
    await stable.future;

    first.injector.get<ApplicationRef>(ApplicationRef).destroy();
    expect(getAllAngularRootElements().toDart, [two]);
    second.injector.get<ApplicationRef>(ApplicationRef).destroy();
    expect(getAllAngularRootElements().toDart, isEmpty);
  });
}
