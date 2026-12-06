// Code splitting of `@defer` dependencies: port of ngtsc's
// DeferredSymbolTracker (imports/src/deferred_symbol_tracker.ts) and of the
// candidate selection of the component handler (`resolveDeferBlocks`,
// `registerDeferrableCandidate`, `resolveAllDeferredDependencies`).
//
// A directive, component or pipe is loaded by the `@defer` blocks using it,
// instead of with the application, when:
//
//  * the component lists it directly in its `imports` (not through an
//    importable array) and it is declared in another library;
//  * the template uses it only in `@defer` main blocks (not outside them,
//    nor in `@placeholder` / `@loading` / `@error` blocks);
//  * the import directive bringing it into the component's library is used
//    for nothing else: none of the names it imports (its prefix, for a
//    prefixed import) is referenced elsewhere in the library and its parts,
//    the `imports` entries of other deferrable dependencies aside.
//
// Angular then replaces the static import with a dynamic `import()`. ngx
// keeps the user's imports (Dart annotations are constant: a `deferred as`
// prefix cannot appear in `imports`) and imports the generated library of
// the dependency `deferred as` in the generated library instead: the
// definition, views and factory of the dependency (hence the code of its
// class, which only its factory instantiates) are emitted by dart2js in a
// part file that `loadLibrary()` fetches when a block triggers. Types keep
// using the eager import, which does not retain any code.
import '../dart_scanner/dart_scanner.dart';
import 'program.dart';

/// Tracks, per import directive of a library, the references to the names
/// it imports (Angular's `DeferredSymbolTracker`).
class DeferredSymbolTracker {
  DeferredSymbolTracker(this.program, this.lib);

  final Program program;

  /// The library whose imports are tracked (parts share its imports).
  final LibraryNode lib;

  /// Import directive → references to its names not yet claimed by a
  /// deferrable candidate (positions `unit path:offset`).
  final Map<DartDirective, Set<String>> _imports = Map.identity();

  /// Identifier tokens of the library and its parts, outside directives.
  late final List<({LibraryNode unit, int offset, String name, bool member})> _identifiers = _scanIdentifiers();

  /// The import directive of [lib] through which `prefix.name` (or `name`)
  /// resolves, or null when there is none or more than one (Angular only
  /// defers identifiers imported once).
  DartDirective? importOf(String name, {String? prefix}) {
    if (prefix == null && program.declarationsOf(lib).containsKey(name)) return null;
    DartDirective? found;
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.import || d.prefix != prefix || d.deferred) continue;
      if (d.show.isNotEmpty && !d.show.contains(name) || d.hide.contains(name)) continue;
      final target = program.load(program.resolveDirective(lib, d.uri));
      if (target == null || !program.exportNamespace(target).containsKey(name)) continue;
      if (found != null) return null;
      found = d;
    }
    return found;
  }

  /// Marks the identifier [expr] of `imports` (declared in [unit]),
  /// imported through [import], as used by `@defer` blocks only (Angular's
  /// `markAsDeferrableCandidate`).
  void markAsDeferrableCandidate(LibraryNode unit, ConstExpr expr, DartDirective import) {
    final refs = _imports[import] ??= _referencesOf(import);
    // The identifier of the import: the prefix of `p.Name`, else `Name`.
    final symbol = import.prefix ?? _nameOf(expr);
    for (final id in _identifiers) {
      if (identical(id.unit, unit) && id.offset >= expr.offset && id.offset < expr.end && id.name == symbol) {
        refs.remove(_key(unit, id.offset));
        return;
      }
    }
  }

  /// Whether no name of [import] is referenced besides the deferrable
  /// candidates (Angular's `canDefer`).
  bool canDefer(DartDirective import) => _imports[import]?.isEmpty ?? false;

  static String _nameOf(ConstExpr expr) => switch (expr) {
        Identifier(:final name) => name,
        PropertyAccess(:final name) => name,
        _ => '',
      };

  static String _key(LibraryNode unit, int offset) => '${unit.path}:$offset';

  /// Positions of the references to the names imported by [import] (its
  /// prefix for a prefixed import), like `lookupIdentifiersInSourceFile`.
  /// Conservative: an identifier spelled like an imported name counts even
  /// when a local declaration shadows it, or in a type annotation (TypeScript
  /// type nodes are ignored by Angular since they are erased).
  Set<String> _referencesOf(DartDirective import) {
    final Set<String> names;
    final prefix = import.prefix;
    if (prefix != null) {
      names = {prefix};
    } else {
      final target = program.load(program.resolveDirective(lib, import.uri));
      names = {
        if (target != null)
          for (final name in program.exportNamespace(target).keys)
            if ((import.show.isEmpty || import.show.contains(name)) && !import.hide.contains(name)) name,
      };
    }
    return {
      for (final id in _identifiers)
        // `x.Name` is a member access (or another prefix's name), except for
        // the prefix itself, which is never preceded by a dot.
        if (names.contains(id.name) && !id.member) _key(id.unit, id.offset),
    };
  }

  List<({LibraryNode unit, int offset, String name, bool member})> _scanIdentifiers() {
    final out = <({LibraryNode unit, int offset, String name, bool member})>[];
    for (final unit in [lib, ...program.partsOf(lib)]) {
      final directives = unit.info.directives;
      bool inDirective(int offset) {
        for (final d in directives) {
          if (offset >= d.offset && offset < d.end) return true;
        }
        return false;
      }

      void scan(String source, int base) {
        final tokens = tokenize(source);
        for (var i = 0; i < tokens.eofIndex; i++) {
          final kind = tokens.kinds[i];
          final offset = base + tokens.starts[i];
          if (kind == TokenKind.identifier) {
            if (base == 0 && inDirective(offset)) continue;
            final previous = i == 0 ? -1 : tokens.kinds[i - 1];
            final member = previous == TokenKind.dot ||
                previous == TokenKind.questionDot ||
                previous == TokenKind.dotDot ||
                previous == TokenKind.questionDotDot;
            out.add((unit: unit, offset: offset, name: tokens.lexeme(i), member: member));
          } else if (kind == TokenKind.string) {
            // Interpolations of string literals are part of the token.
            for (final (start, text) in _interpolations(tokens.lexeme(i))) {
              scan(text, offset + start);
            }
          }
        }
      }

      scan(unit.source, 0);
    }
    return out;
  }

  /// The interpolated expressions of the string literal [literal]
  /// (`$name` and `${expression}`), with their offsets in it.
  static Iterable<(int, String)> _interpolations(String literal) sync* {
    if (literal.startsWith('r') || literal.startsWith('R') || !literal.contains(r'$')) return;
    for (var i = 0; i < literal.length - 1; i++) {
      final c = literal.codeUnitAt(i);
      if (c == 0x5C) {
        i++; // escape
        continue;
      }
      if (c != 0x24) continue;
      final next = literal.codeUnitAt(i + 1);
      if (next == 0x7B) {
        // `${`: up to the matching brace.
        var depth = 1;
        var j = i + 2;
        while (j < literal.length && depth > 0) {
          final d = literal.codeUnitAt(j);
          if (d == 0x7B) depth++;
          if (d == 0x7D) depth--;
          j++;
        }
        yield (i + 2, literal.substring(i + 2, j - 1));
        i = j - 1;
      } else if (_isIdentifierStart(next)) {
        var j = i + 1;
        while (j < literal.length && _isIdentifierPart(literal.codeUnitAt(j))) {
          j++;
        }
        yield (i + 1, literal.substring(i + 1, j));
        i = j - 1;
      }
    }
  }

  static bool _isIdentifierStart(int c) => c == 0x5F || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  static bool _isIdentifierPart(int c) => _isIdentifierStart(c) || (c >= 0x30 && c <= 0x39);
}
