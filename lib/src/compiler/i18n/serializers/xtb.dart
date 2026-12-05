// Ported from angular/packages/compiler/src/i18n/serializers/xtb.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../ml_parser/ast.dart' as ml;
import '../../ml_parser/lexer.dart' show TokenizeOptions;
import '../../ml_parser/xml_parser.dart';
import '../../parse_util.dart';
import '../i18n_ast.dart' as i18n;
import 'serializer.dart';
import 'xmb.dart' as xmb show digest, toPublicName;

const String _TRANSLATIONS_TAG = 'translationbundle';
const String _TRANSLATION_TAG = 'translation';
const String _PLACEHOLDER_TAG = 'ph';

class Xtb extends Serializer {
  @override
  String write(List<i18n.Message> messages, String? locale) {
    throw UnsupportedError('Unsupported');
  }

  @override
  LoadResult load(String content, String url) {
    // xtb to xml nodes
    final xtbParser = _XtbParser();
    final parsed = xtbParser.parse(content, url);

    // xml nodes to i18n nodes
    final converter = _XmlToI18n();

    // Because we should be able to load xtb files that rely on features not supported by angular,
    // we need to delay the conversion of html to i18n nodes so that non angular messages are not
    // converted
    final factories = <String, List<i18n.Node> Function()>{};
    parsed.msgIdToHtml.forEach((msgId, html) {
      factories[msgId] = () {
        final converted = converter.convert(html, url);
        if (converted.errors.isNotEmpty) {
          throw StateError('xtb parse errors:\n${converted.errors.join('\n')}');
        }
        return converted.i18nNodes;
      };
    });

    if (parsed.errors.isNotEmpty) {
      throw StateError('xtb parse errors:\n${parsed.errors.join('\n')}');
    }

    return LoadResult(parsed.locale, I18nNodesByMsgId.lazy(factories));
  }

  @override
  String digest(i18n.Message message) => xmb.digest(message);

  @override
  PlaceholderMapper createNameMapper(i18n.Message message) =>
      SimplePlaceholderMapper(message, xmb.toPublicName);
}

class _ParsedXtb {
  _ParsedXtb(this.msgIdToHtml, this.errors, this.locale);

  final Map<String, String> msgIdToHtml;
  final List<ParseError> errors;
  final String? locale;
}

// Extract messages as xml nodes from the xtb file
class _XtbParser extends ml.Visitor {
  // (re)set by parse()
  int _bundleDepth = 0;
  List<ParseError> _errors = <ParseError>[];
  Map<String, String> _msgIdToHtml = <String, String>{};
  String? _locale;

  _ParsedXtb parse(String xtb, String url) {
    _bundleDepth = 0;
    _msgIdToHtml = <String, String>{};

    // We can not parse the ICU messages at this point as some messages might not originate
    // from Angular that could not be lex'd.
    final xmlResult = XmlParser().parse(xtb, url);

    _errors = xmlResult.errors;
    ml.visitAll(this, xmlResult.rootNodes);

    return _ParsedXtb(_msgIdToHtml, _errors, _locale);
  }

  @override
  Object? visitElement(ml.Element element, Object? context) {
    switch (element.name) {
      case _TRANSLATIONS_TAG:
        _bundleDepth++;
        if (_bundleDepth > 1) {
          _addError(element, '<$_TRANSLATIONS_TAG> elements can not be nested');
        }
        final langAttr = _findAttr(element, 'lang');
        if (langAttr != null) {
          _locale = langAttr.value;
        }
        ml.visitAll(this, element.children, null);
        _bundleDepth--;

      case _TRANSLATION_TAG:
        final idAttr = _findAttr(element, 'id');
        if (idAttr == null) {
          _addError(element, '<$_TRANSLATION_TAG> misses the "id" attribute');
        } else {
          final id = idAttr.value;
          if (_msgIdToHtml.containsKey(id)) {
            _addError(element, 'Duplicated translations for msg $id');
          } else {
            final innerTextStart = element.startSourceSpan.end.offset;
            final innerTextEnd = element.endSourceSpan!.start.offset;
            final content = element.startSourceSpan.start.file.content;
            _msgIdToHtml[id] = _jsSlice(content, innerTextStart, innerTextEnd);
          }
        }

      default:
        _addError(element, 'Unexpected tag');
    }
    return null;
  }

  @override
  Object? visitAttribute(ml.Attribute attribute, Object? context) => null;
  @override
  Object? visitText(ml.Text text, Object? context) => null;
  @override
  Object? visitComment(ml.Comment comment, Object? context) => null;
  @override
  Object? visitExpansion(ml.Expansion expansion, Object? context) => null;
  @override
  Object? visitExpansionCase(ml.ExpansionCase expansionCase, Object? context) => null;
  @override
  Object? visitBlock(ml.Block block, Object? context) => null;
  @override
  Object? visitBlockParameter(ml.BlockParameter parameter, Object? context) => null;
  @override
  Object? visitLetDeclaration(ml.LetDeclaration decl, Object? context) => null;

  void _addError(ml.Node node, String message) {
    _errors.add(ParseError(node.sourceSpan, message));
  }
}

class _ConvertResult {
  _ConvertResult(this.i18nNodes, this.errors);

  final List<i18n.Node> i18nNodes;
  final List<ParseError> errors;
}

class _IcuCase {
  _IcuCase(this.value, this.nodes);

  final String value;
  final List<i18n.Node> nodes;
}

// Convert ml nodes (xtb syntax) to i18n nodes
class _XmlToI18n extends ml.Visitor {
  // (re)set by convert()
  List<ParseError> _errors = <ParseError>[];

  _ConvertResult convert(String message, String url) {
    final xmlIcu =
        XmlParser().parse(message, url, const TokenizeOptions(tokenizeExpansionForms: true));
    _errors = xmlIcu.errors;

    final i18nNodes = _errors.isNotEmpty || xmlIcu.rootNodes.isEmpty
        ? <i18n.Node>[]
        : ml.visitAll(this, xmlIcu.rootNodes).cast<i18n.Node>().toList();

    return _ConvertResult(i18nNodes, _errors);
  }

  @override
  Object? visitText(ml.Text text, Object? context) => i18n.Text(text.value, text.sourceSpan);

  @override
  Object? visitExpansion(ml.Expansion icu, Object? context) {
    final caseMap = <String, i18n.Node>{};

    for (final c in ml.visitAll(this, icu.cases).cast<_IcuCase>()) {
      caseMap[c.value] = i18n.Container(c.nodes, icu.sourceSpan);
    }

    return i18n.Icu(icu.switchValue, icu.type, caseMap, icu.sourceSpan);
  }

  @override
  Object? visitExpansionCase(ml.ExpansionCase icuCase, Object? context) =>
      _IcuCase(icuCase.value, ml.visitAll(this, icuCase.expression).cast<i18n.Node>().toList());

  @override
  Object? visitElement(ml.Element el, Object? context) {
    if (el.name == _PLACEHOLDER_TAG) {
      final nameAttr = _findAttr(el, 'name');
      if (nameAttr != null) {
        return i18n.Placeholder('', nameAttr.value, el.sourceSpan);
      }

      _addError(el, '<$_PLACEHOLDER_TAG> misses the "name" attribute');
    } else {
      _addError(el, 'Unexpected tag');
    }
    return null;
  }

  @override
  Object? visitComment(ml.Comment comment, Object? context) => null;
  @override
  Object? visitAttribute(ml.Attribute attribute, Object? context) => null;
  @override
  Object? visitBlock(ml.Block block, Object? context) => null;
  @override
  Object? visitBlockParameter(ml.BlockParameter parameter, Object? context) => null;
  @override
  Object? visitLetDeclaration(ml.LetDeclaration decl, Object? context) => null;

  void _addError(ml.Node node, String message) {
    _errors.add(ParseError(node.sourceSpan, message));
  }
}

ml.Attribute? _findAttr(ml.Element element, String name) {
  for (final attr in element.attrs) {
    if (attr.name == name) return attr;
  }
  return null;
}

/// JS `String.prototype.slice(start, end)` for non-negative indices: an empty string when
/// `end <= start` (e.g. a self-closing `<target/>` whose end span precedes its start span end).
String _jsSlice(String s, int start, int end) => end <= start ? '' : s.substring(start, end);
