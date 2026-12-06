// Port of angular/packages/forms/src/directives/abstract_form_group_directive.ts.
import '../../core/metadata.dart';
import '../../core/di/injector.dart' show OnDestroy;
import '../model/model.dart';
import 'control_container.dart';
import 'form_interface.dart';
import 'shared.dart';

/// A base class for code shared between the `NgModelGroup` and
/// `FormGroupName` directives.
class AbstractFormGroupDirective extends ControlContainer implements OnInit, OnDestroy {
  /// The parent control for the group (Angular's `_parent`).
  ControlContainer? parent;

  @override
  void ngOnInit() {
    checkParentType();
    formDirective!.addFormGroup(this);
  }

  @override
  void ngOnDestroy() {
    formDirective?.removeFormGroup(this);
  }

  /// The `FormGroup` bound to this directive, or null while it is not
  /// registered in the form yet.
  @override
  FormGroup? get control => formDirective!.getFormGroup(this);

  /// The path to this group from the top-level directive.
  @override
  List<String> get path => controlPath(name?.toString(), parent!);

  /// The top-level directive for this group if present, otherwise null.
  @override
  Form? get formDirective => parent?.formDirective;

  /// Framework-internal (Angular's `_checkParentType`).
  void checkParentType() {}
}
