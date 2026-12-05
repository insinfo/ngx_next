// Port of angular/packages/platform-browser/src/security/dom_sanitization_service.ts
// (DomSanitizer / DomSanitizerImpl).
//
// The implementation is platform-neutral: Angular's `DomSanitizerImpl`
// injects `DOCUMENT` only to build the inert-document helper, so here it
// injects the platform's [InertBodyHelper] instead.
import '../../common/util/js.dart' show jsToString;
import '../di/injector.dart';
import 'bypass.dart';
import 'dom_security_schema.dart';
import 'html_sanitizer.dart';
import 'inert_body.dart';
import 'sanitization_errors.dart';
import 'sanitizer.dart';
import 'url_sanitizer.dart';

/// DomSanitizer helps preventing Cross Site Scripting Security bugs (XSS) by
/// sanitizing values to be safe to use in the different DOM contexts.
///
/// For example, when binding a URL in an `<a [href]="someValue">` hyperlink,
/// `someValue` will be sanitized so that an attacker cannot inject e.g. a
/// `javascript:` URL that would execute code on the website.
///
/// In specific situations, it might be necessary to disable sanitization, for
/// example if the application genuinely needs to produce a `javascript:`
/// style link with a dynamic value in it. Users can bypass security by
/// constructing a value with one of the `bypassSecurityTrust...` methods, and
/// then binding to that value from the template.
///
/// These situations should be very rare, and extraordinary care must be taken
/// to avoid creating a Cross Site Scripting (XSS) security bug!
///
/// When using `bypassSecurityTrust...`, make sure to call the method as early
/// as possible and as close as possible to the source of the value, to make
/// it easy to verify no security bug is created by its use.
///
/// It is not required (and not recommended) to bypass security if the value
/// is safe, e.g. a URL that does not start with a suspicious protocol, or an
/// HTML snippet that does not contain dangerous code. The sanitizer leaves
/// safe values intact.
///
/// @security Calling any of the `bypassSecurityTrust...` APIs disables
/// Angular's built-in sanitization for the value passed in. Carefully check
/// and audit all values and code paths going into this call. Make sure any
/// user data is appropriately escaped for this security context. For more
/// detail, see the [Security Guide](https://g.co/ng/security).
abstract class DomSanitizer implements Sanitizer {
  const DomSanitizer();

  /// Gets a safe value from either a known safe value or a value with unknown
  /// safety.
  ///
  /// If the given value is already a `SafeValue`, this method returns the
  /// unwrapped value. If the security context is HTML and the given value is
  /// a plain string, this method sanitizes the string, removing any
  /// potentially unsafe content. For any other security context, this method
  /// throws an error if provided with a plain string.
  @override
  String? sanitize(SecurityContext context, Object? value);

  /// Bypass security and trust the given value to be safe HTML. Only use this
  /// when the bound HTML is unsafe (e.g. contains `<script>` tags) and the
  /// code should be executed. The sanitizer will leave safe HTML intact, so
  /// in most situations this method should not be used.
  ///
  /// **WARNING:** calling this method with untrusted user data exposes your
  /// application to XSS security risks!
  SafeHtml bypassSecurityTrustHtml(String value);

  /// Bypass security and trust the given value to be safe style value (CSS).
  ///
  /// **WARNING:** calling this method with untrusted user data exposes your
  /// application to XSS security risks!
  SafeStyle bypassSecurityTrustStyle(String value);

  /// Bypass security and trust the given value to be safe JavaScript.
  ///
  /// **WARNING:** calling this method with untrusted user data exposes your
  /// application to XSS security risks!
  SafeScript bypassSecurityTrustScript(String value);

  /// Bypass security and trust the given value to be a safe style URL, i.e. a
  /// value that can be used in hyperlinks or `<img src>`.
  ///
  /// **WARNING:** calling this method with untrusted user data exposes your
  /// application to XSS security risks!
  SafeUrl bypassSecurityTrustUrl(String value);

  /// Bypass security and trust the given value to be a safe resource URL,
  /// i.e. a location that may be used to load executable code from, like
  /// `<script src>`, or `<iframe src>`.
  ///
  /// **WARNING:** calling this method with untrusted user data exposes your
  /// application to XSS security risks!
  SafeResourceUrl bypassSecurityTrustResourceUrl(String value);
}

/// Angular's `DomSanitizerImpl`.
class DomSanitizerImpl extends DomSanitizer {
  DomSanitizerImpl(this._inertBodyHelper);

  final InertBodyHelper<Object> _inertBodyHelper;

  @override
  String? sanitize(SecurityContext context, Object? value) {
    if (value == null) return null;
    switch (context) {
      case SecurityContext.NONE:
        // Angular returns the value as is (`value as string`); Dart's typed
        // signature needs a string, so non-strings are stringified (`String(value)`).
        return _stringify(value);
      case SecurityContext.HTML:
        if (allowSanitizationBypassAndThrow(value, BypassType.html)) {
          return unwrapSafeValueString(value);
        }
        return sanitizeHtmlToString(_inertBodyHelper, jsToString(value));
      case SecurityContext.STYLE:
        if (allowSanitizationBypassAndThrow(value, BypassType.style)) {
          return unwrapSafeValueString(value);
        }
        return _stringify(value);
      case SecurityContext.SCRIPT:
        if (allowSanitizationBypassAndThrow(value, BypassType.script)) {
          return unwrapSafeValueString(value);
        }
        throw sanitizationRuntimeError(
          SanitizationErrorCode.sanitizationUnsafeScript,
          () => 'unsafe value used in a script context',
        );
      case SecurityContext.URL:
        if (allowSanitizationBypassAndThrow(value, BypassType.url)) {
          return unwrapSafeValueString(value);
        }
        return sanitizeUrlInternal(jsToString(value));
      case SecurityContext.RESOURCE_URL:
        if (allowSanitizationBypassAndThrow(value, BypassType.resourceUrl)) {
          return unwrapSafeValueString(value);
        }
        throw sanitizationRuntimeError(
          SanitizationErrorCode.sanitizationUnsafeResourceUrl,
          () => 'unsafe value used in a resource URL context (see $xssSecurityUrl)',
        );
      case SecurityContext.ATTRIBUTE_NO_BINDING:
        throw sanitizationRuntimeError(
          SanitizationErrorCode.sanitizationUnexpectedCtx,
          () => 'Unexpected SecurityContext ${context.index} (see $xssSecurityUrl)',
        );
    }
  }

  static String _stringify(Object value) => jsToString(value);

  @override
  SafeHtml bypassSecurityTrustHtml(String value) => bypassSanitizationTrustHtml(value);

  @override
  SafeStyle bypassSecurityTrustStyle(String value) => bypassSanitizationTrustStyle(value);

  @override
  SafeScript bypassSecurityTrustScript(String value) => bypassSanitizationTrustScript(value);

  @override
  SafeUrl bypassSecurityTrustUrl(String value) => bypassSanitizationTrustUrl(value);

  @override
  SafeResourceUrl bypassSecurityTrustResourceUrl(String value) => bypassSanitizationTrustResourceUrl(value);
}

DomSanitizer _createDomSanitizer() => DomSanitizerImpl(inject<InertBodyHelper<Object>>(InertBodyHelper));

/// Angular's `@Injectable({providedIn: 'root', useExisting: DomSanitizerImpl})`
/// on `DomSanitizer`: include it in the platform providers (or register it)
/// so `inject(DomSanitizer)` works. Requires an [InertBodyHelper] provider.
const InjectableDef<DomSanitizer> domSanitizerInjectableDef = InjectableDef<DomSanitizer>(
  token: DomSanitizer,
  factory: _createDomSanitizer,
);
