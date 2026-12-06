/// In-process Sass compiler for ngx_next: a port of Dart Sass 1.108.2 (the
/// version used by the Angular 22 CLI).
///
/// This mirrors the API of `package:sass/sass.dart`: [compileToResult],
/// [compileStringToResult] and their `Async` variants, [Importer] and
/// [AsyncImporter], [Logger], [Deprecation], custom functions through
/// [Callable] / [AsyncCallable], and the [Value] API used by custom functions.
///
/// ngx_next-specific differences from `package:sass`:
///
/// * `packageConfig:` is replaced by `packageResolver:`, a
///   [PackageUriResolver] (`Uri? Function(Uri packageUrl)`), so the compiler
///   can plug in its own `package:` resolution. [PackageImporter] takes the
///   same function.
/// * [SassException.sassStackTrace] is provided as an alias of
///   [SassException.trace].
/// * [sassAsciiGlyphs] selects ASCII or Unicode glyphs for span highlights
///   (`package:term_glyph`'s `ascii`). Colors are off unless requested with
///   `color: true` / `SassException.toString(color: true)`.
///
/// This library uses `dart:io` and is meant for the compiler/CLI side only. It
/// must not be exported from any web/runtime entrypoint.
///
/// The ported sources live in `lib/src/third_party/sass/` (see the README
/// there for what was changed).
library;

import '../third_party/sass/src/exception.dart';
import '../third_party/stack_trace/stack_trace.dart';
import '../third_party/term_glyph/term_glyph.dart' as term_glyph;

export '../third_party/pub_semver/pub_semver.dart' show Version;
export '../third_party/sass/sass.dart';
export '../third_party/sass/src/exception.dart'
    show
        MultiSpanSassException,
        MultiSpanSassFormatException,
        MultiSpanSassRuntimeException,
        SassException,
        SassFormatException,
        SassRuntimeException,
        SassScriptException;
export '../third_party/source_maps/source_maps.dart' show SingleMapping;
export '../third_party/source_span/source_span.dart'
    show FileSpan, SourceFile, SourceLocation, SourceSpan;
export '../third_party/stack_trace/stack_trace.dart' show Frame, Trace;

/// Whether error and warning messages draw source spans with ASCII glyphs
/// (`,`, `|`, `'`) instead of Unicode box-drawing characters (the default).
///
/// This is process-global, like the `sass` executable's `--[no-]unicode`
/// flag (which sets `package:term_glyph`'s `ascii`).
bool get sassAsciiGlyphs => term_glyph.ascii;
set sassAsciiGlyphs(bool value) => term_glyph.ascii = value;

/// ngx_next: the name used for the Sass stack trace in Angular-facing APIs.
extension SassExceptionStackTrace on SassException {
  /// The Sass stack trace at the point this exception was thrown (the same as
  /// [SassException.trace]).
  Trace get sassStackTrace => trace;
}
