// Port of angular/packages/forms/src/directives/control_container.ts.
import 'abstract_control_directive.dart';
import 'form_interface.dart';

/// A base class for directives that contain multiple registered instances
/// of `NgControl`. Only used by the forms module.
abstract class ControlContainer extends AbstractControlDirective {
  /// The name for the control (a `String`, an `int` index, or null).
  Object? name;

  /// The top-level form directive for the control.
  Form? get formDirective => null;

  /// The path to this group.
  @override
  List<String>? get path => null;
}
