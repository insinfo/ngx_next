// The browsers the stylesheets are for (the Angular CLI's browserslist
// configuration), and the check that tells which stylesheets need a change
// for them.
import '../../third_party/browserslist/browserslist.dart';
import '../../third_party/esbuild_css/compat.dart';
import '../../third_party/esbuild_css/decl_table.dart';

export '../../third_party/esbuild_css/compat.dart' show CssEngine, CssTargets;

/// The browsers Angular 22 supports (the CLI's own .browserslistrc).
const String angularBrowserslist = 'baseline widely available on 2026-05-07';

/// The targets of [angularBrowserslist], without looking for them in the data
/// of browserslist.
final CssTargets angularBrowserTargets = CssTargets(const {
  CssEngine.chrome: (119, 0, 0),
  CssEngine.edge: (119, 0, 0),
  CssEngine.firefox: (119, 0, 0),
  CssEngine.ios: (17, 0, 0),
  CssEngine.safari: (17, 0, 0),
});

/// The targets of the package at [root]: the browsers of [queries], else those
/// of its browserslist configuration (see [BrowserslistConfig]), else
/// [angularBrowserTargets].
///
/// As in the CLI (`getSupportedBrowsers`), browsers without ES modules are
/// ignored, and [onWarning] is told about them and about those that Angular
/// does not support. Throws a [FormatException] for an invalid query or
/// configuration.
CssTargets loadBrowserTargets(String root,
    {List<String>? queries, Map<String, String>? environment, void Function(String message)? onWarning}) {
  final config = BrowserslistConfig(environment: environment, onWarning: onWarning);
  queries ??= config.load(root);
  if (queries == null) return angularBrowserTargets;
  final browserslist = Browserslist(path: root, config: config, defaults: const [angularBrowserslist]);
  final browsers = browserslist.resolve(queries);
  final supported = browserslist.resolve(const [angularBrowserslist]).toSet();
  final withModules = browserslist.resolve(const ['supports es6-module']).toSet();
  final ignored = [
    for (final browser in browsers)
      if (!withModules.contains(browser)) browser,
  ];
  final unsupported = [
    for (final browser in browsers)
      if (withModules.contains(browser) && !supported.contains(browser)) browser,
  ];
  if (ignored.isNotEmpty) {
    onWarning?.call('these browsers of the browserslist configuration are ignored, as they have no ES modules: '
        '${ignored.join(', ')}.');
  }
  if (unsupported.isNotEmpty) {
    onWarning?.call('these browsers of the browserslist configuration are not among those Angular 22 supports: '
        '${unsupported.join(', ')}.');
  }
  return browserTargets(browsers.where(withModules.contains));
}

/// The names browserslist gives to the engines of esbuild. It also knows
/// browsers that esbuild has no data about, which are ignored like the CLI
/// does.
const Map<String, CssEngine> _engines = {
  'chrome': CssEngine.chrome,
  'edge': CssEngine.edge,
  'firefox': CssEngine.firefox,
  'ie': CssEngine.ie,
  'ios_saf': CssEngine.ios,
  'opera': CssEngine.opera,
  'safari': CssEngine.safari,
};

/// The targets for [browsers], as browserslist names them (`ios_saf
/// 15.2-15.3`): the lowest version of each one counts (the CLI's
/// `transformSupportedBrowsersToTargets`).
CssTargets browserTargets(Iterable<String> browsers) {
  final versions = <CssEngine, (int, int, int)>{};
  for (final browser in browsers) {
    final [name, text] = browser.split(' ');
    final engine = _engines[name];
    if (engine == null) continue;
    // The CLI supposes that a Technology Preview supports everything.
    final parts = text == 'TP' ? const [999] : [for (final part in text.split('-').first.split('.')) int.parse(part)];
    int at(int i) => i < parts.length ? parts[i] : 0;
    final version = (at(0), at(1), at(2));
    final current = versions[engine];
    if (current == null || _compare(version, current) < 0) versions[engine] = version;
  }
  return CssTargets(versions);
}

int _compare((int, int, int) a, (int, int, int) b) =>
    a.$1 != b.$1 ? a.$1 - b.$1 : (a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3);

/// Finds the stylesheets that may need a change for some browsers, without
/// parsing them: most of them do not.
///
/// It may say so of a stylesheet that needs none, but not the opposite.
final class LoweringFilter {
  LoweringFilter(this.targets) : _pattern = _patternOf(targets);

  final CssTargets targets;

  /// What has to change, other than nested rules; null for nothing.
  final RegExp? _pattern;

  bool _lowers(int feature) => targets.unsupportedFeatures & feature != 0;

  /// Whether [css] may need a change for the [targets].
  bool matches(String css) {
    final pattern = _pattern;
    final nesting = _lowers(CssFeature.nesting);
    if (pattern == null && !nesting) return false;
    return (pattern != null && pattern.hasMatch(css)) || _scan(css, nesting: nesting);
  }

  static RegExp? _patternOf(CssTargets targets) {
    // Space and comments.
    const gap = r'(?:\s|/\*[^]*?\*/)*';
    final features = targets.unsupportedFeatures;
    bool lowers(int feature) => features & feature != 0;
    final properties = <String>[];
    final values = <String>[];
    for (final MapEntry(key: name, value: key) in knownDeclarations.entries) {
      if (!targets.prefixes.containsKey(key)) continue;
      switch (key) {
        // Only these values have a prefix.
        case D.width || D.minWidth || D.maxWidth || D.height || D.minHeight || D.maxHeight:
          values.add('$name$gap:${gap}stretch');
        case D.position:
          values.add('$name$gap:${gap}sticky');
        case D.backgroundClip:
          values.add('$name$gap:${gap}text');
        default:
          properties.add(name);
      }
    }
    if (lowers(CssFeature.insetProperty)) properties.add('inset');
    final functions = [
      if (lowers(CssFeature.colorFunctions)) ...['color', 'lab', 'lch', 'oklab', 'oklch'],
      if (lowers(CssFeature.hwb)) 'hwb',
      if (lowers(CssFeature.modernRgbHsl)) ...['rgba?', 'hsla?'],
      if (lowers(CssFeature.gradientDoublePosition |
          CssFeature.gradientInterpolation |
          CssFeature.gradientMidpoints))
        r'[-\w]*gradient',
    ];
    final alternatives = [
      if (properties.isNotEmpty) '(?<![-\\w])(?:${properties.join('|')})$gap:',
      if (values.isNotEmpty) '(?<![-\\w])(?:${values.join('|')})',
      if (functions.isNotEmpty) '(?<![-\\w])(?:${functions.join('|')})\\(',
      if (lowers(CssFeature.hexRgba)) r'#(?:[0-9a-f]{4}|[0-9a-f]{8})(?![-\w])',
      if (lowers(CssFeature.rebeccaPurple)) 'rebeccapurple',
      if (lowers(CssFeature.mediaRange)) '@(?:media|import)[^{;]*[<>=]',
    ];
    return alternatives.isEmpty ? null : RegExp(alternatives.join('|'), caseSensitive: false);
  }

  /// Whether [css] has nested rules, `&` or relative selectors ([nesting]), or
  /// an escape in an identifier, which could hide a name from [_pattern].
  static bool _scan(String css, {required bool nesting}) {
    const slash = 0x2f, star = 0x2a, quote = 0x22, apostrophe = 0x27, backslash = 0x5c, at = 0x40;
    const open = 0x7b, close = 0x7d, semicolon = 0x3b, parenthesis = 0x28, ampersand = 0x26;
    const comma = 0x2c, greater = 0x3e, plus = 0x2b, tilde = 0x7e;
    final length = css.length;
    // Whether each open block is the one of a style rule.
    final blocks = <bool>[];
    var styleRules = 0;
    // The first character of the statement being read, and the last one.
    var first = 0;
    var last = 0;
    for (var i = 0; i < length; i++) {
      final c = css.codeUnitAt(i);
      switch (c) {
        case 0x20 || 0x0a || 0x0d || 0x09 || 0x0c:
          continue;
        case slash when i + 1 < length && css.codeUnitAt(i + 1) == star:
          final end = css.indexOf('*/', i + 2);
          if (end < 0) return false;
          i = end + 1;
          continue;
        case quote || apostrophe:
          for (i++; i < length; i++) {
            final s = css.codeUnitAt(i);
            if (s == backslash) {
              i++;
            } else if (s == c || s == 0x0a) {
              break;
            }
          }
        case backslash:
          if (i + 1 < length && _isHex(css.codeUnitAt(i + 1))) return true;
          i++;
        case parenthesis when i >= 3 && css.substring(i - 3, i).toLowerCase() == 'url':
          // An unquoted URL can have quotes, and what looks like a comment.
          var j = i + 1;
          while (j < length && css.codeUnitAt(j) <= 0x20) {
            j++;
          }
          if (j >= length) return false;
          if (css.codeUnitAt(j) case quote || apostrophe) break;
          final end = css.indexOf(')', j);
          if (end < 0) return false;
          i = end;
        case ampersand when nesting:
          return true;
        case greater || plus || tilde when nesting && (first == 0 || last == comma):
          return true;
        case open:
          if (nesting && styleRules > 0) return true;
          final style = first != at;
          blocks.add(style);
          if (style) styleRules++;
          first = 0;
          continue;
        case close:
          if (blocks.isNotEmpty && blocks.removeLast()) styleRules--;
          first = 0;
          continue;
        case semicolon:
          first = 0;
          continue;
      }
      if (first == 0) first = c;
      last = c;
    }
    return false;
  }

  static bool _isHex(int c) => (c >= 0x30 && c <= 0x39) || (c | 0x20) >= 0x61 && (c | 0x20) <= 0x66;
}
