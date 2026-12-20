// Port of less.js `lib/less/parser/parser.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../deprecation.dart';
import '../functions/function_registry.dart';
import '../import_manager.dart';
import '../js.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/assignment.dart';
import '../tree/atrule.dart';
import '../tree/attribute.dart';
import '../tree/call.dart';
import '../tree/color.dart';
import '../tree/combinator.dart';
import '../tree/comment.dart';
import '../tree/condition.dart';
import '../tree/container.dart';
import '../tree/declaration.dart';
import '../tree/detached_ruleset.dart';
import '../tree/dimension.dart';
import '../tree/element.dart';
import '../tree/expression.dart';
import '../tree/extend.dart';
import '../tree/import.dart';
import '../tree/interpolated_variable.dart';
import '../tree/javascript.dart';
import '../tree/keyword.dart';
import '../tree/media.dart';
import '../tree/mixin_call.dart';
import '../tree/mixin_definition.dart';
import '../tree/namespace_value.dart';
import '../tree/negative.dart';
import '../tree/node.dart';
import '../tree/operation.dart';
import '../tree/paren.dart';
import '../tree/property.dart';
import '../tree/query_in_parens.dart';
import '../tree/quoted.dart';
import '../tree/ruleset.dart';
import '../tree/selector.dart';
import '../tree/unicode_descriptor.dart';
import '../tree/unit.dart';
import '../tree/url.dart';
import '../tree/value.dart';
import '../tree/variable.dart';
import '../tree/variable_call.dart';
import '../utils.dart';
import '../visitors/import_visitor.dart';
import 'parser_input.dart';

/// less.js - parser
///
/// A relatively straight-forward predictive parser. There is no
/// tokenization/lexing stage, the input is parsed in one sweep.
///
/// Most of the work is done by the rules below: each takes its token from the
/// input and returns its node, or returns null. Those that take several tokens
/// go back with `save` and `restore`. The regular expressions of upstream are
/// in the comments of the scanners that stand for them.
class Parser {
  Parser(this._context, ImportManager this._imports, this._fileInfo) : _currentIndex = 0;

  /// For the parts of a tree that are parsed (again) when it is evaluated:
  /// [index] is the offset of the text in its file. As upstream, the errors
  /// have no file there.
  Parser.node(this._fileInfo, int index)
      : _context = const ParseContext(),
        _imports = null,
        _currentIndex = index;

  final ParseContext _context;
  final ImportManager? _imports;
  final FileInfo _fileInfo;
  final int _currentIndex;

  late ParserInput _input;

  Never _error(String message, {String type = 'Syntax', int? index}) =>
      throw LessError(index: index ?? _input.i, filename: _fileInfo.filename, type: type, message: message);

  // Warnings.

  final DeprecationHandler _deprecationHandler = DeprecationHandler();

  /// The deprecations and offsets already warned about, so a source position
  /// that gets re-parsed via parser backtracking only warns once.
  final Set<(String, int)> _warnedDeprecations = {};

  late final bool _hasWarnings = _context.logger != null && !_context.quiet;

  void _warn(String message, int index) {
    if (!_hasWarnings) return;
    _log(message, index, 'WARNING');
  }

  void _deprecated(String id, String message, int index) {
    if (!_hasWarnings || _context.quietDeprecations) return;
    if (!_warnedDeprecations.add((id, index)) || !_deprecationHandler.shouldWarn(id)) return;
    _log(message, index, 'DEPRECATED WARNING');
  }

  void _log(String message, int index, String type) {
    final error = LessError(index: index, filename: _fileInfo.filename, type: type, message: message);
    _context.logger!.warn(LessError.wrap(error, _imports?.contents).toString());
  }

  void _warnBareAtRuleVariable(int index) => _deprecated('variable-in-at-rule-prelude',
      'A bare @variable in an at-rule prelude is deprecated. Use @{variable} interpolation instead.', index);

  static bool _isBareVariableReference(Node? e) =>
      e != null &&
      (e.type == NodeType.variable || e.type == NodeType.variableCall || e.type == NodeType.namespaceValue);

  /// For the names that begin with a number or that are only a dash.
  void _warnVariableName(String name, int index) {
    if (!_hasWarnings) return;
    var start = 0;
    while (start < 2 && start < name.length && name.codeUnitAt(start) == 0x40) {
      start++;
    }
    if (start < name.length && isDigit(name.codeUnitAt(start))) {
      _deprecated(
          'numeric-variable-name',
          'Variable names beginning with a number are deprecated and will be removed in Less 5.x. '
              'Rename the variable to start with a valid identifier character.',
          index);
    }
    if (name.length == start + 1 && name.endsWith('-')) {
      _deprecated(
          'dash-only-variable-name',
          'The dash-only variable names @- and @{-} are deprecated and will be removed in Less 5.x. '
              'Rename the variable to use a valid identifier.',
          index);
    }
  }

  void _warnDashOnlyMixinName(Object? name, int index) {
    if (name != '.-' && name != '#-') return;
    _deprecated(
        'dash-only-mixin-name',
        'The dash-only mixin names .-() and #-() are deprecated and will be removed in Less 5.x. '
            'Rename the mixin to use a valid CSS identifier.',
        index);
  }

  void _warnDynamicCharset(Node value, int index) {
    if (value is Variable || (value is Quoted && (value.containsVariables || value.containsProperties))) {
      _deprecated(
          'dynamic-charset',
          'Dynamic @charset interpolation is deprecated and will be removed in Less 5.x. '
              'Use a static quoted encoding declaration instead.',
          index);
    }
  }

  // Helpers.

  void _expectChar(int c) {
    if (!_input.char(c)) _error("expected '${String.fromCharCode(c)}' got '${_input.currentChar}'");
  }

  DebugInfo _debugInfo(int index) =>
      (lineNumber: getLocation(index, _input.text).line! + 1, fileName: _fileInfo.filename);

  /// The end of a run of `[\w-]` from [start].
  int _nameEnd(int start) {
    while (isNameChar(_input.at(start))) {
      start++;
    }
    return start;
  }

  int _digitsEnd(int start) {
    while (isDigit(_input.at(start))) {
      start++;
    }
    return start;
  }

  int _spacesEnd(int start) {
    while (isSpace(_input.at(start))) {
      start++;
    }
    return start;
  }

  /// The end of the escape at [start], or -1:
  /// `\\(?:[A-Fa-f0-9]{1,6} ?|[^A-Fa-f0-9])`
  int _escapeEnd(int start) {
    final input = _input;
    if (input.at(start) != 0x5C || input.at(start + 1) == -1) return -1;
    var end = start + 1;
    while (end < start + 7 && isHexDigit(input.at(end))) {
      end++;
    }
    if (end == start + 1) return end + 1;
    return input.at(end) == 0x20 ? end + 1 : end;
  }

  /// The end of an identifier with escapes from [start]:
  /// `(?:[\w-]|\\(?:[A-Fa-f0-9]{1,6} ?|[^A-Fa-f0-9]))*`
  int _escapedNameEnd(int start, {bool allowNonAscii = false}) {
    final input = _input;
    while (true) {
      final c = input.at(start);
      if (isNameChar(c) || (allowNonAscii && c > 0x9F)) {
        start++;
      } else if (c == 0x5C) {
        final end = _escapeEnd(start);
        if (end == -1) return start;
        start = end;
      } else {
        return start;
      }
    }
  }

  /// `@@?[\w-]+` at [start], or -1.
  int _variableEnd(int start) {
    final input = _input;
    if (input.at(start) != 0x40) return -1;
    final name = input.at(start + 1) == 0x40 ? start + 2 : start + 1;
    final end = _nameEnd(name);
    return end == name ? -1 : end;
  }

  // The entry points.

  /// Parses the text of a file, and loads the files it imports unless the
  /// context is that of one of them.
  Ruleset parse(
    String text, {
    Map<String, String>? globalVars,
    Map<String, String>? modifyVars,
    String? banner,
  }) {
    final imports = _imports!;
    final filename = _fileInfo.filename!;

    final globals = globalVars == null ? '' : '${serializeVars(globalVars)}\n';
    final preText = '${banner ?? ''}$globals';
    if (preText.isNotEmpty) {
      imports.contentsIgnoredChars[filename] = (imports.contentsIgnoredChars[filename] ?? 0) + preText.length;
    }

    if (text.contains('\r')) text = text.replaceAll(_newLines, '\n');
    // Remove potential UTF Byte Order Mark
    if (text.startsWith(_byteOrderMark)) text = text.substring(1);
    if (modifyVars != null) text = '$text\n${serializeVars(modifyVars)}';
    if (preText.isNotEmpty) text = preText + text;
    imports.contents[filename] = text;

    // Start with the primary rule.
    // The whole syntax tree is held under a Ruleset node,
    // with the `root` property set to true, so no `{}` are
    // output.
    final Ruleset root;
    try {
      _input = ParserInput(text);
      root = Ruleset(null, _primary())
        ..root = true
        ..firstRoot = true
        ..functionRegistry = globalFunctionRegistry.inherit();
    } on LessError catch (e) {
      throw LessError.wrap(e, imports.contents, filename);
    }

    // If `i` is smaller than the `input.length - 1`,
    // it means the parser wasn't able to parse the whole
    // string, so we've got a parsing error.
    final end = _input.end();
    if (!end.isFinished) {
      final message = end.possibleErrorMessage ??
          switch (end.furthestChar) {
            '}' => "Unrecognised input. Possibly missing opening '{'",
            ')' => "Unrecognised input. Possibly missing opening '('",
            _ when end.furthestReachedEnd => 'Unrecognised input. Possibly missing something',
            _ => 'Unrecognised input',
          };
      throw LessError.wrap(
          LessError(type: 'Parse', message: message, index: end.furthest, filename: filename), imports.contents);
    }

    if (_context.processImports) {
      LessError? error;
      try {
        ImportVisitor(imports).run(root);
      } on LessError catch (e) {
        error = e;
      }
      error ??= imports.error;
      if (error != null) throw error.hasLocation ? error : LessError.wrap(error, imports.contents, filename);
    }
    return root;
  }

  static final RegExp _newLines = RegExp(r'\r\n?');
  static final String _byteOrderMark = String.fromCharCode(0xFEFF);

  /// The declarations of the variables [vars].
  static String serializeVars(Map<String, String> vars) {
    final out = StringBuffer();
    vars.forEach((name, value) {
      out.write('${name.startsWith('@') ? '' : '@'}$name: $value${value.endsWith(';') ? '' : ';'}');
    });
    return out.toString();
  }

  /// Parses [text] with [rule] (upstream's `parseNode`); null when it does not
  /// take the whole text.
  T? _parseNode<T>(String text, T Function() rule) {
    try {
      _input = ParserInput(text);
      final result = rule();
      return _input.end().isFinished ? result : null;
    } on LessError catch (e) {
      throw LessError(index: e.index == null ? null : e.index! + _currentIndex, message: e.message);
    }
  }

  List<Selector>? parseSelectors(String text) => _parseNode<List<Selector>?>(text, _selectors);

  ({Node? value, String? important})? parseValue(String text) =>
      _parseNode(text, () => (value: _value(), important: _important()));

  // Here in, the parsing rules/functions
  //
  // The basic structure of the syntax tree generated is as follows:
  //
  //   Ruleset ->  Declaration -> Value -> Expression -> Entity
  //
  // Here's some Less code:
  //
  //    .class {
  //      color: #fff;
  //      border: 1px solid #000;
  //      width: @w + 4px;
  //      > .child {...}
  //    }
  //
  // And here's what the parse tree might look like:
  //
  //     Ruleset (Selector '.class', [
  //         Declaration ("color",  Value ([Expression [Color #fff]]))
  //         Declaration ("border", Value ([Expression [Dimension 1px][Keyword "solid"][Color #000]]))
  //         Declaration ("width",  Value ([Expression [Operation " + " [Variable "@w"][Dimension 4px]]]))
  //         Ruleset (Selector [Element '>', '.child'], [...])
  //     ])

  /// The `primary` rule is the *entry* and *exit* point of the parser.
  /// The rules here can appear at any level of the parse tree.
  ///
  /// The recursive nature of the grammar is an interplay between the `block`
  /// rule, which represents `{ ... }`, the `ruleset` rule, and this `primary` rule,
  /// as represented by this simplified grammar:
  ///
  ///     primary  →  (ruleset | declaration)+
  ///     ruleset  →  selector+ block
  ///     block    →  '{' primary '}'
  ///
  /// Only at one point is the primary rule not called from the
  /// block rule: at the root level.
  List<Node> _primary() {
    final input = _input;
    final root = <Node>[];
    while (true) {
      while (true) {
        final comment = _comment();
        if (comment == null) break;
        root.add(comment);
      }
      // always process comments before deciding if finished
      if (input.finished || input.peekChar(0x7D)) break;

      final extend = _extend(isRule: true);
      if (extend != null) {
        root.addAll(extend);
        continue;
      }

      final node = _mixinDefinition() ??
          _declaration() ??
          _mixinCall(inValue: false, getLookup: false) ??
          _ruleset() ??
          _variableCall() ??
          _call() ??
          _atrule();
      if (node != null) {
        root.add(node);
      } else {
        var foundSemiColon = false;
        while (input.char(0x3B)) {
          foundSemiColon = true;
        }
        if (!foundSemiColon) break;
      }
    }
    return root;
  }

  /// comments are collected by the main parsing mechanism and then assigned to nodes
  /// where the current structure allows it
  Comment? _comment() {
    final store = _input.commentStore;
    if (store.isEmpty) return null;
    final comment = store.removeAt(0);
    return Comment(comment.text,
        isLineComment: comment.isLineComment, index: comment.index + _currentIndex, fileInfo: _fileInfo);
  }

  //
  // Entities are tokens which can be found inside an Expression
  //

  Node? _mixinLookup() => _mixinCall(inValue: true, getLookup: true);

  /// A string, which supports escaping " and '
  ///
  ///     "milky way" 'he\'s the one!'
  Quoted? _quoted({bool forceEscaped = false}) {
    final input = _input;
    final index = input.i;
    var isEscaped = false;

    input.save();
    if (input.char(0x7E)) {
      isEscaped = true;
    } else if (forceEscaped) {
      input.restore();
      return null;
    }

    final text = input.quoted();
    if (text == null) {
      input.restore();
      return null;
    }
    input.forget();
    return Quoted(text[0], text.substring(1, text.length - 1),
        escaped: isEscaped, index: index + _currentIndex, fileInfo: _fileInfo);
  }

  /// A catch-all word, such as:
  ///
  ///     black border-collapse
  ///
  /// `\[?(?:[\w-]|\\(?:[A-Fa-f0-9]{1,6} ?|[^A-Fa-f0-9]))+\]?`
  Node? _keyword() {
    final input = _input;
    if (input.char(0x25)) return Keyword('%');
    final start = input.at(input.i) == 0x5B ? input.i + 1 : input.i;
    var end = _escapedNameEnd(start);
    if (end == start) return null;
    if (input.at(end) == 0x5D) end++;
    final keyword = input.take(end);
    return Color.fromKeyword(keyword) ?? Keyword(keyword);
  }

  /// `([\w-]+|%|~|progid:[\w.]+)\(`: the end of the name, or -1.
  int _functionNameEnd() {
    final input = _input;
    final start = input.i;
    final c = input.at(start);
    if (c == 0x25 || c == 0x7E) return input.at(start + 1) == 0x28 ? start + 1 : -1;
    var end = _nameEnd(start);
    if (end == start) return -1;
    if (input.at(end) == 0x28) return end;
    if (input.at(end) != 0x3A || !input.peek('progid:')) return -1;
    final name = end = start + 7;
    while (isWordChar(input.at(end)) || input.at(end) == 0x2E) {
      end++;
    }
    return end > name && input.at(end) == 0x28 ? end : -1;
  }

  /// A function call
  ///
  ///     rgb(255, 0, 255)
  ///
  /// The arguments are parsed with the `arguments` parser.
  Node? _call() {
    final input = _input;
    final index = input.i;

    final nameEnd = _functionNameEnd();
    if (nameEnd == -1) return null;
    final name = input.text.substring(index, nameEnd);
    final lowerCaseName = name.toLowerCase();
    if (lowerCaseName == 'url') return null;

    input.save();
    input.advance(nameEnd + 1 - index);

    // Parsing rules for functions with non-standard args, e.g.:
    //
    //     boolean(not(2 > 1))
    List<Node>? args;
    switch (lowerCaseName) {
      case 'alpha':
        final alpha = _ieAlpha();
        if (alpha != null) {
          input.forget();
          return alpha;
        }
      case 'boolean' || 'if':
        args = [_condition(false, true) ?? _error('expected condition')];
    }

    args = _arguments(args);

    if (!input.char(0x29)) {
      input.restore("Could not parse call arguments or missing ')'");
      return null;
    }
    input.forget();
    return Call(name, args, index + _currentIndex, _fileInfo);
  }

  Node? _declarationCall() {
    final input = _input;
    final index = input.i;

    var nameEnd = index;
    while (isWordChar(input.at(nameEnd))) {
      nameEnd++;
    }
    if (nameEnd == index || input.at(nameEnd) != 0x28) return null;
    input.save();
    final name = input.text.substring(index, nameEnd);
    input.advance(nameEnd + 1 - index);

    // CSS at-rule keywords should never be parsed as declaration calls
    if (const {'and', 'or', 'not', 'only', 'layer'}.contains(name.toLowerCase())) {
      input.restore();
      return null;
    }

    final rule = _ruleProperty();
    final value = rule == null ? null : _value();
    List<Node>? args;
    if (value != null) {
      args = [Declaration(rule!, value, index: input.i + _currentIndex, fileInfo: _fileInfo, inline: true)];
    }

    if (!input.char(0x29)) {
      input.restore("Could not parse call arguments or missing ')'");
      return null;
    }
    input.forget();
    return Call(name, args, index + _currentIndex, _fileInfo);
  }

  List<Node> _arguments(List<Node>? previous) {
    final input = _input;
    var argsComma = previous ?? <Node>[];
    final argsSemiColon = <Node>[];
    var isSemiColonSeparated = false;

    input.save();
    while (true) {
      if (previous != null) {
        previous = null;
      } else {
        var value = _detachedRuleset() ?? _assignment() ?? _expression();
        if (value == null) break;
        if (value is Expression && value.nodes.length == 1) value = value.nodes[0];
        argsComma.add(value);
      }

      if (input.char(0x2C)) continue;

      if (input.char(0x3B) || isSemiColonSeparated) {
        isSemiColonSeparated = true;
        argsSemiColon.add(Value(argsComma));
        argsComma = [];
      }
    }
    input.forget();
    return isSemiColonSeparated ? argsSemiColon : argsComma;
  }

  Node? _literal() => _dimension() ?? _color() ?? _quoted() ?? _unicodeDescriptor();

  /// Assignments are argument entities for calls.
  /// They are present in ie filter properties as shown below.
  ///
  ///     filter: progid:DXImageTransform.Microsoft.Alpha( *opacity=50* )
  Assignment? _assignment() {
    final input = _input;
    input.save();
    // \w+(?=\s?=)
    var end = input.i;
    while (isWordChar(input.at(end))) {
      end++;
    }
    if (end == input.i || !(input.at(end) == 0x3D || (isSpace(input.at(end)) && input.at(end + 1) == 0x3D))) {
      input.restore();
      return null;
    }
    final key = input.take(end);
    if (!input.char(0x3D)) {
      input.restore();
      return null;
    }
    final value = _entity();
    if (value == null) {
      input.restore();
      return null;
    }
    input.forget();
    return Assignment(key, value);
  }

  /// Parse url() tokens
  ///
  /// We use a specific rule for urls, because they don't really behave like
  /// standard function calls. The difference is that the argument doesn't have
  /// to be enclosed within a string, so it can't be parsed as an Expression.
  Url? _url() {
    final input = _input;
    final index = input.i;

    input.autoCommentAbsorb = false;
    if (!input.str('url(')) {
      input.autoCommentAbsorb = true;
      return null;
    }

    var value = _quoted() ?? _variable() ?? _property();
    if (value == null) {
      // (?:(?:\\[()'"])|[^()'"])+
      bool isDelimiter(int c) => c == 0x28 || c == 0x29 || c == 0x27 || c == 0x22;
      var end = input.i;
      while (end < input.text.length) {
        final c = input.at(end);
        if (c == 0x5C && isDelimiter(input.at(end + 1))) {
          end += 2;
        } else if (isDelimiter(c)) {
          break;
        } else {
          end++;
        }
      }
      final text = end > input.i ? input.take(end) : '';
      // An unquoted url() body is otherwise raw text wrapped in an
      // Anonymous node, which never substitutes anything. Hand text containing
      // interpolation to an escaped Quoted so both spellings resolve identically.
      //
      // The empty quote string matters: `Url.eval` escapes a rewritten
      // rootpath only for unquoted values, so a real quote character here
      // would suppress that and emit `url(a(b)/x.png)` unescaped. Escaped
      // means no quote is written to the output either way.
      value = hasInterpolation(text)
          ? Quoted('', text, index: index + _currentIndex, fileInfo: _fileInfo)
          : Anonymous(text, index: index);
    }

    input.autoCommentAbsorb = true;
    _expectChar(0x29);
    return Url(value, index: index + _currentIndex, fileInfo: _fileInfo);
  }

  /// A Variable entity, such as `@fink`, in
  ///
  ///     width: @fink + 2px
  ///
  /// We use a different parser for variable definitions,
  /// see [_variableDefinition].
  Node? _variable() {
    final input = _input;
    final index = input.i;

    input.save();
    final end = _variableEnd(index);
    if (end == -1) {
      input.restore();
      return null;
    }
    final name = input.take(end);
    _warnVariableName(name, index);
    if ((input.peekChar(0x28) || input.peekChar(0x5B)) && !isSpace(input.at(input.i - 1))) {
      // this may be a VariableCall lookup
      final result = _variableCall(name);
      if (result != null) {
        input.forget();
        return result;
      }
    }
    input.forget();
    return Variable(name, index + _currentIndex, _fileInfo);
  }

  /// A variable entity using the protective {} e.g. @{var}, optionally
  /// followed by a lookup chain e.g. @{map[key]} or @{map[@a][b]}.
  ///
  /// The chain is consumed by [_ruleLookups] rather than matched
  /// here, so the interpolated form shares one grammar with the bare
  /// `@map[key]` form instead of re-implementing it.
  Node? _variableCurly() {
    final input = _input;
    final index = input.i;
    if (!input.peekChar(0x40)) return null;

    input.save();
    final end = input.at(index + 1) == 0x7B ? _nameEnd(index + 2) : index + 2;
    if (end == index + 2) {
      input.restore();
      return null;
    }
    final name = input.text.substring(index + 2, end);
    input.advance(end - index);
    final lookups = _ruleLookups();
    if (!input.char(0x7D)) {
      input.restore();
      return null;
    }
    input.forget();

    _warnVariableName(name, index);
    if (lookups == null) return Variable('@$name', index + _currentIndex, _fileInfo);
    final call = VariableCall('@$name', index + _currentIndex, _fileInfo);
    return NamespaceValue(call, lookups, index + _currentIndex, _fileInfo);
  }

  /// A Property accessor, such as `$color`, in
  ///
  ///     background-color: $color
  Property? _property() {
    final input = _input;
    final index = input.i;
    if (!input.peekChar(0x24)) return null;
    final end = _nameEnd(index + 1);
    if (end == index + 1) return null;
    return Property(input.take(end), index + _currentIndex, _fileInfo);
  }

  /// A Hexadecimal color
  ///
  ///     #4F3C2F
  ///
  /// `rgb` and `hsl` colors are parsed through the [_call] parser.
  ///
  /// `#([A-Fa-f0-9]{8}|[A-Fa-f0-9]{6}|[A-Fa-f0-9]{3,4})([\w.#[])?`
  Color? _color() {
    final input = _input;
    input.save();
    if (input.peekChar(0x23)) {
      final start = input.i + 1;
      var count = 0;
      while (count < 8 && isHexDigit(input.at(start + count))) {
        count++;
      }
      if (count >= 3) {
        if (count < 8) count = count >= 6 ? 6 : (count > 4 ? 4 : count);
        final next = input.at(start + count);
        if (!isWordChar(next) && next != 0x2E && next != 0x23 && next != 0x5B) {
          final text = input.take(start + count);
          input.forget();
          return Color.hex(text.substring(1), text);
        }
        input.advance(count + 2);
      }
    }
    input.restore();
    return null;
  }

  /// `[_A-Za-z-][_A-Za-z0-9-]+`
  Color? _colorKeyword() {
    final input = _input;
    final start = input.i;
    if (!isNameChar(input.at(start)) || isDigit(input.at(start))) return null;
    final end = _nameEnd(start + 1);
    if (end == start + 1) return null;

    input.save();
    final autoCommentAbsorb = input.autoCommentAbsorb;
    input.autoCommentAbsorb = false;
    final keyword = input.take(end);
    input.autoCommentAbsorb = autoCommentAbsorb;
    input.restore();
    final color = Color.fromKeyword(keyword);
    if (color != null) input.str(keyword);
    return color;
  }

  /// A Dimension, that is, a number and a unit
  ///
  ///     0.5em 95%
  ///
  /// `([+-]?\d*\.?\d+)(%|[a-z_]+)?`, ignoring the case.
  Dimension? _dimension() {
    final input = _input;
    if (input.peekNotNumeric()) return null;
    final start = input.i;
    final sign = input.at(start);
    final digits = sign == 0x2B || sign == 0x2D ? start + 1 : start;
    var end = _digitsEnd(digits);
    final isInteger = !(input.at(end) == 0x2E && isDigit(input.at(end + 1)));
    if (!isInteger) {
      end = _digitsEnd(end + 1);
    } else if (end == digits) {
      return null;
    }

    final double value;
    if (isInteger && end - digits <= 15) {
      var number = 0;
      for (var i = digits; i < end; i++) {
        number = number * 10 + input.at(i) - 0x30;
      }
      value = sign == 0x2D ? -number.toDouble() : number.toDouble();
    } else {
      value = double.parse(input.text.substring(start, end));
    }

    var unitEnd = end;
    if (input.at(end) == 0x25) {
      unitEnd++;
    } else {
      while (isLetter(input.at(unitEnd)) || input.at(unitEnd) == 0x5F) {
        unitEnd++;
      }
    }
    final unit = unitEnd == end ? Unit() : Unit([input.text.substring(end, unitEnd)]);
    input.advance(unitEnd - start);
    return Dimension(value, unit);
  }

  static final RegExp _unicodeRange = RegExp(r'U\+[0-9a-fA-F?]+(-[0-9a-fA-F?]+)?');

  /// A unicode descriptor, as is used in unicode-range
  ///
  /// U+0??  or U+00A1-00A9
  UnicodeDescriptor? _unicodeDescriptor() {
    final input = _input;
    if (!input.peekChar(0x55)) return null;
    final match = input.re(_unicodeRange);
    return match == null ? null : UnicodeDescriptor(match[0]!);
  }

  /// JavaScript code to be evaluated
  ///
  ///     `window.location.href`
  JavaScript? _javascript() {
    final input = _input;
    final index = input.i;

    input.save();
    final escape = input.char(0x7E);
    if (!input.char(0x60)) {
      input.restore();
      return null;
    }
    final end = input.i <= input.text.length ? input.text.indexOf('`', input.i) : -1;
    if (end != -1) {
      _deprecated(
          'js-eval',
          'Inline JavaScript evaluation (backtick expressions) is deprecated and will be removed in Less 5.x. '
              'Use Less functions or custom plugins instead.',
          index);
      final code = input.text.substring(input.i, end);
      input.advance(end + 1 - input.i);
      input.forget();
      return JavaScript(code, escaped: escape, index: index + _currentIndex, fileInfo: _fileInfo);
    }
    input.restore('invalid javascript definition');
    return null;
  }

  /// The variable part of a variable definition. Used in the `declaration` parser
  ///
  ///     @fink:
  ///
  /// `(@[\w-]+)\s*:`
  String? _variableDefinition() {
    final input = _input;
    final start = input.i;
    if (!input.peekChar(0x40)) return null;
    final end = _nameEnd(start + 1);
    if (end == start + 1) return null;
    final colon = _spacesEnd(end);
    if (input.at(colon) != 0x3A) return null;
    final name = input.text.substring(start, end);
    final length = colon + 1 - start;
    input.advance(length);
    _warnVariableName(name, input.i - length);
    return name;
  }

  /// Call a variable value to retrieve a detached ruleset
  /// or a value from a detached ruleset's rules.
  ///
  ///     @fink();
  ///     @fink;
  ///     color: @fink[@color];
  Node? _variableCall([String? parsedName]) {
    final input = _input;
    final index = input.i;
    final inValue = parsedName != null;
    var name = parsedName;
    var isCall = false;

    input.save();
    if (name == null && input.peekChar(0x40)) {
      // (@[\w-]+)(\(\s*\))?
      var end = _nameEnd(index + 1);
      if (end > index + 1) {
        name = input.text.substring(index, end);
        if (input.at(end) == 0x28) {
          final close = _spacesEnd(end + 1);
          if (input.at(close) == 0x29) {
            isCall = close == end + 1;
            end = close + 1;
          }
        }
        input.advance(end - index);
      }
    }
    if (name == null) {
      input.restore();
      return null;
    }

    final lookups = _ruleLookups();
    if (lookups == null && !isCall) {
      if (inValue) input.str('()');
      input.restore("Missing '[...]' lookup in variable call");
      return null;
    }
    if (!inValue) _warnVariableName(name, index);

    final call = VariableCall(name, index, _fileInfo);
    final isStatement = !inValue && _end();
    input.forget();
    return isStatement ? call : NamespaceValue(call, lookups ?? const [], index, _fileInfo);
  }

  static final RegExp _extendAll = RegExp(r'(!?all)(?=\s*(\)|,))');

  /// extend syntax - used to extend selectors, and ([isRule]) in a rule to
  /// extend all the parent selectors
  List<Extend>? _extend({bool isRule = false}) {
    final input = _input;
    final index = input.i;
    if (!input.str(isRule ? '&:extend(' : ':extend(')) return null;

    final extendList = <Extend>[];
    do {
      String? option;
      final elements = <Node>[];
      while (true) {
        option = input.re(_extendAll)?[1];
        if (option != null) break;
        final e = _element();
        if (e == null) break;
        if (elements.isNotEmpty && e.combinator.text.isNotEmpty) {
          _warn('Targeting complex selectors can have unexpected behavior, and this behavior may change in the future.',
              index);
        }
        elements.add(e);
      }
      if (elements.isEmpty) _error('Missing target selector for :extend().');
      extendList.add(Extend(Selector(elements), option, index: index + _currentIndex, fileInfo: _fileInfo));
    } while (input.char(0x2C));

    if (!input.char(0x29)) _error('unexpected token');
    if (isRule && !input.char(0x3B)) _error('unexpected token');
    return extendList;
  }

  //
  // Mixins
  //

  /// A Mixin call, with an optional argument list
  ///
  ///     #mixins > .square(#fff);
  ///     #mixins.square(#fff);
  ///     .rounded(4px, black);
  ///     .button;
  ///
  /// We can lookup / return a value using the lookup syntax:
  ///
  ///     color: #mixin.square(#fff)[@color];
  ///
  /// The loop of the elements is there because mixins can be
  /// namespaced, but we only support the child and descendant
  /// selector for now.
  Node? _mixinCall({required bool inValue, bool? getLookup}) {
    final input = _input;
    final index = input.i;
    if (!input.peekChar(0x2E) && !input.peekChar(0x23)) return null;

    input.save(); // stop us absorbing part of an invalid selector
    final elements = _mixinElements();
    if (elements != null) {
      List<MixinArg>? args;
      List<String>? lookups;
      var important = false;
      var hasParens = false;
      final parensIndex = input.i;
      final parensWhitespace = input.isWhitespace(-1);
      if (input.char(0x28)) {
        args = _mixinArgs(isCall: true).args;
        _expectChar(0x29);
        hasParens = true;
        if (parensWhitespace) {
          _deprecated('mixin-call-whitespace',
              'Whitespace between a mixin name and parentheses for a mixin call is deprecated', parensIndex);
        }
      }
      if (getLookup != false) lookups = _ruleLookups();
      // Without them it isn't a valid in-value mixin call
      if (lookups == null && (getLookup == true || (inValue && !hasParens))) {
        input.restore();
        return null;
      }
      if (!inValue && _important() != null) important = true;

      if (inValue || _end()) {
        input.forget();
        final mixin = MixinCall(elements, args,
            index: index + _currentIndex, fileInfo: _fileInfo, important: lookups == null && important);
        for (final element in elements) {
          _warnDashOnlyMixinName(element.value, element.ownIndex! - _currentIndex);
        }
        if (lookups != null) return NamespaceValue(mixin, lookups);
        if (!hasParens) {
          _deprecated('mixin-call-no-parens', 'Calling a mixin without parentheses is deprecated', parensIndex);
        }
        return mixin;
      }
    }
    input.restore();
    return null;
  }

  /// `[#.](?:[\w-]|\\(?:[A-Fa-f0-9]{1,6} ?|[^A-Fa-f0-9]))+` at the current
  /// offset: its end, or -1.
  int _mixinNameEnd() {
    final input = _input;
    if (!input.peekChar(0x2E) && !input.peekChar(0x23)) return -1;
    final end = _escapedNameEnd(input.i + 1);
    return end == input.i + 1 ? -1 : end;
  }

  List<Element>? _mixinElements() {
    final input = _input;
    List<Element>? elements;
    String? combinator;
    while (true) {
      final index = input.i;
      final end = _mixinNameEnd();
      if (end == -1) return elements;
      final name = input.take(end);
      (elements ??= []).add(Element(Combinator(combinator), name, index: index + _currentIndex, fileInfo: _fileInfo));
      combinator = input.char(0x3E) ? '>' : null;
    }
  }

  ({List<MixinArg> args, bool variadic}) _mixinArgs({required bool isCall}) {
    final input = _input;
    var variadic = false;
    var expressions = <Node>[];
    final argsSemiColon = <MixinArg>[];
    final argsComma = <MixinArg>[];
    var isSemiColonSeparated = false;
    var expressionContainsNamed = false;
    String? name;
    var expand = false;
    var hasSeparator = true;

    input.save();
    while (true) {
      Node? arg;
      if (isCall) {
        arg = _detachedRuleset() ?? _expression();
      } else {
        input.commentStore.clear();
        if (input.str('...')) {
          variadic = true;
          if (input.char(0x3B)) isSemiColonSeparated = true;
          (isSemiColonSeparated ? argsSemiColon : argsComma).add(MixinArg(variadic: true));
          break;
        }
        arg = _variable() ?? _property() ?? _literal() ?? _keyword() ?? _mixinCall(inValue: true);
      }
      if (arg == null || !hasSeparator) break;

      String? ownName;
      if (arg is Expression) arg.throwAwayComments();
      Node? value = arg;

      Node? single;
      if (!isCall) {
        single = arg;
      } else if (arg is Expression && arg.nodes.length == 1) {
        single = arg.nodes[0];
      }

      if (single is Variable || single is Property) {
        final ownVariable = single is Variable ? single.name : (single as Property).name;
        if (input.char(0x3A)) {
          if (expressions.isNotEmpty) {
            if (isSemiColonSeparated) _error('Cannot mix ; and , as delimiter types');
            expressionContainsNamed = true;
          }
          value = _detachedRuleset() ?? _expression();
          if (value == null) {
            if (isCall) _error('could not understand value for named argument');
            input.restore();
            return (args: const [], variadic: variadic);
          }
          ownName = name = ownVariable;
        } else if (input.str('...')) {
          if (!isCall) {
            variadic = true;
            if (input.char(0x3B)) isSemiColonSeparated = true;
            (isSemiColonSeparated ? argsSemiColon : argsComma).add(MixinArg(name: ownVariable, variadic: true));
            break;
          }
          expand = true;
        } else if (!isCall) {
          ownName = name = ownVariable;
          value = null;
        }
      }

      if (value != null) expressions.add(value);
      argsComma.add(MixinArg(name: ownName, value: value, expand: expand));

      if (input.char(0x2C)) {
        hasSeparator = true;
        continue;
      }
      hasSeparator = input.char(0x3B);

      if (hasSeparator || isSemiColonSeparated) {
        if (expressionContainsNamed) _error('Cannot mix ; and , as delimiter types');
        isSemiColonSeparated = true;
        if (expressions.length > 1) value = Value(expressions);
        argsSemiColon.add(MixinArg(name: name, value: value, expand: expand));
        name = null;
        expressions = [];
        expressionContainsNamed = false;
      }
    }

    input.forget();
    return (args: isSemiColonSeparated ? argsSemiColon : argsComma, variadic: variadic);
  }

  /// Whether the block or the text here is closed before another one is opened:
  /// `[^{]*\}`
  bool _closesBeforeBlock() {
    final text = _input.text;
    for (var i = _input.i; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x7B) return false;
      if (c == 0x7D) return true;
    }
    return false;
  }

  /// A Mixin definition, with a list of parameters
  ///
  ///     .rounded (@radius: 2px, @color) {
  ///        ...
  ///     }
  ///
  /// Until we have a finer grained state-machine, we have to
  /// do a look-ahead, to make sure we don't have a mixin call.
  /// See the `declaration` function for more information.
  ///
  /// We start by matching `.rounded (`, and then proceed on to
  /// the argument list, which has optional default values.
  /// We store the parameters in `params`, with a `value` key,
  /// if there is a value, such as in the case of `@radius`.
  ///
  /// Once we've got our params list, and a closing `)`, we parse
  /// the `{...}` block.
  MixinDefinition? _mixinDefinition() {
    final input = _input;
    final index = input.i;
    final nameEnd = _mixinNameEnd();
    if (nameEnd == -1) return null;
    final parens = _spacesEnd(nameEnd);
    if (input.at(parens) != 0x28 || _closesBeforeBlock()) return null;

    input.save();
    final name = input.text.substring(index, nameEnd);
    input.advance(parens + 1 - index);

    final (args: params, :variadic) = _mixinArgs(isCall: false);

    // .mixincall("@{a}");
    // looks a bit like a mixin definition..
    // also
    // .mixincall(@a: {rule: set;});
    // so we have to be nice and restore
    if (!input.char(0x29)) {
      input.restore("Missing closing ')'");
      return null;
    }

    input.commentStore.clear();

    Node? condition;
    if (input.str('when')) {
      // Guard
      condition = _conditions() ?? _error('expected condition');
    }

    final rules = _block();
    if (rules == null) {
      input.restore();
      return null;
    }
    input.forget();
    _warnDashOnlyMixinName(name, index);
    return MixinDefinition(name, params, rules, condition, variadic: variadic);
  }

  List<String>? _ruleLookups() {
    if (!_input.peekChar(0x5B)) return null;
    final lookups = <String>[];
    while (true) {
      _input.save();
      final rule = _lookupValue();
      if (rule == null) {
        _input.restore();
        break;
      }
      lookups.add(rule);
      _input.forget();
    }
    return lookups.isEmpty ? null : lookups;
  }

  /// `(?:[@$]{0,2})[_a-zA-Z0-9-]*`, in brackets.
  String? _lookupValue() {
    final input = _input;
    input.save();
    if (!input.char(0x5B)) {
      input.restore();
      return null;
    }
    var end = input.i;
    while (end < input.i + 2 && (input.at(end) == 0x40 || input.at(end) == 0x24)) {
      end++;
    }
    end = _nameEnd(end);
    final name = end > input.i ? input.take(end) : '';
    if (!input.char(0x5D)) {
      input.restore();
      return null;
    }
    input.forget();
    return name;
  }

  /// Entities are the smallest recognized token,
  /// and can be found inside a rule's value.
  Node? _entity() =>
      _comment() ??
      _literal() ??
      _variable() ??
      _url() ??
      _property() ??
      _call() ??
      _keyword() ??
      _mixinCall(inValue: true) ??
      _javascript();

  /// A Declaration terminator. Note that we use `peekChar` to check for '}',
  /// because the `block` rule will be expecting it, but we still need to make sure
  /// it's there, if ';' was omitted.
  bool _end() => _input.char(0x3B) || _input.peekChar(0x7D);

  static final RegExp _opacity = RegExp('opacity=', caseSensitive: false);

  /// IE's alpha function
  ///
  ///     alpha(opacity=88)
  Quoted? _ieAlpha() {
    final input = _input;
    if (input.re(_opacity) == null) return null;
    final end = _digitsEnd(input.i);
    final String value;
    if (end > input.i) {
      value = input.take(end);
    } else {
      final variable = _variable() ?? _error('Could not parse alpha');
      value = variable is Variable ? '@{${variable.name.substring(1)}}' : jsUndefined('slice');
    }
    _expectChar(0x29);
    return Quoted('', 'alpha(opacity=$value)');
  }

  /// `(?:\d+\.\d+|\d+)%`
  int _percentageEnd() {
    final input = _input;
    var end = _digitsEnd(input.i);
    if (end == input.i) return -1;
    if (input.at(end) == 0x2E && isDigit(input.at(end + 1))) end = _digitsEnd(end + 1);
    return input.at(end) == 0x25 ? end + 1 : -1;
  }

  /// `(?:[.#]?|:*)(?:[\w-]|[^\x00-\x9f]|\\(?:[A-Fa-f0-9]{1,6} ?|[^A-Fa-f0-9]))+`
  int _simpleSelectorEnd() {
    final input = _input;
    var start = input.i;
    final c = input.at(start);
    if (c == 0x2E || c == 0x23) {
      start++;
    } else {
      while (input.at(start) == 0x3A) {
        start++;
      }
    }
    final end = _escapedNameEnd(start, allowNonAscii: true);
    return end == start ? -1 : end;
  }

  /// `\([^&()@]+\)`
  int _plainParensEnd() {
    final input = _input;
    if (!input.peekChar(0x28)) return -1;
    var end = input.i + 1;
    while (true) {
      final c = input.at(end);
      if (c == 0x29) return end == input.i + 1 ? -1 : end + 1;
      if (c == -1 || c == 0x26 || c == 0x28 || c == 0x40) return -1;
      end++;
    }
  }

  /// The string or the node of the next element.
  Object? _elementValue() {
    final input = _input;
    var end = _percentageEnd();
    if (end == -1) end = _simpleSelectorEnd();
    if (end != -1) return input.take(end);
    if (input.char(0x2A)) return '*';
    if (input.char(0x26)) return '&';
    final attribute = _attribute();
    if (attribute != null) return attribute;
    end = _plainParensEnd();
    if (end != -1) return input.take(end);
    final c = input.at(input.i);
    if ((c == 0x2E || c == 0x23 || c == 0x3A) && input.at(input.i + 1) == 0x40) return input.take(input.i + 1);
    return _variableCurly();
  }

  /// A Selector Element
  ///
  ///     div
  ///     + h1
  ///     #socks
  ///     input[type="text"]
  ///
  /// Elements are the building blocks for Selectors,
  /// they are made out of a `Combinator` (see combinator rule),
  /// and an element name, such as a tag a class, or `*`.
  Element? _element() {
    final input = _input;
    final index = input.i;
    final combinator = _combinator();
    var e = _elementValue();

    if (e == null) {
      input.save();
      if (!input.char(0x28)) {
        input.forget();
        return null;
      }
      Node? selector = _selector(isLess: false);
      if (selector == null) {
        input.restore("Missing closing ')'");
        return null;
      }
      final selectors = <Node>[];
      while (input.char(0x2C)) {
        selectors
          ..add(selector!)
          ..add(Anonymous(','));
        selector = _selector(isLess: false) ?? HoleNode();
      }
      selectors.add(selector!);
      if (!input.char(0x29)) {
        input.restore("Missing closing ')'");
        return null;
      }
      e = Paren(selectors.length > 1 ? Selector(selectors) : selector);
      input.forget();
    }
    return Element(combinator, e, isVariable: e is Variable, index: index + _currentIndex, fileInfo: _fileInfo);
  }

  /// Combinators combine elements together, in a Selector.
  ///
  /// Because our parser isn't white-space sensitive, special care
  /// has to be taken, when parsing the descendant combinator, ` `,
  /// as it's an empty space. We have to check the previous character
  /// in the input, to see if it's a ` ` character. More info on how
  /// we deal with this in *combinator.dart*.
  Combinator _combinator() {
    final input = _input;
    final c = input.at(input.i);

    if (c == 0x2F) {
      // \/[a-z]+\/
      var end = input.i + 1;
      while (isLetter(input.at(end))) {
        end++;
      }
      if (end > input.i + 1 && input.at(end) == 0x2F) return Combinator(input.take(end + 1));
    }

    if (c == 0x3E || c == 0x2B || c == 0x7E || c == 0x7C || c == 0x5E) {
      var text = String.fromCharCode(c);
      input.i++;
      if (c == 0x5E && input.peekChar(0x5E)) {
        text = '^^';
        input.i++;
      }
      while (input.isWhitespace()) {
        input.i++;
      }
      return Combinator(text);
    }
    return Combinator(input.isWhitespace(-1) ? ' ' : null);
  }

  /// A CSS Selector
  /// with less extensions e.g. the ability to extend and guard
  ///
  ///     .class > div + h1
  ///     li a:hover
  ///
  /// Selectors are made out of one or more Elements, see above.
  Selector? _selector({bool isLess = true}) {
    final input = _input;
    final index = input.i;
    List<Node>? elements;
    List<Extend>? allExtends;
    Node? condition;
    var isGuard = false;
    var c = -1;

    while (true) {
      final extendList = isLess ? _extend() : null;
      Element? e;
      if (extendList == null) {
        isGuard = isLess && input.str('when');
        if (!isGuard) {
          e = _element();
          if (e == null) break;
        }
      }

      if (isGuard) {
        condition = _conditions() ?? _error('expected condition');
      } else if (condition != null) {
        _error('CSS guard can only be used at the end of selector');
      } else if (extendList != null) {
        allExtends = [...?allExtends, ...extendList];
      } else {
        if (allExtends != null) _error('Extend can only be used at the end of selector');
        c = input.at(input.i);
        (elements ??= []).add(e!);
      }
      if (c == 0x7B || c == 0x7D || c == 0x3B || c == 0x2C || c == 0x29) break;
    }

    if (elements != null) {
      return Selector(elements,
          extendList: allExtends, condition: condition, index: index + _currentIndex, fileInfo: _fileInfo);
    }
    if (allExtends != null) _error('Extend must be used to extend a selector, it cannot be used on its own');
    return null;
  }

  List<Selector>? _selectors() {
    final input = _input;
    List<Selector>? selectors;
    while (true) {
      final selector = _selector();
      if (selector == null) break;
      (selectors ??= []).add(selector);
      input.commentStore.clear();
      if (selector.condition != null && selectors.length > 1) {
        _error('Guards are only currently allowed on a single selector.');
      }
      if (!input.char(0x2C)) break;
      if (selector.condition != null) _error('Guards are only currently allowed on a single selector.');
      input.commentStore.clear();
    }
    return selectors;
  }

  static final RegExp _attributeKey = RegExp(r'(?:[_A-Za-z0-9\-*]*\|)?(?:[_A-Za-z0-9-]|\\.)+');
  static final RegExp _attributeOperator = RegExp(r'[|~*$^]?=');
  static final RegExp _caseSensitivity = RegExp('[iIsS]');

  Attribute? _attribute() {
    final input = _input;
    if (!input.char(0x5B)) return null;

    final key = _variableCurly() ?? input.re(_attributeKey)?[0] ?? _error('unexpected token');
    final op = input.re(_attributeOperator)?[0];
    Object? value;
    String? cif;
    if (op != null) {
      value = _quoted();
      if (value == null) {
        final digits = _digitsEnd(input.i);
        final end = digits > input.i && input.at(digits) == 0x25 ? digits + 1 : _nameEnd(input.i);
        value = end > input.i ? input.take(end) : _variableCurly();
      }
      if (value != null) cif = input.re(_caseSensitivity)?[0];
    }
    _expectChar(0x5D);
    return Attribute(key, op, value, cif);
  }

  /// The `block` rule is used by `ruleset` and `mixin.definition`.
  /// It's a wrapper around the `primary` rule, with added `{}`.
  List<Node>? _block() {
    if (!_input.char(0x7B)) return null;
    final content = _primary();
    return _input.char(0x7D) ? content : null;
  }

  Ruleset? _blockRuleset() {
    final block = _block();
    return block == null ? null : Ruleset(null, block);
  }

  Node? _detachedRuleset() {
    final input = _input;
    input.save();
    ({List<MixinArg> args, bool variadic})? params;
    if ((input.peekChar(0x2E) || input.peekChar(0x23)) && input.at(input.i + 1) == 0x28) {
      input.advance(2);
      params = _mixinArgs(isCall: false);
      if (!input.char(0x29)) {
        input.restore();
        return null;
      }
    }
    final ruleset = _blockRuleset();
    if (ruleset == null) {
      input.restore();
      return null;
    }
    input.forget();
    if (params != null) {
      return MixinDefinition(null, params.args, null, null, variadic: params.variadic, body: ruleset);
    }
    return DetachedRuleset(ruleset);
  }

  /// div, .class, body > p {...}
  Ruleset? _ruleset() {
    final input = _input;
    input.save();
    final debugInfo = _context.dumpLineNumbers == null ? null : _debugInfo(input.i);
    final selectors = _selectors();
    final rules = selectors == null ? null : _block();
    if (rules == null) {
      input.restore();
      return null;
    }
    input.forget();
    return Ruleset(selectors, rules, strictImports: _context.strictImports)..debugInfo = debugInfo;
  }

  Declaration? _declaration() {
    final input = _input;
    final index = input.i;
    final c = input.at(index);
    if (c == 0x2E || c == 0x23 || c == 0x26 || c == 0x3A) return null;

    input.save();
    final Object? name = _variableDefinition() ?? _ruleProperty();
    if (name == null) {
      input.restore();
      return null;
    }
    final isVariable = name is String;
    Node? value;
    String? important;
    String? merge;
    if (isVariable) value = _detachedRuleset();
    final hasDetachedRuleset = value != null;
    input.commentStore.clear();

    if (value == null) {
      // a name returned by [_ruleProperty] is always a list of the form:
      // [node-1, ..., node-n, ""] or [node-1, ..., node-n, "+"]
      // where each item is a Keyword or Variable, unless it has only one
      String? first;
      if (name is List<Node>) {
        if (name.length > 1) merge = name.removeLast().value as String;
        final value = name[0].value;
        if (value is String) first = value;
      }

      // Custom property values get permissive parsing
      // A lookup particle (`NamespaceValue`) carries a node in `value`
      // rather than a string, and can never spell a `--` prefix.
      if (first != null && first.startsWith('--')) {
        value = input.char(0x3B) ? Anonymous('') : _permissiveValue((c) => c == 0x3B || c == 0x7D);
      }
      // Try to store values as anonymous
      // If we need the value later we'll re-parse it in ruleset.parseValue
      else {
        value = _anonymousValue();
      }
      if (value != null) {
        input.forget();
        // anonymous values absorb the end ';' which is required for them to work
        return Declaration(name, value, merge: merge, index: index + _currentIndex, fileInfo: _fileInfo);
      }

      value = _value();
      if (value != null) {
        important = _important();
      } else if (isVariable) {
        value = _permissiveValue(_isSemiColon);
      }
    }

    if (value != null && (_end() || hasDetachedRuleset)) {
      input.forget();
      return Declaration(name, value,
          important: important, merge: merge, index: index + _currentIndex, fileInfo: _fileInfo);
    }
    input.restore();
    return null;
  }

  /// ``([^.#@$+/'"*`(;{}-]*);``
  Anonymous? _anonymousValue() {
    final input = _input;
    final index = input.i;
    for (var end = index;; end++) {
      switch (input.at(end)) {
        case 0x3B:
          final text = input.text.substring(index, end);
          input.advance(end + 1 - index);
          return Anonymous(text, index: index + _currentIndex);
        case -1 ||
              0x2E ||
              0x23 ||
              0x40 ||
              0x24 ||
              0x2B ||
              0x2F ||
              0x27 ||
              0x22 ||
              0x2A ||
              0x60 ||
              0x28 ||
              0x7B ||
              0x7D ||
              0x2D:
          return null;
      }
    }
  }

  static bool _isSemiColon(int c) => c == 0x3B;

  /// Used for custom properties, at-rules, and variables (as fallback)
  /// Parses almost anything inside of {} [] () "" blocks
  /// until it reaches outer-most tokens.
  ///
  /// First, it will try to parse comments and entities to reach
  /// the end. This is effectively like the Expression parser except no
  /// math is allowed.
  Node? _permissiveValue(bool Function(int c) isEnd, {bool isPrelude = false}) {
    final input = _input;
    final index = input.i;
    final result = <Node>[];

    if (isEnd(input.at(input.i))) return null;
    final values = <Node>[];
    Node? e;
    do {
      e = _comment();
      if (e != null) {
        values.add(e);
        continue;
      }
      // In an at-rule prelude, `@{var}` interpolation is the supported
      // form; consume it here so its `{` is not mistaken for a block.
      e = isPrelude ? _atRuleEntity() : _entity();
      if (e != null) values.add(e);
      if (input.peekChar(0x2C)) {
        values.add(Anonymous(',', index: input.i));
        input.char(0x2C);
      }
    } while (e != null);

    final done = isEnd(input.at(input.i));
    if (values.isNotEmpty) {
      final expression = Expression(values);
      if (done) return expression;
      result.add(expression);
      // Preserve space before parseUntil as it will not
      if (input.at(input.i - 1) == 0x20) result.add(Anonymous(' ', index: index));
    }
    input.save();

    final raw = input.parseUntil(isEnd, detectBareVariable: isPrelude);
    if (raw == null) {
      input.restore();
      return null;
    }
    if (raw.expected != null) _error("Expected '${raw.expected}'", type: 'Parse');
    final groups = raw.groups;
    if (groups.length == 1 && groups[0] == ' ') {
      input.forget();
      return Anonymous('', index: index);
    }
    // At-rule prelude: the first bare `@var` outside any `(...)` is a
    // structural reference (`[...]`/`{...}` don't shield it, only a
    // declaration-value `(...)` does).
    if (raw.bareVariableIndex != null) _warnBareAtRuleVariable(raw.bareVariableIndex!);

    for (var i = 0; i < groups.length; i++) {
      final item = groups[i];
      if (item is QuotedText) {
        // Treat actual quotes as normal quoted values
        result.add(Quoted(item.quote, item.text, index: index, fileInfo: _fileInfo));
        continue;
      }
      var text = item as String;
      if (i == groups.length - 1) text = text.trim();
      if (_hasWarnings) _warnBareReferences(text, index, isPrelude: isPrelude);
      // Treat like quoted values, but replace vars like unquoted expressions
      result.add(Quoted("'", text, index: index, fileInfo: _fileInfo)..allowBareReferences());
    }
    input.forget();
    return Expression(result, noSpacing: true);
  }

  static final RegExp _bareVariable = RegExp(r'@[\w-]');
  static final RegExp _bareProperty = RegExp(r'\$[\w-]');

  /// These notices are about *bare* references, so test the text
  /// with interpolations removed. A lookup key is itself allowed
  /// to be a variable (`@{map[@key]}`), and without this the
  /// `@key` inside the braces would be misreported as a bare use
  /// of the very syntax the notice tells you to adopt.
  void _warnBareReferences(String text, int index, {required bool isPrelude}) {
    final bareOnly = text.replaceAll(variableInterpolation, '').replaceAll(propertyInterpolation, '');
    // The variables of at-rule preludes are handled by the caller.
    if (!isPrelude && _bareVariable.hasMatch(bareOnly)) {
      _deprecated('variable-in-unknown-value',
          '@variable in unknown values will not be evaluated as variables in the future. Use @{variable}', index);
    }
    if (_bareProperty.hasMatch(bareOnly)) {
      _deprecated(
          'property-in-unknown-value',
          r'$property in unknown values will not be evaluated as property references in the future. Use ${property}',
          index);
    }
  }

  /// Takes the name of an at-rule and the white space after it.
  bool _atRuleWithSpace(String name) {
    final input = _input;
    if (!input.peek(name)) return false;
    final end = _spacesEnd(input.i + name.length);
    if (end == input.i + name.length) return false;
    input.advance(end - input.i);
    return true;
  }

  /// An @import atrule
  ///
  ///     @import "lib";
  ///
  /// The files are loaded afterwards, by the import visitor.
  Import? _import() {
    final input = _input;
    final index = input.i;
    if (!_atRuleWithSpace('@import')) return null;

    final options = _importOptions();
    final path = _quoted() ?? _url();
    if (path == null) _error('malformed import statement', index: index);
    final features = _mediaFeatures(queryInParens: false);
    if (!input.char(0x3B)) {
      _error('missing semi-colon or unrecognised media features on import', index: index);
    }
    return Import(path, features == null ? null : Value(features), options,
        index: index + _currentIndex, fileInfo: _fileInfo);
  }

  static final RegExp _importOption = RegExp('less|css|multiple|once|inline|reference|optional');

  ImportOptions _importOptions() {
    final input = _input;
    final options = ImportOptions();
    // list of options, surrounded by parens
    if (!input.char(0x28)) return options;
    while (true) {
      final option = input.re(_importOption)?[0];
      if (option == null) break;
      switch (option) {
        case 'less':
          options.less = true;
        case 'css':
          options.less = false;
        case 'multiple':
          options.multiple = true;
        case 'once':
          options.multiple = false;
        case 'inline':
          options.inline = true;
        case 'reference':
          options.reference = true;
        case 'optional':
          options.optional = true;
      }
      if (!input.char(0x2C)) break;
    }
    _expectChar(0x29);
    return options;
  }

  /// The end of a character of a CSS identifier at [start], or -1:
  /// `[_a-zA-Z0-9]|[^\0-\x7F]|\\[0-9a-fA-F]{1,6}\s?|\\[^\n\r\f0-9a-fA-F]`
  int _cssCharacterEnd(int start) {
    final input = _input;
    final c = input.at(start);
    if (isWordChar(c) || c > 0x7F) return start + 1;
    if (c != 0x5C) return -1;
    final next = input.at(start + 1);
    if (next == -1 || next == 0x0A || next == 0x0D || next == 0x0C) return -1;
    var end = start + 1;
    while (end < start + 7 && isHexDigit(input.at(end))) {
      end++;
    }
    if (end == start + 1) return end + 1;
    return isSpace(input.at(end)) ? end + 1 : end;
  }

  /// The end of a CSS identifier here, or -1:
  /// `(?:--|-?character)(?:-|character)*`
  int _cssIdentifierEnd() {
    final input = _input;
    var end = input.i;
    if (input.at(end) == 0x2D && input.at(end + 1) == 0x2D) {
      end += 2;
    } else {
      end = _cssCharacterEnd(input.at(end) == 0x2D ? end + 1 : end);
      if (end == -1) return -1;
    }
    while (true) {
      final next = input.at(end) == 0x2D ? end + 1 : _cssCharacterEnd(end);
      if (next == -1) return end;
      end = next;
    }
  }

  Node? _cssKeyword() {
    final end = _cssIdentifierEnd();
    if (end == -1) return null;
    final keyword = _input.take(end);
    return Color.fromKeyword(keyword) ?? Keyword(keyword);
  }

  /// An identifier, white space and a parenthesis: the length, or -1.
  int _spacedParensLength() {
    final input = _input;
    final name = _cssIdentifierEnd();
    if (name == -1) return -1;
    final end = _spacesEnd(name);
    // The white space may be part of an escape.
    if (input.at(end) != 0x28 || (end == name && !isSpace(input.at(end - 1)))) return -1;
    return end + 1 - input.i;
  }

  /// The length of the text up to the last comparison in these parentheses, or
  /// -1: `(?:[^()]|\([^()]*\))*\s*([<>]=|<=|>=|[<>]|=)`
  int _comparisonLength() {
    final input = _input;
    var last = -1;
    scan:
    for (var i = input.i; i < input.text.length; i++) {
      switch (input.at(i)) {
        case 0x3C || 0x3E || 0x3D:
          last = i;
        case 0x29:
          break scan;
        case 0x28:
          do {
            i++;
          } while (i < input.text.length && input.at(i) != 0x28 && input.at(i) != 0x29);
          if (input.at(i) != 0x29) break scan;
      }
    }
    return last == -1 ? -1 : last + 1 - input.i;
  }

  Node? _bareAtRuleVariable() {
    final index = _input.i;
    final variable = _variable();
    if (variable != null) _warnBareAtRuleVariable(index);
    return variable;
  }

  Node? _mediaFeature({required bool queryInParens}) {
    final input = _input;
    final nodes = <Node>[];
    var spacing = false;

    input.save();
    while (true) {
      input.save();
      final spacedParens = _spacedParensLength();
      if (spacedParens != -1) {
        input.advance(spacedParens);
        spacing = true;
      }
      input.restore();

      Node? e = _declarationCall() ??
          _cssKeyword() ??
          _keyword() ??
          _variableCurly() ??
          _bareAtRuleVariable() ??
          _mixinLookup();
      if (e != null) {
        nodes.add(e);
        if (e is Variable || (e is Keyword && _isQueryOperator(e.value as String))) spacing = true;
        continue;
      }
      if (!input.char(0x28)) break;

      var closed = false;
      final name = _propertyName();
      Condition? query;
      Condition? range;
      input.save();
      final comparison = name == null && queryInParens ? _comparisonLength() : -1;
      if (comparison != -1) {
        input.advance(comparison);
        input.restore();
        query = _condition(false, false) ?? jsUndefined('rvalue');
        input.save();
        range = _atomicCondition(false, preparsed: query.rvalue);
        if (range == null) input.restore();
      } else {
        input.restore();
        input.save();
        e = _value();
        if (e != null && input.char(0x29)) {
          closed = true;
          input.forget();
        } else {
          input.restore();
          e = _mediaFeature(queryInParens: queryInParens);
        }
      }
      if (!closed && input.char(0x29)) closed = true;
      if (!closed) _error("Missing closing ')'", type: 'Parse');

      final Paren paren;
      if (e == null) {
        if (query == null && name == null) _error('badly formed media feature definition');
        paren = Paren(
            QueryInParens(query?.op ?? '', query?.lvalue, query?.rvalue, range?.op, range?.rvalue, query?.ownIndex));
        if (!spacing) paren.noSpacing = true;
      } else {
        paren = Paren(
            name == null ? e : Declaration(name, e, index: input.i + _currentIndex, fileInfo: _fileInfo, inline: true));
        if (!spacing) paren.noSpacing = true;
        spacing = false;
      }
      nodes.add(paren);
    }
    input.forget();

    if (nodes.isEmpty) return null;
    final expression = Expression(nodes);
    if (nodes.length == 2 && (nodes[0] is Keyword || nodes[0] is Variable) && nodes[1] is Paren) {
      if (nodes[1].noSpacing == true) expression.noSpacing = true;
    }
    return expression;
  }

  static bool _isQueryOperator(String keyword) =>
      keyword.length <= 4 && const {'and', 'or', 'not', 'only'}.contains(keyword.toLowerCase());

  List<Node>? _mediaFeatures({required bool queryInParens}) {
    final features = <Node>[];
    while (true) {
      final e =
          _mediaFeature(queryInParens: queryInParens) ?? _variableCurly() ?? _bareAtRuleVariable() ?? _mixinLookup();
      if (e == null) break;
      features.add(e);
      if (!_input.char(0x2C)) break;
      if (e.noSpacing != true) e.noSpacing = false;
    }
    return features.isEmpty ? null : features;
  }

  AtRule? _nestableAtRule() {
    final input = _input;
    final index = input.i;
    if (!input.peekChar(0x40)) return null;

    input.save();
    final isMedia = input.str('@media');
    if (!isMedia && !input.str('@container')) {
      input.restore();
      return null;
    }
    final debugInfo = _context.dumpLineNumbers == null ? null : _debugInfo(index);
    final features = _mediaFeatures(queryInParens: true);
    final rules = _block();
    if (rules == null) _error('media definitions require block statements after any features');
    input.forget();
    if (features == null) jsTypeError('Value requires an array argument');
    final at = index + _currentIndex;
    return (isMedia
        ? Media(rules, features, index: at, fileInfo: _fileInfo)
        : Container(rules, features, index: at, fileInfo: _fileInfo))
      ..debugInfo = debugInfo;
  }

  /// A @plugin directive, used to import plugins dynamically.
  ///
  ///     @plugin (args) "lib";
  ///
  /// TODO(less): plugins are JavaScript modules, which cannot run here: the
  /// directive is always an error, at the place where it is.
  Never? _plugin() {
    final input = _input;
    final index = input.i;
    if (_context.disablePluginRule) {
      if (_atRuleWithSpace('@plugin') || _atRuleWithSpace('@plugi')) {
        _error('@plugin statements are not allowed when disablePluginRule is set to true');
      }
      return null;
    }
    if (!_atRuleWithSpace('@plugin')) return null;
    _deprecated(
        'at-plugin',
        'The @plugin directive is deprecated and will be replaced in Less 5.x. '
            'Use --plugin CLI option or the programmatic plugin API instead.',
        index);
    _error('@plugin is not supported: plugins are JavaScript modules, which this compiler cannot run', index: index);
  }

  Node? _atRuleEntity() {
    final curly = _variableCurly();
    if (curly != null) return curly;
    final index = _input.i;
    final e = _entity();
    if (_isBareVariableReference(e)) _warnBareAtRuleVariable(index);
    return e;
  }

  ({Node? value, bool hasBlock}) _atruleUnknown(String name) {
    final value = _permissiveValue((c) => c == 0x7B || c == 0x3B, isPrelude: true);
    final hasBlock = _input.peekChar(0x7B);
    if (value == null) {
      if (!hasBlock && !_input.peekChar(0x3B)) _error('$name rule is missing block or ending semi-colon');
    } else if (value.value == '') {
      return (value: null, hasBlock: hasBlock);
    }
    return (value: value, hasBlock: hasBlock);
  }

  ({Ruleset? rules, Node? value, bool isKeywordList}) _atruleBlock(Node? value, {required bool isRooted}) {
    final input = _input;
    var rules = _blockRuleset();
    input.save();
    if (rules != null || isRooted) {
      input.forget();
      return (rules: rules, value: value, isKeywordList: false);
    }

    value = _atRuleEntity();
    rules = _blockRuleset();
    if (rules != null) {
      input.forget();
      return (rules: rules, value: value, isKeywordList: false);
    }

    input.restore();
    final list = <Node?>[];
    value = _atRuleEntity();
    while (input.char(0x2C)) {
      list.add(value);
      value = _atRuleEntity();
    }
    if (value != null && list.isNotEmpty) {
      return (rules: null, value: Anonymous([for (final e in list) e ?? HoleNode(), value]), isKeywordList: true);
    }
    return (rules: _blockRuleset(), value: value, isKeywordList: false);
  }

  /// `@[a-z-]+`
  String? _atRuleName() {
    final input = _input;
    if (!input.peekChar(0x40)) return null;
    var end = input.i + 1;
    while (true) {
      final c = input.at(end);
      if (c != 0x2D && (c < 0x61 || c > 0x7A)) break;
      end++;
    }
    return end == input.i + 1 ? null : input.take(end);
  }

  /// A CSS AtRule
  ///
  ///     @charset "utf-8";
  Node? _atrule() {
    final input = _input;
    final index = input.i;
    if (!input.peekChar(0x40)) return null;

    final known = _import() ?? _plugin() ?? _nestableAtRule();
    if (known != null) return known;

    input.save();
    var name = _atRuleName();
    if (name == null) return null;

    var nonVendorSpecificName = name;
    if (name.codeUnitAt(1) == 0x2D) {
      final prefixEnd = name.indexOf('-', 2);
      if (prefixEnd > 0) nonVendorSpecificName = '@${name.substring(prefixEnd + 1)}';
    }

    var hasIdentifier = false;
    var hasExpression = false;
    var hasUnknown = false;
    var hasBlock = true;
    var isRooted = true;
    switch (nonVendorSpecificName) {
      case '@charset':
        hasIdentifier = true;
        hasBlock = false;
      case '@namespace':
        hasExpression = true;
        hasBlock = false;
      case '@keyframes' || '@counter-style':
        hasIdentifier = true;
      case '@document' || '@supports':
        hasUnknown = true;
        isRooted = false;
      case '@starting-style' || '@layer':
        isRooted = false;
      default:
        hasUnknown = true;
    }

    input.commentStore.clear();

    Node? value;
    if (hasIdentifier) {
      value = _atRuleEntity();
      if (value == null) _error('expected $name identifier');
      if (nonVendorSpecificName == '@charset') _warnDynamicCharset(value, index);
    } else if (hasExpression) {
      // `@namespace` may carry an interpolated `@{ns}` prefix (or a
      // deprecated bare `@ns`). Parse that prefix directly so `@{ns}`
      // is accepted here without treating value positions as
      // interpolation contexts, then read the namespace URL.
      final prefix = _variableCurly() ?? _bareAtRuleVariable();
      final expression = _expression();
      value = prefix == null || expression == null ? expression ?? prefix : Expression([prefix, ...expression.nodes]);
      if (value == null) _error('expected $name expression');
    } else if (hasUnknown) {
      (:value, :hasBlock) = _atruleUnknown(name);
    }

    Ruleset? rules;
    var isKeywordList = false;
    if (hasBlock) {
      (:rules, :value, :isKeywordList) = _atruleBlock(value, isRooted: isRooted);
      if (rules == null && !hasUnknown) {
        input.restore();
        name = _atRuleName() ?? jsTypeError("Cannot read properties of null (reading 'concat')");
        (:value, :hasBlock) = _atruleUnknown(name);
        if (hasBlock) (:rules, :value, :isKeywordList) = _atruleBlock(value, isRooted: isRooted);
      }
    }

    if (rules != null || isKeywordList || (!hasBlock && value != null && input.char(0x3B))) {
      input.forget();
      return AtRule(name, value, rules,
          index: index + _currentIndex,
          fileInfo: _fileInfo,
          debugInfo: _context.dumpLineNumbers == null ? null : _debugInfo(index),
          isRooted: isRooted);
    }

    input.restore('at-rule options not recognised');
    return null;
  }

  /// A Value is a comma-delimited list of Expressions
  ///
  ///     font-family: Baskerville, Georgia, serif;
  ///
  /// In a Rule, a Value represents everything after the `:`,
  /// and before the `;`.
  Value? _value() {
    final expressions = <Node>[];
    while (true) {
      final e = _expression();
      if (e == null) break;
      expressions.add(e);
      if (!_input.char(0x2C)) break;
    }
    return expressions.isEmpty ? null : Value(expressions);
  }

  /// `! *important`
  String? _important() {
    final input = _input;
    if (!input.peekChar(0x21)) return null;
    var end = input.i + 1;
    while (input.at(end) == 0x20) {
      end++;
    }
    return input.text.startsWith('important', end) ? input.take(end + 9) : null;
  }

  Expression? _sub() {
    final input = _input;
    input.save();
    if (input.char(0x28)) {
      final a = _addition();
      if (a != null && input.char(0x29)) {
        input.forget();
        return Expression([a])..parens = true;
      }
      input.restore("Expected ')'");
      return null;
    }
    input.restore();
    return null;
  }

  /// hsl or rgb or lch operand: `([lchrgbs])(?=\s|[,/*)]|$)`
  Keyword? _colorOperand() {
    final input = _input;
    final c = input.at(input.i);
    if (c != 0x6C && c != 0x63 && c != 0x68 && c != 0x72 && c != 0x67 && c != 0x62 && c != 0x73) return null;
    final next = input.at(input.i + 1);
    if (next != -1 && next != 0x2C && next != 0x2F && next != 0x2A && next != 0x29 && !isSpace(next)) return null;
    return Keyword(input.take(input.i + 1));
  }

  static void _setOperand(Node node) {
    if (node is Expression) node.parensInOp = true;
  }

  Node? _multiplication() {
    final input = _input;
    final m = _operand();
    if (m == null) return null;
    Node result = m;
    var isSpaced = input.isWhitespace(-1);
    while (true) {
      final c = input.at(input.i);
      if (c == 0x2F && (input.at(input.i + 1) == 0x2A || input.at(input.i + 1) == 0x2F)) break;

      input.save();
      final String op;
      if (input.char(0x2F)) {
        op = '/';
      } else if (input.char(0x2A)) {
        op = '*';
      } else {
        final index = input.i;
        if (!input.str('./')) {
          input.forget();
          break;
        }
        op = './';
        _deprecated('dot-slash-operator', './ operator is deprecated', index);
      }

      final a = _operand();
      if (a == null) {
        input.restore();
        break;
      }
      input.forget();

      _setOperand(m);
      _setOperand(a);
      result = Operation(op, [result, a], isSpaced: isSpaced);
      isSpaced = input.isWhitespace(-1);
    }
    return result;
  }

  Node? _addition() {
    final input = _input;
    final m = _multiplication();
    if (m == null) return null;
    Node result = m;
    var isSpaced = input.isWhitespace(-1);
    while (true) {
      final c = input.at(input.i);
      if (c != 0x2B && c != 0x2D) break;
      // [-+]\s+
      final end = _spacesEnd(input.i + 1);
      if (end == input.i + 1 && isSpaced) break;
      input.advance(end - input.i);

      final a = _multiplication();
      if (a == null) break;

      _setOperand(m);
      _setOperand(a);
      result = Operation(c == 0x2B ? '+' : '-', [result, a], isSpaced: isSpaced);
      isSpaced = input.isWhitespace(-1);
    }
    return result;
  }

  static final RegExp _nextCondition = RegExp(r',\s*(not\s*)?\(');

  Node? _conditions() {
    final input = _input;
    final index = input.i;
    Node? result = _condition(true, false);
    if (result == null) return null;
    while (input.peekChar(0x2C) && _nextCondition.matchAsPrefix(input.text, input.i) != null) {
      input.char(0x2C);
      final b = _condition(true, false);
      if (b == null) break;
      result = Condition('or', result!, b, index: index + _currentIndex);
    }
    return result;
  }

  Condition? _condition(bool needsParens, bool allowOperands) {
    final result = _conditionAnd(needsParens, allowOperands);
    if (result == null || !_input.str('or')) return result;
    final next = _condition(needsParens, allowOperands);
    return next == null ? null : Condition('or', result, next);
  }

  Condition? _conditionAnd(bool needsParens, bool allowOperands) {
    var result = _negatedCondition(needsParens, allowOperands) ?? _parenthesisCondition(needsParens, allowOperands);
    if (result == null && !needsParens) result = _atomicCondition(needsParens);
    if (result == null) return null;

    if (allowOperands) {
      result = _atomicCondition(needsParens, preparsed: result, allowOperands: allowOperands) ?? result;
    }
    if (!_input.str('and')) return result;
    final next = _conditionAnd(needsParens, allowOperands);
    return next == null ? null : Condition('and', result, next);
  }

  Condition? _negatedCondition(bool needsParens, bool allowOperands) {
    if (!_input.str('not')) return null;
    final result = _parenthesisCondition(needsParens, allowOperands);
    if (result != null) return result..negate = !result.negate;

    // Allow simple bare values (keyword/variable) without parens,
    // e.g., `not false` or `not @var`.
    // Complex conditions (comparisons, function calls) require parentheses.
    final index = _input.i;
    final a = _keyword() ?? _variable() ?? _quoted() ?? _mixinLookup();
    return a == null ? null : Condition('=', a, Keyword('true'), index: index + _currentIndex, negate: true);
  }

  Condition? _parenthesisCondition(bool needsParens, bool allowOperands) {
    final input = _input;

    Condition? conditionFollowedByParenthesis() {
      input.save();
      final body = _condition(needsParens, allowOperands);
      if (body == null || !input.char(0x29)) {
        input.restore();
        return null;
      }
      input.forget();
      return body;
    }

    input.save();
    if (!input.char(0x28)) {
      input.restore();
      return null;
    }
    var body = conditionFollowedByParenthesis();
    if (body != null) {
      input.forget();
      return body;
    }

    body = _atomicCondition(needsParens);
    if (body == null) {
      input.restore();
      return null;
    }
    if (!input.char(0x29)) {
      input.restore("expected ')' got '${input.currentChar}'");
      return null;
    }
    input.forget();
    return body;
  }

  Condition? _atomicCondition(bool needsParens, {Node? preparsed, bool allowOperands = false}) {
    final input = _input;
    final index = input.i;

    Node? operand() =>
        (allowOperands ? _parenthesisCondition(needsParens, false) : null) ??
        _addition() ??
        _keyword() ??
        _quoted() ??
        _mixinLookup();

    final a = preparsed ?? operand();
    if (a == null) return null;

    final String op;
    if (input.char(0x3E)) {
      op = input.char(0x3D) ? '>=' : '>';
    } else if (input.char(0x3C)) {
      op = input.char(0x3D) ? '<=' : '<';
    } else if (input.char(0x3D)) {
      op = input.char(0x3E) ? '=>' : (input.char(0x3C) ? '=<' : '=');
    } else {
      return preparsed != null ? null : Condition('=', a, Keyword('true'), index: index + _currentIndex);
    }
    final b = operand() ?? _error('expected expression');
    return Condition(op, a, b, index: index + _currentIndex);
  }

  /// An operand is anything that can be part of an operation,
  /// such as a Color, or a Variable
  Node? _operand() {
    final input = _input;
    var negate = false;
    if (input.peekChar(0x2D)) {
      final next = input.at(input.i + 1);
      negate = next == 0x40 || next == 0x24 || next == 0x28;
      if (negate) input.advance(1);
    }

    final o = _sub() ??
        _dimension() ??
        _color() ??
        _variable() ??
        _property() ??
        _call() ??
        _quoted(forceEscaped: true) ??
        _colorKeyword() ??
        _colorOperand() ??
        _mixinLookup();
    if (!negate) return o;
    if (o == null) jsTypeError("Cannot set properties of undefined (setting 'parensInOp')");
    _setOperand(o);
    return Negative(o);
  }

  /// Expressions either represent mathematical operations,
  /// or white-space delimited Entities.
  ///
  ///     1px solid black
  ///     @var * 2
  Expression? _expression() {
    final input = _input;
    final index = input.i;
    final entities = <Node>[];
    while (true) {
      final comment = _comment();
      if (comment != null && !comment.isLineComment) {
        entities.add(comment);
        continue;
      }
      final e = _addition() ?? _entity();
      if (e == null || e is Comment) break;
      entities.add(e);
      // operations do not allow keyword "/" dimension (e.g. small/20px) so we support that here
      if (input.peekChar(0x2F) && input.at(input.i + 1) != 0x2F && input.at(input.i + 1) != 0x2A) {
        input.char(0x2F);
        entities.add(Anonymous('/', index: index + _currentIndex));
      }
    }
    return entities.isEmpty ? null : Expression(entities);
  }

  /// `(\*?-?[_a-zA-Z0-9-]+)\s*:`
  String? _propertyName() {
    final input = _input;
    final start = input.i;
    final nameStart = input.peekChar(0x2A) ? start + 1 : start;
    final end = _nameEnd(nameStart);
    if (end == nameStart) return null;
    final colon = _spacesEnd(end);
    if (input.at(colon) != 0x3A) return null;
    final name = input.text.substring(start, end);
    input.advance(colon + 1 - start);
    return name;
  }

  /// The end of `{name}` at [start] (with the lookups of the name, for
  /// [allowLookups]), or -1.
  int _interpolationEnd(int start, {required bool allowLookups}) {
    final input = _input;
    if (input.at(start) != 0x7B) return -1;
    var end = _nameEnd(start + 1);
    if (end == start + 1) return -1;
    while (allowLookups && input.at(end) == 0x5B) {
      var key = end + 1;
      while (key < end + 3 && (input.at(key) == 0x40 || input.at(key) == 0x24)) {
        key++;
      }
      key = _nameEnd(key);
      if (input.at(key) != 0x5D) return -1;
      end = key + 1;
    }
    return input.at(end) == 0x7D ? end + 1 : -1;
  }

  /// The name of a property: a list with a keyword, or with its particles and a
  /// keyword with the way to merge it (which may be empty).
  List<Node>? _ruleProperty() {
    final input = _input;
    input.save();

    // ([_a-zA-Z0-9-]+)\s*:
    final start = input.i;
    var end = _nameEnd(start);
    if (end > start) {
      final colon = _spacesEnd(end);
      if (input.at(colon) == 0x3A) {
        final name = input.text.substring(start, end);
        input.advance(colon + 1 - start);
        input.forget();
        return [Keyword(name)];
      }
    }

    final names = <(String, int)>[];
    final hasAsterisk = input.char(0x2A);
    if (hasAsterisk) {
      names.add(('*', start));
    } else {
      input.advance(0);
    }
    while (true) {
      final index = input.i;
      final c = input.at(index);
      if (c == 0x40 || c == 0x24) {
        end = _interpolationEnd(index + 1, allowLookups: c == 0x40);
        if (end == -1) break;
      } else {
        end = _nameEnd(index);
        if (end == index) break;
      }
      names.add((input.take(end), index));
    }

    if (names.length > (hasAsterisk ? 1 : 0)) {
      // ((?:\+_|\+)?)\s*:
      end = input.i;
      if (input.peekChar(0x2B)) end += input.at(end + 1) == 0x5F ? 2 : 1;
      final colon = _spacesEnd(end);
      if (input.at(colon) == 0x3A) {
        final merge = input.text.substring(input.i, end);
        input.advance(colon + 1 - input.i);
        input.forget();
        // at last, we have the complete match now. move forward,
        // convert name particles to tree objects and return:
        return [for (final (name, index) in names) _nameParticle(name, index), Keyword(merge)];
      }
    }
    input.restore();
    return null;
  }

  Node _nameParticle(String text, int index) {
    final sigil = text.codeUnitAt(0);
    if (sigil != 0x40 && sigil != 0x24) return Keyword(text);
    // `@{name}` / `@{name[key]}`: strip the sigil and braces, then
    // let the shared resolver decide between a plain reference and
    // a lookup so this path cannot drift from the others.
    final raw = text.substring(2, text.length - 1);
    if (sigil == 0x24) return resolveInterpolatedProperty(raw, index + _currentIndex, _fileInfo);
    if (_hasWarnings) _warnVariableName(splitLookups(raw).name, index);
    return resolveInterpolatedVariable(raw, index + _currentIndex, _fileInfo);
  }
}
