// Port of angular/packages/forms/signals/src/errors.ts.

/// Error codes of signal forms (Angular's `RuntimeErrorCode` for
/// `@angular/forms/signals`).
abstract final class SignalFormsErrorCode {
  static const int pathNotInFieldTree = 1900;
  static const int pathResolutionFailed = 1901;
  static const int orphanFieldProperty = -1902;
  static const int orphanFieldArray = 1903;
  static const int orphanFieldNotFound = 1904;
  static const int rootFieldNoParent = 1905;
  static const int parentNotArray = 1906;
  static const int abstractControlInForm = 1907;
  static const int pathOutsideSchema = 1908;
  static const int unknownBuilderType = 1909;
  static const int unknownStatus = 1910;
  static const int compatNoChildren = 1911;
  static const int managedMetadataLazyCreation = 1912;
  static const int bindingAlreadyRegistered = 1913;
  static const int invalidFieldDirectiveHost = 1914;
  static const int missingSubmitAction = 1915;
  static const int renderedHiddenField = 1916;
  static const int unsupportedFeature = 1920;
  static const int textInputNullValue = 1921;
}

/// Runtime error thrown by signal forms (Angular's `RuntimeError`), formatted
/// as `NG0<code>: <message>`.
class SignalFormsError extends Error {
  SignalFormsError(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'NG0${code.abs()}${message.isEmpty ? '' : ': $message'}';
}
