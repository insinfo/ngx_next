// Ported from angular/packages/compiler/src/i18n/serializers/xliff.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../ml_parser/ast.dart' as ml;
import '../../ml_parser/lexer.dart' show TokenizeOptions;
import '../../ml_parser/xml_parser.dart';
import '../../parse_util.dart';
import '../digest.dart' as d;
import '../i18n_ast.dart' as i18n;
import '../js_compat.dart';
import 'serializer.dart';
import 'xml_helper.dart' as xml;

const String _VERSION = '1.2';
const String _XMLNS = 'urn:oasis:names:tc:xliff:document:1.2';
// TODO(vicb): make this a param (s/_/-/)
const String _DEFAULT_SOURCE_LANG = 'en';
const String _PLACEHOLDER_TAG = 'x';
const String _MARKER_TAG = 'mrk';

const String _FILE_TAG = 'file';
const String _SOURCE_TAG = 'source';
const String _SEGMENT_SOURCE_TAG = 'seg-source';
const String _ALT_TRANS_TAG = 'alt-trans';
const String _TARGET_TAG = 'target';
const String _UNIT_TAG = 'trans-unit';
const String _CONTEXT_GROUP_TAG = 'context-group';
const String _CONTEXT_TAG = 'context';

// https://docs.oasis-open.org/xliff/v1.2/os/xliff-core.html
// https://docs.oasis-open.org/xliff/v1.2/xliff-profile-html/xliff-profile-html-1.2.html
class Xliff extends Serializer {
  @override
  String write(List<i18n.Message> messages, String? locale) {
    final visitor = _WriteVisitor();
    final transUnits = <xml.Node>[];

    for (final message in messages) {
      final contextTags = <xml.Node>[];
      for (final source in message.sources) {
        final contextGroupTag =
            xml.Tag(_CONTEXT_GROUP_TAG, <String, String>{'purpose': 'location'});
        contextGroupTag.children.addAll(<xml.Node>[
          xml.CR(10),
          xml.Tag(_CONTEXT_TAG, <String, String>{'context-type': 'sourcefile'},
              <xml.Node>[xml.Text(source.filePath)]),
          xml.CR(10),
          xml.Tag(_CONTEXT_TAG, <String, String>{'context-type': 'linenumber'},
              <xml.Node>[xml.Text('${source.startLine}')]),
          xml.CR(8),
        ]);
        contextTags.addAll(<xml.Node>[xml.CR(8), contextGroupTag]);
      }

      final transUnit =
          xml.Tag(_UNIT_TAG, <String, String>{'id': message.id, 'datatype': 'html'});
      transUnit.children.addAll(<xml.Node>[
        xml.CR(8),
        xml.Tag(_SOURCE_TAG, const <String, String>{}, visitor.serialize(message.nodes)),
        ...contextTags,
      ]);

      if (message.description.isNotEmpty) {
        transUnit.children.addAll(<xml.Node>[
          xml.CR(8),
          xml.Tag('note', <String, String>{'priority': '1', 'from': 'description'},
              <xml.Node>[xml.Text(message.description)]),
        ]);
      }

      if (message.meaning.isNotEmpty) {
        transUnit.children.addAll(<xml.Node>[
          xml.CR(8),
          xml.Tag('note', <String, String>{'priority': '1', 'from': 'meaning'},
              <xml.Node>[xml.Text(message.meaning)]),
        ]);
      }

      transUnit.children.add(xml.CR(6));

      transUnits.addAll(<xml.Node>[xml.CR(6), transUnit]);
    }

    final body = xml.Tag('body', const <String, String>{}, <xml.Node>[...transUnits, xml.CR(4)]);
    final file = xml.Tag(
      'file',
      <String, String>{
        'source-language': (locale == null || locale.isEmpty) ? _DEFAULT_SOURCE_LANG : locale,
        'datatype': 'plaintext',
        'original': 'ng2.template',
      },
      <xml.Node>[xml.CR(4), body, xml.CR(2)],
    );
    final xliff = xml.Tag('xliff', <String, String>{'version': _VERSION, 'xmlns': _XMLNS},
        <xml.Node>[xml.CR(2), file, xml.CR()]);

    return xml.serialize(<xml.Node>[
      xml.Declaration(<String, String>{'version': '1.0', 'encoding': 'UTF-8'}),
      xml.CR(),
      xliff,
      xml.CR(),
    ]);
  }

  @override
  LoadResult load(String content, String url) {
    // xliff to xml nodes
    final xliffParser = _XliffParser();
    final parsed = xliffParser.parse(content, url);
    final errors = parsed.errors;

    // xml nodes to i18n nodes
    final i18nNodesByMsgId = <String, List<i18n.Node>>{};
    final converter = _XmlToI18n();

    parsed.msgIdToHtml.forEach((msgId, html) {
      final converted = converter.convert(html, url);
      errors.addAll(converted.errors);
      i18nNodesByMsgId[msgId] = converted.i18nNodes;
    });

    if (errors.isNotEmpty) {
      throw StateError('xliff parse errors:\n${errors.join('\n')}');
    }

    return LoadResult(parsed.locale, I18nNodesByMsgId(i18nNodesByMsgId));
  }

  @override
  String digest(i18n.Message message) => d.digest(message);
}

class _WriteVisitor implements i18n.Visitor {
  @override
  List<xml.Node> visitText(i18n.Text text, [Object? context]) => <xml.Node>[xml.Text(text.value)];

  @override
  List<xml.Node> visitContainer(i18n.Container container, [Object? context]) {
    final nodes = <xml.Node>[];
    for (final node in container.children) {
      nodes.addAll(node.visit(this)! as List<xml.Node>);
    }
    return nodes;
  }

  @override
  List<xml.Node> visitIcu(i18n.Icu icu, [Object? context]) {
    final nodes = <xml.Node>[
      xml.Text('{${jsUndefinedToString(icu.expressionPlaceholder)}, ${icu.type}, '),
    ];

    for (final c in jsObjectKeys(icu.cases)) {
      nodes
        ..add(xml.Text('$c {'))
        ..addAll(icu.cases[c]!.visit(this)! as List<xml.Node>)
        ..add(xml.Text('} '));
    }

    nodes.add(xml.Text('}'));

    return nodes;
  }

  @override
  List<xml.Node> visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) {
    final ctype = _getCtypeForTag(ph.tag);

    if (ph.isVoid) {
      // void tags have no children nor closing tags
      return <xml.Node>[
        xml.Tag(_PLACEHOLDER_TAG, <String, String>{
          'id': ph.startName,
          'ctype': ctype,
          'equiv-text': '<${ph.tag}/>',
        }),
      ];
    }

    final startTagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{
      'id': ph.startName,
      'ctype': ctype,
      'equiv-text': '<${ph.tag}>',
    });
    final closeTagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{
      'id': ph.closeName,
      'ctype': ctype,
      'equiv-text': '</${ph.tag}>',
    });

    return <xml.Node>[startTagPh, ...serialize(ph.children), closeTagPh];
  }

  @override
  List<xml.Node> visitPlaceholder(i18n.Placeholder ph, [Object? context]) => <xml.Node>[
        xml.Tag(_PLACEHOLDER_TAG, <String, String>{'id': ph.name, 'equiv-text': '{{${ph.value}}}'}),
      ];

  @override
  List<xml.Node> visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) {
    final ctype = 'x-${ph.name.toLowerCase().replaceAll(_NON_CTYPE_CHARS, '-')}';
    final startTagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{
      'id': ph.startName,
      'ctype': ctype,
      'equiv-text': '@${ph.name}',
    });
    final closeTagPh = xml.Tag(
        _PLACEHOLDER_TAG, <String, String>{'id': ph.closeName, 'ctype': ctype, 'equiv-text': '}'});

    return <xml.Node>[startTagPh, ...serialize(ph.children), closeTagPh];
  }

  @override
  List<xml.Node> visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) {
    final equivText = '{${ph.value.expression}, ${ph.value.type}, '
        '${jsObjectKeys(ph.value.cases).map((value) => '$value {...}').join(' ')}}';
    return <xml.Node>[
      xml.Tag(_PLACEHOLDER_TAG, <String, String>{'id': ph.name, 'equiv-text': equivText}),
    ];
  }

  List<xml.Node> serialize(List<i18n.Node> nodes) => <xml.Node>[
        for (final node in nodes) ...node.visit(this)! as List<xml.Node>,
      ];
}

final RegExp _NON_CTYPE_CHARS = RegExp('[^a-z0-9]');

class _ParsedXliff {
  _ParsedXliff(this.msgIdToHtml, this.errors, this.locale);

  final Map<String, String> msgIdToHtml;
  final List<ParseError> errors;
  final String? locale;
}

// TODO(vicb): add error management (structure)
// Extract messages as xml nodes from the xliff file
class _XliffParser extends ml.Visitor {
  // (re)set by parse()
  String? _unitMlString;
  List<ParseError> _errors = <ParseError>[];
  Map<String, String> _msgIdToHtml = <String, String>{};
  String? _locale;

  _ParsedXliff parse(String xliff, String url) {
    _unitMlString = null;
    _msgIdToHtml = <String, String>{};

    final xmlResult = XmlParser().parse(xliff, url);

    _errors = xmlResult.errors;
    ml.visitAll(this, xmlResult.rootNodes, null);

    return _ParsedXliff(_msgIdToHtml, _errors, _locale);
  }

  @override
  Object? visitElement(ml.Element element, Object? context) {
    switch (element.name) {
      case _UNIT_TAG:
        _unitMlString = null;
        final idAttr = _findAttr(element, 'id');
        if (idAttr == null) {
          _addError(element, '<$_UNIT_TAG> misses the "id" attribute');
        } else {
          final id = idAttr.value;
          if (_msgIdToHtml.containsKey(id)) {
            _addError(element, 'Duplicated translations for msg $id');
          } else {
            ml.visitAll(this, element.children, null);
            final unitMlString = _unitMlString;
            if (unitMlString != null) {
              _msgIdToHtml[id] = unitMlString;
            } else {
              _addError(element, 'Message $id misses a translation');
            }
          }
        }

      // ignore those tags
      case _SOURCE_TAG:
      case _SEGMENT_SOURCE_TAG:
      case _ALT_TRANS_TAG:
        break;

      case _TARGET_TAG:
        final innerTextStart = element.startSourceSpan.end.offset;
        final innerTextEnd = element.endSourceSpan!.start.offset;
        final content = element.startSourceSpan.start.file.content;
        _unitMlString = _jsSlice(content, innerTextStart, innerTextEnd);

      case _FILE_TAG:
        final localeAttr = _findAttr(element, 'target-language');
        if (localeAttr != null) {
          _locale = localeAttr.value;
        }
        ml.visitAll(this, element.children, null);

      default:
        // TODO(vicb): assert file structure, xliff version
        // For now only recurse on unhandled nodes
        ml.visitAll(this, element.children, null);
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

// Convert ml nodes (xliff syntax) to i18n nodes
class _XmlToI18n extends ml.Visitor {
  // (re)set by convert()
  List<ParseError> _errors = <ParseError>[];

  _ConvertResult convert(String message, String url) {
    final xmlIcu =
        XmlParser().parse(message, url, const TokenizeOptions(tokenizeExpansionForms: true));
    _errors = xmlIcu.errors;

    final i18nNodes = _errors.isNotEmpty || xmlIcu.rootNodes.isEmpty
        ? <i18n.Node>[]
        : _flatten(ml.visitAll(this, xmlIcu.rootNodes));

    return _ConvertResult(i18nNodes, _errors);
  }

  @override
  Object? visitText(ml.Text text, Object? context) => i18n.Text(text.value, text.sourceSpan);

  @override
  Object? visitElement(ml.Element el, Object? context) {
    if (el.name == _PLACEHOLDER_TAG) {
      final nameAttr = _findAttr(el, 'id');
      if (nameAttr != null) {
        return i18n.Placeholder('', nameAttr.value, el.sourceSpan);
      }

      _addError(el, '<$_PLACEHOLDER_TAG> misses the "id" attribute');
      return null;
    }

    if (el.name == _MARKER_TAG) {
      return _flatten(ml.visitAll(this, el.children));
    }

    _addError(el, 'Unexpected tag');
    return null;
  }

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
      // TS keeps the raw `visitAll` result here (no flattening): a `<mrk>` inside a case would
      // yield a nested array upstream. Flattening keeps the Dart types sound.
      _IcuCase(icuCase.value, _flatten(ml.visitAll(this, icuCase.expression)));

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

/// TS `[].concat(...results)`: flattens one level of nested lists.
List<i18n.Node> _flatten(List<Object?> results) => <i18n.Node>[
      for (final r in results)
        if (r is List) ...r.cast<i18n.Node>() else r! as i18n.Node,
    ];

ml.Attribute? _findAttr(ml.Element element, String name) {
  for (final attr in element.attrs) {
    if (attr.name == name) return attr;
  }
  return null;
}

String _getCtypeForTag(String tag) {
  switch (tag.toLowerCase()) {
    case 'br':
      return 'lb';
    case 'img':
      return 'image';
    default:
      return 'x-$tag';
  }
}

/// JS `String.prototype.slice(start, end)` for non-negative indices: an empty string when
/// `end <= start` (e.g. a self-closing `<target/>` whose end span precedes its start span end).
String _jsSlice(String s, int start, int end) => end <= start ? '' : s.substring(start, end);
