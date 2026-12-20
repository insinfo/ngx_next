// Ported from angular/packages/compiler/src/directive_matching.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * `SelectorMatcher<T>` callbacks receive the opaque context of type `T` handed to
//   `addSelectables`. The TS "not matcher" is a `SelectorMatcher<null>`; in Dart it is a
//   `SelectorMatcher<Object?>`.
// * The `SelectorRegexp` const enum is kept as integer constants.
// ignore_for_file: constant_identifier_names

final RegExp _SELECTOR_REGEXP = RegExp(
  r'(\:not\()|' // 1: ":not("
  r'(([\.\#]?)[-\w]+)|' // 2: "tag"; 3: "."/"#";
  // "-" should appear first in the regexp below as FF31 parses "[.-\w]" as a range
  // 4: attribute; 5: attribute_string; 6: attribute_value
  r'''(?:\[([-.\w*\\$]+)(?:=(["']?)([^\]"']*)\5)?\])|''' // "[name]", "[name=value]",
  // "[name="value"]",
  // "[name='value']"
  r'(\))|' // 7: ")"
  r'(\s*,\s*)', // 8: ","
);

/// The attribute selectors of AngularDart that Angular does not have
/// (ngcompiler `attribute_matcher.dart`): `[name^=value]`...
final RegExp _attributeOperator = RegExp(r'''\[([-\w]+)([~|^$*])=(["']?)([^\]"']*)\3\]''');

/// Whether the [value] of an attribute matches `[name<operator>=operand]`.
bool _matchesOperator(String operator, String operand, String value) => switch (operator) {
      '~' => value.split(RegExp(r'\s+')).contains(operand),
      '|' => value == operand || value.startsWith('$operand-'),
      '^' => value.startsWith(operand),
      r'$' => value.endsWith(operand),
      _ => value.contains(operand),
    };

/// These offsets should match the match-groups in `_SELECTOR_REGEXP` offsets.
abstract final class _SelectorRegexp {
  static const int NOT = 1;
  static const int TAG = 2;
  static const int PREFIX = 3;
  static const int ATTRIBUTE = 4;
  static const int ATTRIBUTE_VALUE = 6;
  static const int NOT_END = 7;
  static const int SEPARATOR = 8;
}

/// A css selector contains an element name,
/// css classes and attribute/value pairs with the purpose
/// of selecting subsets out of them.
class CssSelector {
  String? element;
  List<String> classNames = <String>[];

  /// The selectors are encoded in pairs where:
  /// - even locations are attribute names
  /// - odd locations are attribute values.
  ///
  /// Example:
  /// Selector: `[key1=value1][key2]` would parse to:
  /// ```
  /// ['key1', 'value1', 'key2', '']
  /// ```
  List<String> attrs = <String>[];
  List<CssSelector> notSelectors = <CssSelector>[];

  /// The `[name^=value]` selectors of AngularDart (see [parse]): the
  /// attribute is also in [attrs], without value.
  List<(String name, String operator, String operand)> attributeOperators = const [];

  /// Whether [element] has the [attributeOperators] of this selector.
  bool matchesOperators(CssSelector element) => attributeOperators.every((o) {
        for (var i = 0; i < element.attrs.length; i += 2) {
          if (element.attrs[i] == o.$1 && _matchesOperator(o.$2, o.$3, element.attrs[i + 1])) return true;
        }
        return false;
      });

  /// Parses [selector]. With [angularDart], attributes can also be selected
  /// with the operators `~=`, `|=`, `^=`, `$=` and `*=`.
  static List<CssSelector> parse(String selector, {bool angularDart = false}) {
    final operators = <(String, String, String)>[];
    if (angularDart) {
      selector = selector.replaceAllMapped(_attributeOperator, (m) {
        // As in ngcompiler, nothing is selected by an empty value, which is
        // then ignored.
        if (m[4]!.isEmpty) return '';
        operators.add((m[1]!, m[2]!, m[4]!.toLowerCase()));
        return '[${m[1]}=$_operatorMark${operators.length - 1}]';
      });
    }
    final results = <CssSelector>[];
    void addResult(List<CssSelector> res, CssSelector cssSel) {
      if (cssSel.notSelectors.isNotEmpty &&
          (cssSel.element == null || cssSel.element!.isEmpty) &&
          cssSel.classNames.isEmpty &&
          cssSel.attrs.isEmpty) {
        cssSel.element = '*';
      }
      res.add(cssSel);
    }

    var cssSelector = CssSelector();
    var current = cssSelector;
    var inNot = false;
    for (final match in _SELECTOR_REGEXP.allMatches(selector)) {
      if (_nonEmpty(match[_SelectorRegexp.NOT])) {
        if (inNot) {
          throw StateError('Nesting :not in a selector is not allowed');
        }
        inNot = true;
        current = CssSelector();
        cssSelector.notSelectors.add(current);
      }
      final tag = match[_SelectorRegexp.TAG];
      if (_nonEmpty(tag)) {
        final prefix = match[_SelectorRegexp.PREFIX];
        if (prefix == '#') {
          // #hash
          current.addAttribute('id', tag!.substring(1));
        } else if (prefix == '.') {
          // Class
          current.addClassName(tag!.substring(1));
        } else {
          // Element
          current.setElement(tag);
        }
      }
      final attribute = match[_SelectorRegexp.ATTRIBUTE];

      if (_nonEmpty(attribute)) {
        final value = match[_SelectorRegexp.ATTRIBUTE_VALUE];
        if (operators.isNotEmpty && value != null && value.startsWith(_operatorMark)) {
          final operator = operators[int.parse(value.substring(_operatorMark.length))];
          current
            ..addAttribute(operator.$1)
            ..attributeOperators = [...current.attributeOperators, operator];
        } else {
          current.addAttribute(current.unescapeAttribute(attribute!), value);
        }
      }
      if (_nonEmpty(match[_SelectorRegexp.NOT_END])) {
        inNot = false;
        current = cssSelector;
      }
      if (_nonEmpty(match[_SelectorRegexp.SEPARATOR])) {
        if (inNot) {
          throw StateError('Multiple selectors in :not are not supported');
        }
        addResult(results, cssSelector);
        cssSelector = current = CssSelector();
      }
    }
    addResult(results, cssSelector);
    return results;
  }

  static const String _operatorMark = 'ngx-operator:';

  /// Unescape `\$` sequences from the CSS attribute selector.
  ///
  /// This is needed because `$` can have a special meaning in CSS selectors,
  /// but we might want to match an attribute that contains `$`.
  /// [MDN web link for more
  /// info](https://developer.mozilla.org/en-US/docs/Web/CSS/Attribute_selectors).
  /// [attr] the attribute to unescape.
  /// Returns the unescaped string.
  String unescapeAttribute(String attr) {
    final result = StringBuffer();
    var escaping = false;
    for (var i = 0; i < attr.length; i++) {
      final char = attr[i];
      if (char == r'\') {
        escaping = true;
        continue;
      }
      if (char == r'$' && !escaping) {
        throw StateError(
          'Error in attribute selector "$attr". '
          r'Unescaped "$" is not supported. Please escape with "\$".',
        );
      }
      escaping = false;
      result.write(char);
    }
    return result.toString();
  }

  /// Escape `$` sequences from the CSS attribute selector.
  ///
  /// This is needed because `$` can have a special meaning in CSS selectors,
  /// with this method we are escaping `$` with `\$'.
  /// [MDN web link for more
  /// info](https://developer.mozilla.org/en-US/docs/Web/CSS/Attribute_selectors).
  /// [attr] the attribute to escape.
  /// Returns the escaped string.
  String escapeAttribute(String attr) {
    return attr.replaceAll(r'\', r'\\').replaceAll(r'$', r'\$');
  }

  bool isElementSelector() {
    return hasElementSelector() &&
        classNames.isEmpty &&
        attrs.isEmpty &&
        notSelectors.isEmpty;
  }

  bool hasElementSelector() {
    return element != null && element!.isNotEmpty;
  }

  void setElement([String? element]) {
    this.element = element;
  }

  List<String> getAttrs() {
    final result = <String>[];
    if (classNames.isNotEmpty) {
      result.addAll(['class', classNames.join(' ')]);
    }
    return [...result, ...attrs];
  }

  void addAttribute(String name, [String? value = '']) {
    attrs.addAll([name, (value != null ? value.toLowerCase() : '')]);
  }

  void addClassName(String name) {
    classNames.add(name.toLowerCase());
  }

  @override
  String toString() {
    final res = StringBuffer(element ?? '');
    for (final klass in classNames) {
      res.write('.$klass');
    }
    for (var i = 0; i < attrs.length; i += 2) {
      final name = escapeAttribute(attrs[i]);
      final value = attrs[i + 1];
      res.write('[$name${value.isNotEmpty ? '=$value' : ''}]');
    }
    for (final (name, operator, operand) in attributeOperators) {
      res.write('[$name$operator=$operand]');
    }
    for (final notSelector in notSelectors) {
      res.write(':not($notSelector)');
    }
    return res.toString();
  }
}

bool _nonEmpty(String? value) => value != null && value.isNotEmpty;

/// Reads a list of CssSelectors and allows to calculate which ones
/// are contained in a given CssSelector.
class SelectorMatcher<T> {
  static SelectorMatcher<Object?> createNotMatcher(
      List<CssSelector> notSelectors) {
    final notMatcher = SelectorMatcher<Object?>();
    notMatcher.addSelectables(notSelectors, null);
    return notMatcher;
  }

  final Map<String, List<SelectorContext<T>>> _elementMap =
      <String, List<SelectorContext<T>>>{};
  final Map<String, SelectorMatcher<T>> _elementPartialMap =
      <String, SelectorMatcher<T>>{};
  final Map<String, List<SelectorContext<T>>> _classMap =
      <String, List<SelectorContext<T>>>{};
  final Map<String, SelectorMatcher<T>> _classPartialMap =
      <String, SelectorMatcher<T>>{};
  final Map<String, Map<String, List<SelectorContext<T>>>> _attrValueMap =
      <String, Map<String, List<SelectorContext<T>>>>{};
  final Map<String, Map<String, SelectorMatcher<T>>> _attrValuePartialMap =
      <String, Map<String, SelectorMatcher<T>>>{};
  final List<SelectorListContext> _listContexts = <SelectorListContext>[];

  void addSelectables(List<CssSelector> cssSelectors, [T? callbackCtxt]) {
    SelectorListContext? listContext;
    if (cssSelectors.length > 1) {
      listContext = SelectorListContext(cssSelectors);
      _listContexts.add(listContext);
    }
    for (var i = 0; i < cssSelectors.length; i++) {
      _addSelectable(cssSelectors[i], callbackCtxt as T, listContext);
    }
  }

  /// Add an object that can be found later on by calling `match`.
  /// [cssSelector] A css selector
  /// [callbackCtxt] An opaque object that will be given to the callback of the `match` function
  void _addSelectable(
    CssSelector cssSelector,
    T callbackCtxt,
    SelectorListContext? listContext,
  ) {
    SelectorMatcher<T> matcher = this;
    final element = cssSelector.element;
    final classNames = cssSelector.classNames;
    final attrs = cssSelector.attrs;
    final selectable =
        SelectorContext<T>(cssSelector, callbackCtxt, listContext);

    if (element != null && element.isNotEmpty) {
      final isTerminal = attrs.isEmpty && classNames.isEmpty;
      if (isTerminal) {
        _addTerminal(matcher._elementMap, element, selectable);
      } else {
        matcher = _addPartial(matcher._elementPartialMap, element);
      }
    }

    for (var i = 0; i < classNames.length; i++) {
      final isTerminal = attrs.isEmpty && i == classNames.length - 1;
      final className = classNames[i];
      if (isTerminal) {
        _addTerminal(matcher._classMap, className, selectable);
      } else {
        matcher = _addPartial(matcher._classPartialMap, className);
      }
    }

    for (var i = 0; i < attrs.length; i += 2) {
      final isTerminal = i == attrs.length - 2;
      final name = attrs[i];
      final value = attrs[i + 1];
      if (isTerminal) {
        final terminalMap = matcher._attrValueMap;
        var terminalValuesMap = terminalMap[name];
        if (terminalValuesMap == null) {
          terminalValuesMap = <String, List<SelectorContext<T>>>{};
          terminalMap[name] = terminalValuesMap;
        }
        _addTerminal(terminalValuesMap, value, selectable);
      } else {
        final partialMap = matcher._attrValuePartialMap;
        var partialValuesMap = partialMap[name];
        if (partialValuesMap == null) {
          partialValuesMap = <String, SelectorMatcher<T>>{};
          partialMap[name] = partialValuesMap;
        }
        matcher = _addPartial(partialValuesMap, value);
      }
    }
  }

  void _addTerminal(
    Map<String, List<SelectorContext<T>>> map,
    String name,
    SelectorContext<T> selectable,
  ) {
    var terminalList = map[name];
    if (terminalList == null) {
      terminalList = <SelectorContext<T>>[];
      map[name] = terminalList;
    }
    terminalList.add(selectable);
  }

  SelectorMatcher<T> _addPartial(
      Map<String, SelectorMatcher<T>> map, String name) {
    var matcher = map[name];
    if (matcher == null) {
      matcher = SelectorMatcher<T>();
      map[name] = matcher;
    }
    return matcher;
  }

  /// Find the objects that have been added via `addSelectable`
  /// whose css selector is contained in the given css selector.
  /// [cssSelector] A css selector
  /// [matchedCallback] This callback will be called with the object handed into `addSelectable`
  /// Returns true if a match was found
  bool match(
    CssSelector cssSelector,
    void Function(CssSelector c, T a)? matchedCallback,
  ) {
    var result = false;
    final element = cssSelector.element;
    final classNames = cssSelector.classNames;
    final attrs = cssSelector.attrs;

    for (var i = 0; i < _listContexts.length; i++) {
      _listContexts[i].alreadyMatched = false;
    }

    result = _matchTerminal(_elementMap, element, cssSelector, matchedCallback) ||
        result;
    result = _matchPartial(
            _elementPartialMap, element, cssSelector, matchedCallback) ||
        result;

    for (var i = 0; i < classNames.length; i++) {
      final className = classNames[i];
      result =
          _matchTerminal(_classMap, className, cssSelector, matchedCallback) ||
              result;
      result = _matchPartial(
              _classPartialMap, className, cssSelector, matchedCallback) ||
          result;
    }

    for (var i = 0; i < attrs.length; i += 2) {
      final name = attrs[i];
      final value = attrs[i + 1];

      final terminalValuesMap = _attrValueMap[name];
      if (value.isNotEmpty) {
        result = _matchTerminal(
                terminalValuesMap, '', cssSelector, matchedCallback) ||
            result;
      }
      result = _matchTerminal(
              terminalValuesMap, value, cssSelector, matchedCallback) ||
          result;

      final partialValuesMap = _attrValuePartialMap[name];
      if (value.isNotEmpty) {
        result =
            _matchPartial(partialValuesMap, '', cssSelector, matchedCallback) ||
                result;
      }
      result = _matchPartial(
              partialValuesMap, value, cssSelector, matchedCallback) ||
          result;
    }
    return result;
  }

  /// @internal
  bool _matchTerminal(
    Map<String, List<SelectorContext<T>>>? map,
    String? name,
    CssSelector cssSelector,
    void Function(CssSelector c, T a)? matchedCallback,
  ) {
    if (map == null || name == null) {
      return false;
    }

    var selectables = map[name] ?? <SelectorContext<T>>[];
    final starSelectables = map['*'];
    if (starSelectables != null) {
      selectables = [...selectables, ...starSelectables];
    }
    if (selectables.isEmpty) {
      return false;
    }
    var result = false;
    for (var i = 0; i < selectables.length; i++) {
      final selectable = selectables[i];
      result = selectable.finalize(cssSelector, matchedCallback) || result;
    }
    return result;
  }

  /// @internal
  bool _matchPartial(
    Map<String, SelectorMatcher<T>>? map,
    String? name,
    CssSelector cssSelector,
    void Function(CssSelector c, T a)? matchedCallback,
  ) {
    if (map == null || name == null) {
      return false;
    }

    final nestedSelector = map[name];
    if (nestedSelector == null) {
      return false;
    }
    // TODO(perf): get rid of recursion and measure again
    // TODO(perf): don't pass the whole selector into the recursion,
    // but only the not processed parts
    return nestedSelector.match(cssSelector, matchedCallback);
  }
}

class SelectorListContext {
  SelectorListContext(this.selectors);

  bool alreadyMatched = false;
  List<CssSelector> selectors;
}

// Store context to pass back selector and context when a selector is matched
class SelectorContext<T> {
  SelectorContext(this.selector, this.cbContext, this.listContext)
      : notSelectors = selector.notSelectors;

  List<CssSelector> notSelectors;
  CssSelector selector;
  T cbContext;
  SelectorListContext? listContext;

  bool finalize(
    CssSelector cssSelector,
    void Function(CssSelector c, T a)? callback,
  ) {
    if (selector.attributeOperators.isNotEmpty && !selector.matchesOperators(cssSelector)) return false;
    var result = true;
    final listContext = this.listContext;
    if (notSelectors.isNotEmpty &&
        (listContext == null || !listContext.alreadyMatched)) {
      final notMatcher = SelectorMatcher.createNotMatcher(notSelectors);
      result = !notMatcher.match(cssSelector, null);
    }
    if (result &&
        callback != null &&
        (listContext == null || !listContext.alreadyMatched)) {
      if (listContext != null) {
        listContext.alreadyMatched = true;
      }
      callback(selector, cbContext);
    }
    return result;
  }
}

/// Matches template nodes against a registry keyed by tag name. Currently used to match
/// foreign components (`foreignImports`) by their tag name.
class SelectorlessMatcher<T> {
  SelectorlessMatcher(this._registry);

  final Map<String, List<T>> _registry;

  List<T> match(String name) {
    return _registry.containsKey(name) ? _registry[name]! : <T>[];
  }
}
