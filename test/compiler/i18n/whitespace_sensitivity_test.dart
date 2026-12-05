// Ported from angular/packages/compiler/test/i18n/whitespace_sensitivity_spec.ts

import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:ngx_next/src/compiler/i18n/js_compat.dart';
import 'package:ngx_next/src/compiler/i18n/message_bundle.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/xmb.dart' show Xmb;
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:test/test.dart';

void main() {
  group('i18nPreserveWhitespaceForLegacyExtraction', () {
    group('ignores whitespace changes when disabled', () {
      test('from converting one-line messages to block messages', () {
        final initial = extractMessages(
          '''
  <div i18n>Hello, World!</div>
  <div i18n>Hello {{ abc }}</div>
  <div i18n>Start {{ abc }} End</div>
  <div i18n>{{ first }} middle {{ end }}</div>
  <div i18n><a href="/foo">First Second</a></div>
  <div i18n>Before <a href="/foo">First Second</a> After</div>
  <div i18n><input type="text" /></div>
  <div i18n>Before <input type="text" /> After</div>
  <div i18n>{apples, plural, =1 {One apple.} =other {Many apples.}}</div>
  <div i18n>{apples, plural, =other {{bananas, plural, =other{Many apples and bananas.}}}}</div>

  i18nPreserveWhitespaceForLegacyExtraction does not support changing ICU case text.
  Test case is disabled by omitting the i18n attribute.
  <div>{apples, plural, =1 {One apple.} =other {Many apples.}}</div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        final multiLine = extractMessages(
          '''
  <div i18n>
    Hello, World!
  </div>
  <div i18n>
    Hello {{ abc }}
  </div>
  <div i18n>
    Start {{ abc }} End
  </div>
  <div i18n>
    {{ first }} middle {{ end }}
  </div>
  <div i18n>
    <a href="/foo">
      First
      Second
    </a>
  </div>
  <div i18n>
    Before
    <a href="/foo">
      First
      Second
    </a>
    After
  </div>
  <div i18n>
    <input type="text" />
  </div>
  <div i18n>
    Before
    <input type="text" />
    After
  </div>
  <div i18n>{
    apples, plural,
    =1 {One apple.}
    =other {Many apples.}
  }</div>
  <div i18n>{
    apples, plural,
    =other {{bananas, plural,
      =other{Many apples and bananas.}
    }}
  }</div>

  i18nPreserveWhitespaceForLegacyExtraction does not support changing ICU case text.
  Test case is disabled by omitting the i18n attribute.
  <div>{
    apples, plural,
    =1 {
      One
      apple.
    }
    =other {
      Many
      apples.
    }
  }</div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        expect(multiLine.length, 10);
        expect(multiLine.map((m) => m.id).toList(),
            initial.map((m) => m.id).toList());
      });

      test('from indenting a message', () {
        final initial = extractMessages(
          '''
  <div i18n>
    Hello, World!
  </div>
  <div i18n>
    Hello {{ abc }}
  </div>
  <div i18n>
    Start {{ abc }} End
  </div>
  <div i18n>
    {{ first }} middle {{ end }}
  </div>
  <div i18n>
    <a href="/foo">
      Foo
    </a>
  </div>
  <div i18n>
    Before
    <a href="/foo">Link</a>
    After
  </div>
  <div i18n>
    <input type="text" />
  </div>
  <div i18n>
    Before <input type="text" /> After
  </div>
  <div i18n>{
    apples, plural,
    =1 {One apple.}
    =other {Many apples.}
  }</div>
  <div i18n>{
    apples, plural,
    =other {{bananas, plural,
      =other{Many apples and bananas.}
    }}
  }</div>

  i18nPreserveWhitespaceForLegacyExtraction does not support indenting ICU case text.
  Test case is disabled by omitting the i18n attribute.
  <div>{
    apples, plural,
    =1 {
      One
      apple.
    }
    =other {
      Many
      apples.
    }
  }</div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        final indented = extractMessages(
          '''
  <div id="container">
    <div i18n>
      Hello, World!
    </div>
    <div i18n>
      Hello {{ abc }}
    </div>
    <div i18n>
      Start {{ abc }} End
    </div>
    <div i18n>
      {{ first }} middle {{ end }}
    </div>
    <div i18n>
      <a href="/foo">
        Foo
      </a>
    </div>
    <div i18n>
      Before
      <a href="/foo">Link</a>
      After
    </div>
    <div i18n>
      <input type="text" />
    </div>
    <div i18n>
      Before <input type="text" /> After
    </div>
    <div i18n>{
      apples, plural,
      =1 {One apple.}
      =other {Many apples.}
    }</div>
    <div i18n>{
      apples, plural,
      =other {{bananas, plural,
        =other{Many apples and bananas.}
      }}
    }</div>

    i18nPreserveWhitespaceForLegacyExtraction does not support indenting ICU case text.
    Test case is disabled by omitting the i18n attribute.
    <div>{
      apples, plural,
      =1 {
        One
        apple.
      }
      =other {
        Many
        apples.
      }
    }</div>
  </div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        expect(indented.length, 10);
        expect(indented.map((m) => m.id).toList(),
            initial.map((m) => m.id).toList());
      });

      test('from adjusting line wrapping', () {
        final initial = extractMessages(
          '''
  <div i18n>
    This is a long message which maybe
    exceeds line length.
  </div>
  <div i18n>
    Hello {{ veryLongExpressionWhichMaybeExceedsLineLength | async }}
  </div>
  <div i18n>
    This is a long {{ abc }} which maybe
    exceeds line length.
  </div>
  <div i18n>
    {{ first }} long message {{ end }}
  </div>
  <div i18n>
    <a href="/foo" veryLongAttributeWhichMaybeExceedsLineLength>
      This is a long message which maybe
      exceeds line length.
    </a>
  </div>
  <div i18n>
    This is a
    long <a href="/foo" veryLongAttributeWhichMaybeExceedsLineLength>message</a> which
    maybe exceeds line length.
  </div>
  <div i18n>
    <input type="text" veryLongAttributeWhichMaybeExceedsLineLength />
  </div>
  <div i18n>
    Before <input type="text" veryLongAttributeWhichMaybeExceedsLineLength /> After
  </div>

  i18nPreserveWhitespaceForLegacyExtraction does not support line wrapping ICU case text.
  Test case is disabled by omitting the i18n attribute.
  <div>{
    apples, plural, =other {Very long text which maybe exceeds line length.}
  }</div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        final adjusted = extractMessages(
          '''
  <div i18n>
    This is a long message which
    maybe exceeds line length.
  </div>
  <div i18n>
    Hello {{
      veryLongExpressionWhichMaybeExceedsLineLength
      | async
    }}
  </div>
  <div i18n>
    This is a long {{ abc }} which
    maybe exceeds line length.
  </div>
  <div i18n>
    {{ first }}
    long message
    {{ end }}
  </div>
  <div i18n>
    <a
        href="/foo"
        veryLongAttributeWhichMaybeExceedsLineLength>
      This is a long message which
      maybe exceeds line length.
    </a>
  </div>
  <div i18n>
    This is a long
    <a
        href="/foo"
        veryLongAttributeWhichMaybeExceedsLineLength>
      message
    </a>
    which maybe exceeds line length.
  </div>
  <div i18n>
    <input
      type="text"
      veryLongAttributeWhichMaybeExceedsLineLength
    />
  </div>
  <div i18n>
    Before
    <input
      type="text"
      veryLongAttributeWhichMaybeExceedsLineLength
    />
    After
  </div>

  i18nPreserveWhitespaceForLegacyExtraction does not support line wrapping ICU case text.
  Test case is disabled by omitting the i18n attribute.
  <div>{
    apples, plural, =other {
      Very long text which
      maybe exceeds line length.
    }
  }</div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        expect(adjusted.length, 8);
        expect(adjusted.map((m) => m.id).toList(),
            initial.map((m) => m.id).toList());
      });

      test('from trimming significant whitespace', () {
        final initial = extractMessages(
          '''
  <div i18n> Hello, World! </div>
  <div i18n> Hello {{ abc }} </div>
  <div i18n> Start {{ abc }} End </div>
  <div i18n> {{ first }} middle {{ end }} </div>
  <div i18n> <a href="/foo">Foo</a> </div>
  <div i18n><a href="/foo"> Foo </a></div>
  <div i18n> Before <a href="/foo">Link</a> After </div>
  <div i18n> <input type="text" /> </div>
  <div i18n> Before <input type="text" /> After </div>

  i18nPreserveWhitespaceForLegacyExtraction does not support trimming ICU case text.
  Test case is disabled by omitting the i18n attribute.
  <div>Hello {
    apples, plural,
    =1 { One apple. }
    =other { Many apples. }
  }</div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        final trimmed = extractMessages(
          '''
  <div i18n>Hello, World!</div>
  <div i18n>Hello {{ abc }}</div>
  <div i18n>Start {{ abc }} End</div>
  <div i18n>{{ first }} middle {{ end }}</div>
  <div i18n><a href="/foo">Foo</a></div>
  <div i18n><a href="/foo">Foo</a></div>
  <div i18n>Before <a href="/foo">Link</a> After</div>
  <div i18n><input type="text" /></div>
  <div i18n>Before <input type="text" /> After</div>

  i18nPreserveWhitespaceForLegacyExtraction does not support trimming ICU case text.
  Test case is disabled by omitting the i18n attribute.
  <div>Hello {
    apples, plural,
    =1 {One apple.}
    =other {Many apples.}
  }</div>
          '''
              .trim(),
          false /* preserveWhitespace */,
        );

        expect(trimmed.length, 9);
        expect(trimmed, initial);
      });
    });
  });
}

typedef AssertableMessage = ({String id, String text});

/// Serializes a message for easy assertion that the meaningful text did not change.
/// For example: This does not include expression source, because that is allowed to
/// change without affecting message IDs or extracted placeholders.
class _DebugSerializer implements i18n.Visitor {
  @override
  String visitText(i18n.Text text, [Object? context]) => text.value;

  @override
  String visitContainer(i18n.Container container, [Object? context]) =>
      '[${container.children.map((child) => child.visit(this)).join(', ')}]';

  @override
  String visitIcu(i18n.Icu icu, [Object? context]) {
    final strCases = [
      for (final k in jsObjectKeys(icu.cases))
        '$k {${icu.cases[k]!.visit(this)}}',
    ];
    return '{${icu.expression}, ${icu.type}, ${strCases.join(', ')}}';
  }

  @override
  String visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) => ph
          .isVoid
      ? '<ph tag name="${ph.startName}"/>'
      : '<ph tag name="${ph.startName}">${ph.children.map((child) => child.visit(this)).join(', ')}'
          '</ph name="${ph.closeName}">';

  @override
  String visitPlaceholder(i18n.Placeholder ph, [Object? context]) =>
      '<ph name="${ph.name}"/>';

  @override
  String visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) =>
      '<ph icu name="${ph.name}"/>';

  @override
  String visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) =>
      '<ph block name="${ph.startName}">${ph.children.map((child) => child.visit(this)).join(', ')}'
      '</ph name="${ph.closeName}">';
}

final _DebugSerializer _debugSerializer = _DebugSerializer();

List<AssertableMessage> extractMessages(
    String source, bool preserveWhitespace) {
  final bundle = MessageBundle(
    HtmlParser(),
    [] /* implicitTags */,
    {} /* implicitAttrs */,
    null /* locale */,
    preserveWhitespace,
  );
  final errors = bundle.updateFromTemplate(source, 'url');
  if (errors.isNotEmpty) {
    throw StateError(
      'Failed to parse template:\n${errors.map((err) => err.toString()).join('\n\n')}',
    );
  }

  final messages = bundle.getMessages();

  final xmbSerializer = Xmb();
  return [
    for (final message in messages)
      (
        id: xmbSerializer.digest(message),
        text:
            message.nodes.map((node) => node.visit(_debugSerializer)).join(''),
      ),
  ];
}
