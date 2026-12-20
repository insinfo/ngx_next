// `ChangeDetectorRef.markChildForCheck` of ngdart 8.0.0-dev.4
// (lib/src/core/change_detection/change_detector_ref.dart,
// lib/src/core/linker/views/view.dart `queryChangeDetectorRefs`).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../core/view/view.dart' show ChangeDetectorRef, ComponentRef;

/// The OnPush components of the views of AngularDart templates, by instance.
/// ngdart's generated code registers those that a query selects.
final Expando<ComponentRef<Object?>> _onPushComponents = Expando('ngxCompatOnPushComponent');

/// Registers [c], a component of an AngularDart template, for
/// [MarkChildForCheck.markChildForCheck].
void registerTemplateComponent(ComponentRef<Object?> c) {
  if (c.def.onPush) _onPushComponents[c.instance!] = c;
}

extension MarkChildForCheck on ChangeDetectorRef {
  /// Marks [child] to be checked, as its own `ChangeDetectorRef.markForCheck`
  /// does: [child] is the instance of an OnPush component of a template, such
  /// as the result of a `@ViewChildren()` or `@ContentChildren()` query.
  ///
  /// It does nothing for any other object. Prefer to set the inputs of the
  /// child in the template.
  void markChildForCheck(Object child) {
    // These cannot be the key of an [Expando].
    if (child is String || child is num || child is bool || child is Record) return;
    _onPushComponents[child]?.componentView.markForCheck();
  }
}
