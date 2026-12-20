// Ported from ngtest 5.0.0-dev.3 `lib/src/frontend/fixture.dart`.
// Copyright 2016, the Dart project authors. BSD license: see the LICENSE file
// in this directory.
//
// DOM values are the test platform's nodes: `package:web` (or `dart:html`)
// elements in browsers, server DOM elements in the VM. [rootElement] is
// `dynamic`, as ngdart's `ComponentRef.location`; the ngx_test entry point
// types it as a `package:web` `Element` in browsers (web.dart).
library;

import '../../core/application_ref.dart' show ApplicationRef;
import '../../core/render/dom_adapter.dart' show DomAdapter;
import '../../core/view/view.dart' as core show ComponentRef;
import '../core/di.dart' show compatInjector;
import '../core/linker.dart' show updateComponent;
import 'bed.dart';
import 'stabilizer.dart';

/// Inject a service for [tokenOrType] from [fixture].
///
/// This is for compatibility reasons only and should not be used otherwise.
T injectFromFixture<T>(NgTestFixture<void> fixture, Object tokenOrType) {
  return compatInjector(fixture._rootComponentRef.injector).get(tokenOrType) as T;
}

class NgTestFixture<T> {
  final ApplicationRef _applicationRef;
  final core.ComponentRef<Object?> _rootComponentRef;
  final NgTestStabilizer _testStabilizer;

  factory NgTestFixture(
    ApplicationRef applicationRef,
    core.ComponentRef<Object?> rootComponentRef,
    NgTestStabilizer testStabilizer,
  ) = NgTestFixture<T>._;

  NgTestFixture._(
    this._applicationRef,
    this._rootComponentRef,
    this._testStabilizer,
  );

  DomAdapter get _dom => _applicationRef.injector.get<DomAdapter>(DomAdapter);

  /// Destroys the test case, returning a future that completes after disposed.
  ///
  /// In most cases, it is preferable to use `disposeAnyRunningTest`.
  Future<void> dispose() async {
    await update();
    // Remove the test bed's host element.
    _dom.remove(_applicationRef.renderer.parentNode(rootElement as Object)!);
    // Destroys the components, then the application's services; the
    // component styles are removed with the application's styles host.
    _applicationRef.destroy();
    activeTest = null;
  }

  /// Root element.
  dynamic get rootElement => _rootComponentRef.hostElement;

  /// Returns a future that completes after the DOM is reported stable.
  ///
  /// It is import to `update` before making an assertion on the DOM, as Angular
  /// (and other services) could be waiting (asynchronously) to make a change -
  /// and often you'd want to assert against the _final_ state.
  ///
  /// #Example use
  /// ```dart
  /// expect(fixture.text, contains('Loading...'));
  /// await fixture.update();
  /// expect(fixture.text, contains('Hello World'));
  /// ```
  ///
  /// Optionally, pass a [run] to run _before_ stabilizing:
  /// await fixture.update((c) {
  ///   c.value = 5;
  /// });
  /// expect(fixture.text, contains('5 little piggies'));
  Future<void> update([void Function(T instance)? run]) {
    return _testStabilizer.stabilize(runAndTrackSideEffects: () {
      if (run != null) {
        Future<void>.sync(() {
          updateComponent(_rootComponentRef, (instance) => run(instance as T));
        });
      }
    });
  }

  /// All text nodes within the fixture.
  ///
  /// Provided as a convenience to do simple `expect` matchers.
  String? get text => _dom.textContent(rootElement as Object);

  /// A component instance to use for read-only operations (expect, assert)
  /// ONLY.
  ///
  /// Warning this instance is not stabilized and so the test will not be in a
  /// stable state likely leading to unexpected results. State changes to
  /// the instance should be done through the `update` call, or external
  /// stabilized mechanism such as page objects. Use this **ONLY** for simple
  /// expects of the instance state.
  ///
  /// #Example
  /// ```dart
  /// await fixture.update((c) {
  ///   c.value = 5;
  /// });
  /// expect(fixture.assertOnlyInstance.square, 25, reason:
  ///     'Instance should square the number');
  T get assertOnlyInstance => _rootComponentRef.instance as T;
}
