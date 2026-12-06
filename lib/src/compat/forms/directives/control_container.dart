// Ported from ngforms 5.0.0-dev.3 `lib/src/directives/control_container.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../model.dart' show AbstractControlGroup;
import 'abstract_control_directive.dart' show AbstractControlDirective;
import 'form_interface.dart' show Form;

/// A directive that contains multiple `NgControl`s contained in a
/// [AbstractControlGroup].
///
/// Only used by the forms package.
abstract class ControlContainer<T extends AbstractControlGroup<dynamic>> extends AbstractControlDirective<T> {
  /// Get the form to which this container belongs.
  Form get formDirective;
}
