// Ports of the source file rules of ngtsc's `validation/src/rules`:
// `InitializerApiUsageRule` (NG8110) and
// `ForbiddenRequiredInitializersInvocationRule` (NG8118).
//
// Angular checks the calls with the TypeScript AST. Here they are found in
// the tokens of the source: a call is reported only when nothing in the file
// can give the name another meaning, so a local function or variable with the
// name of an initializer API silences the check for that name.
import '../dart_scanner/lexer.dart';
import '../dart_scanner/model.dart';

/// Functions which can only initialize a member of a component or directive.
const initializerApis = {
  'input', 'model', 'output', 'outputFromStream', //
  'viewChild', 'viewChildren', 'contentChild', 'contentChildren',
};

final RegExp _apiCall =
    RegExp(r'(?<![.\w$])(?:input|model|output|outputFromStream|viewChild|viewChildren|contentChild|contentChildren)'
        r'(?:\.\w+)?\s*[<(]');

/// A problem of the source range [start, end).
typedef InitializerProblem = ({int start, int end, String message});

/// The calls of the initializer APIs in [source] that do not initialize a
/// field of a class [isDirective] accepts. [isApi] tells whether a name
/// refers to the framework's function in the library.
List<InitializerProblem> checkInitializerUsage(String source, List<DartClassInfo> classes,
    {required bool Function(String name) isApi, required bool Function(DartClassInfo) isDirective}) {
  // The fields initialized by a call, by the offset of their name: the
  // common case is that they are all the calls of the file.
  final fields = <({int start, int end, bool valid})>[];
  for (final c in classes) {
    bool? valid;
    for (final f in c.fields) {
      final callee = f.initializerCallee;
      if (callee == null || !initializerApis.contains(callee.split('.').first)) continue;
      fields.add((start: f.nameOffset, end: f.end, valid: valid ??= isDirective(c)));
    }
  }
  final calls = _apiCall.allMatches(source).length;
  if (calls == 0 || (calls == fields.length && fields.every((f) => f.valid))) return const [];

  final tokens = tokenize(source);
  final problems = <InitializerProblem>[];
  final shadowed = <String>{};
  final found = <({String name, InitializerProblem problem})>[];
  for (var i = 0; i < tokens.eofIndex; i++) {
    if (tokens.kinds[i] != TokenKind.identifier) continue;
    final name = tokens.lexeme(i);
    if (!initializerApis.contains(name)) continue;
    if (i > 0 && const {TokenKind.dot, TokenKind.questionDot, TokenKind.dotDot}.contains(tokens.kinds[i - 1])) continue;
    final call = _callAt(tokens, i);
    if (call == null) {
      // `input: 1` and `{input}` patterns name no function.
      if (tokens.kinds[i + 1] != TokenKind.colon) shadowed.add(name);
      continue;
    }
    if (_isDeclaration(tokens, i, call.close)) {
      shadowed.add(name);
      continue;
    }
    final start = tokens.starts[i];
    final end = tokens.ends[call.close];
    final field = fields.where((f) => f.start < start && end <= f.end).firstOrNull;
    // The call is the whole initializer: `name = input(...)`.
    final initializes = field != null && i > 1 && tokens.kinds[i - 1] == TokenKind.eq && tokens.starts[i - 2] == field.start;
    if (initializes && field.valid) continue;
    found.add((
      name: name,
      problem: (
        start: start,
        end: end,
        message: initializes
            ? 'Unsupported call to the ${call.callee} function. This function can only be used as the initializer of a '
                'property on a @Component or @Directive class.'
            : 'Unsupported call to the ${call.callee} function. This function can only be called in the initializer of '
                'a class member.',
      )
    ));
  }
  final api = <String, bool>{};
  for (final f in found) {
    if (shadowed.contains(f.name) || !(api[f.name] ??= isApi(f.name))) continue;
    problems.add(f.problem);
  }
  return problems;
}

/// The reads of required inputs, models and queries of [c] in its
/// constructors, which run before the values are set. [isApi] is that of
/// [checkInitializerUsage].
///
/// Dart does not let the other field initializers read the fields (a `late`
/// one runs when it is first read).
List<InitializerProblem> checkRequiredInitializerReads(String source, DartClassInfo c,
    {required bool Function(String name) isApi}) {
  final required = <String, String>{};
  for (final f in c.fields) {
    final callee = f.initializerCallee;
    if (callee == null || f.isStatic) continue;
    final parts = callee.split('.');
    if (parts.length != 2 || !parts[1].startsWith('required') || !initializerApis.contains(parts[0])) continue;
    required[f.name] = parts[0];
  }
  if (required.isEmpty) return const [];
  final problems = <InitializerProblem>[];
  for (final constructor in c.constructors) {
    if (constructor.isFactory || constructor.isExternal || constructor.redirect != null) continue;
    final text = source.substring(constructor.offset, constructor.end);
    if (!text.endsWith('}')) continue;
    final tokens = tokenize(text);
    final close = tokens.eofIndex - 1;
    final body = close < 0 || tokens.kinds[close] != TokenKind.closeBrace ? -1 : tokens.matches[close];
    if (body < 0) continue;
    final parameters = {for (final p in constructor.parameters) p.name};
    for (final p in _reads(tokens, body + 1, close, required, parameters)) {
      if (!isApi(required[p.name]!)) continue;
      problems.add((
        start: constructor.offset + p.start,
        end: constructor.offset + p.end,
        message: '`${p.name}` is a required `${required[p.name]}` and does not have a value in this context.',
      ));
    }
  }
  return problems;
}

/// The calls `name()` and `this.name()` of the [required] members in the
/// tokens [from, to), outside function expressions.
List<({String name, int start, int end})> _reads(
    TokenStream tokens, int from, int to, Map<String, String> required, Set<String?> parameters) {
  final found = <({String name, int start, int end})>[];
  final shadowed = {...parameters};
  var i = from;
  while (i < to) {
    final kind = tokens.kinds[i];
    if (kind == TokenKind.openParen) {
      final end = _closureEnd(tokens, i, to);
      if (end != null) {
        i = end;
        continue;
      }
    }
    if (kind == TokenKind.identifier) {
      final name = tokens.lexeme(i);
      if (required.containsKey(name)) {
        final previous = tokens.kinds[i - 1];
        final viaThis = previous == TokenKind.dot && tokens.isWord(i - 2, 'this');
        final called = tokens.kinds[i + 1] == TokenKind.openParen && tokens.matches[i + 1] == i + 2;
        if (viaThis || previous != TokenKind.dot && previous != TokenKind.dotDot && previous != TokenKind.questionDot) {
          if (called) {
            found.add((name: viaThis ? 'this.$name' : name, start: tokens.starts[viaThis ? i - 2 : i], end: tokens.ends[i]));
          } else if (!viaThis && (previous == TokenKind.identifier || previous == TokenKind.gt) && !_isKeyword(tokens, i - 1)) {
            // `final a = ...`, `int a`: a local variable.
            shadowed.add(name);
          }
        }
      }
    }
    i++;
  }
  return [
    for (final f in found)
      if (f.name.startsWith('this.'))
        (name: f.name.substring(5), start: f.start, end: f.end)
      else if (!shadowed.contains(f.name))
        f,
  ];
}

bool _isKeyword(TokenStream tokens, int i) =>
    const {'return', 'await', 'throw', 'in', 'case', 'is', 'as', 'else', 'do', 'yield', 'when'}.contains(tokens.lexeme(i));

/// The index after the function expression whose parameters start at [open],
/// or null when the parentheses are not its parameters.
int? _closureEnd(TokenStream tokens, int open, int to) {
  final close = tokens.matches[open];
  if (close < 0) return null;
  if (open > 0 &&
      tokens.kinds[open - 1] == TokenKind.identifier &&
      const {'if', 'for', 'while', 'switch', 'catch'}.contains(tokens.lexeme(open - 1))) {
    return null;
  }
  var i = close + 1;
  if (i < to && (tokens.isWord(i, 'async') || tokens.isWord(i, 'sync'))) {
    i++;
    if (tokens.kinds[i] == TokenKind.star) i++;
  }
  if (i >= to) return null;
  if (tokens.kinds[i] == TokenKind.openBrace) {
    final end = tokens.matches[i];
    return end < 0 ? null : end + 1;
  }
  if (tokens.kinds[i] != TokenKind.arrow) return null;
  for (i++; i < to; i++) {
    final kind = tokens.kinds[i];
    if (kind == TokenKind.comma || kind == TokenKind.semicolon || TokenKind.isCloseBracket(kind)) return i;
    if (TokenKind.isOpenBracket(kind)) {
      if (tokens.matches[i] < 0) return to;
      i = tokens.matches[i];
    }
  }
  return to;
}

/// The call of the function at [i]: `f(`, `f<T>(`, `f.required(`,
/// `f.required<T>(`. [close] is its closing parenthesis.
({String callee, int close})? _callAt(TokenStream tokens, int i) {
  var callee = tokens.lexeme(i);
  var j = i + 1;
  if (tokens.kinds[j] == TokenKind.dot && tokens.kinds[j + 1] == TokenKind.identifier) {
    callee = '$callee.${tokens.lexeme(j + 1)}';
    j += 2;
  }
  if (tokens.kinds[j] == TokenKind.lt) {
    var depth = 0;
    for (; j < tokens.eofIndex; j++) {
      final kind = tokens.kinds[j];
      if (kind == TokenKind.lt) {
        depth++;
      } else if (TokenKind.gtCount(kind) > 0) {
        depth -= TokenKind.gtCount(kind);
        if (depth <= 0) break;
      } else if (TokenKind.isOpenBracket(kind)) {
        if (tokens.matches[j] < 0) return null;
        j = tokens.matches[j];
      } else if (kind == TokenKind.semicolon || TokenKind.isCloseBracket(kind)) {
        return null;
      }
    }
    j++;
  }
  if (j >= tokens.eofIndex || tokens.kinds[j] != TokenKind.openParen || tokens.matches[j] < 0) return null;
  return (callee: callee, close: tokens.matches[j]);
}

/// Whether the name at [i], followed by parentheses closed at [close],
/// declares a function: `void input() {`, `input(x) =>`, `get input`.
bool _isDeclaration(TokenStream tokens, int i, int close) {
  if (i > 0) {
    final previous = tokens.kinds[i - 1];
    if (previous == TokenKind.identifier && !_isKeyword(tokens, i - 1)) return true;
    if (previous == TokenKind.question || TokenKind.gtCount(previous) > 0 && previous != TokenKind.gtEq) return true;
  }
  final next = tokens.kinds[close + 1];
  return next == TokenKind.openBrace ||
      next == TokenKind.arrow ||
      tokens.isWord(close + 1, 'async') ||
      tokens.isWord(close + 1, 'sync');
}
