// Shared helpers for the signal forms specs (Angular's TestBed equivalents).
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/effect.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';

/// A fresh environment injector (Angular's `TestBed.inject(Injector)`).
EnvironmentInjector newInjector() => Injector.create(providers: const []);

/// Form options bound to a fresh injector. Typed `FormOptions<Never>` so that
/// it does not take part in inferring the model type of `form()` (a generic
/// helper would infer `dynamic`); build [FormOptions] directly for specs
/// that use `submission`.
FormOptions<Never> opts({EnvironmentInjector? injector, String? name}) =>
    FormOptions<Never>(injector: injector ?? newInjector(), name: name);

/// Runs pending effects synchronously (Angular's `TestBed.tick()`).
void tick() => EffectScheduler.instance.flush();

/// Structural view of validation errors (Angular specs compare with toEqual).
List<(String, Object?, String?)> errs(List<ValidationError> errors) =>
    [for (final e in errors) (e.kind, e.fieldTree, e.message)];

/// `(kind, fieldTree, message)` record for [errs] comparisons.
(String, Object?, String?) err(String kind, FieldTree<Object?>? field, [String? message]) => (kind, field, message);

/// Lets timers, microtasks and effects settle (Angular's `appRef.whenStable()`).
Future<void> whenStable([int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    tick();
    await Future<void>.delayed(Duration.zero);
  }
  tick();
}
