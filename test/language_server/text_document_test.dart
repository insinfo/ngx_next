import 'package:ngx_next/src/language_server/text_document.dart';
import 'package:ngx_next/src/language_server/uri.dart';
import 'package:test/test.dart';

Map<String, Object?> change(int l1, int c1, int l2, int c2, String text) => {
      'range': {
        'start': {'line': l1, 'character': c1},
        'end': {'line': l2, 'character': c2},
      },
      'text': text,
    };

void main() {
  group('TextDocument positions', () {
    test('characters are UTF-16 code units (surrogate pairs count twice)', () {
      final doc = TextDocument('file:///a.html', 'html', 1, 'a😀b\nc');
      expect(doc.offsetAt(0, 3), 3); // after the emoji (2 code units)
      expect(doc.text.substring(3, 4), 'b');
      expect(doc.positionAt(4), (line: 0, character: 4));
      expect(doc.positionAt(5), (line: 1, character: 0));
    });

    test(r'\n, \r\n and \r all end lines', () {
      final doc = TextDocument('file:///a.html', 'html', 1, 'a\r\nb\rc\nd');
      expect(doc.lineCount, 4);
      expect(doc.offsetAt(1, 0), 3);
      expect(doc.offsetAt(2, 0), 5);
      expect(doc.offsetAt(3, 0), 7);
      // Past the end of a line: the end of that line, before the terminator.
      expect(doc.offsetAt(0, 99), 1);
      expect(doc.offsetAt(1, 99), 4);
      // Past the last line: the end of the document.
      expect(doc.offsetAt(9, 0), doc.text.length);
      expect(doc.normalize(0, 99), (line: 0, character: 1));
    });
  });

  group('incremental sync', () {
    test('applies changes in order, each against the previous text', () {
      final doc = TextDocument('file:///a.html', 'html', 1, '<div>\n  {{ a }}\n</div>');
      doc.applyChanges([
        change(1, 5, 1, 6, 'title'),
        change(0, 1, 0, 4, 'span'),
        change(2, 2, 2, 5, 'span'),
      ], 2);
      expect(doc.text, '<span>\n  {{ title }}\n</span>');
      expect(doc.version, 2);
    });

    test('inserts and removes line breaks, including around \\r\\n', () {
      final doc = TextDocument('file:///a.html', 'html', 1, 'a\r\nb');
      doc.applyChanges([change(0, 1, 1, 0, '')], 2);
      expect(doc.text, 'ab');
      doc.applyChanges([change(0, 1, 0, 1, '\n\n')], 3);
      expect(doc.text, 'a\n\nb');
      expect(doc.lineCount, 3);
      expect(doc.offsetAt(2, 0), 3);
    });

    test('edits next to astral characters use UTF-16 columns', () {
      final doc = TextDocument('file:///a.html', 'html', 1, '😀😀x');
      doc.applyChanges([change(0, 4, 0, 5, 'y')], 2);
      expect(doc.text, '😀😀y');
    });

    test('a change without range replaces the document', () {
      final doc = TextDocument('file:///a.html', 'html', 1, 'old');
      doc.applyChanges([
        {'text': 'new\ntext'},
      ], 5);
      expect(doc.text, 'new\ntext');
      expect(doc.lineCount, 2);
    });
  });

  group('DocumentStore', () {
    test('tracks most recently used documents and URIs by path', () {
      final store = DocumentStore();
      final a = TextDocument(pathToUri('/w/a.dart'), 'dart', 1, '');
      final b = TextDocument(pathToUri('/w/b.dart'), 'dart', 1, '');
      store
        ..open(a)
        ..open(b);
      expect(store.mostRecentlyUsed.map((d) => d.uri), [b.uri, a.uri]);
      store.touch(a.uri);
      expect(store.mostRecentlyUsed.first, same(a));
      expect(store.byPath('/w/b.dart'), same(b));
      expect(store.uriForPath('/w/b.dart'), b.uri);
      store.close(b.uri);
      expect(store.byPath('/w/b.dart'), isNull);
    });
  });

  test('file URIs round-trip with percent-encoding', () {
    final uri = pathToUri('/w/my app/ä.dart');
    expect(uri, 'file:///w/my%20app/%C3%A4.dart');
    expect(uriToPath(uri), '/w/my app/ä.dart');
    expect(uriToPath('untitled:Untitled-1'), isNull);
    expect(dirname('/w/a/b.dart'), '/w/a');
    expect(dirname('/w'), '/');
    expect(isWithin('/w/a', '/w/a/b/c.dart'), isTrue);
    expect(isWithin('/w/a', '/w/ab/c.dart'), isFalse);
  });
}
