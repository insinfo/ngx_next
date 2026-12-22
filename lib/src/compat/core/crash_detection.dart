// ngdart's change detection crash detection (ngdart 8.0.0-dev.4
// lib/src/core/change_detection/host.dart `_runTickGuarded` /
// `reportViewException`, lib/src/core/linker/views/view.dart
// `disableChangeDetection`) for the views of AngularDart-dialect components.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// When change detection throws, ngdart finds the view whose own change
// detection threw (the leaf-most one: its bindings, or the lifecycle hooks of
// the directives of its template), stops checking it and reports the error:
// later change detection passes skip that view instead of throwing again.
// Angular (and the ngx_next core) rethrow the error on every pass.
//
// The generated views of AngularDart-dialect templates mix in
// [ViewCrashDetection]: the first such view an error propagates through (the
// innermost one; errors of child views propagate through their parents'
// `refreshView`) is no longer checked, then the error goes on to the
// application's error handler as before. Like ngdart, only the ticks of the
// application disable views: an error of `detectChanges()` called outside of
// them is the caller's.
library;

import 'dart:async';

import '../../core/application_ref.dart' show ApplicationRef;
import '../../core/view/view.dart' show ComponentRef, View;
import 'mark_child_for_check.dart' show registerTemplateComponent;

/// The error being propagated from the view it disabled, so that the views
/// it then propagates through stay enabled. Cleared once the propagation is
/// over (a root-zone microtask: no change detection is triggered).
Object? _propagatingError;
bool _clearScheduled = false;

/// Disables the change detection of a view of an AngularDart template whose
/// change detection threw (see the file comment). As the mixin of all these
/// views, it also registers their components for `markChildForCheck`.
mixin ViewCrashDetection on View {
  @override
  void addComponent(ComponentRef<Object?> c) {
    super.addComponent(c);
    registerTemplateComponent(c);
  }

  @override
  void create() {
    overridesRefreshView();
    super.create();
  }

  /// ngdart's `ChangeDetectorState.errored`: permanent, `reattach()` and
  /// `detectChanges()` included.
  bool _errored = false;

  @override
  void reattach() {
    if (!_errored) super.reattach();
  }

  @override
  void refreshView() {
    if (_errored) return;
    try {
      super.refreshView();
    } catch (error) {
      if (ApplicationRef.isTicking && !identical(error, _propagatingError)) {
        _propagatingError = error;
        if (!_clearScheduled) {
          _clearScheduled = true;
          Zone.root.scheduleMicrotask(() {
            _clearScheduled = false;
            _propagatingError = null;
          });
        }
        // ngdart's `disableChangeDetection` (the view's state becomes
        // `errored`). Detached, the traversal skips its child views too.
        _errored = true;
        detach();
      }
      rethrow;
    }
  }
}
