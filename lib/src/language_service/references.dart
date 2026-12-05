// Port of angular/packages/language-service/src/references_and_rename.ts
// and references_and_rename_utils.ts.
//
// Angular resolves references through TypeScript's `findReferences` on the
// type-check blocks and maps TCB locations back to templates. ngx resolves
// them directly:
//  * class members (component fields/methods, directive inputs/outputs):
//    the Dart declaration, usages inside the declaring class body, and every
//    template expression/binding resolving to the member, across all
//    component templates of the project;
//  * template locals (`#ref`, `let-x`, `@for`/`@if` variables, `@let`): the
//    declaration and the reads resolving to it in the same template;
//  * pipes: the `name:` of `@Pipe` and every application of the pipe.
library;

import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'definitions.dart';
import 'project.dart';
import 'symbols.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

/// What a references/rename request is about.
sealed class RefTarget {
  const RefTarget();
}

/// A member of a class, identified by its declaring class and name.
class MemberTarget extends RefTarget {
  MemberTarget(this.member);
  final MemberElement member;
  String get name => member.name;
  bool matches(MemberElement? m) =>
      m != null && m.name == member.name && m.owner.library.uri == member.owner.library.uri && m.owner.name == member.owner.name;
}

/// A template-local entity of one template.
class LocalTarget extends RefTarget {
  LocalTarget(this.analysis, this.entity);
  final ComponentAnalysis analysis;

  /// `t.Reference`, `t.Variable` or `t.LetDeclaration`.
  final t.Node entity;
}

/// A pipe, identified by its class.
class PipeTarget extends RefTarget {
  PipeTarget(this.pipe);
  final PipeMeta pipe;
  bool matches(PipeMeta? p) => p != null && p.library.uri == pipe.library.uri && p.name == pipe.name;
}

/// A location found for a target, with how to edit it on rename.
class RefLocation {
  RefLocation(this.location, {this.analysis, this.templateStart, this.templateEnd, this.text});
  final LsLocation location;

  /// For template locations: the template and the template range.
  final ComponentAnalysis? analysis;
  final int? templateStart;
  final int? templateEnd;

  /// The source text at the location (Angular's `requiredNodeText` check).
  final String? text;
}

// ---------------------------------------------------------------------------
// Targets
// ---------------------------------------------------------------------------

/// The target at template offset [position] of [a], with the template range
/// to rename (Angular's `getTargetDetailsAtTemplatePosition` +
/// `getRenameTextAndSpanAtPosition`).
(RefTarget, int, int)? templateTargetAt(ComponentAnalysis a, int position) {
  final target = getTargetAtPosition(a.nodes, position);
  if (target == null) return null;
  final ctx = target.context;
  final node = ctx.kind == TargetNodeKind.twoWayBindingContext ? ctx.nodes[0] : ctx.node;
  final parent = target.parent;
  final host = parent is t.Element || parent is t.Template ? parent as t.Node : null;
  final types = a.types;

  switch (node) {
    case t.Reference():
    case t.Variable():
      final key = keySpanOf(node)!;
      if (isWithin(position, key)) return (LocalTarget(a, node as t.Node), key.start.offset, key.end.offset);
      return null;
    case t.LetDeclaration():
      if (isWithin(position, node.nameSpan)) {
        return (LocalTarget(a, node), node.nameSpan.start.offset, node.nameSpan.end.offset);
      }
      return null;
    case t.BoundAttribute():
    case t.TextAttribute():
    case t.BoundEvent():
      final key = keySpanOf(node);
      if (key == null || !isWithin(position, key)) return null;
      final symbol = types.symbolOf(node, host: host);
      List<BindingTarget>? targets;
      if (symbol is InputBindingSymbol) targets = symbol.targets;
      if (symbol is OutputBindingSymbol) targets = symbol.targets;
      final member = targets == null || targets.isEmpty ? null : targets.first.member;
      if (member == null) return null;
      return (MemberTarget(member), key.start.offset, key.end.offset);
    case e.BindingPipe():
      final pipe = types.pipeNamed(node.name);
      if (pipe == null) return null;
      return (PipeTarget(pipe.meta), node.nameSpan.start, node.nameSpan.end);
    case e.PropertyRead():
    case e.SafePropertyRead():
      final name = node is e.PropertyRead ? node.nameSpan : (node as e.SafePropertyRead).nameSpan;
      final read = node as e.AST;
      if (node is e.PropertyRead && node.receiver is e.ImplicitReceiver) {
        final entity = a.bound.getExpressionTarget(node);
        if (entity is t.Reference || entity is t.Variable || entity is t.LetDeclaration) {
          return (LocalTarget(a, entity as t.Node), name.start, name.end);
        }
      }
      final member = types.memberOfRead(read);
      if (member == null) return null;
      return (MemberTarget(member), name.start, name.end);
    case e.Binary():
      if (node.operation == '=' && node.left is e.PropertyRead) {
        final left = node.left as e.PropertyRead;
        final member = types.memberOfRead(left);
        if (member == null) return null;
        return (MemberTarget(member), left.nameSpan.start, left.nameSpan.end);
      }
      return null;
    case e.Call():
      final r = node.receiver;
      if (r is e.PropertyRead && isWithin(position, r.nameSpan)) {
        final member = types.memberOfRead(r);
        if (member != null) return (MemberTarget(member), r.nameSpan.start, r.nameSpan.end);
      }
      return null;
  }
  return null;
}

/// The string literal holding the name of [pipe] in its `@Pipe(name)`
/// annotation (`const Pipe(this.name, ...)`, positional).
StringLiteral? pipeNameLiteral(PipeMeta pipe) {
  final ann = pipe.classInfo.annotations.where((a) => a.name == 'Pipe').firstOrNull;
  final args = ann?.arguments;
  if (args == null) return null;
  final arg = args.positional.isNotEmpty ? args.positional.first : args.named['name'];
  return arg is StringLiteral ? arg : null;
}

/// The target at [offset] of a `.dart` file outside templates: a member of
/// an enclosing class, or the name of a `@Pipe`.
(RefTarget, LibraryNode, int, int)? dartTargetAt(LsProject project, String path, int offset) {
  final lib = project.libraryForPath(path);
  if (lib == null) return null;
  final meta = project.metaOf(lib);
  for (final p in meta.pipes) {
    final nameArg = pipeNameLiteral(p);
    if (nameArg != null && offset > nameArg.offset && offset < nameArg.end) {
      final quote = nameArg.isRaw ? 2 : 1;
      return (PipeTarget(p), lib, nameArg.offset + quote, nameArg.end - quote);
    }
  }
  final src = lib.source;
  final ident = identifierAt(src, offset);
  if (ident == null) return null;
  final ts = project.types;
  for (final c in lib.info.classes) {
    if (offset < c.offset || offset > c.end) continue;
    final element = ts.classElement(lib, c);
    final type = InterfaceType(element, [for (final _ in element.typeParameters) dynamicType]);
    final before = _previousNonSpace(src, ident.$1);
    if (before == 0x2E) {
      // `x.name`: only `this.name` / `super.name` resolve to the class.
      final word = _wordBefore(src, _previousNonSpaceIndex(src, ident.$1) - 1);
      if (word != 'this' && word != 'super') return null;
    }
    final member = ts.lookupMember(type, ident.$3) ?? ts.lookupMember(type, ident.$3, setter: true);
    if (member == null) return null;
    return (MemberTarget(member), lib, ident.$1, ident.$2);
  }
  return null;
}

/// The identifier around [offset] in [src]: (start, end, name).
(int, int, String)? identifierAt(String src, int offset) {
  bool isId(int c) =>
      (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F || c == 0x24;
  var s = offset;
  while (s > 0 && isId(src.codeUnitAt(s - 1))) {
    s--;
  }
  var e = offset;
  while (e < src.length && isId(src.codeUnitAt(e))) {
    e++;
  }
  if (s == e) return null;
  final c0 = src.codeUnitAt(s);
  if (c0 >= 0x30 && c0 <= 0x39) return null;
  return (s, e, src.substring(s, e));
}

int _previousNonSpaceIndex(String src, int offset) {
  var i = offset - 1;
  while (i >= 0 && (src.codeUnitAt(i) == 0x20 || src.codeUnitAt(i) == 0x09 || src.codeUnitAt(i) == 0x0A || src.codeUnitAt(i) == 0x0D)) {
    i--;
  }
  return i;
}

int _previousNonSpace(String src, int offset) {
  final i = _previousNonSpaceIndex(src, offset);
  return i < 0 ? -1 : src.codeUnitAt(i);
}

String _wordBefore(String src, int end) {
  final id = identifierAt(src, end < 0 ? 0 : end);
  return id?.$3 ?? '';
}

// ---------------------------------------------------------------------------
// Locations
// ---------------------------------------------------------------------------

/// All analyses of component templates in the project (memoized until the
/// next change).
List<ComponentAnalysis> allTemplates(LsProject project) => project.cached('allTemplates', () {
      final out = <ComponentAnalysis>[];
      final files = <String>{...project.sourceFiles};
      for (final f in files) {
        final text = project.readText(f);
        if (text == null || !mightContainAngularAnnotations(text)) continue;
        for (final c in project.componentsInDartFile(f)) {
          final a = project.analysisOf(c);
          if (a != null) out.add(a);
        }
      }
      return out;
    });

RefLocation _templateLoc(ComponentAnalysis a, int start, int end) =>
    RefLocation(a.location(start, end), analysis: a, templateStart: start, templateEnd: end, text: a.templateText.substring(start, end));

RefLocation _dartLoc(LsProject project, LibraryNode lib, int start, int end) =>
    RefLocation(dartLocation(project, lib, start, end), text: lib.source.substring(start, end));

/// All locations of [target], declarations included.
List<RefLocation> findLocations(LsProject project, RefTarget target) {
  final out = <RefLocation>[];
  switch (target) {
    case LocalTarget(:final analysis, :final entity):
      final decl = switch (entity) {
        t.LetDeclaration(:final nameSpan) => nameSpan,
        _ => keySpanOf(entity)!,
      };
      out.add(_templateLoc(analysis, decl.start.offset, decl.end.offset));
      for (final root in allExpressions(analysis.nodes)) {
        walkExpression(root, (ast) {
          if (ast is e.PropertyRead && ast.receiver is e.ImplicitReceiver) {
            if (identical(analysis.bound.getExpressionTarget(ast), entity)) {
              out.add(_templateLoc(analysis, ast.nameSpan.start, ast.nameSpan.end));
            }
          }
        });
      }
    // TODO(ngx): references used by `@defer` triggers (`on viewport(ref)`)
    // have no source span for the reference name in the R3 AST.
    case MemberTarget(:final member):
      out.addAll(_dartMemberLocations(project, member));
      for (final a in allTemplates(project)) {
        if (!a.templateText.contains(member.name)) continue;
        out.addAll(_templateMemberLocations(a, target));
      }
    case PipeTarget(:final pipe):
      final nameArg = pipeNameLiteral(pipe);
      if (nameArg != null) {
        final quote = nameArg.isRaw ? 2 : 1;
        out.add(_dartLoc(project, project.types.declarationSource(pipe.library, pipe.classInfo), nameArg.offset + quote,
            nameArg.end - quote));
      }
      for (final a in allTemplates(project)) {
        if (!a.templateText.contains(pipe.pipeName)) continue;
        for (final root in allExpressions(a.nodes)) {
          walkExpression(root, (ast) {
            if (ast is e.BindingPipe && target.matches(a.types.pipeNamed(ast.name)?.meta)) {
              out.add(_templateLoc(a, ast.nameSpan.start, ast.nameSpan.end));
            }
          });
        }
      }
  }
  final seen = <LsLocation>{};
  return [for (final l in out) if (seen.add(l.location)) l];
}

List<RefLocation> _templateMemberLocations(ComponentAnalysis a, MemberTarget target) {
  final out = <RefLocation>[];
  final types = a.types;
  for (final root in allExpressions(a.nodes)) {
    walkExpression(root, (ast) {
      if (ast is e.PropertyRead || ast is e.SafePropertyRead) {
        final name = ast is e.PropertyRead ? ast.name : (ast as e.SafePropertyRead).name;
        if (name != target.name) return;
        if (target.matches(types.memberOfRead(ast))) {
          final span = ast is e.PropertyRead ? ast.nameSpan : (ast as e.SafePropertyRead).nameSpan;
          out.add(_templateLoc(a, span.start, span.end));
        }
      }
    });
  }
  walkTemplate(a.nodes, (n) {
    if (n is! t.Element && n is! t.Template) return;
    for (final attr in attributeNodesOf(n)) {
      if (attr is! t.BoundAttribute && attr is! t.TextAttribute && attr is! t.BoundEvent) continue;
      final key = keySpanOf(attr);
      if (key == null) continue;
      final symbol = types.symbolOf(attr, host: n);
      final targets = switch (symbol) {
        InputBindingSymbol(:final targets) => targets,
        OutputBindingSymbol(:final targets) => targets,
        _ => const <BindingTarget>[],
      };
      if (targets.any((b) => target.matches(b.member))) {
        out.add(_templateLoc(a, key.start.offset, key.end.offset));
      }
    }
  });
  return out;
}

/// The declaration of [member] and its usages inside the declaring class.
List<RefLocation> _dartMemberLocations(LsProject project, MemberElement member) {
  final ts = project.types;
  final owner = member.owner;
  final lib = ts.declarationSource(owner.library, owner.info);
  final src = lib.source;
  final out = <RefLocation>[];
  final c = owner.info;
  for (final f in c.fields) {
    if (f.name == member.name) out.add(_dartLoc(project, lib, f.nameOffset, f.nameOffset + f.name.length));
  }
  for (final m in c.methods) {
    if (m.name == member.name) out.add(_dartLoc(project, lib, m.nameOffset, m.nameOffset + m.name.length));
  }
  // Usages in the class body.
  final shadowing = <(int, int)>[];
  for (final ctor in c.constructors) {
    if (ctor.parameters.any((p) => p.name == member.name && !p.isInitializingFormal)) shadowing.add((ctor.offset, ctor.end));
  }
  for (final m in c.methods) {
    if (m.parameters.any((p) => p.name == member.name)) shadowing.add((m.offset, m.end));
  }
  final tokens = tokenize(src.substring(0, c.bodyEnd < src.length ? c.bodyEnd : src.length));
  final declared = {for (final l in out) l.location.range.start};
  final lines = project.lineIndex(lib.path);
  for (var i = 0; i < tokens.length; i++) {
    if (tokens.kinds[i] != TokenKind.identifier) continue;
    final start = tokens.starts[i];
    if (start < c.bodyOffset) continue;
    if (tokens.lexeme(i) != member.name) continue;
    if (declared.contains(lines.positionOf(start))) continue;
    if (i > 0 && tokens.kinds[i - 1] == TokenKind.dot) {
      if (i < 2 || !(tokens.isWord(i - 2, 'this') || tokens.isWord(i - 2, 'super'))) continue;
    } else {
      if (shadowing.any((r) => start >= r.$1 && start <= r.$2)) continue;
      // Named argument labels (`f(name: x)`) are not member references.
      if (i + 1 < tokens.length && tokens.kinds[i + 1] == TokenKind.colon && i > 0 &&
          (tokens.kinds[i - 1] == TokenKind.openParen || tokens.kinds[i - 1] == TokenKind.comma)) {
        continue;
      }
      if (_declaresLocal(tokens, i)) {
        // A local declaration shadows the member for the rest of its block.
        // TODO(ngx): track block scopes of locals; until then usages after a
        // shadowing local in the same method are skipped conservatively.
        final enclosing = [...c.methods.map((m) => (m.offset, m.end)), ...c.constructors.map((k) => (k.offset, k.end))]
            .where((r) => start >= r.$1 && start <= r.$2);
        shadowing.addAll(enclosing);
        continue;
      }
    }
    out.add(_dartLoc(project, lib, start, tokens.ends[i]));
  }
  // TODO(ngx): usages of the member in other Dart libraries (`obj.member`)
  // need receiver type resolution of arbitrary Dart code, which the
  // scanner-based model does not provide.
  return out;
}

bool _declaresLocal(TokenStream tokens, int i) {
  if (i == 0 || i + 1 >= tokens.length) return false;
  final prev = tokens.kinds[i - 1];
  final next = tokens.kinds[i + 1];
  final prevIsType = prev == TokenKind.identifier || prev == TokenKind.gt || prev == TokenKind.question;
  if (!prevIsType) return false;
  if (prev == TokenKind.identifier) {
    final w = tokens.lexeme(i - 1);
    if (const {'return', 'await', 'yield', 'throw', 'else', 'in', 'is', 'as', 'case', 'new', 'const'}.contains(w)) return false;
  }
  return next == TokenKind.eq || next == TokenKind.semicolon || next == TokenKind.comma || tokens.isWord(i + 1, 'in');
}

// ---------------------------------------------------------------------------
// Public entry points
// ---------------------------------------------------------------------------

List<LsLocation> referencesOf(LsProject project, RefTarget target) =>
    [for (final l in findLocations(project, target)) l.location];

/// Rename edits for [target], or null when a location cannot be renamed
/// (escaped template text, aliased bindings, invalid name).
List<LsTextEdit>? renameEdits(LsProject project, RefTarget target, String expectedText, String newName) {
  if (!_isValidName(target, newName)) return null;
  final edits = <LsTextEdit>[];
  for (final l in findLocations(project, target)) {
    // Bindings through an alias keep their alias (Angular's
    // `requiredNodeText` check).
    if (l.text != expectedText) continue;
    final a = l.analysis;
    if (a != null) {
      final edit = a.edit(l.templateStart!, l.templateEnd!, newName);
      if (edit == null) return null;
      edits.add(edit);
    } else {
      edits.add(LsTextEdit(l.location.path, l.location.range, newName));
    }
  }
  return edits;
}

bool _isValidName(RefTarget target, String name) {
  if (target is PipeTarget) return name.isNotEmpty && !name.contains(RegExp('[\'"\\\\\$\\s|]'));
  return RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(name);
}
