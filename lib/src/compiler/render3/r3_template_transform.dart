// Ported from angular/packages/compiler/src/render3/r3_template_transform.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * i18n is not ported yet. `isI18nRootNode` recognises i18n meta objects implementing
//   [I18nRootMessage] (see util.dart). Since nothing produces such objects yet (the
//   `I18nMetaVisitor` is not ported), `visitExpansion` returns `null` for every ICU, exactly like
//   TS does for an ICU without i18n meta.
//   TODO(i18n): ICUs are only converted to `t.Icu` once the i18n meta pass is ported.
// * `Render3ParseResult.commentNodes` is `null` when comment nodes are not collected (TS:
//   `undefined`).
// ignore_for_file: constant_identifier_names

import '../expression_parser/ast.dart'
    show BindingType, EmptyExpr, ParsedEvent, ParsedProperty, ParsedVariable;
import '../expression_parser/parser.dart' show ExpressionInterpolatedToken;
import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_whitespaces.dart' show replaceNgsp;
import '../ml_parser/tags.dart' show isNgTemplate, splitNsName;
import '../parse_util.dart' show ParseError, ParseErrorLevel, ParseSourceSpan;
import '../template_parser/binding_parser.dart' show BindingParser;
import '../template_parser/template_preparser.dart'
    show PreparsedElementType, preparseElement;
import 'r3_ast.dart' as t;
import 'r3_boundaries.dart'
    show createBoundaryBlock, isConnectedBoundaryErrorBlock;
import 'r3_content_blocks.dart' show createContentBlock;
import 'r3_control_flow.dart'
    show
        createForLoop,
        createIfBlock,
        createSwitchBlock,
        isConnectedForLoopBlock,
        isConnectedIfLoopBlock;
import 'r3_deferred_blocks.dart'
    show createDeferredBlock, isConnectedDeferLoopBlock;
import 'util.dart'
    show
        I18N_ICU_VAR_PREFIX,
        I18nRootMessage,
        isI18nRootNode,
        isStyleUrlResolvable;

final RegExp _BIND_NAME_REGEXP =
    RegExp(r'^(?:(bind-)|(let-)|(ref-|#)|(on-)|(bindon-)|(@))(.*)$');

// Group 1 = "bind-"
const int _KW_BIND_IDX = 1;
// Group 2 = "let-"
const int _KW_LET_IDX = 2;
// Group 3 = "ref-/#"
const int _KW_REF_IDX = 3;
// Group 4 = "on-"
const int _KW_ON_IDX = 4;
// Group 5 = "bindon-"
const int _KW_BINDON_IDX = 5;
// Group 6 = "@"
const int _KW_AT_IDX = 6;
// Group 7 = the identifier after "bind-", "let-", "ref-/#", "on-", "bindon-" or "@"
const int _IDENT_KW_IDX = 7;

class _BindingDelims {
  const _BindingDelims(this.start, this.end);

  final String start;
  final String end;
}

abstract final class _BINDING_DELIMS {
  static const _BindingDelims BANANA_BOX = _BindingDelims('[(', ')]');
  static const _BindingDelims PROPERTY = _BindingDelims('[', ']');
  static const _BindingDelims EVENT = _BindingDelims('(', ')');
}

const String _TEMPLATE_ATTR_PREFIX = '*';

// Result of the html AST to Ivy AST transformation
class Render3ParseResult {
  Render3ParseResult({
    required this.nodes,
    required this.errors,
    required this.styles,
    required this.styleUrls,
    required this.ngContentSelectors,
    this.commentNodes,
  });

  List<t.Node> nodes;
  List<ParseError> errors;
  List<String> styles;
  List<String> styleUrls;
  List<String> ngContentSelectors;

  // Will be defined if `Render3ParseOptions['collectCommentNodes']` is true
  List<t.Comment>? commentNodes;
}

class Render3ParseOptions {
  const Render3ParseOptions({required this.collectCommentNodes});

  final bool collectCommentNodes;
}

Render3ParseResult htmlAstToRender3Ast(
  List<html.Node> htmlNodes,
  BindingParser bindingParser,
  Render3ParseOptions options,
) {
  final transformer = HtmlAstToIvyAst(bindingParser, options);
  final ivyNodes =
      html.visitAll(transformer, htmlNodes, htmlNodes).cast<t.Node>().toList();

  // Errors might originate in either the binding parser or the html to ivy transformer
  final allErrors = [...bindingParser.errors, ...transformer.errors];

  final result = Render3ParseResult(
    nodes: ivyNodes,
    errors: allErrors,
    styleUrls: transformer.styleUrls,
    styles: transformer.styles,
    ngContentSelectors: transformer.ngContentSelectors,
  );
  if (options.collectCommentNodes) {
    result.commentNodes = transformer.commentNodes;
  }
  return result;
}

/// Result of [HtmlAstToIvyAst._prepareAttributes].
class _PreparedAttributes {
  _PreparedAttributes({
    required this.attributes,
    required this.boundEvents,
    required this.references,
    required this.variables,
    required this.templateVariables,
    required this.elementHasInlineTemplate,
    required this.parsedProperties,
    required this.templateParsedProperties,
    required this.i18nAttrsMeta,
  });

  final List<t.TextAttribute> attributes;
  final List<t.BoundEvent> boundEvents;
  final List<t.Reference> references;
  final List<t.Variable> variables;
  final List<t.Variable> templateVariables;
  final bool elementHasInlineTemplate;
  final List<ParsedProperty> parsedProperties;
  final List<ParsedProperty> templateParsedProperties;
  final Map<String, Object?>? i18nAttrsMeta;
}

class HtmlAstToIvyAst extends html.Visitor {
  HtmlAstToIvyAst(this._bindingParser, this._options);

  List<ParseError> errors = <ParseError>[];
  List<String> styles = <String>[];
  List<String> styleUrls = <String>[];
  List<String> ngContentSelectors = <String>[];
  // This array will be populated if `Render3ParseOptions['collectCommentNodes']` is true
  List<t.Comment> commentNodes = <t.Comment>[];
  bool _inI18nBlock = false;

  /// Keeps track of the nodes that have been processed already when previous nodes were visited.
  /// These are typically blocks connected to other blocks or text nodes between connected blocks.
  final Set<html.Node> _processedNodes = Set<html.Node>.identity();

  final BindingParser _bindingParser;
  final Render3ParseOptions _options;

  // HTML visitor
  @override
  t.Node? visitElement(html.Element element, Object? context) {
    final isI18nRootElement = isI18nRootNode(element.i18n);
    if (isI18nRootElement) {
      if (_inI18nBlock) {
        _reportError(
          'Cannot mark an element as translatable inside of a translatable section. Please remove the nested i18n marker.',
          element.sourceSpan,
        );
      }
      _inI18nBlock = true;
    }
    final preparsedElement = preparseElement(element);
    if (preparsedElement.type == PreparsedElementType.SCRIPT) {
      return null;
    } else if (preparsedElement.type == PreparsedElementType.STYLE) {
      final contents = _textContents(element);
      if (contents != null) {
        styles.add(contents);
      }
      return null;
    } else if (preparsedElement.type == PreparsedElementType.STYLESHEET &&
        isStyleUrlResolvable(preparsedElement.hrefAttr)) {
      styleUrls.add(preparsedElement.hrefAttr!);
      return null;
    }

    // Whether the element is a `<ng-template>`
    final isTemplateElement = isNgTemplate(element.name);
    final prepared = _prepareAttributes(element.attrs, isTemplateElement);
    final attributes = prepared.attributes;
    final boundEvents = prepared.boundEvents;
    final references = prepared.references;
    final variables = prepared.variables;
    final templateVariables = prepared.templateVariables;
    final elementHasInlineTemplate = prepared.elementHasInlineTemplate;
    final parsedProperties = prepared.parsedProperties;
    final templateParsedProperties = prepared.templateParsedProperties;
    final i18nAttrsMeta = prepared.i18nAttrsMeta;

    List<t.Node> children;

    if (preparsedElement.nonBindable) {
      // The `NonBindableVisitor` may need to return an array of nodes for blocks so we need
      // to flatten the array here. Avoid doing this for the `HtmlAstToIvyAst` since `flat` creates
      // a new array.
      children = _flatten(html.visitAll(_NON_BINDABLE_VISITOR, element.children));
    } else {
      children = html
          .visitAll(this, element.children, element.children)
          .cast<t.Node>()
          .toList();
    }

    t.Node parsedElement;
    if (preparsedElement.type == PreparsedElementType.NG_CONTENT) {
      final selector = preparsedElement.selectAttr;
      final attrs = element.attrs
          .map((attr) => visitAttribute(attr, null))
          .toList();
      parsedElement = t.Content(
        selector,
        attrs,
        children,
        element.isSelfClosing,
        element.sourceSpan,
        element.startSourceSpan,
        element.endSourceSpan,
        element.i18n,
      );
      ngContentSelectors.add(selector);
    } else if (isTemplateElement) {
      // `<ng-template>`
      final attrs = _categorizePropertyAttributes(
        element.name,
        parsedProperties,
        i18nAttrsMeta,
      );

      parsedElement = t.Template(
        element.name,
        attributes,
        attrs.bound,
        boundEvents,
        <t.Node>[/* no template attributes */],
        children,
        references,
        variables,
        element.isSelfClosing,
        element.sourceSpan,
        element.startSourceSpan,
        element.endSourceSpan,
        element.i18n,
      );
    } else {
      final attrs = _categorizePropertyAttributes(
        element.name,
        parsedProperties,
        i18nAttrsMeta,
      );

      if (element.name == 'ng-container') {
        for (final bound in attrs.bound) {
          if (bound.type == BindingType.Attribute) {
            _reportError(
              'Attribute bindings are not supported on ng-container. Use property bindings instead.',
              bound.sourceSpan,
            );
            // TODO(v23): Enable this breaking change
            // g3-only-start
            // } else if (
            // bound.type === BindingType.Class ||
            // (bound.type === BindingType.Property && bound.name === 'class')
            // ) {
            // this.reportError(`Class bindings are not supported on ng-container.`, bound.sourceSpan);
            // g3-only-end
          }
        }
      }

      parsedElement = t.Element(
        element.name,
        attributes,
        attrs.bound,
        boundEvents,
        children,
        references,
        element.isSelfClosing,
        element.sourceSpan,
        element.startSourceSpan,
        element.endSourceSpan,
        element.isVoid,
        element.i18n,
      );
    }

    if (_options.collectCommentNodes) {
      for (final comment in element.comments) {
        commentNodes.add(t.Comment(comment.value, comment.sourceSpan));
      }
    }

    if (elementHasInlineTemplate) {
      // If this node is an inline-template (e.g. has *ngFor) then we need to create a template
      // node that contains this node.
      parsedElement = _wrapInTemplate(
        parsedElement,
        templateParsedProperties,
        templateVariables,
        i18nAttrsMeta,
        isTemplateElement,
        isI18nRootElement,
      );
    }
    if (isI18nRootElement) {
      _inI18nBlock = false;
    }
    return parsedElement;
  }

  @override
  t.TextAttribute visitAttribute(html.Attribute attribute, Object? context) {
    return t.TextAttribute(
      attribute.name,
      attribute.value,
      attribute.sourceSpan,
      attribute.keySpan,
      attribute.valueSpan,
      attribute.i18n,
    );
  }

  @override
  t.Node? visitText(html.Text text, Object? context) {
    return _processedNodes.contains(text)
        ? null
        : _visitTextWithInterpolation(
            text.value, text.sourceSpan, text.tokens, text.i18n);
  }

  @override
  t.Icu? visitExpansion(html.Expansion expansion, Object? context) {
    final i18nMeta = expansion.i18n;
    if (i18nMeta == null) {
      // do not generate Icu in case it was created
      // outside of i18n block in a template
      return null;
    }
    if (!isI18nRootNode(i18nMeta)) {
      throw StateError(
        'Invalid type "${i18nMeta.runtimeType}" for "i18n" property of ${expansion.sourceSpan}. Expected a "Message"',
      );
    }
    final message = i18nMeta as I18nRootMessage;
    final vars = <String, t.BoundText>{};
    final placeholders = <String, t.Node>{};
    // extract VARs from ICUs - we process them separately while
    // assembling resulting message via goog.getMsg function, since
    // we need to pass them to top-level goog.getMsg call
    message.placeholders.forEach((key, value) {
      if (key.startsWith(I18N_ICU_VAR_PREFIX)) {
        // Currently when the `plural` or `select` keywords in an ICU contain trailing spaces (e.g.
        // `{count, select , ...}`), these spaces are also included into the key names in ICU vars
        // (e.g. "VAR_SELECT "). These trailing spaces are not desirable, since they will later be
        // converted into `_` symbols while normalizing placeholder names, which might lead to
        // mismatches at runtime (i.e. placeholder will not be replaced with the correct value).
        final formattedKey = key.trim();

        final ast = _bindingParser.parseInterpolationExpression(
            value.text, value.sourceSpan);

        vars[formattedKey] = t.BoundText(ast, value.sourceSpan);
      } else {
        placeholders[key] =
            _visitTextWithInterpolation(value.text, value.sourceSpan, null);
      }
    });
    return t.Icu(vars, placeholders, expansion.sourceSpan, message);
  }

  @override
  Object? visitExpansionCase(html.ExpansionCase expansionCase, Object? context) {
    return null;
  }

  @override
  Object? visitComment(html.Comment comment, Object? context) {
    if (_options.collectCommentNodes) {
      commentNodes.add(t.Comment(comment.value ?? '', comment.sourceSpan));
    }
    return null;
  }

  @override
  Object? visitStartTagComment(html.StartTagComment comment, Object? context) {
    if (_options.collectCommentNodes) {
      commentNodes.add(t.Comment(comment.value, comment.sourceSpan));
    }
    return null;
  }

  @override
  t.LetDeclaration visitLetDeclaration(
      html.LetDeclaration decl, Object? context) {
    final value = _bindingParser.parseBinding(
      decl.value,
      false,
      decl.valueSpan,
      decl.valueSpan.start.offset,
    );

    if (value.errors.isEmpty && value.ast is EmptyExpr) {
      _reportError('@let declaration value cannot be empty', decl.valueSpan);
    }

    return t.LetDeclaration(
        decl.name, value, decl.sourceSpan, decl.nameSpan, decl.valueSpan);
  }

  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) {
    return null;
  }

  @override
  t.Node? visitBlock(html.Block block, Object? context) {
    final index = context is List ? context.indexOf(block) : -1;

    if (index == -1) {
      throw StateError(
        'Visitor invoked incorrectly. Expecting visitBlock to be invoked siblings array as its context',
      );
    }
    final siblings = (context as List).cast<html.Node>();

    // Connected blocks may have been processed as a part of the previous block.
    if (_processedNodes.contains(block)) {
      return null;
    }

    ({t.Node? node, List<ParseError> errors}) result;

    switch (block.name) {
      case 'defer':
        result = createDeferredBlock(
          block,
          _findConnectedBlocks(index, siblings, isConnectedDeferLoopBlock),
          this,
          _bindingParser,
        );
        break;

      case 'switch':
        result = createSwitchBlock(block, this, _bindingParser);
        break;

      case 'content':
        result = createContentBlock(block, this);
        break;

      case 'for':
        result = createForLoop(
          block,
          _findConnectedBlocks(index, siblings, isConnectedForLoopBlock),
          this,
          _bindingParser,
        );
        break;

      case 'if':
        result = createIfBlock(
          block,
          _findConnectedBlocks(index, siblings, isConnectedIfLoopBlock),
          this,
          _bindingParser,
        );
        break;

      case 'boundary':
        result = createBoundaryBlock(
          block,
          _findConnectedBlocks(index, siblings, isConnectedBoundaryErrorBlock),
          this,
          _bindingParser,
        );
        break;

      default:
        String errorMessage;

        if (isConnectedBoundaryErrorBlock(block.name)) {
          errorMessage =
              '@${block.name} block can only be used after an @defer or @boundary block.';
          _processedNodes.add(block);
        } else if (isConnectedDeferLoopBlock(block.name)) {
          errorMessage =
              '@${block.name} block can only be used after an @defer block.';
          _processedNodes.add(block);
        } else if (isConnectedForLoopBlock(block.name)) {
          errorMessage =
              '@${block.name} block can only be used after an @for block.';
          _processedNodes.add(block);
        } else if (isConnectedIfLoopBlock(block.name)) {
          errorMessage =
              '@${block.name} block can only be used after an @if or @else if block.';
          _processedNodes.add(block);
        } else {
          errorMessage = 'Unrecognized block @${block.name}.';
        }

        result = (
          node: t.UnknownBlock(block.name, block.sourceSpan, block.nameSpan),
          errors: [ParseError(block.sourceSpan, errorMessage)],
        );
        break;
    }

    errors.addAll(result.errors);
    return result.node;
  }

  List<html.Block> _findConnectedBlocks(
    int primaryBlockIndex,
    List<html.Node> siblings,
    bool Function(String blockName) predicate,
  ) {
    final relatedBlocks = <html.Block>[];

    for (var i = primaryBlockIndex + 1; i < siblings.length; i++) {
      final node = siblings[i];

      // Skip over comments.
      if (node is html.Comment) {
        continue;
      }

      // Ignore empty text nodes between blocks.
      if (node is html.Text && node.value.trim().isEmpty) {
        // Add the text node to the processed nodes since we don't want
        // it to be generated between the connected nodes.
        _processedNodes.add(node);
        continue;
      }

      // Stop searching as soon as we hit a non-block node or a block that is unrelated.
      if (node is! html.Block || !predicate(node.name)) {
        break;
      }

      relatedBlocks.add(node);
      _processedNodes.add(node);
    }

    return relatedBlocks;
  }

  /// Splits up the property attributes depending on whether they're static or bound.
  ({List<t.BoundAttribute> bound, List<t.TextAttribute> literal})
      _categorizePropertyAttributes(
    String? elementName,
    List<ParsedProperty> properties,
    Map<String, Object?>? i18nPropsMeta,
  ) {
    final bound = <t.BoundAttribute>[];
    final literal = <t.TextAttribute>[];

    for (final prop in properties) {
      final i18n = i18nPropsMeta?[prop.name];
      if (prop.isLiteral) {
        literal.add(
          t.TextAttribute(
            prop.name,
            prop.expression.source ?? '',
            prop.sourceSpan,
            prop.keySpan,
            prop.valueSpan,
            i18n,
          ),
        );
      } else {
        final isAttr = prop.name.startsWith('attr.');
        final attrName = isAttr ? prop.name.substring(5) : prop.name;
        final (ns, nsLocalName) = splitNsName(attrName, false);
        final colonIdx = attrName.lastIndexOf(':');
        final localName =
            colonIdx > -1 ? attrName.substring(colonIdx + 1) : attrName;
        final isColonOrOn = (isAttr && attrName.startsWith(':')) ||
            (ns == null && attrName.startsWith(':')) ||
            (isAttr && localName.toLowerCase().startsWith('on')) ||
            (ns != null && nsLocalName.toLowerCase().startsWith('on'));
        final bep = _bindingParser.createBoundElementProperty(
          elementName,
          prop,
          /* skipValidation */ !isColonOrOn,
          /* mapPropertyName */ false,
        );
        bound.add(t.BoundAttribute.fromBoundElementProperty(bep, i18n));
      }
    }

    return (bound: bound, literal: literal);
  }

  _PreparedAttributes _prepareAttributes(
      List<html.Attribute> attrs, bool isTemplateElement) {
    final parsedProperties = <ParsedProperty>[];
    final boundEvents = <t.BoundEvent>[];
    final variables = <t.Variable>[];
    final references = <t.Reference>[];
    final attributes = <t.TextAttribute>[];
    final templateParsedProperties = <ParsedProperty>[];
    final templateVariables = <t.Variable>[];
    Map<String, Object?>? i18nAttrsMeta;

    // Whether the element has any *-attribute
    var elementHasInlineTemplate = false;

    for (final attribute in attrs) {
      final rawName = attribute.keySpan?.toString();
      if (rawName != null
          ? rawName.startsWith(':')
          : attribute.name.startsWith(':') &&
              splitNsName(attribute.name, false).$1 == null) {
        // Attributes starting with a colon are already reported as errors by the HTML parser.
        // Skip them here to avoid duplicate errors or downstream failures in `splitNsName`.
        continue;
      }

      var hasBinding = false;

      // `*attr` defines template bindings
      var isTemplateBinding = false;

      if (attribute.i18n != null) {
        i18nAttrsMeta ??= <String, Object?>{};
        i18nAttrsMeta[attribute.name] = attribute.i18n;
      }

      if (attribute.name.startsWith(_TEMPLATE_ATTR_PREFIX)) {
        // *-attributes
        if (elementHasInlineTemplate) {
          _reportError(
            "Can't have multiple template bindings on one element. Use only one attribute prefixed with *",
            attribute.sourceSpan,
          );
        }
        isTemplateBinding = true;
        elementHasInlineTemplate = true;
        final templateValue = attribute.value;
        final templateKey =
            attribute.name.substring(_TEMPLATE_ATTR_PREFIX.length);

        final parsedVariables = <ParsedVariable>[];
        final valueSpan = attribute.valueSpan;
        final absoluteValueOffset = valueSpan != null
            ? valueSpan.fullStart.offset
            : // If there is no value span the attribute does not have a value, like `attr` in
            //`<div attr></div>`. In this case, point to one character beyond the last character of
            // the attribute name.
            attribute.sourceSpan.fullStart.offset + attribute.name.length;

        _bindingParser.parseInlineTemplateBinding(
          templateKey,
          templateValue,
          attribute.sourceSpan,
          absoluteValueOffset,
          [],
          templateParsedProperties,
          parsedVariables,
          true /* isIvyAst */,
        );
        templateVariables.addAll(
          parsedVariables.map(
            (v) => t.Variable(
                v.name, v.value, v.sourceSpan, v.keySpan, v.valueSpan),
          ),
        );
      } else {
        // Check for variables, events, property bindings, interpolation
        hasBinding = _parseAttribute(
          isTemplateElement,
          attribute,
          [],
          parsedProperties,
          boundEvents,
          variables,
          references,
        );
      }

      if (!hasBinding && !isTemplateBinding) {
        // don't include the bindings as attributes as well in the AST
        attributes.add(visitAttribute(attribute, null));
      }
    }

    return _PreparedAttributes(
      attributes: attributes,
      boundEvents: boundEvents,
      references: references,
      variables: variables,
      templateVariables: templateVariables,
      elementHasInlineTemplate: elementHasInlineTemplate,
      parsedProperties: parsedProperties,
      templateParsedProperties: templateParsedProperties,
      i18nAttrsMeta: i18nAttrsMeta,
    );
  }

  bool _parseAttribute(
    bool isTemplateElement,
    html.Attribute attribute,
    List<List<String>> matchableAttributes,
    List<ParsedProperty> parsedProperties,
    List<t.BoundEvent> boundEvents,
    List<t.Variable> variables,
    List<t.Reference> references,
  ) {
    final name = attribute.name;
    final value = attribute.value;
    final srcSpan = attribute.sourceSpan;
    final absoluteOffset = attribute.valueSpan != null
        ? attribute.valueSpan!.fullStart.offset
        : srcSpan.fullStart.offset;

    ParseSourceSpan createKeySpan(
        ParseSourceSpan srcSpan, String prefix, String identifier) {
      // We need to adjust the start location for the keySpan to account for the removed 'data-'
      // prefix from `normalizeAttributeName`.
      final keySpanStart = srcSpan.start.moveBy(prefix.length);
      final keySpanEnd = keySpanStart.moveBy(identifier.length);
      return ParseSourceSpan(keySpanStart, keySpanEnd, keySpanStart, identifier);
    }

    final bindParts = _BIND_NAME_REGEXP.firstMatch(name);

    if (bindParts != null) {
      if (bindParts[_KW_BIND_IDX] != null) {
        // 3p-only-start
        final identifier = bindParts[_IDENT_KW_IDX]!;
        final keySpan =
            createKeySpan(srcSpan, bindParts[_KW_BIND_IDX]!, identifier);
        _bindingParser.parsePropertyBinding(
          identifier,
          value,
          false,
          false,
          srcSpan,
          absoluteOffset,
          attribute.valueSpan,
          matchableAttributes,
          parsedProperties,
          keySpan,
        );
        // 3p-only-end
      } else if (_nonEmpty(bindParts[_KW_LET_IDX])) {
        if (isTemplateElement) {
          final identifier = bindParts[_IDENT_KW_IDX]!;
          final keySpan =
              createKeySpan(srcSpan, bindParts[_KW_LET_IDX]!, identifier);
          _parseVariable(identifier, value, srcSpan, keySpan,
              attribute.valueSpan, variables);
        } else {
          _reportError(
              '"let-" is only supported on ng-template elements.', srcSpan);
        }
      } else if (_nonEmpty(bindParts[_KW_REF_IDX])) {
        final identifier = bindParts[_IDENT_KW_IDX]!;
        final keySpan =
            createKeySpan(srcSpan, bindParts[_KW_REF_IDX]!, identifier);
        _parseReference(identifier, value, srcSpan, keySpan,
            attribute.valueSpan, references);
      } else if (_nonEmpty(bindParts[_KW_ON_IDX])) {
        // 3p-only-start
        final events = <ParsedEvent>[];
        final identifier = bindParts[_IDENT_KW_IDX]!;
        final keySpan =
            createKeySpan(srcSpan, bindParts[_KW_ON_IDX]!, identifier);
        _bindingParser.parseEvent(
          identifier,
          value,
          /* isAssignmentEvent */ false,
          srcSpan,
          attribute.valueSpan ?? srcSpan,
          matchableAttributes,
          events,
          keySpan,
        );
        _addEvents(events, boundEvents);
        // 3p-only-end
      } else if (_nonEmpty(bindParts[_KW_BINDON_IDX])) {
        // 3p-only-start
        final identifier = bindParts[_IDENT_KW_IDX]!;
        final keySpan =
            createKeySpan(srcSpan, bindParts[_KW_BINDON_IDX]!, identifier);
        _bindingParser.parsePropertyBinding(
          identifier,
          value,
          false,
          true,
          srcSpan,
          absoluteOffset,
          attribute.valueSpan,
          matchableAttributes,
          parsedProperties,
          keySpan,
        );
        _parseAssignmentEvent(
          identifier,
          value,
          srcSpan,
          attribute.valueSpan,
          matchableAttributes,
          boundEvents,
          keySpan,
          absoluteOffset,
        );
        // 3p-only-end
      } else if (_nonEmpty(bindParts[_KW_AT_IDX])) {
        final keySpan = createKeySpan(srcSpan, '', name);
        _bindingParser.parseLiteralAttr(
          name,
          value,
          srcSpan,
          absoluteOffset,
          attribute.valueSpan,
          matchableAttributes,
          parsedProperties,
          keySpan,
        );
      }
      return true;
    }

    // We didn't see a kw-prefixed property binding, but we have not yet checked
    // for the []/()/[()] syntax.
    _BindingDelims? delims;
    if (name.startsWith(_BINDING_DELIMS.BANANA_BOX.start)) {
      delims = _BINDING_DELIMS.BANANA_BOX;
    } else if (name.startsWith(_BINDING_DELIMS.PROPERTY.start)) {
      delims = _BINDING_DELIMS.PROPERTY;
    } else if (name.startsWith(_BINDING_DELIMS.EVENT.start)) {
      delims = _BINDING_DELIMS.EVENT;
    }
    if (delims != null &&
        // NOTE: older versions of the parser would match a start/end delimited
        // binding iff the property name was terminated by the ending delimiter
        // and the identifier in the binding was non-empty.
        // TODO(ayazhafiz): update this to handle malformed bindings.
        name.endsWith(delims.end) &&
        name.length > delims.start.length + delims.end.length) {
      final identifier = name.substring(
          delims.start.length, name.length - delims.end.length);
      final keySpan = createKeySpan(srcSpan, delims.start, identifier);
      if (delims.start == _BINDING_DELIMS.BANANA_BOX.start) {
        _bindingParser.parsePropertyBinding(
          identifier,
          value,
          false,
          true,
          srcSpan,
          absoluteOffset,
          attribute.valueSpan,
          matchableAttributes,
          parsedProperties,
          keySpan,
        );
        _parseAssignmentEvent(
          identifier,
          value,
          srcSpan,
          attribute.valueSpan,
          matchableAttributes,
          boundEvents,
          keySpan,
          absoluteOffset,
        );
      } else if (delims.start == _BINDING_DELIMS.PROPERTY.start) {
        _bindingParser.parsePropertyBinding(
          identifier,
          value,
          false,
          false,
          srcSpan,
          absoluteOffset,
          attribute.valueSpan,
          matchableAttributes,
          parsedProperties,
          keySpan,
        );
      } else {
        final events = <ParsedEvent>[];
        _bindingParser.parseEvent(
          identifier,
          value,
          /* isAssignmentEvent */ false,
          srcSpan,
          attribute.valueSpan ?? srcSpan,
          matchableAttributes,
          events,
          keySpan,
        );
        _addEvents(events, boundEvents);
      }

      return true;
    }

    // No explicit binding found.
    final keySpan = createKeySpan(srcSpan, '' /* prefix */, name);
    final hasBinding = _bindingParser.parsePropertyInterpolation(
      name,
      value,
      srcSpan,
      attribute.valueSpan,
      matchableAttributes,
      parsedProperties,
      keySpan,
      attribute.valueTokens,
    );
    return hasBinding;
  }

  List<t.TextAttribute> _filterAnimationAttributes(
      List<t.TextAttribute> attributes) {
    return attributes.where((a) => !a.name.startsWith('animate.')).toList();
  }

  List<t.BoundAttribute> _filterAnimationInputs(
      List<t.BoundAttribute> attributes) {
    return attributes.where((a) => a.type != BindingType.Animation).toList();
  }

  t.Template _wrapInTemplate(
    t.Node node,
    List<ParsedProperty> templateProperties,
    List<t.Variable> templateVariables,
    Map<String, Object?>? i18nAttrsMeta,
    bool isTemplateElement,
    bool isI18nRootElement,
  ) {
    // TS: `node: t.Element | t.Content | t.Template`.
    // We need to hoist the attributes of the node to the template for content projection purposes.
    final attrs = _categorizePropertyAttributes(
      'ng-template',
      templateProperties,
      i18nAttrsMeta,
    );
    final templateAttrs = <t.Node>[];
    for (final attr in attrs.literal) {
      templateAttrs.add(attr);
    }
    for (final attr in attrs.bound) {
      templateAttrs.add(attr);
    }

    final hoistedAttributes = <t.TextAttribute>[];
    final hoistedInputs = <t.BoundAttribute>[];
    final hoistedOutputs = <t.BoundEvent>[];

    if (node is t.Element) {
      hoistedAttributes.addAll(_filterAnimationAttributes(node.attributes));
      hoistedInputs.addAll(_filterAnimationInputs(node.inputs));
      hoistedOutputs.addAll(node.outputs);
    }

    final Object? nodeI18n;
    final String? name;
    final ParseSourceSpan startSourceSpan;
    final ParseSourceSpan? endSourceSpan;
    if (node is t.Element) {
      nodeI18n = node.i18n;
      name = node.name;
      startSourceSpan = node.startSourceSpan;
      endSourceSpan = node.endSourceSpan;
    } else if (node is t.Content) {
      nodeI18n = node.i18n;
      name = node.name;
      startSourceSpan = node.startSourceSpan;
      endSourceSpan = node.endSourceSpan;
    } else if (node is t.Template) {
      nodeI18n = node.i18n;
      name = null;
      startSourceSpan = node.startSourceSpan;
      endSourceSpan = node.endSourceSpan;
    } else {
      throw ArgumentError.value(node, 'node', 'Unexpected node type');
    }

    // For <ng-template>s with structural directives on them, avoid passing i18n information to
    // the wrapping template to prevent unnecessary i18n instructions from being generated. The
    // necessary i18n meta information will be extracted from child elements.
    final i18n = isTemplateElement && isI18nRootElement ? null : nodeI18n;

    return t.Template(
      name,
      hoistedAttributes,
      hoistedInputs,
      hoistedOutputs,
      templateAttrs,
      <t.Node>[node],
      <t.Reference>[
        // Do not copy over the references.
      ],
      templateVariables,
      false,
      node.sourceSpan,
      startSourceSpan,
      endSourceSpan,
      i18n,
    );
  }

  t.Node _visitTextWithInterpolation(
    String value,
    ParseSourceSpan sourceSpan,
    List<ExpressionInterpolatedToken>? interpolatedTokens, [
    Object? i18n,
  ]) {
    final valueNoNgsp = replaceNgsp(value);
    final expr = _bindingParser.parseInterpolation(
        valueNoNgsp, sourceSpan, interpolatedTokens);
    return expr != null
        ? t.BoundText(expr, sourceSpan, i18n)
        : t.Text(valueNoNgsp, sourceSpan);
  }

  void _parseVariable(
    String identifier,
    String value,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan keySpan,
    ParseSourceSpan? valueSpan,
    List<t.Variable> variables,
  ) {
    if (identifier.contains('-')) {
      _reportError('"-" is not allowed in variable names', sourceSpan);
    } else if (identifier.isEmpty) {
      _reportError('Variable does not have a name', sourceSpan);
    }

    variables
        .add(t.Variable(identifier, value, sourceSpan, keySpan, valueSpan));
  }

  void _parseReference(
    String identifier,
    String value,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan keySpan,
    ParseSourceSpan? valueSpan,
    List<t.Reference> references,
  ) {
    if (identifier.contains('-')) {
      _reportError('"-" is not allowed in reference names', sourceSpan);
    } else if (identifier.isEmpty) {
      _reportError('Reference does not have a name', sourceSpan);
    } else if (references.any((reference) => reference.name == identifier)) {
      _reportError(
          'Reference "#$identifier" is defined more than once', sourceSpan);
    }

    references
        .add(t.Reference(identifier, value, sourceSpan, keySpan, valueSpan));
  }

  void _parseAssignmentEvent(
    String name,
    String expression,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? valueSpan,
    List<List<String>> targetMatchableAttrs,
    List<t.BoundEvent> boundEvents,
    ParseSourceSpan keySpan,
    int absoluteOffset,
  ) {
    final events = <ParsedEvent>[];
    _bindingParser.parseEvent(
      '${name}Change',
      expression,
      /* isAssignmentEvent */ true,
      sourceSpan,
      valueSpan ?? sourceSpan,
      targetMatchableAttrs,
      events,
      keySpan,
    );
    _addEvents(events, boundEvents);
  }

  void _reportError(
    String message,
    ParseSourceSpan sourceSpan, [
    ParseErrorLevel level = ParseErrorLevel.ERROR,
  ]) {
    errors.add(ParseError(sourceSpan, message, level));
  }
}

class _NonBindableVisitor extends html.Visitor {
  @override
  t.Element? visitElement(html.Element ast, Object? context) {
    final preparsedElement = preparseElement(ast);
    if (preparsedElement.type == PreparsedElementType.SCRIPT ||
        preparsedElement.type == PreparsedElementType.STYLE ||
        preparsedElement.type == PreparsedElementType.STYLESHEET) {
      // Skipping <script> for security reasons
      // Skipping <style> and stylesheets as we already processed them
      // in the StyleCompiler
      return null;
    }

    final children = _flatten(html.visitAll(this, ast.children, null));
    return t.Element(
      ast.name,
      html.visitAll(this, ast.attrs).cast<t.TextAttribute>().toList(),
      /* inputs */ <t.BoundAttribute>[],
      /* outputs */ <t.BoundEvent>[],
      children,
      /* references */ <t.Reference>[],
      ast.isSelfClosing,
      ast.sourceSpan,
      ast.startSourceSpan,
      ast.endSourceSpan,
      ast.isVoid,
    );
  }

  @override
  Object? visitComment(html.Comment comment, Object? context) {
    return null;
  }

  @override
  t.TextAttribute visitAttribute(html.Attribute attribute, Object? context) {
    return t.TextAttribute(
      attribute.name,
      attribute.value,
      attribute.sourceSpan,
      attribute.keySpan,
      attribute.valueSpan,
      attribute.i18n,
    );
  }

  @override
  t.Text visitText(html.Text text, Object? context) {
    return t.Text(replaceNgsp(text.value), text.sourceSpan);
  }

  @override
  Object? visitExpansion(html.Expansion expansion, Object? context) {
    return null;
  }

  @override
  Object? visitExpansionCase(html.ExpansionCase expansionCase, Object? context) {
    return null;
  }

  @override
  List<Object?> visitBlock(html.Block block, Object? context) {
    final nodes = <Object?>[
      // In an ngNonBindable context we treat the opening/closing tags of block as plain text.
      // This is the as if the `tokenizeBlocks` option was disabled.
      t.Text(block.startSourceSpan.toString(), block.startSourceSpan),
      ...html.visitAll(this, block.children),
    ];

    final endSourceSpan = block.endSourceSpan;
    if (endSourceSpan != null) {
      nodes.add(t.Text(endSourceSpan.toString(), endSourceSpan));
    }

    return nodes;
  }

  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) {
    return null;
  }

  @override
  t.Text visitLetDeclaration(html.LetDeclaration decl, Object? context) {
    return t.Text(
        '@let ${decl.name} = ${decl.value};', decl.sourceSpan);
  }
}

final _NonBindableVisitor _NON_BINDABLE_VISITOR = _NonBindableVisitor();

void _addEvents(List<ParsedEvent> events, List<t.BoundEvent> boundEvents) {
  boundEvents.addAll(events.map((e) => t.BoundEvent.fromParsedEvent(e)));
}

String? _textContents(html.Element node) {
  if (node.children.length != 1 || node.children[0] is! html.Text) {
    return null;
  } else {
    return (node.children[0] as html.Text).value;
  }
}

bool _nonEmpty(String? value) => value != null && value.isNotEmpty;

/// Recursively flattens nested lists (TS: `Array.prototype.flat(Infinity)`).
List<t.Node> _flatten(List<Object?> items) {
  final result = <t.Node>[];
  void add(Object? item) {
    if (item is List) {
      for (final i in item) {
        add(i);
      }
    } else if (item != null) {
      result.add(item as t.Node);
    }
  }

  for (final item in items) {
    add(item);
  }
  return result;
}
