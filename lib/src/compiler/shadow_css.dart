// Ported from angular/packages/compiler/src/shadow_css.ts
// (plus `encapsulateStyle` / `COMPONENT_VARIABLE` / `HOST_ATTR` / `CONTENT_ATTR`
// from angular/packages/compiler/src/render3/view/compiler.ts and
// `namespaceCssVariable` from angular/packages/compiler/src/util.ts).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Porting notes (JS -> Dart semantics, all of them preserve byte-identical output):
//  - Every RegExp is a top-level `final` (compiled once). JS flags map to
//    `multiLine` (m) / `caseSensitive: false` (i). The Dart VM regexp engine is
//    irregexp (ECMAScript semantics for `\s`, `.`, backreferences, lookarounds),
//    and dart2js uses the JS engine directly.
//  - `str.replace(globalRe, fn)` -> `replaceAllMapped`; `str.replace(re, fn)`
//    (non-global) -> `replaceFirstMapped`; unmatched groups are `null` in Dart
//    (`undefined` in JS) and are handled explicitly where JS relied on defaults.
//  - Stateful `lastIndex` usage (`exec` loops, `test` on global regexps) is
//    replaced by explicit start offsets / stateless `hasMatch`.
//  - JS `String.prototype.trim`, `slice`, `substring` and `split` have subtly
//    different edge-case semantics from Dart's; small helpers (`_jsTrim`,
//    `_jsSlice`, `_jsSubstringFrom`, `_jsSplit`) reproduce the JS behaviour.
//  - JS string replacement patterns (`$&`, `$1`, `$$`, ...) are reproduced by
//    `_jsReplaceAll` / `_jsReplaceFirstString` where the replacement string is
//    not a compile-time constant.
//  - Quadratic string building (`escapeInStrings`) uses a `StringBuffer`.
//
// ignore_for_file: constant_identifier_names

import 'chars.dart' as chars;

/// The following set contains all keywords that can be used in the animation css shorthand
/// property and is used during the scoping of keyframes to make sure such keywords
/// are not modified.
const Set<String> _animationKeywords = <String>{
  // global values
  'inherit',
  'initial',
  'revert',
  'unset',
  // animation-direction
  'alternate',
  'alternate-reverse',
  'normal',
  'reverse',
  // animation-fill-mode
  'backwards',
  'both',
  'forwards',
  'none',
  // animation-play-state
  'paused',
  'running',
  // animation-timing-function
  'ease',
  'ease-in',
  'ease-in-out',
  'ease-out',
  'linear',
  'step-start',
  'step-end',
  // `steps()` function
  'end',
  'jump-both',
  'jump-end',
  'jump-none',
  'jump-start',
  'start',
};

/// The following array contains all of the CSS at-rule identifiers which are scoped.
const List<String> _scopedAtRuleIdentifiers = <String>[
  '@media',
  '@supports',
  '@document',
  '@layer',
  '@container',
  '@scope',
  '@starting-style',
];

// -----------------------------------------------------------------------------
// Emulated view encapsulation helpers (render3/view/compiler.ts)
// -----------------------------------------------------------------------------

/// Placeholder for the component id inside the encapsulation attributes.
const String COMPONENT_VARIABLE = '%COMP%';

/// Attribute added to the host element of a component using emulated encapsulation.
const String HOST_ATTR = '_nghost-$COMPONENT_VARIABLE';

/// Attribute added to every element inside the template of a component using
/// emulated encapsulation.
const String CONTENT_ATTR = '_ngcontent-$COMPONENT_VARIABLE';

/// Shims every style in [styles] with the given [selector] / [hostSelector].
///
/// Port of the (module-private) `compileStyles` helper of
/// `render3/view/compiler.ts`; a single [ShadowCss] instance is shared, exactly
/// like upstream.
List<String> compileStyles(
  List<String> styles,
  String selector,
  String hostSelector, {
  bool scopeKeyframes = true,
}) {
  final shadowCss = ShadowCss(scopeKeyframes: scopeKeyframes);
  return <String>[
    for (final style in styles)
      shadowCss.shimCssText(style, selector, hostSelector),
  ];
}

/// Encapsulates a CSS stylesheet with emulated view encapsulation.
/// This allows a stylesheet to be used with an Angular component that
/// is using the `ViewEncapsulation.Emulated` mode.
///
/// [style] is the content of a CSS stylesheet. [componentIdentifier] is the
/// identifier to use within the CSS rules (when `null` or empty the
/// `%COMP%` placeholder is kept).
///
/// Returns the encapsulated content for the style.
String encapsulateStyle(String style, [String? componentIdentifier]) {
  final shadowCss = ShadowCss();
  final hasId = componentIdentifier != null && componentIdentifier.isNotEmpty;
  final selector = hasId
      ? _jsReplaceFirstString(
          CONTENT_ATTR, COMPONENT_VARIABLE, componentIdentifier)
      : CONTENT_ATTR;
  final hostSelector = hasId
      ? _jsReplaceFirstString(
          HOST_ATTR, COMPONENT_VARIABLE, componentIdentifier)
      : HOST_ATTR;
  return shadowCss.shimCssText(style, selector, hostSelector);
}

/*
 * The following class has its origin from a port of shadowCSS from webcomponents.js to TypeScript.
 * It has since diverge in many ways to tailor Angular's needs.
 *
 * Source:
 * https://github.com/webcomponents/webcomponentsjs/blob/4efecd7e0e/src/ShadowCSS/ShadowCSS.js
 *
 * The original file level comment is reproduced below
 */

/*
  This is a limited shim for ShadowDOM css styling.
  https://dvcs.w3.org/hg/webcomponents/raw-file/tip/spec/shadow/index.html#styles

  The intention here is to support only the styling features which can be
  relatively simply implemented. The goal is to allow users to avoid the
  most obvious pitfalls and do so without compromising performance significantly.
  For ShadowDOM styling that's not covered here, a set of best practices
  can be provided that should allow users to accomplish more complex styling.

  The following is a list of specific ShadowDOM styling features and a brief
  discussion of the approach used to shim.

  Shimmed features:

  * :host, :host-context: ShadowDOM allows styling of the shadowRoot's host
  element using the :host rule. To shim this feature, the :host styles are
  reformatted and prefixed with a given scope name and promoted to a
  document level stylesheet.
  For example, given a scope name of .foo, a rule like this:

    :host {
        background: red;
      }
    }

  becomes:

    .foo {
      background: red;
    }

  * encapsulation: Styles defined within ShadowDOM, apply only to
  dom inside the ShadowDOM.
  The selectors are scoped by adding an attribute selector suffix to each
  simple selector that contains the host element tag name. Each element
  in the element's ShadowDOM template is also given the scope attribute.
  Thus, these rules match only elements that have the scope attribute.
  For example, given a scope name of x-foo, a rule like this:

    div {
      font-weight: bold;
    }

  becomes:

    div[x-foo] {
      font-weight: bold;
    }

  Note that elements that are dynamically added to a scope must have the scope
  selector added to them manually.

  * upper/lower bound encapsulation: Styles which are defined outside a
  shadowRoot should not cross the ShadowDOM boundary and should not apply
  inside a shadowRoot.

  This styling behavior is not emulated. Some possible ways to do this that
  were rejected due to complexity and/or performance concerns include: (1) reset
  every possible property for every possible selector for a given scope name;
  (2) re-implement css in javascript.

  As an alternative, users should make sure to use selectors
  specific to the scope in which they are working.

  * ::distributed: This behavior is not emulated. It's often not necessary
  to style the contents of a specific insertion point and instead, descendants
  of the host element can be styled selectively. Users can also create an
  extra node around an insertion point and style that node's contents
  via descendent selectors. For example, with a shadowRoot like this:

    <style>
      ::content(div) {
        background: red;
      }
    </style>
    <content></content>

  could become:

    <style>
      / *@polyfill .content-container div * /
      ::content(div) {
        background: red;
      }
    </style>
    <div class="content-container">
      <content></content>
    </div>

  Note the use of @polyfill in the comment above a ShadowDOM specific style
  declaration. This is a directive to the styling shim to use the selector
  in comments in lieu of the next selector when running under polyfill.
*/
class ShadowCss {
  /// With [scopeKeyframes] false, the names of `@keyframes` are left as they
  /// are (AngularDart, as Angular before v15).
  ShadowCss({this.scopeKeyframes = true});

  final bool scopeKeyframes;

  /*
   * Shim some cssText with the given selector. Returns cssText that can be included in the document
   *
   * The selector is the attribute added to all elements inside the host,
   * The hostSelector is the attribute added to the host itself.
   */
  String shimCssText(String cssText, String selector,
      [String hostSelector = '']) {
    // **NOTE**: Do not strip comments as this will cause component sourcemaps to break
    // due to shift in lines.

    // Collect comments and replace them with a placeholder, this is done to avoid complicating
    // the rule parsing RegExp and keep it safer.
    final comments = <String>[];
    cssText = cssText.replaceAllMapped(_commentRe, (m) {
      final comment = m[0]!;
      if (_commentWithHashRe.hasMatch(comment)) {
        comments.add(comment);
      } else {
        // Replace non hash comments with empty lines.
        // This is done so that we do not leak any sensitive data in comments.
        final newLines = StringBuffer();
        for (final nl in _newLinesRe.allMatches(comment)) {
          newLines.write(nl[0]);
        }
        comments.add(newLines.toString());
      }

      return _COMMENT_PLACEHOLDER;
    });

    final scopedCssText = _scopeCssText(cssText, selector, hostSelector);
    // Add back comments at the original position.
    var commentIdx = 0;
    return scopedCssText.replaceAllMapped(_commentWithHashPlaceHolderRe, (_) {
      final i = commentIdx++;
      // JS parity: `comments[commentIdx++]` yields `undefined` (stringified as
      // "undefined") when the source contained a literal `%COMMENT%`.
      return i < comments.length ? comments[i] : 'undefined';
    });
  }

  /// Process styles to add scope to keyframes.
  ///
  /// Modify both the names of the keyframes defined in the component styles and also the css
  /// animation rules using them.
  ///
  /// Animation rules using keyframes defined elsewhere are not modified to allow for globally
  /// defined keyframes.
  ///
  /// For example, we convert this css:
  ///
  /// ```scss
  /// .box {
  ///   animation: box-animation 1s forwards;
  /// }
  ///
  /// @keyframes box-animation {
  ///   to {
  ///     background-color: green;
  ///   }
  /// }
  /// ```
  ///
  /// to this:
  ///
  /// ```scss
  /// .box {
  ///   animation: scopeName_box-animation 1s forwards;
  /// }
  ///
  /// @keyframes scopeName_box-animation {
  ///   to {
  ///     background-color: green;
  ///   }
  /// }
  /// ```
  String _scopeKeyframesRelatedCss(String cssText, String scopeSelector) {
    final unscopedKeyframesSet = <String>{};
    final scopedKeyframesCssText = processRules(
      cssText,
      (rule) => _scopeLocalKeyframeDeclarations(
          rule, scopeSelector, unscopedKeyframesSet),
    );
    return processRules(
      scopedKeyframesCssText,
      (rule) => _scopeAnimationRule(rule, scopeSelector, unscopedKeyframesSet),
    );
  }

  /// Scopes local keyframes names, returning the updated css rule and it also
  /// adds the original keyframe name to a provided set to collect all keyframes names
  /// so that it can later be used to scope the animation rules.
  ///
  /// For example, it takes a rule such as `@keyframes box-animation {...}` and
  /// returns `@keyframes scopeName_box-animation {...}`; as a side effect it
  /// adds "box-animation" to the [unscopedKeyframesSet] set.
  CssRule _scopeLocalKeyframeDeclarations(
    CssRule rule,
    String scopeSelector,
    Set<String> unscopedKeyframesSet,
  ) {
    return CssRule(
      rule.selector.replaceFirstMapped(_keyframesDeclarationRe, (m) {
        final start = m[1]!;
        final quote = m[2]!;
        final keyframeName = m[3]!;
        final endSpaces = m[4]!;
        unscopedKeyframesSet.add(_unescapeQuotes(keyframeName, quote));
        return '$start$quote${scopeSelector}_$keyframeName$quote$endSpaces';
      }),
      rule.content,
      rule.isBlock,
    );
  }

  /// Function used to scope a keyframes name (obtained from an animation declaration)
  /// using an existing set of unscopedKeyframes names to discern if the scoping needs to be
  /// performed (keyframes names of keyframes not defined in the component's css need not to be
  /// scoped).
  String _scopeAnimationKeyframe(
    String keyframe,
    String scopeSelector,
    Set<String> unscopedKeyframesSet,
  ) {
    return keyframe.replaceFirstMapped(_animationKeyframeRe, (m) {
      final spaces1 = m[1]!;
      final quote = m[2]!;
      var name = m[3]!;
      final spaces2 = m[4]!;
      name =
          '${unscopedKeyframesSet.contains(_unescapeQuotes(name, quote)) ? '${scopeSelector}_' : ''}'
          '$name';
      return '$spaces1$quote$name$quote$spaces2';
    });
  }

  /// Scope an animation rule so that the keyframes mentioned in such rule
  /// are scoped if defined in the component's css and left untouched otherwise.
  ///
  /// It can scope values of both the 'animation' and 'animation-name' properties.
  CssRule _scopeAnimationRule(
    CssRule rule,
    String scopeSelector,
    Set<String> unscopedKeyframesSet,
  ) {
    var content = rule.content.replaceAllMapped(_animationShorthandRe, (m) {
      final start = m[1]!;
      final animationDeclarations = m[2]!;
      return start +
          animationDeclarations.replaceAllMapped(
            _animationDeclarationKeyframesRe,
            (k) {
              final original = k[0]!;
              final leadingSpaces = k[1]!;
              final quote = k[2] ?? '';
              final quotedName = k[3];
              final nonQuotedName = k[4];
              if (quotedName != null && quotedName.isNotEmpty) {
                return '$leadingSpaces${_scopeAnimationKeyframe(
                  '$quote$quotedName$quote',
                  scopeSelector,
                  unscopedKeyframesSet,
                )}';
              } else {
                return _animationKeywords.contains(nonQuotedName)
                    ? original
                    : '$leadingSpaces${_scopeAnimationKeyframe(
                        nonQuotedName!,
                        scopeSelector,
                        unscopedKeyframesSet,
                      )}';
              }
            },
          );
    });
    content = content.replaceAllMapped(_animationNameRe, (m) {
      final start = m[1]!;
      final commaSeparatedKeyframes = m[2]!;
      return '$start${commaSeparatedKeyframes.split(',').map((keyframe) => _scopeAnimationKeyframe(keyframe, scopeSelector, unscopedKeyframesSet)).join(',')}';
    });
    return CssRule(rule.selector, content, rule.isBlock);
  }

  /* Ensure styles are scoped. Pseudo-scoping takes a rule like:
   *
   *  .foo {... }
   *
   *  and converts this to
   *
   *  scopeName .foo { ... }
   */
  String _scopeCssText(
      String cssText, String scopeSelector, String hostSelector) {
    // replace :host and :host-context with -shadowcsshost and -shadowcsshostcontext respectively
    cssText = _insertPolyfillHostInCssText(cssText);
    cssText = _convertColonHost(cssText);
    cssText = _convertColonHostContext(cssText);
    if (scopeSelector.isNotEmpty) {
      if (scopeKeyframes) cssText = _scopeKeyframesRelatedCss(cssText, scopeSelector);
      cssText = _scopeSelectors(cssText, scopeSelector, hostSelector);
    }
    return _jsTrim(cssText);
  }

  /*
   * convert a rule like :host(.foo) > .bar { }
   *
   * to
   *
   * .foo<scopeName> > .bar
   */
  String _convertColonHost(String cssText) {
    return cssText.replaceAllMapped(_cssColonHostRe, (m) {
      final hostSelectors = m[1];
      final otherSelectors = m[2]!;
      if (hostSelectors != null && hostSelectors.isNotEmpty) {
        final parts = _splitOnTopLevelCommas(hostSelectors, true);
        if (parts.length > 1) {
          return ':host($hostSelectors)$otherSelectors';
        }
        final trimmedHostSelector = _jsTrim(parts[0]);
        if (trimmedHostSelector.isNotEmpty) {
          return _polyfillHostNoCombinator +
              trimmedHostSelector.replaceFirst(_polyfillHost, '') +
              otherSelectors;
        }
      }
      return _polyfillHostNoCombinator + otherSelectors;
    });
  }

  /// Splits a string on top-level commas (commas that are not inside parentheses).
  /// Returns each part of the string between top-level commas. Terminates if an extra closing
  /// paren is found (when [returnOnClosingParen] is `true`).
  ///
  /// (Upstream this is a generator; every call site consumes it fully, so a
  /// list is equivalent.)
  List<String> _splitOnTopLevelCommas(String text, bool returnOnClosingParen) {
    final result = <String>[];
    final length = text.length;
    var parens = 0;
    var prev = 0;

    for (var i = 0; i < length; i++) {
      final charCode = text.codeUnitAt(i);

      if (charCode == chars.$LPAREN) {
        parens++;
      } else if (charCode == chars.$RPAREN) {
        parens--;
        if (parens < 0 && returnOnClosingParen) {
          // Found an extra closing paren.
          result.add(text.substring(prev, i));
          return result;
        }
      } else if (charCode == chars.$COMMA && parens == 0) {
        // Found a top-level comma, yield the current chunk
        result.add(text.substring(prev, i));
        prev = i + 1;
      }
    }

    // Yield the final chunk
    result.add(text.substring(prev));
    return result;
  }

  /*
   * convert a rule like :host-context(.foo) > .bar { }
   *
   * to
   *
   * .foo<scopeName> > .bar, .foo <scopeName> > .bar { }
   *
   * and
   *
   * :host-context(.foo:host) .bar { ... }
   *
   * to
   *
   * .foo<scopeName> .bar { ... }
   */
  String _convertColonHostContext(String cssText) {
    // Splits up the selectors on their top-level commas, processes the :host-context in them
    // individually and stitches them back together. This ensures that individual selectors don't
    // affect each other.
    final results = StringBuffer();
    var first = true;
    for (final part in _splitOnTopLevelCommas(cssText, false)) {
      if (!first) results.write(',');
      first = false;
      results.write(_convertColonHostContextInSelectorPart(part));
    }
    return results.toString();
  }

  String _convertColonHostContextInSelectorPart(String cssText) {
    return cssText.replaceAllMapped(_cssColonHostContextReGlobal, (m) {
      var selectorText = m[0]!;
      final pseudoPrefix = m[1] ?? '';
      // We have captured a selector that contains a `:host-context` rule.

      // For backward compatibility `:host-context` may contain a comma separated list of selectors.
      // Each context selector group will contain a list of host-context selectors that must match
      // an ancestor of the host.
      // (Normally `contextSelectorGroups` will only contain a single array of context selectors.)
      final contextSelectorGroups = <List<String>>[<String>[]];

      // There may be more than `:host-context` in this selector so `selectorText` could look like:
      // `:host-context(.one):host-context(.two)`.
      // Loop until every :host-context in the compound selector has been processed.
      var startIndex = selectorText.indexOf(_polyfillHostContext);
      while (startIndex != -1) {
        final afterPrefix =
            selectorText.substring(startIndex + _polyfillHostContext.length);

        if (afterPrefix.isEmpty || afterPrefix.codeUnitAt(0) != chars.$LPAREN) {
          // Edge case of :host-context with no parens (e.g. `:host-context .inner`)
          selectorText = afterPrefix;
          startIndex = selectorText.indexOf(_polyfillHostContext);
          continue;
        }

        // Extract comma-separated selectors between the parentheses
        final newContextSelectors = <String>[];
        var endIndex = 0; // Index of the closing paren of the :host-context()
        for (final selector
            in _splitOnTopLevelCommas(afterPrefix.substring(1), true)) {
          endIndex = endIndex + selector.length + 1;
          final trimmed = _jsTrim(selector);
          if (trimmed.isNotEmpty) {
            newContextSelectors.add(trimmed);
          }
        }

        // We must duplicate the current selector group for each of these new selectors.
        // For example if the current groups are:
        // ```
        // [
        //   ['a', 'b', 'c'],
        //   ['x', 'y', 'z'],
        // ]
        // ```
        // And we have a new set of comma separated selectors: `:host-context(m,n)` then the new
        // groups are:
        // ```
        // [
        //   ['a', 'b', 'c', 'm'],
        //   ['x', 'y', 'z', 'm'],
        //   ['a', 'b', 'c', 'n'],
        //   ['x', 'y', 'z', 'n'],
        // ]
        // ```
        final contextSelectorGroupsLength = contextSelectorGroups.length;
        repeatGroups(contextSelectorGroups, newContextSelectors.length);
        for (var i = 0; i < newContextSelectors.length; i++) {
          for (var j = 0; j < contextSelectorGroupsLength; j++) {
            contextSelectorGroups[j + i * contextSelectorGroupsLength]
                .add(newContextSelectors[i]);
          }
        }

        // Update the `selectorText` and see repeat to see if there are more `:host-context`s.
        selectorText = _jsSubstringFrom(afterPrefix, endIndex + 1);
        startIndex = selectorText.indexOf(_polyfillHostContext);
      }

      // The context selectors now must be combined with each other to capture all the possible
      // selectors that `:host-context` can match. See `_combineHostContextSelectors()` for more
      // info about how this is done.
      return contextSelectorGroups
          .map((contextSelectors) => _combineHostContextSelectors(
              contextSelectors, selectorText, pseudoPrefix))
          .join(', ');
    });
  }

  // change a selector like 'div' to 'name div'
  String _scopeSelectors(
      String cssText, String scopeSelector, String hostSelector) {
    return processRules(cssText, (CssRule rule) {
      var selector = rule.selector;
      var content = rule.content;
      if (!rule.selector.startsWith('@')) {
        if (rule.isBlock) {
          final selectorParts = _jsSplit(selector, _selectorSplitRe);
          final containsDeep =
              selectorParts.any((part) => _shadowDeepSelectorRe.hasMatch(part));

          selector = _scopeSelector(
            selector,
            scopeSelector,
            hostSelector,
            isParentSelector: true,
          );

          content =
              // Only recurse into content if there might be any child blocks.
              // TODO: support something like `.parent { ::ng-deep { .child {} } }`
              !containsDeep && rule.content.contains('{')
                  ? _scopeSelectors(rule.content, scopeSelector, hostSelector)
                  : _stripScopingSelectors(rule.content);
        }
      } else if (_scopedAtRuleIdentifiers
          .any((atRule) => rule.selector.startsWith(atRule))) {
        content = _scopeSelectors(rule.content, scopeSelector, hostSelector);
      } else if (rule.selector.startsWith('@font-face') ||
          rule.selector.startsWith('@page')) {
        content = _stripScopingSelectors(rule.content);
      }
      return CssRule(selector, content, rule.isBlock);
    });
  }

  /// Handle a css text that is within a rule that should not contain scope selectors by simply
  /// removing them! An example of such a rule is `@font-face`.
  ///
  /// `@font-face` rules cannot contain nested selectors. Nor can they be nested under a selector.
  /// Normally this would be a syntax error by the author of the styles. But in some rare cases, such
  /// as importing styles from a library, and applying `:host ::ng-deep` to the imported styles, we
  /// can end up with broken css if the imported styles happen to contain @font-face rules.
  ///
  /// For example:
  ///
  /// ```
  /// :host ::ng-deep {
  ///   import 'some/lib/containing/font-face';
  /// }
  /// ```
  ///
  /// Similar logic applies to `@page` rules which can contain a particular set of properties,
  /// as well as some specific at-rules. Since they can't be encapsulated, we have to strip
  /// any scoping selectors from them. For more information: https://www.w3.org/TR/css-page-3
  String _stripScopingSelectors(String cssText) {
    return processRules(cssText, (rule) {
      final selector = rule.selector
          .replaceAll(_shadowDeepSelectors, ' ')
          .replaceFirst(_polyfillHostNoCombinatorRe, ' ');
      return CssRule(selector, rule.content, rule.isBlock);
    });
  }

  _SafeSelector? _safeSelector;
  bool? _shouldScopeIndicator;

  // `isParentSelector` is used to distinguish the selectors which are coming from
  // the initial selector string and any nested selectors, parsed recursively,
  // for example `selector = 'a:where(.one)'` could be the parent, while recursive call
  // would have `selector = '.one'`.
  String _scopeSelector(
    String selector,
    String scopeSelector,
    String hostSelector, {
    bool isParentSelector = false,
  }) {
    final result = StringBuffer();
    var firstPart = true;
    for (final part in _jsSplit(selector, _selectorSplitRe)) {
      final deepParts = _jsSplit(part, _shadowDeepSelectors);
      final shallowPart = deepParts[0];
      final String scopedShallowPart;
      if (_selectorNeedsScoping(shallowPart, scopeSelector)) {
        scopedShallowPart = _applySelectorScope(
          shallowPart,
          scopeSelector,
          hostSelector,
          isParentSelector,
        );
      } else {
        scopedShallowPart = shallowPart;
      }
      if (!firstPart) result.write(', ');
      firstPart = false;
      result.write(scopedShallowPart);
      for (var i = 1; i < deepParts.length; i++) {
        result
          ..write(' ')
          ..write(deepParts[i]);
      }
    }
    return result.toString();
  }

  bool _selectorNeedsScoping(String selector, String scopeSelector) {
    final re = _makeScopeMatcher(scopeSelector);
    return !re.hasMatch(selector);
  }

  RegExp _makeScopeMatcher(String scopeSelector) {
    // Upstream builds a new RegExp on every call; the compiled RegExp is cached
    // here (the pattern only depends on `scopeSelector`).
    final cached = _scopeMatcherCache[scopeSelector];
    if (cached != null) return cached;
    final escaped = scopeSelector.replaceAll('[', r'\[').replaceAll(']', r'\]');
    final re = RegExp('^($escaped)$_selectorReSuffix', multiLine: true);
    if (_scopeMatcherCache.length >= _scopeMatcherCacheLimit) {
      _scopeMatcherCache.clear();
    }
    _scopeMatcherCache[scopeSelector] = re;
    return re;
  }

  // scope via name and [is=name]
  String _applySimpleSelectorScope(
    String selector,
    String scopeSelector,
    String hostSelector,
  ) {
    // (Upstream resets `_polyfillHostRe.lastIndex` here; `hasMatch` is stateless.)
    if (_polyfillHostRe.hasMatch(selector)) {
      final replaceBy = '[$hostSelector]';
      var result = selector;
      while (_polyfillHostNoCombinatorRe.hasMatch(result)) {
        result = result.replaceFirstMapped(_polyfillHostNoCombinatorRe, (hnc) {
          final sel = hnc[1]!;
          return sel.replaceFirstMapped(_hostNoCombinatorPartsRe, (m) {
            final before = m[1]!;
            final colon = m[2]!;
            final after = m[3]!;
            return before + replaceBy + colon + after;
          });
        });
      }
      return _jsReplaceAll(result, _polyfillHostRe, replaceBy);
    }

    return '$scopeSelector $selector';
  }

  // return a selector with [name] suffix on each simple selector
  // e.g. .foo.bar > .zot becomes .foo[name].bar[name] > .zot[name]  /** @internal */
  String _applySelectorScope(
    String selector,
    String scopeSelector,
    String hostSelector,
    bool isParentSelector,
  ) {
    scopeSelector = scopeSelector.replaceAllMapped(_isRe, (m) => m[1]!);

    final attrName = '[$scopeSelector]';

    String scopeSelectorPart(String p) {
      var scopedP = _jsTrim(p);

      // Comments are replaced with placeholders before scoping. A part that only consists of
      // comments is not a selector and must be left untouched.
      if (scopedP.isEmpty ||
          scopedP == '&' ||
          _onlyCommentPlaceholdersRe.hasMatch(scopedP)) {
        return p;
      }

      if (p.contains(_polyfillHostNoCombinator)) {
        scopedP = _applySimpleSelectorScope(p, scopeSelector, hostSelector);
        if (!_polyfillHostNoCombinatorOutsidePseudoFunction.hasMatch(p)) {
          final m = _beforeColonAfterRe.firstMatch(scopedP)!;
          final before = m[1]!;
          final colon = m[2]!;
          final after = m[3]!;
          scopedP = before + attrName + colon + after;
        }
      } else {
        // remove :host since it should be unnecessary
        final t = p.replaceAll(_polyfillHostRe, '');
        if (t.isNotEmpty) {
          final matches = _beforeColonAfterRe.firstMatch(t);
          if (matches != null) {
            scopedP = matches[1]! + attrName + matches[2]! + matches[3]!;
          }
        }
      }

      return scopedP;
    }

    // Wraps `scopeSelectorPart()` to not use it directly on selectors with
    // pseudo selector functions like `:where()`. Selectors within pseudo selector
    // functions are recursively sent to `_scopeSelector()`.
    String pseudoFunctionAwareScopeSelectorPart(String selectorPart) {
      var scopedPart = '';

      // Collect all outer `:where()` and `:is()` selectors,
      // counting parenthesis to keep nested selectors intact.
      final pseudoSelectorParts = <String>[];
      var lastIndex = 0;
      while (true) {
        final pseudoSelectorMatch = _firstMatchFrom(
            _cssPrefixWithPseudoSelectorFunction, selectorPart, lastIndex);
        if (pseudoSelectorMatch == null) break;
        var openedBrackets = 1;
        var index = pseudoSelectorMatch.end;

        while (index < selectorPart.length) {
          final currentSymbol = selectorPart.codeUnitAt(index);
          index++;
          if (currentSymbol == chars.$LPAREN) {
            openedBrackets++;
            continue;
          }
          if (currentSymbol == chars.$RPAREN) {
            openedBrackets--;
            if (openedBrackets == 0) {
              break;
            }
            continue;
          }
        }

        pseudoSelectorParts.add(
          '${pseudoSelectorMatch[0]}${selectorPart.substring(pseudoSelectorMatch.end, index)}',
        );
        lastIndex = index;
      }

      // If selector consists of only `:where()` and `:is()` on the outer level
      // scope those pseudo-selectors individually, otherwise scope the whole
      // selector.
      if (pseudoSelectorParts.join() == selectorPart) {
        final scoped = StringBuffer();
        for (final part in pseudoSelectorParts) {
          // Every collected part starts with a `:where(` / `:is(` match.
          final cssPseudoSelectorFunction =
              _cssPrefixWithPseudoSelectorFunction.firstMatch(part)![0]!;

          // Unwrap the pseudo selector to scope its contents.
          // For example,
          // - `:where(selectorToScope)` -> `selectorToScope`;
          // - `:is(.foo, .bar)` -> `.foo, .bar`.
          final selectorToScope =
              _jsSlice(part, cssPseudoSelectorFunction.length, -1);

          if (selectorToScope.contains(_polyfillHostNoCombinator)) {
            _shouldScopeIndicator = true;
          }

          final scopedInnerPart = _scopeSelector(
            selectorToScope,
            scopeSelector,
            hostSelector,
          );

          // Put the result back into the pseudo selector function.
          scoped
            ..write(cssPseudoSelectorFunction)
            ..write(scopedInnerPart)
            ..write(')');
        }
        scopedPart = scoped.toString();
      } else {
        _shouldScopeIndicator = (_shouldScopeIndicator ?? false) ||
            selectorPart.contains(_polyfillHostNoCombinator);
        scopedPart = _shouldScopeIndicator!
            ? scopeSelectorPart(selectorPart)
            : selectorPart;
      }

      return scopedPart;
    }

    if (isParentSelector) {
      _safeSelector = _SafeSelector(selector);
      selector = _safeSelector!.content();
    }

    final scopedSelector = StringBuffer();
    var startIndex = 0;
    // Combinators aren't used as a delimiter if they are within parenthesis,
    // for example `:where(.one .two)` stays intact.
    // Similarly to selector separation by comma initially, negative lookahead
    // is used here to not break selectors within nested parenthesis up to three
    // nested layers.
    // (see `_combinatorSeparatorRe`)

    // If a selector appears before :host it should not be shimmed as it
    // matches on ancestor elements and not on elements in the host's shadow
    // `:host-context(div)` is transformed to
    // `-shadowcsshost-no-combinatordiv, div -shadowcsshost-no-combinator`
    // the `div` is not part of the component in the 2nd selectors and should not be scoped.
    // Historically `component-tag:host` was matching the component so we also want to preserve
    // this behavior to avoid breaking legacy apps (it should not match).
    // The behavior should be:
    // - `tag:host` -> `tag[h]` (this is to avoid breaking legacy apps, should not match anything)
    // - `tag :host` -> `tag [h]` (`tag` is not scoped because it's considered part of a
    //   `:host-context(tag)`)
    final hasHost = selector.contains(_polyfillHostNoCombinator);
    // Only scope parts after or on the same level as the first `-shadowcsshost-no-combinator`
    // when it is present. The selector has the same level when it is a part of a pseudo
    // selector, like `:where()`, for example `:where(:host, .foo)` would result in `.foo`
    // being scoped.
    if (isParentSelector || (_shouldScopeIndicator ?? false)) {
      _shouldScopeIndicator = !hasHost;
    }

    for (final res in _combinatorSeparatorRe.allMatches(selector)) {
      final separator = res[1]!;
      // Do not trim the selector, as otherwise this will break sourcemaps
      // when they are defined on multiple lines
      // Example:
      //  div,
      //  p { color: red}
      final part = selector.substring(startIndex, res.start);

      // A space following an escaped hex value and followed by another hex character
      // (ie: ".\fc ber" for ".über") is not a separator between 2 selectors
      // also keep in mind that backslashes are replaced by a placeholder by SafeSelector
      // These escaped selectors happen for example when esbuild runs with optimization.minify.
      if (_escapedPlaceholderRe.hasMatch(part) &&
          res.start + 1 < selector.length &&
          _hexCharRe.hasMatch(selector[res.start + 1])) {
        continue;
      }

      final scopedPart = pseudoFunctionAwareScopeSelectorPart(part);
      scopedSelector.write('$scopedPart $separator ');
      startIndex = res.end;
    }

    final part = selector.substring(startIndex);
    scopedSelector.write(pseudoFunctionAwareScopeSelectorPart(part));

    // replace the placeholders with their original values
    // using values stored inside the `safeSelector` instance.
    return _safeSelector!.restore(scopedSelector.toString());
  }

  String _insertPolyfillHostInCssText(String selector) {
    return selector
        .replaceAll(_colonHostContextRe, _polyfillHostContext)
        .replaceAll(_colonHostRe, _polyfillHost);
  }
}

class _SafeSelector {
  final List<String> _placeholders = <String>[];
  int _index = 0;
  late final String _content;

  _SafeSelector(String selector) {
    // Replaces attribute selectors with placeholders.
    // The WS in [attr="va lue"] would otherwise be interpreted as a selector separator.
    selector = _escapeRegexMatches(selector, _attrSelectorRe);

    // CSS allows for certain special characters to be used in selectors if they're escaped.
    // E.g. `.foo:blue` won't match a class called `foo:blue`, because the colon denotes a
    // pseudo-class, but writing `.foo\:blue` will match, because the colon was escaped.
    // Replace all escape sequences (`\` followed by a character) with a placeholder so
    // that our handling of pseudo-selectors doesn't mess with them.
    // Escaped characters have a specific placeholder so they can be detected separately.
    selector = selector.replaceAllMapped(_escapeSequenceRe, (m) {
      final replaceBy = '__esc-ph-${_index}__';
      _placeholders.add(m[1]!);
      _index++;
      return replaceBy;
    });

    // Replaces the expression in `:nth-child(2n + 1)` with a placeholder.
    // WS and "+" would otherwise be interpreted as selector separators.
    _content = selector.replaceAllMapped(_nthRegex, (m) {
      final pseudo = m[1]!;
      final exp = m[2]!;
      final replaceBy = '__ph-${_index}__';
      _placeholders.add('($exp)');
      _index++;
      return pseudo + replaceBy;
    });
  }

  String restore(String content) {
    return content.replaceAllMapped(_restorePlaceholderRe, (m) {
      final index = int.tryParse(m[1]!);
      // JS parity: `this.placeholders[+index]` is `undefined` (stringified as
      // "undefined") for an out-of-range index.
      return index != null && index < _placeholders.length
          ? _placeholders[index]
          : 'undefined';
    });
  }

  String content() => _content;

  /// Replaces all of the substrings that match a regex within a
  /// special string (e.g. `__ph-0__`, `__ph-1__`, etc).
  String _escapeRegexMatches(String content, RegExp pattern) {
    return content.replaceAllMapped(pattern, (m) {
      final replaceBy = '__ph-${_index}__';
      _placeholders.add(m[1]!);
      _index++;
      return replaceBy;
    });
  }
}

// -----------------------------------------------------------------------------
// Regular expressions & constants (compiled once).
// -----------------------------------------------------------------------------

const String _cssScopedPseudoFunctionPrefix = r'(:(where|is)\()?';
final RegExp _cssPrefixWithPseudoSelectorFunction =
    RegExp(r':(where|is)\(', caseSensitive: false);
const String _polyfillHost = '-shadowcsshost';
// note: :host-context pre-processed to -shadowcsshostcontext.
const String _polyfillHostContext = '-shadowcsscontext';
// Matches text content with no parentheses, e.g., "foo"
const String _noParens = r'[^)(]*';
// Matches content with at most ONE level of nesting, e.g., "a(b)c"
const String _level1Parens = r'(?:\(' + _noParens + r'\)|' + _noParens + r')+?';
// Matches content with at most TWO levels of nesting, e.g., "a(b(c)d)e"
const String _level2Parens =
    r'(?:\(' + _level1Parens + r'\)|' + _noParens + r')+?';
const String _parenSuffix = r'(?:\((' + _level2Parens + r')\))';
final RegExp _nthRegex = RegExp(r'(:nth-[-\w]+)' + _parenSuffix);
final RegExp _cssColonHostRe = RegExp(
  _polyfillHost + _parenSuffix + r'?([^,{]*)',
  caseSensitive: false,
  multiLine: true,
);
// note: :host-context patterns are terminated with `{`, as opposed to :host which
// is both `{` and `,` because :host-context handles top-level commas differently.
const String _hostContextPattern =
    _polyfillHostContext + _parenSuffix + r'([^{]*)';
final RegExp _cssColonHostContextReGlobal = RegExp(
  '$_cssScopedPseudoFunctionPrefix($_hostContextPattern)',
  caseSensitive: false,
  multiLine: true,
);
const String _polyfillHostNoCombinator = '$_polyfillHost-no-combinator';
final RegExp _polyfillHostNoCombinatorOutsidePseudoFunction =
    RegExp(_polyfillHostNoCombinator + r'(?![^(]*\))');
final RegExp _polyfillHostNoCombinatorRe =
    RegExp(r'-shadowcsshost-no-combinator([^\s,]*)');

// The deep combinator is deprecated in the CSS spec
// Support for `>>>`, `deep`, `::ng-deep` is then also deprecated and will be removed in the future.
// see https://github.com/angular/angular/pull/17677
final RegExp _shadowDeepSelectors =
    RegExp(r'(?:>>>)|(?:\/deep\/)|(?:::ng-deep)');
// Upstream keeps a non-global copy for `.test()`; Dart's `hasMatch` is
// stateless, so the same pattern can be shared.
final RegExp _shadowDeepSelectorRe = _shadowDeepSelectors;

// Splits the selector into independent parts by `,` (comma) unless comma is within parenthesis,
// for example `:is(.one, two)`. Negative lookup after comma allows not splitting inside nested
// parenthesis, up to three levels (((,))).
final RegExp _selectorSplitRe = RegExp(
    r' ?,(?!(?:[^)(]*(?:\([^)(]*(?:\([^)(]*(?:\([^)(]*\)[^)(]*)*\)[^)(]*)*\)[^)(]*)*\))) ?');
const String _selectorReSuffix = r'([>\s~+[.,{:][\s\S]*)?$';
final RegExp _polyfillHostRe =
    RegExp(r'-shadowcsshost', caseSensitive: false, multiLine: true);
final RegExp _colonHostRe =
    RegExp(r':host(?!\-context)', caseSensitive: false, multiLine: true);
final RegExp _colonHostContextRe = RegExp(r':host-context(?=\(\s*[^)\s])',
    caseSensitive: false, multiLine: true);

final RegExp _newLinesRe = RegExp(r'\r?\n');
final RegExp _commentRe = RegExp(r'\/\*[\s\S]*?\*\/');
final RegExp _commentWithHashRe = RegExp(r'\/\*\s*#\s*source(Mapping)?URL=');
const String _COMMENT_PLACEHOLDER = '%COMMENT%';
final RegExp _commentWithHashPlaceHolderRe = RegExp(_COMMENT_PLACEHOLDER);
final RegExp _onlyCommentPlaceholdersRe =
    RegExp('^(?:$_COMMENT_PLACEHOLDER)+\$');

const String _BLOCK_PLACEHOLDER = '%BLOCK%';
final RegExp _ruleRe = RegExp(
  r'(\s*(?:' +
      _COMMENT_PLACEHOLDER +
      r'\s*)*)([^;\{\}]+?)(\s*)((?:{%BLOCK%}?\s*;?)|(?:\s*;)|$)',
);
const Map<int, int> _CONTENT_PAIRS = <int, int>{chars.$LBRACE: chars.$RBRACE};

const String _COMMA_IN_PLACEHOLDER = '%COMMA_IN_PLACEHOLDER%';
const String _SEMI_IN_PLACEHOLDER = '%SEMI_IN_PLACEHOLDER%';
const String _COLON_IN_PLACEHOLDER = '%COLON_IN_PLACEHOLDER%';
const String _LBRACE_IN_PLACEHOLDER = '%LBRACE_IN_PLACEHOLDER%';
const String _RBRACE_IN_PLACEHOLDER = '%RBRACE_IN_PLACEHOLDER%';

// Matches any CSS variable name, defined by a double-hyphen followed by any valid ident.
// https://www.w3.org/TR/css-syntax-3/#ident-token-diagram
final RegExp _cssVariableRe = RegExp(
    r'(var\(\s*|@property\s+)?(--(?:[a-zA-Z0-9_-]|[^\x00-\x7F])+)(\s*:)?');

// Regexps that are inline literals in the TypeScript source (hoisted so they
// are compiled only once).
final RegExp _keyframesDeclarationRe =
    RegExp(r'''(^@(?:-webkit-)?keyframes(?:\s+))(['"]?)(.+)\2(\s*)$''');
final RegExp _animationKeyframeRe = RegExp(r'''^(\s*)(['"]?)(.+?)\2(\s*)$''');

/// Regular expression used to extrapolate the possible keyframes from an
/// animation declaration (with possibly multiple animation definitions)
///
/// The regular expression can be divided in three parts
///  - (^|\s+|,)
///    captures how many (if any) leading whitespaces are present or a comma
///  - (?:(?:(['"])((?:\\\\|\\\2|(?!\2).)+)\2)|(-?[A-Za-z][\w\-]*))
///    captures two different possible keyframes, ones which are quoted or ones which are valid css
///    indents (custom properties excluded)
///  - (?=[,\s;]|$)
///    simply matches the end of the possible keyframe, valid endings are: a comma, a space, a
///    semicolon or the end of the string
final RegExp _animationDeclarationKeyframesRe = RegExp(
    r'''(^|\s+|,)(?:(?:(['"])((?:\\\\|\\\2|(?!\2).)+)\2)|(-?[A-Za-z][\w\-]*))(?=[,\s]|$)''');
final RegExp _animationShorthandRe =
    RegExp(r'((?:^|[\s;{])(?:-webkit-)?animation\s*:\s*)([^;}]+)');
final RegExp _animationNameRe =
    RegExp(r'((?:^|[\s;{])(?:-webkit-)?animation-name(?:\s*):(?:\s*))([^;}]+)');
final RegExp _hostNoCombinatorPartsRe = RegExp(r'([^:\)]*)(:*)(.*)');
final RegExp _beforeColonAfterRe = RegExp(r'([^:]*)(:*)([\s\S]*)');
final RegExp _isRe = RegExp(r'\[is=([^\]]*)\]');
final RegExp _combinatorSeparatorRe = RegExp(
    r'( |>|\+|~(?!=))(?!([^)(]*(?:\([^)(]*(?:\([^)(]*(?:\([^)(]*\)[^)(]*)*\)[^)(]*)*\)[^)(]*)*\)))\s*');
final RegExp _escapedPlaceholderRe = RegExp(r'__esc-ph-(\d+)__');
final RegExp _hexCharRe = RegExp(r'[a-fA-F\d]');
final RegExp _attrSelectorRe = RegExp(r'(\[[^\]]*\])');
final RegExp _escapeSequenceRe = RegExp(r'(\\.)');
final RegExp _restorePlaceholderRe = RegExp(r'__(?:ph|esc-ph)-(\d+)__');
final RegExp _unescapeQuotesRe =
    RegExp(r'''((?:^|[^\\])(?:\\\\)*)\\(?=['"])''');

/// Cache for [ShadowCss._makeScopeMatcher] (bounded to avoid unbounded growth
/// when many distinct component ids are used).
final Map<String, RegExp> _scopeMatcherCache = <String, RegExp>{};
const int _scopeMatcherCacheLimit = 256;

/// Namespaces a CSS variable name.
///
/// Port of `namespaceCssVariable` from `util.ts` (kept private here so it
/// cannot clash with a port of `util.ts`).
String _namespaceCssVariable(String varName) {
  // TODO(upstream): Enforce `--global-` (single hyphen) validation in v23
  // (g3-only check, commented out upstream as well).
  if (varName.startsWith('--global--')) {
    return '--${varName.substring('--global--'.length)}';
  } else {
    return '--%NS%${varName.substring('--'.length)}';
  }
}

/// Transforms CSS variables within a stylesheet to include a namespace placeholder.
///
/// E.g. `--foo: bar;` becomes `--%NS%foo: bar;`
/// E.g. `color: var(--foo);` becomes `color: var(--%NS%foo);`
/// E.g. `@property --foo` becomes `@property --%NS%foo`
///
/// If a variable is prefixed with `--global--`, it is NOT namespaced and the prefix is removed.
/// E.g. `--global--mycolor: red;` becomes `--mycolor: red;`
String namespaceCssVariables(String cssText) {
  return cssText.replaceAllMapped(_cssVariableRe, (m) {
    final prefix = m[1];
    final varName = m[2]!;
    final trailingColon = m[3];
    // Check for a leading `var(`, `@property`, or trailing `:` to approximate whether we're
    // operating on a real CSS variable, not another piece of syntax that resembles it.
    // For example, this guards against:
    // - `.foo--bar {}`
    // - `/* --foo */`
    // - `p { content: "--foo" }`
    // - `[data---bar] {}`
    // - `[data-status=foo--bar] {}`
    // etc.
    if ((prefix == null || prefix.isEmpty) &&
        (trailingColon == null || trailingColon.isEmpty)) {
      return m[0]!;
    }
    return (prefix ?? '') +
        _namespaceCssVariable(varName) +
        (trailingColon ?? '');
  });
}

class CssRule {
  const CssRule(this.selector, this.content, this.isBlock);

  final String selector;
  final String content;
  final bool isBlock;

  @override
  String toString() =>
      'CssRule(selector: $selector, content: $content, isBlock: $isBlock)';
}

String processRules(String input, CssRule Function(CssRule rule) ruleCallback) {
  final escaped = _escapeInStrings(input);
  final inputWithEscapedBlocks =
      _escapeBlocks(escaped, _CONTENT_PAIRS, _BLOCK_PLACEHOLDER);
  var nextBlockIndex = 0;
  final escapedResult =
      inputWithEscapedBlocks.escapedString.replaceAllMapped(_ruleRe, (m) {
    final selector = m[2]!;
    var content = '';
    var suffix = m[4]!;
    var contentPrefix = '';
    var hasBlock = false;
    if (suffix.isNotEmpty && suffix.startsWith('{$_BLOCK_PLACEHOLDER')) {
      final blockIndex = nextBlockIndex++;
      final blocks = inputWithEscapedBlocks.blocks;
      // JS parity: an out-of-range index yields `undefined`, which ends up
      // stringified as "undefined" (only reachable with a literal, escaped
      // `\{%BLOCK%}` in the source).
      content = blockIndex < blocks.length ? blocks[blockIndex] : 'undefined';
      suffix = suffix.substring(_BLOCK_PLACEHOLDER.length + 1);
      contentPrefix = '{';
      hasBlock = true;
    }
    final rule = ruleCallback(CssRule(selector, content, hasBlock));
    return '${m[1]}${rule.selector}${m[3]}$contentPrefix${rule.content}$suffix';
  });
  return _unescapeInStrings(escapedResult);
}

class _StringWithEscapedBlocks {
  _StringWithEscapedBlocks(this.escapedString, this.blocks);

  final String escapedString;
  final List<String> blocks;
}

_StringWithEscapedBlocks _escapeBlocks(
  String input,
  Map<int, int> charPairs,
  String placeholder,
) {
  final resultParts = StringBuffer();
  final escapedBlocks = <String>[];
  var openCharCount = 0;
  var nonBlockStartIndex = 0;
  var blockStartIndex = -1;
  int? openChar;
  int? closeChar;

  for (var i = 0; i < input.length; i++) {
    final char = input.codeUnitAt(i);
    if (char == chars.$BACKSLASH) {
      i++;
    } else if (char == closeChar) {
      openCharCount--;
      if (openCharCount == 0) {
        escapedBlocks.add(input.substring(blockStartIndex, i));
        resultParts.write(placeholder);
        nonBlockStartIndex = i;
        blockStartIndex = -1;
        openChar = closeChar = null;
      }
    } else if (char == openChar) {
      openCharCount++;
    } else if (openCharCount == 0 && charPairs.containsKey(char)) {
      openChar = char;
      closeChar = charPairs[char];
      openCharCount = 1;
      blockStartIndex = i + 1;
      resultParts.write(input.substring(nonBlockStartIndex, blockStartIndex));
    }
  }

  if (blockStartIndex != -1) {
    escapedBlocks.add(input.substring(blockStartIndex));
    resultParts.write(placeholder);
  } else {
    resultParts.write(input.substring(nonBlockStartIndex));
  }

  return _StringWithEscapedBlocks(resultParts.toString(), escapedBlocks);
}

/// Object containing as keys characters that should be substituted by placeholders
/// when found in strings during the css text parsing, and as values the respective
/// placeholders
const Map<int, String> _ESCAPE_IN_STRING_MAP = <int, String>{
  chars.$SEMICOLON: _SEMI_IN_PLACEHOLDER,
  chars.$COMMA: _COMMA_IN_PLACEHOLDER,
  chars.$COLON: _COLON_IN_PLACEHOLDER,
  chars.$LBRACE: _LBRACE_IN_PLACEHOLDER,
  chars.$RBRACE: _RBRACE_IN_PLACEHOLDER,
};

/// Parse the provided css text and inside strings (meaning, inside pairs of unescaped single or
/// double quotes) replace specific characters with their respective placeholders as indicated
/// by the `ESCAPE_IN_STRING_MAP` map.
///
/// For example convert the text
///  `animation: "my-anim:at\"ion" 1s;`
/// to
///  `animation: "my-anim%COLON_IN_PLACEHOLDER%at\"ion" 1s;`
///
/// This is necessary in order to remove the meaning of some characters when found inside strings
/// (for example `;` indicates the end of a css declaration, `,` the sequence of values and `:` the
/// division between property and value during a declaration, none of these meanings apply when such
/// characters are within strings and so in order to prevent parsing issues they need to be replaced
/// with placeholder text for the duration of the css manipulation process).
///
/// (Upstream rebuilds the whole string for every replaced character; a
/// `StringBuffer` produces the same output in linear time.)
String _escapeInStrings(String input) {
  final length = input.length;
  StringBuffer? result;
  var copiedUpTo = 0;
  int? currentQuoteChar;
  for (var i = 0; i < length; i++) {
    final char = input.codeUnitAt(i);
    if (char == chars.$BACKSLASH) {
      i++;
    } else {
      if (currentQuoteChar != null) {
        // index i is inside a quoted sub-string
        if (char == currentQuoteChar) {
          currentQuoteChar = null;
        } else {
          final placeholder = _ESCAPE_IN_STRING_MAP[char];
          if (placeholder != null) {
            result ??= StringBuffer();
            result
              ..write(input.substring(copiedUpTo, i))
              ..write(placeholder);
            copiedUpTo = i + 1;
          }
        }
      } else if (char == chars.$SQ || char == chars.$DQ) {
        currentQuoteChar = char;
      }
    }
  }
  if (result == null) return input;
  result.write(input.substring(copiedUpTo));
  return result.toString();
}

/// Replace in a string all occurrences of keys in the `ESCAPE_IN_STRING_MAP` map with their
/// original representation, this is simply used to revert the changes applied by the
/// escapeInStrings function.
///
/// For example it reverts the text:
///  `animation: "my-anim%COLON_IN_PLACEHOLDER%at\"ion" 1s;`
/// to it's original form of:
///  `animation: "my-anim:at\"ion" 1s;`
///
/// Note: For the sake of simplicity this function does not check that the placeholders are
/// actually inside strings as it would anyway be extremely unlikely to find them outside of strings.
String _unescapeInStrings(String input) {
  if (!input.contains('_IN_PLACEHOLDER%')) return input;
  var result = input.replaceAll(_COMMA_IN_PLACEHOLDER, ',');
  result = result.replaceAll(_SEMI_IN_PLACEHOLDER, ';');
  result = result.replaceAll(_COLON_IN_PLACEHOLDER, ':');
  result = result.replaceAll(_LBRACE_IN_PLACEHOLDER, '{');
  result = result.replaceAll(_RBRACE_IN_PLACEHOLDER, '}');
  return result;
}

/// Unescape all quotes present in a string, but only if the string was actually already
/// quoted.
///
/// This generates a "canonical" representation of strings which can be used to match strings
/// which would otherwise only differ because of differently escaped quotes.
///
/// For example it converts the string (assumed to be quoted):
///  `this \\"is\\" a \\'\\\\'test`
/// to:
///  `this "is" a '\\\\'test`
/// (note that the latter backslashes are not removed as they are not actually escaping the single
/// quote)
///
/// [quote] is the (possibly empty) quote character that surrounded the string
/// (upstream passes it as the truthy/falsy `isQuoted` flag).
String _unescapeQuotes(String str, String quote) {
  return quote.isEmpty
      ? str
      : str.replaceAllMapped(_unescapeQuotesRe, (m) => m[1]!);
}

/// Combine the `contextSelectors` with the `hostMarker` and the `otherSelectors`
/// to create a selector that matches the same as `:host-context()`.
///
/// Given a single context selector `A` we need to output selectors that match on the host and as an
/// ancestor of the host:
///
/// ```
/// A <hostMarker>, A<hostMarker> {}
/// ```
///
/// When there is more than one context selector we also have to create combinations of those
/// selectors with each other. For example if there are `A` and `B` selectors the output is:
///
/// ```
/// AB<hostMarker>, AB <hostMarker>, A B<hostMarker>,
/// B A<hostMarker>, A B <hostMarker>, B A <hostMarker> {}
/// ```
///
/// And so on...
///
/// [contextSelectors] is an array of context selectors that will be combined (it
/// is consumed, like upstream). [otherSelectors] the rest of the selectors that
/// are not context selectors.
String _combineHostContextSelectors(
  List<String> contextSelectors,
  String otherSelectors, [
  String pseudoPrefix = '',
]) {
  const hostMarker = _polyfillHostNoCombinator;
  final otherSelectorsHasHost = _polyfillHostRe.hasMatch(otherSelectors);

  // If there are no context selectors then just output a host marker
  if (contextSelectors.isEmpty) {
    return hostMarker + otherSelectors;
  }

  var combined = <String>[contextSelectors.removeLast()];
  while (contextSelectors.isNotEmpty) {
    final length = combined.length;
    final contextSelector = contextSelectors.removeLast();
    final next = List<String>.filled(length * 3, '');
    for (var i = 0; i < length; i++) {
      final previousSelectors = combined[i];
      // Add the new selector as a descendant of the previous selectors
      next[length * 2 + i] = '$previousSelectors $contextSelector';
      // Add the new selector as an ancestor of the previous selectors
      next[length + i] = '$contextSelector $previousSelectors';
      // Add the new selector to act on the same element as the previous selectors
      next[i] = contextSelector + previousSelectors;
    }
    combined = next;
  }
  // Finally connect the selector to the `hostMarker`s: either acting directly on the host
  // (A<hostMarker>) or as an ancestor (A <hostMarker>).
  return combined
      .map((s) => otherSelectorsHasHost
          ? '$pseudoPrefix$s$otherSelectors'
          : '$pseudoPrefix$s$hostMarker$otherSelectors, $pseudoPrefix$s $hostMarker$otherSelectors')
      .join(',');
}

/// Mutate the given `groups` array so that there are `multiples` clones of the original array
/// stored.
///
/// For example `repeatGroups([a, b], 3)` will result in `[a, b, a, b, a, b]` - but importantly the
/// newly added groups will be clones of the original.
///
/// [groups] is an array of groups of strings that will be repeated. This array is mutated
/// in-place. [multiples] is the number of times the current groups should appear.
void repeatGroups(List<List<String>> groups, int multiples) {
  final length = groups.length;
  for (var i = 1; i < multiples; i++) {
    for (var j = 0; j < length; j++) {
      final index = j + i * length;
      final clone = List<String>.of(groups[j]);
      if (index < groups.length) {
        groups[index] = clone;
      } else {
        groups.add(clone);
      }
    }
  }
}

// -----------------------------------------------------------------------------
// JS string semantics helpers.
// -----------------------------------------------------------------------------

/// `String.prototype.trim` (ECMAScript WhiteSpace + LineTerminator). Differs
/// from Dart's `trim()` which also strips U+0085 (NEL).
String _jsTrim(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && _isJsWhitespace(s.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isJsWhitespace(s.codeUnitAt(end - 1))) {
    end--;
  }
  return (start == 0 && end == s.length) ? s : s.substring(start, end);
}

bool _isJsWhitespace(int c) {
  if (c <= 0x20) {
    return c == 0x20 || (c >= 0x09 && c <= 0x0D);
  }
  if (c < 0xA0) return false;
  return c == 0xA0 ||
      c == 0x1680 ||
      (c >= 0x2000 && c <= 0x200A) ||
      c == 0x2028 ||
      c == 0x2029 ||
      c == 0x202F ||
      c == 0x205F ||
      c == 0x3000 ||
      c == 0xFEFF;
}

/// `String.prototype.slice(start, end)` with JS clamping / negative indices.
String _jsSlice(String s, int start, int end) {
  final len = s.length;
  final from = start < 0
      ? (len + start < 0 ? 0 : len + start)
      : (start > len ? len : start);
  final to =
      end < 0 ? (len + end < 0 ? 0 : len + end) : (end > len ? len : end);
  return from >= to ? '' : s.substring(from, to);
}

/// `String.prototype.substring(start)` (clamps instead of throwing).
String _jsSubstringFrom(String s, int start) {
  if (start >= s.length) return '';
  return s.substring(start < 0 ? 0 : start);
}

/// `String.prototype.split(regexp)` for regexps that cannot match the empty
/// string and have no capturing groups: JS returns `['']` for an empty input
/// while Dart returns `[]`.
List<String> _jsSplit(String s, RegExp re) =>
    s.isEmpty ? <String>[''] : s.split(re);

/// JS `RegExp.prototype.exec` with `lastIndex = start` on a global regexp.
RegExpMatch? _firstMatchFrom(RegExp re, String s, int start) {
  if (start > s.length) return null;
  final it = re.allMatches(s, start).iterator;
  return it.moveNext() ? it.current : null;
}

/// `str.replace(globalRegExp, replacementString)` including the JS
/// replacement patterns (`$$`, `$&`, `` $` ``, `$'`, `$n`, `$nn`).
String _jsReplaceAll(String input, RegExp re, String replacement) {
  if (!replacement.contains(r'$')) return input.replaceAll(re, replacement);
  return input.replaceAllMapped(re, (m) {
    final captures = <String?>[
      for (var i = 1; i <= m.groupCount; i++) m.group(i),
    ];
    return _getSubstitution(m[0]!, input, m.start, captures, replacement);
  });
}

/// `str.replace(searchString, replacementString)`: replaces the first
/// occurrence, honouring JS replacement patterns.
String _jsReplaceFirstString(String input, String search, String replacement) {
  final position = input.indexOf(search);
  if (position == -1) return input;
  final replaced = replacement.contains(r'$')
      ? _getSubstitution(
          search, input, position, const <String?>[], replacement)
      : replacement;
  return input.substring(0, position) +
      replaced +
      input.substring(position + search.length);
}

/// ECMAScript `GetSubstitution` (no named groups).
String _getSubstitution(
  String matched,
  String str,
  int position,
  List<String?> captures,
  String replacement,
) {
  final m = captures.length;
  final tailPos = position + matched.length;
  final result = StringBuffer();
  final len = replacement.length;
  var i = 0;
  while (i < len) {
    final c = replacement.codeUnitAt(i);
    if (c != chars.$$ || i + 1 >= len) {
      result.writeCharCode(c);
      i++;
      continue;
    }
    final next = replacement.codeUnitAt(i + 1);
    if (next == chars.$$) {
      result.write(r'$');
      i += 2;
    } else if (next == 0x26 /* & */) {
      result.write(matched);
      i += 2;
    } else if (next == 0x60 /* ` */) {
      result.write(str.substring(0, position));
      i += 2;
    } else if (next == chars.$SQ) {
      if (tailPos < str.length) result.write(str.substring(tailPos));
      i += 2;
    } else if (next >= chars.$0 && next <= chars.$9) {
      var digitCount = 1;
      var index = next - chars.$0;
      if (i + 2 < len) {
        final d2 = replacement.codeUnitAt(i + 2);
        if (d2 >= chars.$0 && d2 <= chars.$9) {
          final twoDigit = index * 10 + (d2 - chars.$0);
          if (twoDigit <= m) {
            digitCount = 2;
            index = twoDigit;
          }
        }
      }
      if (index >= 1 && index <= m) {
        result.write(captures[index - 1] ?? '');
      } else {
        result.write(replacement.substring(i, i + 1 + digitCount));
      }
      i += 1 + digitCount;
    } else {
      result.writeCharCode(c);
      i++;
    }
  }
  return result.toString();
}
