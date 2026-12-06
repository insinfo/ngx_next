// Ported from ngforms 5.0.0-dev.3 `lib/src/directives/ng_control_status.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/metadata.dart';
import 'ng_control.dart' show NgControl;

/// Directive automatically applied to Angular forms that sets CSS classes
/// based on control status (valid/invalid/dirty/etc).
@Directive(
  selector: '[ngControl],[ngModel],[ngFormControl]',
  host: {
    '[class.ng-untouched]': 'ngClassUntouched',
    '[class.ng-touched]': 'ngClassTouched',
    '[class.ng-pristine]': 'ngClassPristine',
    '[class.ng-dirty]': 'ngClassDirty',
    '[class.ng-valid]': 'ngClassValid',
    '[class.ng-invalid]': 'ngClassInvalid',
  },
)
///
/// Deprecated in ngforms: use listeners or variable binding on the control
/// itself instead. This adds overhead for every form control whether the
/// class is used or not.
// TODO(compat): restore ngforms' `@Deprecated(...)` on the class and its
// constructor once the header of the generated `*.ngx.dart` files ignores
// `deprecated_member_use_from_same_package` (the generated definition of this
// library references the class).
class NgControlStatus {
  final NgControl _cd;
  NgControlStatus(@Self() this._cd);

  bool get ngClassUntouched {
    var control = _cd.control;
    return control != null ? control.untouched : false;
  }

  bool get ngClassTouched {
    var control = _cd.control;
    return control != null ? control.touched : false;
  }

  bool get ngClassPristine {
    var control = _cd.control;
    return control != null ? control.pristine : false;
  }

  bool get ngClassDirty {
    var control = _cd.control;
    return control != null ? control.dirty : false;
  }

  bool get ngClassValid {
    var control = _cd.control;
    return control != null ? control.valid : false;
  }

  bool get ngClassInvalid {
    var control = _cd.control;
    return control != null ? !control.valid : false;
  }
}
