// Port of angular/packages/core/src/sanitization/bypass.ts.
//
// Values produced by the `bypassSanitizationTrust*` functions (and
// `DomSanitizer.bypassSecurityTrust*`) are instances of private classes, so
// only they are recognized as trusted: a user object that merely implements
// `SafeHtml` is not (Angular checks `instanceof SafeValueImpl` the same way).
import 'sanitization_errors.dart';

/// Angular's `BypassType`.
enum BypassType {
  url('URL'),
  html('HTML'),
  resourceUrl('ResourceURL'),
  script('Script'),
  style('Style');

  const BypassType(this.value);

  /// The type name used in messages (Angular's string enum value).
  final String value;

  @override
  String toString() => value;
}

/// Marker interface for a value that's safe to use in a particular context.
abstract interface class SafeValue {}

/// Marker interface for a value that's safe to use as HTML.
abstract interface class SafeHtml implements SafeValue {}

/// Marker interface for a value that's safe to use as style (CSS).
abstract interface class SafeStyle implements SafeValue {}

/// Marker interface for a value that's safe to use as JavaScript.
abstract interface class SafeScript implements SafeValue {}

/// Marker interface for a value that's safe to use as a URL linking to a document.
abstract interface class SafeUrl implements SafeValue {}

/// Marker interface for a value that's safe to use as a URL to load executable code from.
abstract interface class SafeResourceUrl implements SafeValue {}

abstract final class _SafeValueImpl implements SafeValue {
  _SafeValueImpl(this.changingThisBreaksApplicationSecurity, {this.prints = false});

  final String changingThisBreaksApplicationSecurity;

  /// Whether [toString] returns the value (AngularDart).
  final bool prints;

  BypassType get typeName;

  @override
  String toString() => prints
      ? changingThisBreaksApplicationSecurity
      : 'SafeValue must use [property]=binding: $changingThisBreaksApplicationSecurity'
      '${sanitizationDevMode ? ' (see $xssSecurityUrl)' : ''}';
}

final class _SafeHtmlImpl extends _SafeValueImpl implements SafeHtml {
  _SafeHtmlImpl(super.value, {super.prints});
  @override
  BypassType get typeName => BypassType.html;
}

final class _SafeStyleImpl extends _SafeValueImpl implements SafeStyle {
  _SafeStyleImpl(super.value, {super.prints});
  @override
  BypassType get typeName => BypassType.style;
}

final class _SafeScriptImpl extends _SafeValueImpl implements SafeScript {
  _SafeScriptImpl(super.value);
  @override
  BypassType get typeName => BypassType.script;
}

final class _SafeUrlImpl extends _SafeValueImpl implements SafeUrl {
  _SafeUrlImpl(super.value, {super.prints});
  @override
  BypassType get typeName => BypassType.url;
}

final class _SafeResourceUrlImpl extends _SafeValueImpl implements SafeResourceUrl {
  _SafeResourceUrlImpl(super.value, {super.prints});
  @override
  BypassType get typeName => BypassType.resourceUrl;
}

/// Angular's `unwrapSafeValue`: the wrapped string of a trusted value, or
/// [value] itself otherwise.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
Object? unwrapSafeValue(Object? value) =>
    value is _SafeValueImpl ? value.changingThisBreaksApplicationSecurity : value;

/// [unwrapSafeValue] for a value already known to be a trusted value (i.e.
/// after [allowSanitizationBypassAndThrow] returned true).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
String unwrapSafeValueString(Object? value) => (value as _SafeValueImpl).changingThisBreaksApplicationSecurity;

/// Angular's `allowSanitizationBypassAndThrow`: true when [value] is a
/// trusted value of [type] (or a resource URL used in a URL context, which is
/// strictly more trusted); throws when it is a trusted value of another type.
bool allowSanitizationBypassAndThrow(Object? value, BypassType type) {
  final actualType = getSanitizationBypassType(value);
  if (actualType != null && actualType != type) {
    // Allow ResourceURLs in URL contexts, they are strictly more trusted.
    if (actualType == BypassType.resourceUrl && type == BypassType.url) return true;
    throw SanitizationError('Required a safe $type, got a $actualType (see $xssSecurityUrl)');
  }
  return actualType == type;
}

/// Angular's `getSanitizationBypassType`.
BypassType? getSanitizationBypassType(Object? value) => value is _SafeValueImpl ? value.typeName : null;

/// Mark `html` string as trusted.
///
/// The returned value is recognized by the HTML sanitizer as trusted
/// implicitly.
SafeHtml bypassSanitizationTrustHtml(String trustedHtml) => _SafeHtmlImpl(trustedHtml);

/// Mark `style` string as trusted.
SafeStyle bypassSanitizationTrustStyle(String trustedStyle) => _SafeStyleImpl(trustedStyle);

/// Mark `script` string as trusted.
SafeScript bypassSanitizationTrustScript(String trustedScript) => _SafeScriptImpl(trustedScript);

/// Mark `url` string as trusted.
SafeUrl bypassSanitizationTrustUrl(String trustedUrl) => _SafeUrlImpl(trustedUrl);

/// Mark `url` string as a trusted resource URL.
SafeResourceUrl bypassSanitizationTrustResourceUrl(String trustedResourceUrl) =>
    _SafeResourceUrlImpl(trustedResourceUrl);

// The trusted values of AngularDart, whose `toString` is the value.

SafeHtml compatSafeHtml(String value) => _SafeHtmlImpl(value, prints: true);
SafeStyle compatSafeStyle(String value) => _SafeStyleImpl(value, prints: true);
SafeUrl compatSafeUrl(String value) => _SafeUrlImpl(value, prints: true);
SafeResourceUrl compatSafeResourceUrl(String value) => _SafeResourceUrlImpl(value, prints: true);
