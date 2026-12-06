// `@boundary` and `@content` blocks.
//
// `@boundary` is the port of the template pipeline's boundary handling
// (ingest.ts `ingestBoundaryBlock`, phases/boundary_conditions.ts,
// resolve_boundaries.ts, the `$error` aliases of generate_variables.ts and
// reify.ts): a `ngx.BoundaryContainer` whose branch 0 is the main content and
// branch i ≥ 1 the i-th `@error` block, selected in the update pass by
//
//     c.update(c.error == null ? 0 : <when 1> ? 1 : ... : <fallback or -1>)
//
// `@error` views extend `ngx.BoundaryErrorView`, whose context holds the
// `$error` / `$reset` values captured when the view is created.
part of 'view_generator.dart';

extension _BoundaryCodegen on _View {
  void _boundaryBlock(t.BoundaryBlock n, _Parent parent, String inj) {
    final i18nAnchors = _i18nBranchAnchors(parent, [n.i18n, for (final e in n.errorBlocks) e.i18n]);
    final anchor = i18nAnchors?.first ?? _anchor(parent);
    final c = next('_c');
    final factory = next('_bnd');
    fields.add('late final ngx.BoundaryContainer $c;');
    create.line('addContainer($c = ngx.BoundaryContainer(this, $anchor, $factory'
        '${i18nAnchors == null ? '' : ', [${i18nAnchors.join(', ')}]'}));');

    final primary = comp.newView(this, 'Boundary', _ViewKind.embedded);
    primary._inheritInjector(inj);
    _i18nBuild(primary, n.children, parent, n, n.i18n, i18nAnchors?[0]);

    final errorViews = <_View>[];
    // (condition, branch) of the `@error` blocks with `when`, in order, and
    // the branch of the unconditional one (Angular's fallback branch).
    final conditional = <(String, int)>[];
    var fallback = -1;
    for (var i = 0; i < n.errorBlocks.length; i++) {
      final block = n.errorBlocks[i];
      final branch = i + 1;
      final view = comp.newView(this, 'BoundaryError', _ViewKind.boundaryError);
      view._inheritInjector(inj);
      for (final v in block.contextVariables) {
        view.locals[v.name] = _Local(v.value == r'$error' ? r'context.$error' : r'context.$reset');
      }
      final expression = block.expression;
      if (expression == null) {
        if (fallback == -1) fallback = branch;
      } else {
        conditional.add((_boundaryCondition(block, expression, c, inj), branch));
      }
      _i18nBuild(view, block.children, parent, n, block.i18n, i18nAnchors?[branch]);
      errorViews.add(view);
    }

    var errorBranch = '$fallback';
    for (final (condition, branch) in conditional.reversed) {
      errorBranch = '$condition ? $branch : $errorBranch';
    }
    update.line('$c.update($c.error == null ? 0 : ${conditional.isEmpty ? errorBranch : '($errorBranch)'});');

    final b = StringBuffer('ngx.View $factory(int branch, ngx.BoundaryErrorContext? context) {\n'
        '    switch (branch) {\n'
        '      case 0:\n'
        '        return ${primary.className}(this);\n');
    for (var i = 0; i < errorViews.length; i++) {
      b.write('      case ${i + 1}:\n        return ${errorViews[i].className}(this, context!);\n');
    }
    b.write("    }\n    throw StateError('unknown branch \$branch');\n  }");
    extraMembers.add(b.toString());
    queryEntries.add(_QViews('$c.views', [primary, ...errorViews], register: c));
  }

  /// The `when` condition of an `@error` block, evaluated in this view with
  /// the block's `$error` variables reading the caught error (Angular
  /// aliases them to `boundary.error` in the host view) and its `$reset`
  /// variables the boundary's reset.
  String _boundaryCondition(t.BoundaryErrorBlock block, e.AST expression, String c, String inj) {
    final saved = <String, _Local?>{};
    for (final v in block.contextVariables) {
      saved.putIfAbsent(v.name, () => locals[v.name]);
      locals[v.name] = _Local(v.value == r'$error' ? '$c.caughtError' : '$c.reset');
    }
    try {
      return condition(expression, inj);
    } finally {
      saved.forEach((name, previous) {
        if (previous == null) {
          locals.remove(name);
        } else {
          locals[name] = previous;
        }
      });
    }
  }

  /// `@content` blocks are only valid as direct children of foreign
  /// components (ngtsc's `ForeignComponentFeatureAnalyzer`, NG8026).
  ///
  /// TODO(foreign-components): Angular's foreign components
  /// (`@Component.foreignImports`, `foreignImport`, `ɵɵforeignComponent`,
  /// `ɵɵforeignContent` / `ɵɵforeignContentFn` and the NG8025-NG8029
  /// diagnostics) are internal and not exported by the public
  /// `@angular/core` v22; `@content` blocks render through them once ported.
  void _contentBlock(t.ContentBlock n) {
    comp.errorAt(n.sourceSpan, '@content blocks are only valid as direct children of foreign components.',
        code: 'NG8026');
  }
}
