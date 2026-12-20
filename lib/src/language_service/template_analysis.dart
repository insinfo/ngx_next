// Per-component template analysis: the template text and its mapping to
// the file it lives in, the R3 AST parsed with language-service options, the
// component's template scope (directives and pipes from `imports:`) and the
// t2 binding of the template (directive matching, references, variables).
//
// Corresponds to what Angular's `TemplateTypeChecker` keeps per component
// (`getTemplate`, `getDirectivesInScope`, `getPipesInScope`, the bound
// target) minus the type-check block, which ngx replaces with the
// declaration-model type evaluator (symbols.dart).
library;

import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/directive_matching.dart';
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/parse_util.dart';
import '../compiler/render3/property_mapping.dart';
import '../compiler/render3/r3_ast.dart' as t;
import '../compiler/render3/t2_api.dart' as t2;
import '../compiler/render3/t2_binder.dart';
import 'api.dart';
import 'project.dart';
import 'source_map.dart';
import 'symbols.dart';

/// A directive or component visible to (or importable into) a template.
class ScopeDirective implements t2.DirectiveMeta {
  ScopeDirective(this.meta, {this.importExpr, this.isInScope = true})
      : _declared = meta,
        matchSource = t2.MatchSource.Selector,
        inputs = _inputsOf(meta),
        outputs = _outputsOf(meta);

  /// A host directive of a directive in scope: [meta] has the inputs and
  /// outputs its host exposes, under their exposed names.
  ScopeDirective.host(this._declared, this.meta)
      : importExpr = null,
        isInScope = true,
        matchSource = t2.MatchSource.HostDirective,
        inputs = _inputsOf(meta),
        outputs = _outputsOf(meta);

  static ClassPropertyMapping _inputsOf(DirectiveMeta meta) => ClassPropertyMapping.fromMappedObject<InputOrOutput>({
        for (final i in meta.inputs)
          i.classPropertyName: InputOrOutput(
              classPropertyName: i.classPropertyName, bindingPropertyName: i.bindingPropertyName, isSignal: i.isSignal),
      });

  static ClassPropertyMapping _outputsOf(DirectiveMeta meta) => ClassPropertyMapping.fromMappedObject<InputOrOutput>({
        for (final o in meta.outputs)
          o.classPropertyName: InputOrOutput(
              classPropertyName: o.classPropertyName,
              bindingPropertyName: o.bindingPropertyName,
              isSignal: o.kind != OutputKind.stream),
      });

  /// The ngx metadata of the class.
  final DirectiveMeta meta;

  /// [meta] with all its inputs and outputs, under their public names.
  final DirectiveMeta _declared;

  /// The `imports:` entry that brought it into scope (null for the
  /// component itself or out-of-scope directives).
  final ConstExpr? importExpr;

  /// False for directives that are only importable (completion with an
  /// auto-import edit).
  final bool isInScope;

  @override
  final ClassPropertyMapping inputs;
  @override
  final ClassPropertyMapping outputs;

  @override
  String get name => meta.name;

  @override
  t2.DirectiveRef get ref => t2.DirectiveRef('${meta.library.uri}#${meta.name}');

  @override
  String? get selector => meta.selector;

  @override
  bool get isComponent => meta.isComponent;

  @override
  List<String>? get exportAs => meta.exportAs.isEmpty ? null : meta.exportAs;

  /// A directive is structural when it injects `TemplateRef` (Angular's
  /// `isStructural`): through a constructor parameter or `inject()`.
  @override
  bool get isStructural => isStructuralDirective(meta);

  @override
  List<String>? get ngContentSelectors => null;

  @override
  bool get preserveWhitespaces => false;

  @override
  t2.LegacyAnimationTriggerNames? get animationTriggerNames => switch (meta) {
        ComponentMeta(:final animationsSource, :final animatedSuperclass, :final animationTriggers, :final hasDynamicAnimations)
            when animationsSource != null || animatedSuperclass != null =>
          t2.LegacyAnimationTriggerNames(
              includesDynamicAnimations: hasDynamicAnimations, staticTriggerNames: animationTriggers),
        _ => null,
      };

  @override
  final t2.MatchSource matchSource;

  @override
  t2.DirectiveMeta withMergedBindings(ClassPropertyMapping inputs, ClassPropertyMapping outputs) {
    final exposedInputs = {for (final i in inputs) i.classPropertyName: i.bindingPropertyName};
    final exposedOutputs = {for (final o in outputs) o.classPropertyName: o.bindingPropertyName};
    return ScopeDirective.host(
        _declared,
        _declared.exposing({
          for (final i in _declared.inputs)
            if (exposedInputs[i.classPropertyName] case final name?) i.bindingPropertyName: name,
        }, {
          for (final o in _declared.outputs)
            if (exposedOutputs[o.classPropertyName] case final name?) o.bindingPropertyName: name,
        }));
  }

  @override
  String toString() => 'ScopeDirective(${meta.name})';
}

bool isStructuralDirective(DirectiveMeta meta) {
  final deps = meta.deps;
  if (deps != null && deps.any((d) => d.token.startsWith('TemplateRef'))) return true;
  for (final f in meta.classInfo.fields) {
    if (f.initializerCallee == 'inject' && (f.initializer?.contains('TemplateRef') ?? false)) return true;
  }
  return false;
}

/// A pipe visible to (or importable into) a template.
class ScopePipe {
  ScopePipe(this.meta, {this.importExpr, this.isInScope = true});
  final PipeMeta meta;
  final ConstExpr? importExpr;
  final bool isInScope;
  String get name => meta.pipeName;
}

/// One entry of the component's `imports:` list and what it contributed.
class ScopeImport {
  ScopeImport(this.expr, this.name, this.prefix, this.declaration);
  final ConstExpr expr;
  final String? name;
  final String? prefix;
  final Declaration? declaration;
  final List<ScopeDirective> directives = [];
  final List<ScopePipe> pipes = [];
}

/// The template scope of a component.
class ComponentScope {
  final List<ScopeDirective> directives = [];
  final Map<String, ScopePipe> pipes = {};
  final List<ScopeImport> imports = [];
}

/// `Foo` / `p.Foo` of an `imports:` entry.
(String?, String)? identifierOfExpr(ConstExpr e) {
  if (e is Identifier) return (e.prefix, e.name);
  if (e is PropertyAccess) {
    final parts = e.dottedName?.split('.');
    if (parts != null && parts.length == 2) return (parts[0], parts[1]);
  }
  return null;
}

/// Resolves the standalone scope of [meta] (mirrors the compiler's
/// `_resolveScope`, recording which import contributed each entry).
ComponentScope resolveComponentScope(LsProject project, ComponentMeta meta) {
  final scope = ComponentScope();
  final program = project.program;
  scope.directives.add(ScopeDirective(meta));

  void addDecl(Declaration decl, ScopeImport entry, Set<Object> visiting) {
    final declMeta = project.metaOf(decl.library);
    var found = false;
    for (final d in declMeta.directives) {
      if (d.name == decl.name) {
        final sd = ScopeDirective(d, importExpr: entry.expr);
        scope.directives.add(sd);
        entry.directives.add(sd);
        found = true;
      }
    }
    for (final p in declMeta.pipes) {
      if (p.name == decl.name) {
        final sp = ScopePipe(p, importExpr: entry.expr);
        scope.pipes[p.pipeName] = sp;
        entry.pipes.add(sp);
        found = true;
      }
    }
    if (!found && decl.kind == DeclarationKind.variable && visiting.add(decl)) {
      for (final v in decl.library.info.variables) {
        final init = v.initializerExpression;
        if (v.name != decl.name || init is! ListLiteral) continue;
        for (final el in init.elements) {
          final ref = identifierOfExpr(el);
          if (ref == null) continue;
          Declaration? inner;
          try {
            inner = program.resolve(decl.library, ref.$2, prefix: ref.$1);
          } on ProgramError {
            inner = null;
          }
          if (inner != null) addDecl(inner, entry, visiting);
        }
      }
    }
  }

  for (final e in meta.imports) {
    final ref = identifierOfExpr(e);
    Declaration? decl;
    if (ref != null) {
      try {
        decl = program.resolve(meta.library, ref.$2, prefix: ref.$1);
      } on ProgramError {
        decl = null;
      }
    }
    final entry = ScopeImport(e, ref?.$2, ref?.$1, decl);
    scope.imports.add(entry);
    if (decl != null) addDecl(decl, entry, {});
  }
  return scope;
}

/// Analysis of one component's template.
class ComponentAnalysis {
  ComponentAnalysis._({
    required this.project,
    required this.meta,
    required this.templatePath,
    required this.templateText,
    required this.map,
    required this.isInline,
    required this.nodes,
    required this.parseErrors,
    this.literal,
    this.templateLiteral,
    this.templateUrlLiteral,
    this.annotation,
  });

  /// Builds the analysis of [meta]'s template (null when it has none or the
  /// templateUrl file cannot be read).
  static ComponentAnalysis? create(LsProject project, ComponentMeta meta) {
    final annotation = componentAnnotation(meta);
    final templateArg = annotation?.arguments?.named['template'];
    final urlArg = annotation?.arguments?.named['templateUrl'];
    final src = meta.library.source;
    if (meta.template != null && templateArg is StringLiteral) {
      final decoded = decodeDartStringLiteral(src, templateArg.offset, templateArg.end);
      // The scanner's value is authoritative for what the compiler sees.
      final text = decoded.value == meta.template ? decoded.value : meta.template!;
      final map = decoded.value == meta.template ? decoded.map : TemplateSourceMap.identity(text.length);
      final parsed = project.parse(text, meta.library.path);
      return ComponentAnalysis._(
        project: project,
        meta: meta,
        templatePath: normalizePath(meta.library.path),
        templateText: text,
        map: map,
        isInline: true,
        nodes: parsed.nodes,
        parseErrors: parsed.errors ?? const [],
        literal: decoded,
        templateLiteral: templateArg,
        annotation: annotation,
      );
    }
    final url = meta.templateUrl;
    if (url == null) return null;
    final path = project.resourcePath(meta, url);
    if (path == null) return null;
    final text = project.readText(path);
    if (text == null) return null;
    final parsed = project.parse(text, path);
    return ComponentAnalysis._(
      project: project,
      meta: meta,
      templatePath: path,
      templateText: text,
      map: TemplateSourceMap.identity(text.length),
      isInline: false,
      nodes: parsed.nodes,
      parseErrors: parsed.errors ?? const [],
      templateUrlLiteral: urlArg is StringLiteral ? urlArg : null,
      annotation: annotation,
    );
  }

  final LsProject project;
  final ComponentMeta meta;

  /// The file containing the template text (`.dart` or `.html`).
  final String templatePath;

  /// The template as the compiler sees it (decoded for inline templates).
  final String templateText;
  final TemplateSourceMap map;
  final bool isInline;
  final List<t.Node> nodes;
  final List<ParseError> parseErrors;
  final DecodedLiteral? literal;
  final StringLiteral? templateLiteral;
  final StringLiteral? templateUrlLiteral;
  final DartAnnotation? annotation;

  LibraryNode get library => meta.library;

  late final ComponentScope scope = resolveComponentScope(project, meta);

  late final SelectorMatcher<List<ScopeDirective>> matcher = () {
    final m = SelectorMatcher<List<ScopeDirective>>();
    for (final d in scope.directives) {
      final sel = d.selector;
      if (sel == null || sel.isEmpty) continue;
      try {
        m.addSelectables(CssSelector.parse(sel, angularDart: d.meta.isCompat), [
          for (final h in project.compiler.hostDirectives.resolve(d.meta))
            ScopeDirective.host(h.meta, h.meta.exposing(h.inputs, h.outputs)),
          d,
        ]);
      } on Object {
        // Invalid selectors are reported by the compiler (NG2009).
      }
    }
    return m;
  }();

  late final t2.BoundTarget<ScopeDirective> bound =
      R3TargetBinder<ScopeDirective>(matcher).bind(t2.Target<ScopeDirective>(template: nodes));

  /// The expression type evaluator / symbol resolver of this template.
  late final TemplateTypes types = TemplateTypes(this);

  /// Directives matched on an element or template node.
  List<ScopeDirective> directivesOf(t.Node node) => bound.getDirectivesOfNode(node) ?? const [];

  // ----- coordinates --------------------------------------------------------

  LineIndex get lines => project.lineIndex(templatePath);

  /// Template offset of a position in [templatePath], or null when outside
  /// the template.
  int? templateOffsetAt(LsPosition pos) {
    final f = lines.offsetOf(pos);
    return map.toTemplate(f);
  }

  /// LSP range in [templatePath] of the template range [start, end).
  LsRange range(int start, int end) {
    final s = map.toFile(start);
    final e = end <= start ? s : map.toFileEnd(end);
    return lines.rangeOf(s, e);
  }

  LsRange spanRange(ParseSourceSpan span) => range(span.start.offset, span.end.offset);

  LsLocation location(int start, int end) => LsLocation(templatePath, range(start, end));

  /// Whether a text edit of template range [start, end) can be applied to
  /// the file verbatim (no escapes inside).
  bool canEdit(int start, int end) => map.isVerbatim(start, end);

  /// Escapes [text] for insertion into the template's literal.
  String escapeForTemplate(String text) {
    final lit = literal;
    if (lit == null) return text;
    return escapeForDartLiteral(text, quote: lit.quote, isRaw: lit.isRaw);
  }

  /// Text edit replacing template range [start, end) with [text], or null
  /// when the range cannot be edited verbatim.
  LsTextEdit? edit(int start, int end, String text) {
    if (!canEdit(start, end)) return null;
    final lit = literal;
    if (lit != null && lit.isRaw && !canInsertVerbatim(text, quote: lit.quote)) return null;
    return LsTextEdit(templatePath, range(start, end), escapeForTemplate(text));
  }
}

/// The `@Component(...)` annotation of [meta]'s class.
DartAnnotation? componentAnnotation(DirectiveMeta meta) {
  final want = meta.isComponent ? 'Component' : 'Directive';
  for (final a in meta.classInfo.annotations) {
    if (a.name == want && a.arguments != null) return a;
  }
  return null;
}
