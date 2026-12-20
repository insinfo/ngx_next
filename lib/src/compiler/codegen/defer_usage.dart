// Usage of a component's template dependencies by its `@defer` blocks, for
// code splitting (ngtsc's `resolveComponentDependencies`: the whole template
// and each `@defer` block are bound with the R3TargetBinder) and the
// dependency loading functions of the blocks.
import '../directive_matching.dart';
import '../ngx/compiler.dart';
import '../ngx/metadata.dart';
import '../render3/property_mapping.dart';
import '../render3/r3_ast.dart' as t;
import '../render3/t2_api.dart' as t2;
import '../render3/t2_binder.dart';

/// Binds [nodes] (a component template) against [scope] and returns which
/// scope entries are used outside of `@defer` main blocks and in each
/// block, or null when the template has no `@defer` block.
DeferUsage? analyzeDeferUsage(List<t.Node> nodes, CompilationScope scope) {
  final matcher = SelectorMatcher<List<_ScopeDirective>>();
  for (final entry in scope.directives) {
    final selector = entry.meta.selector;
    if (selector == null || selector.isEmpty) continue;
    final List<CssSelector> selectors;
    try {
      selectors = CssSelector.parse(selector, angularDart: entry.meta.isCompat);
    } on Object {
      // Reported by the view generator.
      continue;
    }
    matcher.addSelectables(selectors, [_ScopeDirective(entry)]);
  }
  final binder = R3TargetBinder<_ScopeDirective>(matcher);
  final bound = binder.bind(t2.Target(template: nodes));
  final blocks = bound.getDeferBlocks();
  if (blocks.isEmpty) return null;

  Set<ScopeEntry<ClassMeta>> used(Iterable<_ScopeDirective> directives, Iterable<String> pipes) => {
        for (final d in directives) d.entry,
        for (final name in pipes)
          if (scope.pipes[name] case final pipe?) pipe,
      };

  return DeferUsage(
    used(bound.getEagerlyUsedDirectives(), bound.getEagerlyUsedPipes()),
    {
      for (final block in blocks)
        block: () {
          // The block's own content: nested `@defer` blocks are excluded
          // (their dependencies are loaded by them).
          final inner = binder.bind(t2.Target(template: block.children));
          return used(inner.getEagerlyUsedDirectives(), inner.getEagerlyUsedPipes());
        }(),
    },
  );
}

/// The dependency loading function of a `@defer` block whose dependencies
/// are declared in the generated libraries imported `deferred as` [prefixes]:
/// each library is loaded, then registers its injectables (`ngxInit`), as
/// Angular's dependency function loads the chunks with dynamic `import()`.
String deferDependencyResolver(List<String> prefixes) =>
    '() => [${prefixes.map((p) => '$p.loadLibrary().then((_) => $p.ngxInit())').join(', ')}]';

/// A directive of a compilation scope, as matched by the binder.
class _ScopeDirective implements t2.DirectiveMeta {
  _ScopeDirective(this.entry)
      : inputs = ClassPropertyMapping.fromMappedObject<InputOrOutput>({
          for (final i in entry.meta.inputs)
            i.classPropertyName: InputOrOutput(
                classPropertyName: i.classPropertyName, bindingPropertyName: i.bindingPropertyName, isSignal: i.isSignal),
        }),
        outputs = ClassPropertyMapping.fromMappedObject<InputOrOutput>({
          for (final o in entry.meta.outputs)
            o.classPropertyName: InputOrOutput(
                classPropertyName: o.classPropertyName,
                bindingPropertyName: o.bindingPropertyName,
                isSignal: o.kind != OutputKind.stream),
        });

  final ScopeEntry<DirectiveMeta> entry;

  @override
  final ClassPropertyMapping inputs;

  @override
  final ClassPropertyMapping outputs;

  @override
  String get name => entry.meta.name;

  @override
  t2.DirectiveRef get ref => t2.DirectiveRef('${entry.meta.library.uri}#${entry.meta.name}');

  @override
  String? get selector => entry.meta.selector;

  @override
  bool get isComponent => entry.meta.isComponent;

  @override
  List<String>? get exportAs => entry.meta.exportAs.isEmpty ? null : entry.meta.exportAs;

  // Only used by template type checking.
  @override
  bool get isStructural => false;

  @override
  List<String>? get ngContentSelectors => null;

  @override
  bool get preserveWhitespaces => false;

  @override
  t2.LegacyAnimationTriggerNames? get animationTriggerNames => null;

  @override
  t2.MatchSource get matchSource => t2.MatchSource.Selector;

  @override
  t2.DirectiveMeta withMergedBindings(ClassPropertyMapping inputs, ClassPropertyMapping outputs) => this;
}
