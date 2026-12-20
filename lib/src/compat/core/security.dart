// AngularDart `DomSanitizationService` (ngdart 8.0.0-dev.4
// lib/src/security/dom_sanitization_service.dart) on the ngx_next
// `DomSanitizer`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// TODO(compat): the URLs and the styles are sanitized as in Angular, which
// accepts more than ngdart did, and HTML too, without the form elements and the
// ids that ngdart kept (see doc/migrating_from_angulardart.md).
library;

import '../../core/sanitization/bypass.dart' as core;
import '../../core/sanitization/dom_sanitizer.dart' as core show DomSanitizer, DomSanitizerImpl;
import '../../core/sanitization/dom_security_schema.dart' show SecurityContext;
import '../../core/sanitization/html5_inert_body.dart' show Html5InertBodyHelper;

export '../../core/sanitization/bypass.dart' show SafeScript;

/// A value trusted in a context (ngdart `SafeValue`). At run time, and in
/// `is` checks, it is the ngx_next `SafeValue`.
extension type SafeValue._(core.SafeValue _value) implements core.SafeValue {
  /// The trusted value, which is also its `toString()` when it was created
  /// by the AngularDart API.
  String get changingThisWillBypassSecurityTrust => core.unwrapSafeValueString(_value);
}

/// A value trusted as HTML (ngdart `SafeHtml`).
extension type SafeHtml._(core.SafeHtml _value) implements core.SafeHtml, SafeValue {
  SafeHtml(String value) : this._(core.compatSafeHtml(value));
}

/// A value trusted as CSS (ngdart `SafeStyle`).
extension type SafeStyle._(core.SafeStyle _value) implements core.SafeStyle, SafeValue {
  SafeStyle(String value) : this._(core.compatSafeStyle(value));
}

/// A value trusted as the URL of a link (ngdart `SafeUrl`).
extension type SafeUrl._(core.SafeUrl _value) implements core.SafeUrl, SafeValue {
  SafeUrl(String value) : this._(core.compatSafeUrl(value));
}

/// A value trusted as the URL of code to load (ngdart `SafeResourceUrl`).
extension type SafeResourceUrl._(core.SafeResourceUrl _value) implements core.SafeResourceUrl, SafeValue {
  SafeResourceUrl(String value) : this._(core.compatSafeResourceUrl(value));
}

/// AngularDart's sanitizer API on the ngx_next `DomSanitizer` (as a DI
/// token, the ngx_next `DomSanitizer`, provided by the browser platform).
extension type DomSanitizationService._(core.DomSanitizer _sanitizer) implements core.DomSanitizer {
  /// A sanitizer created directly (ngdart's `DomSanitizationService()`;
  /// applications usually inject the platform's).
  /// It parses HTML with the platform-neutral HTML5 parser.
  factory DomSanitizationService() => DomSanitizationService._(core.DomSanitizerImpl(const Html5InertBodyHelper()));

  /// AngularDart's API on [sanitizer].
  factory DomSanitizationService.of(core.DomSanitizer sanitizer) => DomSanitizationService._(sanitizer);

  /// Sanitizes [value] for an HTML context (a `SafeHtml` passes through).
  String? sanitizeHtml(Object? value) => _sanitizer.sanitize(SecurityContext.HTML, value);

  /// Sanitizes [value] for a style context.
  String? sanitizeStyle(Object? value) => _sanitizer.sanitize(SecurityContext.STYLE, value);

  /// Sanitizes [value] for a URL context.
  String? sanitizeUrl(Object? value) => _sanitizer.sanitize(SecurityContext.URL, value);

  /// Checks that [value] is a `SafeResourceUrl`.
  String? sanitizeResourceUrl(Object? value) => _sanitizer.sanitize(SecurityContext.RESOURCE_URL, value);

  /// Trusts [value] as HTML (null as the empty string, like the others).
  SafeHtml bypassSecurityTrustHtml(String? value) => SafeHtml(value ?? '');

  /// Trusts [value] as CSS.
  SafeStyle bypassSecurityTrustStyle(String? value) => SafeStyle(value ?? '');

  /// Trusts [value] as the URL of a link.
  SafeUrl bypassSecurityTrustUrl(String? value) => SafeUrl(value ?? '');

  /// Trusts [value] as the URL of code to load.
  SafeResourceUrl bypassSecurityTrustResourceUrl(String? value) => SafeResourceUrl(value ?? '');
}
