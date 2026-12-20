// Ported from angular/packages/compiler/src/render3/view/t2_binder.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * All maps/sets keyed by AST nodes (template nodes, expression ASTs, directives) use identity
//   semantics and preserve insertion order, like JS `Map`/`Set`.
// * See t2_api.dart for how the TS union types are represented.
// * Merging duplicate host directives uses `DirectiveMeta.withMergedBindings` (TS: object spread).

import '../directive_matching.dart'
    show CssSelector, SelectorlessMatcher, SelectorMatcher;
import '../expression_parser/ast.dart'
    show
        ArrowFunction,
        AST,
        BindingPipe,
        ImplicitReceiver,
        PropertyRead,
        SafePropertyRead;
import 'combined_visitor.dart' show CombinedRecursiveAstVisitor;
import 'property_mapping.dart'
    show ClassPropertyMapping, ClassPropertyName, InputOrOutput;
import 'r3_ast.dart'
    show
        BoundaryBlock,
        BoundaryErrorBlock,
        BoundAttribute,
        BoundEvent,
        BoundText,
        Comment,
        Content,
        ContentBlock,
        DeferredBlock,
        DeferredBlockError,
        DeferredBlockLoading,
        DeferredBlockPlaceholder,
        DeferredTrigger,
        Element,
        ForLoopBlock,
        ForLoopBlockEmpty,
        HostElement,
        HoverDeferredTrigger,
        Icu,
        IfBlock,
        IfBlockBranch,
        InteractionDeferredTrigger,
        LetDeclaration,
        Node,
        Reference,
        SwitchBlock,
        SwitchBlockCase,
        SwitchBlockCaseGroup,
        SwitchExhaustiveCheck,
        Template,
        Text,
        TextAttribute,
        UnknownBlock,
        Variable,
        ViewportDeferredTrigger,
        Visitor;
import 't2_api.dart'
    show
        BoundTarget,
        ConflictingHostDirectiveBinding,
        DirectiveMeta,
        DirectiveOwner,
        DirectiveRef,
        DirectiveReferenceTarget,
        ForeignComponentMeta,
        LegacyAnimationTriggerNames,
        MatchSource,
        ReferenceTarget,
        ScopedNode,
        Target,
        TargetBinder,
        TemplateEntity,
        templateEntityName;
import 'template.dart' show parseTemplate;
import 'util.dart' show createCssSelectorFromNode;

/// Computes a difference between full list (first argument) and
/// list of items that should be excluded from the full list (second
/// argument).
List<String> _diff(List<String> fullList, List<String> itemsToExclude) {
  final exclude = itemsToExclude.toSet();
  return fullList.where((item) => !exclude.contains(item)).toList();
}

/// Shorthand for a map between a binding AST node and the entity it's targeting.
///
/// Keys: `BoundAttribute | BoundEvent | TextAttribute`; values: `DirectiveT | Template | Element`.
typedef _BindingsMap = Map<Node, Object>;

/// Shorthand for a map between a reference AST node and the entity it's targeting.
typedef _ReferenceMap = Map<Reference, ReferenceTarget>;

/// Mapping between AST nodes and the directives that have been matched on them.
typedef _MatchedDirectives<DirectiveT> = Map<DirectiveOwner, List<DirectiveT>>;

/// Mapping between a scoped not and the template entities that exist in it.
/// `null` represents the root scope.
typedef _ScopedNodeEntities = Map<ScopedNode?, Set<TemplateEntity>>;

/// Shorthand tuple type where a defer block is paired with its corresponding scope.
typedef _DeferBlockScopes = List<(DeferredBlock, Scope)>;

/// Result of [findMatchingDirectivesAndPipes].
class MatchingDirectivesAndPipes {
  MatchingDirectivesAndPipes({
    required this.regularDirectives,
    required this.deferCandidateDirectives,
    required this.regularPipes,
    required this.deferCandidatePipes,
  });

  /// TS: `directives.regular`.
  final List<String> regularDirectives;

  /// TS: `directives.deferCandidates`.
  final List<String> deferCandidateDirectives;

  /// TS: `pipes.regular`.
  final List<String> regularPipes;

  /// TS: `pipes.deferCandidates`.
  final List<String> deferCandidatePipes;
}

/// Given a template string and a set of available directive selectors,
/// computes a list of matching selectors and splits them into 2 buckets:
/// (1) eagerly used in a template and (2) directives used only in defer
/// blocks. Similarly, returns 2 lists of pipes (eager and deferrable).
///
/// Note: deferrable directives selectors and pipes names used in `@defer`
/// blocks are **candidates** and API caller should make sure that:
///
///  * A Component where a given template is defined is standalone
///  * Underlying dependency classes are also standalone
///  * Dependency class symbols are not eagerly used in a TS file
///    where a host component (that owns the template) is located
MatchingDirectivesAndPipes findMatchingDirectivesAndPipes(
    String template, List<String> directiveSelectors) {
  final matcher = SelectorMatcher<List<DirectiveMeta>>();
  for (final selector in directiveSelectors) {
    // Create a fake directive instance to account for the logic inside
    // of the `R3TargetBinder` class (which invokes the `hasBindingPropertyName`
    // function internally).
    final fakeDirective = _FakeDirectiveMeta(selector);
    matcher.addSelectables(CssSelector.parse(selector), [fakeDirective]);
  }
  final parsedTemplate = parseTemplate(template, '' /* templateUrl */);
  final binder = R3TargetBinder<DirectiveMeta>(matcher);
  final bound = binder.bind(Target(template: parsedTemplate.nodes));

  final eagerDirectiveSelectors =
      bound.getEagerlyUsedDirectives().map((dir) => dir.selector!).toList();
  final allMatchedDirectiveSelectors =
      bound.getUsedDirectives().map((dir) => dir.selector!).toList();
  final eagerPipes = bound.getEagerlyUsedPipes();
  return MatchingDirectivesAndPipes(
    regularDirectives: eagerDirectiveSelectors,
    deferCandidateDirectives:
        _diff(allMatchedDirectiveSelectors, eagerDirectiveSelectors),
    regularPipes: eagerPipes,
    deferCandidatePipes: _diff(bound.getUsedPipes(), eagerPipes),
  );
}

/// Fake directive used by [findMatchingDirectivesAndPipes] (TS: an object literal cast to
/// `DirectiveMeta`).
class _FakeDirectiveMeta implements DirectiveMeta {
  _FakeDirectiveMeta(this.selector);

  @override
  final String? selector;

  @override
  List<String>? get exportAs => null;

  @override
  ClassPropertyMapping get inputs => ClassPropertyMapping.empty();

  @override
  ClassPropertyMapping get outputs => ClassPropertyMapping.empty();

  @override
  MatchSource get matchSource => MatchSource.Selector;

  @override
  String get name => selector ?? '';

  @override
  DirectiveRef get ref => DirectiveRef(selector ?? '');

  @override
  bool get isComponent => false;

  @override
  bool get isStructural => false;

  @override
  List<String>? get ngContentSelectors => null;

  @override
  bool get preserveWhitespaces => false;

  @override
  LegacyAnimationTriggerNames? get animationTriggerNames => null;

  @override
  DirectiveMeta withMergedBindings(
          ClassPropertyMapping inputs, ClassPropertyMapping outputs) =>
      this;
}

/// Object used to match template nodes to directives.
typedef DirectiveMatcher<DirectiveT extends DirectiveMeta>
    = SelectorMatcher<List<DirectiveT>>;

/// Processes `Target`s with a given set of directives and performs a binding operation, which
/// returns an object similar to TypeScript's `ts.TypeChecker` that contains knowledge about the
/// target.
class R3TargetBinder<DirectiveT extends DirectiveMeta>
    implements TargetBinder<DirectiveT> {
  R3TargetBinder(this._directiveMatcher, [this._foreignComponentMatcher]);

  final DirectiveMatcher<DirectiveT>? _directiveMatcher;
  final SelectorlessMatcher<ForeignComponentMeta>? _foreignComponentMatcher;

  /// Perform a binding operation on the given `Target` and return a `BoundTarget` which contains
  /// metadata about the types referenced in the template.
  @override
  BoundTarget<DirectiveT> bind(Target<DirectiveT> target) {
    if (target.template == null && target.host == null) {
      throw StateError('Empty bound targets are not supported');
    }

    final directives = _MatchedDirectives<DirectiveT>.identity();
    final foreignComponents = Map<Element, ForeignComponentMeta>.identity();
    final eagerDirectives = <DirectiveT>[];
    final bindings = _BindingsMap.identity();
    final references = _ReferenceMap.identity();
    final scopedNodeEntities = _ScopedNodeEntities.identity();
    final expressions = Map<AST, TemplateEntity>.identity();
    final symbols = Map<TemplateEntity, ScopedNode>.identity();
    final nestingLevel = Map<ScopedNode, int>.identity();
    final usedPipes = <String>{};
    final eagerPipes = <String>{};
    final _DeferBlockScopes deferBlocks = [];
    final pipes = Map<BindingPipe, List<DeferredBlock>>.identity();
    final conflictingHostDirectiveBindings = Map<DirectiveOwner,
        List<ConflictingHostDirectiveBinding<DirectiveT>>>.identity();

    final template = target.template;
    if (template != null) {
      // First, parse the template into a `Scope` structure. This operation captures the syntactic
      // scopes in the template and makes them available for later use.
      final scope = Scope.apply(template);

      // Next, perform directive matching on the template using the `DirectiveBinder`. This returns:
      //   - directives: Map of nodes (elements & ng-templates) to the directives on them.
      //   - bindings: Map of inputs, outputs, and attributes to the directive/element that claims
      //     them. TODO(alxhub): handle multiple directives claiming an input/output/etc.
      //   - references: Map of #references to their targets.
      _DirectiveBinder.apply<DirectiveT>(
        template,
        _directiveMatcher,
        _foreignComponentMatcher,
        directives,
        foreignComponents,
        eagerDirectives,
        bindings,
        references,
        conflictingHostDirectiveBindings,
      );

      // Next, run the TemplateBinder to bind references, variables, and other entities within the
      // template. This extracts all the metadata that doesn't depend on directive matching.
      _TemplateBinder.applyWithScope(
        template,
        scope,
        expressions,
        symbols,
        nestingLevel,
        usedPipes,
        eagerPipes,
        deferBlocks,
        pipes,
      );

      // Finally, use the `Scope` to extract the entities present at every level of the template.
      // Note that this has to happen after the `TemplateBinder` has run, because it creates the
      // scopes of arrow functions within expressions.
      _extractScopedNodeEntities(scope, scopedNodeEntities);
    }

    // Bind the host element in a separate scope. Note that it only uses the
    // `TemplateBinder` since directives don't apply inside a host context.
    final host = target.host;
    if (host != null) {
      directives[host.node] = host.directives;
      _TemplateBinder.applyWithScope(
        host.node,
        Scope.apply(host.node),
        expressions,
        symbols,
        nestingLevel,
        usedPipes,
        eagerPipes,
        deferBlocks,
        pipes,
      );
    }

    return R3BoundTarget<DirectiveT>(
      target,
      directives,
      foreignComponents,
      eagerDirectives,
      bindings,
      references,
      expressions,
      symbols,
      nestingLevel,
      scopedNodeEntities,
      usedPipes,
      eagerPipes,
      deferBlocks,
      pipes,
      conflictingHostDirectiveBindings,
    );
  }
}

/// Represents a binding scope within a template.
///
/// Any variables, references, or other named entities declared within the template will
/// be captured and available by name in `namedEntities`. Additionally, child templates will
/// be analyzed and have their child `Scope`s available in `childScopes`.
class Scope implements Visitor<void> {
  Scope._(this.parentScope, this.rootNode)
      : isDeferred = parentScope != null && parentScope.isDeferred
            ? true
            : rootNode is DeferredBlock;

  /// Named members of the `Scope`, such as `Reference`s or `Variable`s.
  final Map<String, TemplateEntity> namedEntities = <String, TemplateEntity>{};

  /// Set of element-like nodes that belong to this scope.
  final Set<DirectiveOwner> elementLikeInScope = Set<DirectiveOwner>.identity();

  /// Child `Scope`s for immediately nested `ScopedNode`s.
  final Map<ScopedNode, Scope> childScopes = Map<ScopedNode, Scope>.identity();

  /// Whether this scope is deferred or if any of its ancestors are deferred.
  final bool isDeferred;

  final Scope? parentScope;
  final ScopedNode? rootNode;

  static Scope newRootScope() {
    return Scope._(null, null);
  }

  /// Process a template (either as a `Template` sub-template with variables, or a plain array of
  /// template `Node`s) and construct its `Scope`.
  ///
  /// [template] is a `ScopedNode` or a `List<Node>`.
  static Scope apply(Object template) {
    final scope = Scope.newRootScope();
    scope._ingest(template);
    return scope;
  }

  /// Internal method to process the scoped node and populate the `Scope`.
  void _ingest(Object nodeOrNodes) {
    if (nodeOrNodes is Template) {
      // Variables on an <ng-template> are defined in the inner scope.
      for (final node in nodeOrNodes.variables) {
        visitVariable(node);
      }

      // Process the nodes of the template.
      for (final node in nodeOrNodes.children) {
        node.visit<void>(this);
      }
    } else if (nodeOrNodes is IfBlockBranch) {
      if (nodeOrNodes.expressionAlias != null) {
        visitVariable(nodeOrNodes.expressionAlias!);
      }
      for (final node in nodeOrNodes.children) {
        node.visit<void>(this);
      }
    } else if (nodeOrNodes is ForLoopBlock) {
      visitVariable(nodeOrNodes.item);
      for (final v in nodeOrNodes.contextVariables) {
        visitVariable(v);
      }
      for (final node in nodeOrNodes.children) {
        node.visit<void>(this);
      }
    } else if (nodeOrNodes is BoundaryErrorBlock) {
      for (final v in nodeOrNodes.contextVariables) {
        visitVariable(v);
      }
      for (final node in nodeOrNodes.children) {
        node.visit<void>(this);
      }
    } else if (nodeOrNodes is SwitchBlockCaseGroup ||
        nodeOrNodes is ForLoopBlockEmpty ||
        nodeOrNodes is DeferredBlock ||
        nodeOrNodes is DeferredBlockError ||
        nodeOrNodes is DeferredBlockPlaceholder ||
        nodeOrNodes is DeferredBlockLoading ||
        nodeOrNodes is ContentBlock ||
        nodeOrNodes is BoundaryBlock ||
        nodeOrNodes is Content) {
      for (final node in _childrenOf(nodeOrNodes)) {
        node.visit<void>(this);
      }
    } else if (nodeOrNodes is ArrowFunction) {
      for (final param in nodeOrNodes.parameters) {
        _maybeDeclare(param);
      }
    } else if (nodeOrNodes is! HostElement) {
      // No overarching `Template` instance, so process the nodes directly.
      for (final node in nodeOrNodes as List<Node>) {
        node.visit<void>(this);
      }
    }
  }

  @override
  void visitElement(Element element) {
    _visitElementLike(element);
  }

  @override
  void visitTemplate(Template template) {
    elementLikeInScope.add(template);

    // References on a <ng-template> are defined in the outer scope, so capture them before
    // processing the template's child scope.
    for (final node in template.references) {
      visitReference(node);
    }

    // Next, create an inner scope and process the template within it.
    _ingestScopedNode(template);
  }

  @override
  void visitVariable(Variable variable) {
    // Declare the variable if it's not already.
    _maybeDeclare(variable);
  }

  @override
  void visitReference(Reference reference) {
    // Declare the variable if it's not already.
    _maybeDeclare(reference);
  }

  @override
  void visitDeferredBlock(DeferredBlock deferred) {
    _ingestScopedNode(deferred);
    deferred.placeholder?.visit<void>(this);
    deferred.loading?.visit<void>(this);
    deferred.error?.visit<void>(this);
  }

  @override
  void visitDeferredBlockPlaceholder(DeferredBlockPlaceholder block) {
    _ingestScopedNode(block);
  }

  @override
  void visitDeferredBlockError(DeferredBlockError block) {
    _ingestScopedNode(block);
  }

  @override
  void visitDeferredBlockLoading(DeferredBlockLoading block) {
    _ingestScopedNode(block);
  }

  @override
  void visitBoundaryBlock(BoundaryBlock block) {
    _ingestScopedNode(block);
    for (final node in block.errorBlocks) {
      node.visit<void>(this);
    }
  }

  @override
  void visitBoundaryErrorBlock(BoundaryErrorBlock block) {
    _ingestScopedNode(block);
  }

  @override
  void visitSwitchBlock(SwitchBlock block) {
    for (final node in block.groups) {
      node.visit<void>(this);
    }
  }

  @override
  void visitSwitchBlockCase(SwitchBlockCase block) {}

  @override
  void visitSwitchBlockCaseGroup(SwitchBlockCaseGroup block) {
    _ingestScopedNode(block);
  }

  @override
  void visitSwitchExhaustiveCheck(SwitchExhaustiveCheck block) {}

  @override
  void visitForLoopBlock(ForLoopBlock block) {
    _ingestScopedNode(block);
    block.empty?.visit<void>(this);
  }

  @override
  void visitForLoopBlockEmpty(ForLoopBlockEmpty block) {
    _ingestScopedNode(block);
  }

  @override
  void visitIfBlock(IfBlock block) {
    for (final node in block.branches) {
      node.visit<void>(this);
    }
  }

  @override
  void visitIfBlockBranch(IfBlockBranch block) {
    _ingestScopedNode(block);
  }

  @override
  void visitContent(Content content) {
    // Defined in the outer scope, as those of an element.
    content.references.forEach(visitReference);
    _ingestScopedNode(content);
  }

  @override
  void visitContentBlock(ContentBlock block) {
    _ingestScopedNode(block);
  }

  @override
  void visitLetDeclaration(LetDeclaration decl) {
    _maybeDeclare(decl);
  }

  // Unused visitors.
  @override
  void visitBoundAttribute(BoundAttribute attr) {}
  @override
  void visitBoundEvent(BoundEvent event) {}
  @override
  void visitBoundText(BoundText text) {}
  @override
  void visitText(Text text) {}
  @override
  void visitTextAttribute(TextAttribute attr) {}
  @override
  void visitIcu(Icu icu) {}
  @override
  void visitDeferredTrigger(DeferredTrigger trigger) {}
  @override
  void visitUnknownBlock(UnknownBlock block) {}

  void _visitElementLike(Element node) {
    for (final current in node.references) {
      visitReference(current);
    }
    for (final current in node.children) {
      current.visit<void>(this);
    }
    elementLikeInScope.add(node);
  }

  /// Returns all enclosing `DeferredBlock`s for this scope, ordered from outermost to innermost.
  List<DeferredBlock> getEnclosingDeferBlocks() {
    final blocks = <DeferredBlock>[];
    Scope? current = this;
    while (current != null) {
      final rootNode = current.rootNode;
      if (rootNode is DeferredBlock) {
        blocks.add(rootNode);
      }
      current = current.parentScope;
    }
    return blocks.reversed.toList();
  }

  void _maybeDeclare(TemplateEntity thing) {
    // Declare something with a name, as long as that name isn't taken.
    final name = templateEntityName(thing);
    if (!namedEntities.containsKey(name)) {
      namedEntities[name] = thing;
    }
  }

  /// Look up a variable within this `Scope`.
  ///
  /// This can recurse into a parent `Scope` if it's available.
  TemplateEntity? lookup(String name) {
    if (namedEntities.containsKey(name)) {
      // Found in the local scope.
      return namedEntities[name]!;
    } else if (parentScope != null) {
      // Not in the local scope, but there's a parent scope so check there.
      return parentScope!.lookup(name);
    } else {
      // At the top level and it wasn't found.
      return null;
    }
  }

  /// Get the child scope for a `ScopedNode`.
  ///
  /// This should always be defined.
  Scope getChildScope(ScopedNode node) {
    final res = childScopes[node];
    if (res == null) {
      throw StateError('Assertion error: child scope for $node not found');
    }
    return res;
  }

  /// Gets the scope of an arrow function that is a direct child of this scope, creating it
  /// if necessary. Arrow function scopes are created lazily, because the initial pass that
  /// constructs the `Scope` tree only processes template nodes, not the expressions within them.
  Scope getOrCreateArrowFunctionScope(ArrowFunction node) {
    return childScopes[node] ?? _ingestScopedNode(node);
  }

  Scope _ingestScopedNode(ScopedNode node) {
    final scope = Scope._(this, node);
    scope._ingest(node);
    childScopes[node] = scope;
    return scope;
  }
}

/// Children of the scoped nodes that simply contain children.
List<Node> _childrenOf(Object node) {
  if (node is SwitchBlockCaseGroup) return node.children;
  if (node is ForLoopBlockEmpty) return node.children;
  if (node is DeferredBlock) return node.children;
  if (node is DeferredBlockError) return node.children;
  if (node is DeferredBlockPlaceholder) return node.children;
  if (node is DeferredBlockLoading) return node.children;
  if (node is ContentBlock) return node.children;
  if (node is BoundaryBlock) return node.children;
  if (node is Content) return node.children;
  throw ArgumentError.value(node, 'node', 'Node has no children');
}

/// Processes a template and matches directives on nodes (elements and templates).
///
/// Usually used via the static `apply()` method.
class _DirectiveBinder<DirectiveT extends DirectiveMeta>
    implements Visitor<void> {
  _DirectiveBinder._(
    this._directiveMatcher,
    this._foreignMatcher,
    this._directives,
    this._foreignComponents,
    this._eagerDirectives,
    this._bindings,
    this._references,
    this._conflictingHostDirectiveBindings,
  );

  // Indicates whether we are visiting elements within a `defer` block
  bool _isInDeferBlock = false;

  final DirectiveMatcher<DirectiveT>? _directiveMatcher;
  final SelectorlessMatcher<ForeignComponentMeta>? _foreignMatcher;
  final _MatchedDirectives<DirectiveT> _directives;
  final Map<Element, ForeignComponentMeta> _foreignComponents;
  final List<DirectiveT> _eagerDirectives;
  final _BindingsMap _bindings;
  final _ReferenceMap _references;
  final Map<DirectiveOwner, List<ConflictingHostDirectiveBinding<DirectiveT>>>
      _conflictingHostDirectiveBindings;

  /// Process a template (list of `Node`s) and perform directive matching against each node.
  ///
  /// [template] the list of template `Node`s to match (recursively).
  /// [directiveMatcher] a `SelectorMatcher` containing the directives that are in scope for
  /// this template.
  /// Returns three maps which contain information about directives in the template: the
  /// `directives` map which lists directives matched on each node, the `bindings` map which
  /// indicates which directives claimed which bindings (inputs, outputs, etc), and the `references`
  /// map which resolves #references (`Reference`s) within the template to the named directive or
  /// template node.
  static void apply<DirectiveT extends DirectiveMeta>(
    List<Node> template,
    DirectiveMatcher<DirectiveT>? directiveMatcher,
    SelectorlessMatcher<ForeignComponentMeta>? foreignMatcher,
    _MatchedDirectives<DirectiveT> directives,
    Map<Element, ForeignComponentMeta> foreignComponents,
    List<DirectiveT> eagerDirectives,
    _BindingsMap bindings,
    _ReferenceMap references,
    Map<DirectiveOwner, List<ConflictingHostDirectiveBinding<DirectiveT>>>
        conflictingHostDirectiveBindings,
  ) {
    final matcher = _DirectiveBinder<DirectiveT>._(
      directiveMatcher,
      foreignMatcher,
      directives,
      foreignComponents,
      eagerDirectives,
      bindings,
      references,
      conflictingHostDirectiveBindings,
    );
    matcher._ingest(template);
  }

  void _ingest(List<Node> template) {
    for (final node in template) {
      node.visit<void>(this);
    }
  }

  @override
  void visitElement(Element element) {
    _visitElementOrTemplate(element);
  }

  @override
  void visitTemplate(Template template) {
    _visitElementOrTemplate(template);
  }

  @override
  void visitDeferredBlock(DeferredBlock deferred) {
    final wasInDeferBlock = _isInDeferBlock;
    _isInDeferBlock = true;
    for (final child in deferred.children) {
      child.visit<void>(this);
    }
    _isInDeferBlock = wasInDeferBlock;

    deferred.placeholder?.visit<void>(this);
    deferred.loading?.visit<void>(this);
    deferred.error?.visit<void>(this);
  }

  @override
  void visitDeferredBlockPlaceholder(DeferredBlockPlaceholder block) {
    for (final child in block.children) {
      child.visit<void>(this);
    }
  }

  @override
  void visitDeferredBlockError(DeferredBlockError block) {
    for (final child in block.children) {
      child.visit<void>(this);
    }
  }

  @override
  void visitDeferredBlockLoading(DeferredBlockLoading block) {
    for (final child in block.children) {
      child.visit<void>(this);
    }
  }

  @override
  void visitBoundaryBlock(BoundaryBlock block) {
    for (final child in block.children) {
      child.visit<void>(this);
    }
    for (final node in block.errorBlocks) {
      node.visit<void>(this);
    }
  }

  @override
  void visitBoundaryErrorBlock(BoundaryErrorBlock block) {
    for (final child in block.children) {
      child.visit<void>(this);
    }
  }

  @override
  void visitSwitchBlock(SwitchBlock block) {
    for (final node in block.groups) {
      node.visit<void>(this);
    }
  }

  @override
  void visitSwitchBlockCase(SwitchBlockCase block) {
    // DirectiveBinder does not visit expressions
  }

  @override
  void visitSwitchBlockCaseGroup(SwitchBlockCaseGroup block) {
    for (final node in block.children) {
      node.visit<void>(this);
    }
  }

  @override
  void visitSwitchExhaustiveCheck(SwitchExhaustiveCheck block) {}

  @override
  void visitForLoopBlock(ForLoopBlock block) {
    block.item.visit<void>(this);
    for (final v in block.contextVariables) {
      v.visit<void>(this);
    }
    for (final node in block.children) {
      node.visit<void>(this);
    }
    block.empty?.visit<void>(this);
  }

  @override
  void visitForLoopBlockEmpty(ForLoopBlockEmpty block) {
    for (final node in block.children) {
      node.visit<void>(this);
    }
  }

  @override
  void visitIfBlock(IfBlock block) {
    for (final node in block.branches) {
      node.visit<void>(this);
    }
  }

  @override
  void visitIfBlockBranch(IfBlockBranch block) {
    block.expressionAlias?.visit<void>(this);
    for (final node in block.children) {
      node.visit<void>(this);
    }
  }

  @override
  void visitContent(Content content) {
    for (final ref in content.references) {
      if (ref.value.trim().isEmpty) _references[ref] = content;
    }
    for (final child in content.children) {
      child.visit<void>(this);
    }
  }

  @override
  void visitContentBlock(ContentBlock block) {
    for (final child in block.children) {
      child.visit<void>(this);
    }
  }

  void _visitElementOrTemplate(Node node) {
    // TS: `node: Element | Template`.
    final matchedDirectives = <DirectiveT>[];
    final references =
        node is Element ? node.references : (node as Template).references;
    final children = node is Element ? node.children : (node as Template).children;

    final directiveMatcher = _directiveMatcher;
    if (directiveMatcher != null) {
      final cssSelector = createCssSelectorFromNode(node);
      directiveMatcher.match(
          cssSelector, (_, results) => matchedDirectives.addAll(results));
      _trackSelectorBasedBindingsAndDirectives(node, matchedDirectives);
    } else {
      for (final ref in references) {
        if (ref.value.trim() == '') {
          _references[ref] = node;
        }
      }
    }

    final foreignMatcher = _foreignMatcher;
    if (foreignMatcher != null && node is Element) {
      final foreignMatches = foreignMatcher.match(node.name);
      if (foreignMatches.isNotEmpty) {
        if (matchedDirectives.isNotEmpty) {
          throw StateError(
            "Conflict: Element '${node.name}' matches both an Angular directive and a foreign component.",
          );
        }
        // We assume at most one foreign component matches by name.
        _foreignComponents[node] = foreignMatches[0];
      }
    }

    for (final child in children) {
      child.visit<void>(this);
    }
  }

  void _trackMatchedDirectives(
      DirectiveOwner node, List<DirectiveT> matchedDirectives) {
    if (matchedDirectives.isNotEmpty) {
      final directives = _dedupeAndMergeDirectives(node, matchedDirectives);
      _directives[node] = directives;
      if (!_isInDeferBlock) {
        _eagerDirectives.addAll(directives);
      }
    }
  }

  List<DirectiveT> _dedupeAndMergeDirectives(
      DirectiveOwner node, List<DirectiveT> matches) {
    if (matches.isEmpty ||
        matches.every((dir) => dir.matchSource == MatchSource.Selector)) {
      return matches;
    }

    final selectorMatches = <String>{};
    final hostDirectives = <String, List<DirectiveT>>{};
    final mergedHostDirectives = <String, DirectiveT>{};

    for (final dir in matches) {
      if (dir.matchSource == MatchSource.Selector) {
        selectorMatches.add(dir.ref.key);
      } else {
        hostDirectives.putIfAbsent(dir.ref.key, () => <DirectiveT>[]).add(dir);
      }
    }

    for (final entry in hostDirectives.entries) {
      final key = entry.key;
      final directives = entry.value;
      // Filter out host directives that also matched through the template.
      if (selectorMatches.contains(key)) {
        continue;
      }

      if (directives.length == 1) {
        // Based on the prior loop, we should always have at least one directive.
        mergedHostDirectives[key] = directives[0];
        continue;
      }

      final inputs = <ClassPropertyName, InputOrOutput>{};
      final outputs = <ClassPropertyName, InputOrOutput>{};

      // Merge the bindings for all duplicate host directives.
      for (final dir in directives) {
        _mergeMapping(node, dir, 'input', inputs, dir.inputs);
        _mergeMapping(node, dir, 'output', outputs, dir.outputs);
      }

      mergedHostDirectives[key] = directives[0].withMergedBindings(
        ClassPropertyMapping.fromMappedObject<InputOrOutput>(inputs),
        ClassPropertyMapping.fromMappedObject<InputOrOutput>(outputs),
      ) as DirectiveT;
    }

    final result = <DirectiveT>[];
    for (final dir in matches) {
      if (dir.matchSource == MatchSource.Selector) {
        result.add(dir);
      } else if (mergedHostDirectives.containsKey(dir.ref.key)) {
        result.add(mergedHostDirectives[dir.ref.key] as DirectiveT);
        mergedHostDirectives.remove(dir.ref.key);
      }
    }
    return result;
  }

  void _mergeMapping(
    DirectiveOwner node,
    DirectiveT directive,
    String kind,
    Map<ClassPropertyName, InputOrOutput> accumulator,
    ClassPropertyMapping bindings,
  ) {
    for (final binding in bindings) {
      final existing = accumulator[binding.classPropertyName];

      // Untracked binding, track it.
      if (existing == null) {
        accumulator[binding.classPropertyName] = binding;
        continue;
      }

      // If the binding is already tracked, but is equivalent to the existing binding, we can keep it.
      if (existing.bindingPropertyName == binding.bindingPropertyName &&
          existing.classPropertyName == binding.classPropertyName &&
          existing.isSignal == binding.isSignal) {
        continue;
      }

      // Otherwise track the binding as conflicting so it can be reported later.
      final conflictsForNode = _conflictingHostDirectiveBindings.putIfAbsent(
          node, () => <ConflictingHostDirectiveBinding<DirectiveT>>[]);

      ConflictingHostDirectiveBinding<DirectiveT>? conflict;
      for (final current in conflictsForNode) {
        if (current.directive.ref.key == directive.ref.key &&
            current.kind == kind &&
            current.classPropertyName == binding.classPropertyName) {
          conflict = current;
          break;
        }
      }

      if (conflict == null) {
        conflict = ConflictingHostDirectiveBinding<DirectiveT>(
          directive: directive,
          kind: kind,
          classPropertyName: existing.classPropertyName,
          conflictingAliases: <String>{existing.bindingPropertyName},
        );
        conflictsForNode.add(conflict);
      }

      conflict.conflictingAliases.add(binding.bindingPropertyName);
    }
  }

  void _trackSelectorBasedBindingsAndDirectives(
    Node node,
    List<DirectiveT> directives,
  ) {
    // TS: `node: Element | Template`.
    _trackMatchedDirectives(node, directives);

    final List<Reference> nodeReferences;
    final List<BoundAttribute> nodeInputs;
    final List<TextAttribute> nodeAttributes;
    final List<BoundEvent> nodeOutputs;
    if (node is Element) {
      nodeReferences = node.references;
      nodeInputs = node.inputs;
      nodeAttributes = node.attributes;
      nodeOutputs = node.outputs;
    } else {
      final template = node as Template;
      nodeReferences = template.references;
      nodeInputs = template.inputs;
      nodeAttributes = template.attributes;
      nodeOutputs = template.outputs;
    }

    // Resolve any references that are created on this node.
    for (final ref in nodeReferences) {
      DirectiveT? dirTarget;

      // If the reference expression is empty, then it matches the "primary" directive on the node
      // (if there is one). Otherwise it matches the host node itself (either an element or
      // <ng-template> node).
      if (ref.value.trim() == '') {
        // This could be a reference to a component if there is one.
        dirTarget = _firstWhereOrNull(directives, (dir) => dir.isComponent);
      } else {
        // This should be a reference to a directive exported via exportAs.
        dirTarget = _firstWhereOrNull(
          directives,
          (dir) =>
              dir.exportAs != null &&
              dir.exportAs!.any((value) => value == ref.value),
        );
        // Check if a matching directive was found.
        if (dirTarget == null) {
          // No matching directive was found - this reference points to an unknown target. Leave it
          // unmapped.
          continue;
        }
      }

      if (dirTarget != null) {
        // This reference points to a directive.
        _references[ref] = DirectiveReferenceTarget<DirectiveT>(dirTarget, node);
      } else {
        // This reference points to the node itself.
        _references[ref] = node;
      }
    }

    // Associate attributes/bindings on the node with directives or with the node itself.
    void setAttributeBinding(Node attribute, String name, String ioType) {
      final dir = _firstWhereOrNull(
        directives,
        (dir) => (ioType == 'inputs' ? dir.inputs : dir.outputs)
            .hasBindingPropertyName(name),
      );
      final Object binding = dir ?? node;
      _bindings[attribute] = binding;
    }

    // Node inputs (bound attributes) and text attributes can be bound to an
    // input on a directive.
    for (final input in nodeInputs) {
      setAttributeBinding(input, input.name, 'inputs');
    }
    for (final attr in nodeAttributes) {
      setAttributeBinding(attr, attr.name, 'inputs');
    }
    if (node is Template) {
      for (final attr in node.templateAttrs) {
        final name = attr is BoundAttribute
            ? attr.name
            : (attr as TextAttribute).name;
        setAttributeBinding(attr, name, 'inputs');
      }
    }
    // Node outputs (bound events) can be bound to an output on a directive.
    for (final output in nodeOutputs) {
      setAttributeBinding(output, output.name, 'outputs');
    }
  }

  // Unused visitors.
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
  void visitBoundAttributeOrEvent(Node node) {}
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
}

T? _firstWhereOrNull<T>(List<T> list, bool Function(T) test) {
  for (final item in list) {
    if (test(item)) return item;
  }
  return null;
}

/// Processes a template and extract metadata about expressions and symbols within.
///
/// This is a companion to the `DirectiveBinder` that doesn't require knowledge of directives matched
/// within the template in order to operate.
///
/// Expressions are visited by the superclass `RecursiveAstVisitor`, with custom logic provided
/// by overridden methods from that visitor.
class _TemplateBinder extends CombinedRecursiveAstVisitor {
  _TemplateBinder._(
    this._bindings,
    this._symbols,
    this._usedPipes,
    this._eagerPipes,
    this._deferBlocks,
    this._nestingLevel,
    this._scope,
    this._rootNode,
    this._level,
    this._pipes,
  );

  void _visitNode(Node node) => node.visit<void>(this);

  final Map<AST, TemplateEntity> _bindings;
  final Map<TemplateEntity, ScopedNode> _symbols;
  final Set<String> _usedPipes;
  final Set<String> _eagerPipes;
  final _DeferBlockScopes _deferBlocks;
  final Map<ScopedNode, int> _nestingLevel;
  final Scope _scope;
  final ScopedNode? _rootNode;
  final int _level;
  final Map<BindingPipe, List<DeferredBlock>> _pipes;

  /// Process a template and extract metadata about expressions and symbols within.
  ///
  /// [nodeOrNodes] the nodes of the template to process
  /// [scope] the `Scope` of the template being processed.
  /// Returns three maps which contain metadata about the template: `expressions` which interprets
  /// special `AST` nodes in expressions as pointing to references or variables declared within the
  /// template, `symbols` which maps those variables and references to the nested `Template` which
  /// declares them, if any, and `nestingLevel` which associates each `Template` with a integer
  /// nesting level (how many levels deep within the template structure the `Template` is), starting
  /// at 1.
  static void applyWithScope(
    Object nodeOrNodes,
    Scope scope,
    Map<AST, TemplateEntity> expressions,
    Map<TemplateEntity, ScopedNode> symbols,
    Map<ScopedNode, int> nestingLevel,
    Set<String> usedPipes,
    Set<String> eagerPipes,
    _DeferBlockScopes deferBlocks,
    Map<BindingPipe, List<DeferredBlock>> pipes,
  ) {
    final template = nodeOrNodes is Template ? nodeOrNodes : null;
    // The top-level template has nesting level 0.
    final binder = _TemplateBinder._(
      expressions,
      symbols,
      usedPipes,
      eagerPipes,
      deferBlocks,
      nestingLevel,
      scope,
      template,
      0,
      pipes,
    );
    binder._ingest(nodeOrNodes);
  }

  void _ingest(Object nodeOrNodes) {
    if (nodeOrNodes is Template) {
      // For <ng-template>s, process only variables and child nodes. Inputs, outputs, templateAttrs,
      // and references were all processed in the scope of the containing template.
      nodeOrNodes.variables.forEach(_visitNode);
      nodeOrNodes.children.forEach(_visitNode);

      // Set the nesting level.
      _nestingLevel[nodeOrNodes] = _level;
    } else if (nodeOrNodes is IfBlockBranch) {
      if (nodeOrNodes.expressionAlias != null) {
        _visitNode(nodeOrNodes.expressionAlias!);
      }
      nodeOrNodes.children.forEach(_visitNode);
      _nestingLevel[nodeOrNodes] = _level;
    } else if (nodeOrNodes is ForLoopBlock) {
      _visitNode(nodeOrNodes.item);
      for (final v in nodeOrNodes.contextVariables) {
        _visitNode(v);
      }
      nodeOrNodes.trackBy?.visit(this);
      nodeOrNodes.children.forEach(_visitNode);
      _nestingLevel[nodeOrNodes] = _level;
    } else if (nodeOrNodes is DeferredBlock) {
      if (!identical(_scope.rootNode, nodeOrNodes)) {
        throw StateError(
          'Assertion error: resolved incorrect scope for deferred block $nodeOrNodes',
        );
      }
      _deferBlocks.add((nodeOrNodes, _scope));
      for (final node in nodeOrNodes.children) {
        node.visit<void>(this);
      }
      _nestingLevel[nodeOrNodes] = _level;
    } else if (nodeOrNodes is BoundaryErrorBlock) {
      for (final v in nodeOrNodes.contextVariables) {
        _visitNode(v);
      }
      nodeOrNodes.expression?.visit(this);
      for (final node in nodeOrNodes.children) {
        node.visit<void>(this);
      }
      _nestingLevel[nodeOrNodes] = _level;
    } else if (nodeOrNodes is SwitchBlockCaseGroup ||
        nodeOrNodes is ForLoopBlockEmpty ||
        nodeOrNodes is DeferredBlockError ||
        nodeOrNodes is DeferredBlockPlaceholder ||
        nodeOrNodes is DeferredBlockLoading ||
        nodeOrNodes is ContentBlock ||
        nodeOrNodes is BoundaryBlock ||
        nodeOrNodes is Content) {
      for (final node in _childrenOf(nodeOrNodes)) {
        node.visit<void>(this);
      }
      _nestingLevel[nodeOrNodes] = _level;
    } else if (nodeOrNodes is HostElement) {
      // Host elements are always at the top level.
      nodeOrNodes.bindings.forEach(_visitNode);
      nodeOrNodes.listeners.forEach(_visitNode);
      _nestingLevel[nodeOrNodes] = 0;
    } else if (nodeOrNodes is ArrowFunction) {
      for (final param in nodeOrNodes.parameters) {
        _symbols[param] = nodeOrNodes;
      }
      nodeOrNodes.body.visit(this);
    } else {
      // Visit each node from the top-level template.
      (nodeOrNodes as List<Node>).forEach(_visitNode);
    }
  }

  @override
  void visitTemplate(Template template) {
    // First, visit inputs, outputs and template attributes of the template node.
    template.inputs.forEach(_visitNode);
    template.outputs.forEach(_visitNode);
    template.templateAttrs.forEach(_visitNode);
    template.references.forEach(_visitNode);

    // Next, recurse into the template.
    _ingestScopedNode(template);
  }

  @override
  void visitVariable(Variable variable) {
    // Register the `Variable` as a symbol in the current `Template`.
    if (_rootNode != null) {
      _symbols[variable] = _rootNode;
    }
  }

  @override
  void visitReference(Reference reference) {
    // Register the `Reference` as a symbol in the current `Template`.
    if (_rootNode != null) {
      _symbols[reference] = _rootNode;
    }
  }

  @override
  void visitDeferredBlock(DeferredBlock deferred) {
    _ingestScopedNode(deferred);
    deferred.triggers.when?.value.visit(this);
    deferred.prefetchTriggers.when?.value.visit(this);
    deferred.hydrateTriggers.when?.value.visit(this);
    deferred.hydrateTriggers.never?.visit<void>(this);
    if (deferred.placeholder != null) _visitNode(deferred.placeholder!);
    if (deferred.loading != null) _visitNode(deferred.loading!);
    if (deferred.error != null) _visitNode(deferred.error!);
  }

  @override
  void visitDeferredBlockPlaceholder(DeferredBlockPlaceholder block) {
    _ingestScopedNode(block);
  }

  @override
  void visitDeferredBlockError(DeferredBlockError block) {
    _ingestScopedNode(block);
  }

  @override
  void visitDeferredBlockLoading(DeferredBlockLoading block) {
    _ingestScopedNode(block);
  }

  @override
  void visitBoundaryBlock(BoundaryBlock block) {
    _ingestScopedNode(block);
    for (final node in block.errorBlocks) {
      node.visit<void>(this);
    }
  }

  @override
  void visitBoundaryErrorBlock(BoundaryErrorBlock block) {
    _ingestScopedNode(block);
  }

  @override
  void visitSwitchBlockCase(SwitchBlockCase block) {
    block.expression?.visit(this);
  }

  @override
  void visitSwitchBlockCaseGroup(SwitchBlockCaseGroup block) {
    for (final caseNode in block.cases) {
      caseNode.visit<void>(this);
    }
    _ingestScopedNode(block);
  }

  @override
  void visitSwitchExhaustiveCheck(SwitchExhaustiveCheck block) {
    block.expression?.visit(this);
  }

  @override
  void visitForLoopBlock(ForLoopBlock block) {
    block.expression.visit(this);
    _ingestScopedNode(block);
    block.empty?.visit<void>(this);
  }

  @override
  void visitForLoopBlockEmpty(ForLoopBlockEmpty block) {
    _ingestScopedNode(block);
  }

  @override
  void visitIfBlockBranch(IfBlockBranch block) {
    block.expression?.visit(this);
    _ingestScopedNode(block);
  }

  @override
  void visitContent(Content content) {
    content.references.forEach(_visitNode);
    _ingestScopedNode(content);
  }

  @override
  void visitContentBlock(ContentBlock block) {
    _ingestScopedNode(block);
  }

  @override
  void visitLetDeclaration(LetDeclaration decl) {
    super.visitLetDeclaration(decl);

    if (_rootNode != null) {
      _symbols[decl] = _rootNode;
    }
  }

  @override
  dynamic visitPipe(BindingPipe ast, dynamic context) {
    _usedPipes.add(ast.name);
    if (!_scope.isDeferred) {
      _eagerPipes.add(ast.name);
    }
    _pipes[ast] = _scope.getEnclosingDeferBlocks();
    return super.visitPipe(ast, context);
  }

  // These five types of AST expressions can refer to expression roots, which could be variables
  // or references in the current scope.

  @override
  dynamic visitPropertyRead(PropertyRead ast, dynamic context) {
    _maybeMap(ast, ast.receiver, ast.name);
    return super.visitPropertyRead(ast, context);
  }

  @override
  dynamic visitSafePropertyRead(SafePropertyRead ast, dynamic context) {
    _maybeMap(ast, ast.receiver, ast.name);
    return super.visitSafePropertyRead(ast, context);
  }

  @override
  dynamic visitArrowFunction(ArrowFunction ast, dynamic context) {
    // Arrow functions introduce a new scope for their parameters. Note that they don't
    // create a new view so the binder for the body stays at the same nesting level.
    final binder = _TemplateBinder._(
      _bindings,
      _symbols,
      _usedPipes,
      _eagerPipes,
      _deferBlocks,
      _nestingLevel,
      _scope.getOrCreateArrowFunctionScope(ast),
      ast,
      _level,
      _pipes,
    );
    binder._ingest(ast);
  }

  void _ingestScopedNode(ScopedNode node) {
    final childScope = _scope.getChildScope(node);
    final binder = _TemplateBinder._(
      _bindings,
      _symbols,
      _usedPipes,
      _eagerPipes,
      _deferBlocks,
      _nestingLevel,
      childScope,
      node,
      _level + 1,
      _pipes,
    );
    binder._ingest(node);
  }

  void _maybeMap(AST ast, AST receiver, String name) {
    // TS: `ast: PropertyRead | SafePropertyRead`.
    // If the receiver of the expression isn't the `ImplicitReceiver`, this isn't the root of an
    // `AST` expression that maps to a `Variable` or `Reference`.
    if (receiver is! ImplicitReceiver) {
      return;
    }

    // Check whether the name exists in the current scope. If so, map it. Otherwise, the name is
    // probably a property on the top-level component context.
    final target = _scope.lookup(name);
    if (target != null) {
      _bindings[ast] = target;
    }
  }
}

/// Metadata container for a `Target` that allows queries for specific bits of metadata.
///
/// See `BoundTarget` for documentation on the individual methods.
class R3BoundTarget<DirectiveT extends DirectiveMeta>
    implements BoundTarget<DirectiveT> {
  R3BoundTarget(
    this.target,
    this._directives,
    this._foreignComponents,
    this._eagerDirectives,
    this._bindings,
    this._references,
    this._exprTargets,
    this._symbols,
    this._nestingLevel,
    this._scopedNodeEntities,
    this._usedPipes,
    this._eagerPipes,
    _DeferBlockScopes rawDeferred,
    this._pipes,
    this._conflictingHostDirectiveBindings,
  )   : _deferredBlocks = rawDeferred.map((current) => current.$1).toList(),
        _deferredScopes = Map<DeferredBlock, Scope>.identity()
          ..addEntries(
              rawDeferred.map((current) => MapEntry(current.$1, current.$2)));

  /// Deferred blocks, ordered as they appear in the template.
  final List<DeferredBlock> _deferredBlocks;

  /// Map of deferred blocks to their scope.
  final Map<DeferredBlock, Scope> _deferredScopes;

  @override
  final Target<DirectiveT> target;
  final _MatchedDirectives<DirectiveT> _directives;
  final Map<Element, ForeignComponentMeta> _foreignComponents;
  final List<DirectiveT> _eagerDirectives;
  final _BindingsMap _bindings;
  final _ReferenceMap _references;
  final Map<AST, TemplateEntity> _exprTargets;
  final Map<TemplateEntity, ScopedNode> _symbols;
  final Map<ScopedNode, int> _nestingLevel;
  final _ScopedNodeEntities _scopedNodeEntities;
  final Set<String> _usedPipes;
  final Set<String> _eagerPipes;
  final Map<BindingPipe, List<DeferredBlock>> _pipes;
  final Map<DirectiveOwner, List<ConflictingHostDirectiveBinding<DirectiveT>>>
      _conflictingHostDirectiveBindings;

  @override
  Set<TemplateEntity> getEntitiesInScope(ScopedNode? node) {
    return _scopedNodeEntities[node] ?? Set<TemplateEntity>.identity();
  }

  @override
  List<DirectiveT>? getDirectivesOfNode(DirectiveOwner node) {
    return _directives[node];
  }

  @override
  ForeignComponentMeta? getForeignComponent(Element element) {
    return _foreignComponents[element];
  }

  @override
  ReferenceTarget? getReferenceTarget(Reference ref) {
    return _references[ref];
  }

  @override
  Object? getConsumerOfBinding(Node binding) {
    return _bindings[binding];
  }

  @override
  TemplateEntity? getExpressionTarget(AST expr) {
    return _exprTargets[expr];
  }

  @override
  ScopedNode? getDefinitionNodeOfSymbol(TemplateEntity symbol) {
    return _symbols[symbol];
  }

  @override
  int getNestingLevel(ScopedNode node) {
    return _nestingLevel[node] ?? 0;
  }

  @override
  List<DirectiveT> getUsedDirectives() {
    final set = Set<DirectiveT>.identity();
    for (final dirs in _directives.values) {
      set.addAll(dirs);
    }
    return set.toList();
  }

  @override
  List<DirectiveT> getEagerlyUsedDirectives() {
    final set = Set<DirectiveT>.identity()..addAll(_eagerDirectives);
    return set.toList();
  }

  @override
  List<String> getUsedPipes() {
    return _usedPipes.toList();
  }

  @override
  List<String> getEagerlyUsedPipes() {
    return _eagerPipes.toList();
  }

  @override
  List<DeferredBlock> getDeferBlocks() {
    return _deferredBlocks;
  }

  @override
  Element? getDeferredTriggerTarget(
      DeferredBlock block, DeferredTrigger trigger) {
    // Only triggers that refer to DOM nodes can be resolved.
    final String? name;
    if (trigger is InteractionDeferredTrigger) {
      name = trigger.reference;
    } else if (trigger is ViewportDeferredTrigger) {
      name = trigger.reference;
    } else if (trigger is HoverDeferredTrigger) {
      name = trigger.reference;
    } else {
      return null;
    }

    if (name == null) {
      Element? target;

      final placeholder = block.placeholder;
      if (placeholder != null) {
        for (final child in placeholder.children) {
          // Skip over comment nodes. Currently by default the template parser doesn't capture
          // comments, but we have a safeguard here just in case since it can be enabled.
          if (child is Comment) {
            continue;
          }

          // We can only infer the trigger if there's one root element node. Any other
          // nodes at the root make it so that we can't infer the trigger anymore.
          if (target != null) {
            return null;
          }

          if (child is Element) {
            target = child;
          }
        }
      }

      return target;
    }

    final outsideRef = _findEntityInScope(block, name);

    // First try to resolve the target in the scope of the main deferred block. Note that we
    // skip triggers defined inside the main block itself, because they might not exist yet.
    if (outsideRef is Reference &&
        !identical(getDefinitionNodeOfSymbol(outsideRef), block)) {
      final target = getReferenceTarget(outsideRef);

      if (target != null) {
        return _referenceTargetToElement(target);
      }
    }

    // If the trigger couldn't be found in the main block, check the
    // placeholder block which is shown before the main block has loaded.
    final placeholder = block.placeholder;
    if (placeholder != null) {
      final refInPlaceholder = _findEntityInScope(placeholder, name);
      final targetInPlaceholder = refInPlaceholder is Reference
          ? getReferenceTarget(refInPlaceholder)
          : null;

      if (targetInPlaceholder != null) {
        return _referenceTargetToElement(targetInPlaceholder);
      }
    }

    return null;
  }

  @override
  bool isDeferred(DirectiveOwner node) {
    return getDeferBlocksOfNode(node).isNotEmpty;
  }

  @override
  List<DeferredBlock> getDeferBlocksOfNode(DirectiveOwner node) {
    final blocks = <DeferredBlock>[];
    for (final block in _deferredBlocks) {
      if (!_deferredScopes.containsKey(block)) {
        continue;
      }

      final stack = <Scope>[_deferredScopes[block]!];

      while (stack.isNotEmpty) {
        final current = stack.removeLast();

        if (current.elementLikeInScope.contains(node)) {
          blocks.add(block);
          break;
        }

        stack.addAll(current.childScopes.values);
      }
    }

    return blocks;
  }

  @override
  List<DeferredBlock> getDeferBlocksOfPipe(BindingPipe ast) {
    return _pipes[ast] ?? <DeferredBlock>[];
  }

  @override
  List<ConflictingHostDirectiveBinding<DirectiveT>>?
      getConflictingHostDirectiveBindings(DirectiveOwner node) {
    return _conflictingHostDirectiveBindings[node];
  }

  /// Finds an entity with a specific name in a scope.
  /// [rootNode] Root node of the scope.
  /// [name] Name of the entity.
  TemplateEntity? _findEntityInScope(ScopedNode rootNode, String name) {
    final entities = getEntitiesInScope(rootNode);

    for (final entity in entities) {
      if (templateEntityName(entity) == name) {
        return entity;
      }
    }

    return null;
  }

  /// Coerces a `ReferenceTarget` to an `Element`, if possible.
  Element? _referenceTargetToElement(ReferenceTarget target) {
    if (target is Element) {
      return target;
    }

    if (target is Template || target is Content) {
      return null;
    }

    final directiveTarget = target as DirectiveReferenceTarget<Object?>;
    if (directiveTarget.node is HostElement) {
      return null;
    }

    return _referenceTargetToElement(directiveTarget.node);
  }
}

void _extractScopedNodeEntities(
    Scope rootScope, _ScopedNodeEntities templateEntities) {
  final entityMap = Map<ScopedNode?, Map<String, TemplateEntity>>.identity();

  Map<String, TemplateEntity> extractScopeEntities(Scope scope) {
    if (entityMap.containsKey(scope.rootNode)) {
      return entityMap[scope.rootNode]!;
    }

    final currentEntities = scope.namedEntities;

    Map<String, TemplateEntity> entities;
    if (scope.parentScope != null) {
      entities = <String, TemplateEntity>{
        ...extractScopeEntities(scope.parentScope!),
        ...currentEntities,
      };
    } else {
      entities = Map<String, TemplateEntity>.of(currentEntities);
    }

    entityMap[scope.rootNode] = entities;
    return entities;
  }

  final scopesToProcess = <Scope>[rootScope];
  while (scopesToProcess.isNotEmpty) {
    final scope = scopesToProcess.removeLast();
    for (final childScope in scope.childScopes.values) {
      scopesToProcess.add(childScope);
    }
    extractScopeEntities(scope);
  }

  entityMap.forEach((template, entities) {
    templateEntities[template] = Set<TemplateEntity>.identity()
      ..addAll(entities.values);
  });
}

