/// Tolerant structural parser for Dart compilation units.
///
/// It extracts directives, declarations, members, parameters and annotation
/// metadata. Function/method bodies are never parsed: they are skipped in
/// O(1) using the bracket pairs computed by the lexer. Expressions are only
/// evaluated where metadata lives (annotation arguments, field initializers,
/// enum constant arguments) and anything not understood becomes a [RawExpr].
///
/// On syntax it does not understand the parser records a [DartScanError] and
/// resynchronizes at the next member / top-level boundary; it never throws.
library;

import 'dart:typed_data';

import 'lexer.dart';
import 'model.dart';

/// Scans [source] and returns its structural summary.
///
/// [importPrefixes] can supply prefixes known from elsewhere (useful for
/// `part` files, which inherit the library's imports). Prefixes declared by
/// the unit's own imports are always known.
DartLibraryInfo scanDartLibrary(String source,
    {String uri = '', Set<String>? importPrefixes}) {
  final tokens = tokenize(source);
  return DartParser(tokens, uri: uri, importPrefixes: importPrefixes).parse();
}

/// Annotation names that make a file interesting to the Angular compiler.
const List<String> angularAnnotationNames = [
  'Component',
  'Directive',
  'Pipe',
  'Injectable',
  'Service',
  'NgModule',
  // AngularDart: `@GenerateInjector` on top-level variables.
  'GenerateInjector',
];

/// Cheap pre-filter: true if [source] contains `@Component`, `@Directive`,
/// `@Pipe`, `@Injectable`, `@Service` or `@NgModule` (optionally
/// import-prefixed, e.g. `@ng.Component`). May return false positives (comments, strings) but never
/// false negatives for annotations written in the usual way.
bool mightContainAngularAnnotations(String source,
    {List<String> names = angularAnnotationNames}) {
  final len = source.length;
  var pos = source.indexOf('@');
  while (pos >= 0) {
    var p = pos + 1;
    // Optional `prefix.`.
    var q = p;
    while (q < len && _isIdentPartCu(source.codeUnitAt(q))) {
      q++;
    }
    if (q < len && q > p && source.codeUnitAt(q) == 0x2E /* . */) {
      if (_matchesAnyName(source, q + 1, names)) return true;
    }
    if (_matchesAnyName(source, p, names)) return true;
    pos = source.indexOf('@', pos + 1);
  }
  return false;
}

bool _isIdentPartCu(int c) =>
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x5F ||
    c == 0x24;

bool _matchesAnyName(String s, int p, List<String> names) {
  final len = s.length;
  outer:
  for (final n in names) {
    final e = p + n.length;
    if (e > len) continue;
    for (var k = 0; k < n.length; k++) {
      if (s.codeUnitAt(p + k) != n.codeUnitAt(k)) continue outer;
    }
    if (e < len && _isIdentPartCu(s.codeUnitAt(e))) continue;
    return true;
  }
  return false;
}

const Set<String> _classModifiers = {
  'abstract',
  'base',
  'final',
  'interface',
  'sealed',
  'augment',
  'macro',
};

const Set<String> _topLevelStarters = {
  'class',
  'abstract',
  'base',
  'sealed',
  'interface',
  'mixin',
  'enum',
  'extension',
  'typedef',
  'import',
  'export',
  'part',
  'library',
};

final class _ClassBuilder {
  final String name;
  final List<DartConstructor> constructors = [];
  final List<DartField> fields = [];
  final List<DartMethod> methods = [];
  _ClassBuilder(this.name);
}

/// Parser over a [TokenStream]. Use [scanDartLibrary] for the common case.
final class DartParser {
  final TokenStream ts;
  final String src;
  final String uri;
  final Uint8List _k;
  final Int32List _st;
  final Int32List _en;
  final Int32List _mt;
  final int _eof;
  final Set<String> _prefixes;

  final List<DartScanError> _errors = [];
  final List<DartDirective> _directives = [];
  final List<DartClassInfo> _classes = [];
  final List<DartTopLevelVariable> _variables = [];
  final List<DartFunctionInfo> _functions = [];
  final List<DartTypedefInfo> _typedefs = [];
  String? _libraryName;

  /// End token index of the last [_parsePrimary] call.
  int _pe = 0;

  DartParser(this.ts, {this.uri = '', Set<String>? importPrefixes})
      : src = ts.source,
        _k = ts.kinds,
        _st = ts.starts,
        _en = ts.ends,
        _mt = ts.matches,
        _eof = ts.eofIndex,
        _prefixes = {...?importPrefixes};

  DartLibraryInfo parse() {
    var i = 0;
    while (_k[i] != TokenKind.eof) {
      final before = i;
      i = _parseTopLevel(i);
      if (i <= before) i = before + 1;
    }
    return DartLibraryInfo(
      uri: uri,
      libraryName: _libraryName,
      directives: _directives,
      classes: _classes,
      variables: _variables,
      functions: _functions,
      typedefs: _typedefs,
      errors: [...ts.errors, ..._errors],
    );
  }

  // -------------------------------------------------------------------------
  // Token helpers
  // -------------------------------------------------------------------------

  bool _w(int i, String word) => ts.isWord(i, word);
  bool _id(int i) => _k[i] == TokenKind.identifier;
  String _lex(int i) => src.substring(_st[i], _en[i]);
  String _txt(int from, int to) => ts.text(from, to);

  /// Source text of tokens [from, to) with comments removed (types may
  /// contain `/*...*/` annotations such as `dynamic/*String|int*/`).
  String _typeTxt(int from, int to) {
    if (to <= from) return '';
    final s = _st[from];
    final e = _en[to - 1];
    var hasSlash = false;
    for (var p = s; p < e; p++) {
      if (src.codeUnitAt(p) == 0x2F) {
        hasSlash = true;
        break;
      }
    }
    if (!hasSlash) return src.substring(s, e);
    // Is the slash inside a gap (comment) rather than a token? Rebuild.
    final b = StringBuffer();
    for (var t = from; t < to; t++) {
      if (t > from && _st[t] != _en[t - 1]) {
        var hasSpace = false;
        for (var p = _en[t - 1]; p < _st[t]; p++) {
          final c = src.codeUnitAt(p);
          if (c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09) {
            hasSpace = true;
            break;
          }
        }
        if (hasSpace) b.write(' ');
      }
      b.write(src.substring(_st[t], _en[t]));
    }
    return b.toString();
  }

  /// Index after the bracket matching the opener at [i].
  int _jump(int i) {
    final m = _mt[i];
    return m < 0 ? _eof : m + 1;
  }

  void _error(String message, int i, [int? endTok]) {
    final e = endTok ?? i;
    _errors.add(DartScanError(message, _st[i], _en[e < i ? i : e]));
  }

  bool _isClose(int k) =>
      k == TokenKind.closeParen ||
      k == TokenKind.closeBracket ||
      k == TokenKind.closeBrace ||
      k == TokenKind.eof;

  bool _startsLine(int i) {
    var p = _st[i] - 1;
    while (p >= 0) {
      final c = src.codeUnitAt(p);
      if (c == 0x0A || c == 0x0D) return true;
      if (c != 0x20 && c != 0x09) return false;
      p--;
    }
    return true;
  }

  bool _looksLikePrefix(String first, String second) {
    if (_prefixes.contains(first)) return true;
    // Heuristic for part files / unknown imports: `ng.Component`.
    final f = first.codeUnitAt(0);
    final s = second.codeUnitAt(0);
    final fLower = (f >= 0x61 && f <= 0x7A) || f == 0x5F || f == 0x24;
    var sIdx = 0;
    while (sIdx < second.length - 1 && second.codeUnitAt(sIdx) == 0x5F) {
      sIdx++;
    }
    final s2 = second.codeUnitAt(sIdx);
    final sUpper = (s >= 0x41 && s <= 0x5A) || (s2 >= 0x41 && s2 <= 0x5A);
    return fLower && sUpper && !first.startsWith('_');
  }

  // -------------------------------------------------------------------------
  // Recovery
  // -------------------------------------------------------------------------

  int _recover(int i, int limit, bool topLevel, String message) {
    _error(message, i);
    final start = i;
    while (i < limit) {
      final k = _k[i];
      if (k == TokenKind.eof) return i;
      if (k == TokenKind.semicolon) return i + 1;
      if (k == TokenKind.openBrace) return _jump(i);
      if (k == TokenKind.openParen || k == TokenKind.openBracket) {
        i = _jump(i);
        continue;
      }
      if (_isClose(k)) return i == start ? i + 1 : i;
      if (i > start && _startsLine(i)) {
        if (k == TokenKind.at) return i;
        if (topLevel && k == TokenKind.identifier) {
          final word = _lex(i);
          if (_topLevelStarters.contains(word)) return i;
        }
      }
      i++;
    }
    return i;
  }

  // -------------------------------------------------------------------------
  // Top level
  // -------------------------------------------------------------------------

  int _parseTopLevel(int i) {
    final k = _k[i];
    if (k == TokenKind.semicolon) return i + 1;
    final declStart = i;
    final doc0 = ts.docCommentBefore(i);
    final annotations = <DartAnnotation>[];
    i = _parseMetadata(i, annotations);
    final doc = doc0 ?? (annotations.isEmpty ? null : ts.docCommentBefore(i));
    if (_k[i] == TokenKind.eof) {
      if (annotations.isNotEmpty) _error('Dangling metadata', declStart);
      return i;
    }
    if (_k[i] != TokenKind.identifier) {
      if (_k[i] == TokenKind.openParen) {
        // Record-typed top-level declaration.
        return _parseMember(i, _eof, declStart, annotations, doc, null);
      }
      return _recover(i, _eof, true, 'Unexpected token "${_lex(i)}"');
    }
    switch (_lex(i)) {
      case 'import':
        if (_k[i + 1] == TokenKind.string) {
          return _parseImportExport(i, DartDirectiveKind.import, annotations);
        }
      case 'export':
        if (_k[i + 1] == TokenKind.string) {
          return _parseImportExport(i, DartDirectiveKind.export, annotations);
        }
      case 'part':
        if (_k[i + 1] == TokenKind.string || _w(i + 1, 'of')) {
          return _parsePart(i, annotations);
        }
      case 'library':
        if (_k[i + 1] == TokenKind.semicolon || _id(i + 1)) {
          return _parseLibrary(i, annotations);
        }
      case 'typedef':
        return _parseTypedef(i, declStart, annotations);
    }
    // Class-like declarations with modifiers.
    var j = i;
    final mods = <String>[];
    while (true) {
      if (_w(j, 'mixin') && _w(j + 1, 'class')) {
        mods.add('mixin');
        j++;
        continue;
      }
      if (_id(j) && _id(j + 1)) {
        final word = _lex(j);
        if (_classModifiers.contains(word)) {
          mods.add(word);
          j++;
          continue;
        }
      }
      break;
    }
    if (_w(j, 'class') && _id(j + 1)) {
      return _parseClass(j, declStart, mods, annotations, doc);
    }
    if (_w(j, 'mixin') && _id(j + 1)) {
      return _parseMixin(j, declStart, mods, annotations, doc);
    }
    if (_w(j, 'enum') && _id(j + 1)) {
      return _parseEnum(j, declStart, mods, annotations, doc);
    }
    if (_w(j, 'extension') && (_id(j + 1) || _k[j + 1] == TokenKind.lt)) {
      return _parseExtension(j, declStart, mods, annotations, doc);
    }
    return _parseMember(i, _eof, declStart, annotations, doc, null);
  }

  int _parseImportExport(
      int i, DartDirectiveKind kind, List<DartAnnotation> annotations) {
    final start = i;
    i++;
    var j = i;
    while (_k[j] == TokenKind.string) {
      j++;
    }
    final uriLit = _decodeStrings(i, j);
    i = j;
    final configurations = <DartDirectiveConfiguration>[];
    String? prefix;
    var deferred = false;
    final show = <String>[];
    final hide = <String>[];
    while (true) {
      if (_w(i, 'if') && _k[i + 1] == TokenKind.openParen) {
        final close = _mt[i + 1];
        if (close < 0) break;
        var c = i + 2;
        final nameStart = c;
        while (c < close && !ts.isText(c, '==')) {
          c++;
        }
        final name = _txt(nameStart, c);
        String? value;
        if (c < close) value = _stringValueOrText(c + 1, close);
        var u = close + 1;
        var ue = u;
        while (_k[ue] == TokenKind.string) {
          ue++;
        }
        final cu = ue > u ? _decodeStrings(u, ue).value : '';
        configurations.add(DartDirectiveConfiguration(name, value, cu));
        i = ue;
        continue;
      }
      if (_w(i, 'deferred')) {
        deferred = true;
        i++;
        continue;
      }
      if (_w(i, 'as') && _id(i + 1)) {
        prefix = _lex(i + 1);
        i += 2;
        continue;
      }
      if ((_w(i, 'show') || _w(i, 'hide')) && _id(i + 1)) {
        final list = _w(i, 'show') ? show : hide;
        i++;
        while (_id(i)) {
          list.add(_lex(i));
          i++;
          if (_k[i] == TokenKind.comma && _id(i + 1)) {
            i++;
          } else {
            break;
          }
        }
        continue;
      }
      break;
    }
    if (prefix != null) _prefixes.add(prefix);
    final int end;
    if (_k[i] == TokenKind.semicolon) {
      end = _en[i];
      i++;
    } else {
      end = _en[i - 1];
      _error('Expected ";" after ${kind.name} directive', i);
      i = _recover(i, _eof, true, 'Unexpected token in directive');
    }
    _directives.add(DartDirective(
      kind: kind,
      uri: uriLit.value,
      prefix: prefix,
      deferred: deferred,
      show: show,
      hide: hide,
      configurations: configurations,
      annotations: annotations,
      offset: annotations.isEmpty ? _st[start] : annotations.first.offset,
      end: end,
    ));
    return i;
  }

  String _stringValueOrText(int from, int to) {
    if (from < to && _k[from] == TokenKind.string) {
      return _decodeStrings(from, to).value;
    }
    return _txt(from, to);
  }

  int _parsePart(int i, List<DartAnnotation> annotations) {
    final start = i;
    i++;
    var kind = DartDirectiveKind.part;
    var isName = false;
    String value;
    if (_w(i, 'of')) {
      kind = DartDirectiveKind.partOf;
      i++;
      if (_k[i] == TokenKind.string) {
        var j = i;
        while (_k[j] == TokenKind.string) {
          j++;
        }
        value = _decodeStrings(i, j).value;
        i = j;
      } else {
        final s = i;
        while (_id(i) && _k[i + 1] == TokenKind.dot) {
          i += 2;
        }
        if (_id(i)) i++;
        value = _txt(s, i);
        isName = true;
      }
    } else {
      var j = i;
      while (_k[j] == TokenKind.string) {
        j++;
      }
      value = _decodeStrings(i, j).value;
      i = j;
    }
    final int end;
    if (_k[i] == TokenKind.semicolon) {
      end = _en[i];
      i++;
    } else {
      end = _en[i - 1];
      i = _recover(i, _eof, true, 'Expected ";" after part directive');
    }
    _directives.add(DartDirective(
      kind: kind,
      uri: value,
      isNameReference: isName,
      annotations: annotations,
      offset: annotations.isEmpty ? _st[start] : annotations.first.offset,
      end: end,
    ));
    return i;
  }

  int _parseLibrary(int i, List<DartAnnotation> annotations) {
    final start = i;
    i++;
    final s = i;
    while (_id(i) && _k[i + 1] == TokenKind.dot) {
      i += 2;
    }
    if (_id(i)) i++;
    final name = i > s ? _txt(s, i) : null;
    _libraryName = name;
    final int end;
    if (_k[i] == TokenKind.semicolon) {
      end = _en[i];
      i++;
    } else {
      end = _en[i - 1];
      i = _recover(i, _eof, true, 'Expected ";" after library directive');
    }
    _directives.add(DartDirective(
      kind: DartDirectiveKind.library,
      uri: name ?? '',
      isNameReference: true,
      annotations: annotations,
      offset: annotations.isEmpty ? _st[start] : annotations.first.offset,
      end: end,
    ));
    return i;
  }

  int _parseTypedef(int i, int declStart, List<DartAnnotation> annotations) {
    final start = i;
    // Find the terminating ';'.
    var j = i + 1;
    var nameTok = -1;
    String? typeParams;
    if (_id(j) && (_k[j + 1] == TokenKind.eq || _k[j + 1] == TokenKind.lt)) {
      nameTok = j;
      if (_k[j + 1] == TokenKind.lt) {
        final m = _matchTypeArgs(j + 1, false);
        if (m > 0 && (_k[m] == TokenKind.eq)) {
          typeParams = _typeTxt(j + 1, m);
        } else if (m > 0 &&
            (TokenKind.gtCount(_k[m - 1]) > 0 &&
                (_k[m - 1] == TokenKind.gtEq ||
                    _k[m - 1] == TokenKind.gtGtEq ||
                    _k[m - 1] == TokenKind.gtGtGtEq))) {
          typeParams = _typeTxt(j + 1, m);
        } else {
          nameTok = -1;
        }
      }
    }
    while (true) {
      final k = _k[j];
      if (k == TokenKind.semicolon || k == TokenKind.eof) break;
      if (k == TokenKind.openParen ||
          k == TokenKind.openBracket ||
          k == TokenKind.openBrace) {
        if (nameTok < 0 && k == TokenKind.openParen) {
          // Old style: `typedef void F<T>(T x);` → name before '(' / '<'.
          var n = j - 1;
          if (TokenKind.gtCount(_k[n]) > 0) {
            var d = 0;
            while (n > start) {
              d += TokenKind.gtCount(_k[n]);
              if (_k[n] == TokenKind.lt) d--;
              if (d == 0) break;
              n--;
            }
            typeParams = _typeTxt(n, j);
            n--;
          }
          if (_id(n) && n > start) nameTok = n;
        }
        j = _jump(j);
        continue;
      }
      if (_isClose(k)) break;
      j++;
    }
    if (_k[j] != TokenKind.semicolon) {
      return _recover(j, _eof, true, 'Expected ";" after typedef');
    }
    if (nameTok > 0) {
      _typedefs.add(DartTypedefInfo(
        name: _lex(nameTok),
        typeParameters: typeParams,
        annotations: annotations,
        offset: annotations.isEmpty ? _st[start] : annotations.first.offset,
        end: _en[j],
        nameOffset: _st[nameTok],
      ));
    } else {
      _error('Could not determine typedef name', start);
    }
    return j + 1;
  }

  // -------------------------------------------------------------------------
  // Metadata
  // -------------------------------------------------------------------------

  int _parseMetadata(int i, List<DartAnnotation> out) {
    while (_k[i] == TokenKind.at) {
      final start = i;
      i++;
      if (!_id(i)) {
        _error('Expected annotation name', start);
        return i;
      }
      final nameToks = <int>[i];
      i++;
      while (_k[i] == TokenKind.dot && _id(i + 1)) {
        nameToks.add(i + 1);
        i += 2;
      }
      String? typeArgs;
      if (_k[i] == TokenKind.lt) {
        final m = _matchTypeArgs(i, false);
        if (m > 0 &&
            (_k[m] == TokenKind.openParen ||
                (_k[m] == TokenKind.dot && _id(m + 1)))) {
          typeArgs = _typeTxt(i, m);
          i = m;
          if (_k[i] == TokenKind.dot) {
            nameToks.add(i + 1);
            i += 2;
          }
        }
      }
      DartArguments? args;
      if (_k[i] == TokenKind.openParen && _annotationArgsFollow(i)) {
        args = _parseArguments(i);
        i = _jump(i);
      }
      final names = [for (final t in nameToks) _lex(t)];
      String? prefix;
      String name;
      String? ctor;
      if (names.length >= 2 && _looksLikePrefix(names[0], names[1])) {
        prefix = names[0];
        name = names[1];
        ctor = names.length > 2 ? names.sublist(2).join('.') : null;
      } else {
        name = names[0];
        ctor = names.length > 1 ? names.sublist(1).join('.') : null;
      }
      out.add(DartAnnotation(
        name: name,
        prefix: prefix,
        constructorName: ctor,
        typeArguments: typeArgs,
        arguments: args,
        offset: _st[start],
        end: _en[i - 1],
      ));
    }
    return i;
  }

  /// Decides whether `(` at [i] after an annotation name is its argument
  /// list or the start of a record type (`@override (int, int) get x`).
  bool _annotationArgsFollow(int i) {
    if (ts.adjacentToNext(i - 1)) return true;
    final m = _mt[i];
    if (m < 0) return true;
    final after = m + 1;
    if (_k[after] == TokenKind.question) return false;
    if (_id(after)) {
      final w = _lex(after);
      switch (w) {
        case 'class':
        case 'abstract':
        case 'base':
        case 'final':
        case 'sealed':
        case 'interface':
        case 'mixin':
        case 'enum':
        case 'extension':
        case 'typedef':
        case 'const':
        case 'var':
        case 'late':
        case 'static':
        case 'external':
        case 'factory':
        case 'covariant':
        case 'required':
        case 'void':
        case 'import':
        case 'export':
        case 'part':
        case 'library':
          return true;
      }
      return false;
    }
    return true;
  }

  // -------------------------------------------------------------------------
  // Types
  // -------------------------------------------------------------------------

  /// Matches `<...>` starting at [i] (a `<` token). Returns the index after
  /// the closing `>` or -1. In [expr] mode applies Dart's disambiguation
  /// rule (the token after `>` must be one that cannot continue a relational
  /// expression).
  int _matchTypeArgs(int i, bool expr) {
    var depth = 0;
    var j = i;
    while (true) {
      final k = _k[j];
      if (k == TokenKind.lt) {
        depth++;
        j++;
        continue;
      }
      final gc = TokenKind.gtCount(k);
      if (gc > 0) {
        final hasEq = k == TokenKind.gtEq ||
            k == TokenKind.gtGtEq ||
            k == TokenKind.gtGtGtEq;
        depth -= gc;
        if (hasEq) {
          if (expr || depth > 0) return -1;
          return j + 1;
        }
        if (depth == 0) {
          j++;
          break;
        }
        if (depth < 0) return expr ? -1 : j + 1;
        j++;
        continue;
      }
      switch (k) {
        case TokenKind.identifier:
        case TokenKind.dot:
        case TokenKind.comma:
        case TokenKind.question:
          j++;
          continue;
        case TokenKind.openParen:
          final m = _mt[j];
          if (m < 0) return -1;
          j = m + 1;
          continue;
        case TokenKind.at:
          if (expr) return -1;
          j++;
          continue;
      }
      return -1;
    }
    if (!expr) return j;
    switch (_k[j]) {
      case TokenKind.openParen:
      case TokenKind.closeParen:
      case TokenKind.closeBracket:
      case TokenKind.closeBrace:
      case TokenKind.colon:
      case TokenKind.semicolon:
      case TokenKind.comma:
      case TokenKind.dot:
      case TokenKind.questionDot:
      case TokenKind.dotDot:
      case TokenKind.questionDotDot:
      case TokenKind.questionQuestion:
      case TokenKind.question:
      case TokenKind.eof:
        return j;
      case TokenKind.operator:
        if (ts.isText(j, '==') || ts.isText(j, '!=')) return j;
    }
    return -1;
  }

  /// Skips a type starting at [i]; returns the index after it, or -1.
  int _skipType(int i) {
    var j = i;
    final k = _k[j];
    if (k == TokenKind.openParen) {
      final m = _mt[j];
      if (m < 0) return -1;
      j = m + 1;
      if (_k[j] == TokenKind.question) j++;
    } else if (k == TokenKind.identifier) {
      if (!(_w(j, 'Function') &&
          (_k[j + 1] == TokenKind.openParen || _k[j + 1] == TokenKind.lt))) {
        j++;
        if (_k[j] == TokenKind.dot && _id(j + 1)) j += 2;
        if (_k[j] == TokenKind.lt) {
          final m = _matchTypeArgs(j, false);
          if (m < 0) return -1;
          j = m;
        }
        if (_k[j] == TokenKind.question) j++;
      }
    } else {
      return -1;
    }
    while (_w(j, 'Function') &&
        (_k[j + 1] == TokenKind.openParen || _k[j + 1] == TokenKind.lt)) {
      j++;
      if (_k[j] == TokenKind.lt) {
        final m = _matchTypeArgs(j, false);
        if (m < 0) return -1;
        j = m;
      }
      if (_k[j] != TokenKind.openParen) return -1;
      final m = _mt[j];
      if (m < 0) return -1;
      j = m + 1;
      if (_k[j] == TokenKind.question) j++;
    }
    return j;
  }

  /// Parses `T, U<V>, ...`; returns the index after the list.
  int _parseTypeList(int i, List<String> out) {
    while (true) {
      final e = _skipType(i);
      if (e < 0) return i;
      out.add(_typeTxt(i, e));
      i = e;
      if (_k[i] == TokenKind.comma) {
        i++;
        continue;
      }
      return i;
    }
  }

  // -------------------------------------------------------------------------
  // Class-like declarations
  // -------------------------------------------------------------------------

  /// Parses `extends/with/implements/on` clauses until `{`, `;` or `=`.
  int _parseClauses(int i, List<String> supers, List<String> mixins,
      List<String> interfaces, List<String> onTypes) {
    while (true) {
      if (_w(i, 'extends')) {
        final e = _skipType(i + 1);
        if (e < 0) return i;
        supers.add(_typeTxt(i + 1, e));
        i = e;
      } else if (_w(i, 'with')) {
        i = _parseTypeList(i + 1, mixins);
      } else if (_w(i, 'implements')) {
        i = _parseTypeList(i + 1, interfaces);
      } else if (_w(i, 'on')) {
        i = _parseTypeList(i + 1, onTypes);
      } else if (_w(i, 'native') && _k[i + 1] == TokenKind.string) {
        i += 2;
      } else {
        return i;
      }
    }
  }

  int _parseTypeParams(int i, void Function(String) set) {
    if (_k[i] != TokenKind.lt) return i;
    final m = _matchTypeArgs(i, false);
    if (m < 0) return i;
    set(_typeTxt(i, m));
    return m;
  }

  int _declOffset(int declStart, List<DartAnnotation> annotations) =>
      annotations.isEmpty ? _st[declStart] : annotations.first.offset;

  int _parseClass(int kw, int declStart, List<String> mods,
      List<DartAnnotation> annotations, String? doc) {
    final nameTok = kw + 1;
    final name = _lex(nameTok);
    var i = nameTok + 1;
    String? typeParams;
    i = _parseTypeParams(i, (s) => typeParams = s);
    final supers = <String>[];
    final mixins = <String>[];
    final interfaces = <String>[];
    final onTypes = <String>[];
    if (_k[i] == TokenKind.eq) {
      // Mixin application: class A = B with C implements D;
      final e = _skipType(i + 1);
      if (e > 0) {
        supers.add(_typeTxt(i + 1, e));
        i = e;
      } else {
        i++;
      }
      i = _parseClauses(i, supers, mixins, interfaces, onTypes);
      if (_k[i] != TokenKind.semicolon) {
        return _recover(i, _eof, true, 'Expected ";" after mixin application');
      }
      _classes.add(DartClassInfo(
        kind: DartClassKind.mixinApplication,
        name: name,
        modifiers: mods,
        typeParameters: typeParams,
        superclass: supers.isEmpty ? null : supers.first,
        interfaces: interfaces,
        mixins: mixins,
        onTypes: onTypes,
        annotations: annotations,
        constructors: const [],
        fields: const [],
        methods: const [],
        enumValues: const [],
        docComment: doc,
        offset: _declOffset(declStart, annotations),
        end: _en[i],
        nameOffset: _st[nameTok],
        bodyOffset: -1,
        bodyEnd: -1,
      ));
      return i + 1;
    }
    i = _parseClauses(i, supers, mixins, interfaces, onTypes);
    return _finishClassLike(
        DartClassKind.classDecl,
        i,
        declStart,
        nameTok,
        name,
        mods,
        typeParams,
        supers,
        mixins,
        interfaces,
        onTypes,
        annotations,
        doc);
  }

  int _parseMixin(int kw, int declStart, List<String> mods,
      List<DartAnnotation> annotations, String? doc) {
    final nameTok = kw + 1;
    final name = _lex(nameTok);
    var i = nameTok + 1;
    String? typeParams;
    i = _parseTypeParams(i, (s) => typeParams = s);
    final supers = <String>[];
    final mixins = <String>[];
    final interfaces = <String>[];
    final onTypes = <String>[];
    i = _parseClauses(i, supers, mixins, interfaces, onTypes);
    return _finishClassLike(
        DartClassKind.mixinDecl,
        i,
        declStart,
        nameTok,
        name,
        mods,
        typeParams,
        supers,
        mixins,
        interfaces,
        onTypes,
        annotations,
        doc);
  }

  int _finishClassLike(
    DartClassKind kind,
    int i,
    int declStart,
    int nameTok,
    String name,
    List<String> mods,
    String? typeParams,
    List<String> supers,
    List<String> mixins,
    List<String> interfaces,
    List<String> onTypes,
    List<DartAnnotation> annotations,
    String? doc, {
    String? reprType,
    String? reprName,
    DartConstructor? primaryCtor,
  }) {
    if (_k[i] != TokenKind.openBrace) {
      _error('Expected "{" to start the body of $name', i);
      // Try to find the body brace.
      var j = i;
      while (_k[j] != TokenKind.eof &&
          _k[j] != TokenKind.openBrace &&
          _k[j] != TokenKind.semicolon &&
          !_isClose(_k[j])) {
        j = TokenKind.isOpenBracket(_k[j]) ? _jump(j) : j + 1;
      }
      if (_k[j] != TokenKind.openBrace) return j + 1;
      i = j;
    }
    final open = i;
    final close = _mt[open] < 0 ? _eof : _mt[open];
    final cls = _ClassBuilder(name);
    if (primaryCtor != null) cls.constructors.add(primaryCtor);
    final enumValues = <DartEnumValue>[];
    var j = open + 1;
    if (kind == DartClassKind.enumDecl) {
      j = _parseEnumValues(j, close, enumValues);
    }
    _parseClassBody(j, close, cls);
    _classes.add(DartClassInfo(
      kind: kind,
      name: name,
      modifiers: mods,
      typeParameters: typeParams,
      superclass: supers.isEmpty ? null : supers.first,
      interfaces: interfaces,
      mixins: mixins,
      onTypes: onTypes,
      representationType: reprType,
      representationName: reprName,
      annotations: annotations,
      constructors: cls.constructors,
      fields: cls.fields,
      methods: cls.methods,
      enumValues: enumValues,
      docComment: doc,
      offset: _declOffset(declStart, annotations),
      end: _en[close],
      nameOffset: nameTok >= 0 ? _st[nameTok] : _st[declStart],
      bodyOffset: _st[open],
      bodyEnd: _en[close],
    ));
    return close == _eof ? _eof : close + 1;
  }

  int _parseEnum(int kw, int declStart, List<String> mods,
      List<DartAnnotation> annotations, String? doc) {
    final nameTok = kw + 1;
    final name = _lex(nameTok);
    var i = nameTok + 1;
    String? typeParams;
    i = _parseTypeParams(i, (s) => typeParams = s);
    final supers = <String>[];
    final mixins = <String>[];
    final interfaces = <String>[];
    final onTypes = <String>[];
    i = _parseClauses(i, supers, mixins, interfaces, onTypes);
    return _finishClassLike(
        DartClassKind.enumDecl,
        i,
        declStart,
        nameTok,
        name,
        mods,
        typeParams,
        supers,
        mixins,
        interfaces,
        onTypes,
        annotations,
        doc);
  }

  int _parseEnumValues(int i, int close, List<DartEnumValue> out) {
    while (i < close) {
      final start = i;
      final annotations = <DartAnnotation>[];
      i = _parseMetadata(i, annotations);
      if (_k[i] == TokenKind.semicolon) return i + 1;
      if (i >= close) return i;
      if (!_id(i)) {
        _error('Expected enum value', i);
        // Skip to ',' / ';'.
        while (i < close &&
            _k[i] != TokenKind.comma &&
            _k[i] != TokenKind.semicolon) {
          i = TokenKind.isOpenBracket(_k[i]) ? _jump(i) : i + 1;
        }
        if (_k[i] == TokenKind.comma) i++;
        continue;
      }
      final nameTok = i;
      i++;
      String? typeArgs;
      String? ctor;
      DartArguments? args;
      if (_k[i] == TokenKind.lt) {
        final m = _matchTypeArgs(i, false);
        if (m > 0) {
          typeArgs = _typeTxt(i, m);
          i = m;
        }
      }
      if (_k[i] == TokenKind.dot && _id(i + 1)) {
        ctor = _lex(i + 1);
        i += 2;
      }
      if (_k[i] == TokenKind.openParen) {
        args = _parseArguments(i);
        i = _jump(i);
      }
      out.add(DartEnumValue(
        name: _lex(nameTok),
        annotations: annotations,
        constructorName: ctor,
        typeArguments: typeArgs,
        arguments: args,
        offset: annotations.isEmpty ? _st[nameTok] : _st[start],
        end: _en[i - 1],
      ));
      if (_k[i] == TokenKind.comma) {
        i++;
        continue;
      }
      if (_k[i] == TokenKind.semicolon) return i + 1;
      if (i >= close) return i;
      _error('Expected "," or ";" after enum value', i);
      while (i < close &&
          _k[i] != TokenKind.comma &&
          _k[i] != TokenKind.semicolon) {
        i = TokenKind.isOpenBracket(_k[i]) ? _jump(i) : i + 1;
      }
      if (_k[i] == TokenKind.semicolon) return i + 1;
      if (_k[i] == TokenKind.comma) i++;
    }
    return i;
  }

  int _parseExtension(int kw, int declStart, List<String> mods,
      List<DartAnnotation> annotations, String? doc) {
    var i = kw + 1;
    final supers = <String>[];
    final mixins = <String>[];
    final interfaces = <String>[];
    final onTypes = <String>[];
    String? typeParams;
    if (_w(i, 'type') && _id(i + 1) && !_w(i + 1, 'on')) {
      // Extension type.
      i++;
      var isConst = false;
      if (_w(i, 'const') && _id(i + 1)) {
        isConst = true;
        i++;
      }
      final nameTok = i;
      final name = _lex(nameTok);
      i++;
      i = _parseTypeParams(i, (s) => typeParams = s);
      String? ctorName;
      var ctorNameTok = nameTok;
      if (_k[i] == TokenKind.dot && _id(i + 1)) {
        ctorName = _lex(i + 1);
        ctorNameTok = i + 1;
        i += 2;
      }
      DartConstructor? primary;
      String? reprType;
      String? reprName;
      if (_k[i] == TokenKind.openParen) {
        final params = _parseParams(i);
        final close = _jump(i);
        if (params.isNotEmpty) {
          reprType = params.first.type;
          reprName = params.first.name;
        }
        primary = DartConstructor(
          name: ctorName,
          isConst: isConst,
          parameters: params,
          annotations: const [],
          offset: _st[nameTok],
          end: _en[close - 1],
          nameOffset: _st[ctorNameTok],
        );
        i = close;
      } else {
        _error('Expected representation declaration', i);
      }
      i = _parseClauses(i, supers, mixins, interfaces, onTypes);
      return _finishClassLike(
          DartClassKind.extensionTypeDecl,
          i,
          declStart,
          nameTok,
          name,
          mods,
          typeParams,
          supers,
          mixins,
          interfaces,
          onTypes,
          annotations,
          doc,
          reprType: reprType,
          reprName: reprName,
          primaryCtor: primary);
    }
    var nameTok = -1;
    var name = '';
    if (_id(i) && !_w(i, 'on')) {
      nameTok = i;
      name = _lex(i);
      i++;
    }
    i = _parseTypeParams(i, (s) => typeParams = s);
    if (_w(i, 'on')) {
      final e = _skipType(i + 1);
      if (e > 0) {
        onTypes.add(_typeTxt(i + 1, e));
        i = e;
      } else {
        _error('Expected extended type', i + 1);
      }
    } else {
      _error('Expected "on" in extension declaration', i);
    }
    i = _parseClauses(i, supers, mixins, interfaces, onTypes);
    return _finishClassLike(
        DartClassKind.extensionDecl,
        i,
        declStart,
        nameTok >= 0 ? nameTok : kw,
        name,
        mods,
        typeParams,
        supers,
        mixins,
        interfaces,
        onTypes,
        annotations,
        doc);
  }

  void _parseClassBody(int i, int close, _ClassBuilder cls) {
    while (i < close) {
      final k = _k[i];
      if (k == TokenKind.semicolon) {
        i++;
        continue;
      }
      if (k == TokenKind.eof) return;
      final declStart = i;
      final doc0 = ts.docCommentBefore(i);
      final annotations = <DartAnnotation>[];
      i = _parseMetadata(i, annotations);
      final doc = doc0 ?? (annotations.isEmpty ? null : ts.docCommentBefore(i));
      if (i >= close) {
        if (annotations.isNotEmpty) _error('Dangling metadata', declStart);
        return;
      }
      final before = i;
      i = _parseMember(i, close, declStart, annotations, doc, cls);
      if (i <= before) i = before + 1;
    }
  }

  // -------------------------------------------------------------------------
  // Members (also used for top-level functions/variables)
  // -------------------------------------------------------------------------

  /// True if the built-in identifier at [i] acts as a modifier (rather than
  /// as the declared name).
  bool _modifierFollows(int i) {
    final n = _k[i + 1];
    if (n == TokenKind.identifier) return true;
    if (n == TokenKind.openParen) {
      final m = _mt[i + 1];
      if (m < 0) return false;
      final a = _k[m + 1];
      return a == TokenKind.identifier || a == TokenKind.question;
    }
    return false;
  }

  bool _isOperatorName(int i) {
    final k = _k[i];
    return k != TokenKind.identifier &&
        k != TokenKind.openParen &&
        k != TokenKind.eof &&
        k != TokenKind.semicolon &&
        k != TokenKind.eq &&
        k != TokenKind.comma &&
        k != TokenKind.closeBrace;
  }

  int _parseMember(int i, int limit, int declStart,
      List<DartAnnotation> annotations, String? doc, _ClassBuilder? cls) {
    final topLevel = cls == null;
    var isExternal = false,
        isStatic = false,
        isAbstract = false,
        isCovariant = false,
        isLate = false,
        isFinal = false,
        isConst = false,
        isVar = false;
    // Modifiers.
    loop:
    while (_id(i)) {
      switch (_lex(i)) {
        case 'external':
          if (!_modifierFollows(i)) break loop;
          isExternal = true;
        case 'static':
          if (!_modifierFollows(i)) break loop;
          isStatic = true;
        case 'abstract':
          if (!_modifierFollows(i)) break loop;
          isAbstract = true;
        case 'covariant':
          if (!_modifierFollows(i)) break loop;
          isCovariant = true;
        case 'late':
          if (!_modifierFollows(i)) break loop;
          isLate = true;
        case 'augment':
          if (!_modifierFollows(i)) break loop;
        case 'final':
          isFinal = true;
        case 'const':
          isConst = true;
        case 'var':
          isVar = true;
        default:
          break loop;
      }
      i++;
    }
    final offset = _declOffset(declStart, annotations);

    // Constructors.
    if (cls != null) {
      if (_w(i, 'factory') && _id(i + 1)) {
        return _parseConstructor(i + 1, limit, offset, annotations, doc, cls,
            isConst: isConst, isFactory: true, isExternal: isExternal);
      }
      if (_w(i, cls.name) &&
          (_k[i + 1] == TokenKind.openParen ||
              (_k[i + 1] == TokenKind.dot &&
                  _id(i + 2) &&
                  _k[i + 3] == TokenKind.openParen))) {
        return _parseConstructor(i, limit, offset, annotations, doc, cls,
            isConst: isConst, isFactory: false, isExternal: isExternal);
      }
    }

    // Getter / setter / operator without return type.
    if ((_w(i, 'get') || _w(i, 'set')) &&
        _id(i + 1) &&
        !_id(i + 2) &&
        _k[i + 2] != TokenKind.eq &&
        _k[i + 2] != TokenKind.comma) {
      return _parseMethodLike(
          _w(i, 'get') ? DartMethodKind.getter : DartMethodKind.setter,
          i + 1,
          null,
          limit,
          offset,
          annotations,
          doc,
          cls,
          isStatic: isStatic,
          isExternal: isExternal);
    }
    if (_w(i, 'operator') && _isOperatorName(i + 1)) {
      return _parseMethodLike(DartMethodKind.operator, i + 1, null, limit,
          offset, annotations, doc, cls,
          isStatic: isStatic, isExternal: isExternal);
    }

    String? type;
    int nameTok;
    final t = _skipType(i);
    if (t > i && _id(t)) {
      type = _typeTxt(i, t);
      if ((_w(t, 'get') || _w(t, 'set')) && _id(t + 1)) {
        return _parseMethodLike(
            _w(t, 'get') ? DartMethodKind.getter : DartMethodKind.setter,
            t + 1,
            type,
            limit,
            offset,
            annotations,
            doc,
            cls,
            isStatic: isStatic,
            isExternal: isExternal);
      }
      if (_w(t, 'operator') && _isOperatorName(t + 1)) {
        return _parseMethodLike(DartMethodKind.operator, t + 1, type, limit,
            offset, annotations, doc, cls,
            isStatic: isStatic, isExternal: isExternal);
      }
      nameTok = t;
    } else if (_id(i)) {
      nameTok = i;
    } else {
      return _recover(
          i, limit, topLevel, 'Unexpected token "${_lex(i)}" in declaration');
    }
    final after = _k[nameTok + 1];
    if (after == TokenKind.openParen || after == TokenKind.lt) {
      if (isVar || isFinal || isConst) {
        return _recover(nameTok + 1, limit, topLevel,
            'Unexpected "${_lex(nameTok + 1)}" in variable declaration');
      }
      return _parseMethodLike(DartMethodKind.method, nameTok, type, limit,
          offset, annotations, doc, cls,
          isStatic: isStatic, isExternal: isExternal);
    }
    if (after == TokenKind.eq ||
        after == TokenKind.semicolon ||
        after == TokenKind.comma) {
      return _parseVariables(
          nameTok, type, limit, offset, annotations, doc, cls,
          isStatic: isStatic,
          isFinal: isFinal,
          isConst: isConst,
          isLate: isLate,
          isExternal: isExternal,
          isCovariant: isCovariant,
          isAbstract: isAbstract);
    }
    return _recover(nameTok + 1, limit, topLevel,
        'Unexpected token "${_lex(nameTok + 1)}" after "${_lex(nameTok)}"');
  }

  int _parseVariables(int nameTok, String? type, int limit, int offset,
      List<DartAnnotation> annotations, String? doc, _ClassBuilder? cls,
      {required bool isStatic,
      required bool isFinal,
      required bool isConst,
      required bool isLate,
      required bool isExternal,
      required bool isCovariant,
      required bool isAbstract}) {
    // (nameTok, initStart, initEnd)
    final decls = <int>[];
    var i = nameTok;
    var ok = true;
    while (true) {
      final n = i;
      i++;
      var s = -1, e = -1;
      if (_k[i] == TokenKind.eq) {
        s = i + 1;
        e = _exprEnd(s, limit, false);
        i = e;
      }
      decls
        ..add(n)
        ..add(s)
        ..add(e);
      if (_k[i] == TokenKind.comma && _id(i + 1)) {
        i++;
        continue;
      }
      if (_k[i] == TokenKind.semicolon) break;
      ok = false;
      break;
    }
    final end = ok ? _en[i] : _en[i - 1];
    for (var d = 0; d < decls.length; d += 3) {
      final n = decls[d];
      final s = decls[d + 1];
      final e = decls[d + 2];
      String? init;
      String? callee;
      String? typeArgs;
      DartArguments? args;
      ConstExpr? expr;
      if (s >= 0 && e > s) {
        init = _txt(s, e);
        expr = _tryParseWhole(s, e);
        if (expr is Instantiation) {
          callee = expr.callee;
          typeArgs = expr.typeArguments;
          args = expr.arguments;
        }
      }
      if (cls != null) {
        cls.fields.add(DartField(
          name: _lex(n),
          type: type,
          annotations: annotations,
          isStatic: isStatic,
          isFinal: isFinal,
          isConst: isConst,
          isLate: isLate,
          isExternal: isExternal,
          isCovariant: isCovariant,
          isAbstract: isAbstract,
          initializer: init,
          initializerCallee: callee,
          initializerTypeArgs: typeArgs,
          initializerArguments: args,
          initializerExpression: expr,
          docComment: doc,
          offset: offset,
          end: end,
          nameOffset: _st[n],
        ));
      } else {
        _variables.add(DartTopLevelVariable(
          name: _lex(n),
          type: type,
          annotations: annotations,
          isFinal: isFinal,
          isConst: isConst,
          isLate: isLate,
          isExternal: isExternal,
          initializer: init,
          initializerCallee: callee,
          initializerTypeArgs: typeArgs,
          initializerArguments: args,
          initializerExpression: expr,
          docComment: doc,
          offset: offset,
          end: end,
          nameOffset: _st[n],
        ));
      }
    }
    if (!ok) {
      return _recover(
          i, limit, cls == null, 'Expected ";" after variable declaration');
    }
    return i + 1;
  }

  /// Parses a method/getter/setter/operator/top-level function whose name
  /// starts at [nameTok].
  int _parseMethodLike(
      DartMethodKind kind,
      int nameTok,
      String? returnType,
      int limit,
      int offset,
      List<DartAnnotation> annotations,
      String? doc,
      _ClassBuilder? cls,
      {required bool isStatic,
      required bool isExternal}) {
    var i = nameTok;
    String name;
    if (kind == DartMethodKind.operator) {
      final b = StringBuffer();
      while (
          _k[i] != TokenKind.openParen && _k[i] != TokenKind.eof && i < limit) {
        b.write(_lex(i));
        i++;
      }
      name = b.toString();
    } else {
      name = _lex(i);
      i++;
    }
    String? typeParams;
    if (_k[i] == TokenKind.lt) {
      final m = _matchTypeArgs(i, false);
      if (m > 0) {
        typeParams = _typeTxt(i, m);
        i = m;
      }
    }
    var params = const <DartParameter>[];
    if (_k[i] == TokenKind.openParen) {
      params = _parseParams(i);
      i = _jump(i);
    } else if (kind != DartMethodKind.getter) {
      return _recover(i, limit, cls == null, 'Expected parameter list');
    }
    String? asyncMod;
    final bodyStart = i;
    i = _skipFunctionBody(i, limit);
    if (i < 0) {
      return _recover(bodyStart, limit, cls == null,
          'Expected function body after "$name"');
    }
    if (bodyStart < i) {
      if (_w(bodyStart, 'async')) {
        asyncMod = _k[bodyStart + 1] == TokenKind.star ? 'async*' : 'async';
      } else if (_w(bodyStart, 'sync')) {
        asyncMod = 'sync*';
      }
    }
    final hasBody =
        !(i - 1 == bodyStart && _k[bodyStart] == TokenKind.semicolon);
    if (cls != null) {
      cls.methods.add(DartMethod(
        name: name,
        kind: kind,
        isStatic: isStatic,
        isAbstract: !hasBody && !isExternal,
        isExternal: isExternal,
        returnType: returnType,
        typeParameters: typeParams,
        parameters: params,
        annotations: annotations,
        asyncModifier: asyncMod,
        docComment: doc,
        offset: offset,
        end: _en[i - 1],
        nameOffset: _st[nameTok],
      ));
    } else {
      _functions.add(DartFunctionInfo(
        name: name,
        kind: kind,
        isExternal: isExternal,
        returnType: returnType,
        typeParameters: typeParams,
        parameters: params,
        annotations: annotations,
        asyncModifier: asyncMod,
        docComment: doc,
        offset: offset,
        end: _en[i - 1],
        nameOffset: _st[nameTok],
      ));
    }
    return i;
  }

  /// Skips `async`/`sync*` markers and a body (`{...}`, `=> expr;`, `;`).
  /// Returns the index after the body or -1.
  int _skipFunctionBody(int i, int limit) {
    if (_w(i, 'async')) {
      i++;
      if (_k[i] == TokenKind.star) i++;
    } else if (_w(i, 'sync') && _k[i + 1] == TokenKind.star) {
      i += 2;
    }
    final k = _k[i];
    if (k == TokenKind.openBrace) return _jump(i);
    if (k == TokenKind.semicolon) return i + 1;
    if (k == TokenKind.arrow) {
      final e = _skipToSemicolon(i + 1, limit);
      return e < 0 ? -1 : e;
    }
    if (_w(i, 'native')) {
      final e = _skipToSemicolon(i + 1, limit);
      return e < 0 ? -1 : e;
    }
    return -1;
  }

  /// Skips to the `;` at bracket depth 0; returns the index after it, or -1.
  int _skipToSemicolon(int i, int limit) {
    while (i < limit) {
      final k = _k[i];
      if (k == TokenKind.semicolon) return i + 1;
      if (k == TokenKind.openParen ||
          k == TokenKind.openBracket ||
          k == TokenKind.openBrace) {
        i = _jump(i);
        continue;
      }
      if (_isClose(k)) return -1;
      i++;
    }
    return -1;
  }

  int _parseConstructor(int nameTok, int limit, int offset,
      List<DartAnnotation> annotations, String? doc, _ClassBuilder cls,
      {required bool isConst,
      required bool isFactory,
      required bool isExternal}) {
    var i = nameTok + 1;
    String? name;
    var nameOffsetTok = nameTok;
    while (_k[i] == TokenKind.dot && _id(i + 1)) {
      name = name == null ? _lex(i + 1) : '$name.${_lex(i + 1)}';
      nameOffsetTok = i + 1;
      i += 2;
    }
    if (name == 'new') name = null;
    if (_k[i] != TokenKind.openParen) {
      return _recover(i, limit, false, 'Expected constructor parameters');
    }
    final params = _parseParams(i);
    i = _jump(i);
    String? redirect;
    String? initializers;
    if (_k[i] == TokenKind.colon) {
      final s = i + 1;
      var j = s;
      while (j < limit) {
        final k = _k[j];
        if (k == TokenKind.semicolon) break;
        if (k == TokenKind.openBrace) {
          if (_isBodyBrace(j)) break;
          j = _jump(j);
          continue;
        }
        if (k == TokenKind.openParen || k == TokenKind.openBracket) {
          j = _jump(j);
          continue;
        }
        if (_isClose(k)) break;
        j++;
      }
      initializers = _txt(s, j);
      if (_w(s, 'this')) {
        var r = s + 1;
        while (_k[r] == TokenKind.dot && _id(r + 1)) {
          r += 2;
        }
        redirect = _txt(s, r);
      }
      i = j;
    } else if (_k[i] == TokenKind.eq) {
      final s = i + 1;
      final e = _skipToSemicolon(s, limit);
      if (e < 0) {
        return _recover(s, limit, false, 'Expected ";" after redirect');
      }
      redirect = _txt(s, e - 1);
      i = e - 1;
    }
    final bodyStart = i;
    final e = _skipFunctionBody(i, limit);
    if (e < 0) {
      return _recover(bodyStart, limit, false, 'Expected constructor body');
    }
    cls.constructors.add(DartConstructor(
      name: name,
      isConst: isConst,
      isFactory: isFactory,
      isExternal: isExternal,
      parameters: params,
      redirect: redirect,
      initializers: initializers,
      annotations: annotations,
      docComment: doc,
      offset: offset,
      end: _en[e - 1],
      nameOffset: _st[nameOffsetTok],
    ));
    return e;
  }

  /// In a constructor initializer list, decides whether the `{` at [j]
  /// starts the constructor body (vs. a map/set literal or closure body).
  bool _isBodyBrace(int j) {
    final p = j - 1;
    final pk = _k[p];
    if (pk == TokenKind.closeParen) {
      final o = _mt[p];
      if (o <= 0) return true;
      final ok = _k[o - 1];
      if (ok == TokenKind.identifier) {
        return !_w(o - 1, 'async');
      }
      if (ok == TokenKind.closeParen ||
          ok == TokenKind.closeBracket ||
          TokenKind.gtCount(ok) > 0) {
        return true;
      }
      // `= (...) {`: a closure if the parentheses hold a parameter list,
      // otherwise a parenthesized expression followed by the body.
      return !_looksLikeParamList(o);
    }
    if (pk == TokenKind.identifier) {
      return !(_w(p, 'const') || _w(p, 'new') || _w(p, 'async'));
    }
    if (pk == TokenKind.operator && ts.isText(p, '!')) return true;
    return pk == TokenKind.string ||
        pk == TokenKind.number ||
        pk == TokenKind.closeBracket ||
        pk == TokenKind.closeBrace;
  }

  /// Whether the parenthesized tokens at [open] look like a formal
  /// parameter list (as opposed to an expression).
  bool _looksLikeParamList(int open) {
    final close = _mt[open];
    if (close < 0) return false;
    var j = open + 1;
    while (j < close) {
      final k = _k[j];
      switch (k) {
        case TokenKind.identifier:
        case TokenKind.comma:
        case TokenKind.dot:
        case TokenKind.question:
        case TokenKind.lt:
        case TokenKind.gt:
        case TokenKind.gtGt:
        case TokenKind.gtGtGt:
        case TokenKind.at:
          j++;
          continue;
        case TokenKind.openParen:
          final m = _mt[j];
          if (m < 0 || m >= close) return false;
          final a = _k[m + 1];
          if (a != TokenKind.identifier &&
              a != TokenKind.question &&
              a != TokenKind.comma &&
              m + 1 != close) {
            return false;
          }
          j = m + 1;
          continue;
        case TokenKind.openBracket:
        case TokenKind.openBrace:
          final m = _mt[j];
          if (m < 0 || m >= close) return false;
          j = m + 1;
          if (_k[j] == TokenKind.comma) j++;
          if (j != close) return false;
          continue;
      }
      return false;
    }
    return true;
  }

  // -------------------------------------------------------------------------
  // Parameters
  // -------------------------------------------------------------------------

  List<DartParameter> _parseParams(int open) {
    final close = _mt[open];
    final out = <DartParameter>[];
    if (close < 0) {
      _error('Unclosed parameter list', open);
      return out;
    }
    _parseParamGroup(open + 1, close, 0, out);
    return out;
  }

  /// [mode]: 0 = required positional, 1 = optional positional, 2 = named.
  void _parseParamGroup(int i, int end, int mode, List<DartParameter> out) {
    while (i < end) {
      final k = _k[i];
      if (k == TokenKind.comma) {
        i++;
        continue;
      }
      if (mode == 0 && k == TokenKind.openBracket) {
        final m = _mt[i];
        if (m < 0 || m > end) return;
        _parseParamGroup(i + 1, m, 1, out);
        i = m + 1;
        continue;
      }
      if (mode == 0 && k == TokenKind.openBrace) {
        final m = _mt[i];
        if (m < 0 || m > end) return;
        _parseParamGroup(i + 1, m, 2, out);
        i = m + 1;
        continue;
      }
      final e = _paramEnd(i, end);
      final p = _parseParam(i, e, mode);
      if (p != null) out.add(p);
      i = e > i ? e : i + 1;
    }
  }

  int _paramEnd(int i, int end) {
    var inDefault = false;
    while (i < end) {
      final k = _k[i];
      if (k == TokenKind.openParen ||
          k == TokenKind.openBracket ||
          k == TokenKind.openBrace) {
        final m = _mt[i];
        if (m < 0 || m >= end) return end;
        i = m + 1;
        continue;
      }
      if (k == TokenKind.comma) return i;
      if (k == TokenKind.lt) {
        final m = _matchTypeArgs(i, inDefault && _isOperandEnd(i - 1));
        if (m > 0) {
          i = m;
          continue;
        }
      } else if (!inDefault && (k == TokenKind.eq || k == TokenKind.colon)) {
        inDefault = true;
      }
      i++;
    }
    return end;
  }

  DartParameter? _parseParam(int s, int e, int mode) {
    final annotations = <DartAnnotation>[];
    var i = _parseMetadata(s, annotations);
    var isRequired = false, isCovariant = false, isFinal = false;
    while (i < e && _id(i)) {
      final next = _k[i + 1];
      final nameLike = next == TokenKind.comma ||
          next == TokenKind.eq ||
          next == TokenKind.colon ||
          i + 1 >= e;
      if (nameLike) break;
      if (_w(i, 'required')) {
        isRequired = true;
      } else if (_w(i, 'covariant')) {
        isCovariant = true;
      } else if (_w(i, 'final')) {
        isFinal = true;
      } else if (_w(i, 'var') || _w(i, 'const')) {
        // nothing
      } else {
        break;
      }
      i++;
    }
    // Declarator end: first '=' / ':' at depth 0.
    var d = i;
    while (d < e) {
      final k = _k[d];
      if (k == TokenKind.eq || k == TokenKind.colon) break;
      if (TokenKind.isOpenBracket(k)) {
        d = _jump(d);
        continue;
      }
      if (k == TokenKind.lt) {
        final m = _matchTypeArgs(d, false);
        if (m > 0) {
          d = m;
          continue;
        }
      }
      d++;
    }
    if (d > e) d = e;
    if (d <= i) {
      _error('Expected parameter name', s < e ? s : e);
      return null;
    }
    final defaultValue = d < e ? _txt(d + 1, e) : null;
    var last = d - 1;
    var nullableFn = false;
    if (_k[last] == TokenKind.question &&
        last - 1 >= i &&
        _k[last - 1] == TokenKind.closeParen) {
      nullableFn = true;
      last--;
    }
    int nameIdx;
    String? type;
    var isThis = false, isSuper = false;
    if (_k[last] == TokenKind.closeParen && _mt[last] > i) {
      final o = _mt[last];
      var n = o - 1;
      String? fnTypeParams;
      if (TokenKind.gtCount(_k[n]) > 0) {
        var depth = 0;
        var b = n;
        while (b > i) {
          depth += TokenKind.gtCount(_k[b]);
          if (_k[b] == TokenKind.lt) depth--;
          if (depth == 0) break;
          b--;
        }
        fnTypeParams = _typeTxt(b, o);
        n = b - 1;
      }
      if (!_id(n) || n < i || _w(n, 'Function')) {
        // A function type without a name (only valid in function types).
        _error('Expected parameter name', s);
        return null;
      }
      nameIdx = n;
      var typeEnd = n;
      if (n - 2 >= i && _k[n - 1] == TokenKind.dot) {
        if (_w(n - 2, 'this')) {
          isThis = true;
          typeEnd = n - 2;
        } else if (_w(n - 2, 'super')) {
          isSuper = true;
          typeEnd = n - 2;
        }
      }
      final ret = _typeTxt(i, typeEnd);
      type = '${ret.isEmpty ? '' : '$ret '}Function'
          '${fnTypeParams ?? ''}${_typeTxt(o, last + 1)}${nullableFn ? '?' : ''}';
    } else {
      if (nullableFn) last++;
      if (!_id(last)) {
        _error('Expected parameter name', last);
        return null;
      }
      nameIdx = last;
      var typeEnd = last;
      if (last - 2 >= i && _k[last - 1] == TokenKind.dot) {
        if (_w(last - 2, 'this')) {
          isThis = true;
          typeEnd = last - 2;
        } else if (_w(last - 2, 'super')) {
          isSuper = true;
          typeEnd = last - 2;
        }
      }
      type = typeEnd > i ? _typeTxt(i, typeEnd) : null;
    }
    return DartParameter(
      name: _lex(nameIdx),
      type: type,
      isNamed: mode == 2,
      isOptionalPositional: mode == 1,
      isRequired: mode == 0 || isRequired,
      isInitializingFormal: isThis,
      isSuperFormal: isSuper,
      isCovariant: isCovariant,
      isFinal: isFinal,
      defaultValue: defaultValue,
      annotations: annotations,
      offset: _st[s],
      end: _en[e - 1],
      nameOffset: _st[nameIdx],
    );
  }

  // -------------------------------------------------------------------------
  // Expressions
  // -------------------------------------------------------------------------

  /// Finds the end of an expression starting at [i]: the first `,`, `;` or
  /// unmatched closer at depth 0 (or `:` when [stopAtColon]).
  int _exprEnd(int i, int limit, bool stopAtColon) {
    final start = i;
    var q = 0;
    while (i < limit) {
      final k = _k[i];
      switch (k) {
        case TokenKind.openParen:
        case TokenKind.openBracket:
        case TokenKind.openBrace:
          final m = _mt[i];
          if (m < 0 || m >= limit) return limit;
          i = m + 1;
          continue;
        case TokenKind.closeParen:
        case TokenKind.closeBracket:
        case TokenKind.closeBrace:
        case TokenKind.semicolon:
        case TokenKind.comma:
        case TokenKind.eof:
          return i;
        case TokenKind.lt:
          if (i == start || !_isOperandEnd(i - 1)) {
            // `<K, V>{}` / `<T>[]` / `<T>(T x) => x`: type arguments.
            final m = _matchTypeArgs(i, false);
            if (m > 0) {
              i = m;
              continue;
            }
          } else if (_id(i - 1)) {
            final m = _matchTypeArgs(i, true);
            if (m > 0) {
              i = m;
              continue;
            }
          }
        case TokenKind.question:
          q++;
        case TokenKind.colon:
          if (stopAtColon) {
            if (q == 0) return i;
            q--;
          }
      }
      i++;
    }
    return limit;
  }

  /// Whether token [i] can end an operand (so a following `<` would be a
  /// relational operator or type arguments of a generic invocation).
  bool _isOperandEnd(int i) {
    switch (_k[i]) {
      case TokenKind.identifier:
        final w = _lex(i);
        return w != 'const' &&
            w != 'new' &&
            w != 'return' &&
            w != 'yield' &&
            w != 'await' &&
            w != 'in' &&
            w != 'is' &&
            w != 'as' &&
            w != 'else';
      case TokenKind.string:
      case TokenKind.number:
      case TokenKind.closeParen:
      case TokenKind.closeBracket:
      case TokenKind.closeBrace:
      case TokenKind.gt:
      case TokenKind.gtGt:
      case TokenKind.gtGtGt:
        return true;
    }
    return false;
  }

  /// Parses tokens [s, e) as a [ConstExpr], falling back to [RawExpr].
  ConstExpr _parseExpr(int s, int e) {
    if (s >= e) return RawExpr('', _st[s], _st[s]);
    final r = _parsePrimary(s, e);
    if (r != null && _pe == e) return r;
    return RawExpr(_txt(s, e), _st[s], _en[e - 1]);
  }

  /// Like [_parseExpr] but returns null instead of a [RawExpr].
  ConstExpr? _tryParseWhole(int s, int e) {
    final r = _parsePrimary(s, e);
    if (r != null && _pe == e) return r;
    return null;
  }

  ConstExpr? _parsePrimary(int i, int e) {
    final start = i;
    var isConst = false, isNew = false;
    if (_w(i, 'const')) {
      isConst = true;
      i++;
    } else if (_w(i, 'new')) {
      isNew = true;
      i++;
    }
    if (i >= e) return null;
    final k = _k[i];
    switch (k) {
      case TokenKind.string:
        if (isConst || isNew) return null;
        var j = i;
        while (j < e && _k[j] == TokenKind.string) {
          j++;
        }
        _pe = j;
        return _decodeStrings(i, j);
      case TokenKind.number:
        if (isConst || isNew) return null;
        _pe = i + 1;
        return _parseNumber(i, false, _st[i]);
      case TokenKind.minus:
        if (isConst || isNew) return null;
        if (i + 1 < e && _k[i + 1] == TokenKind.number) {
          _pe = i + 2;
          return _parseNumber(i + 1, true, _st[i]);
        }
        return null;
      case TokenKind.lt:
        if (isNew) return null;
        final m = _matchTypeArgs(i, false);
        if (m < 0 || m >= e) return null;
        if (_k[m] == TokenKind.openBracket || _k[m] == TokenKind.openBrace) {
          return _parseCollection(m, e, isConst, _txt(i, m), _st[start]);
        }
        return null;
      case TokenKind.openBracket:
      case TokenKind.openBrace:
        if (isNew) return null;
        return _parseCollection(i, e, isConst, null, _st[start]);
      case TokenKind.openParen:
        if (isConst || isNew) return null;
        final m = _mt[i];
        if (m < 0 || m + 1 != e) return null;
        final inner = _exprEnd(i + 1, m, false);
        if (inner != m || inner == i + 1) return null;
        final r = _parsePrimary(i + 1, m);
        if (r == null || _pe != m) return null;
        _pe = m + 1;
        return r;
      case TokenKind.identifier:
        return _parseIdentifierExpr(i, e, start, isConst, isNew);
    }
    return null;
  }

  ConstExpr? _parseIdentifierExpr(
      int i, int e, int start, bool isConst, bool isNew) {
    if (_w(i, 'this') || _w(i, 'super')) return null;
    if (!isConst && !isNew) {
      switch (_lex(i)) {
        case 'true':
          _pe = i + 1;
          return BoolLiteral(true, _st[i], _en[i]);
        case 'false':
          _pe = i + 1;
          return BoolLiteral(false, _st[i], _en[i]);
        case 'null':
          _pe = i + 1;
          return NullLiteral(_st[i], _en[i]);
      }
    }
    final nameToks = <int>[i];
    var j = i + 1;
    while (j + 1 < e && _k[j] == TokenKind.dot && _id(j + 1)) {
      nameToks.add(j + 1);
      j += 2;
    }
    String? typeArgs;
    if (j < e && _k[j] == TokenKind.lt) {
      final m = _matchTypeArgs(j, true);
      if (m > 0 && m <= e) {
        typeArgs = _txt(j, m);
        j = m;
        if (j + 1 < e && _k[j] == TokenKind.dot && _id(j + 1)) {
          nameToks.add(j + 1);
          j += 2;
        }
      }
    }
    final names = [for (final t in nameToks) _lex(t)];
    var idx = 0;
    String? prefix;
    if (names.length >= 2 && _looksLikePrefix(names[0], names[1])) {
      prefix = names[0];
      idx = 1;
    }
    if (j < e && _k[j] == TokenKind.openParen) {
      final rest = names.length - idx;
      final args = _parseArguments(j);
      _pe = _jump(j);
      return Instantiation(
        rest > 2 ? names.sublist(idx, names.length - 1).join('.') : names[idx],
        prefix,
        rest >= 2 ? names.last : null,
        typeArgs,
        args,
        _st[start],
        _en[_pe - 1],
        isConst: isConst,
        isNew: isNew,
      );
    }
    if (isConst || isNew) return null;
    ConstExpr node = Identifier(names[idx], prefix, _st[i], _en[nameToks[idx]]);
    for (var n = idx + 1; n < names.length; n++) {
      node = PropertyAccess(node, names[n], _st[i], _en[nameToks[n]]);
    }
    if (typeArgs != null) {
      node = FunctionReference(node, typeArgs, _st[i], _en[j - 1]);
    }
    _pe = j;
    return node;
  }

  ConstExpr _parseNumber(int t, bool negative, int offset) {
    var text = _lex(t);
    if (text.contains('_')) text = text.replaceAll('_', '');
    final isHex = text.length > 1 && (text.codeUnitAt(1) | 0x20) == 0x78;
    if (!isHex &&
        (text.contains('.') || text.contains('e') || text.contains('E'))) {
      final v = double.tryParse(text);
      if (v != null) return DoubleLiteral(negative ? -v : v, offset, _en[t]);
    } else {
      final v = int.tryParse(text);
      if (v != null) return IntLiteral(negative ? -v : v, offset, _en[t]);
    }
    return RawExpr(src.substring(offset, _en[t]), offset, _en[t]);
  }

  ConstExpr _parseCollection(
      int open, int e, bool isConst, String? typeArgs, int offset) {
    final close = _mt[open];
    if (close < 0 || close >= e) {
      _pe = e;
      return RawExpr(src.substring(offset, _en[e - 1]), offset, _en[e - 1]);
    }
    final end = _en[close];
    final isList = _k[open] == TokenKind.openBracket;
    final elements = <ConstExpr>[];
    final entries = <MapEntryExpr>[];
    var i = open + 1;
    while (i < close) {
      if (_k[i] == TokenKind.comma) {
        i++;
        continue;
      }
      if (_k[i] == TokenKind.ellipsis || _k[i] == TokenKind.ellipsisQuestion) {
        final x = _exprEnd(i + 1, close, false);
        elements.add(SpreadElement(_parseExpr(i + 1, x),
            _k[i] == TokenKind.ellipsisQuestion, _st[i], _en[x - 1]));
        i = x;
        continue;
      }
      if (_w(i, 'if') || _w(i, 'for') || _w(i, 'await')) {
        final x = _exprEnd(i, close, false);
        elements.add(RawExpr(_txt(i, x), _st[i], _en[x - 1]));
        i = x;
        continue;
      }
      final x = _exprEnd(i, close, !isList);
      if (!isList && _k[x] == TokenKind.colon) {
        final key = _parseExpr(i, x);
        final y = _exprEnd(x + 1, close, false);
        entries.add(MapEntryExpr(key, _parseExpr(x + 1, y)));
        i = y;
      } else {
        if (x == i) {
          i++;
          continue;
        }
        elements.add(_parseExpr(i, x));
        i = x;
      }
    }
    // Element parsing clobbers _pe; set it last.
    _pe = close + 1;
    if (isList) {
      return ListLiteral(elements, typeArgs, offset, end, isConst: isConst);
    }
    var typeArgCount = 0;
    if (typeArgs != null) {
      typeArgCount = 1;
      var depth = 0;
      for (var c = 0; c < typeArgs.length; c++) {
        final ch = typeArgs.codeUnitAt(c);
        if (ch == 0x3C || ch == 0x28) depth++;
        if (ch == 0x3E || ch == 0x29) depth--;
        if (ch == 0x2C && depth == 1) typeArgCount++;
      }
    }
    final isMap = entries.isNotEmpty ||
        typeArgCount == 2 ||
        (typeArgCount == 0 && elements.isEmpty);
    if (isMap) {
      return MapLiteral(entries, typeArgs, offset, end,
          isConst: isConst, otherElements: elements);
    }
    return SetLiteral(elements, typeArgs, offset, end, isConst: isConst);
  }

  DartArguments _parseArguments(int open) {
    var close = _mt[open];
    if (close < 0) close = _eof;
    final positional = <ConstExpr>[];
    final named = <String, ConstExpr>{};
    var i = open + 1;
    while (i < close) {
      if (_k[i] == TokenKind.comma) {
        i++;
        continue;
      }
      if (_id(i) && _k[i + 1] == TokenKind.colon) {
        final e = _exprEnd(i + 2, close, false);
        named[_lex(i)] = _parseExpr(i + 2, e);
        i = e > i + 2 ? e : i + 2;
        continue;
      }
      final e = _exprEnd(i, close, false);
      if (e == i) {
        i++;
        continue;
      }
      positional.add(_parseExpr(i, e));
      i = e;
    }
    return DartArguments(positional, named, _st[open], _en[close]);
  }

  // -------------------------------------------------------------------------
  // String literals
  // -------------------------------------------------------------------------

  /// Decodes the adjacent string tokens [from, to) into one literal.
  StringLiteral _decodeStrings(int from, int to) {
    if (from >= to) return StringLiteral('', _st[from], _st[from]);
    final offset = _st[from];
    final end = _en[to - 1];
    final buf = StringBuffer();
    List<StringPart>? parts;
    var lit = StringBuffer();
    var litStart = -1;
    var allRaw = true;
    var multi = false;
    var interpolated = false;
    for (var t = from; t < to; t++) {
      final s = _st[t];
      final e = _en[t];
      final raw = src.codeUnitAt(s) == 0x72;
      final p = raw ? s + 1 : s;
      final q = src.codeUnitAt(p);
      final triple = e - p >= 3 &&
          src.codeUnitAt(p + 1) == q &&
          src.codeUnitAt(p + 2) == q;
      final ql = triple ? 3 : 1;
      var cs = p + ql;
      var ce = e - ql;
      // Unterminated literal: no closing quotes.
      if (ce < cs || !_endsWithQuotes(e, q, ql, cs)) ce = e;
      if (triple) {
        multi = true;
        var x = cs;
        while (x < ce) {
          final c = src.codeUnitAt(x);
          if (c == 0x20 || c == 0x09) {
            x++;
          } else {
            break;
          }
        }
        if (x < ce && src.codeUnitAt(x) == 0x0D) {
          x++;
          if (x < ce && src.codeUnitAt(x) == 0x0A) x++;
          cs = x;
        } else if (x < ce && src.codeUnitAt(x) == 0x0A) {
          cs = x + 1;
        }
      }
      if (!raw) allRaw = false;
      if (litStart < 0) litStart = cs;
      if (raw) {
        final v = src.substring(cs, ce);
        buf.write(v);
        lit.write(v);
        continue;
      }
      var x = cs;
      var runStart = x;
      while (x < ce) {
        final c = src.codeUnitAt(x);
        if (c == 0x5C /* \ */) {
          if (runStart < x) {
            final v = src.substring(runStart, x);
            buf.write(v);
            lit.write(v);
          }
          x = _decodeEscape(x, ce, buf, lit);
          runStart = x;
        } else if (c == 0x24 /* $ */ && x + 1 < ce) {
          final n = src.codeUnitAt(x + 1);
          int exprEnd;
          final int innerStart;
          int innerEnd;
          if (n == 0x7B) {
            exprEnd = skipBraceExpression(src, x + 2, null);
            innerStart = x + 2;
            innerEnd = exprEnd - 1;
            if (exprEnd > ce || src.codeUnitAt(exprEnd - 1) != 0x7D) {
              // Unterminated interpolation (broken input).
              exprEnd = exprEnd > ce ? ce : exprEnd;
              innerEnd = exprEnd;
            }
            if (innerEnd < innerStart) innerEnd = innerStart;
          } else if (_isIdentStartNoDollar(n)) {
            var y = x + 2;
            while (y < ce && _isIdentPartNoDollar(src.codeUnitAt(y))) {
              y++;
            }
            exprEnd = y;
            innerStart = x + 1;
            innerEnd = y;
          } else {
            x++;
            continue;
          }
          if (runStart < x) {
            final v = src.substring(runStart, x);
            buf.write(v);
            lit.write(v);
          }
          interpolated = true;
          parts ??= [];
          if (lit.isNotEmpty) {
            parts.add(StringPart(lit.toString(), false, litStart, x));
            lit = StringBuffer();
          }
          parts.add(StringPart(
              src.substring(innerStart, innerEnd), true, innerStart, innerEnd));
          buf.write(src.substring(x, exprEnd));
          x = exprEnd;
          runStart = x;
          litStart = x;
        } else {
          x++;
        }
      }
      if (runStart < ce) {
        final v = src.substring(runStart, ce);
        buf.write(v);
        lit.write(v);
      }
    }
    if (interpolated) {
      if (lit.isNotEmpty) {
        parts!.add(StringPart(lit.toString(), false, litStart, end));
      }
      return StringLiteral(buf.toString(), offset, end,
          isInterpolated: true,
          parts: parts!,
          isRaw: false,
          isMultiline: multi,
          source: src.substring(offset, end));
    }
    return StringLiteral(buf.toString(), offset, end,
        isRaw: allRaw, isMultiline: multi);
  }

  bool _endsWithQuotes(int e, int q, int ql, int cs) {
    if (e - ql < cs) return false;
    for (var k = 1; k <= ql; k++) {
      if (src.codeUnitAt(e - k) != q) return false;
    }
    return true;
  }

  static bool _isIdentStartNoDollar(int c) =>
      (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c == 0x5F;

  static bool _isIdentPartNoDollar(int c) =>
      _isIdentStartNoDollar(c) || (c >= 0x30 && c <= 0x39);

  /// Decodes the escape at [x] (a backslash); returns the index after it.
  int _decodeEscape(int x, int ce, StringBuffer buf, StringBuffer lit) {
    if (x + 1 >= ce) {
      buf.writeCharCode(0x5C);
      lit.writeCharCode(0x5C);
      return ce;
    }
    final c = src.codeUnitAt(x + 1);
    int? code;
    var next = x + 2;
    switch (c) {
      case 0x6E: // n
        code = 0x0A;
      case 0x72: // r
        code = 0x0D;
      case 0x74: // t
        code = 0x09;
      case 0x62: // b
        code = 0x08;
      case 0x66: // f
        code = 0x0C;
      case 0x76: // v
        code = 0x0B;
      case 0x78: // x
        if (x + 4 <= ce) {
          code = int.tryParse(src.substring(x + 2, x + 4), radix: 16);
          if (code != null) next = x + 4;
        }
        code ??= 0x78;
      case 0x75: // u
        if (x + 2 < ce && src.codeUnitAt(x + 2) == 0x7B) {
          final close = src.indexOf('}', x + 3);
          if (close > 0 && close < ce) {
            code = int.tryParse(src.substring(x + 3, close), radix: 16);
            if (code != null) next = close + 1;
          }
        } else if (x + 6 <= ce) {
          code = int.tryParse(src.substring(x + 2, x + 6), radix: 16);
          if (code != null) next = x + 6;
        }
        code ??= 0x75;
      case 0x0D: // backslash-newline
        code = 0x0D;
        if (x + 2 < ce && src.codeUnitAt(x + 2) == 0x0A) {
          buf.writeCharCode(0x0D);
          lit.writeCharCode(0x0D);
          code = 0x0A;
          next = x + 3;
        }
      default:
        code = c;
    }
    if (code > 0x10FFFF || code < 0) code = 0xFFFD;
    buf.writeCharCode(code);
    lit.writeCharCode(code);
    return next;
  }
}
