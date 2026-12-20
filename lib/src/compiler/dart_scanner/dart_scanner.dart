/// Fast, dependency-free structural scanner for Dart source files.
///
/// Extracts directives, class-like declarations, members, parameters and
/// annotation metadata (with constant-ish argument evaluation) without
/// package:analyzer. See [scanDartLibrary] and
/// [mightContainAngularAnnotations].
library;

export 'lexer.dart' show TokenKind, Token, TokenStream, DartLexer, skipInterpolation, tokenize;
export 'model.dart';
export 'parser.dart'
    show
        scanDartLibrary,
        mightContainAngularAnnotations,
        angularAnnotationNames,
        DartParser;
