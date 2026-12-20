// Runtime of the code the ngx compiler generates for AngularDart-dialect
// libraries (imported `as ngxc` next to `package:ngx_next/runtime.dart`).
// Not a public API.
library;

import '../../core/di/injector.dart' as core;
import '../../core/render/renderer.dart' show Renderer;
import '../../core/view/view.dart'
    show
        ElementRef,
        ExpressionChangedAfterItHasBeenCheckedError,
        isInCheckNoChangesMode,
        looseIdentical,
        ngDevModeEnabled,
        unset;
import 'debugging.dart' show debugChecksAllBindings;

export 'crash_detection.dart' show ViewCrashDetection;
export 'di.dart'
    show
        Injector,
        compatInjector,
        compatProviders,
        componentProviders,
        componentViewProviders,
        generatedInjector,
        multiValue,
        registerClassFactory,
        registerFunctionFactory;
export 'linker.dart' show ComponentFactory, ComponentLoader, NgContentRef, TemplateRef;

/// The host element of the directive being created (constructor parameters
/// typed `Element` / `HtmlElement` / `HTMLElement`), as `dynamic` so it is
/// passed to a `dart:html` or a `package:web` parameter alike.
dynamic hostElement({bool optional = false}) =>
    core.inject<ElementRef<Object>?>(ElementRef, optional: optional)?.nativeElement;

/// Writes the value of `[class]` (ngdart `updateChildClass`): it replaces all
/// the classes of [element], those of its `class` attribute too. Lists and
/// maps, which ngdart did not take, are those of Angular's `[class]`.
void setClasses(Renderer renderer, Object element, Object? value) {
  final classes = switch (value) {
    Iterable<Object?>() => value.join(' '),
    Map<Object?, Object?>() => [
        for (final MapEntry(:key, :value) in value.entries)
          if (value == true) key
      ].join(' '),
    _ => '${value ?? ''}',
  };
  renderer.setAttribute(element, 'class', classes);
}

/// The binding comparison of AngularDart views (ngdart `checkBinding`):
/// true when [newValue] is not identical to [oldValue] (the generated code
/// then stores it and updates the DOM).
///
/// In the dev-mode check pass, values are compared as ngdart did by default
/// (`_DevModeEquality`): two objects that are neither primitives (`null`,
/// `bool`, `num`, `String`) nor iterables are considered equal, so a getter
/// returning a new object at each read does not throw; iterables are compared
/// element by element (unless `debugCheckBindings` is on). Values that differ throw
/// [ExpressionChangedAfterItHasBeenCheckedError]; nothing is updated.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool bindingUpdated(Object? oldValue, Object? newValue) {
  if (looseIdentical(oldValue, newValue)) return false;
  if (ngDevModeEnabled && isInCheckNoChangesMode && !identical(oldValue, unset)) {
    if (!debugChecksAllBindings && _devModeEqual(oldValue, newValue)) return false;
    throw ExpressionChangedAfterItHasBeenCheckedError(oldValue, newValue);
  }
  return true;
}

bool _devModeEqual(Object? a, Object? b) {
  if (a is Iterable<Object> && b is Iterable<Object>) {
    final ia = a.iterator, ib = b.iterator;
    while (true) {
      final hasA = ia.moveNext();
      if (hasA != ib.moveNext()) return false;
      if (!hasA) return true;
      if (!_devModeEqual(ia.current, ib.current)) return false;
    }
  }
  if (a is! Iterable<Object> && !_isPrimitive(a) && b is! Iterable<Object> && !_isPrimitive(b)) return true;
  return looseIdentical(a, b);
}

bool _isPrimitive(Object? v) => v == null || v is num || v is bool || v is String;
