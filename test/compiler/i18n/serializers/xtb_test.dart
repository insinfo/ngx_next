// Ported from angular/packages/compiler/test/i18n/serializers/xtb_spec.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'package:ngx_next/src/compiler/i18n/digest.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/serializer.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/xtb.dart';
import 'package:test/test.dart';

Matcher _throwsMatching(Pattern pattern) =>
    throwsA(predicate((Object? e) => pattern.allMatches(e.toString()).isNotEmpty, 'error matching $pattern'));

void main() {
  group('XTB serializer', () {
    final serializer = Xtb();

    Map<String, String> loadAsMap(String xtb) {
      final i18nNodesByMsgId = serializer.load(xtb, 'url').i18nNodesByMsgId;
      final msgMap = <String, String>{};
      for (final id in i18nNodesByMsgId.keys) {
        msgMap[id] = serializeNodes(i18nNodesByMsgId[id]!).join('');
      }
      return msgMap;
    }

    group('load', () {
      test('should load XTB files with a doctype', () {
        const XTB = r'''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE translationbundle [<!ELEMENT translationbundle (translation)*>
<!ATTLIST translationbundle lang CDATA #REQUIRED>

<!ELEMENT translation (#PCDATA|ph)*>
<!ATTLIST translation id CDATA #REQUIRED>

<!ELEMENT ph EMPTY>
<!ATTLIST ph name CDATA #REQUIRED>
]>
<translationbundle>
  <translation id="8841459487341224498">rab</translation>
</translationbundle>''';

        expect(loadAsMap(XTB), <String, String>{'8841459487341224498': 'rab'});
      });

      test('should load XTB files without placeholders', () {
        const XTB = r'''
<?xml version="1.0" encoding="UTF-8"?>
<translationbundle>
  <translation id="8841459487341224498">rab</translation>
</translationbundle>''';

        expect(loadAsMap(XTB), <String, String>{'8841459487341224498': 'rab'});
      });

      test('should return the target locale', () {
        const XTB = r'''
<?xml version="1.0" encoding="UTF-8"?>
<translationbundle lang='fr'>
  <translation id="8841459487341224498">rab</translation>
</translationbundle>''';

        expect(serializer.load(XTB, 'url').locale, 'fr');
      });

      test('should load XTB files with placeholders', () {
        const XTB = r'''
<?xml version="1.0" encoding="UTF-8"?>
<translationbundle>
  <translation id="8877975308926375834"><ph name="START_PARAGRAPH"/>rab<ph name="CLOSE_PARAGRAPH"/></translation>
</translationbundle>''';

        expect(loadAsMap(XTB), <String, String>{
          '8877975308926375834': '<ph name="START_PARAGRAPH"/>rab<ph name="CLOSE_PARAGRAPH"/>',
        });
      });

      test('should replace ICU placeholders with their translations', () {
        const XTB = r'''
<?xml version="1.0" encoding="UTF-8" ?>
<translationbundle>
  <translation id="7717087045075616176">*<ph name="ICU"/>*</translation>
  <translation id="5115002811911870583">{VAR_PLURAL, plural, =1 {<ph name="START_PARAGRAPH"/>rab<ph name="CLOSE_PARAGRAPH"/>}}</translation>
</translationbundle>''';

        expect(loadAsMap(XTB), <String, String>{
          '7717087045075616176': '*<ph name="ICU"/>*',
          '5115002811911870583':
              '{VAR_PLURAL, plural, =1 {[<ph name="START_PARAGRAPH"/>, rab, <ph name="CLOSE_PARAGRAPH"/>]}}',
        });
      });

      test('should load complex XTB files', () {
        const XTB = r'''
<?xml version="1.0" encoding="UTF-8" ?>
<translationbundle>
  <translation id="8281795707202401639"><ph name="INTERPOLATION"/><ph name="START_BOLD_TEXT"/>rab<ph name="CLOSE_BOLD_TEXT"/> oof</translation>
  <translation id="5115002811911870583">{VAR_PLURAL, plural, =1 {<ph name="START_PARAGRAPH"/>rab<ph name="CLOSE_PARAGRAPH"/>}}</translation>
  <translation id="130772889486467622">oof</translation>
  <translation id="4739316421648347533">{VAR_PLURAL, plural, =1 {{VAR_GENDER, gender, male {<ph name="START_PARAGRAPH"/>rab<ph name="CLOSE_PARAGRAPH"/>}} }}</translation>
</translationbundle>''';

        expect(loadAsMap(XTB), <String, String>{
          '8281795707202401639':
              '<ph name="INTERPOLATION"/><ph name="START_BOLD_TEXT"/>rab<ph name="CLOSE_BOLD_TEXT"/> oof',
          '5115002811911870583':
              '{VAR_PLURAL, plural, =1 {[<ph name="START_PARAGRAPH"/>, rab, <ph name="CLOSE_PARAGRAPH"/>]}}',
          '130772889486467622': 'oof',
          '4739316421648347533':
              '{VAR_PLURAL, plural, =1 {[{VAR_GENDER, gender, male {[<ph name="START_PARAGRAPH"/>, rab, <ph name="CLOSE_PARAGRAPH"/>]}},  ]}}',
        });
      });
    });

    group('errors', () {
      test('should be able to parse non-angular xtb files without error', () {
        const XTB = r'''
<?xml version="1.0" encoding="UTF-8" ?>
<translationbundle>
  <translation id="angular">is great</translation>
  <translation id="non angular">is <invalid>less</invalid> {count, plural, =0 {{GREAT}}}</translation>
</translationbundle>''';

        // Invalid messages should not cause the parser to throw
        late I18nNodesByMsgId i18nNodesByMsgId;
        expect(() {
          i18nNodesByMsgId = serializer.load(XTB, 'url').i18nNodesByMsgId;
        }, returnsNormally);

        expect(i18nNodesByMsgId.keys.length, 2);
        expect(serializeNodes(i18nNodesByMsgId['angular']!).join(''), 'is great');
        // Messages that contain unsupported feature should throw on access
        expect(() => i18nNodesByMsgId['non angular'], _throwsMatching(RegExp('xtb parse errors')));
      });

      test('should throw on nested <translationbundle>', () {
        const XTB = '<translationbundle><translationbundle></translationbundle></translationbundle>';

        expect(() => loadAsMap(XTB), _throwsMatching(RegExp('<translationbundle> elements can not be nested')));
      });

      test('should throw when a <translation> has no id attribute', () {
        const XTB = r'''
<translationbundle>
  <translation></translation>
</translationbundle>''';

        expect(() => loadAsMap(XTB), _throwsMatching(RegExp('<translation> misses the "id" attribute')));
      });

      test('should throw when a placeholder has no name attribute', () {
        const XTB = r'''
<translationbundle>
  <translation id="1186013544048295927"><ph /></translation>
</translationbundle>''';

        expect(() => loadAsMap(XTB), _throwsMatching(RegExp('<ph> misses the "name" attribute')));
      });

      test('should throw on unknown xtb tags', () {
        const XTB = r'<what></what>';

        expect(() => loadAsMap(XTB),
            _throwsMatching(RegExp(RegExp.escape('Unexpected tag ("[ERROR ->]<what></what>")'))));
      });

      test('should throw on unknown message tags', () {
        const XTB = r'''
<translationbundle>
  <translation id="1186013544048295927"><b>msg should contain only ph tags</b></translation>
</translationbundle>''';

        expect(() => loadAsMap(XTB),
            _throwsMatching(RegExp(RegExp.escape('[ERROR ->]<b>msg should contain only ph tags</b>'))));
      });

      test('should throw on duplicate message id', () {
        const XTB = r'''
<translationbundle>
  <translation id="1186013544048295927">msg1</translation>
  <translation id="1186013544048295927">msg2</translation>
</translationbundle>''';

        expect(() => loadAsMap(XTB),
            _throwsMatching(RegExp('Duplicated translations for msg 1186013544048295927')));
      });

      test('should throw when trying to save an xtb file', () {
        expect(() => serializer.write([], null), _throwsMatching(RegExp('Unsupported')));
      });
    });
  });
}
