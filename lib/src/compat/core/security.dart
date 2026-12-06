// AngularDart `DomSanitizationService` (ngdart 8.0.0-dev.4
// lib/src/security/dom_sanitization_service.dart) on the ngx_next
// `DomSanitizer`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../core/sanitization/dom_sanitizer.dart' as core show DomSanitizer, DomSanitizerImpl;
import '../../core/sanitization/dom_security_schema.dart' show SecurityContext;
import '../../core/sanitization/html5_inert_body.dart' show Html5InertBodyHelper;

export '../../core/sanitization/bypass.dart' show SafeValue, SafeHtml, SafeStyle, SafeScript, SafeUrl, SafeResourceUrl;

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
}
