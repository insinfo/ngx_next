// Port of angular/packages/forms/src/directives/ng_no_validate_directive.ts.
import '../../core/metadata.dart';

/// Adds `novalidate` attribute to all forms by default.
///
/// `novalidate` is used to disable browser's native form validation.
///
/// If you want to use native validation with Angular forms, just add
/// `ngNativeValidate` attribute:
///
/// ```html
/// <form ngNativeValidate></form>
/// ```
@Directive(
  selector: 'form:not([ngNoForm]):not([ngNativeValidate])',
  host: {'novalidate': ''},
)
class NgNoValidate {
  const NgNoValidate();
}
