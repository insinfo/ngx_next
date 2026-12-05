import 'package:ngx_next/src/language_service/source_map.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Decodes the single literal expression in [source].
DecodedLiteral decode(String source) => decodeDartStringLiteral(source, 0, source.length);

void main() {
  group('decodeDartStringLiteral', () {
    test('plain literal maps one to one', () {
      final d = decode("'abc'");
      expect(d.value, 'abc');
      expect(d.map.contentStart, 1);
      expect(d.map.contentEnd, 4);
      expect([for (var i = 0; i <= 3; i++) d.map.toFile(i)], [1, 2, 3, 4]);
      expect(d.map.toTemplate(2), 1);
      expect(d.map.toTemplate(0), isNull, reason: 'the opening quote is not template text');
      expect(d.map.isVerbatim(0, 3), isTrue);
    });

    test('simple escapes', () {
      const source = r"'a\nb\tc\$d'";
      final d = decode(source);
      expect(d.value, 'a\nb\tc' r'$' 'd');
      // a=1, \n=2..3, b=4, \t=5..6, c=7, \$=8..9, d=10
      expect([for (var i = 0; i < d.value.length; i++) d.map.toFile(i)], [1, 2, 4, 5, 7, 8, 10]);
      expect(d.map.toTemplate(3), 1, reason: 'the second char of an escape maps to the decoded char');
      expect(d.map.isVerbatim(0, 1), isTrue);
      expect(d.map.isVerbatim(0, 3), isFalse);
      expect(d.map.toFileEnd(2), 4);
    });

    test('unicode and hex escapes', () {
      const source = r"'\u0041\u{42}\x43!'";
      final d = decode(source);
      expect(d.value, 'ABC!');
      expect([for (var i = 0; i <= 4; i++) d.map.toFile(i)], [1, 7, 13, 17, 18]);
      expect(d.map.toTemplate(9), 1);
    });

    test('supplementary code points decode to surrogate pairs', () {
      const source = r"'x\u{1F600}y'";
      final d = decode(source);
      expect(d.value, 'x\u{1F600}y');
      expect(d.value.length, 4);
      expect(d.map.toFile(1), 2);
      expect(d.map.toFile(2), 2, reason: 'both surrogates come from the same escape');
      expect(d.map.toFile(3), 11);
    });

    test('raw strings keep backslashes', () {
      const source = r"r'a\n\u0041'";
      final d = decode(source);
      expect(d.isRaw, isTrue);
      expect(d.value, r'a\n\u0041');
      expect(d.map.contentStart, 2);
      expect(d.map.isVerbatim(0, d.value.length), isTrue);
    });

    test('triple quotes drop a leading newline', () {
      const source = "'''\n<p>{{ x }}</p>\n'''";
      final d = decode(source);
      expect(d.quote, "'''");
      expect(d.value, '<p>{{ x }}</p>\n');
      expect(d.map.toFile(0), 4);
    });

    test('adjacent literals concatenate', () {
      const source = "'<p>' // comment\n  r'{{ \\x }}' \"</p>\"";
      final d = decode(source);
      expect(d.value, r'<p>{{ \x }}</p>');
      expect(d.map.toFile(3), source.indexOf('{{'));
      expect(d.map.toFileEnd(3), source.indexOf("'", 1), reason: 'end of the first piece, not the next literal');
      expect(d.map.toFile(11), source.indexOf('</p>'));
      expect(d.map.isVerbatim(0, 4), isFalse, reason: 'the range crosses a literal boundary');
      expect(d.map.isVerbatim(3, 11), isTrue);
      expect(d.isRaw, isFalse);
    });
  });

  test('escapeForDartLiteral round-trips', () {
    const text = "it's \$x \\ \"q\"\nend";
    for (final quote in ["'", '"', "'''", '"""']) {
      final escaped = escapeForDartLiteral(text, quote: quote, isRaw: false);
      final source = '$quote$escaped$quote';
      expect(decode(source).value, text, reason: quote);
    }
    expect(canInsertVerbatim('a\nb', quote: "'"), isFalse);
    expect(canInsertVerbatim('a\nb', quote: "'''"), isTrue);
    expect(canInsertVerbatim("it's", quote: "'"), isFalse);
  });

  group('service positions in escaped inline templates', () {
    late Fixture f;
    const rel = 'lib/app.dart';
    setUp(() {
      f = Fixture({
        rel: r"""
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-root',
  template: '<p title="\u0041">{{ title }}</p>\n'
      '<b>{{ ti\x74le }}</b>'
      r'<i (click)="save($event)">{{ count }}</i>',
)
class App {
  String title = '';
  int count = 0;
  void save(Object e) {}
}
""",
      });
    });
    tearDown(() => f.dispose());

    test('hover after escapes and across adjacent literals', () {
      final h = f.service.getQuickInfo(f.path(rel), f.at(rel, 'title }}', delta: 2))!;
      expect(h.markdown, contains('(property) App.title: String'));
      expect(f.textAt(rel, h.range), 'title');
      final c = f.service.getQuickInfo(f.path(rel), f.at(rel, 'count }}', delta: 1))!;
      expect(c.markdown, contains('(property) App.count: int'));
      expect(f.textAt(rel, c.range), 'count');
      final ev = f.service.getQuickInfo(f.path(rel), f.at(rel, 'event)', delta: 1))!;
      expect(ev.markdown, contains(r'$event'));
    });

    test('an identifier spelled with an escape covers the whole source', () {
      final h = f.service.getQuickInfo(f.path(rel), f.at(rel, 'x74le', delta: 1))!;
      expect(h.markdown, contains('App.title'));
      expect(f.textAt(rel, h.range), r'ti\x74le');
    });

    test('definition from the escaped template into the class', () {
      final defs = f.service.getDefinition(f.path(rel), f.at(rel, 'count }}', delta: 1));
      expect(defs, hasLength(1));
      expect(f.textAt(rel, defs.single.range), 'count');
    });

    test('rename is refused when an occurrence is spelled with escapes', () {
      final pos = f.at(rel, 'title }}', delta: 1);
      expect(f.service.prepareRename(f.path(rel), pos), isNotNull);
      expect(f.service.rename(f.path(rel), pos, 'heading'), isEmpty);
    });

    test('rename of members only used verbatim edits each literal', () {
      final edits = f.service.rename(f.path(rel), f.at(rel, 'count }}', delta: 1), 'total');
      final out = applyEdits(f.texts[rel]!, edits);
      expect(out, contains(r'''r'<i (click)="save($event)">{{ total }}</i>' '''.trim()));
      expect(out, contains('int total = 0;'));
    });
  });
}
