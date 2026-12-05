// Error codes, messages and dev-mode switches shared by the sanitization layer.
//
// Ported from:
// * angular/packages/core/src/errors.ts (the sanitization-related `RuntimeErrorCode`s)
// * angular/packages/platform-browser/src/errors.ts (`SANITIZATION_*` codes)
// * angular/packages/core/src/error_details_base_url.ts (`XSS_SECURITY_URL`)
import '../../common/errors.dart' show RuntimeError;

export '../../common/errors.dart' show RuntimeError, formatRuntimeError;

/// Angular's `XSS_SECURITY_URL`.
const String xssSecurityUrl = 'https://angular.dev/best-practices/security#preventing-cross-site-scripting-xss';

/// Angular's `ngDevMode` for this layer: false in production builds
/// (`-Dngx.prod=true`), mirroring `ngDevModeEnabled` of the view runtime.
const bool sanitizationDevMode = !bool.fromEnvironment('ngx.prod');

/// Error codes raised by the sanitization layer. A negative code has a guide
/// page on angular.dev (see `formatRuntimeError`).
abstract final class SanitizationErrorCode {
  // packages/core/src/errors.ts
  static const int invalidEventBinding = 306;
  static const int unsafeValueInResourceUrl = -904;
  static const int unsafeValueInScript = 905;
  static const int unsafeAttributeBinding = -910;

  // packages/platform-browser/src/errors.ts
  static const int sanitizationUnsafeScript = 5200;
  static const int sanitizationUnsafeResourceUrl = -5201;
  static const int sanitizationUnexpectedCtx = 5202;
}

/// A plain (code-less) error of the sanitization layer: Angular throws a bare
/// `Error` for these (e.g. "Required a safe HTML, got a URL",
/// "Failed to sanitize html because the input is unstable").
class SanitizationError extends Error {
  SanitizationError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Creates a [RuntimeError] whose message is only included in dev mode
/// (Angular: `new RuntimeError(code, ngDevMode && message)`).
RuntimeError sanitizationRuntimeError(int code, String Function() message) =>
    RuntimeError(code, sanitizationDevMode ? message() : null);
