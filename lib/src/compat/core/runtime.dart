// Runtime of the code the ngx compiler generates for AngularDart-dialect
// libraries (imported `as ngxc` next to `package:ngx_next/runtime.dart`).
// Not a public API.
library;

import '../../core/di/injector.dart' as core;
import '../../core/view/view.dart' show ElementRef;

export 'crash_detection.dart' show ViewCrashDetection;
export 'di.dart'
    show Injector, compatInjector, compatProviders, generatedInjector, multiValue, registerClassFactory, registerFunctionFactory;
export 'linker.dart' show ComponentFactory, ComponentLoader;

/// The host element of the directive being created (constructor parameters
/// typed `Element` / `HtmlElement` / `HTMLElement`), as `dynamic` so it is
/// passed to a `dart:html` or a `package:web` parameter alike.
dynamic hostElement({bool optional = false}) =>
    core.inject<ElementRef<Object>?>(ElementRef, optional: optional)?.nativeElement;
