// Ported from angular/packages/compiler/src/render3/view/t2_api.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * TS union types are represented as follows:
//   - `ScopedNode` (Template | SwitchBlockCaseGroup | IfBlockBranch | ForLoopBlock |
//     ForLoopBlockEmpty | DeferredBlock | DeferredBlockError | DeferredBlockLoading |
//     DeferredBlockPlaceholder | Content | ContentBlock | HostElement | ArrowFunction, and
//     BoundaryBlock | BoundaryErrorBlock which the binder also scopes) is `Object` because
//     `ArrowFunction` is an expression AST node. See [isScopedNode].
//   - `TemplateEntity` (Reference | Variable | LetDeclaration | ArrowFunctionIdentifierParameter)
//     is `Object`. Use [templateEntityName] to get the name of an entity.
//   - `DirectiveOwner` (Element | Template | HostElement) is `t.Node`.
//   - `ReferenceTarget<D>` (`{directive, node}` | Element | Template) is `Object`: either a
//     `t.Element`, a `t.Template`, a [DirectiveReferenceTarget] or, in AngularDart templates,
//     a `t.Content`.
//   - `BoundTarget.getConsumerOfBinding` returns `Object?`: a directive (`DirectiveT`), a
//     `t.Element` or a `t.Template`.
// * `DirectiveMeta` is an interface to be implemented by the consumer. Because TS merges
//   duplicate host directives with an object spread (`{...directive, inputs, outputs}`), Dart
//   directive metadata must implement [DirectiveMeta.withMergedBindings].
// ignore_for_file: constant_identifier_names

import '../expression_parser/ast.dart'
    show ArrowFunction, ArrowFunctionIdentifierParameter, AST, BindingPipe;
import 'property_mapping.dart' show ClassPropertyMapping;
import 'r3_ast.dart'
    show
        BoundaryBlock,
        BoundaryErrorBlock,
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
        IfBlockBranch,
        LetDeclaration,
        Node,
        Reference,
        SwitchBlockCaseGroup,
        Template,
        Variable;

/// Node that has a `Scope` associated with it.
///
/// One of: `Template`, `SwitchBlockCaseGroup`, `IfBlockBranch`, `ForLoopBlock`,
/// `ForLoopBlockEmpty`, `DeferredBlock`, `DeferredBlockError`, `DeferredBlockLoading`,
/// `DeferredBlockPlaceholder`, `Content`, `ContentBlock`, `BoundaryBlock`, `BoundaryErrorBlock`,
/// `HostElement` or `ArrowFunction`.
typedef ScopedNode = Object;

/// Whether [node] is a [ScopedNode].
bool isScopedNode(Object? node) =>
    node is Template ||
    node is SwitchBlockCaseGroup ||
    node is IfBlockBranch ||
    node is ForLoopBlock ||
    node is ForLoopBlockEmpty ||
    node is DeferredBlock ||
    node is DeferredBlockError ||
    node is DeferredBlockLoading ||
    node is DeferredBlockPlaceholder ||
    node is Content ||
    node is ContentBlock ||
    node is BoundaryBlock ||
    node is BoundaryErrorBlock ||
    node is HostElement ||
    node is ArrowFunction;

/// Possible values that a reference can be resolved to.
///
/// One of: [DirectiveReferenceTarget], `Element`, `Template` or `Content`.
typedef ReferenceTarget = Object;

/// A reference resolved to a directive on a node (TS: `{directive: DirectiveT; node: ...}`).
class DirectiveReferenceTarget<DirectiveT> {
  DirectiveReferenceTarget(this.directive, this.node);

  final DirectiveT directive;

  /// `Element` or `Template` (TS: `Exclude<DirectiveOwner, HostElement>`).
  final Node node;
}

/// Entity that is local to the template and defined within the template.
///
/// One of: `Reference`, `Variable`, `LetDeclaration` or `ArrowFunctionIdentifierParameter`.
typedef TemplateEntity = Object;

/// Returns the name of a [TemplateEntity] (TS: `entity.name`).
String templateEntityName(TemplateEntity entity) {
  if (entity is Reference) return entity.name;
  if (entity is Variable) return entity.name;
  if (entity is LetDeclaration) return entity.name;
  if (entity is ArrowFunctionIdentifierParameter) return entity.name;
  throw ArgumentError.value(entity, 'entity', 'Not a template entity');
}

/// Nodes that can have directives applied to them.
///
/// One of: `Element`, `Template` or `HostElement`.
typedef DirectiveOwner = Node;

/// Information about a host directive binding that was exposed under conflicting aliases.
class ConflictingHostDirectiveBinding<DirectiveT> {
  ConflictingHostDirectiveBinding({
    required this.directive,
    required this.classPropertyName,
    required this.conflictingAliases,
    required this.kind,
  });

  /// Metadata of the directive that the binding belongs to.
  final DirectiveT directive;

  /// Name of the class member that the binding would write into.
  final String classPropertyName;

  /// Aliases that caused the conflict.
  final Set<String> conflictingAliases;

  /// Type of the binding: `'input'` or `'output'`.
  final String kind;
}

/*
 * t2 is the replacement for the `TemplateDefinitionBuilder`. It handles the operations of
 * analyzing Angular templates, extracting semantic info, and ultimately producing a template
 * definition function which renders the template using Ivy instructions.
 *
 * t2 data is also utilized by the template type-checking facilities to understand a template enough
 * to generate type-checking code for it.
 */

/// The host of a [Target] (TS: `{node: HostElement; directives: DirectiveT[]}`).
class TargetHost<DirectiveT> {
  TargetHost(this.node, this.directives);

  final HostElement node;
  final List<DirectiveT> directives;
}

/// A logical target for analysis, which could contain a template or other types of bindings.
class Target<DirectiveT> {
  Target({this.template, this.host});

  final List<Node>? template;
  final TargetHost<DirectiveT>? host;
}

/// A data structure which captures the animation trigger names that are statically resolvable
/// and whether some names could not be statically evaluated.
class LegacyAnimationTriggerNames {
  LegacyAnimationTriggerNames({
    required this.includesDynamicAnimations,
    required this.staticTriggerNames,
  });

  final bool includesDynamicAnimations;
  final List<String> staticTriggerNames;
}

/// Reference to the directive declaration site (TS: `DirectiveMeta['ref']`).
class DirectiveRef {
  const DirectiveRef(this.key);

  /// Key that uniquely identifies the reference.
  final String key;

  // Normally we have some more fields here depending on where the reference originated from.
}

/// Metadata regarding a directive that's needed to match it against template elements. This is
/// provided by a consumer of the t2 APIs.
abstract class DirectiveMeta {
  /// Name of the directive class (used for debugging).
  String get name;

  /// Reference to the directive declaration site.
  DirectiveRef get ref;

  /// The selector for the directive or `null` if there isn't one.
  String? get selector;

  /// Whether the directive is a component.
  bool get isComponent;

  /// Set of inputs which this directive claims.
  ///
  /// Goes from property names to field names.
  ClassPropertyMapping get inputs;

  /// Set of outputs which this directive claims.
  ///
  /// Goes from property names to field names.
  ClassPropertyMapping get outputs;

  /// Name under which the directive is exported, if any (exportAs in Angular).
  ///
  /// Null otherwise
  List<String>? get exportAs;

  /// Whether the directive is a structural directive (e.g. `<div *ngIf></div>`).
  bool get isStructural;

  /// If the directive is a component, includes the selectors of its `ng-content` elements.
  List<String>? get ngContentSelectors;

  /// Whether the template of the component preserves whitespaces.
  bool get preserveWhitespaces;

  /// The name of legacy animations that the user defines in the component.
  /// Only includes the legacy animation names.
  LegacyAnimationTriggerNames? get animationTriggerNames;

  /// Tracks how the directive was matched.
  MatchSource get matchSource;

  /// Returns a copy of this directive metadata whose [inputs] and [outputs] are replaced.
  ///
  /// Dart-only: TS creates the merged metadata of duplicate host directives with an object
  /// spread (`{...directive, inputs, outputs}`). The returned object must be of the same
  /// directive metadata type as `this`.
  DirectiveMeta withMergedBindings(
    ClassPropertyMapping inputs,
    ClassPropertyMapping outputs,
  );
}

/// Metadata regarding a foreign component that's needed to match it against template elements.
class ForeignComponentMeta {
  ForeignComponentMeta(this.name);

  /// Name of the foreign component (used for matching and debugging).
  final String name;
}

/// Possible ways that a directive can be matched.
enum MatchSource {
  /// The directive was matched by its selector.
  Selector,

  /// The directive was applied as a host directive.
  HostDirective,
}

/// Interface to the binding API, which processes a template and returns an object similar to the
/// `ts.TypeChecker`.
///
/// The returned `BoundTarget` has an API for extracting information about the processed target.
abstract interface class TargetBinder<D extends DirectiveMeta> {
  BoundTarget<D> bind(Target<D> target);
}

/// Result of performing the binding operation against a `Target`.
///
/// The original `Target` is accessible, as well as a suite of methods for extracting binding
/// information regarding the `Target`.
///
/// [DirectiveT] directive metadata type
abstract interface class BoundTarget<DirectiveT extends DirectiveMeta> {
  /// Get the original `Target` that was bound.
  Target<DirectiveT> get target;

  /// For a given template node (either an `Element` or a `Template`), get the set of directives
  /// which matched the node, if any.
  List<DirectiveT>? getDirectivesOfNode(DirectiveOwner node);

  /// For a given template node (usually an `Element`), get the foreign component that matched
  /// the node, if any.
  ForeignComponentMeta? getForeignComponent(Element element);

  /// For a given `Reference`, get the reference's target - either an `Element`, a `Template`, or
  /// a directive on a particular node ([DirectiveReferenceTarget]).
  ReferenceTarget? getReferenceTarget(Reference ref);

  /// For a given binding, get the entity to which the binding is being made.
  ///
  /// This will either be a directive or the node itself.
  ///
  /// [binding] is a `BoundAttribute`, `BoundEvent` or `TextAttribute`. Returns a `DirectiveT`,
  /// an `Element`, a `Template` or `null`.
  Object? getConsumerOfBinding(Node binding);

  /// If the given `AST` expression refers to a `Reference` or `Variable` within the `Target`, then
  /// return that.
  ///
  /// Otherwise, returns `null`.
  ///
  /// This is only defined for `AST` expressions that read or write to a property of an
  /// `ImplicitReceiver`.
  TemplateEntity? getExpressionTarget(AST expr);

  /// Given a particular `Reference` or `Variable`, get the `ScopedNode` which created it.
  ///
  /// All `Variable`s are defined on node, so this will always return a value for a `Variable`
  /// from the `Target`. Returns `null` otherwise.
  ScopedNode? getDefinitionNodeOfSymbol(TemplateEntity symbol);

  /// Get the nesting level of a particular `ScopedNode`.
  ///
  /// This starts at 1 for top-level nodes within the `Target` and increases for nodes
  /// nested at deeper levels.
  int getNestingLevel(ScopedNode node);

  /// Get all `Reference`s and `Variables` visible within the given `ScopedNode` (or at the top
  /// level, if `null` is passed).
  Set<TemplateEntity> getEntitiesInScope(ScopedNode? node);

  /// Get a list of all the directives used by the target,
  /// including directives from `@defer` blocks.
  List<DirectiveT> getUsedDirectives();

  /// Get a list of eagerly used directives from the target.
  /// Note: this list *excludes* directives from `@defer` blocks.
  List<DirectiveT> getEagerlyUsedDirectives();

  /// Get a list of all the pipes used by the target,
  /// including pipes from `@defer` blocks.
  List<String> getUsedPipes();

  /// Get a list of eagerly used pipes from the target.
  /// Note: this list *excludes* pipes from `@defer` blocks.
  List<String> getEagerlyUsedPipes();

  /// Get a list of all `@defer` blocks used by the target.
  List<DeferredBlock> getDeferBlocks();

  /// Gets the element that a specific deferred block trigger is targeting.
  /// [block] Block that the trigger belongs to.
  /// [trigger] Trigger whose target is being looked up.
  Element? getDeferredTriggerTarget(DeferredBlock block, DeferredTrigger trigger);

  /// Whether a given node is located in a `@defer` block.
  bool isDeferred(DirectiveOwner node);

  /// Gets the list of `@defer` blocks enclosing a given element, ordered from outermost to innermost.
  List<DeferredBlock> getDeferBlocksOfNode(DirectiveOwner node);

  /// Gets the list of `@defer` blocks enclosing a given pipe, ordered from outermost to innermost.
  List<DeferredBlock> getDeferBlocksOfPipe(BindingPipe ast);

  /// Returns any cases of conflicting host bindings that were detected during directive matching.
  /// [node] Node for which to look up the conflicting bindings.
  List<ConflictingHostDirectiveBinding<DirectiveT>>?
      getConflictingHostDirectiveBindings(DirectiveOwner node);
}
