// Ported from angular/packages/compiler/src/i18n/extractor_merger.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * The merge wrapper element is built with an empty source span (TS uses `undefined!`).
// * The one-time "I18n comments are deprecated" `console.warn` goes through [i18nWarn].

import '../ml_parser/ast.dart' as html;
import '../ml_parser/parser.dart' show ParseTreeResult;
import '../ml_parser/tokens.dart' show TokenType;
import '../parse_util.dart';
import 'i18n_ast.dart' as i18n;
import 'i18n_parser.dart';
import 'translation_bundle.dart';

const String _I18N_ATTR = 'i18n';
const String _I18N_ATTR_PREFIX = 'i18n-';
final RegExp _I18N_COMMENT_PREFIX_REGEXP = RegExp(r'^i18n:?');
const String _MEANING_SEPARATOR = '|';
const String _ID_SEPARATOR = '@@';
bool _i18nCommentsWarned = false;

/// Sink of the (one time) deprecation warning for i18n comments (TS: `console.warn`).
///
/// Overridable, e.g. by tests or by the CLI logger.
void Function(String message) i18nWarn = print;

/// Resets the once-only flag of the i18n comments deprecation warning (tests only).
void resetI18nCommentsWarning() {
  _i18nCommentsWarned = false;
}

/// Extract translatable messages from an html AST
ExtractionResult extractMessages(
  List<html.Node> nodes,
  List<String> implicitTags,
  Map<String, List<String>> implicitAttrs,
  bool preserveSignificantWhitespace,
) {
  final visitor = _Visitor(implicitTags, implicitAttrs, preserveSignificantWhitespace);
  return visitor.extract(nodes);
}

ParseTreeResult mergeTranslations(
  List<html.Node> nodes,
  TranslationBundle translations,
  List<String> implicitTags,
  Map<String, List<String>> implicitAttrs,
) {
  final visitor = _Visitor(implicitTags, implicitAttrs);
  return visitor.merge(nodes, translations);
}

class ExtractionResult {
  ExtractionResult(this.messages, this.errors);

  List<i18n.Message> messages;
  List<ParseError> errors;
}

enum _VisitorMode { extract, merge }

final ParseSourceSpan _emptySpan = () {
  final location = ParseLocation(ParseSourceFile('', ''), 0, 0, 0);
  return ParseSourceSpan(location, location);
}();

/// This Visitor is used:
/// 1. to extract all the translatable strings from an html AST (see `extract()`),
/// 2. to replace the translatable strings with the actual translations (see `merge()`)
class _Visitor extends html.Visitor {
  _Visitor(
    this._implicitTags,
    this._implicitAttrs, [
    this._preserveSignificantWhitespace = true,
  ]);

  final List<String> _implicitTags;
  final Map<String, List<String>> _implicitAttrs;
  final bool _preserveSignificantWhitespace;

  // All the late fields are (re)set in _init()

  late int _depth;

  // <el i18n>...</el>
  late bool _inI18nNode;
  late bool _inImplicitNode;

  // <!--i18n-->...<!--/i18n-->
  late bool _inI18nBlock;
  late String _blockMeaningAndDesc;
  late List<html.Node> _blockChildren;
  late int _blockStartDepth;

  // {<icu message>}
  late bool _inIcu;

  // set to null when not in a section
  int? _msgCountAtSectionStart;
  late List<ParseError> _errors;
  late _VisitorMode _mode;

  // _VisitorMode.extract only
  late List<i18n.Message> _messages;

  // _VisitorMode.merge only
  late TranslationBundle _translations;
  late I18nMessageFactory _createI18nMessage;

  /// Extracts the messages from the tree
  ExtractionResult extract(List<html.Node> nodes) {
    _init(_VisitorMode.extract);

    for (final node in nodes) {
      node.visit(this, null);
    }

    if (_inI18nBlock) {
      _reportError(nodes[nodes.length - 1], 'Unclosed block');
    }

    return ExtractionResult(_messages, _errors);
  }

  /// Returns a tree where all translatable nodes are translated
  ParseTreeResult merge(List<html.Node> nodes, TranslationBundle translations) {
    _init(_VisitorMode.merge);
    _translations = translations;

    // Construct a single fake root element
    final wrapper = html.Element(
        'wrapper', <html.Attribute>[], nodes, false, _emptySpan, _emptySpan, null, false);

    final translatedNode = wrapper.visit(this, null)! as html.Element;

    if (_inI18nBlock) {
      _reportError(nodes[nodes.length - 1], 'Unclosed block');
    }

    return ParseTreeResult(translatedNode.children, _errors);
  }

  @override
  Object? visitExpansionCase(html.ExpansionCase icuCase, Object? context) {
    // Parse cases for translatable html attributes
    final expression = html.visitAll(this, icuCase.expression, context);

    if (_mode == _VisitorMode.merge) {
      return html.ExpansionCase(
        icuCase.value,
        expression.cast<html.Node>().toList(),
        icuCase.sourceSpan,
        icuCase.valueSourceSpan,
        icuCase.expSourceSpan,
      );
    }
    return null;
  }

  @override
  Object? visitExpansion(html.Expansion icu, Object? context) {
    _mayBeAddBlockChildren(icu);

    final wasInIcu = _inIcu;

    if (!_inIcu) {
      // nested ICU messages should not be extracted but top-level translated as a whole
      if (_isInTranslatableSection) {
        _addMessage(<html.Node>[icu]);
      }
      _inIcu = true;
    }

    final cases = html.visitAll(this, icu.cases, context);

    if (_mode == _VisitorMode.merge) {
      icu = html.Expansion(
        icu.switchValue,
        icu.type,
        cases.cast<html.ExpansionCase>().toList(),
        icu.sourceSpan,
        icu.switchValueSourceSpan,
      );
    }

    _inIcu = wasInIcu;

    return icu;
  }

  @override
  Object? visitComment(html.Comment comment, Object? context) {
    final isOpening = _isOpeningComment(comment);

    if (isOpening && _isInTranslatableSection) {
      _reportError(comment, 'Could not start a block inside a translatable section');
      return null;
    }

    final isClosing = _isClosingComment(comment);

    if (isClosing && !_inI18nBlock) {
      _reportError(comment, 'Trying to close an unopened block');
      return null;
    }

    if (!_inI18nNode && !_inIcu) {
      if (!_inI18nBlock) {
        if (isOpening) {
          // deprecated from v5 you should use <ng-container i18n> instead of i18n comments
          if (!_i18nCommentsWarned) {
            _i18nCommentsWarned = true;
            final details =
                comment.sourceSpan.details != null ? ', ${comment.sourceSpan.details}' : '';
            // TODO(ocombe): use a log service once there is a public one available
            i18nWarn(
              'I18n comments are deprecated, use an <ng-container> element instead '
              '(${comment.sourceSpan.start}$details)',
            );
          }
          _inI18nBlock = true;
          _blockStartDepth = _depth;
          _blockChildren = <html.Node>[];
          _blockMeaningAndDesc =
              comment.value!.replaceFirst(_I18N_COMMENT_PREFIX_REGEXP, '').trim();
          _openTranslatableSection(comment);
        }
      } else {
        if (isClosing) {
          if (_depth == _blockStartDepth) {
            _closeTranslatableSection(comment, _blockChildren);
            _inI18nBlock = false;
            final message = _addMessage(_blockChildren, _blockMeaningAndDesc);
            // merge attributes in sections
            final nodes = _translateMessage(comment, message);
            return html.visitAll(this, nodes);
          } else {
            _reportError(comment, 'I18N blocks should not cross element boundaries');
            return null;
          }
        }
      }
    }
    return null;
  }

  @override
  Object? visitText(html.Text text, Object? context) {
    if (_isInTranslatableSection) {
      _mayBeAddBlockChildren(text);
    }
    return text;
  }

  @override
  Object? visitElement(html.Element el, Object? context) => _visitElementLike(el, context);

  @override
  Object? visitAttribute(html.Attribute attribute, Object? context) {
    throw StateError('unreachable code');
  }

  @override
  Object? visitBlock(html.Block block, Object? context) {
    html.visitAll(this, block.children, context);
    return null;
  }

  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) => null;

  @override
  Object? visitLetDeclaration(html.LetDeclaration decl, Object? context) => null;

  void _init(_VisitorMode mode) {
    _mode = mode;
    _inI18nBlock = false;
    _inI18nNode = false;
    _depth = 0;
    _inIcu = false;
    _msgCountAtSectionStart = null;
    _errors = <ParseError>[];
    _messages = <i18n.Message>[];
    _inImplicitNode = false;
    _createI18nMessage = createI18nMessageFactory(
      // When dropping significant whitespace we need to retain whitespace tokens or
      // else we won't be able to reuse source spans because empty tokens would be
      // removed and cause a mismatch.
      /* retainEmptyTokens */ !_preserveSignificantWhitespace,
      /* preserveExpressionWhitespace */ _preserveSignificantWhitespace,
    );
  }

  html.Element? _visitElementLike(html.Element node, Object? context) {
    _mayBeAddBlockChildren(node);
    _depth++;
    final wasInI18nNode = _inI18nNode;
    final wasInImplicitNode = _inImplicitNode;
    var childNodes = <html.Node>[];
    List<html.Node>? translatedChildNodes;

    // Extract:
    // - top level nodes with the (implicit) "i18n" attribute if not already in a section
    // - ICU messages
    final nodeName = node.name;
    final i18nAttr = _getI18nAttr(node);
    final i18nMeta = i18nAttr != null ? i18nAttr.value : '';
    final isImplicit =
        _implicitTags.any((tag) => nodeName == tag) && !_inIcu && !_isInTranslatableSection;
    final isTopLevelImplicit = !wasInImplicitNode && isImplicit;
    _inImplicitNode = wasInImplicitNode || isImplicit;

    if (!_isInTranslatableSection && !_inIcu) {
      if (i18nAttr != null || isTopLevelImplicit) {
        _inI18nNode = true;
        final message = _addMessage(node.children, i18nMeta);
        translatedChildNodes = _translateMessage(node, message);
      }

      if (_mode == _VisitorMode.extract) {
        final isTranslatable = i18nAttr != null || isTopLevelImplicit;
        if (isTranslatable) _openTranslatableSection(node);
        html.visitAll(this, node.children);
        if (isTranslatable) _closeTranslatableSection(node, node.children);
      }
    } else {
      if (i18nAttr != null || isTopLevelImplicit) {
        _reportError(
          node,
          'Could not mark an element as translatable inside a translatable section',
        );
      }

      if (_mode == _VisitorMode.extract) {
        // Descend into child nodes for extraction
        html.visitAll(this, node.children);
      }
    }

    if (_mode == _VisitorMode.merge) {
      // TS: `translatedChildNodes || node.children` (an empty array is truthy).
      final visitNodes = translatedChildNodes ?? node.children;
      for (final child in visitNodes) {
        final visited = child.visit(this, context);
        if (_jsTruthy(visited) && !_isInTranslatableSection) {
          // Do not add the children from translatable sections (= i18n blocks here)
          // They will be added later in this loop when the block closes (i.e. on `<!-- /i18n -->`)
          // TS: `childNodes.concat(visited)` flattens arrays (the nodes of a closed i18n block).
          if (visited is List) {
            childNodes.addAll(visited.cast<html.Node>());
          } else {
            childNodes.add(visited! as html.Node);
          }
        }
      }
    }

    _visitAttributesOf(node);

    _depth--;
    _inI18nNode = wasInI18nNode;
    _inImplicitNode = wasInImplicitNode;

    if (_mode == _VisitorMode.merge) {
      return html.Element(
        node.name,
        _translateAttributes(node),
        childNodes,
        node.isSelfClosing,
        node.sourceSpan,
        node.startSourceSpan,
        node.endSourceSpan,
        node.isVoid,
      );
    }
    return null;
  }

  // looks for translatable attributes
  void _visitAttributesOf(html.Element el) {
    final explicitAttrNameToValue = <String, String>{};
    final implicitAttrNames = _implicitAttrs[el.name] ?? const <String>[];

    for (final attr in el.attrs) {
      if (attr.name.startsWith(_I18N_ATTR_PREFIX)) {
        explicitAttrNameToValue[attr.name.substring(_I18N_ATTR_PREFIX.length)] = attr.value;
      }
    }

    for (final attr in el.attrs) {
      final explicit = explicitAttrNameToValue[attr.name];
      if (explicit != null) {
        _addMessage(<html.Node>[attr], explicit);
      } else if (implicitAttrNames.any((name) => attr.name == name)) {
        _addMessage(<html.Node>[attr]);
      }
    }
  }

  // add a translatable message
  i18n.Message? _addMessage(List<html.Node> ast, [String? msgMeta]) {
    if (ast.isEmpty ||
        _isEmptyAttributeValue(ast) ||
        _isPlaceholderOnlyAttributeValue(ast) ||
        _isPlaceholderOnlyMessage(ast)) {
      // Do not create empty messages
      return null;
    }

    final meta = _parseMessageMeta(msgMeta);
    final message = _createI18nMessage(ast, meta.meaning, meta.description, meta.id);
    _messages.add(message);
    return message;
  }

  // Check for cases like `<div i18n-title title="">`.
  bool _isEmptyAttributeValue(List<html.Node> ast) {
    if (!_isAttrNode(ast)) return false;
    final node = ast[0] as html.Attribute;

    return node.value.trim() == '';
  }

  // Check for cases like `<div i18n-title title="{{ name }}">`.
  bool _isPlaceholderOnlyAttributeValue(List<html.Node> ast) {
    if (!_isAttrNode(ast)) return false;
    final tokens = (ast[0] as html.Attribute).valueTokens ?? const [];

    final interpolations =
        tokens.where((token) => token.type == TokenType.ATTR_VALUE_INTERPOLATION).length;
    final plainText = tokens
        .where((token) => token.type == TokenType.ATTR_VALUE_TEXT)
        // `AttributeValueTextToken` always has exactly one part per its type.
        .map((token) => token.parts[0].trim())
        .join('');

    // Check if there is a single interpolation and all text around it is empty.
    return interpolations == 1 && plainText == '';
  }

  // Check for cases like `<div i18n>{{ name }}</div>`.
  bool _isPlaceholderOnlyMessage(List<html.Node> ast) {
    if (!_isTextNode(ast)) return false;
    final tokens = (ast[0] as html.Text).tokens;

    final interpolations = tokens.where((token) => token.type == TokenType.INTERPOLATION).length;
    final plainText = tokens
        .where((token) => token.type == TokenType.TEXT)
        // `TextToken` always has exactly one part per its type.
        .map((token) => token.parts[0].trim())
        .join('');

    // Check if there is a single interpolation and all text around it is empty.
    return interpolations == 1 && plainText == '';
  }

  // Translates the given message given the `TranslationBundle`
  // This is used for translating elements / blocks - see `_translateAttributes` for attributes
  // no-op when called in extraction mode (returns [])
  List<html.Node> _translateMessage(html.Node el, i18n.Message? message) {
    if (message != null && _mode == _VisitorMode.merge) {
      final nodes = _translations.get(message);

      // TS: `if (nodes) return nodes;` (an empty array is truthy).
      return nodes;
    }

    return <html.Node>[];
  }

  // translate the attributes of an element and remove i18n specific attributes
  List<html.Attribute> _translateAttributes(html.Element node) {
    final i18nParsedMessageMeta = <String, _MessageMeta>{};
    final translatedAttributes = <html.Attribute>[];

    for (final attr in node.attrs) {
      if (attr.name.startsWith(_I18N_ATTR_PREFIX)) {
        i18nParsedMessageMeta[attr.name.substring(_I18N_ATTR_PREFIX.length)] =
            _parseMessageMeta(attr.value);
      }
    }

    for (final attr in node.attrs) {
      if (attr.name == _I18N_ATTR || attr.name.startsWith(_I18N_ATTR_PREFIX)) {
        // strip i18n specific attributes
        continue;
      }

      final meta = i18nParsedMessageMeta[attr.name];
      if (attr.value.isNotEmpty && meta != null) {
        final message =
            _createI18nMessage(<html.Node>[attr], meta.meaning, meta.description, meta.id);
        final nodes = _translations.get(message);
        if (nodes.isEmpty) {
          translatedAttributes.add(html.Attribute(
            attr.name,
            '',
            attr.sourceSpan,
            null /* keySpan */,
            null /* valueSpan */,
            null /* valueTokens */,
            null /* i18n */,
          ));
        } else if (nodes[0] is html.Text) {
          final value = (nodes[0] as html.Text).value;
          translatedAttributes.add(html.Attribute(
            attr.name,
            value,
            attr.sourceSpan,
            null /* keySpan */,
            null /* valueSpan */,
            null /* valueTokens */,
            null /* i18n */,
          ));
        } else {
          final id = meta.id.isNotEmpty ? meta.id : _translations.digest(message);
          _reportError(
            node,
            'Unexpected translation for attribute "${attr.name}" (id="$id")',
          );
        }
      } else {
        translatedAttributes.add(attr);
      }
    }

    return translatedAttributes;
  }

  /// Add the node as a child of the block when:
  /// - we are in a block,
  /// - we are not inside a ICU message (those are handled separately),
  /// - the node is a "direct child" of the block
  void _mayBeAddBlockChildren(html.Node node) {
    if (_inI18nBlock && !_inIcu && _depth == _blockStartDepth) {
      _blockChildren.add(node);
    }
  }

  /// Marks the start of a section, see `_closeTranslatableSection`
  void _openTranslatableSection(html.Node node) {
    if (_isInTranslatableSection) {
      _reportError(node, 'Unexpected section start');
    } else {
      _msgCountAtSectionStart = _messages.length;
    }
  }

  /// A translatable section could be:
  /// - the content of translatable element,
  /// - nodes between `<!-- i18n -->` and `<!-- /i18n -->` comments
  bool get _isInTranslatableSection => _msgCountAtSectionStart != null;

  /// Terminates a section.
  ///
  /// If a section has only one significant children (comments not significant) then we should not
  /// keep the message from this children:
  ///
  /// `<p i18n="meaning|description">{ICU message}</p>` would produce two messages:
  /// - one for the <p> content with meaning and description,
  /// - another one for the ICU message.
  ///
  /// In this case the last message is discarded as it contains less information (the AST is
  /// otherwise identical).
  ///
  /// Note that we should still keep messages extracted from attributes inside the section (ie in
  /// the ICU message here)
  void _closeTranslatableSection(html.Node node, List<html.Node> directChildren) {
    if (!_isInTranslatableSection) {
      _reportError(node, 'Unexpected section end');
      return;
    }

    final startIndex = _msgCountAtSectionStart!;
    var significantChildren = 0;
    for (final child in directChildren) {
      if (child is! html.Comment) significantChildren++;
    }

    if (significantChildren == 1) {
      for (var i = _messages.length - 1; i >= startIndex; i--) {
        final ast = _messages[i].nodes;
        if (!(ast.length == 1 && ast[0] is i18n.Text)) {
          _messages.removeAt(i);
          break;
        }
      }
    }

    _msgCountAtSectionStart = null;
  }

  void _reportError(html.Node node, String msg) {
    _errors.add(ParseError(node.sourceSpan, msg));
  }
}

/// JS truthiness of a visitor result (`null` and `false` are falsy; arrays are truthy).
bool _jsTruthy(Object? value) => value != null && value != false;

bool _isOpeningComment(html.Node n) {
  if (n is! html.Comment) return false;
  final value = n.value;
  return value != null && value.isNotEmpty && value.startsWith('i18n');
}

bool _isClosingComment(html.Node n) {
  if (n is! html.Comment) return false;
  final value = n.value;
  return value != null && value.isNotEmpty && value == '/i18n';
}

html.Attribute? _getI18nAttr(html.Element p) {
  for (final attr in p.attrs) {
    if (attr.name == _I18N_ATTR) return attr;
  }
  return null;
}

class _MessageMeta {
  _MessageMeta(this.meaning, this.description, this.id);

  final String meaning;
  final String description;
  final String id;
}

_MessageMeta _parseMessageMeta([String? i18n]) {
  if (i18n == null || i18n.isEmpty) return _MessageMeta('', '', '');

  final idIndex = i18n.indexOf(_ID_SEPARATOR);
  final descIndex = i18n.indexOf(_MEANING_SEPARATOR);
  final String meaningAndDesc;
  final String id;
  if (idIndex > -1) {
    meaningAndDesc = i18n.substring(0, idIndex);
    id = i18n.substring(idIndex + 2);
  } else {
    meaningAndDesc = i18n;
    id = '';
  }
  final String meaning;
  final String description;
  if (descIndex > -1) {
    // `descIndex` indexes the whole meta: TS `slice` clamps it to `meaningAndDesc`.
    meaning = _jsSlice(meaningAndDesc, 0, descIndex);
    description = _jsSlice(meaningAndDesc, descIndex + 1);
  } else {
    meaning = '';
    description = meaningAndDesc;
  }

  return _MessageMeta(meaning, description, id.trim());
}

String _jsSlice(String s, int start, [int? end]) {
  final len = s.length;
  final from = start > len ? len : start;
  final to = end == null || end > len ? len : end;
  return to <= from ? '' : s.substring(from, to);
}

bool _isTextNode(List<html.Node> ast) => ast.length == 1 && ast[0] is html.Text;

bool _isAttrNode(List<html.Node> ast) => ast.length == 1 && ast[0] is html.Attribute;
