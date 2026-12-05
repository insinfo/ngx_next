// Port of angular/packages/forms/src/directives/native.ts.
//
// Platform-neutral: elements are opaque `Object`s written through the
// [Renderer]. `elementAcceptsMinMax`/`isTextualFormElement` (used only by
// signal forms) live in `signals/directive/native.dart`, typed by its
// `NativeControlInfo`.
import '../../common/util/js.dart' show jsToString;
import '../../core/render/renderer.dart';

/// Whether an element with [tagName] is a native form control (`INPUT`,
/// `SELECT`, `TEXTAREA`; case-insensitive, Angular's `isNativeFormElement`).
bool isNativeFormElement(String tagName) {
  final tag = tagName.toUpperCase();
  return tag == 'INPUT' || tag == 'SELECT' || tag == 'TEXTAREA';
}

/// Updates the native DOM property [name] (`name`, `disabled`, `required`,
/// `readonly`, `min`, `max`, `minLength`, `maxLength`) on the given native
/// form control [element].
void setNativeDomProperty(Renderer renderer, Object element, String name, Object? value) {
  switch (name) {
    case 'name':
      renderer.setAttribute(element, name, jsToString(value));
    case 'disabled':
    case 'readonly':
    case 'required':
      if (_jsTruthy(value)) {
        renderer.setAttribute(element, name, '');
      } else {
        renderer.removeAttribute(element, name);
      }
    case 'max':
    case 'min':
    case 'minLength':
    case 'maxLength':
      if (value != null) {
        renderer.setAttribute(element, name, jsToString(value));
      } else {
        renderer.removeAttribute(element, name);
      }
  }
}

bool _jsTruthy(Object? value) =>
    value != null && value != false && value != '' && !(value is num && (value == 0 || value.isNaN));
