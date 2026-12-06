// Shared helpers for the signal forms specs (Angular's TestBed equivalents).
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/effect.dart';
import 'package:ngx_next/src/core/view/control.dart';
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

/// The [ControlDirectiveHost] the compiler creates for a native control or a
/// ControlValueAccessor host without other directive inputs (e.g.
/// `<input [formField]="f">`).
class ElementHost implements ControlDirectiveHost {
  ElementHost(this.nativeElement, String tagName) : descriptor = '<${tagName.toLowerCase()}>';

  @override
  final Object nativeElement;

  @override
  final String descriptor;

  @override
  bool get hasPassThrough => false;

  @override
  Object? get customControl => null;

  @override
  bool setInputOnDirectives(String inputName, Object? value,
          [bool Function(Object? currentValue, Object directive)? writePredicate]) =>
      false;

  @override
  bool customControlHasInput(String inputName) => false;

  @override
  void listenToCustomControlModel(void Function(Object? value) listener) => throw StateError('no custom control');

  @override
  void listenToCustomControlOutput(String outputName, void Function() listener) =>
      throw StateError('no custom control');

  @override
  void setCustomControlModelInput(Object? value) => throw StateError('no custom control');
}

/// Runs the control directive hooks of [dir] as a compiled view does:
/// `ngControlCreate` once, then `ngControlUpdate` on every "update pass" (an
/// effect standing in for the template's reactive consumer).
void runControlHooks(FormField dir, Object element, String tagName) {
  final host = ElementHost(element, tagName);
  dir.ngControlCreate(host);
  final ref = effect((_) => dir.ngControlUpdate(host), manualCleanup: true);
  dir.destroyRef.onDestroy(ref.destroy);
}
