// Runtime of template i18n: the ngx counterpart of Angular's `ɵɵi18nStart` / `ɵɵi18nEnd` /
// `ɵɵi18n` / `ɵɵi18nExp` / `ɵɵi18nApply` instructions.
//
// Ported from angular/packages/core/src/render3/i18n/i18n_parse.ts (message parsing, ICU parsing,
// ICU case HTML walking), i18n_apply.ts (update op codes, ICU case switching and removal),
// i18n_icu_container_visitor.ts (ICU root nodes) and instructions/i18n.ts.
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Model
// -----
// The compiler emits, per i18n message, a static [I18nMessage] holding the translated message in
// Angular's runtime format (the output of `$localize` + `i18nPostprocess`, or a string translated
// at build time): text, element markers `�#1�` / `�/#1�`, sub-template markers `�*2:1�` /
// `�/*2:1�`, expression markers `�0�` and ICU expressions `{�0�, plural, ...}`. A message is
// parsed once per sub-template (Angular's `TI18n`, built in the first create pass) and shared by
// every view instance.
//
// Each view rendering (part of) a message owns an [I18nBlock] (Angular's i18n slots in the
// `LView`). Generated code creates the elements, anchors and components of the template as usual
// but, instead of attaching them, registers them by placeholder index ([I18nBlock.element],
// [I18nBlock.container], [I18nBlock.component], [I18nBlock.projection]); [I18nBlock.end] then
// builds the DOM in the order of the translation: text nodes and ICU anchors are created from the
// message, registered nodes are attached to their translated parent, nodes whose placeholder is
// missing from the translation stay detached (Angular's `isDetachedByI18n`) and nodes without a
// placeholder (a `@defer` anchor) are appended after the translated content of their parent.
// Angular reaches the same DOM through `TNode.insertBeforeIndex`; ngx builds it in one pass because
// all the nodes of a view are created before `end()`.
//
// Updates follow `applyUpdateOpCodes`: [I18nBlock.exp] records the expression values with a change
// mask (Angular's `ɵɵi18nExp` / `setMaskBit`) and [I18nBlock.apply] refreshes the text nodes whose
// bindings changed and switches / updates the ICU cases. ICU cases are parsed as HTML with the
// platform's inert document (Angular's `getInertBodyHelper`), only the elements and attributes of
// the sanitizer allow lists are created, and the case DOM is cached per case and re-inserted when
// a case becomes active again.

import '../../common/errors.dart' show RuntimeError, RuntimeErrorCode;
import '../../common/i18n/locale_data.dart' show LOCALE_ID, getGlobalLocale;
import '../../common/util/console.dart' show consoleWarn;
import '../../localize/icu.dart' show getPluralCase, pluralFnForLocale;
import '../hydration/dom.dart' show DomNodeType, HydrationDom;
import '../hydration/hooks.dart' show HydratableI18nBlock;
import '../hydration/interfaces.dart' show HydrationMismatchError;
import '../render/renderer.dart';
import '../sanitization/dom_security_schema.dart' show SecurityContext, checkSecurityContext;
import '../sanitization/html_sanitizer.dart' show validAttrs, validElements;
import '../sanitization/inert_body.dart' show InertBodyHelper, InertNodeType;
import '../sanitization/sanitization.dart';
import '../view/view.dart';

// TS: /�(\d+):?\d*�/gi
final RegExp _bindingRegexp = RegExp('\uFFFD(\\d+):?\\d*\uFFFD');
// TS: /({\s*\uFFFD\d+:?\d*\uFFFD\s*,\s*\S{6}\s*,[\s\S]*})/i
final RegExp _icuRegexp = RegExp('({\\s*\uFFFD\\d+:?\\d*\uFFFD\\s*,\\s*\\S{6}\\s*,[\\s\\S]*})', caseSensitive: false);
// TS: /\uFFFD(\d+)\uFFFD/
final RegExp _nestedIcu = RegExp('\uFFFD(\\d+)\uFFFD');
// TS: /^\s*(\uFFFD\d+:?\d*\uFFFD)\s*,\s*(select|plural)\s*,/
final RegExp _icuBlockRegexp = RegExp('^\\s*(\uFFFD\\d+:?\\d*\uFFFD)\\s*,\\s*(select|plural)\\s*,');
// TS: /\uFFFD\/?\*(\d+:\d+)\uFFFD/gi
final RegExp _subtemplateRegexp = RegExp('\uFFFD\\/?\\*(\\d+:\\d+)\uFFFD', caseSensitive: false);
// TS: /\uFFFD(\/?[#*]\d+):?\d*\uFFFD/gi
final RegExp _phRegexp = RegExp('\uFFFD(\\/?[#*]\\d+):?\\d*\uFFFD', caseSensitive: false);
final RegExp _pluralKeyRegexp = RegExp(r'\s*(?:=)?(\w+)\s*');
const String _marker = '\uFFFD';

/// The locale of the translations inlined at build time: `dart compile js -Dngx.locale=fr`
/// (or `dart run -Dngx.locale=fr`) selects the translations that `ngx build --localize` compiled
/// into the generated code. Empty when no locale is selected: messages are then translated at
/// runtime by `$localize` (see `loadTranslations`).
///
/// A getter of a constant, which compilers fold as the constant (dart2js and dart2wasm keep only
/// the translations of the locale), unless the program is compiled with
/// `-Dngx.i18nLocalePerIsolate=true`: the server of a localized application (`ngx build` with
/// `localize` and `"outputMode": "server"`) renders each locale in its own isolate, which selects
/// its translations with [setIsolateI18nLocale] before any message is read (the messages are
/// static fields of the views, initialized once per isolate).
String get i18nLocale => _i18nLocalePerIsolate ? _isolateI18nLocale : _compiledI18nLocale;

const String _compiledI18nLocale = String.fromEnvironment('ngx.locale');
const bool _i18nLocalePerIsolate = bool.fromEnvironment('ngx.i18nLocalePerIsolate');

/// Whether the program selects the translations per isolate ([setIsolateI18nLocale]).
bool get i18nLocalePerIsolate => _i18nLocalePerIsolate;
String _isolateI18nLocale = '';

/// Selects the translations of [locale] in the current isolate (see [i18nLocale]); only in a
/// program compiled with `-Dngx.i18nLocalePerIsolate=true`, before the first message is read.
void setIsolateI18nLocale(String locale) {
  if (!_i18nLocalePerIsolate) {
    throw StateError('The locale of the translations is a constant of the compilation (-Dngx.locale); '
        'compile with -Dngx.i18nLocalePerIsolate=true to select it per isolate.');
  }
  _isolateI18nLocale = locale;
}

/// Angular uses the special entity `&ngsp;` as a placeholder for non-removable space. It's replaced
/// by the 0xE500 PUA (Private Use Areas) unicode character and later on replaced by a space.
String _replaceNgsp(String value) => value.replaceAll('', ' ');

/// JS `String.prototype.split` with a regexp that has one capturing group.
List<String> _splitCapturing(String value, RegExp re) {
  final out = <String>[];
  var last = 0;
  for (final m in re.allMatches(value)) {
    out
      ..add(value.substring(last, m.start))
      ..add(m[1] ?? '');
    last = m.end;
  }
  out.add(value.substring(last));
  return out;
}

/// Convert binding index to mask bit (TS: `toMaskBit`).
///
/// Each index represents a single bit on the bit-mask. Because bit-mask only has 32 bits, we make
/// the 32nd bit share all masks for all bindings higher than 32.
int _toMaskBit(int bindingIndex) => 1 << (bindingIndex < 31 ? bindingIndex : 31);

const int _allBits = 0xFFFFFFFF;

/// TS `~v` for the negative markers of the opcodes (a nested ICU, a case
/// that still needs its first update): `-v - 1`, because on dart2js `~` of a
/// non-negative int is a positive 32-bit value (`~0 == 4294967295`), which
/// the `< 0` tests would not recognize.
int _flip(int v) => -v - 1;

/// Angular's `renderStringify`.
String _stringify(Object? value) => str(value);

// -------------------------------------------------------------------------------------------------
// Messages
// -------------------------------------------------------------------------------------------------

/// A translated i18n message in the runtime format (Angular's i18n const after `i18nPostprocess`).
///
/// Generated code keeps one instance per message in a static field: the message is parsed once per
/// sub-template, the first time a view renders it.
final class I18nMessage {
  I18nMessage(this.text);

  /// The message, with placeholders replaced by runtime markers.
  final String text;

  final Map<int, _TI18n> _templates = <int, _TI18n>{};

  _TI18n _template(int subTemplateIndex, View view) =>
      _templates[subTemplateIndex] ??= _I18nParser(view).parse(text, subTemplateIndex);

  List<Object>? _attrParts;

  /// The parts of an i18n attribute message: strings and binding indexes (TS:
  /// `i18nAttributesFirstPass` / `generateBindingUpdateOpCodes`).
  List<Object> get _attributeParts => _attrParts ??= _parseAttribute(text);

  static List<Object> _parseAttribute(String message) {
    // Check if attribute value contains an ICU and throw an error if that's the case.
    // ICUs in element attributes are not supported.
    if (_icuRegexp.hasMatch(message)) {
      throw StateError('ICU expressions are not supported in attributes. Message: "$message".');
    }
    return _bindingParts(message);
  }

  /// Renders an i18n attribute with one expression value.
  String attribute1(Object? v0) => _renderParts(_attributeParts, (i) => i == 0 ? v0 : null);

  /// Renders an i18n attribute with two expression values.
  String attribute2(Object? v0, Object? v1) =>
      _renderParts(_attributeParts, (i) => i == 0 ? v0 : (i == 1 ? v1 : null));

  /// Renders an i18n attribute with the expression [values] (in expression order).
  String attribute(List<Object?> values) =>
      _renderParts(_attributeParts, (i) => i < values.length ? values[i] : null);

  @override
  String toString() => 'I18nMessage($text)';
}

/// Splits [text] into literal strings and binding indexes (`�N�` / `�N:S�`).
List<Object> _bindingParts(String text) {
  final textParts = _splitCapturing(text, _bindingRegexp);
  final parts = <Object>[];
  for (var j = 0; j < textParts.length; j++) {
    final textValue = textParts[j];
    if (j.isOdd) {
      // Odd indexes are bindings
      parts.add(int.parse(textValue));
    } else if (textValue.isNotEmpty) {
      // Even indexes are text
      parts.add(textValue);
    }
  }
  return parts;
}

String _renderParts(List<Object> parts, Object? Function(int binding) value) {
  if (parts.length == 1) {
    final p = parts[0];
    return p is String ? p : _stringify(value(p as int));
  }
  final out = StringBuffer();
  for (final p in parts) {
    if (p is String) {
      out.write(p);
    } else {
      out.write(_stringify(value(p as int)));
    }
  }
  return out.toString();
}

/// Removes everything inside the sub-templates of a message (TS: `removeInnerTemplateTranslation`).
String _removeInnerTemplateTranslation(String message) {
  final res = StringBuffer();
  var index = 0;
  var inTemplate = false;
  String? tagMatched;

  for (final match in _subtemplateRegexp.allMatches(message)) {
    if (!inTemplate) {
      res.write(message.substring(index, match.start + match[0]!.length));
      tagMatched = match[1];
      inTemplate = true;
    } else {
      if (match[0] == '$_marker/*$tagMatched$_marker') {
        index = match.start;
        inTemplate = false;
      }
    }
  }

  if (inTemplate) {
    throw StateError('Tag mismatch: unable to find the end of the sub-template in the translation "$message"');
  }

  res.write(message.substring(index));
  return res.toString();
}

/// Extracts a part of a message and removes the rest (TS: `getTranslationForTemplate`).
///
/// This method is used for extracting a part of the message associated with a template. A
/// translated message can span multiple templates.
///
/// Example:
/// ```html
/// <div i18n>Translate <span *ngIf>me</span>!</div>
/// ```
///
/// [subTemplateIndex] is the index of the sub-template to extract; `0` returns the external
/// template with all sub-templates removed.
String getTranslationForTemplate(String message, int subTemplateIndex) {
  if (subTemplateIndex <= 0) {
    // We want the root template message, ignore all sub-templates
    return _removeInnerTemplateTranslation(message);
  } else {
    // We want a specific sub-template
    final startMarker = message.indexOf(':$subTemplateIndex$_marker');
    final start = startMarker + 2 + subTemplateIndex.toString().length;
    final end = RegExp('$_marker\\/\\*\\d+:$subTemplateIndex$_marker').firstMatch(message)?.start ?? -1;
    if (startMarker < 0 || end < start) {
      throw StateError('Unable to find the sub-template $subTemplateIndex in the translation "$message"');
    }
    return _removeInnerTemplateTranslation(message.substring(start, end));
  }
}

// -------------------------------------------------------------------------------------------------
// Parsed message (TS: TI18n, TIcu, I18nNode, op codes)
// -------------------------------------------------------------------------------------------------

/// TS: `IcuType`.
enum _IcuType { select, plural }

/// A parsed ICU expression (TS: `IcuExpression`).
final class _IcuExpression {
  _IcuExpression(this.type, this.mainBinding, this.cases, this.values);

  final _IcuType type;
  final int mainBinding;
  final List<String> cases;

  /// Each value is a list of strings and nested ICU expressions.
  final List<List<Object>> values;
}

/// An ICU of a parsed message (TS: `TIcu`).
final class _TIcu {
  _TIcu(this.type, this.ordinal, this.anchorSlot);

  final _IcuType type;

  /// Index of the ICU's current case in [I18nBlock._icuCases] (TS: `currentCaseLViewIndex`).
  final int ordinal;

  /// Slot of the anchor comment.
  final int anchorSlot;

  final List<String> cases = <String>[];
  final List<List<_IcuOp>> create = <List<_IcuOp>>[];

  /// Per case: the slots of the case's root nodes; `_flip(slot)` (negative) for a nested ICU (TS: `I18nRemoveOpCodes`).
  final List<List<int>> remove = <List<int>>[];
  final List<List<_UpdateOp>> update = <List<_UpdateOp>>[];
}

/// A node of the parsed message, in translation order (TS: `I18nNode`).
sealed class _Ast {
  const _Ast();
}

final class _AstText extends _Ast {
  const _AstText(this.slot);
  final int slot;
}

final class _AstIcu extends _Ast {
  const _AstIcu(this.icu);
  final _TIcu icu;
}

/// An element (`�#N�`) or sub-template (`�*N:S�`) placeholder.
final class _AstPlaceholder extends _Ast {
  _AstPlaceholder(this.index);
  final int index;
  final List<_Ast> children = <_Ast>[];
}

/// Creation of an ICU case node (TS: `IcuCreateOpCodes`).
sealed class _IcuOp {
  const _IcuOp();
}

final class _IcuCreateText extends _IcuOp {
  const _IcuCreateText(this.slot, this.text);
  final int slot;
  final String text;
}

final class _IcuCreateElement extends _IcuOp {
  const _IcuCreateElement(this.slot, this.tagName);
  final int slot;
  final String tagName;
}

final class _IcuCreateComment extends _IcuOp {
  const _IcuCreateComment(this.slot, this.text);
  final int slot;
  final String text;
}

/// TS: `IcuCreateOpCode.AppendChild`; [parent] is `-1` for the root of the case (inserted before
/// the ICU anchor).
final class _IcuAppend extends _IcuOp {
  const _IcuAppend(this.parent, this.child);
  final int parent;
  final int child;
}

/// TS: `IcuCreateOpCode.Attr`.
final class _IcuAttr extends _IcuOp {
  const _IcuAttr(this.slot, this.name, this.value);
  final int slot;
  final String name;
  final String value;
}

/// An update op code (TS: `I18nUpdateOpCodes` group: mask, then the op).
sealed class _UpdateOp {
  const _UpdateOp(this.mask);
  final int mask;
}

/// TS: `I18nUpdateOpCode.Text`.
final class _UpdateText extends _UpdateOp {
  const _UpdateText(super.mask, this.parts, this.slot);
  final List<Object> parts;
  final int slot;
}

/// TS: `I18nUpdateOpCode.Attr` (ICU case elements only).
final class _UpdateAttr extends _UpdateOp {
  const _UpdateAttr(super.mask, this.parts, this.slot, this.name, this.tagName, this.context);
  final List<Object> parts;
  final int slot;
  final String name;
  final String tagName;
  final SecurityContext context;
}

/// TS: `I18nUpdateOpCode.IcuSwitch`.
final class _UpdateIcuSwitch extends _UpdateOp {
  const _UpdateIcuSwitch(super.mask, this.binding, this.icu);
  final int binding;
  final _TIcu icu;
}

/// TS: `I18nUpdateOpCode.IcuUpdate`.
final class _UpdateIcuUpdate extends _UpdateOp {
  const _UpdateIcuUpdate(super.mask, this.icu);
  final _TIcu icu;
}

/// The parsed message of one (sub-)template (TS: `TI18n`).
final class _TI18n {
  _TI18n(this.ast, this.create, this.update, this.icus, this.slotCount, this.bindingCount);

  /// The translated nodes, in order.
  final List<_Ast> ast;

  /// Text nodes and ICU anchors to create (slot, text, isComment) (TS: `I18nCreateOpCodes`).
  final List<(int, String, bool)> create;
  final List<_UpdateOp> update;

  /// ICUs by anchor slot.
  final Map<int, _TIcu> icus;

  /// Number of node slots (TS: the i18n expando range).
  final int slotCount;

  /// 1 + the highest binding index used by the message.
  final int bindingCount;
}

/// Port of `i18nStartFirstCreatePass` and of the ICU parsing functions.
final class _I18nParser {
  _I18nParser(this._view);

  final View _view;
  InertBodyHelper<Object>? _helper;
  int _slots = 0;
  int _bindings = 0;
  final Map<int, _TIcu> _icus = <int, _TIcu>{};

  InertBodyHelper<Object> get _inertBodyHelper => _helper ??= _view.sanitization.requireInertBodyHelper;

  int _allocSlot() => _slots++;

  _TI18n parse(String message, int subTemplateIndex) {
    final create = <(int, String, bool)>[];
    final update = <_UpdateOp>[];
    final astStack = <List<_Ast>>[<_Ast>[]];

    message = getTranslationForTemplate(message, subTemplateIndex);
    final msgParts = _splitCapturing(_replaceNgsp(message), _phRegexp);
    for (var i = 0; i < msgParts.length; i++) {
      final value = msgParts[i];
      if (i.isEven) {
        // Even indexes are text (including bindings & ICU expressions)
        final parts = _parseTextIntoPartsAndIcu(value);
        for (var j = 0; j < parts.length; j++) {
          final part = parts[j];
          if (j.isEven) {
            // `j` is odd therefore `part` is string
            final text = part as String;
            if (text.isNotEmpty) {
              _processTextNode(astStack[0], create, update, text);
            }
          } else {
            // `j` is Even therefor `part` is an `ICUExpression`
            // Verify that ICU expression has the right shape. Translations might contain invalid
            // constructions (while original messages were correct), so ICU parsing at runtime may
            // not succeed (thus `icuExpression` remains a string).
            // Note: we intentionally throw the error in production mode as well (only the
            // message is guarded by `ngDevMode`), because the value can change based on the
            // locale and users aren't guaranteed to hit an invalid string while they're
            // developing.
            if (part is! _IcuExpression) {
              throw RuntimeError(
                RuntimeErrorCode.unparsableIcuExpression,
                ngDevModeEnabled
                    ? 'Unable to parse ICU expression in "$message" message. '
                        'Check that the translation contains a valid ICU expression. '
                        'Note that ICU expressions in translations are only supported if the '
                        'original message contains an ICU expression as well: introducing an '
                        'ICU expression solely in a translation is not supported.'
                    : null,
              );
            }
            final anchorSlot = _allocSlot();
            create.add((anchorSlot, '', true));
            _icuStart(astStack[0], update, -1, part, anchorSlot);
          }
        }
      } else {
        // Odd indexes are placeholders (elements and sub-templates)
        // At this point value is something like: '/#1:2' (originally coming from '�/#1:2�')
        final isClosing = value.codeUnitAt(0) == 0x2f /* / */;
        final index = int.parse(value.substring(isClosing ? 2 : 1));
        if (isClosing) {
          if (astStack.length > 1) astStack.removeAt(0);
        } else {
          final placeholderNode = _AstPlaceholder(index);
          astStack[0].add(placeholderNode);
          astStack.insert(0, placeholderNode.children);
        }
      }
    }

    return _TI18n(astStack.last, create, update, Map<int, _TIcu>.unmodifiable(_icus), _slots, _bindings);
  }

  /// TS: `i18nStartFirstCreatePassProcessTextNode`.
  void _processTextNode(List<_Ast> ast, List<(int, String, bool)> create, List<_UpdateOp> update, String text) {
    final hasBinding = _bindingRegexp.hasMatch(text);
    final slot = _allocSlot();
    create.add((slot, hasBinding ? '' : text, false));
    if (hasBinding) {
      _generateBindingUpdateOpCodes(update, text, slot, null, '', SecurityContext.NONE);
    }
    ast.add(_AstText(slot));
  }

  /// TS: `generateBindingUpdateOpCodes`. Returns the mask of the bindings.
  int _generateBindingUpdateOpCodes(
    List<_UpdateOp> update,
    String str,
    int destinationNode,
    String? attrName,
    String tagName,
    SecurityContext context,
  ) {
    final parts = _bindingParts(str);
    var mask = 0;
    for (final p in parts) {
      if (p is int) {
        mask |= _toMaskBit(p);
        if (p >= _bindings) _bindings = p + 1;
      }
    }
    update.add(attrName == null
        ? _UpdateText(mask, parts, destinationNode)
        : _UpdateAttr(mask, parts, destinationNode, attrName, tagName, context));
    return mask;
  }

  /// Generate the update ops for an ICU expression (TS: `icuStart`).
  void _icuStart(List<_Ast> ast, List<_UpdateOp> update, int parentSlot, _IcuExpression icuExpression, int anchorSlot) {
    var bindingMask = 0;
    final tIcu = _TIcu(icuExpression.type, _icus.length, anchorSlot);
    // TS: `addUpdateIcuSwitch`
    update.add(_UpdateIcuSwitch(_toMaskBit(icuExpression.mainBinding), icuExpression.mainBinding, tIcu));
    if (icuExpression.mainBinding >= _bindings) _bindings = icuExpression.mainBinding + 1;
    _icus[anchorSlot] = tIcu;
    final values = icuExpression.values;
    for (var i = 0; i < values.length; i++) {
      // Each value is an array of strings & other ICU expressions
      final valueArr = List<Object>.of(values[i]);
      final nestedIcus = <_IcuExpression>[];
      for (var j = 0; j < valueArr.length; j++) {
        final value = valueArr[j];
        if (value is _IcuExpression) {
          // It is an nested ICU expression
          final icuIndex = nestedIcus.length;
          nestedIcus.add(value);
          // Replace nested ICU expression by a comment node
          valueArr[j] = '<!--$_marker$icuIndex$_marker-->';
        }
      }
      bindingMask = _parseIcuCase(tIcu, update, parentSlot, icuExpression.cases[i], valueArr.join(), nestedIcus) |
          bindingMask;
    }
    if (bindingMask != 0) {
      // TS: `addUpdateIcuUpdate`
      update.add(_UpdateIcuUpdate(bindingMask, tIcu));
    }
    ast.add(_AstIcu(tIcu));
  }

  /// Parses a node, its children and its siblings, and generates the mutate & update ops
  /// (TS: `parseIcuCase`).
  int _parseIcuCase(
    _TIcu tIcu,
    List<_UpdateOp> update,
    int parentSlot,
    String caseName,
    String unsafeCaseHtml,
    List<_IcuExpression> nestedIcus,
  ) {
    final create = <_IcuOp>[];
    final remove = <int>[];
    final caseUpdate = <_UpdateOp>[];
    tIcu.cases.add(caseName);
    tIcu.create.add(create);
    tIcu.remove.add(remove);
    tIcu.update.add(caseUpdate);

    final helper = _inertBodyHelper;
    final inertBodyElement = helper.getInertBodyElement(unsafeCaseHtml);
    final inertRootNode = inertBodyElement == null ? null : (helper.getTemplateContent(inertBodyElement) ?? inertBodyElement);
    if (inertRootNode != null) {
      return _walkIcuTree(tIcu, update, create, remove, caseUpdate, inertRootNode, parentSlot, nestedIcus, 0);
    } else {
      return 0;
    }
  }

  /// TS: `walkIcuTree`.
  int _walkIcuTree(
    _TIcu tIcu,
    List<_UpdateOp> sharedUpdate,
    List<_IcuOp> create,
    List<int> remove,
    List<_UpdateOp> update,
    Object parentNode,
    int parentSlot,
    List<_IcuExpression> nestedIcus,
    int depth,
  ) {
    final helper = _inertBodyHelper;
    var bindingMask = 0;
    var currentNode = helper.getFirstChild(parentNode);
    while (currentNode != null) {
      final newSlot = _allocSlot();
      switch (helper.nodeType(currentNode)) {
        case InertNodeType.element:
          final element = currentNode;
          final tagName = helper.getNodeName(element).toLowerCase();
          if (validElements.contains(tagName)) {
            create
              ..add(_IcuCreateElement(newSlot, tagName))
              ..add(_IcuAppend(parentSlot, newSlot));
            final attrCount = helper.attributeCount(element);
            for (var i = 0; i < attrCount; i++) {
              final attrName = helper.attributeName(element, i);
              final attrValue = helper.attributeValue(element, i);
              if (ngDevModeEnabled && _isBindingLikeAttributeName(attrName)) {
                // Directives and bindings are not supported inside ICU expressions, since ICU
                // content is processed at runtime as plain HTML. Such attributes are dropped
                // below as unknown attributes; explain why instead of reporting them as unsafe.
                consoleWarn('NG0${RuntimeErrorCode.invalidI18nStructure}: '
                    'ICU expressions cannot contain bindings or structural directives. '
                    'The attribute "$attrName" on the <$tagName> element inside an ICU '
                    'expression is not supported and will be ignored. '
                    'Only static attributes are allowed inside ICU cases.');
                continue;
              }
              final lowerAttrName = attrName.toLowerCase();
              final hasBinding = _bindingRegexp.hasMatch(attrValue);
              // TODO(i18n): namespaced elements (Angular reads `element.namespaceURI`); the
              // sanitizer allow list only contains HTML elements, so ICU elements are always HTML.
              final tagNameWithNamespace = tagName;
              if (hasBinding) {
                if (validAttrs.contains(lowerAttrName)) {
                  _generateBindingUpdateOpCodes(update, attrValue, newSlot, attrName, tagNameWithNamespace,
                      _resolveContext(lowerAttrName, tagNameWithNamespace));
                } else if (ngDevModeEnabled) {
                  consoleWarn('WARNING: ignoring unsafe attribute value '
                      '$lowerAttrName on element $tagName '
                      '(see $_xssSecurityUrl)');
                }
              } else if (validAttrs.contains(lowerAttrName)) {
                final context = _resolveContext(lowerAttrName, tagNameWithNamespace);
                if (context != SecurityContext.NONE) {
                  if (ngDevModeEnabled) {
                    consoleWarn('WARNING: ignoring unsafe attribute '
                        '$lowerAttrName on element $tagName '
                        '(see $_xssSecurityUrl)');
                  }
                  create.add(_IcuAttr(newSlot, attrName, 'unsafe:blocked'));
                } else {
                  create.add(_IcuAttr(newSlot, attrName, attrValue));
                }
              } else if (ngDevModeEnabled) {
                consoleWarn('WARNING: ignoring unknown attribute name '
                    '$lowerAttrName on element $tagName '
                    '(see $_xssSecurityUrl)');
              }
            }
            // Parse the children of this node (if any)
            bindingMask = _walkIcuTree(
                  tIcu,
                  sharedUpdate,
                  create,
                  remove,
                  update,
                  currentNode,
                  newSlot,
                  nestedIcus,
                  depth + 1,
                ) |
                bindingMask;
            if (depth == 0) remove.add(newSlot);
          }
        case InertNodeType.text:
          final value = helper.nodeValue(currentNode);
          final hasBinding = _bindingRegexp.hasMatch(value);
          create
            ..add(_IcuCreateText(newSlot, hasBinding ? '' : value))
            ..add(_IcuAppend(parentSlot, newSlot));
          if (depth == 0) remove.add(newSlot);
          if (hasBinding) {
            bindingMask =
                _generateBindingUpdateOpCodes(update, value, newSlot, null, '', SecurityContext.NONE) | bindingMask;
          }
        case _commentNodeType:
          // Check if the comment node is a placeholder for a nested ICU
          final isNestedIcu = _nestedIcu.firstMatch(helper.nodeValue(currentNode));
          if (isNestedIcu != null) {
            final nestedIcuIndex = int.parse(isNestedIcu[1]!);
            final icuExpression = nestedIcus[nestedIcuIndex];
            // Create the comment node that will anchor the ICU expression
            create
              ..add(_IcuCreateComment(newSlot, ''))
              ..add(_IcuAppend(parentSlot, newSlot));
            _icuStart(<_Ast>[], sharedUpdate, parentSlot, icuExpression, newSlot);
            if (depth == 0) {
              remove
                ..add(_flip(newSlot)) // remove ICU at `index`
                ..add(newSlot); // remove ICU comment at `index`
            }
          }
      }
      currentNode = helper.getNextSibling(currentNode);
    }
    return bindingMask;
  }

  /// Breaks pattern into strings and top level `{...}` blocks (TS: `i18nParseTextIntoPartsAndICU`).
  ///
  /// Returns a list where even positions are strings (text between ICU expressions) and odd
  /// positions are ICU expressions (or the raw content of a block that is not an ICU).
  List<Object> _parseTextIntoPartsAndIcu(String? pattern) {
    if (pattern == null || pattern.isEmpty) {
      return const <Object>[];
    }

    var prevPos = 0;
    var depth = 0;
    final results = <Object>[];
    for (var pos = 0; pos < pattern.length; pos++) {
      final c = pattern.codeUnitAt(pos);
      if (c == 0x7d /* } */) {
        if (depth > 0) depth--;

        if (depth == 0) {
          // End of the block.
          final block = pattern.substring(prevPos, pos);
          if (_icuBlockRegexp.hasMatch(block)) {
            results.add(_parseIcuBlock(block));
          } else {
            results.add(block);
          }

          prevPos = pos + 1;
        }
      } else if (c == 0x7b /* { */) {
        if (depth == 0) {
          results.add(pattern.substring(prevPos, pos));
          prevPos = pos + 1;
        }
        depth++;
      }
    }

    results.add(pattern.substring(prevPos));
    return results;
  }

  /// Parses text containing an ICU expression and produces an [_IcuExpression] for it
  /// (TS: `parseICUBlock`).
  _IcuExpression _parseIcuBlock(String pattern) {
    final cases = <String>[];
    final values = <List<Object>>[];
    var icuType = _IcuType.plural;
    var mainBinding = 0;
    final header = _icuBlockRegexp.firstMatch(pattern);
    if (header != null) {
      icuType = header[2] == 'select' ? _IcuType.select : _IcuType.plural;
      mainBinding = _parseIntPrefix(header[1]!.substring(1));
      pattern = pattern.replaceRange(header.start, header.end, '');
    }

    final parts = _parseTextIntoPartsAndIcu(pattern);
    // Looking for (key block)+ sequence. One of the keys has to be "other".
    for (var pos = 0; pos < parts.length;) {
      final keyPart = parts[pos++];
      var key = (keyPart is String ? keyPart : '').trim();
      if (icuType == _IcuType.plural) {
        // Key can be "=x", we just want "x"
        key = key.replaceFirstMapped(_pluralKeyRegexp, (m) => m[1]!);
      }
      if (key.isNotEmpty) {
        cases.add(key);
      }

      final blockPart = pos < parts.length ? parts[pos++] : null;
      final blocks = _parseTextIntoPartsAndIcu(blockPart is String ? blockPart : null);
      if (cases.length > values.length) {
        values.add(blocks);
      }
    }

    return _IcuExpression(icuType, mainBinding, cases, values);
  }

  static int _parseIntPrefix(String value) {
    var end = 0;
    while (end < value.length && value.codeUnitAt(end) >= 0x30 && value.codeUnitAt(end) <= 0x39) {
      end++;
    }
    return end == 0 ? 0 : int.parse(value.substring(0, end));
  }
}

const int _commentNodeType = 8;
const String _xssSecurityUrl = 'https://angular.dev/best-practices/security#preventing-cross-site-scripting-xss';

/// Whether an attribute name uses an Angular binding syntax (`[prop]`, `(event)`, `*structural`,
/// `#ref`, `@trigger`) rather than being a plain HTML attribute.
bool _isBindingLikeAttributeName(String attrName) =>
    attrName.startsWith('[') ||
    attrName.startsWith('(') ||
    attrName.startsWith('*') ||
    attrName.startsWith('#') ||
    attrName.startsWith('@');

/// TS: `i18nResolveSanitizer` (the security context instead of the sanitizer function).
SecurityContext _resolveContext(String attrName, String tagName) => checkSecurityContext(tagName, attrName);

// -------------------------------------------------------------------------------------------------
// Attach targets
// -------------------------------------------------------------------------------------------------

/// Where the root nodes of an i18n block go.
abstract class I18nTarget {
  const I18nTarget();

  /// Appends to a native [element].
  const factory I18nTarget.element(Object element) = _ElementTarget;

  /// Hands the items to [add] (the root nodes of an embedded view, a projection slot): an item is a
  /// native node or a [DynamicNodeGroup] (an ICU).
  const factory I18nTarget.list(void Function(Object item) add) = _ListTarget;

  /// Hands the items to [route] with the placeholder index of the item (`-1` for text and ICUs):
  /// the content of a component host, distributed to its projection slots.
  const factory I18nTarget.route(void Function(Object item, int placeholder) route) = _RouteTarget;

  void _add(Renderer renderer, Object item, int placeholder);
}

final class _ElementTarget extends I18nTarget {
  const _ElementTarget(this.element);
  final Object element;

  @override
  void _add(Renderer renderer, Object item, int placeholder) => insertProjectable(renderer, element, item);
}

final class _ListTarget extends I18nTarget {
  const _ListTarget(this.add);
  final void Function(Object item) add;

  @override
  void _add(Renderer renderer, Object item, int placeholder) => add(item);
}

final class _RouteTarget extends I18nTarget {
  const _RouteTarget(this.route);
  final void Function(Object item, int placeholder) route;

  @override
  void _add(Renderer renderer, Object item, int placeholder) => route(item, placeholder);
}

/// The nodes of an ICU: its active case followed by its anchor.
final class _IcuGroup implements DynamicNodeGroup {
  _IcuGroup(this.block, this.icu);
  final I18nBlock block;
  final _TIcu icu;

  @override
  Iterable<Object> get nativeNodes sync* {
    yield* block._icuNodes(icu);
    final anchor = block._nodes[icu.anchorSlot];
    if (anchor != null) yield anchor;
  }
}

// -------------------------------------------------------------------------------------------------
// Block instances
// -------------------------------------------------------------------------------------------------

const int _kindElement = 1;
const int _kindContainer = 2;
const int _kindComponent = 3;
const int _kindProjection = 4;

/// The part of an i18n message rendered by one view instance (Angular's i18n slots of an `LView`).
final class I18nBlock implements HydratableI18nBlock {
  /// Starts a block rendering [subTemplateIndex] of [message] in [view] (TS: `ɵɵi18nStart`):
  /// creates the text nodes and ICU anchors of the translation.
  I18nBlock(this.view, I18nMessage message, int subTemplateIndex)
      : _t = message._template(subTemplateIndex, view) {
    final t = _t;
    _nodes = List<Object?>.filled(t.slotCount, null);
    _icuCases = List<int?>.filled(t.icus.length, null);
    _values = List<Object?>.filled(t.bindingCount, unset, growable: true);
    // TS: `applyCreateOpCodes`
    final r = view.nodeRenderer;
    for (final (slot, text, isComment) in t.create) {
      _nodes[slot] = isComment ? r.createComment(text) : r.createText(text);
    }
    view.renderer.hydration?.i18nBlockCreated(view, this);
  }

  final View view;
  final _TI18n _t;

  /// Registered placeholder nodes (native nodes, or the projected items of an `<ng-content>`), and
  /// their kind, by placeholder index.
  final List<Object?> _ph = <Object?>[];
  final List<int> _kinds = <int>[];
  Map<int, void Function(Object item, int placeholder)>? _routes;

  /// Nodes created inside the block that are not part of the message, by parent placeholder.
  Map<int, List<Object>>? _extra;

  /// Nodes created from the message (text nodes, ICU anchors and ICU case nodes).
  late final List<Object?> _nodes;

  /// Current case of each ICU (TS: `currentCaseLViewIndex`): `null` for none, `_flip(case)` (negative) when the
  /// case was just created and still needs its first update.
  late final List<int?> _icuCases;

  /// Expression values (TS: the i18n binding slots), at least one per binding of the translation.
  late final List<Object?> _values;
  int _changeMask = 0;
  String? _locale;
  List<_IcuGroup?>? _groups;

  void _register(int index, Object node, int kind) {
    while (_kinds.length <= index) {
      _ph.add(null);
      _kinds.add(0);
    }
    _ph[index] = node;
    _kinds[index] = kind;
  }

  /// Registers the native node of placeholder [index]: an element, or the anchor of a template or
  /// control flow block.
  void element(int index, Object native) => _register(index, native, _kindElement);

  /// Registers the anchor of the `<ng-container>` of placeholder [index]: its content is attached
  /// to the container's parent, before the anchor.
  void container(int index, Object anchor) => _register(index, anchor, _kindContainer);

  /// Registers the host element of the component of placeholder [index]: its content is handed to
  /// [route] with the placeholder index of each item (`-1` for text nodes, ICUs and nodes without
  /// placeholder).
  void component(int index, Object native, void Function(Object item, int placeholder) route) {
    _register(index, native, _kindComponent);
    (_routes ??= <int, void Function(Object item, int placeholder)>{})[index] = route;
  }

  /// Registers the items projected by the `<ng-content>` of placeholder [index].
  void projection(int index, List<Object>? items) => _register(index, items ?? const <Object>[], _kindProjection);

  /// Registers a node created inside the block that is not part of the message (e.g. the anchor of
  /// a `@defer` block): it is appended after the translated content of placeholder [parent]
  /// (`-1` for the root of the block).
  void append(int parent, Object node) {
    ((_extra ??= <int, List<Object>>{})[parent] ??= <Object>[]).add(node);
  }

  /// Registers the items projected by an `<ng-content>` without placeholder: appended like
  /// [append]. Returns false when nothing is projected.
  bool appendAll(int parent, List<Object>? items) {
    if (items == null || items.isEmpty) return false;
    ((_extra ??= <int, List<Object>>{})[parent] ??= <Object>[]).addAll(items);
    return true;
  }

  /// Attaches the nodes of the block to [target] in translation order (TS: `ɵɵi18nEnd`).
  void end(I18nTarget target) {
    final r = view.nodeRenderer;
    _attach(r, _t.ast, target);
    _attachExtra(r, -1, target);
  }

  void _attach(Renderer r, List<_Ast> ast, I18nTarget target) {
    for (final node in ast) {
      switch (node) {
        case _AstText(:final slot):
          target._add(r, _nodes[slot]!, -1);
        case _AstIcu(:final icu):
          target._add(r, _group(icu), -1);
        case _AstPlaceholder(:final index, :final children):
          if (index >= _kinds.length) continue;
          final native = _ph[index];
          switch (_kinds[index]) {
            case _kindElement:
              target._add(r, native!, index);
              final inner = _ElementTarget(native);
              _attach(r, children, inner);
              _attachExtra(r, index, inner);
            case _kindContainer:
              _attach(r, children, target);
              _attachExtra(r, index, target);
              target._add(r, native!, index);
            case _kindComponent:
              target._add(r, native!, index);
              final inner = _RouteTarget(_routes![index]!);
              _attach(r, children, inner);
              _attachExtra(r, index, inner);
            case _kindProjection:
              for (final item in native! as List<Object>) {
                target._add(r, item, index);
              }
            default:
              // A placeholder the template does not register (malformed translation): ignored.
              break;
          }
      }
    }
  }

  void _attachExtra(Renderer r, int parent, I18nTarget target) {
    final extra = _extra?[parent];
    if (extra == null) return;
    for (final node in extra) {
      target._add(r, node, -1);
    }
  }

  _IcuGroup _group(_TIcu icu) {
    final groups = _groups ??= List<_IcuGroup?>.filled(_icuCases.length, null);
    return groups[icu.ordinal] ??= _IcuGroup(this, icu);
  }

  /// Records the value of expression [index] (TS: `ɵɵi18nExp`).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  void exp(int index, Object? value) {
    final values = _values;
    // An expression the translation does not use has no slot yet.
    while (index >= values.length) {
      values.add(unset);
    }
    if (bindingUpdated(values[index], value)) {
      values[index] = value;
      _changeMask |= _toMaskBit(index);
    }
  }

  /// Updates the translated text nodes and ICUs whose expressions changed (TS: `ɵɵi18nApply`).
  void apply() {
    if (_t.update.isEmpty) return;
    try {
      _applyUpdate(_t.update, _changeMask);
    } finally {
      // Reset changeMask to default for the next update cycle
      _changeMask = 0;
    }
  }

  String _render(List<Object> parts) => _renderParts(parts, (i) => _values[i]);

  /// TS: `applyUpdateOpCodes`.
  void _applyUpdate(List<_UpdateOp> ops, int changeMask) {
    final r = view.renderer;
    for (final op in ops) {
      if (op.mask & changeMask != 0) {
        // The value has been updated since last checked
        switch (op) {
          case _UpdateText(:final parts, :final slot):
            final rText = _nodes[slot];
            if (rText != null) r.setValue(rText, _render(parts));
          case _UpdateAttr():
            final element = _nodes[op.slot];
            if (element != null) _setIcuAttribute(r, element, op, _render(op.parts));
          case _UpdateIcuSwitch(:final binding, :final icu):
            _applyIcuSwitchCase(icu, _stringify(_values[binding]));
          case _UpdateIcuUpdate(:final icu):
            _applyIcuUpdateCase(icu);
        }
      } else if (op is _UpdateIcuUpdate) {
        // Special case for the `icuUpdateCase`. It could be that the mask did not match, but
        // we still need to execute `icuUpdateCase` because the case has changed recently due to
        // previous `icuSwitchCase` instruction. (`icuSwitchCase` and `icuUpdateCase` always come in
        // pairs.)
        final currentIndex = _icuCases[op.icu.ordinal];
        if (currentIndex != null && currentIndex < 0) {
          _applyIcuUpdateCase(op.icu);
        }
      }
    }
  }

  /// TS: `setElementAttribute` with the sanitizer of the attribute.
  void _setIcuAttribute(Renderer r, Object element, _UpdateAttr op, String value) {
    final env = view.sanitization;
    final Object? sanitized = switch (op.context) {
      SecurityContext.NONE => value,
      SecurityContext.HTML => sanitizeHtml(value, env),
      SecurityContext.STYLE => sanitizeStyle(value, env),
      SecurityContext.SCRIPT => sanitizeScript(value, env),
      SecurityContext.URL => sanitizeUrl(value, env),
      SecurityContext.RESOURCE_URL => sanitizeResourceUrl(value, env),
      SecurityContext.ATTRIBUTE_NO_BINDING =>
        validateAttribute(value, env, op.tagName, op.name, element: element, renderer: r),
    };
    if (sanitized == null) {
      r.removeAttribute(element, op.name);
    } else {
      r.setAttribute(element, op.name, sanitized is String ? sanitized : sanitized.toString());
    }
  }

  int? _currentCase(_TIcu icu) {
    final v = _icuCases[icu.ordinal];
    return v == null ? null : (v >= 0 ? v : _flip(v));
  }

  /// TS: `applyIcuUpdateCase`.
  void _applyIcuUpdateCase(_TIcu icu) {
    var activeCaseIndex = _icuCases[icu.ordinal];
    if (activeCaseIndex != null) {
      var mask = _changeMask;
      if (activeCaseIndex < 0) {
        // Clear the flag.
        // Negative number means that the ICU was freshly created and we need to force the update.
        activeCaseIndex = _icuCases[icu.ordinal] = _flip(activeCaseIndex);
        // -1 is same as all bits on, which simulates creation since it marks all bits dirty
        mask = _allBits;
      }
      _applyUpdate(icu.update[activeCaseIndex], mask);
    }
  }

  /// TS: `applyIcuSwitchCase`.
  void _applyIcuSwitchCase(_TIcu icu, String value) {
    // Rebuild a new case for this ICU
    final caseIndex = _caseIndex(icu, value);
    final activeCaseIndex = _currentCase(icu);
    if (activeCaseIndex != caseIndex) {
      _applyIcuSwitchCaseRemove(icu);
      _icuCases[icu.ordinal] = caseIndex == null ? null : _flip(caseIndex);
      if (caseIndex != null) {
        // Add the nodes for the new case
        final anchor = _nodes[icu.anchorSlot];
        if (anchor != null) {
          _applyMutableOpCodes(icu.create[caseIndex], anchor);
        }
      }
    }
  }

  /// TS: `applyIcuSwitchCaseRemove`.
  void _applyIcuSwitchCaseRemove(_TIcu icu) {
    final activeCaseIndex = _currentCase(icu);
    if (activeCaseIndex != null) {
      final r = view.renderer;
      for (final nodeOrIcuIndex in icu.remove[activeCaseIndex]) {
        if (nodeOrIcuIndex >= 0) {
          // Non-negative numbers are nodes.
          final node = _nodes[nodeOrIcuIndex];
          if (node != null) r.removeChild(r.parentNode(node), node);
        } else {
          // Negative numbers are ICUs
          _applyIcuSwitchCaseRemove(_t.icus[_flip(nodeOrIcuIndex)]!);
        }
      }
    }
  }

  /// TS: `applyMutableOpCodes`.
  void _applyMutableOpCodes(List<_IcuOp> ops, Object anchor) {
    final r = view.renderer;
    // `rootIdx` represents the node into which all inserts happen.
    int? rootIdx;
    // `rootRNode` represents the real node into which we insert.
    Object? rootRNode;
    for (final op in ops) {
      switch (op) {
        case _IcuCreateText(:final slot, :final text):
          _nodes[slot] ??= r.createText(text);
        case _IcuCreateElement(:final slot, :final tagName):
          _nodes[slot] ??= r.createElement(tagName);
        case _IcuCreateComment(:final slot, :final text):
          _nodes[slot] ??= r.createComment(text);
        case _IcuAppend(:final parent, :final child):
          if (rootIdx == null) {
            // The first operation should save the `rootIdx` because the first operation
            // must insert into the root. (Only subsequent operations can insert into a dynamic
            // parent)
            rootIdx = parent;
            rootRNode = r.parentNode(anchor);
          }
          Object? insertInFrontOf;
          Object? parentRNode;
          if (parent == rootIdx) {
            insertInFrontOf = anchor;
            parentRNode = rootRNode;
          } else {
            insertInFrontOf = null;
            parentRNode = _nodes[parent];
          }
          if (parentRNode != null) {
            // This can be null if the view we are adding to is not attached to a parent yet. In
            // such a case there is no "root" we can attach to. This is fine, as we still need to
            // create the elements. When the view gets later added to a parent these "root" nodes
            // get picked up and added (through the ICU's `DynamicNodeGroup`).
            final childNode = _nodes[child]!;
            r.insertBefore(parentRNode, childNode, insertInFrontOf);
            final tIcu = _t.icus[child];
            if (tIcu != null) {
              // If we just added a comment node which has ICU then that ICU may have already been
              // rendered and therefore we need to re-add it here.
              final caseIndex = _currentCase(tIcu);
              if (caseIndex != null) {
                _applyMutableOpCodes(tIcu.create[caseIndex], _nodes[tIcu.anchorSlot]!);
              }
            }
          }
        case _IcuAttr(:final slot, :final name, :final value):
          // This code is used for ICU expressions only, since we don't support
          // directives/components in ICUs, we don't need to worry about inputs here
          r.setAttribute(_nodes[slot]!, name, value);
      }
    }
  }

  /// TS: `getCaseIndex`.
  int? _caseIndex(_TIcu icu, String bindingValue) {
    var index = icu.cases.indexOf(bindingValue);
    if (index == -1) {
      switch (icu.type) {
        case _IcuType.plural:
          final resolvedCase = getPluralCase(bindingValue, pluralFnForLocale(_locale ??= _resolveLocale()));
          index = icu.cases.indexOf(resolvedCase);
          if (index == -1 && resolvedCase != 'other') {
            index = icu.cases.indexOf('other');
          }
        case _IcuType.select:
          index = icu.cases.indexOf('other');
      }
    }
    return index == -1 ? null : index;
  }

  /// The `LOCALE_ID` of the application (Angular: `lView[ENVIRONMENT].locale`).
  String _resolveLocale() => view.injector.get<String?>(LOCALE_ID, optional: true) ?? getGlobalLocale();

  /// The root nodes of the current case of [icu] (TS: `icuContainerIteratorNext`).
  Iterable<Object> _icuNodes(_TIcu icu) sync* {
    final currentCase = _currentCase(icu);
    if (currentCase == null) return;
    for (final code in icu.remove[currentCase]) {
      if (code >= 0) {
        final node = _nodes[code];
        if (node != null) yield node;
      } else {
        yield* _icuNodes(_t.icus[_flip(code)]!);
      }
    }
  }

  // ----- hydration -----

  @override
  List<int?> get icuCases => [
        for (final value in _icuCases) value == null || value >= 0 ? value : _flip(value),
      ];

  @override
  Iterable<Object> get icuTextNodes sync* {
    for (final node in _t.create) {
      final icu = _t.icus[node.$1];
      if (icu != null) yield* _icuTextNodes(icu);
    }
  }

  Iterable<Object> _icuTextNodes(_TIcu icu) sync* {
    final currentCase = _currentCase(icu);
    if (currentCase == null) return;
    for (final op in icu.create[currentCase]) {
      if (op is _IcuCreateText) {
        yield _nodes[op.slot]!;
      } else if (op is _IcuCreateComment) {
        yield* _icuTextNodes(_t.icus[op.slot]!);
      }
    }
  }

  @override
  void claimIcuCases(HydrationDom dom, List<int?> cases) {
    for (final (slot, _, _) in _t.create) {
      final icu = _t.icus[slot];
      if (icu == null) continue;
      final anchor = _nodes[slot]!;
      // The ICU was not in the DOM on the server (e.g. content no slot
      // projects): its nodes are created.
      if (dom.parentNode(anchor) == null) continue;
      _restoreIcuCase(icu, cases);
      Object? first = anchor;
      for (var i = _icuSize(icu); i > 0 && first != null; i--) {
        first = dom.previousSibling(first);
      }
      _claimIcuNodes(dom, icu, first);
    }
  }

  /// Sets the current case of [icu] and of its nested ICUs, as just created:
  /// the first update applies all the expressions, after switching to another
  /// case if the value differs from the server's.
  void _restoreIcuCase(_TIcu icu, List<int?> cases) {
    final value = icu.ordinal < cases.length ? cases[icu.ordinal] : null;
    if (value == null || value >= icu.cases.length) return;
    _icuCases[icu.ordinal] = _flip(value);
    for (final op in icu.create[value]) {
      if (op is _IcuCreateComment) _restoreIcuCase(_t.icus[op.slot]!, cases);
    }
  }

  /// The number of root nodes of the current case of [icu].
  int _icuSize(_TIcu icu) {
    final currentCase = _currentCase(icu);
    if (currentCase == null) return 0;
    var size = 0;
    for (final code in icu.remove[currentCase]) {
      size += code >= 0 ? 1 : _icuSize(_t.icus[_flip(code)]!);
    }
    return size;
  }

  /// Claims the nodes of the current case of [icu], from its [first] node on.
  void _claimIcuNodes(HydrationDom dom, _TIcu icu, Object? first) {
    final currentCase = _currentCase(icu);
    if (currentCase == null) return;
    // The next node to claim of each parent.
    final next = <int, Object?>{};
    var type = 0;
    for (final op in icu.create[currentCase]) {
      switch (op) {
        case _IcuCreateText():
          type = DomNodeType.text;
        case _IcuCreateElement():
          type = DomNodeType.element;
        case _IcuCreateComment():
          type = DomNodeType.comment;
        case _IcuAppend(:final parent, :final child):
          var node = next.containsKey(parent) ? next[parent] : first;
          final nested = type == DomNodeType.comment ? _t.icus[child] : null;
          if (nested != null) {
            // The nodes of a nested ICU precede its anchor.
            _claimIcuNodes(dom, nested, node);
            for (var i = _icuSize(nested); i > 0 && node != null; i--) {
              node = dom.nextSibling(node);
            }
          }
          if (node == null || dom.nodeType(node) != type) {
            throw HydrationMismatchError(
                500,
                'During hydration the nodes of an ICU expression of ${view.runtimeType} were not found. '
                'Check that the server and the browser use the same translations.');
          }
          _nodes[child] = node;
          next[parent] = dom.nextSibling(node);
          if (type == DomNodeType.element) next[child] = dom.firstChild(node);
        case _IcuAttr():
          break;
      }
    }
  }
}
