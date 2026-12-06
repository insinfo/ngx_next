// [AnimationDom] over the server DOM (`SNode`), used outside the browser:
// on the server (where animations run with the noop driver) and by VM tests
// of the animation engine (MockAnimationDriver).
import '../../../platform/server/dom.dart';
import 'animation_dom.dart';
import 'web_animations/animatable_props_set.dart';

class ServerAnimationDom extends AnimationDom {
  const ServerAnimationDom();

  static final Map<String, Expando<Object>> _data = {};

  @override
  bool isElementNode(Object? node) => node is SElement;

  @override
  Object? parentNode(Object node) => node is SNode ? node.parent : null;

  @override
  bool isDocumentElement(Object node) => node is SElement && node.parent is SDocument;

  @override
  Object? bodyOf(Object document) => document is SDocument ? document.body : null;

  @override
  List<Object> querySelectorAll(Object element, String selector) {
    if (element is! SParentNode) return const [];
    final groups = _parseSelectorList(selector);
    return [
      for (final e in element.descendants)
        if (groups.any((g) => g.matches(e, element))) e,
    ];
  }

  @override
  Object? querySelector(Object element, String selector) {
    if (element is! SParentNode) return null;
    final groups = _parseSelectorList(selector);
    for (final e in element.descendants) {
      if (groups.any((g) => g.matches(e, element))) return e;
    }
    return null;
  }

  @override
  int childElementCount(Object element) {
    if (element is! SParentNode) return 0;
    var n = 0;
    for (final c in element.children) {
      if (c is SElement) n++;
    }
    return n;
  }

  @override
  bool hasClass(Object element, String className) =>
      element is SElement && element.classList.contains(className);

  @override
  void addClass(Object element, String className) {
    if (element is SElement) element.addClass(className);
  }

  @override
  void removeClass(Object element, String className) {
    if (element is SElement) element.removeClass(className);
  }

  @override
  String getStyle(Object element, String camelProp) =>
      element is SElement ? element.getStyle(_camelCaseToDashCase(camelProp)) ?? '' : '';

  @override
  void setStyle(Object element, String camelProp, String value) {
    if (element is! SElement) return;
    final prop = _camelCaseToDashCase(camelProp);
    if (value.isEmpty) {
      element.removeStyle(prop);
    } else {
      element.setStyle(prop, value);
    }
  }

  /// There is no style cascade on the server: the inline style, if any.
  @override
  String computeStyle(Object element, String prop) => getStyle(element, prop);

  @override
  bool validateStyleProperty(String prop) {
    // Webkit is the only vendor prefix the browser check lets through.
    if (prop.length > 6 && prop.substring(1, 6) == 'ebkit') return true;
    final dash = _camelCaseToDashCase(prop);
    return animatablePropSet.contains(dash) || _nonAnimatableProperties.contains(dash);
  }

  @override
  Object? getData(Object node, String key) => _data[key]?[node];

  @override
  void setData(Object node, String key, Object? value) {
    (_data[key] ??= Expando<Object>(key))[node] = value;
  }
}

/// Angular's `camelCaseToDashCase`: `/([a-z])([A-Z])/g` → `$1-$2`, lowercased.
String _camelCaseToDashCase(String input) => input
    .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]}-${m[2]}')
    .toLowerCase();

/// CSS properties that exist in browsers but are not animatable, so that
/// [ServerAnimationDom.validateStyleProperty] accepts what
/// `prop in document.body.style` accepts.
const Set<String> _nonAnimatableProperties = {
  'all', 'animation', 'animation-composition', 'animation-delay', 'animation-direction', //
  'animation-duration', 'animation-fill-mode', 'animation-iteration-count', 'animation-name',
  'animation-play-state', 'animation-timing-function', 'appearance', 'backface-visibility',
  'background-attachment', 'background-blend-mode', 'background-clip', 'background-image',
  'background-origin', 'background-repeat', 'border-collapse', 'border-image-repeat',
  'border-image-source', 'box-decoration-break', 'box-sizing', 'break-after', 'break-before',
  'break-inside', 'caption-side', 'clear', 'color-scheme', 'column-fill', 'column-span', 'contain',
  'content', 'content-visibility', 'counter-increment', 'counter-reset', 'counter-set', 'cursor',
  'direction', 'display', 'empty-cells', 'flex-direction', 'flex-flow', 'flex-wrap', 'float',
  'font-feature-settings', 'font-kerning', 'font-language-override', 'font-optical-sizing',
  'font-synthesis', 'font-variant', 'font-variant-caps', 'font-variant-east-asian',
  'font-variant-ligatures', 'font-variant-numeric', 'font-variant-position', 'forced-color-adjust',
  'grid-auto-flow', 'hyphens', 'image-orientation', 'image-rendering', 'inset', 'isolation',
  'justify-content', 'justify-items', 'justify-self', 'align-content', 'align-items', 'align-self',
  'line-break', 'list-style', 'list-style-image', 'list-style-position', 'list-style-type',
  'mix-blend-mode', 'object-fit', 'overflow', 'overflow-anchor', 'overflow-wrap', 'overflow-x',
  'overflow-y', 'overscroll-behavior', 'overscroll-behavior-x', 'overscroll-behavior-y',
  'page-break-after', 'page-break-before', 'page-break-inside', 'pointer-events', 'position',
  'print-color-adjust', 'quotes', 'resize', 'ruby-position', 'scroll-behavior', 'scroll-snap-align',
  'scroll-snap-stop', 'scroll-snap-type', 'table-layout', 'text-align', 'text-align-last',
  'text-combine-upright', 'text-decoration-line', 'text-decoration-skip-ink', 'text-decoration-style',
  'text-justify', 'text-orientation', 'text-overflow', 'text-rendering', 'text-transform',
  'text-underline-position', 'touch-action', 'transform-box', 'transform-style', 'transition',
  'transition-behavior', 'transition-delay', 'transition-duration', 'transition-property',
  'transition-timing-function', 'unicode-bidi', 'user-select', 'white-space', 'will-change',
  'word-break', 'writing-mode',
};

/// A complex selector: compounds joined by descendant (` `) or child (`>`)
/// combinators. Supports what the animation engine and its users query
/// (`.ng-trigger`, `.ng-enter, .ng-leave`, `.list .item`, `div > p`).
class _ComplexSelector {
  _ComplexSelector(this.compounds, this.childCombinator);

  /// Compounds, left to right.
  final List<SimpleSelector> compounds;

  /// `childCombinator[i]`: compounds `i` and `i + 1` are joined by `>`.
  final List<bool> childCombinator;

  bool matches(SElement e, SParentNode scope) => _matchesFrom(e, compounds.length - 1);

  bool _matchesFrom(SElement e, int index) {
    if (!compounds[index].matches(e)) return false;
    if (index == 0) return true;
    if (childCombinator[index - 1]) {
      final p = e.parent;
      return p is SElement && _matchesFrom(p, index - 1);
    }
    for (var p = e.parent; p is SElement; p = p.parent) {
      if (_matchesFrom(p, index - 1)) return true;
    }
    return false;
  }
}

final Map<String, List<_ComplexSelector>> _selectorCache = {};

List<_ComplexSelector> _parseSelectorList(String selector) => _selectorCache[selector] ??= [
      for (final part in _splitTopLevel(selector, ','))
        if (part.trim().isNotEmpty) _parseComplex(part.trim()),
    ];

_ComplexSelector _parseComplex(String selector) {
  final compounds = <SimpleSelector>[];
  final child = <bool>[];
  var pendingChild = false;
  for (final token in _splitTopLevel(selector.replaceAll('>', ' > '), ' ')) {
    if (token.isEmpty) continue;
    if (token == '>') {
      pendingChild = true;
      continue;
    }
    if (compounds.isNotEmpty) child.add(pendingChild);
    pendingChild = false;
    compounds.add(SimpleSelector.parse(token));
  }
  if (compounds.isEmpty) compounds.add(SimpleSelector.parse('*'));
  return _ComplexSelector(compounds, child);
}

/// Splits [s] on [separator] outside of `[...]` and quotes.
List<String> _splitTopLevel(String s, String separator) {
  final out = <String>[];
  var depth = 0;
  String? quote;
  var start = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == quote) quote = null;
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == '[') {
      depth++;
    } else if (c == ']') {
      depth--;
    } else if (c == separator && depth == 0) {
      out.add(s.substring(start, i));
      start = i + 1;
    }
  }
  out.add(s.substring(start));
  return out;
}
