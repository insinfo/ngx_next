// Port of angular/packages/core/src/sanitization/sanitizer.ts.
import '../di/injector.dart';
import 'dom_security_schema.dart';

/// Sanitizer is used by the views to sanitize potentially dangerous values.
///
/// No `Sanitizer` is provided by default (Angular's root factory returns
/// null): the sanitization instructions then use the built-in sanitizers.
/// Provide one (`ValueProvider(Sanitizer, mySanitizer)`) to take over all
/// sanitization of template bindings.
///
/// See https://angular.dev/best-practices/security#sanitization-and-security-contexts
abstract class Sanitizer {
  const Sanitizer();

  String? sanitize(SecurityContext context, Object? value);
}

Sanitizer? _noSanitizer() => null;

/// Angular's `Sanitizer.ɵprov` (`providedIn: 'root', factory: () => null`).
const InjectableDef<Sanitizer?> sanitizerInjectableDef = InjectableDef<Sanitizer?>(
  token: Sanitizer,
  factory: _noSanitizer,
);
