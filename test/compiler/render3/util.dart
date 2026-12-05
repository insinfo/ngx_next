// Ported from angular/packages/compiler/test/render3/view/util.ts (plus the `R3AstHumanizer` from
// angular/packages/compiler/test/render3/r3_template_transform_spec.ts).

import 'package:ngx_next/src/compiler/core.dart';
import 'package:ngx_next/src/compiler/expression_parser/ast.dart' as e;
import 'package:ngx_next/src/compiler/expression_parser/lexer.dart';
import 'package:ngx_next/src/compiler/expression_parser/parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_whitespaces.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';
import 'package:ngx_next/src/compiler/render3/r3_ast.dart' as t;
import 'package:ngx_next/src/compiler/render3/r3_template_transform.dart';
import 'package:ngx_next/src/compiler/render3/template.dart';
import 'package:ngx_next/src/compiler/schema/dom_element_schema_registry.dart';
import 'package:ngx_next/src/compiler/schema/element_schema_registry.dart';
import 'package:ngx_next/src/compiler/template_parser/binding_parser.dart';

import '../expression_parser/utils/unparser.dart';

class MockSchemaRegistry implements ElementSchemaRegistry {
  MockSchemaRegistry(
    this.existingProperties,
    this.attrPropMapping,
    this.existingElements,
    this.invalidProperties,
    this.invalidAttributes,
  );

  final DomElementSchemaRegistry _domSchema = DomElementSchemaRegistry();

  final Map<String, bool> existingProperties;
  final Map<String, String> attrPropMapping;
  final Map<String, bool> existingElements;
  final List<String> invalidProperties;
  final List<String> invalidAttributes;

  @override
  bool hasProperty(
          String tagName, String propName, List<SchemaMetadata> schemaMetas) =>
      existingProperties[propName] ?? true;

  @override
  bool hasElement(String tagName, List<SchemaMetadata> schemaMetas) =>
      existingElements[tagName.toLowerCase()] ?? true;

  @override
  List<String> allKnownElementNames() => existingElements.keys.toList();

  @override
  SecurityContext securityContext(
          String elementName, String propName, bool isAttribute) =>
      SecurityContext.NONE;

  @override
  String getMappedPropName(String propName) =>
      attrPropMapping[propName] ?? propName;

  @override
  String getDefaultComponentElementName() => 'ng-component';

  @override
  ({bool error, String? msg}) validateProperty(String name) {
    if (invalidProperties.contains(name)) {
      return (
        error: true,
        msg: "Binding to property '$name' is disallowed for security reasons"
      );
    }
    return _domSchema.validateProperty(name);
  }

  @override
  ({bool error, String? msg}) validateAttribute(String name) {
    if (invalidAttributes.contains(name)) {
      return (
        error: true,
        msg: "Binding to attribute '$name' is disallowed for security reasons"
      );
    }
    return _domSchema.validateAttribute(name);
  }

  @override
  String normalizeAnimationStyleProperty(String propName) => propName;

  @override
  ({String? error, String value}) normalizeAnimationStyleValue(
          String camelCaseProp, String userProvidedProp, Object val) =>
      (error: null, value: val.toString());
}

e.AST? findExpression(List<t.Node> tmpl, String expr) {
  e.AST? res;
  for (final node in tmpl) {
    res = _findExpressionInNode(node, expr);
    if (res != null) break;
  }
  if (res is e.ASTWithSource) {
    return res.ast;
  }
  return res;
}

e.AST? _findExpressionInNode(t.Node node, String expr) {
  if (node is t.Element) {
    return findExpression(
        [...node.inputs, ...node.outputs, ...node.children], expr);
  } else if (node is t.Template) {
    return findExpression(
        [...node.inputs, ...node.outputs, ...node.children], expr);
  } else if (node is t.BoundAttribute) {
    return toStringExpression(node.value) == expr ? node.value : null;
  } else if (node is t.BoundText) {
    return toStringExpression(node.value) == expr ? node.value : null;
  } else if (node is t.BoundEvent) {
    return toStringExpression(node.handler) == expr ? node.handler : null;
  }
  return null;
}

String toStringExpression(e.AST expr) {
  while (expr is e.ASTWithSource) {
    expr = expr.ast;
  }
  if (expr is e.PropertyRead) {
    if (expr.receiver is e.ImplicitReceiver || expr.receiver is e.ThisReceiver) {
      return expr.name;
    } else {
      return '${toStringExpression(expr.receiver)}.${expr.name}';
    }
  } else if (expr is e.ImplicitReceiver) {
    return '';
  } else if (expr is e.Interpolation) {
    final str = StringBuffer('{{');
    for (var i = 0; i < expr.expressions.length; i++) {
      str
        ..write(expr.strings[i])
        ..write(toStringExpression(expr.expressions[i]));
    }
    str
      ..write(expr.strings[expr.strings.length - 1])
      ..write('}}');
    return str.toString();
  }
  throw StateError('Unsupported type: ${expr.runtimeType}');
}

/// Parse an html string to IVY specific info.
Render3ParseResult parseR3(
  String input, {
  bool preserveWhitespaces = false,
  List<String>? leadingTriviaChars,
  bool ignoreError = false,
}) {
  final htmlParser = HtmlParser();
  final parseResult = htmlParser.parse(
    input,
    'path:://to/template',
    TokenizeOptions(
      tokenizeExpansionForms: true,
      leadingTriviaChars: leadingTriviaChars ?? LEADING_TRIVIA_CHARS,
    ),
  );

  if (parseResult.errors.isNotEmpty && !ignoreError) {
    throw StateError(parseResult.errors.map((e) => e.toString()).join('\n'));
  }

  // TODO(i18n): `processI18nMeta` (I18nMetaVisitor) is not ported; i18n attributes are kept.
  var htmlNodes = parseResult.rootNodes;

  if (!preserveWhitespaces) {
    htmlNodes = visitAllWithSiblings(
      WhitespaceVisitor(true /* preserveSignificantWhitespace */),
      htmlNodes,
    ).cast<html.Node>().toList();
  }

  final expressionParser = Parser(Lexer());
  final schemaRegistry = MockSchemaRegistry(
    {'invalidProp': false},
    {'mappedAttr': 'mappedProp'},
    {'unknown': false, 'un-known': false},
    ['onEvent'],
    ['onEvent'],
  );
  final bindingParser = BindingParser(expressionParser, schemaRegistry, []);
  final r3Result = htmlAstToRender3Ast(
    htmlNodes,
    bindingParser,
    Render3ParseOptions(collectCommentNodes: false),
  );

  if (r3Result.errors.isNotEmpty && !ignoreError) {
    throw StateError(r3Result.errors.map((e) => e.toString()).join('\n'));
  }

  return r3Result;
}

/// Transform an IVY AST to a flat list of nodes to ease testing.
class R3AstHumanizer implements t.Visitor<void> {
  final List<List<Object?>> result = [];

  @override
  void visitElement(t.Element element) {
    final res = <Object?>['Element', element.name];
    result.add(res);
    if (element.isSelfClosing) {
      res.add('#selfClosing');
    }
    _visitAll([
      element.attributes,
      element.inputs,
      element.outputs,
      element.references,
      element.children,
    ]);
  }

  @override
  void visitTemplate(t.Template template) {
    final res = <Object?>['Template'];
    if (template.isSelfClosing) {
      res.add('#selfClosing');
    }
    result.add(res);
    _visitAll([
      template.attributes,
      template.inputs,
      template.outputs,
      template.templateAttrs,
      template.references,
      template.variables,
      template.children,
    ]);
  }

  @override
  void visitContent(t.Content content) {
    final res = <Object?>['Content', content.selector];
    result.add(res);
    if (content.isSelfClosing) {
      res.add('#selfClosing');
    }
    _visitAll([content.attributes, content.children]);
  }

  @override
  void visitContentBlock(t.ContentBlock block) {
    result.add(['ContentBlock', block.name]);
    _visitAll([block.variables, block.children]);
  }

  @override
  void visitVariable(t.Variable variable) {
    result.add(['Variable', variable.name, variable.value]);
  }

  @override
  void visitReference(t.Reference reference) {
    result.add(['Reference', reference.name, reference.value]);
  }

  @override
  void visitTextAttribute(t.TextAttribute attribute) {
    result.add(['TextAttribute', attribute.name, attribute.value]);
  }

  @override
  void visitBoundAttribute(t.BoundAttribute attribute) {
    result.add([
      'BoundAttribute',
      attribute.type,
      attribute.name,
      unparse(attribute.value)
    ]);
  }

  @override
  void visitBoundEvent(t.BoundEvent event) {
    result.add([
      'BoundEvent',
      event.type,
      event.name,
      event.target,
      unparse(event.handler)
    ]);
  }

  @override
  void visitText(t.Text text) {
    result.add(['Text', text.value]);
  }

  @override
  void visitBoundText(t.BoundText text) {
    result.add(['BoundText', unparse(text.value)]);
  }

  @override
  void visitIcu(t.Icu icu) {}

  @override
  void visitDeferredBlock(t.DeferredBlock deferred) {
    result.add(['DeferredBlock']);
    deferred.visitAll(this);
  }

  @override
  void visitSwitchBlock(t.SwitchBlock block) {
    result.add(['SwitchBlock', unparse(block.expression)]);
    _visitAll([block.groups]);
    block.exhaustiveCheck?.visit<void>(this);
  }

  @override
  void visitSwitchBlockCase(t.SwitchBlockCase block) {
    result.add([
      'SwitchBlockCase',
      block.expression == null ? null : unparse(block.expression!),
    ]);
  }

  @override
  void visitSwitchBlockCaseGroup(t.SwitchBlockCaseGroup block) {
    result.add(['SwitchBlockCaseGroup']);
    _visitAll([block.cases, block.children]);
  }

  @override
  void visitSwitchExhaustiveCheck(t.SwitchExhaustiveCheck block) {
    result.add(['SwitchExhaustiveCheck']);
  }

  @override
  void visitForLoopBlock(t.ForLoopBlock block) {
    final res = <Object?>['ForLoopBlock', unparse(block.expression)];
    if (block.trackBy != null) {
      res.add(unparse(block.trackBy!));
    }
    result.add(res);
    _visitAll([
      [block.item],
      block.contextVariables,
      block.children
    ]);
    block.empty?.visit<void>(this);
  }

  @override
  void visitForLoopBlockEmpty(t.ForLoopBlockEmpty block) {
    result.add(['ForLoopBlockEmpty']);
    _visitAll([block.children]);
  }

  @override
  void visitIfBlock(t.IfBlock block) {
    result.add(['IfBlock']);
    _visitAll([block.branches]);
  }

  @override
  void visitIfBlockBranch(t.IfBlockBranch block) {
    result.add([
      'IfBlockBranch',
      block.expression == null ? null : unparse(block.expression!),
    ]);
    final toVisit = <List<t.Node>>[block.children];
    if (block.expressionAlias != null) {
      toVisit.insert(0, [block.expressionAlias!]);
    }
    _visitAll(toVisit);
  }

  @override
  void visitBoundaryBlock(t.BoundaryBlock block) {
    result.add(['BoundaryBlock']);
    _visitAll([block.children, block.errorBlocks]);
  }

  @override
  void visitBoundaryErrorBlock(t.BoundaryErrorBlock block) {
    result.add([
      'BoundaryErrorBlock',
      block.expression != null ? unparse(block.expression!) : null
    ]);
    _visitAll([block.contextVariables, block.children]);
  }

  @override
  void visitDeferredTrigger(t.DeferredTrigger trigger) {
    if (trigger is t.BoundDeferredTrigger) {
      result.add(['BoundDeferredTrigger', unparse(trigger.value)]);
    } else if (trigger is t.ImmediateDeferredTrigger) {
      result.add(['ImmediateDeferredTrigger']);
    } else if (trigger is t.HoverDeferredTrigger) {
      result.add(['HoverDeferredTrigger', trigger.reference]);
    } else if (trigger is t.IdleDeferredTrigger) {
      if (trigger.timeout != null) {
        result.add(['IdleDeferredTrigger', trigger.timeout]);
      } else {
        result.add(['IdleDeferredTrigger']);
      }
    } else if (trigger is t.TimerDeferredTrigger) {
      result.add(['TimerDeferredTrigger', trigger.delay]);
    } else if (trigger is t.InteractionDeferredTrigger) {
      result.add(['InteractionDeferredTrigger', trigger.reference]);
    } else if (trigger is t.ViewportDeferredTrigger) {
      final res = <Object?>['ViewportDeferredTrigger', trigger.reference];
      if (trigger.options != null) {
        res.add(unparse(trigger.options!));
      }
      result.add(res);
    } else if (trigger is t.NeverDeferredTrigger) {
      result.add(['NeverDeferredTrigger']);
    } else {
      throw StateError('Unknown trigger');
    }
  }

  @override
  void visitDeferredBlockPlaceholder(t.DeferredBlockPlaceholder block) {
    final res = <Object?>['DeferredBlockPlaceholder'];
    if (block.minimumTime != null) res.add('minimum ${block.minimumTime}ms');
    result.add(res);
    _visitAll([block.children]);
  }

  @override
  void visitDeferredBlockLoading(t.DeferredBlockLoading block) {
    final res = <Object?>['DeferredBlockLoading'];
    if (block.afterTime != null) res.add('after ${block.afterTime}ms');
    if (block.minimumTime != null) res.add('minimum ${block.minimumTime}ms');
    result.add(res);
    _visitAll([block.children]);
  }

  @override
  void visitDeferredBlockError(t.DeferredBlockError block) {
    result.add(['DeferredBlockError']);
    _visitAll([block.children]);
  }

  @override
  void visitUnknownBlock(t.UnknownBlock block) {
    result.add(['UnknownBlock', block.name]);
  }

  @override
  void visitLetDeclaration(t.LetDeclaration decl) {
    result.add(['LetDeclaration', decl.name, unparse(decl.value)]);
  }

  void _visitAll(List<List<t.Node>> nodes) {
    for (final node in nodes) {
      t.r3VisitAll(this, node);
    }
  }
}

List<List<Object?>> humanize(List<t.Node> nodes) {
  final humanizer = R3AstHumanizer();
  t.r3VisitAll(humanizer, nodes);
  return humanizer.result;
}

List<List<Object?>> humanizeHtml(String html, {bool ignoreError = false}) =>
    humanize(parseR3(html, ignoreError: ignoreError).nodes);
