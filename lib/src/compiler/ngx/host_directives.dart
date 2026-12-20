// Resolution of `hostDirectives:` (directive composition): port of ngtsc's
// `HostDirectivesResolver` (metadata/src/host_directives_resolver.ts),
// `validateHostDirectives` (annotations/common/src/diagnostics.ts) and the
// de-duplication of `R3TargetBinder` (`_dedupeAndMergeDirectives`), which
// matches the runtime's `resolveHostDirectives`.
import '../dart_scanner/dart_scanner.dart';
import 'metadata.dart';
import 'program.dart';

/// A host directive of a directive, with what its hosts expose.
class HostDirectiveUse {
  HostDirectiveUse(this.meta, this.inputs, this.outputs);

  final DirectiveMeta meta;

  /// Public name → exposed name.
  final Map<String, String> inputs;
  final Map<String, String> outputs;
}

/// `Foo` / `p.Foo` as (prefix, name), or null for another expression.
(String?, String)? _reference(ConstExpr e) => switch (e) {
      Identifier(:final prefix, :final name) => (prefix, name),
      PropertyAccess(target: Identifier(name: final prefix), :final name) => (prefix, name),
      _ => null,
    };

/// Resolves the host directives of the directives of a program.
class HostDirectivesResolver {
  HostDirectivesResolver(this.program, this.metaOf);

  final Program program;
  final LibraryMeta Function(LibraryNode library) metaOf;

  /// The directive [config] names, or null when it is not one.
  DirectiveMeta? directiveOf(HostDirectiveConfig config) {
    final ref = _reference(config.directive);
    if (ref == null) return null;
    Declaration? decl;
    try {
      decl = program.resolve(config.unit, ref.$2, prefix: ref.$1);
    } on ProgramError {
      return null;
    }
    if (decl == null) return null;
    for (final d in metaOf(decl.library).directives) {
      if (d.name == decl.name) return d;
    }
    return null;
  }

  /// The host directives of [directive] and theirs, in the order they are
  /// applied (each one after its own host directives); a directive reached
  /// more than once is listed more than once. Entries that are not
  /// directives, components and cycles are skipped ([validate] reports them).
  List<HostDirectiveUse> resolve(DirectiveMeta directive) {
    if (directive.hostDirectives.isEmpty) return const [];
    final out = <HostDirectiveUse>[];
    _resolve(directive, out, [directive]);
    return out;
  }

  void _resolve(DirectiveMeta directive, List<HostDirectiveUse> out, List<DirectiveMeta> path) {
    for (final config in directive.hostDirectives) {
      final meta = directiveOf(config);
      if (meta == null || meta.isComponent || path.any((d) => identical(d.classInfo, meta.classInfo))) continue;
      path.add(meta);
      _resolve(meta, out, path);
      path.removeLast();
      out.add(HostDirectiveUse(meta, config.inputs, config.outputs));
    }
  }

  bool _reaches(DirectiveMeta from, DirectiveMeta target, Set<DartClassInfo> seen) {
    for (final config in from.hostDirectives) {
      final meta = directiveOf(config);
      if (meta == null) continue;
      if (identical(meta.classInfo, target.classInfo)) return true;
      if (seen.add(meta.classInfo) && _reaches(meta, target, seen)) return true;
    }
    return false;
  }

  /// Reports the invalid `hostDirectives:` entries of [directive].
  void validate(DirectiveMeta directive, List<NgxDiagnostic> diagnostics) {
    for (final config in directive.hostDirectives) {
      // Inherited entries are reported in the class declaring them.
      final (unit, expr) = config.listedBy ?? (config.unit, config.expr);
      if (!identical(unit, directive.sourceUnit) ||
          expr.offset < directive.classInfo.offset - _annotationReach(directive) ||
          expr.offset > directive.classInfo.end) {
        continue;
      }
      final at = config.listedBy == null ? config.directive : expr;
      void error(String code, String message) =>
          diagnostics.add(NgxDiagnostic(unit, at.offset, at.end, message, code: code));

      final meta = directiveOf(config);
      if (meta == null) {
        final name = _reference(config.directive)?.$2 ??
            config.unit.source.substring(config.directive.offset, config.directive.end);
        error('NG2013', '$name must be a standalone directive to be used as a host directive');
        continue;
      }
      if (meta.isComponent) error('NG2015', 'Host directive ${meta.name} cannot be a component');
      if (identical(meta.classInfo, directive.classInfo) || _reaches(meta, directive, {})) {
        error('NGX0005', 'Host directive ${meta.name} applies ${directive.name} again (circular host directives)');
      }

      final exposed = <String>{};
      void mappings(String kind, Map<String, String> names, List<(String property, String public)> bindings) {
        names.forEach((public, alias) {
          final matches = [for (final b in bindings) if (b.$2 == public) b];
          if (matches.isEmpty) {
            error('NG2017', 'Directive ${meta.name} does not have an $kind with a public name of $public.');
          } else if (kind == 'input') {
            for (final b in matches) {
              exposed.add(b.$1);
            }
          }
          if (alias != public && bindings.any((b) => b.$2 == alias)) {
            error(
                'NG2018',
                'Cannot alias $kind $public of host directive ${meta.name} to $alias, because it already has a '
                    'different $kind with the same public name.');
          }
        });
      }

      mappings('input', config.inputs, [for (final i in meta.inputs) (i.classPropertyName, i.bindingPropertyName)]);
      mappings('output', config.outputs, [for (final o in meta.outputs) (o.classPropertyName, o.bindingPropertyName)]);
      final missing = [
        for (final i in meta.inputs)
          if (i.required && !exposed.contains(i.classPropertyName)) "'${i.bindingPropertyName}'",
      ];
      if (missing.isNotEmpty) {
        error('NG2019',
            'Required input${missing.length == 1 ? '' : 's'} ${missing.join(', ')} from host directive ${meta.name} must be exposed.');
      }
    }
  }

  /// How far before its declaration the annotations of a class start.
  static int _annotationReach(DirectiveMeta directive) {
    var start = directive.classInfo.offset;
    for (final a in directive.classInfo.annotations) {
      if (a.offset < start) start = a.offset;
    }
    return directive.classInfo.offset - start;
  }
}

/// An input or output exposed by a host directive of a node under several
/// names (NG8024).
class HostDirectiveConflict {
  HostDirectiveConflict(this.directive, this.kind, this.classPropertyName, this.aliases);

  final DirectiveMeta directive;

  /// `input` or `output`.
  final String kind;
  final String classPropertyName;
  final Set<String> aliases;

  String get message => '${kind == 'input' ? 'Input' : 'Output'} declared in ${directive.name}.$classPropertyName '
      'is exposed under the following conflicting names: ${aliases.map((a) => '"$a"').join(', ')}. '
      'An $kind can only be exposed under a single name.';
}

/// De-duplicates the host directives of the directives matching a node:
/// every directive is applied once, where it is first reached, exposing what
/// all its hosts expose; one that also matches the template is not applied as
/// a host directive. [groups] holds, per matched directive, its resolved
/// host directives; the result has the same shape.
List<List<HostDirectiveUse>> dedupeHostDirectives(
  Iterable<DirectiveMeta> matched,
  List<List<HostDirectiveUse>> groups,
  void Function(HostDirectiveConflict conflict) onConflict,
) {
  if (groups.every((g) => g.isEmpty)) return groups;
  final selectorMatches = Set<DartClassInfo>.identity()..addAll(matched.map((d) => d.classInfo));
  final merged = Map<DartClassInfo, HostDirectiveUse>.identity();
  final conflicts = <String, HostDirectiveConflict>{};
  void merge(HostDirectiveUse into, String kind, Map<String, String> target, Map<String, String> names) {
    names.forEach((public, alias) {
      final existing = target.putIfAbsent(public, () => alias);
      if (existing == alias) return;
      final property = kind == 'input'
          ? into.meta.inputByBinding(public)?.classPropertyName
          : into.meta.outputByBinding(public)?.classPropertyName;
      conflicts
          .putIfAbsent('$kind $public ${identityHashCode(into)}',
              () => HostDirectiveConflict(into.meta, kind, property ?? public, {existing}))
          .aliases
          .add(alias);
    });
  }

  final out = [
    for (final group in groups)
      [
        for (final use in group)
          if (!selectorMatches.contains(use.meta.classInfo))
            if (merged[use.meta.classInfo] case final existing?)
              ...() {
                merge(existing, 'input', existing.inputs, use.inputs);
                merge(existing, 'output', existing.outputs, use.outputs);
                return const <HostDirectiveUse>[];
              }()
            else
              merged[use.meta.classInfo] = HostDirectiveUse(use.meta, {...use.inputs}, {...use.outputs}),
      ],
  ];
  conflicts.values.forEach(onConflict);
  return out;
}
