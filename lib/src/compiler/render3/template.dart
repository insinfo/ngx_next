// Ported from angular/packages/compiler/src/render3/view/template.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * `ParseTemplateOptions` / `ParsedTemplate` are classes with nullable fields (TS: optional
//   properties). `ParsedTemplate.commentNodes` is `null` unless `collectCommentNodes` is set
//   (TS: `undefined`).
// * Interpolation delimiters are fixed to `{{`/`}}` in this version of Angular (there is no
//   `interpolation` option any more), so there is no such option here either.
// ignore_for_file: constant_identifier_names

import '../expression_parser/lexer.dart' show Lexer;
import '../expression_parser/parser.dart' show Parser;
import '../i18n/meta.dart' show I18nMetaVisitor;
import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_parser.dart' show HtmlParser;
import '../ml_parser/html_whitespaces.dart' show WhitespaceVisitor;
import '../ml_parser/lexer.dart' show LexerRange, TokenizeOptions;
import '../parse_util.dart' show ParseError;
import '../schema/dom_element_schema_registry.dart'
    show DomElementSchemaRegistry;
import '../template_parser/binding_parser.dart' show BindingParser;
import 'angular_dart_dialect.dart' show angularDartTemplateNodes;
import 'r3_ast.dart' as t;
import 'r3_template_transform.dart' show Render3ParseOptions, htmlAstToRender3Ast;

const List<String> LEADING_TRIVIA_CHARS = <String>[' ', '\n', '\r', '\t'];

/// Options that can be used to modify how a template is parsed by `parseTemplate()`.
class ParseTemplateOptions {
  const ParseTemplateOptions({
    this.preserveWhitespaces,
    this.preserveLineEndings,
    this.preserveSignificantWhitespace,
    this.range,
    this.escapedString,
    this.leadingTriviaChars,
    this.enableI18nLegacyMessageIdFormat,
    this.i18nNormalizeLineEndingsInICUs,
    this.alwaysAttemptHtmlToR3AstConversion,
    this.collectCommentNodes,
    this.enableBlockSyntax,
    this.enableLetSyntax,
    this.angularDart = false,
  });

  /// Include whitespace nodes in the parsed output.
  final bool? preserveWhitespaces;

  /// Preserve original line endings instead of normalizing '\r\n' endings to '\n'.
  final bool? preserveLineEndings;

  /// Preserve whitespace significant to rendering.
  final bool? preserveSignificantWhitespace;

  /// The start and end point of the text to parse within the `source` string.
  /// The entire `source` string is parsed if this is not provided.
  final LexerRange? range;

  /// If this text is stored in a JavaScript string, then we have to deal with escape sequences.
  ///
  /// **Example 1:**
  ///
  /// ```
  /// "abc\"def\nghi"
  /// ```
  ///
  /// - The `\"` must be converted to `"`.
  /// - The `\n` must be converted to a new line character in a token,
  ///   but it should not increment the current line for source mapping.
  ///
  /// **Example 2:**
  ///
  /// ```
  /// "abc\
  ///  def"
  /// ```
  ///
  /// The line continuation (`\` followed by a newline) should be removed from a token
  /// but the new line should increment the current line for source mapping.
  final bool? escapedString;

  /// An array of characters that should be considered as leading trivia.
  /// Leading trivia are characters that are not important to the developer, and so should not be
  /// included in source-map segments.  A common example is whitespace.
  final List<String>? leadingTriviaChars;

  /// Render `$localize` message ids with additional legacy message ids.
  ///
  /// This option defaults to `true` but in the future the default will be flipped.
  ///
  /// For now set this option to false if you have migrated the translation files to use the new
  /// `$localize` message id format and you are not using compile time translation merging.
  final bool? enableI18nLegacyMessageIdFormat;

  /// If this text is stored in an external template (e.g. via `templateUrl`) then we need to decide
  /// whether or not to normalize the line-endings (from `\r\n` to `\n`) when processing ICU
  /// expressions.
  ///
  /// If `true` then we will normalize ICU expression line endings.
  /// The default is `false`, but this will be switched in a future major release.
  final bool? i18nNormalizeLineEndingsInICUs;

  /// Whether to always attempt to convert the parsed HTML AST to an R3 AST, despite HTML or i18n
  /// Meta parse errors.
  ///
  ///
  /// This option is useful in the context of the language service, where we want to get as much
  /// information as possible, despite any errors in the HTML. As an example, a user may be adding
  /// a new tag and expecting autocomplete on that tag. In this scenario, the HTML is in an errored
  /// state, as there is an incomplete open tag. However, we're still able to convert the HTML AST
  /// nodes to R3 AST nodes in order to provide information for the language service.
  ///
  /// Note that even when `true` the HTML parse and i18n errors are still appended to the errors
  /// output, but this is done after converting the HTML AST to R3 AST.
  final bool? alwaysAttemptHtmlToR3AstConversion;

  /// Include HTML Comment nodes in a top-level comments array on the returned R3 AST.
  ///
  /// This option is required by tooling that needs to know the location of comment nodes within the
  /// AST. A concrete example is @angular-eslint which requires this in order to enable
  /// "eslint-disable" comments within HTML templates, which then allows users to turn off specific
  /// rules on a case by case basis, instead of for their whole project within a configuration file.
  final bool? collectCommentNodes;

  /// Whether the @ block syntax is enabled.
  final bool? enableBlockSyntax;

  /// Whether the `@let` syntax is enabled.
  final bool? enableLetSyntax;

  /// Parses an AngularDart template (ngx_next extension, see
  /// `angular_dart_dialect.dart`): no blocks, `@let` or ICU expressions,
  /// `<template>` is `<ng-template>`, and whitespace is minimized as
  /// AngularDart does unless [preserveWhitespaces].
  final bool angularDart;
}

/// Parse a template into render3 `Node`s and additional metadata, with no other dependencies.
///
/// [template] text of the template to parse
/// [templateUrl] URL to use for source mapping of the parsed template
/// [options] options to modify how the template is parsed
ParsedTemplate parseTemplate(
  String template,
  String templateUrl, [
  ParseTemplateOptions options = const ParseTemplateOptions(),
]) {
  final preserveWhitespaces = options.preserveWhitespaces;
  final bindingParser = makeBindingParser(namedArguments: options.angularDart);
  final htmlParser = HtmlParser();
  final parseResult = htmlParser.parse(
    template,
    templateUrl,
    TokenizeOptions(
      leadingTriviaChars: options.leadingTriviaChars ?? LEADING_TRIVIA_CHARS,
      range: options.range,
      escapedString: options.escapedString,
      i18nNormalizeLineEndingsInICUs: options.i18nNormalizeLineEndingsInICUs,
      preserveLineEndings: options.preserveLineEndings,
      tokenizeExpansionForms: !options.angularDart,
      tokenizeBlocks: !options.angularDart && (options.enableBlockSyntax ?? true),
      tokenizeLet: !options.angularDart && (options.enableLetSyntax ?? true),
    ),
  );

  if (options.alwaysAttemptHtmlToR3AstConversion != true &&
      parseResult.errors.isNotEmpty) {
    final parsedTemplate = ParsedTemplate(
      preserveWhitespaces: preserveWhitespaces,
      errors: parseResult.errors,
      nodes: [],
      styleUrls: [],
      styles: [],
      ngContentSelectors: [],
    );
    if (options.collectCommentNodes == true) {
      parsedTemplate.commentNodes = [];
    }
    return parsedTemplate;
  }

  var rootNodes = parseResult.rootNodes;

  // We need to use the same `retainEmptyTokens` value for both parses to avoid
  // causing a mismatch when reusing source spans, even if the
  // `preserveSignificantWhitespace` behavior is different between the two
  // parses.
  final retainEmptyTokens = !(options.preserveSignificantWhitespace ?? true);

  // process i18n meta information (scan attributes, generate ids)
  // before we run whitespace removal process, because existing i18n
  // extraction process (ng extract-i18n) relies on a raw content to generate
  // message ids
  //
  final i18nMetaVisitor = I18nMetaVisitor(
    keepI18nAttrs: preserveWhitespaces != true,
    enableI18nLegacyMessageIdFormat: options.enableI18nLegacyMessageIdFormat ?? false,
    preserveSignificantWhitespace: options.preserveSignificantWhitespace ?? true,
    retainEmptyTokens: retainEmptyTokens,
  );
  final i18nMetaResult = i18nMetaVisitor.visitAllWithErrors(rootNodes);

  if (options.alwaysAttemptHtmlToR3AstConversion != true && i18nMetaResult.errors.isNotEmpty) {
    final parsedTemplate = ParsedTemplate(
      preserveWhitespaces: preserveWhitespaces,
      errors: i18nMetaResult.errors,
      nodes: [],
      styleUrls: [],
      styles: [],
      ngContentSelectors: [],
    );
    if (options.collectCommentNodes == true) {
      parsedTemplate.commentNodes = [];
    }
    return parsedTemplate;
  }
  rootNodes = i18nMetaResult.rootNodes;
  final i18nMetaErrors = i18nMetaResult.errors;

  if (options.angularDart) {
    rootNodes = angularDartTemplateNodes(rootNodes, preserveWhitespace: preserveWhitespaces == true);
  } else if (preserveWhitespaces != true) {
    // Always preserve significant whitespace here because this is used to generate the `goog.getMsg`
    // and `$localize` calls which should retain significant whitespace in order to render the
    // correct output. We let this diverge from the message IDs generated earlier which might not
    // have preserved significant whitespace.
    //
    // This should use `visitAllWithSiblings` to set `WhitespaceVisitor` context correctly, however
    // there is an existing bug where significant whitespace is not properly retained in the JS
    // output of leading/trailing whitespace for ICU messages due to the existing lack of context\
    // in `WhitespaceVisitor`. Using `visitAllWithSiblings` here would fix that bug and retain the
    // whitespace, however it would also change the runtime representation which we don't want to do
    // right now.
    rootNodes = html
        .visitAll(
          WhitespaceVisitor(
            /* preserveSignificantWhitespace */ true,
            /* originalNodeMap */ null,
            /* requireContext */ false,
          ),
          rootNodes,
        )
        .cast<html.Node>()
        .toList();

    // run i18n meta visitor again in case whitespaces are removed (because that might affect
    // generated i18n message content) and first pass indicated that i18n content is present in a
    // template. During this pass i18n IDs generated at the first pass will be preserved, so we can
    // mimic existing extraction process (ng extract-i18n)
    if (i18nMetaVisitor.hasI18nMeta) {
      rootNodes = html
          .visitAll(
            I18nMetaVisitor(
              keepI18nAttrs: false,
              preserveSignificantWhitespace: true,
              retainEmptyTokens: retainEmptyTokens,
            ),
            rootNodes,
          )
          .cast<html.Node>()
          .toList();
    }
  }

  final r3Result = htmlAstToRender3Ast(
    rootNodes,
    bindingParser,
    Render3ParseOptions(
        collectCommentNodes: options.collectCommentNodes == true, angularDart: options.angularDart),
  );
  final errors = r3Result.errors;
  errors.addAll([...parseResult.errors, ...i18nMetaErrors]);

  final parsedTemplate = ParsedTemplate(
    preserveWhitespaces: preserveWhitespaces,
    errors: errors.isNotEmpty ? errors : null,
    nodes: r3Result.nodes,
    styleUrls: r3Result.styleUrls,
    styles: r3Result.styles,
    ngContentSelectors: r3Result.ngContentSelectors,
  );

  if (options.collectCommentNodes == true) {
    parsedTemplate.commentNodes = r3Result.commentNodes;
  }
  return parsedTemplate;
}

final DomElementSchemaRegistry _elementRegistry = DomElementSchemaRegistry();

/// Construct a `BindingParser` with a default configuration.
BindingParser makeBindingParser({bool namedArguments = false}) {
  return BindingParser(Parser(Lexer(), namedArguments: namedArguments), _elementRegistry, []);
}

/// Information about the template which was extracted during parsing.
///
/// This contains the actual parsed template as well as any metadata collected during its parsing,
/// some of which might be useful for re-parsing the template with different options.
class ParsedTemplate {
  ParsedTemplate({
    this.preserveWhitespaces,
    required this.errors,
    required this.nodes,
    required this.styleUrls,
    required this.styles,
    required this.ngContentSelectors,
    this.commentNodes,
  });

  /// Include whitespace nodes in the parsed output.
  bool? preserveWhitespaces;

  /// Any errors from parsing the template the first time.
  ///
  /// `null` if there are no errors. Otherwise, the array of errors is guaranteed to be non-empty.
  List<ParseError>? errors;

  /// The template AST, parsed from the template.
  List<t.Node> nodes;

  /// Any styleUrls extracted from the metadata.
  List<String> styleUrls;

  /// Any inline styles extracted from the metadata.
  List<String> styles;

  /// Any ng-content selectors extracted from the template.
  List<String> ngContentSelectors;

  /// Any R3 Comment Nodes extracted from the template when the `collectCommentNodes` parse template
  /// option is enabled.
  List<t.Comment>? commentNodes;
}
