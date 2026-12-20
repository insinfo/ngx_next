// Port of angular/packages/language-service/src/codefixes/ and
// src/refactorings/.
//
// Code fixes:
//  * NG8001 / NG8004 missing import (fix_missing_import.ts);
//  * NG8101 invalid banana-in-box (fix_invalid_banana_in_box.ts);
//  * NG8008 missing required inputs (fix_missing_required_inputs.ts);
//  * NG8113 unused standalone imports (fix_unused_standalone_imports.ts);
//  * NGX2339 missing member (fix_missing_member.ts, which delegates to
//    TypeScript's "Declare property/method" fixes).
//
// Refactorings:
//  * convert an `@Input()` field to a signal input
//    (refactorings/convert_to_signal_input), refused when the conversion is
//    not safe.
library;

import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'completions.dart' show potentialDirectives;
import 'diagnostics.dart';
import 'imports.dart';
import 'ls_utils.dart';
import 'project.dart';
import 'references.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

const String quickFixKind = 'quickfix';
const String refactorRewriteKind = 'refactor.rewrite';

/// Code actions for the diagnostics of [path] intersecting [range] whose
/// code is in [codes] (all codes when empty), plus refactorings at [range].
List<LsCodeAction> getCodeActions(LsProject project, String path, LsRange range, List<String> codes) {
  final p = normalizePath(path);
  final out = <LsCodeAction>[];
  final diagnostics = getDiagnostics(project, p);
  for (final d in diagnostics) {
    if (codes.isNotEmpty && !codes.contains(d.code)) continue;
    if (d.range.end.compareTo(range.start) < 0 || d.range.start.compareTo(range.end) > 0) continue;
    out.addAll(_fixesFor(project, p, d));
  }
  if (p.endsWith('.dart')) out.addAll(_refactorings(project, p, range));
  final seen = <String>{};
  return [for (final a in out) if (seen.add(a.title)) a];
}

ComponentAnalysis? _analysisAt(LsProject project, String path, LsPosition pos) {
  final offset = project.lineIndex(path).offsetOf(pos);
  final a = project.templateAt(path, offset);
  return a;
}

List<LsCodeAction> _fixesFor(LsProject project, String path, LsDiagnostic d) {
  switch (d.code) {
    case codeInvalidBananaInBox:
      final a = _analysisAt(project, path, d.range.start);
      final start = a?.templateOffsetAt(d.range.start);
      if (a == null || start == null) return const [];
      return _fixBananaInBox(a, start);
    case codeMissingRequiredInputs:
      final a = _analysisAt(project, path, d.range.start);
      final start = a?.templateOffsetAt(d.range.start);
      if (a == null || start == null) return const [];
      return _fixMissingRequiredInputs(a, start);
    case codeUnknownElement:
    case codeMissingPipe:
      final a = _analysisAt(project, path, d.range.start);
      final start = a?.templateOffsetAt(d.range.start);
      if (a == null || start == null) return const [];
      return _fixMissingImport(a, start, d.code);
    case codeUnusedStandaloneImports:
      return _fixUnusedImports(project, path, d);
    case codeMissingMember:
      final a = _analysisAt(project, path, d.range.start);
      final start = a?.templateOffsetAt(d.range.start);
      if (a == null || start == null) return const [];
      return _fixMissingMember(a, start);
  }
  return const [];
}

// ----- banana in box ------------------------------------------------------------

List<LsCodeAction> _fixBananaInBox(ComponentAnalysis a, int start) {
  final target = getTargetAtPosition(a.nodes, start + 1);
  if (target == null) return const [];
  final node = target.context.node;
  if (target.context.kind != TargetNodeKind.attributeInKeyContext || node is! t.BoundEvent) return const [];
  final name = node.name;
  final s = node.sourceSpan.start.offset;
  final eOff = node.sourceSpan.end.offset;
  final boundSyntax = a.templateText.substring(s, eOff);
  final expected = boundSyntax.replaceFirst('($name)', '[(${name.substring(1, name.length - 1)})]');
  final edit = a.edit(s, eOff, expected);
  if (edit == null) return const [];
  return [LsCodeAction("fix invalid banana-in-box for '$boundSyntax'", quickFixKind, [edit])];
}

// ----- missing required inputs -------------------------------------------------

List<LsCodeAction> _fixMissingRequiredInputs(ComponentAnalysis a, int start) {
  final target = getTargetAtPosition(a.nodes, start);
  if (target == null) return const [];
  final ctx = target.context;
  final node = ctx.kind == TargetNodeKind.twoWayBindingContext ? ctx.nodes[0] : ctx.node;
  if (node is! t.Element && node is! t.Template) return const [];
  final tagName = node is t.Element ? node.name : (node as t.Template).tagName;
  if (tagName == null) return const [];
  final startSpan = node is t.Element ? node.startSourceSpan : (node as t.Template).startSourceSpan;
  var insert = startSpan.start.offset + tagName.length + 1;
  final last = _lastAttribute(node as t.Node);
  if (last != null) insert = last;
  final out = <LsCodeAction>[];
  for (final (_, missing) in missingRequiredInputs(a, node)) {
    for (final input in missing) {
      final text = '[${input.bindingPropertyName}]=""';
      final edit = a.edit(insert, insert, ' $text');
      if (edit == null) continue;
      out.add(LsCodeAction('Create $text attribute for "$tagName"', quickFixKind, [edit]));
    }
  }
  return out;
}

/// End offset of the last attribute of an element/template (Angular's
/// `findLastAttributeInTheElement`).
int? _lastAttribute(t.Node node) {
  int? last;
  for (final attr in attributeNodesOf(node)) {
    final end = attr.sourceSpan.end.offset;
    final start = attr.sourceSpan.start.offset;
    // Attributes generated by the desugaring of `*dir` share spans with the
    // template attribute; any real attribute ends inside the start tag.
    if (start == end) continue;
    if (last == null || end > last) last = end;
  }
  return last;
}

// ----- missing import --------------------------------------------------------------

List<LsCodeAction> _fixMissingImport(ComponentAnalysis a, int start, String code) {
  final out = <LsCodeAction>[];
  if (code == codeUnknownElement) {
    t.Element? element;
    walkTemplate(a.nodes, (n) {
      if (element == null && n is t.Element && n.startSourceSpan.start.offset == start) element = n;
    });
    final target = getTargetAtPosition(a.nodes, start);
    if (element == null && target != null && target.context.kind == TargetNodeKind.elementInTagContext) {
      final n = target.context.node;
      if (n is t.Element) element = n;
    }
    final el = element;
    if (el == null) return const [];
    final candidates = potentialDirectives(a).where((d) => !d.isInScope).toList();
    for (final d in directiveMatchesForElementTag(el, candidates, (d) => d.selector)) {
      out.addAll(_importAction(a, d.meta));
    }
  } else {
    final pipes = <e.BindingPipe>[];
    for (final root in allExpressions(a.nodes)) {
      walkExpression(root, (ast) {
        if (ast is e.BindingPipe && ast.sourceSpan.start <= start && start <= ast.sourceSpan.end) pipes.add(ast);
      });
    }
    if (pipes.isEmpty) return const [];
    // The innermost pipe at the position that is not in scope.
    pipes.sort((x, y) => (x.sourceSpan.end - x.sourceSpan.start).compareTo(y.sourceSpan.end - y.sourceSpan.start));
    final pipe = pipes.firstWhere((p) => a.scope.pipes[p.name] == null, orElse: () => pipes.first);
    final all = a.project.cached(('potentialDeclarations', a.library.path), () => a.project.potentialDeclarations(a.library));
    for (final p in all.pipes) {
      if (p.pipeName == pipe.name) out.addAll(_importAction(a, p));
    }
  }
  return out;
}

List<LsCodeAction> _importAction(ComponentAnalysis a, ClassMeta target) {
  final edits = importEdits(a, target);
  if (edits == null || edits.isEmpty) return const [];
  final plan = planImport(a.project, a.library, target);
  var title = 'Import ${target.name}';
  final uri = plan.dartImportUri;
  if (uri != null) title += " from '$uri' on ${a.meta.name}";
  return [LsCodeAction(title, quickFixKind, edits)];
}

// ----- unused imports --------------------------------------------------------------

List<LsCodeAction> _fixUnusedImports(LsProject project, String path, LsDiagnostic d) {
  final out = <LsCodeAction>[];
  final lines = project.lineIndex(path);
  final offset = lines.offsetOf(d.range.start);
  for (final c in project.componentsInDartFile(path)) {
    final a = project.analysisOf(c);
    if (a == null) continue;
    final list = a.annotation?.arguments?.named['imports'];
    if (list is! ListLiteral) continue;
    final unused = unusedImports(a);
    if (unused.isEmpty) continue;
    final label = importsLabelOffset(a);
    final src = a.library.source;
    if (label != null && offset >= label && offset <= label + 'imports'.length && unused.length == a.scope.imports.length) {
      out.add(LsCodeAction('Remove all unused imports', quickFixKind,
          [LsTextEdit(path, lines.rangeOf(list.offset, list.end), '[]')]));
      continue;
    }
    for (final i in unused) {
      if (offset < i.expr.offset || offset > i.expr.end) continue;
      final remaining = [for (final el in list.elements) if (!identical(el, i.expr)) src.substring(el.offset, el.end)];
      out.add(LsCodeAction('Remove unused import ${i.name}', quickFixKind,
          [LsTextEdit(path, lines.rangeOf(list.offset, list.end), '[${remaining.join(', ')}]')]));
    }
  }
  return out;
}

// ----- missing member ---------------------------------------------------------------

List<LsCodeAction> _fixMissingMember(ComponentAnalysis a, int start) {
  e.PropertyRead? read;
  e.AST? parentOfRead;
  for (final root in allExpressions(a.nodes)) {
    _walkWithParent(root, null, (ast, parent) {
      if (ast is e.PropertyRead && ast.receiver is e.ImplicitReceiver && ast.nameSpan.start == start) {
        read = ast;
        parentOfRead = parent;
      }
    });
    if (read != null) break;
  }
  final r = read;
  if (r == null) return const [];
  final types = a.types;
  final ts = types.ts;
  final cls = a.meta.classInfo;
  final lib = ts.declarationSource(a.meta.library, cls);
  final path = normalizePath(lib.path);
  final lines = a.project.lineIndex(path);
  final src = lib.source;
  // Insert before the closing brace of the class body.
  var close = cls.bodyEnd - 1;
  if (close < 0 || close >= src.length || src.codeUnitAt(close) != 0x7D) {
    close = src.lastIndexOf('}', cls.end);
  }
  if (close < 0) return const [];
  final memberIndent = _memberIndent(src, cls);
  final out = <LsCodeAction>[];
  final parent = parentOfRead;
  final ctx = TypeContext(a.meta.library);
  String typeName(DType t) => t is NeverType || t is VoidType ? 'Object?' : _printableType(t, ctx, ts);
  if (parent is e.Call && identical(parent.receiver, r)) {
    final params = <String>[];
    for (var i = 0; i < parent.args.length; i++) {
      params.add('${typeName(types.typeOf(parent.args[i]))} arg$i');
    }
    final code = '\n${memberIndent}void ${r.name}(${params.join(', ')}) {\n$memberIndent  throw UnimplementedError();\n$memberIndent}\n';
    out.add(LsCodeAction("Declare method '${r.name}'", quickFixKind,
        [LsTextEdit(path, lines.rangeOf(close, close), _beforeClose(src, close, code))]));
  } else {
    var type = 'dynamic';
    if (parent is e.Binary && parent.operation == '=' && identical(parent.left, r)) {
      type = typeName(types.typeOf(parent.right));
    }
    final code = '\n$memberIndent$type ${r.name};\n';
    out.add(LsCodeAction("Declare property '${r.name}'", quickFixKind,
        [LsTextEdit(path, lines.rangeOf(close, close), _beforeClose(src, close, code))]));
  }
  return out;
}

void _walkWithParent(e.AST ast, e.AST? parent, void Function(e.AST ast, e.AST? parent) visit) {
  final node = unwrapSource(ast);
  visit(node, parent);
  final children = <e.AST>[];
  walkExpressionChildren(node, children.add);
  for (final c in children) {
    _walkWithParent(c, node, visit);
  }
}

String _beforeClose(String src, int close, String code) {
  // Avoid a blank line before `}` when the body already ends with one.
  var i = close - 1;
  while (i >= 0 && (src.codeUnitAt(i) == 0x20 || src.codeUnitAt(i) == 0x09)) {
    i--;
  }
  final atLineStart = i < 0 || src.codeUnitAt(i) == 0x0A;
  if (atLineStart) return code.substring(1);
  return code;
}

String _memberIndent(String src, DartClassInfo cls) {
  final members = [...cls.fields.map((f) => f.offset), ...cls.methods.map((m) => m.offset)];
  if (members.isEmpty) return '  ';
  var start = members.first;
  while (start > 0 && src.codeUnitAt(start - 1) != 0x0A) {
    start--;
  }
  var i = start;
  while (i < src.length && (src.codeUnitAt(i) == 0x20 || src.codeUnitAt(i) == 0x09)) {
    i++;
  }
  return src.substring(start, i);
}

/// A type as source text in the component library (falls back to
/// `dynamic` for types not visible there).
String _printableType(DType t, TypeContext ctx, TypeSystem ts) {
  if (t is DynamicType || t is UnknownType || t is TypeParameterType) return 'dynamic';
  if (t is InterfaceType) {
    final visible = ts.resolveName(ctx.library, t.name);
    if (visible == null || visible.classInfo == null || !identical(visible.classInfo, t.element.info)) {
      return 'dynamic';
    }
    final args = t.typeArguments.isEmpty ? '' : '<${t.typeArguments.map((a) => _printableType(a, ctx, ts)).join(', ')}>';
    return '${t.name}$args${t.isNullable ? '?' : ''}';
  }
  if (t is FunctionType) return t.isNullable ? 'Function?' : 'Function';
  return 'dynamic';
}

// ---------------------------------------------------------------------------
// Refactorings
// ---------------------------------------------------------------------------

List<LsCodeAction> _refactorings(LsProject project, String path, LsRange range) {
  final lib = project.libraryForPath(path);
  if (lib == null) return const [];
  final offset = project.lineIndex(path).offsetOf(range.start);
  final out = <LsCodeAction>[];
  for (final d in project.metaOf(lib).directives) {
    final c = d.classInfo;
    if (offset < c.offset || offset > c.end) continue;
    for (final input in d.inputs) {
      if (input.kind != InputKind.field) continue;
      final field = c.fields.where((f) => f.name == input.classPropertyName).firstOrNull;
      if (field == null || offset < field.offset || offset > field.end) continue;
      final action = _convertToSignalInput(project, lib, d, input, field);
      if (action != null) out.add(action);
    }
  }
  return out;
}

/// Converts `@Input() T name = init;` to `final name = input<T>(init);` and
/// rewrites reads (`name` → `name()`) in the class and in the templates of
/// the project; with a `transform:`, to `input.withTransform<T, W>`. Returns
/// null when the conversion is not safe: the field is written, has no initial
/// value and is not required, has a transform whose parameter type is not
/// known, or is read in a way that cannot be rewritten.
LsCodeAction? _convertToSignalInput(
    LsProject project, LibraryNode lib, DirectiveMeta d, InputMeta input, DartField field) {
  final ts = project.types;
  final annotation = field.annotations.where((a) => a.name == 'Input').firstOrNull;
  String? transform;
  String? transformType;
  if (input.transformSource != null) {
    final function = annotation?.arguments?.positional.elementAtOrNull(2);
    transformType = function == null ? null : _parameterType(ts, lib, function);
    if (transformType == null) return null;
    transform = input.transformSource;
  }
  final element = ts.classElement(lib, d.classInfo);
  final type = InterfaceType(element, [for (final _ in element.typeParameters) dynamicType]);
  final member = ts.lookupMember(type, field.name);
  if (member == null || member.field == null) return null;
  final src = ts.declarationSource(lib, d.classInfo).source;
  final declType = field.type ?? (field.initializerExpression == null ? null : ts.fieldType(element, field, TypeContext(lib)).display);
  if (declType == null) return null;
  final init = field.initializerExpression;
  final initSource = init == null ? null : src.substring(init.offset, init.end);
  final isNullable = declType.endsWith('?');
  String call;
  final options = [
    if (transform != null) 'transform: $transform',
    if (input.bindingPropertyName != input.classPropertyName) "alias: '${input.bindingPropertyName}'",
  ];
  final typeArgs = transform == null ? '<$declType>' : '<$declType, $transformType>';
  if (input.required) {
    call = 'input.${transform == null ? 'required' : 'requiredWithTransform'}$typeArgs(${options.join(', ')})';
  } else if (initSource != null || isNullable) {
    call = 'input${transform == null ? '' : '.withTransform'}$typeArgs(${[initSource ?? 'null', ...options].join(', ')})';
  } else {
    return null;
  }

  final target = MemberTarget(member);
  final locations = findLocations(project, target);
  final edits = <LsTextEdit>[];
  final declPath = normalizePath(ts.declarationSource(lib, d.classInfo).path);
  final lines = project.lineIndex(declPath);
  // The declaration: annotations through the end of the field.
  final declStart = annotation?.offset ?? field.offset;
  edits.add(LsTextEdit(declPath, lines.rangeOf(declStart, field.end), 'final ${field.name} = $call;'));
  final declNameStart = lines.positionOf(field.nameOffset);
  for (final l in locations) {
    if (l.location.range.start == declNameStart && l.location.path == declPath) continue;
    final a = l.analysis;
    if (a != null) {
      switch (_templateUsage(a, l.templateStart!)) {
        case _InputUsage.binding:
          // `[name]="..."` keeps working with a signal input.
          continue;
        case _InputUsage.other:
          return null;
        case _InputUsage.read:
          break;
      }
      final edit = a.edit(l.templateEnd!, l.templateEnd!, '()');
      if (edit == null) return null;
      edits.add(edit);
    } else {
      final off = project.lineIndex(l.location.path).offsetOf(l.location.range.end);
      final dsrc = project.readText(l.location.path) ?? '';
      if (_isWrittenAt(dsrc, off)) return null;
      edits.add(l.isInterpolated
          ? LsTextEdit(l.location.path, l.location.range, '{${field.name}()}')
          : LsTextEdit(l.location.path, l.location.range.copyWithStart(l.location.range.end), '()'));
    }
  }
  return LsCodeAction('Convert @Input() ${field.name} to signal input', refactorRewriteKind, edits,
      otherUsages: _SignalReads(project, target));
}

/// The reads of an input converted to a signal: `x.name` → `x.name()`.
class _SignalReads implements LsUsageEdits {
  _SignalReads(this._project, this._target);
  final LsProject _project;
  final MemberTarget _target;

  @override
  LsPossibleUsages? get possible => possibleUsages(_project, _target);

  @override
  List<LsTextEdit>? edits(List<LsLocation> usages) {
    final out = <LsTextEdit>[];
    for (final LsLocation(:path, :range) in usages) {
      final text = _project.readText(path) ?? '';
      final end = _project.lineIndex(path).offsetOf(range.end);
      if (_isWrittenAt(text, end) || _isPrefixWritten(text, end - _target.name.length)) return null;
      out.add(LsTextEdit(path, range.copyWithStart(range.end), '()'));
    }
    return out;
  }

  /// Whether `++` or `--` comes before the `x.y.name` whose name is at
  /// [start].
  static bool _isPrefixWritten(String src, int start) =>
      RegExp(r'(\+\+|--)\s*[\w$.?!\s]*\.\s*$').hasMatch(src.substring(start < 200 ? 0 : start - 200, start));
}

/// The type of the parameter of the [function] named in [lib] (a top-level
/// function or a static method), as source of [lib]; null when it is not
/// known or not written the same there.
String? _parameterType(TypeSystem ts, LibraryNode lib, ConstExpr function) {
  final List<String> names;
  switch (function) {
    case Identifier():
      names = [if (function.prefix != null) function.prefix!, function.name];
    case PropertyAccess(:final String dottedName):
      names = dottedName.split('.');
    default:
      return null;
  }
  var element = ts.resolveName(lib, names.first);
  var next = 1;
  if (element == null && names.length > 1) {
    element = ts.resolveName(lib, names[1], prefix: names.first);
    next = 2;
  }
  if (element == null) return null;
  final List<DartParameter> parameters;
  if (next == names.length) {
    final f = element.function;
    if (f == null || f.typeParameters != null) return null;
    parameters = f.parameters;
  } else {
    final m = element.classInfo?.methods.where((m) => m.isStatic && m.name == names.last).firstOrNull;
    if (next != names.length - 1 || m == null || m.typeParameters != null) return null;
    parameters = m.parameters;
  }
  final parameter = parameters.firstOrNull;
  if (parameter == null || parameter.isNamed) return null;
  final type = parameter.type ?? 'dynamic';
  if (identical(element.library, lib)) return type;
  for (final m in RegExp(r'(?:([A-Za-z_$][\w$]*)\s*\.\s*)?([A-Za-z_$][\w$]*)').allMatches(type)) {
    final name = m[2]!;
    if (m[1] == null && const {'dynamic', 'void', 'Never'}.contains(name)) continue;
    final there = ts.resolveName(element.library, name, prefix: m[1]);
    final here = ts.resolveName(lib, name, prefix: m[1]);
    if (there == null || here == null || there.name != here.name || there.library.uri != here.library.uri) return null;
  }
  return type;
}

enum _InputUsage { read, binding, other }

/// How the input is used at template offset [start]: a plain read (not an
/// assignment target and not already called), a one-way binding key
/// (unchanged by the migration), or anything else (two-way bindings, writes,
/// calls), which refuses the conversion.
_InputUsage _templateUsage(ComponentAnalysis a, int start) {
  var usage = _InputUsage.read;
  var found = false;
  // `[(other)]="name"` writes to the input.
  final written = Set<e.AST>.identity();
  walkTemplate(a.nodes, (n) {
    for (final attr in attributeNodesOf(n)) {
      if (attr is! t.BoundAttribute || attr.type != e.BindingType.TwoWay) continue;
      final value = attr.value;
      written.add(value is e.ASTWithSource ? value.ast : value);
    }
  });
  for (final root in allExpressions(a.nodes)) {
    _walkWithParent(root, null, (ast, parent) {
      final isRead = (ast is e.PropertyRead && ast.nameSpan.start == start) ||
          (ast is e.SafePropertyRead && ast.nameSpan.start == start);
      if (!isRead) return;
      found = true;
      if (written.contains(ast)) usage = _InputUsage.other;
      if (parent is e.Binary && e.Binary.isAssignmentOperation(parent.operation) && identical(parent.left, ast)) {
        usage = _InputUsage.other;
      }
      if (parent is e.Call && identical(parent.receiver, ast)) usage = _InputUsage.other;
      if (parent is e.Unary && parent.operator != '-' && parent.operator != '+') usage = _InputUsage.other;
    });
  }
  if (found) return usage;
  walkTemplate(a.nodes, (n) {
    for (final attr in attributeNodesOf(n)) {
      final k = keySpanOf(attr);
      if (k == null || k.start.offset != start) continue;
      // The event of `[(name)]`, which has the key of its property.
      if (attr is t.BoundEvent && attr.type == e.ParsedEventType.TwoWay) continue;
      found = true;
      // `[(name)]` also does: `nameChange` stays an output of its own.
      usage = attr is t.BoundAttribute || attr is t.TextAttribute ? _InputUsage.binding : _InputUsage.other;
    }
  });
  return found ? usage : _InputUsage.other;
}

bool _isWrittenAt(String src, int end) {
  var i = end;
  while (i < src.length && (src.codeUnitAt(i) == 0x20 || src.codeUnitAt(i) == 0x09)) {
    i++;
  }
  if (i >= src.length) return false;
  final rest = src.substring(i, i + 3 > src.length ? src.length : i + 3);
  if (rest.startsWith('==')) return false;
  if (rest.startsWith('=') || rest.startsWith('++') || rest.startsWith('--')) return true;
  return RegExp(r'^([+\-*/%&|^]|~/|<<|>>|\?\?)=').hasMatch(src.substring(i, i + 4 > src.length ? src.length : i + 4));
}

extension on LsRange {
  LsRange copyWithStart(LsPosition start) => LsRange(start, end);
}
