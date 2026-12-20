// Port of angular/packages/core/src/application/application_init.ts.
import 'dart:async';

import 'di/injector.dart';

/// Functions run (and awaited) before the root component is bootstrapped.
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> APP_INITIALIZER = InjectionToken<List<Object?>>('Application Initializer');

/// `provideAppInitializer(() => ...)`: the function runs in the injection
/// context and may return a Future, which bootstrap awaits.
Provider provideAppInitializer(FutureOr<void> Function() initializer) =>
    FactoryProvider(APP_INITIALIZER, () => initializer, multi: true);

/// The state of running the functions of [APP_INITIALIZER] and
/// [provideAppInitializer].
class ApplicationInitStatus {
  final List<Object?> _initializers = inject<List<Object?>?>(APP_INITIALIZER, optional: true) ?? const [];
  final Injector _injector = inject<Injector>(Injector);
  final DestroyRef _destroyRef = inject<DestroyRef>(DestroyRef);
  final Completer<void> _completer = Completer<void>();
  bool _started = false;
  bool _done = false;

  /// Whether all the initializers completed.
  bool get done => _done;

  /// Completes when the initializers are done, or with the error of the
  /// first one that fails. It also completes, with [done] false, when the
  /// application is destroyed before.
  Future<void> get donePromise => _completer.future;

  /// Runs the initializers, once. Internal: called by the bootstrap.
  void runInitializers() {
    if (_started) return;
    _started = true;
    final pending = <Future<void>>[];
    for (final initializer in _initializers) {
      if (_destroyRef.destroyed) break;
      final result = runInInjectionContext(_injector, initializer! as FutureOr<void> Function());
      if (result is Future<void>) pending.add(result);
    }

    if (_destroyRef.destroyed) {
      for (final future in pending) {
        future.ignore();
      }
      _completer.complete();
    } else if (pending.isEmpty) {
      _complete();
    } else {
      final unregisterDestroy = _destroyRef.onDestroy(() {
        if (!_completer.isCompleted) _completer.complete();
      });
      Future.wait(pending).then<void>((_) {
        unregisterDestroy();
        if (!_destroyRef.destroyed) _complete();
      }, onError: (Object error, StackTrace stackTrace) {
        unregisterDestroy();
        // Reported by the bootstrap, which awaits the future.
        _completer.future.ignore();
        if (!_destroyRef.destroyed) _completer.completeError(error, stackTrace);
      });
    }
  }

  void _complete() {
    _done = true;
    _completer.complete();
  }
}
