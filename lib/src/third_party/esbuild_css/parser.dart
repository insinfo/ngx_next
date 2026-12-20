// Ported from esbuild v0.28.2 `internal/css_parser/css_parser.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// This is a faithful port of esbuild's CSS parser and syntax mangler for
// one stylesheet, with its conversions for older browsers
// ([ParserOptions.targets]). `bundle.dart` links the stylesheets it imports.
// Omitted (marked with a `TODO(styles)` where esbuild would branch into it):
// CSS modules (`:local`/`:global` symbols, `composes`), which Angular does not
// use.

library;

import 'ast.dart';
import 'compat.dart';
import 'decl_table.dart';
import 'go_fmt.dart';
import 'go_math.dart';
import 'lexer.dart';
import 'log.dart';

part 'parser_selector.dart';
part 'parser_media.dart';
part 'nesting.dart';
part 'decls.dart';
part 'decls_animation.dart';
part 'decls_border_radius.dart';
part 'decls_box.dart';
part 'decls_box_shadow.dart';
part 'decls_container.dart';
part 'decls_font.dart';
part 'decls_font_family.dart';
part 'decls_font_weight.dart';
part 'decls_list_style.dart';
part 'decls_transform.dart';
part 'decls_color.dart';
part 'color_spaces.dart';
part 'decls_gradient.dart';
part 'reduce_calc.dart';

/// Parser options (esbuild `css_parser.Options`, minus the unported parts).
final class ParserOptions {
  const ParserOptions(
      {this.minifySyntax = false,
      this.minifyWhitespace = false,
      this.targets,
      this.unsupportedFeatures = 0,
      this.prefixes = const {}});

  /// Converts the features that some of the [targets] do not have, and adds
  /// the vendor prefixes they need (null: every feature is supported).
  ParserOptions.forTargets(CssTargets? targets,
      {bool minifySyntax = false, bool minifyWhitespace = false})
      : this(
            minifySyntax: minifySyntax,
            minifyWhitespace: minifyWhitespace,
            targets: targets,
            unsupportedFeatures: targets?.unsupportedFeatures ?? 0,
            prefixes: targets?.prefixes ?? const {});

  final bool minifySyntax;
  final bool minifyWhitespace;

  /// Only named in messages.
  final CssTargets? targets;

  /// The [CssFeature]s to convert.
  final int unsupportedFeatures;

  /// The [CssPrefix]es to add, by property.
  final Map<int, int> prefixes;

  bool lowers(int feature) => unsupportedFeatures & feature != 0;
}

/// Parses [contents] into a [CssAst] (esbuild `css_parser.Parse`).
///
/// The files of a bundle are parsed in one [scope].
CssAst parseCss(Log log, String contents, ParserOptions options,
    [ParserScope? scope]) {
  final result = tokenize(log, contents);
  final p =
      Parser._(log, contents, options, result, scope ?? ParserScope());
  final rules = p.parseListOfRules(
      const _RuleContext(isTopLevel: true, parseSelectors: true));
  p.expect(T.endOfFile);
  return CssAst(rules, p.symbols, p.importRecords, result.sourceMapComment,
      result.approximateLineCount, p.layersPreImport, p.layersPostImport);
}

final class _RuleContext {
  const _RuleContext({this.isTopLevel = false, this.parseSelectors = false});
  final bool isTopLevel;
  final bool parseSelectors;
}

final class _ListOfDeclarationsOpts {
  const _ListOfDeclarationsOpts({this.canInlineNoOpNesting = false});
  final bool canInlineNoOpNesting;
}

/// esbuild `parseSelectorOpts` (without the CSS modules `composesContext`).
final class ParseSelectorOpts {
  const ParseSelectorOpts({
    this.pseudoClassKind = 0,
    this.isDeclarationContext = false,
    this.stopOnCloseParen = false,
    this.onlyOneComplexSelector = false,
    this.isForgivingSelectorList = false,
    this.noLeadingCombinator = false,
  });

  final int pseudoClassKind;
  final bool isDeclarationContext;
  final bool stopOnCloseParen;
  final bool onlyOneComplexSelector;
  final bool isForgivingSelectorList;
  final bool noLeadingCombinator;
}

/// A Go `*bool` out-parameter (e.g. esbuild's `wouldClipColor`).
final class BoolRef {
  bool value = false;
}

// At-rule kinds.
const int _atRuleUnknown = 0;
const int _atRuleDeclarations = 1;
const int _atRuleInheritContext = 2;
const int _atRuleQualifiedOrEmpty = 3;
const int _atRuleEmpty = 4;

const Map<String, int> _specialAtRules = {
  'media': _atRuleInheritContext,
  'supports': _atRuleInheritContext,

  'font-face': _atRuleDeclarations,
  'page': _atRuleDeclarations,

  // These go inside "@page": https://www.w3.org/TR/css-page-3/#syntax-page-selector
  'bottom-center': _atRuleDeclarations,
  'bottom-left-corner': _atRuleDeclarations,
  'bottom-left': _atRuleDeclarations,
  'bottom-right-corner': _atRuleDeclarations,
  'bottom-right': _atRuleDeclarations,
  'left-bottom': _atRuleDeclarations,
  'left-middle': _atRuleDeclarations,
  'left-top': _atRuleDeclarations,
  'right-bottom': _atRuleDeclarations,
  'right-middle': _atRuleDeclarations,
  'right-top': _atRuleDeclarations,
  'top-center': _atRuleDeclarations,
  'top-left-corner': _atRuleDeclarations,
  'top-left': _atRuleDeclarations,
  'top-right-corner': _atRuleDeclarations,
  'top-right': _atRuleDeclarations,

  // Deprecated, but used by https://ant.design/.
  'viewport': _atRuleDeclarations,
  '-ms-viewport': _atRuleDeclarations,

  // "@-moz-document url-prefix() {" is an "if Firefox" conditional rule.
  'document': _atRuleInheritContext,
  '-moz-document': _atRuleInheritContext,

  // Can end in either a "{}" block or a ";" rule terminator.
  'layer': _atRuleQualifiedOrEmpty,

  // Reference: https://drafts.csswg.org/css-cascade-6/#scoped-styles
  'scope': _atRuleInheritContext,

  // Reference: https://drafts.csswg.org/css-fonts-4/#font-palette-values
  'font-palette-values': _atRuleDeclarations,

  // Reference: https://drafts.csswg.org/css-counter-styles/#the-counter-style-rule
  'counter-style': _atRuleDeclarations,

  // Reference: https://drafts.csswg.org/css-fonts/#font-feature-values
  'font-feature-values': _atRuleDeclarations,
  'annotation': _atRuleDeclarations,
  'character-variant': _atRuleDeclarations,
  'historical-forms': _atRuleDeclarations,
  'ornaments': _atRuleDeclarations,
  'styleset': _atRuleDeclarations,
  'stylistic': _atRuleDeclarations,
  'swash': _atRuleDeclarations,

  // Reference: https://drafts.csswg.org/css-contain-3/#container-rule
  'container': _atRuleInheritContext,

  // Reference: https://drafts.csswg.org/css-transitions-2/#defining-before-change-style-the-starting-style-rule
  'starting-style': _atRuleInheritContext,

  // Reference: https://drafts.csswg.org/css-anchor-position-1/#at-ruledef-position-try
  'position-try': _atRuleDeclarations,

  // Reference: https://drafts.csswg.org/css-view-transitions-2/#view-transition-rule
  'view-transition': _atRuleDeclarations,
};

const Set<String> _atKnownRuleCanBeRemovedIfEmpty = {
  'media',
  'supports',
  'font-face',
  'page',

  // https://www.w3.org/TR/css-page-3/#syntax-page-selector
  'bottom-center',
  'bottom-left-corner',
  'bottom-left',
  'bottom-right-corner',
  'bottom-right',
  'left-bottom',
  'left-middle',
  'left-top',
  'right-bottom',
  'right-middle',
  'right-top',
  'top-center',
  'top-left-corner',
  'top-left',
  'top-right-corner',
  'top-right',

  // https://drafts.csswg.org/css-cascade-6/#scoped-styles
  'scope',

  // https://drafts.csswg.org/css-fonts-4/#font-palette-values
  'font-palette-values',

  // https://drafts.csswg.org/css-contain-3/#container-rule
  'container',
};

// At-rule validity.
const int _atRuleInvalid = 0;
const int _atRuleValid = 1;
const int _atRuleInvalidAfter = 2;

final class _AtRuleContext {
  int afterLoc = 0;
  int charsetValidity = _atRuleInvalid;
  int importValidity = _atRuleInvalid;
  bool canInlineNoOpNesting = false;
  bool isDeclarationList = false;
  bool isTopLevel = false;
}

final class _ConvertTokensOpts {
  const _ConvertTokensOpts({
    this.allowImports = false,
    this.verbatimWhitespace = false,
    this.isInsideCalcFunction = false,
  });

  final bool allowImports;
  final bool verbatimWhitespace;
  final bool isInsideCalcFunction;

  _ConvertTokensOpts copyWith(
          {bool? verbatimWhitespace, bool? isInsideCalcFunction}) =>
      _ConvertTokensOpts(
        allowImports: allowImports,
        verbatimWhitespace: verbatimWhitespace ?? this.verbatimWhitespace,
        isInsideCalcFunction: isInsideCalcFunction ?? this.isInsideCalcFunction,
      );
}

// End of rule scan results.
const int _endOfRuleUnknown = 0;
const int _endOfRuleSemicolon = 1;
const int _endOfRuleOpenBrace = 2;

/// The tables that tokens, rules and selectors refer to by index, shared by
/// the files of a bundle.
final class ParserScope {
  final List<ImportRecord> importRecords = [];
  final List<CssSymbol> symbols = [];

  /// The index in [symbols] of each global name: the same name is the same
  /// symbol in every file.
  final Map<String, int> globalSymbols = {};
}

final class Parser {
  Parser._(this.log, this.contents, this.options, TokenizeResult result,
      ParserScope scope)
      : importRecords = scope.importRecords,
        symbols = scope.symbols,
        globalSymbols = scope.globalSymbols,
        tokens = result.tokens,
        legalComments = result.legalComments,
        _eofToken =
            LexToken(T.endOfFile, contents.length, contents.length, 0, 0);

  final Log log;
  final String contents;
  final ParserOptions options;
  final List<LexToken> tokens;
  final List<LegalComment> legalComments;
  final LexToken _eofToken;
  final List<ImportRecord> importRecords;
  final List<CssSymbol> symbols;
  final Map<String, int> globalSymbols;

  /// The symbols of this file, with the offset of their first use.
  final Map<String, LocRef> globalScope = {};
  final List<List<MediaQuery>> enclosingAtMedia = [];
  List<List<String>> layersPreImport = [];
  List<List<String>> layersPostImport = [];
  List<String> enclosingLayer = const [];
  int anonLayerCount = 0;
  int index = 0;
  int legalCommentIndex = 0;
  int inSelectorSubtree = 0;
  int prevError = -1;
  bool nestingIsPresent = false;
  final Set<int> nestingWarnings = {};
  bool hasSeenAtImport = false;

  bool get minifySyntax => options.minifySyntax;
  bool get minifyWhitespace => options.minifyWhitespace;

  void advance() {
    if (index < tokens.length) index++;
  }

  LexToken at(int i) => i < tokens.length ? tokens[i] : _eofToken;

  LexToken current() => at(index);

  LexToken next() => at(index + 1);

  String raw() {
    final t = current();
    return contents.substring(t.start, t.end);
  }

  String decoded() => current().decodedText(contents);

  bool peek(int kind) => kind == current().kind;

  bool eat(int kind) {
    if (peek(kind)) {
      advance();
      return true;
    }
    return false;
  }

  bool expect(int kind) => expectWithMatchingLoc(kind, -1);

  bool expectWithMatchingLoc(int kind, int matchingLoc) {
    if (eat(kind)) return true;
    var t = current();
    if ((t.flags & didWarnAboutSingleLineComment) != 0) return false;

    String text;
    final expected = T.name(kind);
    var start = t.start;
    var length = t.length;

    if ((kind == T.semicolon || kind == T.colon) &&
        index > 0 &&
        at(index - 1).kind == T.whitespace) {
      // Have a nice error message for forgetting a trailing semicolon or colon.
      text = 'Expected $expected';
      t = at(index - 1);
      start = t.start;
      length = t.length;
    } else if ((kind == T.closeBrace ||
            kind == T.closeBracket ||
            kind == T.closeParen) &&
        matchingLoc != -1 &&
        matchingLoc + 1 <= contents.length) {
      // Have a nice error message for forgetting a closing brace/bracket/paren.
      final c = contents.substring(matchingLoc, matchingLoc + 1);
      text = 'Expected $expected to go with "$c"';
    } else {
      switch (t.kind) {
        case T.endOfFile || T.whitespace:
          text = 'Expected $expected but found ${T.name(t.kind)}';
          length = 0;
        case T.badURL || T.unterminatedString:
          text = 'Expected $expected but found ${T.name(t.kind)}';
        default:
          text = 'Expected $expected but found "${raw()}"';
      }
    }

    if (start > prevError) {
      log.warning(start, length, text);
      prevError = start;
    }
    return false;
  }

  void unexpected() {
    final t = current();
    if (t.start > prevError && (t.flags & didWarnAboutSingleLineComment) == 0) {
      String text;
      var length = t.length;
      switch (t.kind) {
        case T.endOfFile || T.whitespace:
          text = 'Unexpected ${T.name(t.kind)}';
          length = 0;
        case T.badURL || T.unterminatedString:
          text = 'Unexpected ${T.name(t.kind)}';
        default:
          text = 'Unexpected "${raw()}"';
      }
      log.warning(t.start, length, text);
      prevError = t.start;
    }
  }

  /// esbuild `symbolForName` (global symbols only: no CSS modules).
  LocRef symbolForName(int loc, String name) {
    var entry = globalScope[name];
    if (entry == null) {
      final ref = globalSymbols.putIfAbsent(name, () {
        symbols.add(CssSymbol(name));
        return symbols.length - 1;
      });
      entry = LocRef(loc, ref);
      globalScope[name] = entry;
    }
    symbols[entry.ref].useCountEstimate++;
    return entry;
  }

  void recordAtLayerRule(List<List<String>> layers) {
    if (anonLayerCount > 0) return;
    for (var layer in layers) {
      if (enclosingLayer.isNotEmpty) {
        layer = [...enclosingLayer, ...layer];
      }
      layersPostImport.add(layer);
    }
  }

  List<Rule> parseListOfRules(_RuleContext context) {
    final atRuleContext = _AtRuleContext();
    if (context.isTopLevel) {
      atRuleContext.charsetValidity = _atRuleValid;
      atRuleContext.importValidity = _atRuleValid;
      atRuleContext.isTopLevel = true;
    }
    var rules = <Rule>[];
    var didFindAtImport = false;

    loop:
    while (true) {
      if (context.isTopLevel) nestingIsPresent = false;

      // If there are any legal comments immediately before the current token,
      // turn them all into comment rules and append them to the current list.
      while (legalCommentIndex < legalComments.length) {
        final comment = legalComments[legalCommentIndex];
        if (comment.tokenIndexAfter > index) break;
        if (comment.tokenIndexAfter == index) {
          rules.add(Rule(comment.loc, RComment(comment.text)));
        }
        legalCommentIndex++;
      }

      switch (current().kind) {
        case T.endOfFile:
          break loop;

        case T.closeBrace:
          if (!context.isTopLevel) break loop;

        case T.whitespace:
          advance();
          continue loop;

        case T.atKeyword:
          final rule = parseAtRule(atRuleContext);

          // Disallow "@charset" and "@import" after other rules.
          if (context.isTopLevel) {
            final r = rule.data;
            switch (r) {
              case RAtCharset():
                // This doesn't invalidate anything because it always comes first.
                break;

              case RAtImport():
                didFindAtImport = true;
                if (atRuleContext.charsetValidity == _atRuleValid) {
                  atRuleContext.afterLoc = rule.loc;
                  atRuleContext.charsetValidity = _atRuleInvalidAfter;
                }

              case RAtLayer():
                if (atRuleContext.charsetValidity == _atRuleValid) {
                  atRuleContext.afterLoc = rule.loc;
                  atRuleContext.charsetValidity = _atRuleInvalidAfter;
                }

                // "Any @layer rule that comes after an @import or @namespace
                // rule will cause any subsequent @import or @namespace rules
                // to be ignored."
                if (atRuleContext.importValidity == _atRuleValid &&
                    (r.rules != null || didFindAtImport)) {
                  atRuleContext.afterLoc = rule.loc;
                  atRuleContext.charsetValidity = _atRuleInvalidAfter;
                  atRuleContext.importValidity = _atRuleInvalidAfter;
                }

              default:
                if (atRuleContext.importValidity == _atRuleValid) {
                  atRuleContext.afterLoc = rule.loc;
                  atRuleContext.charsetValidity = _atRuleInvalidAfter;
                  atRuleContext.importValidity = _atRuleInvalidAfter;
                }
            }
          }

          // Lower CSS nesting if it's not supported.
          if (nestingIsPresent && context.isTopLevel && options.lowers(CssFeature.nesting)) {
            lowerNestingInRule(rule, rules);
          } else {
            rules.add(rule);
          }
          continue loop;

        case T.cdo || T.cdc:
          if (context.isTopLevel) {
            advance();
            continue loop;
          }
      }

      if (atRuleContext.importValidity == _atRuleValid) {
        atRuleContext.afterLoc = current().start;
        atRuleContext.charsetValidity = _atRuleInvalidAfter;
        atRuleContext.importValidity = _atRuleInvalidAfter;
      }

      // Note: CSS recently changed to parse and discard declarations
      // here instead of treating them as the start of a qualified rule.
      // See also: https://github.com/w3c/csswg-drafts/issues/8834
      if (!context.isTopLevel) {
        final (scan, end) = scanForEndOfRule();
        if (scan == _endOfRuleSemicolon) {
          final tokens = convertTokens(index, end);
          rules.add(Rule(current().start, RBadDeclaration(tokens)));
          index = end + 1;
          continue loop;
        }
      }

      final Rule rule;
      if (context.parseSelectors) {
        rule = parseSelectorRule(context.isTopLevel, const ParseSelectorOpts());
      } else {
        rule = parseQualifiedRule(isTopLevel: context.isTopLevel);
      }

      // Lower CSS nesting if it's not supported.
      if (nestingIsPresent && context.isTopLevel && options.lowers(CssFeature.nesting)) {
        lowerNestingInRule(rule, rules);
      } else {
        rules.add(rule);
      }
    }

    if (minifySyntax) rules = mangleRules(rules, context.isTopLevel);
    return rules;
  }

  List<Rule> parseListOfDeclarations(_ListOfDeclarationsOpts opts) {
    var list = <Rule>[];
    var foundNesting = false;

    while (true) {
      switch (current().kind) {
        case T.whitespace || T.semicolon:
          advance();

        case T.endOfFile || T.closeBrace:
          list = processDeclarations(list);
          if (minifySyntax) {
            list = mangleRules(list, false);

            // Pull out all unnecessarily-nested declarations and stick them
            // at the end.
            if (opts.canInlineNoOpNesting) {
              // "a { & { x: y } }" => "a { x: y }"
              // "a { & { b: c } d: e }" => "a { d: e; b: c }"
              if (foundNesting) {
                final inlineDecls = <Rule>[];
                final kept = <Rule>[];
                for (final rule in list) {
                  final r = rule.data;
                  if (r is RSelector && r.selectors.length == 1) {
                    final sel = r.selectors[0];
                    if (sel.selectors.length == 1 &&
                        sel.selectors[0].isSingleAmpersand()) {
                      inlineDecls.addAll(r.rules);
                      continue;
                    }
                  }
                  kept.add(rule);
                }
                list = kept..addAll(inlineDecls);
              }
            } else {
              // "a, b::before { & { x: y } }" => "a, b::before { & { x: y } }"
            }
          }
          return list;

        case T.atKeyword:
          if (inSelectorSubtree > 0) nestingIsPresent = true;
          list.add(parseAtRule(_AtRuleContext()
            ..isDeclarationList = true
            ..canInlineNoOpNesting = opts.canInlineNoOpNesting));

        // Reference: https://drafts.csswg.org/css-nesting-1/
        default:
          final (scan, _) = scanForEndOfRule();
          if (scan == _endOfRuleOpenBrace) {
            nestingIsPresent = true;
            foundNesting = true;
            final rule = parseSelectorRule(
                false, const ParseSelectorOpts(isDeclarationContext: true));

            // If this rule was a single ":global" or ":local", inline it here.
            final sel = rule.data;
            if (sel is RSelector && sel.selectors.length == 1) {
              final first = sel.selectors[0];
              if (first.selectors.length == 1) {
                final firstCompound = first.selectors[0];
                if (firstCompound.wasEmptyFromLocalOrGlobal &&
                    firstCompound.isSingleAmpersand()) {
                  list.addAll(sel.rules);
                  continue;
                }
              }
            }

            list.add(rule);
          } else {
            list.add(parseDeclaration());
          }
      }
    }
  }

  List<Rule> mangleRules(List<Rule> rules, bool isTopLevel) {
    // Remove empty rules.
    var mangledRules = <Rule>[];
    R? prevNonComment;

    next:
    for (final rule in rules) {
      R? nextNonComment = rule.data;

      switch (rule.data) {
        case RAtKeyframes():
          // Do not remove empty "@keyframe foo {}" rules. Even empty rules
          // still dispatch JavaScript animation events.
          break;

        case final RAtLayer r:
          if ((r.rules?.isEmpty ?? true) && r.names.isNotEmpty) {
            // Do not remove empty "@layer foo {}" rules (they declare the
            // layer order), but turn them into "@layer foo;". Anonymous
            // "@layer {}" is not collapsed into the invalid "@layer;".
            r.rules = null;
          } else if (r.rules?.length == 1 && r.names.length == 1) {
            // Only collapse layers if each layer has exactly one name.
            final r2 = r.rules![0].data;
            if (r2 is RAtLayer && r2.names.length == 1) {
              // "@layer a { @layer b {} }" => "@layer a.b;"
              // "@layer a { @layer b { c {} } }" => "@layer a.b { c {} }"
              r.names[0] = [...r.names[0], ...r2.names[0]];
              r.rules = r2.rules;
            }
          }

        case final RKnownAt r:
          if ((r.rules?.isEmpty ?? true) &&
              _atKnownRuleCanBeRemovedIfEmpty.contains(r.atToken)) {
            continue next;
          }

        case final RAtMedia r:
          if (r.rules.isEmpty) continue next;

          // Unwrap "@media" rules that duplicate conditions from a parent
          // "@media" rule (e.g. generated by Tailwind).
          for (final queries in enclosingAtMedia) {
            if (mediaQueriesEqual(r.queries, queries)) {
              mangledRules.addAll(r.rules);
              continue next;
            }
          }

        case final RSelector r:
          if (r.rules.isEmpty) continue next;

          // Merge adjacent selectors with the same content.
          // "a { color: red; } b { color: red; }" => "a, b { color: red; }"
          final prev = prevNonComment;
          if (prev is RSelector &&
              rulesEqual(r.rules, prev.rules) &&
              isSafeSelectors(r.selectors) &&
              isSafeSelectors(prev.selectors)) {
            nextSelector:
            for (final sel in r.selectors) {
              for (final prevSel in prev.selectors) {
                if (sel.equal(prevSel)) {
                  // Don't add duplicate selectors more than once.
                  continue nextSelector;
                }
              }
              prev.selectors.add(sel);
            }
            continue next;
          }

        case RComment():
          nextNonComment = null;

        default:
      }

      if (nextNonComment != null) prevNonComment = nextNonComment;
      mangledRules.add(rule);
    }

    // Mangle non-top-level rules using a back-to-front pass. Top-level rules
    // are mangled by the linker instead (see `minify.dart`).
    if (!isTopLevel) {
      mangledRules = DeadRuleRemover(importRecords).removeDeadRulesInPlace(mangledRules);
    }

    return mangledRules;
  }

  (String, int, int)? parseURLOrString() {
    final t = current();
    switch (t.kind) {
      case T.string:
        final text = decoded();
        advance();
        return (text, t.start, t.end);

      case T.url:
        final text = decoded();
        advance();
        return (text, t.start, t.end);

      case T.function:
        if (equalFold(decoded(), 'url')) {
          final matchingLoc = current().end - 1;
          var i = index + 1;

          // Skip over whitespace.
          while (at(i).kind == T.whitespace) {
            i++;
          }

          // Consume a string.
          if (at(i).kind == T.string) {
            final stringIndex = i;
            i++;

            // Skip over whitespace.
            while (at(i).kind == T.whitespace) {
              i++;
            }

            // Consume a closing parenthesis.
            final close = at(i).kind;
            if (close == T.closeParen || close == T.endOfFile) {
              final t = at(stringIndex);
              final text = t.decodedText(contents);
              index = i;
              expectWithMatchingLoc(T.closeParen, matchingLoc);
              return (text, t.start, t.end);
            }
          }
        }
    }
    return null;
  }

  (String, int, int)? expectURLOrString() {
    final result = parseURLOrString();
    if (result == null) expect(T.url);
    return result;
  }

  Rule parseAtRule(_AtRuleContext context) {
    // Parse the name.
    final atToken = decoded();
    final atStart = current().start;
    final atLength = current().length;
    final lowerAtToken = atToken.toLowerCase();
    var kind = _specialAtRules[lowerAtToken] ?? _atRuleUnknown;
    advance();

    // Parse the prelude.
    final preludeStart = index;
    abortRuleParser:
    switch (lowerAtToken) {
      case 'charset':
        switch (context.charsetValidity) {
          case _atRuleInvalid:
            log.warning(atStart, atLength,
                '"@charset" must be the first rule in the file');

          case _atRuleInvalidAfter:
            log.warning(atStart, atLength,
                '"@charset" must be the first rule in the file');

          case _atRuleValid:
            kind = _atRuleEmpty;
            expect(T.whitespace);
            if (peek(T.string)) {
              final encoding = decoded();
              if (!equalFold(encoding, 'UTF-8')) {
                log.warning(current().start, current().length,
                    '"UTF-8" will be used instead of unsupported charset "$encoding"');
              }
              advance();
              expect(T.semicolon);
              return Rule(atStart, RAtCharset(encoding));
            }
            expect(T.string);
        }

      case 'import':
        switch (context.importValidity) {
          case _atRuleInvalid:
            log.warning(
                atStart, atLength, '"@import" is only valid at the top level');

          case _atRuleInvalidAfter:
            log.warning(
                atStart, atLength, 'All "@import" rules must come first');

          case _atRuleValid:
            kind = _atRuleEmpty;
            eat(T.whitespace);
            final url = expectURLOrString();
            if (url != null) {
              final (path, rStart, rEnd) = url;
              final conditions = ImportConditions();
              var importConditionsStart = index;

              // Parse the optional "layer()".
              eat(T.whitespace);
              if ((peek(T.ident) || peek(T.function)) &&
                  equalFold(decoded(), 'layer')) {
                parseComponentValue();
                var layers = convertTokens(importConditionsStart, index);
                importConditionsStart = index;

                // Remove leading and trailing whitespace.
                if (layers.isNotEmpty) {
                  layers[0] = layers[0].withWhitespace(layers[0].whitespace &
                      ~(whitespaceBefore | whitespaceAfter));
                }
                conditions.layers = layers;
              }

              // Parse the optional "supports()".
              eat(T.whitespace);
              if (peek(T.function) && equalFold(decoded(), 'supports')) {
                parseComponentValue();
                final supports = convertTokens(importConditionsStart, index);
                importConditionsStart = index;

                // Remove leading and trailing whitespace.
                if (supports.isNotEmpty) {
                  supports[0] = supports[0].withWhitespace(
                      supports[0].whitespace &
                          ~(whitespaceBefore | whitespaceAfter));
                }
                conditions.supports = supports;
              }

              // Parse the optional media query list.
              conditions.queries = parseMediaQueryListUntil((kind) =>
                  kind == T.semicolon ||
                  kind == T.openBrace ||
                  kind == T.closeBrace ||
                  kind == T.endOfFile);
              if (peek(T.openBrace)) {
                break abortRuleParser; // Avoid parsing an invalid "@import" rule
              }

              // Check whether any import conditions are present.
              ImportConditions? importConditions;
              if (conditions.layers.isNotEmpty ||
                  conditions.supports.isNotEmpty ||
                  conditions.queries.isNotEmpty) {
                importConditions = conditions;
              }

              expect(T.semicolon);
              final importRecordIndex = importRecords.length;
              importRecords.add(ImportRecord(path, rStart, rEnd));

              // Fill in the pre-import layers once we see the first "@import".
              if (!hasSeenAtImport) {
                hasSeenAtImport = true;
                layersPreImport = layersPostImport;
                layersPostImport = [];
              }

              return Rule(
                  atStart, RAtImport(importRecordIndex, importConditions));
            }
        }

      case 'keyframes' ||
            '-webkit-keyframes' ||
            '-moz-keyframes' ||
            '-ms-keyframes' ||
            '-o-keyframes':
        eat(T.whitespace);
        final nameLoc = current().start;
        String name;

        if (peek(T.ident)) {
          name = decoded();
          if (isInvalidAnimationName(name)) {
            log.warning(current().start, current().length,
                'Cannot use "$name" as a name for "@keyframes" without quotes');
            break abortRuleParser;
          }
          advance();
        } else if (peek(T.string)) {
          // Strings as names are allowed by the specification, but Chrome
          // does not support them, so they are turned into identifiers.
          name = decoded();
          advance();
          if (isInvalidAnimationName(name)) break abortRuleParser;
        } else if (!expect(T.ident)) {
          break abortRuleParser;
        } else {
          name = '';
        }

        eat(T.whitespace);
        final blockStart = index;

        final matchingLoc = current().start;
        if (expect(T.openBrace)) {
          final blocks = <KeyframeBlock>[];

          badSyntax:
          while (true) {
            switch (current().kind) {
              case T.whitespace:
                advance();
                continue badSyntax;

              case T.closeBrace:
                final closeBraceLoc = current().start;
                advance();
                return Rule(
                    atStart,
                    RAtKeyframes(atToken, symbolForName(nameLoc, name), blocks,
                        closeBraceLoc));

              case T.endOfFile:
                break badSyntax;

              case T.openBrace:
                expect(T.percentage);
                break badSyntax;

              default:
                final selectors = <String>[];
                var firstSelectorLoc = 0;

                selectors:
                while (true) {
                  final t = current();
                  switch (t.kind) {
                    case T.whitespace:
                      advance();
                      continue selectors;

                    case T.openBrace:
                      final blockMatchingLoc = current().start;
                      advance();
                      final rules = parseListOfDeclarations(
                          const _ListOfDeclarationsOpts());
                      var closeBraceLoc = current().start;
                      if (!expectWithMatchingLoc(
                          T.closeBrace, blockMatchingLoc)) {
                        closeBraceLoc = 0;
                      }

                      // "@keyframes { from {} to { color: red } }" =>
                      // "@keyframes { to { color: red } }"
                      if (!minifySyntax || rules.isNotEmpty) {
                        blocks.add(KeyframeBlock(
                            selectors, rules, firstSelectorLoc, closeBraceLoc));
                      }
                      break selectors;

                    case T.closeBrace || T.endOfFile:
                      expect(T.openBrace);
                      break badSyntax;

                    case T.ident || T.percentage:
                      if (firstSelectorLoc == 0) {
                        firstSelectorLoc = current().start;
                      }
                      var text = decoded();
                      if (t.kind == T.ident) {
                        if (equalFold(text, 'from')) {
                          if (minifySyntax) {
                            text =
                                '0%'; // "0%" is equivalent to but shorter than "from"
                          }
                        } else if (!equalFold(text, 'to')) {
                          expect(T.percentage);
                        }
                      } else if (minifySyntax && text == '100%') {
                        text =
                            'to'; // "to" is equivalent to but shorter than "100%"
                      }
                      selectors.add(text);
                      advance();

                      // Keyframe selectors are comma-separated.
                      eat(T.whitespace);
                      if (eat(T.comma)) {
                        eat(T.whitespace);
                        final k = current().kind;
                        if (k != T.ident && k != T.percentage) {
                          expect(T.percentage);
                          break badSyntax;
                        }
                      } else {
                        final k = current().kind;
                        if (k != T.openBrace &&
                            k != T.closeBrace &&
                            k != T.endOfFile) {
                          expect(T.comma);
                          break badSyntax;
                        }
                      }

                    default:
                      expect(T.percentage);
                      break badSyntax;
                  }
                }
            }
          }

          // Otherwise, finish parsing the body and return an unknown rule.
          while (!peek(T.closeBrace) && !peek(T.endOfFile)) {
            parseComponentValue();
          }
          expectWithMatchingLoc(T.closeBrace, matchingLoc);
          final prelude = convertTokens(preludeStart, blockStart);
          final (block, _) = convertTokensHelper(blockStart, index, T.endOfFile,
              const _ConvertTokensOpts(allowImports: true));
          return Rule(atStart, RUnknownAt(atToken, prelude, block));
        }

      case 'layer':
        // Read the layer name list.
        final names = <List<String>>[];
        eat(T.whitespace);
        if (peek(T.ident)) {
          while (true) {
            final ident = expectValidLayerNameIdent();
            if (ident == null) break abortRuleParser;
            final name = <String>[ident];
            while (true) {
              eat(T.whitespace);
              if (!eat(T.delimDot)) break;
              eat(T.whitespace);
              final ident = expectValidLayerNameIdent();
              if (ident == null) break abortRuleParser;
              name.add(ident);
            }
            names.add(name);
            eat(T.whitespace);
            if (!eat(T.comma)) break;
            eat(T.whitespace);
          }
        }

        // Read the optional block.
        final matchingLoc = current().start;
        if (names.length <= 1 && eat(T.openBrace)) {
          recordAtLayerRule(names);
          final oldEnclosingLayer = enclosingLayer;
          if (names.length == 1) {
            enclosingLayer = [...enclosingLayer, ...names[0]];
          } else {
            anonLayerCount++;
          }

          // Parse the block for this rule.
          final List<Rule> rules;
          if (context.isDeclarationList) {
            rules = parseListOfDeclarations(_ListOfDeclarationsOpts(
                canInlineNoOpNesting: context.canInlineNoOpNesting));
          } else {
            rules = parseListOfRules(const _RuleContext(parseSelectors: true));
          }

          if (names.length != 1) anonLayerCount--;
          enclosingLayer = oldEnclosingLayer;
          var closeBraceLoc = current().start;
          if (!expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
            closeBraceLoc = 0;
          }
          return Rule(atStart, RAtLayer(names, rules, closeBraceLoc));
        }

        // Handle lack of a block.
        if (names.isNotEmpty && eat(T.semicolon)) {
          recordAtLayerRule(names);
          return Rule(atStart, RAtLayer(names, null, 0));
        }

        // Otherwise there's some kind of syntax error.
        switch (current().kind) {
          case T.endOfFile:
            expect(T.semicolon);
            recordAtLayerRule(names);
            return Rule(atStart, RAtLayer(names, null, 0));

          case T.closeBrace:
            expect(T.semicolon);
            if (!context.isTopLevel) {
              recordAtLayerRule(names);
              return Rule(atStart, RAtLayer(names, null, 0));
            }

          case T.openBrace:
            expect(T.semicolon);

          default:
            unexpected();
        }

      case 'media':
        final queries = parseMediaQueryListUntil((kind) => kind == T.openBrace);

        // Expect a block after the query.
        final matchingLoc = current().start;
        if (!expect(T.openBrace)) break abortRuleParser;

        // Push the "@media" conditions.
        enclosingAtMedia.add(queries);

        // Parse the block for this rule.
        final List<Rule> rules;
        if (context.isDeclarationList) {
          rules = parseListOfDeclarations(_ListOfDeclarationsOpts(
              canInlineNoOpNesting: context.canInlineNoOpNesting));
        } else {
          rules = parseListOfRules(const _RuleContext(parseSelectors: true));
        }

        // Pop the "@media" conditions.
        enclosingAtMedia.removeLast();

        var closeBraceLoc = current().start;
        if (!expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
          closeBraceLoc = 0;
        }

        return Rule(atStart, RAtMedia(queries, rules, closeBraceLoc));

      case 'scope':
        // Parse the start limit.
        List<ComplexSelector>? start;
        eat(T.whitespace);
        if (eat(T.openParen)) {
          start = parseSelectorList(
              const ParseSelectorOpts(stopOnCloseParen: true));
          if (start == null || !expect(T.closeParen)) break abortRuleParser;
          eat(T.whitespace);
        }

        // Parse the end limit.
        List<ComplexSelector>? end;
        if (equalFold(decoded(), 'to') && eat(T.ident)) {
          eat(T.whitespace);
          if (!expect(T.openParen)) break abortRuleParser;
          end = parseSelectorList(
              const ParseSelectorOpts(stopOnCloseParen: true));
          if (end == null || !expect(T.closeParen)) break abortRuleParser;
        }
        eat(T.whitespace);

        // Expect a block after the query.
        final matchingLoc = current().start;
        if (!expect(T.openBrace)) break abortRuleParser;

        // Parse the block for this rule.
        final List<Rule> rules;
        if (context.isDeclarationList) {
          rules = parseListOfDeclarations(_ListOfDeclarationsOpts(
              canInlineNoOpNesting: context.canInlineNoOpNesting));
        } else {
          rules = parseListOfRules(const _RuleContext(parseSelectors: true));
        }

        var closeBraceLoc = current().start;
        if (!expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
          closeBraceLoc = 0;
        }

        return Rule(atStart, RAtScope(start, end, rules, closeBraceLoc));

      default:
        if (kind == _atRuleUnknown && lowerAtToken == 'namespace') {
          // CSS namespaces are explicitly not supported by esbuild.
          log.warning(
              atStart, atLength, '"@namespace" rules are not supported');
        }
    }

    // Parse an unknown prelude.
    index = preludeStart;
    prelude:
    while (true) {
      switch (current().kind) {
        case T.openBrace || T.endOfFile:
          break prelude;

        case T.semicolon || T.closeBrace:
          final prelude = convertTokens(preludeStart, index);

          switch (kind) {
            case _atRuleQualifiedOrEmpty:
              // Parse a known at rule below.
              break prelude;

            case _atRuleEmpty || _atRuleUnknown:
              // Parse an unknown at rule.
              expect(T.semicolon);
              return Rule(atStart, RUnknownAt(atToken, prelude, null));

            default:
              // Report an error for rules that should have blocks.
              expect(T.openBrace);
              eat(T.semicolon);
              return Rule(atStart, RUnknownAt(atToken, prelude, null));
          }

        default:
          parseComponentValue();
      }
    }
    final prelude = convertTokens(preludeStart, index);
    final blockStart = index;

    switch (kind) {
      case _atRuleEmpty:
        // Report an error for rules that shouldn't have blocks.
        expect(T.semicolon);
        parseBlock(T.openBrace, T.closeBrace);
        final block = convertTokens(blockStart, index);
        return Rule(atStart, RUnknownAt(atToken, prelude, block));

      case _atRuleDeclarations:
        // Parse known rules whose blocks always consist of declarations.
        final matchingLoc = current().start;
        expect(T.openBrace);
        final rules = parseListOfDeclarations(const _ListOfDeclarationsOpts());
        var closeBraceLoc = current().start;
        if (!expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
          closeBraceLoc = 0;
        }

        // Handle local names for "@counter-style".
        if (prelude.length == 1 && lowerAtToken == 'counter-style') {
          final t = prelude[0];
          if (t.kind == T.ident) {
            prelude[0] = t.copyWith(
                kind: T.symbol, payloadIndex: symbolForName(t.loc, t.text).ref);
          }
        }

        return Rule(atStart, RKnownAt(atToken, prelude, rules, closeBraceLoc));

      case _atRuleInheritContext:
        // Parse known rules whose blocks consist of whatever the current
        // context is.
        final matchingLoc = current().start;
        expect(T.openBrace);

        // Parse the block for this rule.
        final List<Rule> rules;
        if (context.isDeclarationList) {
          rules = parseListOfDeclarations(_ListOfDeclarationsOpts(
              canInlineNoOpNesting: context.canInlineNoOpNesting));
        } else {
          rules = parseListOfRules(const _RuleContext(parseSelectors: true));
        }

        var closeBraceLoc = current().start;
        if (!expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
          closeBraceLoc = 0;
        }

        // Handle local names for "@container".
        if (prelude.isNotEmpty && lowerAtToken == 'container') {
          final t = prelude[0];
          if (t.kind == T.ident && !equalFold(t.text, 'not')) {
            prelude[0] = t.copyWith(
                kind: T.symbol, payloadIndex: symbolForName(t.loc, t.text).ref);
          }
        }

        return Rule(atStart, RKnownAt(atToken, prelude, rules, closeBraceLoc));

      case _atRuleQualifiedOrEmpty:
        final matchingLoc = current().start;
        if (eat(T.openBrace)) {
          final rules =
              parseListOfRules(const _RuleContext(parseSelectors: true));
          var closeBraceLoc = current().start;
          if (!expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
            closeBraceLoc = 0;
          }
          return Rule(
              atStart, RKnownAt(atToken, prelude, rules, closeBraceLoc));
        }
        expect(T.semicolon);
        return Rule(atStart, RKnownAt(atToken, prelude, null, 0));

      default:
        // Otherwise, parse an unknown rule.
        parseBlock(T.openBrace, T.closeBrace);
        final (block, _) = convertTokensHelper(blockStart, index, T.endOfFile,
            const _ConvertTokensOpts(allowImports: true));
        return Rule(atStart, RUnknownAt(atToken, prelude, block));
    }
  }

  String? expectValidLayerNameIdent() {
    final t = current();
    final text = decoded();
    if (!expect(T.ident)) return null;
    switch (text) {
      case 'initial' || 'inherit' || 'unset':
        log.warning(
            t.start, t.length, '"$text" cannot be used as a layer name');
        prevError = t.start;
        return null;
    }
    return text;
  }

  List<Token> convertTokens(int start, int end) {
    final (result, _) = convertTokensHelper(
        start, end, T.endOfFile, const _ConvertTokensOpts());
    return result;
  }

  /// Converts the lexer tokens in `[start, end)` up to the first [close]
  /// token, returning the result and the index after the [close] token.
  (List<Token>, int) convertTokensHelper(
      int start, int end, int close, _ConvertTokensOpts opts) {
    final result = <Token>[];
    var nextWhitespace = 0;

    // Enable verbatim whitespace mode when the first two non-whitespace
    // tokens are a CSS variable name followed by a colon (e.g.
    // "@supports (--foo: ) {}" must keep its whitespace).
    if (!opts.verbatimWhitespace) {
      for (var i = start; i < end; i++) {
        final t = tokens[i];
        if (t.kind == T.whitespace) continue;
        if (t.kind == T.ident && t.decodedText(contents).startsWith('--')) {
          for (var j = i + 1; j < end; j++) {
            final t = tokens[j];
            if (t.kind == T.whitespace) continue;
            if (t.kind == T.colon) {
              opts = opts.copyWith(verbatimWhitespace: true);
            }
            break;
          }
        }
        break;
      }
    }

    var i = start;
    while (i < end) {
      final t = tokens[i++];
      if (t.kind == close) break;
      var kind = t.kind;
      var text = t.decodedText(contents);
      var whitespace = nextWhitespace;
      var unitOffset = 0;
      var payloadIndex = 0;
      List<Token>? children;
      nextWhitespace = 0;

      // Warn about invalid "+" and "-" operators that break "calc()".
      if (opts.isInsideCalcFunction &&
          T.isNumeric(t.kind) &&
          result.isNotEmpty &&
          T.isNumeric(result.last.kind) &&
          (text.startsWith('+') || text.startsWith('-'))) {
        // "calc(1+2)" and "calc(1-2)" are invalid.
        log.warning(t.start, 1,
            'The "${text.substring(0, 1)}" operator only works if there is whitespace on both sides');
      }

      switch (t.kind) {
        case T.whitespace:
          if (result.isNotEmpty) {
            final last = result.length - 1;
            result[last] = result[last]
                .withWhitespace(result[last].whitespace | whitespaceAfter);
          }
          nextWhitespace = whitespaceBefore;
          continue;

        case T.delimPlus || T.delimMinus:
          // Warn about invalid "+" and "-" operators that break "calc()".
          if (opts.isInsideCalcFunction && i < end) {
            if (result.isEmpty || result.last.kind == T.comma) {
              // "calc(-(1 + 2))" is invalid.
              log.warning(t.start, t.length,
                  '"$text" can only be used as an infix operator, not a prefix operator');
            } else if (whitespace != whitespaceBefore ||
                tokens[i].kind != T.whitespace) {
              // "calc(1- 2)" and "calc(1 -(2))" are invalid.
              log.warning(t.start, t.length,
                  'The "$text" operator only works if there is whitespace on both sides');
            }
          }

        case T.number:
          if (minifySyntax) {
            final mangled = mangleNumber(text);
            if (mangled != null) text = mangled;
          }

        case T.percentage:
          if (minifySyntax) {
            final mangled = mangleNumber(text.substring(0, text.length - 1));
            if (mangled != null) text = '$mangled%';
          }

        case T.dimension:
          unitOffset = t.unitOffset;

          if (minifySyntax) {
            final mangled = mangleNumber(text.substring(0, unitOffset));
            if (mangled != null) {
              text = mangled + text.substring(unitOffset);
              unitOffset = mangled.length;
            }

            final dim = mangleDimension(
                text.substring(0, unitOffset), text.substring(unitOffset));
            if (dim != null) {
              text = dim.$1 + dim.$2;
              unitOffset = dim.$1.length;
            }
          }

        case T.url:
          payloadIndex = importRecords.length;
          importRecords.add(ImportRecord(text, t.start, t.end,
              isUrl: true, isUnused: !opts.allowImports));
          text = '';

        case T.function:
          final originalStart = t.start;
          var nestedOpts = opts;
          if (equalFold(text, 'var')) {
            // CSS variables require verbatim whitespace for correctness.
            nestedOpts = nestedOpts.copyWith(verbatimWhitespace: true);
          }
          if (equalFold(text, 'calc')) {
            nestedOpts = nestedOpts.copyWith(isInsideCalcFunction: true);
          }
          final (nested, rest) =
              convertTokensHelper(i, end, T.closeParen, nestedOpts);
          i = rest;
          children = nested;

          var token = Token(
              kind: kind,
              text: text,
              loc: t.start,
              children: children,
              whitespace: whitespace);

          // Apply "calc" simplification rules when minifying.
          if (minifySyntax && equalFold(token.text, 'calc')) {
            token = tryToReduceCalcExpression(token);
          }

          // Treat a URL function call with a string just like a URL token.
          if (equalFold(token.text, 'url') &&
              nested.length == 1 &&
              nested[0].kind == T.string) {
            token = token.copyWith(
                kind: T.url,
                text: '',
                children: null,
                payloadIndex: importRecords.length);
            importRecords.add(ImportRecord(
                nested[0].text, originalStart, tokens[rest - 1].end,
                isUrl: true, isUnused: !opts.allowImports));
          }
          result.add(token);
          continue;

        case T.openParen:
          final (nested, rest) =
              convertTokensHelper(i, end, T.closeParen, opts);
          i = rest;
          children = nested;

        case T.openBrace:
          final (nested, rest) =
              convertTokensHelper(i, end, T.closeBrace, opts);
          i = rest;

          // Pretty-printing: insert leading and trailing whitespace when not
          // minifying.
          if (!opts.verbatimWhitespace &&
              !minifyWhitespace &&
              nested.isNotEmpty) {
            nested[0] = nested[0]
                .withWhitespace(nested[0].whitespace | whitespaceBefore);
            final last = nested.length - 1;
            nested[last] = nested[last]
                .withWhitespace(nested[last].whitespace | whitespaceAfter);
          }
          children = nested;

        case T.openBracket:
          final (nested, rest) =
              convertTokensHelper(i, end, T.closeBracket, opts);
          i = rest;
          children = nested;
      }

      result.add(Token(
        kind: kind,
        text: text,
        loc: t.start,
        children: children,
        payloadIndex: payloadIndex,
        unitOffset: unitOffset,
        whitespace: whitespace,
      ));
    }

    if (!opts.verbatimWhitespace) {
      for (var i = 0; i < result.length; i++) {
        var ws = result[i].whitespace;

        // Always remove leading and trailing whitespace.
        if (i == 0) ws &= ~whitespaceBefore;
        if (i + 1 == result.length) ws &= ~whitespaceAfter;

        if (result[i].kind == T.comma) {
          // Assume that whitespace can always be removed before a comma.
          ws &= ~whitespaceBefore;
          if (i > 0) {
            result[i - 1] = result[i - 1]
                .withWhitespace(result[i - 1].whitespace & ~whitespaceAfter);
          }

          // Assume whitespace can always be added after a comma.
          if (minifyWhitespace) {
            ws &= ~whitespaceAfter;
            if (i + 1 < result.length) {
              result[i + 1] = result[i + 1]
                  .withWhitespace(result[i + 1].whitespace & ~whitespaceBefore);
            }
          } else {
            ws |= whitespaceAfter;
            if (i + 1 < result.length) {
              result[i + 1] = result[i + 1]
                  .withWhitespace(result[i + 1].whitespace | whitespaceBefore);
            }
          }
        }
        result[i] = result[i].withWhitespace(ws);
      }
    }

    // Insert an explicit whitespace token if we're in verbatim mode and all
    // tokens were whitespace.
    if (opts.verbatimWhitespace &&
        result.isEmpty &&
        nextWhitespace == whitespaceBefore) {
      result.add(const Token(kind: T.whitespace));
    }

    return (result, i);
  }

  Rule parseSelectorRule(bool isTopLevel, ParseSelectorOpts opts) {
    final preludeStart = index;

    // Try parsing the prelude as a selector list.
    final list = parseSelectorList(opts);
    if (list != null) {
      var canInlineNoOpNesting = true;
      for (final sel in list) {
        // "a, b::before { & { color: red } }" is ":is(a, b::before)", which
        // only applies to "a": pseudo-elements are not valid within ":is()".
        if (sel.usesPseudoElement()) {
          canInlineNoOpNesting = false;
          break;
        }
      }
      final selector = RSelector(list, const [], 0);
      final matchingLoc = current().start;
      if (expect(T.openBrace)) {
        inSelectorSubtree++;
        selector.rules = parseListOfDeclarations(_ListOfDeclarationsOpts(
            canInlineNoOpNesting: canInlineNoOpNesting));
        inSelectorSubtree--;
        final closeBraceLoc = current().start;
        if (expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
          selector.closeBraceLoc = closeBraceLoc;
        }
        return Rule(tokens[preludeStart].start, selector);
      }
    }

    index = preludeStart;

    // Otherwise, parse a generic qualified rule.
    return parseQualifiedRule(
        isAlreadyInvalid: true,
        isTopLevel: isTopLevel,
        isDeclarationContext: opts.isDeclarationContext);
  }

  Rule parseQualifiedRule(
      {bool isAlreadyInvalid = false,
      bool isTopLevel = false,
      bool isDeclarationContext = false}) {
    final preludeStart = index;
    final preludeLoc = current().start;

    loop:
    while (true) {
      switch (current().kind) {
        case T.openBrace || T.endOfFile:
          break loop;

        case T.closeBrace:
          if (!isTopLevel) break loop;

        case T.semicolon:
          if (isDeclarationContext) {
            return Rule(preludeLoc,
                RBadDeclaration(convertTokens(preludeStart, index)));
          }
      }

      parseComponentValue();
    }

    final qualified =
        RQualified(convertTokens(preludeStart, index), const [], 0);

    final matchingLoc = current().start;
    if (eat(T.openBrace)) {
      qualified.rules =
          parseListOfDeclarations(const _ListOfDeclarationsOpts());
      final closeBraceLoc = current().start;
      if (expectWithMatchingLoc(T.closeBrace, matchingLoc)) {
        qualified.closeBraceLoc = closeBraceLoc;
      }
    } else if (!isAlreadyInvalid) {
      expect(T.openBrace);
    }

    return Rule(preludeLoc, qualified);
  }

  /// esbuild `scanForEndOfRule`: the scan result and the token index.
  (int, int) scanForEndOfRule() {
    final stack = <int>[];

    // Small state machine to recognize "--foo:" (custom properties may
    // contain "{...}" blocks, e.g. JSON).
    const customPropIdent = 0;
    const customPropColon = 1;
    const customPropAccept = 2;
    const customPropReject = 3;
    var customProp = customPropIdent;

    for (var i = index; i < tokens.length; i++) {
      final t = tokens[i];
      if (customProp < customPropAccept) {
        switch (customProp) {
          case customPropIdent:
            if (t.kind == T.ident && contents.startsWith('--', t.start)) {
              customProp = customPropColon;
            } else if (t.kind != T.whitespace) {
              customProp = customPropReject;
            }
          case customPropColon:
            if (t.kind == T.colon) {
              customProp = customPropAccept;
            } else if (t.kind != T.whitespace) {
              customProp = customPropReject;
            }
        }
      }

      switch (t.kind) {
        case T.semicolon:
          if (stack.isEmpty) return (_endOfRuleSemicolon, i);

        case T.function || T.openParen:
          stack.add(T.closeParen);

        case T.openBracket:
          stack.add(T.closeBracket);

        case T.openBrace:
          if (stack.isEmpty && customProp != customPropAccept) {
            return (_endOfRuleOpenBrace, i);
          }
          stack.add(T.closeBrace);

        case T.closeParen || T.closeBracket:
          if (stack.isNotEmpty && t.kind == stack.last) stack.removeLast();

        case T.closeBrace:
          if (stack.isNotEmpty && t.kind == stack.last) {
            stack.removeLast();
          } else {
            return (_endOfRuleUnknown, -1);
          }
      }
    }

    return (_endOfRuleUnknown, -1);
  }

  Rule parseDeclaration() {
    // Parse the key.
    final keyStart = index;
    final keyToken = tokens[keyStart];
    final keyIsIdent = expect(T.ident);
    var ok = false;
    if (keyIsIdent) {
      eat(T.whitespace);
      ok = eat(T.colon);
    }

    // Parse the value.
    final valueStart = index;
    stop:
    while (true) {
      switch (current().kind) {
        case T.endOfFile || T.semicolon || T.closeBrace:
          break stop;
        default:
          parseComponentValue();
      }
    }

    // Stop now if this is not a valid declaration.
    if (!ok) {
      if (keyIsIdent) {
        final end = keyToken.end;
        if (end > prevError) {
          prevError = end;
          log.warning(end, 0, 'Expected ":"');
        }
      }
      return Rule(
          keyToken.start, RBadDeclaration(convertTokens(keyStart, index)));
    }

    final keyText = keyToken.decodedText(contents);
    var valueEnd = index;
    final verbatimWhitespace = keyText.startsWith('--');

    // Remove trailing "!important".
    var important = false;
    var i = valueEnd - 1;
    if (i >= valueStart && tokens[i].kind == T.whitespace) i--;
    if (i >= valueStart &&
        tokens[i].kind == T.ident &&
        equalFold(tokens[i].decodedText(contents), 'important')) {
      i--;
      if (i >= valueStart && tokens[i].kind == T.whitespace) i--;
      if (i >= valueStart && tokens[i].kind == T.delimExclamation) {
        valueEnd = i;
        important = true;
      }
    }

    final (result, _) = convertTokensHelper(
        valueStart,
        valueEnd,
        T.endOfFile,
        _ConvertTokensOpts(
          allowImports: true,
          // CSS variables require verbatim whitespace for correctness.
          verbatimWhitespace: verbatimWhitespace,
        ));

    // Insert or remove whitespace before the first token.
    if (!verbatimWhitespace && result.isNotEmpty) {
      if (minifyWhitespace) {
        result[0] =
            result[0].withWhitespace(result[0].whitespace & ~whitespaceBefore);
      } else {
        result[0] =
            result[0].withWhitespace(result[0].whitespace | whitespaceBefore);
      }
    }

    final lowerKeyText = keyText.toLowerCase();
    final key = knownDeclarations[lowerKeyText] ?? D.unknown;

    // Attempt to point out trivial typos.
    if (key == D.unknown) {
      final corrected = maybeCorrectDeclarationTypo(lowerKeyText);
      if (corrected != null) {
        log.warning(keyToken.start, keyToken.length,
            '"$keyText" is not a known CSS property (did you mean "$corrected"?)');
      }
    }

    return Rule(
        keyToken.start,
        RDeclaration(
            key, keyText, keyToken.start, keyToken.end, result, important));
  }

  void parseComponentValue() {
    switch (current().kind) {
      case T.function:
        parseBlock(T.function, T.closeParen);
      case T.openParen:
        parseBlock(T.openParen, T.closeParen);
      case T.openBrace:
        parseBlock(T.openBrace, T.closeBrace);
      case T.openBracket:
        parseBlock(T.openBracket, T.closeBracket);
      case T.endOfFile:
        unexpected();
      default:
        advance();
    }
  }

  void parseBlock(int open, int close) {
    final matchingStart = current().end - 1;
    if (expect(open)) {
      while (!eat(close)) {
        if (peek(T.endOfFile)) {
          expectWithMatchingLoc(close, matchingStart);
          return;
        }
        parseComponentValue();
      }
    }
  }
}

/// esbuild `DeadRuleRemover`: removes duplicate rules back to front, keeping
/// the last copy, and rules whose selectors can never match.
final class DeadRuleRemover {
  DeadRuleRemover(this._importRecords);

  final List<ImportRecord> _importRecords;
  final Map<int, List<(R, int)>> _entries = {};
  int _calls = 0;

  /// The linker calls this for each file, from the last one to the first.
  List<Rule> removeDeadRulesInPlace(List<Rule> rules) {
    final call = _calls++;
    final n = rules.length;
    var start = n;
    skipRule:
    for (var i = n - 1; i >= 0; i--) {
      final rule = rules[i];

      // Remove rules with selectors that don't apply to anything (":is()").
      final data = rule.data;
      if (data is RSelector && _allSelectorsAreDead(data.selectors)) {
        continue skipRule;
      }

      // For duplicate rules, omit all but the last copy.
      final hash = data.hash();
      if (hash != null) {
        final entry = _entries.putIfAbsent(hash, () => []);
        for (final (current, otherCall) in entry) {
          // A rule of another file.
          if (otherCall != call) crossFileImportRecords = _importRecords;
          final equal = data.equal(current);
          crossFileImportRecords = null;
          if (equal) continue skipRule;
        }
        entry.add((data, call));
      }

      start--;
      rules[start] = rule;
    }
    return rules.sublist(start);
  }
}

bool _containsDeadSelectors(List<CompoundSelector> selectors) {
  for (final sel in selectors) {
    for (final ss in sel.subclassSelectors) {
      final pseudo = ss.data;
      if (pseudo is SSPseudoClassWithSelectorList &&
          pseudo.selectors.isEmpty &&
          (pseudo.kind == PseudoClassKind.is_ ||
              pseudo.kind == PseudoClassKind.where)) {
        // ":is()" and ":where()" never match anything when empty.
        return true;
      }
    }
  }
  return false;
}

bool _allSelectorsAreDead(List<ComplexSelector> selectors) {
  for (final sel in selectors) {
    if (!_containsDeadSelectors(sel.selectors)) return false;
  }
  return true;
}

// Reference: https://developer.mozilla.org/en-US/docs/Web/HTML/Element
const Set<String> _nonDeprecatedElementsSupportedByIE7 = {
  'a', 'abbr', 'address', 'area', 'b', 'base', 'blockquote', 'body', 'br', //
  'button', 'caption', 'cite', 'code', 'col', 'colgroup', 'dd', 'del', 'dfn',
  'div', 'dl', 'dt', 'em', 'embed', 'fieldset', 'form', 'h1', 'h2', 'h3', 'h4',
  'h5', 'h6', 'head', 'hr', 'html', 'i', 'iframe', 'img', 'input', 'ins',
  'kbd', 'label', 'legend', 'li', 'link', 'map', 'menu', 'meta', 'noscript',
  'object', 'ol', 'optgroup', 'option', 'p', 'param', 'pre', 'q', 'ruby', 's',
  'samp', 'script', 'select', 'small', 'span', 'strong', 'style', 'sub', 'sup',
  'table', 'tbody', 'td', 'textarea', 'tfoot', 'th', 'thead', 'title', 'tr',
  'u', 'ul', 'var',
};

/// Whether all of these selectors very likely work in any browser a user
/// might reasonably be using (IE 7 and above), so that merging rules with
/// them cannot make a browser drop the merged rule.
bool isSafeSelectors(List<ComplexSelector> complexSelectors) {
  for (final complex in complexSelectors) {
    for (final compound in complex.selectors) {
      // Bail because this is an extension: https://drafts.csswg.org/css-nesting-1/
      if (compound.nestingSelectorLocs.isNotEmpty) return false;

      // "Before Internet Explorer 10, the combinator only works in standards mode".
      if (compound.combinator.byte != 0) return false;

      final ts = compound.typeSelector;
      if (ts != null) {
        // Bail if we hit a namespace, which doesn't work in IE before version 9.
        if (ts.namespacePrefix != null) return false;

        // Bail if this element is either deprecated or not supported in IE 7.
        if (ts.name.kind == T.ident &&
            !_nonDeprecatedElementsSupportedByIE7.contains(ts.name.text)) {
          return false;
        }
      }

      for (final ss in compound.subclassSelectors) {
        switch (ss.data) {
          case final SSAttribute s:
            // Bail if we hit a case modifier, which doesn't work in IE at all.
            if (s.matcherModifier != 0) return false;

          case final SSPseudoClass s:
            // Bail if this pseudo class doesn't match a hard-coded list that's
            // known to work everywhere.
            if (s.args == null && !s.isElement) {
              switch (s.name) {
                case 'active' ||
                      'first-child' ||
                      'hover' ||
                      'link' ||
                      'visited':
                  continue;
              }
            }
            return false;

          case SSPseudoClassWithSelectorList():
            // These definitely don't work in IE 7.
            return false;

          default:
        }
      }
    }
  }
  return true;
}

/// esbuild `shiftDot`.
String? shiftDot(String text, int dotOffset) {
  // This doesn't handle numbers with exponents.
  if (text.contains('e') || text.contains('E')) return null;

  // Handle a leading sign.
  var sign = '';
  if (text.isNotEmpty && (text[0] == '-' || text[0] == '+')) {
    sign = text.substring(0, 1);
    text = text.substring(1);
  }

  // Remove the dot.
  var dot = text.indexOf('.');
  if (dot == -1) {
    dot = text.length;
  } else {
    text = text.substring(0, dot) + text.substring(dot + 1);
  }

  // Move the dot.
  dot += dotOffset;

  // Remove any leading zeros before the dot.
  while (text.isNotEmpty && dot > 0 && text[0] == '0') {
    text = text.substring(1);
    dot--;
  }

  // Remove any trailing zeros after the dot.
  while (text.isNotEmpty && text.length > dot && text[text.length - 1] == '0') {
    text = text.substring(0, text.length - 1);
  }

  // Does this number have no fractional component?
  if (dot >= text.length) {
    final trailingZeros = '0' * (dot - text.length);
    return '$sign$text$trailingZeros';
  }

  // Potentially add leading zeros.
  if (dot < 0) {
    text = '0' * -dot + text;
    dot = 0;
  }

  // Insert the dot again.
  return '$sign${text.substring(0, dot)}.${text.substring(dot)}';
}

/// esbuild `mangleDimension`: the new (value, unit), or null.
(String, String)? mangleDimension(String value, String unit) {
  const msLen = 2;
  const sLen = 1;

  // Mangle times: https://developer.mozilla.org/en-US/docs/Web/CSS/time
  if (equalFold(unit, 'ms')) {
    final shifted = shiftDot(value, -3);
    if (shifted != null && shifted.length + sLen < value.length + msLen) {
      // Convert "ms" to "s" if shorter.
      return (shifted, 's');
    }
  }
  if (equalFold(unit, 's')) {
    final shifted = shiftDot(value, 3);
    if (shifted != null && shifted.length + msLen < value.length + sLen) {
      // Convert "s" to "ms" if shorter.
      return (shifted, 'ms');
    }
  }

  return null;
}

/// esbuild `mangleNumber`: the shorter text, or null when unchanged.
String? mangleNumber(String t) {
  final original = t;

  final dot = t.indexOf('.');
  if (dot != -1) {
    // Remove trailing zeros.
    while (t.isNotEmpty && t.codeUnitAt(t.length - 1) == 0x30) {
      t = t.substring(0, t.length - 1);
    }

    // Remove the decimal point if it's unnecessary.
    if (dot + 1 == t.length) {
      t = t.substring(0, dot);
      if (t == '' || t == '+' || t == '-') t += '0';
    } else {
      // Remove a leading zero.
      if (t.length >= 3 &&
          t[0] == '0' &&
          t[1] == '.' &&
          _isDigit(t.codeUnitAt(2))) {
        t = t.substring(1);
      } else if (t.length >= 4 &&
          (t[0] == '+' || t[0] == '-') &&
          t[1] == '0' &&
          t[2] == '.' &&
          _isDigit(t.codeUnitAt(3))) {
        t = t.substring(0, 1) + t.substring(2);
      }
    }
  }

  return t != original ? t : null;
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
