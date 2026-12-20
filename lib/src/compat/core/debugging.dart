// The debugging functions and the deprecated change detection extensions of
// ngdart 8.0.0-dev.4 (`src/devtools.dart`, `src/runtime/check_binding.dart`,
// `src/core/change_detection/change_detector_ref.dart`).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../core/view/view.dart' show ChangeDetectorRef;

/// Whether the dev-mode check pass compares every value by identity (see
/// [debugCheckBindings]).
bool debugChecksAllBindings = false;

/// Opts in to (or out of) a more exhaustive check of the bindings of
/// AngularDart-dialect templates in development mode.
///
/// By default, only primitive values and the elements of iterables must be the
/// same when an expression is evaluated again. When enabled, so must the other
/// objects: an expression that creates an object at each evaluation is
/// reported.
void debugCheckBindings([bool enabled = true]) {
  debugChecksAllBindings = enabled;
}

/// Enables the developer tools.
///
/// It has nothing to do: development builds always support the ngx DevTools
/// (unless compiled with `-Dngx.devtools=false`), and other builds never do.
void enableDevTools() {}

/// Registers [element] as a location to search for components.
///
/// It has nothing to do: the ngx DevTools know every component, whether or not
/// it is in the element of the application.
void registerContentRoot(Object element) {}

/// The members of ngx_next's [ChangeDetectorRef] that AngularDart declares in
/// an extension, for the code that names it.
extension DeprecatedChangeDetectorRef on ChangeDetectorRef {
  @Deprecated('Use "changeDetection: ChangeDetectionStrategy.onPush" instead')
  void detach() => this.detach();

  @Deprecated('Use "changeDetection: ChangeDetectionStrategy.onPush" instead')
  void reattach() => this.reattach();
}

/// See [DeprecatedChangeDetectorRef].
extension DeprecatedDetectChanges on ChangeDetectorRef {
  @Deprecated('Breaks assumptions around change detection and will be removed')
  void detectChanges() => this.detectChanges();
}
