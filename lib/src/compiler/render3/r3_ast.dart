// Ported from angular/packages/compiler/src/render3/r3_ast.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * `Node` is an abstract interface; the TS `Visitor<Result>` is the generic [Visitor] class and
//   `Node.visit` is a generic method (`R visit<R>(Visitor<R> visitor)`).
// * The optional TS `Visitor.visit?(node)` member is modelled by the [VisitorWithVisit] marker
//   interface: [visitAll] dispatches to `visitor.visit(node)` only when the visitor implements it.
// * `i18n` fields hold `I18nMeta` objects in TS (`Message | Node` from i18n/i18n_ast). i18n is
//   not ported yet so they are typed `Object?`.
//   TODO(i18n): type them as `I18nMeta` once i18n/i18n_ast.ts is ported.
// * TS `number` times of deferred blocks/triggers are `num` (an `int` whenever the value is
//   integral, see `parseDeferredTime`).
// * `DeferredBlockTriggers` is a TS object literal type whose key order (insertion order) is
//   significant; it is a small class backed by an insertion-ordered map here.
// * `Icu.vars`/`Icu.placeholders` are insertion-ordered `Map`s (TS: object literals).

import '../core.dart' show SecurityContext;
import '../expression_parser/ast.dart'
    show
        AST,
        ASTWithSource,
        BindingType,
        BoundElementProperty,
        LiteralMap,
        ParsedEvent,
        ParsedEventType;
import '../parse_util.dart' show ParseSourceSpan;

abstract interface class Node {
  ParseSourceSpan get sourceSpan;
  R visit<R>(Visitor<R> visitor);
}

/// This is an R3 `Node`-like wrapper for a raw `html.Comment` node. We do not currently
/// require the implementation of a visitor for Comments as they are only collected at
/// the top-level of the R3 AST, and only if `Render3ParseOptions['collectCommentNodes']`
/// is true.
class Comment implements Node {
  Comment(this.value, this.sourceSpan);

  String value;
  @override
  ParseSourceSpan sourceSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    throw StateError('visit() not implemented for Comment');
  }
}

class Text implements Node {
  Text(this.value, this.sourceSpan);

  String value;
  @override
  ParseSourceSpan sourceSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitText(this);
  }
}

class BoundText implements Node {
  BoundText(this.value, this.sourceSpan, [this.i18n]);

  AST value;
  @override
  ParseSourceSpan sourceSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitBoundText(this);
  }
}

/// Represents a text attribute in the template.
///
/// `valueSpan` may not be present in cases where there is no value `<div a></div>`.
/// `keySpan` may also not be present for synthetic attributes from ICU expansions.
class TextAttribute implements Node {
  TextAttribute(
    this.name,
    this.value,
    this.sourceSpan,
    this.keySpan, [
    this.valueSpan,
    this.i18n,
  ]);

  String name;
  String value;
  @override
  ParseSourceSpan sourceSpan;
  final ParseSourceSpan? keySpan;
  ParseSourceSpan? valueSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitTextAttribute(this);
  }
}

class BoundAttribute implements Node {
  BoundAttribute(
    this.name,
    this.type,
    this.securityContext,
    this.value,
    this.unit,
    this.sourceSpan,
    this.keySpan,
    this.valueSpan,
    this.i18n,
  );

  String name;
  BindingType type;
  SecurityContext securityContext;
  AST value;
  String? unit;
  @override
  ParseSourceSpan sourceSpan;
  final ParseSourceSpan keySpan;
  ParseSourceSpan? valueSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  static BoundAttribute fromBoundElementProperty(BoundElementProperty prop,
      [Object? i18n]) {
    final keySpan = prop.keySpan;
    if (keySpan == null) {
      throw StateError(
        'Unexpected state: keySpan must be defined for bound attributes but was not for ${prop.name}: ${prop.sourceSpan}',
      );
    }
    return BoundAttribute(
      prop.name,
      prop.type,
      prop.securityContext,
      prop.value,
      prop.unit,
      prop.sourceSpan,
      keySpan,
      prop.valueSpan,
      i18n,
    );
  }

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitBoundAttribute(this);
  }
}

class BoundEvent implements Node {
  BoundEvent(
    this.name,
    this.type,
    this.handler,
    this.target,
    this.phase,
    this.sourceSpan,
    this.handlerSpan,
    this.keySpan,
  );

  String name;
  ParsedEventType type;
  AST handler;
  String? target;
  String? phase;
  @override
  ParseSourceSpan sourceSpan;
  ParseSourceSpan handlerSpan;
  final ParseSourceSpan keySpan;

  static BoundEvent fromParsedEvent(ParsedEvent event) {
    final String? target =
        event.type == ParsedEventType.Regular ? event.targetOrPhase : null;
    final String? phase = event.type == ParsedEventType.LegacyAnimation
        ? event.targetOrPhase
        : null;
    // Note: TS throws when `event.keySpan` is undefined. `ParsedEvent.keySpan` is non-nullable in
    // the Dart port so the check is statically guaranteed.
    return BoundEvent(
      event.name,
      event.type,
      event.handler,
      target,
      phase,
      event.sourceSpan,
      event.handlerSpan,
      event.keySpan,
    );
  }

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitBoundEvent(this);
  }
}

class Element implements Node {
  Element(
    this.name,
    this.attributes,
    this.inputs,
    this.outputs,
    this.children,
    this.references,
    this.isSelfClosing,
    this.sourceSpan,
    this.startSourceSpan,
    this.endSourceSpan,
    this.isVoid, [
    this.i18n,
  ]);

  String name;
  List<TextAttribute> attributes;
  List<BoundAttribute> inputs;
  List<BoundEvent> outputs;
  List<Node> children;
  List<Reference> references;
  bool isSelfClosing;
  @override
  ParseSourceSpan sourceSpan;
  ParseSourceSpan startSourceSpan;
  ParseSourceSpan? endSourceSpan;
  final bool isVoid;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitElement(this);
  }
}

abstract class DeferredTrigger implements Node {
  DeferredTrigger(
    this.nameSpan,
    this.sourceSpan,
    this.prefetchSpan,
    this.whenOrOnSourceSpan,
    this.hydrateSpan,
  );

  ParseSourceSpan? nameSpan;
  @override
  ParseSourceSpan sourceSpan;
  ParseSourceSpan? prefetchSpan;
  ParseSourceSpan? whenOrOnSourceSpan;
  ParseSourceSpan? hydrateSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitDeferredTrigger(this);
  }
}

class BoundDeferredTrigger extends DeferredTrigger {
  BoundDeferredTrigger(
    this.value,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? prefetchSpan,
    ParseSourceSpan whenSourceSpan,
    ParseSourceSpan? hydrateSpan,
  ) :
        // BoundDeferredTrigger is for 'when' triggers. These aren't really "triggers" and don't have a
        // nameSpan. Trigger names are the built in event triggers like hover, interaction, etc.
        super(/* nameSpan */ null, sourceSpan, prefetchSpan, whenSourceSpan,
            hydrateSpan);

  AST value;
}

class NeverDeferredTrigger extends DeferredTrigger {
  NeverDeferredTrigger(
    super.nameSpan,
    super.sourceSpan,
    super.prefetchSpan,
    super.whenOrOnSourceSpan,
    super.hydrateSpan,
  );
}

class IdleDeferredTrigger extends DeferredTrigger {
  IdleDeferredTrigger(
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? prefetchSpan,
    ParseSourceSpan? onSourceSpan,
    ParseSourceSpan? hydrateSpan,
    this.timeout,
  ) : super(nameSpan, sourceSpan, prefetchSpan, onSourceSpan, hydrateSpan);

  num? timeout;
}

class ImmediateDeferredTrigger extends DeferredTrigger {
  ImmediateDeferredTrigger(
    super.nameSpan,
    super.sourceSpan,
    super.prefetchSpan,
    super.whenOrOnSourceSpan,
    super.hydrateSpan,
  );
}

class HoverDeferredTrigger extends DeferredTrigger {
  HoverDeferredTrigger(
    this.reference,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? prefetchSpan,
    ParseSourceSpan? onSourceSpan,
    ParseSourceSpan? hydrateSpan,
  ) : super(nameSpan, sourceSpan, prefetchSpan, onSourceSpan, hydrateSpan);

  String? reference;
}

class TimerDeferredTrigger extends DeferredTrigger {
  TimerDeferredTrigger(
    this.delay,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? prefetchSpan,
    ParseSourceSpan? onSourceSpan,
    ParseSourceSpan? hydrateSpan,
  ) : super(nameSpan, sourceSpan, prefetchSpan, onSourceSpan, hydrateSpan);

  num delay;
}

class InteractionDeferredTrigger extends DeferredTrigger {
  InteractionDeferredTrigger(
    this.reference,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? prefetchSpan,
    ParseSourceSpan? onSourceSpan,
    ParseSourceSpan? hydrateSpan,
  ) : super(nameSpan, sourceSpan, prefetchSpan, onSourceSpan, hydrateSpan);

  String? reference;
}

class ViewportDeferredTrigger extends DeferredTrigger {
  ViewportDeferredTrigger(
    this.reference,
    this.options,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? prefetchSpan,
    ParseSourceSpan? onSourceSpan,
    ParseSourceSpan? hydrateSpan,
  ) : super(nameSpan, sourceSpan, prefetchSpan, onSourceSpan, hydrateSpan);

  final String? reference;
  final LiteralMap? options;
}

class BlockNode {
  BlockNode(
    this.nameSpan,
    this.sourceSpan,
    this.startSourceSpan,
    this.endSourceSpan,
  );

  ParseSourceSpan nameSpan;
  ParseSourceSpan sourceSpan;
  ParseSourceSpan startSourceSpan;
  ParseSourceSpan? endSourceSpan;
}

class DeferredBlockPlaceholder extends BlockNode implements Node {
  DeferredBlockPlaceholder(
    this.children,
    this.minimumTime,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<Node> children;
  num? minimumTime;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitDeferredBlockPlaceholder(this);
  }
}

class DeferredBlockLoading extends BlockNode implements Node {
  DeferredBlockLoading(
    this.children,
    this.afterTime,
    this.minimumTime,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<Node> children;
  num? afterTime;
  num? minimumTime;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitDeferredBlockLoading(this);
  }
}

class DeferredBlockError extends BlockNode implements Node {
  DeferredBlockError(
    this.children,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<Node> children;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitDeferredBlockError(this);
  }
}

class ContentBlock extends BlockNode implements Node {
  ContentBlock(
    this.name,
    this.variables,
    this.children,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  String name;
  List<Variable> variables;
  List<Node> children;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitContentBlock(this);
  }
}

class BoundaryBlock extends BlockNode implements Node {
  BoundaryBlock(
    this.children,
    this.errorBlocks,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    this.mainBlockSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<Node> children;
  List<BoundaryErrorBlock> errorBlocks;
  ParseSourceSpan mainBlockSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitBoundaryBlock(this);
  }
}

class BoundaryErrorBlock extends BlockNode implements Node {
  BoundaryErrorBlock(
    this.children,
    this.contextVariables,
    this.expression,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<Node> children;
  List<Variable> contextVariables;
  AST? expression;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitBoundaryErrorBlock(this);
  }
}

/// The triggers of a `@defer` block (TS: the `DeferredBlockTriggers` object type).
///
/// Each trigger kind can be present at most once. The order in which triggers were added is
/// preserved (TS relies on object key insertion order), see [keys].
class DeferredBlockTriggers {
  final Map<String, DeferredTrigger> _triggers = <String, DeferredTrigger>{};

  /// Names of the trigger kinds that can appear in a `DeferredBlockTriggers` object.
  static const List<String> triggerNames = <String>[
    'when',
    'idle',
    'immediate',
    'hover',
    'timer',
    'interaction',
    'viewport',
    'never',
  ];

  BoundDeferredTrigger? get when => _triggers['when'] as BoundDeferredTrigger?;
  set when(BoundDeferredTrigger? value) => _set('when', value);

  IdleDeferredTrigger? get idle => _triggers['idle'] as IdleDeferredTrigger?;
  set idle(IdleDeferredTrigger? value) => _set('idle', value);

  ImmediateDeferredTrigger? get immediate =>
      _triggers['immediate'] as ImmediateDeferredTrigger?;
  set immediate(ImmediateDeferredTrigger? value) => _set('immediate', value);

  HoverDeferredTrigger? get hover => _triggers['hover'] as HoverDeferredTrigger?;
  set hover(HoverDeferredTrigger? value) => _set('hover', value);

  TimerDeferredTrigger? get timer => _triggers['timer'] as TimerDeferredTrigger?;
  set timer(TimerDeferredTrigger? value) => _set('timer', value);

  InteractionDeferredTrigger? get interaction =>
      _triggers['interaction'] as InteractionDeferredTrigger?;
  set interaction(InteractionDeferredTrigger? value) =>
      _set('interaction', value);

  ViewportDeferredTrigger? get viewport =>
      _triggers['viewport'] as ViewportDeferredTrigger?;
  set viewport(ViewportDeferredTrigger? value) => _set('viewport', value);

  NeverDeferredTrigger? get never => _triggers['never'] as NeverDeferredTrigger?;
  set never(NeverDeferredTrigger? value) => _set('never', value);

  /// Equivalent of `triggers[name]` in TS.
  DeferredTrigger? operator [](String name) => _triggers[name];

  /// Equivalent of `triggers[name] = trigger` in TS.
  void operator []=(String name, DeferredTrigger trigger) {
    _checkName(name);
    _triggers[name] = trigger;
  }

  /// Equivalent of `Object.keys(triggers)` in TS (insertion order).
  List<String> get keys => _triggers.keys.toList();

  /// The defined triggers, in insertion order.
  List<DeferredTrigger> get values => _triggers.values.toList();

  int get length => _triggers.length;
  bool get isEmpty => _triggers.isEmpty;
  bool get isNotEmpty => _triggers.isNotEmpty;

  void _set(String name, DeferredTrigger? value) {
    if (value == null) {
      _triggers.remove(name);
    } else {
      _triggers[name] = value;
    }
  }

  static void _checkName(String name) {
    if (!triggerNames.contains(name)) {
      throw ArgumentError.value(name, 'name', 'Unknown deferred trigger name');
    }
  }
}

class DeferredBlock extends BlockNode implements Node {
  DeferredBlock(
    this.children,
    DeferredBlockTriggers triggers,
    DeferredBlockTriggers prefetchTriggers,
    DeferredBlockTriggers hydrateTriggers,
    this.placeholder,
    this.loading,
    this.error,
    ParseSourceSpan nameSpan,
    ParseSourceSpan sourceSpan,
    this.mainBlockSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    this.definedName, [
    this.i18n,
  ])  : triggers = triggers,
        prefetchTriggers = prefetchTriggers,
        hydrateTriggers = hydrateTriggers,
        // We cache the keys since we know that they won't change and we
        // don't want to enumarate them every time we're traversing the AST.
        _definedTriggers = triggers.keys,
        _definedPrefetchTriggers = prefetchTriggers.keys,
        _definedHydrateTriggers = hydrateTriggers.keys,
        super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  final DeferredBlockTriggers triggers;
  final DeferredBlockTriggers prefetchTriggers;
  final DeferredBlockTriggers hydrateTriggers;
  final List<String> _definedTriggers;
  final List<String> _definedPrefetchTriggers;
  final List<String> _definedHydrateTriggers;

  List<Node> children;
  DeferredBlockPlaceholder? placeholder;
  DeferredBlockLoading? loading;
  DeferredBlockError? error;
  ParseSourceSpan mainBlockSpan;
  String? definedName;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitDeferredBlock(this);
  }

  void visitAll(Visitor<Object?> visitor) {
    // Visit the hydrate triggers first to match their insertion order.
    _visitTriggers(_definedHydrateTriggers, hydrateTriggers, visitor);
    _visitTriggers(_definedTriggers, triggers, visitor);
    _visitTriggers(_definedPrefetchTriggers, prefetchTriggers, visitor);
    r3VisitAll(visitor, children);
    final remainingBlocks = <Node>[
      if (placeholder != null) placeholder!,
      if (loading != null) loading!,
      if (error != null) error!,
    ];
    r3VisitAll(visitor, remainingBlocks);
  }

  void _visitTriggers(
    List<String> keys,
    DeferredBlockTriggers triggers,
    Visitor<Object?> visitor,
  ) {
    r3VisitAll(visitor, keys.map((k) => triggers[k]!).toList());
  }
}

class SwitchBlock extends BlockNode implements Node {
  SwitchBlock(
    this.expression,
    this.groups,
    this.unknownBlocks,
    this.exhaustiveCheck,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan,
  ) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  AST expression;
  List<SwitchBlockCaseGroup> groups;

  /// These blocks are only captured to allow for autocompletion in the language service. They
  /// aren't meant to be processed in any other way.
  List<UnknownBlock> unknownBlocks;
  SwitchExhaustiveCheck? exhaustiveCheck;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitSwitchBlock(this);
  }
}

class SwitchBlockCase extends BlockNode implements Node {
  SwitchBlockCase(
    this.expression,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan,
  ) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  AST? expression;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitSwitchBlockCase(this);
  }
}

class SwitchBlockCaseGroup extends BlockNode implements Node {
  SwitchBlockCaseGroup(
    this.cases,
    this.children,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<SwitchBlockCase> cases;
  List<Node> children;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitSwitchBlockCaseGroup(this);
  }
}

class SwitchExhaustiveCheck extends BlockNode implements Node {
  SwitchExhaustiveCheck(
    this.expression,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan,
  ) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  AST? expression;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitSwitchExhaustiveCheck(this);
  }
}

class ForLoopBlock extends BlockNode implements Node {
  ForLoopBlock(
    this.item,
    this.expression,
    this.trackBy,
    this.trackKeywordSpan,
    this.contextVariables,
    this.children,
    this.empty,
    ParseSourceSpan sourceSpan,
    this.mainBlockSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  Variable item;
  ASTWithSource expression;
  ASTWithSource? trackBy;
  ParseSourceSpan? trackKeywordSpan;
  List<Variable> contextVariables;
  List<Node> children;
  ForLoopBlockEmpty? empty;
  ParseSourceSpan mainBlockSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitForLoopBlock(this);
  }
}

class ForLoopBlockEmpty extends BlockNode implements Node {
  ForLoopBlockEmpty(
    this.children,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<Node> children;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitForLoopBlockEmpty(this);
  }
}

class IfBlock extends BlockNode implements Node {
  IfBlock(
    this.branches,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan,
  ) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  List<IfBlockBranch> branches;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitIfBlock(this);
  }
}

class IfBlockBranch extends BlockNode implements Node {
  IfBlockBranch(
    this.expression,
    this.children,
    this.expressionAlias,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan startSourceSpan,
    ParseSourceSpan? endSourceSpan,
    ParseSourceSpan nameSpan, [
    this.i18n,
  ]) : super(nameSpan, sourceSpan, startSourceSpan, endSourceSpan);

  AST? expression;
  List<Node> children;
  Variable? expressionAlias;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitIfBlockBranch(this);
  }
}

class UnknownBlock implements Node {
  UnknownBlock(this.name, this.sourceSpan, this.nameSpan);

  String name;
  @override
  ParseSourceSpan sourceSpan;
  ParseSourceSpan nameSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitUnknownBlock(this);
  }
}

class LetDeclaration implements Node {
  LetDeclaration(
    this.name,
    this.value,
    this.sourceSpan,
    this.nameSpan,
    this.valueSpan,
  );

  String name;
  AST value;
  @override
  ParseSourceSpan sourceSpan;
  ParseSourceSpan nameSpan;
  ParseSourceSpan valueSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitLetDeclaration(this);
  }
}

class Template implements Node {
  Template(
    // tagName is the name of the container element, if applicable.
    // `null` is a special case for when there is a structural directive on an `ng-template` so
    // the renderer can differentiate between the synthetic template and the one written in the
    // file.
    this.tagName,
    this.attributes,
    this.inputs,
    this.outputs,
    this.templateAttrs,
    this.children,
    this.references,
    this.variables,
    this.isSelfClosing,
    this.sourceSpan,
    this.startSourceSpan,
    this.endSourceSpan, [
    this.i18n,
  ]);

  String? tagName;
  List<TextAttribute> attributes;
  List<BoundAttribute> inputs;
  List<BoundEvent> outputs;

  /// Either [BoundAttribute]s or [TextAttribute]s (TS: `(BoundAttribute | TextAttribute)[]`).
  List<Node> templateAttrs;
  List<Node> children;
  List<Reference> references;
  List<Variable> variables;
  bool isSelfClosing;
  @override
  ParseSourceSpan sourceSpan;
  ParseSourceSpan startSourceSpan;
  ParseSourceSpan? endSourceSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitTemplate(this);
  }
}

class Content implements Node {
  Content(
    this.selector,
    this.attributes,
    this.children,
    this.isSelfClosing,
    this.sourceSpan,
    this.startSourceSpan,
    this.endSourceSpan, [
    this.i18n,
  ]);

  final String name = 'ng-content';

  String selector;
  List<TextAttribute> attributes;
  List<Node> children;
  bool isSelfClosing;
  @override
  ParseSourceSpan sourceSpan;
  ParseSourceSpan startSourceSpan;
  ParseSourceSpan? endSourceSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitContent(this);
  }
}

class Variable implements Node {
  Variable(this.name, this.value, this.sourceSpan, this.keySpan,
      [this.valueSpan]);

  String name;
  String value;
  @override
  ParseSourceSpan sourceSpan;
  final ParseSourceSpan keySpan;
  ParseSourceSpan? valueSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitVariable(this);
  }
}

class Reference implements Node {
  Reference(this.name, this.value, this.sourceSpan, this.keySpan,
      [this.valueSpan]);

  String name;
  String value;
  @override
  ParseSourceSpan sourceSpan;
  final ParseSourceSpan keySpan;
  ParseSourceSpan? valueSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitReference(this);
  }
}

class Icu implements Node {
  Icu(this.vars, this.placeholders, this.sourceSpan, [this.i18n]);

  Map<String, BoundText> vars;

  /// Values are [Text] or [BoundText] nodes.
  Map<String, Node> placeholders;
  @override
  ParseSourceSpan sourceSpan;

  // TODO(i18n): I18nMeta
  Object? i18n;

  @override
  R visit<R>(Visitor<R> visitor) {
    return visitor.visitIcu(this);
  }
}

/// AST node that represents the host element of a directive.
/// This node is used only for type checking purposes and cannot be produced from a user's template.
class HostElement implements Node {
  HostElement(this.tagNames, this.bindings, this.listeners, this.sourceSpan) {
    if (tagNames.isEmpty) {
      throw StateError('HostElement must have at least one tag name.');
    }
  }

  final List<String> tagNames;
  final List<BoundAttribute> bindings;
  final List<BoundEvent> listeners;
  @override
  final ParseSourceSpan sourceSpan;

  @override
  R visit<R>(Visitor<R> visitor) {
    throw StateError('HostElement cannot be visited');
  }
}

/// Visitors that implement the (optional in TS) `visit(node)` member.
///
/// Returning a truthy value from `visit()` will prevent `visitAll()` from the call to the typed
/// method and result returned will become the result included in `visitAll()`s result array.
///
/// Note: as in TS, when a visitor implements `visit`, [r3VisitAll] only invokes `visit` for each
/// node and returns an empty list.
abstract interface class VisitorWithVisit {
  Object? visit(Node node);
}

abstract class Visitor<Result> {
  Result visitElement(Element element);
  Result visitTemplate(Template template);
  Result visitContent(Content content);
  Result visitVariable(Variable variable);
  Result visitReference(Reference reference);
  Result visitTextAttribute(TextAttribute attribute);
  Result visitBoundAttribute(BoundAttribute attribute);
  Result visitBoundEvent(BoundEvent attribute);
  Result visitText(Text text);
  Result visitBoundText(BoundText text);
  Result visitIcu(Icu icu);
  Result visitDeferredBlock(DeferredBlock deferred);
  Result visitDeferredBlockPlaceholder(DeferredBlockPlaceholder block);
  Result visitDeferredBlockError(DeferredBlockError block);
  Result visitDeferredBlockLoading(DeferredBlockLoading block);
  Result visitDeferredTrigger(DeferredTrigger trigger);
  Result visitSwitchBlock(SwitchBlock block);
  Result visitSwitchBlockCase(SwitchBlockCase block);
  Result visitSwitchBlockCaseGroup(SwitchBlockCaseGroup block);
  Result visitSwitchExhaustiveCheck(SwitchExhaustiveCheck block);
  Result visitForLoopBlock(ForLoopBlock block);
  Result visitForLoopBlockEmpty(ForLoopBlockEmpty block);
  Result visitIfBlock(IfBlock block);
  Result visitIfBlockBranch(IfBlockBranch block);
  Result visitBoundaryBlock(BoundaryBlock block);
  Result visitBoundaryErrorBlock(BoundaryErrorBlock block);
  Result visitUnknownBlock(UnknownBlock block);
  Result visitLetDeclaration(LetDeclaration decl);
  Result visitContentBlock(ContentBlock block);
}

class RecursiveVisitor implements Visitor<void> {
  @override
  void visitElement(Element element) {
    r3VisitAll(this, element.attributes);
    r3VisitAll(this, element.inputs);
    r3VisitAll(this, element.outputs);
    r3VisitAll(this, element.children);
    r3VisitAll(this, element.references);
  }

  @override
  void visitTemplate(Template template) {
    r3VisitAll(this, template.attributes);
    r3VisitAll(this, template.inputs);
    r3VisitAll(this, template.outputs);
    r3VisitAll(this, template.children);
    r3VisitAll(this, template.references);
    r3VisitAll(this, template.variables);
  }

  @override
  void visitDeferredBlock(DeferredBlock deferred) {
    deferred.visitAll(this);
  }

  @override
  void visitDeferredBlockPlaceholder(DeferredBlockPlaceholder block) {
    r3VisitAll(this, block.children);
  }

  @override
  void visitDeferredBlockError(DeferredBlockError block) {
    r3VisitAll(this, block.children);
  }

  @override
  void visitDeferredBlockLoading(DeferredBlockLoading block) {
    r3VisitAll(this, block.children);
  }

  @override
  void visitSwitchBlock(SwitchBlock block) {
    r3VisitAll(this, block.groups);
  }

  @override
  void visitSwitchBlockCase(SwitchBlockCase block) {}

  @override
  void visitSwitchBlockCaseGroup(SwitchBlockCaseGroup block) {
    r3VisitAll(this, block.cases);
    r3VisitAll(this, block.children);
  }

  @override
  void visitSwitchExhaustiveCheck(SwitchExhaustiveCheck block) {}

  @override
  void visitForLoopBlock(ForLoopBlock block) {
    final blockItems = <Node>[
      block.item,
      ...block.contextVariables,
      ...block.children,
    ];
    if (block.empty != null) blockItems.add(block.empty!);
    r3VisitAll(this, blockItems);
  }

  @override
  void visitForLoopBlockEmpty(ForLoopBlockEmpty block) {
    r3VisitAll(this, block.children);
  }

  @override
  void visitIfBlock(IfBlock block) {
    r3VisitAll(this, block.branches);
  }

  @override
  void visitIfBlockBranch(IfBlockBranch block) {
    r3VisitAll(this, block.children);
    block.expressionAlias?.visit(this);
  }

  @override
  void visitBoundaryBlock(BoundaryBlock block) {
    r3VisitAll(this, block.children);
    r3VisitAll(this, block.errorBlocks);
  }

  @override
  void visitBoundaryErrorBlock(BoundaryErrorBlock block) {
    final blockItems = <Node>[...block.contextVariables, ...block.children];
    r3VisitAll(this, blockItems);
  }

  @override
  void visitContent(Content content) {
    r3VisitAll(this, content.children);
  }

  @override
  void visitVariable(Variable variable) {}
  @override
  void visitReference(Reference reference) {}
  @override
  void visitTextAttribute(TextAttribute attribute) {}
  @override
  void visitBoundAttribute(BoundAttribute attribute) {}
  @override
  void visitBoundEvent(BoundEvent attribute) {}
  @override
  void visitText(Text text) {}
  @override
  void visitBoundText(BoundText text) {}
  @override
  void visitIcu(Icu icu) {}
  @override
  void visitDeferredTrigger(DeferredTrigger trigger) {}
  @override
  void visitUnknownBlock(UnknownBlock block) {}
  @override
  void visitLetDeclaration(LetDeclaration decl) {}

  @override
  void visitContentBlock(ContentBlock block) {
    r3VisitAll(this, block.children);
  }
}

/// JS truthiness for visitor results: `null` and `false` are falsy.
bool _truthy(Object? value) => value != null && value != false;

/// TS: `visitAll` from r3_ast.ts. Named `r3VisitAll` in Dart to avoid clashing with the
/// ml_parser `visitAll` when both libraries are imported without a prefix; [visitAll] is also
/// provided as an alias.
List<Result> r3VisitAll<Result>(Visitor<Result> visitor, List<Node> nodes) {
  final result = <Result>[];
  if (visitor is VisitorWithVisit) {
    final v = visitor as VisitorWithVisit;
    for (final node in nodes) {
      v.visit(node);
    }
  } else {
    for (final node in nodes) {
      final newNode = node.visit(visitor);
      if (_truthy(newNode)) {
        result.add(newNode);
      }
    }
  }
  return result;
}

/// Same as [r3VisitAll] (the TS name).
List<Result> visitAll<Result>(Visitor<Result> visitor, List<Node> nodes) =>
    r3VisitAll(visitor, nodes);
