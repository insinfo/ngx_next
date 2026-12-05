// Port of angular/packages/forms/src/directives/ng_model_group.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../errors.dart';
import '../validators.dart';
import 'abstract_form_group_directive.dart';
import 'control_container.dart';
import 'ng_form.dart';

/// Provides the [ControlContainer] of an `ngModelGroup` element.
const Provider modelGroupProvider = ExistingProvider(ControlContainer, NgModelGroup);

/// Creates and binds a `FormGroup` instance to a DOM element.
///
/// This directive can only be used as a child of `NgForm` (within `<form>`
/// tags).
///
/// Use this directive to validate a sub-group of your form separately from
/// the rest of your form, or if some values in your domain model make more
/// sense to consume together in a nested object.
///
/// Provide a name for the sub-group and it will become the key for the
/// sub-group in the form's full value. If you need direct access, export
/// the directive into a local template variable using `ngModelGroup` (ex:
/// `#myGroup="ngModelGroup"`).
@Directive(
  selector: '[ngModelGroup]',
  providers: [modelGroupProvider],
  exportAs: 'ngModelGroup',
)
class NgModelGroup extends AbstractFormGroupDirective {
  /// Must be created in the injection context of the host element.
  NgModelGroup()
      : this.withDependencies(
          inject<ControlContainer>(ControlContainer, host: true, skipSelf: true),
          inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
        );

  /// Creates the directive with explicit dependencies (Angular's
  /// constructor parameters).
  NgModelGroup.withDependencies(ControlContainer parent, List<Object?>? validators, List<Object?>? asyncValidators) {
    this.parent = parent;
    setValidators(validators);
    setAsyncValidators(asyncValidators);
  }

  /// Tracks the name of the `NgModelGroup` bound to the directive. The name
  /// corresponds to a key in the parent `NgForm`.
  @Input('ngModelGroup')
  @override
  covariant String name = '';

  @override
  void checkParentType() {
    if (parent is! NgModelGroup && parent is! NgForm && ngDevModeEnabled) {
      throw modelGroupParentException();
    }
  }
}
