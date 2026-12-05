// Ported from angular/packages/compiler/src/i18n/serializers/xliff2.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../ml_parser/ast.dart' as ml;
import '../../ml_parser/lexer.dart' show TokenizeOptions;
import '../../ml_parser/xml_parser.dart';
import '../../parse_util.dart';
import '../digest.dart' show decimalDigest;
import '../i18n_ast.dart' as i18n;
import '../js_compat.dart';
import 'serializer.dart';
import 'xml_helper.dart' as xml;

const String _VERSION = '2.0';
const String _XMLNS = 'urn:oasis:names:tc:xliff:document:2.0';
// TODO(vicb): make this a param (s/_/-/)
const String _DEFAULT_SOURCE_LANG = 'en';
const String _PLACEHOLDER_TAG = 'ph';
const String _PLACEHOLDER_SPANNING_TAG = 'pc';
const String _MARKER_TAG = 'mrk';

const String _XLIFF_TAG = 'xliff';
const String _SOURCE_TAG = 'source';
const String _TARGET_TAG = 'target';
const String _UNIT_TAG = 'unit';

// https://docs.oasis-open.org/xliff/xliff-core/v2.0/os/xliff-core-v2.0-os.html
class Xliff2 extends Serializer {
  @override
  String write(List<i18n.Message> messages, String? locale) {
    final visitor = _WriteVisitor();
    final units = <xml.Node>[];

    for (final message in messages) {
      final unit = xml.Tag(_UNIT_TAG, <String, String>{'id': message.id});
      final notes = xml.Tag('notes');

      if (message.description.isNotEmpty || message.meaning.isNotEmpty) {
        if (message.description.isNotEmpty) {
          notes.children.addAll(<xml.Node>[
            xml.CR(8),
            xml.Tag('note', <String, String>{'category': 'description'},
                <xml.Node>[xml.Text(message.description)]),
          ]);
        }

        if (message.meaning.isNotEmpty) {
          notes.children.addAll(<xml.Node>[
            xml.CR(8),
            xml.Tag('note', <String, String>{'category': 'meaning'},
                <xml.Node>[xml.Text(message.meaning)]),
          ]);
        }
      }

      for (final source in message.sources) {
        notes.children.addAll(<xml.Node>[
          xml.CR(8),
          xml.Tag('note', <String, String>{'category': 'location'}, <xml.Node>[
            xml.Text('${source.filePath}:${source.startLine}'
                '${source.endLine != source.startLine ? ',${source.endLine}' : ''}'),
          ]),
        ]);
      }

      notes.children.add(xml.CR(6));
      unit.children.addAll(<xml.Node>[xml.CR(6), notes]);

      final segment = xml.Tag('segment');

      segment.children.addAll(<xml.Node>[
        xml.CR(8),
        xml.Tag(_SOURCE_TAG, const <String, String>{}, visitor.serialize(message.nodes)),
        xml.CR(6),
      ]);

      unit.children.addAll(<xml.Node>[xml.CR(6), segment, xml.CR(4)]);

      units.addAll(<xml.Node>[xml.CR(4), unit]);
    }

    final file = xml.Tag('file', <String, String>{'original': 'ng.template', 'id': 'ngi18n'},
        <xml.Node>[...units, xml.CR(2)]);

    final xliff = xml.Tag(
      _XLIFF_TAG,
      <String, String>{
        'version': _VERSION,
        'xmlns': _XMLNS,
        'srcLang': (locale == null || locale.isEmpty) ? _DEFAULT_SOURCE_LANG : locale,
      },
      <xml.Node>[xml.CR(2), file, xml.CR()],
    );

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
    final xliff2Parser = _Xliff2Parser();
    final parsed = xliff2Parser.parse(content, url);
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
      throw StateError('xliff2 parse errors:\n${errors.join('\n')}');
    }

    return LoadResult(parsed.locale, I18nNodesByMsgId(i18nNodesByMsgId));
  }

  @override
  String digest(i18n.Message message) => decimalDigest(message);
}

class _WriteVisitor implements i18n.Visitor {
  int _nextPlaceholderId = 0;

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
    final type = _getTypeForTag(ph.tag);

    if (ph.isVoid) {
      final tagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{
        'id': (_nextPlaceholderId++).toString(),
        'equiv': ph.startName,
        'type': type,
        'disp': '<${ph.tag}/>',
      });
      return <xml.Node>[tagPh];
    }

    final tagPc = xml.Tag(_PLACEHOLDER_SPANNING_TAG, <String, String>{
      'id': (_nextPlaceholderId++).toString(),
      'equivStart': ph.startName,
      'equivEnd': ph.closeName,
      'type': type,
      'dispStart': '<${ph.tag}>',
      'dispEnd': '</${ph.tag}>',
    });
    final nodes = <xml.Node>[
      for (final node in ph.children) ...node.visit(this)! as List<xml.Node>,
    ];
    if (nodes.isNotEmpty) {
      tagPc.children.addAll(nodes);
    } else {
      tagPc.children.add(xml.Text(''));
    }

    return <xml.Node>[tagPc];
  }

  @override
  List<xml.Node> visitPlaceholder(i18n.Placeholder ph, [Object? context]) {
    final idStr = (_nextPlaceholderId++).toString();
    return <xml.Node>[
      xml.Tag(_PLACEHOLDER_TAG, <String, String>{
        'id': idStr,
        'equiv': ph.name,
        'disp': '{{${ph.value}}}',
      }),
    ];
  }

  @override
  List<xml.Node> visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) {
    final tagPc = xml.Tag(_PLACEHOLDER_SPANNING_TAG, <String, String>{
      'id': (_nextPlaceholderId++).toString(),
      'equivStart': ph.startName,
      'equivEnd': ph.closeName,
      'type': 'other',
      'dispStart': '@${ph.name}',
      'dispEnd': '}',
    });
    final nodes = <xml.Node>[
      for (final node in ph.children) ...node.visit(this)! as List<xml.Node>,
    ];
    if (nodes.isNotEmpty) {
      tagPc.children.addAll(nodes);
    } else {
      tagPc.children.add(xml.Text(''));
    }

    return <xml.Node>[tagPc];
  }

  @override
  List<xml.Node> visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) {
    final cases = jsObjectKeys(ph.value.cases).map((value) => '$value {...}').join(' ');
    final idStr = (_nextPlaceholderId++).toString();
    return <xml.Node>[
      xml.Tag(_PLACEHOLDER_TAG, <String, String>{
        'id': idStr,
        'equiv': ph.name,
        'disp': '{${ph.value.expression}, ${ph.value.type}, $cases}',
      }),
    ];
  }

  List<xml.Node> serialize(List<i18n.Node> nodes) {
    _nextPlaceholderId = 0;
    return <xml.Node>[
      for (final node in nodes) ...node.visit(this)! as List<xml.Node>,
    ];
  }
}

class _ParsedXliff2 {
  _ParsedXliff2(this.msgIdToHtml, this.errors, this.locale);

  final Map<String, String> msgIdToHtml;
  final List<ParseError> errors;
  final String? locale;
}

// Extract messages as xml nodes from the xliff file
class _Xliff2Parser extends ml.Visitor {
  // (re)set by parse()
  String? _unitMlString;
  List<ParseError> _errors = <ParseError>[];
  Map<String, String> _msgIdToHtml = <String, String>{};
  String? _locale;

  _ParsedXliff2 parse(String xliff, String url) {
    _unitMlString = null;
    _msgIdToHtml = <String, String>{};

    final xmlResult = XmlParser().parse(xliff, url);

    _errors = xmlResult.errors;
    ml.visitAll(this, xmlResult.rootNodes, null);

    return _ParsedXliff2(_msgIdToHtml, _errors, _locale);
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

      case _SOURCE_TAG:
        // ignore source message
        break;

      case _TARGET_TAG:
        final innerTextStart = element.startSourceSpan.end.offset;
        final innerTextEnd = element.endSourceSpan!.start.offset;
        final content = element.startSourceSpan.start.file.content;
        _unitMlString = _jsSlice(content, innerTextStart, innerTextEnd);

      case _XLIFF_TAG:
        final localeAttr = _findAttr(element, 'trgLang');
        if (localeAttr != null) {
          _locale = localeAttr.value;
        }

        final versionAttr = _findAttr(element, 'version');
        if (versionAttr != null) {
          final version = versionAttr.value;
          if (version != '2.0') {
            _addError(
              element,
              'The XLIFF file version $version is not compatible with XLIFF 2.0 serializer',
            );
          } else {
            ml.visitAll(this, element.children, null);
          }
        }

      default:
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
    switch (el.name) {
      case _PLACEHOLDER_TAG:
        final nameAttr = _findAttr(el, 'equiv');
        if (nameAttr != null) {
          return <i18n.Node>[i18n.Placeholder('', nameAttr.value, el.sourceSpan)];
        }

        _addError(el, '<$_PLACEHOLDER_TAG> misses the "equiv" attribute');
      case _PLACEHOLDER_SPANNING_TAG:
        final startAttr = _findAttr(el, 'equivStart');
        final endAttr = _findAttr(el, 'equivEnd');

        if (startAttr == null) {
          _addError(el, '<$_PLACEHOLDER_TAG> misses the "equivStart" attribute');
        } else if (endAttr == null) {
          _addError(el, '<$_PLACEHOLDER_TAG> misses the "equivEnd" attribute');
        } else {
          final startId = startAttr.value;
          final endId = endAttr.value;

          // TS: `nodes.concat(start, ...children.map(visit), end)` flattens one level and keeps
          // `null` results (comments); nulls are dropped here.
          return <i18n.Node>[
            i18n.Placeholder('', startId, el.sourceSpan),
            ..._flatten(<Object?>[
              for (final node in el.children) node.visit(this, null),
            ]),
            i18n.Placeholder('', endId, el.sourceSpan),
          ];
        }
      case _MARKER_TAG:
        return _flatten(ml.visitAll(this, el.children));
      default:
        _addError(el, 'Unexpected tag');
    }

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

/// TS `[].concat(...results)`: flattens one level of nested lists (null results are dropped).
List<i18n.Node> _flatten(List<Object?> results) => <i18n.Node>[
      for (final r in results)
        if (r is List)
          ...r.cast<i18n.Node>()
        else if (r != null)
          r as i18n.Node,
    ];

ml.Attribute? _findAttr(ml.Element element, String name) {
  for (final attr in element.attrs) {
    if (attr.name == name) return attr;
  }
  return null;
}

String _getTypeForTag(String tag) {
  switch (tag.toLowerCase()) {
    case 'br':
    case 'b':
    case 'i':
    case 'u':
      return 'fmt';
    case 'img':
      return 'image';
    case 'a':
      return 'link';
    default:
      return 'other';
  }
}

/// JS `String.prototype.slice(start, end)` for non-negative indices: an empty string when
/// `end <= start` (e.g. a self-closing `<target/>` whose end span precedes its start span end).
String _jsSlice(String s, int start, int end) => end <= start ? '' : s.substring(start, end);
