// Port of angular/packages/forms/src/directives/reactive_directives/form_group_name.ts.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../errors.dart';
import '../../model/model.dart';
import '../../validators.dart';
import '../abstract_form_group_directive.dart';
import '../control_container.dart';
import '../shared.dart';
import 'abstract_form_directive.dart';

const Provider formGroupNameProvider = ExistingProvider(ControlContainer, FormGroupName);

/// Syncs a nested `FormGroup` or `FormRecord` to a DOM element.
///
/// This directive can only be used with a parent `FormGroupDirective`.
///
/// It accepts the string name of the nested `FormGroup` or `FormRecord` to
/// link, and looks for a `FormGroup` or `FormRecord` registered with that
/// name in the parent `FormGroup` instance you passed into
/// `FormGroupDirective`.
///
/// Use nested form groups to validate a sub-group of a form separately from
/// the rest or to group the values of certain controls into their own
/// nested object.
@Directive(
  selector: '[formGroupName]',
  providers: [formGroupNameProvider],
)
class FormGroupName extends AbstractFormGroupDirective {
  /// Must be created in the injection context of the host element.
  FormGroupName()
      : this.withDependencies(
          inject<ControlContainer?>(ControlContainer, optional: true, host: true, skipSelf: true),
          inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
        );

  /// Creates the directive with explicit dependencies (Angular's
  /// constructor parameters).
  FormGroupName.withDependencies(ControlContainer? parent, List<Object?>? validators, List<Object?>? asyncValidators) {
    this.parent = parent;
    setValidators(validators);
    setAsyncValidators(asyncValidators);
  }

  /// Tracks the name of the `FormGroup` bound to the directive. The name
  /// corresponds to a key in the parent `FormGroup` or `FormArray`. Accepts
  /// a name as a string or a number. The name in the form of a string is
  /// useful for individual forms, while the numerical form allows for form
  /// groups to be bound to indices when iterating over groups in a
  /// `FormArray`.
  @Input('formGroupName')
  @override
  Object? name;

  @override
  void checkParentType() {
    if (_hasInvalidParent(parent) && ngDevModeEnabled) {
      throw groupParentException();
    }
  }
}

const Provider formArrayNameProvider = ExistingProvider(ControlContainer, FormArrayName);

/// Syncs a nested `FormArray` to a DOM element.
///
/// This directive is designed to be used with a parent
/// `FormGroupDirective` (selector: `[formGroup]`).
///
/// It accepts the string name of the nested `FormArray` you want to link,
/// and will look for a `FormArray` registered with that name in the parent
/// `FormGroup` instance you passed into `FormGroupDirective`.
@Directive(
  selector: '[formArrayName]',
  providers: [formArrayNameProvider],
)
class FormArrayName extends ControlContainer implements OnInit, OnDestroy {
  /// Must be created in the injection context of the host element.
  FormArrayName()
      : this.withDependencies(
          inject<ControlContainer?>(ControlContainer, optional: true, host: true, skipSelf: true),
          inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
        );

  /// Creates the directive with explicit dependencies (Angular's
  /// constructor parameters).
  FormArrayName.withDependencies(this.parent, List<Object?>? validators, List<Object?>? asyncValidators) {
    setValidators(validators);
    setAsyncValidators(asyncValidators);
  }

  /// The parent control for the array (Angular's `_parent`).
  ControlContainer? parent;

  /// Tracks the name of the `FormArray` bound to the directive. The name
  /// corresponds to a key in the parent `FormGroup` or `FormArray`. Accepts
  /// a name as a string or a number. The name in the form of a string is
  /// useful for individual forms, while the numerical form allows for form
  /// arrays to be bound to indices when iterating over arrays in a
  /// `FormArray`.
  @Input('formArrayName')
  @override
  Object? name;

  /// A lifecycle method called when the directive's inputs are initialized.
  /// For internal use only.
  @override
  void ngOnInit() {
    if (_hasInvalidParent(parent) && ngDevModeEnabled) {
      throw arrayParentException();
    }
    formDirective!.addFormArray(this);
  }

  /// A lifecycle method called before the directive's instance is
  /// destroyed. For internal use only.
  @override
  void ngOnDestroy() {
    formDirective?.removeFormArray(this);
  }

  /// The `FormArray` bound to this directive.
  @override
  FormArray<AbstractControl<Object?>> get control => formDirective!.getFormArray(this);

  /// The top-level directive for this group if present, otherwise null.
  @override
  AbstractFormDirective? get formDirective => parent?.formDirective as AbstractFormDirective?;

  /// Returns an array that represents the path from the top-level form to
  /// this control. Each index is the string name of the control on that
  /// level.
  @override
  List<String> get path => controlPath(name?.toString(), parent!);
}

bool _hasInvalidParent(ControlContainer? parent) =>
    parent is! FormGroupName && parent is! AbstractFormDirective && parent is! FormArrayName;
