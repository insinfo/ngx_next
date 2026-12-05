// Ported from angular/packages/compiler/src/i18n/serializers/xmb.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../digest.dart' show decimalDigest;
import '../i18n_ast.dart' as i18n;
import '../i18n_util.dart' show toPublicName;
import '../js_compat.dart';
import 'serializer.dart';
import 'xml_helper.dart' as xml;

// XMB/XTB placeholders can only contain A-Z, 0-9 and _ (defined in i18n_util.dart).
export '../i18n_util.dart' show toPublicName;

/// Defines the `handler` value on the serialized XMB, indicating that Angular
/// generated the bundle. This is useful for analytics in Translation Console.
/// NOTE: Keep in sync with
/// packages/localize/tools/src/extract/translation_files/xmb_translation_serializer.ts.
const String _XMB_HANDLER = 'angular';

const String _MESSAGES_TAG = 'messagebundle';
const String _MESSAGE_TAG = 'msg';
const String _PLACEHOLDER_TAG = 'ph';
const String _EXAMPLE_TAG = 'ex';
const String _SOURCE_TAG = 'source';

const String _DOCTYPE = '''<!ELEMENT messagebundle (msg)*>
<!ATTLIST messagebundle class CDATA #IMPLIED>

<!ELEMENT msg (#PCDATA|ph|source)*>
<!ATTLIST msg id CDATA #IMPLIED>
<!ATTLIST msg seq CDATA #IMPLIED>
<!ATTLIST msg name CDATA #IMPLIED>
<!ATTLIST msg desc CDATA #IMPLIED>
<!ATTLIST msg meaning CDATA #IMPLIED>
<!ATTLIST msg obsolete (obsolete) #IMPLIED>
<!ATTLIST msg xml:space (default|preserve) "default">
<!ATTLIST msg is_hidden CDATA #IMPLIED>

<!ELEMENT source (#PCDATA)>

<!ELEMENT ph (#PCDATA|ex)*>
<!ATTLIST ph name CDATA #REQUIRED>

<!ELEMENT ex (#PCDATA)>''';

class Xmb extends Serializer {
  @override
  String write(List<i18n.Message> messages, String? locale) {
    final exampleVisitor = _ExampleVisitor();
    final visitor = _Visitor();
    final rootNode = xml.Tag(_MESSAGES_TAG);
    rootNode.attrs['handler'] = _XMB_HANDLER;

    for (final message in messages) {
      final attrs = <String, String>{'id': message.id};

      if (message.description.isNotEmpty) {
        attrs['desc'] = message.description;
      }

      if (message.meaning.isNotEmpty) {
        attrs['meaning'] = message.meaning;
      }

      final sourceTags = <xml.Tag>[];
      for (final source in message.sources) {
        sourceTags.add(
          xml.Tag(_SOURCE_TAG, const <String, String>{}, <xml.Node>[
            xml.Text('${source.filePath}:${source.startLine}'
                '${source.endLine != source.startLine ? ',${source.endLine}' : ''}'),
          ]),
        );
      }

      rootNode.children.addAll(<xml.Node>[
        xml.CR(2),
        xml.Tag(_MESSAGE_TAG, attrs, <xml.Node>[...sourceTags, ...visitor.serialize(message.nodes)]),
      ]);
    }

    rootNode.children.add(xml.CR());

    return xml.serialize(<xml.Node>[
      xml.Declaration(<String, String>{'version': '1.0', 'encoding': 'UTF-8'}),
      xml.CR(),
      xml.Doctype(_MESSAGES_TAG, _DOCTYPE),
      xml.CR(),
      exampleVisitor.addDefaultExamples(rootNode),
      xml.CR(),
    ]);
  }

  @override
  LoadResult load(String content, String url) {
    throw UnsupportedError('Unsupported');
  }

  @override
  String digest(i18n.Message message) => _digest(message);

  @override
  PlaceholderMapper createNameMapper(i18n.Message message) =>
      SimplePlaceholderMapper(message, toPublicName);
}

class _Visitor implements i18n.Visitor {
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
    final startTagAsText = xml.Text('<${ph.tag}>');
    final startEx = xml.Tag(_EXAMPLE_TAG, const <String, String>{}, <xml.Node>[startTagAsText]);
    // TC requires PH to have a non empty EX, and uses the text node to show the "original" value.
    final startTagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{'name': ph.startName},
        <xml.Node>[startEx, startTagAsText]);
    if (ph.isVoid) {
      // void tags have no children nor closing tags
      return <xml.Node>[startTagPh];
    }

    final closeTagAsText = xml.Text('</${ph.tag}>');
    final closeEx = xml.Tag(_EXAMPLE_TAG, const <String, String>{}, <xml.Node>[closeTagAsText]);
    // TC requires PH to have a non empty EX, and uses the text node to show the "original" value.
    final closeTagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{'name': ph.closeName},
        <xml.Node>[closeEx, closeTagAsText]);

    return <xml.Node>[startTagPh, ...serialize(ph.children), closeTagPh];
  }

  @override
  List<xml.Node> visitPlaceholder(i18n.Placeholder ph, [Object? context]) {
    final interpolationAsText = xml.Text('{{${ph.value}}}');
    // Example tag needs to be not-empty for TC.
    final exTag = xml.Tag(_EXAMPLE_TAG, const <String, String>{}, <xml.Node>[interpolationAsText]);
    return <xml.Node>[
      // TC requires PH to have a non empty EX, and uses the text node to show the "original" value.
      xml.Tag(_PLACEHOLDER_TAG, <String, String>{'name': ph.name},
          <xml.Node>[exTag, interpolationAsText]),
    ];
  }

  @override
  List<xml.Node> visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) {
    final startAsText = xml.Text('@${ph.name}');
    final startEx = xml.Tag(_EXAMPLE_TAG, const <String, String>{}, <xml.Node>[startAsText]);
    // TC requires PH to have a non empty EX, and uses the text node to show the "original" value.
    final startTagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{'name': ph.startName},
        <xml.Node>[startEx, startAsText]);

    final closeAsText = xml.Text('}');
    final closeEx = xml.Tag(_EXAMPLE_TAG, const <String, String>{}, <xml.Node>[closeAsText]);
    // TC requires PH to have a non empty EX, and uses the text node to show the "original" value.
    final closeTagPh = xml.Tag(_PLACEHOLDER_TAG, <String, String>{'name': ph.closeName},
        <xml.Node>[closeEx, closeAsText]);

    return <xml.Node>[startTagPh, ...serialize(ph.children), closeTagPh];
  }

  @override
  List<xml.Node> visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) {
    final icuExpression = ph.value.expression;
    final icuType = ph.value.type;
    final icuCases = jsObjectKeys(ph.value.cases).map((value) => '$value {...}').join(' ');
    final icuAsText = xml.Text('{$icuExpression, $icuType, $icuCases}');
    final exTag = xml.Tag(_EXAMPLE_TAG, const <String, String>{}, <xml.Node>[icuAsText]);
    return <xml.Node>[
      // TC requires PH to have a non empty EX, and uses the text node to show the "original" value.
      xml.Tag(_PLACEHOLDER_TAG, <String, String>{'name': ph.name}, <xml.Node>[exTag, icuAsText]),
    ];
  }

  List<xml.Node> serialize(List<i18n.Node> nodes) => <xml.Node>[
        for (final node in nodes) ...node.visit(this)! as List<xml.Node>,
      ];
}

/// The XMB/XTB message id (TS: `digest` exported by xmb.ts).
String digest(i18n.Message message) => _digest(message);

String _digest(i18n.Message message) => decimalDigest(message);

// TC requires at least one non-empty example on placeholders
class _ExampleVisitor implements xml.IVisitor {
  xml.Node addDefaultExamples(xml.Node node) {
    node.visit(this);
    return node;
  }

  @override
  Object? visitTag(xml.Tag tag) {
    if (tag.name == _PLACEHOLDER_TAG) {
      if (tag.children.isEmpty) {
        final name = tag.attrs['name'];
        final exText = xml.Text(name == null || name.isEmpty ? '...' : name);
        tag.children = <xml.Node>[
          xml.Tag(_EXAMPLE_TAG, const <String, String>{}, <xml.Node>[exText]),
        ];
      }
    } else {
      for (final node in tag.children) {
        node.visit(this);
      }
    }
    return null;
  }

  @override
  Object? visitText(xml.Text text) => null;
  @override
  Object? visitDeclaration(xml.Declaration decl) => null;
  @override
  Object? visitDoctype(xml.Doctype doctype) => null;
}
