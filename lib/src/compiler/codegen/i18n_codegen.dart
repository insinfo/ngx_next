// i18n code generation: i18n blocks (`i18n` on elements, `<ng-container>` and `<ng-template>`),
// translatable attributes (`i18n-*`), ICU expressions, and the placeholders of elements,
// templates, projections, interpolations and control flow blocks inside messages.
//
// Port of the i18n phases of Angular's template pipeline
// (angular/packages/compiler/src/template/pipeline/src/phases): `wrap_icus`,
// `create_i18n_contexts`, `propagate_i18n_blocks`, `i18n_text_extraction`,
// `resolve_i18n_element_placeholders`, `resolve_i18n_expression_placeholders`,
// `extract_i18n_messages`, `i18n_const_collection` and the i18n parts of `ingest.ts`.
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Angular compiles an i18n block into `ɵɵi18nStart` / `ɵɵi18nEnd` around the instructions of its
// content, and every message into a const whose value is the `$localize`d message with runtime
// markers as placeholder values (`�#2�` element 2, `�*3:1�` sub-template 1 at slot 3, `�0�`
// expression 0, ...). ngx generates the same message constants (static fields of the component's
// view class) and, per view, an `ngx.I18nBlock` (lib/src/core/i18n/i18n.dart): the nodes the
// template creates inside the block are registered with their placeholder index instead of being
// attached, and `end(target)` attaches them in translation order. Placeholder indexes are
// numbered per view block (Angular uses the node's slot in the view, also unique per view), so
// the markers have exactly Angular's shape and semantics.
//
// Translation modes (see lib/src/compiler/i18n/i18n.dart):
//  * runtime: the message field is `$localize(parts, markers)`, post-processed like Angular's
//    `ɵɵi18nPostprocess`, translated by `loadTranslations()`;
//  * inline: with translations given to the build (`ngx build --translation fr=...`), each message
//    field also holds the message translated at build time for each locale, selected by the
//    `ngx.locale` environment constant (`-Dngx.locale=fr`), so that compilers fold the selection
//    and drop the other locales.

part of 'view_generator.dart';

/// TS: `ESCAPE` of the i18n phases.
const String _i18nEscape = '\uFFFD';

/// Per component i18n state: the messages of the template, emitted as static fields of the
/// component view.
class _I18nState {
  final List<_I18nMsg> messages = [];
}

enum _I18nMsgKind {
  /// An i18n block message (`ngx.I18nMessage`).
  block,

  /// An ICU sub-message, a `String` substituted into its root message.
  icu,

  /// A static translatable attribute (`String`).
  staticAttribute,

  /// A translatable attribute with interpolations (`ngx.I18nMessage`).
  boundAttribute,
}

/// A message of the template and its placeholder values (TS: `I18nContextOp` + `I18nMessageOp`).
class _I18nMsg {
  _I18nMsg(this.message, this.name, this.ref, this.kind);

  final i18n.Message message;

  /// Name of the static field holding the message.
  final String name;

  /// Code reaching the field from any view of the component.
  final String ref;
  final _I18nMsgKind kind;

  /// Param values by formatted placeholder name (TS: `I18nContextOp.params`).
  final Map<String, List<String>> params = {};

  /// Values of the placeholders inside ICUs (`VAR_PLURAL`, `INTERPOLATION`, `START_BOLD_TEXT`, ...)
  /// by formatted placeholder name (TS: `postprocessingParams`).
  final Map<String, String> postprocessing = {};

  /// ICU sub-messages by formatted placeholder name.
  final Map<String, List<_I18nMsg>> subMessages = {};

  int _subTemplates = 0;

  /// Allocates the index of a sub-template of this (root) message (TS: `propagateI18nBlocks`).
  int nextSubTemplate() => ++_subTemplates;

  void param(String placeholder, String value) =>
      (params[formatI18nPlaceholderName(placeholder, false)] ??= <String>[]).add(value);

  void postprocessingParam(String placeholder, String value) =>
      postprocessing[formatI18nPlaceholderName(placeholder, false)] = value;
}

/// The part of a root message rendered by one view (TS: `I18nStartOp`).
class _I18nBlock {
  _I18nBlock(this.view, this.msg, this.field, this.sub);

  final _View view;

  /// The root message.
  final _I18nMsg msg;

  /// The `ngx.I18nBlock` field of the view.
  final String field;

  /// Sub-template index (0 for the root block).
  final int sub;

  int _placeholders = 0;
  int _expressions = 0;

  /// The placeholder of the structural directive template wrapping the view of this block, until
  /// the node carrying the directive records it (TS: `pendingStructuralDirective`).
  int? pendingStructural;

  /// Statements run after `end()` (rendering of components whose content is in the block).
  final List<String> postEnd = [];

  /// Placeholder indexes registered for each template node (used to route projected content).
  final Map<t.Node, List<int>> nodeIndexes = Map.identity();

  /// The sub-template context of the markers (TS: `CONTEXT_MARKER`).
  String get ctx => sub == 0 ? '' : ':$sub';

  int nextPlaceholder(t.Node node) {
    final i = _placeholders++;
    (nodeIndexes[node] ??= <int>[]).add(i);
    return i;
  }

  int nextExpression() => _expressions++;

  int? takePendingStructural() {
    final p = pendingStructural;
    pendingStructural = null;
    return p;
  }

  String element(int index) => '$_i18nEscape#$index$ctx$_i18nEscape';
  String closeElement(int index) => '$_i18nEscape/#$index$ctx$_i18nEscape';
  String template(int index) => '$_i18nEscape*$index$ctx$_i18nEscape';
  String closeTemplate(int index) => '$_i18nEscape/*$index$ctx$_i18nEscape';
  String expression(int index) => '$_i18nEscape$index$ctx$_i18nEscape';
}

/// Parent of the nodes of an i18n block: nodes are placed by the message.
class _I18nParent extends _Parent {
  _I18nParent(this.block, this.placeholder);

  final _I18nBlock block;

  /// Placeholder index of the enclosing element (`-1`: the root of the block).
  final int placeholder;

  /// A node without placeholder (e.g. a `@defer` anchor): appended after the translated content.
  @override
  String append(String node) => '${block.field}.append($placeholder, $node);';

  @override
  String project(String cv, int slot) => '${block.field}.appendAll($placeholder, $cv.projectedNodes($slot))';
}

/// An element, `<ng-container>` or `<ng-content>` placeholder being generated.
class _I18nTag {
  _I18nTag(this.block, this.index, this.closeName, this.structural);

  final _I18nBlock block;
  final int index;
  final String closeName;
  final int? structural;

  _I18nParent get childParent => _I18nParent(block, index);
}

/// A template or control flow block placeholder being generated.
class _I18nTemplate {
  _I18nTemplate(this.block, this.index, this.sub, this.closeName, this.structural, {required this.isStructural});

  final _I18nBlock block;
  final int index;

  /// Sub-template index of the template's view.
  final int sub;
  final String closeName;

  /// Placeholder of the structural directive wrapping the template.
  final int? structural;

  /// A structural directive template (`<div *ngIf>`): its placeholder is recorded with the node
  /// inside it.
  final bool isStructural;
}

/// The `ngx.I18nTarget` receiving the root nodes of an i18n block placed in [parent].
String _i18nTargetOf(_Parent parent) => switch (parent) {
      _HostParent() => 'ngx.I18nTarget.element(host)',
      _ElementParent(:final element) => 'ngx.I18nTarget.element($element)',
      _RootParent() => 'ngx.I18nTarget.list(i18nRoot)',
      _SlotParent(:final slot) => 'ngx.I18nTarget.list($slot.add)',
      _ => 'ngx.I18nTarget.list((_) {})',
    };

/// A Dart string literal of a message string, with the i18n markers escaped.
String _i18nLiteral(String s) => dartString(s).replaceAll(_i18nEscape, r'\uFFFD').replaceAll('\uE500', r'\uE500');

extension _I18nComponent on _Component {
  _I18nMsg _i18nNewMessage(i18n.Message message, _I18nMsgKind kind) {
    final name = '_i18n${i18nState.messages.length}';
    final msg = _I18nMsg(message, name, '${rootView.className}.$name', kind);
    i18nState.messages.add(msg);
    return msg;
  }

  /// Emits the message fields into the component view (TS: `collectI18nConsts`).
  void _i18nEmit() {
    final messages = i18nState.messages;
    if (messages.isEmpty) return;
    for (final m in messages) {
      final code = _i18nMessageCode(m);
      switch (m.kind) {
        case _I18nMsgKind.block:
        case _I18nMsgKind.boundAttribute:
          rootView.extraMembers.add('static final ngx.I18nMessage ${m.name} = ngx.I18nMessage($code);');
        case _I18nMsgKind.icu:
        case _I18nMsgKind.staticAttribute:
          rootView.extraMembers.add('static final String ${m.name} = $code;');
      }
    }
  }

  /// The value of [m]: the translation inlined for each build locale, else `$localize`.
  String _i18nMessageCode(_I18nMsg m) {
    final runtime = _i18nLocalizeCode(m);
    final translators = gen.translators;
    if (translators.isEmpty) return runtime;
    final b = StringBuffer();
    for (final tr in translators) {
      final locale = tr.locale;
      if (locale == null || locale.isEmpty) continue;
      b.write('ngx.i18nLocale == ${dartString(locale)} ? ${_i18nLiteral(_i18nTranslate(m, tr))} : ');
    }
    b.write(runtime);
    return b.toString();
  }

  /// `$localize(parts, values)` with the post-processing of [m] (TS: `getTranslationDeclStmts` +
  /// `ɵɵi18nPostprocess`).
  String _i18nLocalizeCode(_I18nMsg m) {
    final localized = LocalizedMessage.fromMessage(m.message);
    final parts = localized.toTemplateStringsArray();
    final pp = <String, String>{};
    var needsPostprocessing = false;
    final values = <String>[];
    for (final ph in localized.placeHolderNames) {
      final name = ph.text;
      final subs = m.subMessages[name];
      final params = m.params[name];
      if (subs != null) {
        if (subs.length == 1) {
          values.add(subs.first.ref);
        } else {
          values.add(_i18nLiteral('${_i18nEscape}I18N_EXP_$name$_i18nEscape'));
          pp[name] = '<String>[${subs.map((s) => s.ref).join(', ')}]';
        }
      } else if (params != null) {
        if (params.length > 1) needsPostprocessing = true;
        values.add(_i18nLiteral(params.length == 1 ? params.first : '[${params.join('|')}]'));
      } else {
        // A placeholder without value (e.g. in `<ng-content>` fallback content, an error reported
        // by `_i18nContent`); Angular substitutes `undefined`.
        values.add('null');
      }
    }
    m.postprocessing.forEach((k, v) => pp[k] = _i18nLiteral(v));
    final cooked = parts.cooked.map(_i18nLiteral).join(', ');
    final raw = parts.raw.map(_i18nLiteral).join(', ');
    var code = 'ngx.\$localize(const ngx.TemplateStringsArray(<String>[$cooked], <String>[$raw])'
        '${values.isEmpty ? '' : ', <Object?>[${values.join(', ')}]'})';
    if (needsPostprocessing || pp.isNotEmpty) {
      final keys = pp.keys.toList()..sort();
      final map = pp.isEmpty ? '' : ', <String, Object>{${keys.map((k) => '${dartString(k)}: ${pp[k]}').join(', ')}}';
      code = 'ngx.i18nPostprocess($code$map)';
    }
    return code;
  }

  /// [m] translated with [tr] and post-processed at build time (Angular's `localize-translate`
  /// applied to the compiled `$localize` call).
  String _i18nTranslate(_I18nMsg m, CompileTimeTranslator tr) {
    final pp = <String, Object>{};
    var needsPostprocessing = false;
    final translated = tr.translateMessage<String>(m.message, (ph) {
      final name = ph.text;
      final subs = m.subMessages[name];
      if (subs != null) {
        if (subs.length == 1) return _i18nTranslate(subs.first, tr);
        pp[name] = <String>[for (final s in subs) _i18nTranslate(s, tr)];
        return '${_i18nEscape}I18N_EXP_$name$_i18nEscape';
      }
      final params = m.params[name];
      if (params == null) return 'null';
      if (params.length > 1) needsPostprocessing = true;
      return params.length == 1 ? params.first : '[${params.join('|')}]';
    });
    final b = StringBuffer(translated.messageParts[0]);
    for (var i = 1; i < translated.messageParts.length; i++) {
      b
        ..write(i - 1 < translated.substitutions.length ? translated.substitutions[i - 1] : 'undefined')
        ..write(translated.messageParts[i]);
    }
    pp.addAll(m.postprocessing);
    final text = b.toString();
    return needsPostprocessing || pp.isNotEmpty ? i18nPostprocess(text, pp) : text;
  }
}

extension _I18nView on _View {
  // ----- blocks ---------------------------------------------------------------

  /// Starts a block of [msg] rendering sub-template [sub] in this view (TS: `ɵɵi18nStart`).
  _I18nBlock _i18nStartBlock(_I18nMsg msg, int sub) {
    final field = next('_ib');
    fields.add('late final ngx.I18nBlock $field;');
    create.line('$field = ngx.I18nBlock(this, ${msg.ref}, $sub);');
    return _I18nBlock(this, msg, field, sub);
  }

  /// Ends [block]: attaches its nodes to [target] (TS: `ɵɵi18nEnd`) and applies its expressions in
  /// the update pass (TS: `ɵɵi18nApply`).
  void _i18nEndBlock(_I18nBlock block, String target) {
    final v = block.view;
    v.create.line('${block.field}.end($target);');
    for (final l in block.postEnd) {
      v.create.line(l);
    }
    if (block._expressions > 0) v.update.line('${block.field}.apply();');
  }

  /// Starts the root block of the i18n element [message] (`<div i18n>`), or returns null.
  _I18nBlock? _i18nStartRoot(i18n.I18nMeta? message) {
    if (message is! i18n.Message) return null;
    return _i18nStartBlock(comp._i18nNewMessage(message, _I18nMsgKind.block), 0);
  }

  /// Builds the nodes of this (template) view as the root block of [message]
  /// (`<ng-template i18n>`).
  void _i18nBuildRoot(List<t.Node> nodes, i18n.Message message) {
    final block = _i18nStartBlock(comp._i18nNewMessage(message, _I18nMsgKind.block), 0);
    build(nodes, _I18nParent(block, -1));
    _i18nEndBlock(block, 'ngx.I18nTarget.list(i18nRoot)');
  }

  /// Builds the nodes of this view as sub-template [sub] of [msg] (TS: `wrapTemplateWithI18n`).
  void _i18nBuildSub(List<t.Node> nodes, _I18nMsg msg, int sub, {int? structural}) {
    final block = _i18nStartBlock(msg, sub)..pendingStructural = structural;
    build(nodes, _I18nParent(block, -1));
    _i18nEndBlock(block, 'ngx.I18nTarget.list(i18nRoot)');
  }

  // ----- placeholders -----------------------------------------------------------

  /// Opens the element placeholder of [node] (an element, `<ng-container>` or `<ng-content>`) in
  /// the i18n block of [parent] (TS: `recordElementStart`); null outside i18n blocks.
  _I18nTag? _i18nOpenTag(_Parent parent, t.Node node, i18n.I18nMeta? meta) {
    if (parent is! _I18nParent || meta is! i18n.TagPlaceholder) return null;
    final block = parent.block;
    final index = block.nextPlaceholder(node);
    final structural = block.takePendingStructural();
    final selfClosing = meta.closeName.isEmpty;
    var element = block.element(index);
    // Self-closing tags use a special form that concatenates the start and close tag values.
    if (selfClosing) element += block.closeElement(index);
    if (structural == null) {
      block.msg.param(meta.startName, element);
    } else {
      // Element tags with a structural directive concatenate the template and element values.
      var template = block.template(structural);
      if (selfClosing) {
        template += block.closeTemplate(structural);
        block.msg.param(meta.startName, '$template$element$template');
      } else {
        block.msg.param(meta.startName, '$template$element');
      }
    }
    return _I18nTag(block, index, meta.closeName, structural);
  }

  /// Closes [tag] (TS: `recordElementClose`).
  void _i18nCloseTag(_I18nTag? tag) {
    if (tag == null || tag.closeName.isEmpty) return;
    final block = tag.block;
    final structural = tag.structural;
    block.msg.param(
      tag.closeName,
      structural == null
          ? block.closeElement(tag.index)
          : '${block.closeElement(tag.index)}${block.closeTemplate(structural)}',
    );
  }

  /// Registers [anchor] as the placeholder of the template or block [node] in the i18n block of
  /// [parent] and allocates the sub-template of its view (TS: `recordTemplateStart`); null outside
  /// i18n blocks.
  _I18nTemplate? _i18nOpenTemplate(_Parent parent, t.Node node, i18n.I18nMeta? meta, String anchor,
      {bool structural = false}) {
    if (parent is! _I18nParent) return null;
    final String startName;
    final String closeName;
    if (meta is i18n.TagPlaceholder) {
      (startName, closeName) = (meta.startName, meta.closeName);
    } else if (meta is i18n.BlockPlaceholder) {
      (startName, closeName) = (meta.startName, meta.closeName);
    } else {
      return null;
    }
    final block = parent.block;
    final index = block.nextPlaceholder(node);
    create.line('${block.field}.element($index, $anchor);');
    final sub = block.msg.nextSubTemplate();
    if (structural) {
      return _I18nTemplate(block, index, sub, closeName, null, isStructural: true);
    }
    final outer = block.takePendingStructural();
    final selfClosing = closeName.isEmpty;
    if (outer != null) {
      block.msg.param(startName, '${block.template(outer)}${selfClosing ? block.closeTemplate(outer) : ''}');
    }
    final open = '$_i18nEscape*$index:$sub$_i18nEscape';
    final close = '$_i18nEscape/*$index:$sub$_i18nEscape';
    block.msg.param(startName, selfClosing ? '$open$close' : open);
    return _I18nTemplate(block, index, sub, closeName, outer, isStructural: false);
  }

  /// Closes [tpl] (TS: `recordTemplateClose`).
  void _i18nCloseTemplate(_I18nTemplate? tpl) {
    if (tpl == null || tpl.isStructural || tpl.closeName.isEmpty) return;
    final block = tpl.block;
    block.msg.param(tpl.closeName, '$_i18nEscape/*${tpl.index}:${tpl.sub}$_i18nEscape');
    final outer = tpl.structural;
    if (outer != null) block.msg.param(tpl.closeName, block.closeTemplate(outer));
  }

  /// Builds [view] (a template or block view declared in this view): as a sub-template of the
  /// enclosing message when [anchor] is the placeholder of [node] in an i18n block, else normally.
  void _i18nBuild(_View view, List<t.Node> nodes, _Parent parent, t.Node node, i18n.I18nMeta? meta, String? anchor,
      {bool structural = false}) {
    final tpl = anchor == null ? null : _i18nOpenTemplate(parent, node, meta, anchor, structural: structural);
    if (tpl == null) {
      view.build(nodes, _RootParent());
      return;
    }
    view._i18nBuildSub(nodes, tpl.block.msg, tpl.sub, structural: tpl.isStructural ? tpl.index : null);
    _i18nCloseTemplate(tpl);
  }

  /// The anchor of a control flow block (or branch) that is a placeholder of the i18n block of
  /// [parent]; null outside i18n blocks.
  String? _i18nBlockAnchor(_Parent parent, i18n.I18nMeta? meta) {
    if (parent is! _I18nParent || meta is! i18n.BlockPlaceholder) return null;
    final anchor = next('a');
    create.line("final $anchor = nr.createComment('');");
    return anchor;
  }

  /// One anchor per branch of an `@if` / `@switch` placed by the i18n block of [parent], or
  /// projected into different slots (Angular renders each branch in the container of its own
  /// template); null when the branches share one.
  List<String>? _branchAnchors(_Parent parent, List<i18n.I18nMeta?> metas) {
    if (parent is _BranchParent) return [for (final p in parent.branches) _anchor(p)];
    if (parent is! _I18nParent || metas.isEmpty || metas.any((m) => m is! i18n.BlockPlaceholder)) return null;
    return [for (final m in metas) _i18nBlockAnchor(parent, m)!];
  }

  // ----- content ---------------------------------------------------------------------

  /// `<ng-content>` inside an i18n block (TS: projection `recordElementStart` / `Close`).
  void _i18nContent(t.Content n, _I18nParent parent, int slot) {
    final tag = _i18nOpenTag(parent, n, n.i18n)!;
    create.line('${tag.block.field}.projection(${tag.index}, $componentPath.projectedNodes($slot));');
    _i18nCloseTag(tag);
    final fallback = [
      for (final c in n.children)
        if (!(c is t.Comment || (c is t.Text && c.value.trim().isEmpty))) c,
    ];
    if (fallback.isNotEmpty) {
      // Angular's compiler does not support it either: the fallback view has no placeholder in the
      // message (`fallbackViewI18nPlaceholder` is never set), and compiling an element in it throws
      // an assertion error.
      comp.errorAt(n.sourceSpan, 'Fallback content of <ng-content> inside an i18n message is not supported',
          code: 'NGX1004');
    }
  }

  /// The route handing the content of a component with i18n content to its projection slots.
  ///
  /// Text nodes, ICUs and nodes without placeholder go to [textSlot] (if not negative). [prefix]
  /// is code run first for every item (attaching it to the host of a Shadow DOM component).
  ///
  /// [slotsOf] gives the branches of a control flow block with their slots.
  String _i18nRoute(_I18nBlock block, List<t.Node> children, int Function(t.Node) slotOf,
      List<(t.Node, int)>? Function(t.Node) slotsOf, List<String> slotVars, int textSlot, String prefix) {
    final bySlot = <int, List<int>>{};
    void collect(t.Node node, int slot) {
      for (final (n, s) in slotsOf(node) ?? [(node, slot)]) {
        for (final i in block.nodeIndexes[n] ?? const <int>[]) {
          (bySlot[s] ??= <int>[]).add(i);
        }
      }
      // The children of an `<ng-container>` are handed to the same route.
      if (node is t.Element && splitNsName(node.name).$2 == 'ng-container') {
        for (final c in node.children) {
          collect(c, slot);
        }
      }
    }

    for (final child in children) {
      collect(child, slotOf(child));
    }
    final b = StringBuffer('(Object item, int ph) {$prefix');
    var first = true;
    bySlot.forEach((slot, indexes) {
      if (slot == textSlot) return;
      final cond = indexes.map((i) => 'ph == $i').join(' || ');
      final add = slot < 0 ? '' : ' ${slotVars[slot]}.add(item); ';
      b.write('${first ? ' ' : ' else '}if ($cond) {$add}');
      first = false;
    });
    if (textSlot >= 0) {
      b.write(first ? ' ${slotVars[textSlot]}.add(item); ' : ' else { ${slotVars[textSlot]}.add(item); } ');
    } else if (!first) {
      b.write(' ');
    }
    b.write('}');
    return b.toString();
  }

  // ----- text ----------------------------------------------------------------------

  /// Interpolated text inside an i18n block: its expressions become values of the message
  /// (TS: `convertI18nText` + `resolveI18nExpressionPlaceholders`).
  void _i18nBoundText(t.BoundText n, _I18nParent parent, String inj) {
    final block = parent.block;
    var ast = n.value;
    if (ast is e.ASTWithSource) ast = ast.ast;
    final meta = n.i18n;
    final names = meta is i18n.Container
        ? [
            for (final c in meta.children)
              if (c is i18n.Placeholder) c.name,
          ]
        : const <String>[];
    final expressions = ast is e.Interpolation ? ast.expressions : <e.AST>[ast];
    for (var i = 0; i < expressions.length; i++) {
      final index = block.nextExpression();
      if (i < names.length) block.msg.param(names[i], block.expression(index));
      update.line('${block.field}.exp($index, ${value(expressions[i], inj)});');
    }
  }

  // ----- ICU expressions -----------------------------------------------------------

  /// An ICU expression: a sub-message of the enclosing i18n block, the content of the block, or
  /// wrapped in its own block outside i18n blocks (TS: `ingestIcu`, `wrapI18nIcus`,
  /// `createI18nContexts`).
  void _i18nIcu(t.Icu n, _Parent parent, String inj) {
    final message = n.i18n;
    if (message is! i18n.Message) {
      comp.errorAt(n.sourceSpan, 'Unhandled i18n metadata type for ICU: ${message.runtimeType}');
      return;
    }
    final _I18nBlock block;
    final wrapped = parent is! _I18nParent;
    if (parent is _I18nParent) {
      block = parent.block;
    } else {
      block = _i18nStartBlock(comp._i18nNewMessage(message, _I18nMsgKind.block), 0);
    }
    final root = block.msg;
    final _I18nMsg target;
    if (message.id == root.message.id) {
      // The only translatable content of its block: shares the block's message.
      target = root;
    } else {
      target = comp._i18nNewMessage(message, _I18nMsgKind.icu);
      final name = formatI18nPlaceholderName(icuFromI18nMessage(message).name ?? '', false);
      (root.subMessages[name] ??= <_I18nMsg>[]).add(target);
    }
    final entries = <String, t.Node>{...n.vars, ...n.placeholders};
    entries.forEach((name, node) {
      if (node is t.BoundText) {
        target.postprocessingParam(name, _i18nIcuValue(block, node, inj));
      } else if (node is t.Text) {
        target.postprocessingParam(name, node.value);
      }
    });
    if (wrapped) _i18nEndBlock(block, _i18nTargetOf(parent));
  }

  /// The value of an ICU placeholder with expressions (TS: `formatIcuPlaceholder`).
  String _i18nIcuValue(_I18nBlock block, t.BoundText node, String inj) {
    var ast = node.value;
    if (ast is e.ASTWithSource) ast = ast.ast;
    final strings = ast is e.Interpolation ? ast.strings : const ['', ''];
    final expressions = ast is e.Interpolation ? ast.expressions : <e.AST>[ast];
    final b = StringBuffer(strings.isEmpty ? '' : strings[0]);
    for (var i = 0; i < expressions.length; i++) {
      final index = block.nextExpression();
      update.line('${block.field}.exp($index, ${value(expressions[i], inj)});');
      b
        ..write(block.expression(index))
        ..write(i + 1 < strings.length ? strings[i + 1] : '');
    }
    return b.toString();
  }

  // ----- attributes ----------------------------------------------------------------

  /// Code of the value of a static attribute: its translation for `i18n-<name>` attributes.
  String _i18nAttrValue(t.TextAttribute a) {
    final message = a.i18n;
    if (message is! i18n.Message) return dartString(a.value);
    return comp._i18nNewMessage(message, _I18nMsgKind.staticAttribute).ref;
  }

  /// Code of the static attributes map given to directives (`@Attribute`, `ngProjectAs` ...).
  String? _i18nAttrMapCode(List<t.TextAttribute> attributes) {
    final attrs = [
      for (final a in attributes)
        if (!_View._isI18nAttr(a.name) && !_View._isAnimateAttr(a.name)) a,
    ];
    if (attrs.isEmpty) return null;
    final translated = attrs.any((a) => a.i18n is i18n.Message);
    final entries = attrs.map((a) => '${dartString(a.name)}: ${_i18nAttrValue(a)}').join(', ');
    return translated ? '<String, String>{$entries}' : 'const {$entries}';
  }

  /// Code of the value of a bound attribute or property: the translated interpolation for
  /// `i18n-<name>` attributes (TS: `ɵɵi18nAttributes` + `ɵɵi18nExp` + `ɵɵi18nApply`).
  String _i18nBindingValue(t.BoundAttribute b, String inj) {
    final message = b.i18n;
    var ast = b.value;
    if (ast is e.ASTWithSource) ast = ast.ast;
    if (message is! i18n.Message || ast is! e.Interpolation) return value(b.value, inj);
    final msg = comp._i18nNewMessage(message, _I18nMsgKind.boundAttribute);
    final names = <String>[];
    void collect(i18n.Node node) {
      if (node is i18n.Placeholder) {
        names.add(node.name);
      } else if (node is i18n.Container) {
        node.children.forEach(collect);
      }
    }

    message.nodes.forEach(collect);
    final values = <String>[];
    for (var i = 0; i < ast.expressions.length; i++) {
      if (i < names.length) msg.param(names[i], '$_i18nEscape$i$_i18nEscape');
      values.add(value(ast.expressions[i], inj));
    }
    return switch (values.length) {
      1 => '${msg.ref}.attribute1(${values[0]})',
      2 => '${msg.ref}.attribute2(${values[0]}, ${values[1]})',
      _ => '${msg.ref}.attribute(<Object?>[${values.join(', ')}])',
    };
  }
}
