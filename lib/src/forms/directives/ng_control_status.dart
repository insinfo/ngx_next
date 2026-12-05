// Port of angular/packages/forms/src/directives/ng_control_status.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import 'abstract_control_directive.dart';
import 'control_container.dart';
import 'ng_control.dart';
import 'ng_form.dart';
import '../model/model.dart';
import 'reactive_directives/abstract_form_directive.dart';
import 'reactive_directives/form_control_directive.dart';

/// Computes the `ng-*` status classes of a control directive.
///
/// Each getter reads the control's signal first, so that the host bindings
/// are re-evaluated (and the view refreshed) when the status changes.
class AbstractControlStatus {
  AbstractControlStatus(this._cd);

  final AbstractControlDirective? _cd;

  /// The control of the directive, or null when it is not bound yet (the
  /// reactive directives' `control` getters require their input).
  AbstractControl<Object?>? get _control {
    final cd = _cd;
    if (cd is AbstractFormDirective) return cd.form;
    if (cd is FormControlDirective) return cd.form;
    return cd?.control;
  }

  /// Whether the control is touched (`ng-touched`).
  bool get isTouched {
    // track the touched signal
    _control?.touchedSignal();
    return _control?.touched ?? false;
  }

  /// Whether the control is untouched (`ng-untouched`).
  bool get isUntouched => _control?.untouched ?? false;

  /// Whether the control is pristine (`ng-pristine`).
  bool get isPristine {
    // track the pristine signal
    _control?.pristineSignal();
    return _control?.pristine ?? false;
  }

  /// Whether the control is dirty (`ng-dirty`).
  bool get isDirty {
    // pristine signal already tracked above
    return _control?.dirty ?? false;
  }

  /// Whether the control is valid (`ng-valid`).
  bool get isValid {
    // track the status signal
    _control?.statusSignal();
    return _control?.valid ?? false;
  }

  /// Whether the control is invalid (`ng-invalid`).
  bool get isInvalid {
    // status signal already tracked above
    return _control?.invalid ?? false;
  }

  /// Whether the control is pending (`ng-pending`).
  bool get isPending {
    // status signal already tracked above
    return _control?.pending ?? false;
  }

  /// Whether the form was submitted (`ng-submitted`; `NgForm` and
  /// `FormGroupDirective`/`FormArrayDirective`).
  bool get isSubmitted {
    final cd = _cd;
    if (cd is NgForm) {
      // track the submitted signal
      cd.submittedSignal();
      return cd.submitted;
    }
    if (cd is AbstractFormDirective) {
      cd.submittedSignal();
      return cd.submitted;
    }
    return false;
  }
}

/// The host bindings of [NgControlStatus] (Angular's
/// `ngControlStatusHost`).
const Map<String, String> ngControlStatusHost = <String, String>{
  '[class.ng-untouched]': 'isUntouched',
  '[class.ng-touched]': 'isTouched',
  '[class.ng-pristine]': 'isPristine',
  '[class.ng-dirty]': 'isDirty',
  '[class.ng-valid]': 'isValid',
  '[class.ng-invalid]': 'isInvalid',
  '[class.ng-pending]': 'isPending',
};

/// Directive automatically applied to Angular form controls that sets CSS
/// classes based on control status.
///
/// The following classes are applied as the properties become true:
///
/// * ng-valid
/// * ng-invalid
/// * ng-pending
/// * ng-pristine
/// * ng-dirty
/// * ng-untouched
/// * ng-touched
@Directive(
  selector: '[formControlName],[ngModel],[formControl]',
  host: {
    '[class.ng-untouched]': 'isUntouched',
    '[class.ng-touched]': 'isTouched',
    '[class.ng-pristine]': 'isPristine',
    '[class.ng-dirty]': 'isDirty',
    '[class.ng-valid]': 'isValid',
    '[class.ng-invalid]': 'isInvalid',
    '[class.ng-pending]': 'isPending',
  },
)
class NgControlStatus extends AbstractControlStatus {
  /// Must be created in the injection context of the host element.
  NgControlStatus() : super(inject<NgControl>(NgControl, self: true));

  /// Creates the directive for an explicit control directive.
  NgControlStatus.withControl(NgControl super.cd);
}

/// Directive automatically applied to Angular form groups that sets CSS
/// classes based on control status (valid/invalid/dirty/etc). On groups,
/// this includes the additional class ng-submitted.
@Directive(
  selector:
      '[formGroupName],[formArrayName],[ngModelGroup],[formGroup],[formArray],form:not([ngNoForm]),[ngForm]',
  host: {
    '[class.ng-untouched]': 'isUntouched',
    '[class.ng-touched]': 'isTouched',
    '[class.ng-pristine]': 'isPristine',
    '[class.ng-dirty]': 'isDirty',
    '[class.ng-valid]': 'isValid',
    '[class.ng-invalid]': 'isInvalid',
    '[class.ng-pending]': 'isPending',
    '[class.ng-submitted]': 'isSubmitted',
  },
)
class NgControlStatusGroup extends AbstractControlStatus {
  /// Must be created in the injection context of the host element.
  NgControlStatusGroup() : super(inject<ControlContainer?>(ControlContainer, optional: true, self: true));

  /// Creates the directive for an explicit control container.
  NgControlStatusGroup.withContainer(super.cd);
}
