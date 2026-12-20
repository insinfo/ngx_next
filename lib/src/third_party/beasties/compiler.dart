// Port of Beasties 0.5 (src/compiler.ts, the parts of src/css.ts,
// src/directives.ts and src/urls.ts that it uses).
//
// Compiles a stylesheet once, so that the critical part of it for a document
// is found without parsing CSS again (runtime.dart).
import 'css_tree.dart';
import 'css_what.dart';
import 'fonts.dart';
import 'selectors.dart';

/// A compiled stylesheet.
class CriticalStylesheet {
  CriticalStylesheet._(this.href, this.size);

  /// The URL that identifies the stylesheet in the `<link>`s of a document.
  final String? href;

  /// The length of the source.
  final int size;

  final List<CriticalRule> rules = [];
  final List<String> warnings = [];
}

/// A rule of a [CriticalStylesheet], or an at-rule taken as a whole.
class CriticalRule {
  CriticalRule._(this.wrap, {this.css, this.always = false, this.fontFace, this.keyframes});

  /// The at-rules around it, each with its `{`.
  final List<String> wrap;

  /// The text, when it is not [selectors] and [body].
  String? css;

  /// Whether it is critical in every document.
  final bool always;

  /// The selectors that can match, whose conditions are [match]; null in a rule
  /// with nested ones, which is critical as a whole.
  List<String>? selectors;
  List<SelectorCondition> match = const [];

  /// The block of [selectors].
  String? body;

  /// The normalized font families its declarations use.
  List<String> fontsUsed = const [];

  /// The animations its declarations use.
  List<String> keyframesUsed = const [];

  /// What a `@font-face` declares.
  final ({String? family, String? src, List<int>? ranges})? fontFace;

  /// The name of a `@keyframes`.
  final String? keyframes;

  /// All of the rule.
  String get text => css ?? '${selectors!.join(',')}$body';
}

/// What a document must have for a selector to match something in it.
class SelectorCondition {
  SelectorCondition._();

  /// The condition of a selector that counts as a match in every document.
  static final SelectorCondition always = SelectorCondition._();

  final List<String> classes = [];
  final List<String> ids = [];
  final List<String> tags = [];
  final List<String> attributes = [];

  /// The exact matching of the selector, when the presence of the names above
  /// is not enough.
  SelectorProgram? program;

  bool get _isEmpty => classes.isEmpty && ids.isEmpty && tags.isEmpty && attributes.isEmpty;
}

/// A selector as compounds with [combinators] between them.
class SelectorProgram {
  SelectorProgram._(this.compounds, this.combinators);
  final List<CompoundSelector> compounds;
  final List<Combinator> combinators;
}

/// A selector without combinators; an empty one matches every element.
class CompoundSelector {
  String? tag;
  final List<String> classes = [];
  final List<String> ids = [];
  final List<AttributeToken> attributes = [];
}

final RegExp _fontProperty = RegExp(r'^font(?:-family)?$', caseSensitive: false);
final RegExp _whitespaces = RegExp(r'\s+');
final RegExp _url = RegExp(r'''url\s*\(\s*(['"]?)(.+?)\1\s*\)''');
final RegExp _animationSplit = RegExp(r'[\s,()]+');

/// Compiles the stylesheet [css].
///
/// [href] is how documents link it: a `<link>` whose `href` is it, or ends
/// with it after a `/`, and the URLs of the critical CSS are changed to mean
/// from the document what they mean from the stylesheet.
///
/// The rules of the selectors that one of [allowRules] matches (a [String], as
/// a whole) are critical in every document.
CriticalStylesheet compileCriticalStylesheet(String css, {String? href, List<Pattern> allowRules = const []}) {
  final sheet = CriticalStylesheet._(href, css.length);
  _Compiler(sheet, parseStylesheet(css), allowRules)._walk();
  return sheet;
}

class _Compiler {
  _Compiler(this.sheet, this.root, this.allowRules);

  final CriticalStylesheet sheet;
  final CssRoot root;
  final List<Pattern> allowRules;

  bool _includeNext = false, _excludeNext = false;
  bool _includeAll = false, _excludeAll = false;
  bool _warnedCritters = false;

  late final Map<(String, String), List<String>> _families = {};

  void _walk() => _walkNodes(root.nodes!, const []);

  String _rebase(String css) => sheet.href == null ? css : _rewriteUrls(css, sheet.href!);

  void _walkNodes(List<CssNode> nodes, List<String> wrap) {
    for (final node in nodes) {
      switch (node) {
        case CssComment():
          _directive(node.text);
        case CssRule():
          _rule(node, wrap);
        case CssAtRule():
          _atRule(node, wrap);
        default:
      }
    }
  }

  void _directive(String text) {
    final match = _directivePattern.firstMatch(text);
    if (match == null) {
      if (_lookalike.firstMatch(text) case final lookalike?) {
        final command = [lookalike[2]!, if (lookalike[3] != null) lookalike[3]!].join(' ');
        sheet.warnings.add('Ignoring unrecognised comment directive "$text". Did you mean "beasties:$command"?');
      }
      return;
    }
    final command = match[2]!.trim();
    if (!_commands.contains(command)) {
      sheet.warnings.add('Unknown comment directive "$text". Supported directives are: '
          '${_commands.map((c) => 'beasties:$c').join(', ')}.');
      return;
    }
    if (match[1] == 'critters' && !_warnedCritters) {
      _warnedCritters = true;
      sheet.warnings.add('Found deprecated "critters:" comment directives. Use the "beasties:" prefix instead, '
          'for example "/* beasties:include start */".');
    }
    switch (command) {
      case 'include':
        _includeNext = true;
      case 'exclude':
        _excludeNext = true;
      case 'include start':
        _includeAll = true;
      case 'include end':
        _includeAll = false;
      case 'exclude start':
        _excludeAll = true;
      case 'exclude end':
        _excludeAll = false;
    }
  }

  void _rule(CssRule rule, List<String> wrap) {
    if (_includeNext || !_excludeNext && _includeAll) {
      _includeNext = false;
      sheet.rules.add(CriticalRule._(wrap, css: _rebase(serializeNode(rule)), always: true));
      return;
    }
    if (_excludeNext || _excludeAll) {
      _excludeNext = false;
      return;
    }
    final selectors = <String>[];
    final match = <SelectorCondition>[];
    for (final selector in rule.selectors) {
      final condition = _selector(selector);
      if (condition == null) continue;
      selectors.add(selector);
      match.add(condition);
    }
    if (selectors.isEmpty) return;
    final compiled = CriticalRule._(wrap)..match = match;
    if (rule.hasNestedRules) {
      compiled.css = _rebase(serializeNode(rule));
    } else {
      compiled
        ..selectors = selectors
        ..body = _rebase(serializeBlock(rule));
    }
    _dependencies(rule, compiled);
    sheet.rules.add(compiled);
  }

  void _atRule(CssAtRule rule, List<String> wrap) {
    if (rule.name == 'keyframes' || rule.name == '-webkit-keyframes') {
      sheet.rules.add(CriticalRule._(wrap, css: _rebase(serializeNode(rule)), keyframes: rule.params));
      return;
    }
    if (rule.name == 'font-face') {
      String? family, src;
      List<int>? ranges;
      for (final node in rule.nodes ?? const <CssNode>[]) {
        if (node is! CssDeclaration) continue;
        switch (node.prop) {
          case 'src':
            src = _url.firstMatch(node.value)?[2];
          case 'font-family':
            family = node.value;
          case 'unicode-range':
            ranges = parseUnicodeRanges(node.value);
        }
      }
      if (src != null && sheet.href != null) src = _resolveUrl(src.trim(), sheet.href!);
      sheet.rules.add(CriticalRule._(wrap,
          css: _rebase(serializeNode(rule)), fontFace: (family: family, src: src, ranges: ranges)));
      return;
    }
    if (rule.hasNestedRules) {
      final inner = [...wrap, '@${rule.name}${rule.afterName}${rule.params}${rule.between}{'];
      // The order of the layers is the one in which they appear.
      if (rule.name == 'layer') sheet.rules.add(CriticalRule._(inner, css: '', always: true));
      _walkNodes(rule.nodes!, inner);
      return;
    }
    var css = _rebase(serializeNode(rule));
    if (rule.nodes == null && !css.endsWith(';')) css += ';';
    sheet.rules.add(CriticalRule._(wrap, css: css, always: true));
  }

  /// The condition of [selector], or null when it can match nothing.
  SelectorCondition? _selector(String selector) {
    if (allowRules.any((p) => p is String ? p == selector : p.allMatches(selector).isNotEmpty)) {
      return SelectorCondition.always;
    }
    if (isAlwaysCriticalSelector(selector)) return SelectorCondition.always;
    final normalized = normalizeCssSelector(selector);
    if (normalized.isEmpty) return null;
    final List<List<SelectorToken>> parsed;
    try {
      parsed = parseSelector(normalized);
    } on FormatException catch (e) {
      sheet.warnings.add('$normalized -> ${e.message}');
      return null;
    }
    final condition = SelectorCondition._();
    var simpleTokens = 0;
    var compounds = 1;
    var hasValuedAttribute = false;
    for (final token in parsed.expand((tokens) => tokens)) {
      switch (token) {
        case AttributeToken(:final name, :final action, :final value):
          simpleTokens++;
          if (name == 'class' && (action == AttributeAction.element || action == AttributeAction.equals)) {
            condition.classes.addAll(value.split(_whitespaces).where((c) => c.isNotEmpty));
          } else if (name == 'id' && action == AttributeAction.equals) {
            condition.ids.add(value);
          } else {
            if (action != AttributeAction.exists) hasValuedAttribute = true;
            condition.attributes.add(name.toLowerCase());
          }
        case TagToken(:final name):
          simpleTokens++;
          condition.tags.add(name.toLowerCase());
        case CombinatorToken(:final combinator):
          if (_programCombinators.contains(combinator)) compounds++;
        case UniversalToken() || PseudoToken():
          break;
      }
    }
    if (condition._isEmpty) return SelectorCondition.always;
    if (compounds == 1 && simpleTokens == 1 && !hasValuedAttribute) return condition;
    if (parsed.length == 1) condition.program = _program(parsed[0]);
    return condition;
  }

  SelectorProgram? _program(List<SelectorToken> tokens) {
    final compounds = <CompoundSelector>[];
    final combinators = <Combinator>[];
    var current = CompoundSelector();
    for (final token in tokens) {
      switch (token) {
        case UniversalToken():
          break;
        case CombinatorToken(:final combinator) when _programCombinators.contains(combinator):
          compounds.add(current);
          combinators.add(combinator);
          current = CompoundSelector();
        case TagToken(:final name):
          current.tag = name.toLowerCase();
        case AttributeToken(name: 'class', action: AttributeAction.element, :final value):
          current.classes.add(value);
        case AttributeToken(name: 'id', action: AttributeAction.equals, :final value):
          current.ids.add(value);
        case AttributeToken(:final action) when action != AttributeAction.not:
          current.attributes
              .add(AttributeToken(token.name.toLowerCase(), action, token.value, ignoreCase: token.ignoreCase));
        default:
          return null;
      }
    }
    return SelectorProgram._(compounds..add(current), combinators);
  }

  void _dependencies(CssRule rule, CriticalRule compiled) {
    final fonts = <String>[];
    final keyframes = <String>[];
    for (final node in rule.nodes!) {
      if (node is! CssDeclaration) continue;
      if (_fontProperty.hasMatch(node.prop)) {
        fonts.addAll(parseFontFamilies(node.prop, node.value, _propertyFamilies));
      }
      if (node.prop == 'animation' || node.prop == 'animation-name') {
        keyframes.addAll(_animationNames(node.value).where((n) => n.isNotEmpty));
      }
    }
    compiled
      ..fontsUsed = fonts
      ..keyframesUsed = keyframes;
  }

  /// The names an `animation` or `animation-name` [value] may refer to, also
  /// through the custom properties of the stylesheet.
  Set<String> _animationNames(String value) {
    final names = {...value.split(_animationSplit)};
    final pending = names.toList();
    for (var i = 0; i < pending.length; i++) {
      for (final declared in root.customProperties[pending[i]] ?? const <String>[]) {
        pending.addAll(declared.split(_animationSplit).where(names.add));
      }
    }
    return names;
  }

  List<String> _propertyFamilies(String name, String property) => _families[(property, name)] ??= () {
        final families = <String>{};
        final visited = <(String, String)>{};
        List<String> visit(String name, String property) {
          if (!visited.add((property, name))) return const [];
          for (final declared in root.customProperties[name] ?? const <String>[]) {
            families.addAll(parseFontFamilies(property, declared, visit));
          }
          return const [];
        }

        visit(name, property);
        return [...families];
      }();
}

const Set<Combinator> _programCombinators = {
  Combinator.descendant, Combinator.child, Combinator.adjacent, Combinator.sibling, //
};

final RegExp _directivePattern = RegExp(r'^(beasties|critters):(.*)$');

/// A directive in another namespace, as `critter:include`.
final RegExp _lookalike = RegExp(r'^([\w-]+):(include|exclude)(?: (start|end))?$');

const List<String> _commands = ['include', 'exclude', 'include start', 'include end', 'exclude start', 'exclude end'];

/// Unlike the one of Beasties, it takes a quoted URL with spaces around it.
final RegExp _cssUrl = RegExp(r'''url\(\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"|([^()"']*))\s*\)''',
    caseSensitive: false, dotAll: true);
final RegExp _absoluteUrl = RegExp(r'^(?:[a-z][\w+.-]*:|//|/|#)', caseSensitive: false);

String _rewriteUrls(String css, String href) => !css.toLowerCase().contains('url(')
    ? css
    : css.replaceAllMapped(_cssUrl, (m) {
        final quote = m[1] != null
            ? "'"
            : m[2] != null
                ? '"'
                : '';
        final url = m[1] ?? m[2] ?? m[3]!.trim();
        final resolved = _resolveUrl(url, href);
        return resolved == url ? m[0]! : 'url($quote$resolved$quote)';
      });

/// The [url] of the stylesheet at [href] as the document has to write it.
String _resolveUrl(String url, String href) {
  if (url.isEmpty || _absoluteUrl.hasMatch(url)) return url;
  final base = href.split('?')[0].split('#')[0];
  if (base.startsWith('http://') || base.startsWith('https://') || base.startsWith('//')) {
    try {
      return Uri.parse(base).resolve(url).toString();
    } on FormatException {
      return url;
    }
  }
  final slash = base.lastIndexOf('/');
  if (slash < 0) return url;
  return _normalizePath('${base.substring(0, slash)}/$url');
}

/// [path] without `.` and `..` (Node's `path.posix.normalize`).
String _normalizePath(String path) {
  final absolute = path.startsWith('/');
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (out.isNotEmpty && out.last != '..') {
        out.removeLast();
      } else if (!absolute) {
        out.add(part);
      }
      continue;
    }
    out.add(part);
  }
  return '${absolute ? '/' : ''}${out.join('/')}';
}
